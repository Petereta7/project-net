"""Custom make_sheet --draw functions for the Project NET VFX polish pass (luminance-only sheets).

Every function draws white shapes; alpha carries the shape (hard 4x-supersampled edges) and, where stated, an inner
value gradient (denser centre) so additive / LightEmission layers read a hot core. Colour comes from the emitter.

  burst            impact_burst_4x4   holds 2,2,3,3,3,3   OneShot 0.30 s
  shock_ring       shock_ring_4x4     holds 2 x 8         OneShot 0.27 s
  charge           spike_charge_4x4   16 unique frames    Loop (seamless: frame 16 -> frame 1)
  sp_ripple        stillpoint_ripple  holds 2 x 8         OneShot 0.35 s
  sp_lines         stillpoint_lines   holds 2 x 8         OneShot 0.30 s
"""
from __future__ import annotations

import math

import numpy as np
from PIL import Image

TAU = 2 * math.pi
cos, sin = math.cos, math.sin


# --------------------------------------------------------------------- helpers

def _sstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def pnoise(a: float, seed: int, k: int = 3) -> float:
    """Periodic smooth noise of an angle in 0..1 (integer harmonics, so no seam at 0 / 2pi)."""
    r = np.random.default_rng(seed)
    v, amp = 0.0, 0.5
    for h in range(1, k + 1):
        v += amp * math.sin(h * a + r.uniform(0, TAU)) * (1 if h == 1 else r.uniform(0.6, 1.2))
        amp *= 0.55
    return min(1.0, max(0.0, 0.5 + 0.55 * v))


def radial_alpha(cv, lo: float, r0: float, r1: float):
    """Multiply the body mask by a radial value ramp: 1 inside r0, `lo` beyond r1 (the hot-core gradient)."""
    a = np.asarray(cv.body_img, np.float32)
    n = cv.n
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    r = np.hypot(xx - n / 2, yy - n / 2) / cv.scale
    g = lo + (1 - lo) * (1 - _sstep(r0, r1, r))
    cv.body_img.paste(Image.fromarray(np.clip(a * g, 0, 255).astype(np.uint8)))


def needle(cv, layer, a, r0, r1, w, fill=255):
    """Thin triangle from radius r0 (base, width w) to a point at r1 along angle a."""
    nx, ny = -sin(a), cos(a)
    bx, by = r0 * cos(a), r0 * sin(a)
    cv.poly(layer, [(bx + nx * w / 2, by + ny * w / 2), (r1 * cos(a), r1 * sin(a)), (bx - nx * w / 2, by - ny * w / 2)],
            fill)


def diamond(cv, layer, x, y, a, ln, w, fill=255):
    """A crystalline shard: a 4-point diamond along angle a, length ln, width w (head slightly forward)."""
    dx, dy, nx, ny = cos(a), sin(a), -sin(a), cos(a)
    cv.poly(layer, [(x + dx * ln * 0.55, y + dy * ln * 0.55), (x + nx * w / 2, y + ny * w / 2),
                    (x - dx * ln * 0.45, y - dy * ln * 0.45), (x - nx * w / 2, y - ny * w / 2)], fill)


# --------------------------------------------------------------------- impact burst

