#!/usr/bin/env python3
"""Listening reels, pass 1 then pass 2 per event, level-matched (the skill's make_reel.py --match-level), with cue
sheets, into pass2/reels/. Also a "phone" copy of each reel through a 300 Hz high-pass (a rough phone-speaker
stand-in: listen to it on good headphones to hear what a phone keeps).

  python3 docs/art/sfx/pass2/src/reels.py"""
import glob
import os
import subprocess
import sys

from measure import P1_OF
from p2common import C, P1, P2, SKILL, SR, hp

REELS = [("reel_A_contact", ["receive_soft", "receive_firm", "receive_hard", "dig", "set_clean", "set_perfect", "spike_light",
                             "spike_heavy", "spike_sub", "block_touch", "block_stuff", "serve_float", "serve_jump"]),
         ("reel_B_floor_net_whoosh_ui", ["bounce", "dive_land", "net_rattle", "tape_ping", "let_cord", "windup", "passby",
                                         "ui_tick", "ui_confirm", "ui_error"]),
         ("reel_C_whistle_crowd", ["whistle_short", "whistle_long", "whistle_double", "crowd_bed", "crowd_swell", "crowd_roar", "crowd_ohh"])]
NEW = {"set_perfect": "pass 1 had none: its set_clean", "serve_jump": "pass 1 had none: its spike_light", "ui_error": "pass 1 had none: its ui_pop"}


def main():
    out = os.path.join(P2, "reels")
    os.makedirs(out, exist_ok=True)
    folder = {}
    for d in sorted(os.listdir(P2)):
        for f in glob.glob(os.path.join(P2, d, "*.wav")):
            folder[os.path.basename(f)] = f
    for name, events in REELS:
        args = [sys.executable, os.path.join(SKILL, "make_reel.py"), "--out", os.path.join(out, name), "--match-level", "--gap", "0.6",
                "--section-gap", "1.2"]
        for e in events:
            p1 = sorted(glob.glob(os.path.join(P1, P1_OF[e] + "*.wav")))
            p2 = sorted(f for b, f in folder.items() if b.startswith(e) and "sources" not in f)
            args += ["--section", f"{e} PASS 1" + (f" ({NEW[e]})" if e in NEW else "")] + p1
            args += ["--section", f"{e} PASS 2"] + p2
        r = subprocess.run(args, capture_output=True, text=True)
        print(r.stdout.splitlines()[0] if r.stdout else r.stderr)
        x, rate, _ = C.read_audio(os.path.join(out, name + ".wav"))
        y = hp(x[:, 0], 300.0, 4)[:, None]
        C.write_wav(os.path.join(out, name + "_phone300.wav"), y, SR, 16)
        C.write_ogg(os.path.join(out, name + "_phone300.ogg"), y, SR)
        os.remove(os.path.join(out, name + "_phone300.wav"))
        os.remove(os.path.join(out, name + ".wav"))  # the OGG + cue sheet are enough to listen; keeps the repo small


if __name__ == "__main__":
    main()
