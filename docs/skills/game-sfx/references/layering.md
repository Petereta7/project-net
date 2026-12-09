# Layering: how a hit is built, rendered and judged

Read this before writing a recipe for `render_sfx.py`, and when `check_sfx.py` prints a craft WARN.

Tags: [M] measured with these scripts on the files named; [V] read in the source; [V2] secondary; (rec) our
recommendation; [B] a rule taken from a bought SFX skill's notes (its author's review sessions). We reimplemented
the ideas in our own code; none of its scripts or audio is in this repo. A [B] rule is practice, not proof.

## 1. The roles

One sound is three to five layers. Each layer has **one job** (rec; the layering standard is in
`volleyball_recipes.md` §1 with its sources).

| Role | Job | Band | Timing (`at`, ms from the hit) | Typical gain |
|---|---|---|---|---|
| `attack` | the contact itself: a dry, bright crack. **One layer owns it.** | above 1.5 kHz | 0, `anchor: onset`, never jittered | 0 to −6 dB |
| `body` | the material: leather, skin, the pitched thump | 150 Hz to 3 kHz | **+10 to +25**, `anchor: onset` | 0 to −3 dB |
| `sub` | weight for the hitter's own heavy hits; mono `sub` bus, low-passed, no drive | under 140 Hz | **+5 to +10** | −6 to −10 dB |
| `sweetener` | motion or character: air, a short whoosh, a net rattle | above 1.5 kHz | `anchor: start` or `peak` | −12 to −16 dB |
| `tail` | the room: a short, bright gym reflection | above 300 Hz | +20 to +40, faded in | −18 to −24 dB |

Rules:
1. **One attack.** Two sharp layers a few ms apart make a flam. Sharpen (`transient`) only the attack layer [B].
2. **Stagger, don't stack.** Body 20–25 ms and sub about 10 ms after the attack let the ear hear the crack first [B].
   For a volleyball contact (shorter than a punch) we start at body +12, sub +8 (rec) and let the human pick.
3. **Place by the measured onset.** A recording's attack is rarely at the file start, so `anchor: onset` puts the
   layer's measured attack on `at`. The self-test's sample has 37 ms of lead: with `anchor: start` the hit lands
   37 ms late; with `anchor: onset` it lands within 1.5 ms [M selftest_sfx.py]. Use `anchor: peak` for whooshes.
4. **No low-pass on the attack.** A tail may darken; the contact keeps its highs. "Low-pass + reverb = underwater" [B].
5. **A sine is not a body.** A bare decaying sine reads as a blip. Put it under a noisy or recorded body, or keep
   it as the `sub` layer only [B]. The `pure-tone` check measures this.
6. **Heavier is never higher.** A harder tier gets more level, more low end, a longer body and a slightly lower
   pitch (fractions of a semitone to −3 st). Stepping the pitch **up** with power reads as a toy scale [B].
7. **Keep the transient.** Impacts are not limited (`master.limit: false`). To reach −18 LUFS, thicken the body
   or round the peak with a gentle master `drive`; don't push a limiter.
8. **Dry contact, small room.** No reverb on the attack or the sub; one short bright tail at most.
9. **Variations differ in more than gain.** Jitter layer timing (±3 ms, attack locked), gain (±1 dB) and pitch
   (±0.4 st), and reseed the synth layers. The `variation` check measures it.

## 2. The recipe (render_sfx.py)

`python3 scripts/render_sfx.py --example` prints a working five-layer spike. Times are **ms from the hit**; a
negative `at` is a lead-in, and it becomes the file's pre-roll (§5). The script's `--help` lists every key.

Chain ops and when to use them:

| Op | Use | Note |
|---|---|---|
| `highpass` / `lowpass` | keep a layer in its band | never a low-pass on the attack |
| `shelf` (low / high), `peak` | tilt or one bell, RBJ biquads | cut what competes; don't boost everything |
| `transient` | `attack_db` on the rise, `sustain_db` on the decay | attack layer only |
| `drive` | tanh saturation, `mix` < 1 = parallel | adds harmonics, lowers the crest; peak stays where it was |
| `bass_harmonics` | harmonics of what lies under `below_hz` | **phone weight**: a bare 110 Hz thump reads −29 dB on the `phone` line; with `db: -6` it reads −9 dB, with `db: 0` −5 dB [M] |
| `envelope`, `fade`, `trim`, `pitch`, `gain` | shape, cut, tape-style pitch | pitch changes length, like `PlaybackSpeed` |

Each layer is peak-normalised after its chain, then `gain_db` applies, so gains are relative between layers
(`"normalize": false` turns that off). Buses: `main` and `sub` (the output is mono; `sub` is a processing bus:
low-pass it, never drive it). The master trims, fades (1 ms / 15 ms), and normalises to **our** targets.

Determinism: the same recipe and seed give byte-identical WAV and OGG [M selftest_sfx.py]. `--variations N` writes
`_v01` (as written) to `_vNN` (jittered). `--stems` writes each layer and bus. Every take gets a
`<name>.render.json` with its measures, its layers' final timing and gain, `pre_roll_ms` and the recipe's hash.

## 3. The craft checks (check_sfx.py)

All are **WARN**, never FAIL: they can't hear. A WARN means "look at that layer, then fix it or say why it is
right". A PASS means none of these known flaws was measured, not that the sound is good.

