#!/usr/bin/env python3
"""Show how a Roblox VFX texture MOVES in game: simulate ParticleEmitters (and Trail / Beam strips) from a JSON motion
spec, render them 3D-lite at true 1080p pixel size next to our 1.875-stud ball, and write GIFs, MP4s and a contact strip.

  python3 motion_preview.py SPEC.json [--touch NAME ...] [--out DIR] [--panel 600x380] [--no-mp4] [--seed 1]
  python3 motion_preview.py --template SHEET.png --layout 4x4 --lifetime 0.22 --size 5 > SHEET.motion.json

Never judge an effect from a still contact sheet: a single drawing that only scales and fades reads as a sticker in
game, and a 16-cell OneShot at 0.22 s shows a 30 fps phone half its drawings. This tool shows both.

Per touch it writes (default DIR = <spec dir>/motion/):
  <touch>.gif         real time: 60 Hz frames (GIF cannot play 60 fps, so it plays them at 50 fps = 0.83x; the MP4 is exact)
  <touch>_slow4x.gif  the same 60 Hz frames at 15 fps = exactly 4x slower (what the player sees, frame by frame)
  <touch>.mp4         60 fps, exact real time, the clip 3x in a row
  <touch>_slow4x.mp4  4x slow motion at 60 fps
  <touch>_strip.jpg   every 1/60 s frame, labelled with time, the flipbook cell each layer shows, and 30 fps drops
Each GIF / MP4 frame is 2x2 panels: [sky | floor] x [60 fps client | 30 fps client (every other frame, held)].
Panels are 1:1 crops of a 1920x1080 screen (camera FieldOfView is vertical, like Roblox), so sizes read true.

MOTION SPEC (net-motion/1). Units: studs, seconds, degrees; sequence times are fractions of the particle's life.
{
  "schema": "net-motion/1",
  "defaults": { ...any touch field, merged into every touch... },
  "touches": {
    "<touch>": {
      "title": "Spike, perfect (own view)",
      "contact": [0, 9, 0],                  world position of the touch (floor is y = 0)
      "v_out": [1, -0.55, 0], "ball_speed": 150,   outgoing ball direction and studs/s (ball_gravity default 57.8)
      "v_in": [-0.2, -1, 0], "ball_speed_in": 40,  incoming ball, drawn during "lead" (default 0.1 s)
      "camera": {"distance": 16, "yaw": 0, "pitch": 12, "fov": 70},  yaw 0 = looking along -Z (+X is screen right)
      "panel_offset": [0, 0],                px: move the contact away from the panel centre
      "tail": 0.12, "duration": null,        s after the last particle dies / a fixed length
      "layers": [ LAYER, ... ]               drawn together: a whole touch (burst + ring + sparks + flecks)
    }
  }
}
A sheet may instead have <sheet stem>.motion.json next to it with the same root (or a bare touch with "layers").

LAYER (ParticleEmitter; Roblox property names):
  "Name", "Kind": "particles" (default) | "trail" | "beam", "Texture": "file.png" (relative to the spec)
  "FlipbookLayout": "None" | "Grid2x2" | "Grid4x4" | "Grid8x8" (or "1x1" / "2x2" / "4x4" / "8x8")
  "FlipbookMode": "OneShot" | "Loop" | "PingPong" | "Random";  "FlipbookFramerate": [min, max] (capped at 30)
  "FlipbookStartRandom": bool;  "Cells": [1, 2, 3]  (NOT a Roblox feature: Random restricted to these cells)
  "Lifetime": [min, max] | n;  "EmitAt": 0, "Count": 1  |  "Emit": [{"t": 0, "n": 1}, ...]  |  "Rate", "RateFrom", "RateUntil"
  "Size", "Transparency", "Squash": NumberSequence = n | [[t, value], [t, value, envelope], ...]
  "Color": "#hex" | [[t, "#hex"], ...]  (multiplies the texture);  "LightEmission": 0 (alpha-over) .. 1 (additive)
  "Rotation": [min, max], "RotSpeed": [min, max]  (deg, deg/s, clockwise +);  "RotationFrame": "v_out" (+ AxisSign 1 | -1)
  "Speed": [min, max];  "Direction": "v_out" | "-v_out" | "v_in" | "+Y" | "-Y" | "+X" ... | [x, y, z]
  "SpreadAngle": [x, y] (Roblox) | "ConeDeg": [min, max] (our fanned attachments: a hollow cone round Direction)
  "Drag": n (speed halves every 1/Drag s);  "Acceleration": [x, y, z]
  "Orientation": "FacingCamera" | "FacingCameraWorldUp" | "VelocityParallel" | "VelocityPerpendicular"
  "ZOffset": studs (+ toward the camera; depth only, not size);  "Anchor": "contact" | "floor" | "ball" | [x, y, z]
  "Offset": {"along": "-v_out", "studs": 0.3} | [x, y, z];  "SpawnRadius": studs (random point in a sphere)
  "SpawnBox": [x, y, z] half-extents (random point in a box; Roblox Shape = Box)
TRAIL ("Kind": "trail", follows the ball from EmitAt to EmitUntil): "Texture", "Lifetime", "Width" (attachment spacing,
  studs), "WidthScale" (NumberSequence over age), "Color" / "Transparency" (over age), "LightEmission", "TextureMode":
  "Stretch" | "Wrap" | "Static", "TextureLength", "TextureFlip", "ZOffset", "FaceCamera" (default true)
BEAM ("Kind": "beam"): "A0", "A1" (anchors like "Anchor", plus "ball"), "Width0", "Width1", "Segments", "Color" /
  "Transparency" (along A0 -> A1), "TextureMode" "Stretch" | "Wrap", "TextureLength", "TextureSpeed", "EmitAt", "Lifetime"
Any other key (notes, Config names) is ignored by the renderer.

See SKILL.md "Motion preview" for what this does NOT model.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import shutil
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sheetlib as L  # noqa: E402

SCHEMA = "net-motion/1"
SIM_HZ = 60
SUBSTEPS = 4  # physics substeps per 60 Hz frame
SCREEN_W, SCREEN_H = 1920, 1080
BALL_DIAMETER = 1.875
BALL_COLOUR = "#FFDC3C"
BALL_GRAVITY = 80 * 0.85 ** 2  # Config Ball.Gravity x TimeScale^2 (BallSim.feelFor), studs/s^2
MAX_FLIPBOOK_FPS = 30  # ParticleEmitter.FlipbookFramerate max
LAYOUTS = {"none": (1, 1), "1x1": (1, 1), "grid2x2": (2, 2), "2x2": (2, 2), "grid4x4": (4, 4), "4x4": (4, 4),
           "grid8x8": (8, 8), "8x8": (8, 8)}
ORIENTATIONS = ("FacingCamera", "FacingCameraWorldUp", "VelocityParallel", "VelocityPerpendicular")
MODES = ("OneShot", "Loop", "PingPong", "Random")
AXES = {"+X": (1, 0, 0), "-X": (-1, 0, 0), "+Y": (0, 1, 0), "-Y": (0, -1, 0), "+Z": (0, 0, 1), "-Z": (0, 0, -1),
        "up": (0, 1, 0), "down": (0, -1, 0)}
Y = np.array([0.0, 1.0, 0.0])


# ------------------------------------------------------------------ spec parsing

class SpecError(ValueError):
    pass


def layout_of(name) -> tuple[int, int]:
    key = str(name or "None").lower()
    if key not in LAYOUTS:
        raise SpecError(f"FlipbookLayout {name!r}: use None, Grid2x2, Grid4x4 or Grid8x8")
    return LAYOUTS[key]


def num_seq(v, default=0.0):
    """NumberSequence -> sorted [(t, value, envelope)]. A number is constant."""
    if v is None:
        v = default
    if isinstance(v, (int, float)):
        return [(0.0, float(v), 0.0), (1.0, float(v), 0.0)]
    out = []
    for kp in v:
        t, val = float(kp[0]), float(kp[1])
        env = float(kp[2]) if len(kp) > 2 else 0.0
        out.append((t, val, env))
    out.sort(key=lambda k: k[0])
    if not out:
        raise SpecError("empty NumberSequence")
    if out[0][0] > 0:
        out.insert(0, (0.0, out[0][1], out[0][2]))
    if out[-1][0] < 1:
        out.append((1.0, out[-1][1], out[-1][2]))
    return out


def eval_seq(seq, t, r=0.0):
    """Value at life fraction t (scalar or array) with this particle's envelope draw r in -1..1."""
    ts = [k[0] for k in seq]
    vs = [k[1] + r * k[2] for k in seq]
    return np.interp(t, ts, vs)


