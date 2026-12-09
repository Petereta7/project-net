#!/usr/bin/env python3
"""Self-test for the game-sfx scripts. Builds small synthetic sounds with one known property each and
checks that every tool sees it: the recipe renderer (determinism, onset / peak anchoring, variations,
A/B, chain ops), every craft check in check_sfx.py (one sound that must pass and one that must warn),
the hard rules and exit codes, the quota planner, the repo-vs-live check, the pre-roll report, and the
smoke path of the older scripts. Writes only into a temporary folder.

  python3 selftest_sfx.py            # exit 0 = all passed
  python3 selftest_sfx.py -v         # also show the tools' own output
  python3 selftest_sfx.py -k anchor  # only tests whose name contains "anchor"
"""

from __future__ import annotations

import contextlib
import copy
import io
import json
import os
import sys
import tempfile
import traceback

import numpy as np
from scipy import signal

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_sfx  # noqa: E402
import make_reel  # noqa: E402
import process_sfx  # noqa: E402
import render_sfx as R  # noqa: E402
import roblox_delivery as D  # noqa: E402
import sfx_common as C  # noqa: E402
import sfx_metrics as M  # noqa: E402
import sound_spec  # noqa: E402
import synth_sfx  # noqa: E402

SR = 48000
VERBOSE = False
TMP = ""


# ---------------------------------------------------------------------------- synthetic material
def t_ms(ms):
    return np.arange(int(ms * SR / 1000)) / SR


def noise(ms, seed, lo=None, hi=None):
    x = np.random.default_rng(seed).standard_normal(int(ms * SR / 1000))
    if lo and hi:
        x = signal.sosfilt(signal.butter(2, [lo, hi], "bandpass", fs=SR, output="sos"), x)
    return x


def good_hit(seed=1, ms=300, tau=0.035, lo=150, hi=6000, body_hz=160.0):
    """A broadband hit: sharp noise burst + a quieter pitched body. Passes every craft check."""
    t = t_ms(ms)
    y = noise(ms, seed, lo, hi) * np.exp(-t / tau)
    y = y / np.max(np.abs(y)) + 0.35 * np.sin(2 * np.pi * body_hz * t) * np.exp(-t / 0.06)
    return np.tanh(2.5 * y / np.max(np.abs(y)))  # rounded peaks: dense for 100 ms, like a layered hit


def sine_thump(hz=120.0, ms=300, tau=0.06):
    t = t_ms(ms)
    return np.sin(2 * np.pi * hz * t) * np.exp(-t / tau)


def master(y, target=-18.0):
    y = C.fade(np.asarray(y, dtype=np.float64)[:, None], SR, 1.0, 15.0)
    y, _ = C.normalize(y, SR, target, mode="momentary", tp_ceiling_db=C.MASTER_TP_DBTP)
    return y


def save(name, y, raw=False):
    path = os.path.join(TMP, name)
    y = np.asarray(y, dtype=np.float64)
    C.write_wav(path, y[:, None] if raw and y.ndim == 1 else (y if raw else master(y)), SR, 16)
    return path


def quiet(fn, *args):
    buf = io.StringIO()
    if VERBOSE:
        return fn(*args), ""
    with contextlib.redirect_stdout(buf):
        code = fn(*args)
    return code, buf.getvalue()


def run_check(files, *extra):
    """Run check_sfx on files; return (exit code, {basename: {rule: status}}, group rows)."""
    rep = os.path.join(TMP, "report.json")
    code, _ = quiet(check_sfx.main, [*extra, "--json", rep, *files])
    data = json.load(open(rep))
    rows = {os.path.basename(o["file"]): {r["rule"]: r["status"] for r in o.get("rows", [])} for o in data if "file" in o}
    return code, rows, [o for o in data if "group" in o]


def status(path, rule, *extra):
    code, rows, _ = run_check([path], *extra)
    return rows[os.path.basename(path)].get(rule)


def eq(got, want, what):
    assert got == want, f"{what}: got {got!r}, want {want!r}"


def near(got, want, tol, what):
    assert abs(got - want) <= tol, f"{what}: got {got:.3f}, want {want:.3f} +/- {tol}"


