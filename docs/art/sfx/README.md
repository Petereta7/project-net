# Placeholder SFX set (T-189, T-198)

Made by the Architect on 2026-12-05 with the game-sfx skill (`docs/skills/game-sfx/scripts/synth_sfx.py`, seeded). It is all
our own synthesis, with no third-party audio. These are **placeholders**: the human swaps in real sounds after A/B listening.
The crowd files are placeholders only. Synthetic walla doesn't pass for a real crowd, so replace them before release.

- **Format:** WAV 16-bit, 48 kHz, mono. One-shots are −18 LUFS momentary-max ±1, loops −18 LUFS integrated. True peak is
  ≤ −2 dBTP on the WAVs and ≤ −1 dBTP on the decoded OGGs. Fades are 1 ms in and 15 ms out.
- **Checks:** every file passes `check_sfx.py`, both WAV and OGG (oneshot / whoosh / ui / loop profiles; exit 0). The only
  WARNs are OGG codec pre-echo on the first sample (−34 to −58 dBFS), and the masters are clean.
- **Upload the `.wav`:** private, granted to our experience only. Write each id into `manifest.json` (`roblox_asset_id`) and
  into Config.
- **`manifest.json`:** for every take it lists the kind, tier, role, check profile, when it plays, a suggested Config value,
  the sha256 of the WAV and the OGG, the levels, and the synth preset / seed / params, so the take can be regenerated exactly.
- **Listening reel:** `reel_t189_placeholders.ogg` (about 103 s), with the cue sheet in `reel_t189_placeholders.txt`. The
  receive tiers have their own reel in `receive/`.
- **Regenerate:** run `sh docs/art/sfx/make_sfx_set.sh` (the commands below) from the repo root, then
  `python3 -I docs/art/sfx/build_manifest.py docs/art/sfx`. The seeds are fixed, so the files come out identical.

## What plays when (for A in T-189 / T-198; Config values are a starting point to tune by ear)

| Folder / files | Kind · tier | When | Config (rec) |
|---|---|---|---|
| `receive/receive_{soft,firm,hard}_v01–03` | Receive · soft / firm / hard | incoming < 50 / 50–90 / ≥ 90 studs/s | Vol 0.45 → 0.8, pitch 1.0 → 0.9 over soft → hard |
| `dig/dig_v01–04` | Dig | hard incoming dig (T-198 kick) | Vol 0.75, −3 st |
| `set/set_clean_v01–04` | Set | every set | Vol 0.45; tap +1 st, perfect +2 st |
| `spike/spike_light_v01–04` | Spike · p < 0.7 | contact | Vol 0.6 + 0.4p |
| `spike/spike_heavy_v01–04` | Spike · p ≥ 0.7 | contact | Vol 0.6 + 0.4p, −2 st at p = 1 |
| `spike/spike_sub_v01–02` | Spike layer · sub thump | the hitter's **own** spike at p ≥ 0.7 only, non-positional | Vol 0.5 |
| `spike/spike_sweetener_v01–02` | Spike layer · sweetener | every viewer, **p ≥ 0.7 only** (the NHL case study) | Vol 0.35 → 0.65 over p 0.7 → 1 |
| `whoosh/windup_v01–02` | Spike wind-up | starts at charge start; the peak is the release | Vol 0.1–0.35 and PlaybackSpeed 0.9–1.2 with charge |
| `whoosh/passby_v01–04` | Pass-by | an incoming spike within 6 studs, opponent only | Vol 0.5; start it `PeakOffset` early |
| `block/block_touch_v01–04` | Block · touch | a block touch that isn't a stuff | Vol 0.6 |
| `block/block_stuff_v01–04` | Block · stuff | a stuff block; also plays `net_rattle` 0.4 and `crowd_roar` 0.5, and the crowd ducks | Vol 0.85 |
| `serve/serve_toss_v01–02` | Serve · toss | the toss release | Vol 0.3 |
| `serve/serve_float_v01–04` | Serve · float | float serve contact. A jump serve uses `spike_*` at ×0.8 | Vol 0.7 (add `Serve` to `Feedback.Kinds`) |
| `bounce/bounce_v01–04` | Bounce | the ball hits the floor | the existing Bounce speed scaling, MaxVolume 0.7 |
| `dive/dive_land_v01–04` | Dive · land | dive / pancake landing frame | Vol 0.5 |
| `net/net_rattle_v01–03` | Net | the ball goes into the net; also under a stuff | Vol 0.5 (NetVolume) |
| `whistle/whistle_{short,long,double}` | Whistle | serve / rally end / fault | Vol 0.5, non-positional, Effects group |
| `crowd/crowd_bed` (12 s loop) | Crowd bed | always on in matches | Crowd group Vol 0.25, ducked by Effects |
| `crowd/crowd_swell_v01–02` | Crowd swell | a kill, or a long rally (grows with rally length) | Crowd Vol 0.5 |
| `crowd/crowd_roar_v01–02` | Crowd roar | a stuff block | Crowd Vol 0.5 |
| `net/tape_ping_v01–02` | Net · tape (T-199) | the ball clips the net tape, or really hits an antenna | Vol 0.5; PlaybackSpeed 0.8 → 1.3 over 20 → 100 studs/s (`RallyAudio.pingPitch`) |
| `net/let_cord_v01–02` | Net · let cord (T-199) | a serve that clips the tape, layered with `tape_ping` | Vol 0.6 |
| `crowd/crowd_ohh_v01–02` | Crowd ohh (T-199) | a dead ball landing within 1 stud out | Crowd Vol 0.5, non-positional |
| `ui/ui_{tick,confirm,pop}` | UI | hover / confirm / grade text | UI group Vol 0.5 |