def col_seq(v):
    """ColorSequence -> sorted [(t, (r, g, b) 0..1)]."""
    if v is None:
        v = "#FFFFFF"
    if isinstance(v, str):
        c = tuple(x / 255 for x in L.hex_rgb(v))
        return [(0.0, c), (1.0, c)]
    out = []
    for kp in v:
        t = float(kp[0])
        if isinstance(kp[1], str):
            c = tuple(x / 255 for x in L.hex_rgb(kp[1]))
        else:
            c = (kp[1] / 255, kp[2] / 255, kp[3] / 255)
        out.append((t, c))
    out.sort(key=lambda k: k[0])
    if out[0][0] > 0:
        out.insert(0, (0.0, out[0][1]))
    if out[-1][0] < 1:
        out.append((1.0, out[-1][1]))
    return out


def eval_col(seq, t):
    ts = [k[0] for k in seq]
    t = np.asarray(t, dtype=np.float64)
    return np.stack([np.interp(t, ts, [k[1][i] for k in seq]) for i in range(3)], axis=-1)


def rng_pair(v, default=0.0):
    if v is None:
        return (float(default), float(default))
    if isinstance(v, (int, float)):
        return (float(v), float(v))
    if len(v) == 1:
        return (float(v[0]), float(v[0]))
    return (float(v[0]), float(v[1]))


def unit(v):
    v = np.asarray(v, dtype=np.float64)
    n = float(np.linalg.norm(v))
    return v / n if n > 1e-12 else v * 0


def squash_scale(s: float) -> tuple[float, float]:
    """ParticleEmitter.Squash -> (width, height) factors. > 0 narrows and stretches vertically. The exact Roblox curve
    is not documented [U]; this model keeps the area: s = 1 -> 0.5 wide x 2 tall, s = 3 -> 0.25 x 4."""
    k = 1.0 + abs(s)
    return (1 / k, k) if s >= 0 else (k, 1 / k)


def load_spec(path: str) -> dict:
    """Read a motion spec. Returns {"path", "dir", "touches": {name: touch}} with defaults merged."""
    with open(path) as f:
        root = json.load(f)
    if not isinstance(root, dict):
        raise SpecError(f"{path}: the root must be an object")
    if "touches" in root:
        touches = root["touches"]
    elif "layers" in root:
        stem = os.path.basename(path).split(".motion")[0]
        touches = {root.get("name", stem): root}
    else:
        raise SpecError(f"{path}: needs \"touches\" (or a bare touch with \"layers\")")
    defaults = root.get("defaults", {})
    merged = {}
    for name, t in touches.items():
        m = json.loads(json.dumps(defaults))
        for k, v in t.items():
            if isinstance(v, dict) and isinstance(m.get(k), dict):
                m[k] = {**m[k], **v}
            else:
                m[k] = v
        if not isinstance(m.get("layers"), list) or not m["layers"]:
            raise SpecError(f"{path}: touch {name!r} has no layers")
        merged[name] = m
    return {"path": path, "dir": os.path.dirname(os.path.abspath(path)), "touches": merged,
            "schema": root.get("schema", SCHEMA)}


def texture_path(spec_dir: str, layer: dict) -> str | None:
    tex = layer.get("Texture")
    if not tex:
        return None
    return os.path.normpath(os.path.join(spec_dir, tex))


# ------------------------------------------------------------------ textures

