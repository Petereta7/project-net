# Ball physics research brief (Architect, Dec 3 2026)

Requested by the human on Dec 2 at 10:10 PM PST: "do extensive research on ball physics and how to create them properly on
Roblox". Context: T-153 (a light receive should be lower), the self-pass clip, and the tap-set clip.

**Status: adopted 10:20 PM PST Dec 2.** The human said "do what you think is best". Q1 yes, Q3 yes, Q2 calibrate to the clip
(TimeScale ≈ 0.85). GDD 3.1b was rewritten and T-155 released to lane C after T-153.

---

## 1. Summary

1. **Networking needs no rewrite.** We use a server-owned analytic path with a server-time stamp, the toucher's client predicts
   its own touch, and the client blends to the server path over 0.1 s, with lag-compensated touch checks. This is the pattern
   that Roblox sports developers and the shipped netcode games settle on (sections 3 and 4). Moving the ball to Roblox physics or
   network ownership would be a step back.
2. **The feel model is what makes the ball hard to read.** Three causes:
   - The ball's **gravity and drag change with whoever touched it last**: gravity ×0.82 after a set and ×1.45 after a spike,
     drag from 0.12 to 0.65. A real ball has one gravity. A spike dives because of **topspin**. Fast balls have **less** drag
     per unit of speed, not more (the drag crisis, section 2).
   - **"Power" means two different things.** A receive aims at a target with a fixed apex (`ArcHeight` 16), and charge changes
     only the distance. Sets and spikes launch along the look at a speed set by charge. Turning power down therefore lowers a
     set but not a receive (the human's T-153 report).
   - The editor shows per-touch Arc and Power, but no single "ball" the player could learn.
3. **Proposal, "one ball":**
   - One gravity and one air drag for every touch.
   - A touch only sets the launch: an aim direction, plus a speed from charge. Less power therefore always means lower **and**
     shorter, for every touch kind.
   - Spikes, jump serves and blocks also get a **Spin** value: an extra constant downward pull while that path lasts. This is
     the honest form of today's GravityScale, and sets, receives and digs get 0.
   - It all stays closed-form, so landing prediction, the bots and lag compensation are unchanged.
4. **The tap-set clip measures** about 1.3 body heights of rise above the contact, and the ball returns to the hands in about
   0.95 s. Our tap today rises 3.0 studs (0.6 body heights) and returns in about 0.87 s. Matching the clip's height **and** time
   needs a ball about 15% slower than the original, not 30% (0.85 vs our 0.7, ±0.08 because of camera perspective). The human
   can test this himself with the editor's global Ball speed slider (section 5).

---

## 2. Real volleyball (anchors for feel, not numbers to copy: our court is anime-scaled)

| Quantity | Value | Source |
|---|---|---|
| Ball mass / diameter / pressure | 0.269 kg, 0.20 m (≈ 21 cm across the panels), 0.3 kgf/cm² | MDPI Appl. Sci. 2020 (Mikasa / Molten match balls) |
| Drag crisis (Cd falls to ≈ 0.13–0.17) | ≈ 15–21 m/s, depending on ball and panel orientation | same |
| Float serve speed | ≈ 14–22 m/s, inside the drag crisis, which is why it wobbles | same; Wikipedia "Float serve" |
| Spike speed | up to ≈ 28 m/s (100 km/h); NCAA women's kills 40–60 mph (18–27 m/s) | MDPI; Creighton physics |
| Topspin effect | about 0.1 s off a 9 m jump-serve flight; the ball dives | real-world-physics-problems.com |

What this means for us:
- **Slow balls (sets, passes) hang because they are slow, not because they feel less gravity.** At set speeds, drag is small
  next to gravity.
- **Hard spikes dive because of topspin**: a Magnus force pushes down. With high Cd below the crisis and low Cd above it, a
  fast spike keeps its speed better than a slow pass would.
- **Float serves move unpredictably** because the flow around the ball switches near the drag crisis. If we ever add a float
  serve, it needs a small **seeded** (deterministic) sideways wobble, never real randomness.
- Rough terminal velocities (my calculation, Cd assumed): Cd 0.45 → ≈ 18 m/s; Cd 0.15 → ≈ 30 m/s. Drag is significant on
  serves and spikes and minor on sets. That matches today's ordering (Set 0.12 < Receive 0.22 < Spike 0.65). Only the gravity
  scaling is unphysical.

---

## 3. How Roblox developers build sports balls (DevForum survey)

| Approach | Verdict in the threads | Us |
|---|---|---|
| Roblox physics with the ball's network owner set to the hitter | Smoothest for the hitter, but exploitable; others see it differently; owner switches hitch | Rejected (ARCHITECTURE §3) ✔ |
| Server-owned Roblox physics, clients send touch input | Fair, but every touch waits a round trip; visible delay on blocks and bumps (the "Visible delay in volleyball system" thread was never solved) | Not used ✔ |
| Custom kinematic ball: server sends launch parameters plus a `GetServerTimeNow()` stamp, every client evaluates the same path | "Most accurate for projectile-like motion"; needs prediction for the toucher | **This is us** (Trajectory + BallSim) ✔ |
| Toucher predicts locally, then reconciles to the server with a short blend; a forced resync if the gap is too big | Recommended in every thread that solved the hitch | ReconcileTime 0.1 s, PredictionTimeout 1 s ✔ |
| Raycast or shapecast from the old position to the new one each step, for collisions | Needed when the ball is stepped numerically | We solve the net, tape, antenna and floor analytically (exact); touches use hitbox math ✔ |
| Bezier or tweened paths | Fine for visuals, bad for redirects and interrupts | Not used ✔ |

Platform notes (Roblox, 2026):
- **`RunService:BindToSimulation(cb, Enum.StepFrequency.Hz60)`** runs at a fixed, identical rate on the server and clients.
  **`Workspace.UseFixedSimulation`** moves Humanoid, animation and ControllerManager updates to that fixed rate. It is opt-in
  today, becomes opt-out later (no date yet), and will eventually be on everywhere. Forum reports after enabling it:
  - an FPS drop (240 → 110 in one report);
  - Motor6D writes inside the callback erroring;
  - animation looking choppy on high-refresh screens.

  **Our ball does not need it** (analytic). Our **character pose and Motor6D code might break when it becomes the default**,
  so it is worth one test before Roblox flips it (task below).
  - **Update (Architect, 11:10 PM PST Dec 2):** the Workspace docs tag it **Not Scriptable**: only the Properties window can set it,
    never a script. An open engine bug (Oct 2026) says that with the Avatar Joint Upgrade on, `AnimationConstraint.Transform` written
    in `PreSimulation` is **ignored** when it is on. BodyAnimator writes exactly there, so the risk is "our poses vanish", not just
    "choppy". Roblox's AJU note recommends writing procedural `Transform` offsets in `BindToSimulation`.
- **Avatar Joint Upgrade (AJU)** is **mandatory from Feb 18 2027** (`StarterPlayer.AvatarJointUpgrade` is removed). Engine-made R15
  rigs get `AnimationConstraint` joints instead of `Motor6D`. All our rigs are engine-made, and BodyAnimator already animates both
  joint classes, so nothing to change for AJU alone.
- **Server Authority** (client beta: prediction with rollback and resim for characters) has no server-side rewind for hit
  checks yet. Our lag-compensated touch check still has to stay ours.
- **Shapecasts** (`Spherecast` / `Blockcast`) miss shapes that already overlap at the start, and are limited to 1024 studs. Not
  needed for an analytic ball.
- **`UnreliableRemoteEvent`** is unordered and unreliable. It is good for a high-rate cosmetic stream, never for trajectories.
  We send trajectories on reliable remotes ✔.

---

## 4. Lessons from shipped netcode games

- **Rocket League (GDC 2018):** fixed 120 Hz physics so collisions are consistent; determinism makes replays and online sync
  possible. *For us:* our closed-form paths are deterministic for free. Keep it that way: no per-frame integration of the live
  ball, and no `math.random` in a path. R-177 already showed that even libm differs between operating systems, which is why the
  sim pins per-OS hashes.
- **Knockout City:** predict **your own** catch or throw (it is almost always right, and it hides your ping). For **other
  players'** actions, wait for the server, because a wrong prediction that is undone feels worse than a short delay.
  Small corrections are fine, big ones are not. *For us:* this is exactly the R-072 / BallTimebase policy (remote touches drawn
  up to 0.25 s behind) ✔.
- **Designer-friendly arcs (GDQuest, platformer practice):** designers think in **height** and **time to apex**, not in
  velocity and gravity. g = 2h / t² and v₀ = 2h / t. *For us:* the editor should show **apex height (in body heights)** and
  **hang time** for a tap and a full-power touch, next to the raw speeds (task below).

---

## 5. Clip measurements (frames in `docs/research/clips/`)

Measured relative to the character's body height, because SPIKED's camera is perspective and the pitch moves. Expect ±20%.
Our body height is `Config.CharacterHeight` 5.089 studs.

| Clip | Touch | Rise above contact | Contact → apex | Contact → back at the hands |
|---|---|---|---|---|
| Tap set (`tapset-10fps.jpg`, 15.4–16.8 s) | lightest set, straight up | ≈ 1.2–1.4 bodies ≈ **6.5 studs** | ≈ 0.45–0.5 s | ≈ **0.95 s** |
| Self-pass (`selfpass-sheet.jpg`) | lightest receive | ≈ 6.4 studs (T-153) | — | — |
| Both clips | harder touches | well above the top of the screen | — | — |

**Ours today** (Set.MinSpeed 20, Set gravity 80 × 0.82 × 0.7² = 32.1 studs/s², Ball.TimeScale 0.7): a tap rises **3.0 studs**,
reaches the apex in 0.44 s and returns in ≈ 0.87 s.

- **Height:** our tap is about half the clip's.
- **Time:** close to the clip.

The gravity implied by the clip is 2h / t² ≈ **58 studs/s²** (range 49–70). Matching both height and time on one gravity:

| Option | Ball gravity seen in play | Tap launch speed for 6.5 studs | Tap round trip |
|---|---|---|---|
| Today's Set gravity (32.1) | 32.1 | 20.4 | 1.27 s (floaty) |
| One ball, TimeScale 0.7 (39.2) | 39.2 | 22.6 | 1.15 s |
| **One ball, TimeScale ≈ 0.85** (80 × 0.85² = 57.8) | 57.8 | 27.4 | **0.95 s = clip** |

In plain words: the clip moves like a ball about **15% slower than our original**, and we are at 30% slower. The human asked for
30% (T-140), so this is his call (Q2). He can test it in the editor now: global Ball speed 0.85, then Set → Power 0.

Correction to my message at 10:04 PM: **a player's set already gets lower and shorter with power.** Its launch speed is
lerp(MinSpeed, MaxSpeed, charge) along the look (T-096). Only the **bots'** sets come from tempo tables. The tap just starts too
low compared with the clip.

---

## 6. Questions for the human (each has a recommendation)

- **Q1 — One ball?** Every touch uses the same gravity and drag. A spike or jump serve dives through **Spin** (extra pull down).
  Sets, receives and digs have Spin 0. **Recommend: yes.** It is what makes the ball learnable, and it is what you described
  ("same speed for all touches, they just use different power").
- **Q2 — Global ball speed:** keep 0.7 (30% slower, floatier than the clip), or move to ≈ 0.85 (matches the tap clip)?
  **Recommend:** try 0.85 in the editor first; it is one slider.
- **Q3 — Tap height:** should the lightest set rise ≈ 1.3 body heights (≈ 6.5 studs, as in the clip) instead of 3.0?
  **Recommend: yes.** A tap that rises less than your own head is hard to play.

---

## 7. Proposed work (T-155 is on hold until Q1–Q3 are answered; T-156 can start now)

- **T-155 — One-ball model (C, after T-153):**
  - `BallFeel` per-touch GravityScale becomes `Spin` (extra g, default 0).
  - Spike, Serve (jump) and Block keep their dive as Spin = old GravityScale − 1, so the paths stay identical at first.
  - Set, Receive, Dig, Feint and Toss go to 1.0. This is a behaviour change, so it needs rows and a new hash.
  - Drag becomes one `Ball.Drag`. Per-touch drag stays only as an override if the rows show spikes need it.
  - Receive launch = fixed elevation from the pitch table, yaw toward the target, and speed from charge (T-153's result as a
    special case).
  - Tap and full calibrated from §5 once Q2 and Q3 are answered.
  - The bots re-baseline.
- **T-156 — Editor clarity (A, offline part first):** every touch panel shows, for a **tap** and a **full** touch:
  - apex above contact in studs **and body heights**;
  - time to apex;
  - hang time back to contact height;
  - distance.

  The Ball section shows the global gravity, drag and speed as "the ball". Readouts only, no behaviour change.
- **T-157 — UseFixedSimulation probe (A, low priority, Studio):** in a scratch copy of the test place (never published):
  - set `Workspace.UseFixedSimulation = Enabled`;
  - run the PerfProbe scene and a pose / animation check (Motor6D writes, BodyAnimator);
  - report breakages before Roblox makes it the default.

## Sources
- [Trying to recreate volleyball game physics (DevForum)](https://devforum.roblox.com/t/trying-to-recreate-volleyball-game-physics/4680793)
- [Visible delay in volleyball system (DevForum)](https://devforum.roblox.com/t/visible-delay-in-volleyball-system/3273644)
- [How to achieve this smooth ball physics? (DevForum)](https://devforum.roblox.com/t/how-to-achieve-this-smooth-ball-physics/4526891)
- [Are custom physics the best way to go for a sports game (DevForum)](https://devforum.roblox.com/t/are-custom-physics-the-best-way-to-go-for-a-sports-game/3276760)
- [How to replicate a ball's physics on each client (DevForum)](https://devforum.roblox.com/t/how-to-replicate-a-balls-physics-on-each-client/3442625)
- [Best way to achieve smooth ball physics? (DevForum)](https://devforum.roblox.com/t/best-way-to-achieve-smooth-ball-physics/3383640)
- [Client prediction + server verification for physics projectiles (DevForum)](https://devforum.roblox.com/t/approach-to-zero-latency-feedback-for-physics-heavy-projectiles-client-prediction-server-verification/4844029)
- [Full Release: BindToSimulation & UseFixedSimulation (DevForum)](https://devforum.roblox.com/t/full-release-bindtosimulation-rolling-out-usefixedsimulation/4605516)
- [Workspace.UseFixedSimulation (Roblox docs)](https://create.roblox.com/docs/reference/engine/classes/Workspace#UseFixedSimulation)
- [AnimationConstraint.Transform ignored with UseFixedSimulation (DevForum engine bug)](https://devforum.roblox.com/t/avatar-joint-upgrade-setting-animationconstrainttransform-does-not-work-if-workspaceusefixedsimulation-is-true/4922352)
- [[Action Required] Avatar Joint Upgrade on February 18 (DevForum)](https://devforum.roblox.com/t/action-required-avatar-joint-upgrade-on-february-18/5011479)
- [Server Authority tech deep dive (DevForum)](https://devforum.roblox.com/t/server-authority-tech-deep-dive-engineering-insights/4624565)
- [Introducing Shapecasts (DevForum)](https://devforum.roblox.com/t/introducing-shapecasts/2320655/1)
- [UnreliableRemoteEvent (Roblox docs)](https://create.roblox.com/docs/reference/engine/classes/UnreliableRemoteEvent)
- [Aerodynamics of volleyballs, Applied Sciences 2020 (MDPI)](https://www.mdpi.com/2076-3417/10/9/3256)
- [Float serve (Wikipedia)](https://en.wikipedia.org/wiki/Float_serve)
- [Physics of volleyball](https://www.real-world-physics-problems.com/physics-of-volleyball.html)
- [The physics of the volleyball kill (Creighton)](https://www.creighton.edu/news/physics-volleyball-kill)
- [How Rocket League keeps physics consistent (GDC 2018 talk notes)](https://glasp.co/youtube/ueEmiDM94IE)
- [Knockout City: the magic behind catching (Velan Studios)](https://medium.com/velan-studios/catch-this-the-magic-behind-knockout-citys-satisfying-gameplay-9b3965717f7d)
- [Kinematic jump formulas (GDQuest)](https://www.gdquest.com/library/kinematic_jump_formulas)
