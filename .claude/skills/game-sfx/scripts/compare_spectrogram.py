#!/usr/bin/env python3
"""Compare our sound with a reference: one PNG (two spectrograms on one dB scale, onsets aligned, plus
the long-term spectrum of both) and a table of the craft measurements side by side.

  python3 compare_spectrogram.py OUT/spike_heavy_v01.wav REF/cc0_ball_hit.wav --out OUT/cmp_spike.png
  python3 compare_spectrogram.py ours.wav ref.ogg --out cmp.png --ms 400 --labels "ours,CC0 Kenney punch"

The reference is looked at, never used: no audio is copied from it, and it must be a file we may
hold (CC0, our own recording, or a licensed pack; never a rip, see references/sourcing_and_licensing.md).
Both files are level-matched to -18 LUFS momentary-max first, so the picture shows tone and shape,
not which one is louder. Needs matplotlib for the PNG; without it the table still prints (exit 3).
"""

from __future__ import annotations

import argparse
import os
import sys

import numpy as np
from scipy import signal

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sfx_common as C  # noqa: E402
import sfx_metrics as M  # noqa: E402

SR = 48000
INK, INK2, GRID, SURFACE = "#191919", "#666666", "#e6e6e6", "#ffffff"
OURS, REF = "#257de0", "#f47230"  # two categorical slots, fixed order: ours, reference
RAMP = ["#ffffff", "#cce3fd", "#84b9f3", "#338ced", "#1757ac", "#0e3d7e"]  # one hue, light -> dark = louder


def prepare(path: str, ms: float) -> np.ndarray:
    x, rate, _ = C.read_audio(path)
    m = C.resample(C.to_mono(x), rate, SR)
    y, _ = C.normalize(m, SR, -18.0, mode="momentary", tp_ceiling_db=0.0)
    m = y[:, 0]
    on = max(0, C.onset_index(m, rel_db=-40.0, rate=SR) - int(0.010 * SR))  # 10 ms before the onset
    m = m[on: on + int(ms * SR / 1000)]
    return np.concatenate([m, np.zeros(max(0, int(ms * SR / 1000) - m.size))])


def spec_db(m: np.ndarray):
    f, t, Z = signal.stft(m, fs=SR, nperseg=512, noverlap=512 - 64, boundary=None, padded=True)
    return f, t * 1000.0, 20 * np.log10(np.abs(Z) + 1e-9)


def ltas_db(m: np.ndarray):
    """Long-term spectrum in 1/6-octave bands (dB re the loudest band of either file is applied later)."""
    f, P = signal.welch(m, fs=SR, nperseg=2048, noverlap=1536)
    centres = 40.0 * 2 ** (np.arange(0, 54) / 6.0)
    centres = centres[centres < SR / 2.2]
    out = []
    for c in centres:
        k = (f >= c * 2 ** (-1 / 12)) & (f < c * 2 ** (1 / 12))
        out.append(P[k].sum() if k.any() else np.interp(c, f, P) * (c * (2 ** (1 / 12) - 2 ** (-1 / 12))) / (f[1] - f[0]))
    return centres, 10 * np.log10(np.array(out) + 1e-20)


