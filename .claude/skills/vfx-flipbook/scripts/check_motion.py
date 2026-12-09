#!/usr/bin/env python3
"""Check that every VFX texture has a motion spec, and that the spec makes it MOVE in game. PASS / FAIL with reasons.

  python3 check_motion.py PASS_FOLDER            every sheet in the folder (not previews / overview / motion/)
  python3 check_motion.py SHEET.png [...]        one or more sheets
  Options: --spec FILE (extra motion spec to read), --quiet (FAIL / WARN lines only)

Where a sheet's motion spec may live (motion_preview.py's net-motion/1 format):
  <sheet stem>.motion.json next to the sheet, or any layer in the folder's motion.json whose Texture is the sheet.

FAIL (exit 1):
  M1 a sheet has no motion spec (nobody has said how it moves, so nobody has seen it move)
  M2 a layer's Texture is missing, or a flipbook layout on a texture that is not 1024x1024 (FlipbookIncompatible)
  M3 the spec does not parse (bad enum, bad sequence)
WARN (read every one; fix it or say why it stays):
  W1 reads as a sticker: a layer is a single drawing (no flipbook frames, a one-drawing sheet, or Random = one cell per
     particle) whose only change over life is uniform scale / fade: it moves < 15 % of its size, turns < 20 deg, its
     Squash and Color do not change
  W2 a OneShot flipbook's cells are skipped on a 30 fps client (listed; emitted on a frame) and at 60 fps
  W3 anchor drift: the visible core (centroid of alpha >= 0.5) moves > 8 % of the cell between consecutive frames
     (frames eroded below 25 % of the peak's core are not judged)
  W4 the spec uses something Roblox cannot do (e.g. "Cells": Random restricted to some cells)
  W5 FlipbookFramerate above 30 (Roblox caps it)
INFO: which touches use each sheet; for RotationFrame v_out layers, the angle the art is aimed at (should be ~0 = +x).
Exit 0 = PASS (WARNs allowed), 1 = FAIL, 2 = bad input.
"""
from __future__ import annotations

import argparse
import glob
import math
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import motion_preview as M  # noqa: E402

SKIP_NAMES = ("_preview", "overview", "compare", "size_compare", "test_frame_order", "_strip.jpg")
STICKER_MOVE = 0.15  # of the particle's size
STICKER_TURN = 20.0  # deg over life
STICKER_SQUASH = 0.15
STICKER_COLOUR = 40 / 255
DRIFT = 0.08  # of the cell
CORE_MIN = 0.25  # of the peak frame's core, to judge a frame's anchor
SAME_CELL = 0.002  # mean |d alpha| below this = the same drawing


# ------------------------------------------------------------------ texture analysis

