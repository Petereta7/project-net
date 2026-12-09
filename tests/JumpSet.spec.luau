--!strict
-- T-137 (human 10:0x PM PST Nov 30: "the bots should learn how to jump set, it allows for better setting positions").
--   * BotBrain.jumpSetPick: the candidate choice table (tight high pass -> jump; off the net / later or lower / more
--     drift / a lost set value or called tempo -> stand; the highest passing jump wins).
--   * BotBrain.jumpSetCandidates on built passes: a high pass has a jump per charge, the take-off puts the apex on the
--     set's press; a low pass / far move / no stamina / a pass over the net has none.
--   * assign on worlds captured from a 6v6 match (seed 8402, difficulty 1) at Bot.SetByTempo 0 and 1: Bot.JumpSet 0 =
--     the captured plan field by field; with 1, the same pass moved tight (3.5 studs toward the net) is jump set, a
--     jump set task is consistent (spot, charge, goal before the charge, press at the apex) and its tempo set passes the
--     hitter's point within 0.5 studs from the jumping contact; a low pass, a far setter, a tired setter, a human
--     setter stand.
--   * BotDriver: the jump set's Set contact is at the jump's apex +- one frame at 30 / 60 / 144 fps, the ball inside the
--     set box there, a standing take-off (no carry) at the planned charge.
--   * MatchSim: a short flag-1 match jump sets, from higher contacts, with no invariant failure.

local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local MatchLog = require("../src/shared/MatchLog")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

type Task = BotBrain.Task
type Body = BotDriver.Body

local STAND = BotBrain.STANDING_Y
local SPOT_EPS = 0.5

