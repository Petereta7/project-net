# Technique audit: set and block

One of three move-group reports for `technique-audit/PROMPT.md`. It covers the overhand set (front, back, jump),
the set's footwork and facing, and the block (ready, footwork along the net, take-off, hands and arms, press, soft
block, landing). The attack and serves, and stance / movement / landing, are in the other two reports.

It builds on `ANIM_BALL_CONTROL.md` ("R3-BC"), `ANIM_DEFENSE_ATHLETIC.md` ("R3-DA") and
`docs/ANIMATION_RESEARCH.md` §2, §4, §8, §10.3, §10.6 and does not repeat them. Where this report disagrees with
them, it says so and says why.

**How to read it**
- Bracketed codes such as `[RW]` are reference links; every URL is in the sources table (§12) with its grade.
- **Grades.** **A**: federation, peer-reviewed, or an elite coach or player in their own words. **B**: an
  established coaching site, or an elite coach paraphrased by an editor. **C**: general sites.
- **[I]** marks my own inference or geometry. Everything under "ours" that is a measurement comes from an offline FK
  (§1); nothing here was checked in Studio.
- **Verdicts:** *matches*, *differs*, *can't tell* (needs a Studio capture).
- **Priority** is visibility: **P1** = wrong from the gameplay camera (behind and above the player) or, for the
  block, from across the net; **P2** = wrong from the side, a teammate's view or a replay; **P3** = detail.
- Pose values are written `S(pitch, roll, yaw)` for both shoulders and `E` for both elbows, in the Config sheet
  convention (`src/shared/PoseMath.luau:911`, limits at `:86-88`).
- Repo state read: `d4cfc4c`.

**Standing constraints.** Everything proposed is cosmetic: the real ball, the hitboxes, the touch time, the jump
and the root never change (human, 3:15 PM Dec 5). Where real timing differs from gameplay timing, gameplay wins and
the pose is fitted in; each such place is marked **(gameplay wins)**.

---

## 0. Key findings

1. **The set never makes a window.** In `SetReady` the hands are 3.80 studs apart, 0.68 below and 0.52 *behind*
   the head centre, with the elbows folded to 70°: a "hands behind the ears" pose. In `SetExtend` / `SetFollow`
   they are 4.13–4.28 apart: a "Y". Real setters hold "the shape of the ball" in front of the face above the
   eyebrows `[BEAL]`, with the elbow at about 121° before contact, 140° at contact and 160° at release `[RHG]`
   `[RW]`. Our ball is 1.875 studs wide, so ball-shaped hands are about 2.0–2.4 apart.
2. **The block has a ball-sized hole in it.** `Block` holds the hands 3.38 apart; the clear gap between them is
   2.38 studs and the ball is 1.875. The queued T-183 row (`Shoulders.roll` 18) widens it to 3.89. Real blockers
   start with "the elbows … close together" and "the hands shoot straight up", because wide hands "create holes"
   `[AOC-hand]`.
3. **The block goes up, not over.** The arm line is 21° forward of vertical and the hands are 0.68 studs ahead of
   the root. From `BlockReady` the hands travel up and *backward* (1.38 → 0.40 ahead of the root), then forward
   again into the hold: the "double hand move" coaches name as the fault `[GMS-blk]` `[AOC-path]`. From a charged
   jump the straight arms windmill 1.9 studs out in front in 0.07 s.
4. **Contact poses arrive after the ball has gone.** The `Set` one-shot starts on the touch and reaches
   `SetExtend` 0.12 s later; a real set's whole contact lasts 0.06–0.09 s, and the legs are already 80 % extended
   at first touch `[RHG]` `[RW]`. `BlockPress` peaks 0.06 s after the touch and then *retreats*; a real block is
   pressed before contact, still at contact ("never slap at it" `[BOWN]`) and held "until gravity pulls you back
   down" `[USAV5]`.
5. **A jump set is a seated crouch in the air.** The airborne set plays the grounded `SetReady` (hips 35/45°
   flexed, knees 125/120°, Root 0.35 down). Real: "straight back", hands high, legs "bend back naturally"
   `[VC-C]`.
6. **There is no blocking footwork.** Above 8 studs/s along the net the forward run cycle plays and the
   `BlockReady` arms fade to nothing. Real blockers slide for short moves and cross over for long ones, then square
   to the net at take-off `[LOB]` `[GMS-blk]`.
7. What already matches: the set's right-foot-forward stagger, the body squared to the set's direction (ShiftLock),
   trunk lean, the back set's 15° arch and its arm line, eyes on the ball, the block's straight body and tight
   legs, the two-foot landing with the arms tucked in front.

The ranked list is §9; the Config-ready numbers are §8.

---

## 1. The rig, the ball and the scale: what bounds every fix