class SheetInfo:
    def __init__(self, path: str, layout=(1, 1)):
        im = np.asarray(Image.open(path).convert("RGBA"), dtype=np.float32) / 255
        self.path, self.size = path, (im.shape[1], im.shape[0])
        cols, rows = layout
        cw, ch = im.shape[1] // cols, im.shape[0] // rows
        self.cw = cw
        self.alpha = [im[r * ch:(r + 1) * ch, c * cw:(c + 1) * cw, 3] for r, c in
                      (divmod(k, cols) for k in range(cols * rows))]
        # drawing id per cell (identical cells = one drawing held)
        self.drawing = []
        reps = []
        for a in self.alpha:
            for j, b in enumerate(reps):
                if a.shape == b.shape and float(np.abs(a - b).mean()) < SAME_CELL:
                    self.drawing.append(j)
                    break
            else:
                reps.append(a)
                self.drawing.append(len(reps) - 1)
        self.n_drawings = len(reps)
        self.core = []
        for a in self.alpha:
            m = a >= 0.5
            if m.any():
                ys, xs = np.nonzero(m)
                self.core.append((xs.mean() / cw, ys.mean() / ch, float(m.mean())))
            else:
                self.core.append(None)

    def drift_pairs(self, order):
        """[(i, j, drift)] for consecutive cells i -> j (1-based) whose cores are both judged."""
        peak = max((c[2] for c in self.core if c), default=0)
        out = []
        for i, j in zip(order, order[1:]):
            a, b = self.core[i], self.core[j]
            if not a or not b or a[2] < CORE_MIN * peak or b[2] < CORE_MIN * peak:
                continue
            if self.drawing[i] == self.drawing[j]:
                continue
            out.append((i + 1, j + 1, math.hypot(a[0] - b[0], a[1] - b[1])))
        return out

    def axis_angle(self) -> float | None:
        """Counter-clockwise angle (deg, +x = 0) the art is aimed along: the alpha-weighted mean direction from its
        origin (the first frame's densest point) to the opaque art of the peak frame."""
        first = next((a for a in self.alpha if (a >= 0.5).sum() >= 10), None)
        if first is None:
            return None
        h, w = first.shape
        # origin: the centroid of the densest 5 % of the first frame (box-blurred alpha)
        blur = np.asarray(Image.fromarray((first * 255).astype(np.uint8)).resize((w // 8, h // 8), Image.BOX),
                          dtype=np.float32)
        thr = np.percentile(blur[blur > 0], 95) if (blur > 0).any() else 0
        oy, ox = np.nonzero(blur >= thr)
        ox, oy = (ox.mean() + 0.5) * 8, (oy.mean() + 0.5) * 8
        peak_k = int(np.argmax([c[2] if c else 0 for c in self.core]))
        ys, xs = np.nonzero(self.alpha[peak_k] >= 0.5)
        if len(xs) < 20:
            return None
        dx, dy = xs - ox, -(ys - oy)
        r = np.hypot(dx, dy)
        keep = r > 0.05 * w
        if not keep.any():
            return None
        mx, my = (dx[keep] / r[keep] * r[keep]).sum(), (dy[keep] / r[keep] * r[keep]).sum()
        if math.hypot(mx, my) < 0.15 * r[keep].sum():  # no dominant direction (a ring, a round puff)
            return None
        return math.degrees(math.atan2(my, mx))


_INFO: dict = {}


def sheet_info(path, layout):
    key = (path, tuple(layout))
    if key not in _INFO:
        _INFO[key] = SheetInfo(path, layout)
    return _INFO[key]


# ------------------------------------------------------------------ layer checks

def mean_abs(lo, hi):
    """E|x| for x uniform in [lo, hi]."""
    if hi <= lo:
        return abs(lo)
    if lo >= 0 or hi <= 0:
        return abs(lo + hi) / 2
    return (lo * lo + hi * hi) / (2 * (hi - lo))


def displacement(layer: dict, life: float) -> float:
    lo, hi = M.rng_pair(layer.get("Speed"), 0)
    v = (lo + hi) / 2
    drag = float(layer.get("Drag", 0))
    acc = float(np.linalg.norm(layer.get("Acceleration", [0, 0, 0])))
    dt, x, s = 1 / 600, 0.0, v
    for _ in range(int(life / dt)):
        s = s * 2.0 ** (-drag * dt)
        x += s * dt
    return x + 0.5 * acc * life * life


def check_layer(layer: dict, spec_dir: str, where: str, out: list):
    """Append ("FAIL"|"WARN"|"INFO", code, message) for one layer."""
    kind = layer.get("Kind", "particles").lower()
    name = f"{where} layer {layer.get('Name', '?')}"
    tex = M.texture_path(spec_dir, layer)
    if not tex or not os.path.isfile(tex):
        out.append(("FAIL", "M2", f"{name}: Texture {layer.get('Texture')!r} not found"))
        return
    if kind in ("trail", "beam"):
        return
    try:
        layout = M.layout_of(layer.get("FlipbookLayout", "None"))
        mode = layer.get("FlipbookMode", "OneShot")
        if mode not in M.MODES:
            raise M.SpecError(f"FlipbookMode {mode!r}")
        size_seq = M.num_seq(layer.get("Size"), 1.0)
        squash = M.num_seq(layer.get("Squash"), 0.0)
        col = M.col_seq(layer.get("Color"))
        life_lo, life_hi = M.rng_pair(layer.get("Lifetime"), 0.2)
        orient = layer.get("Orientation", "FacingCamera")
        if orient not in M.ORIENTATIONS:
            raise M.SpecError(f"Orientation {orient!r}")
    except (M.SpecError, TypeError, ValueError, IndexError) as e:
        out.append(("FAIL", "M3", f"{name}: {e}"))
        return
    n = layout[0] * layout[1]
    info = sheet_info(tex, layout)
    if n > 1 and info.size != (1024, 1024):
        out.append(("FAIL", "M2", f"{name}: FlipbookLayout {layout[0]}x{layout[1]} needs a 1024x1024 texture, "
                                  f"{os.path.basename(tex)} is {info.size[0]}x{info.size[1]} (FlipbookIncompatible)"))
        return
    fr = M.rng_pair(layer.get("FlipbookFramerate"), 0)
    if fr[1] > M.MAX_FLIPBOOK_FPS:
        out.append(("WARN", "W5", f"{name}: FlipbookFramerate {fr[1]:g} > 30: Roblox caps it at 30"))
    if layer.get("Cells"):
        out.append(("WARN", "W4", f"{name}: \"Cells\": {layer['Cells']} is not a Roblox feature: Random picks from "
                                  "every cell of the sheet. Bake these cells into their own sheet (or a Custom layout)."))

    # W1 sticker
    random_static = mode == "Random" and fr[1] <= 0
    single = n == 1 or info.n_drawings == 1 or random_static
    life = (life_lo + life_hi) / 2
    sizes = [k[1] for k in size_seq]
    mean_size = max(float(np.mean(sizes)), 1e-6)
    moved = displacement(layer, life) / mean_size
    rs = M.rng_pair(layer.get("RotSpeed"), 0)
    turn = mean_abs(*rs) * life
    sq = [k[1] for k in squash]
    sq_change = max(sq) - min(sq)
    cols = np.array([k[1] for k in col])
    col_change = float((cols.max(axis=0) - cols.min(axis=0)).max())
    changes = []
    if moved >= STICKER_MOVE:
        changes.append(f"moves {moved:.0%} of its size")
    if turn >= STICKER_TURN:
        changes.append(f"turns ~{turn:.0f} deg")
    if sq_change >= STICKER_SQUASH:
        changes.append(f"squash changes {sq_change:.2f}")
    if col_change >= STICKER_COLOUR:
        changes.append("colour changes")
    why = ("no flipbook" if n == 1 else "Random = one cell per particle" if random_static
           else f"all {n} cells are one drawing")
    if single and not changes:
        out.append(("WARN", "W1", f"{name}: reads as a sticker: a single drawing ({why}) whose only change over its "
                                  f"{life * 1000:.0f} ms life is uniform scale / fade (moves {moved:.0%} of its size, "
                                  f"turns {turn:.0f} deg, squash and colour constant). Give it Speed + Drag, RotSpeed, "
                                  "Squash over life, or real flipbook frames."))
    elif single:
        out.append(("INFO", "", f"{name}: single drawing ({why}); in motion because it " + ", ".join(changes)))

    # W2 OneShot skipped cells
    if mode == "OneShot" and n > 1:
        L_ = life_lo  # the shortest particle is the worst case
        per = L_ / n

        def shown(fps):
            ages = np.arange(0, L_ - 1e-9, 1 / fps)
            return sorted({min(int(a / L_ * n), n - 1) for a in ages})

        s30, s60 = set(shown(30)), set(shown(60))
        miss30 = [k + 1 for k in range(n) if k not in s30]
        miss60 = [k + 1 for k in range(n) if k not in s60]
        lost30 = sorted({info.drawing[k - 1] for k in miss30} - {info.drawing[k] for k in s30})
        if miss30:
            msg = (f"{name}: OneShot {n} cells in {L_ * 1000:.0f} ms = {per * 1000:.1f} ms each: a 30 fps client "
                   f"never draws cells {_ranges(miss30)} ({len(miss30)} of {n}; {len(lost30)} of "
                   f"{info.n_drawings} drawings lost), emitted on a frame")
            msg += (f"; at 60 fps it skips {_ranges(miss60)}" if miss60 else "; 60 fps shows every cell")
            out.append(("WARN", "W2", msg))
        # W3 anchor drift (sequence modes only)
    if mode in ("OneShot", "Loop", "PingPong") and n > 1 and info.n_drawings > 1:
        order = list(range(n))
        if mode == "Loop":
            order = order + [0]
        bad = [(i, j, d) for i, j, d in info.drift_pairs(order) if d > DRIFT]
        if bad:
            out.append(("WARN", "W3", f"{name}: anchor drift > {DRIFT:.0%} of the cell between frames "
                                      + ", ".join(f"{i}->{j} {d:.0%}" for i, j, d in bad)
                                      + ": the effect slides on screen unless the art is meant to travel"))
    if layer.get("RotationFrame") == "v_out" and orient == "FacingCamera":
        ang = info.axis_angle()
        if ang is not None:
            out.append(("INFO", "", f"{name}: RotationFrame v_out puts the cell's +x along the ball; the art is "
                                    f"aimed {ang:+.0f} deg (ccw) from +x (mean direction from its origin, peak frame)"))


def _ranges(ks):
    out, start, prev = [], None, None
    for k in ks:
        if start is None:
            start = prev = k
        elif k == prev + 1:
            prev = k
        else:
            out.append(f"{start}" if start == prev else f"{start}-{prev}")
            start = prev = k
    if start is not None:
        out.append(f"{start}" if start == prev else f"{start}-{prev}")
    return ",".join(out)


# ------------------------------------------------------------------ discovery

def is_texture(path: str) -> bool:
    b = os.path.basename(path)
    return b.lower().endswith(".png") and not any(s in b for s in SKIP_NAMES)


def spec_files_for(folder: str, extra=()) -> list[str]:
    out = []
    p = os.path.join(folder, "motion.json")
    if os.path.isfile(p):
        out.append(p)
    out += sorted(glob.glob(os.path.join(folder, "*.motion.json")))
    out += list(extra)
    return out


def run(targets: list[str], extra_specs=(), quiet=False) -> int:
    sheets, folders = [], set()
    for t in targets:
        if os.path.isdir(t):
            folders.add(os.path.abspath(t))
            sheets += [os.path.abspath(p) for p in sorted(glob.glob(os.path.join(t, "*.png"))) if is_texture(p)]
        elif os.path.isfile(t):
            sheets.append(os.path.abspath(t))
            folders.add(os.path.dirname(os.path.abspath(t)))
        else:
            print(f"ERROR no such file or folder: {t}", file=sys.stderr)
            return 2
    if not sheets:
        print("ERROR no textures found", file=sys.stderr)
        return 2
    results: list = []
    used: dict = {s: [] for s in sheets}
    layers: list = []
    seen_specs = []
    for folder in sorted(folders):
        for sp in spec_files_for(folder, extra_specs):
            if sp in seen_specs:
                continue
            seen_specs.append(sp)
            try:
                spec = M.load_spec(sp)
            except (M.SpecError, ValueError, OSError) as e:
                results.append(("FAIL", "M3", f"{sp}: {e}"))
                continue
            for tname, touch in spec["touches"].items():
                for ly in touch["layers"]:
                    where = f"{os.path.basename(sp)}:{tname}"
                    layers.append((ly, spec["dir"], where))
                    tex = M.texture_path(spec["dir"], ly)
                    if tex and os.path.abspath(tex) in used:
                        used[os.path.abspath(tex)].append(where)
    for s in sheets:
        if not used[s]:
            stem = os.path.splitext(os.path.basename(s))[0]
            results.append(("FAIL", "M1", f"{os.path.basename(s)}: no motion spec ({stem}.motion.json next to it, or "
                                          "a layer in the folder's motion.json). Write one: motion_preview.py "
                                          f"--template {os.path.basename(s)}"))
    for ly, d, where in layers:
        check_layer(ly, d, where, results)
    fails = [r for r in results if r[0] == "FAIL"]
    warns = [r for r in results if r[0] == "WARN"]
    head = "FAIL" if fails else "PASS"
    print(f"{head}  {len(sheets)} textures, {len(seen_specs)} spec file(s), {len(layers)} layers: "
          f"{len(fails)} FAIL, {len(warns)} WARN")
    for lvl in ("FAIL", "WARN"):
        for r in results:
            if r[0] == lvl:
                print(f"  {r[0]} {r[1]} {r[2]}")
    if not quiet:
        for r in results:
            if r[0] == "INFO":
                print(f"  info {r[2]}")
        for s in sheets:
            print(f"  uses {os.path.basename(s)}: " + (", ".join(sorted(set(used[s]))) or "-"))
    return 1 if fails else 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("targets", nargs="+", help="a pass folder and / or sheets")
    ap.add_argument("--spec", action="append", default=[], help="another motion spec to read")
    ap.add_argument("--quiet", action="store_true")
    a = ap.parse_args(argv)
    return run(a.targets, a.spec, a.quiet)


if __name__ == "__main__":
    sys.exit(main())
