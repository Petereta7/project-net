---
name: game-sfx
description: Design, generate, process, check, review and wire sound effects for a Roblox game (built for Project NET, a volleyball game). Use it whenever a task touches game audio, even if it only says "sound", "thump", "whoosh", "whistle", "crowd", "SFX", "SoundId", "SoundGroup", "Feedback.Kinds" or "make it sound punchier". Covers impact layering per volleyball action (receive, dig, set, spike, block, serve, bounce, dive, net), whooshes, UI sounds, crowd and whistle; loudness targets (LUFS, true peak), trimming, fades and formats; Roblox upload limits, privacy, Sound and SoundGroup properties, ducking, preloading and the Audio API; licensing (CC0, Sonniss, Splice, never ripped audio); and A/B listening tests for the human. Includes numpy scripts that synthesise placeholder sounds, normalise and convert files, PASS/FAIL-check them, print Config.luau snippets, and build listening reels.
---

# Game SFX for Roblox (Project NET)

Use this skill to make sound effects and sound specs that are right the first time. The machine
checks format, level, timing and clicks; the human's ear makes every final pick. The scripts need
only `python3` with numpy and scipy. ffmpeg, if present, adds OGG/FLAC/MP3 input and OGG output.

## Hard rules

1. **Own or licensed audio only.** Use our synthesis or recordings, CC0, Sonniss GDC, Splice (in-game only), or Roblox Creator Store audio (inside Roblox). **Never** ripped audio from any game, stream or video. SPIKED is copied for mechanics only, never its sounds; describe the physical event, not "like SPIKED". No CC-BY-NC or unknown licences. Details: `references/sourcing_and_licensing.md`.
2. **Log provenance before upload:** the source URL or synth command, author, exact licence, and edits. `process_sfx.py --licence --origin --author` writes them into `manifest.json`.
3. **Every file passes `check_sfx.py`** with the right profile before anyone listens to it or uploads it.
4. **Gameplay numbers live in `src/shared/Config.luau`** (volumes, pitches, distances, ids). `sound_spec.py` prints them in the repo style. Playback is client-only and cosmetic, with no new remotes.
5. **The human picks by ear.** Hand over level-matched reels plus one HUMAN.md line per decision, each with a default. Agents never publish the game; upload goes through T-178 or the human.
6. **Don't distribute third-party-derived sounds** on the Creator Store. Keep uploads private and grant only our experience.

## Procedure

1. **Spec.** Look the action up in `references/volleyball_recipes.md`: layers, length, synth preset, starting Config volume and pitch, variation, sync point and per-viewer rules. Name the physical event and the tier (power p, grade).
2. **Source.**
   - Whooshes, UI and ticks: synthesise; they're credible.
   - Contact hits and the whistle: synthesise a placeholder now, and A/B it against a CC0 or own recording.
   - Crowd: synth is a placeholder only.
3. **Generate or process.**
   ```bash
   S=<skill>/scripts
   python3 $S/synth_sfx.py --list                                    # presets and their params
   python3 $S/synth_sfx.py spike --variants 4 --seed 7 --out OUT/    # 4 takes, WAV + OGG
   python3 $S/synth_sfx.py impact --pitch 160 --hardness 0.8 --decay 45 --room 0.5 --name hit --out OUT/
   python3 $S/process_sfx.py RAW/*.wav --out OUT/ --licence CC0-1.0 --origin <url> --author <name>
   python3 $S/process_sfx.py crowd.wav --profile loop --loop-xfade 1 --out OUT/
   ```
4. **Check.** Exit code 0 means every file passed.
   ```bash
   python3 $S/check_sfx.py OUT/{receive,set,spike,block}_v*.wav           # contact one-shots
   python3 $S/check_sfx.py --profile whoosh OUT/{windup,passby}_v*.wav     # synced on their peak
   python3 $S/check_sfx.py --profile ui OUT/ui-*.wav
   python3 $S/check_sfx.py --profile loop OUT/crowd-bed*.wav
   ```
   Check the OGG too if you'll ship OGG. Lossy files get the −1 dBTP limit and a looser click threshold.
