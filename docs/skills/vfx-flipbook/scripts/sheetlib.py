"""Shared helpers for make_sheet.py, check_sheet.py and emitter_spec.py.

Pure Python 3 + Pillow + numpy. Everything here is deterministic.
Numbers marked (rec) are recommendations; see references/texture_pipeline.md for sources.
"""
from __future__ import annotations

import math

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

SHEET = 1024  # Roblox flipbooks need a 1024x1024 texture (ParticleFlipbookTextureCompatible docs)

# Minimum transparent padding per cell side, by cells per row (rec; repo VFX_ART.md section 1).
MIN_PAD = {2: 16, 4: 12, 8: 8}
# What make_sheet uses by default: a margin of safety over MIN_PAD.
DEFAULT_PAD = {2: 24, 4: 16, 8: 10}
# Dark rim width in final pixels, by cells per row.
DEFAULT_RIM = {2: 5, 4: 3, 8: 2}

# Default palette (rec): pale blue body, white hot core, dark cobalt rim. With body L >= 0.75 and rim L <= 0.07 every
# background below gets >= 3:1 contrast from at least one of the two tones (references/colour_and_readability.md).
PALETTE = {"body": "#D9E9FF", "core": "#FFFFFF", "rim": "#1F3A93"}

# Backgrounds sampled from an in-game capture of our court (coord/coder/captures/t142-spike-100-side.jpg).
BACKGROUNDS = {
    "sky top": "#3292E9",
    "sky mid": "#6BBEEA",
    "sky horizon": "#C8DEE6",
    "wood near": "#B7966F",
    "wood far": "#D7CAAE",
    "court line": "#F9FCF8",
    "out floor": "#78787D",
}


# ---------------------------------------------------------------- colour

def hex_rgb(h: str) -> tuple[int, int, int]:
    h = h.strip().lstrip("#")
    if len(h) != 6:
        raise ValueError(f"colour must be #RRGGBB, got {h!r}")
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def _lin(c):
    c = np.asarray(c, dtype=np.float64) / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def rel_lum(rgb) -> np.ndarray:
    """WCAG relative luminance of 0..255 sRGB values (last axis = RGB)."""
    l = _lin(rgb)
    return 0.2126 * l[..., 0] + 0.7152 * l[..., 1] + 0.0722 * l[..., 2]


def contrast(a, b) -> float:
    la, lb = float(rel_lum(np.array(a))), float(rel_lum(np.array(b)))
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


# ---------------------------------------------------------------- layout

def parse_layout(s: str) -> tuple[int, int]:
    """'4x4' -> (cols, rows)."""
    try:
        c, r = s.lower().split("x")
        c, r = int(c), int(r)
    except Exception as e:  # noqa: BLE001
        raise ValueError(f"layout must look like 4x4, got {s!r}") from e
    if c < 1 or r < 1:
        raise ValueError("layout needs at least 1 column and 1 row")
    return c, r


def cell_boxes(size: int, cols: int, rows: int):
    """Row-major cell rectangles (x0, y0, x1, y1). Roblox's own 8x8 sample sheet plays row-major."""
    cw, ch = size // cols, size // rows
    for k in range(cols * rows):
        r, c = divmod(k, cols)
        yield k, (c * cw, r * ch, (c + 1) * cw, (r + 1) * ch)


# ---------------------------------------------------------------- noise and easing

def smoothstep(a: float, b: float, x: float) -> float:
    if b == a:
        return 1.0 if x >= b else 0.0
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)


def ease_out(u: float, p: float = 2.0) -> float:
    return 1 - (1 - min(max(u, 0.0), 1.0)) ** p


def fbm1(x: float, seed: int, octaves: int = 4) -> float:
    """Smooth 1-D noise in 0..1 (sum of seeded sines). Fewer octaves = smoother."""
    r = np.random.default_rng(seed)
    v, amp, f = 0.0, 0.5, 1.0
    for _ in range(octaves):
        v += amp * math.sin(x * f * 6.283 + r.uniform(0, 6.283))
        amp *= 0.5
        f *= 2.1
    return 0.5 + 0.5 * v


