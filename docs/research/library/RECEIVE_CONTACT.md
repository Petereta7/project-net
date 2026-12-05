# Receive contact: making the arms meet the ball, everywhere in the receive hitbox

Requested by the human (10:15 AM PST Dec 5 2026, via `master-prompt`): "when receiving the ball your arms should meet the
ball in your hitbox rather than just reflecting off… research the arm movement and mechanics required… and have it
synergize with our other animations and the recoil of a spike". The full prompt is in
[`receive-contact/PROMPT.md`](receive-contact/PROMPT.md).

Full reports, every claim with a URL, inferences tagged [I]:

| Report | Covers |
|---|---|
| [`receive-contact/volleyball_mechanics.md`](receive-contact/volleyball_mechanics.md) | Real forearm-pass and dig mechanics: platform formation, contact point (5–10 cm above the wrists), platform angle, off-body balls, every height zone, hard-driven balls, timing, kinematic studies, a contact-zone table, what must never happen on screen |
| [`receive-contact/animation_techniques.md`](receive-contact/animation_techniques.md) | Game techniques: IK families, contact prediction, motion / contact warping, zone pose libraries (TopSpin 2K25, EA FC keepers, MLB The Show), moving the body not only the arms, the ball cheat with perception limits, layer order, Roblox IKControl vs our Luau IK, remote players, a 21-row comparison and a recommended stack with numbers |
| [`receive-contact/our_build.md`](receive-contact/our_build.md) + [`measure/`](receive-contact/measure/) | Our build at 7a0b757: the box, the firing rule, the arm layers in order, where the ball is drawn, and **offline measurements** (a python3 / numpy port of the rig, the pose maths and ArmReach's solver, checked against the repo: Stance hands 1.135 vs the comment's 1.14) |

---

## 1. Why it looks like the ball "reflects off": measured, ranked

1. **The touch fires on the skin of a big box centred on the hips, not at the arms.**
   - The receive box is centred on the HumanoidRootPart: 9.2 × 1.6 × 6 studs, tilted −30°, following only the root's turn.
   - Buffered presses and every bot fire the moment the ball's surface touches it (tolerance 0). With the ball radius,
     that shell sits **±5.5 studs to the side and ~2.6–3.9 studs out front**.
   - The forearm platform can only reach **1.15–1.43 studs from the shoulder** (a straight arm is ~1.6).
   - With the ball resting on the forearms, the arms alone cover **~1 %** of the box, 2 % with a 0.5-stud body shift
     and 4 % with 1 stud. Even an optimistic "any contact direction" bound gives only 30 / 36 / 48 / 61 % (arms /
     +10° lean / +0.5 / +1.0 stud).
   - **Front-face entries are 0 % arm-reachable.**
2. **The contact pose arrives about 4 frames late.** The Receive one-shot starts on the touch, its contact key is at
   +0.05 s, and the body is written a frame after the ball is drawn. At 60 fps the platform reaches its contact pose
   ~75 ms after the ball turned, with the ball already **2.5–2.7 studs away**. The ball turns between the hands, then
   the arms rise into empty space behind it.
3. **The ball is never drawn at the contact point.** The frame before shows it outside the box; the turn frame already
   shows it leaving.
4. **The arm IK targets the hands, not the forearms**, and nothing aims the platform. Receive offsets put each hand 1.0
   under and 0.9 beside the ball centre, so at the turn the ball sits **between the hands, 0.4–0.9 above the forearm
   plane (it should be 1.44) and 0.7–1.9 studs past the platform toward the hands**. After the touch the target freezes
   one frame along the outgoing path and fades over 0.15 s.
5. **PERFECT and the new ring are centred on the hips**, not the platform. A buffered press can never grade PERFECT. The
   ring closes with the ball 1.7–2.7 studs *past* where a buffered press fires, at or below the platform.
6. **Nearby remote receivers are drawn late.** For a teammate or bot within 18 studs, the drawn ball has no delay, so
   it flies on *through* the receiver for the full network lateness (~6 studs at 60 studs/s), then gets dragged back.
7. Minor: the recoil peaks at 0.12 s on the shot clock, a flinch *after* the ball has gone (it never pulls the arms off
   before contact). There's no receive hit-stop today. The dive's pose runs on its own timeline and plays nothing on
   the touch.

No test checks it: `tests/HitboxBody.spec.luau` only checks the forearms are inside the box at the contact pose, not
that contacts happen near the forearms.

---

## 2. How real players meet the ball (the mechanics the animation has to show)

