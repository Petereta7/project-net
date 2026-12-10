# Review archive (closed / fixed in code)

> Moved verbatim from REVIEWS.md at 2:45 PM PST Nov 30 (T-123 speed-up). Read-only history: grep it for an ID.

> **R-073 — CLOSED 3:40 AM PST Dec 5 (T-195 audit, B 3029372: continuous resolve f414190 + fix 4 6c822cc, ContinuousResolve.spec; lag-0.2 Studio 25 / 25 at 2e3c704). Original text below, verbatim.**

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

### R-194 — major (found by Coder B in 01f28bd; test infrastructure + bot lane; classes F / determinism) — SetterCall's flag-1 "assign" row fails on Windows since T-155, and the PC's check_all reports it green
- **Status:** **CLOSED** (1:45 AM PST Dec 5): part 2 C c58fed7 (platform in the TestCache key), part 1 B e38cac3 (net-clear guard) + 0cf2205 (per-scale memo, A-182; order-independent in 3 runs), CI green on 00e43a7. Archive at the next scheduled run.
- **Where:** `tests/SetterCall.spec.luau:497` ("one attack from the real set": expected 0, got 1 on Windows, passes on Linux CI; B's bisect: first bad
  = 3eaae2f, T-155 one ball); `tests/TestCache.luau` `TestCache.key` (line ~197): the key is VERSION + test id + dep hashes, with **no platform**.
- **Problem:**
  1. The row's crossing-set scene sits on a boundary. On Windows the spec's own read (`c.w.plan.landPos.X * sideSign > 0` → "not ours")
     and the attack BotBrain assigns from the same scene disagree. Both run on the same platform, so they are **two different comparisons of
     the same landing**, and one of them flips between platforms by a float32 / libm ulp. A row that depends on which side of a ~0 margin a
     drag `exp` lands on is not testing the rule it names.
  2. A check that is red on the machine running it must never come back green from the cache. Today an `ok/<key>` entry vouches for a
     test on any OS, because the key has no platform in it.
- **Fix, part 1 (B, tests; no src change unless step b finds a real double read):**
  a. On Windows, print for the failing scene: `plan.landPos.X`, the net X, `sideSign`, and the value BotBrain's attack gate compares
     (name the function and line in STATUS-B).
  b. If BotBrain decides "ours" from something other than `plan.landPos` (a re-simulated landing, a reach point, a margin), say which in
     STATUS-B. If that is a real double source of the same fact, propose making it one read in QUESTIONS (it is hash-relevant, so no
     silent change).
  c. Make the row's scenes clear of the boundary: assert, inside the row, `math.abs(landPos.X - NET_X) >= 0.25` for every scene the
     crossing branch uses (pick or nudge the scenes until it holds), so a future drag change can't sit on the line again.
  d. Run `lune run tests/run SetterCall` on Windows: it passes. CI passes.
- **Fix, part 2 (C, tests/TestCache + tools):**
  a. Put the platform in the key: `TestCache.key(id, deps, hashOf, hash, platform)` with `platform = process.os .. "/" .. process.arch`
     inserted after VERSION, and bump `VERSION` to `"testcache-3"`, so every old entry misses once.
  b. Rows in `tests/TestCache.spec`: same deps on `windows/x86_64` and `linux/x86_64` give different keys; same platform, same key.
     Mutation: drop the platform from `parts` → the first row fails.
  c. In STATUS-C, say how a Windows-failing test got an `ok/` entry on the PC: a `PNET_TESTCACHE` shared with the VM or WSL, an entry
     from before T-155 that still keyed equal (a dep missing from the closure), or something else. If it is a missing dep, add it to
     the closure, with a row.
- **Accept:** SetterCall passes on Windows and on CI; the TestCache rows plus mutation; STATUS-C names the cause; hash 177f502c unchanged (tests / tools only).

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

### R-157 — ✅ FIXED IN CODE @ cc5a09c (B), CLOSED 7:10 PM PST Nov 30 (scheduled run; CI green on 9bf634e, which contains it; hash 02c4fe16 unchanged) — minor (R-153 @ 9c7d950 review, Coder B; classes D exit paths / visual parity) — a bot whose dive ends after the rally is over stays 0.8 studs sunk until the next rally
- **Problem.** R-153 puts the root at `BotBrain.diveY()` = 2.2 for the whole dive (`BotDriver.lungeRoot`, :448–451). Only a full ground step
  stands it back up (`groundPiece` :440 `Vector3.new(p.X, STAND, p.Z)`). But `BotDriver.stepBody` skips the ground step when
  `BotDriver.atRest(b)` (:593–606), and atRest is true whenever `b.task == nil or b.passive`. **BotService's rally-over clears every
  `b.task` (BotService:1186–1190) but leaves `b.dive` running.** So a bot that dove for the last ball (the common case: it dove and missed,
  the ball landed) finishes its lunge + recovery in the dive branch (:633–637, `b.dive = nil` with `b.pos.Y` still 2.2), and from the next
  frame on atRest is true → the anchored root stays at Y 2.2 with a **standing** pose (BodyAnimator's `diveLift` only applies while diving)
  for the whole `Practice.Interval` until the next rally's tasks move it. Players see the bot's legs 0.8 studs through the floor between
  rallies. The same holds for `passive` (BotDebug) and a base task whose goal equals the dive's end XZ. atRest's own comment says "the
  same result as the full step, cheaper" — that is no longer true. **This is in the 6 PM published build** (5e684e2 contains 9c7d950).
- **Fix (small, lane B):** in the dive branch, when the dive ends, stand the body up at the same instant a player's HipHeight is restored:
  `if not DiveMath.busy(g, dive.at) then b.dive = nil; b.pos = Vector3.new(b.pos.X, STAND, b.pos.Z) end` (after the lungeRoot line).
  Also make `atRest` return false when `math.abs(b.pos.Y - STAND) > 1e-6` and the body isn't airborne / diving, so any future path that
  leaves a non-standing root gets the full step. Don't touch the rally-over loop (a dive in progress keeps playing out, as for a player).
- **Rows:** (1) BotDriver: a bot dives, its task is set to nil mid-lunge (rally over), step past `Dive.Duration + Dive.Recovery` at 30 / 60 /
  144 fps → `b.pos.Y == 3` on the first frame after the dive and stays 3 for 2 s of atRest frames; same with `passive = true`. (2) An
  equivalence row: for a table of body states (standing / just-ended dive / landed air), one `stepBody` through the atRest path gives the
  same `b.pos` as the full ground step. (3) Mutation: without the stand-up line, row 1 reads 2.2. Sweep: say whether the 60 × set hash
  moved from **02c4fe16** (it may not: MatchSim resets positions between rallies — if it moved, the usual paired table).
- **Status:** OPEN — lane B, before the T-096 part 3 kill table (≤ 30 min). Studio look owed (lane A, with R-153's): a bot that dives on the
  last ball stands at floor height through the dead-ball pause.
- **Verified 7:10 PM (scheduled run):** cc5a09c does both halves exactly as specified — `b.pos` snaps to STAND on the frame `DiveMath.busy` turns
  false (BotDriver :640–643), and `atRest` refuses a root off STAND by > 1e-6 (:599–601) after the air / dive / press guards, so no other path can
  park a lowered root. Rows at 30 / 60 / 144 fps (task cleared and passive mid-lunge), the atRest equivalence table, 2 mutations; 60 × set × 4
  hash 02c4fe16 unchanged (MatchSim resets roots between rallies, as predicted). **CLOSED.** Studio look still owed (lane A batch).

### R-155 — ✅ FIXED IN CODE @ 7095d04 (A), CLOSED 7:10 PM PST Nov 30 (scheduled run; CI green on 9bf634e; map unchanged, check-only; 8 × 4 `--same` IDENTICAL, 02c4fe16 stands) — minor (from C's Q-071 run; T-092 slice 2 / R-152 map vs MatchSim) — a receive pick touched no defender box (miss ≤ 0.02 studs)
- **Seen:** CRN on, board 0, phase 0, seed 8522, rally 40: MatchSim invariant `blue (receive) pick (16.50, 0.00, 16.00) touched no defender
  box (nearest box miss <= 0.02 studs)`. Repro on any clone: `lune run tools/match_record <dir> 1 8522 set 60 1 6 0 crn=1`. CRN-off sweeps
  have 0 failures, so the default hash is unaffected; CRN only changes which draws reach the edge.
- **Likely cause:** the Stillpoint map's pick cell and `pickContacts`' box test disagree at the box surface (a float tolerance edge),
  possibly in the new diver path (live dive box / lowered root, 84f1f41).
- **Fix:** find which box the map believed covered the pick and why the contact test misses it by ≤ 0.02; make both use the same
  geometry + one shared epsilon (or have the map shrink by that epsilon so every blue cell is a guaranteed touch). Row: seed 8522 crn=1
  passes the invariant; a table row with a pick exactly on each box face. Default hash should stay **02c4fe16** (B's R-153 @ 9c7d950 moved it from 28586d40; say so if it moves).
- **Status:** OPEN — lane A, after the ShardTimes refresh. No Studio.
- **Verified 7:10 PM (scheduled run):** 7095d04 found the real cause (not geometry, not the diver path): the map's finest piece is a plain chord
  whose sag bound is ≈ 2e-4, so it can call a touch where the arc misses by < 2e-5. Fix = one shared `StillpointMath.EDGE_TOLERANCE` 0.001
  (5× that sag) used only by MatchSim's pick check: a blue miss ≤ edge (block: safety + edge) is a graze, a red pick counts as touched only past
  the band (`pickContacts` passes −edge as the sweep tolerance → radius `Ball.Diameter / 2 − 0.001`, valid), NEAR_STEPS starts at the edge.
  The map and the game are unchanged (no src reader besides the constant). Rows: per-face bisection on all six receive faces, Checks.pick
  table, sag bound < edge / 2; mutations (edge 0, pre-fix MatchSim) red on 5 of 6 faces. Seed 8522 crn=1 on 9a78ca5 runs clean. **CLOSED.**
  Nit (not raised): the constant lives in src/shared but only tests read it — fine as documentation of the map's precision.

### R-158 — ✅ FIXED @ e2dc63c (A), CLOSED 6:51 PM PST Nov 30 (CI green again on 9bf634e) — BLOCKER (red CI on main, 5b78ee4 T-123 part 3 slice 0c, Coder C) — `SimCache.spec` "T-123 0c: end to end" fails on Linux CI
- **CI:** run 46561121672, job `checks`: `FAIL T-123 0c: end to end — miss + register, hit + check + pointer (--against / --same), corrupted log
  -> dropped` → `Not a directory (os error 20)` at `tests/SimCache.spec.luau:357`. 2013 passed, 1 failed. It passed on the Windows PC.
- **Cause:** the loop `for _, w in fs.readDir(\`{root}/a/p{phase}\`)` also yields **files** in that folder; `fs.isFile(\`{…}/{w}/match-….jsonl\`)` on
  a path *under a file* returns false on Windows but **errors** (ENOTDIR) on Linux.
- **Fix:** `if fs.isDir(\`{root}/a/p{phase}/{w}\`) and fs.isFile(p) then` (or pcall the isFile). Grep tools/ and tests/ for the same
  `readDir` + `isFile(\`{dir}/{w}/…\`)` pattern (SimSweep / sim cache code too) and guard each. Re-run SimCache.spec; push; confirm CI green.
- **Status:** OPEN — **BLOCKER for Coder C** (red main: "fix it before anything else", PROTOCOL Speed-ups). Small.

### R-153 — ✅ FIXED IN CODE @ 9c7d950, CLOSED 6:10 PM PST Nov 30 (scheduled run; CI green on ca6bd92, which contains it; new default hash 02c4fe16; follow-up R-157) — minor (found with R-152; parity, sim vs game) — a bot's dive box rides a standing root, 0.8 studs above a human's
- **Status:** OPEN — **Coder B, claimed 4:04 PM (324feb6).** R-152 is closed (A, 84f1f41: `DiveMath.diveRootY` exists). **The default hash is now
  28586d40** (A's T-092 slice 2 made a passive pre-diver's box live in picks): sweep against **28586d40**, not 325026de. A's MatchSim
  `mapDefenders` already copies `b.dive.start`, so lowering the bot's `dive.start` keeps the pick map = reality; its `pickContacts` /
  BotDriver diver rows must stay green with the lowered root. Report the 60 × set sweep vs the current default hash.
- **Problem.** `BotDriver.lungeRoot` puts a diving bot's root at `STAND` (3) for the whole dive (:447–450). `b.dive.start = b.pos` is a
  standing root too. A human's real dive root is at `DiveMath.diveRootY(STAND, hip)` = 2.2 (R-152). So a bot's dive box reaches balls
  with centres up to y 3.25, where a human's reaches only 2.45. That is a mechanic a player doesn't have, not a skill. Removing it is
  parity, not a handicap: the bot gets exactly the box a diving player gets (PERFECT BOTS rule unaffected; nothing is tuned down).
- **Fix:** every place that builds a bot's dive root uses the R-152 helper:
  - `BotDriver.lungeRoot` → Y = `DiveMath.diveRootY(STAND, <the bot rig's hip, 2>)`.
  - The bot's `dive.start` and the payload `BotService:GetFreezeDefenders` sends (so the map still matches the bot exactly).
  - The planner's dive reach (`BotBrain` around :1303 and :1385, and any `diveBox` built for planning or pre-dive scoring) plans with the
    same lowered root. Otherwise the planner promises digs the body can't make.
  - T-092 slice 2's MatchSim `mapDefenders` (A) reads the same `dive.start`, so the invariant holds for whichever lands first.
- **Rows:**
  - A BotDriver row: a bot mid-lunge has root Y 2.2.
  - A planner row: a ball at centre y 3.0 over the lunge path is **not** planned as a dive dig. A ball at y 2.0 still is.
  - The 60 × set sweep: report the dig % and kill % deltas and the new hash. The dig count may drop a little; that's the expected result.

### R-154 — ✅ FIXED IN CODE @ 6eb6aef, CLOSED 5:56 PM PST Nov 30 (live check-in; CI green) — nit (spot-check CharacterController, classes D exit paths / K order; 5:10 PM PST Nov 30) — a jump release held back by a freeze only lands after the root is unanchored because "F" sorts before "I"
- **Status:** OPEN — any lane, small (≤ 30 min, no Studio). Suggested: A after T-124, or whoever is idle first.
- **Problem.** At the unfreeze `GameClock.Changed(false)` has two handlers that must run in one order: FreezeController's `onUnfreeze`
  (FreezeController.luau:272 → :130 unanchors the root and restores its velocity) and InputController's `flushDeferred`
  (InputController.luau:579–581), which delivers the Jump release held back during the freeze → CharacterController `releaseJump`
  (:197) → `send(jumpCharge)` + `h:ChangeState(Jumping)`. Today the order is right only because `init.client.luau` starts controllers
  sorted by name (`FreezeController` < `InputController`) and `Signal` fires in connection order. Renaming either controller (or any
  future controller that connects a `GameClock.Changed(false)` handler which fires input) would put `ChangeState(Jumping)` on a still-anchored
  root: the server is told `jumpCharge` (stamina spent), the Humanoid's take-off velocity is lost, the charge is gone. The same holds for the
  predicted-freeze cancel path (`GameClock.cancelPrediction` → `Changed(false)`). Nothing pins the order (JumpForcedRelease.spec models the
  release, not the anchor).
- **Fix (either):**
  1. Make it explicit: InputController's unfreeze handler defers the flush (`task.defer(flushDeferred)`), so every synchronous
     `Changed(false)` handler (the unanchor included) has run first. A release still lands inside the same frame (before Heartbeat's
     `update`), so no input-timing window changes; or
  2. Keep the order and pin it: a wiring row that reads `src/client/Controllers` names, sorts them as `init.client.luau` does, and asserts
     FreezeController starts before InputController, with a one-line comment at both `GameClock.Changed:Connect` sites naming the dependency.
  Prefer 1 (it survives a rename). Row either way: a model of the two handlers — unanchor-then-release → jump; release-then-unanchor → red
  (mutation: swap the order / drop the defer).

### R-152 — ✅ FIXED IN CODE @ 84f1f41, accepted 4:06 PM PST Nov 30 (scheduled run; CI green on 84f1f41: checks + 3 slow shards) — minor (T-092 slice 1 @ 84c1d20, Coder A; map vs reality) — a player diver's dive box is drawn 0.8 studs above where the real one is
- **Status:** CLOSED in code (A, 84f1f41 with T-092 slice 2): `DiveMath.diveRootY` (3, 2 → 2.2), `playerDive` sends the lowered start from the server's standing HipHeight, both nits done (comment moved; the unreachable trace-back deleted with the reason). Rows: diveRootY, the y 2.8 path red at 2.2 / blue at 3, brute force 0 mismatches at 2.2, source rows. The server-payload row is owed with the T-092 Studio Pass (lane A). Was: OPEN — Coder A, before or with T-092 slice 2.
- **Problem.** `TechniqueService.playerDive` sends `start = TouchService:DiveStart(...)` = the root sampled at `diveAt`. That is the
  **standing** root (the client lowers HipHeight on the dive-start frame, so the drop hasn't happened yet). The map then builds every dive box at
  `DiveMath.predictedRoot(start, …)` with `start.Y` kept. A human's real dive box rides the **lowered** root:
  - `CharacterController` sets `HipHeight = saved × Anim.DiveHipHeightScale` (0.6) for the whole dive (:385).
  - The client's dive auto-send and the server's `dive()` check both use the real (reported / claimed) root.
  - `HitboxEditorModel.rootRise("Dive")` already says so: "down by standingHip × (1 − diveScale), where the root really is while diving".
- **Numbers** (rig hip 2, root half-height 1, ball radius 0.75; box centre = root − up × BoxDown 1.5, height 2):

  | root | root Y | box Y span | span + ball radius |
  |---|---|---|---|
  | map (standing start) | 3.0 | 0.5 … 2.5 | −0.25 … 3.25 |
  | real (lowered) | 2.2 | −0.3 … 1.7 | −1.05 … 2.45 |

  A pick path that crosses the box footprint with the ball centre at y 2.45 … 3.25 and lands past the box is drawn **blue `"dive"`**, but the
  real dive box misses it. Low balls are fine (both boxes reach the floor). The error makes the map over-cover, so the hitter avoids a cell
  that would have scored. The bot pick and the human's map are both affected.
- **Fix:**
  1. Add a pure helper in `DiveMath`: `DiveMath.diveRootY(standY: number, standingHip: number): number = standY − standingHip ×
     (1 − Config.Anim.DiveHipHeightScale)` (3, 2 → 2.2).
  2. In `TechniqueService.playerDive`, send `start = Vector3.new(s.X, DiveMath.diveRootY(standY, hip), s.Z)`. `standY` / `hip` are the
     values `standingY` already reads; the server's Humanoid keeps the standing HipHeight, since the client's change doesn't replicate. Pass
     them in, or return `hip` from `standingY`.
  3. Leave `StillpointMath` alone: it draws at whatever `start` says, and the bot entries stay as they are until R-153.
- **Known residue (accept, don't fix):** the real root takes about 0.09 s to fall the 0.8 studs (√(2 × 0.8 / 196.2)). For the first ~0.09 s
  of a dive the real box sits between the two heights. A freeze in that span is rare, and the lowered height is right for the rest of the window.
- **Nits, same commit:**
  - `TouchService:DiveStart` was inserted between the R-073 comment and `LateBlockCount`, so that comment now sits above the wrong
    function. Move the comment back.
  - `DiveStart`'s trace-back fallback can't run. `serverSampleAt` returns `buffer[1]` (not nil) for a `t` older than the buffer, so
    `sampleAt(player, diveAt)` is nil only when there's no history at all, and then `sampleAt(player, at)` is nil too. This is harmless
    today: the hit window (0.55 s) is shorter than `Net.HistorySeconds` (1 s), so a diver whose `diveAt` fell out of the buffer has
    no box anyway. Either delete the fallback and its comment, or make it reachable by using it when `math.abs(sample.time − diveAt) > 1/30`.
- **Rows:**
  - `DiveMath.diveRootY(3, 2) = 2.2` and `(3, 0) = 3`.
  - A `StillpointDive` row with the lowered start: a path at ball-centre y 2.8 over the box's far half is **red** (it was blue at start Y 3).
    The 600-step brute force still matches with 0 mismatches at start Y 2.2.
  - A server-side row (or the T-092 Pass, Studio) showing that the payload's `start.Y` is the lowered height for a player.

### R-151 — ✅ FIXED IN CODE @ b7e5d57, accepted 2:52 PM PST Nov 30 (live check-in; CI green on fd078d8) — minor (R-038 slice 3 review, scheduled run 2:10 PM PST Nov 30; classes D / K) — FreezeBodies blends every anchored player root, not only a freeze's: a spectator parked by RoleService glides across the court on everyone else's screen
- **Where:** `FreezeController` Heartbeat calls `blendBodies()` every frame, freeze or not (:276); `FreezeBodies` header: "characters are only
  ever anchored by a freeze". Not true: `RoleService.place` (:82–83) sets `root.Anchored = true` and `PivotTo`s the body to the antenna spot
  when a player becomes a spectator, and re-runs on Tune.Changed.
- **What happens:** on every other client the anchored edge arrives with the parked CFrame, so `step` blends from the last drawn court spot to
  the park spot over `BodyBlendTime`: a 0.1 s glide through the court / net (up to ~35 studs). Each re-place on Tune.Changed is a "server
  moved the anchor" retarget: another glide. Before slice 3 the body popped there, which is right for a teleport.
- **Fix (FreezeBodies, pure):** `step(..., freezeSeen: boolean)`; FreezeController passes `GameClock.isFrozen()` or "a Net.Freeze active payload
  arrived and its inactive one hasn't". On the anchored edge with `freezeSeen` false the body is **pending**: `step` returns `last` (still drawn
  where it was) for up to `Net.MaxRewind` real seconds, because the attribute / Net.Freeze can land a frame after the Anchored property
  (class K). A freeze seen inside that window → blend from `last` starting then (slice 3's rule). None → drop the state and write nothing
  (the replicated spot shows at once). A body already anchored when a freeze starts (a parked spectator) has no edge: nothing written, as now.
  Fix the header line.
- **Rows:** park (anchored, never a freeze) → drawn at `last` for ≤ MaxRewind, then exactly at `read`, never in between; a later re-place → no
  write; the anchor 1–3 frames before the freeze signal at 30 / 60 / 144 fps → no snap and on the anchor by BodyBlendTime + the wait + 1
  frame; the anchor after the signal → slice 3's rows unchanged. Mutation (`freezeSeen` ignored) → the park row red.
- **Status:** OPEN — minor, lane A, offline (with R-150).

### R-150 — ✅ FIXED IN CODE @ b7e5d57, accepted 2:52 PM PST Nov 30 (live check-in; CI green on fd078d8) — minor (R-038 slice 3 review, scheduled run 2:10 PM PST Nov 30; classes A / K) — the hitter's held velocity is measured over a window whose second half hasn't arrived yet, so online it reads about half (or zero)
- **Where:** `TouchService:CheckSpikeContact`'s new tail: `before, after = sampleAt(player, t − half), sampleAt(player, t + half)`,
  `span = after.time − before.time`; `TechniqueMath.hitterAnchor` divides by that span.
- **Problem:** `sampleAt` mixes two clocks. `.time` is the server history's: past `t` it interpolates, so `after.time` is exactly `t + half`
  whenever the request arrives more than 1/60 s after the press (every online press). `.cframe` is `RootReportService:RootAt(t + half)` →
  `HistoryStamp.rootAt`, which past the newest report returns the newest report (fresh ≤ 0.25 s). The report stamped `t + 1/60` is sent one
  frame **after** the press request, so it hasn't arrived when the request is handled. So `after` is the report at `r_n ∈ [t − 1/60, t]`
  while `span` says 1/30: velocity = (p(r_n) − p(t − 1/60)) / (1/30) ≈ **0.5 v** (r_n = t) or **≈ 0** (r_n = t − 1/60). The reading it
  replaces (`holdRoots`: `AssemblyLinearVelocity` at receipt, the owner's replicated velocity from about the press) was closer. The rows feed
  an ideal `hitterAt(t + w/2)`, so they can't see it.
- **Why minor:** the hitter's own client restores its own `lastFree` velocity and gets ownership back at the unfreeze, so the server value
  shows only if its write wins that race (class K) and in the server's own view until then. Still wrong as written, and it is the velocity
  A-110 asked for.
- **Fix:** measure backward from `t` with the times the positions really stand for. Pure `HistoryStamp.velocityAt(state, t, limits)`: b = the
  newest report with time ≤ t, a = the newest report with `b.time − a.time ≥ Stillpoint.AnchorVelocityWindow` (both within `limits.fresh`
  of t); returns `(b.pos − a.pos) / (b.time − a.time)`, nil without such a pair. `RootReportService:VelocityAt(player, t)`. CheckSpikeContact
  passes it as the velocity; nil (no reports: a bot, a stale client) → `hitterAnchor`'s nil path keeps the receipt reading. Remove the
  `sampleAt(t ± half)` pair. (`hitterAnchor` can then take the velocity directly, or keep its finite check on it.)
- **Rows:** a parabola history with reports **only up to t** (the online case) at d 0.05 / 0.1 / 0.25 → horizontal velocity within 1e-3 of
  v(t), vertical within g × window / 2 + 1e-3 (a backward difference is centred half a window early); reports past t present → the same
  result (they're not used); a gap > fresh → nil. Mutation (the old `t + half` pair) → red (it reads 0.5×). Update the source row.
- **Status:** OPEN — minor, lane A, offline (with R-151).

### R-149 — minor (rotating spot-check: CharacterController, scheduled run 11:20 AM PST Nov 30; class B mirrored state, R-060 × R-134) — a refused dive restores a `lastSpendAt` older than a server spend the payload already reported
- **Where:** `CharacterController.onActionRejected` (:428–442) sets `lastSpendAt = DiveMath.spendAfterRefusal(lastSpendAt, diveClaimedAt,
  diveSpendBefore)`. Since R-060 (7dfd18e) `onPlayerState` (:688) re-bases `lastSpendAt = max(local, payload.lastSpendAt)`.
- **What happens:** a touch spend on the server at `s` (a receive, say), then you dive at `diveAt > s` before that payload reaches you
  (`diveSpendBefore` = your older local value `b < s`). The payload arrives: `max(diveAt, s) = diveAt`, so `s` is absorbed. The server then
  refuses the dive: `lastSpendAt <= diveAt` → back to `b`, and the server's real spend `s` is lost. Regen is predicted from `b + RegenDelay`
  (too early by up to `s − b`), the bar ticks up and snaps back: the R-060 symptom again, on the refusal path.
- **Fix:** keep `serverLastSpendAt` (the last finite `payload.lastSpendAt`, via `Stamina.rebaseLastSpend(serverLastSpendAt, payload.lastSpendAt)`;
  same initial value as `lastSpendAt`). In `onActionRejected`:
  `lastSpendAt = math.max(DiveMath.spendAfterRefusal(lastSpendAt, diveClaimedAt, diveSpendBefore), serverLastSpendAt)`.
  Nothing else changes (a later local jump spend > diveAt already stays).
- **Rows (tests/DiveStamina):** before 1.0, server spend 1.2 (payload at 1.35), dive claimed at 1.3, refusal at 1.4 → `lastSpendAt` 1.2
  (mutation: without the max → 1.0, red). No server spend in between → `before` as today. A server spend after the dive (1.5) → stays 1.5.
- **Status:** **CLOSED 12:15 PM PST Nov 30 @ 2e458a1 (Coder C)** — `serverLastSpendAt` re-based from every payload with `Stamina.rebaseLastSpend` (only a finite value moves it); `spendAfterRefusal(..., serverAt)` = max(R-134 give-back, serverAt); the case in this review (before 1.0, server 1.2, dive 1.3, refused → 1.2) is a row, with the mutation. CI green on d999491.
- **Spot-check notes (CharacterController, whole file, no other hit):** A/E: gameplay times through GameClock (`now` for spends / payload
  times, `localNow` for charge / dive clocks), no `os.clock`. D: `onCharacter` clears charge / pending / dive / queue / float; `DropAll`
  (spectator + practice mode change) ends lunge + dive; a refusal ends the dive the same way; a forced Jump release (R-133) drops the
  charge with no take-off. C: dive refusal → `ActionController:CancelDive`. K: flushFlags before every TouchRequest (R-140) re-checked
  with the new R-060 payload field — `samePayload` ignores `at`, compares `lastSpendAt` only off a continuous drain. **Next spot-check:
  BodyAnimator** (whole file; include the own-block BlockPress dedupe at :1274–1281, still unverified).

### R-148 — minor (review of T-096 part 3 slice 1 @ 5e12058, behind `Bot.SetByTempo`; class C prediction = server) — the bot plans its tempo set at power 1, but the server builds it at the setter's real touch power
- **Where:** `BotBrain.chooseSet` → `BotBrain.tempoLaunch(contact, target, tempo)` (no `power`) → `TouchMath.setLaunchFor(..., power = 1)`.
  The server builds the Set at `PlayerStateService:SpendForTouch(SetCost)` × Zone power (TouchService :680), i.e. 0.7 when the setter
  is exhausted (`Stamina.ExhaustedPowerMultiplier`) and × 1.15 in the Zone (`Zone.PowerMultiplier`).
- **What happens:** an exhausted setter's tempo set leaves at 0.7 × the planned speed: it falls short and early of the hitter's point
  (the hitter is timed for a ball that never comes). A Zone setter's leaves 15 % fast: high and long. Slice 1's sim row only checks
  full-power sets, so the phase standard never sees it.
- **Fix:** `tempoLaunch(contact, target, tempo, power)` with `power = TouchMath.predictTouchPower(setter.stamina, Config.Stamina.SetCost,
  zoneActive)` (the same guess a client makes; `zoneActive` from the BotView if it has one, else false). setLaunchFor already divides by
  power, so an exhausted setter gets fewer reachable tempos (→ the next option, never a short set) and a Zone setter a lower charge.
- **Rows (tests/SetByTempo):** stamina below SetCost → the plan's charge solves at 0.7 (round trip through `buildSet` at power 0.7 passes
  the target at the tempo's time < 0.05); a target reachable at 1 but not at 0.7 → nil. MatchSim flag 1: every tempo set passes its
  `setTarget` within 0.05 **at its real power** (drop slice 1's full-power filter). Mutation (power omitted) → red.
- **Status:** **CLOSED 1:20 PM PST Nov 30 (scheduled run) @ ef0ff85 (Coder B).** `BotBrain.setPower(setter, tc)` = `predictTouchPower(stamina, SetCost, Zone.activeAt(zoneUntil, tc))`, the client's own guess, Zone judged at the set's real contact time; `BotView.zoneUntil` from `Zone.activeUntilAt` (MatchSim) / the rig's `NetZoneUntil` (BotService); flag 0 never calls it. Rows as spec'd (setPower table, 0.7 / 1.15 round trips, reachable-at-1-not-0.7 → nil, MatchSim flag 1 at real power, the tired / Zone record seed 8403) + mutation red. Flag-1 phase hashes bit-identical to slice 2a (no exhausted / Zone setter plans a tempo in the standard sweep), so only the stressed rows move. CI green on 3295a52. Residual, not raised: stamina is read at plan time, so a setter whose sprint drops it below SetCost before the contact is built at 0.7 after a full-power plan; regen / spend between plan and contact is a fraction of SetCost.

### R-147 — minor (B's report with T-096 part 3 slice 1, seed 8538 phase 3; class D exit paths) — a bot's jump charge survives the loss of its task, so the body "charges" for ever
- **Where:**
  1. `tests/MatchSim.luau:1907–1913` (the Stillpoint pick makes the hitter's opponents passive): sets `passive`, `press = nil`, `task = nil`,
     `vel = 0`, but not `chargeFrom`.
  2. `BotService.luau` `op == "passive"` (:2678–2682) and the rally end (:1180–1184) clear `task` (and press / stance) but not `chargeFrom`.
     BotService's pose then reports `"JumpCharge"` (:1533) for that rig until the next serve reset (:862).
  3. `BotDriver.replan` (:912–921): a busy body (`chargeFrom ~= nil`) is protected only from a **base** task; any other new task replaces
     the jump task. If the new task has no `jumpAt`, nothing ever takes off and `chargeFrom` stays set.
- **What happens:** B's invariant "bot 1 charging a jump for 0.528 s": a blocker charging (jumpAt 308.4668, charge 0.022) when the hitter's
  Stillpoint pick ran → passive, task nil, `chargeFrom` armed. Flag 0 hides it only by timing.
- **Fix:**
  1. Wherever a body goes passive or a rally ends (the MatchSim pick, BotService's passive op, the rally end): also `chargeFrom = nil`
     (a passive bot stands; GDD 3.3 has no cancel for a player, but a passive bot isn't playing).
  2. `BotDriver.replan`: a body that is charging keeps its task unless the new task also has a `jumpAt` (the charge carries to that take-off,
     clamped as today by `held / chargeTime`): change the guard to
     `not (busy and (task.kind == "base" or (b.chargeFrom ~= nil and task.jumpAt == nil)))`. A charge, once started, ends in a take-off,
     as a player's Space does.
  3. A MatchSim invariant row for the exit: after any assignment / passive change, `chargeFrom ~= nil` implies `task and task.jumpAt`.
- **Rows:** the repro (`match_record … 1 8538 set 60`, phase 3, `Bot.SetByTempo 1`) → 0 invariant failures; a BotDriver table row: charging
  body + new dig task → keeps its block task; + new block task with a jumpAt → takes it; passive → `chargeFrom` nil. Flag 0 phase hashes:
  report whether they move (they may; then the before / after numbers).
- **Status:** **CLOSED 2:10 PM PST Nov 30 (scheduled run) @ 7ea0d43 (Coder B), item 2.** `planTeam`'s guard keeps a charging body's jump task unless the new task also has a `jumpAt` (`charging` counts as busy); `chargeStale` = no task / no take-off only (the safety net), so a retimed / replaced take-off carries the held charge (no re-arm); MatchSim `chargeReleasedNoJump` + `charge_released` event, `Checks.stuck` lets a charge run past ChargeTime while a take-off is ahead. Rows as spec'd (replan on Set / Receive, chargeStale table, carry +0.4 → 0.500 and +ChargeTime+0.3 → 1.000) + both mutations red. Flag-1 hashes bit-identical to slice 2a, 0 `charge_released` in 240 logs, flag-0 default-hash rows pass. CI green on b6b442c. Residual by design (GDD 3.3, no cancel): a charging bot whose ball changes jumps on its old take-off, as a player holding Space would. Was: OPEN — **items 1 and 3 fixed by B's T-096 part 3 slice 2a @ 6baf6b5** (`BotDriver.chargeStale` at the top of `stepGround`: no task / passive → the charge is released without a jump; the 8538 repro has 0 invariant failures; flag-0 hashes unchanged). **Item 2 is still open, and slice 2a went the other way on it:** a charging body that gets a non-jump task now *drops* the charge and runs (chargeStale's `task.jumpAt == nil` branch), and a later-retimed take-off drops and re-arms (`chargeFrom < cs`). A player can't do either: GDD 3.3 has no cancel, releasing Space jumps (only forced releases — R-133 — cancel). **Remaining fix (lane B, minor, with R-148):** (a) `BotDriver.replan` keeps a charging body's jump task unless the new task also has a `jumpAt` (the guard in item 2); (b) a new jump task for a charging body carries the held charge (no re-arm; at take-off the charge is `min(1, held / ChargeTime)`, as today); (c) keep `chargeStale` only for no task / passive (the safety net); (d) a MatchSim counter `charge released without a jump by a non-passive body` = 0 over the phase standard at flag 1, plus the BotDriver rows from item 2. Report the flag-1 hashes before / after.

### R-146 — ✅ CLOSED 11:20 AM PST Nov 30 (scheduled run; A, 0757367: `FeedbackMath.sameEvent` / `playOnce` with `Feedback.SameEventTime` 0.05 / `SameEventDistance` 1 (Config, not TuneList); both `NetHit`s in `advance` gated behind `playOnce(netThump, …)` only when audible (short-circuit, so a silent advance doesn't touch the memo); a new DeadBall silences only its first contact when its landing repeats. Read: the prediction's dead ball plays (empty memo), the answer's is silent; a tape hit 0.2 s after a net hit plays. CI green on 6d9ea32. **Studio row owed (A, optional):** spike into the net at IncomingReplicationLag 0.1 → one knock). Was: minor (rotating spot-check: BallRenderer, scheduled run 9:20 AM PST Nov 30; class H feedback / class K two paths for one event) — a predicted touch that hits the net plays the net thump twice, one round trip apart
- **Where:** `BallRenderer.advance` (:211–237) plays `ContactFeedback:NetHit` (and the tape thump) the first time the **drawn** track
  is advanced past its `plan.netTime` / `plan.tapeTime` (`audible` = true only from `render` :510). The local prediction
  (`Predict` :655) is the drawn track until the answer arrives, so it thumps when the predicted ball reaches the net. The server's answer
  is the same path, unbounced (same shared builder, error 0; t0 = the accepted contact time). `blendTo` (:415) makes it the drawn track,
  and its first `drawAt(track, clock, true)` sees `now >= netTime` and thumps again at the same point. `ContactFeedback:NetHit`
  (:169–174) has no dedupe (unlike touches: `FeedbackMath.shouldPlayTouch` + `played`).
- **What happens:** a spike / set / receive / block whose ball reaches the net after the server has the touch but before the answer is
  back (`netTime` in (contact + one-way, contact + RTT); at 50 ms one-way a spike into the net from 5–10 studs). The server answers
  with the unbounced path (`BallService:SetTrajectory` → `setState` → broadcast; the bounce is broadcast later by `step` at netTime, so
  it reaches the client after the answer has been drawn). Two net knocks, the second up to one RTT later. Only the hitter hears it.
  An earlier net hit can do the same when the bounce leaves on a later server frame than the answer (then the answer is drawn for a
  frame). Same shape for the dead ball: a server answer whose path has already landed, once its 0.1 s blend ends, builds a new
  `DeadBall` (`deadFor ~= track`, :466) and `advanceTo` replays the floor bounce sound (rare: a landing within one RTT of the touch).
- **Fix:**
  1. Pure `FeedbackMath.sameEvent(last: { at: number, pos: Vector3 }?, at: number, pos: Vector3, maxDt: number, maxDist: number): boolean`
     — true when `last` exists, `|at − last.at| <= maxDt` and `(pos − last.pos).Magnitude <= maxDist`.
  2. In BallRenderer keep `lastNetHit` (`{ at = netTime or tapeTime, pos = t.p0 }` of the last thump played). In `advance`, play the
     net / tape thump only when `not FeedbackMath.sameEvent(lastNetHit, hitTime, t.p0, …)`, then store it. Same for the dead ball's
     **first** impact of a new `DeadBall` (`lastLanding = { at = landTime, pos = landPos }`; later impacts of the same dead ball play as now).
  3. New Config values (Feedback, not TuneList): `Feedback.SameEventTime = 0.05` (s; the prediction and the answer differ only by the
     t0 clamp's skew, a few ms) and `Feedback.SameEventDistance = 1` (stud; the two paths are the same to float error).
     A genuine second net hit (another touch's path, or a bounce then the tape) is ≥ a Ball.Diameter or ≥ 0.05 s away.
- **Rows (tests/FeedbackMath or a new spec):** helper table: nil last → false; same time / pos → true; dt 0.06 → false; dist 1.5 → false.
  A model row: predicted path into the net at clientTime 10.000, answer with t0 10.004 → the two `netTime`s and hit points (via
  `BallSim.plan` / `BallSim.netBounce`) are within the tolerances → one thump. A tape hit 0.2 s after a net hit → two thumps.
  Source row: `advance` calls the helper before `NetHit`. Mutation (no dedupe) → the model row red.
- **Status:** CLOSED (see title). Was: OPEN — lane A minor (BallRenderer is A's), after R-143 (same file, do them together). Optional Studio row with R-143's
  session: practice ball, spike into the net from 3 studs at IncomingReplicationLag 0.1 → one knock (say what you hear in the log:
  print the thump times).
- **Spot-check notes (BallRenderer, no other hit):** A: hit tests report `drawTime` (drawn clock); `GetDrawnStartTime` uses the receipt
  `shownAt` on the real clock, which is only safe because the delay is 0 inside RemoteDrawNear (18 ≥ every reach, BallTimebase.spec) —
  keep that row if a hitbox ever grows. D: `hide()` keeps `delayTarget` on purpose (connection property). H: held balls Players-only is
  R-143. K: answer vs older broadcast by echoed `requestTime` (R-005), resolved block via `spike.requestTime` (R-062) — right.
  `limitFor` reads `track.traj` past an un-advanced net hit as if the ball flew through the net: conservative (shorter delay), fine.
  **Next spot-check: ActionController**, then CharacterController (new flush path).

### R-145 — ✅ CLOSED 10:10 AM PST Nov 30 (scheduled run; A, 58c820a: `blockerTops` passes `airborne = stampedFlag(other, t, "airborne", s.airborne)`, the same read as `historyBlockers.airborneAt`. FeintBlockerTime 15 + LeanHistory 6 re-run here. Hand mutation of the source back to `s.airborne` turns only the source row red: the edge rows drive the model, not `blockerTops` itself (same shape as R-141; acceptable because the source row pins the call). CI green on 5311b87; fast tier 1777 / 0 on ed0764b). Was: minor (R-141 follow-up, scheduled run 9:20 AM PST Nov 30; class A time base, same instant read two ways) — the feint's blocker clearance still reads `airborne` from the server sample, while BlockResolve reads the stamped flag
- **Where:** `TouchService.blockerTops` (f7be84f, :757–775) passes `airborne = s.airborne` (the server's history sample at `t`).
  `historyBlockers.airborneAt` (:801–804) reads `stampedFlag(other, t, "airborne", s.airborne)`. For a human, `stampedFlag` takes the
  RootReport's flag at `t` (false → false; true → the server's flag within ± Net.MaxRewind). The server's sample lags take-off and
  landing (A-020: ~0.23 s while jumping), so the two differ at both edges of a block jump. R-141 fixed the held flag; my spec told it to
  keep `s.airborne`, which leaves the same split for this flag.
- **What happens:** a blocker who has just left the floor at the feint contact: stamped airborne, server sample still grounded. The feint
  is built as if no hands were up (low), and BlockResolve then tests a block that is up → the feint is stuffed by hands the hitter's own
  path ignored (the client predicted the same low arc). The opposite at landing: the feint lifts over hands BlockResolve no longer counts.
  Bots are unaffected (`stampedFlag` returns the server's exact flag).
- **Fix:** in `blockerTops`, `airborne = stampedFlag(other, t, "airborne", s.airborne)`. Nothing else changes (`FeintBlocker` already
  takes `airborne`).
- **Rows (tests/FeintBlockerTime):** with the timeline model through `HistoryStamp.stampFlag`: reported airborne at T, server sample
  grounded at T but airborne at T + 0.1 (≤ MaxRewind 0.25) → in tops; reported grounded at T, server sample still airborne → not in tops;
  bot unchanged. Source row: the body has `stampedFlag(other, t, "airborne", s.airborne)` and no `airborne = s.airborne`.
  Mutation (back to `s.airborne`) → the first two rows red.
- **Status:** CLOSED (see title).

### R-144 — minor (review of T-097 part 2 slice 2c @ 8a13975, behind `Bot.IntentBoard`; class D exit paths) — a bot that loses its claim in an intent tick keeps running to its old intent spot
- **Where:** `BotBrain.intentTick` (BotBrain.luau:3948–3990). A member with no pick (`picks[b.id] == nil`) gets no task, so it keeps
  `w.prev[b.id]`. After `readSpots` (:2990–3010) or an earlier tick that task is a `defence = "intent"` run to a claimed cell.
  `readSpots` itself is fine: an unpicked member there keeps the planner's base task, because the picks overwrite `tasks[id]` only.
- **What happens:** a tick where bot 2 takes bot 1's cell (bot 2's gain beats bot 1's by more than `IntentSwitchGain`), and bot 1 has
  no other option ≥ `CommitMinP`. Bot 2 gets a task to the cell; bot 1 keeps its task to the **same** cell. Two bodies run to one spot,
  and bot 1's base area is left open. Check the take-off commit's board path for the same gap (members without a pick keep their task).
- **Fix:** in `frozenRead` / `readSpots`, when the read is frozen, store each member's task before the picks overwrite it:
  `memo.base[b.id] = tasks[b.id]` (the planner's base task for this plan point). In `intentTick`, a member with no pick whose current
  task has `defence == "intent"` gets `memo.base[b.id]` back (re-stamped with `baseTaskAt(goal, side, w.now)`). A member whose task is
  not an intent one keeps it. Do the same in commitDefence's board path if it has the gap.
- **Rows (tests/IntentTick):** two bots, one cell above CommitMinP: bot 2 takes it in a tick → bot 1 gets its base goal back, not the
  cell. Mutation (keep the old task) → red. A member on a non-intent task with no pick → unchanged. Board 0 hashes unchanged.
- **Status:** **CLOSED 12:15 PM PST Nov 30 @ 956536e (Coder C)** — `IntentMemo.base` captured in readSpots before the picks; `lostClaimTask` gives an unpicked bot on an intent run `baseTaskAt(base.goal)` in intentTick and at the take-off commit (BotDriver hands `w.prev` only with IntentBoard 1; checked: `w.prev` is read elsewhere only by stickyIntercept, which the commit path doesn't call). Board 0 hashes unchanged; board 1 stale intent tasks 3,794 → restored; dig 28.6 → 30.0. Rows + mutations as reported. CI green on 151602e.

### R-143 — ✅ CLOSED IN CODE 11:20 AM PST Nov 30 (scheduled run; A, 0757367: pure `HeldBalls.holders(characters, rootOf, isHolding)`; `holdCandidates()` = Players' characters + every Model child of `Workspace.NetBots`; pooling and the not-seen sweep unchanged, so a removed rig drops its ball. Source row + in-test mutation (Players only → red). CI green on 6d9ea32. **Studio row owed (A):** Bots mode, a bot in ServeDelay → ball on its left palm, gone when the toss starts). Was: minor (rotating spot-check: ServeService, scheduled run 8:20 AM PST Nov 30; class H other actors' visible state) — a bot holding the serve ball shows an empty palm: BallRenderer draws held balls for Players only
- **Where:** `BotService.luau:864` → `ServeService:GiveBall(b.bot)` → `setAttribute` (ServeService.luau:68–73) sets `NetServeHold = true`
  on the bot's rig (`Actor.character` = `bot.Character`, a model in `Workspace.NetBots`). The bot stands with the ball for
  `Bot.ServeDelay` (1.5 s) before its serve task starts.
  `BallRenderer.renderHeldBalls` (BallRenderer.luau:180–206) loops `Players:GetPlayers()` only, so the rig's attribute is never read.
  BodyAnimator does read `Workspace.NetBots` (:1368–1378), so the bot plays the ServeHold pose with nothing on its palm.
- **What happens:** every bot serve in Bots mode (about half of all rallies): the server has cleared the ball (`BallService:Clear`), so
  there is **no** ball on screen for ≥ 1.5 s, until the toss trajectory arrives and the ball appears in the air. Every client sees it.
- **Fix:** in `renderHeldBalls`, after the Players loop, also loop `Workspace:FindFirstChild("NetBots")`'s Model children with a
  `HumanoidRootPart` BasePart and `GetAttribute("NetServeHold") == true`, the same way (one pooled part per character, keyed by the
  Model, removed when not seen). Same `TouchMath.serveCarryPoint(root.CFrame)`. A bot rig that is removed drops its part through the
  existing "not seen" sweep.
- **Rows:** a source row (renderHeldBalls reads `NetBots`, mutation: Players only → red). If you factor the holder list into a small pure
  helper (characters + attribute reader → holders), test it with a player holder, a bot holder, a bot without the attribute.
- **Studio row (lane A):** Bots mode, a bot serve: a capture during `ServeDelay` shows the ball on the bot's left palm; the palm ball goes
  when the toss starts (no frame with two balls longer than one frame; say what you see).
- **Status:** CLOSED in code (see title); the Studio row stays owed (A). Was: OPEN — lane A minor (any coder may write the code; the Studio row is A's).
- **Spot-check notes (ServeService, no other hit):** A: the toss's `t0 = now()` at receipt is R-035's (open). D: a toss waiting on the
  ground re-check exits on leave (holding cleared), reset (refused after TossLandBuffer) and ClearAll (holding false). I: kind, root
  (finite), clientTime (finite; the resolver clamps), holding, replay, role, 2 / s. L: two tosses in one frame → the first takes the ball,
  the second fails `holding`; during a ground wait the second is dropped by `groundWaiting`. E/J: GameClock only, no float32 times.
  K: GiveBall's `Clear` (remote) vs `NetServeHold` (attribute) can show one frame with two balls or none; cosmetic, not a finding.

### R-140 — ✅ CLOSED 9:20 AM PST Nov 30 (scheduled run; A, 62ba895, accepted in code 8:41: flushFlags before all 6 `requestRemote:FireServer` sites, `send` re-reads IsBlockHeld and sets sentBlocking / sentStance, so the next Heartbeat sends nothing extra. stanceNow's `not diving` matches update(), which returns before the stance line while diving. Server ActionState handler is not freeze-gated, so a flush during a Stillpoint freeze is applied. No other client remote reads the requester's flags (Technique / toss don't). Full suite 1795 / 0 here on 471cb74; hand mutation (fireBlock's flush removed) → the wiring row red. **Studio row still owed (A)**). Was: major (rotating spot-check: TouchService, scheduled run 7:20 AM PST Nov 30; class K replication order / input-timing audit) — a Block pressed on the frame the ball enters the box is refused `not_blocking`, because the Block request leaves before the "blocking" flag
- **Where:**
  - Server: `TouchService.luau:1115–1117` reads `PlayerStateService:IsBlocking(player)` when the request **arrives**. That flag
    (`PlayerStateService.luau:281–282`) is set only by an `ActionState` payload.
  - Client, the press frame: the RMB press sets `blockHeld` in the input handler. `stepBuffers` is bound to RenderStep
    (`ActionController.luau:1327`), so `stepBlock` (:745–771) sees the active box on that same frame and `fireBlock` sends the
    TouchRequest (:720).
  - The `ActionState { blocking = true }` goes out later in that frame. `CharacterController.update` runs on Heartbeat (:808), and
    `send` happens at :597 when `IsBlockHeld() ~= sentBlocking`. RootReport's `blockHeld` is sent on Heartbeat too
    (`RootReportController.luau:80`).
  - RenderStep runs before Heartbeat. Reliable RemoteEvents from one client are processed in the order they were fired, so the server
    handles the Block **before** it learns the block is held. If that order were not kept, the result would be a race instead of a sure
    loss, which is no better.
- **What happens:** a player in the air at the net presses RMB late, and the ball enters the box on that same frame. A spike at
  140 studs/s crosses the box in under one frame, so this happens on any well-timed late press. The client predicts the block, the server
  rejects it with `not_blocking`, and the ball snaps back. A press one frame earlier works. This is the input-timing audit's "press at the
  transition" window.
  - On a spike, R-073's continuous resolve may still apply the block from the stamped history. That is not verified, and the client still
    sees a rejection first.
  - On a free ball, or a set or receive that comes over the net, the block is simply lost.
  - `IsInBumpStance` (`TouchService:572`) has the same order problem. It fires when a stance press lands on the frame an armed receive fires.
- **Fix (client, no server change):**
  1. In CharacterController, factor the stance expression at :550 into `stanceNow(h)`.
  2. Add `flushFlags()`. If `ActionController:IsBlockHeld() ~= sentBlocking`, or `stanceNow(h) ~= sentStance`, it calls
     `send(sentSprinting, sentRecharging, stanceNow(h), nil)`. Otherwise it does nothing. `send` reads `IsBlockHeld` itself.
  3. CharacterController depends on ActionController, so ActionController can't require it back. Register the function from
     `CharacterController:Start` through a new `ActionController:SetFlagFlush(fn)`. The default is a no-op.
  4. Call the flush right before **every** `requestRemote:FireServer` in ActionController (6 sites today).
  - Result: whenever a flag differs from the one sent, the ActionState is fired first, so the server sets the flag before it reads it.
  - When nothing differs, nothing is sent, so there is no extra traffic.
- **Rows** (new spec): use a single ordered queue model of the two remotes.
  - RMB press at frame offsets −1 / 0 / +1 from the frame the ball enters the box, at 30 / 60 / 144 fps. Expected: `IsBlocking` is true when
    the Block arrives in all 9 cells.
  - The same rows for a stance press on the frame an armed receive fires.
  - Mutation (no flush): the offset-0 cells are rejected with `not_blocking` / `not_in_stance`, so the spec goes red.
  - Wiring row: every `requestRemote:FireServer` in ActionController has the flush call right before it.
- **Status:** CLOSED in code (see title); only the Studio row below is owed (A). Was: OPEN. Lane A, **after R-139 and before T-117 part 2's Studio session**. It is client-only and A is the free lane. If C finishes
  slice 2c first and A hasn't claimed it, C may take it.
- **Studio row (A):** debug bridge, input lock ON. Put a practice ball through the box, and press RMB on the entry frame
  (`user_mouse_input` timed to the logged entry). Run it at `IncomingReplicationLag` 0 and 0.1. Expected: the server logs no
  `not_blocking`.

### R-141 — ✅ CLOSED 9:20 AM PST Nov 30 (scheduled run; A, f7be84f: blockerTops builds candidates from `sampleAt(other, t)` with `heldAtT = stampedFlag(other, t, "blockHeld", s.blockHeld)`, pure `TouchMath.feintBlockerTops`; no IsBlocking. FeintBlockerTime 8 + LeanHistory 6 re-run here; the in-spec arrival mutation turns both timing rows red. Follow-up **R-145 minor**: `airborne` is still the server sample's, not the stamped flag BlockResolve uses). Was: minor (same spot-check; class A time base) — the feint's blocker clearance reads each blocker's held flag at arrival, not at the contact time `t`
- **Where:** `TouchService.luau:722`, in `blockerTops`, uses `PlayerStateService:IsBlocking(other)`, the flag at receipt. The position and
  airborne come from `sampleAt(other, t)`. `historyBlockers` (:794–797) reads the same flag at `t` with
  `stampedFlag(other, t, "blockHeld", s.blockHeld)`.
- **What happens:**
  - A blocker raises their hands 0.05 s after the feint contact, and the request arrives 0.15 s after the contact. The server lifts the
    feint over hands that weren't up at contact.
  - A blocker who was up at `t` lets go before the request arrives. The server builds a lower feint than the hitter predicted.
  - Either way the hitter's ball gets corrected, and the feint and BlockResolve disagree about the same blocker at the same instant.
- **Fix:** in `blockerTops`, get `local s = sampleAt(other, t)` first, then gate on
  `s and stampedFlag(other, t, "blockHeld", s.blockHeld) and TouchMath.blockActive(true, s.airborne, s.cframe.Position) and …`.
  Drop the `IsBlocking(other)` call.
- **Rows:**
  - A feint with a blocker whose held flag turns on 0.05 s after `t` (request at `t` + 0.15): not in `tops`.
  - A blocker held at `t` who releases before the arrival: in `tops`.
  - A bot blocker: unchanged.
  - Mutation (back to `IsBlocking`): the first two rows go red.
- **Status:** CLOSED (see title).

### R-142 — ✅ CLOSED 10:10 AM PST Nov 30 (scheduled run; A, c745438: pure `TouchMath.stillpointOwnReason`; CheckSpikeContact passes `oneVsOne()`, which BotService:Start sets to `teamSize == 1`, the same flag `Rules.applyTouch` gets at BotService :1082, and `teamSize = 0` on stop → false. StillpointOwnTouch 18 re-run here, incl. the Rules parity row; hand mutation (no Block / 1v1 exemption) → 5 rows red. JumpToss stays own_touch in 1v1. A–L: the mode is read at receipt, which is right for a court setting, not an action time). Was: minor (same spot-check; rules / class C) — Stillpoint is refused `own_touch` on a ball the rules let you play: after your own block, and in 1v1
- **Where:** `TouchService.luau:1404`, in CheckSpikeContact: `if liveToucher == Actors.userId(player) or liveKind == "JumpToss" then return
  false, "own_touch"`. This line predates R-086.
- **The rule:** GDD §3.13 lets the same player touch twice "after a block, and in 1v1". `Rules.applyTouch` (:103–105) only faults
  DoubleTouch when the mode is not 1v1 and the last touch was not a block. `TouchMath.ownRetouch` (:1117) exempts a live Block. BotService
  passes `teamSize == 1` (:1078). Bots1 = 1v1 is a practice mode the player can select.
- **What happens:**
  - The blocker gets a soft block or wipe back on their own side, jumps again and presses Technique1. LMB would be accepted, but
    Stillpoint is refused.
  - In Bots1 (1v1), you pass to yourself, then a Stillpoint on your own set is **always** refused. The ability can't be used on your own
    attack in that mode.
- **Fix:** add a pure `TouchMath.stillpointOwnReason(liveKind, liveToucher, userId, oneVsOne) -> string?`:
  - `"own_touch"` when `liveKind == "JumpToss"`;
  - `"own_touch"` when `liveToucher == userId` and `liveKind ~= "Block"` and not `oneVsOne`;
  - nil otherwise.
  - TouchService doesn't require BotService, so add `TouchService:SetOneVsOne(fn: () -> boolean)`. BotService sets it to
    `teamSize == 1` at Start, and the default is `false`.
  - The short re-touch guard (R-086 / A-085 item 2) stays separate and unchanged.
- **Rows:**
  - Helper table: own Block → nil; own Set / Receive / Spike → `own_touch`; own Set with `oneVsOne` → nil; JumpToss → `own_touch`;
    another player's touch → nil.
  - Wiring row: CheckSpikeContact calls the helper.
  - Mutations: no Block exemption → red; `oneVsOne` ignored → red.
- **Status:** CLOSED (see title).

### R-137 — ✅ CLOSED 9:20 AM PST Nov 30 (scheduled run; B, 6a7a727, accepted in code 9:04: steerAir removes entries with `from >= from` before the insert. Checked the edges: `heldSide` is read before the release entry is added, so a side-0 press at take-off is still a no-op; presses are monotonic in `g`, so only the future release entry can be superseded; two presses in one frame → the later wins. Both new BotDriver rows pass; hand mutation (no removal) → the first row red. Full suite 1795 / 0 (default hashes unchanged)). Was: minor (R-131 follow-up, scheduled run 6:15 AM PST Nov 30; class F/K ordering inside one arc) — a running block that glides at take-off now leans one frame late, and its steer list is out of order
- **Where:** `BotDriver.takeOff` (:354, :365) now gives every running non-jumpserve jump `hold = 0 + AirInputDelay`. `stepGround`
  (:539–546) then calls `steerAir(air, jumpAt, side, …)` for the take-off glide. `steerAir` (:162–182) sees no `air.steer`, inserts the
  release entry `{from = hold (1/60), at = hold, side = 0}` **first**, then appends the glide `{from = 0, at = 1/60, side = ±1}`.
- **What happens:** the list is `[from 1/60 side 0, from 0 side ±1]`, not ascending. `airLeanSince` (:101–121) breaks on the first entry
  for every `tau < 1/60`, so the lean (the box shift, and the freeze payload's lean via `glideView` → `airLean`) starts at `tau = 1/60`
  instead of 0. Before R-131 the same block had `hold = nil` and a one-entry list, lean from 0. The move itself is unchanged
  (`JumpMath.steer` takes both entries at `at = 1/60`, the later one wins). The default arm has no running blocks (hash unchanged), so
  this only shows in board 1, where blockers do take off at speed. Any future `airRelease > 0` on a block would be worse: the glide's
  move would wait for the release (`JumpMath.steer` processes `segs[i]` in list order).
- **Fix (`steerAir`):** a new press supersedes every entry that hasn't started before it: before `table.insert(list, …)`, remove each
  entry with `s.from >= from` (iterate backwards). Then the list stays ascending by `from`, `heldSide` is right, and for the take-off
  glide the arc equals the pre-R-131 one-entry arc.
- **Rows (BotDriver.spec):** a running block take-off (`b.vel` 22.8 studs/s, no release) + take-off glide side 1 → `airLean(air, 0) == 1`,
  the steer list ascending by `from`, and `airCarry` at τ = 0.1 / 0.3 / landAt equal to the arc built with `hold = nil` (1e-9). A glide
  pressed mid-air after the release (from 0.2) keeps both entries. Mutation (no removal) → the first row red.
- **Status:** CLOSED (see title).

### R-138 — ✅ CLOSED 7:20 AM PST Nov 30 (scheduled run; A, 35d6974: `PoseMath.animTick` holds every body while frozen or while localNow hasn't moved, then animates every layer on localNow's dt; BotLocomotion uses the same rule. AnimClockStall 5/5 re-run here, and a hand mutation (no stall check) turned 2 of 5 red. Held-frame counts recomputed: stall 0.08 s → 3 / 5 / 12 frames at 30 / 60 / 144, the frozen window 0.92 s → 27 / 55 / 132. A late unfreeze attribute that moves localNow backwards also holds, with no negative dt. CI green on 5bcafd6. Studio row still owed, lane A, at IncomingReplicationLag 0.1). Was: minor (rotating spot-check: BodyAnimator, scheduled run 6:15 AM PST Nov 30; class B/K, two clocks for one freeze) — after a freeze ends, every body animates on a stalled clock for one one-way latency
- **Where:** `BodyAnimator.step` (:1317–1324) holds joints while `GameClock.isFrozen()`, then animates with `now = GameClock.localNow()`.
  On the client, `isFrozen()` (GameClock :93–99) turns false when server time passes `mirrorUntil`. `localNow()` (:81–91) stops at
  `localFreezeAt = os.clock()`, set when the `NetFreezeClock` attribute **arrives** (:145–147), and stays stopped for
  `mirrorUntil − mirrorStart`, so it resumes one one-way latency after `isFrozen()` is false.
- **What happens:** a Stillpoint freeze that times out with 80 ms one-way lag: for ~80 ms `step` runs with `now` stuck. Everything timed on
  `now` (one-shots, hold blends :1037, the dive timeline, flight drift, the Recharge breath) stands still while the `dt`-driven layers
  (shuffle, idle breath, look-at, flightAmp) move: half-frozen bodies while the ball already flies. The R-019 clamp at :1018 mixes the two
  clocks too.
- **Fix (this file, no GameClock change):** keep `lastNow` in the module. In `step`, right after `now`: `if now <= lastNow then` hold
  joints for every state and `return end; lastNow = now`. Then derive the animation `dt` from `now − lastNow` (one time base) instead of
  PreSimulation's `dt`. Put the decision in a pure helper (`PoseMath.animTick(frozen, now, lastNow) -> "hold" | dt`).
  Grep the other `GameClock.isFrozen()` + `localNow()` pairs on the client and list them in STATUS; same rule if any exists.
- **Rows:** the helper table: frozen → hold; not frozen and `now == lastNow` → hold; `now > lastNow` → `dt = now − lastNow`. A GameClock
  model row: attribute arrives 0.08 s after the server start, freeze 1.0 s → `isFrozen` false at server untilT, `localNow` still stalled
  for 0.08 s, and the helper holds for exactly those frames at 30 / 60 / 144 fps. Mutation (no stall check) → red.
- **Status:** OPEN — lane A minor, after R-135 / R-136. Studio row with the next session at `IncomingReplicationLag 0.1`: no body moves
  during the stall window (print the held-frame count).

### R-139 — ✅ FIXED IN CODE @ b68bc9d, accepted 8:10 AM PST Nov 30 (a refused serve toss ends its pose: PoseMath.tossRefusedExit; 8:20 AM scheduled run re-ran ServeTossRefuse 5/5 + a boundary mutation `>` → `>=` → 1 red; CI green on 6491573). Note for R-035: at a round trip above ~0.4 s (release key + grace) an accepted toss is also cut; when R-035's refusal reason lands, the grace can grow. — minor (same spot-check, BodyAnimator; class C, prediction exits; the pose side of R-035) — a refused serve toss plays the full 1.4 s toss pose while the ball stays in the palm
- **Where:** `ActionController` :898 fires `PoseEvent "ServeToss"` / `"JumpServeToss"` when the toss is sent. `BodyAnimator:Start`
  (:1696–1701) starts the one-shot. ServeService refuses a toss silently (not grounded past `TossLandBuffer`, `TOSS_MIN_INTERVAL`, replay,
  Spectator, a bad kind: R-035's addendum), and nothing ends the one-shot early.
- **What happens:** on a refusal the local body throws the toss arm through the whole clip while BallRenderer keeps the ball on the palm
  (`NetServeHold` still true). No accepted / rejected / timeout exit for this prediction.
- **Fix:** in `stepCharacter` for the local state: if the one-shot is ServeToss / JumpServeToss, `now − shot.start > release key +
  Anim.ServeTossRefuseGrace` (new TUNE, 0.3 s: one round trip at 150 ms each way), and `NetServeHold` is still true, blend back to ServeHold
  from `st.output` (`holdFrom = st.output`, `holdSwitch = now`, `oneShot = nil`), no pop. When R-035's toss-refusal reason lands, end it on
  that message at once and keep the timeout as the fallback. Pure decision helper.
- **Rows:** helper table: accepted (hold attribute false before the grace) → keeps playing; refused (still true at grace − 1 / + 1 frame at
  30 / 60 / 144) → plays / ends; a refusal reason → ends at once. Mutation (no exit) → red.
- **Status:** OPEN — lane A minor, with R-035 (same toss path). An own-block BlockPress dedupe judged on receipt time (:1274–1281) was also
  raised by the spot-check; I couldn't pin the order of the spike broadcast vs the local press, so it is **not** a finding yet (STATE note).

### R-135 — ✅ FIXED IN CODE @ 8cee905, accepted 7:05 AM PST Nov 30 (InputGate drops a pointer press a GUI took + any press under the Esc menu; keys unchanged). — major (rotating spot-check: InputController, scheduled run 5:10 AM PST Nov 30; class K state gap / C, the T-118 "no key fires while typing" rule) — a mouse click on a GUI (the gear, the Owner button, the chat bar, the Roblox menu) reaches the actions as a real PrimaryHit
- **Where:** `InputController.luau:497-501` gates a press with `InputGate.passes(inputLocked, "real", true, gameProcessed, typing)`, and
  `InputGate.luau:23-37` ignores `gameProcessed` on purpose. Nothing else stops a mouse press that landed on a GUI. `GuiService.MenuIsOpen`
  (the Roblox Esc menu) isn't read either. `CameraController.luau:117-119` `inputFree()` already treats it as "not free", so the two
  disagree.
- **What happens:**
  1. **Gear (SettingsMenuController:592) or Owner button (OwnerMenuController:313):** these are on screen all game. The click's
     MouseButton1 InputBegan arrives while `menuOpen` is still false, because `Activated` (which calls SetMenuOpen) fires later, on the
     release. So PrimaryHit goes down first.
     - **Holding serve:** `InputLogic.onInput` emits `TossFloater` on the press, so the serve is tossed by opening the settings.
     - **In a rally:** the press arms the stance. SetMenuOpen's forced release then cancels it (R-115), so only the serve case fires a
       real action. The press still reaches the server's stance / pose.
  2. **Clicking the TextChatService chat bar to type:** the bar only becomes focused by that click, so `ChatFocus.typing()` is still false
     at InputBegan. PrimaryHit goes down. The release comes while typing, and releases always pass, so it is a **real** release.
     - Holding serve: a toss.
     - In a rally: the full click is a receive / spike / set swing.
     - This is the first step of typing, which T-118 promised never fires a game key.
  3. **Roblox Esc menu open:** presses that reach UserInputService (Space, LMB on "Resume", the number keys) go to the actions. CameraController
     already refuses them; InputController doesn't.
- **Why the gate can't just use gameProcessed for every input:** the UserInputService.InputBegan docs say `gameProcessedEvent` is true for
  UI and for input bound through ContextActionService. PlayerModule binds Space / WASD that way, so keyboard keys can't use it. That's the
  reason InputGate ignores it. Mouse buttons aren't bound through CAS anywhere in `src/` (the only `BindActionAtPriority` is the T-107 lock
  sink, keys only), so for a mouse press, gameProcessed = "a GUI took this click".
- **Fix (pure, in InputGate):**
  - `InputGate.passes(locked, source, isPress, gameProcessed, typing, pointer, coreMenuOpen)`, where `pointer` = MouseButton1 / 2 / 3 or
    Touch, and `coreMenuOpen` = `GuiService.MenuIsOpen`.
  - Unlocked: drop a **press** if `typing`, or `coreMenuOpen`, or `pointer and gameProcessed`. Keys keep ignoring gameProcessed.
    **Releases always pass** (nothing gets stuck), and the lock rule is unchanged.
  - InputController passes the two new values. `GuiService.MenuOpened` → `releaseAll(inputLocked)` (forced), the same as WindowFocusReleased,
    so a charge held into the Esc menu is cancelled, not swung.
  - Optional: give CameraController's `inputFree` and InputController the same `InputGate` helper, so they can't drift apart again.
- **Rows (InputWindows or a new InputGate spec):**
  - A table over {Space, a letter key, LMB, RMB} × gameProcessed {f, t} × typing × coreMenuOpen × locked × press / release:
    - an LMB / RMB press with gameProcessed is dropped;
    - a **key** press with gameProcessed passes;
    - every unlocked release passes;
    - locked drops everything real; inject always passes.
  - **Sequence rows (InputSim, 30 / 60 / 144 fps):**
    - holding serve, an LMB down + up with gameProcessed on the gear → 0 TossFloater and the menu opens;
    - LMB down (gameProcessed, typing false) then up (typing true) on the chat bar → no PrimaryHit at all;
    - a world LMB (gameProcessed false) on the frame after the gear click → the normal toss.
  - **Mutations:**
    - drop every gameProcessed press → the Space / WASD rows fail;
    - ignore `pointer` → the gear rows fail.
- **Studio row (lane A, owed when Studio is up; use `user_mouse_input`, print `gameProcessed` from a temporary InputBegan logger):**
  - LMB on the world in shift-lock and in free-mouse → false, and the toss still fires.
  - LMB on the gear, the Owner button and the chat bar → true, and no toss.
  - Esc menu open, then Space and a click on Resume → no Jump / PrimaryHit.
  - **If the chat-bar click shows gameProcessed = false,** report it. The fallback is to drop a pointer press inside the chat bar's
    rectangle, and I'll answer which.
- **Status:** OPEN — lane C item. **A takes it after R-134** (A is doing C's minors, and the Studio row is A's). C keeps R-133.

### R-136 — ✅ FIXED IN CODE @ 238d81e, accepted 7:05 AM PST Nov 30 (SettingsWriter.find returns a left slot with a write in flight; rejoin clears it). — minor (from A's R-113 STATUS note, "say if you want an R"; class D exit paths / K) — a player who rejoins the same server while the old settings write is in flight or retrying loads the older copy, and the next save overwrites the newer one
- **Where:** `SettingsService.onPlayerAdded` (:190-215) always runs `load()` (GetAsync), and `writer.slot()` makes a new slot. The left slot
  stays in the writer while it writes or retries (`SettingsWriter` :56-60 `settle`, and up to `LeftWriteRetries` × WriteInterval).
- **Sequence:** the player saves B. They leave during a slow write of A, so the leave → end-of-write loop writes B. They rejoin the same
  server (Roblox often reconnects to the same one) before B lands, and GetAsync returns A. B lands. The new session holds A; the player
  changes C, and the new slot writes A + C. **B is lost.** The two slots can also write the same key at once, in either order.
- **Fix:** add `SettingsWriter.find(userId): Slot?`, which returns a still-tracked left slot.
  - `onPlayerAdded` reuses that slot: `left = false`, `failures = 0`, `entry.loaded = true`. It fires `SettingsState` with `slot.data` and
    skips GetAsync, because the slot already holds the newest sanitised copy. A write in flight just continues, and its end schedules
    normally because the slot isn't left any more.
  - With no tracked slot, the join is the same as today.
- **Rows (`SettingsWriter.spec`):**
  - rejoin during the leave write → `find` returns the slot, B is the session's data, and C is written after B with one slot only;
  - rejoin during a left retry → the retry count resets and the change is still written;
  - rejoin after the slot settled → `find` = nil (the normal load).
  - Mutation: `find` always nil → the first row fails.
- **Status:** OPEN — lane C minor, low priority (after R-135). Either A or C can take it; no Studio needed.

### R-131 — ✅ FIXED IN CODE @ 40b8289, accepted 6:15 AM PST Nov 30 (scheduled run: STATUS c06fafc; default 325026de / f047a336 / 654b1e99 / 1d4da65f bit-identical; seed 8510 on b6ce7c1's world 0 invariants; BotDriver 40 re-run here; carryTotal 2.185 / 2.47 recomputed). Follow-up R-137 (minor). — major (scheduled run 4:20 AM PST Nov 30; from C's slice 2a STATUS "seed 8510 fails an invariant", reproduced here) — a standing attack taken off at run speed keeps the move input held all flight and carries the hitter into the net
- **Evidence (Lune 0.11.1 here, the real code):** `lune run tools/match_record <dir> 1 8510 set 60 1 6 0 phase=0.004167` (= sim_sweep
  `--phases 4`, phase 1) on **b6ce7c1** (main just before R-110) → `INVARIANT: bot 102 root at (0.10, 11.92, 30.60) past the net margin
  (side 1)`, rally 21, frame 8088. A probe in `BotDriver.takeOff` at that take-off prints: `g 163.559, pos (8.39, 3, 24.89), b.vel
  (-18.80, 0, 12.93)` (22.8 studs/s), `running = false`, `spike = true`, `release = nil`, task `attack`, `task.airRelease = nil`. The
  snaps show the root at (5.74, 8.71, 26.72) at frame 8070 and (0.10, 11.92, 30.60) at 8088: ~19 studs/s toward the net, 0.3 s after the
  contact, still not slowing. On HEAD the same seed / phase passes (R-110 changed the rallies), but nothing in the code stops it.
- **Cause:**
  - `BotBrain.planAttack` (~:508–571) plans a **standing** attack (`running = false`, so `airRelease = nil`, and its net check uses
    `landing = takeoff`). The body is driven to the take-off point "due at goalAt", so it can arrive at full speed on the take-off frame.
  - `BotDriver.takeOff` (:338–351) then makes it a running jump by speed (`JumpMath.isRunning`), with `hvel = b.vel`, and
    `hold = nil` because `release` is nil. `JumpMath.carry` with `hold = nil` keeps hvel for the whole flight (≈ 1 s × 22.8 studs/s).
  - `stepAir` (:364) has no net pin, by design: the planner's NET_CLEAR check is the guard. That check didn't know about this carry.
  - BotService uses the same arc (`BotDriver.airCarry`), so in a live game the bot flies into the net: a net-touch fault under
    `Rules.NetTouchFault = true` (GDD 3.13). In sweeps it kills the worker (exit 1), so that seed's data is lost.
- **Fix (lane B, small):**
  1. `BotDriver.takeOff`: any jump that is running (by plan or by speed) **and is not the jump serve** lets go of the move input at
     take-off. `release = release or (if run and task kind ~= "jumpserve" then 0 else nil)`; pass the kind in, or a `serveJump` flag.
     Then `hold = AirInputDelay`, `accel = AirAccel`, so the carry is at most `JumpMath.carryTotal(v, 1/60, 144)`: 2.19 studs at
     22.8 studs/s, 2.48 at SprintSpeed 24.4. The block glide's `steer` path is unchanged.
  2. `planAttack`'s standing branch must not plan a take-off it reaches at speed next to the net. Pick one and say which in STATUS:
     (a) the net check adds the worst carry: `landing = takeoff + dirIn × carryTotal(SprintSpeed, AirInputDelay, AirAccel)`, where
     `dirIn` = unit(flat(takeoff) − flat(b.pos)) (0 when already there); or (b) the driver brakes a standing plan, so the body is
     stopped at the take-off by `chargeFrom`. Measure what (a) costs in attacks near the net before choosing it.
  3. Keep `stepAir` unpinned, so the invariant still catches a planner error.
- **Rows:**
  - A pure takeOff row: `b.vel = (-18.8, 0, 12.93)`, running false, attack → `air.hold = 1/60`, and the whole-flight carry
    ≤ 2.19 + 1e-6. A jumpserve with the same speed → `hold = nil` (unchanged).
  - A planAttack row: a standing plan whose approach arrives at sprint speed → `landing.X × side ≥ NET_CLEAR`.
  - The seed-8510 phase-1 repro **on b6ce7c1's world**: either build it as a MatchSim row from the logged state, or re-run that seed and
    phase on the fixed code and show 0 invariants.
  - Phase standard (`--matches 60 --seed0 8500 --length set --phases 4`): 0 invariant failures in both IntentBoard arms. Report the new
    default hash.
- **Status:** ✅ CLOSED (6:15 AM PST Nov 30). B chose fix 2 (b), the driver brakes a standing attack on its take-off frame, so the planAttack
  row became the driver row (standing charge-0 attack at sprint speed, all GRIDS fps / phases, root never past NET_CLEAR). The board-1 arm
  in B's STATUS (f2423d2c…, 0 invariants) ran on 3fa1961, **before** slice 2b was in (1731 tests vs 1740 with BlockBoard), so the
  board-1 + slice 2b + R-131 tree still has to show seed 8520 phase 0 clean: C reports it in the A-103 gate re-run.

### R-132 — ✅ FIXED IN CODE @ 0340ef1, accepted 5:03 AM PST Nov 30 (floater press between the toss echo and the drawn toss arms the hit). — minor (R-127 follow-up, class K replication order) — a floater press between the echo and the drawn toss is neither a toss nor a hit
- **Problem:**
  - `InputLogic.refreshLatch` clears `tossSentAt` **and `tossSentKind`** as soon as `env.holdingServe` is false (the echo).
  - The R-127 TryServe branch needs `env.ownTossLive or (tossSentKind == "Floater" and tossLatched)`.
  - The server does `TakeBall` (attribute) and then `SetTrajectory` (RemoteEvent). The attribute and the remote can reach the client on
    different frames (RUN.md class K: never rely on order across channels), and BallRenderer only draws the toss once its trajectory
    arrives.
  - Result: a ground LMB in frames where the attribute is already false but the toss isn't drawn falls through to the normal ground
    path (`lmbHeldFromGround = true`). The press is lost as a serve hit and, if held, charges a spike at the next take-off.
  - ServeTossLatch's world sets `hold.to = toss.from` (the same frame), so it never makes that gap.
- **Fix (lane C):**
  - Clear `tossSentKind` only on `env.ownTossLive` (the toss is drawn), on `TossEchoTimeout`, or on `reset`. `tossSentAt` can keep
    clearing on the echo for the hold.
  - Equivalently: the TryServe branch reads a separate `floaterPending` that survives the echo until the toss is drawn or the timeout.
  - `stepServe`'s `awaitingToss` path already waits correctly. Only `onInput` needs the change.
- **Rows (ServeTossLatch, 30 / 60 / 144):**
  - The echo arrives 1, 2, 3 frames and 0.2 s **before** the toss is drawn. A press in that gap → `TryServe`, 0 `TossFloater`, and it
    fires when the toss reaches the hand.
  - The reverse order (toss drawn first) is unchanged.
  - Mutation: clear the kind on the echo → the gap rows go red.
- **Status:** ✅ FIXED IN CODE @ 0340ef1 (A). Accepted by the 5:03 AM check-in. **Re-reviewed by the 5:10 AM scheduled run (A–L):** ServeTossLatch 11 / 11 and InputWindows 103 / 103 were re-run here. `floaterPending` reads only seconds (TossEchoTimeout), so it gives the same result at any fps. Its exits are the drawn toss, the timeout, a jump toss, and reset (DropAll / Spectator). CI on 0340ef1 is green (checks + slow-tests 1–3).

### R-133 — ✅ FIXED IN CODE @ 767613a, accepted 6:34 AM PST Nov 30 (C: a forced Jump release cancels the charge via InputLogic.jumpRelease + the R-115 tag). — major (rotating spot-check: CharacterController, scheduled run 4:20 AM PST Nov 30; class D exit paths, the R-115 forced-release rule) — a forced Jump release launches a real charged jump
- **Problem:** `CharacterController.luau:719–739`. The `InputController.Changed` handler takes `(action, isDown)` and ignores the
  third argument. On a Jump release it always runs `jumpPending = false; releaseJump()`. If `charging` is set, `releaseJump`
  (:192–230) sends the charge, predicts the stamina spend, sets the jump height and launches. InputController fires forced releases
  (R-115 header :33–37) on:
  - the menu opening (MENU_BLOCKED);
  - SpectatorController's `SetMenuOpen(true, "Spectator")`;
  - a window focus loss / the input lock (`releaseAll`);
  - `SetBindings`.
  So a player charging a jump who alt-tabs, opens the menu, or is moved to Spectator by the owner jumps at the current charge and pays
  the stamina. A spectator jumps beside the court, and T-107's lock turning on mid-charge jumps the human's character. ActionController
  already cancels on "forced" (R-115). This handler was missed.
- **Fix (lane C):** `InputController.Changed:Connect(function(action, isDown, tag)`. When `action == "Jump"`, `not isDown` and
  `tag == "forced"`, set `charging = false` and `jumpPending = false`, and don't call `releaseJump`. A real release held back by a
  freeze still jumps at the unfreeze (it isn't forced). Put the decision in a pure helper (`InputLogic.jumpRelease(isForced, charging)`
  → `"jump" | "cancel" | "none"`) so it can be table-tested.
- **Rows:**
  - Forced Jump release while charging, for each source (menu, Spectator, focus loss, lock, SetBindings) → no take-off, no jumpCharge
    sent, no stamina predicted. A real release → a jump. A forced release during a freeze, delivered at the unfreeze → no jump.
  - 30 / 60 / 144 fps, with the forced release −3…+3 frames around the charge start.
  - Mutation: ignore the tag → the forced rows jump.
- **Status:** OPEN — **C: after the T-097 part 2 slice it is in, before R-132.**

### R-134 — ✅ FIXED IN CODE @ f860b90, accepted 6:02 AM PST Nov 30 (stamina mirror: sprint lock only with Shift held at the reading, pure Stamina.sprintLocks). — minor (CharacterController spot-check, same run; class B mirrored stamina / D) — sprint lock set with Shift up; jump cap and sprint gate read the stale payload; a refused dive keeps its regen delay; Spectator mid-dive keeps the lunge
1. **Sprint lock while Shift is up** (:657–659 set, :741–742 the only clear): any payload with `stamina <= 0 and not sprinting` sets
   `sprintLocked`, including a 0 reached by a dive or jump with Shift up. The next Shift press then does nothing (:547) until it's
   released and pressed again. **Fix:** set the lock only if `InputController:IsDown("Sprint")` (or `sentSprinting`) at that payload.
   **Row:** dive to 0 with Shift up, regen, Shift down → sprints. Shift held to 0 → locked until it's released and pressed again.
2. **Stale stamina** (:176 `affordableJumpCharge(serverStamina / mult)`, :548 `serverStamina > 0`): both read the last payload (up to
   one send tick plus a one-way trip old). R-040's `predictStamina()` already exists for the dive. Use it for the jump cap and the
   sprint gate too, so a low-stamina running jump isn't launched higher than the server pays for. **Row:** a payload of 10, sprinting
   0.3 s, then a jump → the cap uses the predicted value.
3. **Refused dive** (:388–389 set `predictedStamina` and `lastSpendAt = diveAt`; `onActionRejected` :422–434 restores neither): the
   payload re-sync resets the stamina but not `lastSpendAt`, so the client predicts no regen for RegenDelay while the server regens.
   **Fix:** on a matched refusal, put `lastSpendAt` back to its value before the dive (keep it in `diveClaimed`).
4. **Spectator mid-dive:** SpectatorController calls `ActionController:DropAll()` only. CharacterController's `diveStartClock` and the
   LinearVelocity keep pushing the parked body for up to Dive.Duration. **Fix:** a `CharacterController:DropAll()` (endLunge +
   endDive + charge cancel) called from the same place and from the practice-mode change. **Row** in the R-115 exit table.
- **Status:** OPEN — C's minors (after R-132).

### R-127 — ✅ FIXED IN CODE @ f05b154, accepted 4:20 AM PST Nov 30 (C: InputLogic toss echo latch `tossSentAt` / `holdsServe`, Serve.TossEchoTimeout 0.5, floater 2nd press arms TryServe with `awaitingToss`, jump-toss ground LMB stays held; ServeTossLatch 7 / InputWindows 103 re-run here; mutation `holdsServe = attribute` re-run here → 5 of 7 red). Follow-up gap → R-132. — major (rotating spot-check: ActionController, scheduled run 3:10 AM PST Nov 30; class B mirrored state / L re-entrancy / input timing; A-042.2 never built) — a press within one round trip of the serve toss sends a second toss and kills a held LMB on a jump serve
- **Problem:** `ActionController.luau:196-199` `holdingServe()` reads the character attribute `NetServeHold`, which turns false only when the
  server's `ServeService.onToss` runs `TakeBall` — one round trip after the toss press. `InputLogic.onInput:295-297` checks `env.holdingServe`
  before `env.ownTossLive`. So any ground LMB press inside that round trip emits `TossFloater` again: a second `ServeToss` goes out, the
  ServeToss pose plays over the first, and `lmbHeldFromGround` is cleared.
  - **Floater:** a quick double tap (toss, then a nervous second tap inside 100–250 ms on the live game) sends a second toss, which the server
    refuses silently (`ServeService.luau:193-195` `not state.holding`, `206-208` rate limit). The tap never arms the hit, though A-042.2 (binding)
    says it must arm `TryServe` for Serve.BufferTime "and never send a second toss until NetServeHold has cleared and come back".
  - **Jump serve:** RMB tosses (`TossJump`). An LMB pressed on the ground inside the round trip, meant to be held into the take-off (T-052),
    becomes a `TossFloater` with `lmbHeldFromGround = false`. At take-off `onTakeoff` finds nothing held, so no spike charge starts and the
    LMB is dead until it is pressed again.
  - The InputSim harness never saw it because its `holdingServe` range ends on the toss frame (0 lag).
- **Fix (lane C, the player's own mechanics):**
  1. Pure, in `InputLogic`: `State.tossSentAt: number?`. Set it when `onInput` or `step` emits `TossFloater` / `TossJump`. The effective hold is
     `InputLogic.holdsServe(s, env) = env.holdingServe and not (s.tossSentAt and env.now - s.tossSentAt < Serve.TossEchoTimeout)`. Use it in every
     `env.holdingServe` read in onInput and step. Clear `tossSentAt` when `env.holdingServe` is seen false (the echo came), on the timeout, and in
     `reset`.
  2. New Config key `Serve.TossEchoTimeout = 0.5` s (≥ 2 × Net.MaxRewind, = ServeService's TOSS_MIN_INTERVAL). A toss the server refused
     silently gives the hold back after that time, so the player can toss again.
  3. Inside the latch, a ground LMB press while the last toss was a Floater → `TryServe` (arms `armedServe` for Serve.BufferTime; stepServe
     fires once the toss is drawn). While it was a Jump → the normal ground-LMB path (`lmbHeldFromGround = true`, charges at take-off).
- **Rows (InputSim, 30 / 60 / 144 fps, lag 0 and 0.1 s = the hold ends 0.2 s after the toss frame):** (a) Floater toss, 2nd LMB press at
  +1…+3 frames and at +0.15 s → 0 extra `TossFloater`, the press arms `TryServe`, and it fires when the toss enters the sphere. (b) RMB jump
  toss, LMB down at +1…+3 frames and at +0.15 s, held to take-off → `SpikeFromTakeoff`, 0 `TossFloater`. (c) The hold never clears (a silent
  refusal) → the latch lets a new toss out at +0.5 s, not before. Mutation: read `env.holdingServe` directly → (a) and (b) fail.
- **Also (the R-035 addendum, still owed):** ServeService answers a refused toss with a reason so the client can log it. Do it with R-035,
  not here.
- **Status:** CLOSED (4:20 AM PST Nov 30).

### R-128 — ✅ FIXED IN CODE @ 1a721aa, accepted 3:43 AM PST Nov 30 (a rejected diving set gives the dive's pop back; DiveMath.afterSetAnswer table + frame rows, mutation). — minor (ActionController spot-check, scheduled run 3:10 AM PST Nov 30; class C restore on reject) — a rejected diving set kills the dive's own pop for the rest of the dive
- **Problem:** `fireSet` (`ActionController.luau:456-459`) sets `diveFired = true` as soon as a diving set is sent. `onRejected` (`:1137-1142`)
  never undoes it, but the server marks the dive touched only on an accepted set (`TouchService.luau:678` `MarkDiveTouched`). After a rejected
  diving set (stale / root_mismatch / out_of_range under lag), `stepDive:740` returns early for the rest of the window, and `diveSetOpen`
  (`:225`) is false, so a second set press is ignored too. The server would still accept the dive's automatic pop.
- **Fix (lane C):** keep `diveSetClientTime` when a diving set sets `diveFired`. In `onRejected`, `payload.kind == "Set"` and
  `payload.clientTime == diveSetClientTime` → `diveFired = false`, `diveSetClientTime = nil`. Clear it on the accepting `onTrajectory`
  (`requestTime` match), `StartDive`, `CancelDive` and `DropAll`. Put the decision in a pure helper (`DiveMath.afterSetAnswer(state, answer)`)
  with rows: rejected → pop allowed again inside the window; accepted → still fired; a rejection for an older clientTime → no change.
- **Status:** OPEN.

### R-129 — ✅ FIXED IN CODE @ a3780dd, accepted 4:05 AM PST Nov 30 (Stillpoint hitter reset due at untilT, pure TechniqueMath.hitterResetDue). — minor (ActionController spot-check, scheduled run 3:10 AM PST Nov 30; class B / D, freeze timeout edge) — the Stillpoint hitter's reset waits for the attribute, but its input is live again at untilT
- **Problem:** `ActionController.luau:1199-1213` forgets the hitter's spike charge and buffers on `GameClock.Changed(false)`. On the client
  that fires only when the freeze attribute arrives (`GameClock.onAttribute`). But `GameClock.isFrozen()` is per-use (`t < mirrorUntil`), so on
  a **timeout** unfreeze InputController stops deferring at `untilT`, a one-way latency plus a server frame before the attribute. An LMB
  release in that gap reaches `releaseSpike` with the stale charge. The client plays the Spike pose and predicts a spike, then the server answers
  `spike_lost` and the ball snaps back (a ghost, about one round trip long).
- **Fix (lane C):** keep `hitterUntil = payload.untilT` from `Net.Freeze`. Add one local `resetHitterIfDue()` that runs the reset once when
  `wasHitter and (not GameClock.isFrozen() or GameClock.realNow() >= hitterUntil)`. Call it at the top of the `InputController.Changed`
  handler, in `OnTakeoff`, and in `stepBuffers`. Keep the `Changed(false)` connection for the pick case. Row (pure, with the decision in a
  helper): timeout unfreeze, release at untilT −3…+3 frames with the attribute 0.1 s late → no SpikeRelease before the reset at any offset
  (30 / 60 / 144). Mutation: reset only on Changed → red.
- **Status:** OPEN.

### R-130 — ✅ FIXED IN CODE @ 0f3ace8, accepted 4:20 AM PST Nov 30 (A: TouchMath.immediateFire = toT only when inside at R(N), clamped to the drawn start; all four immediate paths + tryServe's point test; ImmediateFire 41 re-run here). — minor (ActionController spot-check, scheduled run 3:10 AM PST Nov 30; class F frame rate / A time base) — a release fires on a ball that left the box before the release, with a late window one frame long
- **Problem:** InputController's releases come from `UserInputService.InputEnded`, which runs before this frame's RenderStepped. At that moment
  `BallRenderer:GetBallPosition()` is the last drawn frame R(N), and `GetRelativeMoveStart` is R(N−1). The immediate paths (`releaseReceive:797`,
  `releaseSet:820`, `releaseSpike:777`, `tryServe:537`) sweep R(N−1) → R(N), which lies wholly **before** the release. A ball that was inside
  at R(N−1) and out by R(N) gives fraction 0, fires, and sends `clientTime` = R(N−1)'s time, which is before the button went up. The server
  accepts it at that rewound time. The late grace is one frame: 33 ms at 30 fps and 7 ms at 144. It also breaks T-021's own rule ("a ball that
  has already passed never enters again, so that is still a whiff").
- **Fix (lane C):** on the immediate path, fire only if the ball is inside the box at the last drawn point (`XSweepFraction(ballPos, ballPos,
  …) ~= nil`, i.e. a zero-length sweep at R(N)). Then send `clientTime = max(entry time, R(N) time)`. Otherwise arm as now. The armed path's
  sweep from `max(frameStart, releasedAt)` already catches a ball that enters (or crosses) after the release. One pure helper
  `TouchMath.immediateFire(insideNow, fraction, fromT, toT)` used by all four.
- **Rows (InputSim, 30 / 60 / 144):** a ball leaving the receive / set / spike box 1 frame and 20 ms before the release → whiff at every fps.
  A ball inside at the release → fires at the same game time at every fps. A ball crossing the box between the release and the next frame →
  the armed path fires. Mutation: the old previous-frame sweep → the 30 fps row fires.
- **Status:** CLOSED (4:20 AM PST Nov 30).

### R-125 — ✅ FIXED IN CODE @ 2b21585, accepted 3:25 AM PST Nov 30 (A: a pinned jittering root with a far, stable goal is a failure whatever the path sum; goal-flap = twitch; turnarounds only when the goal moved; 4 amplitudes × 10/30/60 Hz rows, 2 mutations). — major (R-117 review, scheduled run 2:20 AM PST Nov 30; class F sample rate / the live symptom) — StuckDetect can't see a bot pinned in place with a small jitter, which is the human's "twitched in place and wouldn't move"
- **Evidence (measured here, Lune, the real `src/shared/StuckDetect.luau`):** an actor whose goal stays 10 studs away and whose root only jitters
  ±a stud around one spot (7 Hz push-pull, net 0), fed 3 s at a sample rate of 10 / 30 / 60 Hz:

  | amplitude | 10 Hz (= `Recording.TrackHz`, the live track) | 30 Hz | 60 Hz |
  |---|---|---|---|
  | 0.03 | **none** | **none** | **none** |
  | 0.08 | **none** | twitch | twitch |
  | 0.15 | **none** | twitch | twitch |
  | 0.30 | twitch | twitch | twitch |

  The path sum depends on the sample rate (class F), and the band `STUCK_PATH 0.2 ≤ path ≤ TWITCH_PATH 2` with net < 0.5 is no kind at all.
  A Humanoid pressed against something (the net clamp, a parked spectator, an anchored part) jitters by a few hundredths of a stud, so the
  most likely live form of R-117 is never reported. And T-120's report will run this detector on 10 Hz samples (A-099).
- **Fix (lane B, the next unit after R-110; small):**
  1. A window **fails** when, over the full WINDOW: the goal is far at every sample (as now), the goal itself moved < `GOAL_FAR` (no re-plan
     in the window), net < `NET_MAX`, and the distance to the goal shrank by < `NET_MAX`. That's whatever the path sum is. Kind = `twitch` if
     path > `TWITCH_PATH × hz / 60`, or reversals ≥ `MIN_REVERSALS`; otherwise `stuck`. Keep `turnaround` for the windows whose goal moved
     (a re-plan); it is never a failure.
  2. On-schedule exemption: `push` takes an optional `goalAt`. A window whose required speed `(goalDist − GOAL_FAR) / max(goalAt − t, ε)` is <
     `NET_MAX / WINDOW` at its last sample is fine (a bot timing its arrival may walk slowly). Without `goalAt` there is no exemption.
  3. **Rows:** the 12 cases above, each giving exactly one failure event (stable goal) and none when the goal re-plans twice inside the window;
     the slow on-schedule approach → none; the existing rows unchanged. Mutation: drop the goal-stable condition → the re-plan row fails.
  4. Re-run `tools/stuck_detect` on the four arms of your R-117 table and report the counts. Any new failure is either a real bug (fix it with
     a row) or a legit case: name it and the visible condition that exempts it.
  5. **For C (A-099):** record `goalAt` next to the goal in the live track (one more delta field), and call the fixed `StuckDetect` from
     `LiveReport`. That replaces `LiveReport.twitches` for bots. Humans have no goal, so their twitch rule stays.
- **Status:** OPEN. (R-117 stays accepted in code: the run-up fix is real. Its live confirmation needs this detector.)

### R-126 — ✅ FIXED IN CODE @ d6e2b8d, accepted 3:04 AM PST Nov 30 (autopilot stops on role change / mode change / practice mode change, none sent to a spectator holding its slot; 3 exits × ±3 frames × 30/60/144 × lag; 3 mutations). — minor (T-117 part 2 slices 1–2 @ 9433fda / f56bdb5, scheduled run 2:20 AM PST Nov 30; class D exit paths) — the autopilot keeps driving a player who no longer has a slot
- **Problem:** `BotService` sends the autopilot task from `planned()` for any id in `autopilot` and sends `false` only on `BotDebug "autopilot", id,
  false`; `onLeave` clears the table. When the player stops playing a slot while the autopilot is on, the client keeps its last task. That
  covers Player → Spectator (T-118: it keeps the slot until the next rally start, so tasks keep coming for a spectator), the Bots mode stopping,
  and a practice-mode change. `AutopilotController.step` then still injects that task's keys and calls `Humanoid:Move` toward its goal. A parked
  root is anchored, so it doesn't walk. But the injected LMB / RMB / Jump still reach InputLogic for a spectator. A spectator's mid-charge LMB is
  the R-115 class (R-115 cancels on the Spectator switch, but the autopilot presses again after it).
- **Fix (lane A, before the 20-rally Studio session):** the server sends `false` and clears `autopilotServe[id]` whenever that player's role
  leaves `Player` (RoleService's settled signal), the bot mode stops, or the practice mode changes. It sends nothing to a player whose slot is
  held only until the hand-off. The client also stops when the local role isn't `Player`. Row: each of the three exits → `false` sent, the client's
  `held` empty, 0 InputInject calls after it. Mutation: skip the role check → the row fails.
- **Checked and fine (A–L):** a refused jump no longer holds RMB forever (`LAND_TIMEOUT` 2 s + `airSince` reset per block). A new task keeps the
  held keys' releases and never makes up a missed press (`Autopilot.switch`). The remote exists only with the debug bridges, the server ignores
  it, the client runs only in Studio and only while locked, and `decode` checks every field (finite, known kind, charges clamped). Respawn,
  death and lock off all release every key. Presses go through InputInject at human timing (rows at 30 / 60 / 144).
- **Status:** CLOSED IN CODE (full A–L review, scheduled run 3:10 AM PST Nov 30: the server's three exits + `sends` gate, the client's per-frame
  `clientStop`, the releases in name order; AutopilotExit 10 / 10 and Autopilot 23 re-run here). A role change only touches that id; a stale
  `autopilotHold` for a player turned off is harmless (only that id is skipped, and the next ball clears it). `setMode` turns it off on any
  Bots mode request, the same mode included, which is fine for a debug tool. Studio row with T-117 part 2's session.

### R-123 — ✅ FIXED IN CODE @ cdac8bb, accepted 1:55 AM PST Nov 30 (MaxBytesPerDay 16 MB × 7 days = 112 MB ≤ 25 % of the 500 MB base allowance, uncompressed count; events-only past the cap, chunks off at 1.25×, Bug! keeps ±10 s of track; rows). — major (T-120 part C slice 2 @ 6a8c7b2, scheduled run 1:10 AM PST Nov 30; "nothing else in the game changes") — live recording has no byte cap, and it shares the experience's DataStore storage with player settings
- **Lane C, next:** before T-120 part C slice 3. Small (Config + LiveWriter + rows).
- **Problem:** nothing bounds how much the live writer stores. `liveStep` (RecorderService.luau:287) writes a `track` line every 10 s and
  `LiveWriter.flush` (LiveWriter.luau:127) queues every chunk, and the only limit is the 7-day sweep. I measured the size with the real
  `LiveRecording.addSample` + `MatchLog.encode` in Lune: 12 bots + ball, 70 % moving per sample, 10 Hz, 100-sample lines = **0.98 MB per 10 min, so
  about 5.9 MB per played hour per server**. Three hours a day for 7 days is about 120 MB kept. Roblox now counts data store **storage per experience**
  (2025 limits: a base allowance plus a per-user share). On a private test game with a handful of lifetime users that allowance is small, and
  **SettingsService's player-settings saves use the same allowance**. Once it is full, writes fail for both, so recording would break settings saves.
  (I could not open create.roblox.com this run because the fetch was blocked. Verify the current storage formula on the "Error codes and limits" page
  and quote it in STATUS.)
- **Fix:**
  1. `Config.Recording.MaxBytesPerDay` (bytes of chunk text written per UTC day, **all servers together**). Set it so `KeepDays ×
     MaxBytesPerDay` is **≤ 25 %** of the storage allowance you quoted. If the allowance can't be found, use 8 MB/day (56 MB kept).
  2. Add `bytes` to `IndexEntry` (the chunk text bytes this match wrote, merged with max like `chunks`). Inside the existing UpdateAsync transform,
     the writer computes the **day total**, the sum of `bytes` over the merged entries. It stores that in an upvalue, and after a successful
     update it sets `w.dayBytes`. UpdateAsync can run the transform more than once, so keep the value from the last call. That transform is the only
     view across servers, so this adds no requests.
  3. In `flush`: if `w.dayBytes + pending chunk bytes ≥ MaxBytesPerDay`, the match goes **events-only**. It keeps every MatchLog event (touches,
     rallies, marks, rejects: small) and stops writing `track` lines. Log one line: `[NET] recording: day cap reached (<bytes>) - track off`. If the
     events alone reach `1.25 × MaxBytesPerDay`, stop writing chunks too. Index writes continue, so the report can show "capped".
  4. A Bug! mark always gets its ±10 s of track, even over the cap. Keep the last 10 s of samples in memory, and after a mark write 10 s more.
     That costs at most ~20 KB per mark and is rate-limited to one mark per 2 s.
- **Rows:** (a) the measured size row: a synthetic 10-min match through `addSample` → bytes within ±20 % of 0.98 MB (it guards the estimate);
  (b) a cap row: a fake store whose index already holds `MaxBytesPerDay − 1 KB` → the next flush has no `track` lines but keeps its events,
  logs once, and marks the index entry `capped = true`; (c) a mark over the cap row: ±10 s of track written; (d) day rollover: a new day's total
  starts at 0. Mutations: remove the cap check → (b) fails; count bytes after JSON escaping incorrectly → (a) or (b) fails.

### R-124 — ✅ FIXED IN CODE @ cdac8bb, accepted 1:55 AM PST Nov 30 (index counts bytes / dropped / capped / stopped; decode rows). — minor (T-120 part C slice 2 @ 6a8c7b2, scheduled run 1:10 AM PST Nov 30; class D exit paths) — the day index counts chunks that were dropped
- **Lane C:** fold into R-123's commit.
- **Problem:** `LiveWriter.flush` increments `m.chunks` (LiveWriter.luau:150) before `LiveRecording.push`, and `queueIndex` writes that count.
  A chunk dropped by the `MaxPendingChunks` cap (line 154) or after `MaxWriteAttempts` (in `pump`) is still counted. The index then says
  `chunks = N` while some of `1..N` don't exist. If slice 3's `live_fetch` trusts `chunks`, it will error or show a gap as a short match.
- **Fix:** add `dropped` (chunks + lines dropped for this match, merged with max) to `IndexEntry`. Spec for slice 3: `live_fetch` lists the
  match's keys (`<day>/<job>/<match>/` prefix) instead of trusting `chunks`, decodes what exists, and the report prints
  `chunk k missing (dropped)` gaps. A missing chunk is never an error.
- **Row:** a fake store that fails one chunk 6 times → index `chunks = 3, dropped = 1`, and the slice-3 fetch row decodes chunks 1 and 3 with one gap line.

### R-122 — ✅ FIXED IN CODE @ c027f18, accepted 1:55 AM PST Nov 30 (a serve fault at / past landTime skips the drop; pure BallSim.faultDrop). — minor (rotating spot-check: ServeService, scheduled run 1:10 AM PST Nov 30; class A / G / D) — a foot fault judged under lag can drop the toss below the floor
- **Lane A** (after R-116). It needs no Studio for the code, and the Studio row goes with A's next session.
- **Problem (`ServeService:Fault`, ServeService.luau:168–171):** `BallSim.dropAt(traj, now())` uses the **receipt** time. TouchService judges
  the serve at the rewound `t` (≤ `Net.MaxRewind` 0.25 s earlier). `touchWindowReason` only needs `t < landTime`, and
  `GetLiveTrajectory` keeps the toss live through `Net.LandingGrace` after `landTime`. Example: a player at 100 ms one-way lag foot-faults a floater
  hit at hand height about 0.14 s before the toss lands. At receipt `now()` is about 0.06 s past `landTime`. `positionAt` is then below the
  floor contact height, and `dropAt` gives it zero velocity, so `Trajectory.landing` returns its own start point. Every client draws the ball
  buried, and `Landed` reports a Y below the floor (about 6 studs below at the maximum rewind).
- **Fix:**
  ```lua
  local traj, landTime = BallService:GetLiveTrajectory()
  if traj and landTime and now() < landTime then
      BallService:SetTrajectory(BallSim.dropAt(traj, now()), "Toss")
  end -- already at / past its landing: the toss's own landing finishes it (l.faulted already suppresses missed_toss)
  ```
- **Rows:** pure: `dropAt` time past `landTime` is never used (the drop is skipped); before `landTime` the drop starts at or above the floor
  height. Studio (owed with A's next session): `IncomingReplicationLag 0.1`, forced foot fault on a low hit → the ball's landed Y = floor
  contact height ± 0.05.
- **R-035 addendum (same spot-check):** besides `toss_not_grounded` / `toss_rate`, `onToss` also refuses silently on a bad `kind` (:187),
  the `groundWaiting` duplicate (:183), `not holding` (:190), replay (:194) and spectator (:198). When R-035 adds the toss prediction, each of
  these must send a reason too. Otherwise the predicted toss only ends on its timeout.

### R-118 — ✅ FIXED IN CODE @ 82b63fe, accepted 12:48 AM PST Nov 30 (decide from origin; Confirm-LaneMain preflight; write to main only from a clean main, one-line pushes verified on origin, launcher stops red on any doubt; 11 LaneHost rows + sandbox). Real PC↔laptop check still owed. — major (T-121 @ 435782e, scheduled run 12:10 AM PST Nov 30; class D exit paths / K races) — the launcher can push a WIP commit straight to `main`, and a conflicted pull leaves the clone mid-rebase while the script reports "pushed"
- **Lane C, next:** right after the T-120 part C slice you're in (the human uses T-121 when he leaves today). Fold R-119 into the same commit.
- **Problem 1 (WIP to main), `tools/lane-host.ps1` Set-LaneHost → Push-LaneMain:** Move-LaneAway's failure path ("Could not push $branch … Not
  resetting main") leaves the clone **checked out on `wip/<lane>-<me>`** with the unchecked WIP commit. The next launcher start on that computer:
  `git pull --rebase --autostash` fails (no upstream; ignored) → `Set-LaneHost` commits `coord/hosts/<lane>` **on the wip branch** →
  `Push-LaneMain` runs `git pull --rebase origin main` (rebases WIP + host commit onto main) and `git push origin HEAD:main` → fast-forward → the
  "wip: Coder X moved …" commit (never through check_all) is on `main`. The trigger is ordinary: the laptop lid closes / Wi-Fi drops during the
  hand-over push. Same hole, smaller: any unpushed local commit on `main` in the launcher's clone goes out with the host commit.
  **And the other branch of the same path:** Set-LaneHost decides with `lane_host local`, which reads the **working-tree** file. On that stale
  wip branch it usually still names this computer → "SAME" → nothing is written, so the computer that took the lane is never told and **both
  run the lane at once**. (Also any launcher whose first `git pull` failed.)
- **Problem 2 (silent conflict), Push-LaneMain:** the exit code of `git pull --rebase` is ignored. On a conflict (CLAIMS.md is appended by three
  coders, so Move-LaneAway's claim line can hit one; two launchers writing `coord/hosts/<lane>` at once), the clone stops mid-rebase with HEAD =
  origin/main, and `git push origin HEAD:main` answers "Everything up-to-date" with **exit 0** → `$true`. The script prints "pushed" / exits 0,
  the line never reached origin (the other computer never sees the move), and the next start finds a half-done rebase.
- **Fix:**
  0. **Decide from origin:** Set-LaneHost uses `origin/main:coord/hosts/<lane>` after `git fetch` (the `check` command's source), never the
     working-tree file; a failed fetch = stop with a message (don't guess).
  1. **Precondition before any write to main (Set-LaneHost and the claim step):** current branch must be `main` and `git rev-list
     origin/main..HEAD` must be empty after `git fetch`. If the clone is on `wip/*` (or main has unpushed commits): push that branch first (same
     3 tries; for main's unpushed commits, the branch picker's next free `wip/<lane>-<me>-<stamp>`), and only after that push succeeds `checkout
     main` + `reset --hard origin/main`. If that push fails: print it in red, write nothing to main, and stop the launcher (don't start the loop
     on top of it).
  2. **Push-LaneMain for generated one-line commits:** check `$LASTEXITCODE` of the pull; on failure `git rebase --abort`, `git reset --hard
     origin/main` (safe: step 1 guarantees nothing else is local), re-write the line (host file / claim append) through a script block the caller
     passes in, commit, retry. Count success only when, after the push, `git fetch` + `git rev-list origin/main..HEAD` is 0 **and**
     `git show origin/main:<path>` contains the line.
  3. **Rows (LaneHost.luau, pure):** a `preflight(branch, ahead, dirty)` decision table → `ok` / `push_wip_first` / `stop` (main + 0 ahead + clean
     = ok; wip/* = push_wip_first; main + ahead > 0 = push_wip_first; detached / mid-rebase = stop), and a `pushVerified(aheadAfter, lineOnOrigin)`
     row (0 + true only). **Sandbox (your %TEMP% bare-remote rig):** (a) make the WIP push fail (remote URL pointed at a missing path), then run
     the launcher: main on the bare remote must not change and the launcher stops; (b) append a conflicting CLAIMS line on the remote between the
     loop's pull and push: the claim line still lands, the clone ends on clean main. Mutations: drop the branch check → (a) fails; ignore the pull
     exit code → (b) fails.
- **Pass:** rows + both sandbox runs in STATUS; check_all PASS.

### R-119 — ✅ FIXED IN CODE @ 82b63fe, accepted 12:48 AM PST Nov 30 (.gitignore secret patterns + secretPaths unstaging, 10-name row). — minor (T-121 @ 435782e, scheduled run 12:10 AM PST Nov 30; class I untrusted input / CLAUDE.md "never commit secrets") — the move's `git add -A` would push any untracked secret file to a public branch
- **Problem:** Move-LaneAway commits **everything untracked and not ignored** to `wip/<lane>-<me>` and pushes it. The repo is public
  (.gitignore says so) and `.gitignore` has no `.env` / key patterns, while `.claude/settings.json` already denies `Read(./.env)` and
  `Read(./**/*.ROBLOSECURITY*)`, i.e. such files are expected to exist in a clone. T-120 part C's `live_fetch` reads `ROBLOX_API_KEY` from the
  environment, so a local `.env` holding it is a natural next step for the human.
- **Fix (with R-118):** add to `.gitignore`: `.env`, `.env.*`, `*.ROBLOSECURITY*`, `*.pem`, `*.key`, `*api*key*`, `secrets/`. In Move-LaneAway, after
  `git add -A`, run `git diff --cached --name-only` through a pure `LaneHost.secretPaths(list)` (same patterns, case-insensitive) and `git reset
  -q -- <path>` each hit, printing "not moved (looks like a secret): <path>". Row: the pattern table (10 names: 5 hits incl. `config/.ENV.local`,
  5 misses incl. `src/shared/KeyRules.luau`).

### R-120 — ✅ FIXED IN CODE @ fe8a852, accepted 12:48 AM PST Nov 30 (server spacing 1.75 s, every refused owner mark answered 'too soon', client toast). Studio row with T-120's owed row. — minor (T-120 part A @ b89c90b, scheduled run 12:10 AM PST Nov 30; class C feedback / G latency) — a Bug! press at the cooldown edge is dropped by the server with no reply; the owner sees nothing
- **Problem:** the client cooldown (`OwnerMenuModel.markReady`) and the server's (`RoleRules.markAllowed`) are both exactly
  `Roles.MarkInterval` = 2 s, each on its own real clock. A press 2.00 s after the last one on the client can arrive 1.95 s after the last one on
  the server (any jitter) → `[NET] rate_limited OwnerCommand mark … ` and **no reply**, so no toast; the client already set `lastMark`. The
  same silence happens when the press lands < `CommandInterval` 0.2 s after a role switch (dropped before any log). A mark is exactly the
  moment the owner wants saved, so a silent loss is the worst outcome. The `mark` event's `t` is the server receipt time (≈ press + one-way
  latency); fine for the ±10 s report window, just say so in RecorderService's header.
- **Fix:** (1) server tolerance: `RoleRules.markAllowed(last, now, interval - Config.Net.MaxRewind)` (the client keeps the full 2 s, so a
  real double press is still caught by the client); (2) a refused mark replies `{ kind = "marked", recorded = false, reason = "rate_limited" }`
  and `markReplyText` maps it to "Not marked — too soon after the last mark"; the CommandInterval drop answers a `mark` the same way;
  (3) a client press during the cooldown shows that toast too (no send). Rows: markAllowed at interval − tol −1 frame / exact / +1 frame;
  the reply table incl. the new reason; the source-order row still holds. **Lane A**, after R-114.

### R-121 — ✅ FIXED IN CODE @ cf312b6, accepted 2:46 AM PST Nov 30 (shared TouchMath.preReason for TouchRequest + Stillpoint activation; order + freeze-instant tables; 4 mutations). — minor (spot-check TouchService, scheduled run 12:10 AM PST Nov 30; class A time base / L re-entrancy) — the Stillpoint activation check misses the "taken inside a freeze" and "replay open" refusals that every TouchRequest gets
- **Problem:** `TouchService:CheckSpikeContact` (TouchService.luau ~1368, used by TechniqueService.onRequest) checks only
  `GameClock.isFrozen()`. `onTouchRequest` also refuses `GameClock.insideFreeze(request.clientTime)` (T-067) and `in_replay` (T-086). A
  Stillpoint press read on a client while the world is frozen (or 1–3 frames before its mirror unfreezes) arrives after the server unfreezes,
  is rewound to the freeze instant, and is judged against the **pick's new spike**, which starts at that instant at the hitter's contact
  point: a blocker in spike range of that point (across the net, 1–3 studs) passes `spikeContact` and starts a second freeze on the ball the
  first one just hit. A player with the replay menu open can activate Stillpoint although he can't touch the ball.
- **Fix:** in CheckSpikeContact, after `parse`: `if asPlayer and asPlayer:GetAttribute(ReplayStore.ATTRIBUTE) == true then return false,
  "in_replay" end` and `if GameClock.isFrozen() or GameClock.insideFreeze(request.clientTime) then return false, "frozen" end` (same order as
  onTouchRequest). Better: move the shared pre-checks (replay, frozen / insideFreeze) into one local `preReason(player, request)` both call, so
  they can't drift again. TechniqueMath already maps `frozen`; add `in_replay` to its reason list + the client's result text.
- **Rows:** a TechniqueService / TouchService source-order row (CheckSpikeContact calls the same pre-check as onTouchRequest); a FreezeClock
  table at clientTime = freeze instant −3…+3 frames (60 fps; Epsilon) → frozen only at the instant; one mutation (drop insideFreeze → red).
- **Closed (scheduled run 3:10 AM PST Nov 30, full A–L review of cf312b6):** CLOSED. Both handlers call one `preReason`. The client's
  readout prints any result string, so `in_replay` shows without a table change. PreReason 4 / 4 was re-run here. One side effect is fine:
  onTouchRequest now refuses `spectator` before `in_replay`, where it used to be the other way round. Both are refusals, and RoleService logs
  the spectator one under the handler's own remote.
  **Lane C** (server touch rules), with minors; Stillpoint is in scope.

### R-117 — ✅ FIXED IN CODE @ ef6b2e2, accepted 2:13 AM PST Nov 30 (StuckDetect shared detector + tools/stuck_detect + RoleSwitch sims; found a landed hitter pinned at the net by its spent run-up (2 stuck / 60 sets) → `Bot.RunUpEndsAtTakeoff` 1; twitch not reproduced in any arm (turnaround class added for legit re-plans, ≥ 4 reversals/s needed for twitch). Live confirmation owed through T-120's report (A-099 adds goals to the track). — major (human, live game 'test spike', ~10:00 PM PST Nov 29; class E live-only) — a bot twitched in place and wouldn't move
- **Evidence:** the human, playing with a friend on the published game: "one of the bots glitched out and just twitched in place and wouldnt
  move". No recording exists for that match (live recording is T-120). New since the last live play: T-118 (role hand-off at rally start,
  parked spectators, bots' aim / block reads skip parked spectators, R-056 joinHuman removed) and T-116 perfect bots (0 reaction / latency /
  glide noise).
- **Likely causes to check first:** (1) the bot's task flips between two goals every frame (oscillation: BotBrain.assign / BotTeam re-plan
  each Heartbeat with no hysteresis, made visible now that reaction delay and glide noise are 0); (2) a goal it can't reach (inside the parked
  spectator's spot / an anchored part, or across the net line BotService clamps) so BotLocomotion steps toward it and is pushed back;
  (3) a Mate that filled a Spectator's slot mid-match keeps the human's old lineup slot or task (T-118 hand-off).
- **Fix (lane B, right after the R-109 unit you're in):**
  1. **Detector first (shared with T-120's report):** `tools/stuck_detect` / a pure `StuckDetect` module: an actor whose task goal is > 1
     stud away but whose net displacement over 1 s is < 0.5 stud while its frame-to-frame motion sum is > 2 studs (twitch), or < 0.2 (stuck),
     outside dead-ball time. Run it on 60 × set sims at HumanLimits 0 **and** on Bots6 sims with 1–2 humans going Player → Spectator → Player
     mid-match (RoleWorld). Report counts per arm.
  2. Fix the cause(s) it finds (hysteresis on goal changes, unreachable-goal clamp, hand-off task reset), with rows that reproduce each.
  3. Phase standard vs **32f2b2e4**; 0 twitch / stuck events over 60 × set, and 0 in the role-switch sims.
  4. A will re-check it in the deferred T-118 Studio session; T-120 confirms it live.

### R-116 — ✅ FIXED IN CODE @ a59de55, accepted 1:22 AM PST Nov 30 (a dead character keeps one animator state; dropped states disconnect their hook). — minor (spot-check BodyAnimator, scheduled run 10:07 PM PST Nov 29; class D exit paths / F frame rate) — a dead character's animator state is rebuilt every frame until respawn, leaking one NetAvatarReady connection per frame
- **Where:** `src/client/Controllers/BodyAnimator.luau:1314–1318` (`step`: `getState(character)` runs **before** the `liveAlive` check, and
  `seen[character] = true` only after it) + `:1334–1337` (the unseen state is dropped) + `:376–400` (`getState` builds a fresh CharState:
  `findJoints` = ~15 recursive `FindFirstChild`, two `legLength` reads, and a **new** `GetAttributeChangedSignal(Avatar.ReadyAttribute):Connect`).
- **Failure:** from the frame a player's Humanoid hits Health 0 until `Player.Character` changes (RespawnTime, 5 s default; the project doesn't set
  it), every PreSimulation creates a CharState for that dead model, skips it, and drops it at the end of `step`. Per death: ~300 states + ~300
  connections at 60 fps, **720 at 144 fps** (class F: the cost scales with frame rate), on **every client** for every dying player. The
  connections stay on the dead model as long as it exists (each one only returns, since `states[character] ~= st`), and nothing ever
  disconnects the one a live state made either. Not a gameplay bug today (dead characters aren't drawn), but it's per-frame garbage + a
  connection leak, and any future logic that keys off "a new state was made" (e.g. a respawn reset) would fire 60 times a second.
- **Fix (lane A or B; no Studio needed for the row):**
  1. In `step`, mark the player's character `seen` **before** the alive check: `local st = getState(character); if not st then continue end;
     seen[character] = true; if not liveAlive(st) then continue end`. The dead state is then kept (and not stepped) until `Player.Character`
     moves to the new model, which is when it's dropped, once.
  2. Store the ready connection on the state (`st.readyConn`) and `Disconnect()` it wherever a state is dropped (the `states[character] = nil`
     loop, and `ResetReplayRigs` if replay rigs ever connect it).
  3. **Row:** add a `BodyAnimator.DebugStateCount()` (or a creates counter, Studio / test only) and a Lune row through the existing AnimSource /
     RigFK mocks if `step` can run there; otherwise a Studio row in the next lane A session: Humanoid.Health = 0 on the local character, step 60
     PreSimulation frames → creates counter goes up **by 0** (the state already existed), then after respawn **by exactly 1**; the old state's
     connection is disconnected. Mutation: move `seen` back below the alive check → the counter goes up by 60.
- **Status:** OPEN.

### R-115 — ✅ FIXED IN CODE @ 63b3cd2, accepted 1:38 AM PST Nov 30 (forced releases — menu / Spectator / focus loss / lock / rebind — cancel charges instead of touching). — minor (spot-check ActionController + T-118 part A, scheduled run 9:15 PM PST Nov 29; class D exit paths / C feedback) — a forced release fires the touch: a player switched to Spectator mid-charge (or opening a menu / tabbing out mid-charge) still spikes / receives / sets
- **Where:** `src/client/Controllers/InputController.luau:388` (SetMenuOpen's exclusive-owner release loop), `:403` (MENU_BLOCKED release on
  menu open), `:189–193` + `:530` (`releaseAll` on WindowFocusReleased / lock); all go through `setHeld(..., false)` → `Changed:Fire(action, false)`,
  the same signal as a real key-up. `src/shared/InputLogic.luau:317–339` then returns `SpikeRelease` / `ReceiveRelease` / `SetRelease`, and
  ActionController fires the request at once or **arms** the buffer (Spike / Receive / Set BufferTime). Nothing clears `armedReceive` /
  `armedSpike` / `armedServe` / `st.armedSet` on a role change: only CharacterAdded (ActionController.luau:1222) and the hitter's unfreeze do.
- **Failure (T-118 makes it reachable from someone else's click):** the owner sets a friend to Spectator while the friend is in the air charging
  LMB → `SpectatorController.apply` → `SetMenuOpen(true, "Spectator")` → synthetic LMB-up → `SpikeRelease` → the spike fires (ball in the
  sphere) or arms for BufferTime and fires when the ball arrives. Part B's TouchService rejects it `spectator`, so the friend sees a predicted
  ghost ball snap back. Same path: a receive armed 0.4 s before the switch fires into the next ball. The owner opening the Owner menu
  mid-charge (MENU_BLOCKED) or anyone alt-tabbing mid-charge also turns the charge into a touch the player never released.
- **Fix (lane A, after T-118's Studio session):**
  1. InputController marks synthetic releases: `Changed:Fire(action, false, "forced")` from SetMenuOpen, `releaseAll` and the lock path
     (real key-ups keep firing with no third arg; update the Signal type). The T-067 deferred release at the unfreeze stays a **real** release
     (it was a real key-up during the freeze).
  2. Pure `InputLogic.cancelCharges(s)` (no effects returned; clears spike / receive / set charging, `lmbHeldFromGround`, `armedSet`).
     ActionController on a `"forced"` release calls it instead of `onInput`.
  3. `ActionController:DropAll()` = the CharacterAdded reset block (InputLogic.reset, every armed buffer nil, `disarmed` nil, `blockLatched`
     false); SpectatorController.apply calls it on entering Spectator.
  4. **Rows (table, InputLogic + a wiring lint):** {spike charging in air, receive charging in stance, set charging, receive armed, set armed}
     × {forced release (menu, Spectator, focus loss, lock), real release, deferred-at-unfreeze release} → forced = no request and no arm; real
     and deferred = today's effects. Frame offsets: the forced release 1–3 frames before / at / after the ball enters the box (30 / 60 / 144 fps):
     never a request. Mutation: drop the `"forced"` check → the forced rows fail.
- **Studio (fold into the next lane A session, input lock ON):** Bots6, InputInject holds LMB in the air with the practice set coming, the
  harness sets the character Spectator by OwnerCommand: 0 TouchRequests from it, 0 `spectator` rejects in the server log, no prediction drawn.
- **Status:** OPEN.

### R-114 — ✅ CLOSED 12:33 AM PST Nov 30: parity run 46380936640 PASS, 19 live vs 180 sim rallies, 0 rejected touches. FIXED IN CODE @ 650504d, accepted 12:23 AM PST Nov 30 (BotLatency.deliverPass: a frame's first touches go earliest clientTime first, later touches on the replaced ball are dropped as `contested` like MatchSim; 5 rows + 4 mutations). Architect dispatched `parity` seed 1 at 12:22 AM; CLOSES on 0 rejections (step 1 log read done by that run instead). — minor (engine run 46357628695, 9:17 PM PST Nov 29; class E live-only) — one live bot Receive rejected `stale` fails parity
- **Evidence:** `probe,parity,leanblock` seed 1 @ 974a415 (R-111 fix). All 6 tasks reported. Parity post-check: 4 / 4 parts ok, 18 live vs 180
  sim rallies, **every metric within |z| ≤ 0.80** (touches 6.22 vs 6.21, sideOut 0.667 vs 0.761, blockPerAttack 0.133 vs 0.134; the earlier
  "live block ≈ 2× sim" watch item is gone). It FAILs only on the zero-rejection rule: `rejected Receive:stale: 1`.
- **Why it matters:** with perfect bots (T-116: `Bot.VirtualLatency` 0), a bot's touch request should never be stale. A live-only reject means
  a bot (or the engine runner's clock) sends a `clientTime` the server's rewind window doesn't accept, e.g. the decision time and the delivery
  frame straddling a server step, or the runner's game clock drifting from `workspace:GetServerTimeNow()` under load. In a real match that
  bot loses a ball it reached.
- **Fix (lane A, after T-118's Studio session; A owns the engine scenarios and the BotService latency queue wiring):**
  1. Find the touch in the parity part logs (artifact `engine-verdicts`, run 46357628695): which part, rally, bot, the clientTime vs server
     time, and the stale threshold it missed by.
  2. Reproduce it offline (MatchSim can't: it has no rewind) with a TouchService row that feeds the same timings; fix at the cause (the
     clientTime stamp or the delivery frame), not by widening the window.
  3. Re-run `parity` (4 parts) on Roblox via the Architect: 0 rejections.
- Do not relax the parity zero-rejection rule.

### R-112 — FIXED IN CODE @ 21cf451, accepted 9:36 PM PST Nov 29 (server `{ noTeam = true }` + NetHeatMapTeam; client clears; rows + 4 mutations). Studio row folds into the deferred T-118 session. — minor (A's T-099 spectate-owner row @ 5e42cdf, 7:27 PM PST Nov 29; class D exit paths) — the heat-map panel keeps the old team's map after the owner leaves the team
- **Evidence:** the server side is correct (0 `Net.HeatMap` pushes after the owner switches to spectate; requests and a spoofed `team = "B"` get
  nothing). But the client keeps the last team A payload and still shows "Where team A gets scored on · this match: 55 points". It shows the no-team
  line only when it has never had a payload, and the server's silence never tells it the team is gone.
- **Fix (lane A, small, after T-117 and R-111):** the server answers a request from a player with no team with an explicit `{ team = nil }`
  payload, and the client clears its state and shows the no-team line on that answer and whenever the player's team attribute changes. Rows:
  team A → spectate → the panel shows no-team (payload answer + attribute change); spectate → team B → B's map only after B's first push;
  malformed payloads are still refused.
- **Status:** OPEN.

### R-113 — ✅ FIXED IN CODE @ 8a48fbd, accepted 4:31 AM PST Nov 30 (A: pure SettingsWriter owns dirty / scheduled / writing / left per slot; a save during an in-flight write is never lost). — minor (renumbered from a duplicate R-112 at 8:49 PM; C's stash "R-112 WIP (T-118 interrupt)" is this one) (spot-check SettingsService, 7:15 PM PST Nov 29; class D exit paths / L re-entrancy) — a save made while a write is in flight is lost if the player leaves before the next save
- **Where:** `src/server/Services/SettingsService.luau` `write()` (sets `dirty = false`, then yields in `SetAsync`), `scheduleWrite()` (returns
  early while `entry.writing`), `onPlayerRemoving()` (skips the final write when `entry.writing`), and BindToClose (same skip).
- **Failure:** player changes setting A → the write starts and yields in SetAsync. 0.1 s later they change B → `dirty = true`, but
  `scheduleWrite` returns because `writing` is true, and nothing re-schedules when the write ends. If they leave (or the server closes) while
  that SetAsync is still in flight, `onPlayerRemoving` / BindToClose skip the entry because `writing` is true. **B is never stored.** If they
  stay, B is only written on the next save or on leave. A failed write (`dirty = true` again) has the same "nothing re-schedules" gap.
- **Fix:** at the end of `write()`, if `entry.dirty` is still true: write again right away when the player has left (`entry.left`, set in
  `onPlayerRemoving`) or the server is closing, else `scheduleWrite` (needs the Player or a re-schedule callback on the entry). The failed-write
  path goes through the same re-schedule (it waits the normal WriteInterval, so no retry storm). BindToClose waits for in-flight writes too
  (count them in `pending`) and then writes any entry still dirty.
- **Rows:** a pure / stubbed-DataStore table (a fake `SetAsync` that yields until released) over: save during write then stay → written once
  the interval ends; save during write then leave → the last write holds B; save during write then BindToClose → B written before close; a
  failed write → retried after WriteInterval; two saves during one write → one extra write, the latest values. Mutation: drop the end-of-write
  check → the leave row fails.
- **Who:** lane C (server persistence, no bot files). Low priority: after C's current item.
- **Status:** ✅ FIXED IN CODE @ 8a48fbd (A). Accepted by the 4:31 AM check-in. **Re-reviewed by the 5:10 AM scheduled run (A–L):** SettingsWriter 9 / 9 was re-run here. I traced every path by hand: changed, leave, close, a failed write, a left player's retries, and the scheduled callback after close. `running` is counted before the write yields (task.spawn runs right away), so BindToClose never sees 0 too early. `os.clock` is OK here: it is a real-time write throttle, not gameplay time (class E). The coder's note about a rejoin on the same server is now **R-136**.

### R-111 — ✅ CLOSED 9:17 PM PST Nov 29: run 46357628695 had all 6 tasks report with no 429 give-up (probe, parity.1–4, leanblock all succeeded). FIXED IN CODE @ 672bf5c, accepted 9:10 PM PST Nov 29 (429 = max(Retry-After, backoff) + jitter, give up at 240 s waited; creates staggered 13 s apart after a 60 s lead; 15 rows incl. the ≤ 5-per-60 s window for 1–10 tasks; 2 real-code mutations caught). CLOSES when the re-triggered `probe,parity,leanblock` run (dispatched 9:10 PM) reports all 6 tasks. — minor (engine run 46344588420, 7:08 PM PST Nov 29; test infra) — six tasks at once hit Roblox's 5-creates-per-minute limit; parity.1 gave up after 8 tries in 36 s
- **Evidence:** `probe,parity,leanblock` = 6 tasks (probe, parity.1–4, leanblock) created in the same second. parity.1 got **HTTP 429** on
  all 8 tries (03:03:18 → 03:03:54) and exited, so the merged parity verdict was "3 / 4 parts ok, no verdict from part 1". Luau Execution
  allows **5 new tasks per minute per key owner**.
- **What did pass (same run):** probe PASS, leanblock PASS, and **parity on parts 2–4 PASS: 15 live rallies vs 180 sim, every metric |z| ≤ 1.52**
  (blockPerAttack 0.300 vs 0.149 z 1.45; reachableMissPerRally 0.467 vs 0.444; faults 0 vs 0). So the game ran and matched the sim on
  Roblox's servers. Only the request rate failed.
- **Fix (lane A):**
  1. A 429 backs off until a create can succeed: honour `Retry-After` when it's sent, otherwise wait ≥ 61 s (one rate window) with jitter.
     Give up only after ~4 minutes.
  2. The workflow staggers creates: `max-parallel: 5` on the scenario matrix, or a per-task start delay `index × 13 s`.
  3. Rows: the backoff plan for a run of 429s reaches past 60 s; with 6 tasks, the stagger never puts more than 5 creates in a 60 s window.
     Pass: the Architect re-triggers `probe,parity,leanblock` and all 6 tasks report.
- **Addendum (scheduled run, 7:15 PM PST):** Roblox **did** send `Retry-After` on those 429s: parity.1's log says "retrying in 5 s" on every
  try, which is `EngineCloud.retryDelay` returning `max(ra, 1)` = 5. So "honour Retry-After" alone is exactly what failed (7 waits × 5 s = 35 s,
  inside one 60 s window). The rule must be **`max(Retry-After, backoff)`** for 429, where backoff is the exponential 2, 4, 8 … 60 s, and the
  give-up test is total waited time (≥ 240 s), not the try count. Row: Retry-After "5" on every 429 → the waits sum past 61 s by try 5 and the
  give-up comes after ≥ 240 s. Keep the 5xx path as it is.
- **Evidence it's only the rate:** I re-triggered `parity` alone (4 creates < 5 / min): run **46345229283** → **parity PASS 4 / 4 parts, 20 live
  vs 180 sim rallies**, every |z| ≤ 1.61, each part 72–74 s wall. Watch item (no R yet): `blockPerAttack` live is ~2× sim in both runs
  (0.300 vs 0.149, z 1.45; 0.276 vs 0.147, z 1.55). If the next full run shows it again with z > 1, raise it.
- **Status:** OPEN.

### R-108 — major (from C's R-106 step 1 @ 927345a, 6:38 PM PST Nov 29; perfect bots) — the attacking team leaves its own block rebound unassigned (32 % of blocked attacks, was 15 %)
- **Evidence (tools/read_error, 10 + 10 matches on ed3b5f37):** of 131 blocked attacks, **42** came back onto the attackers' own side reachable
  (≈ 0.25 s flight, audit slack p50 119 ms), and **no** reachable bot had a task. With the fixed grid it was 17 / 115. Candidate cause
  (C, not changed): `BotBrain.assign`'s candidate filter (`not b.airborne and not b.busy`, BotBrain.luau:2726–2732) right after the hitter's
  team ran its attack tasks, and `descendingAt` on a ~70 studs/s stuffed rebound.
- **Fix:** every non-airborne bot of the attacking team (the hitter excluded while airborne) is a cover candidate the frame the block
  touch is accepted. The planner re-plans on the rebound's trajectory like any new ball (the tape fix's pattern), and `descendingAt` samples
  fast rebounds finely enough to find the in-band window. Rows: a MatchSim scenario where a stuffed block lands 3–6 studs inside the attackers'
  court ~0.25 s later, at z ∈ {−6, 0, 6} → a covering bot plays it (or the audit says unreachable with a reason). Mutation: the busy filter
  back → the row fails. Phase standard (`--phases 4 --against`): the cover-miss share back to ≤ 15 % of blocked attacks.
- **Who:** **Coder C, by exception** (A-095): `BotBrain.assign`'s candidate filter + `descendingAt` + the matching MatchSim cover path only.
- **Review (scheduled run 9:15–9:50 PM PST Nov 29) of 19a93a6 (C, pushed ~8:30 PM with no STATUS entry):** C fixed it another way: when
  `diveTask` finds nothing on a ball off the block, `BotBrain.windowDive` searches the whole low window (1/240 s samples, our side,
  net-playable, the dive box's height band) for the shortest lunge that meets the ball, behind `Bot.BlockCoverWindow` (TUNE, default 1).
  The math is right: the lunge time inverts `DiveMath` (x = D·(1 − (1 − s)²) ⇒ s = 1 − √(1 − x / D)), and the full-lunge branch puts the box
  centre on the ball. `BlockCover.spec` 5 / 5 pass here (30 / 60 / 144 fps rows, the stub mutation, and the switch-0 row).
  **Phase standard (my run, the missing report):** `sim_sweep --matches 60 --length set` (seeds 1–60) on 896bcdc, with the window at 1 and at 0
  (`--params`). Window 0 = **da629f7d**, the same as the pre-R-108 tree e2dc7dd, so "0 = the old behaviour" holds. Window 1 = **2ad6a315**.
  Misses sent by a block: reachable **204 → 0**, unreachable 12 → 1. Stuff-blocked **5.9 → 0.0 %** of attacks. Side-out 74.1 → 79.6 %,
  touches / rally 5.19 → 5.53, not_assigned 263 → 78, committed_elsewhere 499 → 561 (all after spikes: R-110's item). That's well past the
  ≤ 15 % target. The 9:17 PM engine parity run (974a415, which includes R-108) matched the sim on blocks (0.133 vs 0.134), and its only reject
  was R-114's stale Receive, so the game accepts these dives too.
  **Nit (no task; do it the next time C is in BotBrain):** the lunge inverse is now written out twice (`windowDive` and BotBrain.luau:2651).
  Move it into `DiveMath.timeForDistance(x)` and add a round-trip row.
  **Design note → HUMAN.md (FYI):** perfect bots now cover almost every stuffed block, so a stuff block against bots, the human's included,
  is almost never a point. That's what "perfect AI bots" means, but he may feel it. `Bot.BlockCoverWindow 0` turns it off.
- **Status:** **CLOSED 9:50 PM PST Nov 29** (Architect-verified with the numbers above). C: add one STATUS line `R-108 — FIXED @ 19a93a6`
  pointing here. No new sweep needed.

### R-109 — ✅ FIXED IN CODE @ c00a2d3, accepted 1:05 AM PST Nov 30 (hitter + reader share BotBrain.attackKind on the visible canonical grid, `Bot.RunKindVisible` 1; 4000 plans 0 kind mismatches, control 0 → ≥ 400; 60 × set: kind mismatch 0.5 %, running read as standing 0 / 546 vs 26.5 % before; 2 mutations). — major (from C's R-106 step 1, 6:38 PM PST Nov 29) — the defence reads a running hitter as standing 62 % of the time
- **Evidence:** with the random grid, running attacks are 46 % (was 25 %), and the reader's running branch calls **111 / 179 = 62 %** of them
  "stand" (was 21 %). Those reads are off by p50 **83 ms** (5 frames), not by a sub-frame amount. That's the real read error behind R-106.
- **Fix:** the read must pick run / stand from what's **visible** (the hitter's approach speed / position over the last frames; VisibleStateGuard
  must pass) and agree with the hitter's own `runBeatsStandQ` / `planAttackChoice` on the same visible inputs at every plan offset. Rows: a
  pure row over 16 plan offsets × charge 0.5 / 1 → read kind = hitter kind; the kind-mismatch line from `tools/read_error` ≤ 10 %; mutation.
  Then the phase standard against ed3b5f37 (dig, committed_elsewhere, not_assigned).
- **Who:** **Coder B** (planner core), first.
- **Status:** OPEN.

### R-110 — ✅ FIXED IN CODE @ 46f6c0c, accepted 3:43 AM PST Nov 30 (cause: no owner at the spike's replan → spike dive window `Bot.AttackCoverWindow`; reachable misses 668 → 159, committed_elsewhere 531 → 58; kill % 67.7 → 54.5 [−14.2, −12.2]; new default hash **325026de**; the side-out drop is the defence getting better — fine under PERFECT BOTS). — major (from A's T-116 measurement, 6:38 PM PST Nov 29) — with the limits off, defenders commit early and stay committed while the ball goes elsewhere
- **Evidence:** T-116, 60 × set: reachable misses with reason **committed_elsewhere 13 → 499** (60 % of misses); dug-when-reachable 80.9 → 50.1 %.
  Part of the rise is accounting (the audit now judges reach with a 0 delay), but `committed_elsewhere` itself is real: block jumps /
  pre-dives are committed earlier and never re-read.
- **Fix:** measure first: committed_elsewhere by task kind × commit lead time × whether the read was wrong (R-109) or the ball changed
  (block touch, tape). Then a defender that is still grounded (or in a cancellable pre-dive) re-reads when the ball's path leaves its commit
  window by more than its box margin, exactly as a player would react. No added delay; perfect bots. Rows: a scenario where the hitter's
  real shot differs from the early read → the defender re-commits; mutation; phase standard.
- **Who:** **Coder B, after R-109** (R-109 may remove much of it; re-measure before building).
- **Status:** OPEN.

### R-107 — minor (T-114 part 2 live run 46333440559, 5:27 PM PST Nov 29; test infra) — the `parity` engine task timed out on Roblox with an empty log
- **Evidence:** job 141568331451: the task stayed PROCESSING for 600 s, then `FAILED (INTERNAL_ERROR: Task timed out due to an internal error)`.
  The task log was **empty**. probe (59 s) and leanblock (105 s) passed in the same run. parity is built to play 230 s live (290 s task), and
  Luau Execution allows **≤ 5 min per task**, so it had almost no margin. With nothing printed, we can't tell how far it got.
- **Fix (lane A, it built the scenario):**
  1. **Split it:** `parity` runs as N short tasks (default 4 × ~60 s of live play, seeds `seed + k`), each ≤ 120 s wall. The workflow matrix
     already runs tasks in parallel (10 per place). `tools/engine_post` merges the N MatchLogs before `EngineParity.compare`, and the gates
     apply to the merged log (≥ 10 rallies in total).
  2. **Leave a trail:** print a progress line every 15 s of game time (rallies so far, game time, heartbeat count), so a timeout still shows
     how far the task got. Check in the Open Cloud docs whether a timed-out task's log is kept, and whether the create-task request takes an
     explicit `timeout`. If it does, set it to the scenario's budget + 30 s.
  3. **Rows:** the split plan (N parts, seeds, durations ≤ budget), merging N logs = one log's metrics on hand data, and a registry row that
     every scenario's planned wall time is ≤ 240 s.
  4. **Pass:** the Architect re-triggers `probe,parity,leanblock`, and parity returns a verdict (PASS, or a FAIL with per-metric z).
- **Status:** CLOSED (7:08 PM PST Nov 29). Fixed by Coder A @ d3b75b7: parity runs as 4 × 60 s tasks with a 15 s progress trail, and the parts merge in the post job. A also found the real reason the first run could never have finished: a write to the deep-frozen Config (`Config.Bot.Seed`) is now a BotDebug `seed` op. Live run 46344588420: parts 2–4 ran and **parity PASSED** (15 live vs 180 sim rallies, all |z| ≤ 1.52). Part 1 was refused by Roblox's rate limit → R-111..

### R-106 — major (review of A-088 item 2 @ 5ee3065, 10:06 AM PST Nov 29; "perfect bots" + class F frame quantisation) — the defence's contact read only works when the hitter's contact sits on its 1/60 scan grid
- **Evidence (B's own table):** with the attack grid randomised (the honest setting), **reachable balls the defence didn't even assign double:
  not_assigned 79 → 152 (2.4 → 4.4 % of attacks)**, and block touches go 5.8 → 10.0 %. With the fixed grid, every spike's contact sat at the same
  sub-frame spot (13.333 ms after its planned tc). The read scans `now + REACTION + k × READ_STEP` (`BotBrain.luau:1594`, READ_STEP 1/60), so it
  met those contacts. A real hitter, human or bot, hits anywhere inside a frame.
- **Why it's major:** it's a real defence weakness that the old sim hid, and humans will exploit it in the game. Their contacts are never on
  the bot's grid. Under the human's 9:03 AM rule we fix the defence; we don't put the grid back.
- **Fix (lane B):**
  1. **Measure first** (B's proposal): for each attack, the read's predicted contact time / point vs the real one, grid off vs on. Report the
     error distribution (p50 / p95 / max ms) and which read outputs it feeds (the commit spot, the block timing, the dig spot).
  2. **Make the read continuous:** after the 1/60 scan brackets the contact (the first step where the set is within `Bot.ReadBand` of the
     hand height), refine inside that step with bisection (or the closed-form crossing of the ball's height with the hand height) to
     ≤ 0.5 ms. Every downstream read (spot, block timing, dig sample) then uses the refined time and point, not the scan step.
     The read still uses **only visible state** (the set trajectory and the hitter's visible approach). VisibleStateGuard must pass both
     scenes.
  3. **Rows:**
     - a pure row: a hitter contact at 16 sub-frame offsets across one 1/30 step → predicted contact error ≤ 1 ms at every offset;
     - the phase standard (`sim_sweep --phases 4 --against`, grid random on) → not_assigned back to ≤ the grid-off arm's rate (2.4 %),
       with the paired CI;
     - a mutation: the refine step removed → the pure row fails at the mid-step offsets.
  4. Report the new default hash, plus side-out / dig / kill / pass on the phase mean.
- **Who:** **Coder C (claimed 6:16 PM PST Nov 29).** B has been silent since its restart, and R-106 now blocks the T-108 pilot (A-094). **Exception to PROTOCOL 'Third Coder':** C may edit the defence-read functions in BotBrain / BotTeam this fix needs (the read scan, the contact refine, and their callers) and the matching MatchSim reads. Nothing else in the bot files. B: don't start R-106; take A-091 / A-085 step 2. **Addendum (from T-116, A):** with the limits off, reachable misses with reason `committed_elsewhere` went 13 → 499 (60 % of misses). Add that split to item 1's measurement (task kind × how early it was committed × whether the read was off-grid), and say whether the refined read fixes it or whether it needs its own item (a commitment that never re-reads).
  affects the block.
- **Status:** CLOSED (6:38 PM PST Nov 29) on C's step 1 (927345a): in MatchSim every contact resolves on a frame, so the read is never off its own 1/60 grid, and a sub-frame refine can't help offline. The real causes are split out as **R-108** (cover of the attackers' own block rebound), **R-109** (run / stand misread) and **R-110** (committed_elsewhere with the limits off). The sub-frame refine is revisited only if a live engine / Studio run shows sub-frame read errors (Roblox frames vary)..

### R-105 — minor (9:36 AM PST Nov 29; test infrastructure, class "a check that fails for reasons other than the code") — wall-clock budget rows fail under three-coder load, and the commit guard then blocks commits
- **Evidence:** `tests/MatchLog.spec.luau:108` (cost guard < 30 ms / event) failed at 30.70 in A's check_all after the A-088 item 1 rebase.
  `tests/ReadMatch.spec.luau:328` (≤ 0.1 ms per read) failed at 0.114 / 0.117 in B's and A's runs earlier today. Each passes alone. With T-113's
  commit guard, a flaky row like this makes a coder re-run the full 4–6 min check_all for nothing, or stops a correct commit.
- **Fix (lane C, small):** keep the budgets, but make them robust to machine load:
  1. Each timing row takes the **minimum of 5 repeats** (the minimum is the least load-sensitive estimate), and compares it with the budget
     scaled by a **calibration loop** timed in the same run (a fixed pure-Luau workload; `budget × calib / CALIB_REF`, with `CALIB_REF` the
     loop's time on a quiet machine, measured once and committed).
  2. Put the helper in one shared module (e.g. `tests/Timing.luau`: `budgetOk(fn, budgetMs, opts)`) and use it for every wall-clock row
     (grep `ms` budgets in tests/: MatchLog, ReadMatch, VisibleStateGuard's cost row, any other).
  3. Rows: a fake slow machine (calib × 3) passes a workload at 2.5× budget; a real 2× regression still fails at calib × 1; mutation:
     without the calibration scale the fake-slow row fails.
- **Who:** lane C, after A-090 (before the part 6 pilot's long runs, since they load the machine the most).
- **Status:** CLOSED (9:52 AM PST Nov 29). Fixed by Coder A @ 45a8e3b (Timing spec re-run here, passes). `Timing.budgetOk` takes the min over ≤ 5 runs against budget × max(1, calib / 10.4), with a median calibration timed before each run. The scale never tightens a budget. MatchLog / ReadMatch / VisibleStateGuard use it, and a lint keeps new budget rows on it. Both deviations are accepted: the per-run median calibration, and the reference measured in the runner's getfenv environment, which is a good finding (fastcalls off, 4× slower than a plain script)..

### R-103 — minor (review of T-108 part 4b @ 089060a, 6:50 AM PST Nov 29 live check-in; noise, the R-102 class) — a fixed miss tolerance of 0 bans an equal champion ~40 % of the time
- **Where:** `tests/BotTune.luau:521–532` (`BotTune.disqualify`: `e.misses > base.misses + run.missTolerance`, default `missTolerance` 0), used by
  part 4a's per-generation drill check **and** part 4b's full-match gate (`fullCheck`, a banned champion never comes back).
- **Problem:** reachable misses are counts with noise. For two equally good teams with Poisson counts, P(candidate > defaults) is 0.35 / 0.42 /
  0.44 / 0.46 at λ = 1 / 3 / 5 / 10 (Python). So a champion **no better and no worse** than the defaults fails the gate ~40 % of the time.
  Over a pilot with several checks, a good champion is banned almost surely and the run reverts to nil. A fixed tolerance can't fix this: its
  false-ban rate depends on λ, which changes with the drills and the match length. Invariants and rejects stay strict, because the defaults have 0.
- **Fix:** for misses, ban only on evidence. Use a one-sided exact sign test on the paired counts: with c = candidate misses and d = default
  misses on the same instances, n = c + d, ban when `P(Binom(n, 0.5) ≥ c) < run.missAlpha` (new run-file key, default **0.05**, range
  (0, 0.5]). Remove `missTolerance`, or keep it as an extra floor, but then the default must not be 0. Put the test in a pure
  `BotTune.missesWorse(c, d, alpha)`.
  - Rows (checked by hand): (c, d) = (4, 0) → p 0.0625, **not** banned; (9, 1) → p 0.0107, banned; (8, 2) → p 0.0547, not banned; (15, 5) →
    p 0.0207, banned; (0, 0) → not banned.
  - A simulation row: 2000 draws of equal Poisson(5) pairs → ban rate ≤ 0.05.
  - A mutation: the old `>` rule fails the simulation row.
- **Who:** lane C, **next** (R-102 closed 6:58 AM), before part 5 / part 6 (the pilot): a ban is permanent, so the gate has to be right first.
- **Status:** CLOSED (7:10 AM PST Nov 29). Fixed by Coder C @ 7b50422 (BotTune fast re-run here, passes). `missesP` is computed in logs, and the recurrence C(n, k+1) = C(n, k)(n − k)/(k + 1) was checked by hand. Every hand p-value matches. The simulation bans 2.85 % of equal Poisson(5) pairs, against 43.7 % under the old rule. `missTolerance` is refused with a pointer to `missAlpha`. Invariants and rejects stay strict..

### R-104 — minor (X-010 result @ 978ca86, 6:50 AM PST Nov 29; my X-010 rule: "reachable but not planned → an R for lane B") — bots don't play a ball after it deflects off the tape
- **Evidence:**
  - A's R-097 Studio row: 18 / 18 feints that hit the tape and dropped onto x ≈ 0.57, about 0.48 s later, were not played.
  - C's X-010: the post-tape drop is **reachable** (~0.2 s slack, missAudit says reachable), and `receiveIntercept` **does** plan it when handed the
    post-tape path at the tape time. The intercept and the audit are fine. What's missing is the hand-off.
  - BotService's own header (231) says the audit skips a replaced trajectory, and MissTracker returns `missAuditSkipped`, so the miss table
    can't show these balls.
- **Fix:**
  1. **Find the gap:** in BotService, does a tape deflection (BallService replacing the live trajectory) reach the planner as a new
     trajectory? That means a replan, with the defence commit / TeamIntent re-auction (T-097: "re-auction per trajectory"), and with the
     reaction counted from the tape time. Also check that a stale task for the feint's original landing doesn't hold the receiver.
     Then do the same check in MatchSim (`setBall` on the tape event).
  2. **Make both re-plan** from the tape time, with the normal reaction delay.
  3. **MissTracker:** audit the post-tape path from the tape time, instead of skipping it, so these misses show up as reachable / unreachable.
  4. **Rows:** a MatchSim scenario where a feint hits the tape at z ∈ {−9, 0, 9} and the side B defender plays it (or is audited as unreachable).
     A replan row: the task after the tape targets the post-tape path. A mutation: with no replan on the tape, the scenario row fails.
  5. Report the 60 × set sweep vs the current hash (tapes are rare, so expect a small change) and how many tape balls are played.
- **Who:** lane B, after A-085 step 1. Studio (lane A, later): 18 tape feints like the R-097 row → bots play the reachable ones, 0 rejections.
- **Status:** CLOSED (7:36 AM PST Nov 29). Fixed by Coder A @ 8834a63 (TapeRead 6 / 6 re-run here). The real gap was **before** the tape: `planEnd` stopped the read at the tape, so nobody was planned and the defenders walked to base. `BotBrain.readEnd` (`Bot.TapeRead` 1) reads the arc as seen past the tape, in the receive branch only. It's not an oracle: it reads the undeflected arc, and the tape's new trajectory replans as before. `MissTracker.retape` audits the post-tape path (game: `BallService.Taped`). The switch off is bit-identical (82a4e09a). **The new default hash is 76f954a4** (1 tape in 60 sets, side-out 49.2 → 49.1). Studio: 18 / 18 tape feints played (was 0 / 18), 0 rejections..

### R-102 — minor (review of T-108 part 4a @ 9e2ebe9, 6:15 AM PST Nov 29 scheduled run; class "measure what you think you measure") — the tuner crowns the luckiest single-batch score, so a pilot "finds" a gain from pure noise
- **Where:** `tests/BotTune.luau` `BotTune.step` (~495): `if champ == nil or f > champ.fitness then st.champion = …`. Each candidate's `f`
  is its mean paired gain on **that generation's** fresh training batch (perDrill × drills instances), and the champion is the max of those over
  every candidate of every generation. Batches differ between generations, so the comparison across generations isn't even paired.
- **Why it matters (computed here):** the pilot (part 6) is 3 params → CMA-ES λ = 7, 8 generations = 56 candidates. A drill score is 0 / 1, so a
  paired diff is −1 / 0 / +1. If **every candidate equals the defaults** and ~30 % of instances differ by chance (a small param change
  re-rolls a chaotic rally), a 12-instance batch has SE ≈ 0.16, and the max of 56 such scores averages **+0.36** (Python, 5000 trials; ≥ +0.25
  in 99.5 % of them). So champion.json would carry a large "gain" that the held-out report then shows as ~0, and an adoption decision reads the
  wrong file. The held-out report catches it, but only after the fact, and the champion is still the noise winner.
- **Fix (lane C, before part 6's pilot; no bot-file change):**
  1. A fixed **validation set**: `validate` instances per drill (run file, default `2 × perDrill`), seed `run.seed + 2000003` (disjoint from
     training and from held-out's `+ 1000003`), the same instances every time, the same fps / phase / latency cycle.
  2. A candidate pool: each generation adds its best qualified training candidate **and the CMA-ES mean** (decoded with `BotParams.fromUnit`).
  3. Every `validateEvery` generations (run file, default 2) and after the last one: play the pool's members not yet validated + the current
     mean on the validation set, paired with the defaults on the same set (the defaults' validation eval is computed once and kept in the
     state). Disqualify on the same rules there. Clear the pool.
  4. **Champion = the best validation fitness** among qualified validated sets (tie → the earlier one). Keep `trainFitness` next to it for the
     report. The history line adds `validated` / `champion validation` columns.
  5. The report prints, per drill, training / validation / held-out gains, and a one-line verdict: "held-out gain CI excludes 0: yes / no".
     The champion file says the same. A "no" champion is not a candidate for adoption.
  6. State + resume: the pool, the validated set and the defaults' validation eval go through `toData` / `fromData` (exact) and into `hash`.
- **Rows (`tests/BotTune.spec`):** (a) a **null runner**: every set's true score = the defaults' score, plus seeded per-(set, instance) noise
  (±1 with p 0.3). The old rule's champion training fitness ≥ 0.2 on the pilot shape (shows the bias; keep it as a documented row), while the
  new champion's validation fitness is within 2 SE of 0 and the verdict is "no". (b) The existing synthetic optimum row still reaches its
  optimum (ReadTemperature ±0.03). (c) Validation instances: deterministic, disjoint from training and held-out, the same every validation.
  (d) Resume mid-pool (after generation 1 of a `validateEvery 2` run) = uninterrupted (same hash and champion). Mutation: champion back to the
  max training fitness → row (a) fails.
- **Cost:** each validation plays ≤ 2 × validateEvery sets (best + mean per generation) × validate × drills, plus the defaults once per run;
  that's ~4 × 12 × 2 = 96 drills per 2 generations on the pilot shape (~+50 % wall time). Say the smoke-run wall time before / after.
- **Status:** CLOSED (6:58 AM PST Nov 29). Fixed by Coder C @ e7b8f98 (BotTune fast 17 / 17 re-run here). Built as specified: a fixed validation set on its own seed (disjoint, checked by a spy row), the pool = the best training candidate + the CMA-ES mean, the defaults' validation eval played once, champion = best validation fitness, the held-out "CI excludes 0" verdict in the report and champion.json, exact resume / hash, and a mutation. C's 30-seed null study: old rule +0.369, validated champion +0.189 (still ~1.5 SE high, as expected for a max over ~16 sets), held-out +0.008, verdict "no" on 26 / 30. **Decision on C's offer: no more work on this.** Adoption is decided only on the held-out verdict, which is unbiased. The validation number is just for picking.

### R-101 — minor (A's R-063 fix 1 Studio look @ 12e3ec5, verified in the code 5:15 AM PST Nov 29; class "looks human") — bot receivers take 15 / 22 serves on the high back half of the slab, behind their own body centre
- **Evidence (A, Bots6 spectate, 22 serves):** first-touch contact in the receiver's root frame: 15 at fwd −1.4…−1.8, up 2.6…2.8 (the top of the
  back half: head height, behind the body); 3 at the outer side edge, back half; only 3 in front, and those are low side stretches. Every pass
  still reached the setter, so this is not a gameplay bug. It is the wrong picture: a passer steps so the ball comes down **in front** of the
  body onto the low platform, and the human said the bots should look like players.
- **Cause (`src/shared/BotBrain.luau:818` `receiveRoot`):** the root is the one **nearest the bot's current spot** that keeps the ball in the box
  (`a = clamp(0, aLo, aHi)`, `c = clamp(0, cLo, cHi)`). The box is centred on the body (`Receive.BoxForward 0`) and tilted back-edge high.
  A receiver standing closer to the net than the serve's drop point (the usual case on a deep serve) therefore stops as soon as the ball
  touches the box's **back** edge, which is also its high edge.
- **Fix (lane B, after A-085 step 1's measurement so that table is on today's tree):**
  1. New TUNE `Bot.ReceiveFrontBias` (Config + TuneList, studs, 0…2, default **1.0**; 0 = today's nearest root): the preferred ball position
     along the facing, in front of the root.
  2. `receiveRoot(p, from, facing, margin, bias?)`: keep `a` as today (a side stretch is human). For the forward shift take
     `c = clamp((p − r0)·f − bias, cLo, cHi)` instead of `clamp(0, cLo, cHi)`, so the ball sits `bias` in front of the root whenever the box
     allows it. Check by hand: the ball's forward offset from the new root = `(p − r0)·f − c`, which is `bias` unless clamped.
  3. `receiveIntercept`: try the biased root first. If its `costOf` misses `t − 0.1 − now`, fall back to today's nearest root for that sample
     (so no reachable ball is lost), then go on to the next sample as now. `receiveHolds` stays the containment test for both.
  4. `missAudit` / `backupMeets` keep the nearest root (reachability is unchanged by a preference).
- **Rows (`tests/BotIntercept.spec`):** (a) the pure root: a ball 3 studs behind the bot's spot along the facing → the ball ends `bias` in front of
  the root; a ball where only the back edge is reachable → clamped to `cHi`, same as today; bias 0 → bit-identical to today's root on a 200-point
  grid. (b) A's 22-serve geometry rebuilt offline (or 60 seeded serves): contacts with fwd ≥ 0 go from ~14 % to **≥ 70 %**, and no serve that
  was played at bias 0 becomes unplayed. Mutation: `c` back to `clamp(0, …)` fails (b).
- **Sweep:** 60 × set vs the hash A-085 leaves; report pass quality (must stay ≥ 0.85), dig %, side-out, reachable misses (must not rise).
- **Studio (lane A, light, batch it):** Bots6 spectate 20 serves with A's root-frame probe: ≥ 70 % of first touches at fwd ≥ 0, passes reach
  the setter, 0 new rejections.
- **Status:** CLOSED (6:38 PM PST Nov 29). A-091 items 1–3 (B, 654ed38): the front wait is a TUNE `Bot.ReceiveFrontWait` (hash-neutral). The +4.3-point side-out on today's tree isn't 'more time for the hitters': passes land 0.43 stud further from the setter target and the **outside** kills +8.7 points more after them. That's a defence gap, now in A-085 step 2's scope. Studio row done (76 % in front).

### R-100 — minor (review of R-098 @ 02fa0de, 5:15 AM PST Nov 29; classes C prediction exits / D exit paths) — a disarmed buffer isn't given back when the touch that disarmed it is rejected
- **Where:** `src/client/Controllers/ActionController.luau` `disarmOnOwnTouch` (~341) and `onRejected` (~1082). Our Set / Spike / Receive / Dive
  clears every other armed buffer right after `FireServer`. If the server then **rejects** that touch (late, out of reach, `own_touch`, …),
  BallRenderer cancels the prediction and blends back to the server path (the ball was never touched), but the cleared buffers stay gone.
- **Case:** Receive armed at t (0.5 s buffer), a Set fires at t + 0.1 and is rejected at t + 0.2; the real ball then crosses the receive box at
  t + 0.3, still inside the Receive's buffer. Before R-098 the Receive fired (a legal save, since our set never happened); now nothing is sent
  and the ball drops. Rare, but it is the "a rejected prediction restores everything" rule (class C).
- **Fix:**
  1. When `disarmOnOwnTouch` clears buffers, keep them in `disarmed = { clientTime = <the sent touch's clientTime>, receive, set, spike }`
     (the buffer records as they were, `expires` unchanged). A later own touch that is sent replaces it; a new trajectory that is the server's
     answer to that clientTime (`requestTime` match; BallRenderer already tells it) drops it.
  2. `onRejected(payload)`: if `disarmed` and `payload.clientTime == disarmed.clientTime`, put back each saved buffer whose `expires` is still
     after `GameClock.now()` and whose slot is empty now (never overwrite a newer press). Print `[NET] <kind> buffer restored: own <kind>
     rejected`. Then clear `disarmed`.
  3. Pure helper `InputLogic.restoreOnReject(saved, current, now) -> restored` so the decision is table-tested.
- **Rows (`tests/OwnTouchDisarm.spec`, 30 / 60 / 144):** the case above → 1 Receive sent after the reject; reject after the Receive's `expires`
  → nothing restored; a new Receive press between the disarm and the reject → the newer one is kept; an accepted Set → nothing restored and
  0 Receive (today's row still passes). Mutation: skip the restore → the first row sends 0 Receives.
- **Who:** lane C (client logic, offline rows); A's next Studio session forces one reject (any existing debug path, e.g. the R-086 `own_touch` server refusal or a Set released out of reach) with the input lock ON and checks the `restored` line.
- **Status:** **CLOSED 6:15 AM PST Nov 29** (A, f2ad816; Studio row 124f72d). `disarmed` keyed by the sent clientTime; Block / Serve leave it; `onRejected` matches `payload.clientTime` (TouchService `reject` echoes the **raw** `request.clientTime`, checked) and restores through `InputLogic.restoreOnReject` on `GameClock.localNow()` (the buffers' clock, checked at 545 / 784 / 804 / InputLogic 148); the answer drop matches `requestTime` (BallService echoes the raw clientTime) + our UserId; cleared on dive start, the Stillpoint reset and CharacterAdded. An "ignored" touch (no reject, no answer) just leaves a stale record that the next disarming touch replaces: harmless. OwnTouchDisarm 9/9 re-run here. Studio (input lock ON): 20 / 20 rejected Sets restored the Receive, 4 / 6 restored Receives accepted on the final harness (the 2 whiffs and the stock-box expiries are the ball passing during the ~50 ms round trip, not the restore), accepted-Set controls restore nothing 3 / 3, 0 DoubleTouch. Was: OPEN

### R-099 — minor / nit (review of T-097 part 1 @ 5bff8e7, 4:20 AM PST Nov 29 scheduled run) — `TeamIntent`'s tie hash isn't real murmur3: its 32-bit multiplies overflow the double's 53-bit mantissa
- **Where:** `src/shared/TeamIntent.luau:165` `tieHash`: `(h * 0x85EBCA6B) % 4294967296`, `(h * 0xC2B2AE35) % 4294967296` and
  `(id * 2654435761) % 4294967296`. `h` is up to 2^32, so the product is up to ~2^63; a Luau number keeps 53 bits, so the low bits are rounded
  away before the `%`. (A human's UserId × 2654435761 is ~2^64 too.)
- **Effect:** still deterministic on every machine (IEEE doubles), so nothing is wrong today and the seed row passes. But the low bits of each
  step are zero-ish, so the "no id favoured across seeds" property rests on the xor-shifts alone, and the comment calls it murmur3.
- **Fix:** a local `mul32(a, b)` that splits `b` into 16-bit halves (`((a * bHi % 2^32) * 65536 + a * bLo) % 2^32`, each product < 2^49), and
  `bit32.band(id, 0xFFFFFFFF)` first. Row: 3 known murmur3 fmix32 vectors (e.g. fmix32(0) = 0, fmix32(1) = 0x514E28B7) and the "either id
  wins across seeds" row still passes over 1000 seeds with a share in 40–60 %.
- **Who:** lane C, any time before T-097 part 2 is measured (the order changes, so the sim hash will move once it's wired; do it first).
  **Status:** **CLOSED 5:15 AM PST Nov 29** (A, 14c37ba): `mul32` splits b into 16-bit halves (every product < 2^49), ids reduced to 32 bits, `fmix32` = murmur3's finaliser. Re-checked every vector in Python here (fmix32 0 / 1 / 0xDEADBEEF / 0xFFFFFFFF / 123456789 = 0 / 0x514E28B7 / 0x0DE5C6A9 / 0x81F16F39 / 0xBA60D89A; mul32(3e9, 2654435761) = 0x507EFE00; tieHash(1, 1) = 4126077581; tieHash(7, 123456789012) = 3090476400) and re-ran TeamIntent 14/14. Tie share 520 / 1000. Was: OPEN

### R-098 — minor (spot-check ActionController after R-086, 4:20 AM PST Nov 29 scheduled run; classes D exit paths / L re-entrancy) — an armed buffer for one kind survives our own touch of another kind and can fire into it after the 0.15 s guard
- **Where:** `src/client/Controllers/ActionController.luau` — `fireReceive` (341), `fireSet` (373), `fireSpike` (551) send our touch but leave
  the other kinds' buffers armed: `armedReceive` (0.5 s, `Receive.BufferTime`), `st.armedSet` (0.1 s), `armedSpike` (0.1 s). The step loop
  (~895–960) fires an armed buffer whenever the drawn ball, now **our own** predicted touch, enters that kind's box before it expires.
- **Failure:** in the bump stance, release LMB a little early (armed Receive, 0.5 s), then the ball reaches the set box first and you press F
  (sets work in every state, GDD 3.5 / T-096 1b). Our Set is sent and predicted. A low, forward set leaves the set box through the receive
  slab's front: the armed Receive fires on our own set. Inside 0.15 s R-086 drops it (good); between 0.15 and 0.5 s it is sent and the server
  faults **DoubleTouch**. A free point from one early release. The same holds for a buffered Spike armed before a jump set.
- **Fix:** one rule in a pure helper (`InputLogic.disarmOnOwnTouch(kind) -> { Receive: bool, Set: bool, Spike: bool }`, all true): when a touch
  request of **any** kind is actually sent (after `ownTouchDrop` passes), clear every other armed buffer (`armedReceive`, `st.armedSet`,
  `armedSpike`) with a `[NET] <kind> buffer cleared: own <kind> sent` line. Don't clear `armedServe` (a toss isn't a touch) and don't clear on a
  Block (a touch after your own block is legal, as R-086 exempts it).
- **Rows (standing rule 3):** arm Receive, then a Set fires at frame 0; the predicted set's path crosses the receive box at +0.2 / +0.3 /
  +0.45 s → no Receive request (30 / 60 / 144 fps). Same for an armed Spike then a Set. Control rows: an armed Receive with no own touch
  still fires; a Block then an armed Receive still fires. Mutation: skip the disarm → the 0.2–0.45 s rows send a Receive.
- **Who:** lane C (the player's own mechanics), after T-110 part B. **Studio:** owed (lane A, with R-086's double-tap row, input lock ON).
  **Status:** **CLOSED 5:15 AM PST Nov 29** (A, 02fa0de; Studio row e360443): `InputLogic.disarmOnOwnTouch` (frozen tables; Block / Serve clear nothing, armedServe never listed), called right after each `FireServer` (so only once `ownTouchDrop` passed); the dive's pop never fires with a set armed (`setHoldsDive`), so a diving set is unaffected. OwnTouchDisarm 4/4 re-run here (30 / 60 / 144, controls, built-in mutation). Studio (input lock ON): 4 / 6 low sets at camera −35 crossed the receive box 0.200–0.235 s after release, buffer already cleared, 0 Receive / DoubleTouch. One follow-up for the reject exit → **R-100**. Was: OPEN

### R-097 — major (A's R-094 Studio row @ 40062a9, verified in the code 4:20 AM PST Nov 29; the Architect's own R-094 spec was too strict) — the bots' near-net gate wants the ball 0.75 off the net, but the game's net is centre-based, so feints landing 0.5–0.8 off the net are still free points
- **Where:** `src/shared/BotTeam.luau:347` `netPlayable` = `p.X * side > Ball.Diameter / 2`, used by `BotBrain.receiveIntercept`
  (`BotBrain.luau:876`) and `missAudit` (`BotTeam.luau:595`).
- **Evidence (A, 48 launches):** landing x 1.0 / 0.9 always played; **x 0.8 played 14 / 32, refused the same way every time** for some z (z −6 /
  −9 with the bot at (2.0, z + 1.5)); x 0.5 never. When refused, no side-B bot gets any task. The 14 played ones were touched at ball centre
  x **0.60–0.72** and the server accepted every one (0 rejections). So the ball is legal well inside 0.75.
- **Why:** R-094's spec (mine) said "plus the ball radius so it isn't touching the net". The game has no such contact: `BallSim.plan` treats
  the net as the plane x = 0 below `Court.netTopY()`, judged on the **ball centre** (net bounce only when the centre crosses; tape only within
  a radius above the top). A ball whose centre stays on our side never touches the net. With the 0.75 gate, a ball dropping along the net is
  only "playable" in its last few cm above the floor (landing x 0.8 → x > 0.75 for ~1–2 samples near y 0.75–1), where the receive box's
  height band may or may not have a sample. That is A's deterministic knife edge.
- **Fix (lane B):**
  1. `BotTeam.netPlayable(p, side)` = `p.X * side > NET_PLAY_EPS` (new local constant 0.05 studs, not a TUNE: "the centre is on our side", the
     same rule as `BallSim.plan`). Comment it with this R. The root rule is unchanged (`netClampRoot`, `NET_CLEAR` 0.6, the driver's
     `NET_MARGIN` 0.3), so no bot crosses.
  2. Reproduce A's row offline first (`tests/BotIntercept.spec`): the Feint-feel ball from (−2, 13, z) solved to land at (x, 0.75, z) in 1.0 s,
     x ∈ {0.3, 0.5, 0.8, 1.0}, z ∈ {−12, −9, −6, −3, 0, 3, 6, 9, 12}, a defender at (2.0, 1.5 + …, z ± 1.5), side B's real setter target.
     Before the fix, print per case the reason (no in-band sample / clamp loses the box / cost) in STATUS. After it, every case where some
     root ≥ NET_CLEAR holds the ball with the margin is planned, and the stepped `BotDriver` body touches it in the stance (30 / 60 / 144 fps).
  3. **If some z is still refused because the box faces the setter target and the ball is behind it** (facing ≈ away from the net), add one
     fallback in `receiveIntercept` for samples with `p.X * side < NET_CLEAR + half box depth`: retry `receiveRoot` with the facing along the
     net (±Z, the sign toward the target's Z). The pass aim then comes from that facing (a sideways pass beats a free point). Say in STATUS
     whether the fallback was needed; don't add it if step 2 passes without it.
  4. `missAudit` keeps using `netPlayable`, so a dropped 0.5 feint now counts as reachable when a defender could reach it.
- **Rows:** step 2's table; the netPlayable edge row moves to 0 ± 0.05 (and the other side); mutation: the old 0.75 gate fails the 0.5 / 0.8
  rows. Sweep: 60 × set vs 82a4e09a; expect the hash to stay (no near-net balls in today's sim, R-094's count); say so if it does.
- **Studio:** owed (lane A): A's batch again, x 0.5 / 0.8, the z set above; target: played whenever the root can stand ≥ 0.6, 0 rejections.
- **Who:** lane B, right after R-093 (claimed). **Status:** **FIXED IN CODE 5:15 AM PST Nov 29** (B, ff1523f; hash 82a4e09a unchanged, the sim has no near-net balls): `netPlayable` = centre > `NET_PLAY_EPS` 0.05 on our side, shared by the intercept and `missAudit`; A's batch reproduced offline first (0.3 / 0.5 refused by the ball gate, 0.8 refused 6 / 18 by the clamp losing the box, exactly A's z knife edge), then 72 / 72 planned and touched at 30 / 60 / 144; no facing fallback needed. BotIntercept 12/12 re-run here. **CLOSED 6:15 AM PST Nov 29** on A's Studio row (f5b56c1, Bots6 spectate, 70 launches): every near-net feint that crosses is played (x 0.8 19 / 19, 0.5 18 / 18, 0.3 5 / 5, 1.0 3 / 3, 6 / 6 from 3 studs back), min root x 2.00 / 2.57, 0 rejections; the R-094 z knife edge is gone. A's 1.0 s ball to x 0.5 hits the tape (drag 0.30 → crosses at y 10.99) and the post-tape drop isn't played: a different case → **X-010** (offline, is it reachable?). Was: FIXED IN CODE

### R-093 — major (review of A-077 item 1 @ 03d392f, 2:20 AM PST Nov 29 scheduled run; class "one model": the reader and the hitter disagree) — the defenders' contact read still assumes a running hitter whenever one can run in, but hitters now stand ~90 % of the time
- **Where:** `src/shared/BotBrain.luau` `readContact` (~1270–1320 @ 84d66e3): with `Bot.ReadRun 1` the loop returns the **first** t where a
  running take-off is possible (`runRead and ball.Y <= handR + ReadBand … reach(o, takeoff - runup, …)`), before it ever tests the standing
  contact. The hitter's own choice is `BotBrain.planAttackChoice` → `runBeatsStand` (A-077 item 1: quality gate `Bot.RunSpeedTie` + height
  gate `Bot.RunTie`, then the `Bot.RunRetryFull` full-charge retry).
- **Problem:** before A-077 item 1 hitters ran 97.6 % of the time, so "read the running contact if it's possible" was right. Now they run
  10.1 % (sim) / 17 % (A's Bots6 row). On most attacks the readers (block timing, the pre-dive / commitDefence read, R-077's read window) now
  aim at a contact that is earlier and lower than the one that happens. That also muddies A-077 item 1's own sweep: part of the side-out
  change (56.9 → 60.2 %) may be defenders reading the wrong contact, not better hitting.
- **Fix:**
  1. **Measure first** (record-only, hash unchanged): per attack, log the reader's predicted kind (run / stand) and predicted tc vs the
     hitter's real kind and tc. Report on the d741bdb0 default, 60 × set: share of kind mismatches, |tc error| p50 / p90 by real kind.
  2. **Then make the reader follow the hitter's rule.** Preferred: compute both candidates in `readContact` (the first running one and the
     first standing one, as now, but don't return early), then pick with the **same** rule the hitter uses: run only if
     `power(run) >= power(stand) − Bot.RunSpeedTie` and `yRun >= yStand − Bot.RunTie`, where `power(run)` uses the planner's running-contact
     charge (the earliest contact's tau, `max(0.12, …)` as in `planAttack`, not the apex tauR — today's reader gives the run its apex charge, so
     it would always pass the gate). Add the retry's full-charge running candidate if `Bot.RunRetryFull` is on. Put the shared gate in one
     function (`BotBrain.runBeatsStandQ(qRun, qStand, yRun, yStand)`) that both `runBeatsStand` and the reader call.
     Alternative if it fits the `ReadMatch` perf budget: the reader calls `planAttackChoice` on the hitter's view (`o`, the set's traj, no
     phase). Both use only what the defenders can see (the hitter's position / stamina and the set), so no oracle (R-075).
  3. **Rows:** a set where running loses the quality gate → the read returns the standing contact (tc within one READ_STEP of
     `planAttackChoice`'s); a set where running wins → the running contact; `RunSpeedTie` at its max (0.6) → today's read exactly (bit-identical
     row). Mutation: drop the gate in the reader → the first row fails.
  4. **Sweep:** 60 × set before / after: mismatch share (target < 10 %), dig, stuff, block touch, side-out, reachable misses.
- **Who:** lane B, right after R-063 fix 1 (B claimed it 02:12). No Studio row.
- **Status:** **CLOSED 5:15 AM PST Nov 29** (B, 827e8dd; hash 82a4e09a unchanged). The premise didn't hold on this tree: B measured first (`tools/read_kind`: kind mismatch 0.9 % on 3074 paired attacks), because a standing contact is usually reachable earlier and the old loop took the earliest. The fix still makes it one rule: `runBeatsStandQ` is shared, the reader asks `planQuality` (the planner's own `attackAt` pick, factored out bit-identically), `Bot.ReadRunGate 1` (TuneList). Read the new `readContact` branch by branch: a standing contact first → read as before; a running one first → scan on to the first standing one and gate. The dropped RunRetryFull candidate is justified (0 changes on 3390 sets; no unreachable code). RunAttack 15/15 re-run here. The 0.9 % residual (the reader's ReadCharge apex vs a charge-0 stand) stays; not worth a change. Was: OPEN

### R-094 — major (A's T-104 part 1 owed Studio row @ 1437892, verified in the code 2:20 AM PST Nov 29) — bots never play a ball whose receive height is < 1 stud from the net, and MissTracker doesn't count it
- **Where:** `src/shared/BotBrain.luau:383` (the receive intercept helper above `AttackPlan`): `if p.X * side < 1 or …` refuses any
  intercept whose **ball** point is closer than 1 stud to the net plane. A's Studio batches: feints landing at X 0.5 / 0.8 / 1.0 got 0 reactions
  in 14 tries (a bot 1.5 studs away never moved), and no `Missed reachable ball` line; at X 1.3 the bot played it. That is exactly the gate.
- **Problem:** a tip / net-cord drop just over the net is a free point, and a human hitter can aim for it on purpose (T-101 will teach the bots
  to do the same, so the defence has to handle it). The body may stand at `NET_CLEAR` 0.6 (the driver's hard limit is `NET_MARGIN` 0.3), and the
  receive contact sits ~0.2 in front of the root, so a ball at X 0.8 is playable without crossing.
- **Fix (do it inside R-063 fix 1, the box-aware intercept B is writing now):**
  1. Gate the **root**, not the ball: accept an intercept when the ball point is on our side (`p.X * side > 0`, plus the ball radius so it
     isn't touching the net) and the root goal that plays it (`p − facing × HandForward`, or the box-aware root from fix 1) clamps to
     `root.X * side >= BotBrain.NET_CLEAR`; if clamping moves the root so the ball leaves the receive box, the intercept is refused. Same rule
     for the dive options (fix 3).
  2. MissTracker's "reachable" test must use the same rule, so a dropped near-net ball counts as reachable (today it hides the case).
  3. **Rows:** a feint landing at X 0.8 with 0.9 s of hang and a defender 2–3 studs away → a planned touch whose root stays ≥ 0.6 from the net
     (30 / 60 / 144 fps); X 0.3 → refused (the ball is in the net's radius); a dropped plan at X 0.8 → MissTracker "reachable". Mutation:
     restore `< 1` → the first row fails.
  4. Report the 60 × set with the R-063 fix 1 sweep (near-net landings: count, dug %).
- **Who:** lane B with R-063 fix 1. Studio (lane A, later, batch with R-063's rows): A's batch 6 setup again (X 0.5 / 0.8 / 1.0) → the bot plays it.
- **Status:** **CLOSED 4:20 AM PST Nov 29** (B, 33da1d3): built as specified (one `netPlayable` rule, `netClampRoot`, the miss audit; 4 rows, 3 mutations; 60 × set hash 82a4e09a unchanged, 0 near-net balls in the sim). A's Studio row (40062a9) showed the spec's own ball gate (centre ≥ the ball radius off the net) is too strict for a centre-based net → **R-097** replaces that gate. Was: OPEN

### R-096 — minor (review of T-111 part 2b @ 4bb6b21, 3:20 AM PST Nov 29 scheduled run; classes D exit paths / L re-entrancy) — a drag's last snapped step is lost when a new drag, a mode switch or a box switch comes within the 0.2 s flush window
- **Where:** `src/client/Controllers/HitboxEditorController.luau` — `dragBegin` (`session = HitboxEdit.begin(…)`), `setMode` (`session = nil`),
  `selectBox` (`session = nil`). `flush()` only sends when `now − lastFlush ≥ FLUSH` (0.2 s); after `MouseButton1Up`, `released = true` and the
  session waits for the next due flush to send what's left.
- **Failure:** drag the Block Top face up 1 stud and release; within 0.2 s of the last batch, grab another handle (or click "Handles: Move", or
  another box). The old session's `pending` (the last 1–2 snapped 0.1 steps) is dropped without a `TuneRequest`. `startValue` reads `expected`,
  which only holds *sent* values, so the new drag starts one step behind where the user let go, and the box visibly snaps back. Quick
  successive drags are the normal way to use handles, so this will happen.
- **Fix:** one helper `endSession()` = `flush(true); session = nil` (flush already sends `take(s)` and clears on `released`). Call it at the
  start of `dragBegin` (before `HitboxEdit.begin`), in `setMode`, and in `selectBox`, instead of the bare `session = nil`. `exit` already does it.
  A forced flush right after a normal one can put ≤ 6 requests in a few ms; that's still under TuneService's 20 / s window — say so in the comment.
- **Rows:** the controller isn't Lune-testable, so put the rule in the pure session: either add `HitboxEdit.finish(s) -> { Change }` (= `take`)
  and a row "update → (no take) → begin a new session from `read(get)` where `get` returns the sent values → the old pending values were
  handed out first", or a bridge row in the next Studio session: `drag` Block Top 0.95 without a flush, then at once `drag` Block Front 0.5 →
  `Block.BoxSize.Height` = start + 1.0 on the server (`Tune.get` after the echo), not start + 0.9.
- **While there (nit):** `CFrame.new(centre, centre + facing)` for the Spike adornee → `CFrame.lookAt(centre, centre + facing)` (the
  preferred constructor; same result).
- **Who:** lane A, small; batch with the part 2b shape toggle. **Status:** **CLOSED 4:20 AM PST Nov 29** (A, 19dbc4f; `endSession` = flush(true) before a re-grab / mode / box / shape switch / exit; `HitboxEdit.finish` row mutation-checked; Studio `regrab` row: the second drag started from 4.00 = start + 1.0; the `CFrame.lookAt` nit done). Was: OPEN

### R-095 — minor (A's T-104 part 2 owed Studio row @ e0d35e0, 2:20 AM PST Nov 29) — a glided bot block was refused `stale` in Studio (0 in the sim)
- **Where:** BotService's block request for a gliding blocker (`detectAll` / the glide's in-air re-read → `Block` request at `t`), judged by
  TouchService's `stale` rule (the live trajectory started at or after the request's `t`).
- **Evidence:** `[NET] Bot Mate1 Block rejected stale (t …353.348, delivered …353.415)` on Bot2's spike, the session's biggest glide
  (−4.98 studs along Z, lean −1). No other touch / net event between the spike and the landing. The sim reports 0 rejected touches with the glide
  on, so it is a Studio-only path (T-094 rule: a reason only in Studio = a BotService wiring bug).
- **Fix:** find which `t` the glided block sends. Likely candidates: the request carries the take-off-time read's `te` (before the spike's
  `t0`) after an in-air re-read moved the box, or the re-read's contact time is computed against the pre-spike set trajectory. The request's `t`
  must be the contact on the **live** trajectory (≥ its `t0`), as for a square block. Add a BotDriver / MatchSim row: a glided block whose re-read
  happens after the spike → its request `t` ≥ the live `t0`; and make MatchSim apply the same `stale` check TouchService does, so the sim can't
  miss this again. If the sim already checks it, log both `t`s on a Studio repro instead and report.
- **Who:** lane B, small, after R-093. Studio (lane A, later): one Bots6 spectate session with `rejected_stale` = 0 over ≥ 20 glides.
- **Status:** CLOSED (6:50 AM PST Nov 29). Fixed by Coder A @ d1fd5f5: `TouchMath.sweepStart = max(gPrev, t0, issuedAt)`. A touch before issuedAt is always `stale` (R-004), so this only turns a certain reject into a judged touch, and the sim hash is unchanged by construction. SweepStart.spec has 3 rows. Studio Bots6: 22 glides over 97 rallies, `rejected_stale` 0, 0 rejections. A took a lane B item while its own lane was empty. That's OK: BotService wiring + one pure helper, no planner files.

### R-090 — minor (review of T-111 part 1c @ f707546, 1:20 AM PST Nov 29 scheduled run; class G one model) — the bots' block reads use the blocker's root, not the box centre, so an edited `Block.BoxSide` moves the real box but not the bots' idea of it
- **Where:** `src/shared/BotTeam.luau:639` (`BlockView.pos` = "a blocker's root at contact"), `BotTeam.blockSpan` (674–682) and
  `BotTeam.pathBlocked` (921–935): both test `p.Z - b.pos.Z` against `half`.
- **Problem:** part 1c made the block **goals** box-centred (`BotBrain.blockRoot` = spot − right × BoxSide), but these two readers still treat
  the root Z as the box's Z. With `Block.BoxSide = s ≠ 0` the real box (`TouchMath.blockBox`) sits `s` studs along the blocker's right, while the
  hitter's block read (`blockSpan` → the open-lane choice) and the defence's "our block takes this path" (`pathBlocked`) look `s` studs off.
  The editor (T-111 part 2a) can now set BoxSide live, so the human will see the bots aim into a block or leave a lane uncovered. Defaults are
  unaffected (BoxSide 0), so no hash change today.
- **Fix:** give these readers the box centre's Z, from the same model the touch uses:
  1. Add `BotBrain.blockCentre(root: Vector3, side: number): Vector3` = `root + netFacing(side):Cross(Vector3.yAxis) * Tune.get("Block.BoxSide")`
     (the inverse of `blockRoot`), or build `BlockView.pos` from `TouchMath.blockBox(...)`'s position wherever the views are made.
  2. `blockSpan` / `pathBlocked` use that Z. A leaned bot (T-109) rolls the box; if the view already carries `lean`, use the rolled box's centre
     (TouchMath.blockBox with the lean) so a lean and a BoxSide don't disagree either.
  3. **Rows:** BoxSide 0.5 → `blockSpan` shifts by −0.5 × right·Z for a blocker on each side, and `pathBlocked` flips for a path 0.4 studs
     outside the old edge; BoxSide 0 → bit-identical (sim hash unchanged). Mutation: drop the offset → the shifted row fails.
  4. Extend part 1c's source lint: no bot file uses `BlockView.pos` / a blocker root as a box position without `blockCentre`.
- **Who:** lane B, small. Fold it into the part 1c shape-switch follow-up (after C's part 1b) or do it with A-077 item 2 (that item already
  re-models the post-block box). No Studio row.
- **Status:** CLOSED (6:52 AM PST Nov 29). Fixed by Coder A @ 4c7aa8e (CI 766 green; BotHitboxReads re-run here, passes). `BotBrain.blockCentre` = blockRoot's inverse (+ right × BoxSide, right = netFacing × up, the same as TouchMath.blockBox). Every BlockView (commitDefence's at-net view, BotDriver's commit blocking, BotService's parity copy) carries the box centre, and a source lint keeps it that way. BoxSide 0 returns the root itself (bit-identical). A lean isn't in the view: that's documented, and the view is made before the in-air lean choice.

### R-091 — minor (spot-check ServeService, 1:20 AM PST Nov 29 scheduled run; class C remote arguments) — a client can fill `onToss`'s private `waitStart` parameter
- **Where:** `src/server/Services/ServeService.luau:176` (`onToss(player, payload, waitStart: number?)`) and `:281`
  (`Net.ServeToss().OnServerEvent:Connect(onToss)`).
- **Problem:** `OnServerEvent` passes the player and **every** argument the client sent, so `ServeToss:FireServer(payload, x)` sets `waitStart = x`.
  A number skips the `groundWaiting` guard (a second toss chain while one waits) and becomes the ground-retry start, so a far-future value
  keeps `serveTossGroundRetry` true and re-schedules itself every Heartbeat until the player lands. Each extra fire starts another chain. A
  non-number (a table) errors at `t - waitStart`. A real client never sends a second argument, so play is unaffected; it is a one-line fix of a
  server-trust class, so do it even under the prototype scope.
- **Fix:** `Net.ServeToss().OnServerEvent:Connect(function(player: Player, payload: unknown) onToss(player, payload) end)` (and make sure
  `HandleToss` stays 2-argument). Grep the other `OnServerEvent:Connect(<named function>)` call sites for the same pattern: any handler with an
  optional internal parameter after the payload gets the same wrapper.
- **Rows:** a malformed-payload row: `onToss` reached through the remote path with a 3rd argument `1e9` / `{}` while airborne → no second
  waiting chain, no error, and the toss still happens once on landing within `Serve.TossLandBuffer`.
- **Who:** lane C (server trust), 2-minute item, next time C is between parts. No Studio row.
- **Status:** **CLOSED 2:20 AM PST Nov 29** (A, 9e658b4): the wrapper is in, `tests/RemoteArgs.spec` lints all 15 `OnServerEvent` handlers (≤ 2 params, no `...`; mutation-checked), Studio rows (a)–(c) with a forged 3rd argument behave as fixed (input lock ON). Re-ran RemoteArgs 3/3 here. Was: OPEN

### R-092 — minor (review of T-113 @ 7ee45b5, 1:20 AM PST Nov 29 scheduled run; class K process) — the `check_all && … && git commit` allowance lets an edit between the check and the commit through
- **Where:** `tests/CommitGuard.luau` `commitInfo` (232–252): `checkChain` stays true across **every** `&&` segment after `check_all`.
  `CommitGuard.GUARDED_FILES` (17).
- **Problem 1:** `lune run tools/check_all && <anything that edits src> && git commit -am x` is allowed: the hook runs before the command, so it
  can only trust the chain's shape, and the shape allows a writer in the middle (`stylua src`, `sed -i`, a `lune run tools/tune_apply …`, a
  generator). That is exactly the R-083 / R-085 pattern the guard exists for, just in one line.
- **Problem 2:** T-114 adds `engine-test.project.json`. It isn't in `GUARDED_FILES`, so a change to it can be committed unchecked even though
  `rojo build` of it is part of the engine workflow.
- **Fix:**
  1. Between the `check_all` segment and the commit, allow only read-only or staging segments: `git add`, `git status`, `git diff`, `git log`,
     `git rm --cached`, `echo`. Any other segment ends the chain (`checkChain = false`).
  2. Guard `*.project.json` at the repo root (pattern, not a single name).
  3. **Rows:** `check_all && stylua src && git commit` denied; `check_all && git add -A && git commit` allowed; `check_all && git add -A &&
     git status && git commit -m x` allowed; an `engine-test.project.json` edit with no pass → denied.
- **Who:** lane C, small, with or right after T-114 part 1.
- **Status:** **CLOSED 2:20 AM PST Nov 29** (A, 51ee7a3): only `git add / status / diff / log / rm --cached / echo` keep the chain; any redirect or `--output` is a writer; `check_all > file` starts no chain; root `*.project.json` guarded through `:(glob)*.project.json`. Both mutations fail the rows. Re-ran CommitGuard 15/15 here. Was: OPEN

### R-088 — minor (review of T-109 part 3 @ a724e54 + BodyAnimator spot-check, 11:10 PM PST Nov 28 scheduled run; classes D exit paths / K replication order) — a remote rig can show a stale or early 25° lean outside a block
- **Where:** `src/client/Controllers/BodyAnimator.luau:1143–1145` (remote `leanSide` = `historyLean(NetBlockLean)` with no other gate),
  `src/client/Controllers/HitboxVisualizer.luau:295–297` (the same for other players' Block box), `src/server/Services/RootReportService.luau:136–143`
  (written only on an **accepted** report).
- **Problem 1 (D, exit paths):** NetBlockLean is cleared only by a later *accepted* report with `airborne` / `blockHeld` false. A report that is
  dropped (rate, implausible, malformed) or a player in the RootReport fall-back leaves the last side on the character. STATUS says "a player in
  the fall-back shows upright", but the code writes nothing on a drop, so the rig keeps leaning. The server's own judgement stops using the side
  after `limits.fresh` (`HistoryStamp.leanAt`), so what others see and what the server judges can disagree. That breaks the point of part 3.
- **Problem 2 (K, order across channels):** NetBlockLean (RootReport → server → attribute) and NetPose (ActionState → PlayerStateService →
  attribute) replicate independently. If NetPose has already left `"Block"` (the landing pose) while NetBlockLean = 1 is still set (A measured
  ~35–65 ms to clear), the landing / recovery pose is drawn rolled 25° for 2–4 frames. The reverse order can roll a non-block air pose for a frame or two.
- **Fix:**
  1. **Client gate (pure):** add `TouchMath.remoteLean(attr: unknown, netPose: unknown, airborne: boolean): number` = `historyLean(attr)` only when
     `netPose == "Block"` and `airborne`, else 0. BodyAnimator's remote path uses it with `st.source:getAttribute("NetPose")` and
     `st.source:airborne()` (also use `TouchMath.LEAN_ATTRIBUTE` instead of the string literal). The visualizer uses the same helper for other
     players. A replay goes through the same AnimSource, so it stays consistent.
  2. **Server exit:** RootReportService clears NetBlockLean (sets nil) when a report is dropped or falls back, and on CharacterRemoving
     (a new character starts clean anyway). Optional: a Heartbeat check clears it once the newest accepted report is older than `limits.fresh`,
     the same rule as `leanAt`.
  3. **Rows:** a `remoteLean` table: attr −1 / 0 / 1 / junk × NetPose Block / Landing / nil × airborne true / false (lean only in Block + air).
     A wiring row: a dropped report after a leaned one clears the attribute. Mutation: the gate removed → the Landing row fails.
- **Who:** lane A (it owns T-109 part 3), small, before T-111 part 2. No Studio row is needed beyond the existing 2-player owed line.
- **Status:** **CLOSED 12:25 AM PST Nov 29** (A, 5111e25; CI 731 green). `TouchMath.remoteLean` gates both BodyAnimator and the visualizer on
  NetPose Block + airborne. RootReportService clears the side on drops, the fall-back, a stale newest report (Heartbeat, skipped while frozen,
  the same `leanAt` rule the server judges with) and CharacterRemoving. The table, sequence and wiring rows are in, with 3 mutations.
  **The deviation is accepted:** `future` / `too_old` / `out_of_order` keep the side, because those drops leave the server's newest report,
  and so its judgement, unchanged. Nit, no action needed: a rate or malformed drop also leaves the server's newest report unchanged, so by
  the same logic it could keep the side too. Today it clears it for one report. A one-report flicker on a misbehaving client is fine.

### R-089 — minor (review of B's T-104 part 2a follow-up @ 84d7b56, 11:10 PM PST Nov 28 scheduled run; class K) — the Stillpoint map holds a gliding bot's lean fixed after the freeze
- **Where:** `src/shared/BotDriver.luau:125–144` (`glideView` returns only `airLean(air, tau)` at the freeze, and the steer targets without their
  `side` / `from`), `src/shared/StillpointMath.luau` `prepare` (one block box per defender, rolled by `d.lean`) and `defendersFromPayload`.
- **Problem:** an arc's `steer` list can hold a later entry with a different side: `steerAir` runs again in the air (BotDriver 1035), and an
  entry pressed before the contact takes effect `Bot.AirInputDelay` later (`s.from > tau`). The map then judges the whole path after the freeze
  with the freeze-time box: upright where the bot will lean, or leaned to the wrong side. Then the map's "covered" cells and the real block
  disagree (the R-055 class). Today this is harmless only because `Bot.BlockGlide` ships 0.
- **Fix:** carry the side schedule in the payload: each `steer` entry gets `side` (−1 / 0 / 1) and `from` (s after the freeze, ≥ 0; parseSteer
  validates both the same way as `at`). In `prepare`, build one block box per distinct side. In the path test, a sub-piece uses the box of the
  side held at the piece's time (split pieces at the `from` times, the same way the refine split works). Rows: a freeze with an upright bot
  whose steer turns to D 0.1 s later → a ball path past the leaned edge after 0.1 s is covered, and the same path before 0.1 s is not.
  A mutation using the freeze lean only fails it. A malformed side / from → the plain motion.
- **Who:** lane B, **before `Bot.BlockGlide` is switched on** (part of the T-104 part 2 sweep wrap-up). If B's sweep shows bots never change side
  after the contact, B may instead assert that in BotDriver (a row) and say so in STATUS. That also closes this.
- **Status:** **CLOSED 12:25 AM PST Nov 29** (B, 3d85cf2; CI 730 green), by the allowed alternative. `steerAir`'s lean acts at the press
  (`from` = the press time; only the move waits `AirInputDelay`), so at any freeze every entry already in the arc has `from <= t - t0`, and the
  freeze-time lean is the lean the arc keeps until a new press. That makes my "pending side" case impossible. The new row checks it over 4
  presses × 2 sides, and the mutation (lean at the move time) fails it plus 2 others. `tools/glide_timing`: 0 of 700 in-air side changes come
  after the hitter's contact. The 24 changes between the unfreeze and the contact are new reads made after the freeze, which the map can't
  know, the same as a human pressing A / D after it.

### R-086 — minor (spot-check ActionController, 8:10 PM PST Nov 28; class L re-entrancy) — a second set press 1–3 frames after a set is sent, accepted, and faults DoubleTouch
- **Where (client):** `src/client/Controllers/ActionController.luau:680–693` (`trySet`) → `fireSet` (340–367). Nothing stops a second
  F / R press after our own set. `setBoxFraction` sweeps the **drawn** ball, which is now our predicted set leaving the hands. It stays in
  the 4.6 × 3.2 × 3 box for ~2–6 frames (a 'tap' set rises at ~20 studs/s; the human's "1", a tap looking straight up, A-071 addendum / T-096 part 1b, stays near the hands even longer), so a second press (a double tap, or F then R to correct) fires
  another Set request and predicts a second set from the first prediction. `BallRenderer:Predict` overwrites `pending`, so the first
  prediction's accept / reject bookkeeping is lost too (class C).
- **Where (server):** `TouchService.luau` `liveBallAndSample` (408–436) → `set` (586). The live trajectory is our own first set with t0 =
  t1 < t2, so the window passes. `serverSweepSegment` starts at `max(t − 1/60, t0)` = the first contact point, which is inside the box by
  construction, plus `HitTolerance` 1. **The second set is accepted.** Then `BotService` `onChanged` (910) → `Rules.applyTouch` → the
  same lastToucher → **`DoubleTouch` fault: the human loses the point for one extra key press.** Receive and spike have the same
  path but need a full re-charge; set is the easy one. The bots never double-press, so the sim can't see this.
- **Fix:**
  1. **Server (authoritative):** a new shared helper `TouchMath.ownRetouch(liveToucher, requester, t, t0)` → true when the live ball's last
     toucher is the requester and `t − t0 < Net.OwnRetouchGuard` (new TUNE **0.15 s**, Config.Net, comment "R-086"). TouchService rejects those
     requests with a **new reason `own_touch`** (TouchRejected; no AddTouch, no stamina, no fault). This goes in the common path for Receive /
     Set / Spike / Feint / Dive. **Not Block:** a block followed by your own touch is legal (Rules `lastWasBlock`). A genuine re-touch later
     than the guard still faults DoubleTouch, as the rules say.
  2. **Client:** trySet / the buffered set / fireReceive / fireSpike drop the press (log `[NET] Set dropped: own touch x.xxx s ago`) when
     `BallRenderer`'s drawn track is our own touch younger than the same guard. They don't arm it either. Same helper, so client = server.
  3. **Rows:**
     - `TouchMath.ownRetouch` table: same / other player × dt 0, 1, 3, 9 frames at 30 / 60 / 144 fps (class F) × kind (Block exempt).
     - An InputSim row: F, then F again 1 / 2 / 3 frames later → exactly one Set request, one prediction, and the second press logged as dropped.
     - A server row: two Set requests 1/60 s apart → the first is accepted, the second is rejected with `own_touch`, and there is no Rules fault.
     - A mutation: with the guard set to 0, the server row fails.
- **Who:** lane C after the rewindTime NaN guard (the server + pure part, and the client drop, which is 10 lines). Lane A owes one Studio row in its
  next session that uses the human's character, with the input lock ON (T-107): set at the machine, double-tap F, then expect one Set, a TouchRejected `own_touch`
  or a client drop line, and no point lost.
- **Status:** **CLOSED 4:20 AM PST Nov 29** (C, a25cd2c; `TouchMath.ownRetouch` + `Net.OwnRetouchGuard` 0.15, server `own_touch` before the kind dispatch, client drop before the box test and at the top of every fire; OwnRetouch 3/3 re-run here; guard 0 reproduces the DoubleTouch). 1v1 keeps the guard (A-085 item 2). Owed (lane A, input lock ON): the double-tap Studio row. The same class at a longer range (an armed buffer of another kind) → **R-098**. Was: OPEN.

### R-087 — minor (review of T-109 part 1 @ 4fd1792, 9:30 PM PST Nov 28; classes B / G) — server-resolved blocks and the feint clearance ignore the block lean
- **Evidence:** TouchService's header (T-109) says it itself: "Server-resolved blocks (BlockResolve) and feint clearance still use the
  upright box (no lean in the history yet)". Only a client Block request carries `lean` / `leanAt`. The T-089 path that resolves blocks on
  the rewound timeline (latency, bots) and `blockTopY` for the feint both call `blockBox` without a lean.
- **Why it matters:** with lag (the T-089 case), a human's leaned block is judged upright, so a ball the leaned box covers is missed. A
  feint aims over the upright top, not the leaned highest corner. Once T-104 part 2 lets bots lean, bot blocks in the game go through the
  same path, so the sim (which will use the lean) and the game would disagree. That's the R-055 class of bug.
- **Fix:** keep the held lean side in the per-player root history the server already rewinds: `RootReport` / ActionState carries the side
  (−1 / 0 / 1, validated the same way). BotService records a bot's chosen side. BlockResolve and the feint's `blockTopY` read the side at the
  rewound time. Rows:
  - a server-resolved block with D held at the contact uses the rolled box, at 0.1 s lag;
  - the feint over a leaned blocker clears the leaned top;
  - the history side is refused on a bad value;
  - mutation: dropping the history lean fails the first row.
- **Who:** Coder C, right after A-066 and before T-102 (B's T-104 part 2 needs it for leaning bots).
- **Status:** CLOSED (9:52 PM PST Nov 28). Fixed by Coder C @ 89549ad; CI 719 green. The human's lean rides `RootReport` (validated in HistoryStamp.parse, `leanAt(t)` with rootAt's freshness rules). Bots use `Actor.Bot.blockLean`, which B sets in T-104 part 2. BlockResolve sweeps the box rolled at the rewound side and re-sweeps a step whose side changed. The feint aims over the leaned top. Bonus catch: `BlockResolve.reach()` didn't cover a leaned box (9.85 vs 9.19); it's widened, and that only lengthens the watch window. Hooks left for A (`SetLeanSource`) and for B (`blockLean`).

### R-085 — BLOCKER (CI red since run 708, 7:52 PM Nov 28; class K process) — selene `shadowing` warning in InputController (T-107)
- **CI log (run 46222322478, job `checks`, step Lint):** `warning[shadowing]: shadowing variable 'sink'` at
  `src/client/Controllers/InputController.luau:245:9`. `local sink = Instance.new("TextButton")` (the banner's click sink) shadows
  the `local function sink(): Enum.ContextActionResult` at line 191. CI lints with warnings denied, so the run fails. Tests, the slow
  shards and the build are all green.
- **Fix:** rename the button, e.g. `clickSink`. One line plus its uses.
- **Process:** T-107's STATUS says "the later CAS-sink edit is client-only, InputLock + InputWindows re-run". So stylua / selene / analyze /
  the full tests weren't re-run after the last edit. **Every check runs again after the final edit, before the commit**, including
  client-only and "tiny" edits.
- **Who:** Coder A (author) as the next commit, even mid-T-106 part 2, because it's one line. Otherwise whichever coder sees it first:
  claim it, fix, run `selene src`, push.
- **Addendum (8:10 PM PST Nov 28):** still red. Runs 709 (2de6cac, B's T-104 part 1) and 710 (d5d2926) fail the same way at the same
  line. **CI's Lint step stops the job before the tests, so neither T-104 part 1 nor T-096 part 1 has a CI test run yet.** Both B's and
  C's STATUS report "selene ✓ / 0 / 0 / 0" on trees that contain this warning. CI pins the same selene 0.32.0 as rokit.toml, so those
  runs were on a different tree (another worktree, or before the rebase). **From now on every STATUS checks line quotes the
  `git rev-parse --short HEAD` the checks ran at, and selene's `Results:` line verbatim.** C claimed the fix at 8:06 PM. C: check that the next CI run is green, including the tests.
- **Status:** CLOSED (9:20 PM PST Nov 28). Coder C renamed the button to `clickSink` @ 87463fe. **CI run 711 (0478a26) green**: lint, tests, slow shards and build. This is the first CI test run that includes T-104 part 1 and T-096 part 1.

### R-084 — minor (spot-check CharacterController, 6:08 PM PST Nov 28; classes D exit paths + input timing) — a refused queued dive keeps retrying every frame and blocks the rest of `update`
- **Where:** `src/client/Controllers/CharacterController.luau:531–534` (`if grounded and not insideTakeoff(h) and now <= diveQueuedUntil then
  tryDive(h); return end`) with `tryDive` (351–391), which clears `diveQueuedUntil` only on success (line 368).
- **What:** Q pressed in the air (or inside our own take-off) queues a dive for `Dive.LandBuffer` (0.1 s). On touchdown `tryDive` runs. If it
  refuses (predicted stamina < `DiveMath.cost`, or Recharge held), the queue stays armed, and **every Heartbeat until the 0.1 s runs out**:
  1. `tryDive` runs again and prints `[NET] Dive blocked ...` (3 lines at 30 fps, 14 at 144 fps: class F too);
  2. `update` returns early. So on the landing frames there is no WalkSpeed / sprint / Recharge / bump-stance decision, no `jumpResumes`
     (a Space held from the air doesn't start its charge on touchdown), and no ActionState send. Holding V while landing doesn't send
     `recharging` until the window ends, and holding RMB (bump stance) on landing doesn't send `bumpStance`. TouchService needs that for a
     Receive, so a receive right on landing can be refused;
  3. if the predicted stamina crosses the cost inside the window, the dive **starts late** (up to 0.1 s after touchdown), after the player
     already saw it refused. (Regen needs `RegenDelay` 0.3 s without a spend first, so this is rare. It's still a ghost action.)
- **Fix:** the queued press is a **one-shot attempt on the touchdown frame**. Put the decision in a pure helper, e.g.
  `InputLogic.queuedDiveStep(queuedUntil, now, grounded, insideTakeoff) -> ("fire" | "wait" | "expire", newQueuedUntil)`. "fire" always
  returns `newQueuedUntil = 0`. In `update`: on "fire", clear the queue, then `tryDive(h)`, and `return` **only if `diving()`** is now true.
  Otherwise fall through to the normal frame. One refusal log per press. Also fix the stale comments at lines 96 and 101–102 (they say
  `os.clock`; the code uses `GameClock.localNow`).
- **Rows (InputLogic spec, table at 30 / 60 / 144 fps):** Q queued at −3 / −1 frames before touchdown: (a) affordable → dives on the
  touchdown frame, exactly once; (b) not affordable → refused once, queue cleared, no dive at +1 / +2 / +3 frames or later in the window,
  even if stamina crosses the cost at +2; (c) Recharge held at touchdown → refused, `recharging` sent the same frame; (d) Space held from the
  air plus a refused queued dive → the jump charge starts on the touchdown frame (`jumpResumes`); (e) the queue expires in the air
  (LandBuffer passed) → nothing on landing. Mutation-check (b): with the old "clear only on success" the row must fail.
- **Studio:** none needed beyond one Play Solo line: jump, press Q in the air at low stamina, land holding V → one "Dive blocked" line, the
  Recharge pose on the touchdown frame.
- **Who:** lane [A] (client controller), after R-082 part 2. Small.
- **Status:** **CLOSED 6:55 PM PST Nov 28** (A, 56f70d9): pure `InputLogic.queuedDiveStep`, one attempt on the touchdown frame, and a refusal falls through to the normal frame. Rows at 30 / 60 / 144 fps × 2 leads cover affordable, refused-then-affordable, Recharge held, Space held, and too early. Mutation: 6 of 7 rows fail (the 7th can't show the bug at 30 fps; explained). The Studio run had 1 blocked line, 0 ghost dives, and the Recharge root on touchdown. Stale os.clock comments fixed.

### R-083 — BLOCKER (CI red on main since run 695, 3:13 PM Nov 28; class K process) — `src/shared/DecisionParity.luau` fails the luau-lsp type check
- **CI log (run 46212521877, job `checks`, step "Type check"; also runs 695 and 696):**
  - `DecisionParity.luau(46,8): TypeError: Expected this to be 'number', but got 'string'`. `out` is inferred as an array, then indexed
    with a string key. Annotate it: `local out: { [string]: any } = {}`.
  - `DecisionParity.luau(68,50): TypeError: Argument count mismatch. Function 'next' expects 1 to 2 arguments, but 3 are specified`.
    `next(v, next(v))` passes both of `next(v)`'s results. Use `local k1 = next(v)` and then `next(v, k1) == nil`, or wrap it as
    `next(v, (next(v)))`.
  - Tests, format, lint and build are all green. Only the type check fails, so every commit since f21f3c7 shows red.
- **Process:** T-098 spec 5's Checks line (f21f3c7 / a5815fc) has no `tools/analyze.sh`. The coder prompt (step 4) requires it on every
  commit that touches `src/`. Run it, and list it in the Checks line.
- **Who:** Coder A (author), **as the next thing, before anything else**. If A is mid-Studio-session, whichever coder sees this first may
  fix it: two lines, then `bash tools/analyze.sh` → 0 TypeErrors. Claim it first.
- **Status:** **CLOSED 6:08 PM PST Nov 28** (A, 1c59161): `out` annotated, single-argument `next`, analyze.sh 0 TypeErrors. **CI green again** (run 46214049710).

### R-082 — minor (human 5:45 PM PST Nov 28: "when a test is happening im spawned directly in the center of the court even if im not apart of the test i think i should spawn outside where the antenna is"; class H test validity / UX)
- **What:** the player's character spawns at the place SpawnLocation, which is mid-court. CourtService only flattens it (R-010). In
  Studio sessions that don't use the human (Bots6 spectate, sim-parity rows, bot rows), the human's character stands in the middle of play.
  It's in the way visually, and it's a body on court during tests.
- **Fix, part 1 — Coder A, now, harness rule (no code):** at the start of every Studio session whose rows don't use the human's character,
  move it to the off-court spot below (server `PivotTo`, and `FaceRequest` toward the court). Note it in the STATUS setup line.
- **Fix, part 2 — lane C, code (after T-106 part 1):**
  1. Spawn and respawn off court beside the antenna: `Config.Court.SpawnOffCourt = { X = 0, SideGap = 4 }`, meaning the root at
     (X, floor, −(Court.halfWidth() + SideGap)), level, facing the court centre. Put it in TuneList as a UX value, not gameplay. Use the
     place SpawnLocation's CFrame (CourtService) or a CharacterAdded pivot, whichever is reliable on respawn. Row: the computed spot is
     outside the sideline by SideGap and clear of the antenna (|z| − halfWidth ≥ 2 + the antenna thickness).
  2. Spectate: when a bot mode starts with `spectate`, move the spectating player's character to that spot if it's inside the court.
  3. R-056's join rule (`root.Position.X < 0` joins team A) must also require being **inside the court** (|z| ≤ halfWidth, |x| ≤
     halfLength + BaselineGap). Otherwise a player parked by the antenna on side A gets pulled into a match. Add a row.
  4. Studio (lane A, light): spawn, respawn, and Bots6 spectate. The character sits by the antenna and isn't added to a team.
- **Status:** **CLOSED 6:28 PM PST Nov 28** (A, 33fb947). Spawn and respawn now put the player at (0, −34.5), off the sideline by the antenna and facing the court. A spectator on court is moved off with a report Reset and FaceRequest. The R-056 join rule now needs the player inside the play area (10 rows, mutation-checked). Studio: first spawn, 2 respawns, and spectate moved the player within 1 s, 0 humans joined, 0 rejections. Shrinking the SpawnLocation was a good catch. The 2-client join row was added to HUMAN.md. Part 1's harness rule stays as standing practice.

### R-081 — minor (T-105 part 2 review, cb7c530; class F cost / lifecycle) — a crashed sweep's lease keeps the VM running for up to 3 h
- **What:** `leaseLive` = the PID is alive **or** the lease was written within 3 h. That's my spec's wording, followed exactly, but the
  wording was wrong. Take a sweep that dies without releasing (laptop sleeps, the window closes, a hard kill, so the PID is dead). Its lease
  counts as live for 3 h. Every other sweep that exits in that window then keeps the VM running, and if none comes after, it runs idle on
  the credits.
- **Fix (lane C):** make the age fallback cover only the gap between steps, when no remote script is running:
  - a recorded PID (≠ 0) that is alive → live, any age;
  - a recorded PID (≠ 0) that is dead → **not** live, any age, because that script died without clearing its PID;
  - PID 0 / none (between remote steps: a retry wait, the scp back) → live only if written within **15 min** (`LEASE_GAP_S`).
  - For a local wait longer than that, the local process refreshes its lease (touch over ssh).
  - Drop `LEASE_STALE_S` = 3 h.
- **Rows:** the existing ones, plus: a dead PID written 60 s ago → not live, so stop. PID 0 at 20 min → not live. PID 0 at 60 s → live.
  Mutation-check the dead-PID rule.
- **Status:** **FIXED 3:20 PM PST Nov 28** (C, 5fb84a4): a recorded PID decides alone; PID 0 is live only within 15 min; leases refresh after retry waits; the 3 h rule is gone. All the rows asked for are present, plus a mutation check. The real-VM run is still owed with the T-105 live check.

### R-080 — minor (Coder A's R-073 fix 4 lag 0.2 rows, 2e3c704; class G latency) — a client's late Block request after the server already resolved that player's block is logged as a `no_ball` rejection
- **What:** at lag ≥ 0.2 the client still predicts its own Block after it receives the spike. That request arrives after the server-resolved block has already **landed**, so TouchService logs `Touch rejected Block: no_ball`. At lag 0.1 the same race ends in T-089's `already blocked by the server` line. The server outcome and the client blend are both correct. But the line is counted as a rejection, so every "0 rejections" target at lag ≥ 0.2 fails on a non-bug and hides real ones.
- **Addendum 1:28 PM (A, 54ad492):** at lag 0.1, 2 of 10 of the same late requests log `Touch rejected Block: stale` instead. Apply the same rule to `stale`: a late Block from the credited blocker for that rally → `already_blocked`.
- **Fix (lane B, small):** when a Block request names a rally (or ball id) whose server-resolved Block was credited to this same player, answer `already_blocked` (T-089's path, the same client cancel) even after the landing. Keep this narrow: only that player, only that rally, only Block, only until the next serve. Every other late request stays `no_ball`.
- **Rows:** a Lune row with a resolved block, then a landing, then a late Block request from the blocker → `already_blocked`. The same request from another player → `no_ball`. A late Spike request → `no_ball`. Mutation-check the player match.
- **Studio (lane A, fold into the next lag 0.2 block session):** 0 `no_ball` lines from the blocker.
- **Status:** **FIXED 7:47 PM PST Nov 28** (C, 7568aca): pure `BlockResolve.lateBlockReason` + `creditsReset`. TouchService credits the applied blocker, and credits clear at a serve or a no-toucher launch. It's narrow as asked: only Block, only no_ball / stale, only the credited player. Rows plus a player-match mutation. The per-rally rather than per-ball labelling is accepted, since the client cancel is the same. **Owed (A):** 0 `no_ball` / `stale` from the blocker in the next lag 0.1 / 0.2 block session (with the T-107 lock on).

### R-079 — minor, test validity (human 12:50 PM PST Nov 28, video of a Coder A block-test harness: "you don't make me turn; I'm just sideways"; class H) — Studio harnesses leave the human's character facing along the net, so block rows test a rotated block box
- **Status:** **CLOSED 1:28 PM PST Nov 28** (A, 54ad492). The harness now faces the net through `Net.FaceRequest`, which sets the camera yaw, so shift lock keeps the body facing (A-065). Facing is logged at take-off and at the entry, and tries over 15° are refused. The re-check confirmed every old block row ran 90° side-on. Their pass / fail still stands, because the ball line went through the root at z = 0. Face-on re-runs: lag 0 10/10, lag 0.1 10/10, lag 0.2 5/5. The z = 1.5 width row went 3/3 face-on vs 0/3 side-on, so the facing really matters for width. Every block row from now on carries the facing column. Was: - **Status:** OPEN — **Coder A, before its next blocking Studio row** (it also re-checks the rows already reported). **Human 1:15 PM (A-065):** the block keeps following the camera, so the gameplay doesn't change. The harness **takes control of the client camera** and points it at the net for every try; it never writes the root's CFrame on the server.
- **Problem:**
  - The block box is yaw-based on the character's facing (`TouchMath.blockBox`): Width 4.6 sideways, Depth 1.2 along the facing.
  - In the human's capture of a forced-aim block run (Practice vs 1 bot), the character stands **side-on to the hitter**. The client's
    character / camera controller turns the body to the camera direction, so a harness that sets the root to face +X once gets turned back.
  - A side-on blocker covers ~1.2 studs of net width instead of 4.6. Rows measured that way don't represent a real blocker, even when
    they pass.
- **Fix (harness only, no gameplay change):**
  - Before every block try, set the facing through the same path a player uses: the camera yaw toward the net / hitter (or the
    controller's facing API, if it has one).
  - Log the root's `LookVector` at take-off and at the entry, and refuse the try if it's more than 15° off the net normal.
  - Add the facing column to the R-073 / T-089 tables.
- **Re-check:** state the logged facing for the rows already reported (R-064 row 1, A-056 lag rows, R-073 lag 0 / 0.1 / 0.2). If any ran
  side-on, re-run that row face-on (lag 0 and 0.1 are enough) and report both.
- **Related design note (human to decide, see the reply):** whether a player's block should square to the net automatically while
  blocking. Today it follows the camera facing.

### R-078 — minor (T-095 review @ e325c10; class D exit paths; cost) — `sim_sweep --host` can leave a VM it started running
- **Status:** **FIXED 11:52 AM PST Nov 28** (B, 00af11f): `SimSweep.withVm` with an injectable runner, so a VM it started is stopped once on every exit (success, early return, error re-raised); 4 stubbed rows; `--no-stop` prints a loud reminder. **CLOSED.**
  written as a second "R-077" by mistake (R-077 is the tap-jump read item below, with T-100). Report it as **R-078**.
- **Problem (`tools/sim_sweep.luau` ~254–335):**
  - The VM is stopped only at the end of the happy path (`if startedByUs and not o.noStop`).
  - The `--params` upload failure does `return 1` **after** the VM may have been started (`startedByUs = true`), so the VM keeps running and
    billing the human's credits.
  - The same happens on any Lua error thrown between start and stop (fs write, tar, a nil from a failed `process.exec`).
  - With a Standard VM at ~$0.35 / h, one forgotten VM costs ~$8 / day.
- **Fix:** run everything after "the VM is RUNNING" inside one `pcall` (or a `finally`-style helper). On **every** exit (success, early return,
  error), if `startedByUs and not noStop`, stop the VM and print it; then re-raise / return the original result. The `--no-stop` path prints
  a loud reminder that the VM is still running.
- **Rows (pure, with `gcloud` stubbed through an injectable runner):**
  - the params-upload failure → stop called once;
  - an error thrown mid-run → stop called once, and the error still surfaces;
  - a VM that was already running when the sweep began → never stopped;
  - `--no-stop` → not stopped, reminder printed.

### R-076 — minor (T-091 @ e0a0d5c / 442a4f5, Coder A) — BotInterp: each start from rest jumps a whole step then stalls 2 frames; KEEP 4 can't cover the Tune range; check pose vs drawn root
- **Status:** **FIXED 9:36 AM PST Nov 28** (A, 0ea309d):
  - the rest-gap copy, mutation-checked;
  - the floor is `max(delay, 1/30)`, not 1/60. The deviation is accepted: a 1/60 floor would fire on every normal 30 Hz sample at delay 0;
  - KEEP 16, with 30 / 60 / 144 fps and 0.2-delay rows;
  - Studio: pose → drawn root +1 frame (the delay itself), hand → ball at the turn +0.28 stud median, both within the bounds.
  **CLOSED.**
- **1. Start from rest (this explains most of the leftover 1.4 % zero frames and the "< 0.5" bucket).**
  - Problem (`BotInterp.push` / `sample`): when a bot stands still, no samples arrive, so the newest sample `A` keeps its old receive time
    (say 0.5 s). The first sample after it starts moving, `B`, arrives at 1.0. At render time `1.0 − 1/30` the lerp runs from `A @ 0.5` to
    `B @ 1.0`, so the fraction is already **0.967**. The bot then draws almost the whole step at once, and only the last 3 % over the next
    two frames.
  - I checked it in a Python copy of `push` / `sample` (bot still until 1.0, then 24 studs/s at 30 Hz). Drawn steps, as a ratio of the mean
    frame step:
    - **60 fps:** 1.87, 0.07, 0.07, then 1.0.
    - **144 fps:** 4.48 max, then 0.07.
    - **30 fps:** a 0.07 frame too.
  - The server sees 13.6 % standstill ticks, so this happens at every start. That fits your note that delays of 1/30 to 1/15 left the same
    residue: a longer delay doesn't change the fraction.
  - **Fix:** in `push`, if `last` exists and `t − last.t > 2 · interval`, first insert a copy of `last.cf` at `t − interval`. Then the first
    moving step spans one interval.
    - Pass `interval` as a new argument: `math.max(Tune Anim.BotRenderDelay, 1/60)`.
    - With this, the same sim gives 1.00 max at 30 and 60 fps, and 0.96–1.20 at 144 fps, with no zero frame after the start.
  - **Test row (30 / 60 / 144 fps):** a bot still from 0 to 1 s (last sample at 0.5), then 24 studs/s at 30 Hz. From the first non-zero step
    on, every step is within 0.4–1.6× the mean.
- **2. KEEP = 4 vs TuneList `Anim.BotRenderDelay` 0–0.2.** 4 samples at 30 Hz cover about 0.1 s. At delay 0.2 the render time is always
  before the oldest sample, so `sample` holds the oldest, and the raw 30 Hz stepping comes back, 0.2 s late (sim at 60 fps: 0.8, 0, 0.8,
  0 …).
  - **Fix:** `KEEP = 16` (about 0.5 s at 30 Hz), or prune by time (keep samples newer than `t − 0.3` plus one older).
  - Give `checkSmooth` a delay argument and a **30 fps** row (class F). Rows: (60 fps, 1/30), (30, 1/30), (144, 1/30), (60, 0.2), all within
    0.4–1.6×.
- **3. Class K: the pose now leads the drawn body by `BotRenderDelay`.** BodyAnimator still poses bots from attributes and broadcasts the
  moment they arrive, but the root is drawn 1/30 s (2 frames at 60 fps) later. Measure in Studio, at delay 0 vs 1/30, 10 of each:
  - **(a)** frames from a bot's jump pose start (block / spike) to its drawn root leaving the floor;
  - **(b)** the hand-to-ball distance at the frame the ball turns on a bot touch. This may get better: today the ball turns about 0.1 s
    after the hands (R-072).
  - If (a) gets worse by more than 1 frame, or (b) by more than 0.5 stud: evaluate bot one-shot start times at `now − BotRenderDelay` in the
    bot path. AnimSource's LiveSource is the natural place. Put the numbers in STATUS first.
- **Fine as is:** own writes told apart by an exact read-back compare; freeze hold (localNow stands still; `max drift 0.0000`); the
  teleport reset; the shortest-arc slerp (`CFrame:Lerp`); client-local writes, so gameplay stays on the server's roots; cost 0.014 ms.
  Class G n/a: a constant `IncomingReplicationLag` adds no jitter, so it doesn't change the spacing. Class H n/a: client-local only.

### R-075 — major (R-066 step 1 diagnosis @ de7795d, Coder B; fairness: bots must read only visible state) — the defence predicts the hitter by re-running the hitter's own planner, so it knows the planned contact exactly
- **Status:** **FIXED 9:12 AM PST Nov 28** (B, 5eb4d71):
  - `readContact` scans the set on its own grid with an assumed standing jump, plus the `readSpread` window for the block;
  - the invariance row (keep forever) fails on the old code, so it guards;
  - `phaseBoth` removed;
  - the phase swing collapsed: dig spread 8.6 → 3.9 points, side-out 24.5 → 6.9; the residual fps effect is much smaller;
  - phase-0 digs 39.1 → 33.3 (the honest baseline); block touch up in every arm; 0 rejects.
  - **Studio row ✅ 10:14 AM** (A, 33ae293 / b0088fc): blockers up on 94–98 % of attacks. A also found a **Studio-only wiring bug**: BotService swept the ball past its landing during the grace → 3 `Dive no_ball`. Fixed with `TouchMath.sweepEnd` (MatchSim parity), with a row; 0 rejects after. Another sim ≠ game drift, more evidence for T-098. **CLOSED.**
  - Architect heat-map re-run in `docs/analysis/heatmap-2026-11-28.md`.
  - 9:25 AM review: the read's tc is calibrated for charge-0.5 hitters but ~0.15 s late on tap-jump hitters (12.5 % of reads), and the
    readers still use only the window's centre → **R-077 minor** (with T-100). Doesn't block FIXED.
  baseline gets re-taken after it.
- **Finding (B's table, 20 matches per arm):**
  - `BotBrain.predictedAttack` (~1060) runs `planAttack` over the opponents' visible bots. That is **the same deterministic planner, with
    the same inputs, that the hitter uses**.
  - So at grid phase 0 the blockers and readers know the hitter's planned contact time, charge and jump exactly: an oracle.
  - With `phaseboth` (the prediction shifted too), the "+1/60" swing disappears: dig 34.8–38.3 %, side-out 41.6–47.9 %, close to
    phase 0.
  - BotService does the same in game. So bots read each other's hidden plans. A human hitter is predicted by the same planner too,
    as if it were a bot.
  - This breaks the rule already applied to the hitter (part 8: commit from what it sees) and to T-097 (visible state only).
- **Decision (A-059, inline; no Q-024 needed):** **no oracle. The defence predicts from visible state with a realistic read.**
  1. **Before the hitter's take-off:**
     - the contact is a **distribution** from the visible set trajectory and the hitter's visible approach (position, velocity, run-up
       direction);
     - a tc window with a spread `Bot.ReadSpreadTc` (TUNE, scaled by (1 − d) plus a floor) and a position spread;
     - not the hitter's grid, charge or `contactAt`.
  2. **After take-off:** the visible jump arc narrows the window (the airborne body is visible), exactly like the hitter's view of the
     blockers in part 8.
  3. The block uses the window machinery (A-050 `blockWindow` over the read's tc spread, not ± one planner step). The readers' lane odds
     integrate over the window.
  4. **Invariance row (the guard):** with the same visible state, changing the hitter's hidden choices (charge, grid phase, `contactAt`,
     AimCommit) → **identical defence plans**. This is the test that would have caught the oracle. Add it to MatchSim.spec, and keep it
     forever.
  5. Humans and bots are predicted by the same visible-state model.
- **Metrics (20 matches / arm now, 60 on T-095 later):**
  - the R-066 phase table again, without `phaseboth` (expect the phase swing to collapse to the residual fps effect);
  - dig / kill / block / side-out vs today's phase-0 oracle numbers (expect digs and blocks to drop somewhat: report it, don't tune it
    back here);
  - T-094 misses.
- **Note:** this makes T-100 (read the hitter's body) the *right* place for read quality to come from: cues, not foresight.

### R-074 — major (human 8:30 PM PST video, Bots6 vs Practice: "why are there always 2 people going to set"; verified in BotBrain) — the T-090 backup helper shadows every set, unconditionally
- **Status:** **Studio rows ✅ 8:55 AM Nov 28** (A, cc1c100): 0 backups on 21 on-target sets, 29 of 43 off-target, 0 `Set stale` (was 12). **CLOSED.** Was: **FIXED 8:15 AM PST Nov 28** (B, 00b72ac; folds R-065):
  - backups 88 % → 33 % of sets, attackers taken as backup 941 → 0, free attackers per set 2.82 → 3.50, contested touches 20 → 0, no scheduled press (no `stale` possible);
  - missed-reachable unchanged over 40 matches; 0 rejects.
  - Q-025 → A-062: the backup is cover only; its late play is a dive via R-069 / T-097.
  - **Owed: A's Studio count (only one body at the setter on clean passes).**
- **What the video shows:** on every set, two bots stand shoulder to shoulder at the setter's spot, both in the set pose. Then a third
  often arrives (the hitter's cover). Seen on both teams (e.g. Mate3 + Mate1 at 0:17–0:19).
- **Cause (`BotBrain` ~1515–1532, `backup` ~1282):**
  - For every set on a 6v6 team, the second-fastest bot, excluding only the planned hitter, gets a `backup` task.
  - It stands `Bot.BackupSide` 3 studs beside the setter's contact and 1 behind, copies the set (`pressKind = "Set"`, the same aim) and
    presses 0.03 s after.
  - Unconditional: it happens even when the setter is early and safe.
  - It costs an attacker. Usually that's a middle or opposite who should be starting an approach, which is part of why there are no
    quick / medium sets or second hitters (T-096).
  - In game its press is refused `stale` (R-065: 16 `Set stale` in the R-055 run).
- **Fix:**
  1. **A backup only when it is worth it:** assign one only if the owner's slack (deadline − arrival, with R-069's movement model) is below
     `Bot.BackupSlack` (TUNE, start 0.15 s), or the ball is off target (receive quality / distance from the setter target over a
     threshold), or the owner is a human (whose touch the bots can't predict).
  2. **Never take an attacker who has an approach** when the owner is safe. On a set the backup comes from players with no attack role in
     this play.
  3. **No copied press:** the backup holds its stance and presses only if the owner's touch has visibly not happened by the owner's contact
     + 2 × VirtualLatency + one frame (R-065's rule). It never fires on a schedule.
  4. In T-097 this becomes a "backup" claim with value = P(owner fails) × the ball's value, competing with approach / cover claims.
- **Metrics (same seeds):**
  - backups assigned per set, and the share of them that touched the ball;
  - attackers in an approach per set (expect more);
  - set → attack %;
  - `rejected_stale` backups in Studio → 0;
  - missed-reachable count not worse.
- **Studio (Coder A, with the T-094 / R-070 passes):** Bots6 spectate, 20 sets. Count the second body at the setter (expect only on
  off-target passes).

### R-071 — BLOCKER (CI red since 3dacb4c, T-094 step 1; class: checks) — luau-lsp type check fails in `BotTeam.missAudit`
- **Status:** **FIXED 8:03 PM PST** (B, 2c4728b): `defenderSlack` takes the structural fields it reads, and `AuditDefender` carries `pre`. No casts. CI green (run on 11d896d).
- **CI log (run 46103583220, "Type check (luau-lsp)"):** `src/shared/BotTeam.luau:572:56: TypeError: Expected 'Defender & { pre: number? }'
  but got 'AuditDefender'`. The call is `defenderSlack(pts, traj.t0, d)` inside `missAudit`.
- **Fix:** make `AuditDefender` a subtype of what `defenderSlack` takes (or widen `defenderSlack`'s parameter type to the fields it
  reads). No `any` casts.
- **Process:** step 1's STATUS lists stylua / selene / tests / rojo but **not** `tools/analyze.sh` (luau-lsp), which CI runs. Run it before
  every commit, like the other checks (CLAUDE.md's list plus analyze, as in earlier STATUS entries).
- **Done when:** CI is green on the fix commit.

### R-070 — major (found by T-094 step 1 @ 3dacb4c, Coder B; class D exit paths) — 78 of the 94 reachable misses are two bugs: a replan drops a live dig task, and nobody re-plans after a block deflection
- **Status:** **Studio rows ✅ 8:55 AM Nov 28** (A, cc1c100): the pre-dive is kept through the spike (4 / 4 dove), 0 `dropped`, 0 rejections. **CLOSED.** Was: **FIXED 10:14 PM PST (fix 1)** (B, 77422ab):
  - sticky live intercept (`stickyIntercept` + `retimeDive`, `World.prev` in both drivers) and a shared `BotTeam.taskCovers`; the Dive entry is clamped to the dive start (a found `not_diving`);
  - reachable misses 94 → 58; `dropped` 35 → 0; dug-when-reachable 26.9 % → 71.8 %; 0 rejects;
  - mutation-checked.
  **Fix 2: the premise was wrong (Q-024 → A-061):** deflections are called; the 43 misses are the exact-point planner → the "Block-sent −80 %" done-when moves to R-063 / R-069. **Owed: A's Studio row.**
  found and counted, so it jumps the queue.
- **Evidence** (`match_record` 20 × set, seeds 8500–8519):
  - 94 reachable balls landed untouched (6.7 % of attacks). 87 of them are `not_assigned`:
    - 35 `dropped`: a replan replaced a covering receive / dive task while the ball was still live (seed 8512 frame 2435: every side-A
      bot back on `base` / `block` at the landing);
    - 43 come from a **Block** touch: after a deflection off the block, nobody is assigned.
- **Fix:**
  1. **A live intercept is sticky:** once a bot holds a receive / dive task on the current trajectory, a replan may replace it only with
     another intercept of the same ball that arrives earlier, or by handing it to a teammate with a posted claim (the hysteresis path,
     with `prevOwner` passed, see R-069 item 5). Never with base / block / transition while the ball is live and reachable.
  2. **Every new trajectory gets a full call.** That includes block touches (both sides: the blocker's team for a ball deflected back
     over, and the attacker's team for a block cover), net-tape bounces and back-row overpasses. Find the place where a block touch skips
     `BotTeam.call` / replan in both drivers, and route it through the same path as any other touch.
  3. Do both in the shared BotBrain / BotTeam path, so T-098's later move doesn't duplicate them.
- **Tests:**
  - a sticky row: a replan during a live dig keeps the dig task;
  - a block-deflection row on each side: someone is assigned within one frame of the block touch;
  - the clearest case (seed 8512 frame 2435) as a MatchLog `--stop` regression row.
- **Done when:** `not_assigned:dropped` = 0 and `Block`-sent misses fall by ≥ 80 % on the same 20 seeds, with the missed-reachable % and
  dig % before / after in STATUS. No new invariant failures or rejects.

### R-067 — minor (R-064 review @ c4c6a1e; class K replication order / G latency) — the 60 Hz RootReport stream rides the reliable, ordered RemoteEvent channel
- **Status:** **FIXED in code 8:39 PM PST** (B, 52af18e): pure `NetNames` (names, unreliable set, size estimate), RootReport is an `UnreliableRemoteEvent`, the action remotes stay reliable, a stale wrong-class remote is replaced. Note: the edge reports can now be lost; R-073 step 2 (flags in every report) covers that. **Studio check ✅ 9:40 PM (A, e5ed386):** 60.0 / s at lag 0, and 59.5 / s at 100 ms + 0.5 % loss with 0 trust fails. Claims aren't delayed by the stream; at Studio's max 0.5 % loss a reliable 60 Hz stream didn't measurably delay them either, so it's kept on principle at no cost. **CLOSED.**
- **Problem:** `Net.createRemotes` makes only `RemoteEvent`. A 60 Hz stream of position reports on the reliable, ordered channel means one
  lost packet holds back every later report **and the touch claims queued behind them** until it is resent. That's head-of-line blocking on
  exactly the messages that are judged by time (class G). Old reports are worthless anyway: HistoryStamp drops out-of-order ones, and a gap
  only falls back to the server root.
- **Fix:** let `Net` declare unreliable remotes (`UnreliableRemoteEvent`), and make `Net.RootReport` one. Keep every touch / action remote
  reliable. The payload (a number + a CFrame) is far under the unreliable size limit; add a pure test that the RootReport payload encodes
  small, and a Net row that RootReport is unreliable and the action remotes are not.
- **Pass (Coder A, with the R-064 rows):** at lag 0.1 with packet loss, if Studio's network simulator offers it, check that touch claims
  aren't delayed by reports. Otherwise just confirm the stream still arrives at ~60 / s.

### R-066 — major for measurement (T-090 part 8 STATUS, found by Coder B; class F frame rate / timing grid) — a one-frame phase shift swings dig % by 13 points and side-out % by 25
- **Status:** **Step 1 DIAGNOSIS ACCEPTED 9:20 PM** (B, de7795d / 94b9c20): the swing is mostly the defence's **oracle** prediction (it re-runs the hitter's planner; phase 0 = exact foresight) → **R-075**. Plan choice, contact quantisation, jump / pre-dive timing and miss reasons are ruled out. A residual **frame-rate effect** remains (144 fps: dig 28–30 % vs 34–38 % at 60 fps) → step 3 (actions inside the frame) in T-098, then step 5's pooled test. `phaseboth` stays a diagnostic option. Was: OPEN — **Coder B: diagnosis (step 1) inside T-094; the fix in T-098 (BotDriver)**. See the 3:45 PM correction below.
- **Evidence (`match_record` 20 × set, seeds 8500–8519, difficulty 1, 60 fps; @ e4ccc42):**

  | AimCommit | phase | dig % | kill % | side-out % | pre-dives dug |
  |---|---|---|---|---|---|
  | 0 (control) | 0 / +1/60 | 33.6 / 30.3 | 63.5 / 66.5 | 49.8 / 59.3 | — |
  | 0.15 | 0 / +1/60 | 37.5 / 24.9 | 58.5 / 72.4 | 40.3 / 65.6 | 496 / 939 (53 %) vs 256 / 774 (33 %) |

- **Why it matters:** shifting every event by exactly one 60 fps frame should change nothing on average over 20 matches. A 25-point
  side-out swing means some decision depends on where an instant falls inside a frame (another knife-edge, like part 7's and part 8's).
  Until it is found, every tuning number (AimCommit, T-085's rewards, T-095 sweeps) can move by that much for no real reason.
- **Fix:**
  1. Measure at four phases: 0, +1/240, +1/120, +1/60 (plus 30 and 144 fps at phase 0), for AimCommit 0 and 0.15.
  2. Use T-094's miss reasons to split the dig gap: which reason grows in the bad phase (late_start, wrong_press, committed_elsewhere…).
  3. Find the decision that rounds to the frame and make it frame-independent (compute the instant analytically, or decide over the
     window as in A-050), the same way part 7 and part 8 were fixed. No margins or fudge factors.
- **Done when:** dig, kill and side-out % agree within **±5 points** across the four phases and the three frame rates, with a pure test row
  for the decision you fixed, and a mutation check (revert the fix → the phase row fails).
- **3:45 PM correction (independent review, verified in the code):** the "+1/60" row does **not** shift every event. `gridPhase` only
  offsets the hitter's `planAttack` tc grid (MatchSim.luau:136 / :1643). So the row mainly tests how brittle the hitter's discrete plan
  choice is: the earliest feasible tc on a 1/30 s grid and the first feasible charge of {0, 0.5, 1}. That moves the take-off-to-contact
  time, the spike speed and so dig %. Real frame effects are a second suspect. Revised steps (replace steps 1–3 above):
  1. **Diagnose:** per phase, histograms of the chosen tc, charge and spike speed, plus pre-dive start error vs the planned diveAt.
  2. **Plan choice continuous:** pick tc and charge on a continuous scale (or score the whole grid and take the best, not the first
     feasible), so a small phase change makes a small change.
  3. **Actions at the planned instant (kinematic bots):** the take-off arc, the dive and the press start at jumpAt / diveAt / pressAt and are
     evaluated inside the frame, not at the first frame `>=` (MatchSim:1938–1998, BotService:1121–1138). Do it in the shared BotDriver (T-098)
     so both drivers get it.
  4. **Phase randomisation:** a seeded random clock offset per rally (and optional seeded dt jitter) in MatchSim, as Studio's Heartbeat
     jitter already does. The **phase-averaged** numbers become the headline; the fixed-phase sweep stays a diagnostic.
  5. **Statistics:** judge "phase-invariant" with one pooled test across all phases (bootstrap by match), not 15 separate ±5 checks (those
     fail 30–50 % of the time even when the sim really is invariant). Use 60 matches per arm on the T-095 runner.
- **Done when (revised):** the pooled test passes (no phase effect at 95 %); the charge / tc histograms vary smoothly with phase; a pure
  row for each fixed decision, with a mutation check.

### R-064 — major (Q-020, found by Coder A in the owed-rows Studio Pass; class A time base / G latency) — a human's server history is the body from ~0.23 s ago (Roblox's physics interpolation), so server-side checks judge people where they were
- **Status:** **FIXED in code @ c4c6a1e (Coder B), reviewed 3:12 PM**: 60 Hz stream paced by `HistoryStamp.nextSend` + edges; type / clamp / rate checks; trust anchored to the raw server history (`recentPositions`), plausibility, fallback after 6 and re-anchor; reset on respawn + serve teleport; `sampleAt` / BlockResolve / R-046 / toss ray / dive start read the stamp; part 5 `humanReadout`; 14 rows incl. the Q-020 offline apex row and the 13-vs-14.2 forged-report bound. **Studio Pass PARTIAL ✅ 7:31 PM (A, 1d90de2):** apex within ±0.4 frames at lag 0 and 0.1 (raw server copy +0.21…0.37 s late), 59.8 reports / s all accepted, ≤ ~3 KB/s, 0 trust fails / fallbacks (incl. lag 0.1, where the raw copy trails 0.32–0.37 s; R-068 P3's bound held this time). The Studio-only `RootReportDebug` bridge is fine. **Rows 1–2 ✅ 7:50 PM (A, f9a9405): T-089 row 2 10 / 10 real server-resolved blocks at lag 0 AND lag 0.1 (was 0 / 10); R-033 touchdown 18 / 18 after the ServeService ground re-check (TossLandBuffer, existing number; reviewed: rate / holding re-checked, one waiting toss per player, lastToss only on success). All 5 Pass rows done → R-064 CLOSED except the A-056 lag row and R-067's check.** A confirmed the netcode review's teleport race live: a RootReport fall-back on every Practice Serve start (in-flight old-spot reports after Reset) → that is R-068 item 5 (teleport epoch), now with Studio evidence. Follow-ups: R-067 (unreliable channel), R-057 addendum (`humanView` still reads the stale root).
  and the R-033 touchdown rows after.
- **Evidence (Play Solo, lag 0):**
  - The server's copy of the player's HumanoidRootPart peaks **+0.21–0.25 s** after the client's apex (3 hops), and **+0.32 s** under the
    Bots6 load. The Humanoid *state* is only ~15 ms behind.
  - `TouchService.record()` stamps that stale root with the server's `now()`.
  - Results:
    - server-resolved human blocks are all wipes at lag 0 (the box ~1 stud low) and **0 / 10** at lag 0.1;
    - 5 / 15 last-air-frame serve tosses are refused `not grounded`;
    - a client block logs `root offset 4.75`.
- **Fix:**
  1. **New client → server stream**, `Net.RootReport { clientTime, root }`.
     - Sent at **60 Hz** (`Net.RootReportRate = 60`, Config; one report per client Heartbeat, capped at that rate) while the character
       exists, plus take-off / touchdown edges for exact transitions. (2:40 PM human: "why only 30" → raised to match the server's 60 Hz
       Heartbeat read; ~2.4 KB/s per client.)
     - Server rules: rate-limited (≤ `RootReportRate` × 1.25 / s), type-checked (finite, CFrame), clientTime clamped to `[now − MaxRewind, now]` and
       strictly increasing per player. Malformed → drop.
  2. **Validation (no looser than the touch claims):**
     - a report counts only if it is within `Net.RootTrustDistance` of the server's own history over `[clientTime − MaxRewind,
       now]` — the same check `resolveRoot` uses;
     - **and** it is physically plausible from the previous accepted report: horizontal move ≤ (SprintSpeed or the dive lunge speed) × Δt
       + slack, vertical within the jump model.
     - A failed report is dropped and counted; after N failures in a row, fall back to the server root for that player and log it once.
  3. **History:** pure `HistoryStamp`. A human's history sample = the accepted report at its **clientTime**. The server root sample stays
     only as the fallback when there's no fresh report (> 0.2 s).
     - `sampleAt`, BlockResolve, the R-046 sweeps and the toss ground check (`groundedRoot`: the ray from the report root) all read through
       it.
     - The airborne / blockHeld flags keep coming from the server's state (already ~15 ms) at the nearest time.
  4. **Bots:** unchanged. Their roots are server truth.
  5. (2:45 PM) The T-090 part 8 hitter commit (`BotService.commitDefenders`) reads a human's `root.Position` / velocity: read it through
     HistoryStamp too (latest accepted report, carried to the commit time), with a test row.
- **Tests (pure):**
  - HistoryStamp table: reports at 60 Hz (and a 30 Hz row: a client that can only render 30 fps) → `sampleAt(t)` interpolates between them; no report → the server fallback;
  - malformed / out-of-order / future / too-old rows → dropped;
  - a plausibility row: a 6-stud jump in 1/60 s rejected, a sprint step accepted, a dive lunge accepted;
  - a forged report 13 studs off a stale-but-consistent history → still bounded by RootTrustDistance, the same as touches today;
  - a malformed-payload table for `Net.RootReport`.
- **Pass (Coder A, Studio):**
  - Re-run T-089 row 2: lag 0 → blocks should be real blocks, not wipes; lag 0.1 → blocks happen.
  - Re-run the R-033 touchdown rows: −1…−3-frame presses accepted.
  - A 3-hop apex row: server history apex time vs the client apex within one frame.
  - Bandwidth of the stream: report bytes / s.

### R-065 — minor (Coder A's R-062 / owed-rows note; class G latency) — the T-090 backup helper's touches are rejected `stale` in game (4–21 per run)
- **Status:** **FOLDED INTO R-074 (8:32 PM)**: the backup rework replaces the scheduled press with the visible-touch rule. Do it there.
- **Problem:**
  - The backup presses the same touch `Bot.BackupLag` (0.03 s) after the owner. In the sim, the owner's touch commits first and the backup's
    becomes a same-team "contest" (17 per 20 matches).
  - In game both go through the 0.06 s virtual latency. The owner's touch replaces the trajectory, and the backup's later request is
    judged against the new path, so the server says `rejected_stale`.
  - That breaks T-053's "0 rejected touches" and would cost −0.5 each in T-085's reward.
- **Fix:**
  - The backup presses only if, **at its own decision time**, it has not yet seen the owner's touch.
  - Its decision time is the owner's planned contact + `2 × Bot.VirtualLatency` + one frame: the earliest the owner's result could be
    visible to it.
  - If the ball is past the backup's box by then, the backup doesn't press, and stays as cover for a deflection.
  - Raise the effective lag that way rather than tuning BackupLag by hand.
- **Tests:**
  - A sim row with latency on: 0 `rejected_stale` from backups, and backups still play a ball the owner misses (owner press switched off).
  - Studio (Coder A): Bots6 spectate, 20 rallies → 0 `rejected_stale`.

### R-062 — major [FIXED in code @ 57ae142 (Coder A), verified 1:42 PM PST: payload `spike` (validated, 16 malformed rows), hitter swing via PoseMath.resolvedSpikeShot (own-spike dedupe 1 s), BlockReveal composite path on a rendered clock + decaying offset over Ball.ResolvedBlockBlend 0.3 s (no snap; ≤ 0.3 stud over the net; ends exactly on the block path; deviation accepted: 0.3 s, not 0.1 s, with the reason). Studio partial (4 server-resolved blocks at ~15 fps: hitter swung each time, 0.00 over the net). Watch item: during the 0.3 s the drawn ball trails the real one, so a dig on the rebound inside that window could be detected on the drawn ball and judged on the real one. T-094's rejected-touch counters must show 0 `Receive`/`Dive` rejects right after a server-resolved block; if not → R-###. The lag-0.1 frame step of 1.6–1.8× is accepted] (T-089 Studio Pass row 3, found by Coder A; class C feedback / K replication order) — a server-resolved block shows the ball sailing ~1.9 studs over the net off the set, then snapping back; the hitter's spike swing never plays
- **Status:** OPEN — **Coder A, next** (before T-091). Client BallRenderer / BodyAnimator plus a payload field; Coder B's BlockResolve is
  untouched.
- **Problem (T-089 @ 7aceb6d, measured in Studio @ 951433e):**
  - On a server-resolved block the spike trajectory is **never broadcast**, by design (one broadcast). Until the Block payload arrives,
    every client keeps drawing the **set's** path: the ball goes on past the hitter and over the net.
  - At the Block payload the drawn ball was 1.8–1.9 studs past the net (x −2.17 / −2.34 vs the block contact at −0.45). It snapped to the
    block path the next frame.
  - BodyAnimator plays the hitter's Spike one-shot from the Spike broadcast, so the **hitter never swings**.
  - Every other screen sees a set float over the net and bounce back off a block nobody hit at. It happens on every server-resolved block
    (17 % of blocks in the sim).
- **Fix:**
  1. **Payload:** the Block broadcast for a server-resolved block also carries `spike = { toucher, t0, p0, v0, g, k, requestTime }`, the
     accepted spike's trajectory and its hitter. Add it to `Types.BallTrajectoryPayload` (optional) and validate it on the client like the
     main fields.
  2. **BodyAnimator:** when `payload.spike` is present, play the hitter's Spike one-shot. For a remote hitter, at the same offset rule as a
     normal Spike broadcast. For the local hitter: skip it if its own Spike already played from PoseEvent. Then play the blocker's
     BlockPress as today (R-061).
  3. **BallRenderer:** do **not** snap. Blend from the drawn position onto the block path over the existing correction blend (the same one
     "another touch won" uses). Report its length in STATUS. If the payload arrives before the drawn ball reaches the net plane, draw
     contact → entry on the spike path first, then the block path.
     - A pure `BallRenderer`-side helper decides the start, so it can be tested: given the drawn position, `spike`, the entry and `now`,
       return the segment to draw.
  4. **Hitter's own client (human spiker vs a bot / human block):** it predicted the spike. The Block payload corrects it with the same
     blend: no double hit, no teleport.
- **Tests (pure):** the start-segment helper:
  - payload before the net crossing → spike segment, then block;
  - payload after → a blend from the drawn position, ≤ the blend time, no frame step > the ball's speed × dt × 1.5;
  - a malformed `spike` → ignored, block only.
  - A BodyAnimator row: `spike` present → the hitter's Spike one-shot plays once; the local hitter whose Spike already played → no second
    one.
- **Pass (Studio, in the batched session):** Bots6 spectate, 3+ server-resolved blocks:
  - the hitter swings every time;
  - the drawn ball never crosses the net plane by more than 0.3 stud before turning back;
  - no frame jump > 2 studs.
  - Capture one.

### R-061 — minor [FIXED in code @ 951433e (Coder A), verified 1:02 PM PST: pure PoseMath.ownResolvedBlockPress + Anim.OwnBlockDedupe 0.15, −3…+3-frame dedupe rows. Studio row not caught yet (hitters aim around an active human box) → force one in the batched session: BotDebug jump / touch into a stationary held box] (T-089 review; class C feedback) — a human whose block the server resolved sees no block one-shot on their own screen
- **Status:** OPEN — **Coder A, with the T-089 Studio Pass** (one condition in BodyAnimator; Coder B's T-089 STATUS names it as a known limit).
- **Problem:**
  - `BodyAnimator.onTrajectory` returns early when `payload.toucher == player.UserId`. The idea is that our own contact one-shot already
    played from `ActionController.PoseEvent`.
  - A server-resolved block (T-089) never had a client request. No PoseEvent fired, so the blocking player's own screen shows **no
    BlockPress** while everyone else sees it.
  - The ball changes direction off a body that didn't move: "it blocked but I didn't".
- **Fix:** in `onTrajectory`, when `payload.serverResolved == true and payload.toucher == player.UserId and payload.kind == "Block"`, play
  `startOneShot(st, "BlockPress")` for the local character. Do this only if no BlockPress started in the last 0.15 s, so a client block
  that raced it doesn't play twice.
- **Pass (with T-089's Studio rows):** human blocker vs bot spike, server-resolved → BlockPress plays on the blocker's own client within
  one frame of the payload. A client-requested block still plays once.

### R-060 — ✅ CLOSED 11:20 AM PST Nov 30 (scheduled run; A, 7dfd18e: payload `lastSpendAt`; `samePayload` sends a changed lastSpendAt only when not draining continuously (`Stamina.lastSpendSends`, so a touch at 0 stamina still sends one payload and a sprint adds none); client `rebaseLastSpend` = max, non-finite ignored; `predictStamina` passes `Stamina.tunedConfig()` and takes RegenDelay from it. The mutation number matches the review (6.1 × 0.15 = 0.915). CI green on 54fed2a. Follow-up with R-134's refusal path → **R-149**). Was: minor (scheduled-run follow-up on R-040 @ 09227fc; class B mirrored state) — the client's stamina prediction starts regen too early after a server-side spend, and uses untuned regen rates
- **Status:** CLOSED (see title). Was: OPEN — **Coder B, after T-089** (small; same files as R-040). No Studio row needed beyond R-040's owed Pass (watch the HUD bar right after a receive / spike).
- **Problem 1 (`CharacterController.onPlayerState` / `predictStamina`):** a payload re-bases `predictedStamina` and `predictedAt`, but not
  `lastSpendAt`. Every ball-touch spend happens on the server only (`TouchService` → `PlayerStateService:SpendForTouch`, Receive 3 / Set 4 /
  Spike 10 / Block 6; also the jump's real take-off spend), so the client's `lastSpendAt` stays at its own last sprint / dive / jump. After a
  touch, the payload with the lower value arrives within 0.1 s + trip. The client then regenerates from `payload.at` straight away, while the server
  waits `RegenDelay` (0.3 s) after the touch. During that delay the server value doesn't change, so `samePayload` sends nothing and nothing
  corrects the client. Worked example (Config: Regen 6.1/s, delay 0.3): a receive at t = 0 → the payload goes out at t ≈ 0.05 → the client predicts
  +6.1 × 0.25 ≈ **+1.5 stamina too high** until the server's regen payloads start at t = 0.3. Effects: the HUD bar and number tick up and then
  snap back a little after every touch, and a dive pressed in that window at predicted ≥ 15 > real is refused (R-040's cancel path catches it,
  but it is the same symptom R-040 set out to remove).
- **Problem 2 (`predictStamina`):** `Stamina.predict(..., cfg)` is called without `cfg`, so `RegenPerSecond` / `RechargePerSecond` come from
  `Config.Stamina` (6.1 / 30). The server uses `Stamina.tunedConfig()` (T-038 live-tuned regen / recharge). After a Tune change the prediction
  drifts by the rate difference × the time between payloads. (`RegenDelay` is already read through Tune.)
- **Fix:**
  1. Server `toPayload`: add `lastSpendAt = state.stamina.lastSpendTime` (game time). It changes only together with a spend, so keep it out of
     `samePayload`, or compare it there. Either way it adds no payloads while idle. Add the field to `Types.PlayerStatePayload` (optional number).
  2. Client `onPlayerState`: if `payload.lastSpendAt` is a finite number, `lastSpendAt = math.max(lastSpendAt, payload.lastSpendAt)`. Use max so a
     local dive / jump spend that the server hasn't seen yet isn't erased.
  3. `predictStamina`: pass `Stamina.tunedConfig()` as `cfg`, and use its `RegenDelay` for `regenFrom` (one source).
- **Tests (`tests/DiveStamina.spec.luau`):**
  - Re-base row: server spends 3 at t = 0 (not sprinting, full regen otherwise), payload at t = 0.05 → client predicted at t = 0.05, 0.2, 0.3 equals the
    server value (no regen before 0.3). At t = 0.4 it equals the server value ± 1e-6.
  - Mutation: without step 2, the t = 0.2 cell is high by 6.1 × 0.15 ≈ 0.92 (assert the test fails).
  - Max-rule row: the client dives at t = 1.0, and a payload with an older `lastSpendAt` = 0.5 arrives at 1.05 → `lastSpendAt` stays 1.0.
  - Tuned row: Tune `Stamina.RegenPerSecond` = 12 → predict idle 1 s after the delay = +12.

### R-059 — minor [FIXED @ f032db4 (Coder B), verified 10:47 AM PST: pure ServeHold (give takes the ball from every other holder; clearAll), ServeService.ClearAll at every Bots setMode (on / off / resize) and Bots rally start, Actors.BotRemoving drops a bot's hold / stamp / live toss; tests. Studio row (your serve turn → key 4 → no hold on you) owed by Coder A with the R-055 runs] (spot-check #18 ServeService after T-082 / T-083; class D exit paths / B mirrored state) — two Actors can hold the serve ball at once; bots' entries never leave `holding` / `lastToss`
- **Status:** OPEN — **Coder B, right after R-054 step 1, before A-048** (small server change). Studio row owed by Coder A, with the R-055 runs.
- **Problem (`ServeService` @ 389d02b, `BotService` @ 75a67ed):** `holding` is a set, and `GiveBall(player)` adds one entry without clearing
  anyone else's. Only a toss, a practice-mode change (`PracticeService` line 141) or the `PlayerRemoving` handler ever removes one.
  - **Mode change with the serve in hand:** Bots mode, your slot is serving (`PracticeService:GiveServe`). You press key 4 (Bots3 → Bots6),
    or BotDebug `mode` / `rally` restarts. `setMode` → `despawn()` takes the ball only from **bots**. The new rally gives it to a bot
    (`GiveBall(b.bot)`), so **you and the bot both hold**. Your later toss replaces the bot's serve trajectory mid-serve.
  - **Bots → Off with the serve in hand:** you keep `NetServeHold` in Off mode and can still toss.
  - **Bots aren't Players:** `PlayerRemoving` never fires for them, so `holding[bot]` / `lastToss[bot]` survive `Actors.removeBot`. They are
    keyed by the old bot objects, so they leak across respawns. `live.player` can also be a removed bot, and the next `Landed` prints a
    missed_toss for a bot that no longer exists.
- **Fix:**
  1. **One serve ball:** `ServeService:GiveBall(player)` first calls `TakeBall` on every other holder (there is one ball). Add
     `ServeService:ClearAll()` for resets: clears `holding` (attributes off), `live`, `lastToss`.
  2. BotService `setMode` (every path) and the start of every Bots rally call `ClearAll()` before handing out the ball, so your hold is
     dropped too. `despawn()` also clears `lastToss[b.bot]`, and drops `live` if `live.player` is a removed bot. (Simplest: in ServeService:Start subscribe to `Actors.BotRemoving` like TechniqueService does — TakeBall, `lastToss[bot] = nil`, drop `live` if it is that bot.)
  3. A small pure helper is enough for the test, for example `ServeMath.handOff(holders, to) → (newHolders, taken)`. Or test through a fake
     Actor table if ServeService loads under Lune.
- **Tests:**
  - GiveBall A then GiveBall B → only B holds, A's attribute false.
  - GiveBall human, then setMode Bots6 → human doesn't hold and a bot does.
  - despawn → `lastToss` / `holding` have no bot keys.
- **Pass (Coder A, Studio, with R-055):** in Bots6 on your serve turn, press key 4 → `NetServeHold` false on you, one bot holds, and your
  toss key does nothing. Bots → Off while holding → no hold.

### R-001 — minor — T-005 — src/server/Services/CourtService.luau
- **Status:** CLOSED (verified @ 8516a22)
- **Problem:** The court floor top (Y=0) is coplanar with the place's default Baseplate top, which can z-fight at grazing
  camera angles, and the court depends on whatever the human's place file contains. `OutFloor` is invisible, so outside
  the lines would look like void once the Baseplate is gone.
- **Fix:** In `CourtService:Init`, if `Workspace:FindFirstChild("Baseplate")` exists, `Destroy()` it at runtime (log once:
  `[NET] Removed place Baseplate; court provides its own floor`). Make `OutFloor` visible (neutral grey, SmoothPlastic,
  colour as a named constant like the others) so the run-off area reads as floor. Leave SpawnLocation alone (teams/spawns are M3).
  Do it together with T-006 (same playtest).


### R-002 — minor — T-008 — src/shared/Zone.luau (addTouch)
- **Status:** CLOSED (verified @ c57d12c)
- **Problem:** Touches during an active Zone still earn points (GDD 3.11 was silent; decided in A-006).
- **Fix:** `Zone.addTouch(z, now)` adds nothing while `isActive(now)` (signature gains `now`; update callers + spec:
  touch during Zone → points stay 0; touch after it ends → 1).


### R-003 — major — T-015 — TouchService (contact point + landing race)
- **Status:** CLOSED (verified @ 7ad6043 — rewound contact + 0.15 s landing grace, probe case tested)
- **Problem:** (a) The new trajectory starts from the ball's *current* position capped at landTime, so a lag-compensated touch can
  start from ankle height after the ball visually touched the floor. (b) The server declares the ball landed at `landTime` on
  Heartbeat; a valid request whose rewound `t` is before `landTime` but arrives a few ms later is rejected `no_ball` — on the hitter's
  screen they clearly touched it.
- **Fix:** (a) Build the new trajectory from the **rewound contact**: `p0 = positionAt(old, t)`, `t0 = t`. Clients evaluate it at
  the current server time, so the ball continues from where it would be had the hit happened at `t` (no backwards jump; T-017 smooths
  the hitter's view). (b) Defer the landing decision by `Net.LandingGrace` (`TUNE 0.15 s`, ≤ MaxRewind): render the landing at
  `landTime` as now, but only fire `Landed`/log after `landTime + LandingGrace`; during the grace window accept requests with
  `t < landTime` against the old trajectory. Add a server probe test: request with t = landTime − 0.05 arriving at landTime + 0.08 → accepted.


### R-004 — major — T-015/R-003 — TouchService + BallService (first valid touch must win)
- **Status:** CLOSED (verified @ 22e5ece — 4 spec cases + live probe: second request inside the window → stale)
- **Problem:** Since R-003 a touch's new trajectory starts at `t0 = t` (the rewound contact), so the `stale` rule (`traj.t0 >= t`)
  only rejects requests whose `t` is *before* the winning touch. A second request with `t2` in `(t1, time the server processed the
  first touch]` is judged against the **new** trajectory, which did not exist on any client at `t2`. Example: two teammates both
  release a receive on the same ball ~80 ms apart; the first is accepted with t1, the second (t2 = t1 + 0.08, arriving later) finds
  the freshly received ball ~1.5 studs from its arms and is accepted too → instant double receive that overwrites the first pass.
  This breaks T-015's "first valid request wins within one trajectory".
- **Fix:**
  1. `BallService` state gains `issuedAt: number` = the server time at which that trajectory became the authoritative one:
     `Workspace:GetServerTimeNow()` in `SetTrajectory` (touches); for net bounce / tape / antenna drop use the event time
     (`traj.t0`), because clients predict those locally, so a touch after the event time on the bounced path is legitimate.
     `GetLiveTrajectory()` returns it as a third value.
  2. `TouchMath.touchWindowReason(t, t0, landTime, issuedAt)` → `"stale"` if `t0 >= t` **or** `t < issuedAt` (same order: no_ball first).
  3. Tests: `(10.1, 10.0, 12, 10.2)` → `"stale"`; `(10.25, 10.0, 12, 10.2)` → nil; `(10.1, 10.0, 12, 10.0)` → nil;
     `(12.0, 10.0, 12, 10.2)` → `"no_ball"`. Practice/debug launches: `issuedAt = t0`.
  4. Losing client: gets `TouchRejected stale` and T-017 blends it back — already handled.

### R-005 — minor — T-017 — BallRenderer.onTrajectory (matching the server's answer)
- **Status:** CLOSED (verified @ 22e5ece — requestTime echoed exactly)
- **Problem:** The answer to a predicted touch is recognised by `payload.t0 >= clientTime − 1e-6`. The server's t0 is
  `clamp(clientTime, now − MaxRewind, now)`; if `clientTime` is a hair ahead of the server clock (GetServerTimeNow skew larger than
  the one-way latency, or a clock resync between send and receive) then `t0 = now < clientTime`, the answer is treated as "older",
  and the prediction stays drawn until the 1 s timeout → a visible 1 s divergence and a late snap.
- **Fix:** add `requestTime: number?` to `BallTrajectoryPayload` (Types.luau): TouchService passes the request's raw (unclamped,
  validated) `clientTime` into `BallService:SetTrajectory(traj, kind, toucher, requestTime?)`; bounce/tape/drop rebroadcasts send nil.
  `onTrajectory` with a pending prediction: `payload.requestTime == p.clientTime` → our answer (blend + log as now);
  else `payload.t0 >= p.clientTime − SAME_TIME_EPSILON` → another touch won (blend to it); else older → keep the prediction.
  Do it in the same commit as R-004 (both touch the payload/BallService state).


### R-006 — major — T-021 — receive slab shape (human feel test, screenshot of the T-021 work-in-progress)
- **Status:** CLOSED (verified @ c2117a4 — side capture front-low/back-high 4.6×0.8×3; receives 4/5, the miss never touched the slab; render-order fix 8401b79)
- **Problem (human):** the slab is tilted the wrong way (front edge high, back edge low — it must be **front low, back high**), it is
  far too thick, and its footprint is too big. It should extend only **slightly past the character on every side** ("a few pixels
  past the arms").
- **Fix (Config, all TUNE):** `BoxTiltFrontUp = false` (front edge lower); `Receive.BoxSize = (Width 4.6, Thickness 0.8, Length 3)`
  (a blocky character is ≈4 studs wide across the arms); `Receive.BoxForward = 0`, `Receive.BoxUp = 0` (centred on the body);
  keep `BoxTiltFromFlat = 30°`. Update the T-021 tests to the new numbers (keep one test per tilt sign so the direction is pinned:
  with facing +X and the new sign, the box's front-edge midpoint has a **lower** Y than its back-edge midpoint).
- **Also required — thin hitboxes vs low frame rate:** with a 0.8-stud slab, a 60 studs/s ball crosses it in ~0.013 s, far less
  than one 15-fps frame (≈0.067 s). The client must send `clientTime` = the **interpolated entry time** (the swept-hit fraction you
  already compute for the buffer), not the fire time, and the server must sweep `[t − HitSweepTime, t + HitSweepTime]` around that
  rewound t. Add a test: ball at 60 studs/s crossing the slab between two frames 0.067 s apart → client entry time inside the crossing,
  server check at that t → hit. Same for sets (R-007).
- **Acceptance:** screen_capture from the side showing the slab front-low/back-high and barely wider than the arms; receive still
  works in a practice Receive playtest (report hit/miss over 5 balls — if it becomes too hard, say so; the human decides the size).


### R-007 — major — T-018 — set hitbox shape (human)
- **Status:** CLOSED (verified @ c2117a4 — capture waist-to-above-head; standing sets 5/5; moving-setter `out_of_range` is the A-020 root-path work)
- **Problem (human):** the set sphere (r 5 around a point above the head) is far too big. For setting, **only the top half of the
  character counts — waist up** — and it can be a rectangle.
- **Fix:** replace the set sphere with an **oriented box** (yaw only, like the receive slab, no tilt): bottom at the waist (HRP height),
  top slightly above the head; `Set.BoxSize = (Width 4.6, Height 3.2, Depth 3)` (`TUNE`), centre = HRP + up·`Set.BoxUp` (`TUNE 1.6`),
  `Set.BoxForward = 0`. One shared `TouchMath.setBox(rootCFrame, mult)` used by the client gate, the server check (+HitTolerance on
  each half-extent, swept segment like the receive) and the HitboxVisualizer (yellow Block part). Remove `Set.HitboxRadius`/`HitboxUp`.
- **Tests:** HRP (0,3,0) facing +X: (0,5.5,0) in (head height), (0,2.9,0) out (below waist), (0,4,2.4) out (beyond 2.3 half-width),
  (1.4,4,0) in, (1.6,4,0) out.
- **Acceptance:** capture showing the yellow box covering waist-to-just-above-head; practice Set mode still works (report 5 attempts).


### R-008 — minor — R-006 extension — entry time across a trajectory swap
- **Status:** CLOSED (verified @ 2a54335)
- **Problem:** (Coder's caveat) if the drawn trajectory changed between the two frames, the interpolated entry time can fall before
  the new trajectory existed → server says `stale`.
- **Fix:** client clamps `clientTime = max(entryTime, drawnTrajectoryStartTime)` where `drawnTrajectoryStartTime` is the server time
  at which the client started drawing the current trajectory (its t0 for touches/launches, or the receive time of the broadcast,
  whichever is later). Add a unit test for the clamp.


### R-009 — minor — T-019 — HitboxVisualizer: spike "possible" for other players uses their FloorMaterial
- **Status:** CLOSED (verified @ 54ed8c3 — replicated Humanoid state; 2-player check pending)
- **Problem:** `possible("Spike")` lights another player's spike sphere from `humanoid.FloorMaterial`. That property is computed by the
  machine simulating the Humanoid; on a client, other players' characters are not simulated there, so their FloorMaterial may never
  leave its last value (could not confirm on create.roblox.com this run — the docs fetch was blocked). Debug-only, but it would show a
  wrong lit/dim state in multi-player tests.
- **Fix:** for `owner ~= player`, use `humanoid:GetState()` (`Jumping`/`Freefall` = airborne; Humanoid state replicates), keep
  FloorMaterial for the local player (same rule as ActionController). Or verify with a 2-player Studio test and report — if
  FloorMaterial does update for remote characters, close as not-a-bug.


### R-010 — minor — A-020 / T-005 — something collidable ~1 stud high near the net; height-based airborne check
- **Status:** CLOSED (verified @ 21d1bf9 — it was the place SpawnLocation; raycast airborne check + probe)
- **Problem:** (Coder note) standing near x ≈ −1.6 the root sat 1 stud higher than on open court, so the character is standing on a part
  near the net. CourtService was specified with the net non-collidable for players; some net-area part (base/post/band?) is collidable.
  Also `standingRootY` assumes the floor is Y = 0, so standing on that part passes the Spike `not_airborne` check.
- **Fix:** (1) find the part (`execute_luau`: raycast down from a character standing at (−1.6, 5, 0) and print the hit instance) and make
  every net-area part `CanCollide = false` (antennas/posts outside the court may stay collidable if they're beyond the sidelines);
  (2) replace the height margin with a downward raycast from the reported root (ignore characters and the ball) — airborne if the floor
  is more than `HipHeight + half root height + AirborneHeightMargin` below. Add a server probe test for both.


### R-011 — minor — T-031 — TuneService.luau:32-34, TuneMenuController.luau:301-303 — `AllowLiveTuning` never matches a group-owned place
- **Status:** CLOSED (verified @ cd89fc6 — PlaceOwner.isCreator: CreatorType.Group → pcall GetRankInGroup == 255, cached per player in task.spawn, onRequest never yields; client decides in task.spawn; 4 boolean canEdit cases)
- **Problem:** `Tune.canEdit(..., player.UserId, game.CreatorId)`. When the place is owned by a **group**, `game.CreatorId` is the
  group ID (`game.CreatorType == Enum.CreatorType.Group`), so `userId == creatorId` is never true and `AllowLiveTuning = true` lets
  nobody tune in a live server. Studio is unaffected (always allowed), so this only matters if the human publishes under a group.
- **Fix:** keep `Tune.canEdit` pure; change what the callers pass as "is the creator":
  - New pure `Tune.canEdit(isStudio, allowFlag, isCreator: boolean)` = `isStudio or (allowFlag and isCreator)` (update the 4 spec
    cases to booleans: `(true,false,false)=true`, `(false,false,true)=false`, `(false,true,true)=true`, `(false,true,false)=false`).
  - Server (TuneService) computes `isCreator` once per player on join and caches it: `CreatorType == User` → `player.UserId ==
    game.CreatorId`; `CreatorType == Group` → `pcall(player.GetRankInGroup, player, game.CreatorId)` and rank `== 255` (owner).
    `GetRankInGroup` yields — call it in the `PlayerAdded` handler (wrapped in `task.spawn`), never inside `onRequest`; until the
    cache is filled, treat the player as not the creator. Only call it when `AllowLiveTuning` is true and not in Studio.
  - Client (TuneMenuController) only decides whether to *build the panel*; use the same rule (it may yield in `Start` → do it in
    `task.spawn`). The server check stays the authority.
- **Test:** the 4 updated `canEdit` cases. No playtest needed (Studio path unchanged); say in STATUS that Studio still opens the menu.

### R-012 — major — T-036 — CharacterController.luau stepFloat / releaseJump — float force is on in the launch frame (apex +0.35)
- **Status:** CLOSED (verified @ 1bcf038 — `JumpMath.floatOn` + `LAUNCH_VY = 1` exactly as A-027, `floatLaunched` reset on release and respawn, 5 tests incl. window edge; Studio: float off on the first airborne step, full-jump apex 6.957 / 6.959 (spec 7 ± 0.2, X-003 target 7.1 ± 0.15), air 0.617 s (0.64 ± 0.05). No JumpHeight bias — inside tolerance. Note: the Coder's "float starts one step late" guess can't be the cause — `floatLaunched` flips at vy ≈ 50, long before |vy| < 12; the ~0.1 below the 7.1 prediction is engine-side. Leave it unless the human's feel says otherwise)
- **Problem (X-003, Q-005):** `releaseJump` arms the float while the root is still grounded (vy ≈ 0, inside the window), so the first
  airborne step runs with the VectorForce on at vy ≈ 50. Measured full-jump apex 7.42–7.47 (spec 7 ± 0.2; float off → 7.11). Spike reach and
  block heights are tuned to 7.
- **Fix:** as A-027 — `floatArmed` + `floatLaunched`; the force stays off until a step sees `vy > 1` (rising), then the `|vy| < window` rule
  applies. Pure `JumpMath.floatOn(launched: boolean, vy: number, w: number): boolean` = `launched and math.abs(vy) < w`; CharacterController
  sets `launched` when `vy > 1` first happens after release.
- **Tests:** `floatOn(false, 0, 12) = false`; `floatOn(true, 50, 12) = false`; `floatOn(true, 5, 12) = true`; `floatOn(true, -11.9, 12) = true`.
- **Playtest:** re-run X-003 item 1: full jump apex 7.1 ± 0.15, air ≈ 0.64 (report both jumps). Console clean.

### R-013 — minor — T-040 — place SpawnLocation sits under the net on the centre line
- **Status:** **CLOSED 2:10 PM PST Nov 30 (scheduled run): superseded by R-082** (A's report, no code change). R-082 (human: spawn outside by the antenna) moved every SpawnLocation off court: `CourtService.placeSpawns` → `Court.offCourtSpawn` (0, −34.5), 4 studs outside the sideline, so off the net's span (|z| ≤ 30.5); `tests/Court.spec` pins it. R-013's literal fix (side A mid-court) would undo R-082, so it is not built.
- **Problem:** the place file's SpawnLocation is at (0, -0.5, 0) — players spawn inside the net plane. It's a place asset, so it isn't in `src/`.
- **Fix:** CourtService owns spawning: on start, find SpawnLocations under Workspace and move each to side A at
  `(−Court.halfLength() × Config.Court.SpawnFraction, FLOOR_Y + 0.5, 0)` with new `Config.Court.SpawnFraction = 0.5` (x −22.5), or create one if
  none exists; Neutral = true. No hard-coded court numbers.
- **Test:** pure helper `Court.spawnPosition()` = (−22.5, 0.5, 0) with the current Config. Playtest: a fresh Play spawns on side A mid-court.

### R-014 — minor — T-041 — SettingsService.luau onPlayerAdded/onSave — a save that arrives while the join load is running can wipe the stored settings
- **Status:** CLOSED (verified @ 6194f77 — loaded/pending, pure SettingsSchema.joinMerge (pending wins per key, `changed`), no write before the load or for a player who leaves during it; 4 tests incl. the spec case; Studio with a 15 s load delay kept both early saves)
- **Problem:** `entry.data` starts as `{}`. A `SettingsSave` received before `load` returns merges over `{}` → partial data, `dirty`, scheduled
  write. When the load finishes, "a save that arrived while loading wins" throws the loaded copy away, and the partial table is then written
  over the player's full stored settings (e.g. a Ctrl shift-lock toggle in the first second after joining resets every keybind).
- **Fix:** add `entry.loaded = false`; in `onSave`, before the load finishes, merge the clean values into `entry.pending` (no write); when the
  load returns, `entry.data = SettingsSchema.merge(loaded, entry.pending)` (client edits win per key), mark dirty only if that differs from
  `loaded`, then send `SettingsState`. No write is scheduled before `loaded`.
- **Test:** pure helper for the join merge (loaded {Jump=E, ShiftLock=false} + pending {ShiftLock=true} → {Jump=E, ShiftLock=true}); Studio:
  fire a save immediately in PlayerAdded via the debug bridge with a stubbed slow load → result keeps both.

### R-015 — major — T-047 — CharacterController.luau stepFloat + JumpMath — float switches per frame, so the apex depends on frame rate (6.68–6.77)
- **Status:** CLOSED (verified @ 9132960 — floatFraction / launchFloatFraction (catch-up 1.86193 / 0 re-checked) / floatCancel cap, PreSimulation dt,
  R-012 gate kept; integrator full apex 7.013 / 7.001 / 7.001, air 0.7199 / 0.7197 / 0.7198 at 30 / 60 / 144 fps; tap 2.902 at 30 fps accepted
  (A-032). Studio at 60 fps: 4 full jumps apex 7.098 (was 6.68–6.77), air 0.699–0.714 — in spec)
- **Problem (Q-006):** the float force is decided once per frame in PreSimulation; the frame where vy enters the window runs without it.
  With the doubled window the loss shows: Studio apex 6.68–6.77 (spec 7 ± 0.2). Integrated: 6.93 at 60 fps, 6.54 at 30 fps.
  The proposed full-frame prediction overshoots (7.33 at 60 fps).
- **Fix (A-029):** pure `JumpMath.floatFraction(vy, w, g, c, dt)`:
  `vy ≥ w` → `max(0, 1 − ((vy − w)/g)/dt)`; `−w < vy < w` → `min(1, ((vy + w)/(g·(1 − c)))/dt)`; else 0.
  stepFloat: keep the R-012 `floatLaunched` gate; force = `AssemblyMass · Workspace.Gravity · min(cut, 0.99) · fraction`, enabled when > 0.
  Use the frame's real dt (PreSimulation's deltaTime).
- **Tests** (w = 24.0345, g 196.2, c 0.5, dt 1/60): `floatFraction(50) = 0`; `floatFraction(w + g/120) = 0.5`; `floatFraction(0) = 1`;
  `floatFraction(−w + 0.40875) = 0.25`; `floatFraction(−30) = 0`. Integrator (force decided per frame, ≥ 8 substeps) at dt 1/30, 1/60, 1/144:
  full jump apex **7 ± 0.05**, air **0.72 ± 0.01**; tap apex **3 ± 0.05**.
- **Playtest:** 4 full jumps: apex 7 ± 0.15, air 0.72 ± 0.05; print the frame rate during the jumps. Console clean.
- **Addendum (scheduled Architect run, same day) — launch frame, matters for tap jumps now:** the R-012 gate keeps the force off in the
  launch frame, and with w 24.03 a tap (v0 24.486) is already inside the window there, so that frame's float is lost: my sim (8 substeps,
  launch at the start of a frame, first gated check one frame later) gives tap apex **2.675–3.000** depending on phase (full jumps
  unaffected, v0 46.6 ≫ w). Catch up once: **on the step where `floatLaunched` flips true**, use
  `fraction = math.min(2, floatFraction(vy) + floatFraction(vy + g·dt))` (vy + g·dt ≈ the launch speed; the force cap `min(cut·fraction, 0.99)`
  applies to the product). Sim with the catch-up: tap **2.978–3.000**, full 7.000–7.003. Tests: tap first launched step vy 21.216 →
  **1.86193**; full first step vy 43.304 → **0**. In the integrator test, model the launch frame as gated (no force until the first
  check after launch) so the catch-up is exercised.

### R-016 — minor — T-045 — BodyAnimator.luau stepCharacter take-off — BlockTakeoff never plays
- **Status:** CLOSED (verified @ f2bf27c, CI green — pure `PoseMath.takeoffShot(nearNet, approach)` + 4-case test; approach reset on every landing; Studio key input: standing jump at the net → BlockTakeoff, running jump at the net / mid-court → Takeoff)
- **Problem:** take-off picks `BlockTakeoff` only when `st.holdName == "BlockReady"`. Every jump starts with Space held, so the hold is
  `JumpCharge` (priority above Ready/BlockReady) on the frame before take-off → always `Takeoff`, also at the net. Remote players the same.
- **Fix:** pure `PoseMath.takeoffShot(nearNet: boolean, approach: boolean): string` → `"BlockTakeoff"` when nearNet and not approach, else
  `"Takeoff"`; nearNet = `TouchMath.blockInNetRange(root.Position)` at take-off. Reset `st.approach = false` on landing so a remote quick
  tap (JumpCharge missed at 10 Hz) doesn't reuse an old approach flag.
- **Test:** the 4 combinations. Studio (with a T-046 pass): a standing jump within 4 studs of the net plays BlockTakeoff (log the one-shot
  name), an approach jump there plays Takeoff.

### R-017 — minor — T-046 pass 2 — Config.Anim Ready / Stance hips — toe-out out of tolerance after the wider stance
- **Status:** CLOSED (verified @ 5c1e141 — hip yaw takes back the roll's out-turn; L / R toe-out Ready 12.4 / 12.4, Stance 16.3 / 13.6, receive keys
  12.5–13.0, all within ±8; width 2.25–2.54; kneeOverToe −0.18 … −0.33 (half foot 0.5); stopping Stance L at 16.3 to avoid knee-in is the right call)
- **Problem:** pass 2 reports toe-out Ready **16.1 / 20.9** vs sheet 12 and Stance **17 / 25** vs 10 (§10.1 / §10.2) and calls it in tolerance;
  20.9 is Δ 8.9 and 25 is Δ 15 (±8). The extra out-turn comes from the hip roll 14 → 24 (the roll also turns the foot out). Duck feet read badly
  from behind and the knee-over-pinky-toe cue (§11 rule 2) depends on the foot direction.
- **Fix:** keep the width (hip roll 24) and take the extra out-turn back with hip yaw (less external rotation) until measured toe-out is
  **12 ± 8 (Ready) / 10 ± 8 (Stance)** on **both** feet; re-check |kneeOverToe| ≤ half foot and the stance width (≥ 2.0). Report L and R
  separately in the table (say which number is which).

### R-018 — major — T-045/T-046 — Config.Anim.Poses.SpikeCocked (+ blend into SpikeAction) — hitting arm curls in over the head instead of drawing back
- **Status:** CLOSED (verified @ fc20716, CI green — PoseMetrics.bow + bowFails tested; SpikeCocked R shoulder −20 / 110 / 115, elbow 80: live elbow
  up/out/back 0.21 / 0.79 / 0.40, forearm 5° tilted back, hand beside the head 1.75 out (was elbow 0.78 in front, forearm folded across); shoulder
  slerp for the cocking blend + whip (hand never within 1.60 of the centre line, elbow no longer dips below the shoulder mid-whip); contact unchanged;
  side + front captures. Elbow at the low edge (0.21) is fine — a back-tilted forearm matters more. Real key-input spike + remote view → human's
  2-player test)
- **Human, 2026-11-25 ~2:00 PM PST:** "fix the spiking arm, it's really weird, it kind of curls in on itself from the side instead of going backwards."
- **Cause:** my old §3 target (upper arm ~150–160° from vertical). Pass 1 reached it with shoulder pitch 150 (forward-up flexion), roll 20, yaw +120
  (external rotation) and elbow 100 — external rotation of an arm that's raised *forward* swings the bent forearm sideways **across/over the head**.
  A real spike cocks like a drawn bow: arm out to the side, elbow high and pulled **back**.
- **Fix:** ANIMATION_RESEARCH §3 now has the corrected cocked target and a "bow" check list; §10.5 cocked row says fit to it.
  1. **PoseMetrics:** add, in the UpperTorso frame for each arm: elbow offset from the shoulder joint (up / out / back, studs), hand offset from the
     head's centre line (out / up / back) and forearm from vertical with its tilt direction. Unit tests on hand-built CFrames (elbow drawn back
     0.5 → back = 0.5; hand across the midline → out < 0).
  2. **Refit `SpikeCocked` R arm** (start: roll ≈ +110, pitch ≈ −25, yaw ≈ +90, elbow ≈ 90–100) until every §3 bow check passes. If roll-then-pitch
     can't reach it, change the **shoulder rotation order for the spike poses only** (or generally, re-measuring every arm pose) — say which in STATUS.
     Keep the §8 clamps (ER exception 140).
  3. **Blend path:** run the checks at charge 0.25 / 0.5 / 0.75 and through the SpikeAction whip until contact: the hand must never pass over or
     across the head. If the Euler blend swings through the head, blend the arm in two steps (out to the side first, then rotate) or slerp the
     joint rotations — don't interpolate Euler angles straight.
  4. Contact / follow-through stay as fitted (hand above/slightly in front of the hitting shoulder at contact).
- **Captures (hitbox visuals off):** side view (camera override, from the hitting side) and **front view**, at charge 1 and at mid-blend 0.5, plus
  one at contact. The side view must show the elbow behind the body; the front view must show the hand beside the head, not over it.
- **Playtest:** practice Spike (key 8) with a real jump + held LMB if possible; otherwise the forced pose. Remote view in the 2-player test later.

### R-019 — major — T-052 — BodyAnimator.luau stepCharacter take-off — spike cocking starts late when LMB was held from the ground
- **Status:** CLOSED (verified @ 4c87b90 — UpperBodyYieldsTo mask on Takeoff/BlockTakeoff (pure maskUpperBody + 2 tests), blend from what's on
  screen, local cocking blend from the charge-start clock; per-frame timeline: arm moves on frame 1 in both cases (was held 0.35 s in the
  held-from-ground case), legs keep the take-off extension, bow measures equal within 0.02 stud / 2° from charge 0.37 to 1, release → Spike shot
  on frame 1. Early difference below 0.15 s comes from the start pose (dip vs airborne) — natural, keep it)
- **Human, 2026-11-25 ~2:30 PM PST:** "the animation for the swing is delayed when holding left click on the ground before you jump".
- **Cause (code read):** at take-off BodyAnimator starts the **Takeoff** one-shot (0.35 s, QuadOut, both shoulders +148, Waist, Neck, legs). T-052 now
  starts the spike charge on that same frame, but the one-shot overrides the SpikeCharge cocking hold until it ends, so the arm only starts to draw
  back ~0.35 s after the charge began (charge already ≈ 0.88) and then jumps/blends late. Pressing LMB later in the air never hit this, so T-052's
  test didn't catch it. (Take-off is also detected 1+ frames after the releaseJump clock — `isAirborne` + `vy > LAUNCH_VY`.) My miss too: T-052 should
  have required the animation timeline.
- **Fix:**
  1. When a spike charge is running at take-off (local: ActionController charging; remote: NetPose `SpikeCharge`/`Spike*`), the take-off one-shot
     drives **only Root and the legs (Hips / Knees / Ankles)**; Waist, Neck and both arms follow the **cocking layer immediately** (it blends from
     the current pose over the normal cocking blend, starting on the charge-start frame). Implement it as a per-joint mask on the one-shot (e.g.
     `OneShots.Takeoff.UpperBodyYieldsTo = { SpikeCharge = true }`), not a special case in the arm code. Same for BlockTakeoff + a block held from
     the ground if that path exists.
  2. Local player: start the cocking on the charge-start frame itself (ActionController's charge start / `OnTakeoff`), not when `isAirborne` flips.
  3. The release swing (SpikeAction) must also start within one frame of the release in the held-from-ground case (check it; fix if a one-shot blocks it).
- **Measure (both cases side by side, real key input or InputInject, sampled every frame, hitbox visuals off):** (a) LMB held from the ground
  through take-off, (b) LMB pressed 0.1 s after take-off. Print R shoulder / R elbow / the §3 bow measures and the charge vs time from charge start
  for 0.5 s, plus release → SpikeAction start. **Pass:** in both cases the arm starts moving within **1 frame** of the charge start, the bow
  measures at equal charge match between (a) and (b) within ±8° / 0.1 stud, the legs still show the take-off extension in (a), and SpikeAction
  starts within 1 frame of release. Side capture at charge-start + 0.1 s in case (a).
- **Tests:** pure helper for the mask (Takeoff with a spike charge → upper-body joints come from the hold, legs from the shot; without a charge →
  whole shot as today).

### R-020 — minor — T-053 — PoseMath.shuffle / BodyAnimator shuffleLegs — planted foot skates 0.38–0.40 stud per step
- **Status:** CLOSED (verified @ c5585d6, CI green run 236/237: legIK + shuffleFeetStep lock the planted foot; offline worst slide 0.066, Studio
  0.040–0.094 in all 5 directions ≤ 0.15; tests assert lockHip 14.036° and the 0.01 world-X sweep; A-035 landed (√(9.48² + 6²) = 11.22 < 12 ✓).
  Stance share < 0.5 approved in A-036. Left over → **R-023**: turning while planted pivots about the wrong point, Stance hold soles uneven,
  missing captures; rising-block re-run → X-004)
- **Problem:** the shuffle is a fixed sine on the hips, so the planted foot moves with the body: 0.38–0.40 stud of slide per stance phase
  (spec ≤ 0.15). At 2 studs of travel per stance phase a ±18° swing can't cover it; ±28° or CycleLength 2.6 (≈ 7.4 steps/s at 9.6 — too fast) would.
- **Decision:** keep CycleLength 4 (4.8 steps/s at stance speed). **Lock the stance foot analytically** instead of a fixed sine: during a leg's stance
  phase, remember its planted world point at foot strike and set that hip's angle each frame so the foot stays there —
  forward/back: hip pitch = `atan2(d_fwd, legLen)`; sideways: hip roll = `atan2(d_side, legLen)` (d = planted point − hip, in the character frame;
  legLen from the rig's hip→ankle at the current knee bend); knee from the hold. The swing leg moves from its lift-off point to the next strike point
  (ahead by half a cycle of travel) along the existing lift curve. Clamp to §8 (hip pitch −30 … +130, roll −30 … +50); never let the feet cross
  (spacing ≥ 0.8 × width). Remote players: same code from their root velocity (a small slide from replication jitter is fine).
- **Pass:** stance-foot slide ≤ 0.15 stud at 9.6 studs/s forward, back, sideways, diagonal (real RMB-held stance via InputInject), feet level, no
  crossing, platform still < 3°, cadence 4.8 steps/s. Captures: side + front mid-cycle for Stance and Ready (moving).
- **Tests:** pure helper: planted point 0.5 ahead of the hip with legLen 2 → hip pitch atan2(0.5, 2) = 14.04°; sideways 0.5 → roll 14.04°;
  sweep a stance phase at 9.6 studs/s → computed foot world X constant within 0.01.

### R-021 — minor — T-054 / T-045 — dive leg floor contact — legs hover 0.18 in the slide and sink 0.40 at the lunge push and the push-up
- **Status:** CLOSED (verified @ fe969c4, CI green run 244: slide +0.014..+0.023 ×5, lunge worst −0.040, push −0.008, recovery −0.005..+0.10; RootOffset on its own clock is a clean fix and tested. **Accepted residuals:** the first dive frame −0.17..−0.20 (one 16 ms physics step before any pose frame — don't move the LinearVelocity / HipHeight timing for it); DivePush Ankles 0 instead of +18. Follow-ups → **R-024** (post-dive 2-frame leg pop, hands through the floor at 0.88–0.92, slide capture))
- **Problem (T-054 STATUS, key-input dive):** the flat slide legs rest **+0.18–0.19 above the floor** (they should touch — the human asked for the
  legs to "clash back into the ground"), and the lowest leg part goes **−0.40** under the floor during the lunge push (~0.08 s) and **−0.39** as the
  knees come under in the push-up (~0.98 s). §7: no legs through the floor.
- **Fix:** slide/land legs: lower them onto the floor (small hip extension, e.g. Hips −3…−6, or Root Y for the slide keys) until the lowest leg
  part is **0.00–0.05** above the floor from the slap (+0.07) through the slide; lunge push and push-up: lift Root Y or reduce knee/hip flexion on
  those keys so nothing goes below **−0.05**. Re-check the T-046 dive rows (trunk angles) stay within tolerance after the change.
- **Pass:** per-frame lowest-leg-part height over a whole key-input dive (0 → 1.15 s) never below −0.05, and 0.00–0.05 during the slide; side
  capture of the slide with hitbox visuals **off**.

### R-022 — major (CI red) — R-019 — PoseMath.luau:805 maskUpperBody — luau-lsp TypeError, CI failing since 4c87b90
- **Status:** CLOSED (verified @ cdf0b9c — typed `{ [string]: boolean }` then frozen; analyze.sh now required in coder-prompt step 4; CI green again at 5337a88, run 234)
- **Problem:** CI run 231 fails at "Type check (luau-lsp)": `PoseMath.luau(805,7)` and `(805,24)`: *Expected this to be 'string', but got 'unknown'* —
  `for name in PoseMath.UpperBody do out[name] = holdPose[name]` iterates a table whose key type isn't known as string. R-019's STATUS lists
  stylua / selene / lune / rojo build but **not `tools/analyze.sh`**, so it wasn't run locally.
- **Fix:** type `PoseMath.UpperBody` as `{ [string]: boolean }` (typed local, then freeze — as in the 6510049 fix), or `for name: string in …`.
  No behaviour change.
- **Process:** add `bash tools/analyze.sh` (exit 0) to the required pre-commit checks in `tools/coder-prompt.md`, and list it in every STATUS
  "Checks" line — CI runs it, so a commit without it can turn main red (second time today).
- **Pass:** CI green on the fix commit; analyze.sh shows only the known GetRankInGroupAsync DeprecatedApi warning.

### R-024 — minor — R-021 / T-045 — BodyAnimator after the dive: 2-frame leg pop to identity; hands dip 0.35 into the floor mid-recovery
- **Status:** CLOSED (verified @ 87c12b1, CI green run 359: Studio dive_handoff ×5 key-input dives — lowest leg 1.15–1.6 ≥ −0.026, largest leg-joint step ≤ 12.1°, lowest hand 0.8–1.0 ≥ +0.010, base mode `a` only (no identity frame at the hand-off); DivePush Ankles +10 kept (offline +0.035, live worst −0.026); slide side capture flat on the floor line. The one-frame +0.274 root lift at Dive → Idle the Coder found → R-036)
- **Problem 1 (your R-021 STATUS, every dive, also pre-fix):** ~0.17 s after the dive ends (t ≈ 1.32–1.35) one frame shows LeftKnee's Transform
  at identity (LeftFoot −0.231), the next frame both hips, both ankles and RightKnee at identity. Visible as a leg flick on every dive. Most likely
  `writeJoints` taking the `layer.w <= 0` branch (hold switches Dive → None/Ready with w 0 for a frame, or the fade-in starts at 0) and writing
  identity, or `animatorWrote` misfiring (the FuzzyEq check reads a value the default Animator wrote at the hold switch).
- **Fix 1:** log per frame for t 1.25–1.45 of a key-input dive: hold name, layer.w, one-shot active?, and per leg joint the branch taken
  (identity / lerp from `current` / lerp from identity) and `animatorWrote`. Then fix the cause so the dive → hold hand-off blends from the dive's last
  output (no frame of identity unless the hold really is "None" and stays None). Put the cause in STATUS.
- **Problem 2:** hands go **−0.33..−0.38** into the floor at 0.88–0.92 as the arms swing from overhead to under the shoulders (§7: no limbs through
  the floor; worse since the chest is 0.17 lower).
- **Fix 2:** keep the arm swing above the floor: bend the elbows through the swing (an elbow-flex delay / ends entry, or an intermediate arm key
  between DiveSlide and DiveHandsUnder with Elbows ≈ +90 so the hands travel past the head close to the body), not by raising the chest.
- **Also:** try DivePush Ankles **+10** (within ±8 of the sheet's +18) — keep it if the toes stay ≥ −0.05, otherwise leave 0.
- **Pass:** 5 key-input dives: lowest leg point ≥ −0.05 and no joint jumping > 25° between two frames for t 1.15–1.6; lowest hand point ≥ −0.05 for
  0.8–1.0; side capture of the slide (hitbox visuals off) — run it when the human isn't in a Play session.

### R-025 — minor — T-061 — running full jump measures 15.25 (spec 14.8 ± 0.15) while its air time is exactly on spec
- **Status:** CLOSED (verified @ a8069a2, CI green run 276: launchCorrection min(vy, √(2gL − 2g(y − y0))) never boosts, once per own jump; Studio apex − standing root 12.869 / 14.708 (sprint was 15.25), taps on their recorded targets, all within ± 0.15 and air ± 0.03 — residual 0.06–0.13 low is the known engine shortfall, accepted)
- **Evidence (your T-061 table):** running full: launch vy on the first Heartbeat **70.68** = 72.318 − g/120 (same offset as the standing 65.62 =
  67.257 − g/120), air **0.983–0.984** vs 0.9822 predicted — the flight is the predicted one. A real +0.45 apex would need ≈ +3 studs/s of launch
  or ≈ +0.03 s of air. Standing full reads +0.14 with the same method. So the extra is most likely in the **reference**: "rise = max root Y − root
  Y at the Jumping state" — for a sprinting character that sample isn't the standing root height (sprint posture / HipHeight / a slope step, or the
  Jumping state lands a frame later/earlier with a different Y).
- **Fix (measure first, then decide):** re-run 2 standing + 2 sprinting full jumps on the flat floor and report **apex root Y − standing root Y**
  (the root Y while standing still on that floor, e.g. 3.0 for a scale-1 R15; not the Jumping-state sample), the root Y at the Jumping state, and
  HipHeight during the sprint. If apex − standing is within 14.8 ± 0.15 → close with the numbers, no code change. If not → per-frame
  `floatFraction` / force trace for one sprint jump and find the term; don't add a measured fudge.
- **Pass:** standing 13.0 ± 0.15, running 14.8 ± 0.15 measured from the standing root height.

### R-026 — minor — T-048 — a sideways serve at full depth always goes out / hits the antenna (MaxYawDegrees 30 vs court width)
- **Status:** CLOSED (verified @ 0ebce50: serveTarget clamps |z| to halfWidth − SideMargin 1.5 = 29; ±60 aim at full depth lands IN at z ±29, crossing |z| 16.0 < 29.75, no antenna fault)
- **Problem (X-007):** aim 60° → clamped to 30° → at LongDepth 39 the target is z −50.8 while the court half-width is 22.5, so the ball crosses the
  net plane at z −28.3 → antenna fault. Any yaw past ≈ atan(21.5 / (39 + 48)) ≈ 14° at full depth is out — the clamp should be about the
  landing point, not a fixed angle.
- **Fix:** in `serveTarget` / `serveDirection`, after the depth is chosen clamp the target's lateral offset to **±(Court.halfWidth − Serve.SideMargin)**
  (new TUNE `SideMargin = 1.5`), keep MaxYawDegrees as an outer bound; recompute the direction from the clamped target. Same for T-049's jump serve.
- **Tests:** aim 60° at full depth → target z = −(halfWidth − 1.5) (−21.0 today; the T-063 value after it), lands IN, net-plane crossing |z| <
  halfWidth (inside the antennas); level aim unchanged.

### R-027 — major (standing animation rule) — BodyAnimator take-off one-shot starts 3 frames after Humanoid Jumping
- **Status:** CLOSED (verified @ 983abd0 + Studio timeline @ a8069a2: take-off shot starts 0.1–0.2 ms after the Jumping event on 8 / 8 jumps (was +3 frames). Remote 2-player look → human)
- **Problem (X-005 item 3):** two standing full jumps: Space up f86 → Jumping f87 → Freefall f88 → **Takeoff one-shot f90 (+3)**; landing is +1 ✅.
  Rule (TASKS header, human 2026-11-25): a pose must start within one frame of its gameplay event. Cause (your diagnosis, agreed): Takeoff waits
  for `isAirborne` **and** `velocity.Y > JumpMath.LAUNCH_VY`, which lags the Humanoid state by 1–2 frames.
- **Fix:** local character: start the take-off one-shot on `Humanoid.StateChanged → Jumping` (CharacterController already owns the release; the
  release frame is the event). Keep the velocity rule as the path for remote players (they don't get our state events reliably) and as a fallback.
  Don't double-start (one take-off per jump; the later trigger is ignored if the shot is already running). Check the R-016 block / approach
  choice still uses the take-off-moment inputs and T-052's "LMB held → spike charge at take-off" still starts on the same frame.
- **Pass:** 3 standing + 2 sprint full jumps: Takeoff one-shot starts on the Jumping frame or the next (≤ +1) for the local player; a 2-player
  check (human) shows the remote take-off within ~0.1 s of the remote jump. Before / after timeline in STATUS.

### R-028 — major (blocks every Studio check) — Rojo 7.7.1 crashes on a file change in src/shared/Config.luau ("Access is denied", then a panic)
- **Status:** CLOSED (verified @ 6248592 / e3dc41d: cause reproduced on an isolated copy — only a rename-over write panics 7.7.1 (3/3, exit 1); in-place / delete-recreate / git stash / stylua / Edit all survive; upstream rojo-rbx/rojo#1338 open, 7.7.1 still latest → stay; keepalive logs `ROJO PANIC`; coder-prompt bans rename-over writes and pulls only at iteration start / before push; one HUMAN line per outage; plugin autoReconnect only on place open, Sync Reminder gives a one-click Connect. Pass 2: Rojo stayed up through a full iteration and Studio Config matches disk. The forced-crash restart check on the real keepalive → human (HUMAN.md item 4), optional)
- **Evidence (human screenshot, 2026-11-25 ~7:15 PM PST, a manual `rojo serve` in PowerShell in C:\Users\Ahmet\Documents\project-net):**
  `[ERROR librojo::change_processor] Snapshot error: failed to query metadata of file …\src\shared\Config.luau — Caused by: Access is denied.
  (os error 5)`, then `Rojo crashed! … called Result::unwrap() on an Err value: Os { code: 2, kind: NotFound … } in src\change_processor.rs line 172`.
  The file was being replaced while Rojo read it (a Coder edit / `git pull --rebase` / stylua rewrites Config.luau: delete + recreate or a
  locked temp file; Defender scanning can also hold it). This is why Studio has had none of T-058 / T-063 / T-065 / T-069 / T-070, and why
  rojo-ensure was needed (and denied) in the Coder's session.
- **Fix:**
  1. **Make the keepalive the only way Rojo runs** (T-050's `rojo-keepalive.ps1` restarts within ~2 s and logs the panic). Check that
     `Start ProjectNET.bat` → `start.ps1` starts the keepalive even when a stale Rojo window exists, and that a crashed Rojo is detected
     (port stops answering) and restarted. Reproduce: run the keepalive, then rewrite Config.luau 20× quickly (e.g. `git stash; git stash pop`
     or a delete-and-recreate loop) → Rojo may panic → keepalive restarts it → report the log lines.
  2. **Check for a Rojo release that fixes the change_processor unwrap panic** (rojo-rbx/rojo releases / issues: search "change_processor
     unwrap NotFound" / "Access is denied os error 5"). If a newer 7.x fixes it, bump `rokit.toml` and report the release note line. If not,
     keep 7.7.1 and rely on 1.
  3. **Reduce the churn:** in the Coder loop, write files in place where possible (stylua `--check` before rewriting; avoid delete-then-create of
     the same file), and do `git pull --rebase` only at the start of an iteration (not mid-edit).
  4. **Studio side:** after a restart the Rojo plugin must reconnect. Check whether the installed plugin has an auto-reconnect option; if it
     doesn't, the Coder's iteration should detect "Studio Config ≠ disk Config" (it already does) and add ONE HUMAN.md line per outage (not per
     iteration) asking for Rojo → Connect.
  5. Ask the human (HUMAN.md) to allow `tools/rojo-ensure.ps1` in the Coder session's permissions so it can restart Rojo itself.
- **Pass:** a forced crash restarts within ≤ 5 s with the log entry; one full Coder iteration (edit + stylua + git pull/push) with the keepalive
  running ends with Rojo still serving and Studio's Config equal to disk.

### R-029 — major (input dropped) — ActionController: LMB pressed just after Space release (before FloorMaterial = Air) never starts the spike
- **Status:** CLOSED (verified @ 482d17c: TouchMath.spikePressKind tested (release +0…+3 on the floor → air, landed / walk-off / grace over → ground); jumpReleasedAt set in OnTakeoff, cleared after airborne-then-floor; on-floor air press uses startSpike(now) with the T-052 grace. Studio: presses at release +0/+1/+2/+3/+5 frames all start the SpikeCharge hold the next frame (14–17 ms) and play the Spike one-shot on release. Gap audit: same-frame press before OnTakeoff goes the T-052 path ✓, landing frame → ground ✓, blocked jump → floor cancel after 0.15 s ✓. T-052 regression rerun owed with T-072 (the human's dives interfered))
- **Evidence:** human, 2026-11-25 ~7:45 PM PST, with an 11.7 s Studio clip: "there's a moment where if I hold left click after I've just let go of
  Space, in that moment it won't play the spiking section".
- **Cause (code, ActionController.luau ~909–935 + OnTakeoff ~825):** `releaseJump` calls `OnTakeoff(at)` on the release frame. An LMB press that
  arrives **after** that call but while `Humanoid.FloorMaterial` is still not `Air` (the 1–3 frames before the root leaves the floor) takes the
  ground branch: `lmbHeldFromGround = true` "charges at our take-off, if still held" — but the take-off has already happened, so nothing ever
  starts the charge. No SpikeCharge pose, no spike (the release does nothing: `spikeCharging` is false). Pressed one frame earlier it works
  (T-052 path); a few frames later it works (air path).
- **Fix:** remember the last own-jump release (`jumpReleasedAt` from OnTakeoff, cleared on Landed). A PrimaryHit press while **not airborne but
  within our released jump** (released and not yet landed, or `os.clock() − jumpReleasedAt ≤ Spike.TakeoffGrace`) is an air press:
  `startSpike(os.clock())` at once, with the same TakeoffGrace floor-cancel protection T-052 uses (`spikeLandingCancels`). Serve / stance /
  toss branches keep priority as today (not airborne + holding serve etc. are unaffected — the player can't have released a charged jump while
  holding the serve ball… check and say). Put the decision in a pure helper (e.g. `TouchMath.spikePressKind(airborne, releasedAt, now, grace,
  landed)` → "air" | "ground") and use it in the input handler.
- **Tests:** helper table: press before release → ground (T-052 path); press at release +0 / +1 / +2 / +3 frames while FloorMaterial not Air →
  air; press after landing → ground; press 0.5 s after a walk-off (no own release) → ground until airborne.
- **Pass (Studio, animation standing rule):** for presses at release + 0, 1, 2, 3, 5 frames (InputInject): every one starts the charge and the
  SpikeCharge / cocking pose within one frame of the press (or of the take-off if later), and a release then plays the Spike one-shot; before /
  after timeline in STATUS.

### R-030 — major (input dropped; found by the rotating spot-check, CharacterController) — Space pressed just before landing never starts a jump charge
- **Status:** CLOSED (fixed by T-072 (e) @ 20436a4: pending held Space starts the charge on the touchdown frame, clock from the floor; harness row −3…+3 ✓; Studio: JumpCharge 15 ms after landing. LandBuffer tap left off — fine)
- **Problem (CharacterController.luau ~571–580):** `InputController.Changed` → `Jump` down starts `charging` **only if `isGrounded(h)` at the
  press**. A Space press 1–3 frames (or any time) before touchdown, held through the landing, never starts a charge — the player has to release
  and press again. Releasing then does `releaseJump()` → `not charging` → nothing. Players naturally press jump right before they land (back-to-
  back jumps, block → re-jump); today that input is silently dropped. Dive already solves the same thing with `Dive.LandBuffer`.
- **Fix:** a pure helper (e.g. `JumpMath.chargeStartOnLand(heldNow, pressedAt, landedAt, buffer)`): when Jump is **held at touchdown** (pressed while
  airborne and not released), start `charging` at the touchdown frame (`chargeStart = landedAt`, so the charge time runs from the floor, not from
  the press) unless Recharge is held / diving / the dive hit this landing. Optional `Jump.LandBuffer` TUNE (0.15 s, in TuneList): a press-and-
  release that happens entirely in the last 0.15 s before touchdown becomes a tap jump on touchdown (charge 0) — say if you think it feels wrong
  and leave it off.
- **Tests:** helper table at −3 … +3 frames around Landed: held through landing → charge starts at the landing frame (charge 0 then rising);
  pressed and released before landing outside the buffer → nothing; inside the buffer → tap jump on touchdown (if implemented); pressed after
  landing → normal; Recharge held → nothing.
- **Pass (Studio):** jump, press Space at landing − 3 / −1 / +0 / +1 frames and hold 0.3 s → a charged jump every time, JumpCharge dip pose
  within one frame of touchdown (standing animation rule).

### R-031 — major (pose late; rotating spot-check, BodyAnimator) — re-jump released on the first input after touchdown: no Takeoff, a stray Landing, Takeoff 2–3 frames late
- **Status:** CLOSED (both entries fixed @ 843413d by Coder A: pure PoseMath jump-edge steppers (localJumpEdge, landingShot), AnimEdgeSim harness −3…+3 × jump / walk-off × hook before / after, mutation check fails the old rules in exactly the two reported ways. Studio: the race isn't reachable in our frame order (old and new code both correct live) — kept as a tested guard for hook order / deferred signals. Approach flag re-derived from speed on landedFirst: approved)
- **Problem (BodyAnimator.luau ~664–678 and the `StateChanged` hook ~951–959):** the local Takeoff one-shot starts from
  `Humanoid.StateChanged → Jumping` only if `PoseMath.stateTakeoff(st.jumpShot, st.airborne)`, and `st.airborne` / `st.jumpShot` are only
  refreshed in `stepCharacter` (PreSimulation). Timeline for a Space held through touchdown and released one frame later:
  physics of frame L sets FloorMaterial ≠ Air → Heartbeat L: CharacterController starts the charge (T-072 e) → input phase of L+1: release →
  `releaseJump` → `ChangeState(Jumping)` → the hook runs **before** BodyAnimator's L+1 step, so it still sees `st.airborne = true,
  st.jumpShot = true` (the previous jump) → `stateTakeoff` = false, no Takeoff. Then PreSimulation L+1 sees the floor → **Landing** one-shot
  (the previous flight was ≥ LandMinAir) and `jumpShot = false`; the root leaves the floor at L+2/L+3 → `edgeTakeoff` finally starts Takeoff
  **2–3 frames after the gameplay take-off**, with a Landing absorb flashed in between. Same for any jump whose `Jumping` arrives before the
  animator has processed the landing. (If `StateChanged` turns out to fire after PreSimulation in this order, the bug can't happen — the Studio
  check below decides; report either way.)
- **Fix:** a pure helper `PoseMath.localJumpEdge(stAirborne, jumpShot, floorAirborne) → (landedFirst: boolean, startTakeoff: boolean)`: in the
  Jumping hook, read the floor now (`isAirborne(st, true)`); if `st.airborne` and the floor says grounded, this frame's landing hasn't been
  processed yet → settle it first (`st.airborne = false`, `st.jumpShot = false`, `st.approach = false`, **no** Landing one-shot — the take-off
  replaces it), then `startTakeoff`. The PreSimulation edge must then see no landing edge (st.airborne already false) and no second Takeoff
  (`jumpShot` true). Keep `stateTakeoff`'s "already in the air with this jump's take-off running" rule for genuine mid-air Jumping events.
- **Tests:** helper table: (airborne, shot running, floor grounded) → land-then-takeoff; (grounded, no shot) → takeoff; (airborne, shot, floor
  airborne) → none. Add an InputSim / InputWindows row **"Jump release × Landed (Space held from the air)" at −3 … +3** that also drives the
  animator edge logic: Takeoff on frame max(release, landing) + ≤ 1, never a Landing one-shot after a release on the floor, exactly one Takeoff.
- **Pass (Studio):** hold Space from the air, release on touchdown +1 / +2 / +3 frames (InputInject): `NetAnimTakeoffAt` ≤ 1 frame after the
  release, `NetAnimLastShot` never `Landing` between them. Before/after timeline in STATUS (standing rule 2).

### R-032 — ✅ CLOSED 11:20 AM PST Nov 30 (scheduled run; A, 6e6c114, adapted to T-096 part 2's hold-to-charge set: a set pressed with `DiveMath.remaining` in (0, `Dive.PressCarry` 0.1] is stored (`carrySet`, last press wins, the carried key's release marks `released`) and starts the charge on the DiveResume frame (+ SetRelease in the same frame for a tap). Audit of the edges: a press after the dive end but before this frame's resume clears the carry and sets normally (no double SetStart); a release in that gap marks the tap; the other key's release falls through (no charge running → nothing). Cleared on reset / onDiveStart / cancelCharges. `diving` and `diveRemaining` both read `DiveMath.busy` edges. InputWindows −3…+3 at 30 / 60 / 144 + 5 hand mutations. CI green on c3db8c9). Was: minor (input dropped; a T-072 matrix "d" cell I don't accept) — Set pressed in the last frames of a dive is lost
- **Status:** CLOSED (see title). Was: OPEN (lane B; can share an iteration with the A-042 serve-toss fix — same file)
- **Problem 1 (InputLogic.onInput line 165):** every press while `env.diving` returns `{}`. Jump, Dive, held RMB and held LMB already carry
  over the dive end (T-072 d / e), but F / R are press-only: a Set pressed 1–3 frames before the recovery ends is silently lost, while the same
  press 1 frame later arms the set buffer. Matrix row "SetForward press × dive end" −3…−1 = d; that's a dropped input, not a design.
- **Fix 1:** `Dive.PressCarry` (`TUNE 0.10 s`, in TuneList → Dive): a SetForward / SetBackward press while diving with
  `DiveMath` remaining time ≤ PressCarry is remembered (`s.carrySet = "Set" | "BackSet"`, last press wins); the `DiveResume` frame in `step`
  emits it (→ `trySet`, which fires now or arms Set.BufferTime as usual). Earlier presses stay locked (T-024). Needs `env.diveRemaining`
  (seconds, 0 when not diving). Clear `carrySet` on reset / dive start.
- **Tests:** InputWindows: "SetForward press × dive end" −3…+3 all ✓ (one set, on the DiveResume frame for −3…−1); a press at end − 0.2 s
  stays dropped (d, T-024). 0 gaps.

### R-031 (duplicate) — minor (spot-check: BodyAnimator) — a jump released on the landing frame: Landing one-shot overwrites the take-off, take-off restarts 2–3 frames late
- **Status:** CLOSED (both entries fixed @ 843413d by Coder A: pure PoseMath jump-edge steppers (localJumpEdge, landingShot), AnimEdgeSim harness −3…+3 × jump / walk-off × hook before / after, mutation check fails the old rules in exactly the two reported ways. Studio: the race isn't reachable in our frame order (old and new code both correct live) — kept as a tested guard for hook order / deferred signals. Approach flag re-derived from speed on landedFirst: approved)
- **Problem (BodyAnimator.luau ~664–677 + R-027 StateChanged hook):** for the local player the take-off one-shot starts on `Humanoid.Jumping`
  (R-027) and sets `st.jumpShot = true`. If our jump is released in the **same frame the character touches down** (now reachable: R-030 / T-072
  start a pending charge on the touchdown frame, and a quick tap releases it within 1–2 frames), `stepCharacter` still sees `not airborne and
  st.airborne` on that frame → `startOneShot(Landing)` replaces the just-started Takeoff and clears `st.jumpShot`. Two–three frames later the
  airborne edge sees `jumpShot == false` and starts Takeoff again through the fallback → the Landing pose flashes and the take-off is late
  (the same class as R-027 / R-029: a pose not starting within one frame of its gameplay event).
- **Fix:** in the landing branch, if `st.jumpShot` is set by a take-off that started **at or after** the frame the character last touched the
  floor (i.e. the jump was released on / after this touchdown), skip the Landing one-shot and keep `jumpShot`; put the decision in a pure helper
  (`PoseMath.landingShot(jumpShotStartedAt, touchdownAt, airSince, landMinAir)` → "Landing" | "BlockLanding" | nil) and add rows to the
  T-072 harness for **animation transitions**: Jumping event at touchdown −3 … +3 frames → exactly one Takeoff, no Landing after it, Takeoff
  within one frame of Jumping.
- **Pass (Studio):** hold Space through a landing, tap-release on the touchdown frame and +1 / +2 frames (InputInject): `NetAnimLastShot`
  shows Takeoff ≤ 1 frame after Jumping, never Landing after it; before / after timeline.

### R-033 — major [FIXED: Fix 2 @ b26c757 (A), Fix 1 @ 0dcfdb4 (B), verified 4:28 AM PST; Coder B's deviation tossRmbHeld = env.bumpDown is CORRECT (accepted). Studio Pass owed (A): touchdown −2/0/+1 presses] (input dropped; rotating spot-check #5: ServeService + the serve branch of InputLogic) — a serve toss pressed in the last air frames before touchdown is lost (and one pressed just after touchdown may be refused by the server)
- **Status:** OPEN (lane B for part 1 and part 2 (both pure + server, no Studio needed); X-008 DONE → Fix 2 revised below; Pass is lane A. Coder A: after T-076 if Coder B still isn't running)
- **Problem 1 (client, `src/shared/InputLogic.luau` onInput lines 168 / 176):** the toss branches require `not env.airborne`. While the player
  holds the serve ball (NetServeHold) there is no live ball (ServeService:GiveBall clears it), yet an LMB press in the air falls through to
  `pressIsAir` → a spike charge with nothing to hit, and an RMB press goes to the air block. A holder who hops and presses LMB / RMB 1–3 frames
  before touchdown gets no toss at all; the same press 1 frame later tosses. Same class as R-030 (Space just before landing). T-072's matrix has
  `lmb_x_servehold` (ball given) and `lmb_x_tosslive`, but no "toss press × Landed while holding" row.
- **Fix 1:** new `State.pendingToss: { kind: "Floater" | "Jump", at: number }?`.
  - onInput: PrimaryHit / BumpStance **down** while `env.airborne and env.holdingServe` → `s.pendingToss = { kind, at = env.now }` (last press wins),
    return `{}` — no spike charge, no block (there is no ball to spike or block while holding).
  - step: if `s.pendingToss` and `not env.airborne`: if `env.holdingServe` and `env.now − at ≤ Serve.TossLandBuffer` → emit `TossFloater` /
    `TossJump` on that touchdown frame (set `tossRmbHeld` for Jump exactly as onInput does today), then clear; otherwise just clear.
    Also clear on reset and when holdingServe goes false. Releasing before touchdown does not cancel (the toss is press-triggered).
  - `Serve.TossLandBuffer = 0.12` (`TUNE`, s, comment "R-033: a toss pressed this long before touchdown fires on the touchdown frame"),
    TuneList → Serve (standing rule 1).
- **Tests (InputWindows, standing rule 3):** rows "LMB press × Landed (holding the serve ball)" and "RMB press × Landed (holding)" at −3…+3:
  exactly one toss each, on the touchdown frame for −3…−1 and on the press frame for 0…+3; zero SpikeStart / block effects in every cell.
  Plus: a press 0.30 s before touchdown → no toss and no spike charge (expired, design); a press in the air, then the ball taken away
  (holdingServe false) before touchdown → no toss.
- **Problem 2 (server, `src/server/Services/ServeService.luau` groundedRoot line 57 / refusal line 128) — needs X-008 evidence first:**
  the server decides "grounded" from its own view of the Humanoid state / FloorMaterial of a client-owned character. If that view trails the
  client's touchdown by a frame or more, a toss sent on the touchdown frame (or by Fix 1's pending toss) is refused with
  `Serve toss refused: … not grounded` and silently lost (the client already played the ServeToss pose).
- **Fix 2 (only if X-008 shows the server's grounded edge ≥ 1 frame after the client's):** keep the state / FloorMaterial checks and also
  accept when a downward `Workspace:Raycast(root.Position, Vector3.new(0, −(hip + half + slack), 0), params)` hits the floor, where
  `hip = humanoid.HipHeight`, `half = root.Size.Y / 2`, `slack = Serve.TossGroundSlack` (`TUNE 0.5` studs), `params.FilterType =
  Enum.RaycastFilterType.Exclude` with the character in `FilterDescendantsInstances`. Put the decision in a pure
  `TouchMath.serveTossGrounded(stateGrounded: boolean, floorAir: boolean, gap: number?, hip: number, half: number, slack: number): boolean`
  (gap = root Y − hit Y, nil = no hit) and table-test: state grounded → true; FloorMaterial not Air → true; air with gap = hip + half + 0.3 → true;
  gap = hip + half + 0.8 → false; no hit → false. Log which check passed (`grounded=state|floor|ray`). A raycast that reaches 0.5 stud
  below the feet can't be used to toss from a jump (p0 rises ≤ 0.5), so it's no exploit.
- **X-008 result (Coder A, 7237a8c, reviewed 9:38 PM PST) → Fix 2 is ON, revised:** the server's `Landed` state trails the client's
  touchdown by ~2 frames (≈ 8 frames at 0.1 s replication lag) and a touchdown-frame toss was refused live. The server's FloorMaterial is
  0.2–0.3 s late on landing **and 0.2–0.5 s late on take-off**, so the `FloorMaterial ~= Air` check is stale both ways: it does not help at
  touchdown and it lets a toss sent from the first 0.2–0.5 s of a jump pass (a modified client could toss mid-air). Revised Fix 2:
  - grounded = **state grounded or ray** (drop the FloorMaterial term from `groundedRoot`; keep the signature
    `TouchMath.serveTossGrounded(stateGrounded, gap, hip, half, slack)` without `floorAir`; table rows as above minus the FloorMaterial row,
    plus "state Freefall, FloorMaterial WoodPlanks, gap = hip + half + 2 → false").
  - **Toss origin from the floor:** when the ray hits, build p0 from the standing root height `hitY + hip + half` (keep the root's X / Z and
    facing), not `root.CFrame` Y. X-008 measured p0.Y 11.34 at +1 frame vs 10.53 at +2 (the server root was still above standing height), i.e.
    the same press made a toss 0.8 stud higher. Pure helper `TouchMath.serveTossOrigin(rootCFrame: CFrame, standY: number?): CFrame`, test:
    standY nil → unchanged; standY = Y − 0.8 → same X / Z / LookVector, Y lowered 0.8.
  - TouchService's T-019 sample flags are out of scope (permissive by design: groundedX only needs the take-off X, which the ~1-frame state
    edge already gives).
- **Pass (Studio, lane A, with X-008):** holding the floater ball, hop and press LMB at touchdown −2 / 0 / +1 frames (InputInject) → exactly one
  `[NET] Serve toss Floater` each, no `refused` line; same for RMB (Jump).

### R-035 — minor (latency feel; rotating spot-check #6: BallRenderer + the toss send in ActionController) — the local player's serve toss is not predicted: the ball sits in the palm for a round trip, then pops up mid-path; a refused toss is silent
- **Status:** **CLOSED in code 12:15 PM PST Nov 30 @ 4c7b23d (Coder A)** — read in full: one builder `TouchMath.buildToss` on both sides; a Player's toss starts at `tossStart(clientTime)` (clamped to MaxRewind like a touch), echoes requestTime and is issued at t0 (so the tosser's own hit pressed within a trip isn't `stale`; nobody else may touch a toss); bots unchanged (receipt, no echo → hashes safe); every refusal with a finite clientTime answers `TouchRejected toss_*`; `tossCancelTarget` hides a prediction with no server path (no ghost toss) and gives the held ball back; `ownTossOverride` ends by itself when NetServeHold clears; BodyAnimator's `ownTossRefused` is local-only (`isLocal` branch) and reset by the next toss PoseEvent; a toss echo is not a touch (FeedbackMath). A–L: E ok (one more `os.clock` = latency timer), D ok (reject / timeout / hide() / respawn clear the override), L ok (InputLogic's R-127 echo gate stops a second toss). The ground-wait path starts the toss at most MaxRewind back, so a long wait shows as a correction, as A says. CI green on f40c54b. **Studio Pass owed (lane A):** lag 0.1 floater + jump toss correction ≤ 0.05, a forced `toss_not_grounded` refusal (held ball back, no ghost, pose ends), 2-client look.
- **Problem (`ActionController` lines 625–634, `BallRenderer` renderHeldBalls line 141 / onTrajectory line 219, `ServeService` onToss):**
  every touch is predicted (T-017) but the toss is not. On `TossFloater` / `TossJump` the client fires `Net.ServeToss { kind }` and plays the
  ServeToss pose at once, but the held ball stays drawn at `serveCarryPoint` until the server's `NetServeHold = false` replicates, and the toss
  is drawn only when the server's `BallTrajectory` arrives, at `positionAt(serverNow)` — i.e. already one full round trip along its path. At
  0.1 s replication lag (X-008 measured ~130 ms one way in Studio) the hand throws an empty palm, the ball hangs ~0.13–0.26 s, then appears
  2–4 studs up. Studio at 0 lag hides it. And when the server refuses the toss (`not grounded`, rate limit) the client gets no answer: the
  pose played, nothing happens, no log on the client.
- **Fix:**
  1. Payload: `Types.ServeTossPayload = { kind: string, clientTime: number }` (server: `clientTime` is untrusted, only echoed; ignore if not a
     finite number).
  2. Pure `TouchMath.predictToss(root: CFrame, kind: "Floater" | "Jump", t0: number): Trajectory` — the same p0 / v0 / Toss feel the server
     builds (share the code: ServeService calls it too, so offline error is 0 by construction). Test: equals the server's construction field by
     field for a level and a 30°-yawed root, both kinds.
  3. Client, on `TossFloater` / `TossJump`: `BallRenderer:PredictToss(traj, clientTime, kind)` — like `Predict` but allowed with
     `authoritative == nil` (the ball is cleared while holding) and it hides the local player's held ball at once (local override until the
     attribute goes false or the prediction is cancelled).
  4. Server: the toss `BallTrajectory` echoes `requestTime = clientTime` (as touches do, R-005) so `onTrajectory` takes the "our answer" blend
     path (not "another touch won"). On a refusal fire `Net.TouchRejected` to that player with `{ clientTime, reason = "toss_not_grounded" |
     "toss_rate" }`.
  5. `cancelPrediction` with `authoritative == nil` must **hide** the ball and restore the held ball (today it leaves the prediction drawn —
     a ghost toss on a refusal or timeout).
- **Tests:** predictToss = server construction (above); a BallRenderer state test if feasible in lune, else a pure helper
  `Reconcile.tossCancelTarget(authoritative: boolean): "hide" | "server"` (nil auth → "hide"). InputWindows: no new rows (the press path is
  unchanged; R-033 adds the touchdown rows).
- **Pass (Studio, lane A):** `IncomingReplicationLag` 0.1 (restore 0): floater and jump toss → the ball leaves the palm on the press frame,
  `[NET] Reconcile Toss: correction ≤ 0.05 studs`; a refused toss (force the server's grounded check false via `execute_luau`) → the held
  ball comes back, no ghost ball, client log `Prediction cancelled (rejected toss_not_grounded)`. Captures before / after at 0.1 lag.
- **Spot-check notes (no gap):** held balls are keyed by character and cleaned when not seen (respawn / leave OK); the server's TakeBall
  (attribute false) is set before SetTrajectory, so at 0 lag there is no frame with both or neither ball; prediction timeout / reject paths
  are fine for touches (auth always non-nil there).

### R-057 — minor (T-083 in-game review @ 75a67ed, scheduled 5:15 run; classes B / D) — the human's ball-calling view uses the stale server FloorMaterial; the bump-stance hand-off leaves a teammate's queued touch in flight; Tune `Bot.Difficulty` no longer does anything in game
- **3:12 PM addendum (after R-064):** `BotService.humanView` (ball calling) still reads the live server root, ~0.23 s stale. Read the human's
  position / velocity through `RootReportService:Latest` (the same `humanReadout` part 5 uses), with the server root as the fallback. A row:
  a sprinting human 2 studs closer to the ball than a bot teammate wins the call.
- **Status:** **FIXED in code 9:55 PM PST** (A, 98f75e0): one root-height `playerAirborne` (no FloorMaterial left), `humanViewOf` / `yieldToHuman` read `humanReadout` (the 3:12 addendum), a yield drops queued touches (`BotLatency.dropWhere`, both edges tested ±3 frames, mutation-checked), Tune label fixed. Owed: the real-input bump-stance row in the human's 2-client test. Was: OPEN — **Coder A, with R-056** (same file, small; its Pass rides on the owed real-input bump-stance hand-off row).
- **1. `humanView` airborne (`src/server/Services/BotService.luau` ~285):** `humanoid.FloorMaterial == Air` on the server is 0.2–0.5 s stale
  both ways for a client-owned character (X-008; the reason R-033 Fix 2 / `TouchMath.serveTossGrounded` dropped it). For up to 0.5 s after the
  human lands, the brain thinks the human is `busy` and gives a teammate a ball the human was fastest to; after take-off it can still count the
  human as standing. The same file's `opponentBoxes` (~1047) already uses `StillpointMath.rootAirborne(root.Y, standY,
  Config.Net.AirborneHeightMargin)`. **Fix:** one local `playerAirborne(root): (boolean, number)` (returns airborne + standY) used by both
  `humanView` and `opponentBoxes`; no FloorMaterial anywhere in BotService.
- **2. `yieldToHuman` and requests already sent (~ new `yieldToHuman`):** clearing the task and `press` stops future presses, but a touch the
  teammate decided in the last `Bot.VirtualLatency` (0.06 s) is still queued in `b.out` and is delivered → the bot touches the ball the human
  claimed (A-047: "no bot ever takes a ball the human has already pressed for"). **Fix:** when a body yields, drop its undelivered `touch`
  messages from `b.out` (a `BotLatency.dropWhere(queue, pred)` helper, pure, with a test) and log `dropped n queued touch(es)`. Leave stance /
  movement messages alone. Table test (pure, on the decision): human stance seen at the bot's decide time −3 / 0 / +3 frames → the bot's touch
  is delivered / dropped / dropped.
- **3. Tune `Bot.Difficulty`:** in game every level now comes from `levelOf` (teammates 1, opponents `Bot.PracticeDifficulty`), so the P-menu
  "Bot difficulty (1 = max, no noise)" row changes nothing in Studio (it only feeds MatchSim / tools when `w.difficulty` is nil). **Fix:** rename
  the TuneList label to "Sim bot difficulty (MatchSim / tools)" — keep the key, MatchSim uses it.
- **Pass:** fold into the owed T-083 real-input hand-off row: a real-input W receive where the human holds RMB on a teammate's spot →
  `leaves the ball to` + no bot touch on that ball (×5, one within 3 frames of the bot's decide); land from a jump next to a free ball → the
  log shows the human as the owner within 1 frame of touchdown (print the ball-calling owner once per trajectory).

### R-056 — minor (T-083 in-game review; class H multiplayer) — a second human in Bots mode has no lineup slot and is invisible to ball calling
- **2:45 PM addendum (T-090 part 8 @ e4ccc42):** `BotService.commitDefenders` adds every `Players` root as an opponent only when the
  hitter's team `~= HUMAN_TEAM`. With R-056, humans can be on either team: take each human's team from its lineup slot, skip the hitter's
  own teammates, add them as opponents of the other team's hitter. A row: human on team B, bot hitter on team A sees it.
- **Status:** **FIXED in code 9:55 PM PST** (A, 98f75e0 / 30217df): `humans` list + owner, side-A players join at start, key 4 joins mid-session (applied at the next rally), leave → a mate fills the slot at the next rally, ownership passes, the serve rotates to human slots, opponentBoxes / commitDefenders use `teamOf`, label "you + friend vs 6 bots". Solo rows ✅. **Owed: the human's 2-client test (HUMAN.md).** Was: OPEN — **Coder A, after R-055** (with the human's 2-player test in HUMAN.md; the human's goal is "me and a friend" vs bots).
- **Problem (`BotService` @ 75a67ed):** `human` is one player (`setMode(player, …)`); `humanView()` adds only that player to the brain.
  Any other player on the server:
  - is not in the lineup, so it never gets a slot, a rotation turn, or the serve;
  - is missing from team A's `view()`, so teammate bots run through it and take balls it is closer to (and its touches still count for
    team A in Rules, so team A can be called for a double touch the brain never planned);
  - pressing key 4 replaces `human` and respawns all bots mid-rally.
  (Opponent block boxes already include every player — that part is right.)
- **Fix:**
  - `humans: { Player }` instead of one `human`: every player on the court side A when Bots mode starts (or who presses key 4 while it is on)
    joins team A. `BotsN` = N v N: team A = the humans + (N − #humans) mates (min 0); lineup slots for humans 2, 3, … (setter slot 1 stays a
    bot when there is one).
  - `view()` adds a `humanView` for each, each with its own slot / role / position; rotation and `GiveServe` per slot.
  - key 4 from a second player while Bots is on = join (no respawn); a player leaving frees the slot and a mate takes it at the next rally
    (or `Off` when the last human leaves).
  - `NetPracticeOpponents` unchanged; the label shows "you + friend vs N bots" from a new `NetPracticeHumans` count attribute.
- **Tests (pure):** a `PracticeMath.lineup(nHumans, n)` table: (1, 6) → humans {2}, mates 5 · (2, 6) → humans {2, 3}, mates 4 ·
  (2, 1) → humans {1, 2}, mates 0 (2 v 1 is allowed, practice) · (0, 6) spectate.
- **Pass (Studio, 2-player Local Server via MCP):** Bots6 with 2 players → 4 mates + 2 humans vs 6; both appear in `formation`; the bot nearest
  the second player's ball leaves it when that player holds the bump stance; a side-out rotates the serve to player 2's slot; player 2
  leaving mid-rally → a mate fills slot 3 next rally, no error.

### R-055 — major (T-083 in-game review; sim / game parity) — Studio 6v6: 0 block touches in 17 rallies; the headless sim says 41 %
- **Status:** **CLOSED 3:22 PM PST** (Coder A, c349878): Bots6 52 rallies with AimCommit, `aim_uncommitted` 0. Studio block touch 11.4 % / stuff 4.3 % vs sim 8.1–10.8 / 4.2–6.6 → within ±10. Knife-edge pile gone (2 / 65 at 0–0.1 studs). 7 / 8 blocks server-resolved. Kill 68.6 % vs sim 58–59 % is **unresolved**, not noise: 1 σ ≈ 5.5 points at n = 70, so the gap is ≈ 1.7 σ. Also the configs differed (sim used Stillpoint, Studio didn't). Re-check with ~300 Studio attacks or decision-level parity (T-098). Was: OPEN — **Coder A, right after the R-037 lag Pass**, and build T-084's RecorderService as part of it (this is what it's for).
- **Evidence:**
  - Studio 6v6 at difficulty 1, 17 rallies @ 75a67ed: **no block touch at all**, every attack scored.
  - The headless sim with the same brain (T-084 report, 884 attacks): block touch **41.3 %**, stuff-blocked 38.1 %.
  - At 41 % per attack, 0 in 17 has probability ≈ 0.59^17 ≈ 1 in 7,700. So in-game blocking differs from the sim; it isn't luck.
  - Also check: Receive 10 vs Dive 7 of 17 serves in game (41 % of receives are dives).
- **Likely places (confirm with the log, don't guess):**
  1. **Block timing through BotLatency:** the sim may jump the blocker on the hitter's take-off with no delay. In game, the block jump and the
     held block go through the 0.06 s virtual-latency queue and the kinematic body. The box may be active too late, or not held at contact.
  2. **Block box state the attacker sees:** `opponentBoxes` builds boxes from `GetFreezeDefenders()`. If those mark a block "held" before the
     blocker leaves the ground (or the reverse), the hitter's `pathCoveredByPrepared` and the real box disagree.
  3. **Blocker positioning:** `startSpots` / block read in BotService vs MatchSim. Does the in-game blocker reach the hitter's line before
     the contact?
  4. *(added by the 5:15 scheduled review)* **The two aim filters may differ:** in game `spikeAimFor` → `opponentBoxes` →
     `GetFreezeDefenders` carries a rising blocker's vertical speed (R-048, `JumpMath.vyAfter`), and `defendersFromPayload` projects its box to
     where the hands *will* be, so the game hitter avoids the block's future shadow. If MatchSim's filter tests the boxes **at contact** without
     that projection, the game bot is simply the better attacker. One rule for both — the map's (projected) one; then the sim's 41 % is the
     number that has to move, and R-054 / A-048 need re-running on it.
- **Do:**
  - **RecorderService** (T-084 spec 3: server, `Config.Debug.RecordMatches`, `NetDebug.RecorderDump()`, MatchLog v1 events, same names as
    the sim). Save one 6v6 Studio log (≥ 30 rallies) to `.cache/matchlogs/studio-<time>.jsonl` and run `tools/match_stats` on it.
  - For every attack, add one `attack` event in **both** sim and Studio:
    - hitter contact t / pos;
    - nearest blocker: take-off t, airborne at contact, block box held at contact, box centre at contact;
    - the aim's path margin as the hitter saw it, and the real margin against the real box at contact.
  - Then compare the two distributions (take-off − hitter take-off, held-at-contact %, margin seen vs real).
  - Fix whichever side is wrong: the game, if the queue or kinematics delay the block; the sim, if it blocks earlier than a real body can.
    Report the before / after block touch % for both.
- **Pass:**
  - Studio 6v6 ≥ 30 rallies and the sim on the same seeds / settings: block touch % and stuff % agree within ±10 points.
  - `match_stats` runs on the Studio log.
  - 0 rejections, or every rejection listed with its reason.

### R-054 — major for the "godlike" goal [**CLOSED 1:07 PM PST** — human kept the spike speed (A-052); steps 2–3 done as T-090 (digs 19.6 %)] [STEP 1 DONE @ c6244c2 (Coder B), reviewed 10:07 AM PST: un-blocked spikes fly 0.254 s on average; reachable from where defenders stood 2.1 % (all 9 of those dug), from an oracle best spot 76 %; the dive never helps (0.12 s reaction + 0.245 s to the dive contact > 0.254 s); 3–4 grounded diggers cover ≤ ~20 % of the court and the aimer picks the holes. Execution is fine; it is reach. Note: a human's reaction (~0.2–0.25 s) is about the whole flight, so humans can't react-dig a max spike either → a GAME BALANCE question, put to the human 10:08 with options. Step 2 / 3 + A-048 HELD until the human decides. **11:14: steps 2–3 are replaced by T-090 (human asked for read / shift / pre-dive / cover defence); the balance question stays open for after T-089 + T-090.**] (T-084 match_stats, flagged by Coder B) — max-difficulty defence almost never digs (1.1 %) and the serve never matters (0 % aces, 0 % errors)
- **Status:** OPEN — **Coder B, after R-053** (sim / BotTeam, pure; Studio check folds into Coder A's T-083 in-game runs).
- **Evidence (`match_stats`, 20 max-difficulty 6v6 set-length matches, seeds 8500–8519, 60 fps, 875 rallies, @ fdfdecc):** attacks 884 → kill
  60.6 %, stuff-blocked 38.1 %, **dig 1.1 %**; 4.47 touches / rally; serve **ace 0.0 % / error 0.0 %**. Nearly every rally is
  serve → pass → set → spike → point. A "godlike" team must win rallies on defence and serve too, and the human must be able to dig sometimes —
  this decides whether A-048 (aim off the block edge) is even wanted, because it pushes kills up further.
- **Step 1 — diagnose first (physics or positioning?).** Add a pure `BotTeam.digReach(traj, defenders, t0): {best, tti, flight}` stat and log it
  per un-blocked attack in `match_stats`:
  - `flight` = contact → floor time; `tti` = the best defender's time-to-intercept from **where it actually stood at hitter contact**, and
    `ttiIdeal` = the same from the **best possible base spot** it could have reached by the time the set peaked (the ball and hitter are
    visible from the set on — no cheating).
  - Report the histogram of `flight − tti` and `flight − ttiIdeal`. If `ttiIdeal > flight` for ≳ 90 % of attacks, digs are physically
    impossible at 140 studs/s from this contact height → it is a **balance question for the human** (I'll put the numbers in front of them), not
    a bot bug; stop at step 1 and report. Otherwise go on.
- **Step 2 — defence reads (only if step 1 says digs are reachable).** In BotTeam, from observable information only:
  - **base positions** behind the block: line + cross defenders in the block's shadow edges (not court-centre), libero / back-middle deep on
    the hitter's likeliest line;
  - **read the hitter**: the approach angle and the set location (both visible) shift the base spots before contact; commit at the hitter's
    visible jump (same rule as the block read), not at contact;
  - **dive on reach**: dive when `tti(dive) < flight ≤ tti(run)`; stamina cost as today.
  - The difficulty knob scales the read noise / commit delay (difficulty 1 = no added error, as everywhere).
- **Step 3 — serve EV.** At difficulty 1 the server should take some risk: pick the target that maximises `P(ace or bad pass) − P(error)` using
  the receivers' `tti` (seam serve already does part of this). Report ace / error / "pass out of system" % after. A 0 % error rate is fine only
  if aces / out-of-system passes go up.
- **Pass (sim):** the same 20-match report before / after: dig %, kill %, side-out %, aces / errors / out-of-system %, touches / rally; 0
  invariant failures; replays still 0 mismatches. If step 1 ends it, just the diagnosis histograms in STATUS.
- **A-048 hold:** don't start A-048 (off-the-edge aim) until R-054 step 1 is reported — the human gets both numbers together in the morning.

### R-053 — minor [FIXED @ f7f3b83 (Coder B), verified 5:32 AM PST: pure BotBrain.blockFire (= ActionController stepBlock latch + blockIncoming + own-block guard) in MatchSim and BotService; 20 matches rejected touches 33 → 0, replays 20/20; wrong_direction explained (bot fired on its partner's outgoing re-block, same cause); contested-touch stat in match_stats: 3 / 885 rallies, all same-frame double blocks, 0 won by a later request; mutation check fails both rows. Deviation accepted: no Predict-style post-block trajectory for bots (latch + guard cover the 0.06 s window). The "block sends the ball into its own court at 80 studs/s" case is the wipe (TouchMath.buildBlock → wipeVelocity on a spike in the wipe band) — by design; R-054 step 1 just counts them. Owed (lane A, with R-055 Studio runs): no `Block rejected already_blocked` lines in a bot 6v6] (T-084 match_stats, flagged by Coder B; class B mirrored state / C feedback) — bots re-send Block on their own deflection (32 of 33 rejections); 1 odd wrong_direction; contested-touch stat missing
- **Status:** OPEN — **Coder B, right after R-051** (pure BotBrain / BotTeam + a sim row).
- **Evidence:** 875 rallies → 33 rejected touches: **32 `Block already_blocked`** by the blocker itself 1–2 frames after its own accepted block
  (the deflected ball is still inside its box); **1 `Block wrong_direction`** (≈ seed 8510, frame 6446, bot 101, same frame as an
  already_blocked).
- **Why it matters:** the server refuses them correctly, so no rule is broken — but (1) T-085's reward hard-penalises rejected touches, so this
  would teach the optimiser to avoid blocking; (2) every rejection is a wasted request through the latency queue; (3) it hides real rejections
  in the "rejected touches" testing signal.
- **Fix:** the bot's block detection mirrors ActionController's `stepBlock` exactly: **one fire per box entry (latch, released only when the
  ball leaves the box)** and `blockIncoming` checked on the bot's **own predicted post-block trajectory** (as the human client does via
  `BallRenderer:Predict`), not the pre-block one it still holds while the server reply is in flight. Plus a cheap guard: skip when the live
  touch is its own Block (`rally.lastToucher == b.id and rally.lastWasBlock`). Do **not** loosen the server.
- **wrong_direction:** replay that match (`tools/match_replay`, stop at frame 6446) and say in STATUS what it was. If it's the same
  stale-trajectory cause, the fix above covers it; if it's a real direction-test edge (ball moving almost parallel to the net), write the
  numbers and I'll decide.
- **Owed from R-044 / T-084:** the **contested-touch stat** in `match_stats` — balls where two Actors (either team) sent a touch within
  `Bot.VirtualLatency × 2` of each other: count, who won, by how much (`clientTime` gap). It must show bots never win a contest they requested later.
- **Pass:** the same 20 matches → `already_blocked` 0 from the blocker's own deflection; rejected touches listed with reasons; contested-touch
  table in STATUS; replays 0 mismatches.

### R-052 — minor [FIXED @ 75a67ed (Coder A), verified 5:15 AM PST: server-owned Workspace attributes NetPracticeMode (PracticeService setMode / Start / the Landed stop) + NetPracticeOpponents (BotService.setMode = key 4, BotDebug, machine start, leaving; + Start); client renders only from them (GetAttributeChangedSignal), nextOpponents from the attribute; PracticeMath.label / asMode / asOpponents + 2 test tables; bot name in the client freeze line, duplicate unfreeze print gone; Studio labels for Bots1/3/6/Off. 2-player label row rides on R-056's 2-player Pass] (T-082 Pass note; class B mirrored state / class H) — the practice label is the client's guess, never the server's state
- **Status:** FIXED (see header). Was: Coder A, with A-047's label bullet in T-083 in-game.
- **Problem (`src/client/Controllers/PracticeController.luau` lines 41–43, 86–103):** `currentMode` and `opponents` are local variables the
  client changes **when it sends** a PracticeCommand / PracticeDummies request. The server never confirms them. So the label is wrong whenever
  the server's state changes for another reason, or the request is refused:
  - BotDebug `mode` (the T-082 Pass saw "Practice: Off" with Bots3 on);
  - BotService removing the bots when the ball machine starts (the client *assumes* this at line 99);
  - a second player pressing key 4 / a mode key (bots live in one server-wide `Workspace.NetBots`; the other player's label never changes);
  - a respawn or rejoin (the label resets to "Off" in `createLabel`, the server keeps its mode);
  - a rejected or rate-limited request.
- **Fix:**
  - The server owns both values and publishes them as attributes on every change, from every path (key 4, mode keys, BotDebug, machine start,
    player leaving): `Workspace:SetAttribute("NetPracticeOpponents", "Off" | "Dummies" | "Bots1" | "Bots3" | "Bots6")` (server-wide, like the
    bots) and `player:SetAttribute("NetPracticeMode", <mode>)` (per player, if the machine is per player; if it is server-wide, put it on
    Workspace too, and say which in STATUS). Strings only (class J).
  - The client sends requests and renders **only** from the attributes (`GetAttributeChangedSignal` + the current value at start / respawn).
    `nextOpponents` is computed from the attribute, not a local copy.
  - Small, same change: the client's `[NET] Stillpoint freeze by -<id>` line prints the bot's name (look up `NetBotId` in `Workspace.NetBots`),
    and the duplicate unfreeze print goes away (T-082 notes).
- **Tests:** a pure `PracticeMath.label(mode, opponents)` table (the strings the label shows); `nextOpponents` from each value. Studio: key 4
  through all five values, BotDebug `mode Bots3` → the label says "vs 3 bots" within one frame of the attribute; 2 players: player 2 presses
  key 4 → player 1's label changes too.

### R-051 — minor [FIXED @ ff46340 (Coder B), verified 5:04 AM PST: one guard in TouchMath.bodySegment covers client / visualizer / BotService / MatchSim / server (server sweep spans 2 × HitSweepTime = 0.033 s → a jump moves ≤ 2.4, far under 6); +3 tests incl. 20-stud history gap; CI green. Deviation accepted: Net.MaxRootStep stays out of TuneList (Net.* limits are excluded on purpose). Note: below ~12 fps a jump frame exceeds 6 studs and falls back to the old world segment — graceful, accepted] (spot-check #14: ActionController after R-046, class D) — a teleport turns the relative-motion sweep into a huge fake ball move
- **Status:** OPEN — Coder B (pure TouchMath + one call site each); small.
- **Problem:** R-046's `TouchMath.relativeSegment` / `bodySegment` shift the ball's previous position by the root's displacement since the last
  frame. When the root **teleports**, the segment becomes as long as the jump, and a swept test can report a hit the ball never made, or
  report it at a bogus entry time. The client's previous root is only cleared on respawn. Teleports include:
  - `PracticeService` PivotTo (line 87);
  - `FaceRequest` turns (a rotation only, harmless);
  - a respawn that keeps the same root;
  - Studio debug placements;
  - the server's `rootsOverSweep` across a history gap.
  Real play rarely has a ball in flight at that moment, but practice mode changes and debug launches do.
- **Fix:** in `relativeSegment` / `bodySegment`, if `(rootNow − rootPrev).Magnitude > Net.MaxRootStep`, ignore the root motion and return the
  world segment.
  - `Net.MaxRootStep` is a TUNE in TuneList, 6 studs: more than any legal one-frame move at 30 fps (jump launch ≈ 72 studs/s → 2.4, sprint
    0.8, dive lunge below that).
  - The server's `serverBodySweep` gets the same guard.
- **Tests:** a root jump of 30 studs between frames → world segment (no hit on a box the ball never reached); 2.4 studs at 30 fps → still
  relative; MatchSim unchanged (0 violations).

### R-050 — minor [FIXED @ 088244d (Coder B), verified 4:22 AM PST: MapBlockSafety 0.05 on block boxes only; scans 0 false red, false blue 0.5–1 %; seed 69232201 fixed; 6v6 2000 rallies 0 violations] (Stillpoint map vs moving blockers, residual after R-046) — near-grazes still show red; the map should round toward blue
- **Status:** OPEN — Coder B (StillpointMath is pure; Coder A re-runs the R-048 Studio edge picks after).
- **Problem:** T-081 and T-083 both report a red pick whose path misses a *moving* blocker's box by ≤ 0.02 stud but gets blocked
  (1 in 2000 6v6 rallies, seed `69232201`, rally 46). The map's moving-box model and the live per-frame sweep can disagree by a hair. For
  the player, a red cell that gets blocked feels like a broken promise; a blue cell that would have passed is only a missed chance.
- **Fix:** a one-sided safety margin. When the map tests a path against a **block** box (not receive), inflate the box by
  `Techniques.Stillpoint.MapBlockSafety` (TUNE 0.05 stud, TuneList). The server's pick validation and the real block are unchanged.
  - Bot picks use the same map, so they become slightly conservative too.
- **Tests:** the seed above → its cell now blue; StillpointAccuracy's 100-contact scan: red ⊆ the reference's red (no false red), with
  false blue ≤ 1 % of cells; MatchSim 6v6 2000 rallies → 0 violations.

### R-049 — minor [FIXED @ 088244d (Coder B), verified 4:22 AM PST: every jump / float / speed / reach number via Tune.get at use time, BotService body too; test with tuned values] (from R-048's STATUS note) — bots jump with Config's float values, players with the live-tuned ones
- **Status:** OPEN — Coder B, inside T-083 (BotBrain is its file).
- **Problem:** `BotBrain.G / W / CUT` are built from `Config` (Jump.FloatTime, FloatGravityCut) at load. Players and the Stillpoint map
  use `Tune.get("Jump.FloatTime")` etc. When the human live-tunes the jump in the P menu, bots keep the old float, so their jumps, the
  intercept / block timing they plan, and the map's model of a bot's flight all disagree with a player's (classes A / B).
- **Fix:** BotBrain reads `Tune.get` for every jump / float / gravity number at use time (plan and body step). Do the same for any other
  tuned number the brain copies at load (Spike / Set speeds, Dive). MatchSim passes its own tune table, so the sim stays deterministic.
- **Tests:** a BotBrain row: set Jump.FloatTime through Tune, and the bot's apex time equals JumpMath's with the tuned value; MatchSim
  determinism unchanged.

### R-048 — major [FIXED @ ecbbd82, verified 3:15 AM PST: one defender list from the freeze payload (players / bots / dummies), StillpointMath.defendersFromPayload shared; bot body evaluated at the freeze instant (found in Studio); 10/10 edge picks vs a rising bot blocker, lag 0.1 OK, bots held drift 0.0000] (spot-check #13: BotService + the Stillpoint map, classes D / H / K) — the Stillpoint map can't see bots: blue / red ignores every bot defender
- **Status:** OPEN — **Coder A, with T-082's owed Pass** (the "Stillpoint vs a jumping blocker bot" Pass can't pass until this is fixed).
- **Problem:**
  - `StillpointController.defendersFor` builds defenders from `Players:GetPlayers()` plus `Workspace.NetDummies`. Bots live in
    `Workspace.NetBots` and aren't Players, so **no bot is ever on the map**. A cell right behind a bot blocker or at a bot receiver's feet
    is drawn red.
  - Server: `TechniqueService.holdRoots` / `freezeDefenders` also loop `Players:GetPlayers()` only, so `Net.Freeze.defenders` has no bots.
    Even if it had them, bots are anchored kinematic bodies, so `AssemblyLinearVelocity` is 0 and a jumping bot would look stationary to
    R-042's moving-defender model.
  - T-082's new "bots use Stillpoint" also needs the full defender list, server-side, for the bot's own pick.
- **Fix: one source of truth, the server's freeze payload.**
  1. `TechniqueService` builds the freeze defenders from **every Actor** (players, bots, and the dummies as fixed actors) on the
     opponent side: `{ pos, facing, vel, airborne, block, zoneUntil }`.
     - Player: root velocity as today.
     - Bot: `BotService:GetBodyState(bot)` gives the body model's velocity and airborne flag.
     - Dummy: velocity 0, block from `NetDummyBlock`.
     - Players are still anchored and held as now. Bots are already paused by BotService (GameClock frozen), so they don't need anchoring;
       add an assert-style test that their body state doesn't change across the freeze.
  2. `StillpointController.defendersFor` uses **only** the payload's defenders: root CFrame from pos + facing, block / receive from the
     flags, motion from vel when airborne, hitbox mult from zoneUntil at `gameT`. Delete the Players / NetDummies scan. The map then
     sees exactly what the server will judge (class K: a single channel).
  3. The bot pick (T-082 addendum) calls the same `StillpointMath.coverage` with the same defender list, built by the same pure helper:
     `StillpointMath.defendersFromPayload(payload, gameT, gravityParams)`. One function serves client and bot.
- **Tests:**
  - `defendersFromPayload` table: player / bot / dummy; airborne bot with vy +40 → motion set; grounded → none; Zone until > gameT →
    ×1.15.
  - A MatchSim case: a bot blocker rising, freeze, map vs reference → 0 differ.
- **Pass (Studio, with T-082 (b)):** Bots3, the human spikes and freezes while a bot blocker is rising. The blue band appears behind the
  bot's *future* hands. Pick 5 blue edge cells (all blocked by the bot) and 5 red edge cells (all land). A bot freezing on its own uses the
  same defender list (log it).

### R-047 — BLOCKER [FIXED @ 2ef35ec, CI green again at e434609 (2:47 AM PST)] (CI red since 2604b67) — luau-lsp type errors in BotService: `TEAM` is a `string`, Rules wants `"A" | "B"`
- **Status:** OPEN — **Coder A, first thing, before R-046** (it's T-082's code). CI runs 420 and 421 on main fail at `tools/analyze.sh`.
- **Problem:** `src/server/Services/BotService.luau` lines 142 and 889, `Rules.newRally(TEAM)`: TypeError: Expected `"A" | "B"`, got
  `string`. Tests, stylua, selene and rojo all pass; only the type check fails. T-082's STATUS lists stylua / selene / lune / rojo but not
  analyze, so it didn't run locally.
- **Fix:** declare `local TEAM: Rules.TeamId = "B"`, or annotate it so it's the literal type. Fix any other `string` that flows into
  `Rules.*` / `TeamId` the same way. Run `bash tools/analyze.sh` and get 0 errors.
- **Process (both coders):** `tools/analyze.sh` is one of the CLAUDE.md "checks before every commit"; CI runs it. Run it before every push
  and list it in STATUS's Checks line. Coder B: don't build on a red main. If CI is red when you start a task, say so in STATUS; that
  doesn't block pure work in your own files.

### R-046 — major [Pass DONE 4:35 AM PST: the owed Studio rows caught a REGRESSION in 4436a1d — the server shifted the sweep by the whole replication lag (claimed vs history root), so every real jumping block was rejected out_of_range (2:37–4:34 AM). Fixed @ 4cc8008 (shift by the history root's own motion); post-fix jumping-blocker and jump-spiker ±0.05 rows: visualizer = client = server; 8 bot seeds clean. Lag-0.1 + forced-margin rows fold into R-037's lag Pass. Original: FIXED @ 4436a1d, verified 2:50 AM PST: relativeSegment / bodySegment / serverBodySweep, all 7 client sweeps + visualizer (local) + bots + sim + server; rising/falling blocker rows at 30/60/144; T-081's 8 seeds → 0 violations; Studio smoke 18 bot touches 0 rejections. Owed: X-009 jumping-blocker / jump-spiker ±0.05 rows] (found by T-081's bot matches; classes A / F) — hitbox sweeps test the ball's move against the *end-of-frame* body, so a moving player's hitbox is off by up to their speed × frame time
- **Status:** OPEN — lane A, **right after T-082** (it changes the touch checks the bots and humans share; do it before T-083).
- **Problem:** every client touch check sweeps the ball from its previous to its current drawn position against the box / sphere of the
  **current** root. Examples: `ActionController.luau:567` `blockSweepFraction(from, ballPos, root.CFrame, …, 0)`, and the same for receive
  / set / spike / serve / dive. The sim mirrors it.
  - For a moving player the hitbox also moved during the frame. The correct test is the ball's motion **relative to the body**:
    `fromRel = from − rootPrev.Position + rootNow.Position`.
  - The error is |v_root| × dt:
    - a rising blocker or jump spiker at 30–70 studs/s → 0.5–1.2 stud per frame at 60 fps, 1–2.3 at 30 fps;
    - a sprinting receiver at 24.4 → 0.4 / 0.8.
  - So the result depends on frame rate (class F). T-081 measured it on blocks: 9 of 545 red Stillpoint picks were blocked by a graze the
    map had right.
  - The server's `serverSweepSegment` rewinds the root to the entry time between two history samples, so it's closer but still not the
    same relative path. It's hidden today by HitTolerance 1.0.
- **Fix:**
  1. Pure helper `TouchMath.relativeSegment(from, to, rootPrev, rootNow) → (fromRel, to)`. It returns the ball's start moved by the root's
     displacement, so the sweep runs in the end-of-frame body frame. Rotation is ignored; yaw changes per frame are small. Add a note in
     the comment.
  2. ActionController (all 7 kinds), HitboxVisualizer, and MatchSim's client and server sides use it, with `rootPrev` = the root
     CFrame cached at the previous render step.
  3. Server: `serverSweepSegment` uses the history samples' roots at the segment's ends in the same way, so the server and client paths
     are identical. HitTolerance stays 1.0, but now it only covers lag, not geometry.
  4. The Stillpoint map already uses relative motion (R-042), so the map, the client and the server finally all agree.
- **Tests:**
  - relativeSegment rows (stationary root → unchanged; root moving +2 Y while the ball is still → segment −2 Y);
  - a blocker rising at 50 studs/s and a ball grazing the box top by 0.3: the relative test hits, the old test misses, at 30 / 60 / 144
    fps alike (class F);
  - `tools/match_report` with the seeds in T-081's STATUS (54 / 66 / 83 / 143 practice, 68540524 / …530 / …666 / …687) → 0 violations;
  - X-009's ±0.05 rows still pass.
- **Pass (Studio):** X-009 steps 1–2 for Block with the blocker jumping (not anchored), and Spike with a jump spiker → visualizer = client
  = server at ±0.05.

### R-045 — minor (exploit; rotating spot-check #11: ServeService after R-043, class I) — a serve toss can be placed up to 14 studs from the body, so a modified client could serve from inside the court
- **DEFERRED 2:25 PM PST Nov 28 (human: prototype, no anti-exploit; ROADMAP "PROTOTYPE SCOPE").** Don't work on it. If part of it fixes a *functional* bug (a legit player's touch wrongly judged), raise that part on its own.
- **Status:** **NaN-guard part FIXED 4:20 AM PST Nov 29** (C, 9f24fcc: `rewindTime` returns `now` for NaN / −NaN; Payloads row asserts it, mutation-checked). The toss trust radius / baseline clamp stay **DEFERRED** (prototype scope). Was: OPEN — lane B (pure + server), queue with the gameplay fixes. Honest players are not affected.
- **Problem (`ServeService.onToss`, `TouchMath.tossRoot` line 1118):** R-043 trusts the client's claimed root for the toss whenever it is within
  **`Net.RootTrustDistance` (14 studs)** of the rewound sample. That distance was tuned for a sprinting spiker under lag (T-057). A holder
  walks at most 24.4 studs/s, so at a 0.2 s rewind the honest error is about 5 studs.
  - A modified client can claim a root 14 studs forward, so the toss (p0 from the claimed root) and the serve contact sit 14 studs inside.
  - The foot-fault check uses the history `groundedX`, which is still behind the baseline, so it passes. The serve is legal from 14 studs
    closer to the net.
- **Fix:**
  - `tossRoot` gets its own trust radius: `Serve.TossRootTrust` (TUNE, studs) = `2 + Movement.SprintSpeed × clamp(now − clientTime, 0,
    Net.MaxRewind)`, i.e. 2 standing and ~7 at a 0.2 s rewind while walking. Put it in a pure helper `TouchMath.tossTrustRadius(dt)`.
  - The serve hit's root check in TouchService uses the same radius when the trajectory kind is Toss / JumpToss.
  - Also clamp the claimed root's X to the server sample's side of the baseline (a claim may never move the toss across the baseline while
    the sample is behind it).
- **Also (from T-079):** `TouchMath.rewindTime(t, now)` returns NaN for a NaN `t` (math.clamp passes it through) — add `if t ~= t then return now end` + a payload-table row.
- **Tests:** tossTrustRadius rows (dt 0 → 2, 0.2 → 6.88, > MaxRewind clamps); tossRoot with a claim 5 studs forward at dt 0 → sample +
  `root_mismatch`; a claim across the baseline → sample.
- **Pass (Studio):** practice Serve with a forged root 10 studs forward through the debug bridge → `[NET] Serve toss root: root_mismatch`,
  the toss built behind the baseline.

### R-044 — major [FIXED @ T-082 / d5eeb1f, verified 3:48 AM PST: Studio 10/10 human-first contests won by the human with Bot.VirtualLatency 0.06; control with 0 → bot won 3/3; Contested log line added] for T-082 (rotating spot-check #10: TouchService, classes A / L) — contested balls go to whoever *arrives* first, so zero-latency server bots would always beat humans
- **Status:** OPEN — fold into T-082 (lane A) + one stat in T-084.
- **Problem (`TouchMath` line ~793 `stale`, TouchService header line 18):** within one trajectory, the first valid request to **arrive** wins.
  Any later request is `stale`, because the new trajectory's t0 is ≥ its t, even if that request's own touch time t was earlier.
  - Between two humans this is the usual netcode trade-off (lower ping wins ties).
  - **T-082's bots run on the server with zero latency.** A bot's touch is judged the instant it decides, so on every contested ball (block
    vs a tip, two players diving for the same dig, a joust at the net) a bot beats a human who touched up to a full round trip (0.1–0.25 s)
    earlier.
  - That breaks the "bots never cheat" rule (classes A + L), and nothing in the tests would show it.
- **Fix:**
  1. **Bots get a virtual latency.** BotService doesn't call TouchService directly. Each bot request carries `clientTime` = the bot's
     decision time and is delivered to the **same** request handler after `Bot.VirtualLatency` (TUNE, default 0.06 s one way, i.e. a
     120 ms round trip, TuneList → Bots), through a server-side queue.
     - Bots are then judged by exactly the human path: rewind to t, the stale rule by arrival.
     - The same delay applies to everything else a bot sends that a human sends over the network: action state, serve toss, technique
       request, Stillpoint pick.
     - Pure helper `BotLatency.queue / drain(now)` with a table test: deliveries in order, each at decision + latency, none early.
  2. **Measure contests.** T-084's `match_stats` counts **contested touches**: a request rejected `stale` whose t was earlier than the
     winning touch's t. Report the count and share per 100 rallies, humans vs bots, in the T-082 Studio run and in sim runs with
     per-player latency.
     - If contests are common (> 2 per 100 rallies), the Architect will spec real arbitration (hold the first touch for ≤ 1 frame, then
       let the earliest t win, rolling the broadcast back). Not now.
- **Tests:** BotLatency queue table; a sim case: a human with a 0.12 s RTT and a bot touch the same ball, the human 0.05 s earlier. Without
  the fix the bot wins; with the fix, arrival order equals touch order and the human wins.
- **Pass (T-082 Studio):** you + a bot contest a ball at the net 10 times with the human touching first (debug-timed). The human wins in
  ≥ 9 of 10, and the contested-touch log shows both times.

### R-043 — major [FIXED @ 4c2bc68, verified 12:36 AM PST: tossRoot trust check at the rewound time, FaceRequest, 20/20 floaters hit incl. ±40° turned, 6/6 at lag 0.1; A-045.1 contact +0.20 over the centre (was +1.44); R-033 Fix 2 done (state|ray, origin from the floor). Owed into X-009: per-frame hand trace + jump-toss hit check] (found by Coder A in A-044's Pass, Q-016.2) — about half the practice floater tosses can't be hit: the server builds the toss from its own root facing, not the client's
- **Status:** OPEN — **lane A, next** (before T-082). Pure + server + client. Do it together with A-045.1 (serve fires at the hand's height)
  and R-033's Fix 2 (toss origin from the floor).
- **Problem (`ServeService.onToss` line 133 / `PracticeService.giveServe`):**
  - `giveServe` pivots the character to face +X on the server, but the client owns the root's physics and keeps its own facing (−Z in the
    run).
  - `onToss` builds p0 / v0 from the **server's** `root.CFrame`, and since T-080 the toss drifts toward the right hand of that facing.
  - Whenever the server's facing ≠ the client's, the ball drifts to a hand that isn't there: 9 / 20 tosses ended in `missed_toss` /
    `Serve whiff`.
  - In a match the same thing happens whenever the server's view of the facing is stale at the toss (class A / K: time base, replication
    order).
- **Fix:**
  1. `Types.ServeTossPayload = { kind, clientTime, root: CFrame }`. This adds `root` (clientTime is already in R-035's spec; add it here if
     R-035 isn't done).
  2. Server, `TouchService`'s existing root check (`resolveRoot`):
     - position within `Net.RootTrustDistance` of the rewound history sample at the clamped clientTime;
     - plus a facing check: the flat LookVector angle to the history sample's ≤ `Serve.TossFacingTrust` (TUNE 60°, TuneList);
     - if it fails, use the history root (log `root_mismatch`).
     - The toss is built from the accepted root via `TouchMath.serveTossOrigin` (R-033: Y from the floor ray) and `floaterTossVelocity(root)`
       / `jumpToss(p0, root facing)`.
  3. `giveServe`: also tell the client to face the net. Use a `Net.FaceRequest { look }` the client applies to its own root, so the two
     agree from the start. Keep the server PivotTo for position.
- **Tests:**
  - a toss-root table: client root accepted; too far → history; facing off by 90° → history;
  - built from the client root, the toss passes the sphere centre of that root's `serveHand`, for 4 facings (±X, ±Z).
- **Pass (Studio):** practice Serve, 20 floater tosses + 5 jump tosses with InputInject → **20 / 20 and 5 / 5 hittable**, with no
  `missed_toss` / `Serve whiff`. Do it again at `IncomingReplicationLag 0.1`.

### R-042 — major [FIXED @ 9a6f6ef, verified 12:03 AM PST: 3-way sag test + 240-chord refine, 100-contact scan old 283 wrong → 0, moving defenders via JumpMath.rootAt, server pickTarget snap; Studio 10/10 blue-edge blocked, 10/10 red-edge landed 0.000] (human 11:20 PM PST: "the hitbox accuracy for the Stillpoint ability") — the blue / red map can show red where the ball does get blocked, and is blind to defenders who are moving
- **Status:** OPEN — lane A, right after T-080 (required before T-068 is ACCEPTED).
- **Architect offline check:** StillpointMath.coverage with the DummyService blocker, compared against what DummyService actually does live
  (60 Hz chords of the real trajectory, blockSweepFraction tolerance 0, blockIncoming) and against a 240-chord reference, over 5 contacts:

  | contact | cells | map blue (block) | map ≠ live |
  |---|---|---|---|
  | (−2, 12.5, 0) | 2939 | 2927 | 0 |
  | (−3, 12.6, 8) | 2709 | 254 | 0 |
  | (−4, 13.5, −10) | 2873 | 222 | **4 — map red, ball blocked** |
  | (−6, 12, 15) | 1784 | 9 | **4 — map red, ball blocked** |
  | (−1.5, 14, 3) | 3428 | 1974 | 0 |

  No cell was drawn blue that wasn't blocked. The mismatches are all in the bad direction: the map says open and the ball gets blocked.
- **Problem 1, chord error:** `pathCoveredByPrepared` sweeps the path as `PathSegments` 8 straight chords. On a 0.45 s spike at the Spike feel
  (g × 1.45), a chord sags ≈ 0.11 stud below the arc. A path that only grazes the box's top edge is missed.
- **Fix 1:**
  - Keep the 8 chords as the coarse pass.
  - When a chord passes within the box's bounding radius + ball radius + the chord's sag bound (`g_eff · dt² / 8 + 0.05`), re-test that piece
    in 8 sub-chords.
  - Map compute time should barely change: only chords near a box get refined.
  - **Test:** these 5 contacts × all cells → map = 240-chord reference in every cell (0 differ). Add the probe as a spec.
- **Problem 2, moving defenders (real players):** the map tests every defender's box at its **frozen** root. After the unfreeze, an airborne
  blocker keeps flying with the velocity the freeze stored, so a blocker frozen on the way up is higher by the time the ball reaches the net
  plane. From 4–10 studs back the ball needs 0.03–0.07 s, so at take-off speed (~70) the box moves 2–5 studs and the map is wrong around the
  block. The dummies are anchored, so this can't be seen in solo practice.
- **Fix 2:**
  - `Net.Freeze` carries each defender's stored root velocity (the server already has it in `held`): `defenders = { [userId] = { pos, vel,
    airborne } }`.
  - `StillpointMath.Defender` gets `vel` + `airborne`.
  - For an airborne defender, each chord is tested against the box at the root predicted for that chord's mid-time:
    `JumpMath.rootAt(pos, vel, dt)`, the same float-window gravity as the jump (pure, table-tested against JumpMath's existing launch tests).
  - Grounded defenders are tested where they stand ("if they were standing still", GDD 3.12b).
  - **Test:** a blocker frozen at vy +40, 2 studs below the net → cells behind its future box are blue and cells behind its frozen box (but
    not the future one) are red. A grounded receiver is unchanged.
- **Problem 3, pick target not snapped on the server** (`TechniqueService` line 310 / TouchService 907): the server builds the spike to whatever
  point the client sent (inside the court). The honest client sends the cell centre, but nothing guarantees the spike lands on the coloured
  cell. **Fix 3:** the server applies `StillpointMath.snapToCell(target, side, CellSize)` before `buildSpikeTo`. Add a pick-table row with a
  point inside a cell → spike to its centre.
- **Pass (Studio, with the T-068 follow-up):** practice with dummies, contact ≈ 4 back from the net, off-centre.
  - Pick **10 blue (block) cells on the blue / red edge**: every one gets `[NET] Dummy block`.
  - Pick **10 red cells on the same edge**: every one lands within 0.1 of the cell centre, with no block.
  - Pick 3 blue (receive) cells: the ball passes through the receiver's drawn box (dummies don't play it; check the logged path vs the box).
  - Log a table: cell, colour, outcome.

### R-041 — minor [FIXED @ a16f2e2, verified 11:27 PM PST: pick answers + re-pick state table, NetZoneUntil per defender] (A–L sweep on T-068: classes C, L, B) — a rejected pick locks the map; opponents' Zone is missing from the map
- **Status:** OPEN — fold into T-068's follow-up (lane A).
- **Problem 1 (`StillpointController` line 248 / 256, class C + L):** the first click sets `state.picked = true` and every later click is ignored.
  The server can reject a pick (no_path from a float edge between the client's and the server's solve, the rate limit, a cell on the net-shadow
  edge) and then "the timer keeps running". The hitter is locked out and the spike is lost at the timeout, with no reason shown.
- **Fix 1:**
  - `Net.StillpointPick` gets an answer `{ ok, reason }`. Send it on `TechniqueResult` with `kind = "pick"` (it already goes to the hitter).
  - Client: `picked` means "sent, waiting". On reject → `picked = false`, flash the cell red with the reason in the readout, and allow another
    click.
  - On no answer within `Ball.PredictionTimeout` → allow again.
  - Keep the server rate limit.
- **Problem 2 (class B):** the map uses hitbox ×1 for opponents because their Zone isn't replicated, but the server's block / receive checks use
  their Zone ×1.15. So a cell drawn red can be received by an opponent in Zone. That's a lie on the map.
- **Fix 2:**
  - Every character gets a number attribute `NetZoneUntil` (server time, 0 when inactive; a number attribute is float64, so precision is fine).
  - The map uses `Zone.activeAt(until, freezeGameT)` → `Config.Zone.HitboxMultiplier` per defender.
  - This shares `Zone.activeAt` with R-037. If R-037 isn't done yet, add the helper here.
- **Tests:** a pick-state table (send → reject → re-send allowed; send → accept → no more sends; send → timeout → re-send allowed); a coverage
  row: a receiver with Zone covers a cell 0.10 stud outside its ×1 box.

### R-040 — minor [FIXED in code @ 09227fc (Coder B), verified 11:08 AM PST: cost judged at the press with a capped trip allowance (Stamina.tripAllowance; max SprintCost × MaxRewind, only if the server had the player sprinting — a forged early diveAt gains at most that cap, accepted), Net.ActionRejected → client CancelDive through the normal end path, client stamina predicted from the payload's game time (deviation accepted: arrival-time prediction re-creates the bug, mutation-tested), payload rounding 0.01; −3…+3-frame crossing row agrees at 30/60/144 × lag 0–0.2. Deviation accepted: no recover one-shot exists (animations paused). Studio Pass owed by Coder A (lag 0.1 dive near cost; forced refusal cancels within one trip; HUD bar smooth)] (rotating spot-check #8 with the A–L sweep: CharacterController dive + PlayerStateService; classes A, B, C) — near the stamina cost a dive can play on the client while the server refuses it, and the player gets no feedback
- **Status:** OPEN — queue with the gameplay fixes (after T-079); lane B (pure + server + client), Pass lane A at lag 0.1.
- **Problem:**
  - Client (`CharacterController` tryDive line 311) checks `DiveMath.canAfford(serverStamina, …)`. `serverStamina` is the last `PlayerState`
    payload (class B), which is one network trip old; while sprinting the real value is already ~12.3 × latency lower (≈ 1.2 at 100 ms).
  - Server (`PlayerStateService` line 199) spends `DiveCost` (15) at **receipt** time `t` (class A), so sprint drain during the trip counts against
    the dive.
  - With stamina just above 15 the client lunges (client-owned physics: the player really moves), but the server refuses. The log shows
    `[NET] Dive refused`, the server opens no dive box, and every dive touch is then rejected (class C: no feedback). It looks like "my dive went
    through the ball".
- **Fix:**
  1. Server: judge the cost at the dive's time. Add `Stamina.valueAt(state, at, now, sprintingSince?)`, or more simply allow the shortfall that
     happened during the trip: refuse only if `stamina + SprintCostPerSecond × (now − at) × (sprinting and 1 or 0) < cost`. Here `at` is the
     clamped `diveAt` (already ≤ MaxRewind), and the extra is capped at `SprintCost × MaxRewind`. Then spend (it can go to 0, never below).
  2. Server → client on refusal: `Net.ActionRejected { kind = "dive", reason = "stamina" }` (or reuse TouchRejected with a kind). Client:
     `CharacterController:CancelDive()` stops the lunge, restores HipHeight / WalkSpeed / AutoRotate and ends the dive pose with the recover
     one-shot. Class D exit, the same path as a normal dive end.
  3. Client: predict stamina between payloads. `predicted = serverStamina − SprintCost × (localNow − payloadAt)` while sprinting (regen
     after RegenDelay otherwise), clamped 0–Max. Use it for canAfford and for the HUD bar. Pure: `Stamina.predict(value, sprinting, since,
     now)`.
- **Tests:**
  - `Stamina.predict` table (sprinting, idle before / after RegenDelay, clamps).
  - Server allowance table: stamina 14.5, sprinting, `now − at` = 0.1 → accepted; 13.0 → refused; not sprinting 14.9 → refused.
  - Cancel-dive state table: every flag the dive set is restored.
  - InputWindows row "Dive press × stamina crossing DiveCost while sprinting" −3…+3 frames: client and server agree in every cell.
- **Pass (Studio):** IncomingReplicationLag 0.1, sprint down to ~16 and dive:
  - accepted, with no `Dive refused`;
  - force a refusal (set stamina 5 via the debug op): the lunge cancels within one trip and the recover pose plays.

### R-039 — minor [FIXED @ a16f2e2, verified 11:27 PM PST: TechniqueMath.freezeExit table, held new characters, state.traj check] (first bug-class sweep, class D exit paths, on T-067) — a character that respawns during a freeze isn't frozen; a practice change during a freeze drops the wrong ball
- **Status:** OPEN — fold into T-068 (same files, lane A).
- **Problem 1 (`TechniqueService` holdRoots line 90 / `FreezeController` onFreeze line 70):** roots are anchored once, at the freeze start. If any
  player other than the hitter resets / respawns in the 2 s (the hitter's own reset ends the freeze, fine), the **new** character is not anchored on
  the server or on its client, so it falls / walks while everyone else is frozen. The stale `held` / `heldRoot` entry is then skipped at the
  unfreeze. A player who joins mid-freeze is anchored by the client (`Start` checks) but not by the server.
- **Problem 2 (`endFreeze` line 128):** the timeout drops **whatever** `BallService:GetLiveTrajectory()` returns. If the practice mode changes or
  PracticeService launches a new ball during the freeze (the P menu still works; server-side mode changes aren't blocked), the new ball is
  dropped and marked `spike_lost`.
- **Fix:**
  1. While `freeze` is active, `Players.PlayerAdded` / each player's `CharacterAdded` → anchor the new root and add it to `state.held` with zero
     velocity (server); `FreezeController` does the same for its own new character (`LocalPlayer.CharacterAdded` while `GameClock.isFrozen()`).
  2. Store the frozen trajectory in the freeze state (`state.traj = traj`) and drop only if `BallService:GetLiveTrajectory() == state.traj`.
     Otherwise just unfreeze, with no drop and no spike_lost. `PracticeService:SetMode` during a freeze → `endFreeze("practice")`.
- **Tests:** a class-D table for the freeze state: for each exit (pick, timeout, hitter dies, hitter leaves, other player respawns, other player
  joins, practice change, new ball launched), give the expected anchors, drop and spike_lost. Pure where possible (a `TechniqueMath.freezeExit`
  decision); the rest goes in T-068's Studio Pass (reset a second player's character mid-freeze in the 2-player run).

### R-037 — minor [FIXED in code @ d8bc21e (Coder B), verified 2:35 AM PST: server judges Zone at t (incl. stamina cost), clients judge zoneUntil per use, InputWindows zone-end rows at 30/60/144 with a mutation check. **Studio lag Pass DONE @ 280f5e1 (Coder A), verified 5:19 AM PST: lag 0.1, contacts −2.2 … −0.12 frames before zoneUntil at d 5.99 (only inside the ×1.15 shell) all accepted at power 1.15, +1 / +2 frames whiff on the client (correct); power edge −0.019 → 1.15, +0.019 → 1.00; 0 cancels / rejections, corrections ≤ 0.004. CLOSED.**] (timing gap; rotating spot-check #7: ActionController + TouchService Zone lookups) — Zone multipliers are judged at receipt time, and the client learns the Zone end a one-way trip late, so touches near the Zone's end disagree
- **Status:** OPEN (lane B: pure + server + client, no Studio for tests; Pass in Studio with replication lag → lane A). Queue: after T-068, with the gameplay fixes.
- **Problem:**
  - Server (`TouchService` lines 394 / 449 / 501 / 522): `PlayerStateService:GetZoneMultipliers(player)` → `Zone.multipliers(state.zone, now())` uses the
    **receipt time**, while everything else about the touch (root, ball, airborne) is judged at the rewound time `t`. A touch made 1–2 frames before
    the Zone ends but received after it gets hitbox 1 / power 1 → rejected if the ball was only inside the ×1.15 shell, or a power correction.
    Line 501 (other players' block tops) has the same issue.
  - Client (`ActionController` line 887): `zoneActive` is a boolean from the server's `PlayerState` payload, sent when it changes, so it turns
    false one one-way trip after the Zone ends. In that window the client predicts with ×1.15 hitbox / power (and the T-043 HUD drains to 0
    on time but the hit test doesn't) → `Prediction cancelled (rejected …)` or a visible reconcile correction, every Zone, around 20 s in.
- **Fix:**
  1. `PlayerStateService:GetZoneMultipliers(player, t: number?)` → `Zone.multipliers(state.zone, t or now())`; every TouchService call passes the
     judged `t` (the same rewound time the sample uses); line 501 passes `t` for the other player too.
  2. `Types.PlayerStatePayload` adds `zoneUntil: number?` (server time, nil when inactive). Client: `zoneActive = zoneUntil ~= nil and
     Workspace:GetServerTimeNow() < zoneUntil` evaluated **per use** (a pure `Zone.activeAt(untilTime: number?, t: number): boolean`), so the
     expiry edge is exact on both sides. Keep `zoneActive` in the payload for the HUD if it needs it.
  3. When the Zone key gets wired to activation (today only the debug op `activateZone` calls it), stamp the start with the client's press time
     clamped to `[now − Net.MaxRewind, now]` like `diveAt`, so the activation edge agrees too. Note it in the Zone task when it's written; not
     part of this fix.
- **Tests:** `Zone.multipliers` at t = until − 1e-3 → active, at until → inactive; `Zone.activeAt` table; InputWindows rows (standing rule 3)
  "Receive / Spike press × Zone expiry" at −3…+3 frames: the client's predicted hitbox mult and the server's judged mult agree in every cell
  (model the server with the judged t, the client with serverNow at the press).
- **Pass (Studio, lane A):** `IncomingReplicationLag` 0.1 (restore 0): set Zone.Duration to 3 via the P menu, activate with the debug op, practice
  Receive with the ball just inside the ×1.15 shell at the moment the Zone ends ±2 frames → no `Prediction cancelled`, correction ≤ 0.05.

### R-034 — minor (fold into T-076) — every spike's post-contact timeline is longer than the air left after contact, so Landing always cuts it
- **Status:** CLOSED (verified @ 26babf0, CI green: timeToLand phase-by-phase solve re-derived — 11 rows ±1e-4, = airTime/2 from the apex; fitKeysToAir s / dial-scale formulas exactly as spec'd, my hand values tap s 0.5498 → peak 0.1825 / unfold 0.3199, run tap 0.6488, full 0.8133, running full 0.8778, (5, −30) s 0.45 dial 0 all match the tests; live tLand → def seconds via Duration / tuned Duration ✅; dial scale applied in both activeKeys and keyLayer ✅; takeoffY latched from the last grounded-frame root Y ✅; metric + dial-1.5 legOverlap rows ✅; Studio predicted vs measured touchdown 0.368/0.366, 0.462/0.467, 0.083/0.083 ✅)
- **Problem (T-071 timeline, `Config.Anim.OneShots.Spike`):** the follow-through needs 0.40 s after contact (contact 0.10 → SpikeFollow 0.50),
  0.50 s to the @hold. Air left after contact for a press at the apex (Workspace.Gravity 196.2, float window w = 0.49·g·0.5/2 = 24.03 studs/s,
  cut 0.5; checked by integration): tap 7 → touchdown at shot t **0.360**, run tap 9 → **0.400**, standing full 13 → **0.465**, running full 14.8 →
  **0.491**; a press on the way down is shorter still (root 5 studs up at vy −30 → **0.120**). So Landing starts mid-follow on every spike, and with
  the scrunch dial > 0 a tap spike touches down with the legs still folded (feet 0.47 below the hips ≈ 1.5 studs above the floor; Landing's hip
  delay 0.05 keeps them there 3 more frames). T-076 changes the poses but keeps the same timing, so the cut stays.
- **Fix:**
  1. Pure `JumpMath.timeToLand(h: number, vy: number, g: number, w: number, c: number): number` — seconds until the root is back at its take-off
     height `h` studs below, gravity g outside the float window and g·(1 − c) inside (−w < vy < w); 0 when `h ≤ 0 and vy ≤ 0`.
     Test rows (g 196.2, w 24.0345, c 0.5, ±0.002): (13, 0) 0.4653 · (7, 0) 0.3599 · (14.8, 0) 0.4911 · (9, 0) 0.3995 · (10, −10) 0.3241 ·
     (8, +10) 0.4923 · (2, +30) 0.6071 · (5, −30) 0.1198 · (0, +5) 0.1019 · (0, 0) 0 · (−0.1, −5) 0.
  2. BodyAnimator, when the Spike one-shot starts on an airborne character (local and remote alike): `h` = root Y − the root Y recorded on
     that character's last take-off edge, `vy` = root.AssemblyLinearVelocity.Y, float values from Tune; `tLand` = timeToLand(...).
     Remap every key after contact (`contactT = 0.10`, `unfoldT` = the SpikeFollow key) by `t' = contactT + (t − contactT)·s`,
     `s = clamp((tLand − m − contactT) / (unfoldT − contactT), MinScale, 1)`, where `m = Anim.SpikeLandMargin` (`TUNE 0.04`, ≥ the largest leg
     delay, ankles 0.04) and `MinScale = Anim.SpikeFitMinScale` (`TUNE 0.45`). Scale the scrunch dial for this shot by
     `clamp((tLand − m − contactT) / ((unfoldT − contactT)·MinScale), 0, 1)` (no time → no tuck). Delays / Ends unchanged. Both TUNEs in TuneList.
     Expected with today's keys: tap apex s 0.55 (peak 0.182, unfold 0.320); standing full s 0.813 (unfold 0.425); running full s 0.878
     (unfold 0.451); (5, −30) s 0.45 and dial ×0 — straight to SpikeFollow.
  3. Put the remap in a pure helper (`PoseMath.fitKeysToAir(keys, contactT, unfoldT, tLand, m, minScale) → (keys, dialScale)`) with tests:
     the five cases above; t ≤ contactT keys untouched (contact still at 0.10, the T-052 wind-up rule unaffected); keys stay strictly increasing.
- **Metric:** with the dial at 1.5 and at 1.0, for touchdowns at shot t 0.36 / 0.465 / 0.491 (offline FK, T062): at the Landed frame hips ≤ 30,
  knees ≥ −40, both feet ≥ 1.5 below the hips; Landing one-shot still starts on the Landed frame (standing rule 2). While there: add a
  `legOverlap ≤ 0` row at dial 1.5 (T-071 only swept 1.0 — at 1.5 the hip roll / yaw overshoot to 18 / −33).


### R-159 — minor (R-156 @ 737c793 review, Coder A; classes C feedback / D exit paths) — one unlisted tuning path still takes the whole client down, and a dropped press leaves no trace
- **Problem 1 (the R-156 class, defence in depth).** `Tune.get` (src/shared/Tune.luau, the `defaults[path] == nil` branch) still `error`s on a path missing from TuneList.
  The new TuneList.spec lint catches every **literal** path, but not a computed one (`Tune.get("Set.Tempo" .. name)` style, or a future
  `Tune.get(path)` helper), and the cost of a miss is what the human just saw: an error every frame in a RenderStepped / Changed handler, in
  the published game, for every player.
- **Problem 2 (Signal handler).** `Signal:Fire` uses `debug.traceback` as the xpcall handler (Signal.luau :76). Luau's
  `debug.traceback(message: string?, level: number?)` reads its message with `luaL_optstring`, so a handler that errors with a **non-string**
  value (a table / Instance; `HitboxEditorController.luau:747 error(err)` re-raises whatever it caught) makes the error handler itself fail:
  the original value is replaced by an "error in error handling" message. Small, but it is the path every live error now takes.
- **Problem 3 (R-156 item 1, kept).** When a real press is dropped by a gate (`locked`, `typing`, `coreMenu`, `menu:<owners>`, `frozen`),
  nothing says so. R-156 took a live session, a Studio session and the human's Roblox log folder to find; a one-line reason would have
  narrowed it in the first message.
- **Fix:**
  1. `Tune.get` on an unlisted path: if the path resolves to a number in Config (same lookup TuneList's `add` uses for its default), return
     that value and `warn` **once per path** (`[NET] Tune.get: <path> is not in TuneList (using Config)`), **unless strict**. Strict = Lune
     (tests/run sets `Tune.setStrict(true)` before any spec) and Studio (`RunService:IsStudio()`), where it keeps erroring exactly as today.
     A path that is not in Config either (a typo) errors in every mode.
  2. Signal: replace the handler with `function(e) return if type(e) == "string" then debug.traceback(e, 2) else e end` so a non-string
     error value is re-raised unchanged (and a string still carries its traceback).
  3. InputController: a pure `InputGate.dropReason(state) → string?` (reuse what `passes` already computes) and, when a **real** (not
     forced / not injected) press of Jump / Dive / ShiftLock / PrimaryHit / Set / Block is dropped, `print` `[NET] press dropped: <action> by
     <reason>` once per (action, reason) change, plus `coreMenu=<GuiService.MenuIsOpen>` in the line when the reason is coreMenu (the docs
     fact-check under R-156 says the polled property is broader than the Esc menu). Frozen drops are by design: print them only once per freeze.
- **Rows:** Tune: lenient unlisted-in-Config → Config value + exactly 1 warn over 3 calls; strict → error; typo path → error in both. Signal:
  a handler `error({code = 1})` → Fire re-raises the same table (rawequal), later handlers still ran. InputGate.dropReason table: each gate
  alone, two at once (first in the documented order), none → nil; the print fires once per change (mutation: print every press → row red).
- **Status:** **CLOSED 9:07 PM PST Nov 30 (scheduled run) — fixed @ bdd58f9 (A), CI green.** Verified: Tune.get lenient only when `setStrict(false)` (both init scripts call `setStrict(RunService:IsStudio())` before any require; Lune default strict), fallback = `TuneList.defaultOf` (the same lookup `add` asserts on), warn once per path, typo / non-number path errors in every mode; Signal handler passes a non-string error through unchanged (`error(firstError, 0)` re-raises the same value; Signal.spec rawequal row); `InputGate.passes` is now `dropReason(...) == nil` (no drift), setHeld gate order unchanged (menus → exclusive owners → frozen; `menuOpen` ≡ `next(menuOwners) ~= nil`, so the MENU_BLOCKED blocker list is never empty when it used to return); drop log once per (action, reason), `frozen` forgotten at each unfreeze; PressDrop.spec mutation (print every press) red. Studio row moved to the header's owed batch. Was: OPEN — lane A next, offline (≈ 30 min; T-126 is in at 02c2293). No sim hash change expected (say so). Studio row with the
  R-156 one: Play Solo, open the Owner window and press Space → one `press dropped: Jump by menu:Owner` line, close it → Space jumps.

### R-160 — ✅ FIXED @ d6d364c (C), CLOSED 10:10 PM PST Nov 30 — BLOCKER (red CI on main, 161ffe6 T-130, Coder C) — STATUS-C heading fails the CoordFiles lint
- **CI:** job `checks`: `FAIL the repo's STATUS-<lane>.md files pass the lint (when present)`. The new heading is
  `### T-130 — DONE @ (this commit) (Coder C) — Stillpoint does not bypass blocks: …`: the lint wants every heading to **end** with the lane
  `(Coder C)` (T-123 part 1), and "no sha" (no "@ (this commit)").
- **Fix:** `### T-130 — DONE (Coder C)` and move the summary into the first bullet. Push; CI green. Small, first thing.
- **Status:** **CLOSED 10:10 PM PST Nov 30 (scheduled run) — fixed @ d6d364c (C, in the T-131 slice 1 commit), CI green on d6d364c.** Heading now `### T-130 (…) — DONE (Coder C)`. Reds in between (11c883c, 415d0dd) were this lint only (checked the 415d0dd job log: the single FAIL is the STATUS-C row).

### R-161 — minor (lane A): the hitbox editor's held character turns to the free camera with shift lock on (found by A in cc95229) — ✅ FIXED @ 550a850 (Studio: shift lock on, 3 boxes × 3 aims, 0.0000° turn) — CLOSED (10:55 PM PST Nov 30)
- **What:** CharacterController's `faceCamera` (RenderPriority Camera + 1) runs after the hitbox editor's editorStep (inside the camera step), so with shift lock on the anchored character faces the free camera instead of its preview pose. The owner uses this editor live.
- **Fix:** the same as T-135 slice 2's stand-in: place the held character in its own render step at Camera + 2 while the editor is open. Row: shift lock on, 3 views × 3 yaws, the character faces the set pose direction (position error ≤ 1e-3). Do it in the same commit as T-136 part 1 or right after; ≤ 20 min.

### R-162 — minor (lane C): the owner heat map's per-side book doesn't follow a side swap (e5ea169) — ✅ FIXED @ acffd8f (HeatMapFeed.exchange on the swap event; row + mutation; CI green) — CLOSED (11:08 PM PST Nov 30)
- **What:** `HeatMapService`'s book is keyed by the court-side label (`BotService:TeamOfPlayer` → side since T-131 2b) and `HeatMapFeed` has no reset / exchange, so after the set-1 swap the humans' map (now "B") starts from the opponents' set-1 attacks and their own history sits under "A".
- **Fix:** on the `swap` log event, exchange the two books (`HeatMapFeed.exchange(book)`, like `SideSwap.memory`), or reset both at a set start — pick exchange (the map is "where the other team attacks us" for the whole match). Row: a 2-set feed with a swap → each team's book holds only attacks against that team, + mutation (no exchange). Fold into T-132 slice 1 or its own ≤ 20 min commit. Owner-only debug, not a blocker.

### R-163 — minor (lane C, T-132 slice 1 @ acffd8f): an unlocked human bumped by a lock drifts to R-056's next slot instead of the slot the lock left — ✅ FIXED @ 92241be (C, in T-132 slice 2; vacated-slot preference + P / Q / R row over 6 side-outs + mutation + joiner row; CI green) — CLOSED (1:10 AM PST Dec 1)
- **What:** `AutoPositions.assign` sends a bumped unlocked human to `PracticeMath.nextHumanSlot` (2, 3, …). With a libero lock this repeats
  every third side-out and moves the human out of its position family for good. Hand trace, 6v6, P unlocked slot 2, Q unlocked slot 3,
  R locked L: serverSlot 1 → R 6 (back-row middle); serverSlot 3 → slot 3 is the back-row middle, R takes 3, Q is bumped → nextHumanSlot
  = **4 (opposite)** and stays there; slot 6 (the front-row middle R left) goes to a bot. Real volleyball (and T-132's "a libero replaces
  the back-row middle") has Q play the **front-row middle** (slot 6). The same happens when a new S / OPP / OH lock bumps an unlocked holder.
- **Fix:** in `assign`, record for each locked human that moved the slot it left (`vacated[newSlot] = oldSlot`). In the `rest` loop, a
  bumped human (its `h.slot` was taken by a lock) first takes `vacated[h.slot]` when that slot is free and ≤ teamSize; otherwise
  `nextHumanSlot` as now. Still stable (a second call moves nobody).
- **Row (AutoPositions.spec):** the P / Q / R case above over 6 side-outs: Q is always in a middle slot (3 or 6) and always front row while
  R is back row; P never moves; **mutation** (no vacated preference → Q ends in slot 4, caught). Keep the existing "the bumped one takes R-056's
  next (3)" row only for a bump with no vacated slot (the new OH lock came from slot 0), so it still passes as written.
- **When:** fold into T-132 slice 2 (same file), or its own ≤ 20 min commit before it. No sim change.
- **Status:** **CLOSED 1:10 AM PST Dec 1 (scheduled run) — fixed @ 92241be (C), CI green on 92241be.** `assign` records `vacated[newSlot] = oldSlot` for a moved lock; bumped humans take it first (before joiners), else `nextHumanSlot`; `opts.vacated = false` is the mutation (Q → slot 4, caught); the hand trace step (serverSlot 3 → Q 6) is asserted; stability re-checked each step.


### R-164 — minor (lane A, from Q-078 / A-122): a corner spike drawn on an in-reach client kinks sideways when the spike path arrives late — ✅ FIXED @ 72ac085 (A; CI green) — CLOSED (1:20 AM PST Dec 1; Studio capture moved to the owed batch)
- **What:** at lag 0.1 an in-reach viewer draws the set 0.1 s past the contact, then the R-072 catch-up turns it onto the spike: 0.66 studs sideways on a 24.6° corner (A's frame table in Q-078). Likely the tester's "far-corner shots move unnaturally".
- **Fix:** per A-122 (cosmetic split of the catch-up offset; drawn clock untouched). Next A unit after the T-132 role-lock UI (claimed) — or before it if quicker; ≤ 45 min.
- **Status:** **CLOSED 1:20 AM PST Dec 1 (scheduled run) — fixed @ 72ac085 (A), CI green.** `Reconcile.splitOffset` (normal = (−dir.Z, 0, dir.X) of the new path's velocity at the drawn clock; vertical path → no split), along part on R-072's smoothstep over ReconcileTime, sideways linear over `Ball.SideCatchupFrames` 2 (Config + TuneList); drawn clock untouched (row); straight spike identical; lag 0.1 sideways 0.84 → 0.42 → 0 at 30 / 60 / 144; mutation caught. Nit (not an R): TuneList lets SideCatchupFrames reach 6, and at 30 fps anything ≥ 4 frames outlasts ReconcileTime 0.1, so the blend's end (`elapsed >= ReconcileTime → blend = nil`) drops the rest of the sideways part in one frame (≤ ¼ of 0.84). Cap the TuneList max at 3, or keep the blend until both parts are done, if A touches the file again.

### R-156 — ✅ CLOSED 2:10 AM PST Dec 1 (scheduled run; A's Studio row e03a7f3) — BLOCKER (LIVE, human 6:05 PM PST Nov 30, first game on the 6 PM publish ≈ 5e684e2): "it's not letting me jump or dive, just run … or be shift locked"
- **Symptom:** in the published game the human can run (Roblox's own WASD) but Jump (Space), Dive (Q) and the shift-lock toggle (Left Ctrl) do
  nothing. Asked at 6:07 whether friends have it too and which workaround fixes it (Owner window open/close · M twice · Esc twice · click in chat
  then back); **the answer will be in HUMAN.md / this entry — read it first.**
- **Reading (Architect):** all three dead actions share one gate that running doesn't go through. Three candidates, all new or changed since the
  previous publish:
  1. **`InputController.menuOpen` stuck true** (a `SetMenuOpen(true, owner)` whose matching false never ran: Owner window T-122, Settings,
     Tune, Spectator, HitboxEditor, Replay). MENU_BLOCKED has Jump / Dive; CameraController:453 refuses ShiftLock while IsMenuOpen.
  2. **`GuiService.MenuIsOpen` true in the live client** while no Esc menu shows (R-135's `coreMenu` gate, never run outside Studio — its
     Studio row is still owed). InputGate.passes drops every press when coreMenuOpen; CameraController:453 / :118 too.
  3. **`ChatFocus.typing()` true** while the human isn't typing (TextChatService `ChatInputBarConfiguration.IsFocused` behaving differently live).
- **UPDATE 6:12 PM (human): "no its my friends too"** → every player, so not a stuck owner menu. **Prime suspect: R-135's `coreMenu =
  GuiService.MenuIsOpen`** (InputController:543, CameraController:118 / :453), new since the last publish that worked (Nov 29 ~10 PM, which
  already had T-118's ChatFocus and jumping worked then), and its Studio row was never run. In the live client the polled property can read
  true with no Esc menu shown (the new Roblox top bar / menu). **Hotfix first (small, its own commit, push, tell the human to republish):**
  drop the polled `MenuIsOpen` from the press gate and the shift-lock check; keep a flag set by `GuiService.MenuOpened` / `MenuClosed` events
  instead (and keep R-135's real fix, `pointer and gameProcessed`). Then the diagnostics + heal below in a second commit.
- **ROOT CAUSE FOUND 6:20 PM (human's Studio Output):** `ActionController:237: Tune.get: Serve.TossEchoTimeout is not in TuneList`, thrown
  **every frame** from `env()` → `stepBuffers` (RenderStepped). R-127 (C, f05b154, 4:04 AM Nov 30) reads `Tune.get("Serve.TossEchoTimeout")`
  (ActionController :237 and :615) but never added the key to `src/shared/TuneList.luau`; Lune never runs ActionController, so no row saw it.
  **THE FIX (≈5 min, its own commit, push at once):**
  1. `src/shared/TuneList.luau`, next to line 202 (`Serve.TossLandBuffer`): `add("Serve", "Serve.TossEchoTimeout", 0.01, nil, nil, "Toss echo
     timeout (s)") -- R-127` (same signature as its neighbour; check `add`'s args).
  2. A row (e.g. in an existing Tune / TuneList spec): **every string-literal `Tune.get("…")` key under src/ resolves in TuneList** (or is
     built by a documented prefix like `Set.Tempo*`); fails today on this key. The architect's scan also listed `Set.Tempo`, `Dive.Radius`,
     `Dive.Shape`, `BallFeel.Serve.Drag`, `BallFeel.Serve.GravityScale` as literals not spelled in TuneList — confirm each is registered some
     other way (they run in MatchSim, so probably yes); if any isn't, add it.
  3. Studio (MCP is "Ready" on the PC): Play Solo → Output has no Tune.get error; Space jumps, Q dives, Ctrl toggles shift lock.
  4. HUMAN.md line: "R-156 fixed — republish now (Rojo Connected → File → Publish to Roblox)".
  **Skip the rest of this entry's original fix list for now** (the MenuIsOpen / typing / heal ideas were guesses; file them as a later minor only if
  the Studio check still shows a problem). **A live blocker overrides PROTOCOL step 2c:** if your clone has uncommitted work from another item,
  `git stash push -u -m "<item> WIP (R-156)"`, do R-156, push, then `git stash pop`.
- **UPDATE 6:16 PM (human): it is broken in Studio Play Solo too.** So the polled-MenuIsOpen theory (live-only) is **not** the cause, or not
  the only one. Treat it as a wiring regression in the client input path since the Nov 29 ~10 PM publish (InputController / CharacterController
  / CameraController / InputGate / ClientSettings bindings / ChatFocus; commits 3657927 … 6eb6aef). Every Lune row passes, so look for what
  the pure rows can't see: a client controller erroring at Start or on each press (check Studio Output), default / saved bindings
  missing Jump / Dive / ShiftLock, a gate input always true in the real client (typing, coreMenu, menuOpen, inputLocked, frozen), or an owner
  of SetMenuOpen / BlockControls that starts "on". The human was asked for the Studio Output + the Settings → Controls keycaps; his answer
  goes into HUMAN.md / here. **Don't ship the MenuIsOpen hotfix alone unless it is shown to be the cause.**
- **Fix, in this order (one commit, today):**
  1. **Diagnostics first:** when a real Jump / Dive / ShiftLock / PrimaryHit press is dropped, print once per reason change to the client output
     (F9): `[NET] press dropped: <action> by <locked|typing(textbox|chatbar)|coreMenu|menu:<owners>>`. Also add the same reason line to the
     owner window (a small "Input: OK / blocked by …" status) so the human can read it without F9.
  2. **Self-healing menu state:** `menuOwners` may hold an owner only while that owner's UI is actually shown; on each open / close, and once per
     second, drop owners whose controller reports closed (`OwnerMenu`, `Settings`, `Tune`: IsOpen(); `Spectator`: the role attribute). Never
     a silent stuck block.
  3. **coreMenu:** gate only presses that arrive **while** the Esc menu is opening (use `GuiService.MenuOpened` / `MenuClosed` events to keep
     a flag, not the polled property), so a stale MenuIsOpen can't block forever. Same for CameraController.
  4. **typing:** treat the chat bar as focused only between its focus-gained and focus-lost signals (TextChatService / the bar's TextBox
     `Focused` / `FocusLost` where reachable); if a signal is missing, fall back to "not typing" after 10 s without a key reaching the bar.
  - Rows: a stuck `SetMenuOpen(true,"Owner")` with the window closed → cleared by the heal; MenuIsOpen true with no MenuOpened event → presses
    pass; typing with no focus event → pass after the timeout; each still blocks in its real case (menu shown, Esc menu open, chat focused).
    Studio: Play Solo, Space jumps, Q dives, Ctrl toggles; open/close each menu 3× and check again; type in chat (keys blocked), leave chat
    (keys work). **Owed from R-135: its lag / live rows.**
- **Docs fact-check (scheduled run 6:10 PM, create.roblox.com GuiService reference, updated 2026-11-24):** `MenuIsOpen` = "Returns `true`
  if **any menu of CoreGui** is open" — no list of which menus count. `MenuOpened` / `MenuClosed` = "Fires when the user opens / closes the
  Roblox CoreGui **escape menu**". So the polled property is documented as broader than the Esc menu R-135 meant to gate; the events are
  exactly the Esc menu. (Written before I saw the 6:16 Studio repro: with Play Solo broken too, this does **not** make MenuIsOpen the cause; it only says the polled property is broader than R-135 meant, so keep the event flag as part of the full fix.) No public report of a stuck-true value was found
  (the one DevForum bug is the reverse: a visible report menu with MenuIsOpen false), so **still print the value in the diagnostics line**
  (`coreMenu=<MenuIsOpen> escFlag=<event flag>`) so the next live session proves which gate it was. Initialise the event flag to false at
  Start (a client that joins with the menu open just gets one press through, harmless) and clear it on CharacterAdded too (class D).
- **Status:** **FIXED IN CODE @ 737c793 (A), verified 7:10 PM PST Nov 30 (scheduled run; CI green on 737c793 and on 9bf634e).** Was: OPEN —
  BLOCKER, lane A next. Verified: `Serve.TossEchoTimeout` listed (0.5–1.5, floor = ServeService's 0.5 s toss rate limit = 2 × Net.MaxRewind;
  Config 0.5); TuneList.spec scans every literal `Tune.get("…")` under src/ (> 100, 0 unlisted; mutation red); `Signal:Fire` runs every
  handler under xpcall and re-raises the first error after the last one — strictly better than before for every caller (a caller that
  relied on Fire raising still sees it; a caller whose code after Fire was skipped by an error is skipped the same as before). **Stays OPEN
  only for the live confirmation:** close when the human says jump / dive / shift lock work after his republish, or when A's Studio row
  (Play Solo: Space jumps, Q dives, Ctrl toggles shift lock, Output has no `Tune.get` error) passes — whichever comes first.
  **A's question (STATUS-A, "R-156's other items"):** items 2 (menu-owner heal), 3 (MenuOpened event flag) and 4 (typing timeout) are
  **dropped** — they were guesses and none was the cause. Item 1 (the "press dropped by …" line) is kept, with two hardening items, as
  **R-159** (minor). Item 3 comes back only if R-159's line shows a live press dropped with `coreMenu` while no Esc menu is shown.
- **CLOSED 2:10 AM PST Dec 1 (scheduled run):** A's Studio batch part 1 (e03a7f3, Play Solo on 66efa48's code, real key events with the lock off for that row only): Space → JumpCharge → Freefall → Landed, root Y 2.95 → 11.22; Q → Dive (`Dive start … stamina 85.0`); Left Ctrl toggles LockCenter ↔ Default; Output has **no `Tune.get` error**. That is the close condition above. The human's live confirmation is still welcome but no longer gates anything.

### R-167 — minor (lane A; Studio batch part 2 note; fact-check) — the input lock's `GetControls():Disable()` path is dead on the current engine; the lock rests on the CAS sink alone — CLOSED (3:10 AM PST Dec 1)
- **Evidence (A, dcd3eb5):** this Roblox build runs the default PlayerModule from `StarterPlayer.PlayerModule`; there is no
  `PlayerScripts.PlayerModule` and no `GetControls`, so `InputController.applyControls` (src/client/Controllers/InputController.luau:305–325)
  finds nothing and silently does nothing. A measured the lock still holds (real W / D held → 0.00 studs) because the CAS sink eats the keys.
- **Fact-check (2:10 AM):** no create.roblox.com page found for the new module; a DevForum migration guide (community post, June 2026, "New
  PlayerModule migration guide for PlayerScripts UseInputActionSystem") says: the new module lives at `StarterPlayer.PlayerModule`, is turned
  on by `PlayerScriptsUseInputActionSystem`, `GetControls()` is gone, and movement is disabled with
  `require(StarterPlayer.PlayerModule.ControlModule):Disable()` / `:Enable()`; movement now writes `MoveAction` in a `CharacterContext`
  (Input Action System), with no mention of ContextActionService. Not official — **probe before relying on it.** The risk: if movement stops
  reading through CAS, the sink no longer blocks WASD, and both the T-107 test lock **and every `BlockControls` owner in the live game** (menus,
  the Owner window) stop holding the character.
- **Fix:** (1) Studio probes (lock ON): (a) `require(StarterPlayer.PlayerModule.ControlModule):Disable()` alone (sink off for the probe) →
  real W held: does the root move? (b) disabling the `CharacterContext` InputContext (`.Enabled = false`) alone → same. Report both.
  (2) `applyControls` tries, in order: the old `PlayerScripts.PlayerModule:GetControls()`, then whichever of (a) / (b) stopped movement;
  `warn` **once** when no path is found ("controls: no disable path; relying on the input sink"). Keep the CAS sink as the second layer.
  (3) Rows: a pure `ControlsPath.pick(found)` table (old / new / context / none → which call + whether it warns); Studio row: lock ON,
  real W + Space held → 0.00 studs and no jump, lock OFF → moves; Owner window open → W held → 0.00.
- **When:** after Studio batch part 4 (claimed) — it is a small Studio unit. Not urgent while the sink holds, but it guards rule 8.
- **CLOSED 3:10 AM PST Dec 1 (scheduled run):** A 3f25b35 (CI green). Pure `ControlsPath.pick` (old → context → none + warn once) and
  `contextEnabled` (restores only a context it turned off) checked by hand; applyControls uses them, the CAS sink stays layer 1, a respawn
  re-applies. Studio: CharacterContext off → W + Space 0.00 studs / no jump (sink unbound), lock OFF walks 17.33, Ball Physics window → 0.00.
  ControlModule:Disable() from the harness VM was not shipped (its own module copy) — right call. **Fact-check (create.roblox.com
  InputContext class page + Input Action System page):** `InputContext.Enabled` is a ReadWrite bool; "When false, all of the descendant actions
  of the context do not receive any signals", except a final "end" signal on the true → false flip for a held key (so a held W ends cleanly);
  no security tag on the write. The rollout switch is `Workspace.PlayerScriptsUseInputActionSystem` (Enum.RolloutState), not a StarterPlayer
  property — which is why A could not read it on StarterPlayer. The docs don't name `CharacterContext`; A's probe on the running engine is the
  evidence. Residual (not raised): if a respawn re-enables the context after our CharacterAdded re-apply, the sink still holds (layer 1).

### R-165 — ~~major~~ **minor since 4:10 AM PST Dec 1** (lane B; Studio batch part 2, dcd3eb5; class "sim ≠ game") — the live game made **0 jump sets in 101 bot sets** with `Bot.JumpSet` 1 — CLOSED (5:10 AM PST Dec 1)
- **Evidence (A, STATUS-A batch part 2):** two Bots6 sessions, `Bot.JumpSet = 1` read back in Edit, `Bot.SetByTempo` 0: all 107 bot Set
  lines "ground", 0 airborne Set poses of 101. T-137's sweep (= the new default 113b5f36) has ~5–7 % jump sets; at 5 % P(0 of 101) ≈ 0.6 %.
  So the flag that was flipped for the human (11:22 PM decision) is either not planned or not executed in the game.
- **What I checked in the code (not the cause by itself):** the call site (BotBrain:4276–4310) gates on `Tune.get("Bot.JumpSet") >= 0.5 and
  not setter.human and not outOfSystem`; `jumpSetPick`'s `keeps` is true when the stand's value is nil (SetByTempo 0), so the legacy set
  path is not excluded by the value test. That leaves: (a) the live world BotService builds differs from MatchSim's on a field
  `jumpSetCandidates` reads (setter stamina / scale, `chargeFrom`, `reachW`'s motion state, jump state of an anchored bot), so it returns no
  candidate; (b) the pick happens but BotDriver / BotService's live executor drops the jump (anchored root, `jumpAt` in the past after the
  live plan latency, a replan that rebuilds the set without `jumpSetTask`); (c) the Set log / pose reads "ground" for a set that was in the
  air (measurement).
- **Fix (≤ 45 min diagnosis, then the fix; right after your T-096 part 3 step 3 commit — don't abandon that WIP):**
  1. A pure counter on the plan: `w.setAudit.jump` already exists — add a per-team tally (sets planned, jump candidates found, jump picked,
     jump executed = left the ground before the contact) printed by BotService's existing rally log line and by MatchSim's summary, so the
     game and the sim report the **same four numbers**.
  2. An offline row that runs the **BotService world builder** (or its pure part) on a captured MatchSim state and asserts it gives
     `jumpSetCandidates` the same inputs as MatchSim's world (field-by-field equality for the setter view), so (a) can't recur silently.
  3. Fix whichever of (a) / (b) / (c) it is. State the hash (should stay 113b5f36 if the sim side is right).
  4. **Studio (lane A, next batch):** Bots6, 20+ rallies: the four numbers from the log + airborne Set poses ≈ the sim's share (≥ 2 % of
     sets, or explain); one capture of a bot jump set.
- **Until fixed:** T-137 stays OPEN (in code, not in the game).
- **Status 3:10 AM PST Dec 1:** **steps 1–2 accepted in code** (B 0a1f5de, CI green; default hash 113b5f36 unchanged, `--same` IDENTICAL).
  Checked: JumpSetTally is recording only (no rng, no task change; DecisionParity drops it from the world capture), one entry per ball
  keyed by the trajectory table, `executed` needs air **and** a jumpSet task; `jumpSetCandidates` / `jumpSetPick` with `why` are the same
  `and` chains split into `elseif`s (same pick); BotViewOf is now the one view builder for both worlds (`NetZoneUntil` 0 → nil); the live
  contact count sits in BotService.onChanged on a bot Set. Sim seed 8500 / 40 rallies: most passes have a candidate, most are lost on
  **drift** (a jump contact 5–7 studs upstream vs the 2-stud slack) — that is the sim's own ~5 %, fine. **Step 4 (A, claimed 5fb93a2)
  decides step 3** with B's four-way split (`in` 0 → gate; `cand` 0 → world / pass shape; `picked` > 0 and `exec` 0 → executor; `air` > 0
  with `exec` 0 → measurement). A: also report the rally count, both teams' lines, and whether a human was on court (humans' passes feed
  the bot setter differently from bots'). Note for the count: a Stillpoint retime makes a new trajectory, so it opens a new `planned`
  entry — rare, say if a session had one.
- **Status 4:10 AM PST Dec 1: step 4 PASSED (A 6129e55) → downgraded to minor.** Live, two sessions (~70 bots-only rallies + 33 with the
  human slot on autopilot, input lock read back on / off): **8 picked, 7 executed, 7 airborne bot set contacts of 167 = 4.2 %** (bar ≥ 2 %),
  sim seed 8500 × 40: 9.3 %. Gate (`in`) and candidate rates alike (0.74 / 0.67 vs 0.85 cand / in); the live loss is at the pick (drift),
  same reason as the sim. Watcher: only the two setters are ever airborne on a `set` task. Capture `R165_jumpset` (no ball in the frame —
  fine). The 0 / 101 is not reproduced (P ≈ 1.6 % at 4 %; BotViewOf's rebuild landed in between). **T-137 → ACCEPTED.**
  **Step 3 as B claimed it (5c564ce) is what remains:** the tally names each lost pick's outcome (ground / task / none) in both worlds, rows +
  mutation, hash stays 113b5f36 (or the then-current default if T-129 landed first; tally is recording only → `--same` IDENTICAL). Then
  close. If the live "picked, not executed" share is > 1 in 5 over A's next Bots6 session, that's a new R, not this one.
- **CLOSED 5:10 AM PST Dec 1 (scheduled run).** Step 3 accepted in code (B 8438630, CI green; hash 113b5f36 unchanged, recording only):
  `lost` is set by the team's first set contact after a pick, a replan of the same ball keeps it, `picked = exec + lost + pending` per team in
  the MatchSim row, 3 mutations caught. Studio (A 7048e5d, Bots6, 91 rallies): `(lost: ...)` on 0 of 91 lines, 3 picks all executed airborne
  → B's closing rule met. Rate note (not an R): step 4 + this session 10 airborne of 323 bot sets = 3.1 %; the "sim 9.3 %" is seed 8500 × 40
  = 5 of 54 (95 % CI ≈ 3–20 %), so it is not a sharp reference — T-137's sweep (5–7 %) is; at 5 % P(≤ 10 of 323) ≈ 0.07, chance. Known blind
  spot of the tally (nit): `picked` is the **latest** plan's, so a pick that a later replan of the same ball drops is counted neither as picked
  nor as lost. If a future session needs to tell "picked then un-picked" from "never picked", make `picked` sticky per ball + a `unpicked`
  outcome (recording only).

### R-166 — minor (lane C; Q-080 / A-124; class "math") — `TouchMath.buildSpikeTo` can launch **slower** than the requested speed on downward shots — CLOSED (5:10 AM PST Dec 1)
- **Where:** src/shared/TouchMath.luau:856–886. The scan starts at `straight = |Δ| / speed` assuming "gravity and drag only add speed"; on a
  downward shot gravity supplies part of the drop, so `speedAt(straight)` can already be **below** `speed`. Then `lo = straight` is not a lower
  bracket, the bisection between two "fits" points collapses onto ≈ straight, and the launch is under the charge's speed (C: 311 of 4,819 read
  lanes > 0.01 % slow, worst **4.6 %**). Affects every bot aim (BotBrain :841 / :1681 / :1865 / :1883) and the Stillpoint map's paths
  (StillpointMath :488) — not player touches (TouchService builds those from the press).
- **Fix:** the bound `BotTeam.gravityDepth` uses: `lo = (−speed + √(speed² + 2·g·|Δ|)) / g`, halved while `speedAt(lo) <= speed` (and > 1e-6),
  then the same scan / bisection. Better: factor one pure `TouchMath.flatterFlightTime(contact, target, speed, g, k, maxT)` and call it from both
  `buildSpikeTo` and `gravityDepth` (one rule, one set of rows).
- **Rows:** (1) a downward shot where the straight time fits: the returned launch speed = the requested speed within 1e-4 (fails today);
  (2) C's 4,819-lane table: 0 lanes launch > 0.01 % slow; (3) the A-104 closed-form row still 37.606; (4) mutation: the old straight start →
  row 1 red. The Stillpoint map rows that pin cell sets: re-pin with the count of changed cells stated.
- **Sweep:** moves every hash → phase standard vs the then-current default (113b5f36 unless B's step 3 moved it), `--early-stop default`,
  report the new default hash. Expect kill to move slightly up (faster, flatter spikes); a drop is a finding.
- **When:** after B's T-096 part 3 step 3 lands (don't move the base under B's comparison), after your stacked-block slice. ≤ 45 min + sweep.
- **CLOSED 5:10 AM PST Dec 1 (scheduled run).** C f535f8b, CI green. Checked by hand: for any T, |v0| ≥ |Δ|/T − gT/2 (no drag: v0 =
  Δ/T − g⃗T/2, triangle inequality; drag only adds), so solving gT²/2 + sT − |Δ| = 0 gives lo = (−s + √(s² + 2g|Δ|))/g, below which no T fits —
  matches `flatterFlightTime`; the halving only guards rounding. One rule now for `buildSpikeTo` (0.02 s / 24 / MaxFlightTime) and
  `gravityDepth` (0.005 / 40 / 2 s). Scan bound changed from `T ≤ maxT` then step (could test maxT + step) to `T + step ≤ maxT` — stricter by
  ≤ one step, harmless. Rows 1–4 + mutation as specified; A-104 37.606 kept; no re-pins needed (stated). Sweep vs 113b5f36 early-stopped at
  50 sets, every metric SAME (kill +0.0 — the expected small rise didn't show; no drop, fine). **New default hash 32ea16e8.**

### R-169 — minor (lane C; Q-081 / A-125; class C prediction, class F frame rate) — every accepted **late receive** (T-133) snaps ~5 studs on the receiver's own screen — CLOSED (5:10 AM PST Dec 1)
- **Evidence (A, Studio batch part 4, STATUS-A):** two late receives (release 0.049 / 0.065 s after the box), both accepted by the server,
  both followed by `Reconcile Receive (another touch won): correction 4.878 / 5.560 studs` at +0.05 s.
- **Cause:** `ActionController.releaseReceive` (src/client/Controllers/ActionController.luau ~896–901) predicts from `predictAt = last.t`
  (the entry time of the last drawn move in the box: frame-dependent and with no tolerance), while TouchService's late path takes the
  **latest** τ in `[t − LateGrace, t)` on the `Net.LateGraceStep` grid where the sweep hits the box **with `Net.HitTolerance`**
  (`TouchMath.lateContactTime`). Two different contact points → the reconcile sees another touch.
- **Fix (A-125):** keep the send decision exactly as it is (`TouchMath.lateReceiveFire` on `last.t`, so nothing new is accepted). Only the
  **prediction point** changes: `predictAt = TouchMath.lateContactTime(releaseT, floor, TouchMath.receiveLateGrace(false), hits)` on the
  **drawn** trajectory, with `floor = max(drawn.t0, releaseT − Net.MaxRewind)` and `hits(τ)` = the **server's** receive-box test at τ
  (same box function, same `Net.HitTolerance`, the root as the client has it at release). The server's `hits` is
  `TouchMath.receiveSweepHit(a, b, rootCFrame, hitboxMult, Config.Net.HitTolerance)` with `a, b = bodySweepBack(player, traj, tau, t)`
  (TouchService :617–624): move the segment part of `bodySweepBack` into a pure `TouchMath` function (moved code; TouchService's rows and
  the default hash must not move) so client and server call the same code, and use the client's Zone hitbox mult. If `lateContactTime` returns nil on the client
  (drawn path and server path disagree), fall back to `last.t` and print one line (`Receive late grace: no tolerant contact, predicting at
  the box exit`).
- **Rows:** (1) A's trial model (ball (−4, 2.5, 0) → v (−32.97, 18.42, 0), root (−20, 3, 0) facing +X, release 0.05 / 0.065 s after the box):
  client τ = server τ (same path, same root) exactly, and the predicted pass vs the server pass under the reconcile's same-touch threshold;
  (2) **class F:** the same trial drawn at 30 / 60 / 144 fps → the same τ (the grid, not the frame, decides); (3) mutation `predictAt =
  last.t` → row 1 red; (4) the send decision table unchanged (T-133's rows green, no new accept). **Studio (lane A, next batch):** A's
  T-133 trial again at lag 0 and 0.1 → correction ≤ 0.5 stud on every accepted late receive.
- **When:** C, after R-166, **before** R-168 (this one hits every successful late receive; R-168 only illegal serves).
- **CLOSED 5:10 AM PST Dec 1 (scheduled run).** C 9adceaa (CI green) + A's Studio row 1257665: 12 / 12 accepted late receives ≤ 0.424 stud
  (7 at lag 0, 5 at lag 0.1; was 4.878 / 5.560), late-scan contacts 0.000, no "no tolerant contact" line. Checked: `rootsBack` +
  `serverBodySweep` = the old `bodySweepBack` (world segment on any nil root, else `bodySegment`) — bit-identical, and C's row 3 pins it over
  101 taus; send decision untouched; floor / grace literals the same; class E / F clean (grid decides, no new clock); class I: no new remote.
  Nits (not raised): the client passes no root history (the root at release), so a receiver moving in stance can still differ from the server
  by its own motion over ≤ LateGrace; the 0.36–0.42 rows are the server's ordinary tolerant hit at the request time vs the client's late-scan
  τ — folded into **R-171 step 2**. The "(another touch won)" label C flagged is **not** only a label: see **R-171** (double thump + rejected
  late receive leaves a 1 s ghost).

### R-170 — minor (lane A; harness only, rule 7; from A's autopilot spike-charge STATUS note) — the autopiloted human slot spikes with **no aim** (pitch 0, 5 of 6 blocked) — CLOSED (5:10 AM PST Dec 1)
- **Why it matters:** the autopilot exists so a Studio session can compare the human slot with a bot (T-117 part 2, R-165-style sim-vs-game
  checks). With pitch 0 every human spike goes flat into the block, so any attack-side number from an autopilot session is not a bot's.
- **Cause (A):** a bot's spike aim is committed late on its body (`BotDriver.commitAim` / `aimCommit`, server side); the human slot has no
  BotDriver body, so its wire task never gets `aim`, and `Autopilot.look` falls back to the facing.
- **Fix:** run the same `commitAim` decision for the autopiloted slot on the server at the moment a bot body would commit (same inputs:
  the slot's planned task, the read, the slot's position), and resend the slot's task with `aim` (the existing task wire, reliable, only to
  that client). The client's `Autopilot.look` then points the camera along `aim` from the commit frame. Do not change any bot decision.
- **Rows:** pure: given a committed aim, `Autopilot.look` returns its yaw / pitch from the commit time on (30 / 60 / 144 fps, ±3 frames
  around the commit); a task without `aim` keeps today's facing (mutation: ignore `aim` → red). Studio (A): Bots6 + autopilot, ≥ 10 human
  spikes: pitch spread like the bots' (report both), blocked share within ±15 points of the bots'; lock ON / OFF read back.
- **When:** A, after R-165 step 4 and the R-154 freeze row. ≤ 45 min + one Studio session.
- **CLOSED 5:10 AM PST Dec 1 (scheduled run).** A 4942ced (its own CI run was cancelled by the next push; every later commit containing it is
  green). Harness only, no bot decision moved (own `autopilotRng`, hash unchanged). Checked: `Autopilot.commitAim` runs `BotDriver.commitAim`
  on a body-shaped view (same due rule, once per task via `task.aimCommit`, which the shallow `withAim` copy keeps → the resend doesn't
  re-commit); `lookAt` faces until `aimAt`, aims from it; `aimAt` is a plain number on the wire with a finite check (class J / I clean);
  mutating `switches.attack` inside its own `for … in` only assigns existing keys or nil (legal). Studio: 11 human spikes pitch mean −15.3 =
  bots −15.3, commit pitch = spike pitch 11 / 11, blocked 18 % vs 28 % (inside ±15). Nits (not raised): the resend bumps `autopilot_attack`
  twice per committed attack; the aimed copy stays in `switches.attack` until the next non-attack task (commitAim no-ops on it each step).
  The 200-local finding → Q-084 / **A-129 / T-138**.

### R-171 — minor (lane C; from C's R-169 note + spot-check BallRenderer; class C prediction / feedback, class D exit paths) — a late receive's prediction is keyed on τ, not on the request time: **every accepted late receive plays its thump twice**, and a **rejected** one leaves a ghost pass for 1 s — CLOSED (7:10 AM PST Dec 1)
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
- **CLOSED 7:10 AM PST Dec 1** (C 3b28de7; CI green on 3e22fac, which contains it; Studio A 19e79a9). Checked: `Predict(traj, clientTime =
  the request time, kind, startAt = τ)`; `pending.clientTime` / `ContactFeedback:Predicted` / `isOurAnswer` / `onRejected` all on the request
  time; the "older than our touch" test reads `p.startAt`; `PredictToss` (and R-168's `PredictFaultDrop`) set `startAt = clientTime`. Step 2:
  `lateReceivePredictAt` runs `lateReceiveHits(traj, releaseT, …)` first. Studio: **13 / 13 accepted late receives** play one thump, no
  "(another touch won)", correction 0.000 at lag 0 and 0.1 (was 0.36–0.42 on the ≤ 0.05 s rows); reject row (teleport one frame before the
  release, lag 0.1) cancels at **+0.251–0.269 s** = RTT + 1 frame, no 1 s ghost. A's observation (blend back onto an already-landed ball
  steps 9.1 studs in one frame) is harness-specific (no rally; in a match the landing ends the point) — not raised.

### R-173 — minor (lane A, after the owed testing rows — rule 7; spot-check BodyAnimator; classes D exit paths, L re-entrancy, standing rule 4) — a dive started on the first frame after the previous dive's recovery shows **no dive pose**: the whole 21-stud lunge is drawn in the ready stance — CLOSED (7:10 AM PST Dec 1)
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
- **CLOSED 7:10 AM PST Dec 1** (A d01ae54, Studio rows in the same commit; CI green on 3e22fac). Checked: `PoseMath.diveShotStale(holdName,
  shotAge, shotFor, stamp, minAge = Dive.Duration)` — entering the hold always builds; inside it a changed stamp restarts only once the shot is
  ≥ Duration old (a new dive can't start inside the lunge), a younger shot adopts the stamp (NetPose and NetDiveAt replicate separately);
  the stamp is adopted every frame. Local stamp = `diveStartClock` (GameClock.localNow), remote = `NetDiveAt` read from the Player (bots: the
  rig) — a plain number attribute (class J clean); the two clocks are never compared with each other. Rows at 30 / 60 / 144 × gaps 0–3,
  local + remote (None sample, stamp lag 0–2) + mutation (gap 0 red). Studio: 3 chained dives, `NetAnimDiveT` 1.148 → 0.000 / 1.134 → 0.000,
  0 frames past the shot end. Residual (not raised): a remote NetDiveAt arriving > 0.35 s after a fresh NetPose Dive would restart the shot
  mid-lunge — needs a 0.35 s skew between two attributes set in the same server frame. The 2-client look stays in the human's list.

### R-168 — minor (lane C; Studio batch part 3, R-122 row; class C prediction) — a foot-fault serve is predicted as a full serve, then snaps back 31 studs — **FIXED IN CODE 7:10 AM PST Dec 1 (B 3e22fac)**, ✅ Studio row PASSED (A c10a36f: lag 0.1 floater + jump serve inside → "Foot fault predicted", Reconcile Toss 0.000, no snap; legal floater 0.000) — CLOSED (7:24 AM PST Dec 1)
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
- **FIXED IN CODE 7:10 AM PST Dec 1** (B 3e22fac, CI green). Checked: pure `TouchMath.serveFootFault` (floater: root X behind the line;
  jump serve: `jumpServeFootFault` on the last grounded X, carried per frame by `carryGroundedX` in `stepBuffers`, reset in `DropAll`) and
  `servePrediction` (`BallSim.faultDrop(old, landTime, clientTime)` — the server's own call); only on our own toss, never on the practice
  ball; the touch is still sent. Server: `ServeService:Fault(…, at = t, requestTime)` drops from the **judged** time (class A — was receipt
  `now()`, 0.64–1.39 studs off) and echoes requestTime, so the hitter reconciles its own answer. Class K: the drop broadcast
  (`BallTrajectory`, FireAllClients inside `setState`) is fired **before** the `TouchRejected("foot_fault")` FireClient, both reliable
  RemoteEvents (one ordered channel), so the reconcile clears `pending` before the reject arrives and `onRejected` finds nothing to cancel.
  If the Studio row ever shows `Prediction cancelled (rejected foot_fault)` before the reconcile line, that ordering assumption is wrong →
  tell me (fix would be: `onRejected` ignores `foot_fault` while a fault drop is pending). **Owed (A):** the R-122 row at lag 0 and 0.1,
  floater from x −50 and a jump serve that takes off inside → `Foot fault` toast, `Reconcile Toss: correction` ≤ 0.5 stud, no cancel line.

### R-174 — minor (lane A, small UI; from A's T-122 owner-rows observation) — the scoreboard and the practice line draw on top of each other at the top centre — ✅ FIXED @ cc12529 (HUD.PracticeTop 72 below the banner, spectator hint to HUD.SpectatorTop 100; HUDMath.overlaps row at 3 viewports × 3 scales + mutation; Studio capture) — CLOSED (7:40 AM PST Dec 1)
- **Where:** `HUDController` `topLabel("Score", HUD.ScoreTop = 8, …)` (anchor (0.5, 0), y 8, 420 × 22) and PracticeController's label
  (`LABEL_ANCHOR (0.5, 0)`, `LABEL_POSITION UDim2.new(0.5, 0, 0, 8)` — also a layout magic number in the controller). With bots on, "Set 1
  Team 1 0 – 0 Team 2" and "Practice: Off vs 1 bot" share the same rectangle; both are unreadable (A's capture T122_Toast_After). The banner
  sits at ScoreTop + ScoreHeight + 4.
- **Fix:** `Config.HUD.PracticeTop` = ScoreTop + ScoreHeight + 4 + BannerHeight + 4 (below the banner line); PracticeController reads it
  (remove the local position constant). Nothing else moves.
- **Rows:** a layout row (pure, the three rects at 1080p / 720p / the 1556 × 682 Studio viewport with UIScale): Score, Banner and Practice
  never overlap. Studio (batch): one capture with bots on and a banner showing.

### R-172 — major (step 2: lane **B**, next — first free of B / C; from the T-129 review; classes F frame rate, G latency, I trust) — the root-report plausibility bound uses the dive's **average** speed, not its **peak**: at `Dive.Distance` 21 **every human dive drops 6 reports in a row and falls the player back to the server root** — OPEN (6:10 AM PST Dec 1); **step 1 FIXED @ 48789e4, step 2 FIXED IN CODE @ 221728b (7:40 AM, live: lunge trust point anchored on the accepted report at diveAt, window Duration + MaxRewind, plausibility still after it; forged / window / start rows)** — ✅ Studio stats row PASSED (A ef26fb0: 10 sprint dives at lag 0 / 0.1, 0 dropped / 0 untrusted / 0 implausible / 0 fallbacks each; was 9–22 untrusted + 1–3 fallbacks) — CLOSED (7:46 AM PST Dec 1) (0 untrusted / 0 implausible / 0 fallbacks per sprint dive at lag 0 and 0.1) = the T-129 republish gate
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
- **Step 1 FIXED @ 48789e4 (B, 7:10 AM PST Dec 1; CI green on 3e22fac).** Checked: `horizontalSpeed()` = max(Tune SprintSpeed, 2 · Tune
  Dive.Distance / Tune Dive.Duration) = 2 · 21 / 0.35 = 120 → × 1.25 = **150**; read through Tune at call time (`limits()` is per call);
  Tune → TuneList → Config, no require cycle. Rows: lunge replay 30 / 60 / 144 × 2 phases → 0 drops, mutation red, Tune row 42 → 300;
  `--same` IDENTICAL on bf8c1c09. **Studio after the fix (A 19e79a9): 0 `implausible` in 12 dives at lag 0 / 0.1** — the bound is right.
- **But the "deltas 0" bar is not met: every sprint dive still drops 9–22 reports and falls back 1–3 times, all `untrusted`** (A classified
  them with a replay probe whose counts matched the service). The trust check (`HistoryStamp.offer` → `nearestDistance(root, serverPositions)
  > RootTrustDistance` 14) compares the report with the server's own copy of a **client-owned** root, which trails the client by the
  replication delay; at 100+ studs/s that is 14.1–20.4 studs at lag 0 and 14.3–22.0 at lag 0.1, from the lunge's ~2nd–6th frame until it has
  nearly stopped. Not a lag-only effect.
- **Decision (step 2, as the R promised: a dive allowance like A-025's, not a bigger global trust distance).** Trust a report that sits on
  the **deterministic lunge path** of the player's server-accepted dive, the same way A-025 trusts a dive touch's claimed root:
  1. **Pure helper** (DiveMath, next to `predictedRoot`): `DiveMath.lungeTrustPoint(clientTime: number, diveAt: number?, diveDir: Vector3?,
     start: Vector3?) -> Vector3?` = `predictedRoot(start, diveDir, clientTime − diveAt)` when all three are non-nil and
     `0 ≤ clientTime − diveAt ≤ Tune Dive.Duration + Config.Net.MaxRewind`, else nil. (`lungeOffset` already clamps at the full distance
     after the lunge, so the tail of the window checks against the lunge's end point while the server copy catches up.)
  2. **`HistoryStamp.offer(…, flags, lungePoint: Vector3?)`**: the trust test passes when `nearestDistance(root, serverPositions) ≤ trust`
     **or** (`lungePoint` and `(root.Position − lungePoint).Magnitude ≤ trust`). Plausibility (the 150 bound) is unchanged and still runs
     after it. HistoryStamp gets a Vector3, not DiveMath (keeps it free of DiveMath's TouchMath dependency).
  3. **RootReportService.onReport:** `local diveAt, _, diveDir = PlayerStateService:GetDive(player)`; `start` = the player's **accepted
     report** at `diveAt` (`HistoryStamp.rootAt(state, diveAt, l)`, the client's own trusted pre-dive root — tighter than the server copy,
     which trails by ~0.25–0.35 s × sprint ≈ 7–10 studs), else the server's own sample at `diveAt` (TouchService's history, as A-025's
     `lungeRoot` does), else nil. Compute the point at `math.min(clientTime, now)` and pass it to `offer`. No new remote, no Config value
     (the window is Dive.Duration + Net.MaxRewind, the tolerance stays RootTrustDistance).
- **Classes:** **I** — the allowance only exists for a dive the **server accepted** (`GetDive` = PlayerStateService's own diveAt / validated
  diveDir, A-025), only along that dive's direction, for ≤ Duration + MaxRewind (0.6 s) per dive, and each dive costs stamina; a forged report
  15 studs sideways of the path stays untrusted. **K** — RootReport is an **UnreliableRemoteEvent**, the dive arrives on the reliable
  `ActionState`: a report whose dive state hasn't arrived yet gets no allowance; the first ~0.1 s of the lunge stays within 14 of the server
  copy anyway (A: first drop at +0.10–0.12 s at lag 0), and up to 5 drops in a row cost nothing (maxFails 6), so no buffering. **F** —
  the window is in seconds, not frames. **E** — clientTime is the report's own clamped time, GetDive's diveAt is GameClock time; no new clock.
- **Rows (HistoryStamp.spec / RootReport rows):** (1) helper table: elapsed −0.01 / 0 / 0.175 / Duration / Duration + MaxRewind / + 0.01, nil
  diveAt / dir / start → point or nil; (2) **A's scenario offline:** sprint 27 studs/s for 0.7 s then a 21-stud lunge (with the run's carry),
  reports at min(fps, 60) Hz at 30 / 60 / 144 fps, server copy = the same path delayed by 0.10 / 0.25 / 0.35 s, start from the accepted report
  → **0 untrusted, 0 implausible, 0 fallbacks**; **mutation** (no lunge point) → ≥ 6 untrusted + ≥ 1 fallback (red); (3) forged: a report
  15 studs perpendicular to the path at elapsed 0.2 → untrusted; a report on the path but 0.7 s after diveAt → judged by the normal rule;
  (4) start fallback: no accepted report at diveAt → the server sample is used. `--same` on bf8c1c09 IDENTICAL (bots send no reports).
- **Also (A's proposal, accepted, same commit):** `stats` keeps drop counts **by reason** (`dropReasons[reason] += 1` in onReport, incl.
  rate / malformed), so the Studio row answers "which reason" directly.
- **Studio (A, after it lands):** A's 19e79a9 setup, 5 sprint dives at lag 0 and 5 at 0.1 (placement teleports excluded): **0 untrusted /
  0 implausible / 0 fallbacks** per dive window. Then R-172 closes and T-129 is ACCEPTED (its other rows passed, 3f4cef4).

### R-177 — BLOCKER (lane A, red main): 5f03d10 (T-139 step 2 (b) + (c)) is not bit-identical — CI `checks` fails `PoseBench.spec:122` — ✅ FIXED @ 19c9924 (CI green; per-OS pins after A showed 414daa7 = 5f03d10 on Windows and on Linux/WSL — libm rounding, not a code change) + 2f6bef7 (same-process old-vs-new reference row) — CLOSED (12:10 PM PST Dec 1)
- **CI (run 46728331700, job checks):** `FAIL T-139 step 2: digests at 30 / 60 / 144 fps equal the pre-(b)/(c) pins` — `30 fps: expected 10887516.912081191,
  got 10887516.9224307`. 414daa7 (step (a)) was green on the same pins, so (b) / (c) changed a pose value by a float hair at 30 fps (likely the
  one-pass `PoseMath.add` summing in a different order, or the hold-blend memo returning a pose from a different frame's inputs).
- **Fix at the cause, don't re-pin:** find the joint / frame that differs (dump per-joint maxDiff vs the (a) tree at 30 fps), restore the exact
  operation order (or invalidate the memo on the input that changed), keep the pins. If it is a memo hit with different inputs, that is a real
  bug, not rounding. Then `lune run tools/check_all --full` (the local run must not lean on a cached PoseBench result).
- **Before T-143 slice 1** (claimed 438b65b): a red main is the blocker for the coder who caused it.
- **11:50 AM addendum — the pins may be platform-bound, not a code change:** the pins came from your Windows run of 414daa7; CI is Linux, and
  `math.sin` / `cos` / `atan2` (libm) can differ in the last bits between them, so a 30 fps digest can differ with identical code. Either way the
  fix is the same and platform-proof: **don't pin numbers — compare old vs new in the same process** (keep the pre-(b)/(c) functions as a test
  reference, like `tests/LegIKRef`, and assert the new chain writes the same CFrames as the reference chain, maxDiff 0, at 30 / 60 / 144). If that
  same-process row fails on Linux CI, it is a real code difference — find it. c4ab8cf (T-143 slice 1) went in on the red main; fix R-177 next.

### R-178 — BLOCKER (lane A, red main): 2f6bef7 (R-177 addendum) fails the STATUS heading lint — CI `checks` red — OPEN (12:15 PM PST Dec 1, scheduled review)
- **CI (2f6bef7, job checks):** `FAIL the repo's STATUS-<lane>.md files pass the lint` — `tests/CoordFiles.spec.luau:179: coord/coder/STATUS-A.md:
  heading doesn't end with (Coder A): ### R-177 addendum — FIXED (Coder A): the old-vs-new comparison now runs in the same process; the pins are gone`.
  Everything else passed (2313 / 1 failed; slow shards 1–3 green). The PoseBench row itself is green on Linux, so the code part of the addendum is fine.
- **Fix:** end the heading with `(Coder A)` and move the rest into the body, e.g. `### R-177 addendum — FIXED (Coder A)` + first body line
  "the old-vs-new comparison now runs in the same process; the pins are gone". Same class as R-160. Run `lune run tools/check_all` (it runs the
  CoordFiles spec when STATUS changes) before the push. Fold it into your next unit's commit only if that commit comes within minutes; otherwise
  a one-line fix commit is fine (a red main beats the no-bookkeeping-commit rule).
- **Close:** CI green on the fix.

### R-178 — BLOCKER (lane A, red main, 1-line): 2f6bef7's STATUS-A heading fails the CoordFiles lint — OPEN (12:17 PM PST Dec 1)
- **CI (2f6bef7, checks):** `CoordFiles.spec:179: coord/coder/STATUS-A.md: heading doesn't end with (Coder A): ### R-177 addendum — FIXED (Coder A): the
  old-vs-new comparison now runs in the same process; the pins are gone`. The heading must **end** with `(Coder A)`.
- **Fix:** move `(Coder A)` to the end of that heading, run `lune run tools/check_all` (CoordFiles is in the fast tier), push. Next unit, before A-134.
- **CLOSED (moved here 2:20 PM PST Dec 1):** fixed by A 0599d0f; CI green on the next code push dda0554 (12:31 PM). This second copy had stayed in REVIEWS.md.

### R-179 — major (lane A, tools only; T-145 step 2) — the watchdog's "start" path can never start Rojo: `"tools\rojo-ensure.ps1"` is a Luau string with a `\r` escape — **CLOSED 4:15 PM PST Dec 1** (A 79e278a, CI green; opened 2:20 PM PST Dec 1, scheduled review)
- **Where:** `tools/rojo_watchdog.luau`, the `action == "start"` branch: `process.exec("powershell", { …, "-File", "tools\rojo-ensure.ps1", … })`.
- **Problem:** in a Luau string literal `\r` is the carriage-return escape (Lua / Luau escapes `\a \b \f \n \r \t \v`), so the argument is
  `tools` + CR + `ojo-ensure.ps1`. PowerShell gets a path that doesn't exist, prints to **stderr** (which the script doesn't print), and the
  watchdog then polls 10 s and exits 1 with "still nothing on 34872". So the case T-145 step 2 exists for — nothing listens and no keepalive is
  alive (after a PC reboot or a crashed keepalive) — never recovers. Your Studio proof didn't reach it (a Rojo was already listening → `ok`).
  The source row `string.find(wd, "rojo-ensure.ps1", 1, true)` reads the file's text, so it passes on the broken literal.
- **Fix:** (1) `RojoHeal.ENSURE_SCRIPT = "tools/rojo-ensure.ps1"` (forward slashes; PowerShell's `-File` accepts them) and pass that constant;
  (2) print `res.stderr` and `res.code` when `not res.ok`; (3) the source row asserts the watchdog passes `RojoHeal.ENSURE_SCRIPT` and that
  `ENSURE_SCRIPT` has no control character (`not string.find(s, "%c")`) and exists (`fs.isFile`); mutation: put the backslash literal back →
  caught. (4) Look over `tools/*.luau` for any other `"…\r…"` / `"…\t…"` / `"…\n…"` path literal (grep `\\[rtnab]` inside quotes) — same bug class.
- **Proof (A, PC, ≤ 5 min, no Studio):** with Rojo and the keepalive stopped *by the human or already down* — **don't stop a working Rojo for
  this** — `lune run tools/rojo_watchdog` prints `start` then `ok`. If Rojo is up, the rows + mutation are enough; note "start path proved
  offline only".
- **Close:** rows + mutation in the commit; T-145 is ACCEPTED with it.
- **CLOSED (4:15 PM PST Dec 1):** A 79e278a — `RojoHeal.ENSURE_SCRIPT = "tools/rojo-ensure.ps1"` passed to `-File`; `res.code` / `res.stderr` printed on a failed start; source row (`-File`, constant, no `%c`, `fs.isFile`, stderr print) + pure `escapedPathLiterals` scanner (7 table rows checked by hand: `\\` stripped first, path shape = name char + `\[abfnrtv]` + name chars + `.` / `/` / `\`) over every `tools/*.luau` + in-spec and real-file mutation (2 rows fail). Start path proved offline only (Rojo was up; correct per the Proof line). CI green on 79e278a. Nit, not raised: the scanner doesn't look at decimal / `\x` / `\z` escapes (`"logs\1.txt"`); none exist in tools today. **T-145 ACCEPTED** with it.

### R-175 — minor (lane B, RootReportService / HistoryStamp; from A's R-172 Studio row ef26fb0) — every server placement (auto positions at each rally start, the side swap) costs the moved player 14–24 untrusted reports and 2 fallbacks — OPEN (7:46 AM PST Dec 1)
- **What:** `PracticeService:Place` moves the root on the server; the client keeps reporting the old spot until the move replicates, so its reports fail the trust check and the player falls back twice. Since T-132 slice 2 that is **every rally start**, so the stats / logs fill with expected failures and a real problem would hide in them. Gameplay impact is small (before the serve), but the server root is used for ~0.1–0.3 s.
- **Fix:** a server placement tells RootReportService (`:Placed(player, cframe, now)`): reset that player's history with the placed root as an accepted report at `now`, and drop reports stamped before the placement as `pre_placement` (not counted, no fallback). Rows: place → old-spot reports dropped uncounted, 0 fallbacks, next report at the new spot accepted; a forged report at the old spot after the placement + one RTT is still untrusted (+ mutation). A's Studio check: a rally start with auto positions = 0 fallbacks.
- **CLOSED (5:10 PM PST Dec 1):** fix B db8e435 (HistoryStamp.place / prePlacement, PlacementGrace 0.6); A's Studio row 2ab44e2: 25 server placements (rally-start auto positions, serve spots, the set-end swap) at lag 0 and 0.1 → **0 untrusted / 0 fallbacks**, stale reports counted as `pre_placement` (2 each at lag 0, 8–15 at lag 0.1). Follow-up for placements shorter than RootTrustDistance → **R-180**.

### R-176 — major (lane B, BotBrain / BotDriver; from T-139 benches A 033a973 + B 92a985e) — the new-ball replan on a Set costs the server one 57–65 ms frame (104 ms interpreted), ~2 MB per assign — ✅ CLOSED (6:17 PM PST Dec 1): A bc8c554 Studio on c53122f6, Set-replan window max 8.28 ms native (< 16) per A-143; the remaining server peak is the Stillpoint accept → R-182; **step 1 FIXED IN CODE @ 4449554 (11:57 AM): behaviour-neutral, worst Set-replan frame 39–43 → 14–16 ms native (94 → 32 interpreted), under the 16 ms target** — re-bench on the T-140 / T-141 default, then CLOSE (no step 2 unless it regresses)
- **Evidence:** both benches agree: every worst server frame is `BotDriver.replan → BotBrain.assign` for both teams in one frame at a new ball;
  Set-own 23 ms + Set-opp 10 ms, `BotBrain.targets` ~275 KB per call; aim commit 9–11 ms. In a live server that is a hitch at every set
  (bots / ball jump on every client); in Studio Play Solo it freezes the whole screen.
- **Fix, in order:** (1) **behaviour-neutral speed first** — memoize per (traj, bot) inside one `assign` (`pathMargin` / `cut` / `window`), stop
  re-allocating in `targets` and the Set planning; in-file timers to split the 23 ms first. `--same` IDENTICAL. Target: worst frame ≤ 16 ms on
  `tools/server_bench`. (2) Only if (1) can't reach it: spread the two teams' assigns over two frames (the team the ball is coming to first) —
  that moves the hash and needs the phase standard; ask before building it.
- **Rows:** bench before / after table in STATUS-B; `--same` IDENTICAL; a mutation that drops the memo key's traj version (stale cache) is caught.
- **When:** after T-140 / T-141's re-baseline (it moves the hash; do the bench on the new default).
- **12:15 PM scheduled review — step 1 (4449554) read in depth, no finding.** Checked the shortcuts that aren't plain refactors:
  `contactTau`'s early nil (bisection answer ≤ root + ta / 2³⁰ ≈ 5e-10 < the 1e-6 guard, rise monotone on [0, ta]); attackAt's `reachable`
  pre-check = contactTau's own two conditions; the moved `ready` / stamina `continue` = the old non-serve `okSpot and chargeFrom ≥ ready`
  branch (`BotLimits.reaction()` is a pure read, so extra calls don't shift an RNG); `anyOpenCell`'s skip bound is a true upper bound on
  pathMargin (last sample = the landing at the cell exactly; stand need ≥ min(stand, dive); horizontal travel ≤ |v0|·t under linear drag, no
  curve in `buildSpikeTo`'s Trajectory.new, so flight ≥ distance / speed; LAND_SLACK / FLIGHT_SHARE are extra slack) and `stopBelow` only
  returns early once the running min is already below; readScan's shared step cache keys on k with `t = now + reaction + k·READ_STEP`
  (no per-opponent term), and the skip path can't miss a break the old loop would take. Nit (not raised): if `assignTasks` throws,
  `scanMemo` keeps the old traj until the next assign — values stay correct (trajectories are immutable), only memory is held.
- **Step 2 = A-136:** `--!native` on the hot path, then A's Studio server row (Set-frame max native on / off + `debug.dumpcodesize()`).
  Close R-176 on ≤ 16 ms there; the two-frame spread only if it is still over.

### R-183 — major (lane A + TuneService; human, live use 6:40 PM PST Dec 1) — the Ball Physics editor's reset "stops working after a few times" when switching Spike / Set / Receive — ✅ FIXED @ 39e7639 (every TuneRequest answered: applied / clamped / refused + reason; client TuneSync queue re-sends rate refusals; Reset mode from the echo; look reset stops a bar drag; 11 rows + 3 mutations; Studio ×10 resets at lag 0 / 0.1 all land; CI green) — CLOSED (7:17 PM PST Dec 1)
- **Human:** "reset to default stops working for some reason after a few times, I was messing with the spike, set and receive". (Could be the
  T-146 look "Reset to default" or the physics "Reset mode"; reproduce both.)
- **Suspect (read in code, unproven):** `TuneService.allowRate` drops anything past 20 requests / s per player **silently**; drags flush every
  0.2 s (merged), and Reset mode sends ≤ 15 / s batches (`C.ResetBatch`) via `task.delay`. Mode switches + drags + resets in the same second can
  exceed 20, the server drops some, the client's view says "reset" while the server kept the old values, and later resets compute `isChanged`
  from a client state that no longer matches. The look reset may also be stuck on a stale handle / drag state.
- **Do:** reproduce in Studio (switch modes + drag + reset 10× fast, both resets; log every request sent vs the server's `[NET] Tune` lines).
  Fix at the cause: (1) the server answers every TuneRequest (applied / clamped / refused: rate | range | not owner) on the existing echo path,
  never silently; (2) the client keeps a pending queue that re-sends refused-for-rate requests after the window and shows "syncing…" until the
  echo matches; (3) Reset mode computes what to reset from the **server's** echoed values; (4) the look reset always sets the pitch from
  `DefaultPitch[mode]` regardless of drag state. Rows: 30 requests in 1 s → all applied within ≤ 2 s, none lost (+ mutation: no retry → lost
  value caught); reset after mode switches resets exactly the changed paths. Studio row: the human's sequence, 10 resets, each works.

### R-182 — minor (lane C, BotService's technique-delivery path only; from A's Studio rows dba6023 / bc8c554) — a bot Stillpoint accept costs the server one 9–25 ms frame (worst 24.74 ms on c53122f6) — OPEN (6:17 PM PST Dec 1); **FIXED IN CODE @ 30c267c (7:05 PM)** — open for A's Studio server PerfProbe row on accepts — ✅ Studio rows PASS (A 5800fba: accept frames 0 ms map, 11/11 at lag 0 / 0.1, worst map frame 9.79 ms) — CLOSED (10:18 PM PST Dec 2)
- **What:** the accept replaces the live ball in the same Heartbeat, so the new-ball replan (both teams' assign on the frozen ball) and the pick run in
  one frame; 7 of the top 10 server frames are accept frames. Under 33 ms (no client spike), but a live-server hitch on ~1 in 3 bot attacks.
- **Fix:** the ball is **frozen** during Stillpoint, so the replan has time: run the accept (freeze + pick) in its frame and the frozen-ball replan
  on the **next** Heartbeat (or spread the two teams' assigns over the next two frames) — nothing moves in between, so behaviour is unchanged.
  `--same` IDENTICAL (MatchSim steps the same order) or, if the order changes the sim, say so and measure. Row: accept frame and the next frame each
  < 12 ms on tools/server_bench; mutation (replan back in the accept frame). Studio: A's PerfProbe server row on accepts. No BotBrain edits.
- **When:** C, right after R-181.

### R-181 — minor (lane **B**, debug bridge only; from A 049b5df) — `BotDebug setscore` sent while a serve is pending swaps sides, replaces `rally` and never re-arms the serve: nothing serves until `BotDebug rally` — OPEN (5:10 PM PST Dec 1) — ✅ Studio rows PASS (A 5800fba: setscore refused mid-rally and with a pending serve, works in the point pause) — CLOSED (10:18 PM PST Dec 2)
- **Where:** `src/server/Services/BotService.luau`, `op == "setscore"`: on a side change it calls `applySides()` and
  `rally = Rules.newRally(Rules.other(rally.servingTeam))`, but `state.nextServeAt` is nil once `startRally` has run (the point pause is over), so
  the Heartbeat serve gate (`serveAt and g >= serveAt …`) never fires. A saw 120 s with no serve in set 2.
- **Fix:** refuse instead of half-applying: at the top of the branch, if a rally is live or a serve is pending (`state.nextServeAt == nil` while a
  match runs — the same test the point pause uses), return `false` with `"setscore: only in the point pause (between rallies)"` and print it; the
  harness already calls it in the pause. (Re-arming `nextServeAt` mid-serve would leave the bot server's held ball / toss in an unknown state —
  don't.) Row: a source / model row that setscore during a pending serve is refused and changes nothing (score, sides, rally); in the pause it
  works as today. Low priority — after B's other items.

### R-185 — **BLOCKER** (lane **B**, now; from CI on d81efdb) — main is red: the 4 new A-151 rows fail on the one-ball default — ✅ FIXED @ a192a8a (A pinned the 4 rows; CI green) and re-stated on the one ball @ de76b83 (B) — CLOSED (5:18 AM PST Dec 3)
- **CI `checks` job on d81efdb** (2531 passed, **4 failed**): `A-151: mid0.7 Medium / mid0.9 Quick … touches`, `A-151: mid0.3 / mid0.5
  Medium …`, `A-151: the trade-off: a decoy holds the middle blocker …`, `A-151: the threat's gates …`.
- **Cause:** d81efdb was built and checked on be2d6d5b. C's T-155 (3eaae2f, one ball, TimeScale 0.85) landed first, and the scripted
  scenes' timings no longer hold on the faster ball. This is the same as R-184 item 2.
- **Fix now (one small commit, before anything else):** pin the four A-151 rows on the old ball through `tests/OldBall` (C's T-155
  precedent: a reason per row, the swap restored on failure), so main is green. Then re-state them on the new ball inside R-184 items 2–3 /
  A-153's re-measure, and drop the pins.
- Lesson: run `check_all` on a fresh `git pull --rebase` right before pushing when another lane changed the ball.


### R-186 — minor (lane **B**, with the Q-110 unit; tests only; from B's c32752b) — ThreatRead now runs every scene at `Bot.ChargedPeak` 1, a non-default flag, so CI stops showing that the **default** game leaves the quick unblocked — **CLOSED (9:10 AM PST Dec 3, scheduled review): FIXED @ d46c5be (B, CI green)**
- **Where:** `tests/ThreatRead.spec.luau` `run()` (`local cp = chargedPeak or 1`) + the removed `OldBall` pin list.
- **Problem:** Config ships `Bot.ChargedPeak = 0` (Q-110 / A-155), but `run()` defaults to 1. The T-148 row "every early attack meets a block
  in the air at its contact" includes `quick`, and the new R-184 row proves that at flag 0 nobody goes up on `quick`. So that T-148 row
  **fails at the default** and CI now passes it only because of the override. The rows test the candidate, not the game. The same STATUS entry
  keeps the pins for BotLimits / EngineParity, which also "pass only at ChargedPeak 1". ThreatRead should be handled the same way.
- **Fix (exact):**
  1. `run()` uses the live default: `chargedPeak` nil → don't override `Bot.ChargedPeak` (Tune.get / Config value).
  2. Rows that hold only with the candidate pass `1` explicitly, and their names end in ` (Bot.ChargedPeak 1)`. Keep them; they are the
     narrowing's target.
  3. Each row that fails at the default (at least T-148 "every early attack…" because of `quick`) goes back on a pin with a reason. Use OldBall,
     or a one-line `R-184 owed: default flag` skip list that fails the spec's last row if a listed name is never registered (OldBall's
     rule). List it under "OldBall pins, still owed" in STATUS-B.
  4. Keep the flag-0 `quick` assertion (nobody up) as the default's documented gap until the flip.
  - No code change. Hash unchanged.
- **Closed (9:10 AM PST Dec 3):** verified in d46c5be. `run()` overrides `Bot.ChargedPeak` only when a value is passed; the two
  default rows run `without(EARLY / REACH, OWED_DEFAULT)` and each has a ` (Bot.ChargedPeak 1)` twin over every scene; `OWED_DEFAULT` = { quick }
  with its reason; the guard row fails if an owed scene names no row scene **or** passes both checks at the default (`upAtContact == nil or
  readGap > half + 0.5`, the negation of the two rows' asserts — right); the flag-0 `quick` gap kept as "R-184 owed: default flag". All four
  fix items done. CI green on d46c5be.

### R-180 — minor (lane **C** if C is back, else **B** after T-140 / T-141; HistoryStamp; from A's R-175 Studio row 2ab44e2) — a placement shorter than `RootTrustDistance` (14) still leaks `implausible` drops that count toward a fallback — **CLOSED (9:10 AM PST Dec 3, scheduled review): FIXED by A (STATUS-A "R-180 — FIXED"), Studio row passed**
- **Evidence (A, lag 0.1):** the set-end swap next to the net (5.8 studs, (−2.8, 0.1) → (2.9, 0)) and a 6.6-stud auto position each gave
  `pre_placement` +8 **and `implausible` +4**; every placement ≥ 10 studs gave 0. 4 counted fails of `RootReportMaxFails` 6 at 0.1 s one-way lag,
  so at ~0.15 s a short placement falls back.
- **Cause (`src/shared/HistoryStamp.luau`, `prePlacement`):** a report stamped after `placement.at` but sent before the client saw the move is only
  `pre_placement` if it is **more than** `trustDistance` from the placed root. For a short move the old spot is within 14 of the placed root, so
  `if (pos - placement.root).Magnitude <= limits.trustDistance then return false end` sends it to the normal checks: trust passes (the server
  history has the old spot), then `plausible` from the seeded placed-root report fails (5.8 studs in ~1/60 s) → `implausible`, counted.
- **Fix:** inside the grace, classify by **which spot the report is nearer**, not by the trust radius around the placed root. Replace that early
  `return false` with: let `dRoot = (pos − placement.root).Magnitude`, `dOld = min over oldSpots of (pos − spot).Magnitude`; return
  `dOld <= limits.trustDistance and dOld < dRoot`. (A placement onto the same spot has dOld = dRoot → not pre_placement → accepted as today; a
  client that has seen the move reports at the placed root → dRoot ≈ 0 → accepted, and its first accepted report closes the grace as now.)
  Keep the `clientTime < placement.at` early true and the grace-expiry false as they are.
- **Rows (HistoryStamp spec):** placements of **6** and **3** studs, stale old-spot reports stamped at `at + k/60` for k = 1…24 (lag 0.1–0.4 s) →
  all `pre_placement`, `fails` stays 0, 0 fallbacks; the first report at the placed root is accepted and clears `placement`; a report at the
  **midpoint + 0.5 toward the placed root** is not pre_placement; a same-spot placement (0 studs) → first report accepted; a forged old-spot
  report after the grace is still judged normally (untrusted / implausible). **Mutation:** restore the trust-radius early return → the 6-stud row
  goes red.
- **Studio (A, batch):** one short-placement case at lag 0.1 (the set-end swap near the net, or a `place` debug at 6 studs): `implausible` +0.
- **Noted, not raised (A's same row):** at lag 0.1 a lagged batch landing gives ~1 single `implausible` per 6 root jumps (36 in ~4 min), never 2 in
  a row, no fallback — same class as R-172's single `too_old` drops.
- **Closed (9:10 AM PST Dec 3, found still listed OPEN):** `HistoryStamp.prePlacement` now returns `dOld <= trustDistance and dOld < dRoot`
  inside the grace, with the `clientTime < at` early true and the grace-expiry false kept — exactly the fix above. A's rows cover 6 / 3 / 0 studs,
  the midpoint, the after-grace forged report and the mutation (old early return → 3 red). Studio at lag 0.1: 7 short placements, `implausible`
  +0, fallbacks 0. On main, CI green.

### R-184 — major (lane **B**, FIRST; bot files; from C's T-155 3eaae2f) — the one-ball default (2d036c6d) breaks two bot invariants and swings the phase standard hard (side-out +11, dig −7): re-baseline the bots on the new ball — ✅ FIXED: item 1 @ e334217 (C), items 2–3 @ c32752b / e0f0539 (B, ChargedPeak), OldBall pins dropped @ 937fad9 (B, CI green) — CLOSED (1:01 PM PST Dec 3)
- **What C found (real, not row bugs):**
  1. **RunAttack R-109 parity:** the defence's run / stand read ≠ the hitter's own choice in 22 / 4000 plan offsets (0 on the old ball).
     That invariant must hold on any ball.
  2. **ThreatRead:** a quick no longer meets a blocker in the air at its contact, and the A-147 mid0.3 Medium box is 16.1 off the read
     crossing again. TimeScale 0.85 makes sets fly 18 % faster, and the read / take-off timing was tuned at 0.7.
  3. SetByTempo: the outside pin at Medium is now capped and reachable (Set.MaxSpeed 63.5): re-check the tempo tables.
  4. Phase standard vs be2d6d5b: side-out **+11.2**, first-ball side-out +14.9, dig **−7.2**, kill +2.9, rally 8.64 → 8.00 touches.
     A faster ball favours attackers, and the defence's timings were fitted to the slower ball.
- **Do:**
  - Fix 1 and 2 on the new ball. Timings must come from the ball's actual flight (BallSim / TimeScale), never from 0.7 constants.
  - Re-check 3.
  - Retire the `tests/OldBall` pins one by one: each row passes on the new ball or is re-stated with a reason.
  - Phase standard vs 2d036c6d.
  - Then report how much of the dig −7 / side-out +11 comes back. What remains is the honest cost of a faster ball, and it goes to the
    human as a feel call (his slider).
- **Order for B:** R-184 → A-151 (the commit block; its timing work overlaps 2) → A-150 step 3.

### R-187 — minor (lane **B**; bot files; from A-153(b) @ 08f6717; gates any `Bot.TakeoffJumpRead` flip) — at flag 1 an airborne opponent who visibly can't reach the ball keeps the early flat-pass time, so `attackTakeoff` can pick it over the real hitter — ✅ FIXED @ 0636dd0 (A; flag 0 IDENTICAL, CI green) — CLOSED (1:22 PM PST Dec 3)
- **Where:** `src/shared/BotBrain.luau` `predictContact` (the new reach scan, ~5340–5372) and `attackTakeoff` (~5380–5396, "`if t and t < bestT`").
- **Problem:** at flag 1 a hitter whose seen jump meets the ball gets the *later* reach time (typically +0.1 s, your live table), while a
  jumper whose seen jump never meets it (apex outside the hit sphere: a decoy, a mistimed early jump, a back-row body under the path) falls
  through to the **flat pass**, which is the *early* time. `attackTakeoff` keeps the smallest `t`, so flag 1 makes the wrong body win the pick
  more often than flag 0 does. Every caller then reads the wrong hitter: `blockReread`, `takeoffRead` (block window + spike speed from
  `tc − takeoffAt`) and the defence plan (~5985). This is a plausible part of Q-116's dig −6.9 that the straight-spike finding doesn't explain.
- **Second gap, same scan:** `gap <= APEX_REACH` also accepts a ball far **below** the hand (gap ≪ 0: the hitter jumped over the path). That
  hand can't meet the ball either, but it is read as reached at the first in-column step.
- **Fix (flag 1 only; flag 0 `--same` IDENTICAL):**
  1. A reach is `−sphere ≤ gap ≤ APEX_REACH` on the way up, or the apex step with `gap ≤ sphere` (as now). A ball more than `sphere` under
     the hand is not a reach (keep scanning: the falling hand may still meet it before the apex rule ends the scan).
  2. `predictContact` returns a third value `reached: boolean` (true only when a reach time was found with `vy` given). Existing callers that
     take two values are unchanged.
  3. `attackTakeoff` at flag 1 ranks `reached` candidates before flat-only ones, then by `t`. A body with `vy` given and no reach stays a
     candidate only when nobody reaches (so a single mistimed human still gets read, as today).
- **Rows (TakeoffContact.spec):** (a) two airborne opponents: a decoy whose apex is 2 studs outside the sphere crosses the column 0.12 s before
  the real hitter, who reaches. Flag 1 → `attackTakeoff` = the real hitter. Flag 0 → the decoy, pinned as today's behaviour. (b) the ball 3
  studs under the hand at the first in-column step → `reached` false, the flat pass. (c) mutation `_rankReachedForTests = false` → row (a)
  picks the decoy. Plus one count in the Q-116 cause table: picks whose hitter differs flag 1 vs flag 0 (seeds 8500–8519).


### R-188 — CLOSED 4:32 PM PST Dec 3 (B da60c72, checks green) — was 🔴 BLOCKER (A-164 step 3 @ 92cb57d, Coder B) — CI red: `Bot.BlockWipeAware`'s FLAG tag is on the value line, not a tag line, so the new flag-ledger row fails
- **CI:** `checks` failed on 92cb57d: `FlagLedger.spec.luau:214` "the real Config: every switch tagged … expected , got Bot.BlockWipeAware
  (line 754)". C's ledger (72ab1fc, T-160 slice 2) landed 8 minutes before your push, so your local check_all ran without it.
- **Fix (B, now, before step 2):** move the tag to its own comment line above the value in the ledger format, with a state, e.g.
  `-- FLAG B made:A-164.3 decide:A-164.4 rule:A-164 state:BUILT`, then keep the value line's TUNE comment. Pull first, run
  `lune run tools/flags` and `check_all`, push. Test-free fix; hash unchanged.
- **Process note (all lanes):** `git pull --rebase` right before the final `check_all`, so a rule another lane just landed runs on your change.


### R-189 — CLOSED 7:35 PM PST Dec 3 (A a122474, checks green) — was minor (T-168.3 @ d065e8e, Coder A; input-timing / state-gap audit, class D) — every run start draws a "switch" smear, though no step switch happened
- **Status:** OPEN — **Coder A**, small; fold it in before or during the T-168.S1 Studio fit (flag 0, so nothing ships wrong meanwhile).
- **Where:** `src/shared/RunSmear.luau` `RunSmear.frame` (`if crossed or u * secPerStep < p.show then return "switch"`), fed by
  `BodyAnimator.stepCharacter` (`RunCycle.stepPhase` returns **0** when `wasRun` is false).
- **Problem:** on the first Run frame the phase is reset to 0, so u = 0 and `frame` returns "switch". It stays "switch" until the run has
  played `Show` s (2 frames at 60 fps, 5 at 144). So every run start shows the hip arcs + foot curls, also every Run → Jump → Run re-entry and
  every bot that starts / stops running. And the rig is still mostly in the previous pose then (`runAmp` blends 0 → 1), so the arcs (MinSpan 60)
  sit around near-straight legs. The spec is "1 frame at each step switch". A run start is not a switch: the clip's smears come at f7 / f15,
  never at the first frame. The test harness hides it: `play()` starts at phase 0 with `was = false`, so row 1 counts that entry smear as a
  step's switch.
- **Fix:**
  1. `RunSmear.frame` gets an `armed: boolean` argument. "switch" requires `crossed` or (`armed` and `u * secPerStep < p.show`). The streak
     is unchanged (the first step's end is a real switch).
  2. BodyAnimator keeps `st.smearArmed`: false when the Run hold is entered (`not wasRun`), true after the first `crossed` frame. Add it to
     `CHECKPOINT_FIELDS`.
  3. Rows (30 / 60 / 144 fps): run entry → "none" for every frame until the first crossing; the first crossing → "switch" for Show ± 1 frame;
     a Run → other → Run re-entry → "none" again until its first crossing. Row 1 counts switches from the first crossing on.
  4. Mutation: `armed` ignored → the entry row fails.
- **Checked and fine (no finding):**
  - **Beam handle convention** (fact-check). The Beam docs give no formula, but buildthomas on the DevForum says a symmetric arch takes equal
    and opposite CurveSize0 / CurveSize1 with both Axes the same way. That puts the 2nd control point at `A1.Pos − A1.Axis · CurveSize1`.
    `RunSmear` sets t1 = the arrival tangent with a positive c1, and the spec's `bezier` helper uses `p1 − t1·c1`. So they agree.
  - `CFrame.fromMatrix(p, t, right)`: t is in the look / up plane, so right ⟂ t, and Axis = X = t. Attachments under Terrain are in world space.
  - The 4/3·tan(span/4)·r handle is the standard fit. Its error grows with the span (a 120° hip arc is still well under 1 %; cosmetic).
  - The floor cap holds (the hip-arc radius is at most the hip's height above the lower foot centre). `rate` is clamped ≥ MinRate 0.5, so
    `secPerStep` is finite at speed 0.
  - **Exit paths:** stop running / jump / flag 1 → 0 go to "none", and PreRender disables what was shown. A freeze resets `smearKind`. A dead
    player's kept state is reset every frame. `dropState` destroys the view. NetAvatarReady rebuilds it.
  - **Classes:** E (no clock calls); F (windows in seconds; rows at 30 / 60 / 144 / 20 fps); J / I / K n/a (nothing networked).
  - Perf: all 4 `Instance.new` calls are in `new` (row 6). A smear frame allocates a few small tables per running character (fine at a
    33 ms window per 267 ms step). PerfProbe `BodyAnimator.smear` is owed in Studio.
- **Ledger note (no R):** check_all's "8 undecided" counts the anim flags waiting on T-168.S1 (`RunCycle`, `RunSmear`) and the
  Ape / QuickCommit tags that T-171.0 hasn't retagged yet. `RunSmear` was in T-168's spec before A-169, so it isn't a new experiment flag.
  The Studio session decides both anim flags.


### R-190 — CLOSED 10:01 PM PST Dec 3 (C 7ebefab + A's Studio row 503a2a5, A-174) — was minor (CharacterController spot-check, 7:07 PM PST Dec 3; bug class F, frame rate) — the player's dive lunge is longer than `Dive.Distance`, and longer the lower the frame rate
- **Status:** OPEN — **Coder C** (lane C: the player's own mechanics; client + DiveMath, no bot file), after T-171.1. Hash unchanged (bots and the
  sim move by `lungeOffset`, not by this path). One Studio row owed (lane A).
- **Where:** `src/client/Controllers/CharacterController.luau` `stepDive` (`lv.PlaneVelocity = lungeVelocity(root, DiveMath.lungeSpeed(elapsed), dt)`)
  and `tryDive` (`lungeVelocity(root, DiveMath.lungeSpeed(0), 1 / 60)`).
- **Problem:** the lunge sets the LinearVelocity to the **instantaneous** speed at the start of each frame, `lungeSpeed(e) = 2D/T·(1 − e/T)`, and
  that speed is held through the whole next frame of physics. The speed only falls, so this is a left Riemann sum of a falling line: it overshoots
  by about `v0·dt/2 = 60·dt` studs. Hand model (dive started on a Heartbeat, velocity held until the next one, D 21, T 0.35):
  **30 fps 23.0 studs, 60 fps 22.0, 144 fps 21.4, 240 fps 21.25.** A's own Studio numbers agree: STATUS-A "T-129 Studio rows" measured
  **21.86 / 21.82 / 21.89** at 60 fps (model 22.0) and **14.59 / 14.61** at Distance 14 (model 14.67). So a player dives ~0.9 stud farther than
  the bots and the planner assume at 60 fps, ~2 studs farther at 30 fps, and the reach depends on the machine (class F: same input, same
  result at 30 / 60 / 144). The server's trust point (`DiveMath.lungeTrustPoint`) uses the exact `lungeOffset`, so the trailing 2 studs sit
  inside RootTrustDistance 14 (no security issue, no fallbacks), but the player's real box reaches past the GDD distance.
- **Fix:**
  1. New pure `DiveMath.lungeStepSpeed(elapsed: number, dt: number): number` = `(lungeOffset(math.min(elapsed + dt, Duration)) −
     lungeOffset(elapsed)) / dt` for `0 <= elapsed < Duration` and `dt > 0`, else 0. It is the average speed over the frame to come, so the sum
     of `speed × dt` equals `lungeOffset` exactly at any constant frame rate. Comment it as the client's per-frame drive (not the derivative).
  2. `stepDive`: `lungeVelocity(root, DiveMath.lungeStepSpeed(elapsed, dt), dt)` (this Heartbeat's `dt` is the estimate of the next frame's
     length). `tryDive`: `lungeStepSpeed(0, 1 / 60)` (or the last Heartbeat dt if the controller keeps one). Keep `lungeSpeed` (HistoryStamp's
     peak bound uses `lungeSpeed(0)` = 120, which stays ≥ every `lungeStepSpeed`). Update the `NetWall.spec` source-scan row (line ~315 greps
     `lungeVelocity(root, DiveMath.lungeSpeed`).
  3. Rows (`Dive.spec`): integrate a dive frame by frame (velocity set at each step, held for `dt`, ended at `elapsed >= Duration`) at **30, 60
     and 144 fps**: total = **21.000 ± 0.01** each with `lungeStepSpeed`; and at Distance 14: 14.000 ± 0.01. Edge rows: `elapsed + dt` past
     Duration (last frame covers only the remainder), `dt = 0` → 0, `elapsed < 0` → 0. **Mutation:** the same integrator with `lungeSpeed(e)`
     gives **23.0 / 22.0 / 21.4** at 30 / 60 / 144 (≈ 22.95–23.05, 22.0, 21.41 to 0.05) and must fail the 21 ± 0.01 bar.
  4. Studio row (lane A, owed, the next batched session): the T-129 setup (root from (−28, 3, 0) facing +X, PostSimulation samples), 3 dives at
     60 fps and 3 at the 30 fps spin cap: lunge **21.0 ± 0.15** at both (before: 21.86 at 60). Re-run the T-129 net row at gap 3, 30 fps only
     (the cut's dt behaviour is unchanged, so the bounce should stay ≤ 0.137).
- **Not changed:** `Dive.Distance` / `Duration`, the pose timeline (time-driven), the server, the bots.


### R-191 — CLOSED 11:43 PM PST Dec 3 (A 7baf654 fit pass 2 + fc199aa live foot dip; flags are the human's call) — was minor (T-168.S1 @ a122474, Coder A; renumbered from a duplicate R-190 at 7:58 PM) — the run's silhouette doesn't match the clip yet: stride too narrow, back leg not trailing flat, torso too upright
- **Status:** OPEN — **Coder A**, in this Studio session, right after the T-162 / T-161 captures (claimed 5d38ecc). The flags stay 0.
- **What the capture shows** (`t168s1-1-clip-vs-ours.jpg`, the Architect's read of the side-by-side):
  - Timing, snaps and arm height are right.
  - The silhouette is not:
    1. **Front leg:** in the clip it reaches well forward of the hips (~35–40° in the image); ours stays nearly under the body.
    2. **Back leg:** in the clip it trails almost flat behind (~70–80°); ours is ~35–45°, so the stride reads half as wide.
    3. **Torso:** the clip leans ~40° and the head sits ahead of the hips; ours looks ~20–25°.
    4. **Back arm:** in the clip it is thrown back, about horizontal; in ours both arms read as forward blocks from this angle.
  - The "±10° of the doc" row checks joint values, but the doc's numbers are *image* angles from the clip's camera. Match the picture,
    not the table.
- **Do:**
  - Match the camera first. The clip's camera is lower and more frontal (we see the chest side). Then take a second fit pass until the
    silhouettes overlap frame by frame.
  - Fit order: Root lean → hip spread (front flexion + back extension, run-only limit −40° allowed; if the back leg still can't reach,
    add Root pitch or pelvis tilt rather than going past −40) → back arm extension.
  - Report each leg's and the torso's image angle, ours vs the clip, at f1 / f5 / f9 / f13.
- **Accept when:** a new side-by-side where a reader can't tell the silhouettes apart at a glance. Then the human decides the flags.

- **Live finding (A 503a2a5, add to this review):** in Play the run plays (half-step 0.253 s), but the foot centre dips −0.18 stud under the floor at the plant (Roblox's run: −0.06). Fix the drop so the planted sole sits on the floor live, not just in the offline FK row.


### R-192 — CLOSED 12:16 AM PST Dec 4 as intended (B 53788f6, A-178: the swap beats the charged block; PlannedHitter costs side-out −9.9) — was major (T-158 step 1 table @ 1bba2fd, lane B; attack assignment) — another bot than the set plan's hitter takes 46.7 % of set attacks and **78 % of middle sets**
- **Status:** OPEN — **Coder B**, after the A-171 (a) run, before the T-171 standby deletes.
- **Problem:** the set plan picks an option and its hitter at pass time, and the blockers charged and the attack value are computed for that
  hitter. In bot play the planned middle hitter mostly isn't the one who attacks. Either the hitter assignment re-runs after the set and
  hands the ball to whoever is closest, or the planned middle hitter is late / out of position and someone else takes it. Either way the
  set choice is valuing a hitter who doesn't hit.
- **Do:**
  1. Cause table on 8500–8519 for swapped middle sets: planned hitter's distance / time to the set contact vs the actual hitter's; which
     code path re-assigns (attackTask / calledPlan / approach claim); the planned hitter's state at the set (still in defence? covering?
     landing?).
  2. If the swap is a defect, fix it so the planned hitter attacks when it can reach, with a row (planned hitter attacks a reachable middle set)
     and a mutation. If it's intended (a better-placed hitter takes over), document the rule, and have the set plan use the likely hitter.
  3. Measure the swap rate before and after. If the fix moves the hash, run the phase standard vs 177f502c.
- **Why it matters:** T-158's value calibration and every set-choice decision rest on it (A-175).


### R-196 — minor (found by the Architect, 8:20 AM PST Dec 5; tools, lane C; class D exit paths) — the `.claude` PreToolUse hooks use cwd-relative paths, so a session whose shell `cd`s into a subfolder has **every** Bash call blocked
- **Status:** **CLOSED** (9:30 AM PST Dec 5 scheduled run; C 5d5558c + 7252961, CI green on 7252961). Both hook commands find the root as `${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel)}`, `cd` there, and fail open with a WARN. The rows run the real commands from a scratch-repo subfolder and from outside the repo; 5 of 5 hook mutants are killed by behaviour. Re-run here (Linux): `test_coord_lint.py` 28 of 28 OK, and this session's Bash calls pass the new hooks. Notes, no R: (1) `.gitignore` has no `__pycache__/` / `*.pyc`, which is how 5d5558c committed a .pyc; C adds both lines in its next tools commit. (2) In a `git worktree` session `$CLAUDE_PROJECT_DIR` names the main checkout, so the guard checks that tree, not the worktree; the coders don't use worktrees today.
- **What happened:** after `cd docs/skills/master-prompt` (and once after `cd docs/skills`), every following Bash call was refused: `PreToolUse:Bash hook error: [command hook 2]: sh: 0: cannot open tools/githooks/claude-coord-lint.sh: No such file`. `sh` exits 2, which Claude Code treats as a block, so the session can't even `cd` back. A test subagent was stuck the same way. The Architect got out with a temporary forwarding shim at the cwd-relative path (it ran the real guard), then deleted it. Hook 1 (`lune run tools/hook_commit_guard`) has the same relative path; it only passed here because lune is missing in that sandbox. A coder's session can hit this too.
- **Fix (C, `.claude/settings.json` + tools):**
  - Make both hook commands independent of the cwd: `sh "$CLAUDE_PROJECT_DIR/tools/githooks/claude-coord-lint.sh"` and the same for the commit guard, quoted for spaces. Check the variable Claude Code provides on the human's Windows / Git Bash setup and fall back if it's missing.
  - A missing script must **fail open** (exit 0 with a WARN), never exit 2, just as `run-coord-lint.sh` already does for a missing lint.
  - **Row:** a CoordFiles- or SkillSync-style spec that reads `.claude/settings.json` and asserts every hook command is anchored to the project dir; plus the hook run from a subfolder in a scratch repo: a non-commit command exits 0, a bad commit still blocks.

### R-195 — minor (found by the Architect: CI red on 450d06f; test infrastructure, lane C; class F) — check_all's affected set misses `CoordFiles.spec` when a STATUS file changes, so a STATUS lint failure only shows up in CI
- **Status:** **CLOSED** (3:15 AM PST Dec 5; C 9de6bbc, CI green). **My cause was wrong:** TestImpact already selects CoordFiles.spec for a STATUS edit. The real gap was that the STATUS entry is written *after* check_all and the commit guard skipped `*.md`. Now the commit guard lints every changed STATUS-<lane>.md and refuses the commit on a problem; 7 of 7 mutants killed. C's audit compared every spec's recorded reads with its static closure and found no read missing. Archived 9:30 AM PST Dec 5.
- **What happened:** C's 450d06f changed only `coord/coder/STATUS-C.md` plus tools / tests. check_all passed locally (affected 23 of 279), but CI's full suite failed `CoordFiles.spec:179` ("the repo's STATUS-<lane>.md files pass the lint": a heading not ending in `(Coder C)`). C fixed the heading in 774d2e4 within minutes, so main was red for about 10 minutes.
- **Cause (likely, confirm it):** `TestImpact`'s header says coord/** changes "select a spec that reads them (tests/CoordFiles)". But that row builds its path by interpolation (`` `coord/coder/STATUS-{lane}.md` ``), and the scanner reads only literal paths, so a STATUS edit selects nothing.
- **Fix (C, tests / tools only):** make a STATUS edit select `CoordFiles.spec`. Either name the three paths as plain literals in that row, or have `TestImpact.scan` treat an interpolated literal under `coord/` as a read of its folder. Pick one and say which in STATUS-C.
  - **Row:** a selection for a change to only `coord/coder/STATUS-B.md` includes `CoordFiles.spec`.
  - **Mutation:** the row fails if the interpolated form comes back.
  - Also grep the other specs for interpolated `fs.readFile` / `fs.isFile` paths and list any that the graph can't see.
- **Rule L0:** every coder commit touches a STATUS file, so this gap is hit every time; one CI-only failure is enough to close it.

### R-197 — minor (found by Coder A in e107943, the T-196 Studio session; tools, lane C; class F, test validity) — a matching `SyncStamp` doesn't prove every script synced: Rojo missed one file and a Studio row ran on stale code
- **Status:** **CLOSED** (10:10 AM PST Dec 5): part 1 C ffd65f3 + part 2 C e2c910e (duplicates, twin roots, every copy compared), CI green on e2c910e. Archive at the next scheduled run.
- **What happened:** Studio's `Shared.FxMath` was the T-194 copy (11,710 bytes, without `chargeScale` / `contactCharge`), while disk had 13,794 bytes. `SyncStamp`, `Config` and `SpikeFx` were current, so the T-145 stamp check passed. A's first Play threw `SpikeFx:238` (a nil call). A noticed, re-synced, compared every script (178, 0 differ) and redid the session. A Studio row that didn't exercise the stale file would have passed on stale code without anyone knowing.
- **Fix (C, tools / tests):** `tools/sync_stamp --deep`. It writes a manifest of every synced script (path → byte length + a cheap hash) at build time, and prints a Luau snippet for Studio's Command Bar / MCP `execute_luau` that compares each script's `Source` with the manifest and prints `SYNC OK n/n` or the list of mismatches. Pure manifest builder + rows: a changed file shows up as a mismatch; a mutation that skips one folder is killed.
- **Process (done here):** handbook 08 step 2 now requires the deep check at the start of every Studio session. A uses its own Source-length snippet until the tool lands.

> **Archived 12:15 PM PST Dec 5 (scheduled run): R-201, R-198, R-200 (all CLOSED 10:55 AM PST Dec 5, CI green). Moved verbatim.**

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

### R-200 — minor (spot-check BodyAnimator, class D exit paths: respawn; Coder A, small, rides with the next BodyAnimator commit) — the Jumping-hook `StateChanged` connection is never disconnected
- **Status:** **CLOSED** (10:55 AM PST Dec 5): A a58b0f6 disconnects the Jumping / Died hooks on respawn in BodyAnimator and HitboxEditorController. CI green. Archive at the next scheduled run.
- **Where:** `BodyAnimator.luau` ~2262–2289. `hookCharacter` connects `humanoid.StateChanged` on every `CharacterAdded` and never disconnects it.
- **Problem:** the behaviour is safe, because the handler returns when `player.Character ~= character`. But the project doesn't set `Workspace.PlayerCharacterDestroyBehavior`, so an old character that is only parented to nil rather than destroyed keeps its Humanoid and Model alive through this connection. That leaks one character per respawn. **Check the property's exact default on create.roblox.com when you fix this;** the fix is correct either way. `HitboxEditorController` ~938 / ~949 has the same pattern with `Humanoid.Died`. Fix it there too in the same commit.
- **Fix:** keep `local hookConn: RBXScriptConnection?` at module level. At the top of `hookCharacter`, disconnect any previous `hookConn` before `hookConn = humanoid.StateChanged:Connect(...)`. Also add `player.CharacterRemoving:Connect(function() if hookConn then hookConn:Disconnect(); hookConn = nil end end)`. No row is needed (it's a view connection). Mention it in STATUS.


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

<!-- archived by the 6:17 PM PST Dec 5 scheduled run (all CLOSED, nothing owed in REVIEWS; owed Studio rows are in the REVIEWS header / TASKS) -->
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
- **Status:** **CLOSED** (5:02 PM PST Dec 5): C 397d999, CI green. One pure floor `TouchMath.lateReceiveFloor(traj, t, historyOldest)` = max(t0, t − MaxRewind[, oldest + HitSweepTime]) for client and server; 0.06 s late now receives at one-way 0 / 0.1 / 0.2 / 0.25 s at the client's τ; the old floor refused 0.2 / 0.25 (mutation). One-way 0.3 s stays refused by the kept clamp on t (A-198). Measured hash a1ba1027. Owed (lane A, batched): the T-133 late-grace Studio row at lag 0.1 / 0.2. Archive at the next scheduled run.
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
- **Status:** **CLOSED** (5:20 PM PST Dec 5): C 327768d, CI green. The pick reads the Zone and the stamina cost at the rewound press `pressT` (not `gameT`, which is the arrival under `freezeShift`; C is right, the review's suggestion would have fixed nothing). Rows + 4 mutants; hash a1ba1027. Archive at the next scheduled run.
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
- **Status:** **CLOSED** (3:42 PM PST Dec 5): C d2f7f38, CI green. Toss grace = `max(0.3, rtt + 0.15)` via pure `PoseMath.tossRefuseGrace` (`GetNetworkPing` read as one-way, ×2: the safe side, since the doc page gives no units); `OwnBlockDedupe` 0.15 → 0.5. Rows at RTT 0.5 × 30 / 60 / 144, mutations red. Optional lag-0.3 serve look (lane A batch). Archive at the next scheduled run.
- **(a) Serve toss timeout:** BodyAnimator ~1417–1431 → `PoseMath.tossRefusedExit` (~2345–2356) cuts the toss pose back to ServeHold if `NetServeHold` is still true `Anim.ServeTossRefuseGrace = 0.3` s after the release (Config ~2727). At an RTT above about 0.4 s (floater: release 0.1 + 0.3; jump toss: 0.08 + 0.3), an **accepted** toss is cut: the arm snaps back while the player's ball is in the air, then the hold drops when the attribute clears. R-035 already sends an explicit `TossRefused`, so this timeout only has to cover a **lost** message.
- **(b) Own block dedupe:** BodyAnimator ~1712–1724 with `PoseMath.ownResolvedBlockPress` (~2021–2034). `Anim.OwnBlockDedupe = 0.15` s (Config 1591). When the server resolves our block itself (the R-061 race), its broadcast arrives one one-way latency after our local press. Past about 0.15 s (RTT above roughly 300 ms), BlockPress plays twice.
- **Fix:**
  - (a) `grace = math.max(Anim.ServeTossRefuseGrace, rtt + Anim.ServeTossRefuseMargin)`, with a new Config `ServeTossRefuseMargin = 0.15`. `rtt` comes from the client's existing ping estimate (`NetClock` / GameClock if there is one; otherwise `Players.LocalPlayer:GetNetworkPing()`). **Fact-check that API on create.roblox.com before using it.** This run couldn't fetch the page. Use it the way the docs define it, one-way or round trip, and name which in a comment. Put the max in `PoseMath.tossRefuseGrace(base, margin, rtt)`.
  - (b) Raise `OwnBlockDedupe` to 0.5 s. Two real block contacts by the same player within 0.5 s aren't possible, and `OwnSpikeDedupe` is already 1 s for the same reason.
  - **Rows:** `ServeTossRefuse.spec`: an accepted toss at RTT 0.5 s isn't cut; a lost message (no attribute change, no TossRefused) still exits within `grace + 1 frame`; the 0.3 s floor holds at RTT 0. A `BlockPress` row: the server echo arriving 0.3 s after our press doesn't restart the press. Update the rows that pin 0.3 / 0.15. Client only; the hash is unchanged.

### R-208 — minor ×2 (spot-check BallRenderer, class D exit paths + class K order; Coder C, the drawn ball; 6:17 PM PST Dec 5 scheduled run) — a landed ball kept as `before` is drawn resting at the NEXT path's landing point; a second freeze inside the first hold's tail reuses the first hold's state
- **Status:** **CLOSED (7:10 PM PST Dec 5 scheduled run, verified at e563d536)**: (1) `BallTimebase.startDelay` exactly as specified, `before` kept only when `wasDrawn ~= nil and inFlight`; with nothing drawn the delay now also drops to the lateness (the new path starts on time: correct, no row needed); (2) `FreezePredict.isNewFreeze` + the reset in `onFreezeChanged(true)`, held point kept; a late end path of freeze #1 can't count for #2 (`isEndPath(t0 #1, holdAt #2)` is false). Rows match the spec (tables, 30 / 60 / 144 render mirror + two-freeze sequence, both mutations fail); CI green; hash a1ba1027 measured. Was: OPEN, **Coder C** (BallRenderer's draw paths are C's networking / draw work: T-203 item 2, R-204). Client draw only: the real ball, the server and the sim are untouched, so the hash stays a1ba1027 (measure it: the 3:15 PM rule).
- **(1) Landed `before` → the dead ball uses the new track's landing.**
  - **Where:** `src/client/Controllers/BallRenderer.luau` ~570–572 (a non-predicted path that starts after the drawn clock keeps the old track as `track.before`), `drawAt` ~356–365 (draws `before` while `clock < track.traj.t0`), and the dead-ball branch ~894–904, which builds `DeadBall.new(track.plan.landPos, …)` from the **new** track (`deadFor ~= track` at ~819 already threw the old dead ball away).
  - **Trigger:** the drawn clock is behind real time (`drawDelay > 0`, left over from a remote / bot touch; it regrows toward `delayTarget` while the ball is far, ~831–844) and the old ball has **landed**, then a fresh launch arrives with no `requestTime` and no `hide()` in between. Seen: a practice launch (`PracticeService` ~176 `BallService:SetTrajectory` with no Clear) watched by another player who is not in practice (`practice` forces `drawDelay = 0` only for the drill's owner, ~832).
  - **What that player sees:** for up to `drawDelay` (≤ `RemoteDrawDelayMax`) the resting ball and its shadow jump to the new ball's **future landing spot**, then jump to the launcher. Cosmetic, short, between balls; but it is the drawn ball off every real position, which the 3:15 PM rule forbids.
  - **Fix:** keep `before` only while the old ball is still drawn in flight (a net-bounce broadcast arriving sooner than `drawDelay`, which is what the R-072 follow-up wanted). A ball that is resting has no continuity to keep, so start the new path on time instead:
    ```lua
    if wasDrawn and inFlight and drawClock(GameClock.now()) < track.traj.t0 then
        track.before = wasDrawn
    elseif not inFlight then
        drawDelay = BallTimebase.cap(GameClock.now() - track.traj.t0, drawDelay) -- the new path starts now: no future landing drawn
    end
    ```
    Put the choice in a pure helper, e.g. `BallTimebase.startDelay(delay, lateness, flying)` = `flying and delay or cap(lateness, delay)`.
  - **Rows:** `(delay, lateness, flying)`: (0.20, 0.08, false) → 0.08; (0.20, 0.08, true) → 0.20; (0.05, 0.08, false) → 0.05; (0.20, −0.01, false) → 0; (0.20, NaN, false) → 0. A render row if the harness can drive BallRenderer offline (else a pure row on the dead-ball source): a landed ball, `drawDelay` 0.2, a new launch 0.1 s later → the drawn position is never the new path's landing point before the new path's own flight. Mutation: `inFlight` dropped from the condition fails it.
- **(2) Second freeze inside the first hold's tail.**
  - **Where:** `startHold` ~647–653 resets the hold's fields only when `freezeHold == nil`; `onFreezeChanged(true)` ~727–731 calls it. A hold can outlive its unfreeze: `FreezePredict.awaitsEnd` waits up to `PredictionTimeout` (1 s) after the unfreeze for the end path, and `holdShown` keeps it while `drawClock < holdAt` when drawing behind.
  - **Trigger:** a second Stillpoint freeze (another player or a bot) starts in that window. `holdUnfrozeAt`, `holdEndSeen`, `holdCancels` and `holdSawFrozen` are freeze #1's. After unfreeze #2, `since = real − holdUnfrozeAt(#1)` is already past 1 s, so `awaitsEnd` is false and the hold releases **without waiting for #2's end path**: the slice-5 artefact (the ball drawn forward along the live path, then pulled back onto the drop / pick).
  - **Fix:** in `onFreezeChanged(true)`, when a hold exists and has already seen an unfreeze (`holdUnfrozeAt ~= nil`), it is a new freeze: reset `holdSawFrozen`, `holdEnded`, `holdEndSeen`, `holdUnfrozeAt`, `holdAt` and set `holdCancels = GameClock.cancelCount()`, keeping `freezeHold.pos` so nothing jumps. Decide it in a pure `FreezePredict.isNewFreeze(hasHold, unfrozeAt)`.
  - **Rows:** `isNewFreeze`: (false, nil) → false; (true, nil) → false (the same freeze: `Net.Freeze` arrived before the attribute); (true, 12.3) → true. A FreezePredict sequence row: freeze #1 → unfreeze → freeze #2 0.5 s later → unfreeze #2 → the hold waits for #2's end path (or its own 1 s timeout). Mutation: no reset fails it.
- **Checked clean (same spot-check, classes A / B / C / E / F / G / J / K / L):** every `GameClock.now()` is a receipt or per-frame read, or the action's own time (`startAt`, `traj.t0`, `startAt or clientTime`); `holdEnded` is only read before the freeze attribute shows (then `GameClock.isFrozen()` decides); Predict / PredictFaultDrop / PredictToss exit on the answer, a rejection matched by `clientTime`, or the 1 s timeout, and a rejection restores `authoritative` or hides; `os.clock` only for latency / the timeout / logs; no float32 times; two predictions back to back and two payloads in one frame converge. Not verified (no R): a malformed TouchRequest returns "ignored" with no TouchRejected (`TouchService` ~1485): the client's 1 s timeout covers it.

### R-209 — minor ×3 (found by the rig-shoulders research, 8:15 PM PST Dec 5; Coder A, small, before T-208's shoulder offsets) — shoulder / limb offsets are handled inconsistently, so a pose that moves the shoulder joint would solve and draw differently
- **Status:** OPEN. **Items 1 + 4 FIXED (A 2853351f, verified 2:10 AM PST Dec 6):** `shoulderPos(side, torso, rig, pose?)` walks the hand solve's own chain; every src caller passes the pose (solve origin, reachSpheres, lean, BodyAnimator's A-172 centre); row 12 (FK pivot, sphere aim, solved hand = FK) + m7 / m8; item 4's note is in STATUS-A (about one iteration; not queued: the human picked "leave" for avatars). **Items 2 + 3 owed by C** (claimed 8209a641). Was: **split (1:05 AM PST Dec 6 rebalance):** items **1 + 4 → Coder A** (ArmReach; before T-208 part C, which moved back to A); items **2 + 3 → Coder C inside T-214** (PoseMath.mirror / clampJoint, the file T-214 rewrites). Pure + rows, no Studio. (Was: Coder C, after T-214, before T-208 part C.)
- **Where (verify each before fixing; found by reading, not run):**
  1. `ArmReach.shoulderPos` ignores a pose's shoulder offset while the hand solve includes it (`ArmReach.luau` ~109–111 vs ~250).
  2. `PoseMath.mirror` does not flip a limb offset's X, so a mirrored Right key would move its shoulder the same way as the Left.
  3. `PoseMath.clampJoint` does not clamp offsets (no bound on how far a joint may be slid).
  4. Note, no fix asked yet: `ArmReach.T062` is one blocky-avatar dump used for every avatar's arms (`BodyAnimator.luau` ~1339), while legs are read per character. Say what it would take to read the arms per character.
- **Rows:** a pose with a shoulder offset: `shoulderPos` + the solved hand agree with FK (≤ 0.01); mirror of an offset key flips X; offsets clamp at a Config bound; mutants for each.
- **Hash:** client pose only; measured, unchanged.
- **Closing status:** **CLOSED (3:05 AM PST Dec 6 scheduled run): items 2 + 3 FIXED by C at 87a88b46** (items 1 + 4 by A at 2853351f, verified 2:10 AM). `PoseMath.mirror` flips a Left* / Right* offset's X (toCFrame line ~999 adds a limb offset as C0-space translation, no per-side sign, so the flip is right); `clampJoint` clamps a non-Root offset's length at `Anim.JointOffsetMax` 0.5 (Config + TuneList, read through `Tune.get` at use time; Root has no Limits entry, so it stays free); rows: mirror offset + FK on T062 (shoulder joint and hand reflected ≤ 0.01), clamp length / direction / Root / clampPose list / Tune override; 6 / 6 mutants killed; hash 5afd20dc measured; CI green on 87a88b46. R-213 (the comment) rides with C's T-213 part C claim (1c9c1d83).

### R-210 — minor (review of R-069 fix 2 part 1 @ 93e18b5, 12:15 AM PST Dec 6 scheduled run; classes K (order inside one frame) / L (two claimants for one ball); Coder B, before any `Bot.Reflex` flip and before mode 2's game rows) — in the game a bot that yields its ball to a human can take it straight back as a reflex press on the same frame
- **Where:** `src/server/Services/BotService.luau` `step()` runs `yieldToHuman()` then `reflex()` (line ~2711); `reflexAdapter.claimed` (line ~1872) and `BotDriver.reflexTeam` (`src/shared/BotDriver.luau`, the `claimed(team, b.pos, g)` call).
- **Problem:** `yieldToHuman` tests the human against the bot's **task goal** (the planned contact spot) and turns the bot's task into `base`. The reflex gate then sees no teammate claim, and `reflexFree` accepts that same bot (task `base`, no `pressAt`). `claimed` tests the human against the bot's **current position** `b.pos`, which is up to a run away from the contact spot. So a bot still more than `Bot.HumanClaimRadius` (6) from the human, whose standing box the ball crosses within 0.6 s, gets a reflex press on the ball the human just claimed with the stance: the steal A-047 forbids. The sim has no humans, so the 12-set sweep can't show it. Harmless at `Bot.Reflex` 0; it must be fixed before mode 2 (a dive is a bigger steal) is measured in the game or any mode is flipped.
- **Fix (exact):**
  1. `BotDriver.reflexTeam`: call `claimed(team, p, g)` with the **entry point** `p` (the ball where this bot would play it), not `b.pos`. In `BotService`'s hook keep the same test (human in bump stance within `HumanClaimRadius` of the point, `humanReadout`). Rename the parameter `at` in `ReflexAdapter` and say "the ball point this bot would play".
  2. A bot that yielded on this ball is not a reflex candidate for it: `yieldToHuman` stamps `b.yieldedBall = <the live trajectory>` (identity of the `GetLiveTrajectory()` table); `reflexFree` (via a new optional adapter hook `yielded(id, traj): boolean`, or the Body field read directly) refuses that body while the live trajectory is the same table. A new ball clears it implicitly.
  3. The same two rules apply to mode 2 (A-202).
- **Rows (`tests/Reflex.spec`):** (a) a fake `claimed` that records its arguments → it receives the entry point, not the body position (mutant: pass `b.pos` → fails); (b) a body marked yielded on the live ball → no reflex, the same body on a new ball → reflex (mutant: drop the check → fails); (c) the existing "claimed → not" row unchanged. Flag 0 hash 5afd20dc unchanged; flag 1 sweep stays 0 reflexes.
- **Status:** **CLOSED (3:05 AM PST Dec 6 scheduled run, verified at 10eb9df2, Coder B):** item 1: `BotDriver.reflexTeam` calls `claimed(team, p, g)` with `BotBrain.reflexEntry`'s point, `ReflexAdapter.claimed(team, at, g)` renamed + commented; item 2: `Body.yieldedBall` (BotDriver + BotService types), stamped in `yieldToHuman` with `BallService:GetLiveTrajectory()` (the same table `reflexAdapter.ball` returns: identity holds), refused in `reflexFree(b, traj)`; item 3 carried into A-202's runtime trigger (B's next claim 73a7258d says so). Rows (a) / (b) as specified + (c) unchanged; 2 / 2 mutants killed; sim path unchanged by construction (`claimed` nil, nothing yields); hash 5afd20dc; CI green on 10eb9df2. Note for the record (no R): a trajectory replaced without a touch (net cord) is a new table, so the yielded bot becomes a candidate again; the claim test at the entry point still covers a human who keeps the stance there.

### R-212 — minor (spot-check BodyAnimator, 2:10 AM PST Dec 6 scheduled run; classes C (prediction exits) / D (exit paths); Coder A, as T-202 part 2d's neighbour, before T-202 is accepted) — a pre-started Receive shot has no exit when the touch it was started for never comes
- **Where:** `src/client/Controllers/BodyAnimator.luau` ~1502–1510 (part 2c item 6: an armed own receive pre-starts `Receive` so its contact key lands on the predicted contact, `startOneShot(..., tcLive)` → `shot.pre`), ~722–727 (a shot with `pre` gets **no** `shot.stop`), ~1338–1346 (`keepReceive`: only the touch clears `pre`). `shot.pre` is read nowhere else.
- **Problem:** the pre-start is a prediction of our own touch. When that touch never comes (a teammate or the net cord changes the path first, the buffer expires, the player leaves BumpStance or moves so the box never meets the ball), nothing ends or re-times the shot: it plays its whole timeline with no stop, so the player swings at air with the contact key on a contact that never happened, which the ordinary path (shot started at the touch) never shows. That is a ghost of the R-035 class: a prediction with an accepted exit (`keepReceive`) and no rejected / timeout exit.
- **Fix (exact):**
  1. Pure helper `ReceiveContact.prestartState(preTc, now, p, armed: boolean, sameTraj: boolean): "keep" | "drop"`: `"drop"` when `now > preTc + p.PrestartKeep`, or `armed` is false (buffer expired / stance left / disarmed by a reject), or the live trajectory is no longer the one the prediction was made on; else `"keep"`.
  2. In the receive layer's step, for a shot with `pre`: on `"drop"` clear `pre` and end the shot the way a held stance shot ends (give it the ordinary `newStop` with `ground`, so it blends back into the current hold with the normal blend-out). Stamp the trajectory identity next to `pre` when it starts (`shot.preTraj = path.traj`).
  3. A touch that arrives after the drop starts a fresh shot (today's `keepReceive` false branch), unchanged.
- **Rows:** the helper at −3 … +3 frames around `preTc + PrestartKeep` at 30 / 60 / 144 (class F: the switch time differs by at most one frame); `armed` false → drop on that frame; a new trajectory → drop; the offline drive: a pre-started shot whose ball is re-hit by a teammate 0.2 s before `tcLive` → the shot ends and the step back into the hold stays ≤ 12° / frame. **Mutant:** no drop on timeout → the timeout row fails.
- **Hash:** client pose only, unchanged.
- **Status:** **CLOSED (4:15 AM PST Dec 6 scheduled run, verified at d82f97d7, Coder A):** pure `ReceiveContact.prestartState(preTc, now, p, armed, sameTraj)` drops past `preTc + PrestartKeep` (the bound `keepPrestart` accepts), disarmed, a replaced trajectory, nil / NaN; BodyAnimator stamps `shot.preTraj = path.traj` and calls `dropPrestart` before `sampleOneShot`, reading our arm once per frame (`ownArmedLeft`). Ordering checked: `ActionController.stepBuffersAndRedraw` (RenderStep) clears `armedReceive` and fires the synchronous `Signal` `PoseEvent` in the same call, so `keepReceive` clears `pre` before PreSimulation's `dropPrestart` sees the arm gone or the predicted outgoing path. **Deviation accepted:** the drop re-blends from the screen into the hold over `Anim.BlendIn` (R-139's refused-toss exit) instead of `newStop`, which would freeze the swing at its contact key; the R's step 2 was wrong there. Rows 47 (−3 … +3 frames at 30 / 60 / 144, ≤ 1 frame late, spread ≤ 1/30 s), 48 (10 Studio balls re-hit 0.02 s before tcLive: worst 2.0–3.0° / frame at 60), 49 (wiring source); 3 / 3 mutants. The R's "0.2 s before tcLive" case precedes the pre-start (key 0.05 s in): correctly nothing to drop. CI green on d82f97d7. **Owed (lane A, T-202's 2-client strip):** `NetAnimPrestartDropAt` stays unset on every receive whose touch came (no spurious drop from a same-ball trajectory swap).

### R-211 — minor (review of T-208 part C item 1 @ 55935796, 2:10 AM PST Dec 6 scheduled run; geometry assumption; Coder A, before item 2's tilt is wired) — the rigid platform's shared pitch step is rigid only while both shoulder pivots sit on one torso-X line
- **Where:** `src/shared/ArmReach.luau` `solveRigidPlatform` (~682–727): `pivot = shoulderPos("Right", …, pose)`, `axis = torsoCF.RightVector`, both arms get `pitch + step`.
- **Problem:** each arm turns by the same rotation R about its **own** shoulder pivot. The hand spacing changes by (I − R)·(pL − pR): zero while pL − pR lies along torso X (the rest rig, the N2 offsets: forward / up symmetric, "in" along X), but not for the T-208 addendum's "asymmetric shoulder-line tilt by offsets" (N3) or any offset that moves one shoulder up / forward more than the other. The spacing then drifts by 2·sin(step/2)·|Δ⊥| (Δ⊥ = the pivots' difference across X): Δ⊥ 0.2 → 0.14 stud at a 40° step, 0.27 at 85°, and the platform point the circle uses (one pivot) is off by the same order. Row 13 never sees it (all four poses keep the pivots on one X line).
- **Fix (exact):**
  1. T-208 item 2's tilt (ball-side shoulder up) goes through the **trunk** (Waist roll / the torso frame), which moves both pivots together and keeps them on the torso-X line. That is also the real movement (the trunk tilts; the shoulder girdle does not slide apart). Shoulder offsets the solve sees stay mirror-symmetric in Y and Z (N2's protraction / shrug are).
  2. Guard: in `solveRigidPlatform`, `skew = |(pL − pR) − axis·((pL − pR)·axis)|`; return it as a 4th value; the T-208 wiring warns once per character when `skew > 0.01`, behind BodyAnimator's existing `isStudio` gate, and the row checks it.
- **Rows (`tests/ArmReach.spec` row 13b):** a pose with shoulder offsets Y +0.1 / −0.1 → `skew` ≈ 0.2 reported and the spacing drift matches 2·sin(step/2)·skew (≤ 1e-3), documenting the limit; every T-208 pose / layer frame in the receive grid has `skew ≤ 0.01`. **Mutant:** pivot taken as the midpoint without the guard → row 13b's report row fails.
- **Hash:** client pose only, unchanged.
- **Status:** **CLOSED (4:15 AM PST Dec 6 scheduled run, verified at 6cbba704, Coder A):** `ArmReach.pivotSkew` (|(pL − pR) across torso X| from the R-209 pivots) + `ArmReach.SkewWarn` 0.01; `solveRigidPlatform` returns it as a **5th** value (the 4th went to item 3's solved pose: fine). Row 13b: Y / Z asymmetric offsets skew 0.2000, hand-difference drift = 2·sin(d/2)·skew to 7.9e-7, worst 0.358 at 127°; symmetric / Waist-roll poses 0.0000; row 24: every layered grid frame ≤ SkewWarn; m13 / m14 killed. Fix item 1 (the tilt through the Waist roll) and the Studio warn-once are wiring rules that ride **T-208 part A** (no caller of the rigid solve exists yet). CI green on 6cbba704.

### R-214 — minor (spot-check ServeService, 4:15 AM PST Dec 6 scheduled run; class D (exit paths: the actor leaves) / C (a refusal with no one to receive it); Coder C, networking / server rules) — the toss's ground re-check re-enters `onToss` for an actor that left during the wait
- **Where:** `src/server/Services/ServeService.luau` `onToss` ~254–262 (`groundWaiting[player] = true; RunService.Heartbeat:Once(function() groundWaiting[player] = nil; onToss(player, payload, started) end)`), and `Start`'s `PlayerRemoving` / `Actors.BotRemoving` handlers (~351–360), which clear the hold (`ServeHold.remove`) but not `groundWaiting`.
- **Problem:** a player who leaves (or a bot removed by a mode change) between the failed ground check and the next Heartbeat still gets its re-check: `onToss` runs for a departed actor, finds no hold and calls `refuse("toss_not_holding")` → `TouchRejected:FireClient` on a Player no longer in the game. The waiting state has no exit on "the actor leaves"; the outcome depends on the engine's handling of a stale Player (I could not fetch the RemoteEvent page this run to confirm whether it errors or no-ops, so don't rely on either). Not a leak (the callback clears the flag), not a gameplay bug; it is the one exit path in the serve hold / toss state machine that isn't explicit.
- **Fix (exact):**
  1. Move the pending re-check flag into `ServeHold` (pure, has a spec): `ServeHold.wait(state, actor)`, `ServeHold.resume(state, actor): boolean` (true once if a wait is pending, and clears it), and `ServeHold.remove` (the actor left) also clears it. `clearAll` (mode change) does **not**: the player is still here, so the re-check runs and refuses `toss_not_holding`, which is the answer his predicted toss needs (class C).
  2. `onToss`: `ServeHold.wait(state, player)` instead of `groundWaiting[player] = true`; the Heartbeat callback does `if not ServeHold.resume(state, player) then return end` before re-entering. The `waitStart == nil and <waiting>` guard reads the same flag.
- **Rows (`tests/ServeHold.spec` or the existing ServeHold rows):** wait → resume true once, then false; wait → remove → resume false (**mutant:** `remove` leaves the flag → fails); wait → clearAll → resume true (the re-check then refuses `toss_not_holding`); a second toss while waiting is refused (`toss_waiting`) through the same flag. Server-only, bots toss through the same path: `default_hash` measured (expected unchanged; MatchSim does not run ServeService).
- **Status:** **CLOSED (5:05 AM PST Dec 6 scheduled run, verified at 85f3b4e7, Coder C; CI green):** the pending re-check is `ServeHold.State.waiting` (`wait` / `isWaiting` / `resume`, true once and cleared); `remove` clears it, `clearAll` / `give` / `take` keep it; `onToss` waits through `ServeHold.wait`, the Heartbeat callback returns unless `ServeHold.resume(state, player)`, the `toss_waiting` guard reads `isWaiting`; the module-level `groundWaiting` table is gone. 5 ServeHold rows (incl. the review's `remove` mutant) + the ServeTossPredict source row (3 silent returns, the R-214 guard text required); 7 / 7 mutants; hash 5afd20dc unchanged. The leave handlers already call `ServeHold.remove` (checked), so `FireClient` on a departed Player no longer happens and the unverified engine behaviour no longer matters.

### R-213 — minor (review of T-214 @ dd55f6f9, 2:10 AM PST Dec 6 scheduled run; documentation; Coder C, in the R-209 items 2 + 3 commit) — `PoseMath.Limits`' comment names ArmReach's solver as a reader of the style range; it reads `ClinicalLimits`
- **Status (3:05 AM PST Dec 6):** OPEN; not in 87a88b46 (R-209 2 + 3); C moved it into its T-213 part C claim (1c9c1d83). Fine.
- **Where:** `src/shared/PoseMath.luau` ~138: "The active clamp (every reader: clampJoint, fromCFrame's branch pick, lookAt's Neck, ArmReach's solver bounds)". `ArmReach.range` (~158) reads `PoseMath.ClinicalLimits` since the same commit (your deviation, accepted).
- **Fix:** drop "ArmReach's solver bounds" from that list and add "ArmReach's solver stays on ClinicalLimits until T-208 (see ArmReach.range)". No row.
- **Status:** **CLOSED (5:05 AM PST Dec 6 scheduled run, verified at 7688cc1b, Coder C, in T-213 part C):** the comment lists clampJoint, fromCFrame's branch pick and lookAt's Neck, and says ArmReach's solver stays on ClinicalLimits until T-208 (see ArmReach.range).

### R-215 — minor (review of T-213 part C @ 7688cc1b, 5:05 AM PST Dec 6 scheduled run; class "drawn ball inside the body" (the cap case) + the task's item 5 not built; Coder C, pure, before T-213 part A wires the behind / side cases) — the overhead FK grid skips the balls behind the root that `BackBehind` exists for (where `ClearMax` can bind and draw the ball inside `HeadClear`), and the side reach has no trunk tilt
- **Status:** **CLOSED 8:07 AM PST Dec 6** (C c859667; CI green): `backShift` / `bodyShift` return `rest` as a second value (module header names the footwork hand-off); `sideTilt` with `TiltMax` 20 / `TiltFrom` 1.0 / `TiltFull` 1.5 in Config + TuneList (sign measured on T062: + Waist roll moves the head to −X, so a +x ball gets a negative roll); row 4 capped case clears with s + rest; FK cells f −0.5 / −1.0 and x ±1.5 / 2.0 / 2.5 clear the head with guards and balance, reached ≤ 0.083 to x 2.0; 4 / 4 mutants; hash 5afd20dc unchanged. The h 2.58 behind cells (miss 0.36) → Q-159 → **A-210** (the drawn rise). Was: OPEN, **Coder C**, pure, before T-213 part A wires the behind / side cases.
- **Where:** `src/shared/HighReceive.luau` `backShift` (the last line `return math.min(s, p.ClearMax)`), `bodyShift`; `tests/HighReceive.spec.luau` row 5 (`for _, f in { 0, 0.5, 1.0, 1.5 }`, x −1 … 1) and row 4's last case ("inside the head: capped at ClearMax": ball 0.5 behind the head centre, s = 1.5, so the drawn ball centre ends **1.0** from the head centre).
- **Problem:**
  1. **Behind the root.** `backShift` has a whole branch for f < 0 (`BackBehind` 1.4 at f −1) and the report's own table (`overhead-high/report.md` (c)) has the f −0.5 (h +2.29, step 1.0) and f −1.0 (h +2.58, step 1.4) entries, both reached with the hands apart. None of those cells is in the FK grid. With your `HeadClear` 1.85 (not the report's 1.55) the clearance step there is larger than the report's, and wherever it passes `ClearMax` 1.5 the cap returns a shift that leaves the ball **inside** `HeadClear`, silently. Ball radius 0.94 (`Ball.Diameter` 1.875) + the head's half-size ≈ 0.57–0.6 (RigFK `Head`) ≈ 1.5: row 4's capped case (1.0 from the head centre) draws the ball about 0.5 into the head. The task's item 4 is "never drawn inside the head".
  2. **To the side.** The task's item 5 (from `OVERHEAD_HIGH.md` "To the side: trunk tilt + hips to 2.5 studs; T-208's shuffle beyond") and the report's (c) numbers: no lean x ≤ 1.0; **trunk tilt 20° toward the ball** x ≤ 1.5; tilt 20° + hips 0.75 x ≤ 2.0–2.5. You built the hips (`SideMax` 0.75, good) but no tilt, and the grid stops at |x| 1.0, so the x 1.0–2.5 band (the one the human's "Body goes to ball" pick cares about) is untested.
- **Fix (exact):**
  1. `backShift` returns **two** values: `s` (capped at `ClearMax`, as now) and `rest = max(0, sNeeded − ClearMax)`, where `sNeeded` is today's uncapped `s`. `bodyShift` returns `rest` as a second value too. Part A hands `rest` to T-208's footwork (`ReceiveContact.footwork` travel, added to the travel it already computes); say so in the module header. No new Config key.
  2. New `HighReceive.sideTilt(x, p)`: Waist roll toward the ball, `0` while |x| ≤ `TiltFrom`, then linear to `TiltMax` 20° at |x| = `TiltFull`; new Config keys `Anim.HighReceive.TiltMax` 20, `TiltFrom` 1.0, `TiltFull` 1.5 (report (c)), in TuneList "Animation", read through `Tune.get`. `bodyShift` stays a position; the tilt is a separate value the wiring puts on the Waist (the R-211 rule: tilt through the trunk, both shoulder pivots move together). The FK row applies it on the key before the hand solve.
- **Rows (`tests/HighReceive.spec.luau`):**
  - row 4: replace the "capped at ClearMax" case: the same ball gives `s` = 1.5 and `rest` = sNeeded − 1.5 > 0, and `(ball − (head + (0, 0, s + rest))).Magnitude ≥ HeadClear − 1e-6`.
  - row 5 (FK): add **f −0.5 and −1.0** (pass heights 1.8 / 2.29 / 2.58, the report's) and **x ±1.5, ±2.0, ±2.5** at f 1.0 (pass h 1.43, dig h 1.0). Each cell: with `s + rest` applied (rest as a whole-body move, the footwork stand-in), the ball ≥ `HeadClear` − 0.01 from the head centre; hands ≤ 0.15 from their targets for x ≤ 2.0 (report: reached); at x 2.5 print the miss (report: 2.0–2.5 is the edge) and require only the guards; elbows 15–130 where the hands reach; `PoseGuard.check` clean; feet down with the CoM inside the soles (≥ −0.05). Put the per-cell `s`, `rest`, tilt and miss in STATUS.
  - **Mutants:** `rest` always 0 (row 4 + the f −1 cells fail); tilt off (the x 1.5 / 2.0 cells miss > 0.15); `TiltFrom` 0 (the x ≤ 1.0 cells change: a row that the centre column carries no tilt).
- **Hash:** client pose only, `default_hash` measured (expected 5afd20dc unchanged).

### R-220 — minor (review of T-208 part A step 2 / A-212 @ bf79cdca, 12:09 PM PST Dec 6 scheduled run; class F (frame rate) + the plan's input pose; Coder A, before the re-shoot with Rigid on) — the step-close widens row 62's 144 fps spread on the far shuffle balls, and the plan reads the live (possibly mid-blend) pose's stance
- **Status:** **CLOSED 1:48 PM PST Dec 6** (A 41ab578; CI green): the 144 fps spread was the body layer's hip shift rate-limited from last frame's given-way shift; `BodyInfo` / `BodyPrev.want` (the shift after the rate limit, before the give-way) is what the next frame limits from; row 62 now asserts |g(144) − g(60)|, |g(30) − g(60)| ≤ 0.10 on 13 balls × 3 pipelines (worst 0.0023, was 0.29); problem 2: pure `latchStance` + `feetBase` (a plan latched mid-blend no longer pins the feet at the blend's narrow spots; row 65); m71–m73 killed; hash unchanged.
- **File:line:** `tests/ReceiveContact.spec.luau` row 62 (≈ 5374–5485); `src/shared/ReceiveContact.luau` `stanceOf` / `footwork` (≈ 1180–1290); `src/client/Controllers/BodyAnimator.luau` ≈ 1569–1573 (the `stanceOf(pose, …)` argument) and ≈ 1588 / 1683 (`rcFeet` latch, `feet.base`).
- **Problem 1 (class F).** CI's row 62 printout on bf79cdca (job of run 47694612385), gap without → with the footwork:

  | ball | 30 fps | 60 fps | 144 fps | 144 − 60 (with) | 144 − 60 (without) |
  |---|---|---|---|---|---|
  | wide-right-waist 3.8 | 1.20 → 0.37 | 1.20 → 0.37 | 1.20 → 0.37 | 0.00 | 0.00 |
  | wide-right-4.5 | 1.87 → 0.33 | 1.87 → 0.33 | 1.82 → **0.42** | +0.09 | −0.05 |
  | wide-left-5.0 | 2.47 → 0.38 | 2.46 → 0.35 | 2.33 → **0.42** | +0.07 | −0.13 |
  | wide-right-5.5 | 2.96 → 0.60 | 2.97 → 0.59 | 2.99 → **0.88** | **+0.29** | +0.02 |

  The plan itself can't differ by rate here: every shuffle latches with lead ≥ ShuffleTime 0.6, so stepTime = min(0.15, (lead − 0.1) / 5) ≥ 0.1 and 0.75 · 1.5 / 0.1 = 11.25 ≤ HipSpeed 12 → always 2 pairs. So the extra 0.29 comes from downstream (`rigidReceive`'s per-frame `HipSpeed · dt`, `limitPair` / `stepLimit`, the lean) or from the readout's sampling (the frame nearest tc is ≤ 3.5 ms off at 144 but ≤ 8.3 ms at 60; a body still moving near tc reads differently). Non-shuffle balls already spread a little (left-high 0.57 / 0.64, right-high 0.57 / 0.69 at 60 / 144): same question, smaller.
- **Problem 2 (plan input).** `stanceOf` reads `pose` on the frame the plan latches, and `feet.base` is latched from the pose of the first drawn frame. If the Receive hold is still blending in (from Idle, or out of Run / a landing), that pose's ankle gap is not the Stance's: a narrower one plans 3 pairs / 7 steps (row 63's tight stance; 0.071 s steps at lead 0.6, the "frantic" look you rejected), and the base then pins the feet at a mid-blend stance for the whole shuffle while the key wants the Stance. No row latches a plan mid-blend.
- **Exact fix:**
  1. **Find the cause (readout, row 62):** per fps and shuffle ball print the plan (pairs, stepTime, travel, lead at latch), and the gap at the two frames bracketing tc plus the gap linearly interpolated **at tc**, for both g0 and g1. If the interpolated gaps agree across rates within 0.05, the spread is sampling: switch row 62's measure to the interpolated-at-tc gap (both arms) and keep going. If they don't, find the per-frame limit that binds differently (likely `HipSpeed · dt` on the rigid hips, or `stepLimit`'s per-frame cap) and make it time-consistent (the limit applied as a rate over the frame's `dt`, accumulated, so 144 × (1/144) reaches the same place as 60 × (1/60) by tc).
  2. **Assert:** for every shuffle ball, |g1(144) − g1(60)| ≤ 0.10 and |g1(30) − g1(60)| ≤ 0.10 (row 62, asserted, not readout). Non-shuffle balls: the same bound if the fix covers them; else print and say why in STATUS.
  3. **Mid-blend latch:** new row 65 (row 64 is your item 2 tilt row, claimed 12:10): latch the plan on a frame where the Receive key is blended in at weight 0.3 and 0.6 from Idle (and from Run's exit if that path exists), d 3.5 / 5.5, lead 0.6 / 1.2, at 30 / 60 / 144. Assert row 61b's invariants (no skate ≤ 0.05, flat from hip ≤ StepFlat + 0.01, gap ≥ narrow, sink ≤ 0.06, travel ± 0.05) on every frame **after** the key reaches full weight, and pairs = NominalStance's pairs (2 for Travel 3.0). If it fails, plan from the Receive key's own stance (`stanceOf` of the hold's target pose, which at R15 is `NominalStance`) and let the base follow the key's ankles until the first step lifts (latch `feet.base` at the first step's t0, not the plan's first frame).
  4. **Mutants:** latch `stanceOf` from a 0.3-blend pose without the fix → row 65 fails; the per-frame limit reverted (if 1 finds one) → row 62's new bound fails.
- **Accepted in this review (no change owed):** the hips' 0.055 sink on the widest frames (A's flagged judgment call). Real technique keeps the hips low through a wide step-shuffle, and 2 pairs at 0.1 s beat 3 pairs at 0.071 s; row 61b's 0.06 bound stays. My A-212 item 3 arithmetic was wrong: 5 back steps at the HipSpeed floor take 0.47 s, not ≤ CatchUp 0.35; HipSpeed wins, as built.
- **Status:** OPEN, **Coder A** (pure rows + at most a one-line wiring change; after the item 2 tilt you claimed at 12:10 is fine, before the re-shoot with Rigid on).

<!-- moved verbatim from REVIEWS.md, 5:10 PM PST Dec 6 (CI green on 3ac93783; the BodyAnimator one-liner is tracked in R-222 item 4) -->
### R-221 — minor (review of T-226 @ 9404834, 2:10 PM PST Dec 6 scheduled run; class: a Config value tuned against a range the fit moved + stale comments; Coder C, its own commit or with A-210 + R-219) — the public impact-speed tiers still assume a 60..140 spike, so most spikes and jump serves now read "top" to remote viewers; four comments still describe the old spike
- **Status:** **CLOSED 4:07 PM PST Dec 6** (C 3ac93783): Spike Top 115 → 158.3 (charge 0.941), Mid 90 → 116.4 (0.574), recomputed here ((60 + c · 134.13) · 0.85 = 158.30 / 116.39); Serve left (only the floater reaches "Serve": checked `TouchMath.tossTouchReason`; that finding became **R-222**); four comments fixed; the R-221 row sits at charge 0.95 / 0.93 / 0.58 / 0.56 around the shares (C's reason for not using 0.94 is right: 0.941 is the share itself); R5 gate rows read Config; 3 / 3 mutants; hash c266769b unchanged; CI was still running at 00:10Z (coord-lint green): archive this entry next run once it's green. A's BodyAnimator ≈ 3094 one-liner still owed (tracked in R-222 item 4). Was: OPEN.
- **File:line:** `src/shared/Config.luau` 1353–1354 (`Feedback.Impact.Speed.Spike` { Top 115, Mid 90 }, `.Serve` { Top 95, Mid 75 }) and 144–147 (the BallFeel header: "Spike 0.45 … = the old GravityScale − 1"); `src/shared/BallPhysicsEdit.luau` 93–95 (says the Spike keeps a "Spin (dive)" slider; T-226 removed it); `src/shared/AttackProbe.luau` 25 (the STEP comment's "140 studs/s").
- **Problem.** `FeedbackMath.speedTier` compares the ball's outgoing speed with absolute numbers chosen when a full spike was 140 (× TimeScale). With MaxSpeed 194.13 the same Top 115 is reached at about 56 % charge instead of about 94 %, so a remote viewer sees the top burst on most spikes; the T-226 report flags it. The jump serve is a spike on the jump toss, so its `Serve` tier has the same shift. These tiers are live feel (T-188 part 1, ACCEPTED), and the fix keeps them where T-188 put them, so it isn't new polish.
- **Units (found in this review).** The remote path (`ContactFeedback.luau` ≈ 108) passes the **real** |vOut| (× `Ball.TimeScale` 0.85); BodyAnimator's own-spike hold (≈ 3094) builds the speed in **Config** units from `Config.Spike.*` (not `Tune`, not × TimeScale). The tiers are read as real speeds (the remote path is the one R5 uses), so the old Top 115 sat at charge 0.941 and Mid 90 at 0.574.
- **Fix.** Keep each tier's **charge share** in real units: c = (tier / s − 60) / (140 − 60), new = (60 + c · (MaxSpeed − 60)) · s with s = `Ball.TimeScale`. Architect's numbers `[I]`: **Spike Top 115 → 158.3, Mid 90 → 116.4**; **Serve Top 95 → 124.8, Mid 75 → 91.2** (only if the jump serve's tier speed is the spike-on-toss launch; check `impactTier("Serve", …)`'s caller, and if a floater also lands there, say so and leave Serve). Config comment: "T-226 rescale (R-221), same charge share; was 115 / 90 and 95 / 75". **A's one-liner, later (not C's file):** BodyAnimator ≈ 3094 should use `BallSim.ballSpeed(TouchMath.spikeSpeed(charge)) * power` (Tune + TimeScale) like `TouchMath.spikeVelocity`; it only matters when that hold has no grade, so it rides A's next BodyAnimator commit. Do the `Serve` pair the same way **only if** `impactTier("Serve", …)` receives the spike-on-toss speed (check the caller; if a floater path also lands in it, say so and leave Serve). Leave `Receive` / `Dive` (incoming): a harder spike should thump harder there.
- **Rows.** A FeedbackMath row: a charge-0.94 full-power spike is "top" and a charge-0.57 one is "mid" (the old shares), and the tier comes from Config (no literals). **Mutant:** the old 115 → the charge-0.57 row fails.
- **Comments.** Fix the four stale comments above to say what is true now (Spike Spin −0.0409 / Drag 0.2398 fitted, T-226; no Spike Drop slider; the probe step at a 165 studs/s real full spike is 0.069 stud). Hash unchanged (feedback isn't in the sim).

<!-- moved verbatim from REVIEWS.md, 5:10 PM PST Dec 6 (CLOSED, nothing owed, CI green) -->
### R-219 — minor (from the R-215 report, 8:08 AM PST Dec 6 scheduled run; documentation: a sign convention the next wiring reads; Coder C, in the A-210 commit, before A wires any Waist roll in T-208 part A step 2 / T-213 part A) — PoseMath's header says a + Waist roll tilts the trunk to the character's right; the rotation and your FK say left
- **Status:** **CLOSED 3:17 PM PST Dec 6** (C 99e7ba6, with A-210; CI green via fa2e238): PoseMath line 10 says roll + = the character's left; "trunk roll sign" row (Waist +10 → head X −0.278). Was: OPEN, **Coder C** (rides the A-210 commit; comment + one row).
- **Where:** `src/shared/PoseMath.luau` line 10: "Root / Waist / Neck yaw + = turn to the character's left, roll + = tilt to the character's right."
- **Problem:** `sideSigns` (~811) uses roll as-is for Root / Waist / Neck and `toCFrame` is Rx(pitch)·Rz(roll)·Ry(yaw). Rz(θ) takes the trunk's +Y to (−sin θ, cos θ, 0), so a + roll moves the head to **−X**. The character faces −Z and its right is +X (LookVector × UpVector), so + roll = tilt to the character's **left**. Your R-215 `sideTilt` row measured exactly this on T062. `sideSigns`' own comment ("+Z rotation moves a hanging limb to +X") is right, because a hanging limb points −Y and the trunk points +Y; only line 10 is wrong. **Checked:** the T-205 zone keys (`Config.Anim.ReceiveContact.ZoneKeys` `LowLeft` / `WaistLeft` roll +30, `HighLeft` +18) tilt left = inside shoulder down, which is correct, so no key is wrong today. But T-208 part A step 2 item 2 (the tilt through the Waist) and T-213 part A are about to add Waist rolls, and a hand-written roll that trusts line 10 leans away from the ball.
- **Fix (exact):** line 10 → "Root / Waist / Neck yaw + = turn to the character's left; roll + = tilt to the character's left (the head moves to the root's −X: Rz on the trunk's +Y; a hanging limb goes the other way, see sideSigns). Measured: tests/HighReceive.spec row sideTilt, tests/PoseMath.spec row \"trunk roll sign\"." Grep the file for any other "+ = … right" wording on Root / Waist / Neck roll and fix it the same way (the mirror note at ~1089 says "left / right", which is fine).
- **Row (`tests/PoseMath.spec.luau`, where the convention is declared):** "trunk roll sign": on the T062 rest rig, Waist roll +10 moves the Head's world X by < −0.05 and the LeftShoulder's Y below the RightShoulder's; Root roll +10 the same for the Head. No mutant needed (one fixed sign); state the two numbers in STATUS.
- **Hash:** none (comment + a test row).

### R-218 — minor (review of T-202 part 2d @ c95c7011, 7:15 AM PST Dec 6 scheduled run; class F (frame rate) + the ease's own invariant; Coder A, with A-209's snap rule, before T-202 is accepted) — `TcJump` is a per-frame threshold, so a contact time that drifts smoothly (our root moving under a flat ball) counts as a "switch" every frame at 30 and 60 fps and as drift at 144: the envelope lags differently at each rate
- **Status:** **CLOSED 8:35 AM PST Dec 6** (A 46f176e; CI green): a switch = a jump in the tc's per-frame change (second difference against the drift slope; first difference with no slope; no test on the frame after a switch); the drift branch re-caps `dur` (at + dur ≤ to); A-209's snap. Row 58 (13 balls × 3 speeds × toward / away at 30 / 60 / 144): worst |w − w(raw)| 0 (old rule 0.48 / 0.67 / 0). Mutants m61–m63 killed; hash 5afd20dc unchanged. Q-160 → A-211. Was: OPEN, **Coder A**. One commit with A-209's snap rule. Part 2d itself is accepted as IN CODE (CI green on c95c7011).
- **Where:** `src/shared/ReceiveContact.luau` `tcEase` (the test `math.abs(raw - last) > math.max(p.TcJump, 0)` and the drift branch `e.to = raw`); `tests/ReceiveContact.spec.luau` rows 54–57.
- **Problem:**
  1. **Continuous drift re-eases every frame, by frame rate.** The unarmed contact (closest approach to the sweet spot) moves whenever the root moves along the ball's line. On a flat ball (20 studs/s) at stance speed 9.6 (`WalkSpeed` 16 × `BumpStanceSpeedMultiplier` 0.6), walk 16 or sprint 24.4, the raw tc drifts ≈ 0.5–1.2 s per second. Per frame that is 0.016–0.04 at 30 fps, 0.008–0.02 at 60, 0.003–0.008 at 144. Above `TcJump` 0.01, every frame starts a new 0.067 s ease from the current read; each restart sits in the smoothstep's slow start (it moves only `smooth(dt / E)` of the gap: 0.5 at 30 fps, 0.16 at 60), so the read settles a fixed lag behind the raw tc. Below 0.01, the drift branch only applies while an ease is running, so the read is the raw tc. I simulated `tcEase` exactly as written, with a linear raw drift and `ikWeight` (IkLead 0.3, IkFull 0.1, IkRelease 0.2). Max |w(read) − w(raw)| over the approach:

     | drift (s/s) | 30 fps | 60 fps | 144 fps |
     |---|---|---|---|
     | 0.4 | 0.20 (49 restarts) | 0 | 0 |
     | 0.8 (contact later) | 0.39 | **0.60** (lag 0.086 s) | 0 |
     | −0.8 (contact sooner) | 0.39 | **0.60** | 0 |

     The same approach draws a different envelope at 30, 60 and 144 (class F), and at 60 fps the lag (0.086 s) is as big as the pops part 2d removes. Bots get it too: their box entry moves as they run in. No row covers a moving root: rows 55–57 use a still root, plus one root step in row 56.
  2. **The drift branch doesn't keep the cap.** While an ease runs, `e.to = raw` follows small drift, but `e.dur` keeps the cap from the switch frame (`to − now` then). If the raw tc drifts earlier during the ease, `at + dur` can end after the new tc, so the header's "the read reaches the new tc no later than the new tc" stops being true. IkFull's 0.1 s plateau hides it today (the read is off by at most a few hundredths at the contact), but the invariant should hold by construction.
- **Fix (exact):**
  1. **Test the switch against the drift, not against zero.** Keep `e.prev` (the raw tc two frames back) and `e.lastNow`. A switch is `|(raw − last) − (last − prev) · (now − lastNow) / (lastNow − prevNow)| > TcJump`: a jump in the tc's per-frame **change**, not a big change. A linear drift gives 0 at every rate; our arming (a 0.015–0.019 step on the Q-156 balls, 0.04–0.14 on flat balls) still trips it. Two cases: when `prev` is nil (the first two frames) use today's first-difference test; on the frame right after a switch, don't test (just record), so the step back to the drift slope isn't counted as a second switch. In my simulation of this rule, drift 0.4 / 0.8 / −0.8 from the start or starting mid-approach, at 30 / 60 / 144, gave at most 1 switch per approach and max |w(read) − w(raw)| = 0, and a −0.05 step still eased.
  2. **Keep the cap in the drift branch:** `e.to = raw; e.dur = math.min(e.dur, math.max(raw − e.at, 0))`.
  3. **A-209's snap** (both weights unchanged at the switch frame → no ease) in the same function.
- **Rows (`tests/ReceiveContact.spec.luau`):**
  - Row 54 additions: a linear drift of 0.02 per frame (above TcJump) → no switch after the first two frames and `read == raw`; the same drift with a −0.03 step on frame 10 → one switch, then `read == raw` again by `at + E`; the frame after a switch isn't a switch; drift earlier mid-ease → `at + dur ≤ to` on every frame; A-209's equal-weights snap.
  - **New row 58 (moving root, unarmed):** the three flat balls and row 27's 10 balls, our root moving along the ball's horizontal line at 9.6 / 16 / 24.4 studs/s toward and away (6 runs per ball) at 30 / 60 / 144. Assert on every frame: `|w − w(raw tc)| ≤ 0.02` and `|bw − bw(raw tc)| ≤ 0.02` once 0.1 s has passed since the root started moving (the one allowed ease), and the contact frame at full weight. Print per rate: switches per approach and the worst |Δw|.
  - Rows 55 / 56 / 57 keep passing unchanged (the arming and re-pick steps are jumps in the change, so they still ease).
  - **Mutants:** the first-difference test back (row 58 fails at 30 and 60 fps); the drift branch without the `dur` re-cap (the new row 54 case fails); no skip on the frame after a switch (the "not a switch" case fails).
- **Hash:** client pose only. Measure `default_hash` (5afd20dc expected).

### R-217 — minor (spot-check CharacterController, 7:15 AM PST Dec 6 scheduled run; class D exit paths: death / respawn; Coder C, the player's own mechanics + PlayerStateService) — a player who dies while sprinting keeps draining stamina on the server for the whole respawn, and a held block / stance / jump charge stays on for the dead body
- **Status:** **CLOSED 8:47 AM PST Dec 6** (C e88f9e0; CI green): server `Died` → `dropOnDeath` (pure `InputLogic.dropOnDeath`: sprint / Recharge / stance / block off, pending jump charge nil, `NetBlocking` cleared); a dead character's ActionState acts on nothing (beyond the fix, accepted); `step` through pure `Stamina.stepServer`; client `InputLogic.deathDrop` → DropAll + one all-false send per character (replaces `DiveMath.dropOnDeath`); `releaseJump` refuses a dead humanoid. `DeathDrop.spec` 6 rows (regen per `Stamina.tick` through a 5 s respawn), 4 / 4 mutants; hash 5afd20dc unchanged. Studio row still owed in A's batch. Was: OPEN, **Coder C** (claimed 82fc8962).
- **Where:** `src/client/Controllers/CharacterController.luau` `update` (the R-193 branch and the `h.Health <= 0` early return, lines ~562–571), `onCharacter` (line ~685, doesn't touch `sent*`); `src/server/Services/PlayerStateService.luau` `watchCharacter` (the `humanoid.Died:Once` handler, line ~171) and `step` (the sprint drain, lines ~405–420).
- **Problem:** On death (Esc → Reset Character, or falling out of the world), the client stops calling `send` (the early return), so the last ActionState flags stay on the server for the whole respawn (`Players.RespawnTime`, 5 s by default). The server's `Died` handler only stops the dead body's velocity (R-193 part 2). So:
  1. **Sprint:** `state.sprinting` stays true and `step` drains `SprintCostPerSecond` 12.3 per second for the dead body until 0: up to ≈ 61 stamina lost over a 5 s respawn. The player respawns tired for something that didn't happen. On the client, `sentSprinting` stays true too, so the R-040 prediction drains the same way.
  2. **Block / stance / Recharge:** `state.blocking`, `bumpStance` and `recharging` stay as last sent. `IsBlocking` feeds `TouchMath.blockActive` (TouchService 426 / 1277, BotService 2229 / 2311, TechniqueService 252), which also needs airborne + net distance, so a dead body blocking is unlikely, but the flag is wrong for the whole respawn, and Recharge on a dead body would regen faster.
  3. **Jump charge:** `charging` / `jumpPending` stay set through death (DropAll only runs there when diving), so the HUD's charge bar can keep filling on the death screen, and a Space release while dead calls `releaseJump` on the dead humanoid (it sends a `jumpCharge` if `FloorMaterial` isn't Air).
- **Fix (exact):**
  1. **Server (authoritative):** in `watchCharacter`'s `Died` handler, after `stopDeadBody`, clear the flags: `state.sprinting, state.recharging, state.bumpStance, state.blocking = false, false, false, false` and `state.pendingJumpCharge = nil`. Put the clearing in a small local `dropOnDeath(state)` and call it there. The next PlayerState send carries `sprinting = false`.
  2. **Client:** generalise R-193's branch. In `update`, when `h and h.Health <= 0` and not yet handled for this humanoid (a `deathHandled` flag, reset in `onCharacter`): call `CharacterController:DropAll()` (dive / lunge / charge / queue / float), then `send(false, false, false, nil)` once so `sentSprinting`, `sentRecharging`, `sentStance` match the server. Keep `DiveMath.dropOnDeath` for the dive part, or replace it with a pure `InputLogic.deathDrop(health: number, handled: boolean): boolean` (= `health <= 0 and not handled`). After respawn, the first `update` sends the real flags again if Shift / stance / Recharge are still held (they differ from the all-false `sent*`).
  3. In `releaseJump`, return early when `h.Health <= 0` (charging false, no send).
- **Rows:**
  - Pure rows for the helper: (100, false) → false; (0, false) → true; (−5, false) → true; (0, true) → false. Mutant `health < 0` → the 0 row fails.
  - A PlayerStateService row (in the spec that already drives the service, or `Stamina.spec` if the service has none: say which): a sprinting state, Died fires, step 5 s → stamina regenerates per `Stamina.tick` from the death (not drained), and `sprinting`, `blocking`, `bumpStance`, `recharging` are false. Mutant: no clear → the row fails.
  - Source row: `releaseJump` checks `Health`.
- **Studio row (owed, lane A batch):** Play Solo, sprint, then `Humanoid.Health = 0` through the debug bridge: the server's stamina on the next PlayerState payloads doesn't fall during the respawn, and after respawn the first ActionState sends the held flags again.
- **Hash:** server stamina only on a dead player; the sim has no deaths. Measure `default_hash` (5afd20dc expected unchanged).

### R-216 — minor (review of T-208 part A step 1 @ 9fb30348, 6:10 AM PST Dec 6 scheduled run; class "throttled frame does the full solve" + class "joined shape split by the step limit" (A-206 / REAL TECHNIQUE rule); Coder A, before the T-208 re-shoot and the `Rigid` flip) — the rigid path runs its whole hip search on throttled frames and throws it away, and the per-arm step limit can split the joined platform
- **Status:** **CLOSED 7:50 AM PST Dec 6** (A e2310c2b; CI green; both fixes as written, rows 52–53 + 52b–d, 4 / 4 mutants, `rigidReceive` 0.3 × `solvePlatform`, hash 5afd20dc unchanged). Was: OPEN, **Coder A**. Fold into T-208 part A step 2 (or its own commit), before the re-shoot. Step 1 itself is accepted as IN CODE (flag 0, CI green on 9fb30348).
- **Where:** `src/client/Controllers/BodyAnimator.luau` `armReach`, the `rcP.Rigid >= 0.5` branch (≈ lines 1658–1692); `tests/ReceiveContact.spec.luau` rows 52 / 53.
- **Problem:**
  1. **Throttled frames.** On a `skip` frame (`throttled(st)`: the Animator's `EvaluationThrottled`) the branch still calls `ArmReach.rigidReceive` with `maxMove` 0. That runs `hipsForRigidPlatform` (up to `HIP_ROUNDS` rigid solves), then `missAt(1)`, `missAt(0)` and the golden-section's 2 + 8 evaluations (each one: `feetPin` + `pinFeet` + `footPlant` + `anklePoints` + `solveRigidPlatform`), then a final solve. Then it keeps the old shift (`maxMove` 0) and throws the arms away (`solved = prev`). So the frames the engine throttles to save CPU do the most expensive work in the receive layer. Every receiving body runs this, bots in Bots6 included.
  2. **Step limit per arm.** `ReceiveContact.limitAngles(prev[side], solved[side], cap)` runs on each arm separately. `rigidReceive` keeps the two arms joined (only the shared shoulder pitch differs from `pose`), but `prev` is last frame's result. When the base pose's arm angles change unevenly between frames (zone-key blends, the lean), or on the first rigid frame after a per-hand one (the `Rigid` Tune switch mid-reach), the arms' deltas differ. Wherever the cap binds on one arm and not the other, the two arms move different fractions of their step and the platform splits for those frames. The REAL TECHNIQUE rule says "one rigid unit at every frame". Row 51 checks the shape only at full weight with no step limit, and row 52 (the frame-driven one) checks hips and ankles but not the shape.
- **Fix (exact):**
  1. In the Rigid branch, when `skip and prev.Left and prev.Right`: don't call `rigidReceive`. Use `pose = ArmReach.hipsShifted(pose, st.rcHip or Vector3.zero, rigidLegs())` (rcHip unchanged), `torso = nil; t = torsoCF()`, `solved = prev`, and no `warnSkew`. The non-skip path stays as built.
  2. Add the pure `ReceiveContact.limitPair(prev: {[string]: {number}}, solved: {[string]: {number}}, cap: number): {[string]: {number}}`. If either arm's `prev` is nil, return `solved` unchanged. Otherwise `k = min(1, min over the 8 angles (4 per arm) of cap / |Δ|)` (skip `|Δ| ≤ 1e-9`; a NaN Δ gives k = 0), and each arm becomes `prev + k · (solved − prev)` per angle. That is one fraction for both arms, so a joined target stays joined and a split `prev` closes toward joined steadily. Use it in the Rigid branch in place of the per-side `limitAngles` loop. The per-hand path keeps `limitAngles`.
- **Rows:**
  - `ReceiveContact.spec` row 52: at 30 / 60 / 144, on every frame with `f.w ≥ 0.5`, assert the shape against the stance shape: hand spacing drift ≤ 0.01 and |left elbow − right elbow| ≤ 1e-6 (A-206's spacing / elbow rows). Also print the worst values.
  - A new row in `ReceiveContact.spec` for `limitPair`: (a) equal deltas → the same result as `limitAngles`; (b) one arm's delta 2 × the other's, with the cap binding → both arms move the same fraction; (c) `prev` split per-hand and `solved` joined → the spacing moves toward the joined value every frame and never past it; (d) nil prev → `solved`; (e) NaN → no move.
  - Row 53 (source): the skip branch has no `rigidReceive` call. Behaviour row: a skip frame's body equals `hipsShifted(pose, rcHip)` to 1e-9.
  - **Cost readout (printed, not asserted):** mean µs per call of `rigidReceive` vs `solvePlatform` over row 51's 243 points (Lune `os.clock`, class E allows it for real-time measurement). Put the numbers in STATUS. If `rigidReceive` costs more than 4 × `solvePlatform`, say so in the re-shoot entry, since the flip puts it on every receiving body.
  - **Mutants:** per-side `limitAngles` back in the Rigid branch → the new row 52 shape check fails (if the 10 Studio balls don't trip it, add the mid-reach `Rigid` 0 → 1 frame with a split `prev`, which must). `limitPair` with `k` per arm → row (b) fails.
- **Hash:** client pose only. Measure `default_hash` (5afd20dc expected).

### R-222 — minor (review of R-221 @ 3ac93783, 4:07 PM PST Dec 6 scheduled run; class: the impact-tier rows map to the wrong touches + a Config value tuned against a range T-225 moved; Coder C, FeedbackMath + ContactFeedback; A's BodyAnimator mapping rides the R-221 one-liner) — a floater never shows the "float" burst, a jump serve shows the full Spike burst instead of the jump-serve rows, and the public Set tiers read most sets "perfect" since T-225
- **Status:** **CLOSED 9:07 PM PST Dec 6 (scheduled run): CI green on 828af10 (a descendant of 83d2b836 and 693de515); archived verbatim.** Earlier: **C's part CLOSED 5:10 PM PST Dec 6** (C 447457c): `FeedbackMath.impactKind` (Spike + serve → JumpServe; `IMPACT_ROWS` / `IMPACT_PALETTE` JumpServe = Serve; `baseHold` gives JumpServe the Serve rows' 3 / 2 / 2); `impactTier` puts every `kind == "Serve"` (the floater) on the float row, grade ignored, the dead `grade == "float"` test gone; all three `publish` callers pass `impactKind` (predict: its own `serve`; echo / remote: one `serve` local shared with `:Touch`; own echo: the same expression); the sound path unchanged. Config re-derived here: Set (33.4 + 0.7176 · 52.8445) · 0.85 = 60.62, (33.4 + 0.3854 · 52.8445) · 0.85 = 45.70; Serve 124.8 / 91.2 as R-221. Rows: impactKind table, own floater at every grade + remote at 0 / 60 / 200 → float, remote jump serve from `BallSim.ballSpeed(TouchMath.spikeSpeed(c))` at 0.66 / 0.64 / 0.36 / 0.34, remote set from `setSpeed(c, 0)` at 0.73 / 0.70 / 0.40 / 0.37, Config within 0.05 of the shares, R5 gate rows read Config; 3 / 3 mutants. Hash c266769b unchanged (feedback only). **Process nit:** STATUS-C's `Checks:` line is the literal placeholder `CHECKS_LINE` (the commit message says check_all PASS): C quotes the check_all result lines in its next entry. **Note for T-188 part A views (C):** `ContactFeedback.Impact` has no listener yet; when one lands it reads `tier.kind` / the palette ("Serve") for the rows and treats `Impact.kind == "JumpServe"` as a serve. `touchNow` still gates SpikeFx (pass 2) on the payload kind `Spike`, so a jump serve gets the spike's layered impact once the T-194 textures are uploaded: pass 2 is silent on serves; decide with T-194's Studio check (not a finding today: nothing draws until the upload). **Item 4 DONE IN CODE 8:15 PM PST Dec 6 (scheduled run; A 693de515), verified:** `playTouch`'s Spike and Set `touchHold` callers pass `FeedbackMath.impactKind(kind, payload.serve)` (a remote jump serve holds the Serve rows 3 / 2 / 2); `AnimSource.TouchPayload.serve` is parsed `== true` only (live payload + replay index; the recorder gets BallService's shared payload, which carries `serve`); the R-221 one-liner: the own spike's hold speed is `BallSim.ballSpeed(TouchMath.spikeSpeed(charge)) * power`, the same expression `TouchMath.spikeVelocity` launches with (real units, Tune + TimeScale); FeedbackMath.spec row (a charge-0.5 jump serve reads the Serve rows, a spike the Spike rows). **R-222 CLOSES on green CI for 83d2b836** (L11; 693de515's own run was cancelled by that push after checks + slow-tests 1 / 3 passed), then archive verbatim. Studio eyeball (one floater, one jump serve) rides A's re-shoot session. Was: item 4 OPEN, Coder A. Was: OPEN, Coder C.
- **Found by:** checking C's R-221 claim "only a floater reaches `impactTier("Serve")`; a jump serve is a `Spike` payload". The claim is right (`TouchMath.tossTouchReason`: a `Toss` is hit only by a `Serve`, a `JumpToss` only by a `Spike` / `Feint`), and it means the T-188 row table is mapped to the wrong touches.
- **Where:** `src/shared/FeedbackMath.luau` 231–240 (`IMPACT_ROWS`) and 284 (`rowsName == "Serve" and grade == "float"`: no caller ever passes `"float"`, grep `src`); `src/client/Controllers/ContactFeedback.luau` `publish` callers (≈ 405 predict, ≈ 536 echo / remote, ≈ 557 own echo); `src/shared/Config.luau` `Feedback.Impact.Speed.Serve` / `.Set` (≈ 1363–1365); A's file: `BodyAnimator.luau` `touchHold` (≈ 2472) and its callers ≈ 2562 / 2574.
- **Problem.**
  1. **Floater.** GAMEFEEL_IMPACT_VFX §3 (T-188's source) gives the float serve one ungraded row (`Rows.Serve.float`: 1 hold frame, 1.5-stud ring, no spin cue: "that is the floater tell") and says the float serve "has no grade, so it tiers on public speed" only to pick that one row. In code the floater's payload is `"Serve"` with the T-165 grade, so its own view shows the **jump-serve** perfect / good / late rows, and a remote viewer reads `Speed.Serve` Top 95 / Mid 75 on the floater's real speed. The `float` row is dead.
  2. **Jump serve.** §3's "Jump serve perfect / good / late" (3 / 2 / 2 holds, 3 / 2.5 / 2 studs, Highlight 1 f on perfect) is `Rows.Serve.perfect/good/late`. A jump serve's payload is `"Spike"` (`payload.serve` true), so it draws the **Spike** rows (4 holds, 4-stud star, 8 sparks, white core) — the biggest burst in the game on every serve.
  3. **Set tiers.** `Speed.Set` Top 55 / Mid 45 ("Set 33.4..63.5") were written in **Config** units: read as real speeds (R-221: the remote path passes the real |vOut| = Config × `Ball.TimeScale` 0.85), Top 55 needed Config 64.7 > the old max 63.5, so a remote set was **never** "perfect" before T-225. T-225 raised the full set to 86.24 (level) / 94.94 (≥ 45°), so today Top is reached at charge 0.59 (level) / 0.49 (45°): most charged sets now read "perfect". T-188's intent (the comment's range) is Top at charge 0.718, Mid at 0.385.
- **Fix (exact).**
  1. `FeedbackMath.impactKind(kind: string, serve: boolean?): string` (pure): `"Spike"` with `serve == true` → `"JumpServe"`; else `kind`. `IMPACT_ROWS.JumpServe = "Serve"` (`GRADED` keys on the rows name, so a jump serve stays graded: nothing to add). ContactFeedback passes `FeedbackMath.impactKind(kind, serve)` to `publish` on all three paths: predict uses the `serve` it already computes (`RallyAudio.isServeTouch(kind, nil, ballPath.kind)`), echo / remote use `RallyAudio.isServeTouch(payload.kind, payload.serve, before.kind)` (the value line ≈ 520 already builds). The sound path (`ContactFeedback:Touch`, SfxMath) is **unchanged**: only the burst / hold row changes.
  2. **The floater is always `"float"`:** in `impactTier`, `rowsName == "Serve"` and `kind == "Serve"` (the floater, not `JumpServe`) → `tier = "float"` for every viewer, grade ignored (§3: no grade). Delete the `grade == "float"` test (dead). Update the header comment (≈ 200–204): `kind` gains `JumpServe`; "Serve = the floater: always the float row".
  3. **Config.** `Speed.Serve` now tiers the **jump serve** (a spike on the toss, real speed): R-221's original numbers apply: **Top 95 → 124.8, Mid 75 → 91.2** (charge shares 0.647 / 0.353 of the old 60..140 spike, `(60 + c · 134.13) · 0.85`), comment "jump serve (a Spike payload with serve = true, FeedbackMath.impactKind); R-222 rescale to the T-226 spike, same charge share; was 95 / 75". `Speed.Set`: **Top 55 → 60.6, Mid 45 → 45.7** = `(33.4 + c · (MaxSpeedLevel 86.2445 − 33.4)) · 0.85` at T-188's Config-unit shares c = 0.7176 / 0.3854 (the level look: the lower full speed, so a ≥ 45° set reaches Top at charge 0.62), comment "R-222: real speed (× TimeScale); T-188's charge shares 0.72 / 0.39 on the T-225 level set; was 55 / 45 (Config units: Top was unreachable)".
  4. **A (BodyAnimator, with the R-221 one-liner, not C's file):** `touchHold`'s two payload callers pass `FeedbackMath.impactKind(kind, payload.serve)` so a remote jump serve holds 3 / 2 / 2 frames, not the spike's 4 / 3 / 2. The own-press hold (≈ 3090) is receive / set only: unchanged.
- **Rows (`tests/FeedbackMath.spec`).** `impactKind`: Spike + serve true → JumpServe; Spike + nil / false → Spike; Serve / Set → themselves. A floater: own with grade "perfect" → "float"; remote at speed 200 → "float". A jump serve, remote, at the real speed of a full-power spike at charge 0.66 / 0.64 / 0.36 / 0.34 → perfect / good / good / late (from `BallSim.ballSpeed(TouchMath.spikeSpeed(c))`, around the 0.647 / 0.353 shares), own with grade "good" → the Serve good row (Size 2.5). A remote set at `BallSim.ballSpeed(TouchMath.setSpeed(c, 0))` with c 0.73 / 0.70 / 0.40 / 0.37 → perfect / good / good / late; Config Set / Serve Top / Mid each within 0.05 of the share's speed (as R-221's row). The R5 gate rows read Config (no 55 / 45 literals). **Mutants:** `impactKind` returns `kind` always (the jump-serve rows fail); the floater keeps its grade (the own-floater row fails); Set Top back to 55 (the c 0.70 row reads perfect).
- **Hash:** none (feedback only). **Studio:** none required; A's batch can eyeball one floater (1.5-stud ring) and one jump serve (3-stud star, no white core).

<!-- moved verbatim from REVIEWS.md, 1:15 AM PST Dec 7 -->
### R-224 — major (review of T-188 part A views slice 1 @ 10aa0e43, 9:07 PM PST Dec 6 scheduled run; class L re-entrancy (two flash asks for one touch) + class F / K (a flash timer stamped at the network event, not at the first drawn frame); Coder C, SpikeFx) — our own body flash and the perfect spike's 1-frame rim never show: the white core takes the FlashGate start and the body flash asks again in the same frame and is refused; and the rim can be switched off before any frame draws it
- **Status:** **CLOSED 12:05 AM PST Dec 7** (C c3a8857; CI green via c2d59a9): one FlashGate ask per touch (pure `SpikeFxModel.wantsFlash`; `ownFlash` never asks) and the own flash's timer stamped on the first RenderStepped (`flashStart` / `flashPending`); row 12 (the rim exactly 1 frame at 60), 5 / 5 mutants; hash unchanged. Was: OPEN, **Coder C**, right after A-221 (before T-188 part A slice 2). Dormant in the live game today (everything sits behind `SpikeFx:Active()` until the sheets are uploaded), so not a blocker, but the human's picked rim (case-study rec. 11) is dead code as written and the A strips would fail on it.
- **Found by:** tracing `SpikeFx:Touch` for an own perfect spike echo in time against `FlashGate` / `FlashLimit.allow`.
- **Where:** `src/client/Controllers/SpikeFx.luau` `SpikeFx:Touch` (`play(view.plan, …)` then `ownFlash(imp)`), `fire` (the `layer.Flash` branch: `FlashGate.tryStart()`), `ownFlash` (`FlashGate.tryStart()` again; `flashAt = GameClock.localNow()`), `stepFlash`; `src/shared/FlashLimit.luau` `allow` (`now - last < gap` → false; MinGap ≈ 0.34 s).
- **Problem.**
  1. **Two gate asks, one touch.** `play()` fires the t = 0 emits on the spot, so `ImpactCore` (`Flash = true`, `EmitAt = 0`) asks `FlashGate.tryStart()` first and records a start. `ownFlash` then asks again with the same `os.clock()`: `now − last = 0 < MinGap` → refused → no Highlight, no rim. Both rows that have a body flash *and* a white core lose it on every touch: **Spike perfect** (`White`, `FlashFrames 2`, the rim) and **Block stuff** (`White`, `FlashFrames 2`). Row 11 tests `ownFlash` / `touchView` as pure functions, so nothing sees the order in the view. (Swapped order would be the same bug the other way: if a row ever delays the core, the body flash takes the start and the core is refused.) A core and a body flash on the same frame are one flash to the eye, so the touch should spend one start of the ≤ 3 / s budget, not two.
  2. **The timer starts at the event, not the first drawn frame.** The own flash runs on the **echo**, which arrives in `BallTrajectory.OnClientEvent`. Nothing promises a remote handler runs before that frame's `RenderStepped` (the task-scheduler doc doesn't place the replication receive; DevForum reports remote events landing after the render step). When it lands after, the first `stepFlash` is at the next `RenderStepped`, 0–16.7 ms later; `flashShown(elapsed, 1)` is `elapsed < 8.3 ms`, so for any gap over 8.3 ms the rim's outline is turned off before a frame draws it, and `FlashFrames 2` (< 25 ms) can lose its second frame. The comment "the start frame is always drawn: the view enables it before the frame renders" holds for an input-frame caller (the predict stage), not for the echo.
- **Fix (exact).**
  1. **One ask per touch.** New pure `SpikeFxModel.wantsFlash(view: TouchView?, f: OwnFlash?): boolean` = the plan has a `Flash` layer or `f ~= nil`. In `SpikeFx:Touch`: compute `view` and `f = SpikeFxModel.ownFlash(…)` first (own only, ImpactEffects on, a character), then `local lit = SpikeFxModel.wantsFlash(view, f) and FlashGate.tryStart()`; store it on the Shot (`flashOk: boolean?`); in `fire`, a `Flash` layer uses `shot.flashOk` when it is not nil (false = skip the core, never later) and asks the gate itself only when it is nil (the legacy `SpikeFx:Impact` / `ReleaseBurst` paths); `ownFlash` takes `lit` and never asks. Rows (SpikeFxModel row 11 or a new 12): `wantsFlash` true for spike perfect / block stuff echo in time (core + flash), true for a FlashFrames-only row (spike good: flash, no core), false for the predict stage, a remote touch and a late echo; and a source pin that `SpikeFx` calls `FlashGate.tryStart` once in `Touch` and that `ownFlash` has no `tryStart`. Mutant: the old second ask → the pin fails.
  2. **Stamp the timer on the first drawn frame.** `ownFlash` enables the Highlight and sets `flashAt = nil, flashPending = true`; `stepFlash` (RenderStepped) sets `flashAt = GameClock.localNow()` on its first call after that, so `elapsed` counts from the frame that draws it (`flashShown` unchanged: 0 → shown, the rim exactly one drawn frame at 60). `ClearAll` / `endFlash` clear `flashPending` too. Row: a small pure `SpikeFxModel.flashStart(pending: boolean, at: number?, now: number): number?` (returns `now` when pending, else `at`) with a table at handler times −1 / 0 / +1 frame around the RenderStepped; mutant: stamping at the handler → the +1 row loses the rim.
  3. Fix the comment in `ownFlash` ("before this frame renders") to say what is true.
- **Studio (A, in the T-188 part A strip, already owed):** add to the own perfect spike echo strip: the Highlight on the same frame as the core, the rim on exactly one frame at 60 fps, both at `IncomingReplicationLag` 0 and 0.1; and one stuff block from our own hands.
- **Hash:** none (client view only).

### R-225 — minor (review of the T-208 let-go @ b71dc614, 11:07 PM PST Dec 6 scheduled run; class "input timing" (the release / echo offsets) + class F; Coder A, RigidDrive row 72 + ReceiveContact.body) — row 72 drives one release offset and one echo offset only, subtracts the step back's travel from the hips without a bar on it, and the let-go's Root-only bisection re-solves `at(0)`
- **Status:** **CLOSED 1:13 AM PST Dec 7** (A 4d83e2e; CI green via e5fac9a): row 72b covers the let-go at every input timing (release −3 / −1 / 0 / +1 / +3 × echo +1 / +3 / lag 0.1, in seconds, 36 cases at 30 / 60 / 144, one slow test per fps × path). **Re-checked 1:15 AM** (second scheduled run): Rigid 0 hips 0.200 / 0.100 / 0.042 = HipStep · dt, legs 24.00 / 12.00 / 5.00 = LegRate · dt (6 / fps, 720 / fps); the step back asserted ≤ HipSpeed · dt on both paths (Rigid 1 0.383 / 0.198 / 0.083 vs 0.400 / 0.200 / 0.083), `snapStepBack` mutant 15.00 × fails it; `at(0)` solved once (≤ 18 solves a frame, was 19). **A's question, decided:** the frames where the echo lands at or before the release are the `rcHit` hold **driving** the body (A-220's third path), so they keep the approach's HipSpeed · dt bar (worst 0.102 at 60 vs 0.200) and the HipStep let-go bar counts from the hold's end: accepted as built, no cap on the hold. Rigid 1's held-pair re-pin (0.687 / 0.357 / 0.218) stays with R-223 item 4 (A-224 (2), gated). Was: OPEN, **Coder A**, in R-223 item 2's commit or right after it (tests + one small refactor; client pose only, hash unchanged; no Studio). Not a blocker: the fix itself is reviewed and right (below).
- **Found by:** the input-timing audit (RUN.md step 4; TASKS standing rule 3: −3 … +3 frames around every transition) on the let-go's two transitions, the press release (the layer stops being driven) and the touch echo (`reachHit` arrives; it holds no platform once `rcTarget` is cleared), and by reading `letGoHips` in `tests/ReceiveRigidRows.spec.luau`.
- **Where:** `tests/ReceiveRigidRows.spec.luau` row 72 (`release, echo = math.ceil(fps / 60), math.floor(3 * fps / 60 + 0.5)`; `letGoHips` subtracts `rootOffset(f.afterFeet) - rootOffset(last.afterFeet)` and only prints `feet`); `tests/RigidDrive.luau` (`o.release`, `o.echo`); `src/shared/ReceiveContact.luau` `ReceiveContact.body` (the A-220 "Root alone keeps its cap" pass: `local o0, i0 = at(0)` after the first bisection already solved `at(0)` inside `if fits((at(0)))`).
- **Problem.**
  1. **One offset each.** A-220 named "press release +0 … +1, the touch echo ≈ +3". Row 72 runs release = +1 (60 fps frame) and echo = +3 only. Untested: (a) the press let go **before** the touch arrives (−3 … −1: the body releases through the T-202 part 2b BodyRelease path with no hit, then the echo lands with no `rcTarget`, so `bodyHeld` stays false; the new `not bodyHeld` gate is exactly what must hold here); (b) release at +0 and +2 / +3; (c) the echo **before** the release (lag 0 in Studio: echo at +0 / +1 while the press is still held → the `rcHit` path holds the body, then the hold's end runs `clearRc(st, true)` + `held.bw = 0`: the third code path the fix added, with no row on it); (d) a late echo (`IncomingReplicationLag` 0.1 ≈ +6 at 60, +3 at 30, +15 at 144).
  2. **The carve-out has no bar.** The hips are judged net of footLayer's step back (fine: that travel is planned, at HipSpeed by its spec), but the step back's own travel is printed, not asserted. A one-frame jump inside footLayer's step back would be subtracted and pass row 72. Today's print is within spec (Rigid 0), so this is a guard, not a bug.
  3. **Cost.** Layer solves per frame rose 10 → 19 (your STATUS), Rigid 0 Lune mean 0.22–0.28 ms against R-223 item 3's provisional 0.3 ms per receiving character. The Root-only pass solves `at(0)` a second time; that one is free to drop.
- **Fix (exact).**
  1. Row 72 (or a 72b beside it, `{ slow = true }` if it runs long): loop release ∈ {−3, −1, 0, +1, +3} and echo ∈ {+1, +3, lag 0.1 → `math.floor(0.1 * fps + 0.5)` frames after the touch}, **counted in seconds** (60 fps frames × 1/60, rounded to the fps's own frames, class F) at 30 / 60 / 144, all 36 cases, plus the order "echo before release" (echo +1, release +3). Same bars on Rigid 0 (hips ≤ HipStep · dt from the later of release / touch; legs ≤ LegRate · dt), Rigid 1 printed. Print the worst per (release, echo) pair. RigidDrive needs a negative `release` (the press ends before the touch frame): if it can't express one today, add it.
  2. In `letGoHips`, also assert on Rigid 0: the step back's travel a frame (`feet`) ≤ `HipSpeed · dt + 1e-4`. One mutant: a footLayer step back that lands in one frame → this assert fails.
  3. In `ReceiveContact.body`'s capped branch: solve `local o0, i0 = at(0)` once before the first `fits` test and reuse it in the Root-only pass (bit-identical output; the row 68c "worst layer solves a frame" print should drop by 1 on those frames). Re-print 68c's cost line in STATUS. If Studio's readout (R-223 item 3) is over 0.3 ms on Rigid 0, that is a question with the numbers, not a cut in the bisection rounds.
- **Hash:** none (tests + a pure refactor; client pose only). **Studio:** none (the live re-measure already rides the one-step re-shoot after A-216 items 2 + 3).

> **R-226 — CLOSED 2:56 AM PST Dec 7 (B 15db789; CI green). Original text below, verbatim except the Status line.**

### R-226 — minor (review of T-184 part C @ 7fae68c8, 1:15 AM PST Dec 7 scheduled run; class F (≤ 12° a frame, T-214) + a stale comment; Coder B (or any dry lane via the SHARED POOL), pure keys + rows) — the block jump's landing steps a leg joint 12.59° in one 60 fps frame (B found it, pre-existing), no row covers that scenario, and the FlightFall comment says Hips 15 while the value is 18
- **Status:** **CLOSED 2:56 AM PST Dec 7** (B 15db789; CI green): BlockLanding's first key Linear (more than one leg joint was over, fix 2's first branch): legs ≤ 720°/s from the Block hold at LandScale 0.4 / 0.88 / 1.3 × 30 / 60 / 144 (QuadOut stepped the ankles 787°/s at 0.88, hips / knees ~1000 at Max; Linear worst 539); low point 0.19 and Duration 0.41 kept; AttackPass row 6 runs the block + low point 0.17–0.21 + the QuadOut mutant; Balance drop-key pin → Linear; FlightFall comment 18. Hash c266769b unchanged (measured). Was: OPEN, Coder B.
- **Found by:** B's own STATUS for T-184 part C ("the block jump's landing (Block hold → BlockLanding, LandScale 0.88) steps a leg joint 12.59° at 60 fps"; row 6 of `tests/AttackPass.spec.luau` skips the block scenario and says so), and reading the Config diff.
- **Where:** `src/shared/Config.luau` `OneShots.BlockLanding` (`Keys` `{ t = 0.12, pose = "BlockLanding" }` under the shot's `QuadOut`, `Delays` / `Ends` for Knees / Hips / Root / Waist only: the **Ankles** have neither, so they arrive at 0.12 on the eased curve) and `Poses.BlockLanding` (`Ankles` pitch 20); `Poses.FlightFall` comment ("Hips 22 -> 15") above `Hips = { pitch = 18, roll = 17 }`.
- **Problem.**
  1. T-214's guard is ≤ 12° a 60 fps frame (720°/s) for every joint of every animation (the human's 8:40 PM Dec 5 rule). A QuadOut first segment starts at twice its mean rate, so the joint with the largest swing from the Block hold (legs straight, toes pointed for the jump) to the crouch breaks it on the first frames. It is the same fault A-221 fixed on the take-off.
  2. No row runs Block hold → BlockLanding, so the next key change there can widen it unseen.
  3. The FlightFall comment says "Hips 22 -> 15"; the value is 18 (B's deliberate deviation: 15 stepped the feint's landing hip 12.03°). Newer measurement wins (9:15 AM Dec 6 rule): the comment must say 18 and why.
- **Fix (exact).**
  1. Print the per-joint worst step a frame for Block hold → BlockLanding at LandScale Min 0.4 / 0.88 / Max 1.3, from the block jump's last airborne frame (FlightSim, as row 6 does for the spike), at 30 / 60 / 144 (rates in °/s, so the three agree).
  2. Fix the worst joint the way A-221 did: give BlockLanding's first key `Easing = "Linear"` if more than one leg joint is over, or else an `Ends` entry for the one joint (e.g. `Ankles = 0.14`) just long enough to hold 720°/s. Keep the low point (hips / Root / Waist End) at 0.19 s ± 0.02 (T-212 item 5: non-spike landings low at ≈ 0.2 s) and Duration 0.41. Never widen the 12° bar.
  3. Add the block scenario to `tests/AttackPass.spec.luau` row 6 (or a row in `tests/StanceMoveKeys`): every leg joint ≤ 720°/s at the three LandScales × 30 / 60 / 144; Balance / soles as Landing's rows. Mutant: the old QuadOut first segment (or no Ends) fails it.
  4. Comment: `-- T-184: Hips 22 -> 18 (spec 15: the feint's landing hip stepped 12.03 deg at 60 fps, over T-214)` and fix the block comment above FlightFall to match (Knees −22, Ankles −20, Shoulders roll 35 are right).
- **Hash:** none (client pose only). **Studio:** none; A's T-212 part A landing strip shows it.

> **R-227 — CLOSED 2:35 PM PST Dec 7 (A 7f1602b; CI green). Original text below, verbatim except the Status line.**

### R-227 — minor (review of T-210 part A @ 4d6d5e2, 12:48 PM PST Dec 7 live check-in; class F (≤ 12° a 60 fps frame = 720°/s, T-214 / A-229); Coder A, HitStop release) — the block's hit-stop release frame steps the shoulder 23° in one frame (1322°/s); A found it in Studio
- **Status:** **CLOSED 2:35 PM PST Dec 7** (A 7f1602b; CI green): `HitStop.limitJoint / releaseStep / atTouch` + `Anim.HitStop.ReleaseRate` 720; `JointWriter.writeJoints` caps each joint vs the last written; BodyAnimator caps every write after an AtTouch hold until caught up. BlockDrive row 8 (both touch shots, 30 / 60 / 144: release +0..+6 ≤ 720°/s, the instant mutant 1429 / 1460 at 144, back on the live pose 0.000°); spike / BlockPress keyed holds unchanged (no catch-up there). Studio re-check rides A's next session. Was: OPEN, Coder A.
- **Found by:** A's own Studio run for the elbow-fold fix (4d6d5e2 message: "the hit-stop release frame jumps the shoulder 23 deg (1322 deg/s)").
- **Problem:** `HitStop.stopAt` holds AtTouch shots on the touch frame (new in 784bba1); when the hold releases, the pose catches up to where the clock now is in one frame. The guard (human, Dec 5: never "a joint snapping more than 12° a frame", read as 720°/s since A-229) is broken on every held block touch.
- **Fix:** on release, rate-limit the catch-up (each joint ≤ 720°/s from the held pose toward the live one, the same `stepLimit` the receive uses) instead of jumping to the clock's pose; or advance the shot's clock during the hold so there's nothing to catch up. Keep the 3-frame hold on the touch.
- **Rows:** BlockDrive: the release frame and the next 6 at 30 / 60 / 144, every joint ≤ 720°/s (rates in °/s so the three agree); mutant: the instant catch-up fails. Check every other AtTouch shot that uses `HitStop.stopAt` the same way (spike / receive / set if any) and add them to the row. Client pose only; hash unchanged.

> **R-228 — CLOSED 5:00 PM PST Dec 7 (A 008c30a; CI green). Original text below, verbatim except the Status line.**

### R-228 — minor (review of A-239 @ d440d43, 2:57 PM PST Dec 7 live check-in; class F (≤ 720°/s, T-214 / A-229); Coder A, spike-landing unfold) — the tap spike's fitted landing unfold turns the knees ≈ 1900°/s at 144 fps (pre-existing; A found it)
- **Status:** **CLOSED 5:00 PM PST Dec 7** (A 008c30a; CI green): Spike keys SpikeTuckHold / SpikeFollow Linear, `Anim.SpikeUnfoldRate` 690, pure `PoseMath.paceUnfold`; SpikeFit sweep h 7 / 9 / 13 / 14.8 × 30 / 60 / 144: worst **630°/s** (was ≈ 1900 on a tap, 1337–2025 on every apex); old-unfold mutant 2431; A-239 sweep still +0.077. Q-188 (the wind-up and tuck fling, 2300–4800°/s) → A-241. Was: OPEN.
- **Found by:** A's A-239 commit message ("Finding: tap spike's fitted unfold knees ~1900 deg/s at 144 (pre-existing)").
- **Problem:** the human's guard (no joint faster than 12° a 60 fps frame = 720°/s) is broken on every tap spike's landing unfold; at 144 fps the per-frame step is small, so it doesn't look like a snap there, but the rate is 2.6× the bar and at 30 / 60 fps it is.
- **Fix:** cap the unfold's leg joints at 720°/s (the shared `stepLimit` / `HitStop.limitJoint` path), or spread the unfold over the time the rate needs, keeping A-239's toe clearance (sole ≥ floor − 0.02 at every phase).
- **Rows:** SpikeFit: the tap spike (h 7 / 9) unfold at 30 / 60 / 144, every leg joint ≤ 720°/s, the touchdown-phase sweep still ≥ floor − 0.02; mutant: the uncapped unfold fails. Client pose only; hash unchanged.

> **R-229 — CLOSED 5:22 PM PST Dec 7 (A 2790e24; CI green). Original text below, verbatim except the Status line.**

### R-229 — minor (review of T-211 part A slice 1 @ 8cee00a, 4:01 PM PST Dec 7 live check-in; class "limb through the floor" (human Dec 5 guards; A-239); Coder A, the approach's heel plant) — the heel plant's heel corner sits 0.41 below the floor (S4; pre-existing, A found it)
- **Status:** **CLOSED 5:22 PM PST Dec 7** (A 2790e24; CI green): `PoseMath.approachHeelPlant` pivots on the heel (the turn relative to the level foot, the level roll kept, the right leg re-solved by legIK); heel corner worst **0.013** below the level sole over a 1 ms sweep and 30 / 60 / 144 (was 0.322, −0.41 in FK); `HeelRelease` 0.05 → 0.07 (30 fps ankle 866 → 616°/s); ApproachStep row 4 + 2 mutants. Was: OPEN, Coder A.
- **Found by:** A's 8cee00a commit message ("Finding: the heel plant's heel corner -0.41 below the floor (S4, unchanged)").
- **Problem:** a foot part through the floor is the same class A-239 just fixed for the toes at touchdown; 0.41 is visible from the gameplay camera on every approach.
- **Fix:** the heel plant's ankle / foot pitch so the heel corner rests on the floor (≥ floor − 0.02) at every phase of S4, keeping the plant's timing and ≤ 720°/s; the sole contact from part C's refit unchanged.
- **Rows:** ApproachStep: heel corner and sole ≥ floor − 0.02 over the S4 phase sweep at 30 / 60 / 144; mutant: today's pitch fails. Client pose only; hash unchanged.

> **R-230 — CLOSED 7:54 PM PST Dec 7 (B 20180b1; CI green). Original text below, verbatim except the Status line.**

### R-230 — minor (review of T-236 part B @ 6e57051, 6:10 PM PST Dec 7 scheduled run; class D + the input-timing / state-gap audit: the aim-commit gate around the set touch; Coder B, BotDriver.commitAim) — the new called-attack gate has no row and no mutant, and re-writes `BotBrain.callHolds` inline
- **Status:** **CLOSED 7:54 PM PST Dec 7** (B 20180b1; CI green): `commitAim`'s gate uses `BotBrain.callHolds`; BotDriver row: a called Quick (flight 0.144 s) stepped through the set touch at −3..+3 frames, 30 / 60 / 144 × 2 phases: never committed on the pass, committed on the first set frame; off-call set → replan commits that frame; 2 mutants caught. Hash unchanged. Was: OPEN, Coder B.
- **Found by:** the T-236 part B diff. `BotDriver.luau:780–789` (new) returns early while a called attack's live ball at `contactAt` is more than
  `Bot.CallKeep` from `task.callBall`. It replaces the aim-lead floor that `calledPlan` used to guarantee "the aim is never committed on the pass",
  so it now carries that guarantee for every called attack (all tempos, not only the Quick). Nothing in the diff tests it: `QuickLaunch`,
  `SetterCall` and `SetCall` check the contact time and the charge; the MatchSim row (13 Quicks at the point) would pass with the gate removed as
  long as the aim committed on the pass happened to be close. Class D: the gate is a state the bot sits in (aim not committed) and needs its exits shown.
- **The state transitions it depends on:** the set touch (live ball: pass → set), the real-set replan (`BotBrain.luau` ≈ 5923: `callHolds` false →
  a new task without `callBall`), and `contactAt` passing `g`.
- **Fix:**
  1. Use the existing predicate instead of a copy: `if task.callBall and (task.contactAt :: number) > g and not BotBrain.callHolds(task, traj, g) then return false end`
     (same result today; one definition of "the call still holds", so a later change to `callHolds` can't leave the gate behind).
  2. A pure table row in `tests/BotDriver.spec` (or `SetterCall.spec`) on one called Quick scene, stepping the set touch at frame offsets −3 … +3
     (60 fps; plus 30 / 144 for class F): before the touch (live ball = the pass) the aim is **not** committed; on the first frame whose live ball is
     the set and within `CallKeep` it **is** committed (same frame, no extra frame of delay); a set that misses by > `CallKeep` → the replan replaces
     the task (no `callBall`) and the aim commits on the new plan; if no replan comes, the aim commits at `contactAt` (the gate's exit) rather than never.
  3. Mutant: the gate removed → the "not committed on the pass" row fails. Report it in STATUS like the T-236 mutants.
- **Hash:** unchanged (bots-only default never makes a called attack; it is the human's call path).

### R-231 — minor (review of T-211 part A slice 3 @ c9bbc21, 6:26 PM PST Dec 7 live check-in; class "limb through the floor" + F, live vs offline; Coder A, the run → charge catch-up) — offline the soles never dip (0.000) but live in Studio the left sole still reads −0.06 … −0.10 and the catch-up 715–737°/s after the switch frame; the hip bob costs up to 15.9 studs/s of LowerTorso
- **Status:** **FIXED IN CODE for the catch-up** (A 1a29887, 11:03 PM PST Dec 7: live switch = the rows, 720.00°/s, deficit 0.000, a captured-live-frame row + mutant); **the remaining sole depth is the JumpCharge pose's own (−0.09 under the floor top, standing) → Q-192 → A-247 (FloorGuard on the charge hold)**. Closes when A-247 lands and CI is green. **A-247 IN CODE 12:43 AM PST Dec 8** (A 49d34c4: FloorGuard on the grounded charge hold, soles ≥ rest − SwingClear by a Root raise ≤ 0.072, blend-out without a drop; FloorGuard rows 8–10 + mutants; ApproachCatchUp 2 / 3 at −0.02): closes on green CI.
- **Found by:** A's own c9bbc21 message (Studio live numbers vs the ApproachCatchUp rows).
- **Problem:** the rows drive the catch-up from recorded run poses; live, Animate's run pose on the switch frame differs (or the floor guard reads the Root a frame late), so the bars the rows prove (sole ≥ floor − 0.02, ≤ 720°/s) are not what the human sees. 737 is 2 % over; −0.10 is 5× the floor bar.
- **Fix:** find the live / offline difference (which frame's drawn pose `st.drawn` holds when FloorGuard reads it; Animate's own foot plant), make the live path match the rows, and add a row driven by a captured live switch frame (the Studio trace) so it stays matched. If the hip bob shows in the gameplay camera strip, cap the Root rise rate too.
- **Rows / Studio:** the live switch at 3 run phases in the flip session's strip: sole ≥ floor − 0.02, ≤ 720°/s; the new captured-frame row + mutant. Client pose only; hash unchanged.
- **CLOSED 1:06 AM PST Dec 8** (CI green on 49d34c4: A-247 + the 1a29887 catch-up).

### R-232 — minor (review of A-246 @ db716d4, 12:03 AM PST Dec 8 live check-in; class "joint rate > 12° a 60-fps frame" (human rule, JOINT LIMITS), pre-existing; Coder A) — the spike Landing one-shot's first key turns the knees ≈ 840–870°/s from the touchdown pose
- **Status:** **FIXED IN CODE 1:38 AM PST Dec 8** (A 95b42ad: Landing's first key Linear, key 0.12, Duration 0.41; SpikeFit R-232 row from the touchdown pose with A-246's leftover at h 7 / 9 / 13 / 14.8 × LandScale: every joint ≤ 720, worst 526; QuadOut mutant fails at 704–763). Closes on green CI.
- **Found by:** A's own db716d4 STATUS ("Landing's first key from the touchdown pose … 864, 870 / 858 … ~840 with the knees' Ends 0.16; pre-existing, Landing's own keys; flagged, no fix").
- **Problem:** the human's standing rule is ≤ 12° a 60-fps frame for every joint, with exactly one named exception (the spike's wind-up and tuck, A-243). The landing is not in it. A-246 also widened A-157's touchdown sub-check (knees vs the hold) from 5 to **12** because the paced settle leaves the knees 7.1 / 7.3 off on the taps; that is acceptable **only** because the leftover rides into Landing — so Landing itself must carry it at ≤ 720°/s.
- **Fix:** pace Landing's first segment from the drawn touchdown pose (Ends / a Linear first segment / a longer first key, as R-226 did for BlockLanding), ≤ 720°/s on every joint at 30 / 60 / 144 for h 7 / 9 / 13 / 14.8 taps and full jumps, the tap's A-246 leftover included. Real technique stays: knees bend on landing, not a snap.
- **Rows:** the continuous-rate row (1/1200 s) over touchdown → Landing's second key, every joint ≤ 720 (0 over), with A-246's leftover as the start pose; a mutant (today's first key) at ≈ 840. Client pose only; hash unchanged.
- **CLOSED 2:04 AM PST Dec 8** (CI green on 95b42ad).

### R-233 — minor (review of T-184 part A slice 1 @ 7a8558c, 2:37 AM PST Dec 8 live check-in; class "joint rate > 12° a 60-fps frame" (human rule), live vs offline, pre-existing; Coder A) — on the touchdown frame of every jump the foot snaps 679–1666°/s against the lower leg
- **Status:** **FIXED IN CODE 4:51 AM PST Dec 8** (A ae2e139: the touchdown flatten counts down to the Humanoid's grounded flag, one frame early, whole on the last airborne frame; live touchdown frame 24–78°/s, was 679–2934; rows replay captured Studio touchdowns, worst 503; old-clock mutant 938 / 2485). Closes on green CI.
- **Found by:** A's own 7a8558c STATUS ("on the touchdown frame itself the foot vs the lower leg turns 679–1666 deg/s (RightFoot); FloorGuard flatten meeting the floor; A-239's offline row holds ankles ≤ 720 over the touchdown phase sweep, so live differs").
- **Problem:** every landing (plain jumps and spikes) has a one-frame foot snap up to 1666°/s (≈ 28° in a 60-fps frame). The rule is ≤ 12° a frame for every joint (one named exception: the spike's wind-up + tuck). It's the same live-vs-offline pattern as R-231: the rows pass, the drawn game doesn't.
- **Fix:** find what the live touchdown frame does that the offline sweep doesn't (the FloorGuard flatten switching on at the grounded flag vs the drawn foot height, the Landing one-shot's `@from` = st.output, the order of FloorGuard vs the Landing blend), make the live path match, and add a row driven by captured live touchdown frames (as ApproachCatchUp row 3 did) so it stays matched. Real technique: the foot rolls heel-to-toe / flattens over 2–4 frames, never snaps.
- **Rows / Studio:** the captured-frame row at 30 / 60 / 144 (≤ 720 on the ankles over the touchdown → +0.1 s), a mutant (today's flatten) at ≈ 1666; a live recheck of 5 plain jumps + 5 spikes. Client pose only; hash unchanged.
- **CLOSED 5:23 AM PST Dec 8** (CI green on fa01931, which covers ae2e139).

### R-234 — **blocker** (red main; review of T-240 part 2 @ c567a26, 6:41 AM PST Dec 8 live check-in; Coder C) — CI `selftest` fails since c567a26: `test_settings_hooks_anchored` rejects the new lane-event hook commands
- **Status:** OPEN, **Coder C, first** (before T-253 part C: a red main is the blocker of the coder who caused it, CLAUDE.md).
- **Found by:** CI on a74a5ad (run 48078651448, job 147520361674): `FAIL: test_settings_hooks_anchored … AssertionError: hook command falls back to the git top level: [ -n "${NET_LANE:-}" ] || exit 0; . "${CLAUDE_PROJECT_DIR:-.}/tools/githooks/lane-event.sh"`. selftest is red on c567a26, 3130f91, f72705b, 8aa6682 (green on 6eb9376, the commit before). slow-tests / checks / lint are green.
- **Problem:** the six lane-event hook commands in `.claude/settings.json` (lines ≈ 73–133) use `${CLAUDE_PROJECT_DIR:-.}`, which the R-196 anchoring row forbids (a `cd` into a subfolder would run the wrong file or none). `check_all` passed locally because it doesn't run `tools/test_coord_lint.py` (say if that is so; then add it, or note it).
- **Fix:** write the lane-event commands in the anchored form the row accepts (as the commit-guard / coord-lint hooks do, or whatever form `row_hooks_anchored` passes), keep them async and `NET_LANE`-gated, extend `HOOK_MUTANTS` with a lane-event mutant so the row keeps catching it, and run `python3 tools/test_coord_lint.py` before the push. Observe only (A-236); hash unchanged.
- **FIXED + CLOSED 7:37 AM PST Dec 8** (C 90b6428: the seven lane-event hook commands use the anchored form; CI selftest green on 90b6428 and 3ddd14d).

> **R-236 — CLOSED 5:1x PM PST Dec 8 (scheduled run): CI run 48199432874 on 73463c8 success, which contains A 3e18fff (and C's own re-sync in 73463c8). Original text below, verbatim.**
### R-236 — BLOCKER (red main; caused by the Architect's aafa30f, 2:5x PM PST Dec 8; any lane, C first) — `.claude/skills/vfx-flipbook` no longer matches `docs/skills/vfx-flipbook`
- **Status:** FIXED IN CODE 4:37 PM PST Dec 8 (A 3e18fff); CLOSED on the first green ci.yml run that contains it. Was: OPEN, Coder C first; whichever lane pulls first (one command, claim in CLAIMS). CI run 48185121760 on 072f315: `checks` failed on `T-191: the real repo copies match docs/skills` (the only failure; 3836 passed). The Architect added `motion_preview.py`, `check_motion.py`, `selftest_motion.py` and a SKILL.md section to `docs/skills/vfx-flipbook/` (aafa30f) and can't write `.claude/`.
- **Fix:** `lune run tools/skill_sync --fix`, then `lune run tools/check_all`; commit the `.claude/skills/vfx-flipbook` copy (no other change). Nothing in `src/` is wrong; C's T-251 slice 2 code is otherwise green on all three slow shards.

> **R-235 — CLOSED 5:1x PM PST Dec 8 (scheduled run): the three comments now say "a fraction of Block.LeanAngle within ±TouchMath.leanBound" (C bd71fd5, STATUS-C; CI green on bd71fd5 and 73463c8). Original text below, verbatim.**
### R-235 — nit (review of T-255 part C slice 3 @ 36712043, 1:0x PM PST Dec 8 scheduled run; Coder C) — three comments still say the replicated lean is −1 / 1
- **Status:** OPEN, **Coder C** (STANDBY-size; batch it with your next commit that touches these files). The slice itself is clean: the rule and numbers (600 / 25 = 24 units/s → 1.2 in 0.05 s; 30 × 0.95^60 = 1.38° at 1 s), `validLean` (NaN / ±inf refused by the comparisons), `leanAt` restarting only on a sign change, the landing / respawn exits (not airborne → `{ side = 0 }`), a freeze (dt 0 → no change), the RootReport sign-edge send, and the 13 mutants all check out.
- **Checked and accepted, no change (class K):** `NetBlockLean` now carries the fraction, so a lean kept through a fall rewrites the attribute on each accepted report (~3 ramp frames + ~30 falling frames ≈ 33 writes per leaned jump at 60 Hz, each also a replay event via `ReplayService.luau:246–249`). Rounding the shown value to 1° would only bring that to ~27, so it isn't worth a change. The attribute is draw-only: the server judges the Block with the request's own `lean`, and the history with the report's exact value.
- **Fix:** `src/shared/AnimSource.luau:29` ("the block lean side (−1 / 1, nil upright)"), `src/server/Services/RootReportService.luau:11` ("−1 / 1, nil upright"), `src/server/Services/TouchService.luau:222` ("the held side −1 / 0 / 1") → "the lean, a fraction of `Block.LeanAngle` within ±`TouchMath.leanBound` (nil / 0 upright)". No rows, no hash.

### R-237 — minor (review of T-251 slice 3 / T-256 part C item 3 @ 73463c80, 5:1x PM PST Dec 8 scheduled run; class "API fact-check": flipbook Random mode; Coder C, in T-258 part C slice 1 (claimed)) — a `Random` sheet never sets `FlipbookStartRandom` / `FlipbookFramerate`, so every particle starts on cell 1 and crossfades, it does not draw "any of the 4"
- **Status:** OPEN, **Coder C**: fold it into **T-258 part C slice 1** (item 1 already names these two properties). No hash, client only.
- **Fact (create.roblox.com/docs, "Particle emitters" → Flipbooks):** `Random` "plays frames in random order, crossfading between them" at `FlipbookFramerate` (max 30 fps; `OneShot` is the only mode that ignores the framerate and spreads the frames over the lifetime). `FlipbookStartRandom` = "each particle starts on a random frame instead of the first"; **`FlipbookFramerate` 0 with `FlipbookStartRandom` on = one static, randomly chosen frame per particle.**
- **Problem:** `Config.Anim.Fx.Sheets.Layout` gives `BlockBand` and `SetGlints` `Mode = "Random"`, and `SpikeFx.fire` (`SpikeFx.luau:322–324`) writes only `Texture` / `FlipbookLayout` / `FlipbookMode`. `makeEmitter` never sets `FlipbookStartRandom` (default off) or `FlipbookFramerate` (engine default). So on a 0.12–0.3 s particle the band / glints start on **cell 1 every time** and fade part-way toward another cell: not the 4 painted variants, and a half-blend of two cells mid-life. STATUS-C's "a Random 2x2 emitter can't pick cells per emit: both blocks draw any of the 4 bands" is therefore not what the engine does today.
- **Fix:** (1) `Sheets.Layout` entries that want one static random cell per particle carry `StartRandom = true, Framerate = 0` (SetGlints, and the v3 ink flecks: motion_v2 gives `ink` `Random` too); (2) `SpikeFxModel.sheetDraw` returns `startRandom: boolean` and `framerate: number?` (the layer's own draw: `false` / nil); (3) `SpikeFx.fire` writes `e.FlipbookStartRandom` and `e.FlipbookFramerate = NumberRange.new(fr)` **on every emit** next to the Texture (pooled rigs: a OneShot sheet after a Random one must get `FlipbookStartRandom = false`, or a OneShot particle starts mid-animation). (4) The v2 block band is `OneShot` per T-258 item 6 (already in play order), so the "cells 1–3 stuff / cell 4 soft" split question is moot once v2 is wired; drop it from the not-done list.
- **Rows:** `sheetDraw` for SetGlints → `startRandom true, framerate 0`; for SpikeStar13 → `false`; a view pin that `fire` writes `FlipbookStartRandom` per emit. Mutant: StartRandom never reset (a OneShot after a Random keeps it on) fails.
- **Architect side:** motion_v2.json's `Random` layers (ink) get `FlipbookStartRandom: true, FlipbookFramerate: 0` in the next motion_v2 edit, so spec and engine agree.
- **Checked and fine (no change):** every layer has a `Flipbook` (15 / 15), so `Enum.ParticleFlipbookLayout[draw.flipbook]` never indexes with nil; a `None` layer now gets `FlipbookMode OneShot` instead of the default `Loop`, which does nothing without a grid; `Trail.TextureMode = Stretch` is a valid `Enum.TextureMode`; `touchSheet`'s uploaded + laid-out checks keep an unuploaded sheet on the layer's own texture (never blank); remote and own views draw the same sheet (R5 holds); hash 825e222e unchanged (client only).
- **CLOSED 6:1x PM PST Dec 8 scheduled run:** fixed in C 7409b2e (T-258 part C slice 1): `SheetDraw.random`, and `SpikeFx.fire` writes `FlipbookStartRandom` and `FlipbookFramerate` (0 for a Random sheet, 1 otherwise) on every emit, so a pooled OneShot after a Random gets it off. CI run 48207617480 on 163f52e success (contains 7409b2e). The asked "StartRandom never reset" mutant wasn't added (C killed "random always false"); the write is unconditional per emit, so accepted as is. The Studio look of the static glint cells is in T-258's strip (A).


### R-240 — minor (review of T-269 slice 1 @ da0a4f1, 11:0x PM PST Dec 8 scheduled run; classes D / K + the ActionController spot-check; Coder C) — FxStage gives itself the practice ball without `SelfToss.press`'s gate, so a staged touch during a live rally or a serve hold overwrites the drawn match ball; the header says "nothing is sent to the server" but `place()` moves our character, which replicates; and a toss charge outlives its practice ball
- **Status:** OPEN, **Coder C** (small; its own commit after A-268, before T-265 C). Not a blocker for A's film: test spike's practice mode has no live match ball.
- **The rest is right** (read in full): the plan goes through the real `TouchMath` builders with error 0 / power 1; the grade passes through unchanged to `BallRenderer:PracticeTouch` (T-262 path); a JumpServe is a Spike off a `JumpToss` drawn track, so `RallyAudio.isServeTouch(kind, nil, prevKind)` makes it the jump serve, and a plain Spike comes off a Set; `StageRemote` matches `onTrajectory`'s remote branch (stage `remote`, no grade, `confirmLayers("predict")`, the public perfect flag; `stuffed` with no toucher falls back to the side's look, as live for a non-player toucher); `cameraCFrame` checked by hand (right = along × Y: flight +X → camera at +Z, level, looking at the contact; `top` with up = the flight); `schedule({0.9, 0.7}, 1.2)` = starts {0, 2.1}, contacts {0.9, 2.8}; `reset` covers the ball, effects, camera and stand-in; GameClock only (ClockLint). Roblox APIs used (`BindableFunction.OnInvoke`, `Model:PivotTo` / `GetPivot`, `Camera.Focus`, `CFrame.lookAt` with an up vector, `BasePart.AssemblyLinearVelocity`) are current and client-legal. The dummy HRP is anchored (DummyService 75), so the client-side `PivotTo` holds until the server moves it. **T-269 slice 1 code ACCEPTED** (CI success on da0a4f10).
- **Problem.**
  1. `serveIncoming` calls `BallRenderer:GivePracticeBall()` directly. The only other caller (ActionController ~1702) goes through `SelfToss.press`, which refuses while `ballLive` (the match ball's server path is in flight), `holdingServe` or `diving`. FxStage skips that: invoked during a rally, `TossPractice` replaces `drawn` (the match ball's track) with the staged incoming ball until the next server path ends the practice ("rally"); during a serve hold, `checkPractice` ends it on the next frame (`serve_given`) and the touch returns "no practice ball" after waiting the lead. Both are Studio-only and cosmetic, but A's film loop may run during a bot rally (Bots6), and the result is a ball drawn in two places with no error.
  2. FxStageController's header: "Nothing is sent to the server (the practice ball is client-only); the default hash can't move." True for the ball and the hash, but `place()` writes our `HumanoidRootPart.CFrame`, and the client owns its character's physics, so the teleport replicates: the server and, in a 2-client test, the other client see us jump to the stage spot. Harmless in Studio; the comment should say so, so nobody uses FxStage in a 2-client capture expecting a still character.
  3. (ActionController spot-check, pre-existing T-134) `st.practiceCharging` is only cleared by the LMB release or `cancelCharges`. If the practice ball goes away while the toss charge is held (a server path arrives → `endPractice("rally")`, respawn, a serve given), `GetCharge` keeps returning `"Toss"` and the HUD's charge bar keeps filling until the release (which correctly tosses nothing, InputLogic ~410). Class D: the "practice mode change" exit is missing for the charge.
- **Fix.**
  1. In `serveIncoming` (before `GivePracticeBall`): `if BallRenderer:IsMatchBallLive() then return false, 0 end`, and have `touch` / `remote` return `{ error = "match ball live" }` in that case (and `{ error = "holding the serve ball" }` when our character holds the serve ball: reuse whatever ActionController passes as `holdingServe`, or `ServeState` if that's the source). Put the refusal in `FxStageMath` as a pure `FxStageMath.refusal({ ballLive, holdingServe }) -> string?` so the spec can row it.
  2. Header: "Nothing is sent to the server through remotes; `place()` moves our character, which replicates (others see us teleport to the stage spot); the default hash can't move."
  3. `ActionController:GetCharge`: return the Toss charge only while `BallRenderer:IsPracticeHold()`; and in the per-frame step, when `st.practiceCharging` and not `IsPracticeHold()`, set `st.practiceCharging = false` (no toss; the release is already a no-op). The decision as a pure `InputLogic` helper with a table row: ball held → charging kept; ball ended at −1 / 0 / +1 frames before the release → charging false, no `PracticeToss`, charge bar off on that frame.
- **Rows:** FxStage269: `refusal` table (ball live → "match ball live"; holding serve → its reason; neither → nil) + a pin that `serveIncoming` checks it before `GivePracticeBall`; mutant: drop the check → the pin fails. InputLogic: the item 3 table at 30 / 60 / 144 fps; mutant: drop the clear → the "ball ended" rows fail.
- **Hash:** none (client presentation / input-state only).
- **CLOSED 1:0x AM PST Dec 9 scheduled run:** fixed in C 5fc57cb (CI success on 5fc57cb). Item 1: pure `FxStageMath.refusal` (live wins, then the serve hold, else nil); `refused()` reads `BallRenderer:IsMatchBallLive()` + the character's `NetServeHold`; `serveIncoming` checks before `GivePracticeBall`, `touch` / `remote` before `place()` / the stand-in move, so a refused call moves nothing. Item 2: header says `place()` replicates. Item 3: pure `InputLogic.practiceChargeLost` = charging and not `practiceHold` (env reads `BallRenderer:IsPracticeHold()`), `step` clears it on that frame with a `PracticeChargeCancel` fx (applyEffects is an if-chain, an unknown fx is a no-op), `GetCharge` returns Toss only while `IsPracticeHold()`. Rows: FxStage269 row 10 (table + pins); SelfToss R-240 item 3 at 30 / 60 / 144 fps (−1 / 0 / +1 frames + never). 4 / 4 mutants killed. State-based, so frame-rate independent (class F).

### R-239 — minor (review of A-264 item 1 @ 5bcb7c2, 10:1x PM PST Dec 8 scheduled run; Roblox fact-check + class G "published only"; Coder A) — `Jump.PhysicsStep` = 1/240 assumes the client steps the character at 240 Hz, but nothing pins the place's `Workspace.PhysicsSteppingMethod`; under Adaptive the engine may step an assembly at 120 or 60 Hz, and the apex goes short again (up to 0.31 studs)
- **Status:** **CLOSED** (2:2x AM PST Dec 9 scheduled run): A 419fe8c pins `PhysicsSteppingMethod = Fixed` in `default.project.json` + `engine-test.project.json` (Lune read of the built place = Fixed), a pin row + mutant and the 120 / 60 Hz shortfall rows (0.10 / 0.31); CI success 419fe8c. Fact-check: create.roblox.com "Adaptive timestepping" says games that need it "should use Fixed mode (240 Hz)". Still owed (tracked in T-268 item 0, not here): the human's one-click Fixed + save in the open place (HUMAN.md) and the live apex row 13.000 ± 0.005. Nit, no action needed: the pin row reads only `default.project.json`, not the engine-test mirror.
- **Was:** OPEN, Coder A (with T-268 lane A item 0, the published-conditions matrix; small).
- **The fix itself is right** (checked by hand): semi-implicit Euler (v first, then y with the new v) over a rise from v loses Σ a·h²/2 = (h/2)·Σ a·h = **v·h/2** under any piecewise-constant deceleration; raising v by a·h/2 (a = the deceleration at the launch speed: g(1 − c) inside the window, g above it) raises the continuous apex by v·h/2. At the live launch (v 50.28 < w = 1.12·196.2·0.53/2 = 58.2, so a = g(1 − c) ≈ 104) the boost is 0.217 studs/s and the loss 50.28/480 = 0.105, as you measured. Rows at 30 / 60 / 144 and the no-step mutant (12.895) are good. **A-264 item 1 ACCEPTED.**
- **The gap:** create.roblox.com "Adaptive timestepping": "By default, Roblox simulates physics at 240 Hz"; Adaptive uses solver islands at **240, 120 and 60 Hz** ("1dt / 2dt / 4dt Islands") and emphasises 60 Hz for performance. `grep PhysicsSteppingMethod` over `default.project.json`, `src`, `tools`: 0 hits, so the setting is whatever the place file holds. At h = 1/60 the loss is 50.28/120 = 0.419 and the 1/240 boost gives back 0.105: **0.31 short**; at 1/120, 0.10 short. Your Studio numbers prove 240 Hz in Studio today, not in the published game.
- **Fix:** (1) Read the place's `Workspace.PhysicsSteppingMethod` (it is not scriptable, so `execute_luau` can't read it: Studio Properties via `inspect_instance`, or the saved place). (2) Pin it to **Fixed** in `default.project.json` (`"Workspace": { "$properties": { "PhysicsSteppingMethod": "Fixed" } }`), then check `rojo build`'s place carries it (a Lune read of the built file); if Rojo can't sync it live into the open place, add one HUMAN.md line (Workspace → PhysicsSteppingMethod → Fixed, save; never publish). (3) Add the live apex to T-268 item 0's matrix (published / Team Test: one standing full jump, apex 13.000 ± 0.005). If the stepping can't be pinned, stop and ask with the numbers (a measured per-launch h is the alternative).
- **Hash:** none (client launch only; the server sim plans the continuous apex).

### R-242 — minor (review of R-241 @ f7f73b1, 2:2x AM PST Dec 9 scheduled run; class D exit paths / L; Coder B) — `startFreeze` calls `BallService:RevertTo(pressT)` before `GameClock.freeze` can refuse, so a refused freeze still undoes the net / tape / antenna event and re-broadcasts the old path with no touch on it
- **Status:** **CLOSED** (4:0x AM PST Dec 9 scheduled run, verified at 1763914a, Coder B; CI success 1763914a): `BallService:RevertTarget(t, now)` reads `BallChain.revertTarget` with no mutation; `startFreeze` reads `liveNow`, plans with `RevertTarget(pressT, liveNow)`, returns on a refused `GameClock.freeze`, and only then `RevertTo(pressT, liveNow)` (the same planned now) before `Retime`; R-242 row through a real `FreezeClock` ("overlap": bounce still live, 0 undo lines; in-row mutant; accepted case; the planned-now reason at `netTime + MaxRewind`), 3 / 3 source mutants. Read in full: `live = revertTraj` is the same object `RevertTo` makes live (`target.traj`); `RevertTarget` also skips a landed target (an older chain path is never landed, so no behaviour change).
- **Was:** OPEN, **Coder B**, small, own commit (after B2 or with it, B's choice).
- **Where:** `TechniqueService.luau` `startFreeze` (~397): `BallService:RevertTo(pressT)` is the first line; `GameClock.freeze(untilT, shift)` (~410) can still return `false` (`FreezeClock.begin`: "frozen", "bad_until" when `FreezeTime` ≤ the rewind d (a Tune value), "overlap" when the last freeze ended at this real instant). On that path `startFreeze` returns the reason, the hitter gets a refusal, and the ball is left on the reverted pre-event path (held antenna fault dropped, `prior` cut, broadcast without `requestTime`) with no Retime and no touch: the net bounce / antenna point simply never happened. Rare (the onRequest `frozen` fact is checked in the same thread just before), but it mutates the rally on a refused action, which the class-D rule forbids.
- **Fix:** split the revert into a read and a commit so nothing changes before every refusal has passed: `BallService:RevertTarget(t)` (returns `BallChain.revertTarget(current, t, GameClock.now())`, no mutation) and `BallService:RevertTo(t)` unchanged. In `startFreeze`: (1) `local target = BallService:RevertTarget(pressT)`; (2) `if not BallService:GetLiveTrajectory() then return "no_ball" end`; (3) `GameClock.freeze(...)`, return on refusal; (4) `if target then BallService:RevertTo(pressT) end` — but call it with the **same** `now` it was planned with (pass `planNow = GameClock.now()` read in step 1 into both, `RevertTo(t, planNow?)`), because after the freeze `GameClock.now()` may be shifted by `lead` and `pathIndexAt`'s grace must not change its answer; (5) `local live = BallService:GetLiveTrajectory()` and on as today.
- **Rows:** TouchMath (beside R-241's): a refused freeze ("overlap" forced through a FreezeClock with a just-ended freeze) after a net event → the live path is still the bounce, no "event undone" line, no broadcast; the accepted case unchanged. **Mutant:** RevertTo back above the freeze → the refused row fails.
- **Hash:** none (server request path).

### R-241 — minor (review of T-268 T2 @ efc95f6, 1:0x AM PST Dec 9 scheduled run; classes A / D / L on the remaining touch entry; Coder B) — the Stillpoint activation (`TouchService:CheckSpikeContact` → `TechniqueService.startFreeze` → `BallService:Retime`) still reads the live path, so a Stillpoint press made just before a net / tape / antenna event on the hitter's screen is refused while a plain spike at the same instant is accepted; and nothing confines the request view to the judging thread
- **Status:** **CLOSED** (4:0x AM PST Dec 9 scheduled run: CI success on 1763914a, a descendant of f7f73b1; the ordering follow-up R-242 closed in the same run). Was: **FIXED IN CODE** (B f7f73b1, 2:2x AM PST Dec 9 scheduled run: both items as specified; `BallChain` pure, 4 TouchMath rows + 3 source mutants, hash 80b02373 measured). CLOSE on CI success of f7f73b1 or a descendant. One ordering follow-up → **R-242**. Was: OPEN, Coder B, after K2. **T-268 T2 code ACCEPTED** (efc95f6; CI success on 5fc57cb, a descendant).
- **The rest is right** (read in full: BallService, TouchService, BallSim, the 4 TouchMath rows). `BallSim.pathIndexAt` takes path k + 1 while `t < ev` and `now − ev ≤ MaxRewind`; `rewindTime` already clamps `t ≥ now − MaxRewind`, so the grace test is implied by `t < ev` (a harmless guard) and stopping at the first failing event is right because the chain's event times are newest-first and decreasing. An older path ends at the event that replaced it (`landTime = min(plan, event)`), so a touch at or after the event on it is `no_ball`. `replacing()` runs in `setState` / `SetResolvedBlock` / `Clear`: a touch accepted on an older path logs the undo and drops a held fault; any other replacement fires the held fault first, so the rally still ends; `fault()`'s own `setState` replaces the pre-crossing state, which holds nothing. The antenna's held `Landed` fires at crossing + `LandingGrace` (0.25) = the view's `MaxRewind` (0.25); the request and `step()` are serialized, and once fired the drop is `landed` with nothing pending, so `viewed()` never reopens it. `Retime` only acts on a non-landed path, so it can't drop a held fault. Class L: two requests from before the same event: the first accepted replaces `current` with a chain-free touch state and the second is judged on it (T4's first-arrival rule, unchanged). Class K: clients see the bounce for ≤ 0.25 s, then the undoing touch arrives as an ordinary broadcast (the existing catch-up draws it); the only net-event listener is `BotService.onTaped`, and the touch broadcast supersedes it. A / E / J: judged at the rewound `t`, `GameClock` only, event times are Lua numbers. Hash 80b02373 unchanged is plausible (MatchSim doesn't use BallService). Class G owed: B's two lag rows go into A's item 0 matrix (order line A).
- **Problem.**
  1. (B's own "Not covered" note.) `CheckSpikeContact` (TouchService ~1561) calls `GetLiveTouch` and `spikeContact` → `liveBallAndSample` with no view, and `startFreeze` (TechniqueService ~397) then reads `GetLiveTrajectory()` and `Retime`s `current`. A tight set that clips the tape or bounces off the net just after the hitter's press (at one-way 0.1 s the press arrives ~0.1 s after the event) is judged on the bounce / deflection: `no_ball` or `out_of_range`. A `TouchRequest` Spike at the same instant is now accepted (T2). Same press, two verdicts; and if it were accepted, the freeze would hold the bounced ball.
  2. `viewT` is module state held across `pcall(judge, …)`. `judge` doesn't yield today (no `task.wait` / `:Wait` / `Invoke*` in TouchService; `Signal` fires listeners synchronously), but if any listener of a signal fired inside `judge` ever yields, the view leaks into `step()`: a net bounce in that window calls `setState` → `replacing()` → `viewed()` ≠ live → a false "event undone" line, and a held antenna fault is dropped (the rally never ends).
- **Fix.**
  1. `CheckSpikeContact`: after `t`, wrap its checks in `BallService:ViewAt(t)` / `pcall` / `ViewAt(nil)` exactly as `onTouchRequest` does. Add `BallService:RevertTo(t)`: if the path live at `t` (`pathIndexAt` on the chain) isn't `current`, make it `current` (its `prior` / `eventTime` cleared, the live state's held fault dropped), print `[NET] Stillpoint at t %.3f before the <net / tape event | antenna fault> at %.3f: event undone (T-268 T2)`, and broadcast; otherwise a no-op. `startFreeze` calls `BallService:RevertTo(pressT)` first, before it reads `GetLiveTrajectory()`; `Retime` then re-issues that path as today.
  2. `ViewAt(t)` also stores `viewThread = coroutine.running()` (nil with t = nil); `viewed()` and `replacing()` use the view only when `coroutine.running() == viewThread`.
- **Rows** (TouchMath.spec, beside B's T2 rows): an activation at `netTime − 0.01` arriving 0.24 s later → accepted, and after `RevertTo` the live trajectory is the pre-net path (same `p0` / `v0` / `t0`); at or after the event → judged on the bounce as today; antenna: an activation before the crossing → accepted, the held fault never fires (no `Landed`); in-row mutant: no view in `CheckSpikeContact` → `no_ball`. Item 2: a pin on the thread check, and a row where a view set by one coroutine is ignored by a replacement in another (mutant: drop the check → the false undo line / the dropped fault). Source pins: `startFreeze` calls `RevertTo` before `GetLiveTrajectory`.
- **Hash:** none expected (server request path only); measure as usual.

### R-243 — major (review of A 0bffb4c, T-268 item 0 slice 1's NEW N1; class C prediction and feedback + G latency; spot-check BallRenderer; Coder C, with the BallService payload field) — our own accepted touch that undoes a net / tape / antenna event is drawn as "another touch won" and then as a remote touch: a 14–20 stud correction and a 15–17 stud catch-up on the toucher's own screen
- **Status:** **CLOSED** (4:1x AM PST Dec 9 scheduled run, verified at 0840293d, Coder C; CI success c172bae7, a descendant; A's Studio rows PASS at 5ed0d0e8): `toPayload` sends `undoable` only for a chained net / tape / antenna path; C found the review's fix text was not enough on its own (`prior` / `eventTime` were linked AFTER `setState` broadcast) and moved the link into `setState(…, chain)` before `broadcast`, removing `chainEvent` (read: same fields, set earlier; RevertTo still cuts the chain, so its re-issue sends nil); pure `Reconcile.keepPrediction` + `SAME_TIME_EPSILON` moved; the hold log prints only when held because undoable; rows at 30 / 60 / 144, 5 mutants. A (5ed0d0e8): correction 0.000 at lag 0.2 (was 14–20), 2.2 / 2.3 at 0.25 (the MaxRewind clamp), 0 'another touch won', 0 remote catch-up, the hold line once per event; the rejected row blends from the first frame (its end-of-blend step is A's N7 → **R-248**).
- **Was:** OPEN, **Coder C** (own commit, before T-267; the server field below is part of it: B is told in its order line). Found by A in Studio at `IncomingReplicationLag` 0.2 / 0.25 in all 4 rows (`Reconcile Serve (another touch won): correction 16.2 / 17.4 / 14.4 / 20.0`, then `Remote Receive: catch-up 15.0 / 15.0 / 17.2 / 16.4`; lag 0 control 0.000). T-268 T2 (server undo) is right; the client never learned that an event can be undone.
- **Where:** `src/client/Controllers/BallRenderer.luau` `onTrajectory`, the pending branch (~627): `if not isOurAnswer and payload.t0 < p.startAt - SAME_TIME_EPSILON then return end`, then everything else is taken as the answer (`pending = nil`, blend). The server's event broadcast (net bounce / tape / antenna drop: no `requestTime`) has `t0` = the event time, which is **after** our touch's `startAt` in exactly the T2 case, so it clears our prediction; our real answer then matches no pending request and is drawn by the remote-touch branch.
- **Mechanism check (read):** `authoritative = track` is set (~535) **before** the pending branch, and `cancelPrediction` (~657, reached from `onRejected` and the `PredictionTimeout` check in `render`) blends to `authoritative`. So holding the prediction on an undoable event needs no new state: a reject or timeout already blends to the event path.
- **Fix.**
  1. **Server, one field:** `BallService.toPayload` adds `undoable = state.prior ~= nil and state.eventTime ~= nil` (true only on a path that replaced another at a net / tape / antenna event, i.e. one `BallChain.viewed` may still undo); `Types.BallTrajectoryPayload` gets `undoable: boolean?`. A touch, launch, serve, freeze drop and `RevertTo`'s re-issued path (chain cut) send nil. Server → client, so no validation beyond `== true` on the client.
  2. **Pure decision:** `Reconcile.keepPrediction(isOurAnswer: boolean, t0: number, startAt: number, undoable: boolean?): boolean` = `not isOurAnswer and (t0 < startAt - SAME_TIME_EPSILON or undoable == true)`. `onTrajectory`'s pending branch calls it in place of the inline test (move `SAME_TIME_EPSILON` with it, or pass it in). Log once per held payload: `[NET] Holding prediction over an undoable <kind> event at t0 %.3f (T-268 T2)`.
  3. **Exits (class D), all through code that already exists:** our answer arrives → `isOurAnswer` → today's blend (the held event is simply superseded); `TouchRejected` for our clientTime → `cancelPrediction` → blend to `authoritative` = the newest payload (the event path), so a rejected dig still shows the net bounce; `PredictionTimeout` → same; another player's touch (a `requestTime` that isn't ours, not undoable) → today's "another touch won" path; a second undoable payload while held (the bounce then the antenna drop) → held too, and `authoritative` is the newest; `payload == nil` / practice start / respawn → today's paths (unchanged).
- **Rows (pure, `Reconcile.spec` or the existing BallRenderer pure spec):** a table over {our answer, undoable event, not-undoable toucher-less path (launch / serve), another player's touch} × t0 at startAt − 2 / −1 / 0 / +1 / +3 frames at 30 / 60 / 144 fps (frames → seconds per fps, class F) → keep / take. Pins: an undoable event at startAt + 1 frame → keep (the N1 row); our answer → take; another player's touch at startAt + 1 frame → take ("another touch won" stays); a launch at startAt + 1 frame → take. A wiring pin: `onTrajectory` calls `Reconcile.keepPrediction`, and `toPayload` writes `undoable`. **Mutants:** (a) drop the `undoable` clause → the N1 row fails; (b) `toPayload` without the field → the wiring pin fails.
- **Studio (A, item 0's next slice, class G):** A's own repro (lag 0.2, ball (−8, 4, 0) v (15, 16, 0), receive at drawn x > −1.5) → `Reconcile Receive: correction` ≤ 3 studs (the same-lag no-event corrections were 0.6–2.8), no "another touch won", no "Remote Receive: catch-up" line, plus one rejected row (an out-of-range press just before a net bounce → the drawn ball joins the bounce within 1 frame of the `Prediction cancelled (rejected …)` line). Lag 0 control unchanged.
- **Out of scope (noted, not a finding):** other clients still see the bounce and then the remote catch-up to the pass (they get the event first); that is the ordinary remote-touch draw, bounded by `MaxRewind`.
- **Hash:** none expected (a payload field; the sim never reads it); measure as usual.

### R-244 — minor (review of T-268 B2 @ 9c8acef; class D exit paths: "dive start / end"; Coder B, with R-245 or its own small commit) — `holdRoots` lifts a diving player to his standing height for the whole freeze: `defenderHold`'s floor clamp is the standing root, but a diver's root is 0.8 studs lower
- **Status:** **CLOSED** (5:1x AM PST Dec 9 scheduled run, verified at cd34b4b8, Coder B; CI success 6419e217, a descendant): `playerDive` moved above `holdRoots`; `holdRoots` asks it at `liveNow` and clamps at the new pure `TechniqueMath.holdFloorY(standY, hip, diving)` (diving → `DiveMath.diveRootY`, 2.2 for 3 / 2); `standingY` reads `TouchMath.standingRootY`. `FreezeBodies.spec` +2 (diver 2.2 / 2.6 held, non-diver 2.4 → 3.0, in-row standing-clamp mutant, source pin). No require cycle (TechniqueMath → DiveMath → TouchMath; neither requires TechniqueMath). The live diving row stays in A's claimed R-245 session (98ac0e1).
- **Was:** OPEN, **Coder B**.
- **Where:** `TechniqueService.holdRoots` (~184): `minY = standingY(p.Character, root)` → `TechniqueMath.defenderHold(…, minY)` lifts `reported.Y` to it. A diver's client lowers HipHeight to `standingHip × Anim.DiveHipHeightScale` (0.6) for the whole dive, so his reported root sits at `DiveMath.diveRootY(standY, hip)` = 3 − 2 × 0.4 = **2.2**, not 3.0. Before B2 the server copy (2.2) was held. Now a player diving for a dig when a Stillpoint fires (a common moment: the dig the hitter is about to spike over) is anchored 0.8 studs up for 2 s (his own client snaps to the server-owned root), floats, and drops 0.8 at the unfreeze. `freezeDefenders`' dive box is unaffected (it uses `playerDive`'s own `diveRootY`), so this is a body / view error, not a coverage one.
- **Fix:** the floor clamp is the root height the player really has: `local standY, hip = standingY(p.Character, root)`; `local diving = playerDive(p, liveNow, standY, hip)` (move `playerDive` above `holdRoots`, or a forward declaration); `minY = if diving then DiveMath.diveRootY(standY, hip) else standY`.
- **Rows (`FreezeBodies.spec`):** a diver's report at y 2.2 (and 2.6, mid-fall of the lowering) → held at its reported Y, not 3.0; a non-diver's carried root at 2.4 → lifted to 3.0 (today's row stays). **Mutant:** the standing clamp for divers → the diver row fails. Source pin: `holdRoots` calls `playerDive` at `liveNow`.
- **Hash:** none (server freeze path).

### R-238 — minor (review of T-258 part C slice 2 @ 8ba9fde, 9:0x PM PST Dec 8 scheduled run; spec match vs `pass5/motion_v2.json`; Coder C, in T-258 slice 3) — the ink flecks never spin: motion_v2's `ink` (spike_perfect + stuff_block) has `RotSpeed` [−90, 90], but no layer can set `ParticleEmitter.RotSpeed` (grep `RotSpeed|RotationSpeed` in `FxMath` / `SpikeFxModel` / `SpikeFx` / Config: 0 hits), so the pooled emitters keep the default 0..0; item 5's take-off swirl (RotSpeed 90–150 °/s) needs the same field
- **Status:** **CLOSED** (5:1x AM PST Dec 9 scheduled run, item 2 verified at f1ecd6b1, Coder C, inside T-270 part C slice 2; CI success f1ecd6b1): the base `Touch.Ink` layer has `RotSpeed = { -90, 90 }` (Config ~4641) and `Look.Spike.Ink` too; row 20 reads "only the ink and the take-off swirl spin"; mutant s7 (ink RotSpeed dropped) killed. A's film pass 7 shows the ink spinning on the spike.
- **Was:** **items 1 + 3 FIXED IN CODE** (C e48e951, T-258 slice 3, CI success: `FxMath.Layer.RotSpeed`, `fire` writes `RotSpeed` on every emit, the take-off swirl 90–150, the receive 0..0). **Item 2 OPEN, Coder C:** `Ink` still has no `RotSpeed` (Config ~4121; slice 3 was claimed before this review, and its row 20 pins "no other Look has a RotSpeed"). Add `RotSpeed = { -90, 90 }` to the ink layer and change that row to "only the ink and the take-off swirl spin" (pins both); mutant: ink RotSpeed removed → fails.
- **Where:** `Config.luau` the new `Ink` layer (`Rotation = { -20, 20 }`, no RotSpeed) and `Sheets.Look.Block.Ink`; `SpikeFx.luau` `place()` sets `Rotation` per emit but never `RotSpeed`.
- **Why it matters:** the static Random splat (one cell per particle) is right, but motion_v2's flecks tumble while they fly 5–10 studs/s; without spin they read as stamped decals. Small, but it is the spec the previews show, and slice 3 needs the same plumbing anyway.
- **Fix:** (1) an optional layer field `RotSpeed = { min, max }` (degrees per second; nil = { 0, 0 }), read like `Rotation` through `FxMath` / `SpikeFxModel.Props` (`rotSpeed: { number }`), and `SpikeFx.place` sets `em.RotSpeed = NumberRange.new(min, max)` **on every emit** (pooled emitters are shared across layers, so a layer without the field must write 0..0, never inherit the last one; same rule as R-237's per-emit flipbook props). (2) `Ink.RotSpeed = { -90, 90 }`; `Look.Block.Ink` inherits it. (3) The receive ring stays 0..0 (the item 4 rule: the quad never spins) and item 5's take-off swirl uses `{ 90, 150 }` with a random sign per emit if motion_v2's take-off layer says so (else positive). `ParticleEmitter.RotSpeed` is a `NumberRange` in degrees per second (create.roblox.com/docs `ParticleEmitter.RotSpeed`).
- **Rows:** the per-touch table pins `rotSpeed` (ink −90..90 own spike perfect + stuff own / remote; receive swirl 0..0; every other touch layer 0..0); a pool row: an ink emit then a receive emit on the same pooled emitter leaves the receive at 0..0. **Mutant:** drop the per-emit 0..0 reset → the pool row fails.

### R-249 — minor (spot-check **ServeService** this run, 4:1x AM PST Dec 9 scheduled run; class A time base + K replication order; Coder B, after R-244, on R-245's shared airborne rule) — the serve toss's ground check is judged at receipt (`RootAt(player, now())` + the server's Humanoid state), not at the press, so a toss pressed on the ground and followed by a jump within about one uplink is refused `toss_not_grounded` after the tosser's client already drew it
- **Status:** **CLOSED** (6:1x AM PST Dec 9 scheduled run, verified at fdcc83bf, Coder B; CI success 2e5865db, a descendant; A's Studio rows 0aa1ea74 PASS). `t0 = TouchMath.tossStart(clientTime, t, MaxRewind)` now runs before the check (bots `t`); `groundedRoot(player, t0)` takes the press sample from `RootAt` + `FlagsAt` at `t0` (nil flag → the Humanoid state) with a ray from that root, then today's receipt check and retry unchanged; the standing Y comes from whichever sample passed. Pure `TouchMath.serveTossGroundedAt` + `tests/TossPress.spec` (81 jump-after rows, 27 airborne rows, the touchdown retry, the nil / failing press = today, wiring pins; 6 / 6 source mutants). Class A / K checked by hand: a retry recomputes `t0` from the same clamped `clientTime`, so the press sample is the same instant on every retry. A's rows: lag 0 / 0.1 / 0.2 × Jump 1 / 3 / 6 frames → `grounded=press`, correction 0.000; in Play Solo the server's Humanoid never read `Jumping` before the toss arrived, so there is no Studio "before" (the offline rows carry the refused case). Hash 80b02373 unchanged (measured).
- **Was:** OPEN, **Coder B** (small, own commit or with R-245 / R-244).
- **Where:** `src/server/Services/ServeService.luau` `groundedRoot` (~86–122): `RootReportService:RootAt(player, now())` and `PlayerStateService:IsGroundedState(humanoid:GetState())`; `onToss` (~243) checks at `t = now()` and only afterwards computes the press time `t0 = TouchMath.tossStart(clientTime, t, Config.Net.MaxRewind)` (~294) that the toss path is built from.
- **Scenario:** one-way 0.1 s. The player holds the ball, presses the toss (his client is grounded, predicts the toss and draws it) and presses Jump 3–6 frames later (a jump float, or an early jump-serve approach). At receipt the server's Humanoid state already reads `Jumping` (it replicates ahead of the interpolated root: R-245's evidence, ~0.2 s early) and the newest report carried to `now()` is above the ray's reach, so `TouchMath.serveTossGrounded` fails both its `state` and `ray` checks. `serveTossGroundRetry` (`Serve.TossLandBuffer` 0.12) re-checks for 0.12 s while he is still rising, then `toss_not_grounded`: the prediction is cancelled and the toss he saw vanishes. `TossLandBuffer` covers the opposite case (pressed just before touchdown), not this one. Every other class is clean here: payload type / finite / kind checks, rate limit (receipt time is right for a rate limit), `ServeHold.resume` after a leave (R-214), `ClearAll` during a wait (the re-check refuses `toss_not_holding`), one ball (R-059), the fault drop at `min(at, now())`, `GameClock` only.
- **Fix: judge the press first, then fall back to today's check (never stricter than today).**
  1. Compute `t0 = TouchMath.tossStart(clientTime, t, Config.Net.MaxRewind)` before the ground check (bots: `t0 = t`, unchanged).
  2. `groundedRoot(player, t0)`: for a human with reports, `reported = RootReportService:RootAt(player, t0)` and `stateGrounded = not airborne` from `RootReportService:FlagsAt(player, t0)` (the report's own flag, taken at the same client instant as its root: R-245's rule; nil → the Humanoid state as today). If that passes, `how = "press"` and the standing Y comes from that ray.
  3. If it fails, run today's receipt check (`now()`, Humanoid state, the retry) unchanged.
- **Rows (a pure helper beside `serveTossGrounded`, e.g. `TouchMath.serveTossGroundedAt(pressFlags, pressGap, receiptState, receiptGap, …)`):** press grounded + Jump 1 / 3 / 6 frames later × uplink 0.05 / 0.1 / 0.2 × 30 / 60 / 144 fps → accepted, `how = "press"`; airborne at the press and at receipt → refused as today; pressed 2 frames before touchdown → today's retry still accepts; no reports (nil flags) → today's path exactly. **Mutant:** the check at `now()` only → the jump-after rows fail. **Wiring pin:** `groundedRoot` reads `FlagsAt` / `RootAt` at the `tossStart` time, and the receipt check still runs after it.
- **Studio (A, item 0, class G):** at `IncomingReplicationLag` 0.1 and 0.2, a floater toss then Jump 3 frames later: the toss stands (no `toss_not_grounded`, the log says `grounded=press`); the lag-0 control unchanged.
- **Hash:** none expected (bots unchanged; MatchSim has no human toss); measure as usual.

### R-247 — major (review of A 5ed0d0e8, T-270 part C slice 1's floor-camera check, A's NEW N6; class "sim ≠ game": the stage doesn't stage a real touch; Coder C, own commit right after the claimed T-270 slice 2, before slice 3) — FxStage's staged Spike and JumpServe are planned into the net, so every staged spike / jump-serve film since T-269 shows the ball bouncing back off the net after the contact, and the floor camera never sees a spike come at it
- **Status:** **CLOSED** (6:1x AM PST Dec 9 scheduled run, verified at 70681456, Coder C; CI success 2e5865db, a descendant; A's Studio rows 272d9580 PASS). Spike contact 13.0 / `from` +3.5, aim kept: my recomputation 13 − 67.1 × 0.01476 − ½ × 196.2 × 0.01476² = **11.99** at x = 0 vs the 11.84 bar (C 12.00, A 12.01). **JumpServe contact 18 accepted over my proposed 14:** C's grid shows no aim at 14 both clears the bar and lands in (−0.05 crosses 11.54, −0.04 lands 61.9 > halfLength 61); 18 keeps the aim, crosses at 13.41, lands x 51, and is the real full-jump contact (`fullHitY` 18.75). `FxStageMath.netWarning` (antenna, then net, then tape) printed once per touch / remote; row 13 covers 38 plans + the forced steep / wide warnings; 2 / 2 mutants. A's rows: every grade crosses above the bar, lands IN, 0 net lines in 13 touches; `camera floor` sees the Spike come head-on and pass the lens (0.65 past at 0.2 s) and the JumpServe (6.8 past at 0.6 s); side30 post-contact takes re-filmed with `qa.py net` PASS. **Still owed (moved to T-270's film list):** the real-time trail take (MCP video capture refused: drive C: full, HUMAN.md). C's new N9 (the staged Block stuff into the net) → **R-250**.
- **Was:** OPEN, **Coder C** (A re-films).
- **Evidence (A 5ed0d0e8) and my recomputation:** Spike contact (−2.2, 9.5, 0), v0 (149.1, −67.1, 22.4): x = 0 at t = 2.2 / 149.1 = 0.0148 s, y = 9.5 − 67.1 × 0.0148 − (gravity term < 0.03) ≈ **8.51** (A: 8.50, `netPos` (0, 8.50, 0.33)). The ball centre must pass at ≥ `Court.NetHeight` 10.4 + `Ball.Diameter` / 2 0.9375 = **11.34**: short by 2.8 studs. JumpServe: contact y 10 at x −30.2, aim y −0.12 → y **5.41** at the net. Any contact below 11.34 with a downward aim hits the net, so the contact must go up; a flatter aim alone can't fix it. A's Feint passes (it arcs up).
- **Where:** `src/shared/FxStageMath.luau` `LAYOUT.Spike` (~79–85) and `LAYOUT.JumpServe` (~86–92); `FxStageController` puts the floor camera on `p.outgoing`, which ignores the net.
- **Why major:** "VFX DONE = SEEN IN THE REAL GAME" and "square to the hit" (TASKS header). Every trail, post-contact layer and head-on view filmed through FxStage on a spike or jump serve has followed a net bounce, not a real flight, so those clips don't show what a player sees. The contact burst itself is unaffected.
- **Fix:**
  1. **Spike:** contact y **13.0** (proposal: with the aim kept, y ≈ 11.97 at x = 0, 0.63 over the bar); `from` raised by 3.5 so the Set incoming still meets it in `flight` 0.9. If the row below fails with the aim kept, flatten the aim's y in 0.01 steps until it passes.
  2. **JumpServe:** contact y **14.0** (`from` raised with it), aim y searched upward from −0.12 in 0.01 steps to the steepest aim that passes the row. (The real full-jump contact is `BotBrain.fullHitY()`, 18.75 at today's Config; the stage stands the toucher on the floor, so a lower contact is fine as long as the path is real.)
  3. **Overrides can still plan into the net** (`from` / `aim` passed to `touch`): `FxStageController` prints once per touch `[NET] FxStage <kind>: the outgoing path hits the net / tape / antenna at (x, y, z)` when `BallSim.plan(p.outgoing)` has `netPos` / `tapePos` / `faultPos`, so A sees it before filming.
- **Rows (`FxStageMath` spec):** every kind in `KINDS` × each of its grades × side A and the remote mirror: `BallSim.plan(outgoing)` has no `netPos` / `tapePos` / `faultPos`; the crossing kinds (Spike, JumpServe, FloatServe, Feint) land IN on the far side (Court) and pass x = 0 at ≥ NetHeight + Diameter / 2 + 0.5; Set, Receive, Dig and Dive only need the three fields empty (whether a pass crosses is not asserted); Block asserts its intended side for stuff / soft instead. **Mutants:** the old Spike contact (9.5) and the old JumpServe layout each fail a row.
- **Studio (A):** `camera floor` on the staged Spike: the ball comes head-on and passes the lens (the Feint bar), then re-film the spike and jump-serve takes whose trail / post-contact layers were judged on the bounce (in the next film pass, with T-270 slice 2's clips).
- **Hash:** none (FxStage is Studio-only client debug, DebugGate).

### R-245 — major (review of A bf45ce0, T-268 item 0 slice 2's NEW N2; spot-check **TouchService** this run; class K replication order + F frame rate; Coder B, next in its T-268 list after K3) — the jump-serve foot fault is judged on two different take-off X's: the server's history flips to "airborne" on the Humanoid state ~0.2 s before its interpolated root rises (~1.2 studs early), the client's on `FloorMaterial` 2–3 frames after launch (~0.25 studs late), so they disagree near the baseline
- **Status:** **CLOSED** (6:1x AM PST Dec 9 scheduled run: A's Studio rows fc0caadd on top of B cd34b4b8). Server report X = the true last-grounded frame (≤ 0.005) in all 9 runs; the history fallback within 0.26 of it (inside `TakeoffTrust` 1.0, so the report X was used every time); the legal take-offs −61.09 / −61.08 / −61.33 serve on both sides with 0.000 correction and no toast (was a wrong "Foot fault" + 6.7 studs); deep faults agree. The take-offs 0.06–0.16 inside are predicted as the serve by design (item 4's margin) and snap 10.4 studs at lag 0 but **42.6 / 45.2 at lag 0.1** (A's NEW N9) → **A-280** (B: `FootFaultPredictMargin` 0.3 → 0.05, now that both sides read the same X).
- **Earlier status:** **FIXED IN CODE** (5:1x AM PST Dec 9 scheduled run: B cd34b4b8, CI success 6419e217, a descendant). **Close after A's Studio rows** (claimed 98ac0e1: the three take-off runs at lag 0 / 0.1, client prediction == server verdict, no toast on the legal run, correction ≤ 1 stud, the `Jump serve take-off X` log). Verified: client carry on `TouchMath.airborneState` read with the same frame's root (RootReportController sends the same rule); `HistoryStamp.groundedXAt` (NaN / inf `t`, stale past the newest, before the oldest, a gap > `fresh` after `t` or in the walk back, a flagless report → nil); `record()` humans by `carryTakeoffX` on the server Humanoid's HipHeight (the client's dive lowering does not replicate, so the line is the standing one; a dive is under it, never "airborne"), bots on their flag (hash 80b02373 unchanged); the jump-serve check at the rewound `t`, report within `TakeoffTrust` else history; `predictJumpServeFault` only in the JumpToss branch of `servePrediction` (floater unchanged); 3 Config keys + TuneList bounds; 11 / 11 source mutants. **Frame-order check (class F, done by hand, no finding):** BindToRenderStep runs before the frame's physics step and the Humanoid flips to `Jumping` inside the physics step that launches, so the last RenderStep that reads "grounded" sees the root where that physics step starts, i.e. the take-off point (the same holds for the last grounded Heartbeat report, sent after the step before the launch). So the client carry and the report path are not one frame lenient at 30 fps; A's lag-0 rows confirm it in Studio. The 1-stud trust is the designed exploit bound (anti-exploit stays deferred by scope).
- **Was:** OPEN, **Coder B** (one commit: the shared helpers and both callers, so client and server change together).
- **Evidence (A bf45ce0, lag 0, per-frame traces both sides):** run 1 launch −60.76 (0.24 inside: a fault) → client `Foot fault predicted`, server **accepted**, correction 6.75; run 2 launch −61.03 (legal) → client **`Foot fault predicted`**, server accepted, correction 6.68; run 3 launch −59.51 → both fault. Server `Jumping` at root x −62.28 y 2.95 while the replicated root rose from x −61.09.
- **Confirmed in code (spot-check):** `TouchService.record()` (~404–426) carries `groundedX` with `airborne = not stateGrounded or not floorGrounded`, where `stateGrounded = PlayerStateService:IsGroundedState(humanoid:GetState())`. A client-owned character's Humanoid state replicates without the root CFrame's interpolation delay, so the flag and the position come from two different moments (class K: two channels, no order). `ActionController` (~1367) carries `lastGroundedX` on `humanoid.FloorMaterial ~= Air`, which keeps the floor 2–3 frames after the launch. `TouchMath.jumpServeFootFault(lastGroundedX, side)` (~2245) is right; its input is wrong on both sides.
- **Fix: judge the take-off on a root and an airborne flag taken at the SAME instant, on both sides.**
  1. **Client (`ActionController` ~1367):** the carry's `airborne` becomes the R-073 rule RootReportController already sends (Humanoid `Jumping` / `Freefall`, **or** `FloorMaterial == Air`), read with the same frame's root. On the client the state flips on the launch frame (A's traces), so `lastGroundedX` = the last pre-launch frame's X (run 2: −61.10, legal), not 2–3 frames into the flight. Move `RootReportController.airborneState` into a shared pure helper (`TouchMath.airborneState(state, floorIsAir)`) so both read one rule.
  2. **Server, primary: the player's own RootReport stream.** Reports already carry `root` and `airborne` from the same client instant (R-073), stamped `clientTime`, plus an edge report on the take-off. New `HistoryStamp.groundedXAt(state, t, limits)` = the root X of the newest accepted report at or before `t` whose `airborne` is false (nil if none fresh: `limits.fresh` from the newest report, as `flagsAt`); `RootReportService:GroundedXAt(p, t)`. The jump-serve check (`TouchService` ~1145) uses it at the rewound `t`.
  3. **Server, fallback + guard: its own history by root HEIGHT, never the Humanoid state.** `record()` stores `groundedX = TouchMath.carryTakeoffX(previous and previous.groundedX, previous and previous.cframe.Position, root.Position, standY)` for humans: `pos.Y ≤ standY + Config.Serve.TakeoffSlack` (new, **0.15** studs) → `pos.X`; else if the previous sample was at or under it → the X where the segment crosses `standY + slack` (linear, frame-rate independent, class F); else the previous value; non-finite → the previous value. The interpolated root's X and Y lag together, so the crossing is the real take-off point, only late in time. `standY` = shared `TouchMath.standingRootY(hip, rootHalf)` (TechniqueService's `standingY` calls it too). **Bots keep `bot.airborne`** (kinematic; hash unchanged); the spike check's `airborne` / `grounded` fields are untouched. The report X (2) is used only within `Config.Serve.TakeoffTrust` (new, **1.0** stud) of this history X, else the history X (a forged stream can't move a take-off back over the line; the wider anti-exploit items stay deferred by scope). Log once per jump serve: `[NET] Jump serve take-off X: report %.2f, history %.2f, used %.2f`.
  4. **Client prediction margin:** the client draws `Foot fault predicted` only when `lastGroundedX` is more than `Config.Serve.FootFaultPredictMargin` (new, **0.3** studs: one 60 Hz report at a 16 studs/s run-up plus slack) inside the line; within the margin it predicts the serve and the server's verdict decides (a fault arrives as today's reject → `cancelPrediction`). A wrong "fault" toast on a legal serve is the worse error (the ball jumps 6–7 studs onto the spike).
- **Rows (`TouchMath.spec` + `HistoryStamp` spec):** `carryTakeoffX` on synthetic run-ups at 6 and 16 studs/s from x −63 toward the net, launch as the game's jump, 3 frame phases: `|X − launchX|` ≤ **0.03 / 0.06** at 60 and 144 fps, ≤ **0.10 / 0.25** at 30 fps (my simulation of the linear crossing: 0.018 / 0.049 at 60, 0.080 / 0.212 at 30); the same samples delayed 0.15 s (interpolation) give the same X. `groundedXAt`: a 60 Hz report stream with an edge report → the last grounded report's X exactly; a dropped edge report → still the last grounded one; stale stream → nil → history. Trust: report X 1.2 off the history X → history used. A's fixtures through `jumpServeFootFault` on both paths: launch −60.76 → fault, −61.03 → legal, −59.51 → fault, −61.00 → legal (`behindBaseline`'s own rule). Client margin: 0.2 inside → serve predicted; 0.4 inside → fault predicted. **Mutants:** server history carried on a state flag that flips 0.2 s before the rise (run 1 accepted → fails); client carry on `FloorMaterial` only (run 2 faulted → fails); no crossing interpolation (misses the 0.06 bar at 16 studs/s, 60 fps); no trust guard (the forged-report row fails). Wiring pins: `record()` calls `carryTakeoffX`; the jump-serve check calls `GroundedXAt`; neither reads `GetState` for the X.
- **Studio (A, item 0):** A's three runs at lag 0 and 0.1: client prediction and server verdict agree on all three; the legal run-2 take-off draws no foot-fault toast and has correction ≤ 1 stud.
- **Hash:** expected unchanged (bots keep their flag; MatchSim has no human server); measure.

### R-253 — minor (review of A 2ee29f6a, the real-time trail take's NEW N14; class "flash safety" (the binding health floor; `docs/art/vfx/spike_v2/handoff/PROCESS.md` §5 rule 14: anything that rides the ball fades near a camera the ball flies at); Coder C, own small commit after A-281, before R-250) — the spike / jump-serve `NetSpikeTrail` (a FaceCamera `Trail` on the drawn ball, Lifetime ~0.2 s heavy) sweeps the floor camera, i.e. the receiver's view of a spike at him, as a wide violet slab for ~0.1 s after the ball passes the lens
- **Status:** **CLOSED** (1:1x PM PST Dec 9 scheduled run, verified at ed1ff82b, Coder C; CI success 60a14546; A's film rows 84d5421a PASS: Spike `floor` no slab on f3–f7 (was f5–f7), the trail at f = 0 from +0.10 to +0.34 s and back to base by +0.42 s, `qa.py net` flash PASS 6.79 %; JumpServe `floor` fades from +0.47 s, flash PASS 2.59 %; `side30` 37 frames never above base (f = 1): unchanged). The floor takes' freeze FAIL is qa's one-plate artifact (no `--plate-seq`), not the effect. Was: **IN CODE (C ed1ff82b), CI success via 60a14546** (ed1ff82b's own run was cancelled by the next push), reviewed 10:1x AM PST Dec 9 scheduled run: exactly as specified. `FxMath.trailNearFade` point-to-segment (clamped projection, degenerate segment → `a`), `span ≤ 0` guarded (TuneList allows Span 0); `trailKeep` drops by age on `GameClock.localNow`; `nearFadeDue` rebuilds on > Step or at 0 / 1; f = 1 restores the base `NumberSequence` object; buffer cleared on trail off, `clearTrail` (new path / ClearAll). Comment names T-270's ribbon. 4 / 4 mutants. Sweep: D (exits: trail off, ImpactEffects off, new path, ClearAll) clean; F rows at 30 / 60 / 144. **Known, accepted:** the buffer ages on freeze-paused `localNow` while the engine `Trail` ages segments in real time, so during a Stillpoint freeze the fade can stay low longer than the segments live: conservative (safer for flash), no change. **Closes on A's film rows below.**
- **Evidence (A 2ee29f6a, FxStage Spike / JumpServe `perfect`, `side30` + `floor`, 59.6–60 fps):** Spike `floor` f5–f7: the trail segments next to the lens fill a wide band of the screen after the ball has passed it (`coord/coder/captures/film/2026-12-09/trail/spike_floor_strip.jpg`). JumpServe `floor` head-on: a 1 px line (expected geometry). `side30`: unaffected (faint lavender streak on the serve; lost under the ink on the spike).
- **Why the ball's own distance is not enough:** N13's head glow fades by the ball's distance to the camera (`N13.luau` ~1380: `near = clamp01((camD − 3) / 6)`), but a `Trail` keeps its segments for `Lifetime` after the ball moves on: at ~150 studs/s the ball is 9 studs past the lens in 0.06 s while the segments by the lens live 0.2 s. The fade has to read the **trail's** nearest point.
- **Fix:**
  1. Pure `FxMath.trailNearFade(points: { Vector3 }, camPos: Vector3, near: number, span: number): number` = `clamp((dMin − near) / span, 0, 1)`, where `dMin` = the smallest distance from `camPos` to the polyline through `points` (point-to-segment, not just the points); an empty list → 1. New `Config.Anim.Fx.NearFade = { Near = 3, Span = 6 }` (`N13.luau`'s numbers; R-253 TUNE).
  2. `SpikeFx`: while `NetSpikeTrail` is enabled, keep the drawn ball's positions of the last `trail.Lifetime` seconds (ring buffer, one per render frame, dropped by age on `GameClock.localNow`, cleared when the trail is disabled), and each render frame set the trail's opacity × `trailNearFade(buffer, CurrentCamera.CFrame.Position, …)`: rebuild the `NumberSequence` from the base keys (`FX.Trail.Color`'s alpha column, `1 − (1 − a) × f`) only when `f` moved by > 0.02 since the last build; `f = 1` → the base sequence object itself (no per-frame allocation in the normal case).
  3. The same helper is the fade for T-270's beam ribbon when its slice lands (rule 14 covers the ribbon too); say so in the helper's comment so the ribbon slice reuses it.
- **Rows (pure, `tests/` FxMath or a new `TrailNearFade.spec`):** `f` = 0 at `dMin` ≤ 3, 1 at ≥ 9, linear between; point-to-segment (a segment passing 1 stud from the camera between two points 20 studs apart → 0); empty → 1. A frame loop at 30 / 60 / 144 fps with the FxStage `floor` geometry and the spike path (165 studs/s past the lens): `f` ≤ 0.05 on every frame where any point of the last `Lifetime` is within 3 studs, and back to 1 once the last such point is older than `Lifetime`. **Mutant:** the ball's own distance instead of the buffer's polyline → the "ball passed the lens" frames read 1 and fail.
- **Studio (A, film loop, next pass with the trail):** Spike + JumpServe `perfect` from `floor` and `side30`: the f5–f7 slab is gone on `floor` (strip), `qa.py net` flash PASS on `floor`, `side30` unchanged (f = 1 there).
- **Not in scope:** A's **N15** (the trail head sits one 60 Hz step behind the drawn ball): the attachments are parented to the drawn ball, so this is the engine's newest-point draw; no change unless the human asks (a short lead `Beam` from the ball to the trail head would close it).
- **Hash:** none (client draw).

### R-250 — minor (review of R-247 @ 70681456, C's NEW N9; class "sim ≠ game", the same as R-247; Coder C, own small commit after A-281, before the next stuff-block film) — FxStage's staged Block **stuff** is planned into the net (contact x −0.5 → crosses x = 0 at y 9.28), and the incoming spike it blocks passes through the net too, so every staged stuff film shows the ball bouncing off the net instead of dropping on the hitter's side
- **Status:** **CLOSED** (1:1x PM PST Dec 9 scheduled run, verified at 60a14546, Coder C; CI success; A's film rows 84d5421a PASS: the staged stuff crosses the net at y 12.08 incoming / 11.49 back, lands on the hitter's side at x 6.45, no net bounce; the soft's incoming crosses at 11.46 (was 9.85 through the tape) and, as the wipe path since R-252, lands out past our baseline). **Not answered by A, carried to film pass 9 (A's order line):** whether the soft stand-in (root 4.8) reads as a block jump or floats; `top` cannot show it, take it from `side30`; an N-row if it floats. Was: **IN CODE (C 60a14546), CI success**, reviewed 10:1x AM PST Dec 9 scheduled run: `BLOCK_RAISE` stuff 2.4 / soft 1.8 on the contact, the default `from` and the root together (a caller's own `from` is not raised: fine, FxStage's rows use the default). **C's deviation accepted:** the spec said soft unchanged, but its own row ("the incoming of each Block plan crosses x = 0 at ≥ 11.34") fails for soft at 9.85, so raising soft by the same search is the right reading; soft's wipe velocity is unchanged. Search table checked against my Δ ≈ 2.1 estimate (C's first clean stuff step is 2.1). 2 / 2 mutants. **A's re-film adds one look:** the soft stand-in's root is now 4.8 (1.8 off the floor): say whether it reads as a block jump or floats in a standing pose (an N-row if it floats). **Closes on A's film rows.**
- **Was:** OPEN, **Coder C** (A re-films stuff own + remote from `top` in the next film pass that includes the block).
- **Evidence:** C (STATUS-C, R-247 entry): `BallSim.plan` of `plan("Block", "stuff")` has `netPos` at y **9.28**; row 13 exempts Block (side only) and `landPos` ignores the net. The incoming Spike from (3, 11, 0) to the contact (−0.5, 9.6, 0) in 0.12 s crosses x = 0 at about y 9.8, under `Court.NetHeight` 10.4 + `Ball.Diameter` / 2 0.9375 = **11.34**, so the drawn incoming ball goes through the tape as well.
- **Where:** `src/shared/FxStageMath.luau` `LAYOUT.Block` (~133–139: `contact` (−0.5, 9.6, 0), `from` (3, 11, 0)) and the stuff root `contact.Y − BLOCK_STUFF_ROOT_DROP` (A-274, ~150–153).
- **Fix: raise the staged stuff, keep A-274's geometry.** For `grade = "stuff"` only, the contact Y and the incoming `from` Y go up by the same Δ (the root follows: `contact.Y − 1.2`, so the contact stays 1.0 above the box centre, below the wipe band, exactly as A-274 built it). Search Δ upward from 0 in 0.1 steps; take the first Δ where (a) the outgoing stuff path has no `netPos` / `tapePos` / `faultPos` and lands on the hitter's side, (b) the incoming spike passes x = 0 at ≥ 11.34, and (c) `FeedbackMath.blockOutcome` on the outgoing velocity is still `"stuff"`; then add 0.3. My estimate from C's numbers: Δ ≈ 2.1 (contact ≈ 12, root ≈ 10.8, inside the block jump). Soft is unchanged (it goes up and back over our side). If no Δ up to the full block-jump reach satisfies (c), stop and report the table in STATUS-C (do not move the stand-in across the centre line).
- **Rows (`FxStage269.spec` row 13, the Block exemption narrowed):** Block stuff and soft, own and the remote mirror: no `netPos` / `tapePos` / `faultPos` on the outgoing path; stuff lands on the hitter's side, soft on ours (as today); the incoming spike of each Block plan crosses x = 0 at ≥ 11.34; A-274's `blockOutcome` rows unchanged. **Mutant:** today's stuff layout (contact 9.6) → the stuff net row fails.
- **Studio (A):** the next film pass with the block: stuff + soft, own + remote, from `top`: the stuffed ball drops on the hitter's side with no net bounce, and `[NET] FxStage Block: … hits the net` → 0 lines.
- **Hash:** none (FxStage is Studio-only client debug, DebugGate).

### R-255 — minor (review of C 4922b1c8, T-271 item 2; class L re-entrancy (two own touches inside one round trip) + K (an echo of another kind arriving between a predict and its echo); Coder C, same commit as R-254) — any echo clears the spike's pending state, and only a Spike touch resets `lookTrail`, so an own block echo between our spike's predict and its echo makes the spike's echo play the Look a second time, and a later non-spike path can inherit a stale "Look draws the trail" flag
- **Status:** **CLOSED** (6:1x PM PST Dec 9 scheduled run): C 2b37c495 (CI success 603d1cef): `FxKitOpts.route` returns `(route, clearPending, trail)` exactly as the Fix (clear only on a Spike echo; trail false on any rows predict / remote and on a Spike rows echo, nil otherwise); `SpikeFxModel.lookTouch` applies both; `lookState` reset in ClearAll; FxKitSpike row 7 at 30 / 60 / 144 + mutants m10 / m11. No Studio row needed (pure).
- **Evidence (by reading `SpikeFx.spikeLook`):** `if imp.stage == "echo" then lookPending = nil end` runs for **every** echo, whatever its kind, before `route` is read. Sequence (legal since T-268 T6 / `TouchMath.ownRetouch`: a player may play the ball again after his own block): own Block predict → own Spike predict (Look plays, `lookPending = { look = true }`) → the Block's echo arrives (kind Block → `lookPending = nil`) → the Spike's echo: `route(…, pending = nil)` = `"play"` → **a second full Look burst** for one touch, and a second flash ask. Separately, `lookTrail` is reset only when `route == "rows"` **and** `imp.kind == "Spike"`, so after a Look spike a following JumpServe (practice reps without a ClearAll, FxStage takes) keeps `lookTrail = true` and its plain trail is suppressed.
- **Fix:** (1) clear `lookPending` only on an echo with `imp.kind == "Spike"` (the echo that answers the spike predict); an echo of any other kind leaves it. (2) `lookTrail` follows the **latest new path**: any `"play"` sets it from `looked`; any `"rows"` touch on stage `predict` or `remote`, of **any** kind, sets it false; a `"rows"` echo changes it only when its kind is Spike (a fallen-back spike's echo); a `"skip"` leaves it. Put both in the pure route helper's result (e.g. `FxKitOpts.route` returns `(route, clearPending: boolean, trail: boolean?)`) so the table can test it.
- **Rows (`FxKitSpike.spec` row 4 extended):** the sequence above at 30 / 60 / 144 fps with the Block echo 1–3 frames before the Spike echo: the Spike echo routes `"skip"`; a Spike → JumpServe practice pair: the JumpServe's trail is on; a fallen-back spike's echo → rows and `lookTrail` false. **Mutant:** today's "every echo clears" → the Block-echo row routes `"play"`.
- **Hash:** none.

### R-246 — major (review of A eb115dc, T-268 item 0 slice 3's NEW N3; class C prediction and feedback + G latency; Coder C, after B's K3 lands, in its T-268 list) — the hitter's own Stillpoint pick is not predicted: after the click the ball sits frozen for a full round trip, then the whole spike plays in ~3 frames (blend 21.6 studs at lag 0.1, 27.5 at 0.2)
- **Status (7:1x PM PST Dec 9 scheduled run, 03:1x Z Dec 10): CLOSED.** A 8fe86b5e Studio rows (ProjectNET, `studio_id` on every call, lag set on both sides): the drawn ball leaves the contact on the first frame after the click (+0.013 / +0.010 / +0.007 s) at lag 0 / 0.1 / 0.2; `Freeze released` blend **1.13 / 0.95 / 0.59** (bar ≤ 3; was 5.28 / 21.59 / 27.50); `Reconcile` correction 0.000 each; the server logs the unfreeze at the click (0.018 / 0.128 / 0.229 s before receipt); `Net.Freeze { active = false }` `endReal` = the click to 3e-5 s. Rejected pick (lag 0.2, a stale cell made with a same-frame owner `Spike.MaxSpeed` x0.25 TuneRequest): `rejected no_path` → the drawn ball at the hold (−3.00, 14.60, 0.00) on the reject frame and frozen after; re-click `sent_predicted`, accepted, correction 0.000. Every bar met. CI success 8fe86b5e. A found and fixed N17 on the way (an FxKit Look play threw on an undefined `ReduceMotion` setting and unwound the pick before `predictUnfreeze`) → **R-260**.
- **Status (9:0x AM PST Dec 9 scheduled run):** CI **success on 38dc4746** (16:18Z) → the code half is done; **closes on A's Studio rows** (the bar below), which A can run now.
- **Status (earlier):** **FIXED IN CODE @ 38dc4746 (Coder C), reviewed 8:1x AM PST Dec 9 scheduled run: matches items 1–5; CI on 38dc4746 was still running at 16:10Z, so it closes on green CI for it (or a descendant) plus A's Studio rows below.** Checked by hand: `pickStamp` (type / finite, clamp `[max(freeze start, realNow − MaxRewind), realNow]`), `FreezeClock.finishAt` (future → now, before the start → the start, past untilT → untilT), the mirror's continuity (client `now` = `real − total − (releaseAt − start)`; the attribute's `total` grows by `endReal − start`, so no step when `endReal == releaseAt`, which holds whenever uplink < MaxRewind), the raw `clientTime` echoed as `requestTime` (exact match on the client), the reject / timeout / server-first / second-click exits, `late` on the stamp or the arrival bound. Two `os.clock` uses added, both UI timers (class E OK). Known edge, no R: a server timeout that beats a predicted pick (only when the real uplink exceeds K3's grace estimate) steps the hitter's game time back by `holdUntil − click` when the attribute lands; C's "timeout over a predicted release" row pins it, and the drop path draws the ball. If the hitter clicks before the freeze attribute has replicated (class K: Net.Freeze and the attribute are separate channels), `canPredictUnfreeze` is false and the pick falls back to the old unpredicted path (safe). Was: OPEN, **Coder C** (one commit, client + the small server / clock half below, so the hitter's view never gets worse in between). **K3 landed** (B c172bae7, code ACCEPTED on CI success c172bae7: `StillpointMath.pickGrace`, `holdUntil = untilT + grace`, `GameClock.freeze(holdUntil, shift)`, timeout and `late` at `holdUntil`). **K3 did NOT add the pick's `clientTime` stamp** (B left it out, STATUS-B), so it is part of this commit: `Net.StillpointPick` payload `clientTime` = the client's `GameClock.realNow()` at the click; server: `type == "number"` and finite, then clamped to `[max(freeze start real, realNow() − Net.MaxRewind), realNow()]`; missing / non-finite → today's receipt behaviour (unfreeze at receipt). Updated 4:1x AM PST Dec 9 scheduled run (was: "Depends on K3 … build on that field").
- **Evidence (A eb115dc, Play Solo, test spike):** pick sent at +0.473 s (lag 0.2); the drawn ball held at the contact until **+0.444 s after the click**, then −1.1 → 9.3 → 18.9 (floor) in 3 frames; `Freeze released: ball blends 27.50 studs back to its path`; lag 0.1: 21.59; lag 0: 5.28. The server's spike flies 0.168 s (165 studs/s), so at one-way ≥ 0.17 s the spike is over before the hitter sees it start. Landing point always exact (no correctness issue).
- **Why it is major:** RUN.md class C: "every local-player action that moves the ball … is predicted (drawn within 1 frame) or acknowledged within 1 frame". The pick is the Stillpoint's payoff, and at any real ping the hitter never sees his own spike fly.
- **Where:** `StillpointController` (~249–263: the click sends `Net.StillpointPick` and plays the ripple; nothing moves); `TechniqueService.endFreeze` (~362: `GameClock.unfreeze()` at **receipt**, then `TouchService:StillpointSpike(…, state.gameT, target, …)`: the spike starts at the freeze's game instant, so on the server it begins at click + uplink); `GameClock.unfreeze` / `FreezeClock.finish` (end = `realNow()`).
- **Fix (the freeze's own R-038 pattern, mirrored for the release):**
  1. **Server: end the freeze at the click, not at receipt.** `GameClock.unfreeze(atReal: number?)` → `FreezeClock.finish(clock, atReal or realNow())`, with `atReal` = K3's pick `clientTime`, already validated by K3 (finite) and clamped here to `[max(freeze start real, realNow() − Net.MaxRewind), realNow()]` (class A / I). Game time then resumes from the click instant, so at receipt the spike (still `t0 = state.gameT`) is already `realNow() − atReal` along its path, exactly where the hitter's client drew it. The timeout / left / practice exits keep `unfreeze()` (= now). `Net.Freeze { active = false }` carries the end real time it used (`endReal`), so clients set their mirror to the same instant.
  2. **The spike payload names the pick:** the `StillpointSpike` trajectory broadcast carries `requestTime = the pick's clientTime` (as a touch answer does), so the hitter's `BallRenderer.onTrajectory` sees it as `isOurAnswer`.
  3. **Client: predict the release at the click.** New `GameClock.predictUnfreeze(atReal)` (FreezeMirror: the live freeze, server-owned or predicted, ends at `atReal`; `Changed(false)` fires) and `GameClock.cancelUnfreezePrediction()` (the freeze is shown again at the same held game instant: the frozen game time never moved, so nothing jumps). `StillpointController` on a sent pick: `predictUnfreeze(clickReal)` + `BallRenderer:PredictPick(path, clickReal)`, where `path` is **the same path the coverage map drew for that cell** (the T-068 shared builder the server's `StillpointSpike` runs: contact = the frozen ball, target = the cell centre, the freeze's power); it is a pending prediction like a touch's (`startAt` = the freeze game instant).
  4. **Exits (class D), each through code that exists:** accepted → our answer (`requestTime` match) supersedes the prediction (expected correction ≈ 0); `TechniqueResult` pick rejected → `cancelUnfreezePrediction()` + `cancelPrediction()` (blend to `authoritative`, the frozen ball) + today's red cell and re-click; no answer within `Ball.PredictionTimeout` → the same; the server's timeout unfreeze (`reason = "timeout"`, the drop) arriving while a pick is predicted → the drop path wins (`authoritative`), log `[NET] Pick prediction lost to the timeout`; the hitter leaves / respawns / practice mode change → the server's unfreeze takes over, prediction dropped; a second click while predicted → ignored (`StillpointMath` pick state `waiting`).
  5. **The deadline at the click (with K3; added 4:1x AM PST Dec 9).** `StillpointMath.pickReason`'s `late` = the clamped `clientTime ≥ untilT` (the countdown the hitter saw) **or** `realNow ≥ untilT + grace` (K3's arrival bound, unchanged; nil stamp → only the arrival bound, today). Client: `StillpointController.onClick` stops sending once its own `GameClock.realNow() ≥ payload.untilT` (B's K3 note: a click after the ring shows 0.0 is still sent): red cell flash + `[NET] Pick too late (countdown over)`, nothing sent, the freeze runs to the server's timeout.
- **Rows (pure):** `FreezeMirror` table: predicted release then the server's `endReal` equal → no clock step; differing by ε → a step of ε; reject → frozen again at the held game instant; a timeout unfreeze over a predicted release → the server's; each at click −3 … +3 frames around the freeze's `untilT` at 30 / 60 / 144 fps (class F). Item 5: B's `InputWindows` K3 table (click −3 … +3 frames around `untilT` × uplink 0 / 0.1 / 0.2 / 0.3 × 30 / 60 / 144) extended with the stamp: every click before `untilT` → picked, every click at / after → late on the client (not sent) and late on the server (a forged early stamp is clamped to `realNow − MaxRewind`, so it gains nothing past K3's grace); mutant: `late` on arrival only → the after-`untilT` low-lag rows are picked and fail. `FreezeClock.finish(clock, atReal)` clamps (before the freeze start → the start; in the future → now; NaN → now). `StillpointMath` / Reconcile: the predicted pick path equals the map's path for that cell (same p0 / v0 to 1e-9) and the server's builder output for the same contact / cell. **Mutants:** unfreeze at receipt again (the accepted row's correction ≈ v·d fails); no `requestTime` on the spike payload (the answer is drawn as a remote touch); reject doesn't restore the freeze (the reject row fails).
- **Studio (A, item 0, class G):** Stillpoint as hitter at `IncomingReplicationLag` 0 / 0.1 / 0.2: the drawn ball leaves the contact within 1 frame of the click; `Freeze released` blend ≤ 3 studs at every lag (was 5.3 / 21.6 / 27.5); one rejected pick (a stale map cell) → the ball back at the hold within 1 frame of the reject line, the clock frozen, re-click works.
- **Hash:** none expected (MatchSim doesn't run the human pick path); measure as usual.
