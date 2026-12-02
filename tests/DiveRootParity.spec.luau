--!strict
-- R-153 (parity, sim vs game): a bot dives at the root a diving player has (DiveMath.diveRootY: HipHeight x
-- Anim.DiveHipHeightScale for the whole dive -> 2.2 on the T062 rig, not the standing 3), so its dive box reaches
-- the balls a player's reaches and no higher:
--   * BotBrain.diveY() = DiveMath.diveRootY(STANDING_Y, RIG_HIP) = 2.2;
--   * the planner's window dive (BotBrain.windowDive): a ball whose centre stays at y 2.67 .. 3.25 over the lunge is
--     NOT planned as a dive dig (the lowered box + ball radius tops out at 2.6375 since T-141's radius 0.9375 (2.45 at
--     0.75, when the high ball was 2.3 .. 2.9), the planner band at 2.2; the standing
--     one at 3.0); the same path at y 1.3 .. 1.9 still is;
--   * mutation: with the standing root back (BotBrain.diveY = STANDING_Y) the high path is planned again.
-- The body side (BotDriver.lungeRoot / dive.start at 2.2, standing again after the recovery) is in BotDriver.spec.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local NOW = 100
local STAND = BotBrain.STANDING_Y

local function bot(): BotBrain.BotView
	return {
		id = 14,
		team = "B",
		side = 1,
		pos = Vector3.new(20, STAND, 0),
		facing = BotBrain.netFacing(1),
		airborne = false,
		busy = false,
		stamina = 100,
		role = BotTeam.roleFor(5, 6),
		slot = 5,
		position = 5,
	} :: any
end

-- A ball at x 24 moving along -Z whose apex (height `apexY`) is 0.1 s after NOW; the window ends 0.22 s after NOW, so
-- its centre stays within apexY - 0.58 .. apexY over the searched window (gravity 80).
local function path(apexY: number): Trajectory.Trajectory
	local g = Config.Ball.Gravity
	local vy = g * 0.1
	return Trajectory.new(Vector3.new(24, apexY - 0.5 * g * 0.01, 4), Vector3.new(0, vy, -10), NOW, nil, g, 0)
end
local UNTIL = NOW + 0.22

local function world(traj: Trajectory.Trajectory, b: BotBrain.BotView): BotBrain.World
	return {
		now = NOW,
		dt = 1 / 60,
		traj = traj,
		plan = BallSim.plan(traj),
		kind = "Spike",
		rally = {
			possession = "A",
			touches = 1,
			lastToucher = 1,
			lastWasBlock = false,
			servingTeam = "A",
			serveLive = false,
		},
		bots = { b },
		oneVsOne = false,
		rng = BotBrain.rng(5),
		difficulty = 1,
	} :: any
end

local function plan(apexY: number): BotBrain.Task?
	local traj = path(apexY)
	local b = bot()
	return BotBrain.windowDive(world(traj, b), b, traj, UNTIL)
end

-- the ball's centre height range over the searched window
local function band(apexY: number): (number, number)
	local traj = path(apexY)
	local lo, hi = math.huge, -math.huge
	local t = NOW
	while t <= UNTIL do
		local y = Trajectory.positionAt(traj, t).Y
		lo, hi = math.min(lo, y), math.max(hi, y)
		t += 1 / 240
	end
	return lo, hi
end

return function(test)
	test = require("./BallTime1")(test, {
		"R-153: a ball at centre y 2.67 .. 3.25 over the lunge is not planned as a dive (T-141 radius); at 1.3 .. 1.9 it is",
	})
	test("R-153: BotBrain.diveY = DiveMath.diveRootY(3, 2) = 2.2 (a diving player's root)", function()
		expect.near(BotBrain.diveY(), 2.2, 1e-9, "diveY")
		expect.equal(BotBrain.RIG_HIP, 2, "rig hip")
	end)

	test(
		"R-153: a ball at centre y 2.67 .. 3.25 over the lunge is not planned as a dive (T-141 radius); at 1.3 .. 1.9 it is",
		function()
			local lo, hi = band(3.25)
			expect.truthy(lo > 2.6375 and hi <= 3.25 + 1e-9, `high path band {lo} .. {hi}`)
			expect.truthy(plan(3.25) == nil, "high ball: no window dive at the lowered root")
			local lo2, hi2 = band(1.9)
			expect.truthy(lo2 > 1.3 and hi2 <= 1.9 + 1e-9, `low path band {lo2} .. {hi2}`)
			local low = plan(1.9)
			expect.truthy(low ~= nil, "low ball: still a window dive")
			expect.equal((low :: BotBrain.Task).kind, "dive", "kind")
		end
	)

	test("R-153 mutation: with the standing dive root the high ball is planned as a dive again", function()
		local real = BotBrain.diveY
		BotBrain.diveY = function(): number
			return STAND
		end
		local ok, err = pcall(function()
			expect.truthy(plan(3.25) ~= nil, "standing root: the high ball is a dive dig (the old reach)")
		end)
		BotBrain.diveY = real
		assert(ok, err)
	end)
end
