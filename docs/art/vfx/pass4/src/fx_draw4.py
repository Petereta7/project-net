#!/usr/bin/env python3
"""Pass 4 hit-effect sheets (T-256): value-ramp art for our bright court, drawn from scratch.

Human (Dec 8): the hit effects read "static, flat, basic". The audit (docs/art/vfx/VFX_DESIGNER_ANALYSIS.md) measured why:
pass 3 is a flat white fill + a 3 px #1A0B33 outline (8 grey levels, ~half the lit pixels are outline), clean polygon
edges, 5 drawings held 3-4 cells. Pass 4 draws:
  * a HEAT field per shape (white-hot pinpoint core -> 3 value bands -> darker falloff toward the silhouette), mapped
    through soft-stepped bands with a ramp inside each band (cel bands, but 30+ grey levels);
  * torn, motion-aligned edges: jagged half-width noise, streaks running along each spike / arc (value + dry-brush
    hair splits in the tails), dashes when a streak breaks up;
  * a thin dark rim (2-3 px, grey 0.12) on the OUTER silhouette only. The emitter's Color multiplies it, so in game it
    is a dark tone of the hit colour, not a flat #1A0B33 everywhere;
  * a new drawing every cell for the star and the ring (snap -> flare -> detached streaks travelling out -> specks).

Greyscale value + alpha, alpha-over (LightEmission 0): the emitter's ColorSequence tints value (white -> grey bands).
RGB under alpha 0 is white. Deterministic (fixed seeds). Needs numpy, scipy, Pillow.

Reuses the vfx-flipbook skill's sheetlib (cell_boxes, preview, background tiles, to_rgba8). It does not use
make_sheet.py --draw: that API composes three flat tones (body / core / rim) from binary masks, and the point of pass 4
is a continuous value field.

  python3 fx_draw4.py [out_dir]      # default: the folder above this script (docs/art/vfx/pass4)
"""
from __future__ import annotations

import math
import os
import pathlib
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

HERE = pathlib.Path(__file__).resolve()
sys.path.insert(0, str(HERE.parents[5] / ".claude/skills/vfx-flipbook/scripts"))
import sheetlib as L  # noqa: E402

TAU = 2 * math.pi
RIM_V = 0.12  # rim grey (L 0.014 untinted): x the emitter colour = a dark tone of the hit colour


# ---------------------------------------------------------------- noise and curves

_TABS: dict[int, np.ndarray] = {}


def vnoise(x, seed: int):
    """Smooth 1-D value noise in 0..1, vectorised (period 256)."""
    tab = _TABS.get(seed)
    if tab is None:
        tab = np.random.default_rng(seed).random(257)
        tab[256] = tab[0]
        _TABS[seed] = tab
    x = np.asarray(x, np.float64)
    xi = np.floor(x)
    f = x - xi
    i = xi.astype(np.int64) % 256
    f = f * f * (3 - 2 * f)
    return tab[i] * (1 - f) + tab[i + 1] * f


def fbm(x, seed: int, octaves: int = 3):
    v, amp, f, tot = 0.0, 1.0, 1.0, 0.0
    for o in range(octaves):
        v = v + amp * vnoise(np.asarray(x) * f + 17.3 * o, seed + 31 * o)
        tot += amp
        amp *= 0.5
        f *= 2.13
    return v / tot


