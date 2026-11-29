"""T-106 part 2: the pancake-dive comparison sheet.

python tools/dive_sheet.py OUT.svg [CAPTURES_DIR]
then render OUT.svg to PNG (headless Edge: msedge --headless --screenshot=OUT.png --window-size=2410,1150 file:///OUT.svg).

Top: the Architect's reference figure (docs/analysis/dive-pancake-reference-2026-11-28.png, stick figures from the
human's clip, side view, moving left). Middle: the live Studio rig at the same 8 phases, drawn the same way from
coord/coder/captures/t106-live-joints.txt (sagittal joints in studs, recorded by the T-106 part 2 Studio harness).
Bottom (when CAPTURES_DIR holds k1.jpg .. k7.jpg, 1920x868 Studio side captures at Lunge .. KickPeak): the captures,
cropped around the character and linked by file URI (so the SVG is a render input, not a file to commit).
Red = the reach arm / kick leg, blue = the support arm / step leg, grey = trunk, dot = head. Standard library only.
"""

import base64
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REF = os.path.join(ROOT, "docs", "analysis", "dive-pancake-reference-2026-11-28.png")
DATA = os.path.join(ROOT, "coord", "coder", "captures", "t106-live-joints.txt")

NAMES = ["Neck", "LS", "LE", "LW", "RS", "RE", "RW", "LH", "LK", "LA", "RH", "RK", "RA", "Head", "LT", "RT", "LP", "RP"]
LABELS = [
    ("0 ready", "t 0.00"),
    ("1 Lunge", "t 0.10"),
    ("2 PushOff", "t 0.17"),
    ("3 KickRise", "t 0.21"),
    ("4 Contact", "t 0.25"),
    ("5 Land", "t 0.32"),
    ("6 Slide", "t 0.39"),
    ("7 KickPeak", "t 0.45"),
]
RED, BLUE, GREY = "#d1495b", "#2e86ab", "#4d4d4d"
REF_W, REF_H = 2410, 454  # the reference PNG's size
COL_X = [155, 455, 760, 1060, 1360, 1660, 1960, 2260]  # the reference panels' centres
SCALE = 42  # px per stud
FLOOR_Y = 330  # floor line inside the live strip


def load():
    rows = []
    with open(DATA, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split()
            pts = {}
            for name, cell in zip(NAMES, parts[1:]):
                x, y = cell.split(",")
                pts[name] = (float(x), float(y))
            rows.append((parts[0], pts))
    return rows


def figure(cx, pts):
    # moving left like the reference: forward (+x) is drawn to the left; centre the hips on the column
    hx = (pts["LH"][0] + pts["RH"][0]) / 2

    def p(name):
        x, y = pts[name]
        return (cx - (x - hx) * SCALE, FLOOR_Y - y * SCALE)

    def line(names, colour, width=5):
        coords = " ".join("%.1f,%.1f" % p(n) for n in names)
        return '<polyline points="%s" fill="none" stroke="%s" stroke-width="%d" stroke-linecap="round" stroke-linejoin="round"/>' % (
            coords,
            colour,
            width,
        )

    hip = ((pts["LH"][0] + pts["RH"][0]) / 2, (pts["LH"][1] + pts["RH"][1]) / 2)
    pts = dict(pts)
    pts["HipMid"] = hip
    out = [
        line(["LH", "LK", "LA", "LT"], BLUE),
        line(["LS", "LE", "LW", "LP"], BLUE),
        line(["HipMid", "Neck", "Head"], GREY, 6),
        line(["RH", "RK", "RA", "RT"], RED),
        line(["RS", "RE", "RW", "RP"], RED),
    ]
    hx2, hy2 = p("Head")
    out.append('<circle cx="%.1f" cy="%.1f" r="9" fill="%s"/>' % (hx2, hy2, GREY))
    return "\n".join(out)


CROP = (690, 340, 480, 300)  # x, y, w, h of the character in a 1920x868 capture
CAP_W = 290


def captures(cdir, top):
    out = ['<text x="%d" y="%d" font-size="22" text-anchor="middle">Studio captures of the live rig (the harness dive at '
           "0.005x speed, side camera, hitbox visuals hidden), at the 7 game key times.</text>" % (REF_W // 2, top + 30)]
    cx0, cy0, cw, ch = CROP
    cap_h = int(CAP_W * ch / cw)
    for i in range(1, 8):
        path = os.path.join(cdir, "k%d.jpg" % i).replace("\\", "/")
        x = COL_X[i] - CAP_W // 2
        s = CAP_W / cw
        out.append(
            '<svg x="%d" y="%d" width="%d" height="%d" viewBox="%d %d %d %d"><image width="1920" height="868" '
            'xlink:href="file:///%s"/></svg>' % (x, top + 50, CAP_W, cap_h, cx0, cy0, cw, ch, path)
        )
        out.append('<text x="%d" y="%d" font-size="20" text-anchor="middle">%s</text>' % (COL_X[i], top + 50 + cap_h + 24, LABELS[i][0]))
    return out, 50 + cap_h + 40


def main():
    out_path = sys.argv[1]
    cdir = sys.argv[2] if len(sys.argv) > 2 else None
    with open(REF, "rb") as f:
        ref64 = base64.b64encode(f.read()).decode("ascii")
    live_h = 420
    extra, extra_h = captures(cdir, REF_H + live_h) if cdir else ([], 0)
    h = REF_H + live_h + extra_h
    svg = [
        '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="%d" height="%d" viewBox="0 0 %d %d" font-family="sans-serif">'
        % (REF_W, h, REF_W, h),
        '<rect width="100%" height="100%" fill="white"/>',
        '<image x="0" y="0" width="%d" height="%d" xlink:href="data:image/png;base64,%s"/>' % (REF_W, REF_H, ref64),
        '<g transform="translate(0,%d)">' % REF_H,
        '<text x="%d" y="34" font-size="22" text-anchor="middle">Live Studio rig (T-106 part 2): a real key-input dive at full speed, joints read at each '
        "game key time (same phases as above). Red = reach arm / kick leg, blue = support arm / step leg. Grey line = floor.</text>"
        % (REF_W // 2),
        '<line x1="20" y1="%d" x2="%d" y2="%d" stroke="#bbb" stroke-width="2"/>' % (FLOOR_Y, REF_W - 20, FLOOR_Y),
    ]
    for i, (name, pts) in enumerate(load()):
        cx = COL_X[i]
        svg.append('<text x="%d" y="90" font-size="22" text-anchor="middle">%s</text>' % (cx, LABELS[i][0]))
        svg.append('<text x="%d" y="116" font-size="22" text-anchor="middle">%s</text>' % (cx, LABELS[i][1]))
        svg.append(figure(cx, pts))
    svg.append("</g>")
    svg.extend(extra)
    svg.append("</svg>")
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(svg))
    print("wrote", out_path, "height", h)


if __name__ == "__main__":
    main()
