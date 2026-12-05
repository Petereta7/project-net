#!/usr/bin/env python3
"""3D verification preview for the Project NET spike and Stillpoint VFX (layers from recipe.json).

Composites the layered effect the way Roblox draws particles, in a small ray-cast scene (sky, court floor + lines, net,
a blocky hitter, the 1.875-stud ball):

  * FacingCamera quads face the camera; VelocityPerpendicular quads are world-oriented with normal = velocity (the
    spike ring lies across v_out; the floor ring has normal +Y); VelocityParallel quads are axial billboards whose
    texture-up follows the velocity.
  * Blend: dst = src*a + dst*(1 - a*(1 - LightEmission)) (normal at 0, additive at 1, linear between).
  * Depth: quads are depth-tested against opaque geometry (ball, hitter, net band, floor) at view depth - ZOffset;
    transparent quads are sorted back to front by that depth. Mip level chosen per quad from its screen size.
  * Stillpoint: the freeze ColorCorrection is a post effect over the whole frame, effects included (hitter: saturation
    -0.7; everyone else: -1 and brightness -0.08, FreezeController).

Prints per view / time: screen coverage of the effect (alpha > 0.05), ball occlusion (effect alpha drawn in front of
the ball over its screen disc), peak additive brightness, flash area (pixels whose luminance rose >= 0.1), and the
edge-on check. Writes spike_views.png, stillpoint_views.png, hero frames and metrics.json.

  python3 preview3d.py [--only spike|stillpoint] [--quick]
"""
from __future__ import annotations

import argparse
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
SHEETS = os.path.join(HERE, "sheets")
OUT = os.path.join(HERE, "preview")
W, H, FOV = 1920, 1080, 70.0
FPX = (H / 2) / math.tan(math.radians(FOV / 2))  # 771.4 px: matches MOTION_STAGING_CAMERA f = 771
TIMES = [-0.25, 0.0, 0.05, 0.12, 0.22, 0.35]
CC_TWEEN = 0.15  # s: the freeze saturation tweens 0 -> target over this (round-2 spec)
BALL_D = 1.875
BALL_R = BALL_D / 2
BALL_SPEED = 60.0
V_OUT = np.array([math.cos(math.radians(30)), -math.sin(math.radians(30)), 0.0])

# Scene: net plane x = 0 (Court.NetHeight 10.4, NetDepth 5.1), court 122 x 61, the hitter on side A (x < 0) facing +X.
ROOT = np.array([-3.0, 11.5, 0.0])  # airborne root near the jump apex
CONTACT = ROOT + np.array([1.0, 3.0, 0.0])  # Spike.HandForward 1, HandUp 3
TORSO = ROOT + np.array([0.0, 0.6, 0.0])
COURT_HL, COURT_HW = 61.0, 30.5

BG = {"sky_top": "#3292E9", "sky_mid": "#6BBEEA", "horizon": "#C8DEE6", "wood_near": "#B7966F",
      "wood_far": "#D7CAAE", "line": "#F9FCF8", "out_floor": "#78787D"}


def hexc(h: str) -> np.ndarray:
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], np.float32) / 255


def lum(c: np.ndarray) -> np.ndarray:
    c = np.clip(c, 0, 1)
    lin = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    return 0.2126 * lin[..., 0] + 0.7152 * lin[..., 1] + 0.0722 * lin[..., 2]


def norm(v):
    return v / np.linalg.norm(v)


def interp(kps, f):
    f = min(max(f, 0.0), 1.0)
    for (t0, v0), (t1, v1) in zip(kps[:-1], kps[1:]):
        if f <= t1:
            w = 0 if t1 == t0 else (f - t0) / (t1 - t0)
            if isinstance(v0, str):
                return hexc(v0) * (1 - w) + hexc(v1) * w
            return v0 + (v1 - v0) * w
    v = kps[-1][1]
    return hexc(v) if isinstance(v, str) else v


# ------------------------------------------------------------------ textures

