# Coder C status reports

> Owner: **Coder C** only (T-123 part 1; the other lanes have their own STATUS-<lane>.md). Append newest at the
> bottom of `## Entries`, **in the same commit as the code** (no sha follow-ups). Heading ends with the lane:
>
> ```
> ### T-### — DONE (Coder C)       (or: R-### — FIXED (Coder C), T-### — BLOCKED on Q-### (Coder C))
> - Checks: check_all result lines | CI | Studio playtest ✓/skipped (why)
> - What changed: ...
> - Notes for Architect: ...
> ```
>
> History before 2026-11-30 14:50: `coord/coder/archive/STATUS-to-2026-11-30.md` (grep it by ID, never read it whole).
> Entries from 2026-11-30 to T-158 step 3 (2026-12-04, closed ones only): `coord/coder/archive/STATUS-C-to-2026-12-03.md` (grep it by ID).
> tests/CoordFiles.spec lints this file (every heading names this lane).

## Seed (T-123 part 1)

> This lane's newest entry for every item still open in TASKS / REVIEWS / RUN_REQUESTS on 2026-11-30, verbatim.

### T-099 part 2 server — DONE @ 9164a41 (Coder C)
- Checks: stylua ✓ | selene ✓ (0/0/0) | tests ✓ fast 961/961 + slow 24/24 (+7 new rows) | luau-lsp analyze ✓ | rojo build ✓ | CI: see push | Studio: owed (lane A), see below
- What changed:
  - **`src/shared/HeatMapFeed.luau` (new, pure):** the point reading moved out of `tests/HeatMapLog.parse` into a shared, event-at-a-time feed (`newRally` / `event` / `addTo`), so the tool and the in-game map read a point the same way. `HeatMapLog.parse` / `maps` now just run a log through it; the 11 part 1 rows pass unchanged. Only change in behaviour: a touch with no `contact` / `t` no longer throws (pin / shot / flight stay nil).
  - **The book:** per team, a **match** map (emptied at each `header`, i.e. each Bots-mode start) and a **session** map (since the server started), plus off-grid counts. Each scope keeps its own copy of a point, so decaying one doesn't change the other. `feed` returns the teams whose maps changed: both at a header, the conceder at a point.
  - **Payload** (`HeatMapFeed.Payload`): `{ team, cell, rows, cols, match, session }`. Each scope has `{ total, cells = [{ row, col, count, breakdown }] heaviest first, offGrid }`, in HeatMap's own frame (row 1 at the net, columns from the defenders' left). A full 6×6 map in both scopes is ~25 KB by `NetNames.payloadBytes`. It goes on a reliable remote, sent once per point.
  - **`HeatMapService` (new):** it taps RecorderService and pushes `Net.HeatMap` with **FireClient to each player on the conceding team only**, after each point and at a match start. A request (C→S, content never read, rate-limited by `Config.Net.HeatMapRequestInterval` 0.5 s) gets the requester's own team map, or nothing. The team comes from the new **`BotService:TeamOfPlayer`** (a humans-table lookup; nil when Bots is Off / Dummies, for a spectating owner, or for a player who never joined), so a spoofed `team` field can't read the other map.
  - **`RecorderService:Tap` / `Wants`:** taps get every header and event, recording or not, live too. A tap error is caught (`pcall`) and warned. BotService's accepted-`touch` emit now asks `Wants()` instead of `IsRecording()`. That is the only BotService behaviour line touched; no planner code. While nothing is recording, each emit now also sets `ev` / `frame` / `t` on its own fresh fields table.
  - Config: `Net.HeatMapCell` 10, `Net.HeatMapRequestInterval` 0.5. NetNames / Net: `HeatMap` (reliable).
  - Rows (`tests/HeatMapFeed.spec`, 7): feed = parse parity (grids, totals, breakdowns; array **and Vector3** positions), book counts + conceder per point, match vs session (+ independent decay), the payload carries only that team's points, recipients (team only; spectator / no-team / other team get nothing), full-map size, a source row (no `FireAllClients`, `recipients`, team from `TeamOfPlayer`, `_payload` never read). Mutation-checked: recipients `~= nil` → caught; no match reset → caught; shared point copy → caught; no session record → caught.
- Notes for Architect:
  - **Not in the game map: the T-094 `miss` fields** (reachable / miss reason / studs short). The game's miss audit still runs only while recording. Turning it on live costs a MissTracker pass per touch. Tell me if part 3 or the client wants it.
  - **Team B gets no recipients today**, because every human is team A (R-056). Its map is still kept and can be sent as soon as a human can play B.
  - A human who joins mid-match gets the map at the next point, or on request. The client (lane A) should request when the view opens.
  - ARCHITECTURE's remote list (docs, yours) should get `HeatMap`.
  - **Owed (lane A), with the T-099 part 2 client:** Bots6 with one human. After a few points, check that the client gets `Net.HeatMap` with team A only and that the counts match the `[NET] Bots rally over` lines. A spectating owner (`mode … spectate`) gets nothing. A request with `{ team = "B" }` returns A's map. The two-client run stays the human's.

### T-096 part 1b — DONE @ 52bdb6d (Coder C)
- **Set = camera look × charge speed (GDD 3.5, human 8:12 PM).** `TouchMath.buildSet` with a `charge`: v0 = `setLaunchDirection(aim, look, back)` × `setSpeed(charge)` × power.
  - `setSpeed` = lerp(`Set.MinSpeed`, `Set.MaxSpeed`, charge), clamped. A tap is charge 0, with no minimum charge.
  - `setLaunchDirection` = the unit camera look, pitch included. R mirrors the horizontal part and keeps the elevation. A zero / non-finite look falls back to the facing.
  - There is no clamping, binning, target or snapping. The legacy nil-charge path (bots until part 3) is unchanged.
- **Removed:** `setApex`, `setTempoFlight`, `setChargeDistance`, `setTravelTime`; `Set.ApexQuick/Medium/High` and `Set.PitchQuick/Medium/High` in Config, TuneList (entries + pairs), the Config.spec signed exception and the old rows.
  - New `TouchMath.setFlightTime(traj, legacy?)` = the time back down to the contact height, or nil for a level / downward set. It's only for the server log.
- **Fits (Set feel g 65.6, drag 0.12), TUNE:**
  - `Set.MinSpeed = 20`: the "1", a tap straight up, rises **2.98 studs** and is back at the hands after 0.602 s, 0 studs sideways.
  - `Set.MaxSpeed = 51`: full charge at a 45° look gives **36.41 studs** at the contact height in 1.076 s (LongDistance 36.6; exact fit 51.14).
  - Straight up + full charge gives an apex of 18.67 studs over the setter.
  - TuneList: MinSpeed 2–60, MaxSpeed 10–120, and the pair MinSpeed ≤ MaxSpeed.
- **Tempo = timing:**
  - `TouchMath.setLaunchFor(contact, target, flightTime, power?) -> (look, charge)?` solves the Set ball (drag) through the target at the flight time, as a look + charge for `buildSet`.
  - It returns nil when the launch needs more than MaxSpeed × power. It also returns nil when the launch needs **less than MinSpeed** (even a tap is faster), and for flight ≤ 0 / NaN. The spec only named the > MaxSpeed case; I added the rest because no look + charge can reproduce those launches.
  - `Set.TempoQuick / TempoMedium / TempoHigh = 0.45 / 0.8 / 1.3` s are in Config + TuneList. Only the tests use them; part 3 (B) is the bot user.
