"""Run-leg smear, 2x2 flipbook (1024x1024, 512 px cells). Recipes from docs/research/library/VFX_ART.md.
Character runs toward screen-left; crescents wrap the hips/legs and open backward (to the right)."""
import math, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SS = 4                 # supersample
CELL = 512
PAD = 16
OUT = sys.argv[1] if len(sys.argv) > 1 else "run_smear_2x2.png"
rng = np.random.default_rng(7)

def smoothstep(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3 - 2 * t)

def fbm1(x, seed):
    r = np.random.default_rng(seed)
    v, amp, f = 0.0, 0.5, 1.0
    for _ in range(4):
        ph = r.uniform(0, 6.283)
        v += amp * math.sin(x * f * 6.283 + ph)
        amp *= 0.5; f *= 2.1
    return 0.5 + 0.5 * v

SQUASH = 0.42
def arc_point(c, r, a):
    return (c[0] + r * math.cos(a), c[1] - SQUASH * r * math.sin(a))

def stroke(draw, c, r, a0, a1, W, bristles, ragged, seed, tau=0.0, wmul=1.0, segs=1, push=0.0, gap=0.0):
    """Tapered crescent along a circular arc from head angle a0 to tail angle a1, split into bristles.
    tau erodes from the tail; segs>1 cuts it into teardrop pieces pushed `push` along the arc."""
    n = 140
    if segs > 1:
        bristles = 1
    for b in range(bristles):
        v0, v1 = b / bristles, (b + 1) / bristles
        vm = 0.5 * (v0 + v1)
        t_end = 1.0 - ragged * fbm1(vm * 7.3, seed + b) * (0.6 + 0.8 * fbm1(vm * 13.1, seed + 3 * b))
        if segs > 1:
            t_end = 0.92
        elif fbm1(vm * 3.0, seed + 99) < gap:      # missing bristle: only its head half is drawn
            t_end = min(t_end, 0.45)
        if segs == 1:
            t_end *= (1.0 - tau * (0.75 + 0.5 * fbm1(vm * 1.7, seed + 7)))
        if t_end <= 0.05:
            continue
        for s in range(segs):
            ts0 = t_end * s / segs
            ts1 = t_end * (s + 0.62 if segs > 1 else s + 1) / segs
            left, right = [], []
            for i in range(n + 1):
                tl = i / n
                t = ts0 + (ts1 - ts0) * tl
                w = W * wmul * smoothstep(0, 0.1, t) * (1 - t) ** 0.7
                if segs > 1:  # each piece is its own teardrop: round head, pointed tail
                    w = W * wmul * (1 - 0.5 * t) * smoothstep(0, 0.2, tl) * (1 - tl) ** 0.8 * 1.5
                a = a0 + (a1 - a0) * (t + push * (s + 1) / segs)
                rr_in = r + (v0 - 0.5) * w
                rr_out = r + (v1 - 0.5) * w
                left.append(arc_point(c, rr_in, a))
                right.append(arc_point(c, rr_out, a))
            poly = left + right[::-1]
            if len(poly) >= 3:
                if segs == 1 and bristles > 2:
                    # draw the head part solid, then the tail as broken dashes (dry brush)
                    cut = int(n * min(1.0, 0.55 / max(ts1, 1e-6)))
                    head = left[:cut + 1] + right[:cut + 1][::-1]
                    draw.polygon([(x * SS, y * SS) for x, y in head], fill=255)
                    i0 = cut
                    k = 0
                    while i0 < n:
                        L = max(4, int(n * (0.06 + 0.10 * fbm1(vm * 5 + k, seed + 17 * b))))
                        gap_n = max(2, int(n * 0.03 * (1 + 2 * fbm1(vm * 9 + k, seed + 5 * b))))
                        i1 = min(n, i0 + L)
                        seg = left[i0:i1 + 1] + right[i0:i1 + 1][::-1]
                        if len(seg) >= 3:
                            draw.polygon([(x * SS, y * SS) for x, y in seg], fill=255)
                        i0 = i1 + gap_n
                        k += 1
                else:
                    draw.polygon([(x * SS, y * SS) for x, y in poly], fill=255)

