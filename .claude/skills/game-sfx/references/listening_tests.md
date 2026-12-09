# Testing by ear: what the human judges and how to ask

Machines check format, level, timing and clicks (check_sfx.py). Only a person can judge whether a
sound *reads* as the action, feels powerful, and is pleasant on the 500th hearing. Ask the human
only for that, and make each question cheap to answer.

## What the human must judge (and the machine can't)

1. **Identity:** does it sound like a receive, set, spike or block? Can you tell them apart with your eyes closed?
2. **Hierarchy:** spike > block > serve > dig > receive > set in punch, with the power tiers audible (soft vs full spike).
3. **Fatigue:** after 2 minutes of a rally loop, is any sound annoying or too samey? Are 4 takes plus ±0.5 st enough?
4. **Sync feel:** in Studio, does the sound land on the hand? Numbers help (≤ 1 frame) but the ear decides; the repo already knows the spike sound leads the hand by ~80 ms.
5. **Mix:** does the crowd duck enough under hits? Is the whistle too piercing? Does UI sit under gameplay?
6. **Devices:** a phone speaker (no bass: does the hit survive?) and headphones (is anything harsh at 2–5 kHz?).
7. **Originality:** nothing reminds him of SPIKED's actual sound files.

## How to present options (protocol, rec)

- **Level-match every A/B.** Listeners judge the louder option "better" even when the difference is very slight; match levels "as exactly as possible" (Sweetwater [V]).
  - `make_reel.py --ab` normalises each option to the same momentary-max before comparing.
  - `render_sfx.py RECIPE --ab --reel` makes the two standard options from one recipe and the reel in one step:
    **A = punchier** (attack +2 dB, body −1 dB), **B = bigger** (body and sub +1.5 dB). It prints the HUMAN.md wording.
    Because the reel is level-matched, the human hears the balance change, not a level change.
- **Two options, three at most,** that differ in **one** named parameter (e.g. spike hardness 0.92 vs 0.75). Name the difference in the cue sheet, not the "better" one.
- **Alternate A B A B** (`--repeat 3`) with a soft marker tick. Short gaps (0.7 s) so memory holds.
- **Context beats isolation:** the final pick happens in-game (Studio playtest), because hits must be auditioned "in context with the full mix, not in isolation" (Violet [V]). The reel is the shortlist step.
- **Default answer:** each question proposes one; if there's no answer in 3 days, the default stands (HUMAN.md D1 habit).
- **Deliver:** the reel `.ogg` (small; plays anywhere) plus the cue `.txt`, linked from `coord/HUMAN.md`. One line per decision.

## HUMAN.md entry template

```
- [ ] (T-xxx / Coder) **Spike sound: A or B?** Listen: `<path>/ab_spike.ogg` (11 s, A B A B A B, level-matched).
  A = harder crack (hardness 0.92), B = softer (0.75). Same everything else. Default: A.
  Also: does the crack land on the hand in Studio? (yes / early / late)
```

## Shortlist reel (what we hand over)

`make_reel.py --section Receive receive_v*.wav --section Set ... --section Spike ... --section Block ...`
plays the 4 takes of each action at shipping level. The human answers per section: keep, or "too
X". Write the answers back as parameter changes, regenerate, re-run check_sfx.py, then build a new reel.

## Sources

- Sweetwater, *Comparing apples to apples* (level matching): https://www.sweetwater.com/insync/comparing-apples-apples/
- Violet Recording (audition in context): https://violetrecording.com/how-to-make-impact-sounds/
- Repo: `coord/HUMAN.md` (the decision format), `docs/research/library/GAMEFEEL_CAMERA_AUDIO_HAPTICS.md` §7 (what the human tunes)
