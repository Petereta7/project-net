# R3: Defense and athletic movement

Nothing here is verified in Studio. Everything is **visual only** unless tagged **GAMEPLAY**, which is the human's call. Queued work isn't repeated: T-181 (landings, `BlockReady` pitch −8), T-182 (acceleration lean), T-183 (Block roll 18, DiveContact `RightHip` −25), T-172 (the idle breath comes from the legs).

Inputs:
- Config `Poses`, `OneShots`, `DivePhases`, `DiveLags`, `IdleBreath` and `Breath`;
- BodyAnimator's hold selection (lines 760–830) and its sprint lean (lines 1512–1529);
- `PoseMath.diveKeys`;
- captures t162-2 (block), t106 (dive) and t172 (idle).

## 1. Reference ideals

**Block**
- **Ready:** knees bent, on the balls of the feet, elbows close together. The hands "shoot straight up", because wide hands leave holes ([AoCV][aoc]).
- **Reach:** "Better to be over the net than high above the net" ([USAV][usav]). Abs tight; the hands "press over the net", "wide open and slightly turned" toward the middle ([VC block][vcb]).
- **Hold:** keep the hands across until gravity takes you ([USAV][usav]).
- **Swing vs traditional** ([Ficklin 2014][fic]; [Neves 2011][nev]): the swing has the best jump.

  | | jump | block duration | penetration |
  |---|---|---|---|
  | swing | 0.38 m | 0.46 s | 36.5 cm |
  | traditional | 0.32 m | 0.40 s | 33.2 cm |

- **Crossover footwork:** ≈ 0.7–0.9 s per step phase and ≈ 1.0 s of flight ([Hernández-Hernández 2020][hh]).
- **Landing:** on both feet, arms tucked ([VC block][vcb]). It loads 2.8 BW, against 3.7 BW for a spike landing ([Garcia 2022][gar]).

**Pancake**
- Push off the front leg from very low.
- The reach hand "slides wide open on the floor"; the other "presses backward" to absorb.
- Slide on the chest, chin up.
- Get up "using both hands" ([VC pancake][vcp]).
- Our §10.7c clip table is the angle truth.

**Idle**
- Neither statue nor forced. Keep fidgets for "idle variants used sporadically" ([Maine, GamesRadar][gr]).
- Vary across 3–6 loops, and let motion travel up from the hips. Never repeat a fidget unchanged ([Kendall, AnimSchool][as]).

**Sprint**
- The trunk tilts forward while accelerating and straightens at top speed ([Wikipedia][spr]).
- Blending phase-syncs the cycles, then IK fixes the feet ([Johansen][rj]).

**Stylized dive or block (technique only)**
1. A readable anticipation drawing.
2. A 1–2-frame [smear][smear] through the launch.
3. The **extreme held** at full stretch, eyes on the ball.
4. An impact accent at contact ([80.lv][imp]).
5. A [moving hold][mh] instead of a freeze.
6. Overlap in the follow-through.

## 2. Block

Timing at 30 fps, charged standing block:

| one-shot | timing | frames |
|---|---|---|
| BlockTakeoff | 0 → 0.10 s smear, held to 0.15, blend to 0.35 | 3 + 1.5 + 6 |
| BlockPress | 0.06 s in, hit-stop 0.05 s, 0.10 s back | 2 + 1.5 + 3 |
| BlockLanding | absorb by 0.08, back by 0.35 | 2.4 + 8 |

Air time is ≈ 0.93 s (28 frames), about 2× real. That works as anime hang time, but the `Block` hold is **one frozen pose for about 20 frames**. On a charged jump the `Dip` (arms back) → `BlockTakeoff` sequence is already a swing block, and a tap block is traditional; keep both, so weight-note item 9 isn't needed.

| pose | current | problem | change (TUNE) |
|---|---|---|---|
| **Block** | Root −3, Waist −5, Shoulders 163 / roll 8 / yaw −10, Wrists 15, Hips roll 11, Knees −5 | The arms sit ≈ 25° forward of vertical: the reference with no exaggeration. t162 shows a straight pillar with no line of action. | **Root pitch −9:** arms ≈ 33° over the net (+30 %), Root first. **Hips pitch +12, Knees −12:** a pike, so hands, hips and feet make one C-curve. **Wrists 20:** the seal (+33 %). Roll 18 is T-183. |
| **Block moving hold** | static | It freezes, then snaps into the landing tuck. | Additive `BlockFall` (Shoulders −12, Elbows +15, Root +4), weighted by vy < 0 like `flightPose`. Small code. |
| **BlockPress** | Shoulders −10, Wrists +10, Duration 0.16 | In t162, f-1 and f0 look identical, so the press is invisible. | **Shoulders −14, Wrists +14, Waist −4, Root −3** (+40 %). **Duration 0.22**, keys 0 / 0.06 / 0.12 (recoil = −0.25 × press) / 0.22. |
| **BlockReady** | Shoulders 75 / roll 10, Elbows 90, Wrists −30 | From behind, the hands hide behind the torso. The arms fade out by 8 studs/s (`ReadyMaxSpeed`), so a blocker sliding along the net at 16 **loses the "will block" tell**. | Shoulders **85**, Elbows **80**, roll **14** (+10 %, the elbows show from behind). New **`Anim.BlockReadyArmFloor = 0.6`** inside `MaxNetDistance` (BodyAnimator line 818). |
| **BlockLanding** | = Landing (55 / −55, Root −0.5) | The feet sink 0.22. | T-181 (70 / −75 plus `LandScale` by vy, which makes the block landing lighter). Nothing new. |
| **Lean** (A/D 25°, instant) | a rigid tilted pillar | No shape. | Additive `BlockLeanReach`: the leading arm's roll +10, the trailing hip's roll +10 (a star). The hitbox is unchanged. The instant snap **is the hitbox**: GAMEPLAY, leave it. |

