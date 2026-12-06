# Technique audit 3 of 3: stance, movement, jump and landing

The "stance, movement, jump and landing" slice of the real-technique audit (`PROMPT.md` in this folder). It covers the
code at `d4cfc4c`. Attack and serves, set and block, and dives are other reports; they are not repeated here.

**Moves covered:** Ready and the bump Stance, the split step, the shuffle / side-step and the backpedal, the run and
sprint, the idle and its breath, the generic jump take-off, the airborne poses, the landings, and the hand-over between
standing and moving.

**How to read it**
- Each source has a bracketed code such as `[FIVB]`. The code links to the URL, and every URL is in the sources table
  (§13) with its grade: **A** = federation, peer-reviewed, or an elite coach in their own words; **B** = an established
  coaching source; **C** = a general site.
- **[I]** marks my own inference or geometry. It is not a sourced claim.
- Quotes are as the fetch tool returned them from each page; none was checked against a printed copy.
- **Ours** gives `file:line` and the key values. Pose numbers come from an offline forward-kinematics (FK) model (see
  Method). **Nothing here is verified in Studio.**
- **Priority** is how visible the fault is from the gameplay camera, which sits behind and above the player (12 studs
  back, 15° down in `t180-7-side-gameplay-p4.jpg`): **P1** seen constantly, **P2** seen every rally, **P3** seen
  sometimes or only from the side, **P4** barely seen. From that camera, head height, stance width, sideways splay and
  the arms beside the torso read well. Front-to-back bends (knee angle, trunk lean) read weakly: only 17–29 % of the leg
  length shows (`MOTION_POSE_DESIGN.md` finding 3).
- Everything proposed is **cosmetic**: no movement speed, jump physics, timing or root change.

**Method**
- I read the prompt, the four older research notes, `ANIM_BALL_CONTROL.md`, `ANIMATION_RESEARCH.md` §6, §8, §10.1,
  §10.4, the Config blocks, `BodyAnimator`, `RunCycle`, `LocomotionMath` and T-180 / T-181 / T-182 / T-185 / T-186.
- **FK model.** The earlier agent's `rig.py` only covers legs and arms for the receive, so I wrote a full-body port of
  `tests/RigFK.luau` (T062 joints and sizes), `PoseMath.toCFrame` and `PoseMath.footPlant` in Python
  (`fk.py`, `poses.py`, `more.py`, `fit*.py` in the session scratchpad folder `stance_audit/`, not in the repo).
- **Validation.** The model reproduces numbers already on file:

  | check | on file | my FK |
  |---|---|---|
  | Ready: soles, trunk, knee, COM heel-to-toe | +0.07, 20°, 140°, 77 % (`MOTION_WEIGHT_BALANCE.md` §2, `ANIM_BALL_CONTROL.md` §2) | +0.07, 20°, 140°, 76 % |
  | Stance: trunk, knees, ankle width, stagger, COM | 32°, 132 / 138°, 2.285, 0.200, 55 % (`side-receive/our_build.md` §1; Config.luau:2130) | 32°, 132 / 138°, 2.29, 0.20, 56 % |
  | BlockReady: soles, COM | 0.00, 61 % (Config.luau:2439) | 0.00, 61 % |
  | Dip: soles, COM | −0.09, 42 % (Config.luau:2229) | −0.09, 42 % |
  | Landing: soles, foot spacing | −0.04, 1.62 (Config.luau:2292–2293) | −0.03, 1.62 |
  | Idle: foot spacing | 1.58 (Config.luau:2653–2656) | 1.58 |

  One difference: the FK head box tops out at 5.19 studs standing; Config's measured `CharacterHeight` is 5.089
  (Config.luau:3357). Percentages of body height below use 5.089; head drops are relative to the FK's own standing head.
- **Captures.** `a154-ready-diag-4.8.jpg` (too far to judge), `a139-stance-diag-fwd-right.jpg` (covered by hitboxes),
  `t181-landing-strip-side-stand-hop-block-spike.jpg`, `t180-7-side-gameplay-p4.jpg`, `t180-8-clipcam-p4-p5.jpg`,
  `runcycle-on-live.jpg`, `t172-idle-side-bottom.jpg`. There is **no capture** of a backpedal, a sideways move at walk
  speed, the split step, or a take-off strip.
- **Real-world scale.** Where a real speed helps, I assume a 1.80 m player, so 1 stud ≈ 0.354 m `[I]`: stance speed
  9.6 studs/s ≈ 3.4 m/s, walk 16 ≈ 5.7 m/s, sprint 24.4 ≈ 8.6 m/s.
- **Rig limit that shapes every verdict.** The legs are short: hip height 2.0 studs is 39 % of body height against about
  53 % in people. A knee bend that drops a person's head a long way drops ours a little, and "shoulder width" (joints
  2.0 apart) is as wide as a whole leg is long.

---

## 0. Key findings

1. **The run cycle plays for every direction of travel.** With shift lock on (the default) the body faces the camera,
   and any ground speed from 9.6 studs/s up plays the forward sprint. Backing up or side-stepping at walk speed shows a
   sprint leaning 44–48° *forward* while the body travels backward or sideways. Real players shuffle, cross over or
   backpedal and keep facing the ball.
2. **Ready stands almost upright.** The head is only 4 % lower than standing. The hands sit at chest height, 3.6 studs
   apart, and the soles float 0.07 stud. Real: knees clearly bent, weight forward, hands low in front.
3. **The split step fires on our own key press,** not on the opponent's contact, and it lands narrower and up to 0.20
   stud into the floor. Real sources disagree on whether to hop at all, but all agree on the moment: the opponent's
   contact.
4. **Landings are right in depth but narrow and quick.** Knee, hip and ankle angles match measured spike landings.
   The feet land 1.62 apart (narrower than the shoulders) and the low point comes at 0.11–0.13 s against about 0.2 s
   measured.
5. **The take-off extension plays after the body has left the floor.** The dip and the extended pose match measured
   jumps within about 12°. But a real jumper is fully extended *at* toe-off; ours leaves the floor still crouched and
   straightens over the next 0.10–0.15 s.
6. **The bump Stance sits back.** Shins are near vertical (4° / 9°), weight is mid-foot (56 %), and the soles sink 0.03
   and 0.12 stud. Real: knees over toes, weight on the balls of the feet.
7. **Three of the human's picks differ from real technique** (the sprint lean and straight limbs, the 0.4 s spike
   landing sink, the idle breath). They are flagged in §10 and left as decided.

---

## 1. Ready stance (ball live, standing)

Plays when a ball is live, the player is on the floor and slower than 8 studs/s (BodyAnimator.luau:941–948). Near the
net it is `BlockReady` instead, which belongs to the set-and-block report.

