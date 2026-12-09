#!/usr/bin/env python3
"""Rebuild the whole pass-2 set, deterministically, from pass2/sources/ + recipes.py + synth2.py.

  python3 docs/art/sfx/pass2/src/build.py [event ...]      # no args = everything

Writes <folder>/<event>_vNN.wav (48 kHz mono 16-bit) + .ogg and pass2/manifest.json (levels, layers, provenance)."""
import hashlib
import json
import os
import sys
import zlib

import numpy as np
from scipy import signal

import recipes
from metrics import hit_metrics
import synth2
from p2common import (C, P2, SR, SRC_DIR, db, drive, env_decay, envelope, fade_out, hp, load_source, lp, limit_peaks, lp_sweep, peak_eq, pitch, place,
                      shelf, transient_shape)

TARGET = -18.0


def seed_of(name):
    return zlib.crc32(name.encode())


def render_layer(l, rng, jitter):
    src = l["src"]
    if src.startswith("syn:"):
        x = getattr(synth2, src[4:])(**l.get("p", {}))
    else:
        x = load_source(src)
    st = l.get("st", 0.0) + (rng.uniform(-0.35, 0.35) if jitter else 0.0)
    if not src.startswith("syn:") or jitter:
        x = pitch(x, st)
    if l.get("peak_at"):  # whooshes sync on their peak: shift the layer so its envelope peak sits at peak_at ms
        ip = int(np.argmax(lp(np.abs(signal.hilbert(x)), 30.0)))
        want = int(l["peak_at"] / 1000 * SR)
        x = np.concatenate([np.zeros(max(0, want - ip)), x[max(0, ip - want):]])
        if l.get("stop_after"):  # a wind-up builds to the peak and stops
            x = fade_out(x[:want + int(l["stop_after"] / 1000 * SR)], l["stop_after"] * 0.8)
            x[:want] *= np.linspace(0.0, 1.0, want) ** l.get("build", 1.5)
    if l.get("hp"):
        x = hp(x, l["hp"])
    if l.get("sweep"):
        x = lp_sweep(x, *l["sweep"])
    if l.get("lp"):
        x = lp(x, l["lp"])
    if l.get("hs"):
        x = shelf(x, l["hs"][0], l["hs"][1], "high")
    if l.get("tau"):
        x = env_decay(x, l["tau"], hold_ms=4.0)
    if l.get("drive"):
        x = drive(x, l["drive"])
    x = x / (np.sqrt((x ** 2).sum()) + 1e-12)  # unit energy: gain_db is the layer's share of the hit
    g = l["gain_db"] + (rng.uniform(-0.6, 0.6) if jitter else 0.0)
    at = l["at"] + (rng.uniform(-1.5, 1.5) if jitter and l["role"] in ("body", "tex") and l["at"] > 3 else 0.0)
    return x * db(g), max(0.0, at)


def room(x, amount, rng):
    """One early reflection + a short dark gym tail (own synthesis)."""
    if amount <= 0:
        return x
    n = int(0.22 * SR)
    t = np.arange(n) / SR
    ir = lp(rng.standard_normal(n), 3200.0) * np.exp(-t / (0.03 + 0.05 * amount)) * (1 - np.exp(-t / 0.005))
    ir /= np.sqrt((ir ** 2).sum())
    wet = signal.fftconvolve(x, ir)
    out = np.concatenate([x, np.zeros(wet.size - x.size)])
    out = out + db(-26 + 10 * amount) * wet
    return place(out, lp(x, 3500.0), rng.uniform(22, 36), db(-20 + 8 * amount))


def finish(y, profile, post):
    y = y[:, None]
    y = C.remove_dc(y, SR, 20.0, circular=(profile == "loop"))
    if profile != "loop":
        y = C.trim(y, SR, pre_ms=0.0, post_ms=15.0, head_rel_db=-40.0, tail_rel_db=-60.0)
        y = C.fade(y, SR, 1.0, 15.0)
    mode = "integrated" if profile == "loop" else "momentary"
    return C.normalize(y, SR, TARGET, mode=mode, tp_ceiling_db=C.MASTER_TP_DBTP, use_limiter=bool(post.get("limit")))


