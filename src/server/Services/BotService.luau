--!strict
-- BotService (T-082 + R-044): practice bots, server-driven characters on side B that receive / set / spike / block /
-- dive / serve. Practice only (Config.Practice.Enabled).
--
-- Key 4 (Net.PracticeDummies { mode }, PracticeController) cycles PracticeMath.Opponents: Off -> Dummies (T-068's static
-- dummies, DummyService) -> Bots1 -> Bots3 -> Bots6 -> Off. Bots mode stops the practice ball machine
-- (PracticeService:SetMode Off) and plays rallies with the player who chose it (team A, side -X) against the bots
-- (team B, +X). Choosing a machine mode (keys 5..0) while bots are out removes them.
--
-- T-083 in-game + A-047 fair teams: BotsN = N opponents (Bot1..N) and N - 1 teammates (Mate*, team A) around the
-- human in lineup slot 2 (1 in 1v1). Both teams run BotBrain.assign / BotTeam (6v6: 5-1 roles, rotation, W receive,
-- ball calling, set choice, block, attack by intercept margin, seam serve) with their own difficulty: teammates 1,
-- opponents Tune Bot.PracticeDifficulty. The human is a team-A view for ball calling (its task is never applied) and
-- owns a ball while it holds the bump stance near a teammate's contact spot (yieldToHuman; R-057: its touches already
-- in the latency queue are dropped). Side-outs rotate the
-- winner (serverIdx); the slot in position 1 serves (the human when it is its slot). Spike aim = BotBrain.attackAim
-- against the opponents (incl. the players), skipping paths their block boxes touch (as MatchSim).
-- R-052: Workspace attribute NetPracticeOpponents (PracticeService: NetPracticeMode) is the label's only source.
-- R-056 more humans, T-118 roles: team A's humans are the players whose NetRole is Player (RoleService); joining is
-- the role (no key). When Bots starts every Player joins; after that the hand-off at each rally start
-- (RoleRules.handoff) drops the Spectators (a Mate fills the slot, RoleService parks them) and adds the Players not
-- on the team yet (no respawn). Lineup slots PracticeMath.lineup / nextHumanSlot (2, 3, ..., then 1). Every human
-- spectating = N bots on team A too (bots-vs-bots); Bots only ends when the last player leaves the server. Each human
-- is a team-A view (humanViewOf: position from its root reports, R-057); a parked spectator is nobody's view.
-- Workspace attribute NetPracticeHumans = the humans on team A (the label's "you + friend").
--
-- Bots are Actors (server/Actor.luau): TouchService, PlayerStateService and ServeService judge them with exactly the
-- player code (history, rewind, root checks, hitboxes, stamina, Zone, builders). Nothing in those services knows a bot
-- from a player except where the body is read (a bot's grounded / airborne flag is its body model's).
--
-- R-044 virtual latency: everything a bot "sends" (touch request, ActionState, serve toss, its take-off / landing
-- edge) is queued at the bot's decision time and delivered Bot.VirtualLatency (TUNE) later to the same handler a
-- client's message reaches (BotLatency). Touch requests carry the decision time as clientTime, so a bot is rewound and
-- loses contested balls exactly like a human with that ping. Rejections are logged "[NET] Bot <name> <kind> rejected
-- <reason> (t ...)".
--
-- Body (kinematic, like tests/MatchSim): the rig's root is anchored and set every Heartbeat from the body model, at
-- BotBrain.STANDING_Y when standing. Walk / sprint at Movement.WalkSpeed / SprintSpeed toward the task goal (sprint
-- drains stamina through ActionState), floated jumps with the same JumpMath launch players use (BotBrain.launchVy /
-- rise / airTime: charge, standing / running), dives along DiveMath.predictedRoot. Bots never cross to side A.
-- Bots stand still while the world is frozen (game time stops; Stillpoint, R-039): their roots are anchored.
-- R-048: BotService:GetFreezeDefenders gives the freeze payload every bot's body state (the Stillpoint map sees them).
--
-- Brain: src/shared/BotBrain (pure, shared with tests/MatchSim). A new plan for every new ball trajectory (touch,
-- bounce, toss). Touches are found like a client finds them: the hitbox of the bot's current root swept over the
-- ball's move this frame (tolerance 0, entry time interpolated); one request per kind per trajectory.
--
-- Stillpoint (T-082, human 2:33 AM): an attack task with `stillpoint` (BotBrain.assign: off cooldown and 20 % of
-- attacks until T-083) sends Net.TechniqueRequest's payload { slot = 1, clientTime, root } instead of the spike touch
-- at the moment the spike hitbox would touch the ball, through the latency queue, to TechniqueService's own handler
-- (SetTechniqueHooks): the same checks as a player (cooldown, airborne, in range, not frozen). Bots always get the real
-- cooldown. On the freeze (OnFreeze) the hitter bot builds the same StillpointMath.coverage map the client draws
-- (defendersFromPayload of the freeze payload, the client's gravity / float), picks with StillpointMath.botPick
-- (Bot.Difficulty 1: the open cell with the largest margin; lower: Bot.StillpointRedChance open / else covered), and
-- after a think delay (Bot.StillpointThinkMin..Max, real time) queues the pick; real-time messages are delivered by
-- real time (game time stands still in the freeze). `[NET] Bot <name> Stillpoint pick ...` logs the cell and margin.
--
-- Rally (practice): Rules.applyTouch on every BallService.Changed (faults are logged and decide the point; the ball
-- plays on), Rules.pointWinner on BallService.Landed, "[NET] Bots rally over: <reason> -> point <team> (A-B)". The
-- winner serves Practice.Interval later: a bot (rotating) walks to its serve spot and serves after Bot.ServeDelay
-- (BotBrain.serveTask: floater or jump serve), or the player gets the ball at the side A spot (PracticeService).
--
-- Bots' poses go out like a player's: ActionState pose -> character NetPose (BodyAnimator), plus the rig attribute
-- NetBotAir (their airborne flag; a remote player's Humanoid state isn't usable on an anchored rig). Rigs live in
-- Workspace.NetBots, attribute NetBotId = the bot's (negative) UserId.
--
-- Debug bridge (Studio only): ServerStorage.NetDebug.BotDebug (BindableFunction (op, a?, b?, c?) -> any):
--   "mode", name [, userId [, spectate]]  set the opponents (as the owner menu for that player; default the first
--                                player); spectate = true (T-083 Pass): that player's role is set to Spectator first
--   "list"                       { { id, name, pos, airborne, task, defence, goal, team, facing, lean } }
--   "place", id, Vector3, facing? put a bot there (X / Z; standing), clears its task; facing (T-114 part 2) optional
--   "velocity", id, Vector3, s   walk with that flat velocity for s seconds (no task)
--   "jump", id, t, { charge, block, running }   take off at game time t (block = hold the block in the air)
--   "passive", id, bool          a passive bot ignores the brain (stands / follows debug commands only)
--   "glide", id, side            T-114 part 2: an airborne blocker glides + leans to side -1 / 0 / 1 (BotDriver.steerAir)
--   "rally", "A" | "B"           start a rally now with that team serving
--   "stats"                      counters (touches by kind, rejections by reason, rallies, score)
--   "difficulty", x | nil        T-083: the opponents' level (nil = Tune Bot.PracticeDifficulty); teammates stay at 1
--   "seed", n | nil              R-107: the RNG seed of the next spawn + its recorder header (nil = Config.Bot.Seed;
--                                Config is frozen, so the engine parity scenario sets its part's seed here)
--   "formation"                  T-083: every bot's team / slot / role / court position / pos / goal + serverIdx
--                                (+ R-056 `humans` { { name, slot } }; humanSlot = the first human's slot, 0 = none)
--   "join", userId               R-056 Pass / T-118: that player's role is set to Player (joins at the next rally start)
--   "stillpoint", mode [, reset] T-082: "auto" | "always" (every attack when off cooldown) | "never"; reset = true
--                                clears every bot's Stillpoint cooldown (so a Pass doesn't wait 90 s per freeze)
--   "aimat", id, Vector3 | nil   owed T-089 row 2 / R-061 Pass: this bot's spikes aim at that floor point (no open-cell
--                                aim, so a human block can be tested); nil = back to the brain's aim
--   "autoserve", bool            owed-rows Pass: false = the next rally's serve never starts by itself (and every
--                                serve hold is cleared), so scripted tries (BallDebugLaunch + jump + touch) aren't cut
--   "touch", id, kind, t         R-044 Pass: the bot decides a `kind` touch at game time t (clientTime t, its current
--                                root), sent through the latency queue like a brain touch (delivered t + VirtualLatency);
--                                a Spike with no charge running is fully charged
--   "parity", "start" | "stop" | "count" | "dump" | "clear"   T-098 spec 5: capture each planner decision (assign /
--                                commitDefence: exact inputs + rng state + the choice) as DecisionParity lines;
--                                "dump" -> the lines as text for tools/decision_parity (off by default; capped)
--   "autopilot", userId, on?     T-117 part 2: the brain's task for that player's slot goes to its client
--                                (ReplicatedStorage.NetDebugRemote.AutopilotTask), which presses the keys through
--                                InputInject at human timing (AutopilotController); on = nil -> the current state

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local AttackProbe = require(ReplicatedStorage.Shared.AttackProbe)
local Autopilot = require(ReplicatedStorage.Shared.Autopilot)
local AutoPositions = require(ReplicatedStorage.Shared.AutoPositions)
local Avatar = require(ReplicatedStorage.Shared.Avatar)
local BallSim = require(ReplicatedStorage.Shared.BallSim)
local BotBrain = require(ReplicatedStorage.Shared.BotBrain)
local BotDriver = require(ReplicatedStorage.Shared.BotDriver)
local BotLatency = require(ReplicatedStorage.Shared.BotLatency)
local BotLimits = require(ReplicatedStorage.Shared.BotLimits)
local BotPose = require(ReplicatedStorage.Shared.BotPose)
local BotRootWrite = require(ReplicatedStorage.Shared.BotRootWrite)
local BotTeam = require(ReplicatedStorage.Shared.BotTeam)
local DecisionParity = require(ReplicatedStorage.Shared.DecisionParity)
local Config = require(ReplicatedStorage.Shared.Config)
local Court = require(ReplicatedStorage.Shared.Court)
local DiveMath = require(ReplicatedStorage.Shared.DiveMath)
local FxStageMath = require(ReplicatedStorage.Shared.FxStageMath)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local JumpMath = require(ReplicatedStorage.Shared.JumpMath)
local JumpSetTally = require(ReplicatedStorage.Shared.JumpSetTally)
local BotViewOf = require(ReplicatedStorage.Shared.BotViewOf)
local MissTracker = require(ReplicatedStorage.Shared.MissTracker)
local Net = require(ReplicatedStorage.Shared.Net)
local StillpointMath = require(ReplicatedStorage.Shared.StillpointMath)
local MapPace = require(ReplicatedStorage.Shared.MapPace)
local MatchFlow = require(ReplicatedStorage.Shared.MatchFlow)
local PracticeMath = require(ReplicatedStorage.Shared.PracticeMath)
local RoleRules = require(ReplicatedStorage.Shared.RoleRules)
local Rules = require(ReplicatedStorage.Shared.Rules)
local SetCall = require(ReplicatedStorage.Shared.SetCall)
local SetCallRules = require(ReplicatedStorage.Shared.SetCallRules)
local ServeClock = require(ReplicatedStorage.Shared.ServeClock)
local Stamina = require(ReplicatedStorage.Shared.Stamina)
local SideSwap = require(ReplicatedStorage.Shared.SideSwap)
local Signal = require(ReplicatedStorage.Shared.Signal)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local Actors = require(script.Parent.Parent.Actor)
local DebugGate = require(script.Parent.Parent.DebugGate)
local BallService = require(script.Parent.BallService)
local CollisionService = require(script.Parent.CollisionService)
local DummyService = require(script.Parent.DummyService)
local OwnerService = require(script.Parent.OwnerService)
local PlayerStateService = require(script.Parent.PlayerStateService)
local PracticeService = require(script.Parent.PracticeService)
local RecorderService = require(script.Parent.RecorderService)
local RoleService = require(script.Parent.RoleService)
local RootReportService = require(script.Parent.RootReportService)
local ReplayService = require(script.Parent.ReplayService)
local ServeService = require(script.Parent.ServeService)
local TouchService = require(script.Parent.TouchService)

type Task = BotBrain.Task
type Traj = Trajectory.Trajectory

local FOLDER_NAME = "NetBots"
local BOT_COLOR = Color3.fromRGB(205, 120, 90)
local REQUEST_INTERVAL = 0.3 -- s per player between key-4 requests (rate limit)
-- T-131 slice 2b: the COURT SIDE the humans' team plays on. Every team label in this file is a court side ("A" = -X),
-- as in MatchSim; a set swap (swapSides) moves each team's state to the other label. Side A in set 1 and in practice.
local humanTeam: Types.TeamId = "A"
-- the opponents' court side
local function oppTeam(): Types.TeamId
	return Rules.other(humanTeam)
end
local MATE_COLOR = Color3.fromRGB(95, 140, 215)
local STAND = BotBrain.STANDING_Y
local FRAME = 1 / 60 -- the brain's timing-noise frame

-- What a bot "sends" (R-044): delivered in order after the virtual latency. R-114: a touch / technique request keeps
-- the trajectory the bot found it on (`traj`), so a delivery pass can tell it was aimed at a ball replaced since.
type Msg =
	{ kind: "touch", payload: Types.TouchRequestPayload, traj: Traj? }
	| { kind: "action", payload: { [string]: any } }
	| { kind: "toss", payload: { [string]: any } }
	| { kind: "air", airborne: boolean }
	| { kind: "technique", payload: Types.TechniqueRequestPayload, traj: Traj? }
	| { kind: "pick", target: Vector3 }

-- T-082: TechniqueService's handlers (it requires this module, so it registers them; see TechniqueService:Init).
export type TechniqueHooks = {
	request: (Actors.Actor, unknown) -> string,
	pick: (Actors.Actor, unknown) -> string,
	cooldownLeft: (Actors.Bot) -> number,
	resetCooldown: (Actors.Bot) -> (),
}

type Air = BotDriver.Air

type Body = {
	bot: Actors.Bot,
	rig: Model,
	root: BasePart,
	team: Types.TeamId,
	side: number, -- X sign of its court
	slot: number, -- lineup slot (BotTeam: 1 setter, ...)
	role: string,
	pos: Vector3, -- root position (Y = STAND when standing)
	prevPos: Vector3, -- R-046: `pos` at the start of the last step (the previous frame's root)
	facing: Vector3,
	vel: Vector3,
	air: Air?,
	lastAir: Air?, -- R-055: the last take-off, kept after landing (the recorder's `attack` probe at the contact time)
	chargeFrom: number?,
	spikeFrom: number?,
	dive: BotDriver.Dive?,
	blockHeld: boolean, -- BotDriver: the arc in the air is a block (mirrored on bot.blockHeld)
	stance: boolean,
	receiveAt: number?, -- T-239: the contact time of its last own Receive touch (BotPose's receive hold)
	spikeAt: number?, -- T-268 B4: the contact time of its last own Spike touch (BotPose ends SpikeCharge after it)
	press: BotDriver.Press?,
	task: Task?,
	sent: { [string]: boolean }, -- request kinds sent on the current trajectory
	blockLatched: boolean, -- R-053: the ball is inside the block box since the last block fire
	out: BotLatency.Queue<Msg>,
	realOut: BotLatency.Queue<Msg>, -- T-082: delivered by real time (the Stillpoint pick, sent while game time is frozen)
	lastAction: BotLatency.ActionKey, -- the last ActionState sent (change detection, T-139: fields, not a string)
	passive: boolean,
	debugVel: { v: Vector3, untilT: number }?,
	debugJump: { at: number, charge: number, block: boolean, running: boolean }?,
	aimBase: Vector3?, -- BotDriver.Body (T-173)
	yieldedBall: Traj?, -- BotDriver.Body (R-210): the live trajectory this bot left to a human (yieldToHuman)
	debugAimAt: Vector3?, -- BotDebug "aimat": every spike aims at this floor point (Studio Pass, forced aim)
	rootMemo: BotRootWrite.Memo, -- T-139 suspect 5: the pos / facing of this root's last CFrame write (writeRoot)
}

local BotService = {}

-- T-138 (A-129): the module's scalar / bookkeeping state in one table, not one top-level local each: Luau gives a
-- function (this module's top level is one) at most 200 local registers, and every top-level local holds one for the
-- rest of the file. Each field is set where its `local` used to be, with the same comment. Fields that start nil are
-- set to nil there (no key until assigned).
type State = {
	owner: Player?,
	folder: Folder?,
	lastT: number?,
	planState: BotDriver.PlanState,
	jumpSetTally: JumpSetTally.Tally,
	commitState: BotDriver.CommitState,
	reaimState: BotDriver.ReaimState,
	calls: { [string]: SetCall.Call },
	callDirty: { [string]: boolean },
	sideTarget: Types.TeamId,
	swapAt: number?,
	matchOn: boolean,
	banner: string,
	matchToss: Types.TeamId,
	tossRng: Random,
	pendingFault: { team: string, fault: string }?,
	nextServeAt: number?,
	serveClock: ServeClock.Clock?, -- T-268 K2: the human server's serve clock (nil = no human holds the serve)
	serveSkip: { [number]: boolean }, -- T-268 K2: humans passed over for this serve (UserIds; cleared once a serve goes)
	autoServe: boolean,
	difficultyOverride: number?,
	seedOverride: number?,
	lastRequest: { [Player]: number },
	stats: { [string]: number },
	techniqueHooks: TechniqueHooks?,
	recRally: number,
	recSets: { [string]: number },
	audit: MissTracker.Audit?,
	auditLand: number,
	auditSeenLate: number,
	pickNext: boolean,
	frameDt: number,
	aimFrameDt: number,
	stillpointMode: string,
	parity: DecisionParity.Recorder,
}
local state: State = {} :: any

-- T-136 part 2: a bot setter took a set task on a team's call (team, what it made of it: the used tempo and the
-- "Called X → Y" note). Part 1 shows the note to the caller's team only.
BotService.CallSet = Signal.new() :: Signal.Signal<string, SetCall.Info>

local mode: PracticeMath.Opponents = "Off"
-- R-056: the humans on team A, in join order (slot 0 = joined, takes a slot at the next rally start), and the player
-- who chose the mode (spectate: plays no slot; the mode ends when it leaves with no human left).
type HumanEntry = { player: Player, slot: number, role: string? } -- role: T-228 (nil = the slot's lineup role)
local humans: { HumanEntry } = {}
state.owner = nil
state.folder = nil
local bodies: { Body } = {}
local rng: BotBrain.Rng = BotBrain.rng(Config.Bot.Seed)
state.lastT = nil
-- T-097 part 2 slice 2c (A-100): the teams' intent memos, shared by the plan and the commit
do -- T-138: intentBoards is only read here, so it takes no top-level register
	local intentBoards = BotBrain.newIntent()
	state.planState = BotDriver.newPlanState(intentBoards) -- the trajectory the tasks were planned for (T-098)
	-- R-165: the bot setters' jump set tally (JumpSetTally, as MatchSim's), printed at the end of every rally line; since the
	-- bots spawned (despawn clears it).
	state.jumpSetTally = JumpSetTally.new()
	-- T-090: the defence's take-off commit on the live set (once per trajectory, BotBrain.commitDelay after the take-off)
	state.commitState = BotDriver.newCommitState(intentBoards)
	-- T-090 part 9: the blockers' re-read of the visible attack on the live set (BotDriver.blockReaim)
	state.reaimState = BotDriver.newReaimState()
end
-- T-136 part 2: each team's active set call (BotService:SetCall, the server's call state of part 1) and the teams whose
-- call changed since their last plan (re-planned on the same ball, BotDriver.replanTeam)
state.calls = {}
state.callDirty = {}
local rally: Rules.RallyState = Rules.newRally("B")
local score: Rules.Score = Rules.newScore() -- this set's points by court side (MatchFlow.sideScore; replay / log)
-- T-131 slice 2a: the match (best of 3, 25 / 25 / 15, win by 2) the bots modes play; MatchFlow scores every rally.
-- T-131 slice 2b: LIVE_SWAP on: after every set the teams change court sides (swapSides, during the SetBreak).
local LIVE_SWAP = true
local match: Rules.Match = MatchFlow.new("B")
-- A-121: the humans' team name for the log ("Team 1" / "Team 2", MatchFlow.teamName), not their court side's label
local function humansName(): string
	return MatchFlow.teamName(Rules.teamOn(match, humanTeam))
end
-- T-131 slice 2b: the side the humans must stand on once the pause is over (SideSwap.target), and when the swap runs
-- (the start of the SetBreak / match-end pause: after the set's point pause, A-119 (1) + (2)). applySides() runs it
-- early before anything that needs the sides right (a rally start, a point scored, the owner's setscore).
state.sideTarget = "A"
state.swapAt = nil
state.matchOn = false -- a bots mode with bots is running (the scoreboard shows)
state.banner = "" -- "Set 1 — Team 1" / "Team 2 wins the match 2-1" until the next serve starts
state.matchToss = "B" -- the next match's set-1 server (A-119 (4): a fresh toss at every match end)
state.tossRng = Random.new()
state.pendingFault = nil
state.nextServeAt = nil
state.serveClock = nil
state.serveSkip = {}
state.autoServe = true -- BotDebug "autoserve" (Studio Pass): false = no next serve starts by itself
-- T-083 in-game: players per side (= the bots mode's N) and, per team, the lineup slot in court position 1 (serving;
-- rotates on a side-out like MatchSim / Rules).
local teamSize = 0
local serverIdx: { [string]: number } = { A = 1, B = 1 }
state.difficultyOverride = nil -- BotDebug "difficulty" (Studio Pass: opponents at max)
state.seedOverride = nil -- BotDebug "seed" (R-107 engine parity parts); nil = Config.Bot.Seed
local function botSeed(): number
	return state.seedOverride or Config.Bot.Seed
end
state.lastRequest = {}
state.stats = {}
state.techniqueHooks = nil
state.recRally = 0 -- R-055: rally number in the MatchLog (RecorderService)
state.recSets = { A = 0, B = 0 } -- sets won (T-131 slice 2a: = match.sets while LIVE_SWAP is false), for the log
-- T-094 spec 2: the missed-ball audit of the live ball (MissTracker, as MatchSim; only while recording). `version` =
-- the live trajectory table (a net bounce replaces it: skipped; R-104: a tape moves the audit onto the new path). pickNext: TechniqueService's next touch is a
-- Stillpoint pick (MarkStillpointPick; the defenders are held, never audited).
state.audit = nil
state.auditLand = 0 -- the audited path's planned landing time
state.auditSeenLate = 0 -- s from the contact until the server accepted the touch (bots plan from then)
state.pickNext = false
state.frameDt = 1 / 60 -- the last step's game-time span (missAudit's one frame)
state.aimFrameDt = 1 / 60 -- A-056: the aim commit's contact window, the real step clamped (BotDriver.frameDt)
state.stillpointMode = "auto" -- debug: "auto" (BotBrain's rule) | "always" (every attack when ready) | "never"
-- T-098 spec 5 (BotDebug "parity", Studio only): planner decisions as DecisionParity records (capped).
state.parity = DecisionParity.newRecorder(2000)

local function bump(key: string, n: number?)
	state.stats[key] = (state.stats[key] or 0) + (n or 1)
end

local function now(): number
	return GameClock.now()
end

local function rootCF(pos: Vector3, facing: Vector3): CFrame
	return CFrame.lookAt(
		pos,
		pos + (TouchMath.flatUnit(facing) or BotBrain.netFacing(if pos.X < 0 then -1 else 1))
	)
end

-- T-139 suspect 5 (server half): the only place BotService writes a bot's root CFrame. `always` writes (creation,
-- placement, swap, debug place); `finish` (every frame) passes false and skips the write when `pos` and `facing` are
-- the same as at this root's last write, i.e. the same CFrame again (a bot at rest). BotRootWrite has the rows.
local function writeRoot(b: Body, always: boolean)
	if BotRootWrite.take(b.rootMemo, b.pos, b.facing, always) then
		b.root.CFrame = rootCF(b.pos, b.facing)
	end
end

-- T-109 part 3: the bot's block lean side (-1 / 0 / 1; nil = upright) for TouchService's history (bot.blockLean) and
-- for everyone's view (the rig's NetBlockLean, TouchMath.netBlockLean). Every write of bot.blockLean goes through here.
local function setBlockLean(b: Body, lean: number?)
	local shown = TouchMath.netBlockLean(lean)
	b.bot.blockLean = shown
	if b.rig:GetAttribute(TouchMath.LEAN_ATTRIBUTE) ~= shown then
		b.rig:SetAttribute(TouchMath.LEAN_ATTRIBUTE, shown)
	end
end

local function send(b: Body, msg: Msg, decidedAt: number): number
	return BotLatency.queue(b.out, decidedAt, BotLimits.get("VirtualLatency"), msg)
end

-- T-082: a message decided while game time stands still (the Stillpoint pick): queued and delivered by real time.
local function sendReal(b: Body, msg: Msg)
	BotLatency.queue(b.realOut, GameClock.realNow(), BotLimits.get("VirtualLatency"), msg)
end

-- T-082: may bot `id` try Stillpoint (TechniqueService's cooldown for it is over)?
local function stillpointReady(b: Body?): boolean
	local hooks = state.techniqueHooks
	if not b or not hooks or not Config.Techniques.StillpointEnabled or state.stillpointMode == "never" then
		return false
	end
	return hooks.cooldownLeft(b.bot) <= 0
end

-- Rigs -------------------------------------------------------------------------------------------------------------

local function makeRig(name: string, id: number, parent: Folder, color: Color3): (Model?, BasePart?)
	local desc = Instance.new("HumanoidDescription")
	for prop, value in Avatar.targetScales() do
		(desc :: any)[prop] = value
	end
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if not ok or typeof(model) ~= "Instance" or not model:IsA("Model") then
		warn(`[NET] Bot: could not build a rig: {model}`)
		return nil, nil
	end
	local rig = model :: Model
	rig.Name = name
	local humanoid = rig:FindFirstChildOfClass("Humanoid")
	local hrp = rig:FindFirstChild("HumanoidRootPart")
	if not humanoid or not hrp or not hrp:IsA("BasePart") then
		rig:Destroy()
		return nil, nil
	end
	humanoid.DisplayName = name
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	for _, d in rig:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanTouch = false
			d.Color = color
		end
	end
	hrp.Anchored = true
	CollisionService.tagModel(rig) -- T-128: "Characters" (no character-character collision; the net wall)
	rig:SetAttribute("NetBotId", id)
	rig:SetAttribute("NetBotAir", false)
	rig.Parent = parent
	return rig, hrp
end

local function rootOf(player: Player?): BasePart?
	local character = player and player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- R-064: a player's (position, velocity) at game time g: the newest root report carried to g
-- (RootReportService:Latest), else the server's root and its velocity.
local function humanReadout(player: Player, root: BasePart, g: number): (Vector3, Vector3)
	local pos, vel = RootReportService:Latest(player, g)
	if pos and vel then
		return pos, vel
	end
	return root.Position, root.AssemblyLinearVelocity
end

-- R-057: is a player's root (at height `y`, default the server root's) off the floor, and its standing root height.
-- Root height, not Humanoid.FloorMaterial: that is 0.2-0.5 s stale both ways for a client-owned character (X-008).
local function playerAirborne(root: BasePart, y: number?): (boolean, number)
	local character = root.Parent
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local standY = Court.FLOOR_Y + (if humanoid then humanoid.HipHeight else 2) + root.Size.Y / 2
	return StillpointMath.rootAirborne(y or root.Position.Y, standY, Config.Net.AirborneHeightMargin), standY
end

local function humanEntry(player: Player?): HumanEntry?
	for _, e in humans do
		if e.player == player then
			return e
		end
	end
	return nil
end

local function humanInSlot(slot: number): HumanEntry?
	for _, e in humans do
		if e.slot == slot then
			return e
		end
	end
	return nil
end

-- A lineup slot's role slot (R-056: more humans than slots, e.g. 2 v 1, wrap around).
local function roleSlot(slot: number): number
	return (slot - 1) % math.max(teamSize, 1) + 1
end

-- A-047: a human as the brain sees a player (sprint speed by stamina, airborne): a team-A member in its lineup slot,
-- so ball calling leaves the human the balls it is fastest to (its task is never applied). R-057: the position comes
-- from the player's root reports (humanReadout; the server root is ~0.23 s old), airborne from that root height.
local function humanViewOf(e: HumanEntry): BotBrain.BotView?
	local h = e.player
	local root = rootOf(h)
	if not root or e.slot == 0 then
		return nil
	end
	local g = now()
	local p, vel = humanReadout(h, root, g)
	local airborne = playerAirborne(root, p.Y)
	local diveAt = PlayerStateService:GetDive(h)
	local diving = diveAt ~= nil and DiveMath.busy(g, diveAt)
	local n = math.max(teamSize, 1)
	return {
		id = h.UserId,
		team = humanTeam :: string,
		side = SideSwap.sign(humanTeam),
		pos = Vector3.new(p.X, if airborne then p.Y else STAND, p.Z),
		facing = TouchMath.flatUnit((RootReportService:RootAt(h, g) or root.CFrame).LookVector)
			or BotBrain.netFacing(SideSwap.sign(humanTeam)),
		airborne = airborne,
		busy = airborne or diving,
		stamina = PlayerStateService:GetStamina(h) or 0,
		role = e.role or BotTeam.roleFor(roleSlot(e.slot), n), -- T-228: a spot-locked human plays his spot's role
		slot = e.slot,
		position = BotTeam.courtPosition(e.slot, serverIdx[humanTeam], n),
		human = true, -- R-074: a backup is always worth it behind a human; a human is never a backup
		vy = if airborne then vel.Y else nil, -- A-153(b): the root report's vertical speed (BotBrain.predictContact)
	}
end

local function humanViews(): { BotBrain.BotView }
	local out: { BotBrain.BotView } = {}
	for _, e in humans do
		local v = humanViewOf(e)
		if v then
			table.insert(out, v)
		end
	end
	return out
end

-- T-131 slice 2a: the scoreboard attributes (MatchFlow.ATTR) the HUD reads; Set 0 while no bots mode runs.
local function publishMatch()
	for key, value in MatchFlow.attributes(if state.matchOn then match else nil, state.banner) do
		Workspace:SetAttribute(key, value)
	end
end

-- T-131 slice 2a: a new match (bots mode start, or after the last one's MatchEndDuration).
local function newMatch()
	match = MatchFlow.new(state.matchToss)
	score = MatchFlow.sideScore(match)
	state.recSets = { A = 0, B = 0 }
	state.banner = ""
	state.sideTarget = "A" -- T-131 slice 2b: a match starts unswapped (the callers run applySides)
end

-- R-056: the Workspace attribute the practice label reads (humans on team A).
local function publishHumans()
	Workspace:SetAttribute(PracticeMath.HUMANS_ATTRIBUTE, #humans)
end

-- R-148: a rig's replicated Zone end (NetZoneUntil), nil when it has none.
local function zoneUntilOf(rig: Instance?): number?
	local z = if rig then rig:GetAttribute("NetZoneUntil") else nil
	return if type(z) == "number" then z else nil
end

local function view(): { BotBrain.BotView }
	local out: { BotBrain.BotView } = {}
	for _, b in bodies do
		-- R-165: the one builder MatchSim's view() uses too (BotViewOf; tests/BotViewOf.spec)
		table.insert(
			out,
			BotViewOf.view({
				id = b.bot.UserId,
				team = b.team :: string,
				side = b.side,
				pos = b.pos,
				facing = b.facing,
				air = b.air ~= nil,
				dive = b.dive ~= nil,
				charging = b.chargeFrom ~= nil,
				stamina = PlayerStateService:GetStamina(b.bot) or 0,
				role = b.role,
				slot = b.slot,
				position = BotTeam.courtPosition(b.slot, serverIdx[b.team], teamSize),
				zoneUntil = zoneUntilOf(b.rig), -- R-148: the set is planned at the power it is built at
				-- A-153(b): the visible vertical speed on the jump arc (MatchSim's view: the same)
				vy = if b.air then BotBrain.vyAfter(b.air.vy0, now() - b.air.t0, b.air.run) else nil,
				run = if b.air then b.air.run else nil, -- T-241: the jump's own float
			})
		)
	end
	for _, hv in humanViews() do
		table.insert(out, hv)
	end
	return out
end

-- A-047: teammates always play at max; the opponents at Bot.PracticeDifficulty (BotDebug "difficulty" overrides).
local function levelOf(team: string): number
	if team == humanTeam then
		return 1
	end
	return math.clamp(state.difficultyOverride or BotLimits.get("PracticeDifficulty"), 0, 1)
end

local function world(traj: Traj, kind: string, toucher: number?, team: string?): BotBrain.World
	return {
		now = now(),
		dt = FRAME,
		traj = traj,
		plan = BallSim.plan(traj),
		kind = kind,
		toucher = toucher,
		rally = rally :: any,
		bots = view(),
		oneVsOne = teamSize == 1,
		rng = rng,
		difficulty = levelOf(team or oppTeam()),
		call = if team then state.calls[team] else nil, -- T-136 part 2: only the caller's team plans with its call
		jumpSetTally = state.jumpSetTally, -- R-165 (recording only)
	}
end

local function despawn()
	for _, b in bodies do
		Actors.removeBot(b.bot)
		ServeService:TakeBall(b.bot)
	end
	table.clear(bodies)
	if state.folder then
		state.folder:Destroy()
	end
	state.folder = nil
	state.planState.key = nil
	state.jumpSetTally = JumpSetTally.new()
	table.clear(state.calls)
	table.clear(state.callDirty)
	state.lastT = nil
	state.nextServeAt = nil
	state.pendingFault = nil
	state.serveClock = nil
	table.clear(state.serveSkip)
	teamSize = 0
	-- T-131 slice 2b: no match, no swap: the humans' side is A again (practice)
	humanTeam, state.sideTarget, state.swapAt = "A", "A", nil
	ReplayService:SetHumanTeam(humanTeam)
end

-- One bot body of `team` in lineup `slot` (6v6: BotTeam's 5-1 roles; fewer: T-081's setter / hitter / def).
local function spawnOne(f: Folder, team: Types.TeamId, slot: number, n: number)
	local side = SideSwap.sign(team)
	local id = if team == humanTeam then -(10 + slot) else -slot
	local name = if team == humanTeam then `Mate{slot}` else `Bot{slot}`
	local rig, root = makeRig(name, id, f, if team == humanTeam then MATE_COLOR else BOT_COLOR)
	if not rig or not root then
		return
	end
	local pos = BotBrain.baseSpot(side, slot, n)
	local bot: Actors.Bot = {
		IsBot = true,
		Name = name,
		UserId = id,
		Character = rig,
		team = team,
		airborne = false,
	}
	rig:SetAttribute("NetBotTeam", team)
	local b: Body = {
		bot = bot,
		rig = rig,
		root = root,
		team = team,
		side = side,
		slot = slot,
		role = BotTeam.roleFor(slot, n),
		pos = Vector3.new(pos.X, STAND, pos.Z),
		prevPos = Vector3.new(pos.X, STAND, pos.Z),
		facing = BotBrain.netFacing(side),
		vel = Vector3.zero,
		air = nil,
		chargeFrom = nil,
		spikeFrom = nil,
		dive = nil,
		blockHeld = false,
		stance = false,
		press = nil,
		task = nil,
		sent = {},
		blockLatched = false,
		out = BotLatency.new(),
		realOut = BotLatency.new(),
		lastAction = BotLatency.newActionKey(),
		passive = false,
		debugVel = nil,
		debugJump = nil,
		debugAimAt = nil,
		rootMemo = BotRootWrite.new(),
	}
	writeRoot(b, true)
	table.insert(bodies, b)
	Actors.addBot(bot)
end

-- R-056: remove body i (a mate whose slot a human takes).
local function removeBody(i: number)
	local b = bodies[i]
	Actors.removeBot(b.bot)
	ServeService:TakeBall(b.bot)
	BotLatency.clear(b.out)
	BotLatency.clear(b.realOut)
	b.rig:Destroy()
	table.remove(bodies, i)
end

-- T-228 (A-213): the humans' team's roles after the roster step (BotTeam.teamRoles): a human standing in the slot his
-- spot lock gives him this rotation plays his spot's role (AutoPositions.spotRole); when that slot is the setter's, the
-- Mate that took his old slot sets. Nobody locked = every slot's lineup role, as before (the sim locks nobody).
local function applyLockRoles()
	local server = serverIdx[humanTeam]
	local holders: { BotTeam.SlotHolder } = {}
	for _, b in bodies do
		if b.team == humanTeam then
			table.insert(holders, { slot = b.slot, human = false })
		end
	end
	local lockRoles: { [HumanEntry]: string? } = {}
	for _, e in humans do
		local lock = RoleService:LockOf(e.player.UserId)
		local held = lock ~= nil
			and server ~= nil
			and AutoPositions.lockedSlot(lock, teamSize, server) == e.slot
		lockRoles[e] = if held then AutoPositions.spotRole(lock) else nil
		table.insert(holders, { slot = e.slot, human = true, lockRole = lockRoles[e] })
	end
	local roles = BotTeam.teamRoles(teamSize, holders)
	for _, b in bodies do
		if b.team == humanTeam and roles[b.slot] and roles[b.slot] ~= b.role then
			print(`[NET] Bots: {b.bot.Name} plays {roles[b.slot]} (was {b.role}; spot lock)`)
			b.role = roles[b.slot]
		end
	end
	for _, e in humans do
		local role = if lockRoles[e] then roles[e.slot] else nil
		if role ~= e.role and role then
			print(`[NET] Bots: {e.player.Name} plays {role} (spot lock)`)
		end
		e.role = role
	end
end

-- R-056: apply joins and leaves (at a rally start / spawn): every human without a slot takes
-- PracticeMath.nextHumanSlot, a mate standing in a human's slot leaves, every free slot 1..N gets a mate. Returns
-- whether the roster changed.
local function reconcileRoster(): boolean
	local f = state.folder
	if not f or teamSize == 0 then
		return false
	end
	-- T-224: the humans' slots honour the owner's spot locks (AutoPositions.assign: a locked player takes the slot on its
	-- spot this rotation, the player of that slot takes the one it left; the unlocked keep theirs or take R-056's next)
	local list: { AutoPositions.Human } = {}
	for _, e in humans do
		table.insert(
			list,
			{ id = e.player.UserId, slot = e.slot, lock = RoleService:LockOf(e.player.UserId) }
		)
	end
	local slots = AutoPositions.assign(list, teamSize, serverIdx[humanTeam])
	local taken: { [number]: boolean } = {}
	local changed = false
	for _, e in humans do
		local slot = slots[e.player.UserId]
		if slot ~= e.slot then
			local lock = RoleService:LockOf(e.player.UserId)
			print(
				`[NET] Bots: {e.player.Name} plays {humansName()} slot {slot}{if e.slot > 0
					then ` (was {e.slot})`
					else ""}{if lock then ` (spot lock {lock})` else ""}`
			)
			e.slot = slot
			changed = true
		end
		taken[e.slot] = true
	end
	local mates: { [number]: boolean } = {}
	for i = #bodies, 1, -1 do
		local b = bodies[i]
		if b.team == humanTeam then
			if taken[b.slot] then
				print(`[NET] Bots: {b.bot.Name} leaves slot {b.slot} to a human`)
				removeBody(i)
				changed = true
			else
				mates[b.slot] = true
			end
		end
	end
	for slot = 1, teamSize do
		if not taken[slot] and not mates[slot] then
			spawnOne(f, humanTeam, slot, teamSize)
			changed = true
			print(`[NET] Bots: Mate{slot} fills free slot {slot}`)
		end
	end
	applyLockRoles()
	return changed
end

-- T-118 part B: the rally-start hand-off (RoleRules.handoff): Spectators leave team A (their slot is freed for a
-- mate), Players not on it yet join with slot 0 (reconcileRoster gives the slot). Returns whether it changed.
local function handoffRoles(): boolean
	if PracticeMath.botCount(mode) == 0 then
		return false
	end
	local roster: { number } = {}
	for _, e in humans do
		table.insert(roster, e.player.UserId)
	end
	local leave, join = RoleRules.handoff(roster, RoleService:People())
	for _, id in leave do
		for i, e in humans do
			if e.player.UserId == id then
				table.remove(humans, i)
				print(
					`[NET] Bots: {e.player.Name} leaves {humansName()} slot {e.slot} (spectating); a mate takes it`
				)
				break
			end
		end
	end
	for _, id in join do
		local player = Players:GetPlayerByUserId(id)
		if player then
			table.insert(humans, { player = player, slot = 0 })
			print(`[NET] Bots: {player.Name} joins {humansName()}`)
		end
	end
	return #leave > 0 or #join > 0
end

-- A-047 fair teams + R-056: N opponents (team B); team A = the humans (PracticeMath.lineup: slot 2 first, so a bot
-- sets; 1 in 1v1) + N - #humans teammates. No human (spectate) = N teammates.
local function spawnBots(n: number)
	despawn()
	local f = Instance.new("Folder")
	f.Name = FOLDER_NAME
	f.Parent = Workspace
	state.folder = f
	rng = BotBrain.rng(botSeed())
	teamSize = n
	serverIdx = { A = 1, B = 1 }
	for slot = 1, n do
		spawnOne(f, oppTeam(), slot, n)
	end
	for _, e in humans do
		e.slot = 0
	end
	reconcileRoster()
	local slots = {}
	for _, e in humans do
		table.insert(slots, tostring(e.slot))
	end
	local humanoid = bodies[1] and bodies[1].rig:FindFirstChildOfClass("Humanoid")
	if humanoid then
		local real = Court.FLOOR_Y + humanoid.HipHeight + bodies[1].root.Size.Y / 2
		print(
			string.format(
				"[NET] Bots on (%d v %d: %d opponents, %d teammates, %d human(s) in slot(s) %s), rig root y %.2f (brain %.2f)",
				n,
				n,
				n,
				#bodies - n,
				#humans,
				if #slots > 0 then table.concat(slots, ", ") else "-",
				real,
				STAND
			)
		)
	end
end

-- Rally ------------------------------------------------------------------------------------------------------------

local function byId(id: number?): Body?
	for _, b in bodies do
		if b.bot.UserId == id then
			return b
		end
	end
	return nil
end

local function teamOf(userId: number?): Types.TeamId?
	if userId == nil then
		return nil
	end
	local b = byId(userId)
	return if b then b.team elseif userId < 0 then oppTeam() else humanTeam
end

-- The views of one team.
local function teamViews(views: { BotBrain.BotView }, team: string): { BotBrain.BotView }
	local mine = {}
	for _, v in views do
		if v.team == team then
			table.insert(mine, v)
		end
	end
	return mine
end

-- T-117 part 2 slice 2: the autopilot (debug bridges only: BotDebug "autopilot", userId, on). The brain already plans
-- every human's slot like a bot's (A-047; the task was never applied). With the autopilot on for a player, that task
-- goes to the player's client on the debug remote ReplicatedStorage.NetDebugRemote.AutopilotTask (server -> client;
-- the payload is Autopilot.encode's wire task, or `false` = off), and AutopilotController presses its keys through
-- InputInject at human timing: the same request path, windows and server validation as real input. When the human
-- serves, the task is a floater serve (BotBrain.serveTask on the autopilot's own RNG, so the bots' stream is
-- unchanged); after the human's toss lands on the live ball, its hit stage (BotBrain.floaterPress on the human's
-- root) replaces it, and that replan's assigned task for the server is held back (the serve hit comes first).
-- R-126: it drives only a player whose role is Player in a running Bots match. Every exit (the role leaves Player,
-- the Bots mode stops / changes, the practice mode changes, the player leaves) turns it off and sends that client
-- `false`; a Spectator that still holds its slot until the hand-off gets no task (Autopilot.sends).
local switches = Autopilot.switches()
local autopilot = switches.on
local autopilotRng: BotBrain.Rng = BotBrain.rng(Config.Bot.Seed + 117)
local autopilotRemote: RemoteEvent? = nil
local autopilotServe = switches.serve -- a human's serve task until its toss
local autopilotHold: number? = nil -- the human whose toss is the live ball (its serve hit stage is out)

local function sendAutopilot(id: number, task: BotBrain.Task)
	local remote = autopilotRemote
	if not remote or not autopilot[id] then
		return
	end
	local player = Players:GetPlayerByUserId(id)
	if not player then
		Autopilot.off(switches, id)
		return
	end
	if not Autopilot.sends(switches, id, RoleService:GetRole(player)) then
		return -- R-126: a Spectator holding its slot until the hand-off gets nothing
	end
	bump("autopilot_" .. task.kind)
	-- R-170: the slot's attack waits for its aim commit (commitAims); any other task drops it
	if task.kind == "attack" then
		switches.attack[id] = task
	else
		switches.attack[id] = nil
	end
	remote:FireClient(player, Autopilot.encode(task))
end

-- R-126: tell `player`'s client the autopilot is off (it lets go of every key and stops moving).
local function sendAutopilotOff(player: Player, reason: string)
	local remote = autopilotRemote
	if remote then
		remote:FireClient(player, false)
	end
	print(string.format("[NET] Autopilot OFF for %s (%s) (T-117)", player.Name, reason))
end

-- R-126: the Bots mode stopped / changed or the practice mode changed: off for everyone it was on for.
local function autopilotOffAll(reason: string)
	for _, id in Autopilot.offAll(switches) do
		local player = Players:GetPlayerByUserId(id)
		if player then
			sendAutopilotOff(player, reason)
		end
	end
	autopilotHold = nil
end

-- The human `player`'s serve under the autopilot (startRally, after GiveServe).
local function autopilotServeTask(player: Player, g: number, views: { BotBrain.BotView })
	local root = rootOf(player)
	if not root or not autopilot[player.UserId] then
		return
	end
	local spot = Vector3.new(root.Position.X, STAND, root.Position.Z)
	local receivers = if teamSize == 6
		then BotBrain.defenders(views, oppTeam(), BotBrain.reaction(1))
		else nil
	local task = BotBrain.serveTask(
		autopilotRng,
		SideSwap.sign(humanTeam),
		g + Tune.get("Bot.ServeDelay"),
		spot,
		receivers,
		1
	)
	task.style = "floater" -- the hit stage below plans the floater hit (a jump serve needs a body plan, not here)
	autopilotServe[player.UserId] = task
	sendAutopilot(player.UserId, task)
end

-- T-131 slice 2b: every human in a slot onto the humans' court side, facing the net (SideSwap.humanSpot). `atSwap`:
-- the set swap moves every one standing on the other side; otherwise (a rally start) only one inside the play area on
-- the wrong side (a mid-match joiner or a respawn, A-119 (3): a joiner joins a team, so it is put on that team's side).
local function placeHumans(atSwap: boolean)
	local sign = SideSwap.sign(humanTeam)
	for _, e in humans do
		local root = if e.slot > 0 and not RoleService:IsSpectating(e.player) then rootOf(e.player) else nil
		local spot = if root then SideSwap.humanSpot(root.Position, sign, atSwap) else nil
		if spot and PracticeService:Place(e.player, spot, BotBrain.netFacing(sign)) then
			print(
				string.format(
					"[NET] Bots: %s moves to side %s (%.1f, %.1f)%s",
					e.player.Name,
					humanTeam,
					spot.X,
					spot.Z,
					if atSwap then "" else " (was on the other side)"
				)
			)
		end
	end
end

-- T-131 slice 2b: the teams change court sides (MatchSim.swapSides, live): every label in this file is a court side,
-- so each team's state moves to the other label. Every bot flips team + side sign and stands on its base spot of the
-- new side at rest (SideSwap.swapBody; its queued messages are dropped, an airborne one is landed as at a rally start);
-- the humans are turned onto the other half (placeHumans); the rotation index and the per-side set count
-- go with their team. Only between rallies (the SetBreak / match-end pause, or applySides at a rally start).
local function swapSides()
	humanTeam = Rules.other(humanTeam)
	local g = now()
	for _, b in bodies do
		local wasAir = b.air ~= nil or b.bot.airborne
		BotLatency.clear(b.out)
		BotLatency.clear(b.realOut)
		ServeService:TakeBall(b.bot)
		SideSwap.swapBody(b, teamSize)
		b.lastAir, b.sent, b.blockLatched = nil, {}, false
		b.bot.team = b.team
		b.rig:SetAttribute("NetBotTeam", b.team)
		if wasAir then
			b.bot.airborne = false
			b.bot.blockHeld = false
			b.rig:SetAttribute("NetBotAir", false)
			send(b, { kind = "air", airborne = false }, g)
		end
		setBlockLean(b, nil)
		writeRoot(b, true)
	end
	serverIdx = SideSwap.exchange(serverIdx)
	state.recSets = SideSwap.exchange(state.recSets)
	state.planState.key = nil
	-- T-136 part 2's calls are keyed by side label: drop them here; T-237: a call can wait across rallies, so
	-- SetCallService (followSwap) hands the human team's call back under its new label
	table.clear(state.calls)
	table.clear(state.callDirty)
	ReplayService:SetHumanTeam(humanTeam)
	placeHumans(true)
	RecorderService:Emit("swap", {
		set = match.set,
		serving = rally.servingTeam,
		sets = { A = state.recSets.A, B = state.recSets.B },
		teamSets = { A = match.sets.A, B = match.sets.B },
		humans = humanTeam,
	})
	print(string.format("[NET] Match: the teams change sides (humans on side %s)", humanTeam))
end

-- T-131 slice 2b: run the pending side swap now (at its time, or early before anything that needs the sides right).
local function applySides()
	state.swapAt = nil
	if teamSize > 0 and humanTeam ~= state.sideTarget then
		swapSides()
	end
end

-- A bot that is in the air at a rally start (BotDebug "rally", an auto-position move) lands first, or ServeService
-- refuses its toss as airborne (seen in the T-083 Pass) and the clients keep drawing it in the air.
local function landBot(b: Body, g: number)
	if b.air or b.bot.airborne then
		b.bot.airborne = false
		b.bot.blockHeld = false
		setBlockLean(b, nil)
		b.blockHeld = false
		b.rig:SetAttribute("NetBotAir", false)
		send(b, { kind = "air", airborne = false }, g)
	end
end

-- T-132 slice 2 (A-121): the moved player's client fades in from black (Match.FadeTime; the move itself is instant).
local function fadeFor(player: Player, slot: number)
	local position = AutoPositions.positionOf(slot, serverIdx[humanTeam], teamSize)
	Net.AutoPosition():FireClient(player, AutoPositions.fadePayload(position))
end

-- T-132 slice 2 (A-121): before every serve (so also a set start after the swap) every body in a slot is put on its
-- rotation spot (AutoPositions.rallySpot; the server is placed by the serve code below). Humans: PracticeService:Place
-- (still, facing the net, root reports reset) + the fade; bots: at rest on the spot, then their base task walks them
-- to the start formation (BotBrain.startSpots) as before: no planner / sim change. No hold: everyone moves at once.
local function autoPlace(serving: string)
	if not Config.Match.AutoPositions or teamSize == 0 then
		return
	end
	local g = now()
	local placed = 0
	for _, b in bodies do
		local spot = AutoPositions.rallySpot(b.side, b.slot, serverIdx[b.team], teamSize, b.team == serving)
		if spot then
			landBot(b, g)
			local p = Vector3.new(spot.X, STAND, spot.Z)
			b.pos, b.prevPos, b.vel = p, p, Vector3.zero
			b.air, b.dive, b.chargeFrom, b.spikeFrom, b.press, b.stance = nil, nil, nil, nil, nil, false
			b.receiveAt = nil -- T-239: no receive hold carried onto the spot
			b.spikeAt = nil -- T-268 B4
			b.facing = BotBrain.netFacing(b.side)
			writeRoot(b, true)
			placed += 1
		end
	end
	local sign = SideSwap.sign(humanTeam)
	for _, e in humans do
		local root = if e.slot > 0 and not RoleService:IsSpectating(e.player) then rootOf(e.player) else nil
		local spot = if root
			then AutoPositions.rallySpot(sign, e.slot, serverIdx[humanTeam], teamSize, humanTeam == serving)
			else nil
		if
			root
			and spot
			and AutoPositions.moves(root.Position, spot)
			and PracticeService:Place(e.player, spot, BotBrain.netFacing(sign))
		then
			fadeFor(e.player, e.slot)
			print(
				string.format(
					"[NET] Bots: %s auto position %d (%s slot %d) at (%.1f, %.1f)",
					e.player.Name,
					AutoPositions.positionOf(e.slot, serverIdx[humanTeam], teamSize),
					humansName(),
					e.slot,
					spot.X,
					spot.Z
				)
			)
		end
	end
	print(string.format("[NET] Bots: auto positions (%d bots placed, %s serves)", placed, serving))
end

-- T-083: the rally starts. The serving team's slot in position 1 serves (the human when it is the human's slot);
-- every other bot walks to its start spot (BotBrain.startSpots: serve-receive W / serving formation in 6v6).
-- `mateSlot` (T-268 K2, passServe): this serve only, the slot that serves instead of the rotation's server (the
-- rotation index is unchanged).
local function startRally(serving: string, mateSlot: number?)
	rally = Rules.newRally(serving :: any)
	state.pendingFault = nil
	state.serveClock = nil
	state.planState.key = nil
	if #bodies == 0 and teamSize == 0 then
		return
	end
	applySides() -- T-131 slice 2b: a swap still pending (a debug rally inside the SetBreak) runs first
	local handedOff = handoffRoles()
	if reconcileRoster() or handedOff then
		publishHumans()
	end
	placeHumans(false) -- T-131 slice 2b: a joiner / respawn on the other half is put on the humans' side
	RoleService:SettleAll() -- T-118: a Spectator that just left its slot is parked now
	ServeService:ClearAll() -- R-059: one serve ball; whoever still holds one (e.g. BotDebug "rally") drops it
	autoPlace(serving) -- T-132 slice 2: everyone on its rotation spot before the serve
	local g = now()
	local views = view()
	local start: { [number]: Vector3 } = {}
	for _, team in { humanTeam, oppTeam() } do
		for id, p in BotBrain.startSpots(teamViews(views, team), teamSize, team == serving) do
			start[id] = p
		end
	end
	local slot = mateSlot or serverIdx[serving]
	local server: Body? = nil
	for _, o in bodies do
		if o.team == serving and o.slot == slot then
			server = o
		end
		local spot = start[o.bot.UserId]
		o.press, o.stance = nil, false
		o.task = if spot
			then {
				kind = "base",
				goal = Vector3.new(spot.X, STAND, spot.Z),
				goalAt = g + Tune.get("Bot.ServeDelay"),
				facing = BotBrain.netFacing(o.side),
			}
			else nil
	end
	local serverHuman = if serving == humanTeam then humanInSlot(slot) else nil
	if serverHuman then
		local h = serverHuman.player
		local before = rootOf(h)
		local from = if before then before.Position else nil
		-- T-268 K2: the serve clock. A human passed over for this serve is not given the ball again (its clock fails at
		-- once, so passServe moves on); GiveServe false (no character) does the same.
		local given = not state.serveSkip[h.UserId] and PracticeService:GiveServe(h, SideSwap.sign(humanTeam))
		state.serveClock = ServeClock.start(h.UserId, slot, g, Config.Serve.Clock, given)
		local after = rootOf(h)
		if Config.Match.AutoPositions and from and after and AutoPositions.moves(from, after.Position) then
			fadeFor(h, slot) -- T-132 slice 2: the server's move to the serve spot fades too
		end
		state.recRally += 1
		local roundId = ReplayService:BeginRound({ mode = mode, scoreBefore = { A = score.A, B = score.B } })
		RecorderService:Emit(
			"rally",
			{ n = state.recRally, serving = serving, server = h.UserId, roundId = roundId }
		)
		print(string.format("[NET] Bots: %s serves (slot %d)", h.Name, slot))
		autopilotServeTask(h, g, views) -- T-117: no-op unless the autopilot is on for h
		return
	end
	local b = server
	if not b then
		return
	end
	-- R-055: anywhere along the baseline (z in [-20, 20]), as MatchSim; z = 0 every time made every serve angle the same.
	local spot = Vector3.new(
		b.side * (Court.halfLength() + Config.Serve.BaselineGap),
		STAND,
		BotBrain.range(rng, -20, 20)
	)
	landBot(b, g) -- (a rally started while this bot was in the air, e.g. BotDebug "rally")
	b.pos, b.prevPos, b.air, b.dive, b.chargeFrom, b.press, b.stance = spot, spot, nil, nil, nil, nil, false
	b.receiveAt = nil -- T-239: no receive hold carried into the new rally
	b.spikeAt = nil -- T-268 B4
	b.facing = BotBrain.netFacing(b.side)
	ServeService:GiveBall(b.bot)
	local other = Rules.other(b.team :: any)
	local level = levelOf(b.team)
	-- (the seam serve in 6v6 only, like MatchSim: with fewer receivers it aced > 50 %)
	-- R-055: aim at where the receiving bots will stand when the serve goes (their start spots, reached by
	-- Bot.ServeDelay), as MatchSim does (it places every bot on its start spot first). The positions from the end of
	-- the last rally put the seam serve on empty court. The human keeps their real position.
	local serveViews: { BotBrain.BotView } = {}
	for _, v in views do
		local p = start[v.id]
		if p and byId(v.id) then
			local c = table.clone(v)
			c.pos = Vector3.new(p.X, STAND, p.Z)
			c.airborne, c.busy = false, false
			table.insert(serveViews, c)
		else
			table.insert(serveViews, v)
		end
	end
	local receivers = if teamSize == 6
		then BotBrain.defenders(serveViews, other, BotBrain.reaction(level))
		else nil
	b.task = BotBrain.serveTask(rng, b.side, g + Tune.get("Bot.ServeDelay"), spot, receivers, level)
	state.recRally += 1
	local roundId = ReplayService:BeginRound({ mode = mode, scoreBefore = { A = score.A, B = score.B } })
	RecorderService:Emit(
		"rally",
		{ n = state.recRally, serving = serving, server = b.bot.UserId, spot = spot, roundId = roundId }
	)
	RecorderService:Emit("decision", { bot = b.bot.UserId, action = "serve", params = b.task })
	print(
		string.format(
			"[NET] Bots: %s (team %s, slot %d) serves (%s)",
			b.bot.Name,
			b.team,
			b.slot,
			tostring(b.task and b.task.style)
		)
	)
end

-- R-055: the per-attack block diagnostics (AttackProbe, the same `attack` event MatchSim records): every opposing
-- bot's body at the spike's contact time (its last take-off if that was at or before the contact).
local function emitAttack(hitter: Body, traj: Traj)
	local tc = traj.t0
	local blockers: { AttackProbe.Blocker } = {}
	for _, o in bodies do
		if o.team ~= hitter.team then
			local air = o.lastAir
			local zone = PlayerStateService:GetZoneMultipliers(o.bot)
			local zoneUntil = o.rig:GetAttribute("NetZoneUntil")
			table.insert(blockers, {
				id = o.bot.UserId,
				ground = o.pos,
				facing = o.facing,
				air = if air and air.t0 <= tc
					then {
						t0 = air.t0,
						start = air.start,
						hvel = air.hvel,
						vy0 = air.vy0,
						landAt = air.landAt,
						run = air.run,
						hold = air.hold,
						accel = air.accel,
					}
					else nil,
				held = air ~= nil and air.t0 <= tc and air.block,
				mult = if zone then zone.hitbox else 1,
				zoneUntil = if type(zoneUntil) == "number" then zoneUntil else 0,
			})
		end
	end
	local hitterAir = hitter.lastAir
	local r = AttackProbe.measure(
		traj,
		tc,
		if hitterAir and hitterAir.t0 <= tc then hitterAir.t0 else nil,
		hitter.side,
		blockers,
		BotBrain.gravityParams()
	)
	-- T-099: the defending team's roots at contact (bots at their body's spot; humans from their root reports).
	local defenders = AttackProbe.defenders(blockers, tc)
	if hitter.team ~= humanTeam then
		for _, v in humanViews() do
			table.insert(defenders, { id = v.id, pos = v.pos })
		end
	end
	local fields: { [string]: any } = {
		hitter = hitter.bot.UserId,
		team = hitter.team,
		contact = traj.p0,
		defenders = defenders,
		facingYaw = AttackProbe.facingYaw(hitter.facing, hitter.side), -- T-173 part 2 (tools/aim_cue)
	}
	for k, v in r :: any do
		fields[k] = v
	end
	RecorderService:Emit("attack", fields)
end

-- T-094 ------------------------------------------------------------------------------------------------------------

local function liveAudit(): MissTracker.Audit?
	local a = state.audit
	if a and BallService:GetLiveTrajectory() == a.version then
		return a
	end
	return nil
end

-- At an accepted touch by `toucher` (team `team`): the opponents' bots, from where they stand now, with the delay
-- counted from now (auditSeenLate: the server accepts a touch a latency after its contact; bots see it from then).
local function startAudit(team: string, toucher: number, kind: string)
	state.audit = nil
	local traj, landTime = BallService:GetLiveTrajectory()
	if not RecorderService:IsRecording() or not traj or not landTime then
		return
	end
	local other = Rules.other(team :: any)
	local defenders = MissTracker.defenders(
		view(),
		other,
		BotBrain.reaction(levelOf(other)),
		function(id: number): boolean
			return byId(id) ~= nil -- a human has no tasks to blame
		end
	)
	local current: { [number]: any } = {}
	for _, b in bodies do
		if b.team == other then
			current[b.bot.UserId] = b.task
		end
	end
	state.audit = MissTracker.start(traj, other, toucher, kind, defenders, current, now())
	state.auditLand = landTime
	state.auditSeenLate = now() - traj.t0
end

-- Every task the defending bots hold this frame (after the planners, before the bots act: MatchSim's trackAudit).
local function trackAudit(g: number)
	local a = liveAudit()
	if not a then
		return
	end
	for _, b in bodies do
		if b.team == a.team then
			MissTracker.noteTask(a, b.bot.UserId, b.task, g)
		end
	end
end

local function auditPress(b: Body, kind: string, t: number, result: string?)
	local a = liveAudit()
	if a and b.team == a.team then
		MissTracker.notePress(a, b.bot.UserId, kind, t, result)
	end
end

-- R-104: the audited path grazed the tape. The audit follows the post-tape path: the defenders from where they stand at
-- the tape, their reaction counted from the tape time (seen as it happens: seenLate 0), its own landing.
local function onTaped(old: Traj, new: Traj)
	local a = state.audit
	if not a or a.version ~= old then
		return
	end
	local _, landTime = BallService:GetLiveTrajectory()
	if not landTime then
		return
	end
	MissTracker.retape(
		a,
		new,
		MissTracker.defenders(
			view(),
			a.team,
			BotBrain.reaction(levelOf(a.team)),
			function(id: number): boolean
				return byId(id) ~= nil
			end
		)
	)
	state.auditLand = landTime
	state.auditSeenLate = 0
	bump("missAuditTape")
end

-- An In landing on `side`: the `miss` event, and the [NET] line for a reachable one.
local function finishAudit(pos: Vector3, side: string)
	local a = state.audit
	state.audit = nil
	local traj = BallService:GetTrajectory()
	if not a or not traj or side ~= a.team or not RecorderService:IsRecording() then
		return
	end
	local f, skip =
		MissTracker.finish(a, traj, traj, state.auditLand, pos, state.auditSeenLate, state.frameDt)
	if not f then
		bump(skip :: string)
		return
	end
	local who = byId(f.bot)
	local fields: { [string]: any } = table.clone(f :: any)
	fields.role = if who then who.role else nil
	RecorderService:Emit("miss", fields)
	bump(if f.reachable then "missReachable" else "missUnreachable")
	if f.reachable then
		print(MissTracker.line(if who then who.bot.Name else tostring(f.bot), f))
	end
end

local function onChanged(kind: Types.TouchKind, toucher: number?, serve: boolean)
	if mode == "Off" or mode == "Dummies" then
		return
	end
	local team = teamOf(toucher)
	if not team or kind == "Toss" or kind == "JumpToss" then
		return
	end
	local ruleKind: Types.TouchKind = if serve then "Serve" else kind
	local ok, fault = Rules.applyTouch(rally, toucher :: number, team :: any, ruleKind, teamSize == 1)
	startAudit(team, toucher :: number, if state.pickNext then "Stillpoint" else ruleKind)
	state.pickNext = false
	if RecorderService:Wants() then -- T-099 part 2: the heat map's tap reads the touches live too
		local traj = BallService:GetLiveTrajectory()
		RecorderService:Emit("touch", {
			who = toucher,
			team = team,
			kind = kind,
			serve = serve,
			contact = traj and traj.p0,
			v0 = traj and traj.v0,
			power = traj and traj.v0.Magnitude,
			accepted = true,
			fault = if ok then nil else fault, -- a rule fault: the ball plays on in game, the point is decided
			serverResolved = if kind == "Block" and BallService:IsServerResolved() then true else nil, -- T-089
		})
		local hitter = byId(toucher)
		if traj and hitter and kind == "Spike" and not serve then
			emitAttack(hitter, traj)
		end
	end
	if not ok and fault and not state.pendingFault then
		state.pendingFault = { team = team, fault = fault }
		print(
			string.format(
				"[NET] Bots rule fault %s by team %s (the ball plays on; the point is decided)",
				fault,
				team
			)
		)
	end
	if toucher and toucher < 0 then
		bump("touch_" .. ruleKind)
		local setter = if kind == "Set" then byId(toucher) else nil
		if setter then -- R-165: the set contact, in the air or not (MatchSim's serverSet counts the same)
			local task = setter.task
			JumpSetTally.contact(
				state.jumpSetTally,
				setter.team :: string,
				task ~= nil and task.jumpSet == true,
				setter.air ~= nil
			)
		end
	end
end

local function onLanded(pos: Vector3, isIn: boolean, side: string, reason: string)
	if mode == "Off" or mode == "Dummies" then
		return
	end
	-- T-131 slice 2b: a swap still pending (a debug ball inside the set's point pause) runs first, so the side -> team
	-- map MatchFlow scores with (Rules.matchPoint already flipped it) is the court the bodies stand on
	applySides()
	state.serveClock = nil -- T-268 K2: the point ends any serve hold (a debug ball landing before the serve)
	table.clear(state.serveSkip)
	local winner: string
	local why = reason
	local f = state.pendingFault
	if f then
		winner = Rules.faultWinner(f.team :: any)
		why = f.fault
	else
		winner = Rules.pointWinner(rally, side :: any, isIn, reason :: any)
	end
	-- T-131 slice 2a: the point goes through the match format (team = side while LIVE_SWAP is false). A ball that
	-- lands during the match-end pause (a debug launch) opens the next match early instead of scoring a finished one.
	if not MatchFlow.canScore(match) then
		newMatch()
	end
	applySides() -- (a new match puts the humans back on side A)
	-- a fresh toss for the next match, read only when this point ends the match
	local toss: Types.TeamId = if state.tossRng:NextInteger(1, 2) == 1 then "A" else "B"
	local outcome = MatchFlow.point(match, winner :: any, LIVE_SWAP, nil, toss)
	if outcome.pause == "match" then
		state.matchToss = toss
	end
	score = MatchFlow.sideScore(match)
	local setWinner = outcome.point.setWinner
	bump("rallies")
	if isIn then
		finishAudit(pos, side)
	end
	RecorderService:Emit("land", { pos = pos, result = reason, side = side })
	if setWinner then
		state.recSets[setWinner] += 1
	end
	RecorderService:Emit("point", {
		team = winner,
		reason = why,
		serving = rally.servingTeam,
		score = { A = score.A, B = score.B },
		set = setWinner,
		sets = { A = state.recSets.A, B = state.recSets.B },
		match = {
			set = outcome.point.set,
			team = outcome.team,
			winner = outcome.point.matchWinner,
			teamSets = {
				A = match.sets.A,
				B = match.sets.B,
			},
		},
	})
	ReplayService:Point({ scoreAfter = { A = score.A, B = score.B }, winner = winner, ending = why })
	if winner ~= rally.servingTeam and teamSize > 0 then
		serverIdx[winner] = serverIdx[winner] % teamSize + 1 -- side-out: the team rotates (T-083)
		RecorderService:Emit("rotation", { team = winner, server = serverIdx[winner] })
	end
	print(string.format(
		"[NET] Bots rally over: %s at (%.1f, %.1f) -> point %s (%d-%d); jump sets %s",
		why,
		pos.X,
		pos.Z,
		winner,
		score.A,
		score.B,
		JumpSetTally.line(state.jumpSetTally, { "A", "B" }) -- R-165: the same numbers as MatchSim's (tools/match_one)
	))
	if outcome.banner then
		state.banner = outcome.banner :: string
		print(string.format("[NET] Match: %s (sets %d-%d)", state.banner, match.sets.A, match.sets.B))
	end
	publishMatch()
	-- the next rally (a debug launch before the serve is touch 1 for anyone): the rally winner, or the next set's /
	-- match's first server after Rules.SetBreak / Rules.MatchEndDuration
	rally = Rules.newRally(outcome.nextServing)
	-- T-131 slice 2b: after a set (and after the match: back to side A) the teams change sides at the start of the
	-- SetBreak / match-end pause, after the point pause (A-119 (1) + (2))
	state.sideTarget = SideSwap.target(match, outcome.pause)
	state.swapAt = if humanTeam ~= state.sideTarget then now() + Tune.get("Practice.Interval") else nil
	state.nextServeAt = now()
		+ MatchFlow.delay(outcome, {
			point = Tune.get("Practice.Interval"),
			set = Tune.get("Rules.SetBreak"),
			match = Tune.get("Rules.MatchEndDuration"),
		})
	for _, b in bodies do
		b.press = nil
		b.stance = false
		b.task = nil
	end
end

-- Planning ---------------------------------------------------------------------------------------------------------

local function afterToss(b: Body, traj: Traj, kind: string)
	local task = b.task
	if not task or task.kind ~= "serve" then
		return
	end
	local w = world(traj, kind, b.bot.UserId)
	if kind == "JumpToss" then
		local me: BotBrain.BotView? = nil
		for _, v in w.bots do
			if v.id == b.bot.UserId then
				me = v
			end
		end
		local plan = me and BotBrain.jumpServePlan(w, me, traj, b.facing)
		if plan then
			plan.aim = task.aim
			b.task = plan
		else
			bump("jumpServeNoPlan")
			b.task = { kind = "base", goal = b.pos, goalAt = now(), facing = b.facing }
		end
	else
		task.pressKind = "Serve"
		task.pressAt = BotBrain.floaterPress(w, traj, rootCF(b.pos, b.facing))
		task.tossAt = nil
	end
end

-- The hit stage after an autopilot human's toss is the live ball.
local function autopilotAfterToss(id: number, traj: Traj, kind: string)
	local serve = autopilotServe[id]
	autopilotServe[id] = nil
	local player = Players:GetPlayerByUserId(id)
	local root = rootOf(player)
	if not serve or kind ~= "Toss" or not player or not root or not autopilot[id] then
		return
	end
	autopilotHold = id
	local g = now()
	local rootAt = RootReportService:RootAt(player, g) or root.CFrame
	local w = world(traj, kind, id, humanTeam)
	sendAutopilot(id, {
		kind = "serve",
		goal = serve.goal,
		goalAt = g,
		facing = serve.facing,
		aim = serve.aim,
		pressKind = "Serve",
		pressAt = BotBrain.floaterPress(w, traj, rootAt),
	})
end

-- T-098 step 4: the game's side of BotDriver.replan. The ball key is the live trajectory; a new one clears every bot's
-- pending sends and gives a bot's toss its serve follow-up (afterToss) before the teams plan.
local function teamBodies(team: string): { [number]: BotDriver.Body }
	local out: { [number]: BotDriver.Body } = {}
	for _, b in bodies do
		if b.team == team then
			out[b.bot.UserId] = b
		end
	end
	return out
end

local planAdapter: BotDriver.PlanAdapter = {
	ball = function(): (any?, string?, number?)
		local traj = BallService:GetLiveTrajectory()
		if not traj then
			return nil, nil, nil
		end
		local kind, toucher = BallService:GetLiveTouch()
		return traj, kind, toucher
	end,
	begin = function(kind: string?, toucher: number?)
		for _, b in bodies do
			table.clear(b.sent)
		end
		if (kind == "Toss" or kind == "JumpToss") and toucher and toucher < 0 then
			local b = byId(toucher)
			if b then
				afterToss(b, BallService:GetLiveTrajectory() :: Traj, kind :: string)
			end
		end
		autopilotHold = nil -- T-117: a new ball ends the serve hit stage's hold
		if (kind == "Toss" or kind == "JumpToss") and toucher and toucher > 0 then
			autopilotAfterToss(toucher, BallService:GetLiveTrajectory() :: Traj, kind :: string)
		end
	end,
	teams = function(): { string }
		return { oppTeam(), humanTeam }
	end,
	team = teamBodies,
	world = function(team: string): BotBrain.World
		-- T-083: each team plans with its own difficulty (A-047: teammates 1, opponents Bot.PracticeDifficulty).
		local kind, toucher = BallService:GetLiveTouch()
		local w = world(BallService:GetLiveTrajectory() :: Traj, kind :: string, toucher, team)
		if state.parity.on then
			-- BotDriver.replan's `prev`: every body's task now (nothing changes them before this team's assign)
			local prev: { [number]: BotBrain.Task } = {}
			for _, b in bodies do
				if b.task then
					prev[b.bot.UserId] = b.task
				end
			end
			DecisionParity.begin(state.parity, "assign", team, w, Tune.snapshot(), { prev = prev })
		end
		return w
	end,
	level = levelOf,
	ready = function(id: number): boolean
		local ok = stillpointReady(byId(id))
		DecisionParity.ready(state.parity, id, ok)
		return ok
	end,
	planned = function(team: string, _w: BotBrain.World, tasks: { [number]: BotBrain.Task })
		DecisionParity.planned(state.parity, team, tasks, rng.state)
		if team == humanTeam and next(autopilot) ~= nil then
			for id, task in tasks do -- T-117: the human's slot's task (a bot's own id has no autopilot entry)
				if autopilot[id] and id ~= autopilotHold then
					sendAutopilot(id, task)
				end
			end
		end
	end,
	stillpoint = function(id: number, task: BotBrain.Task)
		if state.stillpointMode == "always" then
			task.stillpoint = stillpointReady(byId(id))
		end
	end,
	kept = function(_id: number)
		bump("preDivesKept")
	end,
	fate = function(id: number, fate: string, old: BotBrain.Task?, new: BotBrain.Task)
		bump("preDive_" .. fate)
		RecorderService:Emit("decision", {
			bot = id,
			action = "predive_" .. fate,
			params = { diveAt = (old :: any).diveAt, to = new.kind, newDiveAt = new.diveAt },
		})
	end,
	assigned = function(id: number, task: BotBrain.Task)
		-- R-055: the same per-task `decision` event MatchSim records (planned jumpAt / charge per task).
		RecorderService:Emit("decision", { bot = id, action = task.kind, params = task })
		local info = task.call
		local b = byId(id)
		if info and b then
			BotService.CallSet:Fire(b.team :: string, info)
		end
	end,
}

local function replan()
	BotDriver.replan(planAdapter, state.planState, now())
	-- T-136 part 2: a call made after this ball was planned: the caller's team plans again on it (the call in its world)
	for team in state.callDirty do
		BotDriver.replanTeam(planAdapter, state.planState, now(), team)
	end
	table.clear(state.callDirty)
end

-- T-136 part 2 rule 2: a called set tracks the caller sideways until the setter's touch (each frame; the touch's new
-- ball replans, which locks it). The caller's position is the brain's view of him (humanViewOf).
local function trackCalls()
	for _, b in bodies do
		local task = b.task
		local info = if task and task.kind == "set" then task.call else nil
		if task and info then
			for _, e in humans do
				if e.player.UserId == info.caller then
					local v = humanViewOf(e)
					-- T-230: a re-aim moved the planned point: the marker follows (SetCallService throttles the sends)
					if v and BotBrain.trackCall(task, v.pos, b.side) then
						BotService.CallSet:Fire(b.team :: string, info)
					end
				end
			end
		end
	end
end

local BALL_TASKS = { receive = true, free = true, dive = true, set = true, backup = true, predive = true }

-- T-098 step 3: the game's side of BotDriver.commitCheck (T-090 spec 2: when an attacker takes off under a live set,
-- the defending team's bots commit once per set, BotBrain.commitDelay after the take-off was first seen). The ball key
-- is the live trajectory; humans the server sees in the air count as attackers.
local checkAdapter: BotDriver.CheckAdapter = {
	ball = function(): (any?, string?, number?)
		if teamSize ~= 6 then
			return nil, nil, nil
		end
		local traj = BallService:GetLiveTrajectory()
		local kind, toucher = BallService:GetLiveTouch()
		if not traj then
			return nil, nil, nil
		end
		return traj, kind, toucher
	end,
	possession = function(): string?
		return (rally :: any).possession
	end,
	attackerAirborne = function(attacking: string, toucher: number?): boolean
		for _, b in bodies do
			if b.team == attacking and b.air ~= nil and b.bot.UserId ~= toucher then
				return true
			end
		end
		for _, hv in humanViews() do
			if hv.team == attacking and hv.airborne and hv.id ~= toucher then
				return true
			end
		end
		return false
	end,
	team = teamBodies,
	delay = function(team: string): number
		return BotBrain.commitDelay(levelOf(team))
	end,
	world = function(team: string): BotBrain.World
		local kind, toucher = BallService:GetLiveTouch()
		local w = world(BallService:GetLiveTrajectory() :: Traj, kind :: string, toucher, team)
		if state.parity.on then
			DecisionParity.begin(state.parity, "commit", team, w, Tune.snapshot(), {}) -- `blocking` comes at the read
		end
		return w
	end,
	-- T-099: the same `read` + per-task `decision` events the sim records (the heat map's read cell; the commit-time
	-- pre-dive share, A's R-070 Studio note).
	read = function(team: string, hitter: BotBrain.BotView, odds: { BotTeam.LaneOdd }?)
		if state.parity.on then
			-- BotDriver.commitCheck's `blocking`, built from the same tasks commitDefence saw (after the T-148 take-off
			-- re-plan, A-146); the applied tasks follow (assigned)
			local blocking: { [number]: BotTeam.BlockView } = {}
			for _, b in bodies do
				local task = b.task
				if b.team == team and task and task.kind == "block" then
					-- R-090: the same box-centre view as BotDriver's
					blocking[b.bot.UserId] = BotBrain.blockView(
						task.goal,
						BotBrain.sideSign(team),
						BotBrain.blockTop(task.jumpCharge or 1)
					)
				end
			end
			DecisionParity.read(state.parity, team, hitter, odds, rng.state, blocking)
		end
		local top = if odds and odds[1] then odds[1] else nil
		RecorderService:Emit("read", {
			team = team,
			hitter = hitter.id,
			cell = if top then top.cell else nil,
			p = if top then top.p else nil,
			lanes = if odds then #odds else 0,
		})
	end,
	assigned = function(id: number, task: BotBrain.Task)
		DecisionParity.assigned(state.parity, id, task)
		bump(if task.kind == "predive" then "preDivePlans" else "commits")
		RecorderService:Emit("decision", { bot = id, action = task.kind, params = task })
	end,
}

local function commitCheck()
	BotDriver.commitCheck(checkAdapter, state.commitState, now())
end

-- T-104 part 2: the glide's lean side at `g` on the body's arc (0 / nil with no glide), for TouchService's history.
local function syncLean(b: Body, g: number)
	local air = b.air
	local lean = if air then BotDriver.airLean(air, g - air.t0) else 0
	setBlockLean(b, lean)
end

-- T-090 part 9: the game's side of BotDriver.blockReaim (the same hooks as the defence commit's, any team size).
local reaimAdapter: BotDriver.ReaimAdapter = {
	ball = function(): (any?, string?)
		local traj = BallService:GetLiveTrajectory()
		if not traj then
			return nil, nil
		end
		local kind = BallService:GetLiveTouch()
		return traj, kind
	end,
	possession = checkAdapter.possession,
	team = teamBodies,
	world = checkAdapter.world,
	level = levelOf,
	reaimed = function(_id: number, fromZ: number, toZ: number)
		bump("blockReaims")
		bump("blockReaimStuds", math.abs(toZ - fromZ))
	end,
	glided = function(id: number, _side: number)
		bump("blockGlides")
		local b = byId(id)
		if b then
			syncLean(b, now())
		end
	end,
}

local function blockReaim()
	BotDriver.blockReaim(reaimAdapter, state.reaimState, now())
end

-- R-069 fix 2: the game's side of BotDriver.reflex (Bot.Reflex 1: a free bot presses for an uncalled ball through its
-- box). A human of the team holding the bump stance within Bot.HumanClaimRadius of the ball point the bot would play
-- (its box entry, R-210) is a claim (A-047's rule); a bot that yielded this ball (yieldToHuman) is no candidate.
local reflexAdapter: BotDriver.ReflexAdapter = {
	ball = function(): (Traj?, string?, number?)
		local traj, landAt = BallService:GetLiveTrajectory()
		if not traj then
			return nil, nil, nil
		end
		local kind = BallService:GetLiveTouch()
		return traj, kind, landAt
	end,
	rally = function(): BotDriver.ReflexRally
		return rally :: any
	end,
	teams = function(): { string }
		return { oppTeam(), humanTeam }
	end,
	team = teamBodies,
	teamSize = function(_team: string): number
		return teamSize
	end,
	oneVsOne = function(): boolean
		return teamSize == 1
	end,
	level = levelOf,
	mult = function(id: number, _g: number): number
		local b = byId(id)
		local zone = if b then PlayerStateService:GetZoneMultipliers(b.bot) else nil
		return if zone then zone.hitbox else 1
	end,
	step = function(): number
		return state.frameDt
	end,
	claimed = function(team: string, at: Vector3, g: number): boolean
		if team ~= humanTeam then
			return false
		end
		for _, e in humans do
			local h = e.player
			local root = rootOf(h)
			if e.slot ~= 0 and root and PlayerStateService:IsInBumpStance(h) then
				local p = humanReadout(h, root, g)
				local dx, dz = at.X - p.X, at.Z - p.Z
				if dx * dx + dz * dz <= Config.Bot.HumanClaimRadius ^ 2 then
					return true
				end
			end
		end
		return false
	end,
	reflexed = function(id: number, task: BotBrain.Task, entry: number)
		bump("reflexes")
		RecorderService:Emit("decision", {
			bot = id,
			action = "reflex",
			params = { entry = entry, pressAt = task.pressAt },
		})
	end,
	-- A-202 (Bot.Reflex 2): the runtime dive, the R-063 search from where the body stands, decided now
	rescueDive = function(team: string, id: number, g: number): (BotBrain.Task?, Vector3?)
		local traj = BallService:GetLiveTrajectory()
		if not traj then
			return nil, nil
		end
		local kind, toucher = BallService:GetLiveTouch()
		local w = world(traj :: Traj, kind :: string, toucher, team)
		w.now = g
		for _, v in w.bots do
			if v.id == id then
				local task, o = BotBrain.backupDive(w, v, traj :: Traj, g)
				return task, if o then o.ball else nil
			end
		end
		return nil, nil
	end,
	rescued = function(id: number, task: BotBrain.Task, ownerId: number)
		bump("reflexDives")
		RecorderService:Emit("decision", {
			bot = id,
			action = "reflexDive",
			params = { owner = ownerId, diveAt = task.diveAt },
		})
	end,
}

local function reflex()
	BotDriver.reflex(reflexAdapter, now())
end

local function isTouch(m: Msg): boolean
	return m.kind == "touch"
end

-- A-047: no bot takes a ball a human has pressed for. While a human (R-056: each) holds the bump stance within
-- Bot.HumanClaimRadius of a teammate's planned contact spot, that teammate leaves the ball (stands, no press) and
-- R-057: drops the touch requests it already sent that are still in the latency queue (stance / movement stay).
local function yieldToHuman()
	for _, e in humans do
		local h = e.player
		local root = rootOf(h)
		if e.slot == 0 or not root or not PlayerStateService:IsInBumpStance(h) then
			continue
		end
		local p = humanReadout(h, root, now())
		for _, b in bodies do
			local task = b.task
			if b.team == humanTeam and task and BALL_TASKS[task.kind] and not b.air and not b.dive then
				local dx, dz = task.goal.X - p.X, task.goal.Z - p.Z
				if dx * dx + dz * dz <= Config.Bot.HumanClaimRadius ^ 2 then
					b.task = { kind = "base", goal = b.pos, goalAt = now(), facing = b.facing }
					b.press, b.stance, b.chargeFrom = nil, false, nil
					-- R-210: no reflex press (or mode 2 dive) on the ball it just left (the table's identity)
					b.yieldedBall = BallService:GetLiveTrajectory()
					bump("yieldToHuman")
					local dropped = BotLatency.dropWhere(b.out, isTouch)
					if dropped > 0 then
						bump("yieldDroppedTouches", dropped)
					end
					print(
						`[NET] Bot {b.bot.Name} leaves the ball to {h.Name} (bump stance), dropped {dropped} queued touch(es)`
					)
				end
			end
		end
	end
end

-- Body -------------------------------------------------------------------------------------------------------------

-- T-239: the pose rule is pure (BotPose.of: a live receive task in its stance window and the hold after its own
-- Receive touch are drawn "Stance", so the client's receive layer runs to the drawn contact).
local function poseOf(b: Body): (string, number)
	return BotPose.of(b :: any, now()) -- (Body is wider than BotPose.View; the rule reads only the View fields)
end

local function sendAction(b: Body, g: number, extra: { [string]: any }?)
	local pose, poseCharge = poseOf(b)
	local sprinting = b.vel.Magnitude > Tune.get("Movement.WalkSpeed") + 1e-3
	local blocking = b.air ~= nil and (b.air :: Air).block
	-- T-139 suspect 7: field compare in place of a key string built per bot per frame (BotLatency.actionChanged).
	if
		not BotLatency.actionChanged(b.lastAction, sprinting, b.stance, blocking, pose, poseCharge)
		and not extra
	then
		return
	end
	local payload: { [string]: any } = {
		sprinting = sprinting,
		recharging = false,
		bumpStance = b.stance,
		blocking = blocking,
		pose = pose,
		poseCharge = poseCharge,
	}
	if extra then
		for k, v in extra do
			payload[k] = v
		end
	end
	send(b, { kind = "action", payload = payload }, g)
end

-- T-098: the game's side of BotDriver.stepBody. Stamina lives in PlayerStateService (the server spends it from the
-- action state the bot sends, as for a human), so the driver only reads it here.
local adapters: { [Body]: BotDriver.Adapter } = setmetatable({} :: any, { __mode = "k" })

local function staminaOf(b: Body): number
	return PlayerStateService:GetStamina(b.bot) or 0
end

local function adapterOf(b: Body): BotDriver.Adapter
	local cached = adapters[b]
	if cached then
		return cached
	end
	local a: BotDriver.Adapter = {
		staminaValue = function(): number
			return staminaOf(b)
		end,
		stamina = function(_dt: number, _g: number, _sprinting: boolean) end,
		jumpCharge = function(charge: number, _g: number): number
			-- T-253 part B slice 3: the charge the server's Stamina.spendForJumpBonus will pay for (9 + the charge bonus,
			-- Zone x; short -> the bonus capped at JumpShortBonusCap), so the drawn flight is the paid one (was: the whole
			-- charge with any stamina, 0 at none)
			local mult = if PlayerStateService:IsZoneActive(b.bot)
				then Config.Zone.StaminaCostMultiplier
				else 1
			local _, used = Stamina.jumpSpend(
				staminaOf(b),
				BotBrain.chargeBonus(charge),
				Config.Stamina.JumpBaseCost,
				Config.Stamina.JumpShortBonusCap,
				mult
			)
			return BotBrain.chargeForBonus(charge, used)
		end,
		diveAllowed = function(g: number): boolean
			-- the sim's rule (DiveMath.canAfford); the server's own check (PlayerStateService) judges it again on arrival.
			-- T-253 part C: + the server's dive lockout (DiveMath.lockedOut), so a bot never sends a dive it refuses.
			return DiveMath.canAfford(staminaOf(b), PlayerStateService:IsZoneActive(b.bot))
				and not DiveMath.lockedOut(g, (PlayerStateService:GetDive(b.bot)))
		end,
		takeoff = function(g: number, info: BotDriver.Takeoff)
			RecorderService:Emit("decision", {
				bot = b.bot.UserId,
				action = "takeoff",
				params = {
					charge = info.charge,
					running = info.running,
					block = info.block,
					spike = info.spike,
					pos = b.pos,
				},
			})
			b.bot.airborne = true
			b.bot.blockHeld = info.block
			setBlockLean(b, nil) -- R-087 hook: T-104 part 2 (B) sets the chosen side (-1 / 0 / 1) here / in the air
			b.rig:SetAttribute("NetBotAir", true)
			-- T-253 part B: + the press speed the planner's height used (BotBrain.pressSpeed), so others draw its float
			sendAction(b, g, { jumpCharge = info.charge, jumpPressSpeed = BotBrain.pressSpeed(info.running) })
			send(b, { kind = "air", airborne = true }, g)
			bump("jumps")
		end,
		landed = function(_air: Air, _held: boolean, g: number)
			b.bot.airborne = false
			b.bot.blockHeld = false
			setBlockLean(b, nil)
			b.rig:SetAttribute("NetBotAir", false)
			send(b, { kind = "air", airborne = false }, g)
		end,
		grounded = function(_g: number) end,
		dove = function(g: number, _predive: boolean)
			sendAction(b, g, { diveAt = g, diveDir = b.facing })
			bump("dives")
			auditPress(b, "Dive", g, nil)
		end,
		toss = function(task: Task, g: number)
			if not ServeService:IsHolding(b.bot) then
				return -- (tossAt stays: checked again next frame)
			end
			task.tossAt = nil
			send(b, {
				kind = "toss",
				payload = {
					kind = if task.style == "jump" then "Jump" else "Floater",
					clientTime = g,
					root = rootCF(b.pos, b.facing),
				},
			}, g)
		end,
		pressAllowed = function(_task: Task, _kind: string, _g: number): boolean
			return true
		end,
		pressed = function(kind: string, g: number)
			RecorderService:Emit(
				"decision",
				{ bot = b.bot.UserId, action = "press", params = { kind = kind } }
			)
			auditPress(b, kind, g, nil)
		end,
		pressExpired = function(kind: string)
			bump("pressExpired_" .. kind)
		end,
		finish = function(g: number)
			writeRoot(b, false) -- T-139 suspect 5: no write while the bot is at rest
			sendAction(b, g, nil)
		end,
	}
	adapters[b] = a
	return a
end

local function stepBody(b: Body, gPrev: number, g: number)
	BotDriver.stepBody(b, adapterOf(b), gPrev, g)
	syncLean(b, g)
end

-- Touch detection (like a client: current root, tolerance 0) over the ball's move [a, bt] of the frame [gPrev, g]
-- (bt <= g: the sweep stops at the landing, as MatchSim's). R-046: the move is taken relative to the body
-- (TouchMath.bodySegment), the roots at `a` and `bt` lerped on the frame, in the end-of-frame body frame.
local function detect(
	b: Body,
	traj: Traj,
	gPrev: number,
	g: number,
	a: number,
	bt: number
): (string?, number?)
	local root = rootCF(b.pos, b.facing)
	local zone = PlayerStateService:GetZoneMultipliers(b.bot)
	local mult = if zone then zone.hitbox else 1
	local span = g - gPrev
	local function rootAt(t: number): Vector3
		return if span > 1e-9 then b.prevPos:Lerp(b.pos, math.clamp((t - gPrev) / span, 0, 1)) else b.pos
	end
	local from, to = TouchMath.bodySegment(
		Trajectory.positionAt(traj, a),
		Trajectory.positionAt(traj, bt),
		rootAt(a),
		rootAt(bt),
		b.pos
	)
	local press = b.press
	local frac: number? = nil
	local kind: string? = nil
	if press and not b.sent[press.kind] then
		kind = press.kind
		if kind == "Receive" then
			frac = if b.air then nil else TouchMath.receiveSweepFraction(from, to, root, mult, 0)
		elseif kind == "Set" then
			frac = TouchMath.setSweepFraction(from, to, root, mult, 0)
		elseif kind == "Spike" then
			frac = if b.air then TouchMath.spikeSweepFraction(from, to, root, mult, 0) else nil
		elseif kind == "Serve" then
			frac = TouchMath.serveFireFraction(from, to, a, bt, traj, root, mult)
		end
	end
	local air = b.air
	if frac == nil then
		-- R-053: the client's block rule (BotBrain.blockFire): once per box entry (not once per trajectory: `sent` is
		-- cleared when the bot's own block comes back, while the deflection is still in the box), incoming only, never
		-- on its own live Block.
		local lean = if air then BotDriver.airLean(air, bt - air.t0) else 0 -- T-104 part 2
		local hit = if air
				and air.block
				and TouchMath.blockActive(true, true, b.pos)
			then TouchMath.blockSweepFraction(from, to, root, mult, 0, lean)
			else nil
		local incoming = hit ~= nil
			and TouchMath.blockIncoming(Trajectory.velocityAt(traj, TouchMath.entryTime(a, bt, hit)), root)
		local liveKind, liveToucher = BallService:GetLiveTouch()
		local fire, latched = BotBrain.blockFire(
			b.blockLatched,
			hit ~= nil,
			incoming,
			liveKind == "Block" and liveToucher == b.bot.UserId
		)
		b.blockLatched = latched
		if fire then
			frac, kind = hit, "Block"
		end
	end
	local dive = b.dive
	if frac == nil and dive and not b.sent.Dive and DiveMath.inHitWindow(bt, dive.at) then
		frac = TouchMath.diveSweepFraction(from, to, root, mult, 0)
		kind = "Dive"
	end
	if frac == nil or kind == nil then
		return nil, nil
	end
	local t = TouchMath.entryTime(a, bt, frac)
	if kind == "Dive" and dive then
		-- R-070: a dive started this frame (a retimed dive can meet the ball at once): the box exists from its start,
		-- so an entry earlier in the frame is the ball already inside at the start (the server: `not_diving` before).
		t = TouchMath.clampEntryTime(t, dive.at)
	elseif press and kind == press.kind then
		-- R-066 step 3: a press starts at its planned instant inside the frame (BotDriver.stepBody); an entry earlier in
		-- the frame is the ball already in the box when the press began
		t = TouchMath.clampEntryTime(t, press.from)
	end
	return kind, t
end

-- T-241: the floated jump's gravity params for the Stillpoint map (StillpointMath.Gravity): the standing float and the
-- running one (rw / rc, for an entry with `run`). Humans' payload entries carry no `run`: they read as standing.
local function floatGravity(): StillpointMath.Gravity
	return JumpMath.gravityOf(
		Tune.get("Jump.FloatTime"),
		Workspace.Gravity,
		Tune.get("Jump.FloatGravityCut"),
		Tune.get("Jump.RunFloatGravityCut")
	)
end

-- T-083: the opponents of `team` as the Stillpoint map sees them (Types.FreezeDefender): their bots' body models
-- and the roots of the players not on `team` (teamOf; R-056: every human is team A). Used for the attack's block-box
-- check.
local function opponentBoxes(team: Types.TeamId, gameT: number, side: number): { StillpointMath.Defender }
	local raw: { [string]: Types.FreezeDefender } = {}
	for key, d in BotService:GetFreezeDefenders() do
		local b = byId(tonumber(key))
		if b and b.team ~= team then
			raw[key] = d
		end
	end
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		if root and teamOf(player.UserId) ~= team and not RoleService:IsSpectating(player) then
			local character = root.Parent :: Model
			local airborne, standY = playerAirborne(root)
			local zoneUntil = character:GetAttribute("NetZoneUntil")
			raw[tostring(player.UserId)] = {
				pos = root.Position,
				vel = root.AssemblyLinearVelocity,
				facing = root.CFrame.LookVector,
				airborne = airborne,
				block = TouchMath.blockActive(PlayerStateService:IsBlocking(player), airborne, root.Position),
				zoneUntil = if type(zoneUntil) == "number" then zoneUntil else 0,
				standY = standY,
			}
		end
	end
	return StillpointMath.defendersFromPayload(raw, side, gameT, floatGravity()) -- T-241: both jump kinds' floats
end

-- A-054 (T-090 part 8): the opponents of `team` (hitter on `side`) as the hitter reads them at game time `g`, carried
-- to its planned contact `tc` (MatchSim's commitDefenders): a bot on its jump arc at tc (landed by then -> where it
-- lands), a diver with no box, a grounded one at the net as its full block jump (BotBrain.projectGrounded); a player
-- (team B's hitter) from its root now, BotBrain.projectSeen.
local function commitDefenders(
	team: Types.TeamId,
	g: number,
	tc: number,
	side: number
): { StillpointMath.Defender }
	local raw: { [string]: any } = {}
	local defending = -side
	for _, b in bodies do
		if b.team == team then
			continue
		end
		local air = b.air
		local pos, vel, airborne, block = b.pos, Vector3.zero, false, false
		local lean, steer = 0, nil
		if air then
			local tau = tc - air.t0
			if tau < air.landAt then
				pos = BotDriver.airRoot(air, tau)
				local vy = BotBrain.vyAfter(air.vy0, tau, air.run)
				local _, hv = BotDriver.airCarry(air, tau)
				vel = hv + Vector3.new(0, vy, 0)
				airborne = true
				block = TouchMath.blockActive(air.block or PlayerStateService:IsBlocking(b.bot), true, pos)
				lean, steer = BotDriver.glideView(air, tc) -- T-104 part 2
			else
				pos = BotDriver.airRoot(air, air.landAt)
			end
		elseif b.dive then
			airborne = true
		end
		local zoneUntil = b.rig:GetAttribute("NetZoneUntil")
		local seen = {
			pos = pos,
			vel = vel,
			facing = TouchMath.flatUnit(b.facing) or BotBrain.netFacing(b.side),
			airborne = airborne,
			block = block,
			zoneUntil = if type(zoneUntil) == "number" then zoneUntil else 0,
			standY = STAND,
			run = if airborne and air then air.run else nil, -- T-241
			lean = if lean ~= 0 then lean else nil,
			steer = steer,
		}
		raw[tostring(b.bot.UserId)] = if air or b.dive
			then seen
			else BotBrain.projectGrounded(seen, defending)
	end
	local gravity = floatGravity() -- T-241: both jump kinds' floats
	-- R-056 addendum: every player not on the hitter's team (teamOf: humans are team A).
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		if root and teamOf(player.UserId) ~= team and not RoleService:IsSpectating(player) then
			local character = root.Parent :: Model
			-- R-064: the player as its client last reported it, carried to g (the server's copy is ~0.23 s old);
			-- the server root without a fresh report.
			local pos, vel = humanReadout(player, root, g)
			local airborne, standY = playerAirborne(root, pos.Y)
			local reported = RootReportService:RootAt(player, g)
			local zoneUntil = character:GetAttribute("NetZoneUntil")
			raw[tostring(player.UserId)] = BotBrain.projectSeen({
				pos = pos,
				vel = vel,
				facing = (reported or root.CFrame).LookVector,
				airborne = airborne,
				block = TouchMath.blockActive(PlayerStateService:IsBlocking(player), airborne, pos),
				zoneUntil = if type(zoneUntil) == "number" then zoneUntil else 0,
				standY = standY,
			}, tc - g, defending, gravity)
		end
	end
	return StillpointMath.defendersFromPayload(raw, side, tc, gravity)
end

-- T-098 step 2: the game's side of BotDriver.commitAim (A-054: every bot whose attack is due picks its cell now;
-- spikeAimFor then uses it). The commit remembers the live trajectory it was read on (version 0).
local aimAdapters: { [Body]: BotDriver.AimAdapter } = setmetatable({} :: any, { __mode = "k" })

local function aimAdapterOf(b: Body): BotDriver.AimAdapter
	local cached = aimAdapters[b]
	if cached then
		return cached
	end
	local a: BotDriver.AimAdapter = {
		ball = function(): (Traj?, number)
			return BallService:GetLiveTrajectory(), 0
		end,
		lead = function(): number
			return BotBrain.aimCommitLead(levelOf(b.team))
		end,
		level = function(): number
			return levelOf(b.team)
		end,
		frameDt = function(): number
			return state.aimFrameDt
		end,
		power = function(_tc: number): number
			return PlayerStateService:GetPowerMultiplier(b.bot)
		end,
		seen = function(g: number, t: number): { StillpointMath.Defender }
			return commitDefenders(b.team, g, t, b.side)
		end,
		opponents = function(level: number): { BotTeam.Defender }
			local other = Rules.other(b.team :: any)
			return BotBrain.defenders(view(), other, BotBrain.reaction(level))
		end,
		blockCheck = function(): boolean
			return true
		end,
		rng = function(): BotBrain.Rng
			return rng
		end,
		committed = function(_commit: BotBrain.AimCommit, params: { [string]: any })
			bump("aim_commits")
			RecorderService:Emit("decision", { bot = b.bot.UserId, action = "aim_commit", params = params })
		end,
	}
	aimAdapters[b] = a
	return a
end

-- R-170: the autopiloted human slot's aim commit, the bots' decision (BotDriver.commitAim through Autopilot.commitAim)
-- at the moment a bot body would commit: the slot's planned attack, the human team's level and read, the player's
-- power, the slot's facing; its own aim RNG (autopilotRng), so no bot draw moves. The committed spike direction goes
-- back to that client as the same task with `aim` (Autopilot.withAim); Autopilot.lookAt points the look along it.
-- In a do block: this module is a few locals under Luau's 200-register limit (Studio: "Out of local registers"), so
-- the slot's helpers add no top-level local.
local commitAims: (g: number) -> ()
do
	local autopilotAdapters: { [number]: BotDriver.AimAdapter } = {}

	local function autopilotAdapterOf(player: Player): BotDriver.AimAdapter
		local id = player.UserId
		local cached = autopilotAdapters[id]
		if cached then
			return cached
		end
		local a: BotDriver.AimAdapter = {
			ball = function(): (Traj?, number)
				return BallService:GetLiveTrajectory(), 0
			end,
			lead = function(): number
				return BotBrain.aimCommitLead(levelOf(humanTeam))
			end,
			level = function(): number
				return levelOf(humanTeam)
			end,
			frameDt = function(): number
				return state.aimFrameDt
			end,
			power = function(_tc: number): number
				return PlayerStateService:GetPowerMultiplier(player)
			end,
			seen = function(g: number, t: number): { StillpointMath.Defender }
				return commitDefenders(humanTeam, g, t, SideSwap.sign(humanTeam))
			end,
			opponents = function(level: number): { BotTeam.Defender }
				return BotBrain.defenders(view(), oppTeam(), BotBrain.reaction(level))
			end,
			blockCheck = function(): boolean
				return true
			end,
			rng = function(): BotBrain.Rng
				return autopilotRng
			end,
			committed = function(_commit: BotBrain.AimCommit, _params: { [string]: any })
				bump("autopilot_aim_commits")
			end,
		}
		autopilotAdapters[id] = a
		return a
	end

	local function commitAutopilotAims(g: number)
		for id, task in switches.attack do
			local player = Players:GetPlayerByUserId(id)
			if not autopilot[id] or not player then
				switches.attack[id] = nil
				autopilotAdapters[id] = nil
			else
				local side = SideSwap.sign(humanTeam)
				local aim, at = Autopilot.commitAim(task, side, task.facing, autopilotAdapterOf(player), g)
				if aim and at then
					local yaw, pitch = Autopilot.angles(aim, Config.Camera.MaxPitch)
					local cell = (task.aimCommit :: BotBrain.AimCommit).cell
					print(
						string.format(
							"[NET] Autopilot aim commit %s: yaw %.1f pitch %.1f, %.2f s before the contact, cell %s (R-170)",
							player.Name,
							yaw,
							pitch,
							(task.contactAt :: number) - g,
							if cell then string.format("(%.1f, %.1f)", cell.X, cell.Z) else "none"
						)
					)
					sendAutopilot(id, Autopilot.withAim(task, aim, at))
				end
			end
		end
	end

	function commitAims(g: number)
		for _, b in bodies do
			BotDriver.commitAim(b, aimAdapterOf(b), g)
		end
		if next(autopilot) ~= nil then
			commitAutopilotAims(g)
		end
	end
end

-- T-083: the spike aim, as MatchSim's: the best open cell against the opponents (BotBrain.attackAim by intercept
-- margin), skipping paths their block boxes touch; T-081's random aim for a jump serve outside 6v6.
local function spikeAimFor(b: Body, contact: Vector3, speedPower: number, look: Vector3, te: number): Vector3
	if b.debugAimAt then
		local forced = TouchMath.buildSpikeTo(contact, b.debugAimAt, speedPower, b.side)
		if forced then
			bump("aim_forced")
			return forced.v0.Unit
		end
	end
	local serve = b.task ~= nil and (b.task :: Task).kind == "jumpserve"
	if serve and teamSize ~= 6 then
		return (BotBrain.spikeAim(rng, contact, speedPower, b.side, look))
	end
	-- A-054: a committed attack spikes to its cell; it never re-reads the block at the contact.
	local committed = if not serve and b.task then (b.task :: Task).aimCommit else nil
	if committed and committed.traj == BallService:GetLiveTrajectory() then
		bump("aim_committed")
		return BotBrain.committedAim(committed, contact, speedPower, b.side)
	end
	if not serve then
		bump("aim_uncommitted")
	end
	local other = Rules.other(b.team :: any)
	local level = levelOf(b.team)
	local prepared = StillpointMath.prepare(opponentBoxes(b.team, te, b.side))
	local function covered(path: Traj, flight: number): boolean
		return StillpointMath.pathCoveredByPrepared(
			path,
			prepared,
			Config.Techniques.Stillpoint.PathSegments,
			flight
		) == "block"
	end
	local aim, cell, margin = BotBrain.attackAim(
		rng,
		level,
		contact,
		speedPower,
		b.side,
		look,
		BotBrain.defenders(view(), other, BotBrain.reaction(level)),
		covered
	)
	if cell then
		bump("aim_cells")
		if margin and margin < 0 then
			bump("aim_covered")
		end
	end
	return aim
end

local function requestFor(b: Body, kind: string, te: number, traj: Traj): Types.TouchRequestPayload
	local root = rootCF(b.pos, b.facing)
	local task = b.task
	local aim = (task and task.aim) or root.LookVector
	local charge = (task and task.charge) or 1
	if kind == "Spike" then
		charge = TouchMath.spikeCharge(te - (b.spikeFrom or te))
		local power = PlayerStateService:GetPowerMultiplier(b.bot)
		local speedPower = power * TouchMath.spikeSpeed(charge) / Tune.get("Spike.MaxSpeed")
		aim = spikeAimFor(b, Trajectory.positionAt(traj, te), speedPower, root.LookVector, te)
	elseif kind == "Block" or kind == "Dive" then
		aim, charge = root.LookVector, 1
	end
	-- T-104 part 2: a Block carries the glide's lean held at the entry and since when (game time), as a client's does
	local lean, leanAt = 0, nil :: number?
	local air = b.air
	if kind == "Block" and air then
		local side, since = BotDriver.airLeanSince(air, te - air.t0)
		if side ~= 0 and since then
			lean, leanAt = side, air.t0 + since
		end
	end
	return {
		kind = kind :: any,
		aim = aim,
		charge = charge,
		clientTime = te,
		setBack = false,
		-- T-096 part 3: a set by tempo is the player's charged set (look x charge); nil = the legacy set
		setCharge = if kind == "Set" and task then task.setCharge else nil,
		root = root,
		lean = if kind == "Block" then lean else nil,
		leanAt = leanAt,
	} :: any
end

local function detectAll(gPrev: number, g: number)
	local traj, landTime, issuedAt = BallService:GetLiveTrajectory()
	if not traj or not landTime or not issuedAt then
		return
	end
	-- R-095: never before the trajectory went live (a glided Block at gPrev < issuedAt was refused stale)
	local a = TouchMath.sweepStart(gPrev, traj.t0, issuedAt)
	-- R-075 Studio row: no sweep past the planned landing. During Net.LandingGrace the trajectory is still live,
	-- and a sweep to `g` saw the ball under the floor in a low dive box, so the bot sent a Dive at t >= landTime
	-- (rejected no_ball). MatchSim stops at the landing too (TouchMath.sweepEnd).
	local bt = TouchMath.sweepEnd(a, g, landTime)
	if not bt then
		return
	end
	for _, b in bodies do
		if not b.passive or b.air then
			local kind, te = detect(b, traj, gPrev, g, a, bt)
			if kind and te then
				b.sent[kind] = true
				if kind ~= "Block" and kind ~= "Dive" then
					b.press = nil
				end
				if kind == "Receive" then
					b.receiveAt = te -- T-239: BotPose holds the receive pose past the drawn contact
				elseif kind == "Spike" then
					b.spikeAt = te -- T-268 B4: BotPose ends the SpikeCharge hold receiveHold after the contact
				end
				local task = b.task
				if kind == "Spike" and task and task.stillpoint then
					-- T-082: Stillpoint instead of the spike (a player presses the technique key with the ball in reach).
					task.stillpoint = false
					bump("stillpointRequests")
					local payload: Types.TechniqueRequestPayload =
						{ slot = 1, clientTime = te, root = rootCF(b.pos, b.facing) }
					send(b, { kind = "technique", payload = payload, traj = traj }, te)
				else
					send(b, { kind = "touch", payload = requestFor(b, kind, te, traj), traj = traj }, te)
				end
			end
		end
	end
end

-- R-073: is this queued touch a Block on a ball the server already blocked (server-resolved) for `b`'s team?
local function superseded(b: Body, payload: Types.TouchRequestPayload): boolean
	if payload.kind ~= "Block" or not BallService:IsServerResolved() then
		return false
	end
	local liveKind, liveToucher = BallService:GetLiveTouch()
	return liveKind == "Block" and liveToucher ~= nil and teamOf(liveToucher) == b.team
end

-- Deliveries (R-044): each message reaches the same handler a client's does. Returns true when it replaced the live
-- ball (an accepted touch / technique).
local function deliverOne(b: Body, msg: Msg, g: number): boolean
	if msg.kind == "touch" and superseded(b, msg.payload) then
		-- R-073: the server's continuous resolve already blocked this ball for the bot's side while the request
		-- was in flight (it reads the bot's exact body every Heartbeat): the request would only be answered
		-- already_blocked, a rejection that isn't one.
		bump("blockSuperseded")
	elseif msg.kind == "touch" then
		local p = msg.payload
		local result = TouchService:HandleRequest(b.bot, p)
		if result ~= "ok" then
			bump("rejected_" .. result)
			auditPress(b, tostring(p.kind), p.clientTime, result) -- T-094: a refused Receive / Dive
			print(
				string.format(
					"[NET] Bot %s %s rejected %s (t %.3f, delivered %.3f)",
					b.bot.Name,
					tostring(p.kind),
					result,
					p.clientTime,
					g
				)
			)
		end
		return result == "ok"
	elseif msg.kind == "action" then
		PlayerStateService:HandleActionState(b.bot, msg.payload)
	elseif msg.kind == "toss" then
		ServeService:HandleToss(b.bot, msg.payload)
	elseif msg.kind == "air" then
		PlayerStateService:OnBotAirborne(b.bot, msg.airborne)
	elseif msg.kind == "technique" then
		local hooks = state.techniqueHooks
		local result = if hooks then hooks.request(b.bot, msg.payload) else "no_hooks"
		bump("stillpoint_" .. result)
		print(
			string.format(
				"[NET] Bot %s Stillpoint request %s (t %.3f, delivered %.3f)",
				b.bot.Name,
				result,
				msg.payload.clientTime,
				g
			)
		)
		return result == "accepted"
	end
	return false
end

-- R-114: one pass per frame over every bot's due messages (BotLatency.deliverPass): a frame's touches go earliest
-- clientTime first, and one still aimed at the ball an earlier one replaced this pass is dropped (`touchContested`),
-- like tests/MatchSim never judges a frame's candidates after the winner. Before: body order picked the winner and
-- the loser came back `stale` (one live Receive:stale in engine run 46357628695).
-- T-139 suspect 6: a frame with no queue head due returns before any table / closure is built (most frames); a bot
-- with nothing due gets the shared frozen BotLatency.NONE instead of a fresh empty drain. Same deliveries, same order.
local function deliver(g: number)
	local anyDue = false
	for _, b in bodies do
		if BotLatency.due(b.out, g) then
			anyDue = true
			break
		end
	end
	if not anyDue then
		return
	end
	local drained: { { Msg } } = {}
	for i, b in bodies do
		drained[i] = if BotLatency.due(b.out, g) then BotLatency.drain(b.out, g) else BotLatency.NONE
	end
	local dropped = BotLatency.deliverPass(drained, function(msg: Msg): number?
		if msg.kind == "touch" or msg.kind == "technique" then
			return msg.payload.clientTime
		end
		return nil
	end, function(i: number, msg: Msg): boolean
		return deliverOne(bodies[i], msg, g)
	end, function(msg: Msg): boolean
		local live = BallService:GetLiveTrajectory()
		return (msg.kind == "touch" or msg.kind == "technique") and msg.traj ~= nil and msg.traj ~= live
	end)
	for _, d in dropped do
		local msg = d.msg
		if msg.kind == "touch" or msg.kind == "technique" then
			bump("touchContested")
			print(
				string.format(
					"[NET] Bot %s %s contested: an earlier touch this frame took the ball (t %.3f, delivered %.3f)",
					bodies[d.body].bot.Name,
					if msg.kind == "touch" then tostring(msg.payload.kind) else "Stillpoint",
					msg.payload.clientTime,
					g
				)
			)
		end
	end
end

-- T-082: real-time deliveries (the Stillpoint pick), also while the world is frozen.
local function deliverReal()
	local real = GameClock.realNow()
	for _, b in bodies do
		if not BotLatency.due(b.realOut, real) then
			continue -- T-139 suspect 6: no empty table per bot per frame
		end
		for _, msg in BotLatency.drain(b.realOut, real) do
			if msg.kind == "pick" then
				local hooks = state.techniqueHooks
				local result = if hooks then hooks.pick(b.bot, { target = msg.target }) else "no_hooks"
				bump("pick_" .. result)
				print(`[NET] Bot {b.bot.Name} Stillpoint pick answered {result}`)
			end
		end
	end
end

-- T-268 K2 (audit K2): the human server's clock failed (`why`: timeout / left / no_character). The serve goes to a mate
-- (ServeClock.mate: the next slot in rotation order whose bot or present human can serve; the holder's own slot when it
-- left, since reconcileRoster refills it at the rally start); the rally restarts with that slot serving this once. With
-- nobody left on the team to serve, the serving team faults (`ServeClock`, as MatchSim's serveClock).
local function passServe(clock: ServeClock.Clock, why: ServeClock.Verdict)
	state.serveClock = nil
	state.serveSkip[clock.holder] = true
	local serving = rally.servingTeam
	local can: { [number]: boolean } = {}
	for _, b in bodies do
		if b.team == serving then
			can[b.slot] = true
		end
	end
	local stillIn = false
	for _, e in humans do
		local id = e.player.UserId
		stillIn = stillIn or id == clock.holder
		if
			serving == humanTeam
			and e.slot > 0
			and not state.serveSkip[id]
			and not RoleService:IsSpectating(e.player)
			and rootOf(e.player)
		then
			can[e.slot] = true
		end
	end
	if not stillIn then
		can[clock.slot] = true -- it left: a mate fills its slot at the rally start
	end
	local mate = ServeClock.mate(clock.slot, teamSize, can)
	print(
		`[NET] Serve clock: {why} for slot {clock.slot} after {string.format("%.2f", now() - clock.from)} s; {if mate
			then `slot {mate} serves (T-268 K2)`
			else `nobody on team {serving} can serve: ServeClock fault (T-268 K2)`}`
	)
	if mate then
		startRally(serving, mate)
		return
	end
	ServeService:ClearAll()
	state.pendingFault = { team = serving, fault = "ServeClock" }
	local p = Players:GetPlayerByUserId(clock.holder)
	local root = if p then rootOf(p) else nil
	onLanded(if root then root.Position else Vector3.zero, false, serving, "ServeClock")
end

-- T-268 K2: every step while a human holds the serve: the hold ends in a toss (the clock is done) or the clock fails.
local function checkServeClock(g: number)
	local clock = state.serveClock
	if not clock then
		return
	end
	local p = Players:GetPlayerByUserId(clock.holder)
	local e = if p then humanEntry(p) else nil
	local present = p ~= nil and e ~= nil and e.slot == clock.slot and not RoleService:IsSpectating(p)
	local verdict: ServeClock.Verdict = ServeClock.check(
		clock,
		g,
		present,
		p ~= nil and ServeService:IsHolding(p),
		p ~= nil and ServeService:IsTossWaiting(p)
	)
	if verdict == "served" then
		state.serveClock = nil
		table.clear(state.serveSkip)
	elseif verdict ~= "wait" then
		passServe(clock, verdict)
	end
end

local function step()
	deliverReal()
	if #bodies == 0 or GameClock.isFrozen() then
		return -- T-067: game time stands still; anchored roots hold the bots
	end
	local g = now()
	local gPrev = state.lastT or g
	state.lastT = g
	if state.swapAt and g >= state.swapAt then
		applySides() -- T-131 slice 2b: the SetBreak starts: the teams change sides
	end
	local serveAt = state.nextServeAt
	-- T-086: while every player has the replay menu open the next serve waits (the rally in play runs on).
	if serveAt and g >= serveAt and state.autoServe and not ReplayService:HoldServe() then
		state.nextServeAt = nil
		if match.winner then
			newMatch() -- T-131 slice 2a: the match-end pause is over
		end
		if state.banner ~= "" then
			state.banner = ""
		end
		publishMatch()
		startRally(rally.servingTeam)
	end
	checkServeClock(g)
	state.frameDt = if g > gPrev then g - gPrev else state.frameDt
	state.aimFrameDt = BotDriver.frameDt(gPrev, g, state.aimFrameDt)
	replan()
	trackCalls()
	commitCheck()
	blockReaim()
	yieldToHuman()
	reflex() -- R-069 fix 2 (Bot.Reflex 1; nothing at 0)
	trackAudit(g)
	for _, b in bodies do
		stepBody(b, gPrev, g)
	end
	commitAims(g)
	detectAll(gPrev, g)
	deliver(g)
end

-- Modes ------------------------------------------------------------------------------------------------------------

-- T-271 item 3: the vfx lab parks the match (Workspace NetFxLab, Studio / engine test only; FxStageMath.labOn).
local function labParked(): boolean
	return FxStageMath.labOn(DebugGate.on(), nil, Workspace:GetAttribute(FxStageMath.LAB_ATTRIBUTE)) -- the gate, then NetFxLab
end

local function setMode(player: Player?, newMode: PracticeMath.Opponents, spectate: boolean?)
	if not Config.Practice.Enabled then
		return
	end
	if not FxStageMath.parkAllows(labParked(), "opponents", newMode) then
		print(`[NET] Bots mode {newMode} refused: the lab parks the match ({FxStageMath.LAB_ATTRIBUTE})`)
		return
	end
	autopilotOffAll("bots mode " .. newMode) -- R-126
	mode = newMode
	state.owner = player
	table.clear(humans)
	ReplayService:Cut() -- T-086: a mode change ends the round being recorded and closes every replay menu
	ReplayService:ClearAll()
	local n = PracticeMath.botCount(newMode)
	DummyService:SetOn(newMode == "Dummies")
	if n > 0 or #bodies > 0 then
		-- R-059: Bots on / off / resized: every serve hold ends, the human's too (a Practice-machine serve with no
		-- bots out is PracticeService's and stays)
		ServeService:ClearAll()
	end
	if n > 0 then
		if player and PracticeService:GetMode() ~= "Off" then
			PracticeService:SetMode(player, "Off")
		end
		mode = newMode -- (the ModeChanged handler below runs on that SetMode)
		-- T-118: every Player joins team A (RoleRules.startRoster); Spectators stay parked. spectate (BotDebug) sets
		-- the chooser's role to Spectator first (with humans cleared it holds no slot, so it is parked at once).
		if player and spectate then
			RoleService:SetRole(player, "Spectator", "BotDebug mode spectate")
		end
		for _, id in RoleRules.startRoster(RoleService:People()) do
			local joiner = Players:GetPlayerByUserId(id)
			if joiner then
				table.insert(humans, { player = joiner, slot = 0 })
			end
		end
		spawnBots(n)
		state.matchToss = oppTeam() -- a bots mode starts as before: the opponents serve first
		newMatch()
		state.matchOn = true
		rally = Rules.newRally(MatchFlow.firstServingSide(match))
		state.recRally = 0
		local teams: { [string]: { any } } = { A = {}, B = {} }
		for _, b in bodies do
			table.insert(teams[b.team], { id = b.bot.UserId, slot = b.slot, role = b.role })
		end
		for _, e in humans do
			table.insert(teams[humanTeam], { id = e.player.UserId, slot = e.slot, human = true })
		end
		RecorderService:Begin({
			seed = botSeed(),
			teamSize = n,
			length = "session",
			practice = true,
			difficulty = state.difficultyOverride or BotLimits.get("PracticeDifficulty"),
			mapBlockSafety = Tune.get("Techniques.Stillpoint.MapBlockSafety"),
			teams = teams,
			mode = newMode,
		})
		state.nextServeAt = now() + Tune.get("Practice.StartDelay")
	else
		if #bodies > 0 then
			despawn()
			print("[NET] Bots off")
		end
		RecorderService:Stop()
		state.matchOn = false
	end
	publishMatch()
	-- R-052: the server owns the opponents value; every path (key 4, BotDebug, machine start, leaving) lands here.
	Workspace:SetAttribute(PracticeMath.OPPONENTS_ATTRIBUTE, newMode)
	publishHumans()
	RoleService:SettleAll() -- T-118: with the old roster gone, a Spectator that held a slot is parked now
	print(string.format("[NET] Practice opponents %s (%s)", newMode, if player then player.Name else "?"))
end

local function onRequest(player: Player, payload: unknown)
	if not OwnerService:IsOwner(player) then
		OwnerService:Reject(player, "PracticeDummies") -- T-118: owner only
		return
	end
	local real = GameClock.realNow()
	local last = state.lastRequest[player]
	if last and real - last < REQUEST_INTERVAL then
		return
	end
	state.lastRequest[player] = real
	if type(payload) ~= "table" then
		return
	end
	local m = (payload :: { [any]: unknown }).mode
	if PracticeMath.isOpponents(m) then
		-- T-118: an explicit mode from the owner menu (the R-056 "key 4 joins" path is gone: joining is the role)
		setMode(player, m :: PracticeMath.Opponents)
	end
end

-- R-056: a player leaves the server: its slot is freed (a mate takes it at the next rally start). T-118: the bots
-- keep playing while anyone is still in the server (every human spectating = bots-vs-bots); the mode ends when the
-- last player leaves.
local function onLeave(player: Player)
	Autopilot.off(switches, player.UserId) -- T-117 / R-126
	local wasOwner = player == state.owner
	local e = humanEntry(player)
	if e then
		table.remove(humans, table.find(humans, e) :: number)
	end
	local others: { Player } = {}
	for _, p in Players:GetPlayers() do
		if p ~= player then
			table.insert(others, p)
		end
	end
	if mode ~= "Off" and #others == 0 then
		setMode(nil, "Off")
		return
	end
	if not wasOwner and not e then
		return
	end
	if wasOwner then
		state.owner = if humans[1] then humans[1].player else others[1]
	end
	publishHumans()
	print(
		`[NET] Bots: {player.Name} left (slot {if e then e.slot else 0}); a mate takes it at the next rally`
	)
end

-- API --------------------------------------------------------------------------------------------------------------

-- T-099 part 2: the team `player` plays for in the bots match, from the server's own table (R-056: every human who
-- joined is team A); nil when Bots is off / Dummies, or the player plays no slot (spectating, never joined).
-- T-136 part 2: the server's call state (part 1, lane A) hands the bots `team`'s active call here: `call` = the caller's
-- UserId + tempo (SetCall.valid), nil = the call cleared (set touch, dead ball, side-out: part 1's rules). The bot
-- setter on that team uses it for its next set (BotBrain.callSet); a change re-plans that team on the live ball.
-- T-237: a call can come at any moment and wait for the team's next set; `replanLive` false (SetCallRules.replanNow: the
-- call can't change the live ball's plan) only stores it for the next plan, so a call during their possession doesn't
-- re-plan our defence. nil / true = re-plan as before.
function BotService:SetCall(team: string, call: SetCall.Call?, replanLive: boolean?)
	if call and not SetCall.valid(call.tempo) then
		return
	end
	local old = state.calls[team]
	if old == call or (old and call and old.caller == call.caller and old.tempo == call.tempo) then
		return
	end
	(state.calls :: { [string]: SetCall.Call? })[team] = call
	if replanLive ~= false then
		state.callDirty[team] = true
	end
end

-- T-136 part 1: what SetCallService's call window reads about `player` (SetCallRules.Context without the ball's side):
-- its team / court side / row from the human's brain view (humanViewOf: the same team, side and court position the
-- planner uses) and the rally state. nil when Bots is off / Dummies or the player plays no slot.
function BotService:CallContext(player: Player): SetCallRules.Context?
	if mode == "Off" or mode == "Dummies" then
		return nil
	end
	local e = humanEntry(player)
	local v = if e then humanViewOf(e) else nil
	if not v then
		return nil
	end
	return {
		team = v.team,
		side = v.side,
		front = teamSize < 6 or BotTeam.isFront(v.position or 0),
		live = rally.possession ~= nil,
		possession = rally.possession :: string?,
		touches = rally.touches,
		servingTeam = rally.servingTeam :: string,
		serveLive = rally.serveLive,
		ballSide = nil,
	}
end

-- A-232 (lane C, read-only): is `team`'s setter for the ball a human? A bot holding the set task decides (false); with
-- none, the designated setter role (a human's spot-lock / lineup role, a bot's role) does (SetCallRules.setterHuman).
function BotService:SetterIsHuman(team: string): boolean
	if mode == "Off" or mode == "Dummies" then
		return false
	end
	local seats: { SetCallRules.SetterSeat } = {}
	for _, b in bodies do
		if b.team == team then
			local task = b.task
			table.insert(
				seats,
				{ human = false, role = b.role, setting = task ~= nil and task.kind == "set" }
			)
		end
	end
	if team == humanTeam then
		local n = math.max(teamSize, 1)
		for _, e in humans do
			if e.slot ~= 0 then
				table.insert(
					seats,
					{ human = true, role = e.role or BotTeam.roleFor(roleSlot(e.slot), n), setting = false }
				)
			end
		end
	end
	return SetCallRules.setterHuman(seats)
end

-- T-136 part 1: the rally's possession and its team-touch count now (SetCallRules.afterTouch, after each touch).
function BotService:Possession(): (string?, number)
	return rally.possession, rally.touches
end

function BotService:TeamOfPlayer(player: Player): Types.TeamId?
	if mode == "Off" or mode == "Dummies" or not humanEntry(player) then
		return nil
	end
	return humanTeam
end

-- Are practice bots out? (TechniqueService: practice cooldown for Stillpoint.)
function BotService:IsOn(): boolean
	return #bodies > 0
end

-- R-048: every bot as a Stillpoint defender (Types.FreezeDefender, keyed by tostring(UserId)), from the body model at
-- the current game time (an airborne body evaluated at that instant, not its last Heartbeat step): root,
-- facing, velocity (horizontal + the floated jump's vertical speed now, JumpMath.vyAfter), airborne, the block box
-- (held = the body's block jump or the delivered ActionState, then TouchMath.blockActive), Zone end (rig NetZoneUntil).
function BotService:GetFreezeDefenders(): { [string]: Types.FreezeDefender }
	local out: { [string]: Types.FreezeDefender } = {}
	local g = now()
	for _, b in bodies do
		local air = b.air
		local vel = Vector3.zero
		local pos = b.pos
		local lean, steer = 0, nil
		if air then
			lean, steer = BotDriver.glideView(air, g) -- T-104 part 2: the glide the map moves the root by
			-- At the freeze instant, not the last Heartbeat step (b.pos is up to a frame old; a bot rising at 30 studs/s
			-- would sit ~0.5 stud low on the map). Studio R-048 Pass: 5/5 red edge cells were blocked before this.
			local tau = math.min(g - air.t0, air.landAt)
			local _, hv = BotDriver.airCarry(air, tau)
			-- T-209: the arc as the body flies it (BotDriver.airRoot: stopped by the net wall, T-128), not the raw
			-- carry: a running block jump pinned at the wall was drawn up to ~0.9 stud across the net plane.
			local root = BotDriver.airRoot(air, tau)
			pos = Vector3.new(root.X, STAND + BotBrain.rise(air.vy0, tau, air.run), root.Z)
			local vy = BotBrain.vyAfter(air.vy0, tau, air.run)
			vel = hv + Vector3.new(0, vy, 0)
		end
		-- T-090 / T-092: a diving bot (a pre-dive can be under way at the hitter's contact) has no receive box and no
		-- block box (airborne, no motion); while its dive hasn't touched, `dive` gives the map its dive box.
		local dive = b.dive
		local airborne = air ~= nil or dive ~= nil
		local held = dive == nil and ((air ~= nil and air.block) or PlayerStateService:IsBlocking(b.bot))
		local zoneUntil = b.rig:GetAttribute("NetZoneUntil")
		out[tostring(b.bot.UserId)] = {
			pos = pos,
			vel = vel,
			facing = TouchMath.flatUnit(b.facing) or BotBrain.netFacing(b.side),
			airborne = airborne,
			block = TouchMath.blockActive(held, airborne, pos),
			zoneUntil = if type(zoneUntil) == "number" then zoneUntil else 0,
			standY = STAND,
			run = if air then air.run else nil, -- T-241: the jump's own float
			lean = if lean ~= 0 then lean else nil,
			steer = steer,
			dive = if dive and not dive.used
				then { at = dive.at, dir = dive.dir, start = dive.start }
				else nil,
		}
	end
	return out
end

-- T-082: TechniqueService registers its handlers (request / pick / cooldown) so bots reach them.
function BotService:SetTechniqueHooks(hooks: TechniqueHooks)
	state.techniqueHooks = hooks
end

-- T-082: a freeze started by a bot (TechniqueService, after Net.Freeze went out). The hitter bot builds the map the
-- client would draw from this payload, picks (StillpointMath.botPick) and queues the pick after its think delay.
function BotService:OnFreeze(payload: Types.FreezePayload)
	local b = byId(payload.hitterId)
	if not b then
		return
	end
	local body = b :: Body
	local started = GameClock.realNow()
	local think = BotBrain.range(rng, Tune.get("Bot.StillpointThinkMin"), Tune.get("Bot.StillpointThinkMax"))
	local side = payload.side or body.side
	task.spawn(function()
		-- R-182: nothing of the map in the accept Heartbeat (the freeze holds the ball; the pick waits for `think`)
		task.wait()
		if not GameClock.isFrozen() or not table.find(bodies, body) then
			return
		end
		local defs = StillpointMath.defendersFromPayload(
			payload.defenders,
			side,
			payload.gameT or now(),
			floatGravity() -- T-241: both jump kinds' floats
		)
		local cellSize = Tune.get("Techniques.Stillpoint.CellSize")
		-- R-182: the map and the pick's scoring run at most Bot.StillpointMapBudget of CPU a frame, raised only as far
		-- as finishing one frame before the pick time (started + think) needs (MapPace). The pick's work is reserved
		-- up front (Bot.StillpointPickReserve of the map) and set exactly once the map is done. A freeze that ends (or a bot
		-- that leaves) mid-way stops the work.
		local mapCells = #StillpointMath.cellCentres(side, cellSize)
		local pace = MapPace.new(
			math.ceil(mapCells * (1 + Config.Bot.StillpointPickReserve)),
			Config.Bot.StillpointMapBudget,
			Config.Bot.StillpointMapFrame,
			started + think - Config.Bot.StillpointMapFrame
		)
		MapPace.resume(pace, os.clock(), GameClock.realNow())
		local stopped = {} -- the pcall's error value when the freeze ended / the bot left mid-way
		local function paced()
			if not MapPace.tick(pace, os.clock()) then
				return
			end
			task.wait()
			if not GameClock.isFrozen() or not table.find(bodies, body) then
				error(stopped, 0)
			end
			MapPace.resume(pace, os.clock(), GameClock.realNow())
		end
		local ok, result = pcall(
			StillpointMath.coverage,
			payload.contactPos,
			side,
			payload.power or 1,
			defs,
			cellSize,
			1,
			paced
		)
		if not ok then
			if result == stopped then
				return -- the freeze ended (timeout / mode change) or the bot is gone
			end
			error(result, 0)
		end
		local cells = result :: { StillpointMath.Cell }
		local mapTime = GameClock.realNow() - started
		local open = 0
		for _, c in cells do
			if not c.covered then
				open += 1
			end
		end
		MapPace.phase(pace, open, os.clock())
		local okPick, picked = pcall(
			StillpointMath.botPick,
			cells,
			defs,
			levelOf(body.team),
			function(): number
				return BotBrain.next(rng)
			end,
			Config.Bot.StillpointRedChance,
			paced
		)
		if not okPick then
			if picked == stopped then
				return
			end
			error(picked, 0)
		end
		local pick = picked :: StillpointMath.BotPick?
		local waitFor = started + think - GameClock.realNow()
		if waitFor > 0 then
			task.wait(waitFor)
		end
		if not GameClock.isFrozen() or not table.find(bodies, body) then
			return -- the freeze ended (timeout / mode change) or the bot is gone
		end
		if not pick then
			bump("stillpointNoPick")
			print(`[NET] Bot {body.bot.Name} Stillpoint: no cell on the map ({#cells} cells), no pick`)
			return
		end
		local p = pick :: StillpointMath.BotPick
		bump("stillpointPicks")
		print(
			string.format(
				"[NET] Bot %s Stillpoint pick (%.2f, %.2f) %s margin %.2f (%d open / %d covered, %d defenders, think %.2f s, map %.3f s in %d frames)",
				body.bot.Name,
				p.pos.X,
				p.pos.Z,
				if p.covered then "blue" else "red",
				if p.margin == math.huge then -1 else p.margin,
				open,
				#cells - open,
				#defs,
				think,
				mapTime,
				pace.frames
			)
		)
		sendReal(body, { kind = "pick", target = p.pos })
	end)
end

-- T-094: TechniqueService brackets a Stillpoint pick's spike (true before TouchService:StillpointSpike, false after):
-- that touch's flight is not audited for misses (the defenders are held by design, as MatchSim's "Stillpoint").
function BotService:MarkStillpointPick(on: boolean)
	state.pickNext = on
end

-- R-048: the bodies' positions by UserId (TechniqueService checks they don't move across a freeze).
function BotService:BodySnapshot(): { [number]: Vector3 }
	local out = {}
	for _, b in bodies do
		out[b.bot.UserId] = b.pos
	end
	return out
end

function BotService:Init()
	-- T-118: a human holds its team A slot (and keeps playing it) until the next rally start's hand-off.
	RoleService:SetSlotHolder(function(player: Player): boolean
		return PracticeMath.botCount(mode) > 0 and humanEntry(player) ~= nil
	end)
end

local function debugBridge()
	local debugFolder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
	debugFolder.Name = "NetDebug"
	debugFolder.Parent = ServerStorage
	-- T-117: the autopilot's server -> client remote (only with the debug bridges; a live game never has it). The
	-- server never reads it: a client's message is dropped at once (a handler, so nothing queues).
	local remoteFolder = ReplicatedStorage:FindFirstChild("NetDebugRemote") or Instance.new("Folder")
	remoteFolder.Name = "NetDebugRemote"
	remoteFolder.Parent = ReplicatedStorage
	local apRemote = Instance.new("RemoteEvent")
	apRemote.Name = "AutopilotTask"
	apRemote.OnServerEvent:Connect(function() end)
	apRemote.Parent = remoteFolder
	autopilotRemote = apRemote
	local fn = Instance.new("BindableFunction")
	fn.Name = "BotDebug"
	fn.OnInvoke = function(op: string, a: any, b: any, c: any): any
		if op == "mode" then
			assert(PracticeMath.isOpponents(a), `BotDebug mode: {a}`)
			local player = if b then Players:GetPlayerByUserId(b) else Players:GetPlayers()[1]
			setMode(player, a, c == true)
			return #bodies
		elseif op == "list" then
			local out = {}
			for _, x in bodies do
				table.insert(out, {
					id = x.bot.UserId,
					name = x.bot.Name,
					pos = x.pos,
					airborne = x.air ~= nil,
					task = if x.task then x.task.kind else nil,
					defence = if x.task then x.task.defence else nil, -- T-090 Studio look: read role
					goal = if x.task then x.task.goal else nil,
					team = x.team,
					facing = x.facing, -- T-114 part 2 (engine scenario b): reported with the lean
					lean = x.bot.blockLean,
				})
			end
			return out
		elseif op == "setscore" then
			-- T-131 slice 2a (owner debug, Studio): points a-b (teams) with sets won c = { A, B } (nil = 0-0), e.g.
			-- ("setscore", 24, 23) to see a set end, ("setscore", 14, 13, { A = 1, B = 1 }) for the deciding set to 15.
			-- R-181: only in the point pause; a live rally / pending serve is refused and nothing changes.
			local allowed, refusal = MatchFlow.setScoreAllowed(state.matchOn, state.nextServeAt)
			if not allowed then
				print(`[NET] BotDebug {refusal}`)
				return false
			end
			local sets = if type(c) == "table" then c else { A = 0, B = 0 }
			local ok, why = MatchFlow.setScore(match, a, b, sets.A, sets.B, LIVE_SWAP)
			assert(ok, `BotDebug setscore: {why}`)
			-- T-131 slice 2b: an even set puts the teams on swapped sides now (meant between rallies); the same team
			-- keeps the serve
			state.sideTarget = SideSwap.target(match, "point")
			if humanTeam ~= state.sideTarget then
				applySides()
				rally = Rules.newRally(Rules.other(rally.servingTeam))
			end
			score = MatchFlow.sideScore(match)
			state.recSets =
				{ A = match.sets[Rules.teamOn(match, "A")], B = match.sets[Rules.teamOn(match, "B")] }
			state.banner = ""
			publishMatch()
			print(
				string.format(
					"[NET] Match: set %d, %d-%d, sets %d-%d (BotDebug)",
					match.set,
					a,
					b,
					sets.A,
					sets.B
				)
			)
			return true
		elseif op == "rally" then
			assert(a == "A" or a == "B", `BotDebug rally: team {a}`)
			state.nextServeAt = nil
			startRally(a)
			return true
		elseif op == "stillpoint" then
			assert(a == "auto" or a == "always" or a == "never", `BotDebug stillpoint: {a}`)
			state.stillpointMode = a
			if b == true and state.techniqueHooks then
				for _, x in bodies do
					(state.techniqueHooks :: TechniqueHooks).resetCooldown(x.bot)
				end
			end
			return state.stillpointMode
		elseif op == "seed" then
			assert(
				a == nil or (type(a) == "number" and a >= 1 and a < 2 ^ 31 and a == math.floor(a)),
				`BotDebug seed: {a}`
			)
			state.seedOverride = a
			return botSeed()
		elseif op == "difficulty" then
			assert(a == nil or (type(a) == "number" and a >= 0 and a <= 1), `BotDebug difficulty: {a}`)
			state.difficultyOverride = a -- the opponents' level (nil = Tune Bot.PracticeDifficulty); teammates stay at 1
			return levelOf(oppTeam())
		elseif op == "formation" then
			local out = {}
			for _, x in bodies do
				table.insert(out, {
					name = x.bot.Name,
					team = x.team,
					slot = x.slot,
					role = x.role,
					position = BotTeam.courtPosition(x.slot, serverIdx[x.team], teamSize),
					pos = x.pos,
					goal = if x.task then x.task.goal else nil,
				})
			end
			local hs = {}
			for _, e in humans do
				table.insert(hs, { name = e.player.Name, id = e.player.UserId, slot = e.slot })
			end
			return {
				bots = out,
				serverIdx = table.clone(serverIdx),
				humanSlot = if humans[1] then humans[1].slot else 0,
				humans = hs,
				teamSize = teamSize,
			}
		elseif op == "join" then
			local player = Players:GetPlayerByUserId(a)
			assert(player, `BotDebug join: no player {a}`)
			RoleService:SetRole(player, "Player", "BotDebug join") -- T-118: joins at the next rally start
			return #humans
		elseif op == "autoserve" then
			assert(type(a) == "boolean", "BotDebug autoserve: boolean")
			state.autoServe = a
			if not a then
				ServeService:ClearAll() -- nobody keeps holding a serve ball while serves are paused
			end
			return state.autoServe
		elseif op == "parity" then
			if a == "start" then
				state.parity.on = true
			elseif a == "stop" then
				state.parity.on, state.parity.open = false, nil
			elseif a == "clear" then
				table.clear(state.parity.records)
				state.parity.open = nil
			elseif a == "dump" then
				return DecisionParity.dump(state.parity)
			else
				assert(a == "count", `BotDebug parity: {a}`)
			end
			return #state.parity.records
		elseif op == "autopilot" then
			-- T-117 part 2: the brain's task for this player's slot drives its character through its own client's
			-- InputInject (AutopilotController). Returns the new state.
			assert(
				type(a) == "number" and (b == nil or type(b) == "boolean"),
				"BotDebug autopilot: userId, boolean?"
			)
			local player = Players:GetPlayerByUserId(a)
			assert(player, `BotDebug autopilot: no player {a}`)
			if b == nil then
				return autopilot[a] == true
			end
			if b then
				autopilot[a] = true
			else
				Autopilot.off(switches, a)
				local remote = autopilotRemote
				if remote then
					remote:FireClient(player, false) -- the client lets go of every key and stops moving
				end
			end
			print(string.format("[NET] Autopilot %s for %s (T-117)", if b then "ON" else "OFF", player.Name))
			return b
		elseif op == "stats" then
			local out = table.clone(state.stats)
			out.scoreA, out.scoreB = score.A, score.B
			return out
		end
		local body = byId(a)
		assert(body, `BotDebug {op}: no bot {a}`)
		if op == "place" then
			if typeof(c) == "Vector3" then -- T-114 part 2: an optional facing (flattened), e.g. square to the net
				body.facing = TouchMath.flatUnit(c) or body.facing
			end
			body.pos = Vector3.new((b :: Vector3).X, STAND, (b :: Vector3).Z)
			body.task, body.air, body.dive, body.press, body.chargeFrom = nil, nil, nil, nil, nil
			writeRoot(body, true)
			return true
		elseif op == "velocity" then
			body.debugVel =
				{ v = Vector3.new((b :: Vector3).X, 0, (b :: Vector3).Z), untilT = now() + (c or 1) }
			return true
		elseif op == "jump" then
			local o = c or {}
			body.debugJump = {
				at = b :: number,
				charge = o.charge or 0,
				block = o.block == true,
				running = o.running == true,
			}
			return true
		elseif op == "touch" then
			assert(type(b) == "string" and type(c) == "number", "BotDebug touch: id, kind, t")
			local traj = BallService:GetLiveTrajectory()
			assert(traj or b ~= "Spike", "BotDebug touch: a Spike needs a live ball")
			if b == "Spike" and body.spikeFrom == nil then
				body.spikeFrom = c - Tune.get("Spike.ChargeTime") -- a debug spike is fully charged (no LMB hold to time)
			end
			return send(body, { kind = "touch", payload = requestFor(body, b, c, traj :: Traj) }, c)
		elseif op == "aimat" then
			assert(b == nil or typeof(b) == "Vector3", "BotDebug aimat: id, Vector3 | nil")
			body.debugAimAt = b
			return true
		elseif op == "glide" then
			-- T-114 part 2 (engine scenario b): an airborne block arc glides + leans to side b (-1 / 0 / 1) from now, by the
			-- brain's own BotDriver.steerAir (the lean at once, the move one Bot.AirInputDelay later). Returns false when
			-- the body isn't on a block arc or already holds that side.
			assert(b == -1 or b == 0 or b == 1, "BotDebug glide: id, side -1 | 0 | 1")
			local air = body.air
			if not air or not air.block then
				return false
			end
			local changed = BotDriver.steerAir(air, now(), b, body.facing)
			syncLean(body, now())
			return changed
		elseif op == "passive" then
			body.passive = b == true
			if body.passive then
				body.task = nil
			end
			return true
		end
		error(`BotDebug: unknown op {op}`)
	end
	fn.Parent = debugFolder
end

function BotService:Start()
	if not Config.Practice.Enabled then
		return
	end
	Workspace:SetAttribute(PracticeMath.OPPONENTS_ATTRIBUTE, mode)
	Net.PracticeDummies().OnServerEvent:Connect(onRequest)
	Players.PlayerRemoving:Connect(function(player: Player)
		state.lastRequest[player] = nil
		onLeave(player)
	end)
	PracticeService.ModeChanged:Connect(function(m: string)
		autopilotOffAll("practice mode " .. m) -- R-126
		if m ~= "Off" and #bodies > 0 then
			setMode(state.owner, "Off") -- the ball machine and the bots don't share the court
		end
	end)
	RoleService.RoleChanged:Connect(function(player: Player, role: RoleRules.Role)
		if Autopilot.onRole(switches, player.UserId, role) then
			sendAutopilotOff(player, "role " .. role) -- R-126
		end
	end)
	TouchService:SetOneVsOne(function(): boolean
		return teamSize == 1 -- R-142: Bots1, the same rule as Rules.applyTouch's oneVsOne
	end)
	-- T-271 item 3: the lab attribute set while bots play turns them Off (the dummies stay).
	Workspace:GetAttributeChangedSignal(FxStageMath.LAB_ATTRIBUTE):Connect(function()
		if labParked() and PracticeMath.botCount(mode) > 0 then
			setMode(state.owner, "Off")
		end
	end)
	TouchService:SetRosterCheck(function(player: Player): boolean
		-- T-268 K5: a Player who joined mid-rally is off the roster until the rally-start hand-off adds him
		return TouchMath.offRoster(state.matchOn, true, BotService:TeamOfPlayer(player))
	end)
	BallService.Changed:Connect(onChanged)
	BallService.Taped:Connect(onTaped)
	BallService.Landed.Event:Connect(onLanded)
	RecorderService:SetTeamResolver(function(userId: number?): string?
		return if mode == "Off" or mode == "Dummies" then nil else teamOf(userId)
	end)
	RunService.Heartbeat:Connect(
		require(ReplicatedStorage.Shared.PerfProbe).wrap("BotService.heartbeat", function()
			step()
			-- T-086: the replay sample runs here, after the bodies moved this frame (one call site, so the order doesn't
			-- depend on Heartbeat connection order).
			ReplayService:Sample()
		end)
	)
	-- T-114: also in an engine-test task on the private test place (DebugGate: the task script sets NetEngineTest
	-- before it starts the services; a client can't set a server Workspace attribute, and the real game never sets it).
	if DebugGate.on() then
		debugBridge()
	end
end

return BotService
