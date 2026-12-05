# Receive contact: where the ball is relative to the forearm platform (our build, HEAD 43a9c00)

Read-only audit. Nothing in the repo was edited.

**Method.** `lune` is not installed in this sandbox, so I ported the geometry to **python3/numpy** in this folder:
- `measure.py`: FK, ArmReach solve/lean/targets, platform, receive box.
- `analyse.py`: the grids.
- `timeline.py`: frame by frame.
- `bound.py`: an optimistic reach bound.

The port copies these sources by value:
- **Rig.** `tests/RigFK.luau` T062_JOINTS / T062_SIZES. The root stands at (0, 3, 0) facing -Z.
- **Joint maths.** `PoseMath.toCFrame` = Rx(p)·Rz(roll·side)·Ry(yaw·side), with the §8 limits.
- **Arm reach.** The `ArmReach.solve` Levenberg-Marquardt loop with its active set, plus `targets` and `lean`, line for line.
- **Receive box and poses.** `TouchMath.receiveBox` and the `Config.luau` poses.

Checks against the repo's own comments:
- **Stance hands apart: 1.135.** Config:1884 says "1.14". ✓
- **ReceiveContact forearm slope: 46° below horizontal.** Config:1899 says "39 deg". The difference is presumably a different measuring line; it does not change any conclusion.
- **Foot pin.** ReceiveContact gets the −0.18 stud Root drop that Config:1601 states. I applied it as a constant instead of re-solving `pinFeet`.

**Definitions (rig units).**
- **Rig scale.** The T062 character is 5.2 studs tall, about 0.072 stud per inch. The forearm (elbow to wrist joint) is 0.76 studs, about 10.5 in.
- **Platform.** On each forearm axis, the stretch from **0.15 to 0.45 studs above the wrist joint** (2–6 in). The two forearms' zones form a quad.
- **Gap.** Distance from the ball centre to that quad, minus the ball radius 0.9375 (Config:113, Ball.Diameter 1.875), minus the forearm half-thickness 0.5. The LowerArm part is 1 × 1.05 × 1.
- **Ideal resting ball.** Its centre sits **+1.44 above the platform plane**, between the two forearm zones.
- **Sign.** A positive gap means the arms miss the ball. A negative gap means the ball overlaps the arm or hand volume.

---

## 1. Receive hitbox and rules

**Receive box: `TouchMath.receiveBox`, TouchMath.luau:1302-1316, values from Config.luau:205-221.**
- **Centre.** The root part itself: BoxForward 0, BoxUp 0, BoxSide 0. That is the HumanoidRootPart centre, y = 3 on the rig, at the hips. It is not on the platform.
- **Size.** Width 9.2 × Thickness 1.6 × Length 6 (T-037 doubled it). The length axis tilts −30° (front edge low): `BoxTiltFromFlat` 30, `BoxTiltFrontUp` false.
- **World extent.** The front edge is 2.6 studs forward at y 1.5. The back edge is 2.6 studs behind at y 4.5, behind the body.
- **What moves it.** It follows the root's yaw only. Stance, charge, the pose, the Root offsets, lean and recoil never move it. Only the Zone multiplier scales it.
- **Dead settings.** Shape 0 = Box. The Sphere option (Radius 4.6) is unused.

**Hit test: `receiveSweepFraction`, TouchMath.luau:1469-1478.**
- **Inflation.** The swept segment is tested against the box with every half-extent grown by ball radius + tolerance.
- **Client and bots: tolerance 0.** `ActionController.receiveBoxFraction` (ActionController.luau:305-312) and `BotService.detect` (BotService.luau:2058-2059). So the touch fires the moment the ball surface first touches the box.
- **Server: tolerance `Net.HitTolerance` 1.0** (Config:935) over the sweep [t ± 1/60] (Config:937).
- **The shell where an armed receive actually fires.** ±5.54 sideways, ±1.74 perpendicular to the tilted plane, ±3.94 along it.

