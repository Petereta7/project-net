--!strict
-- T-048 floater serve: TouchMath.buildServe / serveFlightTime / serveDirection, the toss, the hit window and the
-- foot-fault boundary. Real Config: Serve feel g 84 / k 0.2, Toss feel g 80 / k 0, net top 10.4 (T-060), court 122 x 61 (T-063).

local BallSim = require("../src/shared/BallSim")
local FLOOR_Y = BallSim.floorContactY() -- T-141: the ball centre on the floor (= the radius, 0.75 before)
local Court = require("../src/shared/Court")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local T0 = 1000
local CONTACT = Vector3.new(-65.1, 8.5, 0) -- T-063: -(halfLength 61 + BaselineGap 4.1) (was -48)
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
	test = require("./BallTime1")(test, {
		"level aim: target 52.9 past the net, Tclear 0.8794, T 1.0",
		"pitch -90 (straight down): short target 8.1, the net decides the flight (1.5406)",
		"pitch +45: target 30.5",
		"level, yaw 10 toward +Z: unclamped, lands in (R-026 leaves it alone)",
		"R-026: yaw 20 at full depth: the target is clamped to halfWidth - SideMargin (29), lands in, clean",
		"level, power 0.5: target 26.45 (the net decides the flight, 1.0228)",
		"R-026: aim 60 at full depth -> target z +-29, lands IN, crosses the net inside the antennas",
		"floater toss: vy 25.298, apex 4 above the start at 0.3162 s; T-080 drift falls through the hand",
		"hold point and the hit window: hittable from 0.541 s to 0.670 s after the toss (T-080, on the way down)",
		"A-044 serve sweep: falling ball only (rising Zone graze -> no hit, falling entry -> hit)",
	})
	-- T-063: the court grew x61/45 (depths 52.9 / 8.1, serve spot -65.1); flight times barely move, the ball travels faster.
	test("level aim: target 52.9 past the net, Tclear 0.8794, T 1.0", function()
		row(
			"level",
			Vector3.xAxis,
			1,
			Vector3.new(52.9, FLOOR_Y, 0),
			0.8794, -- T-141 radius 0.9375 (was 0.8850 at 0.75); T-060 (was 0.7112 with the 7.5 net)
			1.0,
			Vector3.new(130.193, 35.055, 0), -- T-141 (was vy 34.848); T-063 (was 95.990 on the T-040 court)
			{ 0.5268, 14.770 } -- T-141 (was 14.667)
		)
	end)

	test("pitch -90 (straight down): short target 8.1, the net decides the flight (1.5406)", function()
		row(
			"down",
			Vector3.new(0, -1, 0),
			1,
			Vector3.new(8.1, FLOOR_Y, 0),
			1.5406, -- T-141 radius 0.9375 (was 1.5522, v0 (54.857, 62.751), crossing 1.3547); T-063 (T-040 court: 1.5493)
			1.5406,
			Vector3.new(55.209, 62.319, 0),
			{ 1.3448, 12.4 }
		)
	end)

	test("pitch +45: target 30.5", function()
		row(
			"pitch 45",
			pitched(45),
			1,
			Vector3.new(30.5, FLOOR_Y, 0),
			0.9848, -- T-141 radius 0.9375 (was 0.9916, vy 34.848, crossing y 12.557); T-063 (was 0.9915 on the T-040 court)
			1.0,
			Vector3.new(105.478, 35.055, 0),
			{ 0.6587, 12.685 }
		)
	end)

	test("level, yaw 10 toward +Z: unclamped, lands in (R-026 leaves it alone)", function()
		row(
			"yaw 10",
			yawed(10),
			1,
			Vector3.new(52.9, FLOOR_Y, 118 * math.tan(math.rad(10))), -- 20.807
			0.8794, -- T-141 (was 0.8850, vy 34.848)
			1.0,
			Vector3.new(130.193, 35.055, 22.957)
		)
		expect.truthy(Court.isIn(Vector3.new(52.9, FLOOR_Y, 20.807)), "in")
	end)

	test(
		"R-026: yaw 20 at full depth: the target is clamped to halfWidth - SideMargin (29), lands in, clean",
		function()
			row(
				"yaw 20",
				yawed(20),
				1,
				Vector3.new(52.9, FLOOR_Y, 29), -- the 20 deg line would be 42.948 (out past the 30.5 sideline)
				0.8794, -- T-141 (was 0.8850, vy 34.848, crossing y 14.667)
				1.0,
				Vector3.new(130.193, 35.055, 31.997),
				{ 0.5268, 14.770 }
			)
		end
	)

	test("level, power 0.5: target 26.45 (the net decides the flight, 1.0228)", function()
		row(
			"power 0.5",
			Vector3.xAxis,
			0.5,
			Vector3.new(26.45, FLOOR_Y, 0),
			1.0228, -- T-141 radius 0.9375 (was 1.0300, v0 (98.353, 36.418), crossing t 0.7100); T-060 (was Tclear 0.8586)
			1.0228,
			Vector3.new(98.979, 36.243, 0), -- T-063 (was 72.514, 36.420)
			{ 0.7052, 12.4 }
		)
	end)

	test(
		"R-026: aim 60 at full depth -> target z +-29, lands IN, crosses the net inside the antennas",
		function()
			for _, sign in { 1, -1 } do
				local aim = yawed(60 * sign)
				local target = TouchMath.serveTarget(CONTACT, aim, Vector3.xAxis, SIDE_A, 1)
				expect.vecNear(target, Vector3.new(52.9, FLOOR_Y, 29 * sign), 1e-3, `aim {60 * sign}: target`)
				expect.truthy(Court.isIn(target), `aim {60 * sign}: in`)
				local traj = serve(aim)
				local plan = BallSim.plan(traj)
				expect.equal(plan.faultReason, nil, `aim {60 * sign}: no antenna fault`)
				expect.vecNear(plan.landPos, target, 1e-3, `aim {60 * sign}: lands on the target`)
				local tc = Trajectory.planeCrossTime(traj, "X", 0) :: number
				local z = Trajectory.positionAt(traj, tc).Z
				expect.truthy(
					math.abs(z) < Court.halfWidth() - BallSim.radius(),
					`aim {60 * sign}: crossing |z| {z} inside`
				)
			end
		end
	)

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
		-- (R-026: at full depth the 30 deg line is clamped to z 29; see the aim-60 test)
	end)

	test("net crossing height grows with the flight time (bisection is monotone)", function()
		local g, k = BallSim.feelFor("Serve")
		local target = Vector3.new(52.9, FLOOR_Y, 0)
		local y04 = TouchMath.serveNetCrossingY(CONTACT, target, 0.4, g, k)
		local y08 = TouchMath.serveNetCrossingY(CONTACT, target, 0.8, g, k)
		local y15 = TouchMath.serveNetCrossingY(CONTACT, target, 1.5, g, k)
		expect.truthy(y04 < y08 and y08 < y15, `{y04} < {y08} < {y15}`)
	end)

	test(
		"floater toss: vy 25.298, apex 4 above the start at 0.3162 s; T-080 drift falls through the hand",
		function()
			local root = CFrame.lookAt(Vector3.new(-48, 4.65, 0), Vector3.new(-47, 4.65, 0))
			local v0 = TouchMath.floaterTossVelocity(root)
			-- descent to the hand's height (+0.5 above the start): (25.298 + sqrt(25.298^2 - 80)) / 80 = 0.61203 s;
			-- the hand is 0.3 ahead (+X) and 1.7 to the right (+Z for a root facing +X)
			expect.vecNear(v0, Vector3.new(0.3 / 0.61203, 25.298, 1.7 / 0.61203), 1e-3, "toss v0")
			local g, k = BallSim.feelFor("Toss")
			expect.equal(g, 80, "Toss gravity")
			expect.equal(k, 0, "Toss drag")
			local toss = Trajectory.new(Vector3.new(-47, 6.15, 0), v0, T0, nil, g, k)
			expect.near(Trajectory.apexTime(toss) - T0, 0.3162, 1e-4, "apex time")
			expect.near(Trajectory.positionAt(toss, Trajectory.apexTime(toss)).Y, 10.15, 1e-6, "apex height")
			local hand = TouchMath.serveHand(root, 1)
			expect.vecNear(Trajectory.positionAt(toss, T0 + 0.61203), hand, 1e-3, "passes the sphere centre")
		end
	)

	test(
		"hold point and the hit window: hittable from 0.541 s to 0.670 s after the toss (T-080, on the way down)",
		function()
			local root = CFrame.lookAt(Vector3.new(-48, 4.65, 0), Vector3.new(-47, 4.65, 0))
			local hold = TouchMath.serveHoldPoint(root)
			expect.vecNear(hold, Vector3.new(-47, 6.15, 0), 1e-9, "hold = root + up 1.5 + facing 1")
			local centre, radius = TouchMath.serveHand(root, 1)
			expect.vecNear(
				centre,
				Vector3.new(-46.7, 6.65, 1.7),
				1e-6,
				"hand = root + up 2 + facing 1.3 + right 1.7"
			)
			expect.near(radius, 1.5, 1e-9, "radius")
			local _, zoneRadius = TouchMath.serveHand(root, 1.15)
			expect.near(zoneRadius, 1.725, 1e-9, "Zone radius")
			local g, k = BallSim.feelFor("Toss")
			local toss = Trajectory.new(hold, TouchMath.floaterTossVelocity(root), T0, nil, g, k)
			local function inside(dt: number): boolean
				local p = Trajectory.positionAt(toss, T0 + dt)
				return TouchMath.serveSweepHit(p, p, root, 1, 0)
			end
			expect.equal(inside(0), false, "the toss start is outside (1.80 from the centre)")
			expect.equal(inside(0.3162), false, "apex: above the sphere")
			expect.equal(inside(0.535), false, "0.535 s: still above")
			expect.truthy(inside(0.545), "0.545 s: inside")
			expect.truthy(inside(0.612), "0.612 s: at the centre")
			expect.truthy(inside(0.665), "0.665 s: inside")
			expect.equal(inside(0.675), false, "0.675 s: fallen out")
			local from = Trajectory.positionAt(toss, T0 + 0.53)
			local to = Trajectory.positionAt(toss, T0 + 0.55)
			local f = TouchMath.serveSweepFraction(from, to, root, 1, 0) :: number
			expect.near(0.53 + 0.02 * f, 0.5406, 2e-3, "swept entry ~0.541 s")
		end
	)

	test("T-080 serve sweep rows at the centre +- (HitRadius +- 0.05), every direction", function()
		local root = CFrame.lookAt(Vector3.new(10, 3, -4), Vector3.new(10, 3, -10)) -- facing -Z, right = +X
		local centre, radius = TouchMath.serveHand(root, 1)
		expect.vecNear(centre - root.Position, Vector3.new(1.7, 2, -1.3), 1e-6, "offset facing -Z")
		for _, dir in
			{ Vector3.xAxis, -Vector3.xAxis, Vector3.yAxis, -Vector3.yAxis, Vector3.zAxis, -Vector3.zAxis }
		do
			local inP = centre + dir * (radius - 0.05)
			local outP = centre + dir * (radius + 0.05)
			expect.truthy(TouchMath.serveSweepHit(inP, inP, root, 1, 0), `inside {dir}`)
			expect.equal(TouchMath.serveSweepHit(outP, outP, root, 1, 0), false, `outside {dir}`)
			expect.truthy(TouchMath.serveSweepHit(outP, outP, root, 1, 1.0), `server tolerance 1.0 {dir}`)
			local far = centre + dir * (radius + 1.1)
			expect.equal(TouchMath.serveSweepHit(far, far, root, 1, 1.0), false, `1.1 outside, server {dir}`)
		end
	end)

	test(
		"A-044 serve sweep: falling ball only (rising Zone graze -> no hit, falling entry -> hit)",
		function()
			local root = CFrame.lookAt(Vector3.new(10, 3, -4), Vector3.new(10, 3, -10))
			local centre = TouchMath.serveHand(root, 1)
			local g, k = BallSim.feelFor("Toss")
			-- A vertical path 1.7 to the side of the centre: outside the plain sphere (1.5), inside the Zone one (1.725).
			local side = centre + Vector3.xAxis * 1.7
			local function at(vy: number): Trajectory.Trajectory
				return Trajectory.new(side, Vector3.new(0, vy, 0), T0, nil, g, k)
			end
			expect.equal(TouchMath.serveHittable(Vector3.new(0, 1, 0)), false, "rising")
			expect.equal(TouchMath.serveHittable(Vector3.zero), false, "apex (vy 0)")
			expect.truthy(TouchMath.serveHittable(Vector3.new(0, -0.01, 0)), "falling")
			expect.equal(
				TouchMath.serveTouch(at(8), T0, root, 1.15, 0),
				false,
				"rising graze with Zone, client tolerance"
			)
			expect.equal(
				TouchMath.serveTouch(at(8), T0, root, 1.15, 1.0),
				false,
				"rising graze with Zone, server"
			)
			expect.truthy(TouchMath.serveTouch(at(-2), T0, root, 1.15, 0), "falling entry with Zone")
			expect.truthy(
				TouchMath.serveTouch(at(-2), T0, root, 1.15, 1.0),
				"falling entry with Zone, server"
			)
			expect.equal(TouchMath.serveTouch(at(-2), T0, root, 1, 0), false, "falling, no Zone: 1.7 > 1.5")
			-- Client drawn-ball check: a frame step across the side point, entry time from the frame times.
			local rising, falling = at(8), at(-2)
			local dt = 1 / 60
			local rf = Trajectory.positionAt(rising, T0 - dt)
			local rt = Trajectory.positionAt(rising, T0 + dt)
			expect.equal(
				TouchMath.serveDrawnFraction(rf, rt, T0 - dt, T0 + dt, rising, root, 1.15),
				nil,
				"client: rising graze with Zone"
			)
			local ff = Trajectory.positionAt(falling, T0 - dt)
			local ft = Trajectory.positionAt(falling, T0 + dt)
			expect.truthy(
				TouchMath.serveDrawnFraction(ff, ft, T0 - dt, T0 + dt, falling, root, 1.15) ~= nil,
				"client: falling entry with Zone"
			)
			-- The real floater toss: the first entry (0.541 s) is after the apex (0.316 s), so it is still hit.
			local hold = TouchMath.serveHoldPoint(root)
			local toss = Trajectory.new(hold, TouchMath.floaterTossVelocity(root), T0, nil, g, k)
			expect.truthy(TouchMath.serveTouch(toss, T0 + 0.6, root, 1, 0), "real toss at 0.6 s")
			expect.truthy(TouchMath.serveTouch(toss, T0 + 0.6, root, 1.15, 0), "real toss at 0.6 s with Zone")
		end
	)

	test("foot fault boundary: Court.behindBaseline (T-063 baseline 61)", function()
		expect.truthy(Court.behindBaseline(-61.01, "A"), "-61.01 on A")
		expect.truthy(Court.behindBaseline(-61, "A"), "-61 (on the edge) on A")
		expect.equal(Court.behindBaseline(-60.99, "A"), false, "-60.99 on A")
		expect.equal(Court.behindBaseline(62, "A"), false, "+62 is not A's baseline")
		expect.truthy(Court.behindBaseline(62, "B"), "+62 on B")
		expect.equal(Court.behindBaseline(-62, "B"), false, "-62 is not B's baseline")
	end)

	test("a Toss is only hittable by its toucher with a Serve; a Serve needs a Toss", function()
		expect.equal(TouchMath.tossTouchReason("Toss", 7, 7, "Serve"), nil, "own serve hit")
		expect.equal(TouchMath.tossTouchReason("Toss", 7, 8, "Serve"), "toss", "other player's serve")
		expect.equal(TouchMath.tossTouchReason("Toss", 7, 8, "Receive"), "toss", "other player's receive")
		expect.equal(TouchMath.tossTouchReason("Toss", 7, 7, "Receive"), "toss", "own receive")
		expect.equal(TouchMath.tossTouchReason("Toss", 7, 7, "Spike"), "toss", "own spike on a floater toss")
		expect.equal(TouchMath.tossTouchReason("Toss", nil, 7, "Serve"), "toss", "foot-fault drop: nobody")
		expect.equal(TouchMath.tossTouchReason("Serve", 7, 8, "Receive"), nil, "receiving a serve")
		expect.equal(TouchMath.tossTouchReason("Receive", 7, 7, "Serve"), "not_toss", "serve on a pass")
		expect.equal(TouchMath.tossTouchReason(nil, nil, 7, "Serve"), nil, "no ball: no_ball decides")
	end)

	test(
		"A-045.1 serveFireFraction: fires at the hand's height (centre + FireAboveCentre), not the sphere top",
		function()
			local root = CFrame.lookAt(Vector3.new(10, 3, -4), Vector3.new(10, 3, -10))
			local centre = TouchMath.serveHand(root, 1)
			local g, k = BallSim.feelFor("Toss")
			local function falling(at: Vector3): Trajectory.Trajectory
				return Trajectory.new(at, Vector3.new(0, -10, 0), T0, nil, g, k)
			end
			-- A vertical drop through the centre: one frame from +0.5 to 0 above it crosses +0.25 halfway.
			local a, b = centre + Vector3.yAxis * 0.5, centre
			local traj = falling(a)
			local f = TouchMath.serveFireFraction(a, b, T0, T0 + 0.05, traj, root, 1)
			expect.near(f :: number, 0.5, 1e-9, "crossing +0.25 halfway")
			expect.near(a:Lerp(b, f :: number).Y, centre.Y + 0.25, 1e-9, "contact at the hand's height")
			-- Inside the sphere but still above the hand (+1.2 -> +0.8): not yet (the press waits).
			local hi, lo = centre + Vector3.yAxis * 1.2, centre + Vector3.yAxis * 0.8
			expect.truthy(
				TouchMath.serveDrawnFraction(hi, lo, T0, T0 + 0.05, falling(hi), root, 1) ~= nil,
				"in the sphere"
			)
			expect.equal(
				TouchMath.serveFireFraction(hi, lo, T0, T0 + 0.05, falling(hi), root, 1),
				nil,
				"above the hand"
			)
			-- Pressed after the crossing (the move starts below +0.25, inside): fires at once.
			local below = centre + Vector3.yAxis * 0.1
			expect.equal(
				TouchMath.serveFireFraction(below, centre, T0, T0 + 0.05, falling(below), root, 1),
				0,
				"late press fires at once"
			)
			-- A rising move through the same height never fires (falling only).
			local rising = Trajectory.new(b, Vector3.new(0, 10, 0), T0, nil, g, k)
			expect.equal(
				TouchMath.serveFireFraction(b, a, T0, T0 + 0.05, rising, root, 1),
				nil,
				"rising never fires"
			)
			-- Below the height but outside the sphere: nil.
			local out = centre + Vector3.new(2, 0.1, 0)
			expect.equal(
				TouchMath.serveFireFraction(
					out,
					out - Vector3.yAxis * 0.1,
					T0,
					T0 + 0.05,
					falling(out),
					root,
					1
				),
				nil,
				"outside"
			)
		end
	)

	test(
		"A-045.1 real floater toss at 60 Hz: the first fire frame's contact is within 0.25 of the sphere centre's height",
		function()
			local g, k = BallSim.feelFor("Toss")
			for _, mult in { 1, 1.15 } do
				local root = CFrame.lookAt(Vector3.new(-65.1, 3, 0), Vector3.new(0, 3, 0))
				local centre = TouchMath.serveHand(root, mult)
				local toss = Trajectory.new(
					TouchMath.serveHoldPoint(root),
					TouchMath.floaterTossVelocity(root),
					T0,
					nil,
					g,
					k
				)
				local dt = 1 / 60
				local contact: Vector3? = nil
				for i = 1, 120 do
					local t1, t2 = T0 + (i - 1) * dt, T0 + i * dt
					local a, b = Trajectory.positionAt(toss, t1), Trajectory.positionAt(toss, t2)
					local f = TouchMath.serveFireFraction(a, b, t1, t2, toss, root, mult)
					if f then
						contact = Trajectory.positionAt(toss, TouchMath.entryTime(t1, t2, f))
						-- The server test at that time still passes.
						expect.truthy(
							TouchMath.serveTouch(toss, TouchMath.entryTime(t1, t2, f), root, mult, 0),
							`server at fire x{mult}`
						)
						break
					end
				end
				expect.truthy(contact ~= nil, `fires x{mult}`)
				-- + 0.01: the fire point is found on the frame chord, the contact is on the arc (sag < 0.001 at 60 Hz).
				expect.near(
					(contact :: Vector3).Y,
					centre.Y,
					0.25 + 0.01,
					`contact Y near the centre x{mult}`
				)
			end
		end
	)

	test("R-043 tossRoot: client root trusted by distance and facing, else the server sample", function()
		local sample = CFrame.lookAt(Vector3.new(-65, 3, 0), Vector3.new(0, 3, 0)) -- facing +X
		local near = CFrame.lookAt(Vector3.new(-64, 3, 1), Vector3.new(0, 3, 10))
		local r, why = TouchMath.tossRoot(near, sample, 14, 60)
		expect.equal(r, near, "client root accepted")
		expect.equal(why, nil, "no reason")
		local far = CFrame.lookAt(Vector3.new(-40, 3, 0), Vector3.new(0, 3, 0))
		r, why = TouchMath.tossRoot(far, sample, 14, 60)
		expect.equal(r, sample, "too far -> sample")
		expect.equal(why, "root_mismatch", "too far reason")
		local turned = CFrame.lookAt(Vector3.new(-65, 3, 0), Vector3.new(-65, 3, -10)) -- facing -Z: 90 degrees off
		r, why = TouchMath.tossRoot(turned, sample, 14, 60)
		expect.equal(r, sample, "facing 90 off -> sample")
		expect.equal(why, "facing_mismatch", "facing reason")
		local fifty = CFrame.lookAt(
			Vector3.new(-65, 3, 0),
			Vector3.new(-65 + math.cos(math.rad(50)), 3, math.sin(math.rad(50)))
		)
		expect.equal((TouchMath.tossRoot(fifty, sample, 14, 60)), fifty, "50 degrees off is trusted")
		r, why = TouchMath.tossRoot(nil, sample, 14, 60)
		expect.equal(r, sample, "no claim -> sample")
		expect.equal(why, nil, "no claim, no reason")
	end)

	test(
		"R-043 a toss built from the client root passes that root's serve sphere centre (4 facings)",
		function()
			local g, k = BallSim.feelFor("Toss")
			for _, dir in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
				local pos = Vector3.new(-65.1, 3, 0)
				local root = CFrame.lookAt(pos, pos + dir)
				local centre = TouchMath.serveHand(root, 1)
				local toss = Trajectory.new(
					TouchMath.serveHoldPoint(root),
					TouchMath.floaterTossVelocity(root),
					T0,
					nil,
					g,
					k
				)
				local best = math.huge
				for i = 0, 2000 do
					local t = T0 + i * 0.0005
					if Trajectory.velocityAt(toss, t).Y < 0 then
						best = math.min(best, (Trajectory.positionAt(toss, t) - centre).Magnitude)
					end
				end
				expect.truthy(best < 0.05, `falls through the centre facing {dir} (closest {best})`)
			end
		end
	)

	test("R-033 Fix 2 serveTossGrounded / serveTossOrigin", function()
		local hip, half, slack = 2, 1, 0.5
		local ok, how = TouchMath.serveTossGrounded(true, nil, hip, half, slack)
		expect.equal(ok, true, "state grounded")
		expect.equal(how, "state", "state check")
		ok, how = TouchMath.serveTossGrounded(false, hip + half + 0.3, hip, half, slack)
		expect.equal(ok, true, "air state, ray gap hip + half + 0.3")
		expect.equal(how, "ray", "ray check")
		expect.equal(
			(TouchMath.serveTossGrounded(false, hip + half + 0.8, hip, half, slack)),
			false,
			"gap + 0.8"
		)
		expect.equal((TouchMath.serveTossGrounded(false, nil, hip, half, slack)), false, "no hit")
		-- Freefall with a stale FloorMaterial (not an input any more) and the floor 2 below the feet: refused.
		expect.equal(
			(TouchMath.serveTossGrounded(false, hip + half + 2, hip, half, slack)),
			false,
			"freefall, gap + 2"
		)
		local root = CFrame.lookAt(Vector3.new(-65, 4, 3), Vector3.new(0, 4, 10))
		expect.equal(TouchMath.serveTossOrigin(root, nil), root, "standY nil -> unchanged")
		local o = TouchMath.serveTossOrigin(root, 4 - 0.8)
		expect.vecNear(o.Position, Vector3.new(-65, 3.2, 3), 1e-9, "Y lowered 0.8, same X / Z")
		expect.vecNear(o.LookVector, root.LookVector, 1e-9, "same facing")
	end)

	test("R-064 Pass serveTossGroundRetry: re-check a failed ground check within the land buffer", function()
		local wait = 0.12
		-- Studio rows: the touchdown-frame report (gap 3.52-3.71) fails the ray (3.5) and the server state is still
		-- Freefall; one Heartbeat later the state is Landed / the next report is at rest.
		expect.equal(TouchMath.serveTossGroundRetry(10, 10, wait), true, "first failure -> wait")
		expect.equal(TouchMath.serveTossGroundRetry(10, 10 + 1 / 60, wait), true, "+1 frame")
		expect.equal(TouchMath.serveTossGroundRetry(10, 10 + 0.12, wait), true, "at the buffer")
		expect.equal(
			TouchMath.serveTossGroundRetry(10, 10 + 0.12 + 1 / 60, wait),
			false,
			"past the buffer -> refuse"
		)
		-- A toss pressed 0.30 s before a landing (no InputLogic pending toss) is still refused: still airborne at +0.12.
		local gap0 = 3 + 0.30 * 40 -- ~40 studs/s falling
		local at012 = gap0 - 0.12 * 40
		expect.equal(
			(TouchMath.serveTossGrounded(false, at012, 2, 1, 0.5)),
			false,
			"0.30 s early, still air at +0.12"
		)
		expect.equal(
			TouchMath.serveTossGroundRetry(10, 10.3, wait),
			false,
			"and the wait has run out by then"
		)
	end)
end
