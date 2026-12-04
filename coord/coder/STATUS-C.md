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
> Entries from 2026-11-30 to A-159 (2026-12-03): `coord/coder/archive/STATUS-C-to-2026-12-03.md` (grep it by ID).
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

### T-159 items 2–4 — DONE except the Lune bump: selene 0.33.0 in, Lune held at 0.11.1 (Luau 0.743+ frees unused locals, which blinds the T-138 compile gate) → Q-118; UnreliableMaxBytes comment; live_fetch budget note (Coder C)
- **Baseline:** origin/main 93f4fa9d (my claim on e0d550ed); default hash 177f502c; predicted: no gameplay change.
- **Item 2 (toolchain):** both releases exist (GitHub: selene `0.33.0`, published 2026-11-30, adds `while local` / `while const` parsing + a
  type-indexer parse fix; Lune `v0.11.2`, 2026-11-30, Luau → 0.748). **selene 0.32.0 → 0.33.0 in `rokit.toml`.** New rule hits: none
  (`selene src` 0 errors / 0 warnings; `selene src tests tools` shows 6 errors / 10 warnings, identical on 0.32.0, i.e. old and outside
  check_all's `src` scope). **Lune NOT bumped:** with 0.11.2, `check_all --full` FAILED: 5 `CompileGate.spec` rows (a 205-local module compiles).
  Cause: Luau 0.743 "locals no longer count toward the 200-local limit after their last use". The gate's probe locals are never used, so the
  gate can't fail on the new compiler (probe: 1000 locals compile on 0.11.2, 0.11.1 stops at 200 for every kind). I won't weaken the gate,
  so Lune stays 0.11.1 (still stricter than Studio, the gate stays valid) → **Q-118** with the gate fix + bump as one small lane-C unit.
- **Item 3:** `Config.Net.UnreliableMaxBytes` stays 900; comment now says it is our cap, 100 under Roblox's 1,000-byte limit (since Mar
  2025), and that an oversized message is silently dropped.
- **Item 4:** `tools/live_fetch` header: since Jul 2026 Open Cloud DataStore calls share the live game's DataStore budget, so its `list`
  / `get` calls count against it; keep runs few and the window small.
- **Hash:** comment + selene version only, no code path changed → default hash 177f502c unchanged (no sweep: the Lune runtime that could
  move floats was not changed).
- **Checks:** with the Lune bump: `check_all --full` FAIL at test_all (CompileGate.spec 5 rows, above). Final tree (Lune 0.11.1,
  selene 0.33.0): `lune run tools/check_all --full` **PASS: all 6 checks** (627 s; full suite; 2648 passed = the plain count, 249 specs); after the rebase onto c1fc08d9 (A's T-161, B's A-161 came in): `lune run tools/check_all` **PASS: all 6 checks** (470 s; 2661 passed = the plain count, 251 specs). Q id: B took Q-117 meanwhile, so mine is **Q-118**. **Studio:** none needed.
- **Next (C):** T-160 process tooling (then T-165 part 1); Q-118's gate fix + Lune bump if the Architect agrees.


### A-163 (Q-118) — DONE: compile gate keeps its probe locals live; Lune 0.11.1 → 0.11.2 (Coder C)
- **Baseline:** origin/main 2298411d; default hash 177f502c; predicted: no gameplay change (tests / tools / rokit only).
- **(1) `tests/CompileGate.withHeadroom`:** the N probe locals still go first (after `--!` lines); now each is read once, as
  `__headroomKeep = __headroomN` (a global store reads the register in place, no temporary; one call with N args would add N + 1 temps
  at the end and fail modules spuriously), right before the last column-0 `return`, or at the end of a file without one. Header comment
  says: stricter than Studio by the locals a module never reads again (Studio 0.748 frees those), and not covering the final `return`
  expression itself (the probes are dead there). Deviation from Q-118's wording: a global store instead of a `__headroomKeep(...)` helper
  call (the helper would itself take a register and the call N temps).
- **(2) spec `module(n, inner, unused?)`:** every local is read at its block's end (`M.vI = vI` / `M.wI = wI`), so they stay live.
- **(3) guard row** `A-163: unused locals past 200 compile ...; the same ones kept live don't`: `module(205, nil, true)` compiles,
  `module(205)` fails with "exceeded limit 200"; `module(195, nil, true)` passes the gate, `module(195)` fails as `headroom`; maxHeadroom
  of 195 live = 5. withHeadroom row extended (keep lines before `return`, nested `return` skipped, no-return file, multi-line return).