**Firing: `releaseReceive` / `stepBuffers`, ActionController.luau:1035-1077 and 1339-1361.**
- **Immediate fire.** A release with the ball already inside the box fires at once (`immediateServerTime`).
- **Armed fire.** Otherwise the release arms for `BufferTime` 0.5 s and fires at the interpolated **entry** time (`entryServerTime(fraction)`).
- **Late grace.** `Receive.LateGrace` 0.08 s, players only (Config:221; TouchMath.luau:1693-1712, 1790-1812). A release up to 80 ms after the ball left the box still receives. The contact is placed at the last in-box instant: the exit side of the shell.

**PERFECT rule: `TouchMath.timingGrade` / `gradeTouch` / `centreDistance`, TouchMath.luau:1579-1635.**
- **Thresholds.** `Feedback.Grade` PerfectCentre 0.35, GoodCentre 0.75 (Config:1141-1144; TuneList:277-278).
- **What is measured.** The distance from the **box centre (= the root)**, per local axis, as a fraction of half-extent + r + HitTolerance 1.0.
- **Perfect zone.** ±2.29 sideways, ±0.96 perpendicular, ±1.73 along, all around the hip centre.
- **An armed (buffered) receive can never be PERFECT.** It fires on the shell. Its centre distance is 0.63 on the top face, 0.80 on the front face and 0.85 on the side faces, which grades GOOD at best (top), else early/late.

**T-201 receive ring: `ReceiveRing`, Config:1033-1045.**
- It closes at Aim 0.5, the middle of the PERFECT window.
- **Measured on straight paths (`ring.txt`).** The ring closes with the ball centre **at the root (y 3.0, 0 forward)** or, for a path aimed at the platform line, at y 1.8, 1.0–1.1 forward. The Stance platform centre is at y 2.08, 1.51 forward, so that point is *below/behind* the platform.
- This is **1.7–2.7 studs of travel after** the point where an armed receive would already have fired.

---

## 2. Arm layers on a receive, in order

**Layer order in `BodyAnimator.stepCharacter`, BodyAnimator.luau:1486-1624.**
1. **Hold.** `Stance` (Config:1880-1892), plus `StanceCharge` × charge (1894-1897): shoulders −15, elbows −10.
2. **Hold modifiers.** `shuffleLegs` → `idleBreath` (half weight on Stance) → **`pressAckLayer`** (1159-1174).
3. **One-shot `Receive`** (Config:2518-2534), via `sampleOneShot` (929-1017):
   - Keys: `@from` at 0, then **ReceiveContact at 0.05 (Linear)**, held to 0.10, ReceiveEnd at 0.28, `@hold` at 0.5.
   - Shoulders, elbows and wrists have Delay 0.01 and End 0.05.
   - Inside the sampler, **ReceiveRecoil** is added around the **PinFeet** foot pin (1001-1015).
4. **Additive / flight drift.**
5. **footPlant / footLevel.**
6. **§8 clamp.**
7. **`armReach` LAST** (1624, defined 1186-1274). It overwrites shoulder pitch/roll/yaw and elbow pitch at weight w.
8. **Then the rest.** Head look, sprint lean (added at write) and the block lean's rootPre.

