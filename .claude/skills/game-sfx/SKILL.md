---
name: game-sfx
description: Design, generate, process, check, review and wire sound effects for a Roblox game (built for Project NET, a volleyball game). Use it whenever a task touches game audio, even if it only says "sound", "thump", "whoosh", "whistle", "crowd", "SFX", "SoundId", "SoundGroup", "Feedback.Kinds" or "make it sound punchier". Covers impact layering per volleyball action (receive, dig, set, spike, block, serve, bounce, dive, net), whooshes, UI sounds, crowd and whistle; loudness targets (LUFS, true peak), trimming, fades and formats; Roblox upload limits, privacy, Sound and SoundGroup properties, ducking, preloading and the Audio API; licensing (CC0, Sonniss, Splice, never ripped audio); and A/B listening tests for the human. Includes numpy scripts that synthesise placeholder sounds, render layered hits from JSON recipes (attack / body / sub / sweetener / tail, onset-anchored, with variations and A/B variants), normalise and convert files, PASS/FAIL-check them (plus phone-speaker, attack, crest, pure-tone, variation and tier warnings), compare spectrograms, plan Roblox upload quota, check the repo against the live Config ids, print Config.luau snippets, and build listening reels.
---

# Game SFX for Roblox (Project NET)

Use this skill to make sound effects and sound specs that are right the first time: punchy, readable
on a phone speaker, and checked. The machine checks format, level, timing and clicks (PASS/FAIL) and
warns about known craft flaws (WARN); the human's ear makes every final pick. The scripts need only
`python3` with numpy and scipy. ffmpeg, if present, adds OGG/FLAC/MP3 input and OGG output;
matplotlib, if present, adds the spectrogram PNG.

## Hard rules

1. **Own or licensed audio only.** Use our synthesis or recordings, CC0 (Kenney, Freesound CC0: these may sit in the repo with a provenance row), Sonniss GDC, Splice (in-game only), or Roblox Creator Store audio (inside Roblox). Never a file whose licence is unclear, and never the audio bundled with a bought tool (its `owner-*` recordings, renders or presets). **Never** ripped audio from any game, stream or video. SPIKED is copied for mechanics only, never its sounds; describe the physical event, not "like SPIKED". No CC-BY-NC or unknown licences. Details: `references/sourcing_and_licensing.md`.
2. **Log provenance before upload:** the source URL or synth command, author, exact licence, and edits. `process_sfx.py --licence --origin --author` writes them into `manifest.json`.
3. **Every file passes `check_sfx.py`** with the right profile before anyone listens to it or uploads it. Its craft lines are WARN only: for each WARN, fix the layer or write one line saying why it is right for this sound.
4. **Gameplay numbers live in `src/shared/Config.luau`** (volumes, pitches, distances, ids). `sound_spec.py` prints them in the repo style. Playback is client-only and cosmetic, with no new remotes.
5. **The human picks by ear.** Hand over level-matched reels plus one HUMAN.md line per decision, each with a default. Agents never publish the game; upload goes through T-178 or the human.
6. **Don't distribute third-party-derived sounds** on the Creator Store. Keep uploads private and grant only our experience.

## Procedure

1. **Spec.** Look the action up in `references/volleyball_recipes.md`: layers, length, synth preset, starting Config volume and pitch, variation, sync point and per-viewer rules. Name the physical event and the tier (power p, grade).
2. **Source.**
   - Whooshes, UI and ticks: synthesise; they're credible.
   - Contact hits: **layer them from a recipe** (step 3b). A bare synth preset is a placeholder: its body is a sine, and it nearly vanishes on a phone (`references/layering.md` §3 has the measurements). Use a CC0 or own recording as the body or the attack when one exists.
   - The whistle: synthesise a placeholder now, and A/B it against a CC0 or own recording.
   - Crowd: synth is a placeholder only.
