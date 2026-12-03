# Project NET: ball physics system, full breakdown (state at Dec 2 2026, 10:30 PM PST)

Project NET is a Roblox volleyball game that copies the mechanics of the Roblox game SPIKED: characters charge jumps, receives,
sets and spikes, with an anime-style scale. It is written in Luau, synced with Rojo and tested headless with Lune.
**The ball does not use Roblox's physics engine at all.** It is a custom, closed-form (analytic) simulation that the server owns.

All numbers are in studs and seconds. The character is 5.089 studs tall. The court is 122 × 61 studs, the net top is at 10.4
studs and the floor is at Y = 0.

---

## 1. Core model: the ball is a sequence of analytic trajectories

The ball's state is one `Trajectory` at a time:

```
Trajectory { p0: Vector3, v0: Vector3, t0: number (server time), gravity: number, drag: number, curves: {Curve}? }
```

- **Motion between touches is closed form, never stepped frame by frame.**
  - With no drag: `p(t) = p0 + v0·dt + (0, −g·dt²/2, 0)`, where `dt = t − t0`.
  - With linear air drag k: `v(dt) = vt + (v0 − vt)·e^(−k·dt)` and `p(dt) = p0 + vt·dt + (v0 − vt)·(1 − e^(−k·dt))/k`, where
    `vt = (0, −g/k, 0)` is the terminal velocity.
  - Curves are optional sideways sine offsets (amplitude Y = 0). They exist in the code but **no touch uses them** today.
- **Why closed form:**
  - Any machine can evaluate the ball at any time exactly.
  - The landing time and spot, net crossing, apex and "time at height Y" are solved directly. Apex and net crossing are closed
    form; height and landing with drag use bisection to 1e-7 s.
  - It is frame-rate independent and deterministic, so the server, clients, bots and offline sims all agree.
- **Time** is `workspace:GetServerTimeNow()`. Every trajectory carries its server start time `t0`.

### Collision planning (`BallSim.plan`, once per trajectory, analytic)

| Event | Rule | What happens |
|---|---|---|
| Floor | ball centre reaches Y = radius | lands; in/out judged at the landing X/Z; the rally ends `Net.LandingGrace` = 0.15 s later, so a late lag-compensated touch can still save it |
| Net plane (X = 0), \|z\| beyond the antennas | antenna fault | fault |
| Net plane, below the net top | net hit | X velocity reflected × `NetDamping` 0.3 |
| Net plane, within one radius above the net top | tape graze | ball continues over, slowed × `TapeDamping` 0.55 |
| Net plane, above that | clean crossing | none |

- There is **no shapecasting and no `.Touched`**.
- After the rally the dead ball bounces cosmetically: restitution 0.55, friction 0.82, then rolls at 12 studs/s².

### The ball itself

- Diameter **1.875 studs** (made 25% bigger on request). Every hitbox adds the ball radius.
- Gravity `Ball.Gravity` = **80 studs/s²** at speed 1.
- **Global speed `Ball.TimeScale` = 0.7** (the human asked for "30% slower"). Every launch speed is × s, gravity × s² and drag
  × s, and the flight-time constants are divided by s. Paths keep the same **shape**; every flight takes 1/s as long.
  Characters are not scaled.

---

## 2. Per-touch "feel" (the part that is being redesigned)