def _pyramid(img: np.ndarray) -> list[np.ndarray]:
    """Straight-alpha mips (RGB and alpha averaged separately, as Roblox appears to; check_sheet F6)."""
    levels = [img]
    while min(levels[-1].shape[:2]) >= 8:
        a = levels[-1]
        h, w = a.shape[0] // 2 * 2, a.shape[1] // 2 * 2
        levels.append(a[:h, :w].reshape(h // 2, 2, w // 2, 2, 4).mean(axis=(1, 3)))
    return levels


class Texture:
    """A sheet split into row-major cells, each with a mip pyramid. Straight RGBA float 0..1."""

    _cache: dict = {}

    @classmethod
    def get(cls, path: str, layout=(1, 1)):
        key = (path, tuple(layout))
        if key not in cls._cache:
            cls._cache[key] = cls(path, layout)
        return cls._cache[key]

    def __init__(self, path: str, layout=(1, 1)):
        if not os.path.isfile(path):
            raise SpecError(f"texture not found: {path}")
        im = np.asarray(Image.open(path).convert("RGBA"), dtype=np.float32) / 255
        self.path, self.cols, self.rows = path, layout[0], layout[1]
        h, w = im.shape[:2]
        self.size = (w, h)
        cw, ch = w // self.cols, h // self.rows
        self.cells = []
        for k in range(self.cols * self.rows):
            r, c = divmod(k, self.cols)
            self.cells.append(_pyramid(im[r * ch:(r + 1) * ch, c * cw:(c + 1) * cw]))
        self.cell_px = (cw, ch)

    @property
    def n(self):
        return len(self.cells)


def sample(levels, level: int, x, y, wrap_x=False):
    """Bilinear sample at level `level`; x, y in level-0 texel units (texel centres at i + 0.5)."""
    level = int(min(max(level, 0), len(levels) - 1))
    img = levels[level]
    h, w = img.shape[:2]
    s = 1 << level
    x = x / s - 0.5
    y = y / s - 0.5
    x0 = np.floor(x).astype(np.int64)
    y0 = np.floor(y).astype(np.int64)
    fx = (x - x0)[:, None]
    fy = (y - y0)[:, None]
    if wrap_x:
        x0m, x1m = x0 % w, (x0 + 1) % w
    else:
        x0m, x1m = np.clip(x0, 0, w - 1), np.clip(x0 + 1, 0, w - 1)
    y0m, y1m = np.clip(y0, 0, h - 1), np.clip(y0 + 1, 0, h - 1)
    top = img[y0m, x0m] * (1 - fx) + img[y0m, x1m] * fx
    bot = img[y1m, x0m] * (1 - fx) + img[y1m, x1m] * fx
    return top * (1 - fy) + bot * fy


# ------------------------------------------------------------------ camera

class Camera:
    def __init__(self, target, cam: dict, panel_w: int, panel_h: int, panel_offset=(0, 0)):
        self.distance = float(cam.get("distance", 16))
        self.yaw = math.radians(float(cam.get("yaw", 0)))
        self.pitch = math.radians(float(cam.get("pitch", 12)))
        self.fov = float(cam.get("fov", 70))
        target = np.asarray(target, dtype=np.float64)
        cp = math.cos(self.pitch)
        self.pos = target + self.distance * np.array([math.sin(self.yaw) * cp, math.sin(self.pitch),
                                                      math.cos(self.yaw) * cp])
        self.F = unit(target - self.pos)
        self.R = unit(np.cross(self.F, Y))
        self.U = np.cross(self.R, self.F)
        self.f = (SCREEN_H / 2) / math.tan(math.radians(self.fov) / 2)  # px per unit at depth 1 on a 1080p screen
        self.W, self.H = panel_w, panel_h
        self.cx = panel_w / 2 + panel_offset[0]
        self.cy = panel_h / 2 + panel_offset[1]
        ys, xs = np.mgrid[0:panel_h, 0:panel_w]
        self.px = xs.astype(np.float64) + 0.5
        self.py = ys.astype(np.float64) + 0.5

    def project(self, p):
        d = np.asarray(p, dtype=np.float64) - self.pos
        z = float(d @ self.F)
        if z <= 0.05:
            return None
        return (self.cx + self.f * float(d @ self.R) / z, self.cy - self.f * float(d @ self.U) / z, z)

    def rays(self, x0, y0, x1, y1):
        """Unnormalised ray directions (d . F = 1) for the pixel box [x0, x1) x [y0, y1)."""
        px = self.px[y0:y1, x0:x1]
        py = self.py[y0:y1, x0:x1]
        dx = (px - self.cx) / self.f
        dy = -(py - self.cy) / self.f
        return self.F[None, None, :] + dx[..., None] * self.R[None, None, :] + dy[..., None] * self.U[None, None, :]

    def px_per_stud(self, depth=None):
        return self.f / (depth if depth else self.distance)

    def screen_angle(self, origin, direction) -> float:
        """Counter-clockwise screen angle (deg) of a world direction seen from this camera at `origin`."""
        a = self.project(origin)
        b = self.project(np.asarray(origin) + unit(direction) * 0.5)
        if a is None or b is None:
            return 0.0
        return math.degrees(math.atan2(-(b[1] - a[1]), b[0] - a[0]))


# ------------------------------------------------------------------ the scene

class Layer:
    def __init__(self, d: dict, idx: int, spec_dir: str, seed: int):
        self.d = d
        self.idx = idx
        self.name = d.get("Name", f"layer{idx + 1}")
        self.kind = d.get("Kind", "particles").lower()
        self.rng = np.random.default_rng(seed * 1009 + idx * 7919 + 17)
        self.enabled = d.get("Enabled", True)
        self.light_emission = float(d.get("LightEmission", 0))
        self.zoffset = float(d.get("ZOffset", 0))
        self.color = col_seq(d.get("Color"))
        self.transparency = num_seq(d.get("Transparency"), 0.0)
        tex = texture_path(spec_dir, d)
        if self.kind == "particles":
            self.layout = layout_of(d.get("FlipbookLayout", "None"))
            self.mode = d.get("FlipbookMode", "OneShot")
            if self.mode not in MODES:
                raise SpecError(f"{self.name}: FlipbookMode {self.mode!r}: use one of {MODES}")
            self.tex = Texture.get(tex, self.layout) if tex else None
            if self.tex is None:
                raise SpecError(f"{self.name}: no Texture")
            fr = rng_pair(d.get("FlipbookFramerate"), 0)
            self.framerate = (min(fr[0], MAX_FLIPBOOK_FPS), min(fr[1], MAX_FLIPBOOK_FPS))
            self.start_random = bool(d.get("FlipbookStartRandom", False))
            cells = d.get("Cells")
            self.cells = [int(c) - 1 for c in cells] if cells else list(range(self.tex.n))
            self.lifetime = rng_pair(d.get("Lifetime"), 0.2)
            self.size = num_seq(d.get("Size"), 1.0)
            self.squash = num_seq(d.get("Squash"), 0.0)
            self.rotation = rng_pair(d.get("Rotation"), 0)
            self.rotspeed = rng_pair(d.get("RotSpeed"), 0)
            self.rotation_frame = d.get("RotationFrame")
            self.axis_sign = float(d.get("AxisSign", 1))
            self.speed = rng_pair(d.get("Speed"), 0)
            self.spread = rng_pair(d.get("SpreadAngle"), 0)
            self.cone = rng_pair(d.get("ConeDeg")) if d.get("ConeDeg") is not None else None
            self.drag = float(d.get("Drag", 0))
            self.accel = np.asarray(d.get("Acceleration", [0, 0, 0]), dtype=np.float64)
            self.orientation = d.get("Orientation", "FacingCamera")
            if self.orientation not in ORIENTATIONS:
                raise SpecError(f"{self.name}: Orientation {self.orientation!r}: use one of {ORIENTATIONS}")
            self.spawn_radius = float(d.get("SpawnRadius", 0))
            self.spawn_box = np.asarray(d.get("SpawnBox", [0, 0, 0]), dtype=np.float64)
        elif self.kind in ("trail", "beam"):
            if not tex:
                raise SpecError(f"{self.name}: no Texture")
            self.tex = Texture.get(tex, (1, 1))
            self.lifetime = rng_pair(d.get("Lifetime"), 0.15)
            self.width_scale = num_seq(d.get("WidthScale"), 1.0)
            self.tex_mode = d.get("TextureMode", "Stretch")
            self.tex_length = float(d.get("TextureLength", 1))
            self.tex_flip = bool(d.get("TextureFlip", False))
            self.face_camera = bool(d.get("FaceCamera", True))
        else:
            raise SpecError(f"{self.name}: Kind {self.kind!r}: use particles, trail or beam")


class Particle:
    __slots__ = ("layer", "t0", "life", "pos", "vel", "dir", "rot0", "rotspeed", "rs", "rt", "cell", "fps", "start",
                 "age", "seed")


class Scene:
    def __init__(self, touch: dict, spec_dir: str, panel_w=600, panel_h=380, seed=1):
        self.touch = touch
        self.title = touch.get("title", "")
        self.contact = np.asarray(touch.get("contact", [0, 6, 0]), dtype=np.float64)
        self.v_out = unit(touch.get("v_out", [1, 0, 0]))
        self.ball_speed = float(touch.get("ball_speed", 60))
        self.v_in = unit(touch.get("v_in", [0, -1, 0]))
        self.ball_speed_in = float(touch.get("ball_speed_in", 30))
        self.gravity = float(touch.get("ball_gravity", BALL_GRAVITY))
        self.show_ball = touch.get("ball", True)
        self.floor_y = touch.get("floor_y", 0.0)
        self.cam = Camera(self.contact, touch.get("camera", {}), panel_w, panel_h, touch.get("panel_offset", (0, 0)))
        self.layers = [Layer(d, i, spec_dir, seed) for i, d in enumerate(touch["layers"])]
        self.layers = [ly for ly in self.layers if ly.enabled]
        self.lead = float(touch.get("lead", 0.1))
        self.events = self._events()
        end = 0.0
        for ly in self.layers:
            if ly.kind == "particles":
                last = max([e[0] for e in self.events if e[1] is ly] or [0])
                end = max(end, last + ly.lifetime[1])
            elif ly.kind == "trail":
                end = max(end, float(ly.d.get("EmitUntil", ly.d.get("EmitAt", 0) + 0.3)) + ly.lifetime[1])
            else:
                end = max(end, float(ly.d.get("EmitAt", 0)) + ly.lifetime[1])
        dur = touch.get("duration")
        self.end = float(dur) if dur else end + float(touch.get("tail", 0.12))
        self.k0 = -int(round(self.lead * SIM_HZ))
        self.k1 = int(math.ceil(self.end * SIM_HZ))

    # -- ball
    def ball_pos(self, t: float):
        if t < 0:
            return self.contact + self.v_in * self.ball_speed_in * t
        return self.contact + self.v_out * self.ball_speed * t + np.array([0, -0.5 * self.gravity * t * t, 0])

    def ball_vel(self, t: float):
        if t < 0:
            return self.v_in * self.ball_speed_in
        return self.v_out * self.ball_speed + np.array([0, -self.gravity * t, 0])

    # -- anchors and directions
    def direction(self, v):
        if v is None or v == "v_out":
            return self.v_out
        if isinstance(v, str):
            if v == "-v_out":
                return -self.v_out
            if v == "v_in":
                return self.v_in
            if v == "-v_in":
                return -self.v_in
            if v in AXES:
                return np.asarray(AXES[v], dtype=np.float64)
            raise SpecError(f"direction {v!r}: use v_out, -v_out, v_in, -v_in, +X/-X/+Y/-Y/+Z/-Z or [x, y, z]")
        return unit(v)

    def anchor(self, a, t: float, offset=None):
        if a is None or a == "contact":
            p = self.contact.copy()
        elif a == "floor":
            p = np.array([self.contact[0], self.floor_y or 0.0, self.contact[2]])
        elif a == "ball":
            p = self.ball_pos(t)
        elif isinstance(a, (list, tuple)):
            p = self.contact + np.asarray(a, dtype=np.float64)
        else:
            raise SpecError(f"Anchor {a!r}: use contact, floor, ball or [x, y, z] (relative to the contact)")
        if offset is None:
            return p
        if isinstance(offset, dict):
            return p + self.direction(offset.get("along", "-v_out")) * float(offset.get("studs", 0))
        return p + np.asarray(offset, dtype=np.float64)

    # -- emission
    def _events(self):
        ev = []
        for ly in self.layers:
            if ly.kind != "particles":
                continue
            d = ly.d
            if "Emit" in d:
                for e in d["Emit"]:
                    ev.append((float(e.get("t", 0)), ly, int(e.get("n", 1))))
            if d.get("Rate"):
                r = float(d["Rate"])
                t0 = float(d.get("RateFrom", d.get("EmitAt", 0)))
                t1 = float(d.get("RateUntil", t0 + 0.2))
                acc, k = 0.0, math.ceil(t0 * SIM_HZ - 1e-9)
                while k / SIM_HZ <= t1 + 1e-9:
                    acc += r / SIM_HZ
                    n = int(acc)
                    if n:
                        ev.append((k / SIM_HZ, ly, n))
                        acc -= n
                    k += 1
            if "Emit" not in d and not d.get("Rate"):
                ev.append((float(d.get("EmitAt", 0)), ly, int(d.get("Count", 1))))
        ev.sort(key=lambda e: e[0])
        return ev

    def spawn(self, ly: Layer, t: float) -> Particle:
        r = ly.rng
        p = Particle()
        p.layer, p.t0, p.age = ly, t, 0.0
        p.life = float(r.uniform(*ly.lifetime)) if ly.lifetime[1] > ly.lifetime[0] else ly.lifetime[0]
        pos = self.anchor(ly.d.get("Anchor"), t, ly.d.get("Offset"))
        if ly.spawn_radius > 0:
            v = r.normal(size=3)
            pos = pos + unit(v) * ly.spawn_radius * r.uniform() ** (1 / 3)
        if ly.spawn_box.any():
            pos = pos + ly.spawn_box * r.uniform(-1, 1, size=3)
        base = self.direction(ly.d.get("Direction", "v_out"))
        a = unit(np.cross(base, Y)) if abs(base @ Y) < 0.99 else np.array([1.0, 0, 0])
        b = np.cross(base, a)
        if ly.cone is not None:
            pol = math.radians(r.uniform(*ly.cone))
            az = r.uniform(0, 2 * math.pi)
            dirv = base * math.cos(pol) + (a * math.cos(az) + b * math.sin(az)) * math.sin(pol)
        else:
            ax = math.radians(r.uniform(-ly.spread[0], ly.spread[0])) if ly.spread[0] else 0.0
            ay = math.radians(r.uniform(-ly.spread[1], ly.spread[1])) if ly.spread[1] else 0.0
            dirv = unit(base * math.cos(ax) * math.cos(ay) + a * math.sin(ax) + b * math.sin(ay) * math.cos(ax))
        p.dir = unit(dirv)
        p.vel = p.dir * float(r.uniform(*ly.speed))
        p.pos = pos
        rot = float(r.uniform(*ly.rotation))
        if ly.rotation_frame == "v_out" and ly.orientation == "FacingCamera":
            # our game code sets Rotation from v_out's screen angle (FxMath.burstRotation); Rotation is clockwise +
            ang = self.cam.screen_angle(self.contact, self.v_out) + (180 if ly.axis_sign < 0 else 0)
            rot += -ang
        p.rot0 = rot
        p.rotspeed = float(r.uniform(*ly.rotspeed))
        p.rs = float(r.uniform(-1, 1))
        p.rt = float(r.uniform(-1, 1))
        p.cell = int(ly.cells[int(r.integers(len(ly.cells)))])
        p.fps = float(r.uniform(*ly.framerate))
        p.start = int(r.integers(ly.tex.n)) if ly.start_random else 0
        p.seed = int(r.integers(1 << 30))
        return p

    @staticmethod
    def cell_at(p: Particle) -> int:
        ly = p.layer
        n = ly.tex.n
        if n == 1:
            return 0
        if ly.mode == "OneShot":
            return min(int(p.age / p.life * n), n - 1)
        if ly.mode == "Random":
            if p.fps <= 0:
                return p.cell
            tick = int(p.age * p.fps)
            return int(ly.cells[np.random.default_rng(p.seed + tick).integers(len(ly.cells))])
        k = p.start + int(p.age * p.fps)
        if ly.mode == "Loop":
            return k % n
        period = max(2 * n - 2, 1)  # PingPong
        k %= period
        return k if k < n else period - k

    # -- simulation: yields (k, t, particles alive) at every 60 Hz frame
    def simulate(self):
        dt = 1 / (SIM_HZ * SUBSTEPS)
        live: list[Particle] = []
        ei = 0
        for k in range(self.k0, self.k1 + 1):
            for s in range(SUBSTEPS):
                tau = k / SIM_HZ + s * dt
                while ei < len(self.events) and self.events[ei][0] <= tau + 1e-9:
                    te, ly, n = self.events[ei]
                    live.extend(self.spawn(ly, te) for _ in range(n))
                    ei += 1
                if s == 0:
                    yield k, k / SIM_HZ, [p for p in live if p.age < p.life]
                for p in live:
                    ly = p.layer
                    p.vel = (p.vel + ly.accel * dt) * 2.0 ** (-ly.drag * dt)
                    p.pos = p.pos + p.vel * dt
                    p.age += dt
                live = [p for p in live if p.age < p.life]

    # -- geometry of one particle: centre, half-axes a (texture +x), b (texture up)
    def quad(self, p: Particle):
        ly = p.layer
        f = p.age / p.life
        size = float(eval_seq(ly.size, f, p.rs))
        if size <= 0:
            return None
        sx, sy = squash_scale(float(eval_seq(ly.squash, f)))
        cam = self.cam
        to_cam = unit(cam.pos - p.pos)
        vdir = unit(p.vel) if np.linalg.norm(p.vel) > 1e-6 else p.dir
        o = ly.orientation
        if o == "FacingCamera" or (o == "VelocityParallel" and abs(vdir @ to_cam) > 0.999):
            a0, b0 = cam.R, cam.U
        elif o == "FacingCameraWorldUp":
            a0 = unit(np.cross(Y, to_cam))
            b0 = Y.copy()
        elif o == "VelocityParallel":
            b0 = vdir
            a0 = unit(np.cross(b0, to_cam))
        else:  # VelocityPerpendicular: the quad lies in the plane whose normal is the velocity
            n = vdir
            a0 = np.zeros(3)
            if ly.rotation_frame == "v_out":  # cell +x along v_out projected into the plane
                a0 = self.v_out - n * (self.v_out @ n)
            if np.linalg.norm(a0) < 1e-3:  # default: cell up = world up where the plane allows it
                a0 = np.cross(Y, n) if abs(n @ Y) < 0.99 else np.array([1.0, 0, 0])
            a0 = unit(a0)
            b0 = np.cross(n, a0)
        th = math.radians(p.rot0 + p.rotspeed * p.age)
        c, s = math.cos(th), math.sin(th)
        a = (a0 * c - b0 * s) * (size * sx / 2)  # clockwise + on screen
        b = (a0 * s + b0 * c) * (size * sy / 2)
        return p.pos, a, b

    # -- rendering
    def render(self, t: float, parts: list[Particle]):
        """Returns (A, B, info): out = A + B * background (premultiplied over any plate)."""
        cam = self.cam
        H, W = cam.H, cam.W
        A = np.zeros((H, W, 3), np.float64)
        B = np.ones((H, W), np.float64)
        zbuf = np.full((H, W), np.inf)
        if self.floor_y is not None and cam.pos[1] > self.floor_y:
            d = cam.rays(0, 0, W, H)
            with np.errstate(divide="ignore", invalid="ignore"):
                s_floor = np.where(d[..., 1] < -1e-6, (self.floor_y - cam.pos[1]) / d[..., 1], np.inf)
            zbuf = s_floor
        if self.show_ball:
            self._draw_ball(t, A, B, zbuf)
        items = []
        info = {}
        for p in parts:
            q = self.quad(p)
            if q is None:
                continue
            depth = float((q[0] - cam.pos) @ cam.F) - p.layer.zoffset
            items.append((depth, "p", p, q))
            info.setdefault(p.layer.name, []).append(self.cell_at(p) + 1 if p.layer.tex.n > 1 else 0)
        for ly in self.layers:
            if ly.kind in ("trail", "beam"):
                strip = self._trail(ly, t) if ly.kind == "trail" else self._beam(ly, t)
                if strip is not None:
                    pts = strip[0]
                    depth = float(np.mean([(pp - cam.pos) @ cam.F for pp in pts])) - ly.zoffset
                    items.append((depth, "s", ly, strip))
                    info.setdefault(ly.name, []).append(-1)
        items.sort(key=lambda it: -it[0])
        for _, kind, obj, geo in items:
            if kind == "p":
                self._draw_particle(obj, geo, A, B, zbuf)
            else:
                self._draw_strip(obj, geo, A, B, zbuf)
        return A, B, info

    def _blend(self, A, B, ys, xs, rgb, alpha, le):
        k = alpha * (1 - le)
        A[ys, xs] = rgb * alpha[:, None] + A[ys, xs] * (1 - k)[:, None]
        B[ys, xs] = B[ys, xs] * (1 - k)

    def _draw_ball(self, t, A, B, zbuf):
        cam = self.cam
        c = self.ball_pos(t)
        pr = cam.project(c)
        if pr is None:
            return
        r = BALL_DIAMETER / 2
        rp = cam.f * r / pr[2] + 2
        x0, x1 = int(max(0, pr[0] - rp)), int(min(cam.W, pr[0] + rp + 1))
        y0, y1 = int(max(0, pr[1] - rp)), int(min(cam.H, pr[1] + rp + 1))
        if x0 >= x1 or y0 >= y1:
            return
        d = cam.rays(x0, y0, x1, y1)
        q = cam.pos - c
        aa = (d * d).sum(-1)
        bb = 2 * (d * q).sum(-1)
        cc = q @ q - r * r
        disc = bb * bb - 4 * aa * cc
        hit = disc >= 0
        s = np.where(hit, (-bb - np.sqrt(np.maximum(disc, 0))) / (2 * aa), np.inf)
        # anti-aliased coverage from the screen distance to the projected rim
        dist = np.hypot(cam.px[y0:y1, x0:x1] - pr[0], cam.py[y0:y1, x0:x1] - pr[1])
        cov = np.clip(cam.f * r / pr[2] - dist + 0.5, 0, 1)
        pts = cam.pos + d * np.where(hit, s, pr[2])[..., None]
        nrm = (pts - c) / r
        light = unit([-0.4, 0.8, 0.45])
        lam = np.clip((nrm * light).sum(-1), 0, 1)
        base = np.asarray(L.hex_rgb(BALL_COLOUR), np.float64) / 255
        col = base[None, None, :] * (0.62 + 0.42 * lam[..., None])
        col = np.clip(col, 0, 1)
        sub_z = zbuf[y0:y1, x0:x1]
        vis = (cov > 0) & (np.where(hit, s, pr[2]) < sub_z)
        cov = cov * vis
        A[y0:y1, x0:x1] = col * cov[..., None] + A[y0:y1, x0:x1] * (1 - cov[..., None])
        B[y0:y1, x0:x1] *= (1 - cov)
        zbuf[y0:y1, x0:x1] = np.where(vis & (cov > 0.5), np.where(hit, s, pr[2]), sub_z)

    def _draw_particle(self, p: Particle, geo, A, B, zbuf):
        cam = self.cam
        C, a, b = geo
        corners = [C + a + b, C - a + b, C - a - b, C + a - b]
        prs = [cam.project(k) for k in corners]
        if any(x is None for x in prs):
            return
        xs_ = [x[0] for x in prs]
        ys_ = [x[1] for x in prs]
        x0, x1 = int(max(0, math.floor(min(xs_)))), int(min(cam.W, math.ceil(max(xs_)) + 1))
        y0, y1 = int(max(0, math.floor(min(ys_)))), int(min(cam.H, math.ceil(max(ys_)) + 1))
        if x0 >= x1 or y0 >= y1:
            return
        d = cam.rays(x0, y0, x1, y1)
        n = np.cross(a, b)
        q = cam.pos - C
        nd = d @ n
        with np.errstate(divide="ignore", invalid="ignore"):
            s = -(q @ n) / nd
        X = cam.pos + d * s[..., None] - C
        u = (X @ a) / (a @ a)
        v = (X @ b) / (b @ b)
        inside = (np.abs(u) <= 1) & (np.abs(v) <= 1) & (s > 0) & np.isfinite(s)
        eff = s - p.layer.zoffset
        inside &= eff < zbuf[y0:y1, x0:x1]
        if not inside.any():
            return
        iy, ix = np.nonzero(inside)
        u, v = u[iy, ix], v[iy, ix]
        ly = p.layer
        cw, ch = ly.tex.cell_px
        la = math.hypot(prs[0][0] - prs[1][0], prs[0][1] - prs[1][1])
        lb = math.hypot(prs[1][0] - prs[2][0], prs[1][1] - prs[2][1])
        rho = math.sqrt(max(cw / max(la, 1e-3), 1e-6) * max(ch / max(lb, 1e-3), 1e-6))
        level = int(math.floor(math.log2(rho) + 0.5)) if rho > 1 else 0
        texel = sample(ly.tex.cells[self.cell_at(p)], level, (u + 1) / 2 * cw, (1 - v) / 2 * ch)
        f = p.age / p.life
        tint = eval_col(ly.color, f)
        tr = float(np.clip(eval_seq(ly.transparency, f, p.rt), 0, 1))
        alpha = texel[:, 3] * (1 - tr)
        rgb = texel[:, :3] * tint[None, :]
        self._blend(A, B, iy + y0, ix + x0, rgb, alpha, ly.light_emission)

    def _trail(self, ly: Layer, t: float):
        d = ly.d
        t0 = float(d.get("EmitAt", 0))
        t1 = float(d.get("EmitUntil", t0 + 0.3))
        life = ly.lifetime[0]
        if t < t0:
            return None
        times = [k / SIM_HZ for k in range(math.ceil(t0 * SIM_HZ - 1e-9), int(math.floor(t * SIM_HZ + 1e-9)) + 1)]
        times = [x for x in times if x <= t1 + 1e-9 and t - x <= life + 1e-9]
        if t <= t1 and (not times or times[-1] < t - 1e-9):
            times.append(t)
        if len(times) < 2:
            return None
        times = times[::-1]  # newest first
        off = d.get("Offset")
        pts = [self.anchor("ball", x, off) for x in times]
        ages = np.array([t - x for x in times])
        frac = np.clip(ages / life, 0, 1)
        widths = float(d.get("Width", 0.5)) * eval_seq(ly.width_scale, frac)
        if ly.tex_mode == "Wrap":
            seg = np.concatenate([[0], np.cumsum([np.linalg.norm(pts[i + 1] - pts[i]) for i in range(len(pts) - 1)])])
            u = seg / max(ly.tex_length, 1e-6)
        elif ly.tex_mode == "Static":
            u = np.array([self.ball_speed * x for x in times]) / max(ly.tex_length, 1e-6)
        else:
            u = frac
        if ly.tex_flip:
            u = 1 - u if ly.tex_mode == "Stretch" else -u
        return pts, widths, u, frac

    def _beam(self, ly: Layer, t: float):
        d = ly.d
        t0 = float(d.get("EmitAt", 0))
        if t < t0 or t > t0 + ly.lifetime[0]:
            return None
        a0 = self.anchor(d.get("A0", "contact"), t)
        a1 = self.anchor(d.get("A1", "ball"), t)
        n = int(d.get("Segments", 10))
        frac = np.linspace(0, 1, n + 1)
        pts = [a0 + (a1 - a0) * f for f in frac]
        widths = float(d.get("Width0", 0.5)) + (float(d.get("Width1", 0.5)) - float(d.get("Width0", 0.5))) * frac
        scroll = -float(d.get("TextureSpeed", 1)) * (t - t0)
        if ly.tex_mode == "Wrap":
            u = frac * np.linalg.norm(a1 - a0) / max(ly.tex_length, 1e-6) + scroll
        else:
            u = frac * ly.tex_length + scroll
        return pts, widths, u, frac

    def _draw_strip(self, ly: Layer, geo, A, B, zbuf):
        cam = self.cam
        pts, widths, u, frac = geo
        n = len(pts)
        sides = []
        for i in range(n):
            tan = unit(pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)])
            view = unit(cam.pos - pts[i])
            sd = unit(np.cross(tan, view)) if ly.face_camera else unit(np.cross(tan, Y))
            sides.append(sd)
        left = [pts[i] + sides[i] * widths[i] / 2 for i in range(n)]
        right = [pts[i] - sides[i] * widths[i] / 2 for i in range(n)]
        tw, th = ly.tex.cell_px
        levels = ly.tex.cells[0]
        for i in range(n - 1):
            pr = cam.project(pts[i])
            wpx = cam.f * max(widths[i], widths[i + 1]) / pr[2] if pr else 1.0
            rho = th / max(wpx, 1e-3)
            level = int(math.floor(math.log2(rho) + 0.5)) if rho > 1 else 0
            quad = [(left[i], u[i], 0.0, frac[i]), (left[i + 1], u[i + 1], 0.0, frac[i + 1]),
                    (right[i + 1], u[i + 1], 1.0, frac[i + 1]), (right[i], u[i], 1.0, frac[i])]
            for tri, strict in (((0, 1, 2), False), ((0, 2, 3), True)):
                self._raster_tri(ly, [quad[j] for j in tri], strict, A, B, zbuf, levels, tw, th, level)

    def _raster_tri(self, ly, verts, strict, A, B, zbuf, levels, tw, th, level):
        cam = self.cam
        prs = [cam.project(v[0]) for v in verts]
        if any(x is None for x in prs):
            return
        xs_ = [p[0] for p in prs]
        ys_ = [p[1] for p in prs]
        x0, x1 = int(max(0, math.floor(min(xs_)))), int(min(cam.W, math.ceil(max(xs_)) + 1))
        y0, y1 = int(max(0, math.floor(min(ys_)))), int(min(cam.H, math.ceil(max(ys_)) + 1))
        if x0 >= x1 or y0 >= y1:
            return
        px = cam.px[y0:y1, x0:x1]
        py = cam.py[y0:y1, x0:x1]
        (ax, ay, aw), (bx, by, bw), (cx, cy, cw) = prs
        area = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
        if abs(area) < 1e-9:
            return
        l0 = ((bx - px) * (cy - py) - (by - py) * (cx - px)) / area
        l1 = ((cx - px) * (ay - py) - (cy - py) * (ax - px)) / area
        l2 = 1 - l0 - l1
        inside = (l0 >= 0) & (l1 >= 0) & ((l2 > 0) if strict else (l2 >= 0))
        if not inside.any():
            return
        iy, ix = np.nonzero(inside)
        b0, b1, b2 = l0[iy, ix] / aw, l1[iy, ix] / bw, l2[iy, ix] / cw
        iw = b0 + b1 + b2
        depth = 1 / iw
        attr = [(b0 * verts[0][j] + b1 * verts[1][j] + b2 * verts[2][j]) / iw for j in (1, 2, 3)]
        uu, vv, ff = attr
        ok = depth - ly.zoffset < zbuf[iy + y0, ix + x0]
        if not ok.any():
            return
        iy, ix, uu, vv, ff = iy[ok], ix[ok], uu[ok], vv[ok], ff[ok]
        texel = sample(levels, level, (uu % 1.0) * tw, vv * th, wrap_x=True)
        tint = eval_col(ly.color, ff)
        tr = np.clip(eval_seq(ly.transparency, ff), 0, 1)
        alpha = texel[:, 3] * (1 - tr)
        self._blend(A, B, iy + y0, ix + x0, texel[:, :3] * tint, alpha, ly.light_emission)