local function deepCopy(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in v do
		out[k] = deepCopy(x)
	end
	return setmetatable(out, getmetatable(v))
end

local function never(_: number): boolean
	return false
end

-- Field-by-field equality of two task maps (Vector3 by value; nested tables skipped).
local function sameTasks(a: { [number]: any }, b: { [number]: any }, what: string)
	for id, t in a do
		local u = b[id]
		expect.truthy(u ~= nil, `{what}: bot {id} has a task in both`)
		for k, x in t do
			if type(x) ~= "table" then
				expect.truthy(x == u[k], `{what}: bot {id} {k} {x} vs {u[k]}`)
			end
		end
	end
	for id in b do
		expect.truthy(a[id] ~= nil, `{what}: bot {id} has a task in both`)
	end
end

-- A pass from (side x 30, 4, z0) that falls through the standing set box's centre at `land` (side-relative X, Z) `T`
-- s after `now` (no drag; Config gravity).
local function pass(side: number, landX: number, landZ: number, T: number, now: number): Trajectory.Trajectory
	local g = Config.Ball.Gravity
	local p0 = Vector3.new(side * 30, 4, 0)
	local land = Vector3.new(side * landX, STAND + Tune.get("Set.BoxUp"), landZ)
	local d = land - p0
	local v0 = Vector3.new(d.X / T, (d.Y + 0.5 * g * T * T) / T, d.Z / T)
	return Trajectory.new(p0, v0, now)
end

local function setterView(side: number, pos: Vector3, stamina: number): BotBrain.BotView
	return {
		id = 7,
		team = if side > 0 then "B" else "A",
		side = side,
		pos = pos,
		facing = BotBrain.netFacing(side),
		airborne = false,
		busy = false,
		stamina = stamina,
		role = "setter",
		slot = 1,
	}
end

local function worldOf(traj: Trajectory.Trajectory, bots: { BotBrain.BotView }): BotBrain.World
	return {
		now = traj.t0,
		dt = 1 / 60,
		traj = traj,
		plan = nil :: any,
		kind = "Receive",
		toucher = nil,
		rally = {
			possession = bots[1].team,
			touches = 1,
			lastToucher = nil,
			lastWasBlock = false,
			servingTeam = "A",
			serveLive = false,
		},
		bots = bots,
		oneVsOne = false,
		rng = BotBrain.rng(1),
		difficulty = 1,
	}
end

local function candidatesFor(
	side: number,
	traj: Trajectory.Trajectory,
	setterPos: Vector3,
	stamina: number,
	lead: number?
): { BotBrain.JumpSetCandidate }
	local s = setterView(side, setterPos, stamina)
	local w = worldOf(traj, { s })
	w.now -= lead or 0 -- `lead` s of warning before the pass leaves (a low pass with time to get there)
	return BotBrain.jumpSetCandidates(w, s, traj, traj.t0 + 10, side)
end

-- Worlds captured from one 6v6 match (seed 8402, difficulty 1) at Bot.SetByTempo `flag` and Bot.JumpSet 0: every assign call whose
-- tasks hold a bot's set (touch 2), the world deep-copied before the plan.
type Captured = { team: string, w: BotBrain.World, tasks: { [number]: Task }, setter: number }
-- T-225: keyed by the flag and the live set (a SetT155 row captures on the set before T-225, the others on today's);
-- T-229: and by the seed and the live spike (a SpikePre226 row captures on the spike before T-226, its twin on today's)
-- T-234: and by the jump float and the charge times (a ChargePre234 row captures on 0.4 / 0.35 s)
-- T-244 batch report, slice 7: and by the HitPre244 values (box, jump charge, buffers). The pinned flag-1 row differs from
-- its twin in the set keys too today, so no row reused the other's capture; the key just no longer depends on that.
local cache: { [string]: { Captured } } = {}
local function cacheKey(flag: number, seed: number): string
	return `{flag}|{seed}|{Tune.get("Set.MaxSpeed")}|{Tune.get("Set.MaxSpeedLevel")}|{Tune.get(
		"Set.MaxSpeedMid"
	)}|{Tune.get("Set.LiftMid")}|{Tune.get("Set.Lift")}|{Tune.get("Set.TopLook")}|{Tune.get("Set.LiftTop")}|{Tune.get(
		"Set.BoxUp"
	)}|{Tune.get("Set.BoxSize.Height")}|{Tune.get("Set.BoxSize.Depth")}|{Tune.get("Spike.MaxSpeed")}|{Tune.get(
		"BallFeel.Spike.Spin"
	)}|{Tune.get("BallFeel.Spike.Drag")}|{Tune.get("Jump.FloatTime")}|{Tune.get("Jump.FloatGravityCut")}|{Tune.get(
		"Jump.RunFloatGravityCut"
	)}|{Tune.get("Spike.ChargeTime")}|{Tune.get("Set.ChargeTime")}|{Tune.get("Receive.ChargeTime")}|{Tune.get(
		"Jump.ChargeTime"
	)}|{Tune.get("Receive.BoxForward")}|{Tune.get("Receive.BoxUp")}|{Tune.get("Receive.BoxSize.Thickness")}|{Tune.get(
		"Receive.BufferTime"
	)}|{Tune.get("Set.BufferTime")}|{Tune.get("Spike.BufferTime")}|{BotBrain.motion.stanceSpeed(100)}`
end
local function capture(flag: number, seed: number?): { Captured }
	local sd = seed or 8402
	local hit = cache[cacheKey(flag, sd)]
	if hit then
		return hit
	end
	local out: { Captured } = {}
	local assign = BotBrain.assign
	BotBrain.assign = function(w: any, team: any, ready: any): any
		local copy = deepCopy(w)
		local tasks = assign(w, team, ready)
		for id, t in tasks do
			if t.kind == "set" and t.pressKind == "Set" then
				table.insert(out, { team = team, w = copy, tasks = deepCopy(tasks), setter = id })
			end
		end
		return tasks
	end :: any
	local ok, err = pcall(function()
		-- JumpSet pinned to 0: the captured plans are the standing-set baseline (default 1 since 11:22 PM Nov 30)
		Tune.withOverrides({ ["Bot.SetByTempo"] = flag, ["Bot.JumpSet"] = 0 }, function()
			MatchRecord.record({ fps = 60, teamSize = 6, seed = sd, difficulty = 1 }, 12, "t")
		end)
	end)
	BotBrain.assign = assign
	if not ok then
		error(err, 0)
	end
	cache[cacheKey(flag, sd)] = out
	return out
end

local function viewOf(w: BotBrain.World, id: number): BotBrain.BotView
	for _, b in w.bots do
		if b.id == id then
			return b
		end
	end
	error(`no view {id}`)
end

-- Captured world `c` with its pass moved `dx` studs toward the net (a tight pass) and its height scaled by `hs` about
-- the receive contact (hs < 1 = a lower pass).
local function reshaped(c: Captured, dx: number, hs: number): BotBrain.World
	local w = deepCopy(c.w) :: BotBrain.World
	local side = viewOf(w, c.setter).side
	local tr = w.traj
	local p0 = tr.p0 - Vector3.new(side * dx, 0, 0)
	local v0 = Vector3.new(tr.v0.X, tr.v0.Y * math.sqrt(hs), tr.v0.Z)
	w.traj = Trajectory.new(p0, v0, tr.t0, tr.curves, tr.gravity, tr.drag)
	return w
end

local function flatDist(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function jumpOn(fn: () -> (), byTempo: number?)
	Tune.withOverrides({ ["Bot.JumpSet"] = 1, ["Bot.SetByTempo"] = byTempo or Config.Bot.SetByTempo }, fn)
end

-- The set a jump set task presses: the server's own set at its contact, the press at the jump's apex (the ball is
-- already in the jumping box then: the driver row), at the power the setter's stamina gives there.
local function jumpSetMiss(w: BotBrain.World, setter: BotBrain.BotView, task: Task): number?
	if task.tempo == nil then
		return nil
	end
	local tc = task.pressAt :: number
	local power = BotBrain.setPower(setter, tc)
	local aim = task.aim :: Vector3
	local set = TouchMath.buildSet(w.traj, tc, aim, aim, false, power, task.setCharge)
	local target = task.setTarget :: Vector3
	return (Trajectory.positionAt(set, tc + (task.setFlight :: number)) - target).Magnitude
end

-- A body + recording adapter shaped like BotService's (BotDriver.spec's gameAdapter).
local function newBody(pos: Vector3, side: number): Body
	return {
		pos = pos,
		prevPos = pos,
		vel = Vector3.zero,
		facing = BotBrain.netFacing(side),
		side = side,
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

type Log = { takeoff: BotDriver.Takeoff?, takeoffAt: number? }
local function adapter(log: Log): BotDriver.Adapter
	return {
		staminaValue = function(): number
			return 100
		end,
		stamina = function(_dt: number, _g: number, _sprinting: boolean) end,
		jumpCharge = function(charge: number, _g: number): number
			return charge
		end,
		diveAllowed = function(_g: number): boolean
			return true
		end,
		takeoff = function(g: number, info: BotDriver.Takeoff)
			log.takeoff, log.takeoffAt = info, g
		end,
		landed = function() end,
		grounded = function() end,
		dove = function() end,
		toss = function() end,
		pressAllowed = function(_task: Task, _kind: string, _g: number): boolean
			return true
		end,
		pressed = function() end,
		pressExpired = function() end,
		finish = function() end,
	}
end

-- T-129: the assign row on the set worlds captured from one 6v6 match at `seed` (12 rallies, JumpSet 0). T-229: the pinned
-- row runs seed 8402 on the spike before T-226; its live-ball twin runs a seed found on today's Config (see the twin).
local function assignRow(flag: number, seed: number)
	local caps = capture(flag, seed)
	expect.truthy(#caps >= 10, `captured set worlds {#caps}`)
	local jumped, tight, worst, standJumps, tempos = 0, 0, 0, 0, 0
	-- T-129: the claim is about a setter waiting at its spot. With the 21-stud dive the 12 captured rallies run
	-- longer, so most captured passes are dive pops and transition balls with the setter out of place
	-- (jumpSetCandidates turns those down on "move", as before); count the waiting setter's passes on their own.
	local waitJumped, waiting = 0, 0
	local lowNone, lowCand = 0, 0 -- T-236 part B: low passes with no jump candidate / with one
	for i, c in caps do
		-- flag 0: the plan is the captured one
		Tune.withOverrides({ ["Bot.SetByTempo"] = flag, ["Bot.JumpSet"] = 0 }, function()
			sameTasks(BotBrain.assign(deepCopy(c.w), c.team, never), c.tasks, `{i} JumpSet 0`)
		end)
		local setter = viewOf(c.w, c.setter)
		jumpOn(function()
			-- the captured (good) pass
			local tk = BotBrain.assign(deepCopy(c.w), c.team, never)
			if tk[c.setter] and tk[c.setter].jumpSet then
				standJumps += 1
			end
			-- the same pass 3.5 studs tighter
			local wt = reshaped(c, 3.5, 1)
			local tasks = BotBrain.assign(deepCopy(wt), c.team, never)
			local t = tasks[c.setter]
			if t and t.kind == "set" then
				tight += 1
				local wv = viewOf(wt, c.setter)
				local atSpot = flatDist(wv.pos, BotTeam.setterTarget(wv.side)) <= 2
				if atSpot then
					waiting += 1
					if t.jumpSet then
						waitJumped += 1
					end
				end
				if t.jumpSet then
					jumped += 1
					local ch = t.jumpCharge :: number
					expect.truthy(ch == 0 or ch == 0.5 or ch == 1, `charge {ch}`)
					expect.truthy(t.running == false, "standing jump")
					local vy0 = BotBrain.launchVy(ch, false)
					local jumpAt = t.jumpAt :: number
					expect.near(
						t.pressAt :: number,
						jumpAt + BotBrain.apexTime(vy0),
						1e-9,
						"press at the apex"
					)
					expect.near(t.goal.Y, BotBrain.STANDING_Y, 1e-9, "a standing spot")
					local ball = Trajectory.positionAt(wt.traj, (t.pressAt :: number) + 0.03)
					expect.near(t.goal.X, ball.X, 1e-4, "under the ball")
					expect.near(t.goal.Z, ball.Z, 1e-4, "under the ball")
					expect.truthy(
						t.goalAt <= jumpAt - ch * Tune.get("Jump.ChargeTime") - 0.05 + 1e-9,
						"on the spot before the charge"
					)
					local miss = jumpSetMiss(wt, setter, t)
					if miss then
						tempos += 1
						worst = math.max(worst, miss)
						expect.truthy(miss <= SPOT_EPS, `{i}: tempo set from the jump misses {miss}`)
					end
					-- the other limits: each one stands
					local function stands(w: BotBrain.World, what: string)
						local u = BotBrain.assign(w, c.team, never)[c.setter]
						expect.truthy(u == nil or not u.jumpSet, `{i}: {what} stands`)
					end
					local tired = deepCopy(wt)
					viewOf(tired, c.setter).stamina = Tune.get("Bot.JumpSetReserve")
						+ BotBrain.jumpSetCost(0)
						- 1
					stands(tired, "tired")
					local far = deepCopy(wt)
					local v = viewOf(far, c.setter)
					v.pos = v.pos + Vector3.new(0, 0, if v.pos.Z > 0 then -14 else 14)
					stands(far, "far")
					local human = deepCopy(wt)
					viewOf(human, c.setter).human = true
					stands(human, "human")
					-- the low-pass limit (jumpSetCandidates: a pass too low for a jump has none): a low pass with no jump
					-- candidate stands. T-236 part B: a low pass that still drops through the charge-0 jump's box is a
					-- candidate, and a full-power Quick from it can keep the choice's value (world 15 of the live twin), so
					-- such a pass may jump set; it is counted, not asserted
					local low = reshaped(c, 3.5, 0.3)
					local lv = viewOf(low, c.setter)
					if #BotBrain.jumpSetCandidates(low, lv, low.traj, low.now + 3, lv.side) == 0 then
						lowNone += 1
						stands(low, "low")
					else
						lowCand += 1
					end
				end
			end
		end, flag)
	end
	print(
		string.format(
			"  [JumpSet] SetByTempo %d: %d worlds, good pass jump sets %d; tight pass %d jump / %d sets (setter at its spot: %d / %d); worst tempo miss %.4f (%d tempo sets)",
			flag,
			#caps,
			standJumps,
			jumped,
			tight,
			waitJumped,
			waiting,
			worst,
			tempos
		)
	)
	print(`  [JumpSet] low passes: {lowNone} with no jump candidate (stand), {lowCand} with one`)
	expect.truthy(lowNone >= math.ceil(jumped / 2), `the low-pass limit is exercised ({lowNone} of {jumped})`)
	expect.truthy(jumped > 0, `tight passes jump set: {jumped} of {tight}`)
	expect.truthy(
		-- T-235: 2/3 (was 0.75): the whole-jump float puts the apex later, so a setter waiting at its spot has less room
		-- to jump set a tight pass (flag 1: 10 of 15 after, 10 of 12 before on that commit's recaptured worlds)
		waiting >= 8 and waitJumped >= math.ceil(waiting * 2 / 3),
		`tight passes to a setter at its spot jump set: {waitJumped} of {waiting}`
	)
	if flag == 1 then
		expect.truthy(tempos > 0, "tempo sets from a jump checked")
	end
end

return function(test)
	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a running bot sprinting through its
	-- charge, RUNUP of run-up; tests/RunPreSlow): the slowed run-up takes off earlier and slower and lands shorter,
	-- so these seeds / scenes play differently. T-253 B report slice 2: the live twin is the flag-1 "(live ball)" row below
	-- (seed 8402), which carries no pin, so it already runs on the slowed run-up.
	test = require("./RunPreSlow")(test, {
		"assign (Bot.SetByTempo 1): JumpSet 0 = the captured plan; a tight pass is jump set",
	})
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244). Slice 7: its live twin is the flag-1 (live ball) row below, unpinned, so it runs on
	-- today's box (Dec 8, 8402: 22 worlds, tight pass 11 jump / 21 sets, setter at its spot 11 / 11, 11 tempo sets, worst
	-- miss 0.0000; low passes 8 stand / 3 with a candidate); its mutant is the T-229 jumpSetPick row.
	test = require("./HitPre244")(test, {
		"assign (Bot.SetByTempo 1): JumpSet 0 = the captured plan; a tight pass is jump set",
	})
	-- T-227: scenes built on the pre-T-227 pass (ArcHeight 16, 52.9 / 16.3); the taller fitted pass changes the play
	-- (set options, timing, seeds), not the logic these rows check (tests/ReceivePre227)
	test = require("./ReceivePre227")(test, {
		"assign (Bot.SetByTempo 0): JumpSet 0 = the captured plan; a tight pass is jump set",
		"assign (Bot.SetByTempo 1): JumpSet 0 = the captured plan; a tight pass is jump set",
	})
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	test = require("./SpikePre226")(test, {
		"assign (Bot.SetByTempo 1): JumpSet 0 = the captured plan; a tight pass is jump set",
		"MatchSim: a flag-1 match jump sets from higher contacts, no invariant failure",
	})
	-- T-241: scenes found on the T-235 jump (one shared float); live twins with T-234's re-pin pass after T-242 (tests/JumpPre241)
	test = require("./JumpPre241")(test, {
		"assign (Bot.SetByTempo 1): JumpSet 0 = the captured plan; a tight pass is jump set",
	})
	-- T-242 refit: the flag-1 scene was found on the set before the refit (live twin with T-234's re-pin pass;
	-- tests/SetPre242R)
	test = require("./SetPre242R")(test, {
		"assign (Bot.SetByTempo 1): JumpSet 0 = the captured plan; a tight pass is jump set",
	})
	-- T-225: the flag-0 row keeps the set before T-225 (box + speeds; its captured scenes were built on it)
	test = require("./SetT155")(test, {
		"assign (Bot.SetByTempo 0): JumpSet 0 = the captured plan; a tight pass is jump set",
	})
	test("jumpSetPick: the candidate choice table", function()
		local dummy = {} :: any
		local stand: BotBrain.SetPick = { t = 1.0, y = 4.6, drift = 4, value = 0.2, passOff = 4 }
		local function jump(over: { [string]: any }): BotBrain.SetPick
			local j: any = { t = 0.8, y = 14.6, drift = 1.5, value = 0.2, passOff = 4, jump = dummy }
			for k, v in over do
				j[k] = v
			end
			return j
		end
		local function pick(s: BotBrain.SetPick, js: { BotBrain.SetPick }): string
			local p = BotBrain.jumpSetPick(s, js)
			return if p == s then "stand" else `jump {p.y}`
		end
		local maxOff = Tune.get("Bot.JumpSetMaxPassOff")
		local slack = Tune.get("Bot.JumpSetDriftSlack")
		local rows: { { any } } = {
			{ "tight high pass", stand, { jump({}) }, "jump 14.6" },
			{ "low pass / far move / no stamina: no candidate", stand, {}, "stand" },
			{ "the highest passing jump", stand, { jump({ y = 11.6 }), jump({ y = 14.6 }) }, "jump 14.6" },
			{
				"the highest one fails, a lower one passes",
				stand,
				{ jump({ y = 14.6, drift = 9 }), jump({ y = 11.6 }) },
				"jump 11.6",
			},
			{
				"off the net (pass off = the max)",
				{ t = 1, y = 4.6, drift = 4, value = 0.2, passOff = maxOff },
				{ jump({}) },
				"stand",
			},
			{
				"just inside the max",
				{ t = 1, y = 4.6, drift = 4, value = 0.2, passOff = maxOff - 0.01 },
				{ jump({}) },
				"jump 14.6",
			},
			{ "drift over the slack", stand, { jump({ drift = 4 + slack + 0.01 }) }, "stand" },
			{ "drift at the slack", stand, { jump({ drift = 4 + slack }) }, "jump 14.6" },
			{ "a lower set value", stand, { jump({ value = 0.19 }) }, "stand" },
			{ "no set from the jump", stand, { jump({ value = false }) }, "stand" },
			{
				"no set standing either",
				{ t = 1, y = 4.6, drift = 4, passOff = 4 },
				{ jump({ value = false }) },
				"jump 14.6",
			},
			{
				"a slower called tempo",
				{ t = 1, y = 4.6, drift = 4, value = 102, passOff = 4 },
				{ jump({ value = 101 }) },
				"stand",
			},
			{
				"the called tempo kept",
				{ t = 1, y = 4.6, drift = 4, value = 102, passOff = 4 },
				{ jump({ value = 102 }) },
				"jump 14.6",
			},
			{ "later", stand, { jump({ t = 1.0 }) }, "stand" },
			{ "lower", stand, { jump({ y = 4.6 }) }, "stand" },
			{ "not a jump", stand, { jump({ jump = false }) :: any }, "stand" },
		}
		for _, r in rows do
			local js = r[3]
			for _, j in js do -- false = the field is absent
				if (j :: any).jump == false then
					(j :: any).jump = nil
				end
				if (j :: any).value == false then
					(j :: any).value = nil
				end
			end
			expect.equal(pick(r[2], js), r[4], r[1])
		end
	end)

	test(
		"jumpSetCandidates: a high pass has a jump per charge at the apex; low / far / tired / over the net none",
		function()
			local ct = Tune.get("Jump.ChargeTime")
			for _, side in { -1, 1 } do
				local traj = pass(side, 6, 2, 1.6, 10)
				local cs = candidatesFor(side, traj, Vector3.new(side * 6, STAND, 0), 100)
				expect.equal(#cs, 3, `{side}: every charge`)
				local lastY = math.huge
				for _, c in cs do
					local ta = BotBrain.apexTime(c.vy0)
					local apexY = STAND + BotBrain.rise(c.vy0, ta) + Tune.get("Set.BoxUp")
					expect.near(c.p.Y, apexY, 1e-3, "the ball at the jumping box centre")
					expect.vecNear(c.p, Trajectory.positionAt(traj, c.t), 1e-4, "on the pass")
					expect.truthy(Trajectory.velocityAt(traj, c.t).Y < 0, "falling")
					expect.near(c.jumpAt + ta, c.t - 0.03, 1e-9, "apex at the press")
					expect.near(c.chargeFrom, c.jumpAt - c.charge * ct, 1e-9, "charge start")
					expect.near(c.spot.X, c.p.X, 1e-9, "under the ball")
					expect.near(c.spot.Z, c.p.Z, 1e-9, "under the ball")
					expect.near(c.spot.Y, STAND, 1e-9, "standing root")
					expect.near(c.cost, BotBrain.jumpSetCost(c.charge), 1e-9, "cost")
					expect.truthy(c.p.Y < lastY, "highest contact first")
					lastY = c.p.Y
				end
				-- a low pass: apex below a tap jump's box centre
				local low = pass(side, 6, 2, 0.8, 10)
				local apex = Trajectory.positionAt(low, Trajectory.apexTime(low)).Y
				expect.truthy(apex < STAND + 7 + Tune.get("Set.BoxUp"), `low pass apex {apex}`)
				expect.equal(
					#candidatesFor(side, low, Vector3.new(side * 6, STAND, 0), 100, 2),
					0,
					"low pass"
				)
				-- a far setter: more than Bot.JumpSetMaxMove from every spot
				expect.equal(#candidatesFor(side, traj, Vector3.new(side * 6, STAND, 16), 100), 0, "far move")
				-- stamina: the jump + charge + set must leave Bot.JumpSetReserve
				local reserve = Tune.get("Bot.JumpSetReserve")
				local tap = BotBrain.jumpSetCost(0)
				expect.equal(
					#candidatesFor(side, traj, Vector3.new(side * 6, STAND, 0), reserve + tap - 0.01),
					0,
					"tired"
				)
				local only = candidatesFor(side, traj, Vector3.new(side * 6, STAND, 0), reserve + tap)
				expect.equal(#only, 1, "a tap jump only")
				expect.equal(only[1].charge, 0, "a tap jump only")
				-- a pass going over the net: jump sets only while it is still on our side (body clear of the net wall), none
				-- once it is over at every jumping height
				local over = pass(side, -4, 2, 1.6, 10)
				for _, c in candidatesFor(side, over, Vector3.new(side * 2, STAND, 0), 100) do
					expect.truthy(c.spot.X * side >= BotBrain.NET_CLEAR, `going over: {c.spot.X} on our side`)
				end
				local gone = pass(side, -20, 2, 1.6, 10)
				expect.equal(
					#candidatesFor(side, gone, Vector3.new(side * 2, STAND, 0), 100),
					0,
					"over the net"
				)
				-- no time: the reaction alone eats the take-off
				local late = pass(side, 6, 2, 0.6, 10)
				expect.equal(#candidatesFor(side, late, Vector3.new(side * 6, STAND, 0), 100), 0, "no time")
			end
		end
	)

	for _, flag in { 0, 1 } do
		test(
			`assign (Bot.SetByTempo {flag}): JumpSet 0 = the captured plan; a tight pass is jump set`,
			function()
				assignRow(flag, 8402)
			end
		)
	end
	-- T-229 live twin of the flag-1 row: it passes on the T-226 spike as is (seed 8402, 12 rallies: 17 worlds, tight pass
	-- 12 jump / 17 sets, setter at its spot 12 / 12, 12 tempo sets, worst miss 0.0000). T-234 re-pin pass (today's Config:
	-- charge 0.57, the T-241 jump, the T-242 set / receive; hash 1cb2ec23): passes as is on 8402 (20 worlds, tight pass 12 jump
	-- / 18 sets, setter at its spot 12 / 12, 12 tempo sets, worst miss 0.0000); its ChargePre234 / SetPre242 pins are gone.
	test(
		"assign (Bot.SetByTempo 1): JumpSet 0 = the captured plan; a tight pass is jump set (live ball)",
		function()
			assignRow(1, 8402)
		end,
		{ slow = true }
	)
	-- T-229 mutant: BotBrain.jumpSetPick always picks the standing set -> no tight pass is jump set, the twin fails.
	test("T-229 mutation: jumpSetPick always standing fails the flag-1 assign row (live ball)", function()
		local pick = BotBrain.jumpSetPick
		BotBrain.jumpSetPick = function(
			stand: BotBrain.SetPick,
			_jumps: { BotBrain.SetPick },
			_why: any
		): BotBrain.SetPick
			return stand
		end :: any
		local ok = pcall(assignRow, 1, 8402)
		BotBrain.jumpSetPick = pick
		expect.equal(ok, false, "the flag-1 assign row fails with no jump set picked")
	end, { slow = true })

	test(
		"BotDriver: the jump set's contact is at the apex +- one frame (30 / 60 / 144 fps), standing take-off",
		function()
			for _, fps in { 30, 60, 144 } do
				for _, side in { -1, 1 } do
					local traj = pass(side, 6, 2, 1.6, 10)
					local start = Vector3.new(side * 6, STAND, 0)
					for _, c in candidatesFor(side, traj, start, 100) do
						local dt = 1 / fps
						local task: Task = {
							kind = "set",
							goal = Vector3.zero,
							goalAt = c.t - 0.1,
							facing = BotBrain.netFacing(side),
							pressKind = "Set",
							pressAt = c.t - 0.03,
							aim = BotBrain.netFacing(side),
						}
						BotBrain.jumpSetTask(task, c)
						local b = newBody(start, side)
						b.task = task
						local log: Log = {}
						local a = adapter(log)
						local g = traj.t0
						local contact: number? = nil
						local contactY = 0
						while g < c.t + 0.5 and contact == nil do
							local gPrev = g
							g += dt
							local rootFrom = b.pos
							BotDriver.stepBody(b, a, gPrev, g)
							local press = b.press
							if press and press.kind == "Set" then
								local from, to = TouchMath.bodySegment(
									Trajectory.positionAt(traj, gPrev),
									Trajectory.positionAt(traj, g),
									rootFrom,
									b.pos,
									b.pos
								)
								local root = CFrame.lookAt(b.pos, b.pos + b.facing)
								local frac = TouchMath.setSweepFraction(from, to, root, 1, 0)
								if frac then
									contact = TouchMath.clampEntryTime(
										TouchMath.entryTime(gPrev, g, frac),
										press.from
									)
									contactY = b.pos.Y
								end
							end
						end
						local what = `{fps} fps side {side} charge {c.charge}`
						local ta = BotBrain.apexTime(c.vy0)
						local apex = c.jumpAt + ta
						expect.truthy(contact ~= nil, `{what}: the set touches`)
						expect.truthy(
							math.abs((contact :: number) - apex) <= dt + 1e-6,
							`{what}: contact {contact} vs apex {apex}`
						)
						expect.near(
							contactY,
							STAND + BotBrain.rise(c.vy0, ta),
							0.05,
							`{what}: root at the apex height`
						)
						local to = log.takeoff
						expect.truthy(to ~= nil, `{what}: took off`)
						expect.near(log.takeoffAt :: number, c.jumpAt, 1e-9, `{what}: take-off at the plan`)
						expect.near(
							(to :: BotDriver.Takeoff).charge,
							c.charge,
							1e-6,
							`{what}: the planned charge`
						)
						expect.truthy(not (to :: BotDriver.Takeoff).running, `{what}: standing`)
						-- the ball is inside the set box at the apex (root at the apex)
						local rootAt = Vector3.new(c.spot.X, STAND + BotBrain.rise(c.vy0, ta), c.spot.Z)
						local root = CFrame.lookAt(rootAt, rootAt + BotBrain.netFacing(side))
						local inBox = TouchMath.setSweepFraction(
							Trajectory.positionAt(traj, apex - 1e-4),
							Trajectory.positionAt(traj, apex),
							root,
							1,
							0
						)
						expect.truthy(inBox ~= nil, `{what}: ball in the set box at the apex`)
					end
				end
			end
		end
	)

	test("BotDriver: a setter still running at the take-off jumps standing (braked, no carry)", function()
		for _, side in { -1, 1 } do
			local traj = pass(side, 6, 2, 1.6, 10)
			local cs = candidatesFor(side, traj, Vector3.new(side * 6, STAND, 0), 100)
			local c = cs[#cs] -- the tap jump: no standing charge before it
			expect.equal(c.charge, 0, "tap")
			local task: Task = {
				kind = "set",
				goal = Vector3.zero,
				goalAt = c.t - 0.1,
				facing = BotBrain.netFacing(side),
				pressKind = "Set",
				pressAt = c.t - 0.03,
				aim = BotBrain.netFacing(side),
			}
			BotBrain.jumpSetTask(task, c)
			task.goalAt = c.jumpAt
			-- 9 studs out 0.3 s before the take-off: still sprinting toward the spot when it comes
			local b = newBody(c.spot + Vector3.new(0, 0, 9), side)
			b.task = task
			local log: Log = {}
			local a = adapter(log)
			local g = c.jumpAt - 0.3
			local moving = 0
			while g < c.jumpAt + 0.05 do
				local gPrev = g
				g += 1 / 60
				BotDriver.stepBody(b, a, gPrev, g)
				if b.air == nil and g < c.jumpAt then
					moving = b.vel.Magnitude
				end
			end
			expect.truthy(moving > 1, `{side}: moving into the take-off ({moving})`)
			local air = b.air :: BotDriver.Air
			expect.truthy(air ~= nil, "in the air")
			expect.truthy(air.hvel.Magnitude < 1e-6, `{side}: no carry ({air.hvel.Magnitude})`)
			expect.truthy(not (log.takeoff :: BotDriver.Takeoff).running, "standing")
		end
	end)

	-- The flag-1 match row as a function of the ball it runs on (T-229: the pinned row keeps the pre-T-226 spike).
	local function flagOneMatchRow()
		local rec
		jumpOn(function()
			rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = 8500, difficulty = 1 }, 30, "t")
		end)
		expect.equal(rec.err, nil, "no invariant failure")
		local jumps, sets = 0, 0
		local yJump, yStand = 0, 0
		local pending: { [number]: boolean } = {}
		for _, line in rec.lines do
			local e = MatchLog.decode(line)
			if e.ev == "setcontact" then
				pending[e.setter] = e.jumpSet == true
			elseif e.ev == "touch" and e.kind == "Set" and e.accepted and pending[e.who] ~= nil then
				sets += 1
				local y = e.contact[2]
				if pending[e.who] then
					jumps += 1
					yJump = math.max(yJump, y)
				else
					yStand = math.max(yStand, y)
				end
				pending[e.who] = nil
			end
		end
		print(
			string.format(
				"  [JumpSet] seed 8500, 30 rallies: %d jump sets of %d; highest contact jump %.2f / stand %.2f",
				jumps,
				sets,
				yJump,
				yStand
			)
		)
		expect.truthy(sets > 0 and jumps > 0, `jump sets {jumps} of {sets}`)
		expect.truthy(yJump > yStand + 5, "jump sets contact higher")
	end
	test("MatchSim: a flag-1 match jump sets from higher contacts, no invariant failure", flagOneMatchRow)
	-- T-229 live twin: the row passes on the T-226 spike as is (seed 8500, 30 rallies; the live counts are in STATUS-B).
	test(
		"MatchSim: a flag-1 match jump sets from higher contacts, no invariant failure (live ball)",
		flagOneMatchRow,
		{ slow = true }
	)
	-- T-229 mutant: Bot.JumpSetMaxPassOff 0 (no pass is tight enough for a jump set) -> no jump set in the match.
	test("T-229 mutation: JumpSetMaxPassOff 0 fails the flag-1 match row (live ball)", function()
		local ok = pcall(Tune.withOverrides, { ["Bot.JumpSetMaxPassOff"] = 0 }, flagOneMatchRow)
		expect.equal(ok, false, "the flag-1 match row fails with no pass tight enough")
	end, { slow = true })
end
