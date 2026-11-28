--!strict
-- T-098 step 1: BotDriver.stepBody, the one bot body shared by MatchSim and BotService.
--   * the parity trace: the same scripted tasks through the MatchSim adapter and a BotService-shaped adapter give
--     identical per-frame traces (pos, vel, facing, arc, dive, press, stance, charge);
--   * the rules the two old copies disagreed on (one row each, see BotDriver's header);
--   * the rest path = the full ground step.

local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local Config = require("../src/shared/Config")
local MatchSim = require("./MatchSim")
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

return function(test)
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
		local sprint = Tune.get("Movement.SprintSpeed")
		expect.truthy(
			string.find(trace[50], string.format("%.6f,0.000000,", -sprint), 1, true) ~= nil,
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
			expect.truthy(
				string.find(
					after[30],
					string.format("%.6f,0.000000,", -(Config.Movement.SprintSpeed - 2)),
					1,
					true
				) ~= nil,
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
end
