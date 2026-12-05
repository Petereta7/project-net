#!/usr/bin/env python3
"""Generate a Roblox ParticleEmitter flipbook sheet (1024x1024 RGBA PNG) plus an enlarged, numbered preview.

  python3 make_sheet.py --preset burst --layout 4x4 --out burst_4x4.png
  python3 make_sheet.py --preset smear --layout 4x4 --param sweep=190 --mirror --out smear_L.png
  python3 make_sheet.py --draw my_fx.py:draw --layout 2x2 --holds 1,1,1,1 --out custom.png

Presets: smear, burst, ring, sparks, speedlines.  Frames are row-major (1 2 / 3 4).
A *drawing* is one unique picture; a drawing is *held* for N consecutive cells (OneShot gives every cell equal time).
Every sheet: white (or bled) RGB under alpha 0, art inside the safe area (padding + rim), seeded and deterministic.

Custom draw function: def draw(ctx) -> None. ctx has:
  ctx.cv      Canvas: cv.poly(layer, pts), cv.disc(layer, x, y, r); layer is "body" or "core".
              Coordinates: centre (0, 0), +y up, radius 1 = the edge of the safe area. Stay within |p| <= 1.
  ctx.u       phase 0..1 of this drawing (0 = first drawing, 1 = last)
  ctx.d, ctx.D  drawing index and drawing count
  ctx.rng()   a fresh numpy Generator with the sheet seed (same numbers on every drawing: use for structure)
  ctx.jitter  a Generator seeded per drawing (use for boil)
  ctx.param(name, default)  a --param value as float
  ctx.lib     the sheetlib module (ribbon, strip, arc_path, taper, teardrop, smoothstep, ease_out, fbm1)
"""
from __future__ import annotations

import argparse
import importlib.util
import math
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sheetlib as L  # noqa: E402

TAU = 2 * math.pi

PALETTES = {
    "anime": dict(L.PALETTE),  # pale blue-white body, white core, cobalt rim
    "tintable": {"body": "#E8E8E8", "core": "#FFFFFF", "rim": "#2A2A2A"},  # greyscale: tint with emitter Color
    "warm": {"body": "#FFE2B8", "core": "#FFFFFF", "rim": "#7A2E0E"},  # spike-perfect accent; keep off the ball
}

# Default holds for a 16-cell sheet (scaled x4 for 8x8; 2x2 uses 1,1,1,1).
HOLDS16 = {
    "smear": [2, 4, 3, 3, 2, 2],
    "burst": [3, 3, 3, 3, 2, 2],
    "ring": [2] * 8,
    "sparks": [2] * 8,
    "speedlines": [2] * 8,
}


class Ctx:
    def __init__(self, cv, d, D, u, seed, params):
        self.cv, self.d, self.D, self.u, self.seed, self._p = cv, d, D, u, seed, params
        self.jitter = np.random.default_rng(seed * 1000 + d + 1)
        self.lib = L

    def rng(self):
        return np.random.default_rng(self.seed)

    def param(self, name, default):
        return float(self._p.get(name, default))


# ====================================================================== presets

def crescent_width(t: float, W: float, head: float = 0.16) -> float:
    """Crescent profile: pointed-but-quickly-swelling head (widest near t=head), long pointed tail."""
    t = min(max(t, 0.0), 1.0)
    return W * L.smoothstep(0, head, t) ** 0.55 * (1 - t) ** 1.05