class Tex:
    """RGBA of every cell with a box-filtered straight-alpha mip chain per cell (RGB and alpha averaged separately,
    as Roblox appears to do, so white hidden RGB lightens dark rims slightly at distance)."""

    def __init__(self, path: str, grid: int):
        al = np.asarray(Image.open(path).convert("RGBA"), np.float32) / 255
        c = al.shape[0] // grid
        self.cells = []
        for k in range(grid * grid):
            r, q = divmod(k, grid)
            cell = al[r * c:(r + 1) * c, q * c:(q + 1) * c]
            mips = [cell]
            while mips[-1].shape[0] > 4:
                m = mips[-1]
                mips.append(m.reshape(m.shape[0] // 2, 2, m.shape[1] // 2, 2, 4).mean(axis=(1, 3)))
            self.cells.append(mips)
        self.n = grid * grid
        self.size = c

    def sample(self, cell: int, level: int, u: np.ndarray, v: np.ndarray) -> np.ndarray:
        m = self.cells[cell][min(level, len(self.cells[cell]) - 1)]
        n = m.shape[0]
        x = np.clip(u * n - 0.5, 0, n - 1.001)
        y = np.clip(v * n - 0.5, 0, n - 1.001)
        x0, y0 = x.astype(np.int32), y.astype(np.int32)
        fx, fy = x - x0, y - y0
        fx, fy = fx[..., None], fy[..., None]
        a = m[y0, x0] * (1 - fx) + m[y0, x0 + 1] * fx
        b = m[y0 + 1, x0] * (1 - fx) + m[y0 + 1, x0 + 1] * fx
        return a * (1 - fy) + b * fy  # (..., 4) rgb + alpha


TEX: dict[str, Tex] = {}


def tex(name: str) -> Tex:
    if name not in TEX:
        TEX[name] = Tex(os.path.join(SHEETS, name), 4 if "4x4" in name else 1)
    return TEX[name]


# ------------------------------------------------------------------ camera and scene

class Cam:
    def __init__(self, pos, look, up=(0, 1, 0), label=""):
        self.pos = np.asarray(pos, np.float64)
        self.f = norm(np.asarray(look, np.float64))
        self.r = norm(np.cross(self.f, np.asarray(up, np.float64)))
        self.u = np.cross(self.r, self.f)
        self.label = label
        xs = (np.arange(W) - W / 2 + 0.5)[None, :, None]
        ys = (np.arange(H) - H / 2 + 0.5)[:, None, None]
        d = self.f * FPX + self.r * xs - self.u * ys
        self.D = (d / np.linalg.norm(d, axis=-1, keepdims=True)).astype(np.float32)
        self.Dz = (self.D @ self.f.astype(np.float32))  # view-z per unit ray length

    def project(self, p):
        v = np.asarray(p) - self.pos
        z = v @ self.f
        return W / 2 + FPX * (v @ self.r) / z, H / 2 - FPX * (v @ self.u) / z, z


def look_from(target, direction, dist, up=(0, 1, 0), label=""):
    d = norm(np.asarray(direction, np.float64))
    return Cam(target + d * dist, -d, up, label)


def gameplay_cam(dist=12.0, pitch_deg=-12.0):
    """Camera.Distance 12 behind the focus (root + 2 up), ShoulderRight 1.5, FOV 70, aim yaw +X, a mild aim-down."""
    p = math.radians(pitch_deg)
    look = np.array([math.cos(p), math.sin(p), 0.0])
    right = norm(np.cross(look, [0, 1, 0]))
    focus = ROOT + np.array([0, 2.0, 0])
    return Cam(focus - look * dist + right * 1.5, look, label=f"gameplay {dist:g}")


def background(cam: Cam):
    """Sky gradient by elevation, court floor (wood + lines, grey out-floor), net (mesh + white band). Returns rgb and
    the opaque view depth."""
    D = cam.D
    rgb = np.zeros((H, W, 3), np.float32)
    depth = np.full((H, W), np.inf, np.float32)
    el = np.degrees(np.arcsin(np.clip(D[..., 1], -1, 1)))
    top, mid, hor = hexc(BG["sky_top"]), hexc(BG["sky_mid"]), hexc(BG["horizon"])
    t1 = np.clip(el / 20, 0, 1)[..., None]
    t2 = np.clip((el - 20) / 40, 0, 1)[..., None]
    sky = hor * (1 - t1) + mid * t1
    sky = sky * (1 - t2) + top * t2
    rgb[:] = sky
    down = D[..., 1] < -1e-4
    t = np.where(down, -cam.pos[1] / np.where(down, D[..., 1], -1), np.inf)
    tf = np.where(down, t, 0)
    hx = np.where(down, cam.pos[0] + tf * D[..., 0], 1e6)
    hz = np.where(down, cam.pos[2] + tf * D[..., 2], 1e6)
    dist = np.hypot(hx - cam.pos[0], hz - cam.pos[2])
    inside = (np.abs(hx) <= COURT_HL) & (np.abs(hz) <= COURT_HW)
    k = np.clip((dist - 12) / 70, 0, 1)[..., None]
    wood = hexc(BG["wood_near"]) * (1 - k) + hexc(BG["wood_far"]) * k
    seam = (np.mod(np.nan_to_num(hz, posinf=0, neginf=0), 1.6) < 0.05)[..., None]
    wood = np.where(seam, wood * 0.93, wood)
    floor = np.where(inside[..., None], wood, hexc(BG["out_floor"]))
    lw = 0.3
    line = inside & ((np.abs(hx) > COURT_HL - lw) | (np.abs(hz) > COURT_HW - lw) | (np.abs(hx) < 0.15)
                     | (np.abs(np.abs(hx) - 20) < 0.15))
    floor = np.where(line[..., None], hexc(BG["line"]), floor)
    fog = np.clip((dist - 120) / 200, 0, 1)[..., None]
    floor = floor * (1 - fog) + hor * fog
    rgb = np.where(down[..., None], floor, rgb)
    depth = np.where(down, t * cam.Dz, depth)
    # net plane x = 0: dark mesh (35 % cover) from 5.3 to 10.1, white band 10.1..10.4, |z| <= 32
    with np.errstate(divide="ignore", invalid="ignore"):
        tn = -cam.pos[0] / D[..., 0]
    ny = cam.pos[1] + tn * D[..., 1]
    nz = cam.pos[2] + tn * D[..., 2]
    on = (tn > 0) & (np.abs(nz) <= 32) & (ny >= 5.3) & (ny <= 10.4) & (tn * cam.Dz < depth)
    band = on & (ny >= 10.1)
    mesh = on & ~band
    rgb = np.where(mesh[..., None], rgb * 0.65 + hexc("#1E1E1E") * 0.35, rgb)
    rgb = np.where(band[..., None], np.float32(0.96), rgb)
    depth = np.where(band, tn * cam.Dz, depth)
    return rgb, depth


def capsule_spheres(a, b, r):
    a, b = np.asarray(a, float), np.asarray(b, float)
    n = max(2, int(np.linalg.norm(b - a) / (r * 0.5)) + 1)
    return [(a + (b - a) * i / (n - 1), r) for i in range(n)]


def hitter_spheres(t: float, frozen=False):
    """A blocky R15-ish hitter (team blue). Arm pose: cocked during the charge, at the contact at t=0..0.05 (hit-stop),
    then follow-through."""
    R = ROOT
    if t < 0 and not frozen:
        hand = R + np.array([-0.9, 3.2, 0.5])
    elif t <= 0.05 or frozen:
        hand = CONTACT.copy()
    else:
        k = min(1.0, (t - 0.05) / 0.15)
        hand = CONTACT * (1 - k) + (R + np.array([1.6, 0.6, 0.4])) * k
    sh = R + np.array([0, 1.1, 0.75])
    s = []
    blue, skin, dark = hexc("#5F8CD7"), hexc("#E0B48C"), hexc("#2C3140")
    for zz in (-0.4, 0.4):
        s += [(p, r, blue) for p, r in capsule_spheres(R + [0, -0.5, zz], R + [0, 1.0, zz], 0.5)]
    s.append((R + np.array([0, 1.9, 0]), 0.55, skin))
    for zz in (-0.35, 0.35):
        s += [(p, r, dark) for p, r in capsule_spheres(R + [0, -0.9, zz], R + [-0.6, -2.0, zz * 1.1], 0.32)]
        s += [(p, r, dark) for p, r in capsule_spheres(R + [-0.6, -2.0, zz * 1.1], R + [-0.3, -3.0, zz * 1.1], 0.28)]
    s += [(p, r, blue) for p, r in capsule_spheres(sh, hand, 0.26)]
    s += [(p, r, blue) for p, r in capsule_spheres(R + [0, 1.1, -0.75], R + [0.8, 1.5, -1.1], 0.26)]
    return s, hand


def ball_pos(t: float, frozen=False):
    if frozen:
        return CONTACT + np.array([0.9, 1.6, -0.2])  # Stillpoint: the set ball hangs just before the hand
    if t < 0:
        return CONTACT + np.array([-3.0, -18.0, 1.0]) * t
    return CONTACT + V_OUT * BALL_SPEED * t


def draw_spheres(cam: Cam, rgb, depth, spheres, tag=None, tagbuf=None):
    L = norm(np.array([0.4, 0.85, 0.35]))
    for c, r, col in spheres:
        x, y, z = cam.project(c)
        if z <= r + 0.05:
            continue
        rp = FPX * r / max(z - r, 0.05) * 1.15 + 2
        x0, x1 = int(max(0, x - rp)), int(min(W, x + rp + 1))
        y0, y1 = int(max(0, y - rp)), int(min(H, y + rp + 1))
        if x0 >= x1 or y0 >= y1:
            continue
        D = cam.D[y0:y1, x0:x1].astype(np.float64)
        oc = cam.pos - c
        b = D @ oc
        cc = oc @ oc - r * r
        disc = b * b - cc
        hit = disc >= 0
        tt = -b - np.sqrt(np.where(hit, disc, 0))
        zz = tt * cam.Dz[y0:y1, x0:x1]
        m = hit & (tt > 0) & (zz < depth[y0:y1, x0:x1])
        if not m.any():
            continue
        P = cam.pos + D * tt[..., None]
        nrm = (P - c) / r
        shade = 0.5 + 0.5 * np.clip(nrm @ L, 0, 1)
        rgb[y0:y1, x0:x1] = np.where(m[..., None], (col * shade[..., None]).astype(np.float32), rgb[y0:y1, x0:x1])
        depth[y0:y1, x0:x1] = np.where(m, zz, depth[y0:y1, x0:x1])
        if tagbuf is not None:
            tagbuf[y0:y1, x0:x1] = np.where(m, tag, tagbuf[y0:y1, x0:x1])


# ------------------------------------------------------------------ particles

def anchor_point(layer, hand, frozen):
    a = layer["anchor"]
    if a == "hand":
        p = hand.copy()
    elif a == "contact":
        p = CONTACT.copy()
    elif a == "floor_below_contact":
        p = np.array([CONTACT[0], 0.0, CONTACT[2]])
    elif a == "torso":
        p = TORSO.copy()
    elif a == "floor_below_torso":
        p = np.array([TORSO[0], 0.0, TORSO[2]])
    else:
        raise ValueError(a)
    off = layer.get("offset", {})
    along, st = off.get("along", "none"), off.get("studs", 0)
    if along == "-v_out":
        p = p - V_OUT * st
    elif along == "+Y":
        p = p + np.array([0, st, 0])
    return p


CAM_F = None  # forward vector of the camera being rendered (per-viewer ZOffset rule)


def _aligned(L):
    """Per viewer: a camera looking along the ball's flight (forward within aligned_deg of v_out) sees the burst between
    itself and the ball. That client uses the 'aligned' emitter variant (deeper ZOffset, faster fade) (R1)."""
    if "zoffset_aligned" not in L or CAM_F is None:
        return False
    return math.degrees(math.acos(max(-1.0, min(1.0, float(CAM_F @ V_OUT))))) < L.get("aligned_deg", 35)


def _zoff(L, own):
    z = L.get("zoffset", 0.0) if own else L.get("zoffset_remote", L.get("zoffset", 0.0))
    return L["zoffset_aligned"] if _aligned(L) else z


def particles_at(layers, t, hand, frozen, scale=1.0, own=True, campos=None):
    """Expand recipe layers into live particle instances at time t (seeded, deterministic)."""
    out = []
    for L in layers:
        if "rate" in L:  # a Rate-driven emitter: one particle per 1/rate s from emit_at until emit_until
            k = 0
            while True:
                te = L["emit_at"] + k / L["rate"]
                if te >= L["emit_until"]:
                    break
                out += _instances(dict(L, emit_at=te, _charge=(te - L["emit_at"]) / (L["emit_until"] - L["emit_at"])),
                                  layers.index(L) * 100 + k, t, hand, frozen, scale, own, campos)
                k += 1
        else:
            out += _instances(L, layers.index(L), t, hand, frozen, scale, own, campos)
    return out


def _instances(L, li, t, hand, frozen, scale, own, campos):
    out = []
    rots = {}
    if True:
        age = t - L["emit_at"]
        if age < 0 or age >= L["lifetime"] or ("clear_at" in L and t >= L["clear_at"]):
            return out
        f = age / L["lifetime"]
        rng = np.random.default_rng(100 + li)
        rot = L.get("rotation", [0, 0])
        if isinstance(rot, str):  # "same as X": share the partner's seeded rotation
            key = rot.replace("same as ", "").split(" ")[0]
            r0 = rots.get(key, 0.0)
        else:
            r0 = float(np.random.default_rng(7).uniform(rot[0], rot[1])) if rot[1] > rot[0] else float(rot[0])
        rots[L["name"]] = r0
        base = anchor_point(L, hand, frozen)
        T = tex(L["texture"])
        if L["mode"] == "OneShot":
            cell = min(int(f * T.n), T.n - 1)
        elif L["mode"] == "Loop":
            cell = int(age * L["framerate"]) % T.n
        else:
            cell = 0
        size = interp(L["size"], f) * scale
        if "charge_size" in L:  # own client: grows with the charge at emit; remote viewers: fixed mid size (R5)
            lo, hi = L["charge_size"]
            size *= (lo + (hi - lo) * L.get("_charge", f)) if own else L["remote_size"]
        if L.get("distance_comp") and campos is not None:  # per-viewer screen-size floor
            size *= min(max(float(np.linalg.norm(campos - base)) / 12.0, 1.0), L["distance_comp"])
        col = interp(L["color"], f)
        tr = interp(L["transparency_aligned"] if _aligned(L) and "transparency_aligned" in L else L["transparency"], f)
        n = L.get("count", 1)
        for k in range(n):
            pos, vel = base.copy(), None
            orient = L["orientation"]
            if orient == "VelocityParallel":
                sp = L["speed"]
                speed = rng.uniform(sp[0], sp[1])
                # direction in a cone of spread_deg around v_out, stratified around the axis (seeded)
                ax = V_OUT
                p1 = norm(np.cross(ax, [0, 0, 1])) if abs(ax[2]) < 0.9 else norm(np.cross(ax, [1, 0, 0]))
                p2 = np.cross(ax, p1)
                sd = L["spread_deg"]
                lo, hi = (sd if isinstance(sd, list) else (0, sd))
                th = math.radians(lo + (hi - lo) * rng.uniform(0, 1))  # a (hollow) cone lo..hi deg off v_out
                ph = 2 * math.pi * (k + rng.uniform(-0.3, 0.3)) / n
                d = norm(ax * math.cos(th) + (p1 * math.cos(ph) + p2 * math.sin(ph)) * math.sin(th))
                hl = L.get("drag", 0.0)
                if hl > 0:
                    travel = speed * hl / math.log(2) * (1 - 2 ** (-age / hl))
                    vnow = speed * 2 ** (-age / hl)
                else:
                    travel, vnow = speed * age, speed
                pos = base + d * travel
                vel = d * vnow
            elif orient == "VelocityPerpendicular":
                vel = V_OUT if L.get("direction") == "v_out" else np.array([0, 1.0, 0])
            out.append(dict(name=L["name"], tex=T, cell=cell, pos=pos, vel=vel, orient=orient, size=size,
                            col=col, alpha=1 - tr, le=L["light_emission"],
                            z=_zoff(L, own), rot=r0))
    return out


def render_particle(cam: Cam, P, C, A, ADD, depth, layer_masks, ball_cover=None, ball=None):
    half = P["size"] / 2
    c = P["pos"]
    rot = math.radians(P["rot"])
    if P["orient"] == "FacingCamera":
        # Roblox billboards face the camera plane; Rotation is clockwise-positive on screen
        a1 = cam.r * math.cos(rot) - cam.u * math.sin(rot)
        a2 = cam.u * math.cos(rot) + cam.r * math.sin(rot)
    elif P["orient"] == "VelocityParallel":
        v = norm(P["vel"])
        to = norm(cam.pos - c)
        a1 = np.cross(v, to)
        if np.linalg.norm(a1) < 1e-3:
            return
        a1 = norm(a1)
        a2 = v
    else:  # VelocityPerpendicular: the quad's normal is the velocity
        n = norm(P["vel"])
        ref = np.array([0, 0, 1.0]) if abs(n[2]) < 0.9 else np.array([1.0, 0, 0])
        b1 = norm(np.cross(n, ref))
        b2 = np.cross(n, b1)
        a1 = b1 * math.cos(rot) + b2 * math.sin(rot)
        a2 = np.cross(n, a1)
    corners = [c + s1 * a1 * half + s2 * a2 * half for s1 in (-1, 1) for s2 in (-1, 1)]
    pr = [cam.project(q) for q in corners]
    if any(z < 0.2 for _, _, z in pr):
        return
    xs, ys = [p[0] for p in pr], [p[1] for p in pr]
    x0, x1 = int(max(0, min(xs) - 1)), int(min(W, max(xs) + 2))
    y0, y1 = int(max(0, min(ys) - 1)), int(min(H, max(ys) + 2))
    if x0 >= x1 or y0 >= y1:
        return
    # mip level from the screen size of the quad's longer projected axis vs the texture cell
    ext = max(math.hypot(pr[3][0] - pr[1][0], pr[3][1] - pr[1][1]), math.hypot(pr[3][0] - pr[2][0], pr[3][1] - pr[2][1]),
              1.0)
    level = max(0, int(math.floor(math.log2(max(P["tex"].size / ext, 1.0)))))
    D = cam.D[y0:y1, x0:x1].astype(np.float64)
    nq = np.cross(a1, a2)
    denom = D @ nq
    with np.errstate(divide="ignore", invalid="ignore"):
        t = ((c - cam.pos) @ nq) / denom
    hit = cam.pos + D * t[..., None]
    rel = hit - c
    s = (rel @ a1) / half
    q = (rel @ a2) / half
    zz = t * cam.Dz[y0:y1, x0:x1] - P["z"]  # ZOffset > 0 renders toward the camera
    m = (t > 0) & (np.abs(s) <= 1) & (np.abs(q) <= 1) & (zz < depth[y0:y1, x0:x1])
    if not m.any():
        return
    smp = P["tex"].sample(P["cell"], level, (s + 1) / 2, (1 - q) / 2)
    a = np.where(m, smp[..., 3] * P["alpha"], 0).astype(np.float32)
    e = P["le"]
    col = (P["col"].astype(np.float32) * smp[..., :3]).astype(np.float32)
    C[y0:y1, x0:x1] = C[y0:y1, x0:x1] * (1 - a * (1 - e))[..., None] + col * a[..., None]
    ADD[y0:y1, x0:x1] += (col * (a * e)[..., None])
    A[y0:y1, x0:x1] = A[y0:y1, x0:x1] + a * (1 - A[y0:y1, x0:x1])
    if ball is not None:
        bm = ball[y0:y1, x0:x1]
        if bm.any():
            ball_cover[P["name"]] = max(ball_cover.get(P["name"], 0.0), float(a[bm].max()))
    lm = layer_masks.setdefault(P["name"], np.zeros((H, W), bool))
    lm[y0:y1, x0:x1] |= a > 0.05


def color_correct(rgb, sat, bright):
    g = (0.299 * rgb[..., 0] + 0.587 * rgb[..., 1] + 0.114 * rgb[..., 2])[..., None]
    return np.clip(g + (1 + sat) * (rgb - g) + bright, 0, None)


def render(cam: Cam, layers, t, frozen=False, cc=None, bg_cache=None, flat_bg=None, scale=1.0, own=True):
    if flat_bg is not None:
        rgb = np.empty((H, W, 3), np.float32)
        rgb[:] = hexc(flat_bg)
        depth = np.full((H, W), np.inf, np.float32)
    else:
        if bg_cache is not None and cam.label in bg_cache:
            rgb, depth = bg_cache[cam.label]
            rgb, depth = rgb.copy(), depth.copy()
        else:
            rgb, depth = background(cam)
            if bg_cache is not None:
                bg_cache[cam.label] = (rgb.copy(), depth.copy())
    tag = np.zeros((H, W), np.uint8)
    hand = CONTACT
    if flat_bg is None:
        body, hand = hitter_spheres(t, frozen)
        draw_spheres(cam, rgb, depth, body, 1, tag)
        draw_spheres(cam, rgb, depth, [(ball_pos(t, frozen), BALL_R, hexc("#FFDC3C"))], 2, tag)
    else:
        _, hand = hitter_spheres(t, frozen)
    base = rgb.copy()
    global CAM_F
    CAM_F = cam.f
    parts = particles_at(layers, t, hand, frozen, scale, own, cam.pos)
    for P in parts:
        P["_d"] = (P["pos"] - cam.pos) @ cam.f - P["z"]
    parts.sort(key=lambda P: -P["_d"])
    C = rgb.copy()
    A = np.zeros((H, W), np.float32)
    ADD = np.zeros((H, W, 3), np.float32)
    masks: dict[str, np.ndarray] = {}
    bcov: dict[str, float] = {}
    ballm = tag == 2
    for P in parts:
        render_particle(cam, P, C, A, ADD, depth, masks, bcov, ballm)
    if cc is not None:
        C = color_correct(C, *cc)
        base = color_correct(base, *cc)
    ball = tag == 2
    out = np.clip(C, 0, 1)
    m = {
        "coverage_pct": float(100 * (A > 0.05).mean()),
        "ball_px": int(ball.sum()),
        "ball_cover_max_alpha": float(A[ball].max()) if ball.any() else 0.0,
        "ball_px_covered_gt_0.5": int((A[ball] > 0.5).sum()) if ball.any() else 0,
        "peak_additive": float(lum(ADD).max()),
        "peak_lum": float(lum(C)[A > 0.05].max()) if (A > 0.05).any() else 0.0,
        "clipped_px": int(((C > 1.0).any(-1) & (A > 0.05)).sum()),
        "flash_area_pct": float(100 * ((lum(out) - lum(np.clip(base, 0, 1))) >= 0.1).mean()),
        "layer_cov_pct": {k: float(100 * v.mean()) for k, v in masks.items()},
        "ball_cover_by_layer": {k: round(v, 2) for k, v in bcov.items() if v > 0.05},
        "burst_px_h": int(np.ptp(np.nonzero(masks["impact_burst"].any(1))[0]) + 1) if "impact_burst" in masks and masks["impact_burst"].any() else 0,
    }
    return out, m, A


# ------------------------------------------------------------------ views and sheets

def views_for(target, gameplay=True):
    v = []
    yaw = math.radians(8)
    for d in (8, 20, 40):
        v.append(("front", d, look_from(target, [math.cos(yaw) * math.cos(math.radians(15)), -math.sin(math.radians(15)),
                                                  math.sin(yaw) * math.cos(math.radians(15))], d, label=f"front {d}")))
    for d in (8, 20, 40):
        v.append(("side", d, look_from(target, [0, 0, 1], d, label=f"side {d}")))
    for d in (8, 20, 40):
        v.append(("top", d, look_from(target, [0, 1, 0], d, up=(1, 0, 0), label=f"top {d}")))
    for d in (8, 20, 40):
        v.append(("behind", d, look_from(target, [-math.cos(math.radians(15)), math.sin(math.radians(15)),
                                                   0.12], d, label=f"behind {d}")))
    if gameplay:
        v.append(("gameplay", 12, gameplay_cam(12)))
    return v


def font(n):
    try:
        return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", n)
    except OSError:
        return ImageFont.load_default()


def cell_image(img, m, label, target_px, t):
    """480x270 downscale of the full frame + a native-resolution 240x240 inset around the effect (2x zoom out of 480)."""
    full = Image.fromarray((img * 255).astype(np.uint8))
    small = full.resize((480, 270), Image.LANCZOS)
    x, y = target_px
    box = 240 if label.split()[1] not in ("8",) else 480
    x0 = int(np.clip(x - box / 2, 0, W - box))
    y0 = int(np.clip(y - box / 2, 0, H - box))
    inset = full.crop((x0, y0, x0 + box, y0 + box)).resize((150, 150), Image.LANCZOS)
    small.paste(inset, (480 - 152, 2))
    d = ImageDraw.Draw(small)
    d.rectangle([480 - 153, 1, 479, 153], outline=(255, 255, 255))
    d.rectangle([x0 / 4, y0 / 4, (x0 + box) / 4, (y0 + box) / 4], outline=(255, 255, 255))
    occl = "-" if t < 0.05 else ("OK" if m["ball_px_covered_gt_0.5"] == 0 else f"HIT {m['ball_px_covered_gt_0.5']}px")
    txt = f"{label}  t={t:+.2f}\ncov {m['coverage_pct']:.1f}%  ball {occl}  add {m['peak_additive']:.2f}  flash {m['flash_area_pct']:.1f}%"
    d.rectangle([0, 270 - 34, 330, 270], fill=(0, 0, 0))
    d.multiline_text((4, 270 - 33), txt, fill=(255, 255, 255), font=font(12), spacing=2)
    return small


def contact_sheet(rows, title, path):
    cw, ch, gap, head = 480, 270, 4, 40
    ncol = len(TIMES)
    sheet = Image.new("RGB", (ncol * (cw + gap) + gap, len(rows) * (ch + gap) + gap + head), (20, 22, 28))
    d = ImageDraw.Draw(sheet)
    d.text((gap, 8), title, fill=(240, 240, 240), font=font(20))
    for r, cells in enumerate(rows):
        for c, im in enumerate(cells):
            sheet.paste(im, (gap + c * (cw + gap), head + gap + r * (ch + gap)))
    sheet.save(path, optimize=True)


def run(effect: str, recipe, quick=False):
    layers = recipe[effect]["layers"]
    frozen = effect == "stillpoint"
    target = CONTACT if effect == "spike" else TORSO
    views = views_for(target)
    if quick:
        views = [v for v in views if v[1] in (12, 20)]
    cache = {}
    rows, metrics = [], {}
    for name, dist, cam in views:
        cells = []
        for t in TIMES:
            cc = None
            if frozen and t >= 0:
                k = min(1.0, t / CC_TWEEN)
                cc = (-0.7 * k, 0.0) if name in ("gameplay", "top") else (-1.0 * k, -0.08 * k)
            img, m, _ = render(cam, layers, t, frozen, cc, cache, own=(name == "gameplay"))
            tp = cam.project(target)[:2]
            cells.append(cell_image(img, m, f"{name} {dist}", tp, t))
            metrics[f"{name} {dist} t={t:+.2f}"] = m
            if name == "gameplay" and t in (-0.25, 0.0, 0.05, 0.12):
                Image.fromarray((img * 255).astype(np.uint8)).save(os.path.join(OUT, f"{effect}_gameplay_t{t:+.2f}.png"))
        rows.append(cells)
        print(f"  rendered {effect} {name} {dist}", file=sys.stderr)
    title = (f"{effect}: rows = view / camera distance (studs), columns t = {', '.join(f'{t:+.2f}' for t in TIMES)} s; "
             "inset = native pixels around the effect; ball OK = no effect alpha > 0.5 drawn over the ball")
    contact_sheet(rows, title, os.path.join(HERE, f"{effect}_views.png"))
    return metrics


def backdrop_contrast(effect, recipe):
    """Composite the layers at peak over each flat measured background (front view, 20 studs) and report the WCAG
    contrast of the lightest and darkest effect tones (pixels with effect alpha > 0.25) against the background."""
    layers = recipe[effect]["layers"]
    frozen = effect == "stillpoint"
    target = CONTACT if effect == "spike" else TORSO
    cam = look_from(target, [1, -0.05, 0.1], 20, label="flat")
    res = {}
    tiles = []
    tl = (0.0, 0.05, 0.12) if effect == "spike" else (0.05, 0.12, 0.22)
    for t in tl:
        row = {}
        for k, hx in BG.items():
            img, m, A = render(cam, layers, t, frozen, None, None, flat_bg=hx)
            if frozen:
                img = np.clip(color_correct(img, -0.7, 0), 0, 1)
            sel = A > 0.25
            px, py, _ = cam.project(target)
            hb = 230 if effect == "spike" else 380
            tiles.append(Image.fromarray((img[int(py) - hb:int(py) + hb, int(px) - hb:int(px) + hb] * 255).astype(np.uint8))
                         .resize((230, 230), Image.LANCZOS))
            lb = float(lum(hexc(hx)))
            if not sel.any():
                continue
            ls = lum(img[sel])
            lo, hi = float(np.percentile(ls, 5)), float(np.percentile(ls, 95))
            cr = lambda a, b: (max(a, b) + 0.05) / (min(a, b) + 0.05)  # noqa: E731
            row[k] = {"light": round(cr(hi, lb), 2), "dark": round(cr(lo, lb), 2), "best": round(max(cr(hi, lb), cr(lo, lb)), 2)}
        res[f"t={t:+.2f}"] = row
    strip = Image.new("RGB", (7 * 232, len(tl) * 232 + 24), (20, 22, 28))
    d = ImageDraw.Draw(strip)
    d.text((4, 4), f"{effect} over the 7 measured backgrounds ({', '.join(BG)}), rows t = {tl}, front view 20 studs (inset scale)",
           fill=(240, 240, 240), font=font(14))
    for i, im in enumerate(tiles):
        strip.paste(im, ((i % 7) * 232, 24 + (i // 7) * 232))
    strip.save(os.path.join(HERE, f"{effect}_backgrounds.png"))
    return res


def hero(recipe):
    """spike_hero.png: gameplay camera (own client) and front 20 (an opponent: remote charge) over 6 times, each a
    2 x 3 grid of 1280x720 crops around the effect at half size."""
    layers = recipe["spike"]["layers"]
    ts = [-0.2, 0.0, 0.05, 0.12, 0.22, 0.35]
    cams = [("gameplay camera (own client, 12 studs)", gameplay_cam(12), True),
            ("front 20 studs (opponent view: fixed-size remote charge)", views_for(CONTACT)[1][2], False)]
    tw, th, gap, head = 640, 360, 6, 30
    img = Image.new("RGB", (3 * tw + 4 * gap, 2 * (4 * th // 2 + 0) + 2 * (2 * gap + head) + gap), (20, 22, 28))
    d = ImageDraw.Draw(img)
    y = gap
    for title, cam, own in cams:
        d.text((gap, y + 4), title, fill=(240, 240, 240), font=font(18))
        y += head
        px, py, _ = cam.project(CONTACT)
        x0 = int(np.clip(px - 640, 0, W - 1280))
        y0 = int(np.clip(py - 360, 0, H - 720))
        for i, t in enumerate(ts):
            fr, m, _ = render(cam, layers, t, own=own)
            tile = Image.fromarray((fr[y0:y0 + 720, x0:x0 + 1280] * 255).astype(np.uint8)).resize((tw, th), Image.LANCZOS)
            dd = ImageDraw.Draw(tile)
            dd.rectangle([0, th - 22, 330, th], fill=(0, 0, 0))
            dd.text((5, th - 20), f"t = {t:+.2f} s   cov {m['coverage_pct']:.1f}%   flash {m['flash_area_pct']:.1f}%",
                    fill=(255, 255, 255), font=font(14))
            img.paste(tile, (gap + (i % 3) * (tw + gap), y + (i // 3) * (th + gap)))
        y += 2 * (th + gap) + gap
    img.crop((0, 0, img.size[0], y)).save(os.path.join(HERE, "spike_hero.png"), optimize=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", choices=["spike", "stillpoint"])
    ap.add_argument("--quick", action="store_true")
    a = ap.parse_args()
    os.makedirs(OUT, exist_ok=True)
    recipe = json.load(open(os.path.join(HERE, "recipe.json")))
    allm = {}
    for eff in ("spike", "stillpoint"):
        if a.only and eff != a.only:
            continue
        if eff == "spike":
            hero(recipe)
        m = run(eff, recipe, a.quick)
        allm[eff] = m
        print(f"\n== {eff} ==  view/dist t: coverage% | ball (t>=0.05: max effect alpha over the ball disc, px > 0.5) | "
              "peak additive L | flash area%")
        for k, v in m.items():
            t = float(k.split("t=")[1])
            occ = "   -   " if t < 0.05 else f"{v['ball_cover_max_alpha']:.2f}/{v['ball_px_covered_gt_0.5']:>3}px"
            print(f"  {k:<22} cov {v['coverage_pct']:5.2f}% | ball {occ} | add {v['peak_additive']:.2f} | "
                  f"flash {v['flash_area_pct']:5.2f}% | burst {v.get('burst_px_h', 0)} px tall")
        # edge-on check: side vs front, same distance, at t = 0.05 and 0.12
        ring = "shock_ring" if eff == "spike" else "sp_floor"
        bb = "impact_burst" if eff == "spike" else "sp_ripple"
        print("  edge-on (side vs front):")
        for d in (8, 20, 40):
            for t in (0.05, 0.12):
                if f"front {d} t={t:+.2f}" not in m:
                    continue
                f = m[f"front {d} t={t:+.2f}"]["layer_cov_pct"]
                s = m[f"side {d} t={t:+.2f}"]["layer_cov_pct"]
                print(f"    d={d:<2} t={t:+.2f}: {ring} front {f.get(ring, 0):.3f}% side {s.get(ring, 0):.3f}% "
                      f"(x{s.get(ring, 0) / max(f.get(ring, 0), 1e-9):.2f}); {bb} front {f.get(bb, 0):.3f}% side "
                      f"{s.get(bb, 0):.3f}% (x{s.get(bb, 0) / max(f.get(bb, 0), 1e-9):.2f})")
        bc = backdrop_contrast(eff, recipe)
        allm[eff + "_contrast"] = bc
        print("  contrast on flat backgrounds (best of lightest / darkest tone, WCAG; >= 3 reads):")
        for t, row in bc.items():
            print(f"    {t}: " + ", ".join(f"{k} {v['best']:.1f} (L{v['light']:.1f}/D{v['dark']:.1f})" for k, v in row.items()))
    json.dump(allm, open(os.path.join(HERE, "metrics.json"), "w"), indent=1)


if __name__ == "__main__":
    main()
