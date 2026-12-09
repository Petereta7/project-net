"""Pass-2 synthesis (our own code): the layers no CC0 recording covers.

ball     the ball's pitched resonance, 130-400 Hz: the "phone weight" under every contact hit
sub      the hitter-only sub thump (with harmonics, so a phone still gets a hint)
ping     the tape ping partial
rise     the rising noise band under the spike wind-up
whistle  pea whistle v2: 35-45 Hz pea flutter (AM 30-50 % + FM), breath 2-6 kHz at -15 dB, 5-10 ms chiff, hall tail
crowd    crowd v2: formant voice grains (murmur syllables, cheers, "ohh"), hand claps, consonant hiss > 5 kHz,
         a gym impulse response. Still synthetic: replace with a recording before release."""
import numpy as np
from scipy import signal

from p2common import SR, bp, db, hp, lp


def _t(ms):
    return np.arange(int(ms / 1000 * SR)) / SR


def ball(f=200.0, tau=28.0, drop=0.25, hard=1.5, dur=160.0, phase=0.0):
    t = _t(dur)
    glide = 1 + drop * np.exp(-t / 0.010)
    y = np.zeros(t.size)
    for r, a in ((1.0, 1.0), (1.93, 0.42), (2.81, 0.2), (3.9, 0.08)):
        ph = 2 * np.pi * np.cumsum(f * r * glide) / SR
        y += a * np.sin(ph + phase * r) * np.exp(-t / (tau / 1000 / r ** 0.6))
    y *= 1 - np.exp(-t / 0.0008)
    y = np.tanh(hard * y / np.max(np.abs(y))) / np.tanh(hard)
    return y * 10 ** (-3 / 20)


def sub(f0=92.0, f1=52.0, tau=95.0, dur=520.0, hard=2.2):
    t = _t(dur)
    f = f1 + (f0 - f1) * np.exp(-t / 0.035)
    y = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / (tau / 1000)) * (1 - np.exp(-t / 0.002))
    y = np.tanh(hard * y) / np.tanh(hard)  # odd harmonics at 3f, 5f: 160-450 Hz
    y += 0.25 * np.sin(4 * np.pi * np.cumsum(f) / SR) * np.exp(-t / (tau / 1400))
    return y * 10 ** (-3 / 20)


def ping(f=640.0, tau=70.0, dur=420.0):
    t = _t(dur)
    y = np.zeros(t.size)
    for r, a, d in ((1.0, 1.0, 1.0), (2.0, 0.5, 0.7), (2.76, 0.35, 0.5), (5.4, 0.18, 0.3)):
        y += a * np.sin(2 * np.pi * f * r * t) * np.exp(-t / (tau * d / 1000))
    return y * (1 - np.exp(-t / 0.0005)) * 10 ** (-6 / 20)


def rise(dur=380.0, lo=250.0, hi=2400.0, power=2.0, seed=7):
    """A rising noise band (the build under a wind-up): 8 band-passed noise bands, each fading in and out as the
    centre climbs lo -> hi, under a (t/T)^power envelope. Fixed seed: the same build every time."""
    rng = np.random.default_rng(seed)
    t = _t(dur)
    u = t / t[-1]
    x = rng.standard_normal(t.size)
    centres = np.geomspace(lo, hi, 8)
    pos = u ** 1.3 * 7
    y = np.zeros(t.size)
    for i, fc in enumerate(centres):
        y += bp(x, fc / 1.35, fc * 1.35) * np.exp(-0.5 * ((pos - i) / 0.8) ** 2)
    return y * u ** power


# ---------------------------------------------------------------------------------------------- whistle
def _room_ir(rng, rt60=1.1, dur=1.3, bright=5000.0):
    t = np.arange(int(dur * SR)) / SR
    n = rng.standard_normal(t.size)
    ir = lp(n, bright) * np.exp(-6.9 * t / rt60) + hp(n, bright) * np.exp(-6.9 * t / (rt60 * 0.45)) * 0.6
    ir *= 1 - np.exp(-t / 0.012)
    return ir / np.sqrt((ir ** 2).sum())


