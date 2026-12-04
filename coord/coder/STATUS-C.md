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

### T-097 part 2 A-103 (b) / A-113 BlockStopShare discount — DONE (Coder C)
- Behind `Bot.IntentBoard`, default 0 bit-identical. The T-097 claim stays with C (seam `dg` + the gate next).
- Rebase note: T-123's STATUS split landed under my push; this entry moved from STATUS.md to here, and the code + report are one commit.
- **Built (A-113 order, item 1):**
  - `Config.Bot.BlockStopShare = 0.42` (+ TuneList, 0..1), with the measurement in the comment (board 1 keep 0: 2719 / 6519 = 41.7 %).
  - `TeamIntent.pass`: a remaining mass per cell, not a covered flag. A block claim takes `p × share` of a cell nobody has claimed yet; a
    non-block claim takes what is left (`p`, or `p × (1 − share)` under a block). So one digger can stand behind a block. A second block
    on the same cell gets nothing, and a block behind a dig gets nothing. A bot yields only when its claim can no longer take a cell.
    Share 1 = slice 2b's claims exactly.
  - `TeamIntent.coverage`: a cell under a block alone counts `share × p`. A block plus one digger is not overlap; two of the same kind is.
  - `BotBrain.blockBoard`: the join test is the board's gain, now `share × lanes − MinBlockValue`. The audit's `leftValue` (noTry) uses
    the same discount. No other change in BotBrain.
- **Rows:**
  - TeamIntent: line + cross blocked at 0.42 → defenders take cut, then the **line's rest** (0.145 > deep 0.12), then the cross's rest.
    Gains are `p × share` / `p × (1 − share)`. Coverage = the full lanes, overlap 0. In-test mutation: share 1 → cut / deep / tip (part 1's
    row). Also: no second block on a lane, a dig ahead leaves the block nothing, a digger behind a block never yields over 1 s of ticks.
    Part 1's first row now pins share 1.
  - BlockBoard: the costs row checks block gain = `lanes × share − MinBlockValue` and dig gain = lanes with the rest under a block.
    `disjoint` = no lane in two blocks or two digs. The cap row pins share 1 (at 0.42 only one shadow in that scene is worth the jump, so
    the cap doesn't decide). New row: with the main shadow's lanes weighted ×4, its lanes draw diggers (≥ 3 lanes, both pins); at share 1
    no scene has a digger behind a block. On the real read's equal-share lanes nobody digs under a block (0.58 p < an open lane's p), which
    is the rule working.
  - **Source mutation** (a block takes the full cell): 2 TeamIntent rows + 2 BlockBoard rows go red.
