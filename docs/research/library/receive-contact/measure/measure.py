#!/usr/bin/env python3
"""Offline port (python3/numpy) of the Project NET receive geometry.

Ported from (values copied, not imported):
  tests/RigFK.luau T062_JOINTS          rig attachments
  src/shared/PoseMath.luau              toCFrame (Rx(p) Rz(roll*rs) Ry(yaw*ys)), sideSigns, §8 limits
  src/shared/ArmReach.luau              torsoFrame / handOf / solve (LM, active set) / targets / lean
  src/shared/TouchMath.luau             receiveBox (root-centred slab, tilt -30), inflate = ball radius
  src/shared/Config.luau                Ball.Diameter, Receive.BoxSize, Anim.Poses Stance / StanceCharge /
                                        ReceiveContact, Anim.Reach.*, ReceiveRecoil, FootPin note (-0.18 Root drop)
"""
import math, itertools, json, sys
import numpy as np

# ---------------- CFrame helpers (4x4) ----------------
def T(v):
    m = np.eye(4); m[:3, 3] = v; return m

def rot_x(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])

def rot_y(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])

def rot_z(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])

def side_signs(name):
    if name.startswith("Left"): return -1, 1
    if name.startswith("Right"): return 1, -1
    return 1, 1

def joint_cf(name, jp):
    rs, ys = side_signs(name)
    p = math.radians(jp.get("pitch", 0)); r = math.radians(jp.get("roll", 0) * rs); y = math.radians(jp.get("yaw", 0) * ys)
    m = np.eye(4); m[:3, :3] = rot_x(p) @ rot_z(r) @ rot_y(y)
    off = jp.get("offset")
    if off is not None: m[:3, 3] = off
    return m

def pt(cf, v):
    return (cf @ np.array([v[0], v[1], v[2], 1.0]))[:3]

# ---------------- rig (tests/RigFK T062) ----------------
V = lambda x, y, z: np.array([x, y, z], float)
RIG = {
    "root": (V(0, -1, 0), V(0, -0.2, 0)),
    "waist": (V(0, 0.2, 0), V(0, -0.8, 0)),
    "shoulder": {"Right": (V(1, 0.563, 0), V(-0.5, 0.3943, 0)), "Left": (V(-1, 0.563, 0), V(0.5, 0.3943, 0))},
    "elbow": {"Right": (V(0, -0.3342, 0), V(0, 0.2586, 0)), "Left": (V(0, -0.3341, 0), V(0, 0.2587, 0))},
    "wrist": {"Right": (V(0, -0.5009, 0), V(0, 0.125, 0)), "Left": (V(0, -0.5009, 0), V(0, 0.125, 0))},
}
ROOT_CF = T(V(0, 3, 0))  # RigFK.rootCFrame: hipHeight 2 + rootHalf 1, facing -Z
LIM = {
    "Shoulder": {"pitch": (-70, 180), "roll": (-40, 180), "yaw": (-80, 100)},
    "Elbow": {"pitch": (0, 150)},
    "Waist": {"pitch": (-100, 40), "roll": (-40, 40), "yaw": (-40, 40)},
}

def torso_frame(root_cf, pose):
    a0, a1 = RIG["root"]
    lower = root_cf @ T(a0) @ joint_cf("Root", pose.get("Root", {})) @ T(-a1)
    w0, w1 = RIG["waist"]
    return lower @ T(w0) @ joint_cf("Waist", pose.get("Waist", {})) @ T(-w1)

def arm_frames(side, torso, sh, el, wr):
    s0, s1 = RIG["shoulder"][side]; e0, e1 = RIG["elbow"][side]; w0, w1 = RIG["wrist"][side]
    upper = torso @ T(s0) @ joint_cf(side + "Shoulder", sh) @ T(-s1)
    lower = upper @ T(e0) @ joint_cf(side + "Elbow", el) @ T(-e1)
    hand = lower @ T(w0) @ joint_cf(side + "Wrist", wr) @ T(-w1)
    return upper, lower, hand