def burst(ctx):
    """Anime burst: hot star (2 drawings) -> ring + detached shards -> ring arcs + teardrops -> fragments -> specks.
    Luminance-only; the alpha is densest at the centre (hot core) and falls to ~0.7 at the rim of the safe area."""
    L, cv, d = ctx.lib, ctx.cv, ctx.d
    rng = ctx.rng()
    n = 9
    base = rng.uniform(0, TAU)
    ang = [base + TAU * i / n + rng.uniform(-0.28, 0.28) * TAU / n for i in range(n)]
    lens = [(0.97 if i % 2 == 0 else 0.62) * rng.uniform(0.82, 1.03) for i in range(n)]
    wids = [rng.uniform(0.08, 0.12) for _ in range(n)]
    # secondary needles between the main spikes (medium / small shapes)
    nd = [(ang[i] + (ang[(i + 1) % n] + (TAU if i == n - 1 else 0) - ang[i]) * rng.uniform(0.35, 0.65),
           rng.uniform(0.38, 0.7)) for i in range(n) if rng.uniform() < 0.6]
    chips = [(rng.uniform(0, TAU), rng.uniform(0.55, 0.85), rng.uniform(0.03, 0.06), rng.uniform(0.6, 1.4))
             for _ in range(7)]

    def star(grow, valley, layer, scale=1.0, fill=255):
        pts = []
        for i in range(n):
            a, a2 = ang[i], ang[(i + 1) % n]
            if a2 < a:
                a2 += TAU
            mid = (a + a2) / 2
            rv = valley * (0.85 + 0.3 * L.fbm1(i * 0.7, ctx.seed + 1, 2))
            pts.append((lens[i] * grow * scale * cos(a), lens[i] * grow * scale * sin(a)))
            pts.append((rv * cos(mid), rv * sin(mid)))
        cv.poly(layer, pts, fill)

    if d == 0:  # the hit: compact, fat, hottest
        star(0.84, 0.31, "body")
        for a, ln in nd:
            needle(cv, "body", a, 0.18, ln * 0.85, 0.05)
        star(0.84, 0.17, "core", 0.56)
        cv.disc("core", 0, 0, 0.23)
        if not ctx.param("twotone", 0):
            radial_alpha(cv, 0.72, 0.15, 0.9)
        return
    if d == 1:  # full reach, spikes thinner, hot centre shrinking, the ring is born inside
        star(1.0, 0.24, "body")
        for a, ln in nd:
            needle(cv, "body", a, 0.2, ln, 0.035)
        star(1.0, 0.12, "core", 0.4)
        cv.disc("core", 0, 0, 0.13)
        if not ctx.param("twotone", 0):
            radial_alpha(cv, 0.72, 0.15, 0.9)
        return
    s = {2: 0.08, 3: 0.36, 4: 0.66, 5: 0.93}[d]
    # ring: expands fast, thins, opens gaps, thicker on one side
    rr = 0.36 + 0.42 * L.ease_out(s, 2.0)
    th = 0.15 * (1 - s) ** 1.4 + 0.012
    thr = 0.12 + 0.6 * s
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
        path = [(rr * cos(a), rr * sin(a)) for a in sg]
        m = len(sg) - 1
        ws = [th * (0.6 + 0.8 * L.fbm1(a * 0.5, ctx.seed + 9, 2)) * min(1, 4 * j / m, 4 * (m - j) / m) ** 0.7
              for j, a in enumerate(sg)]
        cv.poly("body", L.ribbon(path, ws))
        if s < 0.3:
            cv.poly("core", L.strip(path, ws, 0.0, 0.3))
    # spikes detach and fly outward as shards beyond the ring (head = outer end, widest)
    for i in range(n):
        a = ang[i]
        if s > 0.6 and i % 3 == 1:
            continue
        inner_edge = rr + th * 0.8 + 0.07
        ln = lens[i] * 0.4 * (1 - 0.7 * s)
        h = min(0.97, inner_edge + ln + 0.12 * L.ease_out(s, 1.5))
        ln = min(ln, h - inner_edge)
        w = wids[i] * (1 - 0.55 * s)
        hx, hy = h * cos(a), h * sin(a)
        if s > 0.85:
            cv.disc("body", hx, hy, max(w * 0.38, 0.022))
        elif s > 0.5:
            L.teardrop(cv, "body", hx, hy, a, ln * 0.8, w * 0.85)
        else:
            steps = 30
            ts = [j / steps for j in range(steps + 1)]
            path = [((h - ln * t) * cos(a), (h - ln * t) * sin(a)) for t in ts]
            cv.poly("body", L.ribbon(path, [w * L.taper(t, 0.12, 0.9) for t in ts]))
    # small chips: drift outward and shrink (small shapes, uneven)
    for k, (a, r0, sz, asp) in enumerate(chips):
        if s < 0.2 or (s > 0.85 and k % 2):
            continue
        r = min(0.95, r0 + 0.12 * s)
        z = sz * (1.1 - 0.7 * s)
        if s > 0.85:
            cv.disc("body", r * cos(a), r * sin(a), max(z * 0.4, 0.02))
        else:
            diamond(cv, "body", r * cos(a), r * sin(a), a + 0.4 * (asp - 1), z * 2.2 * asp, z)
    if not ctx.param("twotone", 0):
        radial_alpha(cv, 0.72, 0.15, 0.9)


