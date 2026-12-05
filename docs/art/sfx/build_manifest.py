"""Build docs/art/sfx/manifest.json (file -> kind / tier / role / sha256 / levels) for the T-189 placeholder set."""
import glob, hashlib, json, os, sys

ROOT = sys.argv[1]  # docs/art/sfx
# group name (synth.json base) -> (feedback kind, tier, role, profile, suggested Config, when it plays)
META = {
    "receive_soft": ("Receive", "soft", "contact", "oneshot", "Vol 0.45, pitch 1.0", "incoming < 50 studs/s"),
    "receive_firm": ("Receive", "firm", "contact", "oneshot", "Vol 0.6, pitch 0.95", "incoming 50-90 studs/s"),
    "receive_hard": ("Receive", "hard", "contact", "oneshot", "Vol 0.8, pitch 0.9", "incoming >= 90 studs/s (a spike)"),
    "dig": ("Dig", "hard", "contact", "oneshot", "Vol 0.75, -3 st", "hard incoming dig (T-198 kick)"),
    "set_clean": ("Set", "all", "contact", "oneshot", "Vol 0.45; tap +1 st, perfect +2 st", "every set"),
    "spike_light": ("Spike", "p < 0.7", "contact", "oneshot", "Vol 0.6 + 0.4p", "spike contact, power below 0.7"),
    "spike_heavy": ("Spike", "p >= 0.7", "contact", "oneshot", "Vol 0.6 + 0.4p, -2 st at p = 1", "spike contact, power 0.7 and up"),
    "spike_sub": ("Spike", "own heavy", "layer: sub thump", "oneshot", "Vol 0.5, non-positional", "the hitter's own spike at p >= 0.7 only"),
    "spike_sweetener": ("Spike", "p >= 0.7", "layer: sweetener", "oneshot", "Vol 0.35 + 0.3(p - 0.7)/0.3", "every viewer, p >= 0.7 only (NHL case study)"),
    "block_touch": ("Block", "touch", "contact", "oneshot", "Vol 0.6", "a block touch that is not a stuff"),
    "block_stuff": ("Block", "stuff", "contact", "oneshot", "Vol 0.85 (+ net_rattle 0.4 + crowd_roar 0.5)", "a stuff block"),
    "serve_toss": ("Serve", "toss", "whoosh", "whoosh", "Vol 0.3", "the toss release"),
    "serve_float": ("Serve", "float", "contact", "oneshot", "Vol 0.7 (jump serve: spike_* at x0.8)", "float serve contact"),
    "bounce": ("Bounce", "all", "contact", "oneshot", "existing Bounce speed scaling, MaxVolume 0.7", "ball on the floor"),
    "dive_land": ("Dive", "land", "contact", "oneshot", "Vol 0.5", "dive / pancake landing frame"),
    "net_rattle": ("Net", "all", "contact", "oneshot", "Vol 0.5 (existing NetVolume); 0.4 under a stuff", "ball into the net / a stuff"),
    "windup": ("Spike", "charge", "whoosh", "whoosh", "Vol 0.1-0.35 and PlaybackSpeed 0.9-1.2 with charge", "starts at charge start; peak at release"),
    "passby": ("PassBy", "all", "whoosh", "whoosh", "Vol 0.5, opponent only, PeakOffset from the file", "an incoming spike within 6 studs"),
    "whistle_short": ("Whistle", "short", "rule", "whoosh", "Vol 0.5, non-positional, Effects group", "serve permission"),
    "whistle_long": ("Whistle", "long", "rule", "whoosh", "Vol 0.5, non-positional, Effects group", "rally end"),
    "whistle_double": ("Whistle", "double", "rule", "whoosh", "Vol 0.5, non-positional, Effects group", "a fault"),
    "crowd_bed": ("Crowd", "bed", "loop", "loop", "Crowd group Vol 0.25, ducked by Effects", "always on in matches"),
    "crowd_swell": ("Crowd", "swell", "event", "whoosh", "Crowd Vol 0.5, grows with rally length", "a kill / a long rally"),
    "crowd_roar": ("Crowd", "roar", "event", "whoosh", "Crowd Vol 0.5", "a stuff block (T-189 case study)"),
    "crowd_ohh": ("Crowd", "ohh", "event", "oneshot", "Crowd Vol 0.5, non-positional (Config.Audio.Banks.CrowdOhh)", "a dead ball landing within 1 stud out (T-199 near miss)"),
    "tape_ping": ("Net", "tape", "near miss", "oneshot", "Vol 0.5, PlaybackSpeed 0.8 -> 1.3 over 20 -> 100 studs/s (RallyAudio.pingPitch)", "the ball clips the net tape or hits the antenna (T-199)"),
    "let_cord": ("Net", "let cord", "near miss", "oneshot", "Vol 0.6, with tape_ping", "a serve on the tape (T-199)"),
    "ui_tick": ("UI", "tick", "ui", "ui", "UI group Vol 0.5", "hover / select"),
    "ui_confirm": ("UI", "confirm", "ui", "ui", "UI group Vol 0.5", "confirm"),
    "ui_pop": ("UI", "pop", "ui", "ui", "UI group Vol 0.5", "grade text pop"),
}


