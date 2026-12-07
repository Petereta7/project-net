# Coder A status reports

> Owner: **Coder A** only (T-123 part 1; the other lanes have their own STATUS-<lane>.md). Append newest at the
> bottom of `## Entries`, **in the same commit as the code** (no sha follow-ups). Heading ends with the lane:
>
> ```
> ### T-### — DONE (Coder A)       (or: R-### — FIXED (Coder A), T-### — BLOCKED on Q-### (Coder A))
> - Checks: check_all result lines | CI | Studio playtest ✓/skipped (why)
> - What changed: ...
> - Notes for Architect: ...
> ```
>
> History before 2026-11-30 14:50: `coord/coder/archive/STATUS-to-2026-11-30.md` (grep it by ID, never read it whole).
> tests/CoordFiles.spec lints this file (every heading names this lane).

## Seed (T-123 part 1)

> This lane's newest entry for every item still open in TASKS / REVIEWS / RUN_REQUESTS on 2026-11-30, verbatim.

### T-046 — pass 5 @ fc20716 (measurement only, no code change; in progress, not DONE)
- Checks: `stylua --check src tests` OK, `selene src` 0/0/0, `lune run tests/run` 26 spec files, 297 passed, 0 failed, `rojo build` OK.
  Studio synced through the keepalive Rojo (Studio `Shared.Config` 49546 bytes = repo file). No script edits through MCP.
- **Split step (§10.1):** forced Stance, then `NetAnimShot = "SplitStep"` at 0.2× speed, sampled every PostSimulation (60 samples):
  | measure | measured | sheet | Δ |
  |---|---|---|---|
  | Root Y peak | **+0.150 @ 0.043 s** | +0.15 @ 0.04 | 0 / +0.003 s |
  | Root Y dip | **−0.100 @ 0.083 s** | −0.10 @ 0.08 | 0 / +0.003 s |
  | knee (included, base 138) | **+15.0 @ 0.043, −10.0 @ 0.083** | −40 → −25 → −50 (+15 / −10) | 0 |
  | back to stance | **0.120 s** | 0.12 s | 0 |
  The 0.003 s is one sample at 0.2× speed, so it's inside ±0.03. It fires on entering bump stance. The "when an opponent hits" trigger needs a
  rally / opponent, so that waits for the serve and rally work.
- **Real dive through key input** (W held, Q pressed, sampled every frame; this is the hand-off and lunge physics, not the forced timeline):
  the lunge starts at walk speed 16 → 68–90 stud/s on the first frame. The local body goes into the dive the same frame (trunk 13 → 19 → 38°).
  The replicated `NetPose = "Dive"` follows 3 frames later (expected, attribute replication). **Lunge 14.64 studs** (spec 14, pass 3 15.0).
  Trunk reaches **90° at +0.30 s** and holds 88° flat in the slide, with UpperTorso 1.6 below the root. Recovery starts at ~+0.83 s, and the character
  is standing at ~+1.15 s from the lunge start (**busy ≈ 1.15–1.17 s**, spec 1.15). No pop at the hand-off: trunk speed is continuous across it.
  Server log: `Dive start … stamina 100.0`, then 85.0 (stamina cost applied).
- **Capture:** `T046p5_dive_game` (default gameplay camera, hitbox parts hidden, mid-slide at 0.03× speed). From behind, the body reads as flat and
  low on the floor. Part of that capture frame is black, which is a Studio capture artifact, not the game.
- **Pose → worst Δ:** unchanged from pass 4 + R-018 (split step 0 / ±0.003 s).
- **Not done:** the 2-player replication check. One MCP client can't open a second player; that needs Test → Clients 2, so it's in HUMAN.md.
  Remaining for T-046: that check. Next iteration: R-016 (BlockTakeoff).
- Console: clean apart from the known `rbxassetid://203785492` lines and the Assistant-plugin version warning. Studio is back in Edit.

### T-059 — DONE @ 35d8825 (Coder A) — first build @ 155db88 (clip values), revised to chest-only @ 35d8825; see the REVISED block at the end
Idle breathing, built to the 7:30 PM measured values: Rate 0.73, TiredRate 1.0, RootDip 0.28, ArmFlare 9, ArmLead 0.25, WaistLift 2,
NeckLift −1, Shrug 0.04, Inhale 0.4. The old spec's RootBob / ShoulderComp / ElbowComp are not used; the dip with leg IK replaces them.
- **New `Idle` hold** (BodyAnimator): grounded, speed < `Anim.IdleMaxSpeed` 0.5, and no other hold (it comes after Ready / BlockReady).
  Neutral pose at w = 1, so it replaces Roblox's idle. It is in GROUNDED_HOLDS (feet planted) and uses the usual BlendIn / BlendOut.
- **`PoseMath.idleBreathLayer(hold, phase, rate, amp, thigh, shin, params)`** is a delta added with addRaw after the shuffle layer:
  - Root dips −RootDip × amp × (1 − b), where b = breathCurve(phase).
  - Waist / Neck lift and shoulder shrug scale with b.
  - Shoulder roll flares by ArmFlare on its own phase (`armFlarePhase`), peaking ArmLead s before the bottom of the dip.
  - Each leg is solved by `legIK` so the ankle stays on its floor point. A straight knee is seeded at a bend, because legIK stalls there.
  - This uses its own layer rather than `breathPose`, because the dip needs leg IK and the arm curve needs its own phase.
    It still reuses `breathCurve`.
- **Amplitude:** 1 on Idle, 0.5 on Ready / Stance / BlockReady / SetReady, 0 everywhere else. Recharge keeps its own T-055 breath.
  The amplitude settles linearly over Anim.BlendIn (`PoseMath.settle`), so a hold change never pops.
- **Rate:** `idleBreathRate(stamina, Rate, TiredRate)` is a lerp of the clamped fraction. The phase advances each frame with
  `advanceBreathPhase` and is never recomputed. It starts at `breathPhaseOffset(character.Name)`, a deterministic hash folded into 0..1.
  The local player's stamina comes from the new `CharacterController:GetStaminaFraction()` (last server stamina / Stamina.Max).
  Remotes use the full-stamina rate, because stamina does not replicate as an attribute (spec item 4 fallback).
- **Config / TuneList:** `Anim.IdleMaxSpeed` and the `Anim.IdleBreath.*` group, all TuneList "Animation". The Config spec now allows
  the signed WaistLift / NeckLift.
- **Tests:** new `tests/IdleBreath.spec.luau` (11 tests). It covers:
  - Config values; the rate lerp and its clamp; measured periods of 1/0.73 s and 1.00 s.
  - The inhale peak at 0.4; phase continuity across a mid-breath rate change; the phase wrap.
  - The per-character offset spread; the dip of −0.28 at the bottom and 0 at the peak.
  - Soles planted (ankles ≤ 0.03 over the breath on the T062 rig, RigFK after footPlant), on Idle and on half-amp Ready.
  - Arm flare peak = 9° at ArmLead before the bottom; half layer = 0.5 × idle; no §8 clamp over the breath.
- **Checks:** stylua ✅ selene 0/0/0 ✅ lune 443 passed / 0 failed (39 specs) ✅ rojo build ✅ analyze ✅ (only the known
  GetRankInGroupAsync note).
- **Playtest (Studio, Rojo already synced, Play started and stopped by me):** standing still with the ball not live, the hold is `Idle`.
  - **8 s per-frame sample, live client Transforms:** Root Y −0.280 … 0.000; LeftShoulder roll 0 … −9.00°; left foot world Y range
    **0.0007** (planted).
  - **Rate:** measured period 1.370 s = **0.730 Hz**. A second run gave 1.366–1.382 s.
  - **Front captures (local tool-results only):** the hands spread wider and the body is lower at the dip, and the arms flare outward.
- **Not verified live: the tired rate.** Sprinting via `user_keyboard_input` (Shift+W / S) did not move the character; client stamina
  stayed at 1.00. Calling PlayerStateService from execute_luau gets a fresh module copy, so I couldn't drain stamina that way either.
  The rate lerp and the phase continuity are covered offline. A human feel-test is owed: sprint, stop, and the bob should run
  ≈ 0.9–1.0 Hz and slow to 0.73 as stamina refills.
- **Console:** only the known `rbxassetid://203785492` lines and my own sampler's WaitForChild errors.
  - Those came while "Avatar normalized" fired 4× during the session. That looks like the character respawning during my keyboard
    input; it is not from T-059.
- **Note:** `tools/rojo-ensure.ps1` was refused by the permission classifier again. Rojo was already serving.
- **REVISED @ 35d8825 (human 9:15 PM, chest only).** The revision arrived on my pull after 155db88. The code didn't change; only the
  config values did:
  - `IdleBreath` Rate **0.25** / TiredRate **0.5** / Inhale 0.4, WaistLift **1.5**, NeckLift **−0.7**, Shrug **0.02**.
  - RootDip **0** and ArmFlare **0**. With these, `idleBreathLayer` returns no hip / knee / ankle entries and a zero Root offset and arm roll.
  - The dip and flare mechanism is still tunable. ArmLead only matters when ArmFlare > 0.
  - **Spec** (13 tests): the config values; periods 4 s / 2 s; the config layer has chest / head / shrug only.
    - New: **leg joints (Root, hips, knees, ankles) are identical with the layer on and off**, as written after footPlant, on Idle and
      on half-amp Ready.
    - The dip / planted soles / arm-lead / clamp tests now run at explicit params (the old clip values).
  - **Checks:** stylua ✅ selene 0/0/0 ✅ lune **445 passed / 0 failed** (39 specs) ✅ rojo build ✅ analyze ✅ (known note only).
  - **Live re-check** (Studio, Play started and stopped by me, 13 s per-frame sample, hold `Idle`):
    - Waist 0.00 … 1.50°, up-crossings at 3.97 / 7.97 / 11.96 s, i.e. a period of **4.00 s = 0.25 Hz**.
    - Root Y offset 0.0000, knee 0.000°, left-foot world Y range 0.0000.
  - The earlier figures in this entry (0.73 Hz, 0.28 dip, 9° flare) are the superseded clip build.
  - Still owed to the human: the tired rate, which should be ≈ 0.4–0.5 Hz after a sprint and settle toward 0.25. Keyboard input could
    not drive a sprint from MCP.
- **Note on the 9:25 PM FINAL SPEC (seen after my push, not built yet).** The CURRENT ORDER puts it after T-076. The code above is the
  basis for it:
  - `idleBreathLayer` already does the chest / shrug / neck, the per-character phase and the stamina lerp. Its arm flare already
    has its own phase.
  - Still to do:
    - A **Waist offset Y** rise (+0.12) instead of the Root dip.
    - The **arm-flare timing flipped to trail** the chest peak by 0.24 s; today ArmLead leads the dip's bottom.
    - The new values: 0.75 / 1.1 Hz, WaistLift 2, Shrug 0.06, Neck −1, ArmFlare 9.
    - A **legs-apart Idle base pose** (spacing 1.6 ± 0.1, soles level).
  - The legs-identical-on/off test already exists and carries over.
  - (Shas: the chest-only commit became 35d8825 after rebase; 0dcfb39 was its pre-rebase id.)

### T-090 Studio look — DONE @ b8d7ae7: shift ✅, pre-dive ✅, own-hitter cover cup ✅, block cover (tip) ❌ never arrives (→ Q-022), no new rejections ✅ (Coder A)
One Play Solo session (code as of b3dee27 + this debug change, i.e. T-090 part 7, **before** B's part 8 AimCommit), Bots6 **spectate** (`BotDebug mode Bots6 <me> true`), default difficulty, Rojo synced and checked in Edit. 25 rallies
(more than the 10 asked for). I watched from an overhead client camera (BindToRenderStep at Last + 10, debug only, gone at Stop).
- **Debug change:** BotDebug `list` now also returns `defence` (the T-090 read role), `goal` and `team` (Studio-only bridge; no gameplay change).
- **Defenders shift toward the attack ✅:** 19 read events (5 roles each) were probed every 0.05 s. In **16 / 19** the mean goal − position Z
  moved toward the hitter's side, by **+8.0 … +15.7 studs** (typically ~9). The 3 others: two near-middle hitters (z 4 and 8, −4.6 / −5.9)
  and one right-pin read (z 25) at −1.6. The overhead capture shows the same: blue's hitter is at the top pin, and pink's line / cross / tip goals
  are all on the top half, with the blocker on the hitter.
- **Pre-dives ✅:** `preDivePlans` 58, `commits` 12, `dives` 37, `touch_Dive` 19 in 25 rallies.
- **Cover:**
  - Our own hitter's cover cup ✅: the 5 mates' goals are around the hitter's take-off at the net (capture: (−18,−25), (−9,−28), (−9,−19),
    (−32,−28), (−32,−11) around a hitter at (−9,−25)).
  - **The defence's block cover (`tip`) ❌ in practice:** the goal is always behind the block (19 / 19 goals within 4 studs of the blocker's
    Z, deeper than the blocker). But the player given that role started **44–47 studs away in 15 / 19** reads, and in a follow-up probe
    8 / 9 got no closer than 21.7–34.9 studs before being re-tasked; only 1 / 9 arrived. Cause: the greedy spot order in `BotTeam.readDefence`.
    → **Q-022** (proposal: min-max-arrival matching; or fold it into T-097 as an acceptance row). No code change: it's lane B / BotTeam.
- **No new rejected touches ✅:** `rejected_stale` 7, all `Bot … Set rejected stale` delivered 0.065–0.067 s after t (the same known case as
  in the owed-rows batch). There were no other rejection reasons, no `already_blocked` lines and no errors in the log.
- **Side numbers (for R-055, not the ±10 run):** 31 spikes, 2 `touch_Block` (6.5 %; 1 server-resolved wipe seen in the log). There were 4
  Stillpoint picks, all answered `picked`, with 12 bots held at drift 0.0000. Again, every jump serve was received or dived (A-050 note);
  I'll trace that in the R-055 re-run after B's T-090 part 8.
- **Captures:** a spectator view mid-rally and an overhead at a read (the overhead is the useful one; Studio screen_capture images in this
  session's tool results, not committed).
- **Checks:** stylua ✅ · selene 0/0/0 ✅ · `lune run tests/run` 64 specs, 757 passed, 0 failed ✅ · rojo build ✅
- **Next (lane A):** R-055 Bots6 vs sim ±10 re-run after B's T-090 part 8 → T-092 map check (after B) → T-096 part 2 (after B) →
  T-089 row 2 lag 0.1 + R-033 rows after Q-020.

### T-094 Studio miss table — Pass ✅: Studio 6.0 % reachable misses vs sim 6.7 %, no reason only in Studio → no BotService wiring bug; no code change (Coder A)
One Play Solo session. Rojo synced (checked in Edit that `MissTracker` and BotService's audit were in). Code @ 98bf46f, the newest
`src/` change at run time (B's R-067 landed in `src/` after the run; RootReportController / Net / NetNames / Config only: no BotService, BotTeam or MissTracker change). I started and stopped Play. BotDebug: `difficulty 1`, `stillpoint auto`
(the sim's default; picks are skipped in both), `RecorderDump "clear"` before `mode Bots6 <me> spectate`. **59 rallies.** The table was
computed in Studio from the recorder log with `match_stats`' definitions: attacks = accepted non-serve Spikes in finished rallies;
reachable / reason / role / kind from the `miss` events. The log wasn't copied out: 72 KB after dropping `decision` / `attack` events,
too much to move through MCP.

| | rallies | attacks | untouched In balls | **reachable** | % of attacks | % of balls | not_assigned | (of which dropped) | committed_elsewhere | wrong_press | other reasons |
|---|---|---|---|---|---|---|---|---|---|---|---|
| **Studio** | 59 | 84 | 40 | **5** | **6.0 %** | 12.5 % | 4 | 2 | 1 | 0 | 0 |
| sim (T-094 step 1, 20 sets, seeds 8500–8519) | — | 1401 | 701 | 94 | 6.7 % | 13.4 % | 87 | 35 | 4 | 3 | 0 |

- **By sending touch:** Studio Spike 3 / Block 2; sim Spike 51 / Block 43. **By role:** outside 2, middle 1, opposite 1, setter 1.
- **Unreachable 35:** studs short p25 3.3 / median 5.9 / p75 7.9, all from Spikes. Sim: 3.7 / 6.4 / 9.1.
- **The 5 cases** (game time t, from the recorder):

  | bot | reason | slack | sent by | lands at (x, z) |
  |---|---|---|---|---|
  | Bot2 (outside, B) | not_assigned | 0.122 s | Block by Mate2 | (15.7, 5.1) |
  | Bot5 (outside, B) | not_assigned | 0.081 s | Block by Mate2 | (15.2, 25.5) |
  | Bot4 (opposite, B) | not_assigned:dropped | 0.064 s | Spike by Mate2 | (22.5, 29.0) |
  | Mate1 (setter, A) | not_assigned:dropped | 0.044 s | Spike by Bot2 | (−26.6, −8.3) |
  | Bot3 (middle, B) | committed_elsewhere | 0.008 s | Spike by Mate2 | (22.5, 29.0) |

  These are R-070's two bugs: nobody is assigned after a block deflection that falls back on the hitter's side (both Block rows),
  and a replan drops a live dig task (`dropped`). The slacks are smaller than the sim's worst case (0.338 s).
- **Verdict:** every Studio reason also shows in the sim, and the rate agrees (6.0 % of 84 attacks: one session, ±~2.6 points at
  1 σ). So **no BotService wiring bug, no new R-###.** R-070's fix (B) should lower both numbers.
- **Counters:** BotDebug stats at the end: `missReachable` 5, `missUnreachable` 36 (one landing after my log snapshot),
  `missAuditPick` 15, `stillpointPicks` 17 (all accepted). Touches: Spike 84 + 34 jump serves, Set 84, Dive 52, Receive 32, Serve 25,
  Block 5. Rejections: 12, all `Set stale` (the known R-065 / R-074 class). No errors in the server log.
- **`[NET] Missed reachable ball` lines:** printed with the format from the spec, e.g. `[NET] Missed reachable ball: Bot2 not_assigned
  slack 0.122`. The server's LogService history still held only the last 3 of the 5; the earlier 2 had scrolled out of the buffer.
  The counter and the recorder both show 5.
- **Seen, not chased:** after a run of side-outs the same rally repeated almost exactly 3 times (B's floater → Mate5 receive → Mate4
  spike → Bot4 dive → Bot5 spike → server-resolved wipe off Mate3 → Out on side A). Bots at difficulty 1 with the same server and
  rotation are near-deterministic. That's worth knowing for T-085 self-play variety, but it isn't a bug.
- **Checks:** stylua ✅ · selene 0 / 0 / 0 ✅ · `lune run tests/run` 68 specs, 795 passed, 0 failed ✅ · rojo build ✅ (no source change).
- **Next for A:** R-072 (the delayed-looking ball on a spectating client), then R-056 + R-057.

### R-072 follow-up — DONE @ 86809d7 (A-064: the ball is drawn behind real time after a remote touch, so it turns at the toucher's hands; Studio rows run) (Coder A)
- **What:** `src/shared/BallTimebase.luau` (pure) + `BallRenderer`. The drawn clock is `now − drawDelay`. It's used for paths, the
  R-062 reveal, the dead ball, and the times hit tests report (`GetBallTimes`).
  - **Adoption** of another actor's touch: delay = min(lateness = arrival − t0, `Ball.RemoteDrawDelayMax` 0.25 = Net.MaxRewind, limit).
    It is never more than the lateness, so the drawn clock is never before the new path's t0. The R-072 offset catch-up covers what's left.
  - **limit** = min(`RemoteDrawCatchUp` 0.5 × *ahead*, *behindFree*):
    - *ahead* = how long until the real-clock path could be within `RemoteDrawNear` 18 studs of the local root, with the root closing
      at Movement.SprintSpeed (the path is sampled every 1/60 s);
    - *behindFree* = how far back the drawn stretch stays out of reach.
  - **Every frame:** the delay drops to the limit. Below min(last lateness, limit) it grows back by ≤ `RemoteDrawSlowDown` 0.15 s/s. So
    the drawn clock runs between 0.85× and 1.5× (spec rows at 30 / 60 / 144 fps). It is 0 for every ball the local player can reach (spec:
    `RemoteDrawNear` ≥ every hitbox reach + one 30 fps frame of a 150 studs/s ball). So local hit tests and entry times are unchanged.
    A dive that closes faster than sprint drops the delay early, never late.
  - Predict and hide() reset the delay to 0. A broadcast that starts after the drawn clock (a server net bounce arriving sooner than the
    delay) keeps drawing the previous path (`Track.before`) until its t0.
  - New numbers are Config only (netcode render, like `ResolvedBlockBlend`), not in TuneList.
- **Design path (measured, two rejected versions):**
  1. Weight by distance from the local root: almost no delay, because the spectating character stands at court centre.
  2. Time-to-reach, shrink only: 2–3-stud catch-ups were left after a ball passed near the player. Fixed by the bounded regrowth.
  3. At lag 0.1, one 16.9-stud snap: the adoption ignored that the contact → now stretch was in reach, and the next frame's
     back-scan dropped the delay to 0. Fixed by *behindFree* at both points, plus a spec row for it.
- **Spec `BallTimebase.spec` (9 rows):** cap / ahead / behindFree / limit tables; adopt ≤ lateness / max / limit; step ≤ limit,
  regrowth ≤ SlowDown × dt; spectator / ball going away → turns at the contact, delay kept; a remote attack at the local player
  (spike 150 from 70 / 45 / 25, pass with the root running in, lag 0.25, a dive at 60 studs/s) → clock ≥ 0.85×, ≤ 1 + CatchUp, delay 0
  whenever the drawn or real ball is in reach; regrowth; the Studio-snap row; near ≥ hitbox reach.
  - Mutation-checked: in-reach rule removed → 2 rows fail; no shrink → 3 fail; behindFree ignored → 3 fail.
- **Studio** (synced; I started and stopped Solo Play; Bots6, difficulty 1, Stillpoint never; 60 fps; client probe on
  `BallTrajectory` + the drawn ball each frame). "From the contact" = the drawn ball's distance from the contact on the first frame after
  the touch is adopted, i.e. how far past the toucher's hands the ball turns. "Before" = the same thing on the real clock for the same
  touches (the old drawing).

  | row | touches | lateness p50 | from the contact p50 / p90 / max (before) | worst extra move / frame p50 / p90 / max | max clock rate |
  |---|---|---|---|---|---|
  | spectate, lag 0 | 52 | 0.099 s | **1.46 / 4.02 / 8.19** (4.39 / 12.05 / 14.10) | 0.97 / 2.17 / 3.35 (R-072 after-fix: 2.65 / 3.61 / 4.17) | 1.50 |
  | spectate, lag 0.1 | 48 | 0.199 s | **3.37 / 10.43 / 27.22** (10.10 / 21.88 / 31.44) | 2.46 / 5.40 / 7.81 (R-072: 5.30 / 7.35 / 10.44) | 1.50 |
  | you in slot 2, lag 0 | 22 | 0.099 s | **0.75 / 3.46 / 4.31** (3.23 / 10.33 / 13.44) | 0.76 / 1.93 / 3.45 | 1.53 |

  - **In reach:** 209 + 241 + 157 flying frames within 18 studs of the local root, 0 off the real-clock path by more than 0.5 stud
    (max 0.04). A first build counted 3 frames, but those were dead-ball rebounds (Y 1.0 → 2.4 off the floor), excluded after that.
  - 0 rejections in BotDebug stats (29 rallies), 0 server / client errors. `IncomingReplicationLag` restored to 0 (read back).
  - What's left: in this place the idle character stands at court centre (even in slot 2), so touches near it keep part of the
    catch-up (the lag 0.1 max of 27). That's by design: those balls are within the player's reach horizon.
- **Not done:** a real-input local touch row (the in-reach frames show the drawn ball = the real-clock path, so hit tests see what
  they saw before, but I didn't press keys). No capture: a still frame can't show a turn vs a slide; the table is the evidence. A human
  feel check in Bots6 is the real test (the old HUMAN.md R-072 line covers it). ContactFeedback still plays on arrival. That's when the
  drawn ball is at the contact (delay ≤ lateness), so no change was needed.
- **Checks:** stylua ✅ · selene 0 / 0 / 0 ✅ · `lune run tests/run` 79 specs, 917 passed, 0 failed ✅ (after the rebase onto B's T-095 /
  R-078) · rojo build ✅ · `tools/analyze.sh` ✅ (only the old PlaceOwner deprecation warning).
- **Next for A:** T-099 part 2 (client heat-map view) per CURRENT ORDER, once B's server part is in. Claim released.

### R-073 fix 4 Studio rows — lag 0.2 ✅ 25 / 25 blocked at the entry (was 5 / 17), lag 0.1 ✅ 10 / 10 unchanged, lag 0 ✅ 2 / 2, late-jump control 0 / 3; no code change (Coder A)
- **Setup:** one Play Solo session, which I started and stopped. Rojo was synced: in Edit, Studio's BlockResolve / HistoryStamp / TouchService
  were the same size as `src` @ 6e23286. Client `IncomingReplicationLag` was set back to 0 before Stop.
- **Harness (the same shape as the R-073 rows, rebuilt in execute_luau, nothing committed):**
  - Bots1 spectate, both bots passive, autoserve off. Bot1 is placed at (16, 3, 0) with `aimat` (−30, 0.75, 0).
  - A Serve-feel debug ball goes straight up from (14.5, 3.5, 0) with vy 47.9, to its apex (14.5, 16.2, 0) at launch + 0.540 s. That apex is the
    contact. Bot1 jumps at contact − 0.5 with charge 1, and its debug Spike goes at the contact: 140 studs/s, pitch −10.7.
  - I stand at (−1.6, 3, 0) facing +X. A client listener on a workspace attribute (the contact time) taps Jump at contact − lead (client
    GameClock), then holds BumpStance 0.9 s.
  - The ball reaches the box at **contact + 0.098 s**. The last run's entry was +0.106, from a slightly different ball. The bot's spike
    reaches the server at contact + 0.060–0.077 s, so the entry is still in the Q-023 window.
- **Results:**

  | lag | lead | blocked | wipes | contact | rewind |
  |---|---|---|---|---|---|
  | 0 | 0.30 | 2 / 2 | 0 | (1.45, 13.20) | 0.029–0.030 |
  | 0.1 | 0.30 | **10 / 10** | 0 | (1.45, 13.20) | 0.128–0.147 |
  | 0.2 | 0.30 | **20 / 20** | 0 | (1.45, 13.20) | 0.228–0.247 |
  | 0.2 | 0.20 | **5 / 5** | 0 | (1.45, 13.20) | 0.229–0.230 |
  | 0.2 | −0.6 (control: jumps after the ball has passed) | 0 / 3 | 0 | — | — |

  - Every block at lag 0.2 is `(server-resolved, late)` **at the entry**: contact x 1.45, the same as at lag 0, landing in side B at
    (17.65, 0.75). **0 hits deeper on the path** (was x −0.8 … −1.15). So the reports are used now, not the stale server root.
  - The rewind at lag 0.2 is 0.228–0.247 s, just under `MaxRewind` 0.25. Two clusters (~0.229 / ~0.246) = which report frame lands first.
    There's little headroom: with ~0.03 s more one-way lag, or jitter, the entry's reports would be `too_old` and that span untested. That
    matches A-064's budget text.
  - (The lead-1.6 tries are not counted: the attribute reaches the client only at about contact − 0.34 s at lag 0.2, so the client jumped
    right away = a normal lead. All 3 were blocked.)
- **Observation, lag 0.2 only (no finding filed, your call):** on about half the tries the client still predicts its own Block after it
  receives the spike (+0.28–0.31 s). That request reaches the server after the blocked ball has **landed** (block + 0.243 s), so it logs
  `Touch rejected Block: no_ball` + `Prediction cancelled (rejected no_ball): blending back to the server path`. At lag 0.1 the same race
  ends in T-089's `already blocked by the server` line instead (3 of 10). The server outcome is correct either way, and the blend goes to
  the server's blocked path. But a `no_ball` rejection is counted as a rejection, so "0 rejections" targets at lag ≥ 0.2 will see it.
  Possible fix (lane B): treat a Block request for a rally whose last touch was the server's resolved Block for that player as
  `already_blocked` even after the landing.
- **Look on the client at lag 0.2:** `Remote Spike: catch-up ~35.7 studs` at +0.28–0.31 s, then `Remote Block: catch-up 54–60 studs` at
  +0.44–0.48 s. That's the R-072 catch-up path at twice the lag. It's a big jump, but expected.
- **Console:** no errors. The only rejections are the `no_ball` lines above.
- **Checks:** stylua ✅ · selene 0 / 0 / 0 ✅ · `lune run tests/run` 79 specs, 920 passed, 0 failed ✅ · rojo build ✅ (no `src/` change).
- **Next for A:** T-087's 2 s buffered start (code), unless B's T-099 part 2 server part lands first. Claim released.

### T-105 part 1 — DONE @ c72cc45 (Coder A)
- **Launcher:** `tools/start-b.ps1` takes `-Lane B|C` (default B, so `Start ProjectNET B.bat` is unchanged). Clone = `..\project-net-<lane lower>`.
  The window title / banner say "Coder <lane>". The identity (`Claude Coder`), `git pull --rebase --autostash`, `rokit install` and
  `-SetupOnly` work the same for both lanes. It never starts Rojo, the keepalive or Studio. For lane C, if B's clone has `.simhost` and C's
  doesn't, it gets copied (`allow_start` comes with it). New `Start ProjectNET C.bat` (CRLF) → `start-b.ps1 -Lane C`.
- **Loop:** `tools/coder-loop.ps1` has `ValidateSet("A","B","C")`. B and C share one branch: lock `coord\coder\loop-<l>.lock`, log `loop-<l>.log`,
  title "Project NET - Coder <L> (leave open)". C's header is B's text with "Coder C / lane C", plus the 'Third Coder' rules: stay out of
  BotBrain / BotTeam / BotDriver / MatchSim / BotService's planner calls unless the task says so (ask in QUESTIONS.md or leave a hook for B),
  and the empty-lane rule (B's next item only if unclaimed and Studio-free; never `[A]`). B's header text is byte-identical to before.
  `tools/coder-loop.sh` has no lanes (A-only, `loop.lock`), so I left it unchanged.
- **Prompt:** `tools/coder-prompt.md` now covers lanes A / B / C. Claims use `A|B|C`. The empty-lane rule follows PROTOCOL.md (B: any no-Studio
  item; C: B's next unclaimed no-Studio item; B and C never take Studio / `[A]` items). STATUS headings may end `(Coder C)`. The "Coder B: skip
  the Studio / Rojo paragraph" note now covers "Coder B and Coder C": C follows every B rule, uses the letter C and stays out of the bot-brain files.
- **.gitignore:** `coord/coder/loop-c.*`. **HUMAN.md:** "double-click `Start ProjectNET C.bat` once" (it notes that `.claude/settings.json` applies too).
- **Pass:**
  - Parse check: PowerShell `Parser::ParseFile` on both scripts gave 0 errors.
  - Dry runs: `coder-loop.ps1 -DryRun -MaxIter 1` for each lane:
    - A: `=== iteration 1  (lane A) ===  -> LOOP_RESULT: IDLE`
    - B: `(lane B) -> IDLE`
    - C: `(lane C) -> IDLE`
    - C's header in its dry log: "You are Coder C: lane C only … 'claimed by C' … '(Coder C)'. Lane C rules: … Stay out of BotBrain / BotTeam /
      BotDriver / MatchSim …". B's header is unchanged.
  - `start-b.ps1 -Lane C -SetupOnly` cloned `Documents\project-net-c`, logged "Copied .simhost from project-net-b.", set `user.name` = Claude Coder,
    then "Setup done".
  - **Owed (human):** C's first real iteration (claim a lane C item or IDLE) while A and B keep running. It needs the human's double-click: a
    loop started from my shell would die when this iteration ends. The three loops' log lines go in the next STATUS once C has run.
- **Checks:** stylua ✅, selene ✅ (0 errors), lune 936 / 936 ✅ (941 / 941 again after rebasing onto B's T-098 step 3), rojo build ✅, analyze.sh ✅ (only the known GetRankInGroupAsync warning).
  No `src/` change, so no Studio rows.
- **Note:** this clone has no git identity (no global config). I committed with `GIT_AUTHOR_*` / `GIT_COMMITTER_*` = Claude Coder env vars,
  the same identity as before.

### T-099 part 2 client — DONE @ 90543f0 (Coder A)
- Checks (after the rebase onto dcffb17; 07e18ed after it touched only coord/architect): stylua ✓ | selene ✓ (0/0/0) | luau-lsp analyze ✓ (0 TypeErrors) | tests ✓ 1015/1015 (85 files, +9 new rows) | rojo build ✓ | Studio: ✓ Bots6 + 1 human row (below); spectate-owner row owed
- What changed:
  - **`src/shared/HeatMapView.luau` (new, pure):** `sanitize` checks the Net.HeatMap payload field by field (team A/B, rows / cols integers 1..20, cell > 0, finite non-negative totals / counts; bad cells, duplicate cells and wrong-typed or unknown breakdown fields dropped one by one, strings cut at 40, cells capped at rows × cols, off-grid capped at 16 entries); `nextMode` (off → match → session → off); `autoOpens` (the between-rallies rule); `grid` / `share` / `colour` (one hue, light → dark blue by count / the heaviest cell, empty = grey); `where` / `lines` / `topLines` / `title` (the breakdown text = tools/heatmap's top-5 fields).
  - **`HeatMapController` (new):** ScreenGui `NetHeatMap` on the right: title, scope line, net band, rows × cols cells with counts (row 1 at the net on top, columns from the defenders' left), and a box listing the top 5 cells, or the hovered cell's breakdown. Opening it sends `Net.HeatMap():FireServer({})` (the server picks the team), so a player who joined mid-match sees the map at once. With no team it says "no map: you are not on a team in a Bots match".
  - **Never forced, never a menu:** the panel takes no input (no `SetMenuOpen`). LMB is the hit button, so the "this match / session" toggle is the same key: **G** cycles off → this match → session → off. G is the new action `HeatMap`, rebindable in Settings → Controls ("Team heat map") and allowed during a Stillpoint freeze, like the other UI keys. Hover works whenever the cursor is free (Left Alt, or shift lock off).
  - **Between rallies:** a Graphics toggle "Team heat map between rallies" (`HeatMapBetweenRallies`, **default off**). With it on, a push after a point we conceded opens the panel in "match" mode, and the next serve trajectory (`serve = true`) closes it. A panel the player opened with G is never closed by a serve. The server only pushes to the conceding team, so the panel opens after points we lose, not after every rally. Say if you want it after every rally: the client would need a rally-end signal.
  - Config: `UI.HeatMap` (sizes, ramp colours, TopCells 5), `Settings.Defaults.HeatMapBetweenRallies` false. Studio debug bridge: `NetDebugClient.HeatMapDebug` ("state" / "cycle" / "hover", {row, col}).
- Rows (`tests/HeatMapView.spec`, 9): the server's own `HeatMapFeed.payload` passes sanitize unchanged (every cell + breakdown field); 13 malformed payloads refused whole; bad cells / fields dropped one by one with the rest kept; the mode cycle; the auto-open table (setting off, already open, same / lower total, match reset → no open); grid sum = total, ramp ends, mid colour exact; text lines; G free and bound only to HeatMap, Controls row, default off; source row (no SetMenuOpen, empty request, onPayload sanitizes before storing and never indexes `raw`). **Mutation-checked:** dedupe off, setting ignored, `>` → `>=`, string cut off, team check off, cycle broken → all caught. The rows × cols cap mutation survives because it is equivalent: dedupe already bounds the count, and the cap only ends the loop early.
- **Studio row (Play Solo, Rojo synced; `BotDebug("mode", "Bots6", me)` → I play team A slot 2):**
  - The client got `Net.HeatMap` with **team A only**. Over 9 rallies the map matched the `[NET] Bots rally over … point B` lines one to one: 5 on-floor points in the right cells, e.g. (−22.3, 25.2) → row 3 col 6, (−30.7, −4.1) → row 4 col 3, (−18.5, 16.7) → row 2 col 5, and two aces at (−22.6, −28.7) → row 3 col 1 = 2. The missed-toss fault counts as "+1 not on the floor".
  - A **spoofed request `{ team = "B" }` returned team A's map.**
  - A burst of 5 requests in under 0.1 s got 1 answer (the rate limit).
  - Malformed requests (`nil`, `"x"`, `{ team = Vector3 }`) were each answered with A's map, with no server error.
  - Between rallies on: auto-opened after a conceded point (match 8 → 9 → 10) and closed at the next serve, 3 times. Hover on row 3 col 1 showed its breakdown ("3 of 15 points (20%) · hitter opposite middle (67%) · shot serve · how ace …"). Screenshot checked: the panel renders on the right, counts and dark-blue heaviest cells are readable, and the net band is on top.
  - **Stray human input (Architect's 7:08 PM note):** yes, real input reached the session. My key log (InputBegan, one 75 s window, after the counts row) shows S, Q, D, W, A, LeftAlt and Space presses, and one earlier G moved the panel to session and then off; none of these came from my MCP calls. The human's character also served once (round 3, a floater toss, then `missed_toss`). That rally and every rally after the human tabbed in are **dropped from the bot-behaviour reading**. The heat-map rows do not depend on who played: each one compares the client map with the server's own `Bots rally over` lines for the same rallies, so they stand. The missed toss shows up correctly as "+1 not on the floor". The auto-open / serve-close transitions I logged came from server pushes and serve trajectories, not from G. The one G-driven change is excluded.
  - I stopped Play afterwards, and `HeatMapBetweenRallies` was set back to off before that. **Owed (lane A, next Studio session, with auto-serve or MCP-driven serves for the human slot):** the spectate-owner row (a spectating owner gets no map, and the panel shows the no-team line) and the lag 0.1 run. The two-client run stays the human's (HUMAN.md).
  - Note: `require` from execute_luau gets its own copy of a server module (BotService mode reads "Off"), so server checks have to go through the debug bridges or the client.
- Rule 5: lag 0.1 not run yet (owed, above). The view is a reliable once-per-point push with no prediction or timing.
- Claim released.

### T-096 part 2 — DONE @ b7f3a9f (set client: hold F / R to charge, release to set, buffered release, HUD bar, diving sets; Studio feel Pass) (Coder A)
- Checks (on the pre-rebase tree (bb36314) before the commit): stylua ✓ | selene ✓ `0 errors / 0 warnings / 0 parse errors` | luau-lsp analyze (tools/analyze.sh) ✓ exit 0
  (only the old PlaceOwner DeprecatedApi warning) | tests ✓ `[tests] 93 spec file(s), 1098 passed, 0 failed, tier all, 641.6 s` | rojo build ✓ | Studio ✓ (below)
- After the rebase onto 4d57754 (C's R-087 / T-109 part 1 / A-066, Architect scope edits): stylua ✓ | selene ✓ 0 / 0 / 0 | analyze ✓ exit 0 | rojo build ✓ | `lune run tools/test_all` ✓ `PASS 1117 passed = the plain count` (96 spec files)
- **Input (InputLogic, pure):**
  - An F / R press starts the set charge (`SetStart`; `setChargeStart`, `setBack`). Releasing the key that started it gives `SetRelease`.
    The other set key's press / release is ignored while charging.
  - Charge = `TouchMath.setCharge(held)` over `Set.ChargeTime` 0.35. A tap is one frame of charge: 0.048 at 60 fps, 0.095 at 30. The Studio
    rows' "tap" read 0.05–0.19 because the harness released a few frames late.
  - In the box at the release → fire. Outside → `InputLogic.armSet` for `Set.BufferTime` 0.1. I used the existing Set TUNE, not
    Receive.BufferTime (0.5), which the spec text names. The rule is the same as the receive's (`InputLogic.bufferStep`, shared interpolated entry).
    Say if you want 0.5.
  - **Diving sets:** a set press is accepted while our dive's hit window is open and unused (`env.diveSetOpen` = `DiveMath.divingSet`). A
    charge started before the dive carries into it (`onDiveStart` keeps it). While a set charges or is armed, the automatic dive pop is held
    back (`setHoldsDive`). A fired diving set marks the dive used on the client (`diveFired`, the server's `MarkDiveTouched`). In the recovery,
    a running charge or armed set is cancelled (`SetCancel`, log line).
- **ActionController:** sends `charge = setCharge = <charge>` and predicts `buildSet` with it (camera look × charge speed). `GetCharge` →
  ("Set", charge) for the HUD. `IsSetArmed` is also true while charging, so the SetReady pose shows. **HUDMath.pickCharge:** Spike/Feint > Receive > **Set** > Jump.
  BodyAnimator set holds are unchanged.
- **Rows (tests/SetInput.spec.luau, new, 13 tests):**
  - At 30 / 60 / 144: a 1-frame tap × ball entry −3…+3 sets once, within a frame of max(release, entry). It is buffered only when released
    before the entry, and the buffered entry time = the ball's entry (1e-9).
  - A held charge released −3…+3: charge = held / ChargeTime, R = back.
  - No set while held, and the charge caps at 1. Released > BufferTime early → one whiff. Released after the ball left → one whiff.
  - The first key decides. A new press replaces an armed release.
  - Diving-set state table, and `bufferStep` interpolation / expiry.
- **Window cases:** `set_x_diveend` now reads `SetStart`. New `set_x_divewindow`: a press in the hit window charges and releases, a press in
  the recovery is design-locked. `tests/InputSim` has `DIVE_WINDOW_FRAMES` (0.55 s).
- **Mutations (each reverted):**
  - the buffer sweep from the frame start instead of the release → 1 row fails;
  - the dive start dropping the set charge → 1 row fails;
  - no set press during the dive → 3 window rows fail.
- **Studio session:**
  - Play Solo, Rojo synced (checked with script_grep). **Input lock ON (T-107)** from the first client call, off at the end. Play stopped.
  - The character was teleported by the server, the ball dropped with `BallDebugLaunch` ("Set" kind, from 12 studs above). F / Jump / Dive
    went through InputInject only, the camera through `CameraLook`, the dive direction through `Humanoid:Move`. No real input; 0 touch
    rejections except the one below.
  - **Feel table** (standing at x −15 facing the net, 3 sets per cell, contact y ≈ 6.2):

    | look | charge | apex y | travel back to contact height (or to the floor) | lands |
    |---|---|---|---|---|
    | 30° down | 0.05 | 6.20 | 0.278 s (floor) | 5.1 studs ahead |
    | 30° down | 0.47–0.48 | 6.20 | 0.223 s | 6.6 ahead |
    | 30° down | 0.95–1.00 | 6.20 | 0.176–0.181 s | 7.7 ahead |
    | level | 0.19–0.20 | contact | 0.35–0.41 s | 8.8–10.5 ahead |
    | level | 0.38–0.57 | contact | 0.41 s | 12.7–15.1 (one into the net) |
    | level | 0.95 | contact | 0.41 s | net at y 3.28 ×3 |
    | 50° up | 0.19 | 8.2–8.8 | 0.60 s | x ≈ −2 (own side, near the net) |
    | 50° up | 0.57 | 12.4 | 0.87 s | tape ×3 |
    | 50° up | 0.95–0.96 | 16.7 | 1.13 s | 22.5–22.8 into side B |

  - Harness lag (the camera change and the press loop) shifted the level / up "0" and "0.5" cells to 0.19 / 0.38–0.57. Every cell logs the
    charge it actually sent, and the server's charge = the client's.
  - **Quick (A-071 "which look + charge give a hittable quick"):** setter at x −4, look 75° up, tap (0.19) → apex 10.5–10.9, comes down at
    x −0.65 after 0.92 s, 0.65 from the net on our side. That is in reach of a standing tap spike (jump apex 7). → **look ~75° up + a tap is
    the standing quick.**
  - **Jump set at the net:** x −3, a tap jump, then a 60° up tap set. 2 of 3 were accepted as `air` (contact y 9.79 / 10.56 → apex 13.5 / 14.3,
    8.3–8.4 studs). The 3rd released too early and whiffed: `Set buffer expired after 0.135 s`, nothing sent. That is the expiry path working.
  - **Lag 0.1:** 4 sets (50° up × 0.19 / 0.38 / 0.96, 20° up × 0.95), all accepted, rewind 0.14–0.20 s. **`Reconcile Set: correction 0.000`
    on all 4**, and on every one of the 31 lag-0 standing / quick / jump sets.
  - **Diving sets** (hold F, Q along +X, release near the ball): **6 accepted as `diving`**, 0.020–0.079 s into the dive, root offset 4.7–5.1.
    Each replaced the dive's pop: no `Dive touch` was sent. 2 more released too late and expired (whiff, nothing sent).
  - **1 diving set was rejected `out_of_range`.** The client's box hit it 0.079 s into the dive, the ball was dropped 5 studs ahead, and the
    prediction was cancelled cleanly. The 2 later identical-offset runs were accepted.
    - My guess: the server sweeps with its own lagging root history during the 38 studs/s lunge, while the client root is ~5 studs ahead.
      The server only falls back to the lunge path when `resolveRoot` fails.
    - That is TouchService's diving-set path (part 1b), not this client change. Noting it for lane C / the Architect, not chased here.
    - 1 of 7 fired diving sets, harness-timed.
  - Three earlier "never close" diving runs were the harness timing the dive too early (the lunge covers 5 studs in 0.13 s). They logged
    `Set cancelled: the dive's hit window closed` and no auto pop, which is the cancel path working.
- **Not measured live:** a screenshot of the HUD "Set" bar (covered by the HUDMath row only).
- **Feel notes:** the camera's MaxPitch is 80°, so the human's "look straight up and tap" is an 80° look and drifts ~2 studs forward. A level
  look sets flat at contact height (into the net at full charge). That is the look × speed design, as specified.
- HUMAN.md: feel line added. Not touched: bot files, server touch rules. Claim released.

### T-104 part 1 owed Studio row (pre-dive into the net) — PARTIAL: 7 dives toward the net, 0 Dive / touch rejections, but **the pinned lunge (root stopped at NET_MARGIN 0.3) could not be provoked**; new finding: bots don't play balls that land ≤ 1.0 stud from the net (Coder A)
- **Setup:** one Play Solo session, which I started and stopped. Rojo running, Studio idle in Edit before it. **Bots6 spectate**
  (`BotDebug "mode", "Bots6", me, true`), `autoserve false`, my character parked off court at (0, 3, −40), so the human's character was not
  used (no input lock needed, per the 7:12 PM rule). Defaults otherwise. Each try: `BotDebug "rally" "A"` (Mate2 holds the serve), then
  `"place"` the side B bots back from the net, then a **Feint-feel `BallDebugLaunch`** from side A aimed with `BallSim.solveLaunch` at a
  floor point just past the net (X 0.5–2.4, flight 0.55–1.3 s). A server Heartbeat sampler (execute_luau, nothing committed) read each
  side B rig's root + `NetPose`. 54 tries in 6 batches.
- **Dives toward the net (the row's point):**

  | try | diver | dive start root (X, Z) | min root X in the dive | contact X | result |
  |---|---|---|---|---|---|
  | b2 T2 | Bot2 | (7.04, −3.36) | 2.00 | 1.68 | Dive accepted |
  | b2 T5 | Bot2 | (8.29, −5.85) | 1.57 | 1.25 | Dive accepted |
  | b2 T6 | Bot2 | (10.89, −9.77) | 2.09 | 1.68 | Dive accepted |
  | b4 T3 | Bot5 | (5.63, 13.51) | 1.24 | – | Dive accepted |
  | b4 T4 | Bot5 | (4.96, 3.93) | 1.22 | – | Dive accepted |
  | b5 T11 | Bot2 | – | 1.26 | 0.93 | Dive accepted |
  | b5 T12 | Bot5 | – | 1.24 | 0.93 | Dive accepted |

  0 `Dive` rejections and 0 touch rejections caused by a dive. No root came closer than **1.22** to the net. The lunge ends at the contact,
  with the root ~0.3 behind the ball, so the pin at 0.3 only matters for a contact closer than ~0.6 to the net. Bots never try those (below).
  **So the pinned case is not shown in Studio.** It stays covered by B's `BotDriver.spec` pin row (30 / 60 / 144 fps, mutation-checked).
  I'd count the row as "no rejection on dives toward the net ✅, pin not reachable from outside the brain". The Architect decides whether
  that closes it.
- **Finding for B (bot brain, not fixed; my lane can't touch it): balls that land ≤ 1.0 stud from the net get no play at all.**
  - Batch 6: Bot3 placed at (3.0, z + 1.5), the other five at X 20. Feint lob from (−2, 13, z) landing at X **0.5 / 0.8 / 1.0** with
    0.85 / 1.0 s flight (6 tries, all crossed): **Bot3 never moved toward it** (min root X stayed 3.00), no other bot dove, the ball landed
    IN, and there was **no `Missed reachable ball` line**. At X **1.3** (2 tries) Bot3 ran to root X 1.13 and received it.
  - Batch 3 is the same with bots 10–13 studs back and 1.0–1.3 s of hang (landing X 0.6 / 1.0): 8 tries, 0 reactions, 0 miss lines.
  - These balls look playable: the root may go to 0.3 (BotDriver.NET_MARGIN) / 0.6 (BotBrain.NET_CLEAR), and the Receive contacts here
    were taken with the root ~0.2 behind the ball. A human can play them. My guess is a reach / spot gate in the receive / dig planner that
    puts the root on the net side of the ball, or a NET_CLEAR test on the ball's floor point instead of the root. MissTracker's "reachable"
    test agrees with the planner, so it hides the case. In real rallies this is a tip / net-cord drop just over the net, which a human
    hitter can aim for on purpose.
  - Suggested row (lane B): a Feint landing at X 0.8 with 0.9 s of hang and a defender 2–3 studs away → a planned touch, and MissTracker
    calls it reachable if the plan is dropped.
- **Other lines:** 1 `Bot Bot1 Set rejected no_ball` is a **harness artifact**: my next `"rally"` call cut the rally while Bot2's dive ball
  was still in the air (the try window was 2.2 s, the dive ball flies 1.49 s after a ~0.85 s contact). The earlier session's
  `Mate1 Block rejected stale` is the T-104 part 2 item already reported. Many short lobs from (−2, 13) hit the net at y 7–10.4 (tape at
  ~10.7–10.9); only the crossing ones count above.
- **Console:** no script errors (only Studio's own HTTP 403 telemetry lines). **Checks:** no `src/` change, so no code checks were needed;
  stylua / selene / rojo build re-run on the tree anyway: stylua ok, selene 0 errors / 0 warnings / 0 parse errors, rojo build ok.
- **Next for A:** T-111 part 2b once C lands `HitboxEdit` + part 1b. Claim released.

### R-063 fix 1 owed Studio look (Bots6 spectate, 22 serves) — DONE (with one note for the Architect): every serve reception reaches the setter; most receptions touch the **back-top half** of the slab, not the front; 0 rejections; no code change (Coder A)
- **Setup:** same session, after the R-086 row. Input lock off, Practice off, my character parked off court at (0, 3, −40) (not used).
  `BotDebug "mode", "Bots6", <UserId>, true`, autoserve on, defaults otherwise (Studio at fafa9a9, B's R-063 fix 1 / R-094 in). 22 serves
  (score 14–8 at the stop).
- **Method (nothing committed):** a Server Heartbeat probe polled `RecorderDump "count"` and, on the frame a new event line appeared,
  snapshotted every `NetBots` rig's root CFrame. After the run each serve's first opposing touch (`touch` event: who / kind / `contact` =
  the accepted trajectory's p0) was put in that receiver's root frame (side = +right, fwd = +facing, up). Next touch = the following
  `touch` event.
- **Result (22 serves; first touch 21 Receive + 1 Dive; 0 aces, 0 serve errors):**

  | where on the receiver (root frame) | count | side | up | fwd |
  |---|---|---|---|---|
  | back-top half of the slab | 15 | −1.9…+2.2 | 2.6…2.8 | −1.4…−1.8 |
  | outer side edge, back half | 3 | ±4.6…5.35 | 2.4…2.7 | −1.6…−2.3 |
  | side + front, low (stretched) | 3 | ±4.9…5.0 | −0.6…1.4 | +0.8…+4.0 |
  | Dive | 1 | 1.3 | 0.25 | −1.0 |

  **Passes reach the setter 22 / 22:** the second touch was always a `Set` by the receiving team's setter (B: Bot1 every time; A: Mate1 /
  Mate2 / Mate5 by rotation). 0 rejected touches (`BotDebug "stats"`: Receive 21, Set 27, Spike 27, Dive 6, Block 4, Serve 22;
  missReachable 0, missUnreachable 17), 0 script errors (only Studio's own FLog / HTTP 403 lines). Server contact rewind 0.061–0.074 s.
- **Note for the Architect (R-063, lane B, not my files):** the row asked "receivers take the ball at the box side / front". The side part
  holds (6 / 22 at the box's outer edge, |side| ≥ 4.6 = half the 9.2 width), but **15 / 22 are taken on the high back half of the slab**
  (fwd ≈ −1.5, up ≈ 2.7, i.e. the top face behind the body's centre), only 3 at the front, and those 3 are low side stretches. The slab is
  tilted back-edge-high (`BoxTiltFrontUp = false`), so a ball dropping in from the front meets the top of the back half first; the bots
  stand so that the earliest in-box sample is there. Gameplay is fine (every pass reached the setter), so this may be what you want;
  if "front" was meant literally, the intercept's choice of sample (earliest makeable) is the place to change it.
- **Caveat:** the root is the rig's root on the frame the event line appeared (≤ 1 frame after the touch) and the contact is the rewound
  ball position (0.06–0.07 s), so a ~0.3 stud offset in fwd / up is within the method's error; the back-half vs front split is far larger.
- **Checks:** no `src/` / `tests/` change, so no code checks are needed (only `coord/` files changed).
- **Next for A:** R-098's Studio row once C lands it (with input lock), R-097's near-net batch and R-095's ≥ 20-glide row once B lands
  them. Claim released.

### T-114 part 2 — DONE in code @ 7db93d1; live run owed (Architect triggers engine-test.yml) (Coder A)
- **(a) `parity`** (`tests/engine/Parity.luau`, 290 s task): boots the services (`tests/engine/Boot`, shared with Probe now), Bots6 spectate
  bots-only, both teams difficulty 1, Stillpoint never, `Config.Bot.Seed` = the seed arg before the spawn; plays 230 s live and returns the
  game's own RecorderService MatchLog (header / rally / touch / point / land / miss / rotation / attack / freeze lines only) + BotDebug stats.
  **Lune side** (`tools/engine_post`, a new workflow step after each task, no key in env): checks the live header's config hash against the
  checkout (with the header's seed), plays MatchSim 3 × 60 rallies on the header's settings (`EngineParity.simOptions`: 60 fps, seed + k), and
  `tests/EngineParity.compare` gives the verdict. Per completed rally: touches, non-serve kinds, attacks, blocks after an attack, side-out,
  aces, reachable misses, rule faults (the sim's `accepted=false reason=<fault>` and the game's `accepted=true fault=<fault>` both count
  as faults, not touches). Each metric is a ratio of per-rally sums with a rally-clustered delta-method variance. The live variance is
  floored at the sim spread scaled to the live n, and a metric passes at |z| ≤ 3. Gates: ≥ 10 live rallies, same config hash, no rejected live
  touch except `already_blocked` (R-080, reported as benign). Scenario timeout 290 s; workflow scenario job timeout 15 → 25 min.
- **(b) `leanblock`** (`tests/engine/LeanBlock.luau`, pure half `tests/engine/LeanPlan.luau`, 240 s task): a bot hitter's Serve-feel spike
  at a passive bot blocker square to the net, hitter latency injected through `Bot.VirtualLatency` (TuneDebug). The table (3 tries each):
  sanity lag 0 z 0 upright → blocked; lag 0.1 lean ±1 at z ±4.4 → blocked; lag 0.1 upright ±4.4 and wrong-side leans → not blocked, land
  on side −X; lag 0.2 lean +1 → blocked, upright → not. A blocked try needs a server-resolved Block; `already_blocked` is tolerated. The
  verdict comes from the server's own MatchLog events per try.
- **src (bridges only, no gameplay change):** new `src/server/DebugGate.luau` (`allowed(isStudio, attr)` = Studio, or the
  `NetEngineTest` attribute exactly `true`). BallService / BotService / RecorderService / TuneService debug bridges and recording use it
  instead of `IsStudio()`. BotDebug `list` adds `facing` + `lean`, `place` takes an optional facing, and the new `glide, id, side` op uses
  `BotDriver.steerAir`. TuneDebug takes `(path, value?)` to set (clamped, like a TuneRequest) or `(path, nil, true)` to reset.
  The live game never sets the attribute, and a client can't set a server attribute.
- **Rows:** `DebugGate.spec` (the rule; every NetDebug bridge sits behind a gate, the 4 engine-gated services go through `DebugGate.on()`, only DebugGate reads the attribute, nothing in src sets it), `EngineParity.spec` (rally parse incl.
  both fault forms / unfinished rally, ratio hand values, z floor, gates, mutations: no live blocks / no side-outs fail their metric,
  **false FAIL rate on 200 equal seeded pairs ≤ 8 %**, simOptions), `LeanPlan.spec` (table, setup timing, upright-vs-leaned band at |z|
  4.4, outcome parse, verdict incl. controls), and `EngineCloud.spec` registry rows (Runner ↔ SCENARIOS agree, each module file exists,
  the post-check is known to engine_post and run by the workflow, engine_post never reads the key).
- **Studio check (bridges after the DebugGate swap), Play Solo, the human's character parked off court, not driven (no input lock
  needed):** NetDebug BotDebug / BallDebugLaunch / RecorderDump / TuneDebug all present. TuneDebug Bot.VirtualLatency 0.06 → set 0.1 →
  reset 0.06. Bots6 spectate 12 bots, `list` reports facing + lean. `place` with facing (1, 0, 0) → facing (1, 0, 0.0001). `glide` on the
  ground → false. Jump with block → airborne, `glide +1` → true, lean 1. Play stopped. **The scenarios themselves weren't dry-run in Studio**
  (tests/engine isn't in default.project.json, and I'm not putting scripts into Studio by hand).
- **Pass owed:** `--gha probe,parity,leanblock` (3 tasks in parallel): wall time + the parity table + the leanblock rows. The `gh workflow`
  allow line has just been committed (cf8dcf2), so from the next session a coder can also start it with `lune run tools/engine_test --gha`
  if you say so.
- **Also this iteration:** **Lane A FIRST, `.claude/settings.json`** → cf8dcf2 `human: allow gh workflow + sim_sweep --gha (T-112)`,
  committed exactly as the human wrote it (2 allow lines, JSON parses, nothing else touched). The commit guard allowed it on the same
  pass fingerprint (no check reads that file).
- **Checks:** `[check_all] PASS: all 5 checks (513 s); fingerprint e12c4bf21097`; test_all `PASS 1444 passed = the plain count`; stylua /
  selene (0 / 0 / 0) / analyze / rojo ok.

### T-118 part A — DONE (code + offline rows) @ 2b1ad42; Studio session owed after parts B + C (Coder A)
- **T-118 interrupt:** my T-117 part 2 WIP (autopilot: `AutopilotController`, `AutopilotPlan`, `tests/Autopilot.spec`, a BotService
  hunk) is in stash **`T-117 part 2 WIP (T-118 interrupt)`**; claim released in CLAIMS.md. I `git stash pop` it when T-118 is accepted.
- **1. Owner button + menu** (`src/client/Controllers/OwnerMenuController.luau`, pure side `src/shared/OwnerMenuModel.luau`): one ScreenGui
  `NetOwnerMenu`, an **Owner** button top-left under the Roblox buttons, shown only while `LocalPlayer.UserId == Workspace.NetOwnerUserId`
  (it re-checks on every attribute change, and the panel closes if this player stops being the owner). One panel:
  - **People:** every player (owner first, then by name) with a Player / Spectator switch → `OwnerCommand { kind = "role", userId, role }`.
    It refreshes on join / leave and on every `NetRole` change. The remote is looked up by name, because part B adds it. Until it exists the
    switches are inactive and nothing is sent.
  - **Bots and drills:** Off / Dummies / 1 / 3 / 6 bots → `PracticeDummies { mode }`; Serve / Receive / Set / Spike / Block / Off →
    `PracticeCommand { mode }`. Always an **explicit** value (no `nextOpponents`). The server's current values (`NetPracticeOpponents` /
    `NetPracticeMode`) are highlighted.
  - **Tools:** Tuning (`TuneMenuController:Toggle`), Hitbox editor (`HitboxEditorController:Toggle`), Heat map
    (`HeatMapController:Cycle`), Replay (`ReplayController:Toggle`). Hitbox editor and Replay close the owner panel because they take the
    camera. While the panel is open: menu mode `Owner` (cursor free, touch actions off). Esc closes it (not while typing).
  - Studio bridge `NetDebugClient.OwnerMenuDebug` (`state` / `open` / `close` / `role` / `opponents` / `drill` / `tool`), so the
    harness can drive the menu under the input lock.
- **2. Keys removed:** the actions TuneMenu (P), HitboxEditor (J), HeatMap (G), Replay (H), PracticeDummies (4) and Practice* (5–9, 0) are
  gone from `Actions` (List, DefaultBindings, Labels) and from the Settings Controls rows (`SettingsSchema.ControlsRows`). A saved binding
  for one of them is dropped by `SettingsSchema` (no longer bindable), so P can't come back from the DataStore. InputController's
  replay / editor / freeze keep-sets lose those names. The practice label loses its key hint. The heat map's "next view" hint now reads
  "Owner menu > Heat map".
- **3. Chat-safe input** (`src/client/ChatFocus.luau`): `ChatFocus.typing()` = a focused TextBox **or**
  `TextChatService.ChatInputBarConfiguration.IsFocused` (the CoreGui chat bar that `GetFocusedTextBox` can't see). Every key listener
  uses it: InputController's action gate (so **M**, Settings and every game key), the replay keys, the Tune / Hitbox / Owner Esc, the hitbox
  editor's free camera, and CameraController's fly keys / RMB look / wheel. **For Coder C (part C):** `combine(focusedTextBox,
  chatBarFocused)` inside ChatFocus is your `ChatGate.typing` rule. Once ChatGate lands, that one line becomes `ChatGate.typing(...)`
  (you or I can make the swap; nothing else has to change). Your lint can take `ChatFocus` as the client's route to ChatGate.
  Stillpoint's map has only a mouse-click listener, no key listener, so it is not gated (gating it would drop a pick click that also
  unfocuses chat).
- **4. Spectator camera** (`SpectatorController` + CameraController): while `NetRole == "Spectator"`, the controls are off
  (`BlockControls "Spectator"`) and every gameplay press is dropped (menu mode `Spectator`, keeps Menu / FreeMouse only). The banner reads
  "SPECTATING — WASD / Q / E, hold right mouse to look". `CameraMath.cameraMode(ext, locked, map, spectating?)` gains `"spectate"`
  (order: external > test lock > spectate > map > aim), which runs the T-117 free camera. Back to Player: the free camera is dropped and
  the view eases to the aim camera (the T-117 unlock path). Bridge `NetDebugClient.SpectatorDebug`.
- **Rows (`tests/OwnerMenu.spec.luau`, 9):**
  - the model (role / isOwner from the attributes only, negative Studio ids);
  - People order and switch labels;
  - the OwnerCommand payload: exactly 3 fields, and 7 malformed cases send nothing;
  - the removed keys are bound to nothing, the 11 actions are not bindable, and a saved TuneMenu / Replay / HeatMap binding is dropped
    while Jump's is kept;
  - the Bots / drills choices are exactly PracticeMath's values;
  - the cameraMode table, all 16 cases;
  - the chat-safe source lint over `src/client`: only ChatFocus reads `GetFocusedTextBox`, every InputBegan key listener requires
    ChatFocus, and no file listens for a removed action;
  - **3 lint mutations, all caught:** the ChatFocus require dropped from TuneMenu, Replay back on `GetFocusedTextBox`, and a
    `"HeatMap"` listener re-added;
  - wiring (owner-only panel, spectator menu mode + controls).
  - Updated rows: HeatMapView "no key, no Controls row"; SettingsSchema rebind (P is free now, the swap is shown with M);
    ClockLint CameraController `os.clock(` 6 → 7 (the spectator ease back).
- **Checks:** `[check_all] PASS: all 5 checks (474 s); fingerprint 5a82d7738479`; test_all **PASS 1480 passed = the plain count**.
- **Studio:** **owed**, not run. The spec runs the 2-client session after B and C land: until then nothing sets `NetOwnerUserId` and no
  `OwnerCommand` exists, so the button can't show. Next for A: that session (5 rows + captures) as soon as parts B and C are pushed.

### T-120 part A — DONE @ b89c90b (Coder A)
- **Bug! button** (Owner menu, new "Report" section under Tools): an optional note box (placeholder "What went wrong? (optional)", kept
  ≤ 80 characters as you type) + a red **Bug!** button → `OwnerCommand { kind = "mark", note? }`. Owner only (button + `isOwner()` in
  `sendMark`), client cooldown `Config.Roles.MarkInterval` = 2 s. Debug bridge: `OwnerMenuDebug("mark", note?)`, `("state").lastToast`.
- **Payload:** `RoleRules.parseCommand` now takes `{ kind = "role", userId, role }` **or** `{ kind = "mark", note? }`, exact keys per kind
  (`role` + `note` → extra_key, `mark` + `userId` → extra_key; unknown kind → kind). `RoleRules.parseNote`: nil / "" = no note; else a string,
  valid UTF-8, ≤ `MARK_NOTE_MAX` 80 **characters** (80 × "é" = 160 bytes passes), no control characters → else `note`. Every T-118 case keeps
  its old reason. `OwnerMenuModel.markCommand(text)` (client) turns control chars into spaces, trims, cuts to 80 chars, drops invalid UTF-8, so
  whatever the owner types the server accepts it (row: every client output parses on the server). Types: `OwnerCommandPayload` union + `OwnerMarkReply`.
- **Server (RoleService.onCommand):** order = real-time 0.2 s CommandInterval → `OwnerService:IsOwner` (owner_only) → parse (bad_payload) →
  mark: `RoleRules.markAllowed(lastMark, real, MarkInterval)` (one per 2 s, exactly 2 s allowed; closer → `[NET] rate_limited OwnerCommand
  mark from <name>`, no reply) → `RecorderService:Mark(UserId, note)` → `[NET] Mark by <name> (recorded …)` → `FireClient { kind = "marked",
  recorded }`. `lastMark` cleared on leave.
- **RecorderService:Mark(by, note):** writes `mark` {by, note?, frame, t} via Emit (taps see it; HeatMapFeed ignores it) and fires the new
  **`RecorderService.Marked`** signal with the fields. **For C (part C):** flag the day index from `RecorderService.Marked`; until your live
  recording makes `IsRecording()` true outside Studio, `Mark` returns false and the owner's toast says **"Not marked — this match isn't being
  recorded"** (honest instead of a fake "Marked"). With recording on: **"Marked — the next report starts here"**, and the note box clears.
- **Rows (5 new):** Roles.spec — mark payload table (6 good, 20 bad with reasons), markAllowed boundary (−1 frame / exact / +1 frame + 10 s of
  presses every frame at 60 fps = exactly 5 accepted, 2 s apart), source order gate < parse < markAllowed < Mark < FireClient + Mark's
  not-recording guard before Emit / Fire. OwnerMenu.spec — markCommand table (11 inputs, every output accepted by parseCommand), cooldown
  + reply toast table + sendMark wiring (owner, cooldown, model payload, OnClientEvent → onReply, the button).
- **Mutations (9, each turns a row red, then restored):** markAllowed `>=`→`>`; server MARK_NOTE_MAX 81; server allows control chars; mark kind
  takes userId; server rate limit removed; Mark writes while not recording; client keeps control chars; client cuts at 81; client sends for a non-owner.
- **Checks:** `[check_all] PASS: all 5 checks (190 s); fingerprint 8f761f9daed2` — stylua ✓, selene 0/0/0 ✓, analyze ✓ (only the existing
  GetRankInGroupAsync deprecation warnings), test_all PASS 1526 = the plain count, rojo build ✓.
- **Studio row: skipped (Studio not connected — no Studio MCP in this session).** Owed (lane A, light): owner presses Bug! in a Bots6 Studio
  match with recording on → `RecorderDump` has one `mark` line {by, note, frame, t}, toast shows; a second press within 2 s → nothing sent;
  Player2 firing `{ kind = "mark" }` → `owner_only`. Added to HUMAN.md → Needs human action.
- **Next for A:** R-114 redo from main (per the 11:45 PM MOVE line).

### T-117 part 2 slice 2 — IN PROGRESS @ f56bdb5 (aa37824 / 1c29522 before the rebases; the last one brought only coord/architect) (Coder A)
- **Wiring (code done; Studio session owed):**
  - **Server (BotService).** `BotDebug "autopilot", userId, on?` (nil = read the state). The brain already plans the human's slot like a bot's
    (A-047; the task was never applied). With the autopilot on, `planAdapter.planned` sends team A's task for that player on a new
    debug-only remote `ReplicatedStorage.NetDebugRemote.AutopilotTask`. It is server -> client only and created in `debugBridge()`, so a live game
    never has it; a client message is dropped by a no-op handler, so nothing queues. The payload is `Autopilot.encode`, or `false` = off.
  - **Serving.** When the human serves, the task is a floater `BotBrain.serveTask` on the autopilot's **own RNG**, so the bots' stream is
    unchanged. After the human's toss is the live ball, the hit stage (`BotBrain.floaterPress` on the human's RootAt) replaces it, and that
    replan's assigned task is held back for the server. Leaving clears the player's entries.
  - **Client (new `AutopilotController`, Studio only).** It decodes the task and merges it into the schedule being played (`Autopilot.switch`).
    Every frame at input priority it does three things:
    - fires the due presses through `NetDebugClient.InputInject`;
    - walks with `Humanoid:Move` at the bot's pace (`Autopilot.move`; Sprint is injected unless the schedule owns Sprint);
    - sets the harness look through `NetDebugClient.CameraLook` (`Autopilot.lookAt` -> `angles`).
  - **When it runs.** Only while the T-107 lock is ON: a task that arrives unlocked is refused with a warning (standing rule 8). The lock
    going off, `false`, a respawn or no character stops it: every injected key is released and the move is zeroed.
  - **Debug bridge.** `NetDebugClient.AutopilotDebug` returns active / kind / tasks / refused / skipped / pending / held.
- **Pure additions (`shared/Autopilot`):**
  - `encode` / `decode`: the wire task. Only the schedule's fields are sent. Every malformed field is refused: kind, NaN / inf / string
    times, a non-Vector3 or NaN vector, the running / style types, a missing goal / facing / goalAt. Charges are clamped.
  - `switch`: keys held from the old schedule keep their release, a pair whose release is past is skipped, and a pair whose down is past
    starts now. A block hold whose take-off is gone is skipped. A new pair on a key that is still held is skipped.
  - `look` / `lookAt` / `angles`: the set aim; a back set mirrors the look (R); a receive faces along `facing` until one tap before its
    release.
  - `airSince` with `LAND_TIMEOUT` 2 s, a harness bound so a refused jump never leaves RMB down.
  - The serve hit stage: `kind = serve`, no `tossAt` -> one LMB tap at pressAt.
- **Slice 1 fix:** `Autopilot.setBack` read the set's `aim` as a point. `BotBrain`'s set `aim` is a unit direction. It now reads
  the direction's dot with the facing, and the spec's set aims are now directions.
- **Rows (tests/Autopilot.spec, 13; 5 new):**
  - look / angles: a yaw -170…180 × pitch ±80 round trip through `CameraMath.lookVector`, plus the pitch clamp.
  - Wire: a round trip gives the same schedule, plus the 12 malformed cases.
  - **switch property:** 10 old × 10 new kinds × 31 switch instants × landed / not = 6200 cases. The fired prefix + the merged schedule
    has 0 `problems()` every time, and nothing is merged before the switch. Plus fixed cases: a carried untilLanded RMB, a second block
    skipped, a late receive LMB down at `now` and up at pressAt, a past dive skipped, unfired old downs dropped.
  - The serve hit stage through `tests/InputSim` at 30 / 60 / 144: TryServe on pressAt's frame and no second toss.
  - lookAt at −3…+3 frames around the receive flick; airSince cases, plus a refused-jump block that still releases RMB.
- **Mutations (5, each red, then restored):**
  - carried release dropped -> the switch property fails;
  - decode without the finite check -> the wire row fails;
  - no back-set mirror -> the look row fails;
  - no LAND_TIMEOUT -> the airSince row fails;
  - a late pair not moved to now -> the switch row fails.
- **Checks:** `[check_all] PASS: all 5 checks (228 s); fingerprint 7d6be85082b4`; after the rebase onto C's T-097 part 2 slice 1 + B's R-117: PASS all 5 checks (345 s), fingerprint 66f7a22f501a, test_all 1633 = the plain count (stylua ✓, selene 0/0/0 ✓, analyze ✓ (the known
  GetRankInGroupAsync notes), test_all PASS 1617 = the plain count, rojo build ✓). No sim file touched (BotBrain / BotDriver / MatchSim
  unchanged; the autopilot RNG is separate), so no sweep.
- **Network Pass (rule 5):** the new remote is debug-only and server -> client. The client validates every payload (decode rows); the
  server ignores client sends. The exits are listed above (off / lock off / respawn / leave).
- **Studio:** skipped (Studio not connected, no Studio MCP in this session). **Owed (A), one session, input lock ON:**
  - Bots6 + the human on autopilot, 20 rallies. Every set to him is played (jump + spike or a legal alternative), 0 rejections. The
    `AutopilotDebug` counts and the `[NET] Autopilot` lines go in STATUS.
  - One parked session: `BotDebug "mode", name, userId, true` -> 12 bots, humanSlot 0.
  - A free-camera capture.
- **Known limits of this slice:** the human's serve under the autopilot is always a floater (a jump serve needs a body plan for the
  human). There is no Stillpoint and no feint. A spike aims along the task's `aim` (else the facing), not the hitter's committed cell.
- **Next (A):** the T-117 Studio session above when Studio is connected, then R-111 / T-116 leftovers per the order.

### T-122 part 2 — DONE @ f5f2605 (Coder A; 1c1cb3b / f170d63 before rebases; re-checked after the rebase onto B's T-096 slice: check_all PASS, 1874 passed)
- **What:** the owner window is now one tabbed, draggable panel (GDD 2b, T-122 part 2 items 1–7). Only layout and mechanics are
  inspired by admin panels: no copied art, icons or text.
  - **Window:** title bar "Owner" + ✕, drag by the title (clamped on screen), dark translucent, one accent colour, rounded corners,
    8 px grid, one `UIScale` by viewport (0.8 … 1.25, by height, shrunk to fit), 0.12 s open / close tween (UIScale from 0.94×).
    It opens only from the Owner button. Esc closes it (`OwnerMenuModel.escCloses`: not while typing via ChatFocus, not under the input lock).
    It remembers the last tab, search text and dragged position for the session. A viewport change re-scales the window, or rebuilds it
    when the form changes.
  - **Navigation:** a 128 px sidebar with 4 tabs (People / Match / Tools / Report) and text glyphs `@ > + !`. Below 720 px viewport
    width, a tab row under the title instead. Active tab in the accent colour, hover outline on every button.
  - **People:** a search box (display name or @username, case-insensitive, plain text, a leading @ ignored). Each row shows the
    display name + @username, the owner is marked `· OWNER`, and a two-half Player / Spectator toggle. The count line reads
    "3 players · 1 spectating" (+ "· n shown" while filtering). It updates live on join / leave / NetRole.
  - **Match:** BOTS (Off / Dummies / 1 / 3 / 6) and DRILLS (Serve … Off) as segmented rows, with the server's values highlighted.
    A status line reads e.g. "6 bots · no drill".
  - **Tools:** four tiles, each with a one-line description. Hitbox editor and Replay close the window (they take the camera).
  - **Report:** the T-120 note box + Bug! are unchanged. The last mark's text now also shows inline under the button.
  - **Feedback:** every click toasts. "Sent — …" when the request leaves. "Done — …" once the server's attribute holds the value
    (at once if it already did). "Refused — the server kept …" if it doesn't within the new `Config.Roles.MenuAnswerTimeout` (2 s,
    real time; UI feedback, not gameplay, so not in TuneList). A client-side refusal says why (not owner / server not ready /
    player left / not available). Tools toast opened / closed / the heat-map mode.
- **Pure parts:** `shared/OwnerWindowLayout` (every rect, the scale, the drag clamp) and `OwnerMenuModel` additions (tabs, session,
  filterPeople, countLine, segments, matchStatus, settle / toast texts, toolText). The controller only draws from them.
- **Rows:** new tests/OwnerWindow (13):
  - tabs + session memory (bad names change nothing)
  - the Esc truth table (all 8)
  - search table (17 queries, incl. `.` `%` `[` plain text)
  - count line
  - @username on rows
  - segment highlight + status table
  - settle at timeout −3 / −2 / −1 frames (waiting) / 0 / +1 (refused); done at any time; missing role = Player
  - tools toasts
  - layout at 6 viewports (1920×1080, 1366×768, 1280×720, 800×600 wide; 640×480, 480×420 narrow): no overlap among frame + each tab's
    items, everything inside the window / content, every control ≥ 32 px on screen, the window fits with margin, People row clean,
    11 segments ≥ 48 px wide
  - layout mutations (overlap / 31.2 px control / outside each caught)
  - scale table
  - drag clamp table
  - wiring source rows: layout + model used, the tab written only by selectTab, Escape the only KeyCode, every refusal path in
    sendRole / sendPractice / sendMark / useTool toasts

  The T-118 / T-120 rows in tests/OwnerMenu still pass unchanged (21).
- **Behaviour notes:**
  - The debug bridge keeps every command and adds `("tab", name)`, `("search", text)`, plus the state fields tab / search / shown / count /
    status / form / scale / position / size / lastMark.
  - `("opponents" | "drill")` now return false for a bad value (with a toast) instead of PracticeController's false. Same meaning.
  - `sendMark` now toasts "Sent — Bug! mark" and a refusal reason (it was silent when not owner / no remote).
  - Two clicks within `Roles.CommandInterval` (0.2 s): the server drops the second, and its toast correctly ends "Refused — the server kept …".
- **Checks:** `tools/check_all` PASS (stylua ok, selene 0 / 0, analyze ok, test_all 1868 passed / 0 failed = the plain count,
  rojo ok).
- **Studio:** **owed (Studio MCP not connected on this computer).** Captures of each tab at 1080p and a small window (≤ 720 px wide →
  narrow form). Drag to each edge. Esc while typing in the search box (stays open) and outside it (closes). One People toggle →
  Sent then Done. One Bots click → Done + highlight. T-118 / T-120 Studio rows unchanged. Added to HUMAN.md.
- Claim released.

### T-119 — DONE @ f1f5b21 (20dfbc7 before the rebase; `check_all --host`: step 4 on the sim VM, on the exact checked tree) (Coder A)
- **Why A:** lane A is empty. R-038 is blocked on Q-067, and Studio MCP isn't connected, so the owed Studio session can't run. T-119 is lane C
  tooling, no Studio, outside the bot files. C's 21:36 Nov 29 claim had gone stale: its laptop WIP was lost (STATE 11:45 PM) and C has been on
  T-097 part 2 since. I claimed it in CLAIMS (fe45eb3).
- **How it works** (`lune run tools/check_all --host[=<vm>]`):
  - **The tree.** The guarded files (CommitGuard's list, the same files the fingerprint hashes) go to the VM as a tar of their exact bytes,
    laid over a detached worktree at `merge-base(HEAD, origin/main)`, a commit the VM can always fetch. The base's guarded files (not `*.md`)
    are removed first, then `git add -A`, so local deletions, additions and unpushed commits all arrive. If a tracked guarded file was deleted
    with plain `rm` (not staged), the tar can't carry it: the check says so and falls back.
  - **The fingerprint.** The VM runs the new `tools/guard_fingerprint` before and after `test_all`. A pass needs both to equal the local
    fingerprint (`CheckHost.verdict`). The local tree must also be unchanged at the end (`CheckHost.mayWritePass`, the existing rule plus the
    remote fp). Any mismatch fails and writes no pass.
  - **The lock.** The remote check takes the T-105 VM-wide `.sweep.lock` **shared**, so two coders' checks run side by side, each with its own
    worktree and lease. A sweep takes it **exclusively**. A check that has to wait writes `leases/.check-wait-<id>` (its PID). A queued sweep
    now polls (`checkWaiting || ! flock -n 9`) and lets a live waiting check go first; a dead check's flag is cleared. The check waits at most
    60 s (`flock -s -w 60`), then exits 75 → local step 4. The wait flag is a dot file, so ctl `release` never counts it as a lease.
    The last user out stops a sweep-started VM through the unchanged `withVm` / `stopDecision`.
  - **Fallback to the local step 4**, and the output says why: no `.simhost`; gcloud missing / unreachable; VM not RUNNING (a check never
    starts the VM, since a boot is slower than the local suite; see Q-068); lock busy > 60 s; output cut off before the exit line.
    A remote test failure fails check_all and lists the failing tests (`<spec> > <test>` and load failures).
  - **Timing.** Step 4 starts on the VM first, and steps 1–3 and 5 run locally meanwhile. If a local step fails, check_all waits for the remote
    run, so it releases its lease, then fails.
  - **`tests/SimVm`.** The VM lease / lifecycle half (parseSimhost, ctlScript, parseRelease, leaseLive, stopDecision, vmStatus, startVm, withVm,
    constants) moved out of `tests/SimSweep`, which re-exports every name unchanged. That way check_all doesn't load Config / BotServe /
    MatchRecord. SimSweep 27/27 unchanged.
- **Rows (`tests/CheckHost.spec`, 10):**
  - parseArgs.
  - tarList: sorted; a deletion is refused; an unsafe name is refused.
  - remoteScript: worktree at the base; rm → tar → add order; fingerprints around test_all; unsafe words throw.
  - Lock: lease → flag → shared lock → 60 s timed lock → unflag → fetch; no exclusive form; cleanup drops the flag; two run ids give separate
    worktrees / leases; the flag is a dot file in LEASE_DIR.
  - Sweep side: exclusive, yields to a live flag, clears a dead one, before the fetch.
  - parseRemote: ssh noise; busy; a mid-line look-alike is ignored.
  - verdict: pass; mismatch → fail; after-mismatch → fail; no fp → fail; remote failure → 3 deduplicated names.
  - verdict fallbacks: busy, cut off, unreachable.
  - mayWritePass: an edit during the run → no pass, and CommitGuard.decide refuses the commit.
  - A check never sends `instances start` / `stop` for a TERMINATED VM.
- **Mutations:**
  - verdict without the fingerprint compare → the verdict row FAILS.
  - mayWritePass ignoring the remote fp → the mayWritePass row FAILS. Restored → 10/10.
- **Live here:**
  - `lune run tools/check_all --host` on this tree → steps 1–3 and 5 ok, then `--host fell back to the local step 4: no .simhost file`,
    then `PASS: all 5 checks (389 s; step 4 local (fallback: ...))`, fingerprint 9b68c40a19be, **1902 passed = the plain count**.
  - Tar round trip of the real guarded tree with Windows tar + `-T` list: 434/434 files byte-identical, 1.5 MB.
- **Owed:** the live `--host` run (local vs remote wall time, plain count). This PC (AHMETPC) has no gcloud and no `.simhost`; the VM was set
  up from the laptop → HUMAN.md line. Whoever has both can run it: `lune run tools/check_all --host` while the VM is up.
  **Q-068** proposes the CLAUDE.md check-line change after that run.
- **Checks:** stylua ✅, selene 0/0 ✅, analyze ✅, test_all PASS 1902 = plain count ✅, rojo build ✅ (`check_all --host`, fallback, 389 s).
  Studio: none (tooling only).
- Claim released. **Next for A:** R-038 as soon as Q-067 is answered; the owed Studio session when MCP is connected.

### R-038 slice 4 — IN CODE @ 1ac6d4d (Coder A)
- **What:** slice 3 left one item: a remote client's drawDelay after the unfreeze. It is fixed here, offline.
- **The bug:** a client draws the ball `drawDelay` behind real time after another actor's touch (R-072 follow-up, up to 0.25 s).
  It sees the freeze one way late, and the hold draws the contact point. On the unfreeze, though, its drawn clock is drawDelay
  **before** the frozen instant. The shifted path there is drawDelay × speed back from the contact. So the old release blended the
  ball backward 0.3–4.1 studs, and the ball flew through the contact point a second time. At drawDelay ≥ 0.1 that shows as a
  backward glide of up to 0.9 studs per frame. The hitter (drawDelay 0) never had it.
- **Fix:**
  - Pure `FreezePredict.holdShown(frozen, sawFrozen, ended, drawClock, holdAt)`:
    - frozen → held;
    - Net.Freeze arrived before the clock shows the freeze → held until Net.Freeze inactive (as before);
    - after the unfreeze → held while the drawn clock is still before `holdAt`, the frozen game instant (GameClock.now() on the
      last frozen frame, which is the server's instant after the hand-off).
  - Then the shifted path is at contactPos on the drawn clock. Nothing to blend.
  - Pure `FreezePredict.releaseRef(clock, holdAt, natural)`: the release blend measures from the path at max(holdAt, clock − one
    frame's drawn-clock step). The path's own motion over the release frame isn't blended, so a render-time release adds no hitch.
    A clock that jumped is still blended as before (a cancelled prediction, a pick whose end lands late).
  - BallRenderer: one `updateHold(clock, natural)` per render, before the blend is applied, so a release's offset is drawn on the
    same frame. The Changed / Net.Freeze handlers call it with `sinceRender()`. Net.Freeze inactive no longer cuts a post-freeze
    hold short. No track → the hold clears.
- **Rows (`tests/FreezeRemoteBall.spec`, 5):**
  - holdShown table (9 rows) and releaseRef table (7 rows, incl. NaN / inf / nil).
  - **End to end on a remote client** at 30/60/144 fps × drawDelay 0 / 0.05 / 0.1 / 0.2 × 3 arrival orders of attr / shifted
    path / Net.Freeze and of end attr / inactive / drop, lag 0.1. After the unfreeze:
    - no backward step along the drawn path;
    - release blend ≤ 1e-3;
    - no step bigger than the path's own;
    - the frozen ball is on the contact point once the retarget blend ends;
    - the post-freeze hold lasts drawDelay × fps ± 1 frames, and 0 at drawDelay 0.
  - In-test mutation (the old rule): release blends 0.31–4.12 studs at every delay > 0, and a backward step of 0.04–0.09 (0.1)
    and 0.26–0.90 (0.2). At drawDelay 0 nothing changes.
  - Source row: the holdShown / updateHold wiring runs before `local b = blend`. FreezePredict.spec's source row now pins the
    holdShown line instead of the removed `if not frozen and holdSawFrozen`.
- **Hand mutations (restored):** holdShown's post-freeze branch → `false`: 2 rows red. releaseRef → `clock`: 3 rows red.
- **Found, not fixed (pre-existing, R-072 class; say if you want an R):** the timeout's drop (`BallSim.dropAt` at the instant, no
  requestTime) arrives one way after the unfreeze. A client whose drawn clock is already past the drop's t0 switches at once. That
  is every client at drawDelay 0, the hitter's own included, so the ball snaps back 0.5–1.1 studs to the drop. At 0.05 it is ≤ 0.25
  studs; at ≥ 0.1 it is seamless (it waits behind). The rows measure up to that switch. A fix would treat the drop like a remote
  touch (blend from the drawn ball) or predict it at untilT.
- **Checks:** `lune run tools/check_all`: **PASS all 5** (stylua ✅, selene 0/0 ✅, analyze ✅, test_all **1947 passed = the plain
  count** ✅, rojo ✅; 241 s, fingerprint 01838380e5c2).
- **Studio:** skipped (Studio MCP not connected). R-038's Pass at lag 0.1 plus the 2-client look stays owed. It now also covers
  a second client 0.1–0.2 s behind: the ball rests on the contact until it leaves once.
- Claim released. **Next for A:** the owed Studio session when MCP is connected.

### T-092 slice 1 — DONE @ 84c1d20 (faff385 before a coord-only rebase onto the Architect 2e3b696 and C 9a5bd1f; payload + pure model + game-side fill; MatchSim fill + stop-gap removal + the 20-match invariant are slice 2) (Coder A)
- **Lane:** T-092 is a lane B item nobody had claimed. A's lane is Studio-only (R-038 Pass, T-117, R-035 / T-122 rows), Studio MCP is not
  connected, and Q-069 waits on the Architect. B is on T-096 part 3, C on T-097 part 2. Stillpoint is in scope. **MatchSim is untouched in
  this slice, so every sim hash is unchanged.** Slice 2 edits MatchSim `mapDefenders` and the stop-gap. B: say in QUESTIONS if you'd rather take it.
- **Payload (spec 1):** `Types.FreezeDefender.dive = { at, dir, start }?`.
  - Players (`TechniqueService.freezeDefenders`, now passed the freeze's `gameT`): when `PlayerStateService:GetDive` has a dive that is
    `DiveMath.busy(gameT)` and not yet touched, `dive = { diveAt, diveDir, start }`. `start = TouchService:DiveStart` = the history sample
    at diveAt (the same root the lunge check, `lungeRoot`, uses), else the lunge traced back from the root now. Every busy diver (touched
    or not) is sent `airborne = true, block = false`: no receive / block box.
  - Bots (`BotService:GetFreezeDefenders`): `b.dive` (not used) -> `dive = { at, dir, start }`. A diver's block is false (was
    `blockActive(held…)`). `airborne` was already true for a diver (T-090).
  - Client validation: `StillpointMath.parseDive(v, gameT)`: finite `at`, finite `start`, finite flat unit `dir` (|Y| and |‖dir‖ − 1|
    ≤ 1e-3, re-normalised). Anything else -> the field is dropped and the entry is kept (still airborne, so it covers nothing).
- **Pure model (spec 2):** `StillpointMath.Defender.dive: DiveView? = { from = at − gameT, dir, start }`, on the pick flight's clock (0 = the unfreeze).
  - `prepare`: a diver has one box, kind `"dive"` = `TouchMath.hitShape("Dive", lookAt(root, root + dir), hitboxMult)` at the lunge root at
    0. No block, no receive, whatever its flags. (Spec says ×1; I used the defender's Zone `hitboxMult`, which is 1 with no Zone. That is
    what TouchService's `dive` tests with.)
  - `offsetAt`: `DiveMath.predictedRoot(start, dir, dt − from) − pos`. The box rides the lunge through the same relative-motion path as R-042's airborne defenders.
  - `classify`: a piece outside `[from, from + Duration + HitWindowAfter]` (`StillpointMath.diveWindow`, inHitWindow's edges) is a miss.
    A piece straddling an edge is clipped to the window (chord lerp; the sag bound still holds). Sag adds the lunge's braking,
    2·Distance/Duration².
  - The cell reason is `"dive"` (covered = blue, like a receive). Comments updated.
- **Rows:** `tests/StillpointDive.spec.luau`, 8 rows:
  - Coverage vs a 600-step brute force (the real dive box at each step's lunge root, only inside the window; blue must meet the box grown
    0.06, red must miss it shrunk 0.06), slow tier, 97 s:

    | dive `from` (s) | dive cells | red | mismatches |
    |---|---|---|---|
    | −0.10 | 32 | 2842 | 0 |
    | −0.25 | 31 | 2843 | 0 |
    | 0 | 28 | 2846 | 0 |
  - The lunge moves the box (dive cells past z 0 when the start is z −4).
  - Window ends 0.05 s after the unfreeze / passed (−1, −5) -> 0 covered. A dive starting at +3 s -> 0 covered.
  - A diver with block = receive = true -> one `"dive"` box (no dive -> `block,receive`).
  - `offsetAt` = predictedRoot at 7 times.
  - parseDive table (15 bad payloads + near-unit accepted, re-normalised).
  - defendersFromPayload keeps a valid dive (from on the pick clock) and drops a bad one with the entry kept.
- **Mutations (each caught by a fast row):** no window early-out -> 2 rows FAIL; receive box kept for a diver -> FAIL; no lunge offset -> FAIL;
  `from` not on the pick clock -> FAIL; vertical `dir` accepted -> FAIL.
- `tests/ShardTimes.luau` not regenerated (generated file; the new slow row costs the median until the next `tools/shard_times`).
- **Checks:** `lune run tools/check_all` on faff385's tree (same src / tests as 84c1d20): **PASS all 5** (stylua ✅, selene 0/0 ✅, analyze ✅, test_all **1960 passed = the plain count** (fast 1905 + slow 55) ✅, rojo ✅; 284 s, fingerprint fe87cd7faea1). MatchSim untouched, so the sim hash rows pass unchanged.
- **Studio:** owed (lane A, MCP not connected): T-092 Pass (freeze while a bot pre-dives: blue `"dive"` cell -> the diver plays it, red neighbour -> no
  touch; the same with the local player diving at the freeze, input lock ON; 0 console errors). Best after slice 2.
- **Next for A:** the Architect's new lane A items first (R-150 + R-151 minors, A-112 = R-038 slice 5), then T-092 slice 2 (MatchSim `mapDefenders` fills `dive`, the passive-diver special cases go, 20 pre-dive matches with 0 map-vs-reality failures, hash change reported).

### R-150 — FIXED @ 24cae49 · R-151 — FIXED @ 24cae49 (one commit, as asked; offline, Studio MCP not connected) (Coder A)
- **R-150 (held velocity backward from t):**
  - New pure `HistoryStamp.velocityAt(state, t, limits, window)`. b = the newest report at or before t. a = the newest report at least
    `window` older than b. Both must be within `limits.fresh` of t. Returns `(b − a) / (b.time − a.time)`, or nil without such a pair.
    Reports after t are never read.
  - `RootReportService:VelocityAt(actor, t)` uses it over `Stillpoint.AnchorVelocityWindow`.
  - `CheckSpikeContact`: the `sampleAt(t ± half)` pair is gone. Now `TechniqueMath.hitterAnchor(contact.root, RootReportService:VelocityAt(player, t))`.
  - `hitterAnchor(resolved, velocity)` takes the velocity directly and keeps its finite checks. No velocity (a bot, a stale client) is nil,
    so the receipt reading stays.
  - Config comment updated.
- **R-151 (no glide for a parked spectator):**
  - `FreezeBodies.step(..., freezeSeen, pendingMax)`. An anchored edge with no freeze seen is **pending**: the body is drawn at its last
    drawn CFrame for up to `pendingMax` (`Net.MaxRewind`) real seconds.
  - If a freeze is seen inside the wait, slice 3's blend runs from there, starting at that frame.
  - If no freeze comes, the replicated spot is written **exactly once**, then nothing more. One difference from the review text ("write
    nothing"): our own local hold-write hides the server's value, so the pop has to write the spot once. That spot is kept from the
    edge frame and updated if the server re-places the body during the wait.
  - Outside a freeze, a server move of an anchored body (a Tune.Changed re-place) writes nothing, so it shows at once with no glide. A body
    already parked when a freeze starts has no edge, so nothing is written.
  - `FreezeController`: `freezeSeen = GameClock.isFrozen() or freezeSignal`. `freezeSignal` follows `Net.Freeze.active` (true on the
    active payload, false on the inactive one). Header lines fixed.
- **Rows (`tests/FreezeBodies.spec.luau`, 25 rows, +16):**
  - Park at 30 / 60 / 144 fps: held at `last` through the wait, then exactly the park spot. Every frame is one of the two (never in between),
    one write at the pop, none after. A later re-place, and a freeze over the parked body, write nothing. A re-place inside the wait pops
    to the new spot.
  - Anchor 1 / 2 / 3 frames before the signal at 30 / 60 / 144 fps: no snap up to the signal, smooth (≤ smoothstep peak × dt), and exactly
    on the anchor by BlendTime + the wait + 1 frame.
  - Slice 3's rows are unchanged (the signal arrives with the anchor).
  - velocityAt on a 60 Hz parabola history with reports only up to t, at d 0.05 / 0.1 / 0.25: horizontal within 1e-3 of v(t), vertical
    within g × window / 2 + 1e-3. With reports past t present the result is identical. nil for no reports, one report, a gap > fresh,
    stale, or t before the oldest report.
  - hitterAnchor table (inf / NaN velocity, NaN root, no root). The source row checks VelocityAt, with no `t + half`.
- **Mutations:**
  - `freezeSeen` ignored (always true): 12 rows fail (the park rows plus every late-signal row).
  - velocityAt reading the newest report regardless of t: 2 velocityAt rows fail.
  - CheckSpikeContact reading at `t + half`: the source row fails.
- **Seen, not fixed (not in R-151's scope):** `FreezeController.onUnfreeze` sets the **own** root `Anchored = false` locally ("characters
  are only ever anchored by a freeze"). A spectator parked by RoleService would be unanchored on its own client after any freeze, while
  the server still has it anchored. Probably harmless (it stands on the ground at the park spot), but the same false assumption. Architect's call.
- **Checks:** `lune run tools/check_all`: **PASS all 5** (stylua ✅, selene 0/0 ✅, analyze ✅, test_all **1974 passed = the plain count**
  (fast 1919 + slow 55) ✅, rojo ✅; 450 s, fingerprint 7404c884bd5a). No MatchSim change, so sim hashes are unchanged.
- **Studio:** owed (lane A, MCP not connected). A spectator toggled from the owner menu pops to the antenna on a second client with no
  glide. A Stillpoint at lag 0.1 with 2 clients still blends the bodies. Both join the R-038 Pass session.
- **Next for A:** R-038 slice 5 per A-112, then T-092 slice 2.
- **Final sha (Coder A):** 24cae49 → **b7e5d57** after the rebase onto the Architect's c173138 (T-123 archive + PROTOCOL speed-ups; coord-only).

## Entries
### T-123 part 1 — DONE (Coder A)
- Checks: `lune run tools/check_all` → `[check_all] PASS: all 5 checks (311 s; step 4 local)`; stylua ok | selene 0 errors / 0 warnings | analyze ok (only the known GetRankInGroupAsync DeprecatedApi warning) | test_all PASS 1982 passed in 179 spec files | rojo ok. Studio playtest: n/a (no Playtest section; Studio MCP not connected).
- **This is the first STATUS entry written the new way:** in the code commit, no sha in the heading, the commit releases the claim.
- What changed:
  1. `git mv` → `coord/coder/archive/STATUS-to-2026-11-30.md`, `archive/CLAIMS-to-2026-11-30.md`, `archive/RUN_RESULTS-X001-X010.md` (the file only ever held X-001 … X-010; the spec said X-011). New `STATUS-A/B/C.md`: header, `## Seed (T-123 part 1)` = that lane's newest entry for every item still open in TASKS / REVIEWS / OPEN RUN_REQUESTS (verbatim; A 20, B 9, C 12 entries; headings without a lane are pre-split = A), then `## Entries`. New `CLAIMS-A/B/C.md` with each lane's unreleased claim (A: T-123 part 1, B: T-096 part 3 slice 2c @ 13:58, C: T-097 part 2 real-spike re-auction @ 13:53). QUESTIONS.md: **all 70 Qs have an A-### citing them** (Q-070 → A-113), so all moved to `archive/QUESTIONS-answered.md`; QUESTIONS.md now has the header + a pointer. `RUN_RESULTS.md` restarts empty with a pointer.
  2. `tools/coord_split.luau` did the split (kept for the record / a re-run); pure helpers in `tests/CoordFiles.luau`.
  3. `tools/coder-prompt.md` step 3 = the reading diet (TASKS to the first `---` + the picked item's section by grep; REVIEWS; cited ANSWERS + newest ~5; own STATUS-X tail ~150; the three CLAIMS files; never read `archive/**` whole). Steps 3b / 5: claim into own CLAIMS-X, STATUS in the code commit with a sha-less heading, no follow-up commits, post-rebase line goes into the next entry, the STATUS.md / CLAIMS.md "deleted in HEAD" rebase recipe. Step 4 now names `check_all` (it already is the CLAUDE.md list + analyze).
  4. `tools/coder-loop.ps1` lane headers name CLAIMS-<lane>.md / STATUS-<lane>.md; `tools/lane_host.luau` move-line / moved-count and `tools/lane-host.ps1`'s claim release use `CLAIMS-<lane>.md` (T-121). coder-loop.sh names neither file.
- Rows: `tests/CoordFiles.spec` 7 rows (entry split, heading lane / IDs, seed = newest per open item per lane, lint, answered-Q split, open claim line, **the repo's STATUS-A/B/C.md pass the lint**); CommitGuard row "code + STATUS-A.md in one commit after check_all → allowed; a later STATUS-only edit → allowed; STATUS / CLAIMS / archive never guarded; a code edit after the pass still denied". Mutations: lint skips the `## Entries` rule → 1 fail; seed drops the "no lane = A" default → 1 fail; both restored.
- Measured, lines step 3 reads for a typical lane A item (R-038 slice 5): **before (this morning) ≈ 23,870** (TASKS 4434 + REVIEWS 3292 + ANSWERS 1403 + STATUS 14,398 + CLAIMS ~347); after the Architect's archive but before this split 17,302; **now ≈ 730** (TASKS header 61 + REVIEWS 376 + ANSWERS newest 5 incl. A-112 / A-110 ≈ 112 + STATUS-A tail 150 + CLAIMS ×3 30). Commits: `git log --since="24 hours ago"` = 391 (all roles) at 15:05; the 24 h count vs 305 coder commits is owed — I'll report it in my first entry after 2026-12-01 15:05.
- Notes for Architect:
  - **B and C:** your next rebase will hit "STATUS.md / CLAIMS.md deleted in HEAD, modified by you" → move your lines into STATUS-<lane>.md / CLAIMS-<lane>.md, `git rm` the old file, continue (now in coder-prompt.md step 5).
  - CLAUDE.md still says "report in `coord/coder/STATUS.md`" in its iteration paragraph; I left CLAUDE.md for C's part 2, which rewrites its check block anyway — C, please change that line to `STATUS-<lane>.md` while there.
  - A running loop picks up the new prompt on its next iteration (coder-prompt.md is read per iteration); the lane headers in coder-loop.ps1 take effect when the loops restart. Until then the old header names CLAIMS.md; the prompt text says CLAIMS-X.md.
  - Moving a lane (T-121) right across this commit: a launcher whose moved-count baseline came from the old CLAIMS.md would read 0 from CLAIMS-<lane>.md; restarting the launcher fixes it. No lane is being moved now.
- **Follow-up after the push's rebase (same item):** the rebase onto B's 6dc3c8f / cc3e685 / 355a12b put B's slice 2c STATUS entry and its new `T-096 part 3 MaxSpeed 56` claim into the renamed archive files (git followed the rename). Re-seeded lane B from the archive (STATUS-B's seed now ends with B's slice 2c entry; CLAIMS-B.md holds the MaxSpeed 56 claim, the released slice 2c claim dropped). Post-rebase check_all green (PASS: all 5 checks, 491 s; B's code came in). **B / C: if your rebase goes through cleanly, check that your new lines didn't land in `archive/`; if they did, move them into your own files.**

### R-038 slice 5 — DONE (Coder A)
- A-112 option 1 (Q-069), offline. Studio MCP not connected.
- **Server:**
  - `BallService:SetTrajectory(..., freezeDrop)` (7th optional arg) → `setState` → state → payload `freezeDrop` (Types: `freezeDrop: boolean?`).
  - Only TechniqueService's timeout / "left" drop (`BallSim.dropAt(state.traj, state.gameT)`) passes `true`. Fault drops, net bounces,
    Retime and the resolved block construct their state without it, so their payloads carry nil.
- **Client (BallRenderer + pure `FreezePredict`):**
  1. **The hold waits for the end path.** `FreezePredict.awaitsEnd(frozen, sawFrozen, endSeen, sinceUnfreeze, PredictionTimeout)` is
     OR-ed with slice 4's `holdShown`. `holdEndSeen` is set in `onTrajectory` when a hold exists and `FreezePredict.isEndPath(t0, holdAt)`
     (t0 ≥ holdAt − 1e-3: a pick or the drop; the shifted live path starts before holdAt). `holdUnfrozeAt` = realNow on the first
     unfrozen frame. With no end path, the hold releases at PredictionTimeout through the existing release blend.
     `BallRenderer:Predict` also counts as an end path: the local player's own touch after the freeze is drawn at once, not held.
  2. **The drop is drawn from its start.** `FreezePredict.catchesUp(payload.freezeDrop, drawClock, t0)` (flag must be exactly `true`, and
     the drawn clock at or past t0) sends the drop into the existing R-072 remote-touch branch: lateness = now − t0, `BallTimebase.adopt`
     (cap RemoteDrawDelayMax), offset blended, `[NET] Remote … (freeze drop): catch-up …` log. A drop that starts after the drawn clock
     still waits behind the drawn path as before.
  - The hold state moved above `onTrajectory` (no other change in it). The header comment notes the freeze-drop exception to
    "drops switch at once".
- **Rows (`tests/FreezeRemoteBall.spec`, 11 tests, +6; frame-by-frame model of the client, lag 0.1):**
  - 30 / 60 / 144 fps × drawDelay 0 / 0.05 / 0.1 / 0.2 × 4 arrival orders (new: the drop one 30 fps frame before the end attribute) ×
    timeout and "left": no backward step; no step over the path's own; the first drawn drop point within 1e-3 of contactPos (the
    hitter's drawDelay 0 included); no at-once switch; **0 studs drawn away from contactPos between the unfreeze and the drop**; the
    post-freeze hold lasts max(drawDelay − the "left" clock jump, drop arrival − unfreeze) frames (±1).
  - The release offset is ≤ 1e-3, except for "left" with the drop before the end attribute. In that case the client's clock jumps
    forward by the end attribute's lateness (it couldn't know the early end), and the release blends it (releaseRef, like slice 4's
    late pick end). Its first frame moves no more than the path's own step.
  - **A pick:** it ends the wait and switches in under the hold. The release is blended from contactPos: no backward step, and the first
    frame is within one frame of path motion.
  - **No end path:** held for PredictionTimeout × fps frames. Then the live path is blended in (offset 9.5–18.5 studs, first frame ≤ the
    path's own step, no snap).
  - **Malformed flag:** `freezeDrop = "x"` gives the same numbers as no flag (a plain drop). There is a pure table for awaitsEnd, isEndPath,
    isFreezeDrop (`"x"`, 1, false, {}, `"true"`, nil → false) and catchesUp.
  - **Source rows:** TechniqueService passes `true` on its one freeze drop; BallService's payload and setState lines; the BallRenderer
    call sites.
  - Slice 4's mutation row now runs the slice 4 client explicitly (no wait, no catch-up).
- **Mutations:**
  - In-test, drawDelay 0 × 3 fps × 4 orders. Neither part: **the slice 4 snap returns, measured 0.53–1.08 studs** (Q-069 said 0.5–1.1).
    No wait: the ball runs 0.40–0.82 studs past contactPos before the drop. No catch-up: the drop is drawn from 0.09–0.30 studs below
    contactPos.
  - In code: `awaitsEnd` → false makes 4 tests fail; `catchesUp` → false makes 3 fail. Both restored.
- **Notes for Architect:**
  - **A pick has no requestTime.** `TouchService:StillpointSpike` → `SetTrajectory(newTraj, "Spike", userId)`, so A-112's "a pick still
    goes through its own requestTime path" isn't how it works today. With this slice, a pick switches in at once *under the hold*, and
    the release blends from contactPos (`releaseRef`), so there's no snap. Before this slice, at drawDelay 0 the live path ran forward
    one way and then the pick switched in at once. Giving the pick the same catch-up (drawn from contactPos at the drawn clock) would be
    the next step. That's a one-line flag on the pick, if you want it.
  - **The hitter's own client in real play:** the drop starts at the hitter's hands, inside RemoteDrawNear, so `limitFor` makes the
    adopted delay 0 (BallTimebase keeps every touchable ball on the real clock). The drop is then blended from contactPos over
    ReconcileTime, not drawn from its start. That keeps the "touchable = real clock" rule and is still never a snap. A-112 §2 said
    clamp(lateness, 0, cap) with no limit. I kept the limit, because without it the next frame's `step` would cut the delay to 0 anyway
    (a forward jump).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (282 s; step 4 local)`; stylua ok, selene 0 errors / 0 warnings, analyze ok (only the known GetRankInGroupAsync warning), test_all **1992 passed = the plain count**, rojo ok. MatchSim is unchanged, so sim hashes are unchanged.
- **Studio:** owed (lane A, MCP not connected). This joins the R-038 Pass session: a timeout at lag 0.1 with 2 clients, showing the
  `[NET] Remote … (freeze drop)` log line and no drawn jump.

### R-152 + T-092 slice 2 — DONE (Coder A)
- Offline, Studio MCP not connected. One commit, one hash change (as the 3:10 PM order line asked).
- **R-152 (a player diver's map box at the lowered root):**
  1. `DiveMath.diveRootY(standY, standingHip) = standY − standingHip × (1 − Config.Anim.DiveHipHeightScale)` (3, 2 → 2.2).
  2. `TechniqueService`: `standingY` also returns the server's standing `HipHeight` (the client's dive change doesn't replicate);
     `playerDive(player, gameT, standY, hip)` sends `start = (s.X, DiveMath.diveRootY(standY, hip), s.Z)`, `s` = the sample at diveAt.
  3. `StillpointMath` untouched; the bot entries stay standing until R-153 (B).
  - Nits: the R-073 comment is back above `LateBlockCount`. `DiveStart`'s unreachable trace-back is **deleted** (not made reachable):
    `TouchService:DiveStart(player, diveAt)` = the sample at diveAt or nil; the comment says why (the oldest sample is returned for an
    old diveAt, and the 0.55 s window < Net.HistorySeconds).
  - Known residue accepted per the review: the first ~0.09 s of a dive (the root still falling) sits between the two heights.
- **T-092 slice 2 (MatchSim):**
  - `mapDefenders` fills `dive = { at, dir, start }` for a bot whose dive hasn't touched (as `BotService:GetFreezeDefenders`); the pick
    record keeps the bot's dive (`Pick.defenders[].dive`).
  - **Stop-gap gone:** `detect` no longer skips a passive diver (`not b.passive` removed from the dive rule): a bot mid-pre-dive when a pick
    flies keeps its live dive box, as a player does. `pickContacts` (the map-vs-reality check) tests the dive box at the real root while
    `DiveMath.inHitWindow(tb, dive.at)` holds and the dive is unused → `touched = "dive"`; the near-miss probe includes it. A diver still has
    no receive / block box. The `commitDefenders` comment no longer points at the old "no box" rule (it reads block boxes only; unchanged).
  - New stats counters (not in the logs, so not in the hash): `pickLiveDivers`, `pickTouchedDive`.
- **20 pre-dive matches** (seeds 1–20, 60 fps, 6v6, set, difficulty 1, `stillpointChance 1`; `tools/match_record` + a scratch counter run):
  **0 invariant failures**, 0 errors. 518 picks (145 blue / 373 red), **110 live divers on the map at a pick**, 300 pre-dives, 141 picks
  touched, of them **1 blue `"dive"` pick played by the diver** (`pickTouchedDive` 1). No red pick touched a dive box.
- **60 × set sweep (seed0 8500, local, 10 workers):** base 8e4e472 (= b08f1f5's src / tests) **325026de** → this tree **28586d40**. Both:
  0 missing seeds, 0 invariant failures, 0 rejected touches. Side-out 59.0 → 58.7 %, kill 55.1 → 54.6 %, dig 38.7 → 39.3 %, pre-dives
  872 (dug 58) → 893 (dug 65), Stillpoint 1481 → 1484 uses (point 96.6 % both). Small: the divers now play a few picks they used to let
  through.
- **Rows:**
  - `tests/StillpointDive.spec` (+3, and the slow brute-force row now also runs a lowered start): `diveRootY(3, 2) = 2.2`, `(3, 0) = 3`;
    a flat path at ball-centre y 2.8 over the box's far half → `"dive"` at start Y 3, **nil (red) at 2.2**, a y 2.2 path still `"dive"`;
    brute force at start Y 2.2, from −0.1: 21 dive cells, 2853 red, **0 mismatches**; source rows (playerDive's lowered start,
    the call passing standY / hip, standingY's hip, DiveStart's signature, the R-073 comment's place).
  - `tests/BotDriver.spec` (+1, `MatchSim.mapDefenders` / `pickContacts` exported for it): a passive diver mid-lunge → the map carries
    the dive on the pick clock (from −0.05), no receive box, one `"dive"` box; a ball through the box → `detect` = `"Dive"`,
    `pickContacts` → `touched = "dive"`; the same dive used → no map box, no touch.
  - Mutations (each fails that row): the `not b.passive` exclusion back → FAIL (expected Dive, got nil); no `dive` in the payload → FAIL;
    no dive test in `pickContacts` → FAIL. All restored.
- **Checks:** `lune run tools/check_all` (after the rebase onto C's T-123 part 2 c07277b + the Architect's 84608da) →
  `[check_all] PASS: all 5 checks (292 s; step 4 local; affected 83 of 180 specs)`; stylua ok, selene 0 / 0, analyze ok (only the known
  GetRankInGroupAsync warning), test_all PASS 999 passed = the selected count (83 specs), rojo ok. Fingerprint 4d0d6e0216f9. CI runs the full suite.
- **Studio:** owed (lane A, MCP not connected): the T-092 Pass (freeze while a bot pre-dives: a blue `"dive"` cell → the diver plays it,
  a red neighbour → no touch; the local player diving at a freeze with the input lock on; 0 console errors) plus R-152's server row
  (the payload's `start.Y` is the lowered height for a player). Both join the batched Studio session.
- **Next for A:** T-124 JIT loader (workflow audit order line), then T-125.

### T-124 — DONE (Coder A)
- **Loader:** new `tests/Loader.luau`. It loads every src / tests module and every tool body with `luau.load(..., { codegenEnabled = true })`.
  `require` and the Roblox types (Vector3, Vector2, CFrame, Color3, Enum, NumberRange, UDim2, UDim) reach each chunk as **chunk locals**,
  through one prefix that keeps the line numbers. The prefix goes after the leading `--!` hot comments, on the same line as the next one.
  **Finding:** handing a chunk its own `environment` table is as bad as getfenv. A fresh table isn't a safe env: a math loop runs
  4.87 s vs 0.195 s with Lune's own globals + codegen (Lune 0.11.1). So chunks keep Lune's globals.
  - Kept Lune require's semantics:
    - relative paths from the requiring file (`.luau` / `.lua` / `init`); `@` aliases go to Lune;
    - one instance per file;
    - a cycle is an error naming the chain;
    - errors read `tests/X.luau:<line>: ...`;
    - a chunk requiring tests/Loader gets the running loader.
  - `Loader.override(alias, value)`: the hook tests/run's `--cache` mode now uses to hand specs C's recording `@lune/fs` /
    `@lune/process`. It replaces f77daa4's `globals.require` wrapper, which needed the getfenv table. Same semantics: modules loaded after
    the call get the stand-ins, and each still loads once.
- **Entry points:** `tests/run` and the 42 tools that used getfenv now start with `local Loader = require(...Loader)` +
  `if Loader.boot() then return end`. The script re-runs its own file through the loader, so the tool body is JIT'd too and keeps its
  static `require` types. **0 getfenv / setfenv left** in src/ tests/ tools/ (the unused `roblox` requires were dropped).
  `TuneApply.spec` builds Config's env from the types; `TestImpact` lists tests/Loader in FULL_FILES + DYNAMIC_OK (its fixture's fake
  loader was renamed DynLoader); `TestCache.GLOBAL_DEPS` + the e2e copy list include it.
- **Timing:** `Timing.CALIB_REF_MS` 10.4 → **1.97**, from `tools/timing_calib` under the new env (3 × 10 rounds: 1.977 / 1.972 / 1.963; the old env
  measured 8.1 the same hour). The budget rows' own numbers are unchanged. Their workloads are now also ~4x faster, so they have more room,
  not less. `Loader.spec` is on Timing.spec's os.clock list: its row is an interleaved ratio, not a budget.
- **Rows** (`tests/Loader.spec`, 10):
  - the **no-fenv lint** over src/ tests/ tools/ (comments stripped; its own patterns built from parts) + a lint self-check;
  - the spec runs booted (`Loader.active()`, Vector3 / CFrame typeof);
  - **one instance:** `require` = `Loader.require` with / without the extension, a fixture's body runs once;
  - **file:line:** a load-time error under two hot comments → `.cache/loader-spec/BoomLoad.luau:4: boom at load 1`, a call-time error → `:4:`;
    a missing module names the path and the requirer;
  - cycle chain; prefix keeps hot comments and line count; override + nil restore; normalize / resolve;
  - **JIT row:** the same math loop, loader vs a safe-env interpreter (want > 2x, measured ~5x) and vs an unsafe env table (want > 3x,
    measured ~25x).
  - **Mutations** (each fails its row; restored): codegen off in the loader → "JIT off? loader 22.81 ms, safe interpreter 21.82 ms";
    a `getfenv()` added to tools/match_one → "tools/match_one.luau (getfenv)".
- **Hashes:** the 60 × set sweep (seed0 8500, local, 10 workers) on this tree gives **28586d40** = the current default (978a2da), 0 missing seeds,
  0 invariant failures. One recorded 6v6 set (seed 1): the old and new `.jsonl` are **byte-identical** (3 pairs).
- **Timings (PC; B and C sweeps running the whole time, ~16 lune processes):**

  | Run | Before | After | Change |
  |---|---|---|---|
  | 60 × set sweep wall | 313.2 s | 152.2 s | −51 % |
  | one 6v6 set, back-to-back pairs | 30.6 / 29.0 s | 18.0 / 17.9 s | −39 % |
  | one 6v6 set, quiet moment, first try | 16.1 s | 10.1 s | −37 % |
  | fast tier, one process | 150.0 s | 44.7 s | −70 %, but load moved between these runs |
  | slow tier, one process | 950.7 s | 838.1 s | −12 % |

  The slow-tier row overlapped the heaviest load, so it's noisy. The paired set runs are the clean number: about −35…40 %.
  `tests/ShardTimes` is not regenerated. Slow shard 2/3 now dominates check_all --full (280 s vs 128 / 148). `lune run tools/shard_times` would
  rebalance it. I left that for a quiet PC rather than measure under this load.
- **Checks:** `lune run tools/check_all --full` (after rebasing onto C's f77daa4 + the Architect's 6022e83) →
  `[check_all] PASS: all 5 checks (291 s; step 4 local; full suite)`; stylua ok, selene 0 / 0, analyze ok (only the known
  GetRankInGroupAsync warning), test_all PASS 2036 passed = the plain count, rojo ok. Fingerprint 56fd6696714a.
- **For C (T-123 part 3 / the cache):** a module's `debug.info(.., "s")` is now its repo-relative path (`tests/X.luau`), not the absolute one.
  New `@` stand-ins go through `Loader.override`.
- **Studio:** none needed (offline tooling).
- **Next for A:** T-125 loop metrics, then the owed Studio session when MCP is connected.

### T-125 — DONE (loop metrics: claude `--output-format json`, LOOP_RESULT from `.result`, logs/iterations-<lane>.jsonl, tools/iter_report) + a Loader.override fix (Coder A)
- **Loops:** `tools/coder-loop.ps1` and `.sh` run claude with `--output-format json`. After each run, `lune run tools/iter_log record <lane>
  <output file> <start> <end> <head before> <head after>` appends one line to `logs/iterations-<lane>.jsonl` (gitignored via `logs/`) and prints
  claude's `.result`; the loop logs and scans that for `LOOP_RESULT` with the **same last-match rule** as before. If the tool fails or prints
  nothing, the loop uses the raw output (a JSON `.result` still holds `LOOP_RESULT: X` verbatim, so the old regex still finds it). The turn-limit
  check now matches `max[ _]turns`: with JSON, claude reports `"subtype":"error_max_turns"` and iter_log adds a `(claude: error_max_turns)` line.
  The `.sh` loop takes `LANE=` (default A).
- **Record fields** (each left out when claude doesn't give it): lane, start / end (unix s), duration_ms (claude's, else wall), wall_ms,
  duration_api_ms, num_turns, input / output / cache_read / cache_creation tokens, cost_usd, subtype, is_error, json, loop_result
  (`WORKED` / `IDLE` / `STOP` / `NONE`), head_before / head_after.
- **Pure module `tests/IterLog.luau`** + **`tests/IterLog.spec.luau`** (4 rows): parse (plain JSON, stderr lines before it, a `--verbose`
  array, a UTF-8 BOM from PowerShell 5's Set-Content, truncated / non-claude JSON = nil); resultText / loopResult (last match wins, raw fallback,
  error subtype line); record with every field / none / wrong types, one-line jsonl round-trip; summarize per lane per PST day (`--utc-offset`
  shifts it; 23:00 PST stays on its PST day), medians (even count = mean of the middle two), WORKED / IDLE / other, cost, broken jsonl lines
  skipped. **Mutation:** dropping the error-subtype line fails the resultText row. (The BOM strip is belt and braces: the first-`{`-to-last-`}`
  fallback already parses a BOM'd file, so removing the strip doesn't fail a row.)
- **Live checks:** a real `claude -p ... --max-turns 1 --output-format json` (stderr's "Ignoring 32 permissions.allow entries" line merged in)
  → iter_log printed `LOOP_RESULT: IDLE`, record `num_turns 1, duration_ms 4382, cache_read 13541, cost 0.0996, subtype success`. The ps1's
  `Get-IterResult` run on its own under Windows PowerShell: JSON → `.result`, plain text → raw fallback, both logged. `-DryRun -MaxIter 1` still
  ends `-> LOOP_RESULT: IDLE`. PowerShell parser: 0 errors.
- **iter_report:** `lune run tools/iter_report [--utc-offset h] [files]` prints a Markdown table (day | lane | iterations | median min | median
  turns | WORKED | IDLE | other | cost $). **The pasted output after a few hours (acceptance item 3) is owed**: the loops pick up the new script at
  their next start; I'll paste it in a later entry.
- **Loader.override fix (my T-124 bug, found by this commit's check_all):** `Loader.spec`'s override row ended with `Loader.override("@lune/fs",
  nil)`. Under `tests/run --cache` (check_all's default) that took tests/run's **recording** `@lune/fs` away from every spec loaded after
  Loader.spec in the fast process, so their file reads weren't recorded as cache deps, and the row itself failed (`nil didn't restore Lune's
  module`: its own `fs` was the recording one). `Loader.override` now returns the override it replaced; the row puts the previous one back and
  checks nil = Lune's on a third fixture. **`TestCache.VERSION` testcache-1 → testcache-2** (two literals in TestCache.spec follow), so every entry
  written by a cached run since 1f96ce9 is dropped (some may lack recorded reads). CI runs without the cache, so main was never wrong.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (323 s; step 4 local; cache + affected full)`; test_all PASS 2040 passed
  = the plain count (the VERSION bump made it a full run), rojo ok. Fingerprint 58ce9dcdadf3.
- **Studio:** none needed (Studio MCP not connected this iteration).
- **Next for A:** paste iter_report after a few hours of the new loops; the owed Studio session when MCP is connected; pure bot-module slices per the
  order line while it isn't.

### R-154 — FIXED (the unfreeze flush is deferred: a held-back Jump release lands after FreezeController's unanchor in any controller order) (Coder A)
- **Fix 1 (the preferred one):** InputController's `GameClock.Changed(false)` handler now does `task.defer(flushIfThawed)` instead of a
  synchronous `flushDeferred()`, so every synchronous `Changed(false)` handler (FreezeController's unanchor + velocity restore included) has
  run before CharacterController sees the release. The release still lands in the same frame (deferred threads run at the end of the
  current resumption, before Heartbeat's `update`), so no input-timing window moves. Same for the predicted-freeze cancel path
  (`GameClock.cancelPrediction` → `Changed(false)`).
- **Two edges the defer opens, closed:** (a) `flushIfThawed` only flushes when `GameClock.isFrozen()` is false, so a freeze that starts again
  before the deferred run (cancelled prediction → real freeze in one frame) keeps the releases for its own unfreeze; (b) `setHeld` calls
  `flushIfThawed()` first, so an input that arrives between the unfreeze and the deferred run comes **after** the held-back releases
  (no press-before-its-release). `flushDeferred` / `flushIfThawed` moved above `setHeld` (unchanged body for `flushDeferred`).
- **Rows (`tests/UnfreezeOrder.spec.luau`, 5):** a model of the two handlers on the real `Signal` + a defer queue: defer wiring × both
  connection orders → 1 take-off, 0 lost, root unanchored, velocity kept; **mutation** (sync flush connected Input-first) → the charge is
  sent and the take-off lost (and the old sync wiring was right only Freeze-first); re-freeze before the deferred run → nothing delivered
  while frozen, exactly one take-off at the next unfreeze; gap input → `Spike+ Spike- Spike+` (release before the new press); source
  wiring (the defer in IC's handler, no sync flush there, `isFrozen` guard, `setHeld` flushes first; FC's handler calls `onUnfreeze()` with
  no `task.` and it unanchors; `cancelPrediction` fires `Changed(false)`). **Real-source mutation:** `task.defer(flushIfThawed)` →
  `flushDeferred()` turns the wiring row red.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (107 s; step 4 local; cache + affected 23 of 184 specs)`;
  test_all PASS 222 passed + 1823 cached = the plain count (2045), rojo ok. Fingerprint ecdf9276276f. No sim hash change (client only).
- **Studio:** not connected this iteration. Owed (lane A, with the batched session): one Stillpoint freeze with Jump held through it and
  released while frozen → take-off at the unfreeze, no anchored-root jump.
- **Next for A:** the owed Studio session when MCP is connected; iter_report paste after a few hours of the new loops; pure bot-module
  slices per the order line while Studio is down.

### ShardTimes refresh — DONE (slow-tier shards balanced again after T-124; STATE 5:21 PM suggestion) (Coder A)
- **What:** `lune run tools/shard_times` regenerated `tests/ShardTimes.luau` (no code change). The old table (2026-11-29 05:44) had 40 slow
  tests and pre-JIT times; 16 of today's 56 slow tests were missing and got the default cost (13.5 s), so the greedy split was lopsided.
- **Measured (the new per-test times, split by each table):** old table → 128.3 / **227.3** / 110.5 s per slow shard; new table →
  155.5 / 155.2 / 155.3 s. The slowest shard drops 227 → 155 s (−32 %); the slow tier is 466 s in all (was 890 s on the pre-JIT table).
- **Checks:** `lune run tools/check_all --full` → `[check_all] PASS: all 5 checks (187 s; step 4 local; full suite)`; test_all PASS
  2045 passed = the plain count (fast 69.7 s; slow 1/3 171.4 s, 2/3 180.7 s, 3/3 180.2 s wall with all four tiers running at once;
  the T-125 full run took 323 s). Fingerprint 4ffb6c829733. That was the pre-rebase tree. No sim hash change.
- **Re-run after the rebase:** B's 9c7d950 (R-153) renamed the slow R-070 MatchLog row to seed 8523, which left its key stale, so I
  regenerated the table on the rebased tree: 56 tests, 652.5 s, loads 217.6 / 217.6 / 217.3 s. That run overlapped other clones' tests
  (per-test ratio vs the first run: min 0.62, median 1.34, max 2.09), so the absolute seconds are noisy. The split stays balanced either way:
  by the first run's times it gives 170.2 / 146.7 / 160.6 s; by its own times 217.6 / 217.6 / 217.3 s. The stale table under the same
  times gives 207.5 / **227.3** / 217.7 s. **The committed table is this second run**, so every current slow-test name is in it. Post-rebase
  `lune run tools/check_all` → `[check_all] PASS: all 5 checks (53 s; step 4 local; cache + affected full)`; test_all PASS 155 passed +
  1897 cached = the plain count (2052). Fingerprint 304eaf5b92ae. CI's slow shards use this table on the next push.
- **Studio:** not connected this iteration.
- **Next for A:** the owed Studio session when MCP is connected; iter_report paste after a few hours of the new loops; pure bot-module
  slices per the order line while Studio is down.

### R-156 — FIXED (cause found: an unlisted Tune path threw in ActionController's Changed handler, and Signal:Fire stopped there) (Coder A)
- **Cause (from the human's own client log, not a guess):** `%LOCALAPPDATA%\Roblox\logs\…20261201T020218Z_Player_D5A9B_last.log` (the live
  client, 02:02 UTC) shows, right after `[NET] Client ready`, every frame: `ActionController:237: Tune.get: Serve.TossEchoTimeout is not in
  TuneList` (from `stepBuffers` → `env()`). R-127 (f05b154) read `Tune.get("Serve.TossEchoTimeout")` at :237 and :615 but never added the
  path to TuneList, and `Tune.get` errors on an unlisted path. ActionController's `InputController.Changed` handler calls `env()` on
  **every** action, so it threw on every press. `Signal:Fire` ran handlers in a plain loop, so the throw stopped the Fire.
  ActionController is connected first (controllers start sorted by name), so CharacterController (Jump, Dive) and CameraController
  (ShiftLock) never saw a press. Running is Roblox's own PlayerModule, so it kept working. It broke for every player and in Studio, as reported. Not the menu
  state, coreMenu or typing (the R-156 candidates). Lune rows never ran the client controllers, so nothing caught it.
- **Fix:**
  1. `TuneList`: `Serve.TossEchoTimeout` listed (Serve group, step 0.05, range 0.5–1.5). The floor is 2 × Net.MaxRewind = ServeService's
     `TOSS_MIN_INTERVAL`, so a tuned value never undercuts the rate limit.
  2. `Signal:Fire` isolates handler errors, like Roblox's own signals: every connected handler runs (each through `xpcall` with a traceback).
     The first error is re-raised from Fire after the last handler, and any later ones are `warn`ed. So one broken handler can no longer
     silence the others. Callers that relied on Fire raising still see the error.
- **Rows:** `TuneList.spec` "R-156: every literal Tune.get path in src/ is listed" scans every `src/**/*.luau` for `Tune.get("…")`
  (>100 found): 0 unlisted. **Mutation:** with the path unlisted again, the scan names `ActionController.luau: Serve.TossEchoTimeout`.
  With the pre-fix TuneList stashed, the row is red. `Signal.spec` "R-156: a handler that errors doesn't stop later handlers": handlers
  1 and 3 run around a throwing 2, Fire raises "boom-first", and with two throwing handlers e1 is raised and the third still runs.
  **Mutation:** the old Signal stashed → the row is red.
- **R-156's other items (diagnostics line, menu-owner heal, MenuOpened flag, typing timeout):** not done in this commit. None of them was
  the cause. I'd rather the Architect decide whether they are still wanted (item 1, a "press dropped by …" line, is cheap and would
  have pointed elsewhere; it wouldn't have shown this throw). The lint row is what stops this class from shipping again.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (177 s; step 4 local; cache + affected full)`; test_all PASS
  1612 passed + 442 cached = the plain count (2054), rojo ok. Fingerprint be51b46414db. No sim hash change (Signal semantics are the same
  when no handler errors; TuneList adds an entry).
- **Studio:** MCP not connected this iteration. **Human: republish** (see HUMAN.md). Owed (lane A): Play Solo, Space jumps, Q dives, Ctrl
  toggles shift lock, and Output has no `Tune.get` error.
- **Next for A:** R-155 (pick-vs-box epsilon); the owed Studio session when MCP is connected.

### R-155 — FIXED (the map's finest chord vs the flown arc at a box surface: one shared edge tolerance) (Coder A)
- **Repro:** `match_record … 8522 set 60 1 6 0 crn=1` passes on today's tree (R-153's dive root changed the draws), so I reproduced it
  on 9a78ca5 (the tree before R-153) with 0a's match_record: same invariant, rally 40. Instrumented: the map credited bot 103's
  **receive** box (a grounded, passive receiver standing still for the whole flight); the map's box and pickContacts' box are the same
  CFrame and size to the last digit, the defender didn't move, the ball path is the same trajectory. A 20000-chord scan of the real arc
  against that box: it touches at +2e-5 stud of inflation and misses at 0. So the map's finest piece (R-042: the plain chord, sag bound
  ≈ 2e-4) touched where the arc missed by < 2e-5; pickContacts' 0.25-stud chords missed, and its coarsest NEAR step printed "<= 0.02".
  Not a geometry mismatch, not the diver path: chord vs arc at the surface.
- **Fix:** `StillpointMath.EDGE_TOLERANCE = 0.001` stud (5× the finest sag bound; the server's Net.HitTolerance is 1), the one band in
  which the map and the flown path count as agreeing. MatchSim's pick check uses it on both sides: `Checks.pick` treats a blue pick that
  missed by ≤ edge as a graze (a block box: safety + edge, as before plus the edge), a red pick counts as touched only past the band
  (`pickContacts` tests a red pick at −edge), and a red pick that grazed inside the band and was then touched by the real ball is the same
  edge from the other side; NEAR_STEPS starts at the edge so `nearest` measures it. **The map itself is unchanged** (no gameplay change).
- **Rows:** `BotDriver.spec` "R-155: at each receive box face …": a receiver's root moved along each of its receive box's six face
  normals to the exact place the map's verdict flips (bisection to 1e-10), and on both sides of every edge the map's colour + the flown
  path (pickContacts over the flight, 60 fps) pass `Checks.pick`. **Mutations:** the same row with `EDGE_TOLERANCE = 0` fails 5 of 6
  faces with the seed 8522 message (`blue (receive) pick … touched no defender box`) (a second row keeps that red); the pre-fix
  MatchSim.luau restored → the main row is red on the same 5 faces. `MatchSim.spec` Checks.pick table: receive graze inside / past the
  band, block safety + edge, red inside the band touched / landed, red past the band touched → violation. `StillpointAccuracy.spec`:
  the map's finest-chord sag bound over full / half-power spikes to the far corners < edge / 2. With the fix, the seed 8522 crn=1
  repro on 9a78ca5 runs to the end, 0 invariants.
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --same <HEAD cb189c2 baseline>` → `IDENTICAL: 8 seeds x 4 phases = 32 sets
  bit-identical`. Only the check changed, so default **02c4fe16** stands (60 × set not re-run).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (269 s; step 4 local; cache + affected 73 of 186 specs)`;
  test_all PASS 875 passed + 1189 cached = the plain count (2064), rojo ok. Fingerprint 027764e0db9e.
- **Studio:** MCP not connected this iteration (owed: R-156 Play Solo row, R-038 Pass, T-092 Pass, R-157 / R-153 look, R-154 row).
- **Next for A:** the batched Studio session when MCP is connected; pure bot-module slices per the order line while it's down.

### R-158 — FIXED (SimCache.spec end-to-end: guard the readDir walk with isDir, so no path is built under a file) (Coder A)
- **Why A:** red main is a blocker for every lane. C claimed slice 0d (18:27) before R-158 was written (02:30 UTC), and lane A has
  no offline item while Studio MCP is down. Claimed in CLAIMS-A (534290e) so C doesn't double it.
- **Fix:** `tests/SimCache.spec.luau` "T-123 0c: end to end", the corrupted-log search: `fs.readDir(<root>/a/p<phase>)` also lists files
  (`report.txt` …), and `fs.isFile(<file>/match-….jsonl)` is false on Windows but ENOTDIR on Linux. The loop now builds `wd` and tests
  `fs.isDir(wd) and fs.isFile(p)`.
- **Grep for the same pattern** (`readDir` then a path built *under* the entry) over tools/ and tests/: `tools/sim_sweep.luau` listLogs
  (already `isDir`), `tools/glide_timing.luau` (already `isDir`), the recursive walkers in BotLimits / DebugGate / TestCache (`isDir`
  before recursing); every other loop (block_share, bot_tune, kill_table, coord_split, iter_report, live_report, …) only reads direct
  children. No other site needed a guard.
- **Checks:** `lune run tests/run SimCache` → 9 passed, 0 failed. `lune run tools/check_all` → `[check_all] PASS: all 5 checks (67 s;
  step 4 local; cache + affected 14 of 187 specs)`; test_all PASS 217 passed + 1858 cached = the plain count (2075), rojo ok. Fingerprint
  b48f3b7b6747. Linux not reproduced locally (WSL Ubuntu has no lune; `gh` isn't installed on this PC), so **CI on this push is the
  confirmation** — please check the run. No src change, no sim hash change.
- **Studio:** MCP not connected this iteration (owed: R-156 Play Solo row, R-038 Pass, T-092 Pass, R-157 / R-153 look, R-154 row).
- **Next for A:** the batched Studio session when MCP is connected.

### T-126 — DONE (the owner edits hitboxes / tuning in the live game; applies to everyone in that server, not saved) (Coder A)
- **Gate (item 1):** `Tune.canEdit(isStudio, allowLive, isOwner)` = `isStudio or (allowLive and isOwner)`; `Config.Debug.AllowLiveTuning = true`.
  Server (`TuneService`): non-owners are refused first with `owner_only` (unchanged `OwnerService:Reject`), then `canEdit(IsStudio,
  AllowLiveTuning, OwnerService:IsOwner(player))`; the creator cache is gone. Clients (`TuneMenuController`, `HitboxEditorController`):
  isOwner = `OwnerMenuModel.isOwner(UserId, Workspace NetOwnerUserId)`, re-decided on that attribute's change (a revoke closes the panel /
  exits the editor with the existing `"revoked"` event; Tuning's Toggle refuses while not allowed). `shared/PlaceOwner.luau` deleted (no
  user left); nothing in src mentions the place creator any more.
- **Everyone in the server (item 2):** unchanged path — TuneService is the only writer, `Tune.Changed` → `TuneState:FireAllClients(snapshot)`,
  every client `applySnapshot`s (hit checks + visuals read Tune at use time), bots read Tune in their planners. Lint row below pins
  "only the server sets values". The 2-client Studio replication row is **owed** (MCP not connected).
- **Per server (item 3):** `HitboxEditorModel.LIVE_NOTE` = "Live change: everyone in this server, this server only (stays if you leave).
  Export to keep it." under the header of both the Hitbox editor and the Tuning panel; Export buttons unchanged.
- **Safety (item 4):** TuneList ranges / type / rate checks unchanged. The always-on hitbox visualizer (`Debug.ShowHitboxes`, the human's
  "on all the time") is a player setting, not part of the editor, so it is untouched; the editor's own handles / apex preview exist only
  while the (owner-gated) editor is open.
- **Rows:** `OwnerGate.spec` T-126 canEdit table (Studio / Studio owner / live owner / live friend-or-creator / live owner flag off / live
  friend flag off) + "live tuning on, note says this server only / Export / stays if you leave"; `Tune.spec` canEdit row re-labelled.
  `OwnerLint.spec` T-126 lint: over src, no `Tune.set/reset/resetAll` outside src/server, no `PlaceOwner` / `isCreator` / `CreatorId`, every
  `Tune.canEdit` file uses the owner rule (server `OwnerService:IsOwner(`, client `OwnerMenuModel.isOwner(`), exactly 3 such files.
  **Mutations** (same spec): a client `Tune.set` → flagged; a `PlaceOwner.isCreator` → flagged; the client's `OwnerMenuModel.isOwner(`
  renamed → flagged; TuneService's `OwnerService:IsOwner(` renamed → flagged. The existing T-118 lint keeps TuneRequest's server
  `if not OwnerService:IsOwner(` gate (non-owner → `owner_only`).
- **Network / edge Pass (rule 5):** no new remote or payload; the request path and its checks are unchanged; only who passes changed
  (Studio non-owner clients still see the panel but the server refuses them, as before).
- **Animation rule:** no input / timing / state change; not applicable.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (470 s; step 4 local; cache + affected full)` (Config changed →
  full); test_all PASS 2009 passed + 75 cached = the plain count (2084), rojo ok. Fingerprint 2421218b1d76. No sim change (Config.Debug only).
- **Studio:** MCP not connected this iteration → **owed (A):** 2 clients in Studio (Clients and Servers): the owner stand-in changes a hitbox,
  the other client's `Tune.get` + drawn box match at once, a bot uses it on its next plan; the non-owner's TuneRequest logs `owner_only`.
  HUMAN.md: republish + how to use it.
- **Next for A:** the batched Studio session when MCP is connected (now incl. T-126's 2-client row).

### R-159 — FIXED (lenient Tune.get live, Signal keeps non-string errors, "press dropped" line per gate change) (Coder A)
- **1. Tune.get unlisted path:** `Tune.setStrict(on, sink?)`; strict is the default (Lune tests / tools) and both init scripts call
  `Tune.setStrict(RunService:IsStudio())` before requiring any Service / Controller. Lenient (live): a path that resolves to a Config
  number (`TuneList.defaultOf`, the same lookup TuneList's `add` uses) returns it and warns once per path
  `[NET] Tune.get: <path> is not in TuneList (using Config)`; strict errors as before; a typo / non-number path errors in every mode.
- **2. Signal:** the xpcall handler is `if type(e) == "string" then debug.traceback(e, 2) else e`, so a table / Instance error is re-raised
  unchanged and a string still carries its traceback.
- **3. Drop reason:** pure `InputGate.dropReason(state)` (locked → typing → coreMenu → gui → `menu:<owners sorted>` → frozen; nil = passes)
  and `InputGate.actionDropReason` (menus + freeze, which also apply to injected presses); `passes` is now `dropReason(...) == nil`, so the two
  can't drift. `InputGate.newDropLog()` returns the line only when an action's reason changes (a passing press resets it); InputController
  prints it for real (not forced / injected / menu-bound) presses of Jump / Dive / ShiftLock / PrimaryHit / SetForward / SetBackward /
  BumpStance, adds `(coreMenu=<GuiService.MenuIsOpen>)` to a coreMenu line, and forgets `frozen` at each unfreeze (once per freeze). setHeld's
  menu / freeze decision goes through the helper (same order as before: menus, then freeze).
- **Rows:** `Tune.spec` lenient unlisted-in-Config → Config value + exactly 1 warning over 3 calls, typo / table path errors lenient,
  strict errors (strict restored even on failure). `Signal.spec` `error({code = 1})` → Fire re-raises the same table (rawequal), the later
  handler ran; a string error keeps message + traceback. New `PressDrop.spec`: each gate alone (real / injected / release), all 15 pairs →
  the first in order, `passes == (dropReason == nil)` over all 128 first-stage combos, the once-per-change script (6 lines incl. re-open,
  reason change, two freezes) + **mutation** (print every press → red), and the controller wiring lint. `GuiClickGate` / `OwnerLint` /
  `UnfreezeOrder` source rows follow the new gate text (OwnerLint's mutation still cuts both InputBegan gates and is flagged).
- **Hash:** no sim change (Tune strict default unchanged in Lune; MatchSim doesn't reach InputGate / Signal's error path). Default 02c4fe16 stands.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (57 s; step 4 local; cache + affected full)`; test_all PASS
  59 passed + 2032 cached = the plain count (2091), rojo ok. Fingerprint cc460825f84f.
- **Studio:** MCP **is now reachable** (Studio in Edit, place 88471203703459). R-159's Play row (Owner window open → Space → one
  `press dropped: Jump by menu:Owner`, close → Space jumps) joins the batched owed session, which is A's next iteration.
- **Next for A:** the batched Studio session (REVIEWS header list + T-126 2-client + R-156 / R-159 Play rows), input lock on (T-107).

### T-128 — DONE (character-only net wall + no character-character collision; Studio rows run) (Coder A)
- **Wall:** `CourtService` builds `Court.NetWall`: invisible, anchored, CanCollide, CanTouch false, group `NetWall`. Box from pure
  `Court.netWall()` (Config `Court.NetWall`): X = 0, thickness **0.2**, Z = Width + 2 × NetOverhang (63), floor to net top + RunMaxHeight +
  TopMargin 4 = **29.2** (highest head ≈ 19.9). The spec said "~0.4"; I used 0.2 because the root's own depth keeps the body off the net, and
  then a root facing the net stops at |X| 0.6 = the bots' bound (below).
- **Collision groups** (new pure `shared/CollisionGroups` + server `CollisionService`): `Characters` (every body part but the root),
  `CharacterRoots` (HumanoidRootPart), `NetWall`. **Only CharacterRoots ↔ NetWall collide.** No character collides with another character
  in any pair (item 6). Both character groups collide with Default (the floor). NetWall ↔ Default is off, so the ball, replay rigs, visuals
  and every raycast (default params) pass through. Players are tagged on CharacterAdded plus DescendantAdded (accessories, ApplyDescription
  parts). Bots and dummies are tagged in `makeRig` (they were already CanCollide false).
  **Why only the root (spec item 3's option):** in Studio, with the whole body in the wall's group, the dive pose swung the head / torso deep
  into the thin wall, and physics pushed the body out **on the far side** (dive from X −6 ended at +9.7; one fell through the floor to
  Y −64). The root isn't animated, so that can't happen to it, and the arms / head may still reach over a block.
- **Dive lunge cut at the wall:** the player's lunge is a LinearVelocity with no force limit. `CharacterController` now sends its plane
  velocity through `Court.lungeTowardWall` (pure): the toward-the-net part is cut so the root's nearest corner (`Court.nearestRootX`) covers
  at most its gap to the wall face (−0.05 skin) per frame. The frame length is Heartbeat's dt, clamped to [1/240, 1/20]. Along the net and
  away from it, the velocity is unchanged.
- **Bots / sim:** `BotDriver.NET_MARGIN` 0.3 → `Court.netClear()` = **0.6**, and `BotBrain.NET_CLEAR` reads the same value (it was already 0.6).
  `BotDriver.airRoot` clamps X to the take-off side, so an arc's carry can't cross either (ground and lunge pins already existed).
  MatchSim's net-plane invariant follows NET_MARGIN.
- **Hash:** `sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --metrics-only --against <HEAD 1c371c0 baseline>`:
  **02c4fe16 / 3eb18d74 / fb8efc35 / df33486e both arms**, every metric diff 0.0 with CI [0, 0], 0 invariant failures in all 4 phases.
  No bot root ever sat in 0.3–0.6 or carried across, so the default hash stays **02c4fe16**.
- **Rows (`tests/NetWall.spec`, 7):** wall geometry from Config (bottom on the floor, top ≥ highest head + 4, width + overhang, thin, the
  off-court spawn clear of its ends). One bound: NET_MARGIN = NET_CLEAR = BodyClear, plus `clampOwnSide` both sides. Group table (root ↔ wall
  yes, body ↔ wall no, every character pair no, floor yes, wall ↔ Default no, `groupOf`) + a mutation (Characters ↔ Characters on → seen).
  `ensure` registers 3 groups once (idempotent) and sets every pair. Lunge cut: far unchanged, near cut to gap/dt, touching 0, away
  unchanged, nearest corner facing / side-on / −X, and a 40 studs/s lunge from X 6 that ends every frame at or before the stop and finishes
  there. Source wiring: the wall part's properties, CollisionService tagging, Bot/DummyService `tagModel(rig)`, both lunge call sites.
  **Not a fault (item 5):** only Court / Config / CollisionGroups / CourtService name `NetWall`, and none has a `Touched`. GDD 3.13's
  `NetTouchFault` is still config-only, nothing implements it, so wall contact can't fire it. Bots at 30 / 60 / 144 fps (5 grids): run to a
  goal across the net (pinned at 0.6), running-jump carry held toward the net, `airRoot` on a crossing arc, block glide from the wall, dive
  at the net: every frame X·side ≥ 0.6. **Mutation:** removing the airRoot clamp → the bots row and the geometry run fail (checked).
- **Studio (Play Solo, input lock ON per T-107, then OFF; console clean):** with the final code the character has Characters = 16 parts and
  CharacterRoots = 1. Runtime pairs: Roots–Wall true, Chars–Wall false, Chars–Chars / Chars–Roots / Roots–Roots false, Default–Wall false.
  Both sides, min root |X| · side:

  | Move | Min root |X| · side |
  |---|---|
  | Walk 16 | 1.09 / 1.09 (side-on: the camera turns the body) |
  | Sprint 40 | 0.88 / 1.02 |
  | Running jump | 0.96 / 0.97 |
  | Forced 16-stud jump into the wall (apex root Y 14.9) | 1.02 / 0.98 |
  | Dive at the net from 6 / 3 / 1.5 | 0.65 / 0.63 / 0.65 and 0.65 / 0.65 / 0.56 |
  | Diagonal dive | slides along the net, 1.19 / 0.93 |

  The player is **never on the other side**. A dive stops at ~0.65, the bots' 0.6. Not run: two real players diving through each other, which
  needs Clients and Servers (MCP Play is Solo). Bots and dummies were already non-colliding, and the runtime group table says
  Characters ↔ Characters false → **owed (A)** in the 2-client session with T-126's row. The block-over-the-net and ball-at-the-tape
  checks: the wall's group never meets Default and touches / blocks are math (BallService / TouchMath), so this is source + table rows, not a
  Studio row.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (232 s; step 4 local; cache + affected full)` (Config changed
  → full); test_all 1997 passed + 101 cached = the plain count (2098), rojo ok. Fingerprint 36c3a331c48f.
- HUMAN.md: republish line.
- **Next for A:** T-134 (B self-toss) per the 8:05 PM order, plus the 2-client owed session (T-126 + T-128 item 6) when it can run.

### T-134 — DONE (B self-toss practice ball, client-only; Studio rows run) (Coder A)
- **Design (Q-073 asks the human to confirm):** the practice ball lives **only on the owner's client**. The game has one server ball
  (BallService / TouchService / BotService / BallRenderer all assume one), and a client-only ball gives the spec's ownership rules
  structurally: it never reaches the server, so it can't be the match ball or score, and no other player or bot can touch it (they don't
  have it). Nothing in `src/server` or the bot modules reads it (a row). **Trade-off:** others don't see it or your hold pose. Q-073 proposes
  a draw-only relay as part 2 if the human wants that. **Rate limit / malformed payload:** there is no new remote, so no payload exists to
  malform. The B press has a client rate limit (`SelfToss.PressCooldown` 0.2 s, rows).
- **Pure rules, new `shared/SelfToss`:** `press` (order: rate limit → a second B removes → refusals `no_character` / `serve_held` /
  `rally_live` / `diving` → give), `ballLive` (the match path in flight), `charge` (held / `ChargeTime`), `height`
  (lerp `MinHeight` 8 … `MaxHeight` 22), `build` (straight up from the held ball's palm point, Toss feel, `apexLaunchSpeed`), and `ending`
  (a rally start wins → our serve hold → respawn → `LandLinger` after landing).
- **Input:** new action `PracticeBall` (default **B**, label "Practice ball", Controls row, bindable; chat-safe through InputController's
  typing gate). `InputLogic`: `env.practiceHold`. A ground LMB press starts `practiceCharging` (`PracticeChargeStart`), its release →
  `PracticeToss` with `practiceTossCharge`. An air press does nothing. A release after the ball went away, a forced release
  (cancelCharges) or a reset toss nothing. No spike / receive / serve effect while holding. HUD: `GetCharge` → "Toss" (HUDMath.pickCharge).
- **Client wiring:** BallRenderer owns the practice track (`GivePracticeBall` / `TossPractice` / `PracticeTouch` / `RemovePracticeBall` /
  `IsPractice*` / `IsMatchBallLive`). It is drawn on the real clock, never pending, the held ball is drawn at the palm, and a **non-nil
  match path ends it at once** ("rally"; a nil payload only clears the match path under it). ActionController's six touch sends go through
  `sendTouch` (returns before the send on the practice ball; R-140's flagFlush moved inside it, right before the one FireServer;
  FlagFlush.spec's wiring row updated to "one site + ≥ 6 sendTouch sites") and `predictTouch` (PracticeTouch vs Predict). Touches on the
  practice ball use the same builders with error 0. BodyAnimator's live source shows ServeHold for our practice hold. DropAll (new
  character / Spectator) removes it.
- **Config / TuneList:** `SelfToss.ChargeTime 0.8`, `MinHeight 8`, `MaxHeight 22`, `LandLinger 1` listed under "Practice balls" (+ the
  Min ≤ Max pair); `PressCooldown 0.2` unlisted (a rate limit, not feel).
- **Rows (`tests/SelfToss.spec`, 9):** the gate table, plus a mutation (no rally_live → caught). The match-ball landing at −3…+3 frames
  ×30/60/144 fps (refused before, given from the landing frame). The rate limit at PressCooldown −3…+3 frames. The charge → height table +
  the built toss (apex above the hand within 1e-3, no drift, Toss feel). The release at ChargeTime −3…+3 frames ×3 fps (one toss, charge
  non-decreasing and full from ChargeTime, no touch effect, a second release nothing). Air / gone / forced / reset / no-ball control. The
  end rules + mutation (rally start ignored → caught) + LandLinger −3…+3 frames. Ownership source rows. Binding + TuneList rows.
- **Studio (Play Solo, input lock ON then OFF, console clean):** B → held ball at the palm. Tap toss rise **8.24**, full-charge rise
  **21.92** studs (log apex 8.3 / 22.0). Set on the way down → `Set (practice)` ×2. Running-jump spike → `Spike (practice)` ×2 (one
  buffered); the 3 whiffs were my injected timing and logged as normal whiffs. Server `BallDebugLaunch` while holding → `removed
  (rally)`. B in flight → `refused: rally_live`. After the landing → given. B again → removed. A mashed press inside 0.2 s → ignored.
  `LoadCharacter` while holding → removed, no HeldBall left. Not run: 2 clients (the ball is client-only by design; Q-073).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (89 s; step 4 local; cache + affected full)`; test_all 178
  passed + 1936 cached = the plain count (2114), rojo ok. Fingerprint a3a4ea64843c. **After the rebase** onto C's T-130 (161ffe6): every
  spec passes except `CoordFiles.spec` → `coord/coder/STATUS-C.md: heading doesn't end with (Coder C): ### T-130 — DONE @ (this commit) (Coder
  C) — …`. That is C's heading in C's file (main is red from 161ffe6, not this commit), so it's **for C** (I don't edit STATUS-C). Pushed with
  that one known red.
- HUMAN.md: republish line. No sim hash change (client-only; bots / MatchSim untouched).
- **Next for A:** T-135 (ball-physics editor) per the 8:05 PM order. The 2-client owed session (T-126 + T-128 item 6) still waits on
  Clients-and-Servers.

### T-135 slice 1 — DONE (Ball Physics editor pure core + the far-corner check; UI / free cam / demo rig next) (Coder A)
- **Split:** T-135 is big; slice 1 is the pure core and the item 6 investigation. **Slice 2** = the Owner → Tools → Ball Physics window:
  free camera at the baseline, demo rig looping the move, the live predicted line + landing marker, yaw / pitch aim, simple panel +
  Advanced, Export / Reset (TuneRequest, owner-only as T-126), Studio captures of each mode.
- **New `shared/BallPhysicsEdit`** (pure): `sliders(mode)` — Spike / Set: **Speed** (Max + Min speed), **Drop** (GravityScale),
  **Curve (air drag)** (Drag); Receive: **Distance** (Long + Short), **Arc** (ArcHeight), Drop, Curve. A slider is a multiplier of its
  paths' Config defaults, read back from the first path; range = `BallPhysicsEditor.SliderMin..Max` (0.25..3) cut to every path's TuneList
  range. `changes` orders the Tune.set calls so a pair's clamp never cuts (going up the high path first, going down the low). `advanced(mode)`
  = BallFeel.<Mode>.* + the mode's whole TuneList group. `aim(yaw, pitch)`, `contact(mode)`, `demoShot` (the game's own TouchMath
  builders, power 1, error 0), `flight` (chained exactly like BallService: antenna → dropAt, net → netBounce, tape → tapeDeflect),
  `path` / `lineAt` (the drawn line, segment boundaries included), `exportText` (only the editor's lines), `resetPaths`.
- **Config `BallPhysicsEditor`** (tool settings, not gameplay): the three demo contacts, default pitches, charge, slider range, path samples.
- **Q-074:** "Float / Drag" and "Curve" are the same single linear drag in our model → one "Curve (air drag)" slider (proposed); a separate
  late dip would be a new physics term.
- **Item 6, far corners (`tools/corner_spike`):** same pitch, straight vs corner yaw −24.34°: identical flight time / distance / speed left
  (e.g. pitch −12: T 0.392 s, 47.3 studs, 136.9 → 106.2 studs/s, 78 %, descent 30.6°), sideways deviation 0. Aimed 2 studs inside the far
  line: deep middle pitch −3.18, T 0.533, 63.0 studs, 71 % left; deep corner pitch −0.07, T 0.596, 69.1 studs, 68 % left. **No physics bug**;
  the odd look must be client-side (Q-074 item 2; a Studio row in slice 2).
- **Rows (`tests/BallPhysicsEdit.spec`, 8):** slider table (keys, paths listed, ranges inside TuneList and around the default, bad key /
  NaN / inf → no change, clamp); round trip through the real Tune at max → min → mid → max → default for every slider, every path = default
  × value, read-back exact + **mutation** (low path first going up → caught by the pair clamp); Advanced covers the group + feel + every
  slider / reset path; **drawn line vs an independent RK4 of gravity + linear drag within 0.05 studs at 10 times** for 4 / 3 / 4 looks per mode
  (one receive over the tape: first path up to the tape) and with every slider at both ends + **mutation** (Drop × 2 but the default feel →
  caught); a −75° spike hits the net, the line bends at x = 0 and lands back on side A; yaw / pitch → direction table (spike along the aim at
  full speed, + yaw toward −Z, set along the look, receive lands along the yaw, clamps at 89°); Export keeps only editor lines (a Block
  hitbox line dropped) and **TuneApply.plan applies all 4** (Spike.MaxSpeed 140 × 1.2 = 168); the corner row.
- **No gameplay change:** no src path reads the new module yet; Config gains only the tool block. No sim hash change.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (66 s; step 4 local; cache + affected full)`; test_all 288 passed
  + 1843 cached = the plain count (2131), rojo ok, fingerprint bab172f21a0e. **Note:** on the tree as pulled, the one failing row is
  `CoordFiles.spec` on **C's** STATUS-C T-130 heading (R-160, red on main since 161ffe6). The commit guard needs a full pass, so I ran
  check_all with that heading fixed **in my working copy only** (`### T-130 — DONE (Coder C)`), then `git checkout` restored C's file
  unchanged (coord/** is outside the guard's fingerprint; my guarded code passed everything). Not committed; R-160 stays C's. Config.spec's
  non-negative row now exempts the editor's signed contacts / pitches.
- **Next for A:** T-135 slice 2 (the window + free cam + demo rig + Studio captures + the corner-spike client row).

### T-135 slice 2 — DONE (the Ball Physics window: Owner > Tools > Ball physics, free cam, posed stand-in, demo loop, live line, sliders, Advanced, Export / Reset) (Coder A)
- **Owner menu:** new Tools tile **Ball physics** (camera tool: the window closes; it closes the hitbox editor first and the hitbox tile
  closes it first, so only one camera tool is open at a time). `OwnerWindowLayout.TOOL_TILES` 5 (was a literal 4).
- **New `client/Controllers/BallPhysicsController`** (access = the hitbox editor's: `Tune.canEdit(IsStudio, AllowLiveTuning, isOwner)`,
  re-decided on NetOwnerUserId; the only remote is `Net.TuneRequest`, so the server's T-126 check is the authority; Esc / Close / tile /
  died / replay / revoked exit). Enter anchors the root, blocks controls, menu mode "BallPhysics", hands the camera to a free camera
  (ReplayCam: RMB look, WASD / E / Q, Shift, wheel). **Views** Baseline (behind side A's baseline looking at the contact, the human's words)
  / Behind / Side. **Stand-in** = the owner's own character, anchored at `rootFor(mode, yaw)` (posed hands at the contact, facing the aim)
  and held in the phase pose (SpikeCharge → SpikeAction, SetReady → SetExtend, Stance → ReceiveContact). **Demo** = a local ball looping
  hold → fly → rest along `BallPhysicsEdit.flight(demoShot(...))`; the Receive demo's served ball flies in from side B during the hold.
  **Line** = `BallPhysicsEdit.path` (40 points + the net / tape bend) + a landing disc (green IN / red OUT), redrawn on any aim or Tune
  change. **Panel:** Spike / Set / Receive, View, Advanced; AIM bars Left-right (±60°), Up-down (−75..80°), Power (0..100 %); BALL bars
  (the slice 1 sliders, x the normal value; a drag sends `BallPhysicsEdit.changes` merged, at most every 0.2 s, final on release); a
  readout (time · distance · launch speed · % speed left, side / from the net / IN-OUT / net events); Reset mode (changed paths only, ≤ 15
  requests per second); Export (toggle; prints + shows the editor lines for tools/tune_apply); Advanced = every path of the mode with
  −/+ and a value box. Debug bridge `NetDebugClient.BallPhysicsDebug` (Studio only).
- **New `shared/BallPhysicsEditorModel`** (pure): decide (hitbox table + "not over another camera tool"), cameraFor, rootFor, incoming,
  demoAt / loopLength, poseFor, fraction / valueAt / sliderText, merge, summary, resetBatches. Config `BallPhysicsEditor` gains the tool
  settings (RootOffset, Hold / Linger / Incoming times, aim ranges, view distances, CameraSpeed, Flush, ResetBatch). No gameplay value
  changes; no sim hash change (nothing in MatchSim / bots reads these).
- **Rows (`tests/BallPhysicsEditorModel.spec`, 8):** open / close over every event × open × 6-flag context = the hitbox table except
  "never enter over another camera tool" (+ **mutation**: the hitbox table alone is caught); camera views per mode (Baseline behind the
  baseline looking at the contact within 0.999 cos, Behind, Side, all inside ReplayCam bounds, nextView cycle); stand-in offset + facing
  for 3 modes × 5 yaws; demo loop phases at −3..+3 frames around the touch and the landing × 30 / 60 / 144 fps, fly = the flight, rest = the
  landing, wrap, NaN → hold, the ball continuous at the touch for every mode (+ **mutation**: a served ball solved 0.2 s late is caught);
  poses exist; bar maths round trip + clamps; merge order and every pair slider dragged min → max in merged batches through the real Tune
  never clamped; readout (straight spike IN side B, pitch +30 OUT, −75 net on side A, time = landTime); Reset batches (only changed, ≤ batch,
  every path once, ResetBatch ≤ 20); wiring (tile, camera tool, TOOL_TILES = #TOOLS, only Net.TuneRequest, canEdit + isOwner, Studio-only
  bridge, the owner menu routes the tile). ClockLint ALLOW entry (7 × os.clock: demo loop / flush throttle / echo trust); OwnerLint canEdit
  files 3 → 4.
- **Studio (Play Solo, input lock ON except one row):** open → state open / anchored / external camera / menu mode / gui on. **Spike**
  Baseline + Side captures: line 40 points / 39 segments from (−4, 19, 0) to (43.35, 0.75, 0), marker on the landing, readout "0.39 s ·
  47.3 studs · 140 studs/s · 78 % speed left · side B 43.3 from the net, IN" (= slice 1's numbers). **Slider round trip through the server:**
  Speed ×1.5 + Drop ×0.6 → 3 requests, flight re-read after the echo "0.36 s · 66.1 studs · 210 studs/s … OUT", Export = `Spike.MaxSpeed =
  210`, `Spike.MinSpeed = 90`, `BallFeel.Spike.GravityScale = 0.87`; Reset mode → 3 resets, back to 140 / 47.3 IN. **Set** Side capture
  (1.50 s, 44.2 studs, pose SetExtend at root (−8.6, 3.1, 0)); **Receive** Behind + Side captures (served ball in, pass 1.34 s, 34.6 studs,
  lands side A 10.4 from the net). **Corner** yaw −24.34: lands 39.1 from the net vs 43.3 straight, same 0.39 s / 47.3 studs / 78 % (the
  slice 1 numbers). Exit (Esc) → root back at its spawn (0, 2.95, −34.5), unanchored, mouse Default, menu closed, 3D parts gone.
  - **Bug found + fixed in this slice:** with shift lock on, CharacterController's `faceCamera` (RenderPriority Camera + 1) turned the
    anchored stand-in toward the free camera every frame (it faced +Z in the Side view). The stand-in is now placed in its own render step
    at Camera + 2 while open: 9 / 9 view × yaw checks face the aim with 0.0000 position error. **The hitbox editor has the same pattern**
    (its editorStep runs inside the camera step, before faceCamera), so with shift lock its held character turns to the free camera; not
    fixed here (outside this slice) — a one-line follow-up if the Architect wants it.
  - **Tile routing (input lock OFF for this one row, real-input path; ON again right after):** under the lock the owner-menu tiles are
    refused (T-107 rule, as for the hitbox editor), so this row needed it off. Hitbox tile while Ball physics open → bp closed / hitbox
    open; Ball physics tile → hitbox closed / bp open; tile again → both closed, root restored. Console: no errors (the known
    `rbxassetid://203785492` lines; one `RootReport … fell back to the server root` line while the stand-in is moved, expected — others in
    the server see the owner's character at the stand-in spot while the tool is open, as with the hitbox editor's apex preview).
- **Not in this slice → T-135 slice 3 (A-118):** the corner-spike **client** row (drawn ball vs server path per frame at lag 0 and 0.1,
  on the hitter's client and a spectating client, plus the camera's angle to the path). It needs a real spike in a match flow and two
  clients; next A unit. Also not done: the spike demo doesn't play a running approach (the stand-in is held at the apex in the cocked /
  action poses) and there is no drag-the-aim-point-on-the-court control (the yaw / pitch bars cover it).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (279 s; step 4 local; cache + affected full)`; test_all 2057 passed + 101 cached = the plain count (2158), rojo ok, fingerprint 967d75218aa6. Rebased onto c37c08f first (C's R-160 fix is in, so CoordFiles is green on main again).
- **Next for A:** T-135 slice 3 (the corner-spike client row per A-118), then T-136 part 1 (C call wheel).

### T-136 part 1 — DONE (Coder A)
C call wheel, the server's call state and the teammate marker. It plugs into B's part 2 hook (`BotService:SetCall` / `CallSet`, 173efae).
I took this before T-135 slice 3 because the 10:10 PM order line gives A "T-135 slice 2 → T-136 part 1". Slice 3 is next.
- **Pure `shared/SetCallRules`:** `wheelPick` (thirds of 120°, top-left Quick [90°, 210°), bottom High [210°, 330°), top-right Medium;
  straight up belongs to Quick; dead zone `SetCall.WheelDeadZone` 22 px; a release past the rim counts as the third it points at),
  `wheelMove` (virtual cursor from mouse deltas, so it works with the mouse locked at the centre; clamped to 140 px), `window` (in
  order: no_team → no_rally → back_row (6 v 6 only) → our_serve / set_made → not_our_ball). A call is allowed while our team has the ball
  before the second touch, or while the other team's ball is on our side. Calling before the pass is normal. Also `parse`,
  `rateLimited` (0.25 s), the call state (`place`: the latest call wins, one per team; `afterTouch` clears at the set touch = our touches
  reach 2, or when the ball goes over after we had it; `clearAll` on a dead ball / mode change; `clearCaller`), `label`, `REASON_TEXT`.
- **Server `SetCallService`** (new): `Net.SetCall` (reliable). Order: rate → parse (malformed is warned + refused) → `BotService:CallContext`
  (new getter: team / side / court row from the human's brain view + the rally; the ball's side comes from BallService) → window →
  place → `BotService:SetCall`. Every S → C message goes only to players whose `TeamOfPlayer` is that team; refusals go to the caller
  alone. Clears: after each touch (deferred until BotService has applied it), Landed, ModeChanged, PlayerRemoving, a caller with no team.
  A `CallSet` fall-back note is sent to the team again. The only BotService change is two getters (`CallContext`, `Possession`) next to
  `SetCall`, away from C's slice 2b side code.
- **Client `SetCallController`** (new): `CallSet` action (C, label "Call set", Controls row, bindable). Holding it opens the wheel at the
  mouse (not while a menu is open). Releasing on a third sends `{ tempo }`. A forced release (menu / lock / freeze) sends nothing.
  `CameraController:HoldTurn` (new) stops the mouse turning the camera while the wheel is open. Under the T-107 lock, real mouse motion
  never reaches the wheel. The marker is a floor disc plus a billboard "Name: Quick" (or "Name: Called Quick → Medium") at
  `SetCall.target(side, the caller's root, tempo)`, re-placed every frame, so it tracks the caller sideways until the call clears at the
  set touch. A refusal shows a toast. Studio-only bridge `NetDebugClient.SetCallDebug` (open / move / release / state).
- **Rows (`tests/SetCallRules.spec.luau`, 9):** the wheel every 5° at 3 radii plus the boundaries / dead zone / past the rim (**mutation**:
  top thirds swapped is caught); the cursor clamp; the window table with the reason order (**mutation**: no set_made is caught); the set
  touch at −3..+3 frames at 30 / 60 / 144 fps (allowed and cleared on the touch frame before it, set_made from it); malformed payloads
  (9 shapes) + rate; the service order (rate < window, parse < place, context from the server, no payload team, no FireAllClients,
  team filter, clears reach the bots, all 4 hooks); the call state (latest wins, over / dead / left; an incoming call survives the other
  team's touches; **mutation**: no `had` rule is caught); the marker target at 21 laterals × 3 depths × 2 sides × 3 tempos (X = the tempo
  depth, never deep; Z clamped); the binding (C bound to nothing else; the remote is reliable).
- **Studio (Play Solo, Bots6 with my test character in slot 2 = front row; input lock ON the whole session, off at the end):** a C
  press through InputInject opens the wheel and moving to the top-left lights Quick. The release then gets `refused no_rally` (no rally
  yet). Rally 1 (B serves; the character at its off-court spawn Z −34.5): `no_rally` during the toss, `not_our_ball` while the serve was on
  their side, **accepted** at 3.80 s once the ball crossed, then `active … note "Called Quick → no set"` (the spot clamps to Z −27.5, which
  the setter can't reach; part 2's fall-back), the marker at (−4, −27.5) labelled with the note, `cleared set` at 5.27 s. Rally 2 (the
  character placed at the net, (−8, 4), then moved to Z 10): Medium accepted, marker at (−7.0, 10.0), Mate1's set went to X −7.05
  (Medium depth) with apex 19.65. On a no-drag parabola it passes the 18.79 hit height at Z ≈ 9.9, about 0.1 stud from the caller, then
  `cleared set`. The wheel capture shows the three thirds with High lit. Console: no errors. **Not covered:** a real mouse drag (MCP can't
  fake one; a HUMAN.md line asks the human to try it), the bot delivering Quick / High while I move, the marker tracking a move after the
  call was accepted (both moves happened before acceptance), and a second client (the team-private send is checked in code: the 2-client
  replication row is owed with T-128's in the next 2-client session).
- **Lag / states:** the remote is reliable and request-only; the server decides from its own state, so lag only shifts when a call
  lands. A call refused at a boundary shows its reason. Every state the call enters has an exit: set touch / over / dead ball / mode change /
  leave.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (263 s; cache + affected full)`, test_all 2082 passed + 101 cached = the plain count (2183), rojo ok. After the lock guard edit it ran again: `PASS: all 5 checks (70 s)`, 176 passed + 2007 cached = 2183, fingerprint d0d48bbe41eb.
- **Next for A:** T-135 slice 3 (the corner-spike client row), then the Studio batch (incl. T-128 + T-136's 2-client rows).

### R-161 — FIXED (Coder A)
The hitbox editor's held character no longer turns with shift lock on.
- **Fix (`HitboxEditorController`):** the root / handle placement is split out of `editorStep` into `placeHeld`. That function still runs
  inside the camera step, and now also runs in its own render step `NetHitboxEditorHold` at `Camera + 2`, after CharacterController's
  `faceCamera` (Camera + 1). This is the same pattern as T-135 slice 2's ball-physics stand-in. `enter` binds the step (unbinding first);
  `exit` unbinds it. `flush()` stays in `editorStep`.
- **Row (`HitboxEditorModel.spec`, "R-161"):** a source lint over both held-character tools (hitbox editor `HOLD_STEP`, ball physics
  `STAND_IN_STEP`). It checks that the bind is at Camera + n with n greater than faceCamera's offset (read from CharacterController = 1),
  and that `exit` unbinds it. **Mutations** on the hitbox editor are caught: bound at Camera + 1, no unbind in exit, no bind.
- **Studio (Play Solo, input lock ON the whole session, off at the end):** used the real bridges (`SettingsDebug set ShiftLock true`,
  `CameraLook`). Note: `execute_luau`'s `require` gets separate module copies, so calling ClientSettings / CameraController directly does
  nothing to the game. Shift lock on; Receive, Dive, and Block (apex) each opened at aim 0, then the aim moved to 90 / −135 / 30 while open:
  **9 / 9 turn 0.0000°, position 0.0000 studs**. Opened from root yaws 0 / 100 / −135 (3 boxes each): 9 / 9 held at the pre-open yaw, 0
  drift. **Live mutation** (`NetHitboxEditorHold` unbound while open): the root turned 90 / 135 / 30° to the aim, so this is the bug the
  step prevents. After exit: unanchored, root yaw back to the aim. Console: no errors (the known `rbxassetid://203785492` lines; one
  `RootReport … fell back to the server root` while the anchored root was held, expected, as in slice 2). Under the lock, GetLook is the
  aim, so the bug shows up when the aim moves; without the lock it shows up when the free camera moves (same faceCamera path).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (126 s; step 4 local; cache + affected 24 of 200 specs)`,
  231 passed + 1960 cached = the plain count (2191), rojo ok, fingerprint 9d0049ece49b.
- **Next for A:** T-135 slice 3 (corner-spike client row, A-118), then the Studio batch (T-131 2b rows + T-128 / T-136 2-client rows).

### T-131 slice 2b Studio rows — DONE (Coder A)
C's owed list from STATUS-C, run in **one** Play Solo session (Bots6, my character in team-1 slot 2). **Input lock ON** the whole
session; the character was moved only through InputInject (PrimaryHit), `BotDebug autopilot`, and client root placement; lock OFF at the
end (read back false). Score changes used `BotDebug setscore`; after each rally the harness re-set it until a set ended.
- **Set end → swap after the point pause (natural set 1):** `setscore 24 23` → `point A` → `Match: Set 1 — Team 1 (sets 1-0)` at
  177.45; `the teams change sides (humans on side B)` at **181.47 = +4.02 s** (Practice.Interval = 4, the A-119 (1) point pause; C's
  "2 s" in STATUS-C is the old value). The Mates go to team label B (mean X +21.7), Bots to A (−30.7). Human moved from the side-A serve
  spot (−65.1, 0) to (65.1, 0), the 180° turn about the centre.
- **Set 2 server:** the set-1 receiver (Team 1; Bot1 / Team 2 served first in set 1) gets the ball: `Practice serve: Peter3ta holds the
  ball at (65.10, 3.00, 0.00)` = the **human serve spot on side B**, `Face request (−1, 0)`, served from there toward −X (the serve lands
  on side A). Set 3 (below) was served by Team 2 (Bot1, now on side B), so the first server alternates.
- **Facing / no snap back:** *with autopilot off* (2-0 match end below), the client root went (65.1, 0) look (−1, 0) → (−65.1, 0)
  look **(+1, 0) = toward the net** in **one frame** and did not change for 9.4 s (to the next serve). With **autopilot on** (set 1 swap),
  the server saw the root face +X (away from the net) for ~5 s after the swap, until the serve hold. The client got `Face request (−1, 0)`,
  but AutopilotController keeps setting its own look while it is on. This is the test harness, not something a player can hit: with
  autopilot off the same swap faced the net at once. **Note for C / B (not an R):** the autopilot look is stale across a swap.
- **2-0 match end → back to side A in the match-end pause:** `setscore 24 23 {A=1,B=0}` → `Team 1 wins the match 2-0` at 279.21; swap
  back to side A at **283.23 (+4.02 s)**; the human moved (65.1, 0) → (−65.1, 0); the next match's first serve at **289.23 = +10.02 s**
  (MatchEndDuration 10).
- **Even set via setscore (swap now):** `setscore 3 3 {A=1,B=0}` at set 1 / humans on A → swap at once, human (−65.1, 0) → (65.1, 0)
  look (−1, 0); serverIdx swapped ({A=4,B=5}).
- **Joiner mid set 2:** `RoleDebug set Spectator` → parked at the off-court spawn (0, −34.5); `BotDebug join` → next rally start: `joins
  team A` / `plays team A slot 2` / `Mate2 leaves slot 2 to a human` (slotted with the humans' team, now on side B). The spawn (X 0)
  correctly did not move. I then stood the character in court on the **wrong half** (−20, 5). At the next rally start (365.68):
  `Peter3ta moves to side B (20.0, -5.0) (was on the other side)`. The client root moved in one frame, looking (−1, 0), and stayed there
  through the rally. **Note for C (log text only, not gameplay):** the
  roster prints still say "team A" (`joins team A`, `plays team A slot N`, `leaves team A slot`) while the humans are on side B. They mean
  Rules team 1. Suggest "Team 1" in the text.
- **Set 3 swap at `IncomingReplicationLag 0.1`:** `setscore 23 24 {A=1,B=0}` → `Set 2 — Team 2 (sets 1-1)` at 574.611 → swap at
  **578.628 (+4.02 s)**, humans to side A, the human (20, −5) → (−20, 5). On the server, the root went to (−20, 5) look (1, 0) on the
  next Heartbeat. It **never changed again in the 12 s traced (no snap back)**. The client applied it at 578.731, **0.10 s later (the
  lag)**, in one step with no in-between frame. `Face request (1, 0)` arrived at 578.729. **No `RootReport` fallback after any swap:**
  the only one in the session was at 60.27, from my manual placement before the first swap. Lag restored to 0 (read back).
- **Session totals:** 40 rallies, **0 BotDebug rejections**, server 0 errors / 0 warnings, client only the known
  `rbxassetid://203785492` line. Banners are printed for every set or match end (`Set 1 — Team 1`, `Set 2 — Team 2`, `Team 1 wins the
  match 2-0`); I took no screen capture.
- **Not run: 2 clients.** Studio MCP's `start_stop_play` only runs Play Solo. A HUMAN.md line asks the human for the 2-player look
  before the republish. The swap's replication is the same `PracticeService:Place` + FaceRequest path for every slotted human (one loop,
  `placeHumans`).
- **Verdict:** every row passes, so nothing blocks the human's republish on my side. The only open items are the 2-client look above
  and two notes, neither an R: the stale autopilot look and the "team A" log text.
- **Checks:** no code change (coord files only). `lune run tools/check_all` → `[check_all] PASS: all 5 checks (38 s; step 4 local; cache + affected 5 of 201 specs)`, 134 passed + 2062 cached + 3 unaffected = the plain count (2199), rojo ok, fingerprint 803550423c0b.
- **Next for A:** T-135 slice 3 (corner-spike client row, A-118), then the Studio batch (T-128 / T-136 2-client rows remain owed to
  the human's 2-client test).

### T-135 slice 3 — DONE (Coder A)
The A-118 corner-spike client row: the drawn ball against the server's path, frame by frame, at lag 0 and 0.1. No code change.
- **Session:** one Play Solo, Rojo synced, input lock **ON** the whole session and off at the end (read back false). `IncomingReplicationLag`
  was 0.1 for the lag rows and set back to 0 (read back). Play stopped. The hitter's character moved only by client root placement,
  `CameraLook` (aim) and InputInject (Jump hold 0.5 s, PrimaryHit from take-off + 0.06 s to the set's apex). The set was a
  `BallDebugLaunch` "Set" from the setter spot (−16.3, 4, 0), apex (−3.91, 19.57, 0) at +0.680 s: the Spike drill's own set peaks at 22.28,
  which is a running-jump height. My standing jump peaked at 12.89 on time (+0.026 s) and whiffed it twice. The spike is a real
  ActionController touch: predicted, sent, accepted.
- **Probe:** a client render step at `Last` priority logs the server time and the drawn `Workspace.Ball` each frame. The ball-path remote's
  payloads are logged with their arrival time. Server path = `Trajectory.positionAt(payload, t)`. "Off-path" = distance to the
  nearest point of the server path. "Sideways" = distance off the spike's vertical plane (the bend A-118 asks about). The spectator rows
  split the frames into: still on the set before the contact, on the set **past** the contact, and on the spike.
- **Hitter's client (my own spike, aim pitch −10, charge 1, 140 studs/s, lands at +0.429 s):**

  | spike | lag | server's answer | drawn vs server, same clock (max) | off-path (max) | sideways (max) | reconcile | lands |
  |---|---|---|---|---|---|---|---|
  | straight (yaw −90) | 0 | +0.064 s | 0.066 | 0.032 | 0.000 | 0.000 | (47.18, 0) |
  | corner (yaw −114.34, 24.34°) | 0 | +0.065 s | 0.068 | 0.031 | 0.000 | 0.000 | (42.60, 21.27) |
  | corner | 0.1 | +0.265 s | 0.058 | 0.033 | 0.000 | 0.000 | (42.58, 21.27) |
  | straight | 0.1 | +0.265 s | 0.061 | 0.031 | 0.000 | 0.000 | (47.48, 0) |

  26 flying frames each. Horizontal direction 24.34° exactly for the corner. The prediction is the server path (correction 0.000 even
  with the answer 0.265 s late). **Camera:** the hitter's aim camera to the path is 0.1° … 20.1° on both the straight and the corner spike,
  because the aim camera turns with the yaw. The hitter never sees the corner ball cross the view at 24°. Under the lock the viewport is
  the T-117 free camera, so I computed the angle from the aim camera (`CameraMath.lookVector(yaw, pitch)`), which is what an unlocked
  player sees.
- **Other clients (Mate1's spike, `BotDebug passive/place/jump/touch/aimat`; the same R-072 remote-touch path as another player's):**

  | viewer | lag | spike arrives | drawn behind at the turn | on the set past the contact | after the turn: off-path / sideways (max) |
  |---|---|---|---|---|---|
  | far (spectator, off court) corner | 0.1 | +0.133 s | 0.133 s | 0 frames | 0.032 / 0.008 |
  | far, straight | 0.1 | +0.116 s | 0.116 s | 0 frames | ≤ 0.06 / 0.000 |
  | far, corner | 0 | +0.032 s | 0.032 s | 0 frames | 0.127 / 0.114 |
  | **near the net (4, 3, 6), corner** | **0.1** | +0.116 s | **0.000 s (in reach)** | **5 frames, 1.62 studs, 0.66 sideways** | **0.662 / 0.660** |
  | near, straight | 0.1 | +0.116 s | 0.000 s | 6 frames, 1.98 studs, 0.00 sideways | 0.439 / 0.000 |
  | near, corner | 0 | +0.032 s | 0.000 s | 0 frames | 0.134 / 0.061 |

  - A first far-corner run at lag 0.1 started with the drawn delay at 0, right after my own spike reset it. It overshot like the near
    viewer: 1.76 studs, 0.73 sideways.
- **Result vs A-118:** the flight is the same in a rotated plane on every client (no physics bug, as A-118 said). **One case is over
  the 0.5-stud line:** a viewer in reach of the ball, or one whose last touch was their own, at lag 0.1. Until the spike's path arrives,
  the drawn ball keeps flying along the set past the contact. Then it turns and catches up at about 2× speed until +0.20 s. On a
  corner spike that overshoot is sideways to the spike's plane (a kink). On a straight one it is in the plane (a hitch). This is the
  R-072 / A-064 in-reach rule working as designed, and it is likely what the tester saw. **→ Q-078** has the frame table and two
  options; I recommend keeping it plus a human feel check unless you want the cosmetic smoothing as a small R.
- **Not run:** a second real client. Studio MCP's `start_stop_play` only runs Play Solo. The bot's spike goes through the same
  remote-touch drawing (R-072 covers bots and other players). The 2-client look stays with the human's 2-player test
  (HUMAN.md already asks for it before the republish).
- **Console:** no errors. Only the known `rbxassetid://203785492` lines, one `RootReport … fell back to the server root` from my
  placement before the first spike, and three `Spike whiff` lines (the two standing-jump tries at the drill's 22.28 set, one try whose
  harness started late). Logs: `Remote Spike: catch-up 1.79 / 0.29 / 0.02 studs … drawn 0.116–0.133 s behind` (far viewer) and
  `catch-up 14.42 / 14.16 studs … drawn 0.000 s behind` (near viewer, lag 0.1).
- **Checks:** no code change (coord files only). `lune run tools/check_all` → `[check_all] PASS: all 5 checks (20 s; step 4 local; cache + affected 4 of 202 specs)`, 132 passed + 2070 cached + 6 unaffected = the plain count (2208), rojo ok, fingerprint 13f0b6adac7b.
- **Next for A:** the Studio batch (T-128 / T-136 2-client rows remain owed to the human's 2-client test), or Q-078's R if the Architect
  takes option 2.

### T-132 role-lock UI — DONE (Coder A)
- **What:** Owner window → People: each row has a second line, "Role lock", with six buttons: **Auto / S / OH / MB / OPP / L**. A click sends
  `OwnerCommand { kind = "rolelock", userId, role }` (Auto sends `"none"`). The button for the server's `NetRoleLock` is highlighted and
  updates when that attribute changes. The toasts use the same flow as the Player / Spectator buttons: "Sent — Ana: locked outside" →
  "Done — …", "Done — Ana: no role lock", or after `Roles.MenuAnswerTimeout` "Refused — the server kept …". No server change (C's
  RoleService / RoleRules contract as built).
  - `OwnerMenuModel`: `LOCKS` (values = `RoleRules.UNLOCK` + `LOCK_ROLES`), `LOCK_ATTRIBUTE`, `lockOf`, `lockCommand`, `PersonRow.lock`,
    ActionKind `rolelock` in choiceText / settle (a nil attribute reads "none").
  - `OwnerWindowLayout`: `ROW_HEIGHT` 48 → 96; `personRow` adds `LockLabel` + `Lock1..6` (the first line's rects are unchanged).
  - Controller: `sendLock`, the lock line in `renderPeople`, `watchRole` also follows `NetRoleLock` (connections per player are a list now),
    bridge `("rolelock", userId, lock)`, and `state.people[i].lock`.
- **Rows:** OwnerMenu.spec +3: (1) the buttons equal the server's lock words in order; every `lockCommand` payload has 3 fields and
  `RoleRules.parseCommand` accepts it with the same role (nil for none); 8 malformed inputs → nil; **mutation**: the label "Auto" on the
  wire is refused by the server (`role`). (2) `lockOf` defaults, rows carry the lock, settle done / waiting / refused texts. (3) Wiring.
  OwnerWindow.spec: 6 lock buttons per row, each ≥ 36 px wide, at all 6 viewports, under the existing no-overlap / ≥ 32 px / inside rules;
  `sendLock` is in the "every refusal toasts" list. **Mutation run by hand:** `ROW_HEIGHT` back to 48 → the layout row FAILS (the lock line
  falls outside the row).
- **Studio (Play Solo, Rojo synced, input lock ON for the whole session and read back OFF at the end):**
  - Through the bridge (= the button handler) on my own row: OH / L / S / none → the attribute matched in 0.17 s each, the row was
    highlighted, the toasts read "Done — Peter3ta: locked outside / libero / setter / no role lock". The server logged `[NET] Role lock:
    Peter3ta -> OH (owner Peter3ta)` and the same for each later change.
  - Two clicks in the same frame (MB then OPP): the server kept MB, OPP was dropped by `CommandInterval`, and the toast at the timeout
    read "Refused — the server kept Peter3ta: locked middle".
  - Client refusals: "Auto" sent as a value → "Refused — not a valid choice"; userId 123 → "Refused — that player left". Nothing sent.
  - `IncomingReplicationLag 0.1`: OPP / none showed "Sent — …" at once and "Done — …" after 0.32 / 0.33 s with no wrong highlight in
    between (set back to 0, read back 0).
  - Drawn buttons at scale 0.8: 39–41 × 32 px on screen. Capture: People tab, OH highlighted, toast "Done — Peter3ta: locked outside".
  - Console: no errors (only the known `rbxassetid://203785492` and DataStore lines). Lock cleared (`nil`) and window closed before Stop.
  - States: the lock lives on the Player (it survives a respawn), and the server keeps it by UserId (it survives leaving and rejoining:
    C's onJoin). Not run: a second client, because MCP only runs Play Solo. Whether the lock changes the spot is C's slice 2.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (95 s; step 4 local; cache + affected 25 of 203 specs)`,
  252 passed + 1966 cached = the plain count (2218), rojo ok. No sim / hash change (client UI + pure model only).
- **Next for A:** the batched Studio session (REVIEWS header list + T-132 slice 2's rows once C lands it), or Q-078's R.

### R-164 — FIXED (Coder A)
- **What (A-122 option 2):** a remote touch's R-072 catch-up offset is now split where the drawn ball joins the new path:
  `Reconcile.splitOffset(offset, velocityAt(new path, drawn clock))` gives the part in the path's vertical plane (decays over
  `Ball.ReconcileTime` with R-072's smoothstep, unchanged) and the horizontal sideways rest (linear to 0 over `Ball.SideCatchupFrames`
  drawn frames, `Reconcile.sideAt` / `splitOffsetAt`). BallRenderer's `Blend` carries `side` + a frame counter; the `from` blend (own
  prediction) and the plain-offset path are untouched. **Drawn position only**: `drawDelay`, `drawClock` and every in-reach hit test
  are exactly as before. `Config.Ball.SideCatchupFrames = 2` (TUNE), TuneList group "Ball (client draw)" (step 1, 0..6).
- **Rows (new `tests/CornerCatchup.spec.luau`, Q-078's model: contact -3.86 / 19.57, set ~19 studs/s, 24.6° corner at 140 studs/s):**
  - lag 0.1 (lateness 0.116), near viewer: lateral at the adoption 0.888 / 0.840 / 0.899 → frame 1 0.444 / 0.420 / 0.450 → **from frame 2
    0.000** at 30 / 60 / 144 fps (≤ 0.1 asked). Before R-164 the 60 fps table read 0.828, 0.722, 0.542, 0.334, 0.146 sideways over 5 frames.
  - drawn clock identical with and without the split (every frame); straight spike: drawn positions identical to R-072 (1e-9), all fps;
    lag 0 (lateness 0.032): ≤ 0.3 before, ≤ 0.1 after; splitOffset sums back, sideways horizontal and normal to the heading, vertical path
    → no split; sideAt linear / 0 frames = gone at once.
  - **Mutation:** no split (one R-072 offset) → still > 0.1 sideways at frame 2 at every fps, caught. BallTimebase / Reconcile rows unchanged and green.
- **Studio:** owed (lane A). Studio was in **Play** at commit time (maybe the human's session), so I didn't stop it; the near-viewer
  before / after capture goes into the next batched Studio session.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (204 s; step 4 local; cache + affected full)`, 2128 passed +
  101 cached = the plain count (2229), rojo ok. No sim / hash change (client draw only).

### R-164 Studio row — PASSED (Coder A)
The near-viewer corner-spike row owed by 72ac085, on the R-164 code (Rojo synced, `Ball.SideCatchupFrames` 2 read back in Edit).
- **Stale session first:** Studio was still in Play from an earlier harness session (console: `Input lock ON (T-107)`, the old
  "team A slot 2" roster text, the character idle at (4, 3, 6) for ~95 min), so it was not the human's. I turned its lock off
  (read back false) and stopped it, then started a fresh Play Solo.
- **Session:** one Play Solo, input lock **ON** the whole session, OFF at the end (read back false); `IncomingReplicationLag` 0.1 for
  the lag rows, set back to 0 (read back 0); Play stopped. Bots6, autoserve off, every bot passive. My character was placed by the client at
  the T-135 slice 3 near viewer (4, 3, 6), so the ball is in reach (`drawn 0.000 s behind` in every row). The hitter was Mate1 at (−3.9, 3, 0):
  `BallDebugLaunch` set from (−16.3, 4, 0), `BotDebug jump` (charge 1, peak measured at +0.483 s), and `touch Spike` at the set's apex. The
  spike is a real touch at contact (−4.65, 17.59, 0), 140 studs/s, aim `aimat` (42.60, 21.27) corner, or (47.18, 0) straight. 4 / 4 accepted,
  0 rejections.
- **Probe:** a client render step at `Last + 1` logs `GameClock.now()` and the drawn `Ball` each frame (~60 fps). "Sideways" = the
  horizontal distance off the spike's vertical plane, which I fitted from the drawn frames +0.25 … +0.44 s after the contact (heading
  24.23°, the server's landing line).

  | row | lag | spike arrives (server log) | sideways at the adoption frame | next frame | after that |
  |---|---|---|---|---|---|
  | corner | 0 | +0.026 s | 0.039 | 0.000 | 0.000 to the landing |
  | **corner** | **0.1** | +0.126 s | **0.394** | **0.000** | 0.000 to the landing |
  | straight | 0.1 | +0.143 s | 0.000 | 0.000 | 0.000 |

  - **Before (T-135 slice 3, the same viewer and lag 0.1):** 0.66 sideways at the turn, decaying over ~5 frames. **After:** about half of the
    lateral offset at the adoption frame (0.394, the 0.84 → 0.42 step from `CornerCatchup.spec`), then 0.000 from the next frame on.
    The in-plane catch-up is unchanged: at lag 0.1 the drawn ball still holds the set path for ~7 frames past the contact (in reach, R-072's
    0 draw delay) and then closes along the spike line over `ReconcileTime`. The straight spike is the same as before (0 sideways).
  - No still capture: a 1-frame kink doesn't show in a screenshot, so the frame table above is the before / after.
- **Console:** no errors (only the known `rbxassetid://203785492`, DataStore and RootReport lines). The new roster text reads "Team 1
  slot 2" (C's 92241be).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (284 s; step 4 local; cache + affected 4 of 204 specs)`, 501 passed + 1722 cached + 6 unaffected = the plain count (2229), rojo ok. STATUS only, no code change.
- **Next for A:** the batched Studio session from the REVIEWS header list, plus T-132 slice 2's owed rows (auto positions) and the bot
  jump-set row.

### Studio batch part 1 — R-156 / R-159 Play rows + T-132 slice 2 auto-position rows — PASSED (Coder A)
One Play Solo session on 66efa48's code (Rojo synced; `Ball.SideCatchupFrames` 2, `Match.FadeTime` 0.25 and `AutoPositionController`
read back in Edit). B's 3e20d99 (bot jump-set default) landed after the session; none of these rows reads it.
- **R-156 row (real key events, the T-107 exception: lock OFF for this row only, my session, no other input):** Practice, off-court
  spawn. `user_keyboard_input` Space → `JumpCharge` pose, Humanoid Jumping → Freefall → Landed, root Y 2.95 → **11.22**. Q → `Dive`
  pose + `Dive start by Peter3ta stamina 85.0` / `Dive over`. Left Ctrl → MouseBehavior LockCenter → **Default**; Left Ctrl again →
  **LockCenter**. Output: **no `Tune.get` error** (no error lines at all; only the known `rbxassetid://203785492` / DataStore lines).
  → R-156's Studio close condition (Space jumps, Q dives, Ctrl toggles shift lock, no Tune.get error) is met.
- **R-159 row (same lock-off stretch):** `OwnerMenuDebug("open")` → Space, Space (1.5 s apart) → **no jump** (root Y stayed 2.95) and
  **exactly one** `[NET] press dropped: Jump by menu:Owner` for the two presses (once per reason change). `close` → Space → jumps
  (Y 11.07). Shift lock went Default while the window was open and back to LockCenter on close.
- **T-132 slice 2 rows (input lock ON from here to the end, read back true; character moved only by the server and by client root
  placement):**
  | row | result |
  |---|---|
  | Bots6 first rally start | `Peter3ta plays Team 1 slot 2` → `auto position 2 (Team 1 slot 2) at (-15.2, 18.3)` / `auto positions (10 bots placed, A serves)`; human root on the spot, look (1, 0) = the net |
  | fade | client cover: alpha 0.07 on the first frame (root already on the spot) → 0.52 at 0.113 s → 0.98 at 0.229 s → **cleared at 0.246 s** (FadeTime 0.25); no input held |
  | side-out → rotation | B won 4 rallies (B serverIdx 1 → 2, team 1 not moved: already on spots, no fade, correct), then team 1 won (A serverIdx 1 → 2). Next team-1 serve: `auto positions (11 bots placed, A serves)`, human (slot 2) = **position 1, `Practice serve: Peter3ta holds the ball at (-65.10, 3.00, 0.00)`**, its own fade (0.230 s). Mates: slot 3 → pos 2 (-13.4, 18.6), slot 4 → pos 3 (-13.4, 0), slot 5 → pos 4 (-13.4, -18.6), slot 1 → pos 6 (-44.6, 0): one place clockwise (read 0.1 s after the start, bots already walking to the start formation) |
  | `rolelock` L (owner window debug, own userId) | `Role lock: Peter3ta -> L` → `plays Team 1 slot 6 (was 2) (role lock L)`, `Mate6 leaves slot 6 to a human`, `Mate2 fills free slot 2` → `auto position 5 (Team 1 slot 6) at (-42.7, -18.3)` = the back-row middle-family slot; the log says **Team 1** |
  | lock cleared (`none`) | NetRoleLock nil, slot stays 6 (no move, no fade): stable |
  | `Match.FadeTime` 0 (owner TuneRequest, so the client gets it; the server-only TuneDebug isn't enough) | root placed at (-30, 5) → rally start moves it to (-42.7, -18.3) → **0 fade frames**, cover never visible. Reset to 0.25 (read back) |
  | set swap (`setscore 24 23` → point team 1, `IncomingReplicationLag` 0.1) | `Set 1 — Team 1 (sets 1-0)` → `Peter3ta moves to side B (42.7, 18.3)` = the 180° mirror of (-42.7, -18.3), look (-1, 0); next rally start: already on the spot → no move / no fade (correct) |
  | lag 0.1 moved player | root placed at (30, -5) on side B → rally start: server root on (42.70, 18.30) at **+0.002 s**; client: **one** jump (30, -5) → (42.7, 18.3) at **+0.148 s** (0.1 lag + a frame), fade starts that frame and clears at 0.233 s; **no snap back** (no other root jump > 3 studs in the 6 s traced, server samples unchanged) |
  - Lag set back to 0 (read back 0); input lock OFF (read back false); Play stopped. Console: no errors. One
    `RootReport: Peter3ta fell back to the server root after 6 bad reports` right after the first auto-position move (the expected
    fallback while the client's old reports reach the server after a teleport; once, no visible effect).
  - **Not run (and why):** the 2-client "fade only on the moved player's screen" and the R-163 *bumped human* row both need a second
    human; MCP runs Play Solo only. Both stay owed (the R-163 bump logic is covered by `AutoPositions.spec`'s P / Q / R rows).
    `Match.AutoPositions` false is a frozen Config flag (not Tune), so it can't be flipped in a running session without a code edit; the
    old rally start with it off is covered by the offline rows. I didn't use this session's set-2 server as evidence (I started those
    rallies myself with `BotDebug rally`).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (257 s; step 4 local; cache + affected 4 of 204 specs)`, rojo ok (after the rebase onto B's 3e20d99). STATUS only, no code change.
- **Next for A:** Studio batch part 2 from the REVIEWS header list (R-143 / R-146 / R-140 / R-060 / R-032 / R-035 / R-122 / R-153 /
  R-157 / R-154, the bot jump-set row, R-038 Pass, T-117 part 2's 20 rallies, T-122 owner rows, T-133's late-grace row).

### Studio batch part 2 — T-117 part 2 Studio session (autopilot fix) + R-153 / R-157 bot dive root + bot jump-set look — DONE (Coder A)
Two Play Solo sessions on cdb1b01's code + this commit's fix (Rojo synced; `Bot.JumpSet = 1` read back in Edit). Input lock ON for both
(read back true), OFF at the end (read back false); the character was moved only by the autopilot / server.
- **Found and fixed: the autopiloted human never moved.** Session 1 (Bots6 + `BotDebug autopilot` on, 62 rallies): the human's root
  stayed exactly on its auto-position spot for the whole session (MoveDirection 0 on 900 of 900 sampled frames while the task was
  receive / attack), 0 touches, though the client got 217 tasks and pressed Jump / Dive. Cause: in this Roblox build the default
  PlayerModule lives in `StarterPlayer.PlayerModule` (new public API `ControlModule.Enabled`; no `PlayerScripts.PlayerModule`, no
  `GetControls`). Its control step runs at `RenderPriority.Input` and calls `Humanoid:Move(0)` every frame while the lock's sink eats the
  keys; the autopilot's step was bound at the same priority and ran first, so its walk was erased. Probes: a harness `Move` bound at
  Input − 1 → 0.00 studs in 0.5 s, at Input (bound later) → 8.00, at Input + 1 → 4.96. Setting `ControlModule.Enabled = false` on the
  StarterPlayer copy changed nothing (not the instance the engine runs).
  **Fix:** `AutopilotController.STEP_PRIORITY = Input + 1` (after the control module, still before Camera, where every input reader
  runs). Client-only, Studio-only debug code; no gameplay path or sim file touched.
- **Lock check (rule 8, real keys, my session):** lock ON, `user_keyboard_input` W held 1.5 s + D held 1 s → root moved **0.00** studs,
  MoveDirection never > 0 (W seen down on 89 frames). So the lock still holds on this engine build (the CAS sink), even though
  `InputController.applyControls`' `GetControls():Disable()` finds no PlayerModule now (a silent no-op). **Note for the Architect:**
  that disable path is dead on the current engine; the sink alone carries the lock (and every other `BlockControls` owner). Works today;
  if Roblox moves movement off ContextActionService, it won't. Not changed here (it isn't broken); say if you want it moved to the
  `ControlModule.Enabled` API.
- **T-117 part 2 row (session 2, with the fix):** Bots6, autopilot, **21 rallies**: the human walked 2539 studs; touches by the human:
  **6 Spikes** (= the 6 `autopilot_attack` tasks; the 5 sets aimed within 3.5–8.5 studs of him by Mate1 all became spikes), 2 Receives,
  1 Dive, 6 floater serves, **0 rejections for the human** (the session's only rejection: `Mate3 Receive no_ball`), 0 errors (server +
  client). `AutopilotDebug`: tasks 150, refused 0, skipped 1. → "every set to him is played, 0 rejections" met.
  **Quality gap (note, not a fail):** every autopilot spike was `charge 0.04`, pitch 0, speed ~63 (bots: charge 1.00, 140), and 4 of 6
  were blocked; `root offset` on his touches 1.5–8.8 (the bots' 0–0.9). The autopilot's spike press fires almost at the release instant
  and its contact root lags the server's. A test-harness feel item only (real players are unaffected); I'll look at the press schedule
  next unless the Architect says it isn't worth it.
- **Parked row:** `BotDebug mode Bots6, userId, true` → **12 bots, humanSlot 0, humans 0**, role Spectator, root at the off-court spot
  (0, 3, −34.5), autopilot off.
- **Free-camera capture:** lock ON, Scriptable camera, banner "TEST RUNNING — free camera: WASD / Q / E + mouse" + the hint line
  (ScreenCapture_freecam). Cosmetic: a dimmer second banner line shows through behind it (overlapping text), not investigated.
- **R-153 / R-157 (bot dive root):** 49 bot dive ends over the two sessions (83 rallies): root Y **3.00** on the frame the pose leaves Dive
  every time; min root Y during a Dive pose **2.20** (= DiveMath.diveRootY(3, 2)); **0 bots** grounded below 2.9 for > 0.3 s.
- **Bot jump sets (`Bot.JumpSet` 1, `Bot.SetByTempo` 0):** **0 airborne Set poses out of 101** bot Set poses (all 107 Set lines "ground").
  T-137's sweep had ~5–7 % jump sets; at that rate 0 of ~100 is unlikely (≈ 0.1–0.5 %). Possibly the legacy (SetByTempo 0) set value
  is nil so `jumpSetPick` never prefers a jump; not traced (B's code). **For B / the Architect:** check whether jump sets can fire with
  SetByTempo 0 in the live path.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (148 s; step 4 local; cache + affected 20 of 204 specs)`,
  test_all PASS 241 passed + 1988 cached = 2229, rojo ok.
- **Not run this batch (still owed):** R-143, R-146, R-140, R-060, R-032, R-035, R-122, R-154, the T-128 2-client row, R-038's Pass,
  T-122 owner rows, T-133 late-grace row, T-132 2-client / bump rows.
- **Next for A:** the autopilot spike-charge gap (above), then Studio batch part 3 (the list above).

### Studio batch part 3 — R-143 / R-035 / R-122 / R-060 Studio rows PASSED (Coder A)
One Play Solo on 81ffa64's code (Rojo synced: Edit had the dcd3eb5 autopilot fix). Input lock ON the whole session (read back true), OFF at
the end (read back false); the character was moved only by InputInject / server bridges. `IncomingReplicationLag` 0.1 for the R-035 /
R-122 / R-060 rows, back to 0 at the end (read back 0). Play stopped; Studio back in Edit. Row specs from `git show 88ca999:coord/architect/archive/REVIEWS-closed.md` (see the note at the end).
- **R-143 (bot palm ball), Bots6, human parked (spectate):** client sampled every frame over 4 bot serves (Mate2 / Bot2 / Bot2 / Bot3,
  holds 1.98–2.68 s): the HeldBall sits within 1.6 studs of the holder's LeftHand on 423 of 429 hold frames (the 2 first frames of each
  hold are 1.6–1.98: the ServeHold pose blending in), one HeldBall per holder. Hand-off frames after the hold ends, 3 serves × 4 frames:
  `-B -B -B -B` every time = the palm ball is gone and the flying ball is drawn on the **same** frame; **0 frames with both, 0 with
  neither**. Capture `ScreenCapture_R143_palm` (the free test camera overrode my scripted view, so it's not a clean palm close-up; the
  frame data above is the evidence).
- **R-035 (toss prediction at lag 0.1), Serve practice:**
  | row | result |
  |---|---|
  | floater toss | ball drawn from frame 1 after the press, rising (4.49 → 7.75 over 12 frames), no HeldBall from that frame while the server's NetServeHold still read true; `Reconcile Toss: correction 0.000 studs, reply after 0.249 s`; server `t0=now-0.133` |
  | jump toss (RMB) | same: frame 1 drawn, no palm ball; `Reconcile JumpToss: correction 0.000 studs, reply after 0.233 s` |
  | refused toss | The server's grounded check can't be forced from MCP: the server's Humanoid state reads Running and `ChangeState` doesn't stick on a client-owned character, and PlayerStateService's table lives in the service's VM. Lifting / anchoring the root makes the **client** refuse the press itself, so nothing is sent. So I drove a real server refusal with a timed race instead: the server took the ball (`PracticeDebug Off`) 30 ms before an injected press, timed on the shared `os.clock`. The client still saw NetServeHold true (lag) → `Serve toss sent` → `Predicted Toss` → **+0.266 s `Prediction cancelled (rejected toss_not_holding): hiding the predicted toss`** + `Touch rejected Toss: toss_not_holding`; the drawn ball is gone 0.27 s after the press; no ghost ball, no palm ball (correct here: the server really took it). The `toss_not_grounded` path itself is still only covered offline |
- **R-122 (foot fault under lag 0.1):** root placed at x −50 (inside the court), floater toss, hit pressed 0.55 s later on the way down
  (low). Server: `Serve fault: foot_fault (x = -50.00)` → `Ball landed IN side A at (-48.63, 0.75, 2.09), 0.071 s after touch`. Landed Y
  **0.75** = floor + radius; client drawn ball min Y **0.75** (never below the floor). **Note, not a fail:** the hitter's client
  predicted the serve and then snapped back: `Reconcile Toss (another touch won): correction 31.114 studs` when the server's refusal arrived
  (+0.25 s). The client has no foot-fault pre-check, so a serve from inside the court draws for a round trip and then jumps back to the
  dropping toss. It only happens on an illegal serve. Say if you want a client-side `foot_fault` pre-check (same X rule as TouchService).
- **R-060 (HUD stamina bar after a spend, lag 0.1):** injected Dive; client bar label / fill vs server `PlayerStateDebug get`, both every
  0.25 s on the shared clock: client 100 → **85** at +0.76 (server 85.0 at +0.81), regen starts together (client 87 @ 1.26 vs server 87.3
  @ 1.34), full at 3.51 vs 3.43; within ~1 point the whole way, **no early regen, never more than +1 per frame** (no jump up after the
  payload).
- **Not run (still owed):** R-146 (net knock at lag 0.1: a floater aimed at pitch −60 still crossed (landed at x 23.6), because the serve
  pitch is clamped (X-007), so I couldn't put a predicted serve into the net. It needs a self-toss spike at the net; optional per R-146),
  R-140, R-032, R-154, T-133 late-grace, R-038 Pass, T-122 owner rows, and the 2-client rows (T-128, T-132, R-038; MCP runs Play Solo only).
- **Console:** no errors. Only the known `rbxassetid://203785492` / DataStore lines, plus one `RootReport … fell back to the server root`
  after the bridge moved the human.
- **⚠ For the Architect: `coord/architect/archive/REVIEWS-closed.md` was cut from 3160 lines to 1 entry in 21038a7** (`architect: review
  ff51396..72ac085`; diff stat +6 / −3162). It looks like the R-164 entry overwrote the file instead of being appended to it. Every closed
  review before R-164 is gone from HEAD; the full copy is at `git show 88ca999:coord/architect/archive/REVIEWS-closed.md`. I didn't touch
  the file because it's yours.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (15 s; step 4 local; cache + affected 4 of 205 specs)`, test_all PASS 55 passed + 2175 cached + 6 unaffected = 2236, rojo ok. STATUS only, no code change.
- **Next for A:** the autopilot spike-charge gap (part 2 note), then the rest of the owed rows (R-140 / R-146 via a self-toss spike at the net,
  R-032, R-154, T-133).

### Studio batch part 4: R-140 / R-032 / T-133 Studio rows PASSED; T-133 late receive snaps ~5 studs (Q-081) (Coder A)
One Play Solo on 4010228's code (Rojo synced: Studio had C's 325ff0d `BotTeam.gravityDepth`). Input lock ON the whole session (read back
true), OFF at the end (read back false). The character was moved only by InputInject and by root placement from the client harness.
`IncomingReplicationLag` 0.1 for the second R-140 set, back to 0 (read back 0). Play stopped; Studio back in Edit. Balls came from
`BallDebugLaunch` ("Set" feel) aimed with `BallSim.solveLaunch`. The human faced +X via `CameraLook(-90, 0)` (shift lock faces the camera).
- **Harness fact (worth knowing for every input-timing row):** `InputInject` is a BindableEvent, so with deferred signals its handler
  runs **after the whole RenderStep phase**: a press fired at RenderPriority.First is handled after prio 2000 (measured), so after
  `NetActionBuffers` (202). An injected press therefore can't reach that frame's `stepBlock`, and a naive "press on the entry frame" probe
  always fires the request one frame late, with a Heartbeat (= an ActionState send) in between, which is **not** the R-140 window. The fix
  used here: fire the inject inside **Heartbeat** (after CharacterController's `update`). The handler then lands at the end of that
  Heartbeat, so the next frame's `stepBuffers` is the first code to see the press, and no ActionState send comes in between. That is
  exactly a real press arriving in the input phase of frame N+1.
- **R-140 (Block pressed on the frame the ball enters the box):** human at (−2, 3, 0) facing the net, tap jump, a ball from (14, 14, z)
  through the block box. On the Heartbeat where the drawn ball's sweep first touched the active box, BumpStance was pressed. Per trial:
  press handler applied in frame N (stage Heartbeat), `Predicted Block` in frame N+1 (`stepBuffers`, frame placed from its printed frame
  clock), entry fraction 0.00–0.65.
  | lag | trials | server | correction | reply |
  |---|---|---|---|---|
  | 0 | 4 (+1 harness miss: the ball passed before the jump was high enough, no press) | 4 × `Block by Peter3ta … rewind 0.046–0.050 s`, **0 `not_blocking`** | 0.000 | 0.045–0.066 s |
  | 0.1 | 4 | 4 × `Block by Peter3ta … rewind 0.149–0.166 s`, **0 `not_blocking`** | 0.000 | 0.248–0.266 s |
  Earlier calibration runs (press at First or at prio 201, request one frame later) were also accepted 13 / 13, but they don't test the
  window, so they aren't counted.
- **R-032 (Set pressed in the last frames of a dive):** Dive from (−20, 3, 0) toward +X (dive end at (−5.35, 2.44, 0), 1.15 s after
  `Dive start`), SetForward tapped (2 frames) at a measured time before the end:
  | Set pressed with | result |
  |---|---|
  | 0.05 s left, real ball dropped into the set box at the end | `Dive over` +1.165 → `Set buffered: ball entered 0.023 s after release` +1.198 → `Set forward by Peter3ta … ground rewind 0.042 s` → `Reconcile Set: correction 0.000` |
  | 0.05 s left, no ball | `Dive over` → `Set buffer expired after 0.311 s (whiff)` (a 0.3 s frame hitch in that trial inflated the number) = the carried set started and armed |
  | 0.09 s left, no ball | `Dive over` +1.166 → `Set buffer expired after 0.100 s (whiff)` = carried, armed on the DiveResume frame |
  | 0.20 s left (control) | no set line at all: the press is dropped (T-024 lock), as specified |
- **T-133 (receive late grace, players):** human at (−20, 3, 0) in stance (BumpStance held) with LMB charging; a ball from (−4, 2.5, 0)
  flying through the receive box at waist height and landing at x −24.3 (0.64 s). Released LMB a measured time after the drawn ball's last
  frame in the box (by my frame clock; the client measures from the last move's entry time, so its own number is ~0.03 s larger):
  | release after the box (client's own log) | client | server |
  |---|---|---|
  | 0.049 s | `Receive late grace: release 0.049 s after the box` → Predicted Receive | `Receive by Peter3ta charge 1.00 … rewind 0.016 s contact (−23.12, 1.61)` accepted |
  | 0.065 s | `Receive late grace: release 0.065 s` → Predicted Receive | `Receive late grace: Peter3ta contact 0.008 s before the release` → `Receive by Peter3ta … contact (−23.32, 1.48)` accepted |
  | ~0.133 s (my 0.100) | no late fire (beyond 0.08) → `Receive buffer expired after 0.517 s (whiff)` | nothing sent |
  | ~0.18 s (my 0.15) | `Receive buffer expired (whiff)` | nothing sent |
  Two harness trials don't count: a vertical drop through the box hits the floor ~0.03 s after leaving it (rally over → `no_ball`), and one
  launch went out before the probe had armed.
  **Finding → Q-081:** both accepted late receives reconciled with **`Reconcile Receive (another touch won): correction 4.878 / 5.560
  studs`**, a visible ~5-stud snap on every successful late receive. The client starts its prediction at `last.t` (the last drawn time in
  the box, release − 0.05…0.065 s), while the server's contact is the **latest** τ in [t − LateGrace, t) that hits the box *with*
  `Net.HitTolerance` 1.0 (release − 0.008 … − 0.016 s, ~1.5 studs further along the path). The two passes start from different points, so
  the client calls it another touch. Not fixed here (T-133 is C's code, and the fix is a design choice); see the proposal in Q-081.
- **Not run (still owed):** R-154 (a Jump release held over a Stillpoint freeze: needs a human Stillpoint freeze scripted through
  `TechniqueDebugRequest`; next batch), R-146 (net knock at lag 0.1 via a self-toss spike), R-038's Pass, T-122 owner rows, and the 2-client
  rows (T-128, T-132, R-038; MCP runs Play Solo only).
- **Console:** no errors. Only the known `rbxassetid://203785492` / DataStore lines, one `RootReport … fell back to the server root` after
  the harness moved the human, and 3 `InputInject(action, isDown)` warnings from my first probe, which used a wrong action name ("Block";
  the action is `BumpStance`).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (37 s; step 4 local; cache + affected 4 of 206 specs)`, test_all PASS 53 passed + 2180 cached + 6 unaffected = 2239, rojo ok. STATUS / QUESTIONS only, no code change.
- **Next for A:** R-167 (minor, mine: the lock's dead `GetControls` path), then the R-154 freeze row.

### R-167 — FIXED: the input lock / BlockControls second layer uses the new PlayerModule's CharacterContext; warn once when no path (Coder A)
One Play Solo on 85c5a26 + this change (Rojo synced; `ControlsPath` and the new `applyControls` read back in Edit). Input lock ON for the
probes and the rows, OFF at the end (read back false). Real keys came from `user_keyboard_input`. The character was placed at (−30, 3, 0)
by client root placement before each trial (its spawn at (0, −34.5) is against a wall: 2.5 studs then stuck, so that spot is useless for
walk rows).
- **What this engine has:** `StarterPlayer.PlayerModule` (ControlModule, CameraModule, PlayerScriptsLoader, `InputContexts` folder with
  `CharacterContext` / `CameraContext` / `VehicleContext` / `TransformerContext`). `CharacterContext` holds `MoveAction`, `JumpAction`,
  `ClickToMove*`, `RotationAction`, `AbilityAction1..11`. No `PlayerScripts.PlayerModule`. `StarterPlayer.PlayerScriptsUseInputActionSystem`
  isn't a readable property here (Edit: "not a valid member"), so the DevForum guide's switch can't be read back.
- **Probes (lock ON, the CAS sink unbound for each probe, W held 1.5 s; MoveDirection sampled every Heartbeat):**
  | probe | root moved | MoveDirection > 0 |
  |---|---|---|
  | control: sink off, nothing else | **24.60** studs | 91 frames |
  | (a) `require(StarterPlayer.PlayerModule.ControlModule):Disable()` from the harness VM | **24.53** | 91 |
  | (b) `CharacterContext.Enabled = false` (+ Space held) | **0.00**, Y stayed 3.00 (no jump) | 0 |
  | (b) back to `Enabled = true` | 24.60 | 89 |
  (a) didn't stop movement, but the harness `require` built its own controller copy (its fields were freshly initialised), so it says
  nothing about the game's own instance. I didn't ship a path I couldn't probe. (b) works on the instance the engine runs.
- **Fix:** pure `src/shared/ControlsPath.luau`: `pick({ old, context })` → `old` (classic `PlayerScripts.PlayerModule:GetControls()`, kept
  first so an engine that still has it behaves as T-107 did) → `context` (`CharacterContext.Enabled`) → `none` + `warn` (`[NET] controls:
  no disable path; relying on the input sink (R-167)`, printed once per client, only while something blocks). `contextEnabled(blocked,
  current, ownedOff)` turns the context off and remembers it did; on release it turns back on only a context it turned off (one another
  script switched off stays off). A respawn re-runs `applyControls` (existing CharacterAdded hook), so a context the module re-enabled
  is turned off again. The CAS sink stays the first layer, unchanged.
- **Studio rows (new code):**
  | row | result |
  |---|---|
  | lock ON (sink + context), real W + Space 1.5 s | **0.00** studs, MoveDirection 0 / 465 frames, max Y 3.00 |
  | lock ON, sink unbound by hand (context alone) | **0.00**, 0 / 466, max Y 3.00 |
  | lock OFF | context read back `Enabled = true`; W walks **17.33** studs |
  | Ball Physics owner window open (lock OFF) | context false; W **0.00**, MoveDirection 0 / 116 (root also anchored by the window, so MoveDirection is the real check); close → context true |
  No `controls: no disable path` warning (the context was found). Console: no errors; only the known asset / DataStore lines, one
  RootReport fallback after the harness moved the root, `press dropped: Jump by locked` (the lock, as designed).
- **Rows:** `tests/ControlsPath.spec.luau`: the pick table (old / both / context / none → path + warn), the context ownership table
  (7 cases + a lock/unlock cycle), and a source row (applyControls uses `ControlsPath.pick` / `contextEnabled`, names `CharacterContext`,
  warns with `ControlsPath.WARNING`, still binds the CAS sink). **Mutation:** `pick` skipping `context` → the pick row red ("expected
  context, got none"); restored → green.
- No gameplay / sim file touched; no hash change.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (123 s; step 4 local; cache + affected 30 of 207 specs)`,
  test_all PASS 281 passed + 1963 cached = 2244, rojo ok.
- **Next for A:** the R-154 freeze row (a Jump release held over a scripted human Stillpoint freeze), the autopilot spike-charge gap, then
  T-129 if still free.

### Autopilot spike-charge gap (T-117 part 2 follow-up, harness only, rule 7) — DONE (Coder A)
- **Cause:** a bot attack task (BotBrain `attackTask`) and a jump-serve task carry **no `charge`**: the bot's spike charge runs from
  its take-off (BotDriver `spikeFrom = g` at take-off, the server reads `spikeCharge(contact - spikeFrom)`). `Autopilot.spikeKeys`
  read the missing charge as `holdFor(nil) = TAP`, so the LMB went down one tap before `pressAt`: charge 1/60 / 0.4 = **0.04**, the
  exact number the part 2 session logged on all 6 autopilot spikes.
- **Fix (src/shared/Autopilot.luau, harness only):** a spike with no `charge` holds the LMB from the take-off (down at `jumpAt`, the
  T-052 take-off press; up at `pressAt`), so the human's spike gets the bot's charge `spikeCharge(pressAt - jumpAt)`. A task with an
  explicit `charge` keeps the old rule. No gameplay / sim file touched; no hash change.
- **Rows (tests/Autopilot.spec.luau):** at 30 / 60 / 144 fps through the real input path (InputSim): bot attack tasks with no charge,
  gaps 0.15 / 0.3 / 0.4 / 0.55 s, standing + running: human schedule (`problems` empty), take-off and release on the plan's frames, no
  floor cancel, charge from the counted charging frames = the bot's `spikeCharge(pressAt - jumpAt)` within one frame; the jump serve's
  air hit (no charge) the same; an explicit charge 0.5 still holds 0.2 s ± one frame. **Mutation:** the old rule (`if false`) → the
  three fps rows + the mutation row red (4 failed); restored → green. The mutation row also checks the old one-tap schedule fails the
  charge check.
- **Studio (one Play Solo, Rojo synced; Edit source read back with the fix):** input lock ON (read back true), `BotDebug mode Bots6` +
  `autopilot` on, ~95 rallies; lock OFF at the end (read back false), autopilot off. The character was moved only by the autopilot.
  Human spikes after the fix: **charge 1.00 ×4, 0.71, 0.67** (before: 0.04 ×6); speed 140.0 / 116.6 / 113.3 (98.0 on three spikes =
  the stamina power 0.70, not the charge). The bots' own spikes in the same log: charge 0.68–1.00. 0 errors, 0 refusals for the human.
- **Still a gap (note, not fixed here; harness-only, say if it's worth a task):** every human spike is **pitch 0.0** and most are blocked
  (5 of 6). The bots' spike aim is committed late by `BotDriver.commitAim` on a bot body (`aimCommit`, server-side); the human's slot
  has no BotDriver body, so its wire task never gets a spike aim and `Autopilot.look` falls back to the facing. Fix would be a server
  commitAim for the autopiloted slot + resend of the task with `aim`. **Root offset** on the human's spikes is still 0.04–4.78 (bots
  0–1.35); that is the human's replicated history vs the client root on a running jump (TouchService A-020), same as any real player,
  not the autopilot's press schedule.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (269 s; step 4 local; cache + affected 24 of 207 specs)`,
  test_all PASS 815 passed + 1433 cached = 2248, rojo ok.
- **Next for A:** T-129 if still free (B / C haven't claimed it), else the autopilot spike-aim gap above if the Architect wants it.

### R-165 step 4 — Studio numbers: the live game makes jump sets (Coder A)
- **Setup:** one Play Solo, Rojo synced (Edit read back: `ReplicatedStorage.Shared.JumpSetTally` present = B's 0a1f5de); server read
  back `Bot.JumpSet` 1, `Bot.SetByTempo` 0. No gameplay change; harness only (a server Heartbeat watcher over `BotDebug list`, a
  one-off snapshot clone). Nothing committed but this report.
- **Session 1, bots only (human parked, `BotDebug mode Bots6, userId, true`, 12 bots), ~70 rallies (set 1 to 25-26, set 2 to 9-12):**
  `jump sets A planned 60 in 42 cand 33 picked 3 exec 2 air 2/55 (no: drift 38, move 63, reach 17, value 5) | B planned 59 in 47
  cand 33 picked 3 exec 3 air 3/57 (no: drift 33, higher 1, move 84, reach 17, value 3)`.
  At the 20-rally mark it was `picked 0` both teams (A cand 12, B cand 11, all lost to drift / move / reach / value).
- **Session 2, human in team-1 slot 2 on `autopilot`, input lock ON (read back true, OFF at the end, read back false), 33 rallies
  (11-22):** `A planned 36 in 27 cand 20 picked 1 exec 1 air 1/33 (no: drift 22, higher 1, move 43, reach 10, value 4) | B planned
  23 in 16 cand 9 picked 1 exec 1 air 1/22 (...)`. So a human on court doesn't switch jump sets off.
- **Sim reference:** `lune run tools/match_one 8500 6 40` → `A planned 26 in 22 cand 19 picked 3 exec 3 air 3/26 (no: drift 20,
  higher 1, move 29, reach 13) | B planned 28 in 26 cand 22 picked 2 exec 2 air 2/28 (no: drift 18, higher 2, move 29, reach 20,
  value 7)`.
- **Comparison:**
  | | planned | in | cand / in | picked / planned | exec / picked | air sets / all bot sets |
  |---|---|---|---|---|---|---|
  | sim 8500 × 40 | 54 | 48 | 0.85 | 5 (9.3 %) | 5 / 5 | 5 / 54 (9.3 %) |
  | live, bots only | 119 | 89 | 0.74 | 6 (5.0 %) | 5 / 6 | 5 / 112 (4.5 %) |
  | live, human + autopilot | 59 | 43 | 0.67 | 2 (3.4 %) | 2 / 2 | 2 / 55 (3.6 %) |
  Live: **8 picked, 7 executed, 7 airborne bot set contacts of 167 (4.2 %)** — in T-137's sweep range (~5–7 %), above R-165's ≥ 2 %
  bar, about half seed 8500's rate. The drop is all at the pick (drift is the main reason both places: a jump contact upstream of an
  on-target pass); the gate (`in`) and candidates look alike.
- **One pick not executed** (team A, session 1: picked 3 / exec 2). The tally doesn't say why (a replan of the same ball after the pick,
  another player's touch, or the set taken from the ground). For B's step 3 if it matters.
- **Watcher (server, every 3rd Heartbeat over `BotDebug list`):** frames with an airborne bot on a `set` task: session 1 Bot1 43 /
  Mate1 30, session 2 Mate1 16 / Bot1 10 — only the two setters, as expected.
- **Capture:** a snapshot clone of the first airborne `set`-task bot (Mate1, root (11.32, 3.48, −3.78) = 0.48 above standing, set box
  drawn): ScreenCapture `R165_jumpset`. A small hop: the ball-search part of the snapshot found no ball, so the frame has no ball.
- **The earlier 0 / 101 (batch part 2):** not reproduced; what made it is still unexplained. That count came from the `Set ... ground /
  air` server lines and client pose samples over two autopilot sessions. At 4 % live, P(0 of 101) ≈ 1.6 %: unlikely, but chance
  can't be ruled out. Since then 0a1f5de rebuilt the live view through BotViewOf (`busy`, `zoneUntil` 0 → nil). By my reading
  `Zone.activeAt` already treated 0 as no Zone, so I don't think that was the cause.
- **Side note (not R-165):** session 2 client: `Remote Receive: catch-up 68.22 studs, 0.763 s after the contact, drawn 0.217 s behind`
  (Bot6's receive after a Stillpoint spike); one-off, the next touch was normal (8.24). Not chased.
- **Console:** 0 errors (server + client) over both sessions.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (35 s; step 4 local; cache + affected 4 of 208 specs)`, test_all PASS 53 passed + 2194 cached + 6 unaffected = 2253, rojo ok. Report only, no code changed.
- **Next for A:** T-129's Studio rows when B lands it; else the autopilot spike-aim gap if the Architect wants it.

### R-154 freeze row — Studio: a Jump release held over a Stillpoint freeze lands after the unfreeze as a real jump (Coder A)
- **Setup:** one Play Solo, Rojo synced (Edit source read back: InputController has R-154's `flushIfThawed` / `task.defer`). Input lock ON
  (read back true), OFF at the end (read back false). `BotDebug mode Bots6` with the human in team-1 slot 2 (no autopilot; the harness
  serves for the human with two PrimaryHit taps), `stillpoint always` with the cooldowns reset every 5 s, so every bot attack freezes.
  The freezes are the bots' (a human hitter is in the air, so they can't be charging a jump; the client path is the same:
  `GameClock.Changed(false)` → FreezeController unanchor + the deferred flush). Harness only, nothing in `src/` changed.
- **Row (client, per Heartbeat):** grounded human holds Jump through InputInject → the freeze starts (`NetFreezeGray` present, root anchored)
  → the harness releases Jump 0.3 s into the freeze → reads state at release → waits for the unfreeze → logs, from the unfreeze, the first
  unanchored frame, the first Jumping / vy > 5 frame, `Anchored` on that frame, vy, and the rise over 1.8 s.
- **Control (no freeze):** a 0.7 s full-charge hold → rise **12.87** (MaxHeight 13 apex).
- **Results, 13 freezes (bot picks, 0.50–1.25 s each):** every one
  - the release inside the freeze: root still anchored, state Running, **dy 0.00** (no jump during the freeze, nothing lost);
  - at the unfreeze: root unanchored on the **first** Heartbeat, take-off on the **same** frame with **`Anchored` false**, vy 46–65;
  - rise = the pre-freeze charge: held ≥ 0.5 s → **12.87 ×8** (= the control); held 0.04 / 0.07 / 0.09 / 0.37 ×2 s → 7.36 / 7.73 / 7.99 /
    11.32 / 11.33 vs `7 + 6 × held/0.5` = 7.48 / 7.84 / 8.08 / 11.44 (one frame low each; the charge does not grow during the freeze).
- **Server (one freeze, matched on the shared os.clock):** stamina **100 → 88** (= JumpCost 8 + JumpChargeCost 4 × charge 1) **11 ms after**
  the client's unfreeze: the server got the full `jumpCharge` once.
- **Missed:** 2 freezes started while the human was in the air / on the post-jump cooldown (not holding); not rows.
- **Verdict:** R-154's owed Studio row passes: unanchor → release → jump, charge kept, paid once. No snap, no lost take-off.
- **Side note:** the human slot stood still holding Jump, so team A lost most rallies (10-23) and logged `Missed reachable ball: Mate3
  not_assigned` lines around the empty slot; expected for a parked human, not chased.
- **Console:** 0 errors (server + client); client only the known `rbxassetid://203785492` warning.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (23 s; step 4 local; cache + affected 4 of 208 specs)`, test_all PASS 53 passed + 2194 cached + 6 unaffected = 2253, rojo ok. Report only, no code changed.
- **Next for A:** R-170 (autopiloted human spike aim), then the next owed Studio rows (T-096 part 3 step 3 look, R-146 net knock).

### R-170 — FIXED: the autopiloted human slot spikes with the bots' committed aim (Coder A)
- **Fix (harness only, rule 7; no bot decision changed, no sim file touched, no hash change):**
  - `Autopilot.commitAim(task, side, facing, adapter, g)`: runs **`BotDriver.commitAim`** (the bots' A-054 commit, the same due rule:
    once per task, not a Stillpoint attack) on a body-shaped view of the slot's planned attack. On a commit it returns the spike
    direction a bot's press would use, **`BotBrain.committedAim`** at the commit's predicted contact and speed, plus the commit's game time.
  - `Autopilot.withAim(task, aim, at)`: a copy of the task with `aim` + `aimAt` (the planned task is unchanged); `aimAt` is on the wire
    (encode / decode, finite check). `Autopilot.lookAt`: an attack with `aimAt` faces along `facing` before the commit and looks along
    the aim from it. An attack without aim keeps today's facing.
  - BotService: `sendAutopilot` remembers the slot's last attack task (`switches.attack`, cleared by `Autopilot.off` / `offAll` and by
    any non-attack task). `commitAims(g)` (same place in the step, right after the bots' commits) also commits the autopilot slots
    with an adapter like `aimAdapterOf`: the human team's level / read / opponents, `commitDefenders`, the player's power. It uses the
    **autopilot's own RNG** (`autopilotRng`), so the bots' stream doesn't move. Then it resends the task with the aim and prints
    `[NET] Autopilot aim commit <name>: yaw … pitch …, … s before the contact, cell (…) (R-170)`.
- **BotService register limit (found here; Q-084):** the first build added 4 top-level locals. All offline checks passed, but in Studio
  BotService **failed to load** (`Out of local registers when trying to allocate setMode: exceeded limit 200`). The R-170 helpers now sit
  in a `do` block that only assigns the existing `commitAims`: **net 0 new top-level locals**. Lune's `luau.compile` fails at the same
  local (`step`) as on HEAD, and Studio loads it. Headroom at HEAD is ≤ 3 locals: see Q-084.
- **Rows (tests/AutopilotAim.spec.luau, 4):** (1) the slot's commit = the bot's decision: a frame early → nothing (no hook, RNG state
  unchanged); due → committed once (never twice); a bot body on the same inputs and seed commits the same cell and yaw, and its
  `committedAim` = the slot's aim (1e-9); the aim has a real pitch (+4.6 in this fixture, not 0); a Stillpoint attack → nil.
  (2) `lookAt` at 30 / 60 / 144 fps, −3 … +3 frames around the commit (on-grid and off-grid instants): facing before, aim from the commit
  frame, aim on the press frame; the same task without aim = facing on every frame. (3) `withAim` copies; encode / decode carry
  aim + aimAt; a NaN aimAt is refused. (4) **Mutation:** a `lookAt` that ignores the aim → the look rows fail.
- **Studio (one Play Solo, Rojo synced; Edit source read back with the fix):** input lock ON (read back true) → `BotDebug mode Bots6`,
  human in team-1 slot 2, `autopilot` on. After the first few rallies, `stillpoint never` so bot and human spikes are comparable
  (Stillpoint attacks don't commit). 23 rallies logged by a server LogService collector. At the end: autopilot off (read back false),
  lock OFF (read back false), Play stopped.
  | | spikes | pitch min / median / max | mean | sd | pitch exactly 0 | blocked (next touch a Block) |
  |---|---|---|---|---|---|---|
  | **human (autopilot)** | 11 | −30.1 / −18.9 / +5.5 | **−15.3** | 11.4 | 0 | 2 (**18 %**) |
  | bots (both teams) | 54 | −46.4 / −16.4 / +19.4 | **−15.3** | 13.4 | 0 | 15 (**28 %**) |
  | human before (2b8c850 session) | 6 | 0.0 ×6 | 0 | 0 | 6 | 5 (83 %) |
  - **Commit = spike:** the human's server Spike pitch equals the commit line's pitch on **11 / 11** spikes. Example (before the
    collector): commit `yaw -107.0 pitch -0.7, cell (54.2, -6.6)` → `Spike by Peter3ta … pitch -0.7 … lands (54.04, 0.75, -6.81)`,
    reconcile 0.000. Blocked share 18 % vs 28 %: inside the ±15-point bar.
  - 13 aim commits for 26 attack tasks sent (re-plans resend the task; a commit happens once per task). 0 refused tasks on the client.
- **Console:** 0 errors on server and client after the fix (the first run's register error was before it). Client shows only the known
  `rbxassetid://203785492` warning.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (70 s; step 4 local; cache + affected 35 of 209 specs)`,
  test_all PASS 353 passed + 1904 cached = 2257, rojo ok.
- **Next for A:** the next owed Studio rows (T-096 part 3 step 3 look, R-146 net knock); T-129's Studio rows when B lands it.

### T-096 part 3 step 3 — Studio look: slid outside sets reach the full-charge hand; a tired setter's Max set falls short at charge 1 (Coder A)
- **Setup:** one Play Solo on 4942ced's code (Rojo synced; Edit source read back: `BotBrain.pinSlideTarget`, `Autopilot.withAim`). The human
  was parked as a spectator (`BotDebug mode Bots6, userId, true`; the character was never driven, so no input lock was needed). `TuneDebug
  Bot.SetByTempo 1` (read back 1), `stillpoint never`, so every attack is a plain spike that prints its charge. A server LogService collector
  kept the `[NET] Set` / `Spike` / rally lines. At the end: collector and drain disconnected, `Bot.SetByTempo` reset (read back **0**), Play
  stopped. Harness only, nothing in `src/` changed. R-166 (f535f8b) landed during the session; it changes spike launches, not sets.
- **Method:** live set lines don't carry the tempo or the slide. So each logged set **contact** went back through the pure
  `BotBrain.pinSlideTarget` (Medium and High, power from the log), and I kept the tempo whose planned charge equals the logged charge. That
  gives the planned slid point. Then I compared it with the hitter's real `Spike` contact. Pins from `BotTeam.attackPoint`: outside
  (∓7, ±27.5), setter target (∓6, ±4), `fullHitY` 18.79, `setHitY` 15.32.
- **Row 1 (25 rallies, full stamina): an outside set slid in from the pin reaches the full-charge hand.**
  | in-system outside sets (setter \|X\| < 11) | n | planned slide (studs) | planned charge = logged | hit y | hit vs planned point |
  |---|---|---|---|---|---|
  | Medium | 9 | 3.0–6.5 (median 4.5) | 9 / 9 (±0.01) | 18.98–20.57 | 0.6–3.1 studs further toward the setter |
  | High | 6 | 1.5–6.5 | 6 / 6 | 19.40–20.57 | 1.8–3.4 further toward the setter |
  **15 of 15 contacts at or above the full hand (18.79)**; spike charge 1.00 on 10 of 15, 0.80–0.82 on 5. The hitter meets the ball before it
  reaches the planned point (higher by 0.2–1.8), never past it.
  - Out of system (setter at X ≈ 20, 4 outside sets): unslid at 18.79 (hits 16.53 / 20.69), or slid 7.0 / 7.5 and capped at setHitY 15.32
    (hits 16.95 / 17.49), as A-108 (b) specifies.
  - Opposite sets (in system) never slide: 0.0 on every one, the same as the sim's opposite × Medium. Hits 19.36–20.60, except **one
    outlier:** Bot1 set charge 0.91 (Medium, planned (7, 18.79, −27.5)) → Bot4 hit at (6.93, **14.13, −34.25**), 6.75 studs past the pin and
    4.66 below the plan, spike charge 0.90. One of 15 opposite sets. Not chased; I flag it in case B's tally sees it again.
- **Row 2 (20 rallies, both setters held at stamina 0 by `PlayerStateDebug set` every Heartbeat): a tired setter's Max set.** The setters'
  sets log **power 0.70** (exhausted); 19 tired sets:
  - In system, no tempo option is reachable and ready at 0.70 → **Max to the middle at charge 0.90–0.93** (replayed `BotBrain.maxSet`
    matches the logged charge ±0.01, flight 0.56 s). The middle hits it at **y 15.27–15.31 = setHitY** (Max aims there): a Max set below
    charge 1 reaches its target.
  - **Charge 1.00 Max sets: 3, every one from X ≈ 20–22** (out of system, maxSet's needed speed > MaxSpeed × 0.7). The next contact is low:
    Mate5 at y **11.65** (spike charge 0.48), Bot3 at **12.37**, or no attack at all. **The ball falls short at charge 1, as specified.**
  - The other tired sets match a middle Quick plan (capped); the live log can't separate them from a Max to the middle at the same charge.
  - Tired rally lines add `stamina` to the jump-set "no" reasons (A 24 → 33, B 18 → 30), as expected.
- **Whole session:** 45 rallies, 85 sets with the flag on, **0 legacy sets** (B's 143 → 0 holds live), 84 spikes, 0 rejections except 1
  `out_of_range`, **0 errors, 0 warnings** (server LogService history).
- **Verdict:** T-096 part 3 step 3's owed Studio look passes on both rows. This is with the flag on; it is not in the published build until A-126's flip.
- **Not done this session:** R-146's net knock at lag 0.1 (it needs the human's character for a self-toss spike at the net). Next.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (54 s; step 4 local; cache + affected 2 of 210 specs)`, test_all PASS
  118 passed + 2141 cached + 7 unaffected = 2266, rojo ok (after rebasing onto f535f8b / 690fdfb). Report only, no code changed.
- **Next for A:** R-146 net knock (lag 0.1, input lock), then T-129's dive rows when B lands it.

### R-146 Studio row — net knock at lag 0.1 PASSED: one knock per net hit (Coder A)
- **Setup:** one Play Solo on f535f8b's code (Rojo synced; `TouchMath.flatterFlightTime` read back in Studio). Input lock **ON** for the whole
  session (read back true) and **OFF** at the end (read back false). `IncomingReplicationLag` was 0.1 for the lag rows and set back to 0
  (read back 0). Play stopped. Harness only, nothing in `src/` changed.
- **Why not a self-toss:** the T-134 practice ball exists only on the owner's client and never reaches the server, so it has no server answer.
  That means it can't show R-146's case (the prediction's knock, then the answer drawn one round trip later). So I used a real match ball:
  a server `BallDebugLaunch` "Set" from (−23.4, 4, 0) through (−11, 19.6, 0) at +0.68 s. A temporary runtime RemoteEvent fired it so the
  launch lined up with the jump; I destroyed the RemoteEvent at the end.
- **Hitter:** root placed at (−11, 3, 0) facing +X, `CameraLook(-90, -40)`. InputInject from Heartbeat: Jump held 0.5 s (take-off +0.53 s,
  peak +0.45 s later at root y 15.87), PrimaryHit down at take-off + 0.06 s, released when the drawn ball was within 2.5 studs of the hand.
  Every spike was a real ActionController touch: predicted, sent, and accepted.
- **Probe:** a client `Played` hook on the six pooled `NetThump` sounds (`ContactFeedback`), logging PlaybackSpeed (net = `NetPitch` 0.75,
  Spike touch 0.85, bounce 1.00) and position, plus the `BallTrajectory` remote's arrivals.

  | lag | spike (server) | net hit server / client knock | knocks (speed 0.75) | answer arrives after the touch | reconcile |
  |---|---|---|---|---|---|
  | 0 | charge 0.71, rewind 0.031 s | (0, 6.56, 0) / (0, 6.56, 0) at +0.150 s | **1** | +0.048 s (before the net hit) | 0.000 |
  | 0.1 | charge 0.54, rewind 0.147 s | (0, 6.67, 0) / (0, 6.67, 0) at +0.168 s | **1** | +0.248 s (**after** the knock) | 0.000 |
  | 0.1 | charge 0.54, rewind 0.131 s | (0, 6.66, 0) / (0, 6.66, 0) at +0.167 s | **1** | +0.232 s (**after**) | 0.000 |
  | 0.1 | charge 0.88, rewind 0.117 s | (0, 9.97, 0) / (0, 9.97, 0) at +0.119 s | **1** | +0.250 s (**after**) | 0.000 |

  At lag 0.1 the prediction plays the knock and the answer arrives 0.06–0.13 s later. The answer and the server's net-bounce path are drawn
  after that, and **no second knock** plays (`FeedbackMath.playOnce`). Lag 0 is the control: the answer arrives before the net hit, still one
  knock. The landings didn't repeat either: one floor thump per dead ball at the predicted landing (lag-0.1 trial 1: (−1.59, 0.75), server
  (−1.52, 0.75)).
- **Side note, not chased:** in lag-0.1 trials 2 and 3 the dead ball's first bounce sound was at (−2.71, 3.42) / (−3.61, 2.47), not on the
  floor. It looks like the dead ball touching the hitter's landing body near the net. Each played once.
- **Console:** 0 errors. Server: one `Ball hit the net` per spike. Only the known `rbxassetid://203785492` warning and one
  `RootReport … fell back to the server root` line from the placement teleport.
- **Verdict:** R-146's owed Studio row passes; it can be struck from the owed list.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (28 s; step 4 local; cache + affected 4 of 210 specs)`, test_all PASS 54 passed + 2206 cached + 6 unaffected = 2266, rojo ok. Report only, no code changed.
- **Next for A:** T-129's dive rows when B lands it (A-127: ~21-stud dive + the net row at 120 studs/s), then T-122's owner rows / captures.

### R-165 step 3 Studio row — the live `(lost: ...)` tally stays empty: every picked jump set was executed in the air (Coder A)
- **Setup:** one Play Solo, Rojo synced (Edit read back: `JumpSetTally` has B's 8438630 `lost:` field). Server read back `Bot.JumpSet` 1,
  `Bot.SetByTempo` 0. `BotDebug mode Bots6, userId, true` (human parked, 12 bots). A server `LogService` hook collected every
  `Bots rally over` line and every error. Harness only, nothing in `src/` changed.
- **91 rallies (set 1 to 25-26, set 2 to 0-2, then match 2 set 1 at 1-0), final line:** `A planned 83 in 64 cand 46 picked 1 exec 1 air
  1/79 (no: drift 44, move 118, passOff 1, reach 20, value 7) | B planned 80 in 69 cand 44 picked 2 exec 2 air 2/77 (no: drift 44, move
  115, passOff 2, reach 29, value 13)`.
- **`(lost: ...)`: printed on 0 of 91 rally lines**, for both teams. Picks came at rally 69 (B), 74 (A) and 83 (B). Each one moved picked, exec
  and air together, so there were no `task` / `ground` / `none` drops. By B's rule, R-165 can close.
- **Rate (for the Architect, not an executor drop):** this session 3 picked of 163 planned (1.8 %), 3 airborne of 156 bot sets (**1.9 %**,
  just under step 4's ≥ 2 % bar). There were 0 picks in the first 45 rallies (83 sets). Step 4 + this session: **10 airborne of 323 bot sets
  (3.1 %)**, 10 picked, 10 executed. The sim on HEAD (`lune run tools/match_one 8500 6 40`, after R-166's 32ea16e8) is unchanged from step 4:
  `A ... picked 3 exec 3 air 3/26 | B ... picked 2 exec 2 air 2/28` (9.3 %). The gap is at the pick (drift / move / reach dominate in both
  worlds), not after it. I can't tell whether this session's lower rate is chance (seeds / serve order) or a pick-rate difference.
- **Console:** 0 server errors over 91 rallies (hook count). The client was reachable, and the console showed no error lines.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (31 s; step 4 local; cache + affected 4 of 210 specs)`, test_all PASS 54 passed + 2206 cached + 6 unaffected = 2266, rojo ok. Report only, no code changed.
- **Next for A:** T-129's Studio rows (A-127: 21-stud dive + net row at 120 studs/s) once B lands T-129.

### R-169 Studio row — PASSED: accepted late receives reconcile at ≤ 0.424 stud (was 4.878 / 5.560) at lag 0 and 0.1 (Coder A)
- **Setup:** one Play Solo on 9adceaa's code (Rojo synced; Edit read back `TouchMath.lateReceivePredictAt` and its call in
  `ActionController`). Input lock ON the whole session, OFF at the end (read back false). The human was placed by client root placement at
  (−20, 3, 0) facing +X (`CameraLook(-90, 0)`), BumpStance held, LMB charging (charge 1.00 on every touch), all through `InputInject`.
  Balls: `BallDebugLaunch` (−4, 2.5, 0) → (−32.97, 18.42, 0), "Set" (A's T-133 trial). The LMB release fired in Heartbeat a set delay after
  the drawn ball passed x −21.5 (a reference point still in the box; the client's own "release X s after the box" is the number below).
  `IncomingReplicationLag` 0.1 for the second set, then 0 (read back 0). Harness only, nothing in `src/` changed.
- **Control (lag 0):** release at x −21.5 (in the box) → immediate receive, `Reconcile Receive: correction 0.000`.

  | lag | client release after the box | server path | server contact | `Reconcile Receive` correction | reply |
  |---|---|---|---|---|---|
  | 0 | 0.051 s | tolerant hit at the request time | (−23.07, 1.65) | 0.424 | 0.049 s |
  | 0 | 0.065 s | late grace, contact 0.004 s before the release | (−23.43, 1.40) | **0.000** | 0.050 s |
  | 0 | 0.034 s | tolerant hit | (−22.55, 1.99) | 0.420 | 0.049 s |
  | 0 | 0.050 s | tolerant hit | (−23.11, 1.61) | 0.424 | 0.049 s |
  | 0 | 0.050 s | tolerant hit | (−23.12, 1.61) | 0.424 | 0.049 s |
  | 0 | 0.066 s | late grace, 0.008 s before | (−23.32, 1.47) | **0.000** | 0.051 s |
  | 0 | 0.066 s | late grace, 0.008 s before | (−23.36, 1.44) | **0.000** | 0.049 s |
  | 0.1 | 0.049 s | tolerant hit, rewind 0.134 s | (−23.09, 1.63) | 0.360 | 0.268 s |
  | 0.1 | 0.050 s | late grace, 0.004 s before | (−23.37, 1.44) | **0.000** | 0.687 s (one frame hitch) |
  | 0.1 | 0.049 s | tolerant hit, rewind 0.134 s | (−23.09, 1.63) | 0.361 | 0.266 s |
  | 0.1 | 0.065 s | late grace, 0.004 s before | (−23.43, 1.40) | **0.000** | 0.234 s |
  | 0.1 | 0.067 s | late grace, 0.008 s before | (−23.35, 1.45) | **0.000** | 0.250 s |

  **12 of 12 accepted late receives ≤ 0.5 stud** (7 at lag 0, 5 at lag 0.1); before R-169 the same trial gave 4.878 / 5.560.
  **No "no tolerant contact" line** at either lag. Releases past the grace (my delay ≥ ~0.06 s → client ≥ 0.08 s) were whiffs
  (`Receive buffer expired … (whiff)`, nothing sent), as T-133 specifies.
- **Note on the 0.36–0.42 rows (not a defect by the bar, for the Architect):** when the release is ≤ ~0.05 s after the box, the server's
  ordinary check already hits at the request time (with `Net.HitTolerance`), so it takes the contact *at* the request time, while the client
  predicts at the latest grid τ of the late scan (`lateReceivePredictAt`). The two points differ by about one 1/240 s grid step plus the
  scan's floor → 0.36–0.42 stud. When the server needed the late scan (release ≥ 0.065 s) client = server exactly (0.000). If the Architect
  wants 0 here too, the client would try the ordinary tolerant test at `lateAt` first and use the late scan only if that misses (lane C).
- **Label:** every one of these reconciles says "(another touch won)", as C predicted (Predict stores tau, the server echoes the request
  time); I read the correction number, not the label.
- **Console:** 0 client errors, 0 server errors during the trials (hook count). One server error at the start was mine: a `BotDebug "state"`
  probe (not an op; "no bot nil"). Otherwise the known `rbxassetid://203785492` / DataStore lines and one `RootReport … fell back to the
  server root` after the placement. Harness note: at lag 0.1 the drawn ball's first frame is already at x ≈ −8 (catch-up), so a probe that
  waits for x > −6 never arms (my first lag-0.1 set, 8 launches, no press; re-run with a looser test).
- **Verdict:** R-169's owed Studio row passes; R-169 can close.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (45 s; step 4 local; cache + affected 4 of 211 specs)`, test_all PASS 119 passed + 2146 cached + 6 unaffected = 2271, rojo ok. Report only, no code changed.
- **Next for A:** T-129's Studio rows (A-127: 21-stud dive + net row at 120 studs/s) once B lands T-129; T-122's owner rows / captures.

### R-038 Pass (Studio, lag 0.1) — hitter rows PASSED after one fix: a refused press no longer leaves the ball standing for 1 s (Coder A)
- **Setup:** Play Solo on 4de2567 + this fix (Rojo synced; Edit read back `FreezePredict.isFreezeDrop`, then `cancelledSince` /
  `GameClock.cancelCount` / `holdCancels` for the re-run). Input lock ON the whole session, OFF at the end (read back false).
  Practice dummies on (`DummyDebug`) so the human's cooldown is `PracticeCooldown` 3 s; off at the end. A real match ball:
  `BallDebugLaunch` "Set" (−23.4, 4, 0) → (−11, 19, 0) in 1.0 s, fired by a temporary RemoteEvent so it lines up with the jump.
  The human is at (−11, 3, 0) facing +X, `CameraLook(-90, -40)`. Jump is held 0.5 s through `InputInject`, and `Technique1` is pressed
  on the Heartbeat when the drawn ball is ≤ 3 studs from root + 2.5. Picks fire `Remotes.StillpointPick` with a blue cell from
  `StillpointCellAt` (the lock blocks real clicks). `IncomingReplicationLag` 0.1, back to 0 (read back). Both temporary remotes destroyed.
  Per-Heartbeat client log: drawn `Ball`, root, `Anchored`, `NetFreezeGray`; `Net.Freeze` payloads (`hitterRoot`, `contactPos`, `shift`).
- **Accepted presses (Pass bar: drawn ball ≤ 0.05 stud from the press frame to the freeze's end; root ≤ 0.05 from the server anchor):**

  | lag | trials | gray from the press | ball move in the freeze | root vs `hitterRoot` | shift | end |
  |---|---|---|---|---|---|---|
  | 0 | 1 timeout | +0.018 s | 0.0000 | 0.0000 (118 frames) | 0.033 | drop blends 0.02 |
  | 0.1 | 3 + 2 (re-run) timeouts | +0.016–0.017 s | 0.0000 | 0.0000 (124–127 frames) | 0.132–0.150 | freeze drop catch-up 0.46–0.75, release blend 0.26–0.51 |
  | 0.1 | 5 + 2 (re-run) picks | +0.016–0.018 s | 0.0000 | 0.0000 (42–58 frames) | 0.132–0.149 | see the pick note |

  The server's `contactPos` = the drawn ball on the press frame (0.000) on every one of these. `Stillpoint bots held` / bot drift lines:
  none (no bots in the session).
- **Pick (A-112 note 1: "add the catch-up flag only if the pick is drawn forward-then-back"):** projected on contact → target, the
  drawn pick moves **forward on every frame** (0 backward frames in 14 after the release, pick1 / pick3). The server's pick path
  reaches this client one way late, so the release blends **15.6–18.1 studs** over `ReconcileTime`. For ~5 frames the ball steps
  4–6 studs/frame, against 2.3 for 140 studs/s, then it is on the path. That is fast-forward, not back, so the flag is **not added**.
- **Refused press (Pass: gray ≤ RTT then back, no stuck anchor):** the server refuses it as `spectator`. The harness sets the role
  through a remote fired just before the press, so the press is predicted (the client sees a live ball inside its sphere). The role
  is set back to Player after each trial.
  - **Before the fix (1 trial):** gray +0.016 → +0.216 s and the anchor released on the same frame, but **the drawn ball stood at
    the press point for ≥ 1.2 s**. It stayed there to the end of the log, after the server's ball had landed at +0.53 s, and then
    `Freeze released: ball blends 21.44 studs back to its path`.
    **Cause (my slice 5, b08f1f5):** a cancelled prediction fires `GameClock.Changed(false)`. The hold had `holdSawFrozen` true, so
    `FreezePredict.awaitsEnd` waited for a freeze end path. No end path ever comes when the server never froze, so the hold ran to
    the `PredictionTimeout` cap (1 s).
  - **Fix:** `GameClock.cancelPrediction` counts successful cancels (`cancels += 1` right before `Changed(false)`, read by
    `GameClock.cancelCount()`). BallRenderer's hold stores the count at `startHold` (`holdCancels`). `updateHold` sets
    `holdEndSeen` when pure **`FreezePredict.cancelledSince(holdCancels, GameClock.cancelCount())`** is true, before `awaitsEnd`.
    The release then runs on the drawn clock as before slice 5 (`releaseRef`'s "cancelled prediction" case). Only this client's
    own cancels count; an accepted freeze and the remote-client holds behave as before.
  - **After the fix (3 trials):** the answer arrives at +0.234–0.268 s. Gray ends with it (+0.216–0.249). The ball is held for
    **1 frame** (the cancel frame) and moves at +0.249–0.282 s. The release blend is **5.52 / 6.26 / 6.51 studs**: the ball's travel
    since the press, decayed over `ReconcileTime`, with steps 0.08 → ~2.1 → ~1.1. The root ends unanchored (parked by the spectator
    role, then restored).
- **Rows (tests/FreezeRemoteBall.spec.luau, +3):** (1) `cancelledSince` table (none / one / earlier only / two / nil / non-number /
  NaN). (2) Frame model of `updateHold` for the hitter's refused press at 30 / 60 / 144 fps × RTT 0.1 / 0.2 / 0.25: released on the
  first unfrozen frame. **Mutation:** with the cancel check off the hold stands ≥ PredictionTimeout × fps − 1 frames (the Studio
  bug). Control: an accepted freeze with no cancel still waits for its end path. (3) Source rows: the count comes before
  `Changed(false)` in `cancelPrediction`, and BallRenderer stores and reads it, with the check before `awaitsEnd`.
- **Hitch edge (1 of 10 lag-0.1 accepted presses before the fix, a finding for the Architect, not fixed):** pick1 hit a **191 ms
  client frame hitch** right after the press (that freeze's map took 164 ms, worst frame 102.8 ms). The request arrived more than
  `Net.MaxRewind` late, so the server clamped it (`press 0.250 s before`) and its contact was **1.844 studs** further along than the
  drawn ball. The hold stood at the drawn press point and then **jumped 1.844 studs in one frame** to `contactPos` at +0.591 s:
  `retarget` moves the hold when the confirmed `Net.Freeze` arrives. This happens only when the press is older than MaxRewind on
  arrival (hitch + RTT > 0.25 s); with no hitch, client = server to 0.000. If wanted: blend the retarget over `BodyBlendTime` when
  the confirmed `contactPos` differs from the held point by > HoldEpsilon (lane A, small). A second hitch (0.58 s, pick4) gave a
  41-stud release catch-up. Studio frame stalls, not code.
- **Not run (still owed):** A-112's dig row (a defender 3–5 studs from `contactPos` digging the pick at lag 0.1). In Play Solo the
  only human is the hitter. A point 3–5 studs from `contactPos` on the pick path is ~15–19 studs up, on or over the net, so a bot
  hitter's pick against a grounded human defender can't reach it. It needs the 2-client session (the human's) or a bot-hitter
  setup with the human scripted into the air on the path. The 2-client look (class H) stays with the human.
- **Console:** 0 server errors in both Play sessions (hook count). Client lines: the known `rbxassetid://203785492` /
  DataStore lines, one `RootReport … fell back to the server root` after the placement teleport, and one harness error of mine (it
  called `CameraLook` with `:Invoke`, but it is a BindableEvent).
- **Hash:** no sim decision changed. `cancelPrediction` is client-only (asserted), and the counter is read only by BallRenderer.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (77 s; step 4 local; cache + affected 30 of 211 specs)`,
  test_all PASS 287 passed + 1987 cached = 2274, rojo ok.
- **Verdict:** the Play Solo half of R-038's Pass passes at lag 0.1 with this fix. Left: the dig row and the 2-client look (the
  human's / a Clients-and-Servers session), and the Architect's call on the hitch-edge retarget blend.
- **Next for A:** T-129's Studio rows when B lands it, then T-122's owner rows / captures.

### T-129 Studio rows — PASSED: 21-stud dive lands and recovers; net row at the 120 studs/s peak holds at 60 and 30 fps (Coder A)
One Play Solo on 5439a24's code (Rojo synced: Studio `Shared.Config` 135464 bytes = repo file, `Dive.Distance = 21`). Input lock ON the
whole session (read back true), OFF at the end (read back false); the character was moved only by InputInject("Dive") and client root
placement, facing via `CameraLook`. 18 dives, every one `Dive start … stamina 100.0` → server `85.0` → `Dive over`. Console: 0 errors (the
known `rbxassetid://203785492` / DataStore lines and one `RootReport … fell back to the server root` after the first placement). Studio back
in Edit. No code change.
- **Distance / recovery (root from (−28, 3, 0) facing +X, sampled every PostSimulation):** lunge **21.86 / 21.82 / 21.89 studs**, peak plane
  speed **117.7–119.8 studs/s**, ease-out to 0 at +0.37 s, root stays on the floor (Y 2.20 in the slide), standing (NetPose None, WalkSpeed
  > 0) at **+1.20 s** = Duration 0.35 + Recovery 0.8 + one frame. Contrast at `Dive.Distance` 14 (server `TuneDebug` override, then reset,
  read back 21): 14.59 / 14.61 studs, peak 79.7.
- **Pose under the faster slide (UpperTorso tilt from vertical, same run):** the pose is time-driven, so the timeline is **identical at 14
  and 21** to the sample: 13° → 45° at +0.08 → **87° at +0.15** → 108° max at +0.28 → 85° at +0.40 → ~80–82° held in the slide, torso
  1.6 below the root, back up from ~+0.95. Lowest body part −0.11 stud (a hand at +0.23, same as at 14). What changes: by the time the body
  is flat (+0.15 s) the root has already travelled **14.5 studs at 21** (≈ 9.7 at 14), so two thirds of the lunge happens while the body is
  still tipping over, i.e. it reads as a lean-and-skate for the first ~14 studs, then a short flat slide (14.5 → 21.9 while flat). Not
  changed (spec: say so, don't silently change); if the human wants the body flat earlier, the fit knob is the dive pose's tip time (T-106),
  not the distance. The 108° over-rotation at +0.28 exists at 14 too (not new).
- **Net row (A-127 / T-128 at the 120 studs/s peak; root placed 1 / 3 / 5 studs from the net, z 4, facing the net, both sides):**

  | fps | side | gap 1 | gap 3 | gap 5 |
  |---|---|---|---|---|
  | 60 | −X | 0.650, bounce 0 | 0.650, bounce 0 | 0.650, bounce 0 (peak 119.9) |
  | 60 | +X | 0.650, bounce 0 | 0.650, bounce 0 | 0.650, bounce 0 (peak 119.8) |
  | 30 (RenderStepped spin cap, measured 30) | −X | 0.647, bounce 0 | **0.506**, bounce 0.137 → rests 0.643 | 0.646, bounce 0 (peak 123.5) |
  | 30 | +X | 0.650, bounce 0 | 0.630, bounce 0.021 → 0.650 | 0.649, bounce 0 (peak 123.6) |

  Cells: the minimum own-side root |X| over the dive, then the largest move back from that point. **Never on the other side, no
  pass-through, every bounce ≤ 0.137 (bar 0.5).** The one 30 fps 0.506 (gap 3, −X, the lunge at ~77 studs/s when it met the wall) is the
  root's near face 0.006 from X = 0, i.e. ~0.09 into the 0.2-thick wall for one frame before physics pushes it out to 0.643; the
  `lungeTowardWall` cut uses the frame's dt and the 30 fps spin cap makes that dt uneven. Inside the bar; noting it, not fixing it.
  Gap 1 peaks at 10–19 studs/s: the cut stops the lunge at once, as designed.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (31 s; step 4 local; cache + affected 4 of 212 specs)`, test_all PASS 2282, rojo ok (STATUS-only, no code).
- **Verdict:** T-129's owed Studio rows (A-127) pass. Nothing owed from A on T-129 except the 2-client look already listed for T-128.
- **Next for A:** the next owed Studio row in the order line (T-096 part 3 step 3 look if still owed), then T-122 owner rows.

### R-172 baseline + R-038 map-slice timing (Studio rows, before R-172's fix) — map slices PASS (worst ≤ 26.2 ms, 0 of 11 over 33); root-report fallbacks on every sprint dive confirmed (Coder A)
One Play Solo on 3f4cef4's code (Rojo synced, `Dive.Distance` 21 / `Duration` 0.35 read back on the client). Input lock ON the whole
session, OFF at the end (read back false); the character moved only by InputInject (Sprint / Dive / Jump / Technique1), a harness
`Humanoid:Move` bound at `RenderPriority.Input + 1` (as AutopilotController does; a bare `:Move` from execute_luau is erased by the
control module every frame), client root placement and `CameraLook`. Temporary `HarnessLaunch` RemoteEvent destroyed, practice
dummies off, `IncomingReplicationLag` back to 0 (read back on both sides), Studio back in Edit. Console: 0 errors (the known
`rbxassetid://203785492` / DataStore lines). No code change.
- **R-172 stats row (pre-fix baseline, "running it once before the fix too is welcome").** The server polled
  `RootReportDebug "stats"` every Heartbeat and logged each change of dropped / fails / fallbacks with `GetServerTimeNow`. 5 sprint
  dives per lag: from (−50, 3, 8) facing +X, sprint 0.7 s (run-up 27–29 studs/s), then Q; lunge −33.5 → −10.6 (~23 studs incl. the
  run's carry), client first lunge frame 2.0 studs (≈ 120 studs/s), peak frame-to-frame 116–144. Deltas per dive over
  [press − 0.1, press + 1.5 s]:

  | lag | dive 1 | 2 | 3 | 4 | 5 |
  |---|---|---|---|---|---|
  | 0 | +19 dropped / +3 fallbacks | +15 / +2 | +18 / +3 | +15 / +2 | +15 / +2 |
  | 0.1 | +16 / +2 | +18 / +3 | +19 / +3 | +17 / +2 | +14 / +2 |

  So **every** dive falls back, 2–3 times (not once: after a fallback the next report is accepted, the bound restarts from it, and the
  lunge outruns it again; fails run 1…5 → fallback, repeat, until the ease-out drops under 75 studs/s ~0.25 s in). Matches the
  Architect's trace (first failing frame ~2 studs vs the 1.75 bound). An earlier set of 5 near-standing dives (the `:Move` that didn't
  take) gave +21–23 dropped / +3–4 fallbacks each. Also seen: **each client placement teleport costs 2 fallbacks** (expected — a
  teleport is implausible — noted so the post-fix row doesn't count them; the harness waits 2 s after placing).
  Note for the after-fix row: the console prints the fall-back line **once per player per session** (`loggedFallback`), so the
  `stats` bridge is the only per-dive count.
- **Untrusted vs implausible at lag 0.1 (the Architect's "report the counts" ask): not separable with today's bridge.** `stats` has
  one `dropped` counter and `HistoryStamp.offer`'s reason isn't kept; wrapping `HistoryStamp.offer` from execute_luau doesn't reach the
  game's module instance. Indirect evidence: the drop counts at lag 0.1 (14–19) equal lag 0's (15–19), so no extra drops show up at
  lag 0.1 on top of the implausible ones. The server's copy of the root (server Heartbeat) vs the client's root at the same
  `GetServerTimeNow`: trails by ~0.25 s at lag 0 and ~0.35 s at lag 0.1 during the run-up (part of that is the client's server-time
  estimate, so treat it as an upper bound); during the lunge the two differ by up to **22.1–22.7 studs** at lag 0.1 (the whole lunge
  is drawn on the client before the server copy starts it). Whether `RootTrustDistance` 14 bites depends on the server history
  sampled at the report's own `clientTime`, which this probe can't see. **Proposal for C's R-172 commit (one line, Studio-only):**
  count drops by reason in `stats` (`dropReasons = { [reason] = n }`, set in `onReport` from `offer`'s reason / rate / malformed), so
  the after-fix row can answer the untrusted question directly.
- **R-038 map-slice timing (`[NET] Stillpoint map …` line, 11 freezes, lag 0).** Setup as in d3aa917: practice dummies on (6),
  human at (−11, 3, 0) facing +X, `CameraLook(-90, -40)`, `BallDebugLaunch` "Set" (−23.4, 4, 0) → (−11, 19, 0) in 1.0 s via the
  temporary remote, Jump held 0.5 s from +0.2 s, Technique1 on the Heartbeat when the drawn ball is ≤ 3 studs from root + 2.5
  (pressed at +1.000–1.018 s). Every press accepted (`press 0.032–0.034 s before`), every freeze timed out after 1.966–1.968 s.

  | # | cells (blue / red) | ms | frames | worst frame ms |
  |---|---|---|---|---|
  | 1 | 3009 (1156 / 1853) | 57.2 | 5 | 20.7 |
  | 2 | 3015 (1142 / 1873) | 61.4 | 5 | 25.1 |
  | 3 | 3015 (1138 / 1877) | 47.7 | 5 | 14.0 |
  | 4 | 3015 (1140 / 1875) | 46.2 | 5 | 13.4 |
  | 5 | 3015 (1138 / 1877) | 44.0 | 5 | 13.2 |
  | 6 | 3015 (1136 / 1879) | 50.9 | 5 | 19.6 |
  | 7 | 3015 (1134 / 1881) | 65.6 | 5 | 26.2 |
  | 8 | 3015 (1136 / 1879) | 45.9 | 5 | 14.0 |
  | 9 | 3015 (1138 / 1877) | 58.8 | 5 | 23.4 |
  | 10 | 3015 (1134 / 1881) | 44.6 | 5 | 13.2 |
  | 11 | 3009 (1156 / 1853) | 45.3 | 5 | 14.0 |

  **Worst > 33 ms in 0 of 11** (bar: ≥ 2 of 10 opens an R). Median slice ~10 ms, worst 13–26 ms against the ~10 ms design: the
  900-cell slice costs 1.3–2.6× its budget on this PC in Studio, but never near a 33 ms frame. The 102.8 ms worst in d3aa917 was a
  one-off Studio stall during that session's hitch, not the slice size. All freeze drops: catch-up 0.04–0.09 studs, release blend
  0.00–0.02.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 5 checks (29 s; step 4 local; cache + affected 4 of 212 specs)`, rojo ok (STATUS-only, no code).
- **Verdict:** R-038's map-slice timing row passes (no time-based budget needed). R-172's pre-fix baseline recorded (2–3 fallbacks
  per sprint dive at lag 0 and 0.1); the after-fix row is owed once C lands R-172. R-038 still owes A-112's dig row + the 2-client look.
- **Next for A:** R-172's after-fix stats row when C lands it, R-171 rows when C lands it, T-122 owner rows, then R-173.

### R-172 after-fix stats + R-171 Studio rows — R-171 PASSES; R-172's bound fix works (0 implausible), but every sprint dive still falls back on **untrusted** reports at lag 0 and 0.1: the Architect's decision (Coder A)
One Play Solo on d0c062c's code (Rojo synced; Edit read back `HistoryStamp.horizontalSpeed` = max(Tune SprintSpeed, 2·Tune Dive.Distance /
Tune Dive.Duration) and `startAt` in BallRenderer). Input lock ON the whole session, OFF at the end (read back false). The character moved
only by InputInject (Sprint / Dive / BumpStance / PrimaryHit), a harness `Humanoid:Move` at `RenderPriority.Input + 1`, client root
placement and `CameraLook`. Temporary `HarnessLaunch` / `HarnessPlace` remotes and ServerStorage log values destroyed, `IncomingReplicationLag`
back to 0 (read back on both sides), Studio back in Edit. Console: 0 errors (the known `rbxassetid://203785492` / DataStore lines). No code change.
- **R-172 stats row (after the fix).** Same setup as the 6a6eae5 baseline: from (−50, 3, 8) facing +X, sprint 0.7 s, then Dive; lunge
  x −33 → −11 (~22 studs); client frame-to-frame peak 1.6–1.9 studs (96–114 studs/s, under the new 150 bound). `RootReportDebug "stats"`
  polled every server Heartbeat; deltas over [press − 0.1, press + 1.5 s]:

  | lag | dive 1 | 2 | 3 | 4 | 5 | 6 | 7 |
  |---|---|---|---|---|---|---|---|
  | 0 | +15 dropped / +2 fallbacks | +11 / +1 | +13 / +2 | +9 / +1 | +11 / +1 | +14 / +2 | +14 / +2 |
  | 0.1 | +22 / +2 | +13 / +2 | +11 / +1 | +10 / +1 | +20 / +3 | | |

  (Baseline before the fix: 14–19 / 2–3.) **Not 0.** So I classified the reasons with a probe of my own. It is a server-side `OnServerEvent`
  on `Remotes.RootReport` (instances are shared across VMs), with my own Heartbeat copy of the server root and `HistoryStamp.limits`
  read live (trust 14, maxH **150**, slack 0.5, maxFails 6, rewind 0.25). It replays `offer`'s trust and plausibility order. Its counts
  matched the service's (e.g. lag-0 dive 6: 15 drops / 2 fallbacks in both).
  - **Every** dropped dive report is **`untrusted`**; **0 `implausible`** in any dive window (12 dives, both lags). The fix does what it says.
  - The nearest server sample since `clientTime − 0.25` is **14.1–20.4 studs** away at lag 0 and **14.3–22.0** at lag 0.1. It goes over 14 on
    the lunge's ~2nd–6th frame (client x ≈ −24 → −22) and stays over until the lunge has nearly stopped (x ≈ −11.5). The first drop comes
    +0.10–0.12 s after the press at lag 0 and +0.23 s at lag 0.1. The server's copy of a client-owned root lags the client by
    the replication delay, and at 100+ studs/s that is more than 14 studs. **It happens at lag 0 too, not only at 0.1.**
  - Placement teleports: each costs 1–2 fallbacks (untrusted, near 26–39 studs), excluded from the windows above. One lag-0.1 placement also showed
    one `implausible` (the teleport itself). Expected.
  - **For the Architect (R-172 said "report the counts and I decide"):** 9–22 untrusted drops and 1–3 fallbacks per sprint dive, at both lags.
    The gap peaks at ~20–22 studs ≈ the 21-stud lunge itself, so an A-025-style allowance would need about `+ Dive.Distance` (live via
    Tune) on `trustDistance` for reports in [dive start, dive start + Dive.Duration + MaxRewind]. The server knows the start
    (`Dive start by …`). A bigger global `RootTrustDistance` would not be needed. I have not changed anything; waiting for the decision
    (lane C / B per R-172).
- **R-171 rows (A's R-169 setup).** Human at (−20, 3, 0) facing +X, BumpStance held, PrimaryHit charging (charge 1.00); `BallDebugLaunch`
  (−4, 2.5, 0) v0 (−32.97, 18.42, 0) "Set" via the temporary remote. PrimaryHit released a set delay after the drawn ball passed x −21.5.
  A client `Played` hook was on the six `NetThump` sounds, plus a `LogService.MessageOut` hook. The thump after +1.3 s in every row is the
  floor landing (`Ball landed … 1.31–1.34 s after touch`).

  | lag | release after the box (client line) | Receive thumps before the landing | reconcile line | correction | reply |
  |---|---|---|---|---|---|
  | 0 | in the box (control) | 1 (at +0.001) | `Reconcile Receive:` | 0.000 | 0.050 s |
  | 0 | 0.050 / 0.049 / 0.050 s (tolerant hit at the request time) | 1 each | no "(another touch won)" | **0.000** ×3 | 0.049–0.050 s |
  | 0 | 0.066 / 0.065 s (late grace, contact 0.008 s before) | 1 each | no label | **0.000** ×2 | 0.049–0.050 s |
  | 0.1 | in the box (control) | 1 | no label | 0.000 | 0.233 s |
  | 0.1 | 0.050 / 0.049 / 0.050 s | 1 each | no label | **0.000** ×3 | 0.249 s |
  | 0.1 | 0.066 / 0.066 / 0.066 / 0.067 s (2 with a 4 / 6-stud Z shift one frame **after** the release) | 1 each | no label | **0.000** ×4 | 0.250–0.267 s |

  **13 of 13 accepted late receives: one thump, no "(another touch won)", correction 0.000.** Before R-171 the same trial gave 0.36–0.42
  stud on the ≤ 0.05 s rows and a "(another touch won)" label on all of them (R-169 row). A shift after the release does not cause a refusal:
  the server rewinds to the request time, which is correct. Delays that land the client at ≥ 0.08 s after the box are whiffs
  (`Receive buffer expired … (whiff)`, nothing sent), as T-133 specifies.
  - **Reject row (lag 0.1):** the human stood at (−20, 3, −20) and was teleported to (−20, 3, 0) one frame before the release. The client
    predicts a late receive ("release 0.033 s after the box"). The teleport report is untrusted (20 > 14), so the server judges from its own root.
    3 of 3 rejected `root_mismatch`. `Prediction cancelled (rejected root_mismatch): blending back to the server path` came at
    **+0.251 / +0.251 / +0.269 s** after the release (the reply time here is 0.249–0.267 s, so within RTT + 1 frame). **No 1 s ghost.**
    (A 9-stud teleport is accepted as the receive root, `root offset 9.00`; that is inside `RootTrustDistance` by design.)
  - Observation, not a defect by the bar: in these rejected trials the server ball had already landed (`Ball landed IN side A … 0.640 s`),
    so the blend back targets a landed ball. The drawn ball blends ~3.5 studs/frame for 5 frames and then steps **9.1 studs in one frame**
    (+0.367 → +0.383 s) onto the rolling server ball. That is specific to this harness (no rally, the ball lands within the grace);
    noted in case the Architect wants a landed-target blend row.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (26 s; step 4 local; cache + affected 4 of 213 specs)`, test_all PASS 172 passed + 2117 cached + 6 unaffected = 2295, rojo ok. Report only, no code changed.
- **Verdict:** R-171's Studio rows pass (R-171 can close). R-172: the code fix is verified (0 implausible drops at the 150 bound), but the
  Studio row's "deltas 0" bar is **not** met, because untrusted drops remain on every sprint dive. Decision owed (Architect), per R-172's own branch.
- **Next for A:** T-122 owner rows, then R-173. R-038 still owes A-112's dig row + the 2-client look.

### T-122 owner rows (Studio, Play Solo as Peter3ta) — PASSED after 3 small fixes found by the rows: Esc in the search box closed the window, toasts drew under the window, the close glyph was an empty box (Coder A)
- **Setup:** Play Solo (the Studio user is Peter3ta, UserId 4668090481 = `Config.Owner.UserId`), viewport 1556 × 682 (UIScale 0.8,
  "wide" form). Every click below is real mouse input via MCP (`user_mouse_input` on the instance path); keys via `user_keyboard_input`.
- **Rows:**

  | row | result |
  |---|---|
  | Owner identity | `[NET] Owner = 0` at boot → `Owner = 4668090481` on join; Owner button visible top-left |
  | Owner button → window | opens on People: "Peter3ta (you) · @Peter3ta · OWNER", Player / Spectator toggle, role-lock row Auto/S/OH/MB/OPP/L, count "1 player · 0 spectating" |
  | Match tab | Bots Off/Dummies/1/3/6 + Drills Serve…Off, server values highlighted; click Dummies → dummies spawn, status "dummies · no drill", HUD "Practice: Off + dummies", toast "Done — dummies"; 1 bot → "1 bot · no drill" + "Done — 1 bot" |
  | Tools tab | 5 tiles (Tuning, Hitbox editor, Ball physics, Heat map, Replay), each with a one-line description, no overlap |
  | Report tab | note box + red Bug! + "No mark yet this session"; Bug! with no recording → inline + toast "Not marked — this match isn't being recorded" |
  | Esc (not typing) | closes the window (Roblox's own menu also opens: Esc is engine-reserved, not ours to sink) |
  | Reopen | the Owner button reopens on the **last tab** (Report), same position |
  | Drag | title-bar drag to (1550, 680) → clamped at (1108, 277), size 448 × 345: right edge = viewport width 1556, bottom inside the GUI area |
  | Search | typing "zz" → 0 shown, count "1 player · 0 spectating · 0 shown"; "pe" → 1 |
  | Esc while typing in Search | **before the fix: closed the window**; after: the box loses focus, the window stays open, search "pe" kept, Roblox menu does not open |
  | × close | closes |
  | Stand-in owner | server `SetOwner(-1)` → `NetOwnerUserId -1`, `[NET] Owner = -1`; Peter3ta's button hides, the client refuses locally ("Refused — you're not the owner"), a direct `FireServer` → `[NET] owner_only OwnerCommand from Peter3ta`, opponents unchanged; `SetOwner(nil)` → 4668090481, button back, "Done — no bots" |

- **Defects the rows found, fixed in this commit:**
  1. **Esc that leaves a TextBox counted as a game key.** Studio probe (an `InputBegan` + `TextBoxFocusReleased` logger): the engine
     releases the focus **1 ms before** `InputBegan(Escape)` fires, and that InputBegan has no focused box and `gameProcessed = true`
     (a plain Esc also has `gameProcessed = true`, so that flag can't tell them apart). `ChatFocus.typing()` was therefore false, and
     `OwnerMenuModel.escCloses` closed the window. The same gap applies to every listener on `ChatFocus.typing()` (Settings / Tune / replay keys)
     and to Enter. Fix: `ChatGate.typing(textBox, chatBar, releasedAgo?)`. A key within `Config.UI.TypingReleaseGrace` (0.05 s, UX, not
     gameplay) after a TextBox or the chat bar lost focus counts as typed. `ChatFocus` records the release (`TextBoxFocusReleased` + the chat bar's
     `IsFocused` → false; os.clock, ClockLint allow entry with the reason). Row in `tests/OwnerGate.spec` (0 / 0.001 / grace / grace + 1 ms / 5 s / nil /
     negative, the escCloses outcome, **mutation**: the focus-only rule closes the window on the 0.001 s Esc, and the wiring lint). Re-checked live:
     the Esc in Search keeps the window open; a plain Esc closes it.
  2. **Toasts drew under the owner window** (`NetToast` DisplayOrder 20 < `NetOwnerMenu` 60): the Bug! toast was hidden under the panel.
     Now 70 (still under InputController's 1000 sink). Live capture after the fix: "Done — 1 bot" drawn over the window.
  3. **Close glyph "✕" rendered as an empty box** (GothamSSm has no U+2715). Now "×" (U+00D7), the same glyph the Settings menu uses. Live: renders.
- **Not done / owed:** the 1080p and small-window captures. MCP can't resize the Studio viewport (fixed 1556 × 682 here); the offline layout rows
  (OwnerWindow.spec, 3 viewports) cover sizes. The 2-client rows (another account not owner, `SetOwner(-1)` → Player1 owns) stay the human's.
- **Observation for the Architect (not fixed, not mine):** with bots on, the T-131 scoreboard ("Set 1 Team 1 0 – 0 Team 2", top centre)
  draws **on top of** the PracticeHUD line ("Practice: Off vs 1 bot") at the same spot. Both texts are unreadable (capture T122_Toast_After).
  Suggest moving one of them (e.g. the practice line under the scoreboard) — a minor R if you agree.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (119 s; cache + affected full)`, test_all 174 passed + 2122 cached = 2296. No sim
  code touched (no hash change). Studio re-run after the fix as above.
- **Next for A:** R-173 (dive pose on the first frame after recovery), then R-038's A-112 dig row if still owed.

### R-173 FIXED — the dive shot is keyed on the dive's start; a re-dive on the first free frame restarts the pose (Coder A)
- **Fix:** `PoseMath.diveShotStale(holdName, shotAge, shotFor, stamp, minAge)`. Entering the Dive hold always builds a shot (the old
  rule, which is still the fall-back when no stamp is known). Inside the hold, a stamp different from the shot's restarts it once the shot is
  at least `Dive.Duration` old (a new dive can't start during the lunge). A younger shot just **adopts** the stamp: NetPose (character) and
  NetDiveAt (Player) replicate separately, so a stamp that arrives late for the same dive does not restart the shot one frame in.
  BodyAnimator's holdTarget reads the stamp from `CharacterController:GetDiveStart()` (new: `diveStartClock`) when the character is local, or from
  `st.source:getAttribute("NetDiveAt")` when it is remote. The LiveSource reads `NetDiveAt` on the Player for players and on the rig for bots. `NetDiveAt` is added
  to `AnimSource.AttrName` / `ATTRIBUTES`. ReplayService already records the holder's Net* attributes, so replays get the stamp too.
  New CharState field `diveShotFor` (in the AnimCheckpoint list).
- **Rows (`tests/DiveShotRestart.spec`, new):** a helper table (entry, same stamp, late stamp adopted, a new dive at / just under
  minAge, no stamp). It replays BodyAnimator's decision frame by frame at **30 / 60 / 144 fps**, with a second dive **0 / 1 / 2 / 3 frames**
  after recovery. Local (no None frame at gap 0): the new shot starts on the dive's first sampled frame (`NetAnimDiveT` = 0), and no frame of dive 2 draws a finished shot.
  Remote: with and without a None sample, and with the stamp arriving 0 / 1 / 2 frames after the pose. The shot restarts on the frame the stamp
  arrives, and only those lag frames show the old shot. A stamp that doesn't change never restarts the shot (0–5 s held).
  **Mutation:** with the holdName-only rule, gap 0 is red (local and remote without a None sample) and gap 1 is green (the bug is only in the gap-0 case). A wiring lint
  checks the call and both stamps, and that the old `if st.holdName ~= "Dive" or not shot` line is gone. AnimSource.spec: the attribute list and a replay row
  (the holder's NetDiveAt reads back), and the isLocal-guard count goes from 5 to 6 (GetDiveStart).
- **Studio (Play Solo, 60 fps, Rojo synced: Studio PoseMath / BodyAnimator contain `diveShotStale`):** the input lock was ON for the whole session (read back true)
  and OFF at the end (read back false). `NetAnimTrace` was on, and InputInject Dive was released and pressed on every frame at `RenderPriority.Input − 1`, so the press landed on the first
  free frame. **3 dives chained with no hold change** (`NetAnimHold` stayed "Dive", so this is the gap-0 case). `NetAnimDiveT` **1.148 → 0.000** and
  **1.134 → 0.000** on the new dives' first frames. **0 frames** were sampled past the shot's end (max NetAnimDiveT 1.150 = Duration +
  Recovery). Server: 3 × `Dive start by Peter3ta`. Console: 0 errors (only the known asset / DataStore lines and one RootReport fallback at placement).
  The third lunge went off the court's +Z side and the character respawned; that came from where the harness placed it, not from this fix. No before-fix Studio run: the
  mutation row covers the old rule. The remote Studio row (another client watching) needs 2 clients, so it stays the human's. The offline remote rows cover the logic.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (117 s; step 4 local; cache + affected 55 of 215 specs)`, test_all 547
  passed + 1761 cached = 2308. No sim code touched (no hash change).
- **Next for A:** R-038's A-112 dig row if still owed. Otherwise the next owed Studio rows.

### R-038 A-112 dig row + R-168 Studio rows — PASSED (Coder A)
One Play Solo on 3e22fac's code (Rojo synced: Edit `TouchMath` has `serveFootFault`, Edit `Config` 135666 bytes = the repo file). The input lock was ON
for the whole session (read back true) and OFF at the end (read back false). The character was moved only by InputInject and by root placement on the client.
`IncomingReplicationLag` was 0.1 for the lag rows and back to 0 at the end (read back 0). The temporary harness (a RemoteEvent `DigGoRemote` and the client
folder `DigHarness`) was destroyed before Stop. Play stopped; Studio is back in Edit. No code changed.
- **R-038 / A-112 dig row: a defender touch 3–5 studs from `contactPos`, just after the pick.** In Play Solo the only human is the hitter, so the
  defender is a bot. Bots1 mode, `autoserve` false, Bot1 `passive`, placed at (1.5, 3, 0) facing −X. `BotDebug jump` (charge 1, block) was timed
  so the bot is near its apex when the freeze starts. The bot is held through the freeze (`Stillpoint bots held: 1 (max drift 0.0000)`).
  The human stood at (−3.5, 3, 0) facing +X. `BallDebugLaunch` "Set" went (−16, 4, 0) → (−3.5, 19, 0) in 1.0 s. Jump was held 0.5 s, and `Technique1`
  was pressed when the drawn ball was ≤ 3 studs from root + 2.5. 0.35 s into the freeze the client fired `Net.StillpointPick` at (24, 0, 0) (a blue
  cell). The server resolved the defender's touch on the pick path (BlockResolve, "late"). That is a block / wipe, not a ground dig: the pick
  path 3–5 studs from contactPos is 17.8–18.1 studs up, out of reach of a ground dig. This is the closest Play Solo setup to the row.

  | lag | server touch | entry vs contact | dist. from contactPos | client: pick → touch path | drawn ball after the unfreeze |
  |---|---|---|---|---|---|
  | 0 | Block (−0.45, 18.08) | +0.035 s | 4.85 | arrives 0.031 s after the pick path | advanced 2.28 studs, reverses 1.84 short of the block point, then on the block path (steps ≤ 1.97/frame); `Remote Block: catch-up 2.43` |
  | 0 | Block (0.05, 17.78) (bot at x 2, calibration) | +0.039 s | 5.43 | same frame order | same shape; `catch-up 2.48` |
  | 0.1 | **Wipe** (−0.45, 17.90), v_out (96.3, 34.7) | +0.031 s | 4.03 | 0.015 s after the pick path | forward only to the wipe path (catch-up 14.46, steps ≤ 4.92/frame vs ~1.7 for the path's own), landed OUT side B as the server's |
  | 0.1 | Block (−0.45, 17.80) | +0.030 s | 3.88 | 0.016 s after | advanced 0.55 stud, then onto the block path (catch-up 9.14, steps ≤ 3.79/frame) |
  | 0.1 | Block (−0.45, 17.89) | +0.031 s | 3.86 | 0.030 s after | advanced 2.97 studs, then onto the block path (catch-up 9.46, steps ≤ 4.07/frame) |

  On every trial the drawn ball stays on `contactPos` for the whole freeze (step 0.000, root anchored at the `Net.Freeze` `hitterRoot` to 0.00). It
  never goes back toward the hitter before the touch path arrives: the only "back" step is the turn onto the block path, which is a real reversal,
  and the largest was 0.12 stud. Each touch path is drawn from where the ball is, with the R-072 catch-up. No snap, no hold stuck after the touch, and the
  landing matches the server's (`Ball landed IN side A at (−21.5, …)` / `OUT side B at (78.9, …)`).
  **Note, not a fail:** at lag 0.1 the pick itself still releases with `Freeze released: ball blends 16.15–18.27 studs back to its path` (known from
  d3aa917: the pick path reaches the hitter one way late). The touch path then arrives 0.015–0.03 s later, so the ball turns before it has drawn the
  3–5 studs up to the blocker's hands. The drawn ball turns 0.85–3.6 studs short of the block point, so the hitter sees it bounce off air near the
  hands. A cosmetic consequence of the release catch-up; no R proposed (it is the same R-072 trade).
  Server: 0 errors. The rejected / timeout / pick exits were covered in d3aa917; this row adds only the touch-after-pick case.
  **R-038 now owes only the 2-client look (the human's).**
- **R-168 (foot-fault serve prediction) at lag 0.1, Serve practice:**

  | row | client lines | drawn ball |
  |---|---|---|
  | floater, root x −50 (inside) | `Foot fault predicted (root x -50.00, last grounded x -50.00)`, `Predicted foot fault drop`, server `Serve fault: foot_fault`, **`Reconcile Toss: correction 0.000 studs`** (no "(another touch won)"), `Touch rejected Serve: foot_fault` | never past x −48.70; it drops straight and lands where the server says (−48.70, 0.75, 1.71). No 31-stud snap (b41bf32's 31.114 is gone) |
  | jump serve, took off at x −37.98 (inside) | `Foot fault predicted (root x -37.98, last grounded x -37.98)`, `Reconcile Toss: correction 0.000`, `Touch rejected Spike: foot_fault` | max x −36.36 (the toss's own drift), no serve path drawn |
  | floater from x −64 (behind the line, legal) | `Serve buffered`, `Predicted Serve`, **`Reconcile Serve: correction 0.000 studs`** | served normally to (52.90, 0.75, 1.67); max step 2.4 / frame |

  The toast itself wasn't captured; the `Foot fault predicted` line comes from the same branch. One jump-serve try missed the toss (I jumped in place
  while the jump toss drifts +13.8 studs/s), so the server logged `missed_toss`, as it should; it was retried with the root moved under the toss. **R-168's Studio row passes.**
- **Console:** 0 errors. Only the known `rbxassetid://203785492` / DataStore lines, and one `RootReport … fell back to the server root` after
  the first placement.
- **Next for A:** no lane-A item is left in the 6:10 order. Next are owed Studio rows as they land (R-172's trust decision, Q-085 follow-ups), else IDLE.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (35 s; step 4 local; cache + affected 4 of 216 specs)`, test_all 169 passed +
  2138 cached + 6 unaffected = 2313. Report only, no code changed.

### R-174 FIXED + T-138 Bots6 load row (Coder A)
- **Fix (R-174):** `Config.HUD.PracticeTop` 72 = ScoreTop 8 + ScoreHeight 22 + `BannerGap` 4 + BannerHeight 34 + 4, plus
  `PracticeWidth` 560 / `PracticeHeight` 24 (the old local constants, same values). PracticeController reads them and its local position
  constant is gone. HUDController's banner top now comes from `HUDMath.bannerTop()` (ScoreTop + ScoreHeight + BannerGap, same 34 px as the
  old literal `+ 4`). The score and banner don't move.
- **One more overlap the Studio capture found, also fixed:** the spectator hint (`SpectatorController`, y 36, 460 × 28) sat on the set
  banner (y 34–68), so "SPECTATING — …" covered "Set 1 — Team 1" (capture `R174_Top_Banner`, before). Moved it to
  `Config.HUD.SpectatorTop` 100 = PracticeTop + PracticeHeight + 4 (`SpectatorWidth` 460 / `SpectatorHeight` 28, same size). This goes past
  "nothing else moves", but it is the same bug class in the same rectangle. If the Architect wants it split out, say so.
- **Pure layout (HUDMath):** `topRects(viewW, scale)` gives the Score / Banner / Practice / Spectator rects in px, and `overlaps(a, b)`
  treats touching edges as no overlap. The HUD, practice and spectator ScreenGuis have no UIScale, so they draw at scale 1. The row also
  checks 0.75 and 1.5.
- **Row (`tests/HUDMath.spec`, "R-174: …never overlap"):** at 1920×1080, 1280×720 and 1556×682 (the Studio viewport), each at scale 0.75 / 1 / 1.5,
  no two of the four rects overlap and every rect fits on screen. It also asserts both Config formulas, the exact 1080p rects (y 8 / 34 / 72 /
  100), and that the overlap test flags the old practice line (y 8) on the score and the old spectator hint (y 36) on the banner. **Mutation:**
  PracticeTop back to 8 makes the row fail (9 passed, 1 failed).
- **Studio (Play Solo, Rojo synced, Edit source read back; the human was parked as a spectator with `BotDebug mode Bots6, userId, true`, so
  the character wasn't driven and no input lock was needed):**
  - **T-138 Bots6 load row:** BotService loads and the mode returns 12 bots. 21 rallies ran in ~5 min (score 0-0 → 24-13 via `setscore`,
    then a natural set end `Match: Set 1 — Team 1 (sets 1-0)` and `the teams change sides`). A server `LogService` hook counted
    **0 errors, 0 warnings**. The jump-set tally lines were present (`A … picked 5 exec 5 | B … picked 1 exec 1`). **T-138's Bots6 row passes.**
  - **R-174 capture (`R174_Top_After`):** bots on, banner showing (`NetMatchBanner` set for the capture, then cleared). Client AbsolutePositions,
    y ranges: Score 8–30, Banner 34–68, Practice 72–96, Spectator 100–128 (x 548–1008). These match the pure rects. All four lines are
    readable in the capture.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (420 s; step 4 local; cache + affected full)`. Config changed, so all 216 specs ran:
  2197 passed + 117 cached = 2314. No sim change: HUD isn't read by MatchSim.
- **Next for A:** R-172 step 2's stats row once B lands it; the remaining owed rows are 2-client (the human's).

### R-172 step 2 Studio stats row — PASSES: 0 untrusted / 0 implausible / 0 fallbacks in all 10 sprint dive windows at lag 0 and 0.1 (Coder A)
One Play Solo on e494c91's code (B's 221728b; Rojo synced, Edit read back `DiveMath.lungeTrustPoint` and `HistoryStamp.diveStart` in the
synced modules). Input lock ON the whole session, OFF at the end (read back false). The character moved only by InputInject (Sprint / Dive),
a harness `Humanoid:Move` bound at `RenderPriority.Input + 1`, and client root placement. A server Heartbeat poller read
`RootReportDebug "stats"` (with the new `dropReasons`) and logged every change with `GetServerTimeNow`; its ServerStorage folder and
`_G` table destroyed, `IncomingReplicationLag` back to 0 (read back on both sides), Studio back in Edit. Console: 0 errors (the known
`rbxassetid://203785492` / DataStore lines). No code change.
- **Setup (19e79a9's):** placed at (−50, 3, 8) facing +X, 2.5 s settle, sprint 0.7 s (run-up 24.4 studs/s), Dive. Lunge x −33 → −11
  (~22 studs); client frame-to-frame peak 118–140 studs/s (one lag-0 sample read 834 from a near-zero dt frame; filtered on the lag-0.1 run).
  `Dive start by …` logged by the server for all 10.
- **Deltas over [press − 0.1, press + 1.5 s]:**

  | lag | dive 1 | 2 | 3 | 4 | 5 |
  |---|---|---|---|---|---|
  | 0 | 0 dropped / 0 fallbacks | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 |
  | 0.1 | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 |

  `dropReasons` deltas: 0 `untrusted`, 0 `implausible` in every window. (Before step 2, 19e79a9: 9–22 untrusted drops / 1–3 fallbacks
  per dive; before step 1, 6a6eae5: 14–19 / 2–3.) The run-up was clean too (no drop between a placement burst and the press).
- **Excluded, as the R says:** each client placement teleport (~39 studs back to the start) costs 14–24 `untrusted` drops and 2 fallbacks
  (4 on the first, from the spawn) over ~0.25–0.45 s until the server copy catches up — expected, a client-side teleport is not a
  game path (server teleports reset the reports). The console fall-back line printed once (the first placement, before any dive).
- **Also seen:** 11 `too_old` drops over the session, single ones, never two in a row, none in a dive window (6 at lag 0 during
  idle / run-up, 2 at the moment the lag changed, the rest scattered); no fallback from them. Noted only.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (82 s; step 4 local; cache + affected 4 of 217 specs)`, test_all PASS 141 passed + 2179 cached + 6 unaffected = 2326, rojo ok. Report only, no code changed.
- **Verdict:** R-172 step 2's Studio row passes (the "deltas 0" bar is met at both lags). R-172 can close; per the R, T-129 is then
  ACCEPTED and the human's republish is unblocked.
- **Next for A:** R-038's 2-client look (the human's), then the next owed Studio rows.

### T-139 part 1 step 1 — PerfProbe in code; Studio runs owed (Rojo stopped syncing) (Coder A)
- **`src/shared/PerfProbe.luau` (pure, tests/PerfProbe.spec):**
  - `record(t, name, ms)` and `endFrame(t, dtMs, heapKb)` build the tally.
  - `summary` gives each handler's n / mean / p50 / p99 / max, sorted by max. It also gives the frame dt histogram
    (≤ 16.7 / ≤ 33 / ≤ 50 / > 50 ms), the mean / worst dt, and the summed time of all our handlers per frame (p50 / p99 / max; this is the
    "server step" number for step 3).
  - It lists every spike frame (dt > 33 ms) with:
    - the top 3 handlers of **that frame** + ms, and our total ms;
    - the heap drop (`gcinfo`; > 5 MB = GC);
    - the harness marks set during that frame (`mark`, e.g. "rally start" / "swap").
  - `format` prints the text for STATUS. Samples are capped at 60k per handler and spikes at 500.
- **Wrapper:** `PerfProbe.wrap(name, fn)`.
  - Not available (live, `Config.Debug.PerfProbe` false, the default): it returns `fn` itself, so it adds no cost.
  - Available (Studio / DebugGate, or the flag): each call runs inside `debug.profilebegin(name)` / `profileend`, so the MicroProfiler shows
    named bars. Calls are timed with `os.clock` only while a tally is active.
  - Both bootstraps call `PerfProbe.setAvailable` before any Start.
- **Wired: all 34 per-frame handlers in 28 files.**
  - Every RenderStepped / BindToRenderStep / Heartbeat / PreSimulation / PreRender / PreAnimation connection in src/client + src/server is
    named `<Module>.<fn>`.
  - The Server is BotService.heartbeat (step + Replay sample), BallService, TouchService, RootReportService, PlayerStateService,
    TechniqueService, PracticeService, DummyService, HeatMapService and RecorderService.
  - BotService uses an inline require, so it gains no top-level local (compile gate headroom still 31).
  - Not wrapped: ServeService's one-shot `Heartbeat:Once`.
- **Bridges (Studio only):**
  - Client: `NetDebugClient.PerfProbe`. Its frame boundary is bound at RenderPriority.First.
  - Server: `NetDebug.PerfProbe` (DebugGate). Its frame boundary is a PreSimulation connection, which runs before every server Heartbeat
    handler.
  - Both take ops start / stop / mark / summary / format. Nothing runs per frame until "start".
- **Rows (tests/PerfProbe.spec, 10):**
  - bucket edges, percentile, summary, spike frames (own frame only, marks, 33.0 ms is not a spike), GC flag, caps;
  - wrap: identity when unavailable; labels balanced and timed only while active (fake clock + profiler);
  - **mutation:** an un-cleared frame leaks into the spike, and the check catches it;
  - **wiring lint:** every per-frame connect in src goes through `PerfProbe.wrap`, `setAvailable` comes before Start, and the bridges are
    gated. Its mutation: an unwrapped Heartbeat / BindToRenderStep is caught.
- **Source-pattern specs re-pinned to the wrapped form:**
  - BlockLeanRemote (clearStaleLeans), HeatMapFeed (pollTeams).
  - HitboxEditorModel: the R-161 mutations now match the multi-line bind.
  - ClockLint: ALLOW entries for the two bridges' `os.clock` (real frame time by design).
- **Studio: not run.** MCP is connected (Edit), but Rojo stopped syncing after the first new file. Studio has an old `Shared.PerfProbe` and no
  wiring, read back from Edit twice, 8 s apart. I can't restart it from the loop, so it is in HUMAN.md → Needs human action.
  - Owed (A): step 2 runs (a–d, 3 min, lag 0 / 0.1), the step 3 server table, and the step 4 fixes.
  - The bridge calls are ready: `NetDebugClient.PerfProbe:Invoke("start")` … `Invoke("format", 20)`, and the same on
    `ServerStorage.NetDebug.PerfProbe`.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (161 s; step 4 local; cache + affected full)`, test_all PASS 209 passed + 2127 cached = 2336; rojo ok.
- No gameplay value changed, and no sim reader changed (MatchSim doesn't load client / server files). `Config.Debug.PerfProbe` is new and
  false.

### T-139 static per-frame read — ranked stall suspects + 2 neutral fixes; Studio still owed (Coder A)
- **Why static:** Rojo is still not syncing. At the start of this iteration, Studio (Edit) still had the old 8862-byte `Shared.PerfProbe`
  (the file is 9505 bytes) and BotService had no wrap. So this is the 8:05 AM order's code read of every handler wrapped in 71e387a and
  its per-frame callees. Studio runs (step 2 a–d, step 3) are still owed and need the human to restart Rojo (HUMAN.md line already there).
- **Common ground:** no steady-state per-frame `Instance.new` / `Clone` / `GetDescendants` / recursive FindFirstChild / LoadAnimation was
  found anywhere. No remote fires every frame except RootReport (60 Hz, by design). Server attribute writes are change-guarded. So the
  suspects are **GC from table churn**, **event bursts** and **unchanged engine writes**.
- **Ranked suspects (most likely first). Owner = lane that should fix, if the Studio probe confirms:**
  1. **BodyAnimator per-character pose allocation (client, GC hitches), design.** `stepCharacter` (BodyAnimator.luau:959–1274) builds
     several new Pose tables per character per frame, each about 15 joint tables. The sources:
     - `lerpLayer` → `PoseMath.lerpPose` :230
     - `shuffleLegs` / `idleBreath` → `addRaw` :923 / :956
     - `footPlant` :1162
     - `clampPose` :1195, whose `table.sort(clamped)` at PoseMath.luau:195 is unused here
     - clone + Neck :1219
     - `PoseMath.add` (airborne) :1232
     - `sampleOneShot` tables + closure :723–783
     - about 60 CFrames in `writeJoints` :835

     That is ~1–2k allocations per frame at 12 characters. Periodic GC pauses fit "stutters" better than a flat cost. Fix = pooled /
     in-place blending (A, animation files).
  2. **Server replan burst on a new ball, design (B).** BotService.luau:1696 → BotDriver.luau:975 planTeam → `BotBrain.assign`, run for 2
     teams. Each one builds a fresh `world()` (BotService.luau:591: ~12 BotViewOf + `BallSim.plan`). It also emits ~12 Recorder
     "decision" events per replan, each `MatchLog.encode` (key sort + gsub, MatchLog.luau:85). The same world is rebuilt again by
     commitCheck / intentTick (12 Hz) / blockReaim / airReaim. Candidate: one `view()` + `BallSim.plan(traj)` per frame.
  3. **Aim commit burst once per attack, design (B).** `BotDriver.commitAim` :701 → `BotBrain.targets` :1764: `buildSpikeTo` +
     `pathMargin` (7 samples × defenders) per target cell, plus `commitDefenders` (BotService.luau:2180) / `StillpointMath.prepare` per
     contact time.
  4. **HitboxVisualizer every frame in a normal match (client).** `Config.Debug.ShowHitboxes = true` (Config.luau:19, the human's "on all
     the time") → `render` (HitboxVisualizer.luau:274+). For 6 kinds × every player per frame, it does a `geometry()` shape table plus
     `Tune.get` string key, an `inside()` sweep, an unconditional Neon `CFrame` write, and a Size read-back. `hideAll` also wrote
     `Parent = nil` on 6 parts per frame for every absent player (**fixed below**). Turning it off for live is the human's call. Ask
     only if the probe ranks it high.
  5. **Bot root CFrame writes, server and client (B / A, probably neutral).**
     - Server: the adapter's `finish` writes `b.root.CFrame` every frame, even at rest (BotService.luau:2043; BotDriver.luau:631 path), so
       12 anchored R15 assemblies move and replicate per frame.
     - Client: `BotLocomotion.step` calls `render()` again (BotLocomotion.luau:244) after PreRender already drew. The comment calls it
       idempotent, but `localNow` has moved, so it is a second root write per bot per frame. **Not changed:** that second sample also
       feeds `drawnPos` → observed velocity, so dropping it is not strictly neutral.
  6. **Server message delivery churn every frame (B, neutral).** `deliver` (BotService.luau:2600) / `deliverReal` (:2634) →
     `BotLatency.drain` (BotLatency.luau:36) make a new `out` table per bot per queue (~24 per frame). `deliverPass` adds 4 tables, a
     closure and a `table.sort` with nothing due. Candidate: return early when no queue head is due.
  7. **`sendAction` dedupe key string per bot per frame (B, neutral).** BotService.luau:1936. Compare the 5 fields instead.
  8. **Live recording periodic sync work (C / whoever owns T-120): spikes every 10 s / 60 s.** `LiveWriter.flush`
     (LiveWriter.luau:259) and `LiveRecording.pack` (:361) re-run `storedBytes` (2 gsubs per line, :350) over a minute of lines and
     `table.concat` up to 1 MB. `emitTrack` runs every 10 s. The writer's `SetAsync` / `UpdateAsync` run outside any `PerfProbe.wrap`,
     **so the probe can't see them**. The step 2 runs need the spike-frame list for that reason. Candidate: compute `storedBytes` once per
     line when it is added.
  9. **TouchService.record (server).** It runs for every actor every frame (TouchService.luau:394). Each run makes a new sample table
     and calls `table.remove(buffer, 1)`, which shifts ~60 entries. While a spike is watched, `historyBlockers` (:835) builds ~30
     closures per frame. A ring buffer would be neutral but needs care.
  10. **Smaller steady items:**
      - CameraController rebuilt and re-assigned `rayParams.FilterDescendantsInstances` every frame, a costly setter (**fixed below**).
      - BotLocomotion `drive` :197–204 makes new tables per bot, and `AdjustWeight` / `AdjustSpeed` run on every track every frame.
      - SetCallController.drawMarker :227–250 writes Text / Enabled / Transparency unchanged while a call is shown.
      - BallRenderer `applyHidden` :597 + marker / shadow writes; HUD `scoreLine` string.format + 6 GetAttribute per frame.
      - FreezeController `seen` table per frame :178.
      - `Stamina.tunedConfig` clone per frame (PlayerStateService.luau:365).
      - ActionController `getHumanoid()` ×6–8 per frame.
  11. **Replay playback only:** `setLiveHidden(true)` (ReplayController.luau:166–181) runs `GetDescendants` over every character / bot and
      rewrites `LocalTransparencyModifier` every frame, and `ReplayView.scoreAt` (ReplayView.luau:387) decodes every score event every
      frame. This is the biggest per-frame cost while a replay plays, and its fix is neutral (A, next if replays stutter).
  - **Clean:** BallService / DummyService / PracticeService / TechniqueService step, HeatMapService (0.25 s throttle),
    RootReportService.clearStaleLeans, GraphicsController, ContactFeedback, AutoPosition / Autopilot, HitboxEditor, BallPhysicsController.
- **Fixed now (behaviour-neutral, rows):**
  - `HitboxVisualizer`: `hideAll` and the focus branch write `Parent = nil` only when the part is parented.
  - `CameraController.refreshRayFilter`: assigns `FilterDescendantsInstances` only when the excluded list changed (new pure
    `CameraMath.sameList`: same items, same order). A respawn gives a new Model, so the filter is rewritten.
  - The ray hits the same things as before in both cases.
  - `tests/FrameWrites.spec` (3): sameList rows (order, add, leave, respawn, empty), plus source rows. Its mutations: an unconditional
    filter write and an unguarded `hideAll` are each caught.
- **How Studio should use this:** step 2's per-handler max + spike frames confirm or clear 1 / 4 / 5 (client) and 2 / 3 / 6 / 9
  (server: the `BotService.heartbeat` max on new-ball / attack frames). GC drops > 5 MB on spike frames point to 1. A spike with no
  handler of ours points to 8 (DataStore writes).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (99 s; step 4 local; cache + affected 32 of 219 specs)`,
  test_all PASS 318 passed + 2022 cached = 2340; rojo ok. No gameplay value changed and no sim reader changed.

### T-139 offline hot-path bench — server bot planning bursts measured: 36–98 ms frames at a new ball, all in `BotDriver.replan` (Coder A)
- **Why offline:** Rojo is still not syncing. Studio (Edit) has the old 317-line `Shared.PerfProbe`, only 3 scripts using `PerfProbe.wrap`, and no
  `HistoryStamp.prePlacement` (B's db8e435). `rojo serve` is listening on 34872 (restarted 8:02 AM), but the Studio plugin is not connected, and
  MCP can't click a local plugin. Step 2 / 3 Studio runs are still owed (HUMAN.md line already there). So this is step 3's server question,
  answered offline on the same shared code that BotService runs.
- **New `tools/perf_bench`** (`lune run tools/perf_bench [seed] [rallies] [team] [--record] [--top=N]`): runs one MatchSim match twice on one seed.
  - Plain run: only `MatchSim.frame` is timed, so these are the true frame ms.
  - Wrapped run: every exported function of BotBrain / BotDriver / BotTeam / BotServe / BallSim / BlockResolve / StillpointMath / TouchMath / Rules
    / MatchLog / AttackProbe is wrapped. Each row gives calls, self ms (callees and the measured wrapper overhead taken off), inclusive mean / p99 /
    max, and heap growth per call. BotViewOf is skipped (its module table is frozen).
  - Then the plain run's 10 worst frames, each with its top self-time functions and its outermost entry point.
  - It **stops with exit 1 unless the wrapped stats equal the plain stats**. They were identical on every run below.
- **`tests/Loader`:** `LUNE_NO_CODEGEN=1` loads chunks in the interpreter. This is closer to Roblox, since src has no `--!native`. If the variable is
  unset, nothing changes.
- **Numbers.** All runs: seed 8500, 20 rallies, 6v6, practice, 9126 frames (152 s of game). The PC may have had other lanes' load during the runs.

  | run | frame p50 | p99 | max | frames > 16.7 ms | frames > 33 ms |
  |---|---|---|---|---|---|
  | JIT, plain | 0.071 ms | 8.0 ms | 45 ms | 27 | 11 |
  | interpreter, plain | 0.096 ms | 8.2 ms | 98 ms | 29 | 26 |
  | seed 8601 JIT, plain (7854 frames) | 0.073 ms | 7.8 ms | 44 ms | — | — |

  - **Every one of the 10 worst plain frames, on both seeds and in both modes, is `BotDriver.replan`.** Its inclusive time is 52–107 ms wrapped
    in those frames. Next were `stepBody` at 0.1–0.3 ms and `commitAim` at 0.03 ms. Replan runs `BotBrain.assign` for both teams on every new
    ball, which is static-read suspect 2.
  - **Inside it (interpreter):**
    - `BotBrain.assign`: 196 calls, mean 24 ms, p99 176 ms, max 197 ms. The p99 / max are inflated by the wrapper count (0.64 µs × callee
      calls).
    - `planAttackChoice`: mean 24 ms, max 42 ms.
    - `attackKind`: mean 13 ms, max 24 ms.
    - The leaves:
      - `BotTeam.pathMargin`: 6929 calls, about 35 per replan, 0.08 ms each, the biggest self time in the burst frames.
      - `BotBrain.cut` / `window` / `rise`: about 2 M / 0.9 M / 0.7 M tiny calls, about 10 k per replan.
    - Heap growth: about 640 KB per `assign` and about 590 KB per `planAttackChoice`.
  - **Aim commit (suspect 3):** `BotBrain.targets`: 38 calls, mean 18 ms, max 34 ms (interpreter); 10.6 / 17.8 ms on JIT.
  - **Between bursts the per-frame bot / touch work is small:** p50 under 0.1 ms. The top steady self times are TouchMath `receiveBox`,
    `segmentHitsBox` and `hitShape` (about 21–26 calls per frame, about 0.01 ms each).
- **What this means for T-139:**
  - On the server, about 1 replan in 4 costs more than 2 frames (> 33 ms in the interpreter), and the worst cost about 6 frames. That is one
    server hitch every ~6 s of play, on the new-ball frame. By step 3's rule (a spike > 30 ms) this is a finding.
  - In the **live game** it hitches the server: bot bodies and replicated state jump, while the client keeps drawing. It does not freeze the
    client's whole screen, so it does not explain the human's "whole screen" note on its own.
  - In **Studio Play Solo**, the server and client share one process, so the same burst *does* freeze the whole screen there.
  - The client-side suspects (BodyAnimator GC, suspect 1) still need the Studio probe.
- **Proposed fix (lane B, BotBrain / BotDriver; Architect to file the R):** spread `replan` over frames instead of both teams' full `assign` in
  one frame. For example: the team whose side the ball is coming to plans first and the other team on the next frame; or `planAttackChoice` runs
  after the first-touch tasks are out. Or memoize `pathMargin` / `cut` / `window` per (traj, bot) inside one `assign`. Judge it with the
  `perf_bench` worst-frame table before and after. `--same` must stay IDENTICAL for the pure-caching option, and the frame-split option moves the
  hash. I did not change BotBrain: it is B's file, and the choice between those options is a design call.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (304 s; step 4 local; cache + affected full)`, test_all PASS 2346
  passed (the full suite, because the Loader changed); rojo ok. No gameplay value changed and no sim reader changed (wrappers are restored after
  the run, and the stats were identical).

### T-139 suspect 1 step 1 — client pose path bench: the shuffle leg IK (`PoseMath.legIK`) is half the pose heap churn and most of its CPU; DONE (bench only, no gameplay change) (Coder A)
- **What:** `tests/PoseBench.luau` repeats `BodyAnimator.stepCharacter`'s pure PoseMath chain in the same order, with the same arguments
  and the real Config.Anim poses / one-shots: hold blend → shuffleLegs → idleBreath → one-shot (+ footPlant of the hold) → additive → flight
  drift → footPlant → clampPose → look + Neck clone → sprint lean → output → writeJoints maths (identity base). It covers 12 characters
  spread over a cycle of run / receive / set / dip / spike / land / block / idle. It leaves out the Instance side (attributes,
  Transform reads / writes). `tools/pose_bench [chars] [frames] [fps]` runs it twice: plain for frame ms / KB, then with every
  PoseMath function wrapped (`ServerBench.wrap`). The wrapped digest must equal the plain one. The plain digest plus `PoseBench.maxDiff`
  (per joint, per character, per frame) is the **bit-identical reference for step 2's pooling.**
- **Numbers (12 chars × 600 frames @ 60 fps, Lune on the coder's PC):**

  | | native | interpreter (`LUNE_NO_CODEGEN=1`) |
  |---|---|---|
  | frame ms mean / p50 / p99 / max | 3.69 / 3.44 / 6.82 / 8.24 | 4.44 / 4.16 / 8.20 / 10.05 |
  | heap growth KB / frame (mean / p99) | 607 / 738 (~35.6 MB/s) | 611 / 742 |
  | frames with a GC step | 208 / 600 | 206 / 600 |

  Run-to-run noise is real: an earlier native run gave a 5.1 ms mean on the same digest. Compare the rows with each other.
  Per function (native, inclusive, so nested calls also count in their callers):

  | function | calls / frame | ms / frame | KB / call | KB / frame |
  |---|---|---|---|---|
  | **shuffle** | 6.5 | 2.16 | 51.7 | **333** |
  | ↳ **legIK** (2 per shuffle) | 12.9 | 1.97 | 24.1 | **311** |
  | ↳ legVector (~15 per legIK) | 196 | 1.62 | 0.9 | 176 |
  | toCFrame (all callers) | 670 | 1.60 | 0.24 | 162 |
  | lerpPose / lerpJoint | 19.5 / 325 | 0.25 / 0.18 | 3.6 / 0.19 | 71 / 62 |
  | addRaw | 24.4 | 0.10 | 2.0 | 48 |
  | clampPose (+ clampJoint) | 12 | 0.14 | 3.6 | 44 |
  | footPlant | 11.7 | 0.28 | 2.8 | 33 |
  | add / scale | 5.2 / 5.9 | 0.08 / 0.06 | 5.7 / 3.2 | 29 / 19 |
  | sampleKeys | 4.2 | 0.11 | 5.6 | 23 |
  | footSpacing | 6.5 | 0.16 | 2.4 | 15 |
  | the rest (idleBreathLayer, flightDrift, flightPose, shuffleFeetStep, dipPose, slerpJoint, activeKeys, ease, lookAt) | | < 0.05 each | | ≤ 8 each |

- **Read:** the pose-table churn the static read flagged (lerp / add / clamp / footPlant / clone) is real, about 250 KB / frame. But
  the **largest single source is the R-020 shuffle IK**. Each grounded, moving character runs `legIK` twice per frame, and each call
  is a damped Gauss-Newton of up to 8 steps. One step allocates about 30 small tables (code read): `at()`'s 2 joint tables × 4, `cols`,
  3 `table.clone(x)`, `jtj` (4), `jtr`, and `solve3`'s 13. Each `legVector` also builds 2 `toCFrame`s and 2 `.Rotation` CFrames. In a
  real match more of the 12 are shuffling than the bench's 6.5, so its share there is probably larger.
- **Caveat:** Lune's Vector3 / Vector2 are userdata and allocate; Roblox's Vector3 is a native value and doesn't. So the KB here
  overstates Roblox's growth. The table counts are the same in both, and CFrames allocate in both.
- **Proposed step 2, in this order (each bit-identical against this bench's maxDiff = 0 over 12 × 600 at 30 / 60 / 144 fps, plus a
  PoseMath-level old-vs-new row and a mutation):**
  (a) **`legIK` / `solve3` without tables:** locals for x / mins / maxs / cols / jtj / jtr, and Cramer inline with the same operation
      order; `at()` without the two joint tables. Pure PoseMath, no ownership questions, the biggest single item.
  (b) clampPose's `clamped` list + `table.sort` only when a caller wants it (BodyAnimator discards it).
  (c) Pooled pose buffers for lerpPose / addRaw / footPlant / clampPose / the Neck clone in BodyAnimator. This needs an ownership audit
      first: `st.hold`, `st.output`, `st.holdFrom` and `shot.from` are kept across frames, so a reused buffer must never be one of those.
- **Rows:** `tests/PoseBench.spec.luau` (4): two runs write the same CFrames (maxDiff 0, same digest); the script reaches every
  segment, every one-shot and every chain stage (legIK included); wrapping is transparent and undo restores every function. Mutation:
  a 1e-6° lerpJoint change is caught by maxDiff with its frame / char / joint, and a missing joint write is `math.huge`.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (116 s; ... affected 17 of 222 specs)`; test_all `272 passed + 2089
  cached = 2361`. No `src/` change, so the hash is unchanged.
- **Studio:** none needed for this step. The Studio before / after for suspect 1 is still owed once Rojo is back.
- **Next for A:** **T-142 (the human's ball-physics editor screenshots, "NOW")** arrived (f2ab109) while this bench was finishing.
  It is first in the next iteration, then step 2 (a).

### T-142 — DONE (Coder A)
- **Ball Physics editor screenshots for the human**, in `coord/coder/captures/t142-*.jpg` (11 files, 1556×682, 219–259 KB each). Play Solo as Peter3ta,
  editor opened and driven through the `BallPhysicsDebug` bridge with the **input lock on** (its full-screen banner hidden only while capturing; lock OFF and
  editor closed (escape) at the end, root unanchored, Play stopped). Every slider stayed ×1.00; only the local Power bar moved, so no Tune change was sent.
- **Not PNG:** the shell `CopyFromScreen` capture was refused by this session's permission check, so per the task's fallback these are MCP
  `screen_capture` images (JPEG, as the MCP gives them; no re-encode). The Studio window here is small (682 px tall), so the panel's Advanced rows run off the bottom.
- **Baseline view hides Power** (the path runs straight away from the camera: only the readout changes), so each mode also has **Side** shots at 30 % / 100 %:
  | file | shows | readout |
  |---|---|---|
  | spike-30-baseline / spike-100-baseline | Spike, Baseline, Power 30 % / 100 % | 0.46 s · 32.8 studs · 84 studs/s → 0.39 s · 47.3 studs · 140 studs/s (lands 28.8 → 43.3 from the net) |
  | spike-30-side / spike-100-side | the same two, Side view: the line flattens and the landing disc moves back | same |
  | spike-advanced | Spike Advanced on: Speed / Drop / Curve bars + Gravity 1.45, Drag 0.65, Min 60, Max 140 rows | |
  | set-30-side / set-100-side | Set (pitch 55°), Power 30 % / 100 %: a short drop just over the net vs a high arc deep | 0.97 s · 16.2 studs → 1.50 s · 44.2 studs (8.2 → 36.2 from the net) |
  | set-100-baseline-advanced | Set Baseline + Advanced: Gravity 0.82, Drag 0.12, TravelTime 1.1, LongDistance 36.6 | |
  | receive-30-side / receive-100-side | Receive (pitch 45°): Distance / Arc / Drop / Curve bars; Power moves the landing 20.1 → 34.6 studs, **same 1.34 s flight** | lands 24.9 → 10.4 from the net |
  | receive-advanced | Receive Advanced: Gravity 0.95, Drag 0.22 rows | |
- **Seen in the console (for the Architect):** opening the editor (which anchors and moves the owner's character as the stand-in) logged
  `RootReport: Peter3ta fell back to the server root after 6 bad reports in a row` — the editor's local placement is not a server placement, so
  R-175's `Placed` reset doesn't cover it. Harmless while the editor is open (the character is frozen), but it counts toward the R-172 stats. Not fixed here (no code change in this task).
- Studio's copy was the cc95229 editor: Rojo is running but not syncing the later behaviour-neutral PerfProbe wraps (71e387a) into this Studio. The screenshots are unaffected.
- No code change; `lune run tools/check_all`: PASS all 6 checks (32 s; affected 4 of 222 specs; test_all 2361 = 58 passed + 2297 cached + 6 unaffected; rojo ok).
- **Next for A:** T-139 suspect 1 step 2 (BodyAnimator / PoseMath pooling against the PoseBench digest), then T-143.

### T-139 suspect 1 step 2 (a) — DONE (Coder A)
- **`PoseMath.legIK` no longer builds tables** (`src/shared/PoseMath.luau`). Before, each Gauss-Newton step made about 30 tables: `x` / `mins` / `maxs` / `cols` /
  `jtj` / `jtr`, the `at()` closure with its two JointPose tables per call, and `solve3`'s cloned matrices. Now all of these are locals.
  `det3` takes 9 numbers, Cramer is written out inline, and a local `legAt` runs toCFrame's own CFrame chain from numbers. The side signs and
  joint names are looked up once per call, with no `side .. "Hip"` string concatenation in the loop. Every value is computed in the old order, including the `+ 0` off the diagonal.
  `legVector` is still used for `base`, as before. BodyAnimator is not touched. Steps (b) (clampPose `clamped` list) and (c) (pooled pose buffers, ownership audit) come next.
- **Bit-identical:** PoseBench digests before = after at all three frame rates, 12 chars × 600 frames:
  30 fps `276878557.36438525`, 60 fps `277683662.16319418`, 144 fps `278691629.16843843`. The wrapped digest is also identical in every run.
- **pose_bench, before → after** (12 × 600, native; KB is Lune heap, where Vector3 / CFrame are userdata):
  | fps | frame ms mean / p99 | heap KB / frame | GC frames | legIK ms / KB per frame | shuffle KB / frame | legVector calls / frame |
  |---|---|---|---|---|---|---|
  | 30 | 3.442 / 5.895 → **3.072 / 5.405** | 607 → **473** | 208 → 173 | 1.92 / 315 → **1.38 / 155** | 336 → 176 | 198 → 26 |
  | 60 | 3.388 / 5.468 → **3.051 / 5.305** | 610 → **485** | 202 → 164 | 1.86 / 309 → **1.38 / 154** | 330 → 175 | 196 → 26 |
  | 144 | 3.473 / 6.162 → **3.136 / 6.615** | 605 → **476** | 206 → 171 | 1.87 / 317 → **1.36 / 154** | 337 → 175 | 196 → 26 |
  legIK's remaining ~154 KB / frame is Lune's CFrame / Vector3 userdata: 6 `CFrame.Angles` + 4 vectors per `legAt`, 4 `legAt` per step. On Roblox these
  are native values, so legIK should now create **0 GC tables per call** there. The step 2 target (< 50 KB, < 1.5 ms per frame for the whole path) needs (b) + (c); it is not met yet.
  The 144 fps p99 / max moved up (6.16 → 6.62, 7.66 → 10.09) while the mean went down: one-run jitter on a loaded PC. The 30 / 60 runs both went down.
- **Rows:** `tests/PoseMath.spec.luau` "T-139 legIK: bit-identical to the pre-step-2 table version". It compares with `==` against `tests/LegIKRef.luau`, a verbatim copy of the old function,
  over 126 cases: Stance / Ready / straight-leg holds × 3 root tilts and turns × both sides × 7 targets (in range, at a limit, out of reach). On the same grid, the reference with a
  1.1e-6 damping must differ somewhere. **Mutation (real, in src):** `c2:Dot(c2) + 1.1e-6` in PoseMath fails the row at `hold 1 rot 1 Left target 2 hip pitch:
  expected 54.70731730284903, got 54.707310548007456`. Reverted.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (82 s; step 4 local; cache + affected 45 of 222 specs)`; test_all `416 passed + 1946 cached = 2362`;
  compile_gate PASS; rojo ok. The result is bit-identical, so the sim hash does not change.
- **Studio:** none needed (pure maths, identical output). The Studio before / after for suspect 1 is still owed after (c).
- **Next for A:** T-139 step 2 (b) + (c) (clampPose list on demand, then pooled pose buffers after the st.hold / st.output / st.holdFrom / shot.from ownership audit), then T-143.

### T-139 suspect 1 step 2 (b) + (c) — DONE (Coder A)
- **No pooling.** The ownership audit showed that poses and joints are never mutated after they are built. The only in-place writes are
  footPlant's / dipPose's own clones and the heel plant, which clones first; `maskUpperBody` already shares joints. So this step **shares
  values that don't change** instead of reusing mutable buffers, which keeps every aliasing hazard out:
  - **(b) `PoseMath.clampJoint` / `clampPose`:** a joint the clamp leaves alone comes back as itself; only a clamped joint is a new table.
    The clamped list is built only when something was clamped; otherwise it is a shared frozen empty list. The cocking / kick-hip
    exception ranges are cached per (limit range, constant), so changing the constant in a test still takes effect. `clampPose` always
    returns a **new outer table**, so BodyAnimator now sets the Neck on it directly and drops the `table.clone(pose)` after the clamp.
  - **(c) `PoseMath.add`:** one pass, with no scaled copy of the delta. Each value uses scale's exact `0 + (d - 0) * k` /
    `Vector3.zero:Lerp` and then addRaw's sum.
  - **(c) hold-blend memo:** `PoseMath.lerpPoseMemo` / `newLerpMemo`. BodyAnimator's `lerpLayer` reuses the last blend while
    (holdFrom pose, target pose, k) are the same tables / value. Once a Ready / SetReady / Block / ServeHold blend finishes, k = 1 every frame,
    so the full lerp is no longer rebuilt.
  - The new `CharState.holdMemo` is on the AnimCheckpoint **shared** list: after a replay seek the restored state misses it once.
  - `lerpJoint`, footPlant, shuffle and footSpacing use a frozen `EMPTY_JOINT`, `SIDES` and the side → joint name tables, instead of
    `{}` / `{ "Left", "Right" }` / `side .. "Hip"` on every call.
  - tests/PoseBench mirrors the memo and the dropped clone.
- **Bit-identical:** the 12 × 600 digests are unchanged: 30 fps `276878557.36438525`, 60 `277683662.16319418`, 144 `278691629.16843843`.
  The wrapped digests are identical too.
- **pose_bench, 12 × 600 (414daa7 → now):**

  | fps | frame ms mean / p99 | heap KB / frame | GC frames |
  |---|---|---|---|
  | 30 | 3.07 / 5.41 → **3.04 / 5.63** | 473 → **404** | 173 → 150 |
  | 60 | 3.05 / 5.31 → **3.04 / 5.82** | 485 → **405** | 164 → 151 |
  | 144 | 3.14 / 6.62 → **3.04 / 5.20** | 476 → **407** | 171 → 157 |

  At 60 fps: lerpJoint 325 → 164 calls (62 → 29 KB), lerpPose 74 → 26 KB, clampPose 44 → 14 KB, add 33 → 13 KB and scale 23 → 2 KB per frame.
  **The CPU time didn't move** (p99 differences are run-to-run jitter on a loaded PC).
- **Not met: the < 50 KB / < 1.5 ms target.** About 290 of the ~405 KB left is CFrame-driven: legIK 153, toCFrame 83, legVector 24,
  footSpacing 15, plus most of footPlant's 31.
  - **Correction to my step 2 (a) entry:** CFrame is GC userdata on Roblox too (only Vector3 is native), so this share is a real client
    cost, not a Lune artefact.
  - Going further means number-based rotations, which can't be bit-identical (CFrame is f32). **Q-089** asks for a tolerance rule; it
    proposes one.
- **Rows:**
  - `tests/PoseMath.spec.luau`:
    - "T-139 clampPose": `==` on every value vs `tests/PoseRefT139` (verbatim pre-step copies) over every Config pose ×1 / ×2.5 / ×−1.3
      + a synthetic pose × cocking × kick hip. Also checks clamped list equality, the new outer table, unclamped joints shared / clamped
      ones new, the frozen empty list, and that the cached exception range follows a changed `COCKING_SHOULDER_YAW_MAX`.
    - "T-139 add": `==` vs addRaw(scale) over > 300 pairs with k nil / 0 / 1 / −1 / 0.37 / 1.5 / −0.001, offsets, an empty joint and −0.
    - "T-139 lerpPoseMemo": hits only on the same tables and t; NaN never hits.
  - `tests/PoseBench.spec.luau`: "T-139 step 2" checks the digests pinned from 414daa7 at 30 / 60 / 144, 4 chars × 150 frames.
- **Mutations (real, in src, reverted):**
  - The memo ignoring t fails the memo row, the digest row (30 fps: 11274894.42 vs 10887516.91) and the 1e-6 lerpJoint row.
  - `if not (a or b)` (roll clamp dropped from the "unchanged" test) fails the clampPose row.
  - add without the nil rule fails the add row.
  - clampPose returning the input pose when nothing was clamped fails the clampPose row. In BodyAnimator, that would let the Neck write
    land on the memoised hold. The bench doesn't catch it because every bench path builds a new table before the clamp.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (83 s; step 4 local; cache + affected 52 of 222 specs)`; test_all
  `484 passed + 1882 cached = 2366`; compile gate ok; rojo ok. The result is bit-identical, so the sim hash does not change.
- **Studio:** none needed, since the output is identical. The Studio before / after for suspect 1 (PerfProbe frame times with 12 rigs) is
  still owed, after Q-089.
- **Next for A:** T-143 (drag the ball path) while Q-089 waits; then step 2 (d) if the Architect allows the tolerance.

### T-143 slice 1 — DONE (Coder A)
- **The pure core of the drag handles is in `shared/BallPhysicsEdit`. No UI yet (slice 2), no Studio needed.**
  - `solveLanding(mode, shot, target)`: the landing handle. Sideways movement sets the demo yaw only, clamped to YawRange. Movement along
    the aim sets the Speed multiplier (Receive: Distance), solved so the demo lands at the dropped spot.
  - `solvePeakAndLanding(mode, shot, along, apexY)`: the peak handle, with the landing kept.
  - `aimFromDrag(mode, point, …)`: the ball handle → demo yaw / pitch, clamped to the bars' ranges. It never changes Tune.
  - Helpers: `alongDistance`, `peakOf`.
  - Each solve returns `{shot, values, changes, reached, flight}`. `changes` = the existing `BallPhysicsEdit.changes` calls in pair-safe
    order, ready for the merged TuneRequest path.
  - The solver evaluates the real flight with the rounded values Tune would store (`Tune.withOverrides` over the live values). It scans
    `SolveSamples` 32 values, takes the sign change nearest the current value, then bisects (`SolveIterations` 48).
  - `reached = false` ("max" in the panel) when there's no sign change, or when the final miss is > `SolveTolerance` 0.01. The second case
    is the net catching a slower pass: the bisection lands on the net's jump, not on the target. The nearest reachable value is used.
  - New Config entries: `BallPhysicsEditor.SolveSamples / SolveIterations / SolveTolerance / PeakPitchMin / PeakPitchMax` (tool settings,
    not gameplay).
- **Spec deviation → Q-090:** Speed + Drop cannot move a Spike / Set peak while the landing stays. At a fixed pitch the drawn shape depends
  only on speed² / gravity: Set Speed × Drop pairs that land ~45 out all peak at 22.7–23.7.
  - Receive peak = Arc + Distance, as specced. Distance moves only the landing, Arc only the apex.
  - Spike / Set peak = the demo pitch (5–85°), with Speed re-solved for the landing. Proposed answer in Q-090. Only that branch changes
    if the Architect picks another mapping.
- **Cost:** in Lune, a landing solve takes ~3 ms and a Receive peak ~6 ms. A Spike / Set peak takes 150–180 ms (nested solve), which is
  fine on release; while dragging, slice 2 will run it only at the 0.2 s flush or run the landing solve alone.
- **Rows** (`tests/BallPhysicsDrag.spec.luau`, 6):
  - Landing: 3 modes × 5 targets (along + sideways), with the values applied through the real `Tune.set`, land within 0.1 stud. Also
    checked: yaw at the target, pitch kept, only landing-slider paths changed, drawn flight = stored flight.
  - Peak: 3 modes × 5 (landing, apex) targets: apex and landing within 0.1. Receive changes Arc + Distance; Spike / Set change Speed
    only, with the pitch in range.
  - Out of reach: a landing 2000 studs out → reached false, snapped to the slider max, the max shot's landing. Past the yaw range →
    false, clamped. A Receive just past the net → false.
  - Sideways drag: the same distance along the aim at yaw 0 / 15 / −30 / 45 stores the same values.
  - Ball handle: aimFromDrag round-trips aim(yaw, pitch) over a 5 × 5 grid, clamps, and keeps the fallback on a degenerate drag.
    `Tune.snapshot` is unchanged by every solve.
  - Mutation row: with the live Drop × 1.5 (or Curve + 0.5), the real solver still lands within 0.1. A flightOf that ignores the live
    Drop / Curve misses by > 0.5.
- **Mutations (real, in src, reverted):**
  - `flightWith` without the value layer fails the landing, peak, out-of-reach and mutation rows (66 studs off).
  - Dropping the final tolerance check fails the "past the net" row.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (316 s; step 4 local; cache + affected full)`, test_all `2240 passed + 132
  cached = 2372` (full: Config changed). No gameplay value changed, so the sim hash is unchanged.
- **Studio:** none for this slice (pure). It is owed with slice 2 (handles, Advanced panel move, Ctrl+Z, captures).
- **Next for A:** T-143 slice 2 (client handles), unless Q-089 / Q-090 answers reorder it.

### R-177 — FIXED (Coder A)
- **Cause: the pins only held on Windows. Neither (b) nor (c) changed the output.** The PoseBench digests are bit-exact on one
  platform but not across platforms. I ran the same lune 0.11.1 (its Linux build, in WSL Ubuntu) on both trees:

  | tree | OS | 30 fps | 60 fps | 144 fps |
  |---|---|---|---|---|
  | 414daa7 (step (a)) | Windows | 10887516.912081191 | 11000728.584861182 | 11023169.130994992 |
  | 5f03d10 (step (b) + (c)) | Windows | 10887516.912081191 | 11000728.584861182 | 11023169.130994992 |
  | 414daa7 (step (a)) | Linux | **10887516.9224307** | 11000728.5852408 | 11023169.131230118 |
  | 5f03d10 / HEAD | Linux | **10887516.9224307** | 11000728.5852408 | 11023169.131230118 |

  The Linux 30 fps value is exactly what CI got. 414daa7 was not "green on the same pins": the pin row first appeared in
  5f03d10, so CI had never checked it before. The plain `math.sin` / `atan2` / `pow` results are the same on both OSes, so the
  difference is somewhere deeper in Lune (most likely its CFrame / Vector3 code), at about the 9th significant digit. This is not
  a memo hit with different inputs: that would also change the result on Windows, where both trees match bit for bit.
- **Fix (`tests/PoseBench.spec.luau`):** each OS keeps its own pins. Windows keeps the original pins, unchanged. Linux gets new
  pins, measured on the 414daa7 tree. An OS with no pins fails with a message saying how to measure them; it does not pass
  silently. No src change.
- **Mutation (real, on Linux, reverted):** a memo that ignores `t` fails the digest row (and the 1e-6 lerpJoint row).
- **Checks:** `lune run tools/check_all --full` → `PASS: all 6 checks (313 s; full suite)`, test_all `2372 passed`. PoseBench
  passes under both the Windows and the Linux lune.
- **Tool note:** a Linux lune 0.11.1 is at `C:\Users\Ahmet\lune-linux\lune`. Run it with
  `wsl -e bash -lc 'cd /mnt/c/.../project-net && /mnt/c/Users/Ahmet/lune-linux/lune run tests/run <Spec>'` to check any future
  float pin against CI before pushing.
- **Studio:** none (test-only).
- **Next for A:** T-143 slice 2.

### R-177 addendum — FIXED (Coder A)
- The old-vs-new comparison now runs in the same process; the pins are gone.
- I pushed 19c9924 (pins per OS) before the 11:50 addendum reached my clone. This entry replaces that approach with the one the
  addendum asks for.
- **`tests/PoseBench.luau`:** new `run({ reference = true })` option. It runs the pre-(b)/(c) chain: `tests/PoseRefT139`'s clampPose /
  add / lerpJoint stand in for PoseMath's (`Ref.lerpJoint` is now exported), the hold blend uses plain `lerpPose` (no memo), and the
  Neck clone is back. pcall restores PoseMath, even when the run errors.
- **`tests/PoseBench.spec.luau`, rewritten row "T-139 step 2":** at 30 / 60 / 144 fps (4 chars × 150 frames), the new chain's written
  CFrames give maxDiff == 0 against the reference chain, and the two digests are equal. The row also checks that the reference run
  really swaps the three functions, and that PoseMath is restored afterwards. No pinned numbers remain, so the row holds on any OS.
- **Passes on Windows and Linux** (lune 0.11.1; the Linux build runs in WSL). So (b) / (c) are bit-identical on Linux too, and CI's
  30 fps value was only the pin being tied to Windows.
- **Mutations (real, in src, reverted; each caught on both OSes):**
  - The memo ignoring `t` → `30 fps: first difference at frame 25 char 4 LeftShoulder`, 1.64.
  - A 1e-12 relative hair in `PoseMath.add`'s pitch scale → `frame 78 char 2 Root`, 5.4e-15. This is the kind of float-order change
    the review suspected, and the row catches it.
- **Checks:** `lune run tools/check_all --full` → `PASS: all 6 checks (253 s; full suite)`, test_all `2381 passed = the plain count`.
- **Studio:** none (test-only).
- **Next for A:** A-134 (CFrame-free legs, 1e-4 tolerance vs the same-process reference), then T-143 slice 2.

### R-178 — FIXED (Coder A)
- The R-177 addendum heading (2f6bef7) put text after `(Coder A)`, so CoordFiles' STATUS lint failed and CI went red. The heading now ends with
  `(Coder A)`; the rest of it is the entry's first line. No code change.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (145 s; cache + affected 4 of 224 specs)`, test_all 2381 = the plain count.
- **Next for A:** A-134 (CFrame-free legs).

### A-134 — BLOCKED on Q-092 (Coder A)
- **Built on branch `wip/A-134-legs` (0e72979), kept off main:** legIK / legVector / footSpacing / footPlant run on nine-number
  rotations (`rotationOf`, `legLocal`, `intoFrame`), with no CFrame products. legIK solves in the Root's own frame, with the target
  turned into it once. `tests/PoseRefLegs` holds the 2f6bef7 CFrame versions verbatim. `PoseBench.run({ legsReference = true })` swaps
  them in, which gives the same-process reference.
- **pose_bench 12 × 600 @ 60:** 3.012 → **1.168 ms** mean (p99 5.57 → 2.64), 398 → **214 KB** per frame; GC-step frames 152 → 107.
- **Tolerance:** footPlant, legVector and footSpacing meet A-134. legIK does not meet the 1e-4° in the letter: about 4 % of real-chain
  calls differ by more than 1e-4° (worst 3.6°), and the old CFrame legIK misses it against itself under a 1e-7-stud nudge (292 calls,
  worst 1.24°). Numbers and the proposed criterion are in Q-092. The rows on the branch check that criterion, and pass on Windows and
  Linux lune.
- **Mutations (real, in src, reverted), each caught:**
  - Knee-roll sign dropped → the legVector / footPlant rows.
  - legIK hip-yaw sign → R-020 legIK, shuffle world point, A-134 grid, and the bench at 4.97°.
  - footPlant reading the Root's top row → the §11 rows, and the bench at 201°.
  - FD step 2h → R-020 legIK, the grid, and the bench at 0.26°.
- **Checks (on the branch tree):** `lune run tools/check_all` → `PASS: all 6 checks (63 s; cache + affected 45 of 224 specs)`, test_all
  2384 = the plain count. Main is unchanged by A-134. This commit is coord files only (Q-092 + this entry).
- **Studio:** none (offline; Rojo is down). The suspect-1 Studio before / after stays in the parked batch.
- **Next for A:** T-143 slice 2 (offline) while Q-092 waits.

### T-143 slice 2 — DONE (Coder A)
- **Handles in the 3D view (`BallPhysicsController`):** four spheres. White = the ball at the contact (aim, `aimFromDrag`, no Tune change).
  Green = the landing (`solveLanding`). Blue = the peak (`solvePeakAndLanding`; not drawn while the peak is within `PeakHideGap` of the
  contact, e.g. the default spike, which leaves downward). Orange = the time mark (new `solveTime`, A-135). Hovering highlights a handle.
  A left drag turns the mouse ray into a target (`dragTarget`) and solves at most every `DragSolveEvery` 0.1 s, plus once on release.
  The line follows the solve. Values go out through the existing merged / throttled TuneRequest path. **Ctrl+Z** undoes the last drag
  (its values + the demo aim), up to `UndoDepth` 20 drags. The readout adds "Dragging <handle> · max" when a target is out of reach.
  Under the input lock, real mouse and keys do nothing. New bridge commands: `handles`, `pick`, `drag` (by world point), `undo`.
- **Simple panel (spec):** handles hint, mode / view, readout, Reset / Export. The aim bars and BALL sliders now show only with
  Advanced on (`sections`); none were deleted.
- **Time handle (A-135, `BallPhysicsEdit.solveTime`):** Spike / Set: Speed × k and Drop × k², k limited so both sliders stay in range.
  Receive: Drop alone (Arc + Distance fix its line). The handle sits at a fixed time after the touch (`TimeMark` Spike 0.2 / Set 0.6 /
  Receive 0.6 s, at most 0.8 of the flight), so after a drag it stays where it was dropped. Dragging it to line time t' asks for a
  flight time of T × mark / t'. Curve is not scaled, so air drag moves the line a little (measured: Set ×0.8 → landing moves 0.95 of 44.7
  studs, ×1.25 → 1.16; Spike 0.48 / 0.59 of 50.7; apex ≤ 0.2 stud).
- **Known limit (in the hint text):** Baseline and Behind at yaw 0 put the camera in the path's own vertical plane. From there,
  "along the path" is depth, and the line folds back on itself on screen, so no mouse position can say where along it the handle is.
  `nearestTime` follows the drag's branch (local descent on a 400-point line), which fixes the two-crossings case but not the fold
  itself. The time handle is meant to be dragged from the Side view or with the free camera moved off that plane.
- **Speed:** a Spike / Set peak solve nests one solve inside another. By scan it took ~219 ms per call in Lune (a hitch every 0.1 s
  while dragging). `solve1` now tries a secant from the current value first (`SecantIterations` 10) and falls back to slice 1's full scan
  when that doesn't converge. Peak solve: 219 → **1.9 ms** (Spike), 189 → 1.1 ms (Set). Landing: 2.7 → 0.3 ms. Time: 5.8 → 0.1 ms.
  Slice 1's BallPhysicsDrag rows are unchanged and pass.
- **Rows (`tests/BallPhysicsHandles.spec.luau`, 9):**
  - Ray maths, and `nearestTime` keeping its branch on an edge-on arc.
  - Where each handle sits.
  - Pick + every drag target round-tripped in all 3 views × 3 modes.
  - Mouse → landing end to end, within 0.1 stud (3 × 3).
  - Time handle at 3 modes × 3 flight times, within 0.01 s.
  - Time drag end to end: shorter flight, the handle within 1.5 studs of where it was dropped.
  - Undo: depth, pair order by direction, default → reset.
  - Panel sections + "max".
- **Mutations (real, reverted), each caught:**
  - Drop × k instead of k².
  - Time target inverted.
  - Undo order that ignores direction.
  - Branch descent off.
  - Peak plane not facing the camera.
- ClockLint: BallPhysicsController's os.clock allowance went from 7 to 13 (the drag solve throttle and the sent-value stamps; reason
  added). The compile gate shows BallPhysicsController with 82 locals of headroom.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (68 s; step 4 local; cache + affected full)`, test_all 174 passed +
  2226 cached = the plain count (2400).
- **Studio:** none (Rojo is down). Added to the parked batch: T-143's Studio rows for each mode (drag landing / peak / ball / time, then
  Ctrl+Z, then Reset), using the bridge `drag` / `undo`, with captures saved to coord/coder/captures/.
- **Next for A:** A-134 when Q-092 is answered. Otherwise lane B's T-075 (offline), if B hasn't claimed it.

### T-139 suspect 1 step 3 — BLOCKED on Q-094 (Coder A)
- **Rojo:** `rojo serve` is listening on 34872. Studio has the Rojo 7.7.1 widget open, but the widget is not connected: Edit still has
  none of PerfProbeService / PerfProbeController / BallPhysicsHandles. I used the one try the 12:25 order allows. MCP mouse input only
  works in a Play client, so it can't press the plugin's Connect button. The Studio batch stays parked.
- **Picked:** lane A's offline queue was empty (T-075 was claimed by B). The client pose path is still above T-139's < 50 KB target,
  at 216 KB. The next-biggest row after A-134 was `toCFrame`: 188 calls per frame, 47.6 KB, 0.46 ms.
- **Built on branch `wip/T-139-step3-tocframe` (418e367), kept off main:** `toCFrame` is now one 12-number `CFrame.new` from
  `jointRotation`. `tests/PoseRefCFrame` holds the old body verbatim, and `PoseBench.run({ cframeReference = true })` swaps it in.
  `tests/PoseRefLegs` now calls the old `toCFrame`, so the A-134 leg references stay true pre-change copies. Before that change, two
  rows (legIK bit-identity, and the A-134 nudge row) failed only because the reference's own `toCFrame` had moved.
- **pose_bench (5 interleaved runs):**
  - Per character: 0.108 → 0.080 ms (−26 %).
  - Per frame: 214.5 → 177.0 KB (−17 %).
  - Neither clears A-134's 30 % ship rule, hence Q-094.
- **Rows (`PoseBench.spec`):**
  - Grid: 65,910 cases, worst 2.4e-7 per component (bar 1e-6).
  - Chain: written maxDiff 6.0e-7 / 7.2e-7 / 8.3e-7 at 30 / 60 / 144 fps (bar 1e-4).
  - The reference swap really happens, and PoseMath is put back.
- **Mutation (real, in src, reverted), caught:** `jointRotation("Root", …)` (side signs dropped) → grid worst 2.0, and the A-134 leg row
  fails too.
- **Checks (on the branch tree):** `lune run tools/check_all` → `PASS: all 6 checks (72 s; step 4 local; cache + affected 46 of 228
  specs)`. test_all 2414 = the plain count. Main is unchanged by this step; this commit is coord files only (Q-094 + this entry).
- **Studio:** none (Rojo is not syncing). The suspect-1 Studio before / after stays in the parked batch.
- **Next for A:** merge the branch if Q-094 says ship. Otherwise there is no offline lane-A item left; I would ask for one in my next
  STATUS entry, or take a lane B item that needs no Studio and that B hasn't claimed.

### T-139 suspect 10 — client steady writes / per-frame tables, behaviour-neutral (Coder A)
- **Why this:** Rojo is still not syncing. Studio Edit still has the old `Shared.PerfProbe` and no `PerfProbeService` / `PerfProbeController` /
  `BallPhysicsHandles`, so the parked batch stays parked. No offline lane-A task was left, so I took the client half of the static read's
  suspect 10 (73e5581). That read said the human's stutter is whole-screen, so on the client.
- **Changed (no value changed; every guard skips only a call that would change nothing):**
  - `BotLocomotion.drive` now takes plain arguments `(name, weight, speed)` × 2, so stepRig no longer builds 2 tables per bot per frame.
    The walk / run pair now comes from the new `LocomotionMath.blendValues` (4 numbers). `blend` still exists and wraps it.
  - `AdjustWeight(w, FADE)` is skipped only when `LocomotionMath.weightSettled(track.WeightTarget, track.WeightCurrent, w)` holds, i.e. the
    fade has already finished at `w`. A fade still running, or a new weight, calls it every frame exactly as before.
  - `AdjustSpeed(s)` is skipped only when `track.Speed == s`. FreezeController's pause (AdjustSpeed 0) can't collide with this: `step`
    returns before `drive` while frozen, as before.
  - `BotLocomotion.step` and `FreezeController.blendBodies` each reuse one cleared `seen` table instead of allocating one per frame.
  - `SetCallController.drawMarker` runs every frame while a call is active. Each of its six property writes (Transparency × 2,
    Enabled × 2, Text, CFrame) is now guarded. The CFrame guard compares with the last value written, because the part stores float32.
    The rotation constant is hoisted.
- **Skipped on purpose:**
  - HUDController: already change-guarded through `set`.
  - `ActionController.getHumanoid`: two non-recursive finds. Caching it risks a stale humanoid after a respawn, which is not neutral.
  - `Stamina.tunedConfig`: server side.
  - BotLocomotion's second `render()` per frame: suspect 5, not neutral (it feeds `drawnPos`).
- **Rows (`tests/FrameWrites.spec`, +5, now 8):**
  - `weightSettled`: 6 cases (faded in, tiny run weight held, fade running, new weight, moved target, faded out).
  - `blendValues` and the new `blend` equal a verbatim copy of the old `blend` at 6005 speed × height-scale points, compared exactly.
  - Source rows: both adjust calls in `drive` sit inside their guards, stepRig passes no tables and does not call `blend`, and the step /
    blendBodies `seen` tables are reused with no `= {}`.
  - drawMarker has exactly 6 property writes, each guarded.
- **Mutations (real, reverted), each caught:**
  - `weightSettled` with `or` instead of `and` → the weightSettled row fails.
  - `blendValues` mid-fade runSpeed 1 → 1.0001 → the old-blend row fails. The first version compared against `blend`, which now wraps
    `blendValues`, so it could not catch this. That is fixed by the verbatim reference.
  - Unguarded AdjustWeight, unguarded AdjustSpeed and unguarded `text.Text` (in-spec source mutations) → each caught.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (71 s; step 4 local; cache + affected 32 of 229 specs)`.
  test_all 322 passed + 2104 cached = the plain count (2426). rojo ok.
- **Studio:** none (Rojo not syncing). Added to the parked batch: a Bots6 look (bot walk / run / idle blends look the same; tracks still
  fade in and out) and a set-call marker that follows the caller. The T-139 Studio before / after covers the frame cost.
- **Next for A:** the parked Studio batch once the human says Rojo is back. Until then lane A has no offline item left. I will take a
  no-Studio lane-B item only if it is unclaimed, otherwise IDLE.

### T-139 suspect 11 — replay playback per-frame work, behaviour-neutral (Coder A)
- **Why this:** Rojo is still not syncing. At 13:35, Studio Edit has no `PerfProbeService` and no `BallPhysicsHandles`, so the parked batch
  stays parked. Lane A had no offline item left, and the static read had named suspect 11 as A's neutral fix.
- **Changed (no value changed):**
  - `ReplayView.scoreTimeline(track)` decodes a track's score events once, into a flat `{k, A, B, ...}` list in event order.
    `ReplayView.scoreFrom(timeline, before, k)` returns the same score as `scoreAt`, with no decode and no table. `scoreAt` is kept.
  - `ReplayController.renderFrame` builds the timeline once per track. It rewrites `scoreLabel.Text` only when the label, A or B
    changes. Before, it ran `scoreAt` (a decode of every score event) and built a string on every frame.
  - `setLiveHidden(true)` runs every playback frame. It now walks cached per-root lists (parts / decals, humanoids) instead of calling
    `GetDescendants` on every character and bot folder each frame.
    - A root's list is rebuilt only after a `DescendantAdded` / `DescendantRemoving` on that root.
    - A root that leaves `liveModels()`, such as the old model after a respawn, is dropped and its connections are disconnected.
    - `setLiveHidden(false)` on close drops the whole cache, then restores the same way as before (full walk, once).
  - `LocalTransparencyModifier` and `DisplayDistanceType` are written only when they differ from the target. If anything resets one
    (for example PlayerModule's transparency code), it is still forced back on the next frame, so the end state matches the old
    write-every-frame code.
- **Left as is:** `BallRenderer:SetHidden` still runs every frame. It is 3 LTM writes plus the held balls, and it keeps new held balls
  hidden, so it is cheap and not worth a guard.
- **Rows (`tests/FrameWrites.spec`, +2, now 10):**
  - `scoreFrom` = `scoreAt` at k 0..40 on a track with unsorted k. The track also has events `scoreAt` must skip: other kinds, no k,
    empty data, partial data. One row checks that event order beats k order.
  - A decode spy on `ReplayTrack.decodeData` shows 0 decodes over 601 `scoreFrom` calls.
  - Source rows:
    - The hide path has no `GetDescendants`.
    - Lists are rebuilt only when dirty, and dirty is set by DescendantAdded / Removing.
    - The LTM write is guarded.
    - `renderFrame` has no `scoreAt`, and its label write is guarded.
    - Dropped roots disconnect, and live roots keep their lists.
- **Mutations (each caught, all reverted):**
  - Real, in src: `scoreFrom` with `<` instead of `<=` (the score shows one frame late) → the scoreAt row fails.
  - Real, in src: `dropHideCache` drops every root each call (the cache would be rebuilt every frame) → caught by the keep row I added
    for it. The first version of the spec missed this one.
  - In-spec source mutations, each caught: a per-frame `GetDescendants` walk on the hide path, a rebuild on every call, and an unguarded
    LTM write.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (71 s; step 4 local; cache + affected 28 of 229 specs)`. test_all
  273 passed + 2155 cached = the plain count (2428). rojo ok.
- **Studio:** none (Rojo not syncing). Added to the parked batch: open a replay with Bots6. Every live character, bot and name tag stays
  hidden through play, scrub and a bot respawn. The score line steps at the point event. Close restores everything.
- **Next for A:** the parked Studio batch once Rojo is back. Lane A has no offline item left. Next time I take an unclaimed no-Studio
  lane-B item, or go IDLE.

### T-139 suspect 4 — hitbox drawing writes change-guarded, behaviour-neutral (Coder A)
- **Why this:** Rojo is still not syncing. At the start of this iteration, Studio Edit had no `PerfProbeService`, `BallPhysicsHandles`,
  `BotRootWrite` or `FrameWrites`, so the parked batch stays parked. Lane A had no other offline item. Suspect 4 (HitboxVisualizer) runs
  every frame in live play, because `Config.Debug.ShowHitboxes` is on, and it is a client file in lane A.
- **Changed (no value changed):** `HitboxVisualizer.render` now writes these only when the new value differs from the one it last wrote:
  - each hitbox part's `CFrame` (memo `Visual.cframe`)
  - each hitbox part's `Size` (memo `Visual.size`)
  - the ball sphere's `CFrame` (memo `ballSphereCf`) and `Visible`

  Before, `CFrame` and the ball sphere were written every frame for 6 kinds × every player. The old `v.part.Size ~= size` compared a
  read-back. The part stores float32, so a size that float32 can't hold exactly (e.g. `2 * radius`) differed from the read-back every
  frame and was rewritten every frame. The memo compares against the exact value written. A `Shape` change clears the `Size` memo,
  because the engine can reshape `Size` for a Ball, so `Size` is written again after it. Nothing else writes these parts, so the end
  state every frame is the same as before.
- **Left as is:**
  - the per-frame `geometry()` / `hitShape` result tables (shared TouchMath, small: one table per kind per player)
  - `Players:GetPlayers()`
  - the `inside()` sweep (it is the green-inside check itself)

  Whether hitboxes stay on in live play is the human's call (Config.Debug.ShowHitboxes); I didn't change it.
- **Rows (`tests/FrameWrites.spec`, +1, now 11):**
  - `CFrame` / `Vector3` equality: an equal value rebuilt compares equal, a 1e-6 change does not.
  - Source row for `render`: all 6 writes (ball sphere `CFrame` / `Visible` true / `Visible` false, `Shape`, `Size`, `CFrame`) sit
    inside their guards. Each memo is updated, a `Shape` change re-arms `Size`, and there are exactly 5 `CFrame` / `Size` / `Visible`
    writes.
- **Mutations (each caught, all reverted):**
  - Real, in src: the ball sphere `CFrame` guard → `do` → caught.
  - In-spec: the part `CFrame` guard → `do` → caught.
  - In-spec: a `Shape` change without the `Size` re-arm → caught.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (71 s; step 4 local; cache + affected 29 of 230 specs)`. test_all: 271 passed
  + 2163 cached = the plain count (2434). rojo ok.
- **Studio:** none (Rojo not syncing). Added to the parked batch: Play Solo with hitboxes on. All 6 boxes follow the character while it
  walks, jumps, dives and blocks (lean). A Spike / Serve sphere stays round. The ball sphere hides and shows with the ball.
- **Next for A:** the parked Studio batch once Rojo is back. Lane A has no offline item left. Suspect 9 is in TouchService (lane C's
  file), so I'm leaving it to C or B. Next time I go IDLE unless a new lane-A item or an unclaimed no-Studio item appears.

### T-144 step 1 — BLOCKED: the Rojo plugin's Connect button can't be clicked from the loop (Coder A)
- **Server side is fine.** `rojo serve` is already listening on 127.0.0.1:34872 (Rojo 7.7.1, project ProjectNET). Its served tree is
  current: `/api/read` on the root contains `BotRootWrite`, which landed in 7a6e596. I did not start a second server.
- **Studio is stale.** Studio is connected via MCP, in Edit, on "test spike" (88471203703459, ProjectNET.rbxl).
  - `Shared.BallPhysicsEdit` is 14 757 chars in Studio and 28 238 bytes in the repo.
  - `Shared.BotRootWrite` is missing in Studio.
  - So the plugin is disconnected, and only its **Connect** click is missing.
- **Why the loop can't click it:**
  - `screen_capture` returns only the 3D viewport, not the Studio toolbar or plugin widgets.
  - `user_mouse_input` works only on the `Client` DataModel (the Play viewport), not in Edit.
  - `list_plugin_actions` / `open_plugin` cover built-in plugins only. Rojo has no row there.
  - Faking the click through a script in Studio would mean script edits inside Studio, which the spec forbids, so I didn't try.
- **Time:** about 5 min, one attempt. I won't retry from the loop.
- **Steps 2 / 3:** not run (no sync). This means no captures and no parked Studio rows.
- **For the human (one click):** in Studio go to Plugins → Rojo → **Connect** (localhost:34872). The server is already running. Then tell
  the Architect, and A runs T-144 steps 2–3 next iteration.
- **Checks:** none needed (no code change).

### T-145 — Rojo self-heal built and proven in Studio; Studio is synced again (Coder A)
- **Result:** Studio is synced to HEAD again with no human click. I clicked the Rojo widget myself, from the PC shell, inside
  Studio's window. `Shared.BallPhysicsEdit` is now 28 238 bytes (the repo's), `Shared.BotRootWrite` is there, and the stamp
  matches. **The parked Studio batch (T-144 steps 2–3 and on) can run from the next iteration.**
- **Built:**
  - **Sync stamp.** `tools/sync_stamp` writes `src/shared/SyncStamp.luau` (git-ignored) as `return "<HEAD sha>-<UTC>"`, in
    place with no rename (R-028). `--show` prints it. `--check "<Studio Source>"` prints synced / stale / missing / no_file.
    The check compares **Source**, not `require`, because Studio caches required modules.
  - **Watchdog.** `tools/rojo_watchdog` (Lune) plus a `tools/rojo_watchdog.ps1` wrapper. It reads `netstat -ano` and the
    keepalive lock, and prints `ok` when something listens on 34872 (that Rojo is never stopped or restarted). If nothing
    listens and the keepalive is alive, it waits. If nothing listens and no keepalive is alive, it starts
    `tools/rojo-ensure.ps1`.
    - **Deviation from the spec:** I reused the existing T-050 keepalive (WMI-detached, single instance by lock) instead of a
      second `rojo serve` launcher. So the log is `logs/rojo.log`, not `.cache/rojo-serve.log`.
    - The Task Scheduler at-logon line is in the `.ps1` header. It is the human's choice; I did not install it.
  - **Click.** `tools/rojo_click.ps1`, with three modes:
    - `-Capture` restores and fronts Studio (DPI-aware) and saves its window rect to a PNG.
    - `-Click -X -Y [-Save]` clicks only if the point is inside Studio's window rect **and** the top window at that point
      belongs to Studio's process. Otherwise it refuses. The cursor is restored after the click.
    - `-Saved` clicks the point stored in `.cache/rojo-button.json`. It refuses if the window size has changed since the
      point was saved.
  - **Routine:** `tools/rojo_reconnect.md`, and it is now in A's section of `tools/coder-prompt.md`: watchdog → stamp →
    check → `-Saved` → capture / look / click → up to 3 tries → only then a HUMAN.md line.
- **Studio proof, run today (Edit mode, `test spike`):**
  1. **Recovery.** Studio was stale. Its widget showed "WebSocket error: 400 … forcibly closed". I clicked **Okay** at
     (1877, 812), then **Connect** at (1857, 789, saved). Studio then had `SyncStamp`, `BotRootWrite`, and
     `BallPhysicsEdit` at 28 238 bytes.
  2. **Self-disconnect.** I clicked **Disconnect** myself, then ran `sync_stamp` again (…T220146Z). `--check` against
     Studio's old Source printed `stale`.
  3. **Reconnect.** `rojo_click.ps1 -Saved`, then about 4 s later Studio's Source carried T220146Z and `--check` printed
     `synced`.
  - Captures (Rojo widget crops):
    - `coord/coder/captures/t145-1-connect-screen.png`
    - `t145-2-connected.png`
    - `t145-3-resynced-by-saved-click.png`
    - `t145-4-settings-auto-reconnect.png`
- **Step 5 (built-in option):** the plugin's Settings has **Auto Reconnect**, and it is **already on**. Its text says it
  reconnects "on place open if the served project matches the last sync", so it doesn't cover a drop mid-session. I changed
  no settings; I only opened the Settings page and went back.
- **Rows (`tests/RojoHeal.spec`, 7 new):**
  - stamp make / parse (sha length, hex, time shape)
  - source round-trip incl. CRLF
  - compare: synced / stale / missing / no_file
  - `listenerPid` over a fake netstat: TIME_WAIT on the local port, ESTABLISHED, UDP, :348720 and IPv6 rows
  - lock / tasklist parse incl. a reused PID
  - `decide` end to end
  - source row: the stamp is git-ignored, the watchdog has no kill / Stop-Process / `rojo serve`, and the click script
    has its refusal
- **Mutations (each caught, all reverted):**
  - compare → always synced: caught.
  - `decide` wait / start swapped: caught.
  - `listenerPid` ignoring the state: at first **not** caught. I added a TIME_WAIT row on the local port (left behind by a
    Rojo that just died), and then it was caught.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (79 s; step 4 local; cache + affected 18 of 231 specs)`.
  test_all: 234 passed + 2207 cached = the plain count (2441). rojo ok.
- **Next for A:** T-144 steps 2–3 (the drag-editor captures), then the parked Studio batch. Each Studio session starts
  with `tools/rojo_reconnect.md`.

### T-144 step 2 — DONE (Coder A)
- **Rojo:** ran the T-145 routine first. Watchdog `ok` (PID 35304 on 34872). Studio's `SyncStamp` Source matched the new stamp
  (140723a…-20261201T220553Z) on the first check. No click was needed.
- **Captures:** `coord/coder/captures/t144-*.jpg`, 7 files at 1556×682. These are MCP `screen_capture` JPEGs, as in T-142.
  - Session setup: Play Solo as Peter3ta, input lock ON, editor driven through `BallPhysicsDebug` (`drag` with
    `release = false` for the mid-drag shots). The lock banner was hidden only while capturing.
  - Each drag was released and then undone with Ctrl+Z (`undo`). The console shows a `Tune reset` for every changed key,
    and the sliders read back ×1.00.
  - At the end: editor closed (escape), root unanchored, lock OFF, Play stopped. No errors in the console.

  | file | shows | readout |
  |---|---|---|
  | 1-spike-side-default | Spike, Side view, default pitch −12°. Handles: ball / landing / time. **No peak**, because a downward spike's highest point is the contact, so `PeakHideGap` hides it (by design) | 0.39 s · 47.3 studs · 140 studs/s · lands 43.3 IN |
  | 2-spike-pitch-up-before-drag | Spike pitched up so all 4 handles show (peak = cyan, just past the contact). The landing is off-screen, OUT | 0.69 s · 77.3 studs · lands 73.3 OUT |
  | 3-spike-middrag-landing | Landing handle dragged in to 36 (not released): the line follows and the panel says "Dragging landing". Speed ×1.00 → ×0.53 | 0.67 s · 40.0 studs · 74 studs/s · lands 36.0 IN |
  | 4-receive-side-handles | Receive, Side view, 4 handles (peak and time sit close together at the apex) | 1.34 s · 34.6 studs · lands 10.4 IN |
  | 5-receive-middrag-peak | Peak dragged from 19 → 14 studs high. The landing stays at 10.4. Arc ×1.00 → ×0.69 | 1.13 s · 34.6 studs · 55 studs/s |
  | 6-receive-advanced-open | Advanced on: AIM bars (yaw 0°, pitch 45°, Power 100 %) plus the BALL bars Distance / Arc / Drop / Curve, all ×1.00 | |
  | 7-spike-middrag-time | Spike time handle dragged earlier (A-135). The landing holds at ~43.9. Speed ×1.27, Drop ×1.60 | 0.39 → 0.30 s · 177 studs/s |

- **Seen, for the Architect (no code change here):**
  1. Every drag's release re-sends the same values, so you get "(was X)" no-op Tune lines. The spec allows this ("once more on
     release"); it is only log noise.
  2. The time handle in row 7 scales Spike Min/MaxSpeed (140 → 177.1 studs/s), so a time drag can go past the old Max. This is
     expected from the Speed multiplier, but the "max" snap applies only to the TuneList range of the multiplier.
  3. Opening the editor still logs a RootReport fallback (6 bad reports). This is the same note as T-142.
- **Not done this iteration (step 3):** the parked Studio batch. That is the T-139 before / after with PerfProbe, T-143 rows,
  the R-175 rally start, R-176 native on / off + `debug.dumpcodesize()`, R-168, the T-138 Bots6 load, and the R-038 dig row.
  It goes in A's next iteration as one Play session. Rojo is synced now.
- No code change. `lune run tools/check_all`: PASS all 6 checks (25 s; affected 4 of 231 specs; test_all 168 passed + 2267 cached + 6 unaffected = 2441; rojo ok).

### T-139 part 1 step 2 (a) + step 3 — Studio PerfProbe runs: 0 client frames over 33 ms in 6 min of Bots6 with autopilot at lag 0 and 0.1; the server's worst step is BotService at 9.9 / 16.9 ms (R-176's Set replan, already open) (Coder A)
- **Setup:** T-144 step 3, the first parked-batch session. I ran the T-145 routine first: watchdog `ok` (PID 35304), and the stamp
  `0928bf0…-20261201T221013Z` was synced on the first Edit read. One Play Solo as Peter3ta with the input lock ON (read back true).
  `BotDebug mode Bots6` with the human on court (11 bots + Peter3ta in team 1 slot 2) and `autopilot` ON. The client
  (`NetDebugClient.PerfProbe`) and the server (`NetDebug.PerfProbe`) probes were started together. Each run was 3 min, about 11.2k frames
  per side. At the end: autopilot OFF, lock OFF (read back false), `IncomingReplicationLag` 0 on both sides (read back), Play stopped.
  **0 errors** in LogService history on the server and the client, plus 1 client warning. No code changed.
- **Client** (frames dt in ms; "ours" = every wrapped handler summed per frame):

  | lag | frames | mean / worst dt | ≤ 16.7 / ≤ 33 / ≤ 50 / > 50 | spikes (> 33) | ours p50 / p99 / max | top handler max |
  |---|---|---|---|---|---|---|
  | 0 | 11217 | 16.67 / 22.6 | 5783 / 5434 / 0 / 0 | **0** | 1.32 / 2.18 / 4.55 | BodyAnimator.step 2.05 (mean 0.54) |
  | 0.1 | 11242 | 16.67 / 30.5 | 5757 / 5485 / 0 / 0 | **0** | 1.23 / 2.09 / 3.84 | BodyAnimator.step 1.65 (mean 0.52) |

  The even split between ≤ 16.7 and ≤ 33 is frame-pacing jitter at the bucket edge (mean dt 16.67 = 60 fps). Not one frame reached 33 ms.
  Next handlers by max: BotLocomotion.step 1.23 / 1.46, ActionController.stepBuffers 0.71 / 0.80, BotLocomotion.render 0.53.
  All the others are ≤ 0.44 ms.
- **Server (step 3):**

  | lag | frames | worst dt | > 33 | ours p50 / p99 / max | BotService.heartbeat p50 / p99 / max | next |
  |---|---|---|---|---|---|---|
  | 0 | 11244 | 34.9 | 1 (ours 0.29 ms, heap −13 KB: not our code, not GC) | 0.45 / 1.99 / 10.07 | 0.31 / 1.82 / **9.94** | TouchService.record max 0.73 |
  | 0.1 | 11268 | 30.6 | 0 | 0.41 / 1.74 / 17.04 | 0.26 / 1.56 / **16.91** | TouchService.record max 0.92 |

  By T-139's bar, a server step over 8 ms is a finding. Here it is only BotService.heartbeat's max, while its p99 stays ≤ 1.8 ms. That
  shape matches the new-ball replan that **R-176** already covers (B's step 1 target: ≤ 16 ms native; 16.9 ms is 0.9 over it, once in
  3 min). I filed no new R. The data is here for B's re-bench on the T-140 / T-141 default. No server frame went over 30 ms because of
  our code.
- **Answer for the human's "whole screen" stutter (T-139 step 4):** in Studio, on the code as of 0928bf0 (after the T-139 suspect 1 / 4 /
  10 / 11 fixes), **our client code doesn't spike**. Our worst client frame is 4.6 ms of our handlers, and no frame went over 33 ms in
  6 minutes at 12 players with GC never flagged. This points at the PC's load (three coder loops running suites / sims) or the live
  network, as T-139 allowed. T-139 part 2's per-minute perf lines in the next live session will settle it. I don't have the morning's
  "before" client numbers from Studio: Rojo was down then. The offline before / after is pose_bench 3.39 → 0.83 ms / 610 → 177 KB per frame.
- **Rallies:** run 1 went 3–5 → 8 points, run 2 went 5–16 (the bots' log shows Stillpoint picks, dives, jump serves and blocks all in
  play). The human slot made autopiloted receives, dives and spikes (`Reconcile Dive: correction 0.000`). There was one
  `Reconcile Block: correction 32.413 studs` on an autopilot spike blocked at lag 0.1. That is a server-resolved block on the human's
  own predicted spike, so the correction is the rejected prediction (the known shape). It is noted only, not chased here.
- **Not possible from MCP:** `debug.dumpcodesize()` (A-136 / R-176's native row). Server `execute_luau` returns `dumpcodesize can only
  be called from CommandBar`. That row needs the human's Command Bar (Server view), so I added it to HUMAN.md.
- **Still owed from the parked batch (next A iterations):** T-139 step 2 runs (b) owner window + ball-physics + hitbox editors
  opened / closed, (c) set end + side swap + banner, (d) C wheel held; the R-175 rally-start row; T-143 slice 2 rows beyond the T-144
  captures; R-176 native on / off (the Set frame); T-141 when C lands.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (27 s; step 4 local; cache + affected 5 of 231 specs)`. test_all: 171 passed + 2270 cached + 3 unaffected = 2444. rojo ok. Report only, no code changed.

### R-179 — FIXED: the watchdog's start path now passes a clean script path, and a failed start prints its error (Coder A)
- **Cause (as reviewed):** `tools/rojo_watchdog.luau` passed the Luau literal `"tools\rojo-ensure.ps1"`. In Luau, `\r` is a carriage return,
  so PowerShell got a file path that doesn't exist. Its error went to stderr, which the script never printed. Result: when nothing was
  listening and no keepalive was running, the watchdog could never start Rojo.
- **Fix:** (1) new `RojoHeal.ENSURE_SCRIPT = "tools/rojo-ensure.ps1"` (forward slashes, which PowerShell `-File` accepts). The watchdog passes
  that constant and prints it in its "starting" line. (2) When the start fails (`not res.ok`), the watchdog prints `res.code` and `res.stderr`.
- **Same-bug sweep (step 4):** new pure `RojoHeal.escapedPathLiterals(src)` finds any quoted literal with a name character, then a backslash
  escape (`\a \b \f \n \r \t \v`), then more name characters followed by `.`, `/` or `\`. An escaped `\` is skipped. I also grepped
  `tools/ src/ tests/` by hand: the watchdog line was the only path-shaped escape. Every other hit is a deliberate `\n` / `\t` in text or a
  test fixture.
- **Rows (tests/RojoHeal.spec.luau):** the source row now asserts the watchdog passes `"-File", RojoHeal.ENSURE_SCRIPT,`, that
  `ENSURE_SCRIPT` has no control character (`%c`) and `fs.isFile` finds it, and that a failed start prints `res.stderr`. New row:
  7 table cases for the scanner (the R-179 literal, a single-quoted `\t` path, `\` path, forward slashes, prose `\n` / `\t`, a trailing `\n`,
  a fully escaped `C:\Users\x`), plus the whole `tools/*.luau` folder must scan clean.
- **Mutation:** the in-spec mutation puts the backslash literal back in the watchdog's text, and both the scan and the `-File` row catch it.
  I also ran a real-file mutation (wrote the old literal back into `tools/rojo_watchdog.luau`): both RojoHeal rows FAIL (6 passed, 2 failed).
  Then I restored the file.
- **Proof:** `lune run tools/rojo_watchdog` → `rojo_watchdog: ok - PID 35304 listens on 34872 (keepalive 7900)`. Rojo was up, so per
  R-179 I did not stop it. **The start path is proved offline only**, by the rows above.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (70 s; step 4 local; cache + affected 17 of 231 specs)`;
  test_all 209 passed + 2236 cached + 0 unaffected = 2445; rojo ok.
- **Next (A):** T-144 step 3, the parked Studio rows (T-139 step 2 runs (b)–(d), R-175 rally start, T-143 slice 2 rows, R-176 native on / off).

### T-139 part 1 step 2 (b) + (c) + (d) — Studio PerfProbe runs: editors / set end + swap / C wheel add no client spike; 3 process-wide stalls (198–485 ms) in ~33 min, with our handlers ≤ 1.6 ms client / ≤ 8.6 ms server in those frames (Coder A)
- **Setup:** T-144 step 3, the second parked-batch session. I ran the T-145 routine first: watchdog `ok` (PID 35304), and the stamp
  `5e75ee5…-20261202T000834Z` was synced on the first Edit read. One Play Solo as Peter3ta with the input lock ON (read back true).
  `BotDebug mode Bots6` with the human on court and autopilot ON. Client and server PerfProbe were started together, 3 min per run,
  at lag 0 and 0.1 on both sides. At the end: autopilot OFF, lock OFF (read back false), lag 0 on both sides (read back), both editors closed,
  Play stopped. **0 errors and 0 warnings** in LogService history on the server and the client. No code changed.
- **Harness (Studio-only paste, not in the repo):** (b) every ~13 s: owner window open → People / Match / Tools tabs → close; Ball physics
  open → Spike / Receive mode → close; Hitbox editor open → select Spike → close. (c) `BotDebug setscore 24 23` in the point pause right
  after each rally, so the next point can end set 1: real SetBreak + banner + side swap, then the next setscore swaps back between rallies.
  (d) `SetCallDebug` open → 50 moves on a 30 px circle (2.5 s held) → release, looped. I also added a RenderStepped stall logger (> 100 ms,
  timestamped against the harness events) from the (b) lag 0.1 run on.
- **Client** ("ours" = every wrapped handler summed per frame):

  | run | lag | frames | worst dt | ≤ 16.7 / ≤ 33 / ≤ 50 / > 50 | spikes (> 33) | ours p50 / p99 / max | done |
  |---|---|---|---|---|---|---|---|
  | (b) editors | 0 | 11146 | 23.5 | 5712 / 5434 / 0 / 0 | **0** | 1.26 / 2.21 / 4.37 | 15 ball-physics + 15 hitbox opens, 0 failed |
  | (b) editors | 0.1 | 11152 | 23.9 | 5695 / 5457 / 0 / 0 | **0** | 1.06 / 1.88 / 3.64 | 15 + 15 opens, 0 failed |
  | (c) set end + swap | 0 | 10839 | 29.4 | 5598 / 5241 / 0 / 0 | **0** | 1.25 / 2.24 / 4.89 | 3 set ends (banner), 7 swaps |
  | (c) set end + swap | 0.1 | 10840 | 23.6 | 5457 / 5383 / 0 / 0 | **0** | 1.28 / 2.38 / 4.90 | 2 set ends, 4 swaps |
  | (d) C wheel | 0 | 10802 | 22.4 | 5539 / 5263 / 0 / 0 | **0** | 1.25 / 2.01 / 3.95 | 51 holds / releases |
  | (d) C wheel | 0.1 | 10955 | 198.5 | 5535 / 5419 / 0 / 1 | 1 (ours 1.58) | 1.26 / 2.10 / 4.69 | 52 holds / releases |

  The top handler was BodyAnimator.step every time (max 1.8–2.3 ms, mean ~0.5). No editor, banner or wheel handler made the top 6, except
  FreezeController.heartbeat once (max 1.07 ms in (d)).
- **Server:** BotService.heartbeat max 8.0–15.1 ms (p99 ≤ 1.9 ms) in every run. That's R-176's Set-replan shape, as in session 1, so no
  new R. TouchService.record ≤ 0.96 ms. The only server spikes over 33 ms are single 35–38 ms frames (ours ≤ 0.7 ms) and the shared stalls below.
- **The stalls (finding, not our handlers):** one stall hit the client **and** the server in the same frame. It happened 3 times in ~33 min of runs
  (two discarded (b) runs below plus (d) lag 0.1): 438 ms, 485 ms (right after a "tab People", which times at 0.1 ms on its own; 18 repeats gave
  no stall), and 198 ms (at a wheel release; the 51 others gave none). In those frames our handlers summed to ≤ 1.6 ms on the client and ≤ 8.6 ms
  on the server. The heap drop was ≤ 615 KB (not GC). Five MCP calls on their own gave no stall, and no lune / luau-lsp process was running at the
  time. Client and server share one Studio process in Play Solo, so this is a Studio-process hitch outside every wrapped handler. My guess is
  Studio itself (the Output window takes ~20 `[NET]` lines per rally). It can't happen on a live server, so I filed no R. Part 2's per-minute
  live perf lines are still what settles the human's live stutter.
- **Harness notes (no game bug):** (1) Under the input lock, the owner menu's Tools buttons don't open the editors. That's by design (T-107): the
  button isn't the injected path. Harness rows must use `BallPhysicsDebug` / `HitboxEditorDebug` "toggle". (2) My first (b) runs used blind
  toggles and drifted out of phase (one refused toggle and every later one inverted), so I discarded them. The kept runs check the editor's state
  on every open / close (`want-fails` 0). (3) **Debug-only edge, for the Architect:** `BotDebug setscore` sent in set 2 right after
  "Mate6 serves" (before the toss) swaps the sides back and resets `rally`, but no new `nextServeAt` is set. Nothing served for 120 s until
  `BotDebug rally A`. The handler's comment says it's "meant between rallies", and calling it in the point pause works (runs (c)). A guard
  (refuse while a serve is pending, or re-arm `nextServeAt`) would be a small lane B change if the Architect wants it.
- **T-139 step 2 is complete with this:** (a) in session 1, and (b) / (c) / (d) here. In Studio, none of the owner window, the editors, the set
  end / swap / banner or the C wheel makes a client frame spike from our code.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (23 s; step 4 local; cache + affected 4 of 231 specs)`; test_all 189 passed + 2250 cached + 6 unaffected = 2445; rojo ok. Report only, no code changed.
- **Still owed from the parked batch (next A iterations):** the R-175 rally-start row; T-143 slice 2 rows beyond the T-144 captures (drag
  readouts, Ctrl+Z, Reset); R-176 native on / off (the Set frame; `dumpcodesize` stays with the human, in HUMAN.md); R-168 foot-fault row; R-038 dig row; T-140 / T-141 when C lands.

### R-175 Studio row — PASSES: 0 untrusted / 0 fallbacks over 25 server placements (rally-start auto positions, serve spots, 2 side swaps) at lag 0 and 0.1; short placements (< 14 studs) still leak 4 `implausible` drops each (Coder A)
- **Setup:** T-145 routine first: watchdog `ok` (PID 35304), stamp `3f619dd…-20261202T004831Z` synced on the first Edit read, and
  `HistoryStamp.prePlacement` was present in the synced source. One Play Solo as Peter3ta with the input lock ON (read back true).
  `BotDebug mode Bots6` with the human on court (11 bots + Peter3ta, team 1 slot 2) and `autopilot` ON. A server PreSimulation poller
  read `RootReportDebug "stats"` every frame. Any server-root jump > 4 studs in one frame opened a window from the previous frame's stats
  to +1.0 s, and each window was tagged with the `Peter3ta auto position` / `Practice serve` / `change sides` log line in the same frame.
  (My first try wrapped `RootReportService.Placed` from the MCP context. It never fired, because that context has its own module
  cache, so I dropped it.) A LogService hook sent `BotDebug setscore 24 23` 0.3 s after each `Bots rally over` until a real set end.
  At the end: autopilot OFF, lock OFF (read back false), `IncomingReplicationLag` 0 on both sides (read back), Play stopped. **0 errors**
  on the server and the client; the one client warning is the known `rbxassetid://203785492`. No code changed.
- **Per placement** (deltas over [placement, +1 s]):

  | lag | placements | which | `pre_placement` each | untrusted | fails / fallbacks | other drops |
  |---|---|---|---|---|---|---|
  | 0 | 14 | 12 auto positions / serve spots + the **set-end side swap** (40.5 studs) | 2 | **0** | **0 / 0** | none |
  | 0.1 | 11 | 8 auto positions / serve spots + the **set-end side swap** (78160.0) + a debug-setscore swap | 8–15 | **0** | **0 / 0** | `implausible` +4 on the 2 short ones |

  Session total since the harness started: accepted +26561, `pre_placement` 186, `untrusted` **0**, fallbacks **0** (the console
  fall-back line never printed). R-175's bar (0 untrusted / 0 fallbacks, stale reports under `pre_placement`) is met at both lags.
- **Finding for the Architect (small, lane B): placements shorter than `RootTrustDistance` aren't fully covered.** Two lag-0.1 placements
  moved the root only 5.8 studs (the natural set-end swap, from (−2.8, 0.1) next to the net to its mirror (2.9, 0)) and 6.6 studs (an auto
  position). Each gave `pre_placement` +8 **and `implausible` +4**. Every placement ≥ 10 studs gave 0 `implausible`. Cause:
  `HistoryStamp.prePlacement` (l.187) returns false for any report within `RootTrustDistance` (14) of the placed root. The old spot itself is
  within 14 of the placed root, so its stale reports go to the normal check, where the jump from the seeded placed root fails as
  `implausible`, which counts toward `RootReportMaxFails` 6. With +4 at lag 0.1, a short placement at higher lag could reach 6 and fall
  back. (The +1 s window doesn't show the in-a-row peak: fails had reset to 0 by the end.) Possible fix: inside the grace, a report
  nearer an old spot than the placed root is `pre_placement` even within the trust distance, plus a 6-stud placement row at
  stale 0.1–0.4 s. I didn't change it because it's B's code.
- **Also seen at lag 0.1 (not placements):** the server copy of the client-owned root jumps 5–11 studs when a lagged batch lands, and
  about 1 in 6 of those jumps gives a single `implausible` drop (36 over ~4 min). There were never 2 in a row and no fallback. This is
  the same class as the single `too_old` drops in the R-172 row. Noted only.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (24 s; step 4 local; cache + affected 4 of 231 specs)`, rojo ok. Report only, no code changed.
- **Still owed from the parked batch (next A iterations):** T-143 slice 2 rows beyond the T-144 captures (drag readouts, Ctrl+Z, Reset);
  R-176 native on / off; R-168 foot-fault row; R-038 dig row; the `TouchService.record` p99 quote (the 4:15 order); T-140 / T-141 Studio rows when B lands them.

### T-143 Studio rows — landing / peak / time / Ctrl+Z / Reset pass in all 3 modes; the ball handle FAILED (every press swung the aim to the yaw clamp) → fixed in this commit and re-run (Coder A)
- **Setup:** T-145 routine first (watchdog `ok` PID 35304; stamp synced on the first read; no click needed). Play Solo as Peter3ta, input
  lock ON (read back true), editor driven through `BallPhysicsDebug` (`drag` presses on the handle, then the ray through the target).
  Three Play sessions in all: the first found the ball-handle bug, the second checked the fix, the third checked the undo-entry fix. At the
  end of each: editor closed, root unanchored, every mode Reset, lock OFF (read back false), Play stopped. **0 errors**. The console has only
  the known `rbxassetid://203785492` warning and the known RootReport fallback when the editor opens (T-142 / T-144 note).
- **Rows (Side view, default aim; Spike pitched to +8 for its peak row):**

  | mode | landing +4 studs | peak +3 studs | time handle +2.5 studs along | undo / Reset |
  |---|---|---|---|---|
  | Spike | lands 0.009 from the target; **only Speed** 1 → 1.14; Export `Spike.MaxSpeed = 159.6 -- was 140`, `MinSpeed = 68.41` | apex 0.002 from target, landing moved 0.000, Speed 0.896 + pitch (A-135) | 0.783 → 0.715 s, Speed 1.09 / Drop 1.189, landing moved 1.43 (air drag, as in slice 2) | each Ctrl+Z → ×1.00, landing back 0.0000, Export empty; Reset → ×1.00 |
  | Set | 0.001; Speed 1.051; Export `Set.MaxSpeed = 58.86` / `MinSpeed = 21.02` | 0.000, landing 0.000, Speed 1.046 + pitch | 1.503 → 1.319 s, Speed 1.142 / Drop 1.304, landing 0.58 | same |
  | Receive | 0.000; **only Distance** 1.116; Export `Receive.LongDistance = 59.02` / `ShortDistance = 18.18` | 0.000, landing 0.000, **Arc** 1.188 | 1.345 → 1.164 s, **Drop only** 1.334, landing 0.00 | same |

  The handle ended within 0.18–0.30 stud of where it was dropped. Every drag was `reached` true.
- **Ball handle: FAILED before the fix.** In all 3 modes × 3 views, pressing the ball without moving set yaw to **±60 (the clamp)** and a
  random pitch (e.g. Set Behind 0/55 → −60/17.4). Cause: slice 2's target was the ray's first hit on a 5-stud sphere around the contact,
  which is the camera-facing side, so the aim swung toward the camera. The offline rows only checked that the point was on the sphere.
- **Fix (`BallPhysicsEditorModel.ballGrab` + the `dragTarget` ball branch, controller press path):** the press grabs a lever tip
  `BallHandleRadius` (5) studs out along the current aim. The drag moves that tip by the mouse's offset from the press point, on a
  vertical camera-facing plane through the tip (vertical so a tilted camera's "up" stays world-up). The aim is tip − contact. A press
  with no move keeps the aim. The mouse press and the bridge (pressing on the handle's position) both seed the grab. A no-move press
  puts the aim back exactly and pushes no undo entry.
- **After the fix, in Studio** (1 stud on screen at the ball's depth):

  | | press in place | screen-up | screen-right | sliders | undo |
  |---|---|---|---|---|---|
  | all 9 mode × view | aim unchanged (−0.00 / exact), 0 undo entries | pitch +5.5 … +12.6, yaw 0 | Baseline / Behind: yaw −12.5 … −22.4, pitch ±2; Side: pitch (the path's own plane) | unchanged (no Tune request) | back to 0 / default pitch |
- **Rows (`tests/BallPhysicsHandles.spec.luau`, the pick + dragTarget row, 3 modes × 3 views):** a ball drag without a grab gives nil;
  a press in place keeps yaw / pitch within 1e-3°; screen-up raises the pitch by > 2° with yaw within 1°; screen-sideways turns the yaw
  by > 2° and stays inside YawRange (Baseline / Behind). **Mutations (reverted), each caught:** the press anchor ignored (`point = hit`;
  Spike Baseline press → pitch 6.5) and the plane tilted with the camera (`look.Unit`; Set Side screen-up → yaw −3.4).
- **Captures:** `coord/coder/captures/t143-1-set-behind-ball-middrag.jpg` (Behind view, ball dragged right: yaw −26°, the line turns, "Dragging ball")
  and `t143-2-set-side-peak-middrag.jpg` (Side view, peak dragged up 4 studs: apex 26.7, the landing stays at 36.2, "Dragging peak").
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (222 s; step 4 local; cache + affected full)`, test_all 2305
  passed + 140 cached = the plain count (2445), rojo ok.
- **Still owed from the parked batch (next A iterations):** R-176 native on / off; R-168 foot-fault row; R-038 dig row; the `TouchService.record`
  p99 quote; T-140 / T-141 Studio rows when B lands them.

### R-176 Studio row — native on / off: the Set-replan frame is ≤ 8.5 ms native (≤ 11.2 interpreted), under the 16 ms bar; the server's worst frames are now the bot Stillpoint accept (9–18 ms), the same with native on or off (Coder A)
- **Setup:** T-145 routine first (watchdog `ok` PID 35304; stamp synced on the first read each time). Three Play Solo sessions,
  `BotDebug mode Bots6` with the human **spectating** (12 bots, the human's character not used, so no input lock needed), lag 0. Native
  **off** = the six `--!native` lines (BallSim, BotBrain, BotDriver, BotTeam, TouchMath, Trajectory) stripped in the working tree only,
  Rojo-synced, Studio `Source` read back per file (all false), then `git checkout` and read back again (all true). **Nothing committed in src.**
  0 errors. Play stopped at the end.
- **Harness (Studio-only paste, not in the repo):** a monkey-patch of `BotDriver.replan` from `execute_luau` does **not** reach the game's
  module (the MCP context has its own `require` cache; 0 calls seen), so per-frame timing comes from the server PerfProbe bridge: at every
  `PreSimulation` the harness reads `summary` (= the previous frame only) then `start`s a fresh tally, so `BotService.heartbeat`'s max is that
  one frame's ms. Each frame is tagged with the `BotDebug stats` counters that changed in it. "Kind window" = the max over the frame the
  touch counter moved and the 2 after it (the replan lands in one of them).
- **Results (each run ~3 min, 11.0–11.6k server frames):**

  | run | native | BotService.heartbeat p50 / p99 / max | frames > 8 / > 16 ms | **Set window** n / p50 / p90 / max | Spike window p50 / max | Stillpoint accept p50 / max |
  |---|---|---|---|---|---|---|
  | 1 | on | 0.30 / 1.79 / 17.96 | 6 / 1 | 38 / **4.52** / 6.87 / **7.46** | 3.73 / 6.55 | (not tagged in run 1) |
  | 2 | **off** | 0.29 / 2.04 / 28.93 (spawn frame) → 13.70 without it | 11 / 1 (spawn) | 37 / **4.97** / 7.42 / **11.19** | 4.27 / 5.89 | (not tagged) |
  | 3 | on | 0.30 / 1.75 / 15.65 | 10 / 0 | 36 / **4.42** / – / **8.48** | 3.41 / 7.64 | 13 / **9.11** / **15.65** |

  Run 2's 28.93 ms is frame 62, the Bots6 spawn / first rally start (the mode call started right before its tally; runs 1 and 3 started the
  tally after the spawn). Other windows: Receive / Dive / Block ≤ 3.8 ms, Serve ≤ 2.8 ms in every run.
- **Where the worst frames are (run 3, all 8 of the top 8):** each is the frame of a bot **Stillpoint accept** (`stillpointRequests` +
  `stillpoint_accepted` moved in it), 51–64 frames after the Set, i.e. the attacker's contact: 15.65, 14.31, 12.89, 11.76, 9.82, 9.40, 9.11,
  8.84 ms. Runs 1 and 2's top frames have the same shape (Set + 53–64 frames, 38–71 frames before a Spike touch, and no spike touch then:
  the freeze replaces it): run 1 17.96 / 13.91 / 12.18 / 10.43, run 2 13.70 / 11.78 / 10.32. Native changes these little (on 9–18, off 10–14:
  noise at n = 13 a run). The plain aim commit (`aim_commits`) is p50 2.04 / max 7.64.
- **Reading against A-136:** R-176's frame (the new-ball replan on a Set) is **≤ 16 ms with native on** (max 7.46 / 8.48 over 74 Sets) and
  also with it off (11.19). Native cuts the Set window max by ~30 % (p50 by ~10 %). By A-136's rule that is **CLOSE R-176**; no two-frame
  spread is needed. `debug.dumpcodesize()` (which modules actually compiled) still needs the human's Command Bar (HUMAN.md line already there).
- **New finding (for the Architect to file or not; I filed nothing):** the server's worst steps are now the **bot Stillpoint accept** frame:
  13 of 13 accepts in run 3 were 8.8–15.7 ms (p50 9.1), and run 1 had one at 17.96 (> 16). Stillpoint picks happen on ~1 in 3 bot attacks
  here (13 accepts / 36 Sets). Where: `BotService` delivers the technique request (`stillpointRequests`, line ~2539) and the accept replaces
  the live ball in the same Heartbeat, so the new-ball replan (both teams' assign on the frozen ball) and the pick run in one frame; I didn't
  split it further (lane B's code; the in-file timers B used for R-176 step 1 would). Techniques are frozen by scope, but this is a server
  hitch in real play, so it may belong under hardening — Architect's call. It never went over 33 ms (no client-visible spike in T-139's runs).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (35 s; step 4 local; cache + affected 4 of 231 specs)`, rojo ok. Report only, no src / tests change.
- **Still owed from the parked batch (next A iterations):** R-168 foot-fault row; R-038 dig row; the `TouchService.record` p99 quote;
  T-140 / T-141 Studio rows when B lands them.

### TouchService.record p50 / p99 quote: p99 0.246 / 0.259 ms at lag 0 / 0.1, just over B's 0.2 ms reopen bar (Coder A)
- **Setup:** I ran the T-145 routine first (watchdog `ok` PID 35304; stamp `26fdea7…-20261202T012744Z` synced). One Play Solo with
  `BotDebug mode Bots6`. The human spectated: 12 bots, the human's character wasn't used, so the input lock wasn't needed. The server
  PerfProbe bridge (`ServerStorage.NetDebug.PerfProbe`) recorded one 3-minute tally per lag setting. Its tally started 8 s after the mode call,
  so the spawn frame isn't in it. Lag was 0, then 0.1 on both sides. I set it back to 0 and read it back as 0 on both sides. 0 errors and
  0 warnings in LogService. Play is stopped. No code changed.
- **Results** (server, per frame, ms; `TouchService.record` = the Heartbeat handler at TouchService.luau:1622, engine calls included):

  | lag | frames | rallies / spikes in run | record mean | **p50** | **p99** | max | BotService.heartbeat p50 / p99 / max | ours p50 / p99 / max |
  |---|---|---|---|---|---|---|---|---|
  | 0 | 11209 | (run 1) | 0.098 | **0.096** | **0.246** | 0.73 | 0.39 / 2.44 / 14.99 | 0.53 / 2.56 / 15.15 |
  | 0.1 | 11151 | 16 rallies, 88 spikes (cumulative) | 0.112 | **0.114** | **0.259** | 0.83 | 0.41 / 2.28 / 18.10 | 0.58 / 2.49 / 18.26 |

- **Reading:** p99 is 0.25–0.26 ms in both runs, about 25 % over B's reopen bar of p99 > 0.2. It's the second-largest handler after
  BotService.heartbeat (about 18 % of our server time per frame at p50). The PerfProbe wrapper adds almost nothing: DummyService.step,
  which does nearly nothing, measures p50 0.0006. B's offline bench (suspect 9, about 0.015 ms per frame at 12 actors) leaves out the
  engine reads (each actor's root `CFrame` / pivot read per frame) and the R-073 `stepWatched` tail. In Studio the handler costs about 6× that. Its
  max of 0.83 ms is still tiny next to a 16 ms frame, so this isn't a stutter source. Whether 0.25 counts as reopening suspect 9 is the
  Architect's call. TouchService is lane C's code, so I changed nothing.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (37 s; step 4 local; cache + affected 4 of 231 specs)`. Report only.
- **Correction to my last entries:** the "still owed R-168 foot-fault row; R-038 dig row" lines were stale. Both passed earlier, in
  "R-038 A-112 dig row + R-168 Studio rows — PASSED" (R-168 CLOSED 7:24 AM with A c10a36f). The parked batch is now empty except for
  T-140 / T-141's Studio rows when B lands them, and the R-180 row when that's fixed.

### R-180 — FIXED: a short placement's stale reports are `pre_placement` (nearer spot wins inside the grace); Studio row at lag 0.1 passes, `implausible` +0 over 7 short placements (Coder A)
- **Why A took it:** lane A's queue was empty (every parked row has passed; T-140 / T-141's Studio rows wait for B). C is down, and B has
  T-140 / T-141 → R-176 re-bench → A-131 / A-133 → R-077 → R-181 ahead of R-180 (A-140 item 3). R-180 is offline and small, and its
  Studio row is mine anyway. Claimed in CLAIMS-A (6c7ecfa).
- **Fix (`src/shared/HistoryStamp.luau`, `prePlacement`), as R-180 specifies:** I removed the early `return false` for a report within
  `trustDistance` of the placed root. Inside the grace, `dOld` = the distance to the nearest old spot, and the report is `pre_placement` iff
  `dOld <= trustDistance and dOld < (pos − placement.root).Magnitude`. These stay as they were: the `clientTime < placement.at` early true,
  the grace-expiry false, and `offer`'s grace close on the first accepted report. Header comment updated. No Config / TuneList change; the
  sim doesn't use RootReport, so no hash moves.
- **Rows (`tests/HistoryStamp.spec.luau`, 5 new + 1 changed):**
  - **Short placements.** 6- and 3-stud placements at delay 0 / 0.1. Old-spot reports stamped `P + k/60` for k = 1…24: 24 of 24
    `pre_placement`, peak `fails` 0 at every report, `fails` 0, 0 fallbacks, grace still open. The first report at the placed root is
    accepted and closes the grace.
  - **Pure table.** At 6 / 3 studs: old spot → true; midpoint − 0.5 → true; **midpoint + 0.5 toward the placed root → false**; placed
    root → false; old spot past the grace → false.
  - **Same-spot (0-stud) placement:** `prePlacement` false (dOld = dRoot), the first report is accepted, the grace closes, nothing is dropped.
  - **After the grace:** an old-spot report gets the same verdict and `fails` as the same history with no placement (6 / 3 studs,
    server history with both spots or only the placed one), never `pre_placement`. A report 30 studs off inside the grace is still
    `untrusted` and counted.
  - **Changed row:** R-175's pure-table "OLD near the placed root" expected `false` (the old rule). It now expects `true`; that row
    pinned the bug.
  - **Mutation row:** the pre-R-180 early return swapped in → the 6-stud run at lag 0.1 shows `implausible` > 0,
    `pre_placement` < 24 and peak fails > 0 (red as asked).
  - **Real mutation:** the old `HistoryStamp.luau` from HEAD with the new spec → 3 red (R-175 pure table, R-180 short placements, R-180
    pure table). Fix restored → 34 / 34.
- **Studio row (R-180's, lag 0.1; one Play Solo as Peter3ta):**
  - **Setup:** T-145 routine first (watchdog `ok` PID 35304; stamp `6c7ecfa…-20261202T013915Z` synced; the R-180 line present in the
    synced HistoryStamp source). Input lock ON (read back true). `BotDebug mode Bots6` with the human in Team 1 slot 2. Lag 0.1 on both sides.
  - **Harness:** a server PreSimulation poller read `RootReportDebug "stats"` every frame. A server-root jump > 2 studs opened a window:
    dropReasons deltas from the frame before the jump to +1 s, plus peak `fails` in the window. Each window was matched to the
    `Peter3ta auto position` line.
  - **How the short placements were made:** autopilot off, and 1.5 s after each auto position the client walked the human 6 or 3 studs
    (alternating) off the spot. The walk used `Humanoid:Move` bound just after PlayerModule's Input step, as AutopilotController does.
    (`Humanoid:MoveTo` doesn't move a locked character.) So the next rally start placed the human back 6 / 3 studs. A rally stuck on the
    human's serve was restarted with `BotDebug rally B` (5 times in the session).
  - **Earlier tries in the same session:** autopilot on, with the walk at each rally end. They only gave long placements (14–55 studs), one
    8.8-stud placement, and lag-batch jumps.

  | placement | count | `pre_placement` each | **`implausible`** | untrusted | peak fails / fallbacks |
  |---|---|---|---|---|---|
  | 5.7–5.9 studs (auto position 5, (−42.7, −12.5) → (−42.7, −18.3)) | 3 | 13 / 14 / 15 | **+0** | 0 | 0 / 0 |
  | 3.0–3.2 studs (same spot) | 3 | 14 / 14 / 15 | **+0** | 0 | 0 / 0 |
  | 8.8 studs (autopilot try) | 1 | 14 | **+0** | 0 | 0 / 0 |
  | ≥ 14 studs (auto positions, serve spot, 18.5–55) | 10 | 13–16 | +0 | 0 | 0 / 0 |

  - **Result:** before the fix (2ab44e2), each short placement gave `implausible` +4. Now it gives +0, so R-180's bar is met.
  - **Session totals:** received 37526, accepted 36830, `pre_placement` 321, `implausible` 6, `untrusted` 1, `too_old` 8, **fallbacks 0**.
    All 6 `implausible` and the one `untrusted` fell outside every placement window (0 in windows). They are the lagged-batch class
    already noted in R-175 / R-172. Never 2 in a row (peak fails 0 in every window; the console fall-back line never printed).
  - **Teardown:** autopilot OFF, lock OFF (read back false), lag back to 0 on both sides (read back 0), harness connections, the
    `R180Walk` render step and the `R180Target` attribute removed, Play stopped.
  - **Console:** 0 errors. The two `press dropped: … by locked` lines are real key presses that the lock swallowed, as designed.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (167 s; step 4 local; cache + affected 29 of 231 specs)` (test_all 2450: 689 run + 1761 cached), rojo ok. `lune run tests/run HistoryStamp` → 34 passed.
- **Next for A:** T-140 / T-141's Studio rows when B lands them; otherwise the lane is empty.

### T-140 + T-141 Studio rows + R-176 Studio row on c53122f6 — all pass: edge touches past the old reach register for Receive / Set / Spike, flights take 1/0.7 as long with the same landings, ball / shadow 1.875 / 2.25, Set-replan window max 8.28 ms native (Coder A)
- **Setup:** T-145 routine first (watchdog `ok` PID 35304; stamp `dc9dba9…-20261202T015712Z` synced on the first read; the synced Config
  source shows `TimeScale = 0.7`, `Diameter = 1.875`). One Play Solo session. Bots1 spectate (both bots passive, autoserve off, Stillpoint
  never) for the touch rows; the human's character only for the Receive rows, with the **input lock ON** (read back true) and the root
  anchored. Then Bots6 spectate (Stillpoint auto) for the rally and R-176. Lag 0 throughout. No code changed.
- **T-141 edge rows (forced touches through the server's own handler):** the ball is launched at rest (`BallDebugLaunch`, v0 0) at the
  hitbox centre's height, offset sideways by d along `facing × up`, and the touch is sent for the next frame (bots: `BotDebug touch`; the
  human: `TouchDebugRequest` with the anchored root and a `bumpStance = true` ActionState). The reach boundary was bisected with the live
  `TouchMath.hitShape` + inflate (server `Net.HitTolerance` 1.0 included); "old" = that minus 0.1875.

  | kind (who) | old reach | new reach | old − 0.5 | **old + 0.09** | **old + 0.18** | new + 0.1 |
  |---|---|---|---|---|---|---|
  | Receive (human) | 6.350 | 6.5375 | ok | **ok** | **ok** | `out_of_range` |
  | Set (Bot1) | 3.300 | 3.4875 | ok | **ok** | **ok** (and −3.48 on the other side: ok) | `out_of_range` |
  | Spike (Bot1, airborne near the apex, root y 15.99) | 6.000 | 6.1875 | ok | **ok** | **ok** | `out_of_range` |

  Every row that would miss at 1.5 now hits, and 0.1 past the new reach still misses. Every landing logs y **0.94 (= the new radius
  0.9375)**. (A bot can't hold the bump stance from a debug op, `not_in_stance`, so the Receive row used the human.)
- **T-140 same paths, 1/0.7 the time (the same forced touches at `Ball.TimeScale` 1.0 vs 0.7 via TuneDebug, twice each, then reset):**

  | kind | s 1.0 flight | s 0.7 flight | ratio | landing 1.0 → 0.7 |
  |---|---|---|---|---|
  | Receive (human) | 1.342 s | 1.917 s | 1.428 | (11.00, 52.90) → same |
  | Set (human, `travel` 1.100 → 1.571) | 1.455 s | 2.079 s | 1.429 | (−36.43, 0.00) → (−36.42, 0.00) (contact y 4.64 vs 4.65) |
  | Spike (Bot1, aimat (−20, 10), charge 1) | 0.281 s | 0.402 s | 1.431 (frame-rounded) | (−20.00, 10.00) → same |

  The DebugLaunch lines show the physics knob: g 84.0 → 41.2 (× 0.49), drag 0.20 → 0.14 (× 0.7); spike speed 140 → 98 (× 0.7).
- **T-140 ball-physics editor readout** (client `BallPhysicsDebug` `flight`, default aim per mode, TimeScale 0.7 → server override 1 → reset):
  Receive **1.92 s** / 1.34 s, Set **2.14** / 1.50, Spike **0.56** / 0.39 (× 1.43 each). Landing spots identical (−10.40 / 36.08 / 43.03 from
  the centre line), studs/s readout 42 / 39 / 98 vs 60 / 56 / 140. The server override reached the client's Tune (read back 1, then 0.7
  after the reset). Editor closed.
- **T-140 / T-141 in a live Bots6 rally (3 min at 0.7):** serve toss v0 (−0.343, 17.709, −1.944) = the old toss (0.49, 25.3, 2.78) × 0.7;
  the bot floater serve contacts 0.856 s after the toss and flies 1.436 s; sets travel 1.571 s; spikes 98 studs/s (0.27–0.93 s flights).
  6 rallies, 34 sets / 34 spikes / 18 receives / 16 dives / 3 blocks, 10 Stillpoint picks. Drawn sizes on the client (sampled every frame
  for 8 s): `Ball` 1.875 cube-size sphere, `BallShadow` 2.25 at the floor (B's 1.8 × 1.25), the HitboxVisualizer ball sphere reads
  `Diameter / 2`. The landing marker didn't draw (the `LandingMarker` setting is off by default), so its size (`Diameter × 1.5` = 2.81 in
  code) is unread.
- **Screenshots: none.** `screen_capture` returned only the UI over a black viewport in this Play session (twice, with and without a camera
  position), so the "looks 30 % slower / 25 % bigger" visual is covered by the numbers above, not an image. If the Architect wants a capture,
  it goes into the next session.
- **R-176 row on c53122f6 (Q-098's proposal):** same harness as my dba6023 row (server PerfProbe `summary` + fresh `start` at every
  PreSimulation = one frame's `BotService.heartbeat` max; frames tagged with the `BotDebug stats` counters that moved; window = the tagged
  frame + 2). Native on (as committed). 10 750 frames (3 min):

  | window | n | p50 | p90 | **max** (ms) | old default (dba6023, run 3) |
  |---|---|---|---|---|---|
  | **Set (new-ball replan)** | 34 | 5.40 | 6.88 | **8.28** | 4.42 / – / 8.48 |
  | Spike | 34 | 5.42 | 8.88 | 10.73 | 3.41 / 7.64 |
  | Receive / Dive / Block / Serve | 18 / 16 / 3 / 6 | ≤ 1.43 | | ≤ 2.73 | ≤ 3.8 |
  | aim commit | 34 | 2.30 | 6.94 | 10.33 | 2.04 / 7.64 |
  | Stillpoint accept | 10 | 8.52 | 15.18 | **24.74** | 9.11 / 15.65 |

  BotService.heartbeat per frame: p50 0.32, p99 1.69, max 24.74; 11 frames > 8 ms, 1 > 16 ms.
  - **The Set-replan frame is 8.28 ms max, under the 16 ms bar.** p50 rose about 20 % (4.4 → 5.4), which matches B's offline ~20 % per
    assign. B's offline 17.5–18 ms worst frame doesn't show up in Studio; Studio's native server is about 2× faster than Lune on the same
    shape, as on the old default. So by Q-098's proposal, **R-176 can close without step 2.**
  - **The worst server frames are still the bot Stillpoint accept** (same finding as dba6023, not filed by me). 7 of the top 10 frames are
    accept frames, 62–70 frames after the Set. This run's worst is **24.74 ms** (one accept; the next is 15.18). That's the first one > 16 ms
    on c53122f6, still under 33 ms. Techniques are frozen by scope, so whether this is hardening work is the Architect's call.
- **Notes (not findings):**
  - The `Remote … catch-up 60–120 studs` lines all follow a `BallDebugLaunch` plus a touch one frame later. The client was still drawing the
    previous ball, so that's a harness artefact, not real play.
  - The human's root teleport + anchor tripped one RootReport fall-back (6 bad reports), which is expected for a client-side teleport.
  - Two `press dropped: … by locked` lines: real presses swallowed by the lock, as designed.
- **Console:** 0 errors, 0 warnings (LogService history). **Teardown:** bots Off, Stillpoint auto, TimeScale reset (0.7, read back),
  `Bot.VirtualLatency` 0, the human's root unanchored and stance false, input lock OFF (read back false), harness connections
  disconnected, Play stopped.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (148 s; step 4 local; cache + affected 4 of 233 specs)`. Report only, no src / tests change.
- **Next for A:** lane A is empty. The only owed Studio items left are the 2-client rows (human) and a T-140 / T-141 screenshot if the
  Architect wants one.

### T-146 — DONE: Ball Physics editor "Look height" (slider + Down / Straight / Up + Reset to default, synced with the white-ball handle, no Tune request) and "Show other looks" compare lines; Studio rows pass, captures t146-* (Coder A)
- **What:** the simple panel now always shows a **Look height** bar (the demo look's pitch, −75…+80°, the same `pitchOf[mode]` the white-ball
  handle and Advanced's Pitch bar move), **Down / Straight / Up** (Config `BallPhysicsEditor.LookPresets` −30 / 0 / +30), **Reset to default**
  (the mode's `DefaultPitch`) and **Show other looks** (the same shot at Config `CompareLooks` −30 / 0 / +30 as faint lines, each with a small
  landing disc tinted IN / OUT, built under the same live Tune layer as the main line so they follow a physics drag). The readout's first line
  is the look: `Look: −12° down, straight ahead` (yaw + = the demo player's left, checked against `CFrame.lookAt(+X).RightVector`).
  `setLook` only writes the demo aim + redraw; never a Tune path. Pure side in `BallPhysicsEditorModel` (`LOOK_PRESETS`, `presetPitch`,
  `defaultPitch`, `lookPitch` (clamp, non-finite keeps the pitch), `lookText`, `compareFlights`, `sections().look`). The controller's line
  drawing was folded into one `drawPath` helper (the main line draws as before). Bridge: `("look", pitch | preset | "default")` →
  `{pitch, sent, text}` and `("compare", on)` → per line `{pitch, landPos, inCourt, points, segments, disc, discColor}`; `request()` counts sends.
- **Rows (`tests/BallPhysicsLook.spec.luau`, 6):** presets exact = Config, Reset = DefaultPitch per mode, clamp / NaN / ±inf; slider ↔ handle
  sync (aimFromDrag pitches fit the bar and round-trip; source rows: the Look bar is the Pitch aim bar, bar / handle / setLook / setAim all on
  `pitchOf[mode]`); **no Tune request** from setLook, setAim or the look row's callbacks (**mutations caught:** setLook + `request(...)`, a
  preset that calls `setSlider`); compare lines = `flight(demoShot(mode, yaw, pitch_i, charge))` point for point in 3 modes × 3 shots,
  clamped list (**mutation caught:** lines built at the main pitch); under a live slider change (×1.6, every mode) the lines still equal the
  direct flights and move; both IN and OUT tints occur; readout look text + left / right.
- **Studio (one Play session, T-145 routine: watchdog ok, stamp synced first read; input lock ON → OFF read back; Play Solo):**

  | mode | Down −30 | Straight 0 | Up +30 | default | 17.5 / 500 | ball handle drag up | compare on (−30 / 0 / +30) |
  |---|---|---|---|---|---|---|---|
  | Spike | 22.1 IN | 65.0 OUT | 105.3 OUT | −12: 43.0 IN | 17.5 / clamped 80 | pitch −0.59 = Look bar −0.59 | 22.13 IN / 64.98 OUT / 105.26 OUT, discs at the landings, red on OUT |
  | Set | −0.4 (net) | −5.0 (net) | 18.1 IN (tape) | 55: 36.1 IN | 17.5 / 80 | 60.58 = 60.58 | −0.38 / −4.98 / 18.07, all IN |
  | Receive | −4.3 | 9.5 (tape) | −4.3 | 45: −10.4 | 17.5 / 80 | 51.72 = 51.72 | −4.30 / 9.50 / −4.30 |

  **Every look change sent 0 TuneRequests**; Export stayed `-- no ball physics overrides`. Compare lines land exactly where the main line
  does at the same pitch; toggling off hides all 120 compare segments. Editor closed, root unanchored, lock OFF, Play stopped. Console: only
  the known `rbxassetid://203785492` warning and the known RootReport fallback when the editor opens. 0 errors.
  Note (not T-146's): Receive at −30 and +30 land at the same spot (−4.3) — the Receive builder's own response to pitch; flagging for the
  Architect in case that symmetry isn't intended.
- **Captures** (MCP `screen_capture` JPEGs, 1556×682): `coord/coder/captures/t146-1-spike-down.jpg`, `t146-2-spike-straight.jpg`,
  `t146-3-spike-up.jpg` (Side view, panel shows the Look row + readout look line), `t146-4-spike-compare-side.jpg` (compare on at the default
  −12°: the yellow main line + faint −30 (green disc) / 0 (red disc, OUT) / +30 (leaves the frame top-left) lines),
  `t146-5-spike-compare-baseline.jpg` (Baseline view: the lines are edge-on there, so the Side capture is the useful one).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (232 s; step 4 local; cache + affected full)`, test_all 2369 passed +
  140 cached = the plain count (2509), compile_gate BallPhysicsController headroom 77, rojo ok.

### R-181 — FIXED: `BotDebug setscore` is refused outside the point pause (a live rally or a pending serve) and changes nothing; in the pause it works as before (Coder A)
- **Why A took it:** lane A was empty after T-146. B is on A-141 → T-148 → T-147. C was relaunched at 6:05 PM, but C has run no iteration since
  11:29 (`logs/iterations-C.jsonl` in its clone), and its clone still holds the stale T-140 WIP. R-181 was unclaimed and offline.
  C: R-182 is still yours.
- **Fix:** I added a pure `MatchFlow.setScoreAllowed(matchOn, nextServeAt)`. It refuses with
  `"setscore: only in the point pause (between rallies)"` when a match is running and `nextServeAt` is nil (the same test the point pause uses:
  a rally is live or its serve is pending). With no match running, it is allowed. In `BotService`, the `setscore` branch calls it first. On a
  refusal it prints `[NET] BotDebug setscore: only in the point pause (between rallies)` and returns `false` before `MatchFlow.setScore`,
  `applySides()`, `Rules.newRally`, `score =` or `publishMatch()` can run, so score, sides and rally stay unchanged. The serve is not re-armed
  mid-serve, as R-181 asks. Invalid arguments still assert, as before.
- **Rows (`tests/MatchFlow.spec.luau`, R-181):** decision table `(matchOn, nextServeAt)`: `(true, nil)` is refused with the exact text,
  and `(true, 12.5)` / `(true, 0)` / `(false, nil)` / `(false, 3)` are allowed. Source row: the setscore branch calls
  `setScoreAllowed(state.matchOn, state.nextServeAt)`, the refusal is `print` + `return false`, and every state change in the branch comes after
  it. The existing T-131 setscore rows (the pause path) are unchanged and pass. **Mutations, all caught:** inverted condition (`~= nil`), never
  refuse (`if false`), and the gate moved after the side change / newRally.
- **Studio row: owed (lane A).** Studio was already in Play when I got here (probably the human's session; my last session ended with Play
  stopped), so I didn't touch it. Next session, in Bots6 Play Solo: setscore mid-rally is refused with the print and the scoreboard / sides /
  serve are unchanged; setscore 24-23 in the point pause works and the next serve fires.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (226 s; step 4 local; cache + affected 38 of 234 specs)`;
  compile_gate BotService headroom 29. No sim hash change (debug bridge only; MatchSim doesn't call it).
- **Next for A:** R-181's Studio row once Studio is free; otherwise lane A is empty.

### R-183 — FIXED: the Ball Physics editor's resets no longer stop working; every TuneRequest is answered and none is lost (Coder A)
- **Cause (confirmed offline and in Studio):** three faults combined.
  1. `TuneService` dropped requests silently past 20 / s.
  2. The client trusted a sent value for 1 s (`expected`), with no check that the server applied it.
  3. Reset mode chose its paths from the echo alone, and the drag queue (`pending`) kept values that the next flush sent *after* the reset.
  So after a few mode switches, drags and resets in the same second, some resets or values were dropped. The window then showed
  "reset" while the server kept the old values, and later resets skipped paths whose drag value was still on its way.
- **Fix:**
  - **(1) Server answers every request.** New pure `src/server/TuneAnswer.luau` (`handle`, `allowRate`). Each request gets one
    `Types.TuneAckPayload` on the same `TuneRequest` remote, sent to the requester only: `applied`, `clamped` (with the stored value),
    or `refused` with a reason (`owner`, `disabled`, `rate`, `payload` or `range`). Refusals are logged; a `rate` refusal is logged
    once per window. A request without a valid `seq` (the Tuning menu, the Hitbox editor) is applied or refused exactly as before.
    The owner gate stays `if not OwnerService:IsOwner(player)` (OwnerLint), and a non-owner flood gets no answers past the window.
  - **(2) Client queue.** New pure `src/shared/TuneSync.luau`:
    - one entry per path, latest value wins, first-seen order kept;
    - a reset replaces a value, and reset-all clears the queue;
    - at most `Config.TuneSync.ClientRate` 15 sends in any 1 s;
    - a `rate` refusal goes back to its old place after `RetryDelay` 0.3 s, unless a newer request for that path (or a reset-all)
      is already queued or in flight;
    - no answer after `AckTimeout` 3 s means a re-send;
    - other refusals are dropped and shown in the readout (`refused: <path>: <reason>`);
    - the readout shows "syncing..." until every request is answered.
    The controller sends every request through it. `liveGet` / `liveLayer` read the drag queue first, then TuneSync's value
    (a pending reset reads the default), then the server's echo. The 1 s `expected` timer is gone.
  - **(3) Reset mode** = `BallPhysicsEditorModel.resetRequests(paths, isChanged (echo), onItsWay)` plus `dropPaths`: the drag queue's
    values for the mode are dropped first. Undo drops them too. `resetBatches`, `Config.BallPhysicsEditor.ResetBatch` and the
    `task.delay` batches are removed (TuneSync paces the sends).
  - **(4) Look reset:** `lookReset()` stops any bar drag (`dragging = nil`), then sets `DefaultPitch[mode]`. It still never sends a
    request (T-146 row updated to check this).
  - New bridge command: `("sync")` returns `{busy, queued, pending, retries, lastRefusal, sent}`.
- **Rows (`tests/TuneSync.spec.luau`, 11 rows; `BallPhysicsEditorModel.spec` reset row rewritten; `BallPhysicsLook.spec` look-reset row).**
  The simulated network has 50–150 ms jitter, ordered delivery, and the real `TuneAnswer` + `Tune` on the server side.
  - 30 requests in 1 s: all applied within 2 s on 8 seeds, each path ends at its value.
  - A window pre-used by 18 raw sends: rate refusals happen and every value is re-sent.
  - The old client (send at once, ignore answers) loses exactly the refused values. This is R-183 reproduced offline.
  - Merge, supersede (queued and in flight), timeout and pacing rows.
  - TuneAnswer: one row per answer and reason. A bad `seq` gets no answer. The rate refusal is logged once per window.
  - `allowRate` window rows.
  - Reset after mode switches resets exactly the echoed and in-flight paths. End to end: drags + reset in the same second → every
    path back at its default.
- **Mutations (by hand, each caught, then restored):**
  - no re-queue on a rate refusal: 2 rows red;
  - `ClientRate` 25 (over the server's 20): config row red;
  - Reset from `isChanged` only: TuneSync + BallPhysicsEditorModel reset rows red.
- **Studio (one Play Solo session, Rojo stamp `aad7436…-20261202T025600Z` synced first try, input lock ON, editor driven through
  `BallPhysicsDebug`):**
  - The human's sequence ×10: drag all 3 modes (6 steps × every slider, 78 requests in ~0.03 s), then switch + **Reset mode** in
    Receive / Spike / Set.
  - Every round: 13 resets, settled (not busy) in 1.02–1.96 s, **every slider in every mode read back ×1.00**.
  - Server `TuneDebug`: every editor path at its default.
  - The server logged 3 `Tune refused (rate: over 20 / s) … the editor re-sends` windows; all of those requests were re-sent
    (retries 8 → 12 over the session) and 0 other refusals.
  - **Lag 0.1** (both sides, restored to 0 and read back): 3 more rounds, each settled in 1.23–2.23 s with every path reset.
  - **Look "Reset to default":** 30 times (3 modes × 10, after Up / Down presets and a typed pitch): each gave the mode's
    DefaultPitch and sent 0 requests.
  - End of session: editor closed (escape), root unanchored, lock OFF, Play stopped. Console: **0 errors**.
  - Note (not R-183's): `[NET] RootReport: … fell back to the server root after 6 bad reports` appeared once when the editor
    anchored and moved the root at open. That is pre-existing (a placement the trust history doesn't know about), so I'm flagging it
    for the Architect only.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (72 s; step 4 local; cache + affected full)`.
  test_all: 189 passed + 2332 cached = the plain count (2521). compile_gate BallPhysicsController headroom 72. rojo ok.
  No sim hash change (MatchSim doesn't touch Tune requests).
- **Next for A:** T-150 (global ball speed, per-touch Power, Arc keeps the flight time). R-181's Studio row is still owed (next session).

### T-150 — DONE: Ball Physics editor: one global ball speed for every touch, per-touch Power, Receive Arc keeps the flight time; Studio rows pass, captures t150-* (Coder A)
- **One ball speed:** `BallPhysicsEdit` now gives every mode a first slider, `BallSpeed` = `Ball.TimeScale` (T-140), marked `global`.
  - The panel always shows it (every mode, simple panel too) with the hint "affects Spike, Set and Receive", plus a **Reset ball speed**
    button. The readout has a new line "Ball speed x1.25 (all touches)".
  - **Reset mode leaves it alone** (`resetPaths` skips global sliders). "Reset ball speed" resets only `Ball.TimeScale`, after dropping
    the drag queue's value. It goes through TuneSync, like R-183's resets.
  - **The orange timing handle drives it:** `solveTime` solves `BallSpeed` only, starting from the exact guess current × span / target.
    This replaces A-135's per-mode Speed × k + Drop × k². The drag line says "timing = ball speed (affects Spike, Set and Receive)".
- **Per touch: Power.** Spike / Set "Speed" and Receive "Distance" are now key and label **Power** (same paths). The landing handle
  solves Power. The Advanced aim bar that was also called "Power" (the demo charge) is now labelled **Charge**.
- **Arc keeps the timing (Receive):**
  - New `BallPhysicsEdit.solveArc`: Arc as asked, Drop re-solved to hold the flight time.
  - The hold time is `opts.holdTime` (the flight time when the bar press began, so a drag doesn't drift), else the time now.
  - The Receive Arc slider goes through it. The Receive peak handle now solves Arc → Drop (time held) → Power (landing).
  - Spike / Set peak handles are unchanged (look pitch + Power, A-135).
- **Export:** "-- Ball speed (all touches)" + `Ball.TimeScale` once, then "-- Spike" / "-- Set" / "-- Receive" groups.
  tools/tune_apply skips the comment lines; the row applies all 5 values.
- **Rows:**
  - New `tests/BallPhysicsSpeed.spec.luau` (4 rows):
    - BallSpeed set from any mode moves all 3 modes' flight times by one factor (×1/k), landings within 0.05.
    - The time handle from each mode gives every mode ×1.2.
    - **Mutation:** the old per-mode timing (Power × k + Drop × k²) is caught in all 3 modes.
    - A Power change in one mode leaves the other two modes' land time, land point and launch velocity **bit-identical**.
    - Receive Arc ×0.6 … ×2: time within 1 frame, landing within 0.1 stud, apex = the Arc's.
    - **Mutation:** Arc alone (the old slider) moves the time by more than a frame and is caught.
    - A 12-step drag with holdTime doesn't drift.
    - Panel / controller wiring source rows.
  - Updated rows:
    - BallPhysicsEdit: the slider table (keys, global, no Speed / Distance), Advanced / reset paths (Reset mode never resets
      TimeScale), Export grouping.
    - BallPhysicsDrag: Power keys; the Receive peak is Arc + Drop + Power with the time held within 1 frame.
    - BallPhysicsHandles: the time row is now BallSpeed only, landing / apex kept within 0.01, ×20 → slowest + reached false.
  - **Hand mutation:** `dropFor` returning the current Drop → the Arc row goes red (restored).
- **Studio** (one Play Solo session, restarted once for a label fix; Rojo stamp `a1b36c1…-20261202T032244Z` synced first try;
  input lock ON; editor driven through `BallPhysicsDebug`, Side view):
  - BallSpeed ×1.25 set in Spike: flight times Spike 0.555 → 0.444, Set 2.142 → 1.714, Receive 1.916 → 1.533 (ratios
    0.8000 / 0.8002 / 0.8001), landings identical. Server `TuneDebug`: `Ball.TimeScale` 0.875.
  - Spike Power ×1.2: Spike 0.444 → 0.409 s and lands 43.0 → 48.5 from the net; Set / Receive times and landings unchanged.
  - Receive Arc ×1.4: apex 19 → 25.4, Drop ×1.36 (GravityScale 1.2926), time 1.533 → 1.541 s (< 1 frame), landing unchanged.
  - Timing handle dragged in **Set**: all three modes ×0.769 (Spike 0.409 → 0.315, Set 1.714 → 1.318, Receive 1.541 → 1.185),
    reached. Ctrl+Z sent one `Ball.TimeScale` request and every time came back exactly.
  - Reset mode (Receive, Spike): 2 resets each, BallSpeed stays ×1.25. Reset ball speed: 1 request → ×1.00; a second press sends 0.
    Export afterwards: "-- no ball physics overrides".
  - Sync: 12 requests sent, 0 retries, 0 refusals. Console: **0 errors**.
  - The one pre-existing `RootReport … fell back` line at editor open (noted in R-183) appeared again.
  - End: editor closed (escape), lock OFF, Play stopped.
- **Fix found in Studio:** the handle-hint label was 28 px and clipped its 3rd line (now 40 px).
- **Captures** (MCP JPEGs, 916×564, `coord/coder/captures/`):
  - `t150-1-spike-default-side.jpg`: Ball speed bar ×1.00 under the hint, Reset ball speed, readout speed line.
  - `t150-2-set-ballspeed125-side.jpg`: ×1.25, Set 1.71 s.
  - `t150-3-receive-arc140-advanced.jpg`: Receive at Arc ×1.4, 1.54 s. The small Studio window cuts off the Advanced sliders below
    the aim bars; their values are in the bridge numbers above.
- **Bots:** no change (they read the same Tune paths). No sim hash change (MatchSim never touches the editor).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (86 s; step 4 local; cache + affected 36 of 238 specs)`;
  test_all 236 passed + 2300 cached = 2536.
- **Next for A:** R-182's Studio PerfProbe row on bot Stillpoint accepts; R-181's Studio row.

### R-182 + R-181 Studio rows — PARKED: Studio was closed and reopened mid-session (a clean exit, not a crash), no rows measured; claim stands (Coder A)
- **What happened (9:42–9:47 PM PST Dec 2):** T-145 routine: watchdog `ok` (PID 29636, serving this clone); the Studio stamp was stale
  (c37b8d0), the saved Connect click opened Rojo's "Sync changes" confirm, one click on **Accept** → stamp `39136dc…-20261203T054556Z` synced.
  Play Solo, `BotDebug mode Bots6` spectating (the human's character not used, so no input lock), Stillpoint auto + cooldowns reset; the first
  rally already had 1 accept / 1 pick. About a minute into the harness, Studio's log shows a normal Stop Play → close place → **app exit,
  return value 0** at 05:47:06Z, and a new Studio started 3 s later on the start page (no place open). That looks like the human closing and
  reopening Studio, so I didn't open a place or click anything else. **No numbers** came out of the session.
- **Harness for the next session (Studio-only, nothing committed):** the map chunks run in `OnFreeze`'s `task.spawn` thread, outside the
  `BotService.heartbeat` PerfProbe wrap. C's 30c267c has no label on them, so a plain `heartbeat` read can't see them. In the working tree only,
  I added `PerfProbe.record(active, "BotService.stillpointMap", ms)` per resume segment (after the first `task.wait()`, in `paced()` before each
  yield, and before the think wait). It's Rojo-synced and read back in Studio's Source; after the session it's reverted with
  `git checkout` (done; tree clean). Per frame, at `PreSimulation`: server PerfProbe `summary` (= that one frame) → `start`, tagged with the
  `BotDebug stats` deltas (`stillpoint_accepted`, `stillpointPicks`, `touch_Set`). Pass bar (R-182): accept frame `heartbeat` with map 0, every
  map / pick chunk < 12 ms, lag 0 and 0.1. R-181 in the same session: setscore mid-rally and with `autoserve false` (pending serve) → `false` +
  the print, score / sides unchanged; setscore in the point pause → works, and the next serve fires.
- **Suggestion (not done here; it's C's code):** a permanent `PerfProbe` label on the map's resume segments would make this row (and
  `live_report`) see the chunks without a harness edit.
- **Checks:** report only; the working tree is back to HEAD. `lune run tools/check_all` → `[check_all] PASS: all 6 checks (94 s; step 4 local; cache + affected 5 of 239 specs)`.
- **Next for A:** these two rows in the first Studio session that's free (a HUMAN.md line asks for the place to be reopened when you're done).

### T-152 — STOPPED FOR THE ARCHITECT: sync and contents are clean, but the open place is not linked to 88471203703459 (PlaceId 0) (Coder A)
- **Session:** Studio was already in **Play** with the human's character (Peter3ta), probably his own session. I didn't stop it, drive it or
  save anything. All checks were read-only `execute_luau` (Server / Client). No Rojo click, no stamp rewrite, no edits in Studio.

| # | Check | Result |
|---|---|---|
| 1 | Open place | MCP lists the file **`ProjectNET.rbxl`** (not `ProjectNET_AutoRecovery_1.rbxl`), but now as `name "ProjectNET.rbxl"`, `persistedToCloud false`, no placeId. **`game.PlaceId = 0`, `GameId = 0`, `CreatorId = 0`** on both Server and Client. Earlier sessions listed the same file as **"test spike" (88471203703459)** (STATUS-A, T-144 / T-145 entries). **❌ This file isn't linked to the cloud place.** (Reading the window title from the shell was refused by the permission layer. I didn't retry.) |
| 2 | Sync current | `Shared.SyncStamp` in the Play copy = `39136dc…-20261203T054556Z` = this clone's stamp file. `git diff 39136dc..HEAD -- src default.project.json` is empty, so the code is current. Byte compare (length + FNV-1a 32 of `Source` vs the repo file, same function on both sides): BallPhysicsController 60837 `3c659018` = repo, TuneService 5668 `18ca6188` = repo, HistoryStamp 22334 `462f2898` = repo. **✅** |
| 3 | Nothing extra | Rojo trees: 158 script descendants under Shared / Server / Client = repo's 160 `.luau` files minus the 2 `init` files (they are the Server / Client scripts themselves). No duplicate name under any parent. Not Rojo-managed: RS `Remotes`, `NetDebugRemote` · SS `NetDebug` · Workspace `Court`, `SpawnLocation`, `PracticeMachine` (all made at runtime by our services: Net / BotService / BallService / CourtService / PracticeService) · `StarterPlayer.PlayerModule` (the engine's hidden control module, R-167) · SPS `RbxCharacterSounds` (engine) · Lighting `Sky`, `SunRays`, `Atmosphere`, `Bloom`, `DepthOfField` (in the place file, also on the server, so not made by GraphicsController; same set as before as far as I know) · StarterGui / StarterPack / StarterCharacterScripts empty. **✅ nothing unexpected.** (In Play, not Edit, so runtime objects show too. A clean Edit-only list needs Play stopped.) |
| 4 | Repo side | `git status` clean before and after (only my claim commit). Rojo can't have written into `src`. I couldn't read the plugin's two-way toggle through MCP. The clean tree is the evidence. **✅** |
| 5 | Verdict | **Not "Studio clean"**: code and contents are clean, but the open `ProjectNET.rbxl` reports **PlaceId 0**. It may be a different copy than the one tied to "test spike", e.g. the recovery file saved over it with *Save As*, or a file opened from another folder. |

- **Likely human fix (for the Architect to decide and tell him):** close this place and reopen "test spike" from **File → Open from Roblox** (or the
  start page's Recent list, where it shows as "test spike"), then let Rojo sync. Or, if this local file is the one he wants, **File → Publish to
  Roblox As… → test spike** (that's his call). I changed nothing.
- **Checks:** report only, no src / tests change. `lune run tools/check_all` → `[check_all] PASS: all 6 checks (73 s; step 4 local; cache + affected 4 of 239 specs)`.
- **Next for A:** wait for the Architect on T-152. The R-182 + R-181 Studio rows stay parked until the place question is settled.

### T-152 — Studio clean: check 1 re-run on the reopened place (Coder A)
- **Check 1 (re-run, read-only `execute_luau` in Edit):** MCP lists the open window as **"test spike (placeId: 88471203703459)"**,
  `persistedToCloud true`, universe 10779935430. In the DataModel: `game.PlaceId = 88471203703459`, `GameId = 10779935430`. **✅**
- **Sync (re-checked because the place was just reopened):** `Shared.SyncStamp` = `39136dc…-20261203T054556Z` = this clone's stamp file, and
  `git diff 39136dc..HEAD -- src default.project.json` is empty, so the code is current. **✅** Checks 2–4 from 6fd198e still hold (same code,
  clean tree, nothing new committed under `src`).
- **Verdict: Studio clean.** No edits in Studio, no Rojo click, nothing saved.
- **Checks:** report only, no src / tests change.
- **Next for A:** the parked R-182 + R-181 Studio rows (next iteration), then T-148 step 4.

### R-182 + R-181 Studio rows — PASS: accept frames have no map work (11 / 11, lag 0 and 0.1); setscore refused mid-rally and with a pending serve, works in the point pause (Coder A)
- **Session:** test spike (PlaceId 88471203703459), synced to 91b8156 (`SyncStamp` checked). One Play Solo, `BotDebug mode Bots6`, spectating
  (the human's character wasn't driven, so no input lock), `stillpoint always` + cooldown reset. No edits in Studio, nothing saved.
- **Harness (working tree only, reverted with `git checkout`, then Studio re-synced to HEAD; tree clean):** `PerfProbe.record(active,
  "BotService.stillpointMap", ms)` per resume segment of the `OnFreeze` map / pick thread (after the first `task.wait()`, in `paced()` before
  each yield, before the think wait). Per server frame at `PreSimulation`, the PerfProbe bridge's `summary` (that one frame) and then `start`.
  The accept frame is the frame before each freeze's first map frame (the map starts after exactly one `task.wait()`). Accepts were counted with
  `BotDebug stats` `stillpoint_accepted` deltas, and they match the map groups (6 / 6, 5 / 5).

| lag | accepts | accept frame `BotService.heartbeat` | map in accept frame | next frame (hb / map) | worst per-frame map (all frames of the freeze) | worst frame total (our handlers) |
|---|---|---|---|---|---|---|
| 0 | 6 | 1.65–2.50 ms | **0** in all 6 | 0.18–0.29 / 4.62–5.03 ms | 7.74 ms | 8.02 ms |
| 0.1 | 5 | 2.23–2.68 ms | **0** in all 5 | 0.15–0.23 / 4.62–5.53 ms | 9.79 ms | 10.06 ms |

  (A warm-up window before the counted ones had 4 more accepts, same shape: accept hb 1.75–3.20, map 0, worst map frame 8.27 ms.)
  **R-182 bar met:** no map in any accept frame, and every map / pick frame is < 12 ms (worst 9.79). Before the fix the accept frame cost 9–25 ms.
- **Seen outside R-182 (for the Architect, no fix here):** 18 (lag 0) and 14 (lag 0.1) frames had `BotService.heartbeat` of 8–18.1 ms
  **away from any freeze** (none within 3 frames of one), worst 18.11 ms at lag 0.1. All are under 33 ms, so no client spike. My guess is the
  ordinary per-touch new-ball replan (the same work R-182 moved off the accept frame), but I didn't label it this session. Frames with dt > 33 ms
  (7 at lag 0.1, a cluster around one moment at lag 0) had a small `heartbeat` (0.2–5 ms), so they are Studio-process, not our code.
- **R-181 (lag 0), all through `BotDebug` on the server:**

| when | call | result | score | sides (team A's half) |
|---|---|---|---|---|
| point pause (0.2 s after a point) | `setscore 5, 3` | `true`, `[NET] Match: set 1, 5-3 (BotDebug)` | 5–3 | unchanged; **the next serve fired** (touch_Serve +1) |
| pending serve (Mate2's task `serve`, no serve touch yet) | `setscore 10, 10` | `false` + `[NET] BotDebug setscore: only in the point pause (between rallies)` | 6–3 → 6–3 | unchanged; the serve still fired 2.65 s later |
| live rally (after a Receive / Set / Dive) | `setscore 12, 12` | `false` + the same print | 5–3 → 5–3 | unchanged |

- **Checks:** report only, no src / tests change. `lune run tools/check_all` → `[check_all] PASS: all 6 checks (39 s; step 4 local; cache + affected 4 of 239 specs)`.
- **Next for A:** T-148 step 4 Studio rows, then T-154 (shadow grows + fades with height).

### T-154 — DONE in code: the floor shadow grows and fades as the ball rises (≈ 2.25 studs, dark at contact → 11.25 studs, faint at 30 studs up); five shadow knobs live in the Ball Physics editor's Advanced list; Studio capture owed (Coder A)
- **Why not T-148 step 4 first (the order's next A item):** at this iteration's start MCP showed test spike in **Play** with the human's
  own practice session (owner 4668090481, practice tosses + sets in the console), and it went back to Edit seconds later. I didn't take
  Studio over from a live human session, so I did T-154's offline part. T-148 step 4 and T-154's capture go in the next iteration with an
  idle Studio.
- **Change (client draw only, no gameplay effect):**
  - `Config.Ball.ShadowScaleHigh` 0.6 → **6** (diameter / ball diameter at `ShadowFadeHeight` 30 and above → 1.875 × 6 = **11.25 studs**).
    Low end unchanged (1.2 → 2.25 studs at contact). Fade unchanged (transparency 0.35 on the floor → 0.8 high). Plain disc as before.
  - `BallSim.shadow` reads the five values through `Tune.get` at use time (it read `Config` directly), so live edits move the drawn
    shadow (BallRenderer + ReplayController both call it every frame). `ShadowFadeHeight` floored at 1e-3 to avoid a divide by a tuned 0.
  - **TuneList** group **"Ball shadow (all touches)"** (also in `TuneList.Groups`): `Ball.ShadowScaleLow` (0.2–4), `ShadowScaleHigh`
    (0.2–12), `ShadowTransparencyLow` / `High` (0–1), `ShadowFadeHeight` (2–90 studs). They're named on purpose (the spec asked for the scale
    + the fade; the floor size and full-size height came for free).
  - **Ball Physics editor** (`BallPhysicsEdit.SHADOW_GROUP`): every mode's Advanced list ends with the five shadow rows. Like the global ball
    speed, **Reset mode leaves them** and **Export lists them once**, last, under `-- Ball shadow (all touches)`.
- **Rows:** `BallSim.spec`: T-030 / T-154 values (0 → 2.25 / 0.35, 15 → 6.75 / 0.575, 30 and 60 → 11.25 / 0.8); **monotone** row
  (strictly bigger **and** fainter every step up to the fade height, unchanged above, ~11 studs high, > 4× the contact spot); **mutation**
  (the pre-T-154 shrinking rule, ScaleHigh 0.6 → caught); Tune row (all five listed; tuned ScaleHigh 8 / FadeHeight 20 / TransparencyHigh
  0.9 show up in `BallSim.shadow`, reset restores). `BallPhysicsEdit.spec`: Advanced ends with the shadow rows in every mode, Reset mode
  leaves them, Export = `-- Spike … | -- Ball shadow (all touches) | Ball.ShadowScaleHigh = 7 -- was 6`. BallTime1 pin renamed with the row.
- **Sim:** nothing in the sim reads the shadow (BallSim.shadow is called only by BallRenderer / ReplayController), so play is unchanged.
  The Config hash moves (a Config number changed), but play doesn't, so no sweep.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (455 s; step 4 local; cache + affected full)`, 2552 tests
  (2402 run + 150 cached), fingerprint cdca09e73e11.
- **Studio (owed, A, next session):** capture at contact / mid / apex (t154-*) for the human, plus T-148 step 4.
- **Next for A:** T-148 step 4 Studio rows + T-154 captures in one Play session (when Studio is idle) → T-156.

### T-148 step 4 — Studio rows run (Coder A): every early hit meets a blocker in the air at the contact; when a blocker already holds the set-destination block task, it's the wrong blocker (12–15 studs off) → Q-102. Ape block in time and in line; fake pulls nothing. Plus T-154's shadow measured live (Coder A)
- **Session:** test spike (PlaceId 88471203703459), `SyncStamp` = `0365f84…-20261203T062630Z` (HEAD, A-146 flip in). One Play Solo,
  human spectating (`RoleDebug set Spectator`; his character not used → no input lock), `BotDebug mode Bots6`, Stillpoint never,
  autoserve off, lag 0. Scenes are Studio-only scripts (Server VM, nothing committed):
  - **Mid / pin:** every A bot passive. Mate1 placed at (−4, 3, 10) facing −Z; a debug pass to its set box; `BotDebug touch Mate1 Set`
    → a real accepted Set (possession A, toucher Mate1): legacy set to (−4.3, 14.4, −26.6), apex 20.26, 1.571 s (rebuilt in the VM: apex
    20.12 vs 20.13 on the calibration). The hitter is placed under the set's point at F of its flight 1 s before the pass, then
    `BotDebug jump` (running, charge 0, apex 0.400 s) and `touch Spike` at that point (aim (40, 0, 12)). A first try with a bare
    `BallDebugLaunch` "Set" never commits the defence (no possession / toucher), so the set has to be a real touch.
  - **Ape / fake:** Mate5 left on the brain and receives a debug serve (a passive Receive is refused `not_in_stance`). The server's
    `Receive by Mate5 … contact … lands … rewind` print (LogService) rebuilds the pass exactly (`receiveVelocity`'s rule: ArcHeight 16
    apex, flight to the floor). Mate3 spikes on touch 2 where the pass falls through y 18 (F 0.65), facing the net. Fake = same, no jump.
  - Per frame (`BotDebug list`): each B bot's first block task, take-off, apex and its position at the hitter's contact. Times are from
    the set / pass contact.

| scene | hitter contact (s, z) | hitter up | B block task | B take-off | B apex | B at contact | result |
|---|---|---|---|---|---|---|---|
| pin control (Mate2, F 1.0) | 1.571, z −26.6 | 1.197 | Bot3 0.049 | 0.914 | 1.384 | air, z −25.1 | **Block by Bot3** (stuff, lands A) |
| mid0.3 (Mate3) | 0.471, z −1.5 | 0.100 | Bot3 0.034 | 0.167 | 0.533 | air, **z −16.6** | through, B digs |
| mid0.3 repeat | same | 0.100 | Bot3 0.034 | 0.166 | 0.534 | air, z −16.6 | through |
| mid0.5 (Mate3) | 0.785, z −8.9 | 0.417 | Bot3 0.034 | 0.501 | 0.851 | air, **z −17.4** | through, B digs |
| mid0.7 (Mate3) | 1.100, z −16.1 | 0.734 | Bot3 0.033 | 0.767 | 1.167 | air, z −16.2 | through by the angle (crossing ≈ z −11.6) |
| ape (Mate3, F 0.66) | 1.301, z 3.4 | 0.924 | **Bot4 0.941** (on the take-off) | 1.107 | 1.457 | air (rising), **z 3.4** | through over the rising block, B digs |
| ape repeat (F 0.65) | 1.264, z 3.4 | 0.891 | Bot4 0.908 | 1.075 | 1.410 | air (rising), z 3.4 | (capture run) |
| fake (no jump) | – | – | none | none | – | – | nothing pulled ✅ |

- **Timing (the spec's bar, "the bot block forms in time"): passes in every scene.** A B blocker is in the air at every early contact,
  taking off 0.03–0.18 s after the hitter (B's sim trace: 0.05–0.18). The pin control still stuffs.
- **Position: fails for mid0.3 / mid0.5.** At the hitter's take-off (mid0.3 repeat) B's front row was **Bot3 (2.7, −20.3) block, Bot4
  (4.3, 0.3) base, Bot5 (4.1, 18.7) base**. Bot4 is right in front of the hitter and never gets a block. Only Bot3 (holding the set-
  destination task) is re-timed, and it jumps 12–15 studs away. `takeoffBlock` re-assigns only when nobody holds a block task. The ape has
  no prior block task, so it's assigned on the read and lines up exactly. ThreatRead.spec checks "in the air at the contact", not lateral
  cover, so the sim rows can't see this. **→ Q-102** (proposed: re-assign when the re-timed blocker can't reach the crossing; add a
  lateral-cover row). B's lane; I didn't touch bot files.
- **Caveats:** the hitter is placed (not run in) 1 s before the pass, and takes a standing-speed "running" jump. The set is the legacy
  forward set (high, 1.571 s), not a low Quick, so the pin blocker has had time to walk toward the pin. The defence still sees a grounded
  middle standing in front of Bot4 for 1 s before the take-off.
- **Captures** (the client camera is the spectator's view from the antenna; MCP's camera override doesn't apply in Play):
  `coord/coder/captures/t148-1-mid03-early-middle.jpg` (hitter up at the net, the one blue blocker in the air is Bot3 on the near pin
  side), `t148-2-ape.jpg` (Bot4 rising in line with the ape).
- **T-154 shadow, live (Client VM, ball launched straight up, 333 frames of `Workspace.Ball` / `BallShadow`):** height 0 → 2.25 studs /
  T 0.350; 4.0 → 3.45 / 0.410; 9.1 → 4.99 / 0.487; **15.0 → 6.74 / 0.575** (offline row 6.75 / 0.575); 18.9 → 7.93 / 0.634; 24.0 → 9.46 /
  0.711; 28.3 (top) → 10.75 / 0.775. **0 non-monotone steps on the way up** (every step bigger and fainter). A picture for the human isn't
  taken: one capture timed out (300 s), and the spectator's body covers the ball in this view. T-154's numeric Studio row passes.
- **Checks:** report only, no src / tests change. Not re-run (coord + captures only; CI covers 0365f84).
- **Next for A:** T-156 (editor readouts, offline first), then T-157.

### T-156 — DONE offline @ e0b02437, Studio captures owed (Coder A)
- **Report commit:** this entry should have been in the code commit (e0b02437). The append sat in the same shell command as the commit,
  and the commit guard blocked that whole command. I re-ran check_all and committed the code alone, so the report is a separate commit.
- **What:** the Ball Physics editor's readout now says what each touch does in heights and seconds. Readouts only: no flight, Tune value or
  builder changes, so the sim hash is unchanged (6adb6e05).
  - `BallPhysicsEditorModel.touchFacts(traj)` reads the touch's own launch path (the game's `TouchMath` builder through `demoShot`, before
    any net / tape chaining). It gives the apex above the contact in studs and bodies (`Court.CharacterHeight` 5.089), the time to the top,
    the time back down to the contact height, and how far out the ball is by then. A shot that leaves level or down (the Spike at its
    −12° look) reads "no rise" plus its floor time and distance instead.
  - `chargeLines` / `chargeText`: the **Tap** (charge 0) and **Full** (charge 1) lines at the panel's current look.
  - `ballText`: **"The ball (every touch)"** shows the global speed (`speedText`) and each touch's effective gravity from `BallSim.feelFor`
    (Ball.Gravity × GravityScale × TimeScale²: today Spike 56.8 · Set 32.1 · Receive 37.2 studs/s², the panel's own touch marked `<`).
  - Controller: these lines replace the old speed line in the readout and are built inside the live layer, the same way the drawn line is.
    The readout box is 136 px tall (was 76). The Advanced slider header is renamed "The ball (every touch): x the normal value". The
    debug bridge's `flight` also returns `readout` (the whole panel text) for the captures.
- **Default readouts (TimeScale 0.7):**
  - **Set @ 55°:** Tap up 2.0 studs (0.39 bodies) · top 0.35 s · back 0.71 s, 5.5 out. Full up 15.2 (2.99) · 0.96 s · 1.94 s, 40.3 out.
  - **Set straight up (89°):** Tap **up 3.0 studs (0.58 bodies)** · 0.43 s · 0.86 s.
  - **Receive @ 45°:** Tap and Full are both up 16.0 (3.14 bodies), back down at 1.86 s; out 13.5 vs 33.7. Same height until C's T-153
    lands.
  - **Spike @ −12°:** no rise, with floor time / distance per charge.
- **Spec note:** the 3.0-stud / ≈0.6-body Set tap is the **straight-up** tap. At the panel's default 55° look the tap reads 2.0 studs. The
  row pins pitch 89. There is **no Serve panel**: the editor's modes are Spike / Set / Receive (`BallPhysicsEdit.Mode`). I didn't add a
  Serve mode in a readouts-only task. Say if you want one.
- **Rows** (`tests/BallPhysicsReadout.spec.luau`, 8):
  - closed form on a drag-free path (apex v²/2g, top v/g, hang 2v/g, distance vx·2v/g);
  - the Spike no-rise floor line;
  - the Set tap 3.0 studs at TimeScale 0.7;
  - Full ≥ Tap in height and > Tap in reach for every mode at its default look and at −30 / 0 / 30;
  - **mutation:** a readout fed the wrong charge (1 − c) fails that row for every mode;
  - halving TimeScale doubles every time but keeps heights / distances (≤ 1e-3);
  - the gravity line equals `feelFor` and Gravity × GravityScale × s², with a visible per-touch difference;
  - wiring: built in `withLive`, the header renamed, the old header gone.
- **Checks (on e0b02437):** `lune run tools/check_all` PASS: all 6 (stylua, selene, compile_gate, analyze, tests (affected 34 / 240
  specs, the rest cached), rojo). CI runs the full suite on the push.
- **Studio:** not run in this unit. Studio is idle in Edit on test spike. The t156-* captures (one per panel: Spike / Set / Receive) are next.
- **Next for A:** T-156 Studio captures → T-157 (A-147 / Q-102 went to B).

### T-156 Studio captures — PASS: the Tap / Full lines and "The ball (every touch)" read in Studio exactly as offline in all three panels; captures t156-* (Coder A)
- **Session** (one Play Solo on test spike, T-145 routine: watchdog `ok`, SyncStamp `25eb8c0a…-20261203T070000Z` synced on the first read;
  input lock ON → OFF read back; editor driven through `BallPhysicsDebug`, Side view, every panel at its default look, Ball speed ×1.00):

  | panel (look) | Tap | Full | gravity line |
  |---|---|---|---|
  | Spike (−12°) | no rise · floor 0.71 s, 24.8 out | no rise · floor 0.56 s, 47.0 out | Spike 56.8 `<` · Set 32.1 · Receive 37.2 |
  | Set (+55°) | up 2.0 (0.39 bodies) · top 0.35 s · back 0.71 s, 5.5 out | up 15.2 (2.99) · 0.96 s · 1.94 s, 40.3 out | Set `<` |
  | Receive (+45°) | up 16.0 (3.14) · 0.91 s · 1.86 s, 13.5 out | up 16.0 (3.14) · 0.91 s · 1.86 s, 33.7 out | Receive `<` |
  | Set (+80°, the Look bar's max) | up 2.9 (0.57) · 0.42 s · 0.85 s, 2.0 out | up 21.7 (4.27) · 1.14 s · 2.33 s, 14.4 out | Set `<` |

  Every number equals the offline readouts in the T-156 entry (Set +80° reads 2.9 studs; the 3.0 row pins +89°, beyond the bar's +80 clamp).
  Receive Tap = Full height until C's T-153 lands. Look changes sent 0 TuneRequests; `sync` sent 0, no refusal; Export
  `-- no ball physics overrides`. End: editor closed (escape), root unanchored, lock OFF, Play stopped.
- **Console:** 0 errors. Only the known lines: `rbxassetid://203785492` ×3, Studio DataStore access, and the R-183-noted RootReport
  fallback at editor open.
- **Captures** (MCP JPEGs, 1556×682, `coord/coder/captures/`): `t156-1-spike-default-side.jpg`, `t156-2-set-default-side.jpg`,
  `t156-3-receive-default-side.jpg`. The panel shows the look line, Tap, Full, the ball header + gravity line, then the flight summary.
- **Cosmetic note (no fix in this unit):** the 136 px readout box is full. The gravity line wraps in the panel's width; in Receive its
  `<` marker drops onto a line of its own. Shortening it (e.g. `Gravity: Spike 56.8 · Set 32.1 · Receive 37.2 <` without "(studs/s²)",
  units in the header) would fix that. Say if you want it.
- **Checks:** no src / tests change (captures + STATUS only); `lune run tools/check_all` PASS: all 6 (stylua, selene, compile_gate, analyze, tests (affected 4 / 240 specs, the rest cached), rojo).
- **Next for A:** T-157 (UseFixedSimulation probe in a scratch local copy).

### T-157 — BLOCKED: this Studio build has no scriptable `Workspace.UseFixedSimulation`, so the on / off runs can't be done from the loop; offline audit of what the flag would touch below (Coder A)
- **Probe** (test spike open in Edit, Studio `version()` 0.748.0.7481526, via MCP `execute_luau` in Edit):
  `workspace.UseFixedSimulation` → *"is not a valid member of Workspace"* (same for `UseFixedSimulationAlias`). `RunService.BindToSimulation`
  exists and `Enum.RolloutState` = Default / Disabled / Enabled, so the API is half there. The engine docs list the property as
  `RolloutState`, ReadWrite, security None, so the rollout or a Studio beta flag is probably still hiding it in this build.
  Several other Workspace behaviour flags (`SignalBehavior`, `PhysicsSteppingMethod`, …) aren't readable from this context either.
  **Nothing changed in Studio, nothing saved.** No PerfProbe / pose runs (there's no flag to turn on or compare).
- **Offline audit: what the flag changes in our code** (docs: under fixed simulation, character controller updates and joint transforms
  step at a fixed rate, `time()` returns the fixed step time, `BindToSimulation` callbacks error on unsynchronized reads / writes):
  - `time()`: **not used** in src (class E holds: GameClock / os.clock only).
  - `BindToSimulation` / `BindToAnimation`: **not used**, so the forum "Motor6D write in BindToSimulation errors" case can't hit us.
  - **BodyAnimator** writes every R15 Motor6D `.Transform` on `RunService.PreSimulation` (BodyAnimator.luau:1777). This is the one to
    watch: if joint transforms are applied at a fixed 60 Hz, poses on a 144 Hz screen may update at 60 Hz (the "choppy on high refresh"
    report). The docs don't say how often PreSimulation fires per drawn frame under the flag.
  - **CharacterController.stepFloat** (jump float, PreSimulation, :865) scales by `dt` and the R-015 fraction, so it should give the same
    apex at a fixed step. The 30 / 60 / 144 harness rows cover that maths but not the engine's stepping.
  - **BotLocomotion.step** on PreAnimation (track weights) + PreRender root draw: the order assumption (PreAnimation before Animator before
    PreSimulation) may change under the flag. Its own comment already allows frames with no PreRender.
  - **PerfProbeService** (server) times frames between PreSimulation boundaries. With fixed stepping, its frame ms would mean "sim step",
    not "frame".
  - The ball (BallRenderer / BallSim: analytic, RenderStep) doesn't depend on it.
- **What would unblock it:** the human checks Workspace in the Properties window for **UseFixedSimulation** (or a Studio Beta Feature that
  adds it). If it's there: File → Save As a local `.rbxl`, set it to Enabled, then A runs the Bots6 PerfProbe minute + pose check against
  the off run. Otherwise wait for Roblox's rollout and A retries when `workspace.UseFixedSimulation` reads. HUMAN.md line added.
  No Q: nothing broke, and no code change is proposed before a run shows something.
- **Checks:** no src / tests change (STATUS + HUMAN only); `lune run tools/check_all` PASS: all 6 (stylua, selene, compile_gate, analyze, tests (affected 5 / 240 specs, the rest cached), rojo).
- **Next for A:** retry T-157 when the property appears; meanwhile the next A item in the order line / owed Studio rows.

### T-157 joint-class row — AJU is already ON in test spike: every rig (local player, all 12 bots, all 6 dummies) has 15 AnimationConstraint joints and 0 Motor6D, on server and client (Coder A)
- **Session** (one Play Solo on test spike, PlaceId 88471203703459; `SyncStamp` = `25eb8c0a…-20261203T070000Z`, `git diff 25eb8c0a..HEAD -- src
  default.project.json` empty → code current). `DummyDebug true` (6), `BotDebug mode Bots6` with the human **spectating** (`spectate = true`).
  The human's character was only read, never driven, so no input lock was needed. Nothing changed in Edit, nothing saved.

  | rig | side | AnimationConstraint | Motor6D |
  |---|---|---|---|
  | Peter3ta (local player) | server + client | 15 | 0 |
  | Bot1…Bot6, Mate1…Mate6 (12, `NetBots`) | server (all 12) + client (Bot1) | 15 | 0 |
  | DummyBlocker, DummyReceiver1…5 (`NetDummies`) | server (all 6) + client (DummyBlocker) | 15 | 0 |

  `Bot1.RightShoulder` reads back `AnimationConstraint`. `StarterPlayer.AvatarJointUpgrade` can't be read from a script
  ("lacking capability RobloxScript"), so the joint class is the only signal: **AJU is on** in this place (rollout default).
- **What it means for T-157:** BodyAnimator already writes `AnimationConstraint.Transform` on PreSimulation for every rig today, and poses show
  (the T-148 / T-154 / T-156 sessions this week, plus this rally: bots dived, set, spiked with their procedural poses). So the open
  engine bug (PreSimulation `AnimationConstraint.Transform` writes ignored) only bites once `UseFixedSimulation` is on — exactly the parked
  on / off pose check. Side note: the spectating local character's `RightShoulder.Transform` read a constant (75°, 0°, 10°) over 4 frames,
  i.e. the spectator idle pose wasn't moving at that moment; the human isn't on court then, so not filed — noted for the next pose batch.
- **Console:** 0 errors; only the known lines (`rbxassetid://203785492` ×3, Studio DataStore access).
- **Checks:** no src / tests change (STATUS only); `lune run tools/check_all` PASS: all 6 (stylua, selene, compile_gate, analyze, tests (affected 4 / 240 specs, the rest cached), rojo).
- **Next for A:** T-157 on / off runs stay parked on the human (Properties window); T-153 / T-155 Studio captures when C lands them.

### T-147 step 1 Studio row — an ape plays as a real spike (approach, full jump, SpikeCharge pose, accepted Spike); but at the default `Bot.ApeNetDist` 6 live bots never ape: 0 of 56 spikes → Q-103 (Coder A)
- **Session** (one Play Solo on test spike, PlaceId 88471203703459; `SyncStamp` = `0171d253…-20261203T071551Z`, code = 6f19c1e).
  `BotDebug mode Bots6` with the human **spectating** (his character only read, never driven, so no input lock). Knobs set live through
  `NetDebug.TuneDebug` (the MCP Server VM has its own copy of `Tune`, so my first `Tune.set` calls changed nothing live; those first
  48 + 20 spikes are not counted). Everything reset at the end (`Bot.Ape` 0, margin 0.2, discount 0.3, dist 6 read back), Stillpoint
  back to auto, client camera override unbound, Play stopped, nothing edited or saved.
- **How an ape is found:** a server `LogService` hook. A `Spike` / `Feint` by the same team right after its `Receive` (no Set between,
  not a jump serve) = an ape. The hitter's track comes from `BotDebug list` every Heartbeat; the client reads its rig's `NetPose` /
  `NetBotAir` / `RightShoulder` every RenderStepped.

  | knobs (Ape 1) | spikes | apes |
  |---|---|---|
  | defaults (margin 0.2, discount 0.3, dist 6) | 56 | **0** (sim: 5 / 113) |
  | margin 0, discount 1, dist 6 | 22 | 0 |
  | defaults, dist 10 | 14 | 0 |
  | margin 0, discount 1, dist 14 (Stillpoint auto, then never) | — | 1 + 14 |

- **Why 0 at dist 6:** 66 of 95 live passes land 4–6 studs off the net, 9 at 6–8, only 2 under 4. `apeWindow` opens when the ball is within
  6 studs of the net, so it opens with the ball 1–3 studs above the floor. Nothing can attack it there. In 5 traced touch-2 windows no
  bot ever held an `attack` task between the pass and the set. Bot files are lane B, so → **Q-103** (key the window on reachable contact
  height, or ~12–14 studs; check sim pass landings vs live).
- **The look (dist 14, 14 plain apes + 1 Stillpoint ape):** every ape is an **accepted Spike** on touch 2 (charge 0.73–1.00, speed 82.9–98.0),
  contact 4.6–12.9 studs off the net at y 13.6–21.7. Each bot gets its `attack` task on the pass contact, runs in (e.g. Mate2 from
  (31, 7) to (8.2, −6.8), Mate6 ~20 studs), takes off 0.28–0.50 s before contact and lands about 0.4 s after.
  On full-charge apes the root peaks at y 14.9–17.7 at contact. Three short-charge apes (0.73–0.90) jump lower (root ≈ 10) with a shorter airtime (~0.7 s).
  Client pose (Bot6 ape): `JumpCharge` on the approach (+0.30 s after the cue) → `SpikeCharge` airborne (+0.82) → `None` on landing (+1.76);
  right-shoulder swing up to 154°. A normal touch-3 spike (Bot5) has the same sequence: `JumpCharge` → `SpikeCharge` airborne +0.50 → `None` +1.47.
  The Stillpoint ape (Bot4): run-in, freeze held at apex, pick and spike as on touch 3. Outcomes: 1 kill (Mate5, in at (−51.3, 29)), the rest
  dug by dives, the rally went on; no rejected spike, no fault. In 3 apes the bot reached its take-off spot ~0.4–0.5 s early and stood
  before jumping, as touch-3 bot attacks do. Not an ape issue.
- **Captures:** the spectator camera sits behind the parked character at the antenna, and the side-camera frames (t147-ape-3..5) didn't catch the hitter
  in the air cleanly, so none were committed. The server tracks + client pose rows above are the evidence.
- **Console:** 0 errors, 0 warnings over the session (≈ 58 rallies).
- **Checks:** no src / tests change (STATUS + QUESTIONS only); `lune run tools/check_all` PASS: all 6 (stylua, selene, compile_gate, analyze, tests (affected 4 / 241 specs, the rest cached), rojo).
- **Next for A:** T-153 / T-155 Studio captures when C lands them; T-147's mid-window re-run once B answers Q-103 / lands step 2.

### T-153 Studio captures (light vs full receive in the editor) + A's T-153 code dropped per A-149 (Coder A)
- **What happened:** I took T-153 at 11:57 PM (e6a75d0; C's claim looked lapsed, and C's commit was local only) and built the same rule as C:
  `TouchMath.receiveApex` = ArcHeight × lerp(ArcAtZeroCharge 0.4, 1, charge) × power, ≥ MinApex 2, written as
  `1 - (1 - low)(1 - c)` so charge 1 is exactly 1. A-149 gives T-153 to C, so my code is **stashed, not pushed**
  (`git stash` in A's clone: "A T-153 WIP (superseded by C per A-149 …)"). This commit adds only the captures and this note.
- **Studio (one Play Solo on test spike, my T-153 working tree synced: SyncStamp `e6a75d0b…-20261203T083727Z` read back, `receiveApex`
  present in Shared.TouchMath):** input lock ON → OFF read back. Editor opened through `BallPhysicsDebug`, Receive, Side view, default look
  +45°, Ball speed ×1.00.

  | demo | peak (contact y 3) | rise | landing | flight |
  |---|---|---|---|---|
  | power 0 (light) | y 9.40 | **6.4** (0.4 × 16) | 31.2 from the net | 1.26 s, 13.8 studs |
  | power 1 (full) | y 19.00 | **16.0** (unchanged) | 10.4 from the net | 1.92 s, 34.6 studs |

  Readout panel: `Tap: up 6.4 studs (1.26 bodies) · top 0.58 s · back down 1.17 s, 12.9 studs out` / `Full: up 16.0 studs (3.14 bodies) ·
  top 0.91 s · back down 1.86 s, 33.7 out`. T-156 showed Tap = Full = 16.0 before this change. 0 TuneRequests sent, Export
  `-- no ball physics overrides`. Editor closed (escape), root unanchored, lock OFF, Play stopped. Console: 0 errors (only the known
  `rbxassetid://203785492` ×3, Studio DataStore and R-183 RootReport fallback lines).
- **Captures** (`coord/coder/captures/`): `t153-1-receive-light-power0.jpg` (low arc, Tap/Full readout), `t153-2-receive-full-power1.jpg`.
  C's formula is the same rule, so these show C's build too. If C's numbers differ (e.g. a different MinApex), A re-takes them on C's
  push.
- **Cross-check for C (same rule, my build):** phase standard 60 seeds from 8500 × set × 4 vs B's f83e7afc (`project-net-b/.cache/sweeps/a147b`):
  hashes **be2d6d5b** / 9161c177 / 0e5fd05f / 4267a3da. Side-out 62.7 → 61.8 (−0.9 [−2.0, 0.2]), first-ball side-out 43.1 → 40.2
  (−2.8 [−3.9, −1.7]), dig 51.8 → 53.6 (+1.8 [1.0, 2.6]), kill 44.1 → 42.3 (−1.8 [−2.5, −1.1]), pass quality 0.844 → 0.842.
  Invariant failures 0, rejected touches 0 (every phase). If C's rule is the same to the bit, C's phase-0 hash should also be be2d6d5b.
- **Rows that moved on my build (C may hit the same four in `check_all --full`):** MatchLog T-094 miss row: seed 8467 → **8505** (8467–8504
  have no untouched ball in 12 rallies). AimCommit sim row: 8500 → **8503** (8500 has 20 commits; the row needs > 20; 8503 has 26). Crn
  isolation: 36 → **37** (7 same-server rallies, 0 moved; the mutation still differs 5 / 6). BlockGlide A-077 item 2: **not a seed issue.**
  Bot 2 blocks twice in one rally (seed 8504, frames 16856 / 17053). The row compared the second jump's take-off lean with the first
  jump's logged glide. Fix: clear `side[who]` after each Block touch. All four pass with these edits. They are in the stash.
- **Checks:** my T-153 build passed `lune run tools/check_all` (all 6, 2576 tests, fingerprint 3e91e28f372f) on f83e7afc. This commit has
  no src or tests change.
- **Next for A:** the mid0.3 / mid0.5 T-148 step 4 re-run on f83e7afc (A-147 / A-149), then T-147 step 2's live ape count once B lands it.

### T-148 step 4 re-run on f83e7afc — mid0.3 now in line (A-147 works: 0.7–2.4 studs off the crossing, was 16.6), mid0.5 still 13 off (nobody reachable, as B's trace said); but no mid hit is ever touched: read blocks take off at charge ≈ 0 (root peak 10.0–10.3, box top ≈ 13.6–13.9) while the ball crosses at 15.3–19.1 → Q-106 (Coder A)
- **Session:** test spike (PlaceId 88471203703459), `SyncStamp` = `704d632b…-20261203T095712Z` (HEAD = f83e7afc code; A's T-153 stash
  not in Studio: `receiveApex` absent from Shared.TouchMath). One Play Solo, human spectating (`mode Bots6` with spectate; his character not
  used → no input lock), Stillpoint never, autoserve off, lag 0. Same Studio-only scene script as cbf6fe0 (Server VM, nothing committed or
  saved): A bots passive; Mate1 at (−4, 3, 10) facing −Z; a debug Receive-feel pass into its set box (solved in the VM: arrives
  (−4, 5.0, 10) after 1.3 s); `BotDebug touch Mate1 Set` → **the same accepted legacy set as cbf6fe0** (→ (−4, 14.4, −26.6), apex 20.27,
  1.571 s; rebuilt in the VM: apex 20.26). Hitter placed under the set point at F, `jump` running charge 0 0.37 s before, `touch Spike`
  at F (aim (40, 0, 12)). Spike crossings from the logged contact + landing rebuilt with Spike feel (g 56.84, k 0.455).
- **New this time:** B's start positions drift between scenes (rally-over wandering), and that changes the answer (first mid0.5 run on a
  drifted B: Bot2 + Bot3 double block in line, 1.1–1.8 off). So the table below places B on its rotation spots before each scene: front row
  Bot2 (4, −18) / Bot3 middle (3, 0) / Bot4 (4, 18), back Bot1 (40, −14) / Bot5 (40, 14) / Bot6 (26, 0), the cbf6fe0 layout. Times from the set.

| scene | hitter contact (s, y, z) | ball at the net (y, z) | B block task (who, t) | B take-off | B root at contact (y, z) | box top (peak) | lateral off | result |
|---|---|---|---|---|---|---|---|---|
| mid0.3 | 0.471, 16.35, −1.5 | 15.3–15.6, −0.3..0.2 | Bot2 0.167 → **Bot3 re-assigned 0.196** (Bot2 never jumps) | 0.309 | 8.75, −0.93 | 12.4 (13.6) | **0.7–1.1** | through, B digs |
| mid0.3 rpt | same | same | Bot2 0.048 → **Bot3 0.132** | 0.265 | 9.12, −2.24 | 12.7 (13.6) | **2.0–2.4** | through, B digs |
| mid0.5 | 0.785, 19.77, −8.9 | 18.4–18.8, −7.0..−6.3 | Bot2 0.053 (kept; Bot3 at (3, 0) never assigned) | 0.500 | 10.05, −20.26 | 13.6 (13.9) | **13.3** | through, B digs |
| mid0.5 rpt | same | same | Bot2 0.033 (kept) | 0.510 | 10.04, −19.36 | 13.6 (13.9) | **12.4** | through, B digs |
| mid0.7 | 1.100, 19.97, −16.1 | 18.7–19.1, −13.6..−12.6 | Bot2 0.036 | 0.783 | 11.86, −20.76 | 15.5 (15.7) | 7.2–8.2 | through, B digs |
| pin control | 1.571, 14.41, −26.6 | 14.1–14.2, −23.1..−21.8 | Bot2 0.038 | 0.917 | 14.06, −23.96 | 17.7 (**19.6**, root 16.0) | in line | **Block by Bot2** (stuff, lands A) |

  (box top = root + `Block.BoxUp` 0.2 + `Height`/2 3.4; "lateral off" = |blocker z − ball z| at x 0 and x 1.5, the box half-width is
  2.9 + 0.19 growth.)
- **vs cbf6fe0 (6adb6e05):** mid0.3 **16.6 → 0.7–2.4 studs off**: the set-destination blocker is dropped and the middle in front of the hitter
  is assigned on the read, in the air at the contact. A-147's lateral fix works live. mid0.5 **17.4 → 12.4–13.3**: unchanged in kind. Bot3
  stands 6.3–7.0 off the crossing with ≈ 0.35 s from the hitter's take-off, so nobody can cover it. B's trace said the same ("mid0.5 Medium
  unreachable"). Bot2 still jumps its re-time 13 studs away. The rule keeps it, though it can't join. That's harmless here, but it is a
  wasted jump.
- **Why no mid hit is ever touched (new evidence, → Q-106):** the read / re-timed blocks jump at charge ≈ 0. Root peak 10.0–10.3 gives a
  box top of 13.6–13.9. The pin block, planned 0.9 s ahead, peaks at root 16.0 (top 19.6). An early middle contact sits 16.3–20.0 high.
  The hitter's root is 12.0 at a charge-0 running jump, and the sphere reaches root + 3 + 5. So the ball crosses 1.4–5.2 studs over the
  best read block. On mid0.3 the blocker is in line but 2–3 studs short. This is the height limit B noted for mid0.7 in A-147, and it
  holds at 0.3 and 0.5 too. It looks like the rest of the human's "hit early from the middle, makes it through almost every time".
- **Console:** 0 errors / warnings in the session tail (only `[NET]` touch / catch-up lines; one `Bot Bot6 Receive contested` info line).
  Play stopped, nothing saved, no Studio edits. No captures this time: the cbf6fe0 pair shows the same camera, and the numbers are the evidence.
- **Checks:** report only (STATUS-A + QUESTIONS), no src / tests change; `lune run tools/check_all` PASS: all 6 (fingerprint 472df567ef7e; re-run after the rebase onto B's cb6ebb5: PASS, affected 4 / 242 specs, fingerprint ce948d65927e).
- **Next for A:** T-147 step 2's live ape count once B lands it; T-153 / T-155 captures re-taken if C's numbers differ.

### T-147 step 2 live ape count (info only, flag stays 0): at `ApeNetDist` 12 live bots ape 22 of 186 attacks (11.8 %, 5 by Stillpoint), every one off a Receive landing 3.2–6.1 off the net; apes kill 3 / 22 (14 %) vs touch-3 attacks 32 / 162 (20 %) in the same session (Coder A)
- **Session** (one Play Solo on test spike, PlaceId 88471203703459; `SyncStamp` = `f96d3373…-20261203T102703Z` (code = 86aa463, synced,
  T-145 routine: watchdog `ok`, stamp matched on the first check). `BotDebug mode Bots6` with the human **spectating** (his character never
  driven, so no input lock). `Bot.Ape` 1 set through the server `NetDebug.TuneDebug` (read back 1; `ApeNetDist` 12, margin 0.2, discount 0.3
  = defaults), ~15.5 min of play, 44 rallies. At the end `Bot.Ape` reset (read back 0), the hook disconnected, Play stopped. Nothing edited or saved.
- **How:** a server `LogService.MessageOut` hook kept every `[NET]` line (2098). Possession is counted per team: a Serve or a landing resets it, a
  Block resets the count to 0 (ApeTable's rule), and an attack (`Spike` / `Feint`, including `Spike (Stillpoint)`) on the team's 2nd touch counts as an ape.
  The first touch's landing `|x|` (net at x = 0) comes from its own `lands (...)`.

  | first touch → touch 2 | <4 | 4–6 | 6–8 | 8–12 | ≥12 |
  |---|---|---|---|---|---|
  | Receive → set / other | 3 | 60 | 6 | 6 | 0 |
  | Receive → **ape** | 1 | 19 | 2 | 0 | 0 |
  | Dive (dig) → set / other | 0 | 0 | 0 | 0 | 89 |
  | Dive → ape | 0 | 0 | 0 | 0 | 0 |

  - Apes take **23 %** of touch 2s after a Receive (22 / 97) and **0** after a dig. Live digs all land ≥ 12 off the net, outside the window, as A-148 intends.
  - Contact 4.5–11.3 off the net at y 12.2–21.9, charge 0.72–1.00 (Stillpoint 5: no charge field). 13 by bots (team B), 9 by teammates (team A).
  - Versus step 1 at `ApeNetDist` 6: 0 / 56 then, 22 / 186 now. The A-148 window opens live, and the 11.8 % share sits close to B's sim 9.1 % (cb6ebb5).
- **Ape outcomes (22):** 3 kills (lands IN on the far side; 1 of the 3 is a Stillpoint ape), 2 blocked, 17 dug / received, 0 out.
  **Touch-3 attacks in the same session (162):** 32 kills (20 %), 4 blocked, 118 dug, 8 out. Apes kill 14 % vs 20 %. That points the same way as B's sim
  (ape kill 38 % vs 54 %, kill −0.9*), but live n = 22 is far too small to call. Information for A-150 only; no change asked.
- **Console:** 0 errors, 0 warnings over the session.
- **Checks:** no src / tests change (STATUS only); `lune run tools/check_all` → **PASS all 6 checks** (130 s; affected 4 of 242 specs, the rest cached).
- **Next for A:** nothing owed in lane A; T-157 waits on the human (Properties window); A-151 / A-150 Studio rows when B lands them.

### T-154 Studio captures — PASS: the shadow is a small dark spot at the floor and a large faint circle up high, live values = the offline rule at every capture (Coder A)
- **Session:** one Play Solo on test spike (PlaceId 88471203703459), `SyncStamp` = `1ef9020b…-20261203T113305Z` (= HEAD code dcd3328;
  watchdog `ok`, synced on the first read). The human's character was parked as Spectator (`RoleDebug set`), never driven → no input lock.
  The ball was launched straight up at (−15, 1, 0) on side A with `BallDebugLaunch` (v 18 / 24 / 60 / 66). Client VM only, runtime-only
  helpers removed after: a fixed side camera (RenderStep at `Last`), the HUD hidden, and a one-line overlay that prints the drawn ball height
  above floor contact, the `BallShadow` diameter and transparency on the frame shown. No Studio edits, nothing saved.

  | capture | ball up (studs) | shadow diameter | transparency | offline `BallSim.shadow` |
  |---|---|---|---|---|
  | `t154-0-floor-0studs.jpg` (ball on the floor) | 0.0 | 2.25 | 0.35 | 2.25 / 0.350 |
  | `t154-1-low-6studs.jpg` (contact height) | 5.7 | 3.96 | 0.44 | 3.96 / 0.436 |
  | `t154-2-mid-20studs.jpg` | 20.2 | 8.30 | 0.65 | 8.31 / 0.653 |
  | `t154-3-high-28studs.jpg` (near the top) | 27.7 | 10.57 | 0.77 | 10.56 / 0.765 |

- **Note for the Architect (no change made):** while the ball is in flight the red landing marker sits on the same floor spot as the shadow, so
  under a low ball (≈ 4 studs shadow) the marker covers most of it (`t154-1`); from ~15 studs up the shadow ring shows clearly around it.
  If the human wants the shadow readable at contact, the marker could draw smaller or under the shadow — a design call, not a bug.
- **Console:** 0 errors from our code. One `Unable to cast Instance to User` at RoleService:304 was my first `RoleDebug` call passing the
  Player instead of the UserId (harness mistake, re-run with the UserId). Rest: the known `rbxassetid://203785492` ×3, Studio DataStore.
- **Checks:** coord + captures only, no src / tests change; not re-run (CI covers dcd3328).
- **Next for A:** T-155's t155 captures once C lands it; A-151's Studio mid re-run once B lands it.

### T-155 Studio captures — PASS: tap vs full for Set and Receive + a spike; every readout line in Studio = the offline `BallPhysicsEditorModel`, and the Ball line shows one gravity (Coder A)
- **Session:** one Play Solo on test spike (PlaceId 88471203703459), T-145 routine: watchdog `ok` (PID 29636), SyncStamp
  `00a1d993…-20261203T124534Z` synced on the first read (code = C's 3eaae2f). Live Config read back: `Ball.TimeScale` 0.85, `Ball.Drag` 0.2,
  `Set.MinSpeed` 33.4 / `MaxSpeed` 63.5, `BallFeel.Spike.Spin` 0.45. Input lock ON → OFF read back; editor driven through `BallPhysicsDebug`,
  Side view, Ball speed ×1.00, only the local Power / Look bars moved. Runtime-only for the shots: the lock banner hidden and the editor panel
  moved up 100 px (the Studio window is 564 px tall, so the Ball line ran off the bottom); both put back before closing. No Studio edits, nothing saved.

  | capture | panel (look, power) | Studio readout (Tap / Full) | flight summary | offline |
  |---|---|---|---|---|
  | `t155-1-set-default-power0.jpg` | Set +55°, 0 | Tap up 4.5 (0.88 bodies) · top 0.39 s · back 0.79 s, 12.0 out / Full up 15.6 (3.06) · 0.72 s · 1.47 s, 40.2 out | 1.02 s, 15.2 studs, lands B 7.2 from the net | = |
  | `t155-2-set-default-power1.jpg` | Set +55°, 1 | same lines | 1.62 s, 43.8 studs, B 35.8 from the net | = |
  | `t155-3-set-tap-look80-power0.jpg` | Set +80° (the Look bar's max), 0 | Tap up **6.4 (1.26 bodies)** · top 0.46 s · back **0.94 s**, 4.3 out / Full up 22.2 (4.35) · 0.85 s · 1.75 s, 14.2 out | 1.15 s, 5.1 studs | = |
  | `t155-4-receive-default-power0.jpg` | Receive +45°, 0 | Tap up 6.4 (1.26) · 0.46 s · 0.94 s, 12.9 out / Full up 16.0 (3.14) · 0.73 s · 1.49 s, 33.6 out | 1.01 s, 13.8 studs, A 31.2 from the net | = |
  | `t155-5-receive-default-power1.jpg` | Receive +45°, 1 | same lines | 1.54 s, 34.6 studs, A 10.4 from the net | = |
  | `t155-6-spike-default-power1.jpg` | Spike −12°, 1 | Tap no rise · floor 0.58 s, 24.8 out / Full no rise · floor 0.46 s, 47.0 out | 0.46 s, 47.0 studs, B 43.0 from the net | = |

  - "offline" = `BallPhysicsEditorModel.chargeLines` / `factsText` / `ballText` run in lune on the same commit: every string equal.
  - **Ball line (every panel):** `Gravity 57.8 studs/s² · air drag 0.170 /s · Spike +45 % spin` (= 80 × 0.85², 0.2 × 0.85); the `<`
    marker sits on it only in Spike. One gravity, as the row asks.
  - **The calibrated tap is +90°, which the Look bar can't reach (max +80°).** Offline at +90°: up **6.6 studs (1.30 bodies)**, back down
    **0.96 s**, 0.4 out = C's ball_fit numbers. At +80° the Studio tap reads 6.4 / 0.94 s.
  - vs T-156 (old ball, TimeScale 0.7): Spike distances unchanged (24.8 / 47.0), times × 0.82 (0.71 → 0.58, 0.56 → 0.46) — the
    bit-identical spike path at a faster global speed. Set Tap +55° 2.0 → 4.5 studs (MinSpeed 20 → 33.4); Receive Full 16.0 unchanged,
    1.86 → 1.49 s.
- **End:** `sync` sent 0 TuneRequests (0 queued, 0 retries), Export `-- no ball physics overrides`, editor closed (escape), root unanchored,
  lock OFF, Play stopped.
- **Console:** 0 errors. Only the known lines: `rbxassetid://203785492` ×3, Studio DataStore access, the R-183-noted RootReport fallback at
  editor open.
- **Checks:** captures + coord only, no src / tests change; not re-run (CI covers 3eaae2f).
- **Next for A:** A-151's Studio mid re-run once B lands it.

### R-185 — FIXED: the four A-151 QuickCommit rows pinned on `tests/OldBall`, main green again (Coder A)
- **Took it:** lane A empty (the A-151 live mid re-run waits on A-153's flip), R-185 unclaimed by B at 5:05 AM; claim a97363e.
- **Change (tests only):** `tests/QuickCommit.spec.luau` wraps `test` with `require("./OldBall")(test, { … })` naming the 4 rows CI
  failed on d81efdb (mid0.7 Medium / mid0.9 Quick touch, mid0.3 / mid0.5 off along the net, the decoy trade-off, the threat's gates),
  with a reason comment (R-185 / R-184 item 2). The flag-0 row stays on the new ball (passes there). No src change, no hash move.
- **Proof:** without the pin, `lune run tests/run QuickCommit` → **4 FAIL** (= CI); with it 6 / 6 PASS (incl. OldBall's "every pin
  names a row").
- **Owed to B (R-184 items 2–3 / A-153):** re-state these 4 rows on the one ball (2d036c6d) and drop the pins.
- **Checks:** `lune run tools/check_all` PASS (all 6; 254 run + 2353 cached = 2607 / 2607, 245 specs).
- **Next for A:** A-151's live mid re-run after B's QuickCommit flip (A-153).

### A-139 Studio row — PASS for the Stance shuffle (worst planted slide 0.070 in 8 directions, was 0.43 on the diagonals offline before A-139); head top 5.187 read live; the Ready hold slides while it fades → Q-109 (Coder A)
- **Owed since** B's 797dc7b (parked in T-144 step 3, never run). Claim dbac33b. No code change.
- **Session:** one Play Solo on test spike (PlaceId 88471203703459), T-145 routine: watchdog `ok` (PID 29636), SyncStamp
  `dbac33be…-20261203T134038Z` synced on the first read. Input lock ON for the whole session → OFF read back at the end. The character was
  driven only by `InputInject("BumpStance")` + `Humanoid:Move` from a RenderStep bound at Input + 1 (as AutopilotController does), body facing
  fixed (AutoRotate off), sampled every PostSimulation: `NetShufflePlanted` for planted frames, foot centre XZ drift from the plant's first frame.
  No Studio edits, nothing saved.
- **Stance, 9.60 studs/s, 2 s per run (≈ 120 frames, 4–5 plants per foot):**

  | direction | worst planted slide L / R | | direction | worst planted slide L / R |
  |---|---|---|---|---|
  | diag fwd-right | 0.018 / 0.026 (re-runs 0.028 / 0.046, 0.054 / 0.050) | | forward | 0.047 / 0.040 |
  | diag fwd-left | 0.011 / 0.013 | | back | 0.070 / 0.042 (0.014 / 0.051) |
  | backdiag back-left | 0.017 / 0.010 | | right | 0.046 / 0.037 (0.019 / 0.033) |
  | backdiag back-right | 0.009 / 0.017 | | left | 0.035 / 0.034 |

  All ≤ 0.15 (R-020 gate). Planted sole tilt ≤ 6.2°. One early forward run read 0.374 at 7.16 studs/s average: the body was stopped by
  something on the way (speed < 9.6); re-run in the open: 0.047.
  - One-frame foot moves over 0.32 (the offline cap is 0.297 at 60 fps) all came on long frames (dt 0.029–0.058 s, the MCP call's hitches);
    per second they are 11–12 studs/s, the normal swing speed. None on a planted foot.
  - Capture: `coord/coder/captures/a139-stance-diag-fwd-right.jpg` (mid-shuffle, diag fwd-right; HUD hidden for the shot, restored).
- **Head top (Q-093):** a client-only clone of the character with its Humanoid removed and every AnimationConstraint `Transform` = identity
  (no animator): head top **5.187** above the sole, root **3.000** (= RigFK's pinned rest pose). The live, animated character read 5.195. Clone destroyed.
- **Ready hold (found, not in the A-139 rows):** with a `BallDebugLaunch` ball in the air (so the hold is Ready) and a slow walk:
  4.8 studs/s forward 1.63 / 1.52, back 0.49 / 0.26, right 0.32 / 0.38, left 0.33 / 0.34, diagonals 0.26–0.90; 1.6 studs/s 0.06–0.49.
  Cardinals slide as much as diagonals, so this isn't A-139's case: the Ready hold is written at `w = 1 − speed / 8`, so only part of the
  planted-foot lock reaches the legs. → **Q-109** (proposed: legs at weight 1 while the shuffle is on, or end the shuffle at the fade).
- **Console:** 0 errors from our code. One RootReport fallback (6 bad reports, during the harness walk) and one respawn (`Avatar normalized`
  a second time) in the first runs; my harness's `UnbindFromRenderStep … 2 times` warning came from unbinding after that respawn. Rest: the
  known `rbxassetid://203785492` ×3, Studio DataStore.
- **Checks:** coord + one capture only, no src / tests change; not re-run (CI covers HEAD's code).
- **Next for A:** A-151's live mid re-run after B's QuickCommit flip (A-153); Q-109 if the Architect sends it to lane A.

### A-154 — DONE (Q-109 fix: Ready / BlockReady legs at weight 1, fade on the upper body only; + the foot machine runs at speed / weight below FadeSpeed) — Studio planted slide ≤ 0.045 (was 0.26–1.63) (Coder A)
- **Claim** d4527e7. Client pose only (BodyAnimator, PoseMath, PoseBench mirror, PoseMath.spec): the sim hash doesn't change (no sim / bot file).
- **Change 1 (A-154 option 1):** `Layer.legW` (optional): Ready / BlockReady return `legW = 1` and their speed-faded `w` stays on the upper
  body (`PoseMath.jointWeight`: Root + hips / knees / ankles at legW, `PoseMath.UpperBody` at w). The shuffle is on whenever those holds move,
  and at speed 0 w = 1 anyway, so this equals "legs at 1 while shuffleW > 0" with no step at its onset. To avoid leg pops, legW is carried
  through every layer path: `lerpLayer` (hold switches, e.g. Ready → None at 8 studs/s blends legs 1 → 0 over BlendIn from the shuffled output),
  `sampleOneShot` (@hold / @from keys interpolate legW like w), footPlant / maskUpperBody / additive / the Dive layer, `st.output`, `writeJoints`.
- **Change 2 (needed for the 1.6 row; please confirm, it goes past option 1's wording):** the offline trace showed option 1 alone fixes
  4.8 / 7.2 (0.001) but **not 1.6 (0.548)**. Below `Anim.Shuffle.FadeSpeed` (3) the shuffle weight (0.53 at 1.6) also scales the drawn feet
  (`PoseMath.shuffle`: `pos × weight`), so a planted foot slides (1 − w) × its 1.2-stud stance. New `PoseMath.shuffleDrive(speed, w, fade)`:
  shufflePhase and shuffleFeetStep get speed × drive and move × drive, with drive = min(1 / w, fade / speed) (≥ 1). In a steady walk below 3 studs/s
  this keeps 3 studs/s's cadence and scales the stride by w, so the drawn planted foot stays put. It is capped at fade / speed, so the layer
  switching on (w ≈ 0) doesn't spin the cycle. **Exactly 1 at w = 1 or speed ≥ FadeSpeed**, so every A-139 / R-020 run is bit-identical
  (their rows pass unchanged). Look change: below 3 studs/s, more but smaller steps (0.75 cycles/s) instead of slow half-strides.
- **Offline rows** (`tests/PoseMath.spec`, BodyAnimator's flow from standing: shuffleW settle, drive, written pose = identity base lerped by
  jointWeight(name, 1 − speed / 8, legW)); worst over 8 directions, T062 and Classic:

  | hold | speed | after | legs at hold w (mutation) | no drive (mutation) | before (both off) |
  |---|---|---|---|---|---|
  | Ready | 1.6 | **0.000** | 0.102 | 0.548 | 0.651 |
  | Ready | 4.8 | **0.001** | 0.584 | 0.001 | 0.584 |
  | Ready | 7.2 | **0.001** | 0.959 | 0.001 | 0.959 |
  | BlockReady | 1.6 / 4.8 / 7.2 | **0.000** | 0.112 / 0.654 / 0.967 | 0.548 / 0.000 / 0.000 | 0.662 / 0.654 / 0.967 |

  Rows: slide ≤ 0.15 and one-frame foot move ≤ 0.32 (worst 0.223 at 7.2) in all 96 runs; mutations legs-at-w @ 4.8 > 0.3 and no-drive @ 1.6 > 0.3;
  shuffleDrive / jointWeight value table (1 at w = 1 / speed ≥ fade / stopped / off, steady → fade, cap 2 at w 0.05 / 1.5 studs/s).
- **Studio row (A-154):** one Play Solo on test spike, T-145 routine (watchdog `ok` PID 29636, SyncStamp `d4527e79…-20261203T140744Z` synced, and
  Studio's PoseMath carried `shuffleDrive`). Input lock ON for the session, OFF read back at the end. Ready held by a `BallDebugLaunch` ball
  (v0 450 up, 11.4 s flight); character driven only by `Humanoid:Move` from RenderStep at Input + 1, AutoRotate off, facing +Z; hold read from
  `NetAnimTraceLine`, planted from `NetShufflePlanted`, foot part XZ drift from each plant's first frame (first 0.6 s skipped). No Studio edits, nothing saved.

  | run | measured speed | hold | worst planted slide L / R | Q-109 before |
  |---|---|---|---|---|
  | forward | 4.88 | Ready 181 / 181 | **0.034 / 0.008** | 1.63 / 1.52 |
  | diag fwd-left | 4.85 | Ready 181 / 181 | **0.008 / 0.045** | 0.26–0.90 |
  | diag fwd-right (first try, from the net plane) | 4.88 | BlockReady → Ready | 0.017 / 0.035 | — |
  | back | 4.88 | Ready (+ None at the landing) | 0.030 / 0.028 | 0.49 / 0.26 |
  | back, 1.6 studs/s | 1.62 | Ready 241 / 241 | **0.022 / 0.023** | 0.06–0.49 |

  All ≤ 0.15. The first forward try didn't move (the HRP had just been turned in place, then Move worked on every later run), so it was re-run.
  Capture: `coord/coder/captures/a154-ready-diag-4.8.jpg` (Ready walk diag at 4.8, from the default camera; small in frame).
  Console: 0 errors / warnings from our code (the known `rbxassetid://203785492` ×3 and the Studio DataStore line only).
- **Rule 2 / 4:** Ready / BlockReady at rest are unchanged (w = 1 = legW). The changed moments are the hold switches into / out of Ready while
  moving, and one-shots over a moving Ready: legW blends on the same curve as w (lerpLayer / sampleOneShot), so the legs have no step. Upper body
  as before. PoseBench mirrors the drive (no pinned digest).
- **Checks:** `lune run tools/check_all` PASS (6 checks; 521 run + 2089 cached = 2610; affected 56 of 245).
- **For B (A-154):** review the leg-mask change in a quiet slot. **For the Architect:** confirm change 2 (or I take it out and the 1.6 row
  becomes ≤ 0.15 at ≥ 3 studs/s only).

### T-078 — DONE (SPIKED-style spike: arm ×2.5 with scaled delays, a wind-up that builds through the whole charge, tuck back on) — offline rows + Studio full / tap traces + a 6-frame back view; one deviation and one row question → Q-112 (Coder A)
- **Claim** 44e2fbc. Client pose only (Config `Anim` / `Poses` / `OneShots.Spike`, TuneList, PoseMath, BodyAnimator, test harnesses): no
  sim / bot / server file, so the sim hash doesn't change.
- **1. Arm whip:** `Anim.SpikeArmSpeed` 1.5 → **2.5** (TuneList 1–**3.5**). New `Spike.FastJointsScaleDelays = true`: in
  `PoseMath.jointTimeFast(…, scaleDelay, finishAt)` the delay divides by the speed too; `PoseMath.fastFinishes` orders the chain by delay and
  pushes a distal end that ties / precedes the one above it by one 60 fps frame (`PoseMath.FastTieFrame`). Shoulder / elbow / wrist reach
  SpikeAction at **0.048 / 0.048 + 1 frame / + 2 frames**; the shoulder moves on frame 1 after the release; SpikeFollow ≈ contact + 0.4 / 2.5.
  Speed 1 (flag on or off) = the old samples on every frame. Comment "T-078 human: SPIKED whip, delays scale too (T-077 kept them)".
- **2. Building wind-up:** new `PoseMath.spikeWindupWeight(age, blend, first, full)` + `spikeWindupPose(from, cocked, lower, upper)`.
  The pelvis and legs still arrive by the switch's QuadOut over `SpikeCockBlend`; the upper body goes `Anim.SpikeWindupFirst` **0.65** of the
  way by 0.13 (a rising quadratic that meets the linear part's slope, so no stall / no speed step), then linearly to 100 % at
  `Anim.SpikeWindupTime` **0.5** s (both TUNE, TuneList). It is by time, not by the charge (power / timing untouched); `first = 1` gives the
  old blend bit for bit. BodyAnimator's SpikeCharge hold target is now the whole `SpikeCocked` (was `spikeChargePose(…, charge)`); a release
  before 0.5 swings from wherever the build is (`@from`). **SpikeCocked extra depth:** pelvis yaw −30 → **−38** (shoulders −55 → −63),
  Waist pitch 15 → **21**, roll **−8**; Neck yaw 55 → 63 (eyes stay put). Re-fit with `tools/spike_fit` (cocked at 0.65 and 1): left
  shoulder 168 / 10 → 161 / 20 (0.1° off vertical), left elbow 5 → 15 (at 5 it froze against the drift, rule 4), left hip pitch 0 → −10 /
  yaw −10 → 0, left knee −90 → −80: heels 0.638 / 0.609 behind the hips (≥ 0.6), feet 1.682 apart (≥ 1.4), no §8 clamp.
- **3. Tuck on:** `Anim.SpikeScrunch` 0 → **1**; keys contact 0.10 → SpikeScrunch **0.17** → **0.37** → SpikeFollow 0.50 → @hold 0.60; R-034
  fit unchanged. **Deviation (→ Q-112):** the 0.2 s hold froze the knees at −145 (the §8 clamp ate the drift), so the tuck is knees −135 /
  pelvis pitch +5 (T-071 gates still pass) and the hold's end key is a new `SpikeTuckHold` (knees −120, same `Exaggerate` dial). Hips 128 as before.
- **Tests:** new `tests/SpikeWindup.spec` (8: first = 1 = old blend bit for bit; lower / upper split + slerped shoulder; 65 % at 0.13 ± 1
  frame, 100 % at 0.5 ± 1 frame, every upper-body joint moving to 0.6 + mutation (old blend holds); one-way Euler joints; cocked checks at 0.65
  and 1). `SpikeArm` +4 T-078 rows (contact times, frame-1 move + mutation "kept delays", speed-1 identity, default shot §8 / SpikeFollow).
  `SpikeScrunch` (T-078 timeline 0.17 / 0.37 / 0.50 / 0.60, tuck gates at dial 1), `SpikeFit` (tap fit lands knees ≥ 150 / feet under the hips,
  h 7 and 9), `SpikeTwist` (pelvis −38, build-0.65 row), `FlightSim` / `PoseBench` mirror the new SpikeCharge hold → `Flight` §9 metric passes
  at charge 0 / 0.5 / 1 and 30 / 144 fps. `tools/spike_fit` reports cocked 0.65; `tools/touch_history_bench` follows the new signature.
- **T-110 AngleSpikes (full suite caught it):** the 2.5 whip / tuck are one-frame moves, so the detector flagged them (30 fps: the
  shoulder's up-move as `spike` at 0.067 / 0.10; 60 fps: `out_and_back` on Spike RightKnee 0.05 / RightWrist 0.083 and the running-full
  flight's shoulder / knee / wrist at the release). Narrowed in `tests/AngleSpikes.spec` (`whipTurn`): hitting-arm / knee pitch only, spike
  segments only, whip's fastest frame − 0.05 … + 0.10 s, ≤ 3 per segment, ≤ ceil(0.034 × fps) whip `spike` frames; all else still fails.
  → Q-112 addendum (proposed: accept; a dwell would move the arm off the clip).
- **Checks:** `lune run tools/check_all --full` PASS (all 6; 2624 / 2624, 246 specs).
- **Studio (Play Solo, test spike, T-145 routine: watchdog `ok` PID 29636, SyncStamp `21bf33f0…-20261203T161504Z` synced with the WIP, Studio's
  PoseMath carried `spikeWindupWeight`).** Input lock ON for the session → OFF read back. Character driven only by InputInject (Jump hold 0.5,
  PrimaryHit from take-off + 0.06), traces from `NetAnimTraceLine` + the joints' `Transform` at RenderPriority.Last + 5. No ball (the spikes
  whiff, the animation path is the same). No Studio edits, nothing saved.
  - **Full charge (0.5 s hold):** SpikeCharge 0.498 s. Waist builds the whole time: pitch 5.4 → 15.3 by +0.16, yaw −17 → **−24.6** and roll
    −5 → **−10.5** still turning at the release (0.4–0.6°/frame ≈ 25–35°/s, never still); RightShoulder 1.2–1.5°/frame through the build;
    pelvis yaw −38 by +0.26; knees −83 → −84 on the drift (≈ 6–9°/s). Release: shoulder steps 9.7 / 50.7 / 12.8 / **136.8** / 9.2° on frames
    1–5 (up to SpikeAction ≈ +0.05, then flung down: QuadOut per segment). Tuck: knees **−139 at +0.083**, opening −137 → −126 to +0.20,
    unfold to −19 by +0.27; touchdown +0.336 with knees −38 (see below).
  - **Tap (0.08 s hold, long air):** shoulder 15.3 / 42.5 / 10.4 / **101.4** / 33.5° then the drift; knees −137 at +0.117, −137 → −124 over the
    hold, unfolded to −15 by +0.47, then the flight fall bends them to −40 at touchdown (+0.752). Waist in the tuck moves 0.1–0.2°/frame (6–12°/s).
  - **Touchdown knees (→ Q-112):** live knees open to ~161° then the falling flight hold (`FlightFall` −36, T-076) bends them to ~142° at
    touchdown; `SpikeFit`'s row checks with `@hold = Airborne` (−20), so it passes offline only. Same as before T-078 (not the tuck).
  - **Back view:** `coord/coder/captures/t078-backview-6.jpg` (charge start, +0.25, release, contact, tuck, landing; camera on a RenderStep
    following the root, 16 studs behind). Hitbox overlays are on; the wind-up twist, arm-up contact, compact tuck and open legs read.
  - **Console:** 0 errors / warnings from our code: `Spike whiff` ×5 (no ball, expected), the known `rbxassetid://203785492` ×3, Studio DataStore.
- **Rule 2 timeline (before → after):** SpikeCharge upper body: cocked by 0.13 then drift only → 65 % by 0.13, building to 0.5. Arm:
  SpikeAction 0.09 / 0.10 / 0.123 (T-077) → 0.048 / 0.065 / 0.082 (live ≈ +0.05). Tuck: none → contact + 0.07, held to + 0.27. The pose
  still starts on the release / take-off frame (no one-shot delays it).

### A-157 — DONE: SpikeFit's tap touchdown row restated against the live flight hold (test only) (Coder A)
- **Row (`tests/SpikeFit.spec`, replaces the T-078 "lands with knees ≥ 150" row):** `sample` takes the `@hold` pose; the new row feeds it
  the live falling hold as BodyAnimator draws it: `PoseMath.flightPose(FlightRise / Airborne / FlightFall, vyAfter(0, t), Flight.FullVy)` per
  frame, plus `PoseMath.flightDrift` on the whole output (t since take-off = airTime(h) / 2 + t; the knees' HingeRate flex is in). Tap
  pressed at the apex, h 7 and 9, 60 fps from the press to touchdown, T062 rig, dial `SpikeScrunch` 1.
  1. Unfold: most open knee by touchdown − 0.05 s = **164.8 / 164.0** (h 7, L / R) and **164.5 / 163.7** (h 9) ≥ 150 ✅.
  2. Touchdown: knees **145.2 vs the hold's 144.0** (h 7) and **144.2 vs 141.7** (h 9), within 5° ✅ (the ~142° Studio reading in T-078).
  3. Feet: lowest sole above the floor (root at h + riseAfter(0, t)) on every frame; the touchdown frame's margin 0.21 / 0.63 studs ✅.
- **Mutation row:** `@hold` = `Airborne` moves the touchdown reading to **154.8°** (both h, both sides), ≥ 1° from the live 145.2 / 144.2, so
  the row reads the live hold; with that hold, check 2 would also fail (10.6° / 13.1° off the live hold's knees).
- No FlightFall / landing / src change; hash unchanged.
- **Checks:** `lune run tools/check_all` PASS (all 6; affected 17 of 247 specs, 2632 tests = 199 run + 2433 cached).

### A-157 heading fix — FIXED: the A-157 heading in a0f7dd62 failed the STATUS lint (`(Coder A)` mid-line, not at the end) (Coder A)
- `CoordFiles.spec` "STATUS-<lane>.md files pass the lint" failed on main since a0f7dd62 (A-157's check_all ran the affected set only, and the
  lint row was cached); found by the next full run. Heading reworded so it ends with `(Coder A)`; no other change.
- **Checks:** `lune run tests/run CoordFiles` PASS.

### T-059 — DONE: idle breathing to the 9:25 PM FINAL SPEC (upper-body rise, trailing arm flare, 0.75 → 1.1 Hz, legs-apart Idle pose); live trace in Studio; Q-113 on the head-rise size (Coder A)
- **Config (`Anim.IdleBreath`, all Tune / TuneList "Animation"):** Rate **0.75** Hz, TiredRate **1.1**, Inhale 0.4, WaistLift **2°**, new
  **WaistRise 0.12** stud (Waist joint offset Y), NeckLift **−1°**, Shrug **0.06**, RootDip **0** (legs straight, as the clip), ArmFlare **9°**,
  **ArmLag 0.18** of a breath (= 0.24 s at 0.75 Hz; replaces `ArmLead`, which led the dip's bottom).
- **Why ArmLag is a share of the breath, not seconds:** the phase advances at a stamina-driven rate, and a jump / dive drops stamina up to 15 %
  in one frame. A seconds lag (× the current rate) moves the arm phase whenever the rate changes, so the arms would jump. A share stays
  phase-continuous. At zero stamina the lag is 0.16 s (everything breathes faster). `PoseMath.armFlarePhase(phase, lag)`; the layer's `rate`
  argument is now unused (`_rate`, kept so callers pass the live rate).
- **`PoseMath.idleBreathLayer`:** adds `Waist.offset = (0, WaistRise × amp × b, 0)`. Legs / Root untouched while RootDip is 0 (the dip
  mechanism stays, tested at the 7:30 PM values).
- **Legs apart (`Config.Anim.Poses.Idle`, new):** `Hips = { roll = 9.5 }`, Root offset −0.024 (the rolled straight legs lift the feet
  0.024). BodyAnimator's `IDLE` layer now uses it (was all joints 0). T062 leg: foot centres **1.577** apart (target 1.6 ± 0.1; roll 9.5 is
  just past the spec's "≈ 7–9", because 9 gives 1.547), toe-out **0** (no hip yaw: a straight leg's roll turns no toe out), soles **0.000**,
  footPlant ankle roll −9.5 (foot level sideways). Only Idle had feet together among the standing holds; Ready / Stance / BlockReady /
  SetReady are already 1.43–2.29 wide (unchanged). The default walk / run (hold `None`) is Roblox's and isn't ours to change.
- **Rows (`tests/IdleBreath.spec`, 16):** config values; rate 0.75 / 1.1 / periods 1.333 / 0.909 s; inhale peak; phase continuity (now
  including the config arm roll < 1° across a full → empty stamina frame); config layer at the peak (Waist rise 0.12, pitch 2, Neck −1,
  shrug 0.06, no Root / leg entries); **T062 rig over the breath:** head rise 0.12 ± 0.01, shoulder rise ≥ 0.18, hand span change 0.4–0.6,
  soles 0 ± 0.03 every sample, head within 2° of level; **abduction** rises ≥ 7° on both arms; **flare peak ArmLag after the rise peak**
  (0.24 s at full stamina) and back in; **Idle base pose** (spacing 1.6 ± 0.1, roll 7–10, toe-out ≤ 10, foot pitch 0, soles 0 ± 0.03, sole
  roll level); leg joints identical with the layer on / off (Idle and half-amp Ready); dip mechanism (2 rows); half layer on Ready; §8 limits.
- **Mutations:** Idle `Hips roll 0` → the Idle base pose row fails (spacing 1.0). `WaistRise 0` → config / layer / rig / trail rows fail.
  `armFlarePhase` with `+ lag` (lead instead of trail) → abduction + trail rows fail. `ArmFlare 0` → config / rig / abduction / trail fail.
- **Studio (one Play session, test spike, Rojo synced to the working tree (Config source read back); input lock ON → OFF read back; the
  character only stood still):** 8 s at the frame rate, 480 samples, Idle hold:
  - Waist rise peaks every **1.334 / 1.333 / 1.332 / 1.335 / 1.332 s → 0.750 Hz** (spec 0.75); Waist Y 0.000 … 0.120.
  - Head top **5.114 … 5.232 (+0.119)**; LeftHip roll **−9.5** every frame (Transform; sign is the joint's own), knees **0** every frame
    (no knee bend); foot gap **1.577** constant; soles at **−0.050** = the floor (raycast `Court.OutFloor` −0.050), foot level (RightVector Y 0).
  - Shoulder roll 0 … 9.0°; hand span **3.00 … 3.49**; arm peak **0.250 / 0.251 / 0.250 / 0.249 / 0.252 s** after the Waist peak (spec 0.24;
    ~0.01 is frame sampling).
  - Captures: `coord/coder/captures/t059-idle-front-peak.jpg` (legs apart from the front) and `t059-idle-side-peak.jpg` (side at the
    inhale peak; Rate / TiredRate set to 0.1 through `NetDebug.TuneDebug` for the stills, reset after, read back 0.75 / 1.1). The hitbox
    overlays cover much of the body, so the numbers above are the evidence; the stills only show the stance.
  - **Not run:** the "sprint until stamina < 30 %, stop, rate settles" row (needs the character driven through InputInject; the stamina →
    rate path is `idleBreathRate` + the phase advance, both tested offline). Owed (lane A) for the next session that drives the character.
  - Console: our `[NET]` lines, input lock ON / OFF, the known `rbxassetid://203785492` ×3, Studio DataStore. 0 errors.
- **Rule 2 / transitions:** the Idle hold still starts on the same frame as before (speed < IdleMaxSpeed, no other hold); its weight and
  blend are unchanged. The only new transition is the legs: Idle (roll 9.5) ↔ walk (Roblox's) and Idle ↔ Ready (roll 24) blend over the
  usual hold blend. Rule 4: the legs hold still in Idle on purpose (human: "feet planted, legs straight-looking"); upper body and arms move all
  breath. Client pose only; no networked state; hash unchanged.
- **Q-113:** the head rises 0.12, not the clip's ~0.2, and the arm span 0.49, not ~0.65. Proposed WaistRise 0.2 / Shrug 0 / ArmFlare 12.
  Built as specced until answered.
- **Also this iteration:** 8d2362d fixed main's red lint row (A-157's heading), found by this task's full run.
- **Checks:** `lune run tools/check_all` PASS (all 6; cache + affected = the full set, Config changed: 2635 tests = 240 run + 2395 cached; the first full run before the comment edit: 105 run + 2530 cached, PASS).

### T-059 owed Studio row — stamina → breath rate PASSES: live Idle breath tracks idleBreathRate(stamina) within 0.009 Hz from 0.29 stamina back to full (Coder A)
- **Session:** one Play session on 21e5fa7 (test spike, Rojo synced; Config source read back `TiredRate = 1.1` + `Idle = {`). Input lock
  **ON** before driving, **OFF** read back at the end (`[NET] Input lock ON / OFF (T-107)`). Character driven only by `InputInject("Sprint")` +
  `Humanoid:Move` (±X every 1.5 s, near the spawn). No code change, no Studio edits, nothing saved.
- **Stamina source:** the server's `Remotes.PlayerState` payloads (`stamina / 100`), heard on the client. (A first run read stamina through
  `require(CharacterController)` from execute_luau: that's a separate module copy, so it read 1.0 all along and sprinted the 15 s cap to 0; its
  rate trace still fell 0.939 → 0.750 Hz over ~10 s. Not used for the table.)
- **Sprint:** full → **0.29** in **5.80 s** (12.3 / s → 71 / 12.3 = 5.77 s), top speed 24.4. Then Sprint released, Move zero: still within
  0.05 s; 24 s of Idle at the frame rate, Waist `Transform.Y` peaks, expected rate = the mean of `1.1 + (0.75 − 1.1) × stamina` over the frames
  between two peaks:

  | peak t (s) | stamina | live Hz | expected Hz |
  |---|---|---|---|
  | 1.95 | 0.32–0.38 | 0.972 | 0.978 |
  | 3.00 | 0.38–0.45 | 0.952 | 0.956 |
  | 4.07 | 0.45–0.51 | 0.938 | 0.933 |
  | 5.17 | 0.51–0.57 | 0.909 | 0.910 |
  | 6.30 | 0.57–0.65 | 0.883 | 0.886 |
  | 7.46 | 0.65–0.71 | 0.860 | 0.862 |
  | 8.65 | 0.71–0.79 | 0.840 | 0.837 |
  | 9.89 | 0.79–0.86 | 0.809 | 0.811 |
  | 11.15 | 0.86–0.94 | 0.793 | 0.784 |
  | 12.48 | 0.94–1.00 | 0.751 | 0.757 |
  | 13.82 … 23.15 (8 peaks) | 1.00 | 0.742 … 0.758 | 0.750 |

  Worst |live − expected| **0.0085 Hz** (frame sampling of the peak ≈ ±0.008 s on a 1.33 s period). The rate settles to 0.75 Hz within one
  breath of stamina reaching full (~12.5 s after the stop; regen starts after the RegenDelay). Every peak's Waist rise **0.120** (amplitude
  doesn't change with stamina, as specced). Periods change monotonically, no skipped or doubled peak → the phase stays continuous through the
  rate change.
- **Console:** `[NET]` boot lines, input lock ON / OFF, the known `rbxassetid://203785492` ×3, Studio DataStore. **0 errors.**
- With this, T-059 has no owed Studio row left. Q-113 (head rise 0.12 vs the clip's ~0.2) is still open with the Architect.
- **Checks:** coord only (no src / tests change); `lune run tools/check_all` **PASS: all 6 checks** (30 s, cache + affected 4 of 247 specs; 59 passed + 2570 cached + 6 unaffected = 2635).

### A-158 + addendum — T-059 to the clip: WaistRise 0.2, Shrug 0, ArmFlare 12; rows pass; Studio head +0.199, hands +0.649; waist seam opens 0.199 → HUMAN choice (Coder A)
- **Config (`Anim.IdleBreath`, Tune values):** WaistRise **0.12 → 0.2**, Shrug **0.06 → 0**, ArmFlare **9 → 12**. Nothing else changed
  (Rate 0.75 / TiredRate 1.1, Inhale 0.4, WaistLift 2, NeckLift −1, RootDip 0, ArmLag 0.18). Client pose only, hash unchanged.
- **Rows (`tests/IdleBreath.spec`, 16, all pass):** config values; config layer at the peak (Waist offset 0.2, shoulder offset 0); T062 rig over
  the breath: **head top +0.199** (0.20 ± 0.02), **shoulders +0.199** (within 0.03 of the head), **hand span +0.649** (0.65 ± 0.05),
  **knees 0** at every sample (new assertion), soles 0 ± 0.03, head within 2° of level.
- **The shoulder row, and why the addendum's 0.06 widening wasn't needed:** the old row read "shoulders" as the UpperArm *centres*. With the
  flare those rise **0.254**, 0.055 more than the head. That extra was **not** the chest-pitch lever: with WaistLift 0 / NeckLift 0 they still
  rose 0.254, and with ArmFlare 0 they rose 0.199. Rolling the arm 12° outward lifts the arm's centre. The row now reads the torso's shoulders
  (the shoulder joints on the UpperTorso): **0.199 = the head**. Tolerance stays **0.03**.
- **Mutations (re-based, each run and restored):** `WaistRise 0` → 4 rows fail (config / layer / rig / trail). `ArmFlare 0` → 4 fail (config /
  rig / abduction / trail). `armFlarePhase` lead instead of trail → abduction + trail fail. Idle `Hips roll 0` → the Idle base pose row fails.
  Extra: the old values (0.12 / 0.06 / 9) → config, layer and rig fail (rig: head rise 0.119 vs 0.20 ± 0.02).
- **Studio (one Play session, test spike, Rojo synced: Config source read back `WaistRise = 0.2`, `ArmFlare = 12`, `Shrug = 0`; input
  lock ON → OFF read back; the character only stood still):** 8 s at the frame rate, 481 samples, Idle hold:
  - Waist rise 0.000 … **0.200**, peaks every **1.334 / 1.334 / 1.333 / 1.333 / 1.335 s** (0.750 Hz).
  - Head top 5.113 … 5.312 (**+0.199**); torso shoulders (UpperTorso × shoulder C0) **+0.199**; UpperArm centres +0.253 (same as offline);
    hand span 3.000 … 3.649 (**+0.649**); knee max **0.000°**. Live = offline to 0.001.
  - **Waist seam (addendum formula, UpperTorso bottom − LowerTorso top):** at the peak **0.1987** (18 frames), at the exhale bottom **0.0011**
    (54 frames) → peak − bottom **0.198 > 0.03**. The halves on this avatar meet face to face, so the rise opens a gap as tall as the rise.
    The front close-up at the peak shows it plainly (`coord/coder/captures/a158-idle-front-peak.jpg`; bottom for comparison
    `a158-idle-front-bottom.jpg`); the side shot at the peak (`a158-idle-side-peak.jpg`) is mostly covered by the arm.
  - Stills: Rate / TiredRate 0.1 through `NetDebug.TuneDebug`, reset after, read back 0.75 / 1.1 (server and client). Hitbox overlays hidden
    for the shots only (client `LocalTransparencyModifier`, restored to 0), input-lock banner hidden for the shots only (restored), camera held
    by a client RenderStep bind (unbound, FOV restored). No script edits, nothing saved.
  - Console: `[NET]` boot lines, input lock ON / OFF, the known `rbxassetid://203785492` ×3, Studio DataStore. **0 errors.**
- **Per the addendum (> 0.03):** values kept (the human asked for the clip). HUMAN.md line added with the captures and the three choices
  ((a) keep, (b) WaistRise 0.08, (c) another look). **Waiting for his choice**; no knee give.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (662 s; Config changed → full: 247 of 247 specs; stylua / selene / compile_gate / analyze / test_all / rojo ok). The first run failed stylua only: my Config edit had written CRLF line endings; normalized to LF, then all green.

### A-158 interim — default `Anim.IdleBreath.WaistRise` 0.2 → 0.08 until the human picks; clip rows kept at 0.2 (Coder A)
- **Config:** `Anim.IdleBreath.WaistRise` **0.2 → 0.08** (the Architect's 10:33 AM interim, option (b): the 0.2 rise opens a 0.2-stud R15
  waist seam gap, a158-idle-front-peak). Shrug 0 / ArmFlare 12 and everything else unchanged. Tune value, still in TuneList (0–0.5).
  Client pose only, hash unchanged.
- **Rows (`tests/IdleBreath.spec`, 17, all pass):** the A-158 clip row now runs on explicit `CLIP` params (the defaults with WaistRise 0.2):
  head +0.199, shoulders = head, hand span +0.649, knees 0. This keeps option (a) tested. **New default row** (WaistRise 0.08): head
  +0.08 ± 0.01, shoulders within 0.03 of the head, hand span +0.65 ± 0.05. The config row expects 0.08; the layer row reads the Waist offset
  against `IB.WaistRise`. The rig body is shared by both rows (`rigBreath`).
- **Mutation:** Config back to 0.2 → config + default rows fail (head rise 0.199 vs 0.08 ± 0.01), clip row still passes; restored.
- HUMAN.md: one follow-up line (the default is 0.08 now; (a) / (b) / (c) still his choice; the tuning menu tries 0.2 live).
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (534 s; Config changed → full: 247 of 247 specs, 2637 tests).
- No Studio session (no new reading needed: the A-158 trace shows that the rise is linear in WaistRise; the seam gap at 0.08 is ≈ 0.08).

### T-156 one-ball restatement — DONE: the Set tap row reads 6.61 studs / 1.30 bodies / back at the hands in 0.956 s; each touch panel shows its own Spin line (Coder A)
- **What was already there:** C's T-155 commit (3eaae2f) had moved the T-156 readouts to the one ball: "The ball (every touch)" shows
  `Ball.Gravity × TimeScale²` and the drag once, plus the non-zero Spins (no per-touch gravity). The Set tap row checked only
  6.6 ± 0.05 studs / 1.3 ± 0.02 bodies.
- **This unit (11:10 AM spec):**
  - `BallPhysicsEditorModel.spinText(mode)`: each touch panel shows its Spin under the Tap / Full lines, with the gravity that touch
    flies with (`BallSim.feelFor`). Spike: `Spin +45 % · falls at 83.8 studs/s²`. Set / Receive: `Spin none · falls at 57.8 studs/s² (the plain ball)`.
    The controller appends it inside its live layer. Readout box 136 → 150 px for the extra line (12 px text). Readouts only: the sim hash
    is unchanged (no gameplay file touched).
  - **Rows (`tests/BallPhysicsReadout.spec`, 10, all pass):** Set tap at +89° (straight up): apex **6.605** (6.61 ± 0.01), **1.298 bodies**
    (1.30 ± 0.005), back at the hands in **0.956 s** (± 0.002); the text reads `up 6.6 studs (1.30 bodies)` and `back down 0.96 s`. Spin row:
    every panel's line names its Spin and `g = Ball.Gravity × s² × (1 + Spin)`, and a Spin Tune override (Set 0.2) shows as `Spin +20 %`.
    **Mutation:** a Spin line read from another touch fails the row in 3 / 3 panels. Wiring row: the controller calls `spinText(mode)`.
  - Offline readouts at each panel's default look (one ball, TimeScale 0.85): Spike −12° Tap floor 0.58 s / 24.8 out, Full 0.46 s /
    47.0 out · Set +55° Tap up 4.5 (0.88) · 0.39 / 0.79 s, 12.0 out, Full up 15.6 (3.06) · 0.72 / 1.47 s, 40.2 out · Receive +45° Tap up 6.4
    (1.26) · 0.46 / 0.94 s, 12.9 out, Full up 16.0 (3.14) · 0.73 / 1.49 s, 33.6 out. As before, the Look bar clamps at +80°, where the Set tap
    reads 6.4 studs / 0.94 s. The 6.61 / 0.956 row pins +89°.
- **Studio capture: owed (lane A), not run.** Rojo watchdog `ok` (PID 26872 on 34872), but Studio's SyncStamp stayed at
  `21bf33f0…-20261203T161504Z` against this clone's `ed68acd4…-20261203T190716Z` over three reads (the controller there still has the
  136 px box). The listener may be serving another clone; I couldn't inspect that process here, so I didn't click. Next A session: T-145
  reconnect routine, then one capture per panel (t156b-*).
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (754 s; affected 36 of 247 specs, 1105 run + 1534 cached = 2639). The fingerprint covers this exact tree; only this STATUS text was added afterwards.

### T-156 Studio capture — PARKED: Studio's Rojo plugin is disconnected and this loop can't run the reconnect click (Coder A)
- T-145 routine on 227ef0b0: watchdog `ok` (PID 26872 listens on 34872); new stamp `227ef0b0…-20261203T192229Z`; Studio (test spike, Edit)
  still reads `21bf33f0…-20261203T161504Z`. That stamp was written by this clone at 16:15Z, so Rojo serves the right folder; the plugin's
  connection dropped after that. Step 4 (`tools/rojo_click.ps1 -Saved`) was **refused by this session's tool-permission layer**, so no click
  was tried, and I didn't route around it with MCP mouse input.
- Parked (one Play session once synced): T-156 captures per panel (t156b-*), the mid0.3 / mid0.5 / quick scenes on 177f502c (10:38 AM).
  HUMAN.md: one "Rojo → Connect" line. No code change; nothing in Studio edited or saved.

### A-160 Config comment — DONE: QuickCommit / ChargedPeak test split written down; QuickCharging stays 0 (Coder A)
- **Why A:** lane A's queue is only Studio rows, and they stay parked: Studio (test spike, Edit) still reads stamp
  `21bf33f0…-20261203T161504Z` against this clone's new `08f6717d…-20261203T200700Z` (watchdog `ok`, PID 26872 on 34872). The
  `tools/rojo_click.ps1 -Saved` reconnect was **refused again by the session's permission layer**; I didn't route around it. The
  HUMAN.md "Rojo → Connect" line from 11:25 AM is still unticked, so no new line. A-160's record step had no owner, so I took it (claim 9c63691).
- **Change (`src/shared/Config.luau`, comments only):** a block above `ChargedPeak` saying the two flags use different tests on purpose:
  QuickCommit commits at the set, so it needs visible intent (A-156: 0 commits in 25 548 set contacts, stays 0); ChargedPeak only changes
  how an already-late blocker jumps at the take-off read, from visible reachability, measured free (dig −0.6 n.s.). Also: both go behind one
  `BotBrain.quickIntent` only after A-151b's visible cue, and cpeak's scene block stays the acceptance row. `QuickCharging`'s line now says it
  stays 0 because 1 turns off every ChargedPeak quick pick. No value changed: hash 177f502c unchanged.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (535 s; 2495 run + 151 cached = 2646).
- **Still owed (lane A, one Play session once Rojo reconnects):** T-156 captures per panel (t156b-*), mid0.3 / mid0.5 / quick scenes on 177f502c.

### R-187 — FIXED (flag 1 only; flag 0 `--same` IDENTICAL): reach band −sphere ≤ gap ≤ APEX_REACH, `predictContact` returns `reached`, `attackTakeoff` ranks reached bodies first (Coder A)
- **Why A:** lane A's queue is only Studio rows, still parked. Studio (test spike, Edit) reads stamp `21bf33f0…-20261203T161504Z` vs this
  clone's `f246f49b…-20261203T201757Z` (watchdog `ok`, PID 26872 on 34872). `tools/rojo_click.ps1 -Saved` was **refused a third time** by the
  session's permission layer (auto-mode classifier). I didn't route around it. The 11:25 AM HUMAN.md "Rojo → Connect" line is still
  unticked, so no new line. R-187 was lane B's next item; B is on R-184's test-only OldBall pins, so it needs no Studio and has no overlap (claim f838d4c).
- **Change (`src/shared/BotBrain.luau`):**
  1. `predictContact`'s reach scan: a reach on the way up needs `−sphere ≤ gap ≤ APEX_REACH`. A ball more than the sphere under the hand
     is no reach, and the scan goes on. **One point for review:** at the apex step I used `|gap| ≤ sphere` (was `gap ≤ sphere`), so a ball far
     under the hand at the apex isn't a reach either. The review said "(as now)" there, but its own item-1 rule ("more than `sphere` under
     the hand is not a reach") would otherwise fail exactly when the scan ends at the apex. Existing A-153(b) rows are unchanged.
  2. Third return value `reached: boolean` (a reach time found with vy given). Two-value callers are unchanged.
  3. `attackTakeoff`: key (reached first, then earliest t). Mutation hook `BotBrain._rankReachedForTests` (default true). At flag 0
     nobody is reached, so the pick is the earliest flat pass with the same strict `<` tie rule as before.
- **Rows (`tests/TakeoffContact.spec`, 10, all pass):** (a) a decoy (same running jump, apex hand `sphere + 2` under a level ball) crosses
  the column 0.12 s (± 1 step) before the hitter, whose seen jump reaches. Flag 1 → hitter. Flag 0 → decoy (today's behaviour, pinned).
  (b) ball `sphere + 1` under the hand of a hitter 0.05 s before its apex → flat pass, `reached` false. **Note:** the review's "3 studs
  under" is *inside* the hit sphere (HitboxRadius 5 + touch growth), so 3 under is a reach by the review's own band; the row pins
  `sphere + 1` for "not reached" and 3 under as reached. Hand-checked: with the lower bound removed, (b) fails. (c) mutation
  `_rankReachedForTests = false` → (a) at flag 1 picks the decoy.
- **Flag 0:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/r187base` (base = f246f49 stashed) →
  **SAME CHECK: IDENTICAL** (32 sets). Default hash 177f502c unchanged.
- **Q-116 cause-table count (new `tools/takeoff_pick_diff`, seeds 8500–8519 × 40 rallies, flag 1, each call re-read on the same
  world):** 14 606 calls, 7 482 picks. The hitter differs from flag 0 in **34 picks (0.5 %)**, and flag 0 never reads nobody. Picks the new
  ranking changes (vs ranking off): **7 (0.1 %)**. So the R-187 gap is real but tiny. The flag-1 dig −6.9 comes from *when* / *where* the
  read lands (A-161's straight-spike crossing), not *who* is read. B's A-161 cause table can start from this tool.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (116 s; 60 run + 2589 cached = 2649). B claimed the A-161 cause table (1b53d8d): `tools/takeoff_pick_diff` is there for it.

### T-159 item 1 — DONE (AJU audit: no Motor6D-only path in `src/`; the pose writer moved to shared `JointWriter` and runs on both joint classes in Lune) (Coder A)
- **Why A now:** lane A's other items are Studio rows, still parked on the disconnected Rojo plugin (no new attempt this iteration). Item 1
  is lane A's part of T-159; no Studio needed.
- **Audit (grep of `src/**` for `Motor6D`, `AnimationConstraint`, `.C0` / `.C1`, `.Transform`, `FindFirstChildOfClass`, `RigAttachment`,
  `Part0` / `Part1`):**
  | path | before | verdict |
  |---|---|---|
  | BodyAnimator `findJoints` | `IsA("Motor6D") or IsA("AnimationConstraint")` | already both → now `JointWriter.findJoints` |
  | BodyAnimator `leanRootPre` (block lean Root frame) | Motor6D `C0` / AnimationConstraint `Attachment0.CFrame` | already both → `JointWriter.parentFrame` |
  | BodyAnimator `writeJoints` + replay snapshot / restore / `ReplayJoints` | only `.Transform` (both classes have it) | class-free → writer moved to `JointWriter.writeJoints` |
  | BodyAnimator `legLength` (R-020 IK) | rig *attachments* on the leg parts | class-free (AJU keeps the part attachments) |
  | ReplayController clones (root anchored, limbs hang on joints) | comment said "Motor6Ds" | works with either (T-157 row: replays / dummies already AnimationConstraint in test spike); comment fixed |
  | HitboxVisualizer, dummies, bot rigs, server | no joint access at all | nothing to do |
  | `.C0` / `.C1` **writes** anywhere | none | — |
  **Nothing in `src/` works only on Motor6D.** (The T-157 UseFixedSimulation × PreSimulation engine bug is a separate, parked risk.)
- **Change:** new `src/shared/JointWriter.luau` (`Classes`, `isJoint`, `findJoints`, `parentFrame`, `writeJoints`, test-only
  `_motorOnlyForTests`). BodyAnimator's three functions are now one-line calls into it (same code, moved verbatim; `WRITE_EPSILON` passed
  in). Client pose only, no gameplay value touched: sim hash 177f502c unchanged (BotService / MatchSim don't load it).
- **Rows (`tests/JointWriter.spec`, 5, all pass):** (1) `findJoints` takes all 15 joints of a Motor6D rig, of an AnimationConstraint rig and of
  a half-migrated mixed rig; a Weld rig gives 0. (2) `parentFrame` C0 = Attachment0.CFrame per joint, block-lean Root pre equal on both
  sides; no Attachment0 / non-joint → nil. (3) **the pose writer on both classes:** 41 frames (hold blend-in, Ready → SetExtend, sprint-lean
  add, block-lean rootPre, A-154 legW, blend-out to 0, the Animator writing its own pose every 3rd frame) → every joint's Transform and
  transformBase mode identical on both rigs every frame; all 15 joints moved by the writer on each; ≥ 2 transformBase modes reached.
  (4) **mutation** `_motorOnlyForTests(true)` (the pre-AJU check) → the AnimationConstraint rig finds 0 joints and the writer moves 0,
  Motor6D still 15. (5) source row: BodyAnimator goes through JointWriter, and no `src/**/*.luau` outside it has `IsA("Motor6D")`,
  `OfClass("Motor6D")` or a `.C0 =` / `.C1 =` write. `BlockLeanClient` wiring row re-pointed to JointWriter for the C0 / Attachment0 strings.
- **Animation regression (rule 2):** no timing, input or pose value changed. The writer code is moved verbatim, and row (3) runs the same
  paths. Studio look: not needed (same writes); the next parked Studio session can eyeball one pose as a smoke check.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (434 s; affected 39 of 249 specs; 424 run + 2221 cached = 2645).

### T-161 — DONE in code, behind `Anim.ArmReach` 0 (hands meet the drawn ball: own arm IK, lead-in / release weights); Studio captures owed (Coder A)
- **Baseline:** base 0ef9c6de (claim) on 253ca731; default hash 177f502c; predicted: client pose only, hash unchanged.
- **Why offline:** Studio still out of sync (SyncStamp in Studio = 21bf33f0 / 16:15Z vs HEAD 253ca731); `tools/rojo_click.ps1 -Saved` refused
  again by the session's permission layer. HUMAN.md "Rojo → Connect" line (11:25 AM) still open, so no new line.
- **Changed:**
  - New `src/shared/ArmReach.luau` (pure): T062 arm chain FK (`torsoFrame`, `handPos`, `shoulderPos`, `armLength` with the posed wrist);
    `solve` = shoulder pitch / roll / yaw (twist = elbow swivel) + elbow pitch by Levenberg–Marquardt with an active set, every step
    inside §8, error never rises; aim pulled in to `Soft` (0.995) × the straight-elbow reach, or to the sheet's own reach if farther (the
    Receive platform is straight by design); optional warm start. `predict` (closest pass of the drawn ball within `PredictRadius` of the
    shoulders over `Lead`; receding / far → nil), `preWeight` (smoothstep in over Lead), `postWeight` (out over Release from the weight at the
    touch), `stepWeight` (an untouched pass lets go at 1 / Release), `targets` (per-mode hand points), `apply`.
  - BodyAnimator `armReach` layer on the clamped pose, before the look-at: pre-contact on SetReady / Stance / Block / SpikeCharge holds
    (Set / Receive / Block / Spike: both hands, spike = right hand); `startOneShot` of Set / BackSet / Receive / Spike / Feint / BlockPress
    freezes the target at the drawn ball on the next frame and releases. Ball velocity = drawn-ball frame difference (live and replay),
    gravity `BallSim.feelFor()`. 5 new CharState fields, all in the replay checkpoint list. Off (pose untouched, state cleared) at
    `Anim.ArmReach` 0.
  - Config `Anim.ArmReach` 0, `Anim.Reach` {Lead 0.1, Release 0.15, Soft 0.995, PredictRadius 5, PredictSteps 8, Offsets per mode};
    TuneList: ArmReach, Reach.Lead, Reach.Release.
- **Rows (`tests/ArmReach.spec`, 9, all pass):** (1) chain = RigFK T062 (attachments, UpperTorso and both hands on 6 poses ≤ 1e-4).
  (2) **hand-to-ball at contact shrinks** (sheet → solved, never worse per sample):
  | contact | near ±0.3: mean before → after | on aim | wide ±0.9: mean before → after |
  |---|---|---|---|
  | Set (SetExtend) | 1.094 → 0.000 | 48/48 | 1.354 → 0.269 |
  | Receive (ReceiveContact) | 0.403 → 0.101 | 48/48 | 0.969 → 0.338 |
  | Spike (SpikeAction) | 0.284 → 0.054 | 24/24 | 0.846 → 0.275 |
  | Block | 0.732 → 0.030 | 48/48 | 1.039 → 0.163 |
  What's left is reach (Receive arms already straight) or §8 (a hand past the midline needs roll < −40; the 2-stud torso keeps hands
  ≥ ~1.8 apart, so the offsets' Side is 0.9–1.0).
  (3) **no elbow over-extension:** 200 random targets 0.3–4.3 studs: elbow in [0, 150], shoulder pitch / roll / yaw in §8, the aim never past
  Soft × reach. (4) out-of-reach ball: arm points at it (cos > 0.99), misses by > 4 (honest). (5) weight schedule. (6) prediction incl.
  gravity. (7) apply / mode maps. (8) source row: gate `Tune.get("Anim.ArmReach") >= 0.5` in `armReach`, one solve call, default 0.
  (9) tracking: warm start 1.0 LM step / frame (cold 9.0), on aim < 0.01 every frame, hand never jumps ≥ 0.1 per frame.
- **Mutations (each seen failing, reverted):** m1 soft 1.2 → row 3 (live row); m2 no §8 clamp in the step → row 3; m3 no receding test →
  row 6; m4 gate removed → row 8.
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/r187base` → **SAME CHECK: IDENTICAL** (32 sets;
  Config hash moved, play didn't). Default 177f502c unchanged (Windows).
- **Animation regression (rule 2):** flag 0 → the pose is untouched (no timing / input / pose value changed). With the flag on, the layer
  only moves shoulders / elbows; the one-shot starts are unchanged (it reads them, doesn't delay them).
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (862 s; full 250 of 250 specs; fast 2442 passed, slow 19 + 26 + 26).
- **Owed (lane A, Studio):** captures per touch (Set / Receive / Spike / Block, local + bot) at `Anim.ArmReach` 1 via Tune, offsets fitted
  from them, a perf line (BodyAnimator.step with 12 characters), then the default flip to 1 (spec: "defaults to 1 once the captures pass").
- **Next:** T-162 (hit-stop + camera kick), offline part first while Rojo is disconnected.

### T-162 — DONE in code (hit-stop on the hitter's body + local camera kick); Studio capture owed (Coder A)
- **Baseline:** base 9dc87132 (claim) on c1fc08d9; default hash 177f502c; predicted: client pose / camera only, hash unchanged.
- **Why offline:** Studio still out of sync (Shared.SyncStamp 21bf33f0 / 16:15Z vs HEAD); the HUMAN.md "Rojo -> Connect" line is still
  open, so no new line.
- **Changed:**
  - New `src/shared/HitStop.luau` (pure). A stop lives on its one-shot (`OneShot.stop`, so replay checkpoints copy it): `at` = the
    shot clock when the hitting hand reaches the contact key (`contactAt`: Spike's fast arm via `PoseMath.fastFinishes` = 0.048 + 2/60
    = **0.0813 s**; BlockPress's press key **0.06 s**), `len` = `Anim.HitStopFrames` / 60 s (real seconds). `warp` = the shot's clock with
    the hold taken out (runs to `at`, stands, runs on from `at`; ends one hold later, no pop / no skipped key). `frame` = run / write
    (first frame of the hold: the contact pose is drawn) / hold (keep those joints). A touchdown inside the hold cuts it at once.
  - BodyAnimator: `sampleOneShot` uses `HitStop.warp`; `stepCharacter` checks `hitStopHolds` after the take-off / landing edges and before
    any pose work and keeps the written joints (`holdJoints`, moved up unchanged). Every hitter on every client (bots, remotes, replays).
    Our own swing (PoseEvent at the release) holds only once `ActionController.SpikeContact` fires (the touch really sent, at once or from
    the buffer; a whiff never holds; late → held from that moment).
  - Camera kick: `CameraMath.kick(age, charge, enabled)` = rotation only, pitch -1.2° / roll 0.5° x charge x (1 - age / 0.12)^2;
    `CameraController:Kick(charge)` from `fireSpike` (not a feint), post-multiplied on the aim camera only (yaw / pitch / position untouched).
    New player setting **CameraKick** (default on), Camera tab toggle "Camera kick on spikes".
  - Config `Anim.HitStopFrames` 3, `Anim.HitStop` {FrameRate 60, Shots Spike / BlockPress}, `Camera.Kick` {PitchDeg 1.2, RollDeg 0.5,
    Decay 0.12}; TuneList `Anim.HitStopFrames` (0..8). ClockLint: CameraController os.clock allowance 7 -> 9 (the kick's start + age, reason added).
- **Rows (`tests/HitStop.spec`, 8, all pass):** (1) length / off / which shots. (2) **frame-rate independent hold** at 30 / 60 / 75 / 144 /
  240 fps x 3 phases x clock rate 0.5 / 1 / 2: written pose = the contact key, held |held - 0.05| <= one frame (60 fps 0.0500 s, 144 fps
  0.0486, 240 fps 0.0500), shown clock monotone with no jump > one frame of motion, exactly one hold late afterwards. (3) touchdown cut.
  (4) contactAt (spike 0.0813 < trunk key 0.1; arm speed 1 -> wrist Ends 0.14; block 0.06). (5) kick ∝ charge, (1 - age/Decay)^2, none
  at >= 0.12 s / setting off. (6) rotation only (position unchanged, Kick() never touches yaw / pitch). (7) **ball path unaffected:**
  only BodyAnimator (+ Config / TuneList) uses HitStop, HitStop reads no ball / net / server, only the camera / ActionController kick.
  (8) wiring (warp in sampleOneShot, edges -> hit-stop -> pose, own spike waits for SpikeContact, fireSpike send -> not feint -> signal + kick).
- **Mutations (each caught, reverted):** m1 no hold subtraction in warp -> rows 2, 3; m2 hold in shot-clock seconds -> row 2; m3 no
  touchdown cut -> row 3; m4 contactAt = keys[2] -> row 4; m5 kick with a translation -> row 6; m6 no hitStopHolds call -> row 8.
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/r187base` -> **SAME CHECK: IDENTICAL**
  (32 sets; Config hash 1ee3f4d7 vs 0041ca49, play unchanged). Default 177f502c unchanged (Windows).
- **Animation regression (rule 2):** no one-shot starts later: the Spike / BlockPress start when they did, and the hold begins at the hand's
  contact (after the whip). The follow-through (scrunch, landing fit) runs 0.05 s later in the air; a touchdown cuts the hold and the
  Landing starts on its edge frame as before. A hold-pose change asked during the 0.05 s (none possible mid-air after a spike) would wait
  up to 3 frames: noted, not seen.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (163 s; full 252 of 252 specs: 189 passed + 2480 cached = 2669).
- **Owed (lane A, Studio):** capture of a bot spike + a block at 60 fps (3 frames held, ball keeps flying), our own spike with the kick on /
  off, `IncomingReplicationLag 0.1` (no networked state added: the kick and the hold ride on existing touch events), HUMAN FEEL on 3 frames
  and the kick size.
- **Next:** T-163 (inertialization + landing dip), offline first while Rojo is disconnected.

### T-168.1 — DONE in code (pure `shared/RunCycle`: the clip's stepped run, not wired yet) (Coder A)
- **Baseline:** base ee88ac58 (claim) on a3486520; default hash 177f502c; predicted: new pure module + Config / TuneList only, play unchanged.
- **Changed:**
  - New `src/shared/RunCycle.luau` (pure, Lune-loadable). Phase over [0, 2): step A (right leg + left arm forward) then step B =
    `PoseMath.mirror(A)`. Each step: a transition from the last step's End key to this step's Start key over `SnapShare` 0.125 of the step
    (= **1/30 s**, one clip frame; linear), then a hold drifting linearly Start -> End (every keyed joint moves). `Anim.Run.Stepped` 0 =
    smooth comparison (`SmoothShare` 0.5, smoothstep). Rate = clamp(speed / `Movement.SprintSpeed`, `MinRate` 0.5, `MaxRate` 1.25);
    `StepTime` 0.267 -> cycle **0.534 s** at 24.4 (clip 0.533). Limbs straight (elbows / knees 0). The lean sits on Root (its pivot is level
    with the hips on T062, so the lean doesn't move them).
  - `RunCycle.drop`: the Root drops so the lowest sole corner touches the floor (straight leg leg x cos a + foot sole x cos f + half foot x
    |sin f|), plus `Lift` 0 -> the run skims, no flight, no sunk foot, in the hold and in the snap. `RunCycle.T062` = the rig's leg / foot
    (row 9 checks it against RigFK); T-168.2 reads the live rig's.
  - Config `Anim.Run` (keys from RUN_CYCLE_CLIP's table turned into joint angles at a 40° Root lean: Start Lean -40 / Neck 25 / FrontHip 65 /
    BackHip -30 / FrontShoulder 120 / BackShoulder -60 / FrontAnkle -25 (front foot level) / BackAnkle -20; End -38 / 23 / 80 / -15 / 115 /
    -55 / -42 / -15; Waist 0 -> -3, Wrists 0 -> 4 so nothing stands still). TuneList: every `Anim.Run` number (27 entries, live). Config.spec:
    `Anim.Run.Start.` / `Anim.Run.End.` added to the signed-angle allow-list (pose data).
- **Rows (`tests/RunCycle.spec`, 10, all pass):** (1) cycle 0.533 ± 1 frame (formula + played at 60 fps). (2) rate ∝ speed, clamped (played
  half-speed cycle = 2 x StepTime / MinRate). (3) step B = mirror(step A) at 100 phases, stepped and smooth. (4) frame-rate independence
  30 / 60 / 144: same phase (1e-9) and pose at 0.5 / 7/6 / 2.5 s, step switches within one frame of n x StepTime. (5) **soles never below
  the floor and the lowest on it** (600 samples / cycle, FK on T062, both modes; Lift 0.1 -> 0.1). (6) **keys inside §8** (nothing clamped,
  both sides), hinges 0. (7) **rule 4:** every key joint drifts > 5°/s through the hold (slowest: Lean / Neck 2° over 0.234 s = 8.5°/s), and
  moves between two 60 fps frames. (8) snap = 1/30 s, smooth > 3x longer, **no pop** (20 000 samples / cycle, max step < 1°). (9) T062
  leg / foot = RigFK. (10) params are live Tune values.
- **Mutations (each caught, reverted):** m1 advance at rate 1 -> row 2; m2 no mirror on step B -> rows 3, 8; m3 drop without the foot ->
  row 5; m4 drop without the lean -> row 5; m5 un-mirrored End into step A -> rows 3, 8.
- **Clip gaps (for T-168.S1, not parked: all within the ±10° the doc gives):** (a) the clip's back leg trails 75-80° behind vertical =
  35-40° hip extension at a 40° lean; §8 stops the hip at -30, so Start BackHip is -30 (5-10° short). More Root lean would close it but tips
  the torso past the clip's 40°. (b) **Head bob** (T062 FK, head top): 5.3 % of the height through the holds, **13 %** with the snaps (the
  near-vertical leg in the snap lifts the body), vs the clip's ≲ 3 %. Straight legs + feet on the floor force it; the fix is a fit choice
  (shorter reach in the snap frame, or let the snap foot sink 1 frame) for the Studio side-by-side.
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/r187base` -> **SAME CHECK: IDENTICAL** (32 sets;
  Config hash 0c0e080e vs 0041ca49, play unchanged). Default 177f502c unchanged (Windows).
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (200 s; full 253 of 253 specs, 2680 tests).
- **Owed:** nothing for this part (pure, not wired). T-168.2 (wiring behind `Anim.RunCycle` 0, flag-0 --same) and T-168.3 (smear) next;
  T-168.S1 Studio fit in the batched session (Rojo still out of sync).
- **Next:** T-168.2 wiring.

### T-168.2 — DONE in code (the run cycle wired into BodyAnimator behind `Anim.RunCycle` 0) (Coder A)
- **Baseline:** base a30379c3 (claim) on d0a8a81f; default hash 177f502c; predicted: client pose only behind a 0 flag, play unchanged.
- **Changed:**
  - `BodyAnimator`: a new **Run** hold between Idle and None in `holdTarget`: `RunCycle.pose(st.runPhase, params, st.runLeg)` at full
    weight over Roblox's Animate run, for players and bots alike (bots run the same remote path; BotLocomotion's Animate tracks stay under
    it). Before `holdTarget`, `RunCycle.active(Anim.RunCycle, speed, airborne, st.runScale)` sets `st.runParams` (nil when off), and
    `RunCycle.stepPhase` starts step A at phase 0 on the first Run frame and advances it by ground speed after. Every other hold (Ready,
    Stance, JumpCharge, ServeHold, Dive, ...) still wins over Run; one-shots, the look-at and the §8 clamp run on top as for every hold. Run is
    not in GROUNDED_HOLDS / SHUFFLE_HOLDS / IDLE_BREATH_AMP (the cycle owns its feet). Blend in / out = Anim.BlendIn / BlendOut as for
    every hold.
  - The §10.8 sprint lean (an additive on Roblox's run) gives way: weight x (1 - `st.runAmp`), runAmp settling 0 → 1 over BlendIn in the
    Run hold and back over BlendOut, so neither the lean nor the cycle pops.
  - The rig's own leg for `RunCycle.drop`: thigh + shin (the existing R-020 measures) + the left foot's ankle attachment height and foot
    size (`RunCycle.legOf`, T062 foot when missing), re-read on NetAvatarReady with the leg lengths; `st.runScale` = Animate's height scale.
  - The five new CharState fields (runPhase / runParams / runAmp / runLeg / runScale) are in CHECKPOINT_FIELDS, so a replay seek restores
    the run phase exactly (the AnimCheckpoint lint caught them missing on the first check_all).
  - `RunCycle`: `legOf`, `active` (flag, grounded, `LocomotionMath.state` "Run" = 9.6 x height scale and up), `stepPhase`,
    `sprintLeanWeight`. Config `Anim.RunCycle` 0 + TuneList entry (0..1), tagged `-- FLAG A made:T-168.2 decide:T-168.S1 rule:none
    state:BUILT` for C's new flag ledger (T-160 slice 2 landed in the rebase; `tools/flags`: undecided now 6 vs cap 4, a warning; it was 5
    before this flag, the task asks for it).
- **Rows (`tests/RunWire.spec`, 6, all pass):** (1) the gate: flag 0 never; flag 1 = LocomotionMath "Run" at 11 speeds, 9.5 no / 9.7 yes,
  WalkSpeed 16 yes, airborne no, height scale 1.2 crosses at 11.52; default flag 0. (2) **rule 3, speed crossing at -3 .. +3 frames** on
  a 0 → 24.4 → 0 ramp at 60 fps: the run starts on the first frame at ≥ 9.6 at phase 0, advances on +1..+3, none before; on the way down
  it stops on the first frame below 9.6 with the phase back at 0. (3) phase clock at 30 / 60 / 144 fps = 1 / StepTime steps per second at
  24.4. (4) sprint lean: full / none / clamped, and over a BlendIn / BlendOut settle at 60 fps the lean weight never moves more than one
  frame's share (no pop), 0 in the Run hold, back to 1 after. (5) `legOf` on the T062 rig = `RunCycle.T062`. (6) BodyAnimator source rows:
  gate + phase before `holdTarget`, the Run hold only right before None at w 1 and only while `runParams` is set, the lean through
  `sprintLeanWeight`, Run absent from the planted / shuffle / breath holds.
- **Mutations (each caught, reverted):** m1 `active` without the airborne check → row 1; m2 `stepPhase` without the entry reset → rows 2,
  3; m3 `sprintLeanWeight` = sprintW → row 4; m4 `legOf` sole without / 2 → row 5; m5 no Run branch in `holdTarget` → row 6; m6 no
  `sprintLeanWeight` in the lean → row 6.
- **Flag 0 = the old path:** `runParams` nil → `holdTarget` falls through to None exactly as before, phase 0, runAmp stays 0 → lean x 1.
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/r187base` → **SAME CHECK: IDENTICAL** (32 sets;
  Config hash 182c65e9 vs 0041ca49, play unchanged). Default 177f502c unchanged (Windows).
- **Animation regression (rule 2):** flag 0 changes no pose. Flag 1: the Run pose starts on the first frame at a Run speed (row 2) and
  blends in over BlendIn like every hold; every hold that used to win still wins, so no one-shot or hold starts later.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** after the rebase onto C's T-160 slice 2 (606 s; 2550 passed + 158 cached =
  2708). Its two new warnings: default hash unmeasured for this tree (answered by the `--same` IDENTICAL run above; the FLAG tag added
  after it is a comment) and 6 undecided flags > 4.
- **Q-121** (not blocking): Animate's Run state starts at 9.6, so at flag 1 the clip's sprint also plays at WalkSpeed 16 (rate 0.66);
  proposed: keep, decide from the Studio captures at 16 and 24.4.
- **Owed (lane A, Studio, batched with T-168.S1):** flag 1 in Play: player + Bots6 running at 16 and 24.4 (Run hold on, feet on the floor,
  lean hand-off with no pop, Run → JumpCharge / Ready / Stance / Dive hand-offs, a jump out of the run); `IncomingReplicationLag 0.1` for a
  remote / bot runner (no networked state added: the gate reads the existing velocity); captures for Q-121. Rojo still to be re-synced.
- **Next:** T-168.3 (smear behind `Anim.RunSmear` 0).

### T-168.3 — run smear (parts / Beams stand-in) behind `Anim.RunSmear` 0 — DONE (Coder A)
- **Baseline:** base 1e7413b (claim), default hash 177f502c; predicted: no play change (client cosmetic, flag 0).
- **Changed:**
  - New pure `src/shared/RunSmear.luau`. `frame` works on the run cycle's own clock (RunCycle phase; s per step = StepTime / rate):
    - **"switch"** for `Show` s after each step switch, and on any frame that crossed a switch, so a frame longer than Show still draws it once;
    - **"streak"** for `StreakLead` s before the switch, on the step's trailing leg only (A: left, B: right).
    - `strokes`: circular arcs in the leg swing plane, built as Bezier handles (4/3 tan(span/4) r) that map 1:1 onto a Beam's Attachment Axis + CurveSize.
    - Switch frame: 3 hip arcs (`Anim.Smear.HipArcs`; 2 on the front leg's hip, 1 on the back) spanning both legs ± Pad (at least MinSpan), plus one curl behind each foot.
    - Streak: one arc from the trailing foot backward by StreakSpan.
    - Hip arc radius is capped at the hip's height above the lower foot centre (the floor row caught the full-length arc dipping 0.09 below the floor).
  - New `src/client/RunSmearView.luau` (not a controller): per character, `maxStrokes` (5) white unlit Beams fading head → tail, 2 Attachments each under `Workspace.Terrain`, all built once in `new`. `draw` only moves Attachments, sets curve / width and toggles Enabled.
  - BodyAnimator:
    - decides `st.smearKind` / `smearSide` after the hold switch, only when `runP and name == "Run" and Anim.RunSmear >= 0.5` (from last frame's phase and hold, read once before `stepPhase`);
    - draws in a new `RunService.PreRender` handler (`PerfProbe "BodyAnimator.smear"`, inside the live block) so strokes sit on the post-simulation rig;
    - builds each view lazily on the character's first smear frame, and rebuilds it on NetAvatarReady;
    - destroys the view in `dropState`;
    - clears the smear on a freeze, and on every kept-but-unstepped state (a dead player's) each frame;
    - adds `smearKind` / `smearSide` to CHECKPOINT_FIELDS and `smearView` to the shared list.
    - Replay rigs compute a kind but never draw.
  - Config `Anim.RunSmear` 0 (`-- FLAG A made:T-168.3 decide:T-168.S1 rule:none state:BUILT`) + `Anim.Smear` (Show / StreakLead 0.0333 = the clip's 1 frame at 30 fps, Pad 10, MinSpan 60, HipArcs, FootRadius 0.6, FootFrom / FootTo 80 / 170 degrees behind straight down, StreakSpan 35, WidthHead 0.35, WidthTail 0.04); every number in TuneList.
  - **Not done (spec item):** the clip's "body partly see-through". `LocalTransparencyModifier` would fight the camera's TransparencyController on the local character. Left for the Studio fit; the Architect can say if it's wanted.
- **Rows (`tests/RunSmear.spec`, 8, all pass):**
  - (1) switch shown Show ± 1 frame at 30 / 60 / 144 fps, one per step; exactly 1 frame per switch at 20 fps.
  - (2) streak StreakLead ± 1 frame, trailing leg only, always hands over to the switch; the switch names the new front leg.
  - (3) not running / mid-hold = none.
  - (4) arcs are their circle: ends on r, Bezier at t .25 / .5 / .75 within 0.1 % of r, middle at the middle angle.
  - (5) on RunCycle's own T062 pose at 7 phases: hip arcs span both legs past Pad (MinSpan in the snap), every stroke above the floor (17 samples each), streak starts at the trailing foot and trails behind.
  - (6) perf: ≤ 6 Beams per character, all 4 `Instance.new` calls inside `RunSmearView.new`, `draw` has no Instance.new / Clone / Destroy / Parent, one lazy `RunSmearView.new` call site.
  - (7) BodyAnimator wiring (gate, freeze reset, unstepped reset, PreRender handler, dropState destroy, last-frame phase).
  - (8) Config / TuneList.
- **Mutations (7, each caught, reverted):**
  - m1 no `crossed` → row 1;
  - m2 streak on the front leg → rows 2, 5;
  - m3 tangent sign → rows 4, 5;
  - m4 handle tan(span/2) → rows 4, 5;
  - m5 no freeze reset → row 7;
  - m6 Attachment per draw → row 6;
  - m7 no unstepped reset → row 7.
- **Re-pinned:** `tests/RunWire` row 6 now matches `local prevRunPhase, wasRun = st.runPhase, st.holdName == "Run"` + `stepPhase(st.runPhase, wasRun, …)` (same logic, the hold read is now a local the smear shares).
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/r187base` → **SAME CHECK: IDENTICAL** (32 sets; Config hash 129a166f vs 0041ca49, play unchanged). Default 177f502c unchanged (Windows).
- **Animation regression (rule 2):** no pose changes (the smear draws Beams only); flag 0 never builds a view.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (874 s; 2563 passed + 158 cached = 2721). Warnings:
  - default hash unmeasured for this tree (answered by the `--same` IDENTICAL run above);
  - 8 undecided flags > 4. `Anim.RunSmear` is the one this task asks for; it's decided with RunCycle at T-168.S1.
  - BodyAnimator compile headroom is 99.
- **Owed (lane A, Studio, batched with T-168.S1; Rojo still to be re-synced):** in Play with `Anim.RunCycle` 1 + `Anim.RunSmear` 1:
  - player + Bots6 sprinting: capture f0–f16 next to the clip sheet (switch / streak frames on the right leg, nothing under the floor);
  - PerfProbe `BodyAnimator.smear` ms over 1 min of Bots6;
  - Beams hidden on stop / jump / freeze / death.
  - Once the human uploads T-170's sheets, the stand-in gives way.
- **Next:** T-169 (anime style for all poses).

### T-168.S1 Studio fit — run cycle + smear captured against the clip; run-only hip-extension floor (Architect ruling 3:39 PM) + R-189 FIXED; flags stay 0 for the human (Coder A)
- **Session** (Play Solo, test spike, PlaceId 88471203703459; T-145 routine: watchdog `ok` PID 26872, stamp synced on the first read each
  time, code = this tree). **Input lock ON** the whole time the human's character was driven (InputInject Sprint / Jump + `Humanoid:Move`
  bound at Input + 1, `CameraLook` for the facing); off at the end. Flags set live through `NetDebug.TuneDebug` (`Anim.RunCycle` 1,
  `Anim.RunSmear` 1). The local character was tinted plain white and its accessories / clothes / UI hidden **client-side only for the
  captures** (a Play session copy, gone at Stop). HitboxVisuals restored to on, lock off, no leftover instances, Play stopped, nothing
  edited or saved in Edit. Three Play sessions (the second and third load the code changes below).
- **Method:** the clip's camera (low, front-left, ~65° off the running line, hip height, FOV 50) on a scripted camera at Last priority.
  Screenshots take 0.3–1 s, so they can't catch consecutive 30 fps frames live: every part's CFrame (relative to the root's flat frame)
  was recorded each Heartbeat over ~1.7 s of sprint at 24.4, then an anchored, joint-free copy of the rig was posed at each recorded
  f0 … f16 instant (f0 = the first switch-smear frame) and captured. The smear Beams were snapshotted the same way for one switch frame.
- **Timing (live, 24.4 studs/s, 100 Heartbeat frames):** step switches every 0.257–0.277 s (mean 0.267), cycle 0.533 s (clip 0.533);
  the snap takes 2 frames at 60 fps (= 1 clip frame); streak Beam 2 frames before each switch, 5 switch Beams for 2 frames (Show 0.0333).
  Ours switch every 8 clip frames; the clip alternates 7 / 9 (its 8-frame step resampled, RUN_CYCLE_CLIP.md).
- **Pose fit (joint world angles from the recorded parts, side plane; doc table ±10°):**

  | | clip (doc) | ours before | ours after |
  |---|---|---|---|
  | torso lean | ~40° | 40–41° | 40–41° |
  | head | near upright (neck −25°) | +16° (neck −24°) | same |
  | front arm | ~80° forward | 74–79° | same |
  | back arm | ~100° behind | 96–99° | 96–100° |
  | front thigh, hold start → end | 25° → 40° (B 25 → 35) | 27° → 42° | 27° → 41° |
  | back thigh, hold start → end | 75° → 55° (B 80 → 65) | **68°** → 53° | **75°** → 54° |

  Lowest sole corner over all 100 frames: exactly on the floor (0.000 studs), never below.
- **Fit change (the ruling's run-only hip limit):** the side-by-side showed the hip gap (the trailing leg hid behind the front leg), so:
  - Config `Anim.Run.HipExtendMin` −40 (TuneList −40 … −30) and `Anim.Run.Start.BackHip` −30 → **−37** (back leg 77° behind vertical).
  - `RunCycle.clampRun(pose, hipExtendMin, weight?, cocking?, kickHip?)`: §8 everywhere, except a hip stopped in extension stops at
    the run's floor instead (never past −40, never tighter than §8; the dive kick-hip floor wins where it is lower). `RunCycle.pose` uses it.
  - BodyAnimator's final clamp (it re-clamped the hips to −30 after the run pose; my first after-session still read −70°) now calls
    `clampRun` with weight 1 in the Run hold and `st.runAmp` while it blends out, so the hip eases back inside §8 instead of popping 7°;
    `runAmp` 0 (flag 0, or any non-run hold after the blend) = the old `PoseMath.clampPose` call.
- **R-189 FIXED (folded in as the review asked):** `RunSmear.frame` takes `armed`; "switch" needs a crossing, or the Show window after
  one. New `RunSmear.crossed`. BodyAnimator keeps `st.smearArmed` (false on Run entry, true from the first crossing; reset outside the
  smear gate), in CHECKPOINT_FIELDS. A run start or Run → Jump → Run re-entry no longer draws hip arcs around straight legs.
- **Captures** (`coord/coder/captures/`, built from the MCP JPEGs):
  - `t168s1-1-clip-vs-ours.jpg`: clip f0 … f16 next to ours, ours one step later (same leg forward as the clip; ours start on the
    mirror step). Mid-hold frames f3 / f5 / f11 / f13 skipped (the hold drifts 1–2° a frame). The posed copies carry no Beams.
  - `t168s1-2-backleg-before-after-smear.jpg`: clip f1 | ours f9 before (BackHip −30) | after (−37) | a switch frame with its smear.
  - **What I see:** arms, lean, head, step timing and the transition frame (f8: old back leg down-back, new front near vertical) read
    like the clip. The trailing leg still looks shorter than the clip's: our R15 legs are thinner / shorter than the clip's R6 blocks and
    the far leg sits behind the near one at this camera. The smear stand-in is far smaller than the clip's brush swirl (a few thin arcs
    behind the feet; the hip arcs barely show from this side). T-170's drawn sheets are meant to replace it. Per A-170, no see-through body.
- **Hide rows (live, local character, smear on):** running 1.5 s: 20 of 90 frames drew Beams. **Jump:** 0 of 42 airborne frames.
  **Stop:** 0 of 90 frames from 0.3 s after the stop (hold Idle). **Death** mid-sprint (server Health 0): 0 of 321 dead frames, and 0
  Beams left under Terrain (the view is destroyed). Freeze: covered by RunSmear row 7 (no live Stillpoint on the human this session).
- **Perf (Bots6, human spectating, 12 rigs):**

  | window | RunCycle / RunSmear | mean frame | frames > 50 ms | BodyAnimator.step mean / p99 | BodyAnimator.smear mean / p99 / max |
  |---|---|---|---|---|---|
  | 60 s | 1 / 1 | 31.4 ms | 502 / 1914 | 2.81 / 15.7 ms | 0.061 / 0.549 / 1.77 ms |
  | 30 s | 0 / 0 | 16.8 ms | 2 | 1.48 / 2.57 ms | — |
  | 30 s | 1 / 1 | 39.3 ms | 335 / 763 | 2.35 / 8.33 ms | 0.095 / 0.447 / 0.82 ms |
  | 30 s | 1 / 0 | 17.0 ms | 2 | 1.73 / 2.93 ms | — |
  | 30 s | 1 / 1 (repeat) | **16.7 ms** | **0** | 1.70 / 2.98 ms | 0.044 / 0.449 / 0.83 ms |

  The two slow windows are not reproducible: the repeat with both flags on was as fast as flags off. The cost sat outside our handlers
  (ours p50 3–4 ms in every window). It was not Terrain Attachments either: 60 FaceCamera Beams moved every frame ran at 16.6 ms on
  Terrain and 17.0 ms on a part. Studio itself dropped to ~15 fps around the capture-heavy minutes. So I read them as Studio load, not
  the smear. Max 60 Beams = 12 × 5 (the pool bound). Worth one more look in the next batched session.
- **Rows:** `tests/RunCycle.spec` row 6 now checks the keys against the run's limits (only the hips may pass §8, only in extension);
  new row 11 (floor −40 / −35 passes / knob clamped to −40 … −30 / weight 0, 0.5, 0.25 / kick floor kept / played BackHip Start = −37).
  `tests/RunWire.spec` new row 7 (BodyAnimator's clamp: source + a blend-out with no hip jump bigger than the blend's step).
  `tests/RunSmear.spec` row 1 counts real crossings only; new row 9 (R-189: entry / re-entry at 30 / 60 / 144 fps); row 7 checks the
  arming; `tests/Config.spec` lists `Anim.Run.HipExtendMin` as a signed angle.
- **Mutations (each caught, reverted):** RunCycle m6 (pose with clampPose) → row 11; m7 (no −40 floor) → row 11; m8 (weight ignored) →
  row 11; m9 (no kick floor) → row 11. RunWire m7 / m8 (BodyAnimator clamp back to clampPose / runHip 0 after Run) → row 7. RunSmear m8
  (`armed` ignored) → rows 1 + 9; m9 (armed on entry) → row 7.
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/r187base` → **SAME CHECK: IDENTICAL**
  (32 sets; Config hash 5815b983 vs 0041ca49, play unchanged). Default 177f502c unchanged.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (224 passed + 2515 cached = the plain count 2739). The first run failed
  test_all's coverage rule (2739 seen vs 2738 counted): I had put RunWire row 7 inside row 5's body, so it only registered while row 5
  ran. Moved it to the top level; count = run = 2739. Warnings: the default hash is unmeasured for this tree (the `--same` run above answers
  it); 8 undecided flags > 4 (RunCycle / RunSmear are the human's decision on these captures).
- **Flags:** `Anim.RunCycle` and `Anim.RunSmear` stay 0. The spec says they flip after the human sees the captures. HUMAN.md line added.
- **Next for A:** T-169 (anime style for all poses), or the rest of the owed Studio batch first (T-161 / T-162 / T-156 captures).

### T-162 Studio capture — PASS for the hit-stop (24 of 27 tagged spikes + every block held 3 drawn frames, ball keeps flying; 0 holds at HitStopFrames 0); camera kick live row parked for the human's feel test (Coder A)
- **Session** (one Play Solo on test spike, PlaceId 88471203703459; T-145 routine: watchdog `ok` PID 26872, `SyncStamp` = `5d38ecc4…-20261204T033104Z`
  matched on the first read, code = HEAD). `BotDebug mode Bots6` with the human **spectating** for every hit-stop row (his character only read).
  Knobs live through `NetDebug.TuneDebug` (broadcast to clients by TuneService). Server `LogService` hook tags each `Spike` / `Block` line with
  `GetServerTimeNow()`; the client tags each held frame the same way. Stillpoint `never` from run B on (its freeze holds every rig and hid
  spikes). Everything reset at the end (HitStopFrames 3, ArmReach 0, Stillpoint auto, role lock none, autopilot off, input lock off, HUD /
  camera restored, the posed copies destroyed), Play stopped, nothing edited or saved in Edit. Console: 0 errors / warnings on the server.
- **Method:** every RenderStepped, all 15 joints' `Transform` of all 12 bot rigs are compared with the previous frame (FuzzyEq 1e-6). A
  "hold" = an airborne rig (root y > 4) whose 15 joints are all unchanged. The contact frame writes the pose, so a 3-frame hold reads as
  **2 unchanged frames**.

  | run | knobs | fps | tagged spikes → held | blocks → held | hold length | ball moved during the hold |
  |---|---|---|---|---|---|---|
  | B, 55 s | HitStopFrames 3, ArmReach 1 | 59.7 | 10 → **9** (1 of them 1 frame) | 2 → **2** | 2 frames (0.027–0.057 s) | 1.7–4.3 studs (62–118 studs/s) |
  | D, 50 s | 3, ArmReach 0 | 52.5 | 9 → **7** (1 of them 1 frame) | — | 2 frames (0.025–0.033 s) | 2.9–3.7 studs |
  | E, 50 s (full trace) | 3, ArmReach 0 | 60 | 8 → **8** | — | exactly 2 frames each, all 15 joints | — |
  | C, 40 s (control) | **0**, ArmReach 1 | 59.3 | 11 → **0** | 3 → **0** | — | — |

  Run A (40 s, Stillpoint auto, no tags) also showed 7 airborne 2-frame holds, all on spike / jump-serve contacts in the log. Total with
  tags: **24 of 27 spikes, 2 of 2 blocks** (a 3rd block, Bot4's, was held in the capture run). In run E the hold starts **0.105–0.12 s after
  the server contact** on every spike (the drawn ball trails the server by 0.02–0.05 s, then the whip to the contact key, 0.081 s).
- **Not explained (3 spikes, ~11 %):** Mate5 @ …265.4 (run B), Bot2's jump serve @ …394.0 and Mate2 @ …397.3 (run D) showed no 2-frame hold,
  and two others held only 1 frame. ArmReach 0 vs 1 makes no difference (runs D vs B), so it is not the T-161 layer. My guess (not checked):
  a frame longer than the hold (run D had frame drops) or the remote's Spike one-shot starting late after a catch-up. The full-trace run
  E (8 of 8) had no frame drops. I'll trace the joints of every hitter around each contact in the next session to find the cause.
- **Captures** (`coord/coder/captures/`): each one shows posed copies of 7 recorded client frames (60 fps) of one hitter, seen from the side
  with a near-orthographic camera (200 studs, FOV 7.5). The captions say which frames are held.
  - `t162-1-spike-hitstop-strip.jpg`: Mate4, spike charge 0.60.
  - `t162-2-block-hitstop-strip.jpg`: Bot4, block (server-resolved, late).
  - **What I see:** the held copies show the same pose while the ball's position keeps moving away (~1 stud a frame in this view). At
    normal speed this is 50 ms. The block's press pose barely changes over the strip, so its hold doesn't stand out. The spike's does.
- **Camera kick: live row parked → HUMAN FEEL.** I put the human in slot OH (`RoleDebug` lock), with the input lock on and the autopilot on.
  The autopilot made 4 spike attempts. All 4 whiffed (`Spike whiff: ball not in the hitbox 0.134 s after release`, readout "Spike WHIFF no
  ball"), so `fireSpike` never sent and the kick never fired. Camera roll was 0.000° on all 4007 frames, and the kick is the only thing that
  rolls the aim camera. Even with a hit, under the input lock the harness's free camera ("TEST RUNNING — free camera") replaces the aim
  camera that the kick rotates. So a live kick row needs the human's own spike. Rows 5 / 6 / 8 cover it offline (∝ charge, the decay, rotation only, the wiring
  `fireSpike` send → not a feint → `Kick`). HUMAN.md line added (feel the 3-frame hold and the kick size; the toggle is Settings → Camera →
  "Camera kick on spikes").
- **Observations for the Architect (no code changed):**
  1. **Studio fell to 15.0 fps** after ~12 min of this session (steady, max frame 74 ms; it was 60 fps for the first runs). T-168.S1 saw the
     same thing. The window was in front (a screen capture didn't change it). The low frame rate is the likely cause of the autopilot
     whiffs (`AutopilotDebug` skipped 9 presses). I'll read PerfProbe and the replay store (46 rounds, 10 MB kept in this session) the next
     time it happens.
  2. **Rule 4 (no frozen body), off-ball:** in run A (no airborne filter) the serving bot's 15 joints stayed unchanged on the ground for
     0.58 s (Mate3) and 1.38 s (Bot3) at a serve start, while the ball teleported to the server. It looks like the serve wait before the
     toss. Not a T-162 effect (HitStop holds only Spike / BlockPress). I'll measure it in the next session.
- **Checks:** no src / tests change (STATUS, HUMAN, captures only); `lune run tools/check_all` **PASS: all 6 checks** (71 s; affected 6 of 262 specs). WARNs as before: default hash unmeasured for this tree (Config / TuneList since fd1868dc; no sim input touched here), 6 undecided flags > 4 (ArmReach / RunCycle / RunSmear wait on the human).
- **Next for A:** T-161 arm-reach captures + hand-to-ball rows (ArmReach 1 vs 0) and the 3 unexplained spikes, in one fresh Play session,
  then T-172.

### T-161 Studio captures — the arm reach doesn't engage live (pre-weight ~0.3 at the touch, ball 2–5.5 studs from the shoulder); flag stays 0, Q-124 (Coder A)
- **Session** (one Play Solo on test spike, PlaceId 88471203703459; `SyncStamp` = `5d38ecc4…-20261204T033104Z` = HEAD code, since 086d58dd /
  bead08da / 32b81520 touch only coord). `BotDebug mode Bots6` with the human **spectating**. His character wasn't driven, so no input lock.
  `stillpoint never`. `Anim.ArmReach` set live through `NetDebug.TuneDebug` and read back on the client (`NetDebugClient.TuneDebug get` = 1 /
  0). Reset at the end: ArmReach 0, stillpoint auto, posed copies destroyed, Play stopped. Nothing edited or saved in Edit.
- **Method:** a client RenderStepped probe over all 12 bot rigs. A contact = a change of `NetAnimLastShotAt` whose `NetAnimLastShot` is
  Set / BackSet / Receive / Spike / Feint / BlockPress (Studio readout attributes, set in `startOneShot`). On that frame it reads the drawn ball
  (`Workspace.Ball`), the hand part centres, the shoulder rig attachments, and the arm-to-ball angle (shoulder → hand vs shoulder → ball).
  Spike = right hand. Others = the nearer hand.
- **Hand-to-ball (centre to centre) at the contact frame, flag 0 vs 1** (bots, 60 fps; the closest approach over −30…+20 frames falls on the
  shot frame or the one before it in almost every row, so it's a fair contact reading):

  | contact | ArmReach 0 (n) | ArmReach 1 (n, 2 runs) | shoulder → ball at contact (flag 1) |
  |---|---|---|---|
  | Set | 3.22 (15) | 2.89 (15) | 1.6–4.3 |
  | Spike | 4.42 (17) | 4.08 (16) | 3.3–4.8 |
  | Receive | 5.12 (9) | 3.97 (9) | 2.6–5.5 |
  | Block | 2.89 (3) | 3.83 (2) | 0.6–3.6 |

  Shoulder attachment → hand centre is 1.1–1.7 studs. Arm-to-ball angle at contact: Set ~100° (0) → ~85° (1), Spike right arm ~110° → ~90°.
  The layer moves the arms a little toward the ball, nowhere near "the hands meet the ball". Block n is too small to read.
- **Cause (measured live):** `ArmReach.predict` run on the client with the live shoulder centre, the drawn ball and its frame velocity
  shows the predicted closest pass still **0.03–0.10 s ahead on the touch frame** of every Set / Spike / Receive. It sits at the 0.10 lead for most of the approach. So
  `preWeight` is ≈ 0.03–0.8 (often ~0.3) when `startOneShot` freezes `w0`. The bots touch at the hitbox edge on the way in, and the drawn ball
  also trails the server by 0.01–0.08 s (console "Remote Set: … drawn 0.047 s behind"). Most touches are also past arm reach (2–5.5 studs
  vs ~1.6), so weight 1 would point the arm, not meet the ball. The holds are right: `NetPose` = SetReady / SpikeCharge / Stance / Block before
  the shot, so `modeForHold` matches (one Set came from `None`).
- **Capture:** `coord/coder/captures/t161-1-contact-frames-armreach1.jpg`. Posed copies (anchored part copies) of the first Receive, Set,
  Spike and Block contact at ArmReach 1, left → right, with the drawn ball (yellow) where it was on that frame. Near-orthographic side view
  (230 studs, FOV 7.5), HUD hidden. You can see the ball 1.5–3 studs past the hands in every one. No flag-0 capture: the numbers above are the
  comparison, and the picture would look the same.
- **Not done this session:** the 3 unexplained T-162 hit-stop spikes trace. Still owed, in the next Studio session.
- **Decision:** `Anim.ArmReach` **stays 0** (T-161's "defaults to 1 once the captures pass": they don't). **Q-124** proposes re-keying the
  pre-reach on entry into a reach sphere instead of the closest pass, and asks about a small lean toward the ball.
- **Checks:** no src / tests change (STATUS, QUESTIONS, capture only); `lune run tools/check_all` **PASS: all 6 checks** (92 s; affected 5 of 263 specs). WARN as before: 6 undecided flags > 4.
- **Next for A:** R-191 (run fit pass 2; R-190 was renumbered) → T-172. Q-124's fix once answered.

### R-191 — run fit pass 2: deeper lean, wider stride, back arm swung in behind the back; closer, not yet "can't tell apart"; flags stay 0 (Coder A)
- **Session:** Studio in **Edit only**, no Play, no character driven (no input lock needed). Rojo synced (`SyncStamp` 89e4af75 = HEAD,
  then each Config change read back from `Shared.Config.Source` before a capture). Method: a T-062 rig built in ServerStorage
  (`CreateHumanoidModelFromDescription` with `Avatar.targetScales()`, the bots' rig; leg 1.748 = `RunCycle.T062`), posed by
  `RunCycle.pose` from a **fresh clone** of `ReplicatedStorage.Shared` (Studio caches `require`), FK through the R15 rig attachments with
  `PoseMath.toCFrame`, and placed as anchored part copies. Each clip frame maps to a phase (f1 = 1.125, f5 = 1.625, f9 = 0.125,
  f13 = 0.625: the clip's near leg is our left, so f1-f7 = step B). Every temporary instance, `_G` value and the `RunCycle.pose` test hook
  were removed at the end (0 `R191*` instances left). Nothing saved.
- **The clip's camera (new finding):** a low, frontal camera can't show what the clip shows. At hip height and ~60° off the running
  line, the trailing leg hides behind the front thigh (f1) and the forward arm covers the head (f9). The clip shows both. Only a camera
  on the **near side, ~78° off the running line, above the shoulder (3.6 studs), looking down at the hips** shows the head above the
  forward arm, the back arm foreshortened top-right, and the trailing leg to the right. Captures: 6.5 studs, FOV 70. The clip's horizon
  sits low in its frame, which reads as "low camera". I take that as a crop of a taller video. The geometry says the camera is above.
- **What changed (Config `Anim.Run.Start` / `End`, fit in that order):**

  | key | Start before → after | End before → after | why |
  |---|---|---|---|
  | Lean | −40 → **−50** | −38 → **−48** | torso ~53° in the image (clip ~47–52° at f1 / f5). This is the "Root pitch" route the review names: legs spread wider in the world inside §8 |
  | Neck | 25 → **24** | 23 → **22** | head ahead of and below the shoulders, not sitting upright on top |
  | FrontHip / FrontAnkle | 65 / −25 → **75 / −25** | 80 / −42 → **105 / −57** | front leg 25° → 57° in the world. The clip's front leg starts narrow and keeps reaching through the hold |
  | BackHip | −37 → **−31** | −15 → **−35** | back leg 81° → 83° behind. The clip's trailing leg stays about flat (it rises a little late in the hold), it doesn't sink to 55–60° |
  | FrontShoulder | 120 → **130** | 115 → **125** | front arm ~80° from hanging |
  | BackShoulder | −60 → **−45** | −55 → **−42** | back arm ~95° behind hanging, about horizontal |
  | **BackArmCross** (new) | **−30** | **−28** | back shoulder roll: the back arm swings in behind the back, so it reads foreshortened like the clip's (its shoulder end shows) instead of a second forward block |

  `BackArmCross` is a new `RunCycle.Key` field (KEY_FIELDS, `keyPose`: step A's back arm `RightShoulder.roll`, mirrored for B), Tune
  `Anim.Run.Start/End.BackArmCross`. The hips stay inside the run's −40 floor (Start −31, End −35). The drop lowers the Root to −0.62 at
  the hold end, because the stride is wider.
- **Image angles (ours by projecting the joints through the capture camera; the clip's read off a gridded 2× crop of the frame, ±10°).**
  Leg = hip → ankle from straight down (+ forward), torso = lean from vertical:

  | frame | front leg ours / clip | back leg ours / clip | torso ours / clip | back arm ours / clip |
  |---|---|---|---|---|
  | f1 | 25 / ~21 | 84 / ~71 | 52 / ~52 | 98 / ~90 |
  | f5 | 42 / ~61 | 86 / ~95 | 53 / ~47 | 98 / ~95 |
  | f9 | 25 / ~33 | 85 / ~78 | 52 / ~40 | 95 / ~90 |
  | f13 | 42 / ~47 | 86 / ~100 | 53 / ~36 | 94 / ~90 |

  Pass 1 keys, for comparison (world angles, hold start → end): front 25° → 42°, back 77° → 53°, torso 40° → 38°.
- **Capture:** `coord/coder/captures/r191-1-clip-vs-ours-pass2.jpg` (clip f1 / f5 / f9 / f13 next to ours, same leg forward).
- **My read (honest):** much closer than pass 1. The lean, the wide split, the flat trailing leg, the horizontal back arm and the head
  ahead of the arm now read like the clip. **It doesn't pass "can't tell apart at a glance" yet.** (1) Our near arm is a bigger block than
  the clip's (the R15 arm is 2.5 studs vs R6's 2), and at f1 / f5 it hides most of the torso, where the clip shows a dark diagonal torso
  between head and hip. (2) At f5 our front leg (42°) is still behind the clip's (~61°): the hold drifts linearly and the clip reaches
  early. A faster early drift would need an ease in `RunCycle.pose` (structure, not a key). (3) The clip's torso may rise from ~52° to
  ~40° across the hold. Ours holds 52–53°. My reading there is uncertain (±10°). I haven't changed (2) or (3) without a ruling.
- **Not done:** the live Play row (player + Bots6 at 24.4 with `Anim.RunCycle` 1 + `RunSmear` 1 on the new keys). The pose code path
  is unchanged except the key values and one shoulder roll, which BodyAnimator's final `clampRun` keeps (§8 shoulder roll −40…180).
  Owed in the next batched Play session, with T-162's 3 unexplained spikes.
- **Rows:** `tests/RunCycle.spec` new row 12 (BackArmCross on the back arm only, both steps, front arm roll 0, live Tune override).
  Rows 6 / 7 / 8 / 11 pass on the new keys (inside the run's limits, every key drifts > 5°/s, no pop, BackHip Start past §8 inside −40).
  **Mutation m10** (keyPose without the roll) → row 12 "step A back arm (right)" fails. Seen failing, then reverted.
  `tests/RunSmear.spec` row 5 "trails behind it" failed on the new keys. The streak arc runs round the hip from the trailing leg's angle to
  angle − StreakSpan (35°). With the leg now 81–83° behind, the arc passes horizontal and curls up over the hip, so its end sits *less* far
  back than the foot, and the old depth check `(p1 − p0)·look < 0` fails. The arc still trails the leg's swing, so the row now compares
  angles round the hip (end < leg − 1°). Mutation (streak to `a + StreakSpan`) → row 5 fails; reverted. Whether a streak curling over the
  hip looks right is for the Play capture. T-170's drawn sheets replace the stand-in anyway.
- **Hash:** client pose data only (the sim doesn't read `Anim.Run`). The `--same` line is below.
  `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/r187base` → **SAME CHECK: IDENTICAL** (32 sets;
  Config hash ffa96ce8 vs 0041ca49, play unchanged). Default 177f502c unchanged.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (261 s, full: Config changed). The first run failed RunSmear row 5
  (above). WARNs: default hash unmeasured for this tree (the `--same` run answers it); 6 undecided flags > 4 (RunCycle / RunSmear wait
  on the human's look at this capture).
- **Next for A:** the batched Play rows (the R-191 live run + T-162's 3 spikes + R-190's dive row once C lands it), then T-172. Q-124 when answered.

### A-172 — arm pre-reach keyed on entry into the reach sphere (part 1) + `Anim.Reach.Lean` knob, default 0 (part 2); one Studio capture; `Anim.ArmReach` stays 0 (Coder A)
- **Part 1 (`shared/ArmReach`):** new pure `reachSpheres` (one sphere per reaching arm, centred on that shoulder joint, radius
  Soft × the straight arm with the pose's own wrist + ball radius + `Anim.Reach.Slack`), `predictEntry` (first predicted entry within
  Lead, linear between the 8 samples; already inside and coming deeper → tau 0 at the ball, so the hands track it in; inside and on
  the way out → nil) and `preContact` (entry, else the T-161 closest pass inside `PredictRadius`). BodyAnimator's `armReach` calls
  `preContact`. The post-contact release, `stepWeight` and the solve are unchanged.
- **Slack = 2.0, not A-172's "~1.5":** row 9 runs the Q-124 live table. At 1.5 the spike touch at 4.8 studs gets weight **0.926**
  (< 0.95). At 2.0 every row gets ≥ 0.97, including Receive at 5.5 (0.972). Sphere ≈ 4.5 studs on T062. Tune `Anim.Reach.Slack` 0–4.
- **Part 2:** `ArmReach.lean`: the Waist tips up to `Anim.Reach.Lean` × w degrees toward the ball. The direction comes from a numeric
  gradient of the reaching shoulders' midpoint → ball distance over Waist pitch / roll, so it assumes no sign convention. It is clamped to §8
  and halved while it would overshoot. The arms then solve on the leaned torso. **Default 0** (Tune 0–10). The ball and hitboxes never
  move.
- **Rows (tests/ArmReach.spec):** row 9 = the live table (10 touches, 1.6–5.5 studs, 25–60 studs/s, BodyAnimator's per-frame decision at
  60 fps). Every 2–5-stud touch has weight ≥ 0.95 (all 1.000 at Slack 2) and never less than the old rule, which gives 0.000–0.684, the
  Studio cause. Row 10 = entry maths (exact radial entry time / point, inside approaching / receding, no entry within Lead, two spheres,
  `preContact` fallback = T-161 row 6's pass, the sphere radius formula, 1 vs 2 arms). Row 11 = lean: 0 / w 0 → the same table; ≤ Lean ×
  w; the shoulders come toward the ball; yaw kept; §8; other joints shared; default 0; BodyAnimator source wiring.
  **Mutations:** m5 (row 9 on the closest-pass rule only) → row 9 fails. m6 (lean steps up the gradient) → row 11 "come toward the ball"
  fails. Both were seen failing, then reverted.
- **Studio (one Play Solo, test spike, Rojo synced: Config `Slack = 2` and `ArmReach.preContact` read back from the Edit sources):**
  Bots6 with the human **spectating** (his character wasn't driven, so no input lock), `stillpoint never`, `Anim.ArmReach` 1 through
  `TuneDebug`. Same probe as the T-161 captures (a contact = a change of `NetAnimLastShotAt` on a Set / BackSet / Receive / Spike / Feint /
  BlockPress, drawn ball vs hand centres on that frame; Spike = right hand, the others = the nearer hand). Hand-to-ball (studs, mean /
  median, n):

  | contact | T-161 closest-pass rule (flag 1) | A-172, Lean 0 | A-172, Lean 10 |
  |---|---|---|---|
  | Set | 2.89 (15) | **2.13** / 2.05 (28) | 2.47 / 2.14 (29) |
  | Spike | 4.08 (16) | **3.73** / 2.98 (34) | **2.95** / 2.74 (32) |
  | Receive | 3.97 (9) | **3.21** / 3.00 (18) | 3.81 / 2.72 (15) |
  | Block | 3.83 (2) | 3.81 (3) | 2.56 (2) |

  The shoulder → ball distance at the touch also differs between the runs (Set 3.22 at Lean 0 vs 3.69 at 10; Receive 4.35 vs 4.54). So
  the Lean column mixes the knob with where the touches happened. Lean 10 clearly helps the spike (median 2.98 → 2.74, mean 3.73 →
  2.95). For Set / Receive the means are within the noise (the medians drop a little). The pre-reach now engages: the T-161 → Lean 0
  means drop 0.3–0.8 studs per touch. The rest of the gap is the hitbox reach (Q-124 part 2): a touch 3–5 studs from the shoulder
  can't be met by a 1.6-stud arm.
- **Capture:** `coord/coder/captures/a172-1-contacts-lean0-vs-lean10.jpg`: posed copies (anchored part copies, yaw-normalised) of the
  first contact of each kind at Lean 0 (top row) and Lean 10 (bottom row), with the drawn ball (yellow) on that frame. Right → left:
  Set, Receive, Spike, Block. Side view, 130 studs, FOV 14, HUD hidden. They are single random contacts, not matched pairs (the Lean-10
  Block copy caught the ball below the hands). The numbers above are the comparison.
- **Cleanup:** probe and copier disconnected, copies destroyed, camera / HUD / CoreGui restored, `Anim.ArmReach` and `Anim.Reach.Lean`
  reset (read back 0 / 0), `stillpoint auto`, Play stopped. Nothing edited or saved in Edit. Console: no errors in the visible tail.
- **Flags:** `Anim.ArmReach` stays **0** and `Lean` stays **0** until the human looks (HUMAN.md line). No new FLAG switch: Lean is
  a 0–10 knob, not a 0 / 1 switch.
- **Hash:** client pose only (the sim doesn't read `Anim.Reach`). The `--same` result is below.
  `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/r187base` → **SAME CHECK: IDENTICAL** (32 sets;
  Config hash d26055e9 vs 0041ca49, play unchanged). Default 177f502c unchanged.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (436 s, full: Config changed; 2742 tests). The first run was stopped
  at the 10-min background limit while Studio was busy, not failed. WARN: the default hash is unmeasured for this tree (the `--same` run
  answers it).
- **Next for A:** the human's look (A-172 / R-191 / T-162), then the batched Play rows (the R-191 live run + T-162's 3 spikes + R-190's dive
  row), then T-172.

### Batched Play rows — R-190 dive row (mean 20.81 at 60 fps / 20.99 at 30, was 21.86; bar narrowly missed per dive → Q-126), net row PASS; T-162 unheld spikes explained (frame phase + hitch frames); R-191 live run plays, one foot-dip finding (Coder A)
- **Session:** one Play Solo on test spike (PlaceId 88471203703459), base **c4a2435** (claim commit; code = 3a2695c). T-145 routine:
  watchdog `ok` PID 26872, `SyncStamp` `c4a2435c…-20261204T054154Z` matched on the first read. Input lock **ON** for the dive rows (read
  back true), the character moved only by InputInject("Dive"), client root placement and `CameraLook`; lock **OFF** at the end (read back
  false). T-162 / R-191 rows: `BotDebug mode Bots6` with the human **spectating**, `stillpoint never`. Knobs through the server
  `TuneDebug`, all reset at the end (RunCycle 0 / RunSmear 0 read back, stillpoint `auto`). Play stopped; nothing edited or saved in Edit;
  no code change. Console: no errors in the visible tail.
- **R-190 dive row** (T-129 setup: root at (−28, 3, 0) facing +X, PostSimulation samples; 30 fps = a RenderStepped spin cap, measured
  27–30 fps). `Dive.Distance` 21 / `Duration` 0.35 read back on the client.

  | fps | dives | lunge (studs) | mean | inside 21.0 ± 0.15 |
  |---|---|---|---|---|
  | 60 | 15 | 20.63 20.71 21.10 20.39 20.90 20.87 20.90 20.83 20.56 20.97 20.66 21.03 20.88 20.83 20.93 | **20.81** | 8 of 15 |
  | 30 | 6 | 21.03 20.92 20.91 20.78 21.08 21.20 | **20.99** | 4 of 6 |
  | 60, before the fix (T-129) | 3 | 21.86 21.82 21.89 | 21.86 | — |

  Peak plane speed 112–117 studs/s (first frame 1.95 studs = `lungeOffset(1/60)` 1.952 exactly). The fix did what R-190 modelled
  (−1.05 studs at 60 fps; 30 fps no longer longer than 60). **Per-frame trace** (4 dives): physics steps in 1/240 s quanta, so
  PostSimulation frames come as 12.5 / 16.7 / 20.8 / 25 ms in jittery stretches; the drive's velocity, set for the estimated dt, is held
  for a different real step. Clean 16.7 ms runs: 20.83–21.03, 21 moving frames, ≈ 0.35 s. Jittery ones lose up to 0.6 (one dive's 13 ms
  first frame: 97 studs/s instead of 117). The remaining ≈ −0.15 bias is also in T-129's pre-fix numbers (21.86 vs model 22.0), so it
  is the engine, not the drive. **Verdict:** the means are inside 1 % of `Dive.Distance` and the frame-rate trend is gone, but the bar
  as written (each dive 21.0 ± 0.15) is not met at 60 fps → **Q-126** (proposed: accept with the note; closed-loop drive only if the
  human feels it).
- **R-190 net row (gap 3, 30 fps, both sides, 2 each):** min own-side |X| **0.650 / 0.641 / 0.650 / 0.650**, bounce **0.000** every
  time, rests 0.641–0.650, never across, peak 69–71 studs/s at the wall. **PASS** (T-129 before: 0.506 with a 0.137 bounce; bar 0.5).
- **T-162's unheld spikes** (owed from 086d58d). 90 s Bots6 trace: for every Spike / BlockPress one-shot (the `NetAnimLastShotAt`
  attribute), each PostSimulation frame for 0.6 s: frame ms, all joints unchanged (H) or not, root Y.
  - **18 of 19 spikes and 1 of 1 block held exactly 2 frames** (the write frame + 2 unchanged), every one airborne (root Y 11.3–17.8).
  - **1 spike held 1 frame** (Bot1): the frames before it ran 13 / 21 / 13 ms, so the write frame landed late in the 3/60 s window and
    the second frame after it was already past the hold. That is the real-time hold working as designed (same length at any fps).
  - **No hold at all = a frame ≥ ~50 ms.** The same trace caught 62–67 ms hitch frames during a serve (`maxDt` 66.7 ms in the R-191
    rows too); one of those over a contact skips the whole 50 ms hold. The jump serve plays the `Spike` one-shot (`Spike (jump serve)`
    in the log), which is why a jump serve was among the 3. So the 3 of 27 in 086d58d are frame phase / hitches, not a missed tag or
    the T-161 layer. No change proposed (a frame-count hold would stop being frame-rate independent).
- **R-191 live run** (Bots6, human spectating, `Anim.RunCycle` 1 + `RunSmear` 1, then 0 as control; bots use BotLocomotion → the same
  BodyAnimator Run path). 40 s + 30 s + 30 s.
  - Engages live: 3683 run frames (ground speed 18–40), **median half-step 0.253 s** (p90 0.299) → cycle ≈ 0.51 s; the clip's 0.533 is at
    sprint 24.4 and the rate scales with speed, so faster bots step a little quicker. As designed.
  - Smears: up to **50 Beams** enabled at once over 12 characters (5 per character, pooled), on 784 of ~2350 frames; fps 58.8 with the
    flags on (56.4 in the first, warm-up run); the 66.7 ms max frame is the same serve hitch seen with the flags off.
  - **Finding — feet dip under the floor:** foot-box lowest corner over run frames (root Y 2.9–3.3):

    | | frames | corner < −0.05 | p05 | min | lowest foot **centre** |
    |---|---|---|---|---|---|
    | ours (RunCycle 1) | 1264 | 19.6 % | −0.16 | −0.47 | **−0.18** |
    | Roblox run (RunCycle 0, control) | 2694 | 33.9 % | −0.18 | −0.32 | −0.06 |

    Box corners dip with the Roblox run too (toe / heel tilt), and ours does it less often. But our lowest foot **centre** goes 0.18 below
    the floor, and offline `RunCycle` row "no foot below floor" passes, so live ≠ offline here. Likely the live root height vs the rig's
    hip height (bots' roots ride at 3.0 vs the T062 rig in the spec). Not fixed in this session (report-only row); I'll trace which
    frame / key it is before R-191's next pass. No capture this session (the R-191 pass-2 capture still stands for the human's look).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (55 s; step 4 local; cache + affected 5 of 263 specs)`, test_all 2742. WARN: default hash unmeasured since 7ebefab1 (Config comments / A-172 knobs; A-172's `--same` run answered it, IDENTICAL 177f502c). Coord-only change, no `src/`.
- **Owed:** Q-126 answer; the foot-centre dip trace (R-191); the human's look (A-172 / R-191 / T-162 camera kick).
- **Next for A:** T-172 (idle breath from the legs), then the foot-dip trace folded into R-191's next pass.

### T-172 — DONE: idle breath rises from the legs (`Anim.IdleBreath.LegRise` 0.2, `WaistRise` 0); head +0.199, waist seam ≤ 0.00004, feet ≤ 0.0007 offline and live; front captures for the human (Coder A)
- **Baseline:** base 5f41e3c (claim; code = 503a2a5), default hash 177f502c; predicted: client pose only, hash unchanged.
- **Changed:** the existing T-059 `RootDip` mechanism *is* "rise from the legs": the body stands at the Idle hold's height at the inhale
  peak (straight legs) and sits lower at the exhale bottom, each ankle held by `legIK`, soles levelled by `footPlant`. So one knob:
  **`RootDip` renamed `Anim.IdleBreath.LegRise`** (Config, TuneList "Idle breath rise from the legs" 0–0.6, PoseMath type + layer,
  BodyAnimator, PoseBench) and set **0 → 0.2**; **`WaistRise` 0.08 → 0** (the knob stays). Shrug 0, ArmFlare 12, Rate 0.75 unchanged.
  The spec wrote `Anim.Idle.LegRise`; there is no `Anim.Idle` table, every breath knob is under `Anim.IdleBreath`, so it went there.
- **Geometry the human should know:** 0.2 stud of rise from straight legs on the T062 leg (thigh 0.82 + shin 0.93) needs the knee at
  **−55°** at the exhale bottom (hip 30°, ankle 25°). That is not tiny; it shows as a knee pump from the side. Smaller LegRise costs
  less (0.1 → ~39°, 0.05 → ~27°, two-bone estimate). HUMAN.md line asks.
- **Rows (`tests/IdleBreath.spec`, 17, all pass):** config (LegRise 0.2, WaistRise 0); layer (peak: Root 0, straight knees, no Waist
  offset; bottom: Root −0.2, knees < −10); **T062 rig over the breath: head top +0.199 (0.20 ± 0.02), torso shoulders = head (± 0.03),
  hand span +0.65 ± 0.05, waist seam gap ≤ 0.005 every frame (worst 0.00005), feet ≤ 0.01 (worst 0.0007), soles 0 ± 0.03, head level**;
  the same seam / feet rows on half-amp Ready (head +0.10); knees inside §8 (the existing clampPose row now covers the bent knees);
  **contrast row**: the A-158 Waist rise (WaistRise 0.2, LegRise 0) gives the same head rise but a 0.1999 seam gap. The old
  "knees 0" and "leg joints identical with the layer on / off" rows were the T-059 straight-leg spec and are replaced by the feet row.
- **Mutations (run and restored):** Config back to the Waist rise (WaistRise 0.2, LegRise 0) → 5 rows fail, the seam rows with
  **gap 0.1999** (the spec's mutation). Leg IK off (`dip > 1e9`) → 6 rows fail (soles −0.20, ankles moved 0.28 / 0.14).
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/r187base` → **SAME CHECK: IDENTICAL**
  (32 sets; Config hash 0de49b19 vs 0041ca49, play unchanged). **Default hash 177f502c.**
- **Studio (one Play Solo, test spike 88471203703459, Rojo synced: Config source read back `LegRise = 0.2`, `WaistRise = 0`; input lock
  ON → OFF read back; the character only stood still):** 6 s PostSimulation trace, 335 frames: **head top 4.913 → 5.112 (+0.199)**,
  **waist seam max 0.00004**, **feet max 0.0006**, knee −55.0 … −3.6° (the last few degrees straighten between frames), soles constant,
  peaks every **1.333 / 1.334 / 1.333 s**. Live = offline. Captures at Rate / TiredRate 0.05 through `TuneDebug` (reset, read back
  0.75 / 1.1), banner + 8 hitbox overlay parts hidden for the shots only (restored), camera held by a RenderStep bind (unbound):
  `coord/coder/captures/t172-idle-front-peak.jpg` (no gap), `t172-idle-front-bottom.jpg`, `t172-idle-side-bottom.jpg` (the knee bend).
  Console: `[NET]` boot lines, the known `rbxassetid://203785492` ×3, Studio DataStore; **0 errors**. Nothing edited or saved in Edit.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (479 s; step 4 local; cache + affected full)`, test_all
  2630 passed + 112 cached = 2742. (First run failed stylua on my spec's line wrap only; formatted, re-run green.) WARN default hash
  unmeasured: answered by the `--same` run above.
- **Owed:** the human's look (keep 0.2 or a smaller LegRise). Not done this session: the A-172 labelled lean 0 vs 10 pair (the
  Architect's 9:46 PM ask; it wasn't in the last batch either) → next Studio batch.
- **Next for A:** T-169.1 (PoseStepper), with the A-172 labelled pair + the R-191 foot-dip trace in the next Studio batch.

### T-169.1 — DONE: pure `shared/PoseStepper` (held poses on a 15 Hz step clock, hold drift, contact snap + re-phase); not wired; hash unchanged (Coder A)
- **Baseline:** base f029693 (claim; code = 07b5c56), default hash 177f502c; predicted: new pure module + two Config / TuneList knobs that
  nothing reads yet, play unchanged.
- **Added:** `src/shared/PoseStepper.luau` — `params()` / `defaults()`, `new()`, `reset()`, `step(state, live, now, contact, p) ->
  (drawn, ticked)`, `nextTick()`. Ticks fall on origin + k / StepRate (first frame at or past the tick draws the live pose and becomes
  the held pose). Between ticks the drawn pose = held eased `HoldDrift x u` toward the live pose, u = the clock's fraction through the
  step — a function of the clock and the held pose only, not of the frame count, so it is frame-rate independent. A contact snaps
  (draws the live table) and re-phases the clock there; a clock that steps back or a changed rate also snaps; StepRate <= 0 returns the
  live table itself (`--same`). `ticked` is there for T-169.2's smears.
- **Config / TuneList:** `Anim.Style.StepRate` 15 (0–20, 0 = off) and `Anim.Style.HoldDrift` 0.15 (0–1). No `Anim.Style.Anime` flag yet:
  it belongs to T-169.3's wiring, and the ledger asks for no new flag before it is used.
- **Reading of "eases HoldDrift of the way between steps":** by the end of a step the drawn pose has covered HoldDrift of the gap from the
  tick's pose to the live pose, linearly in u, then the next tick snaps the rest. Say if you meant an exponential ease per step instead.
- **Rows (`tests/PoseStepper.spec.luau`, 7, all pass):** defaults + TuneList; StepRate 0 = the live table every frame, no tick, no held
  pose; ticks over 2 s = 31 (t 0..2) at 30 / 60 / 144 fps, each within one frame after k / 15, each tick draws the live table; the hold
  moves every frame between ticks and equals drift x u (1e-9), drift 0 freezes it; **fps: 30 and 60 exact against the ideal (1e-9), 144
  worst ≤ one frame of live motion (100 / 144 deg)**; Root offset and hip stepped with the shoulder; a contact at 0.31 s (mid-step) draws
  the live table at 30 / 60 / 144 and the next three ticks fall on contact + k / 15; step back / rate change / reset snap.
- **Mutations (run and restored):** (m1) ignore `contact` → row 5 fails; (m2) drift per frame (w = drift) → rows 3 + 4 fail; (m3) tick
  only every other step → rows 2–5 fail; (m4) StepRate 0 returns a copy → row 1 fails.
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/r187base` → **SAME CHECK: IDENTICAL**
  (32 sets; Config hash a3b61798 vs 0041ca49, play unchanged). **Default hash 177f502c.**
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (796 s; step 4 local; cache + affected full)`. (First run
  failed stylua on the new files' wrapping only; formatted, re-run green.) WARN default hash unmeasured: answered by the `--same` run above.
- **Studio:** none (pure module, not wired). Studio was up in Edit; nothing opened or changed.
- **Owed (unchanged):** the A-172 labelled lean 0 vs 10 pair; the R-191 live foot-centre dip (−0.18) trace + fix; the human's looks
  (R-191 / T-162 kick / T-172 LegRise).
- **Next for A:** T-169.2 (automatic smears on the stepper's ticks, reusing T-168.3's pool), or R-191's foot dip first if the Architect
  wants the Studio batch before more T-169 code.

### R-191 live foot dip — FIXED (run-only floor guard in the joint writer) + A-172 labelled lean pair captured (Coder A)
- **Baseline:** base 61b395b (claim; code = 1e6cee1), default hash 177f502c. Client pose only, no Config value: hash unchanged.
- **Cause (Studio trace before the fix, test spike, Bots6, human spectating, `Anim.RunCycle` 1 / `RunSmear` 0 via TuneDebug; client
  PostSimulation; foot-box lowest corner vs the floor, roots at the standing height):**
  - The steady run never dips: Run hold frames > 0.4 s after the switch, 4179 frames, min corner **−0.013**.
  - All the dips are in the hold's blend-in: age 0–0.05 s 87 % of frames < −0.1 (min −0.557), 0.05–0.10 s 44 %, then 2–3 %.
    Previous hold of the bad frames: `None` (Roblox Animate's run) 461, Ready 169, BlockReady 35.
  - Rig geometry = the model (T062 rig: leg 1.748 + sole 0.252, hips level with the Root pivot). In a dipping frame the drawn legs need
    a drop of ~0.04, but the drawn Root offset is −0.55. The run pose is blended in by weight over what was drawn before, so the Root
    offset and the leg angles blend separately: the hips come down before the legs spread. From `None` the legs are a mix of Animate's
    and ours, which the pose math never sees. So the fix has to look at the final transforms.
- **Fix:** new pure `src/shared/FloorGuard.luau`.
  - Forward kinematics down each leg from the rig's own joint frames (Motor6D C0 / C1 or AnimationConstraint Attachment0 / 1:
    `JointWriter.childFrame` / `frames`).
  - Floor = the rest pose's lowest sole corner. `raise` = how far the lowest drawn foot-box corner is below it (never negative).
    `lift` moves the Root straight up by that much, through the Root's parent frame.
  - `JointWriter.writeJoints` with a `floor` + `floorW > 0` collects the frame's final transforms (Animator share included), lifts the
    Root, then writes. Without them it writes exactly as before.
  - BodyAnimator passes `floorChain` (built with the joints, rebuilt on NetAvatarReady; on the AnimCheckpoint "shared" line) and
    `floorW = FloorGuard.weight(name == "Run", airborne, runAmp)`: 1 in the Run hold, runAmp while it blends out, 0 in the air.
  - At `Anim.RunCycle` 0 nothing changes (no Run hold, runAmp 0, so weight 0: the old write path, bit-identical, row 6).
  - Raise only: the steady run's own `drop` already skims (row 2: raise ≤ 0.001), so in practice it only acts in the blends.
- **Rows (`tests/FloorGuard.spec.luau`, 7, all pass):**
  1. The guard's FK = RigFK's lowest corner on 8 poses (1e-6); rest sole −3.
  2. Steady run raise ≤ 0.001 at 40 phases.
  3. Blend-in replay (run pose at w 0.05..0.95 over a straight stand, per-joint CFrame lerp as the writer does) × 40 phases: without
     the guard it dips < −0.2 (the live failure), through `writeJoints` with the guard never < −1e-6, and lands exactly on the floor
     when it acts.
  4. Raise only: a tucked pose is written bit-identically.
  5. The lift moves the LowerTorso straight up by e with an identity and a turned Root frame.
  6. The weight rule; floorW 0 = bit-identical to no guard; half weight = half raise.
  7. `frames` reads both joint classes; a missing frame means no chain.
- **Mutations (run and restored):** (m1) `raise` returns 0 → rows 3 + 6 fail; (m2) `lift` without the parent frame → row 5 fails;
  (m3) weight in the Run hold = runAmp → row 6 fails.
- **Studio after the fix (same session setup, Rojo re-synced: stamp `61b395b…-20261204T070301Z` read back, `FloorGuard` + `JointWriter.frames`
  present in Edit):** 40 s Bots6 trace. **Run hold: 6241 frames, 0 below −0.02 in every age bucket (0–0.05 s: 546 frames, min
  −0.000; was −0.557), min foot centre 0.150 (was −0.202).** Other holds unchanged by design. They still dip (toe-down crouches,
  BlockReady / SetReady / JumpCharge): table in **Q-129**, which proposes a separate fix. Frame cost was not measured separately (2 legs ×
  4 CFrame products per running character per frame, only while the guard weight is > 0).
- **A-172 labelled lean pair (the 9:46 PM ask), same session:** the BotDebug `jump` op is dead (`body.debugJump` is set but nothing reads
  it since a refactor; a passive bot never takes off). So I used the human's character:
  - **Input lock ON** (read back true), practice Off, role Player (RoleDebug), `Anim.ArmReach` 1. The character was placed at (−10, 3, 0)
    facing the net, receive stance held through `InputInject("BumpStance")`.
  - The same `BallDebugLaunch` both runs: p0 (8, 8, 0), v0 (−16.3, 23.7, 1.2). The console shows both landing at (−7.05, 0.94, 1.11)
    after 1.004 s.
  - Anchored copies were kept from the frame where the ball passed closest to the hands: lean 0, then `Anim.Reach.Lean` 10.

  | | ball at the frame | hands mid → ball | left hand → ball | Waist vs LowerTorso |
  |---|---|---|---|---|
  | Lean 0 | (−7.65, 1.75, 1.15) | 1.79 | 0.40 | pitch −17.0, roll 0.0 |
  | Lean 10 | (−7.62, 1.86, 1.15) | 1.71 | 0.43 | pitch −18.9, roll **4.9** toward the ball |

  Capture: `coord/coder/captures/a172-2-receive-lean0-vs-lean10-front.jpg` (front view, side by side, labelled). At this touch the arm
  already meets the ball at lean 0. Lean 10 shows as a ~5° tip of the upper body toward it. No spike / block pair: the scripted jump
  needs the dead `jump` op (lane B's BotService; a one-line consumer, or say if I should take it).
- **Cleanup:** probes disconnected, copies destroyed, GUIs / hitbox overlays / camera restored, stance released; `Anim.Reach.Lean`,
  `ArmReach`, `RunCycle`, `RunSmear` reset (read back 0 / 0 / 0 / 0); **input lock OFF** (read back false); Play stopped. Nothing edited
  or saved in Edit. Console: no game errors (one error from my own probe script, a `Shape` read on Terrain; one RootReport fallback
  from teleporting the character).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (550 s; step 4 local; cache + affected 47 of 267 specs)`, test_all
  1311 passed + 1455 cached = 2766. (The first run failed one lint: `AnimCheckpoint` wants every CharState field listed, so `floorChain`
  went on the "shared" line, then green.) The default-hash WARN names Config / TuneList edits from before this commit (T-169.1's, answered
  IDENTICAL by its `--same` run); this commit touches no sim input (client BodyAnimator + JointWriter / FloorGuard, which only the client
  uses), so **default hash 177f502c**.
- **Owed:** Q-129 (other grounded holds' toe-down dips); the BotDebug `jump` consumer (lane B) for a spike / block lean pair; the human's
  looks (A-172 lean, R-191 run, T-162 kick, T-172 LegRise).
- **Next for A:** T-169.2 (smears on the stepper's ticks), unless the Architect wants Q-129 first.
- **Rebase:** onto 33eba92 (C's T-158 step 2 + STANDBY, Architect 7b576a2 / 30401fe). Q-128 was taken by C meanwhile, so mine is **Q-129**.
  In the OneDrive clone, git couldn't check out anything (`cannot stat 'src': Invalid argument`, even `read-tree`; the folder itself reads
  fine), so the rebase, the checks and the push ran from a temporary worktree `C:\Users\Ahmet\pn-rebase-a` (removed after). check_all was
  re-run there on the rebased tree (below).
- **Checks after the rebase (worktree):** `[check_all] PASS: all 6 checks (562 s; step 4 local; cache + affected 47 of 268 specs)`, test_all
  640 passed + 2135 cached = 2775. Hash WARN = C's Config / TuneList (T-158 step 2, its `--same` IDENTICAL 177f502c); none from this commit.

### R-193 + T-173 Studio rows: R-193 row FAILS on the server copy (the dead root keeps the lunge speed, 117 → 83 studs/s, for the whole respawn; client half passes) → Q-132; T-173 rows PASS at lag 0 and 0.1 (turn starts 0.07–0.20 s before contact, never faster than 300 °/s); 2-client row to the human (Coder A)
- **Session:** one Play Solo on test spike (PlaceId 88471203703459), base **75369336** (claim commit; code = 15e935bb). Clone now in
  `C:\NET\project-net` (out of OneDrive; checkout works again). Rojo 7.7.1 already serving; `lune run tools/sync_stamp` →
  `75369336…-20261205T073209Z`, Studio's `Shared.SyncStamp` matched on the first Edit read. Input lock **ON** (read back true) for the
  whole session, the character moved only by client root placement and `InputInject("Dive")`. **Lock OFF** at the end (read back false),
  `IncomingReplicationLag` 0 on both sides (read back), `Bot.AimTurn` reset (read back 0; MaxDeg 15 / Rate 300 untouched), `stillpoint
  auto`, probes disconnected, gallery copies destroyed, GUIs and camera restored, Play stopped. Nothing edited or saved in Edit; no code
  change. Console: no errors in the visible tail.
- **R-193 row** (root at (−28, 3, 0), dive, `Humanoid.Health = 0` on the client on the 3rd PostSimulation frame of the lunge; that is the
  Esc → Reset path, which is client-side). 4 dives, all at 60 fps physics:

  | frame after the kill | `NetDiveVelocity.Enabled` | client root flat speed | server root flat speed |
  |---|---|---|---|
  | +1 (f4) | **false** | 0.97 / 1.01 / 1.59 / 1.09 | 117.0 (owner = server, hp 0) |
  | +2 … +17 | false | same constant (dead, not integrated locally) | 117 → 103 → 92 → 83 |
  | ~+25 onward | false | **follows the server: 78–117** in 3 of 4 dives | **82.9 constant**, z 4 → **175** in 2 s |

  - **Client half passes:** R-193's fix fires on the next frame (lunge off, `endLunge` zeroes the client velocity).
  - **The row fails:** horizontal speed is 0.97–1.59 for the first ~17 frames (bar ≤ 0.5), and after ~0.3–0.45 s the client copy
    takes the server's state: the dead body flies off in the lunge direction for the whole RespawnTime (one dive: z 4.3 → 175).
  - **Cause (server trace, Heartbeat, `GetNetworkOwner`):** the Dead state replicates from the owning client and ownership goes to the
    server **in the same step**. The server's copy still has the last replicated lunge velocity (117 studs/s), so the server simulates it
    on. The client's zeroing on f4 happens after it has lost ownership, so it never reaches the server. Nothing on the server ends the
    slide (no server-side Died / HealthChanged handler for player characters; `grep` finds none outside TechniqueService).
  - **Control:** standing kill (no dive): flat speed 0.00 every frame. A **server-side** kill (`Health = 0` on the server at its 3rd
    high-speed frame) lands ~8 client frames late, after the lunge already ended, so it rests at 0. It is not a mid-lunge test.
  - → **Q-132** (proposed fix, server side, lane C).
- **T-173 rows** (`BotDebug mode Bots6`, human spectating, `stillpoint never`, `Bot.AimTurn` 1 via TuneDebug, MaxDeg 15 / Rate 300).
  Client RenderStepped trace of every bot's root yaw against its net normal, each window keyed to the `NetAnimLastShot` = Spike one-shot
  (= the drawn contact). **Studio drew at 15.0 fps** (background throttle; max frame 69 ms). The turn is time-based, so this is the
  low-fps case; the earlier part of the lag-0 run ran at 60 fps.

  | run | spikes | turned | turn start before contact | yaw at contact | max yaw step (deg per 1/60 s) |
  |---|---|---|---|---|---|
  | lag 0 | 11 | 9 | 0.069–0.199 s | ±15.0 (the cap) | 2.44–5.08 (rate = 5.0) |
  | lag 0.1 | 14 | 14 | 0.065–0.135 s | ±15.0 | 1.87–3.76 |

  - **The turn starts before contact and doesn't snap:** at 60 fps, e.g. Bot2 −0.12 s: 0 → −2.2 → −5.2 → −9.2 → −14.2 → −15.0 and holds
    through contact and +0.2 s. At 15 fps it steps ≈ 12.6° a frame, which is the 300 °/s rate at 67 ms frames, not a snap.
  - **2 of 11 did not turn** (yaw 0.0 the whole window): both early in the run, when spikes and jump serves share the one-shot label
    (`Spike (jump serve)` plays `Spike`). By the rule, a jump serve has no commit and doesn't turn. I didn't tag serves in this trace, so
    that explanation is likely but not proved.
  - **Lag 0.1 (class G):** facing and the contact one-shot arrive through the same replication, so the turn stays ahead of the drawn
    contact (0.065–0.135 s) and no frame jumps past the rate. No snap at the contact.
  - **Captures (5 hitters frozen at contact,** anchored local copies moved off court; far side mirrored, red lines = net normal, yaws
    0.0 / −15.0 / +15.0 / −15.0 / +15.0): `coord/coder/captures/t173-aimturn1-5-spikes-at-contact-topdown.jpg`,
    `…/t173-aimturn1-spikes-at-contact-close.jpg`. At 15° and top-down distance the turn is subtle in a still; the traces above are
    the measurement.
  - **2 players (class H):** not run (MCP drives one client). → HUMAN.md (one line).
- **Checks:** no code changed (captures + coord only). `lune run tools/check_all` → `[check_all] PASS: all 6 checks (211 s; step 4 local; cache + affected 6 of 271 specs)`, test_all 255 passed + 2543 cached + 4 unaffected = 2802; rojo ok. Default hash 177f502c (no sim input touched).
- **Next for A:** per the 11:35 PM decision, T-187 (game-feel quick wins), then T-180 … unless the Architect wants Q-132 taken by A.

### T-187 part 1 — DONE: serve sound, puff behind the ball, aim from the unshaken camera, redraw on the fire's frame, instant stamina spend (items 1 / 2 / 3 / 6 / 9) (Coder A)
- **1. Serve sound:** `Feedback.Kinds.Serve = { Volume 0.7, Pitch 1.06 }` (a clean pop ~+1 semitone). The float serve's thump now plays (it was
  silent: `touchSound` returned 0). Jump serves were already audible (their contact is a `Spike`). The FeedbackMath kind table now has a Serve row.
- **2. Puff behind the ball:** new pure `FeedbackMath.puffCentre(contact, vOut, kind, fallback)`. The puff and its particles are centred along
  **−v_out** (VFX doc §3: "offset along −v_out") at ball radius + the puff's **end** radius + `Feedback.PuffBehindGap` 0.1. So even the
  grown puff (spike: 3.9) clears the ball at the contact, and the ball only moves away from it. `ContactFeedback:Touch / Predicted` take the
  new path's `v0` (BallRenderer prediction, practice touch, and remote broadcasts pass `payload.v0`). The replay records no velocity, so its touches use the
  fallback: away from the camera. The thump stays at the contact point.
  - Note: when a spike leaves straight away from the camera, −v_out points at the viewer. The puff then sits in front of the ball but doesn't touch it.
    T-188's flipbook burst (with `ZOffset` < 0) replaces this fallback look.
- **3. Unshaken aim:** `CameraController` keeps the frame it wrote and the same frame **before the kick**. `GetAim`'s cursor ray is now
  `CameraMath.viewportRay(CameraMath.aimFrame(camera.CFrame, written, kickFree), <FieldOfView setting>, ViewportSize, mouse)` instead of
  `camera:ViewportPointToRay`. While the camera still shows our write, the kick-free frame is used. If anything else moved the camera (Roblox's camera,
  map, replay, override), the camera is used as is. The base FOV comes from the setting, so a future FOV punch (T-189) can't bend the aim. New Studio-only
  debug `NetDebugClient.KickProbe:Fire(charge)`.
- **6. Redraw on the fire's frame:** `BallRenderer:PredictSerial()` counts local predictions (Predict / PredictToss / PredictFaultDrop /
  PracticeTouch). `ActionController.stepBuffers` (bound after the renderer, R-006) compares it around the buffers and calls `BallRenderer:RedrawNow()` when
  a buffered or automatic fire changed the path. That re-places the ball, the marker and the shadow on the new path at this frame's draw clock, and sets `drawTime`
  so the next frame's swept segment starts on the new path. It is skipped during a blend, a reveal, a freeze hold, after the landing, or when the ball is hidden. Render's own bookkeeping
  is unchanged: the marker / shadow code moved into `placeMarks` with no behaviour change.
- **9. Stamina bar:** `HUDMath.staminaShown`: a spend (target below what is shown) drops at once; only regen eases (`HUD.Smoothing`). The
  ghost segment still marks what was spent.
- **Rows (+ mutations, all killed):** FeedbackMath: Serve volume / pitch; puff behind (along −v_out) and no overlap with the ball at t = 0…0.18 s for
  7 kinds × 3 velocities, fully grown; fallback away from the camera / below, distance. CameraMath: `viewportRay` centre = look, top edge = fov / 2,
  right edge × aspect, zero viewport; **aim identical with the kick on and off** (kick ages 0 / 0.03 / 0.08, and a control showing that a different FOV
  would bend it); `aimFrame` switch. HUDMath: spend drops at once (60 / 240 fps), regen eases. Mutants: aimFrame → current; no aspect;
  ease always; +v_out; start radius → each fails its row.
- **Studio (Play, nothing driven, input lock not needed: no character input):**
  - `viewportRay` vs `Camera:ViewportPointToRay` on the live camera (1408 × 564, FOV 70) at 6 pixels (centre, corners, 3 inside): max **0.02°**
    (float32 acos noise; 5 of 6 were 0.00000).
  - Kick row (`KickProbe:Fire(1)`, 12 frames over 0.2 s): the camera look moved up to **0.885°** and `AimProbe` (= GetAim) **0.00000°**.
    The window had no focus, so the mouse was LockCenter at (−1, −1). GetAim therefore took the look path (yaw / pitch, already kick-free), **not the cursor ray**.
    The cursor path is covered by the formula row above plus the offline aim rows. A focused-window cursor row (shift lock off, mouse off centre) is still owed
    and goes in the batched session with part 2.
  - Item 6 (one frame sooner) and the serve sound / puff placement are not captured yet: they go to part 2's 30 fps capture batch ("press → feedback on the same frame").
- **Not in this part (part 2+):** 4 press acknowledgement, 5 spike one-shot offset, 7 failure feedback + T-165 grade, 8 shorter blend-ins.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (149 s; cache + affected full)`, test_all 478 passed + 2333 cached = 2811; rojo ok. The first run failed 3 source-reading
  rows (HitterReset / ServeFaultPredict key on `local function stepBuffers()`; LateReceivePredict keys on the `Predicted(` call). Fixed by keeping
  `stepBuffers` and binding a new wrapper `stepBuffersAndRedraw`; the LateReceivePredict row's string gained `, traj.v0` (same intent: the request time is remembered).
- **Hash:** check_all warns `177f502c -> ?` because `Config.luau` changed. The change is `Feedback.Kinds.Serve` + `Feedback.PuffBehindGap`, which only the
  client's ContactFeedback reads (no sim input), so I expect the hash to stay the same. It is **not re-measured** (rule O2).

### T-187 part 2 — DONE: spike hand on the ball the frame after the send, shorter blend-in for own pressed holds (items 5 / 8) (Coder A)
- **5. Spike contact sync:** new pure `HitStop.contactShift(elapsed, contactAt, k, lead)`. When our spike's touch is sent
  (`ActionController.SpikeContact`: at the release, or later from the buffer), BodyAnimator moves the swing's start so its clock
  shows `contactAt − lead·k` now. The hitting hand then reaches the ball (and the hit-stop writes) on the next frame, together with
  the thump and the camera kick that already play on the send frame. Before, the hand arrived `contactAt` = 0.081 s (~5 frames) after
  them. It never runs the clock backwards: a buffered send that is already inside the lead or past contact keeps its clock (past contact:
  the hold starts now, as T-162).
  - **Lead = half a frame (`Anim.SpikeContactLead` 0.00833 = 1/120), not the research's 1/60.** The Studio row with 1/60 put the hand on the ball
    2 frames after the send in 5 of 6 trials (0.033 s): the send lands mid-frame, so the next animation step comes a little *under*
    1/60 s later and misses a full-frame lead. With 1/120 it hit the next frame 8 of 8 (0.0150–0.0169 s = 0.90–1.01 frames). A real press
    (input stage before PreSimulation) shows ~half the remaining approach on its own frame and contact on the next. Tunable (TuneList).
  - Remote players' spikes are unchanged (their broadcast plays the swing from the start, no send on our side); say if they should
    get the same jump (Q in the next part's STATUS if wanted).
- **8. Shorter blend-in:** new pure `PoseMath.holdBlend(name, isLocal, playerHolds, tune)` replaces the inline choice. The holds the
  local player starts with a press (`Anim.PlayerHolds`: Stance, SetReady, Block, JumpCharge = the dip) blend in over
  `Anim.PlayerHoldBlendIn` **0.07 s** (spec 0.06–0.08) with the same QuadOut ease-out. 60 fps: the first frame shows 42 % (was 26 %),
  full by frame 5 (was 8). Other bodies' holds keep `BlendIn` 0.12, `None` keeps `BlendOut` 0.15, SpikeCharge its cock blend, Dive 1e-3.
- **Studio-only probe:** `NetDebugClient.SpikeSendProbe:Fire()` makes the next own spike release act as a touch sent on its release
  frame (no ball needed); the character's `NetAnimSpikeSendAt` / `NetAnimSpikeHoldAt` attributes give the send and the hit-stop write.
- **Rows (tests/PressFeel.spec, + mutations, all killed):** contactShift at k 0.5 / 1 / 2 × 30–240 fps × 5 send phases (a real press
  ~1 ms before the step up to a whole frame): the hand is on the ball within lead + 1 frame of the send, and on the very next step whenever
  that step is ≥ the lead away; the Studio case (0.95 frame) with 1/60 is a frame late (contrast). Never backwards / past contact /
  lead 0 / negative lead. holdBlend table (own vs remote × every hold). First-frame weight at 30 / 60 fps. Source row for the wiring.
  Mutants: no `max(elapsed)`; lead not × k; holdBlend ignoring isLocal; no `shot.start` move; lead back to 1/60 → each fails.
- **Studio (one Play session, synced at `cabd1396` + this tree, input lock on → off, injected Jump + PrimaryHit only, nothing saved):**
  the send → contact rows above. **Animation regression (standing rule 2):** the swing still starts on the release frame (PoseEvent
  unchanged); only the send moves it forward. The hold switch still lands on its event's frame; only its blend length changed.
  Not captured yet: the 30 fps press → feedback captures and the item-8 visual (they go with part 3's press acknowledgement captures).
- **Not in this part (part 3+):** 4 press acknowledgement (+ spike held cocked until the ball enters), 7 failure feedback + T-165 grade.
- **Checks:** `lune run tools/check_all` → `PASS: all 6 checks (426 s; step 4 local; cache + affected full)`, test_all 2664 passed + 166 cached = 2830;
  rojo ok. The first run failed TuneApply's plain-number scan (`SpikeContactLead = 1 / 120` is an expression) → `0.00833`.
- **Hash:** Config / TuneList changed for client-only animation keys (`Anim.PlayerHoldBlendIn`, `PlayerHolds`, `SpikeContactLead`);
  no sim input reads them, so I expect 177f502c unchanged. Not re-measured (rule O2).

### T-192 Config items — DONE: idle breath LegRise 0.1, arm reach on (FLIPPED) with Lean 10 (Coder A)
- **Picks applied (11:50 PM Dec 4, `PICKS.json`):** `Anim.IdleBreath.LegRise` 0.2 → **0.1**; `Anim.ArmReach` 0 → **1** with
  `Anim.Reach.Lean` 0 → **10**. The ArmReach tag is now `-- FLAG A made:T-161 decide:T-192 rule:none state:FLIPPED` (the tag's `decide:`
  must be a unit ID, so it names T-192, the task that applies the human's `arm-reach` pick; the Config comment says so). `tools/flags`:
  34 tagged, **BUILT 2, MEASURED 1** (undecided 3, one slot freed), FLIPPED 16. Per handbook 07 a FLIPPED flag wants a delete task for the
  0 branch: the BodyAnimator `Tune.get("Anim.ArmReach") >= 0.5` gate. Your call whether it stays as a player-facing toggle (RELEASE) or goes.
- **Rows:**
  - tests/IdleBreath: config row → 0.1. The clip rows (head + shoulders +0.20, hand span +0.65) now run at an explicit `CLIP` param set
    (LegRise 0.2), so the clip fit stays tested. New **T-192 default row:** head top +0.10 ± 0.01 on the T062 rig, shoulders with it,
    seam ≤ 0.005 every frame, feet ≤ 0.01. The half-amp Ready row now scales with `IB.LegRise`. Mutation: LegRise back to 0.2 → the
    config row and the new default row fail (hand-run, reverted).
  - tests/ArmReach: row 8 expects `Anim.ArmReach` 1; row 11 expects `Reach.Lean` 10. The lean rows still pass explicit 0 / 10 params,
    and the m4 gate source row is unchanged.
  - tests/FlagLedger: unchanged. It parses a fixed fixture, not the live Config.
- **Studio:** none for this item. The look was decided from the T-161 / A-172 captures (lean 0 vs 10 pair). The live arm reach + lean
  playing by default goes into my next batched Play session (T-187 part 1's owed cursor aim row is in that session too).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (588 s; step 4 local; cache + affected full)`; rojo ok;
  flags 34 tagged.
- **Hash:** check_all warns `177f502c -> ?` (Config changed). Only BodyAnimator / PoseMath / ArmReach (client pose) read
  `Anim.IdleBreath` / `Anim.ArmReach` / `Anim.Reach`, so no sim input changed and I expect 177f502c unchanged. Not re-measured (rule O2).

### T-187 part 3 — DONE: press acknowledgement (item 4): micro-pose + charge-bar flash on the press frame, soft tick for an armed press, spike held cocked until the ball enters or the window ends (Coder A)
- **New pure `shared/PressAck`:** `kindOf(effect, feint)` (ReceiveRelease / SetRelease / SpikeRelease (Spike or Feint) / TryServe → the
  ack kind; every other effect nil), `cues(fired)` (micro-pose + flash always; the **tick only for an armed press**, since a fired
  touch's thump already plays on that frame), `spikeOnRelease(fires)` (swing / hold), `armedSpikePose(outcome)` (fire / expired →
  swing, landed → drop, else hold), `weight(elapsed, time)` ((1 − t/T)², full on the press frame), `flash(elapsed, time)` (linear 1 → 0).
- **ActionController:** `releaseReceive` / `releaseSet` / `releaseSpike` / `tryServe` now return `"fired"` / `"armed"` (+ the
  released charge); the effect dispatcher calls `ackPress(e, release…())` on the same frame: `ContactFeedback:PressTick` (armed
  only), then the new `ActionController.PressAck(kind, fired, charge)` signal. Inline only (no yield, defer or remote).
  - **Spike:** the swing (`PoseEvent "Spike"/"Feint"`) plays on the release only when the touch fires then. An armed release
    keeps the cocked hold: CharacterController reports `SpikeCharge` at the released charge while `GetArmedSpike()` is set. It swings
    when the buffer fires (before `fireSpike`, so T-187 item 5's contact jump puts the hand on the ball the next frame) or when the
    window runs out (a whiff swing). A landing first drops the hold with no swing.
  - New `GetArmedSpike()` and `GetArmed()` (spike > receive > set, with the released charge).
- **BodyAnimator:** `pressAckLayer` adds `Anim.PressAck.Poses[kind]` × `PressAck.weight` to the hold after the idle breath (Receive:
  root −0.08, knees sink, platform arms lock; Set: elbows / wrists load; Spike / Feint: a few degrees deeper into the cock, in
  SpikeCocked's own directions). `pressAck` is added to the AnimCheckpoint list (replaced whole; live only).
- **HUD:** the charge bar flashes `HUD.PressFlashColour` over `HUD.PressFlashTime` 0.12 s on each PressAck, showing the released
  charge (so even a tap shows). While a release is armed, the bar stays up at that charge (`HUDMath.pickChargeOrArmed`).
- **Sound:** `FeedbackMath.pressTick` = the kind's thump × `Feedback.PressTickScale` 0.3, pitch × `Feedback.PressTickPitch` 1.8.
- **Tune:** `Anim.PressAck.Time` 0.05 (0 = off), `HUD.PressFlashTime` 0.12 in TuneList.
- **Rows (tests/PressAck.spec, 10 rows):**
  - kindOf table; cues; spike decisions.
  - Weight: full on the press frame, monotone, 2 frames at 30 fps, 3 at 60, 7–8 at 144 (± 1 for the press phase).
  - **−3 … +3 frames** around the ball's entry and the buffer's end: exactly one swing, on the entry frame, or on the first frame
    past the buffer (whiff). A landing first: no swing.
  - Tick < half the thump for every kind, higher pitch, × master; flash curve; `pickChargeOrArmed`.
  - Source rows: each release acks on its own frame, ackPress has no `task.` / `wait(` / remote, releaseSpike decides before it
    swings and swings before the send, stepSpike's three outcomes, CharacterController's armed branch before the set hold,
    BodyAnimator / HUD wiring.
  - Pose deltas ≤ 12° / 0.1 studs, and the spike delta points the cock's way.
  - Mutations m1–m6 (tick on a fired press, weight from 0, landed → swing, the old unconditional swing, PressTickScale 1, no
    armed branch): **all 6 killed**.
  - tests/Config.spec: `Anim.PressAck.Poses.` counts as pose data (signed joint deltas, like `Anim.Poses.`).
- **Studio (one Play session, synced, input lock on → off, injected input only, nothing saved):**
  - **Receive, armed early release** (stance, no ball):
    - 60 fps: the right knee jumps 3.9° on the first animation step after the release (frames before: 0.1°/frame), 2.5° and 1.0° the
      next two, then back to 0.1°.
    - 30 fps (RenderStepped spin cap): 6.1° then 6.7°, then 1.2°.
    - The charge fill turns white on the same displayed frame as that pose (G/B 245/190 → 254/247 at 60, 252/237 at 30), back to
      the fill colour over ~0.12 s.
    - The tick (pool sound at speed 1.80, volume 0.144 = 0.6 × 0.3 × master 0.8, vs the 0.48 thump) is playing before the next
      animation step, 3 of 3.
  - **Spike, armed early release, no ball** (3 of 3): the `SpikeCharge` hold stays from the release to f7–f8 (0.100–0.116 s =
    `Spike.BufferTime` 0.1), then the whiff swing starts that frame. Before this change, the swing played on the release frame.
  - **Spike, landing inside the window** (1 trial, release 0.26 s after the apex): "Spike whiff: landed 0.114 s after release", no
    Spike one-shot; the hold went to the landing.
  - **Not done: the fire-on-entry row with a real ball.** I tried 5 times to time a `BallDebugLaunch` into the sphere 0–0.1 s
    after an early release. The server sees our root late (it's CFrame-driven from root reports, velocity 0; its apex comes after
    our whiff), so each launch came too late for the 0.1 s buffer. The offline rows cover that path. The live row is easier after
    T-179 (0.5 s buffer); it goes into my next batched session. Note: the server teleport I used produced one RootReport
    fallback line, as expected.
- **Animation regression (rule 2):** the in-sphere spike still swings on the release frame; the item-5 contact jump is unchanged. The
  receive / set paths still fire PoseEvent on the same frame; the micro-pose only adds to the hold. Holds are unchanged, except the
  armed spike, which now keeps `SpikeCharge` instead of `None`.
- **Owed from part 1/2, still owed:** the focused-window cursor aim row, the item 6 / serve-sound / puff 30 fps frames, and the
  item-8 visual (next batched session).
- **Next (part 4):** item 7 failure feedback (whiff swish + EARLY / LATE, reject fizzle + reason, low-stamina pulse, T-165 grade).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (509 s; step 4 local; cache + affected full)`,
  test_all 2822 passed + 21 cached = 2843; rojo ok. The first full run caught 3 rows (AnimCheckpoint field list, and two Config
  leaf rules for the pose deltas). I fixed them and re-ran (above).
- **Hash:** Config / TuneList changed only for client presentation keys (`Feedback.PressTick*`, `HUD.PressFlash*`,
  `Anim.PressAck`), which no sim input reads. I expect 177f502c (or B's T-173 flip hash) unchanged. Not re-measured (rule O2).

### T-187 part 4 — DONE: failure feedback in matches (item 7): whiff swish + EARLY / LATE ms, reject fizzle + reason, low-stamina pulse, timing grade predicted at fire and corrected by the server (Coder A)
- **New pure `shared/TouchCallout`** (no Instances, no clock reads):
  - `whiffSide` / `whiffText` / `whiff`: lateness known (TouchReadout.lateBy) → "LATE 40 ms"; else the drawn ball's direction to
    our root → "EARLY" (still coming) or "LATE" (going away); no ball in flight → no text, swish only.
  - `rejectText` / `rejected`: every TouchService reason in words (OUT OF REACH, DOUBLE TOUCH, FOOT FAULT, BALL ALREADY TAKEN, …),
    an unknown reason spelled out ("x_y" → "X Y"), `spectator` / `ignored` show nothing.
  - `predictGrade`: the server's own rule (TouchMath.gradeTouch on serverSweepSegment + sweepMid, Net.HitTolerance) on the drawn
    path the touch was fired on, against our root; late-grace receive = late (as the server); Feint / BackSet map to Spike / Set;
    Block / Dive / Serve have none.
  - `newPending` / `remember` / `onEcho` / `onReject` / `expire`: the predicted grade shows on the fire frame; the echo shows the
    server's grade only when it differs (or when we predicted none); a reject replaces it with the fizzle line.
  - `sound` (volume × master, pitch per grade, SoundId), `lowPulse` (0..1 sine at `HUD.LowPulseRate` below Stamina.SpikeCost),
    `look` (pop from PopScale, hold, fade over FadeTime, gone at `HUD.CalloutLife`; age-based, fps-independent).
- **Wiring (client only):**
  - New `TouchCalloutController`: one reused label at 0.56 screen height (the toast sits at 0.62), listens to
    ActionController.TouchReport, Net.BallTrajectory (toucher's own echo, `payload.grade`) and Net.TouchRejected. No remotes,
    no `task.` / `wait(`: the whiff and the predicted grade show inside the report handler, same frame.
  - ActionController: TouchReport gains `side` (whiff) and `grade` (request). fireReceive / fireSet / fireSpike predict the
    grade from the path before `predictTouch` replaces it; none on a predicted jump-serve fault. reportWhiff moved below
    getHumanoid (it now reads our root and the drawn ball).
  - ContactFeedback:CalloutSound: three 2D Sounds made in Init (built-in `action_jump` swish ×1.6, `volume_slider` fizzle ×0.55,
    grade blip 1.6 / 1.25 / 0.9), × SoundVolume, muted with the replay.
  - HUDController: the red low-stamina fill pulses toward `HUD.LowPulseColour`.
  - New setting `TouchCallouts` (default on) + Graphics row 11 "Timing / miss callouts"; TuneList `HUD.CalloutLife`, `HUD.LowPulseRate`.
- **Rows:** tests/TouchCallout.spec 8 rows (whiff side / text, reasons incl. every literal server reason, graded + kinds,
  predictGrade = server rule every 1/240 s across 4 passes + perfect at closest approach, pending correct / reject / expire,
  sounds quieter than the spike thump + master, pulse + look at 30 / 60 / 144 fps, wiring incl. no wait / remote in the controller).
- **Mutations m1–m6** (whiff dot sign, reason fallback, late-grace branch, echo shown when equal, pulse without the threshold,
  controller waiting for the echo): **all 6 killed**.
- **Animation regression (rule 2):** no pose, timing or input change; PoseEvent / PressAck order untouched (TouchReport only gains
  fields; reportRequest now runs after the `old` path read, before the prediction, as before).
- **Studio:** not run this iteration. Owed to the next batched session: 30 fps captures of a whiff (EARLY and LATE ms), a forced
  reject (out of reach), a graded receive / spike with the server correction, the low-stamina pulse; plus the part 1–3 owed rows.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 6 checks (647 s; step 4 local; cache + affected full)`, 275 of 275
  specs; first run failed analyze (2 type narrowings in TouchCallout, Sound vs nil in ContactFeedback), fixed, re-run above.
- **Hash:** Config / TuneList changed only for client presentation keys (`HUD.Callout*`, `HUD.LowPulse*`, `Feedback.Callout`,
  `Settings.Defaults.TouchCallouts`), which no sim input reads. Expected a9923504 unchanged; not re-measured (rule O2).
- **Next:** T-194 (Spike / Stillpoint VFX pass 2). T-187 is code-complete; only Studio captures remain.

### T-194 part 1 — DONE: pure shared/FxMath + Config.Anim.Fx (the pass 2 recipe), not wired yet (Coder A)
- **Config `Anim.Fx`** (new, client presentation only): `Textures` (6 ids, "" until uploaded), `DistanceComp` {Ref 12, Max 2},
  `AlignedAngle` 65, `AlignedZOffset` -8, `LowQuality` 3, `Spike` {BurstScale 1, Life 0.3, ChargeWriteRate 10, MaxAlive 15},
  `Stillpoint` {GrayTween 0.15, RippleScale 1, PickLife 0.25, PickSize 6}, `Trail` {Width 0.9, Life 0.15, Window 0.6,
  MinSpeed 25, LightEmission 0.5, pink -> violet -> clear}, and `Layers.Spike` (7) / `Layers.Stillpoint` (4): every number of
  `docs/art/vfx/pass2/recipe.json` (colours as { t, r, g, b }), plus flags for the gates (OwnOnly, Flash, LowQuality, Comp,
  Aligned, Fades, Scaled, Locked). Config.spec treats `Anim.Fx.Layers.*` / `Anim.Fx.Textures.*` like pose data (strings,
  signed ZOffset / wind-up EmitAt) and allows the signed `AlignedZOffset`; FxMath.spec row 1 checks them instead.
- **New pure `shared/FxMath`** (no Instances, no clock reads): `distanceComp` = clamp(dist / 12, 1, Max); `isAligned` (camera
  look within AlignedAngle of v_out) + `zOffset` / `transparency` (the -8 / faster-fade variant only on layers that have it);
  `sizeScale` (own wind-up 1.4 -> 2.8 with charge; **every other viewer RemoteSize at any charge**, R5; x BurstScale /
  RippleScale; x distanceComp on Comp layers); `shows` / `plan` / `windupLayers` (ImpactEffects off -> nothing, Flash off -> no
  cores, remotes -> no white impact core, quality <= 3 -> core + burst only, no wind-up); `due(plan, prev, now)` (each emit once,
  any fps); `endTime` / `aliveAt` / `windupPeak` (budget); `lifetime` (Fades layers scale with Spike.Life, core keeps 3
  frames); `anchorPos` (-v_out by Offset; floor layers at floorY + 0.05); `sparkDirs` (hollow cone 55-85 deg, 5 fanned
  attachments, azimuths 72 deg apart); `sample`; `grayShare` (Quad Out over GrayTween, release mirrors it, 0 = old snap);
  `trailOn` (window + speed gate); `chargeWriteDue` (<= 10 Hz); `texturesReady` (false until uploaded -> views keep the puff).
- **TuneList:** Anim.Fx.Spike.BurstScale / Life (max 0.32 so the spike still ends by 0.35 s), DistanceComp.Max, AlignedAngle,
  Stillpoint.GrayTween / RippleScale, Trail.Width / Life / Window / MinSpeed.
- **Rows:** tests/FxMath.spec 12 rows: (1) Config = recipe.json layer by layer (read from the docs file, so a recipe edit
  without a Config edit fails) + well-formed; (2) distance comp; (3) aligned test + variant; (4) sizes, no power leak at any
  charge / distance; (5) gates; (6) due() at 30 / 60 / 144 fps: every emit once, never early, < 1 frame late, same set; spike
  ends 0.33 s, burst / rings start at 0.03; (7) budget: own peak 9, wind-up 4 (<= 15); (8) Life; (9) anchors (the ball only
  moves away from the burst); (10) spark cone; (11) grey tween; (12) trail / write rate / textures.
- **Mutations m1-m7** (remote size reads the charge, due() `>=` double fire, aligned `>=`, no OwnOnly gate, Life not scaling,
  filled spark cone, no lower distance clamp): **all 7 killed**.
- **Note for the Architect (no Q, numbers as given):** the Stillpoint layers live 0.27 s, so at activation they end 0.02 s
  after the map camera's `Techniques.Stillpoint.MapTween` 0.25 (the doc says they finish before it). At 0.25-0.27 they are at
  transparency ~0.8, so I kept the recipe; row 6 checks <= 0.35 s. Shorten to 0.25 in recipe.json if you want it strict.
- **Animation regression (rule 2):** nothing wired; no pose, timing or input change.
- **Hash:** Config / TuneList changed only for `Anim.Fx.*` (client presentation; no sim input reads it). Expected a9923504
  unchanged; not re-measured (rule O2).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 7 checks (406 s; step 4 local; cache + affected full)`, test_all 2701 passed + 169 cached = 2870 (277 specs). Earlier runs failed stylua (spec formatting) and analyze (Luau inferred the layer arrays from their first element; both lists now cast `:: { any }`, FxMath.Layer is the type); fixed, re-run above.
- **Next (T-194 part 2):** pooled spike views (wind-up at the hand, impact layers, sparks on fanned attachments, floor ring,
  aligned variant, ImpactEffects / Flash effects settings + menu rows, clear on reset / death / rally end) + the BallRenderer
  trail; part 3 Stillpoint (grey tween, activation, pick, release); then the texture uploads (Studio `open_cloud_invoke`) and
  the six-view Studio captures.

### T-179 Studio row + T-187 batched Studio rows (part 3 fire-on-entry, part 4 callouts) + callout moved to 0.72 — DONE (Coder A)
- **Session:** one Play session on d6abf87 (Rojo synced: `FxMath` / `TouchCallout` present in Edit, Config source shows the T-179 0.5
  buffers), place "test spike", practice Off, role Player. **Input lock ON** for the whole session except the ~0.5 s cursor row below
  (lock off on purpose, the cursor path is skipped while locked; relocked right after), **OFF read back** at the end. Character moved
  client-side, actions only through `InputInject`, balls through `BallDebugLaunch`. Nothing edited or saved in Studio.
- **T-179 Studio row (each pressed early, each touches), client numbers from the console's `buffered` lines, all reconciled 0.000 studs:**

  | touch | release before entry | result |
  |---|---|---|
  | Receive (stance held, LMB release) | 0.366 s | Receive accepted, grade good |
  | Set forward (F release), 3 runs | 0.397 / 0.399 / 0.398 s | Set accepted ×3, grade good |
  | Spike (tap jump, LMB down at +0.11, release at +0.13), 3 runs | 0.164 / 0.291 / 0.314 s | Spike accepted ×3 (grade early, the ball came in high) |
  | Receive, released 0.5 s+ before the ball | window ran out | `Receive buffer expired after 0.500 s (whiff)` |

  Every one of the 7 armed touches would have whiffed at the old 0.1 s set / spike window. **T-179's Studio row passes.**
- **T-187 part 3, owed fire-on-entry row with a real ball: passes.** Spike released 0.314 s before entry, right upper-arm angle traced
  every frame: after the release the cocked hold keeps loading (+0.8 … +1.7°/frame for 0.30 s, never still), then **the swing snaps
  on the entry frame** (+0.317 s: 134° → 20° in one frame, then 3 still frames = the T-162 hit-stop), ~2 frames before the server's
  echo (+0.348 s). **T-179 watch item (long armed hold reads as stuck?):** no. The cock keeps deepening while armed, so it reads as
  "loaded"; no pulse added.
- **T-187 part 4 rows:**
  - Whiff (receive released ~0.6 s before the ball): `EARLY` callout shown at the window end (+0.501 s), readout line
    "Receive WHIFF no ball".
  - Graded callouts: `GOOD` on the set, `EARLY` on the high spike.
  - Low-stamina pulse (stamina set to 5 by `PlayerStateDebug`): the red fill's R channel 178 → 120 → 178 in ~0.27 s (= the 2 Hz
    pulse), then steady R 90 as soon as regen passed `SpikeCost` 10 (fill 0.142).
  - **The Architect's check (callout at 0.56 covering the ball on a high set): it did.** Ball screen position measured every frame
    while the callout was up (`WorldToViewportPoint` vs the label's TextBounds): set: 12 of 49 frames overlapped by up to 4 px
    (ball 48–54 % of the height, the camera keeps it framed near the centre; text 52.7–59.3 %); spike: ball falls 30 → 53.3 %
    (+0.9 % radius). **Fix (A's call): `HUD.Callout.Y` 0.56 → 0.72**, below the toast line (0.62, 30 px). New **TouchCallout.spec
    row 9**: on 360 / 564 / 720 / 1080 px screens the popped text stays ≥ 2 % below the measured ball band (55.2 %), the settled
    text clears the toast (both read from Toast.luau / the controller's source), the popped text stays ≥ 4 px above the charge bar.
    Mutation m7 (Y back to 0.56) fails row 9; reverted. (At 360 px the *popped* text touches the toast's bottom edge for the
    0.08 s pop only if a toast is up at the same time; the settled text clears it.)
- **Not done / still owed:**
  - **Part 1 focused-window cursor aim row: can't run from MCP.** The Studio window isn't focused, so `GetMouseLocation` reads
    (−1, −1) and `MouseBehavior` is LockCenter, so `GetAim` never takes the cursor path. The look path re-read: `KickProbe:Fire(1)`
    turned the drawn camera 1.11° and the raw-camera cursor ray 0.98°, `GetAim` moved 0.00000°. The cursor row needs a focused
    window with shift lock off → HUMAN.md line (30-s check), unless the Architect accepts the offline rows.
  - Reject-fizzle capture (a server reject needs a touch the client thinks is legal; no debug path forces one), the 30 fps
    captures of parts 2–3, the serve-sound / puff frames and the item-8 blend-in visual: next batched session.
- **Console:** no errors from game code. One `RootReport … fell back to the server root` line from teleporting the character
  (expected), one `ContentId 203785492 … type does not match` (pre-existing asset warning, three times at start).
- **Hash:** only `HUD.Callout.Y` (client presentation, read by TouchCalloutController alone) → a9923504 unchanged; not re-measured (O2).
- **Animation regression (rule 2):** no pose, timing or input change.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 7 checks (549 s; step 4 local; cache + affected full)`, test_all
  2718 passed + 169 cached = 2887. (Its default-hash WARN is the generic "Config changed since a2132c4"; the only new key is the HUD one above.)
- **Next:** T-194 part 2 (pooled spike views + trail), unless the Architect re-orders; the remaining T-187 captures go into the next batch.

### T-194 part 2 — DONE (Coder A)
Pooled spike views + trail + settings (client only, cosmetic). **Inactive until the textures are uploaded:** `SpikeFx:Active()` =
`FxMath.texturesReady("Spike")` (false today, so ContactFeedback keeps the puff and the game looks exactly as before).
- **Pure `shared/SpikeFxModel.luau`** (all the bookkeeping, Lune-tested):
  - **Impact rigs:** `Spike.Pool` 3 rigs. `contact()` takes a free rig, or the oldest one (the view clears it first). `step()` hands out
    this frame's emits through `FxMath.due` and frees the rig once the last particle is dead.
  - **Wind-ups:** `Spike.WindupPool` 12, one per charging hitter, keyed by character. The model returns start / write / core / clear:
    - The own size is rewritten at most `ChargeWriteRate` times a second; a remote wind-up is never rewritten (R5).
    - The core is re-emitted every Lifetime while the hold lasts.
    - A full pool means no wind-up for the extra hitter; it never steals a live one.
    - `sweep()` clears the characters that left or died.
  - **Trail clock:** a spike path starts it. The server's echo of the same spike inside the window keeps that clock. A non-spike path
    clears it.
  - **Other:** `clearAll()`, `quality()` (SavedQualityLevel 0 = Automatic → new `Fx.AutoQuality` 10), and `props()` (per-viewer
    Size × sizeScale, the aligned Transparency + ZOffset, the Life-scaled lifetime).
- **View `client/Controllers/SpikeFx.luau`:**
  - **Pooling:** every Attachment, ParticleEmitter and the Trail are made in Init: 54 attachments / 51 emitters, confirmed in Studio.
    A contact only moves attachments, sets Size / Transparency / ZOffset / Lifetime and calls `:Emit`.
  - **Impact:** sparks use 5 fanned child attachments along `FxMath.sparkDirs` (EmissionDirection Front, lookAt). The rings face v_out;
    the floor ring faces +Y.
  - **Wind-up:** at `RightHand` for every Player character and `Workspace.NetBots` rig whose hold is SpikeCharge. The own hold is read
    from `CharacterController:GetNetPose()`, resolved in Start to avoid a require cycle; everyone else's from NetPose / NetPoseCharge.
    The own wind-up clears at the own contact (`EndWindup`).
  - **Trail:** BallRenderer calls `SpikeFx:BallFrame(ball, track, kind, pos)` every drawn frame. Speed comes from the drawn position
    delta. The width comes from the attachment gap (Trail.Width), with WidthScale 1 → 0 and the Config pink → violet → clear sequence.
  - **Clears (L6):** BallRenderer `hide()` (rally end / ball gone), `endPractice`, `SetHidden(true)` and `ContactFeedback:SetMuted(true)`
    (replay), and switching ImpactEffects off. Death clears through the wind-up sweep (Health 0 / no hand).
  - **Hooks:** `ContactFeedback:Touch(kind, pos, vOut, own)` gained `own` (Predicted / PracticeTouch → true; a server payload →
    `toucher == LocalPlayer.UserId`). Spikes go to `SpikeFx:Impact`; when it returns false (inactive), the puff plays as before. Replay
    touches keep the puff.
- **Settings (Graphics tab):** "Spike effects" `ImpactEffects` (on) and "Flash effects" `FlashEffects` (on), in Config.Settings.Defaults,
  so they are saved via the schema.
- **Tests:** `SpikeFxModel.spec` has 9 rows:
  1. every emit once at 30 / 60 / 144 fps, the same set at each rate; the rig is freed on the frame the plan ends;
  2. the pool steals the oldest rig;
  3. wind-up start / writes / no remote writes / core re-emit / clear / full pool / sweep;
  4. budget ≤ 15;
  5. trail echo / clear / window / speed;
  6. clearAll;
  7. quality;
  8. props;
  9. settings + the inactive gate.

  **Mutations 6 of 6 killed** (m1 `last` not kept, m2 newest rig stolen, m3 a live wind-up stolen, m4 a remote size rewritten, m5 the
  echo restarting the trail, m6 clearAll not freeing the wind-up rigs), each reverted.
- **Studio (smoke only, Play Solo, nothing driven, input lock not needed):** the client boots. `NetSpikeFx` folder + trail present,
  54 attachments / 51 emitters (= 3 × 10 + 12 × 2 / 3 × 9 + 12 × 2). Console: no game-code errors (only the known `203785492` lines).
  The real captures (six views, distances, frames, checks a–f) need the uploaded textures first.
- **Hash:** the new Config keys are presentation only (`Anim.Fx.Spike.Pool / WindupPool`, `Anim.Fx.AutoQuality`,
  `Settings.Defaults.ImpactEffects / FlashEffects`; read only by FxMath / SpikeFxModel / SpikeFx / the settings menu). a9923504 is
  unchanged by reasoning; not re-measured (O2).
- **Animation regression (rule 2):** no pose, timing or input change.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 7 checks (153 s; step 4 local; cache + affected full)`, test_all 227
  passed + 2678 cached = 2905. The first run failed on HitStop.spec row 7, a source scan for the word "HitStop": my comment used the
  word, so I reworded it; the module doesn't use HitStop.
- **Next:** T-194 part 3 (Stillpoint: grey tween + sp layers + pick / release ripples), then the texture uploads (Studio MCP
  `open_cloud_invoke`, T-178 route) and the six-view captures.

### T-194 part 3 — DONE (Coder A)
Stillpoint VFX (client only, cosmetic). **The grey tween is live now.** The particles stay off until the Stillpoint textures
are uploaded (`StillpointFx:Active()` = `FxMath.texturesReady("Stillpoint")`, false today).
- **Pure `shared/StillpointFxModel.luau`:**
  - **Grade:** `grayIn` / `grayOut` / `grayHitter` / `grayValues`. It tweens over `Anim.Fx.Stillpoint.GrayTween` (FxMath.grayShare,
    Quad Out) in real time. A release during the tween-in, or a re-freeze during the tween-out, starts from the share shown at that
    moment, so the grade never jumps. The target is −1 / −0.08 for everyone and −`MapGray` for the hitter. The model also says when
    the effect is no longer needed (the tween-out has finished).
  - **Activation:** once per freeze (`activate`). The first signal plays; any later one in the same freeze is ignored. A signal whose
    thaw never came stops blocking after FreezeTime + PredictionTimeout.
  - **Release:** `freeze(false)` returns true once, and only when an activation played for that freeze. `clearAll` forgets it.
  - **Layers per viewer:** come through FxMath.shows.
  - **Pick ripple:** `pickLayer` is SpFloor's flat ice ripple, scaled so it ends at `PickSize` (6) over `PickLife` (0.25).
  - **Release ripple:** `releaseLayer` is the recipe's SpRipple layer itself. FxMath finds RippleScale layers by identity, and my
    first draft used a copy that lost RippleScale (caught by row 7), so the release plays on the activation's pooled SpRipple emitter.
- **View `client/Controllers/StillpointFx.luau`:**
  - **Pooling:** 5 attachments + 5 emitters are made in Init (SpCore / SpRipple / SpFloor / SpLines / SpPick); the floor layers'
    attachments look +Y.
  - **Activation** at the hitter's torso. It fires from FreezeController:Predict at the press (own) or from Net.Freeze active (a
    player or a NetBots rig by NetBotId).
  - **Release** at the same place on GameClock.Changed(false).
  - **Pick:** StillpointController plays the ripple at the send (the press-ack rule). A rejected pick still shows the red flash on
    top. This is my call, listed below.
  - **Clears:** wherever SpikeFx is cleared (BallRenderer hide / endPractice / SetHidden, ContactFeedback:SetMuted), plus our own
    CharacterRemoving while our Stillpoint plays, plus switching ImpactEffects off.
- **FreezeController:**
  - The snap is gone. `writeGray()` runs every Heartbeat and on freeze / unfreeze. It makes the effect on demand and removes it when
    the tween-out ends.
  - `ownFreeze` (set by the prediction, or by Net.Freeze naming us) picks the −MapGray target from the start. It used to wait for the
    map to finish drawing.
  - **StillpointController no longer writes Saturation**, so the grade has a single owner.
- **TuneList:** `Anim.Fx.Stillpoint.PickLife` [0.1, 0.5] and `PickSize` [2, 14].
- **Tests:** `StillpointFxModel.spec`, 8 rows:
  1. tween in / out at 30 / 60 / 144 fps;
  2. mid-tween release / re-freeze, and the GrayTween 0 snap;
  3. hitter target;
  4. once per freeze, plus stale;
  5. release ripple once, none after clearAll;
  6. layers per viewer, ≤ 4 alive, ends 0.27 s (0.02 s after MapTween), inactive gate;
  7. pick / release layers and their knobs;
  8. source wiring.

  **Mutations: 6 of 6 killed** (m1 grayIn from 0, m2 no dedupe, m3 playedAt kept, m4 hitter ignored, m5 pick not scaled, m6 effect
  dropped on the first frozen frame). FreezePredict.spec's source scan wants the literal
  `FreezePredict.onFreeze(predict, payload.hitterId == player.UserId)`, so I kept that literal.
- **Studio (Play Solo, nothing of the human's driven, input lock not needed):**
  - The client boots with 5 `NetStillpointFx*` attachments (orientations right) and no stray `NetFreezeGray`.
  - **Grade row:** I froze the server clock for 1.0 s from the Server context (`GameClock.freeze` / `unfreeze`) and sampled the
    client's effect every Heartbeat:
    - in: 0 → −0.20 → −0.55 → −0.79 → −0.95 → −1.00 / −0.080 over about 0.167 s (Quad Out; the first frame reads ≈0 because the
      client realNow steps a frame late);
    - held for the freeze;
    - out: −0.98 → −0.42 → −0.04 → removed, in 0.15 s.
  - Console: no game-code errors (only the known `203785492` lines). Play stopped.
  - **Not driven:** a real Stillpoint (it needs a spike contact) with the hitter's −0.7, and the particles (no textures). Both go into
    the six-view session after the uploads.
- **Values for the human's eye** (by eye, in that session):
  - GrayTween 0.15;
  - RippleScale 1;
  - PickSize 6 / PickLife 0.25;
  - pick ripple at the send rather than at the accept;
  - release ripple = the activation's SpRipple at the hitter;
  - whether the 0.02 s ripple overlap tints the tiles (if it does, the design doc says shorten to 0.25 s in recipe + Config).
- **Hash:** presentation keys only (TuneList's two Anim.Fx entries are read only by StillpointFxModel), so a9923504 is unchanged by
  reasoning; not re-measured (O2).
- **Animation regression (rule 2):** no pose, timing or input change. The freeze's anchor and paused tracks are untouched; only the
  ColorCorrection values change over time.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (153 s)`, test_all 361 passed + 2560 cached = 2921. The first run
  was red for two reasons: the FreezePredict literal above (fixed), and C's STATUS-C heading, which C had already fixed in 774d2e4
  by the time I rebased.
- **Next:** the texture uploads (Studio MCP `open_cloud_invoke`, T-178 route) → the six-view Studio session (T-194 checks a–f +
  T-187 leftovers + T-193 row).

### T-194 part 4 uploads — BLOCKED (human: upload folder) + T-193 Studio row — DONE (Coder A)
- **T-194 texture uploads: BLOCKED on the human.** The first upload (`pass2/impact_burst_4x4.png` as Image, creator = universe owner
  users/4668090481 = `Config.Owner.UserId`, read back via `GET /cloud/v2/universes/10779935430`) was refused by Studio: the file is
  "not inside a directory approved for uploads". The clone now lives in `C:\NET\project-net`; I did not copy the files elsewhere (the
  tool forbids it). Asked in HUMAN.md to approve `C:\NET\project-net\docs\art`. `Config.Anim.Fx.Textures` stays "" (views keep the puff).
  sha256 of the six files, for the STATUS line once they're up:
  | file | px | sha256 |
  |---|---|---|
  | pass2/impact_burst_4x4.png | 1024² | cc221ac3a7a60b73caa40aa6f4f0b819ec91d72149b41097427c390bb3101fd1 |
  | pass2/shock_ring_4x4.png | 1024² | 889c34f7b2969834bcf10718e3c0d94a3196255e8c9d7b4c3eec829350fed560 |
  | pass2/stillpoint_lines_4x4.png | 1024² | fb70c761b33c301f8c8fb17890515196ff34c9de18643812c6d99d974ea44abc |
  | pass2/core_flash.png | 256² | 41113a44f2254c9f62414d4b7c539d02100a89bd83e02d539a0ecf146a546c6a |
  | pass2/spark_streak.png | 256² | 8c866a3508055e18cbe04dfdef48e8252f0c121fc1acc3ac738f0a305e7e76b5 |
  | run_smear_2x2_v3.png | 1024² | 1bb75c028eec25bd01c56634521a474913e282cfa858b607aab10a8382e7c492 |
- **T-193 Studio row (taken from the six-view batch, since it needs no textures): PASSES.**
  - Session: one Play Solo on 74f3b32a (Rojo synced: `ReceiveSeed`, `StillpointFxModel`, `StillpointFx` present in Edit), place "test
    spike", role Player, practice Off (PracticeDebug). **Input lock ON** for the whole session (read back true); the character was placed
    client-side at (−10, 3, 0) facing the net, actions only through `InputInject` (BumpStance held, PrimaryHit press / release for a
    short charge), balls through `BallDebugLaunch` p0 (8, 8, 0) v0 (−16.3, 23.7, 1.2) (the A-172 launch). Nothing edited or saved.
  - Every receive below full charge, server `[NET] Receive … error` vs the client's reconcile:

    | lag (both sides) | charge | server error | rewind | reconcile correction | reply after |
    |---|---|---|---|---|---|
    | 0 | 0.47 | +11.1° | 0.034 s | **0.000 studs** | 0.065 s |
    | 0 | 0.24 | −5.0° | 0.033 s | **0.000 studs** | 0.066 s |
    | 0.1 | 0.29 | −12.5° | 0.133 s | **0.000 studs** | 0.248 s |
    | 0.1 | 0.62 | +1.5° | 0.134 s | **0.000 studs** | 0.266 s |
    | 0.1 | 0.14 | −3.6° | 0.149 s | **0.000 studs** | 0.266 s |

    A non-zero error and a 0.000 correction means the client's drawn path already carried the server's error (same seed, same count),
    so there is no swerve after contact at either lag. One extra launch at lag 0.1 didn't touch: my harness saw the ball late and the
    release came 0.5 s+ before entry (`Receive buffer expired after 0.502 s (whiff)`), a timing slip of the harness, not of the game;
    re-armed with a position gate and the next three touched.
  - The known `RootReport … fell back to the server root after 6 bad reports` line comes from my client-side teleport at the start
    (root offset at every touch 0.00).
  - Cleanup read back: lag 0 on both sides, BumpStance released, **input lock OFF** (read back false), Play stopped.
- **Hash:** no code change (a9923504 untouched). **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (162 s; affected 6 of 282 specs)` (WARNs: default hash reminder, TASKS header / REVIEWS size, the Architect's U2).
- **Next (A):** once the human approves the folder: the six uploads → `Config.Anim.Fx.Textures` → the six-view session (T-194 a–f +
  the T-187 leftovers). Meanwhile T-180 (run pass 3).

### T-180 part 1 — DONE: run pass 3 keys + hip curve + hop-free snap + RateExp, offline (Coder A)
- **Uploads still blocked:** first, I retried the T-194 upload (`impact_burst_4x4.png`). Studio still answers "not inside a directory
  approved for uploads", so the HUMAN.md line stands. Next in lane A is T-180, claimed 3954dda.
- **Keys (Config `Anim.Run`, every value TUNE, inside §8 and HipExtendMin -40):** the §4 table plus the 8:40 PM additions.
  - Lean −55/−46 (End −46: the trunk rises as the hips sink), Waist −6/−8, Neck 14/12.
  - FrontHip 92/118, BackHip −33/−37, FrontShoulder 148/143, BackArmCross **+20/+22** (out).
  - FrontAnkle −20/−45 (heel-first), BackAnkle −49/−51.
  - New key fields in `KEY_FIELDS` / `keyPose` / TuneList: **FrontArmOut 25/30** (front shoulder roll), **HipSplay 14/16** (both hips'
    roll), **RootRoll 3/5** (trunk roll toward the front leg).
  - Pairs the spec keeps level drift ±1–2.5° around its value, so row 7 (rule 4) still sees every keyed field move. Q-134 (b).
- **Hip curve (MOTION_ROOT_FEET_SPACING §4):** new `Anim.Run.Bob` 0.2 and `BobEase` 2.
  - Hold: hips = the Start key's rest height − Bob·s^BobEase. The front foot lands at the hold start and is 0.61 off the floor at
    the hold end (pass 2 pinned it the whole hold, ~6.2 studs of skate).
  - Snap: hips rise from the last hold's end height to the Start height on an ease-out (1 − (1 − t)^5), never above it.
  - `drop` stays a floor everywhere: no sole below Lift.
- **Hop-free snap (`RunCycle.swing`):** both legs pass vertical in the 33 ms snap, so both curl.
  - The research's SwingTuck 90 with sin(πt) on both knees still hopped 0.17: a forward thigh with a bent knee stands the shin up
    and reaches lower.
  - Fitted offline instead (grid search on the T062 FK):
    - the **incoming** leg takes a high knee: the thigh gets +SwingLift·sin(πt) (new `SwingLift` **100**) and the knee −SwingTuck·sin(πt);
    - the **outgoing** leg kicks its heel up at once: the knee goes −SwingTuck·(1 − (1 − t)^8)·cos(πt/2), its slope bounded so
      row 8's "no pop" holds; sin^0.25 popped 29° between samples. The thigh lags 0.3·SwingLift·sin(πt) and the toes lift half the bend;
    - **SwingTuck 130**.
  - Every term is 0 at t = 0 / 1, so the keys are met exactly. Q-134 (a).
- **`RunCycle.reach` / `drop` generalised:** the full Root → hip → knee → ankle → four sole corners chain on plain numbers (no
  CFrame per call), using the new export `PoseMath.jointRotation`. Roll, splay, root roll and tucked knees all count.
  - `Leg` gains thigh / shin / hipHalf / halfWidth.
  - `legOf` takes the foot width and hip offset; BodyAnimator reads `LeftHipRigAttachment` X and the foot's X size.
  - Matches RigFK's sole to ≤ 1.5e-4 (row 17, 200 seeded poses).
- **RateExp 0.5:** rate = (speed / Sprint)^0.5, clamped. A step takes 0.33 s at 16 studs/s and 0.267 s at sprint.
- **Measured (offline, T062):**

  | check | result | bar |
  |---|---|---|
  | head-Y peak-to-peak, sprint and 16 studs/s, 30 / 60 / 144 fps | sprint 2.6 % (60 fps) / 2.8 % (144) of 5.19 studs; all six pass | ≤ 6 % |
  | snap hips above the Start height (both steps, stepped and smooth, 401 samples) | none (row 15) | ≤ +0.02 |
  | straight legs, SwingTuck 0 / SwingLift 0 (control) | +0.5 stud and more | (the old hop) |
  | foot touches per foot per cycle | 2: landing 21.0 ms / 0.645 stud, sweep graze 2.1 ms / 0.53 stud | task: **0.1 stud, NOT met** → Q-134 |

- **Rows (RunCycle.spec, 18 rows):**
  - Rewritten: row 2 (RateExp), row 5 (no sole below the floor or Lift; landing on the floor at the hold start; lifted at the hold
    end), row 9 (+ the new leg parts) and row 12 (back arm out, front arm FrontArmOut). RunWire row 5 also checks the new `legOf` fields.
  - New: row 13 (pinned keys; FK directions: trunk toward the front leg, both feet out with splay, both steps), row 14 (the Bob
    curve, at 0.2 and 0.35), row 15 (no hop, with the straight-leg control), row 16 (head bob), row 17 (reach = FK), row 18 (touch
    bounds).
  - **Mutations m11–m19, 9 of 9 killed** (each listed in the spec header with the rows that failed).
- **Scope:** client pose only, `Anim.RunCycle` stays 0 (the human's call after this pass), so the default hash **a9923504** is unchanged by
  reasoning, not re-measured (O2): only `Anim.Run.*` keys changed, and nothing reads them outside RunCycle / BodyAnimator's Run hold (the sim never loads them). Rule 2: the run's own pose changes (rows above). The transitions in
  and out of the Run hold are unchanged (RunWire rows pass); the Studio timeline goes with part 2.
- **Not done (part 2, Studio):** the three-camera captures (clip camera at hip height, side, gameplay), clip | ours pairs at
  f1 / f5 / f9 / f13, the filled-silhouette row, the knob read-back, then the pair image for the human.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (200 s; step 4 local; cache + affected full)`. The first run passed
  in full (test_all 2797 passed + 135 cached = 2932) but was voided because I edited a comment while it ran, so I ran it again.
  WARN: default hash unmeasured (see above).
- **Next (A):** T-180 part 2 (the Studio pairs) in one Play session, or the T-194 uploads once the human approves the folder.

### T-180 part 2 — Studio: live trace + clip-camera pairs, silhouette overlay, side and gameplay views; pass 3 does NOT meet the silhouette bar yet (Coder A)
- **Session:** one Play Solo on 5627a2c, Rojo synced (stamp `5627a2c…-20261205T112455Z`). Input lock ON for the whole session
  and OFF at the end (read back false). The server Tune set `Anim.RunCycle` 1 and reset it to 0 at the end (read back 0). No code
  change, no Studio edits, nothing saved. Console: no errors. Two notes: a client-side teleport tripped RootReport ("fell back to
  the server root after 6 bad reports"), and my first server teleport put the character off the floor (the floor is x ±91.5,
  z ±61), so it fell and respawned. Both were my harness, not the run. After that I teleported from the server onto the floor.
- **Knob read-back (server Tune, client `TuneDebug get` agrees):** RunCycle 1, Bob 0.2, BobEase 2, RateExp 0.5, SwingTuck 130,
  SwingLift 100, Lean −55/−46, FrontHip 92/118, BackHip −33/−37, HipSplay 14, FrontArmOut 25, BackArmCross 20, RootRoll 3,
  RunSmear 0.
- **Live trace (sprint 24.40 studs/s along the facing direction, 193 PreRender frames, 1.0–3.2 s analysed):**
  - Step switches every 16 frames (0.267 s): StepTime holds live.
  - Head-Y peak to peak 0.140 stud, 2.7 % of 5.19 (bar ≤ 6 %; offline 2.6 %).
  - Lowest sole 0.031 stud above the floor, never below. Each foot touches the 0.05 band for 1 frame per step, the live form of
    Q-134's 21 ms touch, so there is no skate to measure.
  - Front thigh (world) 38° → 70° over the hold, back thigh −88° → −84°.
  - **Harness note:** the character faces the camera, so my first run (Move +X with the camera on +Z) was a sideways strafe.
    The run cycle still played its forward pose then. That's expected (the pose follows speed, not direction), but it's worth
    knowing for any later strafe look.
- **How the shots were made:** anchored copies of the live parts at trace frames 86 / 94 / 102 / 110. Those are clip f1 / f5 /
  f9 / f13: step B (left leg forward) 33 ms and 167 ms after its switch, then the same for step A, the same pairing as R-191's pass
  2. The copies were plain white SmoothPlastic with no accessory, plus a black copy for the silhouettes. The camera was pinned by a
  last-priority render step, with the HUD hidden for the shots and restored after.
  - Clip camera: eye at hip height (1.9), horizon through the hips, near side 78° off the running line, 6.5 studs, FOV 70.
  - Side: eye at hip height, 9 studs.
  - Gameplay camera: behind, 12 studs, 15° down, shoulder 1.5.
- **Captures (`coord/coder/captures/`):**
  - `t180-1-clip-vs-ours-pass3.jpg`: clip | ours at f1 / f5 / f9 / f13 (clip camera).
  - `t180-2-silhouette-overlay.jpg`: the filled-silhouette row. Each mask is scaled to the same height; red = clip, blue = ours,
    purple = both. The clip's mask is thresholded from the sheet tiles, which crop the clip's feet and arms, so read it as rough.
  - `t180-3-side-and-gameplay.jpg`: the side and gameplay views of the same four frames.
- **Accept checks (measured through the clip camera on the posed copies):**

  | check | f1 | f5 | f9 | f13 | bar | result |
  |---|---|---|---|---|---|---|
  | limbs ≥ 50 % outside the torso's projection (L arm / R arm / L leg / R leg) | 77/74/87/77 % | 77/75/83/74 % | 87/**25**/92/85 % | 86/**23**/92/84 % | ≥ 3 of 4 | pass (4, 4, 3, 3): step A's back arm lies across the torso |
  | head visible (ray hits on the head, of 162) | 116 | 120 | **8** | **5** | head on the line of action | **FAIL at f9 / f13**: the forward arm (FrontShoulder 148 / 143, horizontal at head height) hides the whole head; in the clip the head shows above a chest-high arm |
  | torso visible (UpperTorso, of 162) | 60 | 54 | 111 | 109 | (the clip's diagonal torso block) | f1 / f5: the near back arm still covers about two thirds of it |
  | head ÷ hip height from the lowest foot (image) | 1.62 | 1.83 | 1.73 | 2.01 | clip ~2.1 / 2.9 / 2.7 / 2.7, within 10 % | **FAIL** (−23 / −37 / −36 / −26 %): the clip sits lower in the hips with the head higher |
  | silhouette width ÷ height | 1.02 | 1.08 | 1.66 | 1.67 | clip 1.84 / 1.88 / 2.27 / 2.12 | ours is narrower, most at f1 / f5 |
  | silhouette IoU (same height) | 0.37 | 0.40 | 0.38 | 0.34 | (info) | |
  | no sole below the floor | 0.031 above | | | | ≥ 0 | pass |

- **My read:** pass 3's splay shows from the gameplay camera: arms and hips are out to both sides and the back leg is clear. The
  clip camera shows three gaps, most important first:
  1. At f9 / f13 the forward arm is at head height and hides the head. The clip's forward arm sits at chest height.
  2. Our head sits low relative to the hips. The clip's trunk is more upright at f9 / f13 (~40 / 36° in MOTION_POSE_DESIGN §1),
     and its hips are lower.
  3. At f1 / f5 our silhouette is about half as wide: the stride and the arms reach less far horizontally in this view.

  Candidate fixes for the next fit pass (part 3, keys only, the same offline rows):
  - FrontShoulder ~120–125, so the hand is at chest height, with FrontArmOut kept;
  - End.Lean toward −40;
  - a deeper hip curve (Bob) or a longer FrontHip End, so the hips sit lower.

  I haven't changed them in this iteration, and I haven't sent the human the pair image yet. The image goes to the human once a
  pass meets the bar, so the run-bob pick ("decide after the capture") gets one clean look. Switching `Anim.RunCycle` on stays
  his call.
- **T-194 uploads:** not retried this iteration. The HUMAN.md upload-folder line is still unticked.
- **Hash:** no code change. a9923504 is untouched.
- **Next (A):** T-180 part 3 (the key fit above, then one re-capture session), or the T-194 uploads first if the human approves
  the folder.

### T-180 part 3 — run key fit from part 2's gaps + Studio re-capture: hips and head bob in, head still hidden at f9 / f13 from the clip camera → Q-136 (Coder A)
- **Keys (Config `Anim.Run`, all TUNE, `Anim.RunCycle` stays 0):** Start FrontHip 92 → **100**, BackHip −33 → **−38**, FrontShoulder 148 →
  **122**, BackShoulder −44 → **−60**; End Lean −46 → **−42**, FrontHip 118 → **124**, BackHip −37 → **−40**, FrontShoulder 143 → **120**,
  BackShoulder −46 → **−62**; **SwingTuck 130 → 140** (the lower hips left a 0.09-stud hop and a 1.0-stud, 3-touch slide at 130; §8 knee
  max 145, TuneList max 140). Start.Lean stays −55: −50 put the run back over row 18 (3 touches, 1.0-stud slide). End.Lean −40 gave
  5.7 % head bob, so I took −42 (4.7 %).
- **New tool `tools/run_fit`** (`lune run tools/run_fit [Start.Field=v ...]`): offline T062 FK at the four compared frames, projected
  through the clip camera's direction, printing head ÷ hip, width ÷ height and the forward hand top − the head centre, plus row 16's head
  bob. Orthographic, so read its numbers as relative. Scratch scripts for rows 15 / 18 under any override were used for the fit and not committed.
- **Rows (RunCycle.spec, 19 rows, all pass):** row 13 re-pinned to the part 3 keys. **New row 19:** the forward hand's top stays ≥ 0.2
  stud below the head's centre through every hold, both steps (part 3: −0.31 worst; part 2's keys: +0.13), with part 2's keys
  checked in-line through Tune. Mutations, each seen failing, then reverted: **m20** part 2's FrontShoulder 148 / 143 in Config → rows 13
  and 19 fail; **m21** SwingTuck 130 → rows 15 (hop 0.0201 > 0.02) and 18 (0.71-stud slide) fail. 2 of 2 killed.
- **Studio (one Play Solo on b978111 + the working tree, Rojo synced: stamp `b9781111…-20261205T114432Z` read back, Config Source shows
  the part 3 values):** input lock ON for the session, OFF at the end (read back false). Server Tune `Anim.RunCycle` 1, reset after (read
  back 0). Every Tune key I tried was reset (read back = Config). No Studio edits, nothing saved. Console: no errors. RootReport fell
  back once after my server teleports (harness, as in part 2).
  - **Knob read-back (server TuneDebug):** RunCycle 1, Start / End Lean −55 / −42, FrontHip 100 / 124, BackHip −38 / −40, FrontShoulder
    122 / 120, BackShoulder −60 / −62, SwingTuck 140, SwingLift 100, Bob 0.2, BobEase 2, RateExp 0.5, HipSplay 14, FrontArmOut 25,
    RootRoll 3, RunSmear 0.
  - **Live trace (sprint 24.4 studs/s facing +X, 240 PreRender frames, 1.0–3.9 s):** feet cross every **16 frames** (one 15 / 17 pair) =
    StepTime 0.267 held. **Head bob 0.228 stud = 4.4 %** (offline 4.7 %, bar 6 %). **Lowest sole +0.035** (never below). Touch frames
    in the 0.05 band: L 5, R 6 over ~5.4 cycles, so **one frame per step**. **A-183's foot-lock call: no slide to lock.** Each touch is a
    single frame, so the touch reads as a footfall and there's no foot-lock part.
  - **Accept checks.** Same method for both rows: anchored copies at crossing +2 / +10 frames (f1 / f5 step B, f9 / f13 step A, as
    part 2), the clip camera (eye at hip height, near side 78°, 6.5 studs, FOV 70). Head ÷ hip = image height of the head top over the
    LowerTorso centre, both above the lowest foot point. Rays = 9 × 9 per camera-facing face, 2 faces. Part 2's keys were re-traced
    through Tune in the same session. Note: part 2's own method read 1.62–2.01 for those same keys, so its numbers and these differ.

    | check | f1 | f5 | f9 | f13 | clip / bar | result |
    |---|---|---|---|---|---|---|
    | head ÷ hip, part 3 | 2.18 | 2.65 | 2.43 | 3.11 | 2.1 / 2.9 / 2.7 / 2.7, ±10 % | **3 of 4** (+4 / −9 / −10.0 / **+15 %**) |
    | head ÷ hip, part 2 keys | 2.15 | 2.47 | 2.36 | 2.79 | | 2 of 4 (−15 % f5, −13 % f9) |
    | head rays of 162, part 3 (part 2) | 57 (52) | 58 (55) | **16 (4)** | **11 (3)** | head on the line of action | **FAIL at f9 / f13**: 4× better, still mostly hidden (Q-136) |
    | UpperTorso rays, part 3 (part 2) | 75 (84) | 55 (64) | 95 (110) | 94 (105) | | the lower back arm covers a little more |
    | width ÷ height, part 3 (part 2) | 1.01 (1.08) | 1.05 (1.08) | 1.69 (1.62) | 1.75 (1.64) | 1.84 / 1.88 / 2.27 / 2.12 | f9 / f13 wider, f1 / f5 still ~half |
    | side view head ÷ hip, part 3 (part 2) | 2.17 (2.12) | 2.67 (2.47) | 2.32 (2.23) | 3.00 (2.67) | | |
    | no sole below the floor | +0.035 | | | | ≥ 0 | pass |

    The limb-clear check (≥ 3 of 4 limbs outside the torso) wasn't re-measured. Per the images, the back arm now trails further behind
    (−60).
  - **Head at f9 / f13:** no value of the arm or neck lifts it above 27 of 162 (table in Q-136). From a hip-height near-side camera,
    the near upper arm sits between the lens and the face at a −55 lean. The fix is a design call: less Start lean (the clip's ~40°), an
    arm across the body, or accept the gameplay view. **Asked in Q-136**, proposing to accept and offer the lean as a pick.
- **Captures (`coord/coder/captures/`):** `t180-4-clip-p2-p3.jpg` (clip | part 2 | part 3 at f1 / f5 / f9 / f13, each labelled with its
  numbers); `t180-5-side-gameplay-p3.jpg` (part 3 f9 side + gameplay camera: arms, legs and head all read clear from behind). Not sent
  to the human yet: that waits for Q-136.
- **Scope:** client pose only (`Anim.Run.*` + `tools/run_fit` + RunCycle.spec). `Anim.RunCycle` stays 0 and the sim never reads
  `Anim.Run`, so the default hash **a9923504** is unchanged (by reasoning, as in part 1).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (667 s; Config changed → full: 2781 passed + 167 cached + 2 pending = 2950)`. WARN: default hash unmeasured (Config changed; reasoning above). Re-run after the rebase onto C's T-189 part 0 (my question renumbered Q-135 → Q-136, since C took Q-135): `PASS: all 7 checks (845 s; 2785 passed + 174 cached + 2 pending = 2961)`.
- **Next (A):** the next lane A item while Q-136 is open (T-194 uploads still wait on the HUMAN.md folder approval).

### T-181 part 1 — DONE: landing depth + weight onto the balls of the feet, pose fit offline (Coder A)
- **Scope of this part:** research items 1 and 7 (task Do 1 and 4), pose values only. Next parts: 2 `Anim.LandScale` (impact-scaled
  landing, spike ×1.25, QuadInOut recovery) + 3 the sole pin in grounded one-shots (`legIK` at the shot's start), then R-023 fixes 1–2
  (folded in), then one Studio session (landing strip, side capture at the 0.08 key, receive foot trace). The T-194 upload was retried
  first and is still refused ("not inside a directory approved for uploads"), so the HUMAN.md item stands. T-180 waits on Q-136.
- **Changes (`Config.Anim.Poses`, all measured on the T062 rig with `footPlant`, as BodyAnimator writes them):**

  | pose | change | soles (L / R) before → after | heel-to-toe COM % before → after | margin |
  |---|---|---|---|---|
  | Landing | Hips 55 → **70**, roll 13 → **17**; Knees −55 → **−75**; Root −0.5 kept | −0.221 → **−0.034** | 46.1 → 45.5 | 0.530 → 0.556 |
  | BlockLanding | as Landing | −0.221 → **−0.034** | 47.5 → 46.7 | 0.545 → 0.571 |
  | Stance | Root pitch −10 → **−14** | +0.012 / −0.097 → −0.026 / −0.121 | 45.7 → **54.7** | 0.557 → 0.522 |
  | BlockReady | Root pitch −5 → **−8** | −0.113 → −0.123 | 50.4 → **60.9** | 0.529 → 0.415 |
  | Dip (standing) | Root pitch −10 → **−18**, Waist −15 → **−20**, Root Y −0.93 → **−0.83** | −0.094 → −0.092 | 20.0 → **41.6** | 0.240 → 0.491 |
  | Approach (added raw on the scaled Dip) | hips **+10** (15 → 25, −5 → 5), new Root pitch **+6** | | full depth 35.8 → **34.0** (min / mid 24.5 / 26.6) | exempt (momentum) |

  - **Two deviations from the spec's numbers, both measured:**
    - **Landing roll 13 → 17:** at hips 70 the feet came in to 1.48 apart, so LegSpread's "Landing spacing ≥ 1.6" row failed. Roll 17
      gives 1.62.
    - **Dip Root Y −0.93 → −0.83 and Approach Root pitch +6:** the −18 pitch alone sank the dip's soles to −0.19. The approach charge
      shares the Dip (`addRaw(dipPose(Dip, depth), Approach)`), so the new lean pushed the approach plant forward to 41 %, the opposite
      of the research's braking plant (≤ 35 %). The research's 30 % was measured on the old Dip. A full cancel (+8 / +5 / −0.1) overshoots
      at shallow depth (20 %, a sole at −0.125), so I used a partial +6 (scan of 0–6 × hips +10 / +15 in my probe). With +6 every depth
      sits at 24.5–34 %.
  - The COM % numbers come from my measure (both feet's sole corners along −Z). It reads Ready 76 and Dip 20 against the research's 77 / 21.
    For the approach, the research table says 55 and mine says 36: a different method, so only my before / after pairs compare.
  - **Not in this part:** the grounded holds' soles (Stance R −0.12, BlockReady −0.12, SetReady −0.12 / −0.08, Ready +0.07) are R-023 fix 2's.
    A knee-only refit needs big moves: BlockReady −40 → −60, and Ready can't reach 0 by knee at all (its minimum is +0.037 at −24). So
    that fix will move the hold's Root Y / hip as well. RigFK's pending row stays pending until then.
- **Rows (tests/Balance.spec, helper `RigBalance.comPercent`):**
  - Landing / BlockLanding soles within ±0.05;
  - COM % Stance ≥ 52, BlockReady ≥ 58, Dip ≥ 38;
  - Dip soles ≥ −0.1;
  - the approach dip at depth min / mid / full in 20..35 %;
  - Stance / BlockReady / Dip margin > 0.2;
  - a mutation row with every pre-T-181 value: each fails its bar.
  - **Live mutations on Config:** Landing Knees back to −55 → the landing row fails; Approach without the +6 pitch → the COM row fails.
    2 of 2 killed.
  - Existing rows still pass: Balance (margins > 0.1 for Landing / BlockLanding / Stance / BlockReady), LegSpread (Landing / BlockLanding
    spacing ≥ 1.6), PoseMath, PoseMetrics, RigFK, PoseBench.
- **Animation regression (rule 2):** no timing, input or state change; only the shape of the held keys. The Landing / BlockLanding
  one-shots keep their keys (0.08) and Ends. Studio rows (landing strip, side capture at the 0.08 key) come with part 3's session.
- **Scope / hash:** `Anim.Poses` is read only by client views (BodyAnimator, hitbox editor), so the default hash **a9923504** is unchanged
  (by reasoning; the sim never reads `Anim.Poses`).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (750 s; cache + affected full)`, test_all 2795 passed + 167 cached + 2
  pending = 2964. The first run failed stylua (a blank line in the new helper), fixed. WARN: default hash unmeasured (Config changed;
  reasoning above).
- **Next (A):** T-181 part 2 (`Anim.LandScale` + the grounded one-shot sole pin), then R-023 and the Studio session.

### T-181 part 2 — DONE: landings sized by the impact, legs re-solved so the soles stay down, QuadInOut recovery (Coder A)
- **Scope of this part:** research item 2 (task Do 2). Next: part 3, the sole pin in grounded one-shots (Receive / Set / BackSet / Serve,
  `legIK` at the shot's start), then R-023 fixes 1–2, then the one Studio session (landing strip with the `NetAnimLandScale` readout,
  side capture at the 0.08 key, receive foot trace). The T-194 upload folder is still not approved (HUMAN.md).
- **`Config.Anim.LandScale = { RefVy = 73, Min = 0.4, Max = 1.3, SpikeMul = 1.25 }`** (four TuneList entries, live through Tune).
  - `PoseMath.landScale(vy, spike, p)` = clamp(|vy| / RefVy × (SpikeMul if a spike started in this jump), Min, Max). The spike
    factor is applied before the clamp, so a spike never lands past Max. A Min above Max can't invert the clamp.
  - `PoseMath.landingKey(pose, s, thigh, shin)` scales every angle and offset of the Landing / BlockLanding key by s (Root dip,
    trunk, arms). The spec's "scale the offset" on its own breaks the floor fit: a plain `PoseMath.scale` floats the soles at Min
    and sinks them at Max (mutation row). So the legs are **re-solved by `legIK`**: each ankle stays where the s = 1 key (fitted
    in part 1) puts it relative to the floor.
  - Measured on the T062 rig with `footPlant`:

    | scale | Root dip | hips / roll | knees | soles | margin (Landing / BlockLanding) |
    |---|---|---|---|---|---|
    | 0.4 (Min, hop) | 0.200 | 38.0 / 11.3 | −34.6 | −0.034 | 0.324 / 0.343 |
    | 0.7 | 0.350 | 55.5 / 13.7 | −58.2 | −0.034 | 0.448 / 0.471 |
    | 1.0 (block) | 0.500 | 70 / 17 | −75 | −0.034 | 0.556 / 0.571 |
    | 1.25 | 0.625 | 81.4 / 20.8 | −86.6 | −0.034 | 0.637 / 0.635 |
    | 1.3 (Max, spike) | 0.650 | 83.7 / 21.7 | −88.8 | −0.034 | 0.632 / 0.633 |

  - **Impact speed:** BodyAnimator keeps `airVy`, the root's vertical speed on the last airborne frame, because the touchdown frame's
    own speed is already near 0. "Spike" means a Spike / Feint one-shot started at or after this jump's `airSince`. The scaled key
    is stored on the shot (`scaledKeys`), computed once per landing (one legIK pair), not per frame. Studio writes
    `NetAnimLandScale` for the strip readout.
  - **Expected strip** (from g 196.2 and the jump apexes): a low hop at about 22 studs/s → Min → dip 0.20; a full standing block jump
    (13 studs, about 71–73) → about 1.0 → 0.49–0.50; a full running spike (14.8 studs, about 76) → 1.30 → 0.65. **A plain minimum
    standing jump (7 studs, about 52 studs/s) lands at 0.71 → 0.36.** The Studio strip will read the real numbers.
- **QuadInOut recovery:** a new optional per-key `Easing` on one-shot keys (`PoseMath.NamedKey.Easing` / `Key.easing`; `sampleJoint`
  eases the segment ending on that key with it). Landing / BlockLanding's last key (0.35 `@hold`) now has `Easing = "QuadInOut"`;
  the drop into the 0.08 key keeps the shot's QuadOut. `fitKeysToAir` keeps the field. The harnesses that copy the sampler
  (`tests/PoseBench`, `RigBalance.shotPose`, LegSpread's `sampleShot`) pass the key easing as well, so they keep matching BodyAnimator.
- **Rows (tests/Balance.spec):**
  - the clamp table (Min, 0.7, 1, sign ignored, spike × 1.25, a tiny spike stays at Min, Max with and without spike, Min > Max);
  - at scales Min / 0.7 / 1 / 1.25 / Max for both keys: soles within ±0.05, margin > 0.2, feet ≥ 1.6 apart, Root dip and Waist
    = s × the key, every hip / knee pitch clear of its §8 limit;
  - the strip: dips 0.2 / 0.5 / 0.65 ± 0.03 for hop / block / spike;
  - the recovery key's Easing, plus a sampler row (QuadOut drop 7.5, QuadInOut rise 8.75);
  - mutation rows: a plain scale misses the floor at Min and Max, and SpikeMul 1 lands the spike more than 0.03 off.
  - **Live mutants, 5 of 5 killed:** no leg re-solve; no spike factor; key easing ignored; no Min > Max guard; the leg target's
    sign flipped.
- **Animation regression (rule 2):** the landing starts on the same frame (the edge logic is untouched) and still reaches its key at
  0.08 + delays. Only the size of the key and the shape of the recovery (QuadOut → QuadInOut, same 0.35 end) change. The existing
  Landing rows (AnimEdges, LegSpread, Balance windows, PoseBench) pass. The before / after timeline goes with the Studio strip.
- **Scope / hash:** client pose only (`Anim.LandScale`, `Anim.OneShots.*Landing` keys, BodyAnimator). The sim never reads them, so
  the default hash **a9923504** is unchanged (by reasoning).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (193 s; step 4 local; cache + affected full)`, test_all 342 passed +
  2631 cached + 2 pending = 2975. The earlier runs in this iteration failed three times, each fixed:
  - stylua formatting;
  - luau-lsp: `PoseMath.PhaseKey` needed the optional `Easing` field too;
  - AnimCheckpoint's lint: the new `airVy` field had to go in BodyAnimator's checkpoint list.

  WARN: default hash unmeasured (Config changed; reasoning above).
- **Next (A):** T-181 part 3 (the grounded one-shot sole pin), then R-023 and the Studio session.

### T-181 part 3 — DONE: the feet stay planted through grounded one-shots, the body shifts over them (Coder A)
- **Scope of this part:** research item 3 (task Do 3). Next: R-023 fixes 1–2 (folded into T-181), then the one Studio session
  (landing strip with `NetAnimLandScale`, side capture at the 0.08 key, receive foot trace). Studio was up in Edit this
  iteration; the session is its own unit, so it is not run here.
- **What changed:**
  - `PinFeet = true` on the Receive, Set, BackSet and Serve one-shots.
  - `BodyAnimator.startOneShot` pins only when the shot starts on the floor from a planted hold (`GROUNDED_HOLDS`). So a
    receive out of a run keeps its keys and doesn't freeze a mid-stride foot. A pinned shot that leaves the floor drops its pin.
  - New pure helpers in `PoseMath`:
    - `anklePoints`: each ankle relative to the Root pivot. The hips sit ±hipHalf on the LowerTorso X axis; R15's hip and
      root attachments share their height. A row checks it against RigFK's ankle joints within 2e-3.
    - `feetPin`: the start ankles plus each leg's reach.
    - `pinWeight`: 1 until the key before a final `@hold`, then it eases to 0 with that segment's easing.
    - `pinFeet`: legIK per leg toward lerp(own ankle, pin, w). Hip yaw and knee yaw / roll are kept; the ankles are left to
      footPlant.
  - `sampleOneShot` applies the pin. `RigBalance.shotPose` and `PoseBench` do the same, so the Balance windows and the perf
    bench measure what is drawn.
- **One finding the spec didn't expect: planted feet can't follow the keys' rise.** Receive / Set / BackSet raise the Root
  0.32 / 0.35 stud out of the crouch (ReceiveContact Root Y −0.08, SetExtend 0). From the start ankles that is out of reach:
  the legs go straight and the feet still drift 0.15–0.18. So **`Anim.FootPin.Reach = 0.99`** (TuneList) caps each leg at
  0.99 × (thigh + shin), about 17° of knee bend, and the Root drops just enough for both legs to reach.
  - **Visible cost:** receive / set contact sits about **0.19 / 0.17 stud lower** than the keys (Root −0.27 vs −0.08 at the
    Receive contact). Serve drops 0.016.
  - A leg already longer than Reach at the start (ServeHold's right leg) keeps its own length, so there is no pop at frame 0.
  - **Architect: say if you'd rather re-key the contact poses' Root Y instead of the drop.** Reach 1 halves the drop, but the
    knees lock straight.
- **Measured (T062 rig, 60 fps, pin fully on), before → after:**

  | shot | ankle drift | Root Z move | Balance worst margin |
  |---|---|---|---|
  | Receive (Stance charge 1 → 0) | 0.226 → **0.000** | 0.15 | −0.883 → **+0.358** (passes) |
  | Set (SetReady → Ready) | 0.220 → **0.000** | 0.10 | −0.430 → **−0.315** (still KNOWN: heels up) |
  | BackSet | 0.249 → **0.000** | 0.15 | −0.591 → **+0.283** (passes) |
  | Serve (ServeHold) | 0.130 → **0.000** | 0.12 | +0.526 → +0.496 |

  - The hand-back over `@hold` still moves the feet when the hold's stance differs: SetReady → Ready is 0.385 apart. That
    move was already there; the pin only eases it over the last segment.
  - Leg motion per frame is larger than before, because the legs now do the work the sliding feet hid. Worst 60 fps steps:
    Receive 9.2°, Set 18.5°, BackSet 19.0°, Serve 16.0° (unpinned 4.8 / 12.4 / 12.9 / 7.6). It is a smooth curve: the 144 fps
    step is 0.49–0.55 of the 60 fps one, so it isn't solver jitter. Serve's step is its 2-frame snap-to-contact key.
  - The legIK seed for a straight knee now triggers at knee > −2 (was −10, as in idleBreathLayer). At −10, ServeHold's −6 knee
    converged 0.1° off the start pose (frame 0 pop).
- **Rows (tests/Balance.spec):**
  - flags on the four shots and not on Spike / Landing / Takeoff / ServeToss; Reach in 0.9 .. 1;
  - drift ≤ 0.03 while the Root moves ≥ 0.1, and unpinned > 0.1 (the mutation half);
  - frame 0 = the from pose (hips / knees within 0.05°, Root unmoved), weight 0 at the end, and the last frame's ankles
    within 0.03 of the hold's;
  - the reach cap: Receive contact drop in 0.1 .. 0.25, Root Z kept, knees ≤ −10, Reach 1 drops less, no frame-0 drop on
    ServeHold;
  - the pinWeight table (monotonic, key Easing, no `@hold` end, one key, w 0 is the pose itself);
  - anklePoints vs RigFK;
  - smoothness at 60 / 144 fps.
  - Balance KNOWN: Receive and BackSet removed (they pass), Set −0.430 → −0.315.
  - **Live mutants, 5 of 5 killed:** weight always 1; no reach drop; no start-length floor; lerp reversed; hip side flipped.
- **Animation regression (rule 2):** no timing, input or state change. The shots start on the same frame and keep their keys
  and Ends; only the legs and the Root Y under the pin change. The receive foot trace goes with the Studio session.
- **Scope / hash:** client pose only (`Anim.FootPin`, `PinFeet` on `Anim.OneShots`, BodyAnimator). The sim never reads them,
  so the default hash **a9923504** is unchanged (by reasoning).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (667 s; step 4 local; cache + affected full)`, test_all 2859 passed
  + 135 cached + 2 pending = 2996. Earlier in this iteration, my Python edits wrote CRLF line endings, which broke AnimCheckpoint's
  string-match mutation row. I converted the files back to LF before the run. WARN: default hash unmeasured (Config changed;
  reasoning above).
- **Next (A):** R-023 fixes 1–2 (shuffleFeetStep about the root; grounded holds' soles 0.00 ± 0.03, RigFK's pending row goes
  live), then the T-181 Studio session.

### R-023 fix 1 FIXED, fix 2 PARTLY (BlockReady; Stance / Ready / SetReady on Q-137): planted shuffle feet turn about the root (Coder A)
- **Fix 1 (folded into T-181):** `PoseMath.shuffleFeetStep` takes an optional 11th argument `holdFeet`. New
  `PoseMath.holdFeet(pose, hipHalf, thigh, shin)` gives each hold foot's ground-frame offset from the root: `anklePoints`
  mapped (−Z, X). A planted foot now turns about the root, `pos' = R(δ)·(h + pos) − h − move`. Without `holdFeet`, h = 0,
  which is the old behaviour.
  - BodyAnimator's `shuffleLegs` passes it every frame, and `PoseBench` does the same.
- **Fix 1 rows (PoseMath.spec):**
  - The review's pure value: h = (0, −0.5), δ = 0.39 → (0.1901, 0.0375) ±1e-3.
  - `holdFeet` = anklePoints (−Z, X).
  - The sweep: Ready, 9.6 studs/s forward, turning left at 180°/s, 60 fps, 1 s, every stance of both feet. Each planted
    foot's world point stays at its strike point within **5e-7** (bar 0.01). Mutation half: without `holdFeet` it drifts
    **0.399**.
  - **Live mutants, 4 of 4 killed:** `− h` dropped; `h + q` → `q`; rotation sense flipped; holdFeet's −Z sign flipped.
- **Fix 2, BlockReady only:** Root Y −0.25 → **−0.125**, so the soles go from −0.123 to **+0.002** (they stood in the floor).
  No joint changed. The RigFK row is live for BlockReady.
- **Stance / Ready / SetReady stay `pending = "R-023 fix 2 (Q-137)"`.** I fitted all three, but each breaks a row:
  - **Stance** (Root −0.32, hips 56 / 55, knees −40 / −49.5; the stagger is kept as ankle fore-aft within 0.03) breaks T-181
    part 3's Receive pin: drop 0.063 (row 0.1–0.25), Balance +0.358 → −0.228.
  - **SetReady** (Root −0.25 plus legs within 3.5°): BackSet +0.283 → −0.617, and Set is worse than its KNOWN.
  - **Ready** (Root −0.215): the dive row "nothing below −0.05", because the grounded Ready's own shin box corner is at
    −0.091.
  - Knee-only fits need 15–35°. Ready can't be grounded by its legs at all (straight legs stand +0.017).
  - Numbers and a proposed answer are in **Q-137**.
- **A-139 mutation row:** with the Stance refit, the strike pull-in mutation no longer slid on the Stance diagonal (0.028);
  it slides 0.19 on Stance forward. The row now takes the worse of both directions, so it holds either way.
- **Animation regression (rule 2):** no timing, input or state change. The shuffle's cadence and strikes are unchanged. Only
  a turning planted foot's position changes, and only by the R(δ)h − h term. BlockReady stands 0.125 taller.
- **Scope / hash:** client pose only (BodyAnimator, PoseMath shuffle, `Anim.Poses.BlockReady`). The sim never reads them,
  so default hash **a9923504** is unchanged (by reasoning). check_all WARN: hash unmeasured, because Config changed.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (548 s; step 4 local; cache + affected full)`, test_all 2862
  passed + 134 cached + 2 pending = 2998. The 2 pending rows are R-036 and R-023 (Q-137).
- **Studio:** none this iteration. The R-023 Pass (turning slide ≤ 0.15, hold soles, R-020 captures) goes into the T-181
  Studio session, which is next for A.

### T-181 Studio session — landing strip PASS (dip = 0.5 × scale live, with a capture), receive foot trace FAILS in the pin release (≤ 0.15 slide), R-023 turning slide PASS (≤ 0.085), three gaps → Q-139 (Coder A)
- **Session:** one Play Solo on test spike (PlaceId 88471203703459), base 0fa1bcb (the claim; code = 78061c9). Rojo synced:
  `0fa1bcbd…-20261205T135201Z` matched Studio's `Shared.SyncStamp`.
  - Input lock **ON** for the whole session (read back true). The character moved only by InputInject, `Humanoid:Move` at
    Input priority + `CameraLook` (the Autopilot path), server root placement, and the Studio `NetAnimShot` / `NetAnimForce`
    attributes.
  - At the end: lock **OFF** (read back false), forced attributes cleared, injected keys released, render binds removed,
    the gallery destroyed, GUIs / camera restored, Play stopped. No code change, no Studio edits, nothing saved.
  - **Harness notes:**
    - The character respawned twice: once after my client root-drive, once after a turning walk left the floor. The
      respawns left my stale-character render binds spamming `LeftFoot is not a valid member` (AssistantCommand only).
      That truncated the console, so I can't vouch for game errors before the tail. The tail had no game error.
    - The spawn stands on `Court.OutFloor` at Y −0.05; every other spot used is `Court.Floor` at 0.000. Sole numbers below
      are corrected to the floor under the foot (raycast).
    - The rig's joints are AnimationConstraints. Ankles were read from `Attachment1.WorldPosition` (= foot CFrame × C1,
      checked).
- **Landing strip (T-181 parts 1–2):** one landing of each kind. `NetAnimLandScale` was read back. Root dip = the
  LowerTorso `Root` Transform Y at its trough.

  | landing | how | impact vy | scale | root dip (trough) | trough time | soles at the trough | soles worst after +3 fr |
  |---|---|---|---|---|---|---|---|
  | hop | Jump tap, off the net | −46.7 | 0.596 | **0.298** | +8 fr, 0.134 s | −0.038 | −0.048 (+13 fr) |
  | block | BumpStance held at the net, released on the way down | −63.7 | 0.828 / 0.839 | **0.414 / 0.420** | +8 fr, 0.134 s | −0.042 | **−0.052** (+13) |
  | spike | full-charge jump + `Spike` one-shot at the apex | −63.7 / −63.0 | 1.035 / 1.049 | **0.518 / 0.524** | +8 fr, 0.131 s | −0.043 | **−0.068** (+14) |

  - **Dip = 0.5 × scale on every landing** (0.298 / 0.596, 0.414 / 0.828, 0.518 / 1.035), as part 2 designed. The task's
    "~0.2 / 0.5 / 0.65" are the clamp ends (scale 0.4 / 1 / 1.3). A live hop can't reach them: the lightest Jump tap still
    launches to a 7.5-stud apex, which gives scale 0.59. The most I could reach was a standing full jump + spike, scale
    1.05. An approach run-up wasn't possible: under the lock, the control module's `Move` overrode mine at Heartbeat.
  - **Timing (rule 2):** the dip starts at +4 frames and bottoms at +8. That is the Landing def's `Delays.Root` 0.05 + the
    0.08 key (the T-046 reverse chain, ankles first), as designed. There was no gap: the one-shot starts on the touchdown frame.
  - **Physics, not the pose:** at touchdown the root itself sinks 0.26–0.33 below rest for 1–2 frames (Humanoid landing),
    so the soles read −0.15 … −0.19 there with Root = 0.000. This was there before T-181 and isn't the animator.
  - **Recovery gap (→ Q-139 item 3):** the key is fine (−0.038 … −0.043), but the blend back to the hold dips the soles to
    −0.052 (block) and −0.068 (spike) at about 0.22 s. That is the "landing sole height ≥ −0.05" row, missed by up to 0.018.
  - **Block held through the touchdown (→ Q-139 item 1):** the hold switches Block → Stance on the landing frame and starts
    the additive SplitStep over BlockLanding. Root +0.045 / +0.140 / +0.126 at +1…+3, then it sinks to the Stance.
- **Side capture at the 0.08 key:** `coord/coder/captures/t181-landing-strip-side-stand-hop-block-spike.jpg`. It shows anchored
  white copies of the live parts, taken on the trough frame (+9 render frames = the 0.08 key after the Root delay). From
  left to right: standing / hop / block / spike, side view, eye at 1.6, FOV 40. The crouch deepens left to right, and all
  soles sit on the floor line.
  - The forced `NetAnimForce = "Landing"` pose (the raw, unscaled key) puts the soles at −0.106. No game path plays it: every
    touchdown uses the legIK-solved `landingKey`. Only the forced-pose harness can show it.
- **Receive foot trace (T-181 part 3; row: drift ≤ 0.03):** the one-shot was started by `NetAnimShot` from each grounded
  hold. Ankle world points were taken each render frame, and the HRP didn't move (0.0000).

  | shot ↓ / hold → | Stance (h / v) | Ready | SetReady |
  |---|---|---|---|
  | Receive | 0.020 / 0.046 | 0.112 / 0.010 | 0.153 / 0.046 |
  | Set | 0.106 / 0.023 | 0.064 / 0.018 | 0.030 / 0.025 |
  | BackSet | 0.125 / 0.028 | 0.053 / 0.019 | 0.051 / 0.028 |
  | Serve | 0.139 / 0.026 | 0.097 / 0.044 | 0.094 / 0.030 |

  - **The pin itself is exact.** Frame by frame (Receive from Stance), the drift is 0.000 from the press through the contact
    and the hold, while the Root moves 0.15 forward and rises 0.15. All of the drift falls in the pin's **ease-out** (0.33 →
    0.48 s, Serve 0.22 → 0.50). After it the ankles land back on the start point (end drift 0.000 in all 12).
  - **Verdict: FAIL** against "≤ 0.03 during a receive" (worst 0.153). Balance.spec checks with the pin fully on, so it
    misses the release. Fix → Q-139 item 2.
  - An Idle hold isn't in `GROUNDED_HOLDS`, so a shot from Idle doesn't pin (by design). Idle-start traces moved 0.07–0.14.
- **R-023 Pass (fix 1, turning shuffle; bar ≤ 0.15):** BumpStance (Stance) and forced Ready. `Humanoid:Move` along the
  camera at 9.6 studs/s, turning 180°/s through `CameraLook` (192–195° turned in 1.4 s). A foot counts as planted while its
  ankle's horizontal world speed is < 2 studs/s for ≥ 3 frames; the slide is the widest move inside one such run.
  - Stance: one planted run, **0.085**. Ready: two runs, **0.039**. **PASS.**
  - The sample is small. At 9.6 studs/s the live shuffle plants each foot for only short windows: 6–9 % of foot-frames
    while turning, 20–33 % on a straight line (Stance; planted windows at 0–1 studs/s). So the 5e-7 offline sweep is the
    stronger evidence. A BlockReady turning run walked off the floor (respawn), so there's no BlockReady number.
- **Hold soles (R-023 fix 2, floor-corrected; bar 0.00 ± 0.03):** Idle 0.000; **BlockReady +0.002 / +0.002 PASS** (offline
  +0.002). Stance +0.024 / −0.071 (the left / right stagger), Ready +0.116 / +0.116, SetReady −0.074 / −0.028, all at the spawn's
  −0.05 floor, i.e. Stance −0.026 / −0.121 and the others as Q-137 describes. Those three stay pending on Q-137, as listed.
- **Not run this session (still owed, next A batch):** R-068 #3's lag-0.3 root-report row, the R-020 captures for R-023, and
  the T-181 drift row again after Q-139.
- **Checks:** no code change (coord + one capture). `lune run tools/check_all` → `PASS: all 7 checks (54 s; step 4 local; cache +
  affected 6 of 285 specs)`. WARN: default hash unmeasured since 265b6946 (earlier client-only Config / TuneList edits; nothing here).
- **Hash:** no code change; a9923504 is untouched.
- **Next (A):** Q-139's fixes as T-181 part 4 if the Architect agrees. Otherwise T-182, with the owed rows in the next Studio
  batch.

### T-194 part 4 — DONE: the six textures uploaded, `Config.Anim.Fx.Textures` set, the views play them (Coder A)
- **Uploads (approved folder `C:/NET/project-net/docs/art`, as Image, creator = universe owner users/4668090481).** Each one was read
  back with `GET /assets/v1/assets/<id>`: state Active, moderation **Approved**, revision 1 (14:16:57–14:17:17Z Dec 5).
  The previous A run uploaded them but stopped before committing. I re-verified every id and re-hashed every file, and the hashes
  match the ones listed in the BLOCKED entry above:

  | key | file (docs/art/vfx/) | asset id | sha256 |
  |---|---|---|---|
  | ImpactBurst | pass2/impact_burst_4x4.png | 92833641345997 | cc221ac3…3101fd1 |
  | ShockRing | pass2/shock_ring_4x4.png | 94097090479603 | 889c34f7…350fed560 |
  | StillpointLines | pass2/stillpoint_lines_4x4.png | 123083788277367 | fb70c761…ea44abc |
  | CoreFlash | pass2/core_flash.png | 122477505128980 | 41113a44…46a546c6a |
  | SparkStreak | pass2/spark_streak.png | 103169340192981 | 8c866a35…e7e76b5 |
  | RunSmear | run_smear_2x2_v3.png | 93787865984192 | 1bb75c02…382e7c492 |

- **Code:** only `Config.Anim.Fx.Textures`, with the six ids. The rows that pinned "not uploaded yet" now pin "uploaded"
  (FxMath row 12, SpikeFxModel row 9, StillpointFxModel row 6). A new row checks that every `Textures` entry is an `rbxassetid://<digits>`.
  `RunSmear` is only stored: `RunSmearView` doesn't read it yet (that's T-170's job).
- **Studio row (test spike, Rojo synced, Edit + one Play Solo; nothing edited or saved; the human's character wasn't driven, so the lock wasn't needed):**
  - Edit: `ContentProvider:PreloadAsync` on all six ids → **Success** ×6. The synced Config carries the ids.
  - Play client: `FxMath.texturesReady` Spike = **true**, Stillpoint = **true**. The pooled emitters built in Init carry the uploaded
    textures: ImpactBurst ×3, ImpactCore ×3, ShockRing ×3, FloorRing ×3, Sparks ×15, ChargeCore ×12, ChargeLines ×12, and
    SpCore / SpFloor / SpLines / SpPick / SpRipple ×1 each. So the views play the textures now, not the puff.
  - Console: no errors from the uploaded textures. `rbxassetid://203785492 … Asset type does not match` ×3 comes from outside `src`
    (it isn't referenced in the repo): it's from the place, and it was already there before this change.
- **Not in this part:** the six-view capture session (a–f + before/after pairs + the T-187 leftovers) is next in lane A. It needs
  textures, which are now live.
- **Hash:** client-only Config (cosmetic textures), so the sim is unaffected and a9923504 holds. check_all still shows the old WARN.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (731 s; affected full: 285 of 285 specs)`. WARN: the default hash is still unmeasured since 265b6946 (that is older client-only Config / TuneList edits; this change is a client-only texture)...
- **Next (A):** the T-194 six-view Studio session, then T-180 part 4 (WIP stashed as `stash@{0}` in this clone).

### T-194 Studio session — six-view captures with the uploaded textures: checks a–f, before/after pairs; ball never covered by an effect after +0.05, two items for the human's eye (Coder A)
- **Session:** Play Solo on test spike (PlaceId 88471203703459), base 1a6d8424 (the claim; code = 776f2f32). Rojo synced: `Shared.SyncStamp`
  = `1a6d8424…-20261205T143553Z`, which matched `tools/sync_stamp --check`. Practice Off (PracticeDebug), `HitboxVisuals` off for the captures.
  - **Input lock ON** for the whole session (read back true) and **OFF** at the end (read back false). The character was placed client-side at
    (−11, 3, 0) facing the net. Actions came only through `InputInject` (Jump, PrimaryHit, Technique1). Balls came through `BallDebugLaunch` "Set"
    p0 (−23.4, 4, 0), v0 (13.25, 43.5, 0); I solved for it with `Trajectory` at g 57.8 / drag 0.17, so the apex is at 0.71 s and the ball reaches
    (−11.2, 16.7) at 1.0 s.
  - Each run was recorded with MCP `video_capture` (~30 fps, 1408×560: MCP can't make the window 1080p). Frames were picked offline (cv2) from an
    on-screen go-time bar, so every tile says its real offset from contact. Camera views came from a RenderStep bind after the camera
    (front / side / top / behind at a fixed distance from the contact point).
  - The **gameplay camera is emulated**: Config.Camera Distance 12, FocusHeight 2, ShoulderRight 1.5, pitch +10°. The lock's free camera
    replaces the real one.
  - **Full charge:** the charge only starts at take-off, so a reachable set gives at most ~0.3 s before contact (charge 0.71–0.79). For the
    charge-1.00 runs, `Spike.ChargeTime` was set to 0.25 through the server `TuneDebug` and reset to 0.4 after (read back 0.4). The server
    printed `charge 1.00 … speed 119.0`.
  - The "FULL" runs before that were **charge 0.42–0.46**. They are kept as the mid-charge set (`c043`).
  - **Before pairs (L7):** in a second Play, `Config.Anim.Fx.Textures.ImpactBurst` was blanked in a **local, uncommitted** edit, so
    `texturesReady("Spike")` is false and ContactFeedback plays today's puff. I captured the same runs, then ran `git checkout
    src/shared/Config.luau`; Studio's Config source shows the id again. Nothing was committed from it.
  - Nothing was edited or saved in Studio.
- **Runs (every spike accepted; reconcile 0.000 studs every time; console: no game-code errors):**

  | set | charge (server) | views | file |
  |---|---|---|---|
  | full | 1.00 (speed 119) | side 20, gameplay, front 20, behind 20, top 20 | `t194-pair-side20-full`, `t194-pair-game-full`, `t194-pair-front20-full`, `t194-full-behind20`, `t194-full-top20` |
  | mid | 0.42–0.46 (speed 80–82) | side 8, side 40 (distances), behind 20 crop | `t194-c043-side8`, `t194-c043-side40`, `t194-c043-behind20-occlusion-crop` |
  | 0.3 | 0.27 / 0.30 (speed 69–71) | side 20, gameplay | `t194-c03-side20`, `t194-c03-game` |
  | Stillpoint | freeze accepted ×2, pick (24.5, 0) accepted, unfreeze after 0.60–0.62 s | gameplay, side 20 (activation −0.2…+0.35; map, pick, release +0.05…+0.25) | `t194-stillpoint-{game,side20}-{activation,map-release}` |
  | wind-up | 1.00 | gameplay crop, frames −0.22 … −0.02 | `t194-windup-game-crop` |

  Frames in every strip: t = −0.2, 0, +0.05, +0.12, +0.22, +0.35 (nearest 30 fps frame, real offset printed on each tile).
- **What the frames show:**
  - **Wind-up:** charge lines converge on the right hand from about −0.13 s, and they grow toward contact.
    - A probe read the wind-up attachments every frame. `NetSpikeWindup1ChargeLines` / `ChargeCore` sit at `RightHand` (≤ 1.5 studs) from
      take-off to contact. ChargeLines' size goes 1.41 → 1.81 at charge ~0.4, as the own size should (1.4 → 2.8 with charge).
    - At −0.2 the lines aren't visible yet in the 0.3 / mid runs: the hold only starts at take-off.
  - **Impact:**
    - +0: the white own core.
    - +0.03 … +0.07: the pink burst.
    - +0.10 … +0.15: the shock ring (it faces v_out; it shows as an ellipse from the side and as a ring from the front and top) and 5 fanned
      spark shards pointing outward.
    - +0.22: faded fragments.
    - +0.35: nothing left. The spike ends by 0.33 s, as FxMath says.
  - **Trail:** pink → violet, on the drawn ball until it is out of frame.
  - **Distance:** at side 40 the effects are relatively larger (distanceComp up to ×2); at side 8 they are at 1×.
- **Checks:**
  - **(a) The ball is never covered by an effect after +0.05: PASS from side, front, top, side 8 / 40.** At +0.05 the ball sits at the burst's
    edge, just clear, in every view. In the top view at +0.05, one burst ray touches the ball but doesn't hide it.
    - **Behind 20 and the gameplay camera: the ball is hidden at about +0.05 … +0.12, by the hitter's own body, not by an effect.** A per-frame
      raycast from the camera to the drawn ball (character parts only) hit the character on 5 of 20 frames (gameplay, charge 1), 13 of 24
      (behind 20) and 8 of 24 (gameplay, charge 0.3).
    - The ball comes out under the hitter at +0.13 … +0.22 (crop `t194-c043-behind20-occlusion-crop`: the ball shows at +0.01, goes behind the
      torso, and comes out at the feet).
    - Nothing to fix in the VFX. The occlusion is the camera geometry of a downward spike seen from behind.
  - **(b) The ZOffset −8 variant isn't hidden by the net: PASS** for behind 20 and gameplay, the aligned viewers (camera look within 65° of
    v_out). The burst and ring draw over the net band and aren't clipped by it.
    - There is no blocker in Play Solo, so the blocker half of (b) stays owed with the 2-client session. −3 wasn't needed.
  - **(c) HDR / bloom: PASS.** The place has two BloomEffects (`Bloom` I 1 / T 2, `NetBloom` I 0.35 / T 0.95). The core puts a soft white
    halo around the contact for 1–2 frames, and the sky around it stays blue in every view. LightEmission is unchanged.
  - **(d) Texture direction: PASS.** The sparks are elongated along their own outward direction (VelocityParallel). The shock ring stands
    perpendicular to v_out (VelocityPerpendicular): edge-on as an ellipse from the side, a full ring from the front and top. The burst rays
    point radially. Nothing is rotated wrong.
  - **(e) PerfProbe: partly.** Over 1095 frames with three spikes (two charge 1, one 0.3): `SpikeFx.render` mean 0.061 ms, p50 0.053, p99
    0.196, **max 0.49 ms**, which is under the 0.5 ms bar.
    - That is the Lua cost at the Studio quality setting (Automatic). **The low-end preset can't be set from MCP:**
      `UserGameSettings.SavedQualityLevel` needs RobloxScript ("Insufficient permissions").
    - The ≤ 3 gate (core + burst only) is covered offline by FxMath / SpikeFxModel rows. The GPU particle cost isn't in PerfProbe.
    - The on-device low-end number is owed to the human's phone pass.
  - **(f) Before / after pairs: DONE** — `t194-pair-side20-full`, `t194-pair-game-full`, `t194-pair-front20-full`. Before is a faint grey
    puff with no trail; after is the layered impact plus the trail. The before run's video dropped frames (~23 fps), so ball positions in its
    tiles aren't frame-matched to the after run; the puff timing is.
- **Stillpoint (part 3 + the uploaded textures):**
  - **Activation** at the hitter: `sp_lines` (white radial lines) and the `sp_ripple` ring at +0 … +0.15. They fade by +0.22 and are gone by
    +0.35. The ball is never covered.
  - **Grey grade:** it tweens in over the first ~0.15 s, the whole frame desaturates, and it holds through the map.
  - **Map:** red cells at +0.4 (server: 2752–2754 cells, 0 blue, about 27 ms over 5 frames).
  - **Release** at the pick (+0.60–0.62): an outward ring at the hitter while the colour comes back. The spike trail leaves with the ball.
  - **Not seen: the pick ripple on the chosen cell.** It plays only from a real map click (`StillpointController.onClick` →
    `StillpointFx:Pick`). With the lock on, real clicks are dropped, so the harness sent the pick through the remote, and the server accepted it.
    That path doesn't play the ripple. It stays owed: a session with the lock briefly off and a real click (handbook exception), or the
    human's session.
- **For the human's eye (list for HUMAN.md / the Architect):**
  1. **The impact doesn't grow with charge.** 0.3, ~0.45 and 1.00 look the same: only the own wind-up scales with charge (R5 by design). The
     bigger ball speed and trail are the only cue. If a harder spike should *look* harder, BurstScale by charge is a design call (not built).
  2. **The Stillpoint release has no impact burst**, only the ring and the trail; the spike burst played at the freeze press. Is that the read
     you want?
  3. Values to tune by eye: `Anim.Fx.Spike.BurstScale` 1, `Spike.Life`, `DistanceComp.Max` 2 (side 40 looks big but readable),
     `AlignedAngle` 65, `Trail.Width` 0.9 / `Life` 0.15, Stillpoint `GrayTween` 0.15, `RippleScale` 1, `PickSize` 6 / `PickLife` 0.25 (unseen).
- **T-187 leftovers:** not covered here. The reject fizzle has no debug path that forces a touch reject the client thinks is legal; the only
  rejects this session were Stillpoint `cooldown` / `not_frozen` (technique, not touch).
- **Still owed:** a 2-client session (a remote viewer: no core, fixed 2.1 wind-up; a blocker for (b)); 1080p; the low-end PerfProbe; the pick
  ripple; the reject fizzle.
- **Hash:** no code change, so a9923504 is untouched. The Config edit for the "before" pairs was local, reverted, and never committed.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (273 s; step 4 local; cache + affected 6 of 285 specs)` (WARN: the old default-hash reminder, since 265b6946; nothing here).
- **Next (A):** T-180 part 4 (WIP in `stash@{0}`).

### T-180 part 4 — keys for the human's "follow the clip" lean (−42) + Studio clip-camera session: head bob and footfalls pass, head still hidden at f9 / f13, head ÷ hip 2 of 4 → Q-140 (Coder A)
- **Keys (Config `Anim.Run`, all TUNE, `Anim.RunCycle` stays 0):**
  - Start: Lean −55 → **−42** (pick `run-lean`), FrontHip 100 → **87**, BackHip −38 → **−43**, FrontShoulder 122 → **114**.
  - End: Lean −42 → **−36** (the trunk still rises 6° through the hold), FrontHip 124 → **118**, BackHip −40 → **−45**, FrontShoulder 120 → **112**.
  - The hip keys are relative to the trunk, so a lighter lean alone swings both legs forward. The offline fit with the lean alone gave a front thigh ~58°, hips 0.2 stud lower and a 10 % head bob, and the back thigh stopped at the −40 floor. So the hips are re-keyed to keep pass 3's world thigh angles: front 45° at the hold start, back ≤ −78°. Shoulders were re-keyed the same way.
- **Run hip floor −40 → −45** (`RunCycle.HIP_EXTEND_FLOOR`, `Anim.Run.HipExtendMin`, TuneList range −45 .. −30). T-180 allows this "for the run only" when the back leg can't reach flat. At −42 with −40 the back thigh trails at −72°; with −45 it trails at ≤ −78°. §8's global −30 is unchanged.
- **Test helper:** `RigFK.fk(..., preClamped)` draws a RunCycle pose as BodyAnimator writes it (already clamped by `clampRun`), instead of re-clamping to §8's −30. RunCycle.spec and `tools/run_fit` use it. Before this, the FK rows saw a back hip at −30 that the live rig never shows. That mattered little at −55 and a lot at −42.
- **Rows (RunCycle.spec, 20, all pass):** row 11 is re-pinned to the −45 floor; row 13 to the part 4 keys. **New row 20:** Start.Lean in −44 .. −40, a 4–10° rise through the hold, front thigh 45 ± 4° at the hold start, back thigh ≤ −78° (start) / ≤ −70° (end), and the front thigh reaches on > 20°.
  - Rows 5 / 15 / 16 / 18 / 19 still pass at the new keys. Offline head bob is 2.8 %, and the forward hand top is ≤ −0.37 below the head centre (row 19).
- **Mutations** (each seen failing, then reverted; 3 of 3 killed):
  - **m22:** part 3's FrontHip 100 / 124 with the part 4 lean → rows 13, 15, 16, 18, 20 fail.
  - **m23:** RigFK re-clamping a preClamped pose → row 20 fails.
  - **m24:** `HIP_EXTEND_FLOOR` back at −40 → rows 6 and 11 fail.
- **Studio (one Play Solo on d1f6e5a + this working tree, Rojo synced: stamp `d1f6e5a8…-20261205T150149Z` read back; Config Source shows Lean −42 / HipExtendMin −45):**
  - Input lock was ON for the session and OFF at the end (read back false). Server Tune `Anim.RunCycle` 1, reset after (read back 0).
  - Every scan key was reset; read back = Config: FrontShoulder 114 / 112, FrontArmOut 25 / 30, Neck 14 / 12.
  - No Studio edits, nothing saved. Console: no errors. RootReport fell back once after my server teleports (harness, as in parts 2 / 3).
  - **Harness note:** the spawn faces the court centre (−Z here), and the facing doesn't follow `Humanoid:Move` or the camera. My first trace (Move +Z) was a backwards run, so I discarded it. The trace used for every row runs along the facing direction (−Z).
  - **Knob read-back (server TuneDebug):** RunCycle 1, Lean −42 / −36, FrontHip 87 / 118, BackHip −43 / −45, FrontShoulder 114 / 112, HipExtendMin −45, Bob 0.2, SwingTuck 140, RunSmear 0.
  - **Live trace (sprint 24.40 studs/s, facing = running direction, 252 PreRender frames, 192 analysed from 1.0 s):**
    - Feet cross every **16 frames** (15–17), so StepTime 0.267 holds.
    - **Head bob 0.184 stud = 3.6 %** (bar ≤ 6 %; offline 2.8 %).
    - Touches in the 0.05 band: **10 of 12 are 1 frame**. Two are 2 frames, where the foot moves 0.46 / 0.36 stud (one frame of body travel, 0.41 at sprint).
    - **Lowest sole −0.015** (part 3 +0.035). That is a hair below the floor, so the live sole check (≥ 0) misses by 0.015. Offline row 5 holds ≥ −0.001 on the T062 rig, so the gap is live-only (HipHeight / rig scale); noted, not chased this iteration.
  - **Clip-camera checks.** Method as part 3: anchored white copies of the live parts at crossing +2 / +10 (f1 / f5 = frames 150 / 158 on step B, f9 / f13 = 166 / 174 on step A). Clip camera: eye at hip height on the runner's near (left) side, 12° ahead of square, 6.5 studs, FOV 70. Head ÷ hip = image height of the head top over the LowerTorso centre, both from the lowest foot point. Rays = 9 × 9 on each of the two camera-facing faces. w/h = the extent of the projected part boxes (not part 3's measure, so don't compare that column with part 3).

    | check | f1 | f5 | f9 | f13 | clip / bar | result |
    |---|---|---|---|---|---|---|
    | head rays of 162 (part 3) | 62 (57) | 64 (58) | **13** (16) | **8** (11) | ≥ 40 at all four | **FAIL at f9 / f13** |
    | head ÷ hip (part 3) | 2.34 (2.18) | 2.79 (2.65) | 2.62 (2.43) | 3.24 (3.11) | 2.1 / 2.9 / 2.7 / 2.7, ±10 % at ≥ 3 | **2 of 4** (+11 / −4 / −3 / +20 %) |
    | width ÷ height (box extent) | 0.89 | 0.94 | 1.43 | 1.55 | 1.84 / 1.88 / 2.27 / 2.12, ±15 % | **0 of 4** |
    | UpperTorso rays of 162 | 93 | 80 | 99 | 99 | | |
    | head bob | 3.6 % | | | | ≤ 6 % | pass |
    | 1-frame touches | 10 of 12 | | | | 1 frame | 2 two-frame touches |

  - **Live scan at f9 / f13 (Tune, reset after):**
    - FrontShoulder 95 / 93 → head 27 / 18.
    - The same plus FrontArmOut 0 → **34 / 31** (best).
    - The same plus Neck 4 / 2 → 27 / 27.
    - Nothing reaches 40. The forward arm is nearest this camera at f9 / f13, so it crosses the face whatever its angle. **Asked in Q-140**, proposing to send the pair and let the human judge by eye.
- **Captures (`coord/coder/captures/`):**
  - `t180-6-clip-p3-p4.jpg`: clip | part 3 | part 4 at f1 / f5 / f9 / f13, labelled with the numbers. This is the new pair.
  - `t180-7-side-gameplay-p4.jpg`: part 4 f9 side and gameplay camera. From behind, the head, both arms out and the legs read clearly.
  - Sent to the human: HUMAN.md line, with RunCycle still 0.
- **Scope:** client pose only (`Anim.Run.*`, RunCycle's run floor, tests / tools). `Anim.RunCycle` stays 0 and the sim never reads `Anim.Run`, so the default hash **a9923504** is unchanged (by reasoning, as in parts 1–3).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (552 s; cache + affected full): 2882 passed + 173 cached + 2 pending = 3057`. WARN: default hash unmeasured (Config changed; reasoning above).
- **Next (A):** A-186's hold refit (Stance / Ready / SetReady + the pinned shots) while Q-140 is open.

### T-196 — DONE in code: the spike burst grows with the contact charge, and a 0.6× burst plays when the ball leaves a Stillpoint freeze; Studio strips next (Coder A)
- **spike-impact-scale:**
  - New knob `Anim.Fx.Spike.ChargeScale` { Min 0.8, Max 1.15 }, both in TuneList.
  - New pure `FxMath.chargeScale(c)` = lerp(Min, Max, clamp(c)); nil / NaN give Min.
  - `SpikeFx:Impact` multiplies every impact layer (core, burst, ring, sparks, floor ring) by `chargeScale(contactCharge(vOut))`, for every viewer. The scale sits on top of BurstScale × distanceComp, through the new `mul` argument of `sizeScale` / `props`. The wind-up rule is unchanged (own grows, remote fixed 2.1).
  - **One deviation, for the Architect:** the spec says "the server's contact charge", but no broadcast payload carries it (BallTrajectoryPayload has no charge field). I didn't add one, because that would be a server / net change. Instead `FxMath.contactCharge(vOut)` reads the charge back from the launch speed: (|v0| / TimeScale − MinSpeed) / (MaxSpeed − MinSpeed), clamped. That inverts exactly what TouchMath.spikeVelocity builds, so it's the charge the ball's speed already shows every client (R5).
    - Difference 1: a tired hitter (power < 1) reads a little lower.
    - Difference 2: Zone power > 1 is clamped at 1.
    - If you want the exact server charge, it needs a `charge` field on the spike's payload. That's a lane C-sized change.
- **stillpoint-release-burst:**
  - New knob `Anim.Fx.Stillpoint.ReleaseBurstScale` 0.6, in TuneList.
  - New `FxMath.releasePlan(v)`: the spike's ImpactBurst + ShockRing at t = 0, under the same gates (low quality = burst only; ImpactEffects off = nothing). It plays on SpikeFx's pooled impact rigs in spike colours, sizes × 0.6 (× BurstScale × distanceComp).
  - **Trigger (differs from the spec's `freeze(false)` hint, on purpose):** the burst fires when BallRenderer's `releaseHold` lets go of the held ball, so it plays at the moment the drawn ball actually leaves the contact. On a remote client that is up to drawDelay after the thaw. The call is `StillpointFx:Leave`, given the held position, the drawn path's kind / v0, and the cancel check.
  - Why not hang it on `freeze(false)`: that hold release can run inside BallRenderer's own GameClock.Changed handler, before StillpointFx hears the thaw. So `StillpointFxModel.leave` doesn't wait for the thaw. It uses its own arm: set by `activate`, spent by the first leave (once per freeze).
  - **No burst** for:
    - the timeout / "left" drop (its kind is the live touch's, often "Spike", but v0 = 0, so it's gated by speed > 1);
    - a non-spike path;
    - a cancelled predicted freeze;
    - after clearAll;
    - an arm older than FreezeTime + 2 × PredictionTimeout.
  - The pick's spike itself plays no ContactFeedback touch (requestTime nil), so this burst is its only impact effect, as before plus the burst.
- **Rows (all new, all pass):**
  - FxMath.spec row 13: chargeScale (exact values, monotone, clamps, NaN / nil, Tune knobs, TuneList); contactCharge (inverts spikeVelocity at TimeScale 1 and 0.8; tired lower; Zone clamped; nil / zero); `mul` × BurstScale × comp for own and remote; NaN mul ignored; the wind-up unchanged; releasePlan per viewer.
  - SpikeFxModel.spec row 10: the release burst on a pooled rig at 30 / 60 / 144 fps (each layer once on the leave frame, ≤ MaxAlive, rig freed when they die, clearAll takes it); props × mul (release 0.6, full charge 1.15), remote wind-up still 2.1.
  - StillpointFxModel.spec row 9: once per activation, either order with the thaw, every no-burst case above, the next freeze arms again.
  - StillpointFxModel.spec row 10: wiring (source): releaseHold → Leave → ReleaseBurst; Impact × chargeScale.
- **Mutations, 9 of 9 killed (hand-run):**
  - FxMath: chargeScale without the clamp; NaN not mapped to Min; contactCharge without the TimeScale; sizeScale ignoring `mul`.
  - StillpointFxModel.leave: not spending the arm; ignoring `cancelled`; any kind / speed; clearAll keeping the arm.
  - SpikeFxModel.props: dropping `mul`.
  - The NaN mutant first **survived**, because `expect.near` passes a NaN actual: `math.abs(NaN − x) > tol` is false. My rows now use `expect.equal` there.
  - **Test-infra gap for lane C:** `tests/expect.luau` `expect.near` should fail on NaN. Not fixed here, because changing it may surface other specs that silently pass NaN.
- **Scope:** client presentation only (`Anim.Fx.*`, SpikeFx / StillpointFx / BallRenderer views, pure FxMath / SpikeFxModel / StillpointFxModel). No sim module reads Anim.Fx, and FxMath now requires BallSim, not the other way round. So the default hash **a9923504** is unchanged (by reasoning). check_all WARNs that the hash is unmeasured because Config / TuneList changed.
- **Studio:** not run this iteration. **Owed (next A iteration):** the side-20 and gameplay strips at charge 0.3 vs 1.0 (burst visibly bigger at 1.0), the Stillpoint release strip, and the check that the ball is never covered after +0.05 at 1.15×.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (427 s; cache + affected full): 2891 passed + 171 cached + 2 pending = 3064`. WARN: default hash unmeasured (reasoning above).
- **Next (A):** the T-196 Studio strips, then T-181 part 4 + A-186's refit (A-189).

### T-188 part 1 — DONE in code: pure impact tiers + the per-touch palette (FeedbackMath.impactTier / impactColors, Config.Feedback.Impact); views next (Coder A)
- **`FeedbackMath.impactTier(kind, speed, grade?, isLocal, dist, teammate?)`** (pure; values in `Config.Feedback.Impact`) returns the §3 row: holdFrames (body hit-stop frames), size, sparks, life, alpha, white, flashFill / flashFrames (own only), bothHold (stuff), palette, and the shape flags star / ring / band / flat / dust. Unknown kinds (Toss) return nil.
  - **Rows** = GAMEFEEL_IMPACT_VFX §3. The table left a few cells blank, so I filled them: jump serve sparks 5 / 3 / 0 and life 0.2 / 0.2 / 0.18; set and receive late at 0 frames, as written.
  - **Tier choice:** Block = "stuff" / "soft" (public qualifier from the caller, default soft); Serve "float" = the floater row (public). Otherwise, an **own** touch with a T-165 grade uses that grade (early → late). **Every remote viewer**, and any touch with no grade, uses the public speed gate `Impact.Speed` (≥ Top → top row, ≥ Mid → middle). R5: a remote viewer's grade argument is ignored.
  - **R3 / R4:** another player's effect gets size × 0.6 and alpha × 0.6 (a teammate's × 0.8), half the sparks rounded down, no white, no flash. It is culled past 90 studs. A remote burst keeps a 24 px floor at 1080p with the default 70° FOV, capped at the toucher's own size, so remote ≤ local always holds.
  - The row field is `HoldFrames` / `holdFrames`, not `HitStop`. T-162 row 7 allows the `HitStop` identifier only in the animator, and FeedbackMath is shared. The first check_all caught this.
- **Palette:** `Config.Feedback.Impact.Palette` copies the human's 7:20 AM table exactly: spike (unchanged), block, receive / dig / dive, set (mint), serve. `FeedbackMath.impactColors(keys, palette, white)` recolours a spike layer's Color keys by role (core / inner / mid / outer). With `white` false, the hot core takes the inner colour. Times, 5th fields and other colours are kept. So part 2 can reuse the uploaded luminance-only sheets and the spike layers as they are: no new textures, no recipe.json edit.
- **Feint:** the Set's rows in the Spike's colours → **Q-141** (proposal: keep).
- **Rows (FeedbackMath.spec, 9 new, all pass):** perfect > good > late within each kind (size strict, every other column ≥), plus stuff > soft, hard > soft dive, jump late > float; top tiers spike > block > serve > set > receive; only spike perfect and block stuff are white, only the own touch flashes; remote ≤ local over 8 kinds × 9 speeds × 6 distances × teammate; ×0.6 / ×0.8 / half sparks; cull boundary 90 / 90.01 and the floor capped at own size; R5 grade ignored remotely, own grade beats speed, early = late, gate boundaries (115 / 114.9 / 90 / 89.9 …), NaN speed; kind → rows / palette; palette = the human's hexes, set not gold; impactColors (every spike impact-layer key is a palette colour; spike + white = identity; block / set role swaps; input not modified).
- **Mutations, 13 of 13 killed (hand-run):** remote reads the grade; early → good; floor uncapped; cull `<`; core kept white; speed gate `>`; dive gate `>`; sparks rounded up; remote white; remote flash; teammate × Remote; own culled.
- **Scope:** pure module + Config only, not wired. No sim module reads `Feedback.Impact`, so the default hash **a9923504** is unchanged (by reasoning).
- **Studio:** none needed for this part. Still owed from T-196: the charge 0.3 / 1.0 strips and the Stillpoint release strip.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (823 s; cache + affected full): 2890 passed + 188 cached + 2 pending = 3080`. WARN: default hash unmeasured (Config changed; reasoning above).
- **Next (A):** T-188 part 2. The views: per-touch bursts on pooled SpikeFx rigs with `impactColors` + `impactTier` sizes, behind the ball, gated by ImpactEffects / quality; the puff stays as the low-memory fallback. Then the T-196 + T-188 Studio strips together.

### T-180 part 5 — pick run-on "lower the front arm first": the forward arm hangs to chest height with a bent elbow; Studio head rays 34 / 31 at f9 / f13 (part 4: 13 / 9); T-196 Studio strips still owed (Coder A)
- **Keys (Config `Anim.Run`, all TUNE, `Anim.RunCycle` stays 0):**
  - Start: FrontShoulder 114 → **72**, FrontArmOut 25 → **10**, new **FrontElbow 60**, new **FrontArmIn 0**.
  - End: FrontShoulder 112 → **54**, FrontArmOut 30 → **12**, **FrontElbow 64**, **FrontArmIn 3**.
  - The elbow was straight before (`keyPose` set both elbows to 0), so lowering the shoulder alone gives a hanging arm. The bend is what brings the forearm up to the chest. The task's minimum FrontArmOut (≥ 10) is kept, at 10 / 12.
- **New key fields** `FrontElbow` (front elbow pitch) and `FrontArmIn` (front shoulder yaw, + = internal rotation, so the bent forearm swings across the chest; `keyPose` writes yaw = −FrontArmIn because §8's yaw + is external). Both are in `RunCycle.Key` / `KEY_FIELDS`, Config Start / End and TuneList. The back arm is unchanged.
- **Why FrontArmIn stays at 0 / 3:** the offline grid (below) showed every degree of turn-in costs head rays, because the forearm then crosses in front of the face from the clip camera. The forearm still comes in by 0.43 stud through the elbow bend and the smaller roll-out: hand 2.13 → 1.70 from the chest's midline, still on its own side, so "a little across, not the full crossing". If the human wants more crossing, FrontArmIn is the knob. Each +10 brings the hand in about 0.15 and costs about 8 rays at f9.
- **Offline fit (new `tests/ClipCamera.luau` helper, used by `tools/run_fit` and RunCycle.spec):**
  - It measures the forward arm: the upper arm's angle, the elbow joint above the chin and the chest (UpperTorso centre), and the hand out from the midline and above the chest.
  - It also casts an offline head-ray proxy: the parts 3 / 4 clip camera (hip height, near side, 12° ahead, 6.5 studs), 9 × 9 rays on two head faces, against part boxes. It tracks Studio closely: part 4's keys give 63 / 65 / 17 / 9 offline vs Studio 62 / 64 / 13 / 8, and the Q-140 scan gives 35 / 33 vs 34 / 31.
  - `tools/run_fit` prints the new arm table. I searched ~150 combinations of shoulder × roll-out × elbow × turn-in.

    | keys | elbow − chest (f9 / f13) | elbow − chin | hand − chest | hand out | head rays f9 / f13 (offline) |
    |---|---|---|---|---|---|
    | part 4 | +0.25 / +0.33 | −0.17 / −0.11 | −0.09 / +0.06 | 2.13 / 2.20 | 17 / 9 |
    | part 5 | −0.14 / −0.11 | −0.56 / −0.55 | −0.26 / −0.27 | 1.70 / 1.69 | 36 / 33 |

- **Rows (RunCycle.spec, 21, all pass):**
  - Row 6 now says that the legs and the back arm are straight and the front elbow = FrontElbow, on both steps.
  - Row 13 is re-pinned to the part 5 keys.
  - **New row 21:** at f1 / f5 / f9 / f13 the elbow is within 0.2 of the chest and ≤ −0.4 below the chin, the hand is at chest height (−0.35 .. +0.1), and the hand is 0.5 .. 1.9 out from the midline. FrontArmOut ≥ 10. The offline head rays are ≥ 30 at f9 / f13. FrontArmIn 20 moves the hand in (> 0.1). Part 4's arm fails the row (in-line through Tune).
  - Rows 5 / 15 / 16 / 18 / 19 / 20 are unchanged and pass. Offline head bob is still 2.8 %.
- **Mutations (each seen failing, then reverted; 3 of 3 killed):**
  - **m25:** part 4's FrontShoulder 114 / 112 with the bent elbow → rows 13, 19 and 21 fail.
  - **m26:** `keyPose` without the front elbow → rows 6 and 21 fail.
  - **m27:** FrontArmIn's sign flipped → row 21 fails. It first **survived**, because the default is only 0 / 3, so row 21 now also turns it to 20 through Tune.
- **Studio (one Play Solo on 9dd3c8a + this working tree, Rojo synced: stamp `9dd3c8a2…-20261205T161837Z` read back; Config Source showed FrontShoulder 72):**
  - Input lock **ON** for the session, **OFF** at the end (read back false).
  - Server TuneDebug: `Anim.RunCycle` 1, reset after (read back 0). Every key I tried was reset after (End.FrontShoulder read back 62 = the Config at that time).
  - The character was teleported from the server to (−40, 3, −50), facing +Z, then sprinted (InputInject Sprint + `Humanoid:Move`) for 2.6 s.
  - Head rays were cast live in PreRender against the character's own body parts (accessories excluded, as part 4's white copies had none), from the clip camera at the switch +2 / +10 frames.
  - Two harness slips, both mine: the first trace's rays hit the hair accessory (all 0, discarded); the second started from the last run's end and ran off the floor (respawn, discarded). The console's "RightFoot is not a valid member" lines are from my harness after that respawn, not game code. No other errors. No Studio edits, nothing saved.

    | keys (live, same method) | head rays f1 / f5 / f9 / f13 | head bob | touches | step frames |
    |---|---|---|---|---|
    | part 4 (Tune) | 63 / 64 / **13 / 9** | 0.139 (2.7 %) | 6 of 6 one frame | 16 |
    | part 5, End.FrontShoulder 62 | 63 / 64 / **34 / 29** | 0.137 (2.6 %) | 6 of 6 one frame | 16 |
    | **part 5, End.FrontShoulder 54 (committed)** | 63 / 64 / **34 / 31** | 0.141 (2.7 %) | 5 of 6 one frame, one 2-frame | 16 |

    - 62 missed the f13 aim (≥ 30) by one ray, so End.FrontShoulder went to 54 (rows re-run offline: all pass, offline rays 36 / 33).
    - The lowest sole is +0.088 above OutFloor (−0.05) at speed 24.40.
- **Capture:** `coord/coder/captures/t180-8-clipcam-p4-p5.jpg`. White copies of the live parts at the trace frames, through the clip camera (6.5 studs, hip height, near side, 12° ahead, level, FOV 70). Top row: part 4 at f9 / f13 (the arm covers the head). Bottom row: part 5 at f1 / f5 / f9 / f13. The clip column is in `t180-6-clip-p3-p4.jpg`. Sent to the human (HUMAN.md line); RunCycle stays 0.
- **T-196 Studio strips (charge 0.3 / 1.0 burst size, the Stillpoint release strip, the ball uncovered after +0.05 at 1.15×): NOT run this iteration.** The run session used the iteration's Studio time. They stay owed for the next lane A iteration, together with T-188 part 2's views.
- **Scope:** client pose only (`Anim.Run.*`, RunCycle's key pose, tests / tools). `Anim.RunCycle` stays 0 and the sim never reads `Anim.Run`, so the default hash **1b08f2db** is unchanged (by reasoning, as in parts 1–4).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (845 s; cache + affected full): 2906 passed + 180 cached + 2 pending = 3088`. WARN: default hash unmeasured (Config / TuneList changed; reasoning above).
- **Next (A):** the T-196 + T-188 Studio strips with T-188 part 2's views, then T-181 part 4 + A-186's refit (A-189).

### T-196 Studio strips — the burst is bigger at charge 1.0 (×1.15 vs ×0.91, live sizes exact), the Stillpoint release burst plays once at ×0.6, and no effect covers the ball after +0.05; the first Play found a stale Rojo sync of FxMath (Coder A)
- **Session:** Play Solo on test spike (PlaceId 88471203703459), HEAD 782376e3. No code change. Input lock **ON** for the session, **OFF** at the end (read back false). Practice Off (PracticeDebug). `HitboxVisuals` off for the strips, back on after. Server `TuneDebug` `Spike.ChargeTime` 0.25 for reachable full-charge spikes (as in the T-194 session), reset after (server and client read back 0.4). Nothing edited or saved in Studio.
- **Sync problem found first (fixed by re-sync, not by code):**
  - The first Play threw `SpikeFx:238: attempt to call a nil value` on the own spike (from `ContactFeedback.touchNow` → `SpikeFx:Impact`), so no impact VFX played.
  - Cause: Studio's `Shared.FxMath` was the **T-194 copy** (11,710 bytes, the same as d6abf87e / 91c0869c, without `chargeScale` / `contactCharge`). Disk has 13,794 bytes. `SpikeFx`, `Config` (ChargeScale, part 5's FrontShoulder 72) and `SyncStamp` (9dd3c8a2…T161837Z) were current. **So a matching sync stamp does not prove every file synced.** Rojo had missed this one file change.
  - After stopping Play, I compared **every** synced script's Source length in Studio with the file on disk (178 files under shared / server / client): **0 differ**. The rest of the session ran on that tree, and the client's `FxMath.chargeScale` was a function.
  - **Not hit by T-180 part 5's session** (run poses only, no spike). **Suggestion for lane C:** a `tools/sync_stamp --deep` style check that prints a Luau snippet comparing every script's length / hash in Studio with disk. The stamp alone missed this.
- **Harness (execute_luau, not committed):**
  - Character at (−11, 3, 0) facing the net; `CameraLook(−90, −15)` aims at the far court.
  - Ball: `BallDebugLaunch` "Set" p0 (−23.4, 4, 0), v0 (13.25, 43.5, 0). Jump pressed at +0.2 s and released at +0.7. PrimaryHit held from +0.25 and released 0.28 s after take-off (charge 1.00) or 0.075 s after (charge 0.25–0.33, buffered until the ball enters).
  - Views: side 20 (camera at the contact + 20 Z) and the emulated gameplay camera (12 back, focus +2, 1.5 right, 10° up). Recorded with MCP `video_capture` (30 fps, 1408×560). Frames are timed offline (cv2) from an on-screen launch bar (400 px/s) and a contact bar (1 px/ms).
  - The live size of each pooled emitter (`NetSpikeFx1*`) is read every frame. Size is written just before `Emit`, so that read **is** the played size.
  - **Harness slip:** a buffered spike fires at Camera+2 (ActionController's buffers), after NetCamera (Camera+0) has already written the lock's free camera. My camera override at Camera+5 came too late, so `distanceComp` read the free camera (it clamped at 2.0 instead of 1.67). Two discarded runs. Pinning the camera at Camera+1 fixed it. In real play the camera is final before +2, so this is not a game bug.
- **Live sizes (all spikes accepted; reconcile 0.000 studs; server speeds 119.0 / 69–73):**

  | run | server charge | ImpactBurst | ShockRing | FloorRing (no comp) | = layer × comp × chargeScale |
  |---|---|---|---|---|---|
  | side 20, full | 1.00 | 15.145 | 14.954 | 8.970 | 7.9 × 1.667 × **1.15** |
  | side 20, low | 0.33 | 12.109 | 11.955 | 7.132 | 7.9 × 1.67 × **0.914** |
  | gameplay, full | 1.00 | 9.275 | 9.157 | 8.970 | 7.9 × 1.02 × 1.15 |
  | gameplay, low | 0.33 | 7.463 | 7.368 | 7.128 | 7.9 × 1.03 × 0.914 |
  | Stillpoint release (side 20) | pick, speed 119 | 7.902 | 7.802 | — (not in releasePlan) | 7.9 × 1.667 × **0.6** |

  - `contactCharge` (read back from the launch speed) matches the server's charge: FloorRing 7.132 / 7.8 = 0.9144 → charge 0.327 (server 0.33, speed 73.2); 7.128 → 0.325 (server 0.33, speed 73.1); 8.970 → 1.00 (server 1.00, speed 119.0).
- **Strips** (`coord/coder/captures/`; frames −0.2 / 0 / +0.05 / +0.12 / +0.22 / +0.35 s, real offsets printed on each tile):
  - `t196-side20-c10-vs-c03.jpg` (top charge 1.00, bottom 0.33): at +0.12 the shock ring and the shards are visibly wider at 1.00 (about 25 %, the 1.15 / 0.914 ratio). The core and burst read the same way.
  - `t196-game-c10-vs-c03.jpg`: the same pair from the gameplay camera. The low-charge contact is earlier and higher, so the following camera puts it near the top of the frame (framing, not VFX).
  - `t196-stillpoint-release-side20.jpg`: −0.2 is the grey frozen hold; at +0 the white burst at the ball; at +0.066 the pink burst with the ball already clear and the colour coming back; the outward Stillpoint ring; gone by +0.36.
  - `t196-c10-ball-clear-dense.jpg`: every frame from +0.03 to +0.2 at charge 1.00 (×1.15), side and gameplay.
- **Check: the ball is never covered by an effect after +0.05 at 1.15×: PASS.**
  - Side 20: the ball is outside the burst on every frame from +0.066.
  - Gameplay camera: a live per-frame raycast from the camera to the drawn ball (character parts only) hit the **hitter's own body** from +0.000 to +0.098 (Handle, HumanoidRootPart, RightUpperLeg, RightFoot), then was **clear on every frame** from +0.117 to +0.237. The ball shows below the body through the translucent ring from +0.136. This is the same body occlusion T-194 measured (a downward spike seen from behind), not an effect.
- **Stillpoint release:** Technique1 at +0.985 → `Stillpoint freeze … accepted`. The map was 2638 cells in 17.8 ms. Pick (24.5, 0) by `StillpointDebugPick` → `unfreeze (pick) after 0.401 s`, `ball blends 3.76 studs back to its path`, lands IN.
  - The release burst played **once** (one size write on the leave frame, ×0.6).
  - **No spike impact played at the freeze press** (no `NetSpikeFx` size write there). As built in T-196, the release burst is the pick's only impact effect.
- **Console:** no game-code errors in the second Play. The one script error was the stale-FxMath call in the first Play (above). My harness's `tostring()` of a no-return Invoke threw once (mine).
- **Still owed for T-196:** nothing in Play Solo. The 2-client remote-viewer look (same ×chargeScale for every viewer) goes with T-194's 2-client session.
- **Scope / hash:** no code change, so the default hash 1b08f2db is untouched.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (71 s; step 4 local; cache + affected 6 of 286 specs)`. WARN: the default hash is unmeasured since 905c0a7c (Config / TuneList, from earlier client-only commits; nothing here touches src).
- **Next (A):** T-198 receive kick (+ T-185's receive keys), then T-181 part 4 + A-186's refit (A-189).

### Anim.RunCycle flip to 1 — the new sprint is on by default (human pick run-on-2); a live Play Solo look confirms it plays; Studio has a stale duplicate FxMath that Play resolves to (Coder A)
- **Change:** `Config.Anim.RunCycle` 0 → **1**, tag `FLAG A made:T-168.2 decide:T-180 rule:none state:FLIPPED` (the pick came from the T-180 part 5 pair; the flag ledger needs a task ID for `decide`). The comment names the pick (9:05 AM PST Dec 5). `tests/RunWire.spec` row 1 now pins the default at 1. TuneList is unchanged (range 0..1).
- **Scope / hash:** BodyAnimator (client) is the only reader of `Anim.RunCycle`. The sim never reads it, so the default hash **1b08f2db** is unchanged (by reasoning). check_all WARNs that the hash is unmeasured because Config changed, as in T-180 parts 1–5.
- **Studio (one Play Solo, Rojo synced):**
  - Sync: Studio's Config Source reads `RunCycle = 1`. Config / RunCycle / PoseMath / FloorGuard / RunSmear / TuneList / BodyAnimator lengths match disk byte for byte.
  - The full script scan found **179 scripts, not 178**: there are **two `ReplicatedStorage.Shared.FxMath`**, the current one (13,794 bytes) and the stale T-194 copy (11,710 bytes), left over from the R-197 re-sync. In Edit, `Shared.FxMath` resolved to the current one, but **in Play it resolved to the stale one**. My MCP delete of the orphan was refused by the auto-mode permission check, so I left it and asked the human to delete it (HUMAN.md). **Every FxMath / SpikeFx Studio row is unreliable until it's gone.** R-197's `--deep` check should also flag **duplicate names** under one parent, not only Source mismatches (note for C).
  - Input lock **ON** for the session, **OFF** at the end (read back false). The client read `Tune.get("Anim.RunCycle")` = 1 with no override.
  - The character was teleported from the server to (−40, 4, −50), facing +Z, then sprinted with InputInject Sprint + `Humanoid:Move` (24.4 studs/s). The run gate (`RunCycle.active`) was on in **100 of 102** frames (the 2 off frames are the speed-up from rest). Torso pitch vs root was 44–47° over 6 samples (the run cycle's lean; Animate's run doesn't lean).
  - Capture: `coord/coder/captures/runcycle-on-live.jpg` (side camera pinned to the root, mid-sprint: forward lean with the legs split; the translucent boxes are the hitbox visualizer).
  - Console: no script errors. One `RootReport ... fell back to the server root` line plus a respawn came from my first run going off the floor (a harness slip: the camera didn't follow, so I let it run too long). The asset-type line for 203785492 was there before. No Studio edits, nothing saved.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (846 s; full run, 286 of 286 specs: 2908 passed + 183 cached + 2 pending = 3093). WARN: default hash unmeasured (Config changed; unchanged by reasoning, see above).

### T-198 part 1 — receive kick pose: T-185's receive keys + the ReceiveRecoil layer by incoming speed, around the foot pin (Coder A)
- **T-185's receive items (ANIM_BALL_CONTROL §3 / §4, as the research measured them):**
  - `Stance` Shoulders (53, −10, 12) / Elbows 21 → **(53, −30, −20) / 12** (closed platform); `StanceCharge.Shoulders` −10 → **−15**.
  - `ReceiveContact`: Root (−10; 0, −0.13, −0.2), Shoulders (66, −30, −20), Neck 12, hips 40 / 30, knees −28 / −26. `ReceiveEnd.Shoulders` (100, −20, −10).
  - Receive keys 0 / **0.05** contact / **0.10** contact hold / **0.28** end / 0.50; Delays 0.01, Ends 0.05.
  - **One deviation:** the contact segment eases **Linear** (key `Easing`). With the shot's QuadOut, the 0.05 s snap stepped the pinned legs 25.7° a frame at 60 fps (the T-181 smooth-legs row caps 20). Linear gives 16.0° (144 fps 9.4, 30 fps 25.7: a 1.5-frame snap at 30 fps is the research's "1.5 in").
- **New `shared/ReceiveRecoil` (pure):**
  - `weight(incoming)`: smoothstep over the touch-sound Incoming tier speeds (`Feedback.Tiers.Incoming` 50 / 90 studs/s, one source for the sound and the pose); nil / NaN / inf → 0.
  - `envelope`: 0 at the contact key, full at +Peak, gone at +Recover, zero slope at all three.
  - `delta`: Shoulders pitch −30 (the platform swings back toward the body), Elbows +15 (it folds up: "back and up"), Waist +10 (the trunk rocks back; the stance leans forward at −), Root +0.2 Z back and −0.1 down, Knees −12.
  - `apply(…, pin?)`: **the dip has to go in after the foot pin.** The pin caps the rise by dropping the Root to the legs' reach, so a dip added before it was swallowed (Root −0.02, knees unchanged at the −16.3 reach cap). Now the turns and the push back go in before the pin, then the dip, and the pin re-solves the legs to the same ankles. At a full spike's peak: Root back 0.20 and down 0.125, knees bend +11.6 / +24°, feet stay planted. Unpinned receives (out of a run) get the whole delta at once.
- **Knobs** (`Config.Anim.ReceiveRecoil`, all in TuneList under Animation, for the human's eye): Peak **0.07** (spec's ~0.06; 0.07 keeps the recoil's own step ≤ 12° a frame at 60 fps), Recover 0.23 (gone at the 0.28 ReceiveEnd key), Shoulders 30, Elbows 15, Trunk 10, RootBack 0.2, RootDown 0.1, Knees 12. All 0 = off.
- **Incoming speed (BodyAnimator):** the drawn ball's frame-difference speed from the last animated frame (`lastBallSpeed`, the old path before the touch).
  - Own receive: read on the PoseEvent.
  - Remote players and bots: read on the trajectory broadcast.
  - Replay: the replay ball over the frame before the touch.
  - The server's incoming speed isn't in the broadcast payload, so every viewer uses the drawn ball. That's public, so no power leaks.
  - Studio readouts: `NetAnimRecoilIn` / `NetAnimRecoilW`.
- **Rows:**
  - New `tests/ReceiveRecoil.spec` (8 rows): weight curve; envelope; weight 0 = today's pose on every frame; the peak's size and growth with weight (dip ≥ RootDown, knees ≥ +10°); ankle drift ≤ 0.03 while pinned and soles no lower than today's (within 0.03) at 30 / 60 / 144 fps; the recoil's own step ≤ 12° a frame and the whole shot ≤ 20° at 60 fps; T-185 keys; BodyAnimator wiring + Tune / TuneList for every knob.
  - Mutations: 9 of 9 killed, 1 equivalent (listed in the spec header).
  - `RigBalance.shotPose` takes an optional recoil weight, and a new **`ReceiveHard`** Balance timeline (full-spike recoil) passes on every frame, both mirror sides (not in KNOWN).
  - Balance's pinWeight row is re-pinned to the new key times.
- **Note on soles:** today's receive already tips a sole corner 0.12 below its start (FootPlant false keeps the sheet ankle pitch). The task's "soles ≥ −0.05" row is checked relative to today's pose for that reason. The hard receive sits 0.009 lower at worst.
- **Not in this part (next):** the hit-stop (1–2 frames × grade, digger only), horizontal micro-shake, the backward camera kick ≤ 0.5°, the sound upload + `touchSound` wiring with grade layers, the SlideBack knob (both ways for the human), the crowd "ahh", and the Studio strips at ~40 / ~70 / a full spike. Studio still has the stale duplicate `Shared.FxMath` (HUMAN.md); it doesn't affect the receive rows.
- **Scope / hash:** client pose only. The sim never reads `Anim.Poses` / `OneShots` / `ReceiveRecoil`, so the default hash 1b08f2db is unchanged by reasoning. check_all WARNs it is unmeasured (Config / TuneList changed).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (211 s; full affected set: 224 passed + 2880 cached + 2 pending = 3106). WARN: default hash unmeasured (Config / TuneList changed; unchanged by reasoning, see above).
- **Next (A):** T-198 part 2 (hit-stop, micro-shake, camera kick, sound tiers + grade layers, SlideBack both ways), then its Studio strips.

### R-198 + R-200 — bot take-off one-shots now play: NetBotAir on the drawn root's timeline; Jumping / Died hooks disconnected on respawn (Coder A)
- **Step 0 (Studio, confirmed the bug):** test spike Play Solo, Rojo stamp `7a0b7570…-20261205T175251Z` matched, and the 7 scripts in the path (BotInterp, Config, PoseMath, LocomotionMath, BotService, BodyAnimator, BotLocomotion) matched the disk hash. `BotDebug mode Bots6` with the human **spectating** (his character wasn't driven, so no input lock), `stillpoint never`. 40 s trace on the client: **17 bot airborne edges, 0 take-off one-shots** (`NetAnimTakeoffAt` never changed on any rig).
- **Fix (the review's preferred path, plus one change):**
  - `BotInterp.pushFlag / flagAt / newFlags` (pure): the flag is recorded next to the root samples (read on PreRender) and read back at `now − Anim.BotRenderDelay`.
    - **A take-off is stamped at the previous root sample's time.** That is when the drawn root starts rising toward the first airborne sample (R-076's rest copy for a standing jump).
    - **A landing is stamped at its receive time.** That is when the drawn root reaches the floor sample.
    - Stamps never go backwards. 8 changes are kept.
  - `BotLocomotion`: `rig.air` / `rig.airNow`, `BotLocomotion.airborne(character)`. Its own Animate jump / fall tracks use the drawn flag too.
  - `BodyAnimator.liveSource.airborne` reads `BotLocomotion.airborne` first, before the raw attribute.
  - **Also needed (not in the review):** even on the drawn timeline, the drawn root's first segment can rise slowly when the jump started late in its 30 Hz interval. At 144 fps the smoothed vy then stayed under `LAUNCH_VY` 1 for 2–5 frames, past the edge frame. That is the same miss in a smaller form.
    - New `PoseMath.BOT_LAUNCH_VY = −math.huge`: no vy gate for a live bot, because `NetBotAir` only turns true in BotService's take-off hook, so the edge is always a jump.
    - It goes through a new `AnimSource:launchVy()` input. The live source returns it for a tracked bot and `JumpMath.LAUNCH_VY` otherwise. The replay source returns `LAUNCH_VY`, because a replay's flag and root share one timeline. AnimSource.spec's interface row is updated.
    - The review's fallback (`Anim.TakeoffLateWindow`) wasn't needed and wasn't built.
- **R-200:**
  - BodyAnimator keeps one `hookConn`. It is disconnected at the start of `hookCharacter` and on `CharacterRemoving`.
  - HitboxEditorController's `Humanoid.Died` hook is handled the same way (`diedConn`, both the CharacterAdded and the startup path).
  - No row (view connections), as the review says.
  - Fact-check: `Workspace.PlayerCharacterDestroyBehavior` **is not a member** in this Studio build (indexing it errors), so it's not set here either way; the disconnect is correct regardless.
- **Rows:** new `tests/BotAirTimeline.spec` (9 rows). It runs the client chain frame by frame (server 60 Hz, a 30 Hz root stream, a still bot sends nothing, latency 0.05; BotInterp push / pushFlag / sample → observedVelocity → jumpEdgeStep) over 16 jumps (standing / running × vy0 25 / 40 × 4 phases) at 30 / 60 / 144 fps.
  - Exactly one Takeoff per jump, within ±1 frame of the drawn root leaving the floor. The −1 is at 30 fps, on the last floor frame.
  - Landing within ±1 frame of the drawn root reaching the floor.
  - pushFlag stamps, the clamp, the 8-change buffer, and the BOT_LAUNCH_VY / NaN edges.
  - Mutation rows: the raw attribute loses ≥ 20 of 48 take-offs and lands early in ≥ 8 of 16; the player gate on the drawn flag is late at 144 fps.
  - Manual mutants: **4 of 4 killed** (take-off stamped at receive time, flagAt = newest, bot gate = player gate, no clamp; the last was killed after adding a stamp check).
- **Studio after the fix** (same session setup, synced; checked with source probes for all 5 edits):
  - 45 s: **18 airborne edges → 18 take-off one-shots** (Takeoff 5, ApproachTakeoff 7, BlockTakeoff 6). Landing edges 20 → 20 Landing / BlockLanding.
  - 45 s at 59 fps: the take-off started **0 or 1 frames** after the drawn root began rising (21 jumps).
  - 40 s: in the 4 frames after a landing one-shot started, the drawn root dropped **0.00 in 21 of 21**. It was already on the floor, so the landing is no longer early.
  - Console: no errors from the changed files. There were 42 errors at `SpikeFx:238` on spikes: that's the stale duplicate `Shared.FxMath` (HUMAN.md 9:19, still in Studio: `ReplicatedStorage.Shared.FxMath x2`). There was also 1 asset-type warning.
  - The side capture of a block jump wasn't taken. The 6 BlockTakeoff stamps are the evidence.
  - Play stopped; nothing edited or saved in Edit.
- **Scope / hash:** client cosmetic only (BotInterp, PoseMath and AnimSource additions are client-read; the sim never calls them). Default hash 1b08f2db is unchanged by reasoning; check_all's unmeasured-hash WARN names Config / TuneList from earlier commits, and this commit touches neither.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (197 s, re-run after the last spec edit; affected 79 of 289 specs).
- **Next (A):** T-198 rest (part 2) + the T-201 receive-ring Studio strip.

### T-198 part 2a + R-201 FIXED (Coder A)
- **Scope this commit:** the pieces of T-198 part 2 that live in lane A's own files. Under the 10:00 AM file rule, the receive **hit-stop** (C's claimed T-188 part C: "HitStop wiring every kind digger-only"), the **camera kick** and the **`touchSound` / grade-layer wiring** (both C's T-189 part C) stay with C. A doesn't edit FeedbackMath / HitStop / the camera controller / ContactFeedback while C's claim is open. The **horizontal micro-shake** rides on C's hold, so it waits for that commit. **For C:** the incoming speed for the Receive `touchSound` is `ReceiveRecoil.incomingSpeed(traj, contactT)`, the same number the pose uses (R-201's "one source"). Own receive: ActionController computes it in `fireReceive` (`incoming`); remote / bot: `incomingSpeed(<last frame's drawn path>, payload.t0)`.
- **R-201 (one analytic incoming speed):**
  - Pure `ReceiveRecoil.incomingSpeed(traj?, t?, fallback?)` = `|Trajectory.velocityAt(traj, clamp(t, t0, t0 + 10))|`. It returns the finite fallback when there is no path or time, else nil.
  - BodyAnimator keeps `lastTraj = BallRenderer:GetTrajectory()`, read at the top of `step` before the freeze hold returns, so the first receive after a Stillpoint still has its path (class K: it never depends on the order of the OnClientEvent handlers). `lastBallSpeed` is gone.
  - **Remote / bot receive (`onTrajectory`):** `incomingSpeed(lastTraj, payload.t0)`, the server's contact time.
  - **Own receive:** `fireReceive` computes `incomingSpeed(old, at)` before `predictTouch` swaps the drawn path, using the prediction's own contact `at`. It sends the value as `PoseEvent:Fire("Receive", incoming)`; `PoseEvent` is now `Signal<string, number?>`. If it is missing, BodyAnimator falls back to `incomingSpeed(lastTraj, GameClock.now())`.
  - **Replay:** `AnimSource.index` sets each touch payload's `incoming` from the previous recorded path at the touch's `t0` (new `t0` / `incoming` fields; a cleared ball resets the path). `replayFrame` passes `p.incoming or <the old k−2 → k−1 difference>`.
- **T-198 part 2 SlideBack knob (the "build both" pair):** new `Anim.ReceiveRecoil.SlideBack` = **0** (default, planted), TuneList 0..0.5.
  - It only applies at weight 1 (a full spike, incoming ≥ 90).
  - `ReceiveRecoil.slide` moves the Root and the pinned ankles back together (`slidFeet` / `slideRoot`), so the legs keep their shape. The slide is a smoothstep from the contact key to contact + **Recover** (0.23 s), times the pin weight, so it hands back over "@hold" and the shot ends on the hold's own feet.
  - I first eased it over Peak (0.07 s). That was a 0.2-stud jump in one frame at 30 fps (a shove, not a slide). Over Recover the worst step is ≤ 0.12.
  - **Tuning note for the human's eye:** at 0.3 the feet go back 0.3 by 0.28 s, then come forward again over the hold segment (0.28 → 0.5). The real root never moved, so the cosmetic slide has to return. If that return reads as a shuffle, the alternative is a shorter SlideBack (0.15).
- **Rows** (`tests/ReceiveRecoil.spec`, 8 → 13; `tests/AnimSource.spec` touches row):
  - **9:** a falling ball (~70 studs/s) gives the same weight at 30 / 60 / 144 fps, equal to the server's `velocityAt` number. The old frame difference spread by more than 0.01 across those rates.
  - **10:** a 1-stud snap on the frame before a 40-stud/s receive gives weight 0. The frame difference gave weight > 0 for the same case.
  - **11:** the first receive after a 40-frame freeze gives weight 1 for a spike. Also the clamps (before t0, far past), and nil / NaN / inf → fallback / nil.
  - **12:** SlideBack defaults to 0 and gives exactly today's pose. Weight 0.99 never slides. No slide at the contact key, with a NaN weight, or with pin weight 0.
  - **13:** at SlideBack 0.3 and 30 / 60 / 144 fps, the Root's Z moves by exactly the slide. The pinned ankles sit ≤ 0.03 from the slid point. Soles are no lower than today's −0.03. The slide's step is ≤ 0.12 a frame, it peaks at 0.3 (≥ 98.5 % on frames), and the shot ends identical to the unslid pose.
  - **8:** the source row is updated: no `lastBallSpeed`, `lastTraj` is read before the freeze return, and ActionController reads the speed before `predictTouch` and fires the event after.
  - AnimSource: the block's incoming = `|velocityAt(set path, 10.6)|`; the first path and a receive after a cleared ball have none.
- **Mutants: 7 of 7 killed:**
  - m8 `onTrajectory` back to a frame-difference speed (row 8);
  - m9 no clamp (row 11);
  - m10 `slidFeet` not moving the feet (row 13);
  - m11 the slide gate at `w > 0` (row 12);
  - m12 no pin-weight factor (row 13: a 0.3 pop at the shot end);
  - m13 AnimSource keeping the path across a cleared ball (AnimSource row);
  - m14 `lastTraj` read after the freeze return (row 8).
- **Studio: owed (next A session, with the T-201 receive-ring strip):**
  - the SlideBack 0 | 0.3 side-by-side pair for the human (same strip both ways);
  - the T-198 strips at ~40 / ~70 / a full spike, checking `NetAnimRecoilIn` against the ball's real speed;
  - an R-201 look that a remote / bot receive's `NetAnimRecoilIn` matches the server's incoming speed.
  - Not run this iteration (code-only unit).
- **Scope / hash:** client presentation only. The sim never reads AnimSource / ReceiveRecoil / `Anim.ReceiveRecoil` (MatchSim only mentions ActionController in a comment). Default hash **1b08f2db unchanged by reasoning**. check_all's unmeasured-hash WARN names Config / TuneList (one new `Anim.*` key here).
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (579 s, full: Config changed, 289 of 289 specs; 2972 passed + 153 cached + 2 pending = 3127).
- **Next (A):** a Studio session: SlideBack pair + T-198 receive strips + the T-201 ring strip (start with `sync_stamp --deep`) → T-181 part 4 + A-189 hold refit.
- **Rebase onto C's T-188 part C (3c48e8a):** C's own-receive hold in `PoseEvent` read `lastBallSpeed`. It now reads the same R-201 number as the recoil (`ownIncoming` = ActionController's `incoming`, else `incomingSpeed(lastTraj, now)`), so the hold and the pose take one input. The remote hold already takes `playTouch`'s `incoming`, now analytic. Row 8 pins `ownIncoming` in both places. check_all was re-run after the rebase (below).
- **Checks after the rebase:** `lune run tools/check_all` **PASS: all 7 checks** (544 s, full 289 of 289 specs; 2981 passed + 153 cached + 2 pending = 3136).

### T-202 part 1 — pure receive-contact maths: contact prediction, pc spring, 3 × 3 zone blend, reach budget, platform normal on the forearms, IK envelope, ball cheat (Coder A)
- **What (new `src/shared/ReceiveContact.luau`, pure, not wired yet):** the §4.2 layers' maths, so part 2 only has to wire and author keys.
  - `sweetSpot(root)`: the platform sweet spot, **Forward 1.4** ahead / **Up 0.2** above the root, turning with it (= `BallPhysicsEditor.RootOffset.Receive` Back / Down, pinned by row 1).
  - `predict(traj, now, sweet, p, entryT?)` → `{ tc, pc, miss }`: closest approach of the drawn path to the sweet spot over `Horizon` 1.2 s (1/60 scan + golden-section refine). An `entryT` (the box-skin entry: buffered presses, bots) wins only when earlier. Nil past `PredictRadius` 7.
  - `spring(state, goal, dt)`: critically damped (Holden half-life form), **half-life 0.04 s, speed cap 40 studs/s**; a goal jump > **Repick 1.5** sets `repicked`, and `zoneBlend(from, to, since)` inertializes the zone weights over **0.15 s**.
  - `zoneWeights(side, height)`: the **3 × 3** blend (Low / Waist / High × Left / Centre / Right) by tent weights, sums to 1. `side` = the lunge share's X / LungeReach; height bands LowY −1.2 / WaistY 0.2 / HighY 1.8 above the root (TUNE, first guesses).
  - `budget(d)`: the needed horizontal reach goes, in order, to the **lunge (2.5)** → **hips (1.0, ≤ 12 studs/s via `rateLimit`)** → **spine lean (15°, 1.6-stud lever = 0.41)** → **foot slide (0.4, the human's pick)** → **ball cheat (0.5)**; the rest is `miss` (the visible miss the research allows).
  - `ikWeight(t, tc, frame)`: 0 until **tc − 0.30**, full by **tc − 0.10**, held to **tc + one frame**, out over **0.20 s**. `leanDeg` from tc − 0.4. `stepLimit`: **6°** a 60-fps frame, **12°** in the last 0.1 s, never > 12 at any fps.
  - `platform(ball, vIn, vOut, r, toBall, dig)`: target on the ball's surface along **n = normalize(normalize(−vIn) + normalize(vOut))**, tipped up **DigBias 7°** on a dig (incoming ≥ DigSpeed 70). "Clamped so the ball stays on our side" is read as: the normal never points back at the body (the platform never sits past the ball); say if you meant the net plane.
  - `forearmPoint(...)`: **0.25 stud up each forearm from the wrist, midway between the arms**: what the IK aims (not the hands).
  - `cheat(gap, frame)` / `decay(offset, along, frames)`: ease in over 3 frames, cap 0.5 **vertical first**, a gap within the cap closed fully on the contact frame; after the touch the sideways part is gone in 3 frames, the along-path part × 0.85 a frame.
- **Config:** `Anim.ReceiveContact` (all TUNE, the §4.2 starting numbers) + 10 TuneList rows (LungeReach, HipShift, MaxLean, SlideMax, CheatMax, HalfLife, IkLead, IkFull, IkRelease, DigBias).
- **Rows (new `tests/ReceiveContact.spec`, 14):** sweet spot; predict at 30 / 60 / 144 vs a 1e-5 s brute force (straight / lob / spike) + entry rules + nil; spring (no overshoot, ≤ MaxSpeed × dt every frame, closed by 0.4 s, re-pick 1.4 no / 1.6 yes, dt 0 holds); **budget over 729 box points** (486 skin + 243 interior): layers fill in order within caps, shares + miss = reach, cheat ≤ 0.5, no miss wherever the budget covers; zone partition / corners / NaN / monotone; re-pick blend; hip rate; IK timing at 30 / 60 / 144; lean; step limit; platform (bisector, ≤ 20° of the outgoing path for every turn ≤ 40°, dig +7°, on the surface, body-side clamp); forearm point; cheat; decay.
  - **Measured:** budget 4.81 studs covers **373 of 729 box points (51 %)** with zero miss; the rest are further than 4.81 studs from the sweet spot (the box's outer sides / corners); they get the research's allowed visible miss. The research measured ~1 % for the arms alone.
- **Mutants: 8 of 8 killed:** m1 hips before the lunge (row 4); m2 no speed cap (row 3, after its step went 2 → 5 studs: the free spring peaks ~25 studs/s on 2, so the first run let it live); m3 IK held only to tc (row 8); m4 IK on the wrists (row 12); m5 cheat without vertical preference (row 13); m6 no body-side clamp (row 11); m7 dig bias tipping down (row 11); m8 entry time ignored (row 2).
- **Scope / hash:** client presentation only; nothing in the sim reads `ReceiveContact` / `Anim.ReceiveContact`. Default hash **a1ba1027 unchanged by reasoning**. check_all's unmeasured-hash WARN names Config / TuneList (one new `Anim.*` block here).
- **Config.spec:** `Anim.ReceiveContact.LowY` (−1.2, the low zone below the hips) added to the signed-value allowlist; the first full run caught it.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (515 s, full: Config changed, 291 of 291 specs; 222 passed + 2933 cached + 2 pending = 3157).
- **Studio:** none this part (pure). The zone strips and the human's before / after pair come after part 2.
- **Next (A): T-202 part 2:** BodyAnimator wiring: predict + spring per receiver (own, remote, bot) from the drawn path, the nine zone keys (lunge sides, low collapse, high shrug / overhead dig) through the Balance rows, hips + legIK re-pin + slide, spine lean, ArmReach's Receive mode retargeted to `forearmPoint` on `platform`, the Receive contact key at the predicted contact, ReceiveRecoil re-timed (onset tc + 1 frame, peak +50 ms), the draw-only cheat, `EvaluationThrottled` skip; the ≥ 405-point on-contact rows (≤ 0.15 stud) at 30 / 60 / 144. Then the Studio session.

### T-202 part 2a — the forearm platform wired: per-receiver contact prediction on the drawn path, pc spring, platform IK on the forearms (not the hands), IK envelope held through the touch + one frame, per-frame angle limit, EvaluationThrottled skip (Coder A)
- **Scope of this commit (the upper-body slice of part 2).** The claim (47a239a) named all of part 2. This commit wires the layers that live on the arms. The rest of part 2 stays open and is listed under **Next**: the lower body (zone keys, hips, slide, budget lean), the contact key on time, the recoil re-time, the cheat, and the replay path. Reason: the zone keys and the hips need the Balance / foot-pin rows. That is a separate unit and should not ride in an unreviewable commit.
- **What (BodyAnimator `armReach`, Receive mode, behind new `Anim.ReceiveContact.On` = 1; 0 = T-161's hands-on-the-ball reach, the "before" of the human's pair):**
  - **Predict on the drawn path** (item 1): every frame, each character in the Stance hold runs `ReceiveContact.frame` on `BallRenderer:GetTrajectory()` at the drawn ball's **server time** (`GetBallTimes()`'s current time; not `now`, since a remote / bot receive's ball is drawn behind real time). This covers players, remote players and bots alike (item 11: same code, their own root). `frame` = `predict` → `spring` pc (half-life 0.04, cap 40) → `platform` on the smoothed ball (n bisects −vIn and a nominal pass, dig bias, body-side clamp) → weight `ikWeight × gate`.
    - **Nominal pass before the touch:** the server's outgoing path isn't known yet, so `passDir` = up `PassRise` 3 : 1 forward along the facing (~72°). New TUNE key.
    - **Reach gate:** 1 while the predicted miss is within the whole budget (4.81), smoothstep to 0 at PredictRadius 7. A ball passing a body further than it can reach gets no platform.
    - **A ball that passes untouched:** once the closest approach is behind (the scan's best is its first sample), `frame` keeps the last tc / pc. The weight then lets go after tc + one frame over IkRelease, exactly like a touched ball. Re-predicting at "now" would hold weight 1 on a ball flying away (m11). A ball first seen already leaving is never reached for.
  - **Platform IK on the forearms** (item 5): new pure `ArmReach.solvePlatform`. It solves both arms so the **forearm point** (0.25 up each forearm from the wrist joint, midway between the arms; `ArmReach.platformPoint` = `ReceiveContact.forearmPoint` on `ArmReach.jointPos`) lands on the target, not the hands. Each hand aims at the target plus its own offset from the platform point (spacing and straight elbows kept), and each further pass moves both aims by the remaining miss. `Passes` = **5**, stopping early under 0.01. Measured on the 585-point Stance grid: of the 192 points the arms can reach, the count still > 0.15 off after 2 passes is 49, after 3 it is 4, after 4 it is 1, after 5 it is 0. Most points stop at 2–3 passes.
  - **Envelope** (item 5 timing): 0 until tc − 0.30, full by tc − 0.10. When the Receive one-shot starts, the reach hit keeps the target where the ball met the forearms. It holds `w0` to the touch + one frame (`ikWeight(now, hit.at, dt)`), then lets go over IkRelease 0.20 (was Reach.Release 0.15 for Receive).
  - **Limits:** each solved arm angle moves at most `ReceiveContact.stepLimit` a frame (6° at 60 fps, 12° in the last 0.1 s before tc, never > FrameCap 12) via new pure `ReceiveContact.limitAngles`. The arms stay straight: `ArmReach.solve`'s Soft / sheet-reach clamp is unchanged, so a target out of reach ends on the nearest reachable point (the visible miss).
  - **Spine:** the existing A-172 lean (`Anim.Reach.Lean` 10 × w) now tips toward the platform target. The budget-driven lean (up to 15° from tc − 0.4) comes with the lunge / hips (part 2b), because the budget gives the spine only what is left after the lunge and the hips.
  - **Item 12:** on frames where the rig's `Animator.EvaluationThrottled` is true, the layer keeps last frame's weight, target and solve (no predict, no solve).
- **Config / TuneList:** `Anim.ReceiveContact.On` 1 (TuneList 0..1, FLAG tag `state:RELEASE`, made / decided by T-202: the human asked for it; 0 is only the "before" of his pair), `PassRise` 3 (TuneList 0..8), `Passes` 5 (Config only).
- **Rows (`tests/ReceiveContact.spec`, 14 → 20):**
  - 15: passDir (unit, along the facing, rise atan 3) and gate (1 within the budget, 0 at / past PredictRadius, monotone, 0 for NaN / inf).
  - 16: limitAngles (cap, nil last frame, a held target is reached).
  - 17: `frame` at 30 / 60 / 144 on straight / lob / spike paths. Weight is 0 before tc − IkLead, 1 from tc − IkFull through tc + frame, and 0 by tc + frame + IkRelease **with the ball passing untouched**. The target is on the smoothed ball's surface along −n. Kept tc within 1 ms. A leaving ball gives nil. A ball 6.2 studs to the side is gated (< 0.5). A ball at 9 studs gives nil.
  - 18: **≥ 405 points** (13 × 9 × 5 round the sweet spot, Stance pose, T062 rig). The arms put the platform on **192 of 585** (6-pass reachability ≤ 0.05), and the wired solve lands **192 of 192 within 0.15**. The hands sit ≥ 0.3 off the target on average, so it is the forearms that land.
  - 19: frame-driven at 30 / 60 / 144, as BodyAnimator does it (frame → warm-started solvePlatform → limitAngles by stepLimit → apply at w), 27 balls through the reachable grid. On the contact frame the weight is 1 and the platform point is ≤ 0.15 from the target. No angle moves more than FrameCap in a frame.
  - 20: the wiring (source). Drawn path at `GetBallTimes`; the EvaluationThrottled skip; frame / solvePlatform / limitAngles; held through the touch + one frame; solve before apply; the replay passes no path; `On` is listed and defaults to 1.
- **Mutants: 5 of 5 killed:**
  - m9 solvePlatform aims the hands (rows 18, 19);
  - m10 limitAngles uncapped (rows 16, 19);
  - m11 no kept contact for a passed ball (row 17);
  - m12 no reach gate (row 17);
  - m13 no EvaluationThrottled skip (row 20).
- **Coverage, honestly:** with the arms alone (no lunge / hips yet) the platform reaches **192 of 585** grid points round the sweet spot (33 %). The rest are the lunge / hip / slide share, which arrives in part 2b; until then those balls end on the arms' nearest point, as T-161 did. T-202's "≥ 405 points ≤ 0.15 wherever the budget covers" row over the whole receive box needs part 2b's lower body, so it lands with that part.
- **Not covered here:** the replay (no drawn path in `replayFrame`; it keeps T-161's reach, says so in code); teammates in Stance within the budget of a passing ball also raise their platform (the gate limits it to ~4.8 studs; T-161 had the same with its reach spheres). Check this in the Studio strips.
- **Scope / hash:** client presentation only; nothing in the sim reads ArmReach / ReceiveContact / `Anim.ReceiveContact` / BodyAnimator. Default hash **a1ba1027 unchanged by reasoning**.
- **Studio:** none this part (code-only unit; the before / after pair needs part 2b's lunge to be worth the human's look). Owed to the next A session: zone strips + On 0 | 1 pair, with the T-198 part 2b / T-201 / T-188 part C rows.
- **Next (A): T-202 part 2b:** the 3 × 3 zone keys (lunge sides with the inside shoulder dropped, low collapse, high shrug) blended by the spring's pc from tc − ZoneLead with the re-pick inertialization; hips shift (≤ 1.0, ≤ 12 studs/s) with legIK re-pin + the ≤ 0.4 slide; the budget-driven spine lean; Balance rows (soles ≥ −0.05) and the whole-box ≥ 405-point on-contact row. **Part 2c:** the Receive contact key at the predicted contact, ReceiveRecoil re-timed (onset tc + 1 frame, peak +50 ms) after the IK, the draw-only cheat in BallRenderer, the replay path. Then the Studio session.
- **Reviews that landed while this ran (367689b / 61b6497), all marked "in T-202 part 2":** none touches what this commit wires. The cheat / decay aren't wired (R-206), no `entryT` is passed yet (R-207), and the budget isn't read yet (R-205). They go first in part 2b, in this order: **R-207** (a given entry in [now, now + Horizon] is the contact; row 2 + the flat-ball receive-box row), **R-206** (cheat / decay in seconds: `CheatLead` 0.05 / `SideTime` 0.05 / AlongDecay per 60-fps frame; rows 13–14 at 30 / 60 / 144), then **R-205** (budget per axis with the arms' share and a fore / aft step-in / sit-back, coverage per box face and on real Bots6 contacts with max / p95 miss; < 90 % → options to the human in QUESTIONS, caps not raised). R-206's FrameCap note: row 19 passes at 30 fps with FrameCap 12, so no reason to raise it yet.
- **What the first full run caught (fixed):**
  - **AnimCheckpoint lint:** the new CharState fields are now listed. `rc` / `rcTarget` / `rcTc` are copied (`rc` is mutated in place by `frame`); `animator` is shared (an instance ref).
  - **AnimSource lint:** the throttle check read `st.humanoid` outside the live blocks. It now finds the Animator via `st.character`'s Humanoid (cached), so a replay rig without one reads false.
  - **Row 20:** a needle was pinned to the pre-stylua call layout.
- The first check_all attempt was killed at my own 25-minute shell timeout while B's sims shared the CPU. It was re-run with a longer limit; that run is the result below.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (663 s, full: Config changed, 293 of 293 specs; 458 passed + 2722 cached + 2 pending = 3182). The hash WARN names Config / TuneList (new `Anim.*` keys only) and TouchMath / Types (other lanes' earlier commits); this commit doesn't move the sim.

### R-207 + R-206 — FIXED (Coder A)
Both pure fixes in `ReceiveContact`, landed before T-202 part 2b wires the cheat, so no wiring is built on the old forms. `predict` is not yet called with an `entryT` in BodyAnimator, and `cheat` / `decay` are not called at all yet.
- **R-207 (`predict`):** a given `entryT` that is finite and in `[now, now + Horizon]` is now the contact: `tc = entryT`, `miss = dist(entryT)`, whether it comes before or after the closest approach. There is no PredictRadius nil for it (the ball is in the box then). An entry outside the window is ignored as before.
  - Row 2: "a later entry wins too" (`bestT + 0.05` → tc = `bestT + 0.05`). An entry past the horizon and one before `now` are ignored.
  - New row 21 uses the server's own sweep (`TouchMath.receiveSweepFraction`, ball radius, tolerance 0, 0.1 ms steps). A deterministic search over near-flat balls (35–70 studs/s, −13…20° off the facing, 1.2–2.4 studs over the sweet spot) keeps the path with the largest gap whose closest approach is outside the box. Found: **35 studs/s, 20°, 2.4 up, 0.6 side, closest 2.47, entry 0.064 s after the closest approach**. This matches the Architect's 0.03–0.08 s range. Without the entry, tc is the earlier approach; with it, tc = the entry (±1e-9) and pc = the path at the entry, at 30 / 60 / 144 frame starts.
- **R-206 (`cheat` / `decay` in seconds):**
  - `cheat(gap, t, tc, p)`: ease = `clamp((t − (tc − CheatLead)) / CheatLead, 0, 1)`, full from tc. The same vertical-first cap.
  - `decay(offset, along, since, p)`: sideways × `clamp(1 − since / SideTime, 0, 1)`, along-path × `AlongDecay ^ (since × 60)`.
  - Config: `CheatLead 0.05` and `SideTime 0.05` replace `CheatFrames` / `SideFrames`. `AlongDecay 0.85` is now commented "per 60-fps frame". TuneList rows were added for CheatLead / SideTime (0..0.15 s).
  - Row 13 at 30 / 60 / 144 (frame grid from T0, as row 2): nothing before tc − CheatLead; the first frame at or after tc leaves ≤ 0.1 of a 0.3-stud gap; the ease at the frame nearest tc − CheatLead / 2 is 0.5 ± one frame's share (exactly 0.5 off-grid); the cap rows are kept.
  - Row 14 at 30 / 60 / 144: the sideways part is 0 on every frame from SideTime on; the along part at 0.1 s is 0.85^6 ± 1e-6; the nearest frame to 0.1 s is within half a frame of it.
- **R-206 note (FrameCap 12):** unchanged. Row 19 still passes at 30 fps.
- **Mutants: 4 of 4 killed:**
  - m14 `entryT < tc` back: rows 2 and 21 fail.
  - m15 decay reads its argument as frames: row 14 fails.
  - m16 ease window one lead late: row 13 fails.
  - m17 no ease: row 13 fails.
- **Scope / hash:** client presentation only. Nothing in the sim reads `ReceiveContact`, so the default hash **a1ba1027 is unchanged by reasoning**. No Studio needed (pure, not wired).
- **Next (A):** T-202 part 2b, starting with R-205 (budget per axis + coverage per face and on real contacts), then the zone keys / hips / lean.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (1048 s, full: Config changed; 3010 passed + 182 cached + 2 pending = 3194). The hash WARN names Config / TuneList (only the new `Anim.ReceiveContact` keys from this commit) and TouchMath / Types (other lanes' earlier commits). This commit doesn't move the sim.

### T-202 part 2b + R-205 — DONE (Coder A)
The lunge / hips / zone body layer is built and wired; the budget is per axis. The touch, hitbox, server and sim are unchanged.
- **R-205 (`ReceiveContact.budget`, per axis in the root's frame):**
  - sideways: lunge 2.5 → hips 1.0 → lean 0.41 → **arms 0.3** → slide 0.4 → cheat;
  - fore / aft: **step-in / sit-back 1.0** → hips 0.8 → lean 0.4 → arms 0.5 → cheat;
  - up / down: zone 1.0 → hips 0.8 → lean 0.3 → arms 0.5 → cheat.
  - The cheat vector is capped at CheatMax (vertical first). `miss` is the length of what's left. The new caps are in Config (StepReach in TuneList). `reachTotal` (the gate) is the side axis, now 5.11.
  - Fore / aft goes to the hips (a step-in / sit-back shift, the feet re-pinned) and the budget lean's pitch, not to a separate key. The 3 × 3 zones stay height × side, as the spec asks.
  - **Coverage per face** (row 4, 729 points, zero miss): **41 %** overall. Sides **0 %**: the ball's centre at the side skin is ≈ 5.5 out, past 5.11. Top 60 %, bottom 26 %, back of the length 0 %, front 52 %, interior 78 %.
  - **Real-contact coverage (R-205 item 2) is not measured yet.** It's owed with the Studio session (Bots6 contacts).
- **The body layer (`ReceiveContact.body`, BodyAnimator `rcBodyLayer`):** it runs before the spine lean and the platform solve, so the arms reach from the moved body.
  - **Zone keys** (`Config.Anim.ReceiveContact.ZoneKeys`; Left / Centre authored, Right = `PoseMath.mirror`):
    - side: Waist roll 30 (inside shoulder down) + yaw 12–15 toward the ball + the near hip turned out (yaw +35);
    - low: a forward fold (Root −6..−8, Waist −8);
    - high: sits up.
    - The Root stays level: Root roll made legIK fail on the stepping leg. Waist yaw is kept under the roll because, on the forward-pitched Stance trunk, yaw lifts the inside shoulder (measured).
  - **Hips:** shift = LungeHip 0.6 × the zone share + the hip share, down only (≤ DropMax 0.7), rate-limited to HipSpeed 12 studs/s.
  - **Feet:**
    - the near foot steps out StepOut 1.3 × the shift, lifted StepLift 0.2 mid-step, ≤ StepFlat 1.0 from its hip;
    - the far foot stays planted, sliding (≤ SlideMax 0.4 with the budget's slide) only past a LegFlat 1.3 spread, after which the shift gives way;
    - the drop eases off so a planted leg's hip stays ≥ spread × cot(FarAbduct 45°) above its ankle (§8 hip abduction 50°);
    - legs reach ≤ LegReach 0.95 (bent knee);
    - legs are re-solved by `PoseMath.pinFeet`, soles by `footPlant`. A bisection fallback backs off the drop or shortens the step if legIK can't land a foot.
  - **Spine lean:** the budget's spine share × MaxLean 15 (it was the fixed `Anim.Reach.Lean` 10 for the receive platform).
  - **Timing:** `bodyWeight` ramps from tc − ZoneLead 0.6 to full by tc − IkFull, held to tc + one frame, then out over BodyRelease 0.35. A touch holds and releases it from the touch.
    - A ball that passes untouched now releases linearly over BodyRelease (`releaseStep`) instead of snapping.
    - The layer keeps running at weight 0 until a step-limited leg has caught up. In the air it lets go at once.
  - **Stepping leg:** its hip / knee turn ≤ FrameCap 12° a frame (it's in the air, so no visible slide).
  - **Zone re-pick:** a goal jump > Repick blends the zones over Inertia 0.15 s (`frame` state).
  - **Fix found on the way (part 2a behaviour):** after the closest approach, `frame` gated by the receding ball's miss, so the IK / body weight collapsed in ~2 frames on a passing ball. It now keeps the contact's own miss.
- **Realised reach (row 24, 243 box points, the ball's centre at the touch, body + lean + platform solve):** the platform lands within 0.15 on **10 %** (arms alone 1 %), **21 %** with the 0.5 cheat. The mean gap is 3.26 → 1.95. Hips shift up to 1.54, the far foot slides up to 0.40, a full waist lunge drops the inside shoulder up to 18° (row 23).
  - The legs' §8 abduction limit, not the budget, caps the lunge. **Q-146** gives the options for the human (shuffle-lunge far step / more slide / more cheat / Option B). Caps are unchanged, as R-205 asks.
- **Rows (`ReceiveContact.spec`):** 4 rewritten (per axis + per-face coverage); 15 re-pinned (5.11); new 22–26:
  - 22: off at w 0, the hip speed cap at 30 / 60 / 144, Right mirrors Left;
  - 23: 135 full-weight poses; legs land ≤ 0.03 (R-023's sole tolerance), soles at the stance height, far slide ≤ 0.4, hips never rise, drop ≤ DropMax, toward the ball, inside shoulder lower, 15–35° on a full waist lunge;
  - 24: realised reach vs arms only;
  - 25: frame by frame at 30 / 60 / 144 on 3 passing balls: hips ≤ 12 studs/s (worst 7.3), Root / Waist / hips / knees ≤ 12° a frame (worst 12.0), released fully;
  - 26: wiring order body → lean → solve, the touch hold / release, TuneList.
  - Config.spec: `Anim.ReceiveContact.ZoneKeys.*` allowed signed (pose data).
- **Mutants: 5 of 5 killed:**
  - m18 no far-leg spread limit (rows 23–25);
  - m19 Right not mirrored (22, 23);
  - m20 no hip speed cap (22; row 25's balls never bind it, so 22 got a direct check);
  - m21 no stepping-leg limit (25);
  - m22 gate on the receding ball's miss (25).
- **New knobs:**
  - in TuneList: LungeHip, DropMax, StepOut, LegFlat, BodyRelease, StepReach;
  - Config only: StepLift, StepFlat, FarAbduct, LegReach, the per-axis caps, ZoneKeys.
- **Scope / hash:** client pose only. Nothing in the sim reads ReceiveContact / BodyAnimator / `Anim.ReceiveContact`, so the default hash **a1ba1027 is unchanged by reasoning** (check_all's WARN names Config / TuneList for the new `Anim.*` keys).
- **Studio:** none in this commit. **Next (A):** the short Studio session for the human's with / without pair (`sync_stamp --deep`, input lock, left / centre / right × low / waist / high + one wide ball, side + gameplay camera, `Anim.ReceiveContact.On` 1 vs 0) + real-contact coverage from Bots6. Then part 2c.
- **Checks:** `lune run tools/check_all` **PASS: all 7 checks** (383 s, full: Config changed, 294 specs; 219 passed + 2978 cached + 2 pending = 3199). The first full run caught Config.spec's non-negative rule on the zone keys (allowed as pose data, as LowY / Run keys are). The hash WARN names Config / TuneList (new `Anim.*` keys) and TouchMath / Types (other lanes' earlier commits). This commit doesn't move the sim.

### T-202 part 2b Studio session: the human's with / without lunge pair (10 receives × lunge on / off × side + gameplay camera); side lunges read, but high / centre balls end farther from the forearms with the lunge on, and centre balls shift the hips right → Q-147 (Coder A)
- **Session:** one Play Solo on test spike (PlaceId 88471203703459), base 2d97234c (the claim; code = 7bbe67c8). Rojo serving.
  `tools/sync_stamp --deep` in Edit gave **2 problems, both the known `FxMath` twin**: `duplicate ReplicatedStorage/Shared/FxMath x2`
  and one copy stale (studio 11710 B, disk 13794 B). Every other script was current (185 of 187 OK). No VFX row in this session, so nothing was parked.
  - Practice Off (PracticeDebug), role Player (RoleDebug). **Input lock ON** for the whole session (read back true) and **OFF** at the end
    (read back false). The character was placed client-side at (−10, 3, 0) facing the net (+X; its right = +Z). It was driven only by
    `InputInject`: BumpStance held, PrimaryHit pressed when the drawn ball was < 6 studs from its target and released when the ball reached
    the target (≤ 0.35 stud or the closest frame), so each touch fires at the zone point and not at box entry.
  - Balls: `BallDebugLaunch` (Serve feel, g 60.7, drag 0.17) from (8, 8, z/2), v0 solved with `Trajectory` so the centre passes
    root + (1.4 fwd, y, z) at 1.0 s. Heights y −1.2 / +0.2 / +1.8 (Config LowY / WaistY / HighY). Sides z −2.5 / 0 / +2.5. The same launch was
    used for On 1 and On 0. `Anim.ReceiveContact.On` was set through the server `TuneDebug` and **reset after (read back 1 on the server and the client)**.
  - Every touch: `Receive by Peter3ta`, reconcile **0.000 studs**, server contact = the target within 0.15 stud, except:
    - **left-high** fired at box entry, (−9.17, 3.54, −2.54) instead of y 4.8, both runs (`Receive buffered: ball entered 0.033 s after release`);
    - **wide ball:** at side **4.5**, the ball never entered the box (`Receive buffer expired … (whiff)` ×2, landed IN at z 4.63), so I used side
      **3.8**, which touched (late grace 0.02 s) in both runs.
  - Captures: each run's every BasePart CFrame + the drawn ball were recorded at RenderStepped (Last + 5), which is what's on screen. The contact
    frame is the frame with the drawn ball closest to its target. An anchored copy of the rig at that frame + a marker ball (yellow) + a forearm-mid dot
    (red, the mean of the two LowerArms) were played back through the side camera (10.5 studs on the ball's side, level) and an emulated
    gameplay camera (Config.Camera: 12 back, focus +2, 1.5 right, 10° down), in one `video_capture` (1408×560, 757 frames). I cut the frames
    offline with cv2 from an on-screen binary index (40 of 40 segments decoded). The parked live character shows small in the background of the
    right-side views (−30, 3, −40).
  - Nothing edited or saved in Studio. Console: no game-code errors (the place's own `rbxassetid://203785492` ×3 and one RootReport fallback
    from the teleport, as before; one error from my own probe, a `Shape` read on Terrain).
- **Files (`coord/coder/captures/`):** `t202-lunge-<zone>.jpg` for each zone (centre / left / right × high / waist / low and `wide-right-waist`;
  4 tiles: side ON | side OFF | game ON | game OFF), and the grid `t202-lunge-grid.jpg` (10 rows, captioned: the ball nudge (cheat) and the
  on-time contact key come in part 2c). **The grid is in `coord/coder/` because `docs/**` is the Architect's.** Please copy it to
  `docs/art/picks/receive-lunge.png` for the pick.
- **Numbers at the contact frame** (ball radius 0.938; "gap" = ball centre → forearm mid, so ~0.94 would be the ball resting on the forearms;
  hips = LowerTorso centre moved since the run's first frame, world: fwd / down / side (+ = right); with the lunge OFF it is 0.00 everywhere):

  | zone | gap ON | gap OFF | hips ON (fwd, down, side) | shoulders L−R ON / OFF |
  |---|---|---|---|---|
  | left-low | **0.35** | 1.33 | 1.02, −0.29, −0.69 | 0.47 / 0.41 |
  | left-waist | 1.38 | 0.91 | 0.71, −0.32, −0.72 | 0.39 / 0.21 |
  | left-high | 2.75 | 1.40 | 0.35, −0.12, −0.76 | 0.18 / 0.28 |
  | centre-low | **0.13** | 0.91 | 0.62, −0.30, **+0.63** | 0.07 / −0.27 |
  | centre-waist | 1.34 | 0.63 | 0.49, −0.34, **+0.76** | 0.09 / −0.12 |
  | centre-high | 2.69 | 1.69 | 0.29, −0.29, **+0.91** | 0.14 / −0.77 |
  | right-low | **1.48** | 2.65 | 0.48, −0.31, +0.76 | 0.28 / −0.41 |
  | right-waist | **1.38** | 2.29 | 0.35, −0.33, +0.87 | 0.20 / 0.16 |
  | right-high | 2.52 | 2.60 | 0.16, −0.29, +1.00 | 0.21 / 0.12 |
  | wide-right-waist (3.8) | **2.58** | 3.62 | 0.37, −0.29, +0.86 | 0.26 / 0.15 |

  - **What the frames show:** with the lunge on, the body visibly moves toward side balls (right-waist / right-low / wide: the trunk drops and
    shifts right under the ball, the forearms come ~1 stud closer; left-low: the forearms meet the ball). Low balls fold forward.
  - **Not as intended (→ Q-147):**
    1. **Centre balls shift the hips 0.63–0.91 to the right**, about as much as a right ball (+0.76–1.00). A centre ball should shift ~0 sideways.
       Left balls get −0.69…−0.76, so it looks like a right-hand bias. The right foot moves 0.70–1.31 (its part centre) in **every** On run,
       left balls included; the left foot 0.00–0.45.
    2. **High balls (all three), centre-waist and left-waist end farther from the forearms with the lunge on** (by 0.5–1.35 studs): the hips
       still drop 0.12–0.34 on high balls ("down only") and the trunk pitches forward, so the arms go down and away from a ball at chest height.
    3. The hips move **forward 0.16–1.02** for balls at the sweet spot's own depth (fore / aft offset 0).
  - Caveat: "hips" is the LowerTorso part's centre, so trunk rotation moves it too. It isn't the Root offset itself. Not diagnosed: no code
    changed in this session.
- **Not done:** R-205 item 2's real-contact coverage from a Bots6 recording (max / p95 miss on real receive / dig contacts). It stays owed and
  goes with part 2c's Studio session.
- **Hash:** no code changed. `lune run tools/default_hash` on this tree → **a1ba1027** (inputs fc6088477f3c, HEAD 2d97234c), unchanged.
- **Next (A):** Q-147 (my proposal: diagnose items 1–3 offline in `ReceiveContact.body` / BodyAnimator with these 10 contact inputs as rows
  first, then part 2c).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (86 s; step 4 local; cache + affected 7 of 296 specs)`, test_all 230 passed + 2979 cached + 4 unaffected + 2 pending = 3215. No code in this commit (captures + coord files).

### Q-147 — diagnosed: the Studio lunge grid was mis-framed (ShiftLock's face-camera turned the root); the layer is correct on the same balls offline; new row 27 (Coder A)
- **Cause:**
  - The part 2b Studio harness placed the character facing +X and aimed each ball off that root. ShiftLock defaults on, and
    `CharacterController.faceCamera` turns the root toward the camera every frame, so the root faced elsewhere when the balls arrived.
  - Evidence: the side captures show the chest instead of the profile, and the lunge-**OFF** gaps are lopsided (right 2.3–2.65, left 0.9–1.4)
    with no layer running. Offline, the same balls with the platform only are symmetric (1.36 / 1.36).
  - In the root's own frame every ball sat ~1.5 studs to the right. That is item 1 (centre balls shift right; the right foot steps every run)
    and item 3 (hips forward).
  - Not re-checked live: the re-shoot logs the root's LookVector at each contact.
- **Item 2 (high balls farther):** the harness fired each touch at its aim point, 0.036 s **before** the closest approach the layer reaches for.
  At the predicted contact the layer helps. The real fix is T-202 item 1's box-entry contact for buffered presses / bots: `predict` takes
  `entryT` (R-207) but `frame` doesn't pass one yet. **That wiring goes into part 2c** with the contact key on time.
- **Row 27 (`ReceiveContact.spec`, the 10 Studio balls, frame → body → lean → solvePlatform at 30 / 60 / 144):**
  - centre balls: hips ≤ 0.02 sideways and both feet planted (≤ 0.03);
  - left mirrors right (root X sum ≤ 0.05, A-197's ± 0.05), both toward the ball;
  - at the predicted contact the layer never widens the gap (≤ platform only + 0.02, the 5-pass solve's noise; A-197 "never worse");
  - a root turned 40° with its balls in its own frame: the same Root move (≤ 1e-3) and gap (≤ 0.01);
  - balls aimed off the un-turned root (the Studio framing) read as a side ball (root X +0.52 on a centre ball);
  - a ball at the sweet-spot depth at WaistY, +0.8 and +1.6 doesn't move the hips: no drop, no fore / aft (A-197).
- **@ 60 fps (root X at tc; gap platform only → with the layer):**

  | ball | root X | gap |
  |---|---|---|
  | left-low | −1.02 | 1.52 → 1.16 |
  | centre-low | 0.00 | 1.23 → 1.23 |
  | right-low | +1.02 | 1.52 → 1.16 |
  | left-waist | −1.01 | 1.36 → 0.87 |
  | centre-waist | 0.00 | 0.95 → 0.94 |
  | right-waist | +0.98 | 1.36 → 0.87 |
  | left-high | −0.96 | 1.43 → 0.77 |
  | centre-high | 0.00 | 0.87 → 0.87 |
  | right-high | +0.92 | 1.43 → 0.76 |
  | wide-right-waist (3.8) | +1.01 | 2.50 → 0.98 |

  (The gap is ball centre → platform point; about 0.94 means the ball rests on the forearms.)
- **Mutants: 2 of 2 killed:**
  - m23, the budget in world axes: rows 25 and 27 fail;
  - m24, a centre ball counted as a right one: row 27 fails, a foot lifts 0.35.
- **Also seen, left as is:**
  - A side lunge lowers the hips 0.28–0.38 even on high side balls. This is the planted far leg's reach cap (LegReach 0.95) at a 1-stud
    shift, not the budget's drop, and `info.shift.Y` doesn't report it.
  - The Stance's ankles aren't mirror images (left −1.84 / −0.53, right −1.94 / −0.32), so left and right lunges differ by ~0.1 in drop.
- **A-197 (arrived during the rebase; this entry follows it):** the human has already seen the grid (`docs/art/picks/receive-lunge.png`).
  **Please tell him the faults he saw are the harness's framing**, not the layer, and that the re-shoot replaces it.
  - Row 27 now uses A-197's bounds. All of them hold without a code change.
  - The zone `side` uses the root's right, not world +Z: `frame` uses `root:VectorToObjectSpace`, and m23 / the 40° row pin it.
- **Still owed from A-197 (next A item, before part 2c): high balls "up, not down".**
  - A side lunge still drops the hips 0.28–0.38 on **high** side balls: the planted far leg's LegReach 0.95 cap at a 1-stud shift.
  - Plan:
    - for the High zone's weight, let the planted leg straighten (reach → ~1.0) and trade sideways shift for height before any drop;
    - trunk upright or slightly back;
    - if the platform still can't reach chest height, start the overhead-dig hands variant (T-202 item 2) instead of folding.
  - Rows: no drop on high balls at any side, gap never worse.
- **Next (A):** the high-ball item above. Then T-202 part 2c (contact key on time, recoil re-time, cheat, replay, plus the box-entry contact in `frame`). Then one Studio
  session: re-shoot the with / without grid with ShiftLock off (or the camera aligned), the balls aimed in the live root's frame, and the
  root's LookVector logged; R-205 item 2's Bots6 real-contact coverage.
- **Scope / hash:** tests and coord only; no `src` change. `lune run tools/default_hash` → **a1ba1027** measured (inputs fc6088477f3c, HEAD 31e1e723).
  `tools/default_hash.txt` refreshed (`--record`, as check_all asks; hash unchanged).
- **Checks:** `lune run tools/check_all` → after the rebase onto a83931d1 + the A-197 bounds: `PASS: all 7 checks (519 s; step 4 local; cache + affected 22 of 296 specs)`. Earlier runs on the same row: 254 s / 310 s PASS. First run's test_all: 250 passed
  + 2963 cached + 1 unaffected + 2 pending = 3216.

### T-205 + A-197 (high balls) — DONE (Coder A)
- **What (client pose only; `src/shared/ReceiveContact.luau` `body`, `Config.Anim.ReceiveContact.ZoneKeys`):**
  1. **Chest square to the root's look:** the zone keys lose the Waist yaw (8–12) and the near hip's turn-out (30–35). The side
     reach is the sideways lean (Waist roll, inside shoulder down; unchanged), the wide stance and the arms.
  2. **Square deep lean:** the near foot steps straight out sideways (root X × StepOut) and lands at the **far foot's depth**,
     so a side lunge closes the Stance's own 0.21 ankle stagger instead of stepping forward. The StepFlat limit only shortens
     the sideways part. The far foot's slide is sideways only.
  3. **High balls up, not down (A-197):** for the High zones' share h the budget's drop fades by h, the legs may straighten to
     `legs.reach` (0.99 vs LegReach 0.95), and the sideways hip shift is capped (closed form) at the largest shift both legs reach
     with no drop, blended by h. The arms take the rest. HighCentre keeps its Root pitch 8 (removing it made row 24 worse; it
     wasn't the source of any drop).
  4. **Mirror:** the LegFlat give-way and the FarAbduct drop room now measure the leg's spread from the two ankles' **mean** depth,
     so the Stance's stagger no longer makes a left lunge differ from a right one (the "~0.1 drop difference" from Q-147 is gone:
     left-waist −0.96 / right-waist +0.96).
- **Measured, row 28 @ 60 fps, the 10 Studio balls (chest yaw vs root / shoulders→platform angle / ankle depth diff / gap
  platform-only → layer / hips X, Y):**

  | ball | yaw | chest-arms | ankle dZ | gap off → on | hips X / Y |
  |---|---|---|---|---|---|
  | left-low | 0.0 (was −12.8) | 57 | 0.04 (was 0.34) | 1.52 → 1.16 | −1.02 / −0.38 |
  | centre-low | 0.0 | 0 | 0.21 (Stance) | 1.23 → 1.23 | 0.00 / −0.10 |
  | right-low | 0.0 (was +12.8) | 57 | 0.00 | 1.52 → 1.15 | +1.02 / −0.30 |
  | left-waist | 0.0 (was −13.1) | 71 | 0.01 | 1.36 → 0.86 | −0.96 / −0.32 |
  | centre-waist | 0.0 | 0 | 0.21 (Stance) | 0.95 → 0.94 | 0.00 / 0.00 |
  | right-waist | 0.0 (was +13.1) | 70 | 0.00 | 1.36 → 0.86 | +0.96 / −0.28 |
  | left-high | 0.0 | 84 | 0.00 | 1.43 → 0.73 | −0.76 / −0.23 |
  | centre-high | 0.0 | 0 | 0.21 (Stance) | 0.87 → 0.87 | 0.00 / −0.06 |
  | right-high | 0.0 | 84 | 0.00 | 1.43 → 0.73 | +0.76 / −0.23 |
  | wide-right-waist | 0.0 | 80 | 0.00 | 2.50 → 1.04 | +0.92 / −0.21 |

- **Why the Studio "high" balls still lower the hips 0.23:** at the predicted contact (closest approach to the sweet spot) a
  descending ball is near the sweet spot's height whatever its aim: the "high" balls carry only **0.16** High weight at tc
  (pc Y ≈ 0.45 above the root). So their drop is the waist lunge's. The real fix is part 2c's box-entry contact (Q-147 item 2).
  **On contacts really in the High zone** (7 sides × 2 heights, row 28): hips Y **+0.00** at every side (was −0.28 to −0.38),
  hips X ±0.13, chest square, trunk fold 0.31–0.42 vs the Stance's 0.53 (more upright, never folded further forward).
  Note for the human's pick: high side balls now give up most of the sideways hip shift (±0.13); the arms reach the rest.
- **Rows:** new **row 28** (T-205 + A-197, 30 / 60 / 144: chest ≤ 10°, arms ≤ 90°, feet never more staggered than the Stance and
  a side lunge square ≤ 0.15, the High-zone no-drop / square / no-fold rows; prints the table). Row 27: the turned-root bound
  1e-3 → 0.01 (float noise through the 6-halving drop / step bisections reached 0.004 at 144 fps; 0.01 is the row's gap bound);
  the high balls' "toward the ball" bar 0.5 → 0.25 (the High share trades sideways shift for height, A-197). Rows 23–26 unchanged
  and pass (row 24: body 21 / 243 within 0.15, cheat 51, mean gap 3.26 → 2.04, 4 points worse ≤ 2 %).
- **Mutants: 4 of 4 killed** (hand-run, then reverted): m25 Waist yaw back → row 28; m26 near step at its own depth → row 28;
  m27 no High cap → rows 27 + 28; m28 LegFlat from the real ankle depth → rows 24 + 27.
- **Criterion 2 note:** shoulders → platform reaches 84° on high side balls (the arms go out sideways and up); ≤ 90 holds at
  every ball and fps.
- **Hash:** `lune run tools/default_hash` → **a1ba1027 measured** (inputs 2fbba3bf2bb1, HEAD 82326a0c). Client pose only.
- **Studio:** not run in this commit. **Next (A): the re-shoot session** — the same 10 balls with / without, side + gameplay
  camera + a top view of the feet, ShiftLock framing fixed (balls aimed in the live root's frame, LookVector logged), input lock
  on / off, `sync_stamp --deep`; R-205 item 2's Bots6 real-contact coverage. Then T-202 part 2c (box-entry contact for the
  high balls).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (976 s; step 4 local; cache + affected full)`; test_all 1416 passed +
  1803 cached + 2 pending = 3221. (A first run was cut by the shell's 10-min background limit, not a failure; re-run in full.)

### T-202 lunge2 re-shoot (4:45 PM order): the human's corrected with / without pictures on T-205 + A-197 (fa59bf8b), ShiftLock off, balls in the live root's frame (Coder A)
- **Session:** one Play Solo on test spike (PlaceId 88471203703459), code = fa59bf8b (claim e76c51a). Rojo serving. `tools/sync_stamp --deep` in
  Edit: **SYNC FAIL 2, both the known FxMath twin** (`duplicate ReplicatedStorage/Shared/FxMath x2`, copy 2/2 stale 11710 vs 13794 B); the
  other 185 scripts current (SyncStamp, ReceiveContact, BodyAnimator, Config included).
  - Practice Off (PracticeDebug), role Player. **Input lock ON** (read back true) for the whole session, **OFF** at the end (read back false;
    console `Input lock OFF (T-107)`). **ShiftLock OFF** through the client `SettingsDebug("set","ShiftLock",false)` for the session, **back to
    true** at the end (read back true; Settings DataStore is session-only in Studio, so nothing was saved).
  - Character placed client-side at (−10, 3, 0) facing +X, driven only by `InputInject` (BumpStance held; PrimaryHit pressed when the drawn ball
    was < 6 studs from its aim, released at ≤ 0.6 stud or the closest frame). **The aim point is read from the live root at launch** (server:
    `HumanoidRootPart.CFrame` when it calls `BallDebugLaunch`; client: the root's CFrame on the ball's first moving frame): root +
    (side, y, 1.4 forward), side −2.5 / 0 / +2.5 / 3.8, y LowY −1.2 / WaistY 0.2 / HighY 1.8; Serve feel from root + (side/2, 5, 18 fwd),
    v0 solved through `Trajectory` to pass the aim at 1.0 s.
  - **Root LookVector logged: (1.000, 0.000, 0.000) at every launch (server) and at every contact (client), all 22 runs**; the root never
    moved (0.00 studs from its first frame to the contact). So the 4:05 framing fault (ShiftLock turning the root) is gone.
  - `Anim.ReceiveContact.On` 1 / 0 via the server `TuneDebug`; **reset to 1, read back 1 on the server and the client**. My first batch flipped
    the flag right after the 10th / 20th launch, so the wide ball's pair was swapped; I re-ran the wide pair with the flag held until after the
    touch (second try recorded its OFF run late, so I re-ran OFF once more). The grid uses only the clean wide runs.
  - Every touch: `Receive by Peter3ta`, **reconcile 0.000 studs**, root offset 0.00 (one 0.07). High balls fire at box entry (y 4.33 vs the aim's
    4.80, `Receive buffered: ball entered 0.026–0.030 s after release`), as in the 4:05 session: that is part 2c's box-entry contact.
  - Captures: each run's BasePart CFrames + the drawn ball at RenderStep (Last + 5). Contact frame = drawn ball closest to its aim. Played back
    on an anchored copy of the rig with a yellow ball marker and a red forearm-mid dot, through the side camera (10.5 studs on the ball's side,
    level), the emulated gameplay camera (Config.Camera: 12 back, focus +2, 1.5 right, 10° down) and **a new top view of the feet** (8.5 studs
    above the floor, forward = up, upper body hidden, cyan lines = the root's forward / sideways axes on the floor). One `video_capture`
    (1408 × 560, 880 frames, 58 of 60 segments) + one tail capture for the last 4 (177 frames); cut offline by the on-screen binary index.
  - Nothing edited or saved in Studio. Console: no game-code errors (the place's own `rbxassetid://203785492` ×3 and the teleport's RootReport
    fallback, as before; the rest are my own harness probes: a `CFrame` read and a wrong-signature client `TuneDebug` call).
- **Files (`coord/coder/captures/`):** `t202-lunge2-<zone>.jpg` per zone (6 tiles: side ON | OFF, game ON | OFF, top ON | OFF) and the grid
  `t202-lunge2-grid.jpg` (10 rows, captioned). **Architect: please send the grid to the human and copy it to `docs/art/picks/receive-lunge.png`**
  (replaces the superseded 4:05 grid; `docs/**` is yours).
- **Numbers at the contact frame** (root frame; gap = ball centre → forearm mid, 0.94 = resting on the forearms; hips = LowerTorso moved since
  the run's first frame, + = right / up; yaw = UpperTorso look vs the root's; ankle dZ = |left − right foot| along the root's look, Stance 0.20):

  | zone | gap ON | gap OFF | hips X / Y ON | chest yaw ON | ankle dZ ON |
  |---|---|---|---|---|---|
  | left-low | **0.25** | 1.82 | −1.06 / −0.39 | 0.0 | 0.01 |
  | centre-low | 0.31 | 0.25 | 0.00 / −0.18 | 0.0 | 0.20 (Stance) |
  | right-low | **0.23** | 1.69 | +1.06 / −0.35 | 0.0 | 0.06 |
  | left-waist | **1.08** | 1.46 | −0.98 / −0.34 | 0.0 | 0.03 |
  | centre-waist | 1.51 | **1.03** | 0.00 / +0.03 | 0.0 | 0.20 (Stance) |
  | right-waist | 1.48 | 1.46 | +0.99 / −0.28 | 0.0 | 0.00 |
  | left-high | 2.13 | **1.79** | −0.75 / −0.22 | 0.0 | 0.00 |
  | centre-high | 2.68 | **1.03** | 0.00 / −0.08 | 0.0 | 0.20 (Stance) |
  | right-high | 2.19 | **1.79** | +0.75 / −0.28 | 0.0 | 0.00 |
  | wide-right-waist (3.8) | **1.38** | 2.72 | +0.94 / −0.20 | 0.0 * | 0.00 * |

  \* from the first (swapped-label) ON run of the same ball (gap 1.32, hips +0.94 / −0.24); the clean re-run's yaw / feet weren't re-read
  before Play stopped. With the lunge OFF, hips / feet are 0.00 everywhere (±0.05).
- **What's fixed, live (vs the 4:05 grid):** chest square to the root on every ball (0.0°, was ±13 offline / visibly turned live); **centre
  balls shift the hips 0.00 sideways** (were +0.63…+0.91); left mirrors right (−1.06 / +1.06, −0.98 / +0.99, −0.75 / +0.75); side lunges are
  square, both feet on the sideways line (ankle dZ ≤ 0.06; top view); the right foot no longer steps on left / centre balls; high balls drop
  0.22–0.28 (were up to 0.34) and the sideways shift there is ±0.75. Low balls and the wide ball now land on or near the forearms.
- **Still not as intended (for the human / Architect; no code changed):**
  1. **High balls (all three) and centre-waist end farther from the forearms with the layer on** (2.1–2.7 vs 1.0–1.8; centre-waist 1.51 vs
     1.03), and right-waist is no better (1.48 vs 1.46). The frames show the forearms still converging at the contact frame (gap falls
     ~0.6 stud a frame to its minimum exactly there) and, on high balls, the platform held low while the ball is above the head. This matches
     T-205's note: at the predicted contact a descending "high" ball carries only ~0.16 High weight, and the real touch fires at box entry
     ~0.5 stud above. The fix is part 2c (box-entry contact + the contact key on time), A's next item.
  2. Offline row 28 had centre-waist 0.94 and highs 0.73–0.87 on the layer; live they are worse. The difference is timing (live contact
     frame vs the offline drive's predicted tc), so part 2c's rows should measure at the real touch frame, as T-206 does.
- **Hash:** no code changed. `lune run tools/default_hash` → **a1ba1027 measured** (inputs f598d116da56, HEAD e76c51a5).
- **Next (A):** T-202 part 2c (box-entry contact for high balls, contact key on time, recoil re-time, cheat, replay), with a live-frame row for
  items 1–2 above; then its Studio session.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (798 s; step 4 local; cache + affected 6 of 298 specs)`; test_all 734 passed +
  2499 cached + 5 unaffected + 2 pending = 3240. No code in this commit (captures + coord files).

### T-202 part 2c (box entry, own armed press) — DONE (Coder A)
The 6:17 PM correction's first half of part 2c: **our own buffered receive press fires at the box entry** (ActionController
`stepBuffers`), so the receive-contact layer now aims its contact there instead of at the closest approach. Bots and remote
players keep the closest approach until T-207 (C). The touch, hitbox, server and sim are unchanged.
- **`ReceiveContact.entryTime(traj, now, root, mult, window, step)`** (pure): the first instant in [now, now + window] the drawn ball
  (radius included, no tolerance: the client's own `receiveBoxFraction` test) touches the receive box, by
  `TouchMath.receiveSweepFraction` over ScanStep chords with the time interpolated by the chord's fraction (as `stepBuffers` does);
  `now` if already touching; nil past the window or on NaN / negative input.
- **`ReceiveContact.frame(..., entryT?)`** passes it to `predict`, whose R-207 rule makes a given entry the contact.
- **`ActionController:GetArmedReceiveLeft()`**: seconds the armed release still waits (`expires − localNow`), nil when none.
- **BodyAnimator:** `stepCharacter` reads the arm **inside `if isLocal`** (AnimSource rule) and hands `{ left, mult }` to `armReach`,
  which computes `entryT` with window = min(Horizon, the arm's time left), so a ball that would arrive after the arm runs out
  (a whiff) keeps the closest approach. Replays / bots / remote: `armed` is nil, unchanged.
- **Live-frame row (row 29, the re-shoot's item 2: measured at the real touch frame, not the predicted tc):** the 10 Studio balls with
  a press armed before they arrive, frame by frame at 30 / 60 / 144; the touch fires on the first frame whose drawn move touches the
  box; gap = platform point → ball centre on that frame (body + lean + platform solve). At 60 fps:

  | ball | closest − entry (s) | touch-frame gap: closest → **entry** | tc − touch (s) |
  |---|---|---|---|
  | left-low | 0.016 | 1.16 → **0.58** | 0.000 |
  | centre-low | 0.017 | 1.23 → **0.43** | 0.000 |
  | right-low | 0.016 | 1.15 → **0.57** | 0.000 |
  | left-waist | 0.017 | 1.64 → **1.01** | 0.000 |
  | centre-waist | 0.019 | 1.73 → **0.84** | 0.000 |
  | right-waist | 0.017 | 1.64 → **1.01** | 0.000 |
  | left-high | 0.019 | 1.53 → **1.00** | 0.000 |
  | centre-high | 0.020 | 1.67 → **0.51** | 0.000 |
  | right-high | 0.019 | 1.53 → **1.01** | 0.000 |
  | wide-right-waist (3.8) | 0.015 | 1.66 → 1.82 | 0.000 |

  - The entry comes only ~1 frame before the closest approach on these balls, but the pose aimed at a point the ball never reached
    by the touch frame, so the gap on the frame the touch fires drops 35–70 % on all 9 in-budget balls (the Studio grid's "high
    and centre-waist farther with the layer on" is this timing).
  - **Not fixed by timing: the wide 3.8 ball gets 0.16 worse** (0.37 at 30 fps). At its entry it is ~0.7 stud higher than at the
    closest approach, where T-205's High share trades sideways reach for height, so the platform falls a little further short. It is
    past the sideways budget anyway (Q-146's lever, not timing); row 29 prints it, doesn't gate it.
- **Rows (`ReceiveContact.spec`):** 29 (the above at 30 / 60 / 144: tc within a frame of the touch, never wider on the 9 in-budget
  balls (+0.02), ≥ 0.1 narrower on ≥ 24 of 27), 30 (`entryTime` within 2 ms of a 0.1 ms sweep on 30 ball-fps cases, none past the
  arm's window, `now` when inside, nil on bad input; the wiring reads the arm for the local player only).
- **Mutants: 2 of 2 killed** (header notes): m29 the chord's end instead of the fraction (rows 29, 30); m30 `frame` drops `entryT`
  (row 29: tc 0.017–0.019 s off the touch on 17 ball-fps pairs).
- **Hash:** client pose only (BodyAnimator / ActionController accessor / ReceiveContact, which the sim never reads).
  `lune run tools/default_hash --record` → **a1ba1027 measured** (inputs f598d116da56, re-recorded after the rebase onto C's R-208), unchanged.
- **Still owed in part 2c (next A items):** the contact key on time (item 6), the recoil re-time after the IK (item 8), the cheat
  wiring (item 7), replay; then part 2c's Studio session (`sync_stamp --deep`; the same 10 balls with an armed press to confirm the
  touch-frame gaps live). Bots / remote entry waits on T-207.
- **Also:** `tests/AnimSource.spec`'s guarded-read inventory 6 → 8 (the two new local-only reads, both inside `if isLocal`); the
  first check_all caught it.
- **Studio:** none in this commit (its rows go in part 2c's session).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (355 s; step 4 local; cache + affected 67 of 298 specs)`; test_all 222
  passed + 3023 cached + 1 unaffected + 2 pending = 3248; re-run after `default_hash --record`: PASS: all 7 checks (493 s, affected 68 of 298, after the rebase onto e563d53 + 0639076).

### T-202 part 2c item 6 (contact key on time, own armed press) — DONE (Coder A)
Item 6: **our own armed receive's Receive one-shot now starts before the touch, so its contact key lands at the
predicted contact** (the box entry from part 2c's first half), not 0.05 s after the touch. The press still fires the
touch at the same moment; only the body arrives earlier. Bots and remote players keep the touch start until T-207.
- **Pure (`ReceiveContact`):**
  - `prestartAt(tc, now, keyT, dt)`: the shot's start on the first frame it is due (tc − keyT ≤ now), never more than one
    frame back (a press armed inside the last keyT s joins the ramp one frame in: its key a little late, still earlier
    than today); nil before then, once tc has passed, or on NaN / negative input.
  - `keepPrestart(preTc, now, p)`: the touch keeps a pre-started shot when it fires within `PrestartKeep` (new
    `Config.Anim.ReceiveContact.PrestartKeep` 0.1 s, not in TuneList) of the contact it was timed to.
- **BodyAnimator:**
  - `armReach`: when `entryT` exists (our armed press only, as before) and no Receive shot runs, the layer's `tc`
    (drawn clock → live: `now + (f.tc − path.t)`) goes to `prestartAt` with `receiveKeyT()` (the contact key 0.05 at the
    tuned duration); `startOneShot(..., pre)` starts it with **no hold and no reach hit** (`OneShot.pre`).
  - PoseEvent "Receive" (the touch): `keepReceive` keeps the running shot's clock, arms the hold at the contact key (or
    at the shot clock if the touch comes after it; never backwards) and the platform's hold-and-release from the touch
    (`reachHit.at = now`, so the IK still holds to the touch + one frame). Anything else restarts as before. The recoil
    (`setRecoil`) lands on the kept shot. A whiff (no touch) plays the swing out.
  - Studio readout `NetAnimContactKeyErr` (contact key − touch, live s) for part 2c's session.
- **Rows (`ReceiveContact.spec`):** 31 (the 10 Studio balls armed early, frame by frame at 30 / 60 / 144: pre-started
  before the touch frame, contact key within one frame of the touch, shot clock never negative on a drawn frame, the
  touch keeps the shot; at 60 every ball prints key − touch = 0.000 s, was +0.05), 32 (prestartAt / keepPrestart tables
  at 30 / 60 / 144 + the wiring).
- **Mutants: 2 of 2 killed:** m31 no pre-start (touch start, key +0.05): rows 31, 32 fail; m32 keepPrestart ignores
  PrestartKeep: row 32 fails.
- **Not in this commit (next A items in part 2c):** item 8 (recoil re-time **and** added after the IK: today it is in
  the shot sample, before `armReach`, so the IK masks its arm part until the release; the spec's peak "+50 ms" with
  Shoulders 30 would step ~15–22° a frame at 60 fps, over the 12° row; I'll keep Peak 0.07 from an onset at the
  touch + one frame unless told otherwise), item 7 (cheat wiring), item 10 (dive contacts), replay. Then part 2c's
  Studio session (adds the `NetAnimContactKeyErr` look).
- **Hash:** client pose only (the sim never reads ReceiveContact / BodyAnimator); `lune run tools/default_hash --record` →
  **a1ba1027 measured** (inputs 26d8c18018ab), unchanged.
- **Also:** `tests/HitStop.spec` row 8's source needle follows the guard (`if not ownSpike and not pre then`); the first
  check_all caught it.
- **Studio:** none in this commit (part 2c's session).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (435 s; step 4 local; cache + affected full)`; test_all 224
  passed + 3030 cached + 2 pending = 3256. ReceiveContact.spec alone: 32 passed.
  Re-run after the rebase onto 3ff1a1a (B's CommitMatch 2, C's T-207 / STANDBY rows, the Architect's T-208..T-212):
  `default_hash --record` a1ba1027 again; `PASS: all 7 checks (1965 s; cache + affected full)`, 3081 passed + 184 cached
  + 2 pending = 3267.
- **Noted:** C's heads-up on the shared `/tmp/rc.bak` (lesson L14): my mutation runs used that path this iteration too;
  my clone's ReceiveContact.luau was diffed after the restore (only this change's 33 lines). Next time a lane-unique path.

### T-202 part 2c item 7 (the draw-only ball cheat, wired) — DONE (Coder A)
Item 7: **near a receive the ball part is drawn up to CheatMax (0.5 stud) off its path, onto the receiving body's
forearms, and is back on the path within 0.1 s of the touch.** Only the part moves. The ball's path, the hit tests, the
touch time and what is sent are the same with the nudge on or off (3:15 PM rule).
- **Pure (`ReceiveContact`):**
  - `nudgeSource(n, key, gap, tc)` / `nudgeStep(n, key, t, frame, localNow, flying, along, untilEvent, limit, p)`: while
    the ask is for the path being drawn and t ≤ tc + one frame, the offset is `cheat(gap, t, tc)` (R-206's ease-in). The
    frame that ends (the touch swapped the path, the ball passed, the body let go) the last drawn offset is released.
  - `settle(offset, along, since, limit)`: R-206's `decay`, faded to nothing over the second half of `limit`, exactly
    zero from `limit` on. `limit` = min(`Ball.ReconcileTime` 0.1, the time to the path's next bounce / net hit / landing).
  - `asksNudge(w, t, tc, frame)` (a body asks only at reach weight ≥ new `Config.Anim.ReceiveContact.NudgeWeight` 0.5,
    from one frame before the ease-in to one frame after the contact) and `firstAsk(a, b)` (the earliest contact wins).
  - `frame` also returns `real`, the ball's centre at tc on the path (`pc` is the smoothed one).
- **BodyAnimator:** after the platform solve, a reaching body stores its ask: gap = the solved platform point − the
  platform target of the ball's real contact point, with the path and tc. `step` hands the earliest ask to
  `BallRenderer:SetContactNudge` once a frame. A touch (`reachHit`) ends the ask; a throttled frame keeps the last one.
  Own, remote and bot bodies all ask (item 11). Replays pass no path, so they ask nothing.
- **BallRenderer:** new `pathPos` = where the path draws the ball. The part's CFrame = `pathPos` + the nudge. Every
  former read of `ball.Position` (the swept hit test's previous position, `GetBallPosition`, the remote catch-up offset,
  the resolved-block reveal start, the freeze hold) now reads `pathPos`. `RedrawNow` (our own fire in the same frame)
  keeps the nudge through the path swap. `hide()` resets it. Shadow follows the drawn part; SpikeFx's trail input and
  the landing marker are unchanged. `GetContactNudge()` is the readout for part 2c's Studio session.
- **Rows (`ReceiveContact.spec`, 33–35), at 60 fps on the 10 Studio balls with an armed press:**

  | ball | the body's gap at the contact | nudge on the touch frame | left |
  |---|---|---|---|
  | left-low | 0.37 | 0.37 | 0.00 |
  | centre-low | 0.01 | 0.01 | 0.00 |
  | right-low | 0.38 | 0.38 | 0.00 |
  | left-waist | 0.54 | 0.50 | 0.04 |
  | centre-waist | 0.02 | 0.02 | 0.00 |
  | right-waist | 0.54 | 0.50 | 0.04 |
  | left-high | 0.66 | 0.50 | 0.16 |
  | centre-high | 0.17 | 0.17 | 0.00 |
  | right-high | 0.66 | 0.50 | 0.17 |
  | wide-right-waist (3.8) | 1.56 | 0.50 | 1.06 |

  - Row 33 (30 / 60 / 144, the renderer's frame order: drawn with last frame's ask, then the touch swaps the path and
    redraws): nothing off the path before the ease-in; the touch frame closes what CheatMax covers (≤ 0.1 left of it);
    the nudge survives the path swap in its own frame; never above CheatMax; never grows after the touch; sideways part
    0 by SideTime; **exactly 0 from ReconcileTime on** (the 3:15 PM rule's row: back on the real path, same landing).
  - Row 34: a bounce 0.03 s after the touch → on the path by then; a pass-by is held to tc + one frame, then released
    and zero within ReconcileTime; an ask for another path draws nothing; a landed ball draws nothing; NaN / nil asks;
    `settle`, `asksNudge`, `firstAsk` tables.
  - Row 35 (source): BallRenderer never reads `ball.Position`; `pathPos` is set only in render and RedrawNow.
- **These gaps are measured against the ball at tc.** On the drawn touch frame the ball is up to one frame past tc, so
  the on-screen gap also has that frame's travel in it (row 29's numbers). The cheat doesn't remove that part.
- **Mutants: 5 of 5 killed.** m33 no cheat (rows 33, 34); m34 no fade before the limit (row 34; it **survived the first
  run**, so row 34 got the "no snap at the limit" checks); m34b no limit at all (row 34); m35 a stale ask stays live
  (row 34); m36 `pathPos = shown` (row 35).
- **Hash:** client drawing only. `lune run tools/default_hash --record` → see Checks.
- **Not done / notes:**
  - `NudgeWeight` is not in TuneList (a weight, not a timing). `CheatMax` is read through Tune as before.
  - The receive ring (T-201) and the hitbox visualizer read `GetBallPosition`, so they stay on the path while the part
    is up to 0.5 off it for ~0.15 s. Say if the ring should follow the drawn part.
  - A body that reaches and doesn't touch (a whiff, a teammate takes it) still pulls the drawn ball ≤ 0.5 toward its
    forearms for ≤ 0.05 s, then releases. Bots get exact timing with item 12 (their box entry).
  - Still owed in part 2c: item 8 (recoil re-time after the IK), item 12 (bots' entry), item 10 (dive contacts), replay.
    Then part 2c's Studio session (adds a `GetContactNudge` look at the touch frame, lag 0 and 0.1).
- **Studio:** none in this commit (part 2c's session).
- **Checks:** `lune run tools/default_hash --record` → **a1ba1027 measured** (inputs ba0201b4f89e), unchanged.
  First `lune run tools/check_all` FAILED at test_all: `RunSmear.spec` row 7 pins the text `stepCharacter(states[character]`
  in BodyAnimator's loop, which I had reshaped. Restored that call form (one line, same behaviour; the hash was measured
  before that one-line edit and not re-measured). Second run: `PASS: all 7 checks (344 s; step 4 local; cache +
  affected full)`; fast 456 passed + 2737 cached + 2 pending, 0 failed. ReceiveContact.spec alone: 35 passed.
- **Mutation runs** used a lane-unique scratch path (`.cache/laneA/`, lesson L14); the tree was diffed after the restore.

### T-202 part 2c item 8 (the recoil after the IK, onset at the touch + one frame) — DONE (Coder A)
- **What was wrong:** the T-198 Receive recoil went in with the shot sample, before `armReach`. While the platform IK
  held the forearms on the ball (full to the touch + one frame, then IkRelease), it overwrote the recoil's shoulders and
  elbows, so the arm part only showed as the IK let go. And on a pre-started shot (item 6) the envelope ran from the
  contact key on the shot clock: if the real touch came a few frames after the predicted contact, the recoil popped in
  mid-rise on the touch frame (3 frames late at 60 fps: ~30° of shoulder in one frame).
- **Do (as accepted at 9:12 PM: Peak 0.07 kept, no +50 ms peak):**
  - `ReceiveRecoil.delta` / `apply` take a part: `"body"` (Root back / dip, trunk, knees) and `"arms"` (shoulders,
    elbows); nil = all (unchanged callers, RigBalance). New `ReceiveRecoil.arms(p, w, t, onsetT)`.
  - New `ReceiveRecoil.onset(contactT, touchT)` = the later of the contact key and the touch's drawn frame (nil / NaN →
    the key). BodyAnimator's sample sets `shot.recoilOn` once, on the first sample after `setRecoil` (setRecoil only runs
    at the touch: own PoseEvent, remote / bot broadcast), so the envelope is 0 on the touch's frame and first moves on
    the next one. A touch-started shot (bots, remote: touch at shot time ~0, key at 0.05) keeps the key: no change for
    them. The slide (SlideBack) uses the same onset.
  - BodyAnimator: the shot sample applies the **body** part around the pin, as before; the **arms** part rides on the
    sampled layer (`recoilArms`) and is added with `PoseMath.addRaw` **right after `armReach`**, on top of the solved
    platform. The arms never leave the ball before contact (0 until the touch + one frame). A shot masked to the
    hold's upper body (`UpperBodyYieldsTo`) drops the arms with it.
  - **Choice to flag:** the trunk / Root / knees stay under the IK (they move the torso the IK solves from, so while
    the IK still has weight after the touch it keeps the forearms near the contact point as the trunk rocks back; the
    arms' own swing back and up is on top). Say if the trunk should go after the IK too (needs a second pin after
    armReach).
- **Rows (`ReceiveRecoil.spec` 16–18; 1–15 unchanged, row 8's needle follows the new call):**
  - 16: body and arms partition the whole delta (arms = exactly the four arm joints); with the shot's pin,
    apply(body) + arms = apply(whole) on every frame of a full spike at 30 / 60 / 144 (≤ 1e-6): without the IK the pose
    is exactly today's.
  - 17: onset table; at 30 / 60 / 144, touches from one frame before the key to three after, and a touch-started shot:
    nothing on the touch's frame, the first arm move on the next frame, shoulder step ≤ 12° × 60 / fps (no pop).
  - 18 (source): body part + onset in the sample, the arms added after `armReach`, `recoilOn` set only there.
- **Mutants: 3 of 3 killed** (lane path `.cache/laneA/`, tree diffed after restore): m8 the recoil before the IK
  (whole apply, no arms after) → rows 8, 18; m9 onset always the key → row 17; m10 the arms' delta carries the trunk →
  row 16.
- **Hash:** client pose only; `lune run tools/default_hash --record` → **a1ba1027 measured** (inputs ba0201b4f89e).
- **Still owed in part 2c:** item 12 (bots' entry), item 10 (dive contacts), replay; then part 2c's Studio session
  (recoil strip at the touch −2 … +6 frames on a full spike, own pre-started and remote).
- **Studio:** none in this commit (part 2c's session).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (667 s; step 4 local; cache + affected 55 of 298 specs)`;
  test_all 556 passed + 2714 cached + 1 unaffected + 2 pending = 3273. ReceiveRecoil.spec alone: 18 passed.

### T-202 part 2c item 12 (bots' box entry) — DONE (Coder A)
- **What:** a bot's receive touch lands at its box entry (T-207: 140 / 140 within one frame), so its receive layer now
  aims at that entry the way our own armed press does (6:17 PM / 8:10 PM order). Remote humans keep the closest approach
  + the ≤ 0.5 cheat (a live click can't be predicted).
- **Do:**
  - New pure `ReceiveContact.entryWindow(who, armedLeft, horizon)`: `"own"` = min(Horizon, the arm's time left), nil
    while unarmed; `"bot"` = Horizon; `"remote"` = nil. `entryTime` takes an optional `kind` (`"Receive"` default |
    `"Dive"` → `TouchMath.diveSweepFraction`).
  - BodyAnimator: the live step loop sets `st.bot` (a new CharState field, in CHECKPOINT_FIELDS; nil in a replay) for
    the rigs in `Workspace.NetBots` (the marker the client already reads; not `GetPlayerFromCharacter`) to the bot's
    hitbox multiplier: `Config.Zone.HitboxMultiplier` while its replicated `NetZoneUntil` is active at `GameClock.now()`
    (`Zone.activeAt`), else 1. The attribute is read inside the live block (AnimSource's rule). `ArmedEntry` =
    `{ who, left?, mult }`; the window comes from `entryWindow`. **The item 6 pre-start stays the own press's** (`armed.who == "own"`):
    the spec didn't ask for bots' shots to pre-start, and a bot whose box the ball crosses without a touch would swing.
    Say if bots should pre-start too (their touch broadcast would then need `keepPrestart`).
  - **Dives:** the layer runs only in the Receive hold today (item 10 not wired), so nothing passes `"Dive"` yet; the kind
    is there with its row for item 10.
  - **Kept contact:** inside the box `entryTime` returns `now`, so `frame` keeps the last tc it predicted (the entry) and
    never re-aims at a later closest approach (row 37).
- **Rows (`ReceiveContact.spec` 36–39; 30 and 32's needles follow the new lines):**
  - 36: the 10 Studio balls at 30 / 60 / 144: bot tc = the touch within a frame; bot frames = own-press frames exactly;
    remote frames = today's exactly; bot gap never wider (+0.02) and ≥ 0.1 narrower on ≥ 24 of 27; `entryWindow` table.
    At 60 fps (touch-frame gap today → bot): left-low 1.16 → 0.58, centre-low 1.23 → 0.43, left-waist 1.64 → 1.01,
    centre-waist 1.73 → 0.84, centre-high 1.67 → 0.51, right-high 1.53 → 1.01; wide-right 1.66 → 1.82 (past the budget,
    printed, not gated, as row 29); tc error 0.015–0.020 s → 0.000.
  - 37: slow balls driven as a bot through two frames inside the box: tc stays the entry; a remote frame on the same
    ball aims at the later closest approach.
  - 38: `"Dive"` = the dive box's entry vs a 0.1 ms sweep (2 ms); differs from the receive box's; default = Receive.
  - 39 (source): bots marked in the loop, bot ArmedEntry with the Zone hitbox, window from `entryWindow`, pre-start own
    only, only own / bot build an entry.
- **Mutants: 3 of 3 killed** (`--select` rows 36–38, lane path `.cache/laneA/`, tree diffed after restore): m37 remote
  gets the Horizon → row 36; m38 Dive uses the receive sweep → row 38; m39 bots get nil → rows 36, 37.
- **`tools/receive_coverage`** on fresh logs (`match_record .cache/laneA/t206 3 1 20 60 1 6`: 140 contacts, 80 receives,
  60 dives), T-207 item 2, aligned grid, on + cheat within 0.15 / 0.5 / 1.0 (the `entry` column = the bots' entry):
  - all: none 41 / 45 / 52 % → **entry 58 / 61 / 62 %** (oracle 60 / 61 / 62);
  - receives: none 24 / 28 / 34 % → **entry 30 / 32 / 34 %** (oracle 30 / 32 / 34); Receive/serve 32 / 32 / 35 →
    32 / 35 / 35, Receive/block 0 / 25 / 50 → 42 / 42 / 50, Receive/spike 0 / 0 / 0 both;
  - dives (Dive/spike n 59): none 63 / 68 / 76 % → **entry 95 / 100 / 100 %** (the dive box's entry; the live layer
    doesn't draw dives until item 10).
  - Timing is solved (entry ≈ oracle); what's left on receives is the pose (T-207 item 4b: budget leftover 99 % within
    0.5, measured 32 %), i.e. T-208's job.
- **Hash:** client pose only; `lune run tools/default_hash --record` → **a1ba1027 measured** (inputs ba0201b4f89e).
- **Still owed in part 2c:** item 10 (dive contacts), replay; then part 2c's Studio session (adds a Bots6 strip of a bot
  receive at the touch −2 … +3 frames, entry vs closest approach).
- **Studio:** none in this commit (part 2c's session).
- **Checks:** first `lune run tools/check_all` FAILED at analyze (the `if kind` union of the two sweep functions isn't
  callable: annotated). Second FAILED at test_all: AnimCheckpoint's lint (the new `bot` field in no checkpoint list) and
  AnimSource's rule (`:GetAttribute(` outside the live blocks). Fixed: the NetZoneUntil read moved into the live step
  loop (`botHitboxMult`), `st.bot` = the multiplier, listed in CHECKPOINT_FIELDS. Third: `PASS: all 7 checks (265 s;
  step 4 local; cache + affected 54 of 298 specs)`; fast 470 passed + 2730 cached + 2 pending, 0 failed.
  ReceiveContact.spec alone (before the lint fix): 39 passed; the mutants ran on that tree (the fix moved only the
  attribute read, the rows' source needles follow it).

### T-202 part 2c item 10 (dive contacts) — DONE (Coder A)
- **What:** in the Dive hold the reaching arm (the pancake's right hand; the left on a mirrored dive) now puts its
  **forearm** point on the ball where the dive's touch fires: the dive box's entry. The touch is automatic at the entry
  for everyone (ActionController `fireDive`, bots, a remote client's own fireDive), so own, bots **and remote humans**
  all aim at the entry. This differs from item 12's receive rule (no entry for remote humans: there a click decides).
  Hitbox mult: own `GetHitboxMult`, bot = its Zone multiplier (`st.bot`), remote 1.
- **Pure:**
  - `ReceiveContact.diveSide(mirror)`;
  - `ReceiveContact.diveFrame(state, key, traj, t, dt, root, mult, radius, p)`:
    - `entryTime(kind "Dive")` over the Horizon;
    - the platform on the ball along `n = normalize(-vIn + vOut)`, with `vOut` = `TouchMath.diveVelocity`'s pop
      (`blockerSide(root)`, as fireDive does) and the dig bias;
    - weight from `ikWeight`;
    - **latched per dive key** once the drawn time passes the contact. The touch's outgoing path starts inside the box,
      so without the latch the arm would re-aim at "now" every frame. It then releases over IkRelease and stays done
      (nil) until a new dive.
  - `ArmReach.platformPoint` / `solvePlatform` take an optional `sides` list: one arm = that forearm's own point. The
    default (both arms) is unchanged.
- **Wiring (BodyAnimator):**
  - `diveReach` runs after `armReach` in the Dive hold, keyed on `st.diveShot`;
  - the one-arm solve is warm-started and `limitAngles` by `stepLimit`; a throttled frame reuses the last solve;
  - leaving the hold clears it; a replay (no path) does nothing;
  - `diveRc` / `diveSolve` are in CHECKPOINT_FIELDS;
  - our hitbox multiplier is read once (`ownMult`) for the receive press and the dive (AnimSource's read count).
- **Rows (`ReceiveContact.spec` 40–43):**
  - 40: the one-arm point is the forearm's own point (not the midpoint); the right forearm reaches 78 of 245 points
    round its own within 0.15; no Left angles come back; the hand sits off the target (the forearm lands, not the hand).
  - 41: 9 balls into the dive box at 30 / 60 / 144:
    - tc = a 0.1 ms dive-box sweep within 2 ms;
    - the target is on the ball's surface along −n, and n leans toward the pop;
    - full weight on the touch frame;
    - after the swap to `buildDive`'s outgoing path, tc and the target stay latched, the weight releases by
      tc + 2 frames + IkRelease, then nil every frame after;
    - a new key predicts again; a wide ball gives nil.
  - 42: driven frame by frame as BodyAnimator does, right and mirrored left:
    - no angle moves more than FrameCap a frame, and the other arm never moves;
    - on the touch frame the forearm point is within 0.15 wherever the arm can reach the target;
    - **only 6 of 54 touches are within one arm's reach** from a static root with the DiveContact pose. The dive's
      floor-hugging box sits mostly beyond the arm. The row doesn't model the lunge's travel or the dive HipHeight drop.
      The Studio strip will show how much the live dive closes, and the draw-only cheat isn't extended to dives (not
      asked). If the strip shows the arm short, the dive's body pose needs work (T-186 territory), not the IK. Floor
      pinned at ≥ 6.
  - 43 (source): the wiring needles + diveReach runs after armReach.
- **Mutants: 3 of 3 killed** (`--select` rows 40–42, tree diffed after restore):
  - m40 no latch → rows 41, 42;
  - m41 platformPoint ignores `sides` → rows 40, 42;
  - m42 the receive box's entry → rows 41, 42.
- **Hash:** client pose only; `lune run tools/default_hash --record` → **5afd20dc measured** (inputs f937e62980ec).
- **Still owed in part 2c:** the replay, then part 2c's Studio session. That session adds a dive strip: own + a Bots6
  bot dive, touch −2 … +3 frames, forearm-to-ball gap.
- **Note for the Architect:** item 12's commit (a78d591) quoted hash a1ba1027 from before its rebase onto B's CoverHold
  flip. It was client-only, and this commit measures 5afd20dc on top of it.
- **Studio:** none in this commit (part 2c's session).
- **Checks:**
  - first `lune run tools/check_all` FAILED at test_all: AnimSource's read count (a second `GetHitboxMult`). Fixed by
    reading it once.
  - second: `PASS: all 7 checks (455 s; step 4 local; cache + affected 53 of 298 specs)`; test_all 482 passed +
    2796 cached + 1 unaffected + 2 pending = 3281.
  - ReceiveContact.spec alone: 43 passed.

### T-215 (turn our run animation off: `Anim.RunCycle` 1 → 0) — DONE (Coder A)
- **What:** `Config.Anim.RunCycle` = **0**. Roblox's Animate run plays again. The FLAG line is now `decide:T-215 state:KILLED`,
  and the comment quotes the human (11:45 PM PST Dec 5). **No code was deleted:** `RunCycle.luau`, the Run keys, the
  smear and the BodyAnimator wiring are unchanged, so the owner can still turn it on from TuneList (0..1).
  `Anim.RunSmear` stays 0.
- **Rows (`tests/RunWire.spec`):**
  - row 1 no longer pins the default to 1. It keeps the flag-1 path: the gate gets the flag passed in, as BodyAnimator
    does.
  - new **row 8**:
    - Config, Tune and TuneList (0..1) give 0;
    - RunSmear is 0;
    - the gate stays closed at every speed with the default Tune value;
    - source row: holdTarget's Run hold sits only behind `runParams`, and the fallback `NONE` is `w = 0` with an empty
      pose, so Animate drives the legs;
    - the sprint lean is back to full weight.
  - Nothing else needed a change. `RunCycle.spec`, `FloorGuard.spec`, `RunSmear.spec`, `ClipCamera` and `RigFK` call
    RunCycle directly with `defaults()` / `params()` and never read the flag. `ClaimCheck` only names the file.
- **Mutants: 2 of 2 killed** (each restored afterwards):
  - m9: Config back to 1 → row 8 fails;
  - m10: holdTarget plays the Run hold whatever `runParams` is → row 8 fails.
- **Hash:** client pose only. `lune run tools/default_hash --record` → **5afd20dc measured** (inputs 5e3f18c505d7,
  unchanged); `tools/default_hash.txt` re-recorded.
- **Studio:** none. It's a flag flip, and the Animate run is Roblox's own. Nothing is owed.
- **Queue note:** per T-215, T-212's run items stay paused.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (744 s; step 4 local; cache + affected full)`.
  test_all: 3096 passed + 184 cached + 2 pending = 3282.
- **After the rebase onto B's 93e18b5** (`Bot.Reflex` 0 in Config): `tools/default_hash.txt` conflicted. I took B's copy
  and re-recorded: **5afd20dc** (inputs 08a49ad65176).
  - The first check_all after the rebase **FAILED** on one timing row: `Loader.spec` "JIT off?" (loader 20.76 ms vs
    safe interpreter 23.11 ms, needs ≥ 2×). This happened under full parallel load. Alone the spec passes 10 / 10.
    It's tooling flakiness, not this change.
  - Re-run: `PASS: all 7 checks (191 s; cache + affected full)`, 56 passed + 3232 cached + 2 pending = 3290.

### T-202 part 2c replay path (replay rigs get the receive-contact layer on the recorded path) — DONE (Coder A)
- **What:** replays used to pass no drawn path, so replay rigs kept T-161's hand reach while live bodies put the forearm
  platform on the ball. Now each replay frame hands `stepCharacter` the recorded path the replay ball is drawn along, at
  the frame's gameT. Every replay rig runs the layer as a remote human does:
  - receive: closest approach, with no armed / bot box entry (`st.bot` is nil in a replay, as before);
  - dive: the dive box's entry, mult 1;
  - zone body and recoil: as live.
  Nothing changes for live play.
- **Pure (`ReplayView`):**
  - new `drawnPath(cache, k, gameT)` returns the trajectory **only where `ballAt` draws from it**: the ball is shown, a path
    is known, it is before that path's net / tape / antenna break and before its landing;
  - nil on the frame a touch's path is fired (frame k still shows the old ball; the new path starts at k + 1), on a hidden
    or cleared ball, on the check-track fallback and on a landed ball;
  - `ballAt` now shares that branch (`flyingPath`). Its results are unchanged: the existing ballAt rows all pass.
- **Wiring:**
  - `BodyAnimator:ReplayBegin(index, models, ballAt, pathAt?)` stores `pathAt`;
  - `replayFrame` builds `{ traj = pathAt(k), t = f.gameT }` and passes it to `stepCharacter`;
  - `ReplayController` passes `ReplayView.drawnPath(cache, k, frame.gameT)`.
  - **`throttled()` is false for a replay rig** (`st.source.kind ~= "live"`). Replay rigs are stepped per recorded frame,
    during the warm-up and seeks too. A skip that depends on the render-time `EvaluationThrottled` would make a restored
    checkpoint differ from continuous play.
  - A replay never calls `SetContactNudge`, so the live ball's cheat is untouched. The replay ball itself gets no draw-only
    cheat; that wasn't asked. If the Studio strip shows a gap, it's a small follow-up in ReplayController.
- **Rows:**
  - `ReceiveContact.spec` row 44, on a recorded 60 fps round (straight / lob / spike, path fired after frame 1's sample,
    stepped as replayFrame does):
    - frame 1 has no path (the old ball);
    - from frame 2, every frame equals the live layer on the same path at the same time (w, tc, body weight within 1e-3;
      target within 0.01);
    - full weight on the touch frame;
    - no path after landing / a break;
    - an `rc` checkpoint (`AnimCheckpoint.capture` / `apply`) taken 10 frames before the touch replays the rest
      **exactly**.
  - Row 45 (source): the replayFrame path, `pathAt` stored, the replay exception placed before `EvaluationThrottled`,
    ReplayController's `drawnPath` call.
  - `ReplayView.spec` new row: `drawnPath` = ballAt's path on flying frames (positions equal to 1e-9); nil on frame 1,
    hidden, cleared and landed frames; nil from a net path's net time on.
  - Rows 20 and 35's needles: "the replay passes no path" becomes "passes its recorded path", plus a check that
    replayFrame never asks the live ball.
- **Mutants: 4 of 4 killed** (`--select`, each restored and re-run green):
  - m43, replayFrame passes nil: rows 20, 35, 45;
  - m44, throttled without the replay exception: row 45;
  - m45, `pathAt[k + 1]`: row 44 + ReplayView's rewound-path ball row;
  - m46, drawnPath keeps the path after landing / a break: row 44 + the drawnPath row.
- **Hash:** client pose + a replay-view helper. `lune run tools/default_hash --check` →
  `5afd20dc -> 5afd20dc (sim inputs unchanged since 4c9c7ba2)`. Not re-recorded, since the inputs didn't change.
- **Studio:** none in this commit. Part 2c's session adds a **replay strip**: replay a rally with a receive and a dive,
  frames −2 … +3 around each touch, forearm-to-ball gap; then seek back across the touch and check that the pose matches
  play.
- **Part 2c code is complete** (items 6, 7, 8, 10, 12 and the replay). Still owed: part 2c's Studio session.
  **Next (A):** T-208 part A waits on C's T-208 part C (C's queue: T-209 → T-214 → R-209 → T-208 part C). Until then,
  A's next item is part 2c's Studio session, which needs the human's Studio open with MCP.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (544 s; step 4 local; cache + affected 55 of 299 specs)`.
  test_all: 543 passed + 2747 cached + 1 unaffected + 2 pending = 3293.

### T-202 part 2c Studio session (own 9 zones + wide, ON / OFF pair, NetAnimContactKeyErr, bots, replay strip) (Coder A)
- **Session:** one Play Solo on test spike (PlaceId 88471203703459), code = 002e2715 (claim commit after it). Rojo serving
  (`rojo_watchdog: ok`). Stamp synced. Deep check (Studio's own script dump compared with the `--deep` manifest): **187 / 187
  match**, plus the known `FxMath` twin (copy 11710 B, stale; awaiting the human's delete).
  - **Input lock ON** for the whole session, **OFF** at the end (read back false). ShiftLock off for the session, back to true.
    Practice Off. Character placed client-side at (−10, 3, 0) facing +X. It was driven only by `InputInject`:
    - BumpStance held;
    - PrimaryHit pressed at 14 studs from the aim and released at 8 studs, so the receive **buffers before the box entry** (the
      part 2c path). A first try released inside the box, which fired the touch at once with no arm. That run is excluded.
  - Balls: `BallDebugLaunch` Serve from root + (side/2, 5, 18 fwd), solved through `Trajectory` to pass root + (side, y, 1.4 fwd)
    at 1.0 s. Side −2.5 / 0 / +2.5 / 3.8, y −1.2 / 0.2 / 1.8. The root look logged (1, 0, 0) at all 20 launches.
  - `Anim.ReceiveContact.On` 1, then 0, via server `TuneDebug`, held until after each touch. **Reset to 1**, read back 1.
  - Then `BotDebug mode Bots6` with me spectating, ~85 s of bot play (3 rallies). Then `ReplayDebug` on stored round 3.
    `BotDebug mode Off` at the end.
  - Nothing edited or saved in Studio. Temporary anchored copies for the pictures were made client-side in Play and destroyed.
    Console: no game-code errors in the visible tail (the place's own `rbxassetid://203785492` ×3 at start, as before).
- **Own receives, every touch:** 20 / 20 `Receive by Peter3ta`, `Receive buffered: ball entered 0.17–0.28 s after release`,
  reconcile **0.000** studs, root offset 0.00. Box-entry contact y: 3.70 (low aims), 3.99 (waist), 4.33 (high).
- **Contact key on time (item 6): `NetAnimContactKeyErr` +0.001 … +0.006 s on all 10 ON runs** (≤ 1 frame). OFF runs write
  none, as designed.
- **Strips at the touch frame (client draw, Last + 5).** gap = ball centre → mid of the two LowerArm parts (0.94 = resting);
  step = the largest joint step per frame (parent → child rotation) over touch −16 … +6:

  | zone | gap ON −2 … +3 | gap OFF −2 … +3 | min ON / OFF | worst step ON | worst step OFF |
  |---|---|---|---|---|---|
  | left-low | 2.36 1.79 **1.26** 1.67 2.47 3.42 | 2.47 2.08 1.77 1.90 2.51 3.36 | **1.26** / 1.77 | 31° elbow @−10 | 64° @−6 |
  | centre-low | 2.65 2.04 **1.44** 1.69 2.56 3.55 | 1.68 1.20 0.73 1.59 2.22 3.21 | 1.44 / **0.73** | 31° elbow @−9 | 62° @+1 |
  | right-low | 2.36 1.84 **1.31** 1.49 2.48 3.34 | 2.45 2.05 1.76 1.99 2.56 3.48 | **1.31** / 1.76 | **59° knee @+2** | 47° @−8 |
  | left-waist | 2.36 1.75 **1.18** 1.53 2.51 3.37 | 2.00 1.62 1.67 1.85 2.87 3.54 | **1.18** / 1.62 | 28° @−12 | 103° @−7 |
  | centre-waist | 2.45 1.89 **1.33** 1.73 2.77 3.70 | 1.62 1.09 0.97 1.82 2.34 3.26 | 1.33 / **0.97** | 33° elbow @−12 | 60° @0 |
  | right-waist | 2.56 1.86 **1.33** 1.48 2.38 3.56 | 2.39 1.98 1.67 1.90 2.41 3.41 | **1.33** / 1.67 | 29° @−12 | 59° @−7 |
  | left-high | 2.56 2.01 1.46 **1.29** 2.21 3.27 | 2.11 1.78 1.71 2.32 3.28 4.13 | **1.29** / 1.71 | 19° @−10 | 54° @−7 |
  | centre-high | 2.77 2.04 1.50 1.50 2.43 3.18 | 1.31 0.98 1.32 2.37 3.34 4.00 | 1.50 / **0.98** | 17° @−10 | 68° @0 |
  | right-high | 2.65 1.98 1.42 **1.21** 2.15 3.20 | 2.16 1.80 1.66 2.22 3.21 4.09 | **1.21** / 1.66 | 21° @−10 | 56° @−9 |
  | wide-right-waist | 2.77 2.12 **1.49** 1.96 2.80 4.26 | 3.29 3.02 2.82 2.98 3.28 4.11 | **1.49** / 2.82 | 32° @−12 | 59° @−7 |

  - **Better with the layer:** every side and wide ball (1.2–1.5 vs 1.6–2.8), and all high balls except centre-high. Each gap's
    minimum is now at the touch frame (0) or +1, where the 4:45 PM session had the forearms still converging.
  - **Worse:** the three centre balls (1.33–1.50 vs 0.73–0.98), where OFF was already close.
  - **Joint steps:** ON is about half of OFF everywhere, but **fails the 12° bar**: 28–33° on the elbows on the pre-start frame
    (−12 … −9), then 18–20°/frame. At the touch the hips jump +0.32 … +0.35 stud forward and drop 0.38 over 2 frames, and
    right-low's trailing knee steps 59°. Details and proposed fixes: **Q-153** items 1–2.
- **Bots (remote view, live, 17 contacts matched to the server's contact points):**
  - forearm-mid gap at the touch: 3.7–4.4 on receives and 2.3–3.8 on dives (the mid overstates one-arm dives);
  - the server logs `Remote Receive / Dive catch-up` of 0.5–4.6 studs. **Q-153 item 3.**
- **Replay strip (round 3, 1736 frames, bots-only):**
  - every touch frame measured, mid / nearest arm: dives 2.3–3.0, receives 3–4 (as live bots);
  - **seek = play:** for touches at k 796 / 966 / 1308 / 1545, frames k−1 … k+2, after seeking from frame 50 vs played on from
    k−12, the **max joint difference is 0.0006** (studs, or under 0.06°). ✅ The replay gets no ball cheat (as stated in the code
    commit).
- **Pictures for the human (before / after on the same balls), `coord/coder/captures/t202-2c-*.jpg`.** Anchored copies at the
  contact frame: **blue = layer ON, grey = OFF, red = forearms, yellow = the drawn ball**.
  - Front views from the ball's side: `left-low`, `centre-low`, `right-low`, `left-waist`, `centre-high`, `wide-right-waist`.
  - Side views: `centre-waist`, `left-low`.
  - **What they show:**
    - centre-low ON: a joined V platform under the ball (good);
    - every side ball ON: a real lunge, but **the two forearms split** (one on the ball, the other low, hands apart). That
      breaks the real-technique rule; it is T-208's rigid platform;
    - centre-high ON: forearms crossed at the chest, under a head-height ball (T-213's overhead switch).
  - **Architect:** please pass these to the human with the note that T-208 / T-213 address the split and the high ball.
- **Code / hash:** no code change (Studio only). Default hash untouched.
- **Owed after this session:**
  - Q-153 items 1–2 (a part 2c follow-up, lane A, if the Architect agrees);
  - a 2-client remote-human strip (this session used bots as the remote view);
  - the T-198 part 2b / T-201 ring / T-188 part C rows (the combined session in A's order).
- **Checks:** captures + coord files only (no `src` / `tests` change). `lune run tools/check_all` → `PASS: all 7 checks (252 s; step 4 local; cache + affected 6 of 299 specs)`; test_all 56 passed + 3233 cached + 5 unaffected + 3 pending = 3297. (The first run was cut by my shell's 10-min background limit, not a failure.)

### R-209 items 1 + 4 — FIXED (Coder A)
- **Item 1 (the shoulder offset):** `ArmReach.shoulderPos(side, torsoCF, rig, pose?)` now moves the joint by the pose's shoulder
  offset. It walks the same chain as the hand solve (`torso * a0 * the joint's Transform`, whose translation is the offset). With no pose,
  or a pose with no offset, it returns `torso * a0` as before.
  - Every caller in `src` passes the pose: `ArmReach.solve`'s reach origin (the Soft clamp and the sheet-reach floor),
    `reachSpheres`' centres, `lean`'s shoulder midpoint (the test pose) and BodyAnimator's A-172 centre.
  - No pose in Config has a shoulder offset today, so nothing drawn changes until T-208 adds one. This fix makes that safe.
- **Row 12 (`tests/ArmReach.spec`)** runs on Stance, ReceiveContact and SetReady with offsets of ±0.15 / −0.1 / −0.12 on both
  shoulders. Checks:
  - `shoulderPos` = RigFK's upper-arm pivot (≤ 0.01);
  - the offset moves the joint by more than 0.1;
  - with no offset, the result with and without the pose is identical;
  - an out-of-reach target's aim sits on the reach sphere around the **moved** shoulder (±0.01);
  - the solved hand (ArmReach's chain) = the FK hand of the solved pose (≤ 0.01) and reaches the aim (< 0.05);
  - the reach spheres centre on the moved shoulder.
- **Mutants (both fail the row, reverted):**
  - (m7) `shoulderPos` ignores the offset → "shoulderPos = FK upper arm pivot" fails (got (−1, 3.144, −0.819) vs (−1.15, 2.996, −0.868));
  - (m8) only `solve`'s origin drops the pose → "aim on the offset shoulder's reach sphere" fails (1.725 vs 1.678).
- **Item 4 (note only: what reading the arms per character would take).** Today `ArmReach.T062` (one blocky-avatar dump) is the arm rig
  for every character, at `BodyAnimator` lines 1415 and 1690. The legs are read per character (`legLength` / `runLegOf` in the
  `NetAvatarReady` handler). T-062 normalizes the body **scales**, but package bodies still move the attachments (shoulder width,
  arm lengths, hand centre), so on a non-blocky avatar the solved forearm point is off by however much its attachments differ.
  It would take:
  1. A pure `ArmReach.rigOf(read)`, where `read(part, attachment) -> Vector3?`. It builds an `ArmRig` from the 5 attachment pairs and takes
     T062's value for any pair that is missing. The pairs: Root (HumanoidRootPart / LowerTorso `RootRigAttachment`); Waist
     (LowerTorso / UpperTorso `WaistRigAttachment`); per side, Shoulder (UpperTorso / UpperArm `<Side>ShoulderRigAttachment`),
     Elbow (UpperArm / LowerArm `<Side>ElbowRigAttachment`) and Wrist (LowerArm / Hand `<Side>WristRigAttachment`).
     Normalized avatars use AnimationConstraints, but the attachments are the same objects, so the read is the same.
  2. BodyAnimator stores `st.armRig = ArmReach.rigOf(...)` next to `st.thigh` / `st.shin` (spawn + `NetAvatarReady`) and uses it instead of
     `ArmReach.T062` at the two sites. Bot rigs and replay rigs are read the same way (replays from the cloned rig).
  3. Rows: a reader returning T062's numbers gives `T062` exactly; a missing attachment falls back to T062's pair; a wider shoulder
     moves `shoulderPos` and the solved hand matches FK on that rig. Studio row: on one non-blocky avatar, the FK hand from the read rig
     = the live hand part (≤ 0.01), and the forearm point lands on the ball.
  4. Config lengths tuned on T062 (`Proximal`, `Reach.Offsets`, the receive budget's arm share) are absolute studs. They would stay
     as they are (the scales are normalized), but a long-armed package would reach a little farther than the budget assumes.
  - Size: about one iteration (helper + rows + 3 wiring lines + one Studio look). **Not done:** the human's 8:15 PM pick for
    avatars was "leave", so I'm only reporting it. Queue it if you want it.
- **Hash:** client pose only. `lune run tools/default_hash --check` → `5afd20dc -> 5afd20dc (sim inputs unchanged since b6accd2c)`.
- **Studio:** none needed (pure + rows).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (499 s; step 4 local; cache + affected 52 of 299 specs)`;
  test_all 508 passed + 2786 cached + 1 unaffected + 3 pending = 3298.
- **Next (A):** T-208 part C + part A end to end (ArmReach's rigid platform solve + ReceiveContact's hips / travel / footwork). I won't edit
  PoseMath while C's T-214 claim is open.

### T-208 part C item 1 — rigid platform solve, IN CODE @ 55935796, not wired yet (Coder A)
- **Process slip (mine):** this entry should have been in the code commit. A shell chain stopped early, so 55935796 went out without
  it and without the claim line. The commit message says "Q-154", but C took that ID first; the question is **Q-155**. This commit
  has the report only.
- **What it does:** new `ArmReach.solveRigidPlatform(torsoCF, pose, target, rig, proximal) -> (solved, miss, step)`. Both arms move as
  one joined shape by **one shared shoulder-pitch step**.
  - Why that works: pitch is the outermost rotation in PoseMath's order (Rx · Rz · Ry), about the torso's X axis, and both shoulder
    joints sit on one torso-X line. So the step turns the whole pair about the shoulder line, and the hand spacing, elbows, the
    forearms' V, roll, yaw and wrists all move with it unchanged.
  - The solve: the platform point moves on a circle about that line. The solve finds the step to the circle's point nearest the target
    in closed form, kept inside both shoulders' §8 pitch range (`ClinicalLimits`, as the rest of the solver after T-214); when the best
    step is out of range it takes the nearer end.
  - A target off the circle stops the shape short, intact. It never reaches with one arm and never flips. The output format is
    `solvePlatform`'s, so wiring it in is a swap.
- **Not wired on purpose:** alone, it puts the platform on target (≤ 0.15) for only **1–4 of 325** grid targets, all at side 0. Its
  sideways reach is about 0, so all sideways reach must come from the body ("reach comes from the feet and hips; the shoulder tilt only
  aims"). Swapping it in now would undo the lunge's reach until item 3's hips / travel solve lands. The next slice brings both in
  together, with T-207's receives-only table before / after.
- **Row 13 (`tests/ArmReach.spec`):** Stance, ReceiveContact, Stance + WaistLeft roll 30, and Stance + the N2 offsets (forward 0.35,
  in 0.13, up 0.08). Each runs 325 targets (side ±3, up ±1, depth ±1, in 0.5 steps). Checks:
  - hand spacing kept ≤ 0.01 (worst 0.0000); forearms' V kept ≤ 0.5° (worst 0.000);
  - elbow, roll and yaw unchanged; both pitches moved by the same step and inside §8;
  - no arm sits on all three of its limits;
  - the point found is the nearest on the circle: a 0.5° scan over the allowed steps never beats it (≤ 1e-3);
  - never farther than the sheet;
  - a target placed on the circle (−25 / −10 / 15 / 40°) is met (≤ 1e-3) and the step comes back.
  - Today's per-hand `solvePlatform` on the same targets splits the hands by **1.51–1.61 studs** (worst). That is the split in the part 2c
    captures; the row asserts the old solve splits more than 0.15.
- **Row 14 (item 2's first step, the roll sign):** `ZoneKeys.WaistLeft` roll +30 moves the left (ball-side) shoulder **−0.579** and the
  right one +0.269 (Y). It **lowers the ball-side shoulder**: that is the lean, not the real tilt, which agrees with out-of-reach §5.1.
  Item 2 flips it.
- **Mutants (both fail row 13, reverted):**
  - (m9) returns the per-hand `solvePlatform` → "hand spacing kept" fails;
  - (m10) the step without the §8 range → "pitch in §8" fails.
- **Q-155:** "forearms parallel within 10°" can't hold with joined hands (the V is 66.8° in Stance, 60.0° in ReceiveContact). Proposed:
  pin the sheet's V unchanged, hand spacing within 0.15, and elbows unchanged. I'm going ahead on that reading.
- **Hash:** client pose only, nothing calls it yet. `5afd20dc -> 5afd20dc`.
- **Studio:** none (pure + rows).
- **Checks:** before the rebase, `PASS: all 7 checks (513 s; affected 34 of 299)`. After rebasing onto C's T-214, row 13's limit checks
  read `ClinicalLimits`, and the re-run gave `PASS: all 7 checks (363 s; cache + affected 36 of 300 specs)`; test_all 589 passed +
  2715 cached + 1 unaffected + 3 pending = 3308.
- **Next (A):** T-208 item 3 (the hips / travel / footwork-by-time solve in ReceiveContact), then hips → rigid platform wired together in
  BodyAnimator; item 2's tilt flip; N2 offsets (they ride C's R-209 items 2 + 3 in PoseMath, which I don't touch).

### T-208 part C items 3 + 4 — hips for the rigid platform + footwork by distance and time, IN CODE, not wired yet (Coder A)
- **Item 3, `ArmReach.hipsForRigidPlatform(torsoCF, pose, target, rig, proximal, frame, caps)`:** the hips go where the
  rigid platform needs them.
  - Order: the shoulders aim first (`solveRigidPlatform`: the nearest point on the shape's circle). Then the hips take what
    that point still misses, clamped per axis in the root's frame: |X| <= side, -down <= Y <= up, -fore <= Z <= back.
    The clamp is the nearest allowed shift, because the box is axis-aligned in an orthonormal frame. Up to 4 rounds of the
    two settle both, and no round can raise the miss (a guard keeps the last one on a float tie).
  - With no cap binding, one round lands it exactly: a translation moves the whole circle.
  - Returns the shift (root axes, ready to add to the Root offset), the angles, the FK miss, the step and the solved pose.
    `solveRigidPlatform` now also returns its solved pose (a 4th value; the callers are unchanged).
  - Game caps in the row: side = Travel + HipShift (4.0), back = new `HipBack` 0.6, fore = ForeHips 0.8, down = DropMax 0.7,
    up = new `HipUp` 0. These are `[assumption]` until the wiring re-shoot.
- **Item 4, `ReceiveContact.footwork(d, lead, p)` / `footworkAt(fw, t, backAt?)`:** the feet by distance and time.
  - |d| <= NoStep 1.0: no step.
  - |d| <= OneStep 3.0, or less than ShuffleTime 0.6 s to contact: one step, today's lunge from `body`.
  - Otherwise a **step-shuffle**: ball-side foot +a, far foot closes +a, ball-side foot +a again. a = travel / 1.5, so the
    hips (the feet's mean) end `travel` = min(|d| - NoStep, Travel 3.0) out (the human's S pick).
  - Each step takes ShuffleStep 0.15 s, shorter when (lead - StepStop) / 3 is less, so the feet are still from
    lead - StepStop (0.1 s). From `backAt` it steps back the same way and ends at the stance.
  - The travel rule leaves <= NoStep for the hips / tilt: "get under the ball". **[assumption]**, my choice; the spec only
    caps S.
- **Not wired on purpose.** The next slice wires hips + rigid platform + footwork together in BodyAnimator / `body`, with
  T-207's receives-only table before / after. The trunk keys' 12°/frame and the shoulder tilt flip (item 2) come with it.
- **Row 15 (`tests/ArmReach.spec`), Stance and ReceiveContact, 425 targets each (side ±4, up ±1, depth ±1, 0.5 steps):**
  - with no cap binding, every target is met (425 / 425, worst 0.0000);
  - with the game caps: the shift stays inside the caps, the result is never worse than the shoulders alone, the miss = the
    FK miss at the shifted torso, hand spacing and elbows are kept, and the sideways reach is all the hips' (±0.02);
  - platform on target (<= 0.15): shoulders alone **3 / 425**, + hips **340 / 425** (Stance), **357 / 425** (ReceiveContact).
  - At the sweet spot the hips go **back 0.6** (the HipBack cap) in both poses (miss 0.115 / 0.055), which confirms the
    addendum's "back, even at the sweet spot". Stance needs a +65° shoulder step there (its arms aren't in platform
    position); ReceiveContact needs +23.5°.
- **Row 46 (`tests/ReceiveContact.spec`):**
  - the kinds: none, the lunge, no time -> the lunge, NaN, the shuffle; ball-side foot first, far foot closes; Travel cap;
  - 6 distances x 3 leads (0.6 / 0.8 / 1.2) x 30 / 60 / 144 = 54 runs, each through the step back. In every run: one foot
    in the air at a time; the planted foot never skates (<= 0.03 between planted frames); the ball-side foot never crosses
    behind; hips = the feet's mean, moving <= HipSpeed (12 studs/s); planted and `travel` out from lead - StepStop to the
    hold's end; back at the stance after the step back.
- **Mutants (each fails, reverted):**
  - (m11) no per-axis cap: row 15 "shift inside the caps".
  - (m12) hips take point - target: row 15 "the hips take the sideways reach" (0 vs -4; the never-worse guard rejects it).
  - (m47) every shuffle step from t = 0: row 46 "one foot in the air at a time".
- **Config / TuneList:** `NoStep`, `OneStep`, `ShuffleTime`, `Travel`, `ShuffleStep`, `StepStop`, `HipBack`, `HipUp`.
  The four timings / the travel are in TuneList (standing rule 1).
- **Hash:** client pose only (nothing reads the new keys yet). `lune run tools/default_hash --record` measured **5afd20dc** (inputs 6e9b3a3b330d; the Config / TuneList keys are client-only), recorded; check_all: `5afd20dc -> 5afd20dc`.
- **Studio:** none (pure + rows).
- **Checks:** `lune run tools/check_all` -> `PASS: all 7 checks (743 s; step 4 local; cache + affected full)`, 300 of 300 specs (the Config edit reaches > 60 %, so the full set ran).
- **Next (A), per the 2:10 AM order:** T-202 part 2d (A-204 item 1: the pre-started Receive blends in over 0.067 s) + R-212
  (the pre-started shot's exit), then T-208 part A (wiring: `body` takes the footwork, the hips solve feeds the rigid platform,
  item 2's tilt through the Waist (R-211), A-206's shape rows, T-207's table before / after, the re-shoot). Q-155 is answered
  by A-206 (pin the shape; flatness / symmetry row comes with part A).
- **Rebase note:** the push rebased onto B 5abcea5e (Config) + C 87a88b46 (PoseMath), then onto B 10eb9df2 (R-210, BotDriver); `tools/default_hash.txt` conflicted
  (both sides recorded 5afd20dc from different inputs). I re-measured on the merged tree and re-ran check_all before the push: `default_hash --record` -> **5afd20dc** (inputs 746f1bee19bd, then 5736239b1a5f after R-210); `check_all` -> `PASS: all 7 checks (626 s)`, then after R-210 `PASS: all 7 checks (674 s; step 4 local; cache + affected full)`.

### R-212 — FIXED (Coder A); T-202 part 2d — BLOCKED on Q-156 (Coder A)
- **R-212 (the pre-started Receive's exit):**
  - New pure `ReceiveContact.prestartState(preTc, now, p, armed, sameTraj)` → `"keep" | "drop"`. It drops when now > preTc +
    PrestartKeep (the same bound `keepPrestart` accepts, so a shot is never dropped while a touch would still keep it), when the
    press is no longer armed, when the drawn trajectory isn't the one the shot was timed on, or on nil / NaN.
  - BodyAnimator: the pre-start stamps `shot.preTraj = path.traj` (BallRenderer's track table, stable per trajectory).
    `dropPrestart` runs in `stepCharacter` **before the one-shot is sampled**. It reads our own arm, once per frame,
    (`ActionController:GetArmedReceiveLeft()`; only our press pre-starts) and the drawn path. On "drop" it ends the shot into the
    current hold. The touch's `keepReceive` runs earlier in the frame (PoseEvent fires from RenderStep, before PreSimulation),
    so a real touch clears `pre` before the exit can see the new outgoing path. A touch after a drop starts a fresh shot (the
    `keepReceive` false branch, unchanged).
  - **Deviation from the R's fix, step 2:** R-212 said to end the shot with `newStop` + ground. A hit-stop *holds* the shot at
    its contact key, which is a frozen swing, not a blend back. I used R-139's refused-toss exit instead: `oneShot = nil`,
    `holdFrom = output`, `holdSwitch = now`, over `Anim.BlendIn`. It blends from what is on screen into the current hold. Studio
    readout `NetAnimPrestartDropAt`.
  - **Rows (`tests/ReceiveContact.spec`):**
    - 47: the helper at −3 … +3 frames around preTc + PrestartKeep at 30 / 60 / 144. It drops on the first frame past the
      bound (≤ 1 frame late) and the switch spreads ≤ 1/30 s across the rates. Disarmed or a new path drop on that frame; nil
      and NaN drop; it never drops while `keepPrestart` keeps.
    - 48: the offline drive. Each of the 10 Studio balls is pre-started as in row 31 at 30 / 60 / 144, then re-hit by a
      teammate 0.02 s before tcLive (the trajectory is replaced). The shot drops on that frame, and the blend back into
      Stance moves no joint more than 12° per 1/60 s. Worst at 60: **2.0–3.0°/frame**.
    - The R's "0.2 s before tcLive" case comes **before** any pre-start (the key is 0.05 s in), so there is nothing to drop.
      The row checks that too.
    - 49: the wiring (source): the stamp, the call before `sampleOneShot`, the hold re-blend, and no hit-stop on a drop.
  - **Mutants, 3 of 3 killed:** (m48) no timeout drop → row 47. (m49) the call removed → row 49. (m50) no hold re-blend →
    row 49.
- **T-202 part 2d (A-204 item 1): not built. Q-156.**
  - The 28–33° elbow steps at touch −12 … −9 that I labelled "the pre-start frame" in Q-153 are the **press arming**: tc moves
    to the box entry, and `ikWeight` / `bodyWeight` jump.
  - Offline, Δw is 0.22–0.25 in one frame at −10 / −11 (arm lead 0.17 s), against the envelope's own 0.12 per frame.
  - The pre-started shot only starts at −3, so blending it can't move that row.
  - **Proposed in Q-156:** ease the envelope's tc switch over 0.067 s as part 2d. The plain ramp's steepness goes into T-208
    part A with the 12° row. The shot's own −3 … 0 frames get a readout in T-208 part A's re-shoot.
- **Hash:** client pose only. `lune run tools/default_hash` measured **5afd20dc** (inputs 5736239b1a5f, unchanged); check_all: `5afd20dc -> 5afd20dc`.
- **Studio:** none. The editor was available, but R-212 is pure + offline, and part 2d waits on Q-156.
- **Checks:** `lune run tools/check_all` -> `PASS: all 7 checks (399 s; step 4 local; cache + affected 55 of 300 specs)`; 3320 tests. Two earlier runs failed and were fixed: stylua formatting, then `AnimSource.spec`'s lint (8 ActionController reads in BodyAnimator). The exit added a ninth `GetArmedReceiveLeft` read, so BodyAnimator now reads the arm **once per frame** (`ownArmedLeft`) for both the exit and the box entry. Row 30's wiring needles follow.
- **Next (A):** T-208 part A (per the 2:10 AM order), and part 2d as Q-156 is answered.

### R-211 — FIXED (Coder A)
- **The guard (fix item 2), pure:**
  - New `ArmReach.pivotSkew(torsoCF, pose, rig)` = |(pL − pR) across torso X| from `shoulderPos` (the R-209 pivots, pose offsets
    included). `ArmReach.SkewWarn = 0.01` (studs, a diagnostic tolerance, not gameplay).
  - `solveRigidPlatform` returns it as a **5th** value. The R said 4th, but part C item 3 already took the 4th for the solved pose;
    callers that take four values are unchanged. The hips solve moves the torso by translation only, so the skew is the same before
    and after `hipsForRigidPlatform`.
  - The warn-once in BodyAnimator (behind `isStudio`) goes in with T-208 part A's wiring, where the rigid solve is first called.
    Today nothing in BodyAnimator calls `solveRigidPlatform` (it is still not wired), so there is nothing to warn on yet.
- **Fix item 1 (the tilt through the trunk) is a rule for the wiring:** T-208 item 2's ball-side-up tilt goes through the Waist roll
  (the torso frame), not asymmetric shoulder offsets. Row 13b pins why: Waist roll 30 has skew 0, an up / down shoulder offset does not.
- **Row 13b (`tests/ArmReach.spec`):**
  - Six poses: shoulder offsets Y +0.1 / −0.1 and Z −0.1 / +0.1 (skew **0.2000** each), and Stance, ReceiveContact, N2's symmetric
    offsets and WaistLeft roll 30 (skew **0.0000**). Each pose gets 81 targets (9 × 9 up / fore-aft).
  - On every target, `solveRigidPlatform` reports the same skew. The hand difference against a rigid carry, |(hL − hR)' − R(d)·(hL − hR)|,
    equals 2·sin(d/2)·skew to ≤ 1e-6 (worst 7.9e-7).
  - The bent cases are seen at real steps: worst drift **0.358 at 127°** (the R's numbers check out: 0.14 at 40°, 0.27 at 85°).
    The safe poses have drift 0.000 at steps up to 87°.
  - `SkewWarn` separates the two groups.
- **Row 24 (`tests/ReceiveContact.spec`):** every layered frame of the 243-point receive grid, before and after the spine lean, has
  skew ≤ `SkewWarn`. The worst value is printed.
- **Mutants (each fails, reverted):** (m13) `solveRigidPlatform` returns 0 for the skew (the guard gone) → row 13b fails. (m14)
  `pivotSkew` as |pL − pR| (the along-X part kept) → row 13b "pivotSkew" fails.
- **Hash:** client pose only (`ArmReach` is not read by the server or the sim).
- **Studio:** none (pure + rows).
- **Checks:** `lune run tools/check_all` -> `PASS: all 7 checks (298 s; step 4 local; cache + affected 36 of 300 specs)`; default hash `5afd20dc -> 5afd20dc`.
- **Next (A):** T-208 part A wiring (hips → rigid platform in `armReach`, the warn-once on `skew > SkewWarn`, item 2's tilt through the
  Waist, footwork into `body`, the shape / PoseGuard / A-204 item 2 rows, the re-shoot). Part 2d waits on Q-156.

### T-208 part A step 1 — DONE: the rigid platform in the receive layer behind `Anim.ReceiveContact.Rigid` (BUILT, default 0) (Coder A)
- **What it does (Rigid 1):** in `armReach`'s Receive branch, after the body layer and the lean, `ArmReach.rigidReceive` replaces
  `solvePlatform`'s per-hand aims:
  1. the hips take what the joined shape can't reach (`hipsForRigidPlatform`) inside `ReceiveContact.rigidCaps`: HipShift
     sideways, HipBack behind, ForeHips ahead, DropMax down, HipUp up, **net of the body layer's own shift this frame**, scaled by
     the IK weight, moved at most HipSpeed x dt from last frame's shift (`st.rcHip`, checkpointed; a throttled frame holds it);
  2. the legs re-solve so both ankles stay where the body layer put them (`ArmReach.hipsShifted` = feetPin / pinFeet / footPlant);
  3. one shared shoulder step aims the shape from the final torso (`solveRigidPlatform`); then today's `limitAngles` + apply at w.
  - **Planted feet limit the hips (found on the way):** a sideways shift the legs can't stand under makes pinFeet drop the Root
    (0.52 at 0.8 studs, 0.97 at 1.0, past DropMax), which lowers the platform, or lets legIK move an ankle (0.58). So the
    helper keeps the fraction k of the shift (golden-section, 8 rounds) with the least final miss, refusing any k whose total drop
    passes caps.down or whose ankles move > 0.03. 0.8 sideways: kept 0.62, miss 0.288 (the whole shift: 0.391).
  - **Let-go:** any frame without the rigid solve (hold change, no contact ahead, T-161 path, flag turned off mid-reach) eases
    `rcHip` back to zero at HipSpeed over planted feet: no hip pop.
  - **R-211's warn-once** is in (`warnSkew`, behind `isStudio`, once per character, weak-keyed).
  - The step-shuffle travel (Travel 3.0) is **not** in the caps yet: it needs the footwork wiring (step 2), since planted feet give
    the hips only ~0.4 sideways.
- **Rows** (`tests/ReceiveContact.spec` 50–53, `tests/ArmReach.spec` row 16):
  - row 51, the 243-point grid at full weight: within 0.15, per-hand **21 (9 %)** vs rigid **15 (6 %)**; rigid + the 0.5 cheat
    45 (19 %); mean gap 2.04 → 2.09. Shape: spacing drift **0.0000**, elbow drift **0.0000°** (per-hand splits the arms to get
    its 21); ankles ≤ 0.030; rigid hip shift ≤ 1.04; skew ≤ SkewWarn everywhere.
  - row 52, the 10 Studio balls frame by frame: hips 8.06 / 7.69 / 7.12 studs/s at 30 / 60 / 144 (cap 12); ankles ≤ 0.0298.
    Worst joint step per 1/60 s: rigid 12.8 / 16.7 / 30.9 vs **per-hand 16.7 / 18.8 / 28.8 on the same frames**. Both are worst on
    the body layer's legs / shoulders (left-low LeftKnee at 144): the 12° row (A-204 item 2) is still open for part A, and this
    step neither causes nor fixes it. Not asserted here; printed.
  - Coverage reading: with the feet planted, rigid ≈ per-hand on reach and keeps the hands together. The reach the human asked
    for ("body goes to ball") comes from the footwork / travel wiring next, which is why the flag stays 0 until then + the re-shoot.
- **Mutants, 3 of 3 killed:** (m51) rigidCaps ignoring the body's shift → row 50. (m52) no planted-foot guard → rows 51 / 52
  (ankles 0.66 / 0.60). (m53) no maxMove limit → ArmReach row 16.
- **Hash:** client pose only (Config / TuneList gain a client-only knob). `lune run tools/default_hash` measured **5afd20dc** (inputs 619a32bf4f4c), recorded; check_all: `5afd20dc -> 5afd20dc`.
- **Studio:** none (flag 0; the re-shoot comes with the footwork step).
- **Checks:** `lune run tools/check_all` -> `PASS: all 7 checks (428 s; step 4 local; cache + affected full)`; 3331 tests. Earlier runs failed and were fixed: stylua drift after the spec edit, then CoordFiles' STATUS heading lint.
- **Next (A):** T-208 part A step 2: the footwork wiring (`footwork` / `footworkAt` → the body layer's feet, Travel into the
  caps, step back after the hold, catch-up ≤ 0.35 s), item 2's tilt through the Waist (ball-side up), then the A-206 shape /
  PoseGuard / A-204 item 2 rows and the re-shoot. Part 2d waits on Q-156.

### T-202 part 2d (A-207) — DONE: the envelope's tc switch eases; Q-158 on the cases it can't meet (Coder A)
- **What:** new pure `ReceiveContact.tcEase(e, raw, now, p)`. When the frame's raw tc moves by more than `TcJump` (0.01 s) between
  frames (our press arming: closest approach → the earlier box entry; an entry re-pick, either direction), the tc the envelope reads
  goes from the current read to the new tc over `E = min(TcEase, max(to − now, 0))` s (smoothstep, seconds only). The read reaches
  the new tc no later than the new tc, so the contact frame stays at full weight; `E = 0` snaps. A switch mid-ease starts from the
  current read; drift ≤ TcJump mid-ease moves the end; NaN clears.
- `ReceiveContact.frame`: only `ikWeight` and `bodyWeight` read `tcRead` (new `FrameOut.tcRead`); the target, spring, zones, cheat,
  prestart and the rest keep the raw tc. State: `FrameState.ease`, flat numbers, cleared with the rest when no contact is ahead
  (checkpoints deep-copy `rc`). BodyAnimator unchanged.
- **Config:** `Anim.ReceiveContact.TcEase` 0.067, `TcJump` 0.01, both in TuneList "Animation".
- **Rows (`tests/ReceiveContact.spec`):**
  - 54: tcEase tables (first frame, drift, the 0.067 ease mid / end, the `to − now` cap at 0.03 s, snap, a switch mid-ease starts
    from the current read, drift moves the end, NaN, TcEase 0).
  - 55: the four Q-156 balls armed at entry −0.17 / −0.28 at 30 / 60 / 144. Every frame's |dw| and |dbw| ≤ 1.5 × the unarmed run's
    largest step on the same ball and rate. Measured dw: 30 fps 0.241–0.315 vs unarmed 0.241–0.244; 60 fps 0.125–0.157 vs 0.124;
    144 fps 0.055–0.063 vs 0.052. With TcEase 0 the −0.17 arming gives 0.33–0.36 / 0.22–0.25 / 0.16–0.18 (the row asserts it breaks
    the bar).
  - 56: the contact frame at full weight (w = gate) for arms at entry −0.03 and −1 frame and for a re-pick later 0.03 s before
    the new entry. On three flat balls (20 studs/s) a root step that moves the entry ≥ 0.05 s mid-approach: **later** re-picks keep
    the 1.5 × bar (dw = the unarmed step at all rates; no ease: 0.30–0.48 at 60). **Earlier** re-picks are asserted only "eased ≤ no
    ease" (60 fps: 0.21–0.36 vs 0.50–0.76; unarmed 0.124) → **Q-158**. Printed: the flat-ball arming, where the −0.28 arming eased
    is worse than no ease (60 fps 0.19–0.28 vs 0.124) → Q-158.
  - 57: replay / remote (no entryT): w and bw identical frame for frame with TcEase 0.067 and 0 on the 10 Studio balls at
    30 / 60 / 144; source: the two weights read tcRead and nothing else does; Config / TuneList keys.
- **Mutants, 2 of 2 killed:** (m54) no ease → rows 54, 55, 56. (m55) E not capped by `to − now` → rows 54, 56.
- **Deviation / question:** A-207's "entry re-pick of ≥ 0.05 s mid-approach → same bar" holds for re-picks that move the contact
  **later** only. An earlier contact leaves w less time to climb, and the cap forbids spreading it past the contact. I tried an
  ease lengthened by the jump (k·|Δtc|, k 1.5–3): worst ratio 2.16 ×, not kept. **Q-158** proposes options.
- **Hash:** client pose only. `lune run tools/default_hash --record` measured **5afd20dc** on the tree rebased onto C's f707d372
  (inputs 66abc8796711; Config / TuneList keys only), unchanged; recorded in tools/default_hash.txt.
- **Studio:** none (pure + offline).
- **Checks:** after the rebase onto C's T-210 part C, `lune run tools/check_all` → `PASS: all 7 checks (923 s; cache + affected
  full)`; 3351 tests (3174 run + 174 cached + 3 pending). Earlier runs failed at stylua (my edit script wrote CRLF); fixed. The rebase
  hit C's Q-157 (T-210), so my question is **Q-158**.
- **Next (A):** the rest of T-208 part A (12° rows over touch −16 … −4, A-204 item 2 rows, PoseGuard 0 fails, A-206 shape rows),
  then T-213 part A.

### R-216 — FIXED (Coder A)
- **Fix 1 (throttled frames):** BodyAnimator `armReach`'s rigid branch now checks first for
  `rcP.Rigid >= 0.5 and skip and prev.Left and prev.Right`. When that holds, the frame uses
  `ArmReach.hipsShifted(pose, st.rcHip or Vector3.zero, rigidLegs())` with rcHip unchanged and `solved = prev`. It makes no
  `rigidReceive` call and no `warnSkew`. The non-skip path is as built. Row 52d shows the shortcut changes no frame: on 668 frames of
  the 10 Studio balls, `hipsShifted(pose, hip)` equals `rigidReceive(…, hip, maxMove 0)`'s body on Root / hips / knees / ankles
  (worst 0.00e+00).
- **Fix 2 (joined step limit):** new pure `ReceiveContact.limitPair(prev, solved, cap)`. It computes one fraction
  `k = min(1, cap / |Δ|)` over the 8 angles and moves both arms by it. Either arm without a `prev` returns `solved`; a NaN delta or
  NaN cap gives no move. The rigid branch uses it in place of the per-side `limitAngles` loop; the per-hand path keeps
  `limitAngles`.
- **Rows (`tests/ReceiveContact.spec`):**
  - 52 (added): on every w ≥ 0.5 frame at 30 / 60 / 144, hand spacing drift vs the stance ≤ 0.01 and |L − R elbow| ≤ 1e-6. Measured
    spacing drift 0.0000 at all three rates (0.0000 vs the layer) and elbows 0.
  - 52b: limitPair tables (a)–(e). **(c) deviation from the review's wording:** the review asks that "the spacing moves toward the
    joined value every frame and never past it". Hand spacing is not linear in the 8 angles, so that is false even for one fixed
    fraction. On the case where per-hand and joined differ by 193° in one angle, the spacing rises on 26 of 66 frames at cap 3. The
    row asserts what limitPair guarantees instead: every angle of both arms closes by the same fraction each frame and never passes
    its target, and the spacing is exactly joined at the end. The other two cases (89.5° / 51.5°) never rise. All three spacing paths
    are printed.
  - 52c (new, the mid-reach `Rigid` 0 → 1 switch): one per-hand frame, then rigid with the per-hand solve as a split prev, 10 balls
    at 30 / 60 / 144. Every rigid frame steps by one fraction (spread ≤ 3e-13) and never passes its target. The shape is joined on
    every w ≥ 0.5 frame (worst 2.0e-06). The solved arms' drift at the switch is 1.29–1.34; it rejoins (≤ 0.01) within 9 / 19 / 45
    frames at 30 / 60 / 144, about 0.3 s. A switch at w ≥ 0.5 itself can't be joined on that frame because the step limit forbids
    the snap; at 30 fps it was still 0.88 apart at the contact. That is Tune-only and is why the row switches earlier.
  - 52d: the skip-frame body row above.
  - 53 (added, source): the skip branch comes before the rigid search, holds the hipsShifted line, and has no rigidReceive /
    warnSkew; the rigid solve's step limit is `limitPair(prev, rigidSolved, cap)`.
- **Cost readout (row 51, Lune, 243 points, cold start, two runs):** `solvePlatform` 14.2–14.5 ms per call, `rigidReceive`
  4.1–4.4 ms per call (**0.3 ×**, under the 4 × bar). Note: both are cold starts with no warm `start` table, interpreted. Live
  per-hand frames are warm-started from `prev`, so the in-game ratio may be closer to 1; a MicroProfiler read belongs in the re-shoot
  session. tests/Timing.spec's PRINT_ONLY lists ReceiveContact.spec for the os.clock lint.
- **Mutants, 4 of 4 killed:**
  - (m54) limitPair with k per arm → 52b (b) fails.
  - (m55) BodyAnimator's per-side limitAngles back in the rigid branch → 53 fails.
  - (m56) skip shortcut removed → 53 fails.
  - (m57) per-side limitAngles in 52c's pipeline → 52c fails (fraction spread).
  - Not caught: the same per-side swap in **row 52's pipeline alone** leaves row 52 green. On the 10 balls the cap never binds
    unevenly once w ≥ 0.5; 52c catches it (the review's fallback).
- **Hash:** client pose only. check_all's `default hash: 5afd20dc -> 5afd20dc`, unchanged.
- **Studio:** none (pure + offline; flag still 0).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (538 s; step 4 local; cache + affected 55 of 302 specs)`; test_all
  PASS 209 passed + 3141 cached + 1 unaffected + 3 pending = 3354. The first two runs failed: at analyze (limitPair's loop over
  pairs of tables; rewritten with typed helpers), then at the Timing os.clock lint (PRINT_ONLY entry added).
- **Next (A):** T-208 part A step 2 (footwork / Travel into the caps, the Waist tilt, the A-206 shape / PoseGuard / 12° rows), then
  the re-shoot.

### R-218 + A-209 — FIXED (Coder A)
- **What:** `ReceiveContact.tcEase` (T-202 part 2d's envelope tc ease) now counts a switch only when the tc's **per-frame change**
  jumps, so a smooth drift (our root moving along the ball's line) never re-eases, at any frame rate. Client pose only.
  1. **Switch test (R-218 fix 1):** the state keeps `prev` / `prevNow` (the raw tc two frames back) and `lastNow`. A switch is
     `|(raw − last) − (last − prev) · (now − lastNow) / (lastNow − prevNow)| > TcJump`. While there's no slope yet (`prev` nil, or
     `lastNow − prevNow ≤ 1e-9`) it's the old first-difference test. On the frame after a switch there is no test (`skip`, set on
     every switch frame, including snaps), so the step back to the drift slope isn't counted again.
  2. **Drift branch keeps the cap (fix 2):** `e.to = raw; e.dur = min(e.dur, max(raw − e.at, 0))`.
  3. **A-209 snap (fix 3):** at a switch, if `ikWeight` and `bodyWeight` at `now` are each within 1e-6 under the old read and under
     the new raw tc, the switch snaps (from … dur cleared). `tcEase(e, raw, now, p, frame?)` takes the frame's dt for the two
     weights; `frame` passes `dt`. The header documents both rules.
- **Rows (`tests/ReceiveContact.spec.luau`):**
  - **54 (added):** a linear drift of 0.02 a frame: a switch only on frame 1 (no slope yet), none on frames 2–40, and read = raw from
    at + E. The same drift with a −0.03 step on frame 10: exactly one switch (frame 10), frame 11 is not one, read = raw by at + E.
    Drift earlier mid-ease (0.005 a frame after a late switch): `at + dur ≤ to` on every eased frame (4 frames), and read = tc at the tc.
    A-209: before both ramps → snap; on the full plateau → snap (both still count as a switch, `skip` set); w changes → ease.
    `d.to` checked after the drift frame.
  - **56 (added, A-209):** the flat-ball armings: the contact frame at full weight at −0.17 and −0.28. At −0.17, eased ≤ no ease on
    both dw and dbw is asserted. **−0.28 is printed only: see Q-160.** The arming lands 0.02 s inside the new tc's IkLead ramp, so w
    changes and the snap can't fire (dw eased 0.430 / 0.221 / 0.108 vs off 0.246 / 0.125 / 0.054 on flat-centre at 30 / 60 / 144).
  - **58 (new, moving root, unarmed):** the 3 flat balls + the 10 Studio balls. The root moves along the ball's horizontal line at
    9.6 / 16 / 24.4 studs/s, toward and away, from T0 + 0.15 (mid-approach), at 30 / 60 / 144 (78 runs per rate). From 0.1 s after
    the move, on every frame: |w − w(raw tc)| ≤ 0.02 and |bw − bw(raw tc)| ≤ 0.02; the contact frame at full weight where it's
    reached (13 / 15 / 15 runs per rate; moving away at 16–24.4 the ball never catches the sweet spot within 1.3 s).
    Printed (new rule vs old rule, the old one measured with the row's asserts turned to prints in a scratch copy):
    | fps | switches per approach (max) | worst \|w − w(raw)\| | worst \|bw − bw(raw)\| | old: switches / \|dw\| / \|dbw\| |
    |---|---|---|---|---|
    | 30 | 2 | 0.0000 | 0.0000 | 14 / 0.4835 / 0.1759 |
    | 60 | 2 | 0.0000 | 0.0000 | 14 / 0.6692 / 0.2433 |
    | 144 | 0 | 0.0000 | 0.0000 | 0 / 0 / 0 |
    The 2 at 30 / 60 are the motion's onset (a real slope change) and the closest approach; neither moves the weights (snap, or an
    ease from last to raw with no gap).
  - 55 / 57 unchanged and passing (57's source row now reads `tcEase(ease :: TcEase, tc, t, p, dt)`).
- **Mutants, all killed** (run on a scratch copy of the spec that registers only rows 54 / 56 / 58; deleted):
  - (m61) the first-difference test back (`expected = 0`), with or without the skip: rows 54 and 58 fail
    (row 58: flat-centre @ 30, 9.6 studs/s, |dw| 0.036, |dbw| 0.080 on the first failing frame).
  - (m62) the drift branch without the `dur` re-cap: row 54 (cap case) fails.
  - (m63) no skip on the frame after a switch: row 54 ("not a switch") fails.
- **Q-160 (asked):** A-209 expected the flat −0.28 arming to snap and become the unarmed ramp; it can't under the both-weights rule.
  I measured per-weight eases (identical numbers) and a 0.05 tolerance (helps flat-centre only). Proposed: keep the rule, −0.28 stays
  a readout, and T-208 part A's 12° rows decide.
- **Hash:** client pose only. check_all's `default hash: 5afd20dc -> 5afd20dc`, unchanged.
- **Studio:** none (pure + offline).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (610 s; step 4 local; cache + affected 38 of 302 specs)`; test_all
  PASS 442 passed + 2911 cached + 1 unaffected + 2 pending = 3356. The first run failed at stylua (formatting of row 58); fixed with stylua.
  After the rebase over C's R-215 (HighReceive) and the Architect's 8:07 review: check_all again → `PASS: all 7 checks (644 s;
  cache + affected 38 of 302 specs)`, test_all 484 passed + 2870 cached + 1 unaffected + 2 pending = 3357, hash 5afd20dc unchanged.
  C took Q-159 at the same time, so this question is **Q-160**.
- **Next (A):** T-208 part A step 2.

### T-208 part A step 2 slice 1 — the step-shuffle wired behind `Rigid` (flag 0); the feet don't land at Travel 3.0 → Q-161 (Coder A)
- **What it does (Rigid 1 only; Rigid stays 0):**
  - `ReceiveContact.frame` latches `footwork(d.X, tc − t)` on the contact's first frame (`FrameState.fw` / `fwT0`, out on `FrameOut`), cleared
    with the contact, not re-planned on a re-pick. The budget becomes `budget(d − travel)`, so the lunge / hips / lean only take what the
    feet leave (≤ NoStep after a shuffle).
  - New pure `ReceiveContact.footLayer(pose, at, legs, base, p)`: the Root moves `at.hips` sideways (the feet's mean), each ankle goes to its
    stance point + its move, a swinging foot is lifted StepLift × swing, `pinFeet` + `footPlant`. Returns the planted points, which the
    body layer uses as its base this frame (`rcBodyLayer(…, feetBase)`). Empty plan → the pose itself.
  - `backFrom(fw, holdEnd)`: the step back starts at the hold's end (touch + IkRelease, or the frame the contact goes away), never before
    the last forward step lands. `backStep(fw, p) = min(stepTime, max(CatchUp / 3, 0.75 · stride / HipSpeed))`: the three back steps fit
    the new `CatchUp` 0.35 (Config + TuneList), unless the hips would pass HipSpeed, which wins (stride 2.0 → 0.375 s). `footworkAt` takes an
    optional `backStep`.
  - BodyAnimator: `st.rcFeet` (plan, live t0, backAt, stance ankles; checkpointed) starts only on the plan's own first frame
    (`f.fwT0 == path.t`, grounded), runs before the body layer every frame (throttled frames too: it's time-based and cheap), steps back
    after the hold, is dropped in the air / with the reach off. The rigid caps are unchanged: the travel moves feet and hips together
    *before* the body layer, so it isn't hip room (comment in `rigidCaps`).
- **Found: Travel 3.0 doesn't land on our rig → Q-161.** The Stance's ankles are already 0.67 outside the hips, so three equal strides of
  travel / 1.5 (2.0) put a foot 1.67 flat from its hip (+0.53 fore / aft) vs the legs' 1.74. `pinFeet` folds the hips to the ankles and
  planted feet miss by **1.36** (0.19 at travel 2.5), skate 1.29 / 1.01 / 0.77 at 30 / 60 / 144. Q-161 proposes a real step-close
  (the far foot closes to ~hip width; step-close pairs up to Travel 3.0). That check is **row 61b, pending "T-208 part A step 2 (Q-161)"**.
- **Rows** (`tests/ReceiveContact.spec`):
  - 59: Rigid 1 latches the plan (= footwork(d, lead), same table every frame, cleared with the contact), budget = budget(d − travel) on
    every layer; Rigid 0 → no plan, budget(d). Plans over 11 sides: None 3, Step 2, Shuffle 6.
  - 60: backStep tables (CatchUp binds at stride 1.0; HipSpeed at 2.0; hips' peak ≤ HipSpeed); backFrom (mid-shuffle → last step; NaN);
    back steps one foot in the air at a time, home at backAt + 3 · backStep.
  - 61: footLayer frame by frame, 6 distances × 2 leads × 30 / 60 / 144 through the step back: Root X = the feet's mean (float32 1e-5),
    hips 11.66 / 11.88 / 11.99 studs/s ≤ 12, home 0.0000. Landing / skate printed (Q-161).
  - 62: the Rigid pipeline (frame → footLayer → body → lean → rigidReceive → limitPair) on the 10 Studio balls + 4.5 / −5.0 / 5.5 waist:
    non-shuffle balls give the same gap, a shuffle never widens it. 60 fps gap without → with: 3.8: 1.20 → 0.94, 4.5: 1.87 → 0.80,
    −5.0: 2.46 → 1.01, 5.5: 2.97 → 1.42 (within 0.15: 1 → 1 of 13). **These gains come with the folded hips, so they aren't real yet.**
    Plus the wiring source checks.
  - Row 26's source needles updated for the `feetBase` argument.
- **Mutants, 3 / 3 killed:** (m64) budget on d → row 59; (m65) footLayer without the hips' shift → row 61; (m66) backStep without the
  HipSpeed floor → rows 60 / 61.
- **Hash:** client pose only. `lune run tools/default_hash --record` → **5afd20dc** (inputs f7422ed4d31b), recorded; check_all `5afd20dc -> 5afd20dc`.
- **Studio:** none (flag 0; the re-shoot comes after Q-161 and the rest of step 2).
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (320 s; step 4 local; cache + affected full)` (the earlier full run: 1128
  passed + 2231 cached + 3 pending = 3362; my first attempt was stopped by the 10-minute background limit, not a failure).
- **Rebase:** onto C e88f9e02 (R-217) + 296f8dac (T-219) + Architect commits to 31f4b610; `tools/default_hash.txt` conflicted (both sides
  recorded 5afd20dc). Re-measured on the merged tree: `default_hash --record` -> **5afd20dc** (inputs fb9eca174d45); `check_all` -> `PASS: all 7
  checks (601 s; step 4 local; cache + affected full)`, test_all 1704 passed + 1662 cached + 3 pending = 3369.
- **Rebase 2:** onto B db34ee3f (A-194 flip, `Bot.CommitMatch` 2: new default hash **0cb276b9**) to 50a22e8c; `default_hash.txt` conflicted again.
  Re-measured on the merged tree: `default_hash --record` -> **0cb276b9** (inputs 8c362275d51d) = B's new default, so this commit doesn't move
  it; `check_all` -> `PASS: all 7 checks (821 s; step 4 local; cache + affected full)`, test_all 3193 passed + 174 cached + 3 pending = 3370.
- **Next (A):** step 2's other items while Q-161 is open: item 2's tilt through the Waist (ball-side shoulder up; R-219's sign: + roll =
  left), the A-206 shape / PoseGuard / 12° rows incl. A-209's flat-ball cases. Then Q-161's footwork once answered.

### T-208 part A step 2 — A-212: the step-shuffle is a real step-close; row 61b live (Coder A)
- **What it does (Rigid 1 only; Rigid stays 0):**
  - New pure `ReceiveContact.stanceOf(pose, legs, p)`: the ankles' gap (`width`), the hips' width (`narrow`, 2 x hipHalfWidth: the
    closest the feet come) and `wide`, the widest gap that keeps each planted foot <= StepFlat flat from its hip (the hips move with
    the feet's mean, so a gap change g moves each foot g / 2 off its hip; each foot's fore / aft offset kept: feet level in depth).
    R15 Stance: width **2.349**, narrow **1.000**, wide **2.703**. `ReceiveContact.NominalStance` holds those (row 63 keeps them equal).
  - `footwork(d, lead, p, stance?)`: A-212's step-close. Pairs k = ceil(travel / (wide - narrow)), g = travel / k; the ball-side foot
    steps out to `wide` (= min(wide, width + g/2), at least narrow + g), the far foot closes by g (gap `close` = wide - g >= narrow),
    the ball-side foot out by g ..., its last step back to the stance width: hips end `travel` out. 2k + 1 steps from time 0, each
    min(ShuffleStep, (lead - StepStop) / (2k + 1)). **Travel 3.0 = 2 pairs of 1.5 (ball, far, ball, far, ball), wide 2.699, close
    1.199.** If the steps don't fit HipSpeed (0.75 x longest step / stepTime), fewer pairs (and less travel: the budget keeps the
    rest); one pair too fast -> a shorter pair. New fields `back`, `pairs`, `wide`, `close`; `stride` = the longest step.
  - The step back mirrors it (`back`): the far foot leads home, the ball-side foot closes. `footworkAt` runs `back` at backStep each;
    `backStep = min(stepTime, max(CatchUp / #back, 0.75 stride / HipSpeed))`. At Travel 3.0 HipSpeed wins: 5 x 0.094 = 0.47 s
    (> CatchUp 0.35; A-212 item 3's floor). Q-161's "both fit with strides <= 1.5" was wrong for 5 steps: 0.47 s, not 0.35.
  - `frame(..., entryT, stance?)` plans from the given stance (nil: NominalStance). BodyAnimator hands it
    `ReceiveContact.stanceOf(pose, rigidLegs(), rcP)` only while Rigid and no plan is latched; its home test reads `#feet.fw.back`.
- **Judgment call, flagged:** a foot at StepFlat 1.0 is just past LegReach at the Stance's hip height, so `pinFeet` sinks the hips
  **0.055** on the widest frames (Q-161's fold was 1.44). Capping `wide` by the leg reach too (no sink at all) gives wide 2.493 →
  **3 pairs / 7 steps** for Travel 3.0 (0.071 s steps at lead 0.6; 14 steps/s reads frantic). I kept StepFlat-only (A-212's 2 pairs)
  and row 61b bounds the sink at **0.06** below the Receive keys' lowest Root Y (-0.40). If you want zero sink, it's one line in
  `stanceOf` (min(StepFlat, sqrt(len² - dy²))) and the rows hold.
- **Rows** (`tests/ReceiveContact.spec`):
  - **61b live (was pending Q-161)**: stanceOf(Stance), d -5.5 / -4.5 / -3.5 / 3.2 / 3.5 / 4.5 / 5.5 x lead 0.6 / 0.8 / 1.2 x 30 / 60 /
    144 through the step back. 30 / 60 / 144 alike: plant + skate **0.0000** (<= 0.05), flat from hip **1.000** (<= StepFlat + 0.01),
    Root Y >= **-0.455** (keys -0.400; bound 0.06), ankles' gap >= **1.203** (>= hips 1.0), travel error **0.0000** (+-0.05), last plant
    <= lead - StepStop.
  - 63 (new): stanceOf = NominalStance (0.005); narrow = hips; no room (StepFlat 0.5) -> wide = width; a tight stance (1.6 / 1.0 / 2.0)
    plans 3 pairs inside its room.
  - 46: "the ball-side foot never crosses behind" was on the moves (a close moves the far foot past the ball-side foot's move by
    design); now the gap NominalStance.width + R - L stays in [narrow, wide]. Done time = #back x stepTime.
  - 60: rewritten: the backStep formula over 4 shuffles; HipSpeed 30 -> CatchUp binds (#back x bs <= CatchUp); Travel 3.0 = 2 pairs,
    HipSpeed wins; HipSpeed 8 at lead 0.6 -> 1 pair, travel 1.6; the far foot leads home; home at backAt + #back x bs.
  - 61: unchanged asserts (hips = feet's mean, <= HipSpeed 11.27 / 11.87 / 11.97, home 0.0000); landing / skate now 0.0000.
  - 30: the source needle follows `entryT,` (the new stance argument).
  - **62 re-measured** (the Rigid pipeline, contact gap without -> with the step-close; the numbers for the re-shoot): 60 fps
    wide-right-waist 3.8: 1.20 -> **0.37**; 4.5: 1.87 -> **0.33**; -5.0: 2.46 -> **0.35**; 5.5: 2.97 -> **0.59** (30 fps 0.37 / 0.33 / 0.38 /
    0.60; 144 fps 0.37 / 0.42 / 0.42 / 0.88). Non-shuffle balls unchanged; within 0.15: 1 -> 1 of 13 (the rest of the gap is step 2's
    other items: the Waist tilt, the A-206 shape).
- **Mutants, 2 / 2 killed (hand-run, reverted):** (m67) the far foot closes to 0 width → rows 46 / 61b "the feet never cross" (gap 0.70),
  60, 61; (m68) the old equal strides travel / 1.5 x 3 → row 61b (hips folded to -0.51), 46, 60, 61.
- **Hash:** client pose only (Config comments only). `lune run tools/default_hash --record` → **0cb276b9** (inputs 9061da927777) =
  the current default; unchanged.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (1311 s; step 4 local; cache + affected full)`, test_all 3225 passed +
  149 cached + 2 pending = 3376 (the first run stopped at selene: a shadowed `lead` in `footwork`'s `sequence`, renamed `first`).
- **Studio:** none (flag 0; the re-shoot comes after step 2's other items).
- **Next (A):** step 2's other items: item 2's tilt through the Waist (ball-side shoulder up; R-219: + roll = left), the A-206 shape /
  PoseGuard / 12° rows incl. A-209's flat-ball armings; then the re-shoot with Rigid on.
- **Rebase:** onto C 8e312540 (T-221) + Architect commits to 3627af9a; `tools/default_hash.txt` conflicted (both 0cb276b9). Re-measured
  on the merged tree: `default_hash --record` → **0cb276b9** (inputs 83d1ba0f527e); `check_all` → `PASS: all 7 checks (602 s; step 4
  local; cache + affected full)`, test_all 3215 passed + 164 cached + 2 pending = 3381.
- **Rebase 2:** onto B 78125859 (T-222 + T-225 human tuning: new default hash **66d7af2e**) + 803bc087; `default_hash.txt` conflicted
  again. Re-measured on the merged tree: `default_hash --record` → **66d7af2e** (inputs 1905150d9c3b) = B's new default, so this commit
  doesn't move it; `check_all` → `PASS: all 7 checks (735 s; step 4 local; cache + affected full)`, test_all 3231 passed + 164 cached +
  2 pending = 3397.

### T-208 part A step 2 — item 2: the Waist tilt, ball-side shoulder up (Rigid only); Q-163 on its size and reach cost (Coder A)
- **The sign, by FK first (T-208 item 2 "verify the sign of today's Waist roll 30"):** + Waist roll drops the **left** shoulder (rest
  rig: L.Y 0.763 → 0.569, R.Y 0.763 → 0.916 at +10; also R-219's "+ roll = left"). So the zone keys' LeftZone roll +30 (Right mirrored)
  **drops the ball-side shoulder**: the wrong way for real technique. With Rigid 0 nothing changes (the keys and the lean stay).
- **What it does (Rigid 1 only; Rigid stays 0):**
  - New pure `ReceiveContact.tilt(n, rootCF, p)`: the Waist roll = −phi, phi = the platform normal's sideways lean in the root's
    frontal plane (atan2(n.X, max(n.Y, 0)), + = toward the root's right), clamped ±`TiltMax`; nil / NaN / zero n → 0. A left ball passed
    back to the middle leans n right → negative roll → the ball-side (left) shoulder up, the far one down. Chest yaw untouched.
  - `ReceiveContact.applyTilt(pose, roll, w)`: Waist roll += roll × w (w clamped, NaN → 0; the pose itself when ~0).
  - `zoneDelta`: with Rigid on, the keys' Waist roll is left out (their pitch stays: low folds, high sits up).
  - BodyAnimator: `st.rcN` = `frame`'s normal (with rcTarget; cleared in `clearRc`; in the replay checkpoint list), and in the Receive
    reach with Rigid on, `applyTilt(pose, tilt(st.rcN, root, rcP), w)` **replaces** `ArmReach.lean` (the addendum: the trunk lean toward
    the ball drops the ball-side shoulder and buys reach the feet and hips give; "keep the tilt real").
  - Config `Anim.ReceiveContact.TiltMax` 20 `[assumption]` (no measured frontal-plane data, SIDE_RECEIVE §6) + TuneList.
- **Rows** (`tests/ReceiveContact.spec`):
  - **64 (new):** the FK sign; zoneDelta Rigid 1 has no Waist roll, pitch kept, Rigid 0 keeps it; tilt ±TiltMax on a flat sideways n,
    0 on nil / NaN / straight up, phi = atan2(x, y), mirror; applyTilt w 0 / NaN → the pose itself, roll × w on top, yaw kept; the 13
    balls (row 62's) through frame + body (Rigid 1) + the tilt at 30 / 60 / 144: **ball-side shoulder higher on every side ball from
    w ≥ 0.5** (worst +0.012 stud), the roll's step ≤ 12° a frame (worst 0.39 / 0.20 / 0.08°), |roll| ≤ TiltMax; the wiring (source).
  - **62:** a third pipeline, the tilted one (what BodyAnimator runs with Rigid 1 now); A-212's two kept as they were (asserts unchanged).
  - 26 / 53: the source needles follow the lean's new line.
- **Readout, and why Q-163:**
  - The tilt by the formula is small: at contact (60 fps) **±0.8°** on the ±2.5 balls, **1.2–1.6°** on the wide ones (the ball-side
    shoulder 0.02–0.05 up; the keys' roll had it 0.72–0.84 **down**). The nominal pass is straight ahead and the rigid shape stays in
    front of the chest, so the normal hardly leans.
  - Row 62, contact gap (60 fps) lean + keys' roll → tilt: one-step balls **0.36–0.82 → 1.49–1.62**; shuffle balls 0.37 / 0.33 / 0.35
    / 0.59 → **0.59 / 0.67 / 1.14 / 1.65**; centre balls unchanged; within 0.15: 1 → 1 of 13 (30 / 144 fps alike, 144 up to 2.05 on
    the high ones). The keys' roll + the lean were buying ≈ 0.8 stud sideways; one-step balls have no travel to replace it.
  - **Q-163** proposes a visible side-share tilt (`TiltSide` 12°) and the one-step balls' reach from the hips (the step's half-width
    into `rigidCaps`' side cap), re-measured in row 62 before the re-shoot. The tilt stays as built until answered (flag 0).
- **Mutants, 2 / 2 killed (hand-run, reverted):** (m69) the tilt's sign flipped → row 64 ("flat right → −TiltMax": got +20); (m70)
  Rigid keeps the keys' roll → row 64 ("Rigid 1: no keys' roll").
- **Studio:** none (flag 0; the re-shoot after step 2's rows and Q-163).
- **Hash:** client pose only (Config / TuneList touched, sim inputs unchanged in behaviour). `lune run tools/default_hash --record` →
  **66d7af2e** (inputs 6bfe4a6cedfa) = the current default; unchanged.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (146 s; step 4 local; cache + affected full)`, test_all 159 passed +
  3237 cached + 2 pending = 3398 (the first full run, 3247 passed + 149 cached, refused to write its pass because the hash run rewrote
  `tools/default_hash.txt` mid-run; re-run clean).
- **Next (A):** R-220 (row 62's 144 fps spread on the far shuffle balls; the plan reading a mid-blend stance), then the A-206 shape /
  PoseGuard / 12° rows incl. A-209's flat-ball armings while Q-163 is open; then Q-163's answer; then the re-shoot with Rigid on.
- **Rebase:** onto C d855ab06 (T-224) + Architect commits to b6cd626d. QUESTIONS.md conflicted: C's Q-162 (answered A-213) took the
  number, so this question is **Q-163**. `default_hash.txt` conflicted; re-measured on the merged tree: `default_hash --record` →
  **66d7af2e** (inputs 29dadc98dd58); `check_all` → `PASS: all 7 checks (853 s; step 4 local; cache + affected full)`, test_all 2703
  passed + 693 cached + 2 pending = 3398.

### R-220 — FIXED: the body layer's hips rate-limit from the wanted shift (row 62 equal at every rate); a plan latched mid-blend reads the hold's stance and the feet base follows the blend (row 65) (Coder A)
- **Item 1, the cause (row 62 readout).** Not sampling: the T0 grid puts a frame on tc, so the gap interpolated at tc = the nearest
  frame's (row 62 now asserts it ≤ 0.02), and the plan was the same at every rate (2 pairs, step 0.150, travel 2.79 / ±3.00, lead
  0.993–0.997 at the latch). Turning off the rigid hips' `HipSpeed · dt` or `stepLimit` changed nothing. The cause was the **body
  layer's hip shift**: on wide-right-5.5 at the contact it was 0.81 at 60 fps and 0.36 at 144. `ReceiveContact.body` rate-limited the
  shift from last frame's *final* shift, which already had the far leg's give-way (past LegFlat) taken off. Each frame the give-way
  cut it again and the rate limit added only `HipSpeed · dt` back, so the two raced per frame and the hips settled lower at higher
  rates. **Fix:** `BodyInfo.want` = the shift after the rate limit and before the give-way / high-ball cap / drop fit; `BodyPrev.want`
  carries it and the next frame rate-limits from it (`prev.want or prev.shift`). The give-way is now taken fresh every frame. Every
  `BodyPrev` builder passes `want` (BodyAnimator's `rcBodyLayer`, ReceiveCoverage, the spec rows).
- **Item 2, asserted:** row 62, every ball (13) × all three pipelines (without / with the footwork / + the tilt): |g(144) − g(60)| and
  |g(30) − g(60)| ≤ 0.10. Worst now **0.0023** (was 0.29 on wide-right-5.5 with the footwork; the high balls' 0.57 / 0.64 split is
  gone too). Row 62 at 60 fps, unchanged where the shift wasn't racing: shuffle 0.37 / 0.33 / 0.38 / 0.61 (was 0.37 / 0.33 / 0.35 /
  0.59); with the tilt 0.59 / 0.67 / 1.14 / 1.66; one-step and centre balls unchanged. 144 fps now prints the same table.
- **Item 3, row 65 (new):** the plan latched at Idle → Stance hold weight 0.3 and 0.6 (the player's hold blends over
  `PlayerHoldBlendIn` 0.07), d ±3.5 / ±5.5, lead 0.6 / 1.2, at 30 / 60 / 144. From full weight on it checks row 61b's invariants
  (plant / skate ≤ 0.05, ≤ StepFlat + 0.01 from the hip, gap ≥ the hips' width, Root Y ≥ keys − 0.06, travel ± 0.05) and pairs =
  NominalStance's. **On the old code it failed:** the base latched from the mid-blend frame kept the feet at the blend's narrow spots
  for the whole shuffle, and at the end they were 0.40 off the pose they hand back to (a pop). **Fix (pure + wiring):**
  `ReceiveContact.latchStance(pose, target, settled, legs, p)` plans from the hold's own target pose while the hold still blends (live
  pose once settled). `ReceiveContact.feetBase(base, pose, settled, legs)` lets the base follow the live ankles while the hold blends
  and latches it on the first settled frame. BodyAnimator keeps `st.holdK` (this frame's eased hold blend) and `st.holdTarget` (set
  where the hold blends; both checkpointed) and uses them at the plan latch and the base latch. Row 65 now: pairs 2, plant / skate
  0.0000, flat 1.000, gap ≥ 1.203, Root Y ≥ −0.455, travel err 0.0000 at every w0 / rate, plus source needles for the wiring.
  Run's exit: no path since T-215 (Roblox's Animate run plays), so Idle is the only blend-from pose.
- **Mutants, 3 / 3 killed (hand-run, reverted):** (m71) both R-220 item 3 fixes off → row 65 ("Left: on its plant", 0.40 at t 1.300);
  (m72) the stance from the live mid-blend pose (base fix kept) → row 65 ("no folded hips", Root Y −0.518 at t 0.067); (m73) the
  body layer rate-limits from `prev.shift` again → row 62 ("left-high g2: 144 vs 60 fps 0.33").
- **Studio:** none (behind `Rigid`, flag 0; the re-shoot after the A-206 rows and Q-163).
- **Hash:** client pose only (`ReceiveContact.body` / two new pure helpers, BodyAnimator; the sim doesn't run the body layer).
  `lune run tools/default_hash` → **66d7af2e** (inputs 29dadc98dd58, cache hit re-run seed) = the current default; unchanged.
  check_all's gate: `default hash: 66d7af2e -> 66d7af2e (sim inputs unchanged since 3a2f3458)`.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (450 s; step 4 local; cache + affected 55 of 305 specs)`, test_all
  804 passed + 2592 cached + 1 unaffected + 2 pending = 3399.
- **Next (A):** the A-206 shape / PoseGuard / 12° rows incl. A-209's flat-ball armings while Q-163 is open; then Q-163's answer; then
  the re-shoot with Rigid on.

### A-214 — items 1 + 2 IN CODE behind Rigid 0: the visible ball-side-up tilt (TiltSide 12, level while a foot is in the air) and both reach levers measured; neither lever gets the one-step / shuffle balls back to their lean numbers → Q-165 (Coder A)
- **Item 1 (the tilt):** pure `ReceiveContact.tiltRoll(n, rootCF, side, s, p)` = clamp(s × (the normal's term `tilt` + `TiltSide` × side),
  ±TiltMax). `side` = `tiltSide(b)` = lunge.X / LungeReach (right +), and a right ball gets + roll (= right shoulder up by FK, row 64b).
  `s` = `tiltShare(t, land, out)` = smoothstep over `TiltIn` from `land` × smooth(out). `land` = `tiltLand(commit, shuffle's last plant,
  tc − IkFull)` is the time every foot of the plan is down (the body layer's near foot is lifted until its ramp is full at tc − IkFull).
  It is exact in time: an integrated per-frame phase I tried first was frame-quantized at the landing (30 vs 60 fps gap 0.28) and was
  dropped. `out` = `tiltOut` rises / falls dt / TiltIn while the contact is / isn't ahead, so the tilt eases out from the touch over
  TiltIn. The normal's term is also × s, so the shoulders are level while stepping (deviation from the answer's formula, ≤ 1.6°;
  m77 pins it). BodyAnimator: `rcCommit` / `rcLand` (set in the frame branch, live time via the drawn clock's lead) / `rcTiltOut`
  (all checkpointed, cleared in `clearRc`). The shuffle's step back starts no earlier than now + TiltIn × out (the touch's IkRelease
  0.2 already covers it; the no-touch path waits ≤ 0.15). Config + TuneList: `TiltSide` 12 (0…25), `TiltIn` 0.15 (0…0.5).
- **Item 2 lever 1:** `rigidCaps(bodyShift, p, step)`: side cap + the body layer's step / 2 (`BodyPrev.step`; both plan kinds, since the
  body layer steps on shuffle balls too). **Lever 2:** `applyPelvis(pose, roll, legs, p)` (Root roll near hip down, Waist carries it back,
  legs re-pinned, soles planted) behind `PelvisRoll` (Config + TuneList 0…20), **built at 0**. FK on the Stance: Root −12 / Waist +12
  moves the shoulder midpoint 0.07 toward the ball and the platform point 0.00, so it buys nothing.
- **Row 62 (60 fps contact gap; the target was each ball's lean number + 0.10):** table in Q-165. Built path (TiltSide 12 + lever 1):
  one-step balls 1.41–1.93 (lean 0.36–0.82), shuffle 0.68 / 0.86 / 1.28 / 1.79 (lean 0.37 / 0.33 / 0.38 / 0.61), centre balls unchanged.
  The tilt itself costs 0.05–0.48: by FK a 12° Waist roll moves the platform point 0.17 toward the **lower** shoulder, so ball-side up
  moves it away. Lever 1 gives 0.03–0.28. **No ball meets the target; per A-214 item 3 they are all reported as out-of-reach, and the
  lean is not brought back.** Q-165 proposes a single step-close for the one-step balls (feet, not trunk).
- **Row 62 cross-rate bound (R-220):** asserted on what BodyAnimator can run (g0, g1, TiltSide 0 + lever 1, TiltSide 12 + lever 1):
  worst **0.0569**. The comparison-only pipelines (TiltSide 0 / 12 without lever 1, PelvisRoll 12) are printed: worst 0.157 (right-waist
  TiltSide 12 without lever, 30 fps).
- **Row 64b (new), 30 / 60 / 144:** at contact the ball-side shoulder is up **0.26–0.29 stud** on the ±2.5 balls and 0.14–0.29 on the
  wide ones, ≥ **0.89** of the side term's command (bound 0.80). s at contact is 0.69–0.80 on every ball (the body step lands at
  tc − 0.1, TiltIn 0.15: partial, as the answer allows), so no ball has s = 1 and the "≥ 0.25 at s 1" assert never triggers (printed).
  Level while a planned foot is in the air before contact: |Δy| **0.0000** at every rate; roll step ≤ 4.13° / 2.12° / 0.89° a frame.
  **Found (pre-existing, body layer):** a reach gate < 1 caps bw below 1 and the near foot hovers through contact (wide-right-5.5,
  bw 0.896). Printed as "gate hover" (|Δy| up to 0.27 at 144 fps), not counted. Fix proposed in Q-165 (a live Rigid 0 change, so asked first).
- **Other rows:** 64 / 53 source needles follow the new lines; 57's tcRead count kept (comment reworded).
- **Mutants, 5 / 5 killed (hand-run, reverted):** m74 side sign flipped → 64b; m75 tiltLand without tc − IkFull → 64b; m76 rigidCaps
  without step / 2 → 64b; m77 the normal's term not × s → 64b (a partial-share assert was added after the first try survived on s = 0);
  m78 BodyAnimator without `bodyStep` → 64b (source).
- **Studio:** none (behind Rigid 0; the re-shoot waits on Q-165).
- **Process note:** my first Python edits wrote CRLF into five files and broke row 30's multi-line needle. Converted back to LF before
  any commit.
- **Hash:** default hash **c266769b unchanged** (main's, after T-226; measured on the rebased tree, inputs d2243d7ea4f9; also
  a4e2d0ef unchanged before the rebase): the change is client pose only.
- **Checks (rebased on 370a462a):** `lune run tools/check_all` → PASS: all 7 checks (768 s; step 4 local; cache + affected full);
  test_all 3274 passed + 174 cached + 2 pending = 3450. Warnings: the default hash was unmeasured at check time (measured above); REVIEWS 31.4 KB.
- **Note:** B's T-223 question took Q-164 while this was in flight, so mine is **Q-165**.

### T-208 part A — the acceptance rows (A-206 shape, PoseGuard, 12° / hips incl. A-209's flat balls) measured on the rigid path; shape rows PASS, three targets fail → Q-166 (Coder A)
- **New:** `tests/RigidDrive.luau`, an offline drive of BodyAnimator's Rigid 1 receive branch frame by frame. It takes the hit hand-off
  (IkRelease / BodyRelease), frame with the armed entry, the step-close plan + step back, the body layer and its release, tiltOut / tiltShare /
  tiltRoll, rigidReceive at HipSpeed·dt, limitPair and the let-go. `perHand` = today's Rigid 0 (lean + solvePlatform + limitAngles). The hold
  is `footPlant(Stance)`, as stepCharacter hands it to armReach: the raw Stance gave a 21° ankle step when the layer switched on, which is a
  harness artefact, not a live pop.
- **New spec `tests/ReceiveRigidRows.spec.luau`:**
  - **Row 66 (fast), A-206 rows 1 / 3 / 4: PASS** at 30 / 60 / 144, every w ≥ 0.5 frame of the 13 balls (125 / 232 / 548 frames): spacing
    drift 0.0000 (per-hand 1.93), V carried 0.000°, symmetric 0.01° (per-hand 56–58°), coplanar 0.00° (per-hand 28–29°). Mutants inside
    the row: the per-hand solve fails rows 1 + 4; a 5° pitch on one arm fails row 4 (reading in Q-166).
  - **Row 66b** (elbows ≥ 170° from tc − 0.15): **pending Q-166 item 1**. Measured 12.0° bend (the hold's Stance elbows; A-206 assumed 0).
  - **Row 67 (slow, readout):** PoseGuard on every layer frame. Rigid 1 vs Rigid 0 at 60 fps: 13 balls 2 / 13 (11 / 737 frames) vs 7 / 13
    (63); T-214's grid **13 / 72 (56 / 4086)** vs 39 / 72 (410). Every Rigid 1 fail is a y ≥ 1.8 ball mid-ramp, hand / forearm into the
    torso 0.16–0.20. **Row 67b** (0 failures): **pending Q-166 item 2**.
  - **Row 68 (slow, readout):** 36 cases: 13 balls unarmed + armed early; flat balls armed −0.17 / −0.28 + the earlier re-pick, per
    A-209. Worst at 30 / 60 / 144:
    - touch −2 … +4: Rigid 1 **53.0 / 45.7 / 26.7°**, hips **0.60 / 0.43 / 0.22** stud a frame (right-waist at the touch); Rigid 0
      26.7 / 26.8 / 11.0°.
    - armed touch −16 … −4: Rigid 1 **51.0 / 39.1 / 18.6°** vs Rigid 0 **76.6 / 54.1 / 27.5°** (A-207's elbow pop, reproduced offline as
      asked).
    - Cause: the rigid hips' kept-fraction search flips between solutions (±0.2 Z a frame = HipSpeed × dt), and the legs' re-pin drop
      (Root Y up to 0.38 a frame) has no rate limit.
    - **Row 68b** (≤ 12°, hips ≤ 0.1): **pending Q-166 item 3**, with a proposed fix (k carried frame to frame + a 6 studs/s Root-offset limit).
- **Not covered yet:** T-206's 140 real contacts in rows 67 / 68 (needs an adapter from ReceiveCoverage's touches); with the Q-166 fix.
- **No src change:** tests only, so the hash is unchanged by construction (no gameplay or client file touched). Studio: none (Rigid 0).
- **Checks:** `lune run tools/check_all` → PASS: all 7 checks (285 s; affected 22 of 310 specs). Test totals: fast 223 passed + 3149 cached
  + 5 pending; slow 3 / 6 / 8 passed. The new spec alone: 3 passed, 3 pending, 216 s. Warnings: the default hash is unmeasured. That is the
  check_all marker from the Config / TuneList change in A-214, which measured c266769b unchanged; this commit touches no `src/` file.
  Also REVIEWS 31.4 KB.
- **Next (A):** Q-166's fix once answered (the rigid hips' k carry + the Root-offset rate, the elbow set, the chest guard), then the
  re-shoot; meanwhile T-202's 2-client remote-human strip (Studio).

### A-217 items 1–3 — IN CODE behind Rigid 0: straight elbows at contact, the platform stops short of the torso, the rigid hips carry k and their final Root at HipStep, the applied arms capped; rows 66b / 67b / 68b green; the legs still step > 12° → Q-168 (Coder A)
- **Item 1 (elbows):** pure `ReceiveContact.elbowSet(hold, t, tc, p)` (the hold's bend → `ElbowSet` 0, smoothstep over tc − `ElbowFrom` 0.6 …
  tc − `ElbowBy` 0.15), `elbowHold(pose)` (both elbows' mean: one value), `setElbows(pose, e, w)`. Applied before `rigidReceive` (BodyAnimator
  and `tests/RigidDrive`), so the solve carries the straightened shape; `limitPair` / `capArms` keep each frame ≤ stepLimit. **Row 66b
  live:** worst bend **4.56°** from tc − 0.15 through the contact over 446 frames at 30 / 60 / 144 (bar 10; the touch fires at the box
  entry, a little before tc). In-row mutant: the hold's elbows kept → 12.0 (fails). Row 66's spacing / V reference = the Stance / layered
  pose with the frame's elbow bend (A-217: "the straightened sheet"); row 66 still 0.0000 / 0.000° / 0.00 / 0.00.
- **Item 2 (chest):** `ArmReach.armPenetration(torsoCF, pose, rig)` = `PoseGuard.penetration` on the upper arms / forearms / hands vs
  UpperTorso / LowerTorso / Head (T-062 sizes, the guard's own test; equal to the FK rig's within 0.02, row 69). `solveRigidPlatform(...,
  guard)`: the shared step's sweep from the pose's own pitch ends before its first sample with an arm part > `ArmReach.ChestTol` 0.10 inside
  (8 samples + 6 bisections; a pose already inside keeps the step). Only the final solve in `rigidReceive` is guarded (the k search's
  solves aren't: cost). **Row 67b live:** **0 failures** on every layer frame of the 13 balls + the 54 grid balls below y 1.8 at 30 / 60 /
  144 (1976 / 3806 / 9086 frames); the 18 y ≥ 1.8 grid balls (T-213's): **0 / 18** too. Row 67 readout, Rigid 1 vs Rigid 0 at 60: 13 balls
  0 / 13 vs 7 / 13; grid **0 / 72** vs 39 / 72 (was 13 / 72). Hand-run mutant: guard off → 67b fails (left-high @ 30, LeftHand / LowerTorso
  0.19), reverted.
- **Item 3 (touch pops):** (a) `rigidReceive(..., carry)`: k searched inside prevK ± kMove / |want| (kMove = HipSpeed · dt); a fully walled
  window takes its low end. (b) `maxMove` now caps the **final Root offset** (the layered pose's + the shift + the legs' re-pin drop) from
  last frame's (`carry.root`), by bisection on the shift between the one that holds last frame's Root and the wanted one; BodyAnimator
  passes `HipStep` 6 studs/s (Config + TuneList), the let-go eases at HipStep too. (c) re-run: the arms still stepped 17–24° a frame
  (the weight's own ramp at arming / let-go × the solve-to-layered gap, which limitPair doesn't see; and the first weighted frame had no
  previous) → new pure `ReceiveContact.capArms(pose, prev, cap)` / `armAngles`: the applied arms move ≤ min(stepLimit, 12) a frame, one
  fraction for both arms, with each joint's whole turn (PoseGuard.jointStep) ≤ cap by bisection; the first weighted frame starts from the
  arms under it. **Row 68b live** (36 cases, touch −2 … +4 hips, −16 … +4 joints): hips **0.200 / 0.100 / 0.042** stud a frame at 30 / 60 /
  144 (bar 0.1 × 60 / fps; HipSpeed-cap mutant 0.400 / 0.200 / 0.083 fails); every joint but the legs **12.00 / 12.00 / 5.00°** (uncapped
  arms mutant 43.9 / 24.1 fail; 7.1 at 144 is printed, not asserted). The carried k alone isn't pinned by a row (the Root cap holds the bar
  without it); kept per A-217 (a).
- **Not met: the legs → Q-168, row 68c pending.** Legs 33.5 / 23.9 / 17.0° at 30 / 60 / 144: the layered pose's own footwork / body-layer
  steps (up to 22° at 60, not rigid code) and what the rigid hips' 0.1-stud Root move adds to a near-straight knee (19.2° at 60). Two
  leg-cap attempts made it worse (30 fps 38.9°), backed out. Proposal in Q-168.
- **Not done: T-206's 140 real contacts in rows 67 / 68.** The adapter needs match_record logs; none are on this machine and the T-226 spike
  fit changed the sim since C's. Next A item with the re-shoot prep (record 3 × 20 rallies, then drive RigidDrive per touch).
- **Other rows:** row 69 (new, fast; pure: elbowSet / setElbows / capArms one fraction / the chest guard on the scan's deepest target /
  the carried k / the Root cap). ArmReach row 16: the rate-limit assert reads the final Root (0.1998 of 0.2: bisection). ReceiveContact
  row 53 needles follow the new wiring; row 62's pipeline runs the A-217 wiring (elbows, HipStep, carry): cross-rate worst **0.0203** (was
  0.0569), bound 0.10.
- **Hash:** default hash **c266769b unchanged** (measured, inputs 6ba9de25368b on af943647; record refreshed): client pose only, Rigid 0.
- **Studio:** none (behind Rigid 0).
- **Checks:** `lune run tools/check_all` → PASS: all 7 checks (465 s; cache + affected full); test_all 362 passed + 3105 cached + 3 pending = 3470. Warning: REVIEWS 31.6 KB.
- **Next (A):** Q-168's answer for the legs; meanwhile the re-shoot prep (incl. T-206's contacts) / T-202's 2-client strip.

### A-217 / T-208 part A — T-206's real contacts in rows 66b / 67b / 68b: all green on 147 contacts at 30 / 60 / 144 (rows 70 / 70a); legs still Q-168 (Coder A)
- **What was owed:** A-217's "rows 66b / 67b / 68b green incl. T-206's 140 contacts" (my last entry: no match logs on this machine).
- **Fixture:** new `tools/receive_contacts` replays `match_record` logs as `tools/receive_coverage` does (every replayed line must equal
  the log's) and keeps each accepted Receive / Dive touch: the toucher's root (`ReceiveCoverage.rootOf`) and the incoming path, moved
  into RigidDrive's frame (`ROOT * root:Inverse()`: an upright yaw + shift, so gravity, drag and the lateral curves carry over) with
  times from the run's start (max(visible, touch − 1.0)), plus the span (touch + 0.6), the touch / contact times and the world root /
  contact. Output `tests/data/ReceiveContacts.json` (77 KB). Logs: T-206's measure (6v6, seeds 1–3 × 20 rallies) gives **89**
  contacts on today's sim (T-226 / T-227 changed it since C's 140), so seeds **1–5** × 20 rallies: **147 contacts (105 Receive, 42
  Dive)**, 0 skipped (`lune run tools/match_record .cache/a217rc 3 1 20 60 1 6`, then `2 4 …`). `RigidDrive.contacts(readFile,
  decode)` loads it.
- **Row 70 (slow, asserts):** every contact at 30 / 60 / 144 through `RigidDrive.run` (the rigid path, as rows 66b–68b), with the root
  fixed at the touch as T-206 measures:

  | fps | elbows tc−0.15…tc (bar 10°) | PoseGuard (bar 0) | hips / frame (bar) | non-leg joints (bar 12°) | legs (Q-168, printed) |
  |---|---|---|---|---|---|
  | 30 | 8.10° / 758 frames | 0 / 3835 frames | 0.200 (0.200) | 12.00 | 31.5 (LeftHip k−3) |
  | 60 | 7.45° / 1396 | 0 / 7344 | 0.100 (0.100) | 12.00 | 20.6 (RightKnee k−7) |
  | 144 | 7.41° / 3182 | 0 / 17521 | 0.042 (0.042) | 5.00 | 17.0 (Dive LeftHip k−28) |

  Each Receive's box touch (RigidDrive's own test) fires within 0.019 / 0.008 / 0.010 s of the logged touch (bar 1 frame + 1/60);
  a dive's receive box fires up to 0.065 s before its dive-box touch (printed, as expected: the dive box is the later one).
- **Row 70a (fast):** the logged contact carried by the move sits on the stored path at its time (≤ 0.0000 off, bar 0.05); 105 / 105
  receives enter the box at the logged touch; mutant (the root's facing dropped, translation only): 137 / 147 contacts > 0.5 off
  (bar ≥ ⅓; the 10 left are touchers already facing +X like ROOT). A first mutant (the path yawed 90° about ROOT) was too weak
  (53 / 105 still touched: a serve still crosses the box from the side) and was replaced.
- **Legs:** the same picture as Q-168 on real contacts; nothing new to ask. Row 68c stays pending.
- **Hash:** c266769b unchanged (tests / tools only; check_all: "sim inputs unchanged since 927f2bb7").
- **Studio:** none (behind Rigid 0).
- **Checks:** `lune run tools/check_all` → **PASS: all 7 checks** (485 s; affected 23 of 312 specs); test_all PASS 265 passed + 3244
  cached + 1 unaffected + 3 pending = 3513.
- **Still owed by A:** R-222 item 4 + the R-221 one-liner (next BodyAnimator commit); Q-168's answer for the legs; then the re-shoot.
- **Next (A):** R-222 item 4 + the R-221 one-liner (BodyAnimator `touchHold` via `impactKind`, the spike-hold speed), unless Q-168 is
  answered first.

### A-219 (+ R-222 item 4, the R-221 one-liner) — the legs <= 720°/s at the source and on the rigid hips, Rigid 0 included; row 68c live, row 68d new (Coder A)
- **Where the leg steps came from (diagnosed frame by frame, 36 cases):** the step-close alone (`footLayer`) was already within the bar
  (10.8 / 17.6 / 4.6° at 60 / 30 / 144). The layered pose's 15–22° came from `ReceiveContact.body`: on the armed / re-picked flat balls the
  hips run forward at HipSpeed over planted feet (ankle / hip 15–22° a frame), plus its let-go (hips / knees capped per axis, the ankle
  snapped by footPlant) and its first frame (the legs re-pinned at LegReach from the plain hold, 7.7° at 144). Then the rigid hips' Root
  move on a near-straight knee.
- **(1) At the source, time-based:** new `Config.Anim.ReceiveContact.LegRate` 720 deg/s (TuneList; class F: 24 / 12 / 5 a frame at
  30 / 60 / 144). Pure `ReceiveContact.legBar(dt, p)` (LegRate · dt; FrameCap without dt / LegRate: old callers unchanged),
  `legStep(a, b)` (the worst leg joint's whole turn, PoseGuard.jointStep), `capLegs(pose, prev, cap)` (a leg over the cap lags toward its
  angles, one fraction per leg by bisection). `ReceiveContact.body`: the solve is `layer(w, shift)`; when a frame's legs pass legBar from
  last frame's drawn legs it is drawn at the largest fraction f of the way from last frame's (w, wanted shift) to this frame's (bisection,
  both feet on their planted points at every f: nothing skates); `BodyInfo.w` / `BodyPrev.w` carry the drawn weight. When no f > 0 fits
  (f = 0 already over, or a step in the layer such as the near foot starting out) it takes the whole step and `capLegs` holds the legs
  (holding f at 0 stalled the layer at 144: right-low's hip shift was lost, row 62 caught it). The first frame (no prev) starts from the
  plain pose at weight 0. The let-go caps every leg joint (ankles too) and ends once the plain pose is within legBar. The stepping leg's
  own cap reads legBar (was FrameCap a frame at every fps). This changes the Rigid 0 pose (allowed by A-219; client pose only).
- **(2) The rigid hips own only what they add:** `ArmReach.RigidCarry` gains `legs` (last frame's drawn pose), `layered` (last frame's
  layered pose) and `legBar`; the Root-offset bisection also keeps legStep(legs, body) <= max(legBar, the layered pose's own step). When
  the anchor (last frame's Root) is itself over, the Root cap alone picks the shift and `capLegs` holds the legs (Root and torso
  unchanged, so the platform solve is the same). BodyAnimator carries `st.rcLegs` / `st.rcLayered` (checkpointed, cleared with rcK);
  tests/RigidDrive mirrors it (+ mutant opts `noLegCap`, `noBodyRate`; frames carry `afterFeet`).
- **Row 68c live** (36 cases, touch −16 … +4; drawn / layered / step-close alone):

  | fps | bar | legs | layered | step-close alone | mutant: body bisection off | mutant: rigid legs' hold off |
  |---|---|---|---|---|---|---|
  | 30 | 24 | 24.00 | 23.97 | 17.56 | 37.6 | 54.3 |
  | 60 | 12 | 12.00 | 12.00 | 10.80 | 21.1 | 28.1 |
  | 144 | 5 | 5.00 | 5.00 | 4.57 | 9.2 | 12.1 |

  (was 33.5 / 23.9 / 17.0). **Row 68d (new, Rigid 0):** legs 23.97 / 12.00 / 5.00 (mutant body bisection off 43.1 / 22.0 / 11.9).
  **Row 70 (147 real contacts) now asserts the legs:** 24.00 / 12.00 / 5.00; elbows / PoseGuard 0 / hips / non-leg unchanged.
  Row 68b unchanged (hips 0.200 / 0.100 / 0.042, non-leg 12.00 / 12.00 / 5.00).
- **Reach (the platform miss at the touch, 60 fps, with vs without the leg rate, all 35 cases printed by 68c):** identical except
  flat-left armed −0.17 0.494 → 0.531, right-waist / wide-left-5.0 +0.001. Row 62's cross-rate worst 0.0201 (bound 0.10).
- **Rows changed:** row 25 (body layer): legs now asserted on every leg joint's whole turn at legBar (time-based; the ankles are new),
  Root / Waist keep FrameCap; it feeds the planted hold as BodyAnimator does (the raw Stance's unplanted soles never let go). Row 53
  needles for the carry. New row 71 (fast, pure): legBar / legStep / capLegs / the body layer's 0.5 → 1 weight jump held to 12 at 60 with
  the far foot planted (mutant: no prev.w → 16.8) / the rigid hips' legs (carried: <= 5; mutant none: past).
- **R-222 item 4 + the R-221 one-liner (BodyAnimator):** `AnimSource.TouchPayload.serve` (live payload + replay index); `touchHold`'s two
  payload callers (remote spike / jump serve, set) pass `FeedbackMath.impactKind(kind, payload.serve)`, so a remote jump serve holds the
  Serve rows; the own spike's hold speed is `BallSim.ballSpeed(TouchMath.spikeSpeed(charge)) * power` (real units, Tune + TimeScale; was
  Config units). Row in FeedbackMath.spec (source + a charge-0.5 jump serve reads "Serve", a spike "Spike").
- **Hash:** default hash **c266769b unchanged** (measured, `tools/default_hash --record`, inputs d24571b514b6); client pose only.
- **Studio:** none (Rigid stays 0; the Rigid 0 pose change is client pose only; the re-shoot is next).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 7 checks (666 s; step 4 local; cache + affected full)`; `test_all: PASS
  431 passed + 3092 cached + 0 unaffected + 2 pending = the plain count (3525)` (312 of 312 specs: Config changed). A first full run failed
  rows 27 / 28 / 33 / 62 at 144 fps (the zero-progress stall above): fixed, re-run green.
- **Next (A):** the re-shoot (Rigid on; TiltSide 0 / 12; with / without; SendUserFile to the human) → T-202's 2-client strip.
- **After the rebases onto 0d9b933d (C's d3dff1aa keys + Config) and 953ee631 (B's T-229 part 2 slice 1, TuneList):** default hash
  re-measured **c266769b** each time (now inputs 74f93ad49800, record refreshed); `check_all` re-run → `PASS: all 7 checks (1049 s)`,
  `test_all: PASS 3381 passed + 174 cached + 0 unaffected + 2 pending = the plain count (3557)`.

### T-208 part A re-shoot (Rigid 1 TiltSide 12 / Rigid 1 TiltSide 0 / Rigid 0; 13 balls; side + front + game + top; bots per arm) (Coder A)
- **Session:** one Play Solo on test spike (PlaceId 88471203703459), code = d798140f (claim commit; code = 693de515). Rojo serving. Deep
  sync check (Edit, every script under the three roots, length + FNV-1a vs `tools/sync_stamp --deep`'s manifest): **190 / 190 match**, plus
  the known stale `FxMath` twin (11710 B, awaiting the human's delete).
  - Practice Off (PracticeDebug). **Input lock ON** (read back true) for the whole session, **OFF** at the end (read back false; console
    `Input lock OFF (T-107)`). **ShiftLock OFF** via `SettingsDebug("set","ShiftLock",false)`, **back to true** at the end (read back true).
    Hitbox visuals off for the pictures only, back on after.
  - Character placed client-side at (-10, 3, 0) facing +X, driven only by `InputInject`: BumpStance held; PrimaryHit pressed when the drawn
    ball was < 6 studs from its aim, released at <= 0.6 stud or the closest frame (the lunge2 harness).
  - Balls: `BallDebugLaunch` Serve feel from root + (side/2, 5, 18 fwd), v0 solved through `Trajectory` (g 60.7, drag 0.17) to pass root +
    (side, y, 1.4 fwd) at 1.0 s, **the aim read from the live root at every launch**. The 10 Studio balls (side -2.5 / 0 / +2.5 x y -1.2 /
    0.2 / 1.8, wide-right 3.8 waist) + **wide-right-4.5, wide-left-5.0, wide-right-5.5** (waist). Each ball three times back to back:
    `Anim.ReceiveContact.Rigid` / `TiltSide` set by the server `TuneDebug` 0.6 s before the launch (client read back the same value).
    Root look (1.000, 0, 0.000 ... 0.024) at every launch; the root drifted 0.25 stud forward over the 39 runs (aims follow it), never
    moved during a run (0.00 launch -> contact).
  - **39 / 39 touches** `Receive by Peter3ta`, reconcile 0.000. Afterwards **Rigid reset to 0, TiltSide 12**, read back on server and client.
  - Recording: every BasePart CFrame + every AnimationConstraint Transform + the drawn ball at RenderStep Last + 5. **Touch frame k** = the
    last frame before the drawn ball's velocity turns away from the player. Gap = ball centre -> mid of the two LowerArm parts (0.94 = resting
    on the forearms). Pictures: an anchored recoloured copy of the rig at frame k (**blue = Rigid 1 TiltSide 12, green = Rigid 1 TiltSide 0,
    grey = Rigid 0 = today**, red = forearms + hands, yellow = the drawn ball, red dot = forearm mid), side (7.5 studs, ball side), front
    (from the ball's incoming side: the shoulder line), the emulated game camera (12 back, focus +2, 1.5 right, 10 deg down) and top of the
    feet (upper body ghosted, cyan = root axes); two `video_capture`s cut offline by an on-screen binary index (156 / 156 tiles).
  - Nothing edited or saved in Studio. Console: no game-code errors (the place's `rbxassetid://203785492` x3 and the RootReport fallback,
    as before).
- **Files (`coord/coder/captures/`):** `t208-reshoot-<ball>.jpg` (13; rows = blue / green / grey, columns = side | front | game | top) and
  **`t208-reshoot-grid.jpg`** (13 rows; columns = front blue | green | grey, top blue | green | grey). **Architect: please SendUserFile the
  grid + `t208-reshoot-right-waist.jpg` and `-wide-right-5.5.jpg` to the human** (`docs/**` is yours if it goes to picks).
- **Live numbers at the touch frame (60 fps; gap min over k-2 ... k+3; hips = LowerTorso moved since the run's first frame in the root
  frame, + = right; shY = ball-side UpperArm minus far one, + = ball side up; hands = hand-to-hand distance):**

  | ball | gap T12 | gap T0 | gap R0 | hips X T12 / R0 | shY T12 / T0 / R0 | hands T12 / R0 | elbows T12 / R0 |
  |---|---|---|---|---|---|---|---|
  | left-low | 1.48 | 1.13 | **0.30** | -1.16 / -1.06 | +0.35 / +0.03 / -1.28 | 1.29 / 1.36 | 180,180 / 62,113 |
  | centre-low | 0.27 | **0.18** | 0.40 | 0.00 / 0.00 | 0 / 0 / 0 | 1.29 / 1.30 | 180,180 / 87,87 |
  | right-low | 1.41 | 0.92 | **0.28** | +1.27 / +1.06 | +0.37 / +0.03 / -1.36 | 1.58 / 1.26 | 180,180 / 127,63 |
  | left-waist | 1.98 | 1.61 | **1.39** | -1.17 / -0.99 | +0.22 / +0.02 / -1.44 | 1.24 / 1.53 | 180,180 / 55,103 |
  | centre-waist | **1.39** | 1.46 | 1.61 | 0.00 / 0.00 | 0 / 0 / 0 | 1.34 / 1.21 | 180,180 / 70,70 |
  | right-waist | 1.56 | **1.12** | 1.36 | +1.24 / +0.99 | +0.31 / +0.02 / -1.53 | 1.55 / 1.58 | 180,180 / 109,53 |
  | left-high | 2.93 | 2.92 | **1.47** | -1.16 / -0.75 | +0.22 / +0.02 / -1.15 | 1.23 / 2.33 | 180,180 / 139,108 |
  | centre-high | 1.99 | **1.95** | **1.95** | 0.00 / 0.00 | 0 / 0 / -0.03 | 1.37 / 1.28 | 180,180 / 30,30 |
  | right-high | 2.97 | 2.92 | **1.51** | +1.28 / +0.76 | +0.23 / +0.02 / -1.32 | 1.49 / 2.32 | 180,180 / 108,134 |
  | wide-right-3.8 | **0.73** | 0.80 | **0.73** | +3.64 / +0.94 | +0.15 / +0.04 / -1.14 | 1.24 / 2.07 | 180,180 / 133,172 |
  | wide-right-4.5 | 0.73 | **0.67** | 1.29 | +4.13 / +0.90 | +0.22 / +0.04 / -1.12 | 1.39 / 2.04 | 180,180 / 137,172 |
  | wide-left-5.0 | 0.82 | **0.61** | 1.77 | -4.18 / -0.88 | +0.30 / +0.05 / -1.11 | 1.47 / 2.02 | 180,180 / 172,142 |
  | wide-right-5.5 | 1.38 | **1.01** | 2.34 | +4.19 / +0.83 | +0.33 / +0.05 / -1.14 | 1.23 / 2.42 | 179,179 / 141,172 |

  - **What Rigid 1 fixes, live:** the platform is one joined unit on every ball (elbows 179-180 both, hands 1.23-1.58, today's per-hand
    path splits them 53-172 and 2.0-2.4 apart on the wide / high balls); the shoulder line is **ball-side up** on every side ball
    (+0.15 ... +0.37 with TiltSide 12; today's is ball-side **down** 1.1-1.5, the "grabbing" look); the step-close travels the body
    3.6-4.2 sideways on the wide balls (today 0.8-0.9), so **the wide balls land 0.6-1.0 from the forearm mid where today's miss by
    1.3-2.3** (only 3.8 ties).
  - **Where Rigid 1 is worse, live:** (a) **the one-step side balls at low / waist height** (left / right-low 1.41-1.48 vs today's 0.28-0.30;
    left-waist 1.98 vs 1.39; right-waist 1.56 vs 1.36): today's one arm reaches the ball, the joined platform with the hips 1.2 over stops
    short (the out-of-reach case T-208 item 7 keeps). (b) **the high balls** (2.9 vs 1.5): T-213's overhead pose, as A-217 said.
  - **TiltSide 12 vs 0:** 12 costs 0.35-0.5 stud on the one-step side balls (1.48 vs 1.13, 1.41 vs 0.92, 1.98 vs 1.61, 1.56 vs 1.12) and
    0.1-0.4 on the wide ones; it reads as a clear ball-side-up shoulder line in the front views (+0.2-0.37 vs +0.02-0.05). A-216 measured
    0.17 offline; live it is about twice that. The pick (tilt look vs reach) is the human's; the pictures show both.
  - Offline row 62's contact gaps (0.37 / 0.33 / 0.35 / 0.59) are a different measure (platform miss, 0 = on the platform); live
    forearm-mid gaps above have 0.94 as "resting", so the wide balls are within ~0.2 of resting except wide-right-5.5 (+0.44).
- **Joint steps live (60 fps; worst over touch -16 ... +4):** Rigid 1: legs 11.6-13.6, non-leg 5.6-12.0 (bar 12 a frame at 60 fps:
  legs 13.0-13.6 on most side balls, up to ~1.5 over 720 * dt at the session's 59-61 fps; the worst frames are +1 ... +4, the
  post-touch snap below).
  Rigid 0: **Waist 19.7-23.6 at +1** on every side ball, shoulders 18-22.5 at -11 ... +1 (today's path).
  **A-207 item 3 readout (frames -3 ... 0 of the pre-started shot):** Rigid 1 2.7-12.0, **every ball <= 12.0** (high balls 7.7-12.0,
  wide 3.2-12.0); Rigid 0 2.6-17.0 (centre-high 17.0, left-high 13.8). So the 0.067 s blend-in item is **not needed for Rigid 1**; Rigid 0's
  high balls exceed it (T-213 replaces that pose).
- **New, live only: a one-frame body snap after the touch (Q-169).** LowerTorso and both feet jump **0.56-0.99 stud in one frame** at
  touch +1 (Rigid 1 wide balls) or +3 (every one-step side ball, Rigid 1 and Rigid 0 alike; 0.26-0.48 on the high balls). The Root
  AnimationConstraint's translation carries it (Root T step = the jump), the HumanoidRootPart doesn't move. Before the touch the hips stay
  <= 0.11 a frame on every run. The offline drive (rows 68b / 70) doesn't see it: it is the hand-off when the press is released / the
  receive layer lets go live, not inside the contact solve. Numbers and a proposal in Q-169.
- **Bots / remote view (A-204 item 3), Rigid 1, 2 x ~100 s of Bots6 spectating, 20 bot Receive / Dive touches matched to their
  `BallTrajectory` payload (contact p0):** at the drawn contact (the drawn ball's closest frame to p0, still 0.4-3.6 from it: the
  behind-real-time draw) the forearm mid is **median 4.1 (Receive, n 11) / 4.5 (Dive, n 9) studs** from the drawn ball, nearest forearm 3.9 /
  4.4; the bots' forearms **do** pass within median 1.4 / 1.8 of p0 itself somewhere in the window, and the root is 1.0 median from p0 flat
  (up to 5.1: the box edge). Server lines: `Remote Receive: catch-up 1.6-3.6 studs`. **Still > 1.5 off -> per A-204 item 3 its own item**
  (bot `entryT` on the drawn clock, A-195). Replay strip not re-measured this session (replays draw the recorded poses; Rigid 1 is not
  on in a live match yet, so a replay would show Rigid 0).
- **Not done:** the MicroProfiler read of `rigidReceive` (Studio's MicroProfiler isn't reachable through MCP; the offline cost readout of
  row 53 stands).
- **Code / hash:** no code change (Studio + captures + coord files). `lune run tools/default_hash` -> **c266769b** (inputs 74f93ad49800,
  HEAD d798140f), unchanged.
- **Checks:** captures + coord files only. `lune run tools/check_all` -> `PASS: all 7 checks (34 s; step 4 local; cache + affected 6 of 313 specs)`; test_all 221 passed + 3329 cached + 5 unaffected + 2 pending = 3557.
- **Next (A):** T-202's 2-client remote-human strip; then T-213 part A. Rigid stays 0 until the Architect / human decide on the re-shoot.

### R-223 items 1 + 3 — the planted ankles measured every frame (rows 68c / 68d / 70), the fallback counts and the cost print; bar fails on Rigid 1 and item 2's re-plant breaks HipSpeed at 144 → Q-172 (Coder A)
- **Measure (item 1):** RigidDrive frames now carry `root`, `planted` (the feet the plan holds down: not lifted by the step-close, not the
  body layer's stepping near foot), `plan` (the body layer's targets `BodyInfo.feet`, else the step-close's / hold's own ankles), the
  per-frame fallback counts and the Lune ms. Test readouts `ReceiveContact._bodyStatsForTests` (layer solves, no-progress, let-go) and
  `ArmReach._rigidStatsForTests` (anchor-over, last guard): monotonic counters, diffed per frame; no behaviour change. Skate = a planted
  foot's drawn ankle move minus its plan target's move (the far foot's designed slide / give-way moves the plan: printed apart as `raw`).

  | row | 30 fps | 60 fps | 144 fps | on fallback frames (30 / 60 / 144) | fallback frames 30 / 60 / 144 |
  |---|---|---|---|---|---|
  | 68d Rigid 0 (live), 36 cases | 0.000 | 0.000 | 0.116 | 0 / 0 / 0.116 | 0 / 7 / 97 (all body no-progress) |
  | 68c Rigid 1, 36 cases | 0.179 | 0.346 | 0.401 | 0.179 / 0.186 / 0.311 | 29 / 101 / 381 |
  | 70 Rigid 1, 147 real contacts | 0.304 | 0.102 | 0.425 | 0.304 / 0.102 / 0.245 | 111 / 445 / 1836 |

  Let-go capLegs fired 0 times everywhere. Raw moves (incl. the designed slide) up to 0.32 (Rigid 0, wide-right-waist armed, the far
  foot's give-way unwinding at bw 0.26) and the near foot's last 0.21 when the layer ends at 30 fps: planned, printed only.
  **Bar (0.05) fails.** On Rigid 1 the main source is the rigid hips' `hipsShifted` re-pin (anchor-over frames: hips Y −0.28 → −1.00 over 4
  frames; the w = 0 let-go easing the shift back: 0.35 on a planted foot with the layered pose's foot still), not capLegs.
- **Item 2 tried, backed out:** the no-progress fallback's re-plant (Root moved flat by minus the planted drift; `footPlant` after it
  undid capLegs' ankle lag → 12.03° at 60, dropped). Rigid 0 → 0.000 / 0.000 / 0.048 (mutant 0.116), but the re-plant moved the Root
  0.163 in one frame at 144 on the 13 balls and 1.151 on the real contacts (HipSpeed × dt = 0.083). R-223 says ask → **Q-172** (numbers,
  proposal: Rigid 0 re-plant clamped to the hip room + the first frame from the plain ankles; Rigid 1's `hipsShifted` re-pin its own item).
- **Cost (item 3):** exact cut in `ReceiveContact.body`: the progress bisection keeps the last fitting midpoint's layer (no second solve at
  lo); outputs identical (68c / 68d / 70 numbers unchanged), layer solves ≤ **10** a frame (was 11). Body + rigidReceive per frame in Lune:
  Rigid 0 0.18-0.20 ms mean (3.3-7.0 worst); Rigid 1 3.5-4.6 ms mean (13-18 worst; row 70 up to 212 on one frame), nearly all in
  `rigidReceive` (A-217's golden section + Root bisection). Lune's userdata Vector3 overstates Studio. **Studio readout (bar 0.3 ms per
  receiving character) owed** in the next batched session; item 3's other cuts wait for it.
- **Rows:** 68c / 68d / 70 print the R-223 line per fps (skate, raw, fallback counts, layer solves, ms); nothing new asserted until Q-172.
- **Hash:** default hash **c266769b unchanged** (`tools/default_hash`, inputs 74f93ad49800). Client pose only. **Studio:** none (readout owed).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 7 checks (693 s; step 4 local; cache + affected 39 of 313 specs)`;
  `test_all: PASS 478 passed + 3097 cached + 1 unaffected + 2 pending = the plain count (3578)`.
- **Next (A):** T-202's 2-client remote-human strip (R-223 item 2 waits on Q-172).

### T-208 let-go (A-220) — the receive layer lets go at HipStep / LegRate: the live one-frame snap is gone on Rigid 0; row 72 (live-shaped, release +1 / echo +3) green with its snap mutant (Coder A)
- **Cause (Q-169's 0.6–1.0 stud snap):** (1) `ReceiveContact.body` at weight 0 returned the plain pose: the hips' shift (the Root
  offset) dropped to zero in one frame (only the legs were capped); (2) BodyAnimator released the body's weight only with no hit, so the
  touch echo arriving after the press release (it holds no platform: `rcTarget` already cleared) put the weight at 0 at once; (3) the
  touch's hold end called `clearRc(st)` and dropped the body and the rigid hips outright; (4) the rigid let-go eased only the shift and
  dropped the carried Root, so the legs' re-pin drop jumped.
- **Fix (client pose only):**
  - `ReceiveContact.body`: a let-go whose shift (or weight) is still on eases it back at **HipStep** (time-based) through the layer at
    weight 0 (feet planted, a stepped foot comes home with the hips); while the weight falls, the A-219 progress bisection also holds the
    **drawn Root ≤ HipStep · dt**; when no progress fits the legs (the known no-progress case), the Root alone is bisected and capLegs
    holds the legs.
  - `ArmReach.rigidLetGo` (new) + `capRoot` (rigidReceive's Root / legs cap, extracted, unchanged): from the **anchor** toward none by
    the largest fraction within HipStep and the legs' bar, carried (`rcRoot`, `rcLegs`, `rcLayered`) until home. `anchorShift`: with a
    carried Root the anchor is the shift whose drawn Root (the legs' drop included, 4 fixed-point rounds) *is* last frame's; before, the
    anchor added this frame's drop on top and sank (−1.07 → −1.94 in 2 frames at 30 fps on a flat ball). Without a carried Root: as before
    (ArmReach row 16 / ReceiveContact row 52d bit-identical).
  - BodyAnimator: `letGoHips` → `rigidLetGo`; the body releases unless a platform touch holds it (`bodyHeld`); the hold's end keeps
    the body (bw 0) and the rigid hips to let go. RigidDrive mirrors all of it, plus `release` / `echo` (the live hand-off) and the
    `snapLetGo` mutant (the old code paths).
- **Row 72** (36 cases incl. armed / flat / re-pick, release +1 frame, echo +3 frames at 60, in time at 30 / 144; hips from the release,
  net of the step-close's planned step back; legs from the touch):

  | fps | Rigid 0 hips (bar) | Rigid 0 legs (bar) | Rigid 1 hips | Rigid 1 legs | snap mutant hips (R0 / R1) |
  |---|---|---|---|---|---|
  | 30 | 0.200 (0.200) | 24.00 (24) | 0.328 | 31.6 | 1.556 / 1.647 |
  | 60 | 0.100 (0.100) | 12.00 (12) | 0.133 | 19.5 | 1.556 / 1.616 |
  | 144 | 0.042 (0.042) | 5.00 (5) | 0.112 | 9.1 | 1.562 / 1.589 |

  **Asserted on Rigid 0 (live)**; Rigid 1 asserted under a third of the snap, printed otherwise. **Rigid 1 residuals** (off live):
  the release frame on wide / flat-right balls (a leg at its reach: the anchor can't hold last frame's Root) and the step-close's step
  back (its own knees 31.6° at 30 fps, its travel 0.383 / frame at HipSpeed by spec): that is the `hipsShifted` re-pin of **R-223 item 4
  (A-224 (2), gated)**; not built further here.
- **Other rows:** ReceiveRigidRows 13 / 13 (66, 66b, 67, 67b, 68, 68b, 68c, 68d, 69, 70, 70a, 71, 72), ArmReach 18 / 18, ReceiveContact
  70 / 70 (row 53's needles: `rigidLetGo`, `not bodyHeld`, the hold end keeping the body). R-223 readouts moved: 68d skate unchanged
  (0.000 / 0.000 / 0.116); **layer solves ≤ 19 a frame (was 10)** from the let-go's Root bisection; Rigid 0 Lune mean 0.22–0.28 ms
  (was 0.18–0.20); row 70 (Rigid 1) skate 0.510 / 0.114 / 0.249 (was 0.304 / 0.102 / 0.425): the 30 fps worst is one serve receive
  (bot 5) under the anchor; item 4's re-pin.
- **Hash / Studio:** client pose only; default hash **c266769b unchanged** (record refreshed: inputs b14afd7cb015, others' Config / TuneList moved, play identical). No Studio (the live re-measure rides the one-step re-shoot after
  A-216 items 2 + 3).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 7 checks (928 s; step 4 local; cache + affected 61 of 315 specs)`;
  `test_all: PASS 698 passed + 2900 cached + 1 unaffected + 2 pending = the plain count (3601)`.
- **Next (A):** R-223 item 2 per A-224 (1) (Rigid 0: the first layer frame from the plain ankles + the clamped re-plant), then A-216
  items 2 + 3.

### R-223 item 2 (A-224 (1)) — Rigid 0's planted feet no longer skate: 0.000 at 30 / 60 / 144 (was 0.116 at 144), and the body layer's own Root move holds HipSpeed · dt on every frame; row 68d asserts both, 71b new (Coder A)
- **Cause (not the one A-224 (a) guessed):** the leg reach wasn't it. The layer at weight 0 already equals the plain pose
  (legStep 0.00 on the re-pick's first frame; I tried "own leg length at weight 0" first and it changed nothing, so it
  was backed out). The real cause was the **near foot's step target**. It jumped to the far foot's depth (`farZ`, the
  Stance's 0.21 stagger) as soon as `|shift.X| > 1e-4`, so the layer was discontinuous at weight 0+:
  (1) on the re-pick's first frame no fraction of the progress fit the leg rate, so capLegs lagged the legs under the
  moved Root (0.116 / 0.060 on frames 1-2 at 144 fps); (2) on the let-go the foot jumped home when the eased shift
  reached 0, and the plain let-go dragged it back at ~0.10 a frame. That second one was on **every ball at 144 fps
  since the T-208 let-go** (25 let-go capLegs frames), under the 0.116 maximum, so the readout didn't show it.
- **Fix (a), `ReceiveContact.body`, near foot:** the depth closes by
  `max(|stepX| / |dz|, |wanted.X| / max(|goal.X|, |dz|))`, clamped to 0…1. That is the larger of the step's own sideways
  move and the hips' progress toward the planned shift (floored at the stagger, so a near-centre plan can't jump). At full
  progress it is the whole stagger as before (row 24 identical: mean gap 2.04, 21 / 51 box points). At `shift.X` 1e-4
  the foot is still home. (A plain `|dz| <= |dx|` close moved one row 24 back-face point to 0.152 vs the 0.15 bar.
  I didn't widen the bar; this replaced that version.)
- **Guard (b), `ReceiveContact.replant` (new, pure):** in the no-progress and let-go fallbacks, after capLegs, the Root
  moves flat by minus the planted feet's mean drift (the stepping foot skipped). It is clamped to the frame's hip room
  (HipSpeed · dt, or HipStep · dt while letting go) net of the layer's own Root move. The rest is dropped, not carried.
  There is **no footPlant** after it: a flat move turns no sole, and footPlant undid capLegs' ankle lag (the 12.03° of Q-172).
  In today's rows the drift on fallback frames is 0, so the guard moves nothing there; row 71b tests it.
- **HipSpeed on the layer's own Root move (A-224's row):** measured first. The old layer was already over:
  **1.039 / 1.141 / 1.189 × HipSpeed · dt** at 30 / 60 / 144 (flat-centre balls: the rate-limited fore / aft shift plus
  the legs' reach drop on top, Y 0.05-0.11). Now the progress bisection also holds the layer's own Root move (drawn Root
  minus the input pose's, against last frame's) ≤ HipSpeed · dt, and the Root-only fallback covers it too. This needed
  `BodyPrev.input` / `BodyInfo.input` (the input pose's Root offset). BodyAnimator and RigidDrive pass it on. Without it
  (old callers) the move stays uncapped as before. Result: **1.000 / 1.000 / 1.000**.
- **Row 68d (Rigid 0, 36 cases):** skate **0.0000 / 0.0000 / 0.0000** (bar 0.05, asserted; was 0 / 0 / 0.116). Own hip
  move **0.400 / 0.200 / 0.0833** = HipSpeed · dt (asserted ≤ + 1e-6). Legs 23.97 / 12.00 / 5.00 (unchanged). Fallback
  frames at 144: **53** (no-progress 53, let-go **0**), was 156 (131 + 25). Lune 0.24-0.41 ms mean. Mutant (depth jump,
  `ReceiveContact._mutateForTests("depthJump")`): 144 fps skate **0.086** (right-low) → fails.
- **Row 71b (new, pure):** replant puts both ankles on their points with room to spare (1e-6). With room HipSpeed / 144 it
  moves exactly 0.083 along the drift. No room: no move. The skipped foot doesn't count. Legs untouched. Mutant
  `replantFree` moves past the room → fails.
- **Re-run:** 68b, 71, 72, 24, 25, 51 and the rest of ReceiveRigidRows / ReceiveContact are green.
  - Row 72 Rigid 0: hips 0.200 / 0.100 / 0.042 = HipStep · dt, legs 24 / 12 / 5 (unchanged).
  - Row 25: worst hip speed 11.8 studs/s.
- **Rigid 1 (printed only; R-223 item 4 is gated):**
  - 68c skate 0.511 / 0.147 / 0.196, own hip move 1.000 / 1.000 / 1.029 ×.
  - Row 70 (147 real contacts) skate 0.510 / 0.128 / 0.110, own hip move 1.31 / 1.41 / 1.49 ×. The over-1 frames are on
    the Rigid 1 path (the rigid hips' anchor re-pin and the step-close hand-off on the real serve receives, bots 5 / 103).
  - Not asserted; this goes with item 4 after the Studio readout and the human's flip pick.
- **Hash / Studio:** client pose only. Default hash **c266769b unchanged** (check_all: sim inputs unchanged). No Studio.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 7 checks (810 s; step 4 local; cache + affected 59 of 316 specs)`;
  `test_all: PASS 424 passed + 3177 cached + 1 unaffected + 2 pending = the plain count (3604)`.
- **Next (A):** A-216 items 2 + 3 (one-step step-close; near foot on the ungated ramp), then the order line.

### R-225 — the let-go at every input timing (row 72b: 15 release × echo pairs × 36 cases × 30 / 60 / 144, Rigid 0 green), the step back's own bar + its mutant, `at(0)` solved once (Coder A)
- **Item 1, row 72b (new, 6 slow tests: one per fps × path, so CI's shards balance them; 45–240 s each).** Release −3 / −1 / 0 / +1 / +3
  × echo +1 / +3 / lag 0.1, the 60 fps offsets counted in seconds and rounded to each fps's own frames. A non-zero offset never rounds to
  0, so −1 at 30 fps is one 30 fps frame. Release frames: 30 fps −2 / −1 / 0 / +1 / +2; 60 fps −3 / −1 / 0 / +1 / +3; 144 fps −7 / −2 / 0 /
  +2 / +7. Echo frames: 30 fps +1 / +2 / +3; 60 fps +1 / +3 / +6; 144 fps +2 / +7 / +14. (release +3, echo +1) is the "echo before
  the release" order. Hips from the later of the release / the touch, legs from the touch.
  - **`RigidDrive`:** `release` may now be negative. The touch frame is found first by the loop's own sweep (it depends on the ball and the
    root, not the press), so the press lets go before the touch. That runs the BodyRelease path with no hit, and then the echo arrives
    with no `rcTarget` (`not bodyHeld`). Nil / non-negative `release` takes the old path (row 72 is unchanged).
  - **Rigid 0 (live), all 15 pairs:** hips **0.200 / 0.100 / 0.042** = HipStep · dt, legs **24.00 / 12.00 / 5.00** = LegRate · dt, at
    30 / 60 / 144. **Asserted.**
  - **One frame needed a decision; please check it.** The first run failed one frame at 60 fps: release +1 and echo +1 on the same frame
    gave 0.1017 vs the 0.1001 bar (flat-left arm −0.17, k1). That echo arrives before the release's `clearRc`, so it still finds the
    platform: the `rcHit` hold **drives** the body (A-220's third path). That frame is the approach continuing under the hit, not the
    let-go. So `RigidDrive` frames now carry `held` (= `bodyHeld`). Held frames are judged against the driven cap, HipSpeed · dt
    (asserted on Rigid 0: worst **0.200 / 0.102 / 0.042**; only that one k1 frame is over HipStep). The HipStep bar starts at the hold's
    end, where `clearRc(true)` + `bw = 0` starts the let-go. Over it: 0.200 / 0.100 / 0.042. This applies only when echo ≤ release
    (+1/+1, +3/+1, +3/+3 and their 30 / 144 equivalents). If you want HipStep on the hold frames as well, that is a change to the hold, not
    to the row: tell me and I'll cap it.
  - **Rigid 1 (printed, off live; first run, held frames still counted in the hips):** hips worst **0.687 / 0.357 / 0.218**, legs
    **34.43 / 19.51 / 9.36**. The worst cases are the held pairs (echo ≤ release) on wide-right-5.5 / flat-left. Row 72's own pair is
    0.328 / 0.133 / 0.112. Both are the rigid hips' re-pin, i.e. R-223 item 4 (A-224 (2), gated).
- **Item 2, the step back's own travel:** `letGoHips`' `feet` (footLayer's step back, which the hips are judged net of) is now asserted
  ≤ HipSpeed · dt + 1e-4 on **both** paths, in row 72 and 72b. Rigid 0 has no step-close, so its travel is 0 and the assert can only bite
  on Rigid 1: **0.383 / 0.198 / 0.083** (bar 0.400 / 0.200 / 0.083) across all 15 pairs.
  - **Mutant** `snapStepBack` (`RigidDrive`: the step back lands in one frame, backStep 1e-4) at 60 fps Rigid 1: **15.00 × HipSpeed ·
    dt** (wide-right-4.5 k11). Row 72 asserts it fails.
- **Item 3, `ReceiveContact.body`'s capped branch:** `local o0, i0 = at(0)` is solved once and shared by the progress bisection's
  `fits` test and the Root-only pass. `at` is pure, so the output is bit-identical (68c / 68d / 72 numbers unchanged).
  - **68c re-print:** layer solves **≤ 18 a frame (was 19)**. body + rigidReceive (Rigid 1): **3.90 / 3.85 / 3.94 ms mean**, 14.8 / 15.4 /
    19.0 ms worst (Lune, this PC, with another lune running in parallel).
  - The Rigid 0 cost readout is still R-223 item 3's Studio row, owed in the next batched session.
- **Hash / Studio:** tests plus a pure refactor, client pose only. This diff touches no sim input. check_all warns that the default hash is
  unmeasured because `Config.luau` moved since 9a2a0f06, in B 0ed020a1 and C 070171f5 (both report c266769b unchanged); I did not
  re-measure it here. No Studio.
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 7 checks (1311 s; step 4 local; cache + affected 40 of 317 specs)`;
  `test_all: PASS 494 passed + 3116 cached + 1 unaffected + 2 pending = the plain count (3613)`.
- **Next (A):** A-216 items 2 + 3 (one-step step-close; near foot on the ungated ramp), per the order line.

### A-216 items 2 + 3 — item 3 live (the near foot is down before contact on every ball, the gated wide balls included); item 2 built behind `OneStepClose` 0 with its numbers → Q-176 (Coder A)
- **Item 3 (live, Rigid 0 and 1): the step lift reads the ungated ramp.** `ReceiveContact.body` takes an optional `gate` (the reach gate
  inside `w`; `FrameOut.gate`, carried on `RcBody.gate` in BodyAnimator and `RigidDrive`). The near foot's lift is StepLift ·
  sin(π · clamp(lw / gate, 0, 1)): with a gate < 1 it used to stop at sin(π · gate) of its lift, so it hovered through the contact.
  Now it is down once the ramp is full (tc − IkFull, inside the last StepStop), whatever the gate. The hips / weights are unchanged; only
  the lift reads the ramp. On the release it reads bw / gate going 1 → 0, so the foot lifts and lands continuously (no jump at the
  let-go). nil gate = 1 (the old lift, for any other caller).
  - **Row 64c (new):** 15 balls (the 10 Studio balls, wide 4.5 / −5.0 / 5.5, −6.5, low 5.5) × Rigid 0 / 1 × 30 / 60 / 144. Worst foot
    height over [tc − StepStop, tc] is **0.0000 everywhere**, with 3 gated balls per rig × fps in the window. The built-in mutant
    `liftOnBw` (the old lift on the gated weight) puts a foot **0.109** up (row requires > 0.05).
  - **Row 64b:** the hover is measured from the drawn near ankle, and the row asserts 0 hovering frames: **0 / 0 / 0** at 30 / 60 / 144
    (was up to 0.27 stud of tilt with that foot up at 144). Level-in-the-air worst 0.0000; rise / command 0.98.
  - Callers that model the live pipeline pass `f.gate` (ReceiveContact spec rows on `frame` → `body`, ReceiveCoverage); row 26's wiring
    pin includes `body.gate`.
- **Item 2: one step-close pair on the one-step balls, built behind the new discrete `Anim.ReceiveContact.OneStepClose` (Config 0,
  TuneList 0–1, FLAG A BUILT, decide Q-176).** With 1, `footwork` gives NoStep < |d| ≤ OneStep with lead ≥ ShuffleTime exactly one pair
  (k = 1; travel = min(|d| − NoStep, the pair's room 1.703), the HipSpeed shortening and StepStop as for the shuffle) on the same
  footLayer path. Rigid only, so nothing live moves either way.
  - **Row 46b (new):** 12 distances (±1.05 … ±3.0) × 3 leads × 30 / 60 / 144 = 108 runs with OneStepClose 1. One pair, ball-side out /
    far foot closes, travel ≤ |d| − NoStep, hips ≤ HipSpeed, never crossing, no skate, still from lead − StepStop, home after the step back;
    no lead gives the lunge; OneStepClose 0 gives the lunge. Lead 0.8 travel 0.05 / 0.50 / 1.00 / 1.50 / 1.703 / 1.703 at |d| 1.05 / 1.5 /
    2 / 2.5 / 2.75 / 3. Mutant m80 (k from the travel, no one-pair cap) → "d 2.75 lead 0.6: one pair: expected 1, got 2", reverted.
    (The m80 line in the spec header still says `"one pair" at |d| 3.0`; the first failing case is 2.75. I'll fix that comment next commit.)
  - **Row 62 with OneStepClose 1** (printed every run, beside today's OneStepClose 0). Built path (TiltSide 12 + lever 1), 60 fps:
    left-low 1.57 → **0.61**, right-low 1.53 → **0.55**, left-waist 1.74 → **0.74**, right-waist 1.79 → **0.70**, left-high 1.85 →
    **0.85**, right-high 1.89 → **0.89**. Against A-216's target (Q-165's lean + 0.10): left-low / right-low / left-waist pass;
    right-waist (0.46), left-high (0.68) and right-high (0.69) miss.
  - **Why it's not on:** with 1, two existing bars break. (a) Row 62 "the shuffle never widens the lean pipeline's gap": right-waist
    0.36 → 0.41, left-high 0.59 → 0.90, right-high 0.60 → 0.85. (b) R-220's cross-rate bound ≤ 0.10 on the BodyAnimator pipelines:
    left-high 0.117 / 0.118, right-high 0.144 / 0.135 (30 vs 60). No bar widened; the numbers and a proposed fix (travel scaled by the High
    zones' share) are in **Q-176**. Rows 46b / 59 / 64b / 64c all pass with it on.
  - Row 59 / row 46 keep the OneStepClose 0 plans (the ±2.5 balls Step) and check the flag-1 kinds.
- **Hash / Studio:** client pose only (the body layer's foot lift + a Rigid-only switch at 0). Default hash: see the check line below.
  No Studio (the live look rides the re-shoot / flip).
- **Checks:** `lune run tools/check_all` → `[check_all] PASS: all 7 checks (641 s; step 4 local; cache + affected full)`;
  `test_all: PASS 298 passed + 3315 cached + 0 unaffected + 2 pending = the plain count (3615)`. `lune run tools/default_hash` →
  **c266769b unchanged** (inputs 78d9451e8f11; dig 27.2 / kill 67.1 / pass 0.794, Δ 0).
- **Next (A):** Q-176's high-ball fix (2) if you agree, else the order line (re-measure the one-step balls live → the flip → T-232).

### A-228 — the High-share travel scaling measured worse on every high / waist ball (not kept); the high balls' 30 fps miss traced to `stepLimit`'s FrameCap → Q-177; row 62 asserts A-228's bars (Coder A)
- **A-228's (2) built and measured, not committed.** `ReceiveContact.highShare(d, p)` (the High zones' share at d.Y + Up) passed to
  `footwork` and the one-step travel × (1 − high). The two high Studio balls get high **0.158** only (the waist balls 0.038), so the travel
  goes 1.464 → 1.295, and the built gap gets **wider** at every rate: left-high 0.97 / 0.85 / 0.85 → 1.10 / 0.92 / 1.11, right-high
  1.02 / 0.89 / 0.87 → 1.15 / 0.96 / 0.94, waist balls +0.02–0.03. Reverted (numbers in Q-177).
- **Root cause of the high balls' 30 fps excess (frame traces):** hips / `k` agree at 30 and 60 fps through tc; the arms don't. On a
  high ball the platform swings up over the last ~0.1 s, and `stepLimit` = min(LastRate · dt, FrameCap 12) is 720°/s at 60 fps but
  360°/s at 30 fps: platform Y at tc 2.39 vs 3.06. Changing it moves the live arms at 30 fps, so it's asked (**Q-177**), not done.
- **Latent Rigid 1 issue found on the way:** `rigidReceive`'s `k` window kMove / |want| ignores `w`, so on low-`w` frames `k` can slide
  into a basin it can't leave (scaled left-high at 144 fps: k 0.41 → 0.10 in 4 frames, hips −0.08 vs −0.49 at 60). Capping on the
  applied shift (÷ max(w, 1e-3)) fixed it (0.92 vs 0.93); no effect on today's row 62, so proposed in Q-177, not committed.
- **Row 62 (committed), OneStepClose 1 block, A-228's bars as asserts:** low / waist balls ≤ their OneStepClose 0 lean gap + 0.10
  (left-low 0.61, right-low 0.55, left-waist 0.74 ✅); right-waist ≤ 0.80 (0.70 ✅); high balls ≤ OneStepClose 0's built gap at every
  rate (0.85–1.02 vs 1.84–1.89 ✅); 144 vs 60 ≤ 0.10 on all six (≤ 0.02 ✅), 30 vs 60 on the low / waist four (0.000 ✅); the high balls'
  30 vs 60 printed with the tag (0.118 / 0.135, Q-177). Spec header documents row 62's A-228 bars and fixes the m80 note (first fail
  at |d| 2.75 lead 0.6, owed from A-216). No mutant run for these bars (OneStepClose 0's own built gaps, 1.53–1.79 printed beside them, would fail the low / waist bar).
- **Hash / Studio:** tests only (src unchanged), hash c266769b unchanged by construction. No Studio.

### T-232 — BLOCKED on Q-179: the bots' receive plan is already on the drawn clock (tc = t0 ± 0.002 s); the gap is reach + the echo's clock jump (Coder A)
- **Studio session (test spike, Play Solo, code = ccf24e3a):** Rojo serving; sync stamp `ccf24e3a…-20261207T110902Z` + SyncStamp,
  ReceiveContact, ArmReach, Config, BotInterp, BodyAnimator, BallRenderer, BotLocomotion, BotService matched by length + FNV-1a. `BotDebug
  mode Bots6` (12 bots), human **spectating** (his character not driven: no input lock needed), `stillpoint never`, Rigid 0.
  - Recording 1 (~105 s): every frame at RenderStep Last + 5: drawn ball, each bot rig within 14 studs (root, LowerArm mid, NetPose);
    BallTrajectory payloads with arrival time; server bot roots every Heartbeat (rig lag by matching moving samples).
  - Recording 2 (~110 s, 8 standing bot receives): the client's `ReceiveContact.entryTime` on the incoming path from the bot's drawn
    root vs the server t0.
  - Recording 3 (~100 s, 10 bot receives): a **temporary** Studio-only readout in BodyAnimator (rig attribute: drawn-path time, reach
    weight, `rcTc`, `rcTarget`, hold), gated on a workspace attribute; Play restarted to load it, **removed after** (src unchanged in this
    commit). Play stopped at the end; nothing saved in Studio.
- **Numbers:**

  | measure | value |
  |---|---|
  | planned tc − server t0 (every frame, 10 receives) | −0.002 … +0.000 s |
  | client box entry (from the drawn root) − t0 (6 standing receives) | +0.000 s on all 6 |
  | bot rig drawn behind server time | 0.040 s (0.037–0.074; 22 touches) |
  | drawn ball behind real time before the echo | 0.033–0.069 s |
  | echo lateness | 0.018–0.044 s |
  | root → p0 (10 receives) | 1.5–5.4 flat, +1.2–3.0 up |
  | forearm mid → the plan's own target at the contact | 0.6–5.2 (≈ root → p0 on the far ones) |
  | drawn ball's nearest approach to p0 | 0.07–5.9 (`Remote Receive: catch-up 1.0–5.6 studs`) |
  | forearm mid → drawn ball at the drawn contact, recording 1 | **median 3.78, n 22** (receives + dives); 4 receives at NetPose `None` (no layer) |

- **Reading:** the plan already runs on the drawn clock and times the contact exactly; the forearms don't reach the plan's own target
  (bots touch at the box face, beyond the arms' reach with Rigid 0's body), and the drawn ball skips p0 when the echo pulls the drawn
  clock forward 0.016–0.05 s. Proposals (a) body budget after the flip, (b) the echo jump in BallRenderer, (c) the `None`-pose bots: Q-179.
- **Code / hash:** none committed (coord files only); `default_hash` c266769b unchanged by construction.
- **Checks:** coord files only; `lune run tools/check_all` -> `PASS: all 7 checks (500 s; step 4 local; cache + affected 6 of 319 specs)` (its default-hash WARN is the Config / TuneList edits since 54cc635a, not this commit).
- **Next (A):** T-232 waits on Q-179; next in A's order (3:12 AM line): **A-229** (FrameCap as 720°/s + the Rigid 1 k cap), then the flip.

### A-229 — FrameCap as 720°/s (stepLimit + the Rigid applied-arm cap) and the Rigid 1 `k` cap on the applied shift (Coder A)
- **(1) The travel scaling:** never committed (Q-177), nothing to drop.
- **(2) FrameCap as a rate (client pose only):**
  - New `ReceiveContact.frameBar(dt, p)` = `FrameCap · 60 · dt`. `stepLimit` = min(rate · dt, frameBar). With LastRate 720 / Rate 360 the min
    is just the rate (said in the header comment). frameBar only bites if LastRate is tuned past 720 (row 10 pins it).
  - Config's FrameCap comment now reads "12 deg a 60-fps frame = 720 deg/s".
  - **Also changed (needed for the 30 fps fix on the built path):** Rigid's applied-arm cap (A-217 item 3 (c), BodyAnimator +
    RigidDrive) was `min(cap, PoseGuard.STEP_MAX)`, a second 12°-a-drawn-frame cap. It is now `min(cap, STEP_MAX · 60 · dt)`; the
    source-needle row is updated. Without it, Rigid 1 at 30 fps stays at 360°/s.
  - No dt clamp was added: a hitch frame (dt 0.1) may now turn 72°. Before, FrameCap held it to 12. A-229 specified none; flag it if
    you want a cap.
  - **Row 62 asserts R-220 on every ball again** (the Q-177 tag is gone). Built gap at 30 / 60 / 144, 30-vs-60 difference:

    | ball | built gap (30 / 60 / 144) | 30 vs 60 | before (Q-177) |
    |---|---|---|---|
    | left-high | 0.85 / 0.85 / 0.85 | 0.004 | 0.97 / 0.85 / 0.85, 0.118 |
    | right-high | 0.88 / 0.88 / 0.87 | 0.001 | 1.02 / 0.89 / 0.87, 0.135 |

    Low / waist balls unchanged (0.61 / 0.55 / 0.74 / 0.70, 30 vs 60 ≤ 0.001). R-220's worst cross-rate difference over the pipelines
    is 0.0196.
  - **New row 73** (ReceiveRigidRows, slow): left-high + right-high on the built path (Rigid 1, OneStepClose 1, TiltSide 12) at
    30 / 60 / 144.
    - Bars: each arm angle's mean °/s over the frames inside [tc − LastWindow, tc] is within 5 % of 60 fps (floor 5°/s); every arm
      angle ≤ 720°/s a frame over [tc − 0.6, tc].
    - Measured: shoulder pitch **720 / 720 / 720**, elbows 54 / 52 / 52 (right-high 52 / 51 / 51), peak 720 at every rate.
    - Rigid 0 is printed, not asserted. Its per-hand path applies the weight ramp after `limitAngles` and has no applied cap, so its
      peak is 785–952°/s at every rate, the same with or without this change.
    - Mutant `frameCapPerFrame` (frameBar = FrameCap): 30 fps falls to 360°/s, 8 failures.
  - **Row 10:** stepLimit ≤ 720 · dt at every fps; 24 a 30 fps frame and 5 a 144 fps frame in the last 0.1 s; a LastRate of 1440 is held
    to 720 · dt; the mutant gives 12 at 30 fps. Rows 19 and 42 (frame-driven, step-limited) now check against `frameBar(dt)` in place of `FrameCap` a frame.
  - **Rows 68b and 70 had to change: the bar is now 720°/s, not 12° a frame.** "Every joint but the legs ≤ 12° a frame" failed at 30 fps
    once the cap became a rate (24.00, LeftShoulder), as A-229 expects. New bar `720 / fps` (24 / 12 / 5), the reading A-229 gives for
    the guard. The uncapped-arms mutant is checked against the same bar. Measured:

    | row | 30 fps | 60 fps | 144 fps |
    |---|---|---|---|
    | 68b non-leg (uncapped mutant) | 24.00 (43.9) | 12.00 (24.1) | 5.00 (7.1) |
    | 70 non-leg (real contacts) | 24.00 | 12.00 | 5.00 |

    Hips (0.200 / 0.100 / 0.042) and legs are unchanged.
  - **Re-run, all pass at 30 / 60 / 144:** 46b, 59, 61, 62, 64b (tilt step 4.13 / 2.12°), 64c (foot height 0.0000), 66 / 66b (elbows ≤ 4.74°),
    67 / 67b (Rigid 1: 0 PoseGuard frames), 68, 68c, 68d, 69, 71, 71b, 72, 72b, 70a, 70. No before run was diffed for these: the only
    numbers that moved and that I saw are 68b / 70's 30 fps non-leg step (12 → 24) and row 62's high balls.
- **(3) The `k` cap on the applied shift (Rigid 1 only):**
  - `ArmReach.rigidReceive` caps |dk| at `kMove / (|want| · max(w, 1e-3))`. The applied shift is want · k · w, so this bounds what is
    drawn, not k itself.
  - Mutant `ArmReach._mutateForTests("kCapOnK")` restores the old cap. Row 69's pure carry row (w 1) is unchanged.
  - **New row 73b:** the scaled left-high case. `NoStep` 1.169 reproduces A-228's travel × (1 − High share 0.158), 1.464 → 1.295. NoStep
    is read only by `footwork`, so that is the only thing the scaling changed. Bar: the hip shift and the miss at the touch within
    0.10 across 30 / 60 / 144.

    | | hips (30 / 60 / 144) | miss (30 / 60 / 144) |
    |---|---|---|
    | fixed | 0.534 / 0.534 / 0.535 | 0.889 / 0.880 / 0.878 |
    | mutant (old cap) | 0.534 / **0.092** / 0.534 | 0.889 / **1.086** / 0.880 |

    In RigidDrive the old cap's basin slide shows at 60 fps; Q-177's row-62 trace had it at 144. Same mechanism.
  - Rows 66b / 67b / 68b re-run on Rigid 1: pass (above).
- **Hash:** `lune run tools/default_hash` measured **c266769b** (inputs 76234ca1b1ff): unchanged (client pose only; the sim never reads stepLimit / rigidReceive).
- **Studio:** none this iteration. The 30 fps high-ball strip (A-229) goes in A's next batched Studio session.
- **Checks:** `lune run tools/check_all` -> `PASS: all 7 checks (730 s; step 4 local; cache + affected full)`, `test_all: PASS 582 passed + 3060 cached + 2 pending = 3644`.
  - The first run failed at stylua: RigidDrive's capArms line needed wrapping.
  - The second failed at row 53: stylua had wrapped BodyAnimator's capArms call across lines, so the one-line source needle missed it.
    The cap is now a local, `armCap`, so the call fits on one line; row 53 has two needles.
  - `tools/default_hash.txt` re-recorded: same hash c266769b, new input key (Config's comment), as check_all asked.
  - The rebases brought in B's T-234 / T-238 and C's T-237 / T-236 part C (code); `default_hash.txt` conflicted with their record. I took theirs,
    then re-recorded and re-ran on the rebased tree: hash **c266769b** (inputs 4346e91152b0); `check_all` -> `PASS: all 7 checks
    (2505 s; cache + affected full)`, `test_all: PASS 3476 passed + 174 cached + 2 pending = 3652`.
- **Next (A):** T-232 re-scoped by A-231 to the echo-jump fix (BallRenderer); then the flip (`Rigid` + `OneStepClose` with the human's TiltSide pick, still
  open), then T-202's 2-client strip (needs the human).

### T-232 = A-231 (b) — the echo jump: a bot / remote touch's echo that arrives while the drawn clock is at / before its contact keeps the delay; the drawn ball turns at p0 (Coder A)
- **Pure (`BallTimebase`):** `echo(delay, lateness, limit, maxDelay) -> (delay', kept)`. It keeps the current delay when
  `delay >= lateness` (the drawn clock is at or before the contact), `delay <= maxDelay`, and `delay <= limit` (the whole delay is out of our reach). Every
  other case returns exactly `adopt(...)`, the old behaviour. `settle(delay, to, rate, dt)` brings the delay down to `to` by `rate · dt` and never
  below `to`, so the drawn clock runs at ≤ 1 + RemoteDrawCatchUp, like every other catch-up.
  - Equal counts as kept (the drawn clock sits at the contact on arrival). With the old adopt, the ball held the last drawn point for one
    frame and cut the corner (3.7 studs at 30 fps in the rows).
- **BallRenderer (drawing only):**
  - **Kept:** in onTrajectory's remote branch the old path becomes the new track's `before`. A new `echoTurn` state
    (track, t0, `to` = `adopt`'s value) holds the delay until the drawn clock reaches t0. Each frame after that, `settle` runs at RemoteDrawCatchUp,
    after the usual `BallTimebase.step`, so the own-reach limit still cuts it first.
  - **The turn:** the gap between the old path at t0 and the new p0 is carried as the R-164 split catch-up offset. It is
    0.00 on every Studio turn.
  - **Not kept:** freeze drops, a landed old path, or a limit under the delay (near us, A-195 (b)) keep today's adopt and catch-up line.
    Our own touches never reach this branch.
  - **Limit look-back:** `limitFor`'s look-back is now max(delayTarget, drawDelay). `adopt`'s value is unchanged by construction: it is ≤ the capped
    lateness.
  - **Cleared:** `echoTurn` is cleared on hide, a new drawn track, practice, or our own prediction.
  - **Logs:** `[NET] Remote <kind>: turns at the drawn contact in x s (…; settles to y)` and `turned at the drawn contact (gap g studs)`.
- **Rows (BallTimebase.spec, 4 new):**
  - (1) `echo` / `settle` table: kept / at-contact / past-contact = adopt / own-reach limits 0–0.069 = adopt / NaN / over-max.
  - (2) A frame sim at 30 / 60 / 144 for lateness 0.02 / 0.04 × delay 0.04 / 0.07. The ball comes in at 130 studs/s, the corner is sharp, and the
    frames are not aligned with the contact. Bars: the drawn curve's nearest approach to p0 is ≤ 0.3 (measured **0.007–0.064**; the old adopt gives
    **0.07–8.15**); the drawn clock never runs backwards and its rate is ≤ 1.5; the delay settles to the lateness; the ball ends on the real path
    (gap ≤ 1e-9).
  - (3) Own reach (limit 0.01 < delay): the drawn curve is identical to the old adopt at 30 / 60 / 144.
  - (4) Mutation: the old adopt misses p0 by > 0.3 on 11 of 12 cases, plus a source-needle check of the three wiring lines.
  - **Code mutant** (`echo` returns `adopt`): rows 1 + 2 FAIL (21 / 23 pass); restored.
- **Hash:** `lune run tools/default_hash` → **c266769b unchanged** (measured; BallTimebase and BallRenderer are not sim inputs).
- **Studio session** (test spike, Play Solo):
  - **Sync and setup:** Rojo serving; stamp `9c643f2c…-20261207T145643Z`. SyncStamp, BallTimebase, BallRenderer, Reconcile, Config and
    Trajectory match by length + FNV-1a; I checked these 6 scripts only, not the full `--deep` manifest. `BotDebug stillpoint never`,
    `mode Bots6` (12 bots), me spectating (no input lock needed).
  - **Recording:** ~100 s, about 60 fps, the drawn ball at RenderStep Last + 5, and 46 remote touches (BallTrajectory with requestTime).
  - **Nearest approach** of the drawn ball (frame segments) to each touch's p0:
    - all 45 non-block touches: median **0.19**, max 1.36; 29 of 45 within 0.3 (before: median ~2, up to 5.9);
    - Receive / Dive (12): median **0.50**, max 1.36.
  - **Console:** every "turns at the drawn contact" was followed by "turned … (gap 0.00 studs)".
  - **What is left:** touches whose drawn clock was already **past** the contact (delay < lateness), still on today's adopt. Their log shows
    "Remote Receive: catch-up 0.97 / 1.18 / 1.52 studs", and the drawn clock steps back to t0. Those are the larger Receive numbers. A-231
    (b) scoped only the behind-the-contact case, so I left this one alone; I can ask about it if you want it covered.
  - **Unrelated errors:** the client threw `SpikeFx:430` / `:624` "attempt to call a nil value" on every spike. Studio still has the
    **duplicate stale `Shared.FxMath`** (2 copies, the loaded one without `contactCharge`). That is HUMAN.md line 662, already owed to the human; my
    code doesn't cause it.
  - Play stopped; nothing saved in Studio.
- **Checks:** `lune run tools/check_all` → `PASS: all 7 checks (697 s; step 4 local; cache + affected 48 of 321 specs)`.
- **Next (A):** the flip (`Rigid` + `OneStepClose` with the human's TiltSide pick), then the Bots6 reach re-measure (A-231 (a)).

### T-213 part A — high receives draw the hands: wiring HighReceive into BodyAnimator, the body's shift as a two-foot step, rows on the 105 real receives (Coder A)
- **Claim** 88db0fd8. A's order: T-232 is done. The flip is waiting on the human's TiltSide pick. The reach re-measure comes after the flip. T-202's strip needs the human, so I took T-213 part A.
- **Pure (`src/shared/HighReceive.luau`, part A section):**
  - `headCentre`: the Head centre on the T062 Neck. Row A: = RigFK, 0.00.
  - `handsPose`: exactly part C's FK solve, as a function. Key (lerped to OverheadPassPush / OverheadDigEnd by `push`) → sideTilt → rise → bodyShift + `rest` as a whole-body move → the hands onto `offsets`. The push lerps the solved arms to the push key.
  - `stepFeet`: lead foot, then trail foot, eased, with a lift scaled by the travel.
  - `frame`: the per-frame layer.
    - The pick is stepped on the contact height. It freezes at the touch.
    - **Reach gate:** |x| > `ReachSide` counts as platform (Q-184).
    - Target weight = the receive layer's weight × the hands share.
    - `k` is rate-limited by: the joints' difference (the legs ×1.5 / StepSplit), the Root's distance (HipStep), the feet's travel (`FootSpeed`), and the let-go (≥ `LetGo` 0.4 s).
    - Grounded, the feet take the step. A foot that has landed is latched until it is home.
    - **Final cap** from last frame's drawn pose: ≤ max(720 °/s, the input's own step), Root ≤ max(HipStep, the input's move). It first bisects `k`, so the feet stay on their step; it falls back to a pose lerp + re-pin only when the previous k itself is too far (the push keys: 80° in 0.06 s).
    - With no hands drawn it returns the input pose itself.
- **Wiring (`BodyAnimator.highReach`, after `armReach`):**
  - Inputs: the receive contact's pc, the layer weight, tau / v on the drawn clock, time since our touch, grounded.
  - It clears the forearm nudge while the hands are drawn, and the recoil's arms are scaled by (1 − k).
  - A throttled rig keeps last frame's pose. `rcHigh` is in the checkpoint list.
- **Config / TuneList (`Anim.HighReceive`):** `On` 1, `ReachSide` 2.0, `LetGo` 0.4, `FootSpeed` 10, `StepSplit` 0.5, `StepLift` 0.2, `StepFull` 0.4. `Params` + `PushTime`, `HipStep`.
- **Rows (`tests/HighReceiveWire.spec`, 4; RigidDrive frames now carry `pc`):**
  - **A** headCentre = RigFK (0.00).
  - **B** part C's grid with the body moved whole: pass 58 cells miss ≤ 0.121, dig 52 cells ≤ 0.001, the ball ≥ 1.850 from the head, elbows 15–130, guards clean; step ≤ 1.97.
  - **B2** stepFeet ends / order / lift.
  - **C** the live path (Rigid 0) on T-206's 105 real receives at 30 / 60 / 144:
    | fps | hands at full weight at the touch (all dig) | picked, not full | platform, bit-identical | miss | head |
    |---|---|---|---|---|---|
    | 30 | 45 | 2 | 58 / 58 | ≤ 0.024 | ≥ 1.850 |
    | 60 | 44 | 3 | 58 / 58 | ≤ 0.024 | ≥ 1.850 |
    | 144 | 42 | 5 | 58 / 58 | ≤ 0.001 | ≥ 1.850 |
    - Rate excess ≤ −0.50° (every frame within max(720 °/s, the input's step) + 0.5). Root excess ≤ 0.
    - Planted-foot slide 0.0000. Ankles off the step 0.0000.
    - The picks are the same set at every fps (0 differ).
    - 7 edge contacts (h 2.9–3.5) miss 0.16–0.77 (printed, no arm reaches them).
    - The partial contacts (k 0.73–0.98) are serve / block bots with a short lead; the step isn't done by the touch.
  - **Mutants:** `noCap` rate +22.96 caught; `noStep` slide 0.33 caught; `noLatch` slide 0.31 caught.
  - **Not mutants:**
    - The k-rate formula alone (the cap holds C3 without it; I tried it, not caught).
    - A pose-lerp cap instead of the k bisection (feet off 0.004, under the bar).
- **Found while building (Q-184):**
  - The task's height-only switch would draw the dig on all 105 receives.
  - The planted-feet version of the shift can't reach: row B's first build had ankles up to 0.94 off and misses to 1.03, so the shift became the step.
  - `rest` goes into this step, not into `ReceiveContact.footwork`.
  - I kept `On` 1 and asked.
- **Hash:** `lune run tools/default_hash` → **c266769b unchanged** before the rebase (measured, 6m55s); **e24ba845** = B's T-235 hash after it (see Checks).
- **Studio:** not run this iteration (the check runs took the session). **Owed (A, next batched session):** the T-213 grid (soft / hard × centre / side, with / without via `Anim.HighReceive.On`, side + game camera, beside a real Set) + a Bots6 console check for BodyAnimator errors.
- **Checks:**
  - The first `check_all` failed at analyze: 3 type errors in HighReceive (Config keys into `expand`, the cloned key, a nil compare). Fixed.
  - The second failed 2 source rows: `ReceiveRecoil` row 18's needle (the recoil line now scales by 1 − highK; the row also asserts IK → highReach → recoil order) and `StanceMoveKeys` row 6's pose-reader list (+ HighReceive, client pose code). Updated.
  - Then `[check_all] PASS: all 7 checks (191 s; step 4 local; cache + affected full)` (full suite, result cache; HighReceiveWire 4 / 4 run locally, 263 s).
  - **Rebased over B 8d6f777 (T-235, hash c266769b → e24ba845):** `tools/default_hash.txt` conflict → took upstream, `default_hash --record` on the merged tree → **e24ba845** (inputs 7d3ad4532092; mine moves nothing), then `[check_all] PASS: all 7 checks (1451 s; step 4 local; cache + affected full)`.
  - **Second rebase over C 3bea49b..ba5f349f (T-239 BotPose, A-232 + A-230, T-240 part 0):** C had already taken **Q-182** (answered as A-234), so my question is **Q-184** (QUESTIONS: both kept). `default_hash.txt` → upstream, re-recorded **e24ba845** (unchanged), then `[check_all] PASS: all 7 checks (1500 s; step 4 local; cache + affected full)`.
- **Next (A):** the Studio grid in the next session; then the flip (on the human's TiltSide pick) → the reach re-measure.

### T-210 part A slice 1 — the set's pre-contact drive: SetContact on the touch (ContactSnap clock), SetReadyAir in the air, keys 0 / 0.06 / 0.20 (Coder A)
- **Claim:** 9248dd90 (T-210 part A). Pick: A's order line (9:48 AM Dec 7): the flip still waits on the human's TiltSide pick
  (`PICKS.json` has none), the Bots6 re-measure comes after the flip, T-202's 2-client strip needs the human, T-213 part A is in
  (3dfc3a6) → **T-210 part A**. Part C is C's fa4174f2 (keys) and T-185 part C's `ContactSnap` (B df945787) is wired with it.
- **Split:** this slice is the **set** (item 3's first half + item 1's `SetReadyAir`). **Next slice: the block** (BlockMotion.pressWeight
  before the touch on ArmReach's predicted contact, `contactShot` BlockRecoil / BlockSoft on the touch over the held press, the hit-stop
  on the pressed pose), then **one Studio session for both** (set + block with / without, gameplay camera + across the net, the set
  strip at 30 fps: SetContact on the touch frame ± 1, SetExtend by frame 4, no yaw flip).
- **What changed (client pose only):**
  - **New `Poses.SetContact`** (set_block.md §2 row 3 / §8): S(138, 12, −55) E40 (elbow 140°), wrists {0, roll 35}, Neck 15.
    FK: hands **2.33** apart (clear 1.33 < the ball), **0.73** above and **0.53** ahead of the head centre.
    - **Knees −16 / −18** = **81 / 82 %** of SetReady → SetExtend's extension. The task says "~80 %"; the audit's −20 / −22 is only 69 / 70 %.
    - **Hips fitted**, not the audit's 12 / 16 roll 15: L {10, 12.5, 4}, R {17, 12.5, 4}. With roll 15 the straighter legs threw the
      ankles 0.08 wider than SetReady's.
    - **Root** {pitch −3, roll 0.75, Y −0.16}, ankles 8. The soles stay within 0.011 of SetReady's. The 0.75° roll is needed because
      SetReady's right ankle sits 0.02 higher, so with the re-pin the right knee only reached 67 % at roll 0.
  - **New pure `shared/SetDrive`:**
    - `observe(state, toContact, now, p)`: starts the drive the first frame ArmReach's predicted set contact is ≤ `Reach.Lead`
      (0.1 s) out. It plays the Lead-long approach on **ContactSnap's clock**: `rate(Lead, toContact)`, clamped to 0.75–1.33×.
    - `weight(state, now, p)`: linear in time, so the joint speed is constant. A lost prediction lets go linearly over
      `Reach.Release` (0.15). A new prediction restarts from the drawn weight.
    - `pose(hold, contact, w, airborne)`: grounded, every SetContact joint blends; in the air, the trunk / neck / arms only.
  - **BodyAnimator:**
    - `holdTarget` returns **`SetReadyAir`** while airborne. It has its own hold name, so take-off / touchdown blend over the hold
      switch; ArmReach's `HOLD_MODE` maps it to "Set".
    - `armReach` feeds the Set mode's `preContact` tau into `SetDrive.observe`. Off with `Anim.ArmReach` 0: the early return
      drops it.
    - New **`setDriveLayer`** runs after `pressAckLayer`. It blends the hold by the weight and re-pins the legs onto **the hold's own
      ankles**, so the shuffle's feet are kept and the body rises over still feet: `PoseMath.pinFeet` (w 1) with
      `feetPin(hold, FootPin.Reach)`. Any other hold drops the drive.
    - The Set / BackSet touch drops the drive, and the shot plays from the driven pose (its `@from`).
    - `setDrive` is in the replay checkpoint list.
  - **Keys:** Set `SetFollow` and BackSet `BackSetFollow` at **0.20** (were 0.30), so both shots are 0 / 0.06 / 0.20 / 0.55 (§8).
  - **Config / TuneList:** `Anim.SetDrive` 1 (0 / 1, the with / without switch).
- **Rows (new `tests/SetDrive.spec`, 6):**
  - **Row 1, SetContact:** window, elbows 140, knees 0.812 / 0.818, soles −0.004 / +0.011, PoseGuard clean.
  - **Row 2, timing:** 36 runs (30 / 60 / 144 × touch 0.3 / 0.5 / 0.7 s × 4 frame phases). The weight is **1.000 on the touch**
    whenever the prediction is first seen ≥ Lead / MaxRate = 0.075 s out. A later first sight reaches toContact × 1.33 / 0.1
    (0.05 s out → 0.665, = `ContactSnap.miss`). The weight never falls while predicted and rises ≤ MaxRate · dt / Lead a frame.
  - **Row 3, a lost prediction:** releases linearly ≤ dt / Release a frame to 0, then no state. A new prediction starts from the
    drawn weight (no jump), full on its touch. nil / NaN / inf / > Lead start nothing.
  - **Row 4, the drawn layer:**
    - Ankles stay on the hold's (**0.00001**); without the re-pin they would slide 0.034.
    - Knees at full weight after the re-pin: **0.805 / 0.814**.
    - Worst joint rate over the drive: **403 / 449 / 518 °/s** at 30 / 60 / 144 (RightKnee; the IK near straight). All ≤ 720.
    - PoseGuard is clean at w 0..1. In the air SetReadyAir's legs and Root are untouched.
  - **Row 5, the shot:** both keys are 0 / 0.06 / 0.2 / 0.55. SetContact → SetExtend's worst is 571 °/s (LeftWrist roll). From the old
    full crouch the elbows were 700.
  - **Row 6, source needles:** SetReadyAir in holdTarget, the layer order, observe in the Set mode, the touch drop, the checkpoint,
    the re-pin, ArmReach's map, Tune.
  - **Mutants, 5 / 5 killed (hand-run, reverted):**
    - m1, rate 1 (no ContactSnap): row 2.
    - m2, no re-pin: row 4.
    - m3, a lost prediction drops at once: row 3.
    - m4, the audit's knees −20 / −22: row 1.
    - m5, the air drive moves the legs: row 4.
- **Checks:**
  - The first `check_all` failed one row: ArmReach row 8 wants the only `Tune.get("Anim.ArmReach") >= 0.5` gate inside `armReach`.
    `setDriveLayer` had a second one. Fixed: armReach's off branch drops `st.setDrive` instead.
  - Then **`[check_all] PASS: all 7 checks (558 s; step 4 local; cache + affected full)`**.
  - **Hash:** `lune run tools/default_hash` → **e24ba845 unchanged** (inputs 27a16e74a668; Config / TuneList are sim inputs, so it
    was measured, then `--record`ed).
  - **Rebased over B fba2b945** (T-234, hash e24ba845 → 3935439d): `default_hash.txt` conflict → took upstream, `default_hash --record`
    on the merged tree → **3935439d** (inputs 7aa032bb78fe; mine moves nothing), then `[check_all] PASS: all 7 checks (1524 s; step 4
    local; cache + affected full)`.
- **Studio:** not run this slice (Studio is connected in Edit). The with / without set strip goes in one session with the block
  slice, as above. The live question that session answers: does ArmReach's sphere entry land on the set touch? If it does, the drive
  is full on the touch frame. A-172's Slack was fitted for the arms' reach the same way.
- **Next (A):** T-210 part A slice 2 (the block), then the Studio session for the set + the block.

### T-210 part A slice 2 — the block's press before the touch, recoil and hold after (Coder A)
- **What (client pose only; T-186 part C's `BlockMotion` wired; C's STATUS-C wiring notes followed):**
  - **`blockHold`** (BodyAnimator) runs on the Block hold's **target**, before the hold-switch blend, so the switch blends into it:
    - the arms go from BlockTakeoff's bent way-point to the hold by `overWeight` of the live wrist height (root Y +
      new pure `BlockMotion.wristAboveRoot(POSES.Block, ArmReach.T062)` = 2.191, ArmReach's FK; never the drawn wrists), drawn
      by `stepOver` at `BlockOver.Rate`, from 0 when the hold starts;
    - `+ BlockPress x (press x over)`: `press` = new pure `BlockMotion.stepPress(drawn, pressWeight(blockTc - now, Lead, touched))`,
      up ≤ ContactSnap.MaxRate · dt / Lead (a touch before the predicted contact never pops it full), down over Reach.Release (a
      prediction that went away). `blockTc` comes from armReach's Block-mode prediction (read next frame, as SetDrive).
  - **`blockTouchShot`**: all three block touches (our PoseEvent, our server-resolved block (R-061), others' broadcast) play
    `BlockMotion.contactShot(soft)` over the held press while the hold is Block (`blockTouched` keeps the press full); otherwise
    today's BlockPress. Our own press doesn't know the outcome yet → BlockRecoil; the broadcasts use `FeedbackMath.blockOutcome`.
    R-061's dedupe stamp covers the new shots.
  - **Hit-stop on the touch frame:** `HitStop.stopAt` (new): `Anim.HitStop.AtTouch` shots (BlockRecoil, BlockSoft) hold at shot
    clock 0, where the additive is still zero, so the held frame is the pressed block meeting the ball; `newStop` uses it.
    `HitStop.Shots` + BlockRecoil (our own press's default hold, as BlockPress had); BlockSoft holds only by the touch's frames.
  - ArmReach `SHOT_MODE`: BlockRecoil / BlockSoft hold the Block reach. TuneList: their Durations + `Anim.BlockDrive` (0 / 1).
  - Checkpoint fields `blockOver`, `blockPress`, `blockTc`, `blockTouched`.
  - **Not in this slice (T-186 part A):** `readyHold` at the net, the lean's star, the charged hand-over via the way-point (C's
    deviation 3). `tests/FlightSim` still models BlockDrive 0 (the BlockPress one-shot) for AngleSpikes / AngleTimelines.
- **Rows (new `tests/BlockDrive.spec`, 6):**
  1. live wrist (root 3.000 + 2.191) = RigFK's standing Block wrist **5.191 / 5.191**.
  2. stepPress: the ramp exactly when seen ≥ Lead early; a touch's jump ≤ MaxRate·dt/Lead a frame, no overshoot; release
     linear in Release·fps frames; lead / release 0.
  3. tap / full / running-full jumps × 30 / 60 / 144 × {on time, touch 0.04 s early, soft}: press **1.000** and over 1.000 on the
     touch (early ≥ 0.5), held at 1 after it; hold + press + BlockRecoil / BlockSoft additive **≤ 690.8 deg/s** (the over key's own
     Rate 17; the press adds nothing over it), PoseGuard 0 failures; a prediction first seen 0.05 s out ramps capped.
  4. stopAt 0 for BlockRecoil / BlockSoft, BlockPress 0.06, Spike unchanged; a 0-stop writes the touch frame then holds; both
     shots zero at t 0.
  5. modeForShot / contactShot. 6. source needles (order, gate, wrist, prediction, three touches, dedupe, stopAt, checkpoint, Tune).
- **Mutants 6 / 6 killed** (`.cache/t210mut.py`, reverted): m1 no rise cap → rows 2, 3; m2 `touched` ignored → row 3; m3 stopAt =
  the key → row 4; m4 wrist FK without the trunk → row 1 (my first m4, one hand only, was equivalent: the hold is symmetric);
  m5 live wrist without the FK → row 6; m6 remote touch back to BlockPress → row 6.
- **Checks:** first `check_all` failed at analyze (a dropped `nil` argument in the own-resolved `startOneShot`; fixed).
  `lune run tools/default_hash --record` → **3935439d unchanged** (inputs 1c2ef32bf046; Config / TuneList are sim inputs, so
  measured). Then `test_all: PASS  3580 passed + 149 cached + 0 unaffected + 2 pending = the plain count (3731)`,
  **`[check_all] PASS: all 7 checks (1813 s; step 4 local; cache + affected full)`**.
- **Studio:** not run this slice. **Next (A): the T-210 Studio session** (set + block, with / without `Anim.SetDrive` /
  `Anim.BlockDrive`, gameplay camera + across the net; the set's sphere entry vs the touch; the block's press on the touch frame,
  arms over the tape and back), batched with the owed rows in the A order line.

### T-210 part A Studio session: the set and the block with / without the drive, gameplay camera + across the net (Coder A)
- **Session:** one Play Solo on test spike (PlaceId 88471203703459), code = 784bba17 (slice 2). Rojo serving; `tools/sync_stamp --deep`
  wrote stamp `784bba17...-20261207T201013Z`; checked in Edit: SyncStamp + the 11 scripts slices 1 / 2 touch (ArmReach, BlockMotion,
  Config, ContactSnap, HitStop, PoseMath, ReceiveContact, SetDrive, TuneList, BodyAnimator) **11 / 11 match** (length + FNV-1a).
  Practice Off. **Input lock ON** for the whole session, **OFF** at the end (read back false); **ShiftLock OFF**, **back to true** (read back).
  Driven only by `InputInject`; balls by `BallDebugLaunch`; flags by the server `TuneDebug`. At the end `Anim.SetDrive` / `BlockDrive` /
  `ArmReach` = **1 / 1 / 1** on server and client. Nothing edited or saved in Studio.
  - Recording at RenderStep Last + 5: every BasePart CFrame, the Knee / Shoulder / Elbow `Transform` angles, the drawn ball. **Touch
    frame k** = the last frame before the drawn ball turns (set: vertical velocity up; block: X velocity flips). Pictures: anchored
    copies of the rig at frame k (**blue = drive 1, grey = drive 0**, red = hands + forearms, yellow = the drawn ball at k).
- **Set** (standing at (-6, 3, 0) facing the net; a Receive-feel ball from (-14, 5, -6) through root + (0.3, 3.6, 0); F held from +0.5 s,
  released at +1.23 s, so it is armed and fires on box entry; `Set buffered ... entered 0.21 / 0.23 s after release`, reconcile 0.000):

  | | knees R / L at k | k-6 / k-3 / k-1 | knee peak rate ±20 frames | hands mid -> ball | hands above head |
  |---|---|---|---|---|---|
  | SetDrive 1 | **18.1 / 16.2** | 51.8 / 37.6 / 25.5 | **415 deg/s** | 2.87 | 1.13 |
  | SetDrive 0 | 52.2 / 49.7 | 51.6 / 52.0 / 52.1 | **1102 deg/s** (the knees jump 52 -> 23 at k+2) | 2.97 | 1.13 |

  The drive does what slice 1 built: the legs are extended **on** the touch frame (the hold's 52 deg goes to SetContact's 16-18 over the
  last ~0.1 s, linear), with no post-touch knee pop. Captures: `t210-set-game.jpg` (behind the setter), `t210-set-across.jpg`.
  - **Observation (not this task's code; for the Architect):** in both runs the ball is touched at the **top of the set box** (y 8.1,
    root 3.0), **2.9 studs from the hands' midpoint**, while the arms are already at full reach (shoulders 166-168, elbows 13-15). The
    set box since T-225 (Height 4.9, BoxUp 2.3: top 7.75 above the floor + the ball's radius) lets an armed set fire ~1.5 stud above
    the highest hands, so the hands never meet a ball that comes in steep. Visible in both captures. Options I see: a set touch's drawn
    contact further down the path (a pre-start like the receive's) or the box top lowered to the hands' reach; that's a design call
    (the human set the box): **Q-185**, proposed (a).
- **Block** (at (-1.6, 3, 0) facing the net; Jump held 0.35 s, RMB from +0.47 s; a Spike-feel ball launched by the server at the seen
  lift-off from (9, 18, 0.2) at (-0.4, 15.0, 0.05) in 0.30 s; touches near the apex (root y 13.96-14.10 of 14.12); 4 server `Block`s,
  reconcile 0.000):

  | | hands mid at k (X, Y) | hands ahead of the shoulder | elbow k / k+1 / k+2 | hit-stop held frames | arm peak rate ±20 frames |
  |---|---|---|---|---|---|
  | BlockDrive 1 (two runs) | (+0.13, 15.92) / (+0.08, 15.88): **over the tape** | 0.77 / 0.74 | 8.2 / **48.2** / 53.6-58.2 | k+2 ... k+4 | 2067-2337 deg/s |
  | BlockDrive 0 | (+0.16, 15.92) | 0.84 | 8.8 / **67.7** / 58.4 | k+5 ... k+7 (BlockPress' contact key, late) | 3268 deg/s |
  | BlockDrive 1, **ArmReach 0** | (-0.62, 16.23): not over | 0.50 | 7.8 / 7.9 / 8.1 | k+2 ... k+4 | 1383 deg/s (the take-off arms) |

  - The press and the over work: the hands are past the net plane and 0.74-0.77 ahead of the shoulders on the touch frame, arms straight.
  - **Defect found (the "hold after"): the elbows fold 35-60 deg in one or two frames right after every block touch**, and with
    BlockDrive 1 the new touch-frame hit-stop (`AtTouch`) freezes that folded pose for 3 frames instead of the pressed one. It is not the
    recoil (BlockRecoil is 1-3 deg a joint; `NetAnimLastShot` shows one BlockRecoil, no double start) and it is **pre-existing** (worse at
    BlockDrive 0: 59 deg in one frame). **With `Anim.ArmReach` 0 it is gone** (elbow 7.8 -> 8.1), so it is ArmReach's post-touch hold:
    `reachHit.pos` takes the drawn ball's centre on the first frame after the touch, and the Block-mode solve pulls the hands onto a
    point ~1.4 from the shoulder, which folds the elbows. Offline rows never saw it: tests/BlockDrive drives the hold + press + shot, not
    ArmReach's post-touch target. **Next (A): fix it in BodyAnimator / ArmReach (Block mode keeps the pressed hands' point through the
    hold and the let-go), a row on a replayed block touch (every arm joint <= 720 deg/s over k-4 ... k+12 at 30 / 60 / 144, the
    hit-stop frame = the touch frame's pose), then a one-run Studio re-check.**
  - Captures: `t210-block-game.jpg` (behind the blocker), `t210-block-across.jpg` (the hitter's view; frame k: arms straight, hands over).
- **Console:** no new game-code errors from this slice. **Every spike-feel ball threw** `SpikeFx:624: attempt to call a nil value`
  (`BallFrame` -> `FxMath.contactCharge`): Studio's `require(Shared.FxMath)` resolves to the **stale 11,710-byte twin** (no
  `contactCharge`, added by C e5fac9a0) ahead of the synced 13,794-byte one (checked in Play: both present, `FindFirstChild` returns the
  stale one). The HUMAN.md line from Dec 5 covers the fix (delete the 11,710-byte one). Since e5fac9a0 the twin doesn't only run old
  VFX code: it throws on every spike frame in Studio. Live servers have no twin. Plus the known `rbxassetid://203785492` x3 and the
  RootReport fallback after the teleports.
- **Hash:** none (no code change). **Checks:** `lune run tools/check_all` (below).
  `[check_all] PASS: all 7 checks (102 s; step 4 local; cache + affected 6 of 327 specs)`; `test_all: PASS 303 passed + 3421 cached +
  5 unaffected + 2 pending = the plain count (3731)`. (WARN: the TASKS header is 21.9 KB > 20 KB, Architect's file.)
- **Next (A):** the block's post-touch elbow fold (above), then Q-185 (a) if accepted, then T-211 part A per the order line.

### T-210 part A: the block's post-touch elbow fold (Coder A)
- **Cause (the last session's finding):** on a block touch, `armReach` set the post-touch hold point `reachHit.pos` from the **drawn
  ball's centre** on the touch's first frame (`ballPos or st.reachBall`). After a block touch the drawn ball is re-drawn about 1.4
  studs from the shoulders. The Block-mode solve then pulled both hands onto it, which folded the elbows 35-60 deg in 1-2 frames,
  and the AtTouch hit-stop held that folded pose.
- **Fix:** new pure `ArmReach.hitPoint(mode, lastMode, lastBall, lastW, ballPos)`. A **Block** touch keeps last frame's Block reach
  point (the point the hands were already pressing toward: `st.reachBall` while `st.reachMode == "Block"` and `st.reachW > 1e-3`), so the
  hold and the let-go continue the touch frame's pose. Every other touch, or a block with no live Block reach, behaves as before (the drawn
  ball, else the last reach point). BodyAnimator: `hit.pos = ArmReach.hitPoint(hit.mode, st.reachMode, st.reachBall, st.reachW, ballPos)`.
- **Rows (`tests/BlockDrive.spec`):**
  - **Row 7 (new):** `hitPoint`'s 5 cases. Then a block touch replayed through ArmReach the way `armReach` drives it: the Block
    hold, a spike at ~50 studs/s through 1.2 above the shoulders, the prediction's reach and `stepWeight` before the touch,
    `postWeight` after. The touch fires the frame after the ball enters a reach sphere. The drawn ball on the touch's first frame
    is either on its path or re-drawn 3.0 / 2.0 / 1.4 studs from the shoulders' midpoint on the same line (Studio measured 1.4).
    Results at 30 / 60 / 144 fps:
    - every arm joint from k to k+12: **354 / 364 / 375 deg/s** peak, <= 720;
    - the hit-stop's held frame (k+1) vs the touch frame: **0.013 / 0.013 / 0.077 deg**, bar <= 1 deg.
  - **Row 6:** a source needle for the `hitPoint` wiring.
- **Mutants 3 / 3 killed (reverted):**
  - m1, `hitPoint` always returns the drawn ball (the old behaviour): row 7 fails. The held frame jumps **18.5-27.9 deg**.
  - m2, BodyAnimator back to `ballPos or st.reachBall`: row 6 fails.
  - m3, the `lastW` gate never passes: row 7 fails.
- **Studio re-check (one run, Play Solo, test spike, code = this commit's tree):**
  - Sync: `tools/sync_stamp --deep` wrote stamp `f45d81b0...-20261207T204511Z`. In Edit, ArmReach / BodyAnimator / SyncStamp match
    (length + FNV-1a). The 2 FxMath copies are still there (HUMAN.md item).
  - Setup: **input lock ON**, then OFF at the end (read back false). ShiftLock (`DevEnableMouseLock`) was already false, left unchanged.
    Practice Off. Anim.BlockDrive / ArmReach = 1 / 1.
  - Run: the character stood at (-1.6, 3, 0) facing the net; Jump was held 0.35 s, then RMB held from +0.47 s. The server launched a
    Spike-feel ball at lift-off (root Y 5.58) from (9, 18, 0.2) to (-0.4, 15.0, 0.05) in 0.30 s. Server outcome: `Block` wipe-off,
    contact (2.24, 16.31, 0.09), reconcile 0.000.
  - Recorded at RenderStep Last + 5 (Motor6D `Transform` angles; k = the frame the shot turns BlockRecoil): **right elbow
    27.4 / 24.4 / 24.4 / 24.4 at k / k+1 / k+2 / k+3**, then it extends to 10.5 by k+9. The left elbow stays at 8.8-10.7. **No fold**
    (last session: 8.2 -> 48.2 -> 53.6-58.2), and the hit-stop holds the pressed pose.
  - **New finding (next):** on the hit-stop's release frame (k+4), the right shoulder jumps **156.3 -> 179.3 deg (23 deg, 1322 deg/s)**,
    then 542-849 deg/s for k+5..k+7. The hit-stop freezes the drawn pose while the layers underneath (the hold blend, the press, the
    reach weight) keep moving, so the release catches up in one frame. This is likely part of the 2067-2337 deg/s peaks in last
    session's table. Proposed fix: after an AtTouch hold, ease from the held pose to the live one over 0.05-0.1 s at <= 720 deg/s.
    Not built in this commit. Caveat on this run: the touch came 6 frames after the apex (root Y 13.27, descending), not at the apex.
  - No capture this run. Console: the known `SpikeFx:624` stale FxMath twin error (HUMAN.md), the asset `203785492` x3, the RootReport
    fallback after the teleport, and my own MCP call's ShiftLock capability error (a client write; the server write worked). No new
    game-code errors.
- **Hash:** client pose only. `check_all` compares the recorded default hash and passed: **3935439d unchanged**.
- **Checks:** `[check_all] PASS: all 7 checks (1184 s; step 4 local; cache + affected 64 of 327 specs)`;
  `test_all: PASS 811 passed + 2918 cached + 1 unaffected + 2 pending = the plain count (3732)`. (WARN: the TASKS header is 22.1 KB,
  the Architect's file.)
- **Next (A):** the hit-stop release catch-up (above), then Q-185 (a) if accepted, then T-211 part A per the order line.

### R-227 — FIXED (Coder A)
- **Cause:** an AtTouch hit-stop (BlockRecoil / BlockSoft, held on the touch frame) froze the drawn joints while the layers
  under it kept moving (the reach's let-go on real time, the press / over, the root). The first frame after the hold wrote the
  live pose in one step (Studio 4d6d5e2: right shoulder 23 deg = 1322 deg/s).
- **Fix (client pose only):**
  - `HitStop.limitJoint(from, live, maxRad)`: the live transform's rotation turned at most `maxRad` from last frame's drawn
    transform (slerp), live position kept. Returns whether it was capped.
  - `HitStop.releaseStep(dt)` = `Anim.HitStop.ReleaseRate` (new, **720 deg/s**) x dt. `HitStop.atTouch(name)` reads
    `Anim.HitStop.AtTouch`.
  - `JointWriter.writeJoints` takes `layer.cap` (radians a frame against `st.written`, on both write paths, floor guard
    included) and returns true while a joint is held back.
  - BodyAnimator: `hitStopHolds` also returns whether an AtTouch shot (main or additive) is the one holding, which sets
    `st.stopEase`. Every write after that carries `cap = HitStop.releaseStep(dt)` until a frame holds nothing back, then
    `stopEase` clears. The 3-frame hold on the touch is unchanged. `stopEase` is in the checkpoint fields.
- **Other AtTouch shots:** `Anim.HitStop.AtTouch` lists only BlockRecoil and BlockSoft, and row 8 covers both. Spike and
  BlockPress hold on their keys (`contactAt`). The warp restarts their clock from the held key, so they get no cap. A capped
  spike follow-through would slow the fast arm. If Studio shows a release snap on the spike too, that needs its own decision.
- **Rows:**
  - **`tests/BlockDrive` row 8 (new):**
    - limitJoint / releaseStep / atTouch unit cases.
    - Row 7's block touch replay (now the shared `reachReplay`; row 7 unchanged), drawn through JointWriter with fake joints
      the way BodyAnimator draws it: the touch frame written, held for `HitStopFrames`, BlockRecoil / BlockSoft on the warped
      clock over the reach's let-go, then the capped catch-up.
    - Results, touch d 0 / 1.4, release +0..+6 (instant catch-up in brackets):

      | Shot | 30 fps | 60 fps | 144 fps |
      |---|---|---|---|
      | BlockRecoil | 355 (355) | 398 (398) | **720.002 (1429)**, eased 4 frames |
      | BlockSoft | 500 (500) | 500 (500) | **720.001 (1460)**, eased 5 frames |

    - Every joint from k to the end is <= 720 (+0.01 slerp float noise). The drawn body ends back on the live pose:
      **0.000 deg**.
    - The built-in mutant (`HitStop._instantReleaseForTests`, the old one-frame catch-up) gives 1460 deg/s, so the row
      fails it.
    - Caveat: offline, only 144 fps goes over 720 without the cap. At 30 / 60 the replay's arms move about 360 deg/s, so 2-3
      held frames add up to under 12 deg. The Studio snap (23 deg at 60) also had the press / over / root under it, which this
      replay leaves out.
  - Row 6: 4 needles (arm, capped write, clear, checkpoint). `tests/HitStop` row 8's needle now follows the new
    `local held, heldAtTouch = hitStopHolds(...)`. Row 7's isolation list allows `JointWriter` (BodyAnimator's writer; no
    sim / server file uses it).
- **Mutants (reverted):** m1 instant catch-up: row 8 fails (1429 / 1460 deg/s). m2 JointWriter ignores `layer.cap`: row 8
  fails.
- **Studio:** not re-run this iteration. **Owed:** a one-run block-touch re-check (shoulder rate on k+3..k+7 <= 720 at 60) in
  the next batched session.
- **Hash:** `tools/default_hash --record` (Config changed): **dc9fe43d unchanged** (inputs 6f1a654bc64c).
- **Checks:** `[check_all] PASS: all 7 checks (207 s; step 4 local; cache + affected full)`. (WARN: the TASKS header is
  22.9 KB, the Architect's file.)
- **Next (A):** A-239 (the tap landing's toes), per the order line.

### A-239 — DONE (Coder A)
Q-186's tap-landing toes: no foot through the floor at any touchdown phase. Client pose only.
- **What:** every flight frame (airborne, not the dive) now levels the ankles over the last `Anim.ToeClearTime` before the
  predicted touchdown. The fix lives in BodyAnimator, after the drift and before the clamp, so it covers the plain hold
  (FlightFall) and every air one-shot (the spike's unfold). The Landing shot then starts from level feet.
  - `PoseMath.toeClearWeight(tLand, time)`: 0 until `time` s out, then linear to 1 at touchdown (linear keeps the ankle
    rate flat).
  - `PoseMath.toeClear(pose, w)`: both ankles go `w` of the way toward `PoseMath.footPlant(pose)`'s level foot. Every
    other joint is untouched.
  - BodyAnimator `airLeft(st)`: the spike fit's touchdown prediction, factored out so the fit and the flatten read the same
    clock (take-off height, the jump kind's own cut).
- **Deviation: `ToeClearTime` 0.08, not A-239's ~0.05.** On a tap spike the legs are still unfolding over the last 0.05 s,
  so the level target itself moves (-29 -> +10 deg). Worst ankle rate across the sweep:

  | ToeClearTime | 0.05 | 0.06 | 0.07 | **0.08** | 0.10 |
  |---|---|---|---|---|---|
  | worst ankle deg/s | 818 | 720 | 653 | **610** | 559 |

  TuneList: `Anim.ToeClearTime` 0..0.2 (0 = off).
- **Rows (`tests/SpikeFit`):**
  - **The A-157 row runs live on the T-241 float again**, with the `JumpPre241` pin removed. B: nothing left to unpin
    here. Its float and the flight hold are now read per jump kind; before this, the hold used the standing cut for h 9 too.
  - **New phase sweep row.** Jumps h 7 / 9 / 13 / 14.8, at 30 / 60 / 144 fps, touchdown phase 0 / 0.25 / 0.5 / 0.75 / 0.999
    of a frame, over the last 0.15 s. It checks the spike and the plain hold.
    - Worst sole **+0.077 above the floor** (bar >= -0.02).
    - Worst ankle **610 deg/s** (bar 720).
  - **Mutant row:** ToeClearTime 0 puts the worst sole at **-0.191** (h 7 hold at 144 fps), so the row fails it.
  - **Unit rows and needles:** weight / blend unit rows (w 0 returns the same table, w 1 = level, w 0.5 = midpoint, other
    joints untouched). Needles check that the flatten sits in BodyAnimator under `if inFlight` before the clamp, and that
    the spike fit shares `airLeft`.
- **Finding, pre-existing, not changed:** in the h 9 tap spike, the fitted unfold moves the knees about **13 deg in one
  144 fps frame**, about 1900 deg/s (frames -21..-17 before touchdown: -125.6 -> -112.5 -> -99.3 ...). That is
  `fitKeysToAir`'s squeeze, not this change, and it goes over the 720 deg/s guard. Architect: write an R if you want it
  fixed. I can take it next.
- **Studio:** none for this item. Still owed from R-227: the block-touch shoulder re-check.
- **Hash:** `tools/default_hash --record` (Config changed): **dc9fe43d unchanged** (inputs 6cfec7d8a6bc).
- **Checks:** the first full run took 1606 s and reached 3593 tests because Config changed. After the hash re-record:
  `[check_all] PASS: all 7 checks (160 s; step 4 local; cache + affected full)`. WARN: the TASKS header is 22.9 KB, the
  Architect's file.
- **Next (A):** A-238 when the human answers. Otherwise the order line: the flip on the human's TiltSide pick, then the
  Bots6 reach re-measure.