# ---------------------------------------------------------------------------- renderer
def click_sample(lead_ms=37.0):
    """A recording whose attack is NOT at the file start: `lead_ms` of silence, then a sharp burst."""
    burst = good_hit(seed=5, ms=200)
    path = os.path.join(TMP, f"lead{int(lead_ms)}.wav")
    C.write_wav(path, np.concatenate([np.zeros(int(lead_ms * SR / 1000)), 0.8 * burst / np.max(np.abs(burst))])[:, None], SR, 16)
    return path


def leadin_sample():
    """A quiet 150 ms lead-in (-30 dB noise), so the render has a pre-roll before the hit."""
    path = os.path.join(TMP, "leadin.wav")
    C.write_wav(path, (0.03 * noise(150, 9, 300, 3000) / 3)[:, None], SR, 16)
    return path


def attack_time_ms(y):
    """First sample above half the peak: where the sharp burst really sits in a rendered file."""
    return float(np.flatnonzero(np.abs(y) > 0.5 * np.max(np.abs(y)))[0]) / SR * 1000.0


def anchor_recipe(anchor):
    return {"name": "anchor", "seed": 3, "layers": [
        {"name": "lead", "role": "sweetener", "at": -200, "anchor": "start", "gain_db": -30, "jitter": False,
         "source": {"file": leadin_sample(), "licence": "own-synth"}},
        {"name": "hit", "role": "attack", "at": 0, "anchor": anchor, "gain_db": 0,
         "source": {"file": click_sample(37.0), "licence": "own-synth"}}]}


def test_render_deterministic():
    a = R.render(copy.deepcopy(R.EXAMPLE))["audio"]
    b = R.render(copy.deepcopy(R.EXAMPLE))["audio"]
    assert a.shape == b.shape and np.array_equal(a, b), "same recipe + seed must give the same samples"
    c = R.render(copy.deepcopy(R.EXAMPLE), seed=99)["audio"]
    assert c.shape != a.shape or not np.array_equal(a, c), "another seed must give another render"
    rec = os.path.join(TMP, "det.recipe.json")
    json.dump({**R.EXAMPLE, "name": "det"}, open(rec, "w"))
    for d in ("d1", "d2"):
        code, _ = quiet(R.main, [rec, "--out", os.path.join(TMP, d), "--variations", "2"])
        eq(code, 0, "render_sfx exit code")
    exts = [".wav"] + ([".ogg"] if C.have_ffmpeg() else [])
    for stem in ("det_v01", "det_v02"):
        for ext in exts:
            b1 = open(os.path.join(TMP, "d1", stem + ext), "rb").read()
            b2 = open(os.path.join(TMP, "d2", stem + ext), "rb").read()
            assert b1 == b2, f"{stem}{ext} differs between two runs"


def test_render_onset_anchor():
    on = R.render(anchor_recipe("onset"))
    st = R.render(anchor_recipe("start"))
    # the lead-in starts 200 ms before the hit, so the hit is known to sit ~200 ms into the file
    near(on["pre_roll_ms"], 200.0, 3.0, "pre_roll_ms with a 200 ms lead-in")
    near(attack_time_ms(on["audio"]), on["pre_roll_ms"], 1.5, "anchor=onset: the attack lands on the hit time")
    late = attack_time_ms(st["audio"]) - st["pre_roll_ms"]
    near(late, 37.0, 2.0, "anchor=start: the attack is late by the sample's own 37 ms of lead")


def test_render_peak_anchor():
    t = t_ms(300)
    swell = np.exp(-0.5 * ((t - 0.180) / 0.03) ** 2) * noise(300, 4, 400, 3000)  # loudest at 180 ms
    C.write_wav(os.path.join(TMP, "swell.wav"), (0.5 * swell / np.max(np.abs(swell)))[:, None], SR, 16)
    rec = {"name": "peak", "master": {"trim": False}, "layers": [
        {"name": "w", "role": "sweetener", "at": 0, "anchor": "peak", "source": {"file": os.path.join(TMP, "swell.wav"), "licence": "own"}}]}
    res = R.render(rec)
    y = res["audio"]
    n = int(0.01 * SR)
    loud = float(np.argmax(np.convolve(y * y, np.ones(n) / n, mode="same"))) / SR * 1000
    near(loud, res["pre_roll_ms"], 4.0, "anchor=peak: the loudest moment lands on the hit time")
    near(res["pre_roll_ms"], 180.0, 12.0, "the swell's 180 ms rise becomes the pre-roll")


