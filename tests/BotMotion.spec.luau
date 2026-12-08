--!strict
-- R-063 + R-069 step 1: BotBrain.motion, the one movement model the planner (feasibility) and the body
-- (BotDriver.moveToward's speed, the bump stance) share.
--   * on time: every receive plan the model calls feasible (reaches by goalAt) is met by the stepped body within one
--     frame of goalAt, over a table of distances x times x stamina at 30 / 60 / 144 fps, and the body is in the
--     stance at goalAt;
--   * tight: a plan the model calls infeasible by more than two frames of travel is not met by goalAt (the model is
--     not just conservative);
--   * the stance row (R-063 fix 2): a sprinting bot whose old stance (from stanceFrom = contact - 0.45) caps it too
--     early arrives late under the old rule and on time under the new one; the stance never starts while the rest of
--     the trip doesn't fit at stance speed; a body already on its spot drops into the stance at stanceFrom;
--   * the speed rule = the old moveToward rule (walk / sprint at 0.9 x walk / stance cap).
-- Mutation check (run once, reverted): stanceAt -> BotBrain.inStance makes the on-time table fail.

local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local Config = require("../src/shared/Config")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Body = BotDriver.Body
type Task = BotBrain.Task

local STAND = BotBrain.STANDING_Y
local SIDE = 1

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

local function adapter(stamina: number): BotDriver.Adapter
	return {
		staminaValue = function(): number
			return stamina
		end,
		stamina = function(_dt: number, _g: number, _sprinting: boolean) end,
		jumpCharge = function(charge: number, _g: number): number
			return charge
		end,
		diveAllowed = function(_g: number): boolean
			return true
		end,
		takeoff = function(_g: number, _info: BotDriver.Takeoff) end,
		landed = function(_air: BotDriver.Air, _held: boolean, _g: number) end,
		grounded = function(_g: number) end,
		dove = function(_g: number, _predive: boolean) end,
		toss = function(task: Task, _g: number)
			task.tossAt = nil
		end,
		pressAllowed = function(_task: Task, _kind: string, _g: number): boolean
			return true
		end,
		pressed = function(_kind: string, _g: number) end,
		pressExpired = function(_kind: string) end,
		finish = function(_g: number) end,
	}
end

-- A receive task the way BotBrain.receiveTask builds it: contact t, goalAt t - 0.1, stance from t - STANCE_LEAD.
local function receiveAt(goal: Vector3, t: number): Task
	return {
		kind = "receive",
		goal = goal,
		goalAt = t - 0.1,
		facing = BotBrain.netFacing(SIDE),
		pressKind = "Receive",
		pressAt = t - 0.05,
		aim = BotBrain.netFacing(SIDE),
		charge = 0,
		stanceFrom = t - BotBrain.STANCE_LEAD,
	}
end

-- Steps the body from 0 until `untilT`; returns the first frame end at which it stands on its goal (or nil) and
-- whether it was in the stance at the first frame end >= goalAt.
local function run(b: Body, a: BotDriver.Adapter, dt: number, untilT: number): (number?, boolean)
	local task = b.task :: Task
	local goalAt = task.goalAt
	local g, arrived, stanceAtGoal = 0, nil :: number?, nil :: boolean?
	while g < untilT - 1e-9 do
		local g1 = g + dt
		BotDriver.stepBody(b, a, g, g1)
		g = g1
		local d = Vector3.new(task.goal.X - b.pos.X, 0, task.goal.Z - b.pos.Z).Magnitude
		if arrived == nil and d <= 1e-3 then
			arrived = g
		end
		if stanceAtGoal == nil and g >= goalAt - 1e-9 then
			stanceAtGoal = b.stance
		end
	end
	return arrived, stanceAtGoal == true
end

local START = Vector3.new(10, STAND, 0)
local DISTS = { 0.5, 2, 4.6, 8, 12, 16, 20, 26 }
local TIMES = { 0.25, 0.4, 0.6, 0.8, 1.0, 1.3 } -- s from now to goalAt
local STAMINAS = { 100, 0.5 } -- sprinting / walking only
local FPS = { 30, 60, 144 }

return function(test)
	test(
		"R-063 + R-069 motion: every plan the model calls feasible is met within one frame of goalAt, in the stance",
		function()
			local feasible, met = 0, 0
			for _, fps in FPS do
				local dt = 1 / fps
				for _, stamina in STAMINAS do
					for _, d in DISTS do
						for _, T in TIMES do
							local goal = START + Vector3.new(0, 0, d)
							local t = T + 0.1
							if BotBrain.motion.reaches(START, goal, stamina, 0, 0, T) then
								feasible += 1
								local b = newBody(START)
								b.task = receiveAt(goal, t)
								local arrived, stance = run(b, adapter(stamina), dt, t)
								local label = `d {d} T {T} stamina {stamina} fps {fps}`
								expect.truthy(
									arrived ~= nil and arrived <= T + dt + 1e-9,
									`late: {label} arrived {arrived}`
								)
								expect.truthy(stance, `no stance at goalAt: {label}`)
								met += 1
							end
						end
					end
				end
			end
			expect.truthy(feasible >= 60, `feasible cases {feasible}`)
			expect.equal(met, feasible)
		end
	)

	test(
		"R-063 + R-069 motion: a plan infeasible by more than two frames of travel is not met by goalAt (tight)",
		function()
			local infeasible = 0
			for _, fps in FPS do
				local dt = 1 / fps
				for _, stamina in STAMINAS do
					for _, d in DISTS do
						for _, T in TIMES do
							local goal = START + Vector3.new(0, 0, d)
							if BotBrain.motion.travel(d, stamina) > T + 2 * dt then
								infeasible += 1
								local b = newBody(START)
								b.task = receiveAt(goal, T + 0.1)
								local arrived = run(b, adapter(stamina), dt, T + 0.1)
								expect.truthy(
									arrived == nil or arrived > T,
									`met an infeasible plan: d {d} T {T} stamina {stamina} fps {fps}`
								)
							end
						end
					end
				end
			end
			expect.truthy(infeasible >= 30, `infeasible cases {infeasible}`)
		end
	)

	test(
		"R-063 fix 2: a sprinting bot capped by the old stance arrives late; the late stance entry makes it",
		function()
			-- 12 studs in 0.6 s: sprint 0.49 s. The old stance starts at goalAt - 0.35 with ~3.5 studs still to go.
			local d, T = 12, 0.6
			local goal = START + Vector3.new(0, 0, d)
			expect.truthy(BotBrain.motion.reaches(START, goal, 100, 0, 0, T))
			-- T-247: today the stance sprints, so it never caps a sprinting bot and both stance rules arrive on time.
			do
				local today = newBody(START)
				today.task = receiveAt(goal, T + 0.1)
				local at = run(today, adapter(100), 1 / 60, T + 0.1)
				expect.truthy(at ~= nil and at <= T + 1 / 60 + 1e-9, `T-247 model arrived {at}`)
			end
			-- R-063's trade-off is pinned on the stance model it was built for (pre-T-247: walk x 0.6, no sprint).
			local walk = Tune.get("Movement.WalkSpeed")
			local savedSpeed, savedStanceSpeed, savedAt =
				BotBrain.motion.speed, BotBrain.motion.stanceSpeed, BotBrain.motion.stanceAt
			BotBrain.motion.stanceSpeed = function(_stamina: number?): number
				return walk * 0.6
			end
			BotBrain.motion.speed = function(need: number, stamina: number, stance: boolean): number
				if stance then
					return walk * 0.6
				end
				return savedSpeed(need, stamina, false)
			end
			local ok, err = pcall(function()
				local newRule = newBody(START)
				newRule.task = receiveAt(goal, T + 0.1)
				local arrived = run(newRule, adapter(100), 1 / 60, T + 0.1)
				expect.truthy(arrived ~= nil and arrived <= T + 1 / 60 + 1e-9, `new rule arrived {arrived}`)
				BotBrain.motion.stanceAt = function(
					task: Task,
					g: number,
					_pos: Vector3,
					_s: number?
				): boolean
					return BotBrain.inStance(task, g) -- the old rule
				end
				local old = newBody(START)
				old.task = receiveAt(goal, T + 0.1)
				local oldArrived = run(old, adapter(100), 1 / 60, T + 0.1)
				expect.truthy(oldArrived == nil or oldArrived > T + 0.05, `old rule arrived {oldArrived}`)
			end)
			BotBrain.motion.speed, BotBrain.motion.stanceSpeed, BotBrain.motion.stanceAt =
				savedSpeed, savedStanceSpeed, savedAt
			if not ok then
				error(err)
			end
		end
	)

	test(
		"R-063 fix 2: stanceAt waits while the rest doesn't fit at stance speed; on the spot it starts at stanceFrom",
		function()
			local t = 1.0
			local goal = START + Vector3.new(0, 0, 6)
			local task = receiveAt(goal, t)
			local sf = task.stanceFrom :: number
			local stance = BotBrain.motion.stanceSpeed()
			expect.near(
				stance,
				Tune.get("Movement.WalkSpeed") * Config.Movement.BumpStanceSpeedMultiplier,
				1e-9
			)
			expect.equal(BotBrain.motion.stanceAt(task, sf - 0.01, goal), false) -- before stanceFrom: never
			expect.equal(BotBrain.motion.stanceAt(task, sf, goal), true) -- on the spot: at stanceFrom
			local left = task.goalAt - sf
			local far = goal - Vector3.new(0, 0, stance * left + 0.5)
			local near = goal - Vector3.new(0, 0, stance * left - 0.5)
			expect.equal(BotBrain.motion.stanceAt(task, sf, far), false)
			expect.equal(BotBrain.motion.stanceAt(task, sf, near), true)
			expect.equal(BotBrain.motion.stanceAt(task, task.goalAt, far), true) -- from goalAt on, always
			local set = receiveAt(goal, t)
			set.pressKind = "Set"
			expect.equal(BotBrain.motion.stanceAt(set, t, goal), false) -- only receive presses hold the stance
		end
	)

	test(
		"T-247: the bump stance doesn't slow a bot: it walks at WalkSpeed x the multiplier (1) and sprints with stamina",
		function()
			local walk = Tune.get("Movement.WalkSpeed")
			local sprint = Tune.get("Movement.SprintSpeed")
			expect.equal(Config.Movement.BumpStanceSpeedMultiplier, 1) -- human 10:05 PM Dec 7 (was 0.6)
			expect.near(BotBrain.motion.speed(sprint, 100, true), sprint, 1e-12) -- stance + stamina + a far goal: sprint
			expect.near(
				BotBrain.motion.speed(sprint, 100, true),
				BotBrain.motion.speed(sprint, 100, false),
				1e-12
			)
			expect.near(BotBrain.motion.speed(walk, 0.5, true), walk, 1e-12) -- no stamina: walk, not 0.6 x walk
			expect.near(BotBrain.motion.stanceSpeed(100), sprint, 1e-12)
			expect.near(BotBrain.motion.stanceSpeed(1), walk, 1e-12)
			expect.near(BotBrain.motion.stanceSpeed(), walk, 1e-12)
			-- stanceAt at stanceFrom with the trip's rest between walk x left and sprint x left: in the stance only with stamina
			local task = receiveAt(START + Vector3.new(0, 0, 1), 1.0)
			local sf = task.stanceFrom :: number
			local left = task.goalAt - sf
			local d = (walk + sprint) / 2 * left
			task.goal = START + Vector3.new(0, 0, d)
			expect.equal(BotBrain.motion.stanceAt(task, sf, START, 100), true)
			expect.equal(BotBrain.motion.stanceAt(task, sf, START, 0.5), false)
		end
	)

	test(
		"R-063 + R-069 + T-247 motion.speed = the moveToward rule (walk, sprint over 0.9 x walk with stamina; the stance sprints too)",
		function()
			local walk = Tune.get("Movement.WalkSpeed")
			local sprint = Tune.get("Movement.SprintSpeed")
			for _, need in { 0, walk * 0.9 - 0.01, walk * 0.9 + 0.01, walk, sprint, 40 } do
				for _, stamina in { 0.5, 1, 1.01, 100 } do
					for _, stance in { false, true } do
						local old = if stamina > 1 and need > walk * 0.9 then sprint else walk
						if stance and old == walk then -- T-247: the stance walks x the multiplier, sprints as usual
							old = walk * Config.Movement.BumpStanceSpeedMultiplier
						end
						expect.near(BotBrain.motion.speed(need, stamina, stance), old, 1e-12)
					end
				end
			end
			expect.near(BotBrain.motion.cruise(100), sprint, 1e-12)
			expect.near(BotBrain.motion.cruise(1), walk, 1e-12)
			expect.near(BotBrain.motion.travel(12.2, 100), 0.5, 1e-9)
			expect.equal(
				BotBrain.motion.reaches(START, START + Vector3.new(0, 5, 2.4), 100, 0.12, 3, 3.22),
				true
			) -- flat
			expect.equal(
				BotBrain.motion.reaches(START, START + Vector3.new(0, 0, 2.5), 100, 0.12, 3, 3.22),
				false
			)
		end
	)
end