def speed_line(draw, p, length, W, angle, curve, seed, tau=0.0):
    n = 60
    t_end = 1.0 - tau * (0.7 + 0.6 * fbm1(0.3, seed))
    if t_end <= 0.05:
        return
    pts_l, pts_r = [], []
    for i in range(n + 1):
        t = t_end * i / n
        x = p[0] + math.cos(angle) * length * t
        y = p[1] - math.sin(angle) * length * t + curve * (t ** 2) * length
        w = W * smoothstep(0, 0.08, t) * (1 - t) ** 0.9
        nx, ny = math.sin(angle), math.cos(angle)
        pts_l.append((x + nx * w / 2, y + ny * w / 2))
        pts_r.append((x - nx * w / 2, y - ny * w / 2))
    draw.polygon([(x * SS, y * SS) for x, y in pts_l + pts_r[::-1]], fill=255)

def cell(frame):
    m = Image.new("L", (CELL * SS, CELL * SS), 0)
    d = ImageDraw.Draw(m)
    hip = (250, 235)
    tau = [0.0, 0.32, 0.55, 0.85][frame]
    wmul = [1.0, 0.8, 0.6, 0.35][frame]
    segs = [1, 1, 3, 4][frame]
    push = [0.0, 0.04, 0.08, 0.12][frame]
    # three crescents: head in front-below the hips (left), sweeping back over the legs, opening right
    arcs = [
        # centre, radius, head angle, tail angle (deg; 180 = front/left, 270 = in front of the body), width, bristles
        ((hip[0], hip[1] - 10), 170, 160, 385, 66, 8),   # hips: big wrap, head up-front, sweeps in front and round the back
        ((hip[0] + 20, hip[1] + 70), 140, 175, 360, 50, 7),  # knees
        ((hip[0] + 35, hip[1] + 150), 175, 190, 345, 30, 5),  # feet: low flat arc
        ((hip[0] - 10, hip[1] - 70), 120, 150, 250, 20, 3),   # small upper accent
    ]
    for k, (c, r, h, t, W, br) in enumerate(arcs):
        stroke(d, c, r, math.radians(h), math.radians(t), W, br, ragged=0.5, seed=11 * k + 3,
               tau=tau, wmul=wmul, segs=segs, push=push, gap=0.18)
    # drybrush lines behind the trailing leg (to the right), uneven, slight curve
    lines = [((330, 250), 140, 8), ((318, 285), 85, 5), ((345, 318), 55, 4), ((325, 342), 115, 6)]
    for k, (p, L, W) in enumerate(lines):
        speed_line(d, p, L * (1 - 0.15 * frame), W * wmul, math.radians(-4 + 3 * k), 0.06, seed=k + 40, tau=tau)
    if frame == 3:  # specks
        for k in range(7):
            x, y = 250 + rng.uniform(-90, 160), 250 + rng.uniform(-60, 150)
            rad = rng.uniform(2.5, 5)
            d.ellipse([(x - rad) * SS, (y - rad) * SS, (x + rad) * SS, (y + rad) * SS], fill=255)
    a = m.resize((CELL, CELL), Image.LANCZOS)
    # keep art inside the padding
    arr = np.array(a); arr[:PAD, :] = 0; arr[-PAD:, :] = 0; arr[:, :PAD] = 0; arr[:, -PAD:] = 0
    return Image.fromarray(arr)

def compose(alpha):
    """white body (#F2F6FF, leading edges #FFFFFF) over a #8FA6CC under-layer 3 px wider at alpha 0.5"""
    edge = alpha.filter(ImageFilter.MaxFilter(7))
    a = np.array(alpha).astype(np.float32) / 255
    e = np.array(edge).astype(np.float32) / 255 * 0.5
    out_a = a + e * (1 - a)
    body = np.array([0xF2, 0xF6, 0xFF], np.float32)
    under = np.array([0x8F, 0xA6, 0xCC], np.float32)
    rgb = (body * a[..., None] + under * (e * (1 - a))[..., None]) / np.maximum(out_a[..., None], 1e-6)
    rgb[out_a < 1e-3] = 255  # white RGB under transparent pixels (no dark mip fringes)
    img = np.dstack([rgb, out_a * 255]).clip(0, 255).astype(np.uint8)
    return Image.fromarray(img, "RGBA")

sheet = Image.new("RGBA", (1024, 1024), (255, 255, 255, 0))
for f in range(4):
    sheet.paste(compose(cell(f)), ((f % 2) * CELL, (f // 2) * CELL))
sheet.save(OUT)
print("saved", OUT)