import math


def fin(x):
    return x if isinstance(x, (int, float)) and math.isfinite(x) else None


def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        h.update(f.read())
    return h.hexdigest()


entries = []
for sj in sorted(glob.glob(os.path.join(ROOT, "*", "*.synth.json"))):
    group = os.path.basename(sj)[: -len(".synth.json")]
    kind, tier, role, profile, config, when = META[group]
    with open(sj, encoding="utf-8") as f:
        takes = json.load(f)
    if isinstance(takes, dict):
        takes = [takes]
    for t in takes:
        wav = t["file"]
        rel = os.path.relpath(wav, ROOT) if os.path.isabs(wav) or wav.startswith(ROOT) else wav
        wav_path = wav if os.path.exists(wav) else os.path.join(ROOT, rel)
        ogg_path = t.get("ogg") or wav_path[:-4] + ".ogg"
        entries.append({
            "file": os.path.relpath(wav_path, ROOT).replace(os.sep, "/"),
            "ogg": os.path.relpath(ogg_path, ROOT).replace(os.sep, "/") if os.path.exists(ogg_path) else None,
            "kind": kind,
            "tier": tier,
            "role": role,
            "check_profile": profile,
            "when": when,
            "config_rec": config,
            "sha256_wav": sha(wav_path),
            "sha256_ogg": sha(ogg_path) if os.path.exists(ogg_path) else None,
            "duration_s": fin(t.get("duration_s")),
            "momentary_max_lufs": fin(t.get("momentary_max_lufs")),
            "integrated_lufs": fin(t.get("integrated_lufs")),
            "true_peak_dbtp": fin(t.get("true_peak_dbtp")),
            "synth": {"preset": t.get("preset"), "seed": t.get("seed"), "params": t.get("params")},
            "roblox_asset_id": None,
        })

out = {
    "set": "T-189 placeholder SFX (Architect, 2026-12-05; receive tier set 2026-12-05 08:35 for T-198)",
    "licence": "Own procedural synthesis (docs/skills/game-sfx/scripts/synth_sfx.py, seeded); no third-party audio. Owned by the project.",
    "author": "Project NET Architect (Claude) via synth_sfx.py",
    "master_format": "WAV 16-bit PCM, 48 kHz, mono; -18 LUFS momentary-max (one-shots) / integrated (loop), true peak <= -2 dBTP",
    "upload": "Upload the .wav (lossless). Private; grant only our experience. Paste ids into Config and into roblox_asset_id here.",
    "placeholder_note": "Crowd files are placeholders only (synthetic walla); contact hits and the whistle should be A/B'd against CC0 / own Foley before release.",
    "files": entries,
}
with open(os.path.join(ROOT, "manifest.json"), "w", encoding="utf-8", newline="\n") as f:
    json.dump(out, f, indent=1, allow_nan=False)
    f.write("\n")
print(len(entries), "entries")
