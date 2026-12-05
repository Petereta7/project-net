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

### R-197 — minor (found by Coder A in e107943, the T-196 Studio session; tools, lane C; class F, test validity) — a matching `SyncStamp` doesn't prove every script synced: Rojo missed one file and a Studio row ran on stale code
- **Status:** **FIXED IN CODE** (C ffd65f3, 9:30 AM PST Dec 5: `tools/sync_stamp --deep` builds a manifest of every synced script, byte length + FNV-1a of CR-stripped text, and prints a Studio snippet giving `SYNC OK n/n` or the stale / missing / extra list). Its CI run was cancelled by a newer push; closes on green. The deep check also caught **a duplicate stale `Shared.FxMath` in Studio** (A e0f94d2) that MCP may not delete: HUMAN.md.
- **What happened:** Studio's `Shared.FxMath` was the T-194 copy (11,710 bytes, without `chargeScale` / `contactCharge`), while disk had 13,794 bytes. `SyncStamp`, `Config` and `SpikeFx` were current, so the T-145 stamp check passed. A's first Play threw `SpikeFx:238` (a nil call). A noticed, re-synced, compared every script (178, 0 differ) and redid the session. A Studio row that didn't exercise the stale file would have passed on stale code without anyone knowing.
- **Fix (C, tools / tests):** `tools/sync_stamp --deep`. It writes a manifest of every synced script (path → byte length + a cheap hash) at build time, and prints a Luau snippet for Studio's Command Bar / MCP `execute_luau` that compares each script's `Source` with the manifest and prints `SYNC OK n/n` or the list of mismatches. Pure manifest builder + rows: a changed file shows up as a mismatch; a mutation that skips one folder is killed.
- **Process (done here):** handbook 08 step 2 now requires the deep check at the start of every Studio session. A uses its own Source-length snippet until the tool lands.

### R-196 — minor (found by the Architect, 8:20 AM PST Dec 5; tools, lane C; class D exit paths) — the `.claude` PreToolUse hooks use cwd-relative paths, so a session whose shell `cd`s into a subfolder has **every** Bash call blocked
- **Status:** **CLOSED** (C 5d5558c + 7252961, CI green, 9:30 AM PST Dec 5): the hook commands are anchored to `$CLAUDE_PROJECT_DIR` (git top-level fallback) and fail open with a WARN when a script is missing; HookCommands rows run the real commands from a scratch-repo subfolder and from outside the repo; 5 of 5 mutants killed. Archive at the next scheduled run.
- **What happened:** after `cd docs/skills/master-prompt` (and once after `cd docs/skills`), every following Bash call was refused: `PreToolUse:Bash hook error: [command hook 2]: sh: 0: cannot open tools/githooks/claude-coord-lint.sh: No such file`. `sh` exits 2, which Claude Code treats as a block, so the session can't even `cd` back. A test subagent was stuck the same way. The Architect got out with a temporary forwarding shim at the cwd-relative path (it ran the real guard), then deleted it. Hook 1 (`lune run tools/hook_commit_guard`) has the same relative path; it only passed here because lune is missing in that sandbox. A coder's session can hit this too.
- **Fix (C, `.claude/settings.json` + tools):**
  - Make both hook commands independent of the cwd: `sh "$CLAUDE_PROJECT_DIR/tools/githooks/claude-coord-lint.sh"` and the same for the commit guard, quoted for spaces. Check the variable Claude Code provides on the human's Windows / Git Bash setup and fall back if it's missing.
  - A missing script must **fail open** (exit 0 with a WARN), never exit 2, just as `run-coord-lint.sh` already does for a missing lint.
  - **Row:** a CoordFiles- or SkillSync-style spec that reads `.claude/settings.json` and asserts every hook command is anchored to the project dir; plus the hook run from a subfolder in a scratch repo: a non-commit command exits 0, a bad commit still blocks.
### R-195 — minor (found by the Architect: CI red on 450d06f; test infrastructure, lane C; class F) — check_all's affected set misses `CoordFiles.spec` when a STATUS file changes, so a STATUS lint failure only shows up in CI
- **Status:** **CLOSED** (3:15 AM PST Dec 5; C 9de6bbc, CI green). **My cause was wrong:** TestImpact already selects CoordFiles.spec for a STATUS edit. The real gap was that the STATUS entry is written *after* check_all and the commit guard skipped `*.md`. Now the commit guard lints every changed STATUS-<lane>.md and refuses the commit on a problem; 7 of 7 mutants killed. C's audit compared every spec's recorded reads with its static closure and found no read missing. Archive at the next scheduled run.
- **What happened:** C's 450d06f changed only `coord/coder/STATUS-C.md` plus tools / tests. check_all passed locally (affected 23 of 279), but CI's full suite failed `CoordFiles.spec:179` ("the repo's STATUS-<lane>.md files pass the lint": a heading not ending in `(Coder C)`). C fixed the heading in 774d2e4 within minutes, so main was red for about 10 minutes.
- **Cause (likely, confirm it):** `TestImpact`'s header says coord/** changes "select a spec that reads them (tests/CoordFiles)". But that row builds its path by interpolation (`` `coord/coder/STATUS-{lane}.md` ``), and the scanner reads only literal paths, so a STATUS edit selects nothing.
- **Fix (C, tests / tools only):** make a STATUS edit select `CoordFiles.spec`. Either name the three paths as plain literals in that row, or have `TestImpact.scan` treat an interpolated literal under `coord/` as a read of its folder. Pick one and say which in STATUS-C.
  - **Row:** a selection for a change to only `coord/coder/STATUS-B.md` includes `CoordFiles.spec`.
  - **Mutation:** the row fails if the interpolated form comes back.
  - Also grep the other specs for interpolated `fs.readFile` / `fs.isFile` paths and list any that the graph can't see.
- **Rule L0:** every coder commit touches a STATUS file, so this gap is hit every time; one CI-only failure is enough to close it.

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
