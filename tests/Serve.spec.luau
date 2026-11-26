--!strict
-- T-048 floater serve: TouchMath.buildServe / serveFlightTime / serveDirection, the toss, the hit window and the
-- foot-fault boundary. Real Config: Serve feel g 84 / k 0.2, Toss feel g 80 / k 0, net top 10.4 (T-060), court 90 x 45.

local BallSim = require("../src/shared/BallSim")
local Court = require("../src/shared/Court")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local T0 = 1000
local CONTACT = Vector3.new(-48, 8.5, 0)
local SIDE_A = -1

-- A trajectory that is at CONTACT at time T0 (buildServe only reads the old path's position at t).
local function restingAt(p: Vector3): Trajectory.Trajectory
	return Trajectory.new(p, Vector3.zero, T0, nil, 80, 0)
end

local function serve(aim: Vector3, power: number?): Trajectory.Trajectory
	return TouchMath.buildServe(restingAt(CONTACT), T0, Vector3.xAxis, aim, SIDE_A, power or 1)
end

local function pitched(deg: number): Vector3
	local r = math.rad(deg)
	return Vector3.new(math.cos(r), math.sin(r), 0)
end

local function yawed(deg: number): Vector3
	local r = math.rad(deg)
	return Vector3.new(math.cos(r), 0, math.sin(r))
end

local function netCrossing(traj: Trajectory.Trajectory): (number, number)
	local tc = Trajectory.planeCrossTime(traj, "X", 0) :: number
	return tc - traj.t0, Trajectory.positionAt(traj, tc).Y
end

-- One row of the T-048 table.
local function row(
	name: string,
	aim: Vector3,
	power: number,
	target: Vector3,
	tClear: number,
	flight: number,
	v0: Vector3,
	crossing: { number }?
)
	local g, k = BallSim.feelFor("Serve")
	expect.near(g, 84, 1e-9, `{name}: Serve gravity`)
	expect.near(k, 0.2, 1e-9, `{name}: Serve drag`)
	local gotTarget = TouchMath.serveTarget(CONTACT, aim, Vector3.xAxis, SIDE_A, power)
	expect.vecNear(gotTarget, target, 1e-3, `{name}: target`)
	local gotT, gotClear = TouchMath.serveFlightTime(CONTACT, gotTarget, g, k)
	expect.near(gotClear, tClear, 1e-3, `{name}: Tclear`)
	expect.near(gotT, flight, 1e-3, `{name}: T`)
	local traj = serve(aim, power)
	expect.vecNear(traj.p0, CONTACT, 1e-9, `{name}: contact`)
	expect.equal(traj.t0, T0, `{name}: t0`)
	expect.vecNear(traj.v0, v0, 1e-3, `{name}: v0`)
	expect.vecNear(Trajectory.positionAt(traj, T0 + gotT), target, 1e-3, `{name}: lands on the target`)
	if crossing then
		local tc, yc = netCrossing(traj)
		expect.near(tc, crossing[1], 1e-3, `{name}: net crossing t`)
		expect.near(yc, crossing[2], 1e-3, `{name}: net crossing y`)
	end
end

return function(test)
	test("level aim: target 39 past the net, Tclear 0.8850, T 1.0", function()
		row(
			"level",
			Vector3.xAxis,
			1,
			Vector3.new(39, 0.75, 0),
			0.8850, -- T-060 (was 0.7112 with the 7.5 net)
			1.0,
			Vector3.new(95.990, 34.848, 0),
			{ 0.5269, 14.666 }
		)
	end)

	test("pitch -90 (straight down): short target 6, the net decides the flight (1.5493)", function()
		row(
			"down",
			Vector3.new(0, -1, 0),
			1,
			Vector3.new(6, 0.75, 0),
			1.5493, -- T-060 (was 1.3323 / v0 (46.171, 51.812) / crossing 1.1655 at 9.5 with the 7.5 net)
			1.5493,
			Vector3.new(40.532, 62.610, 0),
			{ 1.3515, 12.4 }
		)
	end)

	test("pitch +45: target 22.5", function()
		row(
			"pitch 45",
			pitched(45),
			1,
			Vector3.new(22.5, 0.75, 0),
			0.9915, -- T-060 (was 0.8215)
			1.0,
			Vector3.new(77.785, 34.848, 0),
			{ 0.6586, 12.56 }
		)
	end)

	test("level, yaw 20 toward +Z: lands out past the sideline", function()
		row(
			"yaw 20",
			yawed(20),
			1,
			Vector3.new(39, 0.75, 31.665),
			0.8850, -- T-060 (was 0.7112)
			1.0,
			Vector3.new(95.990, 34.848, 34.937)
		)
		expect.equal(Court.isIn(Vector3.new(39, 0.75, 31.665)), false, "out (sideline 22.5)")
	end)

	test("level, power 0.5: target 19.5 (T-060: the net now decides the flight, 1.0300)", function()
		row(
			"power 0.5",
			Vector3.xAxis,
			0.5,
			Vector3.new(19.5, 0.75, 0),
			1.0300, -- T-060 (was Tclear 0.8586, T 1.0, v0 (74.475, 34.848))
			1.0300,
			Vector3.new(72.514, 36.420, 0),
			{ 0.7101, 12.4 }
		)
	end)

	test("yaw clamp: 60 -> 30, -60 -> -30; backward aim goes straight across", function()
		expect.vecNear(
			TouchMath.serveDirection(yawed(60), Vector3.xAxis, SIDE_A),
			yawed(30),
			1e-9,
			"60 -> 30"
		)
		expect.vecNear(
			TouchMath.serveDirection(yawed(-60), Vector3.xAxis, SIDE_A),
			yawed(-30),
			1e-9,
			"-60 -> -30"
		)
		expect.vecNear(TouchMath.serveDirection(yawed(10), Vector3.xAxis, SIDE_A), yawed(10), 1e-9, "10 kept")
		expect.vecNear(
			TouchMath.serveDirection(Vector3.new(-1, 0, 0), Vector3.xAxis, SIDE_A),
			Vector3.xAxis,
			1e-9,
			"backward -> +X"
		)
		expect.vecNear(
			TouchMath.serveDirection(Vector3.new(-1, 0.2, 0.3), Vector3.xAxis, SIDE_A),
			Vector3.xAxis,
			1e-9,
			"backward-ish -> +X"
		)
		expect.vecNear(
			TouchMath.serveDirection(Vector3.new(0, -1, 0), Vector3.new(0.6, 0, 0.8), SIDE_A),
			yawed(30),
			1e-9,
			"vertical aim uses the facing (53 deg -> 30)"
		)
		-- side B serves toward -X; the clamp keeps the Z sign
		expect.vecNear(
			TouchMath.serveDirection(Vector3.new(-1, 0, 1), Vector3.xAxis, 1),
			Vector3.new(-math.cos(math.rad(30)), 0, math.sin(math.rad(30))),
			1e-9,
			"side B, 45 -> 30"
		)
		local farYaw = serve(yawed(60))
		local land = Trajectory.positionAt(farYaw, T0 + 1)
		expect.near(land.Z, 87 * math.tan(math.rad(30)), 1e-3, "yaw 60 serve lands on the 30 deg line")
	end)

	test("net crossing height grows with the flight time (bisection is monotone)", function()
		local g, k = BallSim.feelFor("Serve")
		local target = Vector3.new(39, 0.75, 0)
		local y04 = TouchMath.serveNetCrossingY(CONTACT, target, 0.4, g, k)
		local y08 = TouchMath.serveNetCrossingY(CONTACT, target, 0.8, g, k)
		local y15 = TouchMath.serveNetCrossingY(CONTACT, target, 1.5, g, k)
		expect.truthy(y04 < y08 and y08 < y15, `{y04} < {y08} < {y15}`)
	end)

	test("floater toss: vy 25.298, apex 4 above the start at 0.3162 s", function()
		local v0 = TouchMath.floaterTossVelocity()
		expect.vecNear(v0, Vector3.new(0, 25.298, 0), 1e-3, "toss v0")
		local g, k = BallSim.feelFor("Toss")
		expect.equal(g, 80, "Toss gravity")
		expect.equal(k, 0, "Toss drag")
		local toss = Trajectory.new(Vector3.new(-47, 6.15, 0), v0, T0, nil, g, k)
		expect.near(Trajectory.apexTime(toss) - T0, 0.3162, 1e-4, "apex time")
		expect.near(Trajectory.positionAt(toss, Trajectory.apexTime(toss)).Y, 10.15, 1e-6, "apex height")
	end)

	test("hold point and the hit window: hittable from 0.093 s to 0.540 s after the toss", function()
		local root = CFrame.lookAt(Vector3.new(-48, 4.65, 0), Vector3.new(-47, 4.65, 0))
		local hold = TouchMath.serveHoldPoint(root)
		expect.vecNear(hold, Vector3.new(-47, 6.15, 0), 1e-9, "hold = root + up 1.5 + facing 1")
		local centre, radius = TouchMath.serveHand(root, 1)
		expect.vecNear(centre, Vector3.new(-47, 9.65, 0), 1e-9, "hand = root + up 5 + facing 1")
		expect.near(radius, 1.5, 1e-9, "radius")
		local _, zoneRadius = TouchMath.serveHand(root, 1.15)
		expect.near(zoneRadius, 1.725, 1e-9, "Zone radius")
		local g, k = BallSim.feelFor("Toss")
		local toss = Trajectory.new(hold, TouchMath.floaterTossVelocity(), T0, nil, g, k)
		local function inside(dt: number): boolean
			local p = Trajectory.positionAt(toss, T0 + dt)
			return TouchMath.serveSweepHit(p, p, root, 1, 0)
		end
		expect.equal(inside(0.09), false, "0.09 s: below the sphere")
		expect.truthy(inside(0.095), "0.095 s: inside")
		expect.truthy(inside(0.3162), "apex: inside")
		expect.truthy(inside(0.538), "0.538 s: inside")
		expect.equal(inside(0.545), false, "0.545 s: fallen out")
		local from = Trajectory.positionAt(toss, T0 + 0.085)
		local to = Trajectory.positionAt(toss, T0 + 0.1)
		local f = TouchMath.serveSweepFraction(from, to, root, 1, 0) :: number
		expect.near(0.085 + 0.015 * f, 0.0926, 1e-3, "swept entry ~0.093 s")
	end)

	test("foot fault boundary: Court.behindBaseline", function()
		expect.truthy(Court.behindBaseline(-45.01, "A"), "-45.01 on A")
		expect.truthy(Court.behindBaseline(-45, "A"), "-45 (on the edge) on A")
		expect.equal(Court.behindBaseline(-44.99, "A"), false, "-44.99 on A")
		expect.equal(Court.behindBaseline(46, "A"), false, "+46 is not A's baseline")
		expect.truthy(Court.behindBaseline(46, "B"), "+46 on B")
		expect.equal(Court.behindBaseline(-46, "B"), false, "-46 is not B's baseline")
	end)

	test("a Toss is only hittable by its toucher with a Serve; a Serve needs a Toss", function()
		expect.equal(TouchMath.tossTouchReason("Toss", 7, 7, "Serve"), nil, "own serve hit")
		expect.equal(TouchMath.tossTouchReason("Toss", 7, 8, "Serve"), "toss", "other player's serve")
		expect.equal(TouchMath.tossTouchReason("Toss", 7, 8, "Receive"), "toss", "other player's receive")
		expect.equal(TouchMath.tossTouchReason("Toss", 7, 7, "Receive"), "toss", "own receive")
		expect.equal(TouchMath.tossTouchReason("Toss", 7, 7, "Spike"), "toss", "own spike (T-049)")
		expect.equal(TouchMath.tossTouchReason("Toss", nil, 7, "Serve"), "toss", "foot-fault drop: nobody")
		expect.equal(TouchMath.tossTouchReason("Serve", 7, 8, "Receive"), nil, "receiving a serve")
		expect.equal(TouchMath.tossTouchReason("Receive", 7, 7, "Serve"), "not_toss", "serve on a pass")
		expect.equal(TouchMath.tossTouchReason(nil, nil, 7, "Serve"), nil, "no ball: no_ball decides")
	end)
end
