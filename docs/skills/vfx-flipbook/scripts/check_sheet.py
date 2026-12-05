#!/usr/bin/env python3
"""Validate a Roblox flipbook sheet. Prints PASS or FAIL with reasons; exit code 0 = PASS, 1 = FAIL, 2 = bad input.

  python3 check_sheet.py sheet.png --layout 4x4 [--lifetime 0.3] [--pad 12] [--allow-empty lead,trail] [--strict-white]

FAIL rules (each one breaks the sheet in Roblox or on a phone):
  F1 PNG with an alpha channel, exactly 1024x1024 (Roblox flipbooks need 1024x1024), an exact multiple of the grid
  F2 hidden RGB: alpha-0 pixels are white, or (bleed) the colour of the nearest visible art; more than 0.1% junk
     fails (a stray few are a warning). Black or other junk under alpha 0 bleeds into edges when mip-mapped.
  F3 padding: no visible pixel within --pad px of any cell edge (default 16 / 12 / 8 for 2x2 / 4x4 / 8x8)
  F4 hugging: no frame pressed against its padding line (a run of opaque pixels on the line = art clipped by a mask)
  F5 empty frames: every cell has visible art (use --allow-empty lead / trail for deliberate blank cells at the ends)
  F6 mip fringe: simulated straight-alpha mips darken edges on screen (5th percentile luminance error < -0.08)
WARN (judgement; read them): peak late, no dissipation, soft edges, heavy coverage (fill-rate), low contrast against
our sky / court, light fringe from white under a dark rim, drawings held for too short or too long at --lifetime.
"""
from __future__ import annotations

import argparse
import hashlib
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sheetlib as L  # noqa: E402


DARK_FRINGE = 0.08
HIDDEN_TOLERANCE = 0.001  # share of alpha-0 pixels allowed to be neither white nor bleed (stray rounding) before F2
LIGHT_FRINGE = 0.12


def _softness(a: np.ndarray) -> float:
    """Partial-alpha pixels per pixel of silhouette boundary. Our 4x-supersampled hard edges measure ~3-4; a 2.5 px blur measures ~10."""
    solid = a >= 0.5
    partial = int(((a > 0.04) & (a < 0.96)).sum())
    inner = solid.copy()
    inner[1:, :] &= solid[:-1, :]
    inner[:-1, :] &= solid[1:, :]
    inner[:, 1:] &= solid[:, :-1]
    inner[:, :-1] &= solid[:, 1:]
    boundary = int((solid & ~inner).sum())
    return partial / max(boundary, 1)


def frame_stats(a: np.ndarray, rgb: np.ndarray, pad: int):
    """a: alpha 0..1 of one cell."""
    vis = a > 0
    n = a.size
    st = {"coverage": float(vis.mean()), "energy": float(a.sum() / n)}
    if not vis.any():
        st.update(empty=True)
        return st
    ys, xs = np.nonzero(vis)
    h, w = a.shape
    st.update(empty=False, bbox=(int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max())),
              edge=int(min(xs.min(), ys.min(), w - 1 - xs.max(), h - 1 - ys.max())),
              mean_alpha=float(a[vis].mean()), p95_alpha=float(np.percentile(a[vis], 95)), softness=_softness(a),
              centroid=(float((xs * a[ys, xs]).sum() / a[ys, xs].sum()), float((ys * a[ys, xs]).sum() / a[ys, xs].sum())))
    # luminance spread of opaque art, for readability
    op = a >= 0.5
    if op.any():
        lum = L.rel_lum(rgb[op])
        st["lum_lo"], st["lum_hi"] = float(np.percentile(lum, 5)), float(np.percentile(lum, 95))
    return st


