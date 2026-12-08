--!strict
-- T-098 step 1: BotDriver.stepBody, the one bot body shared by MatchSim and BotService.
--   * the parity trace: the same scripted tasks through the MatchSim adapter and a BotService-shaped adapter give
--     identical per-frame traces (pos, vel, facing, arc, dive, press, stance, charge);
--   * the rules the two old copies disagreed on (one row each, see BotDriver's header);
--   * the rest path = the full ground step.
-- T-098 step 2: BotDriver.commitAim (A-054's aim commit), shared the same way:
--   * one commit when due, with the adapter's ball identity and decision params, never twice;
--   * no commit (no hook, no rng draw) when not due / passive / no task / no ball / lead off;
--   * the contact window is the adapter's frame (60 / 144 fps), every view read at `now`;
--   * same result as the old inline commit (attackAim on the same inputs); the rng stream is read per commit;
--   * MatchSim's real AimAdapter: no ball / a pick -> no commits; sim.dt is the frame.
-- T-098 step 3: BotDriver.commitCheck (T-090's defence commit), on a real 6v6 take-off snapshot from MatchSim:
--   * the delay arms on first sight, commits once at the armed instant, a new ball re-arms; delay 0 commits at once;
--   * the tasks = commitDefence on the same world with our own block view; press / stance cleared; hooks once each;
--   * busy (air / dive / charge) and passive bodies keep their task;
--   * no arming without a Set / ball / possession / airborne attacker / a body on our team; no hitter read = retry;
--   * MatchSim's real CheckAdapter: 1v1 / a pick -> no ball; the team map; the sim's level sets the delay.
-- T-098 step 4: BotDriver.replan (the plan on every new ball), on the same snapshot with bodies for both teams:
--   * once per ball key; begin before any world; teams in order; a team with no body doesn't plan;
--   * the tasks = BotBrain.assign on each team's world with prev = every body's task; press / stance cleared;
--   * passive / the toss's server / busy + base keep their task; busy + a real task takes it but keeps press /
--     stance; a human's id is never applied; the Stillpoint hook only on attack tasks taken;
--   * T-099's pre-dive fate: kept (inside the reaction) / replaced, only on a spike and not busy;
--   * MatchSim's real PlanAdapter: no ball / a pick -> nothing; the world at the sim's level / grid phase; the
--     Stillpoint override (0 = never, no rng draw).
-- And the step 1 nit: pinned at the net, `vel` is the speed actually moved.
-- T-098 step 5 (R-066 step 3): actions at the planned instant, inside the frame:
--   * BotDriver.instant: nil before the frame, the planned time inside it, the frame start when already past;
--   * take-off / dive / press / standing-charge start / run-up start happen at their planned instants at 30 / 60 /
--     144 fps and at several frame phases, so the arc, the lunge, the press window and the charge used don't depend
--     on the frame grid (before: the first frame end at / after the instant);
--   * a press that starts inside a frame: the sim's touch entry is clamped to its start.

local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local BotDriver = require("../src/shared/BotDriver")
local DiveMath = require("../src/shared/DiveMath")
local Config = require("../src/shared/Config")
local MatchSim = require("./MatchSim")
local JumpMath = require("../src/shared/JumpMath")
local StillpointMath = require("../src/shared/StillpointMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Body = BotDriver.Body
type Task = BotBrain.Task

local STAND = BotBrain.STANDING_Y
local DT = 1 / 60
local SIDE = 1 -- side B (+X)

local function newBody(pos: Vector3): Body
	return {
		pos = pos,
		prevPos = pos,
		vel = Vector3.zero,
		facing = BotBrain.netFacing(SIDE),
		side = SIDE,
		air = nil,
		lastAir = nil,
		chargeFrom = nil,
		spikeFrom = nil,
		blockHeld = false,
		stance = false,
		dive = nil,
		press = nil,
		task = nil,
		passive = false,
	}
end

-- A recording adapter shaped like BotService's (stamina read from a number, the server spends it).
type Log = { [number]: string }
local function gameAdapter(b: Body, stamina: number, log: Log): BotDriver.Adapter
	return {
		staminaValue = function(): number
			return stamina
		end,
		stamina = function(_dt: number, _g: number, _sprinting: boolean) end,
		jumpCharge = function(charge: number, _g: number): number
			return if stamina > 0 then charge else 0
		end,
		diveAllowed = function(_g: number): boolean
			return stamina >= Config.Stamina.DiveCost
		end,
		takeoff = function(g: number, info: BotDriver.Takeoff)
			table.insert(
				log,
				string.format(
					"%.4f takeoff %.3f %s %s %s",
					g,
					info.charge,
					tostring(info.running),
					tostring(info.block),
					tostring(info.spike)
				)
			)
		end,
		landed = function(_air: BotDriver.Air, held: boolean, g: number)
			table.insert(log, string.format("%.4f landed %s", g, tostring(held)))
		end,
		grounded = function(_g: number) end,
		dove = function(g: number, predive: boolean)
			table.insert(log, string.format("%.4f dove %s", g, tostring(predive)))
		end,
		toss = function(task: Task, g: number)
			task.tossAt = nil
			table.insert(log, string.format("%.4f toss", g))
		end,
		pressAllowed = function(_task: Task, _kind: string, _g: number): boolean
			return true
		end,
		pressed = function(kind: string, g: number)
			table.insert(log, string.format("%.4f press %s", g, kind))
		end,
		pressExpired = function(kind: string)
			table.insert(log, "expired " .. kind)
		end,
		finish = function(_g: number) end,
	}
end

local function fmtV(v: Vector3): string
	return string.format("%.6f,%.6f,%.6f", v.X, v.Y, v.Z)
end

local function frameLine(b: Body): string
	local air = b.air
	local dive = b.dive
	local press = b.press
	return table.concat({
		fmtV(b.pos),
		fmtV(b.vel),
		fmtV(b.facing),
		if air
			then string.format(
				"air %.4f %s %.5f %.5f %s %s",
				air.t0,
				fmtV(air.hvel),
				air.vy0,
				air.landAt,
				tostring(air.block),
				tostring(air.spike)
			)
			else "ground",
		if dive then string.format("dive %.4f %s", dive.at, fmtV(dive.dir)) else "-",
		if press then string.format("press %s %.4f", press.kind, press.untilT) else "-",
		tostring(b.stance),
		if b.chargeFrom then string.format("charge %.4f", b.chargeFrom) else "-",
	}, " | ")
end

-- The scripted inputs: a fresh task list per run (the driver clears jumpAt / diveAt / pressAt as it uses them).
type Script = { start: Vector3, frames: number, tasks: () -> { [number]: Task } } -- frame index -> the task set then
local SCRIPTS: { [string]: Script } = {
	walk_then_rest = {
		start = Vector3.new(20, STAND, 0),
		frames = 150,
		tasks = function()
			return {
				[1] = {
					kind = "base",
					goal = Vector3.new(20, STAND, 8),
					goalAt = 1.5,
					facing = Vector3.new(-1, 0, 0),
				},
			}
		end,
	},
	sprint_receive_stance = {
		start = Vector3.new(30, STAND, -10),
		frames = 120,
		tasks = function()
			return {
				[1] = {
					kind = "receive",
					goal = Vector3.new(24, STAND, 10),
					goalAt = 0.9,
					facing = Vector3.new(-1, 0, 0),
					pressKind = "Receive",
					pressAt = 1.2,
					stanceFrom = 0.6,
				},
			}
		end,
	},
	running_attack = {
		start = Vector3.new(30, STAND, 0),
		frames = 150,
		tasks = function()
			return {
				[1] = {
					kind = "attack",
					goal = Vector3.new(30, STAND, 0),
					goalAt = 0,
					facing = Vector3.new(-1, 0, 0),
					running = true,
					runFrom = 0.3,
					jumpAt = 0.7,
					jumpCharge = 1,
					pressKind = "Spike",
					pressAt = 0.8,
				},
			}
		end,
	},
	standing_block = {
		start = Vector3.new(3, STAND, 4),
		frames = 120,
		tasks = function()
			return {
				[1] = {
					kind = "block",
					goal = Vector3.new(3, STAND, 4),
					goalAt = 0,
					facing = Vector3.new(-1, 0, 0),
					jumpAt = 0.4,
					jumpCharge = 0.5,
				},
			}
		end,
	},
	dive_and_replan = {
		start = Vector3.new(20, STAND, 0),
		frames = 150,
		tasks = function()
			return {
				[1] = {
					kind = "predive",
					goal = Vector3.new(16, STAND, 0),
					goalAt = 0.5,
					facing = Vector3.new(-1, 0, 0),
					diveAt = 0.3,
					diveDir = Vector3.new(0, 0, 1),
				},
				[90] = {
					kind = "base",
					goal = Vector3.new(20, STAND, 0),
					goalAt = 2.5,
					facing = Vector3.new(-1, 0, 0),
				},
			}
		end,
	},
	net_clamp = {
		start = Vector3.new(2, STAND, 0),
		frames = 60,
		tasks = function()
			return {
				[1] = {
					kind = "base",
					goal = Vector3.new(-5, STAND, 0),
					goalAt = 0.2,
					facing = Vector3.new(-1, 0, 0),
				},
			}
		end,
	},
}

-- Runs `script` through `adapterFor(b)` and returns the per-frame trace + the hook log.
local function run(
	script: Script,
	makeBody: (Vector3) -> Body,
	adapterFor: (Body, Log) -> BotDriver.Adapter
): ({ string }, Log)
	local b = makeBody(script.start)
	local log: Log = {}
	local a = adapterFor(b, log)
	local tasks = script.tasks()
	local trace = {}
	for f = 1, script.frames do
		local t = tasks[f]
		if t then
			b.task = t
		end
		BotDriver.stepBody(b, a, (f - 1) * DT, f * DT)
		table.insert(trace, frameLine(b))
	end
	return trace, log
end

local function sameTrace(name: string, x: { string }, y: { string })
	expect.equal(#x, #y, `{name}: frame count`)
	for i = 1, #x do
		expect.equal(y[i], x[i], `{name}: frame {i}`)
	end
end

-- T-098 step 2: an attack due at contactAt, a set falling to a side-B hitter at the net, and a recording AimAdapter.
local function attackTask(contactAt: number): Task
	return {
		kind = "attack",
		goal = Vector3.new(3, STAND, 0),
		goalAt = 0,
		facing = Vector3.new(-1, 0, 0),
		pressKind = "Spike",
		pressAt = contactAt,
		contactAt = contactAt,
		jumpAt = contactAt - 0.45,
	}
end

local SET = Trajectory.new(Vector3.new(6, 18, 2), Vector3.new(-2, -4, 0), 10, nil, 60)
local OPPONENTS = { { pos = Vector3.new(-20, STAND, 0), speed = 16, delay = 0.2 } }

type AimLog = { seen: { { number } }, power: { number }, commits: { { [string]: any } } }
type AimOpts = {
	lead: number?,
	dt: number?,
	ball: boolean?,
	check: boolean?,
	rng: BotBrain.Rng,
	defenders: { StillpointMath.Defender }?,
}

-- A block defender (side A) whose box centre sits on point `p`.
local function blockAt(p: Vector3): StillpointMath.Defender
	local root = CFrame.lookAt(Vector3.new(-1.5, STAND, p.Z), Vector3.new(0, STAND, p.Z))
	local box = TouchMath.blockBox(root, 1)
	return { root = root + (p - box.Position), block = true, receive = false, hitboxMult = 1 }
end

local function aimAdapter(opts: AimOpts, log: AimLog): BotDriver.AimAdapter
	return {
		ball = function(): (Trajectory.Trajectory?, number)
			if opts.ball == false then
				return nil, 0
			end
			return SET, 7
		end,
		lead = function(): number
			return opts.lead or 0.15
		end,
		level = function(): number
			return 1
		end,
		frameDt = function(): number
			return opts.dt or DT
		end,
		power = function(tc: number): number
			table.insert(log.power, tc)
			return 1
		end,
		seen = function(now: number, t: number): { StillpointMath.Defender }
			table.insert(log.seen, { now, t })
			return opts.defenders or {}
		end,
		opponents = function(_level: number)
			return OPPONENTS
		end,
		blockCheck = function(): boolean
			return opts.check ~= false
		end,
		rng = function(): BotBrain.Rng
			return opts.rng
		end,
		committed = function(commit: BotBrain.AimCommit, params: { [string]: any })
			table.insert(log.commits, { commit = commit, params = params })
		end,
	}
end

local function newLog(): AimLog
	return { seen = {}, power = {}, commits = {} }
end

local function hitter(contactAt: number): Body
	local b = newBody(Vector3.new(3, STAND, 2))
	b.task = attackTask(contactAt)
	return b
end

-- T-098 step 3: the first frame of a real 6v6 rally (seed 8500, difficulty 1) where the defence sees an attacker in the
-- air under the set and BotBrain.attackTakeoff reads it. Cached: the world's views are copies, the trajectory immutable.
type Snap = { w: BotBrain.World, team: string, hitter: BotBrain.BotView, toucher: number? }
-- T-227: keyed by the live receive (a ReceivePre227 row and a live row see different rallies)
local function receiveKey(): string
	return `{Tune.get("Receive.ArcHeight")}/{Tune.get("Receive.ArcHeightSteep")}/{Tune.get(
		"Receive.LongDistance"
	)}/{Tune.get("Receive.ShortDistance")}`
end
local snapCache: { [string]: Snap } = {}
local function takeoffSnap(): Snap
	local cachedSnap = snapCache[receiveKey()]
	if cachedSnap then
		return cachedSnap
	end
	local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = 8500, difficulty = 1 })
	local got: Snap? = nil
	sim.onFrame = function(s: any)
		local ball = s.ball
		local attacking = (s.rally :: any).possession
		if got or not ball or ball.kind ~= "Set" or attacking == nil then
			return
		end
		local a = MatchSim.checkAdapter(s)
		if a.attackerAirborne(attacking, ball.toucher) then
			local team = if attacking == "A" then "B" else "A"
			local w = a.world(team)
			local h = BotBrain.attackTakeoff(w, team)
			if h then
				-- T-140: the sim keeps mutating its own rally (possession turns over at the rally end): copy it, as planSnap does
				w.rally = table.clone(w.rally)
				got = { w = w, team = team, hitter = h, toucher = ball.toucher }
			end
		end
	end
	-- R-063 fix 1: the snapshot is seed 8500's first take-off under the receive planner these rows were written on
	-- (Bot.ReceiveIntercept 0, the old exact point); the box-aware receive moves the rally to another moment
	-- and the old dive path (A-187: Bot.DiveSearch 1, the default, digs seed 8500's early rallies on, so its first
	-- take-off comes on another set)
	local was, wasDive = Tune.get("Bot.ReceiveIntercept"), Tune.get("Bot.DiveSearch")
	Tune.set("Bot.ReceiveIntercept", 0)
	Tune.set("Bot.DiveSearch", 0)
	local ok, err = pcall(function()
		for _ = 1, 6 do
			MatchSim.rally(sim)
			if got then
				break
			end
		end
	end)
	Tune.set("Bot.ReceiveIntercept", was)
	Tune.set("Bot.DiveSearch", wasDive)
	if not ok then
		error(err, 0)
	end
	assert(got, "no take-off under a set in 6 rallies")
	snapCache[receiveKey()] = got
	return got
end

-- A copy of the snapshot's world with its own rng stream (commitDefence may draw), so two calls see the same inputs.
-- airborne = false: nobody shows in the air (attackTakeoff reads no hitter).
local function worldCopy(w: BotBrain.World, airborne: boolean?): BotBrain.World
	local c = table.clone(w)
	c.rng = BotBrain.rng(77)
	if airborne == false then
		local bots = {}
		for _, v in w.bots do
			local o = table.clone(v)
			o.airborne = false
			table.insert(bots, o)
		end
		c.bots = bots
	end
	return c
end

type CheckOpts = {
	key: any?,
	kind: string?,
	possession: string?,
	airborne: boolean,
	delay: number,
	empty: boolean?, -- no body on the defending team
	grounded: boolean?, -- the world shows nobody in the air
}
type CheckLog = { worlds: number, reads: { string }, assigned: { [number]: string } }

-- A stub CheckAdapter over the snapshot: fresh bodies for the defending team (on base at their seen spots).
local function checkRig(snap: Snap, opts: CheckOpts): (BotDriver.CheckAdapter, { [number]: Body }, CheckLog)
	local bodies: { [number]: Body } = {}
	if not opts.empty then
		for _, v in snap.w.bots do
			if v.team == snap.team then
				local b = newBody(v.pos)
				b.side = v.side
				b.task = { kind = "base", goal = v.pos, goalAt = 0, facing = v.facing }
				bodies[v.id] = b
			end
		end
	end
	local log: CheckLog = { worlds = 0, reads = {}, assigned = {} }
	local a: BotDriver.CheckAdapter = {
		ball = function(): (any?, string?, number?)
			return opts.key, opts.kind, snap.toucher
		end,
		possession = function(): string?
			return opts.possession
		end,
		attackerAirborne = function(_attacking: string, _toucher: number?): boolean
			return opts.airborne
		end,
		team = function(team: string): { [number]: Body }
			return if team == snap.team then bodies else {}
		end,
		delay = function(_team: string): number
			return opts.delay
		end,
		world = function(_team: string): BotBrain.World
			log.worlds += 1
			return worldCopy(snap.w, if opts.grounded then false else nil)
		end,
		read = function(team: string, hitter: BotBrain.BotView, _odds: { any }?)
			table.insert(log.reads, team .. ":" .. hitter.id)
		end,
		assigned = function(id: number, task: Task)
			log.assigned[id] = task.kind
		end,
	}
	return a, bodies, log
end

local function attackerOf(team: string): string
	return if team == "A" then "B" else "A"
end

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

-- T-098 step 4: a stub PlanAdapter over the snapshot: bodies for both teams on base at their seen spots.
type PlanLog = {
	calls: { string },
	worlds: { [string]: BotBrain.World },
	stillpoint: { number },
	fates: { string },
}
type PlanOpts = { key: any?, kind: string?, toucher: number?, skip: { [number]: boolean }? }

-- A copy of the snapshot's world (own views, own rng stream, no prev) so every plan sees the same inputs.
local function viewsCopy(w: BotBrain.World): BotBrain.World
	local c = table.clone(w)
	c.rng = BotBrain.rng(77)
	local bots = {}
	for _, v in w.bots do
		table.insert(bots, table.clone(v))
	end
	c.bots = bots
	c.prev = nil
	return c
end

local function planRig(
	snap: { w: BotBrain.World },
	opts: PlanOpts
): (BotDriver.PlanAdapter, { [string]: { [number]: Body } }, PlanLog)
	local teams: { [string]: { [number]: Body } } = { A = {}, B = {} }
	for _, v in snap.w.bots do
		if not (opts.skip and opts.skip[v.id]) then
			local b = newBody(v.pos)
			b.side = v.side
			b.task = { kind = "base", goal = v.pos, goalAt = 0, facing = v.facing }
			teams[v.team][v.id] = b
		end
	end
	local log: PlanLog = { calls = {}, worlds = {}, stillpoint = {}, fates = {} }
	local a: BotDriver.PlanAdapter = {
		ball = function(): (any?, string?, number?)
			return opts.key, opts.kind, opts.toucher
		end,
		begin = function(kind: string?, _toucher: number?)
			table.insert(log.calls, "begin " .. tostring(kind))
		end,
		teams = function(): { string }
			return { "B", "A" }
		end,
		team = function(team: string): { [number]: Body }
			return teams[team]
		end,
		world = function(team: string): BotBrain.World
			table.insert(log.calls, "world " .. team)
			local w = viewsCopy(snap.w)
			log.worlds[team] = w
			return w
		end,
		level = function(_team: string): number
			return 1
		end,
		ready = function(_id: number): boolean
			return false
		end,
		planned = function(team: string, _w: BotBrain.World, _tasks: { [number]: Task })
			table.insert(log.calls, "planned " .. team)
		end,
		stillpoint = function(id: number, task: Task)
			table.insert(log.stillpoint, id)
			task.stillpoint = false
		end,
		kept = function(id: number)
			table.insert(log.calls, "kept " .. id)
		end,
		fate = function(id: number, fate: string, old: Task?, new: Task)
			table.insert(log.fates, `{id} {fate} {(old :: Task).kind}->{new.kind}`)
		end,
		assigned = function(id: number, _task: Task)
			table.insert(log.calls, "assigned " .. id)
		end,
	}
	return a, teams, log
end

-- BotBrain.assign on a fresh copy of the snapshot's world (planRig's rng seed) with `prev`.
local function expectedTasks(
	snap: { w: BotBrain.World },
	team: string,
	prev: { [number]: Task }
): { [number]: Task }
	local w = viewsCopy(snap.w)
	w.prev = prev
	return BotBrain.assign(w, team, function(_id: number): boolean
		return false
	end)
end

local function taskLine(t: Task?): string
	if t == nil then
		return "nil"
	end
	local x = t :: any
	return string.format(
		"%s %s %.6f %s %s %s %s",
		t.kind,
		fmtV(t.goal),
		t.goalAt,
		tostring(x.jumpAt),
		tostring(x.diveAt),
		tostring(x.pressAt),
		tostring(x.pressKind)
	)
end

local function basePrev(teams: { [string]: { [number]: Body } }): { [number]: Task }
	local prev: { [number]: Task } = {}
	for _, mine in teams do
		for id, b in mine do
			prev[id] = b.task :: Task
		end
	end
	return prev
end

-- The first frame of a real 6v6 rally (seed 8500) with a live ball of `kind`, and the team that touched it. On a
-- Receive the passing team's setter plans the set; on a Set the hitter plans its attack and the other team a block.
-- The rally state is copied (the sim keeps mutating its own). Cached per kind like takeoffSnap. T-229 part 2: `seed`
-- (default 8500) picks another rally for a live-ball twin; the cache is keyed by seed too.
type PlanSnap = { w: BotBrain.World, team: string }
local planCache: { [string]: PlanSnap } = {}
local function planSnap(kind: string, seed: number?): PlanSnap
	local s0 = seed or 8500
	local cacheKey = `{kind}@{s0}@{receiveKey()}`
	local cached = planCache[cacheKey]
	if cached then
		return cached
	end
	local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = s0, difficulty = 1 })
	local got: PlanSnap? = nil
	sim.onFrame = function(s: any)
		local ball = s.ball
		if got or not ball or ball.kind ~= kind or s.pick then
			return
		end
		local w = MatchSim.planAdapter(s).world("A")
		w.rally = table.clone(w.rally)
		got = { w = w, team = (s.byId[ball.toucher] :: any).team }
	end
	for _ = 1, 6 do
		MatchSim.rally(sim)
		if got then
			break
		end
	end
	assert(got, `no {kind} in 6 rallies (seed {s0})`)
	planCache[cacheKey] = got
	return got