def _crescent(ctx, path_fn, W, solid_to, tail_end, bristles, ragged, tau, seed, core=False):
    """A crescent: solid from the head to `solid_to`, then dry-brush bristles whose ragged ends erode with `tau`
    (VFX_ART recipes 1-4). path_fn(t) gives the centre line, t=0 head .. t=1 tail."""
    cv = ctx.cv
    n = 140
    ts = [solid_to * i / n for i in range(n + 1)]
    path = [path_fn(t) for t in ts]
    ws = [crescent_width(t, W) for t in ts]
    cv.poly("body", L.ribbon(path, ws))
    if core:  # hot leading edge: the outer side, head half only
        m = int(n * min(1.0, 0.5 / max(solid_to, 1e-6)))
        cw = [w * (1 - i / max(m, 1)) ** 0.5 for i, w in enumerate(ws[:m + 1])]
        cv.poly("core", L.strip(path[:m + 1], cw, 0.0, 0.34))
    for b in range(bristles):
        v0, v1 = b / bristles, (b + 1) / bristles
        vm = 0.5 * (v0 + v1)
        end = tail_end - ragged * L.fbm1(vm * 6.1, seed + b, 2)
        end -= tau * (0.75 + 0.5 * L.fbm1(vm * 2.3, seed + 7, 2))
        if L.fbm1(vm * 3.0, seed + 99, 2) < 0.2:  # a missing bristle
            end = min(end, solid_to + 0.08)
        if end <= solid_to - 0.02:
            continue
        # broken dashes along the bristle: dry brush
        t0, k = solid_to - 0.02, 0
        while t0 < end:
            ln = 0.07 + 0.12 * L.fbm1(vm * 5 + k, seed + 17 * b, 2)
            t1 = min(end, t0 + ln)
            if t1 - t0 > 0.015:
                m = 16
                tt = [t0 + (t1 - t0) * j / m for j in range(m + 1)]
                cv.poly("body", L.strip([path_fn(t) for t in tt],
                                        [crescent_width(t, W) * (0.35 + 0.65 * min(1, 3 * (t1 - t) / max(t1 - t0, 1e-6)))
                                         for t in tt], v0, v1))
            t0, k = t1 + 0.02 + 0.03 * L.fbm1(vm * 9 + k, seed + 5 * b, 2), k + 1


def preset_smear(ctx):
    """Crescent slash / limb smear: widest leading head, tapered dry-brush tail, erodes, then fragments.
    Knobs: sweep (deg, 170), radius (0.74), head (deg, 70: where the hand ends), width (0.36), squash (1.0)."""
    u = ctx.u
    if ctx.D <= 4:  # 2x2: full, eroded, fragments, specks (no sliver)
        u = [0.15, 0.45, 0.85, 1.0][min(ctx.d + 4 - ctx.D, 3)]
    sweep = math.radians(ctx.param("sweep", 170))
    R = ctx.param("radius", 0.74)
    sq = ctx.param("squash", 1.0)
    head = math.radians(ctx.param("head", 70))
    W = ctx.param("width", 0.36)
    cx, cy = 0.0, (-0.08 if sq >= 0.99 else 0.0)

    def arc(t, a_head=head, sw=sweep, r=R):
        a = a_head + sw * t  # t=0 head, t=1 tail: the hand travelled clockwise from the tail to the head
        return (cx + r * math.cos(a), cy + sq * r * math.sin(a))

    def inner(t):
        return arc(t, head + 0.22, sweep * 0.55, R * 0.56)

    cv = ctx.cv
    if u < 0.1:  # sliver: the swing has just begun, back near the tail end
        f = lambda t: arc(t, head + sweep * 0.5, sweep * 0.42)  # noqa: E731
        _crescent(ctx, f, W * 0.42, 1.0, 1.0, 0, 0, 0, ctx.seed)
        return
    if u < 0.3:  # full crescent, held
        _crescent(ctx, arc, W, 0.55, 1.0, 7, 0.2, 0.0, ctx.seed, core=True)
        _crescent(ctx, inner, W * 0.36, 0.6, 0.95, 3, 0.2, 0.0, ctx.seed + 50)
        return
    if u < 0.75:  # thinning: the tail erodes toward the head
        s = (u - 0.3) / 0.45
        _crescent(ctx, arc, W * (1 - 0.35 * s), 0.42 - 0.12 * s, 1.0, 6, 0.25, 0.18 + 0.3 * s, ctx.seed)
        _crescent(ctx, inner, W * 0.32 * (1 - 0.4 * s), 0.4, 0.9, 2, 0.25, 0.3 + 0.3 * s, ctx.seed + 50)
        return
    # fragments: teardrops drifting forward along the arc, shrinking; the last drawing is specks
    s = (u - 0.75) / 0.25
    rng = ctx.rng()
    for i, t in enumerate([0.04, 0.2, 0.36, 0.52, 0.7]):
        t += rng.uniform(-0.03, 0.03)
        a = head + sweep * (t - 0.05 - 0.06 * s)
        x, y = cx + R * math.cos(a), cy + sq * R * math.sin(a)
        tang = a - math.pi / 2  # travel direction (clockwise)
        size = W * (1 - t) ** 0.7 * (0.5 - 0.28 * s) * rng.uniform(0.8, 1.15)
        if s < 0.99:
            L.teardrop(cv, "body", x, y, tang, size * 3.2, size)
        else:
            cv.disc("body", x, y, max(size * 0.42, 0.02))


