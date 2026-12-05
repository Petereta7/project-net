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

### R-206 — minor (T-202 part 1 review, 12:15 PM PST Dec 5 scheduled run; class F frame rate; Coder A, rides with T-202 part 2, before the cheat is wired) — the ball cheat's ease-in and its decay after the touch are counted in frames, so they run 2.4× faster at 144 fps than at 60
- **Status:** **CLOSED** (2:03 PM PST Dec 5): A cc3cbf3, before any wiring. `cheat(gap, t, tc, p)` eases over `CheatLead` 0.05 s; `decay(offset, along, since, p)`: sideways gone by `SideTime` 0.05 s, along-path `AlongDecay ^ (since × 60)`; rows 13–14 at 30 / 60 / 144; mutants killed; CI green. Archive at the next scheduled run.
- **Where:** `src/shared/ReceiveContact.luau` `cheat(gap, frame, p)` (~361–374: `ease = frame / CheatFrames`) and `decay(offset, along, frames, p)` (~378–384: `AlongDecay ^ frames`, sideways gone in `SideFrames` frames); `Config.Anim.ReceiveContact.CheatFrames 3 / SideFrames 3 / AlongDecay 0.85`; `tests/ReceiveContact.spec` rows 13–14 (60 fps only, unlike rows 2 / 3 / 7 / 8 / 10).
- **Problem:** the T-202 spec said "ease in over 3 frames", "gone in 2–3 frames", "~0.85 per frame". Those were **60-fps frames** (my wording; RUN.md class F: the same result at 30 / 60 / 144). Counted per rendered frame:
  - the ease-in lasts 0.10 s at 30 fps, 0.05 s at 60 and 0.021 s at 144: on a 144-Hz screen a 0.5-stud cheat lands in 21 ms (≈ 24 studs/s of visible nudge), the snap the ease exists to hide;
  - after the touch the along-path part keeps 0.85^n: after 0.1 s that is 0.85^3 = 0.61 at 30 fps, 0.85^6 = 0.38 at 60 and 0.85^14.4 = 0.096 at 144. Same ball, three different looks;
  - "the contact frame" = `frame >= CheatFrames` only if the caller starts counting exactly CheatFrames frames before tc; a frame-rate dip in between moves the full cheat off the contact frame.
- **Fix:**
  1. Seconds, anchored on tc: `cheat(gap, t, tc, p)` with `ease = clamp((t − (tc − p.CheatLead)) / p.CheatLead, 0, 1)` (full at `t ≥ tc`, so a gap within the cap is closed on whichever frame first reaches tc), the same vertical-first cap. Config `CheatLead = 0.05` (= 3 frames at 60) replaces `CheatFrames`.
  2. `decay(offset, along, since, p)` with `since` = seconds after the touch: sideways × `clamp(1 − since / p.SideTime, 0, 1)` with `SideTime = 0.05` (replaces `SideFrames`), along-path × `p.AlongDecay ^ (since × 60)`. Keep `AlongDecay = 0.85` and comment it "per 60-fps frame".
  3. TuneList rows for `CheatLead` / `SideTime` (seconds) if you expose them.
- **Rows (rows 13–14 at 30 / 60 / 144, frame starts as in row 2):** on the first frame with t ≥ tc a 0.3-stud gap has ≤ 0.1 left at all three; the ease at tc − 0.025 is 0.5 ± one frame's share; after the touch the sideways part is 0 by since = 0.05 s and the along part at since = 0.1 s is 0.85^6 ± 1e-6 at all three. **Mutation:** `AlongDecay ^ frames` (frame-counted) fails the 144 row.
- **Note (no fix asked, for part 2's rows):** `stepLimit` is already in deg/s (Rate 360, LastRate 720), right. Its `FrameCap 12` (the spec's "no joint > 12° a frame" row, my number) halves the last-window speed at 30 fps (24° wanted, 12 allowed). Keep it; part 2's on-contact rows at 30 fps (≤ 0.15 stud) are the judge. If a 30-fps row misses only because of the cap, raise `FrameCap` to 24 and say so: the deg/s limits are the real rule, the cap only guards a frame hitch.
- **Hash:** client presentation only, unchanged.

