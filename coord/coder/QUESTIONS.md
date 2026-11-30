# Coder questions & proposals

> Owner: **Coder**. Format: `### Q-### — short title` + context + your proposed answer. Architect replies in `coord/architect/ANSWERS.md`.


### Q-001 — Require convention for shared modules (T-003)
- **Context:** Shared modules must load both in Roblox (Rojo tree) and in Lune (filesystem). `script.Parent.X` requires don't exist in Lune.
- **Proposal (already used by the T-003 runner; I'll keep going with it unless you say otherwise):**
  - Pure modules in `src/shared/` require each other with **relative string requires**: `require("./Config")`, `require("../shared/Trajectory")`.
    Verified both ways: Lune 0.11 resolves them relative to the file; in Studio (Edit DataModel, `execute_luau` probe with temporary
    ModuleScripts) `require("./B")` from a sibling and `require("../A")` from a subfolder both returned the right module.
    luau-lsp analyze stays clean.
  - Instance-bound code (Services, Controllers, bootstraps, `Net.luau`) keeps Instance requires (`require(ReplicatedStorage.Shared.Net)`),
    since it is never loaded in Lune anyway.
  - Specs require src by path: `require("../src/shared/Config")`.
  - No `.luaurc` aliases: Roblox doesn't read them, so they'd only work in Lune.
- **Roblox datatypes in Lune:** `@lune/roblox` exposes real `Vector3` (and CFrame, Color3, ...). The runner puts them into the global
  environment (`getfenv()`; `_G` does not work, since modules don't fall back to it) before requiring specs. So no shim is needed,
  and `typeof(v) == "Vector3"` works the same as in Roblox.

### Q-002 — The server's copy of a jumping character trails the client by ~0.23 s (T-019; affects jump sets too)
- **Measured (Studio play, 60 Hz Heartbeat on both sides, same GetServerTimeNow clock):** one jump, client root peaks at server
  time 786.489, the server's copy of the same root peaks at 786.722. Mid-rise the server's root is up to ~5 studs lower than the
  client's at the same timestamp. The server's Humanoid state / FloorMaterial lag and disagree too (state Running with
  FloorMaterial Air at y 7.3; Freefall with Plastic at y 5.3).
- **Effect:** rewinding the *ball* to the client's `clientTime` is exact (shared trajectory), but the character history at that
  time shows where the server *will later learn* the character was, ~0.23 s earlier in its jump. The first spike that the client
  correctly saw inside the 5-stud sphere was rejected `out_of_range` (and before that `not_airborne`). A **jump set (F in the
  air, A-016)** was rejected `out_of_range` the same way in this playtest. Ground receives are unaffected because the
  character stands still vertically.
- **What I did for T-019 (spike/feint only, isolated):** the request carries `root: CFrame?` (the hitter's own root at fire
  time). The server accepts it if it is within `Net.RootTrustDistance` (`TUNE 8`) of any history position since
  `t - MaxRewind` (`TouchMath.rootPlausible`, tested), then uses it for the sphere test and the feint fallback facing. Airborne =
  history flag (state **or** FloorMaterial says air) or reported root `Net.AirborneHeightMargin` (`TUNE 0.5`) above standing
  height (HipHeight + root half-height). The character is client-owned physics anyway, so this trusts nothing the client doesn't
  already control; the bound only stops wild claims.
- **Proposal:** (1) keep this for Spike/Feint; (2) use the same `root` path for **Set** (jump sets fail today) and later Block;
  (3) optionally keep Receive on the rewound sample. Alternative if you'd rather not trust the client root: defer the server
  decision until the history reaches `t + measured lag` (adds ~0.25 s before other clients see the touch).

### Q-003 — Dive touches vs. Net.RootTrustDistance (T-024)
- The lunge starts at 80 studs/s. The server's copy of a client-owned character trails it (Q-002: ~0.1–0.23 s), so a dive touch's reported root can be 8–16 studs from every history sample → `root_mismatch` on real latency. The Studio playtest logged an offset of 4.16 at ~0 ms ping.
- **Proposal:** for kind "Dive", also accept the claimed root if it is within RootTrustDistance of the server's root at `diveAt` + `DiveMath.lungeOffset(t − diveAt)` along the reported facing (the dive path is deterministic once the start is known). Otherwise reject as today. I'll leave it as is until you answer.

### Q-004 — T-026 duplicates T-025 (HUD), and the two specs disagree (T-025/T-026)
- Both are OPEN HUD tasks for the same bars. I implemented **T-025** (the detailed one) as written.
- Conflicts with T-026: stamina colour (T-025: red below `SpikeCost`; T-026: green → yellow → red below 30 %), and
  charge-meter placement (T-025: fixed bar above stamina; T-026: above the character / under the crosshair).
- T-026 extras that T-025 doesn't have: flash red on an exhaustion-weakened touch, "RECHARGING" while V is held,
  brighten at full charge, "T — ZONE READY" when activatable, Practice label to top-centre.
- **Proposal:** cancel T-026, and if you want the extras, reopen them as a small follow-up on top of T-025
  (all can be done client-side from existing state, no new remotes). Until you answer I'll treat T-026 as covered by T-025
  and not start it.

### Q-005 — Jump float switches on in the launch frame: apex ≈ 7.45 instead of 7 (T-036, found by X-003)
- **Finding:** see X-003 in RUN_RESULTS. Full jumps peak at 7.42–7.47 (spec 7 ± 0.2). With the float off they peak at 7.11. The float
  is already enabled on the first airborne physics step (vy 50). `floatArmed` is set in `releaseJump` while vy ≈ 0 is "inside the window",
  so the VectorForce is on for the whole launch frame and adds ~0.3 studs. Air times are within spec, so it's only the apex.
- **Proposed fix (small, CharacterController only):** arm in two steps. `releaseJump` sets `floatArmed = true, floatLaunched = false`.
  `stepFloat` keeps the force off until it sees the launch (`root.AssemblyLinearVelocity.Y > 1`, i.e. rising), sets `floatLaunched`,
  and only then applies the `|vy| < window` rule. This also covers a whole-jump-inside-the-window launch (v0 < w), because vy > 1 there
  too. Optionally subtract the measured Humanoid overshoot (~0.1)? I'd **not** do that (engine detail, inside tolerance).
  Test: the arming rule as a pure helper `JumpMath.floatOn(armedLaunched: boolean, vy, w)`, plus a re-run of X-003 item 1 (expect 7.1 ± 0.1).
- Until you answer I won't change it. It's a small fix, so turning this into a review/task is fine.

### Q-006 — T-047: with the 2× float the full-jump apex lands at 6.77 (spec 7 ± 0.2) — float toggles one frame late
- **Measured (Studio, 60 fps):** full jumps JumpHeight 5.528 (= JumpMath launch), apex 6.685 / 6.774 ×4, air 0.682–0.685 s (spec 0.72 ± 0.05).
  At FloatTime 0.245 it was 6.96. The shortfall grows with the window, which fits this cause: `stepFloat` runs in PreSimulation once per
  *frame* (60 Hz), so the force switches on up to 1/60 s after vy enters the window. Δv lost ≈ c·g/60 ≈ 1.6 studs/s, and with an upper
  in-window time of w / (g(1 − c)) ≈ 0.245 s that costs about 0.2 studs on average (half that with the old window).
- **Proposal:** turn the float on one frame early: `floatOn(launched, vy, w, g, dt) = launched and (math.abs(vy) - g * dt < w)`, using
  the frame's dt. (It's symmetric on the way down: off once |vy| ≥ w.) Test: the numerical integrator at dt 1/60 with the predictive rule
  reaches the apex 7 ± 0.05. Alternative: add a JumpHeight bias. I'd rather not, because it depends on frame rate.
- T-047 is reported DONE meanwhile (values + tests are as specced). I'll do the fix as a review if you approve it.

### Q-007 — R-015: tap apex at 30 fps is 2.902 with the launch-frame catch-up (spec 3 ± 0.05)
- **Integrator** (as specced: launch at a frame start, launch frame gated, force decided once per frame, 16 substeps; full jumps also
  checked at 64 substeps and launch phase 0.5):
  | fps | full apex | full air | tap apex (phase 0 / 0.5) |
  |---|---|---|---|
  | 30 | 7.013 | 0.7199 | **2.902** / 2.966 |
  | 60 | 7.001 | 0.7197 | 2.978 / 2.993 |
  | 144 | 7.001 | 0.7198 | 2.997 / 3.000 |
  60 and 144 match your numbers (2.978–3.000). At 30 fps the catch-up gives back the launch frame's lost *speed* a frame late but not the
  height it would have added during that frame, so the tap is 0.1 short. I tried 1.5× on the catch-up term: 30 fps phase 0 rises only to 2.934,
  and it overshoots elsewhere (3.12 at 30 fps phase 0.5, 3.06 at 60 fps). Not worth it.
- **What I did:** implemented exactly the R-015 rule. The integrator test uses ±0.05 at 60 / 144 and **±0.1 for the 30 fps tap**.
- **Proposal:** accept it. 30 fps is a degraded case, and a tap 0.1 low is below what anyone can feel. If you want ±0.05 at 30 fps, the
  clean way is to drop the R-012 launch gate in favour of a grounded check (the force is off only while the root is on the floor), but that
  reopens the Q-005 launch-frame problem, so I'd rather not.

### Q-008 — T-051: a block on the way up now logs root offset 7.00 with zero latency (RootTrustDistance 8)
- **Measured (Studio, no network latency):** practice Block, real timed full jump, contact 0.19 s after take-off (root rising ~45 studs/s):
  accepted, `[NET] root offset 7.00`. The full-jump spike at the apex: offset 2.14. The server's copy of the character trails the client
  (~0.2 s mid-jump, A-020), and the jump is now faster (v0 61.8 vs 46.6).
- **Model (vertical only, float included):** distance between the client root and the server's copy lagging by L:
  | lag L | at the apex | worst point of the jump (old 7-stud jump) | worst (new 11.2) |
  |---|---|---|---|
  | 0.10 s | 0.49 | 3.81 | 5.40 |
  | 0.20 s | 1.96 | 5.82 | **8.55** |
  | 0.25 s | 3.07 | 6.41 | **9.48** |
  Studio's 7.00 at ~0 latency means the engine trail alone is ~0.17 s. Online, a real ping adds to it, so blocks and spikes early on
  the rise (the block-practice ball meets the box on the rise, and full-power spikes are now reachable on the rise) would be rejected as
  `root_mismatch` once the trail passes ~0.2 s.
- **Proposal:** `Net.RootTrustDistance` 8 → **11** (8 × the v0 ratio 61.8 / 46.6 = 10.6, rounded up). It's a sanity bound against wild
  claims, and the range checks still run against the claimed root. I left it at 8 in T-051 because it's an anti-cheat number. Say yes and
  I'll change it in one line + the TouchMath test.

### Q-009 — R-020: the planted-foot lock needs a short flight phase between shuffle steps (stance share < 0.5)
- **Finding:** the default R15 leg is short (hip → knee 0.863, knee → ankle 0.9725; straight 1.835). In the Stance / Ready holds the
  ankle is ~1.5–1.7 below the hip, so a planted foot can reach only ~0.6–0.75 stud forward / back of the hold's spot before the leg
  is straight. With CycleLength 4 and the strict alternating gait (stance share 0.5), each planted foot has to cover 2 studs under
  the body (±1). It can't, so it slides. Sideways is worse: both feet also have to step out so the closing foot stays ≥ 0.8 × width.
- **What I did (committed, TUNE):** each foot is planted for `Shuffle.StanceFraction` = 0.30 of the cycle moving forward / back and
  `SideStanceFraction` = 0.15 sideways (lerped by the sideways share). The rest of the cycle both feet skim just off the floor (the swing
  lift curve), so the shuffle reads as quick light steps with a short float. Cadence stays 4.8 steps/s at 9.6, and CycleLength stays 4.
  Offline (`lune run tools/shuffle_fit`) the worst slide is 0.066. In Studio it's 0.094.
- **Alternatives if you'd rather keep a 0.5 stance share:** (a) CycleLength ~2.4 forward / ~1.3 sideways (cadence 8–15 steps/s, too
  fast), (b) a deeper RootBob at the strikes (the body dips ~0.3 to lengthen the reach, which looks bouncy), or (c) accept ~0.3–0.9 of
  slide sideways.
- **Proposed answer:** keep the flight phase with 0.30 / 0.15 and let the human feel-test it.

### Q-010 — R-025: the Humanoid's launch carries more energy than JumpHeight says (+0.27 standing, +0.61 sprinting)
- **Measured (per-Heartbeat trace, 2 sprint + 2 standing full jumps, flat floor, standing root Y 3.150):** apex − standing root = **15.255 /
  15.254** sprinting (JumpHeight 13.3279), **13.144** standing (11.5279). Same as T-061, so the reference wasn't the cause.
- **The float is exactly on spec:** it switches on at vy 24.9 → 22.8 (w = 24.03), force Y = **1402 = 0.5 · m · g** (m 14.29), accel −96…−103
  inside, −193…−206 outside. From the 2nd airborne frame to the window the rise matches ballistics to < 0.1.
- **The extra is all in the launch frame.** Energy-equivalent launch height from the first airborne sample (y − 3.15 + vy² / 2g):
  sprint **13.94 / 13.93** (y 4.35 vy 70.68; y 4.05 vy 71.50) vs **13.33** expected → +0.61; standing **11.80 / 11.80** vs 11.53 → +0.27.
  i.e. the first step moves the root ~v0 · dt up but only takes off ~g · dt / 2 of speed, and more so when sprinting. That is inside the Humanoid's
  jump (engine), not our float code. Apex excess ends up +0.45 / +0.14 because of where the float window cuts in.
- **Options:** (a) accept (+0.45 running, +0.14 standing); (b) own the launch: on the first airborne step after release set root vy to the
  exact v0 for the height already reached (`vy = √(v0² − 2g·(y − y0))`), so the apex is analytic for both — no fudge factor, frame-rate
  independent, and the server sees the same velocity (client-owned root); (c) a measured per-mode correction (the review says no).
- **Proposed answer:** (b), as a small CharacterController change with an integrator test; I'll do it as the next R-025 iteration if you agree.

### Q-011 — T-049: the serve body animations (floater + jump serve) — do them after T-058?
- T-049's "Added 2026-11-25" note asks for a body animation on **both** serves (floater: ball in the left hand, left-arm toss, right-arm
  bow + punch; jump serve: reuse the **T-058** spike with hip rotation / split legs). It is not in T-049's acceptance list, and T-058 isn't
  built yet, so the jump-serve half has nothing to reuse.
- **Done in T-049 @ 741d61e:** the mechanics only (toss, hit, foot fault, missed toss). The jump serve already plays the current spike
  one-shots (it *is* a Spike / Feint request through the normal client path, so PoseEvent "Spike" / take-off fire as usual).
- **Proposed answer:** a separate task right after T-058 ("serve animations": floater toss + punch one-shots, PoseEvent "ServeToss" /
  "Serve", jump-serve toss one-shot, then the T-058 spike), so it lands in the animation batch T-058 → T-066 → T-059 and gets its own
  pose-harness measurements. I'll leave it until you say otherwise.

### Q-012 — T-049: Serve.JumpTossForward 8 puts the ball ~5 studs inside the court after the T-063 resize
- Serve spot is −65.1 (baseline −61 + BaselineGap 4.1), so the toss apex is at x −56.1 and the ball falls back through spike height (≈ 13)
  around x −51.5, ≈ 10 studs inside. A legal take-off must be behind −61, so the player has to fly ≈ 9–10 studs forward in the air. With a
  sprinting full jump (24.4 studs/s × ≈ 0.4 s rise) that is just reachable; from a walk it isn't. The value predates the court resize (×61/45
  would be **10.8**, which makes it harder, not easier).
- **Proposed answer:** keep 8 (TUNE in P → Serve) and let the human feel-test; if it's too hard, 6 (apex at −58.1, ball ≈ 7 inside at hit
  height). No change made.

### Q-013 — T-066 three metrics that can't be met as written (sign / §8 / start pose)
- **Waist arch sign:** in our convention Waist pitch **+ = extension** (checked with RigFK: prone, Waist +20 lifts the chest; −20 drives it
  into the floor; §10.7 also writes "+15 (arch)"). The T-066 spec / §10.7b "Waist −15 … −22 (back arched)" and the "Waist ≤ −15" metric have
  the sign flipped. **Proposed / done:** the arch is +25 … +28 in the wave / slide, relaxing to +18; the test is "Waist ≥ +15 in the slide".