end

local function firstFate(fates: { string }, id: number): string?
	local prefix = id .. " "
	for _, f in fates do
		if string.sub(f, 1, #prefix) == prefix then
			return f
		end
	end
	return nil
end

-- R-230: BotDriver.commitAim's called-attack gate around the set touch. One called Quick (T-236 part B: charge 1, the
-- flattest look) from the setter target to the middle's point at the full hand; the set touch at TS. Before the touch
-- the live ball is the pass (the ball falling through the setter's contact), after it the set (or a set that misses
-- the call by more than Bot.CallKeep). The frames step through the touch at offsets -3 ... +3 (and on to the contact
-- for the no-replan exit) at 30 / 60 / 144 fps and two frame phases.
local TS = 50
type CallScene = {
	pass: Trajectory.Trajectory,
	set: Trajectory.Trajectory,
	miss: Trajectory.Trajectory,
	contactAt: number,
	callBall: Vector3,
	flight: number,
}

local function callScene(): CallScene
	local s = BotTeam.setterTarget(SIDE)
	local contact = Vector3.new(s.X, STAND + 6, s.Z)
	local m = BotTeam.attackPoint(SIDE, "middle", contact.Z)
	local target = Vector3.new(m.X, BotBrain.fullHitY(), m.Z)
	local plan = BotBrain.quickLaunch(contact, target, 1) :: BotBrain.TempoPlan
	local pass = Trajectory.new(contact, Vector3.new(0, -10, 0), TS)
	local set = TouchMath.buildSet(pass, TS, plan.look, plan.look, false, 1, plan.charge)
	-- the setter's miss: the same touch at a lower charge (a short set; the call's point is left behind)
	local miss = TouchMath.buildSet(pass, TS, plan.look, plan.look, false, 1, 0.6)
	local contactAt = TS + plan.flight
	return {
		pass = pass,
		set = set,
		miss = miss,
		contactAt = contactAt,
		callBall = Trajectory.positionAt(set, contactAt),
		flight = plan.flight,
	}
end

type GateRun =
	{ commitAt: number?, commitTraj: Trajectory.Trajectory?, frames: { number }, replanned: number? }

