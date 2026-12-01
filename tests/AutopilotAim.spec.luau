--!strict
-- R-170: the autopiloted human slot's spike aim. A bot commits its aim late on its body (BotDriver.commitAim, A-054);
-- the human slot has no body, so BotService runs the same commit for the slot (Autopilot.commitAim) and resends the
-- slot's task with `aim` + `aimAt` (Autopilot.withAim). Rows:
--   1. the slot's commit is the bot's decision: same due rule (a frame early -> nothing, no draw), once per task, and the
--      returned direction = BotBrain.committedAim of a bot body's commit on the same inputs and the same RNG seed;
--      the aim has a real pitch (the R: every autopilot spike went flat, pitch 0);
--   2. Autopilot.lookAt: an attack with a committed aim faces along `facing` before the commit and looks along the
--      aim from the commit frame on (30 / 60 / 144 fps, -3 … +3 frames around the commit), and along the aim on the
--      press frame; an attack without aim keeps the facing at every frame (today's behaviour);
--   3. the wire: withAim copies (the planned task is unchanged), encode / decode carry aim + aimAt;
--   4. mutation: a lookAt that ignores the aim -> row 2 red.

local Autopilot = require("../src/shared/Autopilot")
local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local Config = require("../src/shared/Config")
local StillpointMath = require("../src/shared/StillpointMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

type Task = BotBrain.Task

local STAND = BotBrain.STANDING_Y
local DT = 1 / 60
local SIDE = 1 -- side B (+X)
local FACING = Vector3.new(-1, 0, 0)
local CONTACT_AT = 10.3
local LEAD = 0.15
local RATES = { 30, 60, 144 }

-- BotDriver.spec's commit fixture: a set falling onto a hitter on side B, one far defender.
local SET = Trajectory.new(Vector3.new(6, 18, 2), Vector3.new(-2, -4, 0), 10, nil, 60)
local OPPONENTS = { { pos = Vector3.new(-20, STAND, 0), speed = 16, delay = 0.2 } }

local function attackTask(): Task
	return {
		kind = "attack",
		goal = Vector3.new(3, STAND, 0),
		goalAt = 0,
		facing = FACING,
		pressKind = "Spike",
		pressAt = CONTACT_AT,
		contactAt = CONTACT_AT,
		jumpAt = CONTACT_AT - 0.45,
	} :: any
end

local function adapter(rng: BotBrain.Rng, log: { any }): BotDriver.AimAdapter
	return {
		ball = function(): (Trajectory.Trajectory?, number)
			return SET, 0
		end,
		lead = function(): number
			return LEAD
		end,
		level = function(): number
			return 1
		end,
		frameDt = function(): number
			return DT
		end,
		power = function(_tc: number): number
			return 1
		end,
		seen = function(_now: number, _t: number): { StillpointMath.Defender }
			return {}
		end,
		opponents = function(_level: number)
			return OPPONENTS :: any
		end,
		blockCheck = function(): boolean
			return true
		end,
		rng = function(): BotBrain.Rng
			return rng
		end,
		committed = function(commit: BotBrain.AimCommit, params: { [string]: any })
			table.insert(log, { commit = commit, params = params })
		end,
	}
end

-- The rows of item 2 for one lookAt; returns the failures (empty = pass).
local function lookRows(lookAt: (Task, number) -> Vector3, aim: Vector3, at: number): { string }
	local bad: { string } = {}
	local function check(got: Vector3, want: Vector3, what: string)
		if (got - want).Magnitude > 1e-6 then
			table.insert(bad, `{what}: got {got}, want {want}`)
		end
	end
	local planned = attackTask()
	local sent = Autopilot.withAim(planned, aim, at)
	for _, fps in RATES do
		local f0 = math.ceil(at * fps - 1e-6) -- the first frame at / after the commit
		for k = -3, 3 do
			local now = (f0 + k) / fps
			check(lookAt(sent, now), if now >= at - 1e-9 then aim else FACING, `{fps} fps frame {k}`)
			check(lookAt(planned, now), FACING, `no aim {fps} fps frame {k}`)
		end
		local press = math.ceil(CONTACT_AT * fps - 1e-6) / fps
		check(lookAt(sent, press), aim, `{fps} fps press frame`)
	end
	return bad
end

return function(test)
	test(
		"R-170: the slot's aim commit is the bot's decision (due rule, once, same direction), with a pitch",
		function()
			local g = CONTACT_AT - LEAD
			-- a frame early: nothing, no draw, no hook
			local early = attackTask()
			local rngEarly = BotBrain.rng(5)
			local logEarly = {}
			local aim0, at0 = Autopilot.commitAim(early, SIDE, FACING, adapter(rngEarly, logEarly), g - DT)
			expect.equal(aim0, nil)
			expect.equal(at0, nil)
			expect.equal(early.aimCommit, nil)
			expect.equal(#logEarly, 0)
			expect.equal(rngEarly.state, BotBrain.rng(5).state, "no draw before the commit")
			-- due: the slot's commit
			local slot = attackTask()
			local log = {}
			local aim, at = Autopilot.commitAim(slot, SIDE, FACING, adapter(BotBrain.rng(5), log), g)
			expect.truthy(aim ~= nil, "committed")
			expect.equal(at, g)
			expect.equal(#log, 1, "the adapter's hook once")
			local commit = slot.aimCommit :: BotBrain.AimCommit
			expect.truthy(commit ~= nil)
			-- once per task
			local again = Autopilot.commitAim(slot, SIDE, FACING, adapter(BotBrain.rng(5), log), g + DT)
			expect.equal(again, nil, "never twice")
			expect.equal(#log, 1)
			-- a bot body on the same inputs and seed commits the same cell / yaw, and its press direction is the slot's aim
			local body: any =
				{ task = attackTask(), side = SIDE, facing = FACING, passive = false, spikeFrom = nil }
			local botLog = {}
			expect.equal(BotDriver.commitAim(body, adapter(BotBrain.rng(5), botLog), g), true)
			local bc = body.task.aimCommit :: BotBrain.AimCommit
			expect.equal(bc.cell, commit.cell, "same cell")
			expect.equal(bc.yaw, commit.yaw, "same yaw draw")
			local p = botLog[1].params
			local botAim = BotBrain.committedAim(bc, Trajectory.positionAt(SET, p.tc), p.speedPower, SIDE)
			expect.vecNear(aim :: Vector3, botAim, 1e-9, "the bot's spike direction at the predicted contact")
			-- the R: a real pitch (this low contact aims slightly up, +4.6), not the flat facing (pitch 0)
			local _, pitch = Autopilot.angles(aim :: Vector3, Config.Camera.MaxPitch)
			expect.truthy(math.abs(pitch) > 1, `pitch {pitch}`)
			expect.truthy(math.abs(pitch) < Config.Camera.MaxPitch, "inside the camera's pitch clamp")
			-- a Stillpoint attack never commits (its aim is the map pick), as a bot's
			local sp = attackTask()
			sp.stillpoint = true
			expect.equal(Autopilot.commitAim(sp, SIDE, FACING, adapter(BotBrain.rng(5), {}), g), nil)
		end
	)

	test(
		"R-170: lookAt faces until the commit, then the aim (30 / 60 / 144, -3..+3 frames); no aim = facing",
		function()
			local aim = Vector3.new(-0.8, -0.5, 0.1).Unit
			local at = CONTACT_AT - LEAD
			local bad = lookRows(Autopilot.lookAt, aim, at)
			expect.equal(#bad, 0, table.concat(bad, "; "))
			-- an off-grid commit instant (the server's frame is not the client's)
			bad = lookRows(Autopilot.lookAt, aim, at + 0.0037)
			expect.equal(#bad, 0, table.concat(bad, "; "))
		end
	)

	test("R-170: withAim copies; encode / decode carry aim + aimAt", function()
		local planned = attackTask()
		local aim = Vector3.new(-0.8, -0.5, 0.1).Unit
		local sent = Autopilot.withAim(planned, aim, 10.15)
		expect.equal(planned.aim, nil, "the planned task is unchanged")
		expect.equal((planned :: any).aimAt, nil)
		local back, why = Autopilot.decode(Autopilot.encode(sent))
		expect.equal(why, nil)
		local t = back :: Task
		expect.vecNear(t.aim :: Vector3, aim, 0)
		expect.equal((t :: any).aimAt, 10.15)
		local bad = table.clone(Autopilot.encode(sent))
		bad.aimAt = 0 / 0
		expect.equal(select(2, Autopilot.decode(bad)), "aimAt", "a NaN aimAt is refused")
	end)

	test("R-170 mutation: a lookAt that ignores the aim -> the look rows fail", function()
		local function ignoresAim(task: Task, now: number): Vector3
			local copy = table.clone(task)
			copy.aim = nil
			return Autopilot.lookAt(copy, now)
		end
		local bad = lookRows(ignoresAim, Vector3.new(-0.8, -0.5, 0.1).Unit, CONTACT_AT - LEAD)
		expect.truthy(#bad > 0, "the mutant passes the rows")
	end)
end
