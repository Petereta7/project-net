# Code reviews

> Owner: **Architect**. Coder: fix OPEN items (blocker → major → minor) and report `R-### FIXED @ <sha>` in `coord/coder/STATUS.md`.

> **ARCHIVE (2:45 PM PST Nov 30, T-123 speed-up):** CLOSED / fixed-in-code reviews moved **verbatim** to `coord/architect/archive/REVIEWS-closed.md`.
> Only open items stay here. Grep the archive for an ID a task or answer cites; don't read it whole.
> **Owed Studio rows from archived reviews (lane A, batched Play Solo; updated 6:10 AM PST Dec 1):** T-129's dive rows (**claimed by A 949aad6**; A-127: ~21-stud dive lands / recovers + the net row at 120 studs/s, **+ R-172's RootReport stats row**)),
> R-171's single-thump + reject rows once C lands it, T-122's owner rows + window captures, R-038's dig row + the map-slice timing row (the Play Solo half **passed**, A d3aa917), R-173's back-to-back dive row once fixed, and the **2-client rows** (T-128 dive / run
> through a second player and the net; T-132 fade only on the moved player's screen + the R-163 bumped human; R-038) — MCP runs Play Solo only,
> so the 2-client rows go to the human or a Clients-and-Servers session. **Passed and struck:** (A, 1257665) R-169 late receives ≤ 0.424 stud
> at lag 0 / 0.1; (A, 7048e5d) R-165 step 3 (lost tally empty, 91 rallies); (A, 4b14de2) R-146 net knock at lag 0.1 plays once; (A, c4465d4)
> T-096 part 3 step 3 (15 / 15 slid outside sets ≥ the full hand; tired Max sets short at charge 1); (A, 4942ced) R-170 autopilot aim;
> (A, a61fb37) R-154 deferred Jump release over a freeze; (A, 6129e55) R-165 step 4; (A, e04a9a6) R-140, R-032, T-133 late-grace row; (A,
> 3f25b35) R-167; earlier R-164 capture, R-156, R-159, T-132 slice 2 Play Solo rows, T-117 part 2, R-153 / R-157, R-143, R-035, R-122, R-060.
> Live confirmation still owed by the first live recording: R-117 / R-125 / R-131 (no twitching bot).

### R-172 — major (lane C, or B if it is free first; from the T-129 review; classes F frame rate, G latency, I trust) — the root-report plausibility bound uses the dive's **average** speed, not its **peak**: at `Dive.Distance` 21 **every human dive drops 6 reports in a row and falls the player back to the server root** — OPEN (6:10 AM PST Dec 1)
- **Where:** `HistoryStamp.horizontalSpeed()` (src/shared/HistoryStamp.luau:81–83) = `max(SprintSpeed, Config.Dive.Distance / Config.Dive.Duration)`
  = 60 studs/s at 21 (× `RootReportSpeedMargin` 1.25 = **75**). The lunge is ease-out: `DiveMath.lungeSpeed(t) = 2·D/T·(1 − t/T)`, so its
  peak is **2·D/T = 120 studs/s** at t = 0 (Dive.spec asserts it). `HistoryStamp.plausible` compares against the **last accepted** report, so
  once one fails the gap keeps growing.
- **Hand trace (60 Hz reports, sprint 24.4 before the dive; Python, re-runnable):** move since the last accepted report vs the bound
  `75·dt + 0.5`: frame 1 **1.95 vs 1.75**, 2 3.81 vs 3.00, 3 5.57 vs 4.25, 4 7.24 vs 5.50, 5 8.81 vs 6.75, 6 10.29 vs 8.00 → 6 fails =
  `RootReportMaxFails` → `HistoryStamp.reset` (all reports cleared) + the "[NET] RootReport: … fell back to the server root" line, **on every
  dive**, at 30, 60 and 144 fps alike. At the old 14 the first frame was exactly on the edge (1.333 vs 1.333) and passed at 60 / 144, but at
  **30 fps (30 Hz reports) it already fell back on every dive** — pre-existing class F, same fix.
- **Effect:** for the dive's first ~0.1 s and the 0.25 s of history before it, `RootReportService:RootAt` → nil, so every check that reads
  `TouchService.sampleAt` (receive / block / set, the late-receive grace) uses the server's own trailing root, and `:Latest` → nil (bots read a
  diving human from the server root). Dive digs themselves still pass through A-025's lunge allowance, which is why nothing in CI or the sweeps
  shows it (MatchSim bots send no reports). Second bug in the same line: it reads **Config**, but T-126 / T-129 tell the owner to change
  `Dive.Distance` live in the tuning menu (TuneList range up to 63 → peak 360 studs/s); the bound must follow the live value.
- **Fix:** `HistoryStamp.horizontalSpeed()` = `math.max(Tune.get("Movement.SprintSpeed"), 2 * Tune.get("Dive.Distance") / Tune.get("Dive.Duration"))`
  (the lunge's peak, = `DiveMath.lungeSpeed(0)`; require Tune, not DiveMath, to stay out of DiveMath's TouchMath dependency). `limits()` is
  already built per call in RootReportService, so the live value flows through. No other change; no sim decision moves (`--same` on
  **bf8c1c09** must be IDENTICAL — state it).
- **Rows (HistoryStamp.spec):** (1) `L.maxHorizontalSpeed` = 2·21/0.35·1.25 = **150**; (2) **lunge replay**: sprint 24.4 for 0.2 s, then
  `DiveMath.lungeOffset` sampled at 30 / 60 / 144 fps with reports at min(fps, 60) Hz, two start phases (on a frame / half a frame) and
  server positions = the same samples, through `HistoryStamp.offer` → **0 implausible drops, 0 fallbacks**; **mutation** (back to D / T) →
  ≥ 6 drops + 1 fallback at 60 Hz (red); (3) Tune row: `Dive.Distance` 42 → the bound follows (2·42/0.35·1.25 = 300), restored after.
- **Studio (lane A, add to the T-129 dive rows you claimed):** the RootReportService `stats` bridge (`fails` / `fallbacks` / `dropped`)
  before and after 5 sprint dives, at lag 0 and 0.1: after the fix the deltas are 0. If `dropped` shows **untrusted** reports at lag 0.1
  (the server's trailing copy more than `RootTrustDistance` 14 behind a 120 studs/s lunge), report the counts and I decide (a dive allowance
  like A-025's, not a bigger global trust distance). Running it once before the fix too is welcome (it should show 1 fallback per dive).

### R-173 — minor (lane A, after the owed testing rows — rule 7; spot-check BodyAnimator; classes D exit paths, L re-entrancy, standing rule 4) — a dive started on the first frame after the previous dive's recovery shows **no dive pose**: the whole 21-stud lunge is drawn in the ready stance — OPEN (6:10 AM PST Dec 1)
- **Where:** `BodyAnimator` holdTarget (src/client/Controllers/BodyAnimator.luau:624–628) restarts the dive one-shot only when
  `st.holdName ~= "Dive"`. **Local:** CharacterController ends the dive in its Heartbeat (`stepDive` → `endDive`, :463 / :563, connected at
  :858); BodyAnimator samples on **PreSimulation** (:1752). A Q press in the next frame's input phase (before PreSimulation) starts the new dive
  (`InputLogic.diveDecision` "now"), so BodyAnimator reads `GetNetPose() == "Dive"` on both frames, never re-enters the hold, and samples the
  **old** shot past its last key → `sampleOneShot` nil → `or ready` → the ready pose for the whole second dive. Presses during recovery are
  "none" (by design, T-072 (f)), so a player mashing Q to re-dive lands on that first free frame often. **Remote:** the client sends the
  None and the new Dive ActionStates ~1 frame apart; the server sets `NetPose` None → Dive within one replication step and the attribute can
  coalesce, so other clients can miss the None the same way.
- **Fix:** key the dive shot on the **dive's start**, not on the hold name. Local: `CharacterController:GetDiveStart()` (diveStartClock);
  remote: the Player attribute `NetDiveAt` (PlayerStateService:242; ReplayService already reads it). Pure helper, e.g.
  `PoseMath.diveShotStale(holdName, shotFor: number?, diveStamp: number?) -> boolean` (true → build a new shot and remember `shotFor =
  diveStamp`); keep the holdName rule as the fallback when no stamp is known.
- **Rows:** table at 30 / 60 / 144 fps: a second dive 0 / 1 / 2 / 3 frames after the first one's recovery ends, local (no None frame at gap
  0) and remote (with and without a None sample) → the new shot starts on the dive's first sampled frame (`NetAnimDiveT` ≈ 0); a stamp
  that doesn't change (the same dive) never restarts; **mutation** (holdName-only rule) → red at gap 0. Studio (batch it): harness dive →
  InputInject Q on the first frame after recovery → `NetAnimDiveT` resets.

