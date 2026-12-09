# Volleyball SFX recipes (Project NET)

Tags as in roblox_audio.md: [V] read in a source this session, [V2] secondary, **(rec)** our
proposal (a starting point the human tunes by ear), UNVERIFIED.

## 1. How an impact is built

To build these layers as separate, staggered, onset-anchored sources (the way to a hit that survives a phone
speaker), write a recipe for `render_sfx.py`: `layering.md` has the roles, the timing and the checks. The single
`synth_sfx.py` presets below are placeholders for contact hits.

**Layers** (practitioner model [V] Violet Recording; repo research §1.5):

| Layer | What it is | Band | Length (rec) | In synth_sfx.py |
|---|---|---|---|---|
| Transient | the click or crack that tells *when* | mostly > 1 kHz | 0–10 ms | `hardness` sets length (6 → 1.5 ms), high-pass (0.7 → 3.5 kHz) and level |
| Body | the pitched thump that tells *what* (ball, hand, floor) | 100–400 Hz fundamental plus inharmonic modes | 10–80 ms decay | `pitch`, `decay_ms`, `drop` (onset glide), modes 1, 1.52, 2.03, 2.71 |
| Slap | leather or skin noise riding the body | 0.3–6.5 kHz band-passed noise | 6–16 ms | `slap` |
| Sub | a felt punch on the hitter's own heavy hit | 30–60 Hz, a sine falling 90 → 50 Hz | 80–400 ms | `sub_db` (off by default) |
| Tail | the room: a gym floor/wall reflection plus a short dark decay | < 2–3 kHz | 80–400 ms | `room`, `tail_db` |

**Rules from the sources:**
- Each layer owns its own band; two bodies near 200 Hz muddy each other. Line every layer up on the same start.
- Keep game hits to a few hundred ms so repeats don't tire the ear. Shorten the body and the sub for games.
- Phones lack bass: add harmonics with saturation and rely on the transient [V Violet]. synth_sfx.py drives `tanh` saturation by hardness.
- Ground truth: a spike's hand–ball contact lasts **16–27 ms** (mean ~20 ms), and the ball leaves at 8.6–18.2 m/s [V J Sports Sci Med 2023]. So the transient plus body onset of a real hit is about 20 ms, and the *sound* of power is mostly the brightness and level of that burst.

**Scale by power and grade** (repo research §3, (rec)):
- Volume and brightness rise with the outgoing power p = |v0| ÷ the kind's max.
- Spike pitch −2 st at p = 1.
- A perfect set +2 st and cleaner; a tap set +1 st.
- Every layer gets ±0.5 st random pitch on **every** play. Repetition is what players notice: "Sound effects which are used frequently can sound painfully repetitive very quickly" (Prosser [V]). Fighting games sort takes into low, medium and heavy (Killer Instinct, 1,700 takes [V]).

**Variation budget (rec):**
- 3–4 distinct takes (`--variants 4`) for every frequent sound, picked at random with no immediate repeat (the SfxPlayer template).
- Plus runtime ±0.5 st pitch and optionally ±1 dB volume.
- Take differences come from new noise and ±0.7 st pitch, ±12 % decay and ±0.05 hardness (`jitter()`). They should read as the *same* sound hit again, not a different sound.
- Bake pitch variants only to save CPU or make tiers. Each baked file costs an upload from the quota.

## 2. Per-action table

**Columns:**
- **Preset:** `synth_sfx.py <preset>`.
- **Length:** the measured duration of our renders (trimmed at −60 dB).
- **Config:** the proposed `Volume` and pitch (st) in Config, before the group and player volume.
- **Sync:** what lines up with what.

All assets are mastered to −18 LUFS momentary-max at ≤ −2 dBTP, so **Config Volume alone sets the mix** (loudness_and_format.md).

