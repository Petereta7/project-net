#!/usr/bin/env python3
"""Self-test for motion_preview.py and check_motion.py. Exit 0 = all pass.

  python3 selftest_motion.py [--keep DIR]

Builds synthetic sheets in a temp folder and checks that:
  - a 2x2 flipbook with a registered core and a motion spec PASSes with no sticker / drift WARN;
  - a static single-drawing layer WARNs "reads as a sticker" (W1);
  - a sheet without a motion spec FAILs (M1);
  - a flipbook whose core slides 20 % of the cell per frame WARNs anchor drift (W3);
  - a 16-cell OneShot at 0.22 s WARNs the cells a 30 fps client skips (W2), and the list is right;
  - the simulator: OneShot cell = floor(age / life x cells), Random keeps one cell, Drag halves speed every 1/Drag s,
    FlipbookFramerate caps at 30, ZOffset < 0 puts a particle behind the ball, VelocityPerpendicular lies flat,
    and the renderer writes GIF + MP4 + strip with the effect actually drawn.
"""
from __future__ import annotations

import argparse
import contextlib
import io
import json
import os
import shutil
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_motion as C  # noqa: E402
import motion_preview as M  # noqa: E402

FAILS: list[str] = []


def ok(cond, what):
    print(("  ok    " if cond else "  FAIL  ") + what)
    if not cond:
        FAILS.append(what)


def sheet(path, cols, centres_radii, size=1024):
    """White discs with a dark rim, one per cell: centres_radii = [(cx, cy, r) in cell fractions]."""
    im = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    d = ImageDraw.Draw(im)
    cw = size // cols
    for k, (cx, cy, r) in enumerate(centres_radii):
        row, col = divmod(k, cols)
        x, y, rr = col * cw + cx * cw, row * cw + cy * cw, r * cw
        d.ellipse([x - rr - 4, y - rr - 4, x + rr + 4, y + rr + 4], fill=(31, 58, 147, 255))
        d.ellipse([x - rr, y - rr, x + rr, y + rr], fill=(230, 240, 255, 255))
    im.save(path)


def run_check(target):
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        code = C.run([target])
    return code, buf.getvalue()


def layer(**kw):
    base = {"Name": "main", "FlipbookLayout": "Grid2x2", "FlipbookMode": "OneShot", "Lifetime": 0.24, "EmitAt": 0,
            "Count": 1, "Size": [[0, 2], [1, 3]], "Transparency": [[0, 0], [1, 0.5]], "LightEmission": 0,
            "ZOffset": -1}
    base.update(kw)
    return base


def spec(layers, **touch):
    t = {"title": "selftest", "contact": [0, 6, 0], "v_out": [1, -0.3, 0], "ball_speed": 60, "layers": layers}
    t.update(touch)
    return {"schema": M.SCHEMA, "touches": {"t": t}}