### R-171 — minor (lane C; from C's R-169 note + spot-check BallRenderer; class C prediction / feedback, class D exit paths) — a late receive's prediction is keyed on τ, not on the request time: **every accepted late receive plays its thump twice**, and a **rejected** one leaves a ghost pass for 1 s — OPEN (5:10 AM PST Dec 1)
- **Where:** `ActionController.fireReceive` (src/client/Controllers/ActionController.luau:488–494) sends `clientTime = lateAt` (the release) but
  calls `predictTouch(predicted, at, …)` with `at = predictAt` (τ, before the release since T-133; R-169 made τ the server's contact). So
  `BallRenderer:Predict` (BallRenderer.luau:1011–1022) stores `pending.clientTime = τ` and `ContactFeedback:Predicted` remembers τ. Three
  consumers compare that against the **request** time:
  1. `FeedbackMath.shouldPlayTouch` (FeedbackMath.luau:82): the server's echo carries `requestTime = lateAt` → not found in `played.times`
     → **the server's answer plays the Receive thump + puff a second time**, one round trip after the predicted one (≈ 0.05 s at lag 0,
     ≈ 0.25 s at lag 0.1 — clearly two hits). τ stays in `played.times` until DedupeMemory pushes it out.
  2. `BallRenderer` reconcile (:535): `isOurAnswer` false → the log says "(another touch won)" (cosmetic; the blend is the same).
  3. `onRejected` (:584–588) matches `p.clientTime == payload.clientTime` (= lateAt) → **never matches** → a rejected late receive (server's
     late scan finds no contact: drawn ≠ server path, body moved, lag) keeps the predicted pass drawn until `Ball.PredictionTimeout` (1 s),
     then blends back. Class C: "every refusal reaches the client … the rejected exit restores everything" — here it takes 1 s instead of one
     round trip. Pre-existing since T-133 (predictAt = last.t had the same mismatch); R-169 didn't cause it.