- **The platform:** hands joined, thumbs level and down, elbows locked (~172°), shoulders shrugged forward. **Contact
  5–10 cm above the wrists** (skilled 7.3 cm vs unskilled 4.4 cm, Ridgway & Hamilton), with the ball centred between the
  forearms.
- **The angle does the passing:** the platform faces the target. Platform normal ≈ the bisector of the reversed incoming
  direction and the target direction, tilted 5–10° up on digs. Skilled passers send the ball out at ~64° above
  horizontal, with 9–13 ms of contact.
- **Feet first, arms last:**
  - foot movement is timed from the serve or hit, while arm movement is timed from contact (Dutch national team study);
  - lower with the knees and hips, never by dropping the arms (centre of gravity −11–13 cm);
  - receive between the knees, not above waist height (FIVB);
  - **one arm move, then hold** the platform ≥ ~100 ms; no swing ("bunt", Reynaud);
  - at contact the legs extend and the shoulders shrug toward the target, with a short follow-through (~+35° at the
    shoulder; less or a slight give on hard digs).
- **Off-body:** **drop the inside shoulder** (the outside one lifts and wraps), rotate the trunk, and keep the shoulder
  line parallel to the platform. Level shoulders make the ball skip sideways.
- **By height:**
  - low: collapse to the knees, a sprawl / double push, or a dive, with the platform parallel to the floor;
  - chest: step back or drop the hips, otherwise shrug and tilt;
  - shoulder / face: overhead dig (firm hands, no wrist) or tomahawk;
  - wide: two arms if at all possible; one-arm / J-stroke / pokey only in emergencies;
  - hard at the torso: "chicken wing" elbows or a roll back.
- **Hard-driven spikes** (25–28 m/s, ~0.25–0.35 s to react): a split step before the hit, the platform already out, a
  slight relaxing give at contact, the platform angled high toward mid-court, the body low and forward.
- **Joint angles at contact:** elbow ~172°, upper arm 51–75° from the trunk, trunk lean ~20°, knee 147–155°.
- **Never on screen:**
  - the ball passing through the forearms;
  - contact on the hands or fists (except the overhead / tomahawk / pokey animations);
  - the platform forming in the last frames;
  - an arm swing through the ball;
  - bent tucked elbows on a normal pass;
  - dropping the arms with straight legs;
  - standing up through contact;
  - level shoulders reaching sideways;
  - **the platform facing away from where the ball goes**.

---

## 3. How games do it (what transfers to Roblox)