| Action | What it should sound like | Layers (rec) | Preset (key params) | Length | Config (rec) | Sync |
|---|---|---|---|---|---|---|
| **Receive / pass** (forearms) | Dull thud: a forearm slap and a muted leather pop. No crack, little tail. | soft transient, body ~150 Hz, slap, small room | `receive` (pitch 150, hardness 0.35, decay 55 ms, room 0.4) | 390–440 ms | Vol 0.6; soft < 50 studs/s incoming, up to 0.75 on a hard incoming ball | contact frame (prediction) |
| **Dig** (hard incoming ≥ 90) | Heavier, lower thud with a short room tail | receive −3 st, +3 dB, longer body | `dig` (120 Hz, h 0.45, 70 ms, room 0.5) | 480–550 ms | Vol 0.75, −3 st | contact |
| **Set** (overhead, fingers) | Soft double tap: two fingertip pats ~24 ms apart, the second a hair higher, with a faint high tick. Quiet and clean. | 2 × soft impact (260 Hz, h 0.28) + 4.2 kHz tick at −18 dB | `set` (gap 24 ms) | 270–310 ms | Vol 0.45; tap +1 st, perfect +2 st | first tap on the contact; the 24 ms gap is inside the 45 ms lead window |
| **Spike** (contact) | Sharp crack plus a pop, then an air whoosh as the ball leaves. Brightest and loudest touch. | hard transient (h 0.92), body 175 Hz with a strong glide, heavy slap, room 0.6; a 3.4–5.2 kHz air whoosh at −13 dB from 6 ms | `spike`; own heavy hit: `--sub-db -6` | 380–430 ms | Vol 0.6 + 0.4p (→1.0); −2 st at p = 1; the opponent hears +2 dB (threat mix) | the hand's contact key. Today the sound leads the drawn hand by ~80 ms (repo); fix the animation, not the sound. |
| **Spike wind-up** (charging) | A rising whoosh that builds to the release; playback 0.9→1.2, volume 0.1→0.35 with charge (repo §3) | noise band 200 → 1400 Hz, peak at 92 % | `windup` (0.55 s) | ~450 ms | Vol 0.1–0.35 with charge | started at charge start; the peak is the release |
| **Pass-by** (incoming spike ≤ 6 studs) | A fast doppler swish | band 500 → 3200 → falling | `passby` (0.28 s, doppler 0.6) | ~265 ms | Vol 0.5 (opponent only) | the **peak** (~100 ms in) at the closest pass: start `PeakOffset` early |
| **Feint / tip** | A soft tap | `set` with one tap, or `impact --hardness 0.2 --pitch 240` | | | Vol 0.4, +1 st | contact |
| **Block** | Slap, slap: two hand slaps ~30 ms apart ("thup-thup"), below the spike in brightness. On a stuff, add a net rattle and a crowd "oh". | 2 × impact (135 Hz, h 0.66, slap 0.85); second −4 dB | `block` (gap 30 ms) | 385–410 ms | touch Vol 0.6; stuff 0.85 + `net` 0.4 + `crowd-swell` | first slap on contact |
| **Serve: toss** | A light upward whoosh, toss-height-short | band 250 → 1300 Hz, peak at 35 % | `serve-toss` | ~300 ms | Vol 0.3 | the toss release (R-035 toss echo, not a touch) |
| **Serve: hit** (float) | A clean, flat pop, +1 st over a receive; a jump serve = the spike layers × 0.8 | 190 Hz, h 0.72, short body | `serve-hit` (float); jump serve: `spike` at Vol × 0.8 | 330–380 ms | Vol 0.7. **Add `Serve` to `Feedback.Kinds`**: it's silent today. | contact |
| **Floor bounce** (ball) | A boomy gym-floor bounce with a longer room | 105 Hz, h 0.6, decay 85 ms, room 0.75 | `bounce` | 600–650 ms | existing `Bounce` speed scaling (MaxVolume 0.7) | the bounce frame |
| **Dive / pancake land** | A body thud plus a cloth scuff; the forearm pop at contact uses `receive` | 70 Hz thud + 0.9–6 kHz scuff at −10 dB | `dive-land` | 410–470 ms | Vol 0.5 | landing frame |
| **Net / tape** | A soft thump plus a mesh rattle (23 Hz AM noise) | 95 Hz thud + 1.5–7 kHz rattle at −12 dB | `net` | ~415 ms | Vol 0.5 (existing NetVolume) | net-hit frame |
| **Whistle** (referee) | A pea whistle: one short blast to serve, a long blast to end the rally, two for a fault | ~2.6 kHz tone (+2nd and 3rd harmonics), a ~32 Hz pea warble with FM ±3.5 %, breath noise | `whistle --pattern short/long/double` | 0.37 / 0.97 / 0.58 s | Effects group, non-positional, Vol 0.5 | the rule event |
| **Crowd bed** | A distant murmur loop in a gym; ducks under hits | 36 synthetic babble voices, distance low-pass, room tail, rumble; a seamless loop | `crowd-bed --dur 12` (`--stereo` for a non-positional bed) | 12 s loop | Crowd group Vol 0.25, ducked by Effects | always on in matches |
| **Crowd swell** | An "ooh / cheer" swell on a kill, a stuff or a long rally | the bed × 1.33 voices, excited, a 1.5 s swell envelope | `crowd-swell` | ~4 s | Crowd Vol 0.5 | the point event |
| **UI** | A tick (hover, select), a confirm (two-note rise), a pop (grade text) | 3.2 kHz tick 30 ms; 660 → 990 Hz pops | `ui-tick`, `ui-confirm`, `pop` | 30 / 190 / 90 ms | UI group Vol 0.5 | the UI event |

