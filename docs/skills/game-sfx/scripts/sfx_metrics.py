"""Craft measurements for game one-shots (numpy + scipy). check_sfx.py, render_sfx.py and
compare_spectrogram.py share these, so a number means the same thing everywhere.

None of these can hear. Each one measures a specific flaw that made real sounds read as weak, toy-like
or "generated" (references/layering.md has the rule and the source for every limit):

  phone_loss_db      level change after a 300 Hz high-pass: what a phone speaker keeps
  hf_attack_ms       time the envelope above 1.5 kHz takes to climb 10 dB (-13 dB to -3 dB re its peak)
  crest_db           peak minus the RMS of the first 100 ms (how dense the sound is after its crack)
  hit_rise_db        level in the 30 ms after the hit minus the level in the 50 ms before it
  tone_purity        share of the energy within 1/3 octave of the one strongest partial
  logmel_corr        how alike two sounds are (Pearson correlation of log-mel pictures, onsets aligned)
  body_pitch_hz      the strongest partial between 50 and 800 Hz ("heavier never higher")
"""

from __future__ import annotations

import math

import numpy as np
from scipy import signal

import sfx_common as C

# ----------------------------------------------------------------------------- limits (one place)
PHONE_HP_HZ = 300.0
PHONE_MAX_LOSS_DB = -6.0        # WARN when a contact hit loses more than 6 dB to a phone speaker
ATTACK_BAND_HZ = 1500.0
ATTACK_MAX_MS = 15.0
CREST_MIN_DB, CREST_MAX_DB = 7.0, 14.0
HIT_RISE_MIN_DB = 4.0
PURITY_MAX = 0.80               # WARN when one partial carries more than this share
NEIGHBOUR_MAX_CORR = 0.98       # two hits inside one file
VARIATION_MAX_CORR = 0.995      # two takes of one sound
TIER_PITCH_SLACK = 1.03         # a heavier tier may sit up to half a semitone higher before it warns


def mono(x: np.ndarray) -> np.ndarray:
    return x.mean(axis=1) if x.ndim == 2 else x


def _db(p: float) -> float:
    return 10.0 * math.log10(max(float(p), 1e-20))


def phone_loss_db(x: np.ndarray, rate: int, hp_hz: float = PHONE_HP_HZ) -> float:
    """Energy after a 4th-order 300 Hz high-pass, re the full-band energy (dB, <= 0).
    -3 dB = half the energy sits under 300 Hz; -10 dB = the sound all but vanishes on a phone."""
    m = mono(x)
    y = signal.sosfilt(signal.butter(4, hp_hz, "highpass", fs=rate, output="sos"), m)
    return _db(np.sum(y * y) / (np.sum(m * m) + 1e-20))


def _smooth_env(m: np.ndarray, rate: int, win_ms: float) -> np.ndarray:
    n = max(1, int(win_ms * rate / 1000))
    return np.sqrt(np.convolve(m * m, np.ones(n) / n, mode="same"))


def hf_attack_ms(x: np.ndarray, rate: int, band_hz: float = ATTACK_BAND_HZ) -> float:
    """ms the envelope above `band_hz` (1 ms RMS) takes to climb 10 dB: from the last moment it is
    13 dB under its peak to the first moment it is within 3 dB of it. "Within 3 dB", not "the peak":
    a noisy burst's exact maximum falls at a random moment of its decay, its first near-peak does not.
    Full-band 10-90 % rise flags a whoosh leading into a hit; this band-limited climb does not."""
    m = mono(x)
    y = signal.sosfilt(signal.butter(4, band_hz, "highpass", fs=rate, output="sos"), m)
    env = _smooth_env(y, rate, 1.0)
    if env.max() <= 1e-9:
        return float("inf")  # nothing above the band: there is no attack to hear
    top = int(np.argmax(env >= env.max() * C.db_to_lin(-3.0)))
    below = np.flatnonzero(env[:top] < env.max() * C.db_to_lin(-13.0))
    start = int(below[-1]) + 1 if below.size else 0
    return (top - start) / rate * 1000.0


CREST_WINDOW_S = 0.100


def crest_db(x: np.ndarray, rate: int) -> float:
    """Sample peak minus the RMS of the first 100 ms from the onset: how dense the sound is right
    after its crack. The window is fixed, so a long quiet tail does not change the number."""
    m = mono(x)
    a = C.onset_index(m, rel_db=-40.0, rate=rate)
    seg = m[a: a + int(CREST_WINDOW_S * rate)]
    if seg.size == 0:
        seg = m
    rms = math.sqrt(float(np.mean(seg * seg)) + 1e-20)
    return C.lin_to_db(np.max(np.abs(m))) - C.lin_to_db(rms)