def whistle(rng, pattern="short"):
    blasts = {"short": [(0.0, 0.36)], "long": [(0.0, 0.95)], "double": [(0.0, 0.20), (0.31, 0.26)]}[pattern]
    total = blasts[-1][0] + blasts[-1][1] + 0.32
    out = np.zeros(int(total * SR))
    f0 = 2780.0 * (1 + rng.uniform(-0.01, 0.01))
    for start, length in blasts:
        t = np.arange(int(length * SR)) / SR
        n = t.size
        # the pea: a 35-45 Hz flutter whose rate wanders; it dips level and pitch together
        rate = rng.uniform(37, 43) * (1 + 0.08 * lp(rng.standard_normal(n), 6.0) * 6) * (1 - 0.12 * np.exp(-t / 0.05))
        ph_pea = 2 * np.pi * np.cumsum(rate) / SR + rng.uniform(0, 6.28)
        pea = 0.5 * (1 + np.sin(ph_pea))
        pea = pea ** 1.6  # sharper dips than a sine
        depth = rng.uniform(0.38, 0.46)
        am = 1 - depth * (1 - pea) * 2 / 1.25
        am = np.clip(am, 0.15, None)
        blow = 1 + 0.018 * (1 - np.exp(-t / 0.02)) - 0.03 * np.exp(-t / 0.012) - 0.02 * np.clip((t - (length - 0.05)) / 0.05, 0, 1)
        f = f0 * blow * (1 - 0.022 * (1 - pea))
        ph = 2 * np.pi * np.cumsum(f) / SR
        tone = np.sin(ph) + 0.22 * np.sin(2 * ph + 0.5) + 0.07 * np.sin(3 * ph) + 0.10 * np.sin(1.073 * ph + 1.0)
        breath = bp(rng.standard_normal(n), 2000, 6000)
        breath = breath / np.sqrt((breath ** 2).mean()) * np.sqrt((tone ** 2).mean()) * db(-15) * (0.7 + 0.6 * (1 - pea))
        env = np.clip(t / 0.007, 0, 1) ** 0.7 * np.clip((length - t) / 0.035, 0, 1)
        chiff = hp(rng.standard_normal(n), 1500) * np.exp(-t / 0.004) * (1 - np.exp(-t / 0.0006))
        chiff = chiff / (np.max(np.abs(chiff)) + 1e-9) * 0.9
        y = (tone * am + breath) * env + chiff
        i = int(start * SR)
        out[i:i + n] += y
    wet = signal.fftconvolve(out, _room_ir(rng, 0.6, 0.6, 6000.0))[: out.size]
    return out + db(-17) * wet / (np.max(np.abs(wet)) + 1e-9) * np.max(np.abs(out))


# ------------------------------------------------------------------------------------------------ crowd
# (F1, F2, F3) of shouted vowels; women/children scale formants up
VOWELS = {"a": (800, 1250, 2600), "e": (560, 1900, 2600), "o": (520, 880, 2500), "u": (380, 950, 2400), "i": (330, 2300, 3000),
          "ae": (700, 1700, 2500)}


def _voice(rng, dur, f_a, f_b, v_a, v_b, breath=0.3, scale=1.0, arch=0.1):
    n = int(dur * SR)
    u = np.arange(n) / n
    f0 = f_a * (f_b / f_a) ** u * (1 + arch * np.sin(np.pi * u)) * (1 + 0.02 * np.sin(2 * np.pi * rng.uniform(4, 7) * u * dur))
    f0 *= 1 + 0.012 * lp(rng.standard_normal(n), 30.0) * 8
    ph = np.cumsum(f0) / SR
    src = 2 * (ph % 1.0) - 1
    src = lp(src, 1400.0, 1) * 2.0 + src * 0.25
    noise = rng.standard_normal(n)
    src = src * (1 - breath) + noise * breath * 0.9
    y = np.zeros(n)
    w = 0.5 - 0.5 * np.cos(np.pi * np.clip((u - 0.25) / 0.5, 0, 1))  # vowel glide a -> b
    for vow, wt in ((v_a, 1 - w), (v_b, w)):
        if v_a == v_b and vow is v_b and wt is w:
            continue
        acc = np.zeros(n)
        for fk, g, q in zip(VOWELS[vow], (1.0, 0.7, 0.35), (5.0, 9.0, 11.0)):
            b, a = signal.iirpeak(min(fk * scale, 9000), q, fs=SR)
            acc += g * signal.lfilter(b, a, src)
        y += acc * (wt if v_a != v_b else 1.0)
    y += 0.05 * hp(noise, 4000) * breath  # air above the formants
    att, rel = rng.uniform(0.03, 0.08), rng.uniform(0.25, 0.45)
    env = np.clip(u * dur / att, 0, 1) * np.clip((1 - u) * dur / (rel * dur), 0, 1) ** 1.5
    return y * env / (np.sqrt((y ** 2).mean()) + 1e-9)


