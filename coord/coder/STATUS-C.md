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
> Entries from 2026-11-30 to ServeIntent (b) (2026-12-03, closed ones only): `coord/coder/archive/STATUS-C-to-2026-12-03.md` (grep it by ID).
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

### T-171.1 — DONE (Coder C)
- **Pick:** lane C was empty (ServeIntent waits for ledger room, A-168 / A-169). T-171 is lane B's standby item, B hadn't claimed it, and B is on
  A-164 step 4. Claim 001f2cad. No Studio.
- **Baseline:** claim 001f2cad; committed on bead08da (A's T-168.S1, Anim only, came in before the push); default hash 177f502c. Expected: hash IDENTICAL (`Bot.RunFullSpike` default 0, KILLED).
- **Changed (A1 refactor, A-168):** `BotBrain.attackMinTau` uses the full-spike min tau only when `fullSpike` is passed (A-077 item 1's
  RunRetryFull retry, still live). The `Tune.get("Bot.RunFullSpike")` branch is gone. `Config.Bot.RunFullSpike` + its FLAG tag and the
  TuneList row are deleted. Comments on `fullSpike` / `lowestSpikeContactY` restated. No other bot file touched.
- **Rows:** `RunAttack` "RunFullSpike 1" row now tests the same assertion through the live `fullSpike` argument, not the deleted flag. I
  kept it instead of dropping it, because the path is still reached through RunRetryFull. It stays in the BallTime1 pin list under its new
  name. `BlockGlide`'s default row checks the key is gone. **Mutation (seen, restored):** `attackMinTau` ignoring `fullSpike` → 3 RunAttack
  rows fail (the converted row, A-077 item 1, R-184 item 1).
- **Hash:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a156base` → **IDENTICAL** (32 sets; Config hash
  moved, play didn't). `default_hash --record` = **177f502c unchanged** (inputs 138ecd578457, re-recorded on bead08da). check_all: `177f502c -> 177f502c`.
- **Ledger:** `tools/flags` lists no RunFullSpike. `BUILT 6, MEASURED 0, FLIPPED 15, KILLED 12, RELEASE 2`. The WARN `6 > 4` is unchanged
  (BUILT flags only).
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** on bead08da + this change (573 s; test_all 2595 + 144 cached = 2739). The first
  run failed stylua (BlockGlide row formatting), so I ran stylua and re-ran: PASS on eb35ceb0 (674 s). `git pull --rebase` failed on `src` (the
  known C-clone lock), so I re-applied the diff on origin/main without a rebase and ran check_all again (the PASS above).
- **Owed:** none (no Studio surface). **CI:** `gh` isn't installed here; Architect please check the sha.
- **Next:** T-171.2–.5 (IntentKeep, ReadShadowKeep, ReadMatch, SealLine) are still lane B's. C takes the next one if B is still on step 4
  and lane C is still empty.

### T-158 step 1 — DONE: attack-value table (set option × blockers × pass, apes blockers × quality) on 177f502c; findings → Q-127 (Coder C)
- **Baseline:** origin/main f4b72ccb (claim; committed on 5f41e3c0; upstream since e1fd608d is coord / docs only), default hash **177f502c**. Predicted: the value runs backwards vs kill, as B's pre-T-155
  ApeCalib table said. Step 2 (`AttackValue` + `Bot.AttackCal`) is not claimed.
- **Changed (tests / tools only, no src):**
  - `tests/ApeCalib.luau`: its plan-matching rule is now `ApeCalib.planFor(touches, i, kind, plans, setOk?)` (same rule, same results:
    ApeCalib.spec 4 / 4 unchanged). T-158 reuses it instead of copying it; a set plan's test can be passed in (flag-0 plans have no
    `setValue`).
  - New `tests/AttackCalib.luau` + `tools/attack_calib <dir-or-log> [more arms]`. Set attacks: the plan's option × the blockers it
    charged the chosen option (its `options` entry; 0 / 1 / 2 / 3+) × pass (good ≤ `Bot.PassQualityRadius`, −1 = out of system = bad)
    → n, kill / block-touch / dug / error %, **swap %** (another bot than the plan's hitter attacked) and the mean value
    (`BotTeam.setValue` at that pass). Apes: `apeBlockers` × `apeQuality` (< 0.5 / 0.5–0.8 / ≥ 0.8), value = `apeValue`. Cells under
    n 50 are marked. Outcome = `MatchRecord.attackOutcome`.
  - **No new log fields:** `setplan` already carries the option, hitter, tempo (nil at `SetByTempo` 0), `passError` and every option's
    `blockers`, so no BotBrain / MatchSim edit was needed.
- **Rows** (`tests/AttackCalib.spec`, 7): bin edges (blockers 3+, quality, the pass radius, −1 = bad); a set attack matched to its own
  plan (the last before the Set, not the rally's first) with the chosen option's blockers and the value at the pass; an out-of-system
  pass + a lost attack (bad cell, OOS bonus, error); a swap stays in its plan's cell, no-option / no-plan counted not binned; an ape on
  its own plan, a no-ape plan doesn't match it; the report. **Mutation (seen, restored):** `_firstPlanForTests` = true (the rally's first
  plan) → the own-plan row FAILS (6 / 7); a row pins the hook's effect.
- **Hash:** no src change → **177f502c, IDENTICAL by construction** (nothing the sim loads changed; check_all's stale-hash line below).
- **Logs:**
  - Sets: `.cache/sweeps/a156base` (177f502c flag 0, 60 × set × 4, 240 logs). Used instead of a150base: that one is on the old default
    6e8d3d97, and a156base already has every field.
  - Apes: new arm `Bot.Ape 1` + `Bot.ApeMaxBlockers 3`, seeds 8500–8519 × set × 4 → `.cache/sweeps/t158ape` (phase hashes 086276d9 /
    33d9101d / d9bb8508 / a2a6c7a5; 0 invariant fails, 0 rejects, no missing seeds; side-out 74.6, kill 47.0, dig 43.3 phase mean).
- **Measured — sets, a156base** (23 620 binned; 0 unmatched; 1945 plans had no option ready (fall-back set); swaps 11 020 = 46.7 %):

  | cell (option / blockers / pass) | n | kill % | block % | dug % | swap % | value |
  |---|---|---|---|---|---|---|
  | outside / 1 / good | 562 | 37.0 | 22.6 | 53.0 | 0.5 | 0.40 |
  | outside / 2 / good | 824 | 38.7 | 31.6 | 44.1 | 1.9 | −0.20 |
  | outside / 3 / good | 309 | 34.0 | 22.0 | 49.5 | 2.9 | −0.80 |
  | opposite / 2 / good | 491 | **65.8** | 22.8 | 22.4 | 3.3 | −0.20 |
  | middle / 1 / good | 87 | 55.2 | 31.0 | 35.6 | 78.2 | 0.60 |
  | middle / 2 / good | 1169 | 45.0 | 23.0 | 45.7 | 85.2 | 0.00 |
  | middle / 3 / good | 11 224 | 52.1 | 18.0 | 41.7 | 77.4 | −0.60 |
  | outside / 1 / bad | 56 | 33.9 | 23.2 | 50.0 | 3.6 | 0.90 |
  | outside / 2 / bad | 1337 | 36.1 | 23.2 | 48.4 | 6.7 | 0.30 |
  | outside / 3 / bad | 3117 | 25.8 | 23.8 | 57.1 | 5.1 | −0.30 |
  | opposite / 2 / bad | 721 | 51.0 | 16.2 | 40.5 | 40.6 | −0.20 |
  | opposite / 3 / bad | 600 | 51.5 | 23.5 | 35.5 | 25.0 | −0.80 |
  | pipe / 2 / bad | 1151 | 42.1 | 12.7 | 51.7 | 26.8 | −0.40 |
  | pipe / 3 / bad | 1843 | 28.4 | 5.0 | 69.2 | 11.9 | −1.00 |

  (cells with n < 50 omitted here; the tool prints them marked. Error % is 0.0–0.1 in every cell.)
- **Measured — apes, t158ape** (1953 apes, 0 unmatched): b0 / q ≥ 0.8: n 148, kill 37.8 %; b1 / q ≥ 0.8: n 691, 50.2 %; b2 / q ≥ 0.8:
  n 1012, 53.1 %; every other cell n < 50 (q 0.5–0.8: 72 in all; q < 0.5: none; b3: 31).
- **What it says:** (1) within an option, kill doesn't fall with blockers charged (outside 37.0 / 38.7 / 34.0; middle 55.2 / 45.0 /
  52.1; apes 37.8 / 50.2 / 53.1); (2) across options the value runs backwards (opposite b2 at −0.2 kills 65.8 %, outside b1 at 0.4
  kills 37.0 %); (3) **78 % of middle sets are hit by another bot than the planned hitter** (the set still goes to the middle: swapped
  attacks meet the ball at |Z| 3–7), so the blockers were charged for a hitter who mostly doesn't hit; (4) no good-pass pipe cell has
  n ≥ 50; bad passes have n ≥ 50 for outside, opposite and pipe, so step 2 can fit `KillBaseBad`. How step 2 fits on this → **Q-127**
  (proposed: fit on all matched attacks incl. swaps; expect BlockKeep ≈ flat; the swap is lane B's to look at).
- **Checks:** `[check_all] PASS: all 6 checks (192 s; step 4 local; cache + affected 25 of 264 specs); fingerprint 57e88f4dbdfc` (re-run on e1fd608d after A's A-172 code came in; the first run on f4b72ccb passed too).
  Its `WARN default hash: 177f502c -> ?` names `Config.luau` / `TuneList.luau`, changed since the 7ebefab1 record by B's e376a834
  (comment-only retag) and A's 7baf6545 (Anim run-pose values). Not from this commit (no src change here); the next `default_hash
  --record` clears it.
- **Owed:** none (no Studio; tools / tests only).
- **Next (C):** T-158 step 2 (`AttackValue` + `Bot.AttackCal` 0, fitted on this table) once Q-127 is answered or not objected to; it
  adds one BUILT flag (ledger undecided 3 → 4, at the cap). Else standby.

### T-158 step 2 — BUILT behind Bot.AttackCal 0 (AttackValue + the fit); flag 0 IDENTICAL; the fit FAILS its calibration check at flag 1 → Q-128 (Coder C)
- **Baseline:** claim 207efb90; built on origin/main 75f35fe7, committed on 1e6cee16 (B's A-171 (a) BotBrain change came in mid-task, A's T-172 and T-169.1 pose changes at the end: re-based each time; every check
  below is on the combined tree). Default hash **177f502c**. Predicted (Q-127 / A-175): BlockKeep fits about flat; flag 0 unchanged.
- **Changed:**
  - New pure `src/shared/AttackValue.luau`: `AttackValue.set(option, blockers, bad): number?`, `AttackValue.ape(quality, blockers)`.
    Flag 0 is the T-083 / T-147 formulas, the same expressions in the same order (SetValue − BlockerCost·n, + OutOfSystemBonus on a
    bad-pass outside; ApeValue·q − BlockerCost·n). Flag 1 = `KillBase[o]` (`KillBaseBad[o]` after a bad pass) × `BlockKeep.b<n>`,
    ape = `ApeKill` × q × `BlockKeep.b<n>` (3+ blockers = b3). The bad-pass middle is nil at both flags.
  - Call sites, the ones T-158 names: `BotTeam.setValue` keeps its `ready` gate and calls `AttackValue.set` (it used to hold the
    formula itself). `BotBrain.apeValue` calls `AttackValue.ape`, plus one require. setAudit is untouched: no new log field needed.
  - Config.Bot: `AttackCal = 0` (FLAG C made:T-158 decide:T-158 rule:A-150 state:BUILT), `KillBase`, `KillBaseBad`, `BlockKeep`,
    `ApeKill`, with the fit's command, hash and seeds in the comment. TuneList: `Bot.AttackCal` plus every fitted number.
    **Deviation:** BlockKeep is `{ b0, b1, b2, b3 }`, not an array: Tune paths are string keys (`Bot.BlockKeep.b2`).
  - `tests/AttackCalib`: `AttackCalib.fit` (weighted least squares, n ≥ 50 cells; alternating closed-form bases / BlockKeep, with
    pool-adjacent-violators for "non-increasing" and the cap at b0 = 1), `fitReport` with residuals (FLAG > 5 pt on n ≥ 200),
    `tertiles` (the value thirds, ties kept together), `killFalls`. Ape cells now sum the planned quality, for the cell mean.
  - `tools/attack_calib --fit <sets> [apes]` (the fit) and `--cal <rallies> [seed]` (the live calibration check on a flag-1 match).
- **Fit** (`lune run tools/attack_calib --fit .cache/sweeps/a156base .cache/sweeps/t158ape`; 177f502c flag 0, 60 × set × 4 + the ape
  arm 8500–8519 × 4), Q-127 / A-175 rules: every matched attack in its option's cell, swaps included.
  - `KillBase` outside 0.373 / opposite 0.658 / middle 0.514 / **pipe 0.433** (no good-pass pipe cell with n ≥ 50: bad-pass pipe 0.337
    × the pins' good / bad (0.373 + 0.658) / (0.290 + 0.512)). `KillBaseBad` on the bad-pass cells (all three have n ≥ 50, so the
    OutOfSystemBonus fallback isn't needed): outside 0.290 / opposite 0.512 / pipe 0.337.
  - **`BlockKeep` 1 / 1 / 1 / 1:** within an option, kill doesn't fall with the blockers charged, and the ape b0 cell (37.8 %) sits
    below b1 / b2 (50.2 / 53.1), so the non-increasing fit pools at 1. The spec's synthetic row shows the fitter does recover a
    falling BlockKeep (1 / 0.8 / 0.6 / 0.5) when the data has one. `ApeKill` 0.514.
  - Residuals (real − fitted, pt): outside good b1/b2/b3 −0.3 / +1.4 / −3.3; opposite b2 0.0; middle b1/b2/b3 +3.7 / **−6.4** / +0.6;
    outside bad b1/b2/b3 +5.0 (n 56) / **+7.2** / −3.2; opposite bad b2/b3 −0.2 / +0.3; pipe bad b2/b3 **+8.4 / −5.2**; ape b0/b1/b2
    −11.5 (n 148) / −0.4 / +1.9. **4 flagged (n ≥ 200):** middle b2 good, and three bad-pass cells. On bad passes blockers *do*
    lower the kill (outside b2 → b3 36.1 → 25.8 %, pipe 42.1 → 28.4 %): a missing bad-pass BlockKeep term, reported, not added.
  - ApeTouchDiscount 0.3 / ApeMargin 0.2 keep their numbers. At flag 1 they are 30 / 20 kill-share points, so an ape needs only
    apeV ≥ setV − 0.1 (no retune here).
- **Calibration check: FAILS.** `lune run tools/attack_calib --cal 200` (flag 1, seed 8500 CRN, 200 rallies; 40 rallies give only 89
  set attacks, 1 third with n ≥ 30): value thirds **33.1 % (n 175, value 0.290–0.512) → 50.3 % (n 147, 0.514) → 41.4 % (n 116, 0.658)**: kill falls 8.9 pt into the top third, exit 1 (FAIL). The top third is the opposite. At flag 1 it is the default good-pass set and kills
  41.2 % (n 97, block touch 45.4 %), against 65.8 % (n 491, 22.8 %) at flag 0, where it was picked only when it charged fewer blockers
  than the middle. Its swap rate is 0–3 %, so R-192 doesn't explain it. The table is off-policy → **Q-128** (proposed: no step 3 on this
  fit; after R-192, one on-policy refit round, else KILLED (kept) and close T-158).
- **Rows** (`tests/AttackValue.spec`, 9): flag 0 = the old formulas, bit for bit (option × 0–3 × good / bad, apes q × 0–3); flag 1 =
  KillBase / KillBaseBad × BlockKeep with distinct BlockKeep, 3+ = b3, quality 0 → 0; bad-pass middle nil at both flags (and allowed
  good); BotTeam.setValue / BotBrain.apeValue = AttackValue at both flags (+ not ready → nil, the radius edge ± 0.01); Config's fitted
  numbers (BlockKeep non-increasing from b0 = 1, shares in (0, 1), no bad-pass middle); the fit recovers synthetic KillBase /
  BlockKeep / ApeKill / KillBaseBad / the pipe ratio to 1e-6, ignores n < 50, and kill rising with blockers pools to a non-increasing
  BlockKeep; PAV; value thirds keep ties; the calibration rule on a known table (30 / 50 / 70 % passes).
  **Deviation:** the live calibration row is the tool (`--cal`), not the spec. It fails at this fit, and a 200-rally match is ~110 s
  (Q-128 item 3).
  **Mutations (seen failing, restored):** AttackValue flag 1 using KillBase on a bad pass → the flag-1 row FAILS; flag 0 with
  OutOfSystemBonus × 0.5 → the bit-for-bit row FAILS; the values negated (`_negateForTests`) → the calibration rule fails (in-row).
  AttackCalib.spec 7 / 7 unchanged; FlagLedger 7 / 7 (undecided **4 = the cap**, no warning); TuneList 5 / 5.
- **Hash:** flag 0: `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a156base` → **IDENTICAL** (32 sets, on 75f35fe7 + this change; Config hash 1be90a55 vs 8d6e760b, play unchanged). `default_hash --record` (60 × set) → **177f502c**, re-recorded after A's T-172 Config came in (Anim values only): inputs 0ffa7a6fc34b, HEAD 63fff8e2.
- **Checks:** on the final base 1e6cee16 (A's T-169.1, unwired PoseStepper + Anim Config keys, came in after the first pass): `[check_all] PASS: all 6 checks (729 s; step 4 local; cache + affected full); fingerprint b5c493e08376` (267 of 267 specs; 2616 passed + 152 cached = 2768). Its `WARN default hash: 177f502c -> ?` names Config / TuneList (A's Anim.Style keys after my 63fff8e2 record; A reports --same IDENTICAL 177f502c). Before that, on 63fff8e2: `PASS (935 s); fingerprint f103e9e61e3b` (full: 266 of 266 specs; test_all 2617 passed + 144 cached = 2761; `default hash: 177f502c -> 177f502c`; flags BUILT 4, undecided 4 = the cap). The first run on 75f35fe7 passed too (444 s, after a stylua fix in the new spec).
- **Owed:** none (no Studio; flag 0).
- **Next (C):** step 2b waits for R-192 (B) and the answer to Q-128. Then the standby list.

### STANDBY: STATUS-C archive pass 2 — DONE (Coder C)
- **Baseline:** origin/main 3797233a; default hash 177f502c; predicted: no code change. Lane C has nothing claimable: T-158 step 2b waits
  for Q-128 and B's R-192; T-171.3–.5 stay lane B (7:09 PM check-in); T-165 part 1 is done.
- **Changed:** handbook 04 standby "move closed items to the archive". 10 closed entries moved **verbatim** to the end of
  `coord/coder/archive/STATUS-C-to-2026-12-03.md`: T-159 items 2–4, A-163, T-160 slices 1–3, T-171.0, R-190, the first archive pass,
  the A-171 retag duplicate, ServeIntent (b). Kept here: T-165 part 1 and T-171.1 (no explicit acceptance line found), T-158 steps 1–2.
  STATUS-C.md 896 → ~640 lines; both headers updated.
- **Hash:** no src change; 177f502c.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (480 s; cache + affected 6 of 267 specs). WARN default hash `177f502c -> ?` (Config / TuneList since 63fff8e2: the T-158 step 2 + T-169.1 keys; T-158 step 2 measured `--same` IDENTICAL + 177f502c, no src change here). CI: `gh` not installed here. Studio: none needed.
- **Next (C):** per A-176 (answered while this ran): STANDBY until B's R-192 lands, then the on-policy round (60 × set × 4 at flag 1 → refit → `--cal 200`; thirds hold → step 3, else AttackCal KILLED (kept) and T-158 closes).

### STANDBY: SeamAudit dive-gate mutation row — DONE (Coder C)
- **Baseline:** origin/main 33eba924 (my claim on 5a754b71); default hash 177f502c; predicted: tests only, no hash change. Lane C has
  nothing claimable (T-158 step 2b waits for B's R-192 per A-176; T-171.3–.6 stay lane B). Handbook 04 standby: "add a missing
  mutation row". The A-124 (b) entry (archive) noted the seam (a) mutation "dive dropped from the audit's gate" no longer turned
  SeamAudit row 3 red and said it needed a pure scene.
- **Changed:** `tests/SeamAudit.spec.luau` only. New first row, pure scene (IntentDefence.spec's set-up: side A spikes from
  (-7, 16, 8), side B defends, now = the take-off): one bot placed 3–24 studs off the top lane's receive point in ±X / ±Z (32
  placements). For every lane, `BotBrain.auditReadCells`' mask bit = `BotBrain.defenceCoverage`'s gate with the bot's spot on that
  lane's receive point. The row also asks for at least one lane a run reaches and at least one lane only a dive reaches
  (`motion.reaches` by the ball's time − 0.1 fails, the gate holds), so the dive half is exercised. No src change.
- **Mutation (run, restored; `git status` clean on src):** `auditReadCells` gate without `or diveStart(...)` → the new row FAILS
  ("bot 3 studs off along 1, 0, 0: mask bit vs the coverage gate: expected true, got false"). On the current ball the match rows
  "board 1 / board 2: the cells re-derive the read's coverage" also go red again (frame 226). So the earlier note no longer holds on
  the T-155 ball, but the pure row doesn't depend on which cells a 6-rally match happens to produce.
- **Hash:** tests only; 177f502c.
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (681 s; cache + affected 22 of 267 specs); fingerprint
  27e84c1516b8. The first run failed at stylua (line wrap in the new row); fixed with `stylua`, re-run green. WARN default hash
  `177f502c -> ?` is the existing Config / TuneList one since 63fff8e2 (T-158 step 2 + T-169.1 keys). Nothing here touches src.
  CI: `gh` isn't installed here. Studio: none needed.
  After the rebase onto fc199aab (A's R-191 FloorGuard / JointWriter / BodyAnimator code): **PASS: all 6 checks** (564 s;
  affected 22 of 268 specs; test_all 2776); fingerprint 4470d942344f. Then 74131f9a (architect, coord only).
- **Owed:** none.
- **Next (C):** STANDBY until B's R-192 lands. Then the A-176 on-policy round (60 × set × 4 at AttackCal 1 → refit → `--cal 200`).

### STANDBY: tools selene pass — DONE (Coder C)
- **Baseline:** origin/main 2a496096 (my claim on 66ba3607); default hash 177f502c; predicted: no behaviour change. Lane C has
  nothing claimable (T-158 step 2b waits for B's R-192 per A-176; T-171.3–.6 stay lane B). Handbook 04 standby: "fix a lint warning".
  `check_all` runs selene over `src` only (clean); `selene src tests tools` showed **6 errors + 10 warnings, all in `tools/`**.
- **Changed (tools only, no src / tests):** `assert(x)` → `assert(x, "<what>")` (roblox std wants the message; check_all x3,
  hook_commit_guard, tune_apply); block_share's two identical `touch accepted` / `attack` branches merged into one (same events kept,
  same order); line_cross's `pending` list removed (filled, never read; the kill count uses `openAttack`); dive_pancake_fit `cost`'s
  unused `delta` → `_delta`; shadowed locals renamed (bot_tune `why` → `entryWhy` / `guardWhy`, match_record params-file loop
  `v` → `value`, perf_bench `burstLines` param → `shown`); studio_autopilot (Studio Command Bar harness) keeps `shared.AP` on
  purpose → two `-- selene: allow(global_usage)` comments. Now `selene tools` → **0 errors, 0 warnings**.
- **Hash:** `tools/match_record.luau` is in the sim closure, so `lune run tools/default_hash --record` (60 × set, cold) →
  **177f502c** (inputs cbace9240f72, HEAD 2a496096). The re-record also clears the old `177f502c -> ?` WARN (Config / TuneList
  since 63fff8e2): check_all now prints `default hash: 177f502c -> 177f502c`.
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (143 s; cache + affected full, 268 of 268 specs); fingerprint
  d71a805d6166. CI: `gh` isn't installed here. Studio: none needed.
- **Owed:** none. **Proposal (not done, a check_all scope change):** add `tools` to check_all's selene step so this stays clean;
  say so if wanted.
- **Next (C):** STANDBY until B's R-192 lands, then the A-176 on-policy round.

### STANDBY: determinism-lint engine clocks — DONE (Coder C)
- **Baseline:** origin/main 2b10aee3 (my claim on d94368ad); default hash 177f502c; predicted: no behaviour change (tests only).
  Lane C still has nothing claimable (T-158 step 2b waits for B's R-192 per A-176; T-171.3–.6 stay lane B). Handbook 04 standby:
  "add a determinism-lint hit". Rule A3's wall-clock list missed Roblox's own clocks and the engine's second door.
- **Changed (tests only):** `tests/DeterminismLint.luau` gets 5 rules (all scope, not sim-only): `time(` and `elapsedTime(` (Roblox
  globals; `os.time` / `GameClock.time(` / `x:time(` don't count), `workspace.` / `workspace:` (the engine through its global: the
  `game:` rule's blind spot; a `workspace: Workspace` type field and `self.workspace` don't count), `GetServerTimeNow`,
  `DistributedGameTime`. 12 case rows in `tests/DeterminismLint.spec.luau`. The real tree has **one** hit: GameClock's `realNow`
  (`Workspace:GetServerTimeNow()`) → one allow entry with its reason in `tests/DeterminismAllow.luau`. No other file in scope
  (src/shared + the sim closure) reads any of them.
- **Mutations (seen, reverted, noted in the spec):** time rule without its frontier → the `os.time()` row fails (got 1); workspace
  rule without `[.:]%a` → the type-field row fails (got 1).
- **Hash:** 177f502c unchanged (nothing here is in tools/match_record's closure).
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (205 s; cache + affected 20 of 268 specs; test_all 2776); fingerprint
  8225a82cafd2. CI: `gh` isn't installed here.
- **Owed:** none. Studio: none needed.
- **Next (C):** STANDBY until B's R-192 lands, then the A-176 on-policy round.

### STANDBY: Rules mutation rows — DONE (Coder C)
- **Baseline:** origin/main 37bcf80a (my claim on 0e0fbe03); default hash 177f502c; predicted: tests only, no hash change. Lane C
  still has nothing claimable (T-158 step 2b waits for B's R-192 per A-176; T-171.3–.6 stay lane B; the 11:43 PM check-in says no
  takeover of R-192). Handbook 04 standby: "add a missing mutation row". `tests/Rules.spec` had no mutation notes.
- **Sweep:** 40 hand-written mutants of `src/shared/Rules.luau` (flipped comparisons, dropped clauses, dropped writes, across
  applyTouch / pointWinner / addPoint / decidingSet / setTarget / setWon / sideOf / teamOn / firstServer / matchPoint /
  matchWinner), each run against every spec that requires Rules (Rules, MatchFormat, OwnRetouch, SideSwap, MatchFlow,
  BlockResolve, StillpointOwnTouch, AutoPositions, Roles, OwnerMenu). File restored after each; `git status` clean on src.
  **35 killed, 5 survived.**
- **Changed (tests only):** 4 rows at the end of `tests/Rules.spec.luau`, one per non-equivalent survivor, each seen surviving
  before and failing after:
  - a second block by the same team doesn't count (block, block, then 3 touches) — kills the same-team count `+ 1` on a block;
  - the second blocker may play the ball next — kills the same-team `lastWasBlock = isBlock` → `false`;
  - reason Out / Antenna beats `landedIn = true` — kills `pointWinner` dropping `reason ~= "Out"`;
  - a one-set match (SetsToWin 1): set 1 is the deciding set, but the coin toss still serves first — kills `firstServer` dropping
    `and m.set > 1`.
  The 5th survivor is **equivalent** (comment in the spec): the Serve branch's `lastWasBlock = false` → `true` can't be seen,
  because while serveLive is set every serving-team touch faults ServeTouch first, and the receiving team's first touch rewrites it.
- **Hash:** tests only; 177f502c.
- **Checks:** `lune run tools/check_all` → **PASS: all 6 checks** (150 s; cache + affected 22 of 268 specs; test_all 2780); fingerprint
  d1c18d3d9f42. The first run failed at stylua (one call wrap in the new rows); fixed with `stylua`, re-run green. CI: `gh` isn't
  installed here. After the rebase onto 6d760f37 (B's R-192 + T-171.3 code): **PASS: all 6 checks** (180 s; affected 22 of 268;
  test_all 2778); fingerprint a81ca75226af.
- **Owed:** none. Studio: none needed.
- **Next (C):** STANDBY until B's R-192 lands, then the A-176 on-policy round.

### T-158 step 2b + step 3 — DONE: on-policy refit passes its calibration check, the phase standard doesn't pay → `Bot.AttackCal` KILLED (kept); T-158 closes (Coder C)
- **Baseline:** claim fd5af58d (progress note 995d1a10), on origin/main 995d1a10; default hash **177f502c**. A-176 / A-178: one on-policy
  round on 177f502c, then the stop rule. Predicted: the step 2 fit loses at flag 1 (one-option offence); the refit's calibration is a coin flip.
- **On-policy sweep** (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --params {"Bot.AttackCal":1} --against a156base`,
  step 2 fit, `.cache/sweeps/t158onpol`): side-out −2.9 [−4.2, −1.7], first-ball −4.6 [−6.2, −3.1], dig +3.0 [1.8, 4.1], kill −4.2
  [−5.2, −3.1] (attacks +7.6 %, N4 warn: longer rallies). The step 2 fit costs; confirms A-176 (no phase standard on it).
- **Refit** (`attack_calib --fit .cache/sweeps/t158onpol .cache/sweeps/t158ape`, 89 iterations): `KillBase` opposite 0.405 / middle 0.601 /
  pipe 0.179; `KillBaseBad` outside 0.406 / opposite 0.339 / pipe 0.415; `BlockKeep` 1 / 1 / 1 / **0.84**; `ApeKill` 0.514 (apes are
  off by default, so their cells are the step 2 ape arm). **Outside (good pass) has no cell at flag 1** (n ≤ 2: the step 2 fit never picks
  it), so it keeps the step 2 number 0.373 (deviation, said in the Config comment). Residuals (pt): opposite good b1/b2/b3 −1.5 / −4.5 /
  +1.0; middle good b1/b2/b3 +6.0 (n 56) / +2.4 / −0.7; pipe good b2/b3 −3.6 / +2.2; outside bad b2/b3 **+8.6** / −4.0; opposite bad
  b2/b3 −4.0 / **+5.4**; pipe bad b2/b3 +2.5 / −2.4; ape b0/b1/b2 −11.5 / −0.4 / +1.9. **2 flagged (n ≥ 200), both bad-pass** (the
  bad-pass blocker term noted in step 2 again; not added, per A-176).
  - Note (A-178 / A-180): the good-pass BlockKeep is still flat (b1 = b2 = 1, only b3 0.84) because the earliest-contact swap gives 72–91 % of
    middle sets to a hitter the blockers weren't charged for. Item 2 (`SetPredictsHitter`) is KILLED (A-180), so the revisit is a refit binned by `BotBrain.predictAttacker`.
- **Calibration check with the refit:** `attack_calib --cal 200`: thirds 27.0 % (n 178) → 45.5 % (n 264) → 63.6 % (n **22**) **PASS**;
  the top third was under n 30 (ties kept together), so also `--cal 400`: **29.4 % (n 320) → 45.8 % (n 517) → 57.8 % (n 45) PASS**.
  Thirds hold → step 3.
- **Step 3 phase standard** (refit at flag 1 vs a156base = 177f502c, 60 × set × 4, `--early-stop default`, `.cache/sweeps/t158s3`, ran
  the distance): **side-out +0.3 [−0.8, 1.4]** (no verdict), **kill −0.1 [−1.0, 0.9]** (SAME within ±2 at look 5), **dig +2.2 [1.2, 3.2]**
  (DIFFERS at look 4: defences dig more of our attacks), first-ball side-out +1.4 [0.1, 2.6] (not declared, information only).
  Denominators within 1 %. **A-150's rule (kill or side-out CI above 0) is not met → no flip**; the ape arms after a flip don't run.
- **Set mix** (share of binned set attacks; good-pass share in brackets):

  | arm | outside | opposite | middle | pipe |
  |---|---|---|---|---|
  | 177f502c flag 0 (a156base) | 26.3 % (11.6) | 8.0 % (3.7) | 52.8 % (84.6) | 12.8 % (0.1) |
  | flag 1, step 2 fit (t158onpol) | 6.9 % (0.0) | 38.4 % (45.6) | 29.4 % (48.8) | 25.3 % (5.6) |
  | flag 1, refit (t158s3) | 10.5 % (4.2) | 4.4 % (2.6) | **56.9 % (93.1)** | 28.3 % (bad pass 72.5) |

  The refit puts 93 % of good passes on the middle and 72.5 % of bad passes on the pipe: still a one-option offence per pass type.
- **Decision (A-176's stop rule, A-179):** `Bot.AttackCal` retagged **KILLED (kept)** (`decide:T-158 rule:A-150 state:KILLED`), refit
  numbers stay in Config (they are the ones that passed the check), revisit pointer: a refit binned by the predicted attacker (A-180). **T-158 closes with this
  table.** Finding for the close-out: a fixed per-option kill share calibrates (value thirds rise) yet doesn't win, because picking the
  best option every time makes the set predictable; a set-mix / predictability term is a design item (parked in handbook 07, per A-176).
  Bad-pass residuals: outside b2 +8.6, opposite b3 +5.4 (and step 2's three) — a bad-pass blocker term, not added.
- **Changed:** `src/shared/Config.luau` (AttackCal tag + comment; KillBase / KillBaseBad / BlockKeep refit numbers, fit comment),
  `tests/FlagLedger.spec.luau` (row: AttackCal KILLED, decide T-158; **mutation** tag back to BUILT → the real-Config row FAILS, seen,
  restored), `tools/default_hash.txt` (re-recorded). AttackValue 9 / 9, AttackCalib 7 / 7 unchanged. `tools/flags`: 34 tagged,
  **undecided 3 (cap 4)** (was 5 under A-179's allowance; B's A-180 retag of `Bot.SetPredictsHitter` (623258ae) landed alongside; both FlagLedger rows kept).
- **Hash:** flag 0 untouched by the numbers: `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same a156base` → **IDENTICAL**
  (exit 0); `default_hash --record` → **177f502c** (inputs c21d72192827 on 995d1a10; re-recorded after B's T-171.4 / .5 + A-178 item 2 code came in: 177f502c, inputs 4c75995c7c27, HEAD 584c023d).
- **Checks:** on 995d1a10: `[check_all] PASS: all 6 checks (533 s; cache + affected full); fingerprint 958505bee217`. B's code (8a4e2ae6,
  cb55ccb5, 584c023d) landed meanwhile; merged (no rebase, C-clone route), Config / STATUS-C applied cleanly, default_hash.txt re-recorded:
  `[check_all] PASS: all 6 checks (538 s; step 4 local; cache + affected full); fingerprint 29fdd0e6c0d0`; test_all = the plain count;
  `default hash: 177f502c -> 177f502c`. Then B's 623258ae (A-180 retag, Config + FlagLedger.spec) landed: merged, both FlagLedger rows kept,
  re-recorded 177f502c (inputs 99475275e90f, HEAD 623258ae): `[check_all] PASS: all 6 checks (602 s; cache + affected full); fingerprint
  b5f3593f369a`, `default hash: 177f502c -> 177f502c`. CI: `gh` isn't installed here.
- **Owed:** none (flag 0, no Studio; T-158's Playtest is "after a flip" only).
- **Next (C):** **R-193** (reset mid-dive leaves the lunge driving the dead root).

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