**Lateral footwork:** we have only the shuffle (T-053). Above 8 studs/s the Animate run plays. A crossover pose needs the body square to the net, and whether AutoRotate turns it is **unverified**. Check in Studio first.

**Capture:** a side 60 fps strip from take-off to landing, plus handbook 08's own-camera and far-opponent views.

Pass:
- the arms are ≥ 30° forward at the apex;
- the hand moves ≥ 0.3 stud from f-1 to f0 of the press;
- the arms are lower at f+20 than at the apex;
- `BlockReady` at 16 studs/s keeps the hands ≥ shoulder height.

## 3. Dive / pancake

The live rig is inside §10.7c tolerance (t106). Trunk = Root + Waist: −105.5 at Contact against a −100 target. What's missing is exaggeration, a held extreme, and recovery timing that reads.

**Today, at 30 fps:**

| key | Lunge | PushOff | KickRise | Contact | Land | Slide | KickPeak | SlideEnd | HandsUnder | Push | Ready |
|---|---|---|---|---|---|---|---|---|---|---|---|
| frame | 3 | 5.1 | 6.3 | 7.5 | 9.6 | 11.7 | 13.5 | 25.5 | 27.9 | 30.9 | 34.5 |

- PushOff → Contact is a smear, which is fine. But **Contact is never held**: it's a spline pass-through, and T-169's 15 Hz stepping can skip it.
- Then comes **12 frames of drift and a 9-frame get-up**, so "can act again" arrives with no warning.
- **`DiveLags` (8–16 ms) are only 0.25–0.5 frame**, and they're capped at a third of 40–70 ms segments, so they make no visible overlap. Overlap must be keyed.

**Retime (visual; Duration 0.35 and Recovery 0.8 unchanged):**

| phase | today | change |
|---|---|---|
| PushOff | 0.17 | 0.16 |
| KickRise | 0.21 | 0.20 |
| Contact | 0.25 | 0.25 |
| ContactHold | — | **new, +0.05**: a repeat `DiveContact` key, reach +3° (a moving hold) |
| Land | 0.32 | 0.34 |
| Slide | 0.39 | 0.40 |
| KickPeak | 0.45 | 0.47 |
| RecoverTime | 0.3 | **0.4** |
| HandsUnder | 0.08 | **0.10** |
| Push | 0.18 | **0.24** |

- ContactHold is a new key in `PoseMath.diveKeys`.
- The get-up becomes 12 frames: 3 to lift the chest, 4 to push, 5 to Ready.
- Update the DiveAngles rows.
- Add **`Dive` to `HitStop.Shots`** on a real dig touch, with a dive `contactAt` (small code).

**Poses (TUNE; refit Root Y with `tools/dive_pancake_fit`):**

| pose | current | change | why |
|---|---|---|---|
| DiveContact | RightShoulder 161, RightKnee −22 | **175**, **−10** | The reach is 11° short of the reference's 172. The stretch rule wants a straight line from fingertip to toe. The knee sits at the ±12 edge, so check DiveAngles. |
| DiveKickRise | RightKnee −14 | **−6** | §10.7c says "still straight"; the knee folds at Land (−30) as overlap. |
| DiveLunge | Root −73, Neck 46 | keep | It's the anticipation drawing, ≈ 3 frames. |
| Recovery | lags capped | optional `Anim.DiveRecoverLags = { Neck 0.04, Shoulders 0.03, Elbows 0.05 }` | The push-up should read as an effort chain (code). |

From behind, the cues are the kicked sole (T-183), the support arm (roll 45) and the reach past the head: 3 limbs clear. A shoulder roll suits lateral digs, but ours always dives along the movement, so it's an idea only.

**GAMEPLAY, not proposed:**
- 21 studs in 0.35 s;
- the 0.8 s recovery;
- `HitWindowAfter`.

The box is live for the whole dive, so the visual keys are free.

**Capture:** the t106 harness at the new times, plus f+0…f+3 after Contact. Pass:
- Contact spans ≥ 2 drawn frames;
- in the own view, the hand is past the head and the sole is above the body line;
- the chest lifts ≥ 0.1 s before Ready.

## 4. Idle and the idle breath

