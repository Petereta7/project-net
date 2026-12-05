#!/usr/bin/env python3
"""Procedural SFX generator for placeholder and final-candidate game sounds (numpy + scipy).

Every output is mono 48 kHz, faded (no click), loudness-normalised (default: -18 LUFS momentary-max
for one-shots, -18 LUFS integrated for beds) with true peak <= -2 dBTP, written as 16-bit WAV and,
when ffmpeg is present, Ogg Vorbis. Seeded: the same --seed gives the same files.

  python3 synth_sfx.py --list
  python3 synth_sfx.py spike --variants 4 --seed 7 --out OUT/
  python3 synth_sfx.py impact --pitch 160 --hardness 0.8 --decay 50 --room 0.5 --out OUT/
  python3 synth_sfx.py whoosh --dur 0.35 --lo 300 --hi 2600 --peak-at 0.55 --out OUT/
  python3 synth_sfx.py crowd-bed --dur 12 --stereo --out OUT/

Presets: generic (impact, whoosh, pop, ui-tick, ui-confirm, whistle, crowd-bed, crowd-swell) and
volleyball actions built from them (receive, dig, set, spike, block, serve-toss, serve-hit, bounce,
dive-land, net, windup, passby). See references/volleyball_recipes.md for why each sounds as it does.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import sys

import numpy as np
from scipy import signal

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sfx_common as C  # noqa: E402

SR = 48000


# ============================================================================ building blocks
def t_axis(dur_s: float) -> np.ndarray:
    return np.arange(int(round(dur_s * SR))) / SR


def bandpass(x, lo, hi, order=2):
    hi = min(hi, SR * 0.45)
    lo = max(lo, 10.0)
    if hi <= lo * 1.05:
        hi = lo * 1.05
    return signal.sosfilt(signal.butter(order, [lo, hi], "bandpass", fs=SR, output="sos"), x)


def highpass(x, f, order=2):
    return signal.sosfilt(signal.butter(order, min(f, SR * 0.45), "highpass", fs=SR, output="sos"), x)


def lowpass(x, f, order=2):
    return signal.sosfilt(signal.butter(order, min(f, SR * 0.45), "lowpass", fs=SR, output="sos"), x)


def place(dst: np.ndarray, src: np.ndarray, at_s: float, gain: float = 1.0) -> np.ndarray:
    i = int(round(at_s * SR))
    need = i + src.size
    if need > dst.size:
        dst = np.concatenate([dst, np.zeros(need - dst.size)])
    dst[i:i + src.size] += gain * src
    return dst


def sweep_filter_noise(n: int, fc_curve: np.ndarray, bw_oct: float, rng) -> np.ndarray:
    """White noise through a moving log-Gaussian band (STFT domain): the core of every whoosh."""
    x = rng.standard_normal(n + 2048)
    nper, hop = 1024, 256
    f, tt, Z = signal.stft(x, fs=SR, nperseg=nper, noverlap=nper - hop, boundary="even")
    frame_t = np.clip((tt * SR).astype(int), 0, n - 1)
    fc = fc_curve[frame_t]  # [frames]
    ff = np.maximum(f, 1.0)[:, None]
    gain = np.exp(-0.5 * (np.log2(ff / fc[None, :]) / bw_oct) ** 2)
    _, y = signal.istft(Z * gain, fs=SR, nperseg=nper, noverlap=nper - hop, boundary=True)
    return y[:n]


# ============================================================================ generators
def gen_impact(rng, pitch=150.0, hardness=0.5, decay_ms=55.0, drop=0.3, room=0.4, tail_db=-24.0,
               slap=0.5, sub_db=None, modes=(1.0, 1.52, 2.03, 2.71), dur_s=None):
    """Transient click + pitched body thump (+ leather slap noise) + short gym tail (+ optional sub).

    hardness 0..1: 0 = soft, dull, long click; 1 = sharp, bright crack.
    pitch: body fundamental in Hz. decay_ms: body decay time constant. drop: pitch glide at onset.
    room 0..1: early reflection + tail amount (an indoor gym). slap 0..1: skin/leather noise in body.
    sub_db: dB of a 90->50 Hz sub thump re body (None = off; use only for the hitter's own hit).
    """
    h = float(np.clip(hardness, 0, 1))
    tau = decay_ms / 1000.0
    length = dur_s or max(0.2, 6 * tau + 0.05 + 0.25 * room)
    t = t_axis(length)
    n = t.size
    # --- body: a few inharmonic modes with a short downward glide
    body = np.zeros(n)
    amps = (1.0, 0.55, 0.32, 0.18)
    glide = 1.0 + drop * np.exp(-t / 0.012)
    for r, a in zip(modes, amps):
        f_inst = pitch * r * glide
        phase = 2 * np.pi * np.cumsum(f_inst) / SR
        body += a * np.sin(phase + rng.uniform(0, 2 * np.pi)) * np.exp(-t / (tau / r ** 0.7))
    rise = 1 - np.exp(-t / (0.0004 + 0.0012 * (1 - h)))
    body *= rise
    # --- leather / skin slap: band-passed noise, fast decay
    sl = bandpass(rng.standard_normal(n), 300 + 500 * h, 2500 + 4000 * h) * np.exp(-t / (0.006 + 0.010 * (1 - h)))
    body += slap * (0.6 + 0.8 * h) * sl / (np.max(np.abs(sl)) + 1e-9)
    # --- transient click: very short bright noise burst
    click_tau = (6.0 - 4.5 * h) / 1000.0
    ck = highpass(rng.standard_normal(n), 700 + 2800 * h)
    ck = lowpass(ck, 4000 + 10000 * h) * np.exp(-t / click_tau)
    ck /= np.max(np.abs(ck)) + 1e-9
    click_gain = C.db_to_lin(-14 + 11 * h)
    dry = body / (np.max(np.abs(body)) + 1e-9) + click_gain * ck
    # --- saturation: harmonics so the hit survives phone speakers
    drive = 1.0 + 2.5 * h
    dry = np.tanh(drive * dry) / np.tanh(drive)
    # --- sub (hitter's own heavy hits only)
    if sub_db is not None:
        f_sub = 50 + 40 * np.exp(-t / 0.03)
        sub = np.sin(2 * np.pi * np.cumsum(f_sub) / SR) * np.exp(-t / 0.09) * (1 - np.exp(-t / 0.002))
        dry = dry + C.db_to_lin(sub_db) * sub
    out = dry.copy()
    # --- room: one early reflection off the gym floor/wall + a short dark tail
    if room > 0:
        d = rng.uniform(0.022, 0.038)
        refl = lowpass(dry, 3500)
        out = place(out, refl, d, C.db_to_lin(-16 + 8 * room))
        tail_n = n
        tail = lowpass(rng.standard_normal(tail_n), 1800 + 1500 * h)
        tail *= np.exp(-t / (0.035 + 0.075 * room)) * (1 - np.exp(-t / 0.006))
        tail /= np.max(np.abs(tail)) + 1e-9
        out = place(out, tail, 0.004, C.db_to_lin(tail_db + 6 * room))
    return out


def gen_whoosh(rng, dur=0.35, lo=300.0, hi=2600.0, peak_at=0.55, bw_oct=0.9, doppler=0.0, shape="passby"):
    """Filtered-noise sweep. The band rises lo->hi until the peak, then falls (minus doppler).
    shape: passby (symmetric-ish, fast release), windup (slow build to the end), toss (light, upward)."""
    t = t_axis(dur)
    n = t.size
    u = t / dur
    p = np.clip(peak_at, 0.05, 0.95)
    up = np.clip(u / p, 0, 1)
    dn = np.clip((u - p) / (1 - p), 0, 1)
    fall_to = lo * (1 - 0.5 * doppler) + (hi - lo) * 0.15
    fc = np.where(u <= p, lo * (hi / lo) ** (up ** 1.5), hi * (fall_to / hi) ** (dn ** 0.7))
    y = sweep_filter_noise(n, fc, bw_oct, rng)
    if shape == "windup":
        env = up ** 2.2 * np.where(u <= p, 1.0, np.exp(-dn * 6))
    else:
        env = np.where(u <= p, up ** 2.0, np.exp(-dn * 4.5) * (1 - dn) ** 0.5)
    y *= env
    # a little second layer an octave up for air
    y += 0.35 * sweep_filter_noise(n, np.minimum(fc * 2.2, SR * 0.4), bw_oct * 0.8, rng) * env
    return y


def gen_pop(rng, f_start=620.0, f_end=360.0, dur=0.09):
    t = t_axis(dur)
    f = f_end + (f_start - f_end) * np.exp(-t / 0.012)
    y = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.025) * (1 - np.exp(-t / 0.0008))
    ck = highpass(rng.standard_normal(t.size), 2000) * np.exp(-t / 0.0015)
    return y + 0.15 * ck


def gen_ui_tick(rng, f=3200.0, dur=0.03):
    t = t_axis(dur)
    tone = np.sin(2 * np.pi * f * t + rng.uniform(0, 6.28)) * np.exp(-t / 0.004)
    ck = bandpass(rng.standard_normal(t.size), f * 0.6, min(f * 2.5, 16000)) * np.exp(-t / 0.0012)
    return tone + 0.5 * ck / (np.max(np.abs(ck)) + 1e-9)


def gen_ui_confirm(rng, f1=660.0, f2=990.0):
    a = gen_pop(rng, f1 * 1.25, f1, 0.08)
    b = gen_pop(rng, f2 * 1.25, f2, 0.12)
    out = place(np.zeros(1), a, 0.0)
    return place(out, b, 0.07, 0.9)


def gen_whistle(rng, f0=2600.0, pattern="short", warble_hz=32.0, warble_depth=0.035):
    """Referee pea whistle: ~2.3-2.9 kHz peak, a pea-driven FM warble, breath noise."""
    blasts = {"short": [(0.0, 0.35)], "long": [(0.0, 0.95)], "double": [(0.0, 0.22), (0.34, 0.22)],
              "triple": [(0.0, 0.18), (0.28, 0.18), (0.56, 0.5)]}[pattern]
    total = blasts[-1][0] + blasts[-1][1] + 0.08
    out = np.zeros(int(total * SR))
    for start, length in blasts:
        t = t_axis(length)
        wob = warble_hz * (1 + 0.15 * rng.standard_normal()) * (1 + 0.1 * np.sin(2 * np.pi * 1.3 * t))
        fm = 1 + warble_depth * np.sin(2 * np.pi * np.cumsum(wob) / SR)
        f = f0 * (1 + rng.uniform(-0.01, 0.01)) * fm * (1 + 0.02 * np.exp(-t / 0.03))
        ph = 2 * np.pi * np.cumsum(f) / SR
        tone = np.sin(ph) + 0.25 * np.sin(2 * ph) + 0.08 * np.sin(3 * ph)
        tone *= 1 + 0.12 * np.sin(2 * np.pi * np.cumsum(wob) / SR + 1.0)  # pea AM
        breath = bandpass(rng.standard_normal(t.size), 1500, 9000) * 0.05
        env = np.minimum(1, t / 0.015) * np.minimum(1, (length - t) / 0.04)
        out = place(out, (tone + breath) * np.clip(env, 0, 1), start)
    return out


def _vowel_bank():
    # rough adult formants (F1, F2, F3) in Hz for a, e, i, o, u
    return [(730, 1090, 2440), (530, 1840, 2480), (300, 2200, 3000), (570, 840, 2410), (440, 1020, 2240)]


def gen_crowd(rng, dur=10.0, voices=36, excite=0.0, stereo=False, swell=False):
    """Babble bed: many synthetic 'voices' (jittered glottal pulses through switching vowel formants,
    syllable-rate envelopes), distance low-pass, a diffuse gym tail and low room rumble.
    Credible as a distant murmur placeholder only; real crowd walla should replace it."""
    xfade = 1.0
    n = int((dur + xfade) * SR)
    t = np.arange(n) / SR
    vowels = _vowel_bank()
    chans = 2 if stereo else 1
    mix = np.zeros((n, chans))
    for v in range(voices):
        f0 = rng.uniform(95, 230) * (1 + 0.35 * excite)
        vib = 1 + 0.04 * np.sin(2 * np.pi * rng.uniform(3, 6) * t + rng.uniform(0, 6)) \
            + 0.06 * np.cumsum(rng.standard_normal(n)) / math.sqrt(n) * 3
        ph = np.cumsum(f0 * vib) / SR
        src = (np.diff(np.floor(ph), prepend=0) > 0).astype(float)  # pulse train
        src = lowpass(src, 3500) + 0.03 * rng.standard_normal(n)
        # syllables: each 120-260 ms, random vowel, on/off talk spurts
        voiced = np.zeros(n)
        weights = np.zeros((len(vowels), n))
        pos = int(rng.uniform(0, 0.5) * SR)
        talking = rng.random() < 0.7
        while pos < n:
            seg = int(rng.uniform(0.12, 0.26) * SR)
            if rng.random() < 0.12:
                talking = not talking
            if talking:
                k = rng.integers(len(vowels))
                w = np.sin(np.linspace(0, np.pi, min(seg, n - pos))) ** 0.7
                weights[k, pos:pos + w.size] += w
                voiced[pos:pos + w.size] += w
            pos += seg
        y = np.zeros(n)
        for k, (f1, f2, f3) in enumerate(vowels):
            if not weights[k].any():
                continue
            ff = bandpass(src, f1 * 0.8, f1 * 1.25) + 0.6 * bandpass(src, f2 * 0.85, f2 * 1.18) \
                + 0.25 * bandpass(src, f3 * 0.9, f3 * 1.12)
            y += ff * weights[k]
        y /= np.max(np.abs(y)) + 1e-9
        g = rng.uniform(0.3, 1.0)
        if stereo:
            pan = rng.uniform(0.15, 0.85)
            mix[:, 0] += g * math.cos(pan * math.pi / 2) * y
            mix[:, 1] += g * math.sin(pan * math.pi / 2) * y
        else:
            mix[:, 0] += g * y
    for c in range(chans):
        mix[:, c] = lowpass(mix[:, c], 2600 + 1500 * excite)
        ir_t = np.arange(int(1.2 * SR)) / SR
        ir = rng.standard_normal(ir_t.size) * np.exp(-ir_t / 0.25)
        ir = lowpass(ir, 3000)
        wet = signal.fftconvolve(mix[:, c], ir)[:n]
        mix[:, c] = mix[:, c] / (np.max(np.abs(mix[:, c])) + 1e-9) + 0.5 * wet / (np.max(np.abs(wet)) + 1e-9)
        rumble = lowpass(rng.standard_normal(n), 180) * 0.6
        mix[:, c] += rumble / (np.max(np.abs(rumble)) + 1e-9) * 0.15
    if swell:
        u = t / (dur + xfade)
        env = np.exp(-((u - 0.4) / 0.22) ** 2) * 0.85 + 0.15
        return (mix * env[:, None])[: int(dur * SR)]
    # make it loop: crossfade the extra second onto the head (equal power)
    m = int(xfade * SR)
    body = mix[: n - m].copy()
    a = np.sin(np.linspace(0, np.pi / 2, m))[:, None]
    body[:m] = body[:m] * a + mix[n - m:] * np.cos(np.linspace(0, np.pi / 2, m))[:, None]
    return body


# ============================================================================ presets
# Each preset: (kind, base params, jitter spec, category). kind picks the generator.
# category: 'oneshot' (normalised to momentary-max) or 'bed' (integrated, loopable)
PRESETS = {
    "impact": ("impact", {}, {}, "oneshot"),
    "whoosh": ("whoosh", {}, {}, "oneshot"),
    "pop": ("pop", {}, {}, "oneshot"),
    "ui-tick": ("ui_tick", {}, {}, "oneshot"),
    "ui-confirm": ("ui_confirm", {}, {}, "oneshot"),
    "whistle": ("whistle", {}, {}, "oneshot"),
    "crowd-bed": ("crowd", {"dur": 10.0}, {}, "bed"),
    "crowd-swell": ("crowd", {"dur": 4.0, "excite": 0.8, "voices": 48, "swell": True}, {}, "oneshot"),
    # --- volleyball actions (see references/volleyball_recipes.md)
    "receive": ("impact", dict(pitch=150, hardness=0.35, decay_ms=55, drop=0.25, room=0.4, slap=0.55, tail_db=-26), {}, "oneshot"),
    "dig": ("impact", dict(pitch=120, hardness=0.45, decay_ms=70, drop=0.35, room=0.5, slap=0.6, tail_db=-24), {}, "oneshot"),
    "set": ("set", dict(pitch=260, hardness=0.28, decay_ms=28, drop=0.15, room=0.3, slap=0.35, tail_db=-30, gap_ms=24), {}, "oneshot"),
    "spike": ("spike", dict(pitch=175, hardness=0.92, decay_ms=42, drop=0.5, room=0.6, slap=0.9, tail_db=-22), {}, "oneshot"),
    "block": ("block", dict(pitch=135, hardness=0.66, decay_ms=38, drop=0.3, room=0.5, slap=0.85, tail_db=-24, gap_ms=30), {}, "oneshot"),
    "serve-toss": ("whoosh", dict(dur=0.32, lo=250, hi=1300, peak_at=0.35, bw_oct=0.8, shape="toss"), {}, "oneshot"),
    "serve-hit": ("impact", dict(pitch=190, hardness=0.72, decay_ms=34, drop=0.35, room=0.55, slap=0.8, tail_db=-24), {}, "oneshot"),
    "bounce": ("impact", dict(pitch=105, hardness=0.6, decay_ms=85, drop=0.2, room=0.75, slap=0.6, tail_db=-20), {}, "oneshot"),
    "dive-land": ("dive", dict(pitch=70, hardness=0.3, decay_ms=60, drop=0.1, room=0.5, slap=0.3, tail_db=-26), {}, "oneshot"),
    "net": ("net", dict(pitch=95, hardness=0.3, decay_ms=50, drop=0.1, room=0.4, slap=0.4, tail_db=-26), {}, "oneshot"),
    "windup": ("whoosh", dict(dur=0.55, lo=200, hi=1400, peak_at=0.92, bw_oct=1.0, shape="windup"), {}, "oneshot"),
    "passby": ("whoosh", dict(dur=0.28, lo=500, hi=3200, peak_at=0.45, bw_oct=0.7, doppler=0.6), {}, "oneshot"),
}

IMPACT_KEYS = {"pitch", "hardness", "decay_ms", "drop", "room", "tail_db", "slap", "sub_db"}


def jitter(params: dict, rng, amount: float) -> dict:
    """Variant 'takes': small, bounded changes so repeats differ but stay the same sound."""
    if amount <= 0:
        return dict(params)
    p = dict(params)
    if "pitch" in p:
        p["pitch"] *= 2 ** (rng.uniform(-0.7, 0.7) * amount / 12)
    for k, rel in (("decay_ms", 0.12), ("gap_ms", 0.15), ("dur", 0.08)):
        if k in p:
            p[k] *= 1 + rng.uniform(-rel, rel) * amount
    for k, ab in (("hardness", 0.05), ("room", 0.08), ("slap", 0.08), ("drop", 0.06)):
        if k in p:
            p[k] = float(np.clip(p[k] + rng.uniform(-ab, ab) * amount, 0, 1))
    for k, ratio in (("hi", 0.1), ("lo", 0.1), ("f0", 0.02), ("f", 0.04)):
        if k in p:
            p[k] *= 1 + rng.uniform(-ratio, ratio) * amount
    if "peak_at" in p:
        p["peak_at"] = float(np.clip(p["peak_at"] + rng.uniform(-0.04, 0.04) * amount, 0.1, 0.95))
    return p


def render(kind: str, p: dict, rng) -> np.ndarray:
    ip = {k: v for k, v in p.items() if k in IMPACT_KEYS}
    if kind == "impact":
        return gen_impact(rng, **ip)
    if kind == "set":  # soft double fingertip pat + a faint high tick on the second
        a = gen_impact(rng, **ip)
        b = gen_impact(rng, **{**ip, "pitch": ip["pitch"] * 1.06})
        out = place(np.zeros(1), a, 0.0, 0.8)
        out = place(out, b, p.get("gap_ms", 24) / 1000.0, 1.0)
        return place(out, gen_ui_tick(rng, 4200, 0.02), p.get("gap_ms", 24) / 1000.0, 0.12)
    if kind == "block":  # two hand slaps "thup-thup"
        a = gen_impact(rng, **ip)
        b = gen_impact(rng, **{**ip, "pitch": ip["pitch"] * 0.94, "hardness": ip["hardness"] * 0.9})
        out = place(np.zeros(1), a, 0.0, 1.0)
        return place(out, b, p.get("gap_ms", 30) / 1000.0, 0.65)
    if kind == "spike":  # crack + air whoosh tail
        hit = gen_impact(rng, **ip)
        air = gen_whoosh(rng, dur=0.26, lo=3400, hi=5200, peak_at=0.08, bw_oct=0.9, doppler=0.8)
        air /= np.max(np.abs(air)) + 1e-9
        return place(hit / (np.max(np.abs(hit)) + 1e-9), air, 0.006, C.db_to_lin(-13))
    if kind == "dive":  # body thud + cloth scuff
        thud = gen_impact(rng, **ip)
        n = int(0.22 * SR)
        tt = np.arange(n) / SR
        scuff = bandpass(rng.standard_normal(n), 900, 6000) * np.minimum(1, tt / 0.02) * np.exp(-tt / 0.07)
        scuff /= np.max(np.abs(scuff)) + 1e-9
        return place(thud / (np.max(np.abs(thud)) + 1e-9), scuff, 0.01, C.db_to_lin(-10))
    if kind == "net":  # soft thump + mesh rattle
        thud = gen_impact(rng, **ip)
        n = int(0.4 * SR)
        tt = np.arange(n) / SR
        rat = bandpass(rng.standard_normal(n), 1500, 7000) * (0.5 + 0.5 * np.sin(2 * np.pi * 23 * tt)) ** 2
        rat *= np.exp(-tt / 0.09)
        rat /= np.max(np.abs(rat)) + 1e-9
        return place(thud / (np.max(np.abs(thud)) + 1e-9), rat, 0.0, C.db_to_lin(-12))
    if kind == "whoosh":
        keys = ("dur", "lo", "hi", "peak_at", "bw_oct", "doppler", "shape")
        return gen_whoosh(rng, **{k: p[k] for k in keys if k in p})
    if kind == "pop":
        return gen_pop(rng, **{k: p[k] for k in ("f_start", "f_end", "dur") if k in p})
    if kind == "ui_tick":
        return gen_ui_tick(rng, **{k: p[k] for k in ("f", "dur") if k in p})
    if kind == "ui_confirm":
        return gen_ui_confirm(rng)
    if kind == "whistle":
        return gen_whistle(rng, **{k: p[k] for k in ("f0", "pattern", "warble_hz", "warble_depth") if k in p})
    if kind == "crowd":
        return gen_crowd(rng, **{k: p[k] for k in ("dur", "voices", "excite", "stereo", "swell") if k in p})
    raise ValueError(kind)


def finish(y: np.ndarray, category: str, target: float, fade_in_ms: float, fade_out_ms: float,
           use_limiter: bool) -> tuple[np.ndarray, dict]:
    if y.ndim == 1:
        y = y[:, None]
    y = C.remove_dc(y, SR, 20.0, circular=(category == "bed"))
    if category == "oneshot":
        # head at -40 dB re peak: the same onset rule check_sfx.py uses for lead silence
        y = C.trim(y, SR, pre_ms=0.0, post_ms=fade_out_ms, head_rel_db=-40.0, tail_rel_db=-60.0)
        y = C.fade(y, SR, fade_in_ms, fade_out_ms)
    # beds are loops: no fades (a fade would put a dip at the seam); gen_crowd already crossfaded it
    mode = "momentary" if category == "oneshot" else "integrated"
    y, note = C.normalize(y, SR, target, mode=mode, tp_ceiling_db=C.MASTER_TP_DBTP, use_limiter=use_limiter)
    return y, note


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("preset", nargs="?", help="preset name (see --list)")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--out", default="sfx_out")
    ap.add_argument("--name", help="base file name (default: the preset)")
    ap.add_argument("--variants", type=int, default=1, help="number of seeded takes")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--jitter", type=float, default=1.0, help="0 = identical takes except noise, 1 = default spread")
    ap.add_argument("--target", type=float, default=-18.0, help="LUFS: momentary-max (one-shots) or integrated (beds)")
    ap.add_argument("--fade-in", type=float, default=None, help="ms (default 1 for one-shots, 50 for beds)")
    ap.add_argument("--fade-out", type=float, default=None, help="ms (default 15 for one-shots, 0 for loop beds)")
    ap.add_argument("--limit", action="store_true", help="look-ahead limit to reach the target instead of lowering gain "
                    "(default on for whooshes and swells)")
    ap.add_argument("--no-limit", action="store_true", help="never limit")
    ap.add_argument("--no-ogg", action="store_true")
    ap.add_argument("--stereo", action="store_true", help="crowd only: stereo bed (non-positional use only)")
    # generic overrides (impact / whoosh / whistle / ...)
    for k, typ in (("pitch", float), ("hardness", float), ("decay", float), ("drop", float), ("room", float),
                   ("slap", float), ("tail-db", float), ("sub-db", float), ("gap-ms", float), ("dur", float),
                   ("lo", float), ("hi", float), ("peak-at", float), ("bw-oct", float), ("doppler", float),
                   ("shape", str), ("f0", float), ("pattern", str), ("voices", int), ("excite", float)):
        ap.add_argument(f"--{k}", type=typ)
    a = ap.parse_args(argv)

    if a.list or not a.preset:
        for k, (kind, p, _, cat) in PRESETS.items():
            print(f"{k:12s} {kind:10s} {cat:8s} {json.dumps(p)}")
        return 0
    if a.preset not in PRESETS:
        ap.error(f"unknown preset {a.preset}; use --list")
    kind, base, _, category = PRESETS[a.preset]
    params = dict(base)
    over = {"pitch": a.pitch, "hardness": a.hardness, "decay_ms": a.decay, "drop": a.drop, "room": a.room,
            "slap": a.slap, "tail_db": a.tail_db, "sub_db": a.sub_db, "gap_ms": a.gap_ms, "dur": a.dur,
            "lo": a.lo, "hi": a.hi, "peak_at": a.peak_at, "bw_oct": a.bw_oct, "doppler": a.doppler,
            "shape": a.shape, "f0": a.f0, "pattern": a.pattern, "voices": a.voices, "excite": a.excite}
    params.update({k: v for k, v in over.items() if v is not None})
    if a.stereo:
        params["stereo"] = True
    fade_in = a.fade_in if a.fade_in is not None else (1.0 if category == "oneshot" else 50.0)
    fade_out = a.fade_out if a.fade_out is not None else (15.0 if category == "oneshot" else 0.0)
    os.makedirs(a.out, exist_ok=True)
    base_name = a.name or a.preset
    results = []
    for i in range(a.variants):
        rng = np.random.default_rng(a.seed * 1000 + i)
        p = jitter(params, rng, a.jitter if a.variants > 1 else 0.0)
        y = render(kind, p, rng)
        # noise-based sounds (whooshes, swells) have a high crest factor and miss the target at -2 dBTP;
        # limiting noise is inaudible, limiting a contact transient is not, so impacts stay unlimited.
        use_limit = (a.limit or kind == "whoosh" or a.preset == "crowd-swell") and not a.no_limit
        y, note = finish(y, category, a.target, fade_in, fade_out, use_limit)
        stem = f"{base_name}_v{i + 1:02d}" if a.variants > 1 else base_name
        wav = os.path.join(a.out, stem + ".wav")
        C.write_wav(wav, y, SR, 16)
        ogg = None
        if not a.no_ogg and C.write_ogg(os.path.join(a.out, stem + ".ogg"), y, SR):
            ogg = os.path.join(a.out, stem + ".ogg")
        m = C.measure(y, SR)
        results.append({"file": wav, "ogg": ogg, "preset": a.preset, "variant": i + 1, "seed": a.seed * 1000 + i,
                        "category": category, "params": {k: (round(v, 3) if isinstance(v, float) else v) for k, v in p.items()},
                        **{k: round(v, 2) for k, v in m.items()}, **note})
        lim = " (peak-limited)" if note["peak_limited"] else (" (limited)" if note["limited"] else "")
        loud = m["momentary_max_lufs"] if category == "oneshot" else m["integrated_lufs"]
        print(f"{stem:24s} {m['duration_s']*1000:7.0f} ms  {loud:6.1f} LUFS-{'M' if category == 'oneshot' else 'I'}  "
              f"TP {m['true_peak_dbtp']:5.1f} dBTP{lim}")
    with open(os.path.join(a.out, f"{base_name}.synth.json"), "w") as f:
        json.dump(results, f, indent=1)
    return 0


if __name__ == "__main__":
    sys.exit(main())