# --------------------------------------------------------------------- shock ring

def shock_ring(ctx):
    """Thin ring: closed and bright-edged for 2 drawings, then opens into tapering arcs that thin away. The particle
    Size does most of the growth (0.5 -> 4 studs); the texture adds a little ease-out expansion so it never stalls."""
    L, cv = ctx.lib, ctx.cv
    u = ctx.d / max(ctx.D - 1, 1)
    rr = 0.6 + 0.34 * L.ease_out(u, 1.6)
    th = 0.105 * (1 - u) ** 1.3 + 0.014
    thr = 0.0 if ctx.d < 2 else 0.08 + 0.62 * (u - 0.2) / 0.8
    N = 300
    if thr <= 0:
        segs = [[TAU * i / N for i in range(N + 1)]]
    else:
        segs, cur = [], []
        for i in range(N + 1):
            a = TAU * i / N
            if pnoise(a * 2, ctx.seed + 11, 4) > thr:
                cur.append(a)
            elif cur:
                segs.append(cur)
                cur = []
        if cur:
            segs.append(cur)
    for sg in segs:
        if len(sg) < 14:
            continue
        closed = len(sg) == N + 1
        path = [(rr * cos(a), rr * sin(a)) for a in sg]
        m = len(sg) - 1
        ws = []
        for j, a in enumerate(sg):
            w = th * (0.4 + 1.2 * pnoise(a, ctx.seed + 5, 2))  # one side clearly thicker
            if not closed:
                w *= min(1, 4 * j / m, 4 * (m - j) / m) ** 0.7
            ws.append(w)
        cv.poly("body", L.ribbon(path, ws), 255 if ctx.param("twotone", 0) else 205)  # body a touch below 1 ...
        if u < 0.45:
            cv.poly("core", L.strip(path, ws, 0.0, 0.4))  # ... the outer (leading) edge is the hot, solid part
    if ctx.d >= 5:  # last drawings: a few specks shed off the arcs
        rng = ctx.rng()
        for k in range(6):
            a = rng.uniform(0, TAU)
            if pnoise(a * 2, ctx.seed + 11, 4) > thr * 0.9:
                cv.disc("body", (rr + 0.04) * cos(a), (rr + 0.04) * sin(a), 0.018 + 0.01 * (k % 2))


# --------------------------------------------------------------------- spike charge (loop)

def charge(ctx):
    """Looping gather: uneven radial streaks are pulled in (accelerating, a slight spiral) and swallowed by a bright
    pulsing point with an uneven 4-arm glint. Seamless over 16 frames: every streak runs an integer number of cycles
    per loop (1 or 2) and the pulse is periodic. Streak heads (inner ends) are widest; they grow out of nothing."""
    L, cv = ctx.lib, ctx.cv
    ph = ctx.d / ctx.D  # 0 .. 15/16, never 1 (that would duplicate frame 1 at the seam)
    rng = ctx.rng()
    n = 17
    ang = [TAU * i / n + rng.uniform(-0.4, 0.4) * TAU / n for i in range(n)]
    cyc = [int(c) for c in rng.choice([1, 1, 2], n)]
    phi = [(i * 0.618 + rng.uniform(-0.12, 0.12)) % 1.0 for i in range(n)]  # spread births evenly-ish in time
    lens = [float(rng.choice([0.62, 0.44, 0.3, 0.52, 0.36])) * rng.uniform(0.85, 1.1) for _ in range(n)]
    wid = [rng.uniform(0.036, 0.062) for _ in range(n)]
    swirl = 0.32
    for i in range(n):
        p = (ph * cyc[i] + phi[i]) % 1.0  # 0 = born at the rim, 1 = swallowed
        rh = 0.95 - 0.83 * p ** 1.6  # accelerates inward
        if rh < 0.17:
            continue
        grow = min(1.0, p / 0.2)  # grows out of nothing at the rim: no pop-in
        ln = lens[i] * grow * (0.35 + 0.65 * rh)
        rt = min(0.965, rh + ln)
        if rt - rh < 0.025:
            continue
        steps = 30
        path, ws = [], []
        w = wid[i] * (0.75 + 0.45 * p) * (0.5 + 0.5 * grow)
        for j in range(steps + 1):
            t = j / steps
            r = rh + (rt - rh) * t
            a = ang[i] + swirl * (r - rh)  # the tail lags: a gentle spiral in
            path.append((r * cos(a), r * sin(a)))
            ws.append(w * L.taper(t, 0.08, 0.8))
        cv.poly("body", L.ribbon(path, ws))
        if p > 0.5:  # near the centre the head heats up
            cv.poly("core", L.ribbon(path[:9], [x * 0.5 for x in ws[:9]]))
    pulse = 0.5 + 0.5 * sin(TAU * 2 * ph)
    cv.disc("body", 0, 0, 0.16 + 0.03 * pulse, 140)  # glow disc (alpha ~0.55)
    arms = [0.34, 0.19, 0.29, 0.16]
    for k, ln in enumerate(arms):
        needle(cv, "core", math.radians(18 + 90 * k), 0.0, ln * (0.8 + 0.25 * pulse), 0.07)
    cv.disc("core", 0, 0, 0.07 + 0.02 * pulse)


