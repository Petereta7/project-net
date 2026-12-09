"""Measurements used to judge pass 2 against pass 1 (our own code).

phone_loss_db   level change after a 4th-order 300 Hz high-pass (a phone speaker stand-in); 0 = nothing lost.
hf_attack_ms    time from the file's onset (-40 dB re peak) to the peak of the > 1.5 kHz band's 1 ms envelope:
                how soon the part a phone can play tells "when".
hf_rise_ms      10 -> 90 % rise of that band's envelope.
crest_db        sample peak over the RMS of the first 100 ms from the onset: the density right after the crack
                (7-14 dB reads as a hit; 16+ is a tick with a faint tail, under 7 a flat wall).
crest_full_db   sample peak over the RMS of the whole active part (1 ms envelope above peak -50 dB).
e_lt300 / e_300_2k / e_gt2k   % of energy (Welch) below 300 Hz, 300 Hz - 2 kHz, above 2 kHz.
logmel_corr     Pearson correlation of two onset-aligned log-mel pictures (40 bands, 10 ms hop, 60 dB floor)."""
import numpy as np
from scipy import signal

from p2common import C, SR, envelope, hp


def load(path):
    x, rate, _ = C.read_audio(path)
    return C.resample(C.to_mono(x), rate, SR)[:, 0]


def hit_metrics(x):
    r = {}
    y = hp(x, 300, 4)
    r["phone_loss_db"] = round(float(10 * np.log10((y ** 2).sum() / ((x ** 2).sum() + 1e-20) + 1e-20)), 1)
    env = envelope(x, 1.0)
    act = np.flatnonzero(env > env.max() * 10 ** (-50 / 20))
    seg = x[act[0]:act[-1] + 1]
    r["crest_full_db"] = round(float(20 * np.log10(np.max(np.abs(x)) / (np.sqrt((seg ** 2).mean()) + 1e-12))), 1)
    on = C.onset_index(x[:, None], -40.0, -50.0, SR)
    first = x[on:on + int(0.1 * SR)]
    r["crest_db"] = round(float(20 * np.log10(np.max(np.abs(x)) / (np.sqrt((first ** 2).mean()) + 1e-12))), 1)
    h = envelope(hp(x, 1500, 4), 1.0)
    ip = int(h.argmax())
    r["hf_attack_ms"] = round((ip - on) / SR * 1000, 1)
    pre = h[:ip + 1]
    i90 = int(np.argmax(pre >= 0.9 * h[ip]))
    b = np.flatnonzero(pre[:i90 + 1] < 0.1 * h[ip])
    r["hf_rise_ms"] = round((i90 - (int(b[-1]) if b.size else 0)) / SR * 1000, 1)
    nper = min(x.size, 4096)
    f, p = signal.welch(x, SR, nperseg=nper, noverlap=nper // 2)
    tot = p.sum() + 1e-30
    r["e_lt300"] = round(float(p[f < 300].sum() / tot * 100), 1)
    r["e_300_2k"] = round(float(p[(f >= 300) & (f < 2000)].sum() / tot * 100), 1)
    r["e_gt2k"] = round(float(p[f >= 2000].sum() / tot * 100), 1)
    r["e_gt5k"] = round(float(p[f >= 5000].sum() / tot * 100), 1)
    r["centroid_hz"] = int((f * p).sum() / tot)
    r["dur_ms"] = int(x.size / SR * 1000)
    return r


def _mel_fb(nfft, nb=40, lo=60.0, hi=16000.0):
    m = np.linspace(2595 * np.log10(1 + lo / 700), 2595 * np.log10(1 + hi / 700), nb + 2)
    hz = 700 * (10 ** (m / 2595) - 1)
    f = np.fft.rfftfreq(nfft, 1 / SR)
    fb = np.zeros((nb, f.size))
    for i in range(nb):
        a, b, c = hz[i], hz[i + 1], hz[i + 2]
        fb[i] = np.clip(np.minimum((f - a) / (b - a), (c - f) / (c - b)), 0, None)
    return fb


_FB = _mel_fb(1024)


def logmel(x, frames=40):
    on = C.onset_index(x[:, None], -40.0, -50.0, SR)
    x = np.concatenate([x[on:], np.zeros(frames * 480 + 1024)])[: frames * 480 + 1024]
    _, _, z = signal.stft(x, SR, nperseg=1024, noverlap=1024 - 480, boundary=None)
    m = _FB @ (np.abs(z) ** 2)
    d = 10 * np.log10(m + 1e-12)
    return np.maximum(d, d.max() - 60.0)


def logmel_corr(a, b):
    la, lb = logmel(a), logmel(b)
    n = min(la.shape[1], lb.shape[1])
    return float(np.corrcoef(la[:, :n].ravel(), lb[:, :n].ravel())[0, 1])