def arm_points(side, torso, pose, sh=None, el=None):
    sh = sh if sh is not None else pose.get(side + "Shoulder", {})
    el = el if el is not None else pose.get(side + "Elbow", {})
    wr = pose.get(side + "Wrist", {})
    upper, lower, hand = arm_frames(side, torso, sh, el, wr)
    s0 = RIG["shoulder"][side][0]; e0 = RIG["elbow"][side][0]; w0 = RIG["wrist"][side][0]
    return {
        "shoulder": pt(torso, s0), "elbow": pt(upper, e0), "wrist": pt(lower, w0), "hand": hand[:3, 3],
        "lower": lower,
    }

def platform_pt(lower, side, u):
    """point on the forearm axis u studs above (toward the elbow from) the wrist joint"""
    w0 = RIG["wrist"][side][0]
    return pt(lower, w0 + V(0, u, 0))

def arm_length(side, wrist):
    s0 = RIG["shoulder"][side][0]
    _, _, hand = arm_frames(side, np.eye(4), {}, {}, wrist)
    return np.linalg.norm(hand[:3, 3] - s0)

# ---------------- poses (Config.Anim.Poses, expanded) ----------------
def expand(d):
    out = {}
    pairs = {"Shoulders": ["LeftShoulder", "RightShoulder"], "Elbows": ["LeftElbow", "RightElbow"],
             "Wrists": ["LeftWrist", "RightWrist"]}
    for k, v in d.items():
        if k in pairs:
            for s in pairs[k]:
                if s not in d: out[s] = dict(v)
        else:
            out[k] = dict(v)
    return out

def stance(charge=0.0):
    return expand({
        "Root": {"pitch": -14, "offset": V(0, -0.4, 0)},
        "Waist": {"pitch": -18},
        "Shoulders": {"pitch": 53 - 15 * charge, "roll": -30, "yaw": -20},
        "Elbows": {"pitch": 12 - 10 * charge},
        "Wrists": {"pitch": -20},
    })

def receive_contact(pin_drop=0.18):
    return expand({
        "Root": {"pitch": -10, "offset": V(0, -0.13 - pin_drop, -0.2)},
        "Waist": {"pitch": -12},
        "Shoulders": {"pitch": 66, "roll": -30, "yaw": -20},
        "Elbows": {"pitch": 0},
        "Wrists": {"pitch": -20},
    })

def receive_end():
    return expand({
        "Root": {"pitch": -8, "offset": V(0, -0.08 - 0.18, -0.15)},
        "Waist": {"pitch": -12},
        "Shoulders": {"pitch": 100, "roll": -20, "yaw": -10},
        "Elbows": {"pitch": 5},
        "Wrists": {"pitch": -15},
    })

def add_recoil(pose, k):
    """ReceiveRecoil.delta at amount k (no foot-pin re-solve; Root back/down applied directly)"""
    p = {kk: dict(v) for kk, v in pose.items()}
    off = p["Root"].get("offset", V(0, 0, 0))
    p["Root"]["offset"] = off + V(0, -0.1 * k, 0.2 * k)
    p["Waist"]["pitch"] = p["Waist"].get("pitch", 0) + 10 * k
    for s in ("Left", "Right"):
        p[s + "Shoulder"]["pitch"] -= 30 * k
        p[s + "Elbow"]["pitch"] += 15 * k
    return p

# ---------------- ArmReach.solve port ----------------
def clamp(x, a, b): return max(a, min(b, x))

