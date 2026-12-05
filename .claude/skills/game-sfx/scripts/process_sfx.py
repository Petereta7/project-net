#!/usr/bin/env python3
"""Make raw or downloaded sounds game-ready: mono, 48 kHz, DC removed, silence trimmed, faded,
loudness-normalised with true-peak headroom (-2 dBTP), written as WAV (upload master) + OGG, plus optional
pitch / gain variants and a manifest the other scripts read.

  python3 process_sfx.py IN/*.wav --out OUT/                         # one-shot defaults
  python3 process_sfx.py crowd.wav --profile loop --out OUT/           # beds: integrated, no trim/fades
  python3 process_sfx.py hit.wav --pitch-variants=-1,1 --gain-variants=-2 --out OUT/
  python3 process_sfx.py whoosh.flac --target -18 --limit --name passby --out OUT/

Order: decode -> mono (unless --keep-stereo / loop --stereo) -> resample -> DC removal (mean + 20 Hz HPF)
-> trim (one-shots) -> fades -> normalise (gain capped at -1 dBTP, or --limit) -> variants -> write.
Inputs are never modified. Every output gets a row in OUT/manifest.json (source, licence fields, measures).
"""

from __future__ import annotations

import argparse
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sfx_common as C  # noqa: E402


def process_one(path: str, a) -> list[dict]:
    x, rate, info = C.read_audio(path)
    src_meas = C.measure(x, rate)
    loop = a.profile == "loop"
    keep_stereo = a.keep_stereo or (loop and a.stereo)
    if not keep_stereo:
        x = C.to_mono(x)
    x = C.resample(x, rate, a.rate)
    rate = a.rate
    if not (loop and a.loop_xfade > 0):
        x = C.remove_dc(x, rate, a.hpf, circular=loop)
    if not loop and not a.no_trim:
        x = C.trim(x, rate, pre_ms=a.pre_ms, post_ms=a.fade_out, head_rel_db=a.head_db, tail_rel_db=a.tail_db)
        if x.shape[0] == 0:
            raise RuntimeError("nothing left after trimming (is the file silent?)")
    if not loop:
        x = C.fade(x, rate, a.fade_in, a.fade_out)
    elif a.loop_xfade > 0:
        # make the file loop: overlap the last `loop_xfade` s onto the head with an equal-power crossfade
        m = int(a.loop_xfade * rate)
        if x.shape[0] <= 2 * m:
            raise RuntimeError("file too short for --loop-xfade")
        head, tail = x[:m], x[-m:]
        ang = np.linspace(0, np.pi / 2, m)[:, None]
        x = x[: x.shape[0] - m].copy()
        x[:m] = head * np.sin(ang) + tail * np.cos(ang)
        x = C.remove_dc(x, rate, a.hpf, circular=True)
    mode = "integrated" if loop else "momentary"
    stem = a.name or os.path.splitext(os.path.basename(path))[0]
    outs = []
    pitch_list = [0.0] + [float(s) for s in (a.pitch_variants.split(",") if a.pitch_variants else []) if s.strip()]
    gain_list = [0.0] + [float(s) for s in (a.gain_variants.split(",") if a.gain_variants else []) if s.strip()]
    for st in pitch_list:
        y0 = C.pitch_shift_resample(x, st) if st else x
        if st and not loop:
            y0 = C.fade(y0, rate, a.fade_in, a.fade_out)
        y_norm, note = C.normalize(y0, rate, a.target, mode=mode, tp_ceiling_db=a.tp, use_limiter=a.limit)
        for g in gain_list:
            y = y_norm * C.db_to_lin(g) if g else y_norm
            suffix = ""
            if st:
                suffix += f"_p{'+' if st > 0 else '-'}{abs(st):g}st"
            if g:
                suffix += f"_g{'+' if g > 0 else '-'}{abs(g):g}db"
            os.makedirs(a.out, exist_ok=True)
            wav = os.path.join(a.out, f"{stem}{suffix}.wav")
            C.write_wav(wav, y, rate, a.bits)
            ogg = None
            if not a.no_ogg:
                o = os.path.join(a.out, f"{stem}{suffix}.ogg")
                if C.write_ogg(o, y, rate, a.ogg_quality):
                    ogg = o
            m = C.measure(y, rate)
            row = {
                "file": wav, "ogg": ogg, "source": os.path.abspath(path), "profile": a.profile,
                "pitch_st": st, "gain_db": g, "rate": rate, "channels": int(y.shape[1]),
                "duration_s": round(m["duration_s"], 4),
                "momentary_max_lufs": round(m["momentary_max_lufs"], 2),
                "integrated_lufs": round(m["integrated_lufs"], 2) if np.isfinite(m["integrated_lufs"]) else None,
                "true_peak_dbtp": round(m["true_peak_dbtp"], 2),
                "normalise_gain_db": round(note["gain_db"], 2), "peak_limited": note["peak_limited"],
                "limited": note["limited"],
                "source_measure": {k: (round(v, 2) if np.isfinite(v) else None) for k, v in src_meas.items()},
                "licence": a.licence, "origin_url": a.origin, "author": a.author,
            }
            outs.append(row)
            loud = row["integrated_lufs"] if loop else row["momentary_max_lufs"]
            flag = " (peak-limited)" if note["peak_limited"] else (" (limited)" if note["limited"] else "")
            print(f"{os.path.basename(wav):34s} {row['duration_s'] * 1000:7.0f} ms  {loud} LUFS-{'I' if loop else 'M'}  "
                  f"TP {row['true_peak_dbtp']} dBTP{flag}")
    return outs


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("files", nargs="+")
    ap.add_argument("--out", required=True)
    ap.add_argument("--profile", choices=["oneshot", "loop"], default="oneshot")
    ap.add_argument("--name", help="output stem (single input only)")
    ap.add_argument("--rate", type=int, default=48000, choices=[44100, 48000])
    ap.add_argument("--bits", type=int, default=16, choices=[16, 24])
    ap.add_argument("--target", type=float, default=-18.0, help="LUFS: momentary-max (oneshot) / integrated (loop)")
    ap.add_argument("--tp", type=float, default=C.MASTER_TP_DBTP,
                    help="true-peak ceiling dBTP (-2: the upload is re-encoded by Roblox, EBU Tech 3344)")
    ap.add_argument("--limit", action="store_true", help="look-ahead limit instead of lowering gain when TP > ceiling")
    ap.add_argument("--keep-stereo", action="store_true", help="keep stereo (UI / non-positional only)")
    ap.add_argument("--stereo", action="store_true", help="loop profile: keep stereo for a non-positional bed")
    ap.add_argument("--loop-xfade", type=float, default=0.0, help="loop profile: seconds of tail crossfaded onto the head")
    ap.add_argument("--hpf", type=float, default=20.0, help="DC / rumble high-pass Hz")
    ap.add_argument("--no-trim", action="store_true")
    ap.add_argument("--pre-ms", type=float, default=0.0, help="ms kept before the detected onset")
    ap.add_argument("--head-db", type=float, default=-40.0, help="onset = first sample above peak + this dB")
    ap.add_argument("--tail-db", type=float, default=-60.0, help="end = last sample above peak + this dB")
    ap.add_argument("--fade-in", type=float, default=1.0, help="ms (keep <= 2 so the transient survives)")
    ap.add_argument("--fade-out", type=float, default=15.0, help="ms")
    ap.add_argument("--pitch-variants", help="comma list of semitones, e.g. -1,1 (tape-style, like PlaybackSpeed)")
    ap.add_argument("--gain-variants", help="comma list of dB, e.g. -2,-4")
    ap.add_argument("--no-ogg", action="store_true")
    ap.add_argument("--ogg-quality", type=float, default=6.0)
    ap.add_argument("--licence", default="", help="e.g. 'CC0-1.0', 'own-synth', 'Sonniss GDC 2024 licence'")
    ap.add_argument("--origin", default="", help="source URL or 'synth_sfx.py <args>'")
    ap.add_argument("--author", default="")
    a = ap.parse_args(argv)
    if a.name and len(a.files) > 1:
        ap.error("--name needs a single input")
    rows = []
    for f in a.files:
        rows += process_one(f, a)
    man = os.path.join(a.out, "manifest.json")
    old = []
    if os.path.exists(man):
        try:
            old = json.load(open(man))
        except Exception:
            old = []
    keep = [r for r in old if r.get("file") not in {r2["file"] for r2 in rows}]
    with open(man, "w") as fh:
        json.dump(keep + rows, fh, indent=1)
    print(f"manifest: {man} ({len(rows)} new rows)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
