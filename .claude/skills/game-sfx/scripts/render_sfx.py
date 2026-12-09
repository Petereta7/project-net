#!/usr/bin/env python3
"""Render a layered one-shot from a JSON recipe: the whole sound as data, so one value can change and
the sound can be rendered, measured and compared again. Deterministic: same recipe + seed = same bytes.

  python3 render_sfx.py --example > spike_heavy.recipe.json      # a starter recipe to edit
  python3 render_sfx.py spike_heavy.recipe.json --out OUT/        # OUT/spike_heavy.wav + .ogg + .render.json
  python3 render_sfx.py R.json --out OUT/ --variations 4          # _v01 (as written) .. _v04 (jittered takes)
  python3 render_sfx.py R.json --out OUT/ --stems                 # + OUT/<name>_stems/ (layers and buses)
  python3 render_sfx.py R.json --out OUT/ --ab --reel             # _A punchier, _B bigger, + a level-matched reel
  python3 render_sfx.py R.json --out OUT/ --check                 # run check_sfx.py on what was written

Recipe (times in ms, measured from THE HIT = 0; a negative `at` is a lead-in before the hit):
  name, seed, variation {time_ms, gain_db, pitch_st, reseed}, buses {main, sub: {chain}}, master {...}, layers [...]
Layer:
  name, role (attack | body | sub | sweetener | tail), bus (main | sub; default: sub for role sub),
  source {"preset": <synth_sfx preset>, "params": {...}}  or  {"file": path, "start_ms", "dur_ms",
          "licence", "origin", "author"}   (paths are relative to the recipe file),
  at (ms), anchor ("onset": the measured attack lands on `at`; "peak": the loudest moment does;
  "start": the first sample does), gain_db (re the layer's own peak, see "normalize"), chain [ops],
  jitter (false locks a layer; or {time_ms, gain_db, pitch_st}), mute.
Chain ops: gain{db}  highpass/lowpass{freq, order}  shelf{type: low|high, freq, db}  peak{freq, db, q}
  transient{attack_db, sustain_db}  drive{db, mix}  bass_harmonics{below_hz, db}
  envelope{points: [[ms, db], ...]} or {attack_ms, hold_ms, decay_ms}  fade{in_ms, out_ms}  pitch{st}
  trim{start_ms, dur_ms}
Master: target_lufs (-18, momentary-max), tp_dbtp (-2), limit (false: impacts keep their transient),
  fade_in_ms (1), fade_out_ms (15), trim (true), chain [ops].
The output is mono 48 kHz (3D sounds are mono). The file's hit time is KNOWN, not detected: it is
written as pre_roll_ms in <name>.render.json, and roblox_delivery.py turns it into Config's PreRoll.
references/layering.md explains the roles, the stagger and each op.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import sys

import numpy as np
from scipy import signal

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sfx_common as C  # noqa: E402
import sfx_metrics as M  # noqa: E402
import synth_sfx as S  # noqa: E402

SR = 48000
ROLES = ("attack", "body", "sub", "sweetener", "tail")
ANCHORS = ("onset", "peak", "start")
# A/B auto-variants: one named difference each (references/listening_tests.md)
AB_VARIANTS = {
    "A": ("punchier: attack +2 dB, body -1 dB", {"attack": 2.0, "body": -1.0}),
    "B": ("bigger: body +1.5 dB, sub +1.5 dB", {"body": 1.5, "sub": 1.5}),
}

EXAMPLE = {
    "name": "spike_heavy",
    "seed": 7,
    "variation": {"time_ms": 3, "gain_db": 1.0, "pitch_st": 0.4, "reseed": True},
    "buses": {
        "main": {"chain": [{"op": "highpass", "freq": 70}]},
        "sub": {"chain": [{"op": "lowpass", "freq": 140, "order": 4}]},
    },
    # a gentle tanh on the master rounds the peak (crest 16 -> 13 dB), so the hit reaches -18 LUFS unlimited
    "master": {"target_lufs": -18, "tp_dbtp": -2, "limit": False, "fade_in_ms": 1, "fade_out_ms": 15,
               "chain": [{"op": "drive", "db": 6, "mix": 1.0}]},
    "layers": [
        {"name": "crack", "role": "attack", "at": 0, "anchor": "onset", "gain_db": -6,
         "source": {"preset": "impact", "params": {"pitch": 420, "hardness": 0.95, "decay_ms": 14, "slap": 1.0, "room": 0.0}},
         "chain": [{"op": "highpass", "freq": 900}, {"op": "transient", "attack_db": 4, "sustain_db": -3}]},
        {"name": "leather-body", "role": "body", "at": 12, "anchor": "onset", "gain_db": 0,
         "source": {"preset": "spike", "params": {"pitch": 170, "decay_ms": 45}},
         "chain": [{"op": "drive", "db": 9, "mix": 0.5}, {"op": "bass_harmonics", "below_hz": 260, "db": -4},
                   {"op": "peak", "freq": 2400, "db": 3, "q": 1.0}]},
        {"name": "thump", "role": "sub", "at": 8, "anchor": "onset", "gain_db": -8,
         "source": {"preset": "impact", "params": {"pitch": 75, "hardness": 0.2, "decay_ms": 70, "slap": 0.0, "room": 0.0}}},
        {"name": "air", "role": "sweetener", "at": 10, "anchor": "start", "gain_db": -14,
         "source": {"preset": "passby", "params": {"dur": 0.22}},
         "chain": [{"op": "highpass", "freq": 1500}]},
        {"name": "gym", "role": "tail", "at": 25, "anchor": "start", "gain_db": -20,
         "source": {"preset": "bounce", "params": {"room": 1.0, "decay_ms": 60}},
         "chain": [{"op": "highpass", "freq": 300}, {"op": "fade", "in_ms": 8, "out_ms": 60}]},
    ],
}


class RecipeError(ValueError):
    pass


# ============================================================================ chain ops
def _sos(x, sos):
    return signal.sosfilt(sos, x)


def _biquad(kind: str, f0: float, db: float, q: float) -> np.ndarray:
    """RBJ Audio EQ Cookbook biquads: 'peak', 'low' shelf, 'high' shelf."""
    A = 10 ** (db / 40.0)
    w = 2 * math.pi * min(f0, SR * 0.45) / SR
    cw, sw = math.cos(w), math.sin(w)
    alpha = sw / (2 * q)
    if kind == "peak":
        b = [1 + alpha * A, -2 * cw, 1 - alpha * A]
        a = [1 + alpha / A, -2 * cw, 1 - alpha / A]
    else:
        s = 2 * math.sqrt(A) * alpha
        if kind == "low":
            b = [A * ((A + 1) - (A - 1) * cw + s), 2 * A * ((A - 1) - (A + 1) * cw), A * ((A + 1) - (A - 1) * cw - s)]
            a = [(A + 1) + (A - 1) * cw + s, -2 * ((A - 1) + (A + 1) * cw), (A + 1) + (A - 1) * cw - s]
        elif kind == "high":
            b = [A * ((A + 1) + (A - 1) * cw + s), -2 * A * ((A - 1) + (A + 1) * cw), A * ((A + 1) + (A - 1) * cw - s)]
            a = [(A + 1) - (A - 1) * cw + s, 2 * ((A - 1) - (A + 1) * cw), (A + 1) - (A - 1) * cw - s]
        else:
            raise RecipeError(f"shelf type must be low or high, not {kind!r}")
    return np.array([[b[0] / a[0], b[1] / a[0], b[2] / a[0], 1.0, a[1] / a[0], a[2] / a[0]]])


def _follow(x: np.ndarray, tau_ms: float) -> np.ndarray:
    k = math.exp(-1.0 / (tau_ms * SR / 1000.0))
    return signal.lfilter([1 - k], [1, -k], np.abs(x))


def op_gain(x, db=0.0):
    return x * C.db_to_lin(db)


def op_highpass(x, freq, order=2):
    return _sos(x, signal.butter(int(order), min(freq, SR * 0.45), "highpass", fs=SR, output="sos"))


def op_lowpass(x, freq, order=2):
    return _sos(x, signal.butter(int(order), min(freq, SR * 0.45), "lowpass", fs=SR, output="sos"))


def op_shelf(x, freq, db, type="high", q=0.707):  # noqa: A002 - recipe key
    return _sos(x, _biquad(type, freq, db, q))


def op_peak(x, freq, db, q=1.0):
    return _sos(x, _biquad("peak", freq, db, q))


def op_transient(x, attack_db=3.0, sustain_db=0.0, fast_ms=1.0, slow_ms=20.0):
    """Transient shaper: where the fast envelope leads the slow one (the attack) apply attack_db,
    where it trails (the decay) apply sustain_db. No threshold, so it works at any level."""
    fast, slow = _follow(x, fast_ms), _follow(x, slow_ms)
    d = 20 * np.log10((fast + 1e-9) / (slow + 1e-9))
    g = attack_db * np.clip(d / 6.0, 0, 1) + sustain_db * np.clip(-d / 6.0, 0, 1)
    return x * 10 ** (g / 20.0)


def op_drive(x, db=6.0, mix=1.0):
    """tanh saturation, level-independent (driven re the layer's own peak) and peak-preserving;
    mix < 1 is parallel drive: the dry transient stays, the wet adds harmonics."""
    pk = float(np.max(np.abs(x))) + 1e-12
    g = C.db_to_lin(db)
    wet = np.tanh(g * x / pk) / math.tanh(g) * pk
    return mix * wet + (1 - mix) * x


def op_bass_harmonics(x, below_hz=250.0, db=-6.0):
    """Phone weight: harmonics (2nd and 3rd upwards) of what lies under `below_hz`, added between
    below_hz and ~6x below_hz at `db` re the low band's own level. The ear rebuilds the missing
    fundamental from them (psychoacoustic bass), so a 150 Hz body still reads as heavy on a phone."""
    low = op_lowpass(x, below_hz, 4)
    pk = float(np.max(np.abs(low)))
    if pk < 1e-9:
        return x
    n = low / pk
    h = np.abs(n) - np.mean(np.abs(n)) + np.tanh(3.0 * n)  # even + odd harmonics
    h = op_lowpass(op_highpass(h, below_hz * 1.2, 4), min(below_hz * 6, 2500), 2)
    r_low = math.sqrt(float(np.mean(low * low)) + 1e-20)
    r_h = math.sqrt(float(np.mean(h * h)) + 1e-20)
    return x + h * (r_low / r_h) * C.db_to_lin(db)


def op_envelope(x, points=None, attack_ms=0.0, hold_ms=0.0, decay_ms=None):
    t = np.arange(x.size) / SR * 1000.0
    if points:
        pts = sorted((float(a), float(b)) for a, b in points)
        g = np.interp(t, [p[0] for p in pts], [p[1] for p in pts])
        return x * 10 ** (g / 20.0)
    env = np.ones(x.size)
    if attack_ms > 0:
        env *= np.minimum(1.0, t / attack_ms)
    if decay_ms:
        env *= np.exp(-np.maximum(0.0, t - attack_ms - hold_ms) / decay_ms)
    return x * env


def op_fade(x, in_ms=1.0, out_ms=10.0):
    return C.fade(x, SR, in_ms, out_ms)


def op_pitch(x, st=0.0):
    return C.pitch_shift_resample(x, st)


def op_trim(x, start_ms=0.0, dur_ms=None):
    a = int(start_ms * SR / 1000)
    b = x.size if dur_ms is None else a + int(dur_ms * SR / 1000)
    return x[a:b]


OPS = {"gain": op_gain, "highpass": op_highpass, "lowpass": op_lowpass, "shelf": op_shelf, "peak": op_peak,
       "transient": op_transient, "drive": op_drive, "bass_harmonics": op_bass_harmonics, "envelope": op_envelope,
       "fade": op_fade, "pitch": op_pitch, "trim": op_trim}


def run_chain(x: np.ndarray, chain, where: str) -> np.ndarray:
    for step in chain or []:
        kw = dict(step)
        op = kw.pop("op", None)
        if op not in OPS:
            raise RecipeError(f"{where}: unknown op {op!r} (have: {', '.join(sorted(OPS))})")
        try:
            x = OPS[op](x, **kw)
        except TypeError as e:
            raise RecipeError(f"{where}: op {op}: {e}") from None
        if x.size == 0:
            raise RecipeError(f"{where}: op {op} left no audio")
    return x


# ============================================================================ sources and layers
def load_source(src: dict, rng, base_dir: str, where: str) -> np.ndarray:
    if "preset" in src:
        name = src["preset"]
        if name not in S.PRESETS:
            raise RecipeError(f"{where}: unknown synth preset {name!r} (synth_sfx.py --list)")
        kind, base, _, _ = S.PRESETS[name]
        y = S.render(kind, {**base, **src.get("params", {})}, rng)
        y = np.asarray(y, dtype=np.float64)
        return y.mean(axis=1) if y.ndim == 2 else y
    if "file" in src:
        path = src["file"] if os.path.isabs(src["file"]) else os.path.join(base_dir, src["file"])
        if not os.path.exists(path):
            raise RecipeError(f"{where}: sample not found: {path}")
        x, rate, _ = C.read_audio(path)
        y = C.resample(C.to_mono(x), rate, SR)[:, 0]
        return op_trim(y, src.get("start_ms", 0.0), src.get("dur_ms"))
    raise RecipeError(f"{where}: source needs \"preset\" or \"file\"")


def anchor_index(y: np.ndarray, anchor: str, onset_db: float = -30.0) -> int:
    """Sample of the layer that must land on `at`: its measured onset, its loudest moment, or 0.
    A recording's attack is rarely at the start of the file; placing by file start is late by a guess."""
    if anchor == "start":
        return 0
    if anchor == "peak":
        n = max(1, int(0.010 * SR))  # 10 ms: a noisy swell's single loudest sample is random, its crest is not
        return int(np.argmax(np.convolve(y * y, np.ones(n) / n, mode="same")))
    return int(C.onset_index(y, rel_db=onset_db, abs_db=-70.0, rate=SR))


def validate(recipe: dict) -> None:
    if not isinstance(recipe.get("layers"), list) or not recipe["layers"]:
        raise RecipeError("recipe needs a non-empty \"layers\" list")
    names = set()
    for i, L in enumerate(recipe["layers"]):
        w = f"layer {i} ({L.get('name', '?')})"
        if L.get("role") not in ROLES:
            raise RecipeError(f"{w}: role must be one of {', '.join(ROLES)}")
        if L.get("anchor", "onset") not in ANCHORS:
            raise RecipeError(f"{w}: anchor must be one of {', '.join(ANCHORS)}")
        if "source" not in L:
            raise RecipeError(f"{w}: no source")
        if L.get("name") in names:
            raise RecipeError(f"{w}: duplicate layer name")
        names.add(L.get("name"))
        bus = L.get("bus", "sub" if L["role"] == "sub" else "main")
        if bus not in ("main", "sub") and bus not in recipe.get("buses", {}):
            raise RecipeError(f"{w}: unknown bus {bus!r}")


def render(recipe: dict, base_dir: str = ".", var: int = 0, role_gain: dict | None = None,
           seed: int | None = None) -> dict:
    """Render one take. var 0 = the recipe as written; var >= 1 = a jittered variation.
    Returns {"audio": [n] float64, "pre_roll_ms", "layers": [...], "stems": {...}, "buses": {...}, "note"}."""
    validate(recipe)
    seed = int(recipe.get("seed", 1) if seed is None else seed)
    vspec = {"time_ms": 3.0, "gain_db": 1.0, "pitch_st": 0.4, "reseed": True, **recipe.get("variation", {})}
    master = {"target_lufs": -18.0, "tp_dbtp": C.MASTER_TP_DBTP, "limit": False, "fade_in_ms": 1.0,
              "fade_out_ms": 15.0, "trim": True, "chain": [], **recipe.get("master", {})}
    role_gain = role_gain or {}
    placed, log = [], []
    for i, L in enumerate(recipe["layers"]):
        if L.get("mute"):
            continue
        w = f"layer {L.get('name', i)}"
        src_rng = np.random.default_rng([seed, var if vspec["reseed"] else 0, i])
        jit_rng = np.random.default_rng([seed, var, i, 7919])
        j = {"time_ms": 0.0, "gain_db": 0.0, "pitch_st": 0.0}
        if var > 0 and L.get("jitter", True) is not False:
            rng_spec = {**vspec, **(L["jitter"] if isinstance(L.get("jitter"), dict) else {})}
            j = {k: float(jit_rng.uniform(-rng_spec[k], rng_spec[k])) for k in j}
            if L["role"] == "attack":
                j["time_ms"] = 0.0  # the attack owns the sync point: it never moves
        y = load_source(L["source"], src_rng, base_dir, w)
        if j["pitch_st"]:
            y = C.pitch_shift_resample(y, j["pitch_st"])
        y = run_chain(y, L.get("chain"), w)
        pk = float(np.max(np.abs(y)))
        if pk < 1e-9:
            raise RecipeError(f"{w}: silent after its chain")
        if L.get("normalize", True):
            y = y / pk
        gain = float(L.get("gain_db", 0.0)) + j["gain_db"] + float(role_gain.get(L["role"], 0.0))
        y = y * C.db_to_lin(gain)
        anchor = L.get("anchor", "onset")
        a_idx = anchor_index(y, anchor, float(L.get("onset_db", -30.0)))
        start = int(round((float(L.get("at", 0.0)) + j["time_ms"]) * SR / 1000.0)) - a_idx
        bus = L.get("bus", "sub" if L["role"] == "sub" else "main")
        placed.append((L, y, start, bus))
        log.append({"name": L.get("name"), "role": L["role"], "bus": bus, "anchor": anchor,
                    "at_ms": round(float(L.get("at", 0.0)) + j["time_ms"], 3), "anchor_offset_ms": round(a_idx / SR * 1000, 3),
                    "gain_db": round(gain, 3), "pitch_st": round(j["pitch_st"], 3),
                    "source": {k: v for k, v in L["source"].items() if k != "params"}})
    if not placed:
        raise RecipeError("every layer is muted")
    origin = min(0, min(s for _, _, s, _ in placed))
    length = max(s - origin + y.size for _, y, s, _ in placed)
    buses: dict[str, np.ndarray] = {}
    stems = {}
    for L, y, s, bus in placed:
        lane = np.zeros(length)
        lane[s - origin: s - origin + y.size] = y
        stems[f"{L['role']}_{L.get('name', 'layer')}"] = lane
        buses[bus] = buses.get(bus, np.zeros(length)) + lane
    for name in list(buses):
        buses[name] = run_chain(buses[name], recipe.get("buses", {}).get(name, {}).get("chain"), f"bus {name}")
    mix = np.sum([b[:length] for b in buses.values()], axis=0)
    mix = run_chain(mix, master["chain"], "master")
    mix = C.remove_dc(mix[:, None], SR, 20.0)[:, 0]
    hit = -origin  # sample of the hit in the timeline: known from the recipe, never detected
    cut = 0
    if master["trim"]:
        cut = min(C.onset_index(mix, rel_db=-40.0, rate=SR), hit)
        end = min(mix.size, C.offset_index(mix, rel_db=-60.0) + int(master["fade_out_ms"] * SR / 1000))
        mix = mix[cut:end]
    y = C.fade(mix[:, None], SR, master["fade_in_ms"], master["fade_out_ms"])
    y, note = C.normalize(y, SR, float(master["target_lufs"]), mode="momentary",
                          tp_ceiling_db=float(master["tp_dbtp"]), use_limiter=bool(master["limit"]))
    k = C.db_to_lin(note["gain_db"]) if not note["limited"] else 1.0
    return {"audio": y[:, 0], "pre_roll_ms": round((hit - cut) / SR * 1000.0, 3), "layers": log, "note": note,
            "stems": {n: v[cut:] * k for n, v in stems.items()}, "buses": {n: v[cut:] * k for n, v in buses.items()}}


def write_take(res: dict, out_dir: str, stem: str, recipe: dict, meta: dict, ogg: bool, stems: bool) -> dict:
    os.makedirs(out_dir, exist_ok=True)
    y = res["audio"][:, None]
    wav = os.path.join(out_dir, stem + ".wav")
    C.write_wav(wav, y, SR, 16)
    ogg_path = os.path.join(out_dir, stem + ".ogg") if ogg and C.write_ogg(os.path.join(out_dir, stem + ".ogg"), y, SR) else None
    if stems:
        d = os.path.join(out_dir, stem + "_stems")
        for i, (n, v) in enumerate(res["stems"].items(), 1):
            C.write_wav(os.path.join(d, f"{i:02d}_{n}.wav"), np.clip(v, -1, 1)[:, None], SR, 16)
        for n, v in res["buses"].items():
            C.write_wav(os.path.join(d, f"bus_{n}.wav"), np.clip(v, -1, 1)[:, None], SR, 16)
    m = C.measure(y, SR)
    hit = int(round(res["pre_roll_ms"] * SR / 1000))
    row = {"file": wav, "ogg": ogg_path, "name": stem, **meta,
           "pre_roll_ms": res["pre_roll_ms"], "duration_s": round(m["duration_s"], 4),
           "momentary_max_lufs": round(m["momentary_max_lufs"], 2), "true_peak_dbtp": round(m["true_peak_dbtp"], 2),
           "normalise_gain_db": round(res["note"]["gain_db"], 2), "peak_limited": res["note"]["peak_limited"],
           "limited": res["note"]["limited"], "craft": M.summary(y, SR, hit if hit > int(0.005 * SR) else None),
           "layers": res["layers"],
           "recipe_sha256": hashlib.sha256(json.dumps(recipe, sort_keys=True).encode()).hexdigest()}
    with open(os.path.join(out_dir, stem + ".render.json"), "w") as fh:
        json.dump(row, fh, indent=1)
    flag = " (peak-limited)" if row["peak_limited"] else (" (limited)" if row["limited"] else "")
    pre = f"  preRoll {row['pre_roll_ms']:.1f} ms" if row["pre_roll_ms"] > 5 else ""
    c = row["craft"]
    print(f"{stem:28s} {row['duration_s'] * 1000:6.0f} ms  {row['momentary_max_lufs']:6.1f} LUFS-M  TP {row['true_peak_dbtp']:5.1f}{flag}"
          f"  phone {c['phone_loss_db']:+.1f} dB  attack {c['hf_attack_ms']:.1f} ms  crest {c['crest_db']:.1f} dB{pre}")
    return row


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("recipe", nargs="?", help="recipe.json")
    ap.add_argument("--out", default="sfx_out")
    ap.add_argument("--example", action="store_true", help="print a starter recipe and exit")
    ap.add_argument("--variations", type=int, default=1, help="takes: _v01 is the recipe as written, the rest are jittered")
    ap.add_argument("--seed", type=int, default=None, help="override the recipe's seed")
    ap.add_argument("--stems", action="store_true", help="also write each layer and bus (post-chain, pre-master)")
    ap.add_argument("--ab", action="store_true", help="also write _A (attack +2, body -1) and _B (body and sub +1.5)")
    ap.add_argument("--reel", action="store_true", help="with --ab: build the level-matched A/B reel (make_reel.py)")
    ap.add_argument("--check", action="store_true", help="run check_sfx.py on the written WAVs; its exit code is returned")
    ap.add_argument("--no-ogg", action="store_true")
    a = ap.parse_args(argv)
    if a.example:
        print(json.dumps(EXAMPLE, indent=1))
        return 0
    if not a.recipe:
        ap.error("give a recipe.json (or --example)")
    try:
        recipe = json.load(open(a.recipe))
        base_dir = os.path.dirname(os.path.abspath(a.recipe))
        name = recipe.get("name") or os.path.splitext(os.path.basename(a.recipe))[0].replace(".recipe", "")
        for L in recipe.get("layers", []):
            if "file" in L.get("source", {}) and not L["source"].get("licence"):
                print(f"WARN layer {L.get('name')}: sample has no \"licence\" in its source (provenance is required before upload)")
        rows = []
        for v in range(max(1, a.variations)):
            stem = f"{name}_v{v + 1:02d}" if a.variations > 1 else name
            res = render(recipe, base_dir, var=v, seed=a.seed)
            rows.append(write_take(res, a.out, stem, recipe, {"variation": v + 1, "ab": None}, not a.no_ogg, a.stems))
        ab = {}
        if a.ab:
            for label, (what, gains) in AB_VARIANTS.items():
                res = render(recipe, base_dir, var=0, role_gain=gains, seed=a.seed)
                ab[label] = write_take(res, a.out, f"{name}_{label}", recipe, {"variation": 1, "ab": what}, not a.no_ogg, False)
    except RecipeError as e:
        print(f"ERROR {a.recipe}: {e}")
        return 2
    if ab:
        cmd = ["--out", os.path.join(a.out, f"ab_{name}"), "--ab", f"A={ab['A']['file']}", f"B={ab['B']['file']}", "--repeat", "3"]
        if a.reel:
            import make_reel
            make_reel.main(cmd)
        else:
            print("reel: python3 make_reel.py " + " ".join(cmd))
        print("HUMAN.md: A = " + AB_VARIANTS["A"][0] + "; B = " + AB_VARIANTS["B"][0] + ". Default: A (rec).")
    if a.check:
        import check_sfx
        code = 0
        pre = rows[0]["pre_roll_ms"]
        files = [r["file"] for r in rows] + [r["file"] for r in ab.values()]
        args = (["--profile", "whoosh", "--max-lead-ms", "1000", "--hit-ms", f"{pre:g}"] if pre > 5 else [])
        code = check_sfx.main(args + ["--quiet"] + files)
        return code
    return 0


if __name__ == "__main__":
    sys.exit(main())