def write(path, obj):
    with open(path, "w") as f:
        json.dump(obj, f)


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--keep", help="write the test files here and keep them")
    a = ap.parse_args(argv)
    root = a.keep or tempfile.mkdtemp(prefix="motion_selftest_")
    os.makedirs(root, exist_ok=True)
    try:
        # ---------------- check_motion
        print("check_motion")
        good = os.path.join(root, "good")
        os.makedirs(good, exist_ok=True)
        sheet(os.path.join(good, "grow_2x2.png"), 2, [(0.5, 0.5, r) for r in (0.12, 0.22, 0.3, 0.36)])
        write(os.path.join(good, "grow_2x2.motion.json"), spec([layer(Texture="grow_2x2.png")]))
        code, out = run_check(good)
        ok(code == 0 and "W1" not in out and "W3" not in out and out.startswith("PASS"),
           "registered 2x2 flipbook with a <sheet>.motion.json: PASS, no sticker / drift WARN")

        static = os.path.join(root, "static")
        os.makedirs(static, exist_ok=True)
        sheet(os.path.join(static, "dot.png"), 1, [(0.5, 0.5, 0.3)], size=256)
        sheet(os.path.join(static, "same_2x2.png"), 2, [(0.5, 0.5, 0.3)] * 4)
        write(os.path.join(static, "motion.json"), spec([
            layer(Name="dot", Texture="dot.png", FlipbookLayout="None", Size=[[0, 1], [1, 2]]),
            layer(Name="held", Texture="same_2x2.png"),
            layer(Name="moving", Texture="dot.png", FlipbookLayout="None", Speed=[10, 10]),
        ]))
        code, out = run_check(static)
        w1 = [ln for ln in out.splitlines() if "W1" in ln]
        ok(code == 0 and any("layer dot" in ln for ln in w1) and any("layer held" in ln for ln in w1),
           "single drawing that only scales / fades WARNs 'reads as a sticker' (no flipbook, and a one-drawing 2x2)")
        ok(not any("layer moving" in ln for ln in w1), "the same drawing with Speed is not a sticker")
        ok(all("reads as a sticker" in ln for ln in w1), "W1 says 'reads as a sticker'")

        missing = os.path.join(root, "missing")
        os.makedirs(missing, exist_ok=True)
        sheet(os.path.join(missing, "orphan_2x2.png"), 2, [(0.5, 0.5, 0.3)] * 4)
        sheet(os.path.join(missing, "orphan_2x2_preview.png"), 2, [(0.5, 0.5, 0.3)] * 4)  # previews are skipped
        code, out = run_check(missing)
        ok(code == 1 and "M1 orphan_2x2.png: no motion spec" in out and "orphan_2x2_preview" not in out,
           "a sheet with no motion spec FAILs (M1); its preview PNG is not counted as a texture")
        code, out = run_check(os.path.join(missing, "orphan_2x2.png"))
        ok(code == 1 and "M1" in out, "the same FAIL when the sheet is given on its own")

        drift = os.path.join(root, "drift")
        os.makedirs(drift, exist_ok=True)
        sheet(os.path.join(drift, "slide_2x2.png"), 2, [(0.3 + 0.13 * k, 0.5, 0.15 + 0.01 * k) for k in range(4)])
        write(os.path.join(drift, "motion.json"), spec([layer(Texture="slide_2x2.png")]))
        code, out = run_check(drift)
        ok(code == 0 and "W3" in out and "1->2 13%" in out, "a core sliding 13 % of the cell per frame WARNs drift (W3)")

        skip = os.path.join(root, "skip")
        os.makedirs(skip, exist_ok=True)
        sheet(os.path.join(skip, "burst_4x4.png"), 4, [(0.5, 0.5, 0.08 + 0.02 * k) for k in range(16)])
        write(os.path.join(skip, "motion.json"), spec([layer(Texture="burst_4x4.png", FlipbookLayout="Grid4x4",
                                                             Lifetime=0.22)]))
        code, out = run_check(skip)
        # ages 0, 33.3, 66.7, ... ms over 13.75 ms cells -> cells 1, 3, 5, 8, 10, 13, 15 shown
        ok("W2" in out and "never draws cells 2,4,6-7,9,11-12,14,16" in out and "skips 6,12" in out,
           "16-cell OneShot at 0.22 s lists the cells a 30 fps (and 60 fps) client skips (W2)")

        # ---------------- simulator
        print("motion_preview")
        sp = M.load_spec(os.path.join(good, "grow_2x2.motion.json"))
        sc = M.Scene(sp["touches"]["t"], sp["dir"], 320, 200)
        cells = {}
        for k, t, parts in sc.simulate():
            for p in parts:
                cells[k] = M.Scene.cell_at(p)
        exp = {k: min(int((k / 60) / 0.24 * 4), 3) for k in cells}
        ok(cells == exp and set(cells.values()) == {0, 1, 2, 3}, "OneShot cell = floor(age / life x cells)")

        t2 = spec([layer(Texture="grow_2x2.png", FlipbookMode="Random", Count=6, Lifetime=0.3),
                   layer(Name="drag", Texture="grow_2x2.png", Speed=[20, 20], Drag=10, Lifetime=0.3,
                         FlipbookFramerate=[60, 60], FlipbookMode="Loop")])["touches"]["t"]
        sc = M.Scene(t2, good, 320, 200)
        first, speeds, fps = {}, {}, set()
        for k, t, parts in sc.simulate():
            for p in parts:
                if p.layer.name == "main":
                    first.setdefault(id(p), set()).add(M.Scene.cell_at(p))
                else:
                    speeds[k] = float(np.linalg.norm(p.vel))
                    fps.add(p.fps)
        ok(all(len(s) == 1 for s in first.values()) and len(first) == 6, "Random: each particle keeps one cell")
        ok(abs(speeds[6] / speeds[0] - 0.5) < 0.02, f"Drag 10 halves speed in 0.1 s ({speeds[6] / speeds[0]:.3f})")
        ok(fps == {30.0}, "FlipbookFramerate 60 is capped at 30")

        # ZOffset: a particle at the ball's centre is hidden by the ball with ZOffset -1, drawn over it with +1
        def centre_alpha(zoff):
            t3 = spec([layer(Texture="grow_2x2.png", ZOffset=zoff, Size=1.0, Offset=[0, 0, 0])],
                      ball_speed=0, lead=0)["touches"]["t"]
            s3 = M.Scene(t3, good, 200, 200)
            for k, t, parts in s3.simulate():
                if k == 0:
                    A, B, _ = s3.render(t, parts)
                    return A[100, 100], B[100, 100]
        a_back, _ = centre_alpha(-1)
        a_front, _ = centre_alpha(1)
        ball = np.asarray([255, 220, 60]) / 255
        ok(a_back[2] < 0.3 and a_front[2] > 0.7 and abs(a_back[0] - a_front[0]) < 0.6 and a_back[0] > 0.5 * ball[0],
           "ZOffset -1 sits behind the ball (yellow at the centre), +1 in front (the white disc)")

        # VelocityPerpendicular on +Y lies flat: seen from 12 deg above it is much wider than tall
        t4 = spec([layer(Texture="grow_2x2.png", Orientation="VelocityPerpendicular", Direction="+Y", Speed=0.01,
                         Size=4, Offset=[0, 0, 0])], ball=False, lead=0)["touches"]["t"]
        s4 = M.Scene(t4, good, 400, 300)
        for k, t, parts in s4.simulate():
            if k == 6:
                A, B, _ = s4.render(t, parts)
                ys, xs = np.nonzero(B < 0.5)
                ok(len(xs) and (xs.max() - xs.min()) > 3 * (ys.max() - ys.min()),
                   "VelocityPerpendicular (+Y) is a flat ellipse seen from above")
                break

        # squash model: s = 1 -> half as wide, twice as tall
        ok(M.squash_scale(1.0) == (0.5, 2.0) and M.squash_scale(-1.0) == (2.0, 0.5), "Squash +-1 -> 0.5x2 / 2x0.5")

        # renderer writes everything and draws the effect
        out_dir = os.path.join(root, "render")
        res = M.render_touch("t", sp["touches"]["t"], sp["dir"], out_dir, (320, 200), quiet=True,
                             mp4=bool(shutil.which("ffmpeg")))
        names = sorted(os.path.basename(f) for f, _ in res["files"])
        want = ["t.gif", "t_slow4x.gif", "t_strip.jpg"] + (["t.mp4", "t_slow4x.mp4"] if shutil.which("ffmpeg") else [])
        ok(names == sorted(want) and all(os.path.getsize(f) > 1000 for f, _ in res["files"]),
           "render writes " + ", ".join(want))
        g = Image.open(os.path.join(out_dir, "t_slow4x.gif"))
        ok(g.n_frames == res["frames"] and g.info.get("duration") in (60, 70), "slow GIF holds each 60 Hz frame ~67 ms")
        g.seek(6 + 6)  # lead 6 frames, then 100 ms after contact
        fr = np.asarray(g.convert("RGB"), dtype=np.int16)
        g.seek(0)
        f0 = np.asarray(g.convert("RGB"), dtype=np.int16)
        ok(int((np.abs(fr - f0).sum(-1) > 60).sum()) > 2000, "the effect is visible in the rendered frames")
    finally:
        if not a.keep:
            shutil.rmtree(root, ignore_errors=True)
    print(f"\n{'PASS' if not FAILS else 'FAIL'}  selftest_motion: {len(FAILS)} failure(s)")
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