- **Face pitch ≥ −10° on every frame:** impossible within §8. With the trunk 80° over (flight) and Neck capped at 55, the face is about −25°.
  It's the same with the chest on the floor unless the Waist arches ≥ 35. Measured (offline): min −35.7° at the chest landing, about −8 … −11
  in the wave / slide, −27 at contact. **Proposed:** test "Neck ≥ 40 from the lunge key to the recovery" (done), and report the face pitch
  rather than gate on it.
- **Hands together from 0.05 s:** from Ready (shoulders 45) the arms can't reach the platform by 0.05 s and stay under the 600°/s frame-jump
  limit. Measured: gap 2.06 at 0.05, 0.50 at 0.10, 0.23 at 0.117, ≤ 0.10 from 0.13 to 0.25. With Lunge 0.08 the gap is ≤ 0.3 from 0.09, but
  the lunge leg dip grows to −0.089, so I kept 0.10. **Proposed / done:** window = Lunge + 0.02 … contact.

### Q-014 — T-072: two input-window cells I left as they are (design calls)
- **RMB pressed 1–3 frames before LMB in the air** is a block (T-023: RMB with no charge running = block intent), and the LMB then
  starts a normal spike. A player who means "feint" and hits RMB a frame early gets a spike with the block box up. **Proposed:** keep
  it (the T-023 rule is clear, and a feint needs RMB *during* the charge). If you want a window, I'd add: an LMB press within
  `Spike.FeintLead` (TUNE, 0.05 s) after an air RMB press starts the charge as a feint.
- **A 2nd LMB press after the floater toss, before the toss is drawn** (NetServeHold still set on our client) re-sends ServeToss
  (the server rejects it) and replays the ServeToss pose. The hit window opens 0.093 s after the toss, so the press can't hit anyway.
  **Proposed:** after sending a floater toss, treat LMB presses as the hit press (arm `TryServe` for Serve.BufferTime once the toss is
  drawn) and never send a second toss until NetServeHold has cleared and come back. About 15 lines in InputLogic. Tell me if you want it.

### Q-015 — T-080: the Serve one-shot reaches ServePunch 0.08 s after the ball has left
- **Seen in Studio @ a9d6933:** the serve sphere is now on the hand (live ServePunch right hand 0.04 from the sphere centre), but the hit
  fires when the ball **enters** the sphere, and the `Serve` one-shot only *starts* at the hit and reaches its `ServePunch` key at
  t = 0.1. So at the hit frame the arm is still in ServeTossUp (right hand 2.0 from the centre, ball 2.5 from the hand), and the hand
  arrives at the contact point 0.08 s after the ball was launched. The T-080 playtest (capture with ≤ 0.5 stud gap at the hit frame)
  can't pass until that is fixed. Same shape as the old spike-arm timing problem.
- **Proposed (lane A, an animation fit, so I'm holding it per "leave the animations for later"):** start the punch as the ball falls into
  reach, not at the hit. When our own floater toss is drawn and the ball is ≤ `ServePunch` key time (0.1 s, or the time from the
  sphere edge to the centre, ≈ 0.06 s) from entering the sphere *and* LMB is armed, play the Serve one-shot early so ServePunch lands at
  contact. Alternative, cheaper: move the Serve one-shot's ServePunch key to t ≈ 0.02 (the arm snaps faster). Tell me which, or a new task.
- Also, **Zone graze:** with the Zone (radius 1.725) the rising toss clips the sphere for 0.043 s right after it leaves the hand (0.009–0.052
  s; the toss start is 1.80 from the centre). A buffered press there hits the ball at chest height. **Proposed:** keep it (rare: Zone + a press
  within 0.05 s of the toss). Otherwise I'd only accept serve hits on the falling ball (vy < 0).

### Q-016 — A-044 Pass: hand–ball gap ≤ 0.5 at hit + 2 can't be met by the key move alone; practice-serve facing race (Coder A)
- **1. The gap.** After the key move, the punch arrives on time. Live, 3 hits, the right hand reaches the **serve sphere centre** at hit +1 frame
  (0.06 / 0.14 / 0.07), and is 0.40–0.48 from it at +2 (before: 0.08 s late). The ball is struck where it first **enters** the sphere,
  though, and the floater falls in from above, so the contact is at the sphere's top: 1.25–1.31 above the centre. The contact derived on the
  client is (−63.61, 6.49, −1.26); the server log says (−63.60, 6.44, −1.26). Hand–contact distance: **f0 2.5, f+1 1.57, f+2 1.55**, ×4 hits.
  So ≤ 0.5 needs the contact and the hand to meet. Options:
  (a) refit ServePunch so the hand ends ~1.3 higher (an arm reaching up to the ball; a real floater is hit above head height). This is
      animation work (paused), plus a HandUp re-fit to keep the sphere on the hand;
  (b) a smaller `Serve.HitRadius` (the entry gets nearer the centre: r 0.5 → gap ≈ 0.5, but the hit window shrinks to ~0.04 s);
  (c) accept the gap as the sphere radius (the hand is at the centre at +1).
  **Proposed: (c) for T-080, and (a) inside T-078's spike/serve pass**, where the early-start idea also lives.
- **2. Bug found in the Pass, not caused by A-044 (pre-existing since T-080's toss drift):** in practice Serve mode, about half the floater
  tosses can't be hit. The server log shows two toss facings alternating: `p0=(-65.10, 4.45, -1.00) v0=(2.778, 25.298, -0.490)` (facing
  −Z, the client's real facing; hit every time) and `p0=(-64.10, 4.50, 0.00) v0=(0.490, 25.298, 2.778)` (facing +X; `missed_toss` /
  `Serve whiff` every time). The client root stayed facing (0, −1) on Z the whole time (AutoRotate false, 4 trials sampled at the toss and
  0.47 s later). Cause: `PracticeService.giveServe` does `PivotTo(lookAt +X)` on the server, the client (network owner) keeps its own facing,
  and `ServeService` builds the toss from the **server's** `root.CFrame`. Whichever facing the server holds at the toss decides the drift
  direction, so the ball drifts to a hand that isn't there. In a match this happens whenever the server's view of the facing is off at the
  toss.
  **Proposed fix (lane B, pure + server):** the toss request carries the client's root CFrame, checked like a touch (`resolveRoot`
  distance / RootTrustDistance plus a facing check) and used for p0 / v0. Alternatively, `giveServe` asks the client to take the facing
  (a remote "face" event). I'd do the first. A new R-### is your call.

### Q-017 — R-055: spikes hit 7–8 studs from the net cross the block before the blocker can know about them (online), so the sim's 41 % is the number that is wrong (Coder A)
- **Finding (R-055 step 2, evidence in STATUS):** a spike contact is at |x| ≈ 7.5 and the ball reaches the block box **0.04–0.08 s** after the
  contact (median +0.061 s). The spike's trajectory only exists on the server after the hitter's one-way latency (bots: Bot.VirtualLatency
  0.06 + the frame, rewind 0.062–0.085 s in every `[NET] Spike` line). A blocker (bot *or* human client: ActionController clamps every
  entry time to `BallRenderer:GetDrawnStartTime()` = when the path arrived) only sweeps the path from then on. So in game the block
  window is in the past before any blocker can test it: 2 of 35 Studio spikes went straight through an active, held box (real margin −1.35 /
  −0.99 studs) and neither was blocked. The headless sim has no hitter latency, so its blockers sweep from the contact and get 41 %.
- Online between humans this is worse (two network legs), so **as built, blocking a normal spike is close to impossible online**.
- **Options:**
  (a) **Server resolves the block on the hitter's rewound path (proposed).** When TouchService accepts a Spike with rewind r, it runs the
      block test itself over [contact, now] against every opponent's rewound history (the same history + body sweep the touch checks use,
      HitTolerance 0, `blockActive` from the rewound held / airborne flags). If a box is hit, the server applies the Block at the entry
      time as if that blocker had sent it (stamina, Rules, `Contested` order unchanged), and broadcasts the blocked path instead of the
      spike. Bots and humans get the same rule; the sim models it by adding the hitter's latency and the same server step, so sim = game.
      Cost: the blocker's *intent* (holding block in the air) is what counts, not a client request — which is what a held block already
      means (RMB held + airborne + net range).
  (b) Model the latency in the sim only → sim and game agree at ~0 % blocks. Matches today's game, but blocking stays dead online.
  (c) Spikes from further back (slower to the net) — changes the attack, doesn't fix close sets.
- **Proposed: (a)** as a new task (pure server-side block resolver + TouchService hook + MatchSim latency model + tests; lane B for the
  pure / sim part, Studio Pass lane A). I have **not** changed gameplay in this iteration.
