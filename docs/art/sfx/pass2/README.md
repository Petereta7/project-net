# SFX pass 2: recorded, phone-readable touches

Built 2026-12-09 by the SFX agent for the human's A/B. Pass 1 (`docs/art/sfx/`, all synth) put 92–99 % of each
hit's energy below 300 Hz, so on a phone speaker it lost 6–15 dB. Pass 2 rebuilds every event from **trimmed CC0
recordings** (Kenney packs, freesound.org CC0) layered with a little of our own synthesis. **Nobody has listened to
these yet**: every number below is measured; the ear decides. Not committed, not uploaded.

- **Listen first:** `reels/reel_A_contact.ogg` (119 s), `reel_B_floor_net_whoosh_ui.ogg` (69 s),
  `reel_C_whistle_crowd.ogg` (87 s). Each event plays its pass-1 takes, then its pass-2 takes, level-matched; the cue
  sheet is the `.txt` beside it. `*_phone300.ogg` is the same reel through a 300 Hz high-pass (roughly what a phone
  keeps). **Look:** `sheets/sheet1…4*.png`, pass 1 beside pass 2 (spectrograms, dashed line = 300 Hz).
- **Rebuild:** `sh docs/art/sfx/pass2/src/make_pass2.sh` (build → measure → sheets → reels). Seeds are fixed: a
  rebuild gives byte-identical WAVs (checked by sha256). `manifest.json` lists every take's layers, levels and sources.

## What changed and why (measured; `metrics.md` / `metrics.json`)

| | Pass 1 | Pass 2 |
|---|---|---|
| Energy below 300 Hz, contact hits (median per event) | 92–99 % (set 59 %) | 2–76 % |
| Level lost after a 300 Hz high-pass (the phone test; target ≥ −4 dB) | −6.3 to −15.2 dB (set −2.5) | **−0.6 to −3.7 dB**, every contact event passes |
| Time to the peak of the > 1.5 kHz band (target ≤ 15 ms) | 1–5 ms (set 24 ms) | 1.2–11.8 ms |
| Crest, peak over the first 100 ms RMS (target 7–14 dB) | 6.3–10.8 dB | 9.8–12.1 dB |
| Takes per frequent sound | 3–4, same recipe with new noise | 4–6, different attack and body recordings |
| Log-mel correlation: takes of one event ≤ 0.995, neighbouring events ≤ 0.98 | not measured | max 0.991 / 0.978 |