- **Fix (step 1, required):** give `Predict` the request time separately. `BallRenderer:Predict(traj, clientTime, kind, startAt: number?)`:
  `pending = { clientTime = clientTime (the REQUEST time), startAt = startAt or clientTime, … }`; the "older than our touch" test at :537 uses
  `p.startAt` (the drawn path's start); `ContactFeedback:Predicted(kind, traj.p0, clientTime)` remembers the request time. `predictTouch`
  passes both; `fireReceive` passes `payload.clientTime` and `at`. Every other caller passes one time as today (no behaviour change).
- **Step 2 (same commit, ≤ 10 min; closes R-169's 0.36–0.42 rows):** in `TouchMath.lateReceivePredictAt`, first test
  `TouchMath.lateReceiveHits(traj, releaseT, root, hitboxMult)` — it is the server's **ordinary** check at τ = t (TouchService.receive :611:
  `receiveSweepHit(bodySweep(traj, t), …, HitTolerance)` = `serverBodySweep` at t). On a hit return `(releaseT, true)`; else the late scan as
  now. The send decision stays untouched.
- **Rows:** (1) FeedbackMath: `remember(played, lateAt)` then `shouldPlayTouch({ toucher = me, requestTime = lateAt, kind = "Receive" })` →
  false (and the τ-keyed mutation → true, red); (2) wiring (LateReceivePredict.spec row 4 style): `fireReceive` passes the request time as
  Predict's `clientTime` and τ as `startAt`; `onRejected` / `isOurAnswer` compare the request time; (3) step 2: A's trial at 0.034 / 0.050 s →
  predicted τ = releaseT when the ordinary tolerant test hits, = the late-scan τ at 0.065 s (both = the server's contactT in a server-side
  replay of the same request, error 0); class F 30 / 60 / 144 unchanged; mutation: skip the ordinary test → the 0.05 s row is 0.4 stud off,
  red. Hash unchanged (client + pure function only bots never call).
- **Studio (lane A, next batch, A's R-169 setup):** per accepted late receive: **one** Receive thump (`NetThump` Played hook, as in R-146's
  probe), reconcile line without "(another touch won)", correction ≤ 0.05 stud on the 0.034–0.050 s rows too. Reject row: make the server
  refuse one late receive (e.g. release at ~0.07 s with `IncomingReplicationLag` 0.1 and the root moved ≥ 1 stud by placement right after the
  release, or any reproducible refusal) → `Prediction cancelled (rejected out_of_range)` within RTT + 1 frame, no 1 s ghost.
- **When:** C, after the A-124 seam slice (a) it claimed, **before R-168**. ≤ 30 min.

### R-168 — minor (lane C; Studio batch part 3, R-122 row; class C prediction) — a foot-fault serve is predicted as a full serve, then snaps back 31 studs — OPEN (2:10 AM PST Dec 1)
- **Evidence (A, b41bf32):** at lag 0.1, a floater hit from inside the court (x −50): the server faults it (`Serve fault: foot_fault`, toss
  drops where it is), but the hitter's client draws a full serve for the round trip, then `Reconcile Toss (another touch won): correction
  31.114 studs` at +0.25 s. Class C says a prediction must match what the server will do when the client can know it.
- **Fix:** the rule is already pure (`TouchMath` :1640, the foot-fault check on the grounded X). Before predicting a serve hit, the client
  runs the same check on its own grounded-X history; on `foot_fault` it predicts the server's outcome — the toss keeps dropping where it is
  (`BallSim.dropAt`-equivalent, kind Toss), no serve path, a local "Foot fault" toast — and still sends the touch (the server stays the
  judge). If the server **accepts** (the client was wrong), the normal reconcile adopts the served path.
- **Rows:** pure decision table (behind / on / inside the line, never-grounded → fault, −3…+3 frames around the take-off at 30 / 60 / 144);
  ActionController row: inside → no serve prediction, drop drawn; behind → unchanged. Studio (A): the R-122 row again at lag 0.1 → correction
  ≤ 0.5 stud.
- **When:** after R-166. Low priority (only on an illegal serve).

### R-077 — minor (R-075 @ 5eb4d71, Coder B) — the visible-state read is late on hurried (tap-jump) hitters, and the readers don't use the window yet
- **Status:** OPEN — **Coder B, with T-100** (read quality is T-100's job; no churn before the T-099 part 1 baseline). Item 3 goes with
  T-104 part 1.
- **What I measured (9:05 AM, a lune probe on 5eb4d71, not committed):** I wrapped `BotBrain.readContact` and, for each read, also ran the old
  oracle `planAttack(o, …, running = false)` on the same bot at the same moment: the contact that bot would really plan. 4 seeds
  (8500–8503) × 40 rallies, 6v6, 60 fps. Read tc − planned tc:
  - **Difficulty 1:** n 281, median +1/60, mean +0.036 s, p90 +0.15 s; 84 % inside the d = 1 window (± 1/30).
    - Planned charge 0.5 (87 %): median 0, mean +0.020. `Bot.ReadCharge = 0.5` is well calibrated for these.
    - **Planned charge 0 (12.5 %): median +0.150 s, mean +0.148, max +0.32.** The bot is far from the ball and must tap-jump (no charge
      time). The read assumes a 0.25 s charge, so it only finds a contact later, and its ± 1/30 window misses the real one.
  - **Difficulty 0:** n 212, 86 % inside ± 1/30 (the d = 0 window is ± 0.133, so most are covered); charge-0 mean +0.092.
  - Caveat: the probe compares every grounded candidate, not only the chosen hitter. Treat it as the read's error model, not a hit rate.
- **1. A read-error table (the column B said is missing).** In `match_record` / MatchSim, for each attack the defence read, log read tc − real
  contact tc and the distance from the read contact to the real one, split by the hitter's real charge (0 / 0.5 / 1) and running / standing.
  Report the median, p90 and the share inside ± spread. This becomes T-100's read-quality metric.
- **2. A tap-jump read from a visible cue.** A hurried hitter is visible: it is far from the set's path. In `readContact`, also try a
  charge-0 jump (`Bot.ReadTapCharge = 0`, Config) at each step, and keep the earliest feasible read over {ReadCharge, tap}. When both are
  feasible within `Bot.ReadSpreadFloor` of each other, use ReadCharge. Only visible state (position, speed) goes in, so the invariance row
  must still pass unchanged. Target: the charge-0 bucket's median within ± 1/30, and the charge-0.5 bucket unchanged.
- **3. Running hitters (T-104 part 1).** `readContact` assumes a standing jump. When bots run in, model a running take-off from the visible
  approach (sprinting toward the set's path → the running apex). Noted in T-104 part 1.
- **4. The readers don't integrate over the window yet (A-059 item 3, second half).** `readSpots` passes `contactAt = pa.tc` and only the
  centre contact. Give `BotTeam.visible` the window's contacts (`pa.window` already has them) and average the lane odds over them, with
  uniform weights. At d = 1 this changes little (3 contacts); at d = 0 the 9 contacts spread the readers, as a weaker read should.
  Row: the same set at d = 0 vs d = 1 → the d = 0 lane odds have higher entropy.
- **Fine as is:** the invariance row (5 variants × 2 difficulties × before / at take-off, plus the shifted-planner guard that fails on the old
  code, plus the non-vacuous check); `readSpread`; the `blockWindow` span (k = floor(0.133 / (1/30) + 1e-6) = 4 at d = 0, 1 at d = 1);
  the predicted speed from the assumed jump's air time; humans and bots read the same way; the `phaseboth` removal.
  Cleanup some time: the 0.6 / +4 / 0.02 literals copy `planAttack`'s court bounds; move both copies to shared named locals together.

### R-073 — major (Q-023, found by Coder A in the A-056 lag row; classes A time base / G latency) — at 0.1 s lag a human can't block a bot spike from deep: the entry falls in a window neither side checks
- **Status:** **Fix 4 Studio rows ✅ 1:12 PM PST Nov 28** (A, 2e3c704): lag 0.2 25 / 25 blocked **at the entry** (was 5 / 17, and those were deeper on the path), lag 0.1 10 / 10, lag 0 2 / 2, late-jump control 0 / 3. The rewind of 0.228–0.247 s sits just under MaxRewind, matching A-064's budget. These rows stand once R-079's facing re-check confirms the human faced the net (STATUS says facing +X; A claimed R-079 at 1:08). The `no_ball` race → R-080. - **Status:** **FIXED in code 10:02 AM PST Nov 28** (B, f414190):
  - the continuous resolve walks each blocker up to its own coverage (bot: newest sample; human: newest fresh report, held while a stamped block is unconfirmed), capped at the net-range exit / net event / contact + MaxRewind;
  - the earliest entry wins only once it is definitive; a late hit is applied at the entry and broadcast as a late server-resolved Block;
  - stamped airborne / blockHeld flags (true only if the server agrees within ±MaxRewind);
  - human hitters too; no double block (`blockSuperseded` for bots);
  - 14 rows, incl. the Q-023 case and lag 0.1.
  - **The 3 deviations are accepted:** no spike payload on late blocks (R-072's catch-up path), a bot's coverage = the newest sample, MatchSim unchanged.
  - **Studio ✅ 10:35 AM** (A, 0eb23f4): lag 0 10 / 10, lag 0.1 10 / 10 (was 0 / 2), Bots6 0 rejections. Lag 0.2: 5 / 17. Reports arrive 0.217 s old, over `RootReportFresh` 0.2 → Q-027 → **A-064: fix 4 (B, small, after T-095 + R-077): Fresh = MaxRewind; never resolve an uncovered entry on the stale server root.** → **Fix 4 DONE 12:17 PM Nov 28** (B, 6c822cc): Fresh is derived from MaxRewind; `BlockResolve.coverage` → (final, tested), so the span a stream never reached is passed over untested (no false wipes); fallback players keep the server sample. Lag-0.2 rows a–d plus a mutation row. B notes that lag-0.2 deep blocks may now often succeed (the reports are used up to 0.25 s). **A: re-run the lag 0.2 row once (light).** CLOSED otherwise.
- **Evidence (Studio, f9a9405):**
  - The bot's spike reaches the human's box at contact + 0.085–0.09 s.
  - T-089's server resolve covers [contact, server receipt] = contact + 0.06–0.08 s.
  - At lag 0.1 the client gets the path at contact + 0.18–0.22 s, and the client blocks only against the drawn ball.
  - So an entry in (server receipt, client receipt] is checked by nobody. At lag 0.1 that gap is ~0.12 s and covers almost every
    human block of a deep bot spike. At lag 0 it is ~0.03 s.
- **Fix (A-058: Coder A's proposal, the server option):**
  1. **Continuous server resolve.** While a Spike / Feint path is live and unresolved, every Heartbeat run BlockResolve over
     [last resolved end, the newest time each opposing blocker's stamped history covers]:
     - for a human, its newest accepted RootReport clientTime;
     - for a bot, now.
     Stop at the path's first exit from the net range, a net event, or `MaxRewind` after contact. A block found late is applied at its
     entry time, exactly like T-089's (BlockReveal on clients). A later client request for the same entry → `already_blocked`
     (`lateRequestBlocked`), as today.
  2. **The block flag must be on the same clock as the root.** Today the human's `blockHeld` / airborne flags are the server's (they arrive
     ~L late), so at lag 0.1 the stamped root can be in the path while the server's flag still says "not blocking". So **R-068 item 4
     moves here**: `airborne` and `blockHeld` ride in each RootReport under its clientTime, accepted only if they agree with the server's
     own flags within ±(d + ε) (d = the per-player delay estimate; until R-068 lands, a fixed `Net.MaxRewind`).
  3. Generalise it: the same continuous resolve for **human hitters' paths** against bot and human blockers, not just bot spikes.
- **Tests (pure BlockResolve / HistoryStamp rows):**
  - a 0.10 s entry with a 0.065 s bot receipt and reports 0.02 s behind → blocked by the server, on the right frame;
  - an entry after the net-range exit → not blocked;
  - a client request arriving later for the same entry → no double block;
  - `blockHeld` in the report but the server flag false within the tolerance → block counts; a flag forged beyond the tolerance →
    refused;
  - a human hitter's path into a bot block resolved the same way.
- **Pass (Coder A):** the A-056 lag 0.1 row re-run (target: post-commit running blocks on the path are blocked at lag 0.1 the same as at
  lag 0), and a lag 0.2 spot check.

### R-072 — minor, measure first (human 8:00 PM PST, watching Coder A's Studio run: "why do the ball movements seem delayed"; class C prediction / G latency) — on a spectating client the ball reacts to other actors' touches late and then jumps
- **Status:** **Follow-up DONE 12:05 PM PST Nov 28** (A, 86809d7: `BallTimebase`). After a remote touch the ball is drawn behind real time (≤ lateness, ≤ MaxRewind), so it turns at the toucher's hands. The delay is 0 whenever the ball could be in the local player's reach, so hit tests are unchanged (0 frames off the real path in reach). Turn distance from the contact p50 4.4 → 1.5 studs (lag 0) and 10.1 → 3.4 (lag 0.1); per-frame jumps roughly halved. Mutation-checked rows. **CLOSED.** Human feel check in HUMAN.md (Bots6 spectate).
  - before: the path was adopted 0.099 s after the contact (lag 0), and the ball teleported 12 studs median (max 18), 21 at lag 0.1;
  - after: 0 snaps, a catch-up from the drawn position onto the new path within `Ball.ReconcileTime` (no new number); the ball stays on the real clock, so local hit tests are unchanged.
  - Good call not to draw on a delayed clock before R-073. **Follow-up (after R-073):** drawing the ball near a remote toucher one replication interval behind removes the remaining ~0.1 s "ball passes the hands". It changes what local hit tests see, so it becomes its own task once R-073's continuous server resolve exists. Human feel check in HUMAN.md.
- **Likely causes (from the code):**
  1. **The planned delay:** bot touches are delivered after `Bot.VirtualLatency` (0.06 s), plus the replication delay to the client.
  2. **No blend on other actors' touches:** `BallRenderer` keeps drawing the old path past the contact, then **switches at once**
     ("Other players' touches are drawn as before (switch at once, no blend)"). It's only blended for our own predicted touches. So
     the ball visibly carries on, then jumps onto the new path.
  3. **Mixed time bases:** the ball is drawn on the synced game clock ("now"), but bot bodies are drawn where they were (replicated
     anchored roots at ~30 Hz, not interpolated: T-091). Other humans are drawn later still. The ball reaches a bot's drawn hands
     before the body does.
  4. **During A's lag tests** (`IncomingReplicationLag` 0.1), everything above is 0.1 s worse. Laptop load (Studio + two coders +
     local sims) adds frame hitches.
- **Measure (Studio, Bots6 spectate, lag 0 and 0.1, 20 bot touches each):**
  - the time from the bot's **drawn** hand contact to the **drawn** ball's direction change;
  - the size of the jump when the new path is adopted (studs);
  - client fps.
- **Fix (if the lag-0 delay is > ~2 frames or the jump is > ~1 stud):**
  - blend other actors' touches the same way as our own (from the drawn position onto the new path over `Ball.ReconcileTime`; no new
    number);
  - put bots on the same time base as the ball (T-091's interpolation, rendered about one replication interval behind, the same offset
    applied to the ball near a remote toucher), or at least start the blend from the contact point.
  - Before / after numbers in STATUS, plus a capture.
- **Note for the human:** stepping on the ball from a lagged client view is normal netcode; the aim is that it never *looks* late
  at lag 0.

### R-069 — major (independent game-AI review 3:45 PM, verified in the code; classes D / F) — the bot planner and the bot body use different movement models, there is no reflex press, and commitDefence drops cells
- **8:15 AM addendum (A-062):** the reflex layer also covers a **visibly missed owner touch**. When the owner's touch hasn't happened by the owner's contact + 2 × VirtualLatency + 1 frame, the backup (or nearest cover) may start a **dive** toward where the ball will be (the R-063 dive search), not a stand-still press. Row: `ownersMiss` → backups save some balls (today 0 / 42).
- **10:14 PM addendum (A-061):** this item now owns R-070's "Block-sent reachable misses −80 %" done-when (seeds 8500–8519: 39 Block-sent reachable misses after R-070 → ≤ 8). The ball passes inside the box, but the exact-point plan / no reflex gives zero bids.
- **Status:** OPEN — **step 1 ACCEPTED IN CODE 2:20 AM PST Nov 29** (B, e288e75, d741bdb0: one `BotBrain.motion`, late stance entry; A-083 for the reaction). Next: fix 1 box-aware intercept **with R-094 inside it**, then R-093, `Bot.BodyReaction`, the rest. Was: OPEN — **Coder B, together with R-063** (same files; one movement model is R-063's foundation).
- **Problems:**
  1. **Planner ≠ body.**
     - The body walks whenever the needed speed is ≤ 0.9 × WalkSpeed, and it aims to arrive just in time (goalAt = t − 0.1) (BotService.luau:1033–1040; copied in MatchSim.luau:1908–1912).
     - The stance cap then starts at t − 0.45.
     - So a plan the planner calls feasible arrives late.
     - `arrival` / `reachW` also add `reactionOf(w)` to every feasibility test (BotBrain.luau:456–470). Check whether the body really waits that long. If it doesn't, the planner refuses balls the body could reach (≈ 2.9 studs at sprint).
  2. **No reflex.** `detect` fires only a planned press. When `BotTeam.call` returns nil, nobody presses, even when the ball flies through a bot's receive box. That is the human's "they don't even try".
  3. **commitDefence** (BotBrain.luau:1775): `if owner and not chosen[owner.id]` drops a cell whose nearest bot is already used, instead of offering it to the next bot. That is a nearest-bot partition, i.e. "stays in its zone".
  4. **On spike arrival everyone leaves:** all bots except the owner and the backup are sent to transition spots (BotBrain ~1392), so committed cover is dropped before the dig.
  5. **The re-bid hysteresis is dead:** `prevOwner` is never passed on this path (BotBrain ~1580 → BotTeam 168–174).
- **Fix:**
  1. **One pure movement model** (`BotBrain.motion`), used both for feasibility and for stepping: reaction, walk / sprint choice, stance cap, and arrive early then adjust (goalAt = t − max(0.1, stance lead)).
     - Row: a plan judged feasible is executed on time (arrival error ≤ 1 frame) across a table of distances and times.
  2. **Reflex press / dive:** every frame, a bot whose box the ball will enter within its press window presses (or dives), if no teammate has a posted claim on that ball. The board gates it, so it can't steal a teammate's ball.
     - Rows: an uncalled ball through a box → pressed; a claimed one → not pressed.
  3. **commitDefence:** match cells to bots by arrival (the same min-max matcher as part 9b), and leave unreachable cells unfilled.
  4. **Keep committed cover through the dig;** move to transition only after the dig touch.
  5. **Pass `prevOwner`;** a row shows the hysteresis is live.
- **Metrics:** T-094 misses by reason, before / after (expect `late_start` and `not_assigned` to fall). Dig %, 60 matches per arm.

### R-068 — major (independent netcode review 3:45 PM, verified in the code; classes I untrusted input / A time base) — with R-064 in, touch claims and the report stream are looser than they need to be
- **DEFERRED 2:25 PM PST Nov 28 (human: prototype, no anti-exploit; ROADMAP "PROTOTYPE SCOPE").** Don't work on it. If part of it fixes a *functional* bug (a legit player's touch wrongly judged), raise that part on its own.
- **Status:** OPEN — **Coder B, after T-098** (before R-063). Studio rows by Coder A.
- **Problems:**
  1. **Touch claims bypass the stream.** `resolveRoot` (TouchService.luau:444–455) accepts a claimed root within 14 studs of the server trail and replaces the sample with it. `airborneByHeight(claimed)` then makes it airborne.
     - A grounded cheater can claim a root ~13 studs up and get a Spike / Block judged at apex height, or ~14 studs of extra receive reach.
  2. **Plausibility is loose.**
     - The 0.5 slack is added per report (HistoryStamp.luau:159–160). At 75 / s that is +37 studs/s on top of the speed caps.
     - There is no gravity model, so a reported root can hover.
     - After a fallback, the next report re-anchors anywhere within 14 studs, with no plausibility check.
  3. **Honest jumpers can fail.**
     - Nearest-point matching against a trail that is 0.23 s stale (0.32 s under Bots6 load) has to cover the motion over the delay.
     - The take-off is ~76 studs/s, so the offset reaches ~13.5–16 studs. Six fails → fallback, right at take-off.
     - One-way delay > 0.25 s → every report is dropped as too old.
  4. **Mixed time bases in one sample:** the reported root is at client time t, but the airborne / blockHeld flags are the server's at t (they describe ~t − L). At lag 0.1, the first ~0.1 s of a block jump has the root rising while blockActive is false.
  5. **The teleport reset races in-flight reports:** pre-teleport reports pass trust against the old trail and re-anchor at the old spot.
  6. **Fixed 1 s rate window:** a 2× burst fits across the window edge.
- **Fix:**
  1. When `RootAt(t)` exists, a touch's claimed root must be within `Net.ClaimToReportDistance` (≈ 2 studs, TUNE) of it. Otherwise the claim is rejected (`root_mismatch`). The 14-stud trail check stays only as the fallback when there is no fresh report.
  2. **Plausibility:**
     - slack scales with dt (or a leaky drift budget);
     - height above the ground only while the server has seen the player airborne in the window, vertical acceleration within the jump model;
     - re-anchor only within ~3 studs of the newest server sample.
  3. **A per-player delay estimate** d (EWMA of the best-matching lag):
     - check each report against the server sample at clientTime + d (provisional accept, strikes afterwards), tolerance ≈ v_max × jitter + 1–2 studs;
     - cap a player's rewind at d + margin, not a flat 0.25 s (anti fake-lag);
     - log players whose d > MaxRewind instead of dropping them silently.
  4. **(moved to R-073 step 2, 8:25 PM)** **Flags in the report:** `airborne` and `blockHeld` in every RootReport under its clientTime. They are accepted only if the server's flags agree within ±(d + ε). This also replaces the edge reports, which an unreliable channel can lose (R-067).
  5. **Teleport epoch:** the server bumps a per-player epoch attribute on every server move; the client echoes it; reports with an old epoch are dropped.
  6. **Token-bucket** rate limit.
  7. **Held vs extrapolated past the newest report:** extrapolate ≤ 0.1 s within the jump model, or document "favour the hitter", with a row either way.
- **Tests:** the grounded-claims-apex row (rejected); a forged hover row; a drift-walk row (cut well inside 14 studs); honest full-jump rows at d = 0.23 / 0.32 / 0.4 → no fallback; the flag-mismatch row; the epoch row; the token-bucket burst row.
- **Studio (Coder A):**
  - lag 0 / 0.1 / 0.3 → no `fell back` lines in honest play;
  - Stillpoint `holdRoots` with a jumping human: no snap back (it anchors the stale server copy today, TechniqueService ~143–155; if it snaps, anchor at `RootAt(now)` and Reset on release).

### R-063 — major (human 1:30 PM PST: "the bot waits too long to receive or dive… even a human could dive to those spots and the bots don't even try"; verified in the code by the Architect) — the receive / dive planner ignores the hitbox's reach and the stance slowdown, and tries only one dive
- **8:55 AM Nov 28 addendum (A's R-074 Studio run):** **67 % of sets (43 / 64) were 13–24 studs off the setter target.** Most passes are out of system, with nothing between 2.2 and 13.5. That looks systematic, not noise. While rewriting the receive planner, find why: the receive aim, the setter target definition, or the box geometry. Add the metrics: pass distance from `BotTeam.setterTarget` (median, % ≤ 8 studs) before / after, in sim and Studio. Target: most passes in system (≤ 8 studs) on a normal serve.
- **10:14 PM addendum (A-061):** this item now owns R-070's "Block-sent reachable misses −80 %" done-when (seeds 8500–8519: 39 Block-sent reachable misses after R-070 → ≤ 8). The ball passes inside the box, but the exact-point plan / no reflex gives zero bids.
- **Status:** OPEN — **fix 1 ACCEPTED IN CODE 4:20 AM PST Nov 29** (B, 6ff86ff; `receiveRoot` slab maths checked by hand, `backupMeets` landing clip, `Bot.ReceiveIntercept 1` default hash **82a4e09a**, 0 = d741bdb0 bit-identical; BotIntercept 11/11 re-run here): pass quality 0.661 → 0.882, dig 30.2 → 36.3 %, but side-out 61.1 → 49.2 % → **A-085** (keep it on; diagnose the first-ball kill drop after R-093 + R-097). Step 1's owed Studio row ACCEPTED (A, 822ee40: stance 0.04–0.32 s before contact, median 0.234, 0 rejections). Fix 1's Studio look ACCEPTED 5:15 AM (A, 12e3ec5: 22 / 22 passes reach the setter, 0 rejections; but 15 / 22 taken on the high back half → **R-101**). R-093 CLOSED, R-097 in code (5:15 AM); next in lane B: A-085 (claimed 05:03). Earlier: **step 1 ACCEPTED IN CODE 2:20 AM PST Nov 29** (B, e288e75, d741bdb0: one `BotBrain.motion`, late stance entry; A-083 for the reaction). Next: fix 1 box-aware intercept **with R-094 inside it**, then R-093, `Bot.BodyReaction`, the rest. Was: OPEN — **Coder B, right after T-094** (T-094 measures the before; this fixes it; T-094 measures the after). The Studio check
  goes in Coder A's batched session after.
- **What the code does (BotBrain @ 5218740):**
  1. **It plans to put its root on the ball, not to get the ball into its box.**
     - Ball calling picks one contact: the ball's descent through `STANDING_Y + 0.2` (`descendingAt`, l. ~1181). The bot must stand
       **exactly there** by `tR − 0.1` (`arrival` ≤ `tR − 0.1 − now`; `receiveTask` goal = `pR`).
     - The receive box is 9.2 studs wide and 6 long (Config.Receive.BoxSize), so the bot throws away up to ~4.6 studs of sideways reach and
       ~3 of forward / back reach. At sprint speed 4.6 studs = 0.19 s, and an unblocked spike flies ~0.29 s.
     - It also ignores every *earlier* moment on the ball's path when the ball is already inside the box (higher up, sooner).
  2. **The stance slows it down, and the plan doesn't know.**
     - `stanceFrom = t − 0.45` (STANCE_LEAD). From then BotService / MatchSim cap the speed at `WalkSpeed × BumpStanceSpeedMultiplier` =
       9.6 studs/s.
     - `arrival` assumes sprint (24.4) all the way. A bot still running when the stance starts loses up to ~5 studs and arrives late,
       which looks like "waits too long".
  3. **The dive is only a fallback, with one timing.**
     - `diveTask` is tried **only when the receive is infeasible**.
     - It uses a single point (the ball at height 1.6 on descent) and a single timing (box contact at 70 % of the lunge). It needs
       `reachW` to the exact start point, plus `Bot.DivePenalty`.
     - Any other dive time / angle where the lunge's box would meet the ball is never considered. That's the "a human could dive there".
- **Fix (pure BotBrain / BotTeam, shared by MatchSim and BotService):**
  1. **Box-aware intercept, pure `BotBrain.receiveIntercept(traj, b, now, untilT) → { t, root, cost }?`:**
     - Sample the ball's path through the receive box's height band (every frame step from the first in-box height to the floor).
     - For each sample, the nearest root position that puts the ball inside the receive box, with the box oriented by the facing the bot
       will have. Use TouchMath.receiveBox / the sweep the server uses, tolerance 0.
     - Return the **earliest** sample the bot can make, with its cost. The bid uses this cost and deadline.
  2. **Arrival with the stance:**
     - `arrival` / `reach` model the run as sprint, then stance speed for the last stretch.
     - Or: start the stance only when the remaining distance ≤ stance speed × the time left, so the bot sprints in and drops into the
       stance at the last moment it can still make the box. Pick one and say which in STATUS.
     - The press stays inside `Receive.BufferTime`, so an early press still counts. This is the human's "pre-receive while running".
  3. **The dive as a real option:**
     - Pure `BotBrain.diveOptions(traj, b, now, untilT)`: dive start times over the lunge's whole hit window (e.g. contact at 30–100 % of
       Dive.Duration, every frame), with directions toward the ball's path.
     - The lunge's box must meet the ball (TouchMath.diveBox + DiveMath.predictedRoot), not one fixed point.
     - Bid the cheapest feasible receive **and** the cheapest feasible dive. Calling picks with the existing costs, DivePenalty included.
     - **Every direction (human 1:40 PM PST: "a dive can happen in all directions: left, right, forward, back and diagonal, from the keys
       pressed").**
       - The game already allows this for players: MoveDirection is camera-relative WASD, so all 8 key directions point anywhere in the
         world, and the body turns into the dive (CharacterController l. ~372–380).
       - `diveOptions` must search the full circle of directions, not only "toward the ball from where I stand": at least 16, plus the
         exact bearing to the ball's path. That includes diving sideways along the net and backward toward the baseline.
       - The bot's dive uses the same lunge (DiveMath) and box (TouchMath.diveBox along the dive direction) as a player's. No extra reach.
  4. Keep `REACTION` and the difficulty knob exactly as they are. This is about using the reach, not about reacting faster.
- **Tests (pure):**
  - A ball passing 4 studs to the side of a standing bot → receive planned with almost no move.
  - A ball reachable only by the box's front edge → planned. Unreachable even with the box → not.
  - The stance row: a bot at sprint that would arrive at the stance cap too late → the new plan starts the stance later and makes it
    (or calls it infeasible), and **never plans a receive it can't make**.
  - The dive table: a ball the 70 % dive misses but a 40 % or 100 % dive meets → dive planned. A ball outside every dive → none.
  - Direction rows: a bot facing the net, with the ball reachable only by a dive straight left / right / back / each diagonal → that dive is
    planned, and its dive direction is within one search step of the best bearing.
  - Same-seed MatchSim replays stay deterministic.
- **Metrics (20 matches, T-094's table, before / after):**
  - missed-reachable by reason;
  - dig %, receive % on serves;
  - dives attempted / dug;
  - kills.
  - Expected: missed-reachable near 0, digs and dives up.

### R-023 — minor — R-020 — PoseMath.shuffleFeetStep (yaw turn) + Stance hold soles + R-020 captures
- **Status:** OPEN (after R-021, before R-013)
- **Problem 1 — planted foot pivots about the hold foot, not the body:** `shuffleFeetStep` turns a planted foot with
  `turned = R(yawDelta) · prev.pos`, but `pos` is relative to **where the hold puts that foot**, which sits ~width/2 to the side of the root.
  A world point must turn about the root: the hold-foot offset `h` turns too. Missing term per frame = `R(δ)·h − h` ≈ δ·|h| forward/back.
  In shift lock the body follows the camera, so turning while shuffling is normal: 180°/s mouse turn × a 0.125 s stance (0.3 × 4 / 9.6) ×
  |h| ≈ 0.6 → **≈ 0.24 stud of slide** (spec ≤ 0.15). Straight-line runs (your playtest) don't show it.
- **Fix 1:** give `shuffleFeetStep` the hold's foot positions in the ground frame (`holdFeet: { Left: Vector2, Right: Vector2 }`, X fwd /
  Y right: hip joint offset ±HIP_HALF_WIDTH + `legVector` of the hold, mapped `(−v.Z, v.X)`), and for a planted foot use
  `pos' = R(δ)·(h + prev.pos) − h − (moveFwd, moveRight)`. BodyAnimator computes `holdFeet` once per frame from the hold it already has.
- **Test 1 (pure):** h = (0, −0.5) (left), prev.pos = (0, 0) planted, δ = 0.39 rad, no move → pos' = **(0.1901, 0.0375)** ±1e-3.
  Sweep: Ready hold, 9.6 studs/s forward while turning left at 180°/s for one stance phase at 60 fps → the planted foot's world X/Z
  (root position + yaw-rotated (h + pos)) constant within **0.01**.
- **Problem 2 — Stance hold soles uneven (your R-020 note, pre-existing):** standing in Stance the right sole is **−0.081** (in the floor), the
  left **+0.033**; the shuffle keeps each leg's hold height, so it shows while moving too. Idle is 0.00 / 0.00. The staggered stance
  (LeftHip 62 / Knee −48 vs RightHip 50 / Knee −42) is intended — the heights aren't.
- **Fix 2:** keep the stagger and the trunk/root, and refit the **knee** (then hip pitch if needed) of each grounded hold — Idle, Stance, Ready,
  BlockReady, SetReady — so every sole rests at **0.00 ± 0.03** (you can seed it with `legIK` to the ankle height of the Idle pose; write the
  resulting numbers into the hold table, not a runtime solve). Re-check those holds' T-046 rows (§10 knee / hip / squat depth) stay within ±8°.
- **Test 2:** a PoseMetrics/PoseMath test: for each grounded hold, both soles (default R15 rig, foot centre − half height) within ±0.03 of the floor.
- **Pass (Studio, when Rojo is connected again):** (a) Stance and Ready, moving forward then strafing while turning with the mouse ~180°/s:
  worst planted slide ≤ 0.15; (b) still in each grounded hold: soles 0.00 ± 0.03; (c) **the R-020 captures still owed:** side + front,
  mid-cycle, Stance and Ready, moving, hitbox visuals off (park the character with a server-side CFrame instead of driving it off the map).

### R-058 — minor (spot-check #17 TouchService, class I untrusted input; Tier-3 anti-cheat, not urgent) — TouchRequest has no budget: rejected requests are free, so a modified client can sweep `clientTime` across the whole rewind window
- **DEFERRED 2:25 PM PST Nov 28 (human: prototype, no anti-exploit; ROADMAP "PROTOTYPE SCOPE").** Don't work on it. If part of it fixes a *functional* bug (a legit player's touch wrongly judged), raise that part on its own.
- **Status:** OPEN — **Coder B, after R-053 / R-054 step 1** (pure helper + one counter in TouchService; no client change).
- **Problem (`src/server/Services/TouchService.luau` `onTouchRequest` ~877, `Init` ~1018):** every other remote has a rate limit
  (TechniqueRequest / StillpointPick / PracticeDummies, `REQUEST_INTERVAL`), TouchRequest has none, and a rejection costs nothing (no stamina,
  no cooldown). `rewindTime` accepts any `clientTime` in `[now − Net.MaxRewind, now]` = 0.25 s. A client that fires, every frame, 10 Receive /
  Block requests with `clientTime` spread over that window gets each one judged against a different history sample, and "the first valid
  request wins" (R-004) — in effect the hitbox gets a 0.25 s time tolerance a real client never has. It is also free server CPU (history
  lookup + body sweeps per request). A normal client sends ≤ 1 request per box entry (ActionController), and bots the same once R-053 lands.
