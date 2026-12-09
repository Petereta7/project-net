#!/usr/bin/env python3
"""One-time step: cut the trimmed mono layers pass 2 uses out of the CC0 source files, into pass2/sources/.

  python3 extract_sources.py LIBRARY_ROOT [--only-used]

LIBRARY_ROOT holds `kenney/*.ogg` (Kenney packs, CC0) and `freesound/originals/*` (freesound.org CC0 uploads).
Only the layers listed in TABLE are cut; with --only-used, only those a recipe in recipes.py references (and any
other .wav in sources/ is deleted), so the repo carries the trimmed layers actually used and never a library.
Each layer: mono, 48 kHz, starts 1 ms before the foot of its main transient, 0.5 ms
fade-in, 12 ms fade-out, peak -3 dBFS, 16-bit. sources/sources.json records file, window, onset, gain, sha256.
The build (build.py) reads only pass2/sources/, so it needs no library."""
import hashlib
import json
import os
import sys

import numpy as np

from p2common import C, SR, SRC_DIR, envelope, fade_in, fade_out

K = "kenney"
F = "freesound/originals"
CC0 = "https://creativecommons.org/publicdomain/zero/1.0/"
PACKS = {"impact": ("Impact Sounds", "https://kenney.nl/assets/impact-sounds"),
         "rpg": ("RPG Audio", "https://kenney.nl/assets/rpg-audio"),
         "interface": ("Interface Sounds", "https://kenney.nl/assets/interface-sounds"),
         "ui": ("UI Audio", "https://kenney.nl/assets/ui-audio")}
# freesound id -> (title, author)
FS = {770176: ('"Kamen Rider" style smack punch impact', "G40X"), 344409: ("Three Flesh Impacts.wav", "jawbutch"),
      646661: ("Landing On The Ground [1]", "SoundDesignForYou"), 646662: ("Landing On The Ground [7]", "SoundDesignForYou"),
      519262: ("Fall Impacts", "SeanPorio"), 395357: ("Hand 1", "ihitokage"),
      395025: ("Body Hitting StageProcessed.wav", "genel"), 735421: ("BF_slide the wall", "maatre"),
      494790: ("Jacket/Cloth Rustle 2", "brandondelehoy"), 494791: ("Jacket/Cloth Rustle 1", "brandondelehoy"),
      494795: ("Jacket/Cloth Rustle 5", "brandondelehoy"), 572459: ("jump_land.wav", "nhill2003"),
      263595: ("swoosh.wav", "PorkMuncher"), 733890: ("Whoosh 03", "velcronator"),
      393811: ("Swish Single 4", "deleted_user_6479820"), 475132: ("FX - Swoosh - Light", "bolkmar")}


def k(name, dur=0.30):
    return (f"{K}/{name}.ogg", 0.0, dur)


def f(fid, ext, start, dur):
    return (f"{F}/fs{fid}.{ext}", start, dur)


# key -> (library path, window start s, max length s)
TABLE = {}
for i in range(5):
    TABLE[f"k_grass{i}"] = k(f"impact_footstep_grass_00{i}", 0.17)
    TABLE[f"k_snow{i}"] = k(f"impact_footstep_snow_00{i}", 0.21)
    TABLE[f"k_punchm{i}"] = k(f"impact_impactPunch_medium_00{i}", 0.30)
    TABLE[f"k_punchh{i}"] = k(f"impact_impactPunch_heavy_00{i}", 0.40)
    TABLE[f"k_plank{i}"] = k(f"impact_impactPlank_medium_00{i}", 0.25)
for i in (0, 1, 3):
    TABLE[f"k_carpet{i}"] = k(f"impact_footstep_carpet_00{i}", 0.15 if i != 1 else 0.022)
for i in (0, 1, 3, 6, 7, 8, 9):
    TABLE[f"k_step{i}"] = k(f"rpg_footstep0{i}", 0.26)