- **Phase standard on board 1, keep 0** (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --workers 14`, local, on 5162d87,
  `--against .cache/a107/b0`). 0 invariant failures and 0 rejected touches in every phase.

  | arm | hashes (p0 / p1 / p2 / p3) | dig % (vs board 0, 95 % CI) | kill % | 1st-ball SO % | SO % | first-ball cross [12, 18) (kill + tool) % |
  |---|---|---|---|---|---|---|
  | board 0 (`.cache/a107/b0`) | 325026de / f047a336 / 654b1e99 / 1d4da65f (unchanged) | 39.5 | 54.5 | 47.7 | 58.5 | 2.7 |
  | board 1 keep 0, share 1 (A-107 arm, 14bb3d7) | 65c07d02 / 48c98342 / 1d846a4b / 049e10db | 29.2 (−10.2) | 62.3 | 63.2 | 70.8 | 58.8 |
  | **board 1 keep 0, share 0.42** | 0970ca60 / 059f9ce7 / 95b9d20f / dc087f9a | **39.3 (−0.2 [−0.9, 0.5])** | 53.8 (−0.7 [−1.5, 0.1]) | 52.0 (+4.3 [3.0, 5.7]) | 65.6 (+7.1 [5.9, 8.3]) | **7.0** (n 1384) |

  - **The dig gap is closed** (−10.2 → −0.2, CI across 0), and the short cross drops from 58.8 % to 7.0 %, inside A-104's +10-point line.
  - **But the block changed shape:** phase 0 plans 0 / 1 / 2+ blockers = 536 / 4453 / **10** (board 0: 3 / 4297 / 563; share 1: 14 / 2128 /
    2206). At contact 0 / 1 / 2+ up = 410 / 3194 / 4. A second blocker's discounted gain (0.42 × the lanes left) almost never beats a dig,
    so board 1 now goes up with one blocker. Block touch 17.9 %. Side-out is **+7.1** over board 0 (first-ball +4.3) with kill about the
    same, so the opponents' rallies end differently, not in more kills. I haven't traced why. The gate (A-101's dig CI above 0) isn't
    met yet either: −0.2 is a tie, not a gain.
  - tools/block_share on these logs: share **42.6 %** (2191 / 5146), so 0.42 holds at the operating point (< 0.03 move). The 1 vs 2+
    kill split has only 30 double-block attacks, too few to read.
  - Not a gate run: A-113's order is the seam `dg` slice next, then the gate on the full tree. The single-blocker shift and the side-out
    rise go into that report. If you'd rather look at them before `dg`, say so in ANSWERS.
- **Checks:** `lune run tools/check_all` on the code tree (pre-rebase 5162d87): **PASS all 5** (240 s, 274918a3afb9, 1955 passed); after the rebase onto T-123 (da156a0): **PASS all 5** (421 s, fingerprint ee8f5b730f2c, **1986 passed** = the plain
  count). Board 0 hashes unchanged (the suite's default-hash rows pass; TeamIntent only runs with `Bot.IntentBoard` 1).
- **Studio:** none (bot planner, offline; behind a default-off flag).
- **Next (this claim):** A-104 seam `dg`, then the A-101 + A-104 gate (with A-113's 2+ blocker kill-cell table).

### T-123 part 2 — DONE (Coder C)
- Affected tests before a commit; CI keeps the full suite. The T-097 part 2 claim stays with C (back to it after part 3).
  Out of scope per the 2:45 PM order: none skipped.
- **Built:**
  - `tests/TestImpact.luau` (pure) + `tests/TestImpact.spec.luau` (11 rows). The require graph of every .luau under src/ tests/ tools/
    (424 modules, 1821 edges on today's tree), from a light Luau lexer (comments, strings, long strings and interpolation holes skipped,
    so a fixture's `require` inside a string is no edge). Edges: string requires (`./`, `../`, `(require :: any)(...)`, `@lune/` =
    external); Rojo paths (`script`, `script.Parent`, `game:GetService`, service names, `local` aliases, `.Name` / `:WaitForChild` /
    `:FindFirstChild`, init folders; the mounts read from default.project.json); **path literals** (a spec that lints
    `"src/server/Services/BotService.luau"` as text, reads `"src/client"` as a folder, or builds `` `tests/engine/{mod}.luau` `` is
    reached when that file / folder changes; a literal naming a tests/ or tools/ .luau, e.g. `"tools/thing"` for `lune run`, counts
    as a require). Every require on today's tree resolves except 6 known run-time loaders, listed with their reason in
    `DYNAMIC_OK` (init.client / init.server, InputController's PlayerModule, tests/engine Boot / Runner, tests/run).
  - Selection = changed specs + specs whose closure reaches a changed file (deleted files included) + specs whose closure holds an
    unlisted dynamic require + **smoke** (CommitGuard.spec, Config.spec, MatchSim's "same seed -> same match (reproducible)" row;
    ~1.3 s). **Full run instead**, with the reason printed, when: a changed guarded file is outside src/ tests/ tools/ (tool configs,
    `*.project.json`, `.github/**`); a changed file has a require the graph can't place; a FULL_FILES file changed (tests/run,
    ShardPlan, ShardTimes, TestAll, TestImpact, CommitGuard, CheckHost, tools/test_all, check_all, GuardDeps, hook_commit_guard);
    \> 60 % of the specs reached; git can't give a merge-base. coord / docs / *.md changes add nothing on their own (only a spec that
    reads them, e.g. CoordFiles).
  - `tests/run --select <file>` (`X.spec.luau` or `X.spec.luau > test name` per line; unlisted tests aren't counted; an unknown file
    or test fails the run; the "every test slow" tier rule still looks at the whole file). `tools/test_all --select <file>`: the same 4
    processes + count, coverage rule over the selection; a process may run 0 selected tests, the run may not (`TestAll.judge`'s
    `selected`).
  - `tools/check_all`: affected by default, `--full` = today's run. Prints `[check_all] affected: <k> of <n> specs (<reason>)` or
    `[check_all] full: ...`; the pass file gets `# mode:` and `# specs:` lines (the guard reads only line 1, so either pass is
    accepted for the same fingerprint: CommitGuard row). `--host` sends the selection to the VM in a quoted heredoc
    (`CheckHost.remoteScript(..., select)`; a line that would end the heredoc or holds a newline is refused).
  - `tools/ImpactIO.luau` (git: `diff --name-only <merge-base HEAD origin/main>` + untracked; the graph of the working tree) and
    `tools/test_impact [paths...]` (prints the selection and why each spec is in it).
  - **CI:** ci.yml still runs the whole suite (fast tier + 3 slow shards, unchanged commands, now `tee`d); a failing test step adds a
    "Failing tests" block with the spec / test names to the job summary (`tools/ci_failures`, on `CheckHost.failingTests`). Row:
    ci.yml keeps `--fast` + `--slow --shard k/3` for shards 1..3 and never `--select` / a spec filter.
  - **CLAUDE.md** check block → `lune run tools/check_all` (affected by default, `--full` before a release / when asked) + "CI runs
    the full suite on every push; a red main is your blocker" (human-approved 2:40 PM). Same text in tools/coder-prompt.md step 4.
    PROTOCOL's red-CI rule is the Architect's to add.
- **Rows:** fixture A → B → C (change C → A, B, C specs; D → D's spec + smoke); Rojo paths + script.Parent + init folders + aliases;
  a changed tests/ helper selects its dependents, a deleted module its requirers; path literals (lint file, folder, interpolated
  folder, run tool; a fixture path naming nothing is no edge); dynamic requires (always run / full when changed / DYNAMIC_OK); each
  full fallback (6 configs, all 11 FULL_FILES, 3 of 4 > 60 %); the real repo (no unlisted unresolved require, every DYNAMIC_OK entry
  really is dynamic, BotBrain reaches MatchSim, Config → full, the smoke entries load through `tests/run --select --count`);
  `tests/run --select` (one test / unknown test / unknown file); CI keeps the full suite; TestAll `--select` plan + judge; CheckHost
  `--full` + heredoc; CommitGuard affected / full pass.
  - **Mutation check (in a row, real Lune processes):** a fixture spec → B → C; flipping C's sign → the selection is exactly that spec,
    it fails, the unselected spec still passes. **And on the module:** dropping the transitive step in `TestImpact.closure` turns 7
    of the 9 rows of that time red.
- **Measured** (this PC, `test_all` step 4 wall; steps 1-3 + 5 add ~7 s; the selection takes ~2 s):

  | change | selected | step 4 before (full) | step 4 after |
  |---|---|---|---|
  | (a) one tools file (`tools/sim_sweep.luau`) | 6 of 180 specs + 1 smoke test, 79 tests | 350 s | **4.5 s** |
  | (b) `src/shared/BotBrain.luau` | 61 of 180 specs, 637 tests (52 of the 55 slow ones: MatchSim etc., as expected) | 350 s | **216 s** |
  | (c) `src/shared/Config.luau` | full (164 of 180 reached > 60 %) | 350 s | 350 s (full) |
- **Checks:** `lune run tools/check_all` picked **full** itself (`.github/workflows/ci.yml is outside src/ tests/ tools/`):
  stylua ok, selene 0 errors / 0 warnings, analyze ok (only the known GetRankInGroupAsync warning), test_all **PASS 2000 passed = the
  plain count** (350 s), rojo ok; **PASS all 5 checks (357 s; full suite)**, fingerprint cb52875efbe9.
- **Studio:** none (tooling only).
- **Next (C):** T-123 part 3 (early-stop sweeps), then back to T-097 part 2 (A-104 seam `dg`, then the gate).

### T-123 part 2 amendment (content-hash result cache) — DONE (Coder C)
- The 3:45 PM amendment to part 2 (part 2 itself landed in c07277b just before it). The T-097 part 2 claim stays with C; next is part 3.
  Out of scope per the 2:45 PM order: none skipped.
- **Built:**
  - `tests/TestCache.luau` (pure + injected fs) + `tests/TestCache.spec.luau` (15 rows). A test's deps, recorded when it passes:
    GLOBAL_DEPS (tests/run, TestCache, TestImpact, default.project.json, rokit.toml) + its spec's **static closure** from TestImpact
    (requires + path literals; a literal folder = its whole tree) + every `fs.readFile / readDir / isFile / isDir / metadata` the spec
    made while loading and the test made while running, minus paths the test wrote (or below a folder it wrote). Key = sha256 of
    (version, test id, each dep's kind + path + content hash). Store: `<dir>/deps/<sha(id)>.txt` (the dep list) + `<dir>/ok/<key>`
    (passed, its time); temp + rename; a failing test is never written.
  - **Why the static closure and not a `require` hook for module deps:** Lune loads a module once per process, so a hook only sees
    Config the first time any spec requires it; the second spec's dep list would miss it. The closure is a superset, which is what
    the Ekstazi argument needs. fs / process **are** recorded dynamically: Lune's `@lune/fs` / `@lune/process` tables are read-only,
    so `tests/run --cache` wraps the global `require` (relative paths re-based onto tests/run, so every module is still one instance
    per process: checked on the whole suite) and hands every module recording stand-ins.
  - **Never cached:** a test that runs a process (exec / spawn / create: git, lune), reads outside the repo (unless it wrote it),
    sees a file change under it mid-run, a spec whose closure has an unlisted dynamic require, and rows registered
    `{ nocache = true }`: the three `Timing.budgetOk` wall-clock rows (MatchLog, ReadMatch, VisibleStateGuard), with a lint row
    that every budgetOk spec carries the mark. The smoke set always runs.
  - **Which tests run** (`TestCache.decide`): entry + same key → `CACHED`; entry + changed key → run (selected or not: this is the
    "after a rebase only specs whose inputs changed re-run" rule); no entry → run if TestImpact selected the spec (a full selection
    selects all), else `unaffected` (trusting main's CI, as part 2). The require-graph selector is now only that fallback.
  - Shared dir outside the clones: `$PNET_TESTCACHE`, else `%LOCALAPPDATA%\ProjectNET\testcache` (XDG / ~/.cache elsewhere).
  - `tests/run --cache <plan>` (plan = `TestImpact.cachePlan`: per spec its closure, selected / not, nocache reason; + the smoke set).
    Summary line gains `, <c> cached, <u> unaffected`; a pass that wasn't recorded says why (`PASS  x (not cached: runs a process
    (exec git))`). `tools/test_all --cache <plan>`; `TestAll.judge` counts passed + cached + unaffected against the plain (whole
    suite) count, and the run as a whole must still run ≥ 1 test. `tools/check_all` writes `.cache/checks/plan.txt` and uses it by
    default; `--full` = whole suite, no cache; `--host` keeps part 2's `--select` (the VM has no cache). TestCache.luau joined
    FULL_FILES. **CI is unchanged** (no plan → no cache; the full suite every push).
- **Rows:** normalize / repoPath (Windows drive case, sibling folder outside); deps (globals, static, reads, writes excluded, sorted,
  de-duplicated); dep-list round trip + id clash / version → no entry; key (bytes, id, list; deleted = absent; unknown kind → nil);
  hasher (dir = names, tree = nested bytes, stat; `seen` catches a mid-run change); decide (all 2^5 inputs); dir; plan round trip;
  recordingFs (reads, own writes, outside-repo reads → nocache, temp file it wrote → fine); recordingProcess (exec → nocache); store
  (save / entry / hit / no temp left / clash); `TestImpact.cachePlan` (closure, selected, full selects all, smoke); budgetOk lint;
  TestAll parse + judge with cached / unaffected (lost cached test → coverage + "sees 99"; 0 run → fail).
  **End to end (real runner in Lune processes over a fixture tree):** run 1 records 4 passes; run 2 = 3 CACHED + the nocache row
  runs; only `fixtures/data.txt` changed → only its reader re-runs; C's sign flipped two requires below Top → Top re-runs and FAILs,
  the rest stay cached; a failure is never cached (runs again); C reverted → Top hits its earlier pass.
  **Mutations on the module:** dropping the static closure from `deps` → the end-to-end row fails at "the mutated module fails the
  run: expected 1, got 0"; `decide` ignoring the key → the decide + end-to-end rows fail; not excluding a test's own writes → the
  deps + recordingFs rows fail.
- **Measured** (this PC, `check_all` wall, real shared cache dir):

  | tree | test_all | check_all |
  |---|---|---|
  | this change, empty cache (populating; TestImpact: full because the runner changed) | 2022 passed, 0 cached (260 s) | 266 s |
  | the same tree again | 36 passed + 1986 cached (12 s) | **16 s** |
  | + a one-line change to `tools/sim_sweep.luau` | 106 passed + 1916 cached (12 s) | **17 s** |
  The 36 that always run: the smoke set (29), TestImpact's 3 process rows, the 2 budget rows, TestCache's end-to-end row, 1 git row.
  A Config change still re-runs ~164 specs **once**; the next clone (or the rebase after it) that has the same Config bytes hits.
- **Checks:** `lune run tools/check_all` (it picked full itself: `tests/TestAll.luau decides what runs`): stylua ok, selene 0 / 0,
  analyze ok (only the known GetRankInGroupAsync warning), test_all **PASS 2022 passed + 0 cached + 0 unaffected = the plain count**
  (260 s), rojo ok; **PASS all 5 checks (266 s)**. Final run on the committed tree (after this entry): **PASS all 5 checks (17 s;
  64 passed + 1958 cached)**, fingerprint e38d63211ca8 (CoordFiles' rows re-ran: they read coord/coder, which this entry changed).
- **Note for Coder A (T-124 JIT loader):** tests/run's `--cache` mode wraps the global `require` through `getfenv` (the block after
  `--select` parsing). When the loader replaces getfenv, it must keep the hook: in `--cache` mode resolve `@lune/fs` /
  `@lune/process` to `TestCache.recordingFs(...)` / `recordingProcess(...)` and set the record around each spec load and test
  (`cache.current`). TestCache.spec's end-to-end row fails if that is lost (the fixture-only change would not re-run its reader).
- **Studio:** none (tooling only).
- **Next (C):** T-123 part 3 (CRN, smoke hash checks, input-hash baselines, --metrics-only, then the stopping rule), then T-097 part 2.

### T-123 part 3 slice 0a (CRN in sweeps) — DONE, default left OFF pending Q-071 (Coder C)
- Part 3 amendment step (0a). The claim stays with C for (0b) / (0c) / (0d) / the stopping rule. Out of scope per the 2:45 PM order: none skipped.
- **Built:**
  - `tools/match_record crn=0|1` (anything else: exit 2) → `MatchSim` `crn` (T-108's per-purpose streams). The header gets `crn = true`
    **only when on**, so a CRN-off log is byte-identical to a pre-0a one (old hashes = `--crn 0`); `MatchRecord.optionsOf` restores it, so
    `match_replay` reproduces a CRN log.
  - `tools/sim_sweep --crn 0|1` (default `SimSweep.DEFAULT_CRN`, **false**: see below). parseArgs folds `--crn` / `--arg crn=` into one
    explicit `crn=0|1` in `extra`, so every worker argv, the `--host` VM's re-parse, the `--gha` jobs and every `--phases` sub-sweep get
    this run's setting, never their own default; conflicting values are refused. A CRN-on default `--out` ends in `-crn` (no clash with the
    CRN-off folder of the same sha).
  - `--against`: `PhaseSweep.crnMismatch` refuses a pair whose logs differ in CRN (from each log's header), the report says
    `no paired difference vs <dir>: CRN differs (this sweep on, --against off)` and prints no diff. New report block
    `per-seed arm correlation`: per metric the Pearson r of the two arms' per-seed ratios (pooled over phases) and the SD of the per-seed
    difference (`PhaseSweep.armCorrelation`).
- **Rows:** SimSweep.spec: header crn only when on + replays; CRN-off log == no-option log byte for byte; the CRN log differs; **mutation:**
  the header's crn dropped → replay fails; parseArgs (default, `--crn`, `--arg crn=`, both agreeing, a re-parse of its own `extra` keeps
  crn 0 whatever the default, 4 refusals), `crnTag`, the worker argv. Old argv pins now end in the explicit `crn=`. PhaseSweep.spec:
  armCorrelation hand rows (r +1 / −1, SD 0.1 / 0.3, pooled over phases, constant arm → no r, < 2 seeds → nil); crnMismatch (same / on vs
  off / mixed) and the report's refusal + r lines.
- **Confirmation (60 seeds 8500–8559 × 4 phases, set, 14 workers, board 0 vs board 1 = `{"Bot.IntentBoard": 1}`, keep 0; on 7cb4a58 + this
  diff; `.cache/t123p3`):**

  | | side-out diff [95 % CI] | side-out r | SD of per-seed diff (SO / 1st-ball / dig / kill) | hashes p0 / p1 / p2 / p3 |
  |---|---|---|---|---|
  | CRN off, board 0 | – | – | – | **28586d40** / fed85348 / c581518a / 726f79cd (= the default hash) |
  | CRN off, board 1 | +7.1 [5.9, 8.4] | −0.06 | 4.8 / 5.3 / 2.9 / 3.0 pts | 1b750f12 / 78a76cf2 / b7c0244e / 5ca1510c |
  | CRN on, board 0 | – | – | – | b6959160 / 2732b138 / aaf2c9f5 / 3cb57ba3 |
  | CRN on, board 1 | +6.5 [5.3, 7.7] | +0.31 | 4.6 / 4.5 / 3.1 / 2.9 pts | 7ce3dd26 / 9f4a72ca / 2ae9dbf1 / 84730c8c |

  r rises as the audit said (first-ball −0.04 → +0.34, pass quality +0.38 → +0.75), but the paired SD barely moves: side-out 4.8 → 4.6
  (seeds for the same CI ∝ SD²: **~8 % fewer, not ~40 %**). First-ball gains more (5.3 → 4.5, ~28 %); dig / kill none. The audit's numbers
  were 20 seeds × 1 phase; averaging 4 phases already removes much of the rng noise CRN would share. **Not confirmed as the default**, so
  `DEFAULT_CRN` stays false: old hashes, every cached baseline still valid, no flag day for B's open sweeps. **Q-071** asks (proposed: keep
  off; one-line flip if you want the small gain). The refusal works on the real folders (b1-on `--against` b0-off → the CRN-differs line).
- **Found (not lane C; in Q-071 for A / B):** CRN on, board 0, phase 0, **seed 8522** hit a MatchSim invariant at rally 40: `blue (receive)
  pick (16.50, 0.00, 16.00) touched no defender box (nearest box miss <= 0.02 studs)`. A map-vs-reality tolerance edge (T-092 slice 2's
  map); CRN only changes which draws reach it. Repro: `lune run tools/match_record <dir> 1 8522 set 60 1 6 0 crn=1`. CRN off: 0 failures in
  all 480 sets; CRN on board 1: 0.
- **Checks:** `lune run tools/check_all` (pre-rebase): `[check_all] affected: 26 of 181 specs (25 reached by 9 changed file(s))`, stylua ok,
  selene 0 / 0, analyze ok (the known GetRankInGroupAsync warning), test_all **PASS 316 passed + 0 cached + 1714 unaffected = the plain
  count (2030)**, rojo ok; **PASS all 5 (143 s)**. **Post-rebase** (onto T-124's loader + T-125 + R-154; match_record / sim_sweep merged clean, no getfenv left): `affected: 28 of 184 specs`, test_all **PASS 333 passed + 1716 cached = the plain count (2049)**, **PASS all 5 (76 s)**, fingerprint 8d20daf4bb60.
- **Studio:** none (tooling only).
- **Next (C):** (0b) smoke-run hash checks → (0c) baseline cache by input hash → (0d) `--metrics-only` → the stopping rule; then T-097 part 2.

### T-123 part 3 slice 0b (smoke-run hash checks: `sim_sweep --same`) — DONE (Coder C)
- Part 3 amendment step (0b). The claim stays with C for (0c) / (0d) / the stopping rule. Q-071 (CRN default) still open; nothing here
  depends on it (`--same` compares whatever `--crn` both runs used; a CRN mismatch is a header difference).
- **Built:** `tools/sim_sweep --same <baseline>` = a `--phases` sweep (default **8 seeds × 4 phases**; `--matches` / `--phases` override) whose
  every seed × phase log must be bit-identical to the same seed × phase log in `<baseline>` (any earlier `--phases` folder holding those
  seeds, e.g. a 60-seed default-hash run: the first 8 seeds are a subset). Pure `PhaseSweep.sameLog`: the header must match except `sha`
  (another commit by definition) and `configHash` (a new flag-0 Config key; shown as a note), and every event line must match byte for byte;
  the first difference is named (`line N differs (this: ev E frame F; baseline: …)`, or `end of log`). Checked **after each phase**: the
  first phase with a difference stops the run (phases after it never start) and `<out>/same.txt` names the set. Exit 0 identical / 1 differs /
  **2 before anything runs** if the baseline lacks a log the run needs. `--same` + `--against` / `--host` / `--gha` refused. Usage in the header.
  Fail-fast *inside* a phase (stop at the first set while the other workers still run) is part 3 item 3, with the stopping rule's looks.
- **Rows (PhaseSweep.spec, +3):** parseArgs (defaults 8 / 4, explicit values win, the phase sub-sweep carries no `--same`, 4 refusals);
  sameLog on real recordings (another sha → same; configHash → same + note; `crn` in the header → `header crn differs`; an edited line 5 →
  `line 5 differs`; a log cut short → `this: end of log`; no header → differs; **mutation of play with the same header**:
  `Serve.FloaterTossHeight` +0.5 via Tune → `line N differs`); sameReport text. **Mutation check on the module:** event comparison
  skipped (`for i = 2, 1`) → the sameLog row FAILS; restored → 13 / 13.
- **Checks:** `lune run tools/check_all`: `[check_all] affected: 18 of 185 specs (17 reached by 5 changed file(s))`, stylua ok, selene 0 / 0, analyze ok (the known GetRankInGroupAsync warning), test_all **PASS 221 passed + 1834 cached = the plain count (2055)**, rojo ok; **PASS all 5 (66 s)**.
- **Studio:** none (tooling only).
- **Next (C):** (0c) baseline cache by input hash → (0d) `--metrics-only` → the stopping rule; then T-097 part 2.
- **Live (this tree, `.cache/t123p3b`):**

  | run | result | wall |
  |---|---|---|
  | `--same .cache/t123p3/b0-off --seed0 8500` (0a's board-0 baseline, hash 28586d40, before R-153) | **exit 1**: `DIFFERS … at phase 0 seed 8500: line 363 differs (ev decision frame 1296)`; phases 1–3 skipped (R-153 changed play, as its hash change said) | 26 s |
  | `--phases 4 --matches 8 --seed0 8500` baseline on HEAD (02c4fe16 tree) | hashes 2eefb389 / 3c3a8432 / b7263021 / 059dfd88 | 4 × ~25 s, 8 workers |
  | `--same <that> --seed0 8500 --workers 3` | **exit 0**: `IDENTICAL: 8 seeds x 4 phases = 32 sets bit-identical` (same 4 hashes at 3 workers) | 4 × ~45 s |
  | `--same <that> --seed0 8504` (needs 8508..8511) | **exit 2** before running: `p0 has no log for seed 8508` | 0 s |

  So a "nothing changed" claim costs ~100 s at 8 workers (32 sets) instead of a 60 × 4 sweep (240 sets), and a real change usually shows in
  the first phase (~25 s). **For B / A:** quote the `SAME CHECK:` line + CI's default-hash rows for flag-0 / refactor claims.

### T-123 part 3 slice 0c (baseline cache by input hash) — DONE (Coder C)
- Part 3 amendment step (0c). The claim stays with C for (0d) / the stopping rule. Q-071 (CRN default) still open; CRN is in the key
  (it is in the argv), so either default works.
- **Built:** pure `tests/SimCache.luau` + the `[sim cache]` step in `tools/sim_sweep --phases` (every --phases sweep except `--same`).
  - **Key** = sha256 over: every phase's `match_record` argv with the folder / seed range as placeholders (seed range, phase count and
    `phase=` / crn / length / fps / difficulty / team / latency / `--arg` options in it), `params=` / `teamparams=` files **by content**
    (same JSON under another name = same input; an edit under the same name = another), plus every file of `tools/match_record`'s static
    closure from `tests/TestImpact` (33 files today: src/shared Config / TuneList / BotBrain / ..., tests/MatchSim, MatchRecord, BotParams,
    Loader) + `rokit.toml`. **Not** in it: the sha, the worker count, `--out`, and sim_sweep / SimSweep / PhaseSweep (they can't change
    a log). A closure with an unlisted dynamic require gives no key (never cached).
  - **Store** shared by the three clones (like TestCache): `$PNET_SIMCACHE`, else `%LOCALAPPDATA%\ProjectNET\simcache\<key>.txt` = the
    absolute folder of the finished sweep + its sha. Logs stay where they are (a 60 × 4 sweep is ~400 MB; no copies).
  - **Lookup:** entry + complete folder (every seed × phase log + every phase report) → **one seed × phase re-run now** (picked from the
    key) must be bit-identical to the cached log (`PhaseSweep.sameLog`). Then nothing else runs: `<out>` gets `cached.txt` (the logs'
    folder) + the phase summary (`--against` runs on the cached logs); `--against <out>` / `--same <out>` follow the pointer. A failed
    check prints `FAILED its check … The key missed an input`, drops the entry and runs in full. A gone / incomplete folder → dropped,
    run. `--resume` runs and an `<out>` that already has phases never take a hit; `--resume` runs aren't registered. **`--no-cache`**:
    neither reuse nor register. Registration after a sweep with exit 0 writes `<out>/inputs.txt` (key + manifest) and the entry
    (temp + rename). Usage in sim_sweep's header.
- **Rows (`tests/SimCache.spec`, 9):** inputLines (workers / out / resume / --no-cache don't count; seed0, matches, phases, fps, crn,
  length, difficulty, --arg each do); params / teamparams by content + unreadable = no key; inputFiles on a fixture (closure + rokit.toml,
  dynamic require → none, no match_record → none); **the real closure** (Config / MatchSim / MatchRecord / BotBrain / TuneList / rokit in;
  sim_sweep / SimSweep / PhaseSweep / SimCache out); key (a byte in each input file changes it, a file outside the closure doesn't, a
  missing file = no key, tree hashing of a read folder); pickVerify (deterministic, in range, varies); dir (override / next to the test
  cache, PNET_TESTCACHE doesn't move it); entry + pointer round trips, torn / foreign entry = none, absolute paths; **end to end** with
  real `lune run tools/sim_sweep` (2 seeds × 2 phases × 2 rallies, private store): miss + register → hit at another worker count, no
  phases run, same phase hashes → `--same <hit folder>` IDENTICAL, cache untouched → a corrupted cached log → `FAILED its check … line N
  differs`, full run, re-registered → `--no-cache` runs. ~15 s (spawns processes, so never result-cached).
  **Mutation checks:** file hashes dropped from the key (`f {f}`) → the key row FAILS; params hashed by name → the params row FAILS;
  restored → 9 / 9.
- **Live (this tree, real shared store):**

  | run | result | wall |
  |---|---|---|
  | `--phases 4 --matches 8 --seed0 8500 --workers 8` | `MISS`, ran, registered `6fe2fd27c5dc`; hashes 2eefb389 / 3c3a8432 / b7263021 / 059dfd88 (= 0b's HEAD baseline) | 136 s |
  | same command after editing a file outside the closure (`tools/heatmap.luau`, reverted after) | `HIT … check: seed 8507 phase 0 re-run bit-identical (18.7 s)`, same 4 hashes, nothing else run | 32 s |
  | (small, private store) a cached log edited at the checked seed × phase | `FAILED its check: … line 5 differs (… frame 27; baseline … frame 927)`, entry dropped, full run, re-registered | — |

  A 60 × 4 baseline after an unrelated commit: ~one set + ~15 s of hashing / summary instead of the full sweep. **For B / A:** run the
  baseline command as usual; a `[sim cache] … HIT` line means it was reused (and checked), quote it in STATUS. `--no-cache` forces a run.
- **Checks:** `lune run tools/check_all`: `[check_all] affected: 18 of 186 specs (17 reached by 4 changed file(s))`, stylua ok,
  selene 0 / 0, analyze ok (the known GetRankInGroupAsync warning), test_all **PASS 230 passed + 1834 cached = the plain count (2064)**,
  rojo ok; **PASS all 5 (84 s)**.
- **Studio:** none (tooling only).
- **Next (C):** (0d) `--metrics-only` → the stopping rule; then T-097 part 2.

### T-123 part 3 slice 0d (`--metrics-only`) — DONE (Coder C)
- Part 3 amendment step (0d). The claim stays with C for the stopping rule. Q-071 (CRN default) still open.
- **Built:** pure `tests/MatchMetrics.luau` + `match_record metrics=1` + `sim_sweep --metrics-only` (plain and `--phases`, with
  `--against` and the cache; local only; refused with `--same` / `--host` / `--gha` / `--shard` / `--merge-only` / `--arg metrics=`).
  - Each match writes `match-<seed>-<fps>.metrics.json` instead of its log: line 1 = the log's header line verbatim, line 2 = the
    **digest**: `MatchRecord.summarise` of that match alone + the serve / pass totals + first-ball side-out + invariant / crn flags.
    A match that hits an invariant writes its log too.
  - The report **merges the digests in seed order** into the same Summary `summarise()` gives over all the logs: whole counts added,
    lists concatenated, and the one float count (`rallyTime`) re-summed from a new `Summary.rallyTimes` list in rally order (a float sum
    depends on its order; a fractional count not in `FLOAT_COUNTS` is an error, so a future float count can't drift silently). So the
    report lines, the **report hash**, the serve lines and the phase metrics are the log run's.
  - Moved, same code: `SimSweep.passTotals` and PhaseSweep's first-ball rule into MatchMetrics (`SimSweep.passTotals` re-exported);
    `PhaseSweep.matchMetrics(events)` = `metricsOf(digest(events))`, one path for logs and digests. A pure-log run still reports
    through the old `summarise(all)` path (old hashes untouched).
  - sim_sweep finds logs or digests per seed (a log wins); `--against`, `--resume` and the cache read either. The cache key ignores
    `--metrics-only` (same play, same input). A cached digest sweep is checked by re-running its seed × phase as a digest and comparing with
    `PhaseSweep.sameLog` (header minus sha / configHash, then line 2). The report head prints the `match_record` command that
    re-records any seed's log (same seed + options = the same log), e.g. for a miss-table row. Default `--out` gets `-m`.
    `--same` against a digest-only baseline says so. Usage in sim_sweep's header.
- **Rows (`tests/MatchMetrics.spec`, 5):** 3 real matches: the merged Summary encodes byte-identical to `summarise(all)` (digests passed
  out of seed order), stats lines + hash, serve lines, `metricsOf` = `matchMetrics`; the file round trip (header verbatim, parse → encode
  = same text, smaller than the log, stats from parsed files = the logs', parse refuses 1 line / no header / another version, another
  match's numbers → `sameLog` "line 2 differs"); the float rule (running sum in rally order, no rally = no rallyTime, unlisted fraction
  and float-without-list are errors); names / options / the key ignores the flag; **end to end** with real `lune run tools/sim_sweep`
  (2 seeds × 2 phases, private stores): metrics-only = the log run's phase hashes and table, no `.jsonl`, 4 digests; `--metrics-only
  --against <log sweep>` gives diff +0.0 / CI [0.0, 0.0] on every metric; a second metrics-only sweep HITs the registered digest
  sweep, checked as a digest; a corrupted digest at the checked seed × phase → `FAILED its check … line 2 differs`; `--same` refused.
  ~55 s (spawns processes, never result-cached).
  **Mutation checks:** float counts summed per match instead of in rally order → row 1 FAILS; the seed sort in `bySeed` dropped →
  row 1 FAILS; restored → 5 / 5.
- **Live (this tree, 8 seeds × 4 phases, full sets, 8 workers, `--no-cache` both):**

  | run | phase hashes | total wall | sum of the 4 phase walls | disk |
  |---|---|---|---|---|
  | logs | 2eefb389 / 3c3a8432 / b7263021 / 059dfd88 | 113 s | 94.9 s | 55 MB |
  | `--metrics-only` | 2eefb389 / 3c3a8432 / b7263021 / 059dfd88 | **93 s (−18 %)** | 88.4 s (−7 %) | **3.7 MB (−93 %)** |

  Same hashes as 0b's HEAD baseline. The phase summary (`report.txt` past the head) and every `p<k>/report.txt` past the hash line
  are identical. Most of the gain is the report step (no 1.6 MB logs to read and decode again); a 60 × 4 sweep saves ~400 MB of disk.
  **For B / A:** add `--metrics-only` to phase-standard comparisons that don't need logs; quote its phase hashes as usual.
- **Checks:** `lune run tools/check_all`: `[check_all] affected: 30 of 188 specs (29 reached by 8 changed file(s))`, stylua ok,
  selene 0 / 0, analyze ok (the known GetRankInGroupAsync warning), test_all **PASS 354 passed + 1721 cached = the plain count (2075)**,
  rojo ok; **PASS all 5 (125 s)**.
- **Studio:** none (tooling only).
- **Next (C):** the stopping rule (`--early-stop`, SeqTest, replay check) → T-097 part 2.

### T-127 (apply the human's Block hitbox export) — DONE (Coder C)
- **Order slip from slice 0d (carried over, as promised):** f400dcd was pushed before `check_all` re-ran on the rebased tree (A's
  R-155 had come in); it passed straight after on the merged tree (2080 tests). This entry re-ran `check_all` after its own rebase.
- **Applied** `coord/architect/tune/hitbox-1858.txt` with `tools/tune_apply` (the "was" values matched): **Block.BoxUp 3.2 → 0.2, Height 3 → 6.8,
  Width 4.6 → 5.8** (Depth 1.2, BoxForward 0.6 unchanged). The block box is now centred 0.2 above the root and spans about **root −3.2 … +3.6**
  (shins to above the head), **5.8 wide**. Config comments say where the numbers came from; the Stillpoint dummy blocker's comment (root 9)
  now reads box 5.8 … 12.6, top 2.2 over the 10.4 net (was 10.7 … 13.7). **For the Architect:** DummyBlockerRootY is unchanged (its top
  dropped 1.1); raise it to 10.1 if the dummy should keep the old top. `Block.Radius` (the Sphere shape) is also unchanged; HitShape.spec
  pins the Sphere at the old 4.6 carry-over and says so.
- **Rows re-pinned to the new box (never reverted).** Geometry rows now derive heights from Config instead of pinning numbers:
  - Block.spec (contacts from the box top / wipe band; above-path; feint blocker root), BlockResolve / BlockReveal (root Y derived so the top
    stays 12.7; BlockReveal asserts its spike is a normal block, not a wipe), AimCommit (the scan starts at Height / 2 − 0.5).
  - BlockLean (corner reach 4.15 / 2.04; the reach line is now 2 above the root instead of 3.4; far low edge at 3.5 below), LeanHistory /
    PartialBlock (same reach line), BlockGlide (locked edge 2.9: the far drift is 4.5 instead of 3.5; seed 8504 instead of 8500 for the leaned-touch row,
    because 8500's 7 blocks are now all square), HitboxEdit (the offset limit derived: d = 2 × (10 − BoxUp) = 19.6).
  - Bot-scene test inputs only (no bot code touched): BlockBoard (front row Z { 0, 10, 14 }, was { 0, 8, 12 }: the 5.8 box made the middle's
    added share < MinBlockValue), LeanPlan (dz 10, was 14: the earlier take-off makes dz ≥ 11 reach-bound), TeamDefence (set read at X −4 /
    17.5 so the band is still taller than the box), VisibleStateGuard (MinBlockValue override 0.25, was 0.807: at 0.807 neither scene blocked any more),
    MatchLog R-070 (seed 8524 frame 1879, bot 106; found again over seeds 8500–8559, only 8524 qualifies), BotHitboxReads (tolerance 1e-5:
    float32 Vector3 Z, the old 1e-9 held only by luck at 4.6). **For B:** these are scene changes in your specs, explained in each row.
  - **StillpointAccuracy (2 slow rows):** (1) the R-050 false-blue bounds now scale with the box edge, (Width + Height) / (4.6 + 3) = ×1.66,
    the same rule the spec already used for two boxes (2 %). Same 12 contacts: fixed 0.44 → **1.01 %** (bound 1.66 %), rising 1.45 → **1.69 %**
    (bound 3.3 %), false red 0 both. (2) The frozen-rising-blocker row: under the 6.8-tall box, the ~4-stud rise before the spike arrives
    never moves the box clear of a net-clearing path. A probe over contacts (−8 … −1.5, 15 … 18) × roots 9 … 15 never produced both kinds of cell
    together, so "frozen-only cells are red" can't hold on the real box (0 cells). The row now runs the real box (1247 future-only cells, map =
    reference, 0 differ) **and** the same check on a short box via `Tune.withOverrides` (Height 3, BoxUp 3.2: 696 future-only / 87
    frozen-only, map = reference). The per-cell moving-reference check and the full-map compare run on both.
- **Sim (default hash changes; bots block with the same box):** `sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --metrics-only`,
  baseline from a worktree at fb250fe = **02c4fe16** / 3eb18d74 / fb8efc35 / df33486e (reproduced). **New default hash: 04d098c6** /
  360894c8 / 81f4063e / 6783f7f2. 0 invariant failures, 0 rejected touches, both arms. Paired by seed (`--against`, cache hit on this tree, check
  seed 8548 phase 1 bit-identical):

  | metric (MEAN of 4 phases) | 02c4fe16 | T-127 | diff | 95 % CI |
  |---|---|---|---|---|
  | block touch (of attacks) | 13.4 / 13.4 / 14.0 / 13.0 | 21.8 / 23.0 / 21.6 / 21.8 | **≈ +8.6 pts** | (per phase) |
  | kill | 55.2 | 46.9 | **−8.3** | [−9.1, −7.5] * |
  | dig | 38.8 | 37.3 | **−1.5** | [−2.2, −0.9] * |
  | side-out | 59.0 | 59.7 | +0.8 | [−0.6, 2.1] |
  | first-ball side-out | 49.0 | 48.0 | −1.1 | [−2.5, 0.3] |
  | pass quality | 0.838 | 0.839 | +0.001 | [−0.001, 0.003] |

  The bigger box touches about 60 % more spikes, and the kill rate falls 8 points, as expected. Stillpoint point rate (phase 0) is 96.1 → 93.4 %.
  Side-out is level. The early-stop rule hasn't landed, so this is the full 60 × 4.
- **Checks:** `lune run tools/check_all` before the rebase: `[check_all] full: 188 of 188 specs`, stylua ok, selene 0 / 0, analyze ok,
  test_all PASS (fast 1926 + 102 cached, slow 13 + 21 + 22 = 2084 = the plain count), rojo ok; **PASS all 5 (637 s)**. After the rebase onto
  A's R-159 (bdd58f9; no sim change claimed, so 04d098c6 stands): 189 of 189 specs, stylua / selene 0 / 0 / analyze ok, test_all PASS
  (1541 + 494 cached fast, slow 12 + 1 cached / 21 / 21 + 1 cached = 2091 = the plain count), rojo ok; **PASS all 5 (351 s)**.
- **Studio:** owed (lane A): Play Solo → Hitbox Editor → the Block box is drawn where the human's export put it (root −3.2 … +3.6, 5.8 wide).
- **HUMAN.md:** "Block hitbox applied — republish".
- **Next (C):** the stopping rule (`--early-stop`, claimed 18:47) → T-097 part 2.

### T-130 (Stillpoint does not bypass blocks: no bypass found, no fix needed) — DONE (Coder C)
- **Server path read (TouchService / TechniqueService):** a pick runs `StillpointSpike` right after `GameClock.unfreeze`; it builds
  `TouchMath.buildSpikeTo(contact, target, power, side, gameT)` and calls the **same `resolveBlock`** as a normal spike
  (`BlockResolve.newPending` from the freeze instant, then `advance` every Heartbeat on the blockers' history, the continuous R-073 watch).
  `record()` takes no samples while frozen and every root is held, so in game time the freeze is invisible: a blocker resumes its arc where
  it stopped. One designed difference: the pick leaves at the freeze's game time gR (R-038's shift d ≤ MaxRewind after the press), so the
  blockers are judged d later than a normal spike pressed at the same moment would be (same rule, same blockers, later instant).
- **New `tests/StillpointBlock.spec.luau`** (real Config, T-127 box, bots' jump physics `JumpMath.rootAt` / `BotBrain.gravityParams`,
  server-shaped 60 Hz history with no samples in the freeze, F off the frame grid; freezes of 1.3 s (whole frames) and 1.3071 s):
  | row | pick vs normal spike (same path, same game time) | map |
  |---|---|---|
  | (a) blocker in the air before the freeze | both blocked, same blocker, entry Δ < 1e-6 s (aligned) / < 1 frame, same Block v_out | block |
  | (b) rising during the freeze (box 1 stud under the path at the freeze) | both blocked | block (R-042 motion) |
  | (c) descending, a 1.3 s real-time freeze would land it | both blocked | block |
  | (d) straight chord contact → landing under the box, real arched path into it | blocked | block |
  Mutations: roots not held (arc in real time through the freeze) → (b) and (c) pass through; resolve started after the frozen interval
  (freeze counted as game time) → (a) and (b) pass through. Both are what the real code avoids.
- **Bots (MatchSim, slow rows):** MatchSim's own `Checks.pick` checks the map against the geometry (`p.touched`), but not that a Block
  then happened. The new row runs 2 seeds × 30 rallies (6v6, Stillpoint on every ready attack) and fails if a pick whose real path touched
  an active block box ends in a landing, a net ball or any touch other than the defenders' Block. Result: 0 bypasses. A 4-seed probe
  (temporary copy, not committed) gave 45 / 45 boxed picks blocked. Mutation row: the defenders' Block read as another touch → every
  boxed pick reported.
- **60 × set share (bots), `tools/pick_block_share`** (new; counter `tests/PickBlock.luau` with rows) on `sim_sweep --matches 60 --seed0
  8500 --length set` (with logs, hash **04d098c6** = default, unchanged; 0 invariant failures, 0 rejected touches):
  | attack | n | blocked | share | 95 % CI |
  |---|---|---|---|---|
  | normal spike | 4016 | 892 | 22.2 % | [21.0, 23.5] |
  | Stillpoint pick (all) | 1680 | 350 | 20.8 % | [19.0, 22.8] |
  | pick, map blue | 510 | 350 | 68.6 % | [64.5, 72.5] |
  | pick, map red | 1170 | 0 | 0.0 % | [0.0, 0.3] |
  Picks are blocked about as often as normal spikes. No red (open) pick was blocked, and the existing red-touched invariant had 0 failures:
  the map never shows an open cell behind a box.
- **For B (sim vs live, not a bypass):** in MatchSim the defenders go **passive** after a pick (no new jump / block / receive press; an
  airborne blocker keeps its arc and its held block). On the live server, bots aren't passive after the unfreeze and may still jump. So the
  sim may under-count blocks on picks against bots that hadn't taken off. MatchSim is lane B's, so I left it unchanged.
- **The tester's "bots cut through blocks":** a bot's spike goes through the same `spike()` → `resolveBlock` as a player's (TouchService
  line ~1072); nothing Stillpoint-specific. If it happens live, a T-120 recording of the rally would show it.
- **Checks:** `lune run tools/check_all` after the rebase onto 65d00cb (A's T-128, B's SetterCall fix 0ef6793): affected 17 of 192 specs,
  stylua / selene 0 / 0 / analyze ok, test_all PASS (246 + 1868 cached = 2114 = the plain count), rojo ok; **PASS all 5 (153 s)**. (Before the
  rebase, SetterCall's crossing-set row failed on main without my files, the red CI B fixed in 0ef6793.)
- **Studio:** owed (lane A), optional: a Studio-only check (bot Stillpoint spike at a held human blocker) isn't needed for the verdict.
- **Next (C):** T-131 best-of-3 sets.

### T-131 slice 1 (match format: pure Rules + Config + MatchSim `length match`) — DONE (Coder C)
- **Split:** slice 1 = the rules and the sim (this commit). **Slice 2 (next, C)** = live: BotService scoring through `Rules.matchPoint`,
  the side swap of humans + bots (humans leave the fixed side A: BotService `HUMAN_TEAM` / the human view's `side = -1`, PracticeService's
  side-A serve spot, ReplayService's "humans play on side A"), the `Rules.SetBreak` pause + "Set n — Team k" banner, scoreboard attributes
  + a HUD line, match end → `MatchEndDuration` → a new match, and the owner "set score 24-23" debug. Asked in **Q-075** (set 2's first
  server; touching BotService's non-planner code in slice 2).
- **Config (`Rules`):** `PointsToWinSet 25`, **`DecidingSetPoints 15`**, `WinBy 2`, **`SetsToWin 2`**, **`SetBreak 5`** (s). Removed
  `SetsCasual` / `SetsRanked` (only Config.spec / Rules.spec read them; the human's best of 3 replaces the casual / ranked split; GDD 3.13
  is the Architect's to update). `Rules.SetBreak` is in TuneList (new group "Match", 1 … 15 s), read with `Tune.get` by MatchSim.
- **Pure `Rules`:** `newMatch(firstServe)`, `decidingSet`, `setTarget(set)` (25 / 25 / 15), `setWon(own, opp, target, winBy)`,
  `matchPoint(m, team)` → `{ team, setWinner, matchWinner, swap, set }` (a set won: points 0-0, sets + 1, then match over **or** set + 1 and
  `swapped` flips), `firstServer(m)` (set 1 the toss, set 2 the other team — Q-075 —, deciding set the team that didn't serve first in
  set 1), `sideOf` / `teamOn` (teams are named by their set-1 side; every rally rule keeps working in court sides). Existing
  `addPoint` / `matchWinner` unchanged.
- **Rows (Rules.spec, 11 new):** Config values; set-end table (24-23, 25-23, 25-24, 26-24, 30-29, 31-29, 14-13, 15-13, 15-14, 16-14, 15-0
  to 25 / to 15); set 1 **24-24 → 25-24 plays on → 26-24** wins, 0-0, set 2, swap; a mid-set point (no swap); **2-0** match (no swap after
  the last set, sides stay, a point after the end errors); **2-1** with set 3 **14-14 → 15-14 → 16-14**; set 3 ends at 15-0 (not 25);
  first server per set for both tosses; teamOn / sideOf inverses over 3 sets; injected best-of-5 to 21 / 11.
- **MatchSim (`opts.matchFormat`, nil = before):** the point goes to `Rules.teamOn(winner side)`; `sim.score` / `sim.sets` stay by
  side; the `point` event gains `match = { set, team, winner, teamSets }` (format on only). After the set's last point **and its point
  pause** (not inside the frame), `MatchSim.swapSides`: every bot's team + side sign flips (the next rally reset puts it on its new
  side), `serverIdx` and `teamParams` go with the team, `sim.sets` swaps, the set's first server serves, a `swap` event, then the
  `SetBreak` pause (stamina ticks as in the point pause). `MatchRecord` length **"match"** (cap 500 rallies; sets `matchFormat`, so a
  replay does too); `tools/match_record … match`, `sim_sweep --length match`.
- **New `tests/MatchFormat.spec.luau`:** swapSides unit row (bots, rotation, params, sets, first server, break in real + game time);
  SetBreak via Tune; [slow] 4 rallies 6v6 seed 8500 format on / off = the same events but `match`; [slow] a 2v2 30 fps match seed 2:
  2-1, every set reaches 25 / 25 / 15 by 2 and ends at the first winning point, 2 swaps, set 3 served by the other team, every rally's
  server is on the team holding the serving side and serves from it, **replay identical**; [slow] mutation: a swap that doesn't move the
  bots → servers on the wrong team (caught).
- **Hashes:** `sim_sweep --matches 60 --seed0 8500 --length set` → **04d098c6** (= default, unchanged; 0 invariant failures, 0
  rejected touches). `--length match --matches 10` (6v6, 60 fps): hash 3a2e391c, 1034 rallies, 0 invariant failures; per match (team A–B
  by set): 23-25 20-25 · 15-25 23-25 · 25-14 20-25 14-16 · 17-25 25-20 15-9 · 23-25 25-23 15-13 · 25-23 25-23 · 13-25 25-22 15-17 ·
  18-25 19-25 · 25-15 25-20 · 20-25 25-23 11-15 (5 × 2-0, 5 × 2-1; side-out 60.1 %, kill 47.8 %, dig 37.3 %).
- **Also fixed:** my T-130 STATUS heading broke the CoordFiles lint (didn't end with "(Coder C)"; CI on 161ffe6 was red on it) — this
  commit's check_all (the Config change reaches every spec) found it; heading reworded.
- **Checks:** `lune run tools/check_all`: stylua / selene / analyze ok, test_all **PASS 1641 + 488 cached = 2129** (all 193 specs), rojo
  ok; **PASS all 5 (218 s)**.
- **Studio:** none in slice 1 (no game code reads the new Rules yet). Slice 2's owner set-score row is owed (lane A).

### T-131 slice 2a (live match flow: scoring, set / match pauses, scoreboard, owner set-score debug) — DONE (Coder C)
- **Split:** 2a = the server match flow + the scoreboard (this commit). **Slice 2b (next, C)** = the physical side swap of humans and
  bots after a set: humans leave the fixed side A (BotService `HUMAN_TEAM`, the human view's `side = -1`, PracticeService's side-A serve
  spot, ReplayService's "humans play on side A"), then `LIVE_SWAP = true`. Until then the teams keep their set-1 sides for the whole
  match (team = court side), so every rally rule, bot side sign and log stays as before. Built to **A-119** (Q-075, arrived in the
  rebase): set 2 = the other team; (1) a set's last point plays its point pause **then** the SetBreak; (4) a fresh toss for every new
  match, and no point reaches a finished match (`MatchFlow.canScore` gate + row). (2), (3), (5) are slice 2b (the swap).
- **BotService functions changed (for B's rebases, A-119):** new `publishMatch`, new `newMatch`; `onLanded` (scoring call site, next
  server + pause, banner, log `match` field), `step` (new match / banner clear before `startRally`), `setMode` (match reset + scoreboard
  on / off), the `BotDebug` OnInvoke (new op `setscore`); new locals `LIVE_SWAP`, `match`, `matchOn`, `banner`, `matchToss`, `tossRng`
  next to `score`. No planner call, BotBrain / BotTeam / BotDriver untouched.
- **New pure `src/shared/MatchFlow.luau`:** `point(m, winnerSide, liveSwap)` → `{ team, point (Rules.MatchPoint), pause =
  point | set | match, swap, nextServing (court side), banner }`: mid-set the rally winner serves after `Practice.Interval`; a set won →
  `Practice.Interval + Rules.SetBreak`, banner "Set n — Team k", the next set's first server (`Rules.firstServer`, mapped to its side);
  the match won → `Rules.MatchEndDuration`, banner "Team k wins the match 2-1", the next match's set-1 server = the toss the caller
  passes (BotService: a coin flip per match end; the first match of a bots mode keeps the old "opponents serve first"). With `liveSwap` false it undoes
  `Rules.matchPoint`'s `swapped` flip. Also `sideScore`, `attributes` (Workspace `NetMatchSet / PointsA / PointsB / SetsA / SetsB /
  Swapped / Banner`, by team: A = "Team 1" = the humans' team), `scoreLine` (the HUD text; malformed values → 0 / hidden), and
  `setScore(m, a, b, setsA, setsB)` for the owner debug (refuses a score that is already a won set, sets ≥ SetsToWin, non-integers,
  outside 0–99; a refusal leaves the match unchanged).
- **BotService:** every point goes through `MatchFlow.point` (replaces `Rules.addPoint`; the per-side `score` used by replay / log is
  now this set's points, 0-0 after a set), the next rally's server + pause come from the outcome, `publishMatch()` writes the
  attributes (Set 0 while no bots mode runs; cleared on bots off), the banner clears when the next serve starts, a new match starts when
  the match-end pause is over (or if a debug ball lands during it, instead of scoring a finished match). The log's `point` event gains
  `match = { set, team, winner, teamSets }` like MatchSim's. **Owner debug (Studio, server bridge):** `BotDebug("setscore", 24, 23)`
  / `BotDebug("setscore", 14, 13, { A = 1, B = 1 })` (deciding set to 15); a bad score errors with the reason.
- **HUD:** a scoreboard line at the top centre (`Set 2   Team 1  3  (1)  —  (0)  2  Team 2`) and the banner under it; layout in
  `Config.HUD.ScoreTop / ScoreWidth / ScoreHeight / BannerHeight`. **TuneList:** `Rules.MatchEndDuration` (Match group, 2–30 s).
- **Rows (`tests/MatchFlow.spec.luau`, 9):** mid-set point; set 1 24-24 → 25-24 plays on → 26-24 (set pause 5, banner, A serves set 2,
  no swap; pause 2 + 5); liveSwap on: swap + next server named by its new side + a side-B rally scored for team A; 2-1 match (set 3 to 15 from
  14-14, 15-14 plays on, 16-14 ends; served first by the team that received first in set 1; match pause 10; after the end `canScore` false and
  an ungated point asserts); 2-0 match with both tosses → the next match's first server = the toss (read only at the match end); attributes + score line incl. none / malformed; owner setscore 24-23 → set ends, sets 1-1 → set 3 to 15, 8
  refusals unchanged; both pauses in TuneList; **mutation:** no swap undo → side A's set-2 rally scored for team B (caught).
- **Sim:** MatchSim untouched. `match_record 2 seeds 8500–8501 length set` before (b01abe9 via stash) vs after: **every event line
  identical** (6349 / 5983 lines); only the header's `configHash` moves (98808bd0 → 365e21dc, the new HUD Config keys + TuneList entry).
- **Checks:** `lune run tools/check_all` (full: Config reaches 180 of 196 specs) after the rebase onto c37c08f (B's 4950dea A-116 step 2,
  the Architect's A-119) and the A-119 changes: stylua / selene 0 / 0 / analyze ok, test_all **PASS 857 + 1302 cached = 2159**, rojo ok;
  **PASS all 5 (289 s)**.
- **Studio:** owed (lane A): 6v6 bots mode → scoreboard shows Set 1 0-0; `BotDebug("setscore", 24, 23)` → next point → banner "Set 1 —
  Team …", 5 s pause, set 2 at 0-0 with sets 1-0; `setscore 14 13 {A=1,B=1}` → set 3 to 15 (14-14 plays on); match end → banner,
  10 s, new match at 0-0; bots off → scoreboard hidden. 2 clients: both see the same line.

### T-131 slice 2b (physical side swap after a set: humans + bots change court sides during the SetBreak) — DONE (Coder C)
- **Model (as MatchSim):** every team label in BotService is now a **court side** ("A" = -X). The fixed `HUMAN_TEAM` / `OPP_TEAM`
  constants are gone: `humanTeam` (the humans' side, "A" in set 1 / practice) + `oppTeam()`. A swap moves each team's state to the
  other label; the Rules match team "A" (= "Team 1") stays the humans'. `LIVE_SWAP = true`.
- **New pure `src/shared/SideSwap.luau`:** `sign`, `exchange` (serverIdx / per-side sets), `memory` (BotServe memory books move with their
  team), `target(m, pause)` (the humans' side once the pause is over: after a set `Rules.sideOf(m, "A")`, after the match "A", mid-set
  unchanged), `swapBody` (team + side flip, base spot of the new side, at rest), `humanSpot(pos, sign, atSwap)` (a human on the other half
  turned 180° about the centre, kept off the wall; at a rally start only inside the play area; the X-0 off-court spawn never moves).
- **BotService (for B's rebases — A-119: side / scoring code only, no planner logic changed):** new `placeHumans`, `swapSides`,
  `applySides`, locals `humanTeam`, `oppTeam()`, `sideTarget`, `swapAt`. Changed: `humanViewOf` (side / facing / courtPosition from
  `humanTeam`), `newMatch` (target A), `despawn` (back to side A), `spawnOne` (side from the label), `autopilotServeTask` (serve sign),
  `startRally` (`applySides` + `placeHumans(false)` before the roster; the human serve spot on its side), `onLanded` (`applySides` first;
  after the point `sideTarget` + `swapAt = now + Practice.Interval`, i.e. the swap at the start of the SetBreak / match-end pause, A-119
  (1) + (2)), `step` (runs the swap at `swapAt`), BotDebug `setscore` (an even set swaps now, the same team keeps the serve; recSets by
  side). **Planner call sites touched only by the constant rename:** `{ HUMAN_TEAM, OPP_TEAM }` → `{ humanTeam, oppTeam() }` in startRally
  and the `teams` hook (same order: opponents planned first, as before), and `if b.team == HUMAN_TEAM then OPP_TEAM else HUMAN_TEAM` →
  `Rules.other(b.team)` in startRally / startAudit / the aim hooks: identical values in set 1.
- **swapSides:** every bot: queued messages dropped, serve ball taken, `SideSwap.swapBody`, `bot.team` + `NetBotTeam`, an airborne one
  landed (as at a rally start), lean cleared, root placed; `serverIdx` / `recSets` exchanged, the serve track flushed then the memory moved,
  `planState.key = nil`, `ReplayService:SetHumanTeam`, every slotted (non-spectating) human moved to the mirrored spot on the new side
  (`PracticeService:Place`: root height from the humanoid, still, root reports reset, FaceRequest), a `swap` log event (set, serving, sets,
  teamSets, humans). A 2-0 match ends swapped → the swap back runs in the match-end pause (target A). A joiner (A-119 (3)) joins the team;
  `placeHumans(false)` at the rally start puts a joiner / respawn standing on the other half on its team's side.
- **PracticeService:** `place()` helper; `GiveServe(player, sign?)` (serve spot + facing on either side; default -1 = practice as before);
  `PracticeService:Place`. **ReplayService:** `SetHumanTeam`; the humans' replay team label follows it (was the literal "A").
- **Rows (`tests/SideSwap.spec.luau`, 7):** sign / exchange / memory; target after point / set 1 / set 2 / match (2-1 and 2-0); body swap
  for 1/2/3/6 v N every slot (and twice = home); **A-119 (5)** a swapped bot (from A and from B) walking at the net is pinned at the wall on
  its **new** side at 30 / 60 / 144 fps + **mutation** (side sign not flipped → dragged to the old side, caught); humanSpot (swap, serve
  spot, near-net clamp, already right side, spawn, rally-start play-area rule, both directions); the live label model: a 2-1 match (Team 1
  credited on side A then B, swaps after sets 1 and 2 only after the point pause, rotation index follows) and a 2-0 match (swap back in the
  match-end pause, next match unswapped) + **mutation** (no physical swap → the humans' set-2 rally scored for Team 2, caught); source
  wiring (no fixed human side, LIVE_SWAP on, swap at the SetBreak's start, the serve spot / replay label follow the side, 5 applySides call sites).
- **Sim:** MatchSim not touched by this slice (BotService / PracticeService / ReplayService aren't in the sim); no Config change → hashes
  unchanged (default 04d098c6, length match 3a2e391c).
- **Note for Coder B (tests/MatchSim, your file):** MatchSim.swapSides does not move the serve memory (`sim.serveMem` is keyed by side
  label, so after a swap each team reads the other's pass book). Read only with `Bot.ServeIntent 1` (default 0: no hash change). Hook ready:
  `BotServe.flush(sim.serveMem, sim.serveTrack); sim.serveMem = SideSwap.memory(sim.serveMem)` in swapSides, as BotService does.
- **Rebase onto 180eef0** (B's 173efae T-136 part 2 added `calls` / `callDirty` keyed by team label to BotService): conflicts in the
  requires, the `rally` init and `world`'s difficulty line resolved keeping both sides; `swapSides` also clears `calls` / `callDirty` (keyed
  by side label; a call never outlives its rally, so none crosses a swap).
- **Checks (after the rebase):** `lune run tools/check_all`: stylua / selene 0 / 0 / analyze ok, test_all **PASS 694 + 1487 cached = 2181** (affected 32 of
  199 specs), rojo ok; **PASS all 5 (237 s)**.
- **Studio:** owed (lane A): 6v6 bots, `BotDebug("setscore", 24, 23)` → next point → 2 s point pause, then every bot and the human move to
  the other half (human faces the net, no snap back from root reports), banner, set 2 served by the set-1 receiver from its new side, the
  human's serve spot on side B; `setscore 24 23 {A=1,B=0}` → swap back for set 3; a 2-0 match end → back to side A in the pause; a
  joiner mid set 2 appears on side B at the next rally; 2 clients see the same; lag 0.1 once (the moved root's correction).

### T-132 slice 1 (auto positions server part: spot table, rotation, role locks, owner command, roster) + R-162 — DONE (Coder C)
- **New pure `src/shared/AutoPositions.luau`:** `spot(side, position, serving)` from **Config `Match.Spots`** (fractions of the court half in
  BotTeam's side-relative frame: back row 1 / 6 / 5 at x 0.7, front row 2 / 3 / 4 at x 0.25, r ±0.6 / 0; side B = side A turned about the
  centre), the serving team's 1 = `serveSpot` behind its baseline (BaselineGap) at spot 1's lateral; `position` / `slotAt` (rotation =
  BotTeam.courtPosition, a side-out is one place clockwise); `slotSpot` (6v6 table; teams under 6 keep their BotBrain.baseSpot; a slot past
  the team stands with its role slot); `familySlots` (S 1, OH 2/5, MB 3/6, OPP 4, **L = the middle in the back row of this rotation**; small
  teams by BotTeam.roleFor setter / hitter / def); `assign(humans, n, serverSlot)` — locks first (the one-slot families L / S / OPP before
  OH / MB, so the libero always gets the back-row middle and a locked MB takes the other), a locked player keeps a family slot it holds,
  else a free family slot no other human holds, else any free one (bumping); a lock with no free family slot plays unlocked; the unlocked
  keep their slot or take R-056's `nextHumanSlot`. No lock = exactly PracticeMath.lineup. `Match.AutoPositions = true` (read by slice 2).
- **Owner command:** `Net.OwnerCommand { kind = "rolelock", userId, role }` (role S / OH / MB / OPP / L or "none"): RoleRules.parseCommand
  (exact keys, integer id, role list `RoleRules.LOCK_ROLES`), RoleService after the existing rate limit + `OwnerService:IsOwner`
  (`owner_only` for friends) → `RoleService:SetLock`: kept **by UserId for the server's lifetime** (not cleared on leave: a rejoin gets the
  `NetRoleLock` attribute back in onJoin), `LockChanged` signal, `LockOf`; RoleDebug `"lock", userId, role` + `lock` in `"list"`.
  Types.OwnerCommandPayload gains the variant. **For A (owner menu, People tab):** send `{ kind = "rolelock", userId, role }`; read the
  player's `NetRoleLock` attribute (nil = none) for the current value.
- **BotService (roster only, no planner code):** `reconcileRoster` takes the humans' slots from `AutoPositions.assign` with
  `RoleService:LockOf` and `serverIdx[humanTeam]` (every rally start, so a lock / the libero applies at the next rally; a moved human
  frees its old slot for a Mate and the bot in its new slot leaves — the existing roster path). Log `plays team A slot k (was j) (role lock X)`.
- **R-162 FIXED:** `HeatMapFeed.exchange(book)` swaps both scopes' maps + off-grid counts; `feed` runs it on the `swap` log event and
  returns both teams (HeatMapService pushes both maps again). Row: a set-1 feed, the swap, a set-2 point → Team 1's map (now B) = its 1 +
  1, Team 2's (now A) = its 3, session too, off-grid moves, a second swap restores; **mutation** (no exchange → 4 under B, caught).
- **Rows (`tests/AutoPositions.spec.luau`, 7):** spot table both sides + rows / order + server spot + small teams; rotation inverses +
  clockwise side-out + slotSpot; families incl. the libero for all 6 rotations; assign = lineup with no lock (n 1..6, 0..n+1 humans), a
  4-human MB / S / L / free team over **12 side-outs with the set swap (SideSwap.exchange)**: every lock in family, libero always back row,
  stable on a second call, + **mutation** (lock ignored → libero in the front row / setter off slot 1, caught); conflicts (two S, a joiner
  bumps nobody it needn't, a lock bumps an unlocked holder, 8 humans in 6v6); the rolelock payload (5 roles, "none", 13 malformed);
  source wiring (owner check before SetLock, leave keeps the lock, rejoin attribute, roster via assign). Hand mutations also run:
  no L/S/OPP-first pass → the 12-rotation row fails; no "held" preference → the conflicts row fails.
- **Sim:** MatchSim untouched (AutoPositions isn't in the sim; Match.* is read by nobody in it) → bot events unchanged; only the header's
  configHash moves (new Config keys).
- **Checks:** `lune run tools/check_all` (full: Config reaches 186 of 201 specs): stylua / selene 0 / 0 / analyze ok, test_all **PASS
  2097 + 101 cached = 2198** (after the rebase onto c77abeb and the R-162 row), rojo ok; **PASS all 5 (357 s)**.
- **Studio:** owed (lane A): `RoleDebug("lock", <human>, "S")` → next rally the human plays slot 1 (log line), a Mate in its old slot;
  "L" → the human swaps middle slots every third side-out; a friend's rolelock → `owner_only`; leave + rejoin → `NetRoleLock` back.
- **Next:** slice 2 (the teleport, Q-077 proposals), then T-133.

### T-133 (player assists: receive late grace + longer dive window, players only) — DONE (Coder C)
- **Order:** T-132 slice 2 waits on Q-077 (the teleport / fade / hold choices), so T-133 went first ("or earlier if C is idle").
- **Config / TuneList:** `Receive.LateGrace = 0.08`, `Dive.PlayerExtraWindow = 0.1` (both listed, min 0, max 0.25 / 0.3, step 0.01:
  the owner can change them live, T-126); `Net.LateGraceStep = 1/240` (the server's scan step, < 2 × HitSweepTime so the sweeps overlap;
  Net.* stays unlisted). BotLimits.spec's player-key guard lists the three.
- **Receive late grace (server, TouchService.receive):** a miss at t is retried back through [t − grace, t) on the 1/240 grid
  (`TouchMath.lateContactTime`, newest hit first), each step the server sweep at τ (± HitSweepTime, + HitTolerance) seen from the body as
  it was at t (`bodySweepBack`: history roots at τ ± h, rootRef = history root at t) against the box of the root resolved at t. A hit →
  the receive is built from the ball **at τ** (`buildReceive(traj, contactT, …)`), log `[NET] Receive late grace: <name> contact x s before
  the release`. Grace = `TouchMath.receiveLateGrace(Actors.isBot(player))`: Tune value for a player, **0 for a bot** (no scan at all). The
  scan floor is `max(traj.t0, now − MaxRewind)`: never before the path existed or older than the rewind; t itself keeps every clamp
  (`rewindTime`, stale, no_ball, grounded, stance, root checks) — the grace is the server's number, nothing new comes from the client.
  The 0.5 s early buffer is unchanged.
- **Client (ActionController):** `trackInside` keeps `lastReceiveInside` = the server time the drawn ball was last known in the box —
  the frame time when it is inside at the frame, else the move's **entry** time (never later than the real exit, so the client never sends
  a late receive the server refuses) — with the drawn path it was on. `releaseReceive`: immediate fire (R-130) → else
  `TouchMath.lateReceiveFire(last.t, releaseT, grace)` on the same path → sends the release time, predicts from `last.t` → else arm.
- **Dive window:** `DiveMath.inHitWindow(t, diveAt, extra?)` (+ `math.max(extra, 0)`), `DiveMath.playerExtraWindow(isBot)`. Server dive
  uses `playerExtraWindow(Actors.isBot(player))`; the client's stepDive (both checks), `IsDiveBoxActive` and HitboxVisualizer (owners are
  Players) use the player value. 0.35 + 0.2 + 0.1 = 0.65 s < the 1.15 s dive + recovery. **Unchanged on purpose:** the diving-set rule,
  Stillpoint, BotService and the sim call `inHitWindow` without `extra` (the box only, as the task says; bots PERFECT).
- **Rows (`tests/PlayerAssist.spec.luau`, 9):** Config / TuneList / grid; grace per toucher (player Tune value live, bot 0, never
  negative); `lateReceiveFire` edges; `lateContactTime` (newest hit, t not re-tested, floor tested and never below, zero grace = no scan,
  the far edge); **frame table** −3…+3 frames around the box exit × 30 / 60 / 144 fps × 3 frame phases × receive (40 studs/s) and
  spike-speed (100) balls × grace 0.08 / 0: inside → immediate; no grace → nothing sent; every client fire is accepted by the server with
  the contact inside the grace and touching the box; a release ≤ grace − 1 frame after the exit always receives, one > grace never does;
  **bot** 0.07 s after the exit → out_of_range where the player receives (+ past grace + pad the player misses too); dive window −3…+3
  frames at both ends for bot / player + before-the-dive / negative-extra clamps; source wiring (isBot keys on the server, the client's
  call, 3 player-window dive calls, visualizer, no assist in BotService / BotBrain / MatchSim). **Mutations:** (1) the client's last-inside
  at the frame time instead of the entry → a 20 / 30 fps spike-speed ball sends refused late receives (caught; the real rule never is);
  (2) a bot given the player's grace → the bot row receives (caught); hand: BotLimits guard caught the unlisted `Net.LateGraceStep`.
- **Live misses saved:** no T-120 live recordings exist yet (`tools/live_fetch` needs the human's API key; no `.cache/live` in any clone),
  so the count is owed with the first live report.
- **Sim:** no bot / MatchSim code reads the new values (default `inHitWindow` unchanged) → bot events unchanged; only the header's
  configHash moves (new Config keys).
- **Checks:** `lune run tools/check_all`: stylua / selene / analyze ok, test_all **PASS 191 + 2017 cached = 2208**, rojo ok; **PASS all 5**.
- **Studio:** owed (lane A): a receive released just after the ball passes (≤ 0.08 s) passes with `[NET] Receive late grace` on server
  and client, no snap back; one released ~0.15 s late whiffs; a dive touched 0.25–0.3 s after the lunge ends pops; lag 0.1 once (the late
  receive's correction); a bot receive is never logged with late grace.
- **Next:** T-132 slice 2 once Q-077 is answered.

### T-132 slice 2 + R-163 FIXED (auto positions at every rally start, client fade; bumped human takes the slot the lock left) — DONE (Coder C)
- **Per A-121** (Q-077, all four as proposed; the human hasn't answered the hold question in HUMAN.md, so **no hold**: everyone may move
  at once after the move).
- **Pure (`AutoPositions`):** `rallySpot(side, slot, serverSlot, teamSize, serving)` = `slotSpot`, **nil for the server** (position 1 of
  the serving team: the serve code places it, GiveServe for a human, the bot's baseline spot for a bot, unchanged); a human past the team
  size (R-056) stands on its role slot's line `EXTRA_GAP` 3 studs deeper (clamped on the half; never on position 1's serve spot);
  `positionOf`, `isServer` (only the slot itself serves), `moves` (horizontal > `MOVE_EPS` 0.5: no fade for a non-move),
  `fadePayload` / `readFade` (position 1..6 integer, anything else nil), `fadeTransparency(elapsed, FadeTime)` (0 black → 1 clear; 0 = no fade).
- **Server (`BotService.autoPlace`, in `startRally` after the roster / hand-off / placeHumans / SettleAll / ClearAll, before the start
  formation and the serve), gated on `Config.Match.AutoPositions`:** every bot not serving → at rest on its spot (`landBot` first if
  airborne: the old inline landing block, now shared with the serving bot's path, same behaviour), facing the net; its existing `base`
  task then walks it to `BotBrain.startSpots` as before (no planner change). Every human in a slot and not spectating →
  `PracticeService:Place` (still, facing the net, root reports reset) when it `moves`, + `Net.AutoPosition():FireClient(that player)`.
  The human server's GiveServe move fades too. Logs: `[NET] Bots: <name> auto position p (Team k slot s) at (x, z)` and one
  `[NET] Bots: auto positions (n bots placed, <side> serves)` per rally.
- **Client (`AutoPositionController`, new):** on `AutoPosition` → `readFade` → a full-screen black frame (IgnoreGuiInset, ResetOnSpawn
  false) cleared over `Tune.get("Match.FadeTime")` by RenderStepped dt (screen time, no raw clock: ClockLint clean; clears even in a
  freeze). No input touched. Exits: ends on its own; a new move restarts it; FadeTime 0 = none; malformed payload ignored.
- **Config / TuneList / remote:** `Match.FadeTime = 0.25` listed (Match group, 0..1, step 0.05; the "Match.* unlisted" note says the
  exception). Remote `AutoPosition` (reliable, server → the moved player only; nothing client → server, so no new server validation).
- **R-163 FIXED:** `assign` records `vacated[newSlot] = oldSlot` for a locked human that moved; a bumped unlocked human takes that slot
  first when free and on the team (bumped ones before joiners, so a joiner's `nextHumanSlot` never steals it), else `nextHumanSlot` as
  before. Still stable. The old "bumped one takes R-056's next (3)" row (lock from slot 0, nothing vacated) passes unchanged.
- **A-121 fold-in:** roster prints say `Team 1` / `Team 2` (`MatchFlow.teamName(Rules.teamOn(match, humanTeam))`), not "team A".
- **Rows (`AutoPositions.spec`, +4 → 11):** **R-163** P / Q / R over 6 side-outs: Q always a front-row middle while R (L) is the back-row
  one, P never moves, serverSlot 3 → Q 6, stable; **mutation** (`opts.vacated = false`) → Q in slot 4, caught; a joiner never takes the
  vacated slot. **Rally spots** for 1..6 v 1..6 × every server slot × both sides × serving / not × slots 1..n+2: exactly one nil (the
  server, = serverSlot) for the serving team and none for the other, every spot on its own half and on court, = slotSpot, extras
  deeper and not on their role slot; positionOf / isServer / moves edges. **Fade:** payload round trip 1..6, 14 malformed refused, curve
  edges (0 / half / FadeTime / past / negative / 0 FadeTime / NaN), monotone + ends clear at 30 / 60 / 144 fps frames; TuneList +
  NetNames (reliable). **Wiring:** autoPlace after reconcileRoster and before the serve, gated, from rallySpot, spectators skipped,
  landBot, FireClient to the moved player only (never FireAllClients), the server's fade, no "team A" text, the client checks the
  payload + reads Tune + no InputController, no `rallySpot` in MatchSim / BotBrain / BotDriver.
- **Sim:** MatchSim / BotBrain / BotDriver untouched (the sim places bots on their start spots itself) → bot events unchanged; only the
  header's configHash moves (the new Config key). Live: the bots now start each rally from their rotation spot instead of where the last
  rally left them; whether the start formation *is* the auto spots stays B's call (T-132).
- **Not done / noted:** the human server still gets GiveServe's z = 0 serve spot, not spot 1's r (bots keep R-055's random baseline z);
  moving it would change practice's GiveServe too, so left as is — say if you want it.
- **Checks:** `lune run tools/check_all`: stylua / selene 0 / 0 / analyze ok, test_all **PASS 186 + 2026 cached = 2212**, rojo ok;
  **PASS all 5 (78 s)**. (A first run caught ClockLint: the fade used `os.clock`; now RenderStepped dt.)
- **Studio:** owed (lane A): Bots6 rally start → every human / bot on its spot (log lines), the human's screen fades ~0.25 s, can walk at
  once; a side-out → everyone one place clockwise; `rolelock` L → the bumped middle goes to the other middle (R-163) and the log says
  `Team 1`; set swap → spots on the new side; lag 0.1 once (the moved player's correction / snap); 2 clients: each fade only on the moved
  player's screen; Tune `Match.FadeTime` 0 → no fade; `Match.AutoPositions` false → the old rally start.
- **Next:** T-123 part 3 stopping rule (moved after T-133 per the 8:05 PM line), unless the order line says otherwise.

### T-123 part 3 stopping rule (`sim_sweep --early-stop`, tests/SeqTest, replay check) — DONE (Coder C)
- **`tests/SeqTest` (pure, no Config):** looks of `--look-size` 10 sets (every phase of each), in the full run's seed order (a stopped
  run is exactly the prefix). Per declared metric: the paired difference as `--against` reports it (PhaseSweep.pairedDiff, clustered by
  seed). Looks 1..K−1: O'Brien-Fleming bounds for K looks at two-sided 0.05 / m (m = declared metrics, Bonferroni), as Student t on
  seeds − 1 df at the same tail probability. The repeated CI excludes 0 → **DIFFERS**; it lies inside ±margin → **SAME within margin**
  (the equivalence / futility stop). Look K: the same family's last bound (`finalZ` = C(K, 0.05 / m): 2.053 for 1 metric of 6 looks,
  2.47 for 3), with today's plain 95 % CI printed beside it. A metric keeps its first verdict; the run stops when all have one. Constants
  are computed by recursive integration (Armitage–McPherson–Rowe), not typed in, and checked against the published tables.
- **`tools/sim_sweep --early-stop <metric>:<margin>[,...]|default`** (default = `sideOut:1.5,kill:2,dig:2`; needs `--phases N
  --against <dir>`; default `--matches 60` = 6 looks; documented in the header): runs look by look with `--resume`, prints each look's
  lines, then merges once over the prefix. report.txt = verdict block + the usual phase summary over the prefix. An early stop is not
  registered in the baseline cache; a cache hit evaluates the looks on the cached logs. `--same` with > look-size seeds runs in looks too
  (item 3: the first look with a differing set stops the run). The folder readers moved to `tools/SweepFiles` (same code), so
  `tools/seq_replay` reads sweeps the same way.
- **Found and fixed while testing:** the WIP solved the last look for α per metric. With 3 metrics that gave a **13.8 %** family null
  "differs" rate. It now solves for α / m: **4.8 %**. Kept as the mutation in the spec (comment at the finalZ row). Q-079 asks whether
  you accept the stricter last look.
- **Rows (`SeqTest.spec`, 6; `PhaseSweep.spec` +1):** the engine vs Jennison & Turnbull O'Brien-Fleming **and** Pocock constants,
  K = 1..10, to 3 decimals; Φ / t quantiles. parseSpec: default, aliases, 7 refusals. decide by hand: differs, same, go on, last look,
  SE 0. Prefix row: looks partition the seeds; a stopped replay saw exactly the first 10·k seeds. **10,000 null runs** at the real
  per-seed SD (3.8 pts, T-137's sweep): 1 metric differs **4.81 %**, 3 metrics (default) any-differs **4.79 %** (cap 5.5 %).
  **Power, +3 pts side-out:** 1 metric differs 100 %, stopped before look 6 in **100 %**, mean 28.8 sets; with the default 3 metrics
  (kill / dig null), side-out differs 99.9 %, but the run stops early only 39.5 % (mean 55.8 sets), because kill / dig must also reach
  "same". Null runs: 1 metric stops early 39 % (mean 55.4 sets); 3 metrics 4 % (mean 59.6). **So the saving comes from real effects;
  a "nothing changed" claim still needs `--same`.** parseArgs `--early-stop` / `--look-size` + 7 refusals.
- **Replay check (`tools/seq_replay`, 9 real 60 × 4 comparisons, declared default):** T-137 jump set, A-107 keep 0, T-127 block box,
  R-153, A-116 step 2 (s2), the setter call, T-096 p3 tempo, A-101's 2c gate, T-123 0a board 1 vs 0. **360 of 540 sets (67 %).**
  5 stopped at look 2 (20 sets), 2 at look 5. **Every early verdict matches the full run's.** 1 mismatch of 27 metric verdicts:
  R-153 dig at look 6 (ran the full 60): −1.0 pts, plain CI [−1.7, −0.2] = differs (inside ±2); the rule's CI [−2.0, +0.0] = same.
  Cause: the 3-metric last bound, not early stopping. Per T-123, for that type ("small effect inside the margin, ran the distance") quote
  both lines (the report prints both); Q-079.
- **End to end:** `sim_sweep --phases 4 --matches 20 --seed0 8500 --metrics-only` (base, 3 m 18 s), then the same code with
  `--against base --early-stop default`: **STOPPED at look 1 of 2 (10 of 20 sets), all SAME within margin, 1 m 45 s**, exit 0. (Bit-identical
  arms have SE 0, so they stop at look 1. An identical claim still goes through `--same`, which needs every seed.)
- **Checks:** `lune run tools/check_all`: stylua / selene 0 / 0 / analyze ok; `[check_all] affected: 20 of 204 specs`; test_all **PASS 242 +
  1987 cached = 2229**; rojo ok; **PASS all 5 (129 s)**.
- **Use from now on:** phase-standard comparisons → `--early-stop default` (or the task's margins), quoting the declared spec.
- **Next (C):** T-097 part 2 (A-104 `dg` → A-114 stacked-block slice → the gate) unless the order line says otherwise.

### T-097 part 2, A-104 seam `dg` slice — DONE (Coder C)
- **Built:** `BotTeam.gravityDepth(contact, netY, netZ, speed, g?, k?, floorY?)` (pure): the spike at `speed` aimed so the ball centre
  crosses X = 0 at (netY, netZ) on the flatter solution, flown with the Spike feel (or g / k given) to the floor; returns the landing depth.
  The flight-time scan starts at the no-drag bound |Δ|/T − gT/2 ≤ v (halved until it brackets), **not** straight distance / speed (see the
  `buildSpikeTo` note below). `tools/line_defence`'s A-102 seam table gets `depth > dg %` and `dg p50` next to d (each touch's own speed and
  ball feel, through the wall top + the ball radius at the real path's net-crossing Z).
- **Finding (Q-080):** the game never used the straight-line d. It existed only in the tool. `laneOdds` / `pathBlocked` and the block
  auction (`blockLaneValue`) already decide each lane on its own gravity + drag spike path against the box top + r. Lane by lane, that
  **is** the dg rule (row below). So this slice changes no bot decision, and `BlockStopShare` stays 0.42 (nothing under it moved).
- **Rows (`tests/GravityDepth.spec`, 3, new):** (1) A-104's closed form: g 80, no drag, contact (−4, 17), crossing 16, speed 100 →
  launch −13.12°, dg **37.606** (the closed form is solved independently in the spec, tolerance 0.01), straight 64.0; the real Spike feel
  gives 31.31 < 37.61. (2) Monotone + dg ≤ d over 3 depths × 4 heights × 3 speeds × 2 feels × crossings 12 → hc (> 500 cases); none for a
  contact on the net plane or a speed that can't reach. (3) Equivalence: for every downward read lane (pins / middle × contact depth /
  height × wall top 14 / 15.4 / 16.5 × power 0.7 / 1 × wall offset ±3), `pathBlocked` == "cell shorter than the dg of its crossing Z". In a
  wider probe, 4 of 125,408 lanes differ, all float ties within 0.026 stud of dg. The row allows 0.05 stud and at most 0.1 % of lanes.
  Lofted lanes are left out on purpose: near the speed's maximum range depth falls as the crossing rises (Q-080).
- **Mutations (each run, then restored, file compared):** dg replaced by the straight d → all 3 rows red; `pathBlocked` without the
  ball radius → the equivalence row red; the scan started at straight distance / speed with no halving → the closed-form row red (37.54);
  a scan that skips the falling branch → closed form + equivalence red.
- **A-102 seal row:** not added as a passing row, because it fails today for a reason dg doesn't touch. Hand scene: 1 blocker at the
  pin, top 14.5–16.5, contact at fullHitY, the IntentDefence spec's back defenders, board 1. The nearest claim is 14.7 studs from
  (54, +16), while the read holds 0.85 of its mass in X ≥ 48, Z ≥ 12. → Q-080 proposes the next slice: the cause table first, then
  (1 − BlockStopShare) kept on a shadowed cell in the defence read.
- **Sweeps (20 sets, seed0 8500, length set, local, 14 workers):** hashes **unchanged** against the same sweep on d91762b without the change
  (a detached worktree at HEAD): board 0 **70c0f3e6** = 70c0f3e6, board 1 **dc18bd45** = dc18bd45; 0 invariant failures, 0 rejected
  touches. The new seam column on board 0 (56 seam attacks): **depth ≥ dg % equals clears % in every row** (all 79.2 / 79.2, in shadow
  68.8 / 68.8, outside 100 / 100). So on real balls dg separates exactly the ones that cleared the wall, which the straight d did not
  (d p50 824 / inf: contacts at about the wall top). Board 1: 22 seam attacks, 22.7 % kill + tool (small n, the 20-set sample only).
- **Note (Q-080, pre-existing, not changed):** `TouchMath.buildSpikeTo` starts its scan at straight distance / speed. On downward shots
  gravity provides part of the drop, so 311 of 4,819 read lanes (6.5 %) launch under the requested speed, the worst by **4.6 %** (a slightly
  loftier, slower spike). The fix is gravityDepth's bound. It moves every hash, so it needs a call.
- **Checks:** `lune run tools/check_all` → stylua / selene 0 / 0 / analyze ok; test_all **PASS 989 + 1250 cached = 2239**
  (affected 89 of 206 specs); rojo ok; **PASS all 5 (338 s)**. No Studio (offline; nothing player-visible).
- **Next (C):** per Q-080's answer: the seam cause table / defence-read share slice, or straight on to A-114's stacked-block slice.

### T-097 part 2, A-114 stacked-block slice — DONE (Coder C)
- Behind `Bot.IntentBoard` (default 0). **Board 0 and the default hash are unchanged** (113b5f36, `--same` below). The T-097 claim
  stays with C (the gate next).
- **Built:**
  - `TeamIntent`: a cell counts the blocks on it (not a flag). `TeamIntent.shares()` = { s0 0, s1 `Bot.BlockStopShare`,
    s2 `Bot.BlockStopShare2` clamped to [s1, 1] }; s_k = s2 for k ≥ 3. The k-th block takes p × (s_k − s_(k−1)) (a third takes 0). A
    non-block claim under k blocks takes p × (1 − s_k). A block behind a dig still takes 0. `coverage` counts s_k under k blocks; overlap
    = two digs, a third block, or a second when s2 = s1. `TeamIntent.takeOf` exposes the take for rows.
  - `BotBrain.blockBoard`'s join test is the board's gain, so it uses the same takes with no BotBrain edit. The audit's `leftValue`
    (noTry) still prices a left-down bot's block at s1 on lanes nobody claimed. That is audit only; I left it (B's file).
  - `Config.Bot.BlockStopShare` 0.42 → **0.62**, `Bot.BlockStopShare2` **0.62** (new, TuneList 0..1). Why: see below and **Q-083**.
  - `tools/block_share`: a `spans` count per spike and an s_k table (k = 1 / 2 / 3+ / ≥ 1 / ≥ 2) with a 95 % bootstrap CI that
    resamples whole logs (2000 draws, seed 114).
- **Measurement (A-114 item 1).** The old share-1 logs (`.cache/a107/k0`) were recorded under the pre-T-127 Block box, while the tool
  builds spans from today's box, so I re-recorded share 1 at 84a7df2 (board 1 keep 0, 60 × 4):

  | arm (60 × 4) | crossing in 1 span: n / s1 [CI] | in 2 spans: n / s2 [CI] |
  |---|---|---|
  | board 1 share 1 (A-114's arm) | 8977 / **61.5 %** [60.4, 62.6] (≥ 1: 61.6 %) | **26** / 88.5 % [75.0, 100] |
  | board 1, s 0.62 / s2 0.856 (stacks) | 7736 / 63.1 % [62.1, 64.1] | **185 / 65.4 % [58.4, 72.3]** |
  | board 1, s 0.62 / s2 0.62 | 8299 / 61.9 % | 7 / 100 % |
  | board 1, s 0.42 / 0.42 (38accc9 rule) | 8208 / 61.4 % | 1 / 100 % |
  | board 0 | 5820 / 58.5 % | 15 / 46.7 % |

  - s1 moved 0.417 → 0.616 (> 0.03, A-113's rule) → `BlockStopShare` 0.62.
  - s2 on share-1 logs: n 26 < 200, because at share 1 the board never stacks. A-114's fallback is 1 − 0.38² = 0.856.
  - **The fallback arm stacks, and there s2 ≈ s1 (+2.3 pts, CI excludes 0.856).** I committed s2 = s1 (= no stack value); Q-083 asks.
- **Sweeps** (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4`, local, 14 workers, run to 60 for the block tables; board 0 =
  a detached worktree at 84a7df2). 0 invariant failures and 0 rejected touches in every phase.

  | arm | hashes p0 / p1 / p2 / p3 | SO % | 1st-ball SO % | dig % | kill % | plans 0 / 1 / 2+ blockers (per phase) | 2+ up at contact (per phase) |
  |---|---|---|---|---|---|---|---|
  | board 0 (default) | 113b5f36 / 4d8de867 / 0d3d6008 / 68cdc350 | 60.2 | 48.7 | 36.8 | 47.5 | 305 / 5152 / 237 | 138 |
  | board 1, 0.42 / 0.42 (was default) | 130e4ea8 / 2323d33b / 497a6132 / f857f38f | +4.5 [3.1, 5.9] | +2.5 [1.0, 3.9] | −1.4 [−2.3, −0.5] | −3.4 [−4.2, −2.6] | 964 / 5162 / 64 | 38 |
  | **board 1, 0.62 / 0.62 (new default)** | 21b13b2b / d837f8c6 / b6a23660 / a22cb333 | +4.4 [3.1, 5.6] | +2.3 [0.9, 3.6] | −1.9 [−2.7, −1.2] | −3.5 [−4.2, −2.7] | 816 / 5166 / 184 | 123 |
  | board 1, 0.62 / 0.856 (A-114 fallback) | 498c3289 / 995cf04f / 09da870d / 57ebac1f | +6.0 [4.6, 7.3] | +4.8 [3.6, 6.0] | −3.2 [−3.9, −2.4] | −2.0 [−2.7, −1.2] | 837 / 4796 / 457 | 235 |

  (differences: paired vs board 0, 95 % CI clustered by seed.) The fallback vs s2 = s1, paired: dig −1.2 [−1.9, −0.6], kill +1.5
  [0.8, 2.2], SO +1.6 [0.4, 2.8], 1st-ball SO +2.6.
  - At 0.62 / 0.62, 2+ blocker plans come back (64 → 184 per phase; board 0 237) without stacking (blocks side by side). Dig is still
    below board 0 (−1.9), so A-101's gate is not met. The side-out rise (+4.4 with kill −3.5) is the gate report's question (A-114: by
    team and rally type); not traced here.
  - The 1 vs 2+ blocker kill gap stays (block_share confound table): new default +11.7, fallback +23.3 (2+ blocker attacks kill 48.5 %).
- **Rows:**
  - `TeamIntent.spec` (+3): stacked takes (2nd block p × (s2 − s1) beats the tip, 3rd falls to the tip, dig under two p × (1 − s2),
    coverage = whole lane, overlap 0; s2 0.55 → no stack; s2 < s1 clamps). Take table by k; three human blocks = overlap 1. **Mutation
    row:** s2 = s1 vs 38accc9's take formula, 2000 random cases, and 200 random boards: s2 0 (clamped) gives the same claims as s2 = s1,
    while s2 = 1 changes at least one. The old "no second block" row now pins s2 = s1.
  - `BlockBoard.spec` (+1, 2 changed): every claim's gain re-derived in the board's order from `takeOf` (s2 = s1: no stack in 8 scenes;
    s2 = 1: some shadow stacks; default too); `disjoint` allows a 2nd block when s2 > s1, never a 3rd; the costs row uses the ordered
    takes; the join-or-stay row pins s2 = s1 (its premise is a shadow of one's own).
  - **Source mutations** (each run, then restored, file compared): 2nd block takes p × s2 → 5 TeamIntent + 4 BlockBoard rows red; dig
    under 2 blocks takes p × (1 − s1) → 2 red; coverage counts s1 under 2 blocks → 2 red; s_k not capped at k = 2 → 2 red.
- **Identity (`--same`, 8 seeds × 4 phases):** board 0 on this tree vs the 84a7df2 board 0 run: **IDENTICAL** (32 sets).
  Board 1 with s1 = s2 = 0.42 on this tree vs board 1 at 84a7df2: **IDENTICAL** (32 sets) = 38accc9's claims reproduced.
- **Run notes:** while a run was in progress, I made a source edit (the share-1 arm, behaviour-neutral at share 1 by the clamp) and once
  a mutation check (the first chain B start: killed, re-run from clean folders `r_*`). A stopped chain also ran twice side by side
  for one step (b0's 240 logs and hash 113b5f36 match the published default).
- **Checks:** `lune run tools/check_all` → stylua / selene 0 / 0 / analyze ok; test_all **PASS 2136 + 107 cached = 2243** (full: 189 of
  206 reached); rojo ok; **PASS all 5 (221 s)**. No Studio (board 1 is off by default; nothing player-visible).
- **Rebase:** the sweeps ran on 84a7df2. This commit rebased onto 75c092d (B's T-096 part 3 step 3, A's Studio rows, the review)
  and 7e78dd4 (B's T-129 block note); `check_all` re-run on the rebased tree: **PASS all 5** (2257 tests). Q number: Q-083 (A and B took
  Q-081 / Q-082 meanwhile).
- **Next (C):** the A-101 + A-104 gate (with A-114's side-out-by-team report), after Q-080 / Q-083 answers, unless the order line says
  otherwise.

### R-166 — FIXED (Coder C)
- **Fix:** one pure `TouchMath.flatterFlightTime(dx, dy, dz, speed, g, k, maxT, step, bisections)`: the shortest flight whose launch
  (scalar `|solveLaunch|`) is <= `speed`. Lower bracket from the no-drag bound `|Δ|/T − gT/2 <= speed` →
  `lo = (−s + √(s² + 2g|Δ|)) / g` (drag only adds speed, so no T below lo fits), halved while it is not a strict bracket, then the scan
  and bisection. `buildSpikeTo` (0.02 s / 24 halvings / `Stillpoint.MaxFlightTime`) and `BotTeam.gravityDepth` (0.005 s / 40 / 2 s)
  both call it; their own copies of the scan are gone. No Config change.
- **Rows (`tests/SpikeToSpeed.spec`, new, 4):** (1) contact (−2.5, 16, −27.5) → (8.4, 0, −29) at power 0.7, whose straight time fits:
  launch = 98 within 1e-4 relative (was 95.26), flight shorter than the straight time; (2) the read-lane table (4 Z × 3 depths × 3 heights
  × 2 powers × the 6-stud cells, all lanes): **0 of > 4,000 lanes > 0.01 % slow or fast** (old code on the downward subset: 279 of 4,328
  slow, worst 3.7 %); (3) the helper = the no-drag closed form (smaller root of g²/4·u² + (g·dy − s²)·u + |Δ|² = 0, u = T²) to 1e-6 on 5
  cases; (4) nil when too slow / speed 0, and the answer = a 1e-5 brute-force first fit with the Spike feel. **The A-104 closed-form row
  still 37.606** (GravityDepth 3 / 3 pass).
- **Mutation:** the old start (`lo = |Δ| / speed`, no halving) → rows 1–4 and the A-104 closed-form row red. (Only the start swapped,
  with the halving kept, still passes: the halving recovers the bracket. That's fine, since the halving is part of the rule.)
- **Re-pins:** none. No Stillpoint map / AimCommit / StillpointAccuracy / BotTeam row pins a cell set or a launch that moved. The
  GravityDepth equivalence row (pathBlocked vs dg) still passes; both sides now use the same speed.
- **Sweep (phase standard, `sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --metrics-only --against .cache/a114/b0
  --early-stop default`, base = 113b5f36's 60 × 4 run):** **STOPPED at look 5 (50 sets), every declared metric SAME within margin**:
  side-out +0.3 (RCI [−0.8, 1.3]), kill −0.1 at look 3 (RCI [−1.4, 1.2]), dig +0.1 at look 2 (RCI [−1.7, 2.0]). Plain 95 % CI at 50
  sets: side-out +0.3 [−0.5, 1.0], 1st-ball +0.3 [−0.5, 1.1], dig +0.1 [−0.5, 0.6], kill +0.0 [−0.5, 0.5], pass −0.000. Kill did not
  move up as the review expected, and it didn't drop either (not a finding). 0 invariant failures, 0 rejected touches. Phase hashes
  (50 sets) 616c6ea3 / 702f7501 / ef8be525 / 4635b68a.
- **New default hash: 32ea16e8** (`sim_sweep --matches 60 --seed0 8500 --length set`, 60 seeds; was 113b5f36). **Hash order (4:10 AM
  line):** R-166 lands first. B's T-129 re-runs its phase standard against 32ea16e8 and states both hashes.
- **Checks:** `lune run tools/check_all` → stylua / selene 0 / 0 / analyze ok; test_all **PASS 2266** (878 + 1388 cached, after the
  rebase onto 8438630; the run before the rebase was 2151 + 110 cached = 2261); rojo ok; **PASS all 5 (203 s)**. No Studio: bot aims and the
  Stillpoint path get the exact speed, and nothing has a separate look.
- **Next (C):** R-169 → the A-124 seam slice → R-168 → the gate.

### R-169 — FIXED (Coder C)
- **Checks:** `lune run tools/check_all` → stylua / selene / analyze ok; test_all **PASS 2271** (1591 + 680 cached, full: 139 of 211 specs
  reached > 60 %); rojo ok; **PASS all 5 (378 s)**. CI: see push. Studio: **owed (lane A)**, row below.
- **What changed (A-125):**
  - **`TouchMath` (pure, shared):** `lateReceiveHits(traj, tau, root, hitboxMult, roots?)` = the server sweep at tau (body motion taken
    out via `serverBodySweep` when `roots(tau)` gives the history roots; nil = world segment) against the receive box + `Net.HitTolerance`;
    `lateReceiveContact(traj, t, floor, grace, root, hitboxMult, roots?)` = `lateContactTime` on it; `lateReceivePredictAt(traj, lastInsideT,
    releaseT, root, hitboxMult) -> (tau, found)` = the client form (floor `max(traj.t0, releaseT − Net.MaxRewind)`, player grace, no root
    history: the root at the release), falling back to `lastInsideT` with `found = false`.
  - **TouchService:** `bodySweepBack` → `rootsBack` (only the history lookup stays local; the segment is the shared code); the late scan is
    `TouchMath.lateReceiveContact(...)`. Same floor literal, same grace keyed on `Actors.isBot`.
  - **ActionController.releaseReceive:** the send decision is untouched (`lateReceiveFire(last.t, …)`, nothing new is sent or accepted);
    `predictAt` = `lateReceivePredictAt` on the drawn path `last.traj`; no contact (or no drawn path) → `last.t` + one line
    `[NET] Receive late grace: no tolerant contact, predicting at the box exit`.
- **Numbers (A's trial model, ball (−4, 2.5, 0) → v (−32.97, 18.42, 0), root (−20, 3, 0) facing +X, aim pitch ~31°, charge 1):**
  | release after the box | tau (client = server) | new contact | old contact (box exit) | old pass vs server pass 0.05 s on |
  |---|---|---|---|---|
  | 0.050 s | release − 0.0083 s | (−22.03, 0.61) | (−20.66, 1.59) | 4.02 studs |
  | 0.065 s | release − 0.0250 s | (−21.98, 0.65) | (−20.66, 1.59) | 3.86 studs |
  Same shape as A's Studio numbers (server contact 0.008–0.016 s before the release, ~5-stud snap). The new prediction = the server's pass
  (gap < 1e-9 with error 0).
- **Rows (`tests/LateReceivePredict.spec`, 5):** (1) the trial at 0.05 / 0.065 s: late fire sent at releaseT, client tau == server tau
  exactly, tau later than last.t, predicted pass = server pass, the old point > 0.5 stud off; (2) class F: 30 / 60 / 144 fps × 3 frame phases
  × 3 release delays → the same tau (the grid decides); (2b) fallback: far root and grace 0 → `lastInsideT`, found false; (3) the moved code
  is bit-identical to the old `bodySweepBack` (verbatim copy in the row) over 101 taus for a walking body, no history and a teleport
  (R-051), same contact; (4) wiring: send decision on last.t, prediction from `lateReceivePredictAt`, fallback line, server uses the shared
  scan, no `bodySweepBack` left. T-133's `PlayerAssist.spec` (9) green unchanged.
- **Mutations (each run, restored):** `lateReceivePredictAt` returns `lastInsideT` → rows 1 + 2 red; client tolerance 0 (A-125's rejected
  variant) → rows 1 + 2 red; `fireReceive(…, last.t)` → row 4 red.
- **Sim hash:** unchanged by construction: no function MatchSim / the bots call changed (the new functions are only called from
  TouchService and ActionController; `grep lateReceive` in MatchSim / Bot*: none; bots get grace 0 anyway). No sweep run.
- **Owed (lane A, next Studio batch):** A's T-133 trial again (human at (−20, 3, 0) in stance, release ~0.05 / 0.065 s after the box) at
  lag 0 and 0.1 → `Reconcile Receive` correction ≤ 0.5 stud on every accepted late receive; no "no tolerant contact" line at lag 0.
- **Notes for Architect:** the reconcile line will still say **"(another touch won)"** for a late receive: `BallRenderer:Predict` stores
  the prediction time (tau) as `pending.clientTime`, the server echoes `requestTime` = releaseT, so `isOurAnswer` is false. It's only the
  label (the correction is computed the same way either way); fixing it means passing the request time into Predict separately. Say if you
  want it (≤ 15 min, lane C) — otherwise A should read the correction number, not the label.
- **Next (C):** the A-124 seam slice → R-168 → the gate.

### T-097 part 2, A-124 seam slice step (a): cause table — DONE (Coder C)
- **Built (recording only, opt-in):** `BotBrain.auditReadCells` writes the whole take-off read into commitDefence's audit when it is
  asked (`intentAudit.wantCells`). For each read-grid cell of the visible spike: X / Z, its odds mass, shadowed (pathBlocked dropped
  it), the receive point, and a reach-gate mask over the members (reachW by tR − 0.1 or diveStart; a human: within reach). For each
  member: its spot and claimed cell. MatchSim `seamAudit` / `tools/match_record seamaudit=1` (in the header; `sim_sweep --arg
  seamaudit=1`) puts it on the `read` event. No rng, nothing feeds back. Without the option the log is byte-identical. With it, every
  other line is identical too (rows below), and the board 0 seamaudit sweep's phase-0 hash is **32ea16e8** = the default at 0fc1e83 (the tree the sweeps ran on; T-129 has since moved the default to bf8c1c09).
- **`tools/line_defence`:** the A-124 (a) cause table for every A-102 seam landing (first-ball pin attack, depth ≥ 48, Z +12..+24 on
  the hitter's side) whose take-off read has the audit. It takes the read cell nearest the landing and records its mass, the nearest
  claim's distance, the number of members passing the gate, and whether a member's goal before the take-off had it in reach. The cause
  is one of: **covered** (a spot within reach of its receive point and the gate passes) / **shadow** / **low p** (< CommitMinP) /
  **reach gate** / **lower rank**.
- **Cause table** (`sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --arg seamaudit=1`, at 0fc1e83 + this change, 0
  invariant failures, 0 rejected touches in both arms):

  | arm | seam n | kill+tool % | covered | shadow (kill+tool %) | low p (kill+tool %) | reach gate | lower rank | gate members p50 | nearest claim p50 |
  |---|---|---|---|---|---|---|---|---|---|
  | **board 1** (IntentBoard 1, keep 0) | 216 | 38.9 | 5 | **196 (42.9)** | 15 (0.0) | **0** | 0 | 2 | 38.9 |
  | board 0 (default) | 857 | 67.0 | 1 | 183 (55.2) | 662 (71.5) | 0 | 11 | 2 | 38.1 |

  - **Board 1:** 196 of 216 seam landings (91 %) are cells the block's shadow dropped from the read entirely (mass 0). Nobody is drawn
    there, even though 2 members (p50) pass the reach gate. The ball goes past the block without a touch (margin p50 −1.67: under the top,
    through the box's span) and kills 42.9 %, with 0 % dug. No landing failed the reach gate. None was outranked. "A goal before the
    take-off had it" is 0.5 % (1 of 216), so a read spot that moved before the take-off is not the cause. This is exactly what A-124 (b)
    targets: keep the shadowed cell at (1 − BlockStopShare) of its mass.
  - **Board 0** for contrast: most seam balls clear the wall (78 %) and land on low-mass cells (662 "low p", 71.5 % kill). The 183
    shadow ones kill 55.2 %.
  - Phase means, board 1 (seamaudit, recording only): SO 64.5, 1st-ball 51.4, dig 34.8, kill 44.4. Board 0: SO 60.4, dig 37.0, kill 47.5.
    The phase hashes are board 0 32ea16e8 / 71d4de42 / 507a7e8e / f73015c5 and board 1 495ad2a2 / 61259bee / ….
- **Rows (`tests/SeamAudit.spec`, new, 6 = 3 × board 1 / board 0):** (1) recording only: seamAudit on = off line for line once
  `cells` / `members` / the header flag are out, ≥ 4 audited reads, none without the option; (2) the cells are the read: a shadowed cell
  has mass 0, the masses sum to 1 (2e-3), the heaviest cell = the read's top cell, claim indexes and masks in range; (3) the cells
  re-derive the read's own `coverage` (defenceCoverage's rule) to 1e-3 on every audited read.
- **Mutations** (in a scratch worktree, each run, then restored): the dive dropped from the audit's gate → (3) red on board 1;
  receive point = the cell → (3) red on both boards; shadow flag inverted → (2) red on both boards.
- **Rebase:** onto d3aa917 (B's T-129, A's R-038 Pass); check_all re-run on the rebased tree (below). The sweeps above ran on 0fc1e83.
- **Checks:** `lune run tools/check_all` → stylua / selene / analyze ok; test_all **PASS 2277** (865 + 1412 cached, affected 85 of
  212 specs); rojo ok; **PASS all 5 (201 s)**; after the rebase: **PASS 2282** (857 + 1425 cached), **PASS all 5 (368 s)**. No Studio (sim tool + recording only).
- **Next (C):** A-124 (b): on board 1 the defence read keeps a shadowed cell at (1 − BlockStopShare) of its mass (laneOdds option,
  board 0 bit-identical), the A-102 seal row + mutation, and board 1 vs board 0 `--early-stop default`. Then R-168, then the gate.

### R-171 — FIXED (Coder C)
- **Checks:** `lune run tools/check_all` → stylua / selene / analyze ok; test_all **PASS 2285** (1572 + 713 cached, full: 140 of 212
  specs reached > 60 %); rojo ok; **PASS all 5 (291 s)**. Hash unchanged (client + a pure function bots never call). Studio: owed (lane A).
- **Step 1 (request time vs τ):** `BallRenderer:Predict(traj, clientTime, kind, startAt?)`. `pending.clientTime` is now always the
  **request** time (what the server echoes as `requestTime` and sends back in `TouchRejected.clientTime`). `pending.startAt` is where the
  drawn path starts (`startAt or clientTime`). The "older than our touch" test uses `p.startAt`. `isOurAnswer` and `onRejected` compare
  `p.clientTime`, and `ContactFeedback:Predicted` remembers it, so they all key on the request time.
  `predictTouch` passes both times, and `fireReceive` passes `payload.clientTime` with τ as `startAt`. Every other caller (and
  `PredictToss`) passes one time as before, so nothing else changes.
- **Step 2:** `TouchMath.lateReceivePredictAt` runs `lateReceiveHits(traj, releaseT, root, hitboxMult)` first, the server's ordinary
  tolerant check at the request time. On a hit it returns `(releaseT, true)`; otherwise it runs the late scan as before. The send
  decision is untouched.
- **Rows (`tests/LateReceivePredict.spec`, +3):** (1) FeedbackMath: remember(lateAt) → the echo doesn't play. In the τ-keyed mutation the
  echo plays (double thump). (2) Wiring: fireReceive / predictTouch / Predict / pending / Predicted / isOurAnswer / startAt test /
  onRejected, plus the τ-keyed mutation string. (3) Step 2 on A's trial: at 0.01 / 0.034 / 0.042 s after the box the ordinary check
  hits, so τ = releaseT = the server's contact. The scan alone (the mutation) is one 1/240 grid step earlier and the pass is
  **0.420–0.429 stud** off, which matches A's 0.36–0.42 rows. At 0.05 / 0.065 s the ordinary check misses and τ = the late-scan contact
  = the server's. Class F 30/60/144 still passes, with the ordinary hit included.
- **Real mutations (run, then restored):** step 2 removed → R-171 row 3 **and** R-169 row 2 (class F at 0.02 s) go red. fireReceive keyed
  on τ again → R-171 row 2 goes red.
- **Notes for Architect:**
  - **The review's 0.05 s row is not an ordinary hit on this path.** On A's trial the ordinary check at the release hits up to about
    **0.042 s** after the box exit and misses from 0.045 s on. At 0.05 s the late scan decides, and it was already exact (0.0083 s back,
    the R-169 row 1 value). So step 2 closes the ≤ 0.042 s releases (A's 0.034 s row, 0.42 stud → 0). The 0.05 s row was already 0 in the
    pure replay. If A measured 0.36–0.42 stud at 0.05 s in Studio, something else is off there (drawn vs server path), not τ.
  - **Studio (lane A), as in the review:** one Receive thump per accepted late receive, no "(another touch won)" on the reconcile line,
    correction ≤ 0.05 stud on the 0.034–0.050 s rows, and a forced reject → `Prediction cancelled (rejected …)` within RTT + 1 frame.
- **Next (C):** R-168 (foot-fault serve prediction), then A-124 (b).

### T-097 part 2 A-124 (b) — DONE, switched off (Coder C)
- **Code:** `BotTeam.laneOdds(visible, blockers, defenders?, temperature?, noise?, shadowKeep?)`. With `shadowKeep` in (0, 1] a cell our
  block covers stays in the read (`shadowed = true`) at `shadowKeep` × its no-block softmax weight, and the read is renormalised to 1.
  nil / 0 is the old read, unchanged. `BotBrain.readShadowKeep()` = 1 − `Bot.BlockStopShare` on board 1 with the new
  **`Bot.ReadShadowKeep` 1** (Config + TuneList, **default 0**). It is passed at the plan-point read and both take-off reads (IntentKeep 1 / 0).
  `tools/line_defence`: "shadow" cause = a shadowed cell with mass 0. A kept shadow cell falls through to low p / reach gate / rank.
- **Why off:** measured, it costs board 1 more than it gains at the seam (Q-086).
  - **On vs off, board 1** (20 × 4 seamaudit sets, paired): kill **+5.1** [3.6, 6.7], dig **−2.5** [−4.2, −0.8], first-ball SO +4.1
    [1.6, 6.6], SO +1.8 [−0.8, 4.3].
  - **A-102 seam:** landings 115 → 89, kill + tool 34.8 → 33.7 %, dug 4.3 → 6.7 %, nearest claim p50 21.4 → 17.1 studs. Shadow causes
    96 → 0. All 89 left are low p.
  - **On vs board 0 bf8c1c09** (`sim_sweep --phases 4 --params board1 --against t129/d21r --early-stop default`): stopped at look 3 (30
    sets): SO **+6.2** [2.1, 10.2], kill **+6.6** [3.1, 10.1], dig **−7.3** [−11.6, −3.0], all DIFFERS. Hashes 36185949 / 69a0ea77 /
    debf4003 / 5785739c (30 seeds).
  - **Cause:** the kept mass goes to the deep corner behind the block (the cell farthest from every defender). A defender claims it and
    leaves the short lanes.
- **Hashes unchanged with the default:** board 0 `--same` vs B's t138base0 (bf8c1c09) **IDENTICAL** 32 sets. Board 1 seamaudit `--same`
  vs the before tree's 20 × 4 run (aad0dbea / 189020cb / 46ad6d97 / d5e7edb6) **IDENTICAL** 32 sets.
- **Rows (`tests/ShadowKeep.spec`, new, 3):**
  1. The option is the read: nil = 0 = before (cells + p bit for bit, no flag), and 1 = the no-block read. For k, each shadowed cell keeps
     k × its no-block ratio to an open cell, the open ratios are unchanged, the sum is 1, and shadowed = pathBlocked = dropped before.
     Checked at Z ±18 / 0 with 1–2 blockers.
  2. A-102 seal, hand scene at contact Z 16 / 18 / 22, 1 blocker: a claimed receive point within dive reach (23.1) of (54, +16), on a
     shadowed cell, with claimed shadow mass > 0. Keep 0: past dive reach (34.6). The nearest claim is 12.3 studs away, so A-102's
     literal 6 studs is **not** met (Q-086).
  3. Wiring: readShadowKeep nil on board 0 / ReadShadowKeep 0, 1 − share on board 1 (0.62 / 0.3 / 1). commitDefence's take-off read
     keeps shadowed cells on board 1 (IntentKeep 0 and 1) and none on board 0. Config default 0.
- **`tests/SeamAudit.spec`:** a third arm (board 1 + ReadShadowKeep 1), where shadowed cells carry mass. Board 0 / 1 keep "shadow mass 0".
  The coverage recount now brackets the cells whose rounded (0.01) receive point is within 0.02 stud of the reach edge. A 4.605-stud
  cell at reach 4.6 was counted on one side by the spec and on the other by the code.
- **Mutations (run, restored):** laneOdds ignores keep → rows 1–3 red. No renormalise → row 1 red. readShadowKeep always nil → row 3 red.
  The commit site without the keep → row 3 red.
- **Pre-existing, not from this change:** the seam (a) mutation "dive dropped from the audit's gate" no longer turns SeamAudit row 3 red.
  This is already true at 1aba09e with the old spec, and stays true at 6 / 10 / 16 rallies. Probably T-129's 21-stud dive changed which
  cells only a dive reaches inside reach() of a spot. The row still checks the recount. Its teeth for that mutation need a pure scene;
  I left it as is.
- **Checks:** `lune run tools/check_all` → stylua / selene / compile_gate / analyze ok; test_all **PASS 2298** (2174 + 124 cached, full);
  rojo ok; **PASS all 6 (265 s)**. After the rebase onto d051eab: test_all **PASS 2319** (2202 + 117 cached), **PASS all 6 (332 s)** (full). No Studio (bot logic + sim only).
- **Next (C):** the T-097 gate (A-101) on board 1 without the keep, unless Q-086 says otherwise. **Rebase:** onto d051eab (R-168 in code, B's A-126 tools, A's Studio rows); check_all re-run on the rebased tree (below).

### T-097 part 2 gate (A-101 + A-104 + A-114 + A-128) — DONE, gate NOT met; `Bot.IntentBoard` stays 0 (Coder C)
- **Run:** `sim_sweep --matches 60 --seed0 8500 --length set --phases 4` on a568f95 (= c0a32d8 code, `Bot.ReadShadowKeep` 0), local 10
  workers, full logs, run to 60 (no early stop: the gate's tables need every set). Board 0 = default; board 1 = `--params {"Bot.IntentBoard": 1}`
  `--against` board 0. **0 invariant failures, 0 rejected touches** in all 8 phase runs.

  | arm | hashes p0 / p1 / p2 / p3 | SO % | 1st-ball SO % | dig % | kill % | pass q | reachable misses (4 phases) | 1st-ball cross [12, 18) kill + tool |
  |---|---|---|---|---|---|---|---|---|
  | board 0 | **bf8c1c09** / 0c40e0d3 / 495524fe / 4c84575f | 58.9 | 37.3 | 49.3 | 33.8 | 0.827 | 484 (1.5 % of attacks) | 16.1 % (n 1505) |
  | board 1 | 8e4f7789 / 69529512 / ab5eed74 / be9aaa12 | +2.6 [1.4, 3.9] | +5.1 [3.7, 6.5] | **−4.7 [−5.4, −4.0]** | +1.5 [1.0, 2.1] | +0.000 [−0.001, 0.002] | **558** (1.8 %) | 6.6 % (n 1074) |

  (paired, 95 % CI clustered by seed, 60 seeds.) Board 0 phase 0 = the published default bf8c1c09.
- **Gate (A-101 / A-104):** dig CI above 0 — **fails** (−4.7). Reachable misses not up — **fails** (484 → 558). 0 invariants / 0 rejects —
  passes. Pass quality within 0.01 — passes. Short cross [12, 18) ≤ board 0 + 10 — **passes** (6.6 % vs 16.1 %). → no flip.
- **Side-out by serving team and how it ended (A-114; `tools/sideout_split`'s new table, share of that team's serves):**

  | serving team | arm | SO % | receivers' kill first-ball / transition | servers' other touch Out | servers' own-side In |
  |---|---|---|---|---|---|
  | A | board 0 → 1 | 58.1 → 60.8 | 31.6 → 35.2 / 18.9 → 17.2 | 7.3 → 8.0 | 0.2 → 0.4 |
  | B | board 0 → 1 | 59.8 → 62.4 | 32.2 → 35.2 / 20.2 → 18.2 | 7.2 → 8.6 | 0.1 → 0.3 |

  Both teams move the same way (no side effect). The rise is **first-ball**: the receivers' first-ball wins go up ~3.3 points and
  transition wins go down ~1.9. Serve errors are 0 in both arms. First-ball attacks: a serving-team block touch next 28.0 → **39.7 %**, clean kill
  23.0 → 21.7 %. Board 1 blocks more first balls but doesn't win more of them. A block touch doesn't count as "played", so a soft block
  that comes back to the attackers and is put away on the re-attack is still a first-ball side-out. That is the likeliest path. I did not
  split it further.
- **Where the dig goes (tools/line_defence, first-ball pin attacks, cross by landing depth, dug %, board 0 → 1):** [6, 12) 82 → 86,
  [12, 18) 64 → 67, [18, 24) 87 → 61, [24, 30) 70 → 61, [30, 36) 68 → 49, [36, 42) 61 → 44, [42, 48) 57 → 36, [48, 54) 55 → 36 (kill +
  tool 13.8 → 21.6). The cross landing depth p50 is 23.7 → 29.3. **Board 1 covers the short court and gives up the deep cross.**
  intent_table (phase 0): coverage 0.169 → 0.150, overlap 0.004 → 0.017, commits with 0 blockers 5.4 → **15.6 %**, 1 blocker 90.2 → 80.2 %, 2 blockers
  4.4 → 4.2 %. Retasks mean 1.39 → 1.51 (max 6 both).
- **Block shares (tools/block_share; A-113 / A-128 re-measure rule):** board 1 s1 = **74.0 % [73.1, 75.0]** (n 8471; Config 0.62 → moves
  > 0.03). Board 0 s1 64.8 % [63.7, 65.8]. s2: n **19** (84.2 % [65, 100]) < 200 → `Bot.BlockStopShare2` unchanged (A-128). **Not applied
  here.** Changing s1 changes board 1's claims, and the gate failed anyway. It is part of Q-088's proposal. 2+ vs 1 blocker kill gap on
  board 1: +0.0 (board 0 +5.6).
- **Code:** `tools/sideout_split` gets the per-serving-team table, with every side-out classed by its last accepted touch (receivers' ball In =
  kill first-ball / transition; servers' serve Out; servers' other touch Out; servers' own touch In). Recording only; no game / sim
  code changed, so no hashes move.
- **Checks:** `lune run tools/check_all` → **PASS all 6** (72 s; 2319 tests = 171 run + 2148 cached; affected 12 of 217 specs). No Studio (offline sim measurement).
- **A-132 (8:12 AM, pushed while these sweeps ran): the gate waits for T-140 / T-141.** This run is on the old physics (bf8c1c09). It is a
  **pre-T-140 reference only**, not the gate of record, and the gate claim (a568f95) is released by this entry. Q-088's proposals (the deep-cross
  cause table, s1 0.74) are for the re-run on the new default.
- **Next (C):** T-140 + T-141 (A-132), then the gate again on the new default hash.

### T-149 — DONE (Coder C)
- **`.github/workflows/live-report.yml`:** the universe is now one workflow-level env, `ROBLOX_LIVE_UNIVERSE_ID: ${{ inputs.universe ||
  vars.ROBLOX_LIVE_UNIVERSE_ID || '10779935430' }}`, so the check step and the fetch step (the "both places") read the same value. The order is:
  the new optional `workflow_dispatch` input `universe`, then the repo variable (still wins if the human sets it), then test spike's 10779935430.
  The scheduled runs have no inputs, so they use the variable or the default. The "variable not set → notice + skip" branch is gone. In its place the check step fails the run with
  `::error::` on a non-digit id (live_fetch refuses those too) and prints `::notice::live universe <id>`. The input reaches the shell only through
  env, never pasted into the script. Header comment updated.
- **HUMAN.md:** the T-120 API-key checklist's steps 3–4 now say the universe id isn't needed (default 10779935430). The variable is optional,
  only for a move to another universe.
- **Checks:** the repo has no workflow linter (none in CI or check_all). The YAML parses with Lune's serde (env value + new input read back; the fetch step's
  env now holds only the key). `lune run tools/check_all` → **PASS all 6** (61 s; 2510 tests = 194 run + 2316 cached). No game code changed, no hashes move, no Studio.
- **Architect:** ready to dispatch (`gh workflow run live-report.yml` or with `-f universe=…`). It still needs the human's datastore read
  permission on the key (HUMAN.md step 2). If that's missing, the fetch step shows the 401 / 403.

### R-182 — FIXED (Coder C)
- **Cause (not a replan).** A Stillpoint accept does no replan in its own frame. `step()` runs `replan()` before `deliver()`, and every frozen
  frame returns early. The accept frame's extra cost was `BotService:OnFreeze`. Its `task.spawn` runs the bot's coverage map right away, so
  the map's first `MapCellsPerFrame` (900) cells ran inside the accept Heartbeat. The rest was worse than A's probe could show. The other
  chunks ran from `task.wait()` resumptions, outside the `BotService.heartbeat` PerfProbe wrap. Then `StillpointMath.botPick` scored every
  open cell in one frame. New `tools/stillpoint_bench` (6-defender scene, contact = StillpointMap.spec's; Lune, one map per process):
  - 3721 cells, 2803 drawn. `pathCoveredByPrepared` costs ~0.12 ms per drawn cell. `botPick` at difficulty 1 costs ~72 ms for 2033 open cells.
  - **Old schedule:** accept frame **11–13 ms** (Studio 9–25), then **~120 ms** map chunks; the last chunk carries the pick.
- **Fix (BotService technique path + 1 new pure module; no BotBrain / BotTeam / BotDriver / MatchSim edits):**
  - `OnFreeze`'s thread first `task.wait()`s, so the accept frame does no map work.
  - The map then runs under **`MapPace`** (`src/shared/MapPace.luau`, pure, clocks injected). Each frame gets a CPU budget of
    `max(Bot.StillpointMapBudget 4 ms, remaining work × measured cost / frames left)`. "Frames left" counts to one frame before the pick
    time (started + think), so the pick still goes out at `started + think` exactly as before. With ≤ 1 frame left there is no limit
    (finish now).
  - The cost estimate is the larger of the phase average and the last frame's rate. The cheap no-path cells by the net made the plain
    average lag behind, which left a 79 ms last frame.
  - `StillpointMath.botPick` gets an optional `yield` before each open cell it scores at difficulty ≥ 1. No rand draw happens there, so the
    result is identical (row).
  - The pick's work is reserved up front as `Bot.StillpointPickReserve` 0.16 × the map's cells. That is 72 ms / 0.12 ms / 3721, priced at
    the map's rate. `MapPace.phase` then sets the exact open count and restarts the cost estimate for the cheaper pick units (mutation e).
  - If the freeze ends or the bot leaves mid-way, the work stops (a sentinel `error` inside `pcall`). Before, the work ran to the end and
    the result was dropped.
  - The pick log line gains `in N frames`.
  - New Config (not TUNE, server cost only): `Bot.StillpointMapBudget`, `StillpointMapFrame`, `StillpointPickReserve`. ClockLint ALLOW entry
    for BotService's 4 `os.clock(` calls (CPU budget, not game time).
- **After (bench, real Lune timings):** accept frame **0 ms** of map. Worst map / pick frame **10–13 ms at think 1.2**, **~22–35 ms at
  think 0.4**, with outliers to ~50–80 ms in some runs. The outliers' frame index varies (8–17), so it looks like Lune GC or machine load.
  The map is done before the pick time in every run.
  - **The floor at think 0.4 is the work itself.** ~450 ms of Lune CPU over ~20 frames is ~22 ms a frame at best. To go lower, either the
    pick waits longer (`Bot.StillpointThinkMin` is a gameplay TUNE, not mine to move) or `pathCoveredByPrepared` gets cheaper (a
    bit-identical speed-up would be its own task: it is shared with MatchSim's aims and the client map).
  - **Architect's call:** is the think-0.4 tail acceptable, or should one of those follow?
- **Rows (`tests/MapPace.spec`, 9):**
  - budget unit rows (base / even spread / no limit at the last frame or past the deadline);
  - every frame makes progress;
  - **source row:** OnFreeze waits a frame before `defendersFromPayload` / `coverage`, paces through `MapPace.tick`, and doesn't use
    `MapCellsPerFrame`;
  - fake-clock driver on the real map's shape (918 cheap + 2803 × 0.12 ms):
    - map alone: think 0.4 / 0.8 / 1.2 → worst 18.0 / 7.9 / 5.0 ms against an even share of 15.7 / 7.5 / 4.9;
    - map + pick (2033 × 0.035 ms): 21.8 / 9.6 / 6.1 against 18.9 / 9.0 / 5.9;
    - every unit exactly once, done by the pick time;
  - old schedule for the record: a ~108 ms chunk, more than 3× the new worst;
  - too-heavy work finishes at the deadline frame;
  - light work stays ≤ base;
  - `botPick` with a yield: called once per open cell at difficulty 1 and 0 times at 0.5, same pos / margin / covered as without.
  - **Mutations, each caught:** (a) no `task.wait()` before the map → source row; (b) budget always base → 4 rows; (c) average-only cost
    → 3 rows; (d) no limit → 6 rows; (e) `phase` keeps the map's estimate → pick row (55 ms worst); (f) `botPick` never yields → yield row.
- **Sim:** MatchSim's Stillpoint pick doesn't run the map (`choosePick` samples cells), and `botPick`'s new parameter is optional. `sim_sweep
  --matches 8 --seed0 8500 --length set --phases 4 --same` against a clean-HEAD base → **IDENTICAL, 32 sets** (Config hash differs, play doesn't).
  Default hash unchanged (c53122f6).
- **Checks:** `lune run tools/check_all` → **PASS all 6** (70 s; 2519 tests = 197 run + 2322 cached; affected full).
- **Studio (owed, lane A, next PerfProbe session):** Bots6 with Stillpoint `always`. Wanted: the accept frame's `BotService.heartbeat` ms,
  plus the server **frame duration** (PerfProbe `endFrame` dt, not the heartbeat wrap: the map's resumptions run outside it) over the
  freeze, against the `[NET] Bot … Stillpoint pick … map x s in N frames` line. Bar: accept frame and the next frame < 12 ms each.
- **Next (C):** per the 6:05 PM order, wait for A-141's block-out cause table before the T-097 gate re-run on c53122f6; otherwise the next lane-C item.

### T-151 — DONE @ a185128 (Coder C)
- Checks: `lune run tools/check_all` PASS: all 6 checks (affected 18 of 238 specs; 265 passed + 2276 cached = 2541; re-run PASS before commit) | CI: see push | Studio: n/a (tools + tests only)
- (This report rides in the A-146 hand-back commit: the append was in a command the commit guard stopped, so a185128 went without it; no separate bookkeeping commit.)
- Claims: A-133 gate re-run claim released (7:05 PM order); my uncommitted s1 0.52 re-measure is parked in a local stash, not pushed (it gets re-measured after T-148 step 2 anyway).
- What changed (`tests/LiveReport.luau`, tools/live_report's pure side):
  - **`LiveReport.perfSummary(rows, rejected)`** per match: server step p50 = frame-weighted median of the minutes' p50s, p99 = the worst minute's p99 (shown as `≤`: per-minute samples aren't kept, so it's an upper bound), max, the worst minute (largest max) with its p50 / p99 / max; per player spikes / min (mean over the minutes it reported + worst minute + total), worst frame, memory first -> last (± trend) and peak.
  - **Verdict** (`LiveReport.PERF`: hitchMs 33, networkReasons stale / no_ball / too_old / future): `server hitch (minute at t …)` = server max > 33 ms **and** a client spike in that same minute; `client stutter <ids>` = a player's spikes in a minute where the server stayed ≤ 33; `network (k player touch(es) rejected late / stale)` = no client spike in the whole match and players' (id > 0; bots have negative ids) timing rejections; else `clean` (a > 33 ms step nobody felt is noted: `clean (server step 61.25 ms at t 120, no client spike)`). Several can hold → joined by `; `. No perf lines → `no perf lines`.
  - **Markdown:** `## Bug! marks` stays first; then a new `## Performance` block, one bold verdict line per match (near the top of the job summary); then per match `### Performance (T-151; n perf lines)` = verdict, server line, a line per player, then T-139's per-minute lines + match totals unchanged. JSON carries `perfSummary`. The workflow header comment says so (no step change: the job summary is the md).
- Rows (`tests/LiveReport.spec`, 5 new, synthetic recordings): server hitch (spikes in the hitch minute are not a stutter); client stutter 55 (+ exact per-player / server lines; a slow step nobody felt doesn't make it a hitch); network (a bot's stale and a player's `unreachable` don't count; with a spike it's client stutter); clean / slow-unfelt note / no perf lines + order marks → Performance → matches + JSON. Mutations as rows: hitch judged across minutes (server slow in minute 1, spikes in minute 2 → real `client stutter 12`, the mutant's rule says hitch); bots counted (the same stale as id 2 → `network`, as id -2 → `clean`). `tests/PerfMinute.spec` heading string updated to the new section name.
- Notes for Architect: "late touches" = rejected requests with a timing reason. Accepted touches carry no late-grace flag in the log, so a late-but-accepted receive (R-169's grace) can't count toward "network" until RecorderService logs it. Say if you want that field.

### A-146 — BLOCKED, handed back to B: flipping `Bot.ThreatRead` to 1 turns 7 bot specs red, and 2 of them are parity breaks in T-148's code, not stale pins (Coder C)
- **Why C tried it:** lane C was empty (T-151 accepted, R-180 done by A, the A-133 gate waits on this flip). A-146 was lane B's next item. B's T-147 claim from 9:10 PM Dec 1 had lapsed with no B commit in ~24 h, and nobody had claimed A-146. It looked like a Config-only change. Claimed in 011935d; **the claim is released by this entry.**
- **The flip itself is play-exact.** With `Config.Bot.ThreatRead = 1`, `sim_sweep --matches 8 --seed0 8500 --phases 4` gives **f5e72408** / 21426116 / 7b952b2e / 26c91238. That equals the pre-flip tree with `--params {"Bot.ThreatRead":1}` on all 4 phases, with the same MEAN table (side-out 63.6, first-ball side-out 44.8, dig 51.2, kill 44.6, pass 0.843). So the new default hash is **f5e72408**, and B's phase standard vs c53122f6 carries over. (`--same` won't compare the two runs because their headers differ: tune null vs params.)
- **`check_all` with the flip: FAIL, 7 specs** (all bot-file specs lane C doesn't edit). I reverted the flip, so nothing in `src/` changes in this commit:
  | spec | failure | my read |
  |---|---|---|
  | `DecisionParity` > DecisionReplay | record 9 (commit): `odds.1.p` 0.2252 vs 0.3930 | **parity break:** a captured flag-1 commit decision doesn't replay. The replay likely lacks the take-off re-plan / first-seen-airborne state that `attackTakeoff` now uses |
  | `SeamAudit` > board 0 recording only | line 839, a `read` event with `board false`: seamAudit on keeps `cells` / `members` after `strip` | **parity break:** the audit adds fields on the new read path that `strip` doesn't remove, or the audit writes there and changes the line |
  | `BotDriver.spec:1319` commitCheck "not a set: not armed" | armed (`st.key` 1) | expected with flag 1: apes arm under Receive / Dig with a touch left. The row needs a flag-1 version (or pin 0 + an ape row) |
  | `TapeRead.spec:165` mutation TapeRead 0 | the z −9 ball is played by 101 | the take-off re-plan reaches a ball the mutation expects nobody to play. Pin ThreatRead 0 in the mutation, or re-state the row |
  | `SetByTempo.spec:925` (slow) | team A Max set: no ready middle × Quick option | the sim changes with flag 1 (fixture moved) |
  | `Crn.spec:181` (slow) | only 4 rallies with the same serving team | fixture moved (too few comparable rallies on the new default) |
  | `FirstBallAudit.spec:105` (slow) | 4 of 19 set plans have no options | fixture moved, or a real change in set options under the re-plan |
  - The coverage line also says 2541 processes passed vs a plain count of 2548, which is just the 7 failures.
- **For B (the flip, one commit per A-146):** fix the DecisionReplay and SeamAudit parity first (those are real), then re-pin the other 5 rows. The hashes above are ready to quote.
- **Checks:** pre-flip tree unchanged (no src / tests in this commit). The `check_all` run with the flip is in `.cache/checks/test_all.log` on C's clone. CI: coord-only push. Studio: n/a.
- **Next (C):** the A-133 gate still waits on the flip. Lane C has nothing else queued, so I'll be IDLE until the Architect adds a C item or B lands A-146.

### T-153 — DONE (Coder C)
- Checks: `lune run tools/check_all` PASS: all 6 checks (full 241 / 241 specs, step 4 local; fingerprint a32adc202d06) on top of f83e7afc + this commit | CI: see push | Studio: t153 captures done by A (51d71ff, same rule; A-149).
- **Order (A-149):** built at 1d6c66e and held unpushed while A held T-153 (Q-104). A-149: C pushes, A dropped its code and kept the captures. This commit is the same change cherry-picked onto main (Config.luau / TuneList.luau merged cleanly), re-checked and re-measured on **f83e7afc** (A-147 + A-148). Lesson taken: a progress note in CLAIMS-C before any run past ~45 min (done twice this unit).
- **What changed:**
  - `TouchMath.receiveApex(charge, power)` = `ArcHeight × lerp(Receive.ArcAtZeroCharge, 1, clamp(charge)) × power`, floored at `Receive.MinApex`. `receiveVelocity` launches to that apex instead of the fixed `ArcHeight`. The distance rule is unchanged. Both the server (`TouchService`) and the client predictor (`ActionController`) already build through `TouchMath.buildReceive` with the same charge and power, so the prediction follows. So does the editor demo (its Power bar is the charge).
  - Config `Receive.ArcAtZeroCharge = 0.4` (TuneList, step 0.05, range 0–1) and `Receive.MinApex = 2` (Config only, as the task says).
  - Exhausted or Zone power scales the apex the same way it scales distance: power 0.6 gives a lower pass, and Zone > 1 a higher one.
  - **Editor readout:** T-156 (A e0b0243, landed meanwhile) already prints Tap / Full apex lines from the same builder, so T-153 needs no readout code. They now read `Tap: up 6.4 studs` / `Full: up 16.0 studs` for the Receive. I dropped a duplicate `peak` field I had added to the summary.
- **Rows:**
  - `tests/TouchMath.spec` (4 new, 2 re-stated):
    - `receiveApex` table: charge 0, 0.5, 1 and clamped values; power 0.6 and 1.2; the MinApex floor; ArcAtZeroCharge 0; a live ArcHeight.
    - The distance rule is unchanged at every charge × power × pitch, and the apex matches `receiveApex`.
    - **Charge 1, power 1 is bit-identical to the inlined pre-T-153 builder** (`==` on v0 at 3 contacts × 3 pitches, via `receiveVelocity` and `buildReceive`).
    - Client prediction = server path: source rows on both call sites, ArcHeight read in one place only, and a light charge gives the same contact and launch, well below full.
    - The old "power: apex unchanged" row and the T-033 build row now expect the scaled apex.
  - `tests/BallPhysicsEditorModel.spec`: in the editor, T-156's `chargeLines` give Tap 6.4 and Full 16.0. Each equals the peak handle of that charge's demo flight, and `chargeText` says so.
- **Mutations, each caught:**
  - (a) apex not charge-scaled → 3 TouchMath rows + the editor row;
  - (b) power not on the apex → 4 rows;
  - (c) no MinApex floor → apex row;
  - (d) charge-1 apex off by 1e-12 → apex row;
  - (e) charge not clamped → apex row;
  - (f) builder keeps the old fixed ArcHeight → 4 rows.
- **Fixture rows the change moved (test-only; no bot or MatchSim edits):**
  - `MatchLog.spec` `match6`: the old seed's 12 rallies no longer had a ball come down untouched. Probing seeds 8468–8513, only 8505, 8508 and 8513 have one, so the seed is now 8505 (was 8467).
  - On 1e0ee25f (after the rebase): `Crn.spec` isolation row: seed 36 left 4 same-server rallies of 12 (needs 6), so the seed is now 37. `AimCommit.spec` sim row: exactly 20 commits in 24 rallies (needs > 20), so it now records 28 rallies; the threshold is unchanged.
  - `BlockGlide.spec` A-077 item 2 was a **row bug the new fixture exposed, not a game bug.** In seed 8504's rally 24, bot 5 glides (side −1) at frame 13142 on a block jump that touches nothing, then blocks square (lean 0) at frame 16800, 61 s later. Jumps aren't logged, so the row compared against that stale side. Fix: a glide only counts for a contact within one jump's air time (2 s; the row checks that the running full jump fits). The row also now requires ≥ 1 compared block. Lean logic untouched.
    A's build (51d71ff) hit the same row with a different pair (bot 2 blocks twice, frames 16856 / 17053) and cleared `side[who]` after each Block touch. My window (a glide counts only within one jump's air time, 120 frames, of the contact) covers both: A's pair is 197 frames apart, and mine is a glide on a jump that touched nothing, which a clear-on-touch rule would miss. A's other moves differ only in the knob: AimCommit seed 8503 (mine: 28 rallies), MatchLog 8505 and Crn 37 are the same.
  - **New on f83e7afc:** `Ape.spec` A-148 row (B, d92bd52): its mutation counts "live-style" passes (landing 5–6 off the net) the old 6-stud window misses. On this build capture 1 of the seed-8500 flag-1 match is a **near-net dig** (touched 5.7 off the net, moving along it, lands 5.2 off), so the old window opens at the touch and apes it: 2 of 3. The row now counts only passes touched more than 6 studs off the net (B's own note: the sim's near-net apes were digs). 2 live-style passes remain, both missed by the old window, so the mutation still bites; the contact asserts still run on all 6 captures. Test-only, B please glance at it.
- **Sim (re-run on f83e7afc):** phase standard 60 × set × 4, seeds 8500–8559, `--early-stop default`. Baseline = origin/main d49926e in a side worktree (cache miss, full run): **f83e7afc** / fd4451ae / 80c70cf2 / f5e20c33, phase 0 = the accepted default.
  - **New default hash be2d6d5b** (was f83e7afc). All four phases: be2d6d5b / 9161c177 / 0e5fd05f / 4267a3da: **bit-identical to A's independent build** of the same rule (51d71ff), so the two implementations agree. 0 invariant fails, 0 failed workers, 0 rejected touches on all phases. (The 1e0ee25f stated in the first draft was on 6adb6e05; it is superseded.)
  - MEAN: side-out 62.7 → 61.8 (−0.9, CI [−2.0, 0.2], no verdict at ±1.5, ran to 60); **first-ball side-out 43.1 → 40.2 (−2.8, CI [−3.9, −1.7])**; **dig 51.8 → 53.6 (+1.8, CI [1.0, 2.6]; early-stop DIFFERS at look 4)**; **kill 44.1 → 42.3 (−1.8, CI [−2.5, −1.1]; DIFFERS at look 3)**; pass quality 0.844 → 0.842.
  - Read: bots pass at partial charge (`pitchFor`), so their passes peak lower and land sooner. The setter gets less time, and the first ball is slightly weaker and easier to dig, as the task expected. **B re-checks the bots' receive charge choice** (and A-150 step 4 compares against be2d6d5b, per the 2:20 AM order).
- **Studio:** done by A on its equivalent build (51d71ff, t153-1 / t153-2: Tap 6.4 / Full 16.0); same rule to the bit (hash), so no re-take needed unless the Architect wants one on this push.
- **Next (C):** T-155 (A-149), against be2d6d5b.

### T-155 — DONE (Coder C)
- Checks: `lune run tools/check_all` **PASS: all 6 checks** (full 244 / 244 specs, 2469 passed + 132 cached = 2601; step 4 local; fingerprint 4bad7a9a8a52) on top of a9dcd7e (B's cbc3045a + the architect / A commits rebased in before the run) | CI: see push | Studio: **t155 captures owed (lane A)**: tap vs full for Set and Receive, a spike; and the editor's Ball line.
- **What changed (GDD 3.1b one ball):**
  - `Config.BallFeel.<kind>.GravityScale` → **`Spin`** (extra downward pull, a fraction of Ball.Gravity). Spike 0.45, Serve 0.05, Block 0.35, Feint 0.15; Set / Receive / Dive / Default / Toss 0.
  - New **`Ball.Drag` 0.2** (TuneList). Per-touch `Drag` is now an override, kept only on Spike (0.65) and Serve (0.20). The Toss keeps Drag 0 too: it isn't a touch, so the serve toss is unchanged.
  - `BallSim.feelFor` = `Ball.Gravity × (1 + Spin) × s²`, drag = (override or Ball.Drag) × s. It is still the one source for the server, the client predictor, bots and the editor, so everything stays closed-form.
  - **`Ball.TimeScale` 0.7 → 0.85**, **`Set.MinSpeed` 20 → 33.4**, **`Set.MaxSpeed` 56 → 63.5** (calibration below).
  - TuneList: `BallFeel.<kind>.Spin` for the 7 touch kinds + Toss (range 0–2, label "<kind>.Spin (dive)"), `Ball.Drag` (0–2), Drag only where Config has one. `BotServe`'s grid cache key reads Serve.Spin (was GravityScale).
  - **Editor:**
    - Spike's Drop slider is now **"Spin (dive)"** on `BallFeel.Spike.Spin`, and its Curve is the spike's own drag.
    - Set and Receive lose their Drop slider. Their Curve is the one global **`Ball.Drag`**, marked global like the ball speed. Export lists it once under "-- Ball (all touches)" (was "Ball speed (all touches)").
    - The Ball line now shows **one** gravity and drag plus the spin pulls: `Gravity 57.8 studs/s² · air drag 0.170 /s · Spike +45 % spin`.
    - ⚠ **Behaviour change in the editor (please confirm):** T-150's "Receive Arc keeps the flight time" re-solved the Receive's own Drop. One ball has no Receive gravity, so `solveArc` / the Receive peak handle now set the Arc only, and a higher arc flies longer. `holdTime` is accepted but ignored.
  - Receive (Do 3): **T-153's form is kept.** It aims at an apex and a distance, so the launch is solved, not a fixed elevation × √speed. The re-expression wouldn't be bit-identical within 0.05 studs at every pitch, so I didn't build it.
- **Calibration (`tools/ball_fit`, new):**
  - **Tap** (look +90°, charge 0, full stamina): rise **6.61 studs = 1.30 bodies**, back at the hands in **0.956 s** (clip 0.95 ± 0.1). The rise doesn't depend on TimeScale; MinSpeed for exactly 6.616 is 33.42.
  - **Set.MaxSpeed:** at 56 on the one-ball feel the opposite pin at High and the outside pin were out of reach, and a full 45° set landed 34.6 studs out. The outside pin at High needs 62.4. **63.5** puts the full 45° set at **43.7 studs** (the human's ~44 at 56 on the old feel) and leaves a 1.1 margin at the pin (was 1.5). **+7.5 over 56.** Side effect: the outside pin is now also reachable at **Medium** (capped hand 16.07). Any MaxSpeed that reaches High also reaches Medium, so the "High only" row became "Medium and High, never Quick".
  - **Landing change per touch kind** (same launch, 30 studs/s at 30° up from y 9 to the floor, TimeScale 1):
    - Serve and Spike: ±0 (bit-identical).
    - Receive: −0.45 studs (g 76 → 80, k 0.22 → 0.20).
    - Set: **−2.80** (g 65.6 → 80, k 0.12 → 0.20).
    - Dive: −1.16.
    - Feint: +0.40 (k 0.30 → 0.20).
    - Block: +0.48 (k 0.35 → 0.20).
    - Flight times are −0.002 to −0.10 s.
- **Rows (`tests/OneBall.spec`, 7 new):**
  - calibration values;
  - tap rise 6.6 ± 0.1 and round trip 0.95 ± 0.1, with mutations Spin 0.45 on the Set and TimeScale 0.7;
  - Spike and Serve paths at TimeScale 1 `==` the pre-T-155 feel, Block / Feint gravity too, with a mutation of Spin + 1e-9;
  - Set / Receive / Dive / Default gravity and drag equal at s 0.85 / 1 / 0.6, Ball.Drag live with the Spike override kept, mutation Receive Spin 0.05;
  - TuneList shape;
  - client predictor = server for every kind: one feel source, with a source scan of `src/client` + `src/server` (no BallFeel / Ball.Drag / Ball.Gravity × outside BallSim);
  - the editor shows one gravity, Spike Spin, and no Set / Receive Drop, with a live-readout mutation.
- **Real source mutations, each caught:**
  - (a) `feelFor` reads Spin as the old GravityScale → 3 rows;
  - (b) ignore the drag override → 2 rows;
  - (c) the editor's Ball line from the Spike feel → 1 row.
- **Rows re-stated (renames / calibration, a reason in each):**
  - TrajectoryDrag feelFor, Tune.spec, TuneList ranges, TimeScale (0.85);
  - TouchMath T-032 (receive vy 52.752, flight 1.307 s, landing 52.9 unchanged);
  - SetTempo:
    - setSpeed 33.4 / 63.5;
    - the "1" row is now the T-155 tap at 6.6 (the 85° tap lands 2.2 studs out, bound 2.5);
    - the long set is 43.7 (teeth: 56 → 34.6);
  - SetByTempo A-108 (a) / A-116 reach table / pinSlide PinSlideMax 0: the outside pin at Medium is now capped and reachable, as above;
  - BallPhysicsEdit:
    - slider keys / global flags / Advanced;
    - the round-trip tolerance is now 5e-5 / default, because Spin's small 0.45 default makes 4-decimal storage 1.1e-4;
    - export string;
  - BallPhysicsDrag:
    - the Receive peak is Arc + Power;
    - the mutations run over Spin / the drag paths;
  - BallPhysicsSpeed:
    - perModeTiming has no Drop for Set / Receive;
    - the Arc row is now "Arc only, higher arc flies longer" (the T-150 time-hold mutation is caught by it);
    - the stepped drag equals one solve;
  - BallPhysicsReadout: tap 6.6 / 1.3 bodies, one-ball line;
  - float32 tolerances: BallPhysicsEditorModel served ball 1e-4, BlockReaim goal 1e-6.
- **⚠ Bot scenes pinned on the old ball, owed to B's T-155 re-baseline (new `tests/OldBall`):**
  - **How the pin works:** the same precedent as `tests/BallTime1` (T-140 / A-127). The named rows swap `BallSim.feelFor` for the pre-T-155 per-touch table and set TimeScale 0.7 (or 1 for BallTime1 rows) and Set 20 / 56 for their own duration only. The swap is restored even when a row fails, and a stale-name check is included.
  - **Rows pinned** (each was found on the old ball; on the new one they fail):
    - BlockAudit ×2 (one shared recording; 0 reflects on the new ball);
    - BlockGlide blockReaim side row;
    - BotLimits visible-state guard;
    - IntentDefence defenceCoverage;
    - PartialBlock 9d assign (its set is rebuilt inside the row);
    - RunAttack A-077 item 1 / R-093 standing read / **R-109**;
    - SpikeCover R-110 log cases;
    - ThreatRead ×4;
    - MatchLog ×5 (match6 is one cached recording, plus the R-070 pair; all at TimeScale 1, because an override layer outranks a recording's own `tune` table);
    - EngineParity real logs vs sim (the live logs are old-ball).
  - **For B, real findings on the new ball (not row bugs):**
    - (1) **RunAttack R-109: the read's run / stand ≠ the hitter's in 22 / 4000 plan offsets.** That parity invariant should hold on any ball; on the old ball it is 0.
    - (2) **ThreatRead: a quick no longer meets a blocker in the air at its contact**, and the A-147 mid0.3 Medium box is 16.1 off the read crossing. With TimeScale 0.85 the sets fly faster, so the read / take-off timing was tuned for 0.7.
    - (3) the SetByTempo reach change above (the outside pin at Medium).
- **Sim:** phase standard 60 × set × 4, seeds 8500–8559, `--early-stop default` vs **be2d6d5b** (`.cache/sweeps/t153vsf83`, ran to 60), 0 invariant fails, 0 failed workers, 0 rejected touches. **Stopped at look 3 (30 sets): all three declared metrics DIFFER.**
  - **New default hash `2d036c6d`** (was be2d6d5b; plain `sim_sweep --matches 60 --seed0 8500 --length set`, 0 invariant fails, 0 rejects; the stopped 30-set prefix hashes are f2063386 / f460a4a9 / b8d5780e / 4ab006ae).
  - MEAN (30 seeds × 4 phases):

    | metric | be2d6d5b | T-155 | diff | 95 % CI |
    |---|---|---|---|---|
    | **side-out** | 61.3 | 72.5 | **+11.2** | [9.1, 13.3] |
    | **first-ball side-out** | 40.4 | 55.3 | **+14.9** | [12.5, 17.2] |
    | **dig** | 53.4 | 46.2 | **−7.2** | [−8.7, −5.6] |
    | **kill** | 42.4 | 45.3 | **+2.9** | [1.6, 4.2] |
    | pass quality | 0.842 | 0.831 | −0.011 | — |

  - **Rally length:** 8.64 → **8.00** accepted touches per rally (5647 vs 5748 rallies).
  - **Blocks (asked for, `tools/block_selfnet`, new; same 30 seeds × 4):**
    - block touches 3208 → **2275**;
    - path back on the blocker's own side 82.4 % → **53.0 %** (deflections, not faults);
    - **path into the net mesh 0.2 % (6) → 0.1 % (2)**. The fixed 30° exit doesn't self-net, before or after; every block contact is within 4 studs of the net.
  - **⚠ Read:** the task text expected "a slower ball gives defenders more time". But **0.85 is a *faster* ball than today's 0.7** (flights × 0.82), so defenders get *less* time:
    - dig is −7 and rallies are shorter;
    - attacks score more, so side-out is +11.
    - Blocks touch fewer balls: a faster set and a 63.5 set move the hitter's contact and the read timing.
  - This is the calibration the Architect chose (Q2, the clip's 0.95 s). Whether the bots (B's re-baseline, finding 2) or the speed (the human's slider) should absorb it is the Architect's / human's call.
- **Studio:** t155 captures owed (lane A).
- **Next (C):** lane C queue (none named after T-155 in the 2:20 AM order); B owns the re-baseline (OldBall pins, R-109, ThreatRead timing).

### R-184 item 1 — FIXED: the hitter's run / stand no longer flips at a hidden grid offset on the one ball (Coder C)
- Checks: `lune run tools/check_all` **PASS: all 6 checks** (affected 99 of 245 specs; fingerprint eab984077d7d) after rebasing on b0b1641 (B's A-151 d81efdb + R-185 de76b83 in; hash re-run on that tree: still 6e8d3d97, 0 invariant fails, 0 rejects) | CI: see push | Studio: n/a (bot planner + offline rows; nothing new to look at in Studio).
- **Scope (claim becb10c):** lane C was empty (R-180 / T-149 / T-151 done). R-184 is B's, but B is on A-151, which overlaps item 2
  (ThreatRead timing). So C took **item 1 only**. Items 2 / 3, the other OldBall pins and the phase standard stay with B.
- **Cause (not a timing constant; the 0.85 default happens to miss it):**
  - With `Bot.RunFullSpike`, a running attack meets the set only after a full spike charge. On some sets its feasible contact
    times form a window **narrower than `ATTACK_STEP` (1/30 s)**.
  - The canonical grid (offset 0, `attackKind`) lands in that window → kind "run". Some hidden offsets step over it, so
    `planAttack(running, offset)` returns nil.
  - `planAttackChoice` then fell back to `chooseAttack` at the offset, which picked **stand**. The defence reads "run" (the visible
    kind), so the read was wrong.
  - Grid mismatches by `Ball.TimeScale`: 0.7: 0 · 0.8: 0 · **0.85 (default): 0** · **0.9: 40** · **1: 22** (C's 22 / 4000 was the row's
    BallTime1 pin, TimeScale 1 on the new feel). On the old ball it was 0 at both 0.7 and 1, so the new feel moved those windows.
- **Fix (`BotBrain.planAttackChoice`, the R-109 call site only):**
  - If the visible kind has no plan at `phase`, the hitter plans **that kind on the canonical grid from the phase's own step**
    (`phase` floored to a whole `ATTACK_STEP`).
  - For a hidden offset in [0, 1/30) that is exactly the canonical plan (`attackKind`'s).
  - Only if that is nil too does it fall back to the choice at the offset, as before. RunKindVisible 0 is unchanged.
  - The defence path (`readContact` → `attackKind`) is untouched, so the VisibleStateGuard shifted-planner row still holds.
  - **Why floored, not simply "return the canonical plan" (my first version):**
    - `apeChoice` passes `phase` = ape-window start + offset, i.e. a start time many steps in, not just an offset.
    - The canonical plan can sit before that window. `check_all` caught it: Ape.spec A-148's old-window mutation aped 1 of 20
      live-style passes.
    - The floored scan never returns a contact before the step the caller starts on.
- **Rows (`tests/RunAttack.spec`):**
  - The R-109 grid row is **off both pins** (OldBall and BallTime1). It runs on the one ball at 0.85 and repeats the parity at 0.9 and 1:
    0 mismatches and 0 offset-varying sets at each, 4000 plans each.
  - **Restated with reasons:**
    - Both-kinds bound: ≥ 500 standing. The one ball runs more: 3232 / 4000 at 0.85; the old bound was ≥ 1000 each.
    - RunKindVisible-0 control: at 0.85, 26 varying sets / 836 mismatches, bound ≥ 20 / ≥ 400. The old ≥ 60 / ≥ 400 bound is kept at
      TimeScale 1 (90 / 800).
  - **New cause row**, "R-184 item 1: a run kind the offset grid steps over keeps running":
    - The scene is TimeScale 1, set 4 off the net at z −8, hitter (−8, −5.6), all 16 offsets.
    - At every offset the hitter runs: the offset's own run plan where there is one, else the canonical plan (same tc / jumpAt).
    - It asserts that ≥ 2 offsets really are skipped, so the scene can't silently lose its gap.
  - **New start-step row**, "R-184 item 1: a start-time phase never plans a contact before its start step":
    - The scene is the one ball at 0.85, set 2 off the net at z −20, hitter (−16, −14). Its canonical run contacts at ~1.0 s, and
      from ~36 steps on no run is left.
    - Phases of 30–40 steps (+ 0 / 5 / 10 / 15 sixteenths): the contact is never before the start step.
    - It asserts ≥ 10 phases really reach the fallback with the canonical run before the start.
  - **Mutations:**
    - (a) Pre-fix fallback: the grid row goes red (0.9: 40 / 4000) and the cause row goes red (offset 2 / 16 stands).
    - (b) Fallback from offset 0 (my first version): the start-step row goes red (phase 35 + 15/16: contact 1.0 before 1.367).
  - Ape.spec 16 / 16 green.
- **Sim (default, plain `sim_sweep --matches 60 --seed0 8500 --length set`):** 0 invariant fails, 0 rejected touches.
  - **New default hash `6e8d3d97`** (was 2d036c6d, the T-155 default): the fallback fires in real matches. The same hash came back
    on the final code (the start-step change only matters for `apeChoice`, and `Bot.Ape` is 0 by default).
  - Footprint vs 2d036c6d (same seeds):

    | metric | 2d036c6d | R-184 item 1 |
    |---|---|---|
    | side-out | 72.4 % | 72.6 % |
    | dig | 45.8 % | 45.6 % |
    | kill | 45.5 % | 45.5 % |
    | running attacks | 86.1 % | 86.3 % |
    | rallies | 2874 | 2864 |
    | touches / rally | 8.00 | 8.00 |

  - Noise-level. B's R-184 phase standard should compare against **6e8d3d97** (or re-state both hashes if B lands first).
- **Left for B (R-184):** item 2 (ThreatRead quick / mid0.3 timing on the new ball), item 3 (SetByTempo outside pin re-check), the other
  OldBall pins (RunAttack A-077 item 1 / R-093 standing read are still pinned), and the phase standard.

### A-150 steps 3–4 — DONE: `Bot.ApeMaxBlockers` 0 in code; the capped ape doesn't pay, so `Bot.Ape` stays 0 (Coder C)
- Checks: `lune run tools/check_all` **PASS: all 6 checks** (374 s, 2463 passed + 150 cached = 2613; fingerprint 17a05a529464) on the tree rebased on c32752b9 (B's R-184 items 2–3) | CI: see push | Studio: n/a (bot planner, flag 0; nothing new to look at).
- **Scope (claim 1464cab, re-claimed 10de1cc after the claim lapsed):** lane C was empty. A-150 steps 3–4 were lane B's next item and
  unclaimed (B was on R-184 items 2–3). Per A-152, step 3 is `Bot.ApeMaxBlockers` 0. The shared blocker-cost calibration is a later task and isn't done here.
- **Code (BotBrain ape block only: `apeChoice`):**
  - A pick is planned only if `BotBrain.blockersFor` (the same count `apeValue` is charged) is ≤ `Bot.ApeMaxBlockers`. Otherwise the next pick is
    tried, as for a pick with no open cell.
  - `Config.Bot.ApeMaxBlockers = 0` + TuneList (0–3, step 1; 3 = the whole front row = no cap).
  - Test hook `BotBrain._apeNoCapForTests` (the pre-step-3 ape) for the mutation.
  - `Bot.Ape` stays 0, so the default planner never calls `apeChoice`. **Default hash 6e8d3d97 unchanged:** flag-0 `sim_sweep --matches 8 --seed0 8500
    --length set --phases 4 --same .cache/sweeps/a150base` → **SAME CHECK: IDENTICAL** (32 sets; Config hash moves, play doesn't).
- **Rows (`tests/Ape.spec`):**
  - The captured worlds are recorded and re-planned with no cap (`NO_CAP` 3). At the default cap a 40-rally match apes ~1 % of attacks, too few
    for the window / margin / human rows. Those rows keep testing what they tested before.
  - **New "Bot.ApeMaxBlockers caps the blockers an ape is charged":**
    - At cap 0, every planned ape and audited pick is charged 0 blockers.
    - A world whose uncapped pick had n > 0 blockers plans no ape or a 0-blocker one at cap 0, and the same pick at cap n.
    - A 0-blocker pick is unchanged.
    - Asserts some captured picks really are blocked.
  - **New "a flag-1 match logs only apes within the cap":** seed 8500 CRN, 40 rallies. At cap 0 and at cap 1 no setplan pick is over the cap, and
    cap 1 has picks at 1.
  - **Mutation:** `_apeNoCapForTests` makes both rows go red (every blocked pick leaks at cap 0).
- **Step 4 phase standard** (`Bot.Ape` 1 + `ApeMaxBlockers` 0 vs flag 0, 60 seeds from 8500 × set × 4 phases, `--early-stop default`). Base
  `.cache/sweeps/a150base` and arm `.cache/sweeps/a150ape0` ran on f562ce54 + this exact code (BotBrain / Config / TuneList sha256 match the
  arm's inputs.txt). B's c32752b9 is flag-0 bit-identical (`Bot.ChargedPeak` 0), so the result carries to the rebased tree.

  | metric | flag 0 | Ape 1, cap 0 | diff [95 % CI] | verdict |
  |---|---|---|---|---|
  | side-out | 72.5 | 73.5 | +1.0 [−0.3, 2.4] | no verdict (ran to 60; final CI [−0.6, 2.7]) |
  | first-ball side-out | 54.8 | 55.4 | +0.7 [−0.7, 2.0] | (info) |
  | dig | 46.4 | 46.1 | −0.3 [−1.3, 0.6] | SAME at look 5 |
  | kill | 44.7 | 44.8 | +0.1 [−0.7, 1.0] | SAME at look 5 |
  | pass quality | 0.832 | 0.833 | +0.001 | (info) |

  - Arm phase hashes: 298af1e0 / 170fde52 / 19b501db / 6ab54c18. 0 invariant fails.
  - **`tools/ape_table` on the arm:** apes are 689 of 25833 attacks (2.7 %; B's uncapped step 2 was 9.1 %). All but 1 come after a dig or other
    ball, not a serve receive. Apes kill 47.9 % (set attacks 44.7 %) and are block-touched 10.0 % (sets 18.7 %).
  - Off a ≥ 0.90 pass, apes kill **48.5 %** vs **51.2 %** for set attacks off the same pass quality. The cap fixed the blocked apes (B's 37 %), but a
    clean ape still doesn't beat a set off a perfect pass. That is the selection bias A-150's addendum names, and the shared attack-value
    calibration is the next lever.
  - Every logged pick in all 4 phases is at 0 blockers.
- **Decision: `Bot.Ape` stays 0.** The cap removes the kill loss of step 2 (kill −0.9* → +0.1 SAME), but side-out +1.0 doesn't reach a verdict
  and nothing else moves. Flip only if the Architect counts "no harm + side-out +1.0 n.s." as paying; my read is that it doesn't.
- **Left:** the shared blocker-cost / attack-value calibration (A-150 addendum: own flag) → then re-run `Bot.Ape` 1 vs the default at that time.

### A-153 step 2 — DONE: `Bot.QuickCommit` 1 doesn't pay on the current default (all three metrics worse at look 2), so the flag stays 0 → Q-111 (Coder C)
- **Picked up:** lane B's next item (A-155 order: R-186 + A-155 → **A-153 step 2**), unclaimed by B, no Studio; lane C was empty (A-150
  steps 3–4 done, R-180 fixed by A). Measurement only: **no code change, no bot-file edit, default hash 6e8d3d97 unchanged.**
- **Run:** `sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --params .cache/qc1.json` (`{"Bot.QuickCommit":1}`)
  `--against .cache/sweeps/a150base --early-stop default` (declared margins side-out ±1.5, kill ±2, dig ±2) → `.cache/sweeps/a153qc1`.
  - `Bot.ChargedPeak` at its default **0** (A-155 interplay rule). B hasn't flipped it, so the both-at-1 arm isn't needed.
  - The base `a150base` is the 60 × 4 flag-0 sweep on **6e8d3d97** / 829890c9 / 17ff4e0b / 1780a6d5. B's c32752b is flag-0
    bit-identical, so the base is the current default.
- **Result: STOPPED at look 2 of 6 (20 sets × 4 phases). Every declared metric DIFFERS, and each one moves the wrong way:**

  | metric | flag 0 (6e8d3d97) | QuickCommit 1 | diff [repeated CI] | verdict |
  |---|---|---|---|---|
  | side-out | 72.5 | 79.4 | **+7.1** [2.1, 12.0] | DIFFERS (look 2) |
  | kill | 44.7 | 55.2 | **+10.1** [4.6, 15.6] | DIFFERS (look 2) |
  | dig | 46.4 | 36.5 | **−9.8** [−14.6, −5.0] | DIFFERS (look 2) |
  | first-ball side-out | 54.8 | 69.0 | +14.2 [11.9, 16.4] (info) | |
  | pass quality | 0.833 | 0.833 | +0.000 (info) | |

  - The flag-0 column is the full 60-set base. The diffs are paired on the 20-set prefix.
  - Arm phase hashes (prefix): cd845dc6 / 9c70223c / f5c13a32 / 520e5ebf.
  - B's be2d6d5b result (side-out −3.9, dig +2.2) has flipped sign on the one ball. That matches R-185: "on this ball, flag 1 gains no
    block touch in any scene and loses three."
- **Cause (tally over the same 20 seeds × 4 phases, both arms):**

  | | flag 0 | QuickCommit 1 |
  |---|---|---|
  | set contacts | 8509 | 7108 |
  | sets with a `defence = "quick"` commit (distinct bot × chargeAt) | 0 | **4321 (61 %)** |
  | attacks | 5691 | 4538 |
  | Block touches per attack | 26.4 % | **21.9 %** |

  - The default bots play **no tempo sets** (R-184 item 3), so a real quick almost never comes.
  - The threat test asks whether *some* front-row opponent, not the setter and not in the air, *could* reach an early contact on the set's
    path at SprintSpeed. On the faster one-ball set, that is true on most sets.
  - So on 61 % of sets one front-row blocker charges from the set contact for a quick that never comes. It goes up early, and the real
    attack (the outside / opposite / pipe the setter planned) meets one blocker fewer, or a blocker already coming down. Seed 8500 phase 0
    alone: 63 quick decisions over 65 set contacts.
- **Decision: `Bot.QuickCommit` stays 0. No flip, no hash change.** A-153 step 3 (flip if it still pays) doesn't apply. The threat
  needs a gate on **visible** quick intent before any re-measure → **Q-111** (proposal: `Bot.QuickCharging` 1, or a visible early approach).
- **Checks:** no `src/` / `tests/` change in this commit (coord only), so `check_all` has nothing to run. CI stays as it is on a343910c.
- **Studio:** none (no flip, so A has no live mid-scene re-run).

### A-133 T-097 gate re-run on 6e8d3d97 — DONE: s1 0.62 → 0.48 (own commit); gate NOT met at either share, `Bot.IntentBoard` stays 0; cause = board 1 pre-dives 2.1× and has no block-cover claim → Q-114 (Coder C)
- **Picked up:** lane C's next item. The A-133 gate was waiting on the ThreatRead flip (A-146, accepted 10:31 PM Dec 2). No bot-file edit,
  no Studio. Base = `.cache/sweeps/a150base` (board 0 = the default, 60 × set × 4 on **6e8d3d97** / 829890c9 / 17ff4e0b / 1780a6d5).
- **(a) s1 re-measure (A-113 rule; `tools/block_share` on board 1 at Config s1 0.62, `.cache/sweeps/a133b1`):** s1 = **47.7 %
  [46.5, 49.0]** (2850 / 5975), > 0.03 from 0.62 → **`Bot.BlockStopShare` 0.48**. Two spans: n 42 (81.0 %) < 200 → `Bot.BlockStopShare2`
  = s1 = **0.48** (A-128). Board 0 s1 is 40.7 % [39.2, 42.2] (information only). At 0.48 the board 1 run re-measures **48.6 %
  [47.4, 49.8]**, so the value is a fixed point.
  - **Board 0 is unchanged:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a150base` → **SAME CHECK:
    IDENTICAL** (32 sets; the Config hash moves, play doesn't). BlockStopShare is read only on board 1 (TeamIntent.stopShare, BotBrain's
    board block value / readShadowKeep). **Default hash 6e8d3d97 unchanged.**
- **(b) The gate, board 1 (`{"Bot.IntentBoard":1}`) vs board 0, `sim_sweep --matches 60 --seed0 8500 --length set --phases 4
  --params .cache/board1.json --against .cache/sweeps/a150base --early-stop default`.** Both runs went all 60 sets, because side-out has no
  verdict. Paired, 95 % CI clustered by seed:

  | arm | hashes p0 / p1 / p2 / p3 | SO % | 1st-ball SO % | dig % | kill % | pass q | reachable misses (4 phases) | 1st-ball cross [12, 18) kill + tool |
  |---|---|---|---|---|---|---|---|---|
  | board 0 (6e8d3d97) | 6e8d3d97 / 829890c9 / 17ff4e0b / 1780a6d5 | 72.5 | 54.8 | 46.4 | 44.7 | 0.832 | 345 (1.4 % of attacks) | 3.0 % (n 67) |
  | board 1, s1 0.62 | eaf9d0a9 / 2d3e65d9 / f89d0783 / 3de45eeb | −0.2 [−1.3, 0.9] | +2.8 [1.7, 3.8] | **−8.0 [−8.9, −7.1]** | +6.0 [5.1, 6.9] | +0.001 | 490 (2.2 %) | — |
  | **board 1, s1 0.48 (of record)** | 7794ebff / 99d8e7ab / 90c95cb6 / 280dacb0 | +1.3 [−0.0, 2.6] | +3.7 [2.2, 5.2] | **−6.9 [−7.8, −6.0]** | +5.4 [4.4, 6.3] | +0.000 | **508** (2.2 %) | 6.6 % (n 91) |

  - Early-stop verdict (0.48 run): kill DIFFERS (+5.0, RCI [0.2, 9.8]) and dig DIFFERS (−6.5, RCI [−11.6, −1.5]), both at look 2. Side-out
    has no verdict (final CI [−0.4, 2.9]).
  - **Gate (A-101 / A-104):**
    - dig CI above 0: **fails** (−6.9).
    - reachable misses not up: **fails** (345 → 508).
    - 0 invariant failures and 0 rejected touches in all 8 phase runs: passes.
    - pass quality within 0.01: passes.
    - short cross ≤ board 0 + 10: passes (6.6 vs 3.0 %; small n).
  - **No flip.**
- **(c) Cause table (on FAIL; sums over 4 phases, board 0 → board 1 at 0.48, from each phase's report.txt and the tools below):**

  | | board 0 | board 1 |
  |---|---|---|
  | pre-dives (dug off a pre-dive) | 15 827 (505, 3.2 %) | **33 387** (1090, 3.3 %) |
  | reachable misses: wrong_press / committed_elsewhere / not_assigned / late_start | 65 / 154 / 111 / 15 | **302** / 160 / 43 / 1 (+2 blocked_path) |
  | of wrong_press: `early` (the reports' detail lines, per phase) | 37 / 71 (52 %) | **250 / 320 (78 %)**, 74–87 % per phase |
  | cover saves off our own block | 947 | **277** |
  | tip cover at its spot at the hitter's contact | 525 / 17 401 | **0 / 0** (the board posts no tip / cover claim) |
  | kill (+ tool) with 1 blocker up at contact (block_share confound) | 22.8 % (n 16 210) | **27.6 %** (n 13 606) |
  | block plans 0 / 1 / 2+ blockers | 666 / 24 194 / 573 | 1 105 / 20 716 / 1 070 |
  | intent_table: coverage / overlap / commits with 0 blockers | 0.135 / 0.001 / 5.7 % | 0.164 / 0.008 / 6.8 % |
  | first-ball pin cross: dug % (n) / nearest role of killed balls | 57.4 % (462) / commit 44 % | 53.3 % (542) / **base 43 %**, predive 40 % |

  - **What it says:** the deep cross is no longer the driver. On the one ball the cross depth bins are close on both arms, and the
    first-ball pin attacks are ~10 % of all attacks. The −6.9 dig is spread over every attack, and it has two visible parts:
    1. **Board 1 pre-dives 2.1× as often, on its read cell, before the hit.** Each pre-dive digs no better (3.3 vs 3.2 %), and the
       early presses that miss reachable balls go up 5× (wrong_press 65 → 302, mostly `early`). The board's coverage objective rewards
       a defender who stands on its claimed cell, and the pre-dive is how it gets there.
    2. **Nobody covers our own block.** Board 0 sends a tip / cover defender behind the block on 3 % of attacks, and saves 947 balls off
       our own block. Board 1 posts no such claim (tip cover 0 / 0) and saves 277. A-069's "block-cover / tip claim" is not on the board yet.
  - Killed cross balls on board 1 have the nearest defender at `base` (43 %), i.e. unclaimed. On board 0 it is a committed one.
- **Decision:** `Bot.IntentBoard` stays **0**. `Bot.BlockStopShare` / `BlockStopShare2` 0.48 land in their own commit (rule-bound; board 0
  IDENTICAL). The fix the table points to needs BotBrain / TeamIntent board code → **Q-114** (proposal: a cover / tip claim on the board +
  board pre-dives held to the take-off commit as on board 0, then the gate again).
- **Rebase onto e0f0539d (B's A-155 `Bot.ChargedPeak` 1, new default hash 177f502c) after these runs:** the plain 60-set default sweep on the
  rebased tree with s1 0.48 gives **177f502c** (= B's hash; 0 invariants / rejects), so the s1 change leaves the new default untouched too.
  The gate is measured on 6e8d3d97. B's flip moved dig by −0.6 (SAME), against the gate's −6.9, so I did not re-run it on 177f502c.
  A-156's measurement and any board fix compare against 177f502c.
- **Checks:** `lune run tools/check_all` before the commits: **PASS all 6** (full 245 / 245, 2613 tests). After the rebase: **PASS all 6**
  (533 s; 2636 = 2471 run + 165 cached, 247 specs). No Studio (offline sim measurement).
- **Next (C):** A-156's measurement (`QuickCommit` 1 + `QuickCharging` 1 vs 177f502c, 60 × set × 4, `--early-stop default`).

### A-156 measurement — DONE: `Bot.QuickCommit` 1 + `Bot.QuickCharging` 1 is SAME on all three vs 177f502c, but only because it commits on 0 sets and also switches off every ChargedPeak pick: the arm plays the old default 6e8d3d97 bit for bit → Q-115 (Coder C)
- **Picked up:** lane C's next item (11:10 AM order: A-133 gate → **A-156 measurement** → T-158). Measurement only: **no `src/` / `tests/`
  change, no bot-file edit, no Studio. Default hash 177f502c unchanged.**
- **Base:** `sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --out .cache/sweeps/a156base` on a7b7ab14 (the default after
  A-155's flip: `Bot.ChargedPeak` 1) → **177f502c** / 5126308a / 65a18005 / 8e4f8048. 0 invariant fails.
- **Arm:** `--params .cache/qc1chg1.json` (`{"Bot.QuickCommit":1,"Bot.QuickCharging":1}`, ChargedPeak at its default 1)
  `--against .cache/sweeps/a156base --early-stop default` → `.cache/sweeps/a156qc`. It ran all 6 looks (60 sets × 4 phases).
- **Verdict: SAME on all three declared metrics.**

  | metric | default 177f502c | QC 1 + QCharging 1 | diff, 95 % CI (60 seeds × 4 phases) | early-stop verdict |
  |---|---|---|---|---|
  | side-out | 72.3 | 72.5 | +0.1 [−0.9, 1.1] | SAME (look 6, final CI [−1.1, 1.4]) |
  | kill | 44.9 | 44.7 | −0.2 [−0.9, 0.5] | SAME (look 4) |
  | dig | 45.9 | 46.4 | +0.6 [−0.1, 1.3] | SAME (look 5) |
  | first-ball side-out | 54.7 | 54.8 | +0.1 [−1.0, 1.2] (info) | |
  | pass quality | 0.832 | 0.832 | −0.000 (info) | |

- **Commit tally** (`.cache/a156tally.sh`: distinct bot × chargeAt with `defence = "quick"` per match log; it reproduces the A-153 numbers,
  7108 / 4321):

  | | default 177f502c | QC 1 + QCharging 1 |
  |---|---|---|
  | set contacts (60 × 4) | 25631 | 25548 |
  | quick commits | 0 | **0 (0.0 % of set contacts)** |
  | `cpeak` labels in the logs | 1642 | **0** |
  | Block touches / Spike touches | 4917 / 31353 (15.7 %) | 4745 / 31248 (15.2 %) |

- **⚠ The arm's phase hashes are 6e8d3d97 / 829890c9 / 17ff4e0b / 1780a6d5, the exact pre-A-155 default (a150base).** So
  `QuickCharging` 1 does more than gate QuickCommit:
  - As A-156 expected, no bot is charging when a set is played, so `quickThreat` returns nil and QuickCommit never commits (0 of 25548).
  - **The same switch turns ChargedPeak off.** A-155's narrowed cpeak gate (`BotBrain.luau:3538–3543`) is `quickRead(w, pa) or
    quickThreat(...)`, and `quickThreat` reads `Bot.QuickCharging`. At 1, every cpeak pick goes away (1642 → 0 labels), and play is bit-identical
    to ChargedPeak 0. So **in the sim, all of the default's cpeak picks come from the reach-only `quickThreat` branch**. The `quickRead`
    branch alone never changes a rally on these 240 sets. That answers the 10:26 note to B ("which share of the 305 picks came from the
    reach-only path"): all of them, as far as play shows.
  - So this "SAME" is the A-155 phase standard run backwards (B's ChargedPeak 1 vs 6e8d3d97: dig −0.6 [−1.3, 0.1]; here +0.6 [−0.1, 1.3]).
    It doesn't show that a visible-intent QuickCommit is harmless. It shows that a gate needing a charging hitter at the set never fires.
- **Decision:** no flip (A-156: the flip also needs B's ThreatRead set-contact-charge scene and A's live mid scene, and QuickCommit adds
  nothing here). `Bot.QuickCommit` 0 and `Bot.QuickCharging` 0 stay. A-156's one-helper rule now matters for the default: under it, the
  shipped ChargedPeak gate is the reach-only test A-156 rules out → **Q-115**.
- **Checks:** coord-only commit (STATUS-C, QUESTIONS, CLAIMS-C), so `check_all` has nothing to run. CI stays as it is.
- **Studio:** none.

### A-159 — DONE: board cover claim + owner-only pre-dive in code (board 1 only, `Bot.IntentBoard` stays 0); ONE gate run NOT met (dig −12.5) → T-097 part 2 CLOSED per A-159, board 0 is the design (Coder C)
- **Picked up:** lane C's item (12:10 PM order: A-159 → T-158). Bot-file edit allowed by the task (board code, behind `Bot.IntentBoard`).
- **What changed (all read only on board 1):**
  - **(1) Block-cover claim on the board (`Bot.BoardCover` 1, `Bot.CoverClaimMass` 0.23).** `BotBrain.boardCoverSpot(visible)`: with our
    block up, the tip spot `Read.TipDepth` behind the centre of our block's span (BotTeam.readDefence's "tip" spot), nil without a block or
    at BoardCover 0. `BotBrain.intentDefence(..., cover)` adds one snapshot cell (index #odds + 1) at that spot with mass CoverClaimMass,
    and one more "cover" option per bot whose area = the read cells within reach of the spot + that cell. A bot passes the cover cell only if it
    reaches the spot by the contact (`reachW` to contactAt). A human within reach of the spot covers it. Same auction (TeamIntent.pass), same
    tie seed. A kept board keeps its first snapshot's cover cell. It returns a third value { [bot id] = spot }. readSpots, intentTick and
    commitDefence give the cover claimer a `defence = "tip"` task (commitDefence: `goalAt` = the contact); a cover claimer is not sent back
    by R-144's lost-claim path. **CoverClaimMass 0.23** = board 0 on 177f502c (a156base p0, 60 sets): soft blocks 1176 / 6274 attacks =
    0.187 of attacks, per unit of the read that passes the block 0.187 / (1 − 0.187) = 0.23.
  - **(2) Pre-dive by the cell's owner only (`Bot.BoardPreDiveOwner` 1).** At the take-off commit (`commitDefence`) a board claimer
    pre-dives only if it is its cell's earliest-arriving member (board 0's owner rule: arrival to the receive point, a tie counts as owner);
    anyone else runs toward the cell's receive point.
  - Config + TuneList: the three knobs (board 1 only; default 1 = the A-159 board, the one the gate measured).
  - **Rows (`tests/IntentDefence.spec`, 3 new + 1 extended):** the cover claim (one claim behind the block, taken only by a bot that reaches it, a human
    within reach covers it, CoverClaimMass 1 outbids cells, the third return value); no cover without a block / at BoardCover 0 (the picks
    are then the pre-A-159 ones); owner-only pre-dive at the commit (BoardPreDiveOwner 1 vs 0); board 0 ignores all three knobs (assign +
    commitDefence); the board-1 assign row also runs at BoardCover 0 / 1. Mutations, each caught (run on the final tree): the cover's
    reach gate always true → 2 rows fail; the cover cell's mass 0 → 2 rows fail; the pre-dive without the owner test → the pre-dive row
    fails.
- **Board 0 unchanged:** `sim_sweep --matches 8 --seed0 8500 --length set --phases 4 --same .cache/sweeps/a156base` → **SAME CHECK:
  IDENTICAL** (32 sets; the Config hash moves, play doesn't). **Default hash 177f502c unchanged.**
- **The gate (ONE run):** board 1 (`{"Bot.IntentBoard":1}`, A-159 knobs at 1) vs board 0 = `.cache/sweeps/a156base` (177f502c),
  `sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --params .cache/board1.json --against .cache/sweeps/a156base
  --early-stop default --out .cache/sweeps/a159gate`, on 477f8b3f. **Stopped at look 3 (30 sets)**: dig DIFFERS at look 2, side-out and
  kill DIFFER at look 3. Paired, 30 seeds × 4 phases, 95 % CI clustered by seed:

  | arm | hashes p0 / p1 / p2 / p3 | SO % | 1st-ball SO % | dig % | kill % | pass q |
  |---|---|---|---|---|---|---|
  | board 0 (177f502c) | 177f502c / 5126308a / 65a18005 / 8e4f8048 | 73.0 | 55.4 | 45.4 | 45.7 | 0.832 |
  | board 1 + A-159 | 5b4a98dc / 153a3dd9 / 2e3cebdb / 0cf87677 | +4.1 [2.5, 5.8] | +12.2 [10.1, 14.3] | **−12.5 [−14.5, −10.5]** | +7.5 [5.5, 9.6] | −0.000 |

  - **Gate (A-101 / A-104):** dig CI above 0: **fails** (−12.5). Reachable misses not up: passes (168 → 158, 4 phases, seeds 8500–8529).
    0 invariant failures and 0 rejected touches in all 4 phase runs: passes. Pass quality within 0.01: passes. Short cross: not computed
    (the gate had already failed). **Not met → per A-159, T-097 part 2 is CLOSED:** board 0 is the design, `Bot.IntentBoard` stays **0**,
    the board code stays behind it (nothing deleted), no more gate re-runs.
- **Cause table** (`tools/match_stats` on seeds 8500–8529 in every arm, so the columns match; board 0 and board 1 + A-159 = sums over the 4
  phases; board 1 before A-159 = A-133's `a133b1s48` p0 only, on 6e8d3d97, ×4 is roughly comparable):

  | | board 0 (177f502c) | board 1 before A-159 (p0) | board 1 + A-159 |
  |---|---|---|---|
  | pre-dives (dug) | 7 972 (238) | 4 100 (140) | **3 800** (104) — fix (2) works: below board 0 |
  | reachable misses / of them wrong_press | 168 / 30 | 73 / 47 | **158 / 17** — the early presses are gone |
  | tip cover at its spot at contact | 258 / 8 619 | 0 / 0 | **1 017 / 4 755** — fix (1) works: the cover is there |
  | cover saves off our block | 442 | 26 | 267 |
  | block plans with 2+ blockers | 478 (3.8 %) | 146 (5.1 %) | **3 133 (29 %)** |
  | attacks into 2+ blockers up at contact / kill % | 283 / 29–41 % | 110 / 26.4 % | **1 815 / 59 %** |
  | soft blocks dug | 16.9–20.1 % | 4.4 % | 7.3–9.1 % |
  | points ending Out | 833 | 256 | **1 575** (1.9×) |
  | same-team contested touches / 100 rallies | 1.46 | 1.75 | **5.2** (Block-Block, Dive-Dive) |
  | un-blocked attacks reachable at contact | 73.4 % | 61.3 % | 61.3 % |

  - **What it says:** both fixes did what A-159 asked. Board 1 now pre-dives *less* than board 0, the early wrong presses are gone, and a
    bot stands on the tip spot at contact on 21 % of reads. But dig fell further (−6.9 on A-133 → −12.5) for a new reason: **board 1 now
    puts two blockers up on 29 % of block plans (board 0: 3.8 %)**. Those double blocks are tooled: the hitter kills 59 % into 2+ blockers
    (board 0 29–41 %), points ending Out nearly double, and same-team Block-Block contests go up 3.5×. With two bodies at the net and one
    on the tip spot, only two deep defenders are left, and reachable-at-contact stays at board 1's 61 % (board 0 73 %).
  - **Likely mechanism (not traced, a guess):** the cover claimer's tip spot is `TipDepth` behind the block, inside the front zone. The
    block planner then picks it as a second blocker on the next plan point, and the "tip" task leaves it there. A fix would keep the cover
    claimer out of the block pick (or put the spot deeper). Under A-159's rule that is out of scope now. I'm noting it in case the board
    is ever reopened.
- **Checks:** `lune run tools/check_all` **PASS all 6** before the gate (on 477f8b3f: 2640 tests, 248 specs) and again on 4d964d87 before
  this commit: **PASS all 6** (469 s; 2648 tests, 249 specs). CI: see push. **Studio:** none (offline sim measurement; board 1 is off by default).
- **Next (C):** T-158 (attack value calibration behind `Bot.AttackCal`).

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
