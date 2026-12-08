#!/usr/bin/env python3
"""Pass 4 vs pass 3 texture measurements, the same way the T-256 visual audit measured them.

  lit pixel   alpha > 0.03
  value       luminance (0.299 R + 0.587 G + 0.114 B) x alpha: the texel premultiplied over black
  grey levels 64 equal value bins; count the bins that hold >= 1 % of the lit pixels
  rim         value < 0.15 (the dark outline + its anti-aliasing); 'audit' = the audit's 0.03-0.15 bin alone
              (a near-black #1A0B33 outline puts much of itself below 0.03)   dark 0.15-0.30
  bands       value 0.30-0.90 (mid tones)                               white > 0.90
  drawings    distinct cells (alpha hash); change = mean |alpha(cell k+1) - alpha(cell k)| over lit px, per cell step

  python3 measure4.py <sheet.png> <layout> [<sheet.png> <layout> ...]
"""
from __future__ import annotations

import hashlib
import sys

import numpy as np
from PIL import Image


def measure(path: str, layout: str) -> dict:
    cols, rows = (int(x) for x in layout.lower().split("x"))
    rgba = np.asarray(Image.open(path).convert("RGBA"), np.float64) / 255
    a = rgba[..., 3]
    lum = rgba[..., :3] @ np.array([0.299, 0.587, 0.114])
    lit = a > 0.03
    v = (lum * a)[lit]
    n = max(int(lit.sum()), 1)
    q = np.histogram(v, bins=64, range=(0, 1))[0] / n
    b = np.histogram(v, bins=[0.0, 0.15, 0.3, 0.9, 1.01])[0] / n
    audit = float(((v >= 0.03) & (v < 0.15)).sum()) / n
    cw, ch = a.shape[1] // cols, a.shape[0] // rows
    cells = [a[r * ch:(r + 1) * ch, c * cw:(c + 1) * cw] for r in range(rows) for c in range(cols)]
    hashes = {hashlib.md5((c * 255).astype(np.uint8).tobytes()).hexdigest() for c in cells}
    steps = []
    for c0, c1 in zip(cells, cells[1:]):
        m = (c0 > 0.03) | (c1 > 0.03)
        steps.append(float(np.abs(c1 - c0)[m].mean()) if m.any() else 0.0)
    return dict(levels=int((q > 0.01).sum()), rim=b[0], audit=audit, dark=b[1], bands=b[2], white=b[3],
                drawings=len(hashes), change=float(np.mean(steps)) if steps else 0.0,
                partial=float(((a > 0.03) & (a < 0.97)).sum() / n))


def main(argv):
    if len(argv) < 3 or len(argv) % 2 == 0:
        print(__doc__)
        return 2
    print(f"{'sheet':26s} levels  rim% (audit)  dark%  bands%  white%  partial%  drawings  change/step")
    for path, layout in zip(argv[1::2], argv[2::2]):
        m = measure(path, layout)
        print(f"{path.split('/')[-1]:26s} {m['levels']:6d} {100 * m['rim']:5.0f} ({100 * m['audit']:3.0f})  "
              f"{100 * m['dark']:5.0f} "
              f"{100 * m['bands']:7.0f} {100 * m['white']:7.0f} {100 * m['partial']:9.0f} {m['drawings']:9d} "
              f"{m['change']:12.2f}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