# --------------------------------------------------------------------- Stillpoint ripple

def sp_ripple(ctx):
    """Time-freeze ripple: a faceted, segmented crystal ring expands with a hard ease-out (it 'locks'), with inward ice
    needles and a hairline inner ring; then it frosts: segments split into diamond shards, then specks."""
    L, cv, d = ctx.lib, ctx.cv, ctx.d
    u = d / max(ctx.D - 1, 1)
    rng = ctx.rng()
    nv = 19
    va = sorted(TAU * i / nv + rng.uniform(-0.3, 0.3) * TAU / nv for i in range(nv))
    vr = [1 + rng.uniform(-0.035, 0.035) for _ in range(nv)]
    segw = [rng.choice([1.0, 1.0, 0.65, 1.35, 0.85]) for _ in range(nv)]
    drop = [rng.uniform(0, 1) for _ in range(nv)]
    tick = [rng.uniform(0, 1) < 0.45 for _ in range(nv)]
    tlen = [rng.uniform(0.07, 0.16) for _ in range(nv)]
    R = 0.38 + 0.56 * L.ease_out(u, 3.0)
    th = 0.075 * (1 - 0.55 * u) + 0.01
    gap = 0.018

    def vtx(i, r):
        a = va[i % nv]
        return (r * vr[i % nv] * cos(a), r * vr[i % nv] * sin(a))

    frost = max(0.0, (u - 0.4) / 0.6)  # 0 until drawing ~4, then 0 -> 1
    for i in range(nv):
        if frost > 0 and drop[i] < frost * 0.75:
            # this segment has frosted into 1-2 diamond shards drifting outward
            if frost > 0.95 and i % 2:
                continue
            a0, a1 = va[i], va[(i + 1) % nv] + (TAU if i == nv - 1 else 0)
            for k in range(1 if frost > 0.7 else 2):
                f = (k + 0.5) / (1 if frost > 0.7 else 2)
                a = a0 + (a1 - a0) * f
                r = R * (1 + 0.06 * frost) + 0.02 * k
                ln = (a1 - a0) * r * (0.55 if frost < 0.7 else 0.35) * (1 - 0.5 * frost)
                if frost > 0.95:
                    diamond(cv, "body", r * cos(a), r * sin(a), a + math.pi / 2, max(ln * 0.6, 0.05), 0.03)
                else:
                    diamond(cv, "body", r * cos(a), r * sin(a), a + math.pi / 2 + 0.25 * (k - 0.5), ln,
                            th * segw[i] * 1.3)
            continue
        # a straight facet segment between vertices i and i+1, gaps at the vertices (segmented, precise)
        a0, a1 = va[i], va[(i + 1) % nv] + (TAU if i == nv - 1 else 0)
        g = gap / max(R, 0.2)
        p0, p1 = vtx(i, R), vtx(i + 1, R)
        q0, q1 = vtx(i, R - th * segw[i]), vtx(i + 1, R - th * segw[i])

        def lerp(p, q, t):
            return (p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t)
        t0, t1 = g / (a1 - a0), 1 - g / (a1 - a0)
        cv.poly("body", [lerp(p0, p1, t0), lerp(p0, p1, t1), lerp(q0, q1, t1), lerp(q0, q1, t0)])
        if u < 0.3:  # bright outer edge early
            e = th * segw[i] * 0.4
            r0, r1 = vtx(i, R - e), vtx(i + 1, R - e)
            cv.poly("core", [lerp(p0, p1, t0), lerp(p0, p1, t1), lerp(r0, r1, t1), lerp(r0, r1, t0)])
        if tick[i] and frost < 0.5:  # an inward ice needle at the vertex
            a = va[i]
            needle(cv, "body", a + math.pi, -(R * vr[i] - th * 0.5), -(R * vr[i] - th - tlen[i] * (1 - frost)),
                   0.035)
    if u < 0.5:  # hairline inner ring, rotated: the 'clockwork' precision
        ri = R * 0.78
        for i in range(0, nv, 1):
            if i % 4 == 3:
                continue
            a0, a1 = va[i] + 0.12, va[(i + 1) % nv] + (TAU if i == nv - 1 else 0) + 0.12 - 0.07
            path = L.arc_path(0, 0, ri, a0, a1, n=12)
            cv.poly("body", L.ribbon(path, [0.016] * len(path)))


