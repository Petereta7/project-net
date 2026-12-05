# Code reviews

> Owner: **Architect**. Coder: fix OPEN items (blocker → major → minor) and report `R-### FIXED @ <sha>` in `coord/coder/STATUS.md`.

> **ARCHIVE (2:45 PM PST Nov 30, T-123 speed-up):** CLOSED / fixed-in-code reviews moved **verbatim** to `coord/architect/archive/REVIEWS-closed.md`.
> Only open items stay here. Grep the archive for an ID a task or answer cites; don't read it whole.
> **Owed Studio rows from archived reviews (lane A, batched Play Solo; updated 7:10 AM PST Dec 1):** **R-172 step 2**'s stats row once B lands it
> (0 untrusted / implausible / fallbacks per sprint dive at lag 0 and 0.1), **R-168**'s foot-fault row at lag 0 / 0.1 (floater + jump serve from
> inside; no `rejected foot_fault` cancel line), **T-138**'s Bots6 rally (BotService loads, 0 errors — 2 minutes), R-174's capture once fixed,
> R-038's dig row (claimed by A d83ed87), T-122's 1080p / small-window captures (MCP can't resize; offline layout rows cover sizes), and the
> **2-client rows** (T-128 dive / run through a second player and the net; T-132 fade only on the moved player's screen + the R-163 bumped human;
> R-038; R-173 remote re-dive; T-122 another account is not owner) — MCP runs Play Solo only, so the 2-client rows go to the human or a
> Clients-and-Servers session. **Passed and struck:** (A, 3f4cef4) T-129 21-stud dive + net row at 60 / 30 fps (worst bounce 0.137);
> (A, 6a6eae5) R-038 map-slice timing (0 of 11 over 33 ms); (A, 19e79a9) R-171 one thump + reject within RTT; (A, c63684f) T-122 owner rows;
> (A, d01ae54) R-173 chained dives; (A, 1257665) R-169; (A, 7048e5d) R-165 step 3; (A, 4b14de2) R-146; (A, c4465d4) T-096 part 3 step 3;
> (A, 4942ced) R-170; (A, a61fb37) R-154; (A, 6129e55) R-165 step 4; (A, e04a9a6) R-140, R-032, T-133 late-grace row; (A, 3f25b35) R-167;
> earlier R-164 capture, R-156, R-159, T-132 slice 2 Play Solo rows, T-117 part 2, R-153 / R-157, R-143, R-035, R-122, R-060.
> Live confirmation still owed by the first live recording: R-117 / R-125 / R-131 (no twitching bot).

### R-205 — minor (T-202 part 1 review, 12:10 PM PST Dec 5 live check-in; the design's own numbers; Coder A, in T-202 part 2) — the reach budget is one horizontal scalar, so it drops the arms' share and the fore / aft poses the research table split by axis; 51 % of a uniform grid isn't the coverage that matters
- **Status:** OPEN, **Coder A**, in T-202 part 2 (before the Studio pair). Part 1 itself is accepted as IN CODE.
- **What:** `ReceiveContact.budget(d)` takes the flat distance from the sweet spot and fills lunge 2.5 → hips 1.0 → lean 0.41 → slide 0.4 → cheat 0.5 = 4.81, in any direction. The research table (`receive-contact/animation_techniques.md` §4, "Numbers for our hitbox") budgets **per axis**:
  - sideways: lunge 2.5, hips 1.0, lean 0.6, **shoulders / arms 0.3** (the dropped inside shoulder moves the platform), cheat 0.5 → ≈ 4.9, plus the 0.4 slide for the last of the ≈ 5.3 half-width;
  - fore / aft: **step-in / sit-back pose 1.0**, hips 0.8, lean 0.4, arms 0.5, cheat 0.3 → ≈ 3.0;
  - up / down: low / high variants 1.0, knee + hip drop 0.8, lean 0.3, platform pitch 0.5, cheat 0.3 → ≈ 2.9.
  With one scalar, a ball 2.5 ahead takes a 2.5 "lunge" share pointing forward, but the 3 × 3 zones are height × side only, so no authored pose delivers a forward lunge (`side` = lunge.X / LungeReach → the centre zone). And the arms' sideways share is missing.
- **Fix (part 2):**
  1. Budget per axis in the root's frame (side / fore-aft / vertical), with the arms' share on each axis; realise fore / aft with a step-in / sit-back offset on the centre-column keys (or say why the zone keys already cover it).
  2. **Coverage that matters:** report zero-miss coverage **per box face** (front / sides / top / bottom / back) and **on real contact points** (every receive / dig contact relative to the receiver's root, from a Bots6 recording or a `match_record` log). The uniform 729-point grid counts the back face and the far corners, where balls almost never arrive. Give the max and the 95th-percentile miss on real contacts.
  3. If real contacts still miss at zero-miss coverage < 90 %, stop and put the options in QUESTIONS for the human (longer lunge 3.0, slide 0.6, cheat 0.75, or Option B as a measured flag), with the numbers each buys. Don't raise the caps on your own: the human picked "lean to make up the distance".
- **Confirmed:** your reading of "clamped so the ball stays on our side" is the intended one (the platform never sits past the ball; the normal never points back at the body). Not the net plane.
- **Architect's own correction:** `RECEIVE_CONTACT.md` §4.1 said option A "reaches the whole shell except the far corners". That came from the per-axis table, not a measured coverage. A's 51 % is the first measurement; §4.1 now says so.

### R-204 — minor (T-189 part C review, 11:35 AM PST Dec 5 live check-in; class K one source + A time base; Coder C, small) — two `incomingSpeed` functions, and the own receive's sound reads a different time than its pose
- **Status:** OPEN, **Coder C**, first (before T-199): small, pure + rows, no Studio.
- **What:** R-201 asked for **one** incoming speed for the pose, the hold and the sound. A landed `ReceiveRecoil.incomingSpeed` at 6d77c35 (10:43). T-189 part C (7bc52b8, 11:31) added a second one, `FeedbackMath.incomingSpeed` (its STATUS calls A's "planned"; it had landed), and calls it differently:
  - **Own receive** (`ContactFeedback:Predicted` ~340): `incomingSpeed(ballPath, GameClock.now())`. The pose and C's own hold use ActionController's `incomingSpeed(old, at)` (~573), where `at = predictAt or clientTime`. For a late receive, `at` is the contact tau, earlier than now, so the two numbers differ. Near a tier edge (50 / 90) the sound can say "firm" while the body recoils "hard", and the camera's dig push (`ownCamera`) takes the sound's number, not the pose's.
  - **Remote:** `incomingSpeed(before, payload.t0)` on ContactFeedback's own `ballPath` copy vs BodyAnimator's `lastTraj`. Same time, normally the same path; two copies to keep in step.
  - The two functions also validate differently (FeedbackMath returns nil without numeric `gravity` / `drag`; ReceiveRecoil has a fallback argument).
- **Fix:**
  1. Delete `FeedbackMath.incomingSpeed`; ContactFeedback calls `ReceiveRecoil.incomingSpeed`. Move its row's cases (clamp to t0, horizon) into `ReceiveRecoil.spec` if any aren't there.
  2. Own touch: evaluate at the prediction's contact. Either `BallRenderer:Predict` passes `startAt` through to `ContactFeedback:Predicted` (incoming at `startAt or clientTime`), or ActionController hands the same `incoming` it fires on `PoseEvent`. Your pick; say which.
- **Rows:** a late receive whose contact tau is 0.05 s before now, on a path whose speed crosses 90 between the two times: the sound tier, the camera push degrees and the recoil weight all read the same number. A source row: no `FeedbackMath.incomingSpeed`. Mutation: `GameClock.now()` back in `Predicted` fails.
- **Hash:** client only, unchanged.

### R-201 — minor (T-198 part 1 review, 10:15 AM PST Dec 5 scheduled run; class F frame rate + K replication / one source; Coder A, rides with T-198 part 2) — the receive recoil's incoming speed is a frame difference of the drawn ball, not the trajectory's own speed at contact
- **Status:** **CLOSED** (10:55 AM PST Dec 5): A 6d77c35. Pure `ReceiveRecoil.incomingSpeed` = `|Trajectory.velocityAt|` at the contact, clamped; remote / bot at `payload.t0` from the last frame's drawn path (read before the freeze return), own at the prediction's contact before `predictTouch` swaps the path, replay from `AnimSource.index`. C's own-receive hold reads the same number (`ownIncoming`). Rows 9–11 (same weight at 30 / 60 / 144 fps, a 1-stud snap gives 0, first receive after a 40-frame freeze), 7 of 7 mutants killed. **For C (T-189 part C):** `touchSound`'s receive incoming is this same `incomingSpeed`. Archive at the next scheduled run.
- **Where:** `src/client/Controllers/BodyAnimator.luau`: `step` sets `lastBallSpeed = ballVel.Magnitude` (the frame difference `(ballPos − lastBallPos) / dt`); `onTrajectory` and the own `PoseEvent "Receive"` pass it to `setRecoil`; `replayFrame` differences frames k−2 → k−1.
- **Problem:**
  1. **Not the server's number.** The server's incoming speed is `|Trajectory.velocityAt(old, contactT)|`. The client draws that same path, so it can compute the exact value. Part 2 tiers the sound from the incoming speed, and if the pose and the sound use different inputs, a ball near 50 or 90 can sound hard and look soft. The coder's "one source for the sound and the pose" covers the 50 / 90 thresholds, not the input speed.
  2. **Fragile.** A chord over one frame is half a frame stale. On a falling ball that is about g·dt/2: ~3 studs/s at 30 fps out of a 40-stud/s band. Any one-frame jump in the drawn ball inflates it: a reconcile / blend correction, a draw-delay change, or `dt` and the ball's clock disagreeing by a millisecond at 144 fps (~14 %). Any of these gives a soft ball a spurious hard recoil. `dt = 0` (a freeze) gives nil, so the recoil is silently lost on the first receive after a Stillpoint.
- **Fix:**
  - In `step`, keep `lastTraj = BallRenderer:GetTrajectory()`: the path being drawn on the last animated frame, read before this frame's broadcasts swap it (class K: never rely on the order of BallRenderer's and BodyAnimator's `OnClientEvent` handlers).
  - **Remote / bot receive (`onTrajectory`):** `incoming = |Trajectory.velocityAt(lastTraj, payload.t0)|`. `payload.t0` is the server's contact time. Clamp `t0` into `[lastTraj.t0, lastTraj.t0 + 10]`; nil if there is no `lastTraj`.
  - **Own receive (`PoseEvent`):** the same with `t = GameClock.now()` on `lastTraj`. Better still, have ActionController pass the `at` it already has (`fireReceive`: `old`, `at`) as an argument on the PoseEvent, so the pose uses the exact contact of the prediction.
  - **Replay:** `velocityAt` of the recorded incoming path at the touch's game time, if the track has it; otherwise keep the k−2 → k−1 difference.
  - Put the choice in a pure helper (`ReceiveRecoil.incomingSpeed(traj?, t, fallback?)`, finite or nil). Feed the same value to the T-198 part 2 `touchSound` call.
- **Rows:**
  - A falling ball at 30 / 60 / 144 fps gives the same weight within 0.01.
  - A drawn-ball snap of 1 stud on the frame before a 40-stud/s receive gives weight 0 (with the frame-difference version, it gave > 0).
  - The first receive after a freeze has a weight > 0 for a spike.
  - Mutation: going back to `lastBallSpeed` fails the snap row.
- **Note on the arc (no R, for the strips):** at peak, the recoil lowers the arms toward the body (Shoulders −30, Trunk +10, so −20° in world) and folds the elbows (+15). The spec said "back and up". The side strip at a full spike should show whether the platform reads as pushed back. If it reads as dropped, flip the shoulder sign or swap the share between Shoulders and Elbows. It's a tuning knob for the human's eye, not a defect.

### R-202 — minor (spot-check TouchService, class A time base + G latency; Coder C, networking) — a late receive's grace window is floored at the arrival time, so high-ping players lose the grace their client predicted
- **Status:** OPEN, **Coder C**, after R-199 (same latency theme).
- **Where:** `src/server/Services/TouchService.luau` ~643–646 calls `TouchMath.lateReceiveContact(traj, t, math.max(traj.t0, now() − Config.Net.MaxRewind), grace, …)`. The client's prediction (`TouchMath` ~1803) uses `math.max(traj.t0, releaseT − Config.Net.MaxRewind)`.
- **Problem:** `t` is already clamped to `[now − MaxRewind, now]`, so the scan is `[max(t − LateGrace, now − MaxRewind), t)`. With a one-way delay `d`, it shrinks to `MaxRewind − d`. At d = 0.2 s that is 0.05 s instead of 0.08 s. At d ≥ 0.25 s it is empty: no late receive at all. The client predicts the full 0.08 s, so a release 0.06 s late is drawn as a pass, refused `out_of_range`, and snaps back. This hits anyone with a one-way delay over MaxRewind − LateGrace = 0.17 s. The two sides of R-169's "the same `lateReceiveContact`" disagree on the floor.
- **Fix (Architect decision, no new Config):**
  - The grace is the server's own number, so the scan may go back `LateGrace` past the clamped `t`: the server floor becomes `math.max(traj.t0, t − Config.Net.MaxRewind)`, the same expression as the client's.
  - The deepest rewind is then MaxRewind + LateGrace = 0.33 s, inside the 1 s root history. `rootsBack` must return nil (→ `out_of_range`) rather than extrapolate if a sample is missing.
  - Update the comment at ~640 ("the clamps on t stay": they do; only the scan floor moves).
- **Rows (TouchMath / TouchService spec):**
  - Release 0.06 s after the ball left the box, one-way delay 0 / 0.1 / 0.2 / 0.3 s (t clamped at 0.25): the server accepts all four, at the same contact τ as the client's `lateReceiveContact`.
  - 0.09 s late is refused at every delay.
  - Mutation: putting `now() − MaxRewind` back fails the 0.2 / 0.3 rows.
- **Studio (A, batched):** the T-133 late-grace row at `IncomingReplicationLag 0.1`, plus one at 0.2 (restore 0 after).

### R-203 — minor (spot-check TouchService, class A time base; Coder C, small; Stillpoint is in scope, the Zone stays frozen as built) — the Stillpoint pick takes its Zone power and its stamina cost at arrival / unfreeze time, not at the press
- **Status:** OPEN, **Coder C**, after R-202.
- **Where:**
  - `TouchService:StillpointPower(player)` (~1640) calls `PlayerStateService:GetZoneMultipliers(player)` with no `t`, so it uses `now()` (PlayerStateService ~531). `TechniqueService` ~433 calls it in `startFreeze`, at arrival.
  - `TouchService:StillpointSpike` (~1599) calls `SpendForTouch(player, Config.Stamina.SpikeCost)` with no `zoneT`.
  - A normal `spike()` passes `t` to both (~1148). R-037 made that the rule.
- **Problem:** the Zone ends 0.1 s after the press and the request arrives 0.15 s later, so the pick gets power 1.0 and a non-Zone cost. A plain spike pressed at the same instant gets the Zone power. Small, but it is exactly R-037's class.
- **Fix:**
  - `function TouchService:StillpointPower(player: Actor, t: number): number` → `GetZoneMultipliers(player, t)`; TechniqueService passes `gameT` (the rewound press / contact time it already has).
  - In `StillpointSpike`, `SpendForTouch(player, Config.Stamina.SpikeCost, t)`.
  - No Zone code changes: only the time argument, which already exists.
- **Rows:** a Zone ending between the press and the arrival → the pick's power = Zone power and the cost = the Zone cost; ending before the press → 1.0. Mutation: dropping `t` fails the first row. The sim's default hash should be unchanged (bots have no Zone, and the sim doesn't rewind); report it.

### R-198 — major, plausible (spot-check BodyAnimator, class K replication order + the timing audit; Coder A, animation) — practice bots never play the take-off one-shot: `NetBotAir` is read on arrival, but the bot's root is drawn 1/30 s behind
- **Status:** **CLOSED** (10:55 AM PST Dec 5): A a58b0f6. Studio Bots6 confirmed it (before: 17 drawn-root rises → 0 take-off one-shots; after: 18 → 18, 0–1 frame after the drawn root rises; landings 21 / 21). Fix: pure `BotInterp.pushFlag` / `flagAt` puts `NetBotAir` on the drawn root's timeline; `PoseMath.BOT_LAUNCH_VY` for a live bot. `BotAirTimeline.spec` 9 rows at 30 / 60 / 144 fps, 4 of 4 mutants killed; CI green. Archive at the next scheduled run.
- **Where:**
  - `src/client/Controllers/BodyAnimator.luau` ~367–370: `liveSource.airborne` returns the raw `NetBotAir` attribute the moment it replicates.
  - ~360: `liveSource.velocity` is `BotLocomotion.velocity`, the finite difference of the **drawn** root. That root is `BotInterp.sample(now − Anim.BotRenderDelay)` (BotLocomotion ~228 / ~243, delay 1/30 s), smoothed with tau 0.08 s.
  - `src/shared/PoseMath.luau` `jumpEdgeStep` (~2150–2165) tests `edgeTakeoff(vy > LAUNCH_VY = 1)` only on the one frame where `airborne` turns true, and never again during that jump.
- **Problem:** BotService sets `NetBotAir = true` in the take-off hook (BotService ~1969). The attribute arrives with the first rising root sample, but the drawn root is still at the previous (ground) sample, so the vy seen on the edge frame is about 0. For a standing block jump, R-076 even inserts a ground sample at `t − interval`. So no Takeoff / BlockTakeoff / ApproachTakeoff starts, and nothing starts it later in the jump. The mirror image on landing: `NetBotAir = false` arrives while the drawn root is still about 1/30 s above the floor, so the Landing one-shot and the foot plant start early and `groundY` is taken mid-air. Replays don't have this problem, because their airborne flag and root share one timeline. `tests/AnimEdgeSim` feeds `jumpEdgeStep` a vy that is already rising on the edge frame, so no row covers it.
- **Step 0 (A, Studio, 2 min, confirm first):** Bots6 practice rally. Watch one bot rig's `NetAnimTakeoffAt` / `NetAnimLastTakeoff` (BodyAnimator ~681–682) across 5 bot jumps. If they don't update, the bug is confirmed. If they do, close this with the numbers and skip the fix.
- **Fix (preferred): put the airborne flag on the drawn timeline.**
  1. BotLocomotion records each `NetBotAir` change with its receive time, alongside the root samples (the same buffer, or a parallel one with the same trim).
  2. Expose `BotLocomotion.airborne(character): boolean?`, sampled at `now − Anim.BotRenderDelay` (the latest change at or before that time; `nil` when there are no samples).
  3. In `liveSource.airborne`, use `local a = BotLocomotion.airborne(character); if a ~= nil then return a end` before the raw attribute.
  4. Put the "latest change at or before t" lookup in a pure helper (BotInterp or LocomotionMath) with rows.
- **Fallback (only if step 1 is awkward):** in `jumpEdgeStep`, while `floorAirborne and e.airborne and not e.jumpShot and now − e.airSince <= Anim.TakeoffLateWindow` (new Config, 0.1 s), start the take-off as soon as `vy > launchVy`. Add a row that a late start happens at most once per jump.
- **Rows:** BotInterp + observedVelocity + jumpEdgeStep with the attribute flipping on the **first rising sample**: Takeoff starts within one frame of the drawn root leaving the floor, at 30, 60 and 144 fps. A landing row: Landing starts within one frame of the drawn root reaching the floor, not 1/30 s early. Mutation: reading the raw attribute again fails the take-off row.
- **Studio (after the fix):** the same 5 bot jumps all update `NetAnimTakeoffAt`, and a side capture of one bot's block jump shows the take-off pose. Cosmetic only; the sim and the hash are unchanged.

### R-199 — minor (spot-check BodyAnimator, class C prediction exits + class G latency; Coder C, the player's own mechanics) — two fixed client windows are shorter than a high-ping round trip
- **Status:** OPEN, **Coder C**, after T-201 (small; pure + Config + rows, no Studio). (9:30 AM PST Dec 5)
- **(a) Serve toss timeout:** BodyAnimator ~1417–1431 → `PoseMath.tossRefusedExit` (~2345–2356) cuts the toss pose back to ServeHold if `NetServeHold` is still true `Anim.ServeTossRefuseGrace = 0.3` s after the release (Config ~2727). At an RTT above about 0.4 s (floater: release 0.1 + 0.3; jump toss: 0.08 + 0.3), an **accepted** toss is cut: the arm snaps back while the player's ball is in the air, then the hold drops when the attribute clears. R-035 already sends an explicit `TossRefused`, so this timeout only has to cover a **lost** message.
- **(b) Own block dedupe:** BodyAnimator ~1712–1724 with `PoseMath.ownResolvedBlockPress` (~2021–2034). `Anim.OwnBlockDedupe = 0.15` s (Config 1591). When the server resolves our block itself (the R-061 race), its broadcast arrives one one-way latency after our local press. Past about 0.15 s (RTT above roughly 300 ms), BlockPress plays twice.
- **Fix:**
  - (a) `grace = math.max(Anim.ServeTossRefuseGrace, rtt + Anim.ServeTossRefuseMargin)`, with a new Config `ServeTossRefuseMargin = 0.15`. `rtt` comes from the client's existing ping estimate (`NetClock` / GameClock if there is one; otherwise `Players.LocalPlayer:GetNetworkPing()`). **Fact-check that API on create.roblox.com before using it.** This run couldn't fetch the page. Use it the way the docs define it, one-way or round trip, and name which in a comment. Put the max in `PoseMath.tossRefuseGrace(base, margin, rtt)`.
  - (b) Raise `OwnBlockDedupe` to 0.5 s. Two real block contacts by the same player within 0.5 s aren't possible, and `OwnSpikeDedupe` is already 1 s for the same reason.
  - **Rows:** `ServeTossRefuse.spec`: an accepted toss at RTT 0.5 s isn't cut; a lost message (no attribute change, no TossRefused) still exits within `grace + 1 frame`; the 0.3 s floor holds at RTT 0. A `BlockPress` row: the server echo arriving 0.3 s after our press doesn't restart the press. Update the rows that pin 0.3 / 0.15. Client only; the hash is unchanged.

### R-200 — minor (spot-check BodyAnimator, class D exit paths: respawn; Coder A, small, rides with the next BodyAnimator commit) — the Jumping-hook `StateChanged` connection is never disconnected
- **Status:** **CLOSED** (10:55 AM PST Dec 5): A a58b0f6 disconnects the Jumping / Died hooks on respawn in BodyAnimator and HitboxEditorController. CI green. Archive at the next scheduled run.
- **Where:** `BodyAnimator.luau` ~2262–2289. `hookCharacter` connects `humanoid.StateChanged` on every `CharacterAdded` and never disconnects it.
- **Problem:** the behaviour is safe, because the handler returns when `player.Character ~= character`. But the project doesn't set `Workspace.PlayerCharacterDestroyBehavior`, so an old character that is only parented to nil rather than destroyed keeps its Humanoid and Model alive through this connection. That leaks one character per respawn. **Check the property's exact default on create.roblox.com when you fix this;** the fix is correct either way. `HitboxEditorController` ~938 / ~949 has the same pattern with `Humanoid.Died`. Fix it there too in the same commit.
- **Fix:** keep `local hookConn: RBXScriptConnection?` at module level. At the top of `hookCharacter`, disconnect any previous `hookConn` before `hookConn = humanoid.StateChanged:Connect(...)`. Also add `player.CharacterRemoving:Connect(function() if hookConn then hookConn:Disconnect(); hookConn = nil end end)`. No row is needed (it's a view connection). Mention it in STATUS.

### R-193 — minor (spot-check CharacterController, class D exit paths: character reset / death; Coder C, player's own mechanics) — a reset mid-dive leaves the lunge's LinearVelocity driving the dead root
- **Status:** **REOPENED, part 2 (11:55 PM PST Dec 4, A-181).** Part 1, the client lunge stop at 97526b7, passes A's Studio row. Part 2, **Coder C**: the server-side stop on `Humanoid.Died`, because the server copy keeps lunge speed after the ownership hand-off (A 7b80781, Q-132).
- **Where:** `src/client/Controllers/CharacterController.luau` `update` (line ~559) returns at `h.Health <= 0` before `stepDive`;
  `onCharacter` (line ~675) only clears the dive state when the **new** character arrives.
- **Problem:** Esc → Reset Character (allowed: nothing sets `ResetButtonCallback`) during the lunge sets Health 0. From that frame on,
  `stepDive` never runs again, so `NetDiveVelocity` (`ForceLimitsEnabled = false`) stays enabled at the last `PlaneVelocity` for the whole
  RespawnTime (5 s default): the dead root keeps going in `diveDir` at lunge speed, and the net-wall cut (`lungeVelocity`'s
  `Court.lungeTowardWall`) is never re-evaluated, so it pushes on the wall with unlimited force. The float already handles this (`stepFloat`
  checks `h.Health > 0`); the lunge doesn't. Same gap for Health reaching 0 any other way (falling out of the world).
- **Fix:**
  1. Pure helper `DiveMath.dropOnDeath(health: number, diving: boolean): boolean` (= `diving and health <= 0`).
  2. In `update`, **before** the early return: `if h and DiveMath.dropOnDeath(h.Health, diving()) then CharacterController:DropAll() end`
     (DropAll already ends the lunge, ends the dive and clears the queue / charge; it runs once because `diving()` is false after it).
  3. Rows in `tests/Dive.spec` (where the DiveMath rows live): (alive, diving) → false, (0, diving) → true, (−5, diving) → true, (0, not diving) → false. Mutation
     (`health < 0`) must fail the `0` row.
- **Studio row (owed, lane A batch):** Play Solo, dive, reset on the 3rd lunge frame (InputInject + `Humanoid.Health = 0` via the debug
  bridge): the root's horizontal speed ≤ 0.5 studs/s within 2 frames, `NetDiveVelocity.Enabled == false`.

### Old reviews after the T-195 audit (B 3029372; Architect verdicts 3:40 AM PST Dec 5): full original text in `coord/architect/archive/REVIEWS-old-open.md` (grep the ID)
- **R-073: CLOSED** (archived).
- **R-063 — major, lane B:** fix 3 **IN CODE** behind `Bot.DiveSearch` 0 (B 31efbe5; mirror sweep dig +7.9 / side-out −6.0) → **A-187 one-team arm decides the flip.** Original text: fix 3, the **dive search**. `diveStart` is still one point, one timing and one direction, tried only when the receive is infeasible. Build `diveOptions` (several times × directions, including a pre-dive), scored like the receive options, behind a new flag `Bot.DiveSearch`. Also report the pass-distance metric. This is the human's own complaint ("even a human could dive to those spots and the bots don't even try") and the PERFECT BOTS rule applies. Phase standard + 60 × set sweep vs a9923504; flip only if dig / side-out don't drop.
- **R-069 — major, STILL OWED, lane B, after R-063:**
  - fix 2 (a reflex press when a ball comes at a bot with no call) + A-062 (a backup may dive);
  - fix 3 **on the board-0 path** (`Bot.IntentBoard` is KILLED, so don't revive it): a cell whose nearest bot is taken goes to the next-nearest free bot, not dropped (BotBrain:6314);
  - fix 4 (cover holds through the dig: `setPhase("transition")` must not reset everyone);
  - fix 5 (`prevOwner` in both `BotTeam.call` sites).
  - One flag per fix; each gets its own sweep line.
- **R-077 — minor, lane B, after R-069:** item 4 (the readers use `pa.window`, not only `contactAt`) plus its entropy row. **Item 2 is DROPPED**: its premise went away (charge-0 attacks are 1 %, not 12.5 %). Items 1 and 3 are done.
- **R-068 — DEFERRED (anti-exploit: #1, #2, #6).** #4 is done and #5 obsolete. **#3 FIXED IN CODE** (C 36b77cd, CI green, 4:30 AM PST Dec 5): a per-player delay EWMA gives maxAge = clamp(delay + 0.05, MaxRewind, 0.5). At lag 0.3 ≥ 114 / 120 reports are accepted, and nothing changes under ~0.2 s. **Studio row owed (A, next batch):** lag 0.3, the root follows without fallbacks. Note for the deferred anti-exploit work: a forged-old stamp can buy at most 0.5 s of report age (the cap). Original text of #3: one-way delay > 0.25 s drops every root report. Add a per-player delay estimate, or prove with a lag-0.3 row that play still works; say which. #7 is documented behaviour, so leave it.
- **R-058 — DEFERRED** (TouchRequest budget, anti-exploit); its nit is done.
- **R-023 — minor, lane A, fold into T-181** (grounded weight): fix 1 `shuffleFeetStep` rotates about the root (`holdFeet`), fix 2 hold soles at 0.00 ± 0.03. B's pending row in RigFK.spec ("R-023 fix 2") becomes a live row in that commit. Studio: the R-020 captures.
- **R-036 — minor, lane A, fold into T-186** (defense / athletic): `PoseMath.rootLift`; B's pending row in PoseMath.spec becomes live; Studio `tools/dive_handoff` row as B wrote it.
- **R-038 — code DONE; only the 2-client look is owed** (Clients-and-Servers, lag 0.1: the non-hitter's drawn ball and hitter glide ≤ 0.05 studs per frame through press / pick / release). It goes with the human's 2-client session (REVIEWS header list).
- **Pending rows** (`tests/run` `{ pending = "R-###" }`, B): listed, never run, counted in coverage. The lane that fixes the item turns its row live in the same commit.