def test_render_variations_and_ab():
    rec = copy.deepcopy(R.EXAMPLE)
    v0, v0b, v1, v2 = R.render(rec, var=0), R.render(rec, var=0), R.render(rec, var=1), R.render(rec, var=2)
    assert np.array_equal(v0["audio"], v0b["audio"])
    c = M.logmel_corr(v0["audio"], SR, v1["audio"], SR)
    assert c <= M.VARIATION_MAX_CORR, f"a variation must differ from the main take (likeness {c:.4f})"
    assert M.logmel_corr(v1["audio"], SR, v2["audio"], SR) <= M.VARIATION_MAX_CORR
    att = [L for L in v1["layers"] if L["role"] == "attack"][0]
    eq(att["at_ms"], 0.0, "the attack layer never moves in time")
    assert any(abs(L["at_ms"] - B["at_ms"]) > 1e-6 for L, B in zip(v1["layers"], v0["layers"])), "other layers jitter"
    locked = copy.deepcopy(rec)
    locked["variation"] = {"time_ms": 0, "gain_db": 0, "pitch_st": 0, "reseed": False}
    assert np.array_equal(R.render(locked, var=3)["audio"], R.render(locked, var=0)["audio"]), "zero jitter = same take"
    a = R.render(rec, role_gain=R.AB_VARIANTS["A"][1])
    b = R.render(rec, role_gain=R.AB_VARIANTS["B"][1])
    g = {L["role"]: L["gain_db"] for L in v0["layers"]}
    ga = {L["role"]: L["gain_db"] for L in a["layers"]}
    gb = {L["role"]: L["gain_db"] for L in b["layers"]}
    near(ga["attack"] - g["attack"], 2.0, 1e-6, "A: attack +2 dB")
    near(ga["body"] - g["body"], -1.0, 1e-6, "A: body -1 dB")
    near(gb["body"] - g["body"], 1.5, 1e-6, "B: body +1.5 dB")
    near(gb["sub"] - g["sub"], 1.5, 1e-6, "B: sub +1.5 dB")
    assert not np.array_equal(a["audio"], b["audio"])


def test_render_cli_outputs():
    rec = os.path.join(TMP, "cli.recipe.json")
    json.dump({**R.EXAMPLE, "name": "cli"}, open(rec, "w"))
    out = os.path.join(TMP, "cli")
    code, _ = quiet(R.main, [rec, "--out", out, "--variations", "3", "--stems", "--ab", "--reel", "--check", "--no-ogg"])
    eq(code, 0, "render --check exit code (the example must pass the hard rules)")
    for f in ("cli_v01.wav", "cli_v03.wav", "cli_A.wav", "cli_B.wav", "cli_v01.render.json", "ab_cli.wav", "ab_cli.txt"):
        assert os.path.exists(os.path.join(out, f)), f"missing {f}"
    stems = os.listdir(os.path.join(out, "cli_v01_stems"))
    assert any(s.startswith("bus_sub") for s in stems) and len(stems) >= len(R.EXAMPLE["layers"]) + 2, stems
    log = json.load(open(os.path.join(out, "cli_v01.render.json")))
    near(log["momentary_max_lufs"], -18.0, 1.0, "rendered loudness")
    assert log["true_peak_dbtp"] <= C.MASTER_TP_DBTP + 0.05 and log["pre_roll_ms"] <= 5.0
    code, rows, groups = run_check([os.path.join(out, f"cli_v0{i}.wav") for i in (1, 2, 3)])
    for name, r in rows.items():
        bad = {k: v for k, v in r.items() if v != "PASS"}
        assert not bad, f"{name}: the example recipe should pass every check, got {bad}"
    eq([g["result"] for g in groups if g["group"] == "variation"], ["PASS"], "example takes differ")