def main_hit_index(x: np.ndarray, rate: int) -> int:
    """Sample where the biggest level jump starts (5 ms blocks: 30 ms after vs 50 ms before).
    Use it only when the hit time is not known: a recipe knows it exactly (render_sfx.py)."""
    m = mono(x)
    b = max(1, int(0.005 * rate))
    nb = m.size // b
    if nb < 2:
        return 0
    p = (m[: nb * b].reshape(nb, b) ** 2).mean(axis=1)
    cs = np.concatenate([[0.0], np.cumsum(p)])
    best, best_i = -1e9, 0
    floor = 10 ** (-60 / 10)
    for i in range(nb):
        after = (cs[min(nb, i + 6)] - cs[i]) / max(1, min(nb, i + 6) - i)
        j = max(0, i - 10)
        before = (cs[i] - cs[j]) / max(1, i - j) if i > j else 0.0
        # weight by how loud the event is, so a tiny tick after silence does not beat the real hit
        score = _db(after + floor) - _db(before + floor) + 0.5 * _db(after + floor)
        if score > best:
            best, best_i = score, i
    return best_i * b


def hit_rise_db(x: np.ndarray, rate: int, hit_index: int | None = None) -> float:
    """RMS of the 30 ms after the hit minus RMS of the 50 ms before it (floor -60 dBFS).
    A file that starts on its hit rises from silence (large); a hit buried in its own wind-up does not."""
    m = mono(x)
    i = main_hit_index(m, rate) if hit_index is None else int(hit_index)
    floor = 10 ** (-60 / 10)
    after = m[i: i + int(0.030 * rate)]
    before = m[max(0, i - int(0.050 * rate)): i]
    pa = float(np.mean(after * after)) if after.size else 0.0
    pb = float(np.mean(before * before)) if before.size else 0.0
    return _db(pa + floor) - _db(pb + floor)


def _spectrum(m: np.ndarray, rate: int) -> tuple[np.ndarray, np.ndarray]:
    n = int(2 ** math.ceil(math.log2(max(m.size, 2048)))) * 2
    win = np.hanning(m.size) if m.size > 8 else np.ones(m.size)
    P = np.abs(np.fft.rfft(m * win, n)) ** 2
    return np.fft.rfftfreq(n, 1 / rate), P


def tone_purity(x: np.ndarray, rate: int, lo_hz: float = 40.0) -> tuple[float, float]:
    """(share, hz): the share of the energy above `lo_hz` that lies within 1/3 octave of the strongest
    partial, and that partial's frequency. A bare sine thump (even one that glides) reads near 1;
    a recorded hit or a layered one spreads over octaves. Whistles and UI tones are pure on purpose."""
    m = mono(x)
    a = C.onset_index(m, rel_db=-40.0, rate=rate)
    f, P = _spectrum(m[a:], rate)
    keep = f >= lo_hz
    f, P = f[keep], P[keep]
    tot = float(P.sum())
    if tot <= 0:
        return 0.0, 0.0
    # smooth over ~1/6 octave so a gliding partial counts as one
    fc = float(f[int(np.argmax(np.convolve(P, np.ones(9) / 9, mode="same")))])
    band = (f >= fc * 2 ** (-1 / 3)) & (f <= fc * 2 ** (1 / 3))
    return float(P[band].sum() / tot), fc


def body_pitch_hz(x: np.ndarray, rate: int, lo: float = 50.0, hi: float = 800.0) -> float:
    """Strongest partial between 50 and 800 Hz: the pitch a listener hears as the hit's size."""
    m = mono(x)
    f, P = _spectrum(m, rate)
    k = (f >= lo) & (f <= hi)
    if not k.any() or P[k].sum() <= 0:
        return 0.0
    return float(f[k][int(np.argmax(P[k]))])


def centroid_hz(x: np.ndarray, rate: int) -> float:
    f, P = _spectrum(mono(x), rate)
    return float((f * P).sum() / (P.sum() + 1e-20))


def band_shares(x: np.ndarray, rate: int, edges=(100, 300, 1500, 5000)) -> list[float]:
    """Energy share (0..1) below 100, 100-300, 300-1500, 1500-5000, above 5000 Hz."""
    f, P = _spectrum(mono(x), rate)
    tot = P.sum() + 1e-20
    e = [0.0, *edges, rate]
    return [float(P[(f >= e[i]) & (f < e[i + 1])].sum() / tot) for i in range(len(e) - 1)]


