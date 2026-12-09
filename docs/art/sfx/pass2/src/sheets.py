#!/usr/bin/env python3
"""Spectrogram sheets, pass 1 beside pass 2 (first take of each event), into pass2/sheets/.
Log frequency 60 Hz - 16 kHz, 70 dB range; the dashed line is 300 Hz (below it a phone speaker plays little)."""
import glob
import json
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402
from scipy import signal  # noqa: E402

import metrics as M  # noqa: E402
from measure import P1_OF  # noqa: E402
from p2common import P1, P2, SR  # noqa: E402

SHEETS = [("1_receive_dig_set", ["receive_soft", "receive_firm", "receive_hard", "dig", "set_clean", "set_perfect"], 0.42),
          ("2_spike_block_serve", ["spike_light", "spike_heavy", "spike_sub", "block_touch", "block_stuff", "serve_float", "serve_jump"], 0.5),
          ("3_floor_net_ui_whoosh", ["bounce", "dive_land", "net_rattle", "tape_ping", "let_cord", "windup", "passby", "ui_tick", "ui_confirm", "ui_error"], 0.5),
          ("4_whistle_crowd", ["whistle_short", "whistle_long", "whistle_double", "crowd_bed", "crowd_swell", "crowd_roar", "crowd_ohh"], None)]


def panel(ax, path, tmax, title):
    if path is None:
        ax.text(0.5, 0.5, "new in pass 2", ha="center", va="center", transform=ax.transAxes)
        ax.set_axis_off()
        return
    x = M.load(path)
    if tmax is None:
        tmax = min(x.size / SR, 4.0)
    x = np.concatenate([x, np.zeros(max(0, int(tmax * SR) - x.size))])[: int(tmax * SR)]
    nper = 512 if tmax < 1 else 2048
    f, t, z = signal.spectrogram(x, SR, nperseg=nper, noverlap=nper - nper // 8, nfft=4096)
    d = 10 * np.log10(z + 1e-14)
    ax.pcolormesh(t * 1000, f[5:], d[5:], vmin=d.max() - 70, vmax=d.max(), cmap="magma", shading="auto", rasterized=True)
    ax.set_yscale("log")
    ax.set_ylim(60, 16000)
    ax.axhline(300, color="w", lw=0.6, ls="--")
    h = M.hit_metrics(x)
    ax.set_title(f"{title}\nphone {h['phone_loss_db']} dB · <300 Hz {h['e_lt300']} % · crest {h['crest_db']} dB", fontsize=7)
    ax.tick_params(labelsize=6)
    ax2 = ax.twinx()
    ax2.plot(np.arange(x.size) / SR * 1000, x / (np.max(np.abs(x)) + 1e-9), color="c", lw=0.3, alpha=0.6)
    ax2.set_ylim(-1, 5)
    ax2.set_axis_off()


def main():
    man = json.load(open(os.path.join(P2, "manifest.json")))
    first = {}
    for f in man["files"]:
        first.setdefault(f["event"], os.path.join(P2, f["file"]))
    os.makedirs(os.path.join(P2, "sheets"), exist_ok=True)
    for name, events, tmax in SHEETS:
        cols = 2 if len(events) <= 7 else 4
        rows = int(np.ceil(len(events) / (cols // 2)))
        fig, axes = plt.subplots(rows, cols, figsize=(4.2 * cols, 1.9 * rows), squeeze=False)
        for a in axes.ravel():
            a.set_axis_off()
        for i, e in enumerate(events):
            r, c = divmod(i, cols // 2)
            p1 = sorted(glob.glob(os.path.join(P1, P1_OF[e] + "*.wav"))) if e not in ("set_perfect", "serve_jump", "ui_error") else []
            for k, (p, lab) in enumerate(((p1[0] if p1 else None, "pass 1"), (first[e], "pass 2"))):
                ax = axes[r][c * 2 + k]
                ax.set_axis_on()
                panel(ax, p, tmax, f"{e} · {lab}" + (f" ({os.path.basename(p)})" if p else ""))
        fig.suptitle(f"Project NET SFX: pass 1 (synth placeholders) vs pass 2 · x = ms, y = Hz (log), dashed = 300 Hz", fontsize=9)
        fig.tight_layout()
        out = os.path.join(P2, "sheets", f"sheet{name}.png")
        fig.savefig(out, dpi=110)
        plt.close(fig)
        print(out)


if __name__ == "__main__":
    main()
