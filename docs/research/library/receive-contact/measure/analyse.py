#!/usr/bin/env python3
import math, json, itertools, sys
import numpy as np
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from measure import *

SPHERE_R = arm_length("Right", {"pitch": -20}) * 0.995 + R_BALL + 2.0  # ArmReach.reachSpheres (Slack 2)

def smooth(x):
    x = clamp(x, 0, 1); return x * x * (3 - 2 * x)

POST_W_AT_KEY = 1 - smooth(0.05 / 0.15)  # ArmReach.postWeight(w0=1, since 0.05, release 0.15)

def evaluate(B):
    row = {}
    # contact frame: what is on screen: Stance (charge 0 / 1) + ArmReach at full weight (best case), Lean 10
    for tag, pose in (("st0", stance(0)), ("st1", stance(1))):
        raw = platform(ROOT_CF, pose); row[tag + "_raw"] = gap(B, raw)[0]
        reached = arm_reach(ROOT_CF, pose, B, 1.0, 10.0)
        pl = platform(ROOT_CF, reached)
        g, gax, q = gap(B, pl)
        row[tag + "_reach"] = g
        row[tag + "_reach_coords"] = platform_coords(B, pl)
        row[tag + "_hand_err"] = min(np.linalg.norm(pl[s]["hand"] - (B - V(0, 1, 0) + V(0.9 if s == "Right" else -0.9, 0, 0))) for s in ("Left", "Right"))
    # contact key (0.05 s later): ReceiveContact (+ pin drop) + ArmReach at the post weight toward the frozen point
    rc = receive_contact()
    row["rc_raw"] = gap(B, platform(ROOT_CF, rc))[0]
    plr = platform(ROOT_CF, arm_reach(ROOT_CF, rc, B, POST_W_AT_KEY, 10.0))
    row["rc_reach"] = gap(B, plr)[0]
    # ideal platform under the ball
    _, _, g0, e0, _ = ideal_platform(ROOT_CF, stance(0), B)
    _, _, g1, e1, _ = ideal_platform(ROOT_CF, stance(0), B, lean_deg=10)
    gs5, es5 = with_root_shift(stance(0), B, 0.5)
    gs10, es10 = with_root_shift(stance(0), B, 1.0)
    row.update(ideal_arms=e0, ideal_lean=e1, ideal_shift05=es5, ideal_shift10=es10,
               ideal_arms_gap=g0)
    sh = shoulders(ROOT_CF, stance(0))
    row["d_shoulder"] = min(np.linalg.norm(B - s) for s in sh)
    row["in_sphere"] = row["d_shoulder"] <= SPHERE_R
    return row

def fmt(x): return f"{x:+.2f}"

def table(points, title):
    lines = [f"### {title}", "",
             "| zone | ball centre (x right, y up, fwd) | box (X,Y,L) | gap@contact Stance+Reach (c0 / c1) | gap Stance no reach | gap@0.05 s ReceiveContact+Reach(w .74) | arms-only IK short by | +lean 10 | +root 0.5 | +root 1.0 | verdict |",
             "|---|---|---|---|---|---|---|---|---|---|---|"]
    rows = []
    for name, (X, Y, L) in points:
        B = box_world(X, Y, L)
        r = evaluate(B)
        def verdict(r):
            if r["ideal_arms"] <= 0.1: return "arms only"
            if r["ideal_lean"] <= 0.1: return "arms + lean"
            if r["ideal_shift05"] <= 0.1: return "needs root 0.5"
            if r["ideal_shift10"] <= 0.1: return "needs root 1.0"
            return "out of reach (>1 stud root)"
        v = verdict(r); r["verdict"] = v
        rows.append((name, B, r))
        lines.append(
            f"| {name} | ({B[0]:+.2f}, {B[1]:.2f}, {-B[2]:+.2f}) | ({X:+.2f},{Y:+.2f},{L:+.2f}) | "
            f"{r['st0_reach']:.2f} / {r['st1_reach']:.2f} | {r['st0_raw']:.2f} | {r['rc_reach']:.2f} | "
            f"{r['ideal_arms']:.2f} | {r['ideal_lean']:.2f} | {r['ideal_shift05']:.2f} | {r['ideal_shift10']:.2f} | {v} |")
    return lines, rows