**Method** (the bought skill's analysis, structure only; none of his audio or code is in the repo): one dry attack
recording at 0 ms, never low-passed; a body 12–25 ms later (high-pass 110 Hz, tanh drive for harmonics above 300 Hz, a
falling low-pass); the ball's own resonance (synth, 136–352 Hz) as phone weight; nothing boosted at 60 Hz; the sub only
in `spike_sub`; heavier tiers get more body, lower pitch and longer decay, never more treble. Each layer is set by its
share of the hit's **energy**, so recordings with different crests balance predictably.

**The cost of our −18 LUFS spec.** Real slaps are peaky. To sit at −18 ±1 LUFS under −2 dBTP, 54 of the 82 layered
takes needed the strongest soft clip the build allows (tanh 2.4, about 8 dB off the very tip of the attack), and 42 a
further ≤ 2.6 dB from a look-ahead limiter. The crest stays 10–12 dB. If the hits sound flattened in the A/B, lower
`crest` / raise `short_by` in `recipes.py` and accept "peak-limited" takes at −20 to −21 LUFS (check_sfx allows them).

## check_sfx.py

`python3 src/measure.py` runs `docs/skills/game-sfx/scripts/check_sfx.py` with each file's profile on every WAV and
OGG: **oneshot 146 / 146 PASS, whoosh 30 / 30, ui 6 / 6, loop 2 / 2** (184 files, exit 0). Warnings: 47 OGG codec
pre-echo on the first sample (the masters are clean) and `pure-tone` on `bounce_v05` and `set_perfect_v02`.
84 of 92 takes are inside −18 ±1 LUFS. Eight short ones pass as peak-limited (at −2 dBTP, as loud as they can be):
`set_clean_v01/02/03/05` (−19.3 to −19.9), `set_perfect_v01` (−23.0), `tape_ping_v03` (−19.4), `ui_tick` (−25.8),
`ui_confirm` (−20.6). `docs/skills/game-sfx/` had uncommitted edits by someone else; I ran that working copy.

## Per event

Phone = level lost after the 300 Hz high-pass, pass 1 → pass 2 (dB). Sources: `k_*` Kenney, `f_*` freesound (ids in
`manifest.json` → `sources`), `syn` = ours. Files are `<folder>/<event>_vNN.wav` + `.ogg`, 48 kHz mono 16-bit.

| Event (folder) | Takes | Layers | Phone p1 → p2 | HF attack ms | Crest dB |
|---|---|---|---|---|---|
| receive_soft (receive) | 4 | attack `k_grass1/2`, `k_carpet0/1`; body `k_snow0/3`, `k_step1/7`; syn ball 178–192 Hz | −11.2 → −3.2 | 11.8 | 9.8 |
| receive_firm | 4 | attack `f_land1/1b` (landing), `k_step7`; + `k_grass2`, `f_fall3`; body `k_snow1/2`, `k_step8`; ball 168–175 | −11.8 → −2.3 | 4.2 | 9.9 |
| receive_hard | 4 | attack `f_land1/1b`, `f_fall3`, `k_step8` + skin `f_flesh1/3`; body `k_punchm1/3`, `k_snow1` driven; ball 152–160 | −12.4 → −2.9 | 5.5 | 10.1 |
| dig | 4 | attack as receive, −2 st; body `f_stage1` (body on a stage) −2 to −4 st, kick-style; ball 136–142; cloth `k_cloth2/4` | −13.1 → −3.6 | 3.6 | 10.0 |
| set_clean (set) | 6 | `f_land7` (two contacts 34 ms apart) or `k_step7`; second tap `k_leather1`, `k_grass1`, `k_carpet1`; ball 295–315 | −2.5 → −1.1 | 1.4 | 10.5 |
| set_perfect | 2 | `f_land7` +2/+3 st; ball 345 / 352 Hz ringing longer; `k_tick1` at −14 dB | (new) −0.6 | 1.2 | 12.1 |
| spike_light (spike) | 6 | attack `f_smack` or `f_flesh3`, high shelf −4 dB; + `f_land1`, `k_step7`, `k_grass2`; body `k_punchm1/3`, `k_snow1/2`; ball 208–220 | −6.3 → −2.1 | 4.0 | 10.9 |
| spike_heavy | 6 | attack `f_smack` −2 to −4 st + `f_flesh1/2/3`; body `k_punchm0/2/4` at +19–22 ms, driven, + second body; ball 170–182; +2 dB at 260 Hz | −7.4 → −2.9 | 9.1 | 10.9 |
| spike_sub | 2 | syn sub 92 → 52 Hz, driven for harmonics; the hitter's own heavy spike only | −25.8 → −26.3 (by design) | – | 8.1 |
| block_touch (block) | 4 | two hands 26–33 ms apart: `f_land7b`, `f_land1/1b`, `k_grass1/2`; body `k_snow0/3`, `k_step7`; ball 228–238 | −10.8 → −1.6 | 2.8 | 10.1 |
| block_stuff | 4 | `f_smack` / `f_flesh2/3` −1 to −3 st + second hand; body `k_punchh1/2/3` (HP 110, drive 2.5); ball 160–168; net `k_cloth1/3` at +40 ms | −9.7 → −2.8 | 4.8 | 10.8 |
| serve_float (serve) | 4 | `f_land1/1b` + a little `f_smack` / `f_flesh3`; short body; ball 200–208 | −6.3 → −1.8 | 3.6 | 10.2 |
| serve_jump | 4 | `f_flesh1/3` −2 to −5 st + `f_land1`, `f_fall3`; longer body; ball 180–188 | (p1: spike_light) −2.3 | 5.8 | 10.9 |
| bounce (bounce) | 6 | `k_step0/1/7`, `k_snow0` + `k_carpet0/1`, `k_grass1/2`; floor `k_plank0–3` +6–9 st; ball 238–256 with a drop; more room | −15.2 → −3.7 | 3.3 | 9.8 |
| dive_land (dive) | 4 | `f_fall1/2/3` (body falls); body `k_dropleather`, `f_slide1`; scuff `f_rustle1/2/5`, `k_cloth2/4` | −15.1 → −2.4 | 9.4 | 10.6 |
| net_rattle (net) | 4 | cloth `k_cloth1/3/4`, `f_rustle2/5`; a soft thump `k_snow3/4`, `k_grass0` | −14.8 → −1.1 | (cloth) | 12.6 |
| tape_ping | 3 | `k_plank0/4` +8–11 st; tick `k_belt1/2`; syn ping 610–690 Hz | 0.0 → −0.4 | 3.5 | 10.6 |
| let_cord | 2 | `k_plank0/4` +7 st; net shiver `k_cloth2/3/4`; `k_belt1/2` | −10.0 → −1.6 | 2.1 | 10.4 |
| windup (whoosh) | 2 | `f_swooshlight` −5/−7 st + `f_swoosh1/2`, over a syn rising noise band; stops at the peak (203 / 231 ms in) | 0.0 → −0.3 | – | – |
| passby | 4 | `f_swoosh3/4`, `f_whoosh03`, `f_swish`; **peak 35–45 ms in** (pass 1: ~95 ms) | 0.0 → 0.0 | – | – |
| ui_tick / ui_confirm / ui_error (ui) | 1 each | `k_tick1` + `k_uiclick3`; `k_select2` twice (second +5 st); `k_error4` −3 st | 0 | 1–2 | – |
| whistle_short / long / double; crowd_bed (12 s loop) / swell / roar / ohh | 1 each; 1 / 2 / 2 / 2 | **syn** pea whistle v2; **syn** crowd v2 | 0 to −0.9 | – | – |
| not remade: `spike_sweetener`, `serve_toss`, `ui_pop` | – | keep pass 1's, or drop the sweetener (the heavy body is now baked in) | | | |

## Still synthetic: needs a recording (the proxy here refuses freesound.org and every audio host, HTTP 403)
- **Whistle:** our synth, improved as asked: pea flutter 42.9 Hz at 43 % depth (pass 1: 25.7 Hz, 7 %), breath 2–6 kHz
  at −15 dB, a noise chiff, a 0.6 s hall tail. Not adopted: "peak −3 dBTP" (it contradicts −18 LUFS; peak −10 to −13 dBTP).
- **Crowd:** our synth, improved: formant voice grains (murmur syllables, "yeah" / "woo" / "aah" cheers, a falling
  "ohh"), clappers, consonant hiss (energy above 5 kHz: 0 % → 4–5 %), a gym impulse response. Still a placeholder.
- **CC0 candidates I confirmed by licence page (not downloaded; the human can fetch them):** crowd: freesound 412160
  "Fans at Basketball Game" (phillyfan972, 1:52), 221568 "cheering and clapping crowd 1" (AlaskaRobotics, school gym,
  14 s), 324756 "Sports Crowd Various Sounds" (FlatHill, 5:20, outdoor). Whistle: 218318 "Referee whistle blow,
  gymnasium" (SpliceSound, 3.3 s), 538422 "Referee whistle sound" (Rosa-Orenes256, 0.5 s). Run them through
  `process_sfx.py --licence CC0-1.0 --origin <url> --author <name>`.

## Licences

62 trimmed layers in `sources/` (1.8 MB; `sources/sources.json` and `manifest.json` → `sources` give file, author,
original id, URL, cut window, sha256). All **CC0 1.0** (https://creativecommons.org/publicdomain/zero/1.0/): 39 from
Kenney (Impact Sounds 23, RPG Audio 12, Interface Sounds 3, UI Audio 1; kenney.nl) and 23 from 14 freesound.org
uploads (770176 G40X, 344409 jawbutch, 646661 / 646662 SoundDesignForYou, 519262 SeanPorio, 395025 genel, 735421
maatre, 494790 / 494791 / 494795 brandondelehoy, 263595 PorkMuncher, 733890 velcronator, 393811, 475132 bolkmar).
The freesound licences come from the bought library's manifest; I could not re-open the pages from here, so lane A
should click each URL once before upload. Nothing from `owner-*`, no preset audio, none of his scripts.

## Config Banks (lane C) and the upload batch (lane A)

Roblox allows an unverified account 100 audio uploads per 30 days. All 92 takes would use the month, so batch 1 is
**60 files** (53 recorded + 7 synth; hold the 7 back if the human wants real whistle / crowd first):

| Bank (`Config.Audio.Banks`) | Batch 1 takes | Ids | Later |
|---|---|---|---|
| ReceiveSoft / ReceiveFirm / ReceiveHard / Dig | `_v01–03` each | 3 each (Dig was 4) | `_v04` |
| Set | `set_clean_v01, 03, 04, 06` | 4 | `_v02, 05` |
| **SetPerfect** (new; today a +2 st pitch on Set) | `set_perfect_v02` | 1 | `_v01` |
| SpikeLight / SpikeHeavy; SpikeSub (SpikeSweetener: none, set `Ids = {}` or keep pass 1) | `_v01–04` each; `spike_sub_v01` | 4 each; 1 (was 2) | `_v05–06`; `_v02` |
| BlockTouch / BlockStuff / ServeFloat | `_v01–03` each | 3 each (was 4) | `_v04` |
| jump serve | SpikeLight × 0.8, as now | 0 | `serve_jump_v01–04` → a **ServeJump** bank |
| Bounce; NetRattle | `bounce_v01–04`; `net_rattle_v01–03` | 4; 3 | `_v05–06`; `_v04` |
| **DiveLand** (new) | `dive_land_v01, 03` | 2 | `_v02, 04` |
| TapePing / LetCord | `tape_ping_v01–02` / `let_cord_v01` | 2 / 1 | `tape_ping_v03`, `let_cord_v02` |
| wind-up / pass-by / whistles / UI (no bank yet) | `windup_v01`; `passby_v01, v03`; 3 whistles; tick, confirm, error | 1; 2; 3; 3 | the rest |
| CrowdBed / CrowdSwell / CrowdRoar / CrowdOhh | bed, `swell_v01`, `roar_v01`, `ohh_v01` | 1 each | `_v02` |

Total 12 + 4 + 1 + 9 + 9 + 4 + 2 + 3 + 3 + 9 + 4 = **60**; the other 32 go in a second batch. Lane C: pass-by `PeakOffset`
becomes about 0.04 s (each whoosh's `peak_ms` is in `manifest.json`); the pass-2 one-shots are 170–400 ms, shorter
than pass 1's 250–700 ms; keep the runtime ±0.5 st pitch and no-repeat pool. Upload the `.wav`, private, and write
each id into `manifest.json` (`roblox_asset_id`).