- **Fix:**
  1. Pure `TouchMath.touchBudgetReason(count: number, max: number): string?` → `"rate_limited"` when `count >= max`, else nil.
  2. TouchService keeps `requestCount[actor]` keyed to the live trajectory (reset when `BallService:GetLiveTrajectory()` changes; cleared on
     PlayerRemoving / BotRemoving). Count every request that **parses** (rejected ones included) before any other check except `frozen`.
     Over budget → `reject(player, request, "rate_limited")`, but send `TouchRejected` only for the **first** over-budget request per
     trajectory (no reply spam).
  3. `Config.Net.MaxTouchRequestsPerTrajectory` — measure first: the max requests per actor per trajectory in the 20-match MatchSim report
     and in one Studio rally session (real input: stance + block + spike on the same ball). Set it to `max(4, measured + 2)` and write both
     numbers in STATUS. Not in TuneList (Net.* limits are excluded, as R-051).
- **Tests:** helper table (0 / max−1 / max / max+5); a TouchService-level row via the debug bridge: 20 Receive requests on one trajectory with
  `clientTime` stepped across the window → at most `max` judged, the rest `rate_limited`, exactly one TouchRejected for the excess; a new
  trajectory resets the count. MatchSim invariant: `rate_limited` = 0 at difficulty 1 and 0 (bots never hit it).