**Which layer wins at the contact frame: `armReach`.** It runs after everything, and when the shot starts its post-contact weight is `w0` = the pre-contact weight, which is 1 whenever the ball is inside a reach sphere.
- **Reach spheres.** Radius 4.61 around each shoulder: `armLength` 1.682 × 0.995 + r + Slack 2.
- **Coverage.** 385 of 405 box points are inside a sphere (`analyse.py`).
- **What is under the IK.** For the first ~3 frames the one-shot pose is still mostly `@from` (Stance + last frame's reach).

**ArmReach: `src/shared/ArmReach.luau`, Config:1669-1694.**
- **Timing.** Lead 0.1, Release 0.15. PredictRadius 5 / PredictSteps 8 (closest pass, the fallback). Slack 2. Lean 10°. Soft 0.995.
- **Pre-contact (holds only).** `modeForHold("Stance") = "Receive"`. The target is the ball's predicted first entry into a reach sphere. A ball already inside and approaching gives tau 0 and `at = ball`: the arms track the drawn ball (BodyAnimator 1222-1253).
- **Post-contact.** `startOneShot` (654-658) sets `reachHit = {at = shot.start, w0 = st.reachW}`. `hit.pos` is frozen at the drawn ball on the **first animator step after the shot started** (1211-1213), which is already on the outgoing path. The weight is `w0·(1 − smoothstep(since/0.15))` (`postWeight`, ArmReach:539-544): 0.97 at +1 frame, 0.74 at 0.05 s, 0.26 at 0.10 s.
- **Targets: `ArmReach.targets`, ArmReach:334-344, Offsets.Receive = {Side 0.9, Down 1.0, Back 0}.** Each **hand part's centre** goes to ball − 1.0·Y ± 0.9·torso-right. That puts the hands 1.8 apart and 1 stud below the ball centre: the hands bracket the ball's lower half.
- **The solve (ArmReach:207-331).** It moves only shoulder p/r/y and elbow p, to put the hand centre on the target. **No term places the forearm midpoint or aims the platform normal.** The wrist is kept as the pose has it.
- **Lean (ArmReach:481-528).** The Waist tips up to 10°·w toward the ball. It never moves the root.

**ReceiveRecoil: `src/shared/ReceiveRecoil.luau`, Config:1587-1596.**
- **Weight.** smoothstep of the incoming speed over 50..90 studs/s (`Feedback.Tiers.Incoming`, Config:1158-1164). The incoming speed is the drawn ball's speed on the last frame (BodyAnimator 2266, 1926).
- **Envelope.** 0 until the contact key (`contactT` = keys[2].t = 0.05), full at +0.07 (shot clock **0.12 s**), gone at +0.23 (0.28 s).
- **Pose.** Shoulders −30, Elbows +15, Waist +10, Root back 0.2 / down 0.1, Knees 12.

**PinFeet / FootPin** (Config:1597-1602; startOneShot 627-641). This pins the ankles. The contact Root ends about 0.17–0.19 lower than the key, which drops the platform about 0.18.

**PressAck** (Config:1530-1554; PressAck.luau:61-67).
- **Pose.** Receive: Root −0.08 Y, Shoulders −4, Elbows −6, Hips +5, Knees −7.
- **Weight.** (1 − t/0.05)², full on the *release* frame. It is applied to the hold only, under the one-shot.
- **Armed press.** It decays up to 0.5 s before contact: no effect at contact.
- **Immediate press.** The platform drops about 4° on the press frame, inside `@from`.

**HitStop** (Config:1651-1662; HitStop.luau:32-34). Shots = {Spike, BlockPress} only. **There is no receive or dig hit-stop today.**

**Platform positions** (`measure.py`; "box" = (X, Y⊥, L along)):

| pose | platform centre (x, y, forward) | box (X, Y, L) | forearm slope |
|---|---|---|---|
| Stance c0 | (0, 2.08, +1.51) | (0, −0.04, +1.76) | 55° below horizontal |
| Stance c1 | (0, 1.91, +1.14) | (0, −0.38, +1.53) | 82° (arms almost hanging) |
| ReceiveContact + pin | (0, 2.56, +1.78) | (0, +0.51, +1.76) | 46° |
| ReceiveEnd | (0, 3.32, +1.96) | (0, +1.25, +1.53) | 5° |

**What the arms are doing at the exact contact frame.** They show the pose computed on the *previous* frame. BodyAnimator writes at PreSimulation (2323), after the RenderStep that drew the ball and fired the receive; Transforms show on the next render. That pose is:
- Stance (+ charge, + PressAck if the press was immediate),
- with ArmReach at w ≈ 1 putting the hands under/around where the ball was one frame earlier,
- with the platform at the Stance angle (55°).

The ReceiveContact platform arrives **4 rendered frames later** (shot key 0.05 s + 1 frame of display lag).

---

## 3. Where the ball is drawn at contact

**Local player.**
- `fireReceive` (ActionController:523-562) builds the prediction with `TouchMath.buildReceive`. The contact is `Trajectory.positionAt(old, t)` (TouchMath:137-151), i.e. **where the ball centre is on its incoming path at the entry time**. Nothing pulls it toward the platform or the body.
- `BallRenderer:Predict` (1067-1088) swaps the drawn track at once, with blend nil and drawDelay 0.
- `RedrawNow` (912-) re-places the ball **on the new path at `now`**. The entry instant was interpolated between frames, so **no rendered frame ever shows the ball at the contact point**:
  - the previous frame shows it still outside the inflated box;
  - the contact frame shows it 0–1 frame of outgoing travel past the turn, about 0.6–0.9 stud at 36–55 studs/s.
- The server answer blends prediction → server path over `ReconcileTime` 0.1 s (BallRenderer 543-571; Reconcile.blend). For a normal or armed receive the contact is identical, so the correction is about 0.

**Remote players and bots.**
- `onTrajectory` → `playTouch` → `startOneShot(st, "Receive")` (BodyAnimator 1796-1798, 1912-1926) starts the shot **when the broadcast arrives**.
- The drawn ball keeps its position and decays the offset onto the new path (BallRenderer 497-533): the along part over 0.1 s, the side part over `SideCatchupFrames` 2.
- **Drawn delay set to the lateness** (`BallTimebase`, Config:126-137). This happens only when the path stays beyond `RemoteDrawNear` 18 studs of the local root. Then the drawn clock sits at the contact and the ball turns at the remote's box shell, with the same 1-frame + 0.05 s pose lag as locally.
- **Within 18 studs** (a teammate, or a bot next to you): the delay is 0. The drawn ball keeps flying on the old path **past the contact, into or through the receiver**, for the whole lateness (at least `Bot.VirtualLatency` + replication; about 0.1 s at lag 0 is quoted in BallTimebase:6). It is then dragged back onto the outgoing path. At 60 studs/s that is about 6 studs of overshoot.

**Does anything move the drawn ball toward the body at contact?** **No.** The ball is never moved toward the body. The only post-contact smoothing is the ArmReach target, which moves the *arms* toward the frozen ball point.

---

## 4. Measurement

### 4a. Required 18-point grid (ball centre on the faces of the un-inflated box; root at y 3; forward = facing)

Columns:
- **gap@contact**: the frame the ball turns. Stance charge 0 / 1, with ArmReach w 1 and Lean 10.
- **gap@key**: 0.05 s later. ReceiveContact + pin, with ArmReach w 0.74 toward the frozen point.
- **Strict IK**: each forearm's platform midpoint aimed under the ball (ball resting on top), §8 limits, the ArmReach solver retargeted to the forearm point.
- **Bound**: the optimistic geometric bound. A platform point anywhere within 1.43 of its shoulder, ball contact from any direction.

All values are in studs.

| zone (depth/height/side) | ball (x, y, fwd) | gap@contact c0 / c1 | gap Stance, no reach | gap@key | strict: arms-only short by | +lean 10 | +root 0.5 | +root 1.0 | bound short by (arms / +lean) | verdict |
|---|---|---|---|---|---|---|---|---|---|---|
| near/low/left | (−4.60, 2.31, −0.40) | 0.79 / 0.79 | 2.72 | 1.18 | 4.57 | 4.48 | 4.07 | 3.58 | 2.44 / 2.24 | out of reach, needs > 2 studs of body |
| near/low/centre | (0, 2.31, −0.40) | −1.06 / −1.00 | 0.40 | −0.59 | 1.34 | 1.36 | 0.85 | 0.37 | 0 / 0 | inside the body (behind root) |
| near/low/right | (+4.60, 2.31, −0.40) | 0.79 / 0.79 | 2.72 | 1.18 | 4.57 | 4.48 | 4.07 | 3.58 | 2.44 / 2.24 | out of reach |
| near/mid/left | (−4.60, 3.00, 0) | 0.64 / 0.65 | 2.64 | 1.05 | 4.34 | 4.25 | 3.84 | 3.35 | 2.30 / 2.07 | out of reach |
| near/mid/centre | (0, 3.00, 0) | −0.98 / −0.98 | 0.21 | −0.65 | 0.56 | 0.57 | 0.09 | 0.05 | 0 / 0 | ball centre = root (in the pelvis); root 0.5 |
| near/mid/right | (+4.60, 3.00, 0) | 0.64 / 0.65 | 2.64 | 1.05 | 4.34 | 4.25 | 3.84 | 3.35 | 2.30 / 2.07 | out of reach |
| near/high/left | (−4.60, 3.69, +0.40) | 0.68 / 0.70 | 2.72 | 1.11 | 4.25 | 4.16 | 3.78 | 3.26 | 2.28 / 2.02 | out of reach |
| near/high/centre | (0, 3.69, +0.40) | −0.50 / −0.50 | 0.39 | −0.29 | **0.00** | 0.00 | 0.00 | 0.00 | 0 / 0 | **arms only** (ball against the chest) |
| near/high/right | (+4.60, 3.69, +0.40) | 0.68 / 0.70 | 2.72 | 1.11 | 4.25 | 4.16 | 3.78 | 3.26 | 2.28 / 2.02 | out of reach |
| far/low/left | (−4.60, 0.81, +2.20) | 1.40 / 1.39 | 2.61 | 1.64 | 5.26 | 5.08 | 4.76 | 4.26 | 2.91 / 2.70 | out of reach |
| far/low/centre | (0, 0.81, +2.20) | −0.34 / −0.35 | −0.11 | −0.10 | 2.76 | 2.56 | 2.26 | 1.77 | 0 / 0 | not from above; only from behind (bound) |
| far/low/right | (+4.60, 0.81, +2.20) | 1.40 / 1.39 | 2.61 | 1.64 | 5.26 | 5.08 | 4.76 | 4.26 | 2.91 / 2.70 | out of reach |
| far/mid/left | (−4.60, 1.50, +2.60) | 1.27 / 1.26 | 2.53 | 1.48 | 5.01 | 4.81 | 4.51 | 4.01 | 2.78 / 2.54 | out of reach |
| far/mid/centre | (0, 1.50, +2.60) | −0.58 / −0.59 | −0.31 | −0.41 | 2.30 | 2.09 | 1.81 | 1.32 | 0 / 0 | strict > 1 root; bound OK |
| far/mid/right | (+4.60, 1.50, +2.60) | 1.27 / 1.26 | 2.53 | 1.48 | 5.01 | 4.81 | 4.51 | 4.01 | 2.78 / 2.54 | out of reach |
| far/high/left | (−4.60, 2.19, +3.00) | 1.29 / 1.28 | 2.60 | 1.47 | 4.85 | 4.62 | 4.35 | 3.85 | 2.76 / 2.50 | out of reach |
| far/high/centre | (0, 2.19, +3.00) | −0.52 / −0.54 | −0.00 | −0.40 | 1.98 | 1.75 | 1.49 | 1.00 | 0 / 0 | strict needs 1 stud; bound OK |
| far/high/right | (+4.60, 2.19, +3.00) | 1.29 / 1.28 | 2.60 | 1.47 | 4.85 | 4.62 | 4.35 | 3.85 | 2.76 / 2.50 | out of reach |

**How to read the gap column.**
- **Every side zone (x = ±4.6): the arms visibly miss.** ArmReach clamps at Soft × arm and "visibly misses" by 0.64–1.40 studs on the contact frame, and by 2.5–2.7 studs without the reach layer.
- **Centre zones: negative gaps.** The IK drags the **hands** to 1 stud under the ball and 0.9 to each side. The ball then overlaps the hands/wrists while sitting only 0.4–0.9 above the platform plane and 0.7–1.9 studs *past* the platform zone toward or beyond the hands (`timeline.md`, "above / along" column). **The ball is in the hands, not on the forearms.**

### 4b. The entry shell (where an armed receive and every bot receive actually fire)

From `results.md`.

**Top-face entry (ball descending; ball centre 1.74 above the tilted root plane):**
- **Centre (x 0).** gap@contact −0.38…+0.25. The strict arms-only shortfall is 0.48–0.69 (back to platform line) and 1.83 at the front edge. It needs a root shift of 0.5–1 stud.
- **x ±2.3.** gap@contact −0.36…+0.55. Short by 2.07–2.89.
- **x ±4.6.** gap@contact 0.94–1.70. Short by 4.3–4.8.

**Front-face entry (x 0 / ±4.6):** gap@contact 0.29–0.49 / 1.85–1.97. Short by 2.9–3.5 / 5.3–5.7. **0 % is arm-reachable** even under the optimistic bound; 37 % with a 1-stud root shift.

**Side-face entry:** gap 1.54–2.06. Short by 5.3–5.8.

**Optimistic bound, share of the top-face shell reachable** (`bound.txt`): arms only 28 %, +lean 10° 33 %, +root 0.5 46 %, +root 1.0 59 %.
- **Reachable strip, arms + lean:** |x| ≤ 2.39 (L 0), 2.24 (platform line), 1.22 (front edge), out of 5.54.

### 4c. Dense grid (405 ball centres through the box; `analyse.py`) and reach numbers

**Reach (straight arm, from the shoulder joint, which sits 0.5 inboard of the arm axis):**

| segment | length (studs) |
|---|---|
| shoulder → hand centre | 1.682 |
| shoulder → wrist | 1.570 |
| shoulder → platform zone | **1.15–1.43** |
| shoulder → ball centre, for the ball to rest on the platform | **≤ 2.87** |

The receive box reaches **5.5 studs sideways** from the root, and the shoulders sit at ±1.

**Reachability:**
- **Strict** (ball resting on the platform from above): arms only **1 %** (3/405), +lean 10° 1 %, +root 0.5 **2 %**, +root 1.0 **4 %**.
- **Optimistic bound** (any contact direction; 1235 points): arms 30 %, +lean 36 %, +root 0.5 48 %, +root 1.0 61 %.

**As built at the contact frame** (Stance + ArmReach w 1): gap median −0.09, p10 −0.97, p90 +1.25. Only **15 % are within ±0.25 stud**; 13 % miss by more than 1 stud.

**At the 0.05 s key, to the frozen point:** median +0.30, within ±0.25 only 21 %. By then the ball itself has left (§4d).

### 4d. Frame by frame, 60 fps (`timeline.md`)

**Scenario.** A 60 studs/s serve descending at 40°, aimed at the platform line. The armed entry is at y 3.31, 2.94 studs forward. The outgoing pass is 43 studs/s, up and forward.

| render | ms from contact | gap | ball centre above platform plane / along | body shown |
|---|---|---|---|---|
| N−1 | −8 | −0.42 | +0.40 / −1.07 | Stance + pre-reach (ball in the hands, past the wrists) |
| **N (turn)** | +8 | −0.37 | +0.90 / −0.71 | Stance + pre-reach; ball already 0.2 along the new path |
| N+1 | +25 | +0.32 | +1.60 | shot t 0, reach w 1 to the frozen point |
| N+2 | +42 | +1.01 | | shot t 17 ms |
| N+3 | +58 | +1.74 | | |
| **N+4** | +75 | **+2.56** | | **ReceiveContact reached (t 50 ms)**: ball 2.6 studs off the platform |
| N+7 | +125 | +4.86 | | recoil just starting to matter |

A 100 studs/s spike gives the same picture: at the turn the ball sits 1.23 studs past the platform toward the hands, then the gap is +2.73 at the contact key. **The platform never meets the ball on screen.** The ball turns between the hands, then the arms rise into an empty space 2–3 studs behind it.

---

## 5. ArmReach target vs where the forearms need to be

**The IK targets the HAND part centres, not the forearm.**
- **Targets.** ball − (0, 1.0, 0) ± 0.9·right. `ArmReach.targets` (ArmReach:334-344) feeds `solve`'s `handOf(...).Position` (ArmReach:112-125, 245-254).
- **Why this misses the platform.** For the ball to rest on the platform, each forearm's 0.15–0.45 zone must lie **1.44 under the ball centre**, ±0.5 sideways (forearms touching), with the forearms continuing *beyond* the ball toward the hands.
- **Where the hands actually go.** With Down 1.0 / Side 0.9, the hand centres sit at the ball's lower flanks. The forearms then rise behind the ball toward the shoulders.
- **Measured result.** The ball centre sits **0.4–0.9 above the platform plane** (needs 1.44) and **0.7–1.9 past the platform zone toward the hands** (needs about 0). The hands also open from 1.14 (Stance) to 1.8 apart.
- **The config already admits it.** Config:1690 says "the hands just past the platform under the ball", and Config:1685-1686 notes the 2-stud torso keeps the sheet hands 2.4 studs apart.

**The platform normal is not aimed anywhere.**
- The solve uses position only, 4 DoF, and keeps the pose's wrist.
- The forearm angle falls out of whatever shoulder pitch/roll/yaw puts the hand there: about 55° in Stance and 46° in ReceiveContact.
- There is no term pointing the platform normal at the pass target or matching the incoming direction.

**The frozen post-contact target is already off the contact point.** It is the drawn ball one animator step after the shot start, i.e. on the outgoing path (BodyAnimator:1211-1213). It never follows the ball out, and it is released over 0.15 s.

**Waist lean helps little.** 10° moves the shoulders about 0.2 stud. Covering the box would take a body move: a root/hips shift, or a crouch for low balls.

---

## 6. Interactions

**ReceiveRecoil vs contact.**
- The envelope is 0 until the contact key (0.05) and peaks at 0.12 s shot time, with Recover 0.28.
- So **it never pulls the arms away before or at the contact frame**. The ball turned about 4 frames before the recoil even starts.
- On a hard dig (weight 1 at ≥ 90 studs/s) the platform swings back 30° and the elbows fold, while the ball is 4–6 studs away going up and forward.
- This reads as the arms flinching *after* a ball that has already bounced off: it adds to the "reflected" look rather than causing it.
- Soft serves (< 50 studs/s) get no recoil.

**Hit-stop on hard digs (planned 1–2 frames).**
- `HitStop.contactAt` uses keys[2].t (HitStop.luau:40-56). For Receive that would freeze **the 0.05 s ReceiveContact pose**: 3–4 frames *after* the ball turned, with the ball 2–3 studs gone.
- As keyed today, a receive hit-stop would freeze an empty platform. It needs the contact pose to be on screen on the turn frame first (key at about 0 / one frame), with the hold armed on the touch, as the spike's `contactShift` does.

**Dive contacts.**
- **Dive box.** Root + forward 1.5, −1.5 up; 3.5 × 2 × 5; live 0 → 0.65 s (Config:301-322).
- It fires on box entry like the receive.
- The dive pose is a fixed timeline from the **dive press**: `diveKeys`, DiveContact at 0.25 s (PoseMath:1060-1077; Config:1836-1853).
- `playTouch` starts nothing for a "Dive" touch (BodyAnimator:1796-1805), and ArmReach has no Dive mode.
- So a dive contact lines up with the DiveContact pose only if the ball happens to enter at 0.25 s. Otherwise the ball turns wherever it meets the box during the lunge/recovery.

**Receive ring (T-201).**
- It closes at the middle of the PERFECT window: the ball centre at or near the root.
- That is 1.7–2.7 studs of travel past the point an armed press would fire, and at or below/behind the Stance platform. Measured gap there: −0.5…−1.4 (ball sunk into the arms/body).
- Players who follow the ring get contacts *inside* the body. Players who pre-press (the 0.5 s buffer) get contacts on the outer shell, up to 5.5 studs out. Neither group gets contacts on the platform.

**Also visible:** `Debug.ShowHitboxes = true` (Config:19). The human sees the big slab, and the ball turns on its inflated skin.

**Test gap:** `tests/HitboxBody.spec.luau:47-49` only checks that the forearms are *inside* the receive box at ReceiveContact. Nothing checks that the box (or the fire point) is near the forearms.

---

## 7. Causes of the "reflects off" look, ranked

1. **The touch fires on the skin of a huge, root-centred box, not at the platform.**
   - The box is 9.2 × 1.6 × 6 + ball radius = 11.1 × 3.5 × 7.9 studs, centred on the hips (TouchMath:1302-1316, Config:205-221). Armed receives, bots and late-grace receives all turn the ball on that inflated skin, at client tolerance 0.
   - Only about 1 % of contact positions can be met with the ball resting on the forearms using arms alone, and 4 % with a 1-stud body shift. Even the optimistic bound gives 28–33 % of the top face, |x| ≤ ~2.3.
   - Side and front entries turn 1–2 studs (with reach) or 2.5–3 studs (without) from any arm.
2. **The contact pose arrives late.**
   - The Receive one-shot starts *on* the touch. ReceiveContact is at +0.05 s with a 0.01 shoulder delay (Config:2525-2533).
   - Add one display frame, since BodyAnimator writes at PreSimulation after the RenderStep that fired.
   - The platform reaches its contact pose about 4 rendered frames after the turn, when the ball is already 2.5–2.7 studs away. On the turn frame the body shows Stance.
3. **The ball is never drawn at the contact point.**
   - The entry is interpolated between frames and `RedrawNow` draws the new path at `now` (BallRenderer:912-, ActionController:1407-1413).
   - The previous frame shows the ball outside the shell; the turn frame shows it already 0.2–0.9 stud on its way out. There is no frame with the ball touching anything.
4. **ArmReach places the hands, not the platform.**
   - Offsets.Receive {Side 0.9, Down 1.0} puts the hand centres beside and under the ball. The ball ends up between the hands/wrists, 0.4–0.9 above the platform plane and 0.7–1.9 studs past the platform zone. The platform angle is never aimed.
   - After the touch the target freezes one frame along the outgoing path and releases over 0.15 s. The arms never follow through *with* the ball.
   - Outside its reach it "visibly misses" by 0.6–2 studs, by design (ArmReach header).
5. **The PERFECT/ring point is the root (hip) centre**, not the platform (TouchMath:1579-1614, Config:1141-1144, ReceiveRing).
   - Following the ring turns the ball inside the body/arms (gap −0.5…−1.4).
   - Pre-pressing turns it on the outer shell, and an armed receive can never grade PERFECT.
   - So the two ways to play produce two different wrong pictures.
6. **Remote receivers near you, including teammates and bots within 18 studs, are drawn late.** The drawn ball flies through them for the full lateness on the real clock, then is dragged onto the outgoing path (BallRenderer:497-533, BallTimebase). Their shot also starts at broadcast arrival.
7. **Secondary, after the fact.**
   - ReceiveRecoil swings the platform back 30° at 0.12 s on hard balls, a flinch away from a ball that has left.
   - PressAck drops the platform 4° on an immediate-press frame.
   - The visible hitbox slab advertises where the turn really happens.
   - No receive hit-stop exists. If one is added keyed at keys[2] (0.05), it would freeze an empty platform.

---

Files in this folder:
- `measure.py`, `analyse.py`, `timeline.py`, `bound.py`: the port and the runs.
- `results.md`: full grids.
- `timeline.md`: frame-by-frame.
- `bound.txt`: the optimistic bound.
- `ring.txt`: the PERFECT-ring points.
- `rows18.json`: the 18-point rows.