Every take gets a random ±0.5 semitone pitch on every play (`PlaybackSpeed = 2^(st/12)`). Never play the same take twice in a
row (the `sound_spec.py --helper` pool). Ducking: −4 to −6 dB on the crowd for 150–250 ms under a heavy spike or a stuff
(T-189). The ball itself is never made louder.

## Commands used

```sh
S=docs/skills/game-sfx/scripts; O=docs/art/sfx
python3 $S/synth_sfx.py spike  --name spike_light --variants 4 --seed 13000 --pitch 185 --hardness 0.86 --slap 0.85 --room 0.5 --out $O/spike/
python3 $S/synth_sfx.py spike  --name spike_heavy --variants 4 --seed 13100 --pitch 165 --hardness 0.95 --slap 0.95 --room 0.65 --out $O/spike/
python3 $S/synth_sfx.py impact --name spike_sub --variants 2 --seed 13200 --pitch 70 --hardness 0.12 --decay 120 --drop 0.4 --room 0.3 --slap 0.1 --sub-db 0 --tail-db -30 --out $O/spike/
python3 $S/synth_sfx.py impact --name spike_sweetener --variants 2 --seed 13300 --pitch 90 --hardness 0.5 --decay 140 --drop 0.3 --room 0.85 --slap 0.4 --tail-db -14 --out $O/spike/
python3 $S/synth_sfx.py set    --name set_clean --variants 4 --seed 13400 --out $O/set/
python3 $S/synth_sfx.py dig    --name dig --variants 4 --seed 13500 --out $O/dig/
python3 $S/synth_sfx.py block  --name block_touch --variants 4 --seed 13600 --out $O/block/
python3 $S/synth_sfx.py block  --name block_stuff --variants 4 --seed 13700 --hardness 0.85 --slap 0.95 --room 0.6 --pitch 145 --out $O/block/
python3 $S/synth_sfx.py serve-toss --name serve_toss --variants 2 --seed 13800 --out $O/serve/
python3 $S/synth_sfx.py serve-hit  --name serve_float --variants 4 --seed 13900 --out $O/serve/
python3 $S/synth_sfx.py bounce    --name bounce --variants 4 --seed 14000 --out $O/bounce/
python3 $S/synth_sfx.py dive-land --name dive_land --variants 4 --seed 14100 --out $O/dive/
python3 $S/synth_sfx.py net       --name net_rattle --variants 3 --seed 14200 --out $O/net/
python3 $S/synth_sfx.py windup    --name windup --variants 2 --seed 14300 --out $O/whoosh/
python3 $S/synth_sfx.py passby    --name passby --variants 4 --seed 14400 --out $O/whoosh/
python3 $S/synth_sfx.py whistle   --name whistle_short  --variants 1 --seed 14500 --pattern short  --out $O/whistle/
python3 $S/synth_sfx.py whistle   --name whistle_long   --variants 1 --seed 14510 --pattern long   --out $O/whistle/
python3 $S/synth_sfx.py whistle   --name whistle_double --variants 1 --seed 14520 --pattern double --out $O/whistle/
python3 $S/synth_sfx.py crowd-bed   --name crowd_bed --variants 1 --seed 14600 --dur 12 --out $O/crowd/
python3 $S/synth_sfx.py crowd-swell --name crowd_swell --variants 2 --seed 14700 --out $O/crowd/
python3 $S/synth_sfx.py crowd-swell --name crowd_roar --variants 2 --seed 14800 --dur 2.5 --excite 1.0 --out $O/crowd/
python3 $S/synth_sfx.py impact      --name tape_ping --variants 2 --seed 15000 --pitch 620 --hardness 0.9 --decay 60 --drop 0.05 --room 0.3 --slap 0.5 --tail-db -28 --out $O/net/
python3 $S/synth_sfx.py net         --name let_cord --variants 2 --seed 15100 --pitch 150 --hardness 0.55 --decay 45 --room 0.45 --slap 0.6 --out $O/net/
python3 $S/synth_sfx.py crowd-swell --name crowd_ohh --variants 2 --seed 15200 --dur 1.6 --excite 0.55 --out $O/crowd/
python3 $S/synth_sfx.py ui-tick    --name ui_tick --variants 1 --seed 14900 --out $O/ui/
python3 $S/synth_sfx.py ui-confirm --name ui_confirm --variants 1 --seed 14910 --out $O/ui/
python3 $S/synth_sfx.py pop        --name ui_pop --variants 1 --seed 14920 --out $O/ui/
```