- **Spot-check #17 notes (no other gap):** class A — every judgement uses the rewound `t`; `tNow` / `now()` appear only in log lines
  (`rewind %.3f s`) and in `tossRoot`'s legacy no-clientTime branch. Class L — same-frame requests from two Actors: R-004 issuedAt + the
  stale rule give exactly one winner, the loser gets `stale` via TouchRejected; bots enter through `HandleRequest` = the same path. Class D —
  history is cleared for leaving players and removed bots. Nit only: `CheckSpikeContact` (Stillpoint activation) checks `isFrozen()` but
  not `insideFreeze(clientTime)` like `onTouchRequest`; a press timed inside a just-ended freeze is still refused (as `stale`, the new
  trajectory starts at the freeze instant), so only the reason string differs — align it when you are in the file.

### R-038 — major (feel of the ability online; from the T-067 review) — the Stillpoint freeze starts one network trip late, so the ball and the hitter keep moving, then snap back
- **Progress (6:10 AM PST Dec 1, scheduled run): the Pass's Play Solo half PASSED (A d3aa917, lag 0.1) and the refused-press fix is verified
  in code** (CI green). Accepted presses: drawn ball 0.000 in the freeze, root 0.000 from `hitterRoot`, gray +0.016–0.018 s, server
  `contactPos` = the drawn ball. Fix: `GameClock.cancelPrediction` counts before `Changed(false)`; the hold stores the count at `startHold`;
  `FreezePredict.cancelledSince` sets `holdEndSeen` before `awaitsEnd` → a refused press releases on the first unfrozen frame (rows at
  30 / 60 / 144 × RTT 0.1 / 0.2 / 0.25 + mutation). Checked: a cancel only counts while `mirror.predicted` is set (`FreezeMirror.cancel`),
  and a server freeze clears `predicted` (`FreezeMirror.apply`), so a remote freeze that took over our prediction never counts. Note, no R:
  a hold still waiting for a **remote** freeze's end path, inside which our own new press is predicted and refused, now releases early (the
  slice-5 drop jump) — needs a press within one RTT of someone else's unfreeze plus a refusal; accepted. **Pick catch-up flag:** not added
  (drawn forward on every frame; A-112 note 1's condition isn't met) — agreed. **Hitch edge — decision: no new blend.**
  `FreezePredict.retarget` already blends the hold from the drawn point to `contactPos` over `Ball.ReconcileTime` (0.1 s, `holdSample`), so a
  1.84-stud jump "in one frame" means that frame was ≥ 0.1 s long. But the stall is ours, not Studio's: the freeze map's **worst slice was
  102.8 ms** (StillpointController:303–325 `worst`) against `MapCellsPerFrame` 900 ≈ 10 ms by design. **Next Studio batch (A, ~2 min):**
  print `ms / frames / worst` for 10 freezes; if `worst` > 33 ms in ≥ 2 of 10, I open an R to make the slice budget time-based (an
  `os.clock` budget per frame — a real-time UI timer, class E ok). **Left:** A-112's dig row and the 2-client look (human /
  Clients-and-Servers).