**FK used.** `scratchpad/rig.py` (an earlier agent's Python port of `PoseMath.toCFrame` and `ArmReach`), extended
with the head and legs from `tests/RigFK.luau:53-88` (T062). Validation: it reproduces R3-BC §2's own Luau
measurements exactly. `SetReady`: hands 0.68 below, 0.52 behind the head centre, 3.80 apart. `SetExtend`: 4.13
apart, 0.48 above. Old `Stance` 2.53 apart, current `Stance` 1.14. The rotation order `Rx(pitch)·Rz(roll)·Ry(yaw)`
and the side signs were checked against `PoseMath.luau:729-754`.

| fact (T062 rig, standing) | value | consequence |
|---|---|---|
| Shoulder joints | 2.0 apart; each arm's centre line hangs 0.5 outside its joint, so the arms are **3.0 apart** at roll 0 | Hands meet a 2.0–2.4 spacing only with roll −5…−15 (straight arm) or internal rotation of a bent arm. §8 allows roll down to −40. |
| Arm, joint → hand centre | 1.61 | — |
| Head | 1.20 cube; top 1.42 above the shoulder joints | A straight-up arm puts the hand centre only **0.19 above the head top** (5.37 vs 5.19). "Hands above the forehead" with bent elbows is not reachable: the best is hands at head-top height **in front of the face**. |
| Ball | 1.875 = 0.37 of the body height, 1.56 head widths | Ridgway's 33–34 cm ball-to-forehead distance `[RW]` `[RHG]` can't be mapped: at arm's reach the ball still overlaps the head box [I]. The silhouette is matched, not the distance. |
| Net and jump | net 10.4 (`Config.luau:3351`) = 2.04 body heights; the root rises 7 (tap) to 13 (full) studs (`:187-188`) | At the apex of even a tap jump the fingertips are 1.96 above the tape and the net top is at the blocker's waist [I]. Real: net 2.24 m for 1.85 m players `[FICK]`, and "Men – Elbow over the net" `[FIVB]` p.112. Height can't be matched; **arm line, spacing, shape and timing** can. |
| Hand part | 1 × 0.3 × 1 slab; the wrist has pitch and roll only, no twist (`PoseMath.luau:88`) | Palm direction can't be set with a bent elbow, and on a blocky avatar it can't be seen. Hand rows are P3 and "can't tell" for mesh-hand avatars. |
| Captures | `t161-1` (set, arm-reach on), `t162-2` (block, side strip), `t181` (block landing), `t143/t155/t156` (set, hitboxes on, distant) | Only t161-1 and t162-2 show the pose. No capture exists from across the net or from the gameplay camera for either move. |

---

## 2. Overhand set (front, standing)

### 2.1 Real technique in brief

- **Hands.** "Your hands must be in the shape of the ball", shaped "consistently before contact"; the contact
  point is "in front of the face above the eyebrows", released "from your midline" `[BEAL]`. Thumbs and index
  fingers form "a triangle called the 'window'", the fingers "curved in the shape of the ball", contact "slightly
  in front of the head" `[VI-set]`. Thumbs "pointed back at your forehead" `[HK]`. "Hold the elbows wide for
  leverage" `[AOC-kohan]`. Hands "strong, simple and open", taken "on your midline" `[GMS-set]`.
- **Measured (Division I women, 200 fps).** Elbow 121–124° at the lowest point, 140–141° at first contact,
  161–163° at release; knee 141–145° → 163–164° → 170–171°; trunk 80° from horizontal at contact; contact time
  0.06 s; the ball 33.0 cm from the forehead at 55° at first contact `[RHG]` (high outside set). A second sample:
  elbow 141.6° → 159.6°, knee 138.3° → 150.5°, trunk 92.3° → 90.6°, wrist 126.4° → 137.9°, contact 0.072 s
  (absorption 0.024 s, propulsion 0.049 s), projection angle 62.0° `[RW]`. Neither paper defines its angles; I read
  elbow, knee and wrist as included angles and trunk as from the horizontal [I].
- **Wrists.** "The wrists are bent backwards and elbows are bent" as the ball is stopped, then pushed out with the
  "spring" of fingers, wrists, elbows, waist, knees and ankles `[FIVB]` p.76–77. The wrist "did not flex past the
  anatomical position of extension" `[MH]`; skilled passers load the wrist flexors while the wrist is still
  extended, and the elbow's speed peaks before the wrist's `[SB19]`.
- **Extension.** "You should extend completely with your arms on virtually every set"; a release with bent arms is
  a "jab" `[BEAL]`. "Arms and legs are fully extended and the fingers are wide open … palms up and forward"; the
  error is to "over rotate the wrists so that the hands are facing away from each other" `[VC-set]` `[VI-set]`.
  "Hands to target … Hands finish the same distance apart" `[HB2]` Sealy; "Follow through is like Superman"
  `[HB2]` Berg. "The rest of the body stays fairly vertical and still" `[GMS-set]`.

### 2.2 Phase table

| phase | real technique | ours | verdict | fix | pri |
|---|---|---|---|---|---|
| **1. Hands come up** | The feet stop under the ball and "the hands are brought up over the head" as they stop; holding the hands overhead while moving "slows them down" `[VI-set]` `[VC-set]`. | `SetReady` is the hold whenever F / R is charging or armed (`CharacterController.luau:515`, `ActionController.luau:1503`), at any speed, blended in over 0.07 s (`Config.luau:1670`); the shuffle legs run under it (`BodyAnimator.luau:296`). | differs (minor) | Keep: the raised hands are the "will set" tell. Optional: fade the arms like Ready does, `w = max(0.5, 1 − speed / 16)`. | P3 |
| **2. Under the ball: hands** | Ball-shaped hands in front of the face above the eyebrows, on the midline `[BEAL]`; window `[VI-set]` `[VC-set]`. | `SetReady` `S(170, 35, 20)` `E110`, wrists −30 (`Config.luau:2176-2188`). FK: hands **3.80 apart, 0.68 below and 0.52 behind the head centre**; the forearms point backward and 13° below horizontal. Capture t161-1: a "goalpost", hands outside the shoulders at ear height. T-185 queues `S(130, 35, −60)` `E80`: 2.29 apart, 0.49 above, but only 0.45 ahead of the head centre (inside the face plane at 0.60). | **differs** | `S(130, 20, −60)` `E55`: hands **2.24 apart, 0.57 above the head centre (0.02 under the head top), 0.72 ahead of it** (0.12 in front of the face), nothing in the head box. | **P1** |
| **2. Under the ball: elbows** | Elbow 121–124° at the lowest point `[RHG]`; "elbows wide" `[AOC-kohan]`; "elbows out" `[VC-C]`. | Included **70°** (sheet §10.3 asks for 70). Elbows 1.80 from the midline, hands 1.90: no diamond. T-185's `E80` gives 100°. | **differs** | With the fix: **125°**, elbows 1.48 and hands 1.12 from the midline (the forearms lean 28° inward: a diamond from behind). | **P1** |
| **2. Wrists** | Bent backwards as the ball arrives `[FIVB]`; wrist 118–128° at contact `[RHG]`. | `Wrists.pitch −30` "cocked back". On the fixed shoulders FK shows pitch −30 tips the hand slab 16° **forward** of the forearm; `roll +40` (the §8 cap) tips it 33° back [I]. | can't tell | With the new shoulders use `Wrists = { pitch = 0, roll = 35 }` and check the tilt in Studio. | P3 |
| **2. Legs and trunk** | Knee 141–145° (high set) or 135–136° (quick set) at the lowest point `[RHG]`; proficient setters start with less knee and shoulder flexion than weaker ones `[CAB]`; "Neutral posture – avoid leaning either direction" `[HB2]` Oldenburg; trunk 80–86° from horizontal `[RHG]`. | Knees **125 / 120°**, Root 0.35 down, trunk 5° forward. R3-BC §3 proposes going deeper (−60 / −66) "as anticipation". | differs (legs); matches (trunk) | Go shallower, not deeper: `LeftHip 26`, `RightHip 34`, `LeftKnee −42`, `RightKnee −45`, `Ankles 12`, Root Y about **−0.18** (FK: 138 / 135°, same sole level as today; refit Root Y with the repo's own harness). | P3 |
| **2. Head** | Eyes on the ball; "Track to center of your head/face" `[HB2]` Berg. | Neck +15 plus the look-at toward the ball (`BodyAnimator.luau:1885-1899`). | matches | — | — |
| **3. First contact** | Already rising: knee 163–164°, elbow 140–141°, the ball 33 cm from the forehead `[RHG]`. The legs do 80 % of their extension **before** the touch. | The one-shot starts **on** the touch from the full crouch (`BodyAnimator.luau:2105-2109`; `Config.luau:2784-2797`). ArmReach moves only the arms (and ≤ 10° of waist) in the last 0.1 s (`:1920`, `ArmReach.luau:76`). | **differs** | A pre-contact drive on ArmReach's predicted contact (R3-BC follow-up 1; T-185's "snap the hands to the contact moment"): over the last `Reach.Lead` blend the **whole body** toward a new `SetContact`: `S(138, 12, −55)` `E40` (140°), `LeftHip 12`, `RightHip 16`, knees −20 / −22 (160 / 158°), Root (−3; 0, −0.05, 0). FK: hands 2.34 apart, 0.70 above and 0.62 ahead of the head centre. **(gameplay wins: the touch time is the hitbox's.)** | **P1** |
| **4. Release** | 0.06–0.09 s after first contact: elbow 160–163°, knee 170° `[RHG]` `[RW]`. Hands still a window, ball-width apart `[VC-set]` `[HB2]`. | `SetExtend` at **0.12 s**: `S(180, 20, 20)` `E15` (`Config.luau:2189-2200`). FK: hands **4.13 apart**, arm line 10° *behind* vertical, hands 0.11 below the head top. T-185 queues 0.06 s and `S(165, 0, −30)`: 2.60 apart, arm line 7° forward. | **differs** | Key at **0.06**. `S(145, 5, −50)` `E20`: hands **2.39 apart**, 0.21 above the head top, arm line **27° forward** (a 62° release `[RW]` is 28° forward of vertical). Knees and ankles as today (170 / 168°, on the toes). | **P1** |
| **4. Wrists at release** | Still extended: 138–143° `[RW]`; never past neutral `[MH]`. | `Wrists +20`, then `+25`: a flick. | can't tell | `SetExtend` wrists `{ 0, roll 15 }`, `SetFollow` `{ 0, 0 }`: open hands, no flick. | P3 |
| **5. Follow-through** | Arms fully extended toward the target, palms "up and forward" `[VC-set]`; "balanced … weight on your right foot" `[HK]`. | `SetFollow` at 0.30: `S(170, 25, 20)` `E5`, Root Z −0.1 (`Config.luau:2201-2213`). FK: **4.28 apart**, arm line 5° forward. | **differs** (arms); matches (weight forward) | Key at **0.20**: `S(145, 0, −60)` `E5`: 2.28 apart, arm line 33° forward. Keep Root Z −0.1. | **P1** |
| **5b. Aim** | "Hands to target" `[HB2]`; "full extension to target" `[CI-stone]`. | One fixed direction for every set; the launch follows the camera look and can be anything from flat to straight up (`Config.luau:242-246`). | differs | Small code: pitch the `SetExtend` / `SetFollow` shoulders by the launch elevation θ of `payload.v0`: `pitch = clamp(145 + 0.65 × (θ − 62), 135, 165)` [I]. A tap straight up then uses `S(160, 5, −50)`: arm line 12° forward. | P2 |
| **6. Recover** | "Return to ready position" `[HK]`. | Back to the hold by 0.55. | matches | — | — |
| **ArmReach hands** | Hands "directly behind the path of the ball" `[HK]`; thumbs and first two fingers do most of the work `[VC-set]`. | `Offsets.Set = { Side 1.0, Down 0.3, Back 0.5 }` (`Config.luau:1938`): hands on the ball's sides. `Reach.Lean 10` tips the waist toward the ball (`:1932`, `ArmReach.luau:482`). | differs (minor) | `Down 0.3 → 0.5` so the hands sit under the equator; a per-mode lean of **≤ 4° for Set** (see §10, conflict 5). | P3 |

---

## 3. Back set

**Real.** Same contact point: "midline of your body, above your forehead"; "extend and finish a back set" like a
front set, the finish "more of a 45-degree angle"; following the ball with the eyes tilts the head and makes room
`[GMS-back]`. After the release the hands are "over the back of the head" with "arms and wrists extending
backwards"; the head "tips back" and the upper back "arches" `[VC-C]`. Measured: trunk 81.2° at contact → 74.8° at
release (9° → 15° past vertical [I]); head 40.0° against 74.9° for the front set; elbow 132.1° → 153.3°;
projection angle 108.7° (18.7° behind vertical); contact 0.086 s; the ball is the same 34.5 cm from the forehead at
contact `[RW]`. Before the release nothing changes: thrusting the hips, arching and looking back are each a "dead
giveaway" `[AOC-back]`; "Less experienced setters often lean back when they're back-setting" `[USAV5]` Speraw.

| phase | real technique | ours | verdict | fix | pri |
|---|---|---|---|---|---|
| **Ready and contact** | Identical to the front set `[GMS-back]` `[AOC-back]` `[RW]`. | The same `SetReady` hold; the back set is chosen only at the touch from the launch direction (`BodyAnimator.luau:2106-2109`). | matches | Inherits the §2 fixes. | — |
| **Release: trunk and head** | Trunk 15° past vertical, head tipped back 35° more than a front set `[RW]`. | `BackSetExtend` Root +5, Waist +10, Neck +25 (`Config.luau:2214-2226`). FK: trunk **−15°**, face 40° up. T-183 queues Waist 15 / Neck 35: trunk −20°, face 55° up. | matches | Keep. T-183's row is 5° past the measured arch: fine as exaggeration, and its Balance caveat stands. | — |
| **Release: arms** | Elbow 153°; ball leaves 19° behind vertical `[RW]`; hands "over the back of the head" `[VC-C]`. | `S(165, 17.5, 20)` `E30`. FK: arm line **18° behind vertical** (good), elbows 150° (good), but hands **4.09 apart** and 0.17 *ahead* of the head centre. | **differs** (spacing, hands in front) | `S(170, −5, −30)` `E25`: hands **2.20 apart, 0.29 behind the head centre**, 0.33 above the head top, arm line 18° behind vertical, elbows 155°. | **P1** |
| **Hips** | No early hip thrust `[AOC-back]`. | Root Z +0.15 ("hips push forward") arrives with the release key, not before. | matches | Keep it on the release key only. | — |
| **Follow-through** | Arms and wrists keep extending backwards `[VC-C]`; a finish, not a stop `[GMS-back]`. | Two identical keys, 0.12 and 0.30: a dead hold (`Config.luau:2805-2806`; R3-BC §2). | differs | Keys 0.06 `BackSetExtend`, **0.20 new `BackSetFollow`** = `S(175, 0, −50)` `E10`, Neck +30: 2.36 apart, 0.33 behind the head centre. | P2 |
| **Timing** | Contact 0.086 s `[RW]`. | Extension at 0.12 s after the touch. | differs | 0.06, as the front set. **(gameplay wins)** | P1 (with §2) |

---

## 4. Jump set

**Real.** "The setter jumps with both feet", keeps a "straight back", hands high with elbows out, and contacts
"right above the forehead", as high as possible; the legs "bend back naturally" for balance `[VC-C]`. "In the jump
set, players should contact the ball above the forehead" `[FIVB]` p.82. "Jump, then set": two actions, the set at
maximum height `[AOC-jump]`. Two-foot take-off first; a one-foot take-off is the advanced form `[HB2]` Berg, with
"Right foot forward, left foot back" `[HB2]` Sealy. Landing: "land and regain balance" `[VC-set]`.

| phase | real technique | ours | verdict | fix | pri |
|---|---|---|---|---|---|
| **Take-off** | Two feet `[VC-C]`. | The ordinary jump and `Takeoff` one-shot (the other report's subject). | matches | — | — |
| **In the air, before contact** | Straight back, hands high, legs hanging and bent back `[VC-C]`. | `holdTarget` returns the grounded `SetReady` with no airborne branch (`BodyAnimator.luau:923-924`): hips flexed 35 / 45°, knees 125 / 120°, Root 0.35 down. FK: the knees sit 0.51 ahead of the hips: a seated tuck. T-056 only widened its feet "because the set hold is also held in the air" (`Config.luau:2183`). | **differs** | New `SetReadyAir`, used when airborne: the fixed `SetReady` arms, Root pitch 0 and offset 0, `Hips = { pitch = 0, roll = 11 }`, `Knees −35`, `Ankles −25` (FK: heels 0.53 behind the hips, feet 1.62 apart, T-056's ≥ 1.4 kept). | **P1** when a jump set is played |
| **Contact** | At the peak, above the forehead `[AOC-jump]` `[FIVB]`. | The bots time the contact to the apex (`Config.luau:644-651`); a player's is wherever the box meets the ball. | matches (bots) | — | — |
| **Release in the air** | Arms and wrists only; a quick release `[VC-C]`. | The grounded `SetExtend` legs (hips 10 / 12, knees −10 / −12) straighten in the air. | differs (minor) | In the air keep `SetReadyAir`'s legs through the shot (the flight layer already drifts the knees). | P3 |

---

## 5. The set's footwork and facing

| item | real technique | ours | verdict | fix | pri |
|---|---|---|---|---|---|
| **Stagger** | "Right foot slightly in front of your left" `[HK]`; "your right foot leads, keeping you open to your passers" `[BEAL]`; "one foot slightly in front" `[VI-set]`. | Hips 35 (L) / 45 (R): FK right foot 0.20 ahead. | matches | Keep it through the leg fix (0.18). | — |
| **Weight transfer** | Start on the back (left) foot, "Finish balanced on the right foot" `[HK]`; "The set should be made off the back foot" `[BEAL]`. | `SetFollow` Root Z −0.1; the feet are pinned (`PinFeet`). | matches (small) | — | — |
| **Stopped at contact** | "You should be stopped when you contact the ball" `[BEAL]`; "brake-step with both feet" `[VI-set]`. | Nothing stops the player; the shuffle runs under the hold, and the one-shot pins the feet only from a planted hold (`BodyAnimator.luau:676-690`). | differs | Gameplay (movement is the player's). No change. | — |
| **Facing** | "You must face the target, especially with the upper body" `[BEAL]`; "the shoulders and body face the target" `[VC-set]`. One elite dissent: "Face where the ball is coming from" `[HB2]` Berg. | With ShiftLock the body faces the camera and the set leaves along the camera look (`CharacterController.luau:34-38`), so the body is square to the front set and the R set goes straight behind. With ShiftLock off the body faces its travel. | matches (ShiftLock on); can't tell (off) | Studio check with ShiftLock off: does a front set ever leave sideways from the body? | P3 |
| **Getting there** | "Just get to the ball. There are many different ways to move." `[HB2]` Berg; no "Flintstone feet" `[AOC-kohan]`. | Run cycle, or shuffle under the hold. | matches | — | — |

---

## 6. Block

### 6.1 Real technique in brief

- **Ready.** "Knees bent, equally balanced on both feet", about "a foot and a half to two feet from the net"
  `[BOWN]`; "weight on the balls of the feet" `[VC-b2]`. Two schools for the hands. *High:* "bear paws at shoulder
  height … 6-10 inches in front of you, palms facing the net, fingers wide" `[CHAP]`; "the elbows should be close
  together" `[AOC-hand]`; hands "about shoulder level … until the jump" `[NEV]`. *Low:* "We prefer a hands-down
  starting position, hands relaxed near the waist" `[GMS-blk]`; "Hands should be dropped" `[AOC-top3]`; "Their
  hands are low" while the setter is off the net `[VC-b3]`; elite middles "refrained from excessive use of the
  'hands up' blocking position" `[IGA]`.
- **Footwork.** The slide step "is the best in case of a short distance", the cross-over for longer `[LOB]`
  (Buekers 1991). Cross-over: "Big first step with the lead leg …, a crossover step and then a hop close"
  `[BOWN]`; or "Small first step … Big second step with the crossover leg … Square to the net at takeoff", hands
  low `[GMS-blk]`. Measured at take-off the shoulders are 5–7° off the net after a slide and 18–21° after a
  cross-over; the blocker drifts about 10 cm and about 28 cm in the air `[LOB]`. In matches 16–20 % of blocks are a
  plain vertical jump, 43–45 % a slide then jump, 22–36 % a cross-over `[LOB]`. Plant: a "hockey stop … to go
  straight up and over the net and not drift" `[USAV5]` Dietzen.
- **Take-off.** Squat first `[CHAP]`; knee about 90° at the bottom of a commit block `[LOB]`; FIVB's figure gives
  "100 to 110 degree angle at knees" `[FIVB]` p.112. The arms stay "bent during the jump until they begin to
  stretch their arms to reach over the net" `[AOC-top3]`. In a swing block "the arms are initially swung backward
  and then moved forward", and elite sources bend the elbow on the way up ("elbow bend at the jump" `[GMS-swing]`;
  the 90° "chicken wing" `[NEV]`).
- **Over, not up.** "It's better to be over the net than high above the net" `[USAV5]` Barnard. "One movement:
  straight over"; "Reaching up, then over, is too slow" `[GMS-blk]`. "Slide their hands over the net rather than
  going straight up, then forward" `[AOC-path]`. "Lead with your hands and get over the net" `[HB2]` Rose.
  Measured: fingertips 33.2–36.5 cm past the net plane and 14.2–17.0 cm above the tape; hands above the net for
  0.40–0.46 s `[FICK]`.
- **Body.** "The body is straight"; "the abdominal muscles contract to press the hands over the net" `[VC-b2]`
  `[VC-b3]`; "extend your arms as straight as possible over the net and lock your shoulders" `[BOWN]`. Extending
  through the thumbs locks the elbows and adds a shoulder shrug `[FORMAN]`.
- **Hands.** "Big hands … Take up space" `[HB2]` Dietzen; "the space between your thumbs and pointing fingers
  should be in line with your shoulders" `[BOWN]`; "hands wide open and … slightly turned to bring the ball back
  towards the middle" `[VC-b2]`; "shaped like the volleyball" `[CI-bert]`; "Hands together, across and over";
  split hands at contact are an error `[GMS-blk]`. The other pull is width: a drill ties the wrists so the hands
  stay "wide and cover space along the net" `[AOC-shoe]`. Read together: about shoulder-width, never a ball apart
  [I]. The hands also "can reach independently to the area of the attack" `[HB2]` Stone.
- **Contact.** "Never slap at it"; walls "are solid and still" `[BOWN]`; "Press on the block with your core"
  `[SCH-blk]`; "Wrist action should be added in returning the ball" `[FIVB]` p.115.
- **Soft block.** "The hands of the blocker are under the ball when attacked with the hope of deflecting the attack
  up in the air" `[HB2]` Stone; "you tilt your hands slightly backward with less wrist tension", used "when you
  cannot reach far over the net" `[VXL]`.
- **After.** Leave the hands across "for as long as possible", until "gravity pulls you back down" `[USAV5]`
  Morrison; then "tuck their arms in in front of them" and "land safely on both feet" `[VC-b2]`; elbows "close to
  the body" `[VC-step]`; "come down in the same place that you jumped up from" `[CHAP]`.

### 6.2 Phase table

| phase | real technique | ours | verdict | fix | pri |
|---|---|---|---|---|---|
| **1. Ready: body** | Knees bent, balls of the feet, back straight, shoulders slightly forward `[VC-step]` `[BOWN]`. | `BlockReady` (`Config.luau:2438-2448`): trunk 13° forward, knees 140°, feet 1.45 apart and parallel to the net (hip yaw 0). Chosen within 4 studs of the net when the ball is live (`BodyAnimator.luau:941-946`). | matches | — | — |
| **1. Ready: hands** | High school: shoulder height, 6–10 in. in front, elbows close, palms to the net `[CHAP]` `[AOC-hand]`. | `S(75, 10, 0)` `E90`. FK: hands **3.26 apart**, 0.44 above the shoulder joints, forearms tipped 28° forward. T-186 queues `S(85, 14, 0)` `E80`: **3.43 apart**. | **differs** (width) | `S(100, −5, −20)` `E90`: hands **2.21 apart** at face height (0.13 above the head centre), 0.82 ahead of it, forearms vertical (1°), elbows 1.40 and hands 1.10 from the midline. A lower variant, `S(85, −5, −20)`: 2.21 apart, chin height. | **P1** across the net; P2 own camera |
| **1. Ready while moving** | Hands stay up (traditional) or drop to the waist and swing (swing block) `[GMS-blk]` `[VC-swing]`. | The upper-body weight is `1 − speed / 8` (`BodyAnimator.luau:944`; `Config.luau:1852`): at walk speed 16 the arms are gone. T-186 adds `BlockReadyArmFloor 0.6`. | differs | Take T-186's floor. Either school is real; the high hands are the readable tell. | P2 |
| **2. Along the net** | Slide for a step, cross over for more, square at take-off `[LOB]` `[GMS-blk]` `[BOWN]`. | Under 8 studs/s the T-053 shuffle runs on `BlockReady` (a slide step: the feet never close past 0.8 × the width, `Config.luau:2080`). At 16 studs/s the hold is `Run` at full weight whatever the direction (`BodyAnimator.luau:952-955`; `RunCycle.luau:336-341`): a forward run while the body slides sideways (ShiftLock) or turns side-on (no ShiftLock). | **differs** | New task (with the movement report): a lateral cross-over cycle for travel along the net inside `MaxNetDistance`, feet and hips opening ≤ 20°, squaring on the last step. Until then extend the shuffle to walk speed near the net. R3-DA §2 already notes AutoRotate is unverified. | P2 |
| **3. Take-off from ready** | One path, close to the body and the net; elbows bent until the reach `[AOC-top3]` `[AOC-path]` `[IGA]`. | `BlockTakeoff` (`Config.luau:2449-2457`, shot `:2842-2855`): `S(150, 5, 0)` `E10` by 0.10–0.15 s. FK path: the hands go from 1.38 ahead of the root to **0.40**, i.e. up and *back*, then forward to 0.68 in the hold. | **differs** | Make the take-off arms a bent way-point on the way over: `BlockTakeoff` arms = `S(120, −8, −15)` `E45`, and `Waist` +5 → 0 (FK: hands 2.26 apart at head-top height, elbows 135°, **0.83** ahead of the root), then the hold extends them forward to 1.08–1.29. The hands then stay 0.8–1.3 ahead of the root all the way; the remaining dip is the trunk straightening from 13° to 0°. | P2 |
| **3. Take-off from a charged jump** | Swing back, then up with bent elbows `[NEV]` `[GMS-swing]`. | The hold blends `Dip` (arms at −65) straight to `Block` in 0.07 s once RMB is held (`UpperBodyYieldsTo`, `BodyAnimator.luau:1666-1669`). FK: a straight-arm arc **1.92 studs in front of the root at chest height**; inside 1.9 studs of the net that sweeps through the net [I]. | **differs**; can't tell (clipping) | Route the blend through the same bent way-point (small code: when the Block hold starts with the shoulders behind the trunk, key through the way-point). Studio check: a full-charge block 1 stud from the net, side view, 60 fps. | P2 |
| **4. Reach: arm line** | Over, not up; fingertips 33–37 cm past the plane `[FICK]` `[USAV5]`. | `Block` (`Config.luau:2425-2435`): `S(163, 8, −10)` `E5`, Root −3, Waist −5. FK: arm line **21° forward**, hands **0.68** ahead of the root, trunk 8°. t162-2: "a straight pillar". R3-DA: Root −9. | **differs** | `S(150, −10, −10)` `E5`: arm line **34°**, hands **1.08** ahead. With T-186's pike (Root −9, Hips +12, Knees −12) use `S(155, −10, −10)`: 35°, hands **1.29** ahead, trunk 14°. | **P1** across the net; P2 own camera |
| **4. Reach: when** | As soon as possible, and only above the tape `[VC-b2]` `[AOC-top3]`. | The full pose from the first airborne frame to the last. With a 34° arm line the forearms cross the net plane 0.74 above the shoulders [I], so a body 0.6 from the net would put them through the mesh on the way up and down. | can't tell | Key the "over" by height (small code): weight = smoothstep of (wrist height − net top) from 0.3 to 1.1 studs, between the bent way-point and the full hold. That is the real order (bent, then over) and it withdraws the arms on the way down by itself. [I], TUNE. | P2 |
| **4. Hand spacing** | Shoulder-width, no hole: `[BOWN]` `[AOC-hand]` `[GMS-blk]`. | FK: hands **3.38 apart**, clear gap **2.38** > ball 1.875. T-183 queues roll 18: **3.89**, gap 2.89. | **differs** | With the fix above (roll −10): **2.38 apart, clear gap 1.38**. The arms still show daylight between them (2.0 at the shoulders, 1.4 at the hands), which is what T-183 wanted to read at 30 studs. | **P1** |
| **4. Hands and wrists** | Wide open, thumbs up, turned slightly in, firm wrists `[VC-b2]` `[FORMAN]` `[CHAP]`. | Wrists +15 tips the slab 15° forward; yaw −10 turns the arms in. Fingers can't spread on a block hand. | matches (what the rig can show) | Wrists 20 (R3-DA). Nothing else. | P3 |
| **4. Body and legs** | Straight, abs tight, a slight pike; feet may kick forward a little `[VC-b2]` `[VC-step]` `[VXL]`. | Hips 0, knees −5, ankles −30, feet 1.70 apart. | matches; pike missing | T-186's pike row as written. | P2 |
| **4. Head** | Eyes open on the ball and the hitter `[VC-b2]` `[HB2]` Stone. | Neck +10 plus the look-at. | matches | — | — |
| **5. Contact** | Pressed before, still at contact, held after `[BOWN]` `[USAV5]`. | `BlockPress` (`Config.luau:2458-2461`, shot `:2868-2877`) starts **on** the touch (`BodyAnimator.luau:2101-2104`): +10° of shoulder and wrist by 0.06 s, hit-stop, back to zero by 0.16. t162-2: f−1 and f0 identical. T-186: 40 % harder, 0.22 s, with a recoil. | **differs** | Split it. (a) **Before** the touch, on ArmReach's predicted contact (it already runs on the Block hold, `ArmReach.luau:76`): add the press over the last `Reach.Lead`, `Shoulders −12`, `Wrists +12`, `Waist −4` (FK: arm line 47°, hands 1.56 ahead). (b) **On** the touch: the hit-stop on the pressed pose, a recoil of −0.25 × the press by 0.05 s, back to the pressed pose by 0.12 s, and it stays pressed until the height key withdraws it. Same travel and punch as T-186, in the real order. **(gameplay wins: the touch time.)** | **P1** |
| **5. ArmReach hands** | Hands "wrap" over the ball and angle it down `[VC-swing]`; reach independently `[HB2]` Stone. | `Offsets.Block = { Side 1.0, Down 0, Back 0.8 }` (`Config.luau:1941`): hands 2.0 apart on the ball's line, behind it. The reach is the only thing that covers the 5.8 × 6.8 box (`:285-288`), whose top is 1.24 above the fingertips [I]. | matches | Optional: `Down −0.3` (hands above the ball's centre) on a stuff. | P3 |
| **6. Soft block** | Hands under the ball, tilted back, to pop it up `[HB2]` Stone `[VXL]`. | "Soft" is only an outcome label computed after the touch (`BodyAnimator.luau:2025-2028`); the same `BlockPress` plays. | **differs** | New additive `BlockSoft`, played instead of the recoil when the outcome is soft: `Shoulders +8` (arm line back toward vertical), `Wrists −25` (slab tipped back), 0.05 s in, 0.15 s out, no hit-stop (T-188 already gives a soft block 0 frames). It is a reaction after the touch. **(gameplay wins: the player doesn't choose it.)** | P3 |
| **7. Lean (A / D)** | Body straight; the *hands* move along the net (`[FIVB]` p.115; `[HB2]` Stone; "Reaching sideways can result in a fault" `[VC-step]`). | The whole body rolls 25°, instantly, arms fixed to the body (`Config.luau:296`; `BodyAnimator.luau:1083-1090`): the human's rule (GDD 3.7). | differs: **human pick** | No change. T-186's `BlockLeanReach` (leading arm +10 roll) is in the real direction. See §10, conflict 3. | — |
| **8. Hold and descent** | Hands across until gravity takes you, then pulled back along the same path, elbows in `[USAV5]` `[VC-step]` `[VXL]`. | One frozen pose for about 20 frames, then the landing tuck (R3-DA §2). T-186's `BlockFall` lowers the arms as soon as vy < 0. | differs | Prefer the height key (row "Reach: when") to a vy key: the arms stay over the tape while they are above it and fold only as they pass it. Keep `BlockFall`'s small amplitude as the moving hold (the "no frozen body" rule). | P2 |
| **9. Landing** | Both feet, arms tucked in front, elbows close; ready to block again `[VC-b2]` `[VC-step]` `[CHAP]`. | `BlockLanding` (`Config.luau:2462-2471`): hands 3.0 apart in front of the chest, elbows 100°, knees 105°. t181: reads as a tuck. | matches | Optional: `S(75, −8, −10)` `E85` brings the hands to 2.45 apart. Depth and timing belong to T-181. | P3 |

---

## 7. Timing, real against ours

| quantity | real | ours | note |
|---|---|---|---|
| Set, ball on the hands | 0.06–0.086 s `[RHG]` `[RW]`; 0.054–0.074 s `[MH]`; whole pull-push 0.087 ± 0.023 s `[SB19]` | 0 (the ball leaves on the touch frame) | Gameplay wins. The pose must be at "contact" on the touch and at "release" by 0.06 s. |
| Set, order of joints | Knees, then elbows, then wrists; elbow speed peaks at 60–80 % of the phase, wrist at about 90 % `[SB19]` | Delays 0.02 / 0.02 / 0.05 s (`Config.luau:2795`) | Matches in order. Halve with the keys (R3-BC: 0.01 / 0.01 / 0.025). |
| Set, legs before contact | 80 % of knee extension is done at first touch `[RHG]` | All of it happens after the touch | The pre-contact drive, §2 row 3. |
| Block, take-off phases | Preparation 0.18–0.38 s, push-off 0.22–0.32 s, flight 0.56–0.60 s `[LOB]` | Charge up to 0.5 s; flight about 0.93 s (R3-DA) | Gameplay wins. |
| Block, hands above the net | 0.40–0.46 s `[FICK]`; hands arrive 0.43–0.75 s after the start `[LOB]` | Most of the flight | Gameplay wins; the height key gives the right order. |
| Block, press | Before contact, held | 0.06 s after contact, gone by 0.16 s | §6.2 row 5. |

---

## 8. Proposed keys in one place (all cosmetic, all TUNE)

FK results are for the T062 rig standing; "gap" is hand centre to hand centre, "up" and "ahead" are relative to the
head centre, "line" is the shoulder-to-hand line from vertical (+ forward).

| pose | now | queued (T-183 / 185 / 186) | **proposed** | FK now → proposed |
|---|---|---|---|---|
| `SetReady` arms | `S(170, 35, 20)` `E110` | `S(130, 35, −60)` `E80` | **`S(130, 20, −60)` `E55`** | gap 3.80 → 2.24; up −0.68 → +0.57; ahead −0.52 → +0.72; elbow 70° → 125° |
| `SetReady` legs | hips 35 / 45, knees −55 / −60, Root Y −0.35 | hips 38 / 49, knees −60 / −66 | **hips 26 / 34, knees −42 / −45, ankles 12, Root Y ≈ −0.18** | knees 125 / 120° → 138 / 135° |
| `SetReady` wrists | pitch −30 | — | **pitch 0, roll 35** (check in Studio) | slab 16° forward of the forearm → about 30° back (33° at the roll cap of 40) |
| new `SetContact` (pre-contact target) | — | — | **`S(138, 12, −55)` `E40`**, hips 12 / 16, knees −20 / −22, Root (−3; 0, −0.05, 0) | gap 2.34; up +0.70; ahead +0.62; elbow 140°; knees 160 / 158° |
| new `SetReadyAir` | (grounded `SetReady`) | — | **`SetReady` arms; Root 0; `Hips { 0, roll 11 }`; `Knees −35`; `Ankles −25`** | knees 0.51 ahead of the hips → heels 0.53 behind |
| `SetExtend` | `S(180, 20, 20)` `E15` | `S(165, 0, −30)` | **`S(145, 5, −50)` `E20`**, wrists `{ 0, roll 15 }` | gap 4.13 → 2.39; line −10° → +27°; hands −0.11 → +0.21 vs the head top |
| `SetFollow` | `S(170, 25, 20)` `E5` | `S(160, 5, −30)` | **`S(145, 0, −60)` `E5`**, wrists 0 | gap 4.28 → 2.28; line +5° → +33° |
| `BackSetExtend` | `S(165, 17.5, 20)` `E30` | `S(168, 10, −20)`; Waist 15, Neck 35 | **`S(170, −5, −30)` `E25`** (trunk rows as queued) | gap 4.09 → 2.20; ahead +0.17 → −0.29; line −18° → −18° |
| new `BackSetFollow` | (dead hold) | R3-BC: pitch 172, `E15` | **`S(175, 0, −50)` `E10`**, Neck +30 | gap 2.36; ahead −0.33; line −14° |
| `Set` / `BackSet` keys | 0 / 0.12 / 0.30 / 0.55 | 0 / 0.06 / 0.30 / 0.55 | **0 / 0.06 / 0.20 / 0.55**; delays 0.01 / 0.01 / 0.025; ends 0.06 | — |
| `BlockReady` arms | `S(75, 10, 0)` `E90` | `S(85, 14, 0)` `E80` | **`S(100, −5, −20)` `E90`** | gap 3.26 → 2.21 (queued: 3.43); forearm 28° → 1° |
| `BlockTakeoff` arms | `S(150, 5, 0)` `E10`, Waist +5 | — | **`S(120, −8, −15)` `E45`, Waist 0** (the bent way-point) | gap 3.28 → 2.26; hands 0.40 → 0.83 ahead of the root; elbows 170° → 135° |
| `Block` | `S(163, 8, −10)` `E5`; Root −3 | roll 18; Root −9, Hips +12, Knees −12, Wrists 20 | **`S(155, −10, −10)` `E5`** with the queued pike (or `S(150, −10, −10)` without it) | gap 3.38 → 2.38 (queued: 3.89); clear gap 2.38 → 1.38; line 21° → 35°; hands 0.68 → 1.29 ahead of the root |
| `BlockPress` | Shoulders −10, Wrists +10; keys 0 / 0.06 / 0.16, after the touch | −14 / +14, Waist −4, Root −3; 0 / 0.06 / 0.12 / 0.22 | **Shoulders −12, Wrists +12, Waist −4, applied before the touch; after it a −0.25 × recoil at 0.05, pressed again by 0.12** | line 35° → 47° at contact; hands 1.56 ahead |
| new `BlockSoft` | — | — | **Shoulders +8, Wrists −25; 0.05 in, 0.15 out** | line back to about 27° |
| `BlockLanding` arms | `S(75, 0, 0)` `E80` | — | optional `S(75, −8, −10)` `E85` | gap 3.00 → 2.45 |
| `Reach.Offsets.Set` | Side 1.0, Down 0.3, Back 0.5 | — | Down **0.5** | hands under the equator |

Things to re-run for any of these: HitboxBody, Balance, PoseMath, AngleSpikes, ArmReach and the Anim specs (R3-BC
ran its own proposals through them; these values have **not** been run through any spec). Yaw −50…−60 on a raised
arm is inside §8 (−80) but is a 70–80° change from today's +20, so check for a yaw flip in the first frames of the
hold blend (R3-BC hit the same issue on `BackSetExtend`).

---

## 9. Ranked faults

| # | fault | where | pri | fix |
|---|---|---|---|---|
| 1 | The set's hands are a wide "W" then a "Y" (3.8–4.3 apart), at ear height and behind the head, elbows at 70° | §2 rows 2, 4, 5; §3 | P1 | §8 `SetReady`, `SetExtend`, `SetFollow`, `BackSetExtend` |
| 2 | A ball fits between the blocker's hands (clear gap 2.38 vs ball 1.875); T-183 would widen it | §6.2 "hand spacing" | P1 | `Block` roll 8 → −10; drop T-183's roll 18 |
| 3 | The set and the press arrive after the ball has gone; the legs drive after the touch; the press retreats | §2 row 3–4; §6.2 row 5; §7 | P1 | Pre-contact drive to `SetContact`; keys 0.06 / 0.20; press before the touch, recoil and hold after |
| 4 | The block is "up", not "over": arm line 21°, hands 0.68 ahead | §6.2 "arm line" | P1 across the net | `S(155, −10, −10)` + the queued pike: 35°, 1.29 |
| 5 | The jump set is a seated crouch in the air | §4 | P1 when played | `SetReadyAir` |
| 6 | `BlockReady` hands are 3.26 apart (queued: 3.43) and vanish when moving | §6.2 row 1 | P1 across the net | `S(100, −5, −20)`; T-186's arm floor |
| 7 | The take-off arms go up and back, then forward; from a charge they windmill 1.9 studs out front | §6.2 row 3 | P2 | A bent way-point; the "over" keyed by height above the tape |
| 8 | No blocking footwork above 8 studs/s | §6.2 row 2 | P2 | New task with the movement report |
| 9 | The block freezes for 20 frames, and the queued `BlockFall` would drop the arms too early | §6.2 row 8 | P2 | Height key, small moving hold |
| 10 | The back set's follow-through is a dead hold; the hands finish in front of the head | §3 | P2 | `BackSetFollow`; `BackSetExtend` arms |
| 11 | The set's follow-through never aims at the target | §2 row 5b | P2 | Pitch the release keys by the launch elevation |
| 12 | No soft-block pose | §6.2 row 6 | P3 | `BlockSoft` |
| 13 | `SetReady` knees are 15–20° deeper than measured, and R3-BC proposes deeper | §2 row 2 | P3 | Hips 26 / 34, knees −42 / −45 |
| 14 | Wrists: the "cocked back" key tips the hand forward on the new shoulders; real wrists never flick past neutral | §2 | P3 | Roll, not pitch; check in Studio |
| 15 | ArmReach's 10° waist lean tips a setter and rolls a blocker toward the ball | §2, §10 | P3 | Per-mode lean |

---

## 10. Conflicts with earlier picks and queued rows

1. **T-183, `Block.Shoulders.roll` 18** (Architect's staging row, queued). It widens the hands to 3.89 apart, a
   2.89 clear gap. Real technique wants the opposite. **Recommend dropping the row**; the proposed roll −10 still
   leaves 1.4–2.0 studs of daylight between the arms.
2. **T-186, the press "40 % harder, Duration 0.22" and `BlockFall`**, queued under the human's "queue all 13" on
   contact impact (HUMAN.md, 16:55Z Dec 5). Real: no slap; the press is there before contact and stays. The
   proposal keeps the same amplitude, hit-stop and recoil but moves the forward travel before the touch and keys
   the withdrawal by height. **Needs the Architect's OK** since it re-orders a queued, human-approved item.
3. **GDD 3.7, the block lean** (human, 9:10–9:15 PM Nov 28): the whole body rolls 25°, instantly, "the arms don't
   move relative to the body". Real: the body stays vertical and the hands reach. The lean *is* the hitbox, so this
   is **gameplay: no change proposed**; flagged only.
4. **GDD 3.7, the block box faces the camera and does not square to the net** (human, 1:15 PM Nov 28, A-065).
   Real: shoulders parallel to the net `[CHAP]` `[LOB]`. **Gameplay: no change**; flagged only.
5. **Pick `arm-reach`: "On, lean 10"** (HUMAN.md, 07:48Z Dec 5). `ArmReach.lean` tips the waist in pitch and roll
   for every mode. For the set, real technique is a neutral trunk `[HB2]` `[GMS-set]`; for the block, a straight
   body `[VC-b2]`. A per-mode lean (Spike 10, Set ≤ 4, Block pitch only) narrows the human's pick, so **it needs
   his OK**.
6. **T-127, the human's Hitbox Editor block box** (5.8 wide, 6.8 tall). With real hand spacing the drawn hands
   span about 3.4 of its 5.8 width and sit 1.24 below its top, so some touches will happen outside the hands; only
   ArmReach hides that. **No hitbox change proposed**; flagged so nobody "fixes" it by widening the arms again.
7. **T-185's SetReady / SetExtend / SetFollow / BackSetExtend numbers and R3-BC's deeper legs** (Architect's rows,
   not human picks). This audit replaces the numbers (§8) and reverses the leg direction. The Architect still owes
   the §10.3 sheet rows and `tools/pose_harness` targets; they should now say elbow 125° / 140° / 160°, not 70°.
8. **"No frozen body"** (human, Nov 25) against "walls are solid and still" `[BOWN]`: compatible if the block's
   moving hold stays small (the flight drift's 1.5°).
9. Not a conflict: the 0.5 s press window (T-179), the standing "ball never changes" rule, impact frames off by
   default, hit-stop frames. Nothing here touches them.

---

## 11. Mapping to tasks, and Studio checks

| task | change from this audit |
|---|---|
| **T-185** (ball control) | Replace its set-window row with §8's `SetReady` / `SetExtend` / `SetFollow` / `BackSetExtend` / `BackSetFollow`; keys 0.06 / 0.20; add `SetContact` and the whole-body pre-contact drive; add `SetReadyAir` (one branch at `BodyAnimator.luau:923`); the shallower legs; optional aim by launch elevation. |
| **T-186** (defence) | `Block` arms and the pike together; `BlockReady` `S(100, −5, −20)` plus the arm floor; the split press; the bent way-point and the height key in place of a vy-only `BlockFall`; `BlockSoft`. |
| **T-183** (staging) | Drop `Block` roll 18. `BackSetExtend` Waist 15 / Neck 35 stands. |
| **T-181** (landings) | Nothing new. Optional `BlockLanding` elbows-in arms. |
| **New** | Blocking footwork along the net (cross-over cycle, extended shuffle), jointly with the movement report. |
| **New (needs the human)** | Per-mode `Reach.Lean`. |

**Studio checks** (hitboxes off, T062 rig, 60 fps strips; the six handbook views plus "from across the net at 8
and 30 studs"):
1. `SetReady` from behind and above: both hands visible above and beside the head, a ball's width apart; from the
   side: hands in front of the face, not over the ears; nothing inside the head.
2. Set strip: the body is at `SetContact` on the touch frame (± 1 frame), `SetExtend` by frame 4, no yaw flip; the
   hands stay 2.2–2.5 apart through the follow-through.
3. Jump set, side: legs under and behind the hips, back straight, contact near the apex.
4. Back set, side and behind: hands finish behind the head; no arch before the touch frame.
5. Block from across the net: the drawn ball can't pass between the hands; two arms still read at 30 studs.
6. Block, side strip from take-off to landing, at 0.6 and at 2 studs from the net, tap and full charge: the hands
   never come closer than 0.8 studs ahead of the root; no part of the arm passes through the net; the arm line is
   ≥ 30° at the apex; the hands are pressed on the touch frame and stay pressed until they fall to the tape.
7. `BlockReady` while sliding along the net at 16 studs/s: the hands stay up.
8. ShiftLock off: where does the body face during a set and a block?
9. A mesh-hand avatar: palm and wrist direction in `SetReady` and `Block` (the blocky rig can't show it).

---

## 12. Gaps

- **No Studio check.** Every "ours" number is offline FK; the proposed keys have not been through any spec.
- **Captures.** None from across the net, none from the gameplay camera for the set or the block, none of a jump
  set, a back set or `BlockReady`.
- **Angle definitions.** `[RW]` and `[RHG]` don't define their joint angles; the shoulder angles (69° → 50° front,
  57° → 23° back `[RW]`) are not used here because I can't tell what they measure. Both papers are OCR scans with
  some garbled values.
- **Jump-set kinematics.** No measured study found; `[MH]` names it as future work. The jump-set rows rest on
  coaching text only.
- **Block arm and hand angles.** No joint-angle data found for the blocking arms. `[LOB]` reports a "penetration
  angle" of 135–141° without the definition reaching me. `[FICK]` prints its penetration values with the unit "m";
  they are read here as centimetres.
- **Hand spacing in the block** has no measured number; the "less than a ball" rule is my reading of `[AOC-hand]`,
  `[BOWN]` and `[GMS-blk]` [I].
- **Soft block:** one elite sentence `[HB2]` and one C-grade page; no federation description found.
- **Block landings:** `[LOB-land]` was reachable only as an abstract (one-foot landings depend on position and set
  speed; no percentages).
- **Not readable:** the Schmidt *Steps to Success* PDF (a login page); the FIVB manual's blocking pages came
  through as figure captions only; Gold Medal Squared's swing-block detail is behind a paywall; the Art of Coaching
  and Coaches Insider pages are summaries of videos; `[SB19]`'s title and authors were not returned (the page
  gives Tokai University).
- **Real ball and net sizes** are quoted only where a fetched source states them (`[FICK]`, `[NEV]`, `[MH]`).
- **Palm direction** on the R15 hand is assumed (palms face the thighs at rest) [I].
- **AutoRotate / ShiftLock-off facing** during a set or a block is unverified (also R3-DA §2).

---

## 13. Sources

| code | source | what it gave | grade |
|---|---|---|---|
| `[RW]` | Ridgway & Wilkerson, *A kinematic analysis of the front set and back set in volleyball*, ISBS; 7 Division I women, 200 fps | Joint angles at contact and release, contact times, projection angles, front vs back | A |
| `[RHG]` | Ridgway, Hay & Gench, *Kinematics of the high outside set and the two-set*, ISBS 1985; 10 Division I setters, 200 fps | Elbow and knee at lowest point / contact / release, contact time, ball-to-forehead distance | A |
| `[MH]` | Maessen & Holt, *Cinema/video analysis of setting in volleyball*, ISBS; one national-team setter | Contact times by set height; the wrist never flexes past neutral | A (n = 1) |
| `[SB19]` | *Sports Biomechanics* 2019, doi 10.1080/14763141.2019.1609072 (Tokai University; title not returned) | Pull and push phases, 87 ms, elbow-then-wrist chain | A |
| `[CAB]` | Cabarkapa et al. 2022, *Biomechanics* 2(4):42 | Proficient setters start with less knee and shoulder flexion (no joint numbers reached me) | A |
| `[FIVB]` | FIVB Coaches Manual (2024 upload), pp. 76–82, 111–116 | Overhand pass hints, jump-set contact, block heights, footwork list, wrist action | A |
| `[VC-set]` | Volleyball Canada, *Setting – High Ball* skill description | Window, hands over the forehead, extension, follow-through, error | A |
| `[VC-C]` | Volleyball Canada, *Setting the C set* | Jump back set: straight back, release over the back of the head | A |
| `[VC-b2]` `[VC-b3]` `[VC-step]` `[VC-swing]` | Volleyball Canada blocking skill descriptions (2-player, 3-player, step block, swing block) | Ready, footwork, arms over, abs, landing | A |
| `[VI-set]` | Volleyball Ireland LTPD set card | Window, contact in front of the head, hands-up-while-moving error | A |
| `[BEAL]` | USA Volleyball, *Thoughts for setters* (Doug Beal) | Ball-shaped hands, high point, midline, full extension, feet | A |
| `[USAV5]` | USA Volleyball, *Five ways to more blocking success* (Barnard, Morrison, Dietzen, Speraw, Fischer) | Over not up, hold, hockey stop, setter tells | A |
| `[BOWN]` | USA Volleyball, *10 keys to middle blocking* (Heather Bown) | Distance from the net, footwork, press, hand spacing, "never slap" | A |
| `[CHAP]` | USA Volleyball, *Staying square to the net while blocking* (April Chapple) | Ready hands, straight up and down, landing | B |
| `[HB2]` | *The Volleyball Coaches Handbook, Vol. 2* (Art of Coaching, 2021): Sealy, Berg, Dunning, Oldenburg, Dietzen, Rose, Stone | Setting and blocking keys in the coaches' own words; soft block | A |
| `[FICK]` | Ficklin, Lund & Schipper 2014, *JSSM* 13:78–83 | Penetration, block duration, jump height, swing vs traditional | A |
| `[NEV]` | Neves et al. 2011, *JSSM* 10:452–457 | Traditional, swing and "chicken wing" arm actions | A |
| `[LOB]` | Lobietti 2009, *J. Hum. Sport Exerc.* 4(2), review of blocking | Footwork comparison, phase times, frontality, match shares | A |
| `[LOB-land]` | Lobietti et al. 2010, *J. Sports Sci.* 28(13) (abstract only) | One-foot landings depend on position and set speed | A |
| `[IGA]` | Igarashi et al. 2017, *J. Volleyball Sciences* 19(1) (abstract) | Elite middles: hands close to the net, little "hands up" | A |
| `[GMS-back]` | Gold Medal Squared, *Learning how to back set* (Tom Black) | Same contact point, 45° finish, eyes follow | A |
| `[HK]` | Human Kinetics, *Overhead passing* (Becky Schmidt) | Stagger, thumbs back, extend elbows and knees, finish on the right foot | B |
| `[SCH-blk]` | Coaches Insider, *Blocking technique drills* (Schmidt) | Thumbs to the ceiling, press with the core, arms extended until landing | B |
| `[GMS-set]` | Gold Medal Squared, *Training setters* | Midline, strong open hands, vertical body | B |
| `[GMS-blk]` `[GMS-swing]` | Gold Medal Squared, blocking technique and swing blocking (preview) | Hands-down start, "one movement: straight over", three-step cross-over, errors | B |
| `[AOC-hand]` `[AOC-path]` `[AOC-top3]` `[AOC-shoe]` | Art of Coaching Volleyball: Sealy, Mattox, Stone, shoestring drill (video summaries) | Elbows close, hand path, arms bent until the reach | B |
| `[AOC-kohan]` `[AOC-jump]` `[AOC-back]` | Art of Coaching Volleyball: Kohan, Flick-Williams, Dunning (video summaries) | Elbows wide, "jump, then set", no early arch | B |
| `[CI-stone]` `[CI-bert]` | Coaches Insider: Jim Stone (jump set), Bob Bertucci (blocking hands) (video summaries) | Contact above the forehead, extension to target; ball-shaped blocking hands | B |
| `[FORMAN]` | coachingvb.com, *Get those thumbs up* (John Forman) | Thumbs up, shoulder shrug, penetration | B |
| `[VXL]` | volleyballxl.com, *Blocking* | Soft block, forearm's length from the net, landing | C |

Read but not cited (thin or duplicate): Volleyball Canada *Overhand Passing* (serve receive, not setting);
teamsnap.com and ussportscamps.com blocking tips; the UGA open textbook's blocking paragraph.

[RW]: https://ojs.ub.uni-konstanz.de/cpa/article/view/1517/1422
[RHG]: https://ojs.ub.uni-konstanz.de/cpa/article/view/1463/1335
[MH]: https://ojs.ub.uni-konstanz.de/cpa/article/view/1508/1363
[SB19]: https://informahealthcare.com/doi/abs/10.1080/14763141.2019.1609072
[CAB]: https://www2.mdpi.com/2673-7078/2/4/42
[FIVB]: https://www.fivb.com/wp-content/uploads/2024/03/FIVB_Coach_Manual_EN.pdf
[VC-set]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Setting_High_Ball_for_e_module_skill_description.pdf
[VC-C]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./ADV_DEV/EN/Setting_the_C_set_for_e_module_skill_description.pdf
[VC-b2]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./ADV_DEV/EN/Blocking_2-Player_for_e_module_skill_description.pdf
[VC-b3]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./ADV_DEV/EN/Blocking_3-Player_for_e_module_skill_description.pdf
[VC-step]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Blocking_Step_Block_Outside_movement_for_e_module_skill_description.pdf
[VC-swing]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Blocking_Swing_block_Middle_movement_for_e_module_skill_description_copy.pdf
[VI-set]: https://www.volleyballireland.com/wp-content/uploads/2020/12/LTPD-Set-card.pdf
[BEAL]: https://usavolleyball.org/resource/thoughts-for-setters/
[USAV5]: https://usavolleyball.org/resource/five-ways-to-more-blocking-success/
[BOWN]: https://usavolleyball.org/resource/10-keys-to-middle-blocking/
[CHAP]: https://usavolleyball.org/resource/staying-square-to-the-volleyball-net-while-blocking-five-steps/
[HB2]: https://cdn1.sportngin.com/attachments/document/7aed-3100720/Coaches_Handbook_VOL2_Digital1_Final1.pdf
[FICK]: https://www.jssm.org/jssm-13-78.xml-Fulltext
[NEV]: https://jssm.org/jssm-10-452.xml-Fulltext
[LOB]: https://www.redalyc.org/pdf/3010/301023507003.pdf
[LOB-land]: https://cris.unibo.it/handle/11585/92591
[IGA]: https://www.jstage.jst.go.jp/article/jsvr/19/1/19_28/_article/-char/en
[GMS-back]: https://goldmedalsquared.com/post/learning-how-to-back-set-a-volleyball
[HK]: https://us.humankinetics.com/blogs/excerpt/overhead-passing
[SCH-blk]: https://coachesinsider.com/volleyball/blocking-technique-drills-article/
[GMS-set]: https://goldmedalsquared.com/post/training-setters
[GMS-blk]: https://www.goldmedalsquared.com/post/blocking-in-volleyball-technique-footwork-and-team-systems
[GMS-swing]: https://goldmedalsquared.com/post/swing-blocking-in-volleyball
[AOC-hand]: https://www.theartofcoachingvolleyball.com/blocking-hand-position/
[AOC-path]: https://www.theartofcoachingvolleyball.com/ideal-hand-path-when-blocking/
[AOC-top3]: https://www.theartofcoachingvolleyball.com/top-3-aspects-of-blocking/
[AOC-shoe]: https://www.theartofcoachingvolleyball.com/shoestring-drill-for-wider-blocking-hands/
[AOC-kohan]: https://www.theartofcoachingvolleyball.com/setting-teaching-the-fundamentals-to-a-young-player/
[AOC-jump]: https://www.theartofcoachingvolleyball.com/when-to-train-setters-on-jump-setting/
[AOC-back]: https://www.theartofcoachingvolleyball.com/setter-training-for-volleyball-disguising-the-back-set/
[CI-stone]: https://coachesinsider.com/volleyball/teaching-the-jump-set-with-jim-stone-univ-of-denver
[CI-bert]: https://coachesinsider.com/volleyball/blocking-hands-techniques-and-positioning-with-bob-bertucci-sacred-heart-univ
[FORMAN]: https://coachingvb.com/blocker-training-get-those-thumbs-up/
[VXL]: https://volleyballxl.com/skills/blocking/