# ---------------------------------------------------------------- drawing

class Canvas:
    """A supersampled cell. Coordinates are normalised: (0, 0) is the centre of the safe area, +x right, +y UP,
    and radius 1 reaches the safe edge (inside padding + rim). Draw into `body` and `core` (L masks)."""

    def __init__(self, cell: int, pad: int, rim: int, ss: int = 4):
        self.cell, self.pad, self.rim, self.ss = cell, pad, rim, ss
        self.n = cell * ss
        safe = cell / 2 - pad - rim - 2  # 2 px for anti-aliasing
        self.scale = safe * ss
        self.body_img = Image.new("L", (self.n, self.n), 0)
        self.core_img = Image.new("L", (self.n, self.n), 0)
        self.body = ImageDraw.Draw(self.body_img)
        self.core = ImageDraw.Draw(self.core_img)

    def px(self, x: float, y: float) -> tuple[float, float]:
        return (self.n / 2 + x * self.scale, self.n / 2 - y * self.scale)

    def poly(self, layer: str, pts, fill: int = 255):
        if len(pts) >= 3:
            d = self.body if layer == "body" else self.core
            d.polygon([self.px(x, y) for x, y in pts], fill=fill)

    def disc(self, layer: str, x: float, y: float, r: float, fill: int = 255):
        d = self.body if layer == "body" else self.core
        cx, cy = self.px(x, y)
        rr = r * self.scale
        if rr > 0.5:
            d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=fill)

    def masks(self) -> tuple[np.ndarray, np.ndarray]:
        b = np.asarray(self.body_img.resize((self.cell, self.cell), Image.LANCZOS), dtype=np.float32) / 255
        c = np.asarray(self.core_img.resize((self.cell, self.cell), Image.LANCZOS), dtype=np.float32) / 255
        return b.clip(0, 1), c.clip(0, 1)


def ribbon(path, widths):
    """Polygon of a stroke: centre points `path` [(x, y)] and full widths `widths` (normalised units)."""
    pts = np.asarray(path, dtype=np.float64)
    w = np.asarray(widths, dtype=np.float64)
    if len(pts) < 2:
        return []
    d = np.gradient(pts, axis=0)
    ln = np.hypot(d[:, 0], d[:, 1])
    ln[ln == 0] = 1
    nrm = np.stack([-d[:, 1] / ln, d[:, 0] / ln], axis=1)
    left = pts + nrm * (w[:, None] / 2)
    right = pts - nrm * (w[:, None] / 2)
    return [tuple(p) for p in left] + [tuple(p) for p in right[::-1]]


def strip(path, widths, v0: float, v1: float):
    """A lengthwise strip of a ribbon between across-width fractions v0..v1 (0 = left edge, 1 = right edge)."""
    pts = np.asarray(path, dtype=np.float64)
    w = np.asarray(widths, dtype=np.float64)
    d = np.gradient(pts, axis=0)
    ln = np.hypot(d[:, 0], d[:, 1])
    ln[ln == 0] = 1
    nrm = np.stack([-d[:, 1] / ln, d[:, 0] / ln], axis=1)
    a = pts + nrm * (w[:, None] * (0.5 - v0))
    b = pts + nrm * (w[:, None] * (0.5 - v1))
    return [tuple(p) for p in a] + [tuple(p) for p in b[::-1]]


def arc_path(cx, cy, r, a0, a1, n=96, squash=1.0, t0=0.0, t1=1.0):
    """Points along an (optionally squashed) circular arc from angle a0 (t=0) to a1 (t=1), radians, for t in t0..t1."""
    out = []
    for i in range(n + 1):
        t = t0 + (t1 - t0) * i / n
        a = a0 + (a1 - a0) * t
        out.append((cx + r * math.cos(a), cy + squash * r * math.sin(a)))
    return out


def taper(t: float, head: float = 0.1, tail_pow: float = 0.7) -> float:
    """Width profile: rounded head at t=0, pointed tail at t=1 (VFX_ART recipe 1)."""
    t = min(max(t, 0.0), 1.0)
    return smoothstep(0, head, t) * (1 - t) ** tail_pow if head > 0 else (1 - t) ** tail_pow