# ------------------------------------------------------------------ plates and layout

def plates(W: int, H: int) -> dict:
    """Our sky and wood-floor plates from sheetlib's 7 measured colours (float 0..1)."""
    bg = {k: np.asarray(L.hex_rgb(v), np.float64) / 255 for k, v in L.BACKGROUNDS.items()}
    t = np.linspace(0, 1, H)[:, None, None]
    sky = np.where(t < 0.5, bg["sky top"] + (bg["sky mid"] - bg["sky top"]) * (t / 0.5),
                   bg["sky mid"] + (bg["sky horizon"] - bg["sky mid"]) * ((t - 0.5) / 0.5))
    sky = np.broadcast_to(sky, (H, W, 3)).copy()
    floor = np.broadcast_to(bg["wood far"] + (bg["wood near"] - bg["wood far"]) * t, (H, W, 3)).copy()
    rng = np.random.default_rng(7)
    y = 0
    while y < H:  # plank seams, perspective-ish spacing
        floor[y:y + 1] *= 0.88
        y += int(18 + 30 * y / H + rng.integers(0, 6))
    for x in range(0, W, 97):
        floor[:, x:x + 1] *= 0.94
    lx = int(W * 0.7)
    floor[:, lx:lx + 7] = bg["court line"]
    floor[:, int(W * 0.9):] = bg["out floor"]
    return {"sky": sky, "floor": floor}


