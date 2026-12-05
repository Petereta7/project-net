"""Single (non-flipbook) 256x256 luminance-only textures: spark_streak.png and core_flash.png, plus a self-check.

White RGB everywhere (so also under alpha 0), the shape in alpha, >= 10 px transparent border (clamp / mip safety).
Uses the project skill's sheetlib (Canvas, ribbon, taper) for the supersampled hard-edged drawing.

  python3 make_singles.py <out_dir>
"""
import os
import sys

import numpy as np
from PIL import Image

import pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[4] / "skills/vfx-flipbook/scripts"))
import sheetlib as L  # noqa: E402

N, PAD = 256, 10


def save(alpha: np.ndarray, path: str):
    a = np.clip(alpha, 0, 1)
    a[:PAD, :] = a[-PAD:, :] = 0
    a[:, :PAD] = a[:, -PAD:] = 0
    rgba = np.dstack([np.full((N, N, 3), 255, np.uint8), np.rint(a * 255).astype(np.uint8)])
    Image.fromarray(rgba, "RGBA").save(path, optimize=True)


def spark(path: str):
    """Tapered streak along the texture's vertical axis, head (widest, solid) at the TOP, tail fading to the bottom.
    With Orientation = VelocityParallel the texture's up axis follows the velocity [Studio check: direction]."""
    cv = L.Canvas(N, PAD, 0)
    steps = 120
    ts = [i / steps for i in range(steps + 1)]
    path_pts = [(0.012 * np.sin(3.1 * t), 0.93 - 1.86 * t) for t in ts]  # a hair of curve: not a ruler line
    ws = [0.3 * L.taper(t, 0.07, 1.1) for t in ts]
    cv.poly("body", L.ribbon(path_pts, ws), 215)
    m = int(steps * 0.55)
    cv.poly("core", L.ribbon(path_pts[:m + 1], [w * 0.42 * (1 - j / m) ** 0.6 for j, w in enumerate(ws[:m + 1])]))
    body, core = cv.masks()
    yy = np.linspace(0, 1, N)[:, None]  # 0 top .. 1 bottom
    grad = 1 - 0.62 * np.clip((yy - 0.25) / 0.7, 0, 1) ** 1.3
    body = body * grad
    a = core + body * (1 - core)
    save(a, path)


def flash(path: str):
    """Disc: hard bright centre (alpha 1, ~1 px edge) inside a soft halo that falls off to 0 (~0.55 at its inner edge)."""
    ss = 4
    n = N * ss
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float64)
    safe = (N / 2 - PAD - 2) * ss
    r = np.hypot(xx - n / 2 + 0.5, yy - n / 2 + 0.5) / safe
    core = (r <= 0.3).astype(np.float64)
    halo = 0.55 * np.clip(1 - (r - 0.3) / 0.7, 0, 1) ** 2.2
    a = np.maximum(core, halo)
    a = np.asarray(Image.fromarray((a * 255).astype(np.uint8)).resize((N, N), Image.LANCZOS), np.float64) / 255
    save(a, path)


def check(path: str):
    im = Image.open(path)
    arr = np.asarray(im.convert("RGBA"), np.float64)
    a = arr[..., 3] / 255
    rgb = arr[..., :3]
    hidden = a == 0
    ok_size = im.size == (N, N) and im.mode == "RGBA"
    ok_hidden = bool(np.all(rgb[hidden] >= 247))
    band = np.ones_like(a, bool)
    band[PAD:-PAD, PAD:-PAD] = False
    ok_pad = not (a[band] > 0).any()
    vis = a > 0
    ys, xs = np.nonzero(vis)
    edge = int(min(xs.min(), ys.min(), N - 1 - xs.max(), N - 1 - ys.max()))
    verdict = "PASS" if ok_size and ok_hidden and ok_pad else "FAIL"
    print(f"{verdict}  {path}  {im.size[0]}x{im.size[1]} {im.mode}; hidden RGB white: {ok_hidden}; "
          f"{PAD}px border clear: {ok_pad} (art {edge}px from edge); coverage {100 * vis.mean():.1f}%, "
          f"alpha>=0.96 {100 * (a >= 0.96).mean():.1f}%, mean visible alpha {a[vis].mean():.2f}")
    return verdict == "PASS"


if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    spark(os.path.join(out, "spark_streak.png"))
    flash(os.path.join(out, "core_flash.png"))
    ok = all(check(os.path.join(out, f)) for f in ("spark_streak.png", "core_flash.png"))
    sys.exit(0 if ok else 1)
