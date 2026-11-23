--!strict
-- TouchMath (T-015). Real Config: Receive short 8 / long 26 / arc 12, receive box 7x3x7 forward 1 (T-021); ball radius 0.75.

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local G = 80
local T0 = 1000
local CONTACT = Vector3.new(0, 3, 0)

local function receive(
	pitch: number,
	errorDeg: number,
	power: number?
): (Trajectory.Trajectory, number, Vector3)
	local v0 = TouchMath.receiveVelocity(CONTACT, Vector3.xAxis, pitch, 1, errorDeg, G, power)
	local traj = Trajectory.new(CONTACT, v0, T0, nil, G)
	local landTime, landPos = Trajectory.landing(traj, BallSim.floorContactY())
	return traj, landTime, landPos
end

return function(test)
	test("receive, level camera, full charge: apex 15, lands at x 26 (y 0.75)", function()
		local traj, _, landPos = receive(0, 0)
		local apex = Trajectory.positionAt(traj, Trajectory.apexTime(traj))
		expect.near(apex.Y, 15, 1e-6, "apex y = contact 3 + ArcHeight 12")
		expect.near(landPos.Y, 0.75, 1e-6, "floor contact y")
		expect.vecNear(landPos, Vector3.new(26, 0.75, 0), 1e-4, "landing point")
	end)

	test("receive, pitch +-90: short pass lands at x 8", function()
		local _, _, up = receive(90, 0)
		expect.vecNear(up, Vector3.new(8, 0.75, 0), 1e-4, "pitch 90")
		local _, _, down = receive(-90, 0)
		expect.vecNear(down, Vector3.new(8, 0.75, 0), 1e-4, "pitch -90")
		local _, _, beyond = receive(200, 0)
		expect.vecNear(beyond, Vector3.new(8, 0.75, 0), 1e-4, "pitch clamped to 90")
	end)

	test("receive, pitch 45: halfway distance (17)", function()
		local _, _, landPos = receive(45, 0)
		expect.near(landPos.X, 17, 1e-4, "x")
	end)

	test("receive, error 10 deg: landing direction rotated 10 deg, same distance", function()
		local _, _, landPos = receive(0, 10)
		local flat = Vector3.new(landPos.X, 0, landPos.Z)
		expect.near(flat.Magnitude, 26, 1e-4, "distance unchanged")
		expect.near(math.deg(math.acos(flat.Unit:Dot(Vector3.xAxis))), 10, 1e-4, "angle from facing")
		-- Same convention as CFrame.Angles(0, rad, 0).
		local expected = CFrame.Angles(0, math.rad(10), 0):VectorToWorldSpace(Vector3.xAxis)
		expect.vecNear(flat.Unit, expected, 1e-6, "rotation direction")
	end)

	test("receive: power scales the distance, apex unchanged", function()
		local traj, _, landPos = receive(0, 0, 0.7)
		expect.near(landPos.X, 26 * 0.7, 1e-4, "x")
		expect.near(Trajectory.positionAt(traj, Trajectory.apexTime(traj)).Y, 15, 1e-6, "apex")
	end)

	test("receive with Receive ball feel (drag): apex 15, lands at x 26 / 8 / rotated 10 deg", function()
		local g, k = BallSim.feelFor("Receive")
		expect.truthy(k > 0, "receive feel has drag")
		local function dragReceive(pitch: number, errorDeg: number): (Trajectory.Trajectory, Vector3)
			local v0 = TouchMath.receiveVelocity(CONTACT, Vector3.xAxis, pitch, 1, errorDeg, g, 1, k)
			local traj = Trajectory.new(CONTACT, v0, T0, nil, g, k)
			local _, landPos = Trajectory.landing(traj, BallSim.floorContactY())
			return traj, landPos
		end
		local traj, level = dragReceive(0, 0)
		expect.near(
			Trajectory.positionAt(traj, Trajectory.apexTime(traj)).Y,
			15,
			1e-4,
			"apex 12 above contact"
		)
		expect.vecNear(level, Vector3.new(26, 0.75, 0), 1e-3, "level camera -> 26")
		local _, steep = dragReceive(90, 0)
		expect.vecNear(steep, Vector3.new(8, 0.75, 0), 1e-3, "pitch 90 -> 8")
		local _, rotated = dragReceive(0, 10)
		local flat = Vector3.new(rotated.X, 0, rotated.Z)
		expect.near(flat.Magnitude, 26, 1e-3, "distance unchanged")
		expect.near(math.deg(math.acos(flat.Unit:Dot(Vector3.xAxis))), 10, 1e-3, "rotated 10 deg")
	end)

	test("receive: yaw is flattened and normalised", function()
		local v0 = TouchMath.receiveVelocity(CONTACT, Vector3.new(0, 5, -3), 0, 1, 0, G)
		expect.near(v0.X, 0, 1e-9, "no X")
		expect.truthy(v0.Z < 0, "goes toward -Z")
		local ref = TouchMath.receiveVelocity(CONTACT, Vector3.new(0, 0, -1), 0, 1, 0, G)
		expect.vecNear(v0, ref, 1e-9, "same as the unit horizontal facing")
	end)

	test("receiveMaxErrorDegrees scales with 1 - charge", function()
		expect.near(TouchMath.receiveMaxErrorDegrees(1), 0, 1e-9, "charge 1")
		expect.near(
			TouchMath.receiveMaxErrorDegrees(0),
			Config.Receive.MaxAngularErrorDegrees,
			1e-9,
			"charge 0"
		)
		expect.near(
			TouchMath.receiveMaxErrorDegrees(0.5),
			Config.Receive.MaxAngularErrorDegrees / 2,
			1e-9,
			"0.5"
		)
		expect.near(TouchMath.receiveMaxErrorDegrees(5), 0, 1e-9, "clamped")
	end)

	test("pitchDegrees", function()
		expect.near(TouchMath.pitchDegrees(Vector3.new(1, 0, 0)), 0, 1e-9, "level")
		expect.near(TouchMath.pitchDegrees(Vector3.new(0, 2, 0)), 90, 1e-9, "up")
		expect.near(TouchMath.pitchDegrees(Vector3.new(1, -1, 0)), -45, 1e-5, "down 45")
		expect.near(TouchMath.pitchDegrees(Vector3.zero), 0, 1e-9, "zero vector")
	end)

	test(
		"T-021: receive box, tilt 0, facing +X, root (0,3,0): x [-2.5,4.5], y [1.5,4.5], z [-3.5,3.5]",
		function()
			local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
			local box, size = TouchMath.receiveBox(root, 1, 0)
			expect.vecNear(box.Position, Vector3.new(1, 3, 0), 1e-6, "centre")
			expect.vecNear(size, Vector3.new(7, 3, 7), 1e-9, "size (Width, Thickness, Length)")
			local function inBox(p: Vector3): boolean
				return TouchMath.segmentHitsBox(p, p, box, size, 0) ~= nil
			end
			expect.truthy(inBox(Vector3.new(4, 3, 3)), "(4,3,3) in")
			expect.truthy(not inBox(Vector3.new(4, 4.6, 0)), "(4,4.6,0) out")
			expect.truthy(inBox(Vector3.new(-2.49, 1.51, -3.49)), "near corner (-2.5, 1.5, -3.5) in")
			expect.truthy(inBox(Vector3.new(4.49, 4.49, 3.49)), "near corner (4.5, 4.5, 3.5) in")
			expect.truthy(not inBox(Vector3.new(-2.6, 3, 0)), "x -2.6 out")
			expect.truthy(not inBox(Vector3.new(4.6, 3, 0)), "x 4.6 out")
			expect.truthy(not inBox(Vector3.new(1, 1.4, 0)), "y 1.4 out")
			expect.truthy(not inBox(Vector3.new(1, 3, 3.6)), "z 3.6 out")
			expect.truthy(not inBox(Vector3.new(1, 3, -3.6)), "z -3.6 out")
		end
	)

	test("T-021: receive box follows root yaw only, Zone mult scales the size", function()
		-- Root pitched up and facing -Z: the box still looks along -Z (horizontal), centre 1 stud ahead.
		local root = CFrame.new(Vector3.new(5, 3, 5), Vector3.new(5, 4, 4))
		local box, size = TouchMath.receiveBox(root, 1.15, 0)
		expect.vecNear(box.Position, Vector3.new(5, 3, 4), 1e-6, "centre")
		expect.vecNear(box.LookVector, Vector3.new(0, 0, -1), 1e-6, "look horizontal")
		expect.vecNear(size, Vector3.new(7, 3, 7) * 1.15, 1e-9, "zone size")
	end)

	test(
		"T-021: receive box, tilt 30: point 3 studs along the length axis in, +1.6 along the normal out",
		function()
			local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
			local box, size = TouchMath.receiveBox(root, 1, 30)
			local c, s = math.cos(math.rad(30)), math.sin(math.rad(30))
			local onAxis = Vector3.new(0, 3, 0) + Vector3.xAxis * (1 + 3 * c) + Vector3.yAxis * (3 * s)
			expect.truthy(
				TouchMath.segmentHitsBox(onAxis, onAxis, box, size, 0) ~= nil,
				"on the length axis: in"
			)
			local normal = box.UpVector
			expect.vecNear(normal, Vector3.new(-s, c, 0), 1e-6, "thickness normal tilted back")
			local off = onAxis + normal * 1.6
			expect.truthy(
				TouchMath.segmentHitsBox(off, off, box, size, 0) == nil,
				"1.6 along the normal: out"
			)
			local inside = onAxis + normal * 1.4
			expect.truthy(
				TouchMath.segmentHitsBox(inside, inside, box, size, 0) ~= nil,
				"1.4 along the normal: in"
			)
			-- The front edge is higher than the back (BoxTiltFrontUp = true by default).
			expect.truthy(box.LookVector.Y > 0, "front edge up")
			expect.near(TouchMath.receiveTiltDegrees(), Config.Receive.BoxTiltFromFlat, 1e-9, "default tilt")
		end
	)

	test("T-021: swept hit with ball radius 0.75", function()
		expect.near(Config.Ball.Diameter / 2, 0.75, 1e-9, "ball radius")
		local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
		local a, b = Vector3.new(-10, 3, 0), Vector3.new(10, 3, 0)
		local box0, size0 = TouchMath.receiveBox(root, 1, 0)
		local box30, size30 = TouchMath.receiveBox(root, 1, 30)
		local r = Config.Ball.Diameter / 2
		expect.truthy(TouchMath.segmentHitsBox(a, b, box0, size0, r) ~= nil, "through, tilt 0")
		expect.truthy(TouchMath.segmentHitsBox(a, b, box30, size30, r) ~= nil, "through, tilt 30")
		local a6, b6 = Vector3.new(-10, 6, 0), Vector3.new(10, 6, 0)
		expect.truthy(TouchMath.segmentHitsBox(a6, b6, box0, size0, r) == nil, "y 6 > 4.5 + 0.75: miss")
		local a5, b5 = Vector3.new(-10, 5.2, 0), Vector3.new(10, 5.2, 0)
		expect.truthy(TouchMath.segmentHitsBox(a5, b5, box0, size0, r) ~= nil, "y 5.2 < 4.5 + 0.75: hit")
		-- Both endpoints outside the box on opposite sides (a frame skips over it): still a hit, first contact fraction.
		local frac = TouchMath.segmentHitsBox(a, b, box0, size0, r)
		expect.near(frac :: number, (-2.5 - r + 10) / 20, 1e-6, "first contact at x = -3.25")
		-- Segment that stops short of the box: miss.
		expect.truthy(
			TouchMath.segmentHitsBox(a, Vector3.new(-3.3, 3, 0), box0, size0, r) == nil,
			"stops short"
		)
		-- receiveSweepHit uses the configured tilt + ball radius + tolerance.
		expect.truthy(TouchMath.receiveSweepHit(a, b, root, 1, 0), "receiveSweepHit through")
		expect.near(
			TouchMath.receiveSweepFraction(a, b, root, 1, 0) :: number,
			TouchMath.segmentHitsBox(a, b, box30, size30, r) :: number,
			1e-9,
			"receiveSweepFraction = segmentHitsBox with the configured tilt"
		)
		local far = Vector3.new(1, 3, 5.0) -- z: 3.5 + 0.75 = 4.25 < 5 <= 4.25 + 1
		expect.truthy(not TouchMath.receiveSweepHit(far, far, root, 1, 0), "beside the box: out")
		expect.truthy(
			TouchMath.receiveSweepHit(far, far, root, 1, Config.Net.HitTolerance),
			"with tolerance 1: in"
		)
	end)

	test("T-022: receiveBox / setHitbox geometry (shared with the visualizer)", function()
		local root = Vector3.new(-10, 3, 0)
		local _, size = TouchMath.receiveBox(CFrame.new(root, root + Vector3.xAxis), 1.15)
		expect.vecNear(size, Vector3.new(7, 3, 7) * 1.15, 1e-9, "receive size x 1.15")
		local sc, sr = TouchMath.setHitbox(root, 1)
		expect.vecNear(sc, Vector3.new(-10, 6, 0), 1e-9, "set centre")
		expect.near(sr, 5, 1e-9, "set radius")
	end)
	test("R-003 probe: t = landTime - 0.05 arriving at landTime + 0.08 is accepted", function()
		local old, landTime = receive(0, 0)
		local arrival = landTime + 0.08
		expect.truthy(
			not BallSim.landingFinal(landTime, arrival),
			"landing not final during the grace window"
		)
		local t = TouchMath.rewindTime(landTime - 0.05, arrival)
		expect.near(t, landTime - 0.05, 1e-9, "within MaxRewind, not clamped")
		expect.equal(TouchMath.touchWindowReason(t, old.t0, landTime, old.t0), nil, "accepted")
		expect.truthy(
			BallSim.landingFinal(landTime, landTime + Config.Net.LandingGrace),
			"final after the grace"
		)
	end)

	test("R-003: touch window rejects t at/after landing and stale trajectories", function()
		expect.equal(TouchMath.touchWindowReason(10, 9, 10, 9), "no_ball", "t == landTime")
		expect.equal(TouchMath.touchWindowReason(10.05, 9, 10, 9), "no_ball", "t after landTime")
		expect.equal(TouchMath.touchWindowReason(9, 9, 10, 9), "stale", "trajectory started at t")
		expect.equal(TouchMath.touchWindowReason(9.5, 9, 10, 9), nil, "inside the window")
		expect.equal(
			TouchMath.rewindTime(0, 100),
			100 - Config.Net.MaxRewind,
			"old claim clamped to MaxRewind"
		)
		expect.equal(TouchMath.rewindTime(200, 100), 100, "future claim clamped to now")
	end)

	test("R-004: a touch before the trajectory was issued is stale (first valid touch wins)", function()
		expect.equal(TouchMath.touchWindowReason(10.1, 10.0, 12, 10.2), "stale", "t between t0 and issuedAt")
		expect.equal(TouchMath.touchWindowReason(10.25, 10.0, 12, 10.2), nil, "t after issuedAt")
		expect.equal(TouchMath.touchWindowReason(10.1, 10.0, 12, 10.0), nil, "bounce/launch: issuedAt = t0")
		expect.equal(TouchMath.touchWindowReason(12.0, 10.0, 12, 10.2), "no_ball", "no_ball checked first")
	end)

	test("R-003: new trajectory starts at the rewound contact, continuous and above the floor", function()
		local old, landTime = receive(0, 0)
		local t = landTime - 0.05
		local contact = Trajectory.positionAt(old, t)
		expect.truthy(contact.Y > BallSim.floorContactY(), "rewound contact is above the floor")
		local g, k = BallSim.feelFor("Receive")
		local v0 = TouchMath.receiveVelocity(contact, Vector3.xAxis, 0, 1, 0, g, 1, k)
		local new = Trajectory.new(contact, v0, t, nil, g, k)
		expect.near(
			(Trajectory.positionAt(new, t) - contact).Magnitude,
			0,
			1e-9,
			"starts at the contact at t"
		)
		local seen = Trajectory.positionAt(new, landTime + 0.08)
		expect.truthy(seen.Y > contact.Y, "at arrival time the ball is already rising from the contact")
	end)

	test("T-017: buildReceive = rewound contact + receiveVelocity under Receive feel", function()
		local old, landTime = receive(0, 0)
		local t = landTime - 0.3
		local aim = Vector3.new(1, 0.2, 0).Unit
		local built = TouchMath.buildReceive(old, t, Vector3.new(2, 5, 0), aim, 7, 0.9)
		local contact = Trajectory.positionAt(old, t)
		local g, k = BallSim.feelFor("Receive")
		local v0 =
			TouchMath.receiveVelocity(contact, Vector3.xAxis, TouchMath.pitchDegrees(aim), 1, 7, g, 0.9, k)
		expect.equal(built.t0, t, "t0 = touch time")
		expect.vecNear(built.p0, contact, 1e-9, "p0 = old path at t")
		expect.vecNear(built.v0, v0, 1e-9, "v0")
		expect.equal(built.gravity, g, "Receive gravity")
		expect.equal(built.drag, k, "Receive drag")
	end)

	test("T-017: client prediction (error 0) matches the server's error-free receive exactly", function()
		local old, landTime = receive(0, 0)
		local t = landTime - 0.4
		local aim = Vector3.new(1, -0.1, 0.3).Unit
		local server = TouchMath.buildReceive(old, t, Vector3.xAxis, aim, 0, 1)
		local client = TouchMath.buildReceive(old, t, Vector3.xAxis, aim, 0, 1)
		for _, dt in { 0, 0.1, 0.15, 0.5, 1 } do
			expect.near(
				(Trajectory.positionAt(server, t + dt) - Trajectory.positionAt(client, t + dt)).Magnitude,
				0,
				1e-9,
				`same path at +{dt} s`
			)
		end
		-- Rewound facing on the server vs current facing on the client differ a little: still well under 0.5 stud
		-- at the time the server's answer arrives (150 ms latency).
		local turned = TouchMath.rotateYaw(Vector3.xAxis, 2)
		local clientTurned = TouchMath.buildReceive(old, t, turned, aim, 0, 1)
		local gap = (Trajectory.positionAt(server, t + 0.15) - Trajectory.positionAt(clientTurned, t + 0.15)).Magnitude
		expect.truthy(gap < 0.5, `2 deg facing difference -> {gap} studs at +0.15 s`)
	end)

	test("T-017: predictTouchPower mirrors SpendForTouch x Zone power", function()
		local cost = Config.Stamina.ReceiveCost
		local z = Config.Zone
		local ex = Config.Stamina.ExhaustedPowerMultiplier
		expect.equal(TouchMath.predictTouchPower(100, cost, false), 1, "full stamina")
		expect.equal(TouchMath.predictTouchPower(cost, cost, false), 1, "exactly enough")
		expect.equal(TouchMath.predictTouchPower(cost - 0.01, cost, false), ex, "short -> exhausted power")
		expect.near(TouchMath.predictTouchPower(100, cost, true), z.PowerMultiplier, 1e-12, "Zone power")
		local zoneCost = cost * z.StaminaCostMultiplier
		expect.near(
			TouchMath.predictTouchPower(zoneCost, cost, true),
			z.PowerMultiplier,
			1e-12,
			"Zone cost reduction"
		)
		expect.near(
			TouchMath.predictTouchPower(zoneCost - 0.01, cost, true),
			ex * z.PowerMultiplier,
			1e-12,
			"Zone, short"
		)
	end)
	-- T-018 Set. Real Config: short 6 / long 18, target net top 7.5 + 4 = 11.5, travel 1.1 s, hitbox r 5 up 3.
	local SET_CONTACT = Vector3.new(-8, 9, 0)
	local function setOld(): Trajectory.Trajectory
		-- A live ball that is at SET_CONTACT at T0 + 0.5 (plain drop-in from above).
		local g, k = BallSim.feelFor("Receive")
		local start = SET_CONTACT + Vector3.new(-3, 6, 0)
		local v0 = BallSim.solveLaunch(start, SET_CONTACT, 0.5, g, k)
		return Trajectory.new(start, v0, T0, nil, g, k)
	end

	test("set F, camera yaw +X pitch 0: passes (10, 11.5, 0) at t0 + 1.1", function()
		local old = setOld()
		local t = T0 + 0.5
		expect.vecNear(Trajectory.positionAt(old, t), SET_CONTACT, 1e-9, "old trajectory at contact")
		local traj = TouchMath.buildSet(old, t, Vector3.xAxis, Vector3.xAxis, false, 1)
		expect.vecNear(traj.p0, SET_CONTACT, 1e-9, "starts at the contact")
		expect.near(traj.t0, t, 1e-12, "t0 = t")
		expect.vecNear(Trajectory.positionAt(traj, t + 1.1), Vector3.new(10, 11.5, 0), 1e-4, "target")
		local g, k = BallSim.feelFor("Set")
		expect.near(traj.gravity, g, 1e-12, "Set gravity")
		expect.near(traj.drag, k, 1e-12, "Set drag")
	end)

	test("set R, same camera: passes (-26, 11.5, 0)", function()
		local old = setOld()
		local t = T0 + 0.5
		local traj = TouchMath.buildSet(old, t, Vector3.xAxis, Vector3.xAxis, true, 1)
		expect.vecNear(Trajectory.positionAt(traj, t + 1.1), Vector3.new(-26, 11.5, 0), 1e-4, "back target")
	end)

	test("set pitch 60 -> distance 10; power scales; facing fallback", function()
		expect.near(TouchMath.setDistance(60), 10, 1e-9, "pitch 60")
		expect.near(TouchMath.setDistance(-60), 10, 1e-9, "pitch -60")
		expect.near(TouchMath.setDistance(0), 18, 1e-9, "level")
		expect.near(TouchMath.setDistance(90), 6, 1e-9, "straight up")
		local old = setOld()
		local t = T0 + 0.5
		local aim60 = Vector3.new(math.cos(math.rad(60)), math.sin(math.rad(60)), 0)
		local traj = TouchMath.buildSet(old, t, Vector3.xAxis, aim60, false, 1)
		expect.vecNear(Trajectory.positionAt(traj, t + 1.1), Vector3.new(2, 11.5, 0), 1e-4, "pitch 60 target")
		local weak = TouchMath.buildSet(old, t, Vector3.xAxis, Vector3.xAxis, false, 0.7)
		expect.vecNear(
			Trajectory.positionAt(weak, t + 1.1),
			Vector3.new(-8 + 18 * 0.7, 11.5, 0),
			1e-4,
			"power 0.7"
		)
		-- Camera straight up: facing (+Z) is used; R reverses it.
		expect.vecNear(
			TouchMath.setDirection(Vector3.yAxis, Vector3.zAxis, false),
			Vector3.zAxis,
			1e-12,
			"fallback F"
		)
		expect.vecNear(
			TouchMath.setDirection(Vector3.yAxis, Vector3.zAxis, true),
			-Vector3.zAxis,
			1e-12,
			"fallback R"
		)
	end)

	test("set hitbox: sphere r 5 centred 3 above the root, Zone mult + tolerance", function()
		local root = Vector3.new(0, 3, 0) -- centre (0, 6, 0)
		expect.truthy(TouchMath.inSetHitbox(Vector3.new(0, 11, 0), root, 1, 0), "on the edge above")
		expect.equal(TouchMath.inSetHitbox(Vector3.new(0, 11.1, 0), root, 1, 0), false, "just outside")
		expect.truthy(TouchMath.inSetHitbox(Vector3.new(0, 11.7, 0), root, 1.15, 0), "Zone 5.75")
		expect.truthy(TouchMath.inSetHitbox(Vector3.new(0, 12, 0), root, 1, 1), "tolerance 1")
		expect.equal(TouchMath.inSetHitbox(Vector3.new(5.1, 6, 0), root, 1, 0), false, "sideways outside")
	end)
end
