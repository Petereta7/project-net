#!/usr/bin/env python3
"""Measure pass 2 against pass 1: check_sfx.py on every WAV and OGG, the phone test, the hit metrics, the
variation / neighbour log-mel correlations. Writes pass2/metrics.json and pass2/metrics.md, prints the table.

  python3 docs/art/sfx/pass2/src/measure.py           # exit 1 if a file fails check_sfx or a gate"""
import glob
import itertools
import json
import os
import subprocess
import sys

import numpy as np

import metrics as M
from p2common import P1, P2, SKILL

# pass-2 event -> pass-1 stem (None = new in pass 2)
P1_OF = {"receive_soft": "receive/receive_soft", "receive_firm": "receive/receive_firm", "receive_hard": "receive/receive_hard",
         "dig": "dig/dig", "set_clean": "set/set_clean", "set_perfect": "set/set_clean", "spike_light": "spike/spike_light",
         "spike_heavy": "spike/spike_heavy", "spike_sub": "spike/spike_sub", "block_touch": "block/block_touch",
         "block_stuff": "block/block_stuff", "serve_float": "serve/serve_float", "serve_jump": "spike/spike_light",
         "bounce": "bounce/bounce", "dive_land": "dive/dive_land", "net_rattle": "net/net_rattle", "tape_ping": "net/tape_ping",
         "let_cord": "net/let_cord", "windup": "whoosh/windup", "passby": "whoosh/passby", "ui_tick": "ui/ui_tick",
         "ui_confirm": "ui/ui_confirm", "ui_error": "ui/ui_pop", "whistle_short": "whistle/whistle_short",
         "whistle_long": "whistle/whistle_long", "whistle_double": "whistle/whistle_double", "crowd_bed": "crowd/crowd_bed",
         "crowd_swell": "crowd/crowd_swell", "crowd_roar": "crowd/crowd_roar", "crowd_ohh": "crowd/crowd_ohh"}
CONTACT = ["receive_soft", "receive_firm", "receive_hard", "dig", "set_clean", "set_perfect", "spike_light", "spike_heavy",
           "block_touch", "block_stuff", "serve_float", "serve_jump", "bounce"]
NEIGHBOURS = [("receive_soft", "receive_firm"), ("receive_firm", "receive_hard"), ("receive_hard", "dig"), ("set_clean", "set_perfect"),
              ("spike_light", "spike_heavy"), ("block_touch", "block_stuff"), ("serve_float", "serve_jump"), ("spike_light", "serve_jump"),
              ("receive_firm", "block_touch"), ("bounce", "receive_soft"), ("tape_ping", "let_cord")]


def med(rows, key):
    return round(float(np.median([r[key] for r in rows])), 1)


def summarise(paths):
    rows = [M.hit_metrics(M.load(p)) for p in paths]
    return {k: med(rows, k) for k in ("phone_loss_db", "hf_attack_ms", "hf_rise_ms", "crest_db", "crest_full_db", "e_lt300", "e_300_2k", "e_gt2k", "e_gt5k", "dur_ms")}


def check(man):
    """Run our check_sfx.py with each file's profile, WAV and OGG."""
    res, bad = {}, []
    by = {}
    for f in man["files"]:
        by.setdefault(f["check_profile"], []).extend([f["file"], f["ogg"]])
    for prof, files in by.items():
        rep = os.path.join(P2, f".check_{prof}.json")
        p = subprocess.run([sys.executable, os.path.join(SKILL, "check_sfx.py"), "--profile", prof, "--json", rep]
                           + [os.path.join(P2, x) for x in files], capture_output=True, text=True)
        out = p.stdout
        n_pass = sum(1 for ln in out.splitlines() if ln.startswith("RESULT") and "PASS" in ln)
        fails = [ln for ln in out.splitlines() if "FAIL" in ln]
        warns = sorted({ln.split()[1] for ln in out.splitlines() if ln.strip().startswith("WARN")})
        n_warn = sum(1 for ln in out.splitlines() if ln.strip().startswith("WARN"))
        res[prof] = dict(files=len(files), exit=p.returncode, result_pass=n_pass, fail_lines=fails[:20], warn_count=n_warn, warn_rules=warns)
        bad += fails
        if os.path.exists(rep):
            os.remove(rep)
    return res, bad


def main():
    man = json.load(open(os.path.join(P2, "manifest.json")))
    events = {}
    for f in man["files"]:
        events.setdefault(f["event"], []).append(os.path.join(P2, f["file"]))
    out = {"events": {}, "gates": []}
    lines = ["| Event | takes | phone loss dB p1 → p2 | HF attack ms p1 → p2 | crest dB p1 → p2 | < 300 Hz % p1 → p2 | > 2 kHz % p2 | max variation corr |",
             "|---|---|---|---|---|---|---|---|"]
    sig = {e: [M.load(p) for p in ps] for e, ps in events.items()}
    for e, ps in events.items():
        p2 = summarise(ps)
        p1s = sorted(glob.glob(os.path.join(P1, P1_OF[e] + "*.wav"))) if P1_OF.get(e) else []
        p1 = summarise(p1s) if p1s else None
        vc = max([M.logmel_corr(a, b) for a, b in itertools.combinations(sig[e], 2)], default=None)
        out["events"][e] = dict(takes=len(ps), pass1=p1, pass2=p2, max_variation_corr=None if vc is None else round(vc, 3))
        g = lambda k: f"{p1[k] if p1 else '–'} → {p2[k]}"  # noqa: E731
        lines.append(f"| {e} | {len(ps)} | {g('phone_loss_db')} | {g('hf_attack_ms')} | {g('crest_db')} | {g('e_lt300')} | {p2['e_gt2k']} | {'–' if vc is None else round(vc, 3)} |")
        if vc is not None and vc > 0.995:
            out["gates"].append(f"{e}: variation corr {vc:.3f} > 0.995")
        if e in CONTACT:
            if p2["phone_loss_db"] < -4.0:
                out["gates"].append(f"{e}: phone loss {p2['phone_loss_db']} dB < -4")
            if p2["hf_attack_ms"] > 15:
                out["gates"].append(f"{e}: HF attack {p2['hf_attack_ms']} ms > 15")
            if not 7 <= p2["crest_db"] <= 14:
                out["gates"].append(f"{e}: crest {p2['crest_db']} dB outside 7-14")
    out["neighbours"] = {}
    for a, b in NEIGHBOURS:
        c = max(M.logmel_corr(x, y) for x in sig[a] for y in sig[b])
        out["neighbours"][f"{a} / {b}"] = round(c, 3)
        if c > 0.98:
            out["gates"].append(f"{a} / {b}: neighbour corr {c:.3f} > 0.98")
    out["check_sfx"], bad = check(man)
    with open(os.path.join(P2, "metrics.json"), "w") as fh:
        json.dump(out, fh, indent=1)
    with open(os.path.join(P2, "metrics.md"), "w") as fh:
        fh.write("\n".join(lines) + "\n")
    print("\n".join(lines))
    print("neighbours:", out["neighbours"])
    print("check_sfx:", json.dumps(out["check_sfx"], indent=1))
    print("gates failed:", out["gates"] or "none")
    return 1 if (bad or out["gates"]) else 0


if __name__ == "__main__":
    sys.exit(main())
