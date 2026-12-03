# Animation craft and game feel: a practical library for Project NET

Research compiled 2026-12-03 for the procedural R15 BodyAnimator, the camera and the contact VFX. It covers mechanics and
craft only; nothing here copies any game's assets, names or UI.

**How to read the tags**
- **[V]**: the source was fetched and the claim or number was read on the page (or in the file) during this research.
- **[V-page]**: the page or video was confirmed to exist, but this detail comes from memory of the talk or book and was
  not re-read. Check before relying on it.
- **[U]**: unverified. No source could be fetched that confirms it. Treat it as a hypothesis.
- **HUMAN FEEL**: a suggestion that needs the human to look and decide. Most "feel" numbers do.

**Where Project NET stands today** (read from the repo, so the suggestions build on what exists):
- `BodyAnimator` writes every R15 `Motor6D.Transform` in `RunService.PreSimulation`. Hold poses **cross-fade** over
  `Anim.BlendIn` 0.12 s and `Anim.BlendOut` 0.15 s. One-shots have per-joint lags. Shuffle, idle breathing, foot plant,
  §8 joint clamp and head look-at are layered on top.
- The inputs are **release-based**. Receive fires on LMB release, and its hitbox stays live 0.5 s after the release. Spike
  fires on release in an r = 5 sphere and keeps a 0.1 s buffer. Set (F / R) has a 0.1 s buffer. Dive has a 0.1 s
  `LandBuffer`.
- `ContactFeedback` plays a thump and a 0.18 s air puff with 5 particles. The spike puff is ×1.3.
- There is **no** hit-stop, **no** camera shake, **no** ball trail and **no** ball squash. The camera is a scriptable
  over-the-shoulder rig.
- The ball has a height shadow (it grows and fades with height) and a landing marker (still flagged as a testing aid).
- The hitter's own touches are predicted and shown at once, then blended into the server's path over `ReconcileTime` 0.1 s.
- GDD §5 sets two feel targets: input → visible reaction < 100 ms, and receive timing "easy to learn, hard to master".

---

## TL;DR: top 10 actionable ideas, ranked by impact on feel ÷ effort

1. **Make the contact frame land on the contact.** For set, receive, spike and block, IK the hands and forearms onto the
   **drawn ball** over the last ~80–120 ms before the gameplay contact, then let go into follow-through. Today the poses
   are sheet poses, so the ball and the hands can miss each other visibly. This single change sells "I hit that" more than
   any VFX. Use the analytic two-bone IK we already have for legs, applied to the arms (§7, §8).
2. **Add a cosmetic hit-stop to the hitter's body, not the ball.** On the hitter's own client, a spike or block contact
   holds that character's pose for **2–4 frames (≈33–67 ms)**, scaled by power. Add a small decaying shake on the
   receiving body part. The ball and the simulation never stop. Smash Ultimate's hitlag starts at about 6 frames and caps
   at 30 frames [V]. Guilty Gear Xrd uses 7 frames for lights and about 10 for heavies [V]. Lethal League deliberately
   lengthens the pause as ball speed grows [V]. **HUMAN FEEL** on the length (§4).
3. **Replace the hold-pose cross-fades with inertialization.** At a pose change, store the per-joint offset and velocity
   between the old output and the new target, and decay the offset with a critically damped spring (half-life
   ≈ 0.04–0.08 s). This keeps momentum through transitions: no "mushy" 0.12 s cross-fade, and no pop. It is cheaper than
   evaluating both poses, which is the whole point of Gears of War's version [V] (§6).
4. **Add a landing absorb scaled by fall speed, and springy secondary motion.** Scale the landing dip depth and duration
   by `|vy|` at touchdown, not a fixed pose. Add a damped spring on pelvis height and on torso pitch, driven by root
   acceleration, so stops, cuts and landings overshoot slightly and settle. This is Rosen's core trick for making a few
   poses feel alive [V-page] (§1, §6).
5. **Put anticipation in the charge, not after the release.** Our inputs are hold-then-release, so the wind-up can play
   **while the player holds**, and the release can go to the contact pose within 1–2 frames. The spike already does this
   (`SpikeWindupTime`). Extend it to the receive (knees sink, platform drops and locks as charge grows) and the set (hands
   load above the forehead). Responsiveness costs nothing, and the weight comes for free (§3).
6. **Give the receiver some recoil.** On a receive or dig, push the arms, shoulders and pelvis back by a few degrees in
   the incoming ball's direction over ~0.1–0.15 s, scaled by the incoming speed. Then let it spring back. Knockout City
   does the same: "a little push-back from the velocity of the ball over the next few frames" on a catch [V]. A hard spike
   that is dug should *look* hard to dig (§5).
7. **Add a trauma-based, rotational camera kick for the local player only.** It should be small: ≤ 1–1.5° roll and pitch
   at trauma 1, `shake = trauma²`, smooth noise, decaying to 0 in ~0.3–0.4 s. Trigger it on your own full-power spike
   contact, on a block you make, and on a kill landing within a few studs of you. Add a settings toggle. Eiserloh's model
   is "trauma" with a squared response and noise [V via the Bevy example that implements his talk]. **HUMAN FEEL**:
   amplitudes, and whether to have it at all (§4).
8. **Make the ball readable at speed.** Add a short trail (Trail / Beam) that only appears above ~70 % of spike speed.
   Add a 1–2 frame volume-preserving squash and stretch of the *drawn* ball at hard contacts. Decide whether the landing
   marker is a permanent feature or a practice-only aid. Keep the shadow (§9). **HUMAN FEEL** on the trail length and
   whether the marker stays.
9. **Tell the player how good the timing was.** Grade each touch (early / good / perfect / late) from the existing release
   vs. ball-in-hitbox times. Show the grade through feedback the player already reads: the thump pitch, the puff size, and
   a one-word toast in practice mode. TopSpin 2K25 added a timing meter so "you know exactly what happened" [V]. This is
   the cheapest path to GDD §5's "easy to learn, hard to master" receive. **HUMAN** design call (it touches the GDD).