- **The arms alone can't cover a gameplay hitbox.** Sports games use a **library of zone poses** plus small IK trims,
  and IK only "for final tweaking" (Hodgman's four corners plus centre; TopSpin 2K25's 9 animations per stroke style;
  Unreal's Body Mover). The reach comes from the zone pose, a root / hip shift and the spine; the arms aim the platform.
- **Reach budget, sideways [I]:** zone pose 2.5 studs + root 1.0 + spine 0.6 + arms 0.3 + ball cheat 0.5 = ~4.9.
  The last ~0.4 stud of the 5.5-stud shell needs a small foot slide.
- **Timing:** body from commit or `tc − 0.6 s`, platform IK from `tc − 0.30 s`, full by `tc − 0.10 s` (at least 50 ms
  before contact). Today's `Reach.Lead 0.1` becomes only the final correction window.
- **Smoothing:** predicted contact through a critically damped spring (half-life 40 ms, speed cap 40 studs/s).
  - Joint change ≤ 6°/frame, ≤ 12°/frame in the last 0.1 s.
  - If the prediction jumps > 1.5 studs, re-pick the zone with a 0.15 s inertialization.
  - Start softening at 0.95 of the straight arm (today 0.995 sits near the elbow lock, where IK pops).
- **The ball cheat (draw-only):**
  - Perception data (a 2025 Michotte replication): a "launch" reads as caused by the hitter only if the delay stays
    under ~33–67 ms, and on-screen gaps of 3–12 mm already cost a lot. Horizontal path errors are noticed more than
    vertical ones.
  - Start: ease in over 3 frames, offset cap 0.5 stud (vertical preferred), **zero gap on the contact frame**, direction
    change within 1 frame.
  - Afterwards: sideways error gone in 2–3 frames, the rest decaying at ~0.85 per frame. EA FC 23 does the same
    separation: impact pushes the keeper's hands "visual only".
- **Layer order:** base pose → zone pose → root / legs (feet re-pinned) → spine → **platform IK, full weight until
  contact + 1 frame** → recoil *added after* the IK (onset +1 frame, peak +50 ms, decay 150–200 ms) → hit-stop (pose
  only).
- **Roblox:** the Animator (IKControl included) writes before PreSimulation; our Luau writes in PreSimulation win. So
  keep the IK in Luau, as ArmReach does. IKControl can't follow our own root / spine offsets, and lags targets moved by
  physics. Skip the procedural layers on frames where `Animator.EvaluationThrottled` is true. Budget ≤ 0.05 ms per active
  character on mobile [I].
- **Remote players:** every client runs the same layer for every character from replicated events, aiming at its own
  drawn ball and drawn contact time. Never roll back a contact that has already been shown (Knockout City's rollback is
  visibly jarring).

---

## 4. Recommended design

### 4.1 The decision it needs (gameplay or not)

The geometry leaves two honest routes. **Both keep the 0.5 s press window, the hitbox size and the rule that every grade
plays the same.**

- **Option A: cosmetic only.** The touch still fires on the box skin. The body, the zone pose and the platform IK go
  out to meet the ball, and a ≤ 0.5-stud draw-only cheat closes what's left. It reaches the whole shell except the far
  corners, which need a ≤ 0.4-stud foot slide. No gameplay, server, bot or sim change. **Cost:** on balls far to the side
  the player's body visibly lunges up to ~4 studs sideways for a moment (zone pose + hip shift + lean), then recovers.
  The hitbox stays at the real position.
  - **Measured correction (12:10 PM PST Dec 5, A e306848):** "the whole shell except the far corners" was read off the
    per-axis budget table (`receive-contact/animation_techniques.md` §4), not measured. A's first measurement, a single
    horizontal budget of 4.81 studs over a uniform 729-point grid of the box (skin + interior), covers **51 %** at zero
    miss; the rest lie more than 4.81 studs from the sweet spot (A: the outer sides and corners). R-205 asks for the per-axis budget and the coverage on real
    contact points before the human sees the pair. `[I]` until then.
- **Option B: A plus a gameplay change.** The touch fires at the ball's **closest approach to the platform sweet spot
  inside the box**, not at first contact with the skin. The ball then really turns at the arms. **Cost:** a server /
  client / bot change. Touches land a few frames later and nearer the body, so the default hash moves, the bot sweep and
  phase standard run again, and the feel the human tuned changes. It would ship behind a flag and be measured first.

**Recommendation: A now, B as a measured experiment afterwards** (a flag, the phase standard, and the human's eye in
Studio). A fixes what you see without touching gameplay. B fixes the cause but changes feel, so it needs evidence.

### 4.2 Option A, layer by layer (starting numbers, all TUNE)

1. **Predict the contact** every frame from the drawn path: `tc` and `pc`, the closest approach to the platform sweet
   spot (forearm midpoint ≈ 1.4 studs ahead of and 0.2 above the root; the box-skin entry for buffered presses and bots).
   Smooth it with the spring (half-life 40 ms, cap 40 studs/s); re-pick the zone on a jump > 1.5 studs (0.15 s
   inertialization).
2. **Zone poses (new keys, 3 × 3):** heights low / waist / high × sides left / centre / right.
   - **low:** collapse (knees ~90–110°, platform parallel to the floor);
   - **waist:** the standard platform (elbow ~172°, upper arm 51–75°, trunk ~20°, knee 147–155°);
   - **high:** chest shrug or tilt; face height uses an overhead-dig variant (firm hands);
   - **sides:** **inside shoulder dropped 15–30°**, trunk yaw 20–45° toward the ball, a lunge step whose authored reach is
     up to ~2.5 studs.

   Blend between them by the predicted contact (a 2D blend), from commit or `tc − 0.6`.
3. **Root / hips** shift up to 1.0 stud toward `pc` (≤ 12 studs/s), with the feet **re-pinned** by the existing legIK.
   For the outermost ±0.4 stud, a small foot slide is allowed; see question Q2.
4. **Spine:** lean up to 15° (today ArmReach's Lean is 10°), from `tc − 0.4`.
5. **Platform IK** (ArmReach retargeted, mode Receive).
   - **Target:** the forearm point 7 cm (≈ 0.25 stud) proximal to the wrists, midway between the arms, placed on the
     ball's surface along the platform normal `n = normalize(normalize(−v_in) + normalize(v_target))`, biased up 5–10° on
     digs and clamped so the ball stays on our side.
   - **Timing:** from `tc − 0.30`, full by `tc − 0.10`, held at full weight until `tc + 1` frame, then a 0.20 s blend out.
   - **Limits:** ≤ 6°/frame (12° in the last 0.1 s); soften from 0.95 of the straight arm.
6. **Contact pose on time:** start the Receive one-shot's contact key **at the predicted contact**, not +0.05 s after
   it (T-185 §4 "start the drive before contact"). The press still fires the touch at the same moment; only the body
   arrives earlier.
7. **Ball cheat** (draw-only, the local drawn ball and every client's drawn ball):
   - ease in over 3 frames; cap 0.5 stud, vertical preferred; zero gap (≤ 0.1) on the contact frame;
   - the turn within 1 frame;
   - sideways error gone in 2–3 frames; the along-path error decays at ~0.85 per frame; `ReconcileTime 0.1` as the
     fallback.
8. **Recoil** (T-198, already built) is **added after the IK**: onset `tc + 1` frame, peak +50 ms (today +0.07 / 0.12 on
   the shot clock, so move it earlier), decay 150–200 ms, scaled by incoming speed. The platform is pushed down and back;
   the arms never leave the ball before contact.
9. **Hit-stop:** pose only.
   - **The human picked "hard digs only, 1–2 frames"; keep his pick.** The research suggests 2 frames on every receive;
     that's noted, not applied.
   - The drawn ball holds only if the timebase can catch up afterwards.
10. **Remote receivers:** apply the BallTimebase delay near receivers too, so the drawn ball doesn't fly through a
    teammate or bot and get dragged back (cause 6, lane C).
11. **PERFECT and the T-201 ring re-centred on the platform sweet spot** instead of the hip centre. Grades are looks and
    sound only now (human, 9:05 AM), so this is cosmetic. The ring then closes on the forearms, and a well-timed
    buffered press can grade PERFECT again.
12. **Dive contacts:** the dive's forearm reaches the ball by the same platform IK at the touch, within the dive pose's
    own reach; there's no separate fix.

### 4.3 Proof (rows and Studio)
- **A new `ReceiveContact.spec`** over a grid of ≥ 405 contact points across the box (the 18-zone table plus a dense
  grid), each at 30 / 60 / 144 fps:
  - on the contact frame, the drawn ball surface is **≤ 0.15 stud from the platform zone** wherever the reach budget
    covers it, and the cheat never exceeds 0.5 stud;
  - the platform normal is within 20° of the outgoing path;
  - no joint moves > 12° per frame; the feet stay pinned (slide ≤ the cap); Balance soles ≥ −0.05;
  - the contact pose lands on the contact frame ±1;
  - mutations: IK on the hands instead of the forearms, the contact key back at +0.05, recoil before the IK, and no
    cheat. Each must fail a row.
- **Studio:** side + gameplay strips for 9 zones (3 heights × 3 sides), the frames −2 … +3 around contact, own and
  remote; the deep sync check first.
- **A pair for the human:** before / after on the same balls.

### 4.4 How it fits the other work
- **T-198 (receive kick):** the recoil stays and moves after the IK (onset +1 frame, peak +50 ms). The dig slide pair
  (planted vs 0.3 stud) merges with the foot-slide question here (Q2).
- **T-181 / A-186:** foot pins and hold grounding are reused; the zone poses must pass the same Balance rows.
- **T-188 / T-189:** the receive puff spreads sideways off the forearms. Effects spawn at the **platform contact point**,
  which now matches the ball. Sounds are unchanged.
- **T-201 (ring):** re-centred (item 11).
- **R-198 / bots:** bots get the same layer; their touches fire on the box skin as before.

---

## 5. Questions for the human

- **DECIDED (human, 10:40 AM): route A, as a lunge** ("the player should lean to make up the distance kind of like a lunge"); the **foot slide is allowed**; **PERFECT and the ring re-centre on the forearms**. Tasks: T-202 (A), T-203 (C). B is not planned.
- **Q1: A, or A then B?** Recommended: A now; B later as a flagged, measured experiment.
- **Q2: on the widest balls, may the feet slide a little** (≤ 0.4 stud) so the platform truly reaches, or should the
  ball cheat do the rest? This is the same question as the dig-slide pair in T-198; recommended: build both and show
  you, as you asked there.
- **Q3: re-centre PERFECT and the timing ring on the forearms** (cosmetic now that grades play the same)? Recommended:
  yes.

---

## 6. Gaps

- The time between arm onset and contact in elite receivers: Benerink's full paper wasn't accessible.
- Some Ridgway values came from a scanned page and need checking against the original PDF.
- No elite dig 3D motion-capture study was found; the joint angles come from four small film studies.
- No public technical detail on Madden / Mario Tennis / Spider-Man contact IK.
- Roblox replication rates and IK costs on mobile are unofficial or unmeasured; `PerfProbe` measures them.
