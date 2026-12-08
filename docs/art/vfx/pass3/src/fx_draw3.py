"""Pass 3 (T-250, human 10:2x PM PST Dec 7: "the hit effects seem to static flat and a little too big ... sharper punchy
effect thats not so basic"): make_sheet --draw functions. Luminance-only like pass 2 (colour comes from the emitter).

  needle_burst   impact_needle_4x4   holds 3,3,3,3,4   OneShot 0.22 s
      A directional hit: +x of the cell = the ball's outgoing direction on screen (the view sets the particle
      Rotation to the screen angle of v_out, not a random 0..360). Uneven tapered needles (long ones forward, a short
      back-spray), a hot core only on the snap drawing, then the needles detach, thin, and erode into shards / specks.
      No fat star, no thick outline (the rim is the thin sheet rim).
  thin_ring      shock_thin_4x4     holds 2,2,2,3,3,4  OneShot 0.20 s
      A thin hairline ring that opens into 2-3 tapering arcs within the third drawing and sheds specks; the particle
      Size does the fast growth (ease-out), the texture never sits as a closed donut after the first two drawings.
"""
from __future__ import annotations

import math

TAU = 2 * math.pi
cos, sin = math.cos, math.sin


def _needle(cv, layer, a, r0, r1, w):
    """Tapered needle from radius r0 (base width w) to a point at r1 along angle a."""
    nx, ny = -sin(a), cos(a)
    bx, by = r0 * cos(a), r0 * sin(a)
    cv.poly(layer, [(bx + nx * w / 2, by + ny * w / 2), (r1 * cos(a), r1 * sin(a)), (bx - nx * w / 2, by - ny * w / 2)])


def _blade(cv, layer, a, r_tail, r_head, w):
    """A detached shard: widest near the head (outer end), sharp at both ends (a stretched diamond)."""
    dx, dy, nx, ny = cos(a), sin(a), -sin(a), cos(a)
    rm = r_tail + 0.72 * (r_head - r_tail)
    cv.poly(layer, [(r_head * dx, r_head * dy), (rm * dx + nx * w / 2, rm * dy + ny * w / 2),
                    (r_tail * dx, r_tail * dy), (rm * dx - nx * w / 2, rm * dy - ny * w / 2)])


def _star4(cv, layer, r, v):
    """A small sharp 4-point star (rotated 45 deg off the hit axis), outer radius r, valley v."""
    pts = []
    for i in range(8):
        a = math.pi / 4 + i * math.pi / 4
        rr = r if i % 2 == 0 else v
        pts.append((rr * cos(a), rr * sin(a)))
    cv.poly(layer, pts)


def _spikes(rng):
    """(angle, length, width-fraction): 2 long forward needles, 2 mid diagonals, a short back-spray, 2 side hairlines.
    Uneven on purpose (no two equal, no symmetry)."""
    j = lambda s: rng.uniform(-s, s)  # noqa: E731
    deg = math.radians
    return [
        (deg(0 + j(4)), 1.00, 0.11),     # the main forward needle (the hit axis)
        (deg(-17 + j(5)), 0.86, 0.09),   # forward, second
        (deg(31 + j(6)), 0.66, 0.10),    # forward-up diagonal
        (deg(-52 + j(6)), 0.54, 0.09),   # forward-down diagonal
        (deg(104 + j(8)), 0.40, 0.08),   # side hairline
        (deg(-118 + j(8)), 0.34, 0.08),  # side hairline
        (deg(172 + j(6)), 0.48, 0.10),   # back-spray
        (deg(-161 + j(6)), 0.30, 0.09),  # back-spray, short
    ]


