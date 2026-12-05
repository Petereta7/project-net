#!/usr/bin/env python3
"""Frame-by-frame what is on screen around a local receive (60 fps), and the platform coordinates of the ball.

Model (from the code): ball drawn at RenderStep (BallRenderer, priority Camera+1); ActionController's buffers (Camera+2)
fire the armed receive at the interpolated box entry, predict the new path (drawn at once via RedrawNow) and fire
PoseEvent -> startOneShot("Receive") with start = now. BodyAnimator steps at PreSimulation (after this frame's render),
so the body drawn at render k is the pose computed at step k-1 from the ball drawn at render k-1.
Receive shot: keys 0 @from -> 0.05 ReceiveContact (Linear; shoulders/elbows/wrists delay 0.01, end 0.05) -> 0.10 hold.
ArmReach: pre weight 1 while the ball is inside a reach sphere and approaching (target = drawn ball); post: target
frozen at the ball drawn at the first step after the shot start, weight 1 - smoothstep(since / 0.15); Lean 10 x w.
"""
import sys, math
import numpy as np
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from measure import *

def smooth(x):
    x = clamp(x, 0, 1); return x * x * (3 - 2 * x)

def lerp_pose(a, b, ua, uarm):
    out = {}
    for k in set(a) | set(b):
        ja, jb = a.get(k, {}), b.get(k, {})
        u = uarm if ("Shoulder" in k or "Elbow" in k or "Wrist" in k) else ua
        j = {}
        for ax in ("pitch", "roll", "yaw"):
            j[ax] = ja.get(ax, 0) + (jb.get(ax, 0) - ja.get(ax, 0)) * u
        oa, ob = ja.get("offset", V(0, 0, 0)), jb.get("offset", V(0, 0, 0))
        j["offset"] = oa + (ob - oa) * u
        out[k] = j
    return out

def run(incoming_speed=60.0, descent=40.0, aim=(0.0, 1.76), out_speed=(23.9, 36.0), phase=0.5, recoil_w=None, fps=60):
    dt = 1 / fps
    d = V(0, -math.sin(math.radians(descent)), math.cos(math.radians(descent)))
    A = box_world(aim[0], 0, aim[1])
    half_inf = HALF + R_BALL
    o = A - d * 20
    ob = np.array(to_box(o)); db = np.array([d @ BOX_RIGHT, d @ BOX_UP, d @ BOX_LOOK])
    lo = -1e9
    for i in range(3):
        if abs(db[i]) < 1e-12: continue
        s1, s2 = (-half_inf[i] - ob[i]) / db[i], (half_inf[i] - ob[i]) / db[i]
        lo = max(lo, min(s1, s2))
    C = o + d * lo  # contact = entry into the inflated box
    vin = d * incoming_speed
    vout = V(0, out_speed[1], -out_speed[0])  # up and forward (facing -Z)
    g = 80 * 0.85 ** 2
    def ball_at(t):  # t relative to contact
        if t < 0:
            return C + vin * t  # straight-line approach (short span)
        return C + vout * t - V(0, 0.5 * g * t * t, 0)
    tN = phase * dt  # first render after the contact
    renders = {k: tN + (k * dt) for k in range(-3, 9)}  # k = 0 is render N
    if recoil_w is None:
        recoil_w = smooth((incoming_speed - 50) / 40)
    rows = []
    prev_out = None
    frozen = None
    for k in range(-2, 9):
        step = k - 1  # the body shown at render k was computed at step k-1
        tb = renders[step]
        ballprev = ball_at(tb)  # the ball BodyAnimator read at that step (drawn at render k-1)
        if step < 0:
            pose = arm_reach(ROOT_CF, stance(0), ballprev, 1.0, 10.0)
            label = "Stance + pre-reach (w 1)"
            st_out = pose
        else:
            ts = renders[step] - renders[0]  # shot clock
            if frozen is None:
                frozen = ball_at(renders[0])
                from_pose = arm_reach(ROOT_CF, stance(0), ball_at(renders[-1]), 1.0, 10.0)  # st.output of step N-1
            u_root = clamp(ts / 0.05, 0, 1)
            u_arm = clamp((ts - 0.01) / 0.04, 0, 1)
            if ts <= 0.05:
                base = lerp_pose(from_pose, receive_contact(), u_root, u_arm)
            elif ts <= 0.10:
                base = receive_contact()
            else:
                u = (ts - 0.10) / 0.18; uq = 1 - (1 - u) ** 2
                base = lerp_pose(receive_contact(), receive_end(), uq, uq)
            # recoil (0 at the contact key 0.05, full at +0.07, gone at +0.23)
            s = ts - 0.05
            env = 0 if s <= 0 else (smooth(s / 0.07) if s < 0.07 else (1 - smooth((s - 0.07) / 0.16) if s < 0.23 else 0))
            if recoil_w * env > 0:
                base = add_recoil(base, recoil_w * env)
            w = 1 - smooth(ts / 0.15)
            pose = arm_reach(ROOT_CF, base, frozen, w, 10.0) if w > 1e-3 else base
            label = f"shot t={ts*1000:.0f} ms, reach w {w:.2f}, recoil {recoil_w*env:.2f}"
        pl = platform(ROOT_CF, pose)
        ball = ball_at(renders[k])
        gp, gax, q = gap(ball, pl)
        nrm, along, lat = platform_coords(ball, pl)
        rows.append((k, renders[k] * 1000, ball, gp, nrm, along, lat, label))
    return C, rows

if __name__ == "__main__":
    for spd, desc, aim, tag in ((60, 40, (0, 1.76), "60 studs/s serve, 40 deg, aimed at the platform line"),
                                (100, 25, (0, 1.76), "100 studs/s spike, 25 deg, aimed at the platform line"),
                                (60, 40, (2.3, 1.0), "60 studs/s, 40 deg, 2.3 studs to the right")):
        C, rows = run(spd, desc, aim)
        print(f"#### {tag}: contact (entry) at x {C[0]:+.2f}, y {C[1]:.2f}, fwd {-C[2]:+.2f}")
        print()
        print("| render | t from contact (ms) | ball drawn (x, y, fwd) | gap ball surface to platform surface | ball centre above platform plane / along (+ toward elbow) / lateral | body shown |")
        print("|---|---|---|---|---|---|")
        for k, tms, b, gp, nrm, along, lat, label in rows:
            print(f"| N{k:+d} | {tms:+.0f} | ({b[0]:+.2f}, {b[1]:.2f}, {-b[2]:+.2f}) | {gp:+.2f} | {nrm:+.2f} / {along:+.2f} / {lat:+.2f} | {label} |")
        print()
    print("ideal resting ball: centre +1.44 above the platform plane (r 0.94 + forearm half-thickness 0.5), along -0.15..+0.15, lateral 0")
