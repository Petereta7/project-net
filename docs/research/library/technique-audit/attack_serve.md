# Technique audit: attack and serve (spike, feint / tip, float serve, jump serve)

Research 1 of 4, agent 1 of 3 (`PROMPT.md` in this folder). It checks the built spike, feint, float serve and jump
serve against real volleyball technique, phase by phase. It builds on `ANIM_ATTACK.md` (R3) and does not repeat it:
R3 asked "does the pose read?", this asks "is the pose what a real player does?". Set, block, stance, movement and
landings-in-general belong to the other two agents.

**How to read it**
- Each source has a bracketed code such as `[R10]`, a reference link to its URL. §9 lists every source with its grade:
  **A** = federation, peer-reviewed, or an elite coach in their own words; **B** = established coaching site, or an
  elite coach paraphrased by an editor; **C** = general.
- **[I]** marks my own inference or geometry. **FK** marks a number from my offline rig model (below). Nothing here
  was run in Studio or in lune.
- **Verdict:** matches / differs / can't tell.
- **Priority** = how visible the fault is from the gameplay camera (behind and above the player):
  **High** = seen on every spike or serve; **Med** = visible but brief, or mostly seen by other players;
  **Low** = hidden by the body from behind, or 1–3 frames long.
- Right-handed hitter throughout (the build is right-handed). "Ours" cites `src/shared/Config.luau` unless a file is named.

**Method**
- Read `Anim.Poses`, `Anim.OneShots`, the dials at Config.luau:1702–1727 and 1853–1856, and the hold / layer logic in
  `BodyAnimator.luau`.
- **Rig model.** The earlier agent's `rig.py` only covers the receive (arms, legs, receive body). Its rotation order
  and side signs match `PoseMath.luau:728–775` and its rig table matches `tests/RigFK.luau:53–69`, so I reused those
  conventions in a full-body FK: `audit/fk.py`, `m2.py` in the session scratchpad (not in the repo).
- **Validation.** It reproduces five numbers already on record: cocked `elbowUp` 0.20 and "right shoulder 0.68 below
  the left" (ANIM_ATTACK.md:87), cocked feet 1.68 apart (Config.luau:2331 says 1.682), contact shoulders −0.09 and
  hand 0.55 above the head centre (ANIM_ATTACK.md:105).
- **Arm angles** are measured on the limb parts' long axes, not joint to joint (the R15 upper arm hangs 0.5 stud
  outboard of its joint, which adds ~34° to a joint-to-joint reading).
- **Head top.** My head top is the Head part's box top, 5.19 studs standing. Config.luau:3357 lists 5.089, so "hand
  above the head top" numbers may be 0.1 stud pessimistic.
- **Scale [I].** 5.09 studs ≈ a 1.80 m player, so 1 stud ≈ 0.35 m.
- **Captures viewed:** `t078-backview-6.jpg`, `t162-1-spike-hitstop-strip.jpg`, `t194-pair-game-full.jpg`,
  `t194-windup-game-crop.jpg`, `t173-aimturn1-spikes-at-contact-close.jpg`, `t181-landing-strip-…jpg`. There is no
  capture of any serve pose, of the approach dip while moving, or of the feint.

---

## 0. Key findings

1. **There is no approach.** While Space is held the root keeps moving at walk or sprint speed
   (`CharacterController.luau:620–631`) and the legs hold one static crouch: `JumpCharge` is not in `SHUFFLE_HOLDS`
   (`BodyAnimator.luau:296`). The body skates up to 12 studs in a squat. Real hitters take a long, low, heel-first
   right step and a short quick left step, and that step-close is the jump.
2. **The contact has no reach.** At `SpikeAction` the hitting hand is level with the top of the head (FK −0.04), the
   arm is in line with the trunk (162°, real 130° `[R10]`) and the shoulders are level. From the gameplay camera
   nothing rises above the head on the contact frame (`t194-pair-game-full.jpg`, both `t0` frames).
3. **The cocked elbow is dropped.** The elbow is 0.20 below the hitting shoulder and the wrist 0.77 below the
   forehead. In the Olympic-level classification every arm swing that stops in a cocked position has the elbow at or
   above the shoulder `[GT22]`; "don't drop your elbow" is the fault coaches name first `[KES1]`.
4. **The approach plant floats (FK).** With `Approach` added, the left sole is 0.28–0.33 stud above the floor at
   every dip depth, and both knees are at 90° where measured players show ~90° on the hitting side and ~118° on the
   other `[F19]`.
5. **Three human picks sit against real technique** and need his call (§7): the knees-to-chest tuck, the one-frame
   whip, and the slow-sink landing.
6. **Float serve:** the toss, cock and contact poses are close to real. The preparation (hitting hand back *before*
   the toss) and the finish (hand stays high, palm to target) are not.
7. **Jump serve:** the toss is a standing two-hand chest push with the left foot forward; real servers step into
   the toss, right foot first. T-184's planned swap to `ServePunch` would turn a topspin jump serve into a jump
   float; that is wrong for the spike-hit serve (§4).

---

## 1. Spike

### 1.1 Table

