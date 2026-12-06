# Side receive: what our build does today, and what the rig can and can't do

The "our build" slice of the side-receive research (`PROMPT.md` in this folder). It covers the code and docs at `a61eb24`.

**Method.**
- I read the code and the docs listed in the prompt.
- I ported the receive geometry to Python, offline: `PoseMath` legs (anklePoints / legIK / pinFeet), `ArmReach` (torsoFrame / solve / solvePlatform / lean) and `ReceiveContact` (budget / zonesFor / zoneDelta / body / platform).
- The scripts are in the session scratchpad (`rig.py`, `validate.py`, `options.py`, `combos.py`), not in the repo.
- **Validation:**
  - The port reproduces `ReceiveContact.spec` row 24: arms only 2, body 20, + cheat 50 of 243 points, mean gap 3.26 → 2.05. The spec prints 21 / 51 and 3.26 → 2.04 (STATUS-A.md:7129).
  - It reproduces the Stance ankles Q-147 quotes: left −1.84 / −0.53, right −1.94 / −0.32 (STATUS-A.md:7069).
  - It reproduces the live hip shift of ±1.05: 1.045 in the port; the Studio re-shoot measured ±1.06 (STATUS-A.md:7176–7178).
- **What "reach" means here.** A ball is placed at side `x` from the platform sweet spot, coming from the front (`vIn` = row 24's). The pipeline is the live one: budget → zones → `body` at full weight → the budget lean → `solvePlatform`. "Gap" is the distance from the platform point to the platform target on the ball's surface; this is row 24's gap, about T-206's miss.
- **Tags.** Numbers from the port are offline `[I]` until a lune row confirms them. Anthropometric reference values marked `[I]` are from memory; the biomechanics agent should confirm them.

---

## 1. Rig geometry (T062, every player and bot)

| quantity | studs | % of height | source |
|---|---|---|---|
| standing height (head top − floor) | **5.089** | 100 | Config.luau:3357 |
| HumanoidRootPart centre, standing | 3.0 | 59 | BotBrain.luau:58–59 |
| Root pivot (= hip joint height), standing | 2.0 | 39.3 | ArmReach.luau:47 (root a0 −1); MOTION_ROOT_FEET_SPACING.md:5; BotBrain.luau:59 |
| thigh (hip → knee) | 0.8217 | 16.1 | RunCycle.luau:208–216 |
| shin (knee → ankle) | 0.9264 | 18.2 | RunCycle.luau:208–216 |
| leg, thigh + shin | **1.7481** | 34.4 | RunCycle.luau:212 |
| ankle → sole | 0.2519 | 4.9 | RunCycle.luau:209, 213 |
| hip joint spacing | **1.0** (±0.5) | 19.7 | BodyAnimator.luau:320; RunCycle.luau:217 |
| shoulder joint spacing | **2.0** (±1.0) | 39.3 | ArmReach.luau:50–51 |
| shoulder joint height, standing | 3.763 | 73.9 | port FK of ArmReach.luau:47–51 |
| hip → shoulder line (pivot → shoulder joint) | 1.763 | 34.6 | ArmReach.luau:47–51 (0.2 + 0.2 + 0.8 + 0.563) |
| shoulder joint → elbow joint | 0.884 | 17.4 | ArmReach.luau:50, 54 (the R15 upper arm hangs 0.5 outboard of its joint) |
| elbow → wrist | 0.7595 | 14.9 | ArmReach.luau:54, 58 |
| wrist → hand centre | 0.125 | 2.5 | ArmReach.luau:58 |
| straight arm, shoulder joint → hand centre | **1.689** (1.682 with the Stance's wrist −20) | 33.2 | port of `ArmReach.armLength` (ArmReach.luau:142–145); Config.luau:1926 says "~1.60" |

**Converting research "% of height" to studs.**
- **Trunk and arm distances:** 1 % of height = 0.0509 stud.
- **Leg-driven distances** (stance width, step length, hip travel): our proportions are not human, so scale them separately.
  - Our hip height is 39.3 % of height; a real athlete's is ≈ 53 % `[I]` (Drillis & Contini / Winter tables).
  - Keeping the same leg angles therefore means 1 % of real height ≈ 5.089 × 0.393 / 0.53 / 100 ≈ **0.0377 stud**.
  - Equivalently, express leg-driven research numbers as a fraction of leg length; our leg plus sole is 2.0 studs.
- **Arms:** shoulder → wrist is 1.643, 32.3 % of height, about human (≈ 33 % `[I]`).
- **Shoulders:** they are ~1.7–1.9× too wide (39 % of height against ≈ 21–23 % between the joint centres `[I]`). This is why the far arm must cross a lot of chest to reach a side ball (§2.4).
- **Legs:** they are short, ~74 % of human proportion relative to height.

**The Stance hold** (Config.luau:2129–2141) is what the receive layer starts from (`ArmReach.modeForHold`, ArmReach.luau:76–77).
- **Root and trunk:** Root pitch −14, offset (0, −0.4, 0) (Config.luau:2130); Waist pitch −18 (2131). The trunk leans 32° forward.
- **Hip height:** the hips sit at the pivot plus the offset, **1.6 studs above the floor (31.4 % of height)**.
- **Legs:** LeftHip (62, 24, −5), RightHip (50, 24, −3), knees −48 / −42 (Config.luau:2136–2139).
- **Ankles**, from `PoseMath.anklePoints` (PoseMath.luau:1279–1296) in the pivot frame (X right, Y up, −Z forward):

  | legs | left ankle | right ankle | width | stagger |
  |---|---|---|---|---|
  | T062 (live: BodyAnimator.luau:470–471 read the rig's attachments) | (−1.141, −1.775, −0.502) | (1.144, −1.869, −0.302) | 2.285 (45 % of height) | **0.200**, left foot ahead |
  | R15 default (BodyAnimator.luau:319; the tests' `LEGS`, ReceiveContact.spec.luau:1023, ReceiveCoverage.luau:42) | (−1.173, −1.843, −0.527) | (1.176, −1.943, −0.318) | 2.35 | **0.209** |

  The Stance ankles also differ by ~0.09 in height left vs right (the hip pitch 62 vs 50 asymmetry). That is the source of the "0.20–0.21 stagger" T-205 closes on a lunge (STATUS-A.md:7094, 7101).
- **Arms:**
  - The shoulders sit at height 3.144, 0.82 ahead of the root.
  - The hands are at (±0.568, 1.766, −1.673).
  - The Stance platform point is at (0, 2.047, −1.53), **1.15 below the sweet spot** (0, 3.2, −1.4). The sweet spot is Forward 1.4 / Up 0.2 (Config.luau:1756–1757; ReceiveContact.luau:151–155), and the platform IK lifts the platform to it.

**Fidelity caveat (a finding).** The receive rows (ReceiveContact.spec.luau:1023) and T-206's coverage tool (ReceiveCoverage.luau:42) solve on the **R15 default legs, 0.863 / 0.9725**, which are 5 % longer than the live T062 legs, 0.8217 / 0.9264. That matters at the lunge's limit (§2.3, §6).

---

## 2. The side lunge today, step by step

One frame of BodyAnimator's receive layer runs in this order (BodyAnimator.luau:1316–1505, called after `clampPose` at 1857–1860):

1. **Predict and smooth.**
   - `ReceiveContact.frame` predicts the contact `tc / pc` on the drawn path, as the closest approach to the sweet spot (ReceiveContact.luau:158–209, 843–912).
   - No box entry is passed yet (T-206, STATUS-C.md:1054–1057). Part 2c is to wire it.
   - `pc` is sprung with half-life 0.04 s and a 40 studs/s cap (ReceiveContact.luau:212–237).
2. **Budget per axis in the root's frame** (ReceiveContact.luau:267–305; caps at 268–272).
   - **Sideways:** lunge 2.5 → hips 1.0 → lean 1.6 × sin 15 = 0.41 → arms 0.3 → slide 0.4 → cheat 0.5. The total `reachTotal` is **5.11** (ReceiveContact.luau:805–807).
   - Config: LungeReach 1766, HipShift 1767, SpineHeight / MaxLean 1769–1770, ArmSide 1803, SlideMax 1772, CheatMax 1786.
   - These caps are bookkeeping. What the body really delivers is below.
3. **Zones.** `side` is the lunge share / 2.5; the height is `d.Y + Up` against LowY −1.2 / WaistY 0.2 / HighY 1.8. The blend is 3 × 3 tent weights (ReceiveContact.luau:316–336, 480–483; Config.luau:1773–1775).
4. **Zone keys** (Config.luau:1831–1844; Right = `PoseMath.mirror(Left)`, ReceiveContact.luau:488–507, PoseMath.luau:1005–1023):
   - WaistLeft: Waist roll **30** (inside shoulder down);
   - LowLeft: Root pitch −6, Waist pitch −8, roll 30;
   - HighLeft: Waist pitch 6, roll 18;
   - centre keys: a forward fold for low balls and a sit-up for high ones;
   - **no yaw anywhere** (T-205).
5. **Hips** (ReceiveContact.luau:587–591):
   - shift = (lunge × LungeHip 0.6 + hip share) × w, down only and ≤ DropMax 0.7 (Config.luau:1822–1823);
   - rate-limited to HipSpeed 12 studs/s (Config.luau:1768);
   - asked for at most 2.5 × 0.6 + 1.0 = 2.5 studs sideways.
6. **Far foot** (ReceiveContact.luau:601–624):
   - It stays planted until the far leg's flat spread (hip → ankle, measured from the ankles' mean depth) passes **LegFlat 1.3** (Config.luau:1826).
   - Past that it slides sideways only, toward the ball, up to **SlideMax 0.4** (Config.luau:1772; T-205 sideways-only at 616–617).
   - Past the slide, **the hip shift gives way**: it is pulled back toward the far foot (619).
7. **High-zone cap, A-197** (ReceiveContact.luau:625–660).
   - For the High share `h`: the drop fades by `h`, the legs may straighten to FootPin.Reach 0.99 instead of LegReach 0.95 (Config.luau:1830, 1851), and the sideways shift is capped (closed form) at what both legs reach with no drop.
   - Result: **high side balls keep only ±0.12 of hip shift** in the port (T-205 measured ±0.13, STATUS-A.md:7123).
8. **Near foot** (ReceiveContact.luau:661–685):
   - It steps **straight out sideways by StepOut 1.3 × the shift** (Config.luau:1824) and lands at the far foot's depth (T-205, 665–668).
   - It is capped at **StepFlat 1.0** flat from its hip (670–683; Config.luau:1829), and lifted StepLift 0.2 × sin(πw) mid-step (686).
9. **Legs re-solved.**
   - `PoseMath.pinFeet` (PoseMath.luau:1354–1407) runs `legIK` per leg (1537–1604). The hip yaw is kept from the pose (1557, 1403), and every step is clamped to §8.
   - The drop is limited so the far hip stays ≥ spread × cot(FarAbduct 45°) above its ankle (ReceiveContact.luau:721–732; Config.luau:1828).
   - Bisections back off the drop, then shorten the step, if a foot can't land (733–760).
   - The stepping leg turns ≤ FrameCap 12° a frame (763–767), and the soles are levelled by `footPlant` (768; PoseMath.luau:848–878).
10. **Spine lean.**
    - `ArmReach.lean` tips the Waist (pitch and roll by a numeric gradient) toward the platform target, by MaxLean 15 × the spine share (BodyAnimator.luau:1460–1473; ArmReach.luau:482–529).
    - It is clamped to the Waist's §8 roll **±40** (PoseMath.luau:95), so the zone key's 30 plus the lean stops at 40.
11. **Platform IK.**
    - `ArmReach.solvePlatform` (ArmReach.luau:607–643) solves **both arms** so the mean of the two forearm points, Proximal 0.25 up from each wrist (ReceiveContact.luau:424–436; Config.luau:1783), lands on the target on the ball's surface along the platform normal (ReceiveContact.luau:392–422).
    - Each arm is a Levenberg–Marquardt solve inside §8 (ArmReach.luau:208–332), straight-arm reach clamped at Soft 0.995 (Config.luau:1922).
    - Each angle moves ≤ 6° a frame, or 12° in the last 0.1 s (ReceiveContact.luau:386–389; BodyAnimator.luau:1486–1489).
12. **Cheat** (ReceiveContact.luau:439–455): a draw-only nudge of ≤ 0.5. It is **not wired yet**; it belongs to part 2c (STATUS-C.md:1025; STATUS-A.md:7202).

### 2.1 Hard limits and what binds

| limit | value | where | binds? |
|---|---|---|---|
| hip abduction (§8 hip roll) | −30 … **+50** | PoseMath.luau:89; ANIMATION_RESEARCH.md:176 (clinical 40 + 10) | **yes**: the far leg sits on 50.0 at full lunge (port) |
| LegFlat (far leg's flat spread before it slides) | 1.3 | Config.luau:1826; ReceiveContact.luau:612 | **yes**: with the slide it sets the hip shift |
| SlideMax | 0.4 | Config.luau:1772 | **yes**: the far foot slides the full 0.40 at x ≥ 2 |
| StepFlat (near foot ≤ this from its hip) | 1.0 | Config.luau:1829 | no at 50° (the near foot lands 1.36 out, 0.86 from its hip) |
| FarAbduct (drop room) | 45° | Config.luau:1828 | caps the drop of a wide lunge (waist drop 0.00, low 0.07) |
| LegReach / FootPin.Reach | 0.95 / 0.99 × (thigh + shin) | Config.luau:1830, 1851 | 0.95 caps the planted legs; 0.99 only for the High share |
| DropMax | 0.7 | Config.luau:1823 | not reached sideways |
| Waist roll (§8) | ±40 | PoseMath.luau:95; ANIMATION_RESEARCH.md:182 (clinical 30) | **yes** at waist (30 key + lean → 40) |
| far shoulder adduction / internal rotation (§8) | roll ≥ −40, yaw ≥ −80 | PoseMath.luau:86 | **yes, the last limit**: see §2.4 |
| CheatMax | 0.5 (draw-only) | Config.luau:1786 | not wired |

**The hip-shift formula that falls out.** Max sideways shift ≈ LegFlat + SlideMax − the Stance's far-leg spread (|ankle X| − 0.5 ≈ 0.64, plus its depth part) = 1.3 + 0.4 − 0.65 ≈ **1.05**. That is the port's **1.045** on the T062 legs and 1.01 on the test legs.

At a full lunge:
- the far ankle has slid to X −0.74 and the near ankle stepped to X **+2.50** (a 1.36 step);
- the stance is **3.24 wide** ankle to ankle (64 % of height), both ankles at depth −0.50;
- the hips are 1.045 to the side, 0.17 nearer the near foot than the middle of the base.

Row 23 prints hips up to 1.54 as a magnitude (with fore / aft and drop) and slide 0.40 (STATUS-A.md:6945).

### 2.2 Max sideways reach of the platform as built (port, T062 legs, ball centre at the sweet spot's depth)

| height (d.Y) | gap ≤ 0.15 (on the forearms) | ≤ 0.65 (closed by the 0.5 cheat) | ≤ 1.0 (T-206's "within 0.5 with cheat") | max platform X | hips X |
|---|---|---|---|---|---|
| Low (−1.4) | to **2.0** | 2.75 | 3.25 | 3.14 | 1.05 |
| Waist (0) | to **3.0** | 3.75 | 4.0 | **3.21** | 1.05 |
| High (+1.6) | to **1.5** | 2.0 | 2.5 | **2.13** | 0.12 |
| platform only (no body, Reach lean 10) | 1.0 | n/a | n/a | 1.33 | 0 |

Beyond the max, gap ≈ side − max X. At waist: x 4.0 → 0.81; 5.0 → 1.79; 5.5 → 2.29.

**Against the receive box.**
- The box is centred on the root, 9.2 wide (Config.luau:207–214; TouchMath.luau:1302–1316). Its side skin plus the ball radius (0.9375, Config.luau:113) is **5.54** from the sweet spot's line, or **6.23** with the Zone ×1.15 multiplier (Config.luau:358).
- The built platform therefore stops **~2.3 studs short of the side skin at waist height, ~2.4 at low and ~3.4 at high**. A ball at the skin is 2.0–2.3 (waist) / 3.0–3.4 (high) from the platform.
- That matches T-206's Outside group: median miss 2.07 on, 1.85 after the cheat (STATUS-C.md:1048).

### 2.3 Live-rig finding: the far foot misses its pin on the T062 legs

- On the T062 legs (live), the far leg needs more than 50° of abduction at LegFlat 1.3: 1.661 × sin 50 = 1.27 < 1.3.
- `legIK` ends on the limit and the far ankle misses its planted point by up to **0.095**: 0.059 inward, 0.049 down, 0.057 forward (port, x ≥ 4).
- On the test legs it misses by **0.000**. So row 23's "legs land ≤ 0.03" (ReceiveContact.spec.luau:1093–1104) passes on legs the game doesn't use.
- The live far foot skates ~0.06–0.08 and sinks ~0.05 at full lunge `[I]`.
- **Fix candidates:** LegFlat derived from the rig (len × sin 50 ≈ 1.27), or a pelvis roll (§4d, which removes it).

### 2.4 What binds last: the far arm

At the limit, the port puts the far arm on three §8 limits at once: shoulder pitch 139–163, roll **−40** (max adduction across the chest), yaw **−80** (max internal rotation). The near arm then over-abducts (roll 86–136) to drag the forearm mean outward.

| ball | waist roll | near shoulder (p, r, y) | far shoulder (p, r, y) |
|---|---|---|---|
| waist x 3.0 | −30 | (−28, 86, 45) | (124, −40, −80) |
| waist x 5.3 | −40 | (−29, 123, 100) | (143, −40, −80) |
| high x 4.0 | −33 | (−15, 136, 94) | (163, −40, −80) |

- So past ~3 studs it **isn't a platform any more**: the near arm reaches out above the shoulder and the far arm is jammed against the chest.
- The 2.0-wide shoulders (§1) make the far arm's job harder than a human's.
- A trunk yaw toward the ball doesn't help: Waist yaw 10 / 20 / 30 gives max X 3.22 / 3.23 / 3.24 at waist. **The T-205 square chest costs ≈ 0 reach.**

---

## 3. Constraints from the human's picks

| pick | what it means for the side receive | file:line |
|---|---|---|
| **Root never moves or turns** (3:15 PM: "make sure it doesn't affect how the ball moves") | The real ball, the hitbox, the touch timing, the grades and anything the server or sim reads stay as they are. The receive box is centred on the root's position and yaw, and the default hash a1ba1027 must be measured on every receive-contact commit. | TASKS.md:48, :78; T-205 scope TASKS.md:1736; ReceiveContact.luau:4–6; TouchMath.luau:1302–1316 |
| Option B (touch at the closest approach) is out | The touch stays on the box skin; only the pose and the drawn ball can close the gap | ANSWERS.md:22 |
| **Chest square to the root** (T-205) | Trunk yaw within 10° of the root's look; no Waist yaw and no near-hip turn-out in the keys | TASKS.md:1739; Config.luau:1832–1834; STATUS-A.md:7091; row 28 ReceiveContact.spec.luau:106–110, 1569–1570 |
| **Feet on the same depth line** (T-205: "both the feet in the same x axis") | The near foot lands at the far foot's depth; the slide is sideways only; ankle depth Δ ≤ 0.15 | TASKS.md:1727, 1741; ReceiveContact.luau:608–617, 663–669; Config.luau:1815 |
| **Legs move, not the trunk turn** (T-205) | The reach comes from width, knees, the sideways trunk lean and the arms | TASKS.md:1727, 1741 |
| **Foot slide ≤ 0.4** (10:40 AM: "the feet may slide on the widest balls") | The far foot only, and only past LegFlat | Config.luau:1772; TASKS.md:1747; ReceiveContact.luau:613–618 |
| **Draw-only cheat ≤ 0.5** ("Keep both") | A nudge of the drawn ball onto the forearms, eased in over 0.05 s, the sideways part gone 0.05 s after the touch; never the real path | Config.luau:1786–1789; ReceiveContact.luau:439–455; TASKS.md:48, :78 |
| "Lean to make up the distance, kind of like a lunge" | Cosmetic route A | TASKS.md:1758 (T-202 picks) |
| With ShiftLock (default on) the root faces the camera | "Square to the root" = square to the camera | Config.luau:1076 (FaceCamera), :1537 (ShiftLock); TASKS.md:1746 |

---

## 4. Feasibility of real-technique options with the root fixed

All extra reach below is the **max platform X gain at Low / Waist / High** against the baseline 3.14 / 3.21 / 2.13, from the port.

### (a) Shuffle: both feet step sideways before contact

**What it is in our terms.** Translate the whole lower body by S toward the ball (Root offset X + S, both planted ankles + S), then run today's lunge on top for the rest.

**Is it possible?** Mechanically, yes.
- The Root's offset is unclamped (ANIMATION_RESEARCH.md:184, "Root: no clamp").
- `pinFeet` takes any pins (PoseMath.luau:1354–1407).
- The legs, trunk and arms see the same relative geometry, so the gain is exactly **+S** at low and waist.

| S | Low / Waist / High max X | waist gap ≤ 1.0 out to |
|---|---|---|
| 0.5 | 3.65 / 3.71 / 2.51 | 4.5 |
| 1.0 | 4.14 / 4.21 / 3.01 | 5.0 |
| 1.5 | 4.63 / 4.71 / 3.51 | 5.5 |
| 2.0 | 5.11 / 5.21 / 4.01 | 6.0 |
| 2.5 | 5.58 / 5.71 / 4.50 | 6.5 |

- **High balls gain only S − 0.12 in the port.** A-197's closed-form high cap (ReceiveContact.luau:638–646) takes `ax` = max |foot X| and `hx` = min |hip X| about the root, which assumes the feet are symmetric about the root. With shifted feet it collapses the high hip shift to 0.00. Re-based on the shuffled midpoint it should give ≈ 2.13 + S `[I]`.
- **How far it can go cosmetically.** No leg limit stops it. The real bounds are these:
  1. the visible body leaving the root (§6);
  2. time: ZoneLead 0.6 s (Config.luau:1765); the hips move S / 12 s (0.125 s for 1.5);
  3. the steps' swing at FrameCap 12° a frame;
  4. getting back after the touch.
- **S needed for T-206's Outside contacts**, |side| 5.11–5.54 at Zone 1:

  | criterion | waist | high |
  |---|---|---|
  | within 0.5 after the cheat (gap ≤ 1.0) | **1.3–1.5** | **2.4–2.5** |
  | on the forearms with no cheat (gap ≤ 0.15) | 2.2–2.4 | 3.3+ |

**What breaks:**
- **legIK:** nothing, if the pins and the Root move together. The High cap has to be re-based, as above.
- **Foot pins:** `body` plants from `base`, the ankles of the layer's first frame, root-relative (BodyAnimator.luau:1305–1307). There is only one step, the near foot (ReceiveContact.luau:661–689). A shuffle needs a **step sequence**:
  - near foot out, then far foot closing (or far foot pushing);
  - per-foot plant / lift timing against `tc`;
  - the swing leg step-limited (763–767);
  - a moving `base`.
- **Release:** today `BodyRelease` 0.35 s blends the pose back (Config.luau:1827; ReceiveContact.luau:459–477).
  - With the feet out by S, both feet would **skate S back in 0.35 s**: 4.3 studs/s for S 1.5.
  - It needs return steps, or a hand-off to the locomotion shuffle (`PoseMath.shuffle`, PoseMath.luau:1792) when the player moves off.
  - It also has to work with the Receive one-shot's foot pin and its `@hold` hand-back (Config.luau:1846–1851; PoseMath.luau:1332–1346).
- **Balance rows:** none cover the body layer. Balance.spec checks one-shot timelines (Balance.spec.luau:1–4). The COM moves with the support, so a translated stance is balanced by construction `[I]`. A new RigBalance row for the layer is still owed.
- **Remote players and bots:**
  - Every client runs the layer for every character from its own drawn path and that character's rendered root (BodyAnimator.luau:1384–1392, 2122–2123). Bots are drawn 1/30 s behind (Config.luau:1878).
  - Nothing new is replicated. But a remote root still settling drags "planted" feet, because `base` is root-relative, and a larger S makes that longer and more visible.
- **Hitbox under the body:**
  - The receive box stays on the root (TouchMath.luau:1302–1316), and the PERFECT grade and ring stay on the root's sweet spot (TouchMath.luau:1622; PerfectPlatform.spec.luau:3–5).
  - With S 1.5 the visible body stands 1.5 studs off the box centre. It is still inside the 9.2-wide box, but the hitbox visualizer, the ring and the camera focus (the root) no longer sit under it.
  - It is the clearest read of "the legs move", and the farthest from "the root never moves" in spirit. **The human should see it before it's built.**
- **What the code would need:**
  1. a shuffle layer first in the sideways budget, before LungeReach (ReceiveContact.luau:268–272), plus `reachTotal` / `gate` (805–823);
  2. `zonesFor` on what's left after the shuffle;
  3. a step planner in `body` (two plants, swing timing, StepLift per step);
  4. the High cap re-based;
  5. a stepped release;
  6. rows: feet pinned per plant phase, swing ≤ 12° a frame at 30 / 60 / 144, the second plant down before `tc − IkFull` at 30 fps, row 27 / 28's mirror and square, a Balance row, release skate.

### (b) Crossover step

**Not feasible under §8 + T-205 without a pelvis turn.**
- At a full lunge the far hip is at X +0.55 and the near foot at +2.50.
- For the far foot to cross in front of the near leg to ~X 2.0, the far leg needs **≈ 61° of adduction** (asin(1.45 / 1.661)). The hip's adduction clamp is **−30** (PoseMath.luau:89; clinical 20 + 10, ANIMATION_RESEARCH.md:176).
- At −30 the far foot reaches only X ≈ 1.38, still inside the near hip.
- Real crossovers turn the pelvis toward the run (Root yaw ~45–90° `[I]`).
- **With the chest square:**
  - Waist yaw can counter only 40° (PoseMath.luau:95), so a 60° pelvis turn leaves the chest 20° off: T-205's bound is 10° (TASKS.md:1739).
  - `legIK` keeps the pose's hip yaw (PoseMath.luau:1557; pinFeet 1403) and `footPlant` drops ankle yaw (PoseMath.luau:847, 874). A Root yaw therefore rotates the "planted" feet with it (the feet are FK children of the Root, MOTION_WEIGHT_BALANCE.md:55) unless the hip yaw (±55) counter-turns them.
- **Reach:** like a shuffle (it is locomotion, +S per step pair), at a higher cost.
- **Recommendation:** not for the receive layer. It belongs to the run, before the receive.

### (c) Deeper lunge (wider stance)

- **When 50° binds:** the far leg's flat spread is ≈ len × sin θ.
  - Live: len = 0.95 × 1.748 = 1.661, so the spread is **1.27 at 50°** (the test legs give 1.34). Today's LegFlat 1.3 already sits on it.
  - With both legs at 50° the widest square stance is hip spacing 1.0 + 2 × 1.27 = **3.54** ankle to ankle. Today's full lunge is 3.24.
- **What a higher limit would buy:**

  | far-leg limit | LegFlat | hip shift | waist max X | high max X | feet |
  |---|---|---|---|---|---|
  | 60° (FarAbduct 55, StepFlat 1.13) | 1.44 | 1.18 | 3.36 (**+0.14**) | **+0** (A-197 cap) | far foot still misses 0.10 |
  | 70° (FarAbduct 65, StepFlat 1.23) | 1.56 | 1.30 | 3.48 (**+0.26**) | +0 | **the near leg fails** (see below) |

  - At 70° the deeper drop (−0.65) folds the near knee to its −130 / −145 region: near foot misses 0.62, near hip roll −30.
  - A 70° limit needs a DropMax / FarAbduct retune, and the hips sink by up to ~0.8: a squat lunge, not a reach.
  - A LegFlat set past len × sin θ (e.g. 60° with LegFlat 1.6) makes both feet miss by 0.66–1.3.
- **Cost:** past the §8 clamp, which "is a bug" by the §8 rule (ANIMATION_RESEARCH.md:186). It needs an Architect ruling like the existing per-action exceptions (dive kick hip, PoseMath.luau:113–115; cocking yaw, 112; run hip, BodyAnimator.luau:1854–1858).
- **Verdict:** small gain at real cost. Best used only to fix the T062 miss: LegFlat ≤ 1.27, or 50° → 52–55°.

### (d) Trunk lateral flexion beyond Waist roll 30, and a pelvis roll

**Waist roll.**
- The key is 30 (Config.luau:1837, 1839), clamped to ±40 with the lean (PoseMath.luau:95; ArmReach.luau:515–520). Clinical lateral bend is 30 (ANIMATION_RESEARCH.md:182).
- Results:

  | Waist limit / key | low / waist / high max X |
  |---|---|
  | 50 / 40 | +0.22 / **+0.19** / +0.13 |
  | 60 / 50 | +0.40 / **+0.33** / +0.24 |

- Past anatomy, and each extra degree also lowers the inside shoulder. Row 23's 15–35° shoulder-tilt bound (ReceiveContact.spec.luau:1139–1143) would need to change.

**Pelvis roll toward the ball** (Root roll in the side zone keys, near hip down). This is not the HumanoidRootPart: the Root joint's pose rotates the LowerTorso.

| pelvis roll | low / waist / high max X | far-foot miss |
|---|---|---|
| 10° | +0.27 / **+0.26** / +0.29 | **0.095 → 0.009** |
| 15° | +0.38 / **+0.35** / +0.32 | 0.009 |

- It is within anatomy (a real lunge sinks the near hip `[I]`), and it **removes §2.3's far-foot miss**: the tilted pelvis takes some of the far leg's abduction.
- Part 2b dropped Root roll because "Root roll made legIK fail on the stepping leg" (STATUS-A.md:6930; Config.luau:1818). That was with the old near-hip turn-out. In the port the stepping leg lands (≤ 0.009); this needs a lune row before anyone relies on it.

### (e) One-arm / J-stroke reach

**Support:** `ArmReach.solve` is per arm, and the Spike already reaches with one arm (`Arms.Spike = RIGHT_ONLY`, ArmReach.luau:72–73, 208–332). The Receive mode and `solvePlatform` are **two-arm only**: `BOTH` (ArmReach.luau:619, 627, 637), and the platform point is the mean of the two forearms (ReceiveContact.luau:424–436). It would need:
1. a one-arm receive mode, where the near arm's own forearm point (or the fist / hand for a J-stroke) goes on the target;
2. a pose for the free arm, which can't be left at the Stance's closed platform;
3. a rule for when to switch, e.g. gap > ~0.5 at two arms, blended.

**Gain** (near arm alone, forearm point, same body):

| one arm | low / waist / high max X |
|---|---|
| forearm point | 4.01 / **4.00** / 2.97 (**+0.85 / +0.78 / +0.83**) |
| fist / hand contact | about +0.375 more (wrist → hand 0.125 + Proximal 0.25) `[I]` |

- It frees the jammed far arm (§2.4).
- Real technique uses it only in emergencies (RECEIVE_CONTACT.md:73). The platform angle, the pass direction and the grade stay the server's.

### Combinations (port)

| combo | low / waist / high max X |
|---|---|
| A: pelvis roll 15 + Waist 50 / key 40 + SlideMax 0.8 (two arms, no shuffle) | 4.07 / **4.07** / 2.54 |
| B: A + one arm | 4.51 / **4.46** / 3.09 |
| C: shuffle 1.0 + pelvis roll 10 | 4.41 / **4.47** / 3.28 |
| D: shuffle 1.5 + pelvis roll 10 | 4.89 / **4.97** / 3.77 |

Other single levers: **SlideMax 0.8** gives 3.55 / 3.61 / 2.13, i.e. **+0.39** at low / waist and 0 at high, with visible skate (Q-146 option 2).

---

## 5. Extra reach vs T-206's real contacts

**T-206 today** (STATUS-C.md:1033–1059), over 140 contacts:
- 45 % within 0.5 after the cheat (63);
- **34 Outside** (|side| > 5.11 from the sweet spot), 0 % within 0.5, median miss 2.07 / 1.85 after the cheat;
- a right-hand bias (38 right vs 11 left), no Low balls, 48 High.

**Model `[I]`:**
- the Outside sides are uniform in 5.11–5.54 (Zone 1; Zone ×1.15 allows 6.23, and bots can be in Zone);
- beyond its reach the gap is side − max X (true in the port to ±0.05);
- "within 0.5 after the cheat" = gap ≤ 1.0;
- Outside heights are unknown, so I bound with all-waist and all-high, and blend 55 % waist / 45 % high (the in-budget split: 48 High of 106).
- **And the big condition:** this assumes part 2c wires the box-entry contact (`entryT`). Today the pose aims at the closest approach while the touch fires at box entry, ±43 ms apart, 1–3 studs at serve speed (STATUS-C.md:1053–1057). Without that, reach gains convert only partly.

| option | extra reach L / W / H | Outside within 0.5: waist-height / high-height | overall (blend) | cost | risk |
|---|---|---|---|---|---|
| baseline | 0 / 0 / 0 | 0 / 0 | 45 % | n/a | the far foot misses 0.095 on the T062 legs |
| SlideMax 0.8 | +0.39 / +0.39 / 0 | 0 / 0 | 45 % | 1 knob | far foot skates 0.8 |
| deeper lunge 60° | +0.15 / +0.14 / 0 | 0 / 0 | 45 % | §8 exception; LegFlat / FarAbduct retune | far foot still misses; deeper drop |
| deeper lunge 70° | +0.30 / +0.26 / 0 | 0 / 0 | 45 % | as 60° + DropMax | the near leg fails to land as is |
| Waist roll 50 / 40 | +0.22 / +0.19 / +0.13 | 0 / 0 | 45 % | §8 exception (past clinical 30) | re-pick pops (§6), shoulder tilt |
| Waist roll 60 / 50 | +0.40 / +0.33 / +0.24 | 0 / 0 | 45 % | as above | as above, worse |
| pelvis roll 10–15 | +0.27–0.38 / +0.26–0.35 / +0.29–0.32 | 0 / 0 | 45 % | zone-key data; a legIK row | was dropped in part 2b; **fixes the foot miss** |
| one arm (forearm) | +0.85 / +0.78 / +0.83 | 0 / 0 (waist needs +0.11 more) | 45 % | a one-arm mode + a free-arm pose + switch rule | the look (emergency technique); arm branch flips |
| one arm + J-stroke hand contact | ≈ +1.2 / +1.15 / +1.2 `[I]` | ≈ 61 % / 0 | ≈ 53 % | as above + a fist contact | the contact isn't the forearms |
| combo A (pelvis 15 + Waist 50 + slide 0.8) | +0.93 / +0.86 / +0.41 | 0 (−0.04 short) / 0 | 45 % | three changes, two past §8 | as its parts |
| combo B (A + one arm) | +1.37 / +1.25 / +0.96 | 81 % / 0 | 56 % | as A + one arm | as its parts |
| shuffle S 1.0 | +1.0 / +1.0 / +0.87 (≈ +1.0 re-based) | 23 % / 0 | 48 % | a step planner + a stepped release + the High cap re-based | the body leaves the root; release skate |
| shuffle S 1.5 | +1.5 / +1.5 / +1.38 (≈ +1.5) | **100 %** / 0 | **58 %** | as above | as above, larger |
| shuffle S 2.0 | +2.0 / +2.0 / +1.88 (≈ +2.0) | 100 % / 7 % | 59 % | as above | as above |
| shuffle S 2.5 | +2.5 / +2.5 / +2.37 (≈ +2.5) | 100 % / ~100 % | **69 %** | as above | 2.5 studs off the root |
| combo C (shuffle 1.0 + pelvis 10) | +1.27 / +1.26 / +1.15 | 84 % / 0 | 56 % | shuffle + pelvis | as their parts |
| combo D (shuffle 1.5 + pelvis 10) | +1.75 / +1.76 / +1.64 | 100 % / 0 | 58 % | as above | as above |

**How to read the overall column:** 45 % + (Outside contacts converted) / 140. The ceiling from Outside alone is +34 contacts → **69 %**.

The other misses are inside the budget:
- HighRight 15 of 28 not within 0.5, HighLeft 4 of 4, WaistRight 6 of 10, WaistLeft 5 of 7;
- mostly high and side, where the built max X is only 2.13;
- they also gain from high-zone reach (a shuffle, one arm, the pelvis roll), but I can't place them without per-contact sides (T-206's logs aren't in `.cache` on this tree).

**Plainly:**
- No combination of the in-place levers (slide, abduction, trunk roll, pelvis roll) closes the 2.3-stud waist shortfall. Their sum is ~+0.9.
- Only a **shuffle of ≥ 1.3–1.5** (waist), **≥ 2.4** (high), or the **one-arm reach plus the small levers** reaches T-206's Outside band, and only once part 2c's entry contact is wired.

---

## 6. Risks

- **Pops over 12° a frame:**
  - Capped today: the hips (12 studs/s, ReceiveContact.luau:589–591); the stepping leg (FrameCap per frame, 538–558 and 763–767); the arms (`stepLimit` + `limitAngles`, 386–389 and BodyAnimator.luau:1486–1489). Row 25 checks Root / Waist / hips / knees ≤ 12° a frame at 30 / 60 / 144 on 3 passing balls (ReceiveContact.spec.luau:1256–1257; worst 12.0, STATUS-A.md:6951).
  - **Not capped: the zone-key trunk.** A side flip on a re-pick (goal jump > 1.5) blends Waist roll from +30 to −30 over Inertia 0.15 s (smoothstep; Config.luau:1764; ReceiveContact.luau:339–351). Peak ≈ 1.5 × 60 / 0.15 = 600°/s: **10° a frame at 60, 20 at 30** `[I]`. Bigger trunk keys (option d) or a pelvis roll raise it: a 40 key gives 13° a frame at 60.
  - **Arm branch flips:** between waist x 2.5 and 3.0 the near shoulder's solution jumps from (114, 2, 32) to (−28, 86, 45) in the port. Step-limited, that shows as a ~140° arm swing over 12–24 frames rather than a pop `[I]`.
  - **Cold-start local minimum:** a cold-started solve for balls 0.75–1.75 to the side at waist height lands in a folded-arm minimum (gap 0.44–0.69 vs 0.04 platform-only). The live solve warm-starts (ArmReach.luau:206–207), so it's unconfirmed live. Row 24 cold-starts too.
  - Wider reach (one arm, shuffle) spends more time near these limits.
- **Feet skating:**
  - Allowed: the far-foot slide, 0.4.
  - **Not allowed but happening offline:** the T062 far-foot pin miss, 0.095 (§2.3).
  - A shuffle adds S of skate on release unless the return is stepped (§4a). SlideMax 0.8 doubles the visible slide.
  - The `base` ankles are root-relative, so any root motion during the layer drags planted feet. This is true today; a longer or larger layer makes it more visible.
- **Balance:**
  - Row 23 checks the soles at the stance height ±0.03 on the test legs only (ReceiveContact.spec.luau:1099–1104). On the T062 legs the far ankle ends ~0.05 low `[I]`.
  - Balance.spec's ±0.05 sole rule (Balance.spec.luau:249) and its COM rows (1–4) don't run the body layer.
  - A translated shuffle keeps the COM over its new base. One arm + 40–50° trunk roll + pelvis roll pushes the COM toward the near foot, inside a 3.2–3.5-wide base `[I]`.
  - A RigBalance row on the layer's poses is owed for any option.
- **Remote and bot rendering:**
  - Each client computes from its drawn ball and the rendered root (BodyAnimator.luau:1384–1392, 2122–2123); bots render 1/30 s behind (Config.luau:1878). Different clients can pick slightly different `tc` / zones.
  - Bot facing in T-206 is BotDriver's, not a camera (STATUS-C.md:1060). The right-hand bias (38 vs 11) is partly that.
  - A body displaced S from the root is seen by everyone. The ball still turns at the root's box skin, but with the cheat the platform meets the drawn ball, so the remote read improves while "where the player stands" diverges.
- **Replay:** the replay passes no path, so **no body layer at all**; it keeps T-161's hands reach (BodyAnimator.luau:1333; ReceiveContact.spec.luau:59, 924). Every option widens the live-vs-replay difference until part 2c's replay item (STATUS-A.md:7202).
- **30 / 60 / 144 fps:**
  - The hips and arms are capped per second, so they are frame-rate independent below the frame cap.
  - The **stepping leg is capped per frame**: 12° a frame (ReceiveContact.luau:538, 548, 766) is 360°/s at 30, 720°/s at 60 and 1728°/s at 144. A step takes ~2.4× longer at 30 than at 144 `[I]`.
  - A two-plant shuffle inside ZoneLead 0.6 − IkFull 0.1 = 0.5 s fits at 30 fps (two ~0.15 s swings) but lands later than at 144. Rows at all three and a "second plant before `tc − IkFull`" row are needed.
- **Human-pick risk:** the shuffle and the one-arm reach are look changes. The shuffle visibly separates the body from the root, the hitbox, the ring and the camera focus. One arm is "emergency only" technique. Both are the human's call (the T-205 and 3:15 PM picks); the in-place levers are not enough on their own.

**Owed checks for whoever builds this:**
1. a lune row on the **T062 legs** (0.8217 / 0.9264): far-foot pin miss ≤ 0.03 at full lunge;
2. a re-pick side-flip row: Waist and Root ≤ 12° a frame at 30 / 60 / 144;
3. a RigBalance row on the layer's poses;
4. T-206 re-run after part 2c's entry wiring, with per-contact side / height exported, so the Outside band's heights stop being a guess.