-- Steps frames g = TS + (k + phase) * dt, k = -3 ... while g <= untilT, through commitAim on one body. The live ball
-- is the pass before TS, then `after`. The lead (flight + 6 frames) makes the aim due before the touch, so the gate
-- alone holds it on the pass frames. `replan`: on a set frame where the call no longer holds (BotBrain.callHolds, the
-- real-set replan's own test in BotBrain.assign), the task is first replaced by the plain one (no callBall), as
-- BotDriver.replan does on the new ball before the commit.
local function gateRun(
	scene: CallScene,
	after: Trajectory.Trajectory,
	dt: number,
	phase: number,
	replan: boolean,
	untilT: number
): GateRun
	local b = newBody(Vector3.new(scene.callBall.X, STAND, scene.callBall.Z))
	local task = attackTask(scene.contactAt)
	task.callBall = scene.callBall
	b.task = task
	local g = TS + (phase - 3) * dt
	local a = aimAdapter({ rng = BotBrain.rng(9), lead = scene.flight + 6 * dt }, newLog())
	a.ball = function(): (Trajectory.Trajectory?, number)
		if g < TS then
			return scene.pass, 1
		end
		return after, 2
	end
	local out: GateRun = { frames = {} }
	while g <= untilT do
		table.insert(out.frames, g)
		local cur = b.task :: Task
		if replan and g >= TS and cur.callBall and not BotBrain.callHolds(cur, after, g) then
			b.task = attackTask(scene.contactAt)
			out.replanned = g
		end
		if BotDriver.commitAim(b, a, g) then
			local c = (b.task :: Task).aimCommit :: BotBrain.AimCommit
			out.commitAt, out.commitTraj = g, c.traj
			return out
		end
		g += dt
	end
	return out
end

local GATE_FPS = { 30, 60, 144 }
local GATE_PHASES = { 0, 0.5 }

local function firstSetFrame(frames: { number }): number
	for _, g in frames do
		if g >= TS then
			return g
		end
	end
	error("no set frame")
end

-- the set as called: never committed on the pass, committed on the first set frame (no extra frame of delay)
local function onCallRows(scene: CallScene): number
	local rows = 0
	for _, fps in GATE_FPS do
		local dt = 1 / fps
		for _, phase in GATE_PHASES do
			local label = `{fps} fps phase {phase}`
			local r = gateRun(scene, scene.set, dt, phase, false, TS + 3 * dt)
			expect.truthy(r.commitAt ~= nil, `{label}: committed by +3 frames`)
			local at = r.commitAt :: number
			expect.truthy(at >= TS, `{label}: committed on the pass ({at - TS} s)`)
			expect.near(at, firstSetFrame(r.frames), 1e-12, `{label}: the first set frame`)
			expect.truthy(r.commitTraj == scene.set, `{label}: the commit reads the set`)
			rows += 1
		end
	end
	return rows
end

return function(test)
	-- T-227: scenes built on the pre-T-227 pass (ArcHeight 16, 52.9 / 16.3); the taller fitted pass changes the play
	-- (set options, timing, seeds), not the logic these rows check (tests/ReceivePre227)
	test = require("./ReceivePre227")(test, {
		"commitCheck = commitDefence on the same world with our block view; press / stance cleared",
		"replan: R-147 item 2: a charging body keeps its jump task unless the new task also takes off; the charge carries",
	})
	-- T-253 B slice 5: the part 0 carry measurement (2.4 studs, stopped in 0.17-0.20 s) was taken at a full-sprint
	-- take-off; with the charge slowdown a full charge leaves at 7.17 studs/s, so the measured scene is kept on the old
	-- run-up (tests/RunPreSlow); the slowed take-off's own row is "T-253 B slice 5: a running take-off ..." below.
	test = require("./RunPreSlow")(test, {
		"T-104 running attack released at take-off: the flight follows JumpMath.carry (stops in 0.17-0.20 s, ~2.4 studs)",
	})
	test(
		"parity trace: MatchSim's adapter and a BotService-shaped adapter give identical frames (6 scripts)",
		function()
			local sim = MatchSim.new({ fps = 60, teamSize = 1, seed = 1 })
			local simBot = sim.bots[2] -- side B
			expect.equal(simBot.side, SIDE, "the sim bot is on side B")
			for name, script in SCRIPTS do
				local simTrace = run(script, function(pos: Vector3): Body
					-- the sim's own bot record (full stamina), reset to the script's start
					simBot.pos, simBot.prevPos, simBot.vel = pos, pos, Vector3.zero
					simBot.facing = BotBrain.netFacing(SIDE)
					simBot.air, simBot.lastAir, simBot.dive, simBot.press = nil, nil, nil, nil
					simBot.chargeFrom, simBot.spikeFrom, simBot.blockHeld, simBot.stance =
						nil, nil, false, false
					simBot.passive, simBot.task = false, nil
					simBot.stamina.value = simBot.stamina.config.Max
					return simBot
				end, function(b: Body, _log: Log): BotDriver.Adapter
					return MatchSim.bodyAdapter(sim, b :: any)
				end)
				local gameTrace = run(script, newBody, function(b: Body, log: Log): BotDriver.Adapter
					return gameAdapter(b, 100, log)
				end)
				sameTrace(name, simTrace, gameTrace)
			end
		end
	)

	test("hook order: take-off (charged), press in the air, its expiry, the landing", function()
		local _, log = run(SCRIPTS.running_attack, newBody, function(b: Body, log: Log)
			return gameAdapter(b, 100, log)
		end)
		expect.equal(
			log[1],
			string.format("%.4f takeoff 1.000 true false true", 42 * DT),
			"take-off at the first frame >= jumpAt, charged"
		)
		expect.equal(
			log[2],
			string.format("%.4f press Spike", 48 * DT),
			"press at the first frame >= pressAt"
		)
		expect.equal(log[3], "expired Spike", "the Spike buffer ends before the landing")
		expect.truthy(string.find(log[4], "landed false", 1, true) ~= nil, `then the landing (got {log[4]})`)
		expect.equal(#log, 4, "nothing else")
	end)

	test(
		"take-off: a running jump keeps its speed, a walking jump goes straight up (the planner's hvel rule)",
		function()
			local walk = Tune.get("Movement.WalkSpeed")
			expect.truthy(
				walk < Tune.get("Jump.RunSpeedThreshold"),
				"walk speed is below the running-jump threshold"
			)
			for _, row in
				{ { speed = walk, run = false }, { speed = Tune.get("Movement.SprintSpeed"), run = true } }
			do
				local b = newBody(Vector3.new(20, STAND, 0))
				b.vel = Vector3.new(0, 0, row.speed)
				local log = {}
				BotDriver.takeOff(b, gameAdapter(b, 100, log), 1, 0, false, false, true)
				local air = b.air :: BotDriver.Air
				expect.vecNear(
					air.hvel,
					if row.run then Vector3.new(0, 0, row.speed) else Vector3.zero,
					1e-9,
					`speed {row.speed}`
				)
				expect.equal(
					air.vy0,
					BotBrain.launchVy(0, row.run),
					"launch from the running / standing table"
				)
				expect.equal(b.lastAir, air, "lastAir kept for the attack probe")
				expect.equal(b.spikeFrom, 1, "spike arc: spikeFrom = take-off")
			end
			-- the plan's running flag counts even if the body is slow at that frame
			local b = newBody(Vector3.new(20, STAND, 0))
			BotDriver.takeOff(b, gameAdapter(b, 100, {}), 1, 0, true, false, false)
			expect.equal(
				(b.air :: BotDriver.Air).vy0,
				BotBrain.launchVy(0, true),
				"task.running -> running launch"
			)
		end
	)

	test("landing clears a live Spike press (any other press stays)", function()
		for _, kind in { "Spike", "Receive" } do
			local b = newBody(Vector3.new(20, STAND, 0))
			local a = gameAdapter(b, 100, {})
			BotDriver.takeOff(b, a, 0, 0, false, false, true)
			b.press = { kind = kind, from = 0, untilT = 100 }
			local f = 0
			while b.air do
				f += 1
				BotDriver.stepBody(b, a, (f - 1) * DT, f * DT)
			end
			expect.equal(b.press == nil, kind == "Spike", kind)
			expect.equal(b.pos.Y, STAND, "on the floor")
		end
	end)

	test("vel in the air = the arc's hvel: a walking jump reports 0, not the walk speed", function()
		local b = newBody(Vector3.new(20, STAND, 0))
		local a = gameAdapter(b, 100, {})
		b.vel = Vector3.new(0, 0, Tune.get("Movement.WalkSpeed"))
		BotDriver.takeOff(b, a, 0, 0, false, false, false)
		BotDriver.stepBody(b, a, 0, DT)
		expect.vecNear(b.vel, Vector3.zero, 0, "straight-up arc")
		expect.vecNear(b.pos, Vector3.new(20, b.pos.Y, 0), 1e-12, "no drift")
	end)

	test("vel: the arc's horizontal speed in the air, zero in a dive", function()
		local trace = run(SCRIPTS.running_attack, newBody, function(b: Body, log: Log)
			return gameAdapter(b, 100, log)
		end)
		-- T-253 B slice 5: the script's full-charge running take-off leaves at the slowed speed (BotBrain.runTakeoffSpeed)
		local speed = BotBrain.runTakeoffSpeed(1)
		expect.truthy(
			string.find(trace[50], string.format("%.6f,0.000000,", -speed), 1, true) ~= nil,
			`air vel = hvel: {trace[50]}`
		)
		local dive = run(SCRIPTS.dive_and_replan, newBody, function(b: Body, log: Log)
			return gameAdapter(b, 100, log)
		end)
		expect.truthy(string.find(dive[25], "dive ", 1, true) ~= nil, `diving at frame 25: {dive[25]}`)
		expect.truthy(
			string.find(dive[25], " | 0.000000,0.000000,0.000000 | ", 1, true) ~= nil,
			`dive vel = 0: {dive[25]}`
		)
	end)

	test("dive: refused without the stamina (diveAt used up, no dive); never in the air", function()
		local _, log = run(SCRIPTS.dive_and_replan, newBody, function(b: Body, log: Log)
			return gameAdapter(b, Config.Stamina.DiveCost - 0.01, log)
		end)
		expect.equal(#log, 0, "no dive hook")
		local b = newBody(Vector3.new(3, STAND, 4))
		b.task = {
			kind = "block",
			goal = b.pos,
			goalAt = 0,
			facing = Vector3.new(-1, 0, 0),
			jumpAt = DT,
			jumpCharge = 0,
			diveAt = DT,
			diveDir = Vector3.new(0, 0, 1),
		}
		local log2 = {}
		BotDriver.stepBody(b, gameAdapter(b, 100, log2), 0, DT)
		expect.truthy(b.air ~= nil and b.dive == nil, "took off, no dive in the air")
		expect.equal(#log2, 1, "only the take-off")
	end)

	test(
		"press: buffer from Tune, expires on the first frame past it; refused press uses up pressAt",
		function()
			local b = newBody(Vector3.new(20, STAND, 0))
			b.task = {
				kind = "set",
				goal = b.pos,
				goalAt = 0,
				facing = Vector3.new(-1, 0, 0),
				pressKind = "Set",
				pressAt = DT,
			}
			local log = {}
			local a = gameAdapter(b, 100, log)
			BotDriver.stepBody(b, a, 0, DT)
			local press = b.press :: BotDriver.Press
			expect.near(
				press.untilT,
				DT + Tune.get("Set.BufferTime"),
				1e-12,
				"untilT = start + Set.BufferTime"
			)
			expect.equal(press.from, DT, "from = the press frame")
			local f = 1
			while b.press do
				f += 1
				BotDriver.stepBody(b, a, (f - 1) * DT, f * DT)
			end
			expect.truthy(
				f * DT > press.untilT and (f - 1) * DT <= press.untilT,
				"expired on the first frame past untilT"
			)
			expect.equal(log[#log], "expired Set", "expiry hook")
			local c = newBody(Vector3.new(20, STAND, 0))
			c.task = {
				kind = "set",
				goal = c.pos,
				goalAt = 0,
				facing = Vector3.new(-1, 0, 0),
				pressKind = "Set",
				pressAt = DT,
			}
			local ca = gameAdapter(c, 100, {})
			ca.pressAllowed = function()
				return false
			end
			BotDriver.stepBody(c, ca, 0, DT)
			expect.truthy(
				c.press == nil and (c.task :: Task).pressAt == nil,
				"refused: no press, pressAt cleared"
			)
		end
	)

	test(
		"Tune reaches the body: a SprintSpeed override changes the run-up (the sim used Config before)",
		function()
			local before = run(SCRIPTS.running_attack, newBody, function(b: Body, log: Log)
				return gameAdapter(b, 100, log)
			end)
			local ok = Tune.set("Movement.SprintSpeed", Config.Movement.SprintSpeed - 2)
			expect.truthy(ok, "override accepted")
			local after = run(SCRIPTS.running_attack, newBody, function(b: Body, log: Log)
				return gameAdapter(b, 100, log)
			end)
			Tune.reset("Movement.SprintSpeed")
			expect.truthy(before[30] ~= after[30], "different run-up")
			-- T-253 B slice 5: frame 30 (g 0.5) is inside the script's charge (pressed at 0.7 - ChargeTime): the slowed cap
			-- of the overridden sprint
			local held = 30 * DT - (0.7 - Tune.get("Jump.ChargeTime"))
			local speed = (Config.Movement.SprintSpeed - 2)
				* JumpMath.chargeSlow(held, Tune.get("Jump.ChargeSlowPerFrame"))
			expect.truthy(
				string.find(after[30], string.format("%.6f,0.000000,", -speed), 1, true) ~= nil,
				after[30]
			)
		end
	)

	test("rest path = the full ground step (base on its goal), and it still runs finish", function()
		for _, passive in { false, true } do
			local b = newBody(Vector3.new(20, STAND, 3))
			b.facing = Vector3.new(0, 0, 1)
			b.vel = Vector3.new(1, 0, 0)
			b.stance = true
			b.passive = passive
			b.task = { kind = "base", goal = b.pos, goalAt = 0, facing = Vector3.new(-1, 0, 0) }
			expect.truthy(BotDriver.atRest(b), "at rest")
			local finished, sprinted = 0, nil
			local a = gameAdapter(b, 100, {})
			a.finish = function()
				finished += 1
			end
			a.stamina = function(_dt: number, _g: number, sprinting: boolean)
				sprinted = sprinting
			end
			BotDriver.stepBody(b, a, 1, 1 + DT)
			expect.vecNear(b.pos, Vector3.new(20, STAND, 3), 0, "no move")
			expect.vecNear(b.vel, Vector3.zero, 0, "stopped")
			expect.equal(b.stance, false, "no stance")
			expect.vecNear(
				b.facing,
				if passive then Vector3.new(0, 0, 1) else Vector3.new(-1, 0, 0),
				1e-9,
				"faces the task unless passive"
			)
			expect.equal(finished, 1, "finish ran")
			expect.equal(sprinted, false, "regen tick")
		end
		local b = newBody(Vector3.new(20, STAND, 3))
		b.task = {
			kind = "base",
			goal = b.pos,
			goalAt = 0,
			facing = Vector3.new(-1, 0, 0),
			pressKind = "Set",
			pressAt = 5,
		}
		expect.equal(BotDriver.atRest(b), false, "a scheduled press is not rest")
	end)

	test("net margin: a bot never crosses to the other court", function()
		local trace = run(SCRIPTS.net_clamp, newBody, function(b: Body, log: Log)
			return gameAdapter(b, 100, log)
		end)
		expect.truthy(string.sub(trace[60], 1, 9) == string.format("%.6f,", BotDriver.NET_MARGIN), trace[60])
	end)

	test("commitAim: due -> one commit (ball identity, params), never twice; power read at tc", function()
		local log = newLog()
		local b = hitter(10.3)
		local a = aimAdapter({ rng = BotBrain.rng(5) }, log)
		local g = 10.3 - 0.15
		expect.equal(BotDriver.commitAim(b, a, g), true)
		local c = (b.task :: Task).aimCommit :: BotBrain.AimCommit
		expect.truthy(c ~= nil, "committed")
		expect.equal(c.at, g)
		expect.equal(c.version, 7, "the adapter's ball version")
		expect.truthy(c.traj == SET, "the ball it was read on")
		expect.equal(#log.commits, 1)
		expect.truthy(log.commits[1].commit == c, "the hook gets the commit")
		local params = log.commits[1].params
		expect.near(params.tc, 10.3, 1e-12)
		expect.near(params.lead, 0.15, 1e-12)
		expect.equal(params.cell, c.cell)
		expect.equal(params.margin, c.margin)
		expect.equal(#log.power, 1)
		expect.near(log.power[1], 10.3, 1e-12, "power at the planned contact")
		expect.equal(BotDriver.commitAim(b, a, g + DT), false, "once")
		expect.equal(#log.commits, 1)
	end)

	test(
		"commitAim: a frame early / passive / no task / no ball / lead 0 -> nothing (no hook, no draw)",
		function()
			local contactAt = 10.3
			type Case = { name: string, prep: (Body) -> (), opts: AimOpts, g: number }
			local cases: { Case } = {
				{
					name = "one frame early",
					prep = function(_b: Body) end,
					opts = { rng = BotBrain.rng(1) },
					g = contactAt - 0.15 - DT,
				},
				{
					name = "passive",
					prep = function(b: Body)
						b.passive = true
					end,
					opts = { rng = BotBrain.rng(1) },
					g = contactAt - 0.1,
				},
				{
					name = "no task",
					prep = function(b: Body)
						b.task = nil
					end,
					opts = { rng = BotBrain.rng(1) },
					g = contactAt - 0.1,
				},
				{
					name = "no ball",
					prep = function(_b: Body) end,
					opts = { ball = false, rng = BotBrain.rng(1) },
					g = contactAt - 0.1,
				},
				{
					name = "lead 0",
					prep = function(_b: Body) end,
					opts = { lead = 0, rng = BotBrain.rng(1) },
					g = contactAt,
				},
			}
			for _, case in cases do
				local log = newLog()
				local b = hitter(contactAt)
				case.prep(b)
				local before = case.opts.rng.state
				expect.equal(BotDriver.commitAim(b, aimAdapter(case.opts, log), case.g), false, case.name)
				expect.equal(#log.commits + #log.seen + #log.power, 0, case.name .. ": no hook")
				expect.equal(case.opts.rng.state, before, case.name .. ": no rng draw")
				expect.equal(b.task and (b.task :: Task).aimCommit, nil, case.name)
			end
			-- exactly at the lead it commits; late, past the contact, tc clamps to now
			local log = newLog()
			expect.equal(
				BotDriver.commitAim(
					hitter(contactAt),
					aimAdapter({ rng = BotBrain.rng(1) }, log),
					contactAt - 0.15
				),
				true
			)
			log = newLog()
			expect.equal(
				BotDriver.commitAim(
					hitter(contactAt),
					aimAdapter({ rng = BotBrain.rng(1) }, log),
					contactAt + 0.01
				),
				true
			)
			expect.near(log.commits[1].params.tc, contactAt + 0.01, 1e-12, "late: tc = now")
			expect.near(log.commits[1].params.lead, -0.01, 1e-12)
		end
	)

	test(
		"commitAim: the contact window is the adapter's frame (60 / 144 fps), every view read at now",
		function()
			for _, dt in { 1 / 60, 1 / 144 } do
				local log = newLog()
				local g = 10.3 - 0.15
				BotDriver.commitAim(hitter(10.3), aimAdapter({ dt = dt, rng = BotBrain.rng(2) }, log), g)
				expect.equal(#log.seen, 3, "tc + the window's two contacts")
				expect.near(log.seen[1][2], 10.3, 1e-12)
				expect.near(log.seen[2][2], 10.3 - dt, 1e-12)
				expect.near(log.seen[3][2], 10.3 - dt / 2, 1e-12)
				for _, v in log.seen do
					expect.equal(v[1], g, "seen at now")
				end
			end
			local log = newLog()
			BotDriver.commitAim(hitter(10.3), aimAdapter({ check = false, rng = BotBrain.rng(2) }, log), 10.2)
			expect.equal(#log.seen, 0, "no block check -> no view")
			expect.equal(#log.commits, 1)
		end
	)

	test("commitAim = the old inline commit (attackAim on the same inputs); rng read per commit", function()
		local tc, g = 10.3, 10.15
		local contact = Trajectory.positionAt(SET, tc)
		local covers = 0
		-- a blocker at several heights over the straight line from the contact (some cover cells, some don't)
		for _, dy in { -3, -1.5, 0 } do
			local defenders = { blockAt(Vector3.new(0, contact.Y + dy, contact.Z)) }
			for _, check in { true, false } do
				local log = newLog()
				local b = hitter(tc)
				BotDriver.commitAim(
					b,
					aimAdapter({ rng = BotBrain.rng(9), check = check, defenders = defenders }, log),
					g
				)
				local c = (b.task :: Task).aimCommit :: BotBrain.AimCommit
				-- the old code, inline (MatchSim / BotService before step 2)
				local from = tc - 0.45
				local sp = TouchMath.spikeSpeed(TouchMath.spikeCharge(tc - from)) / Tune.get("Spike.MaxSpeed")
				local prepared = StillpointMath.prepare(defenders)
				local others = {}
				for _, t in BotBrain.commitContactTimes(SET, tc, DT, g) do
					table.insert(others, { p = Trajectory.positionAt(SET, t), t = t, prepared = prepared })
				end
				local aim, cell, margin, yaw = BotBrain.attackAim(
					BotBrain.rng(9),
					1,
					contact,
					sp,
					SIDE,
					Vector3.new(-1, 0, 0),
					OPPONENTS,
					if check
						then function(path: Trajectory.Trajectory, flight: number, cl: Vector3): boolean
							local hit = BotBrain.pathsCovered(path, flight, cl, others, sp, SIDE, prepared)
							if hit then
								covers += 1
							end
							return hit
						end
						else nil
				)
				expect.equal(c.aim, aim, `aim (dy {dy}, check {check})`)
				expect.equal(c.cell, cell, `cell (dy {dy}, check {check})`)
				expect.equal(c.margin, margin)
				expect.equal(c.yaw, yaw)
			end
		end
		expect.truthy(covers > 0, "setup: the block check covered some path")
		-- the stream is read per commit (the game re-seeds its rng per session): a swapped stream is honoured
		local first, second = BotBrain.rng(3), BotBrain.rng(4)
		local current = first
		local a = aimAdapter({ rng = first }, newLog())
		a.rng = function(): BotBrain.Rng
			return current
		end
		BotDriver.commitAim(hitter(tc), a, g)
		local s1 = first.state
		expect.truthy(s1 ~= BotBrain.rng(3).state, "the first stream is drawn")
		current = second
		BotDriver.commitAim(hitter(tc), a, g)
		expect.equal(first.state, s1, "the old stream is not drawn after the swap")
		expect.truthy(second.state ~= BotBrain.rng(4).state, "the new stream is drawn")
	end)

	test(
		"R-230: a called Quick's aim is never committed on the pass; on the first set frame within CallKeep (30 / 60 / 144, -3 ... +3 frames)",
		function()
			local scene = callScene()
			-- setup: the pass misses the call (else the gate has nothing to hold); a task without a call never holds
			local passOff = (Trajectory.positionAt(scene.pass, scene.contactAt) - scene.callBall).Magnitude
			expect.truthy(passOff > Tune.get("Bot.CallKeep"), `the pass is {passOff} studs off the call`)
			expect.equal(BotBrain.callHolds(attackTask(scene.contactAt), scene.set, TS), false, "no callBall")
			local rows = onCallRows(scene)
			print(
				`    Quick flight {string.format("%.3f", scene.flight)} s, pass {string.format(
					"%.2f",
					passOff
				)} studs off the call; {rows} grids`
			)
		end
	)

	test(
		"R-230: a set that misses the call -> the replan's task commits that frame; no replan -> commits at contactAt",
		function()
			local scene = callScene()
			local missOff = (Trajectory.positionAt(scene.miss, scene.contactAt) - scene.callBall).Magnitude
			expect.truthy(
				missOff > Tune.get("Bot.CallKeep"),
				`setup: the miss is {missOff} studs off the call`
			)
			for _, fps in GATE_FPS do
				local dt = 1 / fps
				for _, phase in GATE_PHASES do
					local label = `{fps} fps phase {phase}`
					local r = gateRun(scene, scene.miss, dt, phase, true, scene.contactAt + 3 * dt)
					local first = firstSetFrame(r.frames)
					expect.near(
						r.replanned :: number,
						first,
						1e-12,
						`{label}: replanned on the first set frame`
					)
					expect.near(
						r.commitAt :: number,
						first,
						1e-12,
						`{label}: the new plan commits that frame`
					)
					expect.truthy(r.commitTraj == scene.miss, `{label}: on the real set`)
					-- no replan: the gate holds until contactAt, then lets go (its exit), never "never"
					local n = gateRun(scene, scene.miss, dt, phase, false, scene.contactAt + 3 * dt)
					expect.truthy(n.commitAt ~= nil, `{label}: committed at the contact, not never`)
					local at = n.commitAt :: number
					expect.truthy(
						at >= scene.contactAt,
						`{label}: not before contactAt ({at - scene.contactAt} s)`
					)
					expect.truthy(
						at < scene.contactAt + dt - 1e-12,
						`{label}: the first frame at / after contactAt`
					)
				end
			end
			print(`    miss {string.format("%.2f", missOff)} studs off the call`)
		end
	)

	test("R-230 mutation: the gate removed (callHolds always true) fails the not-on-the-pass row", function()
		local scene = callScene()
		local was = BotBrain.callHolds;
		(BotBrain :: any).callHolds = function(): boolean
			return true
		end
		local ok = pcall(onCallRows, scene);
		(BotBrain :: any).callHolds = was
		expect.equal(ok, false, "the commit on the pass is caught")
	end)

	test("MatchSim's AimAdapter: no ball or a Stillpoint pick -> no commit; sim.dt is the frame", function()
		local sim = MatchSim.new({ fps = 144, teamSize = 1, seed = 1 })
		local a = MatchSim.aimAdapter(sim, sim.bots[2])
		expect.near(a.frameDt(), 1 / 144, 1e-12)
		local saved = sim.ball
		sim.ball = nil
		expect.equal((a.ball()), nil, "no ball")
		sim.ball = saved
		if saved then
			sim.pick = {} :: any
			expect.equal((a.ball()), nil, "a pick in progress")
			sim.pick = nil
			local traj, version = a.ball()
			expect.truthy(traj == saved.traj and version == saved.version, "the live ball")
		end
	end)

	test(
		"commitCheck: the delay arms on first sight, commits once at the armed instant; a new ball re-arms",
		function()
			local snap = takeoffSnap()
			local opts: CheckOpts = {
				key = "set1",
				kind = "Set",
				possession = attackerOf(snap.team),
				airborne = true,
				delay = 0.2,
			}
			local a, _bodies, log = checkRig(snap, opts)
			local st = BotDriver.newCommitState()
			local g = snap.w.now
			expect.equal(BotDriver.commitCheck(a, st, g), false, "first sight only arms")
			expect.equal(st.key, "set1")
			expect.near(st.at, g + 0.2, 1e-12)
			expect.equal(log.worlds, 0, "no read while waiting")
			expect.equal(BotDriver.commitCheck(a, st, g + 0.2 - 1e-6), false, "still waiting")
			expect.equal(BotDriver.commitCheck(a, st, g + 0.2), true, "commits at the armed instant")
			expect.equal(st.done, true)
			expect.equal(#log.reads, 1)
			expect.equal(log.reads[1], snap.team .. ":" .. snap.hitter.id, "the hitter attackTakeoff reads")
			expect.equal(BotDriver.commitCheck(a, st, g + 1), false, "once per ball")
			expect.equal(log.worlds, 1)
			opts.key = "set2"
			expect.equal(BotDriver.commitCheck(a, st, g + 1), false, "a new ball re-arms")
			expect.equal(st.done, false)
			expect.near(st.at, g + 1.2, 1e-12)
			opts.delay = 0
			opts.key = "set3"
			expect.equal(BotDriver.commitCheck(a, st, g + 2), true, "delay 0 commits on first sight")
			expect.equal(#log.reads, 2)
		end
	)

	test(
		"commitCheck = commitDefence on the same world with our block view; press / stance cleared",
		function()
			-- A-187: on the old dive path (DiveSearch 0). At the default the searched pre-dive is the same with and
			-- without our block at this take-off, so the setup's "the block view changes the commit" has no case.
			local wasDive = Tune.get("Bot.DiveSearch")
			Tune.set("Bot.DiveSearch", 0)
			local okRow, errRow = pcall(function()
				local snap = takeoffSnap()
				local a, bodies, log = checkRig(
					snap,
					{ key = 1, kind = "Set", possession = attackerOf(snap.team), airborne = true, delay = 0 }
				)
				-- one of ours already blocks in front of the hitter: the commit must plan around it
				local blockerId: number? = nil
				for id, b in bodies do
					if blockerId == nil or id < blockerId then
						blockerId = id
					end
					b.press = { kind = "Receive", from = 0, untilT = 1 }
					b.stance = true
				end
				local bid = blockerId :: number
				local side = bodies[bid].side
				local goal = Vector3.new(side * 1, STAND, snap.hitter.pos.Z)
				bodies[bid].task = {
					kind = "block",
					goal = goal,
					goalAt = 0,
					facing = BotBrain.netFacing(side),
					jumpCharge = 1,
				}
				local blocking = { [bid] = { pos = goal, top = BotBrain.blockTop(1) } }
				local expected = BotBrain.commitDefence(worldCopy(snap.w), snap.team, snap.hitter, blocking)
				local unblocked = BotBrain.commitDefence(worldCopy(snap.w), snap.team, snap.hitter, {})
				local function sig(t: { [number]: Task }): string
					local o = {}
					for id, task in t do
						table.insert(o, `{id}:{task.kind}:{task.goal}`)
					end
					table.sort(o)
					return table.concat(o, "|")
				end
				expect.truthy(sig(expected) ~= sig(unblocked), "setup: the block view changes the commit")
				expect.truthy(count(expected) > 0, "setup: the commit retasks someone")
				expect.equal(BotDriver.commitCheck(a, BotDriver.newCommitState(), snap.w.now), true)
				for id, b in bodies do
					local want = expected[id]
					if want then
						local got = b.task :: Task
						expect.equal(got.kind, want.kind, `bot {id} kind`)
						expect.vecNear(got.goal, want.goal, 1e-9, `bot {id} goal`)
						expect.equal(b.press, nil, `bot {id} press cleared`)
						expect.equal(b.stance, false, `bot {id} stance cleared`)
						expect.equal(log.assigned[id], want.kind, `bot {id} assigned hook`)
					else
						expect.truthy(b.press ~= nil and b.stance, `bot {id} untouched`)
						expect.equal(log.assigned[id], nil, `bot {id} no hook`)
					end
				end
				expect.equal(count(log.assigned), count(expected))
				expect.equal(#log.reads, 1)
			end)
			Tune.set("Bot.DiveSearch", wasDive)
			assert(okRow, errRow)
		end
	)

	test("commitCheck: bodies in the air / diving / charging / passive keep their task", function()
		local snap = takeoffSnap()
		local expected = BotBrain.commitDefence(worldCopy(snap.w), snap.team, snap.hitter, {})
		local ids = {}
		for id in expected do
			table.insert(ids, id)
		end
		table.sort(ids)
		expect.truthy(#ids > 0, "setup: someone is retasked")
		for _, busy in { "air", "dive", "charge", "passive" } do
			local a, bodies, log = checkRig(
				snap,
				{ key = 1, kind = "Set", possession = attackerOf(snap.team), airborne = true, delay = 0 }
			)
			local b = bodies[ids[1]]
			local before = b.task
			if busy == "air" then
				b.air = {
					t0 = 0,
					start = b.pos,
					hvel = Vector3.zero,
					vy0 = 10,
					landAt = 1,
					block = false,
					spike = false,
				}
			elseif busy == "dive" then
				b.dive = { at = 0, dir = Vector3.xAxis, start = b.pos, used = false }
			elseif busy == "charge" then
				b.chargeFrom = 0
			else
				b.passive = true
			end
			expect.equal(BotDriver.commitCheck(a, BotDriver.newCommitState(), snap.w.now), true, busy)
			expect.truthy(b.task == before, `{busy}: task kept`)
			expect.equal(log.assigned[ids[1]], nil, `{busy}: no hook`)
			expect.equal(count(log.assigned), #ids - 1, `{busy}: the others still commit`)
		end
	end)

	test(
		"commitCheck: no arming without a set / ball / possession / airborne attacker / our body; no read = retry",
		function()
			local snap = takeoffSnap()
			local att = attackerOf(snap.team)
			local cases: { [string]: CheckOpts } = {
				["no ball"] = { key = nil, kind = "Set", possession = att, airborne = true, delay = 0.3 },
				["not a set"] = { key = 1, kind = "Serve", possession = att, airborne = true, delay = 0.3 }, -- a Receive / Dig is a threat with Bot.ThreatRead 1 (A-146)
				["no possession"] = { key = 1, kind = "Set", possession = nil, airborne = true, delay = 0.3 },
				["nobody in the air"] = {
					key = 1,
					kind = "Set",
					possession = att,
					airborne = false,
					delay = 0.3,
				},
				["no body of ours"] = {
					key = 1,
					kind = "Set",
					possession = att,
					airborne = true,
					delay = 0.3,
					empty = true,
				},
			}
			for name, opts in cases do
				local a, _bodies, log = checkRig(snap, opts)
				local st = BotDriver.newCommitState()
				expect.equal(BotDriver.commitCheck(a, st, snap.w.now), false, name)
				expect.equal(st.key, nil, `{name}: not armed`)
				expect.equal(log.worlds, 0, `{name}: no read`)
			end
			local opts: CheckOpts =
				{ key = 1, kind = "Set", possession = att, airborne = true, delay = 0, grounded = true }
			local a, _bodies, log = checkRig(snap, opts)
			local st = BotDriver.newCommitState()
			expect.equal(BotDriver.commitCheck(a, st, snap.w.now), false, "attackTakeoff reads no hitter")
			expect.equal(st.done, false, "not done")
			expect.equal(#log.reads, 0)
			opts.grounded = false
			expect.equal(BotDriver.commitCheck(a, st, snap.w.now + DT), true, "retried next frame")
		end
	)

	test(
		"MatchSim's CheckAdapter: 1v1 / a pick -> no ball; the team map; the sim's level sets the delay",
		function()
			local one = MatchSim.new({ fps = 60, teamSize = 1, seed = 1 })
			local a1 = MatchSim.checkAdapter(one)
			one.ball = {} :: any
			expect.equal((a1.ball()), nil, "1v1: no defence commit")
			local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = 1, difficulty = 0.25 })
			local a = MatchSim.checkAdapter(sim)
			expect.truthy(MatchSim.checkAdapter(sim) == a, "cached per sim")
			sim.ball = nil
			expect.equal((a.ball()), nil, "no ball")
			sim.ball = { version = 9, kind = "Set", toucher = 3 } :: any
			local key, kind, toucher = a.ball()
			expect.truthy(
				key == 9 and kind == "Set" and toucher == 3,
				"the live ball's version / kind / toucher"
			)
			sim.pick = {} :: any
			expect.equal((a.ball()), nil, "a pick in progress")
			sim.pick = nil
			local mine = a.team("B")
			expect.equal(count(mine), 6)
			for id, b in mine do
				expect.truthy(sim.byId[id] == b and (b :: any).team == "B", `id {id}`)
			end
			expect.near(a.delay("A"), BotBrain.commitDelay(0.25), 1e-12)
			expect.truthy(a.delay("A") > 0, "setup: a delay at this level")
		end
	)

	test("replan: once per ball key; begin before the worlds; teams in order; no body = no plan", function()
		local snap = takeoffSnap()
		local opts: PlanOpts = { key = nil, kind = "Set" }
		local a, teams, log = planRig(snap, opts)
		local st = BotDriver.newPlanState()
		expect.equal(BotDriver.replan(a, st, snap.w.now), false, "no ball")
		expect.equal(#log.calls, 0, "no hook without a ball")
		opts.key = 1
		expect.equal(BotDriver.replan(a, st, snap.w.now), true)
		expect.equal(log.calls[1], "begin Set")
		expect.equal(log.calls[2], "world B", "adapter order: B first")
		expect.equal(log.calls[3], "planned B")
		expect.truthy(table.find(log.calls, "world A") ~= nil, "then A")
		local n = #log.calls
		expect.equal(BotDriver.replan(a, st, snap.w.now + DT), false, "same key: no replan")
		expect.equal(#log.calls, n)
		opts.key = 2
		table.clear(teams.A)
		table.clear(log.calls)
		expect.equal(BotDriver.replan(a, st, snap.w.now + DT), true, "a new key replans")
		expect.equal(log.calls[1], "begin Set")
		for _, c in log.calls do
			expect.truthy(c ~= "world A" and c ~= "planned A", "team A has no body: " .. c)
		end
	end)

	test(
		"replan: tasks = BotBrain.assign per team with prev = every body's task; press / stance cleared",
		function()
			local snap = planSnap("Set")
			local a, teams, log = planRig(snap, { key = 1, kind = "Set" })
			local prev = basePrev(teams)
			local want = { A = expectedTasks(snap, "A", prev), B = expectedTasks(snap, "B", prev) }
			for _, mine in teams do
				for _, b in mine do
					b.press = { kind = "Receive", from = 0, untilT = 99 }
					b.stance = true
				end
			end
			BotDriver.replan(a, BotDriver.newPlanState(), snap.w.now)
			local taken, attacks = 0, 0
			for team, mine in teams do
				expect.equal(count(log.worlds[team].prev :: any), 12, team .. ": prev has every body")
				for id, b in mine do
					local t = want[team][id]
					if t then
						expect.equal(taskLine(b.task), taskLine(t), `body {id}`)
						expect.truthy(b.press == nil and not b.stance, `body {id}: press / stance cleared`)
						taken += 1
						if t.kind == "attack" then
							attacks += 1
						end
					else
						expect.equal((b.task :: Task).kind, "base", `body {id}: no new task, kept`)
						expect.truthy(b.press ~= nil, `body {id}: untouched`)
					end
				end
			end
			expect.truthy(taken >= 6, `setup: most bodies got a task ({taken})`)
			expect.truthy(attacks >= 1, `setup: an attack task ({attacks})`)
			local assigned = 0
			for _, c in log.calls do
				if string.sub(c, 1, 9) == "assigned " then
					assigned += 1
				end
			end
			expect.equal(assigned, taken, "assigned once per taken task")
			expect.equal(
				#log.stillpoint,
				attacks,
				"the Stillpoint hook once per attack taken, never otherwise"
			)
		end
	)

	test(
		"replan: passive / server / busy + base keep their task; busy + real task keeps press; humans never",
		function()
			local snap = planSnap("Receive")
			local team = snap.team -- the passing team: its setter plans the set
			local _a0, teams0 = planRig(snap, {})
			local want = expectedTasks(snap, team, basePrev(teams0))
			local setter, other = nil, nil
			for id, t in want do
				if t.kind == "set" then
					setter = id
				elseif t.kind == "base" and other == nil then
					other = id
				end
			end
			assert(setter and other, "setup: a set task and a base task on the passing team")
			local g = snap.w.now
			-- each case: the ball opts, then (optionally) a change to the rig's bodies -> the setter keeps its old task
			type Case = { opts: PlanOpts, body: ((Body) -> ())? }
			local cases: { [string]: Case } = {
				passive = {
					opts = { key = 1, kind = "Receive" },
					body = function(b: Body)
						b.passive = true
					end,
				},
				["the toss's server"] = { opts = { key = 1, kind = "Toss", toucher = setter } },
				["a human (no body)"] = { opts = { key = 1, kind = "Receive", skip = { [setter] = true } } },
			}
			for name, c in cases do
				local a, teams, log = planRig(snap, c.opts)
				local b = teams[team][setter]
				local old = b and b.task
				if b and c.body then
					c.body(b)
				end
				BotDriver.replan(a, BotDriver.newPlanState(), g)
				if b then
					expect.truthy(b.task == old, name .. ": kept")
				end
				expect.equal(table.find(log.calls, "assigned " .. setter), nil, name .. ": never applied")
			end
			-- busy (diving) + a real task: taken, press / stance kept (R-147 item 2: a charging body keeps its jump task
			-- unless the new one takes off; its own row below)
			local a, teams, log = planRig(snap, { key = 1, kind = "Receive" })
			local s = teams[team][setter]
			s.dive = { at = g - 0.1, dir = s.facing, start = s.pos, used = false }
			s.press = { kind = "Receive", from = 0, untilT = 99 }
			s.stance = true
			-- busy + base: kept
			local o = teams[team][other]
			o.chargeFrom = g - 0.1
			local oldOther = o.task
			BotDriver.replan(a, BotDriver.newPlanState(), g)
			expect.equal(taskLine(s.task), taskLine(want[setter]), "busy + a real task: taken")
			expect.truthy(s.press ~= nil and s.stance, "busy: press / stance kept")
			expect.truthy(table.find(log.calls, "assigned " .. setter) ~= nil)
			expect.truthy(o.task == oldOther, "busy + base: kept")
			expect.equal(table.find(log.calls, "assigned " .. other), nil)
			-- control: not busy, the base is taken (a new task object)
			local a2, teams2 = planRig(snap, { key = 1, kind = "Receive" })
			local old2 = teams2[team][other].task
			BotDriver.replan(a2, BotDriver.newPlanState(), g)
			expect.truthy(teams2[team][other].task ~= old2, "control: not busy, the base is taken")
		end
	)

	-- T-229 part 2: the row is a function of the Receive scene's seed (the Set scene stays seed 8500's first Set)
	local function r147Row(receiveSeed: number, otherKind: string?)
		local second = otherKind or "Receive"
		return function()
			-- every body is charging toward an old jump task when the ball's replan runs
			local function run(kind: string): (number, number)
				local snap = planSnap(kind, if kind == "Set" then 8500 else receiveSeed)
				local g = snap.w.now
				local a, teams, log = planRig(snap, { key = 1, kind = kind })
				local old: { [number]: Task } = {}
				for _, mine in teams do
					for id, b in mine do
						b.chargeFrom = g - 0.1
						local t: Task = {
							kind = "block",
							goal = b.pos,
							goalAt = g,
							facing = b.facing,
							jumpAt = g + 0.3,
							jumpCharge = 1,
						}
						b.task, old[id] = t, t
					end
				end
				local want: { [number]: Task } = {}
				for _, team in { "A", "B" } do
					for id, t in expectedTasks(snap, team, basePrev(teams)) do
						want[id] = t
					end
				end
				BotDriver.replan(a, BotDriver.newPlanState(), g)
				local took, kept = 0, 0
				for _, mine in teams do
					for id, b in mine do
						local w = want[id]
						expect.near(
							b.chargeFrom :: number,
							g - 0.1,
							1e-12,
							`{id}: the charge is held, not re-armed`
						)
						if w and w.jumpAt ~= nil then
							took += 1
							expect.equal(taskLine(b.task), taskLine(w), `{id}: a new take-off is taken`)
							expect.truthy(table.find(log.calls, "assigned " .. id) ~= nil, `{id}: assigned`)
						else
							if w and w.kind ~= "base" then
								kept += 1
							end
							expect.truthy(
								b.task == old[id],
								`{id}: no take-off in the new task -> keeps its jump task`
							)
							expect.equal(table.find(log.calls, "assigned " .. id), nil, `{id}: never applied`)
						end
					end
				end
				return took, kept
			end
			-- on a Set the hitter plans its attack and the other team a block (take-offs); on a Receive the setter a set
			local tookSet = run("Set")
			local _, keptReceive = run(second)
			expect.truthy(tookSet >= 1, `setup: a charging body offered a take-off ({tookSet})`)
			expect.truthy(
				keptReceive >= 1,
				`setup: a charging body offered a real task without one ({keptReceive})`
			)
		end
	end
	test(
		"replan: R-147 item 2: a charging body keeps its jump task unless the new task also takes off; the charge carries",
		r147Row(8500)
	)

	-- T-229 part 2 live twin. On today's pass (T-227) the first Receive's replan offers no charging body a real task
	-- without a take-off on any seed 8500-8540 (the setter's set takes off), so the twin's second scene is a Spike: the
	-- diggers' tasks have no take-off. Scan, today's Config, first ball of the kind in 6 rallies: Spike passes on
	-- 8502-8505 (8500 / 8501: none offered); Serve passes on 8500-8503 / 8505. 8502's Spike = after a live pass + set.
	-- Mutant (STATUS-B): BotDriver.replan without `or charging` fails this row and the pinned one.
	test(
		"replan: R-147 item 2: a charging body keeps its jump task unless the new task also takes off; the charge carries (live ball)",
		r147Row(8502, "Spike")
	)

	test(
		"replan: T-099 pre-dive fate on a spike: kept inside the reaction, replaced later; none when busy",
		function()
			local snap = takeoffSnap()
			local team = snap.team
			local g = snap.w.now
			local function predive(b: Body, at: number): Task
				return {
					kind = "predive",
					goal = b.pos + Vector3.new(0, 0, 3),
					goalAt = at,
					facing = b.facing,
					diveAt = at,
				}
			end
			local a, teams, log = planRig(snap, { key = 1, kind = "Spike" })
			local mine = teams[team]
			local ids = {}
			for id in mine do
				table.insert(ids, id)
			end
			table.sort(ids)
			local soon = predive(mine[ids[1]], g + BotBrain.reaction(1) * 0.5)
			local late = predive(mine[ids[2]], g + 5)
			local busy = predive(mine[ids[3]], g + 5)
			mine[ids[1]].task, mine[ids[2]].task, mine[ids[3]].task = soon, late, busy
			mine[ids[3]].chargeFrom = g
			BotDriver.replan(a, BotDriver.newPlanState(), g)
			expect.truthy(mine[ids[1]].task == soon, "inside the reaction: the same pre-dive")
			expect.truthy(table.find(log.calls, "kept " .. ids[1]) ~= nil, "kept hook")
			local f1, f2 = firstFate(log.fates, ids[1]), firstFate(log.fates, ids[2])
			expect.truthy(
				f1 ~= nil and string.find(f1 :: string, " kept predive->", 1, true) ~= nil,
				tostring(f1)
			)
			expect.truthy(
				f2 ~= nil and string.find(f2 :: string, " replaced predive->", 1, true) ~= nil,
				tostring(f2)
			)
			expect.equal(firstFate(log.fates, ids[3]), nil, "busy: no fate")
			expect.truthy(mine[ids[2]].task ~= late, "replaced: took the new task")
			-- the same scene on a Set: no fate at all
			local a2, teams2, log2 = planRig(snap, { key = 1, kind = "Set" })
			teams2[team][ids[2]].task = predive(teams2[team][ids[2]], g + 5)
			BotDriver.replan(a2, BotDriver.newPlanState(), g)
			expect.equal(#log2.fates, 0, "no fate off a spike")
		end
	)

	test(
		"MatchSim's PlanAdapter: no ball / a pick -> nothing; world at the sim's level / phase; Stillpoint",
		function()
			local sim =
				MatchSim.new({ fps = 60, teamSize = 6, seed = 1, difficulty = 0.25, gridPhase = 1 / 120 })
			local a = MatchSim.planAdapter(sim)
			expect.truthy(MatchSim.planAdapter(sim) == a, "cached per sim")
			sim.ball = nil
			expect.equal((a.ball()), nil, "no ball")
			local traj = Trajectory.new(Vector3.new(-10, 5, 0), Vector3.new(10, 10, 0), 0, nil, 0.0001, 0)
			sim.ball = { traj = traj, plan = {}, kind = "Set", toucher = 3, version = 9 } :: any
			local key, kind, toucher = a.ball()
			expect.truthy(
				key == 9 and kind == "Set" and toucher == 3,
				"the live ball's version / kind / toucher"
			)
			sim.pick = {} :: any
			expect.equal((a.ball()), nil, "a pick in flight")
			sim.pick = nil
			local w = a.world("A")
			expect.truthy(w.traj == traj and w.kind == "Set" and w.toucher == 3, "the live ball")
			expect.near(w.difficulty, 0.25, 1e-12)
			expect.near(a.level("B"), 0.25, 1e-12)
			expect.near(w.attackPhase :: number, 1 / 120, 1e-12)
			expect.equal(#w.bots, 12)
			expect.truthy(w.rng == sim.rng, "the sim's stream")
			expect.equal(count(a.team("A")), 6)
			local t: Task = { kind = "attack", goal = Vector3.zero, goalAt = 0, facing = Vector3.xAxis }
			a.stillpoint(1, t)
			expect.equal(t.stillpoint, nil, "no override: the brain's choice stays")
			local ref = MatchSim.new({ fps = 60, teamSize = 6, seed = 1, stillpointChance = 0 })
			local s0 = MatchSim.new({ fps = 60, teamSize = 6, seed = 1, stillpointChance = 0 })
			MatchSim.planAdapter(s0).stillpoint(1, t)
			expect.equal(t.stillpoint, false, "chance 0: never")
			expect.equal(s0.rng.state, ref.rng.state, "chance 0: no rng draw")
		end
	)

	test("net margin: pinned at the net, vel is the speed actually moved (step 1 nit)", function()
		local b = newBody(Vector3.new(BotDriver.NET_MARGIN + 0.1, STAND, 0))
		b.task = {
			kind = "base",
			goal = Vector3.new(-5, STAND, 3),
			goalAt = 10,
			facing = Vector3.new(-1, 0, 0),
		}
		local a = gameAdapter(b, 100, {})
		local g = 0
		for _ = 1, 3 do
			local before = b.pos
			BotDriver.stepBody(b, a, g, g + DT)
			g += DT
			local moved = (b.pos - before) / DT
			expect.near(b.vel.X, moved.X, 1e-4, "vel.X = actual dx / dt (float32 positions)")
			expect.near(b.vel.Z, moved.Z, 1e-4, "vel.Z = actual dz / dt (float32 positions)")
		end
		expect.near(b.pos.X, BotDriver.NET_MARGIN, 1e-6, "pinned (float32)")
		expect.near(b.vel.X, 0, 1e-12, "no speed into the net")
		expect.truthy(b.vel.Z > 0, "still slides along it")
	end)

	-- R-066 step 3 ----------------------------------------------------------------------------------------------

	test(
		"instant: nil before the frame; planned time inside it; the frame start when already past",
		function()
			expect.equal(BotDriver.instant(nil, 1, 1 + DT), nil, "no instant")
			expect.equal(BotDriver.instant(1 + 2 * DT, 1, 1 + DT), nil, "a later frame")
			expect.equal(BotDriver.instant(1 + DT / 3, 1, 1 + DT), 1 + DT / 3, "inside the frame")
			expect.equal(BotDriver.instant(1 + DT, 1, 1 + DT), 1 + DT, "at the frame end")
			expect.equal(BotDriver.instant(1, 1, 1 + DT), 1, "at the frame start")
			expect.equal(BotDriver.instant(0.5, 1, 1 + DT), 1, "already past: as early as this frame allows")
		end
	)

	-- Steps `task` in frames of 1/fps from t = phase until the first frame end >= untilT; returns the body, the hook
	-- log and that frame end.
	local function stepped(
		task: Task,
		start: Vector3,
		fps: number,
		phase: number,
		untilT: number
	): (Body, Log, number)
		local b = newBody(start)
		b.task = task
		local log: Log = {}
		local a = gameAdapter(b, 100, log)
		local dt = 1 / fps
		local g = phase
		local f = 0
		while g < untilT - 1e-12 do
			f += 1
			local gNext = phase + f * dt
			BotDriver.stepBody(b, a, g, gNext)
			g = gNext
		end
		return b, log, g
	end
	local GRIDS = {
		{ fps = 60, phase = 0 },
		{ fps = 60, phase = 1 / 240 },
		{ fps = 60, phase = 1 / 120 },
		{ fps = 30, phase = 0 },
		{ fps = 30, phase = 1 / 90 },
		{ fps = 144, phase = 0 },
		{ fps = 144, phase = 1 / 300 },
	}

	test(
		"standing block: take-off at jumpAt with the full charge, on the arc at the frame end, any fps / phase",
		function()
			local jumpAt, charge = 0.4071, 0.5
			for _, grid in GRIDS do
				local name = `{grid.fps} fps + {grid.phase}`
				local task: Task = {
					kind = "block",
					goal = Vector3.new(3, STAND, 4),
					goalAt = 0,
					facing = Vector3.new(-1, 0, 0),
					jumpAt = jumpAt,
					jumpCharge = charge,
				}
				local b, log, g = stepped(task, Vector3.new(3, STAND, 4), grid.fps, grid.phase, jumpAt)
				local air = b.air :: BotDriver.Air
				expect.truthy(air ~= nil, `{name}: airborne in the take-off frame`)
				expect.near(air.t0, jumpAt, 1e-9, `{name}: the arc starts at jumpAt`)
				expect.near(
					air.vy0,
					BotBrain.launchVy(charge, false),
					1e-9,
					`{name}: full charge (held = charge x time)`
				)
				expect.equal(
					log[1],
					string.format("%.4f takeoff %.3f false true false", jumpAt, charge),
					name
				)
				expect.near(
					b.pos.Y,
					STAND + BotBrain.rise(air.vy0, g - jumpAt, air.run),
					1e-4,
					`{name}: on the arc at the frame end`
				)
				expect.truthy(g - jumpAt < 1 / grid.fps, `{name}: the take-off frame`)
			end
		end
	)

	test(
		"running attack: run-up from runFrom, take-off at jumpAt from the same spot, any fps / phase",
		function()
			local runFrom, jumpAt = 0.3013, 0.7029
			local sprint = Tune.get("Movement.SprintSpeed")
			for _, grid in GRIDS do
				local name = `{grid.fps} fps + {grid.phase}`
				local task: Task = {
					kind = "attack",
					goal = Vector3.new(30, STAND, 0),
					goalAt = 0,
					facing = Vector3.new(-1, 0, 0),
					running = true,
					runFrom = runFrom,
					jumpAt = jumpAt,
					jumpCharge = 1,
				}
				-- T-253 B slice 5 (Bot.ChargeSlowRun 1): full sprint to the press (jumpAt - ChargeTime), then the slowed
				-- cap's travel; the take-off carries the slowed speed. Flag 0: sprint all the way (before).
				local hold = Tune.get("Jump.ChargeTime")
				local spotSlow = 30 - sprint * (jumpAt - runFrom - hold + BotBrain.slowTravel(hold))
				local slowSpeed = sprint * 0.94 ^ (60 * hold)
				local task0 = table.clone(task)
				local b = stepped(task, Vector3.new(30, STAND, 0), grid.fps, grid.phase, jumpAt)
				local air = b.air :: BotDriver.Air
				expect.near(air.t0, jumpAt, 1e-9, `{name}: t0`)
				expect.near(air.start.X, spotSlow, 1e-3, `{name}: take-off spot (float32)`)
				expect.near(air.hvel.X, -slowSpeed, 1e-3, `{name}: the slowed run-up speed carried`)
				expect.near(slowSpeed, 7.1667, 1e-3, `{name}: 24.4 x 0.94^19.8`)
				Tune.withOverrides({ ["Bot.ChargeSlowRun"] = 0 } :: any, function()
					local b0 = stepped(task0, Vector3.new(30, STAND, 0), grid.fps, grid.phase, jumpAt)
					local air0 = b0.air :: BotDriver.Air
					expect.near(air0.start.X, 30 - sprint * (jumpAt - runFrom), 1e-3, `{name}: flag 0 spot`)
					expect.near(air0.hvel.X, -sprint, 1e-3, `{name}: flag 0 speed`)
				end)
				expect.near(air.vy0, BotBrain.launchVy(1, true), 1e-9, `{name}: full running charge`)
				-- T-241: the arc carries its kind, and lands on the running float (T-253 B: the sprint press's bonus 1.627,
				-- between the 1.000 / 1.100 s knots: BotBrain.spec pins it to the player's)
				expect.equal(air.run, true, `{name}: running arc`)
				expect.near(
					air.landAt,
					BotBrain.airTime(BotBrain.launchVy(1, true), true),
					1e-9,
					`{name}: running full hang`
				)
				expect.truthy(
					air.landAt > 1.005 and air.landAt < 1.095,
					`{name}: running hang between the knots`
				)
			end
		end
	)

	test(
		"T-104 running attack released at take-off: the flight follows JumpMath.carry (stops in 0.17-0.20 s, ~2.4 studs)",
		function()
			local runFrom, jumpAt = 0.3013, 0.7029
			local sprint = Tune.get("Movement.SprintSpeed")
			for _, grid in GRIDS do
				local name = `{grid.fps} fps + {grid.phase}`
				local task: Task = {
					kind = "attack",
					goal = Vector3.new(30, STAND, 0),
					goalAt = 0,
					facing = Vector3.new(-1, 0, 0),
					running = true,
					runFrom = runFrom,
					airRelease = 0,
					jumpAt = jumpAt,
					jumpCharge = 1,
				}
				local b = newBody(Vector3.new(30, STAND, 0))
				b.task = task
				local a = gameAdapter(b, 100, {})
				local dt = 1 / grid.fps
				local g, f = grid.phase, 0
				local air: BotDriver.Air? = nil
				local stopped: number? = nil
				local landedAt: Vector3? = nil
				while g < jumpAt + 1.5 and landedAt == nil do
					f += 1
					local gNext = grid.phase + f * dt
					BotDriver.stepBody(b, a, g, gNext)
					g = gNext
					if air and b.air == nil then
						landedAt = b.pos -- the landing frame (the task's goal steers the body after it)
					end
					air = air or b.air
					local cur = b.air
					if cur then
						local tau = g - cur.t0
						local off = JumpMath.carry(cur.hvel, tau, cur.hold, cur.accel)
						expect.near(b.pos.X, cur.start.X + off.X, 1e-3, `{name}: root on the carry at {tau}`)
						expect.near(
							b.pos.Y,
							STAND + BotBrain.rise(cur.vy0, tau, cur.run),
							1e-3,
							`{name}: height`
						)
						if stopped == nil and b.vel.Magnitude < 1e-6 then
							stopped = tau
						end
					end
				end
				local fl = air :: BotDriver.Air
				expect.truthy(fl ~= nil, `{name}: took off`)
				expect.near(fl.hvel.X, -sprint, 1e-3, `{name}: run-up speed at take-off`)
				expect.near(fl.vy0, BotBrain.launchVy(1, true), 1e-9, `{name}: running full charge`)
				local carry = fl.start.X - (landedAt :: Vector3).X
				expect.truthy(carry > 2.3 and carry < 2.6, `{name}: carry {carry} (measured 2.4)`)
				expect.truthy(
					stopped ~= nil and (stopped :: number) >= 0.17 and (stopped :: number) <= 0.2 + dt,
					`{name}: stopped at {stopped} (measured 0.17-0.20)`
				)
				expect.equal(b.air, nil, `{name}: landed`)
			end
		end
	)

	-- T-253 B slice 5: the planner's run-up (BotBrain.runLead / runDist / runTakeoffSpeed / runCarry) is what the driver
	-- flies: a task built the way attackAt builds it (runFrom = jumpAt - runLead, the goal runDist back from the take-off)
	-- takes off on the take-off spot at the slowed speed and lands runCarry's total further on, at every fps / phase, and
	-- with the take-off moved -3 .. +3 frames (rule 3).
	test(
		"T-253 B slice 5: a running take-off on the slowed run-up lands where the planner's runDist / runCarry say",
		function()
			local sprint = Tune.get("Movement.SprintSpeed")
			local takeoffX = 10
			for _, charge in { 0, 0.5, 1 } do
				local hold = charge * Tune.get("Jump.ChargeTime")
				local speed = BotBrain.runTakeoffSpeed(charge)
				expect.near(speed, sprint * 0.94 ^ (60 * hold), 1e-9, `{charge}: take-off speed`)
				expect.near(BotBrain.runLead(charge), math.max(BotBrain.RUNUP, hold), 1e-12, `{charge}: lead`)
				for _, grid in GRIDS do
					for df = -3, 3 do
						local name = `charge {charge} {grid.fps} fps + {grid.phase} df {df}`
						local jumpAt = 0.8017 + df / grid.fps
						local startX = takeoffX + BotBrain.runDist(charge)
						local task: Task = {
							kind = "attack",
							goal = Vector3.new(startX, STAND, 0),
							goalAt = 0,
							facing = Vector3.new(-1, 0, 0),
							running = true,
							runFrom = jumpAt - BotBrain.runLead(charge),
							airRelease = 0,
							jumpAt = jumpAt,
							jumpCharge = charge,
						}
						local b = newBody(Vector3.new(startX, STAND, 0))
						b.task = task
						local a = gameAdapter(b, 100, {})
						local dt = 1 / grid.fps
						local g, f = grid.phase, 0
						local air: BotDriver.Air? = nil
						local landedAt: Vector3? = nil
						while g < jumpAt + 1.5 and landedAt == nil do
							f += 1
							local gNext = grid.phase + f * dt
							BotDriver.stepBody(b, a, g, gNext)
							g = gNext
							if air and b.air == nil then
								landedAt = b.pos
							end
							air = air or b.air
						end
						local fl = air :: BotDriver.Air
						expect.truthy(fl ~= nil, `{name}: took off`)
						expect.near(fl.t0, jumpAt, 1e-9, `{name}: t0`)
						expect.near(fl.start.X, takeoffX, 1e-3, `{name}: on the planned take-off spot`)
						expect.near(fl.hvel.X, -speed, 1e-3, `{name}: the slowed speed carried`)
						local _, total = BotBrain.runCarry(Vector3.new(-1, 0, 0), 0, speed)
						expect.near(
							fl.start.X - (landedAt :: Vector3).X,
							total,
							2e-3,
							`{name}: carry = runCarry's total`
						)
					end
				end
			end
		end
	)

	-- R-131: seed 8510 phase 1 (b6ce7c1) took a standing attack off at 22.8 studs/s; isRunning made it a running jump
	-- with the input held all flight (~1 s of carry) and the root crossed the net.
	test(
		"R-131: airReleaseAt: given release kept; running non-serve -> 0; standing / jump serve -> nil",
		function()
			for _, row in
				{
					{ release = 0.2, run = true, serve = false, want = 0.2 },
					{ release = 0.2, run = false, serve = true, want = 0.2 },
					{ release = nil, run = true, serve = false, want = 0 },
					{ release = nil, run = true, serve = true, want = nil },
					{ release = nil, run = false, serve = false, want = nil },
					{ release = nil, run = false, serve = true, want = nil },
				}
			do
				expect.equal(
					BotDriver.airReleaseAt(row.release, row.run, row.serve),
					row.want,
					`{row.release} {row.run} {row.serve}`
				)
			end
		end
	)

	test(
		"R-131: a running-by-speed attack take-off lets go at take-off (carry <= carryTotal); a jump serve holds",
		function()
			local delay, accel = Tune.get("Bot.AirInputDelay"), Tune.get("Bot.AirAccel")
			local vel = Vector3.new(-18.80, 0, 12.93) -- the logged b.vel at seed 8510's take-off
			local speed = vel.Magnitude
			local bound = JumpMath.carryTotal(speed, delay, accel)
			expect.truthy(bound <= 2.19 + 1e-6, `carryTotal at {speed} = {bound}`)
			expect.truthy(
				JumpMath.carryTotal(Tune.get("Movement.SprintSpeed"), delay, accel) <= 2.48 + 1e-6,
				"sprint-speed bound"
			)
			-- attack (spike arc), plan says standing, no release
			local b = newBody(Vector3.new(8.39, STAND, 24.89))
			b.vel = vel
			local air = BotDriver.takeOff(b, gameAdapter(b, 100, {}), 0, 0, false, false, true, nil, false)
			expect.truthy(air.vy0 == BotBrain.launchVy(0, true), "running by speed (launch table)")
			expect.near(air.hold :: number, delay, 1e-12, "let go at take-off: hold = AirInputDelay")
			expect.equal(air.accel, accel, "air accel")
			local far = 0
			for i = 0, 240 do
				local off = BotDriver.airCarry(air, air.landAt * i / 240)
				far = math.max(far, off.Magnitude)
			end
			expect.truthy(far <= bound + 1e-6, `whole-flight carry {far} <= {bound}`)
			-- the same with a block arc and a debug-style running jump (any running jump but the serve)
			local bb = newBody(Vector3.new(8.39, STAND, 24.89))
			bb.vel = vel
			local blockAir = BotDriver.takeOff(bb, gameAdapter(bb, 100, {}), 0, 0, true, true, false)
			expect.near(blockAir.hold :: number, delay, 1e-12, "block: hold = AirInputDelay")
			-- the jump serve with the same speed: held all flight (unchanged)
			local s = newBody(Vector3.new(30, STAND, 0))
			s.vel = vel
			local serveAir = BotDriver.takeOff(s, gameAdapter(s, 100, {}), 0, 0, true, false, true, nil, true)
			expect.equal(serveAir.hold, nil, "jump serve: hold nil")
			expect.equal(serveAir.accel, nil, "jump serve: accel nil")
			-- a planned release is kept as it is
			local r = newBody(Vector3.new(30, STAND, 0))
			r.vel = vel
			local relAir = BotDriver.takeOff(r, gameAdapter(r, 100, {}), 0, 0, true, false, true, 0.25, false)
			expect.near(relAir.hold :: number, 0.25 + delay, 1e-12, "planned release kept")
		end
	)

	test(
		"R-131: a standing charge-0 attack reached at sprint speed is braked at take-off (straight up, never into the net)",
		function()
			local takeoff = Vector3.new(1.5, STAND, 0) -- the planned spot; a running carry (<= 2.48 studs) from 1 stud behind it
			-- crosses NET_CLEAR, the old held carry (~24 studs) crosses the net
			local jumpAt = 0.6
			for _, grid in GRIDS do
				local name = `{grid.fps} fps + {grid.phase}`
				local task: Task = {
					kind = "attack",
					goal = takeoff,
					goalAt = jumpAt, -- planAttack's standing goalAt = chargeFrom = jumpAt with charge 0
					facing = Vector3.new(-1, 0, 0),
					pressKind = "Spike",
					pressAt = jumpAt + 0.4,
					contactAt = jumpAt + 0.4,
					jumpAt = jumpAt,
					jumpCharge = 0,
					running = false,
				}
				-- 1 stud further back than a sprint covers by jumpAt: still running in at the take-off (seed 8510's case: the
				-- body hadn't made its goal when jumpAt came, so it took off at speed short of the planned spot)
				local start = takeoff + Vector3.new(jumpAt * Tune.get("Movement.SprintSpeed") + 1, 0, 0)
				local b = newBody(start)
				b.task = task
				local log = {}
				local a = gameAdapter(b, 100, log)
				local g, f, fastest = grid.phase, 0, 0
				local air: BotDriver.Air? = nil
				while g < 2.5 do
					f += 1
					local gNext = grid.phase + f / grid.fps
					local wasGround = b.air == nil and air == nil
					local before = b.vel.Magnitude
					BotDriver.stepBody(b, a, g, gNext)
					if wasGround then
						fastest = math.max(fastest, before)
					end
					air = air or b.air
					g = gNext
					expect.truthy(
						b.pos.X * SIDE >= BotBrain.NET_CLEAR - 1e-6,
						`{name}: root {b.pos} at {g} crossed NET_CLEAR`
					)
				end
				expect.truthy(
					fastest >= Tune.get("Jump.RunSpeedThreshold"),
					`{name}: the approach ran at {fastest} (>= the running threshold)`
				)
				local arc = air :: BotDriver.Air
				expect.truthy(arc ~= nil, `{name}: it took off`)
				expect.vecNear(arc.hvel, Vector3.zero, 0, `{name}: straight-up arc`)
				expect.equal(arc.vy0, BotBrain.launchVy(0, false), `{name}: standing launch`)
				expect.truthy(
					string.find(log[1] or "", "takeoff 0.000 false false true", 1, true) ~= nil,
					`{name}: {log[1]}`
				)
			end
		end
	)

	test("T-104: a pre-dive toward the net is pinned at the net margin (never crosses; seed 8510)", function()
		for _, grid in GRIDS do
			local task: Task = {
				kind = "predive",
				goal = Vector3.new(2, STAND, 0),
				goalAt = 0,
				facing = Vector3.new(-1, 0, 0),
				diveAt = 0.1,
				diveDir = Vector3.new(-1, 0, 0),
			}
			local b = newBody(Vector3.new(2, STAND, 0))
			b.task = task
			local a = gameAdapter(b, 100, {})
			local g, f, dove = grid.phase, 0, false
			while g < 1.5 do
				f += 1
				local gNext = grid.phase + f / grid.fps
				BotDriver.stepBody(b, a, g, gNext)
				g = gNext
				dove = dove or b.dive ~= nil
				expect.truthy(
					b.pos.X * SIDE >= BotDriver.NET_MARGIN - 1e-6,
					`{grid.fps} fps + {grid.phase}: root {b.pos} at {g}`
				)
			end
			expect.truthy(dove, "it dove")
		end
	end)

	test("dive: the lunge starts at diveAt from the goal; the same root later, any fps / phase", function()
		local diveAt, sample = 0.3017, 0.45
		local dir = Vector3.new(0, 0, 1)
		local goal = Vector3.new(16, STAND, 0)
		for _, grid in GRIDS do
			local name = `{grid.fps} fps + {grid.phase}`
			local task: Task = {
				kind = "predive",
				goal = goal,
				goalAt = 0.25,
				facing = Vector3.new(-1, 0, 0),
				diveAt = diveAt,
				diveDir = dir,
			}
			local b, log, g = stepped(task, Vector3.new(20, STAND, 0), grid.fps, grid.phase, diveAt)
			local dive = b.dive :: BotDriver.Dive
			expect.near(dive.at, diveAt, 1e-9, `{name}: dive.at`)
			-- R-153: the dive starts over the goal at the lowered dive root (a diving player's root, 2.2 on the T062 rig)
			local low = Vector3.new(goal.X, 2.2, goal.Z)
			expect.near((dive.start - low).Magnitude, 0, 1e-4, `{name}: from the goal, lowered`)
			expect.equal(log[1], string.format("%.4f dove true", diveAt), name)
			expect.near(
				b.pos.Z,
				DiveMath.predictedRoot(goal, dir, g - diveAt).Z,
				1e-4,
				`{name}: on the lunge`
			)
			expect.near(b.pos.Y, 2.2, 1e-4, `{name}: R-153 lowered root on the start frame`)
			BotDriver.stepBody(b, gameAdapter(b, 100, {}), g, sample)
			expect.near(
				b.pos.Z,
				DiveMath.predictedRoot(goal, dir, sample - diveAt).Z,
				1e-4,
				`{name}: root at {sample}`
			)
			expect.near(b.pos.Y, 2.2, 1e-4, `{name}: R-153 mid-lunge root Y`)
			-- after the dive (lunge + recovery) the body stands again
			local done = diveAt + Tune.get("Dive.Duration") + Tune.get("Dive.Recovery") + 0.05
			BotDriver.stepBody(b, gameAdapter(b, 100, {}), sample, done)
			BotDriver.stepBody(b, gameAdapter(b, 100, {}), done, done + 1 / 60)
			expect.truthy(b.dive == nil, `{name}: dive over`)
			expect.near(b.pos.Y, STAND, 1e-9, `{name}: standing again after the recovery`)
		end
	end)

	-- R-157: a rally that ends mid-dive clears the task (BotService's rally-over) or makes the body passive (BotDebug);
	-- the dive plays out and the body stands up on the very frame it ends, then stays standing through atRest frames.
	test(
		"R-157: a dive whose task is cleared / made passive mid-lunge stands up the frame it ends, any fps",
		function()
			local diveAt = 0.3017
			local dir = Vector3.new(0, 0, 1)
			local goal = Vector3.new(16, STAND, 0)
			local ends = diveAt + Tune.get("Dive.Duration") + Tune.get("Dive.Recovery")
			for _, how in { "nil task", "passive" } do
				for _, grid in GRIDS do
					local name = `{how}, {grid.fps} fps + {grid.phase}`
					local task: Task = {
						kind = "predive",
						goal = goal,
						goalAt = 0.25,
						facing = Vector3.new(-1, 0, 0),
						diveAt = diveAt,
						diveDir = dir,
					}
					local b, _, g =
						stepped(task, Vector3.new(20, STAND, 0), grid.fps, grid.phase, diveAt + 0.1)
					expect.truthy(b.dive ~= nil, `{name}: diving`)
					expect.near(b.pos.Y, 2.2, 1e-4, `{name}: lowered mid-lunge`)
					if how == "nil task" then
						b.task = nil -- the rally is over
					else
						b.passive = true
					end
					local a = gameAdapter(b, 100, {})
					local dt = 1 / grid.fps
					local endedAt: number? = nil
					while g < ends + 2 do
						local gNext = g + dt
						local wasDiving = b.dive ~= nil
						BotDriver.stepBody(b, a, g, gNext)
						g = gNext
						if wasDiving and b.dive == nil then
							endedAt = g
							expect.equal(b.pos.Y, STAND, `{name}: standing on the frame the dive ends ({g})`)
						elseif b.dive == nil then
							expect.truthy(BotDriver.atRest(b), `{name}: at rest after the dive ({g})`)
							expect.equal(b.pos.Y, STAND, `{name}: still standing at {g}`)
						end
					end
					expect.truthy(
						endedAt ~= nil and (endedAt :: number) >= ends,
						`{name}: the dive ended after its recovery`
					)
				end
			end
		end
	)

	test(
		"R-157: one stepBody of a resting / just-dived / just-landed body = the full ground step (stands at STAND)",
		function()
			local base: Task = {
				kind = "base",
				goal = Vector3.new(18, STAND, 4),
				goalAt = 0,
				facing = Vector3.new(-1, 0, 0),
			}
			local cases = {
				{ name = "standing, no task", y = STAND, task = nil :: Task?, passive = false, rest = true },
				{ name = "standing on its base goal", y = STAND, task = base, passive = false, rest = true },
				{
					name = "just-ended dive, no task",
					y = 2.2,
					task = nil :: Task?,
					passive = false,
					rest = false,
				},
				{ name = "just-ended dive, passive", y = 2.2, task = base, passive = true, rest = false },
				{
					name = "just-ended dive on its base goal",
					y = 2.2,
					task = base,
					passive = false,
					rest = false,
				},
				{
					name = "landed air, no task",
					y = STAND,
					task = nil :: Task?,
					passive = false,
					rest = true,
				},
			}
			for _, c in cases do
				local b = newBody(Vector3.new(18, c.y, 4))
				b.task = c.task
				b.passive = c.passive
				expect.equal(BotDriver.atRest(b), c.rest, `{c.name}: atRest`)
				BotDriver.stepBody(b, gameAdapter(b, 100, {}), 1, 1 + DT)
				-- the full ground step with nothing to move toward: the same XZ, the standing root, no velocity
				expect.near((b.pos - Vector3.new(18, STAND, 4)).Magnitude, 0, 1e-9, `{c.name}: pos`)
				expect.near(b.vel.Magnitude, 0, 1e-9, `{c.name}: vel`)
				expect.truthy(BotDriver.atRest(b), `{c.name}: at rest afterwards`)
			end
		end
	)

	test(
		"press: from = pressAt and the buffer runs from it, any fps / phase; a late press starts at the frame start",
		function()
			local pressAt = 0.5009
			for _, grid in GRIDS do
				local name = `{grid.fps} fps + {grid.phase}`
				local task: Task = {
					kind = "receive",
					goal = Vector3.new(20, STAND, 0),
					goalAt = 0,
					facing = Vector3.new(-1, 0, 0),
					pressKind = "Receive",
					pressAt = pressAt,
				}
				local b, log = stepped(task, Vector3.new(20, STAND, 0), grid.fps, grid.phase, pressAt)
				local press = b.press :: BotDriver.Press
				expect.near(press.from, pressAt, 1e-9, `{name}: from`)
				expect.near(press.untilT, pressAt + Tune.get("Receive.BufferTime"), 1e-9, `{name}: until`)
				expect.equal(log[1], string.format("%.4f press Receive", pressAt), name)
			end
			local b = newBody(Vector3.new(20, STAND, 0))
			b.task = {
				kind = "receive",
				goal = Vector3.new(20, STAND, 0),
				goalAt = 0,
				facing = Vector3.new(-1, 0, 0),
				pressKind = "Receive",
				pressAt = 0.2,
			}
			BotDriver.stepBody(b, gameAdapter(b, 100, {}), 1, 1 + DT)
			expect.near((b.press :: BotDriver.Press).from, 1, 1e-12, "late: the frame start")
		end
	)

	test(
		"standing charge starts at its instant: the body walks until then and stands from then, any fps / phase",
		function()
			local walk = Tune.get("Movement.WalkSpeed")
			local chargeTime = Tune.get("Jump.ChargeTime")
			local jumpAt, charge = 0.6, 0.5
			local cs = jumpAt - charge * chargeTime
			for _, grid in GRIDS do
				local name = `{grid.fps} fps + {grid.phase}`
				local task: Task = {
					kind = "block",
					goal = Vector3.new(20, STAND, 30),
					goalAt = 5,
					facing = Vector3.new(-1, 0, 0),
					jumpAt = jumpAt,
					jumpCharge = charge,
				}
				local b = stepped(task, Vector3.new(20, STAND, 0), grid.fps, grid.phase, cs + 0.05)
				expect.near(b.chargeFrom :: number, cs, 1e-9, `{name}: chargeFrom`)
				expect.near(
					b.pos.Z,
					walk * (cs - grid.phase),
					1e-3,
					`{name}: walked until the charge started`
				)
			end
		end
	)

	test("sim touch: a press that starts inside the frame clamps the entry to its start", function()
		local sim = MatchSim.new({ fps = 60, teamSize = 1, seed = 1 })
		local b = sim.bots[1]
		local pos = Vector3.new(12 * b.side, STAND, 0)
		local facing = BotBrain.netFacing(b.side)
		b.pos, b.prevPos, b.facing = pos, pos, facing
		b.air, b.dive, b.blockHeld, b.passive = nil, nil, false, false
		local box = TouchMath.receiveBox(CFrame.lookAt(pos, pos + facing), 1)
		local g0 = 2
		sim.game = g0 + DT
		-- a ball crawling through the box centre: inside for the whole frame
		local traj =
			Trajectory.new(box.Position - Vector3.new(0, 0, 0.01), Vector3.new(0, 0, 0.6), g0, nil, 0.0001, 0)
		local ball = { traj = traj, plan = {}, kind = "Set", issuedAt = g0, version = 1, serve = false }
		local p0, p1 = Trajectory.positionAt(traj, g0), Trajectory.positionAt(traj, g0 + DT)
		local from = g0 + DT * 0.4
		b.press = { kind = "Receive", from = from, untilT = from + 0.2 }
		local kind, t = MatchSim.detect(sim, b, ball :: any, g0, g0 + DT, g0, p0, p1)
		expect.equal(kind, "Receive")
		expect.near(t :: number, from, 1e-9, "entry clamped to the press start")
		b.press = { kind = "Receive", from = g0 - DT, untilT = g0 + 0.2 }
		local _, t2 = MatchSim.detect(sim, b, ball :: any, g0, g0 + DT, g0, p0, p1)
		expect.near(t2 :: number, g0, 1e-9, "a press from an earlier frame: the entry is the frame start")
	end)

	-- T-092 slice 2: a bot mid-dive when a Stillpoint pick flies is passive, but its dive box is on the map
	-- (mapDefenders `dive`), touches the ball (detect) and counts for the map-vs-reality check (pickContacts).
	test(
		"T-092 slice 2: a passive diver's dive box is on the map, plays the pick and counts as a dive touch",
		function()
			local sim = MatchSim.new({ fps = 60, teamSize = 1, seed = 1 })
			local hitter, b = sim.bots[1], sim.bots[2]
			expect.truthy(hitter.team ~= b.team, "two teams")
			local g0 = 2
			local dir = Vector3.zAxis
			local start = Vector3.new(12 * b.side, STAND, -3)
			local pos = DiveMath.predictedRoot(start, dir, 0.05)
			b.pos, b.prevPos, b.facing = pos, pos, dir
			b.air, b.press, b.blockHeld, b.passive = nil, nil, false, true
			b.dive = { at = g0 - 0.05, dir = dir, start = start, used = false }
			sim.game = g0 + DT
			local defs, recs = MatchSim.mapDefenders(sim, hitter, g0)
			expect.equal(#defs, 1, "one opponent")
			local view = defs[1].dive
			expect.truthy(view ~= nil, "the map carries the dive")
			expect.near((view :: any).from, -0.05, 1e-9, "on the pick clock")
			expect.equal(recs[1].dive, b.dive, "the record keeps the bot's dive")
			expect.equal(recs[1].receive, false, "a diver has no receive box")
			expect.equal(
				StillpointMath.prepare(defs)[1].boxes[1].kind,
				"dive",
				"the map's box is the dive box"
			)
			-- a ball crawling through the dive box centre over the frame
			local centre = TouchMath.hitShape("Dive", CFrame.lookAt(pos, pos + dir), 1).cframe.Position
			local traj =
				Trajectory.new(centre - Vector3.new(0.01, 0, 0), Vector3.new(0.6, 0, 0), g0, nil, 0.0001, 0)
			local ball = { traj = traj, plan = {}, kind = "Spike", issuedAt = g0, version = 1, serve = false }
			local p0, p1 = Trajectory.positionAt(traj, g0), Trajectory.positionAt(traj, g0 + DT)
			local kind = MatchSim.detect(sim, b, ball :: any, g0, g0 + DT, g0, p0, p1)
			expect.equal(kind, "Dive", "the passive diver touches the pick")
			local pick: any = { touched = nil, version = 1, defenders = recs }
			MatchSim.pickContacts(sim, pick, ball :: any, g0, g0 + DT, g0)
			expect.equal(pick.touched, "dive", "the pick check sees the dive box")
			-- a dive that already touched: no box anywhere
			b.dive = { at = g0 - 0.05, dir = dir, start = start, used = true }
			local defs2, recs2 = MatchSim.mapDefenders(sim, hitter, g0)
			expect.equal(defs2[1].dive, nil, "a used dive isn't drawn")
			expect.equal(#StillpointMath.prepare(defs2), 0, "no box")
			expect.equal(MatchSim.detect(sim, b, ball :: any, g0, g0 + DT, g0, p0, p1), nil, "no touch")
			local pick2: any = { touched = nil, version = 1, defenders = recs2 }
			MatchSim.pickContacts(sim, pick2, ball :: any, g0, g0 + DT, g0)
			expect.equal(pick2.touched, nil, "no dive touch")
		end
	)

	-- T-209 (Q-150 / A-201; seeds 8504 / 8505 / 8506 / 8524 / 8547 at Bot.CommitMatch 2): a running block jump carried into
	-- the net wall. The body is stopped at Court.netClear() (BotDriver.airRoot, T-128), but the pick check's root flew the
	-- raw carry (up to ~0.9 stud across the net plane) and the map kept moving the root at its stored velocity. Here a
	-- blocker takes off 0.5 stud behind the wall at 20 studs/s toward the net, glides + leans to one side, and is pinned
	-- at the wall with its arc still pushing when the freeze comes. A fast ball is flown past each of the block box's six
	-- faces at the exact offset where the map's verdict flips (bisection to 1e-9 stud); on both sides of that edge the
	-- map's colour and the flown path pass Checks.pick with no block safety.
	local function wallGlideRun(gap: number, glide: boolean): ({ string }, { [string]: number })
		local fails = {}
		local sim = MatchSim.new({ fps = 60, teamSize = 1, seed = 1 })
		local hitter, b = sim.bots[1], sim.bots[2]
		local g0 = 2
		local clear = BotDriver.NET_MARGIN
		local facing = BotBrain.netFacing(b.side)
		local vy0 = BotBrain.launchVy(1, true)
		local air: BotDriver.Air = {
			t0 = g0 - 0.08,
			start = Vector3.new(b.side * (clear + gap), STAND, 2),
			hvel = Vector3.new(-b.side * 20, 0, 0),
			vy0 = vy0,
			landAt = BotBrain.airTime(vy0),
			block = true,
			spike = false,
			hold = Tune.get("Bot.AirInputDelay"),
			accel = Tune.get("Bot.AirAccel"),
		}
		if glide then
			BotDriver.steerAir(air, g0 - 0.02, 1, facing)
		end
		local flight = 0.25
		assert(air.landAt > 0.08 + flight, "the blocker is in the air for the whole pick flight")
		local root0 = BotDriver.airRoot(air, g0 - air.t0)
		local rawOff, rawVel = BotDriver.airCarry(air, g0 - air.t0)
		local facts = {
			rootX = root0.X * b.side, -- at the wall
			rawX = (air.start.X + rawOff.X) * b.side, -- the raw carry: across the net plane
			velX = -rawVel.X * b.side, -- still pushing toward the net
			lean = BotDriver.airLean(air, g0 - air.t0),
		}
		b.pos, b.prevPos, b.facing = root0, root0, facing
		b.air, b.dive, b.press, b.blockHeld, b.passive = air :: any, nil, nil, true, true
		sim.game = g0
		local defs, recs = MatchSim.mapDefenders(sim, hitter, g0)
		assert(#defs == 1 and defs[1].block and defs[1].motion, "the map sees one moving blocker")
		local prepared = StillpointMath.prepare(defs)
		-- the block box where the body really is 0.1 s into the flight
		local tHit = g0 + 0.1
		local rootHit = BotDriver.airRoot(air, tHit - air.t0)
		local shape = TouchMath.hitShape(
			"Block",
			CFrame.lookAt(rootHit, rootHit + facing),
			1,
			BotDriver.airLean(air, tHit - air.t0)
		)
		local cf = shape.cframe
		local v = Vector3.new(b.side * 120, -20, 15)
		local function path(offset: Vector3): Trajectory.Trajectory
			return Trajectory.new(cf.Position - v * (tHit - g0) + offset, v, g0, nil, 0.0001, 0)
		end
		local function verdict(offset: Vector3): string?
			return StillpointMath.pathCoveredByPrepared(
				path(offset),
				prepared,
				Config.Techniques.Stillpoint.PathSegments,
				flight
			)
		end
		if verdict(Vector3.zero) ~= "block" then
			return { `the map misses a ball through the real box centre (verdict {verdict(Vector3.zero)})` },
				facts
		end
		local axes = {
			{ "+right", cf.RightVector },
			{ "-right", -cf.RightVector },
			{ "+up", cf.UpVector },
			{ "-up", -cf.UpVector },
			{ "+look", cf.LookVector },
			{ "-look", -cf.LookVector },
		}
		for _, ax in axes do
			local name, n = ax[1] :: string, ax[2] :: Vector3
			local lo, hi = 0, 1
			while verdict(n * hi) ~= nil do
				lo, hi = hi, hi * 2
				assert(hi <= 128, `{name}: clear within 128 studs`)
			end
			while hi - lo > 1e-9 do
				local mid = (lo + hi) / 2
				if verdict(n * mid) then
					lo = mid
				else
					hi = mid
				end
			end
			for _, s in { lo, hi } do
				local traj = path(n * s)
				local kind = verdict(n * s)
				local ball =
					{ traj = traj, plan = {}, kind = "Spike", issuedAt = g0, version = 1, serve = false }
				local landPos = Trajectory.positionAt(traj, g0 + flight)
				local pick: any = {
					hitter = hitter.id,
					cell = Vector3.new(landPos.X, 0, landPos.Z),
					blue = kind ~= nil,
					reason = kind,
					version = 1,
					defenders = recs,
					touched = nil,
					nearest = nil,
					landed = false,
					done = false,
				}
				local t = g0
				while t < g0 + flight - 1e-12 do
					local bt = math.min(t + DT, g0 + flight)
					MatchSim.pickContacts(sim, pick, ball :: any, t, bt, t)
					t = bt
				end
				local why = MatchSim.Checks.pick(
					pick,
					if pick.touched then nil else landPos,
					if pick.touched then "touch" else "In",
					0
				)
				if why then
					table.insert(fails, `{name} {if s == lo then "blue" else "red"} side (offset {s}): {why}`)
				end
			end
		end
		return fails, facts
	end

	test(
		"T-209: a gliding blocker pinned at the net wall: at each block box face the map and the pick check agree",
		function()
			local fails, facts = wallGlideRun(0.5, true)
			-- the scene is the bug's: at the wall, the raw carry across the net plane, the arc still pushing, mid-glide
			expect.near(
				facts.rootX,
				BotDriver.NET_MARGIN,
				1e-6,
				"the body is pinned at the wall at the freeze"
			)
			expect.truthy(facts.rawX < -0.1, `the raw carry is across the net plane ({facts.rawX})`)
			expect.truthy(facts.velX > 5, `the arc still pushes toward the net ({facts.velX} studs/s)`)
			expect.equal(facts.lean, 1, "mid-glide: the lean is held")
			expect.equal(#fails, 0, table.concat(fails, "; "))
		end
	)

	-- Q-152 (found by T-209's probe, not fixed there: BotDriver.glideView is a lane B file): the same scene 2 studs
	-- behind the wall with the run released at take-off and no glide. The arc brakes from its release (hold / accel), but
	-- glideView hands the map a steer only for a glided arc, so the map keeps the stored velocity: all six faces disagree
	-- (blue picks miss by <= 0.1, red picks touch). T-218 (A-203): glideView reads the release as its steer list.
	-- Mutation (T-218): glideView's old `if not air.steer then return 0, nil end` -> this row fails (six faces).
	test(
		"Q-152: a released, never-glided block arc braking at the freeze: the map and the pick check agree",
		function()
			local fails, facts = wallGlideRun(2, false)
			expect.truthy(facts.rootX > BotDriver.NET_MARGIN + 0.5, "clear of the wall")
			expect.truthy(facts.velX > 5, "still braking at the freeze")
			expect.equal(#fails, 0, table.concat(fails, "; "))
		end
	)

	-- T-218 (A-203): the release alone goes through glideView's one loop: a freeze before it gives the entry still to
	-- come (at = hold - tau), one after it the target in force (at = 0); lean 0 (no glide); an arc with no release keeps
	-- (0, nil) (the plain motion); and the list the map brakes by is the one airCarry brakes by (Bot.AirAccel).
	test("T-218: glideView reads a released, never-glided arc as its release; no release -> nil", function()
		local accel = Tune.get("Bot.AirAccel")
		local air = {
			t0 = 10,
			start = Vector3.new(6, 3, 0),
			hvel = Vector3.new(-20, 0, 4),
			vy0 = 20,
			landAt = 0.8,
			block = true,
			spike = false,
			hold = 0.05,
			accel = accel,
		} :: any
		local lean, steer = BotDriver.glideView(air, 10.02)
		expect.equal(lean, 0, "no glide: upright")
		expect.truthy(steer ~= nil and #steer == 1, "before the release: one entry")
		local s = (steer :: any)[1]
		expect.near(s.at, 0.03, 1e-9, "at = hold - tau")
		expect.equal(s.target, Vector3.zero)
		local lean2, steer2 = BotDriver.glideView(air, 10.2)
		expect.equal(lean2, 0)
		expect.truthy(steer2 ~= nil and #steer2 == 1, "after the release: one entry")
		expect.equal((steer2 :: any)[1].at, 0)
		expect.equal((steer2 :: any)[1].target, Vector3.zero)
		expect.equal(air.steer, nil, "glideView doesn't write the arc")
		-- The map's motion from the freeze equals the driver's carry from the same tau, before and after the release.
		for _, tc in { 10.02, 10.2 } do
			local tau = tc - air.t0
			local off0, v0 = BotDriver.airCarry(air, tau)
			local _, st = BotDriver.glideView(air, tc)
			for _, dt in { 0.01, 0.1, 0.3 } do
				local off1 = BotDriver.airCarry(air, tau + dt)
				local mapOff = JumpMath.steer(v0, dt, st :: any, accel)
				expect.truthy(
					((off1 - off0) - mapOff).Magnitude < 1e-6,
					`tc {tc} dt {dt}: map {mapOff} vs carry {off1 - off0}`
				)
			end
		end
		local plain = table.clone(air)
		plain.hold = nil
		plain.accel = nil
		local lean3, steer3 = BotDriver.glideView(plain, 10.2)
		expect.equal(lean3, 0)
		expect.equal(steer3, nil, "no release: the plain motion")
	end)

	-- R-155 (C's Q-071 run, seed 8522 crn=1, pre-R-153 tree): a blue (receive) cell whose flown path missed the receive
	-- box by < 2e-5 stud. The map's finest pieces decide by the plain chord; the pick check flies 0.25-stud chords; the
	-- two agree only up to StillpointMath.EDGE_TOLERANCE at a box surface. Here a receiver's root is moved along each of
	-- its receive box's six face normals to the exact place where the map's verdict flips (bisection to 1e-10 stud),
	-- and on both sides of that edge the map's colour and the flown path pass Checks.pick.
	local function edgeRun(edge: number): { string }
		local saved = StillpointMath.EDGE_TOLERANCE
		StillpointMath.EDGE_TOLERANCE = edge
		local fails = {}
		local ok, err = pcall(function()
			local sim = MatchSim.new({ fps = 60, teamSize = 1, seed = 1 })
			local hitter, b = sim.bots[1], sim.bots[2]
			local g0 = 2
			local contact = Vector3.new(3 * hitter.side, 17, 0)
			local target = Vector3.new(14.5 * b.side, 0, 4.5)
			local traj, _, flight = TouchMath.buildSpikeTo(contact, target, 1, hitter.side, g0)
			assert(traj and flight, "a spike to the cell")
			local landPos = Trajectory.positionAt(traj, g0 + flight)
			local ball = { traj = traj, plan = {}, kind = "Spike", issuedAt = g0, version = 1, serve = false }
			-- the receiver stands where the path passes 3.5 studs up, facing the net
			local tMid = g0
			while Trajectory.positionAt(traj, tMid).Y > 3.5 do
				tMid += 1e-3
			end
			local q = Trajectory.positionAt(traj, tMid)
			local base = Vector3.new(q.X, STAND, q.Z)
			local facing = BotBrain.netFacing(b.side)
			b.facing, b.air, b.dive, b.press, b.blockHeld, b.passive = facing, nil, nil, nil, false, true
			sim.game = g0
			local function verdict(pos: Vector3): (string?, any)
				b.pos, b.prevPos = pos, pos
				local defs, recs = MatchSim.mapDefenders(sim, hitter, g0)
				local kind = StillpointMath.pathCoveredByPrepared(
					traj,
					StillpointMath.prepare(defs),
					Config.Techniques.Stillpoint.PathSegments,
					flight
				)
				return kind, recs
			end
			local shape = TouchMath.hitShape("Receive", CFrame.lookAt(base, base + facing), 1)
			local cf = shape.cframe
			local axes = {
				{ "+right", cf.RightVector },
				{ "-right", -cf.RightVector },
				{ "+up", cf.UpVector },
				{ "-up", -cf.UpVector },
				{ "+look", cf.LookVector },
				{ "-look", -cf.LookVector },
			}
			assert(verdict(base) == "receive", "the path runs through the box at the base root")
			for _, ax in axes do
				local name, n = ax[1] :: string, ax[2] :: Vector3
				local lo, hi = 0, 4
				while verdict(base + n * hi) ~= nil do
					lo, hi = hi, hi * 2
					assert(hi <= 64, `{name}: clear within 64 studs`)
				end
				while hi - lo > 1e-10 do
					local mid = (lo + hi) / 2
					if verdict(base + n * mid) then
						lo = mid
					else
						hi = mid
					end
				end
				for _, s in { lo, hi } do
					local kind, recs = verdict(base + n * s)
					local pick: any = {
						hitter = hitter.id,
						cell = target,
						blue = kind ~= nil,
						reason = kind,
						version = 1,
						defenders = recs,
						touched = nil,
						nearest = nil,
						landed = false,
						done = false,
					}
					local t = g0
					while t < g0 + flight - 1e-12 do
						local bt = math.min(t + DT, g0 + flight)
						MatchSim.pickContacts(sim, pick, ball :: any, t, bt, t)
						t = bt
					end
					local why = MatchSim.Checks.pick(
						pick,
						if pick.touched then nil else landPos,
						if pick.touched then "touch" else "In",
						0
					)
					if why then
						table.insert(fails, `{name} {if s == lo then "blue" else "red"} side: {why}`)
					end
				end
			end
		end)
		StillpointMath.EDGE_TOLERANCE = saved
		if not ok then
			error(err, 0)
		end
		return fails
	end

	test(
		"R-155: at each receive box face the map's verdict and the flown path agree within the edge tolerance",
		function()
			local fails = edgeRun(StillpointMath.EDGE_TOLERANCE)
			expect.equal(#fails, 0, table.concat(fails, "; "))
		end
	)

	test("R-155 mutation: with no edge tolerance a face edge disagrees (the seed 8522 case)", function()
		expect.truthy(#edgeRun(0) > 0, "the map's chord and the flown path disagree somewhere at the edge")
	end)

	-- R-117 (found by tools/stuck_detect, 60 x set: seeds 8513 / 8515): a hitter whose next ball was planned while it
	-- was in the air keeps its spent running attack task (a busy body keeps its task for a base). On landing the old
	-- run-up (running, runFrom passed) sprinted it on into the net, where it stood pinned until the next ball.
	test(
		"R-117: a landed hitter's spent run-up doesn't drive it into the net (Bot.RunUpEndsAtTakeoff)",
		function()
			local function run(switch: number): (Vector3, number)
				return Tune.withOverrides({ ["Bot.RunUpEndsAtTakeoff"] = switch }, function()
					-- side B hitter just landed 8 studs off the net, facing the net (-X), its attack task spent
					local b = newBody(Vector3.new(8, BotBrain.STANDING_Y, 25))
					b.facing = Vector3.new(-1, 0, 0)
					local g0 = 35.1
					b.task = {
						kind = "attack",
						goal = Vector3.new(18, BotBrain.STANDING_Y, 25), -- the run-up start
						goalAt = 33.9,
						facing = Vector3.new(-1, 0, 0),
						running = true,
						runFrom = 33.9,
						jumpAt = nil, -- taken off already
					}
					local a = gameAdapter(b, 100, {})
					local g = g0
					local pinned = 0
					for _ = 1, 60 do
						BotDriver.stepBody(b, a, g, g + DT)
						g += DT
						if math.abs(b.pos.X - SIDE * BotDriver.NET_MARGIN) < 1e-6 then
							pinned += 1
						end
					end
					return b.pos, pinned
				end)
			end
			local pos1, pinned1 = run(1)
			expect.equal(pinned1, 0, "switch 1: never pinned at the net")
			expect.truthy(pos1.X > 8 + 1, `switch 1: walks back toward the run-up start (x {pos1.X})`)
			local pos0, pinned0 = run(0)
			expect.truthy(pinned0 >= 30, `switch 0 (before): pinned at the net {pinned0} of 60 frames`)
			expect.near(pos0.X, SIDE * BotDriver.NET_MARGIN, 1e-6, "switch 0: stands at the net margin")
			-- the run-up before the take-off is unchanged: jumpAt ahead -> sprints along its facing
			Tune.withOverrides({ ["Bot.RunUpEndsAtTakeoff"] = 1 }, function()
				local b = newBody(Vector3.new(18, BotBrain.STANDING_Y, 25))
				b.facing = Vector3.new(-1, 0, 0)
				b.task = {
					kind = "attack",
					goal = Vector3.new(18, BotBrain.STANDING_Y, 25),
					goalAt = 10,
					facing = Vector3.new(-1, 0, 0),
					running = true,
					runFrom = 10,
					jumpAt = 10.5,
				}
				BotDriver.stepBody(b, gameAdapter(b, 100, {}), 10, 10 + DT)
				expect.near(
					b.vel.Magnitude,
					Tune.get("Movement.SprintSpeed"),
					1e-6,
					"run-up before the take-off"
				)
			end)
		end
	)

	-- R-137: after R-131 a running block takes off with hold = AirInputDelay; the take-off glide (from 0) used to land
	-- behind the release entry (from 1/60), so the list wasn't ascending and the lean started a frame late.
	test(
		"R-137: a running block's take-off glide leans from 0, the steer list ascends, the arc = the hold-nil arc",
		function()
			local facing = Vector3.new(-1, 0, 0)
			local vel = Vector3.new(-18.80, 0, 12.93)
			vel = vel.Unit * 22.8
			local b = newBody(Vector3.new(4, STAND, 3))
			b.vel = vel
			local air = BotDriver.takeOff(b, gameAdapter(b, 100, {}), 0, 0, false, true, false)
			expect.near(
				air.hold :: number,
				Tune.get("Bot.AirInputDelay"),
				1e-12,
				"running block: hold = AirInputDelay"
			)
			expect.truthy(BotDriver.steerAir(air, 0, 1, facing), "take-off glide side 1 taken")
			expect.equal(BotDriver.airLean(air, 0), 1, "lean from tau = 0")
			expect.equal(BotDriver.airLean(air, 0.5 / 60), 1, "lean inside the first frame")
			local steer = air.steer :: { BotDriver.AirSteer }
			for i = 2, #steer do
				expect.truthy(steer[i - 1].from <= steer[i].from, `steer ascending at {i}`)
			end
			expect.equal(steer[#steer].side, 1, "the glide is the last entry")
			-- the same take-off before R-131: hold nil, one-entry list
			local ref = table.clone(air)
			ref.hold, ref.accel, ref.steer = nil, nil, nil
			expect.truthy(BotDriver.steerAir(ref, 0, 1, facing), "reference glide")
			expect.equal(#(ref.steer :: { any }), 1, "reference: one entry")
			for _, tau in { 0.1, 0.3, air.landAt } do
				local got, want = BotDriver.airCarry(air, tau), BotDriver.airCarry(ref, tau)
				expect.near((got - want).Magnitude, 0, 1e-9, `airCarry at {tau}`)
			end
		end
	)

	test("R-137: a glide pressed mid-air after the release keeps both entries", function()
		local facing = Vector3.new(-1, 0, 0)
		local b = newBody(Vector3.new(4, STAND, 3))
		b.vel = Vector3.new(0, 0, 22.8)
		local air = BotDriver.takeOff(b, gameAdapter(b, 100, {}), 0, 0, false, true, false)
		local hold = air.hold :: number
		expect.truthy(BotDriver.steerAir(air, 0.2, -1, facing), "glide at 0.2")
		local steer = air.steer :: { BotDriver.AirSteer }
		expect.equal(#steer, 2, "release + glide")
		expect.near(steer[1].from, hold, 1e-12, "release kept first")
		expect.equal(steer[1].side, 0, "release side 0")
		expect.near(steer[2].from, 0.2, 1e-12, "glide second")
		expect.equal(BotDriver.airLean(air, 0.1), 0, "square before the glide")
		expect.equal(BotDriver.airLean(air, 0.2), -1, "lean from the press")
	end)

	test(
		"T-096 part 3 slice 2a + R-147 item 2: chargeStale table (no task / no take-off = stale; a retimed take-off carries)",
		function()
			local ct = Tune.get("Jump.ChargeTime")
			local function jt(jumpAt: number?, charge: number?): Task
				return {
					kind = "block",
					goal = Vector3.new(4, STAND, 0),
					goalAt = 1,
					facing = Vector3.new(-1, 0, 0),
					jumpAt = jumpAt,
					jumpCharge = charge,
				}
			end
			local cs = 1 - 0.5 * ct
			local rows: { { any } } = {
				{ "not charging", nil, nil, false },
				{ "not charging, jump task", nil, jt(1, 0.5), false },
				{ "no task (passive / cleared)", cs, nil, true },
				{ "task without a take-off", cs, jt(nil, nil), true },
				{ "own take-off, armed at its start", cs, jt(1, 0.5), false },
				{ "own take-off, armed late (frame start)", cs + 0.01, jt(1, 0.5), false },
				{ "a take-off whose charge starts earlier", cs, jt(1, 1), false },
				{ "retimed later: the held charge carries", cs, jt(1.2, 0.5), false },
				{ "charge 0 task, armed before its take-off: carries", cs, jt(1, 0), false },
				{ "charge 0 task, armed at its take-off", 1, jt(1, 0), false },
			}
			for _, r in rows do
				expect.equal(BotDriver.chargeStale(r[2], r[3], ct), r[4], r[1])
			end
		end
	)

	test(
		"T-096 part 3 slice 2a: a charge whose take-off is gone is released (seed 8538's passive blocker)",
		function()
			local ct = Tune.get("Jump.ChargeTime")
			local function charging(): (Body, BotDriver.Adapter, Log, number)
				local log: Log = {}
				local b = newBody(Vector3.new(4, STAND, 0))
				local a = gameAdapter(b, 100, log)
				local jumpAt = 1
				b.task = {
					kind = "block",
					goal = b.pos,
					goalAt = 0,
					facing = Vector3.new(-1, 0, 0),
					jumpAt = jumpAt,
					jumpCharge = 0.5,
				}
				local g = 0
				while g < jumpAt - 0.5 * ct + 2 * DT do
					BotDriver.stepBody(b, a, g, g + DT)
					g += DT
				end
				expect.truthy(b.chargeFrom ~= nil, "charging before the drop")
				return b, a, log, g
			end
			-- a Stillpoint pick: passive, task cleared (MatchSim's pick)
			local b, a, log, g = charging()
			b.passive, b.task = true, nil
			for _ = 1, math.ceil((ct + 0.2) / DT) do
				BotDriver.stepBody(b, a, g, g + DT)
				g += DT
				expect.equal(b.chargeFrom, nil, "passive: released on its next frame")
			end
			expect.equal(#log, 0, "no take-off")
			-- a non-jump task (the safety net: BotDriver.replan no longer gives one to a charging body, R-147 item 2)
			b, a, log, g = charging()
			b.task = {
				kind = "dig",
				goal = Vector3.new(6, STAND, 2),
				goalAt = g + 1,
				facing = Vector3.new(-1, 0, 0),
			}
			BotDriver.stepBody(b, a, g, g + DT)
			expect.equal(b.chargeFrom, nil, "non-jump task: released")
			expect.truthy(b.pos.Z > 0, "and the body moves to its new goal in the same frame")
			expect.equal(#log, 0, "no take-off")
			-- R-147 item 2: a retimed take-off keeps the charge already held (no re-arm, no release) and takes off at its
			-- new time with min(its charge, held / ChargeTime). T-253 B: held past ChargeTime (a player holding Space) the
			-- charge drains (JumpMath.chargeAt), so a retime 0.1 s into the drain takes off at the drained charge.
			local D = Tune.get("Jump.DrainTime")
			for _, case in { { 0.4, 0.5, "0.500" }, { 0.1, 1, "drain" } } do
				b, a, log, g = charging()
				local task = b.task :: Task
				local armed = b.chargeFrom :: number
				local newAt = if case[3] == "drain" then armed + ct + case[1] else g + case[1]
				if case[3] == "drain" then
					local c = BotDriver.heldCharge(1, newAt - armed, ct)
					expect.near(c, -1 + math.sqrt(4 - 3 * case[1] / D), 1e-6, "the drain's closed form")
					case[3] = string.format("%.3f", c)
				end
				task.jumpAt, task.jumpCharge = newAt, case[2]
				while g < newAt + DT do
					if b.air == nil then
						expect.near(
							b.chargeFrom :: number,
							armed,
							1e-12,
							`retimed +{case[1]}: the charge is held`
						)
					end
					BotDriver.stepBody(b, a, g, g + DT)
					g += DT
				end
				expect.equal(#log, 1, "one take-off")
				expect.truthy(
					string.find(log[1], "takeoff " .. case[3], 1, true) ~= nil,
					`retimed +{case[1]}: charge {case[3]}: {log[1]}`
				)
			end
			-- T-253 B: a retime past full + DrainTime is a hold drained to empty: cancelled (no take-off at it, the hold
			-- ends, counted), and the take-off still due starts a fresh press (a tap: charge 0)
			b, a, log, g = charging()
			local task = b.task :: Task
			local armed = b.chargeFrom :: number
			local newAt = armed + ct + D + 0.05
			task.jumpAt, task.jumpCharge = newAt, 1
			BotDriver.resetJumpRuleCounts()
			while g < newAt + 2 * DT do
				BotDriver.stepBody(b, a, g, g + DT)
				g += DT
			end
			expect.equal(BotDriver.jumpRuleCounts.cancelled, 1, "one cancelled hold")
			expect.equal(#log, 1, "one take-off (the fresh press)")
			expect.truthy(
				string.find(log[1], "takeoff 0.000", 1, true) ~= nil,
				`a tap after the cancel: {log[1]}`
			)
			-- the cancel frame itself takes nothing off: the fresh press flies from a later frame (mutant: a cancel
			-- that takes off as a tap at the drained instant)
			local air = b.air :: BotDriver.Air
			expect.truthy(
				air ~= nil and air.t0 > newAt + 1e-9,
				`fresh press after the cancel: t0 {air and air.t0} > {newAt}`
			)
		end
	)

	test(
		"T-253 B: heldCharge (fill, drain, cancel) and lockoutJumpAt (Jump.Lockout from the last take-off)",
		function()
			local ct, D, L = Tune.get("Jump.ChargeTime"), Tune.get("Jump.DrainTime"), Tune.get("Jump.Lockout")
			local c, drained, cancelled = BotDriver.heldCharge(1, ct, ct)
			expect.near(c, 1, 1e-6, "full at ChargeTime")
			expect.equal(drained, false, "not drained at full")
			c = BotDriver.heldCharge(0.5, ct / 4, ct)
			expect.near(c, 0.25, 1e-6, "the fill")
			c, drained = BotDriver.heldCharge(1, ct + D / 2, ct)
			expect.near(c, -1 + math.sqrt(2.5), 1e-6, "half the drain: 0.5811")
			expect.equal(drained, true, "drained")
			c = BotDriver.heldCharge(0.5, ct + D / 2, ct)
			expect.near(c, 0.5, 1e-9, "capped at the task's charge")
			for _, fps in { 30, 60, 144 } do
				local dt = 1 / fps
				for k = 1, 3 do
					local _, _, cBefore = BotDriver.heldCharge(1, ct + D - k * dt, ct)
					local _, _, cAfter = BotDriver.heldCharge(1, ct + D + (k - 1) * dt, ct)
					expect.equal(cBefore, false, `{fps} fps: {k} frames before empty: jumps`)
					expect.equal(cAfter, true, `{fps} fps: {k - 1} frames after empty: cancelled`)
					expect.near(
						BotDriver.lockoutJumpAt(5 + L - k * dt, 5),
						5 + L,
						1e-12,
						`{fps} fps: {k} frames inside: waits`
					)
					expect.near(
						BotDriver.lockoutJumpAt(5 + L + k * dt, 5),
						5 + L + k * dt,
						1e-12,
						`{fps} fps: after: as planned`
					)
				end
			end
			expect.equal(BotDriver.lockoutJumpAt(5, nil), 5, "no last take-off: as planned")
		end
	)

	test("T-253 B: a bot's second take-off within Jump.Lockout waits for it (counted)", function()
		local L = Tune.get("Jump.Lockout")
		local log: Log = {}
		local b = newBody(Vector3.new(4, STAND, 0))
		local a = gameAdapter(b, 100, log)
		b.task = {
			kind = "block",
			goal = b.pos,
			goalAt = 0,
			facing = Vector3.new(-1, 0, 0),
			jumpAt = 0.1,
			jumpCharge = 0,
		}
		local g = 0
		while b.air == nil do
			BotDriver.stepBody(b, a, g, g + DT)
			g += DT
		end
		local t0 = (b.air :: BotDriver.Air).t0
		while b.air ~= nil do
			BotDriver.stepBody(b, a, g, g + DT)
			g += DT
		end
		expect.truthy(g < t0 + L, `landed inside the lockout ({g - t0})`)
		BotDriver.resetJumpRuleCounts()
		b.task = {
			kind = "block",
			goal = b.pos,
			goalAt = 0,
			facing = Vector3.new(-1, 0, 0),
			jumpAt = g + DT,
			jumpCharge = 0,
		}
		while b.air == nil and g < t0 + L + 1 do
			BotDriver.stepBody(b, a, g, g + DT)
			g += DT
		end
		local air = b.air :: BotDriver.Air
		expect.truthy(air ~= nil, "jumps once the lockout is over")
		expect.near(air.t0, t0 + L, 1e-9, "at the lockout's end")
		expect.truthy(BotDriver.jumpRuleCounts.lockoutDelays >= 1, "counted")
	end)
end