def solve(side, torso, pose, target, soft=0.995, point="hand", u=0.3):
    sh0 = pose.get(side + "Shoulder", {}); el0 = pose.get(side + "Elbow", {}); wr = pose.get(side + "Wrist", {})
    origin = pt(torso, RIG["shoulder"][side][0])

    def endpoint(x):
        upper, lower, hand = arm_frames(side, torso, {"pitch": x[0], "roll": x[1], "yaw": x[2]}, {"pitch": x[3]}, wr)
        if point == "hand":
            return hand[:3, 3]
        return platform_pt(lower, side, u)

    if point == "hand":
        sheet = np.linalg.norm(arm_frames(side, torso, sh0, el0, wr)[2][:3, 3] - origin)
        maxr = max(arm_length(side, wr) * soft, sheet)
        tt = target - origin
        if np.linalg.norm(tt) > maxr:
            target = origin + tt / np.linalg.norm(tt) * maxr
    yaw_now = sh0.get("yaw", 0)
    lo = [-70, -40, min(-80, yaw_now), 0]; hi = [180, 180, max(100, yaw_now), 150]
    x = [sh0.get("pitch", 0), sh0.get("roll", 0), yaw_now, max(el0.get("pitch", 0), 10)]
    x = [clamp(x[i], lo[i], hi[i]) for i in range(4)]
    h = 0.25; lam = 1e-6
    p = endpoint(x); err = np.linalg.norm(target - p)
    for _ in range(40):
        if err < 1e-3: break
        r = target - p
        J = []
        for i in range(4):
            v = list(x); w = list(x); v[i] += h; w[i] -= h
            J.append((endpoint(v) - endpoint(w)) / (2 * h))
        JJ = np.array([[J[i] @ J[k] for k in range(4)] for i in range(4)])
        b = np.array([J[i] @ r for i in range(4)])
        improved = False
        for _ in range(8):
            A = JJ + lam * np.eye(4)
            free = [True] * 4; dx = None
            for _ in range(4):
                idx = [i for i in range(4) if free[i]]
                try:
                    sol = np.linalg.solve(A[np.ix_(idx, idx)], b[idx])
                except np.linalg.LinAlgError:
                    dx = None; break
                dx = np.zeros(4); dx[idx] = sol
                changed = False
                for i in range(4):
                    if free[i] and ((x[i] <= lo[i] and dx[i] < 0) or (x[i] >= hi[i] and dx[i] > 0)):
                        free[i] = False; changed = True
                if not changed: break
            if dx is not None:
                xn = [clamp(x[i] + clamp(dx[i], -30, 30), lo[i], hi[i]) for i in range(4)]
                pn = endpoint(xn); en = np.linalg.norm(target - pn)
                if en < err:
                    improved = err - en > 1e-5
                    x, p, err = xn, pn, en
                    lam = max(lam / 3, 1e-9)
                    break
            lam *= 4
        if not improved: break
    return x, target, err

def apply(pose, side, x, w=1.0):
    p = {k: dict(v) for k, v in pose.items()}
    s = pose.get(side + "Shoulder", {}); e = pose.get(side + "Elbow", {})
    p[side + "Shoulder"] = {"pitch": s.get("pitch", 0) + (x[0] - s.get("pitch", 0)) * w,
                            "roll": s.get("roll", 0) + (x[1] - s.get("roll", 0)) * w,
                            "yaw": s.get("yaw", 0) + (x[2] - s.get("yaw", 0)) * w}
    p[side + "Elbow"] = {"pitch": e.get("pitch", 0) + (x[3] - e.get("pitch", 0)) * w}
    return p

def lean(root_cf, pose, ball, degrees=10.0, w=1.0):
    amount = degrees * w
    if amount <= 1e-3: return pose
    wa = pose.get("Waist", {}); p0, r0 = wa.get("pitch", 0), wa.get("roll", 0)
    def dist(pitch, roll):
        test = dict(pose); test["Waist"] = {"pitch": pitch, "roll": roll}
        t = torso_frame(root_cf, test)
        c = (pt(t, RIG["shoulder"]["Left"][0]) + pt(t, RIG["shoulder"]["Right"][0])) / 2
        return np.linalg.norm(ball - c)
    hh = 0.5
    gp = (dist(p0 + hh, r0) - dist(p0 - hh, r0)) / (2 * hh)
    gr = (dist(p0, r0 + hh) - dist(p0, r0 - hh)) / (2 * hh)
    g = math.hypot(gp, gr)
    if g < 1e-6: return pose
    d0 = dist(p0, r0)
    for _ in range(6):
        pitch = clamp(p0 - gp / g * amount, min(-100, p0), max(40, p0))
        roll = clamp(r0 - gr / g * amount, min(-40, r0), max(40, r0))
        if dist(pitch, roll) < d0:
            out = dict(pose); out["Waist"] = {"pitch": pitch, "roll": roll}; return out
        amount /= 2
    return pose