def preset_burst(ctx):
    """Impact star: white core + uneven spikes (flash, held) -> ring with detached shards -> shards -> specks.
    Knobs: spikes (9)."""
    rng = ctx.rng()
    n = int(ctx.param("spikes", 9))
    base = rng.uniform(0, TAU)
    ang = [base + TAU * i / n + rng.uniform(-0.28, 0.28) * TAU / n for i in range(n)]
    lens = [(0.97 if i % 2 == 0 else 0.6) * rng.uniform(0.8, 1.03) for i in range(n)]
    wids = [rng.uniform(0.08, 0.12) for _ in range(n)]
    u = ctx.u
    cv = ctx.cv
    if u <= 0.2:  # flash star
        grow = 0.85 + 0.15 * L.smoothstep(0, 0.2, u)
        pts, core = [], []
        for i in range(n):
            a, a2 = ang[i], ang[(i + 1) % n]
            if a2 < a:
                a2 += TAU
            mid = (a + a2) / 2
            rv = 0.25 + 0.06 * L.fbm1(i * 0.7, ctx.seed + 1, 2)
            pts.append((lens[i] * grow * math.cos(a), lens[i] * grow * math.sin(a)))
            pts.append((rv * math.cos(mid), rv * math.sin(mid)))
            core.append((lens[i] * 0.52 * math.cos(a), lens[i] * 0.52 * math.sin(a)))
            core.append((0.16 * math.cos(mid), 0.16 * math.sin(mid)))
        cv.poly("body", pts)
        cv.poly("core", core)
        cv.disc("core", 0, 0, 0.19)
        return
    s = (u - 0.2) / 0.8
    # ring: expands fast, thins, opens gaps; thicker on one side
    rr = 0.36 + 0.42 * L.ease_out(s, 2.0)
    th = 0.16 * (1 - s) ** 1.4 + 0.012
    thr = 0.18 + 0.5 * s
    segs, cur = [], []
    for i in range(241):
        a = TAU * i / 240
        if L.fbm1(a * 0.8, ctx.seed + 3, 3) > thr:
            cur.append(a)
        elif cur:
            segs.append(cur)
            cur = []
    if cur:
        segs.append(cur)
    for sg in segs:
        if len(sg) < 5:
            continue
        path = [(rr * math.cos(a), rr * math.sin(a)) for a in sg]
        m = len(sg) - 1
        ws = [th * (0.7 + 0.6 * L.fbm1(a * 0.5, ctx.seed + 9, 2)) * min(1, 4 * j / m, 4 * (m - j) / m) ** 0.7
              for j, a in enumerate(sg)]
        cv.poly("body", L.ribbon(path, ws))
        if s < 0.3:
            cv.poly("core", L.strip(path, ws, 0.0, 0.3))
    # the spikes detach and fly outward as shards beyond the ring (head = outer end, widest)
    for i in range(n):
        a = ang[i]
        if s > 0.6 and i % 3 == 1:
            continue
        inner_edge = rr + th * 0.8 + 0.07  # shards stay clear of the ring
        ln = lens[i] * 0.36 * (1 - 0.7 * s)
        h = min(0.97, inner_edge + ln + 0.12 * L.ease_out(s, 1.5))
        ln = min(ln, h - inner_edge)
        w = wids[i] * (1 - 0.55 * s)
        hx, hy = h * math.cos(a), h * math.sin(a)
        if s > 0.85:
            cv.disc("body", hx, hy, max(w * 0.35, 0.02))
        elif s > 0.5:
            L.teardrop(cv, "body", hx, hy, a, ln * 0.8, w * 0.8)
        else:
            steps = 30
            ts = [j / steps for j in range(steps + 1)]
            path = [((h - ln * t) * math.cos(a), (h - ln * t) * math.sin(a)) for t in ts]
            cv.poly("body", L.ribbon(path, [w * L.taper(t, 0.12, 0.9) for t in ts]))


