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
| cocked (charge 1) | ~150–160° (abd ~130°) | ~80° | −15° (arched) | +30° | flexed ~90° (heels back) |
| contact | ~140° | ~155° | +15° | −10° | extending |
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
- **Recharge (V):** hands on the knees: trunk ~45° forward, upper arms ~40°, elbows ~150° included, knees ~150°; slow breathing bob (trunk ±3°, 0.5 Hz).
- **Sprint:** trunk ~10–15° forward lean over the run.

## 7. Fit criteria (T-046)

A pose **fits** when no joint exceeds §8's clamp, one-shots follow §9's proximal→distal order, and, measured from the live R15 parts (world space, from a side view), every listed segment angle is within **±8°** of the game
target above (±12° for spike/feint/dive in-air moments, which are brief), nothing intersects badly (hands through the head, legs through the
floor while standing), and the timing of each one-shot is within ±0.03 s of the table. Iterate until every pose fits.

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

Source: Physiopedia, *Range of Motion Normative Values* (AAOS clinical reference values; spine = VA limits). Game limit = clinical value
**+10° margin** (characters are stylised), applied as a clamp in PoseMath to every joint of every pose and blend. R15 mapping uses §0's
sign convention (pitch = sagittal, roll = side, yaw = twist).

| R15 joint | motion (clinical) | clinical ROM | game clamp (R15) |
|---|---|---|---|
| LeftShoulder / RightShoulder | flexion / extension | 180 / 40–60 | pitch −60 … +180 (flexion beyond 180 is not physical — cap there) |
| | abduction / adduction | 160–180 / 30 | roll outward 0 … +180, inward to −40 |
| | external / internal rotation | 90 / 70 | yaw −80 (internal) … +100 (external) — **spike/serve cocking exception: external rotation up to +140** (overhead athletes exceed clinical norms) |
| LeftElbow / RightElbow | flexion / extension | 140–150 / 0 | pitch 0 … +150 (**never hyperextend**) |
| LeftWrist / RightWrist | flexion / extension; radial / ulnar | 60–80 / 60–70; 20 / 30 | pitch −80 … +80; roll −30 … +40 |
| LeftHip / RightHip | flexion / extension | 120 / 20 | pitch −30 … +130 |
| | abduction / adduction | 40 / 20 | roll −30 … +50 |
| | internal / external rotation | 45 / 45 | yaw −55 … +55 |
| LeftKnee / RightKnee | flexion / extension | 135 / 0 | pitch −145 … 0 (**bends one way only**) |
| LeftAnkle / RightAnkle | dorsiflexion / plantarflexion | 20 / 50 | pitch −60 … +30 |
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