OFF_RECEIVE = {"Side": 0.9, "Down": 1.0, "Back": 0.0}

def arm_reach(root_cf, pose, ball, w=1.0, lean_deg=10.0):
    pose = lean(root_cf, pose, ball, lean_deg, w)
    t = torso_frame(root_cf, pose)
    right = t[:3, 0]; back = t[:3, 2]  # RightVector, -LookVector (= +Z column)
    base = ball + back * OFF_RECEIVE["Back"] - V(0, 1, 0) * OFF_RECEIVE["Down"]
    for side in ("Left", "Right"):
        sign = 1 if side == "Right" else -1
        x, tgt, err = solve(side, t, pose, base + right * OFF_RECEIVE["Side"] * sign)
        pose = apply(pose, side, x, w)
    return pose

# ---------------- platform measurement ----------------
R_BALL = 1.875 / 2
ARM_HALF = 0.5  # forearm part is 1 x 1.05 x 1 (tests/RigFK T062_SIZES)
U_LO, U_HI = 0.15, 0.45  # platform zone above the wrist joint (2-6 in at ~0.072 stud/in on this rig)

def seg_closest(p, a, b):
    ab = b - a; t = clamp(((p - a) @ ab) / (ab @ ab), 0, 1); return a + ab * t

def tri_closest(p, a, b, c):
    # closest point on triangle abc (Ericson)
    ab, ac, ap = b - a, c - a, p - a
    d1, d2 = ab @ ap, ac @ ap
    if d1 <= 0 and d2 <= 0: return a
    bp = p - b; d3, d4 = ab @ bp, ac @ bp
    if d3 >= 0 and d4 <= d3: return b
    vc = d1 * d4 - d3 * d2
    if vc <= 0 and d1 >= 0 and d3 <= 0: return a + ab * (d1 / (d1 - d3))
    cp = p - c; d5, d6 = ab @ cp, ac @ cp
    if d6 >= 0 and d5 <= d6: return c
    vb = d5 * d2 - d1 * d6
    if vb <= 0 and d2 >= 0 and d6 <= 0: return a + ac * (d2 / (d2 - d6))
    va = d3 * d6 - d5 * d4
    if va <= 0 and (d4 - d3) >= 0 and (d5 - d6) >= 0:
        return b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6)))
    denom = 1 / (va + vb + vc); v = vb * denom; w = vc * denom
    return a + ab * v + ac * w

def platform(root_cf, pose):
    t = torso_frame(root_cf, pose)
    out = {}
    for side in ("Left", "Right"):
        ap = arm_points(side, t, pose)
        out[side] = ap
        out[side]["plo"] = platform_pt(ap["lower"], side, U_LO)
        out[side]["phi"] = platform_pt(ap["lower"], side, U_HI)
        out[side]["pmid"] = platform_pt(ap["lower"], side, 0.3)
    L, R = out["Left"], out["Right"]
    centre = (L["pmid"] + R["pmid"]) / 2
    along = ((L["phi"] - L["plo"]) + (R["phi"] - R["plo"])); along /= np.linalg.norm(along)  # wrist -> elbow
    across = R["pmid"] - L["pmid"]; across_u = across / np.linalg.norm(across)
    n = np.cross(across_u, along); n /= np.linalg.norm(n)
    if n[1] < 0: n = -n  # the platform's top side
    out["centre"] = centre; out["along"] = along; out["across"] = across; out["normal"] = n
    out["quad"] = (L["plo"], L["phi"], R["phi"], R["plo"])
    return out

def gap(ball, pl):
    a, b, c, d = pl["quad"]
    q1 = tri_closest(ball, a, b, c); q2 = tri_closest(ball, a, c, d)
    q = q1 if np.linalg.norm(ball - q1) < np.linalg.norm(ball - q2) else q2
    dist = np.linalg.norm(ball - q)
    return dist - R_BALL - ARM_HALF, dist - R_BALL, q

def platform_coords(ball, pl):
    rel = ball - pl["centre"]
    return rel @ pl["normal"], rel @ pl["along"], rel @ (pl["across"] / np.linalg.norm(pl["across"]))

