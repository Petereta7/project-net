--!strict
-- T-081 headless bot matches (a test / tool helper, not shipped). A fixed-step match between two teams of N bots
-- (N = 1..6) on the real shared modules: BallSim (plan, net bounce / tape / antenna), Trajectory, TouchMath (every
-- hitbox, builder, serve / spike / set / receive / block / dive velocity), Rules, Stamina, Zone, JumpMath, DiveMath,
-- FreezeClock / TechniqueMath / StillpointMath (Stillpoint). The "server" below is TouchService's checks re-stated as thin
-- calls into those modules, in the same order; nothing is copied out of a Service.
--
-- Bot body: a point root at the T062 rig's standing root height (BotBrain.STANDING_Y), facing turned instantly, running at
-- up to Movement.SprintSpeed (stamina drains), floated jumps (JumpMath; charge, standing / running), dives (DiveMath).
-- Touches are found like a client (the hitbox swept over the frame's ball move, tolerance 0, entry time interpolated) and
-- judged like the server (TouchMath.serverSweepSegment at that time, Config.Net.HitTolerance, root rewound between the
-- frame's two samples). The frame is split at every planned net / tape / antenna / landing event, so a touch and an event
-- in the same frame happen in the right order; after a touch the rest of that frame's requests are "stale" (R-004).
-- No lag: the landing ends the rally at its planned time (LandingGrace only matters for rewound requests).
--
-- Invariants (checked every frame; a violation errors with the seed, frame, rally log and a state dump):
--   net       the ball never passes the net plane below the net top or outside the antennas without a bounce
--   touches   at most 3 team touches; no double touch except after a block; Rules agree with an independent recount
--   score     only changes when a rally ends, by one point to the Rules.pointWinner / faultWinner team (recounted)
--   stuck     jump charge, air time, spike charge, dive, serve hold, press buffers and freezes last no longer than their
--             Config maximum + 1 frame; a rally ends within MAX_RALLY s
--   freeze    ends within FreezeTime + 1 frame, the ball doesn't move during it
--   ranges    stamina in [0, Max], Zone points in [0, MaxPoints]
--   clock     game time never goes backwards
--   pick      a Stillpoint pick's untouched spike lands within 0.1 of its cell centre; red picks are untouched by the
--             (stationary after the unfreeze) defenders' boxes, blue picks touch one (the R-042 map-vs-reality check)

local AttackProbe = require("../src/shared/AttackProbe")
local BallSim = require("../src/shared/BallSim")
local BlockResolve = require("../src/shared/BlockResolve")
local BotBrain = require("../src/shared/BotBrain")
local BotLimits = require("../src/shared/BotLimits")
local BotParams = require("./BotParams")
local BotDriver = require("../src/shared/BotDriver")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local DiveMath = require("../src/shared/DiveMath")
local FreezeClock = require("../src/shared/FreezeClock")
local JumpMath = require("../src/shared/JumpMath")
local JumpSetTally = require("../src/shared/JumpSetTally")
local BotViewOf = require("../src/shared/BotViewOf")
local MatchLog = require("../src/shared/MatchLog")
local MissTracker = require("../src/shared/MissTracker")
local Rules = require("../src/shared/Rules")
local SideSwap = require("../src/shared/SideSwap")
local Stamina = require("../src/shared/Stamina")
local StillpointMath = require("../src/shared/StillpointMath")
local TechniqueMath = require("../src/shared/TechniqueMath")
local TouchMath = require("../src/shared/TouchMath")
local BotTeam = require("../src/shared/BotTeam")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local Zone = require("../src/shared/Zone")

type Trajectory = Trajectory.Trajectory
type Task = BotBrain.Task

local MatchSim = {}

-- s of game time: the "a rally that never ends" backstop (the live game has no rally limit). T-129: 60 -> 180: with
-- the 21-stud dive two perfect bot teams dig minute-long rallies of real touches (MatchSim.spec seed 83001: 20 spikes, 16
-- dug by dives; sweep seed 8511 phase 2); a broken state still never ends, and the per-body stuck checks are separate.
MatchSim.MAX_RALLY = 180
MatchSim.PICK_TOLERANCE = 0.1 -- studs: a pick lands this close to its cell centre
local STAND = BotBrain.STANDING_Y
local LOG_LINES = 60

export type Bot = {
	id: number,
	team: string,
	side: number,
	slot: number,
	role: string,
	pos: Vector3,
	prevPos: Vector3,
	vel: Vector3,
	facing: Vector3,
	stamina: Stamina.State,
	zone: Zone.State,
	air: Air?,
	lastAir: Air?,
	chargeFrom: number?,
	spikeFrom: number?,
	blockHeld: boolean,
	blockLatched: boolean, -- R-053: the ball is inside the block box since the last fire (ActionController's latch)
	stance: boolean,
	dive: BotDriver.Dive?,
	serveHoldFrom: number?,
	press: BotDriver.Press?,
	task: Task?,
	lastGroundedX: number?,
	empty: boolean?, -- T-104 metrics: stamina at 0 last frame (an "empty" event on each new empty)
	stillpointReadyAt: number,
	passive: boolean,
	debugVel: { v: Vector3, untilT: number }?, -- BotDriver.Body (game-only BotDebug fields, never set here)
	debugJump: { at: number, charge: number, block: boolean, running: boolean }?,
	aimBase: Vector3?, -- BotDriver.Body (T-173)
	landed: { air: Air, held: boolean, at: number }?, -- T-089: the arc that ended on frame `at` (BlockResolve's view of it)
	human: boolean?, -- R-117 (tests/RoleSwitch): a human's slot; its view says human (BotService humanViewOf)
	idle: boolean?, -- R-117 (tests/RoleSwitch): a Spectator still holding its slot until the next rally start (no input)
}

type Air = BotDriver.Air

export type Ball = {
	traj: Trajectory,
	plan: BallSim.Plan,
	kind: string,
	toucher: number?,
	issuedAt: number,
	version: number,
	serve: boolean,
	-- T-089: a Spike path reaches the other bots only Bot.VirtualLatency after contact (the server accepts it then and
	-- broadcasts it): their own detection starts at visibleAt; until then the server resolves blocks on it (resolve).
	visibleAt: number?,
	resolve: { hitter: Bot, kind: string, from: number, untilT: number }?,
	spikePath: Trajectory?, -- T-089: on a server-resolved Block, the spike path it replaced (flown up to the entry)
}

-- T-094: what BotTeam.missAudit needs for the live ball (MissTracker, shared with BotService).
export type Audit = MissTracker.Audit

export type Recount = {
	team: string?,
	count: number,
	last: number?,
	lastBlock: boolean,
	serving: string,
	serveLive: boolean,
}

export type Pick = {
	hitter: number,
	cell: Vector3,
	blue: boolean,
	reason: string?,
	version: number,
	defenders: { { bot: Bot, block: boolean, receive: boolean, dive: BotDriver.Dive?, mult: number } },
	touched: string?,
	nearest: number?, -- smallest extra inflation (studs, of NEAR_STEPS) at which an untouched path would touch a box
	safeBlue: boolean?, -- R-050: would the map at the default MapBlockSafety have drawn this cell blue (diagnostics)
	landed: boolean,
	done: boolean,
}

export type Options = {
	fps: number,
	teamSize: number,
	seed: number,
	practice: boolean?, -- Stillpoint uses the practice cooldown (more picks per run)
	stillpointChance: number?, -- override of the brain's Stillpoint choice (tests; 0 = bots never use it)
	difficulty: number?, -- T-083: BotBrain difficulty 0..1 (nil = Config.Bot.Difficulty, max)
	mapBlockSafety: number?, -- R-050: the map's block-box growth (nil = Tune Techniques.Stillpoint.MapBlockSafety; 0 = before R-050)
	record: boolean?, -- T-084: keep a MatchLog event stream in sim.events (tests/MatchRecord writes / replays it)
	latency: number?, -- T-089: one-way latency of a spike path to the other bots (nil = Tune Bot.VirtualLatency, 0 = off)
	gridPhase: number?, -- T-090 part 7: offset of the hitters' planAttack tc grid (s; 1/60 = the half-step row, nil = 0)
	aimIgnoresBlock: boolean?, -- T-090 part 7 (tests): hitters aim without their block check, so blocks happen
	aimCommit: number?, -- A-054: Bot.AimCommit override (s; the 0.10 / 0.15 / 0.20 rows; 0 = aim at the contact as before; nil = Tune)
	ownersMiss: boolean?, -- R-074 / R-065 (tests): the owner of a set / receive never presses, so only a backup can play it
	tune: { [string]: number }?, -- T-095: Tune overrides for the match (MatchRecord applies them around the run; MatchSim reads Tune.get)
	-- T-108 part 2: common random numbers. Every draw comes from its own stream (purpose x team, MatchSim.STREAMS),
	-- reseeded at each rally from (seed, rally number), so a candidate and the champion meet the same serves, errors and
	-- picks. nil / false = the one shared sim.rng, as before (every existing seed plays exactly as it did).
	crn: boolean?,
	seamAudit: boolean?, -- A-124 (a): the `read` event carries the whole take-off read (BotBrain.auditReadCells; recording only)
	blockAudit: boolean?, -- A-141: a `blockaudit` line after every accepted Block (box-local contact, wipe; recording only)
	readShift: number?, -- A-161: BotBrain._readShiftForTests for the recording (MatchRecord.record; test only, nil = 0)
	readShiftTimeOnly: boolean?, -- Q-117: BotBrain._readShiftTimeOnlyForTests (the shift moves the read's times only)
	perf: boolean?, -- T-139 part 2 (tests/MatchRecord only): a `perf` line per Recording.PerfSeconds of game time (sim frame wall ms)
	-- T-108 part 3a (A-073): per-team bot params (team -> BotParams set, validated at MatchSim.new). Each team's
	-- planning (BotDriver's scope), body steps, aim commits, touch requests, serve choice and Stillpoint start / pick
	-- run inside Tune.withOverrides(teamParams[team], ...). nil / a missing team = no layer (the code path as before).
	teamParams: { [string]: { [string]: number } }?,
	-- T-131: play the match format (Rules.matchPoint: best of 3, 25 / 25 / 15, win by 2; after a set the teams swap
	-- sides, a Rules.SetBreak pause, the set's first server). nil / false = the old count (a set won resets the score
	-- and counts in sim.sets, no swap, no break): every existing run plays exactly as before.
	matchFormat: boolean?,
}

export type Stats = { [string]: number }

-- T-108 part 3b: drills (tests/Drills.luau builds them; MatchSim.drill plays one).
-- A lead touch: committed through the server's own `commit` at the drill's start, in order (Rules, the recount, the
-- audit and Zone see it like any accepted touch). The last lead touch's path is the live ball.
export type DrillLead = {
	bot: number,
	kind: string, -- the ball kind ("Receive", "Serve", "Spike" for a jump serve, ...)
	rule: string, -- the Rules kind ("Receive", "Serve", ...)
	contact: Vector3,
	v0: Vector3,
	feel: string, -- BallSim.feelFor kind of the path (the ball physics it flies with)
}
-- The drill's forced attack, for one team: its first attack after the start lands at targetFor(contact) (the spike's
-- direction = TouchMath.buildSpikeTo at the real launch speed; `feint` = a TouchMath.buildFeint toward it). nil from
-- targetFor (e.g. a middle attack in a pin drill) or an unreachable target = the bot's own aim (forced = false).
-- A-087 (T-108 part 3c), a class drill sets `inClass` instead: targetFor's non-nil answer then only says "this is the
-- drill's situation", and the target is the first cell of the hitter's own BotBrain.targets list (its own ranking, the
-- same defenders view and covered-path skip as BotBrain.attackAim) whose path inClass accepts. No open cell of the
-- class = the hitter keeps its own aim, forced = false, classDenied = true (the drill plays on and scores).
export type DrillAttack = {
	team: string,
	targetFor: (contact: Vector3) -> Vector3?,
	inClass: ((contact: Vector3, v0: Vector3) -> boolean)?,
	feint: boolean?,
	used: boolean?,
	forced: boolean?, -- set when the attack happens: true = the drill's target was used
	classDenied: boolean?, -- set when a class drill's situation came up but no open cell of the class was left
}
export type DrillHooks = { attack: DrillAttack? }
export type DrillStart = {
	key: number, -- the CRN key (MatchSim.reseed): the same key = the same draws
	serving: string, -- the team that served this rally (its rotation / formation: BotBrain.startSpots)
	rotation: { A: number, B: number }?, -- each team's last server (lineup slot in position 1; nil = as the sim has it)
	place: { [number]: Vector3 }?, -- bot id -> root (overrides the start spot)
	lead: { DrillLead },
	-- A-090 item 2: true = no lead touches; `serving` serves with the normal serve model (MatchSim.rally's server, spot,
	-- serve task and serve clock), so the other team's first ball comes out of a real serve and the serving team's
	-- positions out of the game's own rally flow.
	serve: boolean?,
	attack: DrillAttack?,
	stop: ((sim: Sim) -> boolean)?, -- the end rule, read after every frame (nil = the point ends it)
}

local function other(team: string): string
	return if team == "A" then "B" else "A"
end

local function rootCF(pos: Vector3, facing: Vector3): CFrame
	return CFrame.lookAt(pos, pos + facing)
end

local function fmtV(v: Vector3): string
	return string.format("(%.2f, %.2f, %.2f)", v.X, v.Y, v.Z)
end

-- Invariant checks (pure; each returns a violation message or nil) ------------------------------------------------

local Checks = {}
MatchSim.Checks = Checks

-- The ball centre where it crossed the net plane without a bounce.
function Checks.crossing(pos: Vector3): string?
	if math.abs(pos.Z) > BallSim.crossingHalfWidth() + 1e-6 then
		return `ball crossed the net plane outside the antennas at {fmtV(pos)}`
	end
	if pos.Y < Court.netTopY() - 1e-6 then
		return `ball passed through the net at {fmtV(pos)}`
	end
	return nil
end

-- The independent touch recount's verdict on a touch (nil = legal).
function Checks.predictFault(r: Recount, kind: string, id: number, team: string, oneVsOne: boolean): string?
	if kind == "Serve" then
		return nil
	end
	if r.serveLive and team == r.serving then
		return "ServeTouch"
	end
	if r.team ~= team then
		return nil
	end
	if not oneVsOne and r.last == id and not r.lastBlock then
		return "DoubleTouch"
	end
	local n = r.count + (if kind == "Block" then 0 else 1)
	if n > Config.Rules.MaxTouches then
		return "FourTouches"
	end
	return nil
end

function Checks.applyRecount(r: Recount, kind: string, id: number, team: string)
	local block = kind == "Block"
	if kind == "Serve" then
		r.team, r.count, r.last, r.lastBlock, r.serveLive = r.serving, 0, id, false, true
		return
	end
	r.serveLive = false
	if r.team ~= team then
		r.team = team
		r.count = if block then 0 else 1
	elseif not block then
		r.count += 1
	end
	r.last, r.lastBlock = id, block
end

-- Rules' state vs the recount after an accepted touch.
function Checks.touches(state: Rules.RallyState, r: Recount): string?
	if state.touches > Config.Rules.MaxTouches then
		return `{state.touches} team touches`
	end
	if state.possession ~= r.team or state.touches ~= r.count or state.lastToucher ~= r.last then
		return `Rules (possession {state.possession}, touches {state.touches}, last {state.lastToucher}) vs recount ({r.team}, {r.count}, {r.last})`
	end
	return nil
end

-- The recount's point winner for a landing / antenna (in -> the other side of where it landed; else the last
-- touching team, the server before any touch, loses).
function Checks.expectedWinner(r: Recount, landedSide: string, isIn: boolean, reason: string): string
	if isIn and reason == "In" then
		return other(landedSide)
	end
	return other(r.team or r.serving)
end

function Checks.score(before: Rules.Score, after: Rules.Score, ended: string?): string?
	local dA, dB = after.A - before.A, after.B - before.B
	if dA == 0 and dB == 0 then
		return nil
	end
	if ended == nil then
		return `score changed {before.A}-{before.B} -> {after.A}-{after.B} without a rally end`
	end
	if not ((dA == 1 and dB == 0 and ended == "A") or (dA == 0 and dB == 1 and ended == "B")) then
		-- A set ending resets the score to 0-0.
		if not (after.A == 0 and after.B == 0) then
			return `score {before.A}-{before.B} -> {after.A}-{after.B}, winner {ended}`
		end
	end
	return nil
end

function Checks.clock(prev: number, now: number): string?
	if now < prev then
		return `game clock went backwards {prev} -> {now}`
	end
	return nil
end

function Checks.ranges(b: Bot): string?
	local s = b.stamina.value
	if s ~= s or s < 0 or s > Config.Stamina.Max then
		return `bot {b.id} stamina {s}`
	end
	local z = b.zone.points
	if z ~= z or z < 0 or z > Config.Zone.MaxPoints then
		return `bot {b.id} Zone points {z}`
	end
	return nil
end

-- T-235: cached per float (Jump.FloatTime, RunFloatGravityCut (T-241: the running jump's own), RunMaxHeight): a pinned row (tests/JumpPre235) runs
-- the old float, so a cache filled there must not judge a later row on today's float (was one cache for the run).
local MAX_AIR: number? = nil
local airFt, airCut, airH = -1, -1, -1
local function maxAir(): number
	local ft, cut, h =
		Tune.get("Jump.FloatTime"), Tune.get("Jump.RunFloatGravityCut"), Tune.get("Jump.RunMaxHeight")
	if not MAX_AIR or ft ~= airFt or cut ~= airCut or h ~= airH then
		MAX_AIR = BotBrain.airTime(BotBrain.launchVy(1, true), true)
		airFt, airCut, airH = ft, cut, h
	end
	return MAX_AIR :: number
end

local bufferOf = BotDriver.bufferOf -- T-098: the press buffer the driver uses (Tune), so the check matches it

-- T-104: a bot's root never reaches the net plane (GDD faults: net touch / crossing space), on the ground or on an arc
-- (a running take-off's carry, a jump serve's run is behind its own baseline).
function Checks.netPlane(b: Bot): string?
	if b.pos.X * b.side < BotDriver.NET_MARGIN - 1e-6 then
		return `bot {b.id} root at {fmtV(b.pos)} past the net margin (side {b.side})`
	end
	return nil
end

-- Stuck states: every timed state ends within its Config maximum + 1 frame.
function Checks.stuck(b: Bot, t: number, dt: number): string?
	local eps = dt + 1e-9
	-- R-147 item 2: a charge carries to a retimed take-off (held past ChargeTime, like a player holding Space, the
	-- charge capped at 1), so it is stuck only when no take-off is left to end it
	local task = b.task
	local takeoffAhead = task ~= nil and task.jumpAt ~= nil and not b.passive
	if b.chargeFrom and not takeoffAhead and t - b.chargeFrom > Config.Jump.ChargeTime + eps then
		return `bot {b.id} charging a jump for {t - b.chargeFrom} s`
	end
	local air = b.air
	if air and t - air.t0 > maxAir() + eps then
		return `bot {b.id} airborne for {t - air.t0} s`
	end
	if b.spikeFrom and t - b.spikeFrom > maxAir() + eps then
		return `bot {b.id} charging a spike for {t - b.spikeFrom} s`
	end
	local dive = b.dive
	if dive and t - dive.at > Tune.get("Dive.Duration") + Tune.get("Dive.Recovery") + eps then
		return `bot {b.id} diving for {t - dive.at} s`
	end
	if b.serveHoldFrom and t - b.serveHoldFrom > Config.Serve.Clock + eps then
		return `bot {b.id} holding the serve for {t - b.serveHoldFrom} s`
	end
	local press = b.press
	if press and t - press.from > bufferOf(press.kind) + eps then
		return `bot {b.id} {press.kind} buffer armed for {t - press.from} s`
	end
	return nil
end

function Checks.freeze(start: number, real: number, dt: number, heldPos: Vector3, pos: Vector3): string?
	if real - start > Config.Techniques.Stillpoint.FreezeTime + dt + 1e-9 then
		return `freeze running {real - start} s`
	end
	if (pos - heldPos).Magnitude > 1e-9 then
		return `ball moved during the freeze {fmtV(heldPos)} -> {fmtV(pos)}`
	end
	return nil
end

-- A finished pick flight: `landPos` = where its untouched spike landed (nil if it was touched / ended otherwise).
-- `safety` = the map's block-box growth (R-050): a blue (block) pick whose path missed the real block box by no more than
-- that is the map's deliberate lean toward blue (a graze reads blue, never a false red), not a violation.
function Checks.pick(p: Pick, landPos: Vector3?, endedBy: string, safety: number?): string?
	-- R-155: any blue pick may miss its box by the map's edge tolerance (its finest chord vs the arc), a block box by
	-- the safety on top of that.
	local edge = StillpointMath.EDGE_TOLERANCE
	local graze = p.blue
		and p.touched == nil
		and p.nearest ~= nil
		and p.nearest <= (if p.reason == "block" then safety or 0 else 0) + edge
	if p.blue and p.touched == nil and not graze then
		return `blue ({p.reason}) pick {fmtV(p.cell)} touched no defender box (nearest box miss <= {p.nearest or "> 1"} studs)`
	end
	if not p.blue and p.touched then
		return `red pick {fmtV(p.cell)} touched a defender's {p.touched} box (default-safety map: {if p.safeBlue
			then "blue"
			else "red"})`
	end
	if p.touched == nil then
		-- R-155: a red pick inside the edge band (it touched a box only at the band's edge) that the real ball then
		-- touched is the same edge case from the other side.
		local redEdge = not p.blue and p.nearest ~= nil and p.nearest <= edge
		if (graze or redEdge) and endedBy == "touch" then
			-- A-088 item 2 (found at seed 8546, 60 fps, 6v6): the pick flight missed the block box by <= the safety, and the
			-- real ball (the frame-stepped relative block sweep) then touched a defender: the outcome blue predicts.
			return nil
		end
		if not landPos then
			return `untouched pick {fmtV(p.cell)} ended by {endedBy}, not a landing (nearest box miss <= {p.nearest or "> 1"} studs; default-safety map: {if p.safeBlue
				then "blue"
				else "red"})`
		end
		local d = Vector3.new(landPos.X - p.cell.X, 0, landPos.Z - p.cell.Z).Magnitude
		if d > MatchSim.PICK_TOLERANCE then
			return `pick {fmtV(p.cell)} landed {fmtV(landPos)}, {d} studs off`
		end
	end
	return nil
end

-- The sim -----------------------------------------------------------------------------------------------------------

export type Sim = {
	opts: Options,
	dt: number,
	rng: BotBrain.Rng,
	streams: { [string]: BotBrain.Rng }?, -- T-108 part 2: the CRN streams by purpose .. team (nil = CRN off)
	real: number,
	game: number,
	frame: number,
	clock: FreezeClock.Clock,
	bots: { Bot },
	byId: { [number]: Bot },
	ball: Ball?,
	version: number,
	plan: BotDriver.PlanState, -- the ball the tasks were planned for (T-098: BotDriver.replan)
	rally: Rules.RallyState,
	recount: Recount,
	score: Rules.Score,
	sets: Rules.Score,
	servingTeam: string,
	serverIdx: { [string]: number },
	rallyStart: number,
	rallyNo: number,
	ended: string?, -- winner of the rally that ended this frame
	over: boolean,
	freeze: {
		start: number,
		untilT: number,
		hitter: Bot,
		gameAt: number,
		contact: Vector3,
		version: number,
		pickAt: number?,
	}?,
	pick: Pick?,
	lostSpike: { [number]: number }, -- bot id -> ball version its spike was lost on (T-067 timeout)
	touchesThisRally: number,
	lastTouch: { kind: string, team: string, serve: boolean, pickBlue: boolean? }?,
	receivedServe: boolean,
	log: { string },
	stats: Stats,
	-- R-165: the bot setters' jump set tally (JumpSetTally; the same numbers BotService's rally line prints). Recording
	-- only: not in `stats`, so no report / hash moves.
	jumpSetTally: JumpSetTally.Tally,
	cellCache: { [number]: { Vector3 } },
	lastSide: number,
	events: { string }?, -- T-084: encoded MatchLog event lines (nil = not recording)
	-- R-054 step 1: every bot's root when the current (non-spike) ball passed its apex (recording only).
	peak: { version: number, t: number, pos: { [number]: Vector3 } }?,
	commit: BotDriver.CommitState?, -- T-090: the defence's take-off commit on the live set (T-098: BotDriver.commitCheck)
	reaim: BotDriver.ReaimState?, -- T-090 part 9: the block re-aim on the live set (BotDriver.blockReaim)
	-- T-097 part 2 slice 2c (A-100): the teams' intent boards (shared by plan / commit / the tick) and the tick's state
	intent: { [string]: BotBrain.IntentMemo },
	audit: Audit?, -- T-094: the receiving team's view of the live ball since the last accepted touch (recording only)
	onEvent: ((line: string, index: number) -> ())?, -- T-084: called per event (the replay stops at a mismatch)
	onFrame: ((sim: Sim) -> ())?, -- T-086: called at the end of every frame (ReplayTrack fidelity test)
	onRallyStart: ((sim: Sim) -> ())?, -- R-117: called by MatchSim.rally before the rally reset (tests/RoleSwitch's hand-off)
	-- T-139 part 2: called after every MatchSim.rally frame with that frame's wall time (ms, os.clock); nil = not timed
	onStep: ((sim: Sim, stepMs: number) -> ())?,
	drill: DrillHooks?, -- T-108 part 3b: the forced attack of the running drill (nil = a normal rally)
	-- A-102: the last recorded attack's unblocked landing time; the first frame at / past it records the defenders'
	-- roots (`attackland`, recording only; nil = nothing pending).
	attackWatch: { at: number, hitter: number, team: string }?,
	-- T-131 (opts.matchFormat): the match by TEAM (named by its set-1 side; Rules.teamOn / sideOf). sim.score / sim.sets
	-- stay by SIDE (the current set's mapping), so the logs and Checks read them as before.
	match: Rules.Match?,
}

local function bump(sim: Sim, key: string, n: number?)
	sim.stats[key] = (sim.stats[key] or 0) + (n or 1)
end

-- T-084: one MatchLog event (frame + game time added), only while recording.
local function emit(sim: Sim, ev: string, fields: { [string]: any })
	local events = sim.events
	if not events then
		return
	end
	fields.ev = ev
	fields.frame = sim.frame
	fields.t = sim.game
	local line = MatchLog.encode(fields)
	table.insert(events, line)
	local onEvent = sim.onEvent
	if onEvent then
		onEvent(line, #events)
	end
end
MatchSim.emit = emit

local function log(sim: Sim, line: string)
	table.insert(sim.log, string.format("[r%d f%d t%.3f] %s", sim.rallyNo, sim.frame, sim.game, line))
	if #sim.log > LOG_LINES then
		table.remove(sim.log, 1)
	end
end

local function dump(sim: Sim): string
	local lines = {}
	for _, b in sim.bots do
		table.insert(
			lines,
			string.format(
				"  bot %d %s pos %s stamina %.1f zone %d air %s dive %s press %s task %s",
				b.id,
				b.team,
				fmtV(b.pos),
				b.stamina.value,
				b.zone.points,
				tostring(b.air ~= nil),
				tostring(b.dive ~= nil),
				if b.press then b.press.kind else "-",
				if b.task then b.task.kind else "-"
			)
		)
	end
	local ball = sim.ball
	if ball then
		table.insert(
			lines,
			`  ball {ball.kind} v{ball.version} t0 {ball.traj.t0} p0 {fmtV(ball.traj.p0)} v0 {fmtV(
				ball.traj.v0
			)}`
		)
	end
	local r = sim.rally
	table.insert(
		lines,
		`  rally possession {r.possession} touches {r.touches} last {r.lastToucher} block {r.lastWasBlock} score {sim.score.A}-{sim.score.B}`
	)
	return table.concat(lines, "\n")
end

local function violate(sim: Sim, what: string): never
	emit(sim, "invariant_fail", { name = what, dump = dump(sim) })
	error(
		string.format(
			"MatchSim violation: %s\n  seed %d fps %d team %d rally %d frame %d game %.4f real %.4f\nlog:\n%s\nstate:\n%s",
			what,
			sim.opts.seed,
			sim.opts.fps,
			sim.opts.teamSize,
			sim.rallyNo,
			sim.frame,
			sim.game,
			sim.real,
			table.concat(sim.log, "\n"),
			dump(sim)
		),
		0
	)
end

local function check(sim: Sim, msg: string?)
	if msg then
		violate(sim, msg)
	end
end

-- A fresh body for `team`'s lineup slot at its base spot (MatchSim.new; R-117: tests/RoleSwitch's mate / human
-- spawns, as BotService spawnOne). Not added to the sim.
function MatchSim.newBot(sim: Sim, team: string, slot: number, id: number): Bot
	local side = BotBrain.sideSign(team)
	local pos = BotBrain.baseSpot(side, slot, sim.opts.teamSize)
	return {
		id = id,
		team = team,
		side = side,
		slot = slot,
		role = BotTeam.roleFor(slot, sim.opts.teamSize), -- T-083: the 5-1 lineup in 6v6
		pos = pos,
		prevPos = pos,
		vel = Vector3.zero,
		facing = BotBrain.netFacing(side),
		stamina = Stamina.new(0),
		zone = Zone.new(),
		air = nil,
		chargeFrom = nil,
		spikeFrom = nil,
		blockHeld = false,
		blockLatched = false,
		stance = false,
		dive = nil,
		serveHoldFrom = nil,
		press = nil,
		task = nil,
		lastGroundedX = pos.X,
		stillpointReadyAt = 0,
		passive = false,
	}
end

function MatchSim.new(opts: Options): Sim
	if opts.teamParams then
		for team, set in opts.teamParams do
			assert(team == "A" or team == "B", `MatchSim: teamParams team {tostring(team)} is not A / B`)
			local ok, why = BotParams.validate(set)
			assert(ok, `MatchSim: teamParams.{team}: {why}`)
		end
	end
	local intent = BotBrain.newIntent() -- T-097 part 2 slice 2c
	local sim: Sim = {
		opts = opts,
		dt = 1 / opts.fps,
		rng = BotBrain.rng(opts.seed),
		real = 0,
		game = 0,
		frame = 0,
		clock = FreezeClock.new(),
		bots = {},
		byId = {},
		ball = nil,
		version = 0,
		plan = BotDriver.newPlanState(intent),
		intent = intent,
		rally = Rules.newRally("A"),
		recount = { team = nil, count = 0, last = nil, lastBlock = false, serving = "A", serveLive = false },
		score = Rules.newScore(),
		sets = Rules.newScore(),
		servingTeam = if BotBrain.chance(BotBrain.rng(opts.seed + 7), 0.5) then "A" else "B",
		serverIdx = { A = 1, B = 1 },
		rallyStart = 0,
		rallyNo = 0,
		ended = nil,
		over = false,
		freeze = nil,
		pick = nil,
		lostSpike = {},
		touchesThisRally = 0,
		lastTouch = nil,
		receivedServe = false,
		log = {},
		stats = {},
		jumpSetTally = JumpSetTally.new(),
		cellCache = {},
		lastSide = 0,
		events = if opts.record then {} else nil,
		streams = if opts.crn then {} else nil,
	}
	if opts.matchFormat then
		sim.match = Rules.newMatch(sim.servingTeam :: any) -- set 1: the sides are the teams
	end
	for _, team in { "A", "B" } do
		for slot = 1, opts.teamSize do
			local b = MatchSim.newBot(sim, team, slot, (if team == "A" then 0 else 100) + slot)
			table.insert(sim.bots, b)
			sim.byId[b.id] = b
		end
	end
	return sim
end

-- T-108 part 2: common random numbers ---------------------------------------------------------------------------------
-- One stream per purpose and team, so a change that adds or removes draws on one (a param that changes how often a
-- team's planner draws, say) leaves every other stream's draws where they were:
--   serve       the serve spot, serveTask's aim, the floater press, the jump-serve plan (the serving team)
--   touch       a receive's execution error (the receiver's team)
--   aim         attack aims: the commit-time aim and the contact-time aim (the hitter's team)
--   stillpoint  the Stillpoint choice, the freeze's pick time and the pick's cell (the hitter's team)
--   plan        the team planner's world (BotBrain.assign through BotDriver.replan)
--   check       the defence's take-off commit and the block re-aim world (BotDriver.commitCheck / blockReaim)
MatchSim.STREAMS = { "serve", "touch", "aim", "stillpoint", "plan", "check" }

local STREAM_M = 2147483647

-- One mixing step of the stream seed (every product < 2^31 * 69621 < 2^53: exact in a double).
local function mixSeed(h: number, v: number): number
	h = (h * 48271 + math.floor(math.abs(v)) % STREAM_M) % STREAM_M
	return (h * 69621 + 1) % STREAM_M
end

-- The seed of stream `index` (1-based: MatchSim.STREAMS order, team A then B per purpose) for rally / drill `key` of a
-- run seeded `seed`. Pure: the same three numbers always give the same stream.
function MatchSim.streamSeed(seed: number, key: number, index: number): number
	return mixSeed(mixSeed(mixSeed(mixSeed(20261128, seed), key), index), #MatchSim.STREAMS)
end

-- Restarts every CRN stream for rally / drill `key` (MatchSim.rally calls it with the rally number). No-op with CRN off.
function MatchSim.reseed(sim: Sim, key: number)
	local streams = sim.streams
	if not streams then
		return
	end
	local index = 0
	for _, purpose in MatchSim.STREAMS do
		for _, team in { "A", "B" } do
			index += 1
			streams[purpose .. team] = BotBrain.rng(MatchSim.streamSeed(sim.opts.seed, key, index))
		end
	end
end

-- The rng a draw for `purpose` by `team` uses: its CRN stream, or the shared sim.rng with CRN off.
local function rngOf(sim: Sim, purpose: string, team: string): BotBrain.Rng
	local streams = sim.streams
	if not streams then
		return sim.rng
	end
	if next(streams) == nil then
		-- A draw before the first rally (a test frame stepped by hand): the streams of key 0.
		MatchSim.reseed(sim, 0)
	end
	local r = streams[purpose .. team]
	assert(r, `MatchSim: no CRN stream {purpose}{team}`)
	return r
end
MatchSim.rngOf = rngOf

local function level(sim: Sim): number
	return sim.opts.difficulty or Tune.get("Bot.Difficulty")
end

-- T-108 part 3a: run fn(...) with `team`'s bot params layered (Tune.withOverrides); as is without them.
local function inTeam<A..., R...>(sim: Sim, team: string, fn: (A...) -> R..., ...: A...): R...
	local all = sim.opts.teamParams
	local p = if all then all[team] else nil
	if p then
		return Tune.withOverrides(p, fn, ...)
	end
	return fn(...)
end
MatchSim.inTeam = inTeam

-- BotDriver's per-team scope (nil without team params, so the drivers run exactly as before).
local function scopeOf(sim: Sim): BotDriver.Scope?
	if not sim.opts.teamParams then
		return nil
	end
	return function(team: string, fn: () -> ())
		inTeam(sim, team, fn)
	end
end

-- A-054: how long before the planned contact a hitter commits its aim (0 = no commit).
local function lead(sim: Sim): number
	return BotBrain.aimCommitLead(level(sim), sim.opts.aimCommit)
end

local function oneVsOne(sim: Sim): boolean
	return sim.opts.teamSize == 1
end

-- Root of a bot at game time t inside the current frame (the server's rewound sample: between the frame's samples).
local function rootAt(sim: Sim, b: Bot, t: number, gPrev: number): Vector3
	local span = sim.game - gPrev
	if span <= 1e-12 then
		return b.pos
	end
	local a = math.clamp((t - gPrev) / span, 0, 1)
	return b.prevPos:Lerp(b.pos, a)
end

-- A bot root at game time t in this frame: on its jump arc when airborne (exact), else between the frame samples.
local function exactRoot(sim: Sim, b: Bot, t: number, gPrev: number): Vector3
	local air = b.air
	if air then
		local tau = math.clamp(t - air.t0, 0, air.landAt)
		-- T-209: the driver's arc (BotDriver.airRoot: the net wall stops it, T-128), not the raw carry: a running block
		-- jump pinned at the wall read up to ~0.9 stud across the net plane here, so the pick check swept a block box
		-- the body never had (seeds 8504 / 8524 at Bot.CommitMatch 2).
		local root = BotDriver.airRoot(air, tau)
		return Vector3.new(root.X, STAND + BotBrain.rise(air.vy0, tau, air.run), root.Z)
	end
	return rootAt(sim, b, t, gPrev)
end

-- R-046: the server's swept segment at t with the body's motion taken out (TouchService's bodySweep): the roots at the
-- sweep's ends and at t from the frame samples (rootAt, clamped to this frame).
local function rootsOverSweep(
	sim: Sim,
	b: Bot,
	traj: Trajectory,
	t: number,
	gPrev: number
): (Vector3, Vector3, Vector3)
	local tFrom, tTo = TouchMath.serverSweepTimes(traj, t)
	return rootAt(sim, b, tFrom, gPrev), rootAt(sim, b, tTo, gPrev), rootAt(sim, b, t, gPrev)
end

local function bodySweep(sim: Sim, b: Bot, traj: Trajectory, t: number, gPrev: number): (Vector3, Vector3)
	return TouchMath.serverBodySweep(traj, t, rootsOverSweep(sim, b, traj, t, gPrev))
end

local function airborneRoot(pos: Vector3): boolean
	return StillpointMath.rootAirborne(pos.Y, STAND, Config.Net.AirborneHeightMargin)
end

local function zoneMult(b: Bot, t: number): Zone.Multipliers
	return Zone.multipliers(b.zone, t)
end

local function setBall(
	sim: Sim,
	traj: Trajectory,
	kind: string,
	toucher: number?,
	issuedAt: number,
	serve: boolean
)
	sim.version += 1
	sim.ball = {
		traj = traj,
		plan = BallSim.plan(traj),
		kind = kind,
		toucher = toucher,
		issuedAt = issuedAt,
		version = sim.version,
		serve = serve,
	}
end

-- Rally end -----------------------------------------------------------------------------------------------------

local function mapSafety(sim: Sim): number
	return sim.opts.mapBlockSafety or Tune.get("Techniques.Stillpoint.MapBlockSafety")
end

local function finishPick(sim: Sim, landPos: Vector3?, endedBy: string)
	local p = sim.pick
	if not p or p.done then
		return
	end
	p.done = true
	sim.pick = nil
	for _, b in sim.bots do
		b.passive = false
	end
	check(sim, Checks.pick(p, landPos, endedBy, mapSafety(sim)))
	bump(sim, if p.blue then "pickBlue" else "pickRed")
	if p.blue and not p.touched then
		bump(sim, "pickGrazeBlue") -- R-050's deliberate false blue (missed the block box by <= MapBlockSafety)
	end
	if p.touched then
		bump(sim, "pickTouched")
	end
	if p.touched == "dive" then
		bump(sim, "pickTouchedDive") -- T-092 slice 2: a pre-dive's box played the pick
	end
end

local function endRally(sim: Sim, winner: string, reason: string, detail: string)
	if sim.ended then
		return
	end
	local before = { A = sim.score.A, B = sim.score.B }
	local setWinner: string? = nil
	local mp: Rules.MatchPoint? = nil
	local m = sim.match
	if m then
		-- T-131: the point goes to the team on the winning side; sim.score / sim.sets mirror it by side.
		mp = Rules.matchPoint(m, Rules.teamOn(m, winner :: any))
		local pt = mp :: Rules.MatchPoint
		if pt.setWinner then
			setWinner = winner
			sim.sets[winner] += 1
			bump(sim, "sets")
		end
		sim.score.A = m.score[Rules.teamOn(m, "A")]
		sim.score.B = m.score[Rules.teamOn(m, "B")]
	else
		setWinner = Rules.addPoint(sim.score, winner :: any)
		if setWinner then
			sim.sets[setWinner] += 1
			sim.score.A, sim.score.B = 0, 0
			bump(sim, "sets")
		end
	end
	sim.ended = winner
	check(sim, Checks.score(before, sim.score, winner))
	log(sim, `rally over: {reason} ({detail}) -> point {winner}`)
	emit(sim, "point", {
		team = winner,
		reason = reason,
		serving = sim.servingTeam,
		score = { A = sim.score.A, B = sim.score.B }, -- after the point (0-0 again when it won a set)
		set = setWinner, -- the team that won the set with this point, if any
		sets = { A = sim.sets.A, B = sim.sets.B },
		-- T-131 (match format only): the set it was played in, the scorer's team, the match winner (teams)
		match = if mp
			then {
				set = mp.set,
				team = mp.team,
				winner = mp.matchWinner,
				teamSets = { A = (m :: Rules.Match).sets.A, B = (m :: Rules.Match).sets.B },
			}
			else nil,
	})
	bump(sim, "reason_" .. reason)
	-- T-083: which touch the rally ended on (e.g. reasonBy_Antenna_Spike)
	local lt = sim.lastTouch
	bump(sim, `reasonBy_{reason}_{if lt then (if lt.serve then "Serve" else lt.kind) else "none"}`)
	bump(sim, "rallies")
	bump(sim, "rallyTime", sim.game - sim.rallyStart)
	bump(sim, "rallyTouches", sim.touchesThisRally)
	if winner ~= sim.servingTeam then
		bump(sim, "sideOuts")
	end
	local last = sim.lastTouch
	if last and last.serve then
		if reason == "In" and winner == last.team then
			bump(sim, "aces")
		elseif winner ~= last.team then
			bump(sim, "serveFaults")
		end
	elseif not last then
		bump(sim, "serveFaults") -- toss never hit / foot fault / serve clock
	end
	if last and last.kind == "Spike" and not last.serve and reason == "In" and winner == last.team then
		bump(sim, "kills")
	end
	if last and last.pickBlue ~= nil and winner == last.team then
		bump(sim, if last.pickBlue then "pickBluePoints" else "pickRedPoints")
	end
	if winner ~= sim.servingTeam then
		sim.serverIdx[winner] = sim.serverIdx[winner] % sim.opts.teamSize + 1
		emit(sim, "rotation", { team = winner, server = sim.serverIdx[winner] })
	end
	sim.servingTeam = winner
	if sim.pick then
		finishPick(sim, nil, reason)
	end
end

-- T-131: after a set (match format), the teams change court sides: every bot moves to the other side (team and side
-- sign flip; the next rally's reset puts it on its new side's spot), each team keeps its rotation (serverIdx) and its
-- params (teamParams) with it, sim.sets follows the teams, and the set's first server (Rules.firstServer) serves.
-- Then the Rules.SetBreak pause (stamina / Zone timers run on, as in the point pause). MatchSim.rally calls it after
-- the point pause of the set's last point (not inside the frame that ended the rally).
function MatchSim.swapSides(sim: Sim)
	local m = sim.match :: Rules.Match
	for _, b in sim.bots do
		b.team = Rules.other(b.team :: any)
		b.side = BotBrain.sideSign(b.team)
	end
	sim.serverIdx = { A = sim.serverIdx.B, B = sim.serverIdx.A }
	local tp = sim.opts.teamParams
	if tp then
		local opts = table.clone(sim.opts)
		opts.teamParams = { A = tp.B, B = tp.A }
		sim.opts = opts
	end
	sim.sets.A, sim.sets.B = sim.sets.B, sim.sets.A
	sim.servingTeam = Rules.sideOf(m, Rules.firstServer(m))
	emit(sim, "swap", {
		set = m.set,
		serving = sim.servingTeam,
		sets = { A = sim.sets.A, B = sim.sets.B },
		teamSets = { A = m.sets.A, B = m.sets.B },
	})
	log(sim, `set {m.set - 1} over: teams swap sides, {sim.servingTeam} serves set {m.set}`)
	local pause = Tune.get("Rules.SetBreak")
	sim.real += pause
	sim.game = FreezeClock.shift(sim.clock, sim.real)
	for _, b in sim.bots do
		Stamina.tick(b.stamina, pause, sim.game, false)
	end
end

-- T-094 (defined with the digreach / attack diagnostics below).
local startAudit: (Sim, Bot, string) -> ()
local finishAudit: (Sim, Vector3, string) -> ()
local retapeAudit: (Sim, number) -> ()

local function landRally(sim: Sim, pos: Vector3, isIn: boolean, reason: string)
	local side: string = Court.sideOf(pos)
	if isIn then
		finishAudit(sim, pos, side)
	end
	local winner = Rules.pointWinner(sim.rally, side :: any, isIn, reason :: any)
	local expected = Checks.expectedWinner(sim.recount, side, isIn, reason)
	if winner ~= expected then
		violate(sim, `Rules.pointWinner {winner} vs recount {expected} ({reason} side {side})`)
	end
	emit(sim, "land", { pos = pos, result = reason, side = side })
	local pick = sim.pick
	if pick and sim.ball and sim.ball.version == pick.version and reason ~= "Antenna" then
		finishPick(sim, pos, reason)
	end
	endRally(sim, winner, reason, `side {side} at {fmtV(pos)}`)
end

local function faultRally(sim: Sim, team: string, fault: string)
	endRally(sim, Rules.faultWinner(team :: any), fault, `by {team}`)
end

-- Touches (the server) -------------------------------------------------------------------------------------------

local function commit(
	sim: Sim,
	b: Bot,
	traj: Trajectory,
	kind: string,
	ruleKind: string,
	pickBlue: boolean?,
	lean: number? -- A-077 item 2: a Block's held lean side at the contact (-1 / 0 / 1; recorded only)
): string
	local predicted = Checks.predictFault(sim.recount, ruleKind, b.id, b.team, oneVsOne(sim))
	local ok, fault = Rules.applyTouch(sim.rally, b.id, b.team :: any, ruleKind :: any, oneVsOne(sim))
	if (fault or nil) ~= predicted then
		violate(sim, `Rules.applyTouch {ruleKind} by {b.id}: {fault} vs recount {predicted}`)
	end
	if not ok then
		emit(sim, "touch", {
			who = b.id,
			team = b.team,
			kind = kind,
			contact = traj.p0,
			v0 = traj.v0,
			power = traj.v0.Magnitude,
			accepted = false,
			reason = fault,
		})
		log(sim, `fault {fault} by {b.id}`)
		faultRally(sim, b.team, fault :: string)
		return "fault"
	end
	emit(sim, "touch", {
		who = b.id,
		team = b.team,
		kind = kind,
		serve = ruleKind == "Serve",
		contact = traj.p0,
		v0 = traj.v0,
		power = traj.v0.Magnitude,
		accepted = true,
		pickBlue = pickBlue,
		task = if b.task then b.task.kind else nil, -- T-090: the toucher's task (backup / predive saves)
		lean = lean,
	})
	Checks.applyRecount(sim.recount, ruleKind, b.id, b.team)
	check(sim, Checks.touches(sim.rally, sim.recount))
	Zone.addTouch(b.zone, sim.game)
	if sim.pick then
		finishPick(sim, nil, "touch")
	end
	setBall(sim, traj, kind, b.id, sim.game, ruleKind == "Serve")
	startAudit(sim, b, if pickBlue ~= nil then "Stillpoint" else kind)
	sim.touchesThisRally += 1
	sim.lastTouch = { kind = kind, team = b.team, serve = ruleKind == "Serve", pickBlue = pickBlue }
	bump(sim, "touch_" .. kind)
	if ruleKind == "Serve" then
		bump(sim, "serves")
	end
	log(sim, `{kind} by {b.id} ({b.team}) at {fmtV(traj.p0)} v {fmtV(traj.v0)}`)
	return "ok"
end

local function liveReason(sim: Sim, b: Bot, t: number, kind: string): string?
	if FreezeClock.isFrozen(sim.clock, sim.real) then
		return "frozen"
	end
	local ball = sim.ball
	if not ball then
		return "no_ball"
	end
	local why = TouchMath.touchWindowReason(t, ball.traj.t0, ball.plan.landTime, ball.issuedAt)
	if why then
		return why
	end
	return TouchMath.tossTouchReason(ball.kind, ball.toucher, b.id, kind)
end

local function spend(b: Bot, cost: number, t: number): number
	local z = zoneMult(b, t)
	return Stamina.spendForTouch(b.stamina, cost * z.staminaCost, t) * z.power
end

local function serverReceive(sim: Sim, b: Bot, t: number, gPrev: number): string
	local ball = sim.ball :: Ball
	local root = rootCF(rootAt(sim, b, t, gPrev), b.facing)
	if airborneRoot(root.Position) or b.air then
		return "not_grounded"
	end
	if not b.stance then
		return "not_in_stance"
	end
	local mult = zoneMult(b, t).hitbox
	local from, to = bodySweep(sim, b, ball.traj, t, gPrev)
	if not TouchMath.receiveSweepHit(from, to, root, mult, Config.Net.HitTolerance) then
		return "out_of_range"
	end
	local task = b.task :: Task
	local power = spend(b, Config.Stamina.ReceiveCost, t)
	local charge = task.charge or 1
	local errorDeg = (BotBrain.next(rngOf(sim, "touch", b.team)) * 2 - 1)
		* TouchMath.receiveMaxErrorDegrees(charge)
	local traj = TouchMath.buildReceive(
		ball.traj,
		t,
		root.LookVector,
		task.aim or root.LookVector,
		charge,
		errorDeg,
		power
	)
	return commit(sim, b, traj, "Receive", "Receive")
end

local function serverSet(sim: Sim, b: Bot, t: number, gPrev: number): string
	local ball = sim.ball :: Ball
	local root = rootCF(rootAt(sim, b, t, gPrev), b.facing)
	local mult = zoneMult(b, t).hitbox
	local from, to = bodySweep(sim, b, ball.traj, t, gPrev)
	if not TouchMath.setSweepHit(from, to, root, mult, Config.Net.HitTolerance) then
		return "out_of_range"
	end
	local task = b.task :: Task
	local power = spend(b, Config.Stamina.SetCost, t)
	-- T-096 part 3: a set by tempo carries the player's set charge (as BotService's request does); nil = legacy
	local traj = TouchMath.buildSet(
		ball.traj,
		t,
		root.LookVector,
		task.aim or root.LookVector,
		false,
		power,
		task.setCharge
	)
	JumpSetTally.contact(sim.jumpSetTally, b.team, task.jumpSet == true, b.air ~= nil) -- R-165
	if sim.events then
		-- A-085: the setter's teammates at the set contact (recording only): where each is, its task's goal and when.
		local mates = {}
		for _, o in sim.bots do
			if o.team == b.team and o ~= b then
				local ot = o.task
				table.insert(mates, {
					id = o.id,
					pos = o.pos,
					speed = Vector3.new(o.vel.X, 0, o.vel.Z).Magnitude,
					air = o.air ~= nil,
					task = if ot then ot.kind else nil,
					goal = if ot then ot.goal else nil,
					goalAt = if ot then ot.goalAt else nil,
				})
			end
		end
		emit(sim, "setcontact", {
			setter = b.id,
			team = b.team,
			mates = mates,
			-- T-096 part 3: a set by tempo's plan (nil on a legacy set)
			tempo = task.tempo,
			setCharge = task.setCharge,
			setTarget = task.setTarget,
			setFlight = task.setFlight, -- T-096 part 3 step 3 (a "Max" set's flight; the tempo's otherwise)
			jumpSet = task.jumpSet, -- T-137: a jump set (nil = standing)
		})
	end
	return commit(sim, b, traj, "Set", "Set")
end

local function spikeContactReason(sim: Sim, b: Bot, t: number, gPrev: number): string?
	local ball = sim.ball :: Ball
	if sim.lostSpike[b.id] == ball.version then
		return "spike_lost"
	end
	local root = rootCF(rootAt(sim, b, t, gPrev), b.facing)
	if not airborneRoot(root.Position) then
		return "not_airborne"
	end
	local mult = zoneMult(b, t).hitbox
	local from, to = bodySweep(sim, b, ball.traj, t, gPrev)
	if not TouchMath.spikeSweepHit(from, to, root, mult, Config.Net.HitTolerance) then
		return "out_of_range"
	end
	return nil
end

-- T-083: forward declarations (defined with the Stillpoint helpers below).
local mapDefenders: (Sim, Bot, number, number?) -> ({ StillpointMath.Defender }, { any })

-- R-050: the block-box growth the map (and the bot's own path check) uses.
local view: (Sim) -> { BotBrain.BotView }

-- R-054 step 1: can the defence reach this spike? `actual` = BotBrain.defenders from where the opponents stand at
-- contact (the attack aim's own model: reaction + airborne / busy lateness); `ideal` = each grounded opponent from where
-- it stood when the incoming ball peaked, with the run from then to contact as a head start (the best base spot it
-- could have reached; the set and hitter are visible from the peak on) and the plain reaction after contact;
-- `noReact` = ideal without the reaction (a perfect read). Only spikes that land (no net / fault first) are logged.
local function emitDigReach(
	sim: Sim,
	b: Bot,
	traj: Trajectory,
	t: number,
	peak: { version: number, t: number, pos: { [number]: Vector3 } }?
)
	local plan = BallSim.plan(traj)
	if plan.netTime or plan.faultTime then
		return
	end
	local flight = plan.landTime - traj.t0
	local opp = other(b.team)
	local reaction = BotBrain.reaction(level(sim))
	local actual = BotBrain.defenders(view(sim), opp, reaction)
	local ids, ideal, noReact = {}, {}, {}
	for _, v in view(sim) do
		if v.team == opp then
			table.insert(ids, v.id)
		end
	end
	local headStart = if peak then math.max(t - peak.t, 0) else 0
	for i, d in actual do
		local start = if peak then peak.pos[ids[i]] or d.pos else d.pos
		local pre = d.speed * headStart
		table.insert(ideal, { pos = start, speed = d.speed, delay = reaction, pre = pre })
		table.insert(noReact, { pos = start, speed = d.speed, delay = 0, pre = pre })
	end
	local a = BotTeam.digReach(traj, flight, actual)
	local id = BotTeam.digReach(traj, flight, ideal)
	local nr = BotTeam.digReach(traj, flight, noReact)
	emit(sim, "digreach", {
		who = b.id,
		team = b.team,
		flight = flight,
		isIn = Court.isIn(plan.landPos),
		landPos = plan.landPos,
		headStart = headStart,
		best = if a.best then ids[a.best] else nil,
		tti = a.tti,
		bestIdeal = if id.best then ids[id.best] else nil,
		ttiIdeal = id.tti,
		ttiNoReact = nr.tti,
	})
end

-- R-055: the per-attack block diagnostics (AttackProbe), the same event BotService records in Studio.
-- A-088 item 2: `plan` = the hitter's attack task (its planned contactAt / gridOffset) and committed cell, when it
-- had one; recorded as plannedTc / gridOffset / cell + the spike's unblocked floor landing (aim error = landing - cell).
local function emitAttack(sim: Sim, b: Bot, traj: Trajectory, t: number, plan: Task?, cell: Vector3?)
	local blockers: { AttackProbe.Blocker } = {}
	for _, o in sim.bots do
		if o.team ~= b.team then
			local air = o.air
			table.insert(blockers, {
				id = o.id,
				ground = o.pos,
				facing = o.facing,
				air = if air and air.t0 <= t then air else nil,
				held = o.blockHeld,
				mult = zoneMult(o, t).hitbox,
				zoneUntil = Zone.activeUntilAt(o.zone, t) or 0,
			})
		end
	end
	local defMotion = {}
	for _, o in sim.bots do
		if o.team ~= b.team then
			table.insert(defMotion, {
				id = o.id,
				speed = Vector3.new(o.vel.X, 0, o.vel.Z).Magnitude,
				air = o.air ~= nil,
				task = if o.task then o.task.kind else nil,
				role = if o.task then o.task.defence else nil, -- T-090's read-defence role
			})
		end
	end
	local hitterAir = b.air
	local r = AttackProbe.measure(
		traj,
		t,
		if hitterAir then hitterAir.t0 else nil,
		b.side,
		blockers,
		BotBrain.gravityParams()
	)
	local fields: { [string]: any } = {
		hitter = b.id,
		team = b.team,
		contact = traj.p0,
		defenders = AttackProbe.defenders(blockers, t), -- T-099: the defending team's roots at contact
		defMotion = defMotion, -- A-085: each defender's flat speed / airborne at contact (in place vs still moving)
		-- T-104: a running take-off (the arc carries the run-up's speed) and whether it lets go at take-off
		running = hitterAir ~= nil and hitterAir.hvel.Magnitude > 0,
		released = hitterAir ~= nil and hitterAir.hold ~= nil,
		t = t,
		plannedTc = if plan then plan.contactAt else nil,
		gridOffset = if plan then plan.gridOffset else nil,
		cell = cell,
		landing = select(2, Trajectory.landing(traj, BallSim.floorContactY())),
		facingYaw = AttackProbe.facingYaw(b.facing, b.side), -- T-173 part 2: the body's facing at contact (tools/aim_cue)
	}
	for k, v in r :: any do
		fields[k] = v
	end
	emit(sim, "attack", fields)
	sim.attackWatch =
		{ at = (Trajectory.landing(traj, BallSim.floorContactY())), hitter = b.id, team = other(b.team) }
end

-- T-094 missed-ball audit (recording only; never changes the match) ------------------------------------------------

startAudit = function(sim: Sim, b: Bot, kind: string)
	if not sim.events or not sim.ball then
		sim.audit = nil
		return
	end
	local team = other(b.team)
	local defenders = MissTracker.defenders(view(sim), team, BotBrain.reaction(level(sim)))
	local current: { [number]: any } = {}
	for _, o in sim.bots do
		if o.team == team then
			current[o.id] = o.task
		end
	end
	sim.audit = MissTracker.start((sim.ball :: Ball).version, team, b.id, kind, defenders, current, sim.game)
end

local function liveAudit(sim: Sim): Audit?
	local a = sim.audit
	local ball = sim.ball
	if a and ball and ball.version == a.version then
		return a
	end
	return nil
end

-- Copy every task handed to the defending team since the last frame (called after the planners, before the bots act).
local function trackAudit(sim: Sim)
	local a = liveAudit(sim)
	if not a then
		return
	end
	for _, o in sim.bots do
		if o.team == a.team then
			MissTracker.noteTask(a, o.id, o.task, sim.game)
		end
	end
end

-- A Receive / Dive press by a defender ("missed" until a request answers it), or a request's answer.
local function auditPress(sim: Sim, b: Bot, kind: string, t: number, result: string?)
	local a = liveAudit(sim)
	if a and b.team == a.team then
		MissTracker.notePress(a, b.id, kind, t, result)
	end
end

-- R-104: the audited ball (version `old`) grazed the tape: follow the post-tape path from the tape time.
retapeAudit = function(sim: Sim, old: number)
	local a = sim.audit
	local ball = sim.ball
	if not a or not ball or a.version ~= old then
		return
	end
	MissTracker.retape(
		a,
		ball.version,
		MissTracker.defenders(view(sim), a.team, BotBrain.reaction(level(sim)))
	)
	bump(sim, "missAuditTape")
end

finishAudit = function(sim: Sim, pos: Vector3, side: string)
	local a = sim.audit
	sim.audit = nil
	local ball = sim.ball
	if not sim.events or not a or not ball or side ~= a.team then
		return
	end
	-- The defenders could start only once the path reached them (T-089: a spike is visible a latency late).
	local f, skip = MissTracker.finish(
		a,
		ball.version,
		ball.traj,
		ball.plan.landTime,
		pos,
		(ball.visibleAt or ball.traj.t0) - ball.traj.t0,
		sim.dt
	)
	if not f then
		bump(sim, skip :: string)
		return
	end
	local who = if f.bot then sim.byId[f.bot] else nil
	local fields: { [string]: any } = table.clone(f :: any)
	fields.role = if who then who.role else nil
	emit(sim, "miss", fields)
	bump(sim, if f.reachable then "missReachable" else "missUnreachable")
end

-- T-089 -------------------------------------------------------------------------------------------------------------

local function latency(sim: Sim): number
	return sim.opts.latency or BotLimits.get("VirtualLatency")
end

-- A bot as a BlockResolve blocker over this frame [gPrev, sim.game]: on its jump arc (exact) while airborne, also for
-- an arc that ended this frame, else between the frame samples (TouchService reads the same from its history).
local function simBlocker(sim: Sim, o: Bot, gPrev: number): BlockResolve.Blocker
	local landed = o.landed
	local air: Air? = o.air or (if landed and landed.at == sim.game then landed.air else nil)
	local held = if o.air
		then o.blockHeld
		elseif landed and landed.at == sim.game then landed.held
		else o.blockHeld
	local function inAir(t: number): boolean
		return air ~= nil and t >= air.t0 and t - air.t0 < air.landAt
	end
	return {
		id = o.id,
		rootAt = function(t: number): CFrame?
			local pos = if air
					and t >= air.t0
					and t - air.t0 <= air.landAt
				then BotDriver.airRoot(air, t - air.t0)
				else rootAt(sim, o, t, gPrev)
			return rootCF(pos, o.facing)
		end,
		heldAt = function(_t: number): boolean
			return held
		end,
		airborneAt = inAir,
		hitboxMult = function(t: number): number
			return zoneMult(o, t).hitbox
		end,
		-- T-104 part 2: the glide's lean on the arc (0 with no glide: the upright box, bit for bit)
		leanAt = function(t: number): number
			return if air then BotDriver.airLean(air, t - air.t0) else 0
		end,
	}
end

-- Run the server's resolve over [from, to] of the live spike path (the part no blocker can have seen yet). On a hit,
-- the blocker's Block is committed at the entry time (BlockResolve.apply: stamina, Zone, wipe band) and the ball
-- becomes that Block (stepBall flies the spike path up to the entry: spikePath). Returns true if blocked.
local function resolveSpike(sim: Sim, from: number, to: number, gPrev: number): boolean
	local ball = sim.ball
	local r = ball and ball.resolve
	if not ball or not r or not (to > from) then
		return false
	end
	local blockers: { BlockResolve.Blocker } = {}
	local byId: { [number]: Bot } = {}
	for _, o in sim.bots do
		if o.team ~= r.hitter.team then
			byId[o.id] = o
			table.insert(blockers, simBlocker(sim, o, gPrev))
		end
	end
	local spikeTraj = ball.traj
	local applied = BlockResolve.apply(spikeTraj, r.kind, from, to, blockers, Config.Net.HitSweepTime, {
		zone = function(id: number, t: number)
			local z = zoneMult(byId[id], t)
			return { power = z.power, hitbox = z.hitbox }
		end,
		spend = function(id: number, cost: number, t: number): number
			local o = byId[id]
			return Stamina.spendForTouch(o.stamina, cost * zoneMult(o, t).staminaCost, t)
		end,
		addTouch = function(_id: number) end, -- commit adds the Zone touch
	})
	if not applied then
		return false
	end
	local blocker = byId[applied.hit.id]
	bump(sim, "serverResolvedBlocks")
	if applied.wipe then
		bump(sim, "wipes")
	end
	if r.kind == "Spike" then
		bump(sim, "blockedSpikes")
	end
	log(
		sim,
		`server-resolved block by {blocker.id} at +{string.format("%.3f", applied.hit.t - spikeTraj.t0)} s`
	)
	local hitLanded = blocker.landed
	local hitArc = blocker.air or (if hitLanded and hitLanded.at == sim.game then hitLanded.air else nil)
	local hitLean = if hitArc then BotDriver.airLean(hitArc, applied.hit.t - hitArc.t0) else 0
	local result = commit(sim, blocker, applied.traj, "Block", "Block", nil, hitLean)
	local now = sim.ball
	if result == "ok" and now then
		now.spikePath = spikeTraj
	end
	return true
end

local function serverSpike(sim: Sim, b: Bot, t: number, gPrev: number): string
	local ball = sim.ball :: Ball
	local why = spikeContactReason(sim, b, t, gPrev)
	if why then
		return why
	end
	local root = rootCF(rootAt(sim, b, t, gPrev), b.facing)
	local isServe = ball.kind == "JumpToss"
	if
		isServe and TouchMath.jumpServeFootFault(b.lastGroundedX, (if b.side < 0 then "A" else "B") :: any)
	then
		log(sim, `foot fault by {b.id} (last grounded x {b.lastGroundedX})`)
		faultRally(sim, b.team, "FootFault")
		return "foot_fault"
	end
	local power = spend(b, Config.Stamina.SpikeCost, t)
	local charge = TouchMath.spikeCharge(t - (b.spikeFrom or t))
	local contact = Trajectory.positionAt(ball.traj, t)
	local speedPower = power * TouchMath.spikeSpeed(charge) / Tune.get("Spike.MaxSpeed")
	-- T-083: the best open cell against the opponents' positions; skip paths their block boxes would touch.
	-- (R-050: the exact boxes here, not the map's block safety: this is the attack aim, not the Stillpoint map.)
	local prepared: { StillpointMath.DefenderBoxes }? = nil
	local function covered(path: Trajectory, flight: number): boolean
		if not prepared then
			prepared = StillpointMath.prepare((mapDefenders(sim, b, t, gPrev)))
		end
		return StillpointMath.pathCoveredByPrepared(
			path,
			prepared :: { StillpointMath.DefenderBoxes },
			Config.Techniques.Stillpoint.PathSegments,
			flight
		) == "block"
	end
	-- A-054: an attack whose aim was committed before the contact (commitAims) spikes to that cell; it never re-reads
	-- the block here.
	local task = b.task
	local committed = if not isServe and task and task.kind == "attack" then task.aimCommit else nil
	if committed and committed.version ~= ball.version then
		committed = nil
	end
	if not isServe and lead(sim) > 0 then
		bump(sim, if committed then "aimCommitted" else "aimUncommitted")
	end
	-- (A jump serve aims this way in 6v6 only, like the floater's seam serve; smaller teams keep T-081's aim.)
	local aim = if committed
		then BotBrain.committedAim(committed, contact, speedPower, b.side)
		elseif isServe and sim.opts.teamSize ~= 6 then BotBrain.spikeAim(
			rngOf(sim, "serve", b.team),
			contact,
			speedPower,
			b.side,
			root.LookVector
		)
		else BotBrain.attackAim(
			rngOf(sim, if isServe then "serve" else "aim", b.team),
			level(sim),
			contact,
			speedPower,
			b.side,
			root.LookVector,
			BotBrain.defenders(view(sim), other(b.team), BotBrain.reaction(level(sim))),
			if sim.opts.aimIgnoresBlock then nil else covered
		)
	-- T-108 part 3b: a drill's forced attack (this team's first attack after the start; the bot's own aim above still
	-- draws, so every stream stays where it would be).
	local drill = sim.drill
	local forced = if drill
			and not isServe
			and drill.attack
			and drill.attack.team == b.team
			and not drill.attack.used
		then drill.attack
		else nil
	local kind = "Spike"
	local traj: Trajectory
	local target = if forced then forced.targetFor(contact) else nil
	if forced then
		forced.used, forced.forced = true, false
	end
	if forced and target and forced.feint then
		forced.forced = true
		kind = "Feint"
		local tops = {}
		for _, o in sim.bots do
			local air = o.air
			if o.team ~= b.team and air and o.blockHeld then
				local lean = BotDriver.airLean(air, t - air.t0)
				table.insert(tops, TouchMath.blockTopY(rootCF(o.pos, o.facing), zoneMult(o, t).hitbox, lean))
			end
		end
		traj = TouchMath.buildFeint(ball.traj, t, root.LookVector, target - contact, tops)
	else
		if forced and target and forced.inClass then
			-- A-087: the hitter's own best open cell of the drill's class (pure reads: no stream draws here)
			local inClass = forced.inClass
			local list = BotBrain.targets(
				contact,
				speedPower,
				b.side,
				BotBrain.defenders(view(sim), other(b.team), BotBrain.reaction(level(sim)))
			)
			for _, cand in list do
				if
					inClass(contact, cand.traj.v0)
					and (sim.opts.aimIgnoresBlock or not covered(cand.traj, cand.flight))
				then
					forced.forced = true
					aim = cand.traj.v0.Unit
					break
				end
			end
			if not forced.forced then
				forced.classDenied = true
			end
		elseif forced and target then
			local path = TouchMath.buildSpikeTo(contact, target, speedPower, b.side)
			if path then
				forced.forced = true
				aim = path.v0.Unit
			end
		end
		traj = TouchMath.buildSpike(ball.traj, t, aim, charge, power)
	end
	local peak = sim.peak
	local result = commit(sim, b, traj, kind, if isServe then "Serve" else "Spike")
	if result == "ok" and not isServe and sim.events then
		emitDigReach(sim, b, traj, t, if peak and peak.version == ball.version then peak else nil)
		local attackPlan = if task and task.kind == "attack" then task else nil
		emitAttack(sim, b, traj, t, attackPlan, if committed then committed.cell else nil)
	end
	-- T-089: the path reaches the others `latency` later; the server resolves the blocks before that (this frame's
	-- part now, later frames at the start of stepBall).
	local live = sim.ball
	local l = latency(sim)
	if result == "ok" and not isServe and live and l > 0 then
		live.visibleAt = t + l
		live.resolve = { hitter = b, kind = kind, from = t, untilT = BlockResolve.windowEnd(traj, t + l) }
		local to = math.min(sim.game, live.resolve.untilT)
		if not resolveSpike(sim, t, to, gPrev) and sim.ball == live then
			live.resolve.from = to
		end
	end
	return result
end

-- A-141 (recording only, opts.blockAudit; no rng, nothing feeds back): where the ball met the block box. `box` = the
-- contact in the held (leaned) box's own frame (X sideways, Y up, Z along the facing) with the box's half size; `upY` =
-- the contact's height in the upright box (the wipe band's frame, TouchMath.blockInWipeBand: a wipe iff upY >= half
-- height - Spike.WipeBandHeight); `r` = the ball radius the hit test adds; `vIn` = the incoming velocity.
local function emitBlockAudit(
	sim: Sim,
	b: Bot,
	contact: Vector3,
	vIn: Vector3,
	root: CFrame,
	mult: number,
	lean: number,
	wipe: boolean,
	incomingKind: string?,
	t: number,
	arc: BotDriver.Air?
)
	local shape = TouchMath.hitShape("Block", root, mult, lean)
	local upright = TouchMath.hitShape("Block", root, mult)
	local localP = if shape.sphere then contact - shape.centre else shape.cframe:PointToObjectSpace(contact)
	local upY = if upright.sphere
		then contact.Y - upright.centre.Y
		else upright.cframe:PointToObjectSpace(contact).Y
	emit(sim, "blockaudit", {
		who = b.id,
		team = b.team,
		incoming = incomingKind,
		wipe = wipe,
		root = root.Position,
		lean = if lean ~= 0 then lean else nil,
		sphere = if shape.sphere then true else nil,
		box = localP,
		half = if shape.sphere then Vector3.one * shape.radius else shape.size / 2,
		upY = upY,
		upHalfY = if upright.sphere then upright.radius else upright.size.Y / 2,
		r = Config.Ball.Diameter / 2,
		vIn = vIn,
		-- the blocker's jump at the touch: s since take-off, s from take-off to the apex, the launch vy and the root's
		-- apex height (nil = no arc: landed this frame)
		air = if arc
			then {
				tau = t - arc.t0,
				apex = BotBrain.apexTime(arc.vy0, arc.run),
				vy0 = arc.vy0,
				peakY = arc.start.Y + BotBrain.rise(arc.vy0, BotBrain.apexTime(arc.vy0, arc.run), arc.run),
			}
			else nil,
	})
end

local function serverBlock(sim: Sim, b: Bot, t: number, gPrev: number): string
	local ball = sim.ball :: Ball
	if ball.kind == "Block" and ball.toucher == b.id then
		return "already_blocked"
	end
	local root = rootCF(rootAt(sim, b, t, gPrev), b.facing)
	if not airborneRoot(root.Position) then
		return "not_airborne"
	end
	if not TouchMath.blockInNetRange(root.Position) then
		return "too_far_from_net"
	end
	if not b.blockHeld then
		return "not_blocking"
	end
	if not TouchMath.blockIncoming(Trajectory.velocityAt(ball.traj, t), root) then
		return "wrong_direction"
	end
	local mult = zoneMult(b, t).hitbox
	local from, to = bodySweep(sim, b, ball.traj, t, gPrev)
	local arc = b.air or (if b.landed and b.landed.at == sim.game then b.landed.air else nil)
	local lean = if arc then BotDriver.airLean(arc, t - arc.t0) else 0 -- T-104 part 2: the lean held at t
	if not TouchMath.blockSweepHit(from, to, root, mult, Config.Net.HitTolerance, lean) then
		return "out_of_range"
	end
	local power = spend(b, Config.Stamina.BlockCost, t)
	local incomingKind = ball.kind
	local vIn = Trajectory.velocityAt(ball.traj, t)
	local traj, wipe = TouchMath.buildBlock(ball.traj, t, root, mult, power, ball.kind)
	if wipe then
		bump(sim, "wipes")
	end
	if ball.kind == "Spike" then
		bump(sim, "blockedSpikes")
	end
	local result = commit(sim, b, traj, "Block", "Block", nil, lean)
	if result == "ok" and sim.opts.blockAudit then
		emitBlockAudit(sim, b, traj.p0, vIn, root, mult, lean, wipe, incomingKind, t, arc)
	end
	return result
end

local function serverDive(sim: Sim, b: Bot, t: number, gPrev: number): string
	local ball = sim.ball :: Ball
	local dive = b.dive
	if not dive or not DiveMath.inHitWindow(t, dive.at) then
		return "not_diving"
	end
	if dive.used then
		return "dive_used"
	end
	local root = rootCF(rootAt(sim, b, t, gPrev), b.facing)
	local mult = zoneMult(b, t).hitbox
	local from, to = bodySweep(sim, b, ball.traj, t, gPrev)
	if not TouchMath.diveSweepHit(from, to, root, mult, Config.Net.HitTolerance) then
		return "out_of_range"
	end
	dive.used = true
	local traj = TouchMath.buildDive(ball.traj, t, TouchMath.blockerSide(root))
	return commit(sim, b, traj, "Dive", "Dive")
end

local function serverServe(sim: Sim, b: Bot, t: number, gPrev: number): string
	local ball = sim.ball :: Ball
	local root = rootCF(rootAt(sim, b, t, gPrev), b.facing)
	local mult = zoneMult(b, t).hitbox
	if
		not TouchMath.serveTouch(
			ball.traj,
			t,
			root,
			mult,
			Config.Net.HitTolerance,
			rootsOverSweep(sim, b, ball.traj, t, gPrev)
		)
	then
		return "out_of_range"
	end
	if airborneRoot(root.Position) or b.air then
		return "airborne"
	end
	local sideLetter: Court.Side = Court.sideOf(ball.traj.p0)
	if not Court.behindBaseline(root.Position.X, sideLetter) then
		faultRally(sim, b.team, "FootFault")
		return "foot_fault"
	end
	local task = b.task :: Task
	local traj = TouchMath.buildServe(
		ball.traj,
		t,
		root.LookVector,
		task.aim or root.LookVector,
		if sideLetter == "A" then -1 else 1,
		zoneMult(b, t).power
	)
	return commit(sim, b, traj, "Serve", "Serve")
end

local SERVER = {
	Receive = serverReceive,
	Set = serverSet,
	Spike = serverSpike,
	Block = serverBlock,
	Dive = serverDive,
	Serve = serverServe,
}

local function request(sim: Sim, b: Bot, kind: string, t: number, gPrev: number): string
	local why = liveReason(sim, b, t, kind)
	if why then
		return why
	end
	return SERVER[kind](sim, b, t, gPrev)
end

-- Stillpoint ------------------------------------------------------------------------------------------------------

local function cells(sim: Sim, side: number): { Vector3 }
	local c = sim.cellCache[side]
	if not c then
		c = StillpointMath.cellCentres(side, Config.Techniques.Stillpoint.CellSize)
		sim.cellCache[side] = c
	end
	return c
end

-- The hitter's map view of the opponents at the freeze. R-048: built like the server's freeze payload
-- (Types.FreezeDefender per bot, keyed by id) and turned into defenders by StillpointMath.defendersFromPayload, the one
-- helper the client map and a bot's pick both use.
-- `gPrev` (the hitter's aim at a contact inside this frame): every root at the contact time t (exactRoot) instead of the
-- frame's end. T-090 part 7: with the frame-end root and the velocity at t, a rising blocker's box was off by up to a
-- frame of its motion (~0.01-0.05 studs near the apex), which made the sim's blocks knife-edge.
function mapDefenders(
	sim: Sim,
	hitter: Bot,
	t: number,
	gPrev: number?
): ({ StillpointMath.Defender }, { any })
	local payload: { [string]: any } = {}
	local recs = {}
	for _, b in sim.bots do
		if b.team ~= hitter.team then
			-- T-090 / T-092 slice 2: a diving bot (pre-dive) has no receive box and no block box (airborne, no velocity);
			-- while its dive hasn't touched, `dive` gives the map its dive box (as BotService:GetFreezeDefenders).
			local dive = if b.dive and not b.dive.used then b.dive else nil
			local airborne = b.air ~= nil or b.dive ~= nil
			local pos = if gPrev then exactRoot(sim, b, t, gPrev) else b.pos
			local block = TouchMath.blockActive(b.blockHeld, airborne, pos)
			local vel = Vector3.zero
			local air = b.air
			local lean, steer = 0, nil
			if air then
				local vy = BotBrain.vyAfter(air.vy0, t - air.t0, air.run)
				local _, hv = BotDriver.airCarry(air, t - air.t0)
				vel = hv + Vector3.new(0, vy, 0)
				lean, steer = BotDriver.glideView(air, t) -- T-104 part 2
			end
			payload[tostring(b.id)] = {
				pos = pos,
				vel = vel,
				facing = b.facing,
				airborne = airborne,
				block = block,
				zoneUntil = Zone.activeUntilAt(b.zone, t) or 0,
				standY = STAND,
				run = if air then air.run else nil, -- T-241: the jump's own float
				lean = if lean ~= 0 then lean else nil,
				steer = steer,
				dive = if dive then { at = dive.at, dir = dive.dir, start = dive.start } else nil,
			}
			table.insert(recs, {
				bot = b,
				block = block,
				receive = not airborne,
				dive = dive,
				mult = zoneMult(b, t).hitbox,
			})
		end
	end
	local defs = StillpointMath.defendersFromPayload(payload, hitter.side, t, BotBrain.gravityParams())
	if #defs ~= #recs then
		violate(sim, `map sees {#defs} of {#recs} opponents`)
	end
	return defs, recs
end

MatchSim.mapDefenders = mapDefenders -- tests/BotDriver.spec: the T-092 slice 2 diver rows

local function beginFreeze(sim: Sim, b: Bot)
	local ball = sim.ball :: Ball
	local sp = Config.Techniques.Stillpoint
	local ok = FreezeClock.begin(sim.clock, sim.real, sim.real + sp.FreezeTime)
	if not ok then
		return
	end
	local spRng = rngOf(sim, "stillpoint", b.team)
	local noPick = BotBrain.chance(spRng, 0.05)
	sim.freeze = {
		start = sim.real,
		untilT = sim.real + sp.FreezeTime,
		hitter = b,
		gameAt = sim.game,
		contact = Trajectory.positionAt(ball.traj, sim.game),
		version = ball.version,
		pickAt = if noPick then nil else sim.real + BotBrain.range(spRng, 0.1, sp.FreezeTime - 0.1),
	}
	b.stillpointReadyAt = sim.game
		+ TechniqueMath.cooldownFor(sim.opts.practice == true, sp.Cooldown, sp.PracticeCooldown)
	b.press = nil
	bump(sim, "stillpoints")
	emit(sim, "freeze", { bot = b.id, team = b.team, contact = sim.freeze.contact })
	log(sim, `Stillpoint by {b.id} at {fmtV(sim.freeze.contact)}`)
end

-- The bot's pick: a random red cell 70 % of the time, a random blue one 30 % (from the same map the client draws).
local function choosePick(
	sim: Sim,
	hitter: Bot,
	contact: Vector3,
	power: number,
	defs: { StillpointMath.Defender }
): (Vector3?, boolean, string?)
	local prepared = StillpointMath.prepare(defs, mapSafety(sim))
	local spRng = rngOf(sim, "stillpoint", hitter.team)
	local wantRed = BotBrain.chance(spRng, 0.7)
	local list = cells(sim, hitter.side)
	local fallback: Vector3?, fallbackReason: string? = nil, nil
	for _ = 1, 80 do
		local cell = list[math.floor(BotBrain.next(spRng) * #list) + 1]
		local traj, _, flight = TouchMath.buildSpikeTo(contact, cell, power, hitter.side)
		if traj then
			local reason = StillpointMath.pathCoveredByPrepared(
				traj,
				prepared,
				Config.Techniques.Stillpoint.PathSegments,
				flight
			)
			if (reason == nil) == wantRed then
				return cell, reason ~= nil, reason
			end
			if not fallback then
				fallback, fallbackReason = cell, reason
			end
		end
	end
	if fallback then
		return fallback, fallbackReason ~= nil, fallbackReason
	end
	return nil, false, nil
end

local function endFreeze(sim: Sim)
	local f = sim.freeze
	if not f then
		return
	end
	local ball = sim.ball
	local sameBall = ball ~= nil and ball.version == f.version
	local event = "timeout"
	local hitter = f.hitter
	if f.pickAt and sim.real >= f.pickAt and sim.real < f.untilT and sameBall then
		local power = zoneMult(hitter, f.gameAt).power
		local defs, recs = mapDefenders(sim, hitter, f.gameAt)
		local cell, blue, reason = inTeam(sim, hitter.team, choosePick, sim, hitter, f.contact, power, defs)
		local snapped, targetReason = nil, "malformed"
		if cell then
			snapped, targetReason =
				StillpointMath.pickTarget(cell, hitter.side, Config.Techniques.Stillpoint.CellSize)
		end
		local traj = if snapped
			then TouchMath.buildSpikeTo(f.contact, snapped, power, hitter.side, f.gameAt)
			else nil
		local pickWhy = StillpointMath.pickReason({
			frozen = true,
			isHitter = true,
			realNow = sim.real,
			untilT = f.untilT,
			targetReason = targetReason,
			hasPath = traj ~= nil,
		})
		emit(sim, "decision", {
			bot = hitter.id,
			action = "pick",
			params = {
				cell = cell,
				snapped = snapped,
				blue = blue,
				reason = reason,
				accepted = pickWhy == nil,
				why = pickWhy,
			},
		})
		if pickWhy == nil and traj and snapped then
			event = "pick"
			FreezeClock.finish(sim.clock, sim.real)
			sim.freeze = nil
			emit(sim, "unfreeze", { bot = hitter.id, event = "pick" })
			Stamina.spendForTouch(
				hitter.stamina,
				Config.Stamina.SpikeCost * zoneMult(hitter, f.gameAt).staminaCost,
				f.gameAt
			)
			if commit(sim, hitter, traj, "Spike", "Spike", blue) == "ok" then
				sim.pick = {
					hitter = hitter.id,
					cell = snapped,
					blue = blue,
					reason = reason,
					version = sim.version,
					defenders = recs,
					safeBlue = StillpointMath.pathCoveredByPrepared(
						traj,
						StillpointMath.prepare(defs, Tune.get("Techniques.Stillpoint.MapBlockSafety")),
						Config.Techniques.Stillpoint.PathSegments
					) ~= nil,
					touched = nil,
					landed = false,
					done = false,
				}
				for _, b in sim.bots do
					if b.team ~= hitter.team then
						b.passive = true
						b.press = nil
						b.task = nil
						b.vel = Vector3.zero
					end
				end
				for _, r in recs do
					if r.dive then
						bump(sim, "pickLiveDivers") -- T-092 slice 2: a diver with its dive box on the map at the pick
					end
				end
				log(sim, `pick {fmtV(snapped)} {if blue then "blue " .. tostring(reason) else "red"}`)
			end
			return
		end
		bump(sim, "pickRejected_" .. tostring(pickWhy))
		f.pickAt = nil -- no retry: the freeze runs out (timeout)
	end
	if event == "timeout" and sim.real >= f.untilT then
		FreezeClock.finish(sim.clock, f.untilT)
	elseif event == "timeout" then
		return -- still frozen, waiting for the pick
	end
	sim.freeze = nil
	emit(sim, "unfreeze", { bot = hitter.id, event = "timeout" })
	bump(sim, "freezeTimeouts")
	local exit = TechniqueMath.freezeExit(event, sameBall)
	if exit.drop and ball then
		-- The ball drops from the held contact; the hitter's spike on it is lost (T-067).
		local drop = BallSim.dropAt(ball.traj, f.gameAt)
		local kind, toucher, serve = ball.kind, ball.toucher, ball.serve
		setBall(sim, drop, kind, toucher, f.gameAt, serve)
		sim.lostSpike[hitter.id] = sim.version
	end
	log(sim, "freeze timed out")
end

-- Bots ------------------------------------------------------------------------------------------------------------

function view(sim: Sim): { BotBrain.BotView }
	local out = {}
	for _, b in sim.bots do
		-- R-165: the one builder BotService's view() uses too (BotViewOf; tests/BotViewOf.spec)
		table.insert(
			out,
			BotViewOf.view({
				id = b.id,
				team = b.team,
				side = b.side,
				pos = b.pos,
				facing = b.facing,
				air = b.air ~= nil,
				dive = b.dive ~= nil,
				charging = b.chargeFrom ~= nil,
				stamina = b.stamina.value,
				role = b.role,
				slot = b.slot,
				position = BotTeam.courtPosition(b.slot, sim.serverIdx[b.team], sim.opts.teamSize),
				human = b.human, -- R-117: nil for every bot
				zoneUntil = Zone.activeUntilAt(b.zone, sim.game), -- R-148 (as NetZoneUntil)
				-- A-153(b): the visible vertical speed on the jump arc (BotService's view: the same)
				vy = if b.air then BotBrain.vyAfter(b.air.vy0, sim.game - b.air.t0, b.air.run) else nil,
				run = if b.air then b.air.run else nil, -- T-241: the jump's own float
			})
		)
	end
	return out
end
MatchSim.view = view -- R-165: tests/BotViewOf.spec (the live builder's inputs vs this one)

-- A-054 (T-090 part 8): the opponents of `hitter` as it reads them at game time `now` (this frame's end state, what
-- is visible), projected to its planned contact `tc`, in the Stillpoint map's model (defendersFromPayload boxes):
-- an airborne one on its jump arc at tc (block box if it holds block, as the server's blockActive), a grounded one at
-- the net as its full block jump (BotBrain.projectedBlockRoot), anyone else where it stands now (receive box).
local function commitDefenders(sim: Sim, hitter: Bot, now: number, tc: number): { StillpointMath.Defender }
	local payload: { [string]: any } = {}
	for _, b in sim.bots do
		if b.team == hitter.team then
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
				block = TouchMath.blockActive(b.blockHeld, true, pos)
				lean, steer = BotDriver.glideView(air, tc) -- T-104 part 2
			else
				pos = BotDriver.airRoot(air, air.landAt)
			end
		elseif b.dive then
			airborne = true -- (a diver has no receive / block box; the aim reads block boxes only)
		end
		local seen = {
			pos = pos,
			vel = vel,
			facing = b.facing,
			airborne = airborne,
			block = block,
			zoneUntil = Zone.activeUntilAt(b.zone, now) or 0,
			standY = STAND,
			run = if airborne and air then air.run else nil, -- T-241
			lean = if lean ~= 0 then lean else nil,
			steer = steer,
		}
		-- (A bot that lands before tc can't jump again in time: it stays where it lands.)
		payload[tostring(b.id)] = if air or b.dive then seen else BotBrain.projectGrounded(seen, b.side)
	end
	return StillpointMath.defendersFromPayload(payload, hitter.side, tc, BotBrain.gravityParams())
end

-- T-098 step 2: the sim's side of BotDriver.commitAim (A-054: every hitter whose attack is due picks its cell from
-- what it sees; the spike then goes there, serverSpike -> BotBrain.committedAim). Power = the sim's stamina model.
local aimAdapters: { [Bot]: BotDriver.AimAdapter } = setmetatable({} :: any, { __mode = "k" })

local function aimAdapterOf(sim: Sim, b: Bot): BotDriver.AimAdapter
	local cached = aimAdapters[b]
	if cached then
		return cached
	end
	local a: BotDriver.AimAdapter = {
		ball = function(): (Trajectory?, number)
			local ball = sim.ball
			if not ball or sim.pick then
				return nil, 0
			end
			return ball.traj, ball.version
		end,
		lead = function(): number
			return lead(sim)
		end,
		level = function(): number
			return level(sim)
		end,
		frameDt = function(): number
			return sim.dt
		end,
		power = function(tc: number): number
			local z = zoneMult(b, tc)
			return (
				if b.stamina.value >= Config.Stamina.SpikeCost * z.staminaCost
					then 1
					else b.stamina.config.ExhaustedPowerMultiplier
			) * z.power
		end,
		seen = function(now: number, t: number): { StillpointMath.Defender }
			return commitDefenders(sim, b, now, t)
		end,
		opponents = function(lv: number): { BotTeam.Defender }
			return BotBrain.defenders(view(sim), other(b.team), BotBrain.reaction(lv))
		end,
		blockCheck = function(): boolean
			return not sim.opts.aimIgnoresBlock
		end,
		rng = function(): BotBrain.Rng
			return rngOf(sim, "aim", b.team)
		end,
		committed = function(
			commit: BotBrain.AimCommit,
			params: { [string]: any },
			covered: ((Trajectory, number, Vector3) -> boolean)?
		)
			bump(sim, "aimCommits")
			local ctraj = commit.traj
			if sim.events and ctraj then
				-- A-085: the cells attackAim drew from (its AimTop most open, by margin), recording only
				local list = BotBrain.topTargets(
					Trajectory.positionAt(ctraj, params.tc),
					params.speedPower,
					b.side,
					BotBrain.defenders(view(sim), other(b.team), BotBrain.reaction(level(sim))),
					Config.Bot.AimTop
				)
				local top = {}
				for i = 1, math.min(#list, Config.Bot.AimTop) do
					local tg = list[i]
					table.insert(top, {
						cell = tg.cell,
						margin = tg.margin,
						covered = if covered then covered(tg.traj, tg.flight, tg.cell) else nil,
					})
				end
				params.top = top
			end
			emit(sim, "decision", { bot = b.id, action = "aim_commit", params = params })
		end,
	}
	aimAdapters[b] = a
	return a
end

MatchSim.aimAdapter = aimAdapterOf -- tests/BotDriver.spec: the commit parity rows

local function commitAims(sim: Sim)
	for _, b in sim.bots do
		inTeam(sim, b.team, BotDriver.commitAim, b, aimAdapterOf(sim, b), sim.game)
	end
end

-- R-074 metrics: one `plan` event per set / receive plan of a 6v6 team: the backup (if any), its press kind, whether
-- it has an attack option this play, and how many attackers are free to approach (not setting, not backing up).
local function backupPlan(sim: Sim, w: BotBrain.World, team: string, tasks: { [number]: BotBrain.Task })
	if sim.opts.teamSize ~= 6 then
		return
	end
	local what: string? = nil
	local helper: number? = nil
	for id, t in tasks do
		if t.kind == "set" then
			what = "set"
		elseif t.kind == "receive" and what == nil then
			what = "receive"
		elseif t.kind == "backup" then
			helper = id
		end
	end
	if what == nil then
		return
	end
	local free, helperAttacks = 0, false
	for _, v in w.bots do
		if v.team == team and BotTeam.attackOption(v.role, v.position or v.slot) ~= nil then
			local t = tasks[v.id]
			if v.id == helper then
				helperAttacks = true
			elseif not (t and (t.kind == "set" or t.kind == "receive")) then
				free += 1
			end
		end
	end
	emit(sim, "plan", {
		team = team,
		what = what,
		backup = helper,
		press = if helper then tasks[helper].pressKind else nil,
		backupAttacker = helperAttacks,
		freeAttackers = free,
	})
end

-- T-098 step 4: the sim's side of BotDriver.replan. One adapter per sim; the plan state lives in sim.plan.
local planAdapters: { [Sim]: BotDriver.PlanAdapter } = setmetatable({} :: any, { __mode = "k" })

local function planAdapterOf(sim: Sim): BotDriver.PlanAdapter
	local cached = planAdapters[sim]
	if cached then
		return cached
	end
	local function ready(id: number): boolean
		local b = sim.byId[id]
		return Config.Techniques.StillpointEnabled
			and TechniqueMath.cooldownLeft(b.stillpointReadyAt, sim.game) <= 0
	end
	local a: BotDriver.PlanAdapter = {
		ball = function(): (any?, string?, number?)
			local ball = sim.ball
			if not ball or sim.pick then
				return nil, nil, nil
			end
			return ball.version, ball.kind, ball.toucher
		end,
		begin = function(_kind: string?, _toucher: number?) end,
		teams = function(): { string }
			return { "A", "B" }
		end,
		team = function(team: string): { [number]: BotDriver.Body }
			local out: { [number]: BotDriver.Body } = {}
			for _, b in sim.bots do
				if b.team == team then
					out[b.id] = b
				end
			end
			return out
		end,
		world = function(team: string): BotBrain.World
			local ball = sim.ball :: Ball
			return {
				now = sim.game,
				dt = sim.dt,
				traj = ball.traj,
				plan = ball.plan,
				kind = ball.kind,
				toucher = ball.toucher,
				rally = sim.rally :: any,
				bots = view(sim),
				oneVsOne = oneVsOne(sim),
				rng = rngOf(sim, "plan", team),
				difficulty = level(sim),
				attackPhase = sim.opts.gridPhase,
				blockAudit = if sim.events then {} else nil, -- T-090 part 9c
				setAudit = if sim.events then {} else nil, -- A-085
				jumpSetTally = sim.jumpSetTally, -- R-165
			}
		end,
		level = function(_team: string): number
			return level(sim)
		end,
		ready = ready,
		planned = function(team: string, w: BotBrain.World, tasks: { [number]: Task })
			backupPlan(sim, w, team, tasks)
			local sa = w.setAudit
			if sa and sa.team then
				-- A-085: the 6v6 set choice of this plan (recording only).
				emit(sim, "setplan", {
					team = sa.team,
					setter = sa.setter,
					tS = sa.tS,
					passError = sa.passError,
					options = sa.options,
					option = sa.option,
					hitter = sa.hitter,
					tempo = sa.tempo, -- T-096 part 3
					jump = sa.jump, -- T-137: the jump set's charge (nil = standing)
					slide = sa.slide, -- T-096 part 3 step 3: the chosen pin point's slide toward the setter (nil = none)
					predicted = sa.predicted, -- A-178: the predicted touch-3 attacker (nil at Bot.SetPredictsHitter 0)
					-- A-150 step 1 (Bot.Ape 1 only; nil at flag 0): the best set's value, the best ape's (bot, value,
					-- spike quality, blockers it was charged, contact time / point) and the taken ape's bot (nil = set)
					setValue = sa.setValue,
					apeLooked = sa.apeLooked,
					apeBot = sa.apeBot,
					apeValue = sa.apeValue,
					apeQuality = sa.apeQuality,
					apeBlockers = sa.apeBlockers,
					apeTc = sa.apeTc,
					apeContact = sa.apeContact,
					ape = sa.ape,
				})
			end
			local audit = w.blockAudit
			if audit and audit.team then
				-- T-090 part 9c: the block search's audit of this set (recording only).
				emit(sim, "blockplan", {
					team = audit.team,
					went = audit.went,
					kinds = audit.kinds,
					cpeak = audit.cpeak, -- A-155: nil unless a charged peak (Bot.ChargedPeak) went up
					value = audit.value,
					noTry = audit.noTry,
					lanes = audit.lanes,
					-- part 9d: the read's contact / time, the read's block spot and the spot the first blocker took
					readContact = audit.readContact,
					readTc = audit.readTc,
					readKind = audit.readKind, -- R-093: the read's run / stand and its hitter
					readHitter = audit.readHitter,
					readSpot = audit.readSpot,
					spot = audit.spot,
				})
			end
		end,
		stillpoint = function(id: number, task: Task)
			local chance = sim.opts.stillpointChance
			if chance then
				-- T-094: chance 0 (`match_record stillpoint=0`, Studio parity) = never, without an rng draw.
				task.stillpoint = chance > 0
					and ready(id)
					and BotBrain.chance(rngOf(sim, "stillpoint", sim.byId[id].team), chance)
			end
		end,
		kept = function(_id: number)
			bump(sim, "preDivesKept")
		end,
		fate = function(id: number, fate: string, old: Task?, new: Task)
			bump(sim, "preDive_" .. fate)
			emit(sim, "decision", {
				bot = id,
				action = "predive_" .. fate,
				params = { diveAt = (old :: any).diveAt, to = new.kind, newDiveAt = new.diveAt },
			})
		end,
		assigned = function(id: number, task: Task)
			emit(sim, "decision", { bot = id, action = task.kind, params = task })
		end,
		scope = scopeOf(sim),
	}
	planAdapters[sim] = a
	return a
end

MatchSim.planAdapter = planAdapterOf -- tests/BotDriver.spec: the replan rows

local function replan(sim: Sim)
	BotDriver.replan(planAdapterOf(sim), sim.plan, sim.game)
end

-- T-098 step 3: the sim's side of BotDriver.commitCheck (T-090 spec 2: the defence commits once per set, after it
-- saw the take-off). One adapter per sim; the commit state lives in sim.commit.
local checkAdapters: { [Sim]: BotDriver.CheckAdapter } = setmetatable({} :: any, { __mode = "k" })

local function checkAdapterOf(sim: Sim): BotDriver.CheckAdapter
	local cached = checkAdapters[sim]
	if cached then
		return cached
	end
	local intentAudit: { [string]: any }? = nil -- T-097 part 2: the last commit world's audit (recording only)
	local a: BotDriver.CheckAdapter = {
		ball = function(): (any?, string?, number?)
			local ball = sim.ball
			if not ball or sim.opts.teamSize ~= 6 or sim.pick then
				return nil, nil, nil
			end
			return ball.version, ball.kind, ball.toucher
		end,
		possession = function(): string?
			return (sim.rally :: any).possession
		end,
		attackerAirborne = function(attacking: string, toucher: number?): boolean
			for _, b in sim.bots do
				if b.team == attacking and b.air and b.id ~= toucher then
					return true
				end
			end
			return false
		end,
		team = function(team: string): { [number]: BotDriver.Body }
			local out: { [number]: BotDriver.Body } = {}
			for _, b in sim.bots do
				if b.team == team then
					out[b.id] = b
				end
			end
			return out
		end,
		delay = function(_team: string): number
			return BotBrain.commitDelay(level(sim))
		end,
		world = function(team: string): BotBrain.World
			local ball = sim.ball :: Ball
			-- A-124 (a): seamAudit also asks commitDefence for the whole take-off read (BotBrain.auditReadCells)
			intentAudit = if sim.events
				then (if sim.opts.seamAudit then { wantCells = true } else {})
				else nil
			return {
				now = sim.game,
				dt = sim.dt,
				traj = ball.traj,
				plan = ball.plan,
				kind = ball.kind,
				toucher = ball.toucher,
				rally = sim.rally :: any,
				bots = view(sim),
				oneVsOne = oneVsOne(sim),
				rng = rngOf(sim, "check", team),
				difficulty = level(sim),
				intentAudit = intentAudit,
			}
		end,
		read = function(team: string, hitter: BotBrain.BotView, odds: { BotTeam.LaneOdd }?)
			bump(sim, "reads")
			local top = if odds and odds[1] then odds[1] else nil
			local ia = intentAudit
			local mine = ia ~= nil and ia.team == team and ia.hitter == hitter.id
			emit(sim, "read", {
				team = team,
				hitter = hitter.id,
				cell = if top then top.cell else nil,
				p = if top then top.p else nil,
				lanes = if odds then #odds else 0,
				-- T-097 part 2: the defence's coverage / overlap of this read, the block's size and the arm (board or not)
				coverage = if mine and ia then ia.coverage else nil,
				overlap = if mine and ia then ia.overlap else nil,
				blockers = if mine and ia then ia.blockers else nil,
				board = if mine and ia then ia.board else nil,
				-- A-124 (a): only with opts.seamAudit (absent otherwise, so the log is unchanged)
				cells = if mine and ia then ia.cells else nil,
				members = if mine and ia then ia.members else nil,
			})
		end,
		assigned = function(id: number, task: Task)
			bump(sim, if task.kind == "predive" then "preDivePlans" else "commits")
			emit(sim, "decision", { bot = id, action = task.kind, params = task })
		end,
		scope = scopeOf(sim),
	}
	checkAdapters[sim] = a
	return a
end

MatchSim.checkAdapter = checkAdapterOf -- tests/BotDriver.spec: the defence-commit parity rows

local function commitCheck(sim: Sim)
	local st = sim.commit
	if not st then
		st = BotDriver.newCommitState(sim.intent)
		sim.commit = st
	end
	BotDriver.commitCheck(checkAdapterOf(sim), st, sim.game)
end

-- T-090 part 9: the sim's side of BotDriver.blockReaim (the blockers re-read the visible attack until their charge).
local reaimAdapters: { [Sim]: BotDriver.ReaimAdapter } = setmetatable({} :: any, { __mode = "k" })

local function reaimAdapterOf(sim: Sim): BotDriver.ReaimAdapter
	local cached = reaimAdapters[sim]
	if cached then
		return cached
	end
	local check = checkAdapterOf(sim)
	local a: BotDriver.ReaimAdapter = {
		ball = function(): (any?, string?)
			local ball = sim.ball
			if not ball or sim.pick then
				return nil, nil
			end
			return ball.version, ball.kind
		end,
		possession = check.possession,
		team = check.team,
		world = check.world,
		level = function(_team: string): number
			return level(sim)
		end,
		reaimed = function(_id: number, fromZ: number, toZ: number)
			bump(sim, "blockReaims")
			bump(sim, "blockReaimStuds", math.abs(toZ - fromZ))
		end,
		-- T-104 part 2: only with Bot.BlockGlide on (the default stream is unchanged)
		glided = function(id: number, side: number)
			bump(sim, "blockGlides")
			emit(sim, "glide", { who = id, side = side })
		end,
		scope = scopeOf(sim),
	}
	reaimAdapters[sim] = a
	return a
end

MatchSim.reaimAdapter = reaimAdapterOf -- tests/BotDriver.spec: the re-aim rows

local function blockReaim(sim: Sim)
	local st = sim.reaim
	if not st then
		st = BotDriver.newReaimState()
		sim.reaim = st
	end
	BotDriver.blockReaim(reaimAdapterOf(sim), st, sim.game)
end

-- R-069 fix 2: the sim's side of BotDriver.reflex (Bot.Reflex 1: a free bot presses for an uncalled ball through its box).
local reflexAdapters: { [Sim]: BotDriver.ReflexAdapter } = setmetatable({} :: any, { __mode = "k" })

local function reflexAdapterOf(sim: Sim): BotDriver.ReflexAdapter
	local cached = reflexAdapters[sim]
	if cached then
		return cached
	end
	local a: BotDriver.ReflexAdapter = {
		ball = function(): (Trajectory.Trajectory?, string?, number?)
			local ball = sim.ball
			if not ball or sim.pick then
				return nil, nil, nil
			end
			return ball.traj, ball.kind, ball.plan.landTime
		end,
		rally = function(): BotDriver.ReflexRally
			return sim.rally :: any
		end,
		teams = function(): { string }
			return { "A", "B" }
		end,
		team = function(team: string): { [number]: BotDriver.Body }
			local out: { [number]: BotDriver.Body } = {}
			for _, b in sim.bots do
				if b.team == team then
					out[b.id] = b
				end
			end
			return out
		end,
		teamSize = function(_team: string): number
			return sim.opts.teamSize
		end,
		oneVsOne = function(): boolean
			return oneVsOne(sim)
		end,
		level = function(_team: string): number
			return level(sim)
		end,
		mult = function(id: number, g: number): number
			return zoneMult(sim.byId[id], g).hitbox
		end,
		step = function(): number
			return sim.dt
		end,
		claimed = nil,
		reflexed = function(id: number, task: Task, entry: number)
			bump(sim, "reflexes")
			emit(sim, "decision", {
				bot = id,
				action = "reflex",
				params = { entry = entry, pressAt = task.pressAt, at = sim.byId[id].pos },
			})
		end,
		-- A-202 (Bot.Reflex 2): the runtime dive, the R-063 search from where the body stands, decided now
		rescueDive = function(team: string, id: number, g: number): (Task?, Vector3?)
			local ball = sim.ball :: Ball
			local w: BotBrain.World = {
				now = g,
				dt = sim.dt,
				traj = ball.traj,
				plan = ball.plan,
				kind = ball.kind,
				toucher = ball.toucher,
				rally = sim.rally :: any,
				bots = view(sim),
				oneVsOne = oneVsOne(sim),
				rng = rngOf(sim, "plan", team),
				difficulty = level(sim),
			}
			for _, v in w.bots do
				if v.id == id then
					local task, o = BotBrain.backupDive(w, v, ball.traj, g)
					return task, if o then o.ball else nil
				end
			end
			return nil, nil
		end,
		rescued = function(id: number, task: Task, ownerId: number)
			bump(sim, "reflexDives")
			emit(sim, "decision", {
				bot = id,
				action = "reflexDive",
				params = { owner = ownerId, diveAt = task.diveAt, at = sim.byId[id].pos },
			})
		end,
		scope = scopeOf(sim),
	}
	reflexAdapters[sim] = a
	return a
end

MatchSim.reflexAdapter = reflexAdapterOf -- tests/Reflex.spec: the driver rows

local function reflex(sim: Sim)
	BotDriver.reflex(reflexAdapterOf(sim), sim.game)
end

local function toss(sim: Sim, b: Bot, task: Task)
	local root = rootCF(b.pos, b.facing)
	local g, k = BallSim.feelFor("Toss")
	b.serveHoldFrom = nil
	if task.style == "jump" then
		local p0 = TouchMath.serveHoldPoint(root)
		setBall(
			sim,
			Trajectory.new(p0, TouchMath.jumpToss(p0, b.facing), sim.game, nil, g, k),
			"JumpToss",
			b.id,
			sim.game,
			false
		)
		local w: BotBrain.World = {
			now = sim.game,
			dt = sim.dt,
			traj = (sim.ball :: Ball).traj,
			plan = (sim.ball :: Ball).plan,
			kind = "JumpToss",
			toucher = b.id,
			rally = sim.rally :: any,
			bots = view(sim),
			oneVsOne = oneVsOne(sim),
			rng = rngOf(sim, "serve", b.team),
			difficulty = level(sim),
		}
		local me: BotBrain.BotView? = nil
		for _, v in w.bots do
			if v.id == b.id then
				me = v
			end
		end
		local plan = BotBrain.jumpServePlan(w, me :: BotBrain.BotView, (sim.ball :: Ball).traj, b.facing)
		if plan then
			plan.aim = task.aim
			b.task = plan
			emit(sim, "decision", { bot = b.id, action = "jumpserve", params = plan })
		else
			bump(sim, "jumpServeNoPlan")
			b.task = { kind = "base", goal = b.pos, goalAt = sim.game, facing = b.facing }
		end
		bump(sim, "jumpServes")
	else
		local traj = Trajectory.new(
			TouchMath.serveHoldPoint(root),
			TouchMath.floaterTossVelocity(root),
			sim.game,
			nil,
			g,
			k
		)
		setBall(sim, traj, "Toss", b.id, sim.game, false)
		local w = { dt = sim.dt, rng = rngOf(sim, "serve", b.team), difficulty = level(sim) } :: any
		task.pressKind = "Serve"
		task.pressAt = BotBrain.floaterPress(w, traj, root)
		task.tossAt = nil
		bump(sim, "floaters")
	end
	emit(
		sim,
		"decision",
		{ bot = b.id, action = "toss", params = { style = task.style, pressAt = task.pressAt } }
	)
	log(sim, `toss {task.style} by {b.id}`)
end

-- T-098: the sim's side of BotDriver.stepBody (stamina is the sim's own model; the game's lives in PlayerStateService).
local adapters: { [Bot]: BotDriver.Adapter } = setmetatable({} :: any, { __mode = "k" })

local function adapterOf(sim: Sim, b: Bot): BotDriver.Adapter
	local cached = adapters[b]
	if cached then
		return cached
	end
	local a: BotDriver.Adapter = {
		staminaValue = function(): number
			return b.stamina.value
		end,
		stamina = function(dt: number, g: number, sprinting: boolean)
			if sprinting then
				Stamina.drain(
					b.stamina,
					Config.Stamina.SprintCostPerSecond * zoneMult(b, g).staminaCost,
					dt,
					g
				)
			else
				Stamina.tick(b.stamina, dt, g, false)
			end
		end,
		jumpCharge = function(charge: number, g: number): number
			-- T-253 part B slice 3: the server's rule (BotBrain.payJump: 9 + the charge bonus; short -> 0 and the bonus
			-- capped), the charge the bonus paid for flies (was Stamina.spendForJump's 8 + 4c affordable charge)
			return BotBrain.payJump(b.stamina, charge, g, zoneMult(b, g).staminaCost)
		end,
		diveAllowed = function(g: number): boolean
			local active = Zone.isActive(b.zone, g)
			if not DiveMath.canAfford(b.stamina.value, active) then
				return false
			end
			Stamina.spend(b.stamina, DiveMath.cost(active), g)
			return true
		end,
		takeoff = function(_g: number, info: BotDriver.Takeoff)
			bump(sim, "jumps")
			emit(sim, "decision", {
				bot = b.id,
				action = "jump",
				params = {
					charge = info.charge,
					vy0 = info.vy0,
					running = info.running,
					start = (b.air :: Air).start,
				},
			})
		end,
		landed = function(air: Air, held: boolean, g: number)
			b.landed = { air = air, held = held, at = g }
		end,
		grounded = function(_g: number)
			b.lastGroundedX = TouchMath.carryGroundedX(b.lastGroundedX, b.pos.X, false)
		end,
		dove = function(g: number, predive: boolean)
			bump(sim, "dives")
			auditPress(sim, b, "Dive", g, nil)
			if predive then
				bump(sim, "preDives")
			end
			emit(sim, "decision", {
				bot = b.id,
				action = "dive",
				params = { dir = b.facing, start = b.pos, predive = predive },
			})
		end,
		toss = function(task: Task, _g: number)
			toss(sim, b, task)
		end,
		pressAllowed = function(task: Task, kind: string, _g: number): boolean
			if sim.opts.ownersMiss and (task.kind == "set" or task.kind == "receive") then
				emit(sim, "decision", { bot = b.id, action = "skip_press", params = { kind = kind } })
				return false
			end
			return true
		end,
		pressed = function(kind: string, g: number)
			emit(sim, "decision", { bot = b.id, action = "press", params = { kind = kind } })
			auditPress(sim, b, kind, g, nil)
		end,
		pressExpired = function(kind: string)
			bump(sim, "pressExpired_" .. kind)
		end,
		finish = function(_g: number) end,
	}
	adapters[b] = a
	return a
end

MatchSim.bodyAdapter = adapterOf -- tests/BotDriver.spec: the parity trace

local function stepBot(sim: Sim, b: Bot, gPrev: number, g: number)
	b.prevPos = b.pos
	local dtg = g - gPrev
	if dtg <= 0 then
		return
	end
	if Zone.canActivate(b.zone, g) then
		Zone.activate(b.zone, g)
		bump(sim, "zones")
		emit(sim, "decision", { bot = b.id, action = "zone", params = {} })
	end
	local wasCharging = b.chargeFrom ~= nil and not b.passive
	inTeam(sim, b.team, BotDriver.stepBody, b, adapterOf(sim, b), gPrev, g)
	-- R-147 item 2 (d): a charge, once started, ends in a take-off; only a passive body (a Stillpoint pick) lets go
	if wasCharging and b.chargeFrom == nil and b.air == nil and not b.passive then
		bump(sim, "chargeReleasedNoJump")
		emit(sim, "decision", { bot = b.id, action = "charge_released", params = {} })
	end
end

-- Ball ------------------------------------------------------------------------------------------------------------

-- R-053 (owed from R-044): a contested touch = another bot sent a touch on the same ball within
-- 2 x Bot.VirtualLatency (by clientTime) of the accepted one. The sim judges every request at once (no latency), so all
-- contests fall inside one frame's candidate list: the ones after the winner are never judged (on the server they'd
-- arrive later and be `stale`), the ones before it were rejected for their own reason. `at` = clientTime.
local function contest(sim: Sim, cands: { any }, outcome: { string }, wi: number)
	local w = cands[wi]
	local window = 2 * BotLimits.get("VirtualLatency")
	local losers = {}
	for i, c in cands do
		if i ~= wi and c.bot.id ~= w.bot.id and math.abs(c.t - w.t) <= window then
			table.insert(
				losers,
				{ who = c.bot.id, team = c.bot.team, kind = c.kind, at = c.t, reason = outcome[i] or "stale" }
			)
		end
	end
	if #losers > 0 then
		emit(sim, "contest", { who = w.bot.id, team = w.bot.team, kind = w.kind, at = w.t, losers = losers })
	end
end

-- Client-side hit detection of one bot over the ball's move [a, b] (tolerance 0, current root). Returns (kind, time).
-- R-046: the move is taken relative to the body (TouchMath.bodySegment: the roots at a and bt on this frame).
local function detect(
	sim: Sim,
	b: Bot,
	ball: Ball,
	a: number,
	bt: number,
	gPrev: number,
	worldFrom: Vector3,
	worldTo: Vector3
): (string?, number?)
	if not b.press and not b.blockHeld and not b.dive then
		b.blockLatched = false
		return nil, nil
	end
	local root = rootCF(b.pos, b.facing)
	local from, to =
		TouchMath.bodySegment(worldFrom, worldTo, rootAt(sim, b, a, gPrev), rootAt(sim, b, bt, gPrev), b.pos)
	local mult = zoneMult(b, bt).hitbox
	local press = b.press
	local frac: number? = nil
	local kind: string? = nil
	if press then
		kind = press.kind
		if kind == "Receive" then
			frac = TouchMath.receiveSweepFraction(from, to, root, mult, 0)
		elseif kind == "Set" then
			frac = TouchMath.setSweepFraction(from, to, root, mult, 0)
		elseif kind == "Spike" then
			frac = if b.air then TouchMath.spikeSweepFraction(from, to, root, mult, 0) else nil
		elseif kind == "Serve" then
			frac = TouchMath.serveFireFraction(from, to, a, bt, ball.traj, root, mult)
		end
	end
	if frac == nil then
		-- R-053: the client's block rule (BotBrain.blockFire): once per box entry, incoming only, never its own Block.
		local air = b.air
		local lean = if air then BotDriver.airLean(air, bt - air.t0) else 0 -- T-104 part 2
		local hit = if b.blockHeld and TouchMath.blockActive(true, air ~= nil, b.pos)
			then TouchMath.blockSweepFraction(from, to, root, mult, 0, lean)
			else nil
		local incoming = hit ~= nil
			and TouchMath.blockIncoming(
				Trajectory.velocityAt(ball.traj, TouchMath.entryTime(a, bt, hit)),
				root
			)
		local fire, latched = BotBrain.blockFire(
			b.blockLatched,
			hit ~= nil,
			incoming,
			ball.kind == "Block" and ball.toucher == b.id
		)
		b.blockLatched = latched
		if fire then
			frac, kind = hit, "Block"
		end
	end
	-- T-092 slice 2: a bot already lunging (a pre-dive) when a Stillpoint pick flies is passive like the rest (no new
	-- action), but its dive box is live, as a player's: the map draws it (mapDefenders `dive`), so it touches the pick.
	local dive = b.dive
	if frac == nil and dive and not dive.used and DiveMath.inHitWindow(bt, dive.at) then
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

MatchSim.detect = detect -- tests/BotDriver.spec: the R-066 step 3 press-entry row

-- Pick flight: do the defenders' boxes (the map's model, at the bots' real roots) touch the ball's move [a, b]?
-- R-155: the first step is the map's edge tolerance, so a graze inside it is measured as one (Checks.pick).
local NEAR_STEPS = { StillpointMath.EDGE_TOLERANCE, 0.02, 0.05, 0.1, 0.25, 0.5, 1 }

local function pickContacts(sim: Sim, p: Pick, ball: Ball, a: number, bt: number, gPrev: number)
	if p.touched or ball.version ~= p.version then
		return
	end
	-- R-155: a red pick counts as touched only past the map's edge tolerance (a touch inside the band is the map's
	-- chord vs the arc at a box surface; `nearest` then reads the band's width).
	local tol = if p.blue then 0 else -StillpointMath.EDGE_TOLERANCE
	-- Chords of at most 0.25 stud of ball travel (a spike flies ~2.3 studs per 60 fps frame).
	local speed = Trajectory.velocityAt(ball.traj, a).Magnitude
	local pieces = math.clamp(math.ceil(speed * (bt - a) / 0.25), 1, 64)
	for i = 1, pieces do
		local ta, tb = a + (bt - a) * (i - 1) / pieces, a + (bt - a) * i / pieces
		local pa, pb = Trajectory.positionAt(ball.traj, ta), Trajectory.positionAt(ball.traj, tb)
		for _, d in p.defenders do
			local bot = d.bot
			local ra, rb = exactRoot(sim, bot, ta, gPrev), exactRoot(sim, bot, tb, gPrev)
			-- The ball's move relative to the root, tested against the boxes at the root's position at tb.
			local from = pa - ra + rb
			local root = rootCF(rb, bot.facing)
			local air = bot.air
			local lean = if air then BotDriver.airLean(air, tb - air.t0) else 0 -- T-104 part 2
			if d.block and TouchMath.blockSweepFraction(from, pb, root, d.mult, tol, lean) then
				p.touched = "block"
				return
			end
			if d.receive and TouchMath.receiveSweepFraction(from, pb, root, d.mult, tol) then
				p.touched = "receive"
				return
			end
			-- T-092 slice 2: a diver's box (unused at the freeze, inside its hit window at tb; detect's dive rule)
			local dive = if d.dive
					and not d.dive.used
					and DiveMath.inHitWindow(tb, d.dive.at)
				then d.dive
				else nil
			if dive and TouchMath.diveSweepFraction(from, pb, root, d.mult, tol) then
				p.touched = "dive"
				return
			end
			-- How close a miss came (the smallest extra inflation that would touch), for the violation message.
			for _, e in NEAR_STEPS do
				if e >= (p.nearest or math.huge) then
					break
				end
				local hit = (d.block and TouchMath.blockSweepFraction(from, pb, root, d.mult, tol + e, lean))
					or (d.receive and TouchMath.receiveSweepFraction(from, pb, root, d.mult, tol + e))
					or (dive and TouchMath.diveSweepFraction(from, pb, root, d.mult, tol + e))
				if hit then
					p.nearest = e
					break
				end
			end
		end
	end
end

MatchSim.pickContacts = pickContacts -- tests/BotDriver.spec: the T-092 slice 2 diver rows

local function sign(x: number): number
	if x > 1e-6 then
		return 1
	elseif x < -1e-6 then
		return -1
	end
	return 0
end

-- Net-crossing invariant over one piece [a, b] of one trajectory.
local function checkCrossing(sim: Sim, traj: Trajectory, a: number, bt: number, lastSide: number): number
	local pa, pb = Trajectory.positionAt(traj, a), Trajectory.positionAt(traj, bt)
	local sa, sb = sign(pa.X), sign(pb.X)
	if sb == 0 or sb == lastSide or lastSide == 0 then
		return if sb ~= 0 then sb elseif lastSide ~= 0 then lastSide else sa
	end
	-- The side flipped: find where X = 0 on this piece (or the piece started on the plane).
	local cross: Vector3
	if sa == 0 then
		cross = pa
	else
		local lo, hi = a, bt
		for _ = 1, 50 do
			local m = (lo + hi) / 2
			if sign(Trajectory.positionAt(traj, m).X) == sa then
				lo = m
			else
				hi = m
			end
		end
		cross = Trajectory.positionAt(traj, (lo + hi) / 2)
	end
	check(sim, Checks.crossing(cross))
	return sb
end

local function stepBall(sim: Sim, gPrev: number, g: number)
	local a = gPrev
	local touchesOpen = true
	local guard = 0
	-- T-089: the rest of a spike's resolve window that falls in this frame.
	local pending = sim.ball and sim.ball.resolve
	if pending and pending.from < pending.untilT then
		local to = math.min(g, pending.untilT)
		if resolveSpike(sim, math.max(pending.from, gPrev), to, gPrev) then
			touchesOpen = false -- the Block is this frame's touch
		elseif sim.ball and sim.ball.resolve == pending then
			pending.from = to
		end
	end
	while sim.ball and not sim.ended and a < g do
		guard += 1
		if guard > 50 then
			violate(sim, "ball step did not converge")
		end
		local ball = sim.ball :: Ball
		if ball.traj.t0 > a then
			-- T-089: a server-resolved Block starts at its entry; the ball flew the spike path until then.
			local stop = math.min(ball.traj.t0, g)
			local path = ball.spikePath
			if path then
				sim.lastSide = checkCrossing(sim, path, a, stop, sim.lastSide)
			end
			if ball.traj.t0 >= g then
				break
			end
			a = ball.traj.t0
		end
		local plan = ball.plan
		local evT, ev = plan.landTime, "land"
		for _, e in { { plan.netTime, "net" }, { plan.tapeTime, "tape" }, { plan.faultTime, "antenna" } } do
			local et = e[1] :: number?
			if et and et < evT then
				evT, ev = et, e[2] :: string
			end
		end
		local bt = math.min(g, math.max(evT, a))
		-- Touches on [a, bt], earliest first.
		local touched: number? = nil
		-- Pick flight: the map-vs-reality contact check runs on this piece before any touch closes the pick.
		if sim.pick and bt > a then
			pickContacts(sim, sim.pick :: Pick, ball, a, bt, gPrev)
		end
		-- T-089: before visibleAt only the server sees the spike path (resolveSpike); the bots' detection starts then.
		local da = math.max(a, ball.visibleAt or a)
		if touchesOpen and bt > da then
			local cands = {}
			local pFrom, pTo = Trajectory.positionAt(ball.traj, da), Trajectory.positionAt(ball.traj, bt)
			for _, b in sim.bots do
				local kind, te = detect(sim, b, ball, da, bt, gPrev, pFrom, pTo)
				if kind and te and not (kind == "Spike" and b.task and b.task.stillpoint) then
					table.insert(cands, { bot = b, kind = kind, t = te })
				end
			end
			table.sort(cands, function(x, y)
				if x.t ~= y.t then
					return x.t < y.t
				end
				return x.bot.id < y.bot.id
			end)
			local outcome: { string } = {}
			for i, c in cands do
				local auditing = liveAudit(sim)
				local result = inTeam(sim, c.bot.team, request, sim, c.bot, c.kind, c.t, gPrev)
				outcome[i] = result
				if result ~= "ok" and auditing == sim.audit then
					auditPress(sim, c.bot, c.kind, c.t, result)
				end
				if c.kind ~= "Block" and c.kind ~= "Dive" then
					c.bot.press = nil
				end
				if result == "ok" then
					touched = c.t
					contest(sim, cands, outcome, i)
					break
				end
				bump(sim, "reject_" .. c.kind .. "_" .. result)
				emit(sim, "touch", {
					who = c.bot.id,
					team = c.bot.team,
					kind = c.kind,
					contact = Trajectory.positionAt(ball.traj, c.t),
					accepted = false,
					reason = result,
				})
				if sim.ended then
					return
				end
			end
		end
		-- The pick check and the net invariant run on the old path up to the touch / event.
		local stopAt = touched or bt
		sim.lastSide = checkCrossing(sim, ball.traj, a, stopAt, sim.lastSide)
		if touched then
			touchesOpen = false -- later requests this frame are stale (issuedAt = this frame)
			a = touched
			continue
		end
		if bt < g or evT <= g then
			if evT > g then
				break
			end
			a = evT
			if ev == "net" then
				log(sim, `net at {fmtV(plan.netPos :: Vector3)}`)
				emit(sim, "net", { pos = plan.netPos, part = "net" })
				bump(sim, "netHits")
				if sim.pick and sim.pick.version == ball.version then
					finishPick(sim, nil, "net")
				end
				setBall(sim, BallSim.netBounce(ball.traj, evT), ball.kind, ball.toucher, evT, ball.serve)
			elseif ev == "tape" then
				log(sim, `tape at {fmtV(plan.tapePos :: Vector3)}`)
				emit(sim, "net", { pos = plan.tapePos, part = "tape" })
				bump(sim, "tapes")
				if sim.pick and sim.pick.version == ball.version then
					finishPick(sim, nil, "tape")
				end
				setBall(sim, BallSim.tapeDeflect(ball.traj, evT), ball.kind, ball.toucher, evT, ball.serve)
				retapeAudit(sim, ball.version)
			elseif ev == "antenna" then
				local side = if Trajectory.velocityAt(ball.traj, evT).X > 0 then "A" else "B"
				local winner = Rules.pointWinner(sim.rally, side :: any, false, "Antenna")
				local expected = Checks.expectedWinner(sim.recount, side, false, "Antenna")
				if winner ~= expected then
					violate(sim, `antenna: Rules.pointWinner {winner} vs recount {expected}`)
				end
				if sim.pick and sim.pick.version == ball.version then
					finishPick(sim, nil, "antenna")
				end
				emit(
					sim,
					"land",
					{ pos = Trajectory.positionAt(ball.traj, evT), result = "Antenna", side = side }
				)
				endRally(sim, winner, "Antenna", `side {side}`)
				return
			else
				landRally(
					sim,
					plan.landPos,
					Court.isIn(plan.landPos),
					if Court.isIn(plan.landPos) then "In" else "Out"
				)
				return
			end
		else
			a = bt
		end
	end
	local ball = sim.ball
	if ball and not sim.ended then
		local pos = Trajectory.positionAt(ball.traj, g)
		if g < ball.plan.landTime and Court.isOutOfBounds(pos) then
			landRally(sim, pos, false, "Out")
			return
		end
		-- Stillpoint: an armed spike press of a bot whose task wants it, with a legal contact now.
		if touchesOpen then
			for _, b in sim.bots do
				local press, task = b.press, b.task
				if press and press.kind == "Spike" and task and task.stillpoint and b.air then
					local why = liveReason(sim, b, g, "Spike")
					if not why and (ball.toucher == b.id or ball.kind == "JumpToss") then
						why = "own_touch"
					end
					if not why then
						why = spikeContactReason(sim, b, g, gPrev)
					end
					local reason = TechniqueMath.stillpointReason({
						enabled = Config.Techniques.StillpointEnabled,
						slot = 1,
						cooldownLeft = TechniqueMath.cooldownLeft(b.stillpointReadyAt, g),
						frozen = FreezeClock.isFrozen(sim.clock, sim.real),
						contactReason = why,
					})
					if reason == nil then
						inTeam(sim, b.team, beginFreeze, sim, b)
						return
					elseif reason ~= "out_of_range" then
						task.stillpoint = false -- spike normally instead
						bump(sim, "stillpointRejected_" .. reason)
						emit(sim, "decision", {
							bot = b.id,
							action = "stillpoint",
							params = { accepted = false, reason = reason },
						})
					end
				end
			end
		end
	end
end

-- Frames / rallies ------------------------------------------------------------------------------------------------

local function checkFrame(sim: Sim)
	for _, b in sim.bots do
		check(sim, Checks.ranges(b))
		check(sim, Checks.stuck(b, sim.game, sim.dt))
		check(sim, Checks.netPlane(b))
		local empty = b.stamina.value <= 1e-9
		if empty and not b.empty then
			emit(sim, "empty", { bot = b.id })
		end
		b.empty = empty
	end
	if sim.game - sim.rallyStart > MatchSim.MAX_RALLY then
		violate(sim, `rally running {sim.game - sim.rallyStart} s`)
	end
end

MatchSim.SNAP_EVERY = 30 -- frames between MatchLog `snap` events (roots + ball, checked by the replay)

local function frameBody(sim: Sim)
	local gPrev = sim.game
	local scoreBefore = { A = sim.score.A, B = sim.score.B }
	sim.real += sim.dt
	if sim.freeze then
		endFreeze(sim)
	end
	sim.game = FreezeClock.shift(sim.clock, sim.real)
	check(sim, Checks.clock(gPrev, sim.game))
	local f = sim.freeze
	if f then
		local ball = sim.ball :: Ball
		check(
			sim,
			Checks.freeze(f.start, sim.real, sim.dt, f.contact, Trajectory.positionAt(ball.traj, sim.game))
		)
		if ball.version ~= f.version then
			violate(sim, "ball changed during the freeze")
		end
		return
	end
	if not sim.ended then
		replan(sim)
		commitCheck(sim)
		blockReaim(sim)
		reflex(sim) -- R-069 fix 2 (Bot.Reflex 1; nothing at 0)
		trackAudit(sim)
		for _, b in sim.bots do
			stepBot(sim, b, gPrev, sim.game)
		end
		commitAims(sim)
		stepBall(sim, gPrev, sim.game)
		local ball = sim.ball
		if
			sim.events
			and ball
			and ball.kind ~= "Spike"
			and (sim.peak == nil or (sim.peak :: any).version ~= ball.version)
			and sim.game >= Trajectory.apexTime(ball.traj)
		then
			local pos = {}
			for _, b in sim.bots do
				pos[b.id] = b.pos
			end
			sim.peak = { version = ball.version, t = sim.game, pos = pos }
		end
	end
	check(sim, Checks.score(scoreBefore, sim.score, sim.ended))
	checkFrame(sim)
end

function MatchSim.frame(sim: Sim)
	sim.frame += 1
	frameBody(sim)
	local watch = sim.attackWatch
	if watch and sim.events and sim.game >= watch.at then
		-- A-102: the defending team's roots at the attack's unblocked landing time (the first frame at / past it).
		sim.attackWatch = nil
		local roots = {}
		for _, o in sim.bots do
			if o.team == watch.team then
				table.insert(roots, { id = o.id, pos = o.pos })
			end
		end
		emit(sim, "attackland", { hitter = watch.hitter, at = watch.at, defenders = roots })
	end
	if sim.events and sim.frame % MatchSim.SNAP_EVERY == 0 then
		local roots = {}
		for _, b in sim.bots do
			table.insert(roots, b.pos)
		end
		local ball = sim.ball
		emit(sim, "snap", {
			roots = roots,
			ball = if ball then Trajectory.positionAt(ball.traj, sim.game) else nil,
			score = { A = sim.score.A, B = sim.score.B },
		})
	end
	local onFrame = sim.onFrame
	if onFrame then
		onFrame(sim)
	end
end

-- The rally's reset (MatchSim.rally and MatchSim.drill): CRN streams for `key`, the rally / recount state for `serving`,
-- and every bot at its start spot, standing still, facing the net, with a base task. No draws on the shared rng.
local function resetRally(sim: Sim, key: number, serving: string, place: { [number]: Vector3 }?)
	sim.rallyNo += 1
	MatchSim.reseed(sim, key) -- T-108 part 2 (no-op with CRN off)
	sim.ended = nil
	sim.ball = nil
	sim.pick = nil
	sim.freeze = nil
	sim.lostSpike = {}
	sim.audit = nil
	sim.attackWatch = nil
	sim.touchesThisRally = 0
	sim.lastTouch = nil
	sim.lastSide = 0
	sim.log = {}
	sim.rally = Rules.newRally(serving :: any)
	sim.recount =
		{ team = nil, count = 0, last = nil, lastBlock = false, serving = serving, serveLive = false }
	sim.rallyStart = sim.game
	local n = sim.opts.teamSize
	local views = view(sim)
	local start: { [number]: Vector3 } = {}
	for _, team in { "A", "B" } do
		local mine = {}
		for _, v in views do
			if v.team == team then
				table.insert(mine, v)
			end
		end
		for id, p in inTeam(sim, team, BotBrain.startSpots, mine, n, team == serving) do
			start[id] = p
		end
	end
	for _, b in sim.bots do
		local pos = if place and place[b.id] then place[b.id] else start[b.id]
		b.pos, b.prevPos, b.vel = pos, pos, Vector3.zero
		b.facing = BotBrain.netFacing(b.side)
		b.air, b.dive, b.chargeFrom, b.spikeFrom, b.press = nil, nil, nil, nil, nil
		b.blockHeld, b.blockLatched, b.stance, b.passive, b.serveHoldFrom = false, false, false, false, nil
		b.lastGroundedX = pos.X
		b.task = { kind = "base", goal = pos, goalAt = sim.game, facing = b.facing }
	end
end

-- The rally's serve (MatchSim.rally, and MatchSim.drill's served start): `serving`'s server (lineup slot
-- sim.serverIdx[serving]) at a drawn spot behind its baseline with its serve task (the normal serve model). Returns
-- (the server, its spot). Draws on the serving team's "serve" stream only.
local function serveStart(sim: Sim, serving: string): (Bot, Vector3)
	local n = sim.opts.teamSize
	local server: Bot? = nil
	for _, b in sim.bots do
		if b.team == serving and b.slot == sim.serverIdx[serving] then
			server = b
		end
	end
	local s = server :: Bot
	local serveRng = rngOf(sim, "serve", serving)
	local spot = Vector3.new(
		s.side * (Court.halfLength() + Config.Serve.BaselineGap),
		STAND,
		BotBrain.range(serveRng, -20, 20)
	)
	s.pos, s.prevPos, s.lastGroundedX = spot, spot, spot.X
	-- T-083: the seam serve in 6v6 only (with 1..5 receivers it aced > 50 %); smaller teams keep T-081's aim.
	-- T-108 part 3a: the serving team's choice, with its params.
	s.task = inTeam(sim, serving, function(): Task
		local receivers = if n == 6
			then BotBrain.defenders(view(sim), other(serving), BotBrain.reaction(level(sim)))
			else nil
		return BotBrain.serveTask(serveRng, s.side, sim.game, spot, receivers, level(sim))
	end)
	s.serveHoldFrom = sim.game
	return s, spot
end

-- The serve clock of a served rally / drill: no serve within Serve.Clock = the serving team's fault.
local function serveClock(sim: Sim, serving: string, s: Bot)
	if
		not sim.ball
		and not sim.ended
		and s.serveHoldFrom
		and sim.game - s.serveHoldFrom > Config.Serve.Clock
	then
		faultRally(sim, serving, "ServeClock")
	end
end

-- Plays one rally (serve to point). Returns the winner.
function MatchSim.rally(sim: Sim): string
	local onRallyStart = sim.onRallyStart
	if onRallyStart then
		onRallyStart(sim)
	end
	local serving = sim.servingTeam
	local setAtStart = if sim.match then sim.match.set else 0
	resetRally(sim, sim.rallyNo + 1, serving, nil)
	local s, spot = serveStart(sim, serving)
	emit(sim, "rally", { n = sim.rallyNo, serving = serving, server = s.id, spot = spot })
	emit(sim, "decision", { bot = s.id, action = "serve", params = s.task })
	log(sim, `rally {sim.rallyNo}: {serving} serves ({s.id}), score {sim.score.A}-{sim.score.B}`)
	while not sim.ended do
		local onStep = sim.onStep
		if onStep then
			local c0 = os.clock()
			MatchSim.frame(sim)
			onStep(sim, (os.clock() - c0) * 1000)
		else
			MatchSim.frame(sim)
		end
		serveClock(sim, serving, s)
	end
	-- Point-scored pause: stamina / Zone timers run on.
	local pause = Config.Rules.PointScoredDuration
	sim.real += pause
	sim.game = FreezeClock.shift(sim.clock, sim.real)
	for _, b in sim.bots do
		Stamina.tick(b.stamina, pause, sim.game, false)
	end
	local m = sim.match
	if m and m.winner == nil and m.set ~= setAtStart then
		MatchSim.swapSides(sim) -- T-131: a set ended and another follows
	end
	return sim.ended :: string
end

-- T-108 part 3b: plays a drill from its constructed start (tests/Drills.luau): the rally reset for `start.serving`
-- (bots at their start spots, `start.place` on top), the lead touches committed in order at the start time, the forced
-- attack hook, then frames until the point ends or `start.stop` says so. No point-scored pause; the serve clock only
-- for a served start (A-090 item 2: `start.serve`, the normal serve instead of lead touches).
-- Returns the winner (nil = stopped by the end rule before a point).
function MatchSim.drill(sim: Sim, start: DrillStart): string?
	assert(start.serving == "A" or start.serving == "B", "MatchSim.drill: serving must be A / B")
	if start.serve then
		assert(#start.lead == 0, "MatchSim.drill: a served drill has no lead touches")
	else
		assert(#start.lead > 0, "MatchSim.drill: at least one lead touch (the live ball)")
	end
	sim.servingTeam = start.serving
	local rotation = start.rotation
	if rotation then
		for _, team in { "A", "B" } do
			local slot = (rotation :: any)[team]
			assert(
				slot >= 1 and slot <= sim.opts.teamSize and slot % 1 == 0,
				`MatchSim.drill: rotation {team} {slot}`
			)
			sim.serverIdx[team] = slot
		end
	end
	resetRally(sim, start.key, start.serving, start.place)
	sim.drill = { attack = start.attack }
	local server: Bot? = nil
	if start.serve then
		local s, spot = serveStart(sim, start.serving)
		server = s
		emit(
			sim,
			"rally",
			{ n = sim.rallyNo, serving = start.serving, drill = start.key, server = s.id, spot = spot }
		)
	else
		emit(sim, "rally", { n = sim.rallyNo, serving = start.serving, drill = start.key })
	end
	for _, lead in start.lead do
		local b = sim.byId[lead.bot]
		assert(b, `MatchSim.drill: no bot {lead.bot}`)
		local g, k = BallSim.feelFor(lead.feel :: any)
		local traj = Trajectory.new(lead.contact, lead.v0, sim.game, nil, g, k)
		if commit(sim, b, traj, lead.kind, lead.rule) ~= "ok" then
			break -- a lead the Rules refuse ends the drill as that fault (a bad drill; Drills' rows catch it)
		end
	end
	log(sim, `drill {start.key}: {start.serving} served, {#start.lead} lead touches`)
	local stop = start.stop
	while not sim.ended do
		MatchSim.frame(sim)
		if server then
			serveClock(sim, start.serving, server)
		end
		if stop and not sim.ended and stop(sim) then
			break
		end
	end
	sim.drill = nil
	return sim.ended
end

-- Runs `rallies` rallies; returns the stats.
function MatchSim.run(opts: Options, rallies: number): (Stats, Sim)
	local sim = MatchSim.new(opts)
	for _ = 1, rallies do
		MatchSim.rally(sim)
	end
	return sim.stats, sim
end

return MatchSim