10. **Keep every smoothing step framerate-independent, and state it in half-lives.** BodyAnimator already uses
    exponential decay (`LookRate` as `1 − e^(−rate·dt)`, and `PoseMath.settle`). Keep that rule for every new layer
    (springs, recoil, inertializer, camera kick), and prefer **half-life in seconds** as the Config unit:
    `lerp(x, g, 1 − 2^(−dt/halflife))` [V] (Holden). It is easier to tune by eye than a rate (§6).

Runner-ups: hold-to-buffer (Smash Ultimate style) for set and spike (§10); a slightly torso-weighted look-at chain (§7);
foot locking with an unlock radius for the shuffle (§7); slow-motion replays of rally-ending spikes (§5).

---

## 1. Procedural animation: Overgrowth, Rain World, procedural legs

### Key ideas
- **"First, do no harm to the gameplay"** (David Rosen) [V via techarthub]. Animation must never reduce
  responsiveness. The character's physics and control come first, and animation is layered on top. Users who discussed
  the talk summarise this as "Responsiveness was programmed into the physics" [V via Unity forum].
- **Very few poses.** Overgrowth's locomotion and actions are built from about **13 keyframes in total** [V], blended by
  interpolation and procedural layers that can each be toggled to see what they add [V via techarthub].
- **Drive the blend by physical quantities, not by time** [V-page]:
  - The run cycle uses two or a few poses (pass / reach), with the phase advanced by **distance travelled**. Feet
    therefore never slide at any speed. A third-party summary of the technique says: "Based on the distance travelled,
    switch between them" [V via Unreal forum].
  - Jump poses are blended by **vertical velocity** (rise → apex → fall). Our `FlightRise / Airborne / FlightFall` blend
    by `vy` (T-076) is already this.
- **Springs give life** [V-page]. Secondary motion (the body bobbing, the head and torso lagging and overshooting) comes
  from damped springs on top of the poses. That makes 13 poses read as continuous motion.
- **Rain World**: each creature is a few physics "chunks" (the slugcat is **two circles held at a fixed distance** [V]),
  and the limbs and tail are cosmetic, drawn on top and "procedurally animating based on the player's inputs" [V]. The
  general method is "a bunch of points in space" connected at set distances [V]. Lesson: let a simple physical body carry
  the motion, and let the cosmetic limbs follow it.
- **Procedural legs** (DevForum IKPF, R15 IK foot placement) [V]: raycast down for the ground, solve two-bone IK by the law
  of cosines, and move the foot on an arc, clamped above the ground. Step when the foot drifts past a radius from its
  rest spot.

### Concrete numbers
- 13 keyframes in Overgrowth [V]. Talk: GDC 2014, about 25 minutes [V].
- Rain World: two body chunks per slugcat [V].

### Apply to Project NET
1. **Drive the shuffle phase by ground distance** in `PoseMath.shuffle`, not by time, if it isn't already. Stride length is
   a Config number, and the phase is `distance / stride`. This removes the skating that shows on slow shuffles in stance.
2. **Add springs on pelvis height and torso pitch**, driven by root acceleration (half-life ≈ 0.08–0.12 s, slightly
   under-damped, ratio ≈ 0.6–0.8). Cuts, stops and landings then overshoot slightly and settle. One small layer, applied
   after the hold pose and before the clamp. **HUMAN FEEL** on the amount.
3. Keep "do no harm" as the rule for every suggestion below. Nothing cosmetic may move a hitbox, delay a touch or change
   when an input is accepted.

---

## 2. The 12 principles, applied to games

### Key ideas (Jonathan Cooper, *Game Anim*, excerpted on Game Developer [V])
- **Anticipation is the main tension.** Designers want short wind-ups for responsiveness, and animators want frames for
  weight. "Too little and the desired move ... will have little weight". Too long feels unresponsive. Enemy (opponent)
  telegraphs should be *longer* so they can be read. Bigger actions get more anticipation (risk vs. reward) [V].
- **Follow-through and overlapping action** sell the weight *after* the action. Mark the frame where the player
  **regains control**, and let the follow-through play out if no new input arrives (a cancel window) [V].
- **Squash and stretch** is usually faked through poses (extended limbs on take-off and landing), because engines often
  skip bone scaling. Preserve volume [V].
- **Slow in / slow out.** A swing at full speed from frame 0 looks light. Weight lives in the ease [V].
- **Arcs.** Clean arcs can look floaty, and breaking an arc (the head snapping after the body stops) adds realism [V].
- **Timing.** The same punch over 2 frames reads faster and lighter than over 5. **Hold poses after a fast action** so
  the player can see it [V].
- **Exaggeration.** Hold the apex of a jump longer than reality, and keep exaggeration consistent across the project [V].
- **Solid drawing** in games is body mechanics: centre of mass, balance, and the reaction chain up the body when a foot
  strikes [V].
- **Overwatch first-person**: stretch and anticipation on a fire (McCree's arm stretches before the shot, then the recoil
  kicks up), and clarity over detail (motion that blocks the view is cut) [V].

### Concrete numbers
- A punch over 2 frames vs. 5 frames: the speed reads directly from the frame count [V].
- God of War cancel windows (Game Developer "Combat Canceled") [V]. In the example, a 60-frame attack has hit frames
  15–20. A buffered follow-up can be queued only up to frame 21 (pre-hit). An instant follow-up is allowed from frame 21
  to frame 60 (post-hit). Block cancels at any frame. Kratos had about 4,000 cancel branches in God of War II.

### Apply to Project NET
1. **Hold the contact pose for 2–4 frames** after each touch (spike arm fully extended, set hands at full extension, bump
   platform locked) before the follow-through starts. This is the "hold poses after a fast action" rule, and it is free
   readability for the *other* players, who see our spike only after the network delay.