def render_take(name, idx, e):
    post = e["post"]
    rng = np.random.default_rng(seed_of(f"{name}_v{idx:02d}"))
    jitter = post.get("jitter", True)
    mix = np.zeros(1)
    for l in e["takes"][idx - 1]:
        x, at = render_layer(l, rng, jitter)
        mix = place(mix, x, at)
    mix = hp(mix, post["hp"])
    for f, g, q in post["eq"]:
        mix = peak_eq(mix, f, g, q)
    mix = transient_shape(mix, post["shape"])
    mix = room(mix, post["room"], rng)
    n = int(post["max_ms"] / 1000 * SR)
    if e["profile"] != "ui":  # a natural decay into the cut instead of an edge
        mix = env_decay(mix, post.get("tail", post["max_ms"] / 4.0), hold_ms=post["max_ms"] * 0.3)
    mix = fade_out(mix[:n], min(60.0, post["max_ms"] * 0.3))
    # automatic soft clip: only as much as it takes to (a) bring the first-100 ms crest under the recipe's cap and
    # (b) reach the -18 +/- 1 LUFS window under -2 dBTP; it stops before the hit turns into a wall (crest < 9 dB)
    used = 0.0
    for d in (0.0, 0.6, 0.9, 1.2, 1.5, 1.9, 2.4):  # 2.4 = 8 dB off the very tip of the attack; the body stays near-linear
        y, note = finish(drive(mix, d), e["profile"], post)
        used = d
        crest = hit_metrics(y[:, 0])["crest_db"]
        if post.get("limit") or crest < post.get("crest_floor", 9.5):
            break
        if crest <= post["crest"] and C.momentary_max_lufs(y, SR) >= TARGET - post.get("short_by", 1.0):
            break
    note["soft_clip"] = used
    note["limiter_db"] = 0.0
    short = (TARGET - 0.9) - C.momentary_max_lufs(y, SR)
    if e["profile"] == "oneshot" and 0 < short <= post.get("limit_up_to", 2.6):
        # the last step into the window: a 1.5 ms look-ahead limiter makes up the shortfall (never more than 2.6 dB)
        y0 = finish(drive(mix, used), e["profile"], dict(limit=False))[0][:, 0]
        ceil = db(C.MASTER_TP_DBTP - 0.4)
        gain = short + 0.2
        for _ in range(5):
            y = limit_peaks(y0 * db(gain), ceil)
            gain += (TARGET - 0.8) - C.momentary_max_lufs(y[:, None], SR)
        y = y[:, None]
        over = C.true_peak_dbtp(y, SR) - (C.MASTER_TP_DBTP - 0.05)
        if over > 0:
            y = y * db(-over)
        note["limiter_db"] = round(short, 2)
    return y, note


def write(rel, y, meta, files):
    wav = os.path.join(P2, rel + ".wav")
    C.write_wav(wav, y, SR, 16)
    ok = C.write_ogg(os.path.join(P2, rel + ".ogg"), y, SR)
    m = C.measure(y, SR)
    meta.update(file=rel + ".wav", ogg=rel + ".ogg" if ok else None, duration_s=round(y.shape[0] / SR, 3),
                momentary_max_lufs=round(m["momentary_max_lufs"], 2),
                integrated_lufs=round(m["integrated_lufs"], 2) if meta["check_profile"] == "loop" else None,
                true_peak_dbtp=round(m["true_peak_dbtp"], 2), sha256_wav=hashlib.sha256(open(wav, "rb").read()).hexdigest(),
                roblox_asset_id=None)
    if meta["check_profile"] == "whoosh":  # whooshes sync on their peak: where it is in the file
        meta["peak_ms"] = int(round(int(np.argmax(envelope(y[:, 0], 10.0))) / SR * 1000))
    files.append(meta)
    print(f"  {rel}.wav  {meta['duration_s']:.2f} s  M {meta['momentary_max_lufs']}  TP {meta['true_peak_dbtp']}")


def main():
    only = set(sys.argv[1:])
    files = []
    srcmeta = json.load(open(os.path.join(SRC_DIR, "sources.json")))
    for name, e in recipes.EVENTS.items():
        if only and name not in only:
            continue
        for idx in range(1, len(e["takes"]) + 1):
            y, note = render_take(name, idx, e)
            single = len(e["takes"]) == 1 and e["profile"] == "ui"
            rel = f"{e['folder']}/{name}" + ("" if single else f"_v{idx:02d}")
            layers = [{k: v for k, v in l.items()} for l in e["takes"][idx - 1]]
            write(rel, y, dict(event=name, kind=e["kind"], tier=e["tier"], check_profile=e["profile"], when=e["when"],
                               config_rec=e["config"], layers=layers, post=e["post"], seed=seed_of(f"{name}_v{idx:02d}"),
                               soft_clip=note["soft_clip"], limiter_db=note["limiter_db"], limited=note.get("limited", False),
                               sources=sorted({l["src"] for l in layers})), files)
    for name, s in recipes.SYNTH.items():
        if only and name not in only:
            continue
        for i, seed in enumerate(s["seeds"], 1):
            y = getattr(synth2, s["gen"])(np.random.default_rng(seed), **s["args"])
            if s["gen"] == "whistle":
                y = hp(y, 400.0)
            y, note = finish(y, s["profile"], dict(limit=s["gen"] == "crowd" and s["profile"] != "loop"))
            rel = f"{s['folder']}/{name}" + (f"_v{i:02d}" if len(s["seeds"]) > 1 else "")
            write(rel, y, dict(event=name, kind=s["kind"], tier=s["tier"], check_profile=s["profile"], when=s["when"],
                               config_rec=s["config"], layers=[dict(src=f"syn:{s['gen']}", p=s["args"])], seed=seed,
                               limited=note.get("limited", False), sources=[f"syn:{s['gen']}"]), files)
    if only:
        return
    used = sorted({k for f in files for k in f["sources"] if not k.startswith("syn:")})
    man = {"set": "Project NET SFX pass 2", "built_by": "docs/art/sfx/pass2/src/build.py",
           "master_format": "WAV 16-bit 48 kHz mono; -18 LUFS momentary-max (beds: integrated), <= -2 dBTP",
           "licence_note": "Every recorded layer is CC0-1.0 (public domain dedication): Kenney packs and freesound.org CC0 uploads. "
                           "Layers named syn:* are Project NET's own synthesis. No attribution is required; this manifest keeps it anyway.",
           "synthetic_placeholders": ["whistle_*", "crowd_*"],
           "sources": {k: srcmeta[k] for k in used}, "files": files}
    with open(os.path.join(P2, "manifest.json"), "w") as fh:
        json.dump(man, fh, indent=1)
    print(f"{len(files)} files, {len(used)} source layers -> manifest.json")


if __name__ == "__main__":
    main()
