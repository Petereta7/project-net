# Coder claims (PROTOCOL.md → "Two Coders")

> Append-only. Before starting a task, append one line, commit and push **just that line**; if the push is rejected,
> `git pull --rebase`, re-read this file and pick again. A claim is released by the task's STATUS entry (DONE / BLOCKED)
> or after 90 min without a commit from that Coder.
>
> Format: `T-### claimed by A|B @ YYYY-MM-DD HH:MM PST`

T-074 claimed by A @ 2026-11-25 20:20 PST
T-066 claimed by A @ 2026-11-25 20:15 PST
R-031 (both entries: major lane-B helper + minor lane-A landing; same lines, one fix) claimed by A @ 2026-11-25 20:37 PST
T-071 claimed by A @ 2026-11-25 20:45 PST
T-059 claimed by A @ 2026-11-25 21:05 PST
T-076 claimed by A @ 2026-11-25 21:21 PST
R-024 (rest: Studio dive_handoff run, Ankles +10 try, slide capture) claimed by A @ 2026-11-25 22:00 PST
T-077 claimed by A @ 2026-11-25 22:20 PST
T-067 claimed by A @ 2026-11-25 22:08 PST
T-068 claimed by A @ 2026-11-25 22:30 PST
T-068 follow-up (R-039 + R-041 + A-043 + owed Studio runs) claimed by A @ 2026-11-25 23:05 PST
T-080 (+ X-009) claimed by A @ 2026-11-25 23:21 PST
R-042 claimed by A @ 2026-11-25 23:55 PST
A-044 (T-080 finish: ServePunch 0.033 + serveHittable) claimed by A @ 2026-11-26 00:10 PST
R-043 (+ A-045.1 + R-033 Fix 2) claimed by A @ 2026-11-26 00:40 PST
X-009 (hitbox boundary matrix; T-082 waits on T-081 BotBrain) claimed by A @ 2026-11-26 01:20 PST
T-081 claimed by A @ 2026-11-26 00:59 PST
T-082 (+ R-044 virtual latency) claimed by A @ 2026-11-26 01:41 PST
T-079 claimed by B @ 2026-11-26 01:58 PST
R-037 claimed by B @ 2026-11-26 02:25 PST
R-046 claimed by A @ 2026-11-26 10:24 PST
T-083 claimed by B @ 2026-11-26 02:32 PST
R-047 (+ R-048 next) claimed by A @ 2026-11-26 02:42 PST
T-082 bots-use-Stillpoint (+ owed Pass items) claimed by A @ 2026-11-26 03:12 local
T-082 owed Studio Pass (bot reset mid-freeze, lag 0.1 run, R-044 contests, you-vs-bots rally) claimed by A @ 2026-11-26 03:29 local
R-049 + botPick by intercept time + R-050 (finish T-083) claimed by B @ 2026-11-26 03:45 PST
T-082 owed Pass: R-044 net contests (+ BotDebug touch op) claimed by A @ 2026-11-26 03:40 local
T-082 owed Pass (a): you-vs-3-bots real-input rally claimed by A @ 2026-11-26 03:47 local
R-046 owed Pass (X-009 jumping-blocker / jump-spiker ±0.05 rows) claimed by A @ 2026-11-26 04:02 local
R-033 Fix 1 (pending toss at touchdown) claimed by B @ 2026-11-26 04:20 PST
T-084 (sim part: MatchLog + --record + match_replay + match_stats; RecorderService stays lane A) claimed by B @ 2026-11-26 04:35 PST
T-083 IN-GAME (BotService ↔ BotTeam 6v6 + A-047 fair teams + PracticeDifficulty + R-052 label) claimed by A @ 2026-11-26 04:39 local
R-051 claimed by B @ 2026-11-26 04:52 PST
R-053 claimed by B @ 2026-11-26 05:20 PST
R-037 Studio lag Pass (Zone-end ±2 frames, lag 0.1) claimed by A @ 2026-11-26 05:05 local
R-055 (sim/game block parity + T-084 RecorderService) claimed by A @ 2026-11-26 05:14 local
R-054 (step 1 diagnose; steps 2-3 if reachable) claimed by B @ 2026-11-26 05:40 PST
R-054 step 1 (dig-reach diagnosis; re-claim, 05:40 claim lapsed) claimed by B @ 2026-11-26 09:33 PST
R-055 (re-claim; 05:14 claim lapsed) RecorderService + attack events claimed by A @ 2026-11-26 09:35 local
R-055 step 2 (per-attack block events sim + Studio, find + fix the side that is wrong) claimed by A @ 2026-11-26 09:54 local
T-086 (step 1: ReplayTrack + ReplayClock + Config.Replay + tests; ReplayService next) claimed by B @ 2026-11-26 10:03 PST
T-086 step 2 (ReplayService + remotes + NetInReplay + handler tests + lune stub run) claimed by B @ 2026-11-26 10:17 PST
R-059 (one serve ball: GiveBall hand-off + ClearAll + BotRemoving cleanup) claimed by B @ 2026-11-26 10:33 PST
T-086 nit (rig template after yield: re-check uses before parenting) claimed by B @ 2026-11-26 10:50 PST
R-040 (dive stamina edge: server allowance, ActionRejected + CancelDive, Stamina.predict) claimed by B @ 2026-11-26 10:49 PST
R-055 secondary (BotService vs MatchSim block-jump timing trace) claimed by A @ 2026-11-26 11:05 local
T-089 claimed by B @ 2026-11-26 11:08 PST
T-090 claimed by B @ 2026-11-26 11:30 PST
T-088 (bot velocity + locomotion tracks + freeze pause + Studio Pass) claimed by A @ 2026-11-26 11:53 local
T-089 Studio Pass + R-061 (server-resolved BlockPress on own client) claimed by A @ 2026-11-26 12:11 local
T-090 part 7 (A-050: block covers contact window, half-step grid row, margin histogram) claimed by B @ 2026-11-26 12:40 PST
T-091 (smooth bot movement: client interp of 30 Hz bot roots) claimed by A @ 2026-11-26 12:59 local
R-062 (server-resolved block: spike in Block payload, hitter swing, blend not snap) claimed by A @ 2026-11-26 13:00 local (T-091 claim on hold until R-062 done)
Owed Studio rows batch (A-053: T-089 row 2 forced aim, R-061 row, R-059 key-4, R-040 dive lag, R-053 already_blocked, R-033 touchdown) claimed by A @ 2026-11-26 13:37 local
T-090 part 7 released (DONE @ de85e59) by B
T-090 part 8 (A-054: hitter commits aim AimCommit before contact; block % at 0.10/0.15/0.20) claimed by B @ 2026-11-26 13:58 PST
T-090 Studio look (Bots6 spectate 10 rallies: shift, pre-dive, cover, no new rejections) claimed by A @ 2026-11-26 14:25 local
R-064 (RootReport stream + HistoryStamp + validation; Studio Pass rows owed to A) claimed by B @ 2026-11-26 14:44 PST
R-055 re-run with AimCommit (Bots6 ≥30 rallies, aim_commits / block % vs sim) claimed by A @ 2026-11-26 14:47 local
T-094 (step 1: BotTeam.missAudit + MatchSim/RecorderService miss events + match_stats table; R-065 / R-066 next) claimed by B @ 2026-11-26 15:05 PST
R-064 Studio Pass (B's 5 rows: T-089 row 2 lag 0/0.1, R-033 touchdown, apex, bandwidth + fall-back, lag 0.1) claimed by A @ 2026-11-26 15:20 local
T-094 step 1 (re-claim; 15:05 claim lapsed — missAudit + MatchSim miss events + match_stats table + replay --stop) claimed by B @ 2026-11-27 19:11 PST
R-064 Studio Pass rows 1-2 (T-089 row 2 forced-aim lag 0/0.1, R-033 touchdown) claimed by A @ 2026-11-27 19:30 local
T-094 step 2 (RecorderService miss event + [NET] Missed reachable ball line, game side) claimed by B @ 2026-11-27 19:36 PST
A-056 lag 0.1 row (human jumps after a bot's AimCommit and can block it) claimed by A @ 2026-11-27 19:52 local
T-094 match_record stillpoint=0 switch (Studio parity) claimed by B @ 2026-11-27 20:20 PST
T-094 Studio miss table (Bots6 spectate 30 rallies, difficulty 1, recorder on; [NET] Missed reachable lines + table vs sim) claimed by A @ 2026-11-27 20:30 local
R-067 (RootReport on an UnreliableRemoteEvent; action remotes stay reliable; Net rows + payload size test) claimed by B @ 2026-11-27 20:40 PST
R-066 step 1 (diagnosis: per-phase tc / charge / spike speed histograms + pre-dive start error, T-094 leftover) claimed by B @ 2026-11-27 21:05 PST
R-072 (measure: drawn bot contact → drawn ball turn, adopt jump, fps; Bots6 spectate lag 0 / 0.1) claimed by A @ 2026-11-27 20:49 local
R-070 (sticky live intercept + full call on block / every new trajectory; R-074 next) claimed by B @ 2026-11-27 21:40 PST
R-067 Studio check (RootReport unreliable: stream ~60/s, classes, touch claims at lag 0.1) claimed by A @ 2026-11-27 21:55 local
R-056 + R-057 (humans list + lineup slots + humanView via RootReport, playerAirborne, dropWhere queued touches, Tune label) claimed by A @ 2026-11-27 22:20 local
T-087 step 1 (ReplayController: menu, download, rigs + ball playback, HUD keys, free camera, close paths; AnimSource = step 2) claimed by A @ 2026-11-27 22:45 local
R-074 (backup only when worth it: slack / off-target / human owner, no attackers, visible-touch press; folds R-065) claimed by B @ 2026-11-27 22:20 PST
T-087 step 2 (AnimSource: LiveSource / ReplaySource for BodyAnimator, BallRenderer, ContactFeedback; replay rigs animated via the remote path; inputs-list test) claimed by A @ 2026-11-27 22:18 local
T-091 (smooth bot movement: client interp of 30 Hz bot roots; Studio Pass owed until Rojo sync) claimed by A @ 2026-11-27 23:05 local
T-091 (smooth bot movement: client interp of 30 Hz bot roots; re-claim, prior claim expired) claimed by A @ 2026-11-28 07:40 local
R-074 (resumed after the shutdown; uncommitted work on disk) claimed by B @ 2026-11-28 08:00 local
T-087 step 2 Studio Pass (replay rigs animate, row 3 pose determinism, seek cost, live pose harness regression) claimed by A @ 2026-11-28 08:02 local
T-103 (CI minutes diet: paths-ignore, concurrency cancel, rokit cache) claimed by B @ 2026-11-28 08:18 PST
R-075 (no oracle: defence predicts the hitter from visible state; invariance row; R-066 phase table) claimed by B @ 2026-11-28 08:26 PST
R-070 + R-074 Studio rows (Bots6 spectate: pre-dive kept through spike, no Dive not_diving, Missed lines w/o dropped; 20 sets backup at setter only off-target, 0 Set stale) claimed by A @ 2026-11-28 08:34 local
T-104 part 0 (Studio: player running-jump profile, W held vs released, apex, carry, air control; 5 jumps each) claimed by A @ 2026-11-28 08:53 local
T-099 part 1 (tools/heatmap.luau + defenders in attack event + pre-dive decisions; pure, sim) claimed by B @ 2026-11-28 09:10 PST
R-076 (BotInterp start-from-rest step + KEEP vs delay range + Studio pose-vs-drawn-root row) claimed by A @ 2026-11-28 09:08 local
R-075 Studio row (Bots6 spectate 20 sets: blockers still go up on most attacks, 0 new rejections) claimed by A @ 2026-11-28 09:29 local
R-073 (continuous server block resolve + stamped block flags in RootReport + human hitter paths) claimed by B @ 2026-11-28 17:40 PST
R-073 Studio rows (A-056 lag 0.1 re-run, lag 0.2 spot, Bots6 blockSuperseded / rejections, late-block look on spectator) claimed by A @ 2026-11-28 10:12 local
T-095 (parallel sim runner: tools/sim_sweep + --host VM mode + benchmarks) claimed by B @ 2026-11-28 10:13 PST
T-087 step 3 (A-063: replay rig CharState checkpoints every Replay.AnimCheckpointEvery, seek = restore + step, snapshot lint; 5 stale pose-harness targets) claimed by A @ 2026-11-28 10:34 local
R-072 follow-up (A-064: draw the ball near a remote toucher one replication interval behind; measure before / after) claimed by A @ 2026-11-28 11:01 local
R-073 fix 4 (A-064: RootReportFresh = MaxRewind; no resolve of an uncovered entry on the stale server root) claimed by B @ 2026-11-28 11:51 PST
T-087 owed Studio rows (one-shot harness A/B, row 2 ball + touch marker, rows 5 / 7, fps after warm-up) claimed by A @ 2026-11-28 12:03 local
T-098 step 1 (shared BotDriver.stepBody: one body step for MatchSim + BotService via adapters; parity trace rows) claimed by B @ 2026-11-28 12:11 PST
R-073 fix 4 Studio rows (lag 0.2 A-056 forced-aim deep spike re-run + lag 0.1 10/10 unchanged) claimed by A @ 2026-11-28 12:44 local
T-098 step 2 (commitAims into BotDriver: one commit-aim pass for MatchSim + BotService via adapters; parity rows) claimed by B @ 2026-11-28 12:54 PST
R-079 (block harness facing: camera/controller yaw to the net, LookVector logged at take-off + entry, >15° refused; re-check R-064 / A-056 / R-073 rows) claimed by A @ 2026-11-28 13:10 local
T-098 step 3 (commitCheck into BotDriver: one commit-check pass for MatchSim + BotService via adapters; parity rows) claimed by B @ 2026-11-28 13:12 PST
T-105 part 1 (launcher: start-b.ps1 -Lane B|C, coder-loop A/B/C, prompt lanes, .gitignore, HUMAN.md) claimed by A @ 2026-11-28 13:40 local
T-098 step 4 (replan into BotDriver: one replan entry for MatchSim + BotService via adapters; R-066 step 3 actions at the planned instant; net-clamp vel) claimed by B @ 2026-11-28 13:30 PST
T-087 2 s buffered start (partial ReplayTrack reader: play from frame 0 once 2 s are downloaded; download continues) claimed by A @ 2026-11-28 13:55 local
T-105 part 2 (shared sim VM: per-run git worktree, VM-wide flock, leases + last-out stop; stubbed-runner rows) claimed by C @ 2026-11-28 14:01 local
T-098 step 5 (R-066 step 3: take-off / dive / press at the planned instant inside the frame, in BotDriver) claimed by B @ 2026-11-28 14:02 PST
T-093 (fast test tier: --fast / slow marks, timing table, CI two parallel jobs, MatchLog timing row load-proof) claimed by C @ 2026-11-28 14:14 local
T-095 owed Studio row (Studio fps during a local sim_sweep --matches 30, vs idle baseline same session) claimed by A @ 2026-11-28 14:25 local
T-098 light Bots6 Studio row (steps 1–5: bots move / jump / block / dive / serve / press, 0 new rejections, no Dive refused stamina, arcs) claimed by A @ 2026-11-28 14:32 local
T-090 part 9 / 9b / 9c (block re-reads until take-off A-056, min-max-arrival spot match A-057, partial / late blocks still go up) claimed by B @ 2026-11-28 14:40 PST
T-098 spec 5 (decision-level parity: ~40 Studio decision states replayed through the sim's brain, diff) claimed by A @ 2026-11-28 14:46 local
R-081 (lease live rule: dead PID not live, PID 0 live only within LEASE_GAP_S 15 min, local refresh; drop LEASE_STALE_S) claimed by C @ 2026-11-28 15:05 local
T-106 part 1 (official pancake dive: §10.7c keys in Poses / DivePhases, sides rule, dive_fit re-fit, RigFK ±12° rows, .gitignore reference/) claimed by C @ 2026-11-28 17:35 local
T-087 row 6 solo part (in_replay touch rejections while watching + replay at IncomingReplicationLag 0.1; 2nd-client / leaver / side-by-side stay owed to the human) claimed by A @ 2026-11-28 15:20 local
R-083 (BLOCKER: DecisionParity luau-lsp type errors, lines 46 / 68; tools/analyze.sh in Checks) claimed by A @ 2026-11-28 17:54 local
R-082 part 2 (spawn / respawn off court by the antenna, spectate move, R-056 join rule inside the court, Studio rows; lane A empty, C is on T-106 part 1) claimed by A @ 2026-11-28 18:07 local
T-099 part 2 server part (team-private heat map: HeatMapFeed shared with tools/heatmap, HeatMapService per-team FireClient, match + session maps, request remote) claimed by C @ 2026-11-28 18:19 local
R-084 (refused queued dive: one-shot attempt on touchdown via InputLogic.queuedDiveStep, rows at 30/60/144 fps) claimed by A @ 2026-11-28 18:40 local
A-068 (dive-only kick-hip exception DIVE_KICK_HIP_EXT_MAX −55, KickRise→recovery, KickPeak ±12 row, mesh-overlap row, mutation check) claimed by C @ 2026-11-28 18:32 local
T-099 part 2 client (team heat-map view: request on open, floor/panel cells + counts, hover breakdown, match/session toggle, key + Settings entry; Bots6 + 1 human Studio row) claimed by A @ 2026-11-28 18:52 local
R-080 (late Block from the credited blocker after the landing / stale = already_blocked; narrow: that player, that rally, Block only, until next serve; Lune rows + mutation) claimed by C @ 2026-11-28 19:02 local
T-107 (test input lock: NetDebugClient.InputLock, InputController drops real input incl. gameProcessed, controls Disable, camera ignores real turns, banner; rows + mutation + Studio row) claimed by A @ 2026-11-28 19:21 local
T-104 part 1 (running attacks: planAttack running take-off, measured air profile, net/centre-line constraint, standing vs running scoring, readContact running read R-077 item 3) claimed by B @ 2026-11-28 19:29 PST
T-096 part 1 (set charge + pitch apex: TouchMath.buildSet(charge), ApexByPitch, charge in Set payload validated, TUNEs, rows) claimed by C @ 2026-11-28 19:42 local
T-106 part 2 (pancake dive Studio capture: 7 keys straight + each side, live-rig angle table vs §10.7c, hand/foot/pop/bot checks, HUMAN.md feel line) claimed by A @ 2026-11-28 19:54 local
R-085 (BLOCKER: selene shadowing 'sink' in InputController; rename the banner button clickSink) claimed by C @ 2026-11-28 20:06 local
T-096 part 1b (set = camera look × charge speed; remove apex / pitch tables; setLaunchFor solver + Tempo TUNEs; sets in every state incl. diving; no snapping rows) claimed by C @ 2026-11-28 20:19 local
T-108 part 1 (BotParams ranges + refusal, Tune.withOverrides scoped per-team override, pure CMA-ES core + convex-function rows; no bot-file logic) claimed by C @ 2026-11-28 20:36 local
T-090 part 9d (seal the line: pin blocker outside-hand box over the line lane, line-side back defender shifts to cross; 4-phase sweep + pin-line cells) claimed by B @ 2026-11-28 20:47 PST
T-108 part 2 (CRN: sim.rng split into per-purpose streams reseeded per rally; MatchSim per-team Tune.withOverrides call sites; isolation + same-hash rows, shared-rng mutation) claimed by C @ 2026-11-28 20:52 local
T-109 part 1 (block lean: Block.LeanAngle TUNE, TouchMath.blockBox lean roll about facing axis, deflection unchanged, held side in Block payload validated + rewound to contact time, rows + mutations) claimed by C @ 2026-11-28 21:09 local
T-096 part 2 (set client: hold F / R to charge, release to set, buffered release, charge bar, diving-set input, InputWindows rows, Studio feel Pass) claimed by A @ 2026-11-28 21:23 local
A-066 (tools/test_all: --fast + --slow --shard k/3 as 4 parallel Lune processes, per-process summary, slowest shard time, coverage = plain run count, row) claimed by C @ 2026-11-28 21:26 local
R-087 (block lean in the rewound history: RootReport/ActionState side, BotService records side, BlockResolve + feint blockTopY read side at rewound time; rows + mutation) claimed by C @ 2026-11-28 21:36 local
A-066 follow-up (time-balanced slow shards: greedy by the --times table, deterministic, every test in exactly one shard) claimed by C @ 2026-11-28 21:47 local
T-109 part 2 (client block lean: A / D held while blocking -> lean side in Block request + RootReport SetLeanSource, whole-body roll about facing axis, visualizer rolled box, glide kept, Studio rows + HUMAN.md feel line) claimed by A @ 2026-11-28 21:55 local
T-102 (serve with intent: pure BotServe — seam / weakest passer / hitter / deep corner scoring, float vs jump by depth, honest margin risk, softmax + anti-pattern; BotBrain serveTask / jumpServePlan call sites only; Bot.ServeIntent 0 = default hash; rows + mutation + sweep) claimed by C @ 2026-11-28 21:58 local
T-090 part 9d released (DONE @ c732966, measured, ships OFF) by B
T-104 part 2 (running blocks along Z + in-air glide / lean choice via TouchMath.blockBox, air re-read, drift rows + mutation, sweep) claimed by B @ 2026-11-28 22:01 PST
R-087 Studio row (server-resolved leaned block: Bots1 spectate forced-aim bot spike vs my leaned box via BlockResolve; + R-080 lag 0.2 / 0.1 late-Block line rows) claimed by A @ 2026-11-28 22:20 local
T-109 part 3 (remote / bot lean drawn: NetBlockLean attr from RootReport side / bot.blockLean, AnimSource AttrName, replay field, visualizer remote boxes rolled) claimed by A @ 2026-11-28 22:29 local
T-111 part 1a (Hitboxes TuneList group: Receive / Set / Block / Dive / Spike sizes + offsets + new BoxSide, every box fn reads Tune, defaults bit-identical, hash row; shape / HitboxEdit / tune_apply next) claimed by C @ 2026-11-28 22:31 local
T-112 (sim_sweep --gha: sim-sweep.yml workflow_dispatch matrix ≤ 20 shards + merge, --shard k/N exact merge, scratch branch + gh dispatch/watch/download, ci.yml ignores sweep/**, overrides validated; rows) claimed by C @ 2026-11-28 22:44 local
R-088 (remote lean gate: TouchMath.remoteLean Block+airborne, BodyAnimator + visualizer use it; RootReportService clears NetBlockLean on drop / fall-back / stale / CharacterRemoving; rows + mutation) claimed by A @ 2026-11-28 23:50 local
T-104 part 2 finish (sweep wrap-up: Bot.BlockGlide default by the 60 x set sweep at HEAD, A-072.3/.4 RunFullSpike probe + first-ball / transition split) + R-089 (glide side after the freeze) claimed by B @ 2026-11-28 23:55 PST (re-claim; uncommitted work on disk)
T-111 part 1c (bot reach code reads hitbox sizes / offsets through Tune: BotBrain / BotTeam Config box reads, DIVE_Y -> function, side offsets; shape switch after C's part 1b) claimed by B @ 2026-11-29 00:10 PST
T-102 part 2 (A-076: serve-intent wiring — MatchSim serverSpike / BotService spikeAimFor jump-serve aim via BotServe.jumpAim, pass memory + receiver ids / hitter flags at the serveTask call sites; 60 x set local per A-077) claimed by C @ 2026-11-29 00:40 local
A-077 item 2 (glide-on reachable misses: miss table split by previous touch + box state at block touch; post-block prediction / cover from the leaned TouchMath.blockBox; sweep vs bb7a0293 + A-075 b re-measure) claimed by B @ 2026-11-29 00:27 PST
T-111 part 2a (hitbox editor client: J enter/exit, anchored root + controls off + free cam, side panel per box with size/offset rows via TuneRequest, Reset box, filtered Export, visualizer focus, debug bridge; handles / pose / shape in 2b after C's HitboxEdit) claimed by A @ 2026-11-29 00:33 local
T-113 (commit guard: tools/check_all writes the tree fingerprint on a full pass; PreToolUse Bash hook tools/hook_commit_guard denies git commit when guarded code changed since; tests/CommitGuard.spec; .claude/settings.json hook) claimed by C @ 2026-11-29 00:48 local
T-114 part 1 (engine tests: engine-test.project.json + tests/engine runner + probe scenario, pure OpenCloud request builders / backoff / verdict parse, engine-test.yml workflow, tools/engine_test --gha; live probe; scenarios (a)-(e) next) claimed by C @ 2026-11-29 00:58 local
T-104 parts 1+2 owed Studio row (Bots6 spectate 20 attacks: glide along net + lean toward hitter's line, no net faults, 0 new rejections; running-hitter row) claimed by A @ 2026-11-29 01:05 local
A-077 item 1 (running vs standing by spike quality: q = spikeSpeed(charge at tc)/MaxSpeed, Bot.RunSpeedTie TUNE 0.05, choice-table rows, tie 0 + RunTie huge = today's choice, 60 x set sweep) claimed by B @ 2026-11-29 01:09 PST
R-091 (ServeToss OnServerEvent wrapper so a client can't fill onToss's waitStart; grep other OnServerEvent:Connect(<fn>) sites; remote-path malformed 3rd-arg rows; lane C item, A's lane empty while T-111 part 2b waits on C's part 1b) claimed by A @ 2026-11-29 01:15 local
T-102 part 3 (A-078: step 1 split the arms — Bot.ServeIntentArm sub-switch float-aim / jump-aim / style-only, 20 x set each local, side-out / ace / error / pass quality per arm; steps 2-5 after the split) claimed by C @ 2026-11-29 01:19 local
R-092 (commit-guard chain: only read-only / staging segments between check_all and the commit; guard root *.project.json; rows; lane C item, A's lane empty while T-111 part 2b waits on C's part 1b) claimed by A @ 2026-11-29 01:26 local
T-104 part 1 owed Studio row (pre-dive into the net: forced short balls behind the net, Bots6 spectate, bot dive stops at NET_MARGIN, no Dive / touch rejection) claimed by A @ 2026-11-29 01:49 local
T-102 part 3 step 2 (Q-043 item 2: floater-aim diagnosis — floater serves split by target zone / pitch / flight time, side-out after each vs T-083's seam floater; no behaviour change) claimed by C @ 2026-11-29 01:53 local
R-063 + R-069 step 1 (one pure movement model BotBrain.motion: reaction, walk/sprint, stance cap, arrive early; used by arrival / reachW and by BotDriver stepping; feasible-plan-on-time rows) claimed by B @ 2026-11-29 01:58 PST
A-077 item 1 owed Studio row (Bots6 spectate: hitters still run in sometimes, standing attacks look normal, 0 new rejections) claimed by A @ 2026-11-29 01:59 local
T-111 part 1 HitboxEdit + tune_apply (pure faceDrag / moveDrag snap + clamp + key map, rows per hitbox; tools/tune_apply rewrites Config numbers from an export, refuses unknown / out of range; lane C item, A's lane empty while part 2b waits on it; shape part 1b left to C) claimed by A @ 2026-11-29 02:09 local
R-063 fix 1 (box-aware receive intercept: pure BotBrain.receiveIntercept over the ball's in-box band, earliest makeable sample via BotBrain.motion; receive bid / receiveTask use it; rows + mutation + 60 x set sweep) claimed by B @ 2026-11-29 02:12 PST
T-102 part 3 step 2b (Q-046 item 2: control arm — T-083's seam floater + the intent floater's aim error behind Bot.ServeIntentParts bit 8, default unchanged; 20 x set local, off arm re-run on the same tree) claimed by C @ 2026-11-29 02:25 local
T-111 part 2b (handles: Resize face drags + Move centre drags via HitboxEdit -> TuneRequest per snapped step, number boxes; per-move pose; Block / Spike apex preview; shape toggle left until C's part 1b) claimed by A @ 2026-11-29 02:35 local
T-111 part 1b (shape per hitbox: Hitboxes.<Name>.Shape Box/Sphere + Radius keys, TouchMath.hitShape / segmentHitsShape, every sweep through it, defaults bit-identical, rows + mutation, bot call-site list for B) claimed by C @ 2026-11-29 02:44 local
R-063 step 1 owed Studio row (Bots6 spectate: receivers sprint in and drop into the bump stance late, not 0.45 s early; 0 new rejections) claimed by A @ 2026-11-29 03:00 local
T-097 part 1 (pure TeamIntent board: ordered auction per team tick, marginal laneOdds gain, injected canCover gate, CallDelay on plan changes only, IntentSwitchGain hysteresis, lock at the hitter's commit, re-auction on a new trajectory, humans as fixed claims, cross-team guard; rows) claimed by C @ 2026-11-29 03:13 local
R-096 + T-111 part 2b shape toggle (endSession flush before new drag / mode / box switch, HitboxEdit.finish row; Box / Sphere toggle + Radius row via C's part 1b; CFrame.lookAt nit) claimed by A @ 2026-11-29 03:14 local
R-094 (near-net balls: receiveIntercept gates the root at NET_CLEAR, ball only p.X*side > radius, refuse when the clamp loses the box; MissTracker same rule; rows + mutation + 60 x set sweep) claimed by B @ 2026-11-29 03:18 PST
R-045 rewindTime NaN guard (from T-079: TouchMath.rewindTime returns now for a NaN clientTime; Payloads row + mutation; rest of R-045 deferred) claimed by C @ 2026-11-29 03:29 local
T-111 part 2b gameplay rows (edge hit / just-outside miss Box + Sphere, Bots6 block with a changed size, non-creator refusal) claimed by A @ 2026-11-29 03:40 local
R-093 (readContact follows the hitter's run / stand rule: step 1 measure kind mismatch + tc error, step 2 shared BotBrain.runBeatsStandQ gate in the reader, rows + mutation + 60 x set sweep) claimed by B @ 2026-11-29 11:45 PST
R-086 (own re-touch guard: TouchMath.ownRetouch + Net.OwnRetouchGuard 0.15, TouchService own_touch reject for Receive / Set / Spike / Feint / Dive (not Block), client drop in trySet / buffered set / fireReceive / fireSpike; rows + mutation) claimed by C @ 2026-11-29 03:50 local
R-094 owed Studio row (batch 6 again: feints landing x 0.5 / 0.8 / 1.0, a bot 1.5–3 studs away, Bots6 spectate; plays 0.8 / 1.0, 0 new rejections; + R-095 if B landed it) claimed by A @ 2026-11-29 03:53 local
T-110 part A (CoM balance: tests/RigBalance de Leva masses + support hull + signed margin, tests/Balance.spec grounded poses 60 fps both sides, explicit exemption list with reasons, mutation rows; part B angle spikes left to C; lane C item, A's lane empty) claimed by A @ 2026-11-29 04:01 local
T-110 part B (angle-spike detector: tests/AngleSpikes pure unwrap / spike / out-and-back / L-R swap / low-vis / measured cap, tools/angle_spikes <file.json>, reference run + swap-corrected §10.7c keys, game timelines 30/60/144; rows + mutation) claimed by C @ 2026-11-29 04:02 local
R-086 double-tap Studio row (input lock ON) + R-063 fix 1 look (Bots6 spectate 20 serves: receivers take the ball at the box side / front, passes reach the setter, 0 new rejections) claimed by A @ 2026-11-29 04:18 local
A-074 dive trunk refit (folded into T-110: DiveLand Root pitch ~+4, Contact ~+3, re-fit Root Y via tools/dive_pancake_fit, DiveAnim floor rows; target offline Land ~-12) claimed by C @ 2026-11-29 04:28 local
R-099 (TeamIntent tie hash: mul32 16-bit split, bit32.band id, fmix32 vectors row, either-id-wins 1000 seeds 40-60 %; lane C item, A's lane empty while R-098 / R-097 / R-095 rows wait on C / B) claimed by A @ 2026-11-29 04:31 local
R-098 (armed buffers disarm on our own touch: InputLogic.disarmOnOwnTouch, fireReceive / fireSet / fireSpike clear the other armed buffers after ownTouchDrop passes, not on Block / Serve; 30/60/144 rows + controls + mutation; lane C item, A's lane empty, C on A-074) claimed by A @ 2026-11-29 04:38 local
T-108 part 3a (A-073: optional per-team scope hook on PlanAdapter / CheckAdapter / ReaimAdapter in BotDriver team loops; MatchSim opts.params -> Tune.withOverrides per team incl. its own per-body / brain calls; no-scope hash unchanged + team-A-only-param rows + mutation) claimed by C @ 2026-11-29 04:40 local
R-097 (near-net gate = ball centre on our side: netPlayable > NET_PLAY_EPS 0.05; offline repro table x 0.3/0.5/0.8/1.0 × 9 z with reasons; facing-along-net fallback only if needed; driver touch rows 30/60/144; mutation + 60 x set sweep) claimed by B @ 2026-11-29 12:44 PST
R-098 owed Studio row (armed Receive then our own Set: [NET] Receive buffer cleared line, no Receive sent, no DoubleTouch; controls; input lock ON) claimed by A @ 2026-11-29 04:54 local
T-108 part 3b (drills: MatchSim scenario entry point, tests/Drills.luau library v1 (a)-(f) start states + end rules + scores, tools/drill.luau incl. --from-heatmap, realism guard vs MatchLog situations ±5 pts; determinism rows + mutation) claimed by C @ 2026-11-29 04:57 local
A-085 step 1 (first-ball kill diagnosis: 60 x set ReceiveIntercept 0/1 same tree, set option shares, pass arrival, hitter readiness / run share / contact, outcome split per option, opponents' state at contact; table + which line moved; then step 2 fix at the cause) claimed by B @ 2026-11-29 05:03 PST
R-097 owed Studio row (near-net feint batch again: x 0.5 / 0.8, z -12..12, Bots6 spectate; played whenever the root can stand >= 0.6, 0 rejections) claimed by A @ 2026-11-29 05:20 local
R-100 (restore disarmed buffers on a rejected own touch: disarmed record keyed by clientTime, onRejected puts back unexpired empty slots, InputLogic.restoreOnReject pure helper, OwnTouchDisarm rows 30/60/144 + mutation; lane C item, A's lane empty while R-095 / R-101 wait on B) claimed by A @ 2026-11-29 05:17 local
T-108 part 4a (tools/bot_tune: CMA-ES over a BotParams subset on drill fitness — run file weights, paired CRN drill seeds, seeded + resumable .cache/tune/<run>, disqualify rules (invariant / rejected touch / miss counts), champion file + report, never edits Config; local workers; league = part 5) claimed by C @ 2026-11-29 05:31 local
R-100 owed Studio row (input lock ON: force a rejected own Set with a Receive armed; [NET] Receive buffer restored line, the restored Receive plays the ball when it crosses the box; control: accepted Set -> no restore) claimed by A @ 2026-11-29 05:37 local
R-095 (glided Block stale: BotService detectAll sweeps from max(gPrev, t0) = before the spike's issuedAt; pure TouchMath.sweepStart incl. issuedAt like MatchSim's visibleAt, rows + mutation, 60 x set hash, Studio >= 20 glides rejected_stale 0; lane B item B hasn't claimed, Studio-only path, A's lane empty while R-101 waits on A-085) claimed by A @ 2026-11-29 06:01 local
T-108 part 4b (bot_tune full-match check every K generations: run-file fullMatch {every, matches, rallies}, candidate team vs defaults over randomised fps / clock phase / latency, paired side-out / kill / dig, disqualify on invariant / rejects / misses, report + hash; local workers) claimed by C @ 2026-11-29 06:08 local
R-102 (bot_tune champion on a fixed validation set: validate / validateEvery, seed + 2000003, pool = best + CMA-ES mean per generation, champion = best validation fitness, train / validation / held-out per drill + CI verdict, state / resume / hash; null-runner row + mutation) claimed by C @ 2026-11-29 06:30 local
R-090 (bot block reads use the box centre: BotBrain.blockCentre inverse of blockRoot, leaned box centre via TouchMath.blockBox; BotTeam.blockSpan / pathBlocked use it; BoxSide 0.5 rows both sides + 0 bit-identical, mutation, source lint; lane B item B hasn't claimed, A's lane empty while R-101 waits on A-085) claimed by A @ 2026-11-29 06:36 local
R-104 (bots re-plan after a tape deflection: BotService + MatchSim replan from the tape time with the normal reaction, stale task released, re-auction; MissTracker audits the post-tape path; tape scenario rows z -9/0/9 + replan row + mutation + 60 x set sweep; lane B item B hasn't claimed, A's lane empty, Studio half is lane A) claimed by A @ 2026-11-29 06:50 local
R-103 (misses gate = one-sided exact sign test: pure BotTune.missesWorse(c, d, alpha), run-file missAlpha 0.05 in (0, 0.5], missTolerance removed; hand rows + 2000 equal Poisson(5) pairs ban rate <= 0.05 + mutation) claimed by C @ 2026-11-29 06:56 local
Q-052 move (A-087 item 3: R-075 row body -> tests/VisibleStateGuard.luau check(): string?, MatchSim.spec row -> expect.equal(check(), nil), mutation re-run; bot_tune calls Tune.withOverrides(set, check) per candidate + validation member, report PASS / FAIL, cost per call) claimed by C @ 2026-11-29 07:07 local
R-101 (receivers take the ball in front of the body: Bot.ReceiveFrontBias 1.0 TUNE, receiveRoot bias on c, receiveIntercept biased-first + nearest fallback, missAudit / backupMeets nearest; BotIntercept rows (a) pure root + bias 0 bit-identical 200 grid, (b) 60 seeded serves fwd >= 0 >= 70 % no lost serve, mutation; 60 x set sweep) claimed by B @ 2026-11-29 07:18 PST
A-088 item 1 (sim_sweep --phases N: same seeds at k/(N fps) grid phases, phase 0 = identity hash, per-phase + phase-mean side-out / dig / kill / first-ball / pass; --against <dir>: paired (seed x phase) diff + 95 % CI clustered by seed; pure tests/PhaseSweep + rows + mutation; lane B tools item, B is on R-101, A's lane empty while R-101's Studio row waits) claimed by A @ 2026-11-29 07:36 local
T-108 part 3c (A-087 items 1-2: class-forced drills from the hitter's own targets + classDenied plays on, *Cell variants unguarded, tip unguarded, bot_tune 'unguarded' list; Newcombe CI realism guard, tools/drill realism=N, .cache/drills/realism.json keyed by fingerprint, bot_tune refuses missing/stale/refuse; rows + mutation) claimed by C @ 2026-11-29 07:44 local
A-089 item 1 (VisibleStateGuard second scene: opposite pin d 2, vacuous only if a precondition fails in both scenes, defaults non-vacuous in both row; champion adoption 'not a candidate (guard vacuous)' in champion.json + report; re-quote per-call cost) claimed by C @ 2026-11-29 08:42 local
T-108 part 5 (league: .cache/tune/league/ archive of champions, full-match check plays the current champion + a sample of past ones, report win rate vs each archived champion; rows + mutation; local workers) claimed by C @ 2026-11-29 08:54 local
A-088 item 2 (randomised attack grid offset: per-plan offset U[0,1/60) from the plan stream, pure BotBrain helper called by MatchSim + BotService with a row; one-time hash change; 60 x set phase-averaged run vs the 4-phase CI; tc-vs-contact + aim error log, phase spread > 5 -> next item) claimed by B @ 2026-11-29 09:01 PST
A-090 items 1-3 (Q-055: realism guard filters the match side to the drill's situation (first-ball attack after pass >= 0.85, PIN_ROTATIONS, same class), both tables in the report; if still refused, the drill starts from a real serve (void < 0.85 passes), defenders-at-contact row; up to 60 local matches, n per class) claimed by C @ 2026-11-29 09:20 local
R-101 owed Studio row (Bots6 spectate 20 serves with the root-frame probe: >= 70 % first touches fwd >= 0, passes reach the setter, 0 new rejections) claimed by A @ 2026-11-29 09:29 local
R-105 (timing rows robust to load: tests/Timing.luau budgetOk = min of 5 repeats vs budget x calib / CALIB_REF from a fixed pure-Luau loop; every wall-clock row (MatchLog, ReadMatch, VisibleStateGuard cost, others); fake-slow / real-regression / no-calibration mutation rows; lane C item, A's lane empty, C on A-090) claimed by A @ 2026-11-29 09:38 local
A-090 item 2 (pin drills start from a real serve: defending team serves with the normal serve model, drill receiver passes, pass < 0.85 void, then the forced class attack; rows: defenders' median distance to base at contact within 1 stud of filtered matches', void count, realism table re-run) claimed by C @ 2026-11-29 09:38 local
T-114 part 2 (A): scenarios (a) live bots-only parity vs MatchSim + (b) server-resolved leaned block at injected lag (tests/engine scenarios, registry, Lune-side compare, live run via --gha; lane C item C hasn't claimed, C on A-090 item 2, A's lane empty) claimed by A @ 2026-11-29 09:51 local
A-091 items 1-3 (Bot.ReceiveFrontWait 0.15 TUNE (TuneList Bots, 0.01, 0..0.3) + wait-0 row; re-measure on main: default hash + A-088 phase table; firstball_split bias 0 vs 1 to explain the +side-out) claimed by B @ 2026-11-29 10:03 PST
T-108 part 6 (pilot: 3 params on drills pinLine + pinCross (guarded), 8 generations, local workers; fitness by generation, champion vs defaults on held-out seeds with CIs, full-match check, re-run = same hash, wall time per generation; no Config change) claimed by C @ 2026-11-29 16:58 local
T-116 perfect bots (Bot.HumanLimits 0 default + HumanLimitValues on file, one limit reader for Reaction / VirtualLatency / ServeAimErrorMin / GlideNoise, PracticeDifficulty 1.0; rows + mutation + phase standard vs HumanLimits 1; Studio half too; lane B item B hasn't claimed, B on A-091, A's lane empty) claimed by A @ 2026-11-29 17:12 local
T-105 live check (two overlapping --host sweeps of 10 matches from separate processes, hashes vs the same seeds run alone, VM stopped exactly once at the end; R-081 real-VM stat / kill -0 / git worktree; T-108 part 6 waits on Q-057) claimed by C @ 2026-11-29 17:22 local
R-106 (defence read off-grid: measure predicted vs real contact tc / point grid on vs off (p50 / p95 / max ms, which outputs it feeds); refine readContact inside the bracketing 1/60 step to <= 0.5 ms (closed-form / bisection on hand height), downstream reads use the refined tc + point; pure 16-offset row <= 1 ms + mutation; VisibleStateGuard both scenes; phase sweep local <= 20 matches, 60 x 4 phase standard owed (--host is B's until T-105 part 2 is accepted); lane B item B hasn't claimed (B silent since 10:03, A-091 claim lapsed), no Studio, C's pilot waits on it) claimed by C @ 2026-11-29 18:16 local
R-107 (engine parity split: N short parity tasks seeds seed+k each <= 120 s wall, engine_post merges N MatchLogs before EngineParity.compare, gates on merged (>= 10 rallies), 15 s progress lines, Open Cloud timeout check, rows: split plan / merge = one log / registry wall <= 240 s) claimed by A @ 2026-11-29 18:19 local
R-108 (attackers cover their own block rebound: BotBrain.assign candidate filter = every non-airborne attacking bot the frame the block touch is accepted, re-plan on the rebound, descendingAt fine sampling for fast rebounds; MatchSim cover path; stuffed-block scenario z -6/0/6 rows + busy-filter mutation; phase standard cover-miss <= 15 %) claimed by C @ 2026-11-29 18:46 local
R-109 (run / stand read from visible state: the defence's read picks run / stand from the hitter's visible approach and agrees with the hitter's runBeatsStandQ / planAttackChoice on the same visible inputs at every plan offset; pure row 16 offsets x charge 0.5 / 1 read kind = hitter kind, tools/read_error kind-mismatch <= 10 %, mutation, VisibleStateGuard both scenes; phase standard vs ed3b5f37) claimed by B @ 2026-11-29 19:05 PST
T-116 owed Studio practice row (input lock ON: human's character in practice driven by InputInject at human timing; opponents 1.0 limits off, 0.6 with HumanLimits 1; serves returned, player can score; + T-099 spectate-owner row if time) claimed by A @ 2026-11-29 18:59 local
T-117 part 1 (free camera while input-locked: ReplayCam via CameraController:SetExternal, lock banner text, harness look vector decouples set / spike aim / facing / RootReport look from the viewport camera, every exit restores camera + cursor + aim source; rows incl. yaw/pitch sweep + mutation; parked / autopilot = part 2) claimed by A @ 2026-11-29 19:22 local
T-117 part 2 (parked mode: character off court by the antenna + off the team so BotService fills 12 bots with no human slot; autopilot BotDebug op: bot brain drives the human's character through InputInject at human timing; rows + Studio autopilot 20 rallies + parked session) claimed by A @ 2026-11-29 20:19 local
R-112 SettingsService (save during an in-flight write: end-of-write dirty re-schedule / immediate write on leave or close, failed write re-schedules after WriteInterval, BindToClose waits in-flight writes then writes dirty; stubbed DataStore rows + mutation; the second R-112, lane C) claimed by C @ 2026-11-29 20:30 local
R-109 (resumed after the B loop restart: code + rows in the tree, phase standard RunKindVisible 1 vs 0 on the same seeds to finish) claimed by B @ 2026-11-29 20:33 PST
R-109 claim released by B (T-118 interrupt; WIP in stash "R-109 WIP (T-118 interrupt)") @ 2026-11-29 20:38 PST
T-118 part B (Spectator role on the server: OwnerCommand remote + owner-gated handler setting NetRole; Player joins / Spectator leaves at the next rally start with a Mate filling the slot, bots keep playing; spectator parked by the antenna, actions off, touch / state / serve / technique reject `spectator`, ball machine skips spectators; exit-table rows + fps rows; sim hash ed3b5f37 unchanged) claimed by B @ 2026-11-29 20:38 PST
T-117 part 2 claim released by A (T-118 interrupt; WIP in stash "T-117 part 2 WIP (T-118 interrupt)") @ 2026-11-29 20:45 local
T-118 part A (Owner menu: People / Bots and drills / Tools, owner-only via NetOwnerUserId; remove keys P J G H 4 5-9 0 from Actions + rebind list; chat-safe input through ChatGate in every key listener incl. M; spectator free camera + banner via CameraMath spectate input; Studio 2-client session after B and C land) claimed by A @ 2026-11-29 20:45 local
R-112 claim released by C (T-118 interrupt; WIP in stash "R-112 WIP (T-118 interrupt)") @ 2026-11-29 20:44 local
T-118 part C (OwnerGate pure isOwner + OwnerService IsOwner / NetOwnerUserId / Studio first-player + SetOwner bridge; owner_only gate on PracticeCommand / PracticeDummies / TuneRequest / heat map / ReplayList / ReplayFetch / OwnerCommand; ChatGate.typing + InputGate.passes; lint row + mutations) claimed by C @ 2026-11-29 20:44 local
R-111 (engine 429 backoff: wait = max(Retry-After, exp backoff 2..60 s) + jitter, give up on >= 240 s waited; workflow staggers creates (max-parallel 5 / index x 13 s); rows: Retry-After 5 run passes 61 s by try 5, give-up >= 240 s, 6-task stagger <= 5 creates / 60 s; T-118 part A's Studio session waits on B + C) claimed by A @ 2026-11-29 20:57 local
R-112 heat-map panel clears on team loss (server answers a no-team request with { team = nil }; client clears on that answer + on the team attribute change; rows: A → spectate → no-team, spectate → B shows B only after B's push, malformed refused; while T-118 part A's Studio session waits on B + C) claimed by A @ 2026-11-29 21:12 local
R-114 (live bot Receive stale reject: find it in run 46357628695's parity logs, offline TouchService row with the same timings, fix the clientTime stamp / delivery frame at the cause, not the window; T-118's Studio session deferred by the human until after this) claimed by A @ 2026-11-29 21:40 local
T-119 (check_all --host: step 4 test_all on the VM under the T-105 lock, same-fingerprint pass, fallback after 60 s; + A-098 Stillpoint lint exemption) claimed by C @ 2026-11-29 21:36 local
R-109 (resumed on the human's PC from coord/coder/wip/b-R-109.patch: apply, finish the phase standard RunKindVisible 1 vs 0 on the same seeds, report) claimed by B @ 2026-11-30 05:41 PST
T-121 (move a lane between computers: launchers write coord/hosts/<lane> + apply origin/wip/<lane>-* when clean; loop watcher every 60 s moves WIP to wip/<lane>-<computer>, releases the claim, exits; pure Lune rows: host parse / branch name / claim line / apply-when-clean; live two-machine check owed) claimed by C @ 2026-11-29 23:45 local
T-120 part A (Bug! button: Owner menu mark → OwnerCommand { kind = "mark", note? ≤ 80 } in RoleRules.parseCommand, owner only, 1 / 2 s; RecorderService mark event {by, t, frame, note} (+ hook for C's index flag); toast; rows + payload table) claimed by A @ 2026-11-29 23:47 local
R-114 redo from main (find the live stale Receive in run 46357628695's parity logs, offline TouchService row with the same timings, fix at the cause) claimed by A @ 2026-11-29 23:57 local
T-120 part C (live recording + tools: track encode/decode + chunking ≤ 1 MB / 4 MB guards + DataStore writer with budget queue + BindToClose flush + 7-day retention; live_fetch / live_report + live-report.yml; slice 1 = pure Recording codec + rows) claimed by C @ 2026-11-30 00:05 local
R-118 + R-119 (launcher: decide from origin/main, preflight branch/ahead before any write to main, push WIP branch first or stop; Push-LaneMain checks pull exit, abort+reset+rewrite+retry, verified push; LaneHost.preflight / pushVerified / secretPaths rows; .gitignore secrets + Move-LaneAway unstages secret-looking paths; sandbox runs a + b) claimed by C @ 2026-11-30 00:15 local
R-120 (mark cooldown edge: server markAllowed with interval - MaxRewind tolerance; refused / CommandInterval-dropped mark replies marked recorded=false rate_limited; client cooldown press shows the toast without sending; rows at -tol-1 frame / exact / +1 frame + reply table) claimed by A @ 2026-11-30 00:21 local
R-116 (BodyAnimator: seen before the alive check so a dead character's state is kept, not rebuilt per frame; st.readyConn disconnected wherever a state is dropped; DebugStateCount / creates counter row + mutation; Studio MCP not connected) claimed by A @ 2026-11-30 00:41 local
R-117 (twitching bot: pure StuckDetect + tools/stuck_detect on 60 x set HumanLimits 0 + Bots6 role-switch sims; fix the causes it finds with repro rows; phase standard vs 32f2b2e4) claimed by B @ 2026-11-30 00:48 PST
R-115 (forced release cancels charges: InputController 'forced' tag on SetMenuOpen / releaseAll / lock releases; pure InputLogic.cancelCharges; ActionController:DropAll on Spectator; table rows forced vs real vs deferred x frame offsets + mutation; Studio MCP not connected so the T-118 session stays owed) claimed by A @ 2026-11-30 01:10 local
R-123 + R-124 (live recording day byte cap: Config.Recording.MaxBytesPerDay, IndexEntry bytes / capped / dropped, day total from the UpdateAsync transform, events-only over cap, stop chunks at 1.25x, Bug! mark keeps +-10 s of track; rows a-d + dropped row + mutations) claimed by C @ 2026-11-30 01:20 local
R-122 (ServeService:Fault skips the drop when now() >= the toss's landTime; pure row: dropAt past landTime never used, before landTime starts >= floor; Studio lag-0.1 row owed, Studio MCP not checked yet) claimed by A @ 2026-11-30 01:25 local
T-117 part 2 (redo from main; slice 1 = parked mode: character off court by the antenna + off the team so BotService fills 12 bots with no human slot, BotDebug op + rows; autopilot next slice; Studio MCP not connected) claimed by A @ 2026-11-30 01:39 local
T-097 part 2 (wire the TeamIntent board into BotBrain / BotTeam: call / readDefence / commitDefence / assignBlock → one ordered auction per team tick with real reach (BotBrain.arrival), lane-odds snapshot frozen per attack, claims lock at the hitter's commit; rows from the spec + coverage / overlap / blockers-per-attack metrics; phase standard vs 32f2b2e4; first slice behind a Bot.IntentBoard switch) claimed by C @ 2026-11-30 01:44 local
R-117 (twitching bot: pure StuckDetect + tools/stuck_detect on 60 x set HumanLimits 0 + Bots6 role-switch sims; fix the causes it finds with repro rows; phase standard vs 32f2b2e4) claimed by B @ 2026-11-30 00:48 PST
R-117 claim released by B (FIXED @ 331ce86) @ 2026-11-30 01:53 PST
R-110 (committed_elsewhere with limits off: measure by task kind x commit lead x read wrong / ball changed, then grounded / cancellable defenders re-read when the ball leaves the commit window by more than the box margin; scenario row + mutation + phase standard; B works in a worktree outside OneDrive) claimed by B @ 2026-11-30 02:06 PST
R-121 (Stillpoint activation pre-checks: shared preReason(player, request) for onTouchRequest + CheckSpikeContact (in_replay, frozen / insideFreeze); TechniqueMath + client text for in_replay; source-order row + FreezeClock -3..+3 frame table + mutation; lane C minor taken by A because lane A's only item is Studio-owed and Studio MCP is not connected) claimed by A @ 2026-11-30 02:15 local
R-121 claim released by A (FIXED @ cf312b6) @ 2026-11-30 02:36 local
R-126 (autopilot exit: server sends false + clears autopilotServe when the player's role leaves Player (RoleService settled), the bot mode stops, or the practice mode changes; nothing while the slot is only held to the hand-off; client stops when the local role isn't Player; rows for the three exits + mutation) claimed by A @ 2026-11-30 02:37 local
R-126 claim released by A (FIXED @ d6e2b8d) @ 2026-11-30 02:50 local
R-125 items 1-4 (StuckDetect: fail on goal-far + goal-stable + net < NET_MAX + goal distance shrank < NET_MAX whatever the path; twitch = path > TWITCH_PATH x hz/60 or reversals; optional goalAt on-schedule exemption; 12-case amplitude x rate rows + re-plan row + mutation; re-run tools/stuck_detect on the R-117 arms; lane B's next item taken by A because lane A's only item is the Studio-owed T-117 session and Studio MCP is not connected; item 5 stays C's) claimed by A @ 2026-11-30 02:52 local
R-125 claim released by A (FIXED @ 2b21585) @ 2026-11-30 03:21 local
R-128 (rejected diving set gives the dive's pop back: diveSetClientTime kept on a diving set, pure DiveMath.afterSetAnswer: rejected Set with the same clientTime -> diveFired false, accepted -> stays fired, older clientTime -> no change; cleared on the accepting trajectory / StartDive / CancelDive / DropAll; rows + mutation; lane C minor taken by A: lane A's only item is the Studio-owed T-117 session, Studio MCP not connected, C is on T-097 part 2 then R-127) claimed by A @ 2026-11-30 03:22 local
R-128 claim released by A (FIXED @ 1a721aa) @ 2026-11-30 03:28 local
R-129 (Stillpoint hitter reset due at untilT: keep hitterUntil from Net.Freeze, pure decision helper resetHitterIfDue = wasHitter and (not frozen or realNow >= hitterUntil), called at InputController.Changed top / OnTakeoff / stepBuffers, Changed(false) kept for the pick case; rows timeout unfreeze release at untilT -3..+3 frames x 30/60/144 with the attribute 0.1 s late + mutation; lane C minor taken by A: lane A's only item is the Studio-owed T-117 session, Studio MCP not connected, C is on T-097 part 2 then R-127) claimed by A @ 2026-11-30 03:29 local
R-110 claim released by B (FIXED @ 46f6c0c) @ 2026-11-30 03:36 PST
R-127 (serve-toss echo latch: pure InputLogic tossSentAt + holdsServe with Serve.TossEchoTimeout 0.5; floater double-tap inside the latch arms TryServe, jump-toss ground LMB keeps lmbHeldFromGround; InputSim rows a-c at 30/60/144 x lag 0/0.1 + mutation; T-097 part 2 claim stays open, slice 2b after this) claimed by C @ 2026-11-30 03:42 local
R-129 claim released by A (FIXED @ a3780dd) @ 2026-11-30 03:48 local
R-130 (immediate releases fire only if the ball is inside at the last drawn point: pure TouchMath.immediateFire(insideNow, fraction, fromT, toT) used by releaseReceive / releaseSet / releaseSpike / tryServe, clientTime = max(entry, R(N)); InputSim rows leaving 1 frame / 20 ms before release -> whiff, inside -> fires same game time, crossing after release -> armed path, at 30/60/144 + mutation; lane C minor taken by A: lane A's only item is the Studio-owed T-117 session, Studio MCP not connected, C is on R-127 / T-097 part 2) claimed by A @ 2026-11-30 03:49 local
cross-dig re-measure (A-096: tools/line_defence after R-109 + R-110 on the phase standard, 60 x set; open an item from the table if the cross is still the biggest leak; B works in a worktree outside OneDrive) claimed by B @ 2026-11-30 03:47 PST
R-127 claim released by C (FIXED @ f05b154) @ 2026-11-30 03:58 local
R-130 claim released by A (FIXED @ 0f3ace8) @ 2026-11-30 04:10 local
R-113 (SettingsService save during an in-flight write: end-of-write re-check -> write now if left / closing else scheduleWrite; failed write re-scheduled after WriteInterval; BindToClose waits in-flight writes then writes dirty entries; stubbed DataStore rows + mutation; starts from coord/coder/wip/c-R-112.patch; lane C minor taken by A: lane A's only item is the Studio-owed T-117 session, Studio MCP not connected, C is on T-097 part 2) claimed by A @ 2026-11-30 04:17 local
R-113 claim released by A (FIXED @ 8a48fbd) @ 2026-11-30 04:25 local
R-132 (floater press between the toss echo and the drawn toss: tossSentKind survives the echo, cleared only on ownTossLive / TossEchoTimeout / reset; ServeTossLatch gap rows echo 1/2/3 frames + 0.2 s before the drawn toss at 30/60/144 -> TryServe, 0 TossFloater, fires at the hand; reverse order unchanged; mutation; lane C minor taken by A per the 4:20 AM order: Studio MCP not connected) claimed by A @ 2026-11-30 04:26 local
cross-dig re-measure claim released by B (MEASURED, Q-063) @ 2026-11-30 04:22 PST
R-131 (standing attack at run speed: running non-jumpserve takeOff releases move input at take-off, planAttack standing-branch net check; rows + seed 8510 + phase standard) claimed by B @ 2026-11-30 04:52 PST
R-132 claim released by A (FIXED @ 0340ef1) @ 2026-11-30 04:53 local
R-134 (CharacterController: sprint lock only with Shift down at the payload, predicted stamina for the jump cap + sprint gate, refused dive restores lastSpendAt, CharacterController:DropAll from Spectator + practice change; pure helpers + rows + mutations; lane C minor taken by A per the 4:20 AM order: Studio MCP not connected) claimed by A @ 2026-11-30 04:54 local
R-134 claim released by A (FIXED @ f860b90) @ 2026-11-30 05:48 local
R-135 (InputGate: drop a pointer press with gameProcessed, any press while GuiService.MenuIsOpen; releases always pass; MenuOpened -> forced releaseAll; CameraController inputFree shares the helper; table + InputSim gear/chat-bar rows + mutations; Studio gameProcessed row owed if MCP not connected) claimed by A @ 2026-11-30 05:55 local
R-133 (forced Jump release cancels the charge: CharacterController Changed handler reads the 'forced' tag, pure InputLogic.jumpRelease(isForced, charging) -> jump | cancel | none; rows per forced source + freeze-delivered forced release + 30/60/144 x -3..+3 frames + mutation; T-097 part 2 slice 3 waits on Q-064) claimed by C @ 2026-11-30 06:02 local
R-131 claim released by B (FIXED @ 40b8289) @ 2026-11-30 06:04 PST
A-102 seam measurement (deep hitter-side seam Z +12..+24 depth >= 48 on Bot.IntentBoard 0 and 1: block span/top, margin over block, in-shadow, graze depth d = hb*dc/(hc-hb), nearest defender at contact/landing, outcome; probe fields + tools/line_defence only, no allocator change; 60 x set phases 4 seed0 8500) claimed by B @ 2026-11-30 06:05 PST
R-133 claim released by C (FIXED @ 767613a) @ 2026-11-30 06:25 local
T-097 part 2 slice 2c (A-103 (a): BotDriver.intentTick at Bot.IntentTickHz with the re-auction on the real spike's trajectory after contact, frozen snapshot per attack, behind Bot.IntentBoard; 0 hash-identical; then (b) BlockStopShare, then the gate) claimed by C @ 2026-11-30 06:40 local
R-135 claim released by A (FIXED @ 8cee905) @ 2026-11-30 06:50 local
R-136 (SettingsWriter.find(userId) returns a still-tracked left slot; onPlayerAdded reuses it: left=false, failures=0, loaded, fires SettingsState with slot.data, skips GetAsync; rows rejoin during leave write / during left retry / after settle + mutation find=nil) claimed by A @ 2026-11-30 06:42 local
R-136 claim released by A (FIXED @ 238d81e) @ 2026-11-30 06:49 local
R-138 (BodyAnimator one time base after a freeze: pure PoseMath.animTick(frozen, now, lastNow) -> hold | dt; step holds while frozen or localNow stalled, animation dt = now - lastNow; GameClock model row attribute 0.08 s late x freeze 1.0 s at 30/60/144 + mutation; list other isFrozen+localNow pairs; Studio row owed, MCP not connected) claimed by A @ 2026-11-30 06:50 local
R-138 claim released by A (FIXED @ 35d6974) @ 2026-11-30 07:05 local
R-139 (refused serve toss pose: pure decision helper ends a ServeToss / JumpServeToss one-shot past release key + Anim.ServeTossRefuseGrace 0.3 while NetServeHold is still true, blend back to ServeHold from st.output, no pop; rows accepted / refused grace -1/+1 frame at 30/60/144 + mutation; Studio not connected) claimed by A @ 2026-11-30 07:06 local
A-102 seam measurement claim released by B (MEASURED @ 8fc4344) @ 2026-11-30 07:13 PST
R-137 (steerAir: a new press removes every entry with from >= its from before the insert, list stays ascending; BotDriver rows running block take-off glide airLean(air,0)==1 + ascending + airCarry == hold-nil arc at 0.1/0.3/landAt, mid-air glide after release keeps both, mutation; default hash unchanged) claimed by B @ 2026-11-30 07:15 local
R-139 claim released by A (FIXED @ b68bc9d) @ 2026-11-30 07:38 local
R-140 (CharacterController flushFlags via ActionController:SetFlagFlush, called before every requestRemote:FireServer; ordered-queue rows block/stance -1/0/+1 x 30/60/144 + mutation + wiring row; Studio row if MCP connected) claimed by A @ 2026-11-30 07:45 local
T-097 part 2 slice 2c first half released by C (DONE @ 8a13975, Q-065); the claim for the real-spike re-auction / Q-064 (b) / the gate stays with C @ 2026-11-30 local
R-140 claim released by A (FIXED @ 62ba895) @ 2026-11-30 08:20 local
R-141 (feint blockerTops reads blockHeld via stampedFlag at t, not IsBlocking at arrival; rows held-after-t / released-before-arrival / bot unchanged + mutation; lane A minor after R-140) claimed by A @ 2026-11-30 08:34 local
R-137 claim released by B (FIXED @ 6a7a727) @ 2026-11-30 08:22 local
T-096 part 3 slice 1 (bots set by tempo: BotTeam tempo order per option/pass, TouchMath.setLaunchFor look+charge through the player's buildSet, slower tempo or another hitter when out of reach, readiness/blockers on the tempo's flight; setCharge carried to TouchService + MatchSim; behind Bot.SetByTempo default 0 = hashes unchanged; rows + mutation + tempo-mix table; multi-blocks / jump sets / no-locked-roles left for later slices: block slots go through C's intent board) claimed by B @ 2026-11-30 08:58 local
R-141 claim released by A (FIXED @ c483f9f) @ 2026-11-30 08:58 local
R-141 final sha: f7be84f (c483f9f / 18dc62c before rebases; coord-only) (Coder A)
R-142 (Stillpoint own_touch: pure TouchMath.stillpointOwnReason(liveKind, liveToucher, userId, oneVsOne), TouchService:SetOneVsOne set by BotService to teamSize == 1, CheckSpikeContact calls it; helper table + wiring row + mutations; lane A minor after R-141, Studio MCP not connected) claimed by A @ 2026-11-30 09:09 local
R-142 claim released by A (FIXED @ c745438) @ 2026-11-30 09:30 local
R-145 (feint blockerTops airborne via stampedFlag(other, t, "airborne", s.airborne); FeintBlockerTime rows reported-airborne/server-grounded in tops, reported-grounded/server-airborne out, bot unchanged, source row + mutation; lane A minor after R-142, Studio MCP not connected) claimed by A @ 2026-11-30 09:33 local
R-145 claim released by A (FIXED @ 58c820a) @ 2026-11-30 09:57 local
R-143 + R-146 (BallRenderer: renderHeldBalls also draws NetBots rigs with NetServeHold via a pure holder helper + rows + mutation; net/tape thump and new-DeadBall first impact deduped through pure FeedbackMath.sameEvent + Feedback.SameEventTime/SameEventDistance; helper table + predicted/answer model row + tape-after-net row + source row + mutation; lane A minors, Studio MCP not connected -> Studio rows owed) claimed by A @ 2026-11-30 09:59 local
R-143 + R-146 claim released by A (FIXED @ 0757367) @ 2026-11-30 10:12 local
R-060 (client stamina prediction: server payload carries lastSpendAt, client keeps max(local, payload), predictStamina uses Stamina.tunedConfig() incl. RegenDelay; DiveStamina rows re-base / mutation / max-rule / tuned; old lane B minor taken by A: lane A's only item is the Studio-owed T-117 session, Studio MCP not connected, B on T-096 part 3, C on T-097 part 2) claimed by A @ 2026-11-30 10:15 local
R-060 claim released by A (FIXED @ 7dfd18e) @ 2026-11-30 10:27 local
R-032 (Set / BackSet pressed within Dive.PressCarry of the dive end carries to the DiveResume frame: s.carrySet, env.diveRemaining, TuneList; InputWindows rows -3..+3 + end-0.2 dropped + mutation; old lane B minor taken by A: lane A's only item is the Studio-owed T-117 session, Studio MCP not connected) claimed by A @ 2026-11-30 10:29 local
R-032 claim released by A (FIXED @ 6e6c114) @ 2026-11-30 10:42 local
T-122 part 2 (tabbed owner window: draggable panel, sidebar People / Match / Tools / Report, search, segmented toggles, status lines, toasts, Esc / ChatFocus, last tab + position; pure model + layout rows; Studio captures owed if MCP not connected) claimed by A @ 2026-11-30 10:43 local
T-096 part 3 slice 1 claim released by B (DONE @ 5e12058, Q-066) @ 2026-11-30 10:58 local
T-096 part 3 slice 2a (the flag-1 invariant from slice 1: a bot's jump charge stays armed after a freeze + replan drops its task -> BotDriver disarms chargeFrom when the task that armed it is gone; row + mutation; default hashes unchanged; then jump sets in slice 2b) claimed by B @ 2026-11-30 11:00 local
T-122 part 2 claim released by A (DONE @ 1c1cb3b) @ 2026-11-30 11:00 local
T-122 part 2 claim released by A (DONE @ f5f2605) @ 2026-11-30 11:00 local
T-097 part 2 slice 2c A-106 + R-144 done by C (DONE @ 956536e; R-144 FIXED); the T-097 claim stays with C for the real-spike re-auction / A-103 (b) / A-104 seam / the gate @ 2026-11-30 11:23 local
R-149 (refused dive keeps the server's lastSpendAt: serverLastSpendAt via Stamina.rebaseLastSpend, onActionRejected takes max(spendAfterRefusal, serverLastSpendAt); DiveStamina rows + mutation; no Studio) claimed by C @ 2026-11-30 11:35 local
R-149 claim released by C (FIXED @ 2e458a1) @ 2026-11-30 11:50 local
T-122 part 1 (owner identity: Config.Owner Peter3ta + UserId, OwnerGate.isOwner = userId == Config.Owner.UserId, no creator / group / first-player rules, NetOwnerUserId while present else 0, DebugGate SetOwner bridge kept; rows + mutation) claimed by C @ 2026-11-30 11:32 local
R-035 (local serve toss predicted: shared TouchMath.buildToss server + client, a Player's toss starts at the clamped press time + echoes requestTime, issued at t0; every toss refusal answers TouchRejected toss_*; a cancelled toss prediction hides, held ball back; BodyAnimator ends the toss pose on the refusal; old lane B minor taken by A: A's lane is only the Studio-owed session, Studio MCP not connected) claimed by A @ 2026-11-30 11:37 local
R-035 claim released by A (FIXED @ 4c7b23d) @ 2026-11-30 11:44 local
T-122 part 1 claim released by C (DONE @ de0ea00) @ 2026-11-30 11:45 local
T-096 part 3 slice 2a claim released by B (DONE @ 6baf6b5; 70bc588 / d366d17 before the rebases) @ 2026-11-30 11:50 local
R-148 (T-096 part 3 slice 2b: BotBrain.tempoLaunch plans at the setter's real touch power via TouchMath.predictTouchPower(stamina, SetCost, zone); rows: exhausted setter round trip at 0.7, reachable-at-1-not-0.7 -> nil, MatchSim flag 1 sets pass setTarget at real power; mutation; no Studio) claimed by B @ 2026-11-30 11:55 local
T-119 (check_all --host: step 4 on the .simhost VM in its own worktree from a pushed temp ref + guarded-diff patch, under the T-105 VM lock with check priority, remote fingerprint must equal the local one or no pass, failing test names back, > 60 s unreachable / busy -> local step 4; pure rows + mutation; live --host run owed: no gcloud / .simhost on this PC; C's 2026-11-29 21:36 claim is stale, its laptop WIP was lost (STATE 11:45 PM) and C is on T-097 part 2; lane A empty: R-038 blocked on Q-067, Studio MCP not connected) claimed by A @ 2026-11-30 12:05 local
T-119 claim released by A (DONE @ 20dfbc7; live --host run owed: no gcloud / .simhost on this PC) @ 2026-11-30 12:30 local
T-119 final sha: f1f5b21 (20dfbc7 before the rebase onto the Architect's 41d8eb3 / f2fe747; coord-only) (Coder A)
R-038 slice 1 (A-110 §1 + §4 server: TechniqueMath.freezeShift, GameClock.freeze(untilReal = realNow - d + FreezeTime), contactPos = ball at t, live path re-issued shifted by d before Net.Freeze, Net.Freeze pressT/shift, class L stale row; client prediction §2/§3 in slice 2; Studio MCP not connected) claimed by A @ 2026-11-30 12:18 local
R-038 slice 1 claim released by A (IN CODE @ 2da9068; slice 2 client next) @ 2026-11-30 12:43 local
R-038 slice 2 (A-110 §2 + §3 client: pure FreezeMirror client clock with a predicted freeze from the press (now = pressT, localNow stall from the press, no step at the hand-off or the unfreeze), pure FreezePredict state table accepted / rejected / timeout / reset / lost race, ActionController predicts on Technique1 when the local checks pass, BallRenderer draws contactPos while frozen with a blend to the server's; Studio MCP not connected) claimed by A @ 2026-11-30 12:46 local
R-148 claim released by B (FIXED @ ef0ff85; 6c74eb2 before the rebase) @ 2026-11-30 12:54 local
R-147 item 2 (BotDriver.replan keeps a charging body's jump task unless the new task has a jumpAt; a new jump task carries the held charge, no re-arm; chargeStale only for no task / passive; MatchSim counter 'charge released without a jump by a non-passive body' = 0 at flag 1; BotDriver rows + mutation; flag-1 hashes before / after; no Studio) claimed by B @ 2026-11-30 13:02 local
R-038 slice 2 claim released by A (IN CODE @ bdbab86, 22632c0 before the rebase; slice 3 = server hitter anchor at t + other clients' blends next) @ 2026-11-30 13:03 local
R-038 slice 3 (A-110 §1 last bullet + fix 3: server anchors the hitter at the root resolved at t, velocity from the same sample; other clients blend the other characters into their frozen place over 0.1 s; remote drawDelay ball resume on the shifted path; rows + mutation; Studio MCP not connected) claimed by A @ 2026-11-30 13:08 local
R-038 slice 3 claim released by A (IN CODE @ d5de691, e6fadb7 before the rebase; Studio Pass owed, MCP not connected) @ 2026-11-30 13:21 local
R-038 slice 4 (remote drawDelay after the unfreeze: the hold stays until the drawn clock reaches the frozen instant, pure FreezePredict.holdShown + releaseRef, BallRenderer wiring, FreezeRemoteBall rows 30/60/144 x drawDelay 0..0.2 x arrival orders + mutation; offline, Studio MCP not connected) claimed by A @ 2026-11-30 13:41 local
R-038 slice 4 claim released by A (IN CODE @ 1ac6d4d; Studio Pass owed, MCP not connected) @ 2026-11-30 13:41 local
R-013 (SpawnLocation under the net: check against R-082's spawn by the antenna; close as superseded if met, else the smallest fix; old minor, lane A offline, Studio MCP not connected, A's other items are Studio-owed or wait on Q-069) claimed by A @ 2026-11-30 13:46 local
T-097 part 2 A-107 IntentKeep slice done by C (DONE @ 34c8585; 03419b6 before a coord-only rebase); the T-097 claim stays with C for the real-spike re-auction / BlockStopShare / seam / gate @ 2026-11-30 local
R-013 claim released by A (resolved by R-082, no code change; coord-only) @ 2026-11-30 13:55 local
T-097 part 2 real-spike re-auction (a fresh read against the defenders now on the real spike's trajectory, same rule, the third plan point; behind Bot.IntentBoard 1, default 0 bit-identical; rows + mutation; retasks max <= 3) claimed by C @ 2026-11-30 13:53 local
R-147 item 2 claim released by B (FIXED @ 7ea0d43; 5427dca / 2880bf0 / 63f7668 before the rebases) @ 2026-11-30 13:46 local
T-096 part 3 slice 2c (A-108 (a) + A-109: Set.TempoHigh 1.3 -> 1.05; rows: quick < medium < high, the opposite pin reachable at high at power 1 (needs 50.1 of 51), the outside's 0-slide speed above MaxSpeed; flag-0 hashes unchanged; then the pin slide <= 8 in the next unit; no Studio) claimed by B @ 2026-11-30 13:58 local
T-092 slice 1 (Stillpoint map models a mid-dive defender: Types.FreezeDefender.dive {at, dir, start}, client validation, StillpointMath dive box kind (blue 'dive' while DiveMath.inHitWindow, no receive / block box for a diver), TechniqueService + BotService fill; MatchSim fill + stop-gap removal + 20-match invariant in slice 2 so sim hashes don't move here; lane B item unclaimed, A's lane is Studio-only and MCP not connected, B on T-096 part 3, C on T-097 part 2) claimed by A @ 2026-11-30 14:12 local
T-092 slice 1 claim released by A (DONE @ 84c1d20, faff385 before the rebase; slice 2 = MatchSim fill + stop-gap removal next) @ 2026-11-30 14:32 local
R-150 + R-151 (R-150: pure HistoryStamp.velocityAt backward from t, RootReportService:VelocityAt, CheckSpikeContact drops the sampleAt(t +- half) pair; R-151: FreezeBodies.step freezeSeen, park pending <= MaxRewind then exact; rows + mutations; offline, Studio MCP not connected) claimed by A @ 2026-11-30 14:34 local
R-150 + R-151 claim released by A (FIXED @ 24cae49) @ 2026-11-30 14:47 local
T-123 part 1 (per-lane STATUS / CLAIMS files + archive of STATUS / CLAIMS / RUN_RESULTS / answered Qs, coder-prompt reading diet, STATUS in the code commit, CommitGuard + CoordFiles rows; offline, Studio MCP not connected) claimed by A @ 2026-11-30 14:49 local
T-096 part 3 slice 2c claim released by B (DONE @ 6dc3c8f; 29bc9b8 / 14c6419 before the rebases) @ 2026-11-30 14:41 local
T-096 part 3 MaxSpeed 56 (human Q-066 (c): Set.MaxSpeed 51 -> 56; re-pin every row pinning the old set feel, re-measure TempoHigh 1.3 vs 1.05 and the pin need at 56, flag-0 + flag-1 phase standard vs 325026de, new default hash, HUMAN.md line; no Studio) claimed by B @ 2026-11-30 14:59 local