TABLE.update({
    "k_leather1": k("rpg_handleSmallLeather", 0.30), "k_leather2": k("rpg_handleSmallLeather2", 0.30),
    "k_dropleather": k("rpg_dropLeather", 0.40),
    "k_cloth1": k("rpg_cloth1", 0.50), "k_cloth2": k("rpg_cloth2", 0.45), "k_cloth3": k("rpg_cloth3", 0.50),
    "k_cloth4": k("rpg_cloth4", 0.45), "k_belt1": k("rpg_beltHandle1", 0.30), "k_belt2": k("rpg_beltHandle2", 0.45),
    "k_tick1": k("interface_tick_001", 0.2), "k_tick2": k("interface_tick_002", 0.2), "k_tick4": k("interface_tick_004", 0.2),
    "k_uiclick1": k("ui_click1", 0.2), "k_uiclick3": k("ui_click3", 0.2),
    "k_select2": k("interface_select_002", 0.6), "k_select6": k("interface_select_006", 0.6),
    "k_error4": k("interface_error_004", 0.7), "k_error6": k("interface_error_006", 0.7), "k_error1": k("interface_error_001", 0.7),
    "f_smack": f(770176, "wav", 0.0, 0.25),
    "f_flesh1": f(344409, "wav", 0.90, 0.25), "f_flesh2": f(344409, "wav", 2.54, 0.25), "f_flesh3": f(344409, "wav", 4.12, 0.036),
    "f_land1": f(646661, "wav", 0.08, 0.075), "f_land1b": f(646661, "wav", 0.165, 0.13),
    "f_land7": f(646662, "wav", 0.14, 0.32), "f_land7b": f(646662, "wav", 0.185, 0.25),
    "f_fall1": f(519262, "wav", 0.13, 0.30), "f_fall2": f(519262, "wav", 1.48, 0.30), "f_fall3": f(519262, "wav", 2.74, 0.22),
    "f_hand": f(395357, "ogg", 0.10, 0.40), "f_stage1": f(395025, "wav", 0.0, 0.32),
    "f_slide1": f(735421, "wav", 0.53, 0.40),
    "f_rustle1": f(494791, "wav", 0.22, 0.40), "f_rustle2": f(494790, "wav", 0.20, 0.42), "f_rustle5": f(494795, "wav", 0.30, 0.42),
    "f_jumpland": f(572459, "wav", 0.03, 0.40),
    "f_swoosh1": f(263595, "wav", 0.0, 0.52), "f_swoosh2": f(263595, "wav", 0.53, 0.52),
    "f_swoosh3": f(263595, "wav", 1.06, 0.47), "f_swoosh4": f(263595, "wav", 1.54, 0.28),
    "f_whoosh03": f(733890, "wav", 0.0, 0.60), "f_swish": f(393811, "wav", 0.0, 0.21),
    "f_swooshlight": f(475132, "wav", 0.0, 0.73),
})
PEAK = {"k_belt1", "k_belt2"}
WHOOSH = {"f_swoosh1", "f_swoosh2", "f_swoosh3", "f_swoosh4", "f_whoosh03", "f_swish", "f_swooshlight"}


def provenance(path):
    base = os.path.basename(path)
    if path.startswith(K):
        pack, url = PACKS[base.split("_")[0]]
        return {"origin": "Kenney", "pack": pack, "original_id": base.split("_", 1)[1], "author": "Kenney (kenney.nl)",
                "url": url, "licence": "CC0-1.0", "licence_url": CC0}
    fid = int(base[2:].split(".")[0])
    title, author = FS[fid]
    return {"origin": "freesound.org", "original_id": fid, "title": title, "author": author,
            "url": f"https://freesound.org/people/{author}/sounds/{fid}/", "licence": "CC0-1.0", "licence_url": CC0}


def cut(lib, key):
    path, start, dur = TABLE[key]
    x, rate, _ = C.read_audio(os.path.join(lib, path))
    x = C.resample(C.to_mono(x), rate, SR)[:, 0]
    a = int(start * SR)
    w = x[a:a + int((dur + 0.08) * SR)]
    if key in PEAK:  # a late click inside handling noise: start 2 ms before the loudest 1 ms
        on = max(0, int(np.argmax(envelope(w, 1.0))) - int(0.002 * SR))
    elif key in WHOOSH:
        on = int(np.argmax(np.abs(w) > np.max(np.abs(w)) * 10 ** (-30 / 20)))
    else:  # the main transient: first 1 ms-envelope crossing of -14 dB re its max, walked back to its foot (<= 5 ms)
        env = envelope(w, 1.0)
        on = int(np.argmax(env > env.max() * 0.2))
        lim = max(0, on - int(0.005 * SR))
        while on > lim and env[on] > env.max() * 0.03:
            on -= 1
    s = max(0, on - int(0.001 * SR))
    y = w[s:s + int(dur * SR)].copy()
    y -= np.mean(y)
    y = fade_out(fade_in(y, 0.5), 12.0)
    g = 10 ** (-3 / 20) / (np.max(np.abs(y)) + 1e-12)
    y *= g
    out = os.path.join(SRC_DIR, key + ".wav")
    C.write_wav(out, y[:, None], SR, 16)
    meta = provenance(path)
    meta.update(file=f"sources/{key}.wav", library_path=path, cut_start_s=round((a + s) / SR, 4), cut_len_s=round(y.size / SR, 4),
                gain_db=round(20 * np.log10(g), 2), edits="mono, 48 kHz, trimmed to the onset, faded, peak -3 dBFS",
                sha256=hashlib.sha256(open(out, "rb").read()).hexdigest())
    return meta


def main():
    lib = sys.argv[1]
    keys = sorted(TABLE)
    if "--only-used" in sys.argv:
        import recipes
        used = recipes.used_sources()
        keys = sorted(used)
        for fn in os.listdir(SRC_DIR):
            if fn.endswith(".wav") and fn[:-4] not in used:
                os.remove(os.path.join(SRC_DIR, fn))
    os.makedirs(SRC_DIR, exist_ok=True)
    metas = {key: cut(lib, key) for key in keys}
    with open(os.path.join(SRC_DIR, "sources.json"), "w") as fh:
        json.dump(metas, fh, indent=1, sort_keys=True)
    print(f"{len(metas)} layers -> {SRC_DIR}")


if __name__ == "__main__":
    main()
