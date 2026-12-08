#!/usr/bin/env python3
"""compare_pass3_vs_pass4.png: each pass-3 sheet next to its pass-4 replacement, as the game would draw it.

Each sampled cell is tinted by its emitter's ColorSequence at that cell's time (Color multiplies the texture) and
alpha-blended (LightEmission 0) over three plates: our sky, our wood floor (with a court line), and a dark plate.
Colour sequences: pass3/recipe.json (spike burst, ring, sparks); the receive palette from Config (T-188
#FFE6CC #FF9A3C #D2452A); ink: the spike pink -> violet (dark x pink = a dark magenta).

  python3 compare4.py [out.png]     # default: ../compare_pass3_vs_pass4.png
"""
from __future__ import annotations

import os
import pathlib
import sys

import numpy as np
from PIL import Image, ImageDraw

HERE = pathlib.Path(__file__).resolve()
VFX = HERE.parents[2]
sys.path.insert(0, str(HERE.parents[5] / ".claude/skills/vfx-flipbook/scripts"))
import sheetlib as L  # noqa: E402

T = 150  # tile px
BURST = [(0, "#FFE0F4"), (0.12, "#FF5FC8"), (0.5, "#9B4DFF"), (1, "#9B4DFF")]
RING = [(0, "#FFE0F4"), (0.25, "#FF5FC8"), (1, "#9B4DFF")]
SPARK = [(0, "#FFFFFF"), (0.3, "#FF5FC8"), (1, "#9B4DFF")]
RECEIVE = [(0, "#FFE6CC"), (0.5, "#FF9A3C"), (1, "#D2452A")]
INK = [(0, "#FF5FC8"), (1, "#9B4DFF")]

# (label, path, layout, sample cells (1-based), colour sequence, random-mode sample time)
PAIRS = [
    (("pass 3 impact_needle_4x4", "pass3/impact_needle_4x4.png", "4x4", [1, 3, 5, 8, 10, 13, 15], BURST, None),
     ("pass 4 impact_star4_4x4", "pass4/impact_star4_4x4.png", "4x4", [1, 3, 5, 8, 10, 13, 15], BURST, None)),
    (("pass 3 shock_thin_4x4", "pass3/shock_thin_4x4.png", "4x4", [1, 3, 6, 9, 11, 14], RING, None),
     ("pass 4 ring4_4x4", "pass4/ring4_4x4.png", "4x4", [1, 3, 6, 9, 11, 14], RING, None)),
    (("pass 2/3 spark_streak (single)", "pass2/spark_streak.png", "1x1", [1], SPARK, 0.2),
     ("pass 4 spark4_2x2 (Random)", "pass4/spark4_2x2.png", "2x2", [1, 2, 3, 4], SPARK, 0.2)),
    (("pass 3 puff_2x2", "pass3/puff_2x2.png", "2x2", [1, 2, 3, 4], RECEIVE, None),
     ("pass 4 puff4_2x2", "pass4/puff4_2x2.png", "2x2", [1, 2, 3, 4], RECEIVE, None)),
    ((None, None, None, [], None, None),
     ("pass 4 ink4_2x2 (Random, new)", "pass4/ink4_2x2.png", "2x2", [1, 2, 3, 4], INK, 0.3)),
]


def colour_at(seq, t):
    for (t0, c0), (t1, c1) in zip(seq, seq[1:]):
        if t <= t1:
            f = (t - t0) / max(t1 - t0, 1e-9)
            a, b = np.array(L.hex_rgb(c0), float), np.array(L.hex_rgb(c1), float)
            return a + (b - a) * f
    return np.array(L.hex_rgb(seq[-1][1]), float)


def plates():
    sky = L.background_tile(2 * T, T).crop((0, 0, T, T))
    wood = L.background_tile(2 * T, T).crop((T, 0, 2 * T, T))
    dark = Image.new("RGB", (T, T), (30, 31, 38))
    return [("sky", sky), ("wood floor", wood), ("dark plate", dark)]


def tile(sheet, layout, k, seq, t_fixed, plate):
    cols, rows = L.parse_layout(layout) if layout != "1x1" else (1, 1)
    W = sheet.width // cols
    r, c = divmod(k - 1, cols)
    cell = np.asarray(sheet.crop((c * W, r * W, (c + 1) * W, (r + 1) * W)).convert("RGBA").resize((T, T), Image.LANCZOS),
                      np.float64)
    t = t_fixed if t_fixed is not None else (k - 0.5) / (cols * rows)
    rgb = cell[..., :3] * colour_at(seq, t) / 255
    a = cell[..., 3:] / 255
    bg = np.asarray(plate, np.float64)
    return Image.fromarray((rgb * a + bg * (1 - a)).clip(0, 255).astype(np.uint8))


def main(argv):
    out = argv[1] if len(argv) > 1 else str(HERE.parents[1] / "compare_pass3_vs_pass4.png")
    pl = plates()
    ncol = 7
    gap, lab = 6, 18
    W = 3 * (ncol * T + gap) + gap * 3 + 40
    H = 34 + len(PAIRS) * (2 * (T + lab) + 14)
    img = Image.new("RGB", (W, H), (16, 17, 22))
    d = ImageDraw.Draw(img)
    d.text((8, 8), "pass 3 (top of each pair) vs pass 4 (below), tinted by the emitter ColorSequence at each cell's time, "
                   "alpha-over (LightEmission 0); plates: our sky | our wood floor | a dark plate", fill=(230, 230, 230),
           font=L.font(15))
    y = 34
    for pair in PAIRS:
        for label, path, layout, cells, seq, tf in pair:
            if label:
                d.text((8, y + 2), label + ("   cells " + ",".join(map(str, cells)) if layout != "1x1" else ""),
                       fill=(255, 220, 120) if label.startswith("pass 4") else (190, 190, 200), font=L.font(13))
                sheet = Image.open(VFX / path)
                for b, (pname, plate) in enumerate(pl):
                    x0 = 8 + b * (ncol * T + gap + 12)
                    for j, k in enumerate(cells):
                        img.paste(tile(sheet, layout, k, seq, tf, plate), (x0 + j * T, y + lab))
            else:
                d.text((8, y + 2), "(no pass-3 equivalent: ink flecks are new in pass 4)", fill=(150, 150, 160),
                       font=L.font(13))
            y += T + lab
        y += 14
    for b, (pname, _) in enumerate(pl):
        d.text((8 + b * (ncol * T + gap + 12) + ncol * T - 90, 10 + 16), pname, fill=(150, 200, 255), font=L.font(13))
    img.save(out, optimize=True)
    print("wrote", out)


if __name__ == "__main__":
    main(sys.argv)
