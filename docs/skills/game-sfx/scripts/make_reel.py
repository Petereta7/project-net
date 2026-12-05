#!/usr/bin/env python3
"""Build a listening reel for the human: sections of files separated by silence, an optional soft
marker tick before each section, a cue sheet (.txt) with start times, WAV + OGG.

  python3 make_reel.py --out OUT/reel --section "Receive" OUT/receive_v*.wav --section "Spike" OUT/spike_v*.wav
  python3 make_reel.py --out OUT/ab --ab A=OUT/spike_a.wav B=OUT/spike_b.wav --repeat 3

--ab makes a level-matched A/B reel (each option normalised to the same momentary-max, so the louder
one does not win by being louder), alternating A B A B ... with the letters in the cue sheet.
Files keep their mastered levels in section mode (that is how they ship), unless --match-level.
"""

from __future__ import annotations

import argparse
import glob
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sfx_common as C  # noqa: E402

SR = 48000


def load(path, match_level, target):
    x, rate, _ = C.read_audio(path)
    x = C.resample(C.to_mono(x), rate, SR)[:, 0]
    if match_level:
        y, _ = C.normalize(x[:, None], SR, target, mode="momentary", tp_ceiling_db=C.MASTER_TP_DBTP)
        x = y[:, 0]
    return x


def marker():
    t = np.arange(int(0.05 * SR)) / SR
    return 0.08 * np.sin(2 * np.pi * 1200 * t) * np.exp(-t / 0.01) * (1 - np.exp(-t / 0.001))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", required=True, help="output path without extension")
    ap.add_argument("--section", nargs="+", action="append", metavar=("TITLE", "FILE"),
                    help="a titled section of files (globs ok)")
    ap.add_argument("--ab", nargs="+", metavar="LABEL=FILE", help="level-matched A/B options")
    ap.add_argument("--repeat", type=int, default=2, help="A/B: rounds of A B ...")
    ap.add_argument("--gap", type=float, default=0.7, help="s between files")
    ap.add_argument("--section-gap", type=float, default=1.5, help="s between sections")
    ap.add_argument("--no-marker", action="store_true")
    ap.add_argument("--match-level", action="store_true")
    ap.add_argument("--target", type=float, default=-18.0)
    a = ap.parse_args(argv)

    pieces, cues, t = [], [], 0.0

    def add(sig, label):
        nonlocal t
        pieces.append(sig)
        cues.append(f"{t:7.2f} s  {label}")
        t += sig.size / SR

    def silence(s):
        nonlocal t
        pieces.append(np.zeros(int(s * SR)))
        t += s

    silence(0.3)
    if a.ab:
        opts = []
        for item in a.ab:
            label, path = item.split("=", 1)
            opts.append((label, path, load(path, True, a.target)))
        for r in range(a.repeat):
            for label, path, sig in opts:
                if not a.no_marker:
                    pieces.append(marker())
                    t += 0.05
                    silence(0.25)
                add(sig, f"round {r + 1}  {label}  ({os.path.basename(path)})")
                silence(a.gap)
            silence(a.section_gap - a.gap)
    for sec in a.section or []:
        title, pats = sec[0], sec[1:]
        files = sorted({p for g in pats for p in glob.glob(g)}) or pats
        if not a.no_marker:
            pieces.append(marker())
            cues.append(f"{t:7.2f} s  --- {title} ---")
            t += 0.05
            silence(0.35)
        for f in files:
            add(load(f, a.match_level, a.target), f"{title}: {os.path.basename(f)}")
            silence(a.gap)
        silence(a.section_gap - a.gap)
    y = np.concatenate(pieces)[:, None]
    tp = C.true_peak_dbtp(y, SR)
    if tp > C.MASTER_TP_DBTP:  # keep the reel itself safe through the OGG encode
        y *= C.db_to_lin(C.MASTER_TP_DBTP - tp)
    os.makedirs(os.path.dirname(os.path.abspath(a.out)) or ".", exist_ok=True)
    C.write_wav(a.out + ".wav", y, SR, 16)
    ogg = C.write_ogg(a.out + ".ogg", y, SR)
    with open(a.out + ".txt", "w") as fh:
        fh.write("\n".join(cues) + "\n")
    print(f"reel: {a.out}.wav{' + .ogg' if ogg else ''} ({y.shape[0] / SR:.1f} s), cue sheet {a.out}.txt")
    print("\n".join(cues))
    return 0


if __name__ == "__main__":
    sys.exit(main())
