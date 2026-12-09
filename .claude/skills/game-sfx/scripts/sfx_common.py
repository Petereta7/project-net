"""Shared audio helpers for the game-sfx scripts (numpy + scipy only; ffmpeg optional).

Loudness follows ITU-R BS.1770-4/-5 (K-weighting, 400 ms blocks with 75 % overlap,
absolute gate -70 LUFS, relative gate -10 LU, -0.691 offset) and EBU R128 / Tech 3341
(momentary = 400 ms window, short-term = 3 s window). True peak uses 4x oversampling
(BS.1770 Annex 2). K-weighting coefficients are computed for any sample rate from the
constants used by pyloudnorm / the bs1770 crate, which reproduce BS.1770 Table 1/2 at 48 kHz.
"""

from __future__ import annotations

import io
import math
import os
import shutil
import subprocess
import wave

import numpy as np
from scipy import signal
from scipy.io import wavfile

# ----------------------------------------------------------------------------- constants
ABS_GATE_LUFS = -70.0
REL_GATE_LU = -10.0
BLOCK_S = 0.400
OVERLAP = 0.75
SILENCE_DBFS = -60.0  # below this a sample counts as silent for start/end click checks
# Masters (WAV/FLAC) go into Roblox's transcoder, i.e. a lossy encoder: EBU Tech 3344 puts the
# encoder input at <= -2 dBTP (codec overshoot); decoded lossy files must stay <= -1 dBTP (R128).
MASTER_TP_DBTP = -2.0
LOSSY_TP_DBTP = -1.0
LOSSY_EXTS = (".ogg", ".mp3", ".opus", ".m4a", ".aac")


def db_to_lin(db: float) -> float:
    return 10.0 ** (db / 20.0)


def lin_to_db(x: float) -> float:
    return 20.0 * math.log10(max(float(x), 1e-12))


def have_ffmpeg() -> bool:
    return shutil.which("ffmpeg") is not None


# ----------------------------------------------------------------------------- I/O
def _pcm_to_float(data: np.ndarray) -> np.ndarray:
    if data.dtype == np.int16:
        return data.astype(np.float64) / 32768.0
    if data.dtype == np.int32:
        return data.astype(np.float64) / 2147483648.0
    if data.dtype == np.uint8:
        return (data.astype(np.float64) - 128.0) / 128.0
    return data.astype(np.float64)


def read_audio(path: str) -> tuple[np.ndarray, int, dict]:
    """Return (samples [n, ch] float64 in -1..1, sample_rate, info). Non-WAV goes through ffmpeg."""
    ext = os.path.splitext(path)[1].lower()
    info = {"path": path, "ext": ext, "container_rate": None, "container_channels": None, "codec": None}
    if ext == ".wav":
        try:
            rate, data = wavfile.read(path)
        except ValueError:
            # 24-bit WAV on old scipy etc.: fall back to ffmpeg
            return _read_ffmpeg(path, info)
        x = _pcm_to_float(data)
        if x.ndim == 1:
            x = x[:, None]
        info.update(container_rate=rate, container_channels=x.shape[1], codec=f"pcm_{data.dtype}")
        return x, rate, info
    return _read_ffmpeg(path, info)


def _probe(path: str) -> tuple[int, int, str]:
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries",
         "stream=sample_rate,channels,codec_name", "-of", "default=nw=1", path],
        capture_output=True, text=True, check=True,
    ).stdout
    vals = dict(line.split("=", 1) for line in out.strip().splitlines() if "=" in line)
    return int(vals["sample_rate"]), int(vals["channels"]), vals.get("codec_name", "?")


def _read_ffmpeg(path: str, info: dict) -> tuple[np.ndarray, int, dict]:
    if not have_ffmpeg():
        raise RuntimeError(f"{path}: not a WAV and ffmpeg is not installed")
    rate, ch, codec = _probe(path)
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-acodec", "pcm_f32le", "-"],
        capture_output=True, check=True,
    ).stdout
    x = np.frombuffer(raw, dtype="<f4").astype(np.float64)
    x = x.reshape(-1, ch)
    info.update(container_rate=rate, container_channels=ch, codec=codec)
    return x, rate, info