- **Sets in every body state (8:24 PM):**
  - Nothing in TouchService / TouchMath gated a Set by state before. Standing, running and airborne already went through the same path, and there is no setter-only rule anywhere.
  - Diving, added in TouchService `set`: when `DiveMath.divingSet(t, diveAt, used)` is true (inside an unused dive's hit window), the claimed root may be trusted against the A-025 lunge path. That code is now a shared `lungeRoot` helper; the Dive kind uses it unchanged. The dive is then `MarkDiveTouched`, so its automatic pop can't follow, and the log reads `diving` / `Set dive lunge path`.
  - The client input for a diving set is left to part 2 (A).
- **Rows, `tests/SetTempo.spec.luau` (17):**
  - setSpeed lerp / clamp / monotone;
  - velocity = look × speed exactly over 7 looks (up, down, below horizontal, unnormalised) × 3 charges × 2 powers;
  - R mirror;
  - the "1" (incl. an 85° tap), the full-charge high ball, the 45° long-set fit;
  - monotone in charge at 5 pitches;
  - **no snapping**: ±10° yaw / pitch give different landings, along the look's bearing to 1e-3°;
  - client = server to 1e-6 (raw vs parsed charge);
  - malformed setCharge;
  - jump set = the same v0, the path shifted;
  - every body state (set box hit for standing / running / airborne / a 70°-tilted diving root, the `divingSet` window table, diving set = look × charge);
  - `setLaunchFor`: round trip ≤ 0.05 studs on 105 of 135 tempo × spot cells (the rest correctly nil); same tempo far = more charge and a flatter look, reaching the far spot itself; out of range → nil (45-stud quick, slower than a tap, flight 0 / NaN, power 0.5);
  - tempo TUNEs ordered and the old tables gone;
  - legacy unchanged;
  - live tuning.
- **Mutations:**
  - Binning the look's pitch to 30° steps in `setLaunchDirection` fails 6 rows (exact velocity, long set, monotone, no-snapping, round trip, tempo far).
  - Clamping the pitch to ±60° also fails 6 rows (incl. the "1").
- **Checks @ cc19c68 + this diff (= 52bdb6d's tree; the rebase only added architect files):**
  - `stylua --check src tests` ✅
  - selene `Results:` / `0 errors` / `0 warnings` / `0 parse errors` ✅
  - `tools/analyze.sh` exit 0 ✅
  - rojo build ✅
  - Full `lune run tests/run`: **1053 / 1054** (507.5 s). The one failure was `ReadMatch.spec` "perf: matchMinMax <= 0.1 ms per read" at 0.126 ms. That is a wall-clock row in B's bot read code, which this diff doesn't touch. It passes 3/3 when re-run alone (0.4 s), so it's load from the 3 coders running at once. **Note for B:** the 0.1 ms bound is tight under parallel load.
  - CI follow-up for R-085: run 46224202498 @ 0478a26 is green, including the 3 slow-test shards.
- **Not touched:** BotBrain / BotTeam / BotDriver / MatchSim / BotService (the bots keep the legacy set; `setLaunchFor` + `Set.Tempo*` are part 3's hooks), and the client. `ActionController.fireSet` still sends no `setCharge`; wiring that is part 2 (A).
- **Studio rows owed (lane A, part 2):** feel Pass (look + charge → apex / travel), standing quick hittable (A-071), a diving set in Studio (server accepts, no pop after), lag 0.1 prediction = server.
- Claim released. **Next for C:** T-108.

### T-112 — DONE (code + rows; the live dispatch Pass is OWED, see below) @ bdc086d (Coder C)
- **`.github/workflows/sim-sweep.yml`** (`workflow_dispatch` only). Inputs: seed0 / matches / length / fps / team / difficulty, `args`
  (match_record name=value options, e.g. `latency=0.1 stillpoint=0`), `overrides` (a JSON object of TuneList paths), `shards` (1..20) and
  `label`. Jobs:
  - `plan` checks shards / label and builds the matrix;
  - `shard` × N (the same `CompeyDev/setup-rokit` cached setup as CI, 30 min timeout) runs
    `lune run tools/sim_sweep --shard k/N --all-cores --out out` and uploads `shard-k`;
  - `merge` downloads every shard into one folder, runs `sim_sweep --merge-only`, uploads `sweep-<label>`, and writes the report / hash
    lines into the job summary.
  - Concurrency group per label. `permissions: contents: read`. The workflow uses no secrets.
- **`sim_sweep --shard k/N`** uses `SimSweep.shardSeeds`, contiguous `slices` of the seed list, so it depends only on (seed0, matches, N).
  Worker folders are `s<k>w<j>`, so all the shards unpack into one folder.
- **`--merge-only --out <dir>`** runs nothing and builds the report + hash from the logs in that folder. A missing seed still exits 1 and
  is named.
- **`--params` / `overrides`** are checked by `SimSweep.validateOverrides` against every TuneList path, locally and on `--gha`, before
  anything runs. It refuses an unknown path, a non-number / NaN / inf value, a value outside [min, max], and a TuneList pair left out of
  order, counting the partner's default.
- **`sim_sweep --gha[=<label>] [--shards 20] [--lane a|b|c]`:**
  - checks `gh auth status` first. If that fails it prints the one line "run `gh auth login` (HUMAN.md)" and exits 2, with no fallback.
  - The working tree goes up as a commit object (`git stash create`, so nothing local changes; HEAD when the tree is clean). It warns
    when untracked src / tests / tools files are left out.
  - Branch `sweep/<lane>/<sha>-<n>`, where n = 1 + the highest n on origin. Plain push, never force.
  - Then `gh workflow run` (argv from `SimSweep.ghaDispatchArgs`), polls `gh run list` for the run id (2 min), `gh run watch --exit-status`,
    and `gh run download -n sweep-<label>` into `.cache/sweeps/<sha>/s..-n..-f..-x<N>-gha-<label>`. It prints the report and the wall time,
    and always deletes the scratch branch, even when an error is thrown.
  - `--gha` is refused together with --host / --shard / --merge-only / --resume / --out.
- **ci.yml:** `push.branches-ignore: sweep/**`.
- **Rows (tests/SimSweep.spec, +5):**
  - shardSeeds for N = 1..20 × 8 match counts: every seed exactly once, contiguous, balanced, the same split twice; plus seedList / workerDir.
  - Merged shards = the unsharded statsLines + hash (6 matches; 1 / 2 / 3 / 6 shards, merged in reverse order). One missing shard
    changes the hash.
  - parseArgs for the new flags plus 14 refused combinations.
  - validateOverrides: 3 accepted, 10 refused.
  - laneOf / ghaBranch (ls-remote parsing ignores other lanes and `-12x`) / ghaLabel / the full dispatch argv. Every `-f` name is an
    input in sim-sweep.yml.
- **Both modes, real sets (local, on 3e630d9):** `--matches 6` × set, one run with 6 workers → **report hash e2d14fc3**. The same seeds as
  `--shard 1/3`, `2/3`, `3/3` (2 workers each; the shard hashes are 6f925063 / 43ecade5 / 34e6023f), with their `s<k>w*` folders copied into
  one dir, then `--merge-only` → **e2d14fc3**. Identical. 0 missing seeds.
- **Checks:** stylua ✅ · selene ✅ 0 / 0 · analyze.sh exit 0 (only the old PlaceOwner DeprecatedApi warning) · rojo build ✅ ·
  `lune run tests/run`: 1162 passed / 1 failed (690 s, serial, the PC shared with the other loops). The fail is the ReadMatch timing-budget
  row `perf: matchMinMax <= 0.1 ms` (the load flake A saw at T-109 part 3); alone it passes, 8 / 8. No code of mine touches it.
- **OWED: the Pass (one real 60 × set, 20-shard dispatch):** the permission layer on this PC refused `lune run tools/sim_sweep --gha`
  (it pushes a scratch branch and runs `gh workflow run`). `gh` itself is installed and logged in. I did not work around it. HUMAN.md has a
  line. Once it is allowed, any coder runs `lune run tools/sim_sweep --gha --matches 60` and reports the wall time plus the hash vs a local /
  VM run of seeds 1–60 on the same commit.
- **Not done (refused):** adding `Bash(gh workflow:*)` to `.claude/settings.json` (spec item 5). The edit was refused as a permissions
  change. The human adds it (HUMAN.md).
- **Next for C:** T-102 part 2 (serve call sites), then T-113.

### T-114 part 1 — DONE in code @ 53c5b48; live probe BLOCKED on the key's scope (HTTP 403) (Coder C)
- **What (spec 1, 3, 4 + the offline rows; spec 0 written and dispatched):**
  - `engine-test.project.json` = `default.project.json` + `ServerScriptService.EngineTest` → `tests/engine` (a row checks the trees are otherwise
    identical and that the real project has no `tests`). Everything in `tests/engine` is a ModuleScript, so nothing runs unless a task requires
    it, and `Runner.run` errors unless `Workspace.NetEngineTest` is set (the task script sets it first).
  - `tests/engine/Probe.luau` (spec 0): IsServer / IsStudio / IsRunning / Players; Heartbeat count + time() / DistributedGameTime / os.clock over
    10 s; physics (an unanchored part's fall over 2 s, reported, not required: bots are anchored + kinematic and the ball is analytic); the game's
    bootstrap run by hand (Net.createRemotes + every Service Init / Start, as init.server.luau, since the docs say the place's scripts don't start
    in a task); then a Bots6 spectate rally for 30 s through BotDebug + "stats". Every step prints as it goes, so a deadline still leaves logs.
  - `tests/EngineCloud.luau` (pure): upload (`versionType=Saved` only), create task (versioned URL, `{script, timeout}`), poll / FLAT logs from a
    task path checked to belong to this place, `describe` (header names only), `retryDelay` (429 / 5xx: Retry-After 0–300 s or 2^n capped 60;
    401 / 403 / 404 / 409 never retry), `pollDelay`, `parseVerdict` (COMPLETE only, results[1], ≤ 4 MB, verdict shape, same scenario), the
    scenario registry, scratch branch `engine/<lane>/<sha>-<n>`, dispatch argv, matrix JSON.
  - `tools/engine_cloud.luau` (workflow only; reads the key from env), `.github/workflows/engine-test.yml` (workflow_dispatch only; build →
    Saved upload → ≤ 10 scenario jobs → summary; key only in `env:` blocks), `tools/engine_test.luau --gha <scenarios> [--seed N]` (T-112's
    scratch-branch path, prints PASS / FAIL per scenario, deletes the branch), `--matrix`, `--list`. `ci.yml` now ignores `engine/**` too.
  - **BotService (one gate, not planner code):** the BotDebug bridge also starts when `Workspace.NetEngineTest == true` (a client can't set a
    server Workspace attribute; the real game never sets it). The probe needs it to start a rally; other services' bridges follow with their
    scenarios.
- **Rows:** `tests/EngineCloud.spec` 10 / 10: upload / create / poll / logs builders; task-path refusal (other universe, `..`, no version,
  foreign host, empty); the backoff table; verdict refusal (FAILED with the code, CANCELLED, PROCESSING, empty, a string, wrong type, wrong
  scenario, > 4 MB, not an object); registry vs Runner; branch + dispatch + lane; the project tree; **the key never reaches a printed line**
  (`describe` of all 4 requests, no print / output line in either tool reads the key, the workflow has the secret only as
  `ROBLOX_API_KEY: ${{ secrets.ROBLOX_API_KEY }}` env lines, no push / pull_request trigger). The in-engine modules also type-check clean
  (luau-lsp with the engine sourcemap, 0 errors; analyze.sh covers only `src`).
- **Live (spec 0): BLOCKED.** `lune run tools/engine_test --gha probe` → run 46246537595, wall 34 s. Build, inputs and secrets all worked (the
  key shows as `***`; the printed request is the redacted line). Roblox answered the Saved upload with **HTTP 403 `{"code":0,"message":"Scope
  not authorized."}`**, so the key lacks `universe-places:write` on this experience. The scenario job was skipped. HUMAN.md line added (code
  only, never the key). Scratch branch deleted. Nothing reached the place.
- **Checks (`lune run tools/check_all`, after the last code rebase):** stylua ok · selene 0 / 0 / 0 · analyze ok (the old PlaceOwner
  DeprecatedApi warning only) · `test_all: PASS 1213 passed = the plain count` · rojo ok · `PASS: all 5 checks (263 s)`. Only coord came in at
  the final rebase.
- **Notes:** R-092 problem 2 (`engine-test.project.json` not in `CommitGuard.GUARDED_FILES`) is true; I'll fix it with R-092. Docs facts used:
  physics doesn't run in a task and place scripts don't auto-start (luau-execution page, read 2026-11-29); the probe measures Heartbeat itself.
- **Next for C:** re-run the probe once the human fixes the key, then scenarios (a)–(e) as part 2. Meanwhile R-092 (my T-113) or the next
  lane C item.

### T-102 part 3 step 2b (Q-046 item 2: the control arm) — DONE @ 808893e (was 1a47151 before the rebase onto A's T-111 HitboxEdit + tune_apply); on today's tree the step 1 floater-aim gap **is gone** (off 60.8 / intent floater 59.8 / control 62.4 %) → Q-047 (Coder C)
- **Code (BotServe + the serveTask call site only, default unchanged):**
  - `Bot.ServeIntentParts` bit **8 = "jitter"** (range 0–7 → 0–15). With `Bot.ServeIntent` 1 and bit 2 (floater aim) **off**, T-083's seam aim
    gets the intent floater's own yaw error (±`errorDeg(level)`). With bit 2 on, it is a no-op.
  - The new `BotServe.yawError(u, aim, level)` is the one helper; `BotServe.choose` now calls it (the same draw, the same result).
  - In `BotBrain.serveTask` the T-083 branch takes `tossAt` into a local first, then draws the jitter. So every earlier draw (style, aim, toss
    time) is the off serve's.
- **Hashes:** the default (off) is unchanged: 6 × set **7683bcbc** with and without the change (stash / unstash on 441c081).
- **Rows** (tests/BotServe.spec, +1, 17 in total; the `uses` row now runs every mask 0–15 with the jitter bit):
  - The control arm at levels 0.3 / 0.8 / 1 × 80 spread seeds:
    - style, toss time, aim length and pitch = the off task;
    - the yaw moves by ≤ errorDeg, ≥ 76 / 80 moved, the max ≥ 0.6 × errorDeg.
    - parts 10 = parts 2 and parts 15 = parts 7 (bit 8 is a no-op with the floater aim on).
  - **Mutations:** the jitter branch off → the row fails (`0 / 80 moved`). The jitter drawn before `tossAt` → the row fails (`tossAt`).
- **The arms, 20 × set each, LOCAL, seeds 1–20, on 441c081 + this change** (`.cache/t102p3b`, not committed; within C's ≤ 20 local limit;
  `--gha` still waits on the permission). sim_sweep warned that a `lune run tests/run` was running elsewhere on the PC (another coder's
  clone), so the wall times are slower than usual; the hashes don't depend on that:

  | arm | hash | side-out | floater side-out | jump side-out | ace / err | pass q | floaters / jumps | kill / stuff |
  |---|---|---|---|---|---|---|---|---|
  | off (`ServeIntent 0`) | c2310b39 | **60.8 %** | 54.5 % | 67.3 % | 0 / 0 % | 0.673 | 462 / 449 | 68.5 / 2.9 % |
  | intent floater only (parts 2) | 244587a9 | **59.8 %** | 49.4 % | 70.0 % | 0 / 0 % | 0.658 | 453 / 466 | 67.0 / 3.0 % |
  | control (parts 8) | 6d24026b | **62.4 %** | 55.9 % | 68.8 % | 0 / 0 % | 0.666 | 451 / 462 | 67.8 / 3.0 % |

  - All 3 arms: 0 invariant failures, 0 rejected touches, no missing seeds.
  - **The step 1 numbers on 7847ab4 were off 52.0 % / floater aim 69.3 %.** On today's tree the off arm went up by 8.8 points and the intent
    floater went down by 9.5. The gap is now −1.0 points, which is noise at this sample size.
  - Repeats (`tools/serve_split`, first-ball attacks with a dig read): off has 24 distinct serves and **39 %** land in their serve's most common
    cell (was **70 %** at step 2). The intent floater: 76 distinct serves, 49 % (was 67 / 61 %). The control: 24 / 40 %.
  - The control's jitter is only ±0.5° at the sim's difficulty 1 (`ServeAimErrorMin`), and the repeat key ignores yaw. So it doesn't make new
    "distinct serves". Its side-out (+1.6 over off) is noise as well.
  - **Reading:** the code between the two runs that changes bot play is all B's: A-077 item 1 (03d392f, running vs standing by spike quality)
    and R-063 + R-069 step 1 (e288e75, one movement model). They changed the receivers' first-ball exchange. That fits Q-046: step 1's +17 points
    came from a few repeated exchanges on that tree, not from where the floater was aimed. **Serve-intent sweeps at 20 × set measure the
    defence's current quirks more than the serve.** The proposal is in Q-047.
- **Checks (`lune run tools/check_all`):** stylua ✅ · selene ✅ · analyze ✅ · test_all **PASS 1237 = the plain count** (wall 189 s) · rojo ✅ ·
  `PASS: all 5 checks`. **After the rebase onto A's a351bd3 (code came in):** check_all again, `PASS: all 5 checks`, test_all **1250 = the plain count**.
- **Studio:** none needed (diagnostic switch, default unchanged).
- **Next for C:** waiting on Q-047 for T-102 part 3. Until then, the next lane C item: the rest of T-111 part 1 (shape part 1b; A has
  HitboxEdit + tune_apply), then T-097 part 1.

### T-108 part 6 — BLOCKED on Q-057 (both guarded pin drills REFUSE on today's tree; pilot run file committed, the pilot not run) (Coder C)
- **Correction to my A-090 item 2 entry:** its 60-match table (pinLine PASS / pinCross PASS) and "the cache holds dcd528d47d5c" were for
  9626a93's tree. The final commit 7c1abdf sits on B's 5ee3065 (A-088 item 2, `Bot.AttackGridRandom 1`), and I didn't re-run the guard
  there. On today's tree both REFUSE (Q-057 has the tables).
- **Run now:** `lune run tools/drill realism=60` (226 s, 10 workers): pinLine REFUSE (blocked −9.4 [−13.3, −5.5], dug +9.9), pinCross
  REFUSE (kill −16.1 [−21.9, −9.4], dug +18.0), deepCorner unguarded (n 8), void 0, defenders at contact within 1 stud. A scratch A/B
  over `Bot.AttackGridRandom` (deleted) shows the match side moving with the flag (pinCross kill 13 → 26 %) and the drill not moving
  (10 → 10 %). The cause: R-106's off-grid misreads make the selection effect of a forced class too big for ±5. The details and the
  proposed order (pilot after B's R-106, then re-run the guard) are in **Q-057**. `tools/bot_tune` refuses a refused drill, as designed.
- **Committed:** `tools/tune/pilot.json`, the part 6 run file: Bot.MinBlockValue (block commit) / Bot.SealMargin (line-defender
  shift) / Bot.ReadTemperature (read temperature) on pinLine + pinCross, perDrill 20, validate 40 every 2 generations, heldOut 60,
  8 generations, full-match check every 4 (8 matches × 25 rallies, held-out 8), seed 1. Run with
  `lune run tools/bot_tune tools/tune/pilot.json` once the guard passes.
- **Note for the pilot later:** the realism cache's fingerprint covers all of tools/, so adding or editing any run file there makes
  the cache stale (re-run realism=60 after the file is final, as I did here).
- **Checks:** `[check_all] PASS: all 5 checks (557 s); fingerprint d9145d8a792b`; test_all `PASS 1444 passed = the plain count`. No code
  change. No Studio rows. Not touched: BotBrain / BotTeam / BotDriver / MatchSim.
- **Next for C:** whatever Q-057's answer says; until then, the T-105 live check or the next lane C item.

### T-105 live check — DONE @ c2f178f (two overlapping `--host` sweeps on the shared VM; T-105 part 2's last owed row) (Coder C)
- **Why now:** T-108 part 6 waits on Q-057 (unanswered). The lane C order's next item after part 6 is the T-105 live check.
- **What ran:** two `lune run tools/sim_sweep --host --matches 10` processes from separate shells, started 20 s apart (seeds 1–10 and
  101–110), with the VM `TERMINATED` at the start. Then the same seeds run alone, locally (`--matches 10`, 8 workers).
  B's and C's clones run the same script since c20259c, so two processes from one clone exercise the same VM paths (lease, lock, worktree
  per run id). Nothing in `src/` or `tools/` changed.
- **Results:**
  | | remote, overlapping | local, alone |
  |---|---|---|
  | seeds 1–10 | `410de810` (25.8 s wall on the VM, 8 workers) | `410de810` |
  | seeds 101–110 | `df408303` | `df408303` |
  - r1 started the VM. r2 also issued a start 20 s later, while the VM was still booting (harmless: one VM, both runs marked it).
  - r2 printed `waiting for another sweep (VM-wide lock)` and ran after r1. Both runs used their own worktree under `/home/sim/runs/`.
  - r1 on exit: `leaving net-sim running: another sweep holds a live lease (c2f178f-…-4660)` = r2's lease.
  - r2 on exit: `stopping net-sim (last sweep out, and a sweep started it)`. VM status afterwards: `TERMINATED`. **One stop, at the end.**
  - 0 invariant fails, 0 rejected touches in all four reports. Remote parts took 42.6 s and 71.6 s (r2 includes its wait on the lock).
- **R-081's real-VM items:** `kill -0` and `stat -c %Y` work on the VM image (r1 found r2's lease live and didn't stop the VM). `git worktree`
  works on the VM's git (both runs checked out c2f178f in their own worktree, and both hashes match). I did not log in afterwards to check
  that the worktrees and leases were removed on exit; the next `--host` run's `leaving` / `stopping` line would show a leftover lease.
- **Proposal:** T-105 part 2 can be accepted, and the PROTOCOL rule "only Coder B uses `--host`" can be lifted (Architect's file).
  Until the Architect says so, I keep to local sweeps of ≤ 20 matches. (These two `--host` runs are the live check itself, which the lane C
  order names as C's item. 20 matches in total, VM up ~2 min.)
- **Checks:** stylua ✅ · selene 0 errors / 0 warnings ✅ · `lune run tests/run` 132 specs, 1444 passed, 0 failed (1554 s; the first run was killed by my shell's timeout, re-run in full) ✅ · rojo build ✅. No Studio rows (no `src/` change).
- **Next for C:** Q-057's answer (T-108 part 6 pilot). Until then, the next lane C item the Architect names.

### T-118 part C — DONE @ b126ec4 (OwnerGate + OwnerService + owner_only gates + ChatGate + lint row) (Coder C)
- **Interrupt:** my R-112 WIP (SettingsService in-flight write) is in stash `R-112 WIP (T-118 interrupt)`; claim released in CLAIMS.md. Resume after T-118.
- **`src/shared/OwnerGate.luau` (pure):** `isOwner(userId, creatorType "User"|"Group", creatorId, groupRank?, isStudio, studioOwnerUserId?)`
  per GDD §2b, plus `studioOwner(joinOrder, override?)` (override, else the earliest player still here) and the attribute names
  (`NetOwnerUserId`, `NetRole`).
- **`OwnerService` (server):** `IsOwner(player)` (never yields), `Reject(player, remote)` → `[NET] owner_only <remote> from <name>` (at most
  1 line / s per player and remote), `OwnerUserId()`, `Changed` signal. Sets Workspace `NetOwnerUserId` at boot and on every change (0 = nobody).
  Studio: the first player to join, then the next earliest. Live user game: CreatorId. Group game: rank 255 (read once per player in a task.spawn;
  until then not the owner). Unpublished outside Studio: nobody. NetDebug bridge `SetOwner(userId?) -> number` (DebugGate only; nil / 0 clears).
- **Owner remotes gated** (`if not OwnerService:IsOwner(player) then OwnerService:Reject(…) return end` first in the handler): PracticeCommand
  (PracticeService), PracticeDummies (BotService onRequest; only that handler touched), TuneRequest (TuneService; also folded into
  `Tune.canEdit(isStudio, allow, isCreator, isOwner?)`: a given `isOwner == false` → false; clients' 3-argument calls unchanged), HeatMap request,
  ReplayList, ReplayFetch, and **OwnerCommand: swapped B's interim `isOwner` in RoleService.onCommand for `OwnerService:IsOwner` +
  `OwnerService:Reject(player, "OwnerCommand")`** (same log text, now throttled; PlaceOwner / RunService requires dropped). Roles.spec's
  "gate first" source row updated to the new call (still gate < parse < set).
- **`src/shared/ChatGate.luau` (pure):** `typing(focusedTextBox, chatBarFocused)`. A's `src/client/ChatFocus.luau` (landed first) now calls it
  in place of its local `combine` (the one-line swap A left). `InputGate.passes(…, typing)` (param renamed). InputController: kept A's version.
- **Lint `tests/OwnerLint.spec.luau`:** (1) every server OnServerEvent handler (inline or named local; direct `Net.X()` or a variable) of an
  owner remote contains `if not OwnerService:IsOwner(`, and each owner remote in NetNames has ≥ 1 handler found; (2) every client
  `UserInputService.InputBegan` handler asks `InputGate.passes(` / `ChatFocus.typing(`, every CAS bind's file does (InputController's controls
  sink exempt, reason in the table). Both rules follow a wrapper into the local function it hands `player` / `input` to (RoleService's
  R-091 wrapper → onCommand; ReplayController's InputBegan → onKey). **For A:** after your part A only `StillpointController` (its MB1 pick
  `onClick`, no ChatFocus check) is left in `PENDING_PART_A`; gate it or tell me it's exempt (a mouse pick) and I'll move it to an exemption with a reason.
- **Mutations (rows in the spec, all caught):** drop the gate in a named handler (BotService PracticeDummies), inline handlers (ReplayList,
  TuneRequest), the R-091 wrapper (RoleService OwnerCommand), a fresh ungated handler; client: InputController's InputBegan gate dropped, ungated CAS bind, ungated inline InputBegan; named
  handler followed.
- **Rows `tests/OwnerGate.spec.luau` (8):** user game, group game (255 yes / 254 / 0 / unread no), CreatorId 0 = nobody outside Studio, Studio
  first player → next earliest, override wins / 0 clears, ChatGate table, InputGate typing (press dropped, release + inject pass), Tune.canEdit owner bit.
- **Not done / for review:** the HeatMap S→C pushes still go to every player on the team (spec gates only the request; the view is owner-only
  by having no key). Studio check owed (lane A, in A's T-118 2-client session): Player2 firing OwnerCommand / PracticeDummies / TuneRequest logs `owner_only`.
- **Checks:** stylua ✓, selene 0/0/0 ✓, analyze ✓ (exit 0; only the existing GetRankInGroupAsync deprecation warning, now also in OwnerService), `[check_all] PASS: all 5 checks (220 s); fingerprint 37fd2fb53453` on the tree merged with A's + B's part A / B, test_all PASS 1521 = the plain count (an earlier plain run caught a ClockLint os.clock in OwnerService → GameClock.realNow), rojo build ✓.

### T-121 — DONE @ 435782e (move a Coder lane between the PC and the laptop: `coord/hosts/<lane>`; live two-machine check owed on the human's machines) (Coder C)
- **What:** `tests/LaneHost.luau` (pure rules) + `tools/lane_host.luau` (git / file IO, one-line answers) + `tools/lane-host.ps1` (PowerShell, dot-sourced by
  `start.ps1`, `start-b.ps1` and `coder-loop.ps1`). The PowerShell calls the Lune tool for every decision, so the tested rules are the ones that run; a
  failed `lune` call means "stay" / "do nothing" (a broken tool never moves or stops a loop).
  1. **Launchers** (A: `start.ps1` step 1b, B / C: `start-b.ps1` after the pull): `Set-LaneHost` writes `coord/hosts/<lane>` = `<COMPUTERNAME> @ <time>`
     (skipped when it already names this computer), commits only that path as `human: Coder <lane> now runs on <name>`, pull --rebase --autostash + push,
     3 tries. If the file named **another** computer, `Wait-LaneHandover` waits up to 180 s for a new `Coder <lane> moved to <me>` line on
     origin/main's CLAIMS.md (so the WIP branch exists before we look). `Import-LaneWip` applies the newest `origin/wip/<lane>-<other>` via
     `git diff --binary --output=<tmp> origin/main...<sha>` + `git apply --3way` (a file, not a pipe: Windows PowerShell re-encodes piped native output),
     only into a clean clone, never the same sha twice (`.cache/wip-applied-<lane>`, gitignored), prints what it applied, leaves the branch.
  2. **Loop:** claude now runs in a `Start-Job` (same command line) so the loop can watch while it works. `origin/main:coord/hosts/<lane>` is read every
     60 s (during claude and during waits) and at each iteration start. Another computer named → `taskkill /T /F` on the job's host (claude + children),
     abort a half-done rebase / merge, commit everything (uncommitted + unpushed) to a new `wip/<lane>-<me>` (`-<yyyymmdd-hhmm>[-n]` when taken; local
     and remote names checked, no force), push, `checkout main` + `reset --hard origin/main` **only after that push succeeded**, append
     `<item> claim released by <lane> (Coder <lane> moved to <other>; WIP on <branch>)` (or `Coder <lane> moved to <other> (no open claim; …)`), push,
     print "Coder <lane> moved to <other>. This window can be closed." and exit. Rojo / Studio untouched. `-NoHostWatch` turns it off; dry runs never watch.
  3. **Remote switch:** the loop reads origin, so editing `coord/hosts/<lane>` on github.com (or the Architect writing it) works the same.
- **Rows** (`lune run tests/run LaneHost`, 8 PASS): host parse (missing / empty / garbage / conflict marker / too long → any; name with time, lower case,
  CRLF), decide (same / other / case / unknown self), hostLine round-trip, branch name picker (plain → stamp → -2 / -3, every `git branch -a` form, other
  lanes don't block), branchComputer (stamps cut, hyphenated names kept), openClaim (last claim, release by id prefix, other item's release keeps it),
  moveLine + movedCount (PC vs PC2), pickApply (own branch skipped, newest other, dirty → none, already applied → none, other lane → none).
  **Mutations:** apply into a dirty clone → the pickApply row FAILs; "same computer = leave" → the decide row FAILs. Both restored.
- **Sandbox run (offline, one PC, two clones of a throwaway bare remote in %TEMP%, a fake `claude.cmd` that sleeps 10 min, `COMPUTERNAME` overridden):**
  - PC loop (lane C, dirty: a modified file + an untracked file) running; "laptop" `Set-LaneHost` pushed `coord/hosts/C = LAPTOP-TEST` (file was missing →
    no wait, by the rule). PC loop: "names LAPTOP-TEST" → stopped claude (no PING / claude process left) → pushed `wip/C-AHMETPC` → claim line
    `T-121 claim released by C (Coder C moved to LAPTOP-TEST; WIP on wip/C-AHMETPC)` → exit 0, inside the minute. Laptop `Import-LaneWip`: applied both
    files; a second start → "already applied wip/C-AHMETPC @ e733a97".
  - Reverse: laptop loop running (dirty); PC launcher steps: "was LAPTOP-TEST" → waited → "LAPTOP-TEST handed Coder C over" → applied
    `wip/C-LAPTOP-TEST` (3 modified + 2 untracked files) — **67 s** from launcher start to applied (spec: < 2 min).
  - Note: the moving loop's WIP commit includes whatever is untracked and not gitignored (logs / locks / `.cache` / `tmp` are ignored).
- **Owed (human's machines):** the real PC ↔ laptop check (start A on the PC, then on the laptop; the PC's A exits within 2 min with its WIP on a branch,
  the laptop's A applies it). **The running PC windows are the old script:** they must be restarted once to write their host files and watch
  (HUMAN.md has the how-to). If the laptop sleeps mid-iteration and wakes after the PC took the lane, its loop leaves on its next check; that WIP lands
  on `wip/<lane>-<laptop>` and is applied at the PC's next launcher start (not automatically while the PC loop runs).
- **Checks:** `lune run tools/check_all` → `PASS: all 5 checks (219 s); fingerprint 51467499bf24` (stylua ok, selene 0 / 0 / 0, analyze ok (the two known
  GetRankInGroupAsync deprecation notes), test_all PASS 1534 passed = the plain count, rojo ok). PowerShell parse check on all four .ps1 files: ok.
- **Next for C** (CURRENT ORDER): T-120 part C, then T-119; `coord/coder/wip/c-R-112.patch` waits.

### T-120 part C — DONE @ 63434ba (e3dfa08 before the rebase onto A's R-116; slice 3: `tools/live_fetch` + `tools/live_report` + `live-report.yml`; slices 1 d558018 / 2 6a8c7b2; claim released) (Coder C)
- **What (slice 3):**
  - **`tests/LiveCloud.luau`** (pure): Open Cloud **data stores v2** request builders (read 2026-11-30 from the storage reference; v1 is
    marked "not recommended"): list `GET /cloud/v2/universes/{u}/data-stores/NetMatchRecordings/entries?maxPageSize=256&filter=id.startsWith("<day>/")[&pageToken=…]`,
    get `…/entries/{id}` with the id %-encoded (`/` → `%2F`). Only the `x-api-key` header; printed requests go through `EngineCloud.describe`
    (header names only); universe must be digits. `parseList` (ids, or the id from `path` when only that is given, next token), `entryValue`
    (the value as itself or as its JSON text: chunk text / index table), `days(now, hours)` (UTC day prefixes of the window), `inWindow` (index
    entries with finish ≥ window start), `group` (a day's keys → matches, chunks in number order, index / foreign keys left out), `missing`
    (chunk numbers up to max(index count, highest listed) not listed), `assemble` (chunks are whole lines, so concatenation = the log; a value
    not ending in "\n" is refused).
  - **`tools/live_fetch`** (`ROBLOX_API_KEY` + `ROBLOX_LIVE_UNIVERSE_ID` from env; `hours=24` (≤ 168) `out=.cache/live`): per day reads the index,
    lists the day's keys page by page, gets each in-window match's chunks, writes `.cache/live/<day>/<job>-<match>.jsonl` + `.meta.json` (index
    entry, chunks, missing, ended); a match already fetched whole and ended is skipped. Retries = `EngineCloud.retryDelay` (429 / 5xx). GET only.
  - **`tests/LiveReport.luau`** (pure) + **`tools/live_report`** (`[dirs / files] md= json=`, default `.cache/live` → `report.md` / `report.json`):
    per match: header (job, placeVersion, sha), lines / unreadable, track samples, rallies, missing chunks; **Bug! marks first** (all matches),
    each with every event and **every track sample within ±10 s** (every actor's position / facing / state and the bot's last `decision`
    action as its task); then per match the **twitch events**, every **rejected touch** (all `touch accepted=false`, not only inside rallies),
    the T-094 miss report and the match_stats report (`MatchRecord.summarise`). JSON report: counts, marks with their windows, twitches,
    rejects, reachable misses.
  - **Twitch on the track** = R-117's rule: flat net displacement over 1 s < 0.5 stud while the summed flat path > 2 studs, inside live-ball time
    (`rally` → `point`), no sample gap > 1.5 periods, ball excluded; overlapping windows merge into one event. **Not R-117's "stuck" half:** the
    track has no task goals, so "goal > 1 stud away, no motion" can't be judged from it. B's `StuckDetect` (R-117, not landed) can replace
    `LiveReport.twitches` (same input: samples per actor); proposal in Q below. At TrackHz 10 a jitter faster than 10 Hz only shows as far as
    the samples catch it.
  - **`.github/workflows/live-report.yml`**: workflow_dispatch (`hours`, via env only) + schedule `17 */6 * * *`; `contents: read`; the key goes
    to the fetch step only; while `ROBLOX_LIVE_UNIVERSE_ID` is unset the run ends with a notice (no red runs every 6 h before the human's setup);
    the report runs after a partial fetch too; job summary = the markdown (≤ 900 kB), artifact `live-report` = report + raw `.cache/live`, 7 days.
- **Rows** (`lune run tests/run Live`, 30 PASS: LiveCloud 5, LiveReport 3 + slices 1 / 2): exact request URLs + only x-api-key + key never in
  `describe` + bad universe / no key refused + urlEncode; list / entry answer forms incl. garbage; window days (24 h over midnight, 72 h) + index
  overlap; assembly from reversed key order = the exact `MatchLog.join` of 2 matches, a dropped chunk + an index count above the listing →
  missing `2,<top+1>`, every remaining line decodes, a half line refused; the workflow / tool source row (dispatch + schedule only, no push /
  pull_request, one key site inside the fetch step, inputs via env, no POST / DELETE / PATCH / PUT / SetAsync / RemoveAsync, one request site,
  redacted prints, GET builders); spans; twitch: one event for the jittering bot, none for a walker / a still blocker / the ball / jitter in
  dead-ball time / an absent-actor hole / **a 0.3 s whole-sample gap**, path exactly 2.0 no, 2.1 yes; **the report on a recorded match**
  (MatchSim seed 4242 through `MatchRecord.record`, 3 rallies, the same MatchLog v1 the live recorder writes — no Studio log is in the repo, so a
  sim log stands in; a real live log is owed below) + a synthetic track + a Bug! mark + a rejected Set + an unreadable line: marks section
  first, the mark's window = every sample within ±10 s with tasks, twitch / rejected / missing-chunk sections, JSON round trip.
  Tool smoke: `tools/live_report` on a 42-rally `match_record` log → "1 match(es); Bug! marks 0; twitch events 0; rejected touches 0; reachable
  misses 8"; `tools/live_fetch` without env → the "not set" line, exit 2.
  **Mutations (11, all caught, all restored):** twitch ignores live-ball spans, ball counted, `>=` path boundary, gaps don't break windows
  (survived at first: the gap case only had the actor absent, which already splits runs; added the whole-sample-gap case, then caught), no tasks
  in windows, rejected touches missed, chunks unsorted, `/` not encoded, window by start instead of finish, index chunk count ignored, a partial
  chunk accepted.
- **Checks:** `lune run tools/check_all` → `PASS: all 5 checks (318 s); fingerprint 4030934b9545`; after the rebase: PASS all 5 checks (311 s), fingerprint c3671205a227, **1582 passed = the plain count** (stylua ok, selene 0 / 0 / 0, analyze ok (the
  known GetRankInGroupAsync notes), test_all PASS **1577 passed = the plain count**, rojo ok).
- **Owed (not verifiable offline):** the first real fetch. Needs the human's HUMAN.md step (DataStore list + read on the key for test spike,
  repo variable `ROBLOX_LIVE_UNIVERSE_ID`) and a published build with slice 2. Then Actions → Live report → Run workflow. The one thing a live
  answer can change: whether v2 gives `value` as the stored value or its JSON text (`entryValue` takes both).
- **Next for C:** T-097 part 2, then T-119, R-121 with C's minors. Question: Q-061 (bot goal in the track for the stuck half).

### T-122 part 1 — DONE @ de0ea00 (d0629ed before the rebase onto A's R-035; check_all re-run after it: PASS all 5 checks (247 s), 1890 passed = the plain count) (owner identity: always Peter3ta by UserId) (Coder C)
- **What (GDD §2b, T-122 part 1 items 1–3):**
  1. `Config.Owner = { Username = "Peter3ta", UserId = 4668090481 }`. The id was resolved from the PC with the spec's
     `POST https://users.roblox.com/v1/usernames/users` (`{"requestedUsername":"Peter3ta","id":4668090481,"name":"Peter3ta"}`); comment in Config
     says where it came from. Not in TuneList (identity, not gameplay). `tests/Config.spec` "every leaf is a number" now allows the one string
     `Owner.Username` (like the `SoundId` exception).
  2. `OwnerGate` rewritten, pure: `isOwner(userId, ownerUserId, override?)` = userId == (the override if set, else ownerUserId), 0 never owns;
     `ownerOf(present, ownerUserId, override?)` = the override if set, else ownerUserId while it's in the server, else 0. The creator,
     group-rank-255, `studioOwner` (first / next-earliest player), `creatorTypeOf` and `GROUP_OWNER_RANK` are gone. `OwnerService` now keeps
     only the present id list + the override; `IsOwner` / `NetOwnerUserId` read `Config.Owner.UserId`; no `CreatorId`, `GetRankInGroupAsync`
     or `IsStudio` left (same rule in Studio and live). The `SetOwner` bridge is unchanged and still built only inside `if DebugGate.on()`;
     nil / 0 clears the stand-in back to Peter3ta (was: back to the first player). Comments in RoleService / Tune updated.
  3. Rows (`tests/OwnerGate.spec`, 6 new T-122 rows replacing the 4 old creator / group / Studio-first-player rows): Config id; Peter3ta owner with
     another account joined first, first-to-join not owner, a server of only another account → 0; live creator id / group id / friend never
     owner, Peter3ta is; owner leaves → 0 (no hand-over), rejoins → owner again, empty → 0; 0 never owns, the stand-in wins and 0 clears it;
     OwnerService source row (comments stripped): none of CreatorId / CreatorType / GetRankInGroupAsync / IsStudio / joinOrder / studioOwner,
     both calls read `Config.Owner.UserId`, the override's only writer sits inside the `SetOwner` bridge inside `if DebugGate.on()`, and
     `DebugGate.allowed(false, nil) == false` (live → no bridge). OwnerLint 4 / OwnerMenu 11 / OwnerWindow 13 unchanged and passing.
- **Mutation:** `ownerOf` falls back to `present[1]` (the first-player rule back) → 3 rows FAIL (first-to-join, creator, leave → 0); restored → 9/9.
- **Checks:** `lune run tools/check_all` → `PASS: all 5 checks (222 s)`; test_all `PASS 1880 passed = the plain count` (fast 1827 + slow 16/18/19).
- **Notes for A / the Architect:**
  - Studio **Clients and Servers** test clients (Player1 = -1, Player2 = -2) are no longer owners by joining first: a multi-client harness
    that needs an owner calls `ServerStorage.NetDebug.SetOwner(-1)` first. Play Solo on the Peter3ta account is the owner directly.
    No engine-test scenario / tool uses an owner remote (grep `tests/engine`, `tools`), so nothing else changes.
  - Live tuning (`Tune.canEdit` with `AllowLiveTuning`) still also requires `PlaceOwner.isCreator` on top of the owner bit (unchanged, outside
    part 1's list). If the place is ever published under another account / a group, Peter3ta would be the owner but couldn't live-tune.
    Leaving it as is unless the Architect wants the creator bit dropped there too.
- **Studio rows owed (lane A, MCP not used by C):** Play Solo as Peter3ta → Owner button + `[NET] Owner = 4668090481`; 2 test clients →
  `NetOwnerUserId 0`, no Owner button on either, an OwnerCommand from Player1 → `owner_only`; `SetOwner(-1)` → Player1 gets the button.

### T-097 part 2 A-103 (b) — BlockStopShare MEASURED @ f85de34 (tool + Q-070, no src change; the T-097 claim stays with C) (Coder C)
- **Order:** the 12:15 order puts the real-spike re-auction first. I found it has nothing to build with `Bot.IntentKeep` 0, so I asked
  **Q-070** (proposed: it is met by the spike replan as built). Then I took A-107's order: BlockStopShare first, measured before the discount.
  - At the spike, `BotDriver.replan` → `assign` runs the touch-1 call (`interceptFor` / `diveTask` / ungated `windowDive`, `BotTeam.call`)
    on both board arms, with no IntentBoard read.
  - A read on the known path is one lane at p = 1, so "the same rule" there is the call.
- **New `tools/block_share`** (recording only, reads MatchLog). Per accepted non-serve Spike:
  - **claimed span:** the box Z span ± ball radius of each body whose task at contact is `block`, around its root at contact.
  - **inside:** the real path's net-plane crossing `netZ` falls in a claimed span.
  - **stopped:** the next accepted touch is the defending team's Block.
  - share = stopped / inside. It also prints the under-top / over-top split and the same test against the active wall at the crossing (`wallNet`).
  - A-103's confound table: kill % (kill + tool) with 1 vs 2+ blockers up at contact, by speed third.
- **Logs:** the A-107 phase-standard runs (`--matches 60 --seed0 8500 --length set --phases 4`, all 4 phases). board 1 keep 0 + R-144 =
  `.cache/a107/k0`; board 0 = `.cache/a107/b0`.
  - These logs are 14bb3d7's tree. A HEAD (c900ec4) re-run of board 1 keep 0 reproduced phase 0's hash **65c07d02** exactly, so I stopped
    it and used the existing logs.

  | arm | spikes | path inside a claimed span | stopped | **share** | under the top: n / share | over the top: n / share | inside the active wall at crossing: n / share | stopped outside any claimed span |
  |---|---|---|---|---|---|---|---|---|
  | board 1 (keep 0) | 12560 | 6519 | 2719 | **41.7 %** (2719 / 6519) | 3998 / 55.2 % | 2521 / 20.3 % | 7749 / 36.4 % | 336 |
  | board 0 | 14435 | 5128 | 1163 | **22.7 %** (1163 / 5128) | 3126 / 32.2 % | 2002 / 7.8 % | 5132 / 22.8 % | 552 |

  - **Proposed `Bot.BlockStopShare` = 0.42.** That is board 1's measured share, the arm the discount acts on. It counts over-the-top balls
    in the denominator, as A-104 says (no separate clear discount). After A-104's `dg` slice, the over-the-top part belongs to the seam rule,
    so the share should be re-measured then.
  - Q-064's 27 % (all attacks) under-valued the block on board 1, as A-103 expected.

- **Confound (A-103):** kill % with 1 vs 2+ blockers up at contact, by speed third (v0 cut points 121.0 / 140.0, pooled):

  | arm | all | slow | mid | fast |
  |---|---|---|---|---|
  | board 1: 1 → 2+ | 45.9 → 50.1 (+4.2) | 40.2 → 36.5 (−3.7) | 48.0 → 59.6 (+11.6) | 49.7 → 59.5 (+9.9) |
  | board 0: 1 → 2+ | 37.7 → 46.3 (+8.6) | 25.5 → 31.8 (+6.3) | 43.6 → 55.8 (+12.2) | 41.0 → 59.3 (+18.3) |

  - **The gap does not go away inside the speed buckets.** Mid and fast keep +10 to +18 points in both arms, so speed selection isn't the
    cause. Only board 1's slow third flips (2+ blocks stop more there).
  - Likely the second blocker's back-row hole, not the block itself. The discount goes in either way (A-103).
- **Next (this claim):** the discount slice.
  - `Bot.BlockStopShare` 0.42 (Config + TuneList with this measurement).
  - `TeamIntent.pass` keeps a remaining mass per cell instead of a covered flag: a block claim takes `p × share`, a dig the rest.
  - `blockBoard`'s join test uses the discounted gain.
  - Rows as A-103: a lane under a block still draws a digger when its discounted mass is the largest open; share 1 = today's claims
    (the mutation); board 0 hashes unchanged.
  - Then A-104 `dg`, then the gate. Q-070 waits on the Architect.
- **Checks:** `lune run tools/check_all` on f85de34: **PASS all 5** (324 s, fingerprint 86699833086c, **1951 passed** = the plain count).
  No src change, so all hashes are unchanged.
- **Studio:** none (no src change).
- **Final sha (Coder C):** f85de34 → **9371b9e** after the rebase onto the Architect's 3bd19cc (Set.MaxSpeed 56) and B's R-147 / slice 2c claim.
  `tools/check_all` re-run on b6b442c: **PASS all 5** (349 s, fingerprint aec5b2b10c8b). The T-097 claim stays with C.

## Entries

### T-165 part 1 — DONE: touch timing grade (early / good / perfect / late), toucher-only echo (Coder C)
- **Baseline:** claim 2ea90fe9 (code base 1052cd7a); default hash 177f502c; predicted: no gameplay change (feedback only).
- **Changed:**
  - `TouchMath.timingGrade(fraction, mid, centre, leaving)` (pure): no touch → nil; the ball still outside the hitbox at the press
    (first-contact sweep fraction > the contact instant's place `mid` on the sweep) → early; centre ≤ `Feedback.Grade.PerfectCentre`
    0.35 → perfect; ≤ `GoodCentre` 0.75 → good; farther → late if the ball is leaving the centre, else early. `centre` =
    `TouchMath.centreDistance` (0 = hitbox centre, 1 = surface + the kind's inflate + Net.HitTolerance; box per local axis, largest wins;
    sphere by radius). `TouchMath.gradeTouch` feeds it from the server's own accepted sweep (same shape / inflate / tolerance, so every
    accepted press gets a grade); `TouchMath.sweepMid` (0.5, less when clamped at t0); `TouchMath.withGrade` (the toucher's copy).
  - TouchService grades Receive (a late-grace receive = `late`), Set, Spike / Feint (the jump serve too), players only, after the hit test
    passed; passes it as SetTrajectory's new last argument. A spike the server blocks on its rewound path (R-062) gets none (it is never
    broadcast on its own).
  - BallService: with a grade and a human toucher in the server, the one broadcast goes per player (`FireClient`): the toucher's copy
    has `payload.grade`, everyone else and `BallService.Broadcast` (the replay recorder) get the shared payload. Not stored in BallState,
    so a join / bounce / tape never resends it. `Types.BallTrajectoryPayload.grade` documented. Nothing on the client reads it yet
    (part 2, lane A: sound pitch + ring).
  - Config `Feedback.Grade.{PerfectCentre, GoodCentre}` + TuneList (HUD group, pair low ≤ high).
- **Rows** (`tests/TimingGrade.spec`, 7): the pure table incl. inclusive edges; centreDistance 0 / 1 on faces, corners, sphere; a press at
  every 1/240 s across 6 straight passes (Receive front / diagonal, Set from above / diagonal, Spike falling / sideways): graded iff the
  server's own `*SweepHit` accepts, runs read exactly `EGPGL`, perfect at the closest approach; class F: 30 / 60 / 144 fps × 3 phases keep
  the order (graded iff accepted on every grid); the bands are live Tune values (PerfectCentre 0.05 shrinks the perfect run; GoodCentre 1.5
  still grades a ball outside the box early); sweepMid + withGrade never writes the shared payload; wiring (4 graded sends, toucher-only
  FireClient, recorder gets the shared payload, BallState never stores it, no sim module reads it).
- **Mutations (seen, restored):** `leaving` sign flipped in gradeTouch → rows 3 / 3b fail; the fraction rule dropped in timingGrade →
  rows 1 / 4 fail; plus in-spec mutants (direction swap, no fraction rule, in-place withGrade) each caught.
- **Hash:** `lune run tools/default_hash --record` = **177f502c unchanged** (Windows; 60 x set; inputs 7e2a2e476f42), record committed.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (972 s; full: 260 of 260 specs; test_all 2580 passed + 142 cached = the
  plain count 2722). First run failed at analyze (the spike's `grade` local inferred as string) → annotated, re-run green. Gate WARN
  `6 undecided flags > 4` unchanged (not C's).
- **Second rebase** (A's T-168.3 run smear, client + Config / TuneList): check_all **PASS: all 6 checks** (1010 s; plain count 2736).
  The recorded hash (177f502c, inputs f69d0bf5446d) predates A's Anim Config / TuneList additions, so the gate WARNs `177f502c -> ?`;
  A's own `--same` on that change was IDENTICAL, and re-recording would need another check_all round for the commit guard. Next C
  iteration re-records first.
- **Owed (lane A):** a Studio row with part 2: one receive / set / spike per grade, the toucher sees it and a second client doesn't
  (network pass rule 5: lag 0.1 included). **CI:** `gh` isn't installed in this clone; Architect please check the sha.
- **Next (C):** ServeIntent measurement (A-168) or the next lane-C item.

### R-193 — FIXED (Coder C)
- **Fix (as the review spells it):** pure `DiveMath.dropOnDeath(health, diving)` (= `diving and health <= 0`); `CharacterController`'s
  `update` calls `CharacterController:DropAll()` when it is true, **before** the `Health <= 0` / freeze early return. DropAll ends the lunge
  (`NetDiveVelocity.Enabled = false`, horizontal velocity zeroed) and the dive, and clears the charge / queue / float; it runs once because
  `diving()` is false after it. Reset or a fall out of the world mid-lunge no longer leaves the LinearVelocity driving the dead root.
- **Rows:** `tests/Dive.spec` "R-193: dropOnDeath ..." (100 / 0.01 diving → false, 0 / −5 diving → true, 0 / 100 not diving → false).
  **Mutation** `health < 0` → the row FAILS (seen: Dive 71 / 72, restored: 72 / 72).
- **Hash:** DiveMath is a sim input, so it was measured, not assumed: `lune run tools/default_hash --record` → **177f502c** (inputs fdda7c2651dc, HEAD fca05067; re-recorded on B's T-171.6 8e8341f1: 177f502c, inputs 1c71918f70da), unchanged as expected (bots never run CharacterController). The `--same a156base` route was not available
  (a156base's per-seed logs have been cleaned out; only its reports are left).
- **Checks:** `[check_all] PASS: all 6 checks (607 s; step 4 local; cache + affected 129 of 268 specs); fingerprint 7c87ca253019` (its
  default-hash WARN `177f502c -> ?` was the unmeasured DiveMath edit); after B's T-171.6 (95df6f71, code) came in, re-applied on 8e8341f1 + re-recorded: `[check_all] PASS: all 6 checks (730 s; step 4 local; cache + affected 132 of 268 specs); fingerprint 3e1351d95d5a`, `default hash: 177f502c -> 177f502c`. CI: `gh` isn't installed here.
- **Owed (lane A, Studio batch):** R-193's Studio row (Play Solo, dive, reset on the 3rd lunge frame: root horizontal speed ≤ 0.5 studs/s
  within 2 frames, `NetDiveVelocity.Enabled == false`).
- **Next (C):** **T-173 part 2** (`tools/aim_cue` + the spike event's facing field).

### T-173 part 2 — DONE (Coder C)
- **Log field:** the `attack` event (the per-spike event MatchSim and BotService both emit) gains **`facingYaw`**: the hitter's body facing at
  the contact, in degrees from its net normal, rounded to 0.1 (`AttackProbe.facingYaw`). Only the two named write sites changed:
  `tests/MatchSim.luau` emitAttack (+1 line) and `BotService` emitAttack (the fields table; no planner line). Sign rule (one helper,
  `AttackProbe.netYaw(dir, side)`): the sign of `netFacing(side):Cross(dir).Y`, so the facing and the spike are read in the same frame.
- **Tool:** `tools/aim_cue <dir-or-log> [more...]` (logic in `tests/AimCue.luau`). One record per `attack` event: facing yaw = `facingYaw`;
  spike yaw = netYaw of the hitter's Spike touch v0 at the same contact (|Δt| ≤ 1 ms), else landing − contact; Feints skipped. Cue lead =
  contact − the hitter's last `aim_commit` decision since the rally start / its previous attack. Per difficulty (header; nil = Config):
  spikes, with facing, signed (|spike| > 5°), **sign agreement**, **no sign** (|facing| < 0.05°: flag 0 reads 0 % agree / 100 % no sign),
  **mean |facing − spike|** (wrapped), **lead median**.
- **Rows (`tests/AimCue.spec`, 6):** netYaw (0 / ±20 / −50 / 180 / vertical ignored per side, two absolute world rows that pin the sign,
  zero / vertical / NaN → nil, facingYaw rounding); yawDiff wrap + median; flag 1 fixture (4 of 5 signed agree = 80.0 %, mean |d| 65/6,
  lead median 0.15, feint skipped); flag 0 fixture (agree 0, no sign 5/5, mean |d| = mean |spike|); header difficulty, pre-T-173 logs
  without facingYaw, landing fallback, commit dropped at a rally start, a touch at another time not paired; a real MatchSim row (seed 8500,
  12 rallies): every attack event has facingYaw and at `Bot.AimTurn` 0 agree 0 / no sign = signed. **Mutations** (by hand, both killed):
  netYaw sign flipped → 3 rows FAIL; commits kept across `rally` → the commit-scope row FAILS.
- **Readout at flag 0 (today's default), `match_record` 2 sets seeds 8500-8501:** 154 bot spikes, 137 signed, **agree 0.0 %, no sign
  100.0 %, mean |d| 35.6°, lead median 0.150 s** (= AimCommit at d 1). B's phase standard at flag 1 needs full logs: the sweep must run
  **without `--metrics-only`** (or re-record a subset of its seeds with `match_record`) for `aim_cue` to read it.
- **Hash:** AttackProbe / MatchSim are sim inputs, so measured: `lune run tools/default_hash --record` → **177f502c** (inputs 608a9f512c2d,
  HEAD a2dadcc6), unchanged (a log field never feeds play; the report hash is over the stats lines).
- **Checks:** `[check_all] PASS: all 6 checks (653 s; step 4 local; cache + affected 102 of 269 specs); fingerprint 3040780e6770`; stylua ok, selene 0 / 0 / 0, compile_gate PASS (BotService headroom 35), analyze ok, rojo ok. `lune run tests/run AimCue` 6 / 6. CI: `gh` is not installed here.
- **Owed (lane A):** none new for part 2 (T-173's Studio batch is part 1's). Studio's `attack` event carries facingYaw too, so A's capture
  session can run `aim_cue` over the RecorderService log.
- **Next (C):** STANDBY (lane B's T-173 part 1 is claimed).

### STANDBY: SeamAudit local rename + STATUS-C archive pass 3 — DONE (Coder C)
- **Baseline:** origin/main b8d77e41; default hash 177f502c; predicted: no play change (test-local rename + coord files only). Lane C has
  nothing claimable: T-173 part 2 is done, part 1 is B's (claimed 8e8341f), no open C review, no unanswered X-###.
- **Changed:** (1) the Architect's 12:07 AM Dec 4 nit: `tests/SeamAudit.spec` "pure-scene" row's local counter `runs` shadowed the file's
  `runs(board)` function → renamed `runReach` (3 lines, same counts / messages). (2) Handbook 04 standby: 9 closed entries moved **verbatim**
  to the end of `coord/coder/archive/STATUS-C-to-2026-12-03.md`: T-171.1 (T-171 CLOSED 3:38 AM), T-158 steps 1 / 2 / 2b + 3 (T-158 CLOSED
  3:03 AM), archive pass 2, and the SeamAudit / tools-selene / determinism-lint / Rules STANDBY items (accepted 12:07 AM and 1:07 AM). Kept
  here: the seed entries, T-165 part 1 (T-165 still OPEN), R-193 (Studio row owed), T-173 part 2. STATUS-C 820 → ~550 lines; both headers updated.
- **Hash:** no src change; 177f502c.
- **Checks:** `[check_all] PASS: all 6 checks (287 s; step 4 local; cache + affected 22 of 269 specs); fingerprint 1d4ec7dc5d9a`; test_all
  216 passed + 2548 cached = 2764. CI: `gh` not installed here. Studio: none needed.
- **Next (C):** STANDBY until a lane-C item is queued (or B's next unclaimed no-Studio item).

### STANDBY: Zone mutation rows — DONE (Coder C)
- **Baseline:** origin/main 018c9e8f (my claim on 6842e6f5); default hash 177f502c; predicted: tests only, no hash change. Lane C has
  nothing claimable: STANDBY until B's T-173 part 1 (`Bot.AimTurn`, claimed 8e8341f) lands, then the aim_cue readout. Handbook 04
  standby: "add a missing mutation row". `tests/Zone.spec` had no mutation notes.
- **Sweep:** 27 hand-written mutants of `src/shared/Zone.luau` (flipped `<` / `>=` edges, dropped nil / `> 0` / active / gate checks,
  dropped writes, cap and step changes, Duration source, `tuned` flag, multiplier swaps / constants in `multipliers` and
  `multipliersAt`), each run against Zone.spec + InputWindows.spec (`--fast`; the fast specs that require Zone). The file was written
  and restored byte for byte; `git status` clean on src. **18 killed, 9 survived.** 8 hide behind real Config values that coincide:
  PointsPerTouch 1, Power == Hitbox 1.15, Tune's Zone.Duration default == Config's 20.
- **Changed (tests only):** 2 rows at the end of `tests/Zone.spec.luau` (+ a `Tune` require):
  - an injected config (step 4, cap 10, Duration 3, power 1.5 / hitbox 2 / cost 0.5): points, cap, activeUntil and both multiplier
    paths read the injected values. It kills `+ PointsPerTouch` → `+ 1`, "activate always Tune.get", `tuned = cfg == nil` → true, and
    the 3 power / hitbox swaps;
  - the default Zone, built outside a `Tune.withOverrides({ Zone.Duration = 7 })` and activated inside it, ends at 5 + 7. It kills
    "activate always `z.config.Duration`" and `tuned` → false.
  A re-run of the sweep against Zone.spec alone: all 8 now fail. The 9th survivor is **equivalent** (comment in the spec): isActive's
  `untilTime ~= nil and now < untilTime` → `now < (untilTime or 0)` differs only at now < 0, and GameClock time is never negative.
- **Hash:** tests only; 177f502c (check_all: "sim inputs unchanged").
- **Checks:** `[check_all] PASS: all 6 checks (167 s; step 4 local; cache + affected 21 of 269 specs); fingerprint cd8dd2329b17`; test_all
  219 passed + 2547 cached = 2766. CI: `gh` not installed here. Studio: none needed.
- **Next (C):** STANDBY until B's T-173 part 1 lands, then the aim_cue readout at `Bot.AimTurn` 1.

### STANDBY: Stamina mutation rows — DONE (Coder C)
- **Baseline:** origin/main 33c7950d (my claim e9b9b84b); default hash 177f502c; predicted: tests only, no hash change. Lane C has
  nothing claimable: STANDBY until B's T-173 part 1 (`Bot.AimTurn`, claimed 8e8341f) lands. Handbook 04 standby: "add a missing
  mutation row". `tests/Stamina.spec` had no mutation notes.
- **Sweep:** 61 hand-written mutants of `src/shared/Stamina.luau` (every function: flipped `<` / `<=` / `>=` edges, dropped clamps /
  floors / caps, dropped `lastSpendTime` writes, cfg ignored for Config, Tune reads replaced by Config, multiplier dropped, swapped
  rates, sticky lock / held / sprintingThere dropped, NaN / inf checks dropped), each run against Stamina.spec + DiveStamina.spec +
  SprintLock.spec + JumpForcedRelease.spec + BlockResolve.spec (every spec that requires Stamina; all `--fast`, ~0.1 s each). The file
  was written and restored byte for byte; `git status` clean on src. **45 killed, 16 survived.**
- **Changed (tests only):** 5 rows at the end of `tests/Stamina.spec.luau`:
  - an injected config (JumpCost 5, JumpChargeCost 10, Max 200): jumpCost(1) 15, affordableJumpCharge(7) 0.2, spendForJump picks and
    prices with the state's config (kills 4: jumpCost / affordable ignore cfg, spendForJump's two calls without `s.config`; the old
    rows used jumpCost(0.5) / affordable(10), where Config and their configs agree);
  - JumpChargeCost 0: exactly the base cost affords charge 1, 0.1 below affords 0 (kills 3: branch removed, `<= 0` → `< 0`, `>=` → `>`);
  - spendForJump with multiplier 0.5 spends 6 not 12; charge −0.5 returns 0 (kills 2);
  - new / spend / spendWithAllowance stamp their own time, spendForTouch with exactly enough pays in full, a −5 allowance counts as 0
    (kills 5: earlier rows always spent at the state's creation time, so the stamps were invisible);
  - `Tune.withOverrides({ Stamina.RechargePerSecond = 45 })` reaches `tunedConfig` (kills 1: Tune's default equals Config's 30).
  The re-run of the whole sweep: 60 killed. The 61st is **equivalent** (comment in the spec): `rebaseLastSpend` without its NaN check
  returns `math.max(localAt, NaN)`, and Luau's `math.max(5, NaN)` is 5 (checked in lune), the same `localAt` the check returns.
- **Hash:** tests only; 177f502c.
- **Checks:** `[check_all] PASS: all 6 checks (203 s; step 4 local; cache + affected 22 of 269 specs); fingerprint d9cefcaf619b`;
  test_all 203 passed + 2568 cached = 2771. CI: `gh` not installed here. Studio: none needed.
- **Next (C):** STANDBY until B's T-173 part 1 lands, then the aim_cue readout at `Bot.AimTurn` 1.

### T-173 part 2 readout — DONE: aim_cue at `Bot.AimTurn` 1 for the phase-standard pair (Coder C)
- **Pick:** Architect 4:22 AM Dec 4: "STANDBY until B's part 1 lands, then the aim_cue readout at `Bot.AimTurn` 1 for the phase-standard
  pair". B's part 1 landed (836e6284). Its report has no aim_cue table because its sweep logs (`t173ps`, `t173ps15`) were recorded at
  8e8341f1, before `facingYaw` was added to the attack event (b8d77e4), so aim_cue finds 0 facings in them.
- **Runs** (origin/main 836e6284, no code change): `sim_sweep --matches 15 --seed0 8500 --length set --phases 4 --params <arm>` for
  `{"Bot.AimTurn":0}`, `{AimTurn 1, AimTurnMaxDeg 15}`, `{AimTurn 1, AimTurnMaxDeg 30}` (60 seed x phase logs each, difficulty 1, as in the
  phase standard), plus one short difficulty-0 arm at MaxDeg 15 (`--matches 8 --difficulty 0`, 32 logs). Then `tools/aim_cue` and
  `tools/whiff_rate` on each.
- **Same play as B's measured arms:** all 120 flag-1 logs (seeds 8500-8514 x 4 phases, both arms) equal B's `t173ps15` / `t173ps` logs
  for the same seed and phase, line for line after the header, once `"facingYaw"` is removed. So this table describes the same
  spikes B's phase standard counted. Hash 177f502c is unchanged (logging only).

  | arm (difficulty) | bot spikes | \|spike yaw\| > 5° | sign agree | no sign | mean \|facing − spike\| | cue lead median | whiff |
  |---|---|---|---|---|---|---|---|
  | AimTurn 0 (d 1) | 4243 | 3846 | 0.0 % | 100.0 % | 37.4° | 0.150 s | 1.60 % |
  | AimTurn 1, MaxDeg 15 (d 1) | 4113 | 3741 | **100.0 %** | 0.0 % | 23.7° | 0.150 s | 1.69 % |
  | AimTurn 1, MaxDeg 30 (d 1) | 4058 | 3684 | **100.0 %** | 0.0 % | 12.8° | 0.150 s | 1.80 % |
  | AimTurn 1, MaxDeg 15 (d 0) | 1466 | 1413 | **100.0 %** | 0.0 % | 29.3° | 0.250 s | 2.60 % (no d 0 baseline run) |

- **Read:** at flag 1 every bot spike with a real direction (|yaw| > 5°) has the body turned to the same side as the ball (expectation
  was ≥ 90 %); at flag 0 the body is square to the net every time (no sign), as expected. The mean gap shrinks by about the clamp
  (37.4 → 23.7 at 15°, → 12.8 at 30°), so most spikes go wider than 15°. The cue lead equals the commit time: 0.15 s at d 1, 0.25 s at d 0
  (A-054's `AimCommit + AimCommitPerLevel × (1 − d)`). The turn is fully shown before contact at both (15° at 300°/s = 0.05 s).
  Whiff on these 15-seed subsets moves the same way as B's 60-seed numbers (1.76 → 1.91 / 1.92 %).
- **For the flip:** at MaxDeg 15 the cue is right-signed on every spike, so a human blocker reads the side from the body. It shows
  less of the size (a 40° spike and a 15° one look the same). That is a feel call for lane A's Studio rows / the human, not a sim one.
- **Changed:** this entry and the claim only (no src / tests / tools); logs in `.cache/sweeps/t173c{0,15,30,15d0}` (git-ignored).
- **Checks:** `[check_all] PASS: all 6 checks (46 s; step 4 local; cache + affected 6 of 271 specs); fingerprint 2e03c56c00aa`;
  test_all 70 passed + 2704 cached + 4 unaffected = 2778. CI: `gh` not installed here. Studio: none needed (T-173's rows stay with lane A).
- **Next (C):** STANDBY (lane C queue empty); B's next is the flip after A's Studio rows.

### STANDBY: DeadBall mutation rows — DONE (Coder C)
- **Baseline:** origin/main a04d4721 (my claim 9d1bf5c3); default hash 177f502c; predicted: tests only, no hash change. Lane C queue
  empty and B's items are claimed or wait on A's Studio rows, so handbook 04 standby: "add a missing mutation row". `tests/DeadBall.spec`
  had no mutation notes.
- **Sweep:** 58 hand-written mutants of `src/shared/DeadBall.luau` (edge formulas, spin axis / rate, roll decel / clamp / stop, gravity
  and BounceStopSpeed time-scale factors, floor-contact test, impacts / lastImpactSpeed, restitution / friction, net crossing (guard,
  fraction, top, Z span, damping, 0 nudge, vz), run-off edge per axis, stopped early return, advanceTo eps / snap / last sub-step,
  STEP), each run against DeadBall.spec + BallSize.spec + FeedbackMath.spec + HeldBallsNetThump.spec + TimeScale.spec (every spec
  that requires DeadBall; all `--fast`, ≤ 0.5 s), with a 60 s timeout (mutants that freeze time hang `advanceTo`). The file was
  written and restored byte for byte. **24 killed, 34 survived.**
- **Changed (tests only):** `tests/DeadBall.spec.luau`: the first row also pins `impacts` 1 and `lastImpactSpeed` = the speed at
  contact (after the step's gravity), and 16 `mutation:` rows. Most survivors hid because the old rows run at TimeScale 1 (s and s²
  vanish), check only signs at the net and the edge, or never stop between sub-steps. The new rows pin: edgeX / edgeZ formulas; exact
  airborne kinematics at s 0.5; a rising ball below the floor is not a contact; a slow landing rolls with vy 0; BounceStopSpeed × s
  (a 1.5 rebound bounces at s 0.5); RollDeceleration × s²; one long roll step clamps at 0 and pins Y to the floor; a net hit's exact
  x / vel (NetDamping, vz kept); the net test at the crossing point (starts under the top, crosses over it); the 0 nudge (−1 + 2 × 0.5
  lands exactly on the plane); a ball starting on the plane leaves freely; the net Z span includes its edge (31.5 is float32-exact);
  each run-off edge clamps only its own axis; a roll the edge zeroes stops that step; a stopped ball's step only moves the clock;
  advanceTo ends exactly at `now` (short last sub-step, stop snap). Rows that use a time scale set it with `Tune.withOverrides`.
  Re-run of the whole sweep: **52 killed, 6 equivalent** (in the spec comment): the roll's own stop (the later zero-vel check stops it
  in the same step), `stopped → Vector3.zero` (vel is already zero), advanceTo's 1e-9 eps, and three `<` / `<=` swaps at float ties
  no reachable state hits (pos.Y == floorY, rebound == BounceStopSpeed × s, crossing exactly at the net top).
- **Hash:** tests only; 177f502c.
- **Checks:** on origin/main 7882aa68 (B's rest re-face landed during my run; rebased, re-checked): `[check_all] PASS: all 6 checks (187 s; step 4 local; cache + affected 22 of 271 specs); fingerprint d206051bc7e1`;
  test_all 210 passed + 2585 cached = 2795; default hash 177f502c -> 177f502c. CI: `gh` not installed here. Studio: none needed.
- **Next (C):** STANDBY (lane C queue empty).

### T-190 — DONE: coder-loop watchdog (Coder C)
- **Baseline:** origin/main 15e935bb (my claim f193e4c6); default hash 177f502c; predicted: tools + tests only, no hash change.
- **Built:**
  - `tests/Watchdog.luau` (pure, injected clock): heartbeat parse, failure signature (error / login line, digits -> `#`, BOM
    stripped), `alertable` (usage / rate limits, overloaded and max-turns never alert: the loop's backoff handles them), `decide`
    per lane per tick, `remember` (restart times pruned to the hour, alert times, the killed call), the HUMAN.md line + insert.
    Rules: no heartbeat / `coord/STOP` / lane moved (`coord/hosts`, via `LaneHost.decide`) / clean exit -> nothing; alive + fresh
    -> nothing; one claude call over 60 min -> kill its job tree once; process gone or heartbeat > 20 min old outside a declared
    wait -> restart (a hung-but-alive loop is killed first, a leftover claude job too); 3 restarts in the hour -> one `cap` alert,
    no restart; the same alertable failure 5 in a row -> one alert per cause per 6 h and no restart while it holds.
  - `tools/coder_watchdog.luau` (`run` / `once [--dry]` / `sig <file>`): the IO side. Watches this clone and its siblings
    (`project-net`, `-b`, `-c`), only lanes with a heartbeat there; `tasklist` / `taskkill /T` (or `kill`), restart = a new window
    running `<clone>\tools\coder-loop.ps1 -Lane X` (`nohup coder-loop.sh` elsewhere); alert = log + toast (BurntToast, else
    `msg.exe`, else a MessageBox; `NET_WATCHDOG_NO_TOAST=1` logs instead) + the HUMAN.md line, committed and pushed **only** from a
    clean clone on main with nothing unpushed and no live claude in it (3 tries; a failed push undoes only its own commit with
    `reset --keep`). Memory survives a watchdog restart (`.cache/coder-watchdog.json`); one per clone (`.cache/coder-watchdog.lock`
    = last tick time). Log `logs/coder-watchdog.log`. Dry-run knobs: `--tick`, `--stale`, `--stuck`, `--loop-args`.
  - `tools/coder-watchdog.ps1` (`-Detach` = WMI `Win32_Process.Create`, minimized, outside the caller's job object like
    rojo-ensure; also keeps the PC awake for loops it restarts) and `tools/coder-watchdog.sh` (`--detach` = nohup).
  - `tools/coder-loop.ps1` / `.sh`: heartbeat `.cache/heartbeat-<lane>` (start / run with `claudeStart` + `jobPid` / sleep with
    `until` / exit in `finally` or the EXIT trap), touched every 30 s while claude runs or the loop waits; failure signature + run
    count on error iterations, reset by WORKED / IDLE / turn limit. The `.sh` loop now runs claude in the background so it can
    beat. `-Beat` / `-FakeClaude <s>` for dry runs. `tools/start.ps1` + `start-b.ps1` start the watchdog (`-Detach`) before the loop.
- **Rows:** `tests/Watchdog.spec.luau`, 14 tests: parse edges, signature (same cause = same sig, BOM, cap), alertable, the decision
  table (no beat / STOP / moved / clean exit / exit-but-alive / gone / stale edge at exactly 20 min / declared sleep / stuck at
  exactly 60 min, killed once, next call killable / rate cap 3 then alert, frees at exactly the hour / 5 same failures alert,
  dedupe, hold, repeat after 6 h, another cause / usage limits never alert), memory, the HUMAN.md insert, source rows (loops beat,
  launchers start it detached). Mutation: 11 hand mutants (listed in the spec header), **all 11 killed**.
- **Dry run on this PC** (an isolated copy under the git-ignored `tmp/`, so no real lane was touched; toasts suppressed):
  1. *Hung call:* fake loop (`-DryRun -FakeClaude 600`), watchdog `--tick 10 --stuck 30`: killed at the first tick past 30 s
     (`killing the stuck claude call (job PID 15560)`), the loop logged `error #1, backoff`, then ended by MaxIter -> `exit` beat ->
     `loop exited by itself`, no restart.
  2. *Closed window + cap:* a script closed every new loop window (`taskkill /T`) ~3 s after it started; the watchdog restarted it
     within one tick each time (`restart 1 / 2 / 3 this hour`), and the 4th death gave `held: restart cap` + one ALERT, no restart.
  3. *Same failure x5:* a nested throwaway git repo with a local bare origin, dead lane B beat with `failRun=5` login failure:
     ALERT, the line landed under "## Needs human action", committed and pushed to that origin.
  Found and fixed during the dry run: PS 5.1 `-Encoding UTF8` writes a BOM, which became the "signature" (now stripped + written
  without BOM; row added); the toast's `}}` (Luau has no brace escape that way) and double quotes in the nested `-Command`
  (both command strings now parse with 0 errors in the PowerShell parser).
- **Owed (the human, once):** restart the three launchers to pick it up (HUMAN.md line added). The real-window version of the dry
  run (close a lane window -> back within 2 min) happens on the first close after that; the restart path itself ran here
  through the same `Start-Process` call.
- **Hash:** tools + tests + coord only; 177f502c.
- **Checks:** `[check_all] PASS: all 6 checks (124 s; step 4 local; cache + affected 23 of 272 specs); fingerprint 91c5d38ddff9`;
  test_all 257 passed + 2559 cached = 2816 (first run). CI: `gh` not installed here. Studio: none needed.
- **Next (C):** T-179 (press window 0.5 s), then T-174 part 1.

### R-193 part 2 — FIXED (Coder C)
- **Fix (A-181):** pure `DiveMath.deathVelocity(v)` = `Vector3.new(0, v.Y, 0)`, with a non-finite Y (NaN / ±inf) becoming 0. `PlayerStateService.watchCharacter`
  connects `humanoid.Died:Once` for each player character (state `diedConn`; it is disconnected on the next character and in `remove`). On death,
  `stopDeadBody` writes `deathVelocity` to every unanchored BasePart's `AssemblyLinearVelocity` once. It runs on every death: on a still body
  (falling out of the world, no dive) the write is harmless. Bots have no player character, so nothing changes for them.
- **Rows (`tests/Dive.spec`):** "deathVelocity zeroes the flat part, keeps Y, NaN-safe": 117 / −3 / 82.9 → (0, −3, 0); −X rising; zero; NaN Y, NaN flat,
  +inf / −inf Y. These are exact per-component checks; `vecNear` would let a NaN through. Plus a source row that checks the Died hook, the
  deathVelocity write and the `remove()` disconnect. **Mutants, all 6 killed:** X kept; guard removed; NaN-only guard (the inf rows); Y dropped; hook
  call removed; `remove()` disconnect removed.
- **Hash:** `lune run tools/default_hash --record` → **177f502c**, unchanged (inputs e925f9dfabee, HEAD a418e61a).
- **Checks:** `[check_all] PASS: all 6 checks (401 s; step 4 local; cache + affected 131 of 272 specs); fingerprint 9200f779f0de`. CI: `gh` isn't installed here.
- **Owed (lane A, Studio batch):** the R-193 row per A-181. Read the **server copy** after a reset on the 3rd lunge frame: ≤ 0.5 studs/s flat within 2 frames
  of Died. Log the client copy's ~17-frame lag, but it doesn't fail the row.
- **Next (C):** T-191 → T-179 → T-193 → T-174 part 1.

### R-194 part 2 — FIXED (Coder C)
- **Key (2a):** `TestCache.key(id, deps, hashOf, hash, platform)`. The new `platform` (`TestCache.platform(process)` = `process.os .. "/" .. process.arch`)
  goes in after VERSION. `VERSION` is now `"testcache-3"`, so every old entry misses once. `tests/run --cache` computes it once (`CacheState.platform`) and passes it to both key calls.
- **Rows (2b, `tests/TestCache.spec`):** new row "key (R-194)": windows/x86_64 ≠ linux/x86_64, windows/aarch64 ≠ windows/x86_64, the same platform gives the same key,
  `platform()` format, VERSION is testcache-3, and a testcache-2 dep list is no entry. The old key row passes a fixed `P`. The two rows that hard-coded
  `testcache-2` are now version-agnostic. **Mutation:** drop `platform` from the key's parts → the new row FAILS (14 / 15); restored → 15 / 15.
- **Cause (2c): it isn't the platform, the cache dir or a missing dep. It's in-process row order inside SetterCall.spec.** Measured on this PC (Windows):
  - The `ok/` entry is a **genuine pass on this PC**. `.cache/test_all/slow-1-3.log` (my 00:44 check_all) shows `PASS assign (flag 1): at the set touch…`.
    Its dep list was written 00:41 to `%LOCALAPPDATA%/ProjectNET/testcache` (no `PNET_TESTCACHE`; no tool shares the dir with the VM).
  - `lune run tests/run SetterCall` and `--slow` both **fail** that row (`:497 expected 0, got 1`). The same row alone (`--select`) **passes**,
    with any set of other specs loaded first (bisected down to the empty set). Running row 1 ("assign (flag 1): the call is made at the pass…") and then
    the failing row in one process makes the failing row **fail**. This is deterministic on every repeat.
  - **Mechanism:** `capture()` memoises **one** recorded match (seed 8402) for the whole spec in the file-level `captured`. Row 1 is **not** in the
    spec's `BallTime1` pin list, so it records at the default `Ball.TimeScale` 0.85. The failing row **is** pinned, so it records at 1. The first row to call `capture()`
    sets the physics for both. With instrumentation, the floater toss's gravity was 57.8 (= 80 × 0.85²) after row 1 and 80 when the row was alone.
    The match diverges from the first serve press (`pressAt` 1.8707 vs 1.7646), and the scale-0.85 match has a set landing 0.03 studs from the net (`landX` 0.0315)
    that the scale-1 row's assertion wasn't built for.
  - **Why it's green elsewhere:** `tests/run --shard` is time-balanced per test. In test_all (the PC) and in CI (Linux), the two slow rows land in **different shard processes**, so the pinned row records
    its own scale-1 match and passes. Only a run that puts both rows in one process fails, and that is platform-independent (B saw it on Windows because B ran the spec solo).
    So the cache key was right (the same files gave the same pass). No key can see in-process order. The platform key is still worth having (libm / float differences between
    OSes are real), but it doesn't explain this one. B's first-bad 3eaae2f (T-155) fits: that's when the scale-0.85 match started producing the near-net set.
  - **Verified fix for part 1 (B's file, not committed by me):** memoise per scale, `capturedAt[Tune.get("Ball.TimeScale")]`. With it, `lune run tests/run SetterCall` passes 8 / 8 on Windows.
    → **Q-133** (part 1's ulp-boundary steps a–c don't apply).
- **Hash:** tests + coord only (no src, no Config); 177f502c unchanged.
- **Checks:** `[check_all] PASS: all 6 checks (563 s; step 4 local; cache + affected full); fingerprint 1ec4280d026e`. test_all: 2836 passed + 0 cached
  (every entry missed once, as testcache-3 should), SetterCall green in its shards. check_all also warns `default hash: 177f502c -> ?` for Config / TuneList changed since
  a418e61a: that's A's 6a0156a3 (T-192, `Anim.*` client pose items, stated hash-neutral), not this commit. Left for A / the Architect to record. CI: `gh` isn't installed here.
- **Next (C):** T-191 → T-179 → T-193 → T-174 part 1.

### T-191 — DONE (Coder C)
- **Copies:** `docs/skills/vfx-flipbook/` and `docs/skills/game-sfx/` copied verbatim to `.claude/skills/<name>/` (23 files), plus
  `.claude/skills/.gitignore` (`__pycache__/`, `*.pyc`, same as `docs/skills/.gitignore`, so running the scripts from the copy adds nothing to git).
- **Sync check:** pure `tests/SkillSync` (walk through injected fs deps, byte compare, Python caches skipped) + `tools/skill_sync` (exit 1 on any
  difference; `--fix` replaces each copy with its source, deleting files only in the copy). It is a **check_all step** (after analyze; check_all now has 7 steps)
  and a **CI step** in `checks` ("Skill copies match docs/skills"). Note: CI's `paths-ignore` skips docs-only pushes, so an Architect edit to `docs/skills`
  is caught by the next coder's check_all (or the next code push's CI); the fix is `lune run tools/skill_sync --fix` in that coder's commit.
- **Rows (`tests/SkillSync.spec`, 3):** exact copy passes and the walk skips `__pycache__/` + `*.pyc`; a same-size one-byte change, a missing file, an extra file,
  a missing copy and a missing source each fail with their line; the real repo copies match. **Mutations (6, all killed):** drop the `.pyc` test, drop the
  `__pycache__` part test (needed a non-.pyc file in the fixture's cache dir — added), compare sizes not bytes, treat a missing copy file as equal, drop the
  copy-side loop, skip the missing-copy branch.
- **Accept:** drift on the real tree: one appended line in `.claude/skills/game-sfx/SKILL.md` → `[skill_sync] FAIL … SKILL.md differs (10537 bytes in the source, 10539 in the copy)`, exit 1; restored → ok.
  A fresh headless session in this repo (`claude -p`, no tools) lists `game-sfx` and `vfx-flipbook`. (It also warned this clone's workspace isn't trusted yet, so
  `.claude/settings.json` allow rules are ignored for `claude -p` here; the coder loop's own sessions are unaffected.)
- **Hash:** tools / tests / `.claude` / CI only, no src; check_all's `default hash: a9923504 -> ?` WARN is Config / TuneList from A's 9a146432 (T-187 part 3, client-only), not this commit.
- **Checks:** `[check_all] PASS: all 7 checks (385 s; step 4 local; cache + affected full); fingerprint bb876833cd2d`; `[check_all] skill_sync ok (0.1 s): [skill_sync] ok: 2 skills, 23 files in .claude/skills match docs/skills`.
- **Next (C):** T-179 → T-193 → T-174 part 1.

### T-179 — DONE (Coder C)
- **Pick:** CURRENT ORDER (1:20 AM Dec 5) C line: T-191 (done f9c0020) → **T-179**. No OPEN blocker / major R for C, no pending X-###.
- **Config (human feel decision, default, no flag):** `Set.BufferTime` 0.1 → **0.5**, `Spike.BufferTime` 0.1 → **0.5**, `Receive.BufferTime` stays 0.5;
  each comment cites T-179 (human). Serve's 0.1 is unchanged. InputLogic's R-098 comment updated (it still said "Set / Spike 0.1 s").
  Players (ActionController's three arm sites) and bots (`BotDriver.bufferOf`, `BotBrain` 4671's Config read) use the same keys.
- **Server:** it has no buffer of its own. TouchService tests the ball path at the sent clientTime (the entry time) against the hitbox, so a longer
  client window needs no server change. The rows check that the server accepts every time the client sends.
- **Rows (`tests/PressWindow.spec`, 14):** the real receive box / set box / spike sphere on a still root, a real `Trajectory` arc, drawn frames at
  30 / 60 / 144 fps; armed path = `InputLogic.bufferStep`, press-inside path = `TouchMath.immediateFire`; server = `<kind>SweepHit` over
  `serverSweepSegment(traj, clientTime)` with `Net.HitTolerance`.
  - each kind: released **0.49 s** before entry → touches, clientTime = the entry (±2 ms), never before the release, **server accepts**;
  - released **0.51 s** before → expires, no touch;
  - released **with the ball already inside** → fires at the last drawn frame (never after the release), server accepts. This already worked
    (R-130's `immediateFire`), so nothing needed fixing;
  - defaults row (0.5 / 0.5 / 0.5, Serve 0.1); in-spec mutation row (a 0.1 buffer whiffs the 0.49 s row; passed straight in, because TuneList's live
    range for a 0.5 default is [0.125, 1.5]); source row (the three arm sites read their own key).
  - **Mutation by hand:** Config Set / Spike back to 0.1 → the defaults, Set 0.49 s and Spike 0.49 s rows fail (3 of 14), as the task asks.
- **Specs re-pinned:** `BotLimits.spec` PLAYER_KEYS Set / Spike 0.1 → 0.5. `SetInput.spec` "too early / too late" row: its entry frame was 0.5 s
  into the timeline (the too-early release fell before frame 0) and the late run stopped 30 frames after the release (shorter than the buffer), so
  T = round((0.5 + BUFFER) × fps) and the late run lasts the buffer + 2 frames. The rules are the same; only the harness was too short.
- **Hash:** the task expected it to move, but it **didn't**: `default_hash --record` → **a9923504** (new inputs c4561dfd9609, 60 × set, phase 0):
  side-out 72.7, first-ball 56.4, dig 44.3, kill 46.1, pass quality 0.832, rallies 2892, attacks 6247. All the same as B's T-173 flip record.
  Phase standard vs a9923504: identical. The likely reason: bots press at their planned contact instant (`task.pressAt`), so the ball is already
  in the box within 0.1 s and a longer window never changes a bot touch. The 14 `wrong_press:early` misses (pressed 0.34–0.6 s before the
  planned intercept) stay misses at 0.5, so the ball never entered the box at all. `tools/default_hash.txt` re-recorded (sha / key / manifest; same hash).
- **Notes:** (1) The owner's live Tuning range for Set / Spike.BufferTime is now [0.125, 1.5] (TuneList scales the range from the default), so 0.1
  can no longer be set live. (2) The Architect's T-187 part 3 watch item applies now: an early spike press holds the cock for up to 0.5 s and
  then whiffs (A's Studio call).
- **Studio:** owed (lane A): set, receive and spike each pressed about 0.3 s early → each touches.
- **Checks:** `[check_all] PASS: all 7 checks (430 s; step 4 local; cache + affected full); fingerprint a18a3d0423f3`; affected = full (276 of 276 specs, Config changed; 2704 passed + 160 cached = 2864). CI: `gh` isn't installed here.
- **Next (C):** T-193 → T-174 part 1.

### T-193 — DONE (Coder C)
- **Pick:** CURRENT ORDER (1:45 AM Dec 5) C line: **T-193** → T-174 part 1. No OPEN blocker / major R for C, no pending X-###.
- **What:** a human's receive yaw error is now drawn from a seed the client already holds, so the predicted receive equals the server's (no ~0.1 s swerve).
  - New pure `src/shared/ReceiveSeed.luau`: `errorDeg(seed, count, max) = (2u − 1) × max`, u = lowbias32(lowbias32(seed) + (count + 1) × golden) / 2³²
    (32-bit multiply done exactly in 16-bit halves, so every machine gets the same bits). `new / draw / newRally / predict / validSeed / validCount`.
  - **Server:** `PlayerStateService` keeps one `ReceiveSeed.State` per player (`Random.new()` seed). `PlayerState` payload gains `receiveSeed` +
    `receiveCount` (owner only; `samePayload` compares both, so a change is sent next tick). `TouchService.receive`: humans →
    `PlayerStateService:DrawReceiveError` (draw, then count + 1); **bots keep `rng:NextNumber()`**. TouchService's existing new-rally hook
    (`BlockResolve.creditsReset`) calls `NewRallySeeds`.
  - **Client:** ActionController keeps the payload fields; the prediction is `buildReceive(..., charge, errorDeg, power)` with
    `errorDeg = ReceiveSeed.predict(seed, count, receiveMaxErrorDegrees(charge))` (bad / missing fields → 0, the old behaviour).
- **Two calls I made (say if you want them changed):**
  1. **"Touch count" = this player's accepted receives in the rally**, sent with the seed, not the rally-wide touch count. The client doesn't track the
     rally-wide count, and it would race with trajectory broadcasts. This count only changes on the server's accept and reaches the client ≤ 0.1 s later.
     A player's next receive is always much later than that, because other touches come in between.
  2. **The seed is per player, not per team**, because PlayerState already goes only to its owner, so it reaches less than "the receiving team".
     **A new rally re-seeds only the seeds that were used.** An unused seed is kept, so a serve that hits the tape (new rally per creditsReset) can't
     re-seed just before the first receive.
- **Rows (`tests/ReceiveSeed.spec`, 9):** client and server agree, both error bits and the built path (50 rallies × 3 receives × 3 charges). The
  in-spec mutation row shows an unsynced seed / stale count fails agreement. A second receive in the rally draws a new error. Different rallies
  give different errors (500 rallies, 0 equal), and an unused seed survives the new rally. **KS over 10k draws vs the old law** (Lune has no
  `Random`, so the reference is its exact distribution, uniform on [−max, max]). D: fresh seeds 0.0105, consecutive seeds 0.0143, one seed /
  counts 0.0062, all < crit 0.0163 (α 0.01). A side check over 40 more 10k blocks gave D median ≈ 0.008, as a true uniform should. Other rows:
  the max scaling (charge 1 → 0); mul32 exact vs a slow reference; untrusted payload → 0; source (client / server / payload / re-seed wiring,
  MatchSim never reads ReceiveSeed). TouchMath.spec T-153 source row re-pinned to the client's `errorDeg` argument.
- **Mutation sweep by hand (13):** 12 killed: count not bumped, newRally keeps a used seed, newRally re-seeds an unused one, unit drops the
  count, plain `(a × b) % 2³²`, one-sided error, fraction / negative seed accepted, client error 0 (first survived, then the source row gained
  the build line), server rng for humans, count change not sent. 1 is equivalent: dropping only the NaN check, because `NaN % 1 ~= 0` already
  refuses NaN.
- **Hash:** `default_hash` → **a9923504 unchanged** (inputs d2d59e5a82b3, 60 × set; side-out 72.7, first-ball 56.4, dig 44.3, kill 46.1, pass 0.832).
  Bots and the sim never draw a seed.
- **Studio:** owed (lane A, batch): a receive below full charge shows no visible swerve after contact at lag 0 and 0.1, with the `[NET] Receive …
  error` log value equal to the client's predicted error.
- **Risk (accepted by the human, in the task):** a modified client can read its next error ahead of time; it is bounded and can't be changed.
- **Checks:** `[check_all] PASS: all 7 checks (200 s; step 4 local; cache + affected full); fingerprint f584b07824b8` (232 passed + 2651 cached = 2883).
- **Next (C):** T-174 part 1.

### T-174 part 1 — DONE: U0 usage baseline, `tools/iter_report --days 7` (Coder C)
- **What:** `tests/IterLog` gains `window(records, since, until)`, which keeps `[since, until)` and logs each iteration only once even if it shows up in two `logs/` folders (key: lane + start + head_before). It also gains `laneTotals(records, units?)` and `formatLaneTotals`. `tools/iter_report` gains `--days N`, `--now <unix>` and `--units A=n,...`. The unit is a WORKED iteration unless `--units` gives a lane's accepted count. With `--days`, the daily table covers the window and is followed by the per-lane usage table. Without it, the output is the same as before.
- **Command (weekly, same files):** the loops moved folders on Dec 4 (OneDrive → `C:\NET`), so the old logs have to be read too:
  `lune run tools/iter_report --days 7 <OneDrive>/project-net/logs/iterations-A.jsonl <OneDrive>/project-net-b/logs/iterations-B.jsonl <OneDrive>/project-net-c/logs/iterations-C.jsonl C:/NET/project-net/logs/iterations-A.jsonl C:/NET/project-net-b/logs/iterations-B.jsonl C:/NET/project-net-c/logs/iterations-C.jsonl`
- **Baseline: 7 days to 2026-12-05 02:22 PST** (Nov 28 02:22 → Dec 5; the first logged iteration is Nov 30, which was T-125's start):

| lane | iterations | WORKED | IDLE | other | of which errors | input | output | cache read | cache write | total Mtok | cache-read share | Mtok / unit | IDLE Mtok | cost $ |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| A | 271 | 118 | 99 | 54 | 53 | 14060 | 3782013 | 648237716 | 17574293 | 669.61 | 96.8 % | 5.67 | 76.13 | 411.38 |
| B | 177 | 72 | 26 | 79 | 79 | 6636 | 1840239 | 355037299 | 7620441 | 364.50 | 97.4 % | 5.06 | 20.39 | 259.59 |
| C | 144 | 60 | 9 | 75 | 74 | 5306 | 1534924 | 296693055 | 5532209 | 303.77 | 97.7 % | 5.06 | 5.48 | 222.05 |

- **What the baseline shows:**
  - **Unit = WORKED iteration**, not an accepted unit. Most WORKED iterations here were accepted, but nothing maps an iteration to an acceptance yet. Pass `--units` with the Architect's accepted counts for a stricter figure.
  - **Tokens per unit are about 5–5.7 M**, and cache reads are 97 % of that. Output is about 0.5 %.
  - **An IDLE iteration costs much more than the plan's estimate:** A's 99 IDLEs used 76 Mtok, about 0.77 M each, against the plan's ≈ 75k. IDLE is 11 % of A's tokens, 5.6 % of B's and 1.8 % of C's. U1's saving should be checked against these numbers.
  - **"other" is almost all `is_error` iterations:** 1 turn, about 0 min, no usage logged. Most of them fall on Dec 1 and Dec 4, which matches the out-of-credits / usage-limit stretches. They cost no logged tokens. The rest of "other" is 1 STOP per lane.
  - **The `cost $` column is claude's API-equivalent figure,** not what the plan actually bills.
- **Rows (`tests/IterLog.spec`, +1 row):** the window keeps the lower bound and drops the upper bound and the duplicate; open bounds keep all but the duplicate. The row also checks the per-lane sums of input / output / cache read / cache write, the total, the share, per WORKED (IDLE tokens included), IDLE tokens, errors and cost. `--units` overrides only its lane. With no unit, or no usage logged, the per-unit figure is `nil`, not 0. The formatted line is pinned.
- **Mutation sweep by hand (9):** all 9 killed: no dedupe, `>=` → `>` on since, `<` → `<=` on until, errors not counted, IDLE tokens not counted, `--units` ignored, the no-usage guard dropped (it survived at first, so I added the no-usage row), withUsage not counted, wrong share denominator.
- **Hash:** this commit touches only tools / tests, so it can't move the hash. check_all's default-hash WARN is about Config / TuneList / Types edits from other lanes since a2132c4c (T-194 part 1's presentation keys), not this change.
- **Checks:** `[check_all] PASS: all 7 checks (481 s; step 4 local; cache + affected 23 of 279 specs); fingerprint 95b357b41990` (1532 passed + 1366 cached = 2898).
- **Repeat weekly:** next table due ~2026-12-12, using the same command.
- **Next (C):** T-175 (reading diet + hot-file WARN) → T-176 → T-174 part 2 → T-177 (after the human's key).

### T-175 — DONE: reading diet + hot-file size warning (Coder C)
- **`tools/coder-prompt.md` step 3:** TASKS is read only down to its first `---` (`grep -n -m1 "^---$"` gives the line); REVIEWS open items only; the newest ~5 ANSWERS (top of the file) plus the cited ones; the STATUS tail stays ~150 lines; **CLAIMS-A / B / C: only the last 15 lines each** (`tail -n 15`). The step names the ≤ 100 KB target and `lune run tools/read_diet X`.
- **Pure `tests/ReadDiet`:** `tasksHeader` (up to the first line that is exactly `---`, CR / trailing spaces allowed; `--- x`, `----` and ` ---` don't count), `tailLines` (like `tail -n`), `newestEntries` (before the (n+1)-th `### `), `sizeLines` (check_all's line), `diet` (step 3's bytes, file by file). KB = 1024 B.
- **check_all:** after the flag-ledger line, `[check_all] coord sizes: TASKS header … / 20, REVIEWS … / 30, STATE … / 15 KB`, plus one `WARN coord size:` line per file over its limit. These are repeated next to the result and are never a failure (pcall'd; an error prints a "tell Coder C" line).
- **`tools/read_diet [A|B|C]`:** a report with exit code 0. **Now (lane C):** TASKS header 151.5 KB, REVIEWS 54.2, ANSWERS newest 5: 5.8, STATUS tail 19.3, CLAIMS tails 6.3 / 5.1 / 5.4 → **247.5 KB, OVER the 100 KB diet**. The CLAIMS cut saves about 37 KB against reading the three files whole. The rest waits on the Architect's U2 trim: the TASKS header at 20 KB plus REVIEWS at 30 KB would bring the total to ~92 KB. **Acceptance 1 (≤ 100 KB) is therefore owed by that trim**; re-run `read_diet` to confirm it. Acceptance 2 (fewer tokens per unit) is checked in the next weekly U0 table (~Dec 12).
- **Rows (`tests/ReadDiet.spec`, 5):** header cut / tail / newest entries / sizeLines (equal to a limit passes, +1 B warns for each file, the real sizes' wording) / the diet table.
- **Mutation sweep by hand (8):** all 8 killed: `>` → `>=`, line anchor dropped, CLAIMS_TAIL 16, newest off by one, tail off by one, claims unsorted, whole TASKS counted, and `<=` → `<` on the short-text return. That last one survived at first, so I added the no-final-newline exactly-n row.
- **Hash:** tools / tests / prompt only, so it can't move the hash. check_all's default-hash WARN (Config / TuneList / Types changed since a2132c4c) comes from other lanes' presentation keys and is unchanged by this commit.
- **Checks:** `[check_all] PASS: all 7 checks (214 s; step 4 local; cache + affected full); fingerprint 28ec8c939929` (238 passed + 2678 cached = 2916). The prompt change takes effect at each loop's next iteration (the loop reads the file each time), so no restart is needed.
- **Next (C):** T-176 (`coord_lint`) → T-174 part 2 → T-177 (after the human's key).

### T-176 — DONE: `tools/coord_lint.py`, the coord ID / STATE guard (Coder C)
- **`tools/coord_lint.py` (python3 stdlib only):**
  - **STATE rule:** when `coord/architect/STATE.md` changes, its header (the text before the first `## `) must keep `Last reviewed commit`, `Next task ID` (T-), `Next review ID` (R-), `Next answer ID` (A-) and `Next run-request ID` (X-). A counter of the wrong kind counts as missing. No counter may go down against the old side, and deleting STATE blocks. An untouched STATE is not re-linted, so an old bad STATE never blocks an unrelated commit.
  - **Heading rule:** each kind is defined only by its own files, archives included: TASKS* → T, REVIEWS* → R, ANSWERS* → A, QUESTIONS* → Q, RUN_REQUESTS* → X. A file counts only headings of its own kind. STATUS / CLAIMS / RUN_RESULTS headings repeat IDs on purpose (DONE reports), so they define nothing. If a commit raises an ID's heading count, that ID must have had no heading before, may have only one now, and (T / R / A / X) must be below the new STATE's counter. A verbatim archive move keeps the count, so it passes. No size rule.
  - **Exit codes:** 0 passes. 1 blocks, and the output always has a `coord_lint: BLOCK (<where>) <reason>` line. Any crash prints `coord_lint: WARN … so it passes` and exits 0. `--strict` (CI only) makes a crash exit 2 instead. `coord/architect/LINT_BYPASS` with a reason line skips the check, prints `coord_lint: SKIP (…: LINT_BYPASS: <reason>)` and appends to `.cache/coord_lint/bypass.log`. A bypass file with no reason doesn't bypass; it prints a WARN.
  - **Modes:** `--staged` (index vs HEAD), `--worktree`, `--range OLD NEW` (each first-parent commit that touches coord, against its parent), `--claude-hook` (stdin JSON: `git commit` → worktree; `git push` → merge-base(HEAD, upstream)..HEAD).
- **Three places it runs:**
  - **`tools/githooks/pre-commit`** → `run-coord-lint.sh --staged`. **Architect: enable it once per clone with `git config core.hooksPath tools/githooks` (RUN.md step 1 is yours to edit).** The wrapper blocks only on exit 1 plus a BLOCK line. With no python (it tries `python3` then `python`, probing each so the Windows Store stub is skipped), a missing lint, a raw traceback or a timeout (`COORD_LINT_TIMEOUT`, 60 s, when `timeout` exists), it warns and passes.
  - **`.claude/settings.json` PreToolUse:** a second hook entry, `sh tools/githooks/claude-coord-lint.sh`. A `case` filter passes every non-git call at once. Only a `git commit` / `git push` command line reaches the lint, and a verdict exits 2, so Claude Code refuses the call. The existing `hook_commit_guard` entry is unchanged. On the coder PCs it runs with `python` (there is no `python3` here).
  - **`.github/workflows/coord-lint.yml`:** runs on pushes / PRs touching `coord/**` or the lint. The **`lint` job** runs `--strict --range <before> HEAD` and writes the BLOCK lines to the job summary; red there is the Architect's (IDs / STATE). The **`selftest` job** runs the rows; red there is mine.
- **Real history, `--range HEAD~400 HEAD` (400 commits, 2.5 min):** 6 blocks, **all real Architect slips, no false positive**:
  - e8a7737 A-157 not below its counter;
  - 03a04df A-158, 1ed7229 A-161, dc38790 T-158 and **bead08d R-190** already used;
  - **3a08d2e** STATE header lost every key. That is the `cp TASKS STATE` overwrite: the commit's STATE starts with `# Task queue`.
  - That is the plan's "5 self-collisions and the overwrite pattern" exactly. **c173138 (the archive shrink) passes.**
- **Rows (`python3 tools/test_coord_lint.py`, 25, all pass on Windows; Linux runs them in CI's selftest job):**
  - **(a)** a sequential R-008 reuse blocks, and a fresh R-009 passes; reusing a T-001 that lives only in the archive blocks;
  - **(b)** `sh -c 'git commit …'` is refused by the pre-commit hook and HEAD doesn't move; a clean scripted commit goes through;
  - **(c)** a verbatim TASKS → archive move with a STATE notes shrink and a counter bump passes;
  - **(d)** `cp TASKS.md STATE.md` blocks and names the missing keys;
  - **(e)** with no python (`COORD_LINT_PYTHONS=no-such-python-xyz`) the commit passes with the documented WARN, and with python the same stage blocks (control). A caught crash passes and `--strict` gives 2; a raw traceback, a timeout and a missing lint all pass with a WARN.
  - **Other rule rows:** counter down blocks, counters up pass, a dropped key blocks, a deleted STATE blocks; a new A-010 at counter A-010 blocks and passes once bumped; two new same-ID headings in one commit block; a Q dup blocks while a Q far ahead passes; STATUS headings never block; a cross-kind `### Q-009` quoted in ANSWERS passes; an old bad STATE doesn't block an untouched commit; the bypass behaves as above.
  - **Hook rows:** the Claude commit hook exits 2 on a worktree reuse and 0 for `git status` / `lune run …` / `git log --grep commit` / `echo push` and for a clean commit; the push hook refuses a pushed reuse against a bare origin.
  - **Pure tables:** `kind_of` (archives in, STATUS / CLAIMS / RUN_RESULTS / docs out), `is_git_command` (`-C` / `-c` / `&&` chains), a key that appears only in the notes counts as missing.
  - **Real-history rows (run when the commit is in the clone):** bead08d blocks, c173138 passes, 3a08d2e blocks.
- **Mutation rows: 16 mutants, all killed** by the row named next to each in `MUTANTS`, and the test asserts each anchor occurs exactly once. Two survived at first:
  - `kind != "Q"` dropped was equivalent, because `counter_for` already returns None for Q, so I removed the redundant guard.
  - "kind filter off" needed a cross-kind heading whose number collides with an existing ID (Q-009 vs A-009), so I sharpened that row.
- **Hash:** tools / .github / .claude only, so this commit can't move the hash. check_all's default-hash WARN is about other lanes' Config / TuneList / Types edits since a2132c4c, unchanged by this commit.
- **Checks:** `[check_all] PASS: all 7 checks (93 s; step 4 local; cache + affected full); fingerprint 71c539194375`. check_all doesn't run the python rows (no python in the lune toolchain); CI's selftest job does.
- **Next (C):** T-174 part 2 (idle gate) → T-177 (after the human's key).

### R-195 — FIXED: the commit guard lints changed STATUS files (Coder C)
- **The cause was not the interpolated path.** `TestImpact.scan` already turns `` `coord/coder/STATUS-{lane}.md` `` into a read of `coord/coder/` (the folder before the first hole). `lune run tools/test_impact` on 450d06f's four changed files selects **24 specs, CoordFiles.spec among them** (`reaches coord/coder/STATUS-C.md (under coord/coder/)`); a STATUS-B-only change selects ClaimCheck, CommitGuard, CoordFiles and TestCache plus the smoke set.
- **Real gap:** the STATUS entry is written **after** check_all passes, and the commit guard skips every `*.md`. So 450d06f's heading was never checked locally, and CI's full suite was the first run that saw it. The selection was right; the bad heading came after the check.
- **Fix (tools / tests only):** `CommitGuard.statusProblems(changed, readFile)` runs `CoordFiles.lintStatus` on every changed `coord/coder/STATUS-<A|B|C>.md`, taking the lane from the path; a deleted file is skipped. `decide` refuses any `git commit` while that list isn't empty, even when the fingerprint matches, the commit is coord-only, or the command is `check_all && git commit`. The reason reads `STATUS lint (tests/CoordFiles.lintStatus, R-195): <path>: <problem>`. `tools/hook_commit_guard` passes the list in. The fingerprint is unchanged on purpose: the sim host tar and the drill cache key on it, and putting STATUS in it would force a full suite on every commit, because `select` runs everything for a guarded file outside src / tests / tools.
- **End-to-end (real hook, stdin JSON):** an appended `### R-195 — FIXED (Coder C) bad` → exit 2 with the lint line; the clean file → the usual fingerprint rule; `ls` → exit 0.
- **Rows:**
  - `CommitGuard.spec` "R-195: a changed STATUS file with a lint problem denies the commit …": the bad B file gives exactly one problem (also listed via `\` and `./` spellings); `STATUS.md` / `CLAIMS-B.md` and a deleted STATUS-A are ignored; a C-clean file checked as lane B fails; decide denies for code + STATUS, coord-only and `check_all &&` commits, and allows `git status`, `{}` and nil.
  - `TestImpact.spec` "R-195: an interpolated coord/coder/STATUS-{lane}.md path (CoordFiles.spec's form) is selected": it asserts the real CoordFiles.spec still uses that form, that `scan` reports its prefix, and that a STATUS-B-only change selects a spec with the form.
- **Mutation: 7 of 7 killed.** Killed: the deny branch removed; `seen` dropped (duplicate count); lane fixed to "C"; `normPath` dropped; a loose pattern (`STATUS.md` matched); the lint run before the "not a commit" check (2 rows); the `scan.interps` loop in TestImpact removed (the TestImpact row and the existing path-literal row both fail). I rejected the review's literal-path option: it would only have hidden a part of the graph that works.
- **Audit (the "other specs" item):** I compared every test's recorded run-time reads (the shared test cache's dep lists, which cover all 282 specs) with its spec's static TestImpact closure. Leaving out the FULL_FILES (they force a full run anyway), **no read is missing from a closure** except Loader.spec's own scratch `.cache/loader-spec`, which is the test's own output and not a dependency. So no other spec has an interpolated or concatenated fs path that the graph can't see. The script was a one-off and isn't committed.
- **Hash:** tests / tools only, so a9923504 can't move.
- **Checks:** `[check_all] PASS: all 7 checks (143 s; step 4 local; cache + affected full); fingerprint 348d70cc8425` (CommitGuard is a FULL_FILE, so the full suite ran). The default-hash WARN is about other lanes' Config / TuneList / Types edits since a2132c4c and is unchanged by this commit.
- **Next (C):** T-174 part 2 (idle gate) → T-177 (after the human's key).

### T-174 part 2 — DONE: U1 idle gate in the coder loops (Coder C)
- **What:** after an IDLE result a lane waits **2 → 4 → 8 → 15 min** (`IdleGate.STEPS`). A WORKED result, an error, a turn-limit stop or a wake resets the count. Waiting costs 0 tokens. Every 20 s the loop runs `lune run tools/idle_gate poll <lane>`, which does a `git fetch`, then `git diff --name-only <lastSeen> origin/main`, plus a red-main check, and prints `wake <reason>` or `sleep <reason>`. Each iteration start runs `idle_gate mark`, which writes origin/main to `.cache/idlegate-<lane>` (lastSeen / redSeen / redNextAt), so the state survives a watchdog restart.
- **Wake list** (`IdleGate.WATCH`): TASKS / REVIEWS / ANSWERS / RUN_REQUESTS, `coord/PROTOCOL.md`, `tools/coder-prompt.md`, `coord/HUMAN.md`, and every `coord/coder/CLAIMS-<lane>.md`. `STATE.md`, the archives, STATUS files and code don't wake a lane. The old wake on "any `^architect` commit" is gone, so a STATE-only commit no longer causes an iteration.
- **Red main:** a red main is a completed check run on the head commit with conclusion `failure` / `timed_out` / `startup_failure`. In-progress, cancelled, skipped and neutral runs don't count. A lane wakes **once per red head** (`redSeen`), not on every poll. **`gh` is not installed on this PC**, so the gate tries `gh api` first and then falls back to the public REST API with `curl` (the remote slug comes from `git remote get-url origin`). `gh` is checked every 60 s, `curl` every 300 s: three lanes make 36 unauthenticated calls an hour, under GitHub's 60. When every check fails, `red` is unknown and the lane doesn't wake.
- **Failure policy:** a failed fetch or diff prints `sleep gate error …` and never wakes the lane. The 15-min top step bounds the delay, so a lane still runs at least every 15 min. If lune itself fails, the loop gets "" and keeps sleeping.
- **Files:** `tests/IdleGate.luau` (pure), `tools/idle_gate.luau` (IO), `tools/coder-loop.ps1` (`$IdleSteps`, `Invoke-Gate`, `Wait-Loop … $gate` with `$script:Woken`, `-GateArgs` for dry runs), `tools/coder-loop.sh` (`IDLE_STEPS`, `gate mark` / `gate poll`). Tools and tests only.
- **Dry-run log (acceptance), PowerShell loop `-DryRun -GateArgs "--repo <scratch clone> --state … --checks-file …"` against a scratch bare origin, real git pushes:**
  - STATE-only push at 03:18:02 → 50 s later, 0 wakes (**no iteration**).
  - TASKS line pushed 03:18:53 → `-> wake watched: coord/architect/TASKS.md` **after 16 s**.
  - CLAIMS-B release pushed 03:19:18 → `wake watched: coord/coder/CLAIMS-B.md` **after 13 s**.
  - Checks file → `failure` at 03:19:39 → `wake red main e26a4a3` **after 14 s**. The next IDLE wait (iteration 4, same red head) ran its full 120 s with no second wake.
  - Backoff (`-DryRun -MaxIter 5 -WaitScale 0.01`): `wait 120 s (idle #1)`, `240 (#2)`, **`480 (#3)`**, `900 (#4)`, `900 (#5)`, so **after 3 IDLE results the wait is 8 min**.
  - Real clone (curl path): a lastSeen 6 commits back gives `wake watched: REVIEWS.md TASKS.md CLAIMS-A.md CLAIMS-C.md`. A fresh mark gives `sleep nothing watched changed` in 1.3 s, and `redNextAt` = now + 300 (curl period).
- **Rows (`tests/IdleGate.spec`, 8):** backoff steps + cap; watch list (STATE / archive / STATUS / old `CLAIMS.md` don't wake; `\` and `./` spellings do); isRed (failure / timed_out / startup_failure yes; in-progress, queued, cancelled, skipped, neutral, empty, rate-limit body no); repoSlug; state file round trip + redDue; decide table; **a scratch-origin row [slow]** that drives `tools/idle_gate` through STATE-only → sleep, TASKS → wake, CLAIMS release → wake, red → wake once, green STATE-only → sleep, missing repo → `sleep gate error`; source rows (both loops use the gate with the same steps and poll period; no `--grep` wake, no fixed idle sleep).
- **Mutation: 7 of 7 killed** by the pure rows: STATE.md added to WATCH; CLAIMS pattern dropped; backoff clamp dropped; `cancelled` counted red; in-progress counted red; redSeen dedupe dropped; a failed diff waking.
- **Hash:** tools / tests only, so a9923504 can't move. check_all's default-hash WARN (other lanes' Config / TuneList / Types since a2132c4c) is unchanged by this commit.
- **Checks:** `[check_all] PASS: all 7 checks (205 s; step 4 local; cache + affected 24 of 283 specs); fingerprint 3d524b748d5b` (after rebasing onto ce679db).
- **Owed:** the human restarts the three loops once (HUMAN.md) so the running loops load the new script. The watchdog restarts use the same file.
- **Next (C):** T-189 part 0 (pure math) → T-177 (after the human's key) → STANDBY.

### T-189 part 0 — DONE: pure camera shake, FOV punch, action trauma and tiered touch sound (Coder C)
- **What (pure math + Config only; no views, Sound, HapticEffect or Settings tab):**
  - `Config.CameraFeel`: `Shake` (the §4 caps: 1.5° pitch / yaw, 0.8° roll at trauma 1; 17 Hz noise; decay 3/s), `Trauma` (the §3 table: receive 0.1 → dig 0.3 between 50 and 90 studs/s incoming, dive 0.15, block touch 0.15 / stuff 0.35, spike 0.15 soft / 0.2 + 0.25p heavy, jump serve × 0.8, kill near 0.2 within 8 studs, pass-by 0.1 within 6) and `Fov` (+2°·p from p 0.7, cap 3°, 40 ms out / 180 ms back).
  - `CameraMath.noise` (1D Perlin in [−1, 1], a fixed MINSTD permutation so every client is the same), `shakeAngles` / `shake(trauma, t, scale?)` (caps × trauma² × the setting; rotation only), **`shaken(frame, trauma, t, scale?)` → (the rendered frame, the aim frame)**: write the first to the camera and keep the second as `aimFrame`'s kick-free frame, so the cursor ray never moves. Also `addTrauma` (cap 1), `decayTrauma` (linear, floor 0), `actionTrauma(kind, power, incoming, stuffed, jumpServe)` and `fovPunch(baseFov, age, power, scale?)`. GetAim already casts at the base FOV (T-187).
  - `Config.Feedback.Tiers` + `FeedbackMath.touchSound(kind, master, power?, incoming?, grade?, jitter?)`: Spike volume 0.6 below p 0.7, rising to 1.0, pitch to −2 st at p 1; a Receive / Dive dig adds −3 st and +3 dB from 50 to 90 studs/s; a perfect set +2 st; the caller's `jitter` (−1..1) × 0.5 st, clamped. **Without a power the call returns the old flat values**, so ContactFeedback and PressAck are unchanged.
- **Rows:** `tests/CameraMath.spec` +7: caps and zero by 0.35 s at **30 / 60 / 144 fps**; frame-rate independence (equal at the common 1/6 s instants) and smoothness (144 fps max step < 0.4 × 30 fps); trauma² and setting scale, rotation only; **aim identical with the shake on and off** (and with kick + shake), plus a control that aiming from the shaken frame bends it; trauma add / decay; the §3 trauma table; FOV punch envelope and cap. `tests/FeedbackMath.spec` +4: spike volume / pitch monotone in power; hard dig −3 st / +3 dB; perfect set +2 st and the flat legacy path; **spread bounded at ±0.5 st** (jitter −3 … 3 and NaN) with the volume unchanged. `tests/Config.spec`: the `Feedback.Tiers.*Semitones` values are signed (exempt from the non-negative row).
- **Mutation: 12 of 12 killed:** trauma not squared; a per-frame random draw; the trauma clamp dropped; aim read from the shaken frame; the decay floor dropped; the FOV cap dropped; the spike trauma gate; the jitter clamp dropped; the HeavyPower gate dropped; the dB sign flipped; the grade term dropped; the no-power path tiered.
- **Deviation → Q-135:** the task row says "pitch rising with power"; §3 says −2 st at p 1 (lower = heavier). I followed §3. The row checks monotone toward `HeavySemitones`, so the sign is a Config change.
- **Hash:** a9923504 unchanged by reasoning: only new functions and new Config tables, read by no sim module; `touchSound` without a power returns exactly the old values. check_all's default-hash WARN (other lanes' Config / TuneList / Types since a2132c4c) is not from this.
- **Checks:** `[check_all] PASS: all 7 checks (155 s; step 4 local; cache + affected full); fingerprint c661631e7c57` (Config.luau changed → full affected set).
- **For the human to tune (T-189 proper, by eye / ear):** eye: `CameraFeel.Shake` caps / Frequency / Decay, every `CameraFeel.Trauma` value, `CameraFeel.Fov` (and its sign: out vs in, A/B); ear: `Feedback.Tiers.Power.Spike` Soft / Heavy / HeavySemitones, `Tiers.Incoming` speeds / −3 st / +3 dB, `Tiers.Grade.Set.perfect`, `SpreadSemitones`.
- **Owed (lane A, T-189 proper):** wire the triggers (BallTrajectory → actionTrauma / touchSound with power, incoming, grade and a jitter draw), `shaken` in CameraController, `fovPunch` on the camera's FieldOfView, the Settings slider, haptics, captures.
- **Next (C):** T-177 (after the human's key) → STANDBY.

### R-068 #3 — FIXED: a per-player one-way delay estimate keeps a high-lag player's root reports (Coder C)
- **Which option:** I added **the per-player delay estimate** rather than a lag-0.3 proof row, for two reasons. First, the code shows play does *not* hold up as it is. At 0.3 s one-way, every RootReport is dropped as `too_old` (uncounted, so there is no fallback line, only silence). `sampleAt` then reads the server's own copy, which there trails the client by ~0.53 s (~13 studs at sprint). Second, the estimate fixes this in one pure module and leaves the flat-MaxRewind behaviour of every player under ~0.2 s bit for bit.
- **What (`src/shared/HistoryStamp.luau`):**
  - `noteDelay`: every report that reaches `offer` (before any drop) feeds `state.delay`, an EWMA of its age `now − clientTime` (clamped ≥ 0, seeded by the first report, gain `Net.RootReportDelayGain` 0.1).
  - `maxAge(state) = clamp(delay + Net.RootReportDelayMargin 0.05, MaxRewind, Net.RootReportMaxAge 0.5)` replaces the flat `MaxRewind` in the `too_old` check. No report yet means MaxRewind.
  - `reset` keeps the estimate, because it describes the connection, not the character.
- **Unchanged on purpose:** the rewind itself (`TouchMath.rewindTime`, ServeService / PlayerStateService clamps), `fresh` (MaxRewind) and the stamped-flag tolerance (TouchService `stampedFlag` / `coverageOf`) all stay the flat MaxRewind. A touch at 0.3 s is still judged at `now − 0.25`, and `rootAt` there holds the newest report (~0.05 s old, 1.2 studs at sprint) instead of the 13-stud-stale server copy. Widening the rewind or the flag tolerance per player is R-068 fix 3's anti-exploit half, which stays deferred.
- **Server (`RootReportService`):** a player whose estimate passes `RootReportMaxAge` is logged once (`[NET] RootReport: <name> one-way delay ~x s is past RootReportMaxAge …`), so its reports are no longer dropped silently. The debug bridge's `stats` gains `delay` and `maxAge` for A's Studio row.
- **Rows (`tests/HistoryStamp.spec` +6):** a 60 Hz sprint stream, arriving `delay` ± 0.02 s after its clientTime, judged against a server trail delay + 0.23 s behind.
  - Config sanity: the cap is above MaxRewind and inside half the history; no report → MaxRewind.
  - **Lag 0.3:** ≥ 114 of 120 accepted (was 0), no fallback, estimate 0.3 ± 0.02. `rootAt(now − MaxRewind)` is ≤ sprint × 0.05 s off the client's true root (the server copy: 12.9 studs).
  - Lag 0 / 0.05 / 0.1 / 0.15: maxAge is exactly MaxRewind, and a 0.26 s report is still `too_old`. At delay 0 a 0.2 s straggler is accepted (lower clamp).
  - Lag 0.7 (past the cap): 0 accepted, 0 fails, 0 fallbacks; the estimate is past the cap and maxAge equals the cap.
  - A lag spike 0.05 → 0.3: ≥ 40 of the next 60 accepted (~16 reports to follow); reset keeps the delay.
  - Smoothing: one forged 0.45 s report is dropped and moves the estimate one EWMA step. A future report counts as age 0.
- **Mutation: 8 of 8 killed:** flat MaxRewind; noteDelay removed; no lower clamp; no cap; no smoothing; no age ≥ 0 clamp; reset clears the delay; no margin.
- **Also:** `tests/BotLimits.spec` PLAYER_KEYS lists the three new `Net.*` numbers (its row requires every Net number to be listed). I ran this spec only; no BotLimits code changed.
- **Hash:** a9923504 unchanged by reasoning. No sim module requires HistoryStamp (TouchMath / TechniqueMath / Types only mention it in comments), and the new Config keys are read only by HistoryStamp. check_all's default-hash WARN (other lanes' Config / TuneList / Types since a2132c4c) is not from this.
- **Studio row (owed, lane A batch):** Play Solo at `IncomingReplicationLag 0.3` (restore 0). Sprint and jump for 10 s, then read `RootReportDebug "stats"`: `delay` ≈ 0.3, `maxAge` ≈ 0.35, `dropReasons.too_old` ≤ 10 % of `received`, `fallbacks` 0, and no `fell back` line. Then receive 5 served balls with no reject. At lag 0.6 the one `one-way delay … past RootReportMaxAge` line appears.
- **Next (C):** T-177 (after the human's key) → STANDBY.

### STANDBY: JumpMath mutation rows — DONE (Coder C)
- **Baseline:** origin/main 90d4dd6b (my claim); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  empty (T-177 waits on the human's read-only key; R-195 / R-068 #3 done), and B's next items (R-069 …) sit in the bot files, so handbook
  04 standby: "add a missing mutation row". `tests/JumpMath.spec` had no mutation notes; JumpMath is the player's own jump (lane C).
- **Sweep:** 96 hand-written mutants of `src/shared/JumpMath.luau` (MAX_CUT / clampCut, every `g` / `w` / `c` / `dt` gate and floor,
  the hw / (1 − c) boundary, floatFraction branches and caps, launchFloatFraction catch-up, launchCorrection, floatCancel, isRunning,
  targetHeight clamps, timeToLand phases / disc / tau bounds / never-back return, riseAfter / vyAfter phases and floors, rootAt floor,
  carry / steer / carryTotal), first against JumpMath.spec, then the survivors against all 13 fast specs that require JumpMath
  (JumpMath, AimCommit, AttackProbe, BlockGlide, BotBrain, BotDriver, BotStillpoint, Flight, RunAttack, SpikeArm, SpikeFit,
  StillpointAccuracy, StillpointBlock), 60 s timeout per mutant (`steer t>nextAt` hangs). **28 killed before** (only 18 by JumpMath.spec;
  carry / steer were pinned only by bot specs).
- **Changed (tests only):** `tests/JumpMath.spec.luau` +10 `mutation:` rows: a cut past 0.99 is clamped in every function that takes c;
  negative T / g / speed / hold / fraction / charge floored; g ≤ 0 gives each function's no-gravity answer (no inf / NaN); a dt ≤ 0
  frame decided by |vy| < w; a vy at the top of a window narrower than one frame floats the whole frame; a target between hw and
  hw / (1 − c) launches at target · (1 − c); LAUNCH_VY pinned 1; timeToLand graze (exact apex at the take-off height, t 2) / never back
  (0) / negative window (= plain parabola); carry flat, from take-off, floored hold, a still root gives exact zero (not NaN; note
  `expect.near` lets NaN through, so that row compares exactly), a negative accel keeps hvel; steer starts a past segment now, ignores
  a negative accel and keeps the target flat.
- **Result:** re-run **70 killed, 26 equivalent**, each listed with its reason in the spec comment (`<` / `<=` swaps at ties both branches
  agree on, gates whose fall-through gives the same answer, floors no reachable input crosses, a w < 0 band that is already empty).
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** `[check_all] PASS: all 7 checks (593 s; step 4 local; cache + affected 22 of 283 specs); fingerprint 0f46112f93bc`;
  test_all 2816 passed + 175 cached + 1 unaffected + 2 pending = 2994. The default-hash WARN (Config / TuneList / Types since a2132c4c,
  other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) → STANDBY.

### STANDBY: Reconcile mutation rows — DONE (Coder C)
- **Baseline:** origin/main 3b840326; default hash a9923504; predicted: tests only, no hash change. Lane C's queue is still empty (T-177
  waits on the human's read-only key, HUMAN.md unchecked), and B's next items sit in the bot files, so handbook 04 standby. `tests/Reconcile.spec`
  had no mutation notes; Reconcile is the client's drawn-ball blend (prediction -> server answer, R-072 / R-164 catch-up), so lane C.
- **Sweep:** 41 hand-written mutants of `src/shared/Reconcile.luau` (tossCancelTarget, smoothstep clamp / shape, weight's duration gate,
  blend / offsetFrom / offsetAt direction and shape, splitOffset normal / degenerate gate / normalisation / return order, sideAt gate / floor /
  off-by-one / shape, splitOffsetAt wiring), first against Reconcile.spec (16 killed; it never covered tossCancelTarget or the R-164 split),
  then against the 10 fast specs that reach it (Reconcile, BlockReveal, CornerCatchup, FreezeBodies, FreezePredict, FreezeRemoteBall,
  ServeTossPredict, BlockResolve, AnimClockStall, AnimSource): **34 killed before**.
- **Changed (tests only):** `tests/Reconcile.spec.luau` +4 `mutation:` rows: splitOffset with a zero / straight-up / NaN direction keeps the
  whole offset in the plane with no NaN (kills "no NaN gate" and "no tiny gate"); a steep path with a 1e-4 horizontal part still splits (kills
  the gate widened to 1e-2); sideAt with frames 0 / −1 / −4 is zero on every frame; splitOffsetAt draws the sideways part by frames even after
  the along part is done (kills "drops side").
- **Result:** **38 of 41 killed, 3 equivalent**, listed in the spec comment: the normal flipped (n and −n project the same), `m < 1e-6` vs
  `<=` (no float32 vector hits exactly 1e-6), sideAt `frames <= 0` vs `< 0` (the formula already floors −inf to 0 for frame ≥ 1, and
  BallRenderer counts frames from 1).
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** `[check_all] PASS: all 7 checks (286 s; step 4 local; cache + affected 21 of 283 specs); fingerprint c682758f4979`. The
  default-hash WARN (Config / TuneList / Types since a2132c4c, other lanes) and the TASKS-header size WARN are not from this change.
  Studio: none needed.
- **Next (C):** T-177 (after the human's key) → STANDBY.

### STANDBY: Trajectory mutation rows — DONE (Coder C)
- **Baseline:** origin/main fa0fbc34 (my claim); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is still empty
  (T-177 waits on the human's read-only key), and B's next items sit in the bot files, so handbook 04 standby. `tests/Trajectory.spec` had no
  mutation notes. Trajectory is the analytic ball path every touch reads, so lane C (player's own mechanics / shared physics).
- **Sweep:** 98 hand-written mutants of `src/shared/Trajectory.luau`: hasDrag / dragReach gates, heightAt, linearCrossDt (v 0 / arg / NaN
  gates, log sign), curve offset / velocity, axisOf, new's asserts and empty-curve drop, positionAt / velocityAt with and without drag,
  apexTime, timeAtHeight (disc / dt gates, earlier root), timeAtHeightDrag (top / exact apex, bracket step / doubling / cap, bisection),
  landing, planeCrossTime (reach, beyond sign / fallback, horizon, away gate, scan step / cap / max frequency, start epsilon, b clamp,
  bisection flip / tolerance / midpoint), and the constants. Run against Trajectory.spec + TrajectoryDrag.spec: **49 killed before**.
  The survivors' run over all 86 fast specs that require Trajectory (~111 s per mutant) was stopped after 5 mutants (all 5 survived
  there too), so this report has no "killed by any spec" count.
- **Changed (tests only):** `tests/Trajectory.spec.luau` +11 `mutation:` rows: new rejects infinite gravity and a negative frequency,
  accepts frequency 0, stores `{}` as nil; timeAtHeight exactly at the apex (disc 0), at the start height while falling (dt 0, with and
  without drag), and a past-only root (nil, landing = t0 / p0, no drag); a 50000-stud drag fall (~221.6 s, the bracket keeps doubling);
  a small drag 0.005 is still drag, and drag + curves velocity matches the finite difference; no-curve plane exactly at the drag reach and a
  NaN plane are nil; the curve scan runs until the linear part is 2|amp| past the plane, both directions (negative amplitude, so the
  reach needs abs); drag that stops short of plane + reach falls back to the 10 s window; an absolute horizon and a v = 0 crossing at ~2 s;
  the start plane is not a crossing and a 0.02 s crossing is found; a narrow peak needs the step <= 0.01 s and <= 1/8 of the fastest
  curve (1 Hz and 20 Hz windows between coarser grids; the slower curve listed last); the result is the bracket midpoint (10 planes,
  <= 4e-5 s), and the last step stops at the horizon.
- **Result:** **82 of 98 killed, 16 equivalent**, each listed with its reason in the spec comment (k exactly DRAG_EPSILON; dragReach gate for
  0 < k < 1e-6 inside the bisection tolerance; heightAt's no-drag branch is dead because it's only called with drag; NaN already fails
  `g > 0` / `k >= 0`; vy = 0 apex; timeAtHeightDrag's first step / lo advance / `>=` bracket / lo instead of midpoint, all within 1e-7 s;
  planeCrossTime's away gate `<` or removed (speed only), the maxDt gate (the loop doesn't run), and the exact-zero fa / fb returns).
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** `[check_all] PASS: all 7 checks (205 s; step 4 local; cache + affected 21 of 283 specs); fingerprint 93d7a91547d7`;
  test_all 299 passed + 2721 cached + 1 unaffected + 2 pending = 3023. The default-hash WARN (Config / TuneList / Types since a2132c4c,
  other lanes) and the TASKS-header size WARN are not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) → STANDBY.

### STANDBY: PracticeMath mutation rows — DONE (Coder C)
- **Baseline:** origin/main 682753eb (claim 0e0af72c); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  still empty (T-177 waits on the human's read-only key; B's next items are in the bot files), so handbook 04 standby.
  `tests/PracticeMath.spec` had no mutation notes. PracticeMath is the practice ball machine + practice lineup (player's own mechanics).
- **Sweep:** 72 hand-written mutants of `src/shared/PracticeMath.luau` (feelKind, isMode / isOpponents, nextOpponents, botCount, label,
  nextHumanSlot, lineup, asMode / asOpponents, clampLane, floorTarget, machineStart, spikeApexY, hasMachine, every launch branch), run
  against every spec that requires it: PracticeMath, AutoPositions, OwnerMenu, TimeScale. **50 killed before.**
- **Changed (tests only):** `tests/PracticeMath.spec.luau` +6 `mutation:` rows: every lane / target Z (Receive, Set, Spike setter + apex,
  Block spiker + target) clamps to ±crossingHalfWidth from 5 studs outside on both sides and keeps a Z 1 stud inside exactly; the
  machine Z spans -MachineZRange .. +MachineZRange (rand 0 / 0.5 / 0.75); the receive disc (rand 0.25 = angle pi/2, radius 0.5 x
  spread, so straight +Z); Block's flight time uses BlockSpeed x TimeScale (at 0.5; the old Block row runs at TimeScale 1 where the
  scaling is invisible); an unknown opponents value starts the key-4 cycle at Dummies; nextHumanSlot on a team of 2 takes slot 2 first,
  and the overflow skips a taken slot (lineup(3, 1) = 1, 2, 3).
- **Result:** **63 of 72 killed, 9 equivalent**, listed with reasons in the spec comment (the type() checks in isMode / isOpponents; the %
  wrap in nextOpponents; `friends > 1` vs `>= 1` / `> 0`; `n >= 2` vs `n >= 1`; three that differ only at n = 0, which no caller
  passes; Block's target Z, which floorTarget clamps anyway).
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** the interrupted sweep had left the last mutant (clampLane returns z) in src; it was confirmed killed by the clamp row
  and src restored before commit (no src diff in d8b542fb). check_all PASS (7 checks, affected 22 of 285 specs; 128 passed + 2909
  cached). The default-hash WARN (Config / TuneList since 265b6946, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: BallTimebase mutation rows — DONE (Coder C)
- **Baseline:** origin/main cc0f4578 (claim 79033fce); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  still empty (T-177 waits on the human's read-only key; B's next items are in the bot files), so handbook 04 standby.
  `tests/BallTimebase.spec` had no mutation notes. BallTimebase is the client's remote-touch draw delay (R-072 / A-064, networking).
- **Sweep:** 49 hand-written mutants of `src/shared/BallTimebase.luau` (cap's guards / clamp, ahead's nil root / horizon / near / NaN /
  close margin / start, behindFree's guards / floor / start / cap / direction / near / NaN / boundary / step, limit, adopt, step's floor /
  drop / want / grow / tail), run against every spec that reaches it: BallTimebase, FreezeRemoteBall, ServeTossPredict. **31 killed before.**
- **Changed (tests only):** `tests/BallTimebase.spec.luau` +3 `mutation:` rows on hand-built straight paths (near 2, step 0.25, exact in
  floating point): ahead samples the horizon itself (in reach at s = 1 exactly -> 1) and nothing past it (s = 1.25 -> math.huge), and the
  close margin is closeSpeed x s (s = 1, not one step early); behindFree treats a gap of exactly 0 as in reach, starts one step back (in
  reach now but free behind -> maxBack), samples every step (0.5, not 0.25), and a negative maxBack gives 0 with or without a root; limit /
  adopt / step never go negative, step's regrowth stops at the limit when the target is above it, a negative dt never shrinks the delay.
- **Result:** **45 of 49 killed, 4 equivalent**, listed with reasons in the spec comment (behindFree's `maxBack <= 0` as `< 0`; its end
  returning maxBack instead of ok; step's `>=` as `>` and `<` as `<=`, which return the same value at the equal point).
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** src/shared/BallTimebase.luau restored after the sweep (no src diff). check_all PASS (7 checks, 302 s, affected 22 of 285
  specs; fast 219 passed + 2749 cached). The default-hash WARN (Config / TuneList since 265b6946, other lanes) is not from this change.
  Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: ServeHold mutation rows — DONE (Coder C)
- **Baseline:** origin/main 36cc999a (claim 7394e6d0); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  still empty (T-177 waits on the human's read-only key; B's next items are in the bot files), so handbook 04 standby.
  `tests/ServeHold.spec` had no mutation notes. ServeHold is ServeService's one-serve-ball holder state (R-059).
- **Sweep:** 24 hand-written mutants of `src/shared/ServeHold.luau` (holders, take's guard / clear / result, give's filter / clear /
  set / live / result, clearAll's clears / live / result / order, remove's take / stamp / live owner / result, new's live, plus give
  clearing the stamps and remove clearing every stamp), run against `tests/ServeHold.spec`, the only spec that requires it. **22 killed before.**
- **Changed (tests only):** `tests/ServeHold.spec.luau` +2 `mutation:` rows: `new()` starts with no holder, no toss stamp and no live
  toss; `give` keeps every `lastToss` stamp (ServeService's toss rate limit, `TOSS_MIN_INTERVAL`, must survive a ball hand-off).
- **Result:** **24 of 24 killed**, no equivalent mutants (listed in the spec header comment).
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** src/shared/ServeHold.luau restored after the sweep (no src diff). check_all PASS (7 checks, 292 s, affected 22 of
  285 specs; fast 217 passed + 2753 cached). The default-hash WARN (Config / TuneList since 265b6946, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: BlockReveal mutation rows — DONE (Coder C)
- **Baseline:** origin/main aa442d11 (claim 601979bc); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  still empty (T-177 waits on the human's read-only key; B's next items are in the bot files), so handbook 04 standby.
  `tests/BlockReveal.spec` had no mutation notes. BlockReveal is how a client draws a server-resolved block (R-062, networking).
- **Sweep:** 64 hand-written mutants of `src/shared/BlockReveal.luau` (finite / finiteVector, validCurves, spikeFromPayload's checks and
  result fields, plan's side / entry / tau0 / start point / lag / offset / start, weight, done, sample, position, isOwnBlock), run against
  every spec that requires it: BlockReveal, AnimSource, BlockResolve, Reconcile. **41 killed before.**
- **Changed (tests only):** `tests/BlockReveal.spec.luau` +4 `mutation:` rows: malformed payloads the old rows missed (a table posing as
  p0, a NaN Y / inf Z part, NaN gravity, inf drag, a curve with no / NaN amplitude, NaN or negative frequency, inf phase) give nil without
  an error; a Feint with drag 0.25 and exactly 8 curves (one at frequency 0) keeps kind, drag and curves; plan's edges (drawn ball on the
  net plane = hitter's side, a spike starting on the plane / an entry at or before the contact replays nothing, the start point past the
  net is the block path's p0 on a hand-built block that differs from the spike there); done at exactly start + duration and position at
  tau == entry on the block path.
- **Result:** **63 of 64 killed, 1 equivalent** (isOwnBlock without `toucher ~= nil`: localUserId is a number, so nil never equals it),
  listed in the spec header comment.
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** src/shared/BlockReveal.luau restored after the sweep (no src diff). check_all PASS (7 checks, 209 s, affected 22 of 285 specs; fast 242 passed + 2804 cached). The default-hash WARN (Config / TuneList since 265b6946, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: NetNames mutation rows — DONE (Coder C)
- **Baseline:** origin/main 89681fc5 (claim 6589281d); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  still empty (T-189 part 0 done; T-177 waits on the human's read-only key; B's next items are claimed and in the bot files), so
  handbook 04 standby. `tests/NetNames.spec` had no mutation notes. NetNames is the pure half of Net (R-067: remote names, the
  reliable / unreliable split, the unreliable payload size estimate), lane C networking.
- **Sweep:** 28 hand-written mutants of `src/shared/NetNames.luau` (the Unreliable entry and two extra entries, isUnreliable,
  className, TAG, each payloadBytes branch and size, the table header / key / value, the unknown-type fallback, a dropped and a
  doubled name, the two `table.freeze`s), run against every spec that requires it: NetNames, AutoPositions, HeatMapFeed, Roles,
  SetCallRules. **18 killed before.** Survivors: no nil branch, the whole buffer branch (dropped / no length header / no bytes), a
  string key counted as a number, the unknown fallback 64 -> 0, a name dropped from `Names` (Net.luau would keep a getter for a
  remote createRemotes never makes), and both freezes.
- **Changed (tests only):** `tests/NetNames.spec.luau` +3 `mutation:` rows: every getter in Net.luau is a declared name and their
  count equals `#Names`; payloadBytes of nil (2), a 10-byte / empty buffer (15 / 5), `{ abc = 1 }` (22), a nested string-keyed table,
  and a function (64); `Names` and `Unreliable` are frozen.
- **Result:** **27 of 28 killed, 1 equivalent** (isUnreliable as `Unreliable[name] ~= nil`: the frozen table holds only `true`),
  listed in the spec header comment.
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** src/shared/NetNames.luau restored after the sweep (no src diff). check_all PASS (7 checks, 233 s, affected 22 of 285 specs; fast 231 passed + 2818 cached). The default-hash WARN (Config / TuneList since 265b6946, other lanes) is not from this change. The first run failed at stylua on the new rows; formatted, re-run green. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: Signal mutation rows — DONE (Coder C)
- **Baseline:** origin/main 96e5e2dc (claim 210594d7); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  empty (R-068 #3 and T-189 part 0 done; T-177 waits on the human's read-only key, HUMAN.md line still open; B's next items are
  claimed and in the bot files), so handbook 04 standby. `tests/Signal.spec` had no mutation notes. Signal is the shared synchronous
  event every client controller wires through (R-156 / R-159).
- **Sweep:** 27 hand-written mutants of `src/shared/Signal.luau` (the traceback helper's string test and level, remove's
  `table.remove` / guard / Connected, Connect's start state / no-op Disconnect / insert order, Once's disconnect / order / args /
  returned connection, Fire's snapshot / Connected check / args / xpcall / first-error / warn / raise / error level / wrapping,
  DisconnectAll's no-op / no clone / list-only clear, a shared handler list), run against every spec that requires it: Signal,
  UnfreezeOrder. **19 killed before.**
- **Changed (tests only):** `tests/Signal.spec.luau` +5 `mutation:` rows: Once passes its arguments and runs once when its handler
  re-fires the signal (bounded to one re-fire, so a broken Once fails instead of recursing); a Once whose handler errors is still
  disconnected; DisconnectAll clears Connected on Connect and Once connections and, from inside a Fire, skips the later handlers;
  the first string error is re-raised unprefixed (level 0) and its traceback starts at the handler (level 2); errors after the first
  are each warned (`Signal handler error: …`) and a lone error warns nothing. The warn row loads Signal.luau's source through
  `@lune/luau` with its own `warn` (the module's global can't be replaced from a spec).
- **Result:** **25 of 27 killed, 2 equivalent** (`remove` without `table.remove`, and `if index` as `if not index`: both only keep a
  dead handler in the list that Fire skips; memory only, and Lune has no full collectgarbage to see it), listed in the spec header.
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** src/shared/Signal.luau restored after the sweep (no src diff). The first sweep run hung on the Disconnect-no-op mutant
  (the unbounded re-fire recursed with ever-growing tracebacks); I stopped it, put the line back by hand (git diff clean), bounded the
  row and added a 30 s per-run timeout to the sweep. An orphaned `lune run tests/run Signal` from that stopped run may have outlived
  it; I could not list processes to confirm. check_all PASS (7 checks, 208 s, affected 21 of 286 specs; 243 passed + 2818 cached). The default-hash WARN (Config, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: ControlsPath mutation rows — DONE (Coder C)
- **Baseline:** origin/main 34c5d306 (claim d3d4b6d8); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  still empty: T-177 waits on the human's read-only key (the HUMAN.md line is still open), and B's next items are in the bot files. So
  this is a handbook 04 standby item. `tests/ControlsPath.spec` had no mutation notes. ControlsPath is the R-167 rule that turns the
  character's controls off under `InputController:BlockControls` (the T-107 test input lock, menus, Owner windows, spectate, replay).
- **Sweep:** 25 hand-written mutants of `src/shared/ControlsPath.luau`, run against the only spec that requires it (ControlsPath):
  pick's gates, order, warn flags, dropped branches, the WARNING text, and contextEnabled's blocked / current / ownedOff branches and
  each of their returns. **20 killed before.**
- **Changed (tests only):** `tests/ControlsPath.spec.luau` gains the eighth contextEnabled truth-table case (release while ours but
  the context is already back on (respawn) -> on, ownership cleared) and 2 `mutation:` rows: the WARNING text is pinned (it names the
  input sink and R-167; an empty string survived); and a release clears ownership even when the context is already on (kills
  `return true, current` in the owned release branch, which would leave a stale ownership that turns another script's "off" back on).
- **Result:** **22 of 25 killed, 3 equivalent**, listed in the spec header. In each one the swapped value equals the value already
  returned in that branch: `return current, ownedOff` with current false; `return current, ownedOff` with ownedOff false;
  `if ownedOff and not current` (an on context falls through to the same (true, false)).
- **Hash:** tests only; a9923504 unchanged. src/shared/ControlsPath.luau was restored after the sweep (no src diff).
- **Checks:** check_all PASS (7 checks, 202 s, affected 22 of 286 specs; 277 passed + 2787 cached). The default-hash WARN (Config / TuneList, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: MapPace mutation rows — DONE (Coder C)
- **Baseline:** origin/main 06114931 (claim below it); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  still empty: T-177 waits on the human's read-only key (the HUMAN.md line is still open), and B's next items are in the bot files. So
  this is a handbook 04 standby item. `tests/MapPace.spec` had no mutation notes. MapPace is the R-182 per-frame CPU budget for a bot's
  Stillpoint map and pick (Stillpoint is in scope); the spec and module are not bot-brain files, and BotService is untouched.
- **Sweep:** 50 hand-written mutants of `src/shared/MapPace.luau` (budget's frames-left floor epsilon / last-frame edge / no-cost /
  base / spread; new's start fields; phase's total / phaseCalls / phaseCpu / resets; resume's cost estimate / remaining / time left /
  frame count; tick's budget edge / from / unit count / cost / spent / done / return), run against every spec that requires it
  (MapPace, ClockLint). **33 killed before.**
- **Changed (tests only):** `tests/MapPace.spec.luau` +4 `mutation:` rows: frames left counts the whole frame a float division lands
  just under (0.3 / 0.1); the budget is used up at exactly its edge and `frames` counts every resume (BotService logs it); the cost is the
  slower of the phase average and the last frame, over remaining = total - done and the frames left from real now (exact binary
  clocks, so the budget is pinned to 1e-15); a phase counts only its own cells priced from its own start (a frame holding 3 map + 2 pick
  cells), its total is ticks so far + units, its count / spent start at 0, and a yield on its first tick adds nothing.
- **Result:** **46 of 50 killed, 4 equivalent**, listed in the spec header: new's `budget = base` -> 0 and `phaseCpu = -math.huge` -> 0
  (resume always runs first; os.clock never goes below 0); phase without `lastCost = 0` (read only once count > 0, and every yield that
  adds to count writes it first); resume's `count > 0` -> `>= 0` (0 / 0 is NaN and math.max(base, NaN) = base, the no-cost answer).
- **Hash:** tests only; a9923504 unchanged. src/shared/MapPace.luau restored after the sweep (no src diff).
- **Checks:** check_all PASS (7 checks, 187 s, affected 22 of 286 specs; 277 passed + 2791 cached). The default-hash WARN (Config /
  TuneList, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: TouchReadout mutation rows � DONE (Coder C)
- **Baseline:** origin/main 64fdd81e (claim 17c67034 on top); default hash 1b08f2db since B's A-188 flip; predicted: tests only, no hash
  change. Lane C's queue is still empty: T-177 waits on the human's read-only key (the HUMAN.md line is still open), and B's next items
  are in the bot files. So this is a handbook 04 standby item. `tests/TouchReadout.spec` had no mutation notes.
- **Sweep:** 21 hand-written mutants of `src/shared/TouchReadout.luau` (timingText's nil test / rounding / scale; formatAccepted's
  format and field order; formatWhiff's nil test / rounding; the REJECTED / no-answer texts; lateBy's nil / future / window tests and
  the sign of `late`), run against every spec that requires it (TouchReadout only; SettingsSchema reads the Config flag, not the module).
  **13 killed before.**
- **Changed (tests only):** `tests/TouchReadout.spec.luau` +3 `mutation:` rows: both texts round to the nearest ms (0.0796 / 0.0804 ->
  80, 0.0396 / 0.0404 -> 40; kills floor and ceil in each); a ball that left on the release frame is 0 ms late, not "no ball" (`>` ->
  `>=`); the late window includes its edge and nothing past it (exact binary 0.5 kept, 0.5 + 1/1024 dropped; kills `<` and a widened
  window).
- **Result:** **20 of 21 killed, 1 equivalent**, listed in the spec header: `late = math.abs(releasedAt - lastInside)` (a lastInside
  after the release returns nil first, so the difference is never negative).
- **Hash:** tests only; 1b08f2db unchanged. src/shared/TouchReadout.luau restored after the sweep (no src diff).
- **Checks:** check_all PASS (7 checks, 518 s, affected 22 of 286 specs; 526 passed + 2549 cached). The default-hash WARN (Config /
  TuneList, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: PerfMinute mutation rows — DONE (Coder C)
- **Baseline:** origin/main 713a2f6b (claim on top of 5bf73b87); default hash 1b08f2db; predicted: tests only, no hash change. Lane
  C's queue is still empty: T-177 waits on the human's read-only key (the HUMAN.md line is still open), and B's next items are in
  the bot files. So this is a handbook 04 standby item. `tests/PerfMinute.spec` had no mutation notes.
- **Sweep:** 54 hand-written mutants of `src/shared/PerfMinute.luau` (T-139 part 2's per-minute perf line: round / ms scale;
  addStep's guards / max / sample cap / n; serverStats' percentiles, rounding and reset; addFrame's guards / spike edge / worst;
  clientStep's scale, dt guards, due edge and reset; clientReport's rounding and reset; validReport's finite / whole tests, caps,
  spikes <= frames and rounding; allow's gap edge and window; forget; perfEvent's seconds and key), run against the spec that
  requires it (PerfMinute; MatchRecord / LiveReport reach it only through that spec). **37 killed before.**
- **Changed (tests only):** `tests/PerfMinute.spec.luau` +5 `mutation:` rows: every ms value rounds to 0.01 ms (server max, client
  worst, server worst; and server mem to 0.1 MB); a 0 ms step / frame counts and an inf frame is ignored; clientStep: a frame of
  exactly PerfSeconds is due, an inf dt is neither counted nor due, and NaN / negative dt never move the period; worst and mem are
  accepted up to their own caps (a swapped cap drops a legal worst); perfEvent keys players by the userId string.
- **Result:** **49 of 54 killed, 5 equivalent**, listed in the spec header: addStep / addFrame `> max` -> `>=`; clientStep
  `dt > 0` -> `>= 0`; clientStep without `dt == dt` (NaN > 0 is already false); validReport's spikes cap -> math.huge
  (spikes <= frames <= PerfMaxFrames). The 17 survivors were re-run against the new rows (12 killed, the 5 above survive).
- **Hash:** tests only; 1b08f2db unchanged. src/shared/PerfMinute.luau restored after the sweep (no src diff).
- **Checks:** check_all PASS (7 checks, 224 s, affected 22 of 286 specs; 268 passed + 2812 cached). The default-hash WARN (Config /
  TuneList, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### R-196 — DONE (Coder C)
- **Baseline:** origin/main d673d869; default hash 1b08f2db; predicted: tools / .claude / CI paths only, no hash change.
- **Fix (`.claude/settings.json`):** both PreToolUse commands now find the project as
  `d="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null)}"`, check the script exists under `$d`, `cd "$d"` and run
  it (`lune run tools/hook_commit_guard` / `sh tools/githooks/claude-coord-lint.sh`), so the guard's relative `.cache/checks/pass`
  and `git status` read the root too. A missing script, or no project dir at all, prints `hook: WARN ... skipped` and exits 0 (fail
  open, never exit 2). On this PC (Windows, Git Bash) `$CLAUDE_PROJECT_DIR` is set only inside hooks; the commands work with it
  unset (git fallback), as `C:\NET\...` (backslashes; Git Bash `cd` takes it) and as `C:/NET/...`. Quotes cover spaces. This
  session ran its own Bash calls from `tools/githooks` after the edit without a block.
- **Rows (`tools/test_coord_lint.py` class HookCommands, python3 + git + sh, no lune):** reads the real settings.json; static check
  (both hooks present, each anchored to `${CLAUDE_PROJECT_DIR` with the git fallback); then runs each command with `sh -c` in a
  scratch repo (fake `lune` on PATH reports whether it ran at the root) in three set-ups: var unset + cwd `coord/coder`, var set +
  cwd `coord/coder`, var set + cwd outside the repo. Each: a non-commit passes and the guard runs at the root; a commit over a
  reused ID still exits 2 with BLOCK; with the scripts deleted both commands WARN + exit 0; outside any repo with no var, WARN + 0.
- **Mutations:** 5 hook mutants, all killed by behaviour (static check off): `d=.` (pre-R-196), no git fallback, env var ignored,
  no `cd "$d"`, missing script exits 2; plus the literal pre-R-196 commands fail the row. `.github/workflows/coord-lint.yml` now
  also triggers on `.claude/settings.json`, so CI's selftest job runs these rows on a settings edit.
- **Hash:** no src change; 1b08f2db unchanged. **Checks:** `python tools/test_coord_lint.py` 28 of 28 OK (115 s); check_all PASS
  (7 checks, 356 s). The default-hash WARN (Config / TuneList, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-197 (load master-prompt) -> STANDBY -> T-177 (after the human's key).

### R-197 — DONE (Coder C)
- **Baseline:** origin/main 4c83d9c5; default hash 1b08f2db; predicted: tools / tests only, no hash change.
- **Tool:** `lune run tools/sync_stamp --deep` writes a new stamp, then reads the `$path` roots from `default.project.json`
  (Shared / Server / Client), walks every file under them and builds a manifest: Rojo instance path (`X.luau`, `.server` /
  `.client` stripped, `init*.luau` = its folder) -> byte length + FNV-1a 32 hash of the text with CRs removed. Writes
  `tmp/sync_manifest.json` (git-ignored) and the Studio snippet `tmp/sync_deep_check.luau`, and prints the snippet (summary on
  stderr). The snippet (about 15 KB, 178 scripts today, the same count as A's hand check) runs in the Command Bar / MCP
  `execute_luau` (Edit). It compares each script's `Source` (CRs removed) and prints and returns `SYNC OK n/n`, or
  `SYNC FAIL k problem(s)` plus one sorted line per `stale <path> studio len/hash disk len/hash`, `missing <path>`,
  `extra <path>` (a script under a synced root that isn't on disk) or `missing root`.
- **Pure half (`tests/RojoHeal`):** `syncRoots`, `instancePath`, `normalize`, `fnv1a`, `collectFiles(fsLike, roots)`,
  `buildManifest`, `DEEP_CHECK_FN` (the checker's source), `deepSnippet`. The tool calls these and nothing else.
- **Rows (`tests/RojoHeal.spec`, 5 new):** the real project gives the 3 roots, and a nested `$path` counts. Rojo naming rows
  (init / init.server / A/init / .client / .gitkeep / .txt / .json). FNV known vectors (`""`, `a`, `foobar`) and CRLF = LF. The
  **real snippet is executed** in Lune against a fake Studio tree:
  - SYNC OK 7/7 on a synced tree, and also with CRLF Sources;
  - the Dec 5 case (stale FxMath, everything else current) gives 1 stale line;
  - a same-length edit is caught by the hash;
  - a script Rojo never made shows as missing, a leftover as extra, a leftover root script as extra, a gone root as missing root.
  The real repo's manifest (through the tool's own `collectFiles`) has one entry per `.luau` file under every root, checked
  per root, with no duplicate paths.
- **Mutations:** 14 mutants over RojoHeal; **13 killed**, among them the R-197 one (skip a root), the walk skipping
  subfolders, init keeping its name, no `.server` strip, each fnv multiplier (disk and snippet), normalize / the snippet's CR
  strip removed, length-only compare, no extra / missing-root / missing count, and the root script left out of the extra scan.
  **1 equivalent:** dropping `break` in buildManifest (the root dirs don't overlap).
- **Docs (tools, mine):** `tools/rojo_reconnect.md` step 3b and `tools/coder-prompt.md` name the deep check. Handbook 08
  already requires it (Architect).
- **Hash:** no src change; 1b08f2db unchanged. Studio: **owed (lane A)**, the first live `--deep` run at A's next session
  start (expect `SYNC OK 178/178`).
- **Checks:** check_all PASS (7 checks, 429 s, affected 23 of 286 specs; 299 passed + 2797 cached). The default-hash WARN
  (Config / TuneList, other lanes) is not from this change.
- **Next (C):** T-201 (receive timing ring) -> T-197 -> STANDBY.

### T-201 — DONE (Coder C)
- **Baseline:** origin/main 0ea1d013 (claim); default hash 1b08f2db; predicted: client-only cosmetic + one Config / Settings
  default, no ball / touch / bot code read it, no hash change.
- **Pure `src/shared/ReceiveRing.luau`:**
  - `mine(startPos, rootPos, toucher, me)`: the drawn path starts on the other half from our root and we didn't touch it
    (an opponent's touch, a bot's, a launch). Teammates' passes start on our half, so they never qualify.
  - `window(traj, root, mult, now, landTime)`: the first PERFECT run (enter, exit) against **our own** receive box.
    PERFECT = `TouchCallout.predictGrade("Receive", ...)`, the server's own rule (serverSweepSegment + gradeTouch +
    Net.HitTolerance). The scan samples every `ScanStep` (1/120 s) from now − (MaxWindow + Fade) to now + Lead, follows
    the exit past the horizon, and bisects both edges to 1e-4 s. A sample farther than the inflated box's bounding sphere
    (+1 stud) skips the full grade; this only skips work. nil = the ball never reaches our perfect zone (not ours,
    not in line, already past, or after the landing). This test also does the "nearest / assigned receiver" job: only the
    player whose own box the ball crosses gets a ring.
  - `target` = enter + Aim × (exit − enter). **Aim = 0.5, the middle of the perfect window** (Config). The task says
    "reaches the perfect zone"; I aim at the middle so a ±1-frame press around the close is still PERFECT. `Aim = 0` gives
    the entry instant if the Architect / human prefer that.
  - `look(remaining, lead)`: hidden while remaining > lead; size = lerp(StartSize 7, EndSize 2.6 studs, 1 − remaining / lead);
    EndSize at the target; then a 0.1 s fade at EndSize; nil after. `leadFor(target, t0)` = min(Lead 0.6, flight before the
    target), so a spike shorter than 0.6 s still starts at full size at the contact.
- **View `src/client/Controllers/ReceiveRingController.luau`:** one pooled BillboardGui (AlwaysOnTop, LightInfluence 0) on an
  invisible anchor part (CanQuery / CanCollide / CanTouch off). Inside it, a transparent Frame with UICorner 0.5 and a
  2 px UIStroke in T-188's receive orange #FF9A3C, so the centre stays clear. EndSize 2.6 is more than the 1.875-stud
  ball, and a row pins ≥ 1.2 × the diameter. Timing uses the drawn clock (`BallRenderer:GetBallTimes`) and the ring sits on the
  drawn ball. Hidden when: setting off, a replay is open, no ball in flight (rally end / dead ball), our own touch,
  after our whiff (until the drawn path changes), no live character. The target is cached while the path, the Zone
  multiplier and our root (0.1 stud / facing) stay the same; a nil answer is never cached. `ActionController:GetHitboxMult()`
  is new (the Zone multiplier the hit tests use).
- **Setting:** `ReceiveRing` = **true** by default (Config.Settings.Defaults). Graphics tab row 14, "Receive timing ring";
  the note moved to row 15. No streak auto-hide yet (as asked).
- **Rows (`tests/ReceiveRing.spec`, 6):** look table (lead, lerp, fade, NaN, never grows, clear centre); mine (own touch,
  teammate pass, opponent / bot, launch, mirrored side); **(slow)** straight / lob / spike × 30 / 60 / 144 fps × 2 phases:
  the target grades PERFECT, it stays the same on every frame, the ring appears within a frame of its lead out and near
  full size, it never grows, it closes on the first frame at or after the target, that frame (or the one before) grades PERFECT,
  it's gone after the fade, and the window edges match the unfiltered rule with no earlier perfect run at 1/480 s; not ours (root 9
  studs aside), already past, after the landing → nothing; an off-centre pass near the perfect band's Z edge: the
  window edges match the unfiltered rule; wiring (setting default, menu row, hide rules, drawn clock, no remotes / waits).
- **Mutations (4, all killed):** (m1) the lead-time sign flipped in look: rows 1 and 3 fail; (m2) target past the window:
  row 3; (m3) mine without the side test: row 2; (m4) the scan's near bound × 0.2: row 4b. Rows 3 / 4 alone missed m4, so I
  added 4b.
- **Cost note:** in Lune one uncached `target` is about 1–2 ms (Lune's Vector3 is a userdata). In game it runs only while a
  ball is in flight toward us, and only when the cache misses (we moved more than 0.1 stud). `PerfProbe` label
  `ReceiveRingController.render`, so A can read it in the strip session.
- **Standing rules:** no gameplay timing added (Lead / Fade are cosmetic, client-only; not in TuneList). No input decision
  changed (rule 3); the ring reads input only to hide after a whiff. No remote and nothing networked: rule 5's lag row is part
  of A's strip (the drawn clock follows BallTimebase).
- **Hash:** not re-measured (check_all's Config WARN). The new keys are `HUD.ReceiveRing` and `Settings.Defaults.ReceiveRing`;
  only ReceiveRing / its controller / the menu read them, never the sim, so no hash change is expected.
- **Owed (lane A, Studio):** a gameplay-camera strip of three receives (soft, mid, spike) showing the ring close on the
  touch frame; also check the ring never covers the ball, and read the `ReceiveRingController.render` PerfProbe line.
- **Checks:** check_all PASS (all 7 checks, 985 s, full run: 261 of 287 specs reached; 2929 passed + 173 cached + 2 pending).
  `tests/run ReceiveRing` 6 of 6 PASS. The default-hash WARN is the Config edit (see Hash). Studio: owed (lane A).
- **Next (C):** T-197 (load master-prompt) -> STANDBY.

### R-197 part 2 — FIXED (Coder C)
- **What:** `tools/sync_stamp --deep`'s Studio snippet (`tests/RojoHeal.luau` `DEEP_CHECK_FN`) now finds **duplicate siblings**, A's 9:19 AM case
  (two `Shared.FxMath`, Play required the stale one, the old check said SYNC OK).
  - The descendant scan runs first and records **every** script copy per path. Each sync root is looked up through its parent's
    `GetChildren()`, so two same-named roots (two `ReplicatedStorage.Shared`) are both walked and give `duplicate root <path> xN`.
  - A path seen more than once gives `duplicate <path> xN` (one problem), and **every** copy is compared with the manifest:
    `stale <path> copy i/N studio len/hash disk len/hash`. A single copy keeps the part 1 line (`stale <path> studio …`).
  - Manifest entries are now checked against the scan, not `FindFirstChild`; `missing` / `extra` / `missing root` read as before.
- **Rows (`tests/RojoHeal.spec`, new row "R-197 part 2"):** current + stale FxMath siblings in **both orders** → `SYNC FAIL 2`, a
  `duplicate … FxMath x2` line and `stale … copy 2/2` (resp. `1/2`), never `extra`; two identical current copies → exactly
  `SYNC FAIL 1 … duplicate ReplicatedStorage/Shared/FxMath x2`; a duplicate `Shared` root whose twin holds the stale FxMath →
  `duplicate root`, `duplicate … FxMath x2`, `stale … copy 2/2`. The fake tree got `GetChildren`. Part 1 rows unchanged and passing.
- **Mutations (4 of 4 killed, by the new row):** drop the per-path count line (identical copies read OK); compare only `list[1]`
  (stale-second order loses its stale line); scan only `FindFirstChild`'s root (duplicate-root row); drop the `duplicate root` line.
- **Hash:** tools / tests only, no `src` change, 1b08f2db unchanged.
- **Owed (lane A):** run `lune run tools/sync_stamp --deep` at the next Studio session start, after the human deletes the stale FxMath
  (HUMAN.md 9:19): expect `SYNC OK n/n`; before the delete it should now print `duplicate ReplicatedStorage/Shared/FxMath x2`.

### T-188 part C — DONE (Coder C)
- **What:** the logic and the hit-stop wiring for T-188. No VFX view file was changed (SpikeFx / StillpointFx / the emitter code).
  Part A's views read `ContactFeedback.Impact`.
- **Pure, `src/shared/FeedbackMath.luau`.** Values are in `Config.Feedback.Impact.Hold` / `EchoLate` / `MashWindow` / `Marker` /
  `MarkerScale`, and every hold, window and factor is in TuneList (standing rule 1).
  - **`holdFrames(kind, tier, speed, viewer)`**, the toucher's hold in frames at 60 fps:
    - Spike: `floor((2 + 3p) × g)`, cap 6. p = (speed − 60) / 80; g = perfect 1.5 / good 1 / late 0.7; early counts as late.
    - Set / Feint: 1 on perfect, else 0.
    - Receive / Dig / Dive, digger only: `floor(2 × w × g)`, where w is ReceiveRecoil's incoming smoothstep (50 → 90). So 0 on a soft
      ball, 1–3 on a hard one.
    - Serve: its row.
    - Then × the viewer, rounded down: own 1, teammate 0.75, remote / spectator 0.5.
    - `impactTier` now carries this hold as `holdFrames` (part 1's flat HoldFrames are no longer read for the hold), plus `spikerHold`
      for a Block.
  - **`blockHolds(outcome, blockerViewer, spikerViewer)`:** stuff 3 / 5, soft 2 / 0, joust 4 / 4.
  - **`blockOutcome(vOut, blockerLook, joust?)`:** "stuff" when the ball goes down and toward the hitter's side (public); else "soft".
  - **`mashGrade(grade, at, lastAt)` / `mashEcho`:** a perfect less than 0.25 s after the last graded press shows "good".
  - **`confirmLayers("predict" | "echo", echoDelay)`:** neutral on predict; graded + callout on the echo, with the sparkle only when the
    echo arrives within 0.15 s.
  - **`publicMarker(kind, grade, viewer)`:** after a PERFECT Receive / Dig / Dive / Set, teammates and spectators get a scale of 0.6;
    opponents and the toucher get nil.
  - **`viewerOf`:** who you are to the toucher, from court side: own / teammate / remote; a viewer with no side is a spectator.
- **The public perfect bit (networked, server → client):**
  - `TouchMath.publicPerfect(kind, grade)` sets `payload.perfect = true` on **every** client's copy of a broadcast when the toucher's
    Receive / Set was graded perfect (`BallService.broadcast`).
  - The grade itself stays on the toucher's copy.
  - Clients read only `== true`. No new remote and no client → server path.
- **Wiring:**
  - **`shared/HitStop`:** `new(at, frames, ground?)`. A grounded receive / set hold is not cut by the touchdown rule; T-162's Spike /
    BlockPress keep the old rule. `resize(stop, frames)` resizes a stop before its write only.
  - **BodyAnimator, remote touches (`playTouch`):**
    - Spike holds by outgoing speed and Receive by incoming speed, each × the viewer.
    - Set holds only at perfect speed, so a remote set rounds to 0.
    - Block: the blocker's hold by outcome; on a server-resolved block the spiker's swing gets the block's spiker hold (stuff 5 ×
      viewer, soft 0).
    - Feint keeps T-162's no-hold.
  - **BodyAnimator, own touches:**
    - Our spike's hold (armed by SpikeContact) is resized from `TouchReport`'s charge × power × the predicted, mash-capped grade.
    - Our receive / set take their hold from the press's grade on the PoseEvent that plays them.
    - Our server-resolved BlockPress uses the outcome.
  - **ActionController.reportRequest:** applies anti-mash and adds `report.mashed`.
  - **TouchCalloutController:** caps the server echo of a mashed press.
  - **`ContactFeedback.Impact` (new Signal):** `{ stage, kind, pos, vOut, tier, layers, marker }` for "predict" (our input frame,
    neutral), "echo" (our echo, graded, the sparkle gated by its delay, mash-capped via `ContactFeedback:MarkMashed`) and "remote".
    Not fired while muted.
- **Rows:**
  - `tests/FeedbackMath.spec`: 8 new rows (spike table at p 0 / 0.5 / 1 × grades, viewer factors + own ≥ teammate ≥ remote sweep, set /
    receive / dig / dive by weight, block holds + outcome, anti-mash edges 0.249 / 0.25, echo 0.15 / 0.1501 / NaN, marker per viewer +
    the server bit, viewerOf).
  - One part 1 row updated: spike perfect at speed 0 is now 3 frames (it was the flat 4).
  - `tests/HitStop.spec`: grounded hold / resize row; the row 8 wiring needle now includes `frames`.
- **Mutations (10 of 10 killed):**
  - c1: drop the cap.
  - c2: g = 1.
  - c3: teammate / remote swapped.
  - c4: mash `<=`.
  - c5: echo `<`.
  - c6: marker shown to remote.
  - c7: stuff without the facing check.
  - c8: receive w = 1.
  - g1: ground ignored.
  - g2: resize after the write.
  - One more mutant, an outer cap in holdFrames, survived. It was redundant (equivalent), so that clamp was removed.
- **Standing rules:**
  - Rule 3: the own-press decisions are in pure helpers (mashGrade edges tested). The hold starts at the same contact key as T-162, so
    pose timing is unchanged.
  - Rule 5: the `perfect` field is server-set, client-read `== true`. No new remote, so no rate limit is needed.
  - Owed (lane A, Studio): the lag 0.1 row and a 2-client row (a teammate sees the marker field, an opponent sees none), plus the hold
    strips.
- **Hash:** sim untouched; no hold is read by BallSim / MatchSim. 1b08f2db is expected to be unchanged (check_all's Config WARN only).
- **Owed (lane A):** T-188 part A views (they subscribe to `ContactFeedback.Impact`), every Studio strip, and the rule 5 rows above.
- **Question:** Q-142 asks whether the callout stays on the input frame (proposed: yes). It also notes: no joust source yet; our own
  spike sees its own hold, not the 5-frame stuff hold; anti-mash is client-only.
- **Next (C):** T-189 part C.
- **Checks:** check_all PASS (all 7 checks, 255 s; test_all 396 passed + 2724 cached + 2 pending = 3122). The first run failed 2 rows:
  ClockLint (ContactFeedback read `GetServerTimeNow`; now `GameClock.now()`, the clock touch requests are stamped on) and the
  ReceiveRecoil row 8 wiring needle (now `startOneShot(st, kind, nil, nil, frames)`). Both were fixed. The default-hash WARN
  (Config / TouchMath / TuneList / Types edited) is not re-measured; none of the new values or the `perfect` field is read by the sim.

### T-189 part C — DONE (Coder C)
- **What:** sound / camera / settings wiring for T-189. Client-only and cosmetic. No VFX view file and no BodyAnimator was changed.
  Every sound id is a placeholder (`""`) until A uploads `docs/art/sfx` (part A).
- **Pure, new `src/shared/SfxMath.luau`:**
  - `pick(n, last, r)`: a random take that is never the same one twice in a row (uniform over the others).
  - `uploaded(ids)` lists the takes that have an id.
  - `contactLayers(kind, power, incoming, stuffed, own)`, per the README "What plays when":
    - Receive: soft / firm / hard by incoming (< 50, 50–90, ≥ 90). Dive: dig. Set / Feint: the set tick. Serve: the float.
    - Spike: light below p 0.7, heavy from it, plus the sweetener (every viewer, 0.35 → 0.65 over p 0.7 → 1) and the sub (own
      screen only, 2D).
    - Block: a touch, or a stuff plus net rattle 0.4 plus crowd roar 0.5 (Crowd group).
  - `ducks(kind, power, stuffed)`: a heavy spike or a stuff.
  - `duckDb(age)`: −5 dB for 0.15 s, then back over 0.08 s (0.23 s in all; spec −4 to −6 dB for 150–250 ms).
  - `groupVolume(group, slider, master, duckDb)`.
- **Pure, new `src/shared/FlashLimit.luau`:** at most 3 flash starts in any 1 s and ≥ 0.34 s apart; with Reduce flashing, 1 / s and
  ≥ 1 s apart. A refused start is not recorded. If the clock goes back, the history is cleared.
- **Pure, `CameraMath`:**
  - `screenScale(%)`: missing → 1, NaN → 0.
  - `pushKick(age, deg, scale)`: pitches the view up / back, `(1 − age / 0.15)²`.
  - `pushDegrees(kind, incoming, stuffed)`: own stuff 0.8°; Receive / Dive 0.5° × ReceiveRecoil's smoothstep of the incoming speed
    (T-198: hard end only).
  - `landTrauma(kind, power, distance)`: KillNear 0.2 when a heavy spike lands within 8 studs of you.
  - `compose(unshaken, effects)` returns the drawn frame and the aim frame (the aim frame is always the unshaken one).
  - `fovPunch` now never zooms in: `max(0, …)`, and a NaN scale adds nothing.
- **Pure, `FeedbackMath.incomingSpeed(path, t)`:** |velocity| on the last broadcast path at the contact time, with t clamped into
  [t0, t0 + 10]. It has the same meaning as A's planned `ReceiveRecoil.incomingSpeed` (R-201). Whichever lands second should reuse the
  other.
- **Wiring:**
  - **New `Controllers/SfxPlayer`:**
    - SoundGroups NetEffects / NetCrowd / NetUI, made on first use.
    - Pooled voices: 3 per uploaded take, 3D on Terrain attachments or 2D. No per-play Instance.
    - Preloads with `PreloadAsync`.
    - `Play` returns false when a bank has nothing uploaded.
    - `Duck()`. The group volumes follow the sliders; the per-frame update runs only while a duck is active.
  - **ContactFeedback:**
    - Every touch calls `touchSound(kind, master, power, incoming, grade, jitter ±1)`, then plays the layers. The main layer falls
      back to the built-in thump until it is uploaded, so nothing goes silent before part A.
    - Grade: only for our own touch played whole on its echo. A predicted touch's thump is neutral (T-188 two layers).
    - A heavy spike or a stuff ducks the crowd.
    - Bounce / net hits use their banks, with the same fallback.
    - The thump, breath and callout Sounds are in the Effects group.
    - Our own touch (predicted, or the echo of an unpredicted one) calls `CameraController:Impact`. The first floor bounce after a
      heavy spike near us adds KillNear.
  - **CameraController:**
    - Trauma decays every frame.
    - `Impact` adds actionTrauma, starts the FOV punch on a spike and the push kick on a stuff / hard dig.
    - The aim camera writes `compose(unshaken, {spike kick, push, shake})` and keeps `unshaken` for GetAim.
    - The FOV punch is written only in aim mode; any other mode ends it and restores the player's FOV. GetAim still casts at the
      base FOV.
    - Everything is scaled by Screen effects. T-162's kick takes `charge × scale`.
  - **New `src/client/FlashGate.tryStart()`:** FlashEffects off → false; otherwise the global limit, using ReduceFlashing.
    **Not wired into SpikeFx / StillpointFx** (view files, part A).
- **Settings:**
  - `ScreenEffects` 0–100 % (default 100, step 5) replaces `CameraKick` (Camera tab). `SettingsSchema.sanitize` loads an old save's
    `CameraKick` as 100 / 0, never over a saved `ScreenEffects`.
  - `ReduceFlashing` (default off). "Flash effects" is renamed "Hit flashes".
  - An "Audio" block on the Graphics page: Master (the old SoundVolume, relabelled), Effects, Crowd, UI (0–1).
  - TuneList: `Audio.Duck.Hold` / `Release`, `FlashLimit.MinGap` (floor 0.34) / `ReducedMinGap`, `CameraFeel.Push.Decay`.
- **Rows:**
  - `tests/SfxMath.spec`: 6 rows. No-repeat over 2000 draws for n = 2 / 3 / 4, plus edges; a layer table with 17 cases; sweetener /
    sub; duck rules, the envelope and 30 / 60 / 144 fps samples; group volumes; every bank a placeholder or a valid id.
  - `tests/FlashLimit.spec`: 5 rows. Limits; a burst at 30 / 60 / 144 fps never more than 3 in any second, never closer than
    0.34 s; gap edges and refused-not-recorded; Reduce; NaN and clock reset.
  - `tests/CameraMath.spec`: 6 rows. **Aim identical with kick + push + shake on** (compose → aimFrame → viewportRay) at 30 / 60 /
    144 fps, and 0 % moves nothing; screenScale; pushKick sign / ease / scale; pushDegrees; **never zoom in** (age × power ×
    scale × a negative tune); landTrauma.
  - `tests/FeedbackMath.spec`: incomingSpeed (1 row).
  - `tests/SettingsSchema.spec`: the CameraKick migration plus clamps (1 row).
  - `tests/HitStop.spec`: T-162 rows updated (default → ScreenEffects 100; the kick needle is now `table.insert(effects,
    CameraMath.kick(`).
- **Mutations (18 of 18 killed):**
  - SfxMath: m1 pick ignores last; m2 sub for remote viewers; m3 stuff without the roar; m4 duck on a light spike; m5 no duck release;
    m6 master on the Effects group.
  - CameraMath: m7 compose aim = rendered; m8 push pitches down; m9 push linear in u; m10 no never-zoom-in guard; m11 screenScale
    nil → 0; m12 landTrauma ignores the distance.
  - FeedbackMath: m13 incoming not clamped to t0; m14 no horizon.
  - FlashLimit: m15 no gap; m16 records refused starts; m17 reduced ignored.
  - SettingsSchema: m18 migration flipped.
  - Equivalent today: FlashLimit's 3-per-second count. With MinGap ≥ 0.34 (the TuneList floor), 3 gaps already take more than 1 s.
    It stays as a backstop.
- **Not done / deviations (for the Architect):**
  - The dive's trauma fires at the dive touch, not "on the floor hit": ContactFeedback has no landing event.
  - PassBy trauma and the pass-by / wind-up whooshes, whistle, crowd bed and rally crowd are not wired. They belong with T-199 (next
    for C), which needs this crowd group.
  - The jump-serve sound ×0.8 is not applied (the trauma ×0.8 is, on the echo path only).
  - The optional 0.3° spike nudge is skipped.
  - Q-143 asks: touchSound vs the case-study volumes (one source kept), and what Reduce flashing does (1 / s proposed).
- **Values to tune (human):**
  - By ear: `Config.Audio` Groups / Duck / Banks volumes / SweetenerHigh / StuffRattle / StuffRoar, and `Feedback.Tiers`.
  - By eye: `CameraFeel.Push` (StuffDeg 0.8, DigDeg 0.5, Decay 0.15), and `CameraFeel.Trauma.KillNear` / `KillNearDistance`
    (settings text says ~15 studs, Config 8).
  - By hand: the Screen effects default of 100 %.
- **Standing rules:**
  - Rule 5: nothing networked. No new remote, and the `SettingsSave` keys go through `sanitize` (type-checked, clamped; malformed row
    included).
  - Rule 3: own-touch camera / sound decisions are pure helpers with edge rows. No input or pose timing changed, so no animation
    re-run is needed.
- **Hash:** sim untouched. Config / TuneList / FeedbackMath were edited, but no new value is read by BallSim / MatchSim, so 1b08f2db
  is expected to be unchanged.
- **Owed (lane A):**
  - Upload the 71 takes and paste the ids into `Config.Audio.Banks`.
  - Wire `FlashGate.tryStart()` into the SpikeFx / StillpointFx flashes and the rim flash.
  - A Studio pass: aim identical with shake on, capture strips per action, a listening pass, and the settings migration with a real
    saved `CameraKick = false`.
- **Next (C):** T-199.

### R-204 + A-193 item 2 — DONE (Coder C)
- **What (R-204):** one incoming speed, and our own receive reads it at the prediction's contact.
  - `FeedbackMath.incomingSpeed` is deleted (and its now-unused `Trajectory` require). ContactFeedback's remote / bot path calls
    `ReceiveRecoil.incomingSpeed(before, payload.t0)`.
  - **Own touch, my pick: option 1.** `BallRenderer:Predict` reads `ReceiveRecoil.incomingSpeed(drawn path before the swap,
    startAt or clientTime)` and passes it as a new 5th argument to `ContactFeedback:Predicted`. The path and the time are the same ones
    ActionController uses for the recoil pose (`old` = `GetTrajectory()`, `at` = `predictAt or clientTime` = Predict's `startAt`).
    Nothing changes the drawn path between that read and the call. So the sound tier, the camera push (`ownCamera`) and the recoil weight
    all get the same number. `Predicted` no longer reads `GameClock.now()`. Set / Spike predictions read at `clientTime` (≈ the old
    `now`).
  - The old FeedbackMath row's cases (at t0, gravity adds, before t0 → t0, stale path → MAX_PATH_AGE, drag slows, malformed, NaN time)
    are now `ReceiveRecoil.spec` row 14. Not moved: FeedbackMath's own checks for "gravity 0" / "no drag field". ReceiveRecoil takes a
    typed `Trajectory`, and `BallTrajectoryPayload` always has `gravity` and `drag`.
- **What (A-193 item 2):** `Config.FlashLimit.ReducedIntensity = 0.5` (TuneList, 0..1) + pure `FlashLimit.intensity(reduced)`: 1 when
  off, the Tune value when on. A applies it in SpikeFx / StillpointFx / the rim flash with `FlashGate.tryStart()` (T-189 part A).
- **Rows:**
  - ReceiveRecoil row 15: a late receive with the contact tau 0.05 s before now, and speed 89.1 → 90.9 across those times. The recoil
    weight, `CameraMath.pushDegrees` (= DigDeg × weight) and the `touchSound` pitch all come from the contact number. The `now` number
    gives a full recoil / push, which is the split this row pins.
  - Source rows: Predict reads before `drawn = newTrack` and passes the value on; `Predicted` reads no clock and hands `incoming` to
    Touch and ownCamera; the remote path uses the same function; no `incomingSpeed` is left in FeedbackMath or its callers.
  - FlashLimit: A-193 row (0.5, off 1, nil 1, TuneList).
- **Mutations: 8 of 8 killed:**
  - M1 `GameClock.now()` back in `Predicted`
  - M2 Predict read after the swap
  - M3 / M4 intensity off ↔ on
  - M5 no t0 clamp
  - M6 v0 instead of `velocityAt`
  - M7 `Predicted` passing nil to Touch: survived the first time; the hand-off row was added and now kills it
- **Also:** `LateReceivePredict` R-171 row 2 now looks for the new 5-argument `Predicted` call (still keyed on `clientTime`).
- **Hash:** client + Config / TuneList only. Nothing the sim reads changed, so a1ba1027 is unchanged (by reasoning).
- **check_all:** PASS. The first full run had one fail, the Loader JIT timing row (loader 16.5 ms vs the safe interpreter 29.1 ms) while ~13 lune processes were running. Loader passed alone twice and on the rerun; this change does not touch it.
- **Owed (lane A):** none new. The receive strips (T-198 part 2b) already cover the sound / pose agreement by ear and eye.
- **Next (C):** T-199.

### T-199 — DONE (Coder C)
- **What:** the crowd that builds over a rally and the near-miss cues. Client-only and cosmetic; nothing feeds gameplay.
  - **Pure `RallyAudio`** (new, `src/shared`). It owns the rules below; Config is `Audio.Rally` / `Audio.NearMiss`, and `Audio.Rally.BedTime` is in TuneList.
  - **Rally intensity:** 0 at the serve. Then `min(touches / FullTouches 8, 1) × (SpeedFloor 0.6 + 0.4 × min(avg outgoing speed / FullSpeed 70, 1))`, capped at 1.
    - It is a running peak, so a slow set late in a long rally doesn't quieten the crowd.
    - It resets at every serve toss (a `Toss` / `JumpToss` path) and at the serve's own contact (`isServeTouch`: the server's serve flag, a float `Serve`, or the ball on a toss path, which covers our own predicted jump serve).
    - Live touches only: the replay's touches and muted touches don't count.
  - **Size follows it:** `sizeScale = 1 + 0.15 × i`, with the +15 % cap enforced in code too. It scales:
    - the touch's main volume (never above full);
    - the puff's start and end size;
    - a new `Impact.scale` field, so A's views (T-188 part A) can size by it. I didn't edit any view file.
  - **Crowd:**
    - `CrowdBed` is a `Loop` bank: one looped Sound in the Crowd group, always playing once uploaded. Its gain goes from `BedLow 0.6` at the serve to 1 at full intensity, eased by `RallyAudio.slew` (BedTime 1.5 s for 0 → 1), so a new rally never makes it jump.
    - `CrowdSwell` plays once per rally, when the intensity first reaches `SwellAt 0.75` (the 6th touch at full speed).
  - **Near-miss cues:**
    - **Tape ping:** `BallRenderer.advance` now tells `ContactFeedback:NetHit` which event it was ("net" / "tape" / "antenna") and the ball's speed there. The tape and antenna play `TapePing` at `pingPitch` 0.8 → 1.3 over 20 → 100 studs/s. Until the ping is uploaded, the built-in thump plays at that pitch.
    - **Antenna:** the ping plays only when the ball really hits the pole (`antennaHit`: within ball radius + half the antenna's thickness of the sideline, inside the antenna's height), not on a ball that passes wide of it.
    - **Let cord:** a serve on the tape (`ballPath.serve`) also plays `LetCord`.
    - **"Ohh":** the dead ball's first bounce after a touch is classified by `landing` (in / justOut = within `JustOut` 1 stud past the line on the worse axis / out). A just-out ball plays `CrowdOhh`.
    - The net body keeps the rattle as before.
  - **Banks added** (all ids "" until uploaded): CrowdBed, CrowdSwell (the files exist in `docs/art/sfx/crowd`), CrowdOhh, TapePing, LetCord. **The last three have no files yet.**
  - **Fixed on the way:** the stuff's `CrowdRoar` layer took the master volume twice: once per sound in `touchSoundNow`, and again on the Crowd group (`SfxMath.groupVolume`). Crowd layers now take it on the group only.
- **Rows:** `tests/RallyAudio.spec`, 9 rows:
  - intensity curve: monotone over 14 mixed-speed touches, rises before full, capped, NaN speed handled;
  - reset on a new rally;
  - 8th touch > 1st, the size cap, bed gain;
  - swell once per rally (on the SwellAt touch), again next rally, never in a short rally;
  - `isServeTouch`;
  - near-miss classifier (in / just out / out on each axis + the worse-axis corner);
  - ping pitch (0.8 / 1.3 ends, monotone, nil / NaN);
  - antenna hit vs wide / over;
  - bed slew (no jump, no overshoot, the same at 30 / 60 / 144 fps).
- **Mutations: 11 of 11 killed:** no running peak, no cap, serve counted, reset leaving touches, swell latch removed, size cap removed, JustOut ignored, X axis only, ping reversed, antenna ignoring Z, slew jumping to its target.
- **Hash:** client + Config `Audio` / TuneList only. The sim reads no `Audio.*`, so a1ba1027 is unchanged (by reasoning).
- **Source rows updated:**
  - `HeldBallsNetThump` R-146: `advance` now has 3 NetHits (net, tape, antenna), all behind `playOnce`.
  - `ReceiveRecoil` row 15: `Predicted`'s Touch call has the new `serve` argument.
- **check_all:** PASS, all 7 checks (364 s, 235 run + 2950 cached).
  - The first run hit the tool's 20-min time limit and was stopped.
  - The second run failed only the two source rows above. Those rows are fixed, and the third run is the PASS.
- **Owed:**
  - **(lane A / the human):** make and upload `crowd_ohh`, `tape_ping`, `let_cord` (the game-sfx skill's synth), and upload crowd_bed / crowd_swell (T-189 part A). Then the Studio audio capture of a long rally and a just-out ball (T-199's A part), and the human's ear on the reel.
  - **Not built:** "a kill" swell (README); the task only asks for the long-rally swell.
  - **Note:** the bed plays everywhere once uploaded, not only in matches. The client has no match-state hook here; the Crowd volume slider governs it.
- **Next (C):** T-203.

### T-203 part 1 (items 1 + 3) — DONE (Coder C)
- **Split:** items 1 and 3 are in this commit. **Item 2** (draw-delay near a remote receiver, BallRenderer / BallTimebase) is part 2, my next iteration. It is netcode on its own (the 18-stud `RemoteDrawNear` blanket is why a teammate's receive near us draws on the real clock).
- **Item 1: PERFECT on the platform sweet spot.**
  - New `TouchMath.receiveSweetSpot(root)` = root + horizontal facing × `RootOffset.Receive.Back` (1.4) + up × `Down` (0.2). **`BallPhysicsEditor.RootOffset.Receive` matches** `Anim.ReceiveContact.Forward / Up`; a row pins them equal. Yaw only; the Zone multiplier doesn't move it.
  - `TouchMath.gradeCentre(kind, root, shape)`: Receive → the sweet spot; Set / Spike → the hitbox centre as before.
  - `centreDistance(shape, p, inflate, from?)`: the new optional `from` moves the zero point; the units stay the inflated half-extents.
  - `gradeTouch` measures distance and "leaving" from `gradeCentre`. That one function is the server grade, `TouchCallout.predictGrade` and the ring (`ReceiveRing.perfectAt` calls predictGrade), so all three moved together. No code change in the ring.
  - **What changed in numbers:** the sweet spot sits 0.32 from the box centre in box units (mostly the box's local Y). Before, a buffered press on a ball falling onto the forearms fired at the client box skin at 0.64 from the box centre: **good, never perfect**. Now it is ≈ 0.32 from the sweet spot: **PERFECT**.
- **Item 3: the public perfect bit takes the mash cap (A-192).**
  - New pure `FeedbackMath.publicMash(book, id, grade, t)`: `mashGrade` against that player's last graded touch, then it records `t`. No id (a launch) or no grade (a bot) neither caps nor records. `forgetMash(book, id)` clears the entry.
  - `BallService.broadcast` builds `payload.perfect` from the capped grade on `current.touchTime` (the touch's own t, GameClock). The toucher's copy (`withGrade`) keeps the uncapped grade. `PlayerRemoving` → `forgetMash`, so a rejoin starts clean.
- **Rows:** new `tests/PerfectPlatform.spec`, 6 rows:
  1. sweet spot = RootOffset = ReceiveContact; yaw only; pitch ignored; the multiplier doesn't move it; Set keeps its box centre.
  2. A ball through the sweet spot from 3 directions grades PERFECT there; client = server.
  3. A buffered press (client skin, tolerance 0, interpolated entry) on a drop and a steep lob, at 30 / 60 / 144 fps × 3 phases: top-face entry, PERFECT, and the server agrees.
  4. The ring's target is ≤ 0.5 stud from the sweet spot (straight / lob / spike).
  5. publicMash: 0.24 s → no bit; 0.25 s → the bit (exact binary times); a first press; players independent; a good press counts; leave + rejoin clean; no id / no grade.
  6. Wiring (source).
- **Re-pinned:**
  - `TimingGrade` rows 3 / 3b: the Receive passes go through `gradeCentre`. Row 3b's 30 fps grid may skip the early run on a front pass: the sweet spot is 1.4 forward, so the ball enters already in the good band. Row 3 at 240 Hz still reads EGPGL for every pass.
  - `ReceiveRing` balls aim at the sweet spot. Its row 3 "ring closes on the PERFECT frame at 30 / 60 / 144" passes unchanged on them.
- **Mutations: 4 of 4 killed (hand-run):** mash `<=` at the edge (row 5), the hip centre in `gradeTouch` (rows 3 + 4), the public bit from the uncapped grade (row 6), forget not called (row 6).
- **Hash:** `TouchMath.timingGrade` / `gradeTouch` run on the server but only label a player's touch (bots get no grade; no ball builder reads a grade, T-165 row 6). The public bit is a broadcast flag. **Measured: a1ba1027 unchanged** (`tools/default_hash`, 60 x set, inputs aaa9e5f6ba8a).
- **check_all:** PASS, all 7 checks (963 s). The first two runs failed only on stylua formatting.
- **Owed (lane A, Studio):** the ring strip of three receives with the ring closing at the forearms; the human's look at PERFECT frequency on real receives (Feedback.Grade.PerfectCentre 0.35 is now measured from the forearms).
- **Next (C):** T-203 part 2 (item 2), then T-197.

### T-197 — DONE (Coder C)
- `tests/SkillSync.luau`: `SkillSync.SKILLS` = { vfx-flipbook, game-sfx, **master-prompt** }. `lune run tools/skill_sync --fix` copied `docs/skills/master-prompt/` (SKILL.md, references ×3, scripts/lint_prompt.py) to `.claude/skills/master-prompt/`; `[skill_sync] ok: 3 skills, 28 files`. The skill only writes briefs / expands thin text: the Architect's TASKS text wins on scope (its own SKILL.md says it never invents requirements).
- **A fresh session lists it:** this session's skill list picked up `master-prompt` right after the copy.
- **Rows (`SkillSync.spec`):** the real-repo row now pins 3 skills incl. master-prompt and its SKILL.md front matter (`name: master-prompt`); new row "a drifted master-prompt copy fails the real-repo check" (the copy's SKILL.md read with 6 extra bytes → FAIL with the exact differs line). **Mutation (seen):** master-prompt dropped from SKILLS → both rows fail.
- **Hash:** tools / tests / .claude only; a1ba1027 unchanged by this change (check_all WARNs that the tree's Config / TouchMath / TuneList changed since the recorded 6977dac7; T-203 part 1 already measured a1ba1027 on those).
- **check_all:** PASS, all 7 checks (584 s; affected 22 of 296 specs; skill_sync ok: 3 skills, 28 files).
- **T-203 part 2 (item 2) blocked on Q-145:** as written it can't help a receiver nearer than ≈ 23 studs (18-stud near + SprintSpeed closing at 0.5 s/s catch-up). Q-145 has the numbers and a proposed (a) own reach per frame + (b) close at the real approach speed. C goes on with R-199 next.

### R-199 — FIXED (Coder C)
- **(a) Serve toss timeout:** new pure `PoseMath.tossRefuseGrace(base, margin, rtt)` = `max(base, rtt + margin)` (nil / negative / NaN rtt → 0, so the 0.3 s floor). New `Anim.ServeTossRefuseMargin = 0.15` (Config + TuneList 0..1). BodyAnimator passes `tossRefuseGrace(ServeTossRefuseGrace, ServeTossRefuseMargin, ownRoundTrip())` to `tossRefusedExit`; the R-035 TossRefused message still ends a refused toss at once.
  - **Fact-check of `Player:GetNetworkPing()`:** the create.roblox.com Player page lists the method (returns `number`, Write Parallel) with **no description**: units and one-way vs round trip aren't stated. The project has no client RTT estimate of its own (no NetClock; GameClock has none). `ownRoundTrip()` reads it as seconds and treats it as **one-way** (round trip = 2 × ping; comment says so). If it's really the round trip, the lost-message fallback is only longer, which is the safe side. pcall → 0 on error.
- **(b) Own block dedupe:** `Anim.OwnBlockDedupe` 0.15 → **0.5** s (TuneList step 0.05, max 0.5 → 1).
- **Rows:** `ServeTossRefuse.spec` +2: the grace table (0.3 floor at RTT 0 / nil / negative / NaN / 0.15; 0.65 at RTT 0.5); frame rows at RTT 0.5 × 30 / 60 / 144 fps × both toss shots: an accepted toss (hold clears at RTT + 1 frame) is not cut; a lost refusal ends on the first frame past release + grace, at most grace + 1 frame (ServeToss; JumpServeToss's 0.45 s clip ends first and the row says so). Source row pins the wiring. `PoseMath.spec` R-061 row: D = 0.5, the echo 0.3 s after our press plays no second BlockPress. The existing −3..+3 frame rows run at the new D unchanged; the 0.3 s rows still pin the floor.
- **Mutations (in the rows):** fixed 0.3 grace → the RTT 0.5 accepted toss is cut at every fps (red); the old 0.15 dedupe → a double BlockPress (red); `trip + margin` → `trip` is red on the 0.65 row.
- **Hash:** client animation only (Anim.* keys are not read by the sim / server); a1ba1027 unchanged by reasoning. check_all WARNs that Config / TouchMath / TuneList changed since the recorded 6977dac7, as in T-197 (T-203 part 1 measured a1ba1027).
- **Studio:** none needed for the rows; a lag-0.3 serve look is owed (lane A, optional batch row).

### T-203 part 2 — DONE (Coder C)
- **A-195 (a) + addendum, built:** `BallTimebase.ahead` / `behindFree` take `near` as a number or a function of s (asked at each sample's own s, behind now = negative). New pure `BallTimebase.near(speed, p)` = min(`Ball.RemoteDrawNear` 18, MaxReach + ball radius + |v| / 30 + g / (2 · 30²) + SprintSpeed / 30); NaN / inf / negative speed → 18. New `BallTimebase.maxReach(get)`: per kind (Receive / Set / Block / Dive / Spike) |offsets| summed (as the old spec row did, + BoxSide / HandSide) + the Box half-diagonal or the Sphere radius (read by `Shape`) × Zone × WideGuard, + `touchGrowth`; `Net.HitTolerance` stays out. `BallRenderer.limitFor` reads it through Tune (TuneList paths) / Config (the rest), and asks near at the path's own speed there (`Trajectory.velocityAt`, the path's own g). The (b) catch-up path is not added (A-195 (b) no).
- **Numbers:** MaxReach 12.09 (the spike sphere 10.9 + growth 0.19). near(20) 13.55, near(60) **14.88**, near(150) 17.88 (cap 18). Class F note in the module header: the 1/30 frame is the assumption, as before.
- **Rows (`BallTimebase.spec`, 16 pass):**
  - "near per speed": MaxReach ≥ every kind's reach + growth (= the spike sphere today); near(20 / 60 / 150) ≥ reach + radius + one frame of the ball and of us at 30 / 60 / 144 fps, ≤ 18; near(400) = 18; NaN / inf / −1 → 18; a Spike radius +1 and a Sphere receive move MaxReach (Config read, not a literal).
  - "remote receive 20 / 25 studs from a standing us at lag 0.1": the incoming ball (60 studs/s) carried 0.1 behind from the attack, worst touch-arrival phase, 30 / 60 / 144 fps: **0 studs past the platform**, and the receive is adopted at delay 0.1 (it turns at the drawn contact). **20-stud margin printed: 0.24 stud** (near(60) + 24.4 × 0.2 = 19.76).
  - 15 studs: the fly-through stays (A-195 (c)), never worse than the fixed 18: past 4.60 / 4.75 / 4.88 (fixed 18: 6.00) at 30 / 60 / 144.
  - "in our reach the delay is 0 (sprinting at the ball)": balls at 20 / 60 / 150, us at SprintSpeed, start 30–80 studs, 30 / 60 / 144: no frame drawn off the real path while the swept segment could reach the next frame's root, and the drawn clock never runs faster than 1 + CatchUp (+ one sample step).
  - The existing attack / just-out-of-reach rows now check "delay 0" against the per-speed near.
  - Per-s near unit rows (ahead / behindFree ask near at the sample's own s).
- **Mutations:** in the rows: the fixed 18 back → the 20-stud row fails at 30 / 60 / 144; near without SprintSpeed / 30 → frames off the path in reach at 30 fps. Hand-run on the source (all killed): no `close × frame`, no cap, no growth, offsets dropped, `speed < 0` guard, `nearAt(near, at)` / `nearAt(near, 0)`.
- **Measured (A-195, `match_record` 6v6, 20 rallies; distance from each receive / dig contact to every same-team root, snaps interpolated):**
  - seed 1 (55 touches, 275 pairs): < 14 **13.5 %**, 14–19 **11.6 %**, 19–23 **8.0 %**, > 23 **66.9 %**.
  - seeds 1–3 (140 touches, 700 pairs): 12.1 % / 11.7 % / 7.6 % / 68.6 %.
  - The 14–19 band is ~12 %, under A-195's 30 % bar, so no new question. (a) adds the 19–23 band (~8 % of teammate views) to the fixed set (> 23 before).
- **Hash:** BallTimebase is read only by the client's BallRenderer (draw clock); the sim / server never call it. a1ba1027 unchanged by reasoning.
- **check_all:** PASS, all 7 checks (288 s; affected 47 of 296 specs). The first run failed only on stylua formatting. `default_hash --record` refreshed (a1ba1027, cache hit).
- **Owed (lane A, Studio):** a lag-0.1 look at a bot teammate's receive ~20 studs away (the forearms meet the drawn ball), with the T-203 ring strip.
- **Next (C):** R-202 (late-receive floor), then R-203.

### R-202 — DONE @ (this commit) (Coder C)
- **Fix:** the late receive's scan floor is now one shared pure helper, `TouchMath.lateReceiveFloor(traj, t, historyOldest?)` = max(traj.t0, t − Net.MaxRewind), plus, on the server only, `oldest history sample + HitSweepTime` (the sweep's first end never reads a clamped root; a history too short → no contact → `out_of_range`, never an extrapolated root). `TouchService.receive` passes its clamped `t` and `historyOldest(player)` (new local: `history[player][1].time`); was `now() − MaxRewind`. The client's `lateReceivePredictAt` calls the same helper at the release (same value as before). The comment at the scan says the clamps on t stay and only the floor moved. The deepest scan is MaxRewind + LateGrace + HitSweepTime = 0.35 s < HistorySeconds 1 (a row). No new Config.
- **"Late" in the rows** = after the last tolerant contact (the latest τ whose server sweep touches the box + HitTolerance), not after the exact box exit: with the sweep and tolerance, a release 0.09 s after the box exit is still a normal receive on A's trial path (R-171 row 3), so the grace (0.08 s) is measured from that last contact.
- **Rows (`LateReceivePredict.spec`, 14 pass; 5 new):**
  - 0.06 s late at one-way 0 / 0.1 / 0.2 / 0.25 s: t = the release, server τ = the client's `lateReceivePredictAt` τ exactly (the last tolerant contact, on the grid).
  - 0.09 s late: refused at 0 / 0.1 / 0.2 / 0.25 / 0.3, and the client predicts no contact.
  - **One-way 0.3 s: refused, not accepted as R-202 asked.** `t` is clamped to release + 0.05, so the scan covers only release − 0.03 … + 0.05 whatever the floor is. 0.025 s late still receives at 0.3. It is the clamp on t (kept) that limits it, not the floor → **Q-148** (proposal: keep it; moving the clamp needs its own item).
  - Mutation, in the rows: the old floor `now − MaxRewind` refuses the 0.2 and 0.25 rows (0 / 0.1 still accept).
  - `lateReceiveFloor` unit rows: t0 / t − MaxRewind / history newer → oldest + h / deep history and history older than t0 → no effect. A history that starts at the contact → refused; the mutation without the history term → accepted.
  - Wiring: the server calls `TouchMath.lateReceiveFloor(traj, t, historyOldest(player))`, the old `now()` floor is gone, and the client calls it at `releaseT`. `PlayerAssist.spec`'s T-133 wiring pin is updated to the new call.
- **check_all:** PASS, all 7 checks (827 s; full: 296 of 296 specs; 943 passed + 2279 cached, 0 failed). The first try was stopped at the 10-min background limit and re-run.
- **Hash:** `default_hash --record`: **a1ba1027, unchanged** (measured, 60 x set full run, inputs c6b165a053c5; the sim never runs TouchService's late scan, and the client floor value is identical).
- **Owed (lane A, Studio, batched):** the T-133 late-grace row at `IncomingReplicationLag` 0.1 and 0.2 (restore 0).
- **Next (C):** R-203 (Stillpoint Zone at the press).

### R-203 — DONE @ (this commit) (Coder C)
- **Fix:** the Stillpoint pick reads the Zone at the **rewound press** (`pressT`, from `CheckSpikeContact`), R-037's rule:
  - `TouchService:StillpointPower(player, t)` → `GetZoneMultipliers(player, t)`; `startFreeze` passes `pressT`.
  - `TouchService:StillpointSpike(..., power, pressT)` → `SpendForTouch(player, SpikeCost, pressT)`; `FreezeState` keeps `pressT`, and `endFreeze` passes `state.pressT`.
  - **Not `gameT`, as R-203 suggested:** `gameT` is the freeze instant, and `freezeShift` holds the game instant the request **arrived** (the ball is re-timed by d = arrival − press instead of the clock rewinding). Passing `gameT` would read the Zone at arrival, the same as today's `now()`, so it would fix nothing. `pressT` is the rewound press time, clamped to `[now − MaxRewind, now]`, which is what `spike()`'s `t` is. The trajectory still starts at `gameT`; only the Zone reads moved. No Zone code changes, no new Config.
- **Rows (`Stillpoint.spec`, 2 new, 20 pass):**
  - With `freezeShift`'s gameT: Zone ends 0.1 s after the press and the request arrives 0.15 s after → power = Zone power and cost = the Zone cost at `pressT`; at `gameT` both are 1 (why not `gameT`). Ends before the press → 1.0 / full cost. Still on → Zone.
  - Source rows, scoped to each function's own body (the same calls with `t` exist in `spike()` / `receive()`). Mutants, all killed: `t` dropped in StillpointPower, `pressT` dropped from the pick's SpendForTouch, `gameT` passed to StillpointPower, `state.gameT` passed instead of `state.pressT`.
- **check_all:** PASS, all 7 checks (517 s; affected 56 of 296 specs; 625 passed + 2599 cached, 0 failed). The first run failed only on stylua formatting.
- **Hash:** a1ba1027 -> a1ba1027, unchanged (check_all's default_hash --check: the sim inputs are unchanged and the sim doesn't run TechniqueService or TouchService).
- **Studio:** none owed (server time argument only; R-203 asked for none).
- **Next (C):** STANDBY (Q-148 open), then T-177 after the human's key.