def _clap(rng):
    n = int(0.06 * SR)
    t = np.arange(n) / SR
    x = rng.standard_normal(n)
    fc = rng.uniform(900, 2600)
    b, a = signal.iirpeak(fc, 1.3, fs=SR)
    y = signal.lfilter(b, a, x) * 2.0 + 0.5 * hp(x, 3500)
    return y * np.exp(-t / rng.uniform(0.004, 0.010)) * (1 - np.exp(-t / 0.0004))


def _consonant(rng):
    n = int(rng.uniform(0.03, 0.09) * SR)
    y = hp(rng.standard_normal(n), rng.uniform(3000, 6500))
    return y * np.hanning(n)


def _add(mix, y, at, g, wrap):
    n = mix.size
    i = int(at * SR)
    if wrap:
        idx = (i + np.arange(y.size)) % n
        np.add.at(mix, idx, g * y)
    else:
        if i >= n:
            return
        m = min(y.size, n - i)
        mix[i:i + m] += g * y[:m]


def crowd(rng, kind="bed", dur=12.0):
    """kind: bed (seamless loop), swell (rises and falls), roar (bursts in), ohh (a collective groan)."""
    n = int(dur * SR)
    wrap = kind == "bed"
    voices, claps, hiss = np.zeros(n), np.zeros(n), np.zeros(n)

    def person():
        female = rng.random() < 0.45
        return (rng.uniform(170, 260) if female else rng.uniform(95, 150)), (1.16 if female else 1.0)

    def dist():  # (gain, low-pass) of a seat: far seats are quieter and duller
        d = rng.uniform(0.0, 1.0)
        return 10 ** (-(18 * d) / 20), 8500 - 4500 * d

    def murmur(count, t0, t1, level=1.0):
        for _ in range(count):
            f, sc = person()
            g, cut = dist()
            va = list(VOWELS)[rng.integers(len(VOWELS))]
            vb = list(VOWELS)[rng.integers(len(VOWELS))]
            y = _voice(rng, rng.uniform(0.11, 0.26), f * rng.uniform(0.9, 1.25), f * rng.uniform(0.85, 1.1), va, vb, breath=rng.uniform(0.15, 0.4), scale=sc)
            at = rng.uniform(t0, t1)
            _add(voices, lp(y, cut), at, g * level, wrap)
            if rng.random() < 0.6:
                _add(hiss, _consonant(rng), at - 0.04 if at > 0.05 else at, g * level * 0.5, wrap)

    def cheers(count, onset, level=1.0, long=(0.5, 1.4)):
        for _ in range(count):
            f, sc = person()
            g, cut = dist()
            style = rng.random()
            d = rng.uniform(*long)
            if style < 0.45:  # "yeaah" / "waay"
                y = _voice(rng, d, f * rng.uniform(1.7, 2.4), f * rng.uniform(1.4, 2.0), "e", "a", rng.uniform(0.35, 0.6), sc, 0.15)
            elif style < 0.8:  # "wooo"
                y = _voice(rng, d, f * rng.uniform(2.2, 3.2), f * rng.uniform(1.8, 2.6), "u", "u", rng.uniform(0.25, 0.45), sc, 0.25)
            else:  # "aaah"
                y = _voice(rng, d, f * rng.uniform(1.6, 2.2), f * rng.uniform(1.2, 1.7), "a", "a", rng.uniform(0.45, 0.7), sc, 0.1)
            _add(voices, lp(y, cut + 1500), onset(), g * level, wrap)

    def clappers(count, gain_at, t0=0.0, t1=None):
        t1 = dur if t1 is None else t1
        for _ in range(count):
            g, cut = dist()
            rate = rng.uniform(2.8, 4.6)
            t = t0 + rng.uniform(0, 0.5)
            own = _clap(rng)
            while t < t1:
                ga = gain_at(t)
                if ga > 0.02:
                    _add(claps, lp(own * rng.uniform(0.8, 1.2), cut + 3000), t, g * ga, wrap)
                t += 1 / rate * (1 + 0.07 * rng.standard_normal())

    if kind == "bed":
        murmur(int(110 * dur), 0, dur)
        cheers(int(dur / 2.5), lambda: rng.uniform(0, dur), 0.5, (0.3, 0.7))
        c0 = rng.uniform(0, dur, 5)
        clappers(5, lambda t: 0.5 * float(np.any(np.abs(((t - c0 + dur / 2) % dur) - dur / 2) < 0.6)))
    elif kind == "swell":
        pk = 0.42 * dur
        shape = lambda t: float(np.exp(-((t - pk) / (0.24 * dur)) ** 2))  # noqa: E731
        murmur(int(60 * dur), 0, dur, 0.7)

        def onset():
            while True:
                t = rng.uniform(0, dur * 0.85)
                if rng.random() < shape(t + 0.3):
                    return t
        cheers(150, onset, 1.0)
        clappers(34, shape)
    elif kind == "roar":
        murmur(int(30 * dur), 0, dur, 0.5)
        cheers(170, lambda: abs(rng.normal(0.0, 0.22)) + rng.uniform(0, 0.08), 1.0, (0.7, 1.9))
        cheers(40, lambda: rng.uniform(0.5, dur * 0.6), 0.8, (0.5, 1.0))
        clappers(46, lambda t: float(np.clip(t / 0.5, 0, 1) * np.exp(-max(t - 1.4, 0) / 0.8)), 0.15)
        for _ in range(2):  # finger whistles
            d = rng.uniform(0.3, 0.6)
            tt = np.arange(int(d * SR)) / SR
            fw = rng.uniform(2100, 2900) * (1 + 0.25 * np.sin(np.pi * tt / d) ** 2)
            w = np.sin(2 * np.pi * np.cumsum(fw) / SR) * np.hanning(tt.size)
            _add(voices, w, rng.uniform(0.3, 1.3), 0.5 * np.sqrt(60.0), wrap)
    elif kind == "ohh":
        murmur(int(40 * dur), 0, dur, 0.5)
        for _ in range(110):
            f, sc = person()
            g, cut = dist()
            d = rng.uniform(0.55, 1.15)
            y = _voice(rng, d, f * rng.uniform(1.5, 2.0), f * rng.uniform(0.85, 1.15), "o", "u" if rng.random() < 0.3 else "o",
                       rng.uniform(0.3, 0.55), sc, 0.0)
            _add(voices, lp(y, cut + 800), abs(rng.normal(0.0, 0.09)) + 0.02, g, wrap)
        for _ in range(25):
            _add(hiss, _consonant(rng), rng.uniform(0.0, 0.3), 0.6, wrap)
    dry = voices + 0.55 * claps * (np.sqrt((voices ** 2).mean()) / (np.sqrt((claps ** 2).mean()) + 1e-9) if claps.any() else 0) \
        * {"bed": 0.35, "swell": 0.9, "roar": 1.0, "ohh": 0.0}[kind]
    if hiss.any():
        dry += hiss * np.sqrt((voices ** 2).mean()) / (np.sqrt((hiss ** 2).mean()) + 1e-9) * 0.28
    ir = _room_ir(rng, 1.5, 1.6, 4500.0)
    if wrap:
        wet = np.fft.irfft(np.fft.rfft(dry) * np.fft.rfft(ir, n), n)
    else:
        wet = signal.fftconvolve(dry, ir)[:n]
    y = dry + 0.9 * wet * np.sqrt((dry ** 2).mean()) / (np.sqrt((wet ** 2).mean()) + 1e-9)
    rumble = lp(rng.standard_normal(n), 160.0)
    if wrap:
        rumble = np.fft.irfft(np.fft.rfft(rng.standard_normal(n)) * (np.fft.rfftfreq(n, 1 / SR) < 160), n)
    y += rumble / np.sqrt((rumble ** 2).mean()) * np.sqrt((y ** 2).mean()) * db(-22)
    if kind in ("roar", "ohh"):
        t = np.arange(n) / SR
        y *= np.clip((dur - t) / (0.45 * dur), 0, 1) ** 1.3
    if kind == "swell":
        t = np.arange(n) / SR
        y *= 0.12 + 0.88 * np.exp(-((t - 0.45 * dur) / (0.27 * dur)) ** 2)
        y *= np.clip((dur - t) / 0.6, 0, 1)
    return y