def write_wav(path: str, x: np.ndarray, rate: int, bits: int = 16) -> None:
    """Write PCM WAV (16 or 24 bit) with TPDF dither at 16 bit."""
    if x.ndim == 1:
        x = x[:, None]
    x = np.clip(x, -1.0, 1.0)
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    if bits == 16:
        rng = np.random.default_rng(0)
        d = (rng.random(x.shape) - rng.random(x.shape)) / 32768.0
        q = np.clip(np.round((x + d) * 32767.0), -32768, 32767).astype("<i2")
        # keep exact digital silence silent (dither would add noise at the edges)
        q[np.abs(x) < 1e-9] = 0
        wavfile.write(path, rate, q if q.shape[1] > 1 else q[:, 0])
        return
    if bits == 24:
        q = np.clip(np.round(x * 8388607.0), -8388608, 8388607).astype("<i4")
        b = q.astype("<i4").view(np.uint8).reshape(q.shape + (4,))[..., :3]
        with wave.open(path, "wb") as w:
            w.setnchannels(x.shape[1])
            w.setsampwidth(3)
            w.setframerate(rate)
            w.writeframes(b.tobytes())
        return
    raise ValueError("bits must be 16 or 24")


def write_ogg(path: str, x: np.ndarray, rate: int, quality: float = 6.0) -> bool:
    """Encode Ogg Vorbis via ffmpeg/libvorbis (q6 ~ 190 kbps stereo). Returns False if ffmpeg is missing."""
    if not have_ffmpeg():
        return False
    if x.ndim == 1:
        x = x[:, None]
    buf = io.BytesIO()
    wavfile.write(buf, rate, np.clip(x, -1, 1).astype(np.float32))
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-f", "wav", "-i", "-", "-map_metadata", "-1", "-fflags", "+bitexact",
         "-flags:a", "+bitexact", "-c:a", "libvorbis", "-q:a", str(quality), path],  # bitexact: same bytes every run
        input=buf.getvalue(), check=True,
    )
    return True


# ----------------------------------------------------------------------------- loudness
def _k_weight_sos(rate: int) -> np.ndarray:
    # Stage 1: high shelf (head effects)
    f0, g, q = 1681.974450955533, 3.999843853973347, 0.7071752369554196
    k = math.tan(math.pi * f0 / rate)
    vh = 10 ** (g / 20.0)
    vb = vh ** 0.4996667741545416
    a0 = 1.0 + k / q + k * k
    s1 = [(vh + vb * k / q + k * k) / a0, 2.0 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0,
          1.0, 2.0 * (k * k - 1.0) / a0, (1.0 - k / q + k * k) / a0]
    # Stage 2: RLB high-pass
    f0, q = 38.13547087602444, 0.5003270373238773
    k = math.tan(math.pi * f0 / rate)
    d = 1.0 + k / q + k * k
    s2 = [1.0, -2.0, 1.0, 1.0, 2.0 * (k * k - 1.0) / d, (1.0 - k / q + k * k) / d]
    return np.array([s1, s2])


def channel_weights(ch: int) -> np.ndarray:
    # BS.1770 Table 3: L, R, C = 1.0; Ls, Rs = 1.41; LFE excluded. Mono/stereo only here.
    if ch <= 3:
        return np.ones(ch)
    w = np.ones(ch)
    if ch >= 5:
        w[-2:] = 1.41
    return w


def _block_powers(x: np.ndarray, rate: int, block_s: float, hop_s: float, pad_to_block: bool) -> np.ndarray:
    """Per-block channel-weighted mean square of the K-weighted signal."""
    if x.ndim == 1:
        x = x[:, None]
    y = signal.sosfilt(_k_weight_sos(rate), x, axis=0)
    n = int(round(block_s * rate))
    hop = max(1, int(round(hop_s * rate)))
    if pad_to_block and y.shape[0] < n:
        y = np.vstack([y, np.zeros((n - y.shape[0], y.shape[1]))])
    if y.shape[0] < n:
        return np.zeros(0)
    w = channel_weights(y.shape[1])
    csum = np.vstack([np.zeros((1, y.shape[1])), np.cumsum(y * y, axis=0)])
    starts = np.arange(0, y.shape[0] - n + 1, hop)
    ms = (csum[starts + n] - csum[starts]) / n  # [blocks, ch]
    return ms @ w


def _power_to_lufs(p):
    return -0.691 + 10.0 * np.log10(np.maximum(p, 1e-20))


def integrated_lufs(x: np.ndarray, rate: int) -> float:
    """BS.1770 gated integrated loudness. -inf if nothing passes the gates (or shorter than 400 ms)."""
    p = _block_powers(x, rate, BLOCK_S, BLOCK_S * (1 - OVERLAP), pad_to_block=False)
    if p.size == 0:
        return float("-inf")
    l = _power_to_lufs(p)
    keep = l > ABS_GATE_LUFS
    if not keep.any():
        return float("-inf")
    rel = _power_to_lufs(p[keep].mean()) + REL_GATE_LU
    keep2 = keep & (l > rel)
    if not keep2.any():
        return float("-inf")
    return float(_power_to_lufs(p[keep2].mean()))


