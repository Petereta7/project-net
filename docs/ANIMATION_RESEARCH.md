# Animation reference — real volleyball body mechanics → R15 poses

> Owner: **Architect**. Written 2026-11-25 for T-044 / T-045 / T-046 (human: "do research on movement and body mechanics in real life and
> apply it to the animations… rework and make as many changes as possible until they fit"). The Coder implements these procedurally
> (Motor6D.Transform, see T-044) and **measures** the result against the targets below (T-046). Where a game value deliberately differs
> from real life (readability at game camera distance), it says so.

## 0. How to read this

- **World-space targets** (what T-046 measures): angles of body segments in the world, the way biomechanics papers report them.
  - *Trunk from vertical*: + = leaning forward. *Thigh from vertical*: + = knee ahead of the hip.
  - *Upper arm from vertical*: 0 = hanging down, 90 = horizontal forward, 180 = straight up. *Abduction*: arm out to the side.
  - *Knee / elbow included angle*: 180 = straight. Flexion = 180 − included.
- **R15 joint (Motor6D) values** (what the Coder writes): pitch/yaw/roll degrees of `Transform` per joint, relative to the parent part.
  Sign convention (identity R15 joint frames; **verify per joint with a capture**): shoulder +pitch = arm forward/up; elbow +pitch = forearm
  folds forward/up; hip +pitch = thigh forward; knee −pitch = knee bends (shin back); ankle +pitch = toes up; Waist −pitch = torso leans
  forward; Root offset −Y = body lowers. A segment's world angle = sum of its parents' pitches (e.g. upper-arm world = Root + Waist + shoulder
  pitch, with forward lean counted negative on Root/Waist).
- Timings are real-life magnitudes scaled to our game (our jump is ~0.64 s in the air; a real spike jump is ~0.6–0.8 s).

## 1. Forearm pass / receive (bump)

Source: Ridgway & Hamilton, *The Kinematics of Forearm Passing in Low Skilled and High Skilled Volleyball Players* (ISBS) — NCAA D-I players,
200 fps. Coaching cues: lean forward, extend the legs, **arms do not swing**, platform stays below shoulder height on the follow-through.

| phase | knee included | thigh from vertical | trunk from vertical | elbow included | upper arm from vertical |
|---|---|---|---|---|---|
| ready / stance (end of preparation) | 135° | 46° | 28° | 159° | 9° real → **25° game** (platform visible) |
| contact | 147° | 31° | 20° | 172° | 51° |
| end of follow-through | 159° | 19° | 20° | 170° | 86° (never past horizontal) |

- Contact is driven by the **legs** (knee 135→147→159) more than the arms; skilled passers keep the trunk forward through the end.
- Timing: ready → contact ≈ 0.12 s in game (the platform rises with the legs), contact → end 0.18 s, then back to stance 0.2 s.
- Derived R15 values (stance): Root −10° pitch and −0.4 stud Y; Waist −18°; hips +56°; knees −45°; ankles ≈ 0 (shin ~vertical); shoulders ≈ +53°
  with yaw inward ~12° (hands together, thumbs parallel); elbows +21° → 0 at contact (locked platform). Charging LMB: arms drop 10° × charge.

## 2. Overhead pass / set

Sources: Human Kinetics, *Overhead Passing* (Becky Schmidt); UVic skill unit (phases). Cues: get under the ball so its path aims at the
**forehead**; feet staggered, right foot slightly forward; hands form a **window/triangle** above the forehead, thumbs toward the forehead,
elbows out; **extend elbows and knees together**; follow-through up and toward the target; arms don't swing.

| phase | knee included | trunk from vertical | upper arm from vertical | upper arm abduction (elbows out) | elbow included | hands |
|---|---|---|---|---|---|---|
| ready under the ball | ~120° | ~5° | ~145° | ~40° | ~70° (hands at forehead) | 10–15 cm above forehead |
| contact → release (0.1 s) | → 165° | 0° | → 165° | → 25° | → 165° | up and toward the target |
| back set | as above | **−15° (arch back)** | ~170° | ~25° | ~150° | above / slightly behind the head |

- R15 (front set ready): shoulders +145° with roll outward ~35°, elbows +110°, wrists −20° (hands cocked back), knees −60°, hips +40°, right foot
  half a stud forward (hip yaw). Contact: elbows → +15°, knees → −15° in 0.1 s, together.

## 3. Spike (attack)

Sources: Reeser et al., *Upper limb biomechanics during the volleyball serve and spike* (Sports Health, 2010); overhead-throwing reviews
(Escamilla & Andrews 2009). The PMC full texts blocked automated reading, so these are the commonly reported magnitudes, not exact table values.

- **Approach (if/when we show one):** 3–4 steps; the last two are fast (step–close); on the penultimate step **both arms swing back** (shoulder
  extension ~60–80° behind the body), then a **double-arm swing forward and up** drives the takeoff. Takeoff: deep knees (included ~100°,
  i.e. ~80° flexion), trunk forward ~30°.
- **Arm cocking (in the air):** hitting arm abducted ~130°, maximal external rotation (~160°, hand behind and above the head), elbow flexed
  ~90–110°; the non-hitting arm points up at the ball (~150°); trunk **arched back** (~15–20° extension) and **rotated away** from the hit (~30°);
  knees flex so the heels kick back (a "bow" shape).
- **Acceleration (~0.1 s):** trunk flexes forward (~30°) and rotates toward the net; shoulder internal rotation and elbow extension whip the hand
  to contact **above and slightly in front of the hitting shoulder**, elbow almost straight (~150–160° included). Shoulder abduction at contact
  ~130°.
- **Follow-through:** arm continues down across the body toward the opposite hip; non-hitting arm tucks to the chest; legs come forward (jack-knife).
- **Landing:** two feet, knees absorb (included ~110–120°), trunk forward.
- **Feint/tip:** same take-off and reach, but **no cocking whip**: the arm extends straight up (≈170–175°), contact with the fingertips with a
  small wrist flick, no trunk snap.

| moment | hitting upper arm from vertical | hitting elbow included | trunk from vertical | trunk yaw (away = +) | knees |
|---|---|---|---|---|---|
| cocked (charge 1) | **~120° out to the side (abduction > 90°, elbow above the shoulder), drawn BACK (full horizontal abduction)** — see "bow" checks below | ~80–100° | −15° (arched) | +30° | flexed ~90° (heels back) |
| contact | ~140° | ~155° | +15° | −10° | extending |

**Cocked = "bow and arrow" (corrected 2026-11-25 after the human saw the arm curl in from the side).** Elite arm swings end the backswing at
**full horizontal abduction of the shoulder** with **> 90° abduction and external rotation** (Giatsis & Tilp 2022, JSSM 21:465, citing Seminati
et al. 2015). The old "~150–160° from vertical" made the R15 arm flex forward-up and, with external rotation + elbow bend, fold the forearm
**sideways over the head** — wrong. World-space checks for the cocked hitting arm (UpperTorso frame, R15 studs):
- elbow **above** the shoulder joint by 0.2–0.6; elbow **outward** from the shoulder ≥ 0.6; elbow **behind** the shoulder (opposite the chest's
  facing) by 0.25–0.7 → from the side the elbow is clearly drawn back;
- forearm points **up and slightly back** (forearm from vertical ≤ 35°, top end tilted backward, never toward the head's midline);
- hand on the **hitting side** of the head: hand outward from the head's centre line ≥ 0.6 (never crosses it), hand from 0.5 below to 0.6
  above head height, behind the head's centre plane;
- **and in the world: the elbow at or above the hitting shoulder** (`tests/AttackServeKeys` S6; technique-audit S6 "don't drop your elbow", [GT22]).
- *Was (replaced 6:10 PM PST Dec 6, T-211 part C, newer audit wins):* elbow behind 0.3–0.7, forearm ≤ 30°, hand ±0.5. Lifting the elbow over the
  shoulder (roll 140) brings the hand to head height and the elbow a little forward on this rig; no cocked arm with the elbow ≥ 0.15 over the
  shoulder passes the old three together (C's sweep: roll 110–140 × yaw 70–125 × elbow 70–110 × pitch −35…0).
- the same checks at **every blend step** (charge 0.25 / 0.5 / 0.75) and through the action whip until contact: the hand never passes over
  or across the head.
The action then whips from there: internal rotation + horizontal adduction bring the hand up and forward to contact above/slightly in front
of the hitting shoulder (row below).
| follow-through (+0.15 s) | ~40° (across body) | ~170° | +30° | −20° | straight-ish |

## 4. Block

Sources: USA Volleyball, *Five ways to more blocking success*; Volleyball Canada, *Blocking (2-player)* skill description.

- **Ready at the net:** knees bent, shoulders forward, weight on the balls of the feet, **hands at shoulder height**, elbows bent, palms to the net.
- **Take-off:** feet "hockey stop", jump straight up; arms swing up as the shoulders square to the net.
- **In the air:** body straight, abs tight; **hands over the net, not just high** — "straight up and high is a mistake"; hands wide open, slightly
  turned to send the ball back to the middle; hold the press as long as possible; then tuck the arms in front and land on both feet.

| moment | upper arm from vertical | elbow included | hands | trunk |
|---|---|---|---|---|
| ready | ~70° | ~90° | shoulder height, palms forward | ~10° forward |
| peak (penetration) | **~155°** (reaching forward over the net, not 180°) | ~175° | wide (each arm ~8° out), fingers spread | ~5° forward (abs tight) |
| landing | ~60° (tucked) | ~100° | in front of the chest | ~15° forward |

## 5. Dive / sprawl / pancake (defensive dig on the floor)

Sources: coaching descriptions (sprawl = low lunge then slide on the chest/stomach with the arms extended; the hands touch down first to
cushion; head up watching the ball; recovery = push up, knees under the hips). (No numeric study found; values are design values.)

| moment | trunk from vertical | arms | legs | head |
|---|---|---|---|---|
| lunge start (0.1 s) | ~45° | reaching forward (upper arm ~120°) | lead knee bent ~90°, trail leg extending | up |
| flight / contact | **~80°** (almost horizontal) | both arms straight ahead (upper arm ~175° relative to the body line) — the platform/flat hand under the ball | straight back, slightly apart | **up** (neck extended ~30°) |
| slide on the floor (Dive.Recovery) | ~88° (on the chest) | hands down first, elbows soften | straight | up |
| recovery (last 0.3 s) | 88° → 0° | push-up (elbows bend then extend) | knees come under the hips | — |

## 6. Other

- **Jump (charge):** counter-movement — knees flex to ~80–90° (included ~95°) at full charge, trunk forward ~30°, arms swing **back** (upper arm
  ~−50° behind) during the dip, then forward/up to ~150° at takeoff. **Landing:** knees absorb to ~120° included for ~0.12 s.
- **Ready / defensive stance (no ball):** knees ~140° included, trunk ~20° forward, arms loose in front (upper arm ~25°), weight on the balls of the feet.
- **Recharge (V) — "hands on knees, out of breath" (corrected 2026-11-25, human):** knees soft (~150° included), trunk ~45–55° forward with a
  flat-to-slightly-rounded back, arms nearly straight (elbows ~160–170° included) with the **palms resting on the front of the thighs just above
  the knees** (they bear weight — they must touch, not hover), **head hanging, looking at the floor** ~1–2 studs in front of the feet (face
  50–70° below horizontal), and **heavy, fast breathing**: ~0.7 Hz (≈ 40 breaths/min, the rate after a hard sprint), quick inhale (~40 % of the
  cycle: shoulders and upper back rise, trunk lifts 4–5°) and a sharper, slumping exhale (~60 %: shoulders drop, back rounds), shoulders shrug
  ~0.08 stud with each breath. The hands stay planted on the thighs through the breathing (elbows absorb the motion).
- **Sprint:** trunk ~10–15° forward lean over the run.

## 7. Fit criteria (T-046)

A pose **fits** when no joint exceeds §8's clamp, one-shots follow §9's proximal→distal order, and, measured from the live R15 parts (world space, from a side view), every listed segment angle is within **±8°** of the game
target above (±12° for spike/feint/dive in-air moments, which are brief), nothing intersects badly (hands through the head, legs through the
floor while standing), and the timing of each one-shot is within ±0.03 s of the table. Iterate until every pose fits.

**Regression rule (human, 2026-11-25):** any change to input, timing, jump, charge or gameplay state that a pose or one-shot reacts to must
re-run the animation harnesses for **every move it touches**, including the **transition at the changed moment** (e.g. take-off → cocking): the
pose must start within one frame of the gameplay event that drives it, and no one-shot may hold back a pose the player asked for. Report the
before/after timeline in STATUS.

- **Accepted game overrides (A-063, T-087 step 3, 2026-11-28).** The tables above are the real-volleyball reference. Where an accepted
  retune chose a different, SPIKED-style pose, the fit target (`tools/pose_harness.luau`) follows the retune, not the table:
  - SpikeCocked knees: included **L 85° / R 70°** (T-076 heels kicked up; the table's ~90° both is the reference).
  - SpikeAction hitting arm: upper arm **155°**, elbow included **170°** (T-076 fully extended contact; §3 / §10.5 list 140 / ~155).
  - SpikeFollow trunk: **15°** (T-076 mild pike; §3 lists ~30°).
  - DiveLunge upper arm: **55°**; DiveFlight elbow included: **155°** (T-066 pass 2 hands-together platform; §5 lists ~120° / ~175°).
- **No frozen body (human, 2026-11-25):** after a one-shot ends the body must flow into a velocity-driven flight blend (rise → apex hang → fall / reach for the floor) — never a static hold; every joint keeps moving (> 5°/s) through every phase of a jump (T-076). Reference: the human's VNL slow-motion spike.

## Sources

- Ridgway, M. & Hamilton, N. — *The Kinematics of Forearm Passing in Low Skilled and High Skilled Volleyball Players*, ISBS proceedings:
  https://ojs.ub.uni-konstanz.de/cpa/article/view/2336
- Schmidt, B. — *Overhead Passing* (Human Kinetics excerpt): https://us.humankinetics.com/blogs/excerpt/overhead-passing
- USA Volleyball — *Five ways to more blocking success*: https://usavolleyball.org/resource/five-ways-to-more-blocking-success/
- Volleyball Canada — *Blocking (2-player)* skill description:
  https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./ADV_DEV/EN/Blocking_2-Player_for_e_module_skill_description.pdf
- UVic skill unit — *On-the-Ball Skills*: https://web.uvic.ca/~thopper/WEB/452/Units_2007/Taryn_Colton/On-the-Ball%20Skills.html
- Reeser, J. C. et al. — *Upper limb biomechanics during the volleyball serve and spike*, Sports Health 2010 (PMC3445065; magnitudes as commonly
  cited — full text not machine-readable here): https://pmc.ncbi.nlm.nih.gov/articles/PMC3445065

## 8. Joint limits (range of motion) — never pose past these

> **Rule change (human, 8:40 PM + 9:00 PM PST Dec 5 2026):** "the joint limit was for realism but you can bypass joint limits to make it look better, it was mainly so that we didnt make weird animations like the arms being backwards"; then "yea the joint limit is mainly a suggestion but for more impact / better game feel go ahead and bypass it, apply this to all animations". The table below is a **suggestion**, not a clamp: every animation may pass it for impact or looks (T-214's wide style range). What never bends: elbows and knees one way only, no limb through the torso or head, no arm that reads as backwards, no joint snapping more than 12° a frame. The "a value outside the clamp is a bug" rule below no longer applies; only a guard break is a bug. **Built (T-214, accepted 2:10 AM PST Dec 6):** the clamp is `PoseMath.StyleLimits` (this table + ~40–60°; knees stay −145 … 0, the tuck crosses the heels past −145); this table is `PoseMath.ClinicalLimits` and a value past it prints as "style" (info); `PoseGuard` checks the FK output and `tools/pose_report` fails only guard breaks. **The 12° a frame rule (A-205):** it fails *pops*, steps the code makes at a boundary (a blend or layer entering / leaving, a clamp edge, a solve switching branch, a shot pre-start or restart); procedural layers are held to 12° on every frame. Authored fast frames inside a key segment (the SPIKED whips, the serve snap) are motion, listed as FAST; each move's impact pass reviews its own.

Source: Physiopedia, *Range of Motion Normative Values* (AAOS clinical reference values; spine = VA limits). Game limit = clinical value
**+10° margin** (characters are stylised), applied as a clamp in PoseMath to every joint of every pose and blend. R15 mapping uses §0's
sign convention (pitch = sagittal, roll = side, yaw = twist).

| R15 joint | motion (clinical) | clinical ROM | game clamp (R15) |
|---|---|---|---|
| LeftShoulder / RightShoulder | flexion / extension | 180 / 40–60 | pitch −70 … +180 (−70: athletes' approach backswing reaches ~80–90° behind *in world space* incl. trunk lean — Honish 2005; flexion cap 180) |
| | abduction / adduction | 160–180 / 30 | roll outward 0 … +180, inward to −40 |
| | external / internal rotation | 90 / 70 | yaw −80 (internal) … +100 (external) — **spike/serve cocking exception: external rotation up to +140** (overhead athletes exceed clinical norms) |
| LeftElbow / RightElbow | flexion / extension | 140–150 / 0 | pitch 0 … +150 (**never hyperextend**) |
| LeftWrist / RightWrist | flexion / extension; radial / ulnar | 60–80 / 60–70; 20 / 30 | pitch −80 … +80; roll −30 … +40 |
| LeftHip / RightHip | flexion / extension | 120 / 20 | pitch −30 … +130 |
| | abduction / adduction | 40 / 20 | roll −30 … +50 |
| | internal / external rotation | 45 / 45 | yaw −55 … +55 |
| LeftKnee / RightKnee | flexion / extension | 135 / 0 | pitch −145 … 0 (**bends one way only**) |
| LeftAnkle / RightAnkle | dorsiflexion / plantarflexion | 20 / 50 | pitch −60 … +30 |
| | inversion / eversion | 35 / 20 | roll ±30 (T-046 pass 2: needed to keep planted feet level sideways; largest used ≈ 17) |
| Waist (trunk) | flexion / extension | 90 / 30 | pitch −100 (forward) … +40 (back) |
| | lateral bend / rotation | 30 / 30 each side | roll ±40, yaw ±40 — larger trunk twists (spike: 30° away) are shared with **Root yaw** (pelvis turns too) |
| Neck | flexion / extension / rotation / side bend | 45 / 45 / 80 / 45 | pitch ±55, yaw ±90, roll ±55 |
| Root | whole body | — | no clamp (dive lies the body flat via Root) |

Rule: a pose value outside the clamp is a bug — PoseMath clamps it **and** T-046 reports it (pose, joint, asked vs clamped).

## 9. Kinetic chain (timing between joints)

Sources: Wedaman, Tant & Wilkerson, *volleyball spike kinematics* (ISBS, 50 college players, 200 fps); Liu et al. 2024, *PeerJ* 18000 (jump
serve, segment angular momentum). Real athletes move **proximal → distal**: hips/trunk first, then upper arm, forearm, hand, each
segment peaking just after the one before it, with little overlap. Poor technique = pauses or everything moving at once. Our one-shot
animations must do the same — a single lerp of every joint at once looks robotic.

- **Spike timing (Wedaman):** preparation (arm up, abducted, externally rotated, elbow ~90°, wrist hyper-extended) **0.13–0.14 s**; action
  (shoulder elevates and internally rotates, elbow extends, wrist flexes through contact) **0.17–0.19 s**; whole hit ≈ **0.30–0.33 s**.
  (Replaces the "~0.1 s acceleration" estimate in §3 for timing purposes.)
- **Spike action stagger (game):** trunk/Root yaw + Waist pitch start at t = 0; shoulder at +0.03 s; elbow at +0.06 s; wrist at +0.09 s;
  contact ≈ +0.10 s; follow-through to +0.18 s. Non-hitting arm pulls down from t = 0 (it leads the trunk rotation).
- **Same principle elsewhere:** receive = legs (knees/hips) lead, platform follows 0.03 s later; set = knees start, elbows extend 0.02–0.03 s
  later, wrists last; jump takeoff = hips/knees extend while the arms swing, ankles last (plantarflex at toe-off); block = legs, then arms
  extend up/over; dive = trail leg push → trunk drops → arms reach.
- Implementation: one-shot poses carry a per-joint **delay** (and duration) in Config.Anim; PoseMath evaluates each joint on its own eased
  clock. Landings reverse the chain (distal → proximal absorption: ankles, knees, hips).

## Sources (joints)

- Physiopedia — *Range of Motion Normative Values*: https://www.physio-pedia.com/Range_of_Motion_Normative_Values
- Wedaman, Tant & Wilkerson — volleyball spike kinematics (ISBS): https://ojs.ub.uni-konstanz.de/cpa/article/view/2144/2003
- Liu et al. 2024 — jump-serve segmental angular momentum, *PeerJ*: https://peerj.com/articles/18000

## 10. Full-body keyframe sheets (every joint, feet included)

Human, 2026-11-25: *"everything — the arms swinging back, the twisting of the foot, the bend of the joint, the depth of the squat — a full
analysis on skeleton and joint synergy and movement."* These sheets are the **authoritative R15 values** (they supersede §1–6 where they
differ). Units: degrees, studs, seconds. Conventions (§0): pitch + = forward/up for shoulders/elbows/hips, knee − = bend, ankle + = toes up
(dorsiflexion) / − = pointed (plantarflexion), Waist/Root − = lean forward, Neck + = look up. **roll + = outward (abduction) and yaw + =
external rotation, both mirrored per side** (the Coder maps the sign per side). Root yaw + = turn to the character's left. "L/R" = left/right
side of a right-handed player; mirror everything for a left-handed setting later. Omitted joints = 0. `×c` = scaled by charge 0..1.

R15 skeleton notes: one spine joint (Waist) + Root, so trunk bend is split ~40 % Root / 60 % Waist; **no clavicle/scapula** (can't shrug —
fake "shoulders to ears" with Neck −5 and shoulder pitch +5); **no toe joint** (toe-off = ankle plantarflexion with the heel lifting via Root
offset). R15 segment lengths (default scale ≈ UpperLeg 1.2, LowerLeg 1.2, UpperArm 1.1, LowerArm 1.1) give the Root drops below.

### 10.1 Ready / defensive stance (no ball yet) — cues: feet slightly wider than shoulders, weight on the balls of the feet, knees over toes, arms bent in front, palms up, head up (UVic; Volleyball Canada; Ireland LTPD)
| Root | Waist | Neck | Shoulders L/R | Elbows | Wrists | Hips L/R | Knees | Ankles |
|---|---|---|---|---|---|---|---|---|
| Y −0.15, pitch −8 | pitch −12 | +15 | pitch +45, roll +10, yaw +10 | +60 | +10 (palms up) | pitch +30, **roll +14** (wide), **yaw +12** (toes out) | −40 | +18 (shin over toes, heels light) |
Weight on the balls of the feet = Root offset Z −0.05 (forward). **Split step** when an opponent hits (and when entering bump stance): a 0.12 s
hop — Root Y +0.15 then −0.1, knees −40 → −25 → −50 → −40.

### 10.2 Forearm pass (bump stance → contact → follow-through) — Ridgway & Hamilton (D-I passers) + Volleyball Canada passing
| phase (t) | Root | Waist | Neck | Shoulders | Elbows | Wrists | Hips L / R | Knees L / R | Ankles |
|---|---|---|---|---|---|---|---|---|---|
| stance (hold) | Y −0.40, pitch −10 | −18 | +20 | pitch +53, roll −10 (arms together), yaw −12 (internal rotation: elbows come together, thumbs point down) | +21 −10×c | −20 (thumbs down, platform locked) | +62 / +50 (**left/target-side foot forward**), roll +14, yaw +10 | −48 / −42 | +5 |
| contact (0.12) | Y −0.20, Z −0.15 (weight to front foot), pitch −8 | −12 | +15 | +71 | 0 | −20 | +45 / +33 | −33 / −30 | −5 |
| end (0.30) | Y −0.08, pitch −8 | −12 | +10 | +100 (world 86°, **never past horizontal**) | +5 | −15 | +32 / +22 | −21 / −18 | −15 (rising to the toes) |
Chain (§9): knees/hips start at 0; Root rise at 0; shoulders start +0.03; arms do **not** swing on their own — the platform rises with the body.
Angle the platform toward the target: shoulder on the far side from the target lifted 6° (roll), trunk tilted 4° (Waist roll) toward it.

### 10.3 Overhead pass / set — Human Kinetics (Schmidt), UVic, set coaching cues
| phase (t) | Root | Waist | Neck | Shoulders | Elbows | Wrists | Hips L / R | Knees L / R | Ankles |
|---|---|---|---|---|---|---|---|---|---|
| under the ball (hold while F/R armed, ≥0.1) | Y −0.35, pitch −5 | 0 | +15 (eyes up) | pitch +145, **roll +35 (elbows out)**, yaw +20 | +110 (hands 0.3 above forehead, "window") | −30 (cocked back) | +35 / +45 (**right foot forward**), roll +10, yaw +8 | −55 / −60 | +15 |
| extend (t 0–0.12; knees first, elbows +0.02, wrists +0.05) | Y 0, pitch 0 | 0 | +15 | +165, roll +25 | +15 | +20 (fingers push through) | +10 / +12 | −10 / −12 | **−15 (up on the toes)** |
| follow-through (0.12–0.30) | Z −0.1 (step toward target) | 0 | +10 | +170 | +5 | +25 | +5 | −5 | 0 |
| back set (R): extend instead to | Y 0, pitch +5, Z +0.15 (hips push forward) | **+20 (arch)** | +25 | +172 | +20 | +15 | +5 | −10 | −15 |

### 10.4 Jump — counter-movement with arm swing (Honish 2005 plant data; Cefai et al. 2024 arm-swing CMJ; U Calgary approach cues)
| phase | Root | Waist | Neck | Shoulders | Elbows | Hips | Knees | Ankles |
|---|---|---|---|---|---|---|---|---|
| dip (Space held), `×c` from a 25 % crouch at c=0 | Y −0.93×c, pitch −10×c | −15×c (trunk ~25°) | +25 | **−65×c (arms swung back, ~parallel to the floor in world)**, roll +20 | +10 | +100×c (thigh ~75° from vertical) | −90×c (knee included ~90°, Honish ≈ 88–113) | +15×c (heels down, shin over toes) |
| take-off (release; chain: hips 0–0.10, knees 0.03–0.13, ankles 0.06–0.15; arms 0–0.15) | Y 0, pitch 0 | +5 | +25 | **+160 (double-arm swing up)**, roll +10 | +10 | +5 | −5 (≈ 172° included, near full extension) | **−35 (toe-off)** |
| airborne neutral (no spike/block) | 0 | 0 | +15 | +40 | +20 | +10 | −20 | −25 |
| landing (touchdown; reverse chain: ankles 0–0.06, knees 0.03–0.12, hips 0.05–0.14; recover by 0.35) | Y −0.5, pitch −10 | −20 | +10 | +45 (arms forward for balance) | +30 | +55, roll +12 | −55 (included ~125°) | +20 |
**Legs apart in the air (human, 2026-11-25; T-056):** take-off, flight and every airborne action keep the feet about hip-to-shoulder width — foot-centre spacing 1.5 at take-off, 1.6 airborne neutral, 1.7 spike / block (default R15; hip roll ≈ 8 / 10 / 11–16 with a hip-yaw counter for toe-out). Never below 1.4 on any frame from the dip to the landing; the legs must not snap together at take-off.
Approach variant (moving ≥ 12 studs/s when the charge starts — real approach "slow–quick–quick", heel-then-toe plant, 45° angle to the net):
add Root yaw −20 (right shoulder back, body turned), left foot ahead (left hip +15, right hip −5), last-step **heel plant** (ankles +25 for the
first 0.06 s of the dip, then to the table value), arms "abducted and hyper-extended behind" (roll +30).

### 10.5 Spike — cocking `×c`, action, follow-through (Reeser 2010; Wedaman et al.: prep 0.13–0.14 s, action 0.17–0.19 s; Wikipedia approach)
| phase | Root | Waist | Neck | R shoulder (hit) | R elbow | R wrist | L shoulder | L elbow | Hips | Knees | Ankles |
|---|---|---|---|---|---|---|---|---|---|---|---|
| cocked (LMB held in air, blend 0.13 s, `×c`) | yaw −10 (hit side back), pitch +5 | **pitch +15 (arch), yaw −25 (rotate away)** | +25, yaw +25 (eyes stay on the ball) | **fit to the §3 "bow" checks** (start: roll ≈ +110 out to the side, pitch ≈ −25 behind the trunk, yaw ≈ +90 external rotation; the old pitch +130 / roll +60 folded the arm over the head) | +100 | −40 (hyper-extended) | +155 (points at the ball), roll +10 | +15 | −10 (bow) | **−70 (heels kick back)** | −30 |
| action (release, chain: Root/Waist 0–0.10, L arm 0–0.10, R shoulder 0.03–0.12, R elbow 0.06–0.12, R wrist 0.09–0.14; **contact ≈ 0.10**) | yaw +10, pitch −5 | pitch −25, yaw +10 (rotate through) | +15, yaw 0 | pitch +140, roll +20, **yaw −20 (internal-rotation whip)** | +25 (included ~155° at contact) | +40 (wrist snap) | +30 (pulls down to the chest) | +60 | **+45 (jack-knife)** | −20 | −30 |
| follow-through (0.12–0.30) | yaw +10 | −30 | +5 | +40, roll −15 (**across the body to the opposite hip**), yaw −30 | +10 | +30 | +20 | +70 | +30 | −20 | −20 |
**Hip rotation and split legs (human, 2026-11-25; T-058) — supersedes the cocked / action / follow Root yaw and leg cells above:** cocked: pelvis (Root yaw) **−30** (right hip back), shoulders **−55** (separation ~25), **left leg forward** (L hip +30, L knee −55), **right leg back, heel up** (R hip −20, R knee −105); action: pelvis turns through first to **+15** (peak before the trunk, before the arm) *(contact: replaced 6:10 PM PST Dec 6 by T-211 part C / technique-audit S9: pelvis and shoulders 0…+15, square to the net [AVCA], separation ≤ 10 [C-JS]; `SpikeAction` Root yaw 5, Waist yaw 0, roll +20 for the shoulder see-saw; was pelvis +10…+20 / shoulders +20…+30, 25° over-rotated)*, the right leg swings through (R hip +45 / knee −40, L hip +20 / knee −25); follow-through: legs nearly level (L +25 / −20, R +35 / −25) for the two-foot landing. Eyes stay on the ball (Neck compensates the pelvis + trunk turn).
**Real-spike reference (human, 2026-11-25 ~9:00 PM PST; VNL side-view slow motion; T-076) — current target:** wind-up = left arm straight up at the ball, right arm in the bow, trunk upright→arched, **both knees bent ~100–110° with heels kicked up behind** (small stagger); uncoil = **legs swing down and straighten first**, trunk straightens, left arm pulls down, right arm whips to full extension above / in front of the head; follow-through = arm forward-down to the opposite hip, mild pike (hips ~+25, legs straight). The T-058 fore-aft leg split is replaced by this; the SPIKED tuck below is now off by default (dial `Anim.SpikeScrunch` = 0).
**SPIKED-style exaggerated release (human, 2026-11-25 ~7:20 PM PST, from a SPIKED clip; T-071):** after contact the legs **fling forward into a tuck** — thighs to the chest, knees bent hard, trunk curled over them, arms wrapped down — peaking ~0.15–0.30 s after contact, then unfolding for the two-foot landing by ~0.45 s. Deliberately bigger than a real jack-knife (anime style); amplitude is a live dial (`Anim.SpikeScrunch`).
Feint: no cocking whip — R shoulder → +170, roll +10, elbow +5, wrist flick +30 at contact, Waist −5; 0.20 s; legs stay neutral-airborne.

**T-078 note (2026-11-25 ~10:05 PM PST, human's SPIKED clip, 30 fps back view, 2 spikes):** charge (take-off → release ≈ 0.5 s): the body keeps
leaning / twisting further every frame (wind-up builds with the charge, no held pose). Release: the arm goes cocked → straight up in ≈ 1 frame
and is forward / down 1–2 frames later (release → arm past the shoulder ≈ 0.1 s), starting on the release frame. ≈ 2 frames after contact the
body is tucked (knees up, chest over), compact ≈ 0.2 s, then the legs open and reach down before touchdown; after touchdown a gradual ≈ 0.4 s
sink. Style: big changes in 1–2 frames, then a slow settle. The human chose this SPIKED feel over the T-076 real-spike follow-through for the
whip, wind-up and tuck (T-076's cocked / contact poses stay).

### 10.6 Block (USA Volleyball; Volleyball Canada 2-player block)
| phase | Root | Waist | Neck | Shoulders | Elbows | Wrists | Hips | Knees | Ankles |
|---|---|---|---|---|---|---|---|---|---|
| ready at the net (on ground) | Y −0.25, pitch −5 | −5 | +15 | +75 (hands at shoulder height), roll +10 | +90 | −30 (palms to the net, fingers up) | +35, **yaw 0 (feet parallel to the net)**, roll +8 | −40 | +15 |
| take-off ("hockey stop", arms swing up close to the body — not wide) | use 10.4 take-off but shoulders → +150 with roll +5 | | | | | | | | |
| peak / hold in the air | pitch −3 | −5 (abs tight) | +10 | **+155 (hands over the net, not straight up)**, roll +8 (wide), yaw −10 (hands turned in toward the middle) | +5 | +15 (fingers spread, angled down) | 0 | −5 | −30 |
| contact press (0.06 s and back) | | | | → +145 | | → +25 | | | |
| landing | 10.4 landing, with shoulders → +60 and elbows +100 (**arms tucked in front**) | | | | | | | | |

### 10.7 Dive (Ireland LTPD dive: step toward the ball, push off one foot, lower the chest, extend one arm, hands hit first, chest/stomach slide, chin up, hands push back to slide)
Reaching arm = the side the ball is on relative to the dive direction (default right).
| phase (t) | Root | Waist | Neck | Reach arm (shoulder / elbow / wrist) | Other arm | Step leg hip / knee | Push leg hip / knee | Ankles |
|---|---|---|---|---|---|---|---|---|
| lunge (0–0.10; push leg extends first, trunk drops 0.03 later, arms 0.05 later) | Y −0.8, pitch −45 | −10 | +35 (chin up) | +120 / +10 / 0 | +110 / +30 | +70 / **−80 (knee over toes)** | −15 / −10 (pushing) | step +20, push −35 (toe-off) |
| flight / contact (0.10–0.25) | pitch −80 | +10 (chest leads) | +45 | **+175 / 0 / −10 (flat hand under the ball)** | +150 / +30 (reaching to the floor) | −5 / −10 | −5 / −10 | −40 (pointed) |
| hands land (0.25–0.32) | pitch −88, Y to floor | +15 (arch) | +50 | +165 / **+45 (absorb)** | +160 / +50 | 0 / **−45 (legs kick up behind)** | 0 / −45 | −40 |
| slide (rest of Dive.Recovery − 0.3) | hold | hold | hold | +170 / +20 (hands push back to slide) | +165 / +20 | hold | hold | hold |
| recovery (last 0.3; hands push 0–0.12, knees come under 0.08–0.22, stand 0.18–0.30) | pitch −88 → −40 → 0, Y → 0 | +15 → 0 | +20 | → +60 / +90 → +10 (push-up) → stance | same | → +100 / −120 → stance | same | → +18 |

**10.7b Dive revision (human, 2026-11-25 ~6:15 PM PST; T-066) — supersedes the arm columns above and the "hold" cells.** Human: "the legs are
nicely animated but the chest and upper body are very rigid … no part of the body should be stagnant, everything moving fluidly from the arms to the
chest … the hands are supposed to meet together in the middle." Research (2026-11-25):
- **Two-armed platform, hands together** — Volleyball Canada *Basic Diving*: "The hands come together for a two-hand dig if possible"; FIVB
  two-armed forward dive poster: the platform is formed "by putting the hands together with the arms straight", contact "just above the wrists",
  using "the angle of the arms, not arm swing"; one hand only "as a last resort" (VolleyballXL: an "emergency" option). USSC: in the deep lunge
  "get your hands out in front of you".
- **Chin up all the way** — Volleyball Canada: "The chin is up throughout the dive"; SportsEdTV calls it "the critical element".
- **Body wave on landing** — hands / forearms reach the floor first to absorb (Volleyball Canada: "the hands get to the floor to absorb the fall";
  VolleyballXL: forearm first, then shoulder / side as you slide), then **chest → stomach → hips → thighs** in sequence (SportsEdTV: "The body wave
  originates from the chest / stomach"); never flat on the chest or on the knees.
- **Back arched, not straight** — SportsEdTV drill: "The back should be arched, similar to the real movement … the trunk should not be straight";
  legs "relaxed up", toes pointed; FIVB: "both legs arc upwards into the air".
- **Hands push back to slide** — Volleyball Canada: "The hands push back to allow the body to slide"; USSC: "like a penguin sliding on the snow";
  FIVB: "push through so you end up flat"; recovery = push-up, knees under the body (VolleyballXL).
Design values (R15, default dive to the right; mirror only the trunk lean / step leg — **both arms reach to the middle**):
| phase | Root | Waist (pitch / roll / yaw) | Neck | Both arms (shoulder pitch / roll-in / elbow / wrist) | hands |
|---|---|---|---|---|---|
| lunge 0–0.10 | pitch −45, roll 8 toward the step leg | −10 / 6 / 8 (rotate toward the ball) | +35 | 95 → 110 / **−20 (adducted)** / 5 / 0 | **together in front, palms up, gap ≤ 0.3** |
| flight / contact 0.10–0.25 | −80 | +5 / 3 / 4 | +45 | 150 / −18 / 0 / −10 (platform under the ball, contact just above the wrists) | together |
| hands to floor 0.25–0.30 | −88 | +12 (arch builds) / 0 / 0 | +50 | 150 / −5 (hands separate to shoulder width) / 30 → 60 (absorb) / +40 (palms down) | apart, palms on the floor first |
| chest → belly → hips wave 0.30–0.42 | −92, Y to floor | **+15 → +25 (back arched; + = extension, A-041)**, ±2 roll sway | +55 → +50 | elbows 60 → 80 → 40 (load, then push) | planted, sliding back under the shoulders |
| slide (rest) | −92 | +25 → +18 (arch slowly relaxes), breath-like ±1.5 | +50 → +40 | shoulders 150 → 110 (hands push back past the head), elbows 40 → 20 | push back |
| recovery | as 10.7 | as 10.7, but every joint keeps moving (no hold) | +40 → +20 | → push-up | under the shoulders |

### 10.7c PANCAKE DIVE — the official dive (human, 2026-11-28 2:35 PM PST; T-106). Supersedes 10.7 / 10.7b wherever they differ
Human: "this file i have attached will be the official diving animation copy it as closely as you can". The file is a coaching clip,
*How to learn the diving pancake* (David Seybering, 12 s, 1080×1920, 30 fps). It shows steps 1–4 (progressions) and step 5 (the full dive from
a defensive read). It is not in the repo, because the repo is public and the clip isn't ours. The human keeps it locally; see T-106.

**Method (Architect, 2026-11-28):**
- Every frame of step 4 (t 4.43–6.83 s, a clean side view) and step 5 (t 9.53–11.87 s) went through MediaPipe Pose (full model, 2× upscaled
  crop). 143 / 145 frames were detected.
- Angles are in the image plane (sagittal, the camera is roughly side-on). The camera looks slightly down and the dive line runs a little
  toward the camera, so a flat body reads −18.5° (step 5) / −19.5° (step 4). Trunk angles below have that offset removed: 0 = horizontal,
  + = shoulders above the hips.
- Left / right swaps of the estimator were resolved by role:
  - **step leg** = the more flexed hip;
  - **reach arm** = the higher shoulder angle.
- Expect ±10° noise per angle.
- Sequence figure: `docs/analysis/dive-pancake-reference-2026-11-28.png` (stick figures from the landmarks; not video frames).

**What the dive is, in words:**
1. From a low read, a long lunge on the **step leg** toward the ball. The trunk drops to horizontal, and both arms swing forward to overhead.
2. Push off the step leg. The **trail leg kicks up behind**, nearly straight (a scorpion kick).
3. The **reach arm** extends fully ahead, straight elbow, low along the floor. Its **hand lands flat, palm down, and slides under the ball**
   (the "pancake"; the ball rebounds off the back of the hand).
4. The **support arm** comes down from overhead and plants beside / under the chest, elbow bent ~70°, to absorb.
5. The body is slightly head-down (−10°) as the hand lands. Then **chest → stomach → hips** land in a wave over ~0.5 s.
6. On the slide the reach arm stays extended on the floor. The kick leg keeps rising: hip hyperextension −65 → −80°, knee only ~15° bent.
   The step leg's knee bends 30 → 65° (heel up). Chin up; the head watches the ball.
- Sides:
  - reach arm and kick leg = the **same side**;
  - step leg = the **other** side (contralateral, like a walking step).

**Measured key poses** (medians of ±2 frames). Hip = thigh vs the trunk line: + flexion (forward), − extension (behind). Shoulder = upper arm vs
the trunk line: 0 along the body (down), 180 overhead. Knee / elbow = flexion (0 straight).

| # | key (step 5 time from the read) | trunk | step hip / knee | kick hip / knee | reach shoulder / elbow | support shoulder / elbow |
|---|---|---|---|---|---|---|
| 0 | ready / read (0.00) | +30 | 84 / 44 | 62 / 34 | 89 / 6 | 66 / 27 |
| 1 | lunge (0.47) | 0 (step 4: +49 → +20) | 79 / 46 | 48 / 19 | 129 / 16 | 113 / 29 |
| 2 | push-off, arms overhead (0.80) | −8 | 90 / 30 | 16 / 18 | 147 / 7 | 120 / 24 |
| 3 | kick rises, hand nears the floor (1.00) | −10 | 51 / 4 | −12 / 11 | 158 / 12 | 102 / 45 |
| 4 | **pancake contact** (1.20) | −10 | 44 / 7 | −16 / 28 | 168 / 4 | 70 / 74 |
| 5 | chest lands (1.54) | −5 | 9 / 8 | −35 / 36 | 174 / 0 | 36 / 70 |
| 6 | slide, hips down (1.87) | −4 | −2 / 33 | −68 / 20 | 186 / 1 | 12 / 47 |
| 7 | slide, kick peak (2.14) | 0 | −3 / 70 | −78 / 9 | 189 / 4 | 6 / 24 |

**Re-derivation note (T-110 part B, A-086, Nov 29):** `lune run tools/angle_spikes docs/analysis/dive-pancake-angles-2026-11-28.json --dive-keys` is the reference derivation from now on (nearest frame to step5's first frame + key time, ±2 frames, roles as above). With the estimator's L / R swaps relabelled, no column moves by more than 5° (row 4's step hip 38 → 43). Row 1's step leg is alignment-sensitive (the lunge moves ~15° per frame): it reads 88 / 57 at that alignment vs the 79 / 46 above, so treat that column as ±10°. The targets are unchanged.

Step 4 (from a standing ready, faster) agrees within ~15° on every column. It takes 1.2 s from the lunge to the chest landing; the reach hand is on the
floor 0.87 s after the lunge starts.

**Game timing (gameplay unchanged):** Dive.Duration 0.35 s, contact key at 0.25 s, Land at 0.32 s, Recovery 0.8 s. The real dive's read →
chest-land of 1.54 s is mapped linearly onto 0 → 0.32 s (×0.21):
- Lunge 0.10;
- PushOff 0.17;
- KickRise 0.21;
- **Contact 0.25** (= today's Flight key and the hit window);
- Land 0.32;
- Slide key 0.39 (row 6);
- KickPeak 0.45 (row 7).

From 0.45 to the recovery the pose drifts slowly (every joint keeps moving, 10.7b rule). The recovery stays as 10.7 / 10.7b. Making the
dive itself slower and closer to real time would be a gameplay change (Dive.Duration); only the human can ask for it.

**R15 design targets** (default = reach with the **right** arm: the ball straight ahead or to the right; a ball on the left plays the mirror;
the step leg is the opposite side). Root pitch ≈ −(90 − trunk); keep Waist +10 → +20 (mild arch) and Neck +45 → +55 (chin up) as in 10.7b.
Root Y offsets are **fitted** (tools/dive_fit floor checks), not taken from here.

| key (s) | Root pitch | reach shoulder / elbow / wrist | support shoulder / elbow | step hip / knee (R15 knee −) | kick hip / knee | notes |
|---|---|---|---|---|---|---|
| Lunge 0.10 | −70 | 125 / 12 / 0 | 110 / 28 | +85 / −45 | +40 / −20 | long lunge, step foot planted, trail leg pushing |
| PushOff 0.17 | −98 | 150 / 6 / 0 | 120 / 25 | +88 / −30 | +15 / −18 | both arms overhead, trunk just past horizontal |
| KickRise 0.21 | −100 | 162 / 10 / −10 | 105 / 45 | +55 / −8 | −14 / −14 | the kick leg passes the trunk line, still straight |
| **Contact 0.25** | −100 | **172 / 4 / palm flat down on the floor** | 72 / 72 | +42 / −8 | −22 / −22 | reach hand on the floor ahead of the head, under the ball |
| Land 0.32 | −95 | 176 / 3 / flat | 42 / 70 (hand planted by the chest) | +10 / −15 | −36 / −30 | chest touches; the support hand absorbs |
| Slide 0.39 | −92 | 180 / 3 / flat | 15 / 45 | 0 / −35 | −66 / −18 | hips down; the step heel lifts |
| KickPeak 0.45 | −90 | 180 / 4 / flat | 8 / 25 | 0 / −65 | −79 / −10 | the scorpion peak, held with a slow drift to the recovery |

**Gone from 10.7b:** the two-hand platform with the hands together (it's a one-hand pancake now), and the legs slapping flat after the
landing (DiveLegDrop / DiveLegBounce): in the pancake the legs stay **up**. Everything else in 10.7b still stands: chin up, a mild arch, no
frozen joints, the body wave. The 10.7 recovery stands.

**Tolerance for the T-106 rows:** every column within ±12° of this table at each key (measured on RigFK world segments); the reach hand
≤ 0.15 stud above the floor from Contact to the recovery; nothing through the floor (the tools/dive_fit floor rules).

### 10.8 Recharge (V) and sprint
| | Root | Waist | Neck | Shoulders | Elbows | Hips | Knees | Ankles |
|---|---|---|---|---|---|---|---|---|
| recharge (hands on knees) — **fit to the §6 world checks** (hands touching the thighs above the knees, head down, 0.7 Hz heavy breathing) | Y −0.2, pitch −15 | −30 (breath: +4.5 lift on inhale, round on exhale) | **head down (start ≈ −20)** | fit (palms on thighs) | fit (≈ 15, nearly straight) | +50 | −30 | +10 |
| sprint (blended over Roblox's run) | — | −10 | +8 | — | — | — | — | — |

## 11. Joint synergy layers (applied on top of every pose)

1. **Feet stay flat while grounded (foot-plant rule):** for a grounded foot, ankle pitch = −(Root pitch + hip pitch + knee pitch) so the foot
   stays level, unless the sheet asks for a toe-off/heel-plant (then the sheet value wins). Keeps the "bend of the joint" consistent with the
   squat depth automatically.
2. **Knees track over the toes:** hip yaw (toe-out) and hip roll (stance width) are applied **before** the knee bend, so the knee bends in the
   plane of the foot (no knock-knees). Cue: "knee over pinky toe" (U Calgary).
3. **Triple flexion/extension:** hip, knee and ankle move together — never one alone — in dips, landings and pushes (squat depth = knee
   flexion; hip ≈ knee + trunk lean; ankle from rule 1).
4. **Arms couple to the legs:** arms swing back while the legs dip, forward/up while they extend (arm swing raises take-off impulse ~11 %
   and lengthens the hip→knee extension delay — Cefai et al. 2024).
5. **Head on the ball:** a look-at layer turns the Neck (within §8) toward the ball whenever one is in play; poses give the base Neck value.
6. **Counter-balance:** the non-active arm opposes the active one (spike: left arm up while the right cocks; pulls down as the right whips).
7. **Proximal → distal (§9)** for every push/hit; **distal → proximal** for every landing/absorption.
8. **Weight shift:** Root offset Z moves 0.1–0.2 toward the push direction at contact (receive forward, back set backward).

## Sources (full-body)

- Honish, A. (2005) — *Indoor vs outdoor spike approach kinematics*, MSc thesis, Univ. of Manitoba (plant knee/hip ≈ 90°, arms hyper-extended
  ~parallel to the floor, last-step mechanics): https://mspace.lib.umanitoba.ca/server/api/core/bitstreams/c622d656-5a11-4e2c-b57e-5e90327df7bb/content
- Ridgway & Hamilton — spike approach/setup/extension timing (elite vs recreational): https://ojs.ub.uni-konstanz.de/cpa/article/view/2606/2454
- Cefai et al. (2024) — *An arm swing enhances the proximal-to-distal delay in joint extension during a countermovement jump*, Sci Rep:
  https://repository.essex.ac.uk/39117/
- Wikipedia — *Volleyball spiking* (approach steps, heel plant, bow position): https://en.wikipedia.org/wiki/Volleyball_spiking
- University of Calgary — *Approach jumps* cues: https://ucalgary.ca/shred-injuries/all-sports/volleyball/approach-jumps-game-speed
- UVic — *Ready position cues*: https://web.uvic.ca/~thopper/Unitplan452/netwall2000/Larry%20&%20Jen/Gametasks/Cues/ReadyPositionCues.html
- Volleyball Canada — basic defence / basic passing / ball pursuit skill sheets:
  https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Defense_Basic_for_e_module_skill_description_copy.pdf ,
  https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Basic_Passing_for_e_module_skill_description.pdf ,
  https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Defense_-_Ball_Pursuit_and_Retrieval_for_e_module_skill_description.pdf
- Volleyball Ireland — LTPD defence card (dive, roll): https://www.volleyballireland.com/wp-content/uploads/2020/12/LTPD-Defence-card.pdf