| phase | real technique | ours | verdict | fix (TUNE) | priority |
|---|---|---|---|---|---|
| Feet | "feet slightly wider than shoulders" `[VC-D]`; "Feet parallel or one foot in front of the other" `[FIVB]`; a wide base moves faster: goalkeepers dived fastest at a stance 75 % of leg length, and both 50 % and 100 % were slower `[IBR]` | Config.luau:2124 `Hips` (30, roll 24, yaw 3). FK: foot centres **2.19** apart = 1.1 × the shoulder joints (2.0) and 1.1 × our leg length | **Matches** the shoulder cue. In leg lengths it is wider than `[IBR]`'s best, which is the short-leg rig, not the pose `[I]` | none | — |
| Knees and depth | "Knees should be bent with fingertips placed in front of knees" `[FIVB]`; "knees are bent at a comfortable angle and … in line with the toes" `[VC-D]`; D-I passers end their preparation at knee 135° included, trunk 28° (`ANIMATION_RESEARCH.md` §1, Ridgway & Hamilton); goalkeepers prefer 58 ± 3° of knee flexion `[IBR]` | Config.luau:2118–2126: Root (−8; Y −0.15), Waist −12, Knees −40. FK: knee **140°** (40° flexion), trunk 20°, hips at 92 % of standing, **head only 4.0 % below standing**, soles **+0.07** (floating) | **Differs.** Too tall, and it floats. From behind it is hard to tell from Idle except by the arms | Root Y −0.15 → **−0.26**; `Hips` (30, 24) → **(34, 25)**; `Knees` −40 → **−50**. FK: knee 130° (50° flexion, between Ridgway's 45° and `[IBR]`'s 58°), shins 26° forward, soles **+0.01**, COM 80 %, head 6.1 % down, feet 2.13 apart. **Check DiveAnim first:** Ready Root *pitch* −9 already put the dive's first-frame shin into the floor (`ANIM_BALL_CONTROL.md` §3); this changes height, not pitch, but the row must be re-run | **P1** |
| Weight | "Body weight should be on balls of feet … placed forward as much as possible. Heels should not be on the floor" `[FIVB]`; "weight on the front of the feet" `[VC-D]`; "Weight on balls of feet" `[PVBC]` | FK: COM at **76 %** heel-to-toe; shins 20° forward | **Matches** | keep through the fix above (80 %) | — |
| Arms and hands | "Arms held at waist with hands extended" `[FIVB]`; "arms are bent in front of the body with the palms facing up" `[VC-D]`; "Elbows in, palms up" `[PVBC]`; "arms out and away from your body" (Watten) and "platforms are out early" (Stone) `[USAV-5]` | Config.luau:2121–2123: Shoulders (45, roll 10, yaw 10), Elbows 60, Wrists 10. FK: hands at **Y 2.88** (hips 1.85, shoulders 3.53: chest height), 1.62 ahead, **3.63 apart** (the arm centres are 3.0 apart) | **Differs.** Hands are high and flared wider than the body; the cue is waist height, elbows in | Shoulders → **(30, 5, −10)**, Elbows → **50**, Wrists 10. FK: hands at Y 2.44 (2.33 after the height fix: just above the hips), 1.54 ahead, **2.97 apart**, forearms 59° from vertical. The R15 arm joints are 3.0 apart, so 2.97 is as narrow as it goes without crossing the chest | **P2** |
| Trunk and head | "shoulders forward" `[VC-D]`; "Low Forward posture - shoulder over knees, knees over toes" `[PVBC]`; "Keep the head up and eyes on the ball" `[UVIC]` | FK: shoulders 0.24 stud ahead of the knees; knees 0.29 behind the toe tips; Neck +15 and the look-at layer | **Matches** (shoulders over knees). The R15 foot is 1 stud long with the ankle at its middle, so "knee over the toe tip" needs a 33° shin `[I]`; the fix above reaches 26° | none beyond the fix above | — |
| Facing | "your body should be turned to face the hitter" (Courtney) `[USAV-5]`; "Face the attacker" `[PVBC]` | The root faces the camera (Config.luau:1076; CharacterController.luau:127–128); the Neck looks at the ball (LookWeight 0.6) | **Can't tell.** It depends on where the player aims. It is the human's pick (a) in `side-receive/technique.md` §9 | none | — |

**Conflict to note.** `ANIM_BALL_CONTROL.md` §3 proposes `Ready.Shoulders.roll` 10 → 20 so the elbows show from behind
(a staging gain). Real technique says the opposite ("Elbows in"). Under "always prioritize real technique" the row
above wins. With the hands at ±1.48 and each hand part 1 stud wide, the hands still show either side of the 2-stud
torso from behind `[I]`.

---

## 2. Bump stance (`Stance`, receive held)

Plays while receive is held on the floor (BodyAnimator.luau:925–926). Movement speed is 9.6 studs/s
(Config.luau:163). The platform and arms belong to the receive research; this covers the legs and weight only.

| phase | real technique | ours | verdict | fix (TUNE) | priority |
|---|---|---|---|---|---|
| Depth | "Receivers should keep low postures"; serve reception "between the knees in a low position" `[FIVB]`; knee 135°, thigh 46°, trunk 28° at the end of preparation (`ANIMATION_RESEARCH.md` §1) | Config.luau:2130–2140. FK: knees **132 / 138°**, thighs 48 / 36°, trunk 32°, hips at 80 % of standing, head 10.8 % down | **Matches** the measured study for knee and trunk | — | — |
| Shins and weight | "shoulder over knees, knees over toes"; "Weight on balls of feet" `[PVBC]`; "Heels should not be on the floor" `[FIVB]`; hopping or drifting puts "the weight on your heals" and you can't react forward (Shibuya) `[USAV-S]` | FK: shins **4° / 9°** forward (near vertical); knees 0.56 / 0.46 behind the toe tips; COM **56 %** (mid-foot) | **Differs.** It sits back. T-181 already moved the Root pitch to −14 for this; the shins are what is left | `LeftHip` 62 → **66**, `RightHip` 50 → **60**, both `Knees` → **−62**, hip roll 24 → **26**. FK: knees 118 / 118°, shins **14° / 20°**, COM **65 %**, feet 2.20 apart; the hips, trunk, platform and hand height are unchanged (the Root does not move). The same change in `ReceiveContact` / `ReceiveEnd` is **not** needed (the foot pin holds the ankles) | **P3** (side view only) |
| Soles on the floor | planted, balanced: "they must make sure they're balanced, their feet are on the ground" (Stone) `[USAV-5]` | FK: left sole **−0.03**, right sole **−0.12** (in the floor); the two soles differ by 0.09 | **Differs.** Known in part (T-115 part 2) | the row above gives **+0.03 / −0.01** | **P2** (feet in the floor show from above) |
| Stagger | "Feet parallel or one foot in front of the other" `[FIVB]` | FK: left foot **0.20** ahead (`ANIMATION_RESEARCH.md` §10.2 "left / target-side foot forward"); the fix above gives 0.13 | **Matches** either way. The human's pick (b) asks for level feet in the side lean (T-205) | none here | — |