def compose(A, B, plate):
    return np.clip(A + B[..., None] * plate, 0, 1)


def to_u8(img):
    return (img * 255 + 0.5).astype(np.uint8)


def info_text(info: dict, layers) -> str:
    parts = []
    for ly in layers:
        cells = info.get(ly.name)
        if not cells:
            continue
        if ly.kind != "particles":
            parts.append(f"{ly.name} on")
        elif ly.tex.n == 1:
            parts.append(f"{ly.name} x{len(cells)}")
        elif len(cells) == 1:
            parts.append(f"{ly.name} c{cells[0]}/{ly.tex.n}")
        else:
            parts.append(f"{ly.name} x{len(cells)} c{','.join(str(c) for c in sorted(set(cells)))}")
    return "  ".join(parts) or "(no particles)"


GAP = 4
HEAD = 44
FOOT = 22


def frame_image(scene: Scene, title: str, mode: str, k: int, renders: dict, pl: dict) -> Image.Image:
    """2x2 panels: rows sky / floor, columns 60 fps / 30 fps client."""
    W, H = scene.cam.W, scene.cam.H
    out = Image.new("RGB", (2 * W + 3 * GAP, HEAD + 2 * H + 3 * GAP + FOOT), (20, 22, 28))
    d = ImageDraw.Draw(out)
    k30 = 2 * math.floor(k / 2)
    t = k / SIM_HZ
    for row, plate in enumerate(("sky", "floor")):
        for col, kk in enumerate((k, k30)):
            A, B, _ = renders[kk]
            img = Image.fromarray(to_u8(compose(A, B, pl[plate])))
            ox, oy = GAP + col * (W + GAP), HEAD + GAP + row * (H + GAP)
            out.paste(img, (ox, oy))
            lab = f"{plate} | {'60 fps client' if col == 0 else '30 fps client (every other frame)'}"
            if col == 1 and kk != k:
                lab += "  [held]"
            tb = d.textbbox((0, 0), lab, font=L.font(13))
            d.rectangle([ox, oy, ox + tb[2] + 8, oy + tb[3] + 6], fill=(0, 0, 0))
            d.text((ox + 4, oy + 2), lab, fill=(240, 240, 240), font=L.font(13))
    pps = scene.cam.px_per_stud()
    d.text((GAP, 4), f"{title}   [{mode}]", fill=(255, 255, 255), font=L.font(16))
    d.text((GAP, 24), f"t = {t * 1000:+6.1f} ms   frame {k:+d} @60 Hz   " + info_text(renders[k][2], scene.layers),
           fill=(200, 220, 255), font=L.font(13))
    fy = HEAD + 2 * H + 3 * GAP + 3
    bar = int(round(pps))
    d.rectangle([GAP, fy + 5, GAP + bar, fy + 10], fill=(255, 255, 255))
    c = scene.cam
    d.text((GAP + bar + 8, fy), f"1 stud = {pps:.0f} px at 1080p | camera {c.distance:g} studs, FOV {c.fov:g}, "
                                f"pitch {math.degrees(c.pitch):.0f}, yaw {math.degrees(c.yaw):.0f} | ball 1.875 studs "
                                f"@ {scene.ball_speed:g} studs/s", fill=(190, 190, 190), font=L.font(12))
    return out


