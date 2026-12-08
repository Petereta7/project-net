# SPIKED client-script dump: what it tells us (human, 11:0x–11:20 PM PST Dec 7)

The human pasted parts of a decompile of SPIKED's **client** scripts (`StarterCharacterScripts.MechanicsServerSided`, the
charge module, `Movement.Mouse`). Mechanics only: we never copy SPIKED's code, names (`ReversalCharge`, `ThrowFloat`, …) or
assets (CLAUDE.md). **Server scripts never replicate to clients**, so a client dump cannot contain SPIKED's hitboxes, launch
speeds or touch rules: anything server-side below is inference, never fact.

## 1. Charge meters

| Meter | How it moves | Notes |
|---|---|---|
| Charge (spike, set, receive, serve toss) | Rises every frame from 0 to the meter's `MaxCharge`, then holds | The per-frame add didn't decompile, so no fill time; ours stay the human's measured 0.57 s (T-234) and 0.33 s jump (T-246) |
| **Jump** (the "reversal" meter, human 11:1x PM: "the jump is the one that drains") | Rises to `MaxCharge`, then **drains back to 0** while still held | Not built; see §1.1 |
| Release | Charge → 0, loop stops | Same as ours |

### 1.1 The drain (the one rate the decompile kept)
Per frame: `V -= a / (1 + V / M) × 60 dt` (M = `MaxCharge`, a = an argument passed in; `60 dt` makes it frame-rate free).

- Rate: **30 a / s at full, 60 a / s near empty** (it speeds up as the bar empties).
- Full → empty: ∫₀ᴹ (1 + V/M) / (60 a) dV = **M / (40 a)** s. With M normalised to 1 (our charge 0..1), a = 1 / (40 D) for a measured
  drain time D, and V(t) solves t = (V₀ − V + (V₀² − V²) / 2) / (60 a) from V₀ = 1.
- Frame-rate check (M 100, a 1, stepped until empty): 30 fps 2.533 s, 60 fps 2.517 s, 144 fps 2.507 s, 240 fps 2.504 s
  (continuous 2.500; the step ends within one frame).
- **The jump's call (full script, 11:3x PM):** `ReversalCharge(0.65, "Jump", JumpChargeMeter, 1)`: fill argument 0.65, **drain a = 1**.
- **At empty the jump cancels (human 11:3x PM: "when the jump drains and the bar reaches empty ur jump just cancels").** The code agrees:
  the release computes `Release(...) / 1.5` and a 0 does nothing (no jump, the approach state clears).
- **Settled (human 11:5x PM, the meters' attributes): `JumpChargeMeter` MaxCharge = 10 → D = 10 / 40 = 0.25 s** (half gone after 0.146 s). Other meters: Spike max 100 rate 6, Pass 150 / 7, Set 150 / 10 (set + back set), Serve 150 / 10; the tip sends a fixed 15; `Release` returns the raw value as the shot power. The bars are drawn at the cursor, green (empty) → red (full), hidden at 0. His F9 13.000000000000039 = 19/3 (the 7 ft JUMPHEIGHT stat, 6.333…) + 10 / 1.5 (full charge): float error included, so the formula in §4 is confirmed. The fill line still did not decompile; a linear 0.65 a frame would fill in 0.256 s, the drain's own shape in 0.385 s; his measured 0.33 s stands.
- *(Earlier estimate, replaced:)* M was not in the first dump. From the jump-height formula (§4: height = stat + charge / 1.5 + speed / 15)
  and the human's F9 numbers (standing tap 7, full 13.000000000000039): the charge adds ≈ 6 at full → **M ≈ 9** (≈ 9.75 if the 7 ft
  stat is the default 6.5 and a 1-frame tap carries ≈ 0.43). Then **full → empty ≈ M / 40 = 0.225 s (0.244)**, half gone after
  0.875 M / 60 = 0.131 s (0.142). **Owed:** the human reads `JumpChargeMeter`'s `MaxCharge` attribute (StarterCharacterScripts) or times
  the drain on video; and whether it pauses at full.
- **Rules to build (describe-it-back given 11:1x PM, the empty case answered 11:3x):** fill 0 → full in 0.33 s; held past full the bar
  drains (slow at full, twice as fast near empty, D to empty); a release jumps with the charge shown (lower jump, down to the tap); a bar
  that reaches empty cancels the jump (no take-off; the hold ends); stamina 8 + 4 × the charge at release. Spike / set / receive bars
  never drain. A lane B task once D is known.

## 2. Client waits after each action
`task.wait` right after the action's `FireServer`: Spike 0.5, Feint 0.5, Bump 0.75, float toss 0.5, jump-serve toss 0.5, Set 0.5,
back set 0.5, Dive 1 (two branches), Vault 0.2 / 0.2 / 0.4, and 1 s at line 874, which the full script shows is the **jump**
(1 s after a jump before the next one; the first list mislabelled it "ChargeStamina").
- The full script shows the locks are **shared**: spike and tip share one flag; set, back set and both serve tosses share another; the
  receive has its own (and a 0-charge release does nothing); the dive's lock is 2 s from the start (1 s of motion, then 1 s more).