def table(paths, labels, ms) -> list[str]:
    rows = []
    sums = []
    for p in paths:
        x, rate, _ = C.read_audio(p)
        sums.append({**M.summary(x, rate), "duration_ms": round(x.shape[0] / rate * 1000)})
    names = [("phone_loss_db", "phone loss (dB after 300 Hz HP)"), ("hf_attack_ms", "attack above 1.5 kHz (ms)"),
             ("crest_db", "crest (dB)"), ("tone_purity", "share near one partial"), ("body_pitch_hz", "body pitch (Hz)"),
             ("centroid_hz", "centroid (Hz)"), ("duration_ms", "length (ms)")]
    rows.append(f"{'':34s} {labels[0][:18]:>18s} {labels[1][:18]:>18s}")
    for k, title in names:
        rows.append(f"{title:34s} {sums[0][k]:18g} {sums[1][k]:18g}")
    c = M.logmel_corr(*C.read_audio(paths[0])[:2], *C.read_audio(paths[1])[:2])
    rows.append(f"{'log-mel likeness (1 = same sound)':34s} {c:18.3f}")
    return rows


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("ours")
    ap.add_argument("reference")
    ap.add_argument("--out", required=True, help="PNG path")
    ap.add_argument("--ms", type=float, default=350.0, help="window shown, from 10 ms before each onset")
    ap.add_argument("--labels", default="ours,reference")
    ap.add_argument("--range-db", type=float, default=70.0, help="dB shown below the loudest bin")
    a = ap.parse_args(argv)
    labels = [s.strip() for s in a.labels.split(",")][:2]
    rows = table([a.ours, a.reference], labels, a.ms)
    print("\n".join(rows))
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
        from matplotlib.colors import LinearSegmentedColormap
    except ImportError:
        print("matplotlib is not installed: no PNG written (pip install matplotlib)")
        return 3
    sig = [prepare(a.ours, a.ms), prepare(a.reference, a.ms)]
    specs = [spec_db(m) for m in sig]
    top = max(s[2].max() for s in specs)
    cmap = LinearSegmentedColormap.from_list("one_hue", RAMP)
    plt.rcParams.update({"font.size": 9, "axes.edgecolor": GRID, "axes.labelcolor": INK2, "xtick.color": INK2,
                         "ytick.color": INK2, "text.color": INK, "axes.titlecolor": INK, "font.family": "DejaVu Sans"})
    fig = plt.figure(figsize=(11, 7.2), facecolor=SURFACE)
    gs = fig.add_gridspec(2, 3, width_ratios=[1, 1, 0.035], height_ratios=[1.15, 1], hspace=0.38, wspace=0.12)
    mesh = None
    for i, (f, t, S) in enumerate(specs):
        ax = fig.add_subplot(gs[0, i])
        k = f >= 40
        mesh = ax.pcolormesh(t - 10.0, f[k], S[k] - top, cmap=cmap, vmin=-a.range_db, vmax=0, shading="auto", rasterized=True)
        ax.set_yscale("log")
        ax.set_ylim(40, 20000)
        ax.set_yticks([50, 100, 300, 1000, 1500, 5000, 10000])
        ax.set_yticklabels(["50", "100", "300", "1k", "1.5k", "5k", "10k"] if i == 0 else [])
        ax.minorticks_off()
        for hz in (300, 1500):  # the phone line and the attack band
            ax.axhline(hz, color=INK2, lw=0.6, ls=(0, (2, 3)))
        ax.set_title(labels[i], loc="left", fontsize=11, fontweight="bold")
        ax.set_xlabel("ms from the onset")
        if i == 0:
            ax.set_ylabel("Hz")
    cax = fig.add_subplot(gs[0, 2])
    cb = fig.colorbar(mesh, cax=cax)
    cb.set_label("dB re the loudest bin (both level-matched)", color=INK2)
    cb.outline.set_edgecolor(GRID)
    ax = fig.add_subplot(gs[1, :2])
    curves = [ltas_db(m) for m in sig]
    ref0 = max(c[1].max() for c in curves)
    for (fc, L), col, lab in zip(curves, (OURS, REF), labels):
        # the two curves run close together, so identity is carried by the legend, not by end labels
        ax.plot(fc, L - ref0, color=col, lw=2, label=lab, solid_capstyle="round")
    ax.set_xscale("log")
    ax.set_xlim(40, 20000)
    ax.set_ylim(-60, 3)
    ax.set_xticks([50, 100, 300, 1000, 1500, 5000, 10000])
    ax.set_xticklabels(["50", "100", "300", "1k", "1.5k", "5k", "10k"])
    ax.minorticks_off()
    ax.grid(True, color=GRID, lw=0.6)
    ax.set_axisbelow(True)
    for s in ("top", "right"):
        ax.spines[s].set_visible(False)
    ax.axvline(300, color=INK2, lw=0.6, ls=(0, (2, 3)))
    ax.set_xlabel("Hz (1/6-octave bands)")
    ax.set_ylabel("dB re the loudest band")
    ax.set_title("Long-term spectrum: where each sound keeps its energy", loc="left", fontsize=11, fontweight="bold")
    ax.legend(loc="lower left", frameon=False)
    fig.text(0.012, 0.985, f"{os.path.basename(a.ours)}  vs  {os.path.basename(a.reference)}   |   dashed lines: 300 Hz "
             "(what a phone keeps is above it) and 1.5 kHz (the attack band)", ha="left", va="top", fontsize=9, color=INK2)
    os.makedirs(os.path.dirname(os.path.abspath(a.out)) or ".", exist_ok=True)
    fig.savefig(a.out, dpi=130, facecolor=SURFACE, bbox_inches="tight")
    plt.close(fig)
    print(f"png: {a.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