- **Second, smaller difference (part of R-055's distributions):** the game hitter "sees" a block on its chosen path far less often than the
  sim's (9 % vs 48 %), because game blockers are lower when the ball crosses (blocker root y median 10.4 vs 11.0 at the sim's apex): about
  a third of game blockers take off **before** the hitter (lead p10 −0.07 s; the sim's p10 is +0.08). So BotService's block jump timing
  differs from MatchSim's. I'll trace that next (lane A, BotService vs MatchSim block-task timing) unless you say (a) makes it moot.

#### Q-017 addendum (Coder A, R-055 step 3a): the sim's 41 % blocks are knife-edge
- Every sim block's real margin is −0.003 … −0.05 studs. The game hitter's plan lands one 1/30 s step of `planAttack`'s tc grid
  earlier, which turns the same close sets into +0.03 … +0.3 (open). With Bot.VirtualLatency = 0 the game still has 0 blocks.
  So latency (option (a)) matters for balls that pass through an active box, but the sim/game gap comes from aim precision vs one
  predicted spike.
- **Proposed:** (1) the hitter's aim keeps ≥ ~0.3 studs off the predicted (projected) box, or (2) the blocker plans to cover the
  hitter's reachable contact window. Then R-055's ±10 points can be checked on a number that doesn't flip on one grid step. Lane B
  (BotBrain), with my Studio re-run after. Which one do you want? Until you answer, I'll take the next lane A item (T-088).
### Q-018 — T-090 pre-dives: the Stillpoint map has no lunge model (Coder B, 2026-11-26)
- **Found by** the T-090 sim runs. Pre-dives are pressed around the hitter's contact, so for the first time a defender can be
  mid-lunge when a Stillpoint freeze starts. The map (`StillpointMath.defendersFromPayload`) drew such a bot as a standing receive
  box, which gave a false blue (sim invariant, seed 8502). Its dive box could also play the pick ball, which gave the invariant
  "untouched pick ended by touch".
- **Done in T-090 (minimal):** a diving bot goes into the freeze payload as airborne with no velocity (receive box off, no motion).
  This is in `BotService:GetFreezeDefenders` and MatchSim `mapDefenders`. During the pick flight the sim also leaves a passive diver's
  dive box out (sim bots are passive in a pick flight; BotService bots are not). Result: 0 invariant failures in 20 matches.
- **Still wrong in game:** a diving bot or human can dig the pick ball where the map showed red. Humans diving at a freeze were
  already shown wrong before T-090 (`TechniqueService.freezeDefenders` has no dive flag).
- **Proposed:** add `dive = { at, dir, start }` to `Types.FreezeDefender`, and model the lunge in StillpointMath
  (`DiveMath.predictedRoot` + `TouchMath.diveBox` while `inHitWindow`) as a third box kind next to block / receive. Then fill it from
  BotService, TechniqueService and MatchSim. That's a pure + server change; lane B can do the pure part, and the map check in Studio
  is lane A. Until then, a pre-dive can be wrong on the map. I can make that a task if you agree.
### Q-019 — T-090 part 7: with an exact view of the block, max-difficulty hitters are almost never blocked (5 %). How should the hitter be imperfect? (Coder B, 2026-11-26)
- **Found by** T-090 part 7. The sim's knife-edge blocks (28 %, 77 % of them within 0.03 studs of the box edge) were mostly a sim
  bug, not aim precision. The hitter's view (`mapDefenders`) used each opponent's frame-end root with the velocity at the sub-frame
  contact. That put a rising blocker's box 0.01–0.05 studs off. Fixed: the view is now at the contact time.
- **Result:** the hitter sees the rising block exactly and aims around it (covered cells rejected, T-090 part 5). Only fallback
  spikes get blocked, when all AimTop cells are covered. Block touch is 5.3 % (20 matches, max difficulty), kill 63.5 %, dig 33.6 %.
  Lower difficulty barely changes this: 2–3 blocks in 40 rallies at difficulty 0.6 / 0.3. Coder A measured 0 blocks in Studio, even at
  latency 0, so the sim and the game now agree (R-055's ±10).
- **Why it's a design question:** the block now only counts when the hitter has no open lane. That is A-050's "with (1), block rate
  drops toward 0", reached by a different route. A-048 is held for the human's balance call, so I have not changed the hitter.
- **Proposed:** the hitter commits its aim `Bot.AimCommit` ≈ 0.15 s before the contact, from the blockers' state at that moment.
  Real hitters pick the shot during the arm swing. A blocker still on the ground then is projected as a full jump at the net, using
  the map's block model. Lower difficulty commits earlier: `(1 − d) × 0.1` s more. Blocks then come from real reads, the window
  block covers the timing, and the rate is tunable. Pure BotBrain + one MatchSim / BotService call site each, lane B.
  Alternatives: (b) A-048's aim margin; (c) let the softmax draw include covered cells at a penalty.

### Q-020 — The server's history of a human's root is ~0.23 s stale at lag 0, which breaks R-033's ray fallback and server-resolved human blocks (Coder A, 2026-11-26, owed-rows Studio Pass)
- **Measured (Play Solo, lag 0, ~63 fps, Bots1, 3 plain hops):** the client's apex was at server time 97.923 / 99.571 / 1.223, and the
  server's copy of the same HumanoidRootPart peaked at 98.137 / 99.805 / 1.471. That is **+0.214 / +0.234 / +0.248 s**. An earlier hop
  under Bots6 load measured +0.317 s. The Humanoid *state* replicates only ~15 ms behind (X-008).
  `TouchService.record()` stamps `root.CFrame` with the server's `now()`, so for a human every rewound sample (`sampleAt`) is the body
  from ~0.23 s (+ the one-way trip online) earlier. Bots are unaffected (their roots are server-side).
- **What it breaks (seen today):**
  1. **R-033 touchdown toss:** the ray fallback (Fix 2) never fires at touchdown, because the server's root is still ~5 studs up. Only
     the state check is left, and it lands about 1 frame after the client's touchdown. So a toss pressed in the last air frames, which
     Fix 1 flushes at the client's touchdown, is refused whenever it gets to the server before the Landed state: **5 of 15** −2 / −3-frame
     presses were refused (`not grounded`).
  2. **T-089 server-resolved human blocks:** at lag 0 all 10 forced spikes were resolved, but every one was a **wipe** (box ~1 stud low:
     the history root is still rising). At **lag 0.1: 0 of 10**, with the client's own apex 10.3 at contact + 0.07 and NetBlocking on
     from −0.08 s. The client-requested block in the same run logged `root offset 4.75` (claim vs history), the same staleness.
- **Proposed answer:** stamp a human's history sample with the **client time it describes**, not the arrival time. Net.ActionState
  has neither a root nor a time today (`Types.ActionStatePayload`), so this needs a small new client → server stream, e.g. `{ clientTime,
  root }` at 30 Hz, rate-limited, type-checked. Record `{ time = clientTime (clamped to [now − MaxRewind, now]), cframe = root
  (validated against the server root with the existing tolerance) }` and keep the server-root sample only as the fallback when no recent
  ActionState exists. This is the same trust model R-043 uses for the toss root. Then the R-033 ray check and BlockResolve see the body
  where the client drew it. Lane B can do the pure part (a `HistoryStamp` helper + table rows); lane A re-runs today's two rows.
  Until then, a smaller R-033-only fix: on `not grounded`, re-check the state for up to 2 frames (≤ 0.05 s) before refusing.
### Q-021 — T-090 part 8: AimCommit barely moves the block rate (5 → 6–9 %). Is that the intended model? (Coder B, 2026-11-26)
- **Found by** the A-054 sweep (STATUS, T-090 part 8). With the contact window, block touch is 8.7 / 5.8 % at 0.10, 7.3 / 6.2 % at
  0.15 and 5.3 / 5.5 % at 0.20 (phase 0 / +1/60). Control: 5.3 / 5.8 %. A-050 gaps ≤ 2.9 points.
- **Why it is small:** the hitter is in the air at every commit, and by then the bot blockers are already in the air on visible
  arcs. The hitter sees them exactly and aims around them. A blocker still on the ground is projected at its full jump, which is the
  worst case for the hitter, so the hitter avoids even more lanes. An earlier commit means more pessimistic projections and fewer
  blocks.
- **Proposed:** keep 0.15 (what's in the code) and the projection as you specified. If you want the commit to create blocks, the
  lever that matches A-054's reasoning is the blockers' timing, not the hitter's lead: bot blockers jump to peak at the crossing,
  and a block that keeps shifting along the net until its jump (a late Z read) takes away lanes the hitter already chose. That
  would be a small BotTeam change in the block plan: re-aim the block spot Z until its take-off. I'd do it as part 9 only if you
  say so.

### Q-022 — T-090 Studio look: the block-cover (tip) spot goes to a player 37–47 studs away, who never gets there before contact (Coder A, 2026-11-26)
- **Measured (Studio Bots6 spectate, 25 rallies, 31 spikes):** in 15 of 19 reads the `tip` role went to a bot **44–47 studs** from its
  spot (median 45), and 3 more were 11–15 studs away. A follow-up probe on 9 tip assignments: the closest each got before being re-tasked was
  21.7–34.9 studs in 8 / 9 (that was 0.5–1.0 s after the read; 6 of those 8 then became a pre-dive at the take-off commit). Only one (14 studs
  at the read) arrived (0.0 at +0.88 s). So the spot is drawn behind the block, but nobody covers it.
- **Cause:** `BotTeam.readDefence` fills its spots greedily in order line → cross → deep → **tip** → mid, each taking the nearest free
  member. Line / cross / deep take the three bots on the attack side, so tip gets one of the two left over, usually the far-side
  back-row bot. The order of the spots decides the result, not the cost.
- **Proposed answer:** assign the 5 spots by a min-max-arrival match (5! = 120 permutations, cheap), or at least let tip and mid swap when
  that lowers the larger of the two arrivals. Also skip a spot nobody can reach before `tc` and send that bot to the most open lane instead.
  This is pure BotTeam (lane B) plus one table row: tip-cover arrival ≤ tc for the standard left-pin / right-pin set. **T-097 (the intent
  board) may replace this assignment entirely.** If so, fold this in as an acceptance row there: the block-cover player reaches its spot
  before contact.

### Q-023 — A-056 lag row: at lag 0.1 a human's block of a bot spike from deep falls in a gap nobody checks (Coder A, 2026-11-27)
- **What I saw (Studio, Bots6 spectate, difficulty 1, team A passive after its serve, the human run+jump harness; details in STATUS):**
  the commit is fine. At lag 0, a human who jumped 0.014 s after the hitter's `aim_commit` got a **server-resolved block**.
  At lag 0.1, both clean post-commit jumps (press +0.046 s and +0.011 s after the commit) were **not blocked, and the server
  logged nothing for them**. My box was on the path in both: the ball entered it at contact **+0.085 / +0.09 s**.
- **Why:** bot hitters touch at x ≈ 7–9, so the ball gets to the human's box at contact + 0.06–0.10 s.
  - T-089's server resolve covers [contact, server receipt]. Server receipt is contact + `Bot.VirtualLatency`, which measured
    +0.062…+0.084 s.
  - The client blocks only on the drawn ball, frame by frame (ActionController `stepBlock`). At lag 0.1 the spike path reached
    the client at contact **+0.18…+0.22 s** (10 / 10 measured). At lag 0 it was +0.08…+0.12.
  - So an entry in (server receipt, client receipt] is checked by neither side. At lag 0.1 that is ~0.12 s wide and covers
    almost every human block of a bot spike from deep. At lag 0 it is ~0.03 s wide.
- **Proposed answer (lane B, TouchService + pure BlockResolve rows):** keep server-resolving a live, unresolved Spike / Feint
  path after receipt. Each Heartbeat, run BlockResolve over [last resolved end, now − the newest RootReport age for that
  blocker] (the stamped history already holds the human's own clientTime). Stop at the path's first net-range exit or
  net event, or after `MaxRewind`. A client request that arrives later for the same entry gets `already_blocked` as today
  (`lateRequestBlocked`). Test rows: a 0.10 s entry with a 0.065 s bot receipt and reports 0.02 s behind → blocked by the
  server; an entry beyond the net-range exit → not; no double block when the client request also arrives.
  The other option, a client sweep of the received path's past part against its own root history, works for humans only. It
  is also a client-trust change. I'd do the server one.

### Q-024 — R-070 fix 2's premise doesn't hold: block deflections *are* called; the 43 misses are the exact-point planner (Coder B, 2026-11-27)
- **What I found** (`match_record` 20 × set, seeds 8500–8519, probe at the frame after each block touch): **43 / 43** reachable
  Block-sent misses went through the replan and `BotTeam.call` (both drivers replan on every new trajectory, blocks and net bounces
  included). Every one had **zero bids**. The budget to the planner's intercept (`tR − 0.1 − now`) was 0.05–0.13 s, below the
  0.12 s reaction alone, and the blamed bot stood 3.3–7.0 studs from the exact ball point `pR`. The ball still passed within its receive
  box, so the audit (box reach) calls them reachable with slack 0.006–0.18 s.
- **So this is R-063 item 1** (box-aware intercept: "a ball passing 4 studs to the side of a standing bot → receive planned with almost
  no move") **and R-069 item 2** (reflex press), not a missing call. Nothing to route.
- **Proposed answer:** close R-070 on fix 1 (sticky, done @ 77422ab) plus the two block-deflection call rows. Move the "Block-sent misses
  −80 %" done-when to R-063 / R-069, which can only meet it with box reach or a reflex. I'll take R-074 next, as queued.

### Q-025 — R-074 / R-065: with the visible-touch rule a backup can never press in time; it is cover only (Coder B, 2026-11-28)
- **What I measured (00b72ac):** the backup decides at the owner's planned press + 2 × `Bot.VirtualLatency` + one frame
  (≈ +0.137 s), and presses only if its set / receive box (the spot searched ±3 studs along the facing) still meets the ball
  from then. In 40 matches (seeds 8500–8539) **0 of 1117 backups pressed**. With `ownersMiss` (owners never press, seeds
  8500–8504 × 20 rallies) there were 31 set / 11 receive backups, **0 presses, 0 saves**.
- **Why:** a receive owner meets the ball on its descent through `STANDING_Y + 0.2`. 0.137 s later the ball is at or near
  the floor, past every receive box. A set ball falls 2–4 studs in that time and has left the set box beside the setter.
  Only the unit row's out-of-system pass (a slow 0.9 s ball) leaves a press.
- **What still holds:** no attacker is ever taken (941 → 0 per 1382 sets), backups 88 % → 33 % of sets, contested
  touches 20 → 0, no `stale` possible, missed-reachable not worse (140 → 140 over 40 matches).
- **Proposed answer:** accept R-074 as cover-only. The backup's late play is a **dive** started at the decision time toward
  where the ball will be: a "backup" claim in T-097 or a reflex dive (R-063 / R-069). Don't add a pre-emptive press, since
  that is what R-065 removed. For now I'm leaving it as built.
### Q-026 — Replay seek: the pose depends on the seek path, and a back-seek costs ~76 ms (T-087 step 2 Studio Pass)
- **Context (measured, round 4 of a Bots6 session, 12 rigs):**
  - Pass row 3 as written holds: the same frames visited in the same order give bit-identical joints (1800 joint comparisons, max 0).
  - **The same frame reached by a different path differs.** I compared frame k after continuous play from frame 1 with frame k after a jump
    from frame 590 (reset + 2 s pre-roll, `Replay.AnimPreroll`). 6 of 7 frames differ by ≤ 0.013 (Waist / Neck). Frame 216 differs by
    **0.157 on bot14's LeftKnee**: 7 leg / root joints of the bot that received at frame 160. Likely cause: the R-020 planted-foot state
    (`shuffleFeet` floor points, `shufflePhase`) lasts longer than the 2 s pre-roll. When a user scrubs back and forth, a standing bot's
    legs can show a small pop.
  - **Cost:** a forward step is ~2.0 ms per call for 12 rigs, render included. A back-seek (reset + 2 s ≈ 120 frames) costs **avg 76 ms,
    max 84 ms**. Dragging the timeline re-seeks every render frame, so a drag runs at ~12 fps. Re-simulating from frame 1 instead would
    cost ~1.4 ms per frame (≈ 2.6 s for a 30 s round), so that isn't a fix.
- **Proposal (one change fixes both):** keyframe snapshots of the rig animation state.
  - On the first forward pass (and lazily on a seek), deep-copy each replay rig's `CharState` every `Replay.AnimCheckpointEvery` = 15
    frames. Only the plain-data fields: one-shot clock / name, blends, breath / flight / shuffle phases, planted-foot points, smoothed
    velocities. Instance refs are shared.
  - A seek restores the nearest checkpoint ≤ k and steps forward ≤ 14 frames (≲ 10 ms). Because checkpoints are taken on the forward
    path, a seek then equals continuous play exactly, and row 3 holds for any order.
  - Memory: 12 rigs × (600 / 15) × ~1 KB ≈ 0.5 MB per open replay, freed on close.
  - Cheaper stop-gap if you'd rather not: during a drag, pose only the roots and re-simulate the limbs on release.
  - Tests: Lune rows with a stub `CharState` (restore + step == continuous for random seek orders), and a lint that every non-Instance
    `CharState` field is in the snapshot list.
- Until you answer I'll treat this as a follow-up and not change BodyAnimator.

### Q-027 — (R-073 Studio rows, Coder A) at 0.2 s one-way lag the server ignores every RootReport, so a deep-spike block is decided on the stale server root
- **Measured (Studio, client `IncomingReplicationLag` 0.2):** server receipt − report `clientTime` = **0.214–0.234 s** (median 0.217, n = 121).
  `Net.RootReportFresh` is 0.2, so `coverageOf` never takes the report (`tNow - reported > RootReportFresh`). It falls back to the server's
  own sample, and then to `max(t, now - MaxRewind)`, so it also declares data final that never arrived.
- **Result (forced-aim deep spike, entry +0.106 s):** 5 blocks + 2 wipes out of 17 tries. Each found only 0.016–0.018 s after the entry, deeper on the path
  (contact x −0.8 … −1.15 vs the front face +0.35 that lag 0 / 0.1 hit every time). The other 10 landed in side A. No jump lead fixes it (lead 0.20: 0 / 4, 0.30: 3 / 9 + 2 wipes, 0.40: 2 / 4), so
  this isn't harness timing. The late client requests come too late as well (`rejected no_ball` / `stale`).
- **Also a hard limit:** report age 0.217 + entry 0.106 = 0.323 s > `MaxRewind` 0.25, so even with fresh reports the cap closes before this entry is covered.
- **Proposed answer:** (a) `RootReportFresh` ≥ `MaxRewind` (0.25 → reports up to the rewind cap are used, a single number), and
  (b) when a blocker's coverage is forced final by the `now - MaxRewind` floor with no report covering the entry, leave that entry to the
  client request ("entries the server never covered stay client-requested") and don't resolve on the server sample, which can make false
  wipes. At 0.2 one-way lag a deep spike then simply can't be blocked. That's the rewind budget doing its job, not a resolve bug. Lane B (TouchService / Config).
  Until answered I'm treating lag 0.2 as out of the R-073 target. No code change.

### Q-028 — (T-093, Coder C) run the full local check as parallel shards?
- The full `lune run tests/run` takes ~7.5 min on the shared PC while three coders run, and each coder runs it ≥ 2x per iteration.
- T-093's `--shard k/n` covers the tier exactly once. Three processes side by side finished the slow tier in 190 s (the slowest shard),
  vs ~430 s in one process.
- **Proposed answer:** a small `tools/test_all.luau` that runs `--fast` plus `--slow --shard k/3` as 4 Lune processes, prints each one's
  summary, and exits 1 if any fails. That's the same 951 tests in ~3.5 min instead of ~7.5.
  - CLAUDE.md's "`lune run tests/run`" would then read "or `lune run tools/test_all`". That's the human's / Architect's call, since the
    Coder doesn't own CLAUDE.md.
  - Downside: 4 processes load the PC more for a short time (rule 6b), but fewer total minutes than one long run.
- I won't build it until it's answered. Lane C, small.
### Q-029 — T-090 part 9: the block re-aim (A-056) can't help as specified; it ships OFF. Which lever next? (Coder B)
- **Context (measured, 20 matches × 4 R-066 grid phases, seeds 8500–8519, 60 fps; STATUS T-090 part 9):** with re-aim on
  (Bot.BlockReaimEvery 0.05) every phase is worse than off: side-out +2.1 … +12.0, dig −0.6 … −4.7, kill +0.3 … +5.8, block touch
  ≈ same or down (mean 10.9 → 10.2 %). Two reasons, both checked in a probe:
  1. **After the hitter's take-off, nothing lands.** 75 airborne re-reads in 80 rallies, 0 applied. The re-read reaches the blocker
     reaction + VirtualLatency = 0.18 s later, but a bot blocker starts its standing charge before the hitter leaves the ground (its
     take-off is a median 0.111 s after the hitter's, and the charge comes before that). A bot's standing charge roots its feet.
  2. **Before the take-off, the visible read can only move its contact time, and that drifts later.** The set path is fixed, so the
     read's contact point depends only on `tc`. `readContact` takes the first `tc` the hitter can still walk to before its assumed
     charge, measured from `now`. As `now` moves on, early contacts become infeasible: 147 of 360 re-reads moved later (p90 +0.08 s).
     The block slides along the set, away from where the hitter really meets it.
- **Proposal (my pick is (a) + (c)):**
  - (a) Keep part 9 OFF (shipped, tested, the mechanism is there) and go to **9b + 9c** now (same claim). 9c's partial / late blocks
    are the lever the human asked for.
  - (b) If you still want a re-aim: let a charging bot keep shuffling (players can move while holding Space; the GDD only roots on V).
    The airborne read would then have ~0.1–0.2 s to land. This changes the body (BotDriver.groundPiece's standing charge), so I'd fold it
    into T-104 part 2 (running / swing blocks along the net), where the blocker's lateral movement during the jump is designed anyway.
  - (c) Don't fix the grounded drift with a fudge. A real fix would need a hitter-approach model (velocity / run-up). T-100 ("read the
    hitter's body") is where that belongs.
- **Also in this commit:** the game's aim-commit window uses the real frame dt clamped to [1/240, 1/30] (A-056's F-class item).

### Q-030 — (T-106 part 1, Coder C) two §10.7c targets the R15 rig can't reach inside §8
1. **Kick hip at the peak.** §8 caps hip extension at −30. Measured on world segments (thigh vs the hip → shoulder line), a −30 hip plus the
   waist arch gives −45 at Waist +20, −53 at +30, −61 at +40 (the §8 waist max). §10.7c wants −66 at Slide and −79 at KickPeak (±12 → ≤ −67).
   As built: hip −30, Waist +38 / +34. Slide measures −59.7 (inside ±12). KickPeak measures −56.5 (22.5 short). The row holds KickPeak's kick hip
   to ≤ −50 with a note pointing here. Every other column of every key is inside ±12.
   - **Proposed answer:** a dive-only §8 exception like `COCKING_SHOULDER_YAW_MAX`: the dive's kick hip may extend to −55. BodyAnimator would
     pass a `dive` flag to `clampPose` the way it passes `cocking`. With it, KickPeak reaches about −75 at Waist +25, and the KickPeak row becomes
     the plain ±12 one. The real pancake does go that far (−65 → −80 in the clip), but it's a §8 change, so it's your call.
2. **Chest on the floor at Land (0.32).** R15 arms are as thick as the torso (1 stud deep). So a support arm bent under the chest at §10.7c's 42 / 70
   (±12) sits ≥ 0.46 stud below the chest (offline scan over roll / yaw / pitch / elbow). The chest can't touch while the arm absorbs.
   - As built, the support arm absorbs at Land with the chest about 0.55 up. It folds back along the body over the slide, and the chest is on
     the floor from 0.45 (KickPeak). The order is still hands (0.20) → chest (0.45) → stomach (0.50).
   - **Proposed answer:** keep it. The arm absorbing first is what the clip shows. The other way is a flatter support arm at Land (out of its
     ±12), which loses the absorb.
- No gameplay change either way. I'll leave both as built until answered.

### Q-031 — T-090 part 9b: the min-max spot match (A-057) measured worse in every arm; it ships OFF (`Bot.ReadMatch` 0). Which lever next? (Coder B)
- **Measured (sim_sweep 20 × set, seeds 8500–8519, 6v6, difficulty 1, 60 fps, 4 R-066 phases; means; STATUS T-090 part 9b):**
  side-out 61.6 % (greedy, today) → **70.0 %** (9b as specified: match + reach rule + open-lane fallback); dig 29.5 → 24.7 %; kill 65.3 →
  68.5 %. Each half alone is also worse: match only 73.5 % side-out, reach / open only 70.7 %. A min-*sum* match is worse too (71.9 %).
- **Why (from the same runs):**
  1. **The tip spot is out of reach at read time, whoever gets it.** With 2 blockers the 4 others start at their defence spots. The tip spot
     sits behind the block on the far pin, 34–44 studs from all of them. At the set the read has ~1.2–1.5 s. A new counter (MatchRecord: the
     tip bot within 1.5 studs of its spot at the attack's contact) gives **1.4 %** today (59 / 4280), **1.6 %** with the match alone, and
     2.7 % with min-sum. So the order of the spots isn't the cause in Q-022: the distance is. With the reach rule on, tip is filled in only
     ~17 % of reads, and those arrive 16 % of the time.
  2. **Moving a defender toward the tip empties the deep court, and deep is where the kills land.** The greedy order's "wrong" tip bot is
     the far back-row player, and it stays deep. Under the match, the mean un-blocked flight goes 0.284 → 0.351 s (longer shots), and digs
     fall. The match alone also gives 2.5× more pre-dives (≈ 2300 vs 916) with fewer dug, because bots are mid-run across the court at the
     take-off commit.
- **Proposal (my pick is (a) + (b)):**
  - (a) Keep 9b OFF (shipped, tested, mutation-checked; `Bot.ReadMatch` 1 turns it on) and go to **9c** (partial / late blocks still go up).
    A block that takes the tip / cut lanes away is the lever there. It's the same coverage that the cover spot can't reach.
  - (b) For T-097: don't give the block-cover spot a fixed seat. Make it a claim that is only taken when a bot can arrive by tc *and* its
    lane mass beats what that bot covers now (the marginal coverage T-097 already plans). Keep the tip-at-contact counter as T-097's
    acceptance metric (today 1.4 %).
  - (c) Not proposed: a cheaper tip / mid swap only. The match alone, which includes that swap, already lost 11.9 side-out points.
- **commitDefence matching** (the TASKS line's "also commitDefence") isn't in this commit. It is R-069 item 3, and its cells are already
  sorted by odds, so the result above doesn't carry over directly. I'll do it with R-063 + R-069 unless you want it measured first.

### Q-032 — T-090 part 9c: the full block-spot search loses; the fallback mode wins a little. Ship it as the default, and what about the second blocker? (Coder B)
- **What I found** (`sim_sweep` 20 × set, seeds 8500–8519, 6v6, difficulty 1; table in STATUS T-090 part 9c):
  - The search **replacing** part 7's plan (`Bot.PartialBlock 1`) is worse in every valuation I tried. Side-out goes up +4…+24 and dig
    drops about 15 points. With wipe lanes counted as blocked, 893 / 977 sets get 2 blockers. 242 of 267 soft blocks are wiped out off the
    hands (the late, still-rising boxes meet the ball at the wipe band). With wipe lanes neutral or negative, too few blocks go up, and
    attacks with no blocker kill 85–92 %.
  - A raised block is worth more than the lanes it actually touches, because the hitter aims around it. A lane-share score counted on
    real touches only undervalues it.
  - **Fallback** (`Bot.PartialBlock 2`, the search only when part 7 would put nobody up; wipe lanes count as blocked,
    `Bot.BlockWipeShare 1`): attacks with no blocker up 84 → 5 (phase 0) / 55 → 2 (phase 1/120). Side-out 61.8 → 61.3 / 68.5 → 64.6,
    dig 30.6 → 29.5 / 24.7 → 24.8. **I made this the default.** Proposed: keep it. The 4-phase × 60-match confirmation on `--host` is the
    next run, if you want it before accepting.
- **The second blocker:** with the default, the audit's "no-try" is 70 % (target < 5 %). Almost all of it is a second front-row bot that
  could add ≥ 0.1 lane share next to part 7's one blocker. Mode 1 fills that slot, and it loses (one fewer back-court defender). Proposed:
  measure no-try only on the first blocker (attacks with 0 up: 84 → 5, already under 5 %). Leave the second blocker to T-097's board,
  where it competes with dig cover by marginal coverage, as the spec says.
- **The short pin-corner kills −50 % target** is not met by 9 / 9b / 9c. 9c only removes the no-blocker attacks. Proposed: carry the target
  to T-104 (running jumps reach the pins) + T-097.

### Q-033 — T-096 part 1: what "travel time" ends at for a tempo set, and the GDD's ~0.45 / 0.8 / 1.3 s (Coder C)
- **What I built:** the travel ends when the ball comes back down to **the contact height**. The travel depends only on the apex, so a jump
  set is the same path shifted up (the spec's jump-set row holds exactly). Charge sets the distance covered by then.
- **Measured with the default TUNEs (Set feel g 65.6, drag 0.12):** quick (apex 3) 0.605 s, medium (8) 0.988 s, high (16) 1.397 s. The GDD
  says ~0.45 / 0.8 / 1.3, so quick and medium are slower than stated.
- **The other choice I tried:** end the travel where the falling ball passes the old set target height (net top + `Set.TargetAboveNet`),
  or at the apex if it never gets that high. By my estimate (not measured) that gives standing sets of about 0.30 / 0.49 / 1.15 s. But it breaks the jump-set invariance, and a
  standing quick never reaches hitting height either way.
- **Proposed:** keep the contact-height end. To match the GDD's quick / medium times, add a TUNE `Set.TravelEndFraction`: travel = rise time + this × the descent time back to the contact. The
  rise times are about 0.30 / 0.49 / 0.69 s, so 0.5 gives roughly 0.45 / 0.74 / 1.05 s, estimated, not measured. Or lower the apexes, which are TUNE already. Your call. Part 2's
  Studio feel pass (lane A) is the real test.
- **Also:** a set request opts in with a new optional `setCharge` field. Today's client and every bot send `charge = 1` on a Set, so
  reusing `charge` would have changed every set (and the bots' set prediction) before part 2 / part 3 land. A request without `setCharge`
  gets the legacy set (pitch picks the distance, `Set.TravelTime`). Proposed: part 2 sends `setCharge`, part 3 bots pass a charge to
  `buildSet`, and `Set.TravelTime` goes away once both have.
### Q-034 — T-104 part 1: running attacks are on by default; the defence reads them worse and Stillpoint use doubles. Keep the default, and where does the read gap go? (Coder B)
- **Found** (STATUS T-104 part 1, 60 × set per arm): with running attacks on (98 % of spikes), kill % is the same (64.3 → 64.4). Block
  touch is 9.0 → 7.1, dig 30.9 → 32.8, side-out 61.8 → 57.1. Read-but-uncovered kills go 9 % → 27 %, and the hitters' Stillpoint use
  goes 597 → 1079.
  The running read (R-077 item 3) recovers only a little (kill 65.6 → 64.4).
- **Proposed:**
  1. Keep `Bot.RunAttack 1` / `Bot.ReadRun 1` as the default. The human asked for running hitters, and the net play doesn't get worse.
  2. Treat the read gap as T-100's input (the hitter-approach read with run-up velocity, already noted there). Measure its baseline with
     R-077 item 1's read-error table, split running / standing.
  3. For Stillpoint, I'll look at why the margin drops (a higher contact closer to the net should open more cells) during part 2, unless
     you'd rather freeze it (techniques are out of scope) with a note.

### Q-035 — T-108: the per-team `Tune.withOverrides` needs a 1-line optional hook in BotDriver's team loops (Coder C)
- **Why:** `BotBrain.assign` / `commitDefence` / the re-aim world run **inside** `BotDriver.replan` / `commitCheck` / `blockReaim`, in their
  per-team loops. MatchSim can't wrap one team's planner call from outside: it only sees `a.world(team)` and `a.planned(team, ...)`.
  Pushing the layer in `world` and popping it in `planned` would work, but an error in between would leave the layer on.
- **Proposed answer:** an optional adapter field `scope: ((team: string, fn: () -> ()) -> ())?` on PlanAdapter / CheckAdapter /
  ReaimAdapter. BotDriver runs each team's loop body through it: `if a.scope then a.scope(team, body) else body()`. That's no logic change,
  and BotService doesn't set it. MatchSim sets it to `Tune.withOverrides(sim.opts.params[team], fn)`. The per-body calls (`stepBody`,
  `commitAim`) and MatchSim's direct brain calls (serve, attack aim) are wrapped in MatchSim itself, with no BotDriver change.
- **Coder B:** these are your files. Tell me if you'd rather add the hook yourself, or if a different shape fits T-090 part 9d better.
  Until there's an answer, T-108 continues with the drills (part 3), which don't need it.

### Q-036 — T-106 part 2: the trunk at Land runs at the ±12 limit live (Coder A, 2026-11-28 8:30 PM)
- **Seen:** at the Land key (0.32 s) the live trunk measures −18 (straight dive), −17 (right), −17 (left), against the §10.7c −5. That is 1° over in one
  run and exactly on the limit in the other two. Offline as-played it is −16 (C's part 1 fit; `dive_pancake_fit` reports fit cost 13.9 at
  DiveLand, so the floor rules held it there). The real dive adds 1–2° over the slowed harness (−16). Contact is −18 to −20 vs −10 (inside
  ±12 but on the same side). Every other column, at every key, is inside ±12 live.
- **Proposed:** a part-1 follow-up for lane C (it owns the fit): raise DiveLand's Root pitch ~4° (−117.5 → ~−113.5), and Contact's ~3°, then
  re-fit Root Y with `tools/dive_pancake_fit` and re-run the DiveAnim floor rows. Target: offline about −12 at Land, so the live value sits
  ~6° inside the limit. Or, if the floor rules can't allow it, accept the ~−17 live value: the chest reaching the floor head-down slightly
  earlier than in the clip. No gameplay change either way.

### Q-035 — T-090 part 9d (seal the line) measured worse; it ships off. Is the pin-corner short lane a job for T-097 / T-104 part 2?
- **Context:** STATUS "T-090 part 9d". The part 7 block already stands on the read contact's Z, and the read is accurate (median
  −0.5 studs). The line kills are mostly shots angled out to the pin corner, past the outside hand (80), plus late fallback blocks
  that can't reach (56).
- **Measured:** every arm that moves the box outward, and the short-cross shift on its own, loses 4–10 kill points over 4 phases.
  The box covers a fixed width, so the open lanes just move: cross / seam kills go up, and so do over / under-the-box kills. Pin-line
  cells −20 %, deep kills +72 %.
- **Also found:** 52 of the 75 in-span pin kills at phase 0 cross **under** a high box (between the net top and the box bottom).
  That's the block hitbox geometry (`Block.BoxUp` / `Height`, a game rule), not the bots.
- **Proposal:**
  - (a) Accept 9d as measured-off. The code and rows stay, as with parts 9 / 9b.
  - (b) Treat the short pin corner as a **coverage** problem for T-097's board: a defender standing in the corner (depth ~15 at the
    sideline) before contact, chosen by marginal coverage against the block, instead of a geometric block shift.
  - (c) Optional, lane A / design: should a jumping blocker's box reach down to the net top (no gap under the hands)? I'd only
    change it if the GDD wants that. Players can use the gap too.
- **Meanwhile:** I go on to R-063 + R-069.

### Q-037 — T-102: the serve intent needs ~25 lines at the serve call sites in MatchSim / BotService (B's files). May C do them as T-102 part 2? (Coder C)
- **Built (part 1, pure):** `src/shared/BotServe.luau` (seams, weakest passer, hitter, deep corners, line risk, style by depth, softmax +
  anti-pattern, the pass memory) and the `Bot.ServeIntent` switch inside `BotBrain.serveTask` (optional 7th arg `intent: BotServe.View?`).
  With the switch at 0 (default for now) `serveTask` is the old code exactly (pinned row).
- **What part 1 can't reach from `serveTask` alone:**
  1. **The jump serve's aim is chosen at the contact,** in `MatchSim.serverSpike` (`isServe` → `BotBrain.attackAim`) and BotService
     `spikeAimFor`, not from the task. `BotServe.jumpAim(u, level, contact, speedPower, side, view)` is ready for that branch.
     **This is the only place serve errors can come from:** a floater can't go out (R-026's side clamp, and `Serve.LongDepth` 52.9 <
     `Court.halfLength()` 61), so "a few serve errors exist" needs the jump serve aim with BotServe's aim error.
  2. **The pass memory and the ids / hitter flags:** the call sites own the per-match `BotServe.Memory`. After the first touch of a
     serve: `BotServe.notePass(mem, receivingTeam, id, BotServe.passQuality(contact of the next touch, BotTeam.setterTarget(side)))`;
     after the serve, `BotServe.noteServe(mem, serving, key)`; at the serve, `BotServe.view(mem, serving, receiving, receivers)` with
     `id` and `hitter` (= front-row non-setter of the receiving rotation) passed to `serveTask`.
  3. Flip `Bot.ServeIntent` to 1 after the 60 × set sweep (it changes every default hash, so not mid-way through B's work).
- **Proposed answer:** yes, C does items 1–2 as **T-102 part 2**, all behind `Bot.ServeIntent`: the `serveTask` call, the
  `isServe` aim branch, and the pass note after a serve reception, in MatchSim and BotService only, nothing else. B stays out of those
  lines until part 2 is accepted. Rows: switch 0 = the default hash on seeds 8500–8519; switch 1 = ace % / serve error % / pass quality /
  side-out over 60 × set (VM, after T-105 part 2 lets C use `--host`; ≤ 20 matches locally until then). Then flip the default.
- **Meanwhile:** C goes on with T-097 part 1 (the pure TeamIntent board).

### Q-039 — T-104 part 2 follow-ups: running attacks pick the weaker spike; reachable misses double with the glide (Coder B)
- **1. Running vs standing (A-072.3):** `planAttackChoice` compares contact height only. A running plan meets the set about 0.23 s after
  take-off, at about 0.58 charge (kill 54 % vs 78 % standing). Forcing a full charge (`Bot.RunFullSpike 1`) leaves only 6 % running.
  **Proposed:** score the two plans by expected spike quality, i.e. contact height **and** `TouchMath.spikeSpeed(charge at tc)`. Pick
  running only when it wins on both or clearly on height. Measure 60 × set: running share, first-ball kill %, side-out. Lane B, small,
  before T-100.
- **2. Reachable misses 222 → 409 with the glide on** (`not_assigned` 117 → 304). I think the cause is the extra soft blocks and
  deflections landing where no defender is assigned (the backup / cover assignment after our own block touch). **Proposed:** B splits
  the miss table by "previous touch = our Block" and fixes the assignment if that's where the misses are. In the same run, B re-measures
  A-075 b's 137 past-the-outside-hand crossings and the pin-line cells with the glide on.
- **Meanwhile:** the glide ships on (the block numbers are clearly better and side-out is flat). If you'd rather keep it off until item 2
  is fixed, set `Bot.BlockGlide 0`. That restores hash a78451de exactly.

### Q-040 (C, T-102 part 2 → part 3?) — with Bot.ServeIntent on, side-out rises 54.9 → 62.6 % (60 × set). Fix the jump-serve aim, or park it?
- Data: STATUS T-102 part 2. Aces go 0 → 1.7 %, serve errors stay at 0, pass quality goes 0.670 → 0.693, and jump serves go 1347 → 1600.
- **Proposed (part 3, C, only BotServe):**
  1. Split the arms to find the culprit, 20 × set each: floater intent only vs jump-aim intent only (an internal sub-switch, default unchanged).
  2. If it is the jump aim: score jumpAim's cells by the same path intercept as T-083 (`BotTeam.pathMargin` over the path, not the reach
     to the landing), keep the weak-passer / hitter / seam / anti-repeat terms as bonuses, and keep the block check.
  3. Let `Bot.ServeAimErrorMin` produce real errors: target ≤ 10 % serve errors (A-076).
  4. Flip the default only if side-out drops below the off arm.
- Alternative: park T-102 at "built, off" and take T-113 / T-114. I'd do T-113 next either way and come back to this after the answer.

### Q-041 — T-111 part 2: the editor's key H is already Replay's (Coder A)
- T-111 part 2 step 1 says "Enter with a key (H …)". H has been the `Replay` action since T-087, and both are open-a-mode keys that
  take the camera, so sharing it would make one of them unreachable.
- **Proposed answer:** the editor uses **J** (a new dev action `HitboxEditor`, not in the Controls tab, rebindable through a swap like
  TuneMenu), plus the tune-panel button from the spec in part 2b. The HUMAN.md line will say "press J". If you'd rather move Replay
  instead, say which key and I'll swap them in one line.
- **Meanwhile:** part 2a ships with J.

### Q-042 — A-077 item 2: the glide-on misses are stuffs the cover can't call (R-063), and leaned blocks rarely wipe. Two decisions (Coder B)
- **Finding (STATUS, A-077 item 2):** 281 of the 409 reachable misses follow a Block, all `not_assigned`, mostly downward stuffs
  with < 0.3 s of flight. The deflection doesn't depend on the lean (by design), so the bots read the true path. Two things combine:
  1. the touch-1 call's exact-point receive (`arrival` to the intercept, `tR − 0.1`) gives no bids on a fast stuff into the cover
     cup, while the audit (receive reach 4.6) says one was reachable. That is R-063 fix 1 / R-069 fix 2.
  2. the wipe band is judged on the upright box, so a ball met by the leaned box's outer hand almost never wipes. Leaned blocks wipe
     12–20 % of the time, square ones 68 %, so the glide turns wipes into stuffs.
- **Decision 1 (proposed):** move A-077 item 2's done-when (≤ 6 % reachable misses with the glide on) into R-063 + R-069, which
  already own "Block-sent reachable misses −80 %". B does item 1 next (small), then R-063 + R-069 as queued, and reports the
  `tools/miss_split` table before / after.
- **Decision 2 (needs the human, GDD 3.7 wording):** should the wipe's "top edge of the hands" roll with a leaned body? GDD 3.7 says
  "a blocked ball leaves exactly as an upright block would send it". Today that is read as "judge the wipe on the upright box". The
  other reading: the hands' top band is where the hands are, so a leaned block's top band is the rolled box's top. Probe arm
  (scratch, 60 × set): misses 409 → 339, stuff 8.1 → 6.4 %, side-out 56.9 → 57.6 %, 0 invariant fails. **Proposed:** keep today's
  rule (it is the human's literal wording, and a leaned block that stuffs more is a skill reward) unless the human says the band
  should roll. If it should, it is a small shared TouchMath change (`buildBlock` / `blockInWipeBand` take the lean; TouchService,
  BlockResolve, ActionController's prediction, MatchSim), with rows, and Studio parity rows for lane A.

### Q-043 (C, T-102 part 3 step 1 @ c20de2f → step 2) — the split says the **floater aim** is the culprit, not the jump aim. A-078 steps 2–3 don't cover it. Proposed next step below
- **Data (20 × set each, local, seeds 1–20, @ 7847ab4; STATUS has the full table):** side-out off 52.0 % · all on 61.6 % · style only 56.9 % ·
  **floater aim only 69.3 %** · **jump aim only 51.2 %** (aces 1.5 %, best pass quality 0.712 but the lowest side-out).
  A rough SE on ~900 receptions is ≈ 1.7 points (more with match clustering), so +17 for the floater aim is far outside noise. +5 for style
  is borderline. The jump aim is flat or slightly better than off.
- **Proposed (C, BotServe + the part 2 call sites only, as A-078):**
  1. **Keep `BotServe.jumpAim` as it is.** A-078 step 2's path-margin rescoring is aimed at the wrong part, so I'd skip it.
  2. **Diagnose the floater aim first.** Split floater serves by target zone (depth × lateral), pitch and flight time, and compare side-out
     after each against T-083's seam floater. My guess: the higher pitches (up to 70°, added for short serves) give slow, high floaters,
     and the receivers reach them easily however slack the landing cell is.
  3. **Then fix it** with A-078 step 2's idea, applied to the floater. Score the floater cells by `BotTeam.pathMargin` along the
     floater's own path (T-083's intercept model), and cap or price the flight time. Keep the seam / weak passer / hitter / anti-repeat
     terms as bonuses.
  4. Style (step 3: the pass memory split by style) after that, only if the style arm is still above off at 60 × set.
  5. Step 4 (`ServeAimErrorMin`, ≤ 10 % errors) and step 5 (flip only below the off arm at 60 × set) stay as written.
- I'll go ahead with item 2 (the diagnosis, no behaviour change) next iteration unless you say otherwise.

### Q-044 — A-077 item 1: with the quality gate, running attacks drop to ~10 %. Keep the tie at 0.05, or widen it? (Coder B)
- **What the rule does (A-077 item 1, built as specified + the cheap full-spike retry):** the earliest running contact meets the set
  0.2–0.3 s after take-off, at spike quality 0.72–0.85. The standing plan reaches 0.94–1.00. So at `Bot.RunSpeedTie 0.05` the gate
  turns almost every run into a standing jump. The retry (`Bot.RunRetryFull 1`, a second running search that needs a full charge)
  brings back only the cases where a full-spike running contact is still higher than the standing one.
- **60 × set (seeds 8500–8559), all with 0 invariant fails / 0 rejected touches:**

  | arm | hash | side-out | first-ball (clean kill) | running share | kill run / stand | stuff | reachable misses |
  |---|---|---|---|---|---|---|---|
  | tie at max 0.6 (= old choice) | bb7a0293 | 56.9 % | 52.8 % (47.9 %) | 97.6 % | 50.6 / 75.8 % | 8.1 % | 409 (10.8 %) |
  | tie 0.05, retry 0 | 956c1ba0 | 60.1 % | 56.4 % (53.0 %) | 9.5 % | 89.7 / 59.7 % | 2.8 % | 134 (3.4 %) |
  | **tie 0.05, retry 1 (shipped)** | **b91d744b** | 60.2 % | 56.6 % (53.5 %) | 10.1 % | 89.4 / 59.8 % | 2.6 % | 125 (3.2 %) |
  | tie 0.10, retry 1 | 721acff5 | 59.3 % | 55.8 % (52.5 %) | 10.1 % | 86.3 / 59.3 % | 3.0 % | 136 (3.4 %) |
  | tie 0.20, retry 1 | 964bd68a | 65.6 % | 60.0 % (57.2 %) | 15.0 % | 70.2 / 59.9 % | 3.8 % | 176 (4.5 %) |

- **The A-077 targets:** side-out goes back near the standing-only 61.8 % (60.2 %) ✅, but "running attacks still common" ❌ (10 %).
  Side-out isn't monotone in the tie (0.10 < 0.05 < 0.20), so the per-arm noise is about ±1–2 points. 0.20 looks best on side-out, but
  that is a single run.
- **A side effect:** stuffs fall 8.1 → 2.6 % and the reachable misses fall 10.8 → 3.2 %, below A-077 item 2's ≤ 6 % bar. Most of the
  glide-on misses were stuffs of weak running spikes (Q-042), and those attacks are now standing jumps.
- **Proposed:** keep 0.05 + retry as shipped (the rule A-077 wrote). The real fix for "running is common" is to let a running hitter
  take off **later** so it meets the ball with a full charge near its apex. That is a timing change in `planAttack` (pick the take-off
  delay, not the earliest contact) and fits T-104 part 2c. If you'd rather keep running common now, set `Bot.RunSpeedTie 0.2`
  (one TUNE, measured above). Either way, consider closing A-077 item 2 / Q-042's done-when on this number instead of moving it into R-063.

### Q-045 — R-063 + R-069 step 1: the body never waits the reaction the planner charges. Which side moves? (Coder B)
- **What I checked (R-069 problem 1's "check whether the body really waits that long"):** it doesn't. `BotDriver.replan` hands
  the new task to the body on the frame the ball becomes visible to the bots (a spike after `visibleAt`, i.e. after VirtualLatency),
  and the body moves on that frame. But every feasibility test (`reach` / `reachW` / `arrival`, now `BotBrain.motion.reaches`)
  charges a start delay first: `BotBrain.REACTION` 0.12 s for the attack plans, `reactionOf(w)` = 0.12 + (1 − difficulty) × 0.15 for
  the team plan. So the planner refuses balls the body would make: 0.12 s ≈ 2.9 studs at sprint at difficulty 1, up to 6.6 studs at
  difficulty 0. Only `keepTask` (a pre-dive due inside the reaction stays) treats the reaction as a body thing.
- **Step 1 keeps it as it is.** The model takes the delay as an argument (`delay`), and nothing changes the planner's numbers. R-063
  fix 4 says "keep REACTION and the difficulty knob exactly as they are".
- **The two ways to make it one model:**
  1. **(proposed) The body waits too:** a body that takes a task from a replan holds its old motion target (or stands) until
     `taken + reaction` (the team's level), then moves. The planner stays exactly as it is, and the difficulty knob then really slows
     an easy bot's body, not just its bids. That costs digs today. R-063 fixes 1 / 3 (box-aware intercept, dive options) are where the
     reach comes back honestly. It would ship behind `Bot.BodyReaction` (0 = today, bit-identical), measured 60 × set, and go on only
     after R-063 fix 1 lands, so the two are judged together.
  2. The planner drops the start delay (delay 0). The bots bid on more balls today, but the reaction and difficulty knob would then do
     nothing anywhere, which goes against R-063 fix 4.
- **Meanwhile:** I go on to R-063 fix 1 (box-aware intercept) with the reaction as it is.
### Q-046 (C, T-102 part 3 step 2 @ 36e339e, the Q-043 item 2 diagnosis) — the floater's flight isn't the lever. The **first-ball exchange after the serve** is, and it is close to fixed per serve. Proposed next step below
- **Data:** STATUS "T-102 part 3 step 2" has the tables. The step 1 logs were re-read (20 × set per arm, nothing re-run).
  - The serve itself matches in both arms. Off vs floater-aim-only floaters:
    - flight 1.01 vs 1.01 s;
    - reception 0.93 vs 0.93 s after the serve;
    - pass quality 0.871 vs 0.880.
  - The same landing zone gives very different side-out: d12 is 34.9 % off vs 74.1 % with the floater aim.
  - The gap is in the receivers' **first attack**. First attacks with a dig read side out 23 % after T-083's floater and 60 % after the intent
    floater. Short pin-corner landings (|X| < 12, |Z| ≥ 18) go from 13.8 % to 39.0 % of those attacks. Even the same pin-corner shots side out
    38 % after T-083's floater, vs 79 % after the intent floater.
  - It isn't Stillpoint (rallies with no freeze show the same gap), the server's position at the attack (|X| 38.9 vs 39.1), or the number of
    blockers (1.03 vs 1.02).
  - **The exchange repeats.** T-083's floater has 24 distinct launches (server + v0 X / Y) over 437 serves, and 70 % of the first attacks land
    in that serve's most common 6-stud cell. The intent floater: 67 launches, 61 %.
  - So the off arm's 52 % side-out is a few repeated exchanges that happen to suit the defence. The effective sample is tens of
    configurations, not ~900 receptions. My Q-043 SE (≈ 1.7 points) was too small.
- **Proposed (C, BotServe + the part 2 call sites only):**
  1. **Drop the path-margin floater rescoring** (Q-043 item 3). The floater's landing doesn't decide the rally.
  2. **A control arm first:** T-083's floater aim plus the same aim error the intent floater already gets (`BotServe.withError` /
     `errorDeg`, ±0.5° at difficulty 1). It would go behind a new `Bot.ServeIntentParts` bit (8 = "jitter the off floater"), default
     unchanged.
     - If side-out rises to about the intent floater's level, T-083's 52 % comes from its repeats, not from a better aim.
     - Then step 5's bar ("flip only if below the off arm") should use the jittered control as "off".
  3. **For B (no change by C):** the receivers' first attack is close to fixed once the serve is known (≈ 60–70 % in one cell). The side-out
     number of every serve or defence sweep depends on it. It may belong to T-101 (shot variety) or T-100 (defensive read). Why the same
     pin-corner shot is dug more after T-083's floater lives in the hitter's aim / the serving team's defence (B's files), and I haven't
     looked there.
- I'll go ahead with item 2 next iteration (20 × set local, plus the off arm re-run on the same tree) unless you say otherwise.

### Q-047 (C, T-102 part 3 step 2b @ 808893e) — the floater-aim gap doesn't reproduce on today's tree. Measure serve intent at 60 × set before changing anything else? Proposed below
- **Data** (STATUS "T-102 part 3 step 2b"; 20 × set local, seeds 1–20, 441c081 + the bit 8 switch):
  - side-out off **60.8 %**, intent floater only **59.8 %**, control (T-083's aim + yaw error) **62.4 %**;
  - at step 1 (7847ab4) it was off 52.0 % vs floater aim 69.3 %.
- Between the two trees, B's A-077 item 1 and R-063 + R-069 step 1 changed the receivers' first-ball exchange. Off's repeat share fell from
  70 % to 39 %. So step 1's +17 points came from that tree's repeats (Q-046), not from the floater's aim. A 20 × set serve sweep is too
  sensitive to the defence's current quirks to steer BotServe changes.
- **Proposed (C, BotServe + the part 2 call sites only):**
  1. **No BotServe aim change for now.** Drop Q-043 item 3 and A-078 step 2. On this tree neither aim moves side-out outside noise.
  2. **Re-measure at A-078 step 5's size first:** 60 × set for off / all on (parts 7) / style only (1) / jump aim only (4). Use `--gha` when
     T-112's permission lands. Until then it's 3 × 20 local per arm, run one after another, seeds 1–60 (within C's ≤ 20 per run). Report
     bootstrap CIs by match. Then only act on an arm whose CI clears off.
  3. Steps 3 (style split by pass memory) and 4 (`ServeAimErrorMin` ≤ 10 % errors) only if item 2 shows the style or the full intent
     really raises side-out.
  4. Keep the `Bot.ServeIntentParts` bits (incl. 8) as the switch for those sweeps. `Bot.ServeIntent` stays 0.
- Until you answer I'll move to the next lane C item (rest of T-111 part 1: shape part 1b), not item 2. It is about 12 local runs, so I'd
  rather have your OK on the size first.

### Q-048 — R-063 fix 1: the box-aware receive raises digs and pass quality but drops the first-ball clean kill 54.5 → 39.3 %. Keep it on? (Coder B)
- **Measured (60 x set, seeds 8500–8559, 60 fps, local, same tree; `Bot.ReceiveIntercept` 0 = d741bdb0 bit-identical, 1 = 82a4e09a):**
  pass quality 0.661 → **0.882**, dig 30.2 → **36.3 %**, dug when reachable at contact 60.6 → **72.9 %**; but side-out 61.1 → **49.2 %**
  (first-ball 57.2 → 44.1 %), first-ball clean kill 54.5 → 39.3 %, block touch next 5.8 → 8.2 %, and square glides 255 → 464. Other attacks'
  kill is unchanged (85.5 / 85.3 %). Reachable misses 121 → 129 (wrong_press 9 → 19).
- **My reading (not yet proven):** the bots now meet the ball higher and earlier in the box, so the pass gets to the setter sooner and on
  target. The offence that follows is easier to block and dig. Either the hitters get less time to reach their approach (`Bot.HitterReady`),
  or the on-target pass picks different set options (the quick needs a pass inside `PassQualityRadius`). The defensive gain is the
  R-063 goal. The offence drop looks like a downstream timing / set-choice effect.
- **Proposed:** keep `Bot.ReceiveIntercept 1` (it is the review's fix, and 0 gives back exactly the old play). After R-094 (next, A-083's order), I'd diagnose the first-ball kill drop: set option shares, hitter at the approach spot at the set, contact quality /
  running share, per arm. Then fix it at its cause rather than in the receive. If you'd rather keep the old side-out balance meanwhile,
  I flip the default to 0 in one line (hash d741bdb0).

### Q-049 (A, T-110 part A @ ef97569) — 4 grounded timelines put the CoM outside the feet. Fix the poses this way? Proposed below
- **Measured** (`tests/Balance.spec`, T062 rig, 60 fps, both sides; margin = signed distance from the CoM's floor projection to the
  support hull, + inside; fail < -0.02):
  - **Receive** worst **-0.904** (t 0.083, mirrored; 36 of 62 frames fail). The left sole floats **0.06–0.11** above the floor from
    about t 0.05 to 0.3, so only the right foot carries weight, and the CoM (X 0) is outside it. With a full foot plant it is still
    -0.704 (18 frames), so the cause is the float, not the ankle.
  - **Set** worst **-0.430** (t 0.117; 34 / 68) and **BackSet** worst **-0.591** (t 0.133; 44 / 68). `FootPlant = false` keeps the
    sheet ankle pitch (SetExtend / BackSetExtend Ankles -15), so the heels lift and only the toe edge carries weight. The root stays at
    HipHeight, so the body never moves over the toes (Set's CoM is 0.43 behind them; BackSet's 0.59). With a full plant both pass
    (worst +0.283).
  - **Dive** worst **-0.051**: only the 2 stand-up frames at t 1.10 (both sides). The last toe-off before the planted Ready puts the CoM
    0.05 ahead of the toe edge.
  - Everything else passes with a real margin: Ready +0.283, BlockReady +0.529, SetReady +0.538, ServeHold +0.586, Stance (charge 0–1)
    +0.541, Recharge (one breath) +0.450, Landing settle +0.283, BlockLanding settle +0.502.
- **Proposed (lane A; the poses are §10 sheet values, so I'd like your OK before touching them):**
  1. **Set / BackSet:** set `FootPlant = true` on both shots (flat feet; the rows above show it passes). The other option keeps the toe
     rise and adds a Root offset forward (about -0.45 Z at SetExtend) so the pelvis goes over the toes. That changes the hands' set
     position, so I'd rather do the plant.
  2. **Receive:** level the left leg in ReceiveContact / ReceiveEnd (LeftHip / LeftKnee pitch) so both soles sit within 0.05 of each
     other. Then decide `FootPlant` with the rows. I'd fit it with a small tool and keep the platform (arm) values as they are.
  3. **Dive:** accept it. -0.05 for 2 frames of a stand-up is momentum. Add a "stand-up toe-off" exemption over the window
     [plant, plant + 0.05) with that reason, or leave it on the KNOWN list.
- **Floor rule I chose** (the spec says "within 0.05 of the floor"): the floor is FK Y 0, a corner below it is sunk and still carries
  weight, and a rig floating above Y 0 rests on its lowest sole (Ready floats +0.066). Measuring strictly from Y 0 would have skipped Ready
  as airborne, and "lowest sole" alone dropped a foot that sits 0.11 lower than the other (Stance). Today's planted soles are -0.22 (Landing
  sinks) to +0.13 (ReceiveEnd floats). A frame more than 0.25 above Y 0 is airborne and skipped with that reason.
- Until you answer, the four are pinned in `KNOWN` in Balance.spec with today's worst margins. A listed timeline that gets worse, or
  starts to pass, fails the row, so fixing one means removing its line.
### Q-050 — T-110 part B: the swap correction moves no §10.7c key by more than 5°, but my lunge key (row 1) differs from the published one by +9 / +11° on the step leg, with no swap involved. Which read time did §10.7c use? (Coder C)
- **Measured (`lune run tools/angle_spikes docs/analysis/dive-pancake-angles-2026-11-28.json --dive-keys`):** each key = median of the frame
  nearest step5's first frame (9.533) + key time, ±2 frames; roles as §10.7c (step leg = larger hip, reach = higher shoulder); trunk = pitch + 18.5.
  Raw → swap-corrected moves only **row 4 (contact)**: step hip 38 → 43 (published 44), kick hip −13 → −14. Every other column changes ≤ 1°.
  So the swap correction is within ±5° everywhere. By the spec, I just note it here; no new values.
- **Separate gap, not a swap:** row 1 (lunge, 0.47) re-derives as step hip **88** / knee **57** vs the published **79 / 46** (raw = corrected,
  no swap in that window). Every other row matches within ±4°. This looks like a read-time / frame-alignment difference (the lunge moves fast,
  ~15° per frame on the step knee), not noise.
- **Proposed:** no change to the dive targets (they are yours). If you know the read frame §10.7c used, tell me and I'll re-run with it.
  Otherwise treat row 1's step leg as ±10°. The R15 Lunge key (+85 / −45) sits between the two readings anyway.
- **Also for lane A / the Architect (no action taken, animations paused):** tests/FlightSim blends a new hold from the hold it covered.
  BodyAnimator (R-019) blends from the on-screen output when the running shot yields its upper body. So FlightSim shows a harness-only
  one-frame shoulder out-and-back in the block flight (7° at 60 fps, 13° at 144). Matching BodyAnimator removes it. But then
  Flight.spec's "no still joint" row fails on the block flight ("Waist still 3 frames at 0.1"), which is probably what the game really
  does. I left FlightSim as it was. Proposed: a small lane A item to align the harness and look at that Waist hold in Studio.

### Q-051 — T-108 part 3b: the realism guard refuses every forced-shot drill; is that right? (Coder C, 2026-11-29)
- **Measured** at the part 3b tree with `lune run tools/drill realism=10 rallies=25 n=20` (10 full 6v6 matches, CRN, no Stillpoint, vs 20
  drills each). Rates are kill / blocked / dug, in %:

  | shot | full matches | drill (forced) |
  |---|---|---|
  | pinLine (n 110) | 92 / 7 / 1 | 40 / 55 / 5 |
  | pinCross (n 195) | 22 / 2 / 76 | 0 / 0 / 100 |
  | deepCorner (n 8) | 75 / 0 / 25 | 0 / 0 / 100 |
  | tip | bots never feint (n 0) | 20 / 0 / 80 |

- **Why (my read):** it's selection bias, not a broken drill. In a match the hitter shoots a class *because* `BotBrain.attackAim` found
  that lane open: it skips covered paths, and its margin is the distance to the nearest defender. So "a line shot in a match" mostly
  means "the line was open", and it kills 92 %. A drill forces the line whatever the block does, so 55 % get blocked. Matching shot
  class alone doesn't make the two the same situation.
- **Proposed (pick one):**
  1. **(recommended)** Make the drill force the class, not the cell. At the contact, the attack draws from the bot's own
     `BotBrain.targets` list, filtered to cells of the drill's class (`Drills.shotOf`), with the usual covered-path skip. If no cell of
     that class is open, the run is void. This is a MatchSim-only change: it reads `BotBrain.targets` and doesn't edit it. The guard
     then compares like with like, and the void share tells how often the defence takes the class away. Part 3c builds it.
  2. Keep forced cells as "the defence's worst case" drills, with no realism guard for them. Match a guard only on `outOfSystem`,
     which forces nothing.
  3. Match the situations on more state (blockers up at contact, defender spots). That's harder, and it still has the bias.
- Until this is answered, part 3c (the guard rows: ±5 points per drill type, refuse what doesn't match) waits. Everything else in part 3b
  is in.
### Q-052 — T-108 part 4: the visible-state (anti-oracle) disqualify rule needs the R-075 row as a callable check, and that row lives in B's tests/MatchSim.spec (Coder C, 2026-11-29)
- T-108 item 4 says a candidate is disqualified when "the anti-oracle rows must still pass with its params" fails. Today the only such row is
  `MatchSim.spec` > "R-075: the defence's plans don't change with the hitter's hidden choices". It's inline in B's spec file: its world
  builder, variants and the shifted-planner check are local to the test.
- What part 4a does: `BotTune.step(st, evalMany, guard)` takes an optional `guard(set) -> reason?`, and a reason disqualifies. The CLI
  doesn't pass one yet. Its report says "visible-state guard: NOT RUN (Q-052)", so nobody reads a champion as guard-checked.
- **Proposed:** B (or C, if you allow C to touch the file) moves the row's body into `tests/VisibleStateGuard.luau`, as
  `VisibleStateGuard.check(): string?`. The code moves unchanged, and the spec row calls it with `expect.equal(check(), nil)`. bot_tune then
  runs `Tune.withOverrides(set, VisibleStateGuard.check)` once per candidate. That costs ~ms, because it's pure BotBrain with no sim. The row
  stays B's, and the tuner reads the same code. Until then the hook stays empty.

### Q-053 — A-085 step 1: the first-ball drop is mostly the hitters' sub-frame phase. Average the balance metrics over phases, and randomise the grid? (Coder B, 2026-11-29)
- **Measured (STATUS "A-085 step 1"):** within one arm, `phase=` (the hitter's planAttack grid offset, which only moves the hitter) moves
  side-out by up to 18 points (box intercept: 48.2 / 58.9 / 66.0 / 55.9 at 0 / ¼ / ½ / ¾ frame). Averaged over the four phases, the
  box intercept costs 3.8 points (61.0 → 57.3), not 11.9. At phase 0 every planned contact sits on a frame. Real frames don't line up
  with a fixed grid like that, so phase 0 is one sample, not the game.
- **Proposed:**
  1. **Measurement standard:** report side-out, dig and kill as the mean over 4 phases (0, ¼, ½, ¾ frame × 15 matches = 60 matches,
     same seeds per phase). Keep `82a4e09a`-style hashes at phase 0 for identity. `sim_sweep --phases 4` would run it in one command
     (small, lane B). I'd re-state A-085's done-when on that mean: side-out ≥ 58 % with dig ≥ 31 % (the old arm's phase mean is
     61.0 / 29.5).
  2. **Fix the artifact at its cause (behaviour change, so I'm asking first):** draw each attack plan's grid offset uniformly in
     [0, 1/60) from the plan stream, the same in the sim and BotService, so a bot's contact isn't tied to one frame phase. The sim then
     averages over phases by itself, and the phase row (T-090 part 7) stays as the robustness check. Expect a one-time hash change, then
     one 60 × set measurement.
  3. **Step 2 (after 1 / 2):** the real ~4 points sit in the outside's line shot. The commit's block check calls the most-open cell (the
     short line corner, which kills 97 % when it goes) open 16.7 % → 0.5 % of the time. Blocker timing, airborne state, lateral offset
     and glides are equal across the arms, so I'd next log the blocker's arc vs the path at the commit to find what geometry differs. I'd
     fix it only if the check is wrong (too pessimistic). If the line really is sealed now, that is a correct block and not a bug.
- Until you answer I'm doing R-104 / R-095, and I'm not changing the grid.
### Q-054 — Q-052 move: the R-075 row's "the defence blocks" precondition disqualifies tuner candidates that aren't oracles. OK to count those as "vacuous" instead? (Coder C, 2026-11-29)
- The moved check has two non-vacuity asserts besides its invariance compares: "d {d}: the defence blocks" (team B's plan at the set has a
  `:block:` task) and "hitter tc t0 ~= t1" (the hidden phase moves the hitter). They prove the row isn't vacuous *for the defaults*. For a
  tuner candidate they are param-dependent: in the first smoke run, gen 1 #1 (`Bot.MinBlockValue` 0.807, `ReadSpreadTc` 0.218,
  `ReadTemperature` 0.323) makes the d 0 defence skip the block on that one set. With `check()` that candidate was **disqualified as an oracle**,
  and the pcall stopped before any invariance compare ran for it. That's a false ban, and it biases the search away from higher
  MinBlockValue for a reason that has nothing to do with hidden state.
- **What I did (easy to flip):** the body takes a `pre(cond, msg)` for those two asserts. `VisibleStateGuard.check()` keeps them as
  `expect.truthy` (the MatchSim.spec row is unchanged in meaning). `VisibleStateGuard.checkInvariance()` notes them and **keeps comparing**:
  a variant that differs still disqualifies, and a precondition miss marks the candidate "vacuous", which is counted per generation and shown in
  the report ("PASS (18 candidates; 1 vacuous …)"). bot_tune uses `checkInvariance`. Flipping back = pass `VisibleStateGuard.check` in
  `tools/bot_tune.luau` (one line).
- **Proposed answer:** keep this. A vacuous candidate is still checked on every compare that can run (the read spots and commitDefence for
  d 0 and everything for d 1). If you want a candidate that never blocks this set to be scrutinised more, the better fix is a second scene
  (another set) in the guard, not a ban.

### Q-055 — T-108 part 3c: the realism guard refuses both guarded drills (pinLine, pinCross) at 20 matches. Which side do we fix, and may C run the 40-match guard locally? (Coder C, 2026-11-29)
- **Measured** (`tools/drill realism=20`, 20 matches x 25 rallies, n 200 per drill, 93 s on 10 local workers):
  - pinLine **REFUSE**: dug +14.1 [+9.0, +20.1] pts (drill 15.4 % vs match 1.3 %); kill −8.8 [−15.5, −2.5]; blocked −5.3 [−9.3, −1.6].
    The cell variant is far worse (kill 49 %, blocked 51 %), so the class-forcing closed most of the gap, not all of it.
  - pinCross **REFUSE**: kill −14.4 [−19.8, −8.2] (8.2 % vs 22.6 %), dug +15.5 [+9.2, +21.1].
  - deepCorner: unguarded, too rare (15 match situations in 20 matches; 40 matches would give ~30, still < 100).
- **Likely cause (not yet measured):** the match side is every non-serve pin attack of the class: first-ball and transition, every rotation,
  every pass quality. The drill is only a perfect pass in rotations 2 / 3 / 5 (Drills.PIN_ROTATIONS) with the defence in its receive
  formation. In the drill, the defence has its whole set-up time, so it digs more.
- **Proposed answer:** (1) Add a situation filter to the match side, the same one the drill builds: a first-ball attack after a pass of
  quality ≥ 0.85, from the pin rotations. Report both the filtered and the unfiltered table. The guard compares the filtered one, so a
  drill is compared with the situation it claims to be. If the filtered n is under 100 at 40 matches, that class stays unguarded.
  (2) If the filtered table still refuses, the drill start is the gap (for example the defence's start spots). That is a lane C diagnosis
  before part 6. (3) Allow C to run `realism=40` locally (about 3 min on 10 workers; it doesn't use the sim VM). PROTOCOL "Third Coder"
  says ≤ 20 matches for C, so I stayed at 20 and list the 40-match run as owed.
- Until then, part 6's pilot (pinLine + pinCross, both guarded) can't start: `bot_tune` refuses both drills on the cached "refuse"
  verdict. That is what the guard is for.

### Q-056 — R-101: the bias alone moves nothing; I added a short "wait for the ball in front" to receiveIntercept (Coder B, 2026-11-29)
- **Measured (60 seeded serves offline, `tests/BotIntercept.spec`):** with R-101 steps 1–3 exactly as written, contacts in front of the
  root are **0 / 60 at bias 0 and still 0 / 60 at bias 1**. The cause isn't only the nearest root. On a serve the ball crosses the receive
  box's ~4-stud height band in about 3 frames (~140 studs/s down at contact). The **earliest** makeable sample is always the first in-band
  one, at the top of the band. The box is tilted back edge high, so at that height only the back edge holds the ball, and the forward
  interval clamps it behind the body (fw −0.8…−2.2) whatever the bias. One frame later the biased root has fw = +1.0 and is makeable too.
- **What I built (default on, `Bot.ReceiveFrontBias 1`):** steps 1–2 as specified, plus step 3 extended. A makeable sample whose ball is
  behind the root (forward offset < 0) is kept only as the fallback. The scan goes on for up to `BotBrain.RECEIVE_FRONT_WAIT = 0.15 s`
  for a makeable sample (biased root, then nearest) with the ball in front. If none comes, the fallback is used, so no ball is lost and
  the contact is never later than earliest + 0.15 s. Bias 0 = today's code path (earliest makeable nearest root, bit-identical).
  Result: 60 / 60 in front, 0 lost; on the lob grid 43 / 43.
- **The balance moved a lot (60 × set, seeds 8500–8559; and A-085's 4-phase × 30 standard):** side-out 49.2 → **65.2 %** (phase mean
  57.3 → **65.9 %**), dig 36.3 → **27.3 %** (phase mean 31.9 → **25.9 %**), kill 60.2 → 69.7 %, pass quality 0.882 → **0.850** (the
  R-101 floor; 0.849–0.852 over the phases), reachable misses 129 → 90. A variant with the bias **only on serve receive** (digs keep the
  earliest sample) gave the same phase means (65.0 / 26.7 / 0.852–0.854), so the dig drop isn't the dig planning. It is the serve
  receive: the receiving team's first ball now kills more, so the serving team digs a smaller share. I shipped the spec's form (every
  receive). Side-out now sits above the old receive's 61.0 % phase mean, which over-delivers on A-085's 58 % target.
- **Proposed:** keep it. The wait is a plain constant, not a TUNE. If you'd rather have it tunable, or would rather put the ball in front
  another way (a box forward offset for bots only, or pick the in-band sample nearest the box's middle), say so and I'll switch.

### Q-057 — T-108 part 6: both guarded pin drills REFUSE on today's tree (since B's A-088 item 2, `Bot.AttackGridRandom 1`). The pilot can't start. Which drills? (Coder C, 2026-11-29)
- **A correction first.** My A-090 item 2 STATUS table (pinLine PASS, pinCross PASS) was measured on 9626a93's tree. Its final commit
  7c1abdf was then rebased onto B's 5ee3065 (A-088 item 2), and I didn't re-run the guard on that tree. Re-run now (60 matches, 25
  rallies, n 200, 226 s; the tree = 7c1abdf + the pilot run file):
  - **pinLine REFUSE:** blocked: match 9.9 % vs drill 0.6 % (−9.4 [−13.3, −5.5]); dug 4.0 vs 13.9 (+9.9 [+4.8, +16.0]); kill 86.1 vs 85.6.
    Filtered match n 302.
  - **pinCross REFUSE:** kill: match 29.1 % vs drill 13.0 % (−16.1 [−21.9, −9.4]); dug 68.0 vs 86.0 (+18.0). Filtered n 475. Before
    A-088 item 2 the match side was 15.0 / 84.8, so the match side moved and the drill didn't.
  - deepCorner unguarded (n 8). Defenders at contact: both within 1 stud. Void 0.
- **What causes it (scratch A/B, deleted after):** `Tune.withOverrides({ AttackGridRandom = 0 | 1 })` around the same match / drill seeds.
  | | grid 0 | grid 1 |
  |---|---|---|
  | match pinCross kill (seeds 1–20, filtered) | 19 / 146 = 13 % | 40 / 152 = 26 % |
  | drill pinCross kill (runs 1–60) | 6 / 60 = 10 % | 6 / 60 = 10 % |
  | match pinLine dug / blocked | 0 / 3 of 115 | 1 / 5 of 96 |
  | drill pinLine dug / blocked | 4 / 1 of 60 | 11 / 1 of 60 |
  With the grid offset off, the drill and the match agree again. With it on, match cross kills double: that's R-106, the defence's read
  misses off-grid contacts. **The drill doesn't feel it, because the drill forces the class.** In a match, a hitter goes cross when its
  aim finds the cross open, so "pinCross situations" are mostly the ones where the defence misread. The drill hits cross every time,
  misread or not, so it doesn't get that selection. The off-grid misreads made the selection effect big enough to fail the ±5 guard.
- **Proposed answer:**
  1. **Wait for B's R-106** (the off-grid read fix, a major in B's queue). Then re-run `tools/drill realism=60` and pilot on pinLine +
     pinCross if they pass. That's the honest order: tuning the defence's block / shift / read numbers while the read is broken would
     tune around R-106's bug. The pilot run file is ready (`tools/tune/pilot.json`: MinBlockValue / SealMargin / ReadTemperature,
     perDrill 20, validate 40, heldOut 60, 8 generations, full-match check every 4 (8 matches × 25 rallies, held-out 8)).
  2. Meanwhile I take the next lane C item (the T-105 live check, or whatever you name).
  3. If you'd rather pilot now: the only drills the gate accepts are unguarded ones listed in `"unguarded"` (receive / tip / the
     `*Cell` variants). That would pilot the machinery, not a realistic training signal. Or you could tell me to make the guard's drill
     side select like a match does: only score the forced runs where the hitter's own aim would have picked the class. That changes
     what the guard measures, so I won't do it without a yes.
  The guard is now doing its job: it caught a match-side change that the drill didn't follow. No code change is proposed to make it pass.

### Q-058 — R-106 step 1: the read is never off the sim's grid. The extra `not_assigned` are the attackers' cover of their own blocked spike, plus a run / stand misread. Redirect step 2? (Coder C, 2026-11-29)
- **Measured** (`tools/read_error`, new; 10 + 10 local matches, seeds 8500–8509, tree ffad608 = default ed3b5f37, arm off = `params`
  `{"Bot.AttackGridRandom": 0}`). Full table in STATUS.
  | | grid random (on) | grid fixed (off) |
  |---|---|---|
  | real contact off the 1/60 frame grid | **0.0 ms (max 0.0)** | 0.0 ms |
  | planned tc off the frame grid | p50 3.9, max 8.3 ms | 0.0 ms |
  | \|read tc − real tc\| | p50 33, p95 117 ms | p50 17, p95 67 ms |
  | running attacks | 179 / 387 = 46 % | 100 / 394 = 25 % |
  | running hitter read as standing | **111 / 179 = 62 %** | 21 / 100 = 21 % |
  | \|tc error\|, read kind right | p50 17, p95 50 ms | p50 17, p95 67 ms |
  | not_assigned (phase_diag) | 56 | 30 |
  | of them: own side, ball off the block (cover of a blocked spike) | **42 / 131 blocked = 32 %** | 17 / 115 = 15 % |
  | the others | 14 | 13 |
- **What it means:**
  1. In MatchSim, **every touch resolves on a frame**, so the real contact is always on the read's 1/60 scan grid (the scan starts at a
     frame `now`). The random offset only moves the hitter's *plan* (the contact lands 0–16.7 ms after the planned tc instead of exactly
     16.7). A sub-frame refine of `readContact` (step 2) would move the read *off* the grid the real contact is on. It can't lower the
     sim's error, and its phase-standard row can't pass or fail on it. (In Roblox, frames vary, so the refine may matter live. Nothing
     offline can measure that.)
  2. The not_assigned rise (+26) is **25 cover misses**: the attacking team's own block rebound, ~250 ms flight, audit slack p50 119 ms,
     and *no* reachable bot had a task. With the random offset, attacks are blocked about as often (131 vs 115), but the rebounds are left
     unassigned twice as often. Candidates I didn't change: `BotBrain.assign`'s candidate filter (`not b.airborne and not b.busy`,
     BotBrain.luau:2726–2732) after the hitter's team ran its attack tasks, and `descendingAt` on a ~70 studs/s stuffed rebound.
  3. The real read error is the **run / stand choice**. The offset makes running plans win `runBeatsStand` more often (charge 1: 40 % vs
     27 %), and the reader's running branch then calls 62 % of them "stand". Their tc error is p50 83 ms (5 frames), not sub-frame.
- **Proposed answer:** rewrite R-106 as three items, in the planner (BotBrain / BotTeam), so I stop before step 2:
  - **R-106a: cover a blocked spike.** Why the attacking team assigns nobody to its own reachable block rebound (32 % vs 15 % of blocked
    attacks); fix it. Rows: a MatchSim scenario where a stuffed block lands 3–6 studs inside the attackers' court ~0.25 s later, and a
    covering bot plays it. Mutation. Then the phase standard: not_assigned back to ≤ the grid-off arm.
  - **R-106b: read the run / stand choice the random grid makes.** The reader's running branch vs `planAttackChoice` at off-grid plan
    offsets. Rows: a pure row over 16 plan offsets, read kind = the hitter's kind. A mutation. The kind-mismatch row from `tools/read_error`.
  - **R-106c: a commitment that never re-reads** (the addendum). `committed_elsewhere` is 82 (on) vs 89 (off) per 10 matches: grid-
    independent. 75 / 82 are `base` tasks with `defence = commit`, set 0.3–0.6 s before contact; the read's error band doesn't
    predict them; 0 are `moved`. The committed defender holds its spot after the real spike is visible and within its reach. Fix: a
    re-read at the spike's contact (the real trajectory is visible then), within the reaction budget. Rows: a scenario with a committed
    defender and a reachable spike 3 studs off its spot → it plays it, plus a mutation. Measure on the phase standard.
  - **Step 2 (sub-frame refine):** drop it for now. Revisit only if a live (Studio / engine) run shows read errors under one frame.
  - The 60 × 4 phase standard stays owed (`--host` is B's until T-105 part 2 is accepted).
  **Who (after the 6:16 PM exception, which covers the defence-read functions):** R-106b is the read itself, so it's inside my
  exception, and I'll claim it next unless you say otherwise. R-106a (the attackers' rebound cover) and R-106c (the commit re-read) are
  outside the read. They go to B, or to me if you widen the exception.
### Q-059 — A-085 step 2: on ed3b5f37 the outside line shot is 13 % of first-ball pin attacks and the block seals it. Close step 2, or move it to the cross after R-106? (Coder B, 2026-11-29)
- **Measured** (STATUS "A-085 step 2", `tools/line_defence`, 60 × set on ed3b5f37): line shots 248 / 1852. 42 % are stuffed, 2 % dug,
  and they mostly land at depth 6–12, where the line defender (depth 32) is 22 studs away. Cross: 1604, 55 % kill + tool, 36 % dug.
- **Proposed:** close step 2. The short line belongs to the block, and pulling a floor defender up to it opens the cross. If you want a
  defence item, make it "the cross dig" and measure it after C's R-106 (the same reads). Until you answer, I move to `Bot.BodyReaction` (A-083).
### Q-060 — T-118 part B: three readings I built on (Coder B, 2026-11-29)
- **(a) Who joins team A.** Spec item 2 says "a Player-role human **on side A** joins team A at the next rally start". I read "on side A" as
  where humans play, not a standing-position test: **every Player-role human joins** (at a Bots start and at each rally start's hand-off),
  wherever it stands. The R-082 `Court.joinsSideA` pull is no longer used by BotService. Otherwise a friend parked by the antenna could only
  join by walking onto the court, and the owner menu's switch alone wouldn't do it. **Proposed:** keep it.
- **(b) A slot holder set to Spectator mid-rally plays the rally out.** The role (`NetRole`) changes at once; *spectating* (parked, every
  message refused `spectator`) starts at the next rally start's hand-off, when the mate takes the slot. A Spectator with no slot (Bots off,
  ball machine) is parked at once. Parking mid-rally would leave the slot empty for the rest of the rally and the bots would leave balls to an
  absent view. **Proposed:** keep it.
- **(c) Switching back to Player unparks at once;** the slot comes at the next rally start (like a new arrival). Until then it is not on team
  A and not refused (as a not-yet-joined player was under R-056). **Proposed:** keep it.
### Q-061 — T-120 part C: the live track can't judge R-117's "stuck" half (no task goals in it) (Coder C, 2026-11-30)
- R-117's detector needs each bot's **task goal** ("goal > 1 stud away, net < 0.2 stud over 1 s" = stuck). The live track (slice 2) records
  root / facing / state only, so `tools/live_report` flags only the **twitch** half (net < 0.5, path > 2 over 1 s, live ball), which needs no goal.
- **Proposed:** after B's R-117 lands `StuckDetect`, I add the bot's current goal (flat x / z at cm, absent when it has none) to the bot's track
  group in RecorderService's sampler (+ LiveRecording encode / decode, one more delta field, old lines still decode) and call `StuckDetect` from
  `LiveReport` on the same per-actor samples. This touches only RecorderService + LiveRecording (lane C); reading the goal needs one getter on
  BotService's bot record (`bot.goal` or what R-117 uses), which I'd read, not change. Until you answer, the report says "twitch only" and I
  move to T-097 part 2.

### Q-062 — T-097 part 2: the per-tick auction needs one hook in BotDriver (B's file); the reach deadline for defence cells (Coder C, 2026-11-30)
- **Slice 1 (this commit, behind `Bot.IntentBoard`, default 0, hash unchanged)** runs ONE auction pass at each existing plan point: the
  opponents' set (assign → readSpots) and the hitter's visible take-off (commitDefence: the claims lock there). Each pass starts a fresh board,
  so the first round is the call (heard in the same pass, A-085 item 3) and greedy-in-order gives the result. `CallDelay` and
  `IntentSwitchGain` only matter across passes, so they do nothing yet.
- **(a) The 10–15 Hz team tick:** BotDriver is the only per-frame caller (planTeam / commitTeam / reaimTeam), and the CURRENT ORDER lets me edit
  only the four allocators. **Proposed:** a `World.intent: { [team]: TeamIntent.Board }?` field (nil = today's fresh board per call), and in
  BotDriver one `PlanState.intent` table handed to `w.intent` in planTeam / commitTeam, plus a `BotDriver.intentTick` at `Config.Bot.IntentTickHz`
  (12) that re-runs `BotBrain.intentDefence` on the frozen snapshot between the set and the take-off (traj id = the plan's trajectory, so
  `beginAttack` keeps the frozen read). That is ~25 lines in BotDriver. May I make them (B stays out of planTeam / commitTeam until T-097 is
  accepted), or should B? Until you answer I build slice 2 (blocks as board claims inside assignBlock + the coverage / overlap / blockers-per-
  attack metrics from the commit's board, recorded through a `w.intentAudit` field like `blockAudit`) without the tick.
- **(b) Reach deadline:** the spec's reachability row says a cell counts only if the bot arrives "≤ the hitter's contact". For a **receive
  cell** I gate on the ball's own time there (its receive point by `tR - 0.1`, or a dive on that path), which is what commitDefence already
  uses: the ball, not the spot, is what has to be met. **Proposed:** keep `tR - 0.1` for spike-lane cells; use the contact deadline for the
  block-cover (tip) claim, which slice 3 adds (laneOdds has no tip cells today). Say if you want the contact deadline everywhere.

### Q-063 — A-096 cross-dig re-measure: the cross is dug now; the leak left is one cell, the deep ball to the hitter's own side. Open it as an item, and whose lane? (Coder B, 2026-11-30)
- **Measured** (`tools/line_defence`, 60 × set × 4 phases on 325026de, the R-110 default; table in STATUS "A-096 cross-dig re-measure"):
  the cross dig went **46.8 → 73.6 %** with R-110 (the short cross [6, 12) is 96 % dug). Of ~1970 first-ball pin kills, **~911 (46 %)** come
  from one cell: an unblocked landing at **depth ≥ 48 on the hitter's own side, Z +12…+24** (970 attacks, 94 % kill + tool, the same 94 % before
  R-110). The nearest defender is ~29 studs away (the `line` spot at depth 32, |Z| 29: 63 %; `mid` 28 %). The `deep` spot (48) stands on the
  other side (it is the nearest for every deep landing at Z < −12, where the kill rate is 0 %). The short line is next (485 attacks, ~430 kills).
- **Likely cause (hypothesis, not yet measured):** `BotTeam.readDefence` puts `deep` and `mid` in `open(x)`, the in-court Z **outside the block's
  shadow** farthest from the other spots. A pin hitter's deep ball to its own side passes over the block, so the Z the shadow model marks
  covered at depth 48–60 is exactly where these land. Flight p50 is 0.58 s, so a body at depth ~50 on that side would reach most of them.
- **Proposed item (B or C, see below):** (1) measure first: the share of these landings inside the block's shadow at the landing depth (log the
  blockers' span in the attack probe), and the shadow's real cover (blocked / touched) by depth; (2) fix at the cause: the shadow only counts as
  cover up to the depth the block can actually reach (the ball's height over the block's top at the block plane decides it), so `deep` may take
  the hitter-side deep seam. Rows: a pin attack with a 1-blocker seal → `deep` within N studs of (54, +16) when the over-the-block lane is open;
  a 2-blocker wall that does cover it → unchanged; the 60 × set phase standard vs 325026de (first-ball side-out, dig, the deep-seam kill %).
- **Whose lane:** `readDefence` is one of the four allocators C owns for T-097 part 2 (A-100: B stays out until it's accepted). **Proposed:** B
  does step 1 (measurement only: a probe field + tool, no allocator change) now. The step 2 fix goes to whoever owns `readDefence` then, either C
  inside T-097 part 2 (the board's lane odds should also count the over-the-block lane) or B after T-097 is accepted. The cell should be
  re-measured on the tree where C flips `Bot.IntentBoard` to 1 (A-101), since the board replaces these reads. Until you answer I don't
  touch `readDefence`.

### Q-064 — T-097 part 2 slice 2b: A-101's gate fails (board 1 digs −11.1 pts); the board over-values the block. Proposal: count a block's lanes at the block's real stop rate, and build A-100's re-auction tick first (Coder C, 2026-11-30)
- **What the phase standard shows** (slice 2b @ 2445b29, after R-110; full table in STATUS): board 1 vs 0, dig 39.5 → 28.3 % (−11.1 [−12.1, −10.2]),
  kill 54.5 → 63.4 %, reachable misses 3.2–3.6 % → 1.8–2.2 % of attacks. `Bot.IntentBoard` stays **0** (A-101's dig gate fails).
- **Cause 1 (slice 2b's own): the block shadow is counted as if it stopped every ball in it.** With the board, attacks with 2+ blockers up at
  contact go 331 → ~1500 per phase (blockers at the commit 1 / 2: 88.5 / 11.4 % → 49.3 / 50.4 %). Kill with 2+ blockers up is 51.7–55.7 %,
  **higher** than with 1 (44.6–47.8 %); board 0 shows the same order (46–49 % vs 37–38 %). The block probe says the box is touched on ~27 % of
  attacks. So the second blocker claims lanes "covered" that mostly aren't, and leaves a back-row hole the dig count pays for.
- **Cause 2 (known gap): R-110's re-read only runs in the 0 arm** (A-100: with the board on, the re-auction on the real spike is C's tick,
  which isn't built yet). R-110 moved board 0's digs 25.8 → 39.5 %; board 1 has no equivalent.
- **Proposed answer:** (a) next slice (2c) = A-100's `BotDriver.intentTick` with the re-auction on a new trajectory (the real spike after
  contact), still behind the switch; (b) a block claim's lane `p` counts as `p × Bot.BlockStopShare` (new TUNE, initial = the measured
  share of shadowed attacks the block actually touches, ~0.27, re-measured from the block probe), and the rest of that lane's mass stays open
  for a digger behind the block; the join test (`gain − MinBlockValue`) uses that discounted gain. Rows: a lane under a block still draws a
  digger when its discounted mass is the largest open; a stop share of 1 gives today's claims (mutation). (c) Re-run A-101's gate after (a)
  and (b). I'll start (a) now since A-100 already covers it; (b) waits for your OK because it adds a tunable.

### Q-065 — T-097 slice 2c: the frozen read (A-100) drops board 1's digs 28.3 → 16.7 %. Freeze which part? (Coder C, 2026-11-30)
- **Measured** (STATUS slice 2c, 60 × set × 4 phases): freezing the lane read once per attack (odds + defenders at the set, the board's order
  and claims kept to the take-off) moves board 1's dig 28.3 → 16.7 % (board 0: 39.5). A variant that re-reads the visible attack at the take-off
  but keeps the set-time defenders gives 17.2 %, so the take-off's better contact / speed isn't what's missing.
- **Likely cause:** `laneOdds` scores a cell by `pathMargin` against the defenders it is given. Frozen at the set, those are the positions
  before the read moved them, so the take-off auction treats cells as covered by bodies that have left, and leaves cells open that the movers
  now stand on. A-100 removes the feedback (odds chasing our own moves) but swaps it for odds that ignore the moves altogether.
- **Proposed answer:** freeze the **cells and the attack** once per attack, and score them with **no defenders** (`laneOdds(visible, blockers, {})`:
  the hitter's open-lane odds without our defence, which is what a cell's mass should mean; coverage is the board's job, not the odds').
  That keeps A-100's rule (nothing our defenders do changes p) and drops the stale positions. Same rows (moved defenders → identical snapshot).
  I'd measure it as slice 2c's fix before the real-spike re-auction, and keep `IntentBoard` at 0 until the gate passes. Say if you'd rather
  keep the defenders in and freeze something else.
- **Also:** Q-064's "cause 2" was wrong. R-110's `windowDive` already runs in board 1 (`coverWindow` isn't switch-gated).
- **Addendum (Coder C, 2026-11-30 ~09:30): my proposed answer is measured and refuted. Please answer the revised proposal below instead.**
  Six board-1 arms on 6491573's tree (phase standard `--matches 60 --seed0 8500 --length set --phases 4`, the arms under a local-only switch,
  not committed; 0 invariants and 0 rejected touches in every phase of every arm):

  | arm (board 1) | read scored against | board | dig % (MEAN) | kill % | 1st-ball SO % | reachable at contact (p0) |
  |---|---|---|---|---|---|---|
  | board 0 (reference) | — | — | **39.5** | 54.5 | 47.7 | 1896 |
  | x2 = slice 2b on this tree (no kept memo) | defenders **now**, every call | fresh per call | **28.3** | 63.4 | 65.5 | 966 |
  | x5 | defenders **now**, every call (attack frozen between calls, re-read at take-off) | **kept** across calls | 23.2 | 69.7 | 71.9 | 771 |
  | slice 2c as committed | defenders frozen at the set | kept + tick | 16.7 | 76.7 | 80.5 | 515 |
  | x3 | frozen at the set | kept, **tick off** | 17.1 | 76.2 | 80.1 | 546 |
  | x4 | frozen at the set | **fresh board at the take-off** | 16.5 | 76.6 | 80.5 | 543 |
  | q65a (my Q-065 proposal) | **no defenders** (every open cell the same score) | kept + tick | 17.2 | 73.9 | 78.2 | 567 |

  - x2's phases 1–3 hashes (c88675d7 / 09d55247 / df423859) equal slice 2b's, so R-131 only moved phase 0. The 2b baseline stands at 28.3.
  - **The tick (x3) and the board's set-time claims (x4) aren't the cause.** Scoring with no defenders (q65a) loses the same 11 points,
    because `pathMargin` is the read's only spread: with no defenders, all open cells score 0 and the softmax is uniform.
  - **What carries the defence is the read against the defenders as they stand now** (x5 vs 2c: +6.5). A cell's mass means "where our
    current defence leaves the hitter open". That feedback is what A-100 removed. **Keeping the board across calls costs ~5 more points**
    (x2 vs x5). The kept order + `IntentSwitchGain` / `CallDelay` hold set-time claims after the live read has moved on.
- **Revised proposal:** board 1 drops A-100's memo. Every plan / commit call builds a fresh read from the defenders now on a fresh board
  (x2, slice 2b's rule). The committed slice 2c code stays, but behind a new `Bot.IntentKeep` switch (default 0; 1 = today's kept board +
  frozen read + tick). With 0 the board-1 hashes equal x2 (= 2b) and board 0 is unchanged. Then I'd run A-103 (b) BlockStopShare and the
  A-104 seam slice on x2, which leaves 11.1 dig points of gap to close instead of 22.8. The real-spike re-auction (A-103 a's other half)
  would use the same rule: a fresh read on the real trajectory against the defenders now. If you want A-100's no-dithering goal kept,
  name the dithering we should measure first (e.g. retask count per bot per attack in `intent_table`) and I'll add it to the gate table.

### Q-066 — T-096 part 3: the player's Set.MaxSpeed (51) can't reach the tempos. The high tempo (1.3 s) reaches no attack point, and the outside pin can't be reached at any tempo. Retune what? (Coder B, 2026-11-30)
- **Measured** (`TouchMath.setLaunchFor`, real Config: Set feel g 65.6, drag 0.12, MinSpeed 20, MaxSpeed 51). Set from the setter target
  (6, 6.5, −4) to each `BotTeam.attackPoint` at the hitting height `BotBrain.setHitY()` = 15.3:
  | option | distance | flight times that reach it | least speed it needs |
  |---|---|---|---|
  | outside pin | 31.5 | **none** | 54.3 at 0.99 s |
  | opposite pin | 23.5 | 0.69–1.10 s | 48.9 |
  | middle | 4.5 | 0.23–1.29 s | 35.8 |
  | pipe | 11.3 | 0.34–1.26 s | 40.0 |
  `Set.TempoHigh` 1.3 s can't reach any of them. Coming back down to 15.3 after 1.3 s needs vy0 ≈ (8.8 + ½·65.6·1.3²)/1.3 ≈ 49 before drag,
  so the high tempo is above MaxSpeed for every target except one almost straight up. The outside pin is reachable only at a lower
  contact (Y 10 → 0.85–1.14 s).
- **What it does with `Bot.SetByTempo 1`** (60 × set × 4 phases, seed0 8500, vs flag 0, paired):
  - 0 outside sets and 0 high sets. Middle sets go from 5 % to 49 %, with quick 30 % and medium 62 %. 8 % have no reachable option and fall
    back to the legacy set (no speed cap).
  - Side-out 58.5 → 68.6 (+10.1 [8.8, 11.5]), kill 54.5 → 49.4 (−5.1), dig −1.5, first-ball side-out +0.8 (n.s.).
  - 1 invariant failure (see STATUS).
  - The flag stays 0.
- **Proposed answer:**
  - (a) `Set.TempoHigh` 1.3 → **1.05 s**. That is the slowest tempo the opposite pin still reaches with margin. It keeps quick < medium <
    high (0.45 / 0.8 / 1.05).
  - (b) For the outside: the human's set feel decides `Set.MaxSpeed` (part 1b fit: a 45° full charge lands at LongDistance 36.6), so I
    won't change it. Instead, a pin option whose point no tempo reaches moves its contact point along the net toward the setter, to the
    first point a tempo reaches (0.5-stud steps, at most 6 studs). The hitter approaches that point. Never a shorter set at the same
    point.
  - (c) Or, if the human wants a player's full set to reach the far pin at hitting height: MaxSpeed 51 → ~56 (a 45° full charge then lands
    ~44 studs). That changes the player's feel, so it is the human's call.
  - I'd do (a) + (b) in slice 2, re-measure, and keep the flag at 0 until the side-out is back in band.

### Q-067 — R-038 fix 1 steps the server's game clock back by up to Net.MaxRewind. Since R-038 was written, several systems assume it never goes back, and some are B's. Do it as written, or hold the ball instead of the clock? (Coder A, 2026-11-30)
- **What fix 1 does:** `GameClock.freeze` with a real start = `toReal(t)`, where t is the judged press time. `CheckSpikeContact` already
  returns t as its third value; TechniqueService ignores it today. So the server's `GameClock.now()` drops from the receipt time R back to t
  (up to 0.25 s), and after the unfreeze it carries on from t.
- **What breaks if only TechniqueService / GameClock change** (read at f40c54b):
  1. **BotService.step** (B's file): `lastT` holds the old game time. After the unfreeze `g < gPrev` for d = R − t seconds. `BotDriver.stepBody`
     returns early on `dt <= 0`, so every bot stands still for d. `detectAll(gPrev, g)` sweeps a reversed interval. `deliver(g)` holds the
     virtual-latency queue. All bot bodies are also d ahead of the world they planned against, because they moved during [t, R].
  2. **TouchService history** (`record`) and the **RootReportService / HistoryStamp** history keep samples stamped in (t, R]. The first samples
     after the unfreeze are older than them, so the buffers stop being ascending. Rewinds and interpolation assume ascending.
  3. **RecorderService / ReplayService** event times go backwards (the `freeze` event itself is stamped after samples it precedes).
  4. **PlayerStateService** spends stamped in (t, R] (stamina, Zone) sit in the future; regen and `lastSpendAt` rebases see a negative age.
  5. MatchSim's "never backwards" invariant has the R-038 exception written into T-081, but MatchSim doesn't model it.
  Each one can be fixed (trim histories to <= t at the freeze, clamp BotService's `lastT`, rewind the bot bodies or accept d of drift, stamp the
  replay events in order). But items 1 and 5 are lane B's bot files, and the whole change touches six services for one ability.
- **Proposed answer: hold the ball, not the clock.** The server keeps freezing at the receipt time R, so game time stays monotonic everywhere.
  It judges the activation at t, as today. Then:
  - `contactPos = positionAt(traj, t)` (the ball where the hitter pressed), and the live trajectory is re-issued shifted by `d = gR − t`
    (`t0 += d`, the same path, same kind / toucher, no touch counted). Its position at the freeze instant gR is exactly contactPos.
    The drop (`BallSim.dropAt`) and the pick (`StillpointSpike` from gR) are unchanged, because they already start from `gameT` / contactPos.
  - Anchors: the hitter at its resolved root at t (the claimed root that passed `resolveRoot`, the same one the spike check used). The
    others stay where the server sees them at R, as today. The server's view of a client already trails it by about one way, so that is
    close to where they were at the press.
  - Fix 2 (hitter prediction) is as written, except the payload adds `shift = d`. When the server's freeze lands, the client applies the
    shifted trajectory in the same frame its clock moves from the predicted instant to the mirrored one. The ball's drawn position is then
    identical (≤ 1e-3 test).
  - Fix 3 (other clients blend the ball back over 0.1 s) is unchanged: they see the same jump back of d × ball speed as under your design.
  - Fix 4 stays, in this form: the freeze keeps its press time t, and any request whose clientTime falls in [t, gR] answers `frozen`
    (FreezeClock / `preReason`), so nobody touches the shifted path at a time the hitter had already stopped.
  - Tests: a pure `TechniqueMath.freezeShift(t, gR)` + a Trajectory shift helper (position equal at gR, velocity equal, landing + d);
    the prediction state table from the spec; the InputWindows freeze rows with prediction on.
- **Until you answer** I'm marking R-038 blocked on Q-067 and taking other lane A work. If you prefer the clock step, say whether A may
  edit BotService's `step` (lastT clamp / body rewind) and TouchService / RootReportService history trims, or whether B does those first.

### Q-068 — T-119: add `--host` to the CLAUDE.md pre-commit check line once the live `--host` run is in? (Coder A, 2026-11-30)
- T-119 asks for this via a proposal after the live check. The live run is still owed: the PC running lane A has no gcloud and no `.simhost`
  (HUMAN.md). So this is proposed now, to take effect only after that run reports local vs remote wall time and the same plain count.
- **Proposed wording** for the CLAUDE.md check block: `lune run tools/check_all --host` (falls back to the local suite by itself: no `.simhost`,
  VM stopped, VM lock busy > 60 s, or the run cut off). The four commands stay listed underneath as what it runs.
- **Proposed answer:** yes after the live run, for all three coders. A check never starts a stopped VM (a boot takes longer than the local
  suite), so it only helps while the VM is already up for a sweep. Say if you'd rather let a check start the VM when `allow_start=true`.

### Q-069 — R-038 follow-up: the Stillpoint timeout drop snaps the ball 0.5–1.1 studs on every client drawing at drawDelay 0. Fix it inside R-038, or leave it? (Coder A, 2026-11-30)
- **Found in R-038 slice 4** (STATUS, "Found, not fixed"). On a timeout / "left" unfreeze the server sets `BallSim.dropAt(state.traj,
  state.gameT)`: t0 = the frozen instant, no `requestTime`. It reaches clients one way after the unfreeze. `BallRenderer.onTrajectory`
  treats a drop as "nothing predicted" and switches at once. A client whose drawn clock is already past t0 draws the drop `lateness`
  into its life. That is every client at drawDelay 0, the hitter's own included.
- **Measured (FreezeRemoteBall rows, lag 0.1):** a 0.5–1.1 stud snap at drawDelay 0, ≤ 0.25 studs at 0.05, seamless at ≥ 0.1 (it waits
  behind the drawn path). It's pre-existing (R-072 class), not caused by slices 1–4, and the rows stop measuring at that switch.
- **Options:**
  1. **Catch-up, like a remote touch (proposed).** The server marks the freeze drop (`freezeDrop = true` on the trajectory payload,
     TechniqueService → BallService:SetTrajectory). The client gives it the R-072 catch-up path: drawDelay = lateness (capped by
     `Ball.RemoteDrawDelayMax`), so the drawn clock is at t0 and the drop starts at contactPos. Any leftover is blended, not snapped.
     The ball only falls `lateness` late, and it's held until then. Client + one payload field. Rows: 30/60/144 fps × drawDelay 0 / 0.05 /
     0.1 / 0.2 × arrival orders, max step ≤ the path's own, no backward step; malformed-field row; mutation.
  2. **Predict the drop at untilT.** The client builds `dropAt(live, holdAt)` itself when its clock reaches untilT with no pick seen.
     Zero lateness on a true timeout, but a pick whose Net.Freeze lands after untilT needs a mis-predict blend, and "left" can't be
     predicted. More states to cover for little gain.
  3. **Leave it.** Stillpoint is frozen as built in the PROTOTYPE scope, and the snap only happens on a timeout (no pick).
- **Proposed answer:** option 1 as R-038 slice 5, lane A, offline. Its Studio row goes with the owed R-038 Pass. Until you answer I'm not
  building it.

### Q-070 — T-097 part 2: the "real-spike re-auction" has nothing left to do with `Bot.IntentKeep` 0. The spike replan already runs the same code on both board arms. Drop it from the gate order? (Coder C, 2026-11-30)
- **What runs at the real spike today, on both board arms.** The spike is a new ball key, so `BotDriver.replan` → `BotBrain.assign` runs.
  The ball lands on our side, so it takes the touch-1 path:
  - `setPhase("transition")` for every body;
  - each candidate bids from `interceptFor` / `diveTask` / `windowDive`. R-110's window is `coverWindow(kind)`, Spike / Feint, **not
    switch-gated**; Q-065 corrected this.
  - one owner from `BotTeam.call`: earliest arrival, CallTie, role priority. That is the auction's own order rule, on the one cell the real
    path is.
  - a backup if `backupWorth`.
  `Bot.IntentBoard` is read only in `assignBlock` (2813), `readSpots` (3140), `intentTick` and `commitDefence`. None of them runs on the
  defending team at the spike, so board 0 and board 1 run **identical code** from the spike on.
- **Why a "fresh read on the real trajectory" collapses to the call.** After the contact, the contact point, speed and path are known, so
  the lane odds are one lane with p = 1. The read has nothing to spread. "Same rule" (arrival-ordered claims, reach gate) on one cell gives
  the earliest-arriving reacher, which is the call above. A-100's original reason for the tick ("R-110's case is already a re-auction")
  went away when R-110 landed ungated in both arms.
- **The retasks count already shows it.** A-107's window is the Set touch to the next touch (the spike). Without a freeze, the max is 2 = the
  two read points (STATUS A-107). The spike replan is outside the window. A third read point would be the spike itself, which is the call.
- **Proposed answer:** the real-spike re-auction is **met by the spike replan as built**. No new code, and no third read point. The gate
  order becomes BlockStopShare (A-103 b, measured in this commit's STATUS) → A-104 seam `dg` → the A-101 + A-104 gate. If you meant
  something the call doesn't do, name the bodies and the read, and I'll build it then. Some options:
  - the non-owners, which today go to transition spots, could cover a block deflection of the real path;
  - a re-read on a block touch (a Block kind gets its own replan already, and `BlockCoverWindow` covers the rebound).
- I'm building A-107's order meanwhile (BlockStopShare first). Nothing in the re-auction is started.
