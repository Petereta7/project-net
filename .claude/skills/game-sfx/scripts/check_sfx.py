#!/usr/bin/env python3
"""Check sound files against the game-sfx rules. Prints PASS / WARN / FAIL per rule and a RESULT line
per file. Exit code: 0 = all files pass (warnings allowed), 1 = any FAIL, 2 = a file could not be read.

  python3 check_sfx.py OUT/*.wav                       # one-shot rules (3D impacts, whooshes)
  python3 check_sfx.py --profile ui OUT/ui_*.ogg
  python3 check_sfx.py --profile whoosh OUT/windup_*.wav
  python3 check_sfx.py --profile loop OUT/crowd-bed.ogg
  python3 check_sfx.py --target -18 --tolerance 1 --max-lead-ms 5 --json report.json FILES...

Profiles (defaults; every number can be overridden):
  oneshot  contact sounds (3D): mono; 44.1/48 kHz; 10 ms..3 s (WARN above; FAIL >= 10 s with --distribute);
           momentary-max -18 +/- 1 LUFS (or peak-limited); lead <= 5 ms
  ui       as oneshot, stereo allowed, <= 2 s
  whoosh   wind-up / toss / pass-by / swells (synced on their peak, not their start): lead <= 20 ms
  loop     beds: mono or stereo; 1 s..7 min; integrated -18 +/- 1 LUFS; seamless seam instead of fades
True peak: masters (wav/flac) <= -2 dBTP, because Roblox re-encodes them (EBU Tech 3344 encoder-input
level); lossy files (ogg) <= -1 dBTP after decoding (EBU R128). Lossy files also get a looser
start/end-click threshold (-30 dBFS), because codec pre-echo makes the first decoded samples non-zero.

Craft checks (oneshot profile, or any profile with --hit-ms; all WARN, never FAIL, so the exit code and
the hard format rules are unchanged; --no-craft turns them off; references/layering.md has the reasons):
  phone        a contact hit keeps its level after a 300 Hz high-pass (WARN below -6 dB)
  attack       the envelope above 1.5 kHz climbs 10 dB (to within 3 dB of its peak) in <= 15 ms
  crest        peak minus the RMS of the first 100 ms is 7..14 dB (below = a flat wall, above = all click)
  hit-rise     the 30 ms after the hit are >= 4 dB above the 50 ms before it
  pure-tone    one partial carries <= 80 % of the energy (a bare sine as the body reads as a synth blip)
  neighbours   two hits inside one file are not the same sound again (log-mel likeness <= 0.98)
Across files (printed as GROUP lines after the files):
  variation    takes of one sound (name_v01, name_v02 ...) differ (likeness <= 0.995)
  tiers        a heavier tier is never higher in pitch (soft < firm < hard, light < heavy, touch < stuff;
               or name the order: --tier-order light,medium,heavy)
Which checks a file gets depends on its role: hit (all), sub (a sub layer: no phone / tone / attack line),
other (whistle, UI, crowd, whoosh, sweetener: none). --role auto reads the role from --manifest
("contact" = hit) or guesses it from the file name.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sfx_common as C  # noqa: E402
import sfx_metrics as M  # noqa: E402

PROFILES = {
    "oneshot": dict(mono=True, min_s=0.010, warn_s=3.0, max_lead_ms=5.0, mode="momentary", loop=False),
    "ui": dict(mono=False, min_s=0.005, warn_s=2.0, max_lead_ms=5.0, mode="momentary", loop=False),
    "whoosh": dict(mono=True, min_s=0.050, warn_s=5.0, max_lead_ms=20.0, mode="momentary", loop=False),
    "loop": dict(mono=False, min_s=1.0, warn_s=120.0, max_lead_ms=None, mode="integrated", loop=True),
}

ROBLOX_MAX_RATE = 48000          # create.roblox.com/docs/audio/assets
ROBLOX_MAX_SECONDS = 7 * 60      # "less than 7 minutes"
ROBLOX_MAX_BYTES = 20 * 1024 * 1024
STORE_SFX_MAX_SECONDS = 10.0     # Creator Store public sound effects must be < 10 s


OTHER_WORDS = ("sweet", "whistle", "ping", "tick", "ui", "crowd", "whoosh", "windup", "passby", "toss",
               "rattle", "roar", "swell", "ohh", "confirm", "cord")
TIER_ORDERS = (("soft", "firm", "hard"), ("light", "medium", "heavy"), ("touch", "stuff"))


def role_for(path: str, a) -> str:
    """hit | sub | other. An explicit --role wins, then the manifest, then the file name."""
    if a.role != "auto":
        return a.role
    base = os.path.basename(path).lower()
    for row in getattr(a, "_manifest_rows", []):
        f = str(row.get("file", ""))
        if f and os.path.abspath(path).replace("\\", "/").endswith(f.replace("\\", "/").lstrip("./")):
            r = str(row.get("role", "")).lower()
            if "sub" in r:
                return "sub"
            return "hit" if r == "contact" else "other"
    words = re.split(r"[^a-z]+", os.path.splitext(base)[0])
    if "sub" in words:
        return "sub"
    if any(w.startswith(o) for w in words for o in OTHER_WORDS):
        return "other"
    return "hit"


def craft_checks(rep, x, rate, role, a):
    """WARN-only craft lines. Returns the measurements (also for --json)."""
    hit = int(a.hit_ms * rate / 1000) if a.hit_ms is not None else None
    m = M.summary(x, rate, hit)
    rep.craft = {"role": role, **m}
    if role == "other":
        return
    if role == "hit":
        v = m["phone_loss_db"]
        if v < M.PHONE_MAX_LOSS_DB:
            rep.add("WARN", "phone", f"{v:.1f} dB after a 300 Hz high-pass (limit {M.PHONE_MAX_LOSS_DB:g}): on a phone the hit "
                    "nearly vanishes; add an attack layer above 1.5 kHz or bass_harmonics (render_sfx.py)")
        else:
            rep.add("PASS", "phone", f"{v:.1f} dB after a 300 Hz high-pass (limit {M.PHONE_MAX_LOSS_DB:g})")
        v = m["hf_attack_ms"]
        if not math.isfinite(v) or v > M.ATTACK_MAX_MS:
            rep.add("WARN", "attack", f"{v:.1f} ms to climb 10 dB above 1.5 kHz (max {M.ATTACK_MAX_MS:g}): soft "
                    "attack; let one dry layer own it, check fades and low-passes")
        else:
            rep.add("PASS", "attack", f"{v:.1f} ms above 1.5 kHz (max {M.ATTACK_MAX_MS:g})")
    v = m["crest_db"]
    if v < M.CREST_MIN_DB:
        rep.add("WARN", "crest", f"{v:.1f} dB (< {M.CREST_MIN_DB:g}): a flat wall with no transient (over-driven, limited, or a bare tone); drive less or add an attack layer")
    elif v > M.CREST_MAX_DB:
        rep.add("WARN", "crest", f"{v:.1f} dB (> {M.CREST_MAX_DB:g}): a click with little body; it will sit under -18 LUFS "
                "(peak-limited). Thicken the body layer, do not push a limiter")
    else:
        rep.add("PASS", "crest", f"{v:.1f} dB ({M.CREST_MIN_DB:g}..{M.CREST_MAX_DB:g})")
    v = m["hit_rise_db"]
    where = f"at {a.hit_ms:g} ms" if a.hit_ms is not None else "at the detected hit"
    if v < M.HIT_RISE_MIN_DB:
        rep.add("WARN", "hit-rise", f"{v:.1f} dB {where} (< {M.HIT_RISE_MIN_DB:g}): the hit does not jump out of what leads "
                "into it; dip the wind-up just before the hit")
    else:
        rep.add("PASS", "hit-rise", f"{v:.1f} dB {where} (min {M.HIT_RISE_MIN_DB:g})")
    if role == "hit":
        v, hz = m["tone_purity"], m["tone_hz"]
        if v > M.PURITY_MAX:
            rep.add("WARN", "pure-tone", f"{v * 100:.0f} % of the energy sits within 1/3 octave of {hz:.0f} Hz (max "
                    f"{M.PURITY_MAX * 100:.0f} %): a sine is the body; layer a recorded or noisy body over it")
        else:
            rep.add("PASS", "pure-tone", f"{v * 100:.0f} % near {hz:.0f} Hz (max {M.PURITY_MAX * 100:.0f} %)")
        ev = M.split_events(x, rate)
        if len(ev) >= 2:
            worst = 0.0
            for (s1, e1), (s2, e2) in zip(ev, ev[1:]):
                n = min(e1 - s1, e2 - s2, int(0.12 * rate))
                worst = max(worst, M.logmel_corr(x[s1:s1 + n], rate, x[s2:s2 + n], rate))
            rep.craft["neighbour_corr"] = round(worst, 4)
            if worst > M.NEIGHBOUR_MAX_CORR:
                rep.add("WARN", "neighbours", f"{len(ev)} hits, likeness {worst:.3f} (> {M.NEIGHBOUR_MAX_CORR}): the same hit "
                        "again; change the pitch, level or source of the second")
            else:
                rep.add("PASS", "neighbours", f"{len(ev)} hits, likeness {worst:.3f} (max {M.NEIGHBOUR_MAX_CORR})")


def take_stem(path: str) -> str:
    return re.sub(r"[_-]v\d+$", "", os.path.splitext(os.path.abspath(path))[0])


def group_checks(loaded: dict, a) -> list[dict]:
    """loaded: path -> (x, rate, role). Returns GROUP rows: variation per stem, tiers per family."""
    rows = []
    stems: dict[str, list[str]] = {}
    for p in loaded:
        stems.setdefault(take_stem(p), []).append(p)
    for stem, files in sorted(stems.items()):
        if len(files) < 2 or loaded[files[0]][2] == "other":
            continue
        worst, pair = 0.0, None
        for i in range(len(files)):
            for j in range(i + 1, len(files)):
                if os.path.splitext(files[i])[0] == os.path.splitext(files[j])[0]:
                    continue  # the same take as .wav and .ogg
                c = M.logmel_corr(loaded[files[i]][0], loaded[files[i]][1], loaded[files[j]][0], loaded[files[j]][1])
                if c >= worst:
                    worst, pair = c, (files[i], files[j])
        if pair is None:
            continue
        names = " and ".join(os.path.basename(f) for f in pair)
        bad = worst > M.VARIATION_MAX_CORR
        rows.append({"group": "variation", "name": os.path.basename(stem), "result": "WARN" if bad else "PASS",
                     "detail": f"{len(files)} takes, highest likeness {worst:.3f} ({names}); max {M.VARIATION_MAX_CORR}"
                               + (": these takes are the same sound; raise the recipe's variation or reseed" if bad else "")})
    orders = list(TIER_ORDERS)
    if a.tier_order:
        orders.insert(0, tuple(w.strip().lower() for w in a.tier_order.split(",") if w.strip()))
    fams: dict[tuple, dict[str, list[float]]] = {}
    for stem, files in stems.items():
        if loaded[files[0]][2] != "hit":
            continue
        d, base = os.path.dirname(stem), os.path.basename(stem).lower()
        parts = re.split(r"([_-])", base)
        for oi, order in enumerate(orders):
            hit = [w for w in parts if w in order]
            if len(hit) == 1:
                fam = "".join("*" if w == hit[0] else w for w in parts)
                pitches = [M.body_pitch_hz(loaded[f][0], loaded[f][1]) for f in files]
                fams.setdefault((d, fam, oi), {})[hit[0]] = pitches
                break
    for (d, fam, oi), tiers in sorted(fams.items()):
        present = [w for w in orders[oi] if w in tiers]
        if len(present) < 2:
            continue
        med = {w: float(np.median(tiers[w])) for w in present}
        bad = [f"{hv} {med[hv]:.0f} Hz > {lt} {med[lt]:.0f} Hz" for lt, hv in zip(present, present[1:])
               if med[hv] > med[lt] * M.TIER_PITCH_SLACK]
        shown = ", ".join(f"{w} {med[w]:.0f} Hz" for w in present) + " (lightest first; half a semitone of slack)"
        rows.append({"group": "tiers", "name": fam, "result": "WARN" if bad else "PASS",
                     "detail": (f"heavier is higher: {'; '.join(bad)}. Heavier = lower body pitch, more low end, longer"
                                if bad else f"body pitch never rises with weight: {shown}")})
    return rows


class Report:
    def __init__(self, path):
        self.path = path
        self.rows = []

    def add(self, status, rule, detail):
        self.rows.append({"status": status, "rule": rule, "detail": detail})

    @property
    def failed(self):
        return any(r["status"] == "FAIL" for r in self.rows)


def check_file(path: str, a) -> Report:
    rep = Report(path)
    prof = dict(PROFILES[a.profile])
    max_lead = a.max_lead_ms if a.max_lead_ms is not None else prof["max_lead_ms"]
    ext = os.path.splitext(path)[1].lower()
    lossy = ext in C.LOSSY_EXTS
    tp_max = a.tp_max if a.tp_max is not None else (C.LOSSY_TP_DBTP if lossy else C.MASTER_TP_DBTP)
    edge_db = -30.0 if lossy else C.SILENCE_DBFS

    # ---- format / container
    size = os.path.getsize(path)
    if ext == ".mp3":
        rep.add("FAIL", "format", "MP3 adds encoder/decoder delay (~1105 samples, ~25 ms at 44.1 kHz) and "
                "padding: late one-shots and clicking loops. Use WAV/FLAC (upload) or OGG.")
    elif ext not in (".wav", ".ogg", ".flac"):
        rep.add("FAIL", "format", f"{ext} is not accepted (Roblox takes .mp3 .ogg .wav .flac; we use wav/flac/ogg)")
    else:
        rep.add("PASS", "format", ext)
    if size >= ROBLOX_MAX_BYTES:
        rep.add("FAIL", "size", f"{size / 1e6:.1f} MB >= Roblox 20 MB upload limit")

    x, rate, info = C.read_audio(path)
    codec = info.get("codec")
    if ext == ".ogg" and codec not in ("vorbis", None):
        rep.add("WARN", "codec", f"ogg codec '{codec}': Roblox ogg support is documented, Opus-in-ogg is UNVERIFIED; use Vorbis")
    if not np.all(np.isfinite(x)):
        rep.add("FAIL", "finite", "NaN or Inf samples")
        return rep

    # ---- sample rate
    if rate > ROBLOX_MAX_RATE:
        rep.add("FAIL", "sample-rate", f"{rate} Hz > 48000 Hz Roblox maximum")
    elif rate in (44100, 48000):
        rep.add("PASS", "sample-rate", f"{rate} Hz")
    else:
        rep.add("WARN", "sample-rate", f"{rate} Hz: use 48000 (or 44100); lower rates lose the transient's top end")

    # ---- channels
    ch = x.shape[1]
    if prof["mono"] and ch != 1:
        corr = np.corrcoef(x[:, 0], x[:, 1])[0, 1] if ch == 2 and np.std(x) > 0 else float("nan")
        rep.add("FAIL", "channels", f"{ch} channels; positional (3D) sounds must be mono (L/R corr {corr:.2f}). "
                "process_sfx.py downmixes to mono by default")
    elif ch > 2:
        rep.add("FAIL", "channels", f"{ch} channels; game SFX are mono or stereo")
    else:
        rep.add("PASS", "channels", "mono" if ch == 1 else "stereo")

    # ---- length
    dur = x.shape[0] / rate
    if dur < prof["min_s"]:
        rep.add("FAIL", "length", f"{dur * 1000:.1f} ms is shorter than {prof['min_s'] * 1000:.0f} ms")
    elif dur >= ROBLOX_MAX_SECONDS:
        rep.add("FAIL", "length", f"{dur:.1f} s >= Roblox 7 min limit")
    elif a.distribute and dur >= STORE_SFX_MAX_SECONDS:
        rep.add("FAIL", "length", f"{dur:.2f} s: Creator Store sound effects must be < 10 s")
    elif dur > (a.max_seconds or prof["warn_s"]):
        rep.add("WARN", "length", f"{dur:.2f} s is long for this profile (> {a.max_seconds or prof['warn_s']} s)")
    else:
        rep.add("PASS", "length", f"{dur * 1000:.0f} ms")

    peak = float(np.max(np.abs(x)))
    if peak < C.db_to_lin(-80):
        rep.add("FAIL", "signal", "file is silent")
        return rep

    # ---- clipping: runs of >= 3 consecutive samples at full scale, or any sample at full scale
    a_abs = np.max(np.abs(x), axis=1)
    full = a_abs >= 0.9990
    run, longest = 0, 0
    for v in full:
        run = run + 1 if v else 0
        longest = max(longest, run)
    if longest >= 3:
        rep.add("FAIL", "clipping", f"{int(full.sum())} samples at full scale, longest run {longest}")
    elif full.any():
        rep.add("FAIL", "clipping", f"{int(full.sum())} samples at >= -0.01 dBFS (no headroom)")
    else:
        rep.add("PASS", "clipping", f"sample peak {C.lin_to_db(peak):.2f} dBFS")

    # ---- true peak
    tp = C.true_peak_dbtp(x, rate)
    if tp > tp_max + 0.05:
        why = "decoded lossy file" if lossy else "master goes into Roblox's encoder; overshoot needs headroom"
        rep.add("FAIL", "true-peak", f"{tp:.2f} dBTP > {tp_max} dBTP ({why})")
    else:
        rep.add("PASS", "true-peak", f"{tp:.2f} dBTP (max {tp_max})")

    # ---- DC offset
    # A constant offset shows in the median (robust); a short asymmetric thump has a small non-zero
    # mean but a ~0 median, so it is not flagged. A gross mean (> 5x the limit) fails either way.
    med = float(np.max(np.abs(np.median(x, axis=0))))
    mean = float(np.max(np.abs(x.mean(axis=0))))
    if med > a.max_dc or mean > 5 * a.max_dc:
        rep.add("FAIL", "dc-offset", f"median {med:.4f} ({C.lin_to_db(med + 1e-12):.1f} dBFS), mean {mean:.4f} "
                f"> {a.max_dc}: remove DC (process_sfx.py)")
    else:
        rep.add("PASS", "dc-offset", f"median {med:.5f}, mean {mean:.5f}")

    # ---- loudness
    target, tol = a.target, a.tolerance
    if prof["mode"] == "momentary":
        L = C.momentary_max_lufs(x, rate)
        unit = "LUFS-M max"
    else:
        L = C.integrated_lufs(x, rate)
        unit = "LUFS-I"
    peak_limited = tp >= C.MASTER_TP_DBTP - a.peak_limited_db
    if not math.isfinite(L):
        rep.add("FAIL", "loudness", f"{unit} not measurable (all blocks gated)")
    elif abs(L - target) <= tol:
        rep.add("PASS", "loudness", f"{L:.1f} {unit} (target {target} +/- {tol})")
    elif L < target - tol and peak_limited and prof["mode"] == "momentary":
        rep.add("PASS", "loudness", f"{L:.1f} {unit}: below target but peak-limited (TP {tp:.1f} dBTP); "
                "as loud as it can be without a limiter")
    else:
        rep.add("FAIL", "loudness", f"{L:.1f} {unit} outside {target} +/- {tol}")

    # ---- timing: leading silence (sync), trailing silence
    if max_lead is not None:
        on = C.onset_index(x, rel_db=-40.0, abs_db=-50.0, rate=rate)
        lead_ms = on / rate * 1000
        if lead_ms > max_lead:
            rep.add("FAIL", "lead-silence", f"{lead_ms:.1f} ms before the sound starts (max {max_lead} ms): it will play late")
        else:
            rep.add("PASS", "lead-silence", f"{lead_ms:.1f} ms")
    if not prof["loop"]:
        off = C.offset_index(x, rel_db=-60.0, abs_db=-70.0)
        trail_ms = (x.shape[0] - off) / rate * 1000
        if trail_ms > a.max_trail_ms:
            rep.add("WARN", "trail-silence", f"{trail_ms:.0f} ms of silence at the end (trim it)")
        else:
            rep.add("PASS", "trail-silence", f"{trail_ms:.0f} ms")

    # ---- clicks
    edge = C.db_to_lin(edge_db)
    n2 = max(1, int(0.002 * rate))
    if prof["loop"]:
        jump = float(np.max(np.abs(x[0] - x[-1])))
        r_head = float(np.sqrt(np.mean(x[: int(0.05 * rate)] ** 2)))
        r_tail = float(np.sqrt(np.mean(x[-int(0.05 * rate):] ** 2)))
        ratio_db = abs(C.lin_to_db(r_head + 1e-12) - C.lin_to_db(r_tail + 1e-12))
        local = float(np.median(np.abs(np.diff(x[-n2:], axis=0)))) * 8 + 1e-4
        if jump > max(local, 0.02) or ratio_db > 3.0:
            rep.add("FAIL", "loop-seam", f"end->start jump {jump:.4f}, head/tail RMS differ {ratio_db:.1f} dB")
        else:
            rep.add("PASS", "loop-seam", f"jump {jump:.4f}, RMS diff {ratio_db:.1f} dB")
    else:
        first = float(np.max(np.abs(x[0])))
        if first > edge:
            rep.add("FAIL", "start-click", f"first sample {C.lin_to_db(first):.1f} dBFS (> {edge_db} dBFS): add a 1 ms fade-in")
        elif first > C.db_to_lin(C.SILENCE_DBFS):
            rep.add("WARN", "start-click", f"first sample {C.lin_to_db(first):.1f} dBFS (codec pre-echo; master is clean?)")
        else:
            rep.add("PASS", "start-click", f"first sample {C.lin_to_db(first + 1e-12):.0f} dBFS")
        last = float(np.max(np.abs(x[-1])))
        tail_rms = float(np.sqrt(np.mean(x[-n2:] ** 2)))
        if last > edge or tail_rms > C.db_to_lin(-40 if not lossy else -30):
            rep.add("FAIL", "end-click", f"ends at {C.lin_to_db(last + 1e-12):.1f} dBFS, last 2 ms RMS "
                    f"{C.lin_to_db(tail_rms + 1e-12):.1f} dBFS: cut mid-sound; add a fade-out")
        else:
            rep.add("PASS", "end-click", f"last sample {C.lin_to_db(last + 1e-12):.0f} dBFS")
    role = "hit" if a.hit_ms is not None and a.role == "auto" else role_for(path, a)
    if not a.no_craft and (a.profile == "oneshot" or a.hit_ms is not None):
        craft_checks(rep, x, rate, role, a)
    rep.audio = (x, rate, role)
    rep.measure = {"rate": rate, "channels": ch, "duration_s": round(dur, 4), "loudness": round(L, 2) if math.isfinite(L) else None,
                   "loudness_unit": unit, "true_peak_dbtp": round(tp, 2), "sample_peak_dbfs": round(C.lin_to_db(peak), 2)}
    return rep


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("files", nargs="+")
    ap.add_argument("--profile", choices=sorted(PROFILES), default="oneshot")
    ap.add_argument("--target", type=float, default=-18.0, help="LUFS (momentary-max or integrated by profile)")
    ap.add_argument("--tolerance", type=float, default=1.0, help="LU either side of the target")
    ap.add_argument("--tp-max", type=float, default=None,
                    help="max true peak dBTP (default -2 for wav/flac masters, -1 for decoded ogg)")
    ap.add_argument("--peak-limited-db", type=float, default=0.5,
                    help="a one-shot whose TP is within this many dB of -2 dBTP may sit below the loudness window")
    ap.add_argument("--max-lead-ms", type=float, default=None)
    ap.add_argument("--max-trail-ms", type=float, default=150.0)
    ap.add_argument("--max-dc", type=float, default=0.002, help="max |mean| (0.002 = -54 dBFS)")
    ap.add_argument("--max-seconds", type=float, default=None, help="WARN above this length")
    ap.add_argument("--distribute", action="store_true", help="also apply the Creator Store < 10 s rule")
    ap.add_argument("--no-craft", action="store_true", help="skip the craft checks (phone, attack, crest, ...)")
    ap.add_argument("--role", choices=["auto", "hit", "sub", "other"], default="auto",
                    help="which craft checks apply (auto: from --manifest or the file name)")
    ap.add_argument("--manifest", help="a manifest.json whose rows have file + role (docs/art/sfx/manifest.json)")
    ap.add_argument("--hit-ms", type=float, default=None,
                    help="where the hit sits in a file with a pre-roll (wind-up into a hit); from *.render.json")
    ap.add_argument("--tier-order", help="tier words in file names, lightest first, e.g. light,medium,heavy")
    ap.add_argument("--quiet", action="store_true", help="print only failures and RESULT lines")
    ap.add_argument("--json", help="write a JSON report here")
    a = ap.parse_args(argv)

    a._manifest_rows = []
    if a.manifest:
        man = json.load(open(a.manifest))
        a._manifest_rows = man.get("files", []) if isinstance(man, dict) else man

    code = 0
    out = []
    loaded = {}
    for f in a.files:
        try:
            rep = check_file(f, a)
        except Exception as e:  # unreadable / corrupt
            print(f"ERROR {f}: {e}")
            out.append({"file": f, "result": "ERROR", "error": str(e)})
            code = max(code, 2)
            continue
        res = "FAIL" if rep.failed else "PASS"
        if res == "FAIL":
            code = max(code, 1)
        for r in rep.rows:
            if not a.quiet or r["status"] != "PASS":
                print(f"  {r['status']:4s} {r['rule']:14s} {r['detail']}")
        print(f"RESULT: {res}  {f}")
        out.append({"file": f, "result": res, "rows": rep.rows, "measure": getattr(rep, "measure", None),
                    "craft": getattr(rep, "craft", None)})
        if hasattr(rep, "craft") and hasattr(rep, "audio"):
            loaded[f] = rep.audio
    groups = group_checks(loaded, a) if len(loaded) > 1 else []
    for g in groups:
        if not a.quiet or g["result"] != "PASS":
            print(f"GROUP: {g['result']:4s} {g['group']:9s} {g['name']}: {g['detail']}")
    n_fail = sum(1 for o in out if o["result"] != "PASS")
    n_warn = sum(1 for o in out for r in o.get("rows", []) if r["status"] == "WARN") + sum(g["result"] == "WARN" for g in groups)
    if a.json:
        with open(a.json, "w") as fh:
            json.dump(out + groups, fh, indent=1)
    print(f"SUMMARY: {len(out) - n_fail} passed, {n_fail} failed/errored of {len(out)}"
          + (f"; {n_warn} warnings" if n_warn else ""))
    return code


if __name__ == "__main__":
    sys.exit(main())