def test_render_chain_ops():
    thump = sine_thump(110.0)
    before = M.phone_loss_db(thump, SR)
    after = M.phone_loss_db(R.op_bass_harmonics(thump, below_hz=250, db=0.0), SR)
    assert after > before + 6, f"bass_harmonics must add energy above 300 Hz ({before:.1f} -> {after:.1f} dB)"
    hit = good_hit(2)
    assert M.crest_db(R.op_drive(hit, db=12, mix=1.0), SR) < M.crest_db(hit, SR) - 1, "drive lowers the crest"
    near(np.max(np.abs(R.op_drive(hit, db=12))), np.max(np.abs(hit)), 1e-6, "drive keeps the peak")
    assert M.crest_db(R.op_transient(hit, attack_db=6, sustain_db=-6), SR) > M.crest_db(hit, SR) + 1, "transient raises it"
    tone = np.sin(2 * np.pi * 2000 * t_ms(200))
    rms = lambda v: 20 * np.log10(np.sqrt(np.mean(v[2000:] ** 2)))  # noqa: E731
    near(rms(R.op_peak(tone, 2000, 6.0, 1.0)) - rms(tone), 6.0, 0.3, "peak EQ +6 dB at its centre")
    near(rms(R.op_shelf(tone, 500, -6.0, "high")) - rms(tone), -6.0, 0.5, "high shelf -6 dB above its corner")
    near(rms(R.op_shelf(tone, 8000, 9.0, "high")) - rms(tone), 0.0, 0.8, "high shelf leaves the band below alone")
    assert rms(R.op_highpass(tone, 8000, 4)) < rms(tone) - 30 and rms(R.op_lowpass(tone, 200, 4)) < rms(tone) - 30
    eq(R.op_trim(tone, 10, 50).size, int(0.05 * SR), "trim length")
    env = R.op_envelope(np.ones(SR // 10), points=[[0, 0], [50, -20]])
    near(20 * np.log10(env[int(0.05 * SR)]), -20.0, 0.1, "envelope point")
    near(R.op_pitch(tone, 12).size, tone.size / 2, 20, "pitch +12 st halves the length (tape style)")
    for bad in ({"layers": []}, {"layers": [{"role": "nope", "source": {"preset": "impact"}}]},
                {"layers": [{"role": "body", "source": {"preset": "nope"}}]},
                {"layers": [{"role": "body", "source": {"preset": "impact"}, "chain": [{"op": "nope"}]}]},
                {"layers": [{"role": "body", "source": {"preset": "impact"}, "chain": [{"op": "gain", "x": 1}]}]}):
        try:
            R.render(bad)
        except R.RecipeError:
            continue
        raise AssertionError(f"bad recipe accepted: {bad}")


# ---------------------------------------------------------------------------- craft checks
def test_check_phone():
    eq(status(save("phone_ok.wav", good_hit(1)), "phone"), "PASS", "broadband hit")
    eq(status(save("phone_bad.wav", sine_thump(120.0) + 0.02 * good_hit(1)), "phone"), "WARN", "120 Hz thump")
    eq(status(save("thump_sub.wav", sine_thump(70.0)), "phone"), None, "a sub layer gets no phone line")
    eq(status(save("phone_bad.wav", sine_thump(120.0)), "phone", "--no-craft"), None, "--no-craft")


def test_check_attack():
    eq(status(save("att_ok.wav", good_hit(1)), "attack"), "PASS", "sharp hit")
    soft = good_hit(1, tau=0.08) * np.minimum(1.0, t_ms(300) / 0.045)  # 45 ms fade-in
    eq(status(save("att_bad.wav", soft), "attack"), "WARN", "45 ms fade-in")
    near(M.hf_attack_ms(master(good_hit(1)), SR), 1.0, 2.0, "attack of a sharp burst is about 1 ms")


def test_check_crest():
    eq(status(save("crest_ok.wav", good_hit(1)), "crest"), "PASS", "normal hit")
    wall = np.clip(3 * noise(300, 3, 150, 6000), -1, 1) * 0.5  # steady, clipped noise: crest ~4 dB
    eq(status(save("crest_low.wav", wall), "crest"), "WARN", "a flat wall")
    spiky = 0.05 * good_hit(1, tau=0.08)
    spiky[40:60] += np.hanning(20) * 6.0  # one huge spike over a quiet body
    eq(status(save("crest_high.wav", spiky), "crest"), "WARN", "all click, no body")


def test_check_hit_rise():
    lead = noise(250, 6, 300, 3000) / 3
    hit = good_hit(1)
    buried = np.concatenate([lead, 0.3 * hit / np.max(np.abs(hit))])  # the hit is no louder than its lead-in
    clear = np.concatenate([0.03 * lead, hit / np.max(np.abs(hit))])
    args = ("--profile", "whoosh", "--max-lead-ms", "1000", "--hit-ms", "250")
    eq(status(save("rise_bad.wav", buried), "hit-rise", *args), "WARN", "hit buried in its wind-up")
    eq(status(save("rise_ok.wav", clear), "hit-rise", *args), "PASS", "hit jumps out of a quiet wind-up")
    eq(status(save("rise_start.wav", hit), "hit-rise"), "PASS", "a file that starts on its hit")
    near(M.main_hit_index(master(clear), SR) / SR * 1000, 250.0, 10.0, "detected hit of the clear file")


def test_check_pure_tone():
    eq(status(save("tone_ok.wav", good_hit(1)), "pure-tone"), "PASS", "noise + body")
    eq(status(save("tone_bad.wav", sine_thump(160.0) + 0.05 * good_hit(1)), "pure-tone"), "WARN", "a bare sine as the body")
    eq(status(save("whistle_x.wav", np.sin(2 * np.pi * 2600 * t_ms(400))), "pure-tone"), None, "a whistle is pure on purpose")
    eq(status(save("whistle_x.wav", np.sin(2 * np.pi * 2600 * t_ms(400))), "pure-tone", "--role", "hit"), "WARN", "--role hit")


def test_check_neighbours():
    h = good_hit(1, ms=60, tau=0.008)
    other = good_hit(8, ms=60, tau=0.014, lo=900, hi=9000, body_hz=310.0)
    eq(status(save("nb_bad.wav", np.concatenate([h, h, np.zeros(2000)])), "neighbours"), "WARN", "the same hit twice")
    eq(status(save("nb_ok.wav", np.concatenate([h, 0.7 * other, np.zeros(2000)])), "neighbours"), "PASS", "two different hits")
    eq(status(save("nb_one.wav", good_hit(1)), "neighbours"), None, "one hit: no line")
    eq(len(M.split_events(master(np.concatenate([h, h, np.zeros(2000)])), SR)), 2, "two events found")


def test_check_variation_group():
    same = [save("same_v01.wav", good_hit(1)), save("same_v02.wav", good_hit(1))]
    diff = [save("diff_v01.wav", good_hit(1)), save("diff_v02.wav", good_hit(2, tau=0.05, lo=250, hi=4000, body_hz=185.0))]
    code, _, groups = run_check(same + diff)
    eq(code, 0, "group WARNs never change the exit code")
    res = {g["name"]: g["result"] for g in groups if g["group"] == "variation"}
    eq(res, {"same": "WARN", "diff": "PASS"}, "variation groups")


def test_check_tiers():
    def tier(name, hz, seed):
        return save(name, good_hit(seed, body_hz=hz) + 0.8 * sine_thump(hz, tau=0.05))
    bad = [tier("up_light_v01.wav", 150, 1), tier("up_heavy_v01.wav", 205, 2)]
    ok = [tier("dn_soft_v01.wav", 190, 1), tier("dn_firm_v01.wav", 160, 2), tier("dn_hard_v01.wav", 120, 3)]
    _, _, groups = run_check(bad + ok)
    res = {g["name"]: g["result"] for g in groups if g["group"] == "tiers"}
    eq(res, {"up_*": "WARN", "dn_*": "PASS"}, "heavier never higher")
    cust = [tier("cu_small_v01.wav", 150, 1), tier("cu_huge_v01.wav", 220, 2)]
    _, _, groups = run_check(cust, "--tier-order", "small,huge")
    eq([g["result"] for g in groups if g["group"] == "tiers"], ["WARN"], "--tier-order")
    near(M.body_pitch_hz(master(sine_thump(120.0)), SR), 120.0, 4.0, "body pitch of a 120 Hz thump")


def test_check_roles_and_manifest():
    p = save("mystery_v01.wav", sine_thump(120.0))
    man = os.path.join(TMP, "roles.json")
    json.dump({"files": [{"file": "mystery_v01.wav", "role": "layer: sub thump"}]}, open(man, "w"))
    eq(status(p, "pure-tone"), "WARN", "auto role from the name: hit")
    eq(status(p, "pure-tone", "--manifest", man), None, "the manifest says it is a sub layer")
    eq(status(p, "crest", "--manifest", man) in ("PASS", "WARN"), True, "a sub layer still gets a crest line")
    json.dump([{"file": "mystery_v01.wav", "role": "contact"}], open(man, "w"))
    eq(status(p, "pure-tone", "--manifest", man), "WARN", "contact = hit")


def test_check_hard_rules_unchanged():
    ok = save("hard_ok.wav", good_hit(1))
    code, rows, _ = run_check([ok])
    eq(code, 0, "a good file passes")
    assert all(v == "PASS" for v in rows["hard_ok.wav"].values()), rows
    warn_only = save("hard_warn.wav", sine_thump(120.0))
    eq(run_check([warn_only])[0], 0, "craft WARNs alone keep exit code 0")
    stereo = os.path.join(TMP, "hard_stereo.wav")
    C.write_wav(stereo, np.repeat(master(good_hit(1)), 2, axis=1), SR, 16)
    code, rows, _ = run_check([stereo])
    eq((code, rows["hard_stereo.wav"]["channels"]), (1, "FAIL"), "stereo 3D sound still fails")
    loud = save("hard_loud.wav", 0.99 * good_hit(1) / np.max(np.abs(good_hit(1))), raw=True)
    code, rows, _ = run_check([loud])
    eq(code, 1, "hot file fails")
    assert "FAIL" in (rows["hard_loud.wav"].get("true-peak"), rows["hard_loud.wav"].get("loudness"))
    late = save("hard_late.wav", np.concatenate([np.zeros(int(0.03 * SR)), master(good_hit(1))[:, 0]]), raw=True)
    eq(run_check([late])[1]["hard_late.wav"]["lead-silence"], "FAIL", "30 ms of lead still fails a contact sound")
    eq(quiet(check_sfx.main, [os.path.join(TMP, "nope.wav")])[0], 2, "unreadable file = exit 2")


# ---------------------------------------------------------------------------- delivery
def test_quota_planner():
    b = D.plan_batches([("a", 40), ("b", 37)], limit=100, used=0, reserve=10)
    eq([(x["day"], x["total"]) for x in b], [(0, 77)], "77 uploads fit one unverified window")
    b = D.plan_batches([(f"s{i}", 4) for i in range(60)], limit=100, used=40, reserve=10)
    eq([(x["day"], x["total"]) for x in b], [(0, 48), (30, 88), (60, 88), (90, 16)], "240 uploads, 40 already used")
    eq(sum(x["total"] for x in b), 240, "nothing lost")
    for x in b:
        assert all(n == 4 for _, n in x["items"]), "the takes of one sound stay in one batch"
    b = D.plan_batches([("huge", 250), ("small", 3)], limit=100, reserve=0)
    eq([x["total"] for x in b], [100, 100, 53], "a sound bigger than a window is split")
    eq(len(D.plan_batches([("all", 240)], limit=D.QUOTA_VERIFIED, reserve=10)), 1, "verified: one batch")
    eq(D.plan_batches([("a", 5)], limit=100, used=100, reserve=0)[0]["day"], 30, "a full window pushes to the next")
    try:
        D.plan_batches([("a", 1)], limit=10, reserve=10)
        raise AssertionError("reserve >= limit must be refused")
    except ValueError:
        pass
    man = os.path.join(TMP, "quota.json")
    rows = [{"file": f"spike/spike_heavy_v0{i}.wav", "kind": "Spike", "roblox_asset_id": None} for i in (1, 2, 3)]
    rows += [{"file": "ui/ui_tick.wav", "kind": "UI", "roblox_asset_id": None},
             {"file": "set/set_v01.wav", "kind": "Set", "roblox_asset_id": 123}]
    json.dump({"files": rows}, open(man, "w"))
    out = os.path.join(TMP, "quota_plan.json")
    code, _ = quiet(D.main, ["quota", "--manifest", man, "--first", "Spike", "--json", out])
    plan = json.load(open(out))
    eq((code, plan["need"], plan["batches"][0]["items"][0]), (0, 4, ["spike/spike_heavy", 3]), "manifest plan, Spike first")


def test_live_check():
    cfg = """
    Audio = {
        Groups = { Effects = 1 },
        Banks = {
            SpikeHeavy = { Ids = { "", "", "" }, Group = "Effects", Volume = 1 }, -- spike/spike_heavy_v01-03
            Set = { Ids = { "rbxassetid://123", "rbxassetid://0" }, Group = "Effects" }, -- set/set_clean_v01-02
            UiTick = { Ids = { "rbxassetid://77" }, Group = "UI" }, -- ui/ui_tick
            Later = { Ids = { "" }, Group = "Crowd" }, -- crowd/crowd_ohh (not made yet)
        },
        SweetenerHigh = 0.65,
    },
    Other = { Banks = { Nope = { Ids = { "" } } } },
    """
    banks = D.parse_banks(cfg)
    eq([(b["name"], len(b["ids"]), b["empty"]) for b in banks],
       [("SpikeHeavy", 3, 3), ("Set", 2, 1), ("UiTick", 1, 0), ("Later", 1, 1)], "banks parsed")
    rows = [{"file": f"spike/spike_heavy_v0{i}.wav", "roblox_asset_id": None} for i in (1, 2, 3, 4)]
    rows += [{"file": "set/set_clean_v01.wav", "roblox_asset_id": 123}, {"file": "set/set_clean_v02.wav", "roblox_asset_id": None},
             {"file": "ui/ui_tick.wav", "roblox_asset_id": 77}]
    rep = D.live_report(cfg, rows)
    eq((rep["banks"], rep["banks_with_empty"], rep["empty_ids"], rep["manifest_without_id"]), (4, 3, 5, 5), "counts")
    text = "\n".join(rep["flags"])
    assert "SpikeHeavy: 3 id slots but 4 takes" in text and "Later: no manifest take" in text and "UiTick" not in text, text
    cpath, mpath = os.path.join(TMP, "Config.luau"), os.path.join(TMP, "live.json")
    open(cpath, "w").write(cfg)
    json.dump({"files": rows}, open(mpath, "w"))
    eq(quiet(D.main, ["live", "--config", cpath, "--manifest", mpath])[0], 0, "live: flags do not fail by default")
    eq(quiet(D.main, ["live", "--config", cpath, "--manifest", mpath, "--strict"])[0], 1, "live --strict")
    open(cpath, "w").write("return {}")
    eq(quiet(D.main, ["live", "--config", cpath])[0], 2, "no Banks block")


def test_preroll():
    t = t_ms(400)
    whoosh = np.exp(-0.5 * ((t - 0.300) / 0.05) ** 2) * noise(400, 4, 300, 2500)
    whoosh = 0.5 * whoosh / np.max(np.abs(whoosh))
    hit = good_hit(1, ms=200)
    y = np.concatenate([whoosh, np.zeros(int(0.2 * SR))])
    i = int(0.360 * SR)  # the contact is 360 ms in; the whoosh's own peak is at 300 ms
    y[i:i + hit.size] += 0.22 * hit / np.max(np.abs(hit))
    info = D.preroll_info(master(y), SR, 360.0)
    eq(info["pre_roll_s"], 0.36, "PreRoll is the recipe's hit time")
    assert abs(info["loudest_event_ms"] - 360.0) > 20, f"the loudest event is not the hit here: {info}"
    path = save("windup_hit.wav", y)
    code, out = quiet(D.main, ["preroll", path, "--hit-ms", "360", "--name", "SpikeWindup"])
    eq(code, 0, "preroll exit code")
    assert VERBOSE or ("PreRoll = 0.36" in out and "SpikeWindup" in out), out
    eq(quiet(D.main, ["preroll", path])[0], 2, "no hit time given: refuse to guess")
    res = R.render(anchor_recipe("onset"))
    near(D.preroll_info(res["audio"], SR, res["pre_roll_ms"])["pre_roll_s"], 0.2, 0.004, "from a render")


# ---------------------------------------------------------------------------- older scripts
def test_smoke_existing_scripts():
    out = os.path.join(TMP, "smoke")
    ogg = [] if C.have_ffmpeg() else ["--no-ogg"]
    eq(quiet(synth_sfx.main, ["--list"])[0], 0, "synth --list")
    eq(quiet(synth_sfx.main, ["spike", "--variants", "2", "--seed", "7", "--out", out, *ogg])[0], 0, "synth spike")
    eq(quiet(synth_sfx.main, ["passby", "--out", out, *ogg])[0], 0, "synth passby")
    eq(quiet(synth_sfx.main, ["ui-tick", "--out", out, *ogg])[0], 0, "synth ui-tick")
    raw = os.path.join(TMP, "raw_hit.wav")
    C.write_wav(raw, np.concatenate([np.zeros(4000), 0.3 * good_hit(3), np.zeros(9000)])[:, None], SR, 16)
    eq(quiet(process_sfx.main, [raw, "--out", out, "--name", "proc_hit", "--licence", "own-synth", "--origin", "selftest", *ogg])[0],
       0, "process")
    code, rows, _ = run_check([os.path.join(out, f) for f in ("spike_v01.wav", "spike_v02.wav", "proc_hit.wav")])
    eq(code, 0, "check on synth + processed files")
    eq(run_check([os.path.join(out, "passby.wav")], "--profile", "whoosh")[0], 0, "check whoosh")
    eq(run_check([os.path.join(out, "ui-tick.wav")], "--profile", "ui")[0], 0, "check ui")
    if C.have_ffmpeg():
        eq(run_check([os.path.join(out, "spike_v01.ogg")])[0], 0, "check ogg")
    eq(quiet(sound_spec.main, ["--name", "Spike", "--files", os.path.join(out, "spike_v01.wav"), os.path.join(out, "spike_v02.wav"),
                               "--task", "T-000"])[0], 0, "sound_spec")
    eq(quiet(sound_spec.main, ["--groups", "--task", "T-000"])[0], 0, "sound_spec --groups")
    eq(quiet(make_reel.main, ["--out", os.path.join(out, "reel"), "--section", "Spike", os.path.join(out, "spike_v0*.wav")])[0], 0, "reel")
    eq(quiet(make_reel.main, ["--out", os.path.join(out, "ab"), "--ab", f"A={out}/spike_v01.wav", f"B={out}/spike_v02.wav"])[0], 0, "A/B reel")
    try:
        import matplotlib  # noqa: F401
    except ImportError:
        return
    import compare_spectrogram
    png = os.path.join(out, "cmp.png")
    eq(quiet(compare_spectrogram.main, [os.path.join(out, "spike_v01.wav"), os.path.join(out, "proc_hit.wav"), "--out", png])[0], 0, "compare")
    assert os.path.getsize(png) > 10000, "spectrogram PNG written"


def main(argv=None):
    global VERBOSE, TMP
    argv = list(sys.argv[1:] if argv is None else argv)
    if "-h" in argv or "--help" in argv:
        print(__doc__)
        return 0
    VERBOSE = "-v" in argv
    key = argv[argv.index("-k") + 1] if "-k" in argv else ""
    tests = [(n, f) for n, f in globals().items() if n.startswith("test_") and callable(f) and key in n]
    failed = 0
    with tempfile.TemporaryDirectory(prefix="sfx_selftest_") as tmp:
        TMP = tmp
        for name, fn in tests:
            try:
                fn()
                print(f"PASS {name}")
            except Exception as e:  # noqa: BLE001 - report every failure, keep going
                failed += 1
                print(f"FAIL {name}: {e}")
                if VERBOSE or not isinstance(e, AssertionError):
                    traceback.print_exc()
    print(f"SELFTEST: {len(tests) - failed} passed, {failed} failed of {len(tests)}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