# --------------------------------------------------------------------- Stillpoint lines

def sp_lines(ctx):
    """'Time stopping' lines: many thin uneven radial lines rush inward and decelerate to a stop (heavy ease-out),
    heads (inner ends) widest, then they snap into dashes and dots. The centre (r < 0.24) stays clear."""
    L, cv = ctx.lib, ctx.cv
    u = ctx.d / max(ctx.D - 1, 1)
    rng = ctx.rng()
    n = 40
    ang = [TAU * i / n + rng.uniform(-0.45, 0.45) * TAU / n for i in range(n)]
    h0 = [rng.uniform(0.62, 0.9) for _ in range(n)]
    pat = [1.0, 0.55, 0.3, 0.8, 0.42, 0.68, 0.25, 0.9]
    lens = [pat[rng.integers(0, len(pat))] * rng.uniform(0.85, 1.1) * 0.5 for _ in range(n)]
    wid = [rng.uniform(0.014, 0.03) for _ in range(n)]
    stopr = [rng.uniform(0.25, 0.42) for _ in range(n)]
    for i in range(n):
        if u > 0.8 and i % 3 == 0:
            continue
        e = L.ease_out(min(1.0, u / 0.6), 3.2)  # rushes in, then stops dead by drawing ~5
        rh = h0[i] + (stopr[i] - h0[i]) * e
        ln = lens[i] * (0.45 + 0.55 * min(1, u / 0.25)) * (1 - 0.55 * max(0, (u - 0.5) / 0.5))
        rt = min(0.97, rh + ln)
        w = wid[i] * (1 - 0.4 * max(0, (u - 0.5) / 0.5))
        steps = 24
        path = [((rh + (rt - rh) * j / steps) * cos(ang[i]), (rh + (rt - rh) * j / steps) * sin(ang[i]))
                for j in range(steps + 1)]
        ws = [w * L.taper(j / steps, 0.06, 0.9) for j in range(steps + 1)]
        if u > 0.95:
            cv.disc("body", path[0][0], path[0][1], max(w * 0.7, 0.016))
        elif u > 0.6:  # snapped: a head dash + a stray dash
            cv.poly("body", L.ribbon(path[:11], ws[:11]))
            if i % 2:
                cv.poly("body", L.ribbon(path[14:21], [x * 0.8 for x in ws[14:21]]))
        else:
            cv.poly("body", L.ribbon(path, ws))
            if u < 0.35 and lens[i] > 0.38:
                cv.poly("core", L.ribbon(path[:7], [x * 0.5 for x in ws[:7]]))