- **Mutations:** drop withHeadroom's keep stores → 6 of 8 rows fail and `tools/compile_gate` reports max headroom 200 for every file
  (blind); drop `module()`'s reads → the 205-local rows fail (`T-138: over the limit`, the guard row). Both restored.
- **(4) Lune 0.11.2** in `rokit.toml`. `tools/compile_gate` PASS on 161 files; max headroom BotService 32 / BallPhysicsController 72 /
  ActionController 96 (the fixed gate on 0.11.1: 28 / 71 / 93: the new compiler frees locals after their last use in real modules too).
  On 0.11.1 the guard row's first half fails (old compiler), so the guard is tied to the bump, as intended.
- **Hash:** no src change; the Lune runtime changed, so `lune run tools/sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same
  .cache/sweeps/a156base` (177f502c, made on 0.11.1) on 0.11.2 → **SAME CHECK: IDENTICAL** (32 sets bit-identical; configHash note
  82ab9493 vs 8d6e760b = T-159's Config comment, play unchanged). Default hash **177f502c unchanged**.
- **Checks (Lune 0.11.2):** `lune run tools/check_all --full` **PASS: all 6 checks** (498 s; full suite, 2662 passed = the plain count,
  251 specs; compile_gate PASS 161 files). After the rebase onto bed72577 (A T-162, B A-162 came in, no overlap): `lune run tools/check_all`
  **PASS: all 6 checks** (561 s, rokit change -> full suite, 2671 passed = the plain count). **Studio:** none needed.
- **Next (C):** T-160 process tooling, then T-165 part 1.


### T-160 slice 1 (items 3 + 4) — DONE: M1 claim hook + A3 determinism lint (Coder C)
- **Baseline:** origin/main ffa4bcad; default hash 177f502c; predicted: no gameplay change (tests / tools only). Split: this
  slice = items 3 + 4; items 1 (stale-hash gate), 2 (flag ledger), 5 (flag audit + Q), 6 (N3 / N4) are the next C slice(s).
- **Item 4, A3 determinism lint** (`tests/DeterminismLint.luau` pure, `tests/DeterminismAllow.luau` the allow-file,
  `tests/DeterminismLint.spec.luau`): scope = every non-spec .luau under `src/shared/` + `tools/match_record`'s static require
  closure (TestImpact.closure, the same files SimCache keys on: MatchSim, MatchRecord, MatchMetrics, BotParams, Loader,
  match_record). Everywhere in scope: `os.clock` / `tick(` / `os.time` / `os.date` / `DateTime` / `math.random` / unseeded
  `Random.new()` / `game:<Method>` (references count; `Stamina.tick(`, `game: number` fields, comments and strings don't). Sim
  path only: `pairs(`, `in next,`, and keyed generalized loops (`for k, v in t do` whose first name isn't `_` / `i` / `j` and
  whose iterator isn't ipairs / gmatch; a heuristic, said in the header). `next(t) == nil` isn't iteration.
  - **Existing hits (21 entries, each with a reason):** engine / clock: GameClock (game: 2, os.clock 1), Net (game: 2),
    PerfProbe / MatchSim / match_record os.clock 2 each (perf timing, play never reads it). Keyed loops **audited order-free**
    (read at T-160): JumpSetTally 2, MatchLog 2, PerfMinute 1, PerfProbe 2, StillpointMath 3, TeamIntent 2, Tune 6, BotParams 3,
    MatchMetrics 3, MatchRecord 5, match_record 2. **Grandfathered, not read loop by loop:** BotBrain 13, BotDriver 13,
    BotTeam 5 (lane B's files), MatchSim 4. Note for **Coder B**: an audit of those 31 (sort / array walk, or a reason) is
    standby work; Luau's order is fixed for the same inserts on one build, so today's hash is unaffected.
  - No `pairs(` / `math.random` / `DateTime` hit anywhere in scope today.
  - Rows: 34-case rule table (catches + skips), scope row, check row (over cap / stale / malformed), real-tree row (0 over,
    0 stale, 0 malformed; scope ≥ 30 sim + ≥ 30 shared-only; every scoped path under the spec's `SCAN_DIRS` literals so the
    test cache re-runs it on any change there). **Mutations (seen, restored):** tick rule without its frontier → the
    `Stamina.tick(` case fails and the real-tree row lists FreezePredict / MapPace / Stamina / MatchSim; INDEX_NAMES without `i`
    → the `for i, v in list` case fails.
- **Item 3, M1 claim check, warning only** (`tests/ClaimCheck.luau` pure, `tools/hook_claim.luau` IO, `tools/setup.luau`
  installer, `tests/ClaimCheck.spec.luau`): `lune run tools/setup --lane A|B|C` writes a `commit-msg` hook (where
  `git rev-parse --git-path hooks` says; leaves a hook it didn't write alone; `--uninstall`) and sets `git config pnet.lane`.
  The hook runs `lune run tools/hook_claim "$1" || true; exit 0`. A subject starting with `T-` / `R-` / `A-###` whose staged
  paths touch src/ or tests/ needs a line in `coord/coder/CLAIMS-<lane>.md` (working tree) whose first token has the same base
  ID (`T-168.1` matches `T-168`); else one stderr line. Lane = `pnet.lane`, else the folder (project-net / -b / -c); unknown →
  a hint. A-### is checked too (the Architect queues answers as units), said in the header. Rows: subject IDs (12), claim
  lines, lane, decide (claimed / unclaimed / no code path / not a unit / unknown lane / unreadable), the real CLAIMS files
  parse. **Mutation (seen, restored):** claimIds finds nothing → 3 rows fail. **Live:** installed in this clone (`--lane C`);
  the hook on a staged tests/ file printed the warning for `T-161: test` and nothing for `T-160 slice 1: test`, exit 0 both;
  `--lane Q` → exit 2. Coders A / B: run `lune run tools/setup --lane A` / `--lane B` once (optional).
- **Hash:** no src change → default **177f502c unchanged** (no sim run needed: tests / tools only, no file in the sim closure
  changed).
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (199 s; cache + affected 21 of 254 specs; 2680 = the plain count; compile_gate PASS 162 files). First run failed one row: tests/Timing.spec's spec-text lint saw `os.clock(` in my fixture strings → split the literals (`"os.clock" .. CALL`), not an allow entry.
- **Studio:** none needed.
- **Next (C):** T-160 slice 2 (items 1, 2, 5, 6), then T-165 part 1.

### T-160 slice 2 (items 1 + 2) — DONE: stale-hash gate + flag ledger (Coder C)
- **Baseline:** origin/main e6fbedf8 (claim), rebased on 968a0e41 (A's T-168.1); default hash 177f502c; predicted: no gameplay
  change (tools / tests + Config comment lines). Split: items 5 (flag audit + Q) and 6 (N3 / N4 sim report extras) = slice 3.
- **Item 1, O2 stale-hash gate** (`tests/DefaultHash.luau` pure, `tools/DefaultHashIO.luau`, `tools/default_hash.luau`, record
  `tools/default_hash.txt`, `tests/DefaultHash.spec.luau`): no sim in check_all. The record holds the default hash, the sha, and the
  SimCache input key + per-file manifest of the 60 x set default sweep (`--matches 60 --seed0 8500 --length set`) that measured it.
  check_all runs `lune run tools/default_hash --check` (a subprocess: Config needs tests/Loader's Roblox types) and prints
  `[check_all] default hash: <recorded> -> <now>`: same key = `H -> H (sim inputs unchanged)`; else a registered finished sweep with
  this tree's key (`--phases 4`, the phase-standard baseline, or `--phases 1`) gives `<now>` = its p0 report hash: same = a note to
  refresh the record, different = `WARN ... !!! THE DEFAULT HASH MOVED !!!` + "re-run declared comparisons, state both (O2)"; no
  such sweep = `WARN ... H -> ? !!! sim inputs changed ... unmeasured: <files>` + how to measure. No record / no key = a note. All
  WARN lines are repeated next to the PASS line; never a failure. `lune run tools/default_hash [--record]` runs the default sweep as
  `--phases 1 --metrics-only` (a cache hit = one seed re-run, ~20 s; else ~15 min) and with `--record` writes the record.
  - **Whoever moves the default hash** (or edits a sim-closure file): `lune run tools/default_hash --record` and commit
    `tools/default_hash.txt` with the change. Until then every check_all says the tree is unmeasured.
  - Live: after the rebase onto A's T-168.1 (Config + TuneList), the gate printed
    `WARN default hash: 177f502c -> ? ... unmeasured: src/shared/Config.luau, src/shared/TuneList.luau`; a throwaway Config line
    gave the same WARN (exit 3), restored = `177f502c -> 177f502c`.
  - Rows (5): the default sweep's options; record round-trip (+ CRLF) and 5 malformed records; filesOf / changedFiles (changed /
    new / gone / tree); the verdict table (same / refresh / moved / unknown / > MAX_FILES / no record / no key); the committed record
    decodes. **Mutation (seen, restored):** compare `now.keys[4]` instead of `keys[rec.phases]` → the "same" row reads unknown.
- **Item 2, A2 flag ledger** (`tests/FlagLedger.luau` pure, `tools/flags.luau`, `tests/FlagLedger.spec.luau`; Config tags):
  - Tag on the line above each 0 / 1 switch: `-- FLAG <lane> made:<id> decide:<id> rule:<id|none> state:<STATE>`. **`state:` is my
    addition** to handbook 07's tag (BUILT / MEASURED / FLIPPED / KILLED / RELEASE): without it the report can't tell BUILT from
    KILLED. Architect: please add it to 07 if you agree (docs are yours).
  - **32 switches tagged** (comment lines only): states from 07's Dec 3 ledger where listed; older ones from their Config comments.
    Undecided 5 > cap 4: `Anim.ArmReach` (BUILT, T-161.D), `Bot.TakeoffJumpRead` (BUILT, A-161), `Bot.Ape` (MEASURED, T-158),
    `Bot.QuickCommit` (MEASURED, A-160), `Bot.SetByTempo` (MEASURED, A-126) → check_all WARNs on every run until one is decided.
    KILLED not deleted 10 (incl. the 07 audit six; ServeIntent / ReadShadowKeep / RunFullSpike carry `decide:T-160.5` = my slice 3
    audit, their deciding unit isn't on file); FLIPPED not deleted 15; RELEASE 2 (`Bot.HumanLimits`, `Anim.Run.Stepped`).
  - **Note for Coder A:** T-168.1's `Anim.Run.Stepped` (default 1, 0 = the smooth comparison) arrived untagged and the ledger flagged
    it at once; I tagged it `A made:T-168 decide:T-168 rule:none state:RELEASE` (the human's stepped look). Retag if it is an
    experiment. New switches: add the tag in the same commit; `lune run tools/flags` lists any untagged one.
  - check_all: one line `[check_all] flags: 32 tagged (BUILT 2, MEASURED 3, FLIPPED 15, KILLED 10, RELEASE 2)` + a WARN above 4
    undecided, on a malformed tag, an untagged switch (heuristic: `TUNE switch`, `(0 / 1)`, `(board 1 only)`, `TUNE…: 1 = `,
    `(discrete): 1 = `), or a state / default lie (BUILT / MEASURED at 1, FLIPPED at 0; KILLED at 1 allowed for board-1-only keys).
  - Rows (7): tag parse + 10 malformed; path / value / line from the nesting (one-line tables, closed tables); the switch heuristic
    (10 cases incl. VirtualLatency / Shape non-switches); tag-not-over-a-switch errors (5); the cap at 4 vs 5 + lies; report order;
    the real Config (0 errors, 0 untagged, 0 lies). **Mutations (seen, restored):** no `}` pop → 3 rows fail (paths
    Bot.HumanLimitValues.Ape…); `>=` cap → the 4-flag row warns.
- **Hash:** Config gained comment lines only. Measured anyway (the gate needs it): 60 x set default on the tagged tree
  **177f502c** (Windows; 0 invariant failures, 0 rejected touches) before and after the rebase onto 968a0e41 → **unchanged**,
  recorded (key 5418ac60000d).
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (814 s; cache + affected full: check_all itself changed;
  2558 passed + 144 cached = the plain count 2702). Its gate lines on this tree: `default hash: 177f502c -> 177f502c (sim inputs
  unchanged since 968a0e41)`, `flags: 32 tagged (BUILT 2, MEASURED 3, FLIPPED 15, KILLED 10, RELEASE 2)`, and the WARN
  `5 undecided experiment flags > 4` (repeated next to PASS, as designed).
- **Studio:** none needed. **CI:** `gh` isn't installed in this clone, so I can't watch CI from here; Architect please check.
- **Next (C):** T-160 slice 3 (item 5 flag audit + Q with delete proposals; item 6 N3 / N4: phase-standard denominators + 5 % shift
  warning, `--confirm` preset), then T-165 part 1.

### T-160 slice 3 (items 5 + 6) — DONE: flag audit (Q-122) + N3 / N4 sim report extras (Coder C)
- **Baseline:** claim 33bab31d (code base 72ab1fc3), rebased onto 5a08369b (B's R-188 tag fix da60c72, A's T-168.2); default hash
  177f502c; predicted: no gameplay change (tests / tools / coord + one Config comment line). Q id: A took Q-121 in efa6b55, so mine is **Q-122**.
- **Item 6, N4 denominators** (`tests/PhaseSweep.luau`): `PhaseSweep.DENOMINATORS` (rallies = side-out's n, first-ball receptions,
  attacks = dig / kill's n, passes), `denominatorTotals`, `denominatorShifts(this, base)` over the (seed, phase) units both arms have
  (the units the paired difference uses), `DENOM_SHIFT_WARN` 0.05 (handbook 05 N4's "~5 %"). Every phase report now prints
  `denominators (all phases): rallies R, first-ball receptions F, attacks A, passes P`; with `--against`, a block after the paired lines:
  `  attacks: 20 -> 22  (+10.0 %)  !!` per denominator and `WARN denominators moved: attacks +10.0 %: investigate before accepting a ratio
  difference (N4)` when any moves > 5 % (base 0 and this > 0 warns too; 0 / 0 doesn't). Report lines only: no hash, no cache key change.
- **Item 6, N3 `--confirm`** (`tests/SimSweep.luau` parseArgs, `tools/sim_sweep.luau` usage): `--confirm` = `--seed0 10001`
  (`SimSweep.CONFIRM_SEED0`), and `--phases 4 --matches 60` unless given (a phase standard). Refused with `--seed0` (any order) and with
  `--same`; local only (it sets `--phases`). Run both arms with it before a flip.
- **Rows** (tests/PhaseSweep.spec, 2 new): N4 totals / shifts (paired only, exactly +5 % doesn't warn, +10 / −10 % warn, base 0, an
  unpaired unit skipped both ways) + the report lines; N3 parseArgs (defaults, explicit values, with `--against` / `--early-stop`, 5
  refusals). **Mutations (seen, restored):** `>=` for `>` in the warn → the N4 row fails; the paired-units filter dropped → the N4 row
  fails; `o.seed0 = CONFIRM_SEED0` removed → the N3 row fails. PhaseSweep.spec 16 / 16, SimSweep.spec 29 / 29.
- **Item 5, flag audit → Q-122** (coord/coder/QUESTIONS.md): last decision + state + flag-1 code size for the 7 flags, with file:line
  cites checked in ANSWERS. Proposed deletes (lane B files): `RunFullSpike` (1 clause, first), `IntentKeep` (~150 lines; A-113 said delete
  either way), `ReadShadowKeep`, `ReadMatch`, `SealLine`. One is **not** dead, and one was decided meanwhile: `ServeIntent` is tagged KILLED, but A-084 parked it for one
  60 × set run that never ran → proposed: one phase standard on 177f502c by C, then flip or delete (after the ledger is under the
  cap). `SetByTempo`: A-166 (Dec 4, answered while this ran) decided it KILLED (kept) with a revisit after A-164 step 4 → no proposal.
- **A-166 retag** (Config comment line only): `Bot.SetByTempo` `-- FLAG B made:T-096 decide:A-166 rule:A-130 state:KILLED`. The other
  `decide:T-160.5` tags (ServeIntent, ReadShadowKeep, RunFullSpike) point at Q-122 until it is answered.
- **Hash:** Config comment line only, but the sim closure moved (B's BlockWipeAware BotBrain + this comment), so I re-measured:
  `lune run tools/default_hash --record` on the merged tree = **177f502c unchanged** (Windows; 60 x set; key 2780a347fa06), record
  committed (`tools/default_hash.txt`, sha 5a08369b = the parent). Its report already prints the new line: `denominators (all phases):
  rallies 2849, first-ball receptions 2849, attacks 6274, passes 2849`.
- **Re-pinned:** tests/FlagLedger.spec "the real Config" row: `Bot.SetByTempo` state MEASURED → KILLED (cause: A-166). It failed on the
  first check_all after the retag, as it should.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (298 s; cache + affected full: check_all-reached files changed; 212 passed + 2503 cached = the plain count 2715). Gate lines: `default hash: 177f502c -> 177f502c (sim inputs unchanged since 5a08369b)`, `flags: 34 tagged (BUILT 4, MEASURED 2, FLIPPED 15, KILLED 11, RELEASE 2)`. Earlier runs this iteration: one stylua fail (formatted), one FlagLedger re-pin (above).
- **Ledger note:** check_all now WARNs `6 undecided > 4`: A-166 brought it to 4, then `Anim.RunCycle` (A, T-168.2) and
  `Bot.BlockWipeAware` (B, A-164.3) landed as BUILT. Architect: the A2 cap is over again; not a C change.
- **Studio:** none needed. **CI:** `gh` isn't installed in this clone; Architect please check the sha.
- **Next (C):** T-165 part 1 (or ServeIntent (b) if Q-122 is answered that way). T-160 is complete with this slice.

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

### T-171.0 — DONE (Coder C)
- **Baseline:** base fd1868dc (claim) on a4505e59; default hash 177f502c; predicted: hash IDENTICAL (comments only).
- **Changed (A-169):** Config FLAG tags `Bot.Ape` → `made:T-147 decide:A-169 rule:T-158 state:KILLED` and `Bot.QuickCommit` →
  `made:A-151 decide:A-169 rule:A-160 state:KILLED`. Values stay 0; no code touched.
- **Rows:** `tests/FlagLedger.spec` real-Config row pins Ape / QuickCommit = KILLED and Ape decide = A-169. Seen failing first
  (`expected KILLED, got MEASURED`), green after the retag. The spec didn't pin the counts, so nothing to re-pin.
- **Ledger:** `BUILT 6, MEASURED 0, FLIPPED 15, KILLED 13, RELEASE 2` → undecided **6**, not A-169's expected 5: `Anim.RunSmear`
  (T-168.3, d065e8e) landed after A-169 was written. The WARN `6 > 4` stays until A-164 step 4 / T-168.S1 / T-161.D decide.
- **Hash:** `lune run tools/default_hash --record` = **177f502c unchanged** (Windows; 60 x set; inputs 018bfed4a1ec). This also
  clears the `177f502c -> ?` WARN from A's Anim Config / TuneList additions (my T-165 part 1 note). `--check`: `177f502c -> 177f502c`.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (1320 s; cache + affected full; test_all 2584 + 152 cached = 2736).
- **Owed:** none (no Studio surface). **CI:** `gh` isn't installed here; Architect please check the sha.
- **Next (C):** T-171.1+ are lane B's (deletes); C takes ServeIntent (b) (A-168) once A-164 step 4 is accepted, or the standby list.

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

### R-190 — FIXED (Coder C)
- **Pick:** R-190 minor (the 7:07 PM review assigns it to C right after T-171.1). Claim 3c76d8c8. No Studio.
- **Baseline:** claim 3c76d8c8 on 8fe88293; default hash 177f502c. Expected: sim hash IDENTICAL (bots and the sim move by `lungeOffset`; only
  the client's lunge drive changes), the player's lunge = `Dive.Distance` at any frame rate.
- **Changed:**
  1. `DiveMath.lungeStepSpeed(elapsed, dt)` = `(lungeOffset(min(elapsed + dt, Duration)) − lungeOffset(elapsed)) / dt` for
     `0 <= elapsed < Duration` and `dt > 0`, else 0. Commented as the client's per-frame drive, not the derivative. `lungeSpeed` is kept
     (HistoryStamp's peak bound `lungeSpeed(0)` = 120 is ≥ every step speed; there's a row for that).
  2. `CharacterController.stepDive` drives at `lungeStepSpeed(elapsed, dt)` (the clamped Heartbeat dt, as before). `tryDive` uses
     `lungeStepSpeed(0, lastFrameDt)`, with a new module local `lastFrameDt`. `update` sets it every Heartbeat (the same clamp to [1/240, 1/20]
     the wall cut uses), so the first frame isn't fixed at 1/60. At a 1/60 first frame and a 30 fps client, the overshoot would be ~0.1 stud.
     The wall cut gets the same dt. The header comment is restated.
  3. `NetWall.spec` source-scan row greps `lungeVelocity(root, DiveMath.lungeStepSpeed` (still 2 uses).
- **Rows (`Dive.spec`, 3 new):** a frame-by-frame integrator (velocity set at elapsed = k·dt, held dt, ends at elapsed >= Duration):
  `lungeStepSpeed` totals **21.000 ± 0.01 at 30 / 60 / 144 fps**, and **14.000 ± 0.01** at Distance 14 (`Tune.withOverrides`). Edge row:
  the remainder frame covers only `21 − lungeOffset(e)`, dt 0 / dt < 0 / before / at / after the lunge → 0, step speed ≤ `lungeSpeed(0)` at
  30–240 fps, and it sits between the start- and end-of-frame speeds. **Mutation row:** the same integrator driven by `lungeSpeed(e)` gives
  **23.05 / 22.0 / 21.41** (R-190's hand model 23.0 / 22.0 / 21.4) and is asserted to miss the 21 ± 0.01 bar.
  **Mutation (seen, restored):** `lungeStepSpeed` returning `lungeSpeed(elapsed)` → the 30 / 60 / 144 row fails (`got 23.0476` at 30 fps)
  and the edge row fails (remainder 0.114 vs 0.017). The NetWall row fails at 0 uses if either call site goes back to `lungeSpeed`.
- **Hash:** `lune run tools/default_hash --record` = **177f502c unchanged** (Windows; 60 x set x 4 phases; inputs 0e0c83722650, HEAD 3c76d8c8).
  The new function is unused by the sim, so the play is identical. check_all on the next run: `177f502c -> 177f502c`.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (655 s; cache + affected 125 of 262 specs; test_all 1348 + 1394 cached =
  2742). The first run failed stylua on the new rows' formatting, so I ran stylua and re-ran (the PASS above). WARNs: the stale-hash line (DiveMath
  is a sim input; cleared by the record above) and the ledger's 6 > 4 (unchanged).
  `git pull --rebase` failed on `src` (the known C-clone lock), so I re-applied the diff on origin/main 89e4af75 without a rebase (upstream: B's LaneMix tests / tool + coord). Re-ran on that tree:
  **PASS: all 6 checks** (164 s; affected 129 of 263 specs), with no stale-hash WARN.
  B's T-171.2 (b329540f: BotBrain / Config / its own hash record) landed before my push, so I re-applied the diff on b329540f again,
  re-recorded `default_hash --record` = **177f502c** (inputs b14d2d9b70f3, HEAD b329540f), and re-ran check_all: **PASS: all 6 checks** (559 s; affected 129 of 263).
- **Owed (lane A, next batched Studio session):** R-190 step 4. Use the T-129 setup (root from (−28, 3, 0) facing +X, PostSimulation samples):
  3 dives at 60 fps and 3 at the 30 fps spin cap, lunge **21.0 ± 0.15** at both (was 21.86 at 60). Then re-run the T-129 net row at gap 3,
  30 fps only (bounce ≤ 0.137). Class F: same input, same result at 30 / 60.
- **CI:** `gh` isn't installed here; Architect please check the sha.
- **Next (C):** ServeIntent (b) (A-168) once the ledger has room, else T-171.2–.5 only if B releases them, else the standby list.

### STANDBY: STATUS-C archive — DONE (Coder C)
- **Baseline:** origin/main 7ebefab1; default hash 177f502c; predicted: no code change. Lane C had nothing claimable: ServeIntent (b)
  waits for the ledger (6 undecided > 4 until B's A-171 retag), T-171.3–.5 stay lane B, B is active (T-171.2 at 20:19).
- **Changed:** handbook 04 standby "move closed items to the archive". The 33 entries from the T-097 A-103 (b) discount through A-159
  (all accepted in code or closed) moved **verbatim** to `coord/coder/archive/STATUS-C-to-2026-12-03.md`; STATUS-C.md drops from
  2333 to ~740 lines and its header points at the new archive. The Seed section stays (some of its items still have owed live rows).
  Owed Studio / 2-client rows from those entries remain in REVIEWS.md's header list.
- **Hash:** no src change; 177f502c.
- **Checks:** `lune run tools/check_all` **PASS: all 6 checks** (94 s; cache + affected 6 of 263 specs; 2738 tests). WARN: the ledger 6 > 4 (unchanged). CI: `gh` not installed here. Studio: none needed.
- **Next (C):** ServeIntent (b) (A-168) once B's A-171 retag frees the ledger; else another standby item.

### A-171 retag — DUPLICATE, dropped (Coder C)
- C claimed it at a1782a93 per the 8:41 PM order ("if B hasn't pushed it"). B's own retag (e376a834) landed while C's check_all ran. C built
  the same change: three tags `decide:A-171 state:KILLED`, FlagLedger pins, `default_hash --record` = 177f502c, check_all PASS (662 s,
  2738 tests, ledger BUILT 3 / KILLED 14, no WARN). C's copy is **discarded**, so main has only B's commit. No src change from C.
- Only difference, for the record: C's `TakeoffJumpRead` tag had `rule:Q-123` (consumer 2, digger cover, has no unit ID); B's is the
  accepted one.
- Claim released. **Next (C):** ServeIntent (b) (A-168), per the Architect's order in a5bd68d3.

### ServeIntent (b) — MEASURED, LOSES → delete proposed in Q-125 (Coder C)
- **Baseline:** origin/main 2b6a76b5 (claim), default hash 177f502c. Ledger undecided 3 < cap 4 after A-171, so A-168 (b) could start.
- **Run:** `sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --params .cache/si1.json ({"Bot.ServeIntent":1}, parts 7 = full
  intent) --against .cache/sweeps/a156base (177f502c, 60 × set × 4; T-171.1 / T-171.2 / R-190 / A-171 since are --same IDENTICAL or not in
  the sim) --early-stop default` → `.cache/sweeps/si1`. Local, no suite running alongside it.
- **Verdict: STOPPED at look 4 of 6 (40 sets), all three declared metrics DIFFER, all against the serving team:**

  | metric (phase MEAN, 40 seeds × 4 phases) | off (177f502c) | intent | diff, 95 % CI |
  |---|---|---|---|
  | side-out (receiving team) | 72.7 % | 76.0 % | **+3.3 [1.7, 4.8]** (look 4 RCI [0.8, 5.7]) |
  | first-ball side-out | 54.8 % | 61.4 % | **+6.7 [4.9, 8.4]** |
  | dig (of attacks) | 45.8 % | 41.5 % | −4.3 [−5.7, −2.9] (DIFFERS at look 2) |
  | kill (of attacks) | 45.0 % | 49.2 % | +4.2 [2.7, 5.8] |
  | pass quality | 0.832 | 0.834 | +0.002 |
  | serve ace / error | 0 / 0 % | 0 / 0 % | — |
  | floaters / jump serves (p0) | 1447 / 1402 | 845 / 1106 | jump share 49 → 57 % |

  - Phase hashes (intent arm): f4bfd287 / 1542a107 / 81027573 / 73ebcb09. 0 invariant fails, 0 rejected touches, no missing seeds.
  - N4 WARN: attacks −7.3 % (17141 → 15885) with rallies +1.5 %. Rallies are shorter because more receptions end in a first-ball kill
    (first-ball side-out +6.7). That is the same effect, not a second cause; side-out's denominator (rallies) moved only 1.5 %.
  - **A-076 rule:** flip only if the receiving team's side-out drops. It rose, with the CI clear of 0. Same direction as A-078 on Nov 29
    (54.9 → 62.6 %). The style mix now favours jump serves (57 %), and with intent on they are easier to pass into a kill.
- **Decision per A-168: delete.** `Bot.ServeIntent` stays 0. No code change in this unit. Most call sites are in lane B's files, so who
  deletes it and how is in **Q-125** (proposed: one B `refactor:` commit, `--same` IDENTICAL). Ledger unchanged (the flag was already tagged KILLED).
- **Hash:** no src change; 177f502c. **Checks:** coord-only commit; no check_all needed (nothing under src / tests / tools changed). Studio: none.
- **Next (C):** the ServeIntent delete if Q-125 gives it to C; else the next lane-C item or standby.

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