def strip_image(scene: Scene, title: str, renders: dict, pl: dict, cols=8, scale=0.5) -> Image.Image:
    W, H = int(scene.cam.W * scale), int(scene.cam.H * scale)
    ks = sorted(renders)
    rows = math.ceil(len(ks) / cols)
    lab_h = 30
    tw, th = W, 2 * H + lab_h
    out = Image.new("RGB", (cols * (tw + GAP) + GAP, 30 + rows * (th + GAP) + GAP), (20, 22, 28))
    d = ImageDraw.Draw(out)
    d.text((GAP, 6), f"{title}: every 1/60 s frame (top sky, bottom floor; 1:{int(1 / scale)} of 1080p px). "
                     "'30fps: drop' = a 30 fps client never shows this frame.", fill=(255, 255, 255), font=L.font(15))
    for i, k in enumerate(ks):
        r, c = divmod(i, cols)
        ox, oy = GAP + c * (tw + GAP), 30 + GAP + r * (th + GAP)
        A, B, info = renders[k]
        for j, plate in enumerate(("sky", "floor")):
            img = Image.fromarray(to_u8(compose(A, B, pl[plate]))).resize((W, H), Image.LANCZOS)
            out.paste(img, (ox, oy + lab_h + j * H))
        drop = (k % 2) != 0
        d.text((ox + 2, oy), f"f{k:+d}  {k / SIM_HZ * 1000:+.0f} ms" + ("   30fps: drop" if drop else ""),
               fill=(255, 170, 120) if drop else (255, 255, 255), font=L.font(12))
        d.text((ox + 2, oy + 15), info_text(info, scene.layers)[:70], fill=(190, 210, 255), font=L.font(10))
    return out