- **Progress (4:06 PM PST Nov 30, scheduled run):** **slice 5 (b08f1f5) verified in code**, CI green on b08f1f5 (checks + 3 slow shards). `freezeDrop` is set only on TechniqueService's timeout / "left" drop (7th `SetTrajectory` arg → state → payload; every other state constructor leaves it nil); client `isFreezeDrop` is `== true` only. `awaitsEnd` OR `holdShown`: after the unfreeze the hold waits for the first path with t0 ≥ holdAt − 1e-3 (pick, drop or our own Predict), capped at PredictionTimeout real seconds (GameClock.realNow, class E ok, fps-independent, class F ok). Checked the epsilon: the client's frozen reading is `start − total` from the `%.6f` attribute and the server's gameT is `f.start − total` (FreezeClock.shift), so they agree to ~1e-6; a miss would only fall back to the timeout release, never a snap. Exits (D): startHold resets endSeen / unfrozeAt; no end path (no live touch at endFreeze) → timeout release; refused own pick → R-035 restore. Rows cover 30 / 60 / 144 × drawDelay × 4 arrival orders, malformed flag, two in-code mutations (4 and 3 red). **A's two notes are accepted as built:** (1) the pick has no requestTime and switches in under the hold, released by the `releaseRef` blend from contactPos — no snap, so the one-line pick catch-up flag is **not** wanted now; add it only if the Studio Pass shows the pick drawn forward-then-back. (2) Keeping `RemoteDrawNear` on the freeze drop (the hitter's own client blends from contactPos instead of drawing behind) is right: "touchable ball = real clock" wins over A-112 §2's uncapped wording, which is amended accordingly. **ActionController note for the Pass:** touches are swept against the held ball during the wait (≤ one way); the pick's blocks are server-resolved at acceptance (T-089 `resolveBlock`), so only a dig within ~(one way + ReconcileTime) × pick speed of contactPos could mis-time — add one row to the R-038 Pass: a defender 3–5 studs from contactPos digging a pick at lag 0.1 (accepted / rejected + the entry-time offset). Left: the Studio Pass at lag 0.1 + 2 clients (class G / H).
- **Progress (2:10 PM PST Nov 30, scheduled run):** **slice 3 (d5de691) and slice 4 (1ac6d4d) verified in code**, CI green on b6b442c. Slice 3: the server holds the human hitter at the root CheckSpikeContact resolved at t (`TechniqueMath.hitterAnchor`, finite checks, nil → the old hold), `side` from the anchor, `Net.Freeze.hitterRoot`; pure `FreezeBodies` blends other clients' held roots (last drawn → anchor over BodyBlendTime, retarget on a server move, unanchor clears, own root excluded). Slice 4: pure `FreezePredict.holdShown` / `releaseRef`, BallRenderer `updateHold` once per render before the blend, so a client drawing drawDelay behind keeps the hold until its drawn clock reaches the frozen instant (no second pass through the contact); render's no-ball exit clears the hold. Two new minors from slice 3: **R-150** (the held velocity's window reads a report that hasn't arrived: ~0.5× online) and **R-151** (FreezeBodies also glides a parked spectator). **A-112** answers Q-069: the timeout / left drop waits in the hold and is drawn from its start = **slice 5**. Left after that: the Studio Pass at lag 0.1 + the 2-client look (class G / H).
- **Progress (1:20 PM PST Nov 30, scheduled run):** **slice 1 (server, 2da9068) and slice 2 (client, bdbab86) verified in code**, CI green on 337c834. Slice 1: `freezeShift` (d clamped [0, MaxRewind], NaN → 0, untilReal = realNow − d + FreezeTime), contactPos = ball at t, `BallService:Retime` re-issues the path t0 + d before Net.Freeze (no Changed, no requestTime; the endFreeze pick / drop replaces it, so nobody sees it move), FreezeClock `lead` makes [t, gR] `frozen` (raw clientTime, as A-110 §4), class L stale row, Net.Freeze pressT / shift. Bots: `Bot.VirtualLatency` is 0 since T-116, so d ≈ 0 for bots and MatchSim's freeze needs no parity change today. Slice 2: pure `FreezeMirror` (predict / absorb with no Changed / cancel; localNow releases exactly the stall it stood still for, which also retires R-138's one-way stall) and `FreezePredict` (idle / predicted / waiting / confirmed; every phase has a timed exit: PredictionTimeout for predicted + waiting, the until for confirmed; CharacterRemoving; older answers ignored by the clientTime echo), BallRenderer hold + retarget blend, cooldown mirror as an end time (class B). Checked by hand: predicted until = server untilReal (pressReal = real − (now − clientTime)); a rejected prediction flushes the deferred LMB release on Changed(false) with `hitter.wasHitter` false, so a refused Stillpoint goes on as the normal spike (InputWindows `*_predicted` rows). No new finding. **Left (slice 3, claimed by A 13:08):** the server anchors the hitter at the root resolved at t; other clients blend the other characters (fix 3); the Studio Pass at lag 0.1 + the 2-client look (class G / H).
- **Status:** OPEN — **unblocked 12:15 PM PST Nov 30 by A-110 (Q-067): hold the ball, not the clock.** Fix 1 below (step the game clock back) is **replaced** by A-110 §1 (freeze starts at receipt, ends FreezeTime after the press; the live path re-issued shifted by d; contactPos = the ball at t); fixes 2–4 stand as amended there (clients draw contactPos while frozen; the hand-off and exit rows; the class L stale row). Lane A, after T-119.
- **Problem (Coder's own note in T-067 STATUS + `TechniqueService` / `FreezeController` / `GameClock`):** the server freezes at its **receipt** time and
  the client mirrors `NetFreezeClock` when it replicates. So the hitter presses 1, the ball keeps flying for a full round trip (~0.1–0.25 s online), then
  the client's game clock drops back to the server's freeze instant and the ball **snaps back** by latency × ball speed (2–5 studs for a set). The hitter's
  own character, anchored by the client at its later position, is also off from where the server anchored it. 0 in Studio, so the Studio run can't see it.
  Every other touch in the game is judged at the client's time (lag compensation); the freeze should be too.
- **Fix:**
  1. **Server freezes at the press:** `TechniqueRequest.clientTime` (already sent) clamped to `[now − Net.MaxRewind, now]` (like `diveAt`) is the
     freeze start. `GameClock.freeze(start, start + FreezeTime)`: FreezeClock already supports a start in the past (the game clock steps back by
     `now − start`; add a test). The activation checks already run on the rewound sample at that time (CheckSpikeContact); contactPos = the ball at
     `start`. Anchor positions = the history samples at `start` (not the roots now), velocities from the same samples.
  2. **Hitter predicts it:** on Technique1, if the local checks pass (airborne, drawn ball inside the spike sphere × Zone, client cooldown mirror ready,
     not frozen) → `FreezeController:Predict(clientTime)`: gray screen, anchor, the local game clock frozen at clientTime **at once**. On
     `TechniqueResult` accepted → keep it (the server's attribute will carry the same start; snap ≤ 1e-3). On rejected → cancel: ungray, unanchor,
     restore the cached velocities, game clock resumes (ball blends back over `Ball.ReconcileTime`). No answer in `Ball.PredictionTimeout` → cancel too.
  3. **Other clients:** they still learn it a trip late; when their game clock steps back, the drawn ball and other characters **blend** to the
     frozen positions over 0.1 s instead of snapping (reuse `Reconcile.blend`).
  4. Requests from other players with clientTime inside the (now earlier) freeze → `frozen` as today.
- **Tests:** FreezeClock with a start 0.15 s in the past (game time steps back, monotonic afterwards, inverse); `TechniqueMath` clamp of the start;
  a pure `FreezeController` prediction state table (predict → accepted / rejected / timeout → final state); the InputWindows rows from T-067's owed
  list must pass with prediction on.
- **Pass (Studio, lane A):** `IncomingReplicationLag` 0.1 (restore 0): real-input freeze → the drawn ball moves ≤ 0.05 studs between the press frame
  and the end of the freeze (no snap), the hitter's root ≤ 0.05 studs from the server's anchored root; a rejected press (out of range) → gray for
  ≤ RTT then back, no stuck anchor. Console clean.

### R-036 — minor (animation; queue AFTER the animation pause — do not start before the human lifts it) — R-024 follow-up — the body pops up 0.27 studs for one frame at the end of every dive (Dive → Idle hand-off)
- **Status:** OPEN (lane A or B; pure part lane-B compatible) — found by the Coder in the R-024 Studio run @ 87c12b1
- **Evidence (your R-024 STATUS, 5/5 dives):** at the Dive → Idle frame (t ≈ 1.167) the root rises **0.274** in one frame with every joint step 0.0°,
  lowest leg point −0.026 → **+0.248**, then it settles back to 0 over ≈ 0.12 s.
- **Cause (from the code, confirm with the log below):** the dive pose is lifted by a **constant** `diveLift = standingHip × (1 − DiveHipHeightScale)`
  (= 2.0 × 0.4 = 0.8) baked into `pose.Root.offset` while `netPose == "Dive"` (BodyAnimator ~l.515). At `endDive` (CharacterController ~l.357)
  `HipHeight` snaps 1.2 → 2.0, so the Humanoid pushes the root up over several frames (+0.274 on the first) — but the 0.8 lift is still in
  `st.output` and only fades out with the hold blend (~0.12 s). Physics root rise + not-yet-faded lift = the pop. The same mismatch exists at the
  dive START (HipHeight drops 2.0 → 1.2 over several frames while the 0.8 lift is on at once) — that is what R-021's DiveLunge Root Y +0.1 patched.
- **Fix:** make the lift follow the root's *actual* height instead of a constant, and keep it out of the blended pose:
  1. Pure `PoseMath.rootLift(rootY: number, floorY: number, standingHip: number, halfRoot: number, maxLift: number): number`
     = `clamp(floorY + standingHip + halfRoot − rootY, 0, maxLift)` — how far the root sits below its standing height.
     Tests (floor 0, standingHip 2.0, halfRoot 1.0, maxLift 0.8): rootY 2.2 → **0.8** · 2.474 → **0.526** · 2.9 → **0.1** · 3.0 → **0** ·
     5.0 → **0** (airborne) · 1.9 → **0.8** (clamped).
  2. BodyAnimator: remove `diveLift` from the Dive branch's `pose.Root.offset`. After blending (the final output, before `writeJoints`),
     add `Vector3.yAxis × rootLift(root.Position.Y, Court.FLOOR_Y, standing, root.Size.Y / 2, standing × (1 − Anim.DiveHipHeightScale))`
     to the Root joint's offset **for every character every frame** (standing = `CharacterController:GetStandingHipHeight()` locally, `humanoid.HipHeight`
     for remotes as now). Don't store the lift in `st.output` (so nothing blends it). It is 0 whenever the root is at / above standing height,
     so jumps, landings, holds are unchanged.
  3. Re-run tests/DiveSample + the T-066 / R-021 / R-024 offline rows. If the dive-start step foot is now ≥ −0.05 without it, drop R-021's
     DiveLunge Root Y +0.1 patch; otherwise keep it and say so.
- **Log first (one Studio run, Studio idle in Edit only):** per PostSimulation for t 0–0.2 and 1.10–1.35 of a key-input dive: Humanoid.HipHeight,
  root Y, the lift applied, the Root joint Transform Y, lowest leg point. Put before / after in STATUS.
- **Pass:** 5 key-input dives (tools/dive_handoff): lowest leg point within **±0.05** of the floor for t 1.10–1.6 and in the first 0.2 s, the
  lowest point never changes > **0.05 per frame** across the hand-off, and all R-024 pass rows still hold (legs ≥ −0.05, joint steps ≤ 25°,
  hands ≥ −0.05 at 0.8–1.0). Standing rule (2): the dive pose still starts within one frame of the dive input.