Today **each touch kind gives the ball its own gravity scale and drag** (`Config.BallFeel`, design doc GDD 3.1b, "spikes dive,
sets float, receives are soft"). Effective values in play, at TimeScale 0.7:

| Last touch | GravityScale | Effective g (studs/s²) | Drag k (config) | Effective k (1/s) |
|---|---|---|---|---|
| Set | 0.82 | 32.1 | 0.12 | 0.084 |
| Dive (dig pop) | 0.90 | 35.3 | 0.20 | 0.14 |
| Receive (bump) | 0.95 | 37.2 | 0.22 | 0.154 |
| Serve | 1.05 | 41.2 | 0.20 | 0.14 |
| Feint (tip) | 1.15 | 45.1 | 0.30 | 0.21 |
| Block | 1.35 | 52.9 | 0.35 | 0.245 |
| Spike | 1.45 | 56.8 | 0.65 | 0.455 |
| Serve toss | 1.00 | 39.2 | 0 | 0 |

---

## 3. How each touch builds its launch (`TouchMath`, pure functions shared by server, client and bots)

**Charge** (0..1, from holding the button) and **power** are separate. Power = stamina multiplier (1, or 0.7 when exhausted)
× "Zone" multiplier (a buff), so it is **1 for a normal touch** and never includes charge. A tap (charge 0) gets the touch's
MinSpeed or minimum distance, never 0. The **camera pitch** usually picks short vs long.

### Receive / bump (target-based)

- **Charge:** hold LMB in bump stance; 0 → 1 over 0.35 s.
- **Direction:** the character's facing yaw, rotated by a random angular error of up to 22° × (1 − charge).
- **Distance to the floor:** `lerp(ShortDistance 16.3, LongDistance 52.9, 1 − |cameraPitch|/90)` × `lerp(0.4, 1, charge)` ×
  power. A level camera gives a long pass; looking up or down gives a short one.
- **Height:** the apex is fixed at `ArcHeight` = **16 studs above contact** (≈ 3.1 body heights), **whatever the charge**.
- **Solve:** a vertical speed that reaches that apex (with drag), then a horizontal speed that lands at the target in the same
  flight time.
- **Known issue:** a light receive is shorter but **just as high** as a full one.
  - The human says "power dictates distance and height".
  - In progress (T-153): the apex becomes `16 × lerp(0.4, 1, charge)` with a floor of about 2 studs.

### Set (speed-based)

- **Charge:** hold F (forward) or R (backward); 0 → 1 over 0.35 s.
- **Launch:** along the **full 3D camera look** (R mirrors the horizontal part) at speed `lerp(MinSpeed 20, MaxSpeed 56,
  charge)` × power, then × TimeScale.
- **Result:** less power means lower and shorter, but the lightest tap rises only **3.0 studs** (≈ 0.6 body heights) straight
  up.
- **Bots** plan a set by tempo (quick 0.45 s, medium 0.8 s, high 1.05 s, to a hittable point above the net), then **convert it
  into a charge and look** (`TouchMath.setChargeFor`) and call the same `buildSet` as players. Same launch rules, perfect aim
  (the "perfect bots" design: no handicaps, visible state only).
- **Hitbox:** a box from the waist to just above the head.

### Spike (speed-based, mid-air only)

- **Charge:** hold LMB in the air; 0 → 1 over 0.4 s.
- **Launch:** along the full 3D camera aim at `lerp(MinSpeed 60, MaxSpeed 140, charge)` × power (× 0.7 TimeScale → 42–98
  studs/s), with Spike gravity and drag (section 2).
- **Hitbox:** a 5-stud-radius sphere around the raised hitting hand. The ball centre is tested along a swept segment, so a fast
  ball can't tunnel through.
- **Feint (tip):** RMB during the charge. It lands 12.2 studs past the net, using the shortest flight that clears the net top
  + 3 studs (or the blockers' hands + 1.5), at a horizontal speed of at most 22 studs/s.

### Serve

- **Toss:** a floater toss rises 4 studs; a jump-serve toss peaks at world Y 18, 8 studs ahead.
- **Hit:** an LMB hit sphere at the hand.
- **Target:** depth past the net from camera pitch × power (8.1 → 52.9 studs), yaw within 30°, kept inside the sidelines.
- **Flight:** solved so it crosses the net plane at least 2 studs above the tape, with a shortest floater flight of 1.0 s / s.

### Block

- **Active:** RMB held in the air within 4 studs of the net.
- **Hitbox:** a box above the head (5.8 × 6.8 × 1.2).
- **Deflection:** the ball leaves 30° downward along the blocker's facing at |v_in| × 0.6 × power.
- **Wipe:** a spike that catches only the top 1 stud of the block box deflects onward (carry 0.8, lift 0.25).

### Dive / dig

- **Hitbox:** a floor-hugging box along the dive.
- **Pop:** the ball pops to an absolute apex of 22 studs toward the diver's own mid-court (20.3 studs from the net).

### Jump (for scale)

- Standing tap jump 7, full 13; running tap 9, full 14.8 studs of apex.
- About 0.49 s of "float" near the apex at 50% gravity.

---

## 4. Networking and authority

- **The server is authoritative.** Each accepted touch builds a new Trajectory, which the server broadcasts on a reliable
  RemoteEvent. Every client evaluates it locally each frame (`BallRenderer`, a local anchored non-colliding part, positioned
  from the trajectory in `BindToRenderStep`). Ball positions are **never** streamed.
- **Touch flow:**
  1. The client checks locally that the ball is in its hitbox.
  2. It plays the animation and **predicts** the new path immediately, from the same pure builder.
  3. It sends the touch request (with its clientTime, root and aim).
  4. The server **rewinds**: it evaluates the ball at the client's touch time (clamped to `MaxRewind` 0.25 s) and checks the
     hitbox against its own history of character root positions (1 s kept; ±1 stud tolerance; the client's own root stream
     at 60 Hz, plausibility-checked).
  5. On acceptance, the new path starts at the **rewound contact point and time**, so it matches the prediction.
  6. The hitter's drawn ball blends from its prediction to the server path over `ReconcileTime` 0.1 s (smoothstep). With no
     answer within 1 s, it blends back.
- **Other players' touches:** the ball is drawn up to 0.25 s behind real time, so it turns where the hit visibly happened
  instead of jumping. The delay catches up only while the ball is far from the local player (`BallTimebase`).
- **Not used, on purpose:** Roblox physics, network ownership, `UnreliableRemoteEvent` for the ball path, shapecasts.
- **Bots** use the same builders and the same visible-state rules, at 60 Hz Heartbeat on the server.

---

## 5. Tools

- **Ball Physics editor (owner-only, in game):**
  - drag the ball's apex or landing handles to edit a touch;
  - per-touch Power and Arc bars;
  - one global Ball speed;
  - a Look height setting;
  - Reset and Export.

  Every value lives in `Config.luau`, and the live-tunable ones are in `TuneList` and synced with `TuneService` / `TuneSync`.
- **A headless match sim** (Lune) hashes the result of seeded bot matches. Any physics change gives a new "default hash", and
  the bots are re-checked against a phase standard.

---

## 6. Agreed changes not yet built (T-155, after T-153)

Based on research into Roblox sports-ball netcode, real volleyball aerodynamics and SPIKED clip measurements:

1. **One ball.** The same gravity and one air drag (`Ball.Drag` ≈ 0.2) for every touch. A dive comes from a per-touch **Spin**
   (extra downward pull: Spike 0.45, Block 0.35, Feint 0.15, Serve 0.05; Set, Receive and Dig 0). Reason: a real ball has one
   gravity. Spikes dive from topspin; sets hang only because they are slow.
2. **Power = launch speed for every touch** (receive included). Less power is always lower **and** shorter.
3. **Calibration from a SPIKED tap-set clip:** the lightest set rises ≈ 1.3 body heights (≈ 6.6 studs) and returns to the
   hands in ≈ 0.95 s. That gives global **TimeScale ≈ 0.85** (from 0.7), with `Set.MinSpeed` re-fitted.
4. Everything stays closed form, so prediction, lag compensation and the bots keep working.
5. **Editor readouts:** apex in studs and body heights, time to apex, hang time and distance for a tap and a full-power touch
   on each touch kind.
6. **Floor shadow:** grows and fades as the ball rises (it shrinks today).

## 7. Open questions worth a second opinion

- Is linear drag plus constant "spin" acceleration good enough, or would quadratic drag / a true Magnus force feel noticeably
  better? Those need numeric integration, which gives up exact closed-form landings.
- Should the receive keep its target-based aim (yaw toward a target, distance from pitch) with only speed from power, or become
  a pure "launch along the look" like the set?
- Spike tuning: in a SPIKED spike clip, contact to floor took ≈ 0.4 s from around the attack line. That needs checking against
  our 42–98 studs/s spike range with Spike gravity 56.8 and drag 0.455.
