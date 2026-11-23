--!strict
-- BallSim (T-006): the two acceptance launches, net width, bounce. Real Config (g = 80, net top 7.5).

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local G = 80
local T0 = 1000

return function(test)
	test("acceptance 1: clears the net, lands IN on side B", function()
		local traj = Trajectory.new(Vector3.new(-20, 10, 0), Vector3.new(30, 25, 0), T0, nil, G)
		local cross = Trajectory.planeCrossTime(traj, "X", 0) :: number
		expect.near(Trajectory.positionAt(traj, cross).Y, 8.8889, 1e-3, "net crossing height")
		local plan = BallSim.plan(traj)
		expect.equal(plan.netTime, nil, "no net hit")
		expect.near(plan.landTime - T0, 0.902, 1e-3, "land time")
		expect.near(plan.landPos.X, 7.06, 1e-2, "land x")
		expect.truthy(Court.isIn(plan.landPos), "in")
		expect.equal(Court.sideOf(plan.landPos), "B", "side")
	end)

	test("acceptance 2: hits the net, bounces back, lands on side A", function()
		local traj = Trajectory.new(Vector3.new(-10, 6, 0), Vector3.new(30, 6, 0), T0, nil, G)
		local plan = BallSim.plan(traj)
		expect.truthy(plan.netTime, "net hit")
		expect.near((plan.netTime :: number) - T0, 1 / 3, 1e-6, "net time")
		expect.near((plan.netPos :: Vector3).Y, 3.5556, 1e-3, "net height")

		local bounced = BallSim.netBounce(traj, plan.netTime :: number)
		expect.equal(bounced.p0.X, 0, "snapped to net plane")
		expect.near(bounced.v0.X, -30 * Config.Ball.NetDamping, 1e-4, "reflected, damped vx")
		expect.near(bounced.v0.Y, 6 - G / 3, 1e-4, "vy kept")
		local after = BallSim.plan(bounced)
		expect.equal(after.netTime, nil, "bounce does not re-hit the net")
		expect.truthy(after.landTime > (plan.netTime :: number), "lands after the hit")
		expect.equal(Court.sideOf(after.landPos), "A", "lands on side A")
	end)

	test("ball passing outside the net's width is not a net hit", function()
		local z = BallSim.netHalfWidth() + 0.5
		local traj = Trajectory.new(Vector3.new(-10, 6, z), Vector3.new(30, 6, 0), T0, nil, G)
		expect.equal(BallSim.plan(traj).netTime, nil)
	end)

	test("ball landing before the net never hits it", function()
		local traj = Trajectory.new(Vector3.new(-10, 2, 0), Vector3.new(5, 0, 0), T0, nil, G)
		local plan = BallSim.plan(traj)
		expect.equal(plan.netTime, nil)
		expect.equal(Court.sideOf(plan.landPos), "A")
	end)

	test("net hit with curves keeps the hit point continuous", function()
		local curves = { { amplitude = Vector3.new(0, 0, 0.5), frequency = 2, phase = 0 } }
		local traj = Trajectory.new(Vector3.new(-10, 6, 0), Vector3.new(30, 6, 0), T0, curves, G)
		local plan = BallSim.plan(traj)
		local t = plan.netTime :: number
		local bounced = BallSim.netBounce(traj, t)
		expect.equal(bounced.curves, nil, "curves dropped")
		local before = Trajectory.positionAt(traj, t)
		expect.near(bounced.p0.Y, before.Y, 1e-4, "y continuous")
		expect.near(bounced.p0.Z, before.Z, 1e-4, "z continuous")
		expect.near(bounced.v0.Z, Trajectory.velocityAt(traj, t).Z, 1e-4, "curve velocity folded in")
	end)
end