# ---------------- receive box (TouchMath.receiveBox at Config defaults) ----------------
TILT = math.radians(-30)
FWD = V(0, 0, -1)
BOX_UP = rot_x(TILT) @ V(0, 1, 0)      # (0, .866, -.5): up and forward
BOX_LOOK = rot_x(TILT) @ V(0, 0, -1)   # (0, -.5, -.866): forward and down
BOX_RIGHT = V(1, 0, 0)
HALF = V(4.6, 0.8, 3.0)

def box_world(X, Y, L, root=V(0, 3, 0)):
    return root + BOX_RIGHT * X + BOX_UP * Y + BOX_LOOK * L

def to_box(p, root=V(0, 3, 0)):
    d = p - root; return d @ BOX_RIGHT, d @ BOX_UP, d @ BOX_LOOK

def shoulders(root_cf, pose):
    t = torso_frame(root_cf, pose)
    return pt(t, RIG["shoulder"]["Left"][0]), pt(t, RIG["shoulder"]["Right"][0])

# ---------------- ideal platform IK (arms only / + lean / + root shift) ----------------
def ideal_platform(root_cf, pose, ball, lean_deg=0.0):
    """aim each forearm's platform midpoint (wrist + 0.3) under the ball, the two forearms side by side"""
    if lean_deg > 0:
        pose = lean(root_cf, pose, ball, lean_deg, 1.0)
    t = torso_frame(root_cf, pose)
    right = t[:3, 0]
    base = ball - V(0, 1, 0) * (R_BALL + ARM_HALF)
    errs = []; vecs = []
    for side in ("Left", "Right"):
        sign = 1 if side == "Right" else -1
        tgt = base + right * ARM_HALF * sign
        x, _, err = solve(side, t, pose, tgt, point="platform", u=0.3)
        pose = apply(pose, side, x, 1.0)
        errs.append(err)
    pl = platform(root_cf, pose)
    g, _, _ = gap(ball, pl)
    for side in ("Left", "Right"):
        sign = 1 if side == "Right" else -1
        vecs.append((base + right * ARM_HALF * sign) - pl[side]["pmid"])
    return pose, pl, g, max(errs), (vecs[0] + vecs[1]) / 2

def with_root_shift(pose, ball, shift):
    """move the drawn root up to `shift` studs along the arms-only residual (cosmetic body shift, box fixed)"""
    _, _, g0, e0, resid = ideal_platform(ROOT_CF, pose, ball)
    m = np.linalg.norm(resid)
    if m < 1e-6: return g0, e0
    cf = T(V(0, 3, 0) + resid / m * min(m, shift))
    _, _, g, e, _ = ideal_platform(cf, pose, ball)
    return g, e

if __name__ == "__main__":
    np.set_printoptions(precision=3, suppress=True)
    res = {}
    # --- validation vs Config comments ---
    for name, pose in (("Stance c0", stance(0)), ("Stance c1", stance(1)), ("ReceiveContact", receive_contact(0)),
                       ("ReceiveContact+pin", receive_contact()), ("ReceiveEnd", receive_end())):
        pl = platform(ROOT_CF, pose)
        L, R = pl["Left"], pl["Right"]
        ang = math.degrees(math.asin(-pl["along"][1]))  # wrist->elbow rising = platform tilts down toward hands
        res[name] = dict(
            hands_apart=float(np.linalg.norm(L["hand"] - R["hand"])),
            hand_R=R["hand"].tolist(), wrist_R=R["wrist"].tolist(), elbow_R=R["elbow"].tolist(),
            shoulder_R=R["shoulder"].tolist(), pmid=pl["centre"].tolist(), along=pl["along"].tolist(),
            normal=pl["normal"].tolist(), platform_deg_below_horizontal=-ang if pl["along"][1] < 0 else ang,
            pmid_box=[float(v) for v in to_box(pl["centre"])],
        )
    print(json.dumps(res, indent=1, default=float))
    print("armLength", arm_length("Right", {"pitch": -20}), arm_length("Right", {}))