def teardrop(cv: Canvas, layer: str, x, y, ang, length, width):
    """Teardrop pointing backwards from a round head at (x, y), travelling along angle `ang`."""
    n = 24
    path, ws = [], []
    for i in range(n + 1):
        t = i / n
        path.append((x - math.cos(ang) * length * t, y - math.sin(ang) * length * t))
        ws.append(width * smoothstep(0, 0.25, t) ** 0.5 * (1 - t) ** 0.9 + width * 0.25 * (1 - t) * (t < 0.25))
    cv.poly(layer, ribbon(path, ws))
    cv.disc(layer, x - math.cos(ang) * length * 0.12, y - math.sin(ang) * length * 0.12, width * 0.42)


# ---------------------------------------------------------------- compositing

def compose(body: np.ndarray, core: np.ndarray, pal: dict, rim_px: int, body_alpha: float = 1.0,
            rim_alpha: float = 1.0) -> tuple[np.ndarray, np.ndarray]:
    """Rim (dilated silhouette) under body under core. Returns straight-alpha rgb (H, W, 3) float 0..255 and a 0..1."""
    union = np.maximum(body, core)
    if rim_px > 0:
        u8 = Image.fromarray((union * 255).astype(np.uint8))
        rim = np.asarray(u8.filter(ImageFilter.MaxFilter(2 * rim_px + 1)), dtype=np.float32) / 255
        # soften the rim's outer edge by one pixel so it anti-aliases like the body
        rim = np.asarray(Image.fromarray((rim * 255).astype(np.uint8)).filter(ImageFilter.BoxBlur(0.6)),
                         dtype=np.float32) / 255
    else:
        rim = np.zeros_like(union)
    layers = [(hex_rgb(pal["rim"]), rim * rim_alpha), (hex_rgb(pal["body"]), body * body_alpha),
              (hex_rgb(pal["core"]), core)]
    C = np.zeros(body.shape + (3,), np.float32)
    A = np.zeros(body.shape, np.float32)
    for col, a in layers:
        C = np.asarray(col, np.float32) * a[..., None] + C * (1 - a[..., None])
        A = a + A * (1 - a)
    rgb = C / np.maximum(A[..., None], 1e-6)
    return rgb, A