3. **Generate or process.**
   a. Single-source sounds (whooshes, UI, whistle, placeholders) and raw recordings:
   ```bash
   S=<skill>/scripts
   python3 $S/synth_sfx.py --list                                    # presets and their params
   python3 $S/synth_sfx.py passby --variants 4 --seed 7 --out OUT/   # 4 takes, WAV + OGG
   python3 $S/process_sfx.py RAW/*.wav --out OUT/ --licence CC0-1.0 --origin <url> --author <name>
   python3 $S/process_sfx.py crowd.wav --profile loop --loop-xfade 1 --out OUT/
   ```
   b. Layered hits, from a JSON recipe (`references/layering.md`: the roles, the stagger, each op):
   ```bash
   python3 $S/render_sfx.py --example > OUT/spike_heavy.recipe.json  # a 5-layer starter: edit it
   python3 $S/render_sfx.py OUT/spike_heavy.recipe.json --out OUT/ --variations 4 --check
   python3 $S/render_sfx.py OUT/spike_heavy.recipe.json --out OUT/ --stems   # hear one layer alone
   ```
   One layer owns the attack (`at: 0`, `anchor: onset`); body about +12 to +25 ms; sub about +8 ms on the `sub` bus. Sample layers carry `licence`, `origin` and `author` in their `source`. Keep the recipe next to its renders: the recipe is the sound.
4. **Check.** Exit code 0 means every file passed the hard rules; then read the WARN lines.
   ```bash
   python3 $S/check_sfx.py OUT/{receive,set,spike,block}_*_v*.wav         # contact one-shots + craft + GROUP lines
   python3 $S/check_sfx.py --manifest docs/art/sfx/manifest.json FILES     # roles (hit / sub / other) from the manifest
   python3 $S/check_sfx.py --profile whoosh OUT/{windup,passby}_v*.wav     # synced on their peak
   python3 $S/check_sfx.py --profile whoosh --max-lead-ms 1000 --hit-ms 412 OUT/serve_windup.wav   # a wind-up into a hit
   python3 $S/check_sfx.py --profile ui OUT/ui-*.wav
   python3 $S/check_sfx.py --profile loop OUT/crowd-bed*.wav
   ```
   - Check the OGG too if you'll ship OGG. Lossy files get the −1 dBTP limit and a looser click threshold.
   - Pass all takes and all tiers of a sound in one call, so the `variation` and `tiers` GROUP lines can compare them.
   - To see why a sound reads weaker than a reference we may hold: `python3 $S/compare_spectrogram.py OUT/spike_heavy_v01.wav REF/cc0_hit.wav --out OUT/cmp_spike.png`.
5. **Listen-ready.** Build a reel for the human (`references/listening_tests.md`).
   ```bash
   python3 $S/make_reel.py --out OUT/reel --section Spike "OUT/spike_v*.wav" --section Block "OUT/block_v*.wav"
   python3 $S/render_sfx.py OUT/spike_heavy.recipe.json --out OUT/ --ab --reel   # A punchier / B bigger, level-matched reel
   python3 $S/make_reel.py --out OUT/ab_spike --ab A=OUT/spike_a.wav B=OUT/spike_b.wav --repeat 3   # any two files
   ```
   Link the `.ogg` and the `.txt` cue sheet from `coord/HUMAN.md` with a default answer. A/B options must be level-matched (`--ab` does it) and differ in one named parameter: `--ab` makes A = attack +2 dB, body −1 dB and B = body and sub +1.5 dB, and prints the HUMAN.md wording.