**Caution.** T-185 says the Stance legs are "at their limit": hips 72 / 60 with knees −62 / −55 failed Balance.spec
(−0.59). That set pushed the thighs forward and the hips back. The row above keeps the thighs where they are (46–52°)
and leans the shins, which moves the COM *forward* in my model `[I]`. It still has to pass Balance.spec, HitboxBody
and DiveAnim before it lands.

---

## 3. Split step

Plays once, additively, when the Stance hold starts, which is our own receive press (BodyAnimator.luau:1658–1659).
Keys: Config.luau:2297–2304 and 2878–2888.

| phase | real technique | ours | verdict | fix | priority |
|---|---|---|---|---|---|
| Cue | "Just before the hit, the defender drops their weight into the floor by doing a split step" `[VC-D]`; elite defenders are "timing split-steps with the contact of the attacker's swing on the ball" (Miret) `[AVCA-M]`; tennis returners leave the floor +9 ms and land +152 ms after the server's impact (Mecheri, in `ANIM_BALL_CONTROL.md` §1) | Our own key press. Nothing plays on the opponent's contact | **Differs.** Already found by `ANIM_BALL_CONTROL.md` §4 item 2 and noted in T-185; not built | Fire `SplitStep` when an opponent's Spike or Serve touch broadcast arrives and we are in Ready or Stance on the floor. The broadcast is the contact, so the landing falls 0.1–0.2 s after it, as measured. Keep the press cue only as the drop (no hop) | **P2** |
| Hop or no hop | **Sources disagree.** For: `[VC-D]`, `[AVCA-M]` ("the feet of these defenders are slightly off the ground"). Against: "By hopping around there is a moment of time where you don't have contact with the floor"; "on every contact by the opponent you are stopped and ready" (Shibuya) `[USAV-S]`; "Pre-Hop—Players need to have both feet on the ground when ball is contacted" is listed as an error `[PVBC]`; "Your feet should be stopped on contact" (Flick-Williams) `[USAV-5]` | SplitUp: Root +0.15, Knees +15. FK over Stance: the soles rise to **+0.16 / +0.04**; over Ready to +0.19 (Ready already floats 0.07) | **Differs in size.** What every source accepts is a small unweighting that is *down* by contact `[I]` | SplitUp Root +0.15 → **+0.08**, Knees +15 → **+8**. FK: soles lift 0.05–0.10 over the fixed Stance and 0.05 over the fixed Ready; the head rises 0.08. `ANIM_BALL_CONTROL.md` §3 proposed +0.12 / +12; go smaller | P2 |
| Landing | lower and loaded: "drops their weight into the floor" `[VC-D]`; players then "transition into a lower body posture to play the ball" `[AVCA-M]`; a wider base moves faster `[IBR]` | SplitDown: Root −0.1, Knees −10. FK over Stance: feet **2.20** apart (base 2.29: it lands *narrower*), soles **−0.12 / −0.20** (in the floor) | **Differs** | SplitDown: Root Y −0.1 → **−0.12**, `Knees` −10 → **−8**, add `Hips` **(pitch 6, roll 8)**. FK over the fixed Stance (§2): feet 2.37 (base 2.20), soles **+0.02 / −0.02**, knees 110°; over the fixed Ready (§1): feet 2.36 (base 2.13), soles 0.00, knees 122°. Over *today's* Stance it still sinks (−0.04 / −0.12), so land §2 first. (`ANIM_BALL_CONTROL.md` §3's −17 / hips 12 / roll 4 lands no wider: 2.28) | P2 |
| Length | about 0.14 s in the air for the tennis hop (Mecheri) | 0.12 s in all (0.04 up, 0.04 down, 0.04 back) | **Differs:** 2.4 frames up at 60 fps is a twitch | Duration **0.20** (0.07 / 0.13), as `ANIM_BALL_CONTROL.md` §4 | P2 |

---

## 4. Shuffle, side-step and backpedal

Two systems cover ground movement today:
- **The shuffle layer** (Config.luau:2077–2085; BodyAnimator.luau:1103–1175): a leg layer with planted-foot IK that
  knows the move direction. It only runs on the grounded holds (Stance, Ready, BlockReady, SetReady;
  BodyAnimator.luau:277–285).
