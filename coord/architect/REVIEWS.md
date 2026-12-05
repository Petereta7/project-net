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

### R-198 — major, plausible (spot-check BodyAnimator, class K replication order + the timing audit; Coder A, animation) — practice bots never play the take-off one-shot: `NetBotAir` is read on arrival, but the bot's root is drawn 1/30 s behind
- **Status:** OPEN, **Coder A**, right after T-198 part 1 (claimed), small: a Studio look first, then a pure fix. (9:30 AM PST Dec 5)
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
- **Status:** OPEN, **Coder A**, ride along with T-198 or R-198 (two lines). (9:30 AM PST Dec 5)
- **Where:** `BodyAnimator.luau` ~2262–2289. `hookCharacter` connects `humanoid.StateChanged` on every `CharacterAdded` and never disconnects it.
- **Problem:** the behaviour is safe, because the handler returns when `player.Character ~= character`. But the project doesn't set `Workspace.PlayerCharacterDestroyBehavior`, so an old character that is only parented to nil rather than destroyed keeps its Humanoid and Model alive through this connection. That leaks one character per respawn. **Check the property's exact default on create.roblox.com when you fix this;** the fix is correct either way. `HitboxEditorController` ~938 / ~949 has the same pattern with `Humanoid.Died`. Fix it there too in the same commit.
- **Fix:** keep `local hookConn: RBXScriptConnection?` at module level. At the top of `hookCharacter`, disconnect any previous `hookConn` before `hookConn = humanoid.StateChanged:Connect(...)`. Also add `player.CharacterRemoving:Connect(function() if hookConn then hookConn:Disconnect(); hookConn = nil end end)`. No row is needed (it's a view connection). Mention it in STATUS.

### R-197 — minor (found by Coder A in e107943, the T-196 Studio session; tools, lane C; class F, test validity) — a matching `SyncStamp` doesn't prove every script synced: Rojo missed one file and a Studio row ran on stale code
- **Status:** **REOPENED, part 2** (9:30 AM PST Dec 5 scheduled run). Part 1 is in code (C ffd65f3, `sync_stamp --deep`, 13 of 14 mutants killed, real snippet run on a fake tree). **Part 2, Coder C, right after T-201 (claimed), small:** the snippet misses the exact failure A hit at 9:19 (e0f94d2). Studio had **two** `Shared.FxMath` siblings, one current and one stale. `find()` uses `FindFirstChild`, which returns one of them, and the extra scan only checks `want[path]`, which is true for both. So the check prints `SYNC OK` while Play `require`s the stale copy. **Fix:** in the descendant scan, count scripts per path. For a path seen more than once, emit `duplicate <path> x<n>` (counted in `bad`), and compare **every** copy's Source against the manifest, not only the one `FindFirstChild` returns. **Row:** a fake tree with two FxMath siblings (current + stale) gives `SYNC FAIL` with a `duplicate` line, in both sibling orders. **Mutation:** dropping the count turns that row back to OK. Then A runs `--deep` at its next Studio session start, after the human deletes the stale copy (HUMAN.md, 9:19).
- **What happened:** Studio's `Shared.FxMath` was the T-194 copy (11,710 bytes, without `chargeScale` / `contactCharge`), while disk had 13,794 bytes. `SyncStamp`, `Config` and `SpikeFx` were current, so the T-145 stamp check passed. A's first Play threw `SpikeFx:238` (a nil call). A noticed, re-synced, compared every script (178, 0 differ) and redid the session. A Studio row that didn't exercise the stale file would have passed on stale code without anyone knowing.
- **Fix (C, tools / tests):** `tools/sync_stamp --deep`. It writes a manifest of every synced script (path → byte length + a cheap hash) at build time, and prints a Luau snippet for Studio's Command Bar / MCP `execute_luau` that compares each script's `Source` with the manifest and prints `SYNC OK n/n` or the list of mismatches. Pure manifest builder + rows: a changed file shows up as a mismatch; a mutation that skips one folder is killed.
- **Process (done here):** handbook 08 step 2 now requires the deep check at the start of every Studio session. A uses its own Source-length snippet until the tool lands.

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
