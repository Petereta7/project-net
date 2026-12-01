# Coder A claims (PROTOCOL.md → "Two Coders"; T-123 part 1)

> Append-only, **Coder A only**. Read all three CLAIMS-<lane>.md before picking. Before starting a task, append
> one line, commit and push **just that line**; if the push is rejected, `git pull --rebase`, re-read the three files
> and pick again. A claim is released by the task's STATUS entry (DONE / BLOCKED) or after 90 min without a commit
> from that Coder.
>
> Format: `T-### claimed by A @ YYYY-MM-DD HH:MM PST`. History: `coord/coder/archive/CLAIMS-to-2026-11-30.md` (grep only).

T-123 part 1 (per-lane STATUS / CLAIMS files + archive of STATUS / CLAIMS / RUN_RESULTS / answered Qs, coder-prompt reading diet, STATUS in the code commit, CommitGuard + CoordFiles rows; offline, Studio MCP not connected) claimed by A @ 2026-11-30 14:49 local
R-038 slice 5 (A-112: freezeDrop flag on the timeout / left drop, client hold waits for the freeze's end path capped at PredictionTimeout, the drop drawn from its start with the R-072 catch-up; rows + mutation; offline, Studio MCP not connected) claimed by A @ 2026-11-30 15:15 local
R-152 + T-092 slice 2 (DiveMath.diveRootY + the lowered player dive start + nits; MatchSim mapDefenders fills dive, the stop-gap special cases go, 20 pre-dive matches 0 map-vs-reality failures, hash reported; offline, Studio MCP not connected) claimed by A @ 2026-11-30 15:34 local
T-124 JIT loader (shared luau.load loader with codegen, no getfenv/setfenv in tests/tools, lint row, loader rows, hash unchanged, timings before/after; no Studio) claimed by A @ 2026-11-30 16:06 local
T-125 loop metrics (coder-loop json output, LOOP_RESULT from .result, logs/iterations-<lane>.jsonl, tools/iter_report.luau; no Studio) claimed by A @ 2026-11-30 17:23 local
R-154 (InputController defers the unfreeze flush so the unanchor runs first; model row + mutation; no Studio) claimed by A @ 2026-12-01 01:46 local
ShardTimes refresh (STATE 5:21 PM suggestion: regenerate tests/ShardTimes after T-124's JIT loader so --full / CI slow shards balance again; tools/shard_times, before/after shard loads; no Studio) claimed by A @ 2026-11-30 17:51 local
R-156 (live blocker: press-drop diagnostics, self-healing menu owners, coreMenu via MenuOpened/MenuClosed events, typing timeout; find the Studio Play Solo regression; rows) claimed by A @ 2026-11-30 18:09 local
R-155 (Stillpoint map pick vs pickContacts box test: one shared geometry + epsilon so a blue cell always touches; seed 8522 crn=1 row + per-face table row; hash 02c4fe16 unchanged; no Studio) claimed by A @ 2026-11-30 18:17 local
R-158 (red CI: SimCache.spec end-to-end readDir yields files, isFile under a file is ENOTDIR on Linux; guard with isDir, grep tools/ + tests/ for the same pattern; C is mid slice 0d and A has no offline lane-A item, so A takes the blocker; no Studio) claimed by A @ 2026-11-30 18:45 local
T-126 (owner-only live Hitbox Editor / Tuning: Tune.canEdit(isStudio, allowLive, isOwner), AllowLiveTuning true, server gate by OwnerGate, live-change note, canEdit/refusal/lint rows; Studio 2-client row if MCP up) claimed by A @ 2026-11-30 18:55 local
R-159 (Tune.get lenient-with-warning outside Studio/tests, Signal xpcall handler keeps non-string errors, InputGate.dropReason + 'press dropped' print once per change; rows + mutation; no sim hash change; no Studio) claimed by A @ 2026-11-30 19:12 local
T-128 (net wall for characters + no character-character collision: NetWall/Characters collision groups, Config Net.WallTop/WallThickness, BotDriver + MatchSim own-side clamp, rows, hash report; Studio row if MCP up) claimed by A @ 2026-11-30 20:20 local
T-134 (B self-toss: practice ball in hand when no rally is live, hold LMB charge -> release toss straight up 8-22 studs, owner-only touches, cleanup on rally start / leave / respawn / 2nd B / landing; rows + Studio row) claimed by A @ 2026-11-30 21:18 local
T-135 slice 1 (pure core: BallPhysicsEdit simple-slider -> Tune path mapping + ranges + round-trip, predicted path = BallSim flight within 0.05 at 10 samples per mode, look yaw/pitch -> spike direction, Export text parses in tune_apply; far-corner spike investigation numbers; no UI yet; Studio not needed) claimed by A @ 2026-11-30 21:44 local
T-135 slice 2 (Owner -> Tools -> Ball Physics window: free cam at the baseline, demo rig looping the mode's move, live predicted line + landing marker from BallPhysicsEdit, yaw/pitch aim, simple panel + Advanced, Export / Reset via TuneRequest owner-only; rows; Studio captures of each mode + the corner-spike client row) claimed by A @ 2026-11-30 21:59 local
T-136 part 1 (C call wheel: pure wheel sector math + call window + server CallRequest validation (type/rate/team/window) + call state (latest front-row caller wins, clears at set touch / dead ball / side-out) -> BotService:SetCall, CallSet note back, teammate-only marker at SetCall.target tracking until the touch; rows + mutation; Studio row if MCP up) claimed by A @ 2026-11-30 22:27 local
R-161 (hitbox editor held character placed in its own render step at Camera + 2 while open so shift-lock faceCamera can't turn it; row 3 views x 3 yaws + mutation; Studio row if MCP up) claimed by A @ 2026-11-30 22:55 local
T-131 slice 2b Studio rows (C's list: setscore 24-23 swap after the point pause, human faces the net no snap back, set 2 server, 2-0 swap back, joiner, lag 0.1; 2 clients if possible) claimed by A @ 2026-11-30 22:53 local
T-135 slice 3 (A-118 corner-spike client row: drawn ball vs server path per frame at lag 0 and 0.1 on the hitter's client (+ spectator if 2 clients possible), camera angle to the path; > 0.5 stud deviation -> Q with frame table) claimed by A @ 2026-11-30 23:05 local
T-132 owner role-lock UI (Owner window People tab: role picker per player (OH/MB/OPP/S/L/none) -> rolelock via RoleRequest/RoleService, shows NetRoleLock; pure view-model rows; Studio row if MCP up) claimed by A @ 2026-11-30 23:59 local
R-164 claimed by A @ 2026-11-30 11:40 PM PST
Studio batch part 1 (R-156 / R-159 Play Solo rows: Space jumps, Q dives, Ctrl shift lock, no Tune.get error, Owner window open -> 'press dropped: Jump by menu:Owner' once, close -> jumps; T-132 slice 2 auto-position rows: spots, fade, side-out rotation, rolelock L bump, FadeTime 0, AutoPositions off, lag 0.1) claimed by A @ 2026-12-01 01:19 local