- **The run cycle** (§5): the hold for everything else at 9.6 studs/s and above (RunCycle.luau:336–341 with
  LocomotionMath.luau:34–53: Animate's "Run" starts where speed / 16 × 1.25 ≥ 0.75).

A keyboard player moves at exactly 9.6 (receive held), 16 or 24.4 studs/s. Ready only exists below 8
(Config.luau:1852), so **Ready with shuffle legs is never held while moving**; it shows for a few frames at a stop.

| phase | real technique | ours | verdict | fix | priority |
|---|---|---|---|---|---|
| **Backward at walk speed** | "Step backward slowly, keep an eye on the ball, keep low" `[FIVB]`. Backward running is short-stepped: stride 2.50 m against 3.95 m forward, hip range 42° against 69°, knee range 83° against 117°, top speed 5.1 m/s = 70 % of forward `[ARATA]`. "Lower your hips and take short quick steps" (Borkowski) `[STACK]` | `holdTarget` ignores direction (BodyAnimator.luau:941–956; `RunCycle.pose(phase, params, leg)` takes none, RunCycle.luau:434). The body faces the camera (Config.luau:1076). So backing up at 16 studs/s plays the **forward sprint: trunk 44–48° forward, front thigh reaching 45–82° ahead**, while the body travels the other way. No capture exists | **Differs. The top fault.** It is not a pick: the human chose the sprint for running forward | **New hold "Move"** when the travel direction is more than about 50° off the facing: the Ready pose (after §1) with the arm weight floored at 0.6, legs from the shuffle layer, which already takes `shuffleForward` / `shuffleRight` (BodyAnimator.luau:1129–1131). Backward: add Root pitch +4 (trunk about 16°), keep the hips low. Small code in `holdTarget` + `GROUNDED_HOLDS` | **P1** |
| **Sideways at walk speed** | "Run to the side and stop by using a shuffle step"; "When players move to the side more than three steps, the cross-step is useful"; for serve reception "only use side step, not cross step" `[FIVB]`; "players must perfect the shuffle step so they can get their body behind the ball" (Stone) `[USAV-5]`; "Shuffle Low & Level"; "Crossing over during the shuffling movement" is a passing error `[PVBC]`. A sidestep and a crossover at 3.0 m/s load the legs about like running `[KUN]` | The same forward sprint, sliding sideways. Also a blocker moving along the net at 16 studs/s (`ANIM_DEFENSE_ATHLETIC.md` §2 saw Animate's run there; since `RunCycle` 1 it is ours) | **Differs. Same fault** | Same "Move" hold. Optional second step, the real long-move technique: a **crossover run** = the run cycle with the pelvis turned toward travel (Root yaw up to 45°), the Waist turned back up to §8's 40° so the chest stays on the look direction, and the lean cut to about −20 `[I]`. Ask the human first (§10) | **P1** |
| Shuffle: level and wide | "Shuffle Low & Level" `[PVBC]`; "When you move, your head bobs up and down" is the cost of extra movement (Shibuya) `[USAV-S]` | RootBob **0.06** stud (1.2 % of height); the feet never close past 0.8 × the stance width (PoseMath.luau:1645–1649); KneeLift 20 | **Matches** | none | — |
| Shuffle: cadence | elite sprint cadence is 4.63 steps/s at top speed `[CSCS]`. **No shuffle cadence number was found** (gap) | `CycleLength` 4 studs = 2 steps. At stance speed 9.6: **4.8 steps/s**. On SetReady at walk speed 16: **8 steps/s** `[I, not seen running]` | **Differs `[I]`:** faster than a sprinter's legs. `ANIM_BALL_CONTROL.md` §3 marked the cadence "unverified" | Cycle length by speed: `max(4, speed / 1.9)` studs → about **3.8 steps/s** at 9.6 (5.05 studs) and at 16 (8.4 studs). Keep the planted travel where `tools/shuffle_fit` put it: `StanceFraction` = 1.2 / cycle, `SideStanceFraction` = 0.6 / cycle. Re-run `tools/shuffle_fit` | **P2** |
| Shuffle: which foot first | "Straight & Simple First Step Toward Ball"; "First step in the wrong direction" is an error `[PVBC]`; "initiates movement with first step in the direction of the ball"; "Be careful not to take a step backwards in order to push forward" `[VC-D]`; the ball-side foot leads (`side-receive/technique.md` §1.2) | The shuffle phase is carried over, never reset (BodyAnimator.luau:1127), so the first foot to lift is whichever the old phase gives | **Can't tell** without a strip; arbitrary by construction `[I]` | When the layer starts from rest (`shuffleW` 0), set the phase so the travel-side foot swings first | P3 |
| Stop before contact | "run forward and stop in a low position"; "stop (braking foot work)" `[FIVB]`; "you need to be stopped on or before contact of the opposing attacker" (Courtney) `[USAV-5]` | See §9 | — | — | — |

---

## 5. Run and sprint

The human hand-picked this cycle on Dec 5 (picks `run-lean`, `run-on`, `run-on-2`; HUMAN.md:644, 654, 659). **It is
decided.** The table records what real technique says; the only fixes offered are outside the picks.

| phase | real technique | ours | verdict | fix | priority |
|---|---|---|---|---|---|
| Trunk lean | Accelerating: "upper body tilted forward"; at top speed "the torso straightens out into an upright position" `[WSPR]`. "By 20 m: sprinter should be nearly upright"; "shoulders stacked over hips over feet" `[CSCS]` | Config.luau:2003–2004, 2021–2022: Root −42 → −36, Waist −6 → −8. Trunk **48° → 44°** forward for the whole run, at every speed | **Differs.** Real running holds this lean only for the first steps | **None: the human's pick.** T-182's acceleration lean would add the real "more on the start" shape on top | P1 visible; decided |
| Legs | Knees flex through the swing: knee range about 117° in forward running `[ARATA]`; "midflight hip and knee flexion" `[CSCS]` | Config.luau:2006–2007: straight legs in the holds ("the R6 look", Config.luau:1964–1965); the knees only tuck in the 33 ms snap (`SwingTuck` 140) | **Differs** | **None: the clip's style, picked** | decided |
| Arms | Shoulder swing matched to the opposite hip, front to back `[WSPR]`; "Cue sagittal plane swing" `[CSCS]`. No elbow angle was sourced (gap) | Front arm bent 60–64° and low (shoulder 72 → 54); back arm **straight**, 60° behind and rolled out 20 (Config.luau:2008–2010, 2017) | **Differs** (the straight trailing arm) | **None: pick `run-on` set the front arm** | decided |
| Cadence and stride | Elite: 4.63 steps/s at top speed `[CSCS]`; 2.2–2.44 m per step (`MOTION_ROOT_FEET_SPACING.md` §1) | `StepTime` 0.267 s = **3.75 steps/s** at sprint, 6.51 studs per step (≈ 2.3 m at 1.80 m `[I]`); at walk 16: 3.0 steps/s, 5.3 studs | **Close** in absolute size; long for our short legs (3.3 leg lengths), as `MOTION_ROOT_FEET_SPACING.md` §2 said | none | — |
| **The same pose at walk speed** | A slower run is more upright and shorter-stepped (`MOTION_ROOT_FEET_SPACING.md` §1: runners lengthen the stride with speed) | The Run hold starts at 9.6 studs/s, so the default 16 studs/s move (no Shift held) shows the **full sprint pose**; only the rate drops (`RateExp` 0.5) | **Differs, and outside the picks' wording** ("Sprint lean", "New sprint") | **Ask the human** (§10): scale the lean and reach by `PoseMath.sprintWeight` so walk speed runs at about Lean −24 / −20 and sprint keeps −42 / −36 `[I]`. Do nothing until he answers | P1 |
| Direction | see §4 | forward pose for any direction | **Differs** | §4 | P1 |

---

## 6. Idle and the idle breath

Plays when no ball is live and the player is slower than 0.5 studs/s (BodyAnimator.luau:949–950). The breath is the
human's spec (Config.luau:1880–1899; picks `idle-breath-rise` 0.1, option (c) "rise from the legs").

| phase | real technique | ours | verdict | fix | priority |
|---|---|---|---|---|---|
| Pose | No volleyball technique applies between rallies. A relaxed stand does not lock the knees `[I]` | Config.luau:2657–2660: straight legs (knee 180°), feet 1.58 apart, arms hanging, symmetric | **Can't tell** against a source. Picks `idle-one-leg` and `idle-fidgets` (both "Yes", into T-186) already change it | With T-186's one-leg pose, give the free knee −8 and the standing knee −3 so neither locks `[I]` | P4 |
| Breath rate | A healthy adult at rest breathes "about 12 to 20 breaths per minute" `[HL]` = 0.2–0.33 Hz. After hard effort our own Recharge note uses about 40 / min (`ANIMATION_RESEARCH.md` §6) | `Rate` 0.75 Hz = **45 / min** at full stamina; `TiredRate` 1.1 Hz = 66 / min | **Differs:** a rested idle breathes like the end of a sprint | **None: the human's spec** (a SPIKED clip). Flagged in §10 | P3; decided |
| Where the rise comes from | Breathing lifts the chest and shoulders; the legs don't pump `[I]` | `LegRise` 0.1 stud from the knees; `WaistLift` 2° | **Differs** | **None: pick (c)** | decided |

---

## 7. Jump take-off (the generic jump: `Dip` → `Takeoff`)

The dip deepens with the charge while Space is held (0.5 s for full, Config.luau:183; BodyAnimator.luau:927–933). The
launch is instant on release; the `Takeoff` one-shot starts on the Jumping state, so it plays in the air
(BodyAnimator.luau:27–28, 760–769). The spike approach and block jump are the other reports'.

| phase | real technique | ours | verdict | fix (TUNE) | priority |
|---|---|---|---|---|---|
| Countermovement depth | Lowest point of a countermovement jump with arm swing, included angles: knee **81 ± 16°**, hip **75 ± 15°**, ankle **84 ± 9°** `[MCN]`; elite volleyball players: knee 72°, hip 79°, ankle 78° `[VAV]`. FIVB block ready: "100 to 110 degree angle at knees" `[FIVB]` | Config.luau:2228–2239 at full charge. FK: knee **90°**, hip (thigh to trunk) **80°**, shins 10° forward (ankle ≈ 80°), trunk 38°, hips at 58 % of standing, soles −0.09 | **Matches** (inside one SD on all three) | none | — |
| Arms in the dip | Shoulder **−67 ± 26°** (extension) at the back of the swing `[MCN]` | `Shoulders` pitch **−65**, roll 20 | **Matches** | none | — |
| How long the dip takes | Preparatory 0.42 s + braking 0.16 s = about **0.58 s** before the push `[VAV]` | The charge: **0.5 s** to full. A tap has almost no dip (25 % depth, Config.luau:1856) | **Matches** at full charge. A tap jump of 7 studs with no countermovement is gameplay (instant jumps); not changeable | none | — |
| **The push (triple extension)** | The push takes **0.286 ± 0.048 s** on the floor `[VAV]`. At the instant of take-off: knee **174°**, hip **172°**, ankle **137°** `[MCN]`: the legs are straight and the ankles pointed *as the feet leave* | Config.luau:2812–2828: from the launch frame, hips 0 → 0.10 s, knees 0.03 → 0.13, ankles 0.06 → 0.15 (QuadOut). The root leaves at about 50–72 studs/s (Config.luau:1950 gives 72.3 for the highest jump), so the body is roughly 5–8 studs up by the time the legs are straight `[I]`. No take-off strip is on file | **Differs.** The end pose is right; it arrives late. The launch time can't move (gameplay), so the drawn legs can only catch up faster | `OneShots.Takeoff`: Delays `Knees` 0.03 → **0.01**, `Ankles` 0.06 → **0.02**; Ends: add `Hips` **0.04** and `Root` **0.04**, `Knees` 0.13 → **0.05**, `Ankles` 0.15 → **0.06**; the arms keep 0.15. At 60 fps the legs are straight by frame 3–4. Same in `BlockTakeoff`. Check AngleSpikes: a 90° knee in 3 frames is 30° a frame | **P2** |
| Ankles at take-off | ankle **137 ± 12°** = about 47° of plantar flexion `[MCN]` | `Takeoff.Ankles` **−35** (Config.luau:2256) | **Close** (12° short; inside §8's −60) | −35 → **−45** | P4 |
| Arms at take-off | Shoulder **103 ± 37°** at the instant of take-off `[MCN]`; the arm swing adds 0.086 m `[LEES]` to 0.143 m `[VAV]` of jump height, and "upward arm movement began at about 76 % of the total takeoff time" `[VAV]` | `Takeoff.Shoulders` 148 reached at 0.15 s after launch | **Matches** in order: the arms are still rising as the feet leave | none | — |
| Feet apart | — (the human's rule: never below 1.4, T-056) | FK: 1.57 | per the rule | none | — |

---

## 8. Airborne poses and landings

Airborne (no spike, block or set): `PoseMath.flightPose` blends `FlightRise` → `Airborne` → `FlightFall` by vertical
speed (Config.luau:1949–1956, 2258–2285). Landing: the `Landing` / `BlockLanding` one-shot, scaled by impact speed
(Config.luau:1722–1727, 2286–2295, 2829–2841; BodyAnimator.luau:1580–1595).

### 8.1 Falling and first contact

| phase | real technique | ours | verdict | fix (TUNE) | priority |
|---|---|---|---|---|---|
| Legs at first contact | Spike landings, at initial contact: knee flexion **15.3° / 12.8°** (men / women), hip 17° / 9.5°, ankle 27.6° pointed `[HSI]`; two-leg spike landings: knee 20.7°, hip 20.0°, ankle 8.6° pointed `[XU]`. The injury-screen ideal is more: under 30° of knee flexion at contact is scored an error `[LESS]` | `FlightFall` (22 / −36 / −12) blended by fall speed. FK at touchdown from a 7–14.8 stud jump `[I]`: knee **31–36°**, hip **18–22°**, ankle **12–16° pointed** | **Matches** (hip, ankle), and the knee sits on the safe side of `[LESS]` | none. (T-184 plans "FlightFall gets straighter legs": don't go under 30° of knee) | — |
| Feet apart at contact | "Feet narrower than shoulder width at contact" is an error, and so is wider `[LESS]`; "Land on two feet"; "Landing on one leg" is an error `[PVBC]`; a one-leg spike landing loads 5.08 BW against 3.31 BW on two `[XU]` | Two feet, always. FK: foot centres **1.63** apart in the fall, **1.62** in the Landing key; the shoulder joints are 2.0 apart | **Differs:** narrow by about 0.4 stud | `FlightFall.Hips.roll` 11 → **17**; `Landing` and `BlockLanding` `Hips.roll` 17 → **24**. FK: 1.86–1.96 apart at touchdown, 1.86 in the key, knees 1.67 apart, soles −0.01. **This passes T-056's upper figure** (1.7, "hip-to-shoulder width"); it is still inside the shoulders. Tell the human | **P2** (width reads from behind) |
| Toes first | "Foot lands heel-to-toe or flat at contact" is an error: the landing is toe-to-heel `[LESS]`; peak force comes about 50 ms after contact `[XU]` | The foot plant levels both feet on the first landing frame (`FootPlant = true`, Config.luau:2832) | **Differs,** for about 3 frames | Let the ankles keep the fall's pointed pitch for the first **0.04 s**, then ease the foot plant in (small code: a plant weight on the Landing shots) | P4 |

### 8.2 The absorb and the recovery

| phase | real technique | ours | verdict | fix (TUNE) | priority |
|---|---|---|---|---|---|
| Depth at the low point | Spike landings, peak: knee **73.3° / 70.7°**, hip 57.9° / 34.6°, ankle dorsiflexion 17.9° / 26.9° `[HSI]`; two-leg spike landings: knee **99.8 ± 17.6°**, hip 74.3°, ankle 34.3° `[XU]`. Soft landings average 117° of knee flexion and stiff ones 77°, split at 90° `[DEV]`. Flexing under 45° more after contact is an error `[LESS]` | `Landing` key: knee flexion **75°** (105° included), hip 70, ankle +20, Root dip 0.5, trunk 15°, soles −0.03, COM 45 %. `LandScale` 0.4–1.3 sizes it: Root dip 0.2 (hop) / ~0.5 (block) / 0.65 (spike) | **Matches** measured spike landings; between `[DEV]`'s stiff and soft | none. A softer look for the biggest landings is the human's "slow sink" pick (T-184) | — |
| Time to the low point | Initial contact to peak knee flexion: **197 ± 33 ms** on two legs `[XU]` | Key at 0.08 s with delays: ankles done at 0.08, knees 0.11, hips / Root / Waist **0.13** (Config.luau:2836–2840) | **Differs:** about 1.6× too quick | Key t 0.08 → **0.12**; Ends `Knees` 0.11 → **0.16**, `Hips` / `Root` / `Waist` 0.13 → **0.19**; Duration 0.35 → **0.41** so the rise keeps its 0.22 s. The same in `BlockLanding`. Spike landings: the pick's 0.4 s wins (§10) | **P2** |
| Order of the joints | Distal to proximal: ankle, then knee, then hip (`ANIMATION_RESEARCH.md` §9); the hip and trunk must keep flexing after contact `[LESS]` | Delays: ankles 0, knees 0.03, hips / Root / Waist 0.05 | **Matches** | keep the order in the re-time | — |
| Knees over feet | "Patella center medial to midfoot" is an error `[LESS]` | FK: knees 1.48 apart over feet 1.62 (ratio 0.91); 0.90 at the wider fix | **Close.** The R15 leg bends in the foot's plane (§11 rule 2) | none | — |
| Trunk | "Trunk vertical or extended on hips at contact" is an error; the trunk should flex further `[LESS]`. **No trunk angle was found** (gap) | Trunk 0° in the fall, **15°** in the key; the strip shows the hop landing nearly upright (`t181-landing-strip…jpg`, second figure) | **Can't tell** the size; the direction is right | Optional `[I]`: Root −10 → −14, Waist −5 → −10: trunk 24°, COM 59 %, shoulders over the knees, soles −0.06 (re-fit Root Y by +0.03) | P3 |
| Forward carry | Elites touch down still moving forward at 1.0–1.8 m/s (`MOTION_WEIGHT_BALANCE.md` §1) | none: the key is upright in the travel plane | **Differs** | T-182 (acceleration lean) covers it; no new work | P3 |
| Block landing arms | "tuck the arms in front and land on both feet" (`ANIM_DEFENSE_ATHLETIC.md` §1) | `BlockLanding` shoulders 75, elbows 80 | **Matches** | none | — |

---

## 9. Standing ↔ moving

| phase | real technique | ours | verdict | fix | priority |
|---|---|---|---|---|---|
| First step | "Work on strong and dynamic first step toward the ball" `[PVBC]`; "the best defenders read the action and make one move to the ball" (Stone) `[USAV-5]`; the short-ball reaction is "taking a step toward it", not a step back first `[VC-D]` | The Humanoid is at full speed at once. Ready → Run is a 0.12 s cross-fade (`BlendIn`, Config.luau:1666); Ready's arms fade out linearly by 8 studs/s (BodyAnimator.luau:944). No first-step pose, no lean from acceleration | **Differs.** Known: T-182 | T-182 as written. With §4's "Move" hold, the arms keep at least 0.6 of Ready while shuffling, so the platform stays "out early" (Stone) `[USAV-5]` | P3 |
| Stopping | "stop by using a shuffle step"; "stop (braking foot work)"; "Start and stop footwork" drills `[FIVB]`; "Your feet should be stopped on contact and your posture should be balanced" (Flick-Williams) `[USAV-5]`; "If you can stay still and balanced while the opponent is attacking" (Shibuya) `[USAV-S]` | Run → Ready or Idle is a 0.15 s cross-fade (`BlendOut`, Config.luau:1667). The shuffle legs settle in 0.15 s. No braking step; the feet are not pinned through the blend `[I]` | **Differs** | Add to T-182: on a stop from ≥ walk speed, a 0.18 s additive "brake" (Root pitch +6, knees −12, Root Y −0.08) with the feet pinned where they stop (`PinFeet`), ending in Ready `[I]` | P3 |
| Staying low while moving | "Shuffle Low & Level" `[PVBC]`; "Lower your hips and take short quick steps" `[STACK]`; but Miret: defenders wait in "a high athletic position" with "hips … loaded" and "drop their hips" to low balls rather than bending at the waist `[AVCA-M]` | Stance keeps its height while shuffling (hips 1.60). Ready → Run stands the hips up to the run's straight legs | **Matches** in Stance; the rest follows §4 | §4 | — |

---

## 10. Conflicts with the human's picks

None of these is changed by this report.

| pick | what he chose | what real technique says | what I propose |
|---|---|---|---|
| `run-lean`, `run-on`, `run-on-2` (HUMAN.md:644, 654, 659) | The sprint: trunk 44–48° forward, straight legs, a low bent front arm, a straight back arm | A lean like that only in the first steps; "nearly upright" by 20 m `[CSCS]`; knees bend through the swing `[ARATA]` | **Keep the pick.** Two things sit outside its wording and need his answer: (1) the sprint also plays for backward and sideways travel (§4, a fault either way); (2) it plays unchanged at walk speed 16 (§5) |
| `spike-landing` "Slow sink (SPIKED-like)", about 0.4 s to the low point (TASKS.md:1667) | A slow sink after a spike | 197 ± 33 ms to peak knee flexion `[XU]` | **Keep the pick for spikes.** Use the measured ~0.2 s for every other landing (§8.2) |
| `idle-breath-rise` 0.1 and option (c), the T-059 spec (HUMAN.md:536, 623) | 0.75 Hz, rising from the legs | 12–20 breaths a minute at rest `[HL]`; the chest breathes, not the legs `[I]` | **Keep the pick** |
| T-056 "legs apart in the air", spacing 1.5–1.7 (`ANIMATION_RESEARCH.md` §10.4) | Feet hip-to-shoulder width in the air | Shoulder width at landing contact `[LESS]` | Landing 1.62 → 1.86 goes past his 1.7 figure but stays inside the shoulders (2.0). **Ask before landing it** |
| Side-receive pick (a), "keep the body looking where the player's camera is … have the legs be the ones that move" (T-205) | Chest square to the look | A crossover turns the hips to travel and keeps the shoulders to the ball `[FIVB]` | The optional crossover run (§4) turns the pelvis only, chest square: in the spirit of the pick, but **ask** |

---

## 11. Ranked faults

Ranked by how often and how clearly the gameplay camera shows them.

| # | fault | where | priority |
|---|---|---|---|
| 1 | **The forward sprint plays for backward and sideways travel** (trunk 44–48° forward while moving the other way) | BodyAnimator.luau:941–956; RunCycle.luau:336–341 | P1 |
| 2 | **Ready is nearly upright** (head 4 % down), hands at chest height and 3.63 apart, soles float 0.07 | Config.luau:2117–2127 | P1 |
| 3 | **Split step on the wrong cue;** lands narrower (2.20 vs 2.29) and 0.12–0.20 into the floor | BodyAnimator.luau:1658–1659; Config.luau:2297–2304, 2878–2888 | P2 |
| 4 | **Landings land narrow** (1.62; shoulders 2.0) **and reach the low point in 0.11–0.13 s** (real ≈ 0.20 s) | Config.luau:2282, 2292, 2829–2841 | P2 |
| 5 | **The take-off's leg extension plays after launch** (0.10–0.15 s in the air; real: straight at toe-off) | Config.luau:2812–2828 | P2 |
| 6 | **Shuffle cadence too fast** (4.8 steps/s in Stance, 8 on a moving SetReady `[I]`) and the lead foot is arbitrary | Config.luau:2078; BodyAnimator.luau:1127 | P2 |
| 7 | **Stance soles in the floor** (−0.03 / −0.12) **and shins vertical** (4° / 9°), weight mid-foot | Config.luau:2129–2140 | P2 (soles) / P3 |
| 8 | **No first step and no braking step;** Ready's arms vanish by 8 studs/s | BodyAnimator.luau:944; Config.luau:1666–1667 | P3 |
| 9 | The sprint pose at walk speed (question for the human) | RunCycle.luau:336–341 | P1 if he agrees |
| 10 | Landing feet go flat on frame 1 (no toe-to-heel); take-off ankles 12° short | Config.luau:2832, 2256 | P4 |
| — | Sprint lean and limbs, idle breath, spike sink | picks | decided |

**What already matches real technique** (leave alone): the dip's knee, hip, ankle and arm angles; the dip's 0.5 s; the
legs at first contact; the landing's depth and joint order; two-foot landings; the Ready weight (76 %); the Stance
knee and trunk angles; the shuffle's level head and wide feet.

---

## 12. Mapping onto tasks

| task | add | rows | Studio check |
|---|---|---|---|
| **New task: direction-aware movement** (faults 1, 6, 9) | The "Move" hold for travel more than ~50° off the facing (Ready pose, arm weight ≥ 0.6, shuffle legs); cycle length by speed; the lead foot on a start. Crossover run only if the human says yes | hold = Move for local velocity at 90° and 180°, Run at 0° and ±45°; planted-foot slide ≤ 0.1 stud at 9.6 and 16 studs/s, forward / back / side / diagonal (`tools/shuffle_fit`); cadence ≤ 4 steps/s; the first swinging foot is the travel-side one | Gameplay camera and side, 60 fps: back up, strafe left and right, and a diagonal at walk speed, before and after |
| **T-185** (ball control; already holds the split step) | §1's Ready height and arms (replaces its `Shoulders.roll` 20); §3's cue, smaller hop, wider landing | Ready soles within ±0.02; DiveAnim's first frame; Balance margin; hands 2.2–2.5 high and ≤ 3.0 apart; split-step soles ≥ −0.02, landing width ≥ base | Ready from the gameplay camera at −15 / −30; a split-step side strip at 60 fps timed against an opponent's spike |
| **T-115** (balance fixes, parked) | §2's Stance legs (soles +0.02 / −0.02, shins 14 / 19°) | Balance.spec, HitboxBody, DiveAnim; receive foot-pin row unchanged | Stance side capture, hitboxes off |
| **T-181** (landings) | §8: roll 24 / FlightFall roll 17 (after the human's OK on T-056); the 0.12 / 0.16 / 0.19 re-time, Duration 0.45; the 0.04 s toe-first delay | landing soles ≥ −0.05 at every `LandScale`; foot spacing 1.8–1.9 at contact; low point at 0.19 ± 0.02 s; no joint still for 2+ frames | The hop / block / spike strip again, plus a rear view for width |
| **T-184** (attack; already holds Takeoff) | §7's leg timing in `Takeoff` and `BlockTakeoff`; ankles −45. Keep FlightFall's knee ≥ 30° | legs within 5° of the Takeoff key by 0.06 s; AngleSpikes; Flight rows | A take-off side strip at 60 fps, tap and full charge |
| **T-182** (acceleration lean) | §9's brake step with pinned feet | as written, plus foot drift ≤ 0.05 during the stop | as written |
| **T-186** (idle fidgets, one-leg idle) | soft knees in the one-leg pose | as written | as written |

**Questions for the human** (to go through HUMAN.md, not decided here):
1. Backing up and side-stepping currently play the forward sprint. Replace them with a shuffle / backpedal look? (Recommended: yes.)
2. For long sideways moves, also try a crossover run (hips turned, chest square)?
3. Should the walk-speed run be more upright than the sprint, or keep the same pose?
4. Landings 1.86 wide (shoulder width) instead of 1.62: OK past the 1.7 figure?

---

## 13. Gaps and pages that could not be read

**Gaps (no number found; nothing invented):**
- Lateral shuffle step frequency, step length and top speed. `[KUN]` tested a fixed 3.0 m/s and reports forces only.
- Trunk angle at landing, and the ready stance's hip, ankle and elbow angles in volleyball defence (only Ridgway &
  Hamilton's passing numbers, already in `ANIMATION_RESEARCH.md` §1).
- A sprint elbow angle and thigh angles from a primary source.
- Split-step height and timing measured in volleyball (the only timing is tennis, Mecheri).
- Landing joint angles for block landings: `[GAR]` gives them only in a figure.
- A real backpedal's trunk angle.

**Fetch failures:**
- Human Kinetics excerpts ("Correct positioning key to volleyball defense", "Transition"): the pages returned
  unrelated excerpts.
- Becky Schmidt, *Volleyball: Steps to Success* (a university-hosted PDF): login page.
- Coaches Insider, Gimmillaro "Teaching the ready position": video only, no text.
- Gold Medal Squared "step hop": gated; one line of text.
- NCBI Bookshelf NBK537306 (respiratory rate): a bot check; the figure is quoted through `[HL]`, which cites it.
- Feltner et al. (arm swing, a course-hosted PDF): not found.
- Salci 2004 (landing, men vs women): abstract page without numbers.
- Cefai 2024: abstract only, no timing numbers.
- FIVB manual: read to character 200 000 of 252 021; the last part (after blocking) was not read.

**Not checked in Studio:** everything. In particular no capture exists of faults 1, 3, 5 and 6; they come from the code
and the FK.

---

## 14. Sources

| code | source | grade | used for |
|---|---|---|---|
| `[FIVB]` | FIVB Coaches Manual, ch. VI (postures, movement, reception, block posture) | A | ready posture, footwork, low postures |
| `[VC-D]` | Volleyball Canada, *Defense – Basic* skill description (the same text is on Volleyball Ireland's LTPD defence card `[VI]`) | A | ready posture, split step, first step |
| `[USAV-5]` | USA Volleyball, *Five tips for better backcourt defense* (Watten, Courtney, Flick-Williams, Stone, in their own words) | A | stopped at contact, arms out, shuffle |
| `[USAV-S]` | USA Volleyball, Ken Shibuya, *Becoming good in bad situations, part 2* ("Sit still on defense") | A | still at contact, weight on heels |
| `[AVCA-M]` | Jim Miret, *Defense: getting out of our own way* (AVCA *Coaching Volleyball*, via Coaches Insider) | A | split step timed to the attacker's contact |
| `[PVBC]` | PVBC *Coaching Keys* (a club handbook; no named coach) | B | cue lists and common errors |
| `[STACK]` | Stack, *Movement tips from USA Volleyball* (Patrick Borkowski, U.S. women's team strength coach) | B | low hips, short quick steps |
| `[UVIC]` | UVic unit plan, *Ready position cues* | C | basic cues |
| `[HSI]` | Hsieh & Huang 2012, ISBS: sagittal biomechanics of the spike landing, 8 men + 8 women | A | landing angles at contact and peak |
| `[XU]` | Xu et al. 2021, *Applied Sciences* 11:130: one-leg vs two-leg spike landings, 12 men | A | landing angles, 197 ms to peak, force timing |
| `[GAR]` | Garcia et al. 2022, *BMC Sports Sci Med Rehabil* (PMC9188216): block and spike landings | A | forces only (angles are in a figure) |
| `[DEV]` | DeVita & Skelly 1992, *Med Sci Sports Exerc* (abstract): soft vs stiff landings | A | 117° / 77°, the 90° split |
| `[LESS]` | Padua et al. 2015, *J Athl Train* (PMC4527442), Landing Error Scoring System items | A | safe-landing criteria |
| `[MCN]` | McErlain-Naylor, King & Pain 2014, *J Sports Sci*: countermovement jump with arm swing, 18 men | A | joint angles at the low point and at take-off |
| `[VAV]` | Vaverka et al. 2016, *J Hum Kinet* (PMC5260575): arm swing in elite volleyball players' jumps | A | phase times, low-point angles |
| `[LEES]` | Lees, Vanrenterghem & De Clercq 2004, *J Biomech* (abstract) | A | arm-swing gain |
| `[IBR]` | Ibrahim et al. 2019, *Front Sports Act Living*: goalkeeper preparatory posture (another sport) | A | stance width and knee angle vs movement time |
| `[KUN]` | Kuntze, Sellers & Mansfield 2009, *J Sports Sci Med*: sidestep vs crossover at 3.0 m/s | A | sidestep / crossover loads |
| `[ARATA]` | Arata, *Kinematic comparison of high speed backward and forward running* (30 runners; a university-hosted report) | B | backward running numbers |
| `[CSCS]` | Achievable CSCS study notes on sprint technique (a secondary summary) | C | sprint posture, cadence |
| `[WSPR]` | Wikipedia, *Biomechanics of sprint running* | C | lean in acceleration vs top speed |
| `[HL]` | Healthline, *Normal respiratory rate* (cites NCBI Bookshelf) | C | resting breathing rate |

Carried from older notes without a new fetch: Ridgway & Hamilton (forearm-pass angles, `ANIMATION_RESEARCH.md` §1);
Mecheri et al. (tennis split-step timing, `ANIM_BALL_CONTROL.md` §1); the ISBS landing velocities
(`MOTION_WEIGHT_BALANCE.md` §1).

[FIVB]: https://www.fivb.com/wp-content/uploads/2024/03/FIVB_Coach_Manual_EN.pdf
[VC-D]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Defense_Basic_for_e_module_skill_description_copy.pdf
[VI]: https://www.volleyballireland.com/wp-content/uploads/2020/12/LTPD-Defence-card.pdf
[USAV-5]: https://usavolleyball.org/resource/five-tips-for-better-backcourt-defense/
[USAV-S]: https://usavolleyball.org/resource/becoming-good-in-bad-situations-part-2/
[AVCA-M]: https://coachesinsider.com/volleyball/defense-getting-out-of-our-own-way
[PVBC]: https://cdn1.sportngin.com/attachments/document/30c4-2861827/PVBC_-_Coaching_Keys.pdf
[STACK]: https://www.stack.com/?p=90934
[UVIC]: https://web.uvic.ca/~thopper/Unitplan452/netwall2000/Larry%20&%20Jen/Gametasks/Cues/ReadyPositionCues.html
[HSI]: https://ojs.ub.uni-konstanz.de/cpa/article/view/5322/4893
[XU]: https://www.mdpi.com/2076-3417/11/1/130
[GAR]: https://pmc.ncbi.nlm.nih.gov/articles/PMC9188216/
[DEV]: https://read.qxmd.com/read/1548984/effect-of-landing-stiffness-on-joint-kinetics-and-energetics-in-the-lower-extremity
[LESS]: https://pmc.ncbi.nlm.nih.gov/articles/PMC4527442/table/i1062-6050-50-6-589-t01
[MCN]: https://repository.lboro.ac.uk/articles/Determinants_of_countermovement_jump_performance_a_kinetic_and_kinematic_analysis/9617123/files/17264789.pdf
[VAV]: https://pmc.ncbi.nlm.nih.gov/articles/PMC5260575
[LEES]: https://pubmed.ncbi.nlm.nih.gov/15519601/
[IBR]: https://pmc.ncbi.nlm.nih.gov/articles/PMC7739625
[KUN]: https://www.jssm.org/jssm-08-1.xml-Fulltext
[ARATA]: https://pages.uoregon.edu/btbates/backward/alan2.htm
[CSCS]: https://app.achievable.me/study/cscs/learn/program-design-and-technique-for-speed-and-agility-training-sprinting
[WSPR]: https://en.wikipedia.org/wiki/Biomechanics_of_sprint_running
[HL]: https://www.healthline.com/health/normal-respiratory-rate