5. **Listen-ready.** Build a reel for the human (`references/listening_tests.md`).
   ```bash
   python3 $S/make_reel.py --out OUT/reel --section Spike "OUT/spike_v*.wav" --section Block "OUT/block_v*.wav"
   python3 $S/make_reel.py --out OUT/ab_spike --ab A=OUT/spike_a.wav B=OUT/spike_b.wav --repeat 3
   ```
   Link the `.ogg` and the `.txt` cue sheet from `coord/HUMAN.md` with a default answer. A/B options must be level-matched (`--ab` does it) and differ in one named parameter.
6. **Upload** the lossless WAV (or FLAC), mono, 48 kHz, private, and grant the experience. Then paste the ids into Config.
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
| Power tiers | spike Vol 0.6 + 0.4p, −2 st at p = 1; perfect set +2 st; dig −3 st, +3 dB | repo research §3 (rec) |
| 3D | `InverseTapered`, Min **10**, Max **150** studs (current Config); Min ≥ the camera distance (the listener is the camera) | Sound docs |
| Ducking | Crowd group `CompressorSoundEffect`, SideChain = Effects, Threshold −30 dB, Ratio 4, Attack 0.1 s, Release 0.4 s | (rec), tune by ear |
| Upload quota | the audio page says 100 (unverified account) / 2,000 (ID-verified) per 30 days; the Open Cloud page says 10 / 100: **plan on the lower** | conflicting docs |

## Project NET today (read before wiring)

- `ContactFeedback.luau` plays **one built-in sample** (`action_jump_land.mp3`) for every touch on 6 pooled positional voices.
- `Config.Feedback.Kinds` sets Volume/Pitch per kind and **lacks `Serve`**, so the serve is silent.
- One `SoundVolume` setting covers everything.
- The planned work (T-189, repo research §6 item 11):
  - layered sounds per kind;
  - wind-up and pass-by whooshes, the whistle, crowd by rally length;
  - SoundGroups Effects / Crowd / UI, with ducking;
  - split volume sliders;
  - spike sync fixed in the animation (the sound leads the hand by ~80 ms today).
- Keep the legacy `Sound` API for now, behind one module. Roblox docs now "discourage" Sound and SoundGroup in favour of AudioPlayer/AudioEmitter; migrating is the Architect's call (`references/roblox_audio.md` §7).

## Reference files

| Read | When |
|---|---|
| `references/volleyball_recipes.md` | designing or reviewing any volleyball sound: the per-action table, layering, tiers, by-viewer mix, synth vs record per action |
| `references/roblox_audio.md` | uploading, privacy and permissions, Sound/SoundGroup/SoundService properties, RollOffMode, effects, preloading, latency, the Audio API, spatial audio, current repo state |
| `references/loudness_and_format.md` | levels, metering method, formats, trims and fades, loops, codec effects, and why each number |
| `references/sourcing_and_licensing.md` | where sounds may come from; CC0, Freesound, Kenney, Sonniss, Splice, Creator Store terms |
| `references/listening_tests.md` | what to ask the human, the A/B protocol, the HUMAN.md template |

Every claim in the references is tagged [V] (read in the source), [V2] (community or secondary),
[M] (measured with these scripts), UNVERIFIED, or (rec). Don't present an UNVERIFIED or (rec) item as fact.

## Script notes

- All scripts take `--help`. Outputs are deterministic for a given `--seed`.
- `synth_sfx.py`:
  - Presets: `impact whoosh pop ui-tick ui-confirm whistle crowd-bed crowd-swell receive dig set spike block serve-toss serve-hit bounce dive-land net windup passby`.
  - Overrides: `--pitch --hardness --decay --drop --room --slap --tail-db --sub-db --gap-ms --dur --lo --hi --peak-at --bw-oct --doppler --shape --f0 --pattern --voices --excite`.
  - Whooshes are limited to reach the target; impacts never are, to keep the transient.
- `process_sfx.py`:
  - Runs: decode → mono → 48 kHz → DC/HPF → trim → fades → normalise (TP-capped, or `--limit`) → `--pitch-variants` / `--gain-variants` → WAV + OGG + `manifest.json`.
  - Gain variants are deliberately off-target: check them with `--target <−18+g>`.
- `check_sfx.py`: profiles `oneshot`, `whoosh`, `ui`, `loop`; `--distribute` adds the < 10 s Creator Store rule; `--json` writes a report.
- `sound_spec.py`: `--groups`, `--name ... --files/--manifest --ids`, `--peak-sync`, `--helper`.
- `make_reel.py`: `--section TITLE FILES...` (shipping levels) and `--ab A=f B=f` (level-matched, alternating).