def bleed(rgb: np.ndarray, a: np.ndarray) -> np.ndarray:
    """Pull-push colour bleed: every pixel with alpha 0 gets the colour of the nearest visible art.
    Works for any H, W (pads to a power of two internally)."""
    H, W = a.shape
    S = 1 << max(H - 1, W - 1, 1).bit_length()
    c = np.zeros((S, S, 3), np.float64)
    w = np.zeros((S, S), np.float64)
    c[:H, :W] = rgb
    w[:H, :W] = (a > 0).astype(np.float64)
    levels = [(c, w)]
    while c.shape[0] > 1:
        cw = (c * w[..., None]).reshape(c.shape[0] // 2, 2, c.shape[1] // 2, 2, 3).sum(axis=(1, 3))
        ws = w.reshape(w.shape[0] // 2, 2, w.shape[1] // 2, 2).sum(axis=(1, 3))
        c = cw / np.maximum(ws[..., None], 1e-9)
        w = np.minimum(ws, 1.0)
        levels.append((c, w))
    filled = levels[-1][0]
    for c_l, w_l in reversed(levels[:-1]):
        up = np.repeat(np.repeat(filled, 2, axis=0), 2, axis=1)
        filled = np.where(w_l[..., None] > 0, c_l, up)
    return filled[:H, :W]


def to_rgba8(rgb: np.ndarray, a: np.ndarray, hidden: str = "white") -> np.ndarray:
    """Quantise; set RGB under alpha==0 to white ('white') or to the nearest art colour ('bleed')."""
    a8 = np.rint(a * 255).clip(0, 255).astype(np.uint8)
    out = rgb.copy()
    zero = a8 == 0
    if hidden == "bleed":
        vis = np.where(zero, 0.0, a)
        out = np.where(zero[..., None], bleed(rgb, vis), out)
    else:
        out[zero] = 255
    return np.dstack([np.rint(out).clip(0, 255).astype(np.uint8), a8])


# ---------------------------------------------------------------- previews

def font(size: int):
    try:
        return ImageFont.load_default(size=size)
    except TypeError:  # Pillow < 10.1
        return ImageFont.load_default()


def background_tile(w: int, h: int) -> Image.Image:
    """Left half: our sky (top -> horizon). Right half: our court wood with a white line. For judging readability."""
    img = Image.new("RGB", (w, h))
    px = np.zeros((h, w, 3), np.float32)
    top, mid, hor = (np.array(hex_rgb(BACKGROUNDS[k]), np.float32) for k in ("sky top", "sky mid", "sky horizon"))
    for y in range(h):
        t = y / max(h - 1, 1)
        col = top + (mid - top) * (t / 0.5) if t < 0.5 else mid + (hor - mid) * ((t - 0.5) / 0.5)
        px[y, : w // 2] = col
    near, far = np.array(hex_rgb(BACKGROUNDS["wood near"]), np.float32), np.array(hex_rgb(BACKGROUNDS["wood far"]),
                                                                                   np.float32)
    for y in range(h):
        t = y / max(h - 1, 1)
        px[y, w // 2:] = far + (near - far) * t
    for yy in range(0, h, max(h // 8, 4)):
        px[yy:yy + 1, w // 2:] *= 0.9  # plank seams
    lx = w // 2 + int(w * 0.36)
    px[:, lx:lx + max(2, w // 64)] = np.array(hex_rgb(BACKGROUNDS["court line"]), np.float32)
    img = Image.fromarray(px.clip(0, 255).astype(np.uint8))
    return img


def preview(sheet: Image.Image, cols: int, rows: int, pad: int, labels=None, min_cell: int = 256,
            title: str = "") -> Image.Image:
    """Enlarged contact sheet: each cell over sky|court, padding box dashed, frame number (1-based) and hold label."""
    cw = SHEET // cols
    scale = max(1, math.ceil(min_cell / cw))
    pc = cw * scale
    gap = 6
    head = 28 if title else 0
    W, H = cols * pc + (cols + 1) * gap, rows * pc + (rows + 1) * gap + head
    out = Image.new("RGB", (W, H), (24, 26, 32))
    d = ImageDraw.Draw(out)
    f = font(max(14, pc // 14))
    if title:
        d.text((gap, 6), title, fill=(235, 235, 235), font=font(16))
    bg = background_tile(pc, pc)
    for k, (x0, y0, x1, y1) in cell_boxes(SHEET, cols, rows):
        r, c = divmod(k, cols)
        ox, oy = gap + c * (pc + gap), head + gap + r * (pc + gap)
        cell = sheet.crop((x0, y0, x1, y1)).resize((pc, pc), Image.NEAREST if scale > 1 else Image.BILINEAR)
        tile = bg.copy().convert("RGBA")
        tile.alpha_composite(cell)
        out.paste(tile.convert("RGB"), (ox, oy))
        p = pad * scale
        for i in range(ox + p, ox + pc - p, 8):  # dashed padding box
            d.line([(i, oy + p), (min(i + 4, ox + pc - p), oy + p)], fill=(255, 80, 80))
            d.line([(i, oy + pc - p), (min(i + 4, ox + pc - p), oy + pc - p)], fill=(255, 80, 80))
        for i in range(oy + p, oy + pc - p, 8):
            d.line([(ox + p, i), (ox + p, min(i + 4, oy + pc - p))], fill=(255, 80, 80))
            d.line([(ox + pc - p, i), (ox + pc - p, min(i + 4, oy + pc - p))], fill=(255, 80, 80))
        lab = str(k + 1) + (f"  {labels[k]}" if labels else "")
        tb = d.textbbox((0, 0), lab, font=f)
        d.rectangle([ox + 2, oy + 2, ox + 8 + tb[2], oy + 6 + tb[3]], fill=(0, 0, 0))
        d.text((ox + 5, oy + 3), lab, fill=(255, 255, 255), font=f)
    return out