**Current:**
- `Idle`: Root Y −0.024, Hips roll 9.5.
- `IdleBreath`: 0.75 Hz (Tired 1.1), Inhale 0.4, WaistLift 2, LegRise 0.2 (≈ 55° of knee at the bottom), ArmFlare 12, ArmLag 0.18.

This is the human's spec, so the amplitudes stay. From the side (t172-idle-side-bottom) it reads as a squat-bounce. From the gameplay camera the knees are hidden and only the head rise reads, as in the clip.

The gap is **variety**. Idle plays only when no ball is live (line 823 comes after the `ballLive` Ready branch), so **fidgets can't mask a competitive tell**.

**Proposal (ask the human; the spec is symmetric):** `Anim.IdleFidget = { Every = {3, 6} breaths, Blend = 0.4 }`, one variant at random per character:
- (a) contrapposto: Root roll 3, the free knee −8;
- (b) neck yaw ±25;
- (c) a shrug of 0.1, then a drop.

Each holds for one breath and exits on input or when the ball goes live.

**Capture:** 20 s of idle, from behind and from the side. Pass:
- no repeated variant back to back;
- Ready takes over within BlendIn.

## 5. Sprint and locomotion blending

**Current:**
- `Sprint` (additive): Waist −10, Neck +8, × `sprintWeight` (16 → 24.4 studs/s) × (1 − runAmp).
- `RunCycle` = 0, so the game plays Animate's run.
- The walk track plays alone only below 6.4 studs/s, so at WalkSpeed 16 the run is effectively always on.

**Problems:**
1. The lean bends at the waist; rule 5 says Root first.
2. `sprintW` uses **raw velocity** (line 1194). The Humanoid changes speed almost instantly, so the lean probably pops in 1–2 frames on Shift, on landing (it's 0 in the air) and after a dive. Unverified.
3. A plant or cut has no shape.

**Changes:**
- `Sprint` = **Root pitch −4, Waist −8, Neck +10** (+20 %, head level).
- `sprintW` passes through `PoseMath.settle` over `Anim.BlendIn`.
- Cuts: add a turn-rate term to **T-182**'s filter (a bank, plus 0.15 s of outside hip roll +12) rather than a new task.

**Capture:** a side 60 fps strip of walk → Shift → release → jump → land. Pass:
- the lean reaches 90 % over ≥ 4 frames;
- no joint jumps more than 3° in one frame.

## 6. Recharge

**Current:**
- Root −20, Waist −30, Neck −10, Shoulders 28 / roll −34, Elbows 21, Hips 50, Knees −25.
- `Breath`: a fixed 0.7 Hz, WaistLift 4.5, Shrug 0.08.

The pose reads from far, but nothing shows how near full the player is.

**Changes:**
- Neck **−16** (face 66° down, inside §6).
- WaistLift **5.5**, Shrug **0.10** (+20 %).
- New **`Breath.FullRate = 0.45`**: the rate slows from 0.7 to 0.45 Hz as stamina fills, a tell. Whether remote stamina is readable is unverified; if not, fall back to time in the hold.
- A `RechargeDrop` entry one-shot: 0.2 s with a Root Y −0.06 overshoot.

**Capture:** re-run the T-055 palms-on-thighs check at 12 breath points; a 15 s strip should show the rate slowing.

## 7. Transitions

| from → to | today | proposal |
|---|---|---|
| Block → BlockLanding | a frozen pose snaps to the tuck | BlockFall retracts the arms early |
| KickPeak → get-up | 12 frames of drift + 9 of get-up | 9 + 12 |
| get-up → Ready | a linear arrival | T-163 inertialization plus a 0.05 Root dip |
| walk ↔ sprint | the lean pops | settled `sprintW` |
| → Recharge | a 0.12 s blend | `RechargeDrop` |

[fic]: https://www.jssm.org/jssm-13-78.xml-Fulltext
[nev]: https://www.jssm.org/jssm-10-452.xml-abst
[hh]: https://mdpi.com/2073-8994/12/6/1027
[gar]: https://pmc.ncbi.nlm.nih.gov/articles/PMC9188216
[usav]: https://usavolleyball.org/resource/five-ways-to-more-blocking-success/
[vcb]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./ADV_DEV/EN/Blocking_2-Player_for_e_module_skill_description.pdf
[vcp]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Diving_-_Pancake_for_e_module_skill_description_copy.pdf
[aoc]: https://www.theartofcoachingvolleyball.com/blocking-hand-position/
[gr]: https://gamesradar.com/deceptively-complex-art-doing-nothing-standing-around
[as]: https://blog.animschool.edu/tag/idle-loop
[mh]: https://subscription.packtpub.com/book/all_products/9781849513203/9/ch09lvl1sec57/hold,-but-not-still:-using-moving-holds
[imp]: https://80.lv/articles/learn-how-to-add-accents-to-your-animations-with-impact-frames
[smear]: https://en.wikipedia.org/wiki/Smear_frame
[spr]: https://en.wikipedia.org/wiki/Biomechanics_of_sprint_running
[rj]: https://blog.runevision.com/search/label/locomotion