- Most likely a **re-press lock** (the client can't send the same action again yet). Not the hitbox: that runs on SPIKED's server.
- **Decision (human 11:20 PM): keep our hitbox times** (`Receive` / `Set` / `Spike.BufferTime` **0.85**, T-249). No lockouts added.
- For reference, our action poses: Spike 0.6, Feint 0.35, Receive 0.5, Set / BackSet 0.55, Dive 0.35 + 0.8 floor = 1.15 s.

## 3. Aim direction sent with each action

| Action | SPIKED sends | Ours | Decision |
|---|---|---|---|
| Spike, set, block | camera ray through the cursor | camera aim (GDD 3.6 / 3.5 / 3.7) | same |
| Back set | camera ray with X and Z negated, Y kept | mirrors the horizontal part, keeps the elevation (GDD 3.5) | same |
| **Tip (feint)** | camera ray + (0, 1.5, 0), not normalised, fixed power 15 | auto-aimed: apex clears the highest blocker by 1.5, lands within 6 of the net (GDD 3.6) | **Human 11:20 PM: "i dont care about the tip"**: ours stays; don't re-raise |
| Serve tosses | the body's facing (root LookVector) + its own charge meter | fixed toss (floater 4 up; jump serve 18 up, 8 ahead) | not built; the human didn't pick it up (11:20 PM). Raise again only with serve work |
| **Receive (bump)** | (camera X, **root** Y ≈ 0, camera Z): the camera's horizontal part, **not normalised** | facing yaw; distance and arc from \|pitch\| linear (GDD 3.4, T-242) | **Human 11:20 PM: "take the receive clue in mind"**: see §3.1 |

### 3.1 The receive clue (keep in mind; not a rule)
The vector's horizontal length is **cos(pitch)**: 1 looking level, 0.71 at 45°, 0.5 at 60°, 0 straight down; looking up shortens it
the same way. If SPIKED's server scales the pass by that length (it can't be seen from the client), its look-down effect is a
**cosine curve**, not our straight line in |pitch|: at 45° cos gives 0.71 of the way from short to long where ours gives 0.50.
It fits the human's 9:56 AM observation ("look down and tap receive, the ball arcs lower with less power") and the symmetric
look-up (A-240).
- **Use:** the next time the receive's in-between looks are fitted or the human measures one (a 30° or 45° receive), try
  `cos(pitch)` as the shape between the exact level and straight-down knots before adding a parameter; the knots (2.360 / 2.450 s)
  stay exact either way.
- Facing vs camera yaw makes no difference: SPIKED turns the character to the mouse (`Movement.Mouse`), as we face the camera.

## 4. Jump, movement and stamina (the full `MechanicsServerSided`, 11:3x PM)

| Item | SPIKED (client code) | Ours | Note |
|---|---|---|---|
| Jump height | `JumpHeight = JUMPHEIGHT stat + charge / 1.5 + (horizontal speed at the Space press) / 15`; printed to F9 (the human's 13.000000000000039 is this print) | lerp(tap, full) by charge; running (14.8 / 9) vs standing (13 / 7) is on / off at 20 studs/s **at take-off** | SPIKED's running bonus is **continuous** and read **at the press**: +1.07 at walk 16, +1.8 at 27. His +1.8 (full) / +2 (tap) fit ≈ 27–30 studs/s. Not raised as a task yet |
| Speed while charging the jump | WalkSpeed × (1 − 0.06 · 60 dt) each frame: ≈ 29 % left after 0.33 s | no slowdown found | not raised yet |
| Jump again | 1 s after the release | — | |
| Jump needs | grounded, shift-lock (`LockCenter`), no ball held, root below Y 5 | — | |
| Hang | `workspace.Gravity` = the player's `FLOATINESS` attribute at take-off (client-side gravity) | float cut fitted to his exact 1.000 / 1.100 s | ours already exact |
| Walk / sprint | WalkSpeed 16 (ours 16); camera FOV tweens to 70 sprinting, 80 walking (0.5 s, Back easing) | — | |
| Stamina regen (walking, PC) | +0.1 a 60 fps frame = **6 / s** | 7.015 (his 6.1 measured + 15 %, T-222) | matches his measurement |
| Stamina recharge (V hold) | +1 a frame = **60 / s** (0 → 100 in 1.67 s), rooted (horizontal velocity 0) | 34.5 / s (his 30 + 15 %) | **ours is ≈ 0.58 × SPIKED's.** Not raised yet |
| Charge arguments | receive 7, spike 6, set 10, serve toss 10, jump 0.65 | 0.57 s each (his measurement), jump 0.33 | if the meters share one `MaxCharge`, set would fill fastest and spike slowest; his 0.57 s measurements win |
| Spike / block from a held button at take-off | LMB held → spike charge starts on the Jumping state; RMB held → block | same (T-052) | |

## 5. Ball drawing (`BallFunctionality`-side renderer)
- The client draws the ball from server values `Position` / `Velocity`, tweened 0.08 s Linear to `Position + Velocity × 0.04` (0.04 s ahead).
- With `_G.serverSync`, it dead-reckons when the server's velocity hasn't changed for > 15 frames: `v −= 29.4 · s · dt` (y), `p += v · s · dt`,
  so **gravity = 29.4 × s² studs/s², no drag**, s = `ReplicatedStorage.Ball.ballSpeed` (not in the dump; the human can read it). It leads
  the drawn ball by 0.3 × ping (pinged every 10 s).
- Shadow: a disc at y 0.33, grows with height (y × 0.5, max 60), transparency 0.6 → 0.9 above 17 studs (ours does the same idea, T-030 / T-154).
- Spin is faked from the velocity (pitch vz / 1.5°, roll accumulates |vx| / 1.5°).

## 6. Animation list (names only; never their files)
Their animation IDs and keyframes are SPIKED's assets (CLAUDE.md), and Roblox plays an animation only in games its owner may use, so
none of it can be used. The names show which moves exist: dives in 8 directions (front, back, left, right, four diagonals), foot save
(both feet), receive break, jump-set charge, left-handed spike (a `HITTINGHAND` setting), standing / sky / "king" serves, directional
walk (forward / back / left / right). The last paste (11:4x PM) is Roblox's stock R6 `Animate` script: nothing SPIKED-specific, except
that SPIKED uses the R6 rig (ours is R15).