### R-207 — minor (T-202 part 1 review, 12:15 PM PST Dec 5 scheduled run; the timing audit: the contact pose on the touch's frame; Coder A, rides with T-202 part 2) — a buffered press's box-skin entry wins only when it is earlier than the closest approach, so a ball that enters the box after its closest approach gets its contact pose before the touch
- **Status:** **CLOSED** (2:03 PM PST Dec 5): A cc3cbf3. A given entry in [now, now + Horizon] is the contact, early or late; new row 21 uses the server's own sweep and finds a flat ball whose closest approach is 2.47 outside the box and whose entry comes 0.064 s later: tc = the entry at 30 / 60 / 144; CI green. Archive at the next scheduled run.
- **Where:** `src/shared/ReceiveContact.luau` `predict` ~164: `if entryT and finite(entryT) and entryT >= now and entryT < tc then`; `tests/ReceiveContact.spec` row 2 pins it ("a later entry doesn't").
- **Problem:** the module's own header says why `entryT` is passed: for a buffered press or a bot, *the touch fires the moment the ball meets the box skin*. Then the entry **is** the contact, early or late. The closest approach to the sweet spot can come **before** the entry when it happens outside the box. The receive box is tilted 30° front-down (`BoxTiltFrontUp = false`), so its top face drops toward the front and the sweet spot (1.4 ahead, 0.2 up) sits only ~0.87 stud above the box's mid-plane. Measured here (a seeded sweep of balls at 20–90 studs/s, g 80, through `TouchMath.receiveBox`'s geometry with the ball radius): 751 of 200 000 random paths reach their closest approach (1.0–2.5 studs from the sweet spot) outside the box and enter it **0.03–0.08 s later** (2–5 frames at 60 fps), e.g. a 57-stud/s near-flat ball from 13° off the facing: closest 1.09, entry +0.031 s. With `entryT < tc` required, `tc` stays on the closest approach: the IK is full, the contact key and the cheat's full value land there, and the server's touch (and the hit-stop, the sound) fire at the entry afterwards. The pose lands early, which is the bug T-202 item 6 exists to remove. The T-202 spec's "or the box-skin entry for buffered presses and bots" meant: for those, use the entry.
- **Fix:** when `entryT` is given, finite and in `[now, now + Horizon]`, `tc = entryT` and `miss = dist(entryT)`, whatever the closest approach says (and don't return nil for the PredictRadius test then: the ball is in the box at the entry). Outside that window, ignore `entryT` as today.
- **Rows:** row 2: "a later entry wins too" (`bestT + 0.05` → `tc = bestT + 0.05`); a new row with a flat ball whose closest approach to the sweet spot is outside `TouchMath.receiveBox` and whose box entry (`TouchMath`'s own slab test) is later: `tc` = the entry at 30 / 60 / 144. **Mutation:** `entryT < tc` back fails the new row.
- **Hash:** client presentation only, unchanged.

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
- **Status:** **CLOSED** (12:58 PM PST Dec 5): C 61b4f04. `FeedbackMath.incomingSpeed` deleted; remote via `ReceiveRecoil.incomingSpeed(before, payload.t0)`; own touch: `BallRenderer:Predict` reads it on the pre-swap drawn path at `startAt or clientTime` (the recoil's path and time) and passes it to `Predicted`, which reads no clock. Row 15: a late receive crossing 90 between contact and now gives one number for recoil, push and pitch; 8 of 8 mutants killed; CI green. Archive at the next scheduled run.
- **What:** R-201 asked for **one** incoming speed for the pose, the hold and the sound. A landed `ReceiveRecoil.incomingSpeed` at 6d77c35 (10:43). T-189 part C (7bc52b8, 11:31) added a second one, `FeedbackMath.incomingSpeed` (its STATUS calls A's "planned"; it had landed), and calls it differently:
  - **Own receive** (`ContactFeedback:Predicted` ~340): `incomingSpeed(ballPath, GameClock.now())`. The pose and C's own hold use ActionController's `incomingSpeed(old, at)` (~573), where `at = predictAt or clientTime`. For a late receive, `at` is the contact tau, earlier than now, so the two numbers differ. Near a tier edge (50 / 90) the sound can say "firm" while the body recoils "hard", and the camera's dig push (`ownCamera`) takes the sound's number, not the pose's.
  - **Remote:** `incomingSpeed(before, payload.t0)` on ContactFeedback's own `ballPath` copy vs BodyAnimator's `lastTraj`. Same time, normally the same path; two copies to keep in step.
  - The two functions also validate differently (FeedbackMath returns nil without numeric `gravity` / `drag`; ReceiveRecoil has a fallback argument).
- **Fix:**
  1. Delete `FeedbackMath.incomingSpeed`; ContactFeedback calls `ReceiveRecoil.incomingSpeed`. Move its row's cases (clamp to t0, horizon) into `ReceiveRecoil.spec` if any aren't there.
  2. Own touch: evaluate at the prediction's contact. Either `BallRenderer:Predict` passes `startAt` through to `ContactFeedback:Predicted` (incoming at `startAt or clientTime`), or ActionController hands the same `incoming` it fires on `PoseEvent`. Your pick; say which.
- **Rows:** a late receive whose contact tau is 0.05 s before now, on a path whose speed crosses 90 between the two times: the sound tier, the camera push degrees and the recoil weight all read the same number. A source row: no `FeedbackMath.incomingSpeed`. Mutation: `GameClock.now()` back in `Predicted` fails.
- **Hash:** client only, unchanged.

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

### R-199 — minor (spot-check BodyAnimator, class C prediction exits + class G latency; Coder C, the player's own mechanics) — two fixed client windows are shorter than a high-ping round trip
- **Status:** OPEN, **Coder C**, after T-201 (small; pure + Config + rows, no Studio). (9:30 AM PST Dec 5)
- **(a) Serve toss timeout:** BodyAnimator ~1417–1431 → `PoseMath.tossRefusedExit` (~2345–2356) cuts the toss pose back to ServeHold if `NetServeHold` is still true `Anim.ServeTossRefuseGrace = 0.3` s after the release (Config ~2727). At an RTT above about 0.4 s (floater: release 0.1 + 0.3; jump toss: 0.08 + 0.3), an **accepted** toss is cut: the arm snaps back while the player's ball is in the air, then the hold drops when the attribute clears. R-035 already sends an explicit `TossRefused`, so this timeout only has to cover a **lost** message.
- **(b) Own block dedupe:** BodyAnimator ~1712–1724 with `PoseMath.ownResolvedBlockPress` (~2021–2034). `Anim.OwnBlockDedupe = 0.15` s (Config 1591). When the server resolves our block itself (the R-061 race), its broadcast arrives one one-way latency after our local press. Past about 0.15 s (RTT above roughly 300 ms), BlockPress plays twice.
- **Fix:**
  - (a) `grace = math.max(Anim.ServeTossRefuseGrace, rtt + Anim.ServeTossRefuseMargin)`, with a new Config `ServeTossRefuseMargin = 0.15`. `rtt` comes from the client's existing ping estimate (`NetClock` / GameClock if there is one; otherwise `Players.LocalPlayer:GetNetworkPing()`). **Fact-check that API on create.roblox.com before using it.** This run couldn't fetch the page. Use it the way the docs define it, one-way or round trip, and name which in a comment. Put the max in `PoseMath.tossRefuseGrace(base, margin, rtt)`.
  - (b) Raise `OwnBlockDedupe` to 0.5 s. Two real block contacts by the same player within 0.5 s aren't possible, and `OwnSpikeDedupe` is already 1 s for the same reason.
  - **Rows:** `ServeTossRefuse.spec`: an accepted toss at RTT 0.5 s isn't cut; a lost message (no attribute change, no TossRefused) still exits within `grace + 1 frame`; the 0.3 s floor holds at RTT 0. A `BlockPress` row: the server echo arriving 0.3 s after our press doesn't restart the press. Update the rows that pin 0.3 / 0.15. Client only; the hash is unchanged.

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