def preset_ring(ctx):
    """Shockwave ring: thick, expands with ease-out, thins and breaks into arcs. --param squash=0.35 for a floor ring."""
    sq = ctx.param("squash", 1.0)
    u = ctx.u
    rr = 0.3 + 0.64 * L.ease_out(u, 2.2)
    th = 0.24 * (1 - u) ** 1.4 + 0.014
    thr = 0.0 if u < 0.2 else 0.12 + 0.55 * (u - 0.2) / 0.8
    cv = ctx.cv
    N = 240
    if thr <= 0.0:
        segs = [[TAU * i / N for i in range(N + 1)]]
    else:
        segs, cur = [], []
        for i in range(N + 1):
            a = TAU * i / N
            if L.fbm1(a * 1.0, ctx.seed + 11, 3) > thr:
                cur.append(a)
            elif cur:
                segs.append(cur)
                cur = []
        if cur:
            segs.append(cur)
    for sg in segs:
        if len(sg) < 5:
            continue
        closed = len(sg) == N + 1
        path = [(rr * math.cos(a), sq * rr * math.sin(a)) for a in sg]
        m = len(sg) - 1
        ws = []
        for j, a in enumerate(sg):
            w = th * (0.6 + 0.8 * L.fbm1(a * 0.45, ctx.seed + 5, 2))  # smooth: one side thicker
            if not closed:
                w *= min(1, 4 * j / m, 4 * (m - j) / m) ** 0.7
            ws.append(w)
        cv.poly("body", L.ribbon(path, ws))
        if u < 0.35:  # bright leading (outer) edge
            cv.poly("core", L.strip(path, ws, 0.0, 0.32))


def _ray_limit(ox, oy, a, rmax):
    """Distance along angle a from (ox, oy) to the circle of radius rmax about the centre."""
    dx, dy = math.cos(a), math.sin(a)
    b = ox * dx + oy * dy
    c = ox * ox + oy * oy - rmax * rmax
    return -b + math.sqrt(max(b * b - c, 0.0))


def preset_sparks(ctx):
    """Streak sparks flying out: uneven angles and lengths, bright heads, shrink and break into dashes, then specks.
    Knobs: count (9), spread (deg, 360), direction (deg, 0 = right, CCW). spread=70 gives a cone along v_out."""
    rng = ctx.rng()
    n = int(ctx.param("count", 9))
    spread = math.radians(ctx.param("spread", 360))
    dirn = math.radians(ctx.param("direction", 0))
    full = spread >= TAU - 1e-6
    if full:
        base = rng.uniform(0, TAU)
        ang = [base + TAU * i / n + rng.uniform(-0.35, 0.35) * TAU / n for i in range(n)]
    else:
        step = spread / n  # stratified across the cone, jittered: uneven but fanned
        ang = [dirn - spread / 2 + step * (i + 0.5) + rng.uniform(-0.4, 0.4) * step for i in range(n)]
    pattern = [1.0, 0.6, 0.3, 0.85, 0.45, 0.7]
    spd = [rng.uniform(0.6, 1.0) for _ in range(n)]
    lens = [pattern[i % len(pattern)] * rng.uniform(0.85, 1.1) for i in range(n)]
    wids = [rng.uniform(0.06, 0.095) for _ in range(n)]
    u = ctx.u
    cv = ctx.cv
    ox, oy = (0.0, 0.0) if full else (-0.78 * math.cos(dirn), -0.78 * math.sin(dirn))
    reach = 0.6 if full else 1.6
    if not full:  # the middle of the cone flies fastest, the edges lag: a spray, not a wall
        spd = [v * (0.55 + 0.45 * math.cos(min(abs(a_ - dirn) / (spread / 2), 1.0) * math.pi / 2))
               for v, a_ in zip(spd, ang)]
    start = 0.3 if full else 0.2
    # one scale for every spark so the fastest just reaches the safe edge: keeps the fan's shape
    fit = min((_ray_limit(ox, oy, a_, 0.95) - start) / (reach * s_) for a_, s_ in zip(ang, spd))
    reach *= min(1.0, fit)
    if u < 0.15:  # contact pop at the origin
        cv.disc("body", ox, oy, 0.13)
        cv.disc("core", ox, oy, 0.09)
    for i in range(n):
        a = ang[i]
        h = start + reach * spd[i] * L.ease_out(u, 1.8)
        ln = (0.22 + lens[i] * 0.38) * (1 - 0.7 * u)
        w = wids[i] * (1 - 0.55 * u)
        hx, hy = ox + h * math.cos(a), oy + h * math.sin(a)
        if u >= 0.99:
            cv.disc("body", hx, hy, max(w * 0.45, 0.02))
            continue
        steps = 30
        ts = [j / steps for j in range(steps + 1)]
        path = [(hx - ln * t * math.cos(a), hy - ln * t * math.sin(a)) for t in ts]
        ws = [w * L.taper(t, 0.1, 0.9) for t in ts]
        if u > 0.6:  # two dashes
            cv.poly("body", L.ribbon(path[:14], ws[:14]))
            cv.poly("body", L.ribbon(path[18:27], [x * 0.8 for x in ws[18:27]]))
        else:
            cv.poly("body", L.ribbon(path, ws))
            if u < 0.45:
                cv.poly("core", L.ribbon(path[:12], [x * 0.45 for x in ws[:12]]))


