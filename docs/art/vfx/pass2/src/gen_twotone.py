"""Two-tone flipbook: white-value body (hot-core gradient in RGB VALUE, not alpha) + an opaque dark rim baked in.

Uses the project skill's make_sheet machinery (Ctx, holds, row-major cells, padding clear) and sheetlib (Canvas,
preview). The emitter Color multiplies RGB: the body takes the tint (bright centre, ~0.72 value at the edge = darker
outer tone), the rim stays near-black indigo under any tint, so the sheet carries its own >= 3:1 outline and needs no
separate rim emitter. Hidden RGB white.

  python3 gen_twotone.py fx_draw.py:burst --holds 2,2,3,3,3,3 --seed 7 --grad radial --out impact_burst_4x4.png
"""
import argparse
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

import pathlib
SK = str(pathlib.Path(__file__).resolve().parents[4] / "skills/vfx-flipbook/scripts")
sys.path.insert(0, SK)
import make_sheet as MS  # noqa: E402
import sheetlib as L  # noqa: E402

ap = argparse.ArgumentParser()
ap.add_argument("draw")
ap.add_argument("--holds", required=True)
ap.add_argument("--seed", type=int, default=7)
ap.add_argument("--grad", choices=["radial", "flat"], default="radial")
ap.add_argument("--body-val", type=float, default=0.8, help="flat: body value (core = 1)")
ap.add_argument("--rim", default="#1A0B33")
ap.add_argument("--rim-px", type=int, default=3)
ap.add_argument("--lifetime", type=float)
ap.add_argument("--out", required=True)
a = ap.parse_args()

draw = MS.load_draw(a.draw)
cols = rows = 4
cell, pad, rimpx = 256, 16, a.rim_px
holds = [int(x) for x in a.holds.split(",")]
assert sum(holds) == 16
D = len(holds)
last_start = sum(holds[:-1]) / 16
rim_rgb = np.array(L.hex_rgb(a.rim), np.float32)
drawings = []
for d in range(D):
    u = (sum(holds[:d]) / 16) / last_start if D > 1 else 0.0
    cv = L.Canvas(cell, pad, rimpx)
    draw(MS.Ctx(cv, d, D, min(u, 1.0), a.seed, {"twotone": 1}))
    body, core = cv.masks()
    shape = np.maximum(body, core)
    yy, xx = np.mgrid[0:cell, 0:cell].astype(np.float32)
    r = np.hypot(xx - cell / 2 + 0.5, yy - cell / 2 + 0.5) / (cv.scale / cv.ss)
    if a.grad == "radial":
        t = np.clip((r - 0.15) / 0.75, 0, 1)
        bval = 0.72 + 0.28 * (1 - t * t * (3 - 2 * t))
    else:
        bval = np.full_like(r, a.body_val)
    val = (bval * (1 - core) + core) * 255  # core always full value
    u8 = Image.fromarray((shape * 255).astype(np.uint8))
    rim = np.asarray(u8.filter(ImageFilter.MaxFilter(2 * rimpx + 1)), np.float32) / 255
    rim = np.asarray(Image.fromarray((rim * 255).astype(np.uint8)).filter(ImageFilter.BoxBlur(0.6)), np.float32) / 255
    A = shape + rim * (1 - shape)
    rgb = (val[..., None] * shape[..., None] + rim_rgb * (rim * (1 - shape))[..., None]) / np.maximum(A[..., None], 1e-6)
    img = L.to_rgba8(rgb, A, "white")
    img[:pad, :, 3] = 0
    img[-pad:, :, 3] = 0
    img[:, :pad, 3] = 0
    img[:, -pad:, 3] = 0
    drawings.append(img)
sheet = np.zeros((1024, 1024, 4), np.uint8)
labels, k = [], 0
boxes = list(L.cell_boxes(1024, cols, rows))
for d, h in enumerate(holds):
    for j in range(h):
        _, (x0, y0, x1, y1) = boxes[k]
        sheet[y0:y1, x0:x1] = drawings[d]
        labels.append(f"d{d + 1}" + (f" {j + 1}/{h}" if h > 1 else ""))
        k += 1
z = sheet[..., 3] == 0
sheet[z, :3] = 255
out = Image.fromarray(sheet, "RGBA")
out.save(a.out, optimize=True)
title = f"{os.path.basename(a.out)} | two-tone (white value body, {a.rim} rim {rimpx}px) | holds {a.holds}"
if a.lifetime:
    title += f" | {a.lifetime:.2f}s"
L.preview(out, cols, rows, pad, labels, title=title).save(os.path.splitext(a.out)[0] + "_preview.png")
print("wrote", a.out)
