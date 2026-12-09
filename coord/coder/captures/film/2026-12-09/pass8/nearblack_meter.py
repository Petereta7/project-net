import sys, os, json, cv2, numpy as np
TH_DARK, TH_BASE = 50, 80
def nb(img, base):
    m = img.max(axis=2); b = base.max(axis=2)
    return float(((m < TH_DARK) & (b >= TH_BASE)).mean() * 100)
def take(d):
    man = json.load(open(os.path.join(d, "manifest.json")))
    plate = cv2.imread(os.path.join(d, "plate.png"))
    out = []
    for f in man["frames"]:
        im = cv2.imread(os.path.join(d, f["file"]))
        out.append((round(f["t_actual"], 3), round(nb(im, plate), 2)))
    return out
def clip(p):
    cap = cv2.VideoCapture(p); fps = cap.get(cv2.CAP_PROP_FPS); fr = []
    while True:
        ok, im = cap.read()
        if not ok: break
        fr.append(im)
    base = fr[0]
    vals = [round(nb(im, base), 2) for im in fr]
    pk = int(np.argmax(vals))
    step = max(1, round(fps / 15))
    return fps, len(fr), pk, vals[pk], [vals[i] for i in range(max(0, pk - 2*step), min(len(vals), pk + 6*step), step)]
for a in sys.argv[1:]:
    if a.endswith(".mp4"):
        print(os.path.basename(a), clip(a))
    else:
        print(os.path.basename(a), take(a))