def momentary_max_lufs(x: np.ndarray, rate: int, hop_s: float = 0.010) -> float:
    """Max momentary loudness (400 ms sliding window, 10 ms hop). Files shorter than 400 ms are
    zero-padded to one window, so a one-shot's energy is averaged over 400 ms like a meter would."""
    p = _block_powers(x, rate, BLOCK_S, hop_s, pad_to_block=True)
    if p.size == 0:
        return float("-inf")
    return float(_power_to_lufs(p.max()))


def short_term_max_lufs(x: np.ndarray, rate: int) -> float:
    p = _block_powers(x, rate, 3.0, 0.1, pad_to_block=True)
    return float(_power_to_lufs(p.max())) if p.size else float("-inf")


def sample_peak_dbfs(x: np.ndarray) -> float:
    return lin_to_db(np.max(np.abs(x))) if x.size else float("-inf")


def true_peak_dbtp(x: np.ndarray, rate: int) -> float:
    """BS.1770 Annex 2 style: 4x oversampling (polyphase FIR) then absolute max."""
    if x.ndim == 1:
        x = x[:, None]
    factor = 4 if rate < 96000 else 2
    pad = np.vstack([x, np.zeros((64, x.shape[1]))])
    up = signal.resample_poly(pad, factor, 1, axis=0)
    return lin_to_db(max(np.max(np.abs(up)), np.max(np.abs(x))))


def measure(x: np.ndarray, rate: int) -> dict:
    return {
        "duration_s": x.shape[0] / rate,
        "integrated_lufs": integrated_lufs(x, rate),
        "momentary_max_lufs": momentary_max_lufs(x, rate),
        "sample_peak_dbfs": sample_peak_dbfs(x),
        "true_peak_dbtp": true_peak_dbtp(x, rate),
    }


# ----------------------------------------------------------------------------- DSP helpers
def to_mono(x: np.ndarray) -> np.ndarray:
    if x.ndim == 1:
        return x[:, None]
    if x.shape[1] == 1:
        return x
    return x.mean(axis=1, keepdims=True)  # -6 dB-ish for correlated L/R; renormalise afterwards