def preset_speedlines(ctx):
    """Speed lines trailing an object that moves left (heads left, tails right). Knobs: count (8), angle (deg, rotates
    the set), curve (0.08)."""
    rng = ctx.rng()
    n = int(ctx.param("count", 8))
    rot = math.radians(ctx.param("angle", 0))
    curve = ctx.param("curve", 0.08)
    ys = []
    slots = np.linspace(-0.78, 0.78, n)  # stratified, then jittered: uneven but spread out
    for y in slots:
        ys.append(float(y + rng.uniform(-0.6, 0.6) * (1.56 / max(n - 1, 1)) * 0.5))
    pattern = [1.0, 0.6, 0.3, 0.8, 0.45, 0.95, 0.35, 0.7, 0.55, 0.25]
    order = rng.permutation(n)
    u = ctx.u
    cv = ctx.cv
    for i, y0 in enumerate(ys):
        pk = pattern[order[i] % len(pattern)]
        length = 1.75 * pk * rng.uniform(0.88, 1.0)
        x0 = -0.92 + rng.uniform(0, 1.8 - length) * 0.45
        tilt = math.radians(rng.uniform(-3, 3))
        w = rng.uniform(0.04, 0.075) * (1 - 0.45 * u)
        a = 0.78 * L.ease_out(u, 1.5)  # the head end retracts toward the tail
        b = 1.0 - 0.06 * u
        steps = 40
        ts = [a + (b - a) * j / steps for j in range(steps + 1)]
        pts = []
        for t in ts:
            x, y = x0 + length * t, y0 - curve * t * t + math.tan(tilt) * length * t
            pts.append((x * math.cos(rot) - y * math.sin(rot), x * math.sin(rot) + y * math.cos(rot)))
        ws = [w * L.taper((t - a) / max(b - a, 1e-6), 0.06, 0.9) for t in ts]
        if u > 0.65:
            cv.poly("body", L.ribbon(pts[:20], ws[:20]))
            cv.poly("body", L.ribbon(pts[25:34], [x * 0.75 for x in ws[25:34]]))
        else:
            cv.poly("body", L.ribbon(pts, ws))
            if u < 0.3 and pk >= 0.8:
                cv.poly("core", L.ribbon(pts[:16], [x * 0.4 for x in ws[:16]]))


PRESETS = {"smear": preset_smear, "burst": preset_burst, "ring": preset_ring, "sparks": preset_sparks,
           "speedlines": preset_speedlines}


# ====================================================================== sheet

def load_draw(spec: str):
    path, _, fn = spec.partition(":")
    if not fn:
        raise SystemExit("--draw must look like path/to/file.py:function")
    sp = importlib.util.spec_from_file_location("vfx_custom_draw", path)
    mod = importlib.util.module_from_spec(sp)
    sp.loader.exec_module(mod)
    return getattr(mod, fn)