**Whistle numbers.** A referee whistle peaks around **2.3–2.9 kHz** (Lopes et al. [V]) with content mostly in 3–5 kHz (Jerome, BYU [V]). The pea's warble *rate and depth* aren't in any source we could read (Windytan shows FM in the 2nd and 3rd harmonics but gives no numbers): 32 Hz / ±3.5 % is UNVERIFIED, so tune it by ear. Real whistles reach ~103 dB SPL at 1 m [V Windytan], so keep the game whistle at a comfortable level, not a realistic one.

## 3. By viewer (repo research §3, (rec))

| Viewer | Contact sounds | Extra |
|---|---|---|
| Hitter | all layers, positional; the sub-thump non-positional (own heavy spike, jump serve) | none |
| Teammate | positional, no sub | none |
| Opponent | positional; the incoming spike crack +2 dB | pass-by whoosh when it passes ≤ 6 studs |
| Spectator | positional at the camera | crowd +3 dB |

## 4. Synthesis vs recording, per action (rec, from sourcing_and_licensing.md)

| Sound | Synth credible? | Notes |
|---|---|---|
| Whooshes (wind-up, pass-by, toss) | **Yes** | Filtered-noise sweeps are the standard method. A physical swing model was rated "as plausible as real recordings" (Moffat, Selfridge & Reiss [V]). |
| UI tick, pop, confirm | **Yes** | Synthetic by nature. |
| Whistle | **Mostly** | A tone plus FM plus breath reads as a whistle; a recorded pea whistle (CC0) is richer. |
| Receive, set, spike, block, bounce | **Placeholder-to-good** | Readable and tunable, but recorded hand-on-ball and gym-floor hits (CC0 or own Foley) usually sound more real. Classical procedural models are "lower quality compared to using real samples" (Serrano & Cartwright 2023 [V]). A/B them against recordings. |
| Crowd bed and swell | **Placeholder only** | Real walla can't be faked convincingly with this method; use CC0 or licensed crowd recordings for release. |

## 5. Sources

- Violet Recording, *How to Make Impact and Hit Sounds*: https://violetrecording.com/how-to-make-impact-sounds/
- Krotos, *Whoosh Sound Effects* (filter sweeps, pitch rise and fall, fades) [V]: https://sound.krotosaudio.com/?p=1555
- Prosser, *The power of pitch shifting* (Game Developer, 2017): https://gamedeveloper.com/audio/the-power-of-pitch-shifting
- Ball-to-hand contact in the volleyball spike (J Sports Sci Med 22(3), 2023): https://pmc.ncbi.nlm.nih.gov/articles/PMC10499142
- Lopes, Ribeiro & Carvalho, *Whistle Sound Recognition in a Noisy Environment*: https://core.ac.uk/download/55616618.pdf
- Jerome (BYU, 2012), *Hearing risk of referee whistles*: https://physics.byu.edu/docs/thesis/342
- Windytan, *Pea whistle steganography*: https://www.windytan.com/2015/10/pea-whistle-steganography.html
- Moffat, Selfridge & Reiss, *Sound Effect Synthesis* (2018): https://core.ac.uk/download/237088185.pdf
- Serrano & Cartwright (2023), arXiv 2303.02396: https://arxiv.org/pdf/2303.02396
- Repo: `docs/research/library/GAMEFEEL_CAMERA_AUDIO_HAPTICS.md` §1, §3, §6 (Killer Instinct, Mortal Kombat 1, Overwatch threat mix, ITU sync)