def needle_burst(ctx):
    L, cv, d = ctx.lib, ctx.cv, ctx.d
    sp = _spikes(ctx.rng())
    rng = ctx.rng()
    chips = [(math.radians(rng.uniform(-70, 70)), rng.uniform(0.5, 0.8), rng.uniform(0.025, 0.045)) for _ in range(5)]
    if d == 0:  # the snap: needles at ~90 % reach from a small, sharp hot core (a 4-point star, never a ball-like disc)
        _star4(cv, "body", 0.2, 0.06)
        for a, ln, wf in sp:
            _needle(cv, "body", a, 0.05, 0.9 * ln, wf * ln * 1.1 + 0.03)
        _star4(cv, "core", 0.15, 0.045)
        for a, ln, wf in sp[:3]:
            _needle(cv, "core", a, 0.05, 0.55 * ln, wf * ln * 0.6 + 0.02)
        return
    if d == 1:  # full reach, thinner, the core already collapsed to a point; bases lift off the centre
        for a, ln, wf in sp:
            _needle(cv, "body", a, 0.1, 1.0 * ln * (0.97 + 0.03 * (a > 0)), wf * ln * 0.7 + 0.02)
        for a, ln, wf in sp[:2]:
            _needle(cv, "core", a, 0.12, 0.6 * ln, wf * ln * 0.35 + 0.012)
        return
    s = {2: 0.0, 3: 0.5, 4: 1.0}[d]
    # the needles detach into blades that keep flying out and thin (erode, never fade)
    for k, (a, ln, wf) in enumerate(sp):
        if s >= 0.5 and k in (4, 5, 7):
            continue  # the hairlines and the short back-spray are gone first
        head = min(0.97, ln * (1.0 + 0.06 * s) + 0.02)
        tail = head - ln * (0.55 - 0.35 * s)
        w = wf * ln * (0.55 - 0.3 * s) + 0.012
        if s >= 1.0:
            if k < 3:
                h = head * 0.98
                _blade(cv, "body", a, h - 0.09 - 0.04 * (k == 0), h, 0.035 + 0.01 * (k == 0))
            continue
        _blade(cv, "body", a, max(tail, 0.15), head, w)
    for k, (a, r, z) in enumerate(chips):
        if s >= 1.0 and k % 2:
            continue
        rr = min(0.95, r + 0.15 * s)
        z *= 1.0 - 0.45 * s
        _blade(cv, "body", a, rr - 2.6 * z, rr + 1.2 * z, 1.5 * z)


def thin_ring(ctx):
    L, cv, d = ctx.lib, ctx.cv, ctx.d
    u = d / max(ctx.D - 1, 1)
    rr = 0.72 + 0.24 * L.ease_out(u, 1.8)
    th = 0.032 * (1 - u) ** 1.1 + 0.008
    rng = ctx.rng()
    base = rng.uniform(0, TAU)
    centres = [base, base + 2.2 + rng.uniform(-0.2, 0.2), base + 4.1 + rng.uniform(-0.2, 0.2)]  # fixed: the arcs only shrink
    half = 0.0 if d == 0 else 0.18 + 0.75 * u  # closed only on the first drawing, then three gaps widen

    def open_at(a):
        for g in centres:
            dd = (a - g + math.pi) % TAU - math.pi
            if abs(dd) < half:
                return False
        return True

    N = 360
    if half == 0:
        segs = [[TAU * i / N for i in range(N + 1)]]
    else:
        start = centres[0] + half  # walk from a gap edge so no arc wraps across 0
        segs, cur = [], []
        for i in range(N + 1):
            a = start + TAU * i / N
            if open_at(a):
                cur.append(a)
            elif cur:
                segs.append(cur)
                cur = []
        if cur:
            segs.append(cur)
    for sg in segs:
        if len(sg) < 10:
            continue
        m = len(sg) - 1
        closed = m == N
        path = [(rr * cos(a), rr * sin(a)) for a in sg]
        ws = [th * (0.6 + 0.8 * (0.5 + 0.5 * sin(a + 0.7))) * (1 if closed else min(1, 5 * j / m, 5 * (m - j) / m) ** 0.8)
              for j, a in enumerate(sg)]
        cv.poly("body", L.ribbon(path, ws))
        if u < 0.3:
            cv.poly("core", L.strip(path, ws, 0.0, 0.45))
    if d >= 3:
        for k in range(4):
            a = centres[k % 3] + (half + 0.05) * (1 if k % 2 else -1)
            cv.disc("body", (rr + 0.03) * cos(a), (rr + 0.03) * sin(a), 0.014 + 0.006 * (k % 2))


def puff(ctx):
    """T-251: a small cel puff for the receive's sideways thump and the dive's floor dust (not a soft glow: hard-edged
    lobes that split and erode). +x of the cell = the push direction (the view aims it sideways off the platform /
    along the floor). 2x2: 4 drawings."""
    L, cv, d = ctx.lib, ctx.cv, ctx.d
    rng = ctx.rng()
    lobes = [(rng.uniform(-0.35, 0.45), rng.uniform(-0.3, 0.3), rng.uniform(0.22, 0.36)) for _ in range(5)]
    u = d / max(ctx.D - 1, 1)
    for k, (x, y, r) in enumerate(lobes):
        if u > 0.6 and k % 2:
            continue
        drift = 0.25 * L.ease_out(u, 1.6) * (1.2 if x > 0 else 0.6)
        rr = r * (0.85 + 0.35 * u) * (1 - 0.65 * max(0.0, u - 0.4) / 0.6)
        cx, cy = min(0.9 - rr, x + drift), y * (1 + 0.3 * u)
        cv.disc("body", cx, cy, rr)
        if u < 0.34:
            cv.disc("core", cx - rr * 0.25, cy + rr * 0.25, rr * 0.45)
    if u > 0.6:  # erode: two small specks shed forward
        for k in range(2):
            cv.disc("body", 0.62 + 0.12 * k, -0.15 + 0.3 * k, 0.04)