def save_gif(frames, path, durations_ms, max_bytes=3_000_000):
    """Adaptive-palette GIF; shrinks colours, then size, until it fits max_bytes. Returns the scale used."""
    for colors, scale in ((255, 1.0), (128, 1.0), (64, 1.0), (64, 0.8), (48, 0.7), (32, 0.6)):
        ims = frames if scale == 1.0 else [f.resize((int(f.width * scale), int(f.height * scale)), Image.LANCZOS)
                                           for f in frames]
        # undithered (dithering triples the size); the ball's shading bands a little, the particles do not
        q = [im.quantize(colors=colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE) for im in ims]
        q[0].save(path, save_all=True, append_images=q[1:], duration=durations_ms, loop=0, optimize=True,
                  disposal=1)
        if os.path.getsize(path) <= max_bytes:
            return scale
    return scale


def save_mp4(frames, path, fps=SIM_HZ, repeat=1, hold=1):
    if not shutil.which("ffmpeg"):
        print("  (no ffmpeg: skipped", path, ")")
        return False
    w, h = frames[0].size
    w2, h2 = w // 2 * 2, h // 2 * 2
    cmd = ["ffmpeg", "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{w2}x{h2}", "-r",
           str(fps), "-i", "-", "-c:v", "libx264", "-preset", "slow", "-crf", "24", "-pix_fmt", "yuv420p",
           "-movflags", "+faststart", path]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    for _ in range(repeat):
        for f in frames:
            buf = np.asarray(f)[:h2, :w2].tobytes()
            for _ in range(hold):
                proc.stdin.write(buf)
    proc.stdin.close()
    return proc.wait() == 0