def resample(x: np.ndarray, rate: int, target: int) -> np.ndarray:
    if rate == target:
        return x
    g = math.gcd(rate, target)
    return signal.resample_poly(x, target // g, rate // g, axis=0)


def remove_dc(x: np.ndarray, rate: int, hp_hz: float = 20.0, circular: bool = False) -> np.ndarray:
    """Mean subtraction + 2nd-order high-pass. circular=True for loops: filter two laps and keep the
    second, so the filter state at the seam is continuous (no seam click)."""
    x = x - x.mean(axis=0, keepdims=True)
    sos = signal.butter(2, hp_hz, "highpass", fs=rate, output="sos")
    if circular:
        n = x.shape[0]
        return signal.sosfilt(sos, np.concatenate([x, x], axis=0), axis=0)[n:]
    return signal.sosfilt(sos, x, axis=0)


ONSET_BLOCK_S = 0.0005  # onset is judged on 0.5 ms max-abs blocks, so noisy slow rises read stably


def onset_index(x: np.ndarray, rel_db: float = -40.0, abs_db: float = -50.0, rate: int = 48000) -> int:
    """Start of the first 0.5 ms block whose peak is above max(abs_db dBFS, file peak + rel_db).
    trim() and check_sfx.py both use this, so a trimmed file reads ~0 ms lead."""
    a = np.max(np.abs(x), axis=1) if x.ndim == 2 else np.abs(x)
    if a.size == 0:
        return 0
    thr = max(db_to_lin(abs_db), a.max() * db_to_lin(rel_db))
    b = max(1, int(round(ONSET_BLOCK_S * rate)))
    nb = -(-a.size // b)
    pad = np.zeros(nb * b)
    pad[: a.size] = a
    blocks = pad.reshape(nb, b).max(axis=1)
    idx = np.flatnonzero(blocks > thr)
    return int(idx[0]) * b if idx.size else a.size


def offset_index(x: np.ndarray, rel_db: float = -60.0, abs_db: float = -70.0) -> int:
    """One past the last sample louder than max(abs_db dBFS, peak + rel_db)."""
    a = np.max(np.abs(x), axis=1) if x.ndim == 2 else np.abs(x)
    if a.size == 0:
        return 0
    thr = max(db_to_lin(abs_db), a.max() * db_to_lin(rel_db))
    idx = np.flatnonzero(a > thr)
    return int(idx[-1]) + 1 if idx.size else 0


def trim(x: np.ndarray, rate: int, pre_ms: float = 0.5, post_ms: float = 5.0,
         head_rel_db: float = -40.0, tail_rel_db: float = -60.0) -> np.ndarray:
    s = max(0, onset_index(x, head_rel_db, rate=rate) - int(pre_ms * rate / 1000))
    e = min(x.shape[0], offset_index(x, tail_rel_db) + int(post_ms * rate / 1000))
    if e <= s:
        return x[:0]
    return x[s:e]


def fade(x: np.ndarray, rate: int, in_ms: float = 1.0, out_ms: float = 10.0) -> np.ndarray:
    """Raised-cosine fades so the first and last samples are exactly 0 (no click)."""
    x = x.copy()
    n = x.shape[0]
    ni = min(n, max(1, int(in_ms * rate / 1000)))
    no = min(n, max(1, int(out_ms * rate / 1000)))
    fi = 0.5 - 0.5 * np.cos(np.linspace(0, math.pi, ni))
    fo = 0.5 + 0.5 * np.cos(np.linspace(0, math.pi, no))
    x[:ni] *= fi[:, None] if x.ndim == 2 else fi
    x[n - no:] *= fo[:, None] if x.ndim == 2 else fo
    return x


def limit(x: np.ndarray, rate: int, ceiling_db: float = -1.0, lookahead_ms: float = 1.5,
          release_ms: float = 60.0) -> np.ndarray:
    """Simple look-ahead peak limiter on sample peaks (true-peak re-check is done by the caller)."""
    ceil = db_to_lin(ceiling_db)
    a = np.max(np.abs(x), axis=1) if x.ndim == 2 else np.abs(x)
    need = np.minimum(1.0, ceil / np.maximum(a, 1e-12))
    la = max(1, int(lookahead_ms * rate / 1000))
    # min over the look-ahead window so gain is already down when the peak arrives
    from scipy.ndimage import minimum_filter1d
    g = minimum_filter1d(need, size=2 * la + 1, mode="nearest")
    # smooth release (one-pole), instant attack already handled by the window min
    rel = math.exp(-1.0 / (release_ms * rate / 1000))
    out = np.empty_like(g)
    cur = 1.0
    for i, v in enumerate(g):
        cur = v if v < cur else v + (cur - v) * rel
        out[i] = cur
    out = np.minimum(out, g)
    return x * (out[:, None] if x.ndim == 2 else out)


def normalize(x: np.ndarray, rate: int, target_lufs: float, mode: str = "momentary",
              tp_ceiling_db: float = MASTER_TP_DBTP, use_limiter: bool = False) -> tuple[np.ndarray, dict]:
    """Gain to target loudness ('momentary' = max momentary, 'integrated' = BS.1770 gated).
    The gain is capped so the true peak stays at or below tp_ceiling_db, unless use_limiter."""
    cur = momentary_max_lufs(x, rate) if mode == "momentary" else integrated_lufs(x, rate)
    if not math.isfinite(cur):
        return x, {"gain_db": 0.0, "peak_limited": False, "limited": False}
    gain_db = target_lufs - cur
    y = x * db_to_lin(gain_db)
    tp = true_peak_dbtp(y, rate)
    note = {"gain_db": gain_db, "peak_limited": False, "limited": False}
    if tp > tp_ceiling_db:
        if use_limiter:
            # limit, re-measure, add make-up gain, repeat: converges on the target at the ceiling
            measure_fn = momentary_max_lufs if mode == "momentary" else integrated_lufs
            g = gain_db
            for _ in range(8):
                y = limit(x * db_to_lin(g), rate, tp_ceiling_db - 0.3)
                for _ in range(3):
                    if true_peak_dbtp(y, rate) <= tp_ceiling_db:
                        break
                    y = limit(y, rate, tp_ceiling_db - 0.6)
                err = target_lufs - measure_fn(y, rate)
                if abs(err) < 0.15:
                    break
                g += err
            note["gain_db"] = g
            note["limited"] = True
        else:
            back = tp - tp_ceiling_db + 0.05
            y = y * db_to_lin(-back)
            note["gain_db"] -= back
            note["peak_limited"] = True
    return y, note


def semitones_to_speed(st: float) -> float:
    return 2.0 ** (st / 12.0)


def pitch_shift_resample(x: np.ndarray, st: float) -> np.ndarray:
    """Tape-style pitch shift (changes length too), same as Roblox PlaybackSpeed."""
    if abs(st) < 1e-6:
        return x
    from fractions import Fraction
    fr = Fraction(semitones_to_speed(st)).limit_denominator(500)
    # output rate stays the same; reading `speed` times faster = resample by 1/speed
    return signal.resample_poly(x, fr.denominator, fr.numerator, axis=0)