2. **Opponent spikes need a readable telegraph.** Remote players' spike cocking should be *at least* as long as the local
   one. Do not shorten the remote wind-up to hide latency. A clear arm-back at the apex is what a blocker reads
   (cf. the GDD's "spikes readable but punishing").
3. **Mark a control-return frame on every one-shot.** Movement and new inputs are accepted from that frame, and the rest
   of the one-shot fades out under the new hold through inertialization (§6) instead of finishing. Check that Landing and
   BlockLanding never lock out an input the gameplay already allows.

---

## 3. Animation vs. responsiveness

### Key ideas
- Human response loop (Card, Moran & Newell's Model Human Processor, as summarised by Stephen Morris) [V]: perception
  ~100 ms (50–200), cognition ~70 ms (30–100), motor ~70 ms (25–170). The minimum observe-decide-act time is ≈ 95 ms, and
  the full correction cycle is ≈ 240 ms.
- A game should show a response within about **100 ms** of the input to keep the sense of direct control [V via
  kirsturino]. GDD §5 already targets < 100 ms.
- **Put the commitment before the press.** When the input is a hold-then-release, the anticipation can happen *during the
  hold*, which the player chose. The release can then go straight to action. This is why charge mechanics feel weighty
  and responsive at once [U: this is a synthesis of the sources above, not a quoted rule].
- Swink's definition of game feel: "real-time control of virtual objects in a simulated space, with interactions
  emphasised by polish" [V via Wikipedia]. His six building blocks are input, response, context, polish, metaphor and
  rules [V].

### Concrete numbers
- ~100 ms perception, ~70 ms cognition, ~70 ms motor, ~240 ms full correction cycle [V].
- At 60 fps, 100 ms = 6 frames. A response that starts on the next frame (16.7 ms) feels instant.

### Apply to Project NET
1. **The first visible frame after a release must already be the action.** For a spike, the arm starts forward on the
   release frame (no extra cocking after the release). For a set, the hands start pushing. For a receive, the platform
   rises. Measure it in Studio: input timestamp → first changed `Transform` should be ≤ 1 frame.
2. **Grow the receive and set wind-up with the charge**, like the spike already does (`SpikeWindupFirst`, `SpikeWindupTime`).
   At full charge the body is fully loaded, so the release reads as an explosive extension. **HUMAN FEEL** on the depth.
3. **Never add a pose that must finish before an action is accepted.** Landing, recharge and dive recovery may *look*
   committed, but any input the gameplay accepts must cut them on the same frame.

---

## 4. Hit-stop, screenshake and juice

### Key ideas
- **Juice It or Lose It** (Jonasson & Purho, GDC Europe 2012) [V]: they crank "a boring old game up to eleven, live on
  stage" [V]. The game is a Breakout clone, and the techniques are tweening and easing, squash and stretch, particles,
  screen shake and sound [V-page for these details].
- **The Art of Screenshake** (Jan Willem Nijman, Vlambeer) [V]: about 30 small tweaks to a dull shooter. Recreations
  list the effects [V]: bigger bullets, muzzle flash, impact effects, hit reaction, enemy knockback, permanence,
  camera lerp, screenshake, player knockback, **hit pause**, recoil. One example: shake the screen *opposite* to the
  direction of fire [V].
- **Hit-stop (Sakurai)** [V]:
  - Both attacker and victim freeze for the same time, and more damage gives a longer freeze, up to a cap.
  - The victim shakes, and the attacker shakes only slightly and keeps drifting very slowly. Grounded characters shake
    side to side, airborne characters up and down. The shake starts large and shrinks, and its amplitude scales with
    camera distance.
  - **Hurtboxes do not move** during the shake, so the shake is purely visual.
  - The victim blends from the flinch into the hurt pose over 4 frames *during* the freeze.
  - Sakurai's later video lists 8 techniques [V]: shake the hit character more, don't move the hitbox, shake horizontally
    on the ground and vertically in the air, lessen the shake over time, control the amount, interpolate into the damage
    pose, keep the attacker moving a little, and scale the shake by camera distance.
- **Lethal League**: hit pause was added so hits "meet resistance", and it grows with ball speed, to "multiple seconds"
  at extreme speeds, which "upped the hype by a ton" [V]. This is the closest analogue to a spiked ball.
- **Camera shake (Squirrel Eiserloh, GDC 2016, "Juicing Your Cameras With Math")** [V-page]. Events add **trauma** in
  [0, 1], which decays linearly. Shake = trauma² (or ³), sampled from smooth noise (Perlin), not random jumps. Rotation
  matters more than translation in 3D. The Bevy engine's example implements this talk with `TRAUMA_EXPONENT` 2,
  `MAX_ANGLE` 10°, `NOISE_SPEED` 20, decay 0.5 per second, and +0.4 trauma per event [V]. Those are 2D-demo values,
  far too big for a third-person 3D game.
- **How much juice**: Kao's study (cited in Pichlmair & Johansen's survey) found that **medium and high juiciness beat
  both none and extreme** on player experience, motivation, play time and performance [V via the survey]. Juice can also
  hide which elements matter mechanically [V].
- **What drives "impact feel"** (Lin et al. 2022, a ranking of 16 action games) [V]: **hit-stop**, **coherent sound**
  (audio-visual sync) and **camera control** separated the top games from the bottom ones. Camera shake and slow motion
  were present but not decisive.

### Concrete numbers
| Source | Number |
|---|---|
| Smash Ultimate hitlag [V] | ⌊(damage × 0.65 + 6) × multipliers⌋ frames, cap 30 (min 0 if no knockback); electric ×1.5. Melee: ⌊damage/3 + 3⌋, cap 20 |
| Guilty Gear Xrd [V] | about 7 frames light, ~10 frames heavy |
| Smash perfect-shield freeze (Ultimate) [V] | attacker +14 frames of hitlag, defender +11 |
| Sakurai [V] | 4-frame blend into the hurt pose during the freeze |
| Vlambeer [V] | 33 % chance of a harmless explosion on enemy death (a randomness-for-texture example) |
| Survey [V] | white flash on a hit for "a frame or two"; Holedown slows time to a near halt for "a few frames" |
| Bevy / Eiserloh demo [V] | trauma² response, 10° max roll, 0.5 per second decay (2D) |

At 60 fps: 2 frames = 33 ms, 4 frames = 67 ms, 6 frames = 100 ms.

### Apply to Project NET
1. **Body-only hit-stop for spikes and blocks** (client-side and cosmetic, like `ContactFeedback`).
   - On a contact, freeze the *hitter's* procedural pose for `HitStop.Spike` = lerp(2, 4, power) frames (≈33–67 ms). On
     a block, freeze both the blocker and the hitter for about 3 frames.
   - Add a Sakurai-style decaying shake: a tiny root-offset jitter that is vertical, because both players are airborne.
   - **The ball, the hitboxes and the simulation never pause**, so the netcode is untouched.
   - If the ball also should "stick", hold the *drawn* ball on the hand for 1–2 frames, then let the existing reconcile
     blend (`ReconcileTime`) catch it up. Only do this for the local hitter's predicted touch.
   - **HUMAN FEEL**: on vs. off, and the frame counts. Start at 3 frames.
2. **Camera trauma kick, local player only.**
   - Add trauma on your own spike contact (0.25 × power), on a block you make (0.3), and on a ball landing within about
     6 studs of you at spike speed (0.2).
   - Apply it as rotation only: ≤ 1.2° pitch / yaw and 0.8° roll at trauma 1, `trauma²`, noise at ~15–25 Hz, decaying
     at ~3 per second (≈0.33 s from 1 to 0).
   - Add `ClientSettings.CameraShake` (default on, can be turned off; motion-sensitive players need this).
   - **HUMAN FEEL** on every number.
3. **Scale the puff and the thump with power**, not just with the touch kind. A full spike gets a bigger, faster puff and
   a lower pitch. A tap set gets a soft one. Juice should carry information (how hard), not just decoration (Kao: medium
   beats extreme).

---

## 5. Sports-game feel: motion matching, Rocket League, Knockout City, tennis, volleyball

### Key ideas
- **Motion matching** (Simon Clavet, Ubisoft, GDC 2016) [V]: there is no state machine of clips. The system keeps
  searching long, marked-up motion-capture takes for the frame that best matches the current pose **and the intended
  future path**, then briefly blends to it.
- **FIFA 22 HyperMotion** [V]: 8.7 million frames of 11v11 capture (all 22 players in Xsens suits) and over 4,000 new
  animations. An ML model ("ML-Flow") generates stride adjustments live, so players hit the ball on the right foot at the
  right moment. The lesson for us is not the tech. It is that **stride adjustment to arrive at the ball on time** is what
  AAA spends its budget on.
- **Rocket League** (Jared Cone, GDC 2018) [V]:
  - Physics runs at a fixed **120 Hz** for determinism. Smaller steps make repeated hits more consistent.
  - Discrete collision made near-identical hits diverge, which they regretted [V].
  - Community reverse-engineering shows that every car–ball hit adds an **extra designed impulse**, "to tune the feel and
    control of the collisions" and make hits "more predictable and fun". It is J = m·|Δv|·s(|Δv|)·n, with the normal's
    vertical part scaled by 0.35, and it deliberately breaks momentum conservation [V].
  - Lesson: **predictable beats physically exact**, which matches the Dec 2 "one ball" redesign.
- **Knockout City** (Velan Studios) [V]: rollback netcode with a deterministic simulation. The **catcher's client predicts
  its own catch**. Other players don't predict, because "a wrong prediction feels so bad", and wait for the server. A
  catch shows "a little push-back from the velocity of the ball over the next few frames". No catch-window number was
  found [U].
- **Tennis**: TopSpin 2K25 added a per-shot **timing meter**. Before, the game only said early or late; now "you know
  exactly what happened" [V]. Hits are graded Good or Perfect [V]. No published window sizes were found [U].
- **Volleyball games**:
  - **Spike Volleyball** (Kylotonn) [V]: the pass is "entirely timing-based". The set is a *decision* (four buttons, one
    per attacker), not a timing test. Serve and spike are charge-to-power. The block is the hardest phase (jump timing).
    The best points get slow-motion close-ups.
  - **Spikair Volleyball** (Haikyu-inspired) [V]: swinging slightly early or late changes the ball speed without a miss.
    A slight mistime gives a weak touch, and a big one misses. After a defensive commit you wait about 1 s.
  - **Nintendo Switch Sports** [V]: in the spike, **the hitter sets the tempo**. Jumping before the ball reaches the setter
    gives a quick. For the bump, players naturally swing their arms, so detection was reworked to accept it ("the only
    way" for people to play naturally at a glance).
  - **Haikyu!! FLY HIGH**: no developer material on animation or timing was found [U]. Only player guides exist.

### Concrete numbers
- Rocket League: 120 Hz fixed physics; hit impulse normal z × 0.35 [V].
- FIFA 22: 8.7 M frames and 4,000+ animations [V].

### Apply to Project NET
1. **Receive recoil** (Knockout City push-back): add a short additive layer on a receive or dig. Arms, shoulders and
   pelvis rotate back by `k × incomingSpeed` degrees (cap about 12°). Peak at ~50 ms, spring back by ~150 ms. A dug spike
   then looks heavy, and a free ball looks soft.
2. **Approach stride adjustment**: in the last 2–3 steps before take-off, scale the shuffle and run stride so the plant
   foot lands on the take-off frame. This is the cheap Roblox cousin of what HyperMotion does. It can be done with
   distance-driven phase (§1) by solving for the stride that ends the cycle on time.
3. **Slow-motion replay of rally-ending spikes** (Spike Volleyball). The replay system already exists (T-086 / T-087), so
   this is a highlight cut at 0.3–0.5× around the kill contact. **HUMAN** design call.

---

## 6. Blending: inertialization, dead blending, springs, additive layers

### Key ideas
- **Inertialization** (David Bollo, *Gears of War 4*, GDC 2018; SIGGRAPH 2017 talk) [V]:
  - **Cut to the target immediately**, then add a correction curve that starts at the pose difference *and velocity* at
    the moment of transition and converges to zero.
  - The curve is a **quintic polynomial**. Its initial acceleration is controlled to prevent overshoot.
  - It needs one extra saved source pose to get velocity.
  - Cost: about 12 µs, against about 30 µs for a classic blend, so roughly 60 % cheaper.
- **Spring-based inertialization** (Daniel Holden, "Spring-It-On") [V]:
  - At a transition, store `offset = (src + offset) − dst` for both position and velocity.
  - Each frame, decay the offset with a critically damped "decay spring" and output `dst + offset`.
  - There is no fixed blend time; it fades exponentially and looks smooth.
  - Formulas: damping = 4·ln2 / halflife; exact critically damped update with `y = damping/2`,
    `x = e^(−y·dt)·(x + j1·dt)`, `j1 = v + x·y`.
  - Framerate-independent smoothing: `lerp(x, g, 1 − 2^(−dt/halflife))`.
- **Dead blending** (Holden) [V]: extrapolate the *source* forward with decaying velocity and cross-fade it into the
  destination with a smoothstep. A normal blend is about **0.2 s**. 1 s is "unrealistically long". The output always lies
  between the source and the destination.
- **Additive layers** (Cooper) [V]: secondary action (fatigue, facial reactions) runs as additive or partial layers, so it
  can outlive the controlled action.

### Concrete numbers
- Typical transition ≈ 0.2 s (dead blending) [V]. Gears quintic ≈ 12 µs vs. ≈ 30 µs [V].
- Spring: damping = 4 ln2 / halflife; lag ≈ halflife / ln2 [V].

### Apply to Project NET
1. **Inertialize hold-pose changes.**
   - Per character, per joint: keep the last output rotation and its angular velocity (finite difference of the last two
     outputs).
   - On a hold or one-shot change, store `offset = lastOutput * target⁻¹` (as axis-angle) and its angular velocity, then
     decay both with the decay spring at `Anim.InertialHalfLife` ≈ 0.05 s.
   - Output `offset * target`.
   - This replaces `BlendIn` / `BlendOut` for hold changes. Keep the cross-fade only where we fade *to Roblox's own walk*
     (the "none" layer), because its velocity is unknown.
   - Tests can sit in PoseMath: a pure function, offset → 0, no overshoot at the critical ratio.
   - **HUMAN FEEL**: A/B the two in Studio on stance → spike-charge → landing.
2. **Half-life everywhere.** BodyAnimator's look-at and `PoseMath.settle` are already exponential, so they are
   framerate-independent. Give every new layer, and the camera's follow and zoom smoothing, the same form, using
   `1 − 2^(−dt/halflife)` with the half-life in Config. Same feel at 30, 60 and 240 fps.
3. **Keep the layers additive.** Breathing, receive recoil, hit-stop shake and landing springs stack as additive
   rotations after the base pose and before the §8 clamp. That keeps them composable and individually switchable, as in
   Rosen's toggle demo.

---

## 7. IK and look-at layering (foot IK, two-bone IK, foot locking, look-at)

### Key ideas
- **Two-bone IK**: the law-of-cosines triangle (upper, lower, root→target), plus a pole or knee-side vector for the bend
  plane. Soft-clamp the reach a little below full extension (Holden suggests about 0.005 m of softening) so limbs never
  snap straight [V].
- **Foot locking** (Holden) [V]:
  - Detect contacts from low toe speed (0.1–0.5 m/s) and toe height (about 0.1 m), smoothed with a ~5-frame median at
    60 Hz.
  - **Lock** the foot to the contact point while the contact holds, and **unlock** when the contact ends or the solved foot
    drifts past an unlock distance.
  - Blend the lock in and out with inertialization.
- **Look-at layering** [U: common practice, no source fetched]. Distribute the turn down the spine (eyes > head > neck >
  chest), each joint with its own weight and limit, then smooth with a half-life. A head-only look-at reads as a robot.
- **Hands to a target**: the same two-bone solve on the arm (shoulder → elbow → hand), with an elbow pole. Use it for
  contact alignment (TL;DR #1).

### Concrete numbers
- Contact speed threshold 0.1–0.5 m/s, toe height ~0.1 m, 5-frame median at 60 Hz [V] (mocap-data values; ours would be
  in studs).

### Apply to Project NET
1. **Arm IK onto the drawn ball for contacts.**
   - Set: both hands converge on the ball's predicted position 80–120 ms before contact.
   - Receive: the platform (midpoint of the forearms) to the ball, with the elbows locked straight.
   - Spike: the hitting hand to the ball at contact.
   - Block: both hands toward the ball's line in the last 100 ms.
   - Blend weight: 0 → 1 with smoothstep over the window, then 1 → 0 over the follow-through (≈150 ms) through the
     inertializer.
   - Cosmetic only: the gameplay contact is unchanged. If the drawn ball and the hand are far apart (a bad read), clamp the
     reach and let it visibly miss; that is honest feedback.
2. **Foot locking for the shuffle**: hold each planted foot's world position until the swing starts, and unlock at a radius
   of ~0.6 studs. This removes skating during stance shuffles without changing the shuffle timing.
3. **Look-at chain**: spread the ball look-at over Waist 0.2 / UpperTorso-Neck 0.3 / Head 0.5, clamp each by §8 limits,
   and smooth with a half-life of about 0.06 s. On a receive, keep the eyes on the ball until contact, then on the pass
   target. Coaches teach exactly this ("watch the ball onto the platform").

---

## 8. Roblox specifics: Motor6D.Transform, IKControl, AnimationConstraint, DevForum

### Key ideas
- **`Motor6D.Transform` is the documented channel for custom animation** ("recommended ... rather than C0 and C1") [V].
  - Transform changes are batched and applied "in a parallel job after RunService.PreSimulation, immediately before
    physics steps" [V].
  - The Animator overwrites Transform "after RunService.PreAnimation and before RunService.PreSimulation" [V].
  - So writes in PreSimulation win. That is what BodyAnimator does, and it is correct.
  - The DevForum found the same thing empirically: write after the Animator, not in PreRender [V].
  - C0 writes run alongside tracks but are older practice [V].
- **IKControl** (Roblox's IK instance) [V]:
  - Properties: Type, EndEffector, ChainRoot, Target, Pole, Weight, Priority, Offset, EndEffectorOffset, SmoothTime,
    Enabled. Methods include `GetChainCount`, `GetChainLength`, `GetNodeWorldCFrame`, `GetSmoothedFinalTarget`.
  - It works on R15, R6, Rthro and skinned rigs. Parent it to the Humanoid or AnimationController.
  - Joint limits come from HingeConstraint and BallSocketConstraint placed to match the Motor6D C0 / C1 (for example, a
    wrist cone with UpperAngle 80°) [V].
  - The enum values (Transform / Position / Rotation / LookAt) and SmoothTime's default are **not** stated on the fetched
    pages [U].
- **Interaction with our writer** [U: an inference to test in Studio]. IKControl is solved inside the Animator step, so
  its result lands in the Transform that BodyAnimator reads as `base` and then overwrites at full weight. IKControl will
  therefore be **invisible on any joint we write at weight 1**. Either IK in Luau inside BodyAnimator (recommended, since
  it is deterministic, testable with lune, and replay-safe), or leave chosen joints to IKControl at weight < 1.
- **AnimationConstraint** [V]: the docs call it "the default joint type for R15 avatar rigs", with `Transform`,
  `IsKinematic`, MaxForce / MaxTorque and strength / damping properties, so it supports kinematic or force-based joints
  (ragdolls, "arm strength"). BodyAnimator already accepts either joint type, since both have `Transform`. It takes
  the parent-side frame from a Motor6D's C0 or an AnimationConstraint's Attachment0.
- **DevForum material worth reading** [V]:
  - "Procedural Animation: What it is and how to do it" (Tasama, 2020): a C0 and tween primer, R6, and a replication
    caveat (send state, not CFrames).
  - "R15 IK Foot Placement" (2017): the law-of-cosines two-bone solver, with the caveats listed in the thread.
  - "R6 / R15 IKPF" (procedural foot planting).
  - "CCDIKController" (dthecoolest, 2021): CCD IK for Motor6D with hinge and twist constraints. It resets Transform to
    stop fights with animations.
  - The IKControl beta announcement.

### Apply to Project NET
1. Keep the IK (arms and feet) **in Luau inside BodyAnimator**, written in PreSimulation. Do not mix in IKControl on joints
   we own.
2. Any new arm IK must use the same joint-frame helper as the rest of BodyAnimator (Motor6D C0 or AnimationConstraint
   Attachment0), so it works on both rig types. Test both in Studio.
3. Keep replication as it is: send pose *state* (NetPose attributes and touch broadcasts), never CFrames. The DevForum
   tutorial makes the same point.

---

## 9. Ball readability: shadow, landing markers, trails, squash

### Key ideas
- A **drop shadow straight under the ball** is the main depth cue for a 3D ball (a [U] principle, but universal in 3D ball
  games). Ours already grows and fades with height (T-030 / T-154).
- **Trails** show direction and speed at a glance and make fast spikes readable on low-FPS clients [U: common practice].
- **Hit pause and stretch** on contact signal "this ball got hit hard" (Lethal League's hit pause grows with ball speed)
  [V].
- **Landing markers** are a design choice. They make reading trivial, which conflicts with "hard to master" receives.
  SPIKED-like games and real-sim games split on this [U].

### Apply to Project NET
1. **Speed-gated trail**: a Trail on the drawn ball, enabled only above ~70 % of `Spike.MaxSpeed`, lasting ~0.12 s, and
   fading out with speed. Cosmetic and pooled. **HUMAN FEEL**.
2. **Drawn-ball squash and stretch**: on spike and serve contacts, scale the drawn ball 1.25× along its velocity and 0.9×
   across it for 2 frames, then spring back. The physics ball is untouched.
3. **Landing marker policy**: keep it in practice, and decide for real matches (on, off, or a short flash only on serves).
   **HUMAN** design call; it belongs in the GDD.

---

## 10. Input buffering, coyote time and timing windows

### Key ideas
- **Buffer** = a press shortly *before* the window counts when the window opens. **Coyote time / grace** = a press shortly
  *after* the window closed still counts.
- **Celeste** [V, from the published `Player.cs`]:
  - `JumpGraceTime = 0.1` s (coyote time).
  - Half gravity at the jump apex while jump is held and |vy| < 40 (`HalfGravThreshold`).
  - `VarJumpTime = 0.2` s.
  - Corner correction of 4 px.
  - The article lists 10 assists in all, including buffering and a 2 px wall-jump leeway [V].
- **Smash Ultimate**: a 9-frame buffer (≈150 ms; Brawl was 10). Holding an input through the end of an animation also
  buffers it [V].
- **Smash perfect shield**: 5-frame window in Ultimate (3 frames in Brawl and Smash 4) [V]. That is a *skill* window,
  deliberately tight, and it is rewarded with extra hitlag on the attacker.
- **Survey numbers** [V]: Braid caches the jump press for 0.23 s. Super Mario caches 1–2 frames. Disc Room delays
  hitbox activation by up to 50 ms (forgiveness on the *hazard* side).
- **God of War**: the buffer vs. instant cancel distinction (§2) [V]. A good buffer lets a newer press **replace** an
  older buffered one.

### Concrete numbers
| Window | Value |
|---|---|
| Celeste coyote time | 0.1 s [V] |
| Celeste apex half-gravity | while jump held and \|vy\| < 40 px/s [V] |
| Smash Ultimate buffer | 9 frames ≈ 150 ms [V] |
| Smash Ultimate perfect shield | 5 frames ≈ 83 ms [V] |
| Braid jump cache | 0.23 s [V] |
| Ours | set / spike buffer 0.1 s, receive post-release window 0.5 s, dive land buffer 0.1 s, toss land buffer 0.12 s |

### Apply to Project NET
1. Our 0.1 s buffers are in line with the genre (Celeste 0.1 s, Smash ≈ 0.15 s). **Don't widen them silently**. If the
   receive should be "hard to master", the *perfect* band inside the window is where skill lives (like the perfect
   shield), not the window size.
2. **Hold-through buffering for set and spike** (Smash Ultimate style): a key *held* through a blocking state (landing,
   recovery) fires on the first frame it becomes legal, while a release still means release. Check the overlap with the
   spike's "charge starts at take-off" rule (T-052), which already behaves like this.
3. **Timing grades** (TL;DR #9): compute `releaseTime − ballEnteredHitboxTime` (or vs. the ideal contact point) and bucket
   it into early / good / perfect / late, with "perfect" ≈ ±40–60 ms. Feed it to feedback (pitch, puff, practice toast)
   first. Only later, and only if the human wants it, feed it into the touch quality. **HUMAN** design call.

---

## Apply-to-Project-NET summary, by action

| Action | Ideas (section) |
|---|---|
| Receive | charge-scaled load (§3), platform IK to the ball (§7), recoil by incoming speed (§5), eyes on the ball (§7), timing grade (§10) |
| Set | hands IK converge 80–120 ms before contact (§7), hold the extension 2–4 frames (§2), charge-scaled load (§3) |
| Spike | release → swing on frame 1 (§3), body hit-stop 2–4 frames (§4), camera kick (§4), trail + ball stretch (§9), readable remote cocking (§2), approach stride fit (§5) |
| Block | shared 3-frame body freeze + vertical shake (§4), hands toward the ball line (§7), camera kick for the blocker (§4) |
| Dive | recoil on the dig (§5), inertialized exits into Ready (§6), lock-outs never longer than the gameplay's (§2) |
| Idle / locomotion | distance-driven shuffle phase (§1), foot locking (§7), pelvis / torso springs (§1), look-at chain (§7) |
| Camera | trauma², rotation only, local only, toggle (§4); half-life follow (§6) |
| VFX / SFX | puff and thump scaled by power (§4), trail (§9), hit-stop shake (§4) |

---

## Sources

Verification key: **[V]** fetched and read; **[V-page]** page or video exists, but details are partly from memory;
**[U]** not confirmed.

**Procedural animation**
- [V] D. Rosen, *Animation Bootcamp: An Indie Approach to Procedural Animation*, GDC 2014. GDC Vault:
  https://gdcvault.com/play/1020049/Animation-Bootcamp-An-Indie-Approach (also https://www.gdcvault.com/play/1020583);
  video: https://www.youtube.com/watch?v=LNidsMesxSE
- [V] Unity Discussions thread on the talk ("13 keyframes"):
  https://discussions.unity.com/t/an-indie-approach-to-procedural-animation-gdc-video-talk/538228
- [V] techarthub, "First, Do No Harm to the Gameplay": https://techarthub.com/first-do-no-harm-to-the-gameplay/
- [V] Game Anim post on the talk: https://www.gameanim.com/2018/03/04/indie-approach-procedural-animation/
- [V] Unreal forum, pass / reach poses switched by distance: https://forums.unrealengine.com/t/how-to-blend-between-poses/244505
- [V] Game Developer, "Animating Rain World and its many squishy, stretchy creatures" (GDC 2016 Animation Bootcamp,
  Jakobsson & Therrien): https://gamedeveloper.com/art/video-animating-i-rain-world-i-and-its-many-squishy-stretchy-creatures
- [V] Unity blog, "Exploring procedural design in Rain World: The Watcher":
  https://unity.com/blog/exploring-procedural-design-rain-world
- [V] Game Developer, "Crafting the complex, chaotic ecosystem of Rain World":
  https://gamedeveloper.com/design/crafting-the-complex-chaotic-ecosystem-of-i-rain-world-i-

**Principles, responsiveness, cancels**
- [V] J. Cooper, "The 12 principles of animation in video games" (from *Game Anim*):
  https://www.gamedeveloper.com/production/the-12-principles-of-animation-in-video-games
- [V] "Combat Canceled: God of War & Action Game Design":
  https://www.gamedeveloper.com/game-platforms/combat-canceled-i-god-of-war-i-action-game-design
- [V] Inven Global, Overwatch first-person animation (GDC 2017):
  https://www.invenglobal.com/articles/1187/how-overwatchs-first-person-animation-breathed-life-into-heroes ; GDC Vault
  https://gdcvault.com/play/1024319/Animation-Bootcamp-The-First-Person
- [V] S. Swink, "Game Feel: The Secret Ingredient": https://www.gamedeveloper.com/design/game-feel-the-secret-ingredient ;
  book: https://shop.elsevier.com/books/game-feel/swink/9780123743282
- [V] Wikipedia, "Game feel": https://en.wikipedia.org/wiki/Game_feel
- [V] S. Morris, PocketGamer.biz (human processor timings):
  https://www.pocketgamer.biz/best-of-british-stephen-morris-considers-the-split-second-timings-needed-for-intuitive-controls
- [V] K. Sturino, game feel notes: https://kirsturino.github.io/home/blog/gamefeel1.html

**Juice, hit-stop, camera**
- [V] Jonasson & Purho, *Juice It or Lose It*, GDC Europe 2012: https://gdcvault.com/play/1016487/Juice-It-or-Lose
  (technique list [V-page])
- [V] Game Developer on Nijman's *The Art of Screenshake*:
  https://gamedeveloper.com/design/vlambeer-co-founder-shares-advice-on-building-better-action-games
- [V] Recreation and effect list:
  https://dkliao.itch.io/the-art-of-screenshake-recreation/devlog/451576/quick-breakdown-of-all-the-effects
- [V] Source Gaming, translation of Sakurai's Famitsu column on hitstop:
  https://sourcegaming.info/2015/11/11/thoughts-on-hitstop-sakurais-famitsu-column-vol-490-1/
- [V] Nintendo Wire on Sakurai's hit-stop video (the 8 techniques):
  https://nintendowire.com/news/2022/12/12/this-week-in-sakurai-12-5-12-11-fine-tuning-hit-stop-and-cheating-the-system/
- [V] SmashWiki, Hitlag: https://www.ssbwiki.com/Hitlag ; Buffer: https://www.ssbwiki.com/Buffer ; Perfect shield:
  https://www.ssbwiki.com/Perfect_shield
- [V] Lin, Duan, Wen, Cai, "What Features Influence Impact Feel?" (2022): https://arxiv.org/pdf/2208.06155
- [V] Pichlmair & Johansen, "Designing Game Feel. A Survey" (cites Kao's juiciness study): https://arxiv.org/pdf/2011.09201
- [V] Game Developer, Lethal League Blaze interview (hit pause grows with ball speed):
  https://gamedeveloper.com/design/developing-the-stylish-indie-hit-fighting-game-i-lethal-league-blaze-i-
- [V-page] S. Eiserloh, *Math for Game Programmers: Juicing Your Cameras With Math*, GDC 2016:
  https://gdcvault.com/play/1023146/Math-for-Game-Programmers-Juicing ; summary
  https://gamedeveloper.com/programming/video-sprucing-up-cameras-with-math
- [V] Bevy 2D screen-shake example (implements Eiserloh's trauma model, with constants):
  https://bevy.org/examples/camera/2d-screen-shake/

**Sports games**
- [V] S. Clavet, *Motion Matching and The Road to Next-Gen Animation*, GDC 2016:
  https://www.gdcvault.com/play/1022985/Motion-Matching-and-The-Road
- [V] 80.lv, FIFA 22 HyperMotion / ML-Flow: https://80.lv/articles/ea-uses-machine-learning-for-animations-in-fifa-22
- [V] Game Developer, Rocket League physics talk (J. Cone, GDC 2018):
  https://gamedeveloper.com/design/video-the-rocket-science-behind-i-rocket-league-s-i-physics ; GDC Vault
  https://www.gdcvault.com/play/1024972/ ; talk summary https://glasp.co/youtube/ueEmiDM94IE
- [V] S. Mish, Rocket League ball simulation, part 3 (the designed hit impulse):
  https://www.smish.dev/rocket_league/ball_simulation_3/
- [V] Velan Studios, "Catch This: The Magic Behind Knockout City's Satisfying Gameplay":
  https://medium.com/velan-studios/catch-this-the-magic-behind-knockout-citys-satisfying-gameplay-9b3965717f7d
- [V] Game Informer, TopSpin 2K25 preview (timing meter):
  https://www.gameinformer.com/preview/2024/03/12/stepping-back-onto-the-court ; SI review
  https://videogames.si.com/reviews/topspin-2k25-review
- [V] Operation Sports, Spike Volleyball interview: https://www.operationsports.com/spike-volleyball-interview
- [V] GameSpot, Spikair Volleyball:
  https://www.gamespot.com/articles/spikair-volleyball-is-a-great-haikyu-inspired-volleyball-game-for-steam-deck/1100-6506690/
- [V] Nintendo, Ask the Developer Vol. 5 (Switch Sports volleyball bump): https://www.nintendo.com/sg/interview/as8s/02.html ;
  GameSpot on Switch Sports volleyball tempo:
  https://gamespot.com/articles/everyone-is-playing-switch-sports-volleyball-wrong-and-i-hate-it/1100-6503080/
- [U] Haikyu!! FLY HIGH: no developer material on animation or timing found; only player guides, e.g.
  https://roonby.com/2025/08/01/haikyuu-fly-high-beginner-guide-tips-tricks/

**Blending, springs, IK**
- [V] D. Bollo, *Inertialization: High-Performance Animation Transitions in Gears of War*, GDC 2018:
  https://gdcvault.com/play/1025165/Inertialization-High-Performance-Animation-Transitions ; SIGGRAPH 2017 talk PDF:
  https://history.siggraph.org/wp-content/uploads/2022/09/2017-Talks-Bollo_High-Performance-Animation-in-Gears-of-War-4.pdf
- [V] D. Holden, "Spring-It-On: The Game Developer's Spring-Roll-Call": https://theorangeduck.com/page/spring-roll-call
- [V] D. Holden, "Dead Blending": https://theorangeduck.com/page/dead-blending
- [V] D. Holden, "Inverse Kinematics and Foot Locking": https://theorangeduck.com/page/inverse-kinematics-foot-locking
- [V-page] D. Holden, "Inertial Easing" and "Perfect Tracking with Springs":
  https://theorangeduck.com/page/inertial-easing , https://theorangeduck.com/page/perfect-tracking-springs

**Input forgiveness**
- [V] M. Thorson, "Celeste & Forgiveness": https://maddymakesgames.com/articles/celeste_and_forgiveness/
- [V] Celeste `Player.cs` (constants quoted above): https://github.com/NoelFB/Celeste (file
  `Source/Player/Player.cs`). The jump-buffer length lives in the unpublished input code [U].

**Roblox**
- [V] Motor6D API (Transform timing): https://create.roblox.com/docs/reference/engine/classes/Motor6D
- [V] IKControl API: https://create.roblox.com/docs/reference/engine/classes/IKControl ; IK guide:
  https://create.roblox.com/docs/animation/inverse-kinematics
- [V] AnimationConstraint API: https://create.roblox.com/docs/reference/engine/classes/AnimationConstraint
- [V] DevForum, IKControl beta announcement:
  https://devforum.roblox.com/t/inverse-kinematics-control-instance-for-animation-is-now-in-beta/1999010
- [V] DevForum, "Procedural Animation: What it is and how to do it":
  https://devforum.roblox.com/t/procedural-animation-what-it-is-and-how-to-do-it/564782
- [V] DevForum, "R15 IK Foot Placement": https://devforum.roblox.com/t/r15-ik-foot-placement/68675
- [V] DevForum, "CCDIKController": https://devforum.roblox.com/t/ccdikcontroller-alternate-inverse-kinematics-method-for-motor6d-rigs/968275
- [V] DevForum, "How to use Motor6D.Transform while also having an Animator?":
  https://devforum.roblox.com/t/how-to-use-motor6dtransform-while-also-having-an-animator/2699297
- [V-page] DevForum, R6 / R15 IKPF foot-planting threads:
  https://devforum.roblox.com/t/r6-ikpf-inverse-kinematics-procedural-footplanting/1472311 ,
  https://devforum.roblox.com/t/r15-ik-procedural-footplanting/706574
