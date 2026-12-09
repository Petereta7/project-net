# Game Design Document — Project NET (working title)

> Owner: **Architect** (Claude chat). Coder: treat this file as read-only; ask questions in `coord/coder/QUESTIONS.md`.
>
> Goal: replicate the *feel and mechanics* of the Roblox game **SPIKED** (Haikyuu-inspired volleyball).
> We copy **mechanics only**. We do NOT copy its name, logo, UI art, models, animations, sounds, code,
> or ability names. All abilities below have our own names. (Game mechanics are fine to replicate; assets and branding are not.)

## 0. What is known vs. what must be tuned

SPIKED's internal numbers (speeds, charge times, hitbox sizes, stamina costs) are **not public**.
Every number in this doc marked `TUNE` is a starting guess and lives in `src/shared/Config.luau`.
The human playtests SPIKED side-by-side and logs feel notes in `coord/HUMAN.md`; the Architect turns
those notes into tuning tasks. **Never hard-code a gameplay number outside Config.luau.**
Testing aid (T-031): in Studio a live tuning menu (P) overrides listed Config values until the server stops; its Export
lines go into HUMAN.md and become Config changes. Config stays the only source of defaults.

## 1. Core loop

Two teams (default 6v6; support 1v1, 2v2, 3v3, 4v4 for testing/modes) on a volleyball court (**122 × 61 studs** — 12 × the standard character height wide, square halves, measured from the human's SPIKED
screenshots 2026-11-25, T-063; was 90 × 45 (T-040), originally 60 × 30), **net top 10.4 studs, mesh 5.1 deep** (= 2.04 × / 1.01 × the standard character height 5.089 — copied
from SPIKED screenshots by the human 2026-11-25, T-060; was 7.5 / 3). Every avatar is normalized to the same standard size (T-062). A ball
passing **under** the net counts as a net fault (real-volleyball crossing-space rule, A-039).
Server -> rally -> point -> rotate serve -> repeat until match win. Players earn Zone points by touching
the ball; abilities ("Techniques", our name for SPIKED's "weapons") on cooldowns change plays.

## 2. Controls (keyboard + mouse — primary platform)

| Input | Context | Action |
|---|---|---|
| WASD | any | Move |
| Shift (hold) | ground | Sprint (drains stamina) |
| Space (hold → release) | ground | **Charged jump** — longer hold = higher jump, capped |
| RMB (hold) | ground | **Bump stance** (receive posture, slower movement) |
| LMB (hold → release) | in bump stance | **Receive** — must be fully charged for a clean receive; direction = facing |
| LMB (hold → release) | mid-air | **Spike** — hold charges power; release hits toward camera aim |
| RMB (during spike charge) | mid-air | **Feint** — cancels spike into a soft tip over the blocker that drops fast |
| RMB (hold) | mid-air | **Block** — ball touching you returns to opponent side |
| F | ball in reach | **Set forward** (toward camera direction) |
| R | ball in reach | **Set backward** (behind you) |
| Q | any | **Dive** — lunge along move direction, receives the ball if it enters dive hitbox |
| V (hold) | ground, idle | Recharge stamina faster (can't act while held) |
| T | Zone meter full | Activate **The Zone** |
| 1 / 2 | any | Technique slot 1 / 2 |
| LMB | serving, holding ball | **Floater serve** (LMB tosses, LMB again hits; no curve/spin — human) — T-048 |
| RMB | serving, holding ball | **Jump serve** (toss high in front, approach, jump, spike it) — T-049 |
| M | any | Menu (settings incl. keybind remap, store, codes) — settings menu built in T-041/T-042 (Controls / Camera / Graphics) |
| Left Ctrl | any | Toggle **shift lock** (default on; off = free cursor, right-drag turns the camera, character faces move direction, touches aim at the cursor) — human 2026-11-25, T-039 |
| Mouse wheel | any | Zoom 6–400 studs (multiplicative steps) — T-039 |

**Confirmed by the human (plays SPIKED), 2026-11-22 — binding:**
- Space = jump; hold Space = charged jump (release to jump).
- RMB **in the air** = block. RMB **on the ground** = ready position (bump stance), held.
- While holding RMB on the ground, hold LMB = charge the receive; **releasing LMB performs the receive**.
- LMB on its own on the ground does **nothing**.
- LMB held **in the air** = charge spike; release = spike.
- **Camera = shift lock, always on** (human, 2026-11-23): the mouse is locked to the screen centre (crosshair) and the character always
  faces where the camera looks; there is no toggle. Our version: T-028 (`Config.Camera.LockMouse`, `FaceCamera`), hold LeftAlt to free the cursor.

Gamepad + mobile: Phase 6. Input must go through an action-mapping layer from day one so remapping is trivial.

### 2b. Owner menu, players and spectators (T-118, human 8:30 PM PST Nov 29, confirmed 8:35)
- **Owner** = always the Roblox account **Peter3ta** (human, 10:35 AM PST Nov 30), by its fixed **UserId** (`Config.Owner.UserId`; usernames can
  change, ids can't), in Studio and in the live game. Nobody else is ever the owner: no "first player" or "game creator" fallback. If Peter3ta
  isn't in the server, there is no owner. (Studio multi-client test harnesses may still set a stand-in owner through the DebugGate-only bridge.)
- **Only the owner** sees a small **Owner** button (no key opens it). It opens a tabbed owner window (layout: T-122) with:
  1. **People:** everyone in the server, each switchable between **Player** and **Spectator**. New arrivals start as Player.
  2. **Bots and drills:** Off / Dummies / 1 / 3 / 6 bots, and the ball-machine drills (Serve, Receive, Set, Spike, Block, Off).
  3. **Tools:** Tuning, Hitbox editor, Heat map, Replay.
- **The old keys are gone for everyone:** P (tuning), J (hitbox editor), G (heat map), H (replay), 4 (opponents), 5–9 and 0 (drills). The server
  refuses those requests from anyone but the owner (`owner_only`).
- **Everyone keeps** the game keys and the **Settings menu (M)**.
- **Typing in chat never triggers a game key**, M included (the chat bar and any TextBox).
- **Spectator:** off the team and off the court (the character stands still beside the court and can't touch the ball or act: server reason
  `spectator`). A bot takes the slot at the next rally start. The spectator flies a free camera (WASD / Q / E, hold right mouse to look). If every
  human spectates, the bots keep playing 6v6. Switching back to Player joins the team at the next rally start.

## 3. Mechanics — detailed spec

> **Defence vs a full-power spike (human, 10:45 PM PST Nov 28):** "reacting to a full powered spike is impossible unless you predict". Digs come from **reading the hitter and committing early** (a pre-dive, an early move); the spike speed is right as it is. Bots must defend the same way, from visible cues only.

### 3.1 Ball
- **SPIKED's ball, exactly (human 12:4x AM PST Dec 8: "match it 100 percent"; T-252):** gravity **58.8 studs/s²** effective for every ball, **no drag, no per-touch spin**, diameter 2.3. Only the launch (speed and angle) differs per touch, fitted to the human's timings. This replaces the drag and the per-touch Spin in 3.1b when T-252 lands.
- Ball is **not** a Roblox physics object during rallies. It follows an **analytic trajectory**
  `p(t) = p0 + v0·t + ½·g·t²` plus optional curve term (floater wobble, curve techniques).
- Every touch creates a new `Trajectory {p0, v0, t0, curve, kind, lastToucher}` from the server.
- Clients render the ball by evaluating the trajectory at synced server time → zero physics desync.
- Landing point is computable in closed form → used for in/out calls and AI/telegraph.
- Gravity `TUNE: 80 studs/s²` (Roblox default 196.2 feels too fast for volleyball arcs).
- Collisions: net (top band + mesh), antenna, floor, ceiling/out-of-bounds walls. Net touch from a serve
  that still crosses = let (play on). Ball hitting floor ends rally.

### 3.1b Ball feel model: one ball (rewritten Dec 2 2026 after the ball-physics research, T-155; was per-touch gravity, T-016)
- **Measurement basis (human 9:35 AM PST Dec 6):** the Dec 6 timings (T-225 set, T-226 spike, T-227 receive) were taken off a **summoned ball** in SPIKED, not a live set or pass: "to be fair these are off "summoning the bal" in spiked rather than off a set which changes the power". They define our **base** full-power launches. **Known (human 9:37 AM):** in SPIKED a ball that was **set** to you changes your power (a summoned ball has no effect): "a ball that was set to you changes ur power because its a set … for now we are calculating useing no effect … when i test later with someone we can change the numbers easier". So the set bonus is a separate factor on top of the base, **1 (none) until it is measured** in a two-player test; the base numbers and the physics (gravity, drag, time scale) stay.
- **One ball.** Every touch uses the same gravity (`Ball.Gravity`) and air drag (`Ball.Drag`), both scaled by the global ball
  speed `Ball.TimeScale` (gravity × s², drag × s, speeds × s). The ball never falls faster or slower just because of **who**
  touched it.
- **A touch only sets the launch:** an aim direction (the look; the receive aims toward its target) and a **launch speed from
  power**, lerp(MinSpeed, MaxSpeed, charge) × the stamina / zone multipliers. Less power always means **lower and shorter**,
  for every touch kind.
- **Spin (dive):** spikes, jump serves, blocks and feints add a constant extra downward pull while their path lasts
  (`BallFeel.<kind>.Spin`, a fraction of Ball.Gravity). This is topspin. Exception: the fitted Spike Spin is slightly negative (−0.04, T-226: the human's timings), so a spike falls with ≈ the plain ball's gravity; topspin there shows as speed, not drop. Sets, receives and digs have Spin 0: they hang only
  because they are slow. Spike and Serve may keep their own drag override.
- **Reference (SPIKED tap-set clip, `docs/research/clips/`):** the lightest set rises ≈ 1.3 body heights above contact and
  returns to contact height in ≈ 0.95 s. This sets `Ball.TimeScale` ≈ 0.85 and `Set.MinSpeed`.
- **Closed form** (landing stays exactly predictable). With drag k and constant acceleration a = (0, −g·(1 + Spin), 0):
  `v(t) = vt + (v0 − vt)·e^(−k·dt)`, `p(t) = p0 + vt·dt + (v0 − vt)·(1 − e^(−k·dt))/k`, `vt = a/k`; k = 0 → plain parabola.
- **Fluid touches:** the toucher's client shows the new ball path immediately (prediction) and blends into the server's path
  over ~0.1 s, so hits never wait for a round trip. Other players' touches are shown when the server confirms them
  (BallTimebase).
- No sideways curve on serves, bumps, sets or spikes (curves stay available for future techniques only). A future float serve
  would get a **seeded** sideways wobble, never real randomness.

### 3.2 Movement & stamina
- Walk `TUNE 16`, sprint `TUNE 24.4` studs/s (SPIKED: baseline to baseline in 5 s sprinting, human 2026-11-25, T-065). **Bump stance doesn't slow you (human 10:05 PM PST Dec 7, T-247):** walk or sprint as usual while holding it (multiplier 1, was `TUNE 0.6`; was: the stance blocked sprint). **Auto sprint (T-248):** an On / Off toggle above the Hitboxes button (and in the M menu); on = moving sprints whenever sprint is allowed.
- **SPIKED client dump (12:2x AM PST Dec 8, T-255 / T-253; replaces the costs below when built):** only sprint (12 / s), the jump (9 + its height bonus; short → stamina 0 and a small jump), V and the dive (10) cost stamina; spike / block / set / receive cost **0**; regen starts at once (no 0.3 s delay), not while charging a jump; nothing weakens a touch at 0 stamina. `docs/research/SPIKED_CLIENT_DUMP.md` §7.
- Stamina 0–100. Costs `TUNE`: sprint **12.3/s** (SPIKED video: 100 → 0 in 8.16 s, T-069), jump 8 (+charge), spike 10, block 6, dive 15, set 4, receive 3.
- Regen **`TUNE 7.015/s` (in, B 7812585) after `TUNE 0.3 s`** without spending (human 8:34 AM PST Dec 6, T-222: 15 % faster than the SPIKED-video 6.1/s, so empty → full in ≈ 14.3 s, was 16.4, T-069); holding V `TUNE 34.5/s` (was 30, same +15 %), but player is rooted.
- At 0 stamina: can't sprint/jump-charge/dive; actions still allowed at reduced power `TUNE 0.7x`.

### 3.3 Charged jump
- **Hang time (human 2:10 AM PST Dec 7, measured, T-235):** a standing full jump is in the air **1.00 s**, a running full jump **1.10 s** (was 0.93 / 0.98): the float (`FloatTime` / `FloatGravityCut`) is fitted; the apexes 13 / 14.8 and the character gravity stay. **Fitted (B 8d6f777):** `FloatGravityCut` 0.487, `FloatTime` 1.085 (every jump floats from take-off): standing full 1.017 s, running full 1.085 s, taps 0.746 / 0.846. The old 0.931 / 0.982 s figures below are replaced. **Exact since T-241 (B f78c7be, 12:4x PM Dec 7):** the running jump has its own float (`RunFloatGravityCut` 0.501268; standing `FloatGravityCut` 0.469929, `FloatTime` 1.12): standing full **1.000 s**, running full **1.100 s**, apexes 13 / 14.8 kept (a shared float locked the ratio at √(14.8/13) = 1.067, replaced).
- Hold Space: charge 0→1 over **0.33 s** (human 10:02 PM PST Dec 7, measured in SPIKED, T-246; was the first-draft `TUNE 0.5s`). **Copied from SPIKED's 7 ft F9 `Jump Height` by the human 2026-11-25 (T-061):** full charge standing **`TUNE 13.000000000000039`**, full charge **running** (sprinting at take-off, ≥ `TUNE 20` studs/s) **`TUNE 14.8`**; 1-frame tap **`TUNE 7`** standing / **`TUNE 9`** sprinting (human, T-064). Charge lerps tap → full within each. **No player-height scaling** of jumps or movement (SPIKED scales by a 5–7 ft setting; we don't). (Was 4.8–11.2, T-051; before that 3–7.)
  Scale check (T-060 / T-061): standing root 3.0, raised hand ≈ 6.5; a running full jump puts the hand ≈ 21 studs up ≈ 2× the 10.4 net —
  anime-style like SPIKED; blockers gain the same, so blocks still meet spikes. Tunable live (P → Jump).
- Jump stamina = base `TUNE 8` + `TUNE 4` × charge.
- **Open, not built (human 11:1x PM PST Dec 7, from a SPIKED client dump):** "the jump is the one that drains": held past full, SPIKED's jump bar drains back toward 0 (slow at full, twice as fast near empty). **At empty the jump cancels** (human 11:3x PM; the code agrees). The dump gives the drain speed (1); with his F9 heights with the meter's MaxCharge 10 (human 11:5x PM) full → empty takes **0.25 s**, no pause at full. `docs/research/SPIKED_CLIENT_DUMP.md` §1.1. Building (T-253, human 11:5x PM: "i want 1234 and 5 build"): the drain + cancel, a running bonus = horizontal speed at the Space press ÷ 15 added to the height (replaces the on / off 9 / 14.8 running heights), speed × 0.94 a 60 fps frame while charging, and a 1 s jump lockout from the release.
- **Float (human 2026-11-24, T-036/T-038):** for `TUNE 0.49 s` around the apex (doubled by the human 2026-11-25, T-047) `TUNE 50 %` of gravity is cancelled, so
  the player hangs briefly (live-tunable: Float time / Float strength). Apex heights stay at the jump heights (the launch is lowered to compensate); full-jump air time 0.72 s at 7, 0.875 s at 11.2 (T-051), **0.931 s standing full (13.0), 0.982 s running full (14.8) — T-061**.
- Tap = minimum jump. Mid-air: no double jump.

### 3.4 Receive (bump)
- **Charge time (human 7:2x PM PST Dec 8, T-263: "change it all to 0.45"):** full charge in **0.45 s** (spike, set and receive alike; was 0.57 from his Dec 7 measurement, 0.35 before that).
- **Arc depends on power and aim (human 9:56 AM PST Dec 7, T-242):** "The arc depends on power and where u aim dug if I look down and tap receive the ball arcs lower with less power." The receive arc height is a function of the look pitch times the charge × power scaling (was: power only; replaced). His timings (level 2.36 s, straight down 2.45 s) are exact (trimmed video). Human 10:3x AM: "the arc will be different if I look straight full power compared to looking down full power": at full power ≈ 39 studs above the contact looking level, ≈ 42 looking straight down (from his 2.36 / 2.45 s), power scaling down from there. **Built (B b6d0e63):** arc = lerp(39.06 level, 42.17 straight down, |look pitch| / 90) × charge × power: level 2.360 s, straight down 2.450 s, exact; a look up reads like a look down (A-240, to confirm with the human).
- **Full power (human 9:27–9:21 AM PST Dec 6, T-227; his timing):** a full receive from our baseline (standing, camera level) lands 2 studs behind the opponent's 10-ft line in 2.36 s: `Receive.LongDistance` 83.33 (was 52.9), `Receive.ArcHeight` 40.60 (was 16; B 96e85e5, `tools/receive_fit`). Looking straight down (9:24 AM) it lands on our own back middle in 2.45 s: `Receive.ShortDistance` 18.3 (was 16.3); one apex fits both timings within 0.05 s. The arc scales with the power (charge × touch power) only, never with where you aim: "the position you are receivng to wont affect anything".
- RMB on ground → bump stance. Hold LMB to charge receive (0→1 over `TUNE 0.35s`).
- Release when the ball is inside the receive hitbox: a **thick slab at the centre of the body, tilted forward so it's closer to flat
  than upright** (human, from SPIKED; **front edge low, back edge high**, thin, barely larger than the character: **9.2 wide × 3.9 thick × 6 long, centred 0.55 forward and 0.95 up** (human 9:58 PM PST Dec 7, T-244; was 1.6 thick, centred on the root; T-037 doubled it 2026-11-24); ≈30° from flat). Hitboxes are drawn on screen (debug).
- **Confirmed by the human (SPIKED):** the receive fires only when LMB is **released** (holding RMB alone never receives), and the
  receive hitbox **stays active for a short time after release** (`Receive.BufferTime` **0.85 s**, human 10:05 PM PST Dec 7, T-249; was 0.5, T-033; the set and spike windows are 0.85 s too) — the ball entering it in
  that window is received.
- **Only a fully charged receive is a clean receive.** Partial charge → ball pops off at reduced
  accuracy (random angular error scaled by `1-charge`, `TUNE max 35°`).
- Direction = character facing (yaw). **Distance from camera pitch:** camera level → long pass;
  camera pitched up or down → short pass. `distance = lerp(short, long, 1 - |pitch|/90°) × lerp(TUNE 0.4, 1, charge) × power`
  (human 2026-11-24: a stronger receive travels farther, T-033; height does not change with charge).
  **Clue to keep in mind (human 11:20 PM PST Dec 7, not a rule):** SPIKED's client sends the receive the camera's horizontal part, not normalised, so its length is cos(pitch); if its server scales the pass by it, the in-between looks follow a cosine, not our line in |pitch|. Try `cos(pitch)` first when an in-between receive is next fitted or measured; the level / straight-down knots stay exact (`docs/research/SPIKED_CLIENT_DUMP.md` §3.1). The hitbox windows stay 0.85 s (human 11:20 PM: "keep our hitbox times"; the dump's 0.5 / 0.75 s client waits are not hitbox times).
- Receive arc is high and soft (good for setters): apex `TUNE 16` studs above the contact (human 2026-11-24: +33 % from 12, T-032).

### 3.5 Set (F forward / R backward)
- Available when the ball is within the set hitbox: a **box covering the upper half of the character, waist up** (human; `TUNE`
  ≈ 4.6 wide × 3.2 tall × 3 deep, bottom at the waist, top just above the head). Works on ground or mid-air (jump set).
- Direction: horizontal component of camera look (F) or its opposite (R).
- **Charge and direction (human 2026-11-26 1:36 PM; clarified 2026-11-28 8:12 PM: "the camera level doesnt affect what kind of set it
  is it only affects direction; power combined with camera angle will create a set, there is no hard coded angles").**
  - **Direction = the camera's look direction, pitch included.** The ball leaves along it: look up, the ball goes up; look down, it goes
    down. F sets along the look. R (back set) mirrors the horizontal part and keeps the same elevation.
  - **Power = the charge.** Hold the set key to charge, 0→1 over `TUNE 0.45 s` (human 7:2x PM Dec 8, T-263; was 0.57, measured Dec 7; 0.35 before). The launch speed is lerp(`Set.MinSpeed`, `Set.MaxSpeed`,
    charge) × the power multipliers. **Full power and lift (human 9:00–9:13 AM PST Dec 6, T-225; his timings):** from our baseline, a full set with the
    camera level lands 2 studs behind the opponent's 10-ft line in 1.37 s, and at a 45° look lands on their back middle in 2.07 s, ball
    physics unchanged. So a set **rises a little above the look**: launch pitch = look + `Set.Lift` (21.55°, fitted) fading to 0 by a 45° look;
    full power 86.24 studs/s level → 94.94 at 45° and above (was 63.5; B 7812585, `tools/set_fit`). Both timings were jump sets at the max jump height (human 9:22 AM). This corrects the Nov 28 "no hard coded angles" for the lift only:
    the look still sets the direction and the charge the power. The tap (`MinSpeed`) unchanged. A release before the ball is in the box arms the set for the same buffer the receive uses.
  - **Exact since T-242 (B b6d0e63, 3:1x PM Dec 7):** a middle knot at the 45° look: `Set.LiftMid` −3.07° (a 45° look launches ≈ 3° flatter than the look), full speed 93.97 there and 92.85 straight up (was one 94.94 above 45°, replaced): the 45° jump set lands on their back middle in **2.070 s** and the standing straight-up set lands in **2.610 s**, the level set unchanged (1.37 s).
  - **Sets are named by tempo, not by distance or speed (human 8:20 PM).** A tempo is *timing*: how long from the set to the hitter's
    contact. A quick is a quick wherever the hitter is, and a medium is a medium. A "ground quick" is just a quick set from the ground; a
    jump set can be any tempo. If the hitter is farther away and the call is medium, the setter doesn't set it short: it keeps the medium
    tempo and **changes the angle and the power** to reach that spot in the same time. Players do this by hand (camera + charge). Bots
    solve it (T-096 part 3). The tempo times are `TUNE` (quick ~0.45 s, medium ~0.8 s, high ~1.3 s, set release → planned attack contact).
  - **Total freedom (human 8:24 PM):** "u can set any tempo anywhere: ground, diving sets, jumping sets, anything; it's all a matter of camera
    angle and setting power; no setter is locked to any particular set; it's based on synergy between the players; you don't HAVE to hit
    from those designated positions; you have total freedom over the whole court."
    - A Set works in **every body state**: standing, running, jumping (jump set) and **diving** (a diving set).
    - **Any player may set** and **any player may attack from anywhere**. There are no setter-only sets, no designated hitting positions
      and no front / back-row attack rule.
    - Roles and formations are only a starting habit for bots. Bot play has to come from who is best placed (synergy), not from slots.
  - **Example (human 8:16 PM), a "1" quick:** look up and **tap** F. The low-power set rises just above the setter's hands for the middle
    to hit. A long outside set = a stronger charge with the camera up-and-out toward the pin.
  - **You can aim anywhere on the court** (human 8:14 PM): the result is judged only by the camera angle and the set power. There's no
    snapping to a set target, no aim assist, and no fixed target height (the old `Set.TargetAboveNet` aim no longer applies to a charged set).
  - **There are no set types, tempo categories, angle breakpoints or apex tables.** A quick, a medium or a high ball is just what a
    given direction and power produce under the Set ball physics (gravity / drag). The flight time follows from the physics.
- Set is the precise, low-randomness touch.
- The Lightning Tempo technique makes the next set faster than the lowest normal quick.
- **Quick (human 2:12 AM PST Dec 7, T-236):** every Quick is a **full-power** set (charge 1 at the setter's touch power), aimed through the hitter's point by the flattest look; when charge 1 can't reach it within the tight-set / never-over rules, the highest charge that can. The Quick's flight time is an output (measured T-236 part B, 6e57051: 0.05–0.19 s in bot play, median 0.09 s for the middle's Quick; ≈ 0.13–0.30 s for 6–18 studs), no longer `Set.TempoQuick` (was: a fixed 0.45 s flight at whatever charge it needed, replaced).
- **Sets to a human hitter (human 2:18 AM PST Dec 7, T-238):** a bot's set only has to reach the hitter's point (the top of his hitbox, tight to the net) on our side without touching the net plane before it; going over after the point is a hitter error, every tempo (was T-223's "never over" for the whole flight, replaced).

### 3.6 Spike
- **Charge time (human 7:2x PM PST Dec 8, T-263: "change it all to 0.45"):** full charge in **0.45 s** (spike, set and receive alike; was 0.57 from his Dec 7 measurement, 0.4 before that).
- **Full power (human 9:02 AM PST Dec 6, T-226):** a level (camera pitch 0) charge-1 spike from a jump at our baseline reaches the floor 4 studs behind the opponent's baseline 0.83 s after contact (his measurement). Straight up from a full jump, the ball is back on the floor 5.24 s later (9:33 AM). Fitted (T-226, C 9404834, contact = the full jump's apex hand, y 19.0; `tests/SpikeBallFit`) with `BallFeel.Spike.Drag` **0.2398**, `BallFeel.Spike.Spin` **−0.0409** and `Spike.MaxSpeed` **194.13** (was 0.65 / 0.45 / 140, replaced 2:10 PM PST Dec 6): close to the plain ball (gravity × 0.959), just much faster. A jump serve looking level now lands ≈ 3 out; it needs a look a little below level.
- Mid-air only. Hold LMB to charge power (0→1 over `TUNE 0.4s`). **LMB may already be held before take-off (human 2026-11-25, T-052): the charge
  starts at the exact take-off moment, never earlier** (frame-perfect jump-into-spike); must release while ball in spike hitbox
  (`TUNE` sphere r=5 around raised hand). Releasing outside hitbox = whiff (charge lost).
- Direction = camera aim ray (full 3D: pitch steers how steep). Speed lerp(`TUNE 60`, `TUNE 194.13`) studs/s (max was 140, replaced by the T-226 fit).
- **Wipe (tool):** if the spike ray is aimed at the **top edge of an opposing blocker's hands**
  (blocker hitbox top band `TUNE 1 stud`), the ball deflects off the block and out of bounds → point to attacker.
- **Feint:** pressing RMB while charging converts to a feint: speed `TUNE 22` studs/s, aimed so the apex clears
  the highest opposing blocker's hands by `TUNE 1.5` studs (or the net top + `TUNE 3` if no blocker), landing
  within `TUNE 6` studs of the net. Stamina cost = spike cost.
  (SPIKED aims its tip with the camera at a fixed low power; human 11:20 PM PST Dec 7: "i dont care about the tip": ours stays. Don't re-raise.)

### 3.7 Block
- Mid-air, hold RMB. Block hitbox = box above the raised hands at the net (T-023): `TUNE` 4.6 wide × 3 tall × 1.2 deep.
  - The box faces where the player's **camera** faces, also in the air (human, 1:15 PM PST Nov 28, A-065). It does **not** auto-square to the net: angling the block is the player's skill, and blocking while looking sideways gives a narrow block.
- **Block glide + lean (human, 9:10 PM PST Nov 28; the air lean T-255, block only per the human 6:0x PM Dec 8):** while blocking in the air, holding **A or D** does two things:
  - **Air steering at walking speed (human, 6:0x PM PST Dec 8, T-259: "if u were holding speed before the jump you would glide at the same speed as if u were sprinting … holding a and d in the air is always walking speed"):** in the air, A / D steer you toward walking speed (`Movement.WalkSpeed` 16 studs/s), never sprint speed, whatever you did before the jump. It is the normal air control (144 studs/s²), aimed at walk speed.
  - **Lean (the air lean, T-255 part C item 3; the human, 6:0x PM Dec 8: "tilting only happens when u are holding block"):** **only while holding block in the air**, the player rolls the **whole character** toward the held side around its facing axis (pivot = the root) at **`TUNE 600°/s` up to `TUNE 30°`** (`Block.LeanRate`, `Block.AirLeanAngle`; full in 0.05 s). A only / D only rolls; neither or both keeps the roll where it is (**a key release doesn't undo it**). While falling the cap shrinks to 30° × `TUNE 0.95`^(60 t), t = seconds falling (`Block.LeanFallDecay`, frame-rate free), so the body is square by landing; on landing it is upright at once. The arms don't move relative to the body; the whole body rotates. The block box rolls with the body, so its top reaches further to that side and its far edge drops; **no other hitbox follows the lean.**
  - **The deflection is unchanged:** a blocked ball leaves exactly as an upright block would send it. The lean changes **where** you can touch the ball, not where it goes.
  - **Bots (A-258):** until T-255 part B item 4 lands, bots keep T-109's instant full side at `Block.LeanAngle` 25° (now also the lean's unit: a lean of 1 = 25°, the air lean's 30° = 1.2); item 4 moves them onto the same air lean as players.
  - Leaning is a **situational choice**: lean when the ball's line is to one side, stay square when it isn't. Bots stop gliding too (T-259 part B).
- Ball touching active block → reflected back to attacker side, speed `TUNE 0.6x` incoming, angled down.
- Block touch does **not** count toward the team's 3 touches (real volleyball rule).
- Block only possible within `TUNE 4 studs` of net.

### 3.8 Dive (Q)
- **SPIKED client dump (12:2x AM PST Dec 8, T-255):** the dive is a **1.0 s decaying lunge** (speed × 0.85 a 60 fps frame; 90 % of the distance in 0.24 s; no separate floor recovery), 2 s between dives (T-253), cost 10, poses in 8 directions.
- Design note (2026-11-22): dive receives should pop the ball **high toward mid-court** (≈22 studs apex, longer flight ≈1.5 s)
  to buy recovery time — exact numbers set in the dive task (TUNE).
- Lunge `TUNE 14 studs` over `TUNE 0.35s` along move direction (or facing if idle). Dive hitbox
  `TUNE` capsule along body. Any ball entering it is auto-received with a low, short pop-up.
- Recovery `TUNE 0.8s` on floor (can't act).

### 3.9 Vault — DROPPED
- **Human decision 2026-11-25: vault is useless in play — not built.** (`Config.Dive.VaultWindow` is unused; remove it when convenient.)

### 3.10 Serve
- Serving player spawns behind baseline with ball; `TUNE 8s` serve clock (A-276: on timeout, a server who left or has no character, the serve passes to the next teammate in rotation order who can serve, rotation unchanged; only a team with nobody able to serve loses the rally on the clock.)
- **Floater (LMB):** toss low, hit. Medium speed, **no curve/spin** (human, who has played SPIKED: serves don't spin).
- **Jump serve (RMB):** toss high in front; player must run, charge-jump, and spike it (uses Spike rules).
  Missing the toss = fault.
- Net then over = play on. Lands out / doesn't cross = point to receiving team.
- **Our implementation (Architect, 2026-11-25 — T-048/T-049; first guesses until the SPIKED serve clip is measured):** serve spot
  `Serve.BaselineGap` 3 studs behind the baseline; free to walk while holding. Floater: toss 4 studs straight up, hit sphere r 1.5 at
  root + 5; target depth past the net by camera pitch (6 … 39 studs, like the receive), yaw ±30°, flight time 1.0 s raised until the ball
  clears the net top by 2 studs; Serve feel (g 84, drag 0.2) → a level-aim serve from x −48 lands x 39 at ~102 studs/s. Jump serve: toss to
  y 18, 8 studs ahead at the apex; hit with the normal spike. Foot fault = root not behind the baseline at the floater contact / at the jump
  serve's last grounded sample. Missed toss = fault.

### 3.11 The Zone
- +1 Zone point per ball touch (any kind), **not earned while the Zone is active**. Max 100. Press T when full → Zone active `TUNE 20s`:
  `TUNE` +15% power, +15% hitbox size, stamina costs −30%. Meter drains to 0 on activation.

### 3.12 Techniques (our version of SPIKED "weapons")
Two equipped slots (keys 1, 2). Rolled from a gacha-style spin with rarities. Our names are original.

| Our name | Category | Inspired by (effect) | Cooldown TUNE |
|---|---|---|---|
| Hand Breaker | Spike | Spike aimed at blocker's hands goes **through** the block | 80s |
| Iron Wall | Block | Block ignores/negates all spike techniques incl. Hand Breaker | 100s |
| Lightning Tempo | Set | Next set travels much faster (quick attack) | 50s |
| Freeze Frame | Set | Set pauses briefly at apex, giving hitter extra time | 60s |
| Spin Curve | Spike | After block/receive, ball curves following aim tilt | 70s |
| Skyfall Serve | Serve | Serve with random fall path | 30s |
| Cushion | Block | Wipes off your block slow down (free receive for your team) | 55s |
| Royal Serve | Serve | Auto-toss + guaranteed strong jump-serve setup | 120s |
| Auto Save | Receive | Auto-saves balls within short radius with your leg | 40s |
| Hex | Debuff | Opponents −20% power & hitbox 60s, cancels their Zone | 120s |
| Rally Cry | Support | Forces teammates into Zone; +10 Zone pts if already in | 90s |
| **Stillpoint** (working name, human 2026-11-25) | Spike | Freeze the whole game 2 s; the hitter sees which landing spots are covered (blue) or open (red) and clicks one — full-power spike there. See 3.12b | 90s |
| Common passives (94% pool) | Passive | +1–5% power / hitbox / receive | — |
| Wide Guard (passive) | Receive | Receive & dive hitbox +20% | — |

Roll odds `TUNE`: Common/passive 94%, Rare 4%, Legendary 1.5%, Unique 0.5%. Rolls cost in-game currency.

### 3.12b Stillpoint (first technique to build; human 2026-11-25, from a drawing)
- **Trigger:** the Technique key while **airborne and spiking** with the ball inside the spike hitbox (a legal spike contact right now). Cooldown
  `TUNE 90 s`. Not usable on other touches.
- **Freeze:** every player and the ball stop for **`TUNE 2 s`** (real time). Screen turns **gray** for everyone. Only the hitter sees the coverage map
  and can act (click); everyone else's input is ignored until the freeze ends.
- **Coverage map (hitter only), over the opponent's half, from the ball's current position with a full-power spike to each spot:**
  - **Blue = covered:** a full-power spike to that spot (a) passes through an opposing **blocker's block hitbox** where they are now, or (b) passes
    through an opposing player's **receive hitbox where they are standing now** (they could receive it without moving).
  - **Red = open:** the block can't reach the path from where the blocker is, and receivers would have to **move or dive** to play it.
  - Spots a full-power spike can't reach legally (net / antenna / out) aren't drawn.
- **Click a spot** (red or blue — blue just means it will probably be blocked / received): the ball leaves at **full spike power** to that spot and
  everything unfreezes at once. The real block / receive rules apply after the unfreeze.
- **Queued input (human 7:3x PM PST Dec 8, T-266: "i should be able to \"queue\" my receive basically in still point because im holding right click"):** during the freeze nobody else's input acts, but it is **not thrown away**: every key a player is holding when the freeze ends counts as pressed at the unfreeze (holding right click = in bump stance the moment play resumes; holding the receive / set / block / jump keys starts that action then, its charge from 0 at the unfreeze). A receive / set / spike already armed (buffered) before the freeze keeps the rest of its window after it: the window's clock stops with the game. Nobody has to let go and press again.
- **Timeout:** if the 2 s run out without a click, **the spike is lost** — the ball just drops from where it is (no hit).

### 3.13 Rules
- Max 3 touches per side (block excluded). Same player can't touch twice in a row (except after a block,
  and except 1v1 mode).
- Rally scoring. **Match = best of 3 sets** (human 8:05 PM PST Nov 30, T-131; replaces the casual 1 / ranked 3 split): sets 1–2 to
  `TUNE 25`, the deciding set 3 to `TUNE 15`, **every set win by 2**, first team to 2 sets wins (`Rules.PointsToWinSet`, `DecidingSetPoints`,
  `WinBy`, `SetsToWin`).
- **After every set the teams swap court sides** (every player, bot and the serve order go with their team), then a `TUNE 5` s break
  (`Rules.SetBreak`) with a "Set n — Team k" banner; the scoreboard shows sets won and points. First serve: set 1 the toss, set 2 the other
  team, set 3 the team that didn't serve first in set 1 (A-119). Match end → `MatchEndDuration`, then a new match with a new toss.
- Rotation: serve rotates through team order on side-out.
- **Auto positions** (human 8:05 PM PST Nov 30, T-132 / A-121): before every serve every player and bot is moved (short fade, no fling) to
  its rotation spot 1–6 (back row 1 / 6 / 5 right to left, front row 2 / 3 / 4; the serving team's 1 = the server behind its baseline;
  `Match.Spots`). Lineup 5-1 (S, OH, MB, OPP, OH, MB); a side-out rotates the team clockwise. Players may move at once (whether everyone but
  the server is held on the spot until the toss is the human's call, HUMAN.md). The owner can lock a player's role (S / OH / MB / OPP / L)
  for the server's lifetime; a locked player always lines up in that family; a libero replaces the back-row middle.
- Faults: ball lands out, 4 touches, double touch, net touch by player during play (`TUNE` on/off), foot fault on serve.

### 3.14 Replays (human 2026-11-26, T-086 / T-087)
- Every round (serve → point) in practice / Bots mode is recorded on the server, frame by frame. You open the **replay menu**
  (`Config.Replay.MenuKey`, H) to see the rounds from this session, newest first, and you pick one to watch.
- **The replay is exact:** stand-in rigs (bots wearing each player's look, the human players included) re-enact the round frame for frame,
  exactly as the server saw it: every root, every pose, the ball, touches, freezes, Stillpoint, score. A replay plays back what was recorded; it
  does not simulate the round again. Re-simulating can't be exact in Roblox, because human movement runs on Humanoid physics and network timing.
- **Kept for this session only** (server memory, last `Config.Replay.MaxRounds` rounds); nothing is saved to a DataStore.
- **Only the viewer sees it.** The live game goes on. You are idle while watching, and in Bots mode the next serve waits until you leave the replay.
- **Free camera** (WASD + E/Q up/down, mouse look, Shift faster, Ctrl slower). Controls: play / pause, one frame back or forward, speeds 0.25 / 0.5 / 1 / 2,
  a timeline you can scrub with markers for touches, freezes and the point, and jumps to the previous or next touch.

## 4. Meta (later phases)
- Currency (our name: **Coins**), earned per match/win; codes redeemable in menu.
- Technique spins, inventory, equip loadout. Positions/roles shown in lobby (Setter, Spiker, Libero, Blocker).
- Ranked queue with rating. DataStore persistence with session locking.

## 5. Feel targets (subjective, check with human)
- Rallies of 3–8 touches typical. Spikes readable but punishing. Receive timing "hard to master, easy to learn".
- Input → visible reaction < 100 ms locally (client predicts own animation; server confirms ball).