def sstep(a, b, x):
    t = np.clip((np.asarray(x, np.float64) - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def ease_out(u, p=2.0):
    return 1 - (1 - min(max(u, 0.0), 1.0)) ** p


def bands(stops, values, slopes):
    """Heat -> value: soft-stepped cel bands with a short ramp inside each band (the 'value bands' + 'falloff')."""
    stops, values, slopes = list(stops), list(values), list(slopes)
    lo, hi = [0.0] + stops, stops + [1.0001]

    def f(h):
        h = np.clip(h, 0, 1)
        k = np.digitize(h, stops)
        lo_a, hi_a = np.take(lo, k), np.take(hi, k)
        frac = (h - lo_a) / (hi_a - lo_a)
        return np.take(values, k) + np.take(slopes, k) * frac
    return f


# ---------------------------------------------------------------- canvas

class Cv:
    """Supersampled heat + alpha canvas. Coordinates: (0, 0) centre, +x right, +y up, radius 1 = the safe edge
    (inside padding + rim + 2 px), the same convention as sheetlib.Canvas."""

    def __init__(self, cell: int, pad: int, rim_px: float, ss: int = 4):
        self.cell, self.pad, self.rim, self.ss = cell, pad, rim_px, ss
        n = cell * ss
        self.n = n
        self.scale = (cell / 2 - pad - math.ceil(rim_px) - 2) * ss
        c = (np.arange(n) + 0.5 - n / 2) / self.scale
        self.xs, self.ys = c, -c
        self.A = np.zeros((n, n), bool)
        self.H = np.zeros((n, n), np.float32)

    def region(self, x0, y0, x1, y1):
        n, s = self.n, self.scale
        j0, j1 = int(max(0, math.floor(x0 * s + n / 2) - 2)), int(min(n, math.ceil(x1 * s + n / 2) + 2))
        i0, i1 = int(max(0, math.floor(n / 2 - y1 * s) - 2)), int(min(n, math.ceil(n / 2 - y0 * s) + 2))
        if j1 <= j0 or i1 <= i0:
            return None, None, None
        X, Y = np.meshgrid(self.xs[j0:j1], self.ys[i0:i1])
        return (slice(i0, i1), slice(j0, j1)), X, Y

    def heat(self, sl, m, h):
        """Union: alpha OR, heat MAX (overlapping spikes blend into one hot body)."""
        self.A[sl] |= m
        self.H[sl] = np.where(m, np.maximum(self.H[sl], h), self.H[sl])

    def paint(self, sl, m, h):
        """Painter's order: the new shape covers what is under it (cel lobes)."""
        self.A[sl] |= m
        self.H[sl] = np.where(m, h, self.H[sl])

    def cut(self, sl, m):
        self.A[sl] &= ~m
        self.H[sl] = np.where(m, 0, self.H[sl])

    def poly_mask(self, pts):
        """Boolean mask of a polygon (normalised coords) over its bounding region."""
        xs, ys = [p[0] for p in pts], [p[1] for p in pts]
        sl, X, Y = self.region(min(xs), min(ys), max(xs), max(ys))
        if sl is None:
            return None, None
        i0, j0 = sl[0].start, sl[1].start
        h, w = X.shape
        im = Image.new("L", (w, h), 0)
        ImageDraw.Draw(im).polygon([(self.n / 2 + x * self.scale - j0, self.n / 2 - y * self.scale - i0)
                                    for x, y in pts], fill=255)
        return sl, np.asarray(im) > 127

    def finish(self, bandfn, rim_v: float = RIM_V):
        """-> (value 0..1, alpha 0..1) at cell resolution. Rim = the outer silhouette dilated by rim px, under the art."""
        A = self.A
        V = np.where(A, bandfn(self.H), 0.0)
        if self.rim > 0:
            dist = ndimage.distance_transform_edt(~A)
            rim = (dist > 0) & (dist <= self.rim * self.ss)
            V = np.where(rim, rim_v, V)
            A = A | rim
        c, s = self.cell, self.ss
        a = A.reshape(c, s, c, s).mean(axis=(1, 3))
        p = (V * A).reshape(c, s, c, s).mean(axis=(1, 3))
        v = p / np.maximum(a, 1e-6)
        # feather the outer edge <= 1 px (as sheetlib.compose does for the rim): the edge's own (dark) value at low
        # alpha just outside the silhouette, so straight-alpha mips don't average it with the white hidden RGB
        def blur(x):
            return ndimage.uniform_filter(x, size=3, mode="constant")
        fb = 0.6 * blur(a)
        grow = fb > a
        vn = blur(v * a) / np.maximum(blur(a), 1e-6)
        v = np.where(grow, vn, v)
        a = np.maximum(a, fb)
        pad = self.pad
        for arr in (a,):
            arr[:pad, :] = arr[-pad:, :] = 0
            arr[:, :pad] = arr[:, -pad:] = 0
        return v, a


# ---------------------------------------------------------------- shape primitives

def spike(cv, ang, r0, r1, hw, I, *, bend=0.0, mode="attached", tear=0.35, split=0.0, dash=0.0, seed=0,
          origin=(0.0, 0.0), heat_floor=0.18, flat=None, taper_in=0.0):
    """A tapered spike / streak along angle `ang` from radius r0 to r1 (about `origin`).
    mode 'attached': widest at the base (r0), point at r1.  mode 'streak': widest just behind the head (r1), tail at r0.
    tear: jagged edge amount; split: 0..1 dry-brush hair split of the tail; dash: 0..1 breaks the streak into dashes.
    Heat: hottest on the centre line at the base (attached) or the head (streak), streaks of value along the length."""
    if r1 - r0 < 1e-3 or hw <= 0:
        return
    dx, dy = math.cos(ang), math.sin(ang)
    ox, oy = origin
    span = r1 - r0
    pts = [(ox + dx * r, oy + dy * r) for r in (r0, r1)]
    pad = hw + abs(bend) * span + 0.02
    sl, X, Y = cv.region(min(p[0] for p in pts) - pad, min(p[1] for p in pts) - pad,
                         max(p[0] for p in pts) + pad, max(p[1] for p in pts) + pad)
    if sl is None:
        return
    Xo, Yo = X - ox, Y - oy
    along = Xo * dx + Yo * dy
    across = -Xo * dy + Yo * dx
    t = (along - r0) / span
    across = across - bend * span * np.clip(t, 0, 1) ** 2
    tc = np.clip(t, 0, 1)
    if mode == "attached":
        prof = (1 - tc) ** 0.9 * (0.75 + 0.25 * sstep(0, 0.06, tc))
        if taper_in > 0:
            prof = prof * np.sqrt(sstep(0, taper_in, tc))
        tailness = tc
        along_heat = (1 - tc) ** 0.75
    else:
        prof = sstep(1.0, 0.74, tc) ** 0.7 * tc ** 1.25
        tailness = 1 - tc
        along_heat = np.clip(tc ** 1.5 + 0.3 * sstep(0.72, 0.93, tc), 0, 1)
    tear_t = tear * (0.25 + 0.75 * np.clip(tailness, 0, 1))  # crisp at the hot end, torn toward the tail
    jag = 1 + tear_t * ((fbm(along * 30 + seed * 3.1, seed + 1) - 0.5) * 1.5 + (vnoise(along * 80, seed + 2) - 0.5) * 0.4)
    hwt = hw * prof * np.maximum(jag, 0.2)
    m = (t >= 0) & (t <= 1) & (np.abs(across) < hwt)
    s = across / np.maximum(hwt, 1e-6)
    stripe = fbm(s * 2.4 + 9.7 * seed + 0.35 * t, seed + 5, 2)
    if split > 0:
        cut = sstep(1 - 0.75 * split, 1.0, tailness) * (0.25 + 0.35 * split)
        hair = np.abs(s - 0.3 * (vnoise(along * 7 + seed, seed + 8) - 0.5)) < 0.22  # one hair always survives
        m &= ~(((stripe < cut) | (stripe > 1 - 0.6 * cut)) & ~hair)
    if dash > 0:
        dn = vnoise(along * (11 + 5 * (seed % 3)) + seed * 7.7 + 0.9 * stripe, seed + 9)
        m &= ~((dn < 0.12 + 0.5 * dash * sstep(0.05, 0.5, tailness)) & (tailness > 0.15))
    if flat is not None:
        cv.paint(sl, m, np.float32(flat))
        return
    across_heat = 1 - np.abs(s) ** 1.7
    h = I * (heat_floor + (1 - heat_floor) * along_heat * across_heat) * (0.82 + 0.3 * stripe)
    cv.heat(sl, m, h.astype(np.float32))


def core(cv, rc, I, *, points=5, seed=0, sharp=6.0):
    """A small jagged hot core (never a ball-like disc): radius rc with `points` uneven flares."""
    if rc <= 0:
        return
    sl, X, Y = cv.region(-rc * 1.8, -rc * 1.8, rc * 1.8, rc * 1.8)
    r = np.hypot(X, Y)
    th = np.arctan2(Y, X)
    rng = np.random.default_rng(seed)
    ph = rng.uniform(0, TAU)
    fl = np.abs(np.cos(points * th / 2 + ph)) ** sharp
    edge = rc * (0.62 + 0.75 * fl + 0.18 * (fbm(th * 3, seed + 4) - 0.5))
    m = r < edge
    h = I * (0.5 + 0.6 * np.clip(1 - r / np.maximum(edge, 1e-6), 0, 1) ** 1.3)
    cv.heat(sl, m, h.astype(np.float32))


def shard(cv, x, y, ang, ln, w, h, seed=0):
    """A chip flying off: an uneven 4-point shard, long along its travel direction."""
    rng = np.random.default_rng(seed)
    dx, dy, nx, ny = math.cos(ang), math.sin(ang), -math.sin(ang), math.cos(ang)
    k = rng.uniform(0.25, 0.45)
    pts = [(x + dx * ln * 0.55, y + dy * ln * 0.55),
           (x + nx * w * rng.uniform(0.4, 0.6) + dx * ln * 0.05, y + ny * w * rng.uniform(0.4, 0.6) + dy * ln * 0.05),
           (x - dx * ln * 0.45, y - dy * ln * 0.45),
           (x - nx * w * k - dx * ln * 0.1, y - ny * w * k - dy * ln * 0.1)]
    sl, m = cv.poly_mask(pts)
    if sl is not None:
        cv.heat(sl, m, np.float32(h))


def dot(cv, x, y, r, h):
    sl, X, Y = cv.region(x - r, y - r, x + r, y + r)
    if sl is None:
        return
    m = np.hypot(X - x, Y - y) < r
    cv.heat(sl, m, np.float32(h))


# ---------------------------------------------------------------- 1. impact_star4_4x4

# (angle deg, length 0..1, base half-width, bend): +x = the ball's outgoing direction. Very different lengths; a short
# back-spray; no two alike, no symmetry.
STAR_SPIKES = [
    (0, 1.00, 0.13, 0.03), (-12, 0.86, 0.09, -0.06), (17, 0.80, 0.10, 0.07), (-29, 0.74, 0.08, -0.09),
    (37, 0.70, 0.13, 0.16), (-51, 0.66, 0.11, -0.15), (64, 0.58, 0.07, -0.08), (-78, 0.55, 0.07, 0.07),
    (101, 0.46, 0.06, 0.09), (-117, 0.40, 0.05, 0.0), (143, 0.58, 0.10, -0.12), (-159, 0.52, 0.09, 0.1),
    (174, 0.30, 0.05, 0.05),
]
STAR_BANDS = bands([0.20, 0.42, 0.66, 0.90], [0.36, 0.53, 0.70, 0.86, 1.0], [0.14, 0.14, 0.13, 0.09, 0.0])


def impact_star(cv, d, D):
    R = 0.97
    rng = np.random.default_rng(404)
    sp = [(math.radians(a + rng.uniform(-3, 3)), ln * rng.uniform(0.96, 1.02), w, b) for a, ln, w, b in STAR_SPIKES]
    chips = [(math.radians(a), r, v, z) for a, r, v, z in
             [(9, 0.30, 0.55, 0.07), (-22, 0.26, 0.6, 0.055), (29, 0.24, 0.55, 0.05), (-44, 0.22, 0.55, 0.05),
              (56, 0.2, 0.5, 0.045), (-70, 0.18, 0.5, 0.04), (128, 0.17, 0.42, 0.045), (-140, 0.16, 0.4, 0.04),
              (4, 0.42, 0.45, 0.045), (85, 0.15, 0.45, 0.035)]]
    # value decays gently: the emitter's ColorSequence already darkens toward violet, so don't double-darken
    I = [1.0, 0.98, 0.95, 0.92, 0.9, 0.88, 0.86, 0.84, 0.82, 0.8, 0.79, 0.78, 0.77, 0.76, 0.75, 0.74][d]

    def chip_at(j, s_):  # chips fly out with ease-out from the flare and tumble
        a, r, v, z = chips[j]
        rr = min(0.95, r + 0.06 + v * ease_out(s_, 1.7))
        return rr * math.cos(a + 0.1), rr * math.sin(a + 0.1), a + 0.35 * j + 1.2 * s_

    if d <= 2:  # snap -> flare: spikes grow out of a white-hot core
        reach = [0.68, 0.84, 0.92][d]
        wmul = [1.6, 1.2, 1.0][d]
        for k, (a, ln, w, b) in enumerate(sp):
            spike(cv, a, 0.0, reach * ln * R, w * wmul * (0.7 + 0.3 * ln), I, bend=b * reach, mode="attached",
                  tear=[0.25, 0.4, 0.5][d], split=[0.0, 0.4, 0.65][d], seed=k + 1)
        core(cv, [0.25, 0.14, 0.08][d], I * 1.2, points=5, seed=3)
        if d >= 1:
            for j in range(len(chips)):
                x, y, ang = chip_at(j, [0, 0.0, 0.1][d])
                z = chips[j][3]
                shard(cv, x, y, ang, z * 1.7, z * 0.75, 0.62 * I, seed=50 + j)
        return
    if d <= 10:  # the spikes detach into long streaks: heads keep travelling out, tails catch up, then break up
        k = (d - 3) / 7
        for i, (a, ln, w, b) in enumerate(sp):
            if ln < 0.42 and d >= 6 or ln < 0.56 and d >= 9:
                continue  # the short ones go first
            head = min(0.975, ln * R * (0.95 + 0.24 * ease_out(k, 1.5)))
            c = 0.05 + 0.45 * k ** 1.2 + 0.05 * (i % 3)
            tail = head * min(c, 0.85)
            ww = w * (0.6 - 0.32 * k) * (0.75 + 0.35 * ln)
            spike(cv, a + b * 0.2 * (1 - k), tail, head, ww, I, bend=b * 0.5, mode="streak",
                  tear=0.5 + 0.2 * k, split=min(1.0, 0.6 + 0.5 * k), dash=max(0.0, (d - 6) / 4), seed=i + 1,
                  heat_floor=0.2)
        if d == 3:
            core(cv, 0.05, I * 1.15, points=4, seed=5, sharp=10)
        for j in range(len(chips)):
            if j % 3 == 2 and d >= 7:
                continue
            x, y, ang = chip_at(j, 0.1 + 0.9 * (d - 2) / 9)
            zz = chips[j][3] * (1 - 0.5 * k)
            shard(cv, x, y, ang, zz * 1.8, zz * 0.7, 0.6 * I, seed=50 + j)
        return
    # specks: the last of the streak heads and the chips, drifting out and shrinking (short radial slivers, not dots)
    k = (d - 11) / 4
    for i, (a, ln, w, b) in enumerate(sp):
        if ln < 0.56 or (k > 0.4 and i % 2) or (k > 0.9 and i > 5):
            continue
        head = min(0.97, ln * R * 1.19 + 0.01 * k)
        L_ = (0.13 - 0.07 * k) * (0.6 + 0.5 * ln)
        spike(cv, a + b * 0.1, head - L_, head, w * 0.36 * (1 - 0.4 * k), I, mode="streak", tear=0.4, split=0.3,
              seed=i + 1, heat_floor=0.3)
    for j in range(len(chips)):
        if j % 3 == 2 or (k > 0.5 and j % 2):
            continue
        x, y, ang = chip_at(j, 1.0)
        a = chips[j][0]
        x, y = x + 0.04 * k * math.cos(a), y + 0.04 * k * math.sin(a)
        zz = chips[j][3] * 0.5 * (1 - 0.35 * k)
        shard(cv, x, y, a, zz * 2.4, zz * 0.8, 0.55 * I, seed=50 + j)


# ---------------------------------------------------------------- 2. ring4_4x4

RING_BANDS = bands([0.25, 0.48, 0.72, 0.92], [0.38, 0.55, 0.72, 0.88, 1.0], [0.14, 0.14, 0.13, 0.09, 0.0])


def ring(cv, d, D):
    """A broken, tapered shock ring: bright hairline leading (outer) edge, value bands across, a torn dry-brush inner
    edge with streaks running along the arc, small thorns, gaps that open unevenly, specks shed. The particle keeps
    one Size: the ring grows and thins inside the sheet."""
    u = d / (D - 1)
    R = 0.38 + 0.555 * ease_out(u, 2.4)
    th = 0.13 * (1 - u) ** 1.4 + 0.013
    I = 1.0 - 0.22 * u
    rng = np.random.default_rng(77)
    gaps = [(rng.uniform(0, TAU), g) for g in (1.0, 0.8, 0.55, 0.35)]  # (centre, growth weight): uneven gaps
    gaps = [(c, g) for (c, g) in gaps]
    sl, X, Y = cv.region(-(R + 0.12), -(R + 0.12), R + 0.12, R + 0.12)
    r = np.hypot(X, Y)
    a = np.arctan2(Y, X)
    # thickness around the ring: one side much heavier, never constant
    thick = th * (0.45 + 1.1 * fbm(a / TAU * 3 + 0.3, 7, 2) ** 1.4)
    keep = np.ones_like(r, float)
    if d > 0:
        for c, g in gaps:
            half = (0.05 + 0.85 * u ** 0.8) * g * (1 if d > 1 or g > 0.9 else 0.4)
            dd = np.abs((a - c + math.pi) % TAU - math.pi)
            keep = np.minimum(keep, np.clip((dd - half) / 0.95, 0, 1))  # long tapered arc ends
    thick = thick * keep ** 1.1
    outer = R + thick * 0.35
    inner_jag = (fbm(a * 9 + 3, 21, 3) - 0.5) * 0.55 + (vnoise(a * 40, 22) - 0.5) * 0.35
    inner = R - thick * (0.65 + inner_jag * (0.15 + 1.25 * u))
    m = (r < outer) & (r > inner) & (keep > 0)
    q = np.clip((r - inner) / np.maximum(outer - inner, 1e-6), 0, 1)  # 0 inner .. 1 outer (leading edge)
    stripe = fbm(q * 3.2 + 0.8 * a, 31, 2)  # streaks running along the arc
    m &= ~((q < 0.5) & (stripe < 0.15 + 0.4 * u) & (q < 0.2 + 0.4 * stripe))  # dry-brush inner edge
    h = I * (0.36 + 0.6 * q ** 1.4) * (0.85 + 0.25 * stripe) + 0.3 * I * (q > 0.8) * (thick > 0.016)
    cv.heat(sl, m, h.astype(np.float32))
    # thorns on the outer edge, swept a little the way the ring spins
    for k in range(7):
        ta = rng.uniform(0, TAU)
        ln = rng.uniform(0.035, 0.09) * (1 - 0.5 * u)
        dd = min(abs((ta - c + math.pi) % TAU - math.pi) - (0.05 + 0.85 * u ** 0.8) * g for c, g in gaps) if d else 1
        if dd < 0.15 or u > 0.85 and k % 2:
            continue
        tk = th * (0.45 + 1.1 * float(fbm(ta / TAU * 3 + 0.3, 7, 2)) ** 1.4)
        base = R + tk * 0.3
        ox, oy = base * math.cos(ta), base * math.sin(ta)
        spike(cv, ta + 0.35, 0.0, ln, 0.012 + 0.25 * tk, I * 0.9, mode="attached", tear=0.2, origin=(ox, oy),
              seed=60 + k, heat_floor=0.5)
    # specks shed off the arc ends once the gaps are open
    if d >= 5:
        for k, (c, g) in enumerate(gaps):
            half = (0.05 + 0.85 * u ** 0.8) * g
            for sgn in (-1, 1):
                if (k + (sgn > 0)) % 2 and u > 0.75:
                    continue
                aa = c + sgn * (half + 0.12 + 0.1 * u)
                rr = R + 0.02 + 0.03 * (k % 2)
                dot(cv, rr * math.cos(aa), rr * math.sin(aa), 0.014 + 0.006 * ((k + sgn) % 2), 0.6 * I)


# ---------------------------------------------------------------- 3. spark4_2x2 (Random)

SPARK_BANDS = bands([0.22, 0.45, 0.70, 0.90], [0.42, 0.58, 0.75, 0.9, 1.0], [0.12, 0.12, 0.1, 0.07, 0.0])


def _hairs(cv, x, top, bottom, n, seed, I=0.6, spread=0.024):
    """Dry-brush hairs fraying out of a spark's tail: they start inside the body (so they grow out of it, not beside
    it) and end at uneven lengths."""
    rng = np.random.default_rng(seed)
    for k in range(n):
        dx = spread * (k - (n - 1) / 2) + rng.uniform(-0.006, 0.006)
        end = bottom + rng.uniform(0, 0.45) * (top - bottom)
        spike(cv, -math.pi / 2, -top, -end, rng.uniform(0.016, 0.024), I, mode="attached", tear=0.25,
              origin=(x + dx, 0.0), seed=seed + k, heat_floor=0.35, bend=rng.uniform(-0.04, 0.04), taper_in=0.35)


def spark(cv, d, D):
    """Motion-blurred spark streaks for VelocityParallel: head (white-hot, widest) at the TOP, the blur tail down
    (pass 2's spark_streak convention), fraying into dry-brush hairs. Four variants for FlipbookMode Random."""
    up = math.pi / 2
    if d == 0:  # long needle, the tail frays into three hairs
        spike(cv, up, -0.35, 0.95, 0.085, 1.0, mode="streak", tear=0.3, split=0.7, seed=11, heat_floor=0.15)
        _hairs(cv, 0.0, 0.55, -0.95, 3, 21)
    elif d == 1:  # curved comet (a slight hook), flared head, a side spit
        spike(cv, up, -0.6, 0.93, 0.13, 1.0, bend=0.16, mode="streak", tear=0.45, split=0.8, seed=12, heat_floor=0.15)
        _hairs(cv, -0.06, 0.2, -0.92, 2, 22, spread=0.03)
        spike(cv, up + 0.5, 0.0, 0.16, 0.03, 0.7, mode="streak", tear=0.2, origin=(0.05, 0.6), seed=13)
    elif d == 2:  # stutter: a head and two broken dashes behind it
        spike(cv, up, 0.2, 0.95, 0.1, 1.0, mode="streak", tear=0.4, split=0.6, seed=14, heat_floor=0.2)
        spike(cv, up, -0.36, 0.08, 0.06, 0.72, bend=-0.04, mode="streak", tear=0.45, split=0.7, seed=15,
              heat_floor=0.2)
        spike(cv, up, -0.92, -0.52, 0.035, 0.55, mode="streak", tear=0.45, split=0.5, seed=16, heat_floor=0.2)
    else:  # short fat spark with a chip breaking off one side
        spike(cv, up, -0.3, 0.94, 0.17, 1.0, bend=-0.07, mode="streak", tear=0.5, split=0.85, seed=17,
              heat_floor=0.15)
        _hairs(cv, 0.02, 0.6, -0.85, 4, 24, spread=0.03)
        shard(cv, 0.19, 0.3, up - 0.35, 0.14, 0.06, 0.6, seed=18)


# ---------------------------------------------------------------- 4. puff4_2x2

# Flat cel bands (3 values + the rim): light / mid / shadow. Heat is written straight as the band code.
PUFF_BANDS = bands([0.4, 0.7], [0.5, 0.72, 0.95], [0.04, 0.04, 0.03])
PUFF_LIGHT, PUFF_MID, PUFF_SHADE = 0.85, 0.55, 0.2


LIGHT = (-0.62, 0.78)  # light from the upper left


def _curl(cv, x, y, r, open_ang, seed, back=0.6, bite=0.3):
    """A hooked crescent: a lumpy disc minus an offset disc, so both ends taper to curling points (a breaking-wave
    lick, not a round lobe). `open_ang` = the side the hook opens to. Flat cel bands: light on the side facing the
    light, mid elsewhere, a shadow crescent along the far outer edge."""
    sl, X, Y = cv.region(x - r * 1.2, y - r * 1.2, x + r * 1.2, y + r * 1.2)
    if sl is None:
        return
    dx, dy = X - x, Y - y
    th = np.arctan2(dy, dx)
    rr = np.hypot(dx, dy)
    outer = r * (1 + 0.1 * (fbm(th / TAU * 4 + seed, seed, 2) - 0.5))
    # back = crescent thickness at its back (fraction of r); bite = how far the cut pokes out of the open side
    ir = (2 - back + bite) / 2
    off = ir - 1 + back
    ix, iy = x + off * r * math.cos(open_ang), y + off * r * math.sin(open_ang)
    inner = np.hypot(X - ix, Y - iy) < r * ir
    m = (rr < outer) & ~inner
    lx, ly = LIGHT
    lit = np.hypot(dx - 0.42 * r * lx, dy - 0.42 * r * ly) < 0.78 * r * (1 + 0.1 * (fbm(th * 1.4, seed + 3, 2) - 0.5))
    shade = np.hypot(dx - 0.3 * r * lx, dy - 0.3 * r * ly) > 1.02 * r
    h = np.where(lit, PUFF_LIGHT, np.where(shade, PUFF_SHADE, PUFF_MID))
    cv.paint(sl, m, h.astype(np.float32))


def _hole(cv, x, y, r, ang, seed):
    """An erosion cut-in: a lumpy bean stretched along `ang` with a pointed end (not a circle), so the puff tears
    open from inside along its drift."""
    sl, X, Y = cv.region(x - r * 2.2, y - r * 2.2, x + r * 2.2, y + r * 2.2)
    if sl is None:
        return
    ca, sa = math.cos(ang), math.sin(ang)
    u_ = ((X - x) * ca + (Y - y) * sa) / (1.7 * r)
    v_ = (-(X - x) * sa + (Y - y) * ca) / r
    th = np.arctan2(v_, u_)
    edge = 0.8 + 0.45 * (fbm(th / TAU * 3 + seed, seed, 2) - 0.5) - 0.25 * np.clip(u_, 0, 1)  # thins to a point
    cv.cut(sl, np.hypot(u_, v_) < edge)


def puff(cv, d, D):
    """Receive / dive cel puff, +x = the push direction. Built from hooked crescents (a few heavy ones for the mass,
    smaller curls round the edge opening tangentially), painted in order so their band edges draw the inner
    structure. 4 drawings: pop -> billow -> torn open from inside -> curly fragments."""
    rng = np.random.default_rng(23)
    mass = [(-0.12, -0.05, 0.3, 2.2), (0.18, 0.02, 0.27, 0.6), (0.0, 0.2, 0.22, 1.6), (0.3, -0.16, 0.2, -0.6)]
    curls = []
    for k in range(8):
        a = k * TAU / 8 + rng.uniform(-0.3, 0.3)
        dist = rng.uniform(0.3, 0.42)
        r = rng.uniform(0.11, 0.17)
        curls.append((dist * math.cos(a) * 1.15, dist * math.sin(a) * 0.85, r, a + (1.9 if k % 2 else -1.9)))
    grow = [0.9, 1.0, 0.95, 0.8][d]
    drift = [0.0, 0.08, 0.16, 0.24][d]
    spin = 0.25 * d

    def place(x, y, r, S=1.3):
        x, y, r = x * S, y * S, r * S
        rr = r * grow
        cx = x * (0.85 + 0.1 * d) + drift * (1.2 if x > 0 else 0.6)
        cy = y * (0.9 + 0.08 * d) + 0.03 * d
        lim = 0.93 - rr * 1.1
        sc = min(1.0, lim / max(math.hypot(cx, cy), 1e-6))
        return cx * sc, cy * sc, rr

    for k, (x, y, r, o) in enumerate(mass):
        if d == 3 and k in (0, 2):
            continue
        cx, cy, rr = place(x, y, r)
        _curl(cv, cx, cy, rr, o + spin, seed=100 + k, back=1.15 if d < 3 else 0.8, bite=0.2)
    for k, (x, y, r, o) in enumerate(curls):
        if d == 0 and k % 2 or d == 3 and k % 3 == 0:
            continue
        cx, cy, rr = place(x, y, r)
        _curl(cv, cx, cy, rr, o + spin * (1 if k % 2 else -1), seed=200 + k, back=0.62, bite=0.35)
    hs = [(-0.08, 0.0, 0.11, 0.2), (0.22, -0.06, 0.09, -0.3), (-0.3, 0.1, 0.08, 0.5), (0.08, 0.22, 0.07, 0.1),
          (0.34, 0.12, 0.06, -0.1), (-0.15, -0.22, 0.07, 0.3)]
    if d >= 2:  # erosion: cut-ins grow from inside, stretched along the drift
        for j, (x, y, r, a) in enumerate(hs):
            if d == 2 and j > 3:
                continue
            _hole(cv, 1.3 * (x + drift * 0.7), 1.3 * y, 1.3 * r * (1.0 if d == 2 else 1.6), a, seed=300 + j)


# ---------------------------------------------------------------- 5. ink4_2x2 (Random)

INK_BANDS = bands([0.35, 0.7], [0.05, 0.12, 0.2], [0.03, 0.04, 0.04])  # all dark: the body IS the ink


def ink(cv, d, D):
    """Dark ink flecks (alpha-blended) for spike perfect / stuff contrast on our bright court. +x = the ball's
    outgoing direction. No light rim: the whole fleck is dark (value 0.05-0.24), with dry-brush streaks in a slightly
    lighter dark so it isn't a flat blot."""
    if d == 0:  # a long splat streak with droplets ahead of it
        spike(cv, 0.05, -0.85, 0.55, 0.2, 0.5, bend=0.05, mode="streak", tear=0.6, split=0.9, seed=501,
              heat_floor=0.0)
        for j, (x, y, r) in enumerate([(0.7, 0.07, 0.05), (0.84, -0.04, 0.03), (0.62, -0.14, 0.025),
                                       (0.92, 0.12, 0.018)]):
            dot(cv, x, y, r, 0.3)
    elif d == 1:  # a blot with three uneven torn prongs
        core(cv, 0.17, 0.4, points=4, seed=502, sharp=4)
        for j, (a, ln, w) in enumerate([(5, 0.9, 0.14), (-38, 0.6, 0.1), (47, 0.5, 0.09), (170, 0.35, 0.08)]):
            spike(cv, math.radians(a), 0.1, ln, w, 0.6, bend=0.06 * (-1) ** j, mode="attached", tear=0.6, split=0.7,
                  seed=510 + j, heat_floor=0.0)
    elif d == 2:  # a hooked comma with a fine spray behind
        spike(cv, 0.0, -0.55, 0.8, 0.24, 0.55, bend=-0.45, mode="streak", tear=0.5, split=0.8, seed=520,
              heat_floor=0.0)
        for j in range(6):
            a = math.radians(150 + 14 * j)
            dot(cv, -0.45 + 0.42 * math.cos(a), 0.05 + 0.42 * math.sin(a), 0.02 + 0.01 * (j % 3), 0.3)
    else:  # a cluster of three flecks of very different sizes
        for j, (x, y, a, ln, w) in enumerate([(-0.55, -0.05, 0.1, 0.95, 0.17), (-0.2, 0.42, 0.35, 0.5, 0.09),
                                              (0.05, -0.45, -0.3, 0.45, 0.08)]):
            spike(cv, a, 0.0, ln, w, 0.55, bend=0.08, mode="streak", tear=0.6, split=0.7, origin=(x, y),
                  seed=530 + j, heat_floor=0.0)
        dot(cv, 0.6, 0.12, 0.04, 0.3)
        dot(cv, 0.78, 0.02, 0.022, 0.3)


# ---------------------------------------------------------------- sheets

SHEETS = {
    # name: (draw, layout, lifetime s, bands, rim px, holds, note)
    "impact_star4_4x4": (impact_star, "4x4", 0.22, STAR_BANDS, 1.25, [1] * 16, "OneShot"),
    "ring4_4x4": (ring, "4x4", 0.20, RING_BANDS, 1.25, [1] * 16, "OneShot"),
    "spark4_2x2": (spark, "2x2", 0.30, SPARK_BANDS, 2.5, [1] * 4, "Random"),
    "puff4_2x2": (puff, "2x2", 0.18, PUFF_BANDS, 3.0, [1] * 4, "OneShot"),
    "ink4_2x2": (ink, "2x2", 0.25, INK_BANDS, 0.0, [1] * 4, "Random"),
}


def build(name, out_dir):
    draw, layout, life, bandfn, rim, holds, mode = SHEETS[name]
    cols, rows = L.parse_layout(layout)
    cell = L.SHEET // cols
    pad = L.DEFAULT_PAD[cols]
    sheet = np.zeros((L.SHEET, L.SHEET, 4), np.uint8)
    D = len(holds)
    imgs = []
    for d in range(D):
        cv = Cv(cell, pad, rim)
        draw(cv, d, D)
        v, a = cv.finish(bandfn)
        rgb = np.repeat((v * 255)[..., None], 3, axis=2)
        imgs.append(L.to_rgba8(rgb, a, "white"))
    labels, k = [], 0
    boxes = list(L.cell_boxes(L.SHEET, cols, rows))
    for d, h in enumerate(holds):
        for j in range(h):
            _, (x0, y0, x1, y1) = boxes[k]
            sheet[y0:y1, x0:x1] = imgs[d]
            labels.append(f"d{d + 1}" + (f" {j + 1}/{h}" if h > 1 else ""))
            k += 1
    z = sheet[..., 3] == 0
    sheet[z, :3] = 255
    out = Image.fromarray(sheet, "RGBA")
    path = os.path.join(out_dir, name + ".png")
    out.save(path, optimize=True)
    title = (f"{name}.png | pass 4 | {layout} {mode} | {D} drawings | Lifetime {life:.2f}s"
             + (f" -> {1000 * life / (cols * rows):.1f} ms/cell" if mode == "OneShot" else " (Random: one cell per particle)"))
    L.preview(out, cols, rows, pad, labels, title=title).save(os.path.join(out_dir, name + "_preview.png"))
    print(f"wrote {path}")
    return path


def main(argv):
    out_dir = argv[1] if len(argv) > 1 else str(HERE.parents[1])
    names = argv[2:] or list(SHEETS)
    for n in names:
        build(n, out_dir)


if __name__ == "__main__":
    main(sys.argv)