def render_touch(name: str, touch: dict, spec_dir: str, out_dir: str, panel=(600, 380), seed=1, mp4=True,
                 quiet=False) -> dict:
    scene = Scene(touch, spec_dir, panel[0], panel[1], seed)
    renders = {}
    for k, t, parts in scene.simulate():
        renders[k] = scene.render(t, parts)
    pl = plates(scene.cam.W, scene.cam.H)
    title = scene.title or name
    os.makedirs(out_dir, exist_ok=True)
    ks = sorted(renders)
    rt = [frame_image(scene, title, "real time: GIF plays the 60 Hz frames at 50 fps = 0.83x; the MP4 is exact", k,
                      renders, pl) for k in ks]
    slow = [frame_image(scene, title, "4x slow motion: each 60 Hz frame held 66.7 ms", k, renders, pl) for k in ks]
    res = {"frames": len(ks), "files": []}
    p = os.path.join(out_dir, f"{name}.gif")
    sc = save_gif(rt, p, [20] * len(rt))
    res["files"].append((p, sc))
    p = os.path.join(out_dir, f"{name}_slow4x.gif")
    sc = save_gif(slow, p, [70 if i % 3 != 2 else 60 for i in range(len(slow))])  # 7+7+6 cs = 3 frames / 0.2 s
    res["files"].append((p, sc))
    if mp4:
        p = os.path.join(out_dir, f"{name}.mp4")
        if save_mp4(rt, p, repeat=3):
            res["files"].append((p, 1.0))
        p = os.path.join(out_dir, f"{name}_slow4x.mp4")
        if save_mp4(slow, p, hold=4):
            res["files"].append((p, 1.0))
    p = os.path.join(out_dir, f"{name}_strip.jpg")
    strip_image(scene, title, renders, pl).save(p, quality=86)
    res["files"].append((p, 1.0))
    if not quiet:
        print(f"{name}: {len(ks)} frames ({ks[0]:+d}..{ks[-1]:+d} @60 Hz), {scene.cam.px_per_stud():.0f} px/stud")
        for f, sc in res["files"]:
            note = "" if sc == 1.0 else f"  (scaled {sc:g} to fit 3 MB)"
            print(f"  {f}  {os.path.getsize(f) / 1e6:.2f} MB{note}")
    return res


def template(sheet: str, layout: str, lifetime: float, size: float) -> dict:
    cols, rows = L.parse_layout(layout)
    lay = "None" if cols * rows == 1 else f"Grid{cols}x{rows}"
    return {
        "schema": SCHEMA,
        "touches": {
            os.path.splitext(os.path.basename(sheet))[0]: {
                "title": os.path.basename(sheet),
                "contact": [0, 6, 0], "v_out": [1, -0.3, 0], "ball_speed": 80,
                "camera": {"distance": 16, "yaw": 0, "pitch": 12, "fov": 70},
                "layers": [{
                    "Name": "main", "Texture": os.path.basename(sheet), "FlipbookLayout": lay,
                    "FlipbookMode": "OneShot", "Lifetime": [lifetime, lifetime], "EmitAt": 0, "Count": 1,
                    "Size": [[0, size], [1, size]], "Transparency": [[0, 0], [0.7, 0], [1, 0.4]],
                    "Color": "#FFFFFF", "LightEmission": 0, "ZOffset": -1, "Orientation": "FacingCamera",
                    "Rotation": [0, 0], "RotSpeed": [0, 0], "Speed": [0, 0],
                    "Offset": {"along": "-v_out", "studs": 0.3},
                }],
            }
        },
    }


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("spec", nargs="?", help="motion spec JSON")
    ap.add_argument("--touch", action="append", help="only these touches (repeatable)")
    ap.add_argument("--out", help="output folder (default <spec dir>/motion)")
    ap.add_argument("--panel", default="600x380", help="panel size in 1080p pixels, WxH")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--no-mp4", action="store_true")
    ap.add_argument("--template", metavar="SHEET", help="print a starter <sheet>.motion.json for SHEET and exit")
    ap.add_argument("--layout", default="4x4")
    ap.add_argument("--lifetime", type=float, default=0.22)
    ap.add_argument("--size", type=float, default=4.0)
    a = ap.parse_args(argv)
    if a.template:
        print(json.dumps(template(a.template, a.layout, a.lifetime, a.size), indent=1))
        return 0
    if not a.spec:
        ap.error("give a spec (or --template SHEET)")
    try:
        spec = load_spec(a.spec)
        pw, ph = (int(x) for x in a.panel.lower().split("x"))
        out = a.out or os.path.join(spec["dir"], "motion")
        names = a.touch or list(spec["touches"])
        for n in names:
            if n not in spec["touches"]:
                raise SpecError(f"no touch {n!r} in {a.spec} (have: {', '.join(spec['touches'])})")
            render_touch(n, spec["touches"][n], spec["dir"], out, (pw, ph), a.seed, not a.no_mp4)
    except (SpecError, OSError, json.JSONDecodeError) as e:
        print(f"ERROR {e}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
