#!/usr/bin/env python3
"""Optimistic reachability bound: a forearm platform point can be anywhere within PLAT_MAX of its shoulder joint
(straight arm, platform zone top = wrist + 0.15) and the ball may rest on it from any direction, so the ball centre
must be within PLAT_MAX + r + 0.5 of the shoulder. Both forearms make the platform -> both shoulders must qualify
(each forearm's platform point sits 0.5 off the ball's vertical midline: use the per-side shoulder distance minus 0.5
lateral slack, i.e. the shoulder->ball distance after moving the ball 0.5 toward that shoulder sideways)."""
import sys, math, itertools
import numpy as np
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from measure import *

PLAT_MAX = math.hypot(0.5, 0.3943 + 0.3342 + 0.2586 + 0.5009 - U_LO)  # shoulder joint -> wrist+0.15 straight
NEED = PLAT_MAX + R_BALL + ARM_HALF

def short_by(B, pose, lean_deg=0.0, shift=0.0):
    root = V(0, 3, 0)
    cf = T(root)
    if lean_deg > 0:
        pose = lean(cf, pose, B, lean_deg, 1.0)
    sl, sr = shoulders(cf, pose)
    out = 0.0
    for s, sign in ((sl, -1), (sr, 1)):
        Bs = B + V(sign * ARM_HALF, 0, 0)
        d = np.linalg.norm(Bs - s)
        out = max(out, d - NEED)
    return max(0.0, out - shift)

if __name__ == "__main__":
    st = stance(0)
    def stats(points, name):
        res = {k: 0 for k in ("arms", "lean", "s05", "s10")}
        n = 0
        for B in points:
            n += 1
            a = short_by(B, st); l = short_by(B, st, 10.0)
            res["arms"] += a <= 0.05; res["lean"] += l <= 0.05
            res["s05"] += max(0, l - 0.5) <= 0.05; res["s10"] += max(0, l - 1.0) <= 0.05
        print(f"{name}: n {n}; reachable (any contact direction, optimistic): arms {100*res['arms']/n:.0f} %, +lean10 {100*res['lean']/n:.0f} %, +root 0.5 {100*res['s05']/n:.0f} %, +root 1.0 {100*res['s10']/n:.0f} %")
    dense = [box_world(X, Y, L) for X in np.linspace(-4.6, 4.6, 19) for Y in np.linspace(-0.8, 0.8, 5) for L in np.linspace(-3, 3, 13)]
    stats(dense, "box interior (ball centres)")
    top = [box_world(X, 0.8 + R_BALL, L) for X in np.linspace(-4.6, 4.6, 19) for L in np.linspace(-3, 3, 13)]
    stats(top, "top-face entry shell")
    front = [box_world(X, Y, 3 + R_BALL) for X in np.linspace(-4.6, 4.6, 19) for Y in np.linspace(-0.8, 0.8, 5)]
    stats(front, "front-face entry shell")
    # half-width of the reachable strip on the top-entry shell at L = 0 / 1.76
    for L in (0.0, 1.76, 3.0):
        xs = [X for X in np.linspace(0, 5.54, 300) if short_by(box_world(X, 0.8 + R_BALL, L), st, 10.0) <= 0.05]
        print(f"top-entry L={L:+.2f}: reachable |X| <= {max(xs) if xs else float('nan'):.2f} (arms + lean 10, optimistic)")
    print(f"PLAT_MAX {PLAT_MAX:.3f}, NEED (shoulder -> ball centre) {NEED:.3f}")
    # 18-point table bound column
    for (dn, L), (hn, Y), (sn, X) in itertools.product((("near", 0.0), ("far", 3.0)), (("low", -0.8), ("mid", 0.0), ("high", 0.8)), (("left", -4.6), ("centre", 0.0), ("right", 4.6))):
        B = box_world(X, Y, L)
        print(f"  {dn}/{hn}/{sn}: bound short-by arms {short_by(B, st):.2f}, +lean {short_by(B, st, 10.0):.2f}")
