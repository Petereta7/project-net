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
"""

from __future__ import annotations

import argparse
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sfx_common as C  # noqa: E402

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
    ap.add_argument("--quiet", action="store_true", help="print only failures and RESULT lines")
    ap.add_argument("--json", help="write a JSON report here")
    a = ap.parse_args(argv)

    code = 0
    out = []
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
        out.append({"file": f, "result": res, "rows": rep.rows, "measure": getattr(rep, "measure", None)})
    if a.json:
        with open(a.json, "w") as fh:
            json.dump(out, fh, indent=1)
    n_fail = sum(1 for o in out if o["result"] != "PASS")
    print(f"SUMMARY: {len(out) - n_fail} passed, {n_fail} failed/errored of {len(out)}")
    return code


if __name__ == "__main__":
    sys.exit(main())