6. **Upload** the lossless WAV (or FLAC), mono, 48 kHz, private, and grant the experience. Then write the ids into the manifest (`roblox_asset_id`) and into Config.
   ```bash
   python3 $S/roblox_delivery.py quota --manifest docs/art/sfx/manifest.json --first Spike,Receive   # 30-day batches; every take is one upload
   python3 $S/roblox_delivery.py preroll OUT/serve_windup.wav --render-log OUT/serve_windup.render.json --name ServeWindup
   python3 $S/roblox_delivery.py live --config src/shared/Config.luau --manifest docs/art/sfx/manifest.json   # after: which banks are still silent
   ```
   A sound with a lead-in before its hit needs `PreRoll` (the recipe's hit time, never "the loudest event").
7. **Wire.**
   ```bash
   python3 $S/sound_spec.py --groups --task T-189               # SfxGroups with crowd ducking
   python3 $S/sound_spec.py --name Spike --files "OUT/spike_v*.wav" --volume 0.9 --task T-189 --ids 1,2,3,4
   python3 $S/sound_spec.py --name PassBy --files "OUT/passby_v*.wav" --peak-sync --task T-189
   python3 $S/sound_spec.py --helper > SfxPlayer.luau            # pool, no-repeat pick, pitch jitter
   ```
   The helper is a template: adapt it into `src/client`, then run `lune run tools/check_all` (stylua, selene, luau-lsp) as CLAUDE.md requires.
8. **Verify in Studio** (when it's connected):
   - the sound lands within 1 frame of the visual contact;
   - no first-play silence (preload);
   - no Doppler blip from teleporting pooled attachments;
   - the crowd ducks.
   If Studio isn't connected, mark these `skipped (Studio not connected)`.

## The numbers

| Item | Value | Source / note |
|---|---|---|
| Master file | **WAV 16-bit or FLAC, 48 kHz, mono** (stereo only for non-positional beds and UI) | Roblox: ≤ 48 kHz, transcodes uploads |
| Lossy | OGG Vorbis q6. **Never MP3**: ~25 ms encoder/decoder delay plus padding, so late one-shots and clicking loops | MP3 has no standard delay field |
| One-shot loudness | **−18 LUFS momentary-max ±1** (400 ms window); below it only if peak-limited | one reference level, so Config Volume is the mix |
| Loop loudness | **−18 LUFS integrated ±1** (BS.1770 gated) | |
| True peak | **≤ −2 dBTP master** (Roblox re-encodes; EBU Tech 3344); ≤ −1 dBTP decoded OGG (R128) | we measured +0.53 dB of Vorbis overshoot |
| Lead silence | **≤ 5 ms** contact sounds; ≤ 20 ms whooshes (they sync on the peak: `PeakOffset`) | A/V sync is detectable at +45 / −125 ms; aim ≤ 1 frame |
| Fades | in **1 ms** (≤ 2), out **15 ms**; loops: crossfade, no fades | the first and last sample are 0 |
| Trailing silence | ≤ 150 ms (WARN) | |
| DC | median ≤ 0.002 (−54 dBFS); 20 Hz high-pass | |
| Clipping | no sample ≥ 0.999 FS | |
| Length | contact 0.25–0.65 s; whoosh 0.25–0.6 s; whistle 0.35–1 s; beds 10–30 s loops | Roblox: < 7 min, < 20 MB; Creator Store SFX < 10 s |
| Variation | **4 takes** per frequent sound, no immediate repeat, **±0.5 st** random pitch per play (`PlaybackSpeed = 2^(st/12)`), optional ±1 dB | repetition fatigue |
| Layer stagger | attack at 0 (onset-anchored, never jittered); body **+12 to +25 ms**; sub **about +8 ms**, mono `sub` bus | `references/layering.md` §1 |
| Phone test (WARN) | a contact hit loses **≤ 6 dB** to a 300 Hz high-pass | phone speakers; pass-1 hits: median −11.2 dB |
| Attack (WARN) | **≤ 15 ms** to climb 10 dB above 1.5 kHz | one dry layer owns the attack |
| Crest (WARN) | peak − RMS of the first 100 ms: **7–14 dB** | below = flat wall, above = all click |
| Hit rise (WARN) | **≥ 4 dB** over the 50 ms before the hit | the hit must jump out of its wind-up |
| Pure tone (WARN) | **≤ 80 %** of the energy within 1/3 octave of one partial | a sine is not a body |
| Likeness (WARN) | two hits in one file **≤ 0.98**; two takes of one sound **≤ 0.995** (log-mel) | no machine-gun repeats |
| Tiers (WARN) | a heavier tier is **never higher** in body pitch (half a semitone of slack) | heavier = lower, more low end, longer |
| Pre-roll | wind-up sounds: `PreRoll` = the recipe's hit time; start `PreRoll` s before the contact frame | `roblox_delivery.py preroll` |
| Power tiers | spike Vol 0.6 + 0.4p, −2 st at p = 1; perfect set +2 st; dig −3 st, +3 dB | repo research §3 (rec) |
| 3D | `InverseTapered`, Min **10**, Max **150** studs (current Config); Min ≥ the camera distance (the listener is the camera) | Sound docs |
| Ducking | in the code: scripted, Crowd −5 dB, hold 0.15 s, release 0.08 s (`Config.Audio.Duck`). The alternative: `CompressorSoundEffect` on Crowd, SideChain = Effects, Threshold −30 dB, Ratio 4 | (rec), tune by ear |
| Upload quota | **every take is one upload.** The audio page says 100 (unverified account) / 2,000 (ID-verified) per 30 days; the Open Cloud page says 10 / 100. `roblox_delivery.py quota` defaults to 100: read the account's real number first and pass `--limit` | conflicting docs |

## Project NET today (read before wiring)

Read from the code on Dec 9 2026 (details: `references/roblox_audio.md` §9):
- **The wiring exists.** `SfxPlayer.luau` (T-189 part C) plays `Config.Audio.Banks` through SoundGroups Effects / Crowd / UI: a pool per take, no immediate repeat, 3D or 2D per bank, a looped crowd bed that follows the rally (T-199).
- **Ducking is scripted**, not a compressor: `SfxPlayer:Duck` drops the Crowd group by `Config.Audio.Duck` (−5 dB, hold 0.15 s, release 0.08 s) under a heavy spike or a stuff block.
- **The volume sliders are split:** `EffectsVolume`, `CrowdVolume`, `UIVolume`, plus the master `SoundVolume`.
- **`Serve` exists** in `Config.Feedback.Kinds` (0.7 / 1.06, T-187) and as the `ServeFloat` bank; the serve is no longer silent.
- **No sound of ours is in the live game yet.** All 20 banks have empty ids (59 slots) and all 77 manifest takes lack an asset id, so every touch still plays the built-in fallback (`action_jump_land.mp3` in `ContactFeedback.luau`). `roblox_delivery.py live` reports this; run it after every upload.
- **The pass-1 files (`docs/art/sfx`) are placeholders.** They pass every hard rule, but 42 of 48 contact hits WARN on the phone test and 41 of 48 on pure-tone (`references/layering.md` §3). Pass 2 (`docs/art/sfx/pass2/`) replaces them with layered renders.
- Not built yet: a `PreRoll` field and a wind-up scheduler in `SfxPlayer`; spike sync in the animation (the sound led the hand by ~80 ms when last measured).
- Keep the legacy `Sound` API for now, behind `SfxPlayer`. Roblox docs now "discourage" Sound and SoundGroup in favour of AudioPlayer/AudioEmitter; migrating is the Architect's call (`references/roblox_audio.md` §7).

## Reference files

| Read | When |
|---|---|
| `references/volleyball_recipes.md` | designing or reviewing any volleyball sound: the per-action table, layering, tiers, by-viewer mix, synth vs record per action |
| `references/layering.md` | writing a recipe for `render_sfx.py`, or reading a craft WARN: the five roles, stagger and anchoring, each chain op, every check with its limit, reason, fix and blind spots, A/B variants, pre-roll |
| `references/roblox_audio.md` | uploading, quota and batches, our delivery targets and why they differ from other tools, pre-roll, the repo-vs-live check, privacy and permissions, Sound/SoundGroup/SoundService properties, RollOffMode, effects, preloading, latency, the Audio API, spatial audio, current repo state |
| `references/loudness_and_format.md` | levels, metering method, formats, trims and fades, loops, codec effects, and why each number |
| `references/sourcing_and_licensing.md` | where sounds may come from; CC0, Freesound, Kenney, Sonniss, Splice, Creator Store terms; which samples may sit in the repo; AI generators (ElevenLabs, Stable Audio) |
| `references/listening_tests.md` | what to ask the human, the A/B protocol, the HUMAN.md template |

Every claim in the references is tagged [V] (read in the source), [V2] (community or secondary),
[M] (measured with these scripts), [B] (practice from a bought SFX skill's notes: we reimplemented
the ideas, none of its code or audio is here), UNVERIFIED, or (rec). Don't present a [B], UNVERIFIED
or (rec) item as fact.

## Scripts

| Script | What it does |
|---|---|
| `synth_sfx.py` | one procedural sound from a preset (placeholders, whooshes, UI, whistle, crowd) |
| `render_sfx.py` | **a layered one-shot from a JSON recipe**: roles, sources (synth preset or sample file), `at` + `anchor`, per-layer chain, buses, master to our targets; `--variations`, `--stems`, `--ab`, `--reel`, `--check` |
| `process_sfx.py` | a raw or downloaded file made game-ready, with provenance in `manifest.json` |
| `check_sfx.py` | hard rules (PASS/FAIL, exit code) plus craft checks and GROUP checks (WARN) |
| `compare_spectrogram.py` | ours vs a reference: one PNG and the craft measures side by side |
| `make_reel.py` | listening reels: sections at shipping level, or level-matched A/B |
| `roblox_delivery.py` | `preroll` (PreRoll for wind-ups), `quota` (30-day upload batches), `live` (empty Config ids, takes without asset ids) |
| `sound_spec.py` | Config.luau snippets, SoundGroups, the SfxPlayer template |
| `selftest_sfx.py` | the self-test of all of the above on synthetic audio: run it after changing any script |
| `sfx_common.py`, `sfx_metrics.py` | shared I/O, loudness and DSP; the craft measurements and their limits (one place) |

## Script notes

- All scripts take `--help`. Outputs are deterministic for a given `--seed`: the same input gives byte-identical WAV and OGG.
- `render_sfx.py`:
  - Times are ms from the hit; a negative `at` is a lead-in and becomes `pre_roll_ms` in `<name>.render.json`.
  - `anchor`: `onset` (the measured attack lands on `at`), `peak` (the loudest 10 ms does), `start` (the first sample does).
  - Chain ops: `gain highpass lowpass shelf peak transient drive bass_harmonics envelope fade pitch trim`.
  - `_v01` is the recipe as written; later takes jitter layer timing, gain and pitch (`variation`) and reseed synth layers. The attack layer never moves in time; `"jitter": false` locks a layer.
  - A bad recipe exits 2 with the layer and the reason. A sample layer without `licence` prints a WARN.
- `check_sfx.py` craft checks: run in the `oneshot` profile (or with `--hit-ms`); `--role hit|sub|other`, `--manifest`, `--tier-order light,medium,heavy`, `--no-craft`. WARNs never change the exit code; `--json` adds a `craft` block per file and the GROUP rows.
- `roblox_delivery.py`: `quota` takes `--verified`, `--limit`, `--used`, `--reserve` (default 10), `--first`; `live --strict` exits 1 when anything is flagged; `preroll` refuses to guess a hit time.
- `compare_spectrogram.py`: both files are level-matched first; `--ms` sets the window; exit 3 (table only) without matplotlib.
- `selftest_sfx.py`: `-v` shows the tools' output, `-k name` runs a subset. 20 tests; exit 0 = all passed.
- `synth_sfx.py`:
  - Presets: `impact whoosh pop ui-tick ui-confirm whistle crowd-bed crowd-swell receive dig set spike block serve-toss serve-hit bounce dive-land net windup passby`.
  - Overrides: `--pitch --hardness --decay --drop --room --slap --tail-db --sub-db --gap-ms --dur --lo --hi --peak-at --bw-oct --doppler --shape --f0 --pattern --voices --excite`.
  - Whooshes are limited to reach the target; impacts never are, to keep the transient.
- `process_sfx.py`:
  - Runs: decode → mono → 48 kHz → DC/HPF → trim → fades → normalise (TP-capped, or `--limit`) → `--pitch-variants` / `--gain-variants` → WAV + OGG + `manifest.json`.
  - Gain variants are deliberately off-target: check them with `--target <−18+g>`.
- `check_sfx.py` hard rules: profiles `oneshot`, `whoosh`, `ui`, `loop`; `--distribute` adds the < 10 s Creator Store rule; `--json` writes a report.
- `sound_spec.py`: `--groups`, `--name ... --files/--manifest --ids`, `--peak-sync`, `--helper`.
- `make_reel.py`: `--section TITLE FILES...` (shipping levels) and `--ab A=f B=f` (level-matched, alternating).