# ----------------------------------------------------------------------------- likeness
def _mel_fb(rate: int, n_fft: int, n_mels: int = 40, lo: float = 60.0, hi: float = 16000.0) -> np.ndarray:
    hi = min(hi, rate / 2)
    mel = lambda f: 2595.0 * np.log10(1 + f / 700.0)  # noqa: E731
    inv = lambda m: 700.0 * (10 ** (m / 2595.0) - 1)  # noqa: E731
    pts = inv(np.linspace(mel(lo), mel(hi), n_mels + 2))
    f = np.fft.rfftfreq(n_fft, 1 / rate)
    fb = np.zeros((n_mels, f.size))
    for i in range(n_mels):
        a, b, c = pts[i], pts[i + 1], pts[i + 2]
        fb[i] = np.clip(np.minimum((f - a) / (b - a), (c - f) / (c - b)), 0, None)
    return fb


def logmel(x: np.ndarray, rate: int, floor_db: float = -70.0) -> np.ndarray:
    """[mels, frames] dB picture from the onset on, re the file's own maximum, floored."""
    m = mono(x)
    m = m[C.onset_index(m, rel_db=-40.0, rate=rate):]
    n_fft, hop = 1024, 240
    if m.size < n_fft:
        m = np.concatenate([m, np.zeros(n_fft - m.size)])
    _, _, Z = signal.stft(m, fs=rate, nperseg=n_fft, noverlap=n_fft - hop, boundary=None, padded=True)
    M = _mel_fb(rate, n_fft) @ (np.abs(Z) ** 2)
    L = 10 * np.log10(M + 1e-20)
    return np.maximum(L - L.max(), floor_db)


def logmel_corr(x1: np.ndarray, r1: int, x2: np.ndarray, r2: int) -> float:
    """Pearson correlation of two log-mel pictures over the frames where either still sounds.
    1.0 = the same sound again. Takes of one sound should stay at or under 0.995."""
    if r1 != r2:
        x2 = C.resample(mono(x2)[:, None], r2, r1)[:, 0]
    A, B = logmel(x1, r1), logmel(x2, r1)
    n = max(A.shape[1], B.shape[1])
    pad = lambda M: np.pad(M, ((0, 0), (0, n - M.shape[1])), constant_values=-70.0)  # noqa: E731
    A, B = pad(A), pad(B)
    live = (A.max(axis=0) > -60.0) | (B.max(axis=0) > -60.0)
    a, b = A[:, live].ravel(), B[:, live].ravel()
    if a.size < 4 or a.std() < 1e-9 or b.std() < 1e-9:
        return 1.0
    return float(np.corrcoef(a, b)[0, 1])


def split_events(x: np.ndarray, rate: int, min_gap_ms: float = 15.0, rise_db: float = 6.0) -> list[tuple[int, int]]:
    """(start, end) sample ranges of the separate hits inside one file: a new event starts where the
    2 ms level above 1.5 kHz jumps `rise_db` above the level of the 10 ms before it, at least `min_gap_ms` after the
    last one. A block's two-hand "thup-thup" gives two; one clean hit gives one."""
    full = mono(x)
    # judged above 1.5 kHz: a second slap that lands on the first one's ringing body still shows there
    m = signal.sosfilt(signal.butter(4, ATTACK_BAND_HZ, "highpass", fs=rate, output="sos"), full)
    b = max(1, int(0.002 * rate))
    nb = m.size // b
    if nb < 4:
        return [(0, full.size)]
    lv = 10 * np.log10((m[: nb * b].reshape(nb, b) ** 2).mean(axis=1) + 1e-12)
    peak = lv.max()
    starts, last = [], -10 ** 9
    gap = max(1, int(min_gap_ms / 2))
    for i in range(nb):
        prev = lv[max(0, i - 5): i].max() if i else -120.0
        if lv[i] > peak - 20 and lv[i] - prev >= rise_db and i - last >= gap:
            starts.append(i)
            last = i
    if not starts:
        return [(0, full.size)]
    out = []
    for k, s in enumerate(starts):
        e = starts[k + 1] if k + 1 < len(starts) else nb
        out.append((s * b, e * b))
    return out


def summary(x: np.ndarray, rate: int, hit_index: int | None = None) -> dict:
    share, hz = tone_purity(x, rate)
    return {
        "phone_loss_db": round(phone_loss_db(x, rate), 2),
        "hf_attack_ms": round(hf_attack_ms(x, rate), 2),
        "crest_db": round(crest_db(x, rate), 2),
        "hit_rise_db": round(hit_rise_db(x, rate, hit_index), 2),
        "tone_purity": round(share, 3),
        "tone_hz": round(hz, 1),
        "body_pitch_hz": round(body_pitch_hz(x, rate), 1),
        "centroid_hz": round(centroid_hz(x, rate), 0),
    }