| # | phase | real technique | ours | verdict | fix (key numbers) | priority |
|---|---|---|---|---|---|---|
| S1 | **Approach steps** | 3 or 4 steps, "slow–quick–quick" `[UCAL]`; the last two are the fastest `[NEV]`. Second-to-last (right) is "fast, long, and low"; the last (left) is "short and quick" and turns the run into a vertical jump `[NEV]`. Measured: approach speed 2.9–3.75 m/s, orientation step 1.18–1.52 m, planting step 0.24–0.63 m `[F19]`. Maximal horizontal COM speed correlates with jump height, r = 0.71 `[W09]`. | Before the charge: the run cycle (other agent). On Space: hold `JumpCharge` = `Dip` × depth + `Approach` (BodyAnimator.luau:927–933). The legs do not step: `JumpCharge` is missing from `SHUFFLE_HOLDS` (BodyAnimator.luau:296), and WalkSpeed stays 16 / 24.4 (CharacterController.luau:620–631; Config.luau:161–162). A full 0.5 s charge at sprint slides 12 studs in a frozen crouch. `st.approach` uses speed only (BodyAnimator.luau:1653), so the approach pose also plays moving backward or sideways. No capture exists. | **differs** | (a) One line: add `JumpCharge = true` to `SHUFFLE_HOLDS`, so planted feet lock and re-step (R-020 IK) instead of skating. Check `Shuffle.KneeLift` 20 on a 90° knee. (b) New task: a timed step-close on the charge clock when `st.approach`: right foot down heel-first at t 0; left foot in the air (LeftHip +35, LeftKnee −70) until **t 0.12**, then planted 1.0 stud ahead (row S3's pose). (c) Gate `st.approach` on forward speed (velocity · facing ≥ 12). Gameplay timing wins: the charge length is the player's, so after the plant the pose is a moving hold. | **High** |
| S2 | **Arm back-swing** | Both arms swing back on the last two steps and drive forward at take-off `[UCAL]`, "parallel to the floor" during the big right step `[VC-X]`, "as far back as possible" `[AVCA]`, "above horizontal" `[TORQ]`. Measured: shoulder hyperextension 82–96°, arm 107–115° from vertical (17–25° above horizontal), torso incline 33–38° `[F19]`. Left-shoulder hyperextension speed correlates with jump height, r = 0.72 `[W09]`. | `Dip` 2228–2239: Shoulders −65, roll 20 (+10 from `Approach`), Root −18 (+6), Waist −20. FK at full depth: arms 95–103° from straight down (5–13° above horizontal), 67–69° behind the trunk line, trunk 31–38° forward. | **matches** (arms ~10° low; the §8 clamp is −70) | Optional: `Dip.Shoulders.pitch` −65 → **−70**. Timing differs by design: real arms are already swinging forward through the plant; ours stay back while Space is held (gameplay timing). | Low |
| S3 | **Plant (step-close)** | Left foot "quickly planted in front of the right" so the hips open to the set `[VC-X]`; more space between the feet gives more lead `[VI-A]`. Feet "parallel to their target area" `[TORQ]`, pointing toward the right sideline, angled slightly to the net `[MAT2]`; approach at 45° `[WIKI]`. Measured minimum knee angles: hitting side 90–96°, other side 116–121°; hip 97–117° `[F19]`. Plant set-up 0.09–0.10 s, extension 0.08–0.11 s (Colvin, via ANIM_ATTACK §1). | `Approach` 2241–2248: Root pitch +6, yaw −20; LeftHip +25, RightHip +5. **FK, feet levelled:** left sole **+0.28 / +0.28 / +0.33** above the floor at depth 0.25 / 0.5 / 1; right sole −0.02 / −0.02 / +0.13. Both knees 90° at full depth; left thigh 112° (past horizontal). Left foot 0.8–1.1 ahead (0.28–0.39 m `[I]`, inside `[F19]`). Feet point 33° (right) and 7° (left) to the right of travel. | **differs** (floating foot: FK only, needs a Studio check) | `Approach`: `LeftHip.pitch` 25 → **0**, `RightHip.pitch` 5 → **0**, new `LeftKnee = { pitch = 28 }`. FK: soles +0.03 / +0.01 / +0.02 (left) and −0.07 / −0.07 / +0.06 (right); left knee **118°**, right 90°; left foot 0.95–1.05 ahead. Option to fit with `tools/spacing_fit`: `Approach.Root.yaw` −20 → **−32** turns the feet to 45° / 19° (and runs straight on to the cock's −38); it narrows the feet to 1.28 across, so re-check T-056's 1.4 floor. | **High** if the float shows in Studio, else Med |
| S4 | **Heel plant** | "Push into the ground heel first, then roll through the toes" `[UCAL]`; a heel strike in the last two steps brakes `[WIKI]`. The right foot lands first; the two feet leave the floor ~2 % of the movement apart `[F19]`. | Both ankles forced to +25 for the first 0.06 s of the dip (1854–1855; BodyAnimator.luau:1830–1833). FK foot pitch: right 29°, left **47°** toes-up, at the same instant. | **differs** (both feet at once; left foot too steep) | Per-foot windows (small code): right ankle +25 for t 0–0.06; left ankle **+15** for 0.06 s from its own plant (t 0.12 in S1b). Until S1b lands: `HeelPlantAnkle` 25 → **15**. | Low (3–4 frames, feet small from above) |
| S5 | **Take-off** | Both arms swing up as the legs push `[VC-X]`; "higher double arm lift" `[TORQ]`; "drive up rather than forward" `[UCAL]`. Peak joint speeds run hip → knee → ankle, 0.15 / 0.11 / 0.09 s before take-off on the hitting side and 0.07 / 0.07 / 0.05 s on the other `[C-JS]`. Take-off velocity 2.8 m/s horizontal, 2.8 vertical (jump serve) `[C-JS]`. | `Takeoff` 2249–2257: Shoulders 148 / roll 10 (FK 29° from vertical, hands 0.13 above the head top), knees −5, ankles −35. One-shot 2812–2828: key 0.10, held to 0.15; knees +0.03, ankles +0.06. `ApproachTakeoff` (3397–3415) keeps Root yaw −20; left foot 0.63 ahead. | **matches** (order and shape). The stretch plays after the root has left the floor: gameplay timing. | None beyond T-184's hold to 0.18 and the V (ANIM_ATTACK §3). Keep that V modest: real arms go up close to parallel. | Low |
| S6 | **Arm cock ("bow and arrow")** | After take-off the hitting arm is abducted and externally rotated `[R10]`. Stop-type swings end with the **elbow at or above the shoulder** and the wrist between shoulder and forehead (bow-and-arrow low, 21 % of Olympic hitters) or above the forehead (bow-and-arrow high, 7–12 %) `[GT22]`. "The attacking elbow sits higher than the shoulder" `[AVCA]`; right arm "bent behind the head" `[VC-X]`; "Don't drop your elbow!" `[KES1]`. Maximum external rotation 160–163° `[R10]`. | `SpikeCocked` 2306–2337: RightShoulder −20 / roll 110 / yaw 115, elbow 80, wrist −40. **FK:** elbow **0.20 below** the hitting shoulder; wrist 0.48 above the shoulder and **0.77 below the forehead**; hand 0.39 below the head centre, 2.7 studs behind the root; upper arm exactly horizontal, pointing straight back at the camera. `t078-backview-6.jpg` (+0.25, release): the arm is a block in front of the head. Wind-up: 65 % at 0.13 s, 100 % at 0.5 s (1702, 1720–1721). | **differs** (dropped elbow; below every stop-type class) | `RightShoulder.roll` 110 → **140** (T-184 planned 125) and `Waist.roll` −8 → **−4** (T-184 planned −12; that lowers the hitting shoulder further, FK elbow −0.04). FK for 140 / −4: elbow **+0.22**, wrist +0.86 above the shoulder, hand at head-centre height (+0.08), upper arm 33° above horizontal. That is bow-and-arrow low; "high" is out of reach on this rig (big head, short arm). Keep T-184's `SpikeWindupFirstArm` 0.9. External rotation stays at 115: 160° is the lay-back instant, not the held bow (S9). | **High** |
| S7 | **Trunk, off arm and legs in the cock** | Left arm points at the ball; left shoulder "in front and slightly above the right one" `[VC-X]`; left arm "lifted high and angled in front" `[AVCA]`. Shoulders open, left shoulder toward the net `[AVCA]`. Shoulder–hip separation peaks at 34 ± 12° (jump serve) `[C-JS]`. | Root yaw −38, Waist 21 / yaw −25 / roll −8. FK: shoulders 58° closed, pelvis 38°, separation **21°**, arch 27°, right shoulder 0.68 below the left (20° on our 2-stud shoulders). Left arm 0.1° off vertical, hand 0.91 above the head top. Knees 100° / 73°, heels back. | **matches** in shape; separation at the low end; the shoulder drop is more than "slightly" | With S6's `Waist.roll` −4 the drop is 0.57. Optional: `Waist.yaw` −25 → **−32** (FK separation 29°, hand 0.14 closer to the head line). Knee angles in the air: no published number found (§8); the human's VNL reference stands. | Med |
| S8 | **Swing: sequence** | Proximal to distal, the same order as a throw `[W14]`. Abdominals start the rotation; the left arm drops; the right arm throws up at the ball `[VC-X]`. The elbow leads the hand (a tip is "led by the hand and not by the elbow like when hitting" `[VC-T]`; "Elbow Lead" `[MAT2]`). Pelvis forward tilt starts at ~40 % of the air phase; pelvis rotation peaks at ~70 % `[L25]`. Peak speeds: shoulder internal rotation 2444–2594 °/s, elbow extension 1579–1666 °/s `[R10]`. Action 0.17–0.19 s (Wedaman, via ANIMATION_RESEARCH §9). | `OneShots.Spike` 2889–2947: contact key 0.10; Root 0, Waist +0.022, shoulder +0.03, elbow +0.06, wrist +0.09; legs open first (Ends 0.06). `SpikeArmSpeed` 2.5 (1716) divides the arm's delays and travel, so the arm goes cocked → contact in ≈ 0.04–0.05 s `[I]` and the elbow leads by ≈ 0.012 s, under one frame. | **matches** in order; **differs** in arm duration (≈ 4× shorter) and has no visible elbow lead. The whip is the human's T-078 pick (§7). | No timing change. Optional, human's call: one in-between key at **+0.02 s**, `SpikeLayback` = RightShoulder { pitch 60, roll 120, yaw 140 }, RightElbow 100 (elbow forward and high, forearm laid back at the §8 cocking cap). It is the frame ANIM_ATTACK §2 would smear. | Low |
| S9 | **Contact** | Shoulder abducted **130 ± 8°**, 29–33° in front of the shoulder line, elbow flexed 34 ± 10° `[R10]`. "The right shoulder lifts above the left" `[VC-X]`. Ball "in FRONT of your hitting shoulder", at full extension `[KES1]`. Shoulders parallel to the net at contact `[AVCA]`; shoulder–hip separation 1.6 ± 10° at impact `[C-JS]`. "Stay tall", rotate on a vertical axis, don't pike `[AVCA]`. Hand wide open and relaxed `[VC-X]`. | `SpikeAction` 2338–2354: RightShoulder 170 / roll 15 / yaw −20, elbow 10, Root −5 / yaw 15, Waist −3 / yaw 10. **FK:** arm **162°** to the trunk; hand **0.04 below the head top**, 0.41 ahead of the shoulder; shoulders level (−0.09); shoulders **25° past** parallel, separation −10°; trunk 8° forward. Captures: `t078-backview-6.jpg` "contact" (arm 25° off vertical, hand at head height); `t194-pair-game-full.jpg` `t0` (nothing above the head). | **differs** (no shoulder lift, arm in line with the trunk, over-rotated) | `Waist.roll` 0 → **+20** (T-184 planned +15); `RightShoulder` → **pitch 155, roll 35**; `Root` → **pitch −8, yaw 5**; `Waist.yaw` 10 → **0**. FK: shoulder line **+0.65** (a 1.2-stud see-saw from the cock), hand **+0.39 above the head top** (5.39 vs 5.12), arm 138° to the trunk, hand 0.44 ahead of the shoulder, shoulders 9° past parallel, separation −4°. Keep elbow 10: copying the real 34° costs reach on this short arm `[I]`. Rig limit: full reach is ~0.3 stud above the head, where a real player's is ~29 % of height `[I]`. | **High** |
| S10 | **Off arm at contact** | "The left arm comes down close to the body" `[VC-X]`; "drop the left arm quickly" `[VI-A]`; "pull the left arm back to lift the right shoulder" `[VC-51]`; the non-hitting hand lowers to the front of the chest `[MAT2]`. | LeftShoulder 15, elbow 45. FK: hand at (−1.77, 2.56), beside the hip. T-184 plans roll 25 / elbow 70 so the arm clears the torso by 2.2 studs. | **matches** today; **T-184's change would differ** (away from the body) | Instead of roll 25: `LeftShoulder` { pitch 25, roll 5, yaw −40 }, `LeftElbow` **95**. FK: hand at (−1.33, 2.98, −1.26), folded in front of the chest. It reads from the side and front; from behind the body hides it either way. | Low |
| S11 | **Follow-through** | The hand carries "toward the opposite hip or pocket"; the right shoulder finishes toward the net `[AVCA]`. Arm finishes across the body `[VC-X]`; crunch forward with the core `[VI-A]`. Close to the net, stop the swing and snap `[NEV]`. | Contact +0.07: `SpikeScrunch` (2365–2377): hips 128, knees −135, Waist −45; held to +0.27; `SpikeFollow` at 0.50. FK tuck: both knees 45°, feet at hip height, trunk 39° forward. `SpikeFollow`: hand at the midline at hip height, shoulders 34° through. | Arm path **matches**. The knees-to-chest tuck **differs**: no source describes it and `[AVCA]` warns against piking. It is the human's T-078 pick (§7). | The human's call. Real-technique option: `Anim.SpikeScrunch` 1 → **0** (the T-076 state, straight to `SpikeFollow`); compromise 0.3–0.4 (a pike, not a tuck). | High visibility; blocked on the pick |
| S12 | **Landing** | "Lands on both feet with shoulders facing the net" `[VC-X]`; balanced, bent knees `[NEV]`; shoulders ahead of the hips, not leaning back `[MAT2]`; one-foot landings load one leg `[WIKI]`. | `Landing` 2286–2295, `LandScale.SpikeMul` 1.25 (1727): two feet, level, trunk 15° forward, knees 105°. `t181-landing-strip` shows it. Timing: slow sink queued by pick `spike-landing`. | Pose **matches**. Timing is a human pick against the measured ~0.1 s (ANIM_ATTACK §3) (§7). | None here; the landing agent owns it. | Med |

### 1.2 Notes

- **Why S1 is first.** Every other row is a pose that is slightly wrong. S1 is a missing movement: the feet do not
  step during the one part of the spike that is footwork. It is also the cheapest to try: one table entry.
- **What S1 cannot fix.** A real plant brakes the run and the jump carries the body forward 0.5–0.9 m
  (`[HH07]`: 0.93 m COM travel on a topspin jump serve). Our root is gameplay and keeps its speed through the charge,
  so a locked foot must re-step or slide. That is the same trade the receive lunge made (HUMAN.md:668).
- **S6 and S9 together make the see-saw** that Volleyball Canada describes: left shoulder above at the cock (−0.57),
  right shoulder above at contact (+0.65). FK: positive `Waist.roll` raises the right shoulder.
- **S9 and the hitbox.** `Spike.HandUp` 3 puts the hit sphere's centre 0.9 stud above the standing head top, above
  anything the hand can reach. The pose can only approach it; ArmReach and the ball nudge do the rest. No gameplay
  number changes.

---

## 2. Feint / tip

| # | phase | real technique | ours | verdict | fix (key numbers) | priority |
|---|---|---|---|---|---|---|
| F1 | **Disguise** | "The attacker approaches to the ball the same way as they would for a spike"; left arm leads, right shoulder held back, "signaling a hard hit" `[VC-T]`. | The same `SpikeCharge` hold until release; spike and feint are identical before it (ANIM_ATTACK §4). | **matches** | Inherit S6 / S7. | — |
| F2 | **Arm to the ball** | The right arm "extends straight toward the ball", "led by the hand and not by the elbow"; the left arm comes down quickly beside the body; the body stays straight and stable `[VC-T]`. Roll shot (a harder off-speed): external rotation 129°, elbow 43° at contact, internal-rotation speed half a spike's `[R10]`. | `OneShots.Feint` 2948–2958: `@from` → `Feint` at **0.20**, QuadOut, no `Cocking`, no `Slerp`. The ball has left by ≤ 0.1 s, so the hand trails it (ANIM_ATTACK §3). | **differs** (late; 15° first-frame pop) | T-184 as planned: contact key **0.10**, `Ends.RightWrist` 0.10, add `Cocking = true`, `Slerp = { RightShoulder = true }`, Duration 0.35. No elbow-lead key here: the hand leads. | Med |
| F3 | **Contact pose** | Contact with the fingers of a wide-open hand: soft fingers for a short tip, stiff for a power tip `[VC-T]` `[VI-A]`. In front of the hitting shoulder at full reach `[KES1]`. | `Feint` 2413–2424: RightShoulder 178 / roll 5, elbow 5, wrist +30. FK: arm 175° to the trunk, 9° off vertical; hand only **0.05 ahead** of the shoulder, 0.14 above the head top; shoulders level. | **differs** (hand over the shoulder, not in front; arm locked like a block) | `RightShoulder` → **pitch 165, roll 10**; `RightElbow` 5 → **15**; `Waist.roll` → **+10**; `RightWrist` 30 → **−10** at contact, then +15 by 0.18 (a push; fingers stay behind the ball). FK: hand **0.32 ahead** of the shoulder and **0.36 above the head top**, shoulder line +0.35. | Med |
| F4 | **After contact** | Lands on both feet, ready to block or defend `[VC-T]`. No hit-stop equivalent: the touch is soft. | `@hold` by 0.40; `HitStop.Shots` excludes Feint (1908–1911). Legs as `Airborne`. | **matches** | — | — |

**Gap.** No source gives a wrist or elbow angle for the tip itself; `[R10]` measured the roll shot only.

---

## 3. Float serve (standing)

Gameplay fixes these and they do not change: the toss starts at root + 1.5 up + 1 forward (`Serve.HoldUp` /
`HoldForward`), peaks 4 studs higher, and is hit in a sphere at root + 2 up, 1.3 forward, **1.7 right** (329–337).
With gravity 80 the toss lasts ≈ 0.61 s `[I]`.

| # | phase | real technique | ours | verdict | fix (key numbers) | priority |
|---|---|---|---|---|---|---|
| V1 | **Stance and ball hold** | Left foot forward `[STONE]` `[NEWK]`, body about 45° `[GMS]`, weight on the back foot, ball in the non-hitting hand at hip height or higher `[VI-S]`, "extended in front of the hitting shoulder" `[STONE]`. | `ServeHold` 2666–2680: left foot 0.68 ahead; Root yaw 0; ball on the left palm at shoulder height, **0.79 left of centre** (`ServeCarry` 3024). | **matches**, except the ball sits in front of the left chest and the body is square | `ServeCarry.Right` −0.79 → **0** (draw only; it also removes the sideways hop to the toss start), with LeftShoulder { 20, −25, −40 }, LeftElbow 55 to be fitted with `tools/serve_fit`. Optional `Root.yaw` −10. Our shoulders are ~1.8× too wide to reach in front of the right shoulder (side-receive/our_build.md §1). | Low |
| V2 | **Hitting-arm preparation** | "Get the contact hand back before serving"; "TOSS-STRIKE" `[KES2]`. "Arms in a bow and arrow position" at the start `[GMS]`. Elbow above the shoulder `[VI-S]`. | In `ServeHold` the right arm hangs (5 / 5, elbow 15). The draw starts 0.05 s **after** the toss starts and ends at 0.3 (`ServeToss` Delays / Ends, 2974–2975). | **differs** (the arm goes back during the toss, not before) | Config only: `ServeToss.Delays` RightShoulder / RightElbow 0.05 → **0**, `Ends` 0.3 → **0.12**, so the hand is back as the ball leaves. Better (small code): while `ServeHold` stands still ≥ 0.3 s, blend the right arm to RightShoulder { 0, 95, 60 }, RightElbow 100 (FK: elbow 0.36 above the shoulder, hand beside the head at 4.74). | **Med** (a raised arm reads from behind, and the serve is watched) |
| V3 | **Toss** | "Lift" `[MAT1]`; "place the ball", low and repeatable `[KES2]`; "a high toss is unnecessary" `[GMS]`. In line with the hitting shoulder, forward of the body, 0.45–0.6 m above the head `[NEWK]`; 0.9–1.2 m `[UGA]`. No spin. The tossing hand points at the ball until just before contact `[VI-S]`. | `ServeTossRelease` 2681–2695 at 0.10: left hand at (−0.23, 3.43) under the ball; `LeftWrist` flips **−80 → +80** in 0.1 s. `ServeTossUp` 2696–2708: left arm 12° off vertical, hand 0.46 above the head top. The ball peaks 3.3 studs (≈ 1.2 m `[I]`) above the head and drifts 1.7 studs right. | Arm path **matches**. The wrist flick **differs** (a lift has none). Height and drift **differ** but are the ball: gameplay wins. | `ServeTossRelease.LeftWrist` +80 → **−60** (the hand stays under the ball and the arm lifts it). | Low (the hand is in front of the body) |
| V4 | **Cocked at the top of the toss** | Elbow above the shoulder, hitting arm straight at contact `[VI-S]`; bow and arrow `[GMS]` `[UGA]`. Maximum external rotation 158 ± 12°, as deep as a spike `[R10]`. | `ServeTossUp`: RightShoulder 0 / 120 / 40, elbow 115. FK: elbow **0.66 above** the shoulder; wrist 0.93 above the shoulder, 0.11 below the forehead; shoulders 30° closed, separation 15°; weight back (Root Z +0.1). | **matches** (bow-and-arrow low, nearly high) | — | — |
| V5 | **Step and weight shift** | "Lift, Step, Swing": step with the left foot; contact comes right after the foot lands `[MAT1]`. A small step with the front foot `[VI-S]`. Direction changes by the front foot, "not by the toss or the arm swing" `[FIVB]`. | No step. `ServeToss` holds `ServeTossUp` from 0.3 to 1.2; `Serve` pins the feet (2987). The weight moves 0.22 stud forward at the hit (Root Z +0.1 → −0.12). | **differs** (weight shift only) | New key in `ServeToss`: `{ t = 0.2, pose = "ServeTossStep" }` = `ServeTossUp` with LeftHip 30, LeftKnee −30 (left foot lifted and reaching), then `ServeTossUp` at 0.3 becomes the foot's landing. In `ServePunch`: LeftHip 24 → **32**, LeftKnee −22 → **−26** (FK: left foot 0.74 ahead, soles on the floor). Needs `PinFeet` to release the left foot; check with `tools/serve_fit`. | Low–Med |
| V6 | **Contact** | "Middle of your hand … middle of the ball"; "flat, tight hand" `[USAV-JF]`. Heel of the hand `[GMS]`. Wrist "locked", open palm `[VI-S]`; rigid wrist and palm `[KES2]`. Abduction 133°, elbow flexion 50 ± 17° `[R10]`. | `ServePunch` 2709–2722 at 0.033 s: RightShoulder 165 / roll 15, elbow 5, wrist 0. FK: hand at (1.69, 4.98, −1.27), on the hit sphere's centre (1.7, 5.0, −1.3); shoulders 15° through. | **matches** (fitted to the gameplay sphere; firm wrist) | Optional, when S9 lands: `Waist.roll` +8 for the same shoulder lift. The hand must stay on the sphere centre (T-080). | Low |
| V7 | **Follow-through** | "The hand stays high, palm open toward the target", back foot comes up to the front foot `[VI-S]`. "Limited, finishing with the palm pointing to the target" `[STONE]`. "Swing to target with torque" `[GMS]`. Short serve: "stop your arm on contact"; deep: follow through a bit more `[USAV-JF]`. "Like an exaggerated high-five" `[UGA]`. | `ServeFollow` 2723–2736 at 0.183: RightShoulder 50 / yaw −60, elbow **100**. FK: the hand drops 1.2 studs to the chest at the midline, elbow 80°, in 0.15 s. From behind the arm vanishes in front of the torso. | **differs** (the arm folds to the chest; real stays long and high) | T-185's `ServeStop`, with numbers: key `{ t = 0.10, pose = "ServeStop" }` held to **0.30**; `ServeStop` = `ServePunch` with RightShoulder { **120**, 10, 0 }, RightElbow **15**, RightWrist −10. FK: hand at (1.34, 4.34), 1.46 ahead of the shoulder, arm 165° straight. Then `@hold` at 0.533. Drop the fold. | **Med** |

---

## 4. Jump serve

Our jump serve = `JumpServeToss` (RMB), then the normal run, jump charge and `Spike` or `Feint` in the air. So rows
S1–S12 apply to its approach, swing and landing. Only the toss is its own.

| # | phase | real technique | ours | verdict | fix (key numbers) | priority |
|---|---|---|---|---|---|---|
| J1 | **Which serve is it?** | **Topspin:** a full spike swing: hand "rolls over" the ball, shoulders bend forward `[VI-S]`; wrist snap is needed `[AVCA]`; "many of the same features as the spiking action" `[C-JS]`; external rotation 164°, internal-rotation speed 2505 °/s, the spike's values `[R10]`. **Jump float:** "Don't swing arms when jumping, they stay up in bow and arrow position", heel of the hand `[GMS]`; firm hand and wrist, limited follow-through `[STONE]`. | The air hit plays `Spike` or `Feint` (ANIM_ATTACK §3). T-184 plans "use `ServePunch` / `ServeFollow` instead of the Spike / Feint keys". | Today **matches** a topspin serve. T-184's swap would **differ** for the spike-hit serve. | Keep `Spike` for the spike-hit jump serve. Use the punch + `ServeStop` (V7) only for the **Feint-hit** jump serve; that makes it a real jump float. Correct T-184's line. | Med |
| J2 | **Toss** | Topspin: ball in the right hand, right foot slightly in front; "step, toss", then the rest of a four-step approach; a high toss so you can jump into the court `[GMS]`. In line with the hitting shoulder, with a wrist flick for forward spin `[VI-S]`. A right-hand toss was hit at the peak of the jump, a left-hand toss on the way down `[TW]`. Jump float: one or two hands, toss on the second step with the left foot down `[STONE]`, low, as the approach moves forward `[VI-S]`. | `JumpTossRelease` 2737–2748 at 0.08: both hands at (±0.23, 3.44) in front of the chest, wrists +80, elbows 50; standing, **left** foot 0.68 ahead. `JumpTossUp` 2749–2759 at 0.20: both arms to 150°. Apex 15 studs above the floor, 8 ahead (332–333). | **differs** (standing; wrong foot forward; a two-hand chest push for what is a topspin serve) | Keep the 0.08 release key (remote sync, 3015). (a) Step into it: `JumpTossUp` → Root offset (0, −0.08, **−0.15**), RightHip **24**, RightKnee **−20**, LeftHip **−10**, LeftKnee −12 (FK: right foot 0.88 ahead, soles on the floor), so the toss ends on the first step of the run. (b) One-hand follow: `JumpTossUp` RightShoulder 150 (points at the ball), LeftShoulder **40**, LeftElbow 20. (c) T-184's "crouch then rise" still applies. The ball's start is gameplay: both hands stay under it at 0.08. | Med |
| J3 | **Approach** | Four steps: right, left, right, left; "small, bigger, biggest … slow, faster, fastest" `[GMS]`. The same four-step sequence as the attack `[STONE]`. Take-off 0.96 m behind the line, travel 0.93 m to contact (topspin) `[HH07]`. Toss to contact 1.62–1.66 s `[TW]`. | The run cycle, then S1's frozen dip. | **differs**, as S1 | S1. | High |
| J4 | **Swing, contact, landing** | Contact at 3.04 m (topspin) / 2.97 m (float); jump 0.54 / 0.27 m `[HH07]`. Hand speed 15.7–16.3 m/s `[L25]` `[C-JS]`. Shoulder–hip separation −34° → 1.6° at impact `[C-JS]`. | `Spike` keys: S6–S12. | as S6–S12 | S6, S9. | High |

---

## 5. Ranked faults (all moves)

Ranked by visibility from the gameplay camera first, then by how far from real technique.

1. **S1: no approach steps.** The feet freeze in a crouch while the body slides up to 12 studs. Fix: `JumpCharge`
   into `SHUFFLE_HOLDS` now; a timed right–left step-close as a new task; gate the approach on forward speed.
2. **S9: contact without reach.** Hand at head-top height, arm in line with the trunk, shoulders level and 25°
   over-rotated. Fix: Waist roll +20, RightShoulder 155 / 35, Root −8 / yaw 5, Waist yaw 0 → hand +0.39 above the
   head, a 1.2-stud shoulder see-saw.
3. **S6: dropped elbow in the cock.** Elbow 0.20 below the shoulder. Fix: RightShoulder roll 140, Waist roll −4 →
   elbow +0.22. T-184's planned Waist roll −12 goes the wrong way.
4. **S3: the approach plant floats** (FK: left sole +0.28 to +0.33) and both knees sit at 90°. Fix: `Approach`
   LeftHip 0, RightHip 0, LeftKnee +28 → soles within 0.07 of the floor, knees 118° / 90°. Needs a Studio check.
5. **S11: the knees-to-chest tuck** is not volleyball technique. A human pick; his call (§7).
6. **V7: the float serve's finish folds to the chest.** Real: hand stays high, palm to target. Fix: `ServeStop`
   (RightShoulder 120 / 10 / 0, elbow 15) held 0.10–0.30.
7. **V2: the float serve's hitting hand goes back after the toss.** Real: before it. Fix: toss delays 0, ends 0.12.
8. **J2 / J1: the jump-serve toss** is a standing two-hand chest push, left foot forward; and T-184 would give the
   topspin serve a float punch. Fix: step onto the right foot in `JumpTossUp`; keep `Spike` for the spike-hit serve.
9. **F3 / F2: the feint** is a locked arm straight over the shoulder, 0.1 s late. Fix: 165 / 10, elbow 15, Waist
   roll +10, wrist −10 → +15; contact key 0.10.
10. **S8: no elbow lead; the arm arrives in ≈ 0.05 s** (real 0.17–0.19 s). A human pick (the whip); optional
    `SpikeLayback` key.
11. **V5: no step in the float serve.** Fix: `ServeTossStep` key.
12. **S4: heel plant on both feet at once, left foot 47° toes-up.** Fix: per-foot windows, 15°.
13. **V3: the toss hand flips 160° in 0.1 s.** Fix: LeftWrist −60 at release.
14. **S10: T-184's off-arm roll 25** moves the arm away from the body; real pulls it in. Fix: fold it to the chest.

**Mapping onto tasks**

| task | rows |
|---|---|
| T-181 (dip / landing weight) | S3 (`Approach` hips and knee), S4 |
| T-184 (attack pass): **corrections** | S6 (roll 140, Waist roll −4 instead of 125 / −12), S9 (Waist roll +20 and the shoulder / yaw keys), S10 (fold, not roll 25), F2, F3, J1 (do not swap the spike-hit serve), J2 |
| T-185 (ball control: float serve) | V2, V3, V5, V7 (`ServeStop` numbers) |
| New task (lane A): approach footwork | S1 (a) (b) (c), J3; rows: sole height and slide per dip depth at 16 and 24 studs/s; Studio strip from behind and from the side |
| Human picks | S11, S8, S12 (§7) |

**Studio checks owed:** the approach dip from the side at depth 0.25 / 0.5 / 1 while moving (is the left foot off
the floor?); the cock and contact from the gameplay camera before / after S6 and S9; every serve pose (none has a
capture).

---

## 6. What already matches

Arm back-swing height and trunk incline (S2), the double-arm take-off and its hip → knee → ankle order (S5), the
off arm pointing at the ball and the heels-back legs (S7), the pelvis-first order of the swing (S8), the arm's
across-the-body finish (S11), the two-foot square landing pose (S12), the spike / feint disguise (F1), the float
serve's cocked position (V4) and its firm-wrist contact on the hit sphere (V6).

---

## 7. Conflicts with earlier human picks

The standing rule (7:35 PM Dec 5, STATE.md:14) is "always prioritize real technique … where an older pose pick
differs, follow technique and flag it". These are the flags. None is changed by this report.

| # | pick | where | real technique | suggested question |
|---|---|---|---|---|
| C1 | SPIKED tuck after contact (T-078, Nov 25; `Anim.SpikeScrunch` 1) | ANIMATION_RESEARCH.md:272–277; Config.luau:1706–1708 | No source has a knees-to-chest tuck; "stay tall … rather than piking" `[AVCA]`; arm across the body, land on two feet `[VC-X]` | Tuck: keep 1, pike 0.35, or real 0? |
| C2 | SPIKED whip: arm ×2.5 (T-078) | Config.luau:1714–1716 | Arm action 0.17–0.19 s, elbow leads `[R10]` `[VC-T]` | Keep the whip and add the one-frame elbow-lead key? |
| C3 | `[pick:spike-landing]` slow sink, SPIKED-like | HUMAN.md:628 | Force peak and low point within ~0.1 s (ANIM_ATTACK §1 sources) | Landing agent's question |
| C4 | `[pick:spike-min-windup]` no minimum wind-up | HUMAN.md:629 | A real spike always has a cocking phase (0.13–0.14 s) | No change asked: S6 + `SpikeWindupFirstArm` 0.9 and T-183's remote cock are the cosmetic route |
| C5 | Wind-up builds over the whole charge (T-078) | Config.luau:1717–1721 | Stop-type swings reach the cock and stop `[GT22]` | Covered by T-184's `SpikeWindupFirstArm` (arm early, trunk keeps building) |
| C6 | Legs apart in the air, feet ≥ 1.4 (T-056, Nov 25) | ANIMATION_RESEARCH.md:256 | No source found on leg spread in the air | None; stays. S3's yaw −32 option must respect it |
| C7 | The ball never changes (3:15 PM Dec 5) | HUMAN.md:669 | A float toss is low and straight up in front of the hitting shoulder; ours peaks ~1.2 m `[I]` over the head and drifts 1.7 studs | None: poses are fitted to the ball (V3, V6, J2) |
| C8 | T-184 (Architect's plan, not a human pick) | TASKS.md:2064–2075 | S6 Waist roll sign, S10 off arm, J1 jump-serve swap | Correct the task text |

---

## 8. Gaps

- **Wagner 2009** (spike jump kinematics): only the abstract's correlations were readable; the Thieme full text
  is behind a bot wall. Its step lengths and joint angles are taken from `[F19]` (same lab, same model).
- **Wagner 2014** (throw / serve / spike upper body): abstract only; no pelvis or trunk angles for the spike.
- **Coleman, Benham & Northcott 1993** (3D spike): the portal page has no abstract. The spike's shoulder–hip
  separation here comes from Coleman's jump-serve paper `[C-JS]`, which says the serve shares the spike's features.
- **Seminati 2015** (alternative arm swings): not found; cited only through `[GT22]`.
- **Lateral trunk tilt at contact:** no measured angle found. S9's +20 is derived from `[R10]`'s 130° abduction `[I]`.
- **Trunk arch at the cock, knee flexion in the air, leg spread in the air:** no published numbers found.
- **Plant foot angle:** coaches say "parallel to the target" and "45°"; `[F19]`'s "plant angle 67–75°" is not
  defined in the text I could read. S3's foot targets are therefore loose.
- **Tip:** no wrist or elbow angle for the tip; only the roll shot `[R10]`.
- **Jump-serve toss height:** no source gives a number; `[TW]` gives times only (2 subjects).
- **FIVB Coach Manual:** the spike and serve technique is in figures the fetch tool cannot read; only the text
  lines quoted here were usable.
- **Human Kinetics excerpts** (serving, attack shots) and **Schmidt, *Volleyball: Steps to Success*:** the pages
  redirected or needed a login.
- **Ours:** every number is offline FK. The wind-up at partial weight uses ANIM_ATTACK's measurements, not mine
  (the hitting shoulder is slerped; my model lerps).

---

## 9. Sources

| code | source | grade | used for |
|---|---|---|---|
| `[R10]` | Reeser et al. 2010, *Sports Health*: upper limb biomechanics, serve and spike | A | cock, contact, roll shot, float and jump serve angles |
| `[GT22]` | Giatsis & Tilp 2022, *J Sports Sci Med* 21:465, and its Table 1 | A | arm-swing classes: elbow and wrist heights |
| `[F19]` | Fuchs et al. 2019, *J Sports Sci*: spike jump, male vs female | A | step lengths, knee / hip / arm angles, torso incline |
| `[W09]` | Wagner et al. 2009, *Int J Sports Med* (abstract) | A (abstract only) | correlations with jump height |
| `[W14]` | Wagner et al. 2014, *Scand J Med Sci Sports* (abstract) | A (abstract only) | proximal-to-distal order |
| `[C-JS]` | Coleman, ISBS: 3D kinematics of the jump serve | A | separation, take-off timing, hand speed |
| `[HH07]` | Huang & Hu 2007, ISBS: jump topspin vs float serve | A (float n = 3) | jump, travel, contact height |
| `[TW]` | Tant & Witte, ISBS: left- vs right-hand jump-serve toss | A (n = 2) | toss timing, four-step approach |
| `[L25]` | Liu, Chen & Peng 2025, *BMC Sports Sci Med Rehabil* | A | pelvis timing in the air, hand speed |
| `[VC-X]` | Volleyball Canada: Attacking basics, cross court | A | every spike phase |
| `[VC-51]` | Volleyball Canada: Attacking basics, 51 | A | plant, off arm |
| `[VC-T]` | Volleyball Canada: Tip & Tool | A | tip |
| `[VI-A]` | Volleyball Ireland LTPD attack card | A | spike, tip |
| `[VI-S]` | Volleyball Ireland LTPD serve card | A | float, jump float, jump spin |
| `[FIVB]` | FIVB Coach Manual (2024 upload) | A (little readable) | serve direction by the front foot |
| `[KES1]` | Kessel, USA Volleyball: How can I spike harder | A | elbow, contact point |
| `[KES2]` | Kessel, USA Volleyball: Top ten serving secrets | A | hand back before the toss, low toss |
| `[USAV-JF]` | USA Volleyball: Five keys to a wicked jump float (McCutcheon, Kiraly, Ross, Speraw, Hill) | A | contact, follow-through |
| `[AVCA]` | AVCA via Coaches Insider: Swing mechanics | B | back-swing, elbow, rotation, finish |
| `[STONE]` | Jim Stone via Coaches Insider: Jump float serve | B | hold, toss step, finish |
| `[NEV]` | Art of Coaching (Bill Neville's corrections): 7 approach errors | B | step lengths, landing |
| `[MAT1]` | Art of Coaching, Tod Mattox: 3 keys to a float serve | B | lift, step, swing |
| `[MAT2]` | Art of Coaching, Tod Mattox: teaching spiking | B | feet, elbow lead, landing |
| `[GMS]` | Gold Medal Squared: Serving | B | all serves' footwork and arms |
| `[UCAL]` | University of Calgary SHRED: approach jumps | B | tempo, heel-toe |
| `[NEWK]` | Art of Coaching, Deborah Newkirk: overhand float | B | toss height and line |
| `[TORQ]` | Hudl / TORQ: the approach | C | feet parallel, arm lift |
| `[UGA]` | UGA PEDB open text: serving | C | toss height, high-five |
| `[WIKI]` | Wikipedia: Volleyball spiking | C | 45° approach, heel strike |

Reused from the older research, not re-fetched: Wedaman (spike timing), Colvin (plant timing), Honish (plant
angles); see ANIM_ATTACK.md §1 and ANIMATION_RESEARCH.md §9.

[R10]: https://pmc.ncbi.nlm.nih.gov/articles/PMC3445065
[GT22]: https://jssm.org/jssm-21-465.xml-Fulltext
[F19]: https://iris.unicas.it/bitstream/11580/91401/1/02640414.2019.pdf
[W09]: https://www.sponet.de/sponet/Record/4017113?lng=en
[W14]: https://www.bisp-surf.de/Record/PU201307005343
[C-JS]: https://ojs.ub.uni-konstanz.de/cpa/article/view/3718/3450
[HH07]: https://ojs.ub.uni-konstanz.de/cpa/article/view/476/416
[TW]: https://ojs.ub.uni-konstanz.de/cpa/article/view/2620/2462
[L25]: https://pmc.ncbi.nlm.nih.gov/articles/PMC12751981/
[VC-X]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Attacking_Basics_-_Basic_Mechanics_cross_court_for_e_module_skill_description.pdf
[VC-51]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Attacking_Basics_-_51_for_e_module_skill_description_copy.pdf
[VC-T]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Attacking_Basics_-_Tip_%26_Tool_for_e_module_skill_description.pdf
[VI-A]: https://www.volleyballireland.com/wp-content/uploads/2020/12/LTPD-Attack-card.pdf
[VI-S]: https://www.volleyballireland.com/wp-content/uploads/2020/12/LTPD-Serve-card.pdf
[FIVB]: https://www.fivb.com/wp-content/uploads/2024/03/FIVB_Coach_Manual_EN.pdf
[KES1]: https://usavolleyball.org/resource/how-can-i-spike-harder/
[KES2]: https://usavolleyball.org/resource/top-ten-serving-secrets/
[USAV-JF]: https://usavolleyball.org/resource/five-keys-to-a-wicked-jump-float-serve/
[AVCA]: https://coachesinsider.com/volleyball/swing-mechanics-getting-into-the-swing-of-things-article
[STONE]: https://coachesinsider.com/volleyball/jump-float-serve-with-jim-stone/
[NEV]: https://www.theartofcoachingvolleyball.com/7-common-hitting-approach-errors-and-how-to-fix-them/
[MAT1]: https://www.theartofcoachingvolleyball.com/3-keys-to-a-good-float-serve/
[MAT2]: https://www.theartofcoachingvolleyball.com/teaching-spiking-to-beginnersintermediates/
[GMS]: https://goldmedalsquared.com/post/how-to-serve-a-volleyball
[UCAL]: https://www.ucalgary.ca/shred-injuries/all-sports/volleyball/approach-jumps-game-speed
[NEWK]: https://www.theartofcoachingvolleyball.com/blue-how-to-overhand-serving-float/
[TORQ]: https://www.hudl.com/blog/torq-volleyball-tutorials-the-approach
[UGA]: https://open.online.uga.edu/volleyball/chapter/serving/
[WIKI]: https://en.wikipedia.org/wiki/Volleyball_spiking