if __name__ == "__main__":
    out = []
    # ---- required 18-point grid (box interior: faces of the un-inflated box) ----
    pts = []
    for (dn, L), (hn, Y), (sn, X) in itertools.product(
            (("near", 0.0), ("far", 3.0)), (("low", -0.8), ("mid", 0.0), ("high", 0.8)),
            (("left", -4.6), ("centre", 0.0), ("right", 4.6))):
        pts.append((f"{dn}/{hn}/{sn}", (X, Y, L)))
    lines, rows18 = table(pts, "18-point grid (box faces, ball centre)")
    out += lines + [""]
    # ---- entry shell (where an armed receive actually fires: inflated by the ball radius) ----
    sh_pts = []
    for (dn, L) in (("back", -2.0), ("near", 0.0), ("platform", 1.76), ("far", 3.0)):
        for (sn, X) in (("left", -4.6), ("left-in", -2.3), ("centre", 0.0), ("right-in", 2.3), ("right", 4.6)):
            sh_pts.append((f"top-entry {dn}/{sn}", (X, 0.8 + R_BALL, L)))
    for (hn, Y) in (("low", -0.8), ("mid", 0.0), ("high", 0.8)):
        for (sn, X) in (("left", -4.6), ("centre", 0.0), ("right", 4.6)):
            sh_pts.append((f"front-entry {hn}/{sn}", (X, Y, 3.0 + R_BALL)))
    for (sn, X) in (("left", -4.6 - R_BALL), ("right", 4.6 + R_BALL)):
        for (dn, L) in (("near", 0.0), ("far", 3.0)):
            sh_pts.append((f"side-entry {dn}/{sn}", (X, 0.0, L)))
    lines, rows_sh = table(sh_pts, "Entry shell (armed receive fires here: box + ball radius, client tolerance 0)")
    out += lines + [""]
    # ---- full dense grid summary ----
    dense = []
    for X in np.linspace(-4.6, 4.6, 9):
        for Y in np.linspace(-0.8, 0.8, 5):
            for L in np.linspace(-3, 3, 9):
                dense.append((X, Y, L))
    stats = {"n": 0, "arms": 0, "lean": 0, "s05": 0, "s10": 0, "gap_st0": [], "gap_rc": [], "inside_sphere": 0}
    for X, Y, L in dense:
        B = box_world(X, Y, L); r = evaluate(B)
        stats["n"] += 1
        stats["arms"] += r["ideal_arms"] <= 0.1
        stats["lean"] += r["ideal_lean"] <= 0.1
        stats["s05"] += r["ideal_shift05"] <= 0.1
        stats["s10"] += r["ideal_shift10"] <= 0.1
        stats["gap_st0"].append(r["st0_reach"]); stats["gap_rc"].append(r["rc_reach"])
        stats["inside_sphere"] += bool(r["in_sphere"])
    g = np.array(stats["gap_st0"]); gr = np.array(stats["gap_rc"])
    out.append("### Dense grid (9 x 5 x 9 = %d ball centres through the un-inflated box)" % stats["n"])
    out.append("")
    out.append(f"- platform reachable (IK miss <= 0.1 stud): arms only {stats['arms']}/{stats['n']} "
               f"({100*stats['arms']/stats['n']:.0f} %), + lean 10 deg {stats['lean']} ({100*stats['lean']/stats['n']:.0f} %), "
               f"+ root 0.5 {stats['s05']} ({100*stats['s05']/stats['n']:.0f} %), + root 1.0 {stats['s10']} ({100*stats['s10']/stats['n']:.0f} %)")
    out.append(f"- as built, contact frame (Stance c0 + ArmReach w 1): gap median {np.median(g):.2f}, p10 {np.percentile(g,10):.2f}, p90 {np.percentile(g,90):.2f}, "
               f"within +-0.25 stud {np.mean(np.abs(g)<=0.25)*100:.0f} %, > 1 stud {np.mean(g>1)*100:.0f} %")
    out.append(f"- as built, contact key 0.05 s later (ReceiveContact + ArmReach w .74, to the frozen point): median {np.median(gr):.2f}, p10 {np.percentile(gr,10):.2f}, p90 {np.percentile(gr,90):.2f}, within +-0.25 {np.mean(np.abs(gr)<=0.25)*100:.0f} %")
    out.append(f"- ball centre inside an arm reach sphere (r {SPHERE_R:.2f} round a shoulder, so pre-reach weight can be 1 at the touch): {stats['inside_sphere']}/{stats['n']}")
    out.append("")
    # ---- realistic incoming balls: straight-line entry into the inflated box ----
    out.append("### Realistic entries (straight-line approach from the front, ball centre path aimed at a box point)")
    out.append("")
    out.append("| descent | aim (X, L on mid-plane) | entry face | entry ball centre (x, y, fwd) | box (X,Y,L) | gap@contact Stance+Reach | gap no reach | arms-only short by |")
    out.append("|---|---|---|---|---|---|---|---|")
    half_inf = HALF + R_BALL
    for desc in (20, 40, 60):
        d = V(0, -math.sin(math.radians(desc)), math.cos(math.radians(desc)))  # toward +Z (the player), down
        for (ax, al) in ((0, 0.0), (0, 1.76), (2.3, 1.0), (4.0, 1.0), (0, -1.5)):
            A = box_world(ax, 0, al)
            o = A - d * 20
            lo, hi = -1e9, 1e9
            ob = np.array(to_box(o)); db = np.array([d @ BOX_RIGHT, d @ BOX_UP, d @ BOX_LOOK])
            face = None
            for i, nm in enumerate(("side", "top/bottom", "front/back")):
                if abs(db[i]) < 1e-12: continue
                s1, s2 = (-half_inf[i] - ob[i]) / db[i], (half_inf[i] - ob[i]) / db[i]
                if s1 > s2: s1, s2 = s2, s1
                if s1 > lo: lo, face = s1, nm
                hi = min(hi, s2)
            E = o + d * lo
            r = evaluate(E)
            X, Y, L = to_box(E)
            out.append(f"| {desc} deg | ({ax:+.1f}, {al:+.2f}) | {face} | ({E[0]:+.2f}, {E[1]:.2f}, {-E[2]:+.2f}) | ({X:+.2f},{Y:+.2f},{L:+.2f}) | {r['st0_reach']:.2f} | {r['st0_raw']:.2f} | {r['ideal_arms']:.2f} |")
    out.append("")
    # ---- PERFECT zone (TouchMath.timingGrade, server inflate r + 1.0) ----
    inf = R_BALL + 1.0
    pz = 0.35 * (HALF + inf)
    out.append(f"PERFECT zone half-extents (0.35 x (half + r + HitTolerance 1.0)): X {pz[0]:.2f}, Y {pz[1]:.2f}, L {pz[2]:.2f}")
    for X, Y, L in ((0, 0, 0), (0, pz[1], pz[2]), (0, 0, pz[2]), (0, pz[1], 1.76)):
        B = box_world(X, Y, L); r = evaluate(B)
        out.append(f"  perfect sample box ({X:+.2f},{Y:+.2f},{L:+.2f}) world ({B[0]:+.2f},{B[1]:.2f},fwd {-B[2]:+.2f}): gap Stance+Reach {r['st0_reach']:.2f}, Stance raw {r['st0_raw']:.2f}, arms-only short {r['ideal_arms']:.2f}")
    # grade of an armed fire at each face: centre distance on the server's inflate
    for nm, ax, val in (("top", 1, 0.8 + R_BALL), ("front", 2, 3 + R_BALL), ("side", 0, 4.6 + R_BALL)):
        out.append(f"  armed entry on the {nm} face: centreDistance = {val/(HALF[ax]+inf):.2f} (perfect <= 0.35, good <= 0.75)")
    out.append("")
    # ---- reach numbers ----
    st = stance(0); t = torso_frame(ROOT_CF, st)
    pl = platform(ROOT_CF, st)
    s = pl["Right"]["shoulder"]
    out.append(f"Arm geometry: straight arm shoulder->hand centre {arm_length('Right', {'pitch': -20}):.3f}; shoulder->wrist "
               f"{np.linalg.norm(pt(np.eye(4), V(0.5,-0.3943-0.3342-0.2586-0.5009,0))) :.3f}; shoulder->platform zone "
               f"{math.hypot(0.5, 0.3943+0.3342+0.2586+0.5009-0.45):.3f}..{math.hypot(0.5, 0.3943+0.3342+0.2586+0.5009-0.15):.3f}; reach sphere {SPHERE_R:.2f}")
    out.append(f"Post weight at the contact key: {POST_W_AT_KEY:.3f}")
    print("\n".join(out))
    json.dump({"rows18": [(n, B.tolist(), {k: (v if not isinstance(v, (np.ndarray, tuple)) else [float(x) for x in v]) for k, v in r.items()}) for n, B, r in rows18]},
              open(__file__.rsplit("/", 1)[0] + "/rows18.json", "w"), default=float, indent=1)