| Line | Warns when | Why | Fix |
|---|---|---|---|
| `phone` | a contact hit loses more than **6 dB** to a 300 Hz high-pass | Phone speakers give little below ~300 Hz (rec; device-dependent, UNVERIFIED per model). Most Roblox play is on phones. | an attack layer above 1.5 kHz; `bass_harmonics`; a body pitched higher |
| `attack` | the envelope above 1.5 kHz needs more than **15 ms** to climb 10 dB | 15 ms [B]: accepted hits measured 0.7–11.4 ms, 30–60 ms fade-ins 19–35 ms. Ours: a 45 ms fade-in reads 23 ms; the pass-1 hits read 0.3–2.6 ms [M]. | one dry attack layer; check fades and low-passes |
| `crest` | peak minus the RMS of the first 100 ms is outside **7–14 dB** | under ~7 the hit is a flat wall, above ~14 it is a click with no body that also sits under −18 LUFS [B, fitted on gunshots; a first setting for ball hits] | low: drive less, add an attack. High: thicken the body |
| `hit-rise` | the 30 ms after the hit are less than **4 dB** above the 50 ms before | a hit must jump out of its wind-up [B] | dip the lead-in just before the hit |
| `pure-tone` | more than **80 %** of the energy lies within 1/3 octave of one partial | a bare sine as the body | layer noise or a recording over it |
| `neighbours` | two hits inside one file match above **0.98** (log-mel likeness) | the same hit twice reads as a machine [B] | change pitch, level or source of the second |
| GROUP `variation` | two takes of one sound match above **0.995** | accepted real variations reached 0.987 [B] | raise the recipe's `variation`, reseed |
| GROUP `tiers` | a heavier tier's body pitch is more than half a semitone **higher** | rule 6 | lower the heavy tier's pitch |

Roles decide which lines a file gets: `hit` (all), `sub` (a sub layer: crest and rise only), `other` (whistle, UI,
crowd, whoosh, sweetener: none; they are tonal, slow or quiet on purpose). `--manifest` reads the role from the
manifest (`contact` = hit), `--role` forces it, otherwise the file name decides.

Blind spots (rec):
- The crest limits come from another genre; 60 Kenney CC0 impact files measure 11–20 dB (5th–95th
  percentile, median 17) [M], so a recorded hit above 14 is a prompt to listen, not a defect.
- `pure-tone` can't tell a recorded pure tone from a synth.
- `phone` is one filter, not a phone: the human's phone decides.
- `neighbours` only sees hits at least 15 ms apart.

What the pass-1 placeholders measure (Dec 9 2026, `docs/art/sfx`, 77 files, all still PASS the hard rules) [M]:
- `phone`: 42 of 48 contact hits WARN (median −11.2 dB, worst −15.7 dB: bounce).
- `pure-tone`: 41 of 48 WARN (median 90 % in one partial: the synth body is a sine).
- `crest`: 6 WARN low (bounce ×4, one dig, one receive: 5.7–7.0 dB, a sine with no crack).
- `attack`, `hit-rise`, `neighbours`, `variation` (likeness 0.976–0.990), `tiers` (receive 152 / 138 / 119 Hz,
  spike 186 / 170 Hz, block 138 / 141 Hz): no WARN.

## 4. A/B and the spectrogram

- `render_sfx.py R.json --out OUT --ab --reel` writes `_A` (**punchier**: attack +2 dB, body −1 dB) and `_B`
  (**bigger**: body +1.5 dB, sub +1.5 dB), then `make_reel.py --ab` builds the level-matched A B A B A B reel and
  prints the HUMAN.md wording. One named difference per option (`listening_tests.md`).
- `compare_spectrogram.py ours.wav reference.wav --out cmp.png` draws both spectrograms on one dB scale with the
  onsets aligned, plus both long-term spectra, and prints the craft measures side by side. The reference is a
  file we may hold (CC0, our own); it is looked at, never sampled. Never claim to match a reference you can't open.

## 5. Wind-ups: a fixed hit time

A sound with a lead-in (a whoosh into the hit) must start **before** the contact frame. The recipe knows the hit
time exactly; `render_sfx.py` writes it as `pre_roll_ms`, and `roblox_delivery.py preroll` prints the Config
`PreRoll` and the scheduling rule. Don't find the hit by "the loudest event": in the self-test's wind-up the
loudest 5 ms is the whoosh's crest, 43 ms before the contact [M]. Check such a file with
`check_sfx.py --profile whoosh --max-lead-ms 1000 --hit-ms <pre_roll_ms>`.

## 6. Sources

- Layer roles and why impacts are layered: `volleyball_recipes.md` §1 and §5.
- [B] The bought skill's reference notes (stagger, one attack, sine-as-body, tier pitch, the 15 ms / 0.98 / 0.995
  / 4 dB limits and the evidence behind them), read Dec 2026. Private; not in the repo.
- RBJ Audio EQ Cookbook (the shelf and peak biquads): https://www.w3.org/TR/audio-eq-cookbook/
- Missing fundamental / psychoacoustic bass (why `bass_harmonics` works): https://en.wikipedia.org/wiki/Missing_fundamental [V2]
- ITU-R BT.1359 (audio more than 45 ms early or 125 ms late is detectable) [V2]: see `loudness_and_format.md` §4.
- Our measurements: `scripts/selftest_sfx.py` and `check_sfx.py --manifest docs/art/sfx/manifest.json`.