def default_holds(preset: str | None, cells: int) -> list[int]:
    if cells == 4:
        return [1, 1, 1, 1]
    pat = HOLDS16.get(preset or "", None)
    if pat and cells % 16 == 0:
        return [h * (cells // 16) for h in pat]
    return [1] * cells


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--preset", choices=sorted(PRESETS))
    g.add_argument("--draw", help="custom per-drawing function, file.py:function")
    ap.add_argument("--layout", default="4x4", help="2x2, 4x4, 8x8 (or CxR with 1024 divisible)")
    ap.add_argument("--out", required=True)
    ap.add_argument("--preview", help="preview path (default: <out>_preview.png)")
    ap.add_argument("--holds", help="cells per drawing, comma list summing to the cell count")
    ap.add_argument("--palette", choices=sorted(PALETTES), default="anime")
    ap.add_argument("--body"), ap.add_argument("--core"), ap.add_argument("--rim")
    ap.add_argument("--rim-px", type=int, help="dark rim width in final px (0 = none)")
    ap.add_argument("--body-alpha", type=float, default=1.0)
    ap.add_argument("--pad", type=int, help="transparent padding per cell side, px")
    ap.add_argument("--hidden", choices=["white", "bleed"], default="white",
                    help="RGB under alpha 0: white (project rule) or bleed (nearest art colour)")
    ap.add_argument("--mirror", action="store_true", help="mirror every cell left-right (bake the other facing)")
    ap.add_argument("--seed", type=int, default=7)
    ap.add_argument("--param", action="append", default=[], help="preset knob, name=value (repeatable)")
    ap.add_argument("--lifetime", type=float, help="planned particle Lifetime (s), for the preview labels")
    a = ap.parse_args(argv)

    cols, rows = L.parse_layout(a.layout)
    if L.SHEET % cols or L.SHEET % rows:
        raise SystemExit("1024 must divide exactly by the layout")
    cell = L.SHEET // cols
    if cell != L.SHEET // rows:
        raise SystemExit("make_sheet draws square cells only; use 2x2, 4x4 or 8x8")
    cells = cols * rows
    pad = a.pad if a.pad is not None else L.DEFAULT_PAD.get(cols, max(8, cell // 16))
    rim = a.rim_px if a.rim_px is not None else L.DEFAULT_RIM.get(cols, 2)
    pal = dict(PALETTES[a.palette])
    for k in ("body", "core", "rim"):
        if getattr(a, k):
            pal[k] = getattr(a, k)
    params = {}
    for p in a.param:
        k, _, v = p.partition("=")
        params[k.strip()] = v.strip()
    holds = [int(x) for x in a.holds.split(",")] if a.holds else default_holds(a.preset, cells)
    if sum(holds) != cells or min(holds) < 1:
        raise SystemExit(f"--holds must be positive and sum to {cells}, got {holds} (sum {sum(holds)})")
    draw = PRESETS[a.preset] if a.preset else load_draw(a.draw)
    D = len(holds)
    last_start = sum(holds[:-1]) / cells

    sheet = np.zeros((L.SHEET, L.SHEET, 4), np.uint8)
    drawings = []
    for d in range(D):
        u = (sum(holds[:d]) / cells) / last_start if D > 1 else 0.0
        cv = L.Canvas(cell, pad, rim)
        draw(Ctx(cv, d, D, min(u, 1.0), a.seed, params))
        body, core = cv.masks()
        rgb, alpha = L.compose(body, core, pal, rim, a.body_alpha)
        img = L.to_rgba8(rgb, alpha, a.hidden)
        if a.mirror:
            img = img[:, ::-1]
        # hard guarantee: nothing inside the padding
        img[:pad, :, 3] = 0
        img[-pad:, :, 3] = 0
        img[:, :pad, 3] = 0
        img[:, -pad:, 3] = 0
        drawings.append(img)
    labels, k = [], 0
    boxes = list(L.cell_boxes(L.SHEET, cols, rows))
    for d, h in enumerate(holds):
        for j in range(h):
            _, (x0, y0, x1, y1) = boxes[k]
            sheet[y0:y1, x0:x1] = drawings[d]
            labels.append(f"d{d + 1}" + (f" {j + 1}/{h}" if h > 1 else ""))
            k += 1
    # white RGB wherever alpha ended at 0 (the padding clear above can create some)
    if a.hidden == "white":
        z = sheet[..., 3] == 0
        sheet[z, :3] = 255
    out = Image.fromarray(sheet, "RGBA")
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    out.save(a.out, optimize=True)
    name = a.preset or a.draw
    timing = ""
    if a.lifetime:
        timing = f" | Lifetime {a.lifetime:.2f}s -> {1000 * a.lifetime / cells:.1f} ms/cell"
    title = f"{os.path.basename(a.out)} | {name} {a.layout} | holds {','.join(map(str, holds))}{timing}"
    pv = a.preview or os.path.splitext(a.out)[0] + "_preview.png"
    L.preview(out, cols, rows, pad, labels, title=title).save(pv)
    print(f"wrote {a.out} ({cols}x{rows}, cell {cell}px, pad {pad}px, rim {rim}px, {D} drawings, holds {holds})")
    print(f"wrote {pv}")


if __name__ == "__main__":
    main()
