"""Shared paths and DSP helpers for the pass-2 SFX build (Project NET). Our own code; numpy + scipy only.
Loudness, true peak, trimming, fades and file I/O come from the game-sfx skill (docs/skills/game-sfx/scripts)."""
import os
import sys

import numpy as np
from scipy import signal

HERE = os.path.dirname(os.path.abspath(__file__))
P2 = os.path.dirname(HERE)  # docs/art/sfx/pass2
P1 = os.path.dirname(P2)  # docs/art/sfx (pass 1)
REPO = os.path.abspath(os.path.join(P2, "..", "..", "..", ".."))
SKILL = os.path.join(REPO, "docs", "skills", "game-sfx", "scripts")
sys.path.insert(0, SKILL)
import sfx_common as C  # noqa: E402

SR = 48000
SRC_DIR = os.path.join(P2, "sources")


def db(x):
    return 10.0 ** (x / 20.0)


def hp(x, f, order=2):
    return signal.sosfilt(signal.butter(order, f, "highpass", fs=SR, output="sos"), x)


def lp(x, f, order=2):
    return signal.sosfilt(signal.butter(order, min(f, SR * 0.45), "lowpass", fs=SR, output="sos"), x)


def bp(x, lo, hi, order=2):
    return signal.sosfilt(signal.butter(order, [lo, min(hi, SR * 0.45)], "bandpass", fs=SR, output="sos"), x)


def _biquad(b0, b1, b2, a0, a1, a2):
    return np.array([[b0 / a0, b1 / a0, b2 / a0, 1.0, a1 / a0, a2 / a0]])


def peak_eq(x, f, gain_db, q=1.0):
    """RBJ peaking EQ."""
    a = 10 ** (gain_db / 40.0)
    w = 2 * np.pi * f / SR
    al = np.sin(w) / (2 * q)
    return signal.sosfilt(_biquad(1 + al * a, -2 * np.cos(w), 1 - al * a, 1 + al / a, -2 * np.cos(w), 1 - al / a), x)


def shelf(x, f, gain_db, kind="high"):
    """RBJ shelf, slope 1."""
    a = 10 ** (gain_db / 40.0)
    w = 2 * np.pi * f / SR
    cs, sn = np.cos(w), np.sin(w)
    al = sn / 2 * np.sqrt(2.0)
    s = 2 * np.sqrt(a) * al
    if kind == "high":
        sos = _biquad(a * ((a + 1) + (a - 1) * cs + s), -2 * a * ((a - 1) + (a + 1) * cs), a * ((a + 1) + (a - 1) * cs - s),
                      (a + 1) - (a - 1) * cs + s, 2 * ((a - 1) - (a + 1) * cs), (a + 1) - (a - 1) * cs - s)
    else:
        sos = _biquad(a * ((a + 1) - (a - 1) * cs + s), 2 * a * ((a - 1) - (a + 1) * cs), a * ((a + 1) - (a - 1) * cs - s),
                      (a + 1) + (a - 1) * cs + s, -2 * ((a - 1) + (a + 1) * cs), (a + 1) + (a - 1) * cs - s)
    return signal.sosfilt(sos, x)


def lp_sweep(x, f_start, f_end, tau_ms):
    """Low-pass whose cutoff falls f_start -> f_end with time constant tau (the body's 'LP sweep'): a blend of
    progressively darker copies, so it stays cheap and deterministic."""
    t = np.arange(x.size) / SR
    fc = f_end + (f_start - f_end) * np.exp(-t / (tau_ms / 1000.0))
    steps = np.geomspace(f_start, f_end, 6)
    bank = [lp(x, f) for f in steps]
    pos = np.interp(np.log(fc), np.log(steps[::-1]), np.arange(6)[::-1].astype(float))
    i0 = np.clip(np.floor(pos).astype(int), 0, 4)
    fr = pos - i0
    idx = np.arange(x.size)
    stack = np.stack(bank)
    return stack[i0, idx] * (1 - fr) + stack[i0 + 1, idx] * fr


def drive(x, amount):
    """tanh saturation, level-compensated; amount = pre-gain re the peak (1 = light, 3 = hard)."""
    if amount <= 0:
        return x
    pk = np.max(np.abs(x)) + 1e-12
    return np.tanh(amount * x / pk) / np.tanh(amount) * pk


def pitch(x, st):
    """Tape-style pitch (length changes), like PlaybackSpeed."""
    return C.pitch_shift_resample(x, st) if abs(st) > 1e-6 else x


def env_decay(x, tau_ms, hold_ms=0.0):
    t = np.arange(x.size) / SR - hold_ms / 1000.0
    return x * np.exp(-np.maximum(t, 0) / (tau_ms / 1000.0))


def fade_out(x, ms):
    n = min(x.size, int(ms / 1000 * SR))
    if n > 1:
        x = x.copy()
        x[-n:] *= 0.5 * (1 + np.cos(np.linspace(0, np.pi, n)))
    return x


def fade_in(x, ms):
    n = min(x.size, int(ms / 1000 * SR))
    if n > 1:
        x = x.copy()
        x[:n] *= 0.5 * (1 - np.cos(np.linspace(0, np.pi, n)))
    return x


def place(dst, src, at_ms, gain=1.0):
    i = max(0, int(round(at_ms / 1000 * SR)))
    need = i + src.size
    if need > dst.size:
        dst = np.concatenate([dst, np.zeros(need - dst.size)])
    dst[i:i + src.size] += gain * src
    return dst


def envelope(x, ms=1.0):
    k = max(1, int(SR * ms / 1000))
    return np.sqrt(np.maximum(signal.convolve(x ** 2, np.ones(k) / k, mode="same"), 0))


def transient_shape(x, attack_db=3.0, fast_ms=1.0, slow_ms=20.0):
    """Envelope-difference transient shaper: boosts where the fast envelope leads the slow one."""
    if attack_db == 0:
        return x

    def follow(v, ms):
        a = np.exp(-1.0 / (SR * ms / 1000))
        return signal.lfilter([1 - a], [1, -a], v)
    e = np.abs(x)
    f, s = follow(e, fast_ms), follow(e, slow_ms)
    d = np.clip((f - s) / (np.maximum(f, s) + 1e-9), 0, 1)
    return x * (1 + (db(attack_db) - 1) * d)


def load_source(key):
    x, rate, _ = C.read_audio(os.path.join(SRC_DIR, key + ".wav"))
    assert rate == SR, key
    return C.to_mono(x)[:, 0].copy()


def limit_peaks(x, ceiling, look_ms=1.5):
    """Look-ahead peak limiter (ours): the gain dips to ceiling / |x| over a look_ms window on both sides of a peak,
    smoothed with a Hann window, so only the tips above the ceiling are turned down."""
    from scipy.ndimage import minimum_filter1d
    k = max(3, int(SR * look_ms / 1000) | 1)
    g = np.minimum(1.0, ceiling / (np.abs(x) + 1e-12))
    g = minimum_filter1d(g, size=2 * k + 1, mode="nearest")
    w = np.hanning(2 * k + 1)
    g = np.convolve(np.pad(g, k, mode="edge"), w / w.sum(), mode="valid")
    return x * g