def mip_fringe(rgb: np.ndarray, a: np.ndarray, levels=(1, 2, 3)):
    """On-screen luminance error at semi-transparent edge texels when mips average RGB and alpha separately (straight
    alpha, which Roblox appears to use: staff were 'exploring' premultiplied textures in Dec 2023) instead of
    alpha-weighted. Returns {level: (p5, p95)}; p5 < 0 = dark fringe, p95 > 0 = light fringe."""
    out = {}
    for lv in levels:
        f = 1 << lv
        H, W = a.shape[0] // f, a.shape[1] // f
        A = a[:H * f, :W * f].reshape(H, f, W, f).mean(axis=(1, 3))
        C = rgb[:H * f, :W * f].reshape(H, f, W, f, 3).mean(axis=(1, 3))
        P = (rgb * a[..., None])[:H * f, :W * f].reshape(H, f, W, f, 3).sum(axis=(1, 3))
        Wt = a[:H * f, :W * f].reshape(H, f, W, f).sum(axis=(1, 3))
        good = P / np.maximum(Wt[..., None], 1e-9)
        edge = (A > 0.05) & (A < 0.95)
        if not edge.any():
            out[lv] = (0.0, 0.0)
            continue
        d = (L.rel_lum(C[edge]) - L.rel_lum(good[edge])) * A[edge]
        out[lv] = (float(np.percentile(d, 5)), float(np.percentile(d, 95)))
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("sheet")
    ap.add_argument("--layout", required=True, help="2x2, 4x4, 8x8, or CxR for a Custom layout")
    ap.add_argument("--pad", type=int, help="required padding per cell side, px")
    ap.add_argument("--lifetime", type=float, help="particle Lifetime (s): enables timing warnings")
    ap.add_argument("--allow-empty", default="", help="lead, trail or lead,trail: blank cells allowed at the ends")
    ap.add_argument("--strict-white", action="store_true", help="hidden RGB must be pure white (no bleed)")
    ap.add_argument("--quiet", action="store_true", help="only the verdict and reasons")
    a = ap.parse_args(argv)

    fails, warns = [], []
    try:
        cols, rows = L.parse_layout(a.layout)
        im = Image.open(a.sheet)
    except Exception as e:  # noqa: BLE001
        print(f"ERROR: {e}")
        return 2
    # ---- F1
    if im.mode not in ("RGBA", "LA") and not (im.mode == "P" and "transparency" in im.info):
        fails.append(f"F1 no alpha channel (mode {im.mode}): Roblox would draw opaque squares")
    if im.size != (L.SHEET, L.SHEET):
        fails.append(f"F1 size {im.size[0]}x{im.size[1]}: flipbooks need exactly 1024x1024 "
                     "(larger uploads are downscaled, other sizes make the emitter NotCompatible)")
    if im.size[0] % cols or im.size[1] % rows:
        fails.append(f"F1 {im.size[0]}x{im.size[1]} is not an exact multiple of the {cols}x{rows} grid")
    arr = np.asarray(im.convert("RGBA"), dtype=np.float64)
    rgb, alpha = arr[..., :3], arr[..., 3] / 255.0
    Hs, Ws = alpha.shape
    cw, ch = Ws // cols, Hs // rows
    pad = a.pad if a.pad is not None else L.MIN_PAD.get(cols, max(4, cw // 32))

    # ---- F2 hidden RGB
    hidden = alpha == 0
    nh = int(hidden.sum())
    white = np.all(rgb >= 247, axis=-1) & hidden
    bad_hidden = 0
    if nh:
        if a.strict_white:
            bad = hidden & ~white
        else:
            ref = L.bleed(rgb, np.where(hidden, 0.0, alpha))
            near_ref = np.max(np.abs(rgb - ref), axis=-1) <= 40
            bad = hidden & ~white & ~near_ref
        bad_hidden = int(bad.sum())
        if bad_hidden:
            ys, xs = np.nonzero(bad)
            sample = rgb[ys[0], xs[0]].astype(int).tolist()
            msg = (f"{bad_hidden} alpha-0 pixels ({100 * bad_hidden / nh:.2f}% of transparent) have junk RGB "
                   f"(e.g. {sample} at {xs[0]},{ys[0]}); fill white or bleed the edge colour")
            if bad_hidden > HIDDEN_TOLERANCE * nh:
                fails.append("F2 " + msg)
            else:
                warns.append("W stray hidden RGB: " + msg)
    non_white_hidden = int((hidden & ~white).sum())

    # ---- per cell
    stats, hashes = [], []
    allow = {s.strip() for s in a.allow_empty.split(",") if s.strip()}
    pad_hits, hug_hits = [], []
    for k, (x0, y0, x1, y1) in L.cell_boxes(Ws, cols, rows):
        ca, cr = alpha[y0:y1, x0:x1], rgb[y0:y1, x0:x1]
        st = frame_stats(ca, cr, pad)
        stats.append(st)
        hashes.append(hashlib.md5((ca * 255).astype(np.uint8).tobytes()).hexdigest())
        if st["empty"]:
            continue
        # F3 padding
        band = np.ones_like(ca, bool)
        band[pad:-pad, pad:-pad] = False
        inpad = int(((ca > 0) & band).sum())
        if inpad:
            pad_hits.append((k + 1, inpad, st["edge"]))
        # F4 hugging: opaque runs on the first 2 px inside the padding line
        ring = np.zeros_like(ca, bool)
        ring[pad:pad + 2, pad:-pad] = ring[-pad - 2:-pad, pad:-pad] = True
        ring[pad:-pad, pad:pad + 2] = ring[pad:-pad, -pad - 2:-pad] = True
        hug = int(((ca >= 0.5) & ring).sum())
        if hug >= 6:
            hug_hits.append((k + 1, hug))
    if pad_hits:
        w = max(pad_hits, key=lambda h: h[1])
        fails.append(f"F3 frames {[h[0] for h in pad_hits]}: visible px inside the {pad}px padding (worst: frame {w[0]}, "
                     f"{w[1]} px, {w[2]} px from the edge); mips bleed neighbouring cells into it")
    if hug_hits:
        w = max(hug_hits, key=lambda h: h[1])
        fails.append(f"F4 frames {[h[0] for h in hug_hits]}: opaque art pressed against the padding line (worst: frame "
                     f"{w[0]}, {w[1]} px): clipped or crammed; shrink or recentre it")
    # F5 empties
    empties = [i for i, s in enumerate(stats) if s["empty"]]
    if empties:
        lead = 0
        while lead < len(stats) and stats[lead]["empty"]:
            lead += 1
        trail = 0
        while trail < len(stats) - lead and stats[len(stats) - 1 - trail]["empty"]:
            trail += 1
        mid = [i for i in empties if lead <= i < len(stats) - trail]
        bad = list(mid)
        if lead and "lead" not in allow:
            bad += list(range(lead))
        if trail and "trail" not in allow:
            bad += list(range(len(stats) - trail, len(stats)))
        if bad:
            fails.append(f"F5 empty frame(s) {sorted(i + 1 for i in bad)}: blank cells waste the sheet; shorten "
                         "Lifetime instead (or --allow-empty lead/trail if deliberate)")
        if len(empties) == len(stats):
            fails.append("F5 every frame is empty")
    # F6 mip fringe
    fr = mip_fringe(rgb, alpha)
    dark = min(v[0] for v in fr.values())
    light = max(v[1] for v in fr.values())
    if dark < -DARK_FRINGE:
        fails.append(f"F6 dark mip fringe {dark:+.3f} (5th percentile on-screen luminance error at edge texels, mips "
                     f"1-3; limit -{DARK_FRINGE}): fix the RGB under alpha 0")
    elif light > LIGHT_FRINGE:
        warns.append(f"W light mip fringe {light:+.3f}: white under a dark rim lightens its edge at distance; "
                     "make_sheet --hidden bleed avoids it")

    # ---- warnings: animation shape
    vis = [s for s in stats if not s["empty"]]
    energy = [s["energy"] for s in stats]
    n = len(stats)
    if vis:
        peak = int(np.argmax(energy))
        if n > 1 and peak / (n - 1) > 0.4:
            warns.append(f"W peak at frame {peak + 1} of {n}: impacts read best when they peak in the first 25-40% "
                         "(anticipation is short, the hit is early)")
        last = next(s for s in reversed(stats) if not s["empty"])
        if last["energy"] > 0.5 * max(energy):
            warns.append("W last visible frame still has > 50% of the peak's ink: the effect pops off instead of "
                         "eroding into fragments")
        cov = float(np.mean([s["coverage"] for s in stats]))
        if cov > 0.35:
            warns.append(f"W mean coverage {100 * cov:.0f}% of each cell: large translucent quads cost fill-rate "
                         "on phones; crop tighter or shrink")
        soft = [i + 1 for i, s in enumerate(stats) if not s["empty"] and s["softness"] > 6.0]
        if soft:
            warns.append(f"W soft edges in frames {soft} (> 6 partial-alpha px per edge px; crisp art measures ~3): the anime look needs "
                         "hard edges; keep any feather under ~1 px")
        ghost = [i + 1 for i, s in enumerate(stats) if not s["empty"] and s["p95_alpha"] < 0.6]
        if ghost:
            warns.append(f"W faint frames {ghost} (almost no pixel above 0.6 alpha): translucent art costs overdraw "
                         "and reads weakly; erode shapes instead of fading them")
    # readability: does the art carry >= 3:1 against each background in at least one tone?
    lo = [s["lum_lo"] for s in vis if "lum_lo" in s]
    hi = [s["lum_hi"] for s in vis if "lum_hi" in s]
    read = {}
    if lo and hi:
        l_lo, l_hi = min(lo), max(hi)
        for name, hx in L.BACKGROUNDS.items():
            lb = float(L.rel_lum(np.array(L.hex_rgb(hx))))
            c = max((max(l_hi, lb) + 0.05) / (min(l_hi, lb) + 0.05), (max(l_lo, lb) + 0.05) / (min(l_lo, lb) + 0.05))
            read[name] = c
        weak = [f"{k} {v:.1f}:1" for k, v in read.items() if v < 3.0]
        if weak:
            warns.append("W low contrast (< 3:1 from both the darkest and lightest tones) on: " + ", ".join(weak) +
                         ". Add a dark rim (L <= 0.07) or a lighter body")
    # timing
    runs, cur = [], 1
    for i in range(1, n):
        if hashes[i] == hashes[i - 1]:
            cur += 1
        else:
            runs.append(cur)
            cur = 1
    runs.append(cur)
    if a.lifetime:
        cell_ms = 1000 * a.lifetime / n
        short = [i + 1 for i, r in enumerate(runs) if r * cell_ms < 33]
        if short:
            warns.append(f"W drawing(s) {short} last < 33 ms ({cell_ms:.1f} ms/cell): a phone running at 30 fps can skip "
                         "frames, so they may never be seen; hold them for more cells")
        if a.lifetime > 0.45:
            warns.append(f"W Lifetime {a.lifetime:.2f}s: our effects stay under ~0.3-0.45 s (GAMEFEEL R7)")

    verdict = "FAIL" if fails else "PASS"
    print(f"{verdict}  {a.sheet}  ({cols}x{rows}, cell {cw}x{ch}, pad {pad}px)")
    for f in fails:
        print("  " + f)
    for w in warns:
        print("  " + w)
    if not a.quiet:
        print(f"  hidden RGB: {nh} alpha-0 px, {nh - non_white_hidden} white, {non_white_hidden} non-white "
              f"({'bleed/other' if non_white_hidden else 'all white'}); mip fringe p5/p95 by level: "
              + ", ".join(f"L{k} {v[0]:+.3f}/{v[1]:+.3f}" for k, v in fr.items()))
        print(f"  drawings: {len(runs)} unique runs, holds {runs}" +
              (f"; {1000 * a.lifetime / n:.1f} ms/cell" if a.lifetime else ""))
        if read:
            print("  contrast (best tone vs bg): " + ", ".join(f"{k} {v:.1f}" for k, v in read.items()))
        print("  frame  cover%  energy%  soft  edge_px  bbox")
        for i, s in enumerate(stats):
            if s["empty"]:
                print(f"  {i + 1:>5}  {'empty':>6}")
            else:
                print(f"  {i + 1:>5}  {100 * s['coverage']:6.1f}  {100 * s['energy']:7.1f}  {s['softness']:4.1f}"
                      f"  {s['edge']:7d}  {s['bbox']}")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
