--!strict
-- TouchMath (T-015). Real Config: Receive short 12 / long 39 (T-040) / arc 16 (T-032), receive box 9.2 x 1.6 x 6 centred, tilt -30 (T-037); ball radius 0.75.

local BallChain = require("../src/shared/BallChain")
local BallSim = require("../src/shared/BallSim")
local FLOOR_Y = BallSim.floorContactY() -- T-141: the ball centre on the floor (= the radius, 0.75 before)
local Config = require("../src/shared/Config")
local FreezeClock = require("../src/shared/FreezeClock")
local TechniqueMath = require("../src/shared/TechniqueMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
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

-- T-229: the receive numbers a ReceivePre227 row asserts, per scene (L / S = level / pitch-90 distance, A = ArcHeight,
-- half = the pitch-45 distance, g / k = the Receive feel, vy / flight = the level full receive's launch and flight,
-- charged = buildReceive's five landing x, floorPower = a power that floors the charge-0 apex at MinApex, light = the
-- charge 0.3 / power 0.8 apex)
type Scene = {
	L: number,
	S: number,
	A: number,
	Asteep: number, -- T-242: the apex at a straight up / down look (A at level)
	half: number,
	g: number,
	k: number,
	vy: number,
	flight: number,
	charged: { number },
	floorPower: number,
	light: number,
}
local PINNED_RECEIVE: Scene = table.freeze({
	L = 52.9,
	S = 16.3,
	A = 16,
	Asteep = 16, -- T-242: one apex at every pitch then
	half = 34.6,
	g = 80,
	k = 0.2,
	vy = 52.752,
	flight = 1.307,
	charged = { 52.9, 37.03, 21.16, 22.218, 6.52 },
	floorPower = 0.25,
	light = 7.424,
})
local LIVE_RECEIVE: Scene = table.freeze({
	L = 83.333,
	S = 18.3,
	A = 38.55815, -- T-244 re-fit for the new box's contact y 3.95 (T-242 39.057315; T-227's one 40.598)
	Asteep = 41.666579, -- T-244 re-fit (T-242 42.167484): the straight-down apex (2.45 s)
	half = 50.8165,
	g = 57.8, -- 80 x 0.85^2 (today's TimeScale; the pinned row runs at 1 under BallTime1)
	k = 0.17, -- 0.2 x 0.85
	vy = 71.2028, -- T-244 re-fit (T-242 71.6914; was 73.183)
	flight = 2.3452, -- T-244: from this row's contact y 3; the human's level 2.36 s is exact from the new box's contact y 3.95 (tests/ReceiveFit). T-242 2.36 (was 2.405, the T-227 mean)
	charged = { 83.333, 58.3331, 33.3332, 34.99986, 7.32 },
	floorPower = 0.1,
	light = 18.4007, -- T-244: receiveArc(31.81°) 39.6568 x 0.464 (the row's aim pitch; T-242 18.632593, T-227 18.837472)
})
local RECEIVE_OLD = table.freeze({
	["Receive.LongDistance"] = 52.9,
	["Receive.ShortDistance"] = 16.3,
	["Receive.ArcHeight"] = 16,
	["Receive.ArcHeightSteep"] = 16, -- T-242: pitch-free apex, as then
})
local PAIR_ROWS: { [string]: (P: Scene) -> () } = {}

return function(test)
	-- T-244: the receive-box geometry rows below pin the box math on the slab they were written for (centred on the root,
	-- Thickness 1.6; tests/HitPre244); the human's box (forward 0.55, up 0.95, Thickness 3.9) has its own row.
	test = require("./HitPre244")(test, {
		"R-006 / T-037: receive box, tilt 0, facing +X, root (0,3,0): x [-3,3], y [2.2,3.8], z [-4.6,4.6]",
		"R-006: receive box follows root yaw only, Zone mult scales the size",
		"R-006 / T-037: receive box, tilt -30: point 2.4 along the length axis in, 0.9 along the normal out",
		"R-006: swept receive hit with ball radius 0.9375 (T-141; was 0.75)",
		"T-022 / R-007: receiveBox / setBox geometry (shared with the visualizer)",
		"T-037: receive box x2: tilted AABB Y extent 4.386, depth 5.996",
		"R-006: receive slab crossed between two frames -> entry-time clientTime hits on the server",
	})
	test = require("./BallTime1")(test, {
		"receive, level camera, full charge: apex 19, lands at x 52.9 (floor contact y, T-141) (T-063; was 39)",
		"receive, pitch +-90: short pass lands at x 16.3 (T-063; was 12)",
		"receive with Receive ball feel (drag): apex 19, lands at x 52.9 / 16.3 / rotated 10 deg (T-063)",
		"T-032 / T-155: ArcHeight 16 under the one-ball drag: launch vy 52.752, apex 19, flight 1.307 s, lands x 52.9 (T-063)",
		"R-006: swept receive hit with ball radius 0.9375 (T-141; was 0.75)",
		"T-037: a ball passing 4.0 studs to the side at chest height hits, 5.6 misses (T-141: radius 0.9375; was 5.5 at 0.75)",
		"T-033 / T-153: buildReceive distance scales with charge (Receive drag), apex = contact + 16 x lerp(0.4, 1, charge) x power",
		"set F, camera yaw +X pitch 0: passes (28.6, 14.4, 0) at t0 + 1.1 (T-063; was 19)",
		"set R, same camera: passes (-44.6, 14.4, 0) (T-063; was -35)",
		"set pitch 60 -> distance 20.333; power scales; facing fallback (T-063; was 15)",
		"T-019: spike charge 1, aim (1,-0.3,0), power 1 -> |v0| MaxSpeed along aim",
		"T-019: spike speed lerps 60..140, scales with power, charge from hold time",
		"T-019: feint target follows the yaw, goes straight across when aimed away",
		"T-153: charge 1, power 1 = the pre-T-153 receive bit for bit (apex ArcHeight, same launch, same path)",
	})
	-- T-227: these rows run on the pre-T-227 receive (52.9 / 16.3 / 16; tests/ReceivePre227); ReceiveFit.spec checks the new one
	test = require("./ReceivePre227")(test, {
		"receive, level camera, full charge: apex 19, lands at x 52.9 (floor contact y, T-141) (T-063; was 39)",
		"receive, pitch +-90: short pass lands at x 16.3 (T-063; was 12)",
		"receive, pitch 45: halfway distance (34.6) (T-063; was 25.5)",
		"receive, error 10 deg: landing direction rotated 10 deg, same distance",
		"receive: power scales the distance and (T-153) the apex",
		"receive with Receive ball feel (drag): apex 19, lands at x 52.9 / 16.3 / rotated 10 deg (T-063)",
		"T-032 / T-155: ArcHeight 16 under the one-ball drag: launch vy 52.752, apex 19, flight 1.307 s, lands x 52.9 (T-063)",
		"T-033 / T-153: buildReceive distance scales with charge (Receive drag), apex = contact + 16 x lerp(0.4, 1, charge) x power",
		"T-153: receiveApex = ArcHeight 16 x lerp(ArcAtZeroCharge 0.4, 1, clamp(charge)) x power, >= MinApex 2",
		"T-153: client prediction = server path at a light charge (one builder, same charge + power)",
	})
	-- T-229: each ReceivePre227 row is a function of its receive numbers; the pinned row runs the pre-T-227 scene (under
	-- the pin), its twin "<name> (live ball)" the same assertions on today's T-227 receive. The live numbers are written
	-- out (not read back from Config): Long 83.333 / Short 18.3 / ArcHeight 38.55815 (tests/ReceiveFit's fit, T-244), and the
	-- level full receive's flight 2.36 s at TimeScale 0.85 (the human's, T-242; was the T-227 mean 2.405 on 40.598). The pinned
	-- rows also run at Ball.TimeScale 1 where tests/BallTime1 lists them; the twins run at today's scale.
	local function pair(name: string, fn: (P: Scene) -> ())
		PAIR_ROWS[name] = fn
		test(name, function()
			fn(PINNED_RECEIVE)
		end)
		test(`{name} (live ball)`, function()
			fn(LIVE_RECEIVE)
		end)
	end
	-- T-229 cross-check (the twins' mutant): every row run on the other receive fails, so each scene binds its numbers
	test(
		"T-229 mutation: each receive row fails on the other receive's numbers (pinned row on today's, twin on the old)",
		function()
			local caught, total = 0, 0
			local rows = 0
			for _, run in PAIR_ROWS do
				rows += 1
				total += 2
				local okLiveOnOld = pcall(function()
					Tune.withOverrides(RECEIVE_OLD, run, LIVE_RECEIVE)
				end)
				local okOldOnLive = pcall(run, PINNED_RECEIVE)
				if not okLiveOnOld then
					caught += 1
				end
				if not okOldOnLive then
					caught += 1
				end
			end
			expect.equal(rows, 10, "ten receive rows")
			expect.equal(caught, total, "every crossed run fails")
		end
	)
	-- T-229 code mutant: receiveApex ignores the power (the T-153 apex rule) -> the four apex-by-power twins fail
	test("T-229 mutation: receiveApex ignoring the power fails the apex-by-power live twins", function()
		local was = TouchMath.receiveApex
		TouchMath.receiveApex = function(charge: number, _power: number?): number
			return was(charge, 1)
		end
		local survived = {}
		for _, name in
			{
				"receive: power scales the distance and (T-153) the apex",
				"T-033 / T-153: buildReceive distance scales with charge (Receive drag), apex = contact + 16 x lerp(0.4, 1, charge) x power",
				"T-153: receiveApex = ArcHeight 16 x lerp(ArcAtZeroCharge 0.4, 1, clamp(charge)) x power, >= MinApex 2",
				"T-153: client prediction = server path at a light charge (one builder, same charge + power)",
			}
		do
			local run = PAIR_ROWS[name]
			if run == nil or pcall(run, LIVE_RECEIVE) then
				table.insert(survived, name)
			end
		end
		TouchMath.receiveApex = was
		expect.equal(#survived, 0, `survived: {table.concat(survived, " | ")}`)
	end)
	pair(
		"receive, level camera, full charge: apex 19, lands at x 52.9 (floor contact y, T-141) (T-063; was 39)",
		function(P: Scene)
			local traj, _, landPos = receive(0, 0)
			local apex = Trajectory.positionAt(traj, Trajectory.apexTime(traj))
			expect.near(apex.Y, 3 + P.A, 1e-5, `apex y = contact 3 + ArcHeight {P.A}`) -- T-244: 1e-5 = float32 at ~41.6 (was 1e-6)
			expect.near(landPos.Y, FLOOR_Y, 1e-6, "floor contact y")
			expect.vecNear(landPos, Vector3.new(P.L, FLOOR_Y, 0), 1e-4, "landing point")
		end
	)

	pair("receive, pitch +-90: short pass lands at x 16.3 (T-063; was 12)", function(P: Scene)
		local _, _, up = receive(90, 0)
		expect.vecNear(up, Vector3.new(P.S, FLOOR_Y, 0), 1e-4, "pitch 90")
		local _, _, down = receive(-90, 0)
		expect.vecNear(down, Vector3.new(P.S, FLOOR_Y, 0), 1e-4, "pitch -90")
		local _, _, beyond = receive(200, 0)
		expect.vecNear(beyond, Vector3.new(P.S, FLOOR_Y, 0), 1e-4, "pitch clamped to 90")
	end)

	pair("receive, pitch 45: halfway distance (34.6) (T-063; was 25.5)", function(P: Scene)
		local _, _, landPos = receive(45, 0)
		expect.near(landPos.X, P.half, 1e-4, "x")
	end)

	pair("receive, error 10 deg: landing direction rotated 10 deg, same distance", function(P: Scene)
		local _, _, landPos = receive(0, 10)
		local flat = Vector3.new(landPos.X, 0, landPos.Z)
		expect.near(flat.Magnitude, P.L, 1e-4, "distance unchanged")
		expect.near(math.deg(math.acos(flat.Unit:Dot(Vector3.xAxis))), 10, 1e-4, "angle from facing")
		-- Same convention as CFrame.Angles(0, rad, 0).
		local expected = CFrame.Angles(0, math.rad(10), 0):VectorToWorldSpace(Vector3.xAxis)
		expect.vecNear(flat.Unit, expected, 1e-6, "rotation direction")
	end)

	pair("receive: power scales the distance and (T-153) the apex", function(P: Scene)
		local traj, _, landPos = receive(0, 0, 0.7)
		expect.near(landPos.X, P.L * 0.7, 1e-4, "x")
		expect.near(
			Trajectory.positionAt(traj, Trajectory.apexTime(traj)).Y,
			3 + P.A * 0.7,
			1e-5,
			`apex 3 + {P.A} x 0.7`
		)
	end)

	pair(
		"receive with Receive ball feel (drag): apex 19, lands at x 52.9 / 16.3 / rotated 10 deg (T-063)",
		function(P: Scene)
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
				3 + P.A,
				1e-4,
				`apex {P.A} above contact`
			)
			expect.vecNear(level, Vector3.new(P.L, FLOOR_Y, 0), 1e-3, `level camera -> {P.L}`)
			local _, steep = dragReceive(90, 0)
			expect.vecNear(steep, Vector3.new(P.S, FLOOR_Y, 0), 1e-3, `pitch 90 -> {P.S}`)
			local _, rotated = dragReceive(0, 10)
			local flat = Vector3.new(rotated.X, 0, rotated.Z)
			expect.near(flat.Magnitude, P.L, 1e-3, "distance unchanged")
			expect.near(math.deg(math.acos(flat.Unit:Dot(Vector3.xAxis))), 10, 1e-3, "rotated 10 deg")
		end
	)

	pair(
		"T-032 / T-155: ArcHeight 16 under the one-ball drag: launch vy 52.752, apex 19, flight 1.307 s, lands x 52.9 (T-063)",
		function(P: Scene)
			local g, k = BallSim.feelFor("Receive")
			expect.near(
				g,
				P.g,
				1e-9,
				"Receive gravity = Ball.Gravity x TimeScale^2 (T-155 one ball; was 80 x 0.95)"
			)
			expect.near(k, P.k, 1e-9, "Receive drag = Ball.Drag x TimeScale (T-155; was 0.22)")
			expect.near(BallSim.apexLaunchSpeed(P.A, P.g, P.k), P.vy, 0.01, "launch vy (51.689 before T-155)")
			local v0 = TouchMath.receiveVelocity(CONTACT, Vector3.xAxis, 0, 1, 0, g, 1, k)
			local traj = Trajectory.new(CONTACT, v0, T0, nil, g, k)
			local apex = Trajectory.positionAt(traj, Trajectory.apexTime(traj))
			expect.near(apex.Y, 3 + P.A, 1e-3, `apex = contact 3 + {P.A}`)
			local landTime, landPos = Trajectory.landing(traj, BallSim.floorContactY())
			expect.near(
				landTime - T0,
				P.flight,
				0.01,
				"flight time to the floor contact y (1.345 before T-155)"
			)
			expect.vecNear(landPos, Vector3.new(P.L, FLOOR_Y, 0), 1e-3, "landing unchanged")
		end
	)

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
		"R-006 / T-037: receive box, tilt 0, facing +X, root (0,3,0): x [-3,3], y [2.2,3.8], z [-4.6,4.6]",
		function()
			local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
			local box, size = TouchMath.receiveBox(root, 1, 0)
			expect.vecNear(box.Position, Vector3.new(0, 3, 0), 1e-6, "centred on the body")
			expect.vecNear(size, Vector3.new(9.2, 1.6, 6), 1e-9, "size (Width, Thickness, Length)")
			local function inBox(p: Vector3): boolean
				return TouchMath.segmentHitsBox(p, p, box, size, 0) ~= nil
			end
			expect.truthy(inBox(Vector3.new(2, 3.6, 4)), "(2,3.6,4) in")
			expect.truthy(inBox(Vector3.new(-2.99, 2.21, -4.59)), "near corner (-3, 2.2, -4.6) in")
			expect.truthy(inBox(Vector3.new(2.99, 3.79, 4.59)), "near corner (3, 3.8, 4.6) in")
			expect.truthy(not inBox(Vector3.new(-3.1, 3, 0)), "x -3.1 out")
			expect.truthy(not inBox(Vector3.new(3.1, 3, 0)), "x 3.1 out")
			expect.truthy(not inBox(Vector3.new(0, 2.1, 0)), "y 2.1 out")
			expect.truthy(not inBox(Vector3.new(0, 3.9, 0)), "y 3.9 out")
			expect.truthy(not inBox(Vector3.new(0, 3, 4.7)), "z 4.7 out")
			expect.truthy(not inBox(Vector3.new(0, 3, -4.7)), "z -4.7 out")
		end
	)

	test(
		"T-244: the human's receive box: centre 0.55 forward + 0.95 up of the root, 9.2 x 3.9 x 6, yaw only",
		function()
			local R = Config.Receive
			expect.near(R.BoxForward, 0.55, 1e-12, "BoxForward (human 9:58 PM Dec 7, was 0)")
			expect.near(R.BoxUp, 0.95, 1e-12, "BoxUp (was 0)")
			expect.near(R.BoxSize.Thickness, 3.9, 1e-12, "Thickness (was 1.6)")
			expect.near(R.BoxSize.Width, 9.2, 1e-12, "Width kept")
			expect.near(R.BoxSize.Length, 6, 1e-12, "Length kept")
			expect.near(R.BoxSide, 0, 1e-12, "BoxSide kept")
			-- facing -Z, the root pitched up: the offset is along the horizontal facing and world up
			local root = CFrame.new(Vector3.new(5, 3, 5), Vector3.new(5, 4, 4))
			local box, size = TouchMath.receiveBox(root, 1, 0)
			expect.vecNear(box.Position, Vector3.new(5, 3 + 0.95, 5 - 0.55), 1e-5, "centre")
			expect.vecNear(size, Vector3.new(9.2, 3.9, 6), 1e-5, "size (Width, Thickness, Length)")
			local _, zs = TouchMath.receiveBox(root, 1.15, 0)
			expect.vecNear(zs, Vector3.new(9.2, 3.9, 6) * 1.15, 1e-5, "Zone size")
			-- tilt 0: in at the faces' insides, out just past them (y [3.95 -+ 1.95], z [4.45 -+ 3])
			local function inBox(p: Vector3): boolean
				return TouchMath.segmentHitsBox(p, p, box, size, 0) ~= nil
			end
			expect.truthy(inBox(Vector3.new(5, 5.85, 4.45)), "y 5.85 in")
			expect.truthy(not inBox(Vector3.new(5, 5.95, 4.45)), "y 5.95 out")
			expect.truthy(inBox(Vector3.new(5, 2.05, 4.45)), "y 2.05 in")
			expect.truthy(not inBox(Vector3.new(5, 1.95, 4.45)), "y 1.95 out")
			expect.truthy(inBox(Vector3.new(5, 3.95, 1.5)), "z 1.5 (front face 1.45) in")
			expect.truthy(not inBox(Vector3.new(5, 3.95, 1.4)), "z 1.4 out")
			expect.truthy(not inBox(Vector3.new(5, 3.95, 7.5)), "z 7.5 (back face 7.45) out")
			-- the pre-T-244 slab (centred on the root, 1.6 thick) misses y 5.85: the mutant of the new numbers
			Tune.withOverrides(
				{ ["Receive.BoxUp"] = 0, ["Receive.BoxForward"] = 0, ["Receive.BoxSize.Thickness"] = 1.6 },
				function()
					local b0, s0 = TouchMath.receiveBox(root, 1, 0)
					expect.truthy(
						TouchMath.segmentHitsBox(
							Vector3.new(5, 5.85, 4.45),
							Vector3.new(5, 5.85, 4.45),
							b0,
							s0,
							0
						) == nil,
						"old slab: y 5.85 out"
					)
				end
			)
		end
	)

	test("R-006: receive box follows root yaw only, Zone mult scales the size", function()
		-- Root pitched up and facing -Z: the box still looks along -Z (horizontal), centred on the root.
		local root = CFrame.new(Vector3.new(5, 3, 5), Vector3.new(5, 4, 4))
		local box, size = TouchMath.receiveBox(root, 1.15, 0)
		expect.vecNear(box.Position, Vector3.new(5, 3, 5), 1e-6, "centre")
		expect.vecNear(box.LookVector, Vector3.new(0, 0, -1), 1e-6, "look horizontal")
		expect.vecNear(size, Vector3.new(9.2, 1.6, 6) * 1.15, 1e-9, "zone size")
		expect.vecNear(size, Vector3.new(10.58, 1.84, 6.9), 1e-5, "zone size (10.58, 1.84, 6.9)")
	end)

	-- Front / back edge midpoints of a receive box (box local -Z is the facing).
	local function edgeMidpoints(box: CFrame, size: Vector3): (Vector3, Vector3)
		return box.Position + box.LookVector * (size.Z / 2), box.Position - box.LookVector * (size.Z / 2)
	end

	test("R-006: configured tilt is front edge LOW, back edge high (facing +X)", function()
		local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
		expect.equal(Config.Receive.BoxTiltFrontUp, false, "BoxTiltFrontUp = false")
		expect.near(TouchMath.receiveTiltDegrees(), -Config.Receive.BoxTiltFromFlat, 1e-9, "signed tilt -30")
		local box, size = TouchMath.receiveBox(root, 1)
		local front, back = edgeMidpoints(box, size)
		expect.truthy(front.X > back.X, "front edge is the +X (facing) edge")
		expect.truthy(front.Y < back.Y, "front edge lower than back edge")
		expect.near(back.Y - front.Y, 6 * math.sin(math.rad(30)), 1e-6, "height difference L sin 30")
	end)

	test("R-006: tilt sign pinned both ways: -30 front low, +30 front high", function()
		local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
		local boxDown, sizeDown = TouchMath.receiveBox(root, 1, -30)
		local f1, b1 = edgeMidpoints(boxDown, sizeDown)
		expect.truthy(f1.Y < b1.Y, "-30: front low")
		local boxUp, sizeUp = TouchMath.receiveBox(root, 1, 30)
		local f2, b2 = edgeMidpoints(boxUp, sizeUp)
		expect.truthy(f2.Y > b2.Y, "+30: front high")
	end)

	test(
		"R-006 / T-037: receive box, tilt -30: point 2.4 along the length axis in, 0.9 along the normal out",
		function()
			local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
			local box, size = TouchMath.receiveBox(root, 1, -30)
			local c, s = math.cos(math.rad(30)), math.sin(math.rad(30))
			local onAxis = Vector3.new(0, 3, 0) + Vector3.new(c, -s, 0) * 2.4
			expect.truthy(
				TouchMath.segmentHitsBox(onAxis, onAxis, box, size, 0) ~= nil,
				"on the length axis: in"
			)
			local normal = box.UpVector
			expect.vecNear(normal, Vector3.new(s, c, 0), 1e-6, "thickness normal tilted forward")
			local off = onAxis + normal * 0.9
			expect.truthy(
				TouchMath.segmentHitsBox(off, off, box, size, 0) == nil,
				"0.9 along the normal: out"
			)
			local inside = onAxis + normal * 0.7
			expect.truthy(
				TouchMath.segmentHitsBox(inside, inside, box, size, 0) ~= nil,
				"0.7 along the normal: in"
			)
			local past = Vector3.new(0, 3, 0) + Vector3.new(c, -s, 0) * 3.2
			expect.truthy(
				TouchMath.segmentHitsBox(past, past, box, size, 0) == nil,
				"3.2 along the axis: out"
			)
		end
	)

	test("R-006: swept receive hit with ball radius 0.9375 (T-141; was 0.75)", function()
		expect.near(Config.Ball.Diameter / 2, 0.9375, 1e-9, "ball radius (T-141)")
		local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
		local a, b = Vector3.new(-10, 3, 0), Vector3.new(10, 3, 0)
		local box0, size0 = TouchMath.receiveBox(root, 1, 0)
		local boxT, sizeT = TouchMath.receiveBox(root, 1, -30)
		local r = Config.Ball.Diameter / 2
		expect.truthy(TouchMath.segmentHitsBox(a, b, box0, size0, r) ~= nil, "through, tilt 0")
		expect.truthy(TouchMath.segmentHitsBox(a, b, boxT, sizeT, r) ~= nil, "through, tilt -30")
		-- Tilt -30 inflated slab top (T-141 radius 0.9375): 3 + 3.9375 sin 30 + 1.7375 cos 30 = 6.473.
		local a7, b7 = Vector3.new(-10, 7, 0), Vector3.new(10, 7, 0)
		expect.truthy(TouchMath.segmentHitsBox(a7, b7, box0, size0, r) == nil, "y 7: miss")
		expect.truthy(TouchMath.segmentHitsBox(a7, b7, boxT, sizeT, r) == nil, "y 7, tilt -30: miss")
		local a48, b48 = Vector3.new(-10, 4.8, 0), Vector3.new(10, 4.8, 0)
		expect.truthy(TouchMath.segmentHitsBox(a48, b48, box0, size0, r) == nil, "y 4.8 > 3.8 + 0.9375: miss")
		local a47, b47 = Vector3.new(-10, 4.7, 0), Vector3.new(10, 4.7, 0)
		expect.truthy(TouchMath.segmentHitsBox(a47, b47, box0, size0, r) ~= nil, "y 4.7 < 3.8 + 0.9375: hit")
		-- Both endpoints outside the box on opposite sides (a frame skips over it): still a hit, first contact fraction.
		local frac = TouchMath.segmentHitsBox(a, b, box0, size0, r)
		expect.near(frac :: number, (-3 - r + 10) / 20, 1e-6, "first contact at x = -3 - r")
		expect.truthy(
			TouchMath.segmentHitsBox(a, Vector3.new(-4.0, 3, 0), box0, size0, r) == nil,
			"stops short (x -4.0 < -3 - 0.9375; was -3.8 at radius 0.75)"
		)
		-- receiveSweepHit uses the configured tilt + ball radius + tolerance.
		expect.truthy(TouchMath.receiveSweepHit(a, b, root, 1, 0), "receiveSweepHit through")
		expect.near(
			TouchMath.receiveSweepFraction(a, b, root, 1, 0) :: number,
			TouchMath.segmentHitsBox(a, b, boxT, sizeT, r) :: number,
			1e-9,
			"receiveSweepFraction = segmentHitsBox with the configured tilt"
		)
		local far = Vector3.new(0, 3, 5.8) -- z: 4.6 + 0.9375 = 5.5375 < 5.8 <= 5.5375 + 1
		expect.truthy(not TouchMath.receiveSweepHit(far, far, root, 1, 0), "beside the box: out")
		expect.truthy(
			TouchMath.receiveSweepHit(far, far, root, 1, Config.Net.HitTolerance),
			"with tolerance 1: in"
		)
	end)

	test("T-022 / R-007: receiveBox / setBox geometry (shared with the visualizer)", function()
		local pos = Vector3.new(-10, 3, 0)
		local root = CFrame.new(pos, pos + Vector3.xAxis)
		local _, size = TouchMath.receiveBox(root, 1.15)
		expect.vecNear(size, Vector3.new(9.2, 1.6, 6) * 1.15, 1e-9, "receive size x 1.15")
		local sbox, ssize = TouchMath.setBox(root, 1)
		-- T-225: the set box from Config (the human's editor values since 8:55 AM Dec 6; was 4.6 / 3.2 / 3, up 1.6)
		local S = Config.Set
		expect.vecNear(sbox.Position, Vector3.new(-10, 3 + S.BoxUp, 0), 1e-6, "set centre")
		expect.vecNear(sbox.LookVector, Vector3.xAxis, 1e-9, "set box looks along the facing")
		expect.vecNear(
			ssize,
			Vector3.new(S.BoxSize.Width, S.BoxSize.Height, S.BoxSize.Depth),
			1e-6,
			"set size (Width, Height, Depth)"
		)
	end)
	test("T-037: receive box x2: tilted AABB Y extent 4.386, depth 5.996", function()
		local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
		local box, size = TouchMath.receiveBox(root, 1, -30)
		local h = size / 2
		local minY, maxY, minX, maxX = math.huge, -math.huge, math.huge, -math.huge
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local p = box.Position
						+ box.RightVector * (sx * h.X)
						+ box.UpVector * (sy * h.Y)
						+ box.LookVector * (sz * h.Z)
					minY, maxY = math.min(minY, p.Y), math.max(maxY, p.Y)
					minX, maxX = math.min(minX, p.X), math.max(maxX, p.X)
				end
			end
		end
		expect.near(maxY - minY, 4.386, 1e-3, "Y extent 6 sin 30 + 1.6 cos 30")
		expect.near(maxX - minX, 5.996, 1e-3, "depth along the facing 6 cos 30 + 1.6 sin 30")
	end)

	test(
		"T-037: a ball passing 4.0 studs to the side at chest height hits, 5.6 misses (T-141: radius 0.9375; was 5.5 at 0.75)",
		function()
			local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
			local function pass(side: number): boolean
				return TouchMath.receiveSweepHit(
					Vector3.new(-10, 3.5, side),
					Vector3.new(10, 3.5, side),
					root,
					1,
					0
				)
			end
			expect.truthy(pass(4.0), "4.0 to the side: hit (< 4.6 + 0.9375)")
			expect.truthy(pass(-4.0), "-4.0 to the side: hit")
			expect.equal(pass(5.6), false, "5.6 to the side: miss (> 4.6 + 0.9375 = 5.5375)")
			expect.equal(pass(5.5), true, "5.5 to the side: hit now (T-141: the bigger ball)")
		end
	)

	test("T-037: receiveBox reads BoxSize through Tune.get", function()
		Tune.resetAll()
		local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
		local ok = Tune.set("Receive.BoxSize.Width", 4.6)
		expect.truthy(ok, "Width is tunable")
		local _, size = TouchMath.receiveBox(root, 1, 0)
		expect.near(size.X, 4.6, 1e-5, "tuned width")
		expect.near(
			size.Y,
			Config.Receive.BoxSize.Thickness,
			1e-5,
			"thickness unchanged (Config; 3.9 since T-244)"
		)
		Tune.resetAll()
		local _, size2 = TouchMath.receiveBox(root, 1, 0)
		expect.near(size2.X, 9.2, 1e-5, "reset width")
	end)

	-- R-006 / R-007: a ball at 60 studs/s crosses a thin hitbox between two 15-fps frames (0.067 s apart). The client
	-- sends the interpolated entry time; the server's sweep around that t hits, while one around the fire time misses.
	local function fallingBall(fromY: number, speed: number?): Trajectory.Trajectory
		-- Straight down at x = 0, z = 0 (gravity ~0, so the speed stays constant; default 60 studs/s).
		return Trajectory.new(Vector3.new(0, fromY, 0), Vector3.new(0, -(speed or 60), 0), 0, nil, 1e-6, 0)
	end
	local FRAME = 0.067

	test(
		"R-006: receive slab crossed between two frames -> entry-time clientTime hits on the server",
		function()
			local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
			-- T-037: inflated slab spans y [1.21, 4.79] here (3 -+ 1.55 / cos 30); at 90 studs/s frame 2 is at y -0.83 and
			-- the fire-time window (-0.83 +- 1.5) stays below the slab.
			local traj = fallingBall(5.2, 90)
			local t1, t2 = 0, FRAME
			local a, b = Trajectory.positionAt(traj, t1), Trajectory.positionAt(traj, t2)
			expect.equal(TouchMath.receiveSweepHit(a, a, root, 1, 0), false, "frame 1: above the slab")
			expect.equal(
				TouchMath.receiveSweepHit(b, b, root, 1, 0),
				false,
				"frame 2: already below the slab"
			)
			local fraction = TouchMath.receiveSweepFraction(a, b, root, 1, 0)
			expect.truthy(fraction ~= nil, "the swept test sees the crossing")
			local entry = TouchMath.entryTime(t1, t2, fraction :: number)
			expect.truthy(entry > t1 and entry < t2, "entry time inside the crossing frame")
			local p = Trajectory.positionAt(traj, entry)
			expect.truthy(
				TouchMath.receiveSweepHit(p, p, root, 1, 1e-6),
				"ball at the entry time touches the slab (on the face, float tolerance)"
			)
			local s1, s2 = TouchMath.serverSweepSegment(traj, entry)
			expect.truthy(
				TouchMath.receiveSweepHit(s1, s2, root, 1, 0),
				"server check at the entry time: hit"
			)
			local f1, f2 = TouchMath.serverSweepSegment(traj, t2)
			expect.equal(
				TouchMath.receiveSweepHit(f1, f2, root, 1, 0),
				false,
				"server check at the fire time: miss"
			)
		end
	)

	-- T-244 batch report: the live twins of the seven R-006 / T-037 / T-022 slab rows above (pinned on the thin slab by
	-- tests/HitPre244). Same checks, every number from today's Config: the centre BoxForward ahead + BoxUp above the
	-- root, the faces at Width / Thickness / Length, the configured tilt, the ball radius. Mutants (by hand, Dec 8):
	-- receiveBox without the BoxUp / BoxForward offset fails all but the AABB-extent twin (6 of 7); receiveBox with the
	-- old literal thickness 1.6 fails all 7.
	local function liveBox(): (number, number, number, number, number, number)
		local R = Config.Receive
		return R.BoxSize.Width,
			R.BoxSize.Thickness,
			R.BoxSize.Length,
			R.BoxForward,
			R.BoxUp,
			Config.Ball.Diameter / 2
	end
	local function boxPoint(box: CFrame, right: number, up: number, look: number): Vector3
		return box.Position + box.RightVector * right + box.UpVector * up + box.LookVector * look
	end

	test(
		"R-006 / T-037: receive box, tilt 0, facing +X, root (0,3,0): x [-3,3], y [2.2,3.8], z [-4.6,4.6] (live box)",
		function()
			local W, T, L, fwd, up = liveBox()
			local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
			local box, size = TouchMath.receiveBox(root, 1, 0)
			expect.vecNear(
				box.Position,
				Vector3.new(fwd, 3 + up, 0),
				1e-5,
				"centre BoxForward ahead, BoxUp above"
			)
			expect.vecNear(size, Vector3.new(W, T, L), 1e-5, "size (Width, Thickness, Length)")
			local function inBox(p: Vector3): boolean
				return TouchMath.segmentHitsBox(p, p, box, size, 0) ~= nil
			end
			for _, s in { -1, 1 } do
				expect.truthy(inBox(boxPoint(box, s * (W / 2 - 0.01), 0, 0)), `width face {s}: in`)
				expect.truthy(not inBox(boxPoint(box, s * (W / 2 + 0.1), 0, 0)), `width face {s}: out`)
				expect.truthy(inBox(boxPoint(box, 0, s * (T / 2 - 0.01), 0)), `thickness face {s}: in`)
				expect.truthy(not inBox(boxPoint(box, 0, s * (T / 2 + 0.1), 0)), `thickness face {s}: out`)
				expect.truthy(inBox(boxPoint(box, 0, 0, s * (L / 2 - 0.01))), `length face {s}: in`)
				expect.truthy(not inBox(boxPoint(box, 0, 0, s * (L / 2 + 0.1))), `length face {s}: out`)
			end
			expect.truthy(
				inBox(boxPoint(box, W / 2 - 0.01, T / 2 - 0.01, L / 2 - 0.01)),
				"near corner (+, +, +) in"
			)
			expect.truthy(
				inBox(boxPoint(box, -(W / 2 - 0.01), -(T / 2 - 0.01), -(L / 2 - 0.01))),
				"near corner (-, -, -) in"
			)
			-- world axes at tilt 0: Length along X (the facing), Thickness along Y, Width along Z
			expect.truthy(
				inBox(Vector3.new(fwd + L / 2 - 0.01, 3 + up + T / 2 - 0.01, W / 2 - 0.01)),
				"world corner in"
			)
			expect.truthy(not inBox(Vector3.new(fwd, 3 + up + T / 2 + 0.1, 0)), "world top out")
		end
	)

	test("R-006: receive box follows root yaw only, Zone mult scales the size (live box)", function()
		local W, T, L, fwd, up = liveBox()
		local root = CFrame.new(Vector3.new(5, 3, 5), Vector3.new(5, 4, 4))
		local box, size = TouchMath.receiveBox(root, 1.15, 0)
		expect.vecNear(
			box.Position,
			Vector3.new(5, 3 + up, 5 - fwd),
			1e-5,
			"centre: the horizontal facing + world up"
		)
		expect.vecNear(box.LookVector, Vector3.new(0, 0, -1), 1e-6, "look horizontal")
		expect.vecNear(size, Vector3.new(W, T, L) * 1.15, 1e-5, "zone size")
	end)

	test(
		"R-006 / T-037: receive box, tilt -30: point 2.4 along the length axis in, 0.9 along the normal out (live box)",
		function()
			local _, T, L, fwd, up = liveBox()
			local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
			local box, size = TouchMath.receiveBox(root, 1, -30)
			local c, s = math.cos(math.rad(30)), math.sin(math.rad(30))
			local centre = Vector3.new(fwd, 3 + up, 0)
			expect.vecNear(box.Position, centre, 1e-5, "centre")
			local onAxis = centre + Vector3.new(c, -s, 0) * (0.8 * L / 2)
			expect.truthy(
				TouchMath.segmentHitsBox(onAxis, onAxis, box, size, 0) ~= nil,
				"on the length axis: in"
			)
			local normal = box.UpVector
			expect.vecNear(normal, Vector3.new(s, c, 0), 1e-6, "thickness normal tilted forward")
			local off = onAxis + normal * (T / 2 + 0.1)
			expect.truthy(
				TouchMath.segmentHitsBox(off, off, box, size, 0) == nil,
				"past the normal face: out"
			)
			local inside = onAxis + normal * (T / 2 - 0.1)
			expect.truthy(
				TouchMath.segmentHitsBox(inside, inside, box, size, 0) ~= nil,
				"inside the normal face: in"
			)
			local past = centre + Vector3.new(c, -s, 0) * (L / 2 + 0.2)
			expect.truthy(
				TouchMath.segmentHitsBox(past, past, box, size, 0) == nil,
				"past the length face: out"
			)
		end
	)

	test("R-006: swept receive hit with ball radius 0.9375 (T-141; was 0.75) (live box)", function()
		local W, T, L, fwd, up, r = liveBox()
		local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
		local cy = 3 + up
		local a, b = Vector3.new(-10, cy, 0), Vector3.new(10, cy, 0)
		local box0, size0 = TouchMath.receiveBox(root, 1, 0)
		local boxT, sizeT = TouchMath.receiveBox(root, 1, -30)
		expect.truthy(TouchMath.segmentHitsBox(a, b, box0, size0, r) ~= nil, "through, tilt 0")
		expect.truthy(TouchMath.segmentHitsBox(a, b, boxT, sizeT, r) ~= nil, "through, tilt -30")
		local topR = cy + T / 2 + r
		local function across(y: number, box: CFrame, size: Vector3): boolean
			return TouchMath.segmentHitsBox(Vector3.new(-10, y, 0), Vector3.new(10, y, 0), box, size, r)
				~= nil
		end
		expect.equal(across(topR + 0.1, box0, size0), false, "above the top + radius: miss")
		expect.equal(across(topR - 0.1, box0, size0), true, "below the top + radius: hit")
		-- the tilted box's inflated top along this line: the back top corner's height + the radius's normal share
		local c, s = math.cos(math.rad(30)), math.sin(math.rad(30))
		local tiltTop = cy + (L / 2 + r) * s + (T / 2 + r) * c
		expect.equal(across(tiltTop + 0.1, boxT, sizeT), false, "tilt -30: above the inflated top: miss")
		local frac = TouchMath.segmentHitsBox(a, b, box0, size0, r)
		expect.near(frac :: number, (fwd - L / 2 - r + 10) / 20, 1e-6, "first contact at the back face - r")
		expect.truthy(
			TouchMath.segmentHitsBox(a, Vector3.new(fwd - L / 2 - r - 0.06, cy, 0), box0, size0, r) == nil,
			"stops short of the back face - r"
		)
		expect.truthy(TouchMath.receiveSweepHit(a, b, root, 1, 0), "receiveSweepHit through")
		expect.near(
			TouchMath.receiveSweepFraction(a, b, root, 1, 0) :: number,
			TouchMath.segmentHitsBox(a, b, boxT, sizeT, r) :: number,
			1e-9,
			"receiveSweepFraction = segmentHitsBox with the configured tilt"
		)
		local far = Vector3.new(fwd, cy, W / 2 + r + 0.26)
		expect.truthy(not TouchMath.receiveSweepHit(far, far, root, 1, 0), "beside the box: out")
		expect.truthy(
			TouchMath.receiveSweepHit(far, far, root, 1, Config.Net.HitTolerance),
			"with tolerance 1: in"
		)
	end)

	test("T-022 / R-007: receiveBox / setBox geometry (shared with the visualizer) (live box)", function()
		local W, T, L, fwd, up = liveBox()
		local pos = Vector3.new(-10, 3, 0)
		local root = CFrame.new(pos, pos + Vector3.xAxis)
		local rbox, size = TouchMath.receiveBox(root, 1.15)
		expect.vecNear(size, Vector3.new(W, T, L) * 1.15, 1e-5, "receive size x 1.15")
		expect.vecNear(
			rbox.Position,
			Vector3.new(-10 + fwd, 3 + up, 0),
			1e-5,
			"receive centre (the visualizer's)"
		)
		local sbox, ssize = TouchMath.setBox(root, 1)
		local S = Config.Set
		expect.vecNear(sbox.Position, Vector3.new(-10, 3 + S.BoxUp, 0), 1e-6, "set centre")
		expect.vecNear(
			ssize,
			Vector3.new(S.BoxSize.Width, S.BoxSize.Height, S.BoxSize.Depth),
			1e-6,
			"set size"
		)
	end)

	test("T-037: receive box x2: tilted AABB Y extent 4.386, depth 5.996 (live box)", function()
		local _, T, L = liveBox()
		local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
		local box, size = TouchMath.receiveBox(root, 1, -30)
		local h = size / 2
		local minY, maxY, minX, maxX = math.huge, -math.huge, math.huge, -math.huge
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local p = boxPoint(box, sx * h.X, sy * h.Y, sz * h.Z)
					minY, maxY = math.min(minY, p.Y), math.max(maxY, p.Y)
					minX, maxX = math.min(minX, p.X), math.max(maxX, p.X)
				end
			end
		end
		local c, s = math.cos(math.rad(30)), math.sin(math.rad(30))
		expect.near(maxY - minY, L * s + T * c, 1e-4, "Y extent L sin 30 + T cos 30")
		expect.near(maxX - minX, L * c + T * s, 1e-4, "depth along the facing L cos 30 + T sin 30")
	end)

	test(
		"R-006: receive slab crossed between two frames -> entry-time clientTime hits on the server (live box)",
		function()
			local _, T, L, fwd, up, r = liveBox()
			local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
			-- a vertical line through the centre leaves the tilted, inflated box at +-h (the Thickness faces bind)
			local tilt = math.rad(math.abs(TouchMath.receiveTiltDegrees()))
			local hIn = math.min((T / 2 + r) / math.cos(tilt), (L / 2 + r) / math.max(math.sin(tilt), 1e-9))
			local cy = 3 + up
			local y1 = cy + hIn + 0.5
			local speed = 1.25 * (y1 - (cy - hIn)) / (FRAME - Config.Net.HitSweepTime)
			local traj = Trajectory.new(Vector3.new(fwd, y1, 0), Vector3.new(0, -speed, 0), 0, nil, 1e-6, 0)
			local t1, t2 = 0, FRAME
			local a, b = Trajectory.positionAt(traj, t1), Trajectory.positionAt(traj, t2)
			expect.equal(TouchMath.receiveSweepHit(a, a, root, 1, 0), false, "frame 1: above the box")
			expect.equal(TouchMath.receiveSweepHit(b, b, root, 1, 0), false, "frame 2: already below the box")
			local fraction = TouchMath.receiveSweepFraction(a, b, root, 1, 0)
			expect.truthy(fraction ~= nil, "the swept test sees the crossing")
			local entry = TouchMath.entryTime(t1, t2, fraction :: number)
			expect.truthy(entry > t1 and entry < t2, "entry time inside the crossing frame")
			local p = Trajectory.positionAt(traj, entry)
			expect.near(p.Y, cy + hIn, 1e-3, "the entry is the inflated top face")
			expect.truthy(
				TouchMath.receiveSweepHit(p, p, root, 1, 1e-6),
				"ball at the entry time touches the box"
			)
			local s1, s2 = TouchMath.serverSweepSegment(traj, entry)
			expect.truthy(
				TouchMath.receiveSweepHit(s1, s2, root, 1, 0),
				"server check at the entry time: hit"
			)
			local f1, f2 = TouchMath.serverSweepSegment(traj, t2)
			expect.equal(
				TouchMath.receiveSweepHit(f1, f2, root, 1, 0),
				false,
				"server check at the fire time: miss"
			)
		end
	)

	test(
		"R-007: set box crossed between two frames (90 studs/s) -> entry-time clientTime hits on the server",
		function()
			local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
			-- T-225: the scene from Config's box (was 3.2 tall at 90 studs/s from y 7): frame 1 is 0.8 above the grown top,
			-- and the ball is fast enough that frame 2 and its fire-time window (+- Net.HitSweepTime) are below the waist.
			local S, g = Config.Set, TouchMath.touchGrowth()
			local top = 3 + S.BoxUp + S.BoxSize.Height / 2
			local waist = 3 + S.BoxUp - S.BoxSize.Height / 2
			local y1 = top + g + 0.8
			local speed = 1.25 * (y1 - waist + g) / (FRAME - Config.Net.HitSweepTime)
			expect.truthy(
				y1 - speed * (FRAME - Config.Net.HitSweepTime) < waist - g,
				"fire window below the waist"
			)
			local traj = fallingBall(y1, speed)
			local t1, t2 = 0, FRAME
			local a, b = Trajectory.positionAt(traj, t1), Trajectory.positionAt(traj, t2)
			expect.equal(TouchMath.setSweepHit(a, a, root, 1, 0), false, "frame 1: above the box")
			expect.equal(TouchMath.setSweepHit(b, b, root, 1, 0), false, "frame 2: below the waist")
			local fraction = TouchMath.setSweepFraction(a, b, root, 1, 0)
			expect.truthy(fraction ~= nil, "the swept test sees the crossing")
			local entry = TouchMath.entryTime(t1, t2, fraction :: number)
			expect.near(
				Trajectory.positionAt(traj, entry).Y,
				top + TouchMath.touchGrowth(),
				1e-3,
				"entered at the top face (+ the T-141 growth 0.1875)"
			)
			local s1, s2 = TouchMath.serverSweepSegment(traj, entry)
			expect.truthy(TouchMath.setSweepHit(s1, s2, root, 1, 0), "server check at the entry time: hit")
			local f1, f2 = TouchMath.serverSweepSegment(traj, t2)
			expect.equal(
				TouchMath.setSweepHit(f1, f2, root, 1, 0),
				false,
				"server check at the fire time: miss"
			)
		end
	)

	test("R-006: serverSweepSegment spans [max(t - HitSweepTime, t0), t + HitSweepTime]", function()
		local traj = fallingBall(10)
		local h = Config.Net.HitSweepTime
		local a, b = TouchMath.serverSweepSegment(traj, 0.5)
		expect.vecNear(a, Trajectory.positionAt(traj, 0.5 - h), 1e-9, "start")
		expect.vecNear(b, Trajectory.positionAt(traj, 0.5 + h), 1e-9, "end")
		local a0 = TouchMath.serverSweepSegment(traj, 0.001)
		expect.vecNear(a0, traj.p0, 1e-9, "not before t0")
		expect.near(TouchMath.entryTime(1, 2, 0.25), 1.25, 1e-12, "entryTime")
	end)

	test("R-008: entry time clamped to the drawn path's start", function()
		-- frames at 10.00 and 10.05; the path was swapped in at 10.03; the swept fraction 0.2 gives 10.01
		local entry = TouchMath.entryTime(10, 10.05, 0.2)
		expect.near(TouchMath.clampEntryTime(entry, 10.03), 10.03, 1e-12, "before the swap -> clamped")
		expect.near(TouchMath.clampEntryTime(10.04, 10.03), 10.04, 1e-12, "after the swap -> unchanged")
		expect.near(TouchMath.clampEntryTime(entry, nil), entry, 1e-12, "no drawn path -> unchanged")
		local clamped = TouchMath.clampEntryTime(entry, 10.03)
		expect.equal(TouchMath.touchWindowReason(clamped, 10.02, 12, 10.02), nil, "clamped time is not stale")
		expect.equal(
			TouchMath.touchWindowReason(entry, 10.02, 12, 10.02),
			"stale",
			"unclamped time was stale"
		)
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

	test(
		"T-268 T3: a dig 0.01 s before the landing, arriving at a 0.24 s one-way delay, is still live and accepted",
		function()
			local old, landTime = receive(0, 0)
			local t = landTime - 0.01
			local arrival = t + 0.24 -- inside MaxRewind 0.25
			expect.truthy(
				not BallSim.landingFinal(landTime, arrival),
				"the landing is not final when the dig arrives"
			)
			expect.near(TouchMath.rewindTime(t, arrival), t, 1e-9, "within MaxRewind, not clamped")
			expect.equal(TouchMath.touchWindowReason(t, old.t0, landTime, old.t0), nil, "accepted")
			-- any arrival a rewind can still honour (t >= arrival - MaxRewind, t < landTime) is before the landing is final
			for _, delay in { 0.05, 0.15, 0.2, 0.249 } do
				expect.truthy(
					not BallSim.landingFinal(landTime, landTime - 1e-3 + delay),
					`delay {delay}: not final while a rewind can still reach before the landing`
				)
			end
			expect.truthy(
				BallSim.landingFinal(landTime, landTime + Config.Net.MaxRewind),
				"final at landTime + MaxRewind"
			)
			-- mutant: the old R-003 grace 0.15 has already landed the ball (the audit's no_ball at ~0.25 s ping)
			expect.truthy(
				BallSim.landingFinal(landTime, arrival, 0.15),
				"mutant (grace 0.15): final before the dig arrives"
			)
		end
	)

	-- T-268 T2 (PUBLISHED_ONLY_AUDIT): net / tape / antenna events replace the path at once, but a touch rewound to
	-- before the event is judged on the path it replaced (BallSim.pathIndexAt, within Net.MaxRewind) and undoes it.
	test(
		"T-268 T2: a dig 0.01 s before a net hit, arriving 0.24 s later, is judged on the pre-net path and accepted",
		function()
			local pre = Trajectory.new(Vector3.new(-10, 6, 0), Vector3.new(30, 6, 0), T0, nil, G)
			local plan = BallSim.plan(pre)
			local netTime = plan.netTime :: number
			expect.truthy(netTime ~= nil, "the ball hits the net")
			local bounce = BallSim.netBounce(pre, netTime)
			local t = netTime - 0.01
			local arrival = t + 0.24 -- inside MaxRewind 0.25
			expect.near(TouchMath.rewindTime(t, arrival), t, 1e-9, "within MaxRewind, not clamped")
			local k = BallSim.pathIndexAt({ netTime }, t, arrival)
			expect.equal(k, 2, "judged on the pre-net path")
			-- the pre-net path ends at the net hit (BallService.GetLiveTrajectory's landTime = min(landTime, event))
			local endTime = math.min(plan.landTime, netTime)
			expect.equal(
				TouchMath.touchWindowReason(t, pre.t0, endTime, pre.t0),
				nil,
				"accepted on the pre-net path"
			)
			-- mutant: no chain (the old behaviour, the live bounce only) -> stale, the audit's refusal
			expect.equal(
				TouchMath.touchWindowReason(t, bounce.t0, BallSim.plan(bounce).landTime, bounce.t0),
				"stale",
				"mutant (bounce only): stale"
			)
			-- every delay a rewind can still honour reaches the pre-net path
			for _, delay in { 0.02, 0.1, 0.2, 0.249 } do
				expect.equal(
					BallSim.pathIndexAt({ netTime }, netTime - 1e-3, netTime - 1e-3 + delay),
					2,
					`delay {delay}`
				)
			end
			-- a touch at or after the net hit plays the bounce
			expect.equal(
				BallSim.pathIndexAt({ netTime }, netTime, netTime + 0.1),
				1,
				"t == event: the bounce"
			)
			expect.equal(
				BallSim.pathIndexAt({ netTime }, netTime + 0.05, netTime + 0.1),
				1,
				"t after: the bounce"
			)
			-- past the grace the pre-net path is gone (a rewind can't reach before the event then anyway)
			expect.equal(
				BallSim.pathIndexAt({ netTime }, t, netTime + Config.Net.MaxRewind + 1e-3),
				1,
				"after MaxRewind: the bounce"
			)
			expect.truthy(
				TouchMath.rewindTime(t, netTime + Config.Net.MaxRewind + 1e-3) >= netTime,
				"and a request then is rewound to after the event"
			)
			-- mutant: grace 0 (final at once) -> the bounce, stale
			expect.equal(BallSim.pathIndexAt({ netTime }, t, arrival, 0), 1, "mutant (grace 0): the bounce")
			-- mutant: grace 0.15 misses the 0.24 s arrival
			expect.equal(
				BallSim.pathIndexAt({ netTime }, t, arrival, 0.15),
				1,
				"mutant (grace 0.15): the bounce"
			)
		end
	)

	test(
		"T-268 T2: an antenna fault is final only LandingGrace after the crossing; a touch before it undoes it",
		function()
			local pre = Trajectory.new(Vector3.new(-20, 10, 30), Vector3.new(30, 25, 0), T0, nil, G)
			local plan = BallSim.plan(pre)
			expect.equal(plan.faultReason, "Antenna", "antenna fault")
			local faultTime = plan.faultTime :: number
			local t = faultTime - 0.01
			local arrival = t + 0.24
			expect.truthy(
				not BallSim.landingFinal(faultTime, arrival),
				"the fault is not final when the touch arrives"
			)
			expect.truthy(
				BallSim.landingFinal(faultTime, faultTime + Config.Net.LandingGrace),
				"final after the grace"
			)
			expect.equal(BallSim.pathIndexAt({ faultTime }, t, arrival), 2, "judged on the pre-crossing path")
			local endTime = math.min(plan.landTime, faultTime)
			expect.equal(TouchMath.touchWindowReason(t, pre.t0, endTime, pre.t0), nil, "accepted")
			-- a touch at / after the crossing is on the drop (landed: no_ball), and the pre path refuses it too
			expect.equal(
				BallSim.pathIndexAt({ faultTime }, faultTime + 0.01, arrival),
				1,
				"after the crossing: the drop"
			)
			expect.equal(
				TouchMath.touchWindowReason(faultTime, pre.t0, endTime, pre.t0),
				"no_ball",
				"the pre path ends at the crossing"
			)
			-- mutant: the old at-once fault (grace 0) has scored before the touch arrives
			expect.truthy(
				BallSim.landingFinal(faultTime, arrival, 0),
				"mutant (grace 0): final before the touch"
			)
		end
	)

	test("T-268 T2: a chain of events walks back to the path live at t", function()
		-- newest first: a tape at 10.2 replaced the path that a net hit at 10.1 made
		local times = { 10.2, 10.1 }
		expect.equal(BallSim.pathIndexAt(times, 10.25, 10.3), 1, "after both: the live path")
		expect.equal(BallSim.pathIndexAt(times, 10.15, 10.3), 2, "between: the post-net path")
		expect.equal(BallSim.pathIndexAt(times, 10.08, 10.3), 3, "before both: the first path")
		expect.equal(BallSim.pathIndexAt(times, 10.08, 10.36), 2, "the older event's grace is over")
		expect.equal(BallSim.pathIndexAt({}, 9, 10), 1, "no events: the live path")
		-- mutant: one step only (no walk) would stop at 2
		expect.truthy(BallSim.pathIndexAt(times, 10.08, 10.3) ~= 2, "mutant (one step): caught")
	end)

	test(
		"T-268 T2 wiring: TouchService judges a request in BallService's view at t; the readers use the view",
		function()
			local fs = require("@lune/fs")
			local touch = fs.readFile("src/server/Services/TouchService.luau")
			local ball = fs.readFile("src/server/Services/BallService.luau")
			expect.truthy(
				string.find(
					touch,
					"BallService:ViewAt(t)\n\tlocal ok, result = pcall(judge, player, request, t)\n\tBallService:ViewAt(nil)",
					1,
					true
				) ~= nil,
				"onTouchRequest: view set, judged, cleared on every exit"
			)
			for _, reader in { "GetLiveTrajectory", "GetLiveTouch", "GetSpikeLost", "IsServerResolved" } do
				local i = string.find(ball, "function BallService:" .. reader, 1, true) :: number
				expect.truthy(i ~= nil, reader)
				local body = string.sub(ball, i, string.find(ball, "\nend\n", i, true) :: number)
				expect.truthy(string.find(body, "viewed()", 1, true) ~= nil, `{reader} reads viewed()`)
			end
			expect.truthy(
				string.find(ball, "{ prior = state, eventTime = netTime }", 1, true) ~= nil,
				"net bounce chained"
			)
			expect.truthy(
				string.find(ball, "{ prior = state, eventTime = tapeTime }", 1, true) ~= nil,
				"tape chained"
			)
			expect.truthy(
				string.find(ball, "dropped.pendingLanded = {", 1, true) ~= nil
					and string.find(ball, "BallService.Landed:Fire(pos, false, side, reason)", 1, true)
						== nil,
				"the antenna fault is held, not fired at the crossing"
			)
			for _, fn in
				{
					"function setState(",
					"function BallService:SetResolvedBlock(",
					"function BallService:Clear()",
				}
			do
				local i = string.find(ball, fn, 1, true) :: number
				local body = string.sub(ball, i, string.find(ball, "\nend\n", i, true) :: number)
				expect.truthy(
					string.find(body, "replacing()", 1, true) ~= nil,
					`{fn} settles a held fault first`
				)
			end
		end
	)

	-- R-241: the Stillpoint activation is judged in the same view as a TouchRequest, and startFreeze reverts the live
	-- ball to the path live at the press (BallChain.revertTarget / revert, BallService:RevertTo) before it reads it.
	local function chainState(traj: Trajectory.Trajectory, landed: boolean?): any
		return { traj = traj, plan = BallSim.plan(traj), landed = landed == true }
	end

	test(
		"R-241: a Stillpoint press 0.01 s before a net hit, arriving 0.24 s later, is accepted and the freeze holds the pre-net path",
		function()
			local pre = Trajectory.new(Vector3.new(-10, 6, 0), Vector3.new(30, 6, 0), T0, nil, G)
			local preState = chainState(pre)
			local netTime = preState.plan.netTime :: number
			expect.truthy(netTime ~= nil, "the ball hits the net")
			local bounce = chainState(BallSim.netBounce(pre, netTime))
			bounce.prior, bounce.eventTime = preState, netTime
			local t = netTime - 0.01
			local arrival = t + 0.24
			-- CheckSpikeContact in the view at t: the pre-net path, ending at the net hit -> accepted
			local seen, endTime = BallChain.viewed(bounce, t, arrival)
			expect.truthy(seen == preState, "judged on the pre-net path")
			expect.equal(endTime, netTime, "which ends at the net hit")
			expect.equal(
				TouchMath.touchWindowReason(
					t,
					pre.t0,
					math.min(preState.plan.landTime, endTime :: number),
					pre.t0
				),
				nil,
				"accepted"
			)
			-- in-row mutant: no view in CheckSpikeContact (the live bounce) -> refused (stale: the bounce starts after t)
			local noView = BallChain.viewed(bounce, nil, arrival)
			expect.truthy(noView == bounce, "mutant (no view): the bounce")
			expect.equal(
				TouchMath.touchWindowReason(t, bounce.traj.t0, bounce.plan.landTime, bounce.traj.t0),
				"stale",
				"mutant (no view): refused"
			)
			-- RevertTo(pressT): the pre-net path is live again, same p0 / v0 / t0, its chain link cut
			local target, ev = BallChain.revertTarget(bounce, t, arrival)
			expect.truthy(target == preState, "reverts to the pre-net path")
			expect.equal(ev, netTime, "the event undone")
			local live = BallChain.revert(bounce, target)
			expect.truthy(live.traj.p0 == pre.p0 and live.traj.v0 == pre.v0, "same p0 / v0")
			expect.equal(live.traj.t0, pre.t0, "same t0")
			expect.equal(live.prior, nil, "no prior")
			expect.equal(live.eventTime, nil, "no event time")
			-- the freeze re-issues it d = now - pressT later (Retime): the net hit moves past now, the ball at the press
			local d = arrival - t
			local shifted = TechniqueMath.shiftTrajectory(live.traj, d)
			expect.truthy(
				(BallSim.plan(shifted).netTime :: number) > arrival,
				"the re-issued path's net hit is ahead"
			)
			expect.truthy(
				(Trajectory.positionAt(shifted, arrival) - Trajectory.positionAt(pre, t)).Magnitude < 1e-6,
				"held where the hitter pressed"
			)
			-- at or after the event: judged on the bounce as today, no revert
			for _, tt in { netTime, netTime + 0.05 } do
				local s2 = chainState(BallSim.netBounce(pre, netTime))
				s2.prior, s2.eventTime = chainState(pre), netTime
				expect.truthy(BallChain.viewed(s2, tt, netTime + 0.1) == s2, `t {tt - netTime}: the bounce`)
				expect.equal(
					BallChain.revertTarget(s2, tt, netTime + 0.1),
					nil,
					`t {tt - netTime}: no revert`
				)
			end
			-- no chain: a no-op
			expect.equal(BallChain.revertTarget(chainState(pre), t, arrival), nil, "no chain: no-op")
			expect.equal(BallChain.revertTarget(nil, t, arrival), nil, "no ball: no-op")
		end
	)

	test(
		"R-241: a Stillpoint press before an antenna crossing undoes the held fault (it never fires)",
		function()
			local pre = Trajectory.new(Vector3.new(-20, 10, 30), Vector3.new(30, 25, 0), T0, nil, G)
			local preState = chainState(pre)
			expect.equal(preState.plan.faultReason, "Antenna", "antenna fault")
			local faultTime = preState.plan.faultTime :: number
			local function dropState(): any
				local drop = chainState(BallSim.dropAt(pre, faultTime), true)
				drop.prior, drop.eventTime = preState, faultTime
				drop.pendingLanded = { reason = "Antenna" }
				return drop
			end
			local t = faultTime - 0.01
			local arrival = t + 0.24
			local drop = dropState()
			expect.equal(BallChain.undoneWhat(drop), "antenna fault", "log names the antenna fault")
			local target = BallChain.revertTarget(drop, t, arrival)
			expect.truthy(target == preState, "accepted on the pre-crossing path")
			local live = BallChain.revert(drop, target)
			expect.equal(drop.pendingLanded, nil, "the held fault is dropped: no Landed ever fires")
			expect.truthy(live == preState and not live.landed, "the pre-crossing ball is live")
			-- in-row mutant: no view (the landed drop) -> GetLiveTrajectory nil -> no_ball
			local noView = BallChain.viewed(dropState(), nil, arrival)
			expect.truthy(noView.landed, "mutant (no view): the landed drop = no_ball")
			-- after the crossing: the drop, no revert, the fault stays held
			local d2 = dropState()
			expect.equal(
				BallChain.revertTarget(d2, faultTime + 0.01, arrival),
				nil,
				"after the crossing: no revert"
			)
			expect.truthy(d2.pendingLanded ~= nil, "the fault still fires")
			-- a fault already fired (landed, nothing pending) is never re-opened
			local d3 = dropState()
			d3.pendingLanded = nil
			expect.equal(BallChain.revertTarget(d3, t, arrival), nil, "rally over: no revert")
		end
	)

	-- R-242: startFreeze reads the revert (BallService:RevertTarget) before GameClock.freeze and commits it (RevertTo,
	-- same planned now) only once the freeze is accepted: a refused freeze leaves the net bounce live, no undo.
	test(
		"R-242: a refused Stillpoint freeze after a net hit leaves the bounce live; the accepted one reverts",
		function()
			local pre = Trajectory.new(Vector3.new(-10, 6, 0), Vector3.new(30, 6, 0), T0, nil, G)
			local netTime = BallSim.plan(pre).netTime :: number
			local t = netTime - 0.01
			local planNow = t + 0.24
			local function bounceChain(): (any, any)
				local preState = chainState(pre)
				local bounce = chainState(BallSim.netBounce(pre, netTime))
				bounce.prior, bounce.eventTime = preState, netTime
				return bounce, preState
			end
			-- startFreeze's order: plan (read only) -> freeze -> commit on accept. `commitFirst` = the mutant (RevertTo
			-- back above the freeze, as R-241 had it).
			local function startFreeze(
				clock: any,
				realT: number,
				commitFirst: boolean
			): (any, boolean, string?, number)
				local live, preState = bounceChain()
				local undone = 0
				local target = BallChain.revertTarget(live, t, planNow)
				expect.truthy(target == preState, "planned: the pre-net path")
				local function commit()
					local tg = BallChain.revertTarget(live, t, planNow) -- RevertTo(pressT, planNow)
					if tg then
						live = BallChain.revert(live, tg)
						undone += 1 -- the "event undone" line + broadcast
					end
				end
				if commitFirst then
					commit()
				end
				local ok, why = FreezeClock.begin(clock, realT, realT + 1)
				if ok and not commitFirst and target then
					commit()
				end
				return live, ok, why, undone
			end
			-- refused: a freeze that just ended at this real instant -> "overlap"
			local function justEnded(): any
				local c = FreezeClock.new()
				expect.truthy(FreezeClock.begin(c, 99, 100), "an earlier freeze")
				FreezeClock.finish(c, 100)
				return c
			end
			local live, ok, why, undone = startFreeze(justEnded(), 100, false)
			expect.truthy(not ok and why == "overlap", "the freeze is refused (overlap)")
			expect.truthy(
				live.prior ~= nil and live.eventTime == netTime,
				"the net bounce is still the live path"
			)
			expect.equal(undone, 0, "no event-undone line, no broadcast")
			-- the mutant (revert before the freeze): the refused press still undid the net hit
			local mLive, mOk, _, mUndone = startFreeze(justEnded(), 100, true)
			expect.truthy(
				not mOk and mLive.prior == nil and mUndone == 1,
				"mutant: a refused freeze reverted the rally"
			)
			-- accepted (no earlier freeze): reverted to the pre-net path once, as R-241
			local aLive, aOk, _, aUndone = startFreeze(FreezeClock.new(), 100, false)
			expect.truthy(
				aOk and aLive.prior == nil and aLive.eventTime == nil,
				"accepted: the pre-net path is live"
			)
			expect.truthy(aLive.traj == pre and aUndone == 1, "reverted once")
			-- why the commit reuses the planned now: a later now past the grace would no longer revert
			local b2 = bounceChain()
			expect.truthy(
				BallChain.revertTarget(b2, t, netTime + Config.Net.MaxRewind) ~= nil,
				"planned now: reverts"
			)
			expect.equal(
				BallChain.revertTarget(b2, t, netTime + Config.Net.MaxRewind + 0.01),
				nil,
				"a different now can change the answer"
			)
		end
	)

	test("R-241 item 2: a view set by one thread is ignored by a replacement on another", function()
		local pre = Trajectory.new(Vector3.new(-20, 10, 30), Vector3.new(30, 25, 0), T0, nil, G)
		local preState = chainState(pre)
		local faultTime = preState.plan.faultTime :: number
		local drop = chainState(BallSim.dropAt(pre, faultTime), true)
		drop.prior, drop.eventTime = preState, faultTime
		drop.pendingLanded = { reason = "Antenna" }
		local t = faultTime - 0.01
		local now = t + 0.2
		-- the judging thread sets the view and (say) yields inside judge
		local viewT: number?, viewThread: thread? = nil, nil
		local judging = coroutine.create(function()
			viewT, viewThread = t, coroutine.running()
			expect.truthy(
				BallChain.viewApplies(viewT, viewThread, coroutine.running()),
				"applies on its own thread"
			)
			coroutine.yield()
		end)
		coroutine.resume(judging)
		-- step() on another thread replaces the drop (BallService.replacing): it must see the live state
		local function replacingOn(threadCheck: boolean): (boolean, boolean)
			local seenT = if threadCheck
				then (if BallChain.viewApplies(viewT, viewThread, coroutine.running()) then viewT else nil)
				else viewT
			local seen = BallChain.viewed(drop, seenT, now)
			local undo = seen ~= drop and seen ~= nil
			return undo, not undo -- (false undo line, the held fault fires)
		end
		local undo, fires = replacingOn(true)
		expect.truthy(not undo and fires, "other thread: no undo line, the held fault fires")
		local mUndo, mFires = replacingOn(false)
		expect.truthy(mUndo and not mFires, "mutant (no thread check): the false undo + the fault dropped")
		expect.truthy(not BallChain.viewApplies(nil, viewThread, viewThread), "no t: no view")
		expect.truthy(not BallChain.viewApplies(t, nil, coroutine.running()), "no thread: no view")
		coroutine.resume(judging)
	end)

	test(
		"R-241 wiring: CheckSpikeContact judged in the view; startFreeze reverts before reading; thread check",
		function()
			local fs = require("@lune/fs")
			local touch = fs.readFile("src/server/Services/TouchService.luau")
			local ball = fs.readFile("src/server/Services/BallService.luau")
			local tech = fs.readFile("src/server/Services/TechniqueService.luau")
			local function body(src: string, fn: string): string
				local i = string.find(src, fn, 1, true) :: number
				expect.truthy(i ~= nil, fn)
				return string.sub(src, i, string.find(src, "\nend\n", i, true) :: number)
			end
			expect.truthy(
				string.find(
					body(touch, "function TouchService:CheckSpikeContact("),
					"BallService:ViewAt(t)\n\tlocal ok, accepted, reason, anchor, velocity = pcall(spikeContactAt, player, request, t)\n\tBallService:ViewAt(nil)",
					1,
					true
				) ~= nil,
				"CheckSpikeContact: view set, judged, cleared on every exit"
			)
			local sf = body(tech, "local function startFreeze(")
			-- R-242: read (RevertTarget, before GetLiveTrajectory), freeze, then commit with the planned now
			local n = string.find(sf, "local liveNow = GameClock.now()", 1, true)
			local r = string.find(sf, "BallService:RevertTarget(pressT, liveNow)", 1, true)
			local g = string.find(sf, "revertTraj or BallService:GetLiveTrajectory()", 1, true)
			local f = string.find(sf, "GameClock.freeze(holdUntil, shift)", 1, true) -- T-268 K3: the hold end
			local c = string.find(sf, "BallService:RevertTo(pressT, liveNow)", 1, true)
			local rt = string.find(sf, "Retime(", 1, true)
			expect.truthy(n and r and n < r, "startFreeze: the planned now read first")
			expect.truthy(r and g and r < g, "startFreeze: RevertTarget before GetLiveTrajectory")
			expect.truthy(f and c and f < c, "R-242: RevertTo only after GameClock.freeze")
			expect.truthy(c and rt and c < rt, "R-242: RevertTo before Retime")
			expect.equal(select(2, string.gsub(sf, "BallService:RevertTo%(", "")), 1, "R-242: one RevertTo")
			local rtg = body(ball, "function BallService:RevertTarget(")
			expect.truthy(
				string.find(rtg, "BallChain.revertTarget(current, t, now)", 1, true) ~= nil
					and string.find(rtg, "broadcast(", 1, true) == nil
					and string.find(rtg, "current =", 1, true) == nil,
				"RevertTarget reads only"
			)
			expect.truthy(
				string.find(
					body(ball, "function BallService:ViewAt("),
					"viewThread = if t ~= nil then coroutine.running() else nil",
					1,
					true
				) ~= nil,
				"ViewAt stores the thread"
			)
			expect.truthy(
				string.find(
					body(ball, "local function viewTime("),
					"BallChain.viewApplies(viewT, viewThread, coroutine.running())",
					1,
					true
				) ~= nil,
				"the view applies on its thread only"
			)
			expect.truthy(
				string.find(body(ball, "local function viewed("), "viewTime()", 1, true) ~= nil,
				"viewed() reads viewTime()"
			)
			local rep = body(ball, "local function replacing(")
			expect.truthy(
				string.find(rep, "viewTime()", 1, true) ~= nil
					and string.find(rep, "viewT ~= nil", 1, true) == nil,
				"replacing() reads viewTime(), not the raw viewT"
			)
			local rv = body(ball, "function BallService:RevertTo(")
			for _, s in
				{
					"BallChain.revertTarget(live, t, now or GameClock.now())",
					"BallChain.revert(live, target)",
					"broadcast()",
				}
			do
				expect.truthy(string.find(rv, s, 1, true) ~= nil, `RevertTo: {s}`)
			end
		end
	)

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

	test(
		"R-075 Studio row: a touch sweep stops at the landing (no Dive at t >= landTime in the grace)",
		function()
			expect.equal(
				TouchMath.sweepEnd(10, 10 + 1 / 60, 12),
				10 + 1 / 60,
				"frame before the landing: whole frame"
			)
			expect.equal(
				TouchMath.sweepEnd(11.99, 12.005, 12),
				12,
				"landing inside the frame: stops at landTime"
			)
			expect.equal(TouchMath.sweepEnd(12, 12 + 1 / 60, 12), nil, "frame starts at the landing: nothing")
			expect.equal(TouchMath.sweepEnd(12.05, 12.07, 12), nil, "in the grace: nothing")
			-- The Studio case: a spike's frame straddles landTime; every sampled entry time on the clipped sweep is
			-- before the landing (only an entry exactly at landTime, fraction 1, is rejected), and the unclipped end is not.
			local landTime, frameA, frameG = 138.548, 138.540, 138.5567
			local bt = TouchMath.sweepEnd(frameA, frameG, landTime) :: number
			for i = 0, 9 do
				local te = TouchMath.entryTime(frameA, bt, i / 10)
				expect.truthy(
					TouchMath.touchWindowReason(te, 138.398, landTime, 138.398) ~= "no_ball",
					`entry {i}/10`
				)
			end
			expect.equal(
				TouchMath.touchWindowReason(frameG, 138.398, landTime, 138.398),
				"no_ball",
				"the old sweep end"
			)
		end
	)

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
		local built = TouchMath.buildReceive(old, t, Vector3.new(2, 5, 0), aim, 1, 7, 0.9)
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
		local server = TouchMath.buildReceive(old, t, Vector3.xAxis, aim, 1, 0, 1)
		local client = TouchMath.buildReceive(old, t, Vector3.xAxis, aim, 1, 0, 1)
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
		local clientTurned = TouchMath.buildReceive(old, t, turned, aim, 1, 0, 1)
		local gap = (Trajectory.positionAt(server, t + 0.15) - Trajectory.positionAt(clientTurned, t + 0.15)).Magnitude
		expect.truthy(gap < 0.5, `2 deg facing difference -> {gap} studs at +0.15 s`)
	end)

	test("T-033: receiveChargeFactor = lerp(DistanceAtZeroCharge 0.4, 1, clamp(charge))", function()
		expect.near(TouchMath.receiveChargeFactor(1), 1, 1e-9, "charge 1")
		expect.near(TouchMath.receiveChargeFactor(0), 0.4, 1e-9, "charge 0")
		expect.near(TouchMath.receiveChargeFactor(0.5), 0.7, 1e-9, "charge 0.5")
		expect.near(TouchMath.receiveChargeFactor(-1), 0.4, 1e-9, "charge -1 clamps to 0")
		expect.near(TouchMath.receiveChargeFactor(2), 1, 1e-9, "charge 2 clamps to 1")
	end)

	pair(
		"T-033 / T-153: buildReceive distance scales with charge (Receive drag), apex = contact + 16 x lerp(0.4, 1, charge) x power",
		function(P: Scene)
			-- A resting "old" path whose position at T0 is the contact, so buildReceive's contact = CONTACT.
			local old = Trajectory.new(CONTACT, Vector3.zero, T0, nil, G)
			local rows = {
				-- T-063: Long 52.9 / Short 16.3 (was 39 / 27.3 / 15.6 / 16.38 / 4.8 on the T-040 court)
				-- T-229: x = Long (or Short at pitch 90) x lerp(0.4, 1, charge) x power, written out per scene
				{ charge = 1, power = 1, pitch = 0, x = P.charged[1] },
				{ charge = 0.5, power = 1, pitch = 0, x = P.charged[2] },
				{ charge = 0, power = 1, pitch = 0, x = P.charged[3] },
				{ charge = 0.5, power = 0.6, pitch = 0, x = P.charged[4] },
				{ charge = 0, power = 1, pitch = 90, x = P.charged[5] },
			}
			for _, r in rows do
				local a = math.rad(r.pitch)
				local aim = Vector3.new(math.cos(a), math.sin(a), 0)
				local built = TouchMath.buildReceive(old, T0, Vector3.xAxis, aim, r.charge, 0, r.power)
				local label = `charge {r.charge} power {r.power} pitch {r.pitch}`
				expect.vecNear(built.p0, CONTACT, 1e-9, `{label}: contact`)
				local _, landPos = Trajectory.landing(built, BallSim.floorContactY())
				expect.vecNear(landPos, Vector3.new(r.x, FLOOR_Y, 0), 1e-3, `{label}: lands at x {r.x}`)
				local apex = Trajectory.positionAt(built, Trajectory.apexTime(built))
				local arc = P.A + (P.Asteep - P.A) * math.abs(r.pitch) / 90 -- T-242: the apex by the pitch
				local h = arc * (0.4 + 0.6 * r.charge) * r.power
				expect.near(apex.Y, CONTACT.Y + h, 1e-3, `{label}: apex contact + {h}`)
			end
		end
	)

	pair(
		"T-153: receiveApex = ArcHeight 16 x lerp(ArcAtZeroCharge 0.4, 1, clamp(charge)) x power, >= MinApex 2",
		function(P: Scene)
			expect.equal(
				Config.Receive.ArcAtZeroCharge,
				0.4,
				"default 0.4 (the clip's light touch ~6.4 studs)"
			)
			expect.equal(Config.Receive.MinApex, 2, "floor 2 studs")
			local A = P.A
			expect.equal(TouchMath.receiveApex(1), A, "charge 1, power 1: exactly ArcHeight")
			expect.equal(TouchMath.receiveApex(1, 1), A, "charge 1, power 1 given")
			expect.near(TouchMath.receiveApex(0), 0.4 * A, 1e-9, `charge 0 = 0.4 x {A}`)
			expect.near(TouchMath.receiveApex(0.5), 0.7 * A, 1e-9, `charge 0.5 = 0.7 x {A}`)
			expect.near(TouchMath.receiveApex(-1), 0.4 * A, 1e-9, "charge -1 clamps to 0")
			expect.near(TouchMath.receiveApex(2), A, 1e-9, "charge 2 clamps to 1")
			expect.near(
				TouchMath.receiveApex(1, 0.6),
				0.6 * A,
				1e-9,
				"exhausted (power 0.6) full charge is lower"
			)
			expect.near(TouchMath.receiveApex(0.5, 0.6), 0.42 * A, 1e-9, "exhausted half charge")
			expect.near(
				TouchMath.receiveApex(1, 1.2),
				1.2 * A,
				1e-9,
				"Zone power > 1 is higher, like the distance"
			)
			-- T-229: a power low enough that 0.4 x ArcHeight x power < MinApex (0.25 on 16, 0.1 on 40.598)
			local fp = P.floorPower
			expect.truthy(0.4 * A * fp < 2, `0.4 x {A} x {fp} is under MinApex`)
			expect.near(TouchMath.receiveApex(0, fp), 2, 1e-9, `0.4 x {A} x {fp} -> MinApex 2`)
			Tune.withOverrides({ ["Receive.ArcAtZeroCharge"] = 0 }, function()
				expect.near(TouchMath.receiveApex(0), 2, 1e-9, "ArcAtZeroCharge 0: floored at MinApex")
				expect.near(TouchMath.receiveApex(0.5), 0.5 * A, 1e-9, `ArcAtZeroCharge 0: 0.5 x {A}`)
			end)
			Tune.withOverrides({ ["Receive.ArcHeight"] = 12 }, function()
				expect.near(TouchMath.receiveApex(0), 4.8, 1e-9, "follows a live ArcHeight")
			end)
		end
	)

	test(
		"T-153: the receive's distance rule is unchanged at every charge / power (only the apex moved)",
		function()
			local old = Trajectory.new(CONTACT, Vector3.zero, T0, nil, G)
			for _, charge in { 0, 0.25, 0.5, 1 } do
				for _, power in { 0.6, 1 } do
					for _, pitch in { 0, 40, 90 } do
						local a = math.rad(pitch)
						local aim = Vector3.new(math.cos(a), math.sin(a), 0)
						local built = TouchMath.buildReceive(old, T0, Vector3.xAxis, aim, charge, 0, power)
						local _, landPos = Trajectory.landing(built, BallSim.floorContactY())
						local d = TouchMath.receiveDistance(pitch)
							* TouchMath.receiveChargeFactor(charge)
							* power
						expect.vecNear(
							landPos,
							Vector3.new(d, FLOOR_Y, 0),
							1e-3,
							`charge {charge} power {power} pitch {pitch}`
						)
						local apex = Trajectory.positionAt(built, Trajectory.apexTime(built))
						expect.near(
							apex.Y - CONTACT.Y,
							TouchMath.receiveApex(charge, power, pitch), -- T-242: by the pitch too
							1e-3,
							`apex {charge} {power} {pitch}`
						)
					end
				end
			end
		end
	)

	pair(
		"T-153: client prediction = server path at a light charge (one builder, same charge + power)",
		function(P: Scene)
			local fs = require("@lune/fs")
			local client = fs.readFile("src/client/Controllers/ActionController.luau")
			local server = fs.readFile("src/server/Services/TouchService.luau")
			expect.truthy(
				string.find(
					client,
					"TouchMath.buildReceive(old, at, root.CFrame.LookVector, payload.aim, charge, errorDeg, power)",
					1,
					true
				) ~= nil,
				"the client predicts with its charge and predicted power"
			)
			expect.truthy(
				string.find(
					server,
					"TouchMath.buildReceive(traj, contactT, look, request.aim, request.charge, errorDeg, power)",
					1,
					true
				) ~= nil,
				"the server builds with the request's charge and the spent power"
			)
			local src = fs.readFile("src/shared/TouchMath.luau")
			local _, n = string.gsub(src, 'Tune%.get%("Receive%.ArcHeight"%)', "")
			expect.equal(n, 1, "ArcHeight is read only in receiveArc (no second apex rule)")
			local _, m = string.gsub(src, 'Tune%.get%("Receive%.ArcHeightSteep"%)', "")
			expect.equal(m, 1, "T-242: ArcHeightSteep is read only in receiveArc")
			local incoming = Trajectory.new(Vector3.new(30, 20, 0), Vector3.new(-40, 0, 0), T0, nil, G)
			local aim = Vector3.new(0.8, 0.5, 0.1)
			local srv = TouchMath.buildReceive(incoming, T0 + 0.5, Vector3.xAxis, aim, 0.3, 0, 0.8)
			local cli = TouchMath.buildReceive(incoming, T0 + 0.5, Vector3.xAxis, aim, 0.3, 0, 0.8)
			expect.truthy(srv.p0 == cli.p0 and srv.v0 == cli.v0, "same contact + launch")
			local full = TouchMath.buildReceive(incoming, T0 + 0.5, Vector3.xAxis, aim, 1, 0, 0.8)
			local hLight = Trajectory.positionAt(srv, Trajectory.apexTime(srv)).Y - srv.p0.Y
			local hFull = Trajectory.positionAt(full, Trajectory.apexTime(full)).Y - full.p0.Y
			expect.near(hLight, P.light, 1e-3, "light apex")
			expect.truthy(hLight < hFull - 4, `light {hLight} well under full {hFull}`)
		end
	)

	test(
		"T-153: charge 1, power 1 = the pre-T-153 receive bit for bit (apex ArcHeight, same launch, same path)",
		function()
			-- The pre-T-153 receiveVelocity, inlined: apex = the full arc, whatever the charge / power. T-242: the full arc
			-- is ArcHeight -> ArcHeightSteep by |pitch| / 90 (written out here, not read from receiveArc).
			local function before(contact: Vector3, pitch: number, g: number, k: number): Vector3
				local distance = TouchMath.receiveDistance(pitch) * TouchMath.receiveChargeFactor(1)
				local floorY = BallSim.floorContactY()
				local level = Tune.get("Receive.ArcHeight")
				local arc = level + (Tune.get("Receive.ArcHeightSteep") - level) * math.abs(pitch) / 90
				local vy = BallSim.apexLaunchSpeed(arc, g, k)
				local vertical = Trajectory.new(contact, Vector3.new(0, vy, 0), 0, nil, g, k)
				local landAt = Trajectory.timeAtHeight(vertical, floorY)
				local flightTime: number = if landAt and landAt > 0
					then landAt
					else BallSim.apexDuration(vy, g, k) + 1e-3
				return BallSim.solveLaunch(
					contact,
					Vector3.new(contact.X, floorY, contact.Z) + Vector3.xAxis * distance,
					flightTime,
					g,
					k
				)
			end
			local g, k = BallSim.feelFor("Receive")
			for _, c in { CONTACT, Vector3.new(-30, 1.2, 7), Vector3.new(10, 8.5, -3) } do
				for _, pitch in { 0, 25, 90 } do
					local want = before(c, pitch, g, k)
					local got = TouchMath.receiveVelocity(c, Vector3.xAxis, pitch, 1, 0, g, 1, k)
					expect.truthy(got == want, `contact {c} pitch {pitch}: {got} vs {want} (bit-identical)`)
					local a = math.rad(pitch)
					local aim = Vector3.new(math.cos(a), math.sin(a), 0)
					local built = TouchMath.buildReceive(
						Trajectory.new(c, Vector3.zero, T0, nil, G),
						T0,
						Vector3.xAxis,
						aim,
						1,
						0,
						1
					)
					expect.truthy(built.v0 == want, `buildReceive v0 at contact {c} pitch {pitch}`)
				end
			end
		end
	)

	test("T-027: touchExhausted = stamina below the (Zone-reduced) cost", function()
		local cost = Config.Stamina.SpikeCost
		local zoneCost = cost * Config.Zone.StaminaCostMultiplier
		expect.equal(TouchMath.touchExhausted(cost, cost, false), false)
		expect.equal(TouchMath.touchExhausted(cost - 0.01, cost, false), true)
		expect.equal(TouchMath.touchExhausted(zoneCost, cost, true), false)
		expect.equal(TouchMath.touchExhausted(zoneCost - 0.01, cost, true), true)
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
	-- T-018 Set. Real Config: short 12.2 / long 36.6 (T-063), target net top 10.4 (T-060) + 4 = 14.4, travel 1.1 s, hitbox r 5 up 3.
	local SET_CONTACT = Vector3.new(-8, 9, 0)
	local function setOld(): Trajectory.Trajectory
		-- A live ball that is at SET_CONTACT at T0 + 0.5 (plain drop-in from above).
		local g, k = BallSim.feelFor("Receive")
		local start = SET_CONTACT + Vector3.new(-3, 6, 0)
		local v0 = BallSim.solveLaunch(start, SET_CONTACT, 0.5, g, k)
		return Trajectory.new(start, v0, T0, nil, g, k)
	end

	test("set F, camera yaw +X pitch 0: passes (28.6, 14.4, 0) at t0 + 1.1 (T-063; was 19)", function()
		local old = setOld()
		local t = T0 + 0.5
		expect.vecNear(Trajectory.positionAt(old, t), SET_CONTACT, 1e-9, "old trajectory at contact")
		local traj = TouchMath.buildSet(old, t, Vector3.xAxis, Vector3.xAxis, false, 1)
		expect.vecNear(traj.p0, SET_CONTACT, 1e-9, "starts at the contact")
		expect.near(traj.t0, t, 1e-12, "t0 = t")
		expect.vecNear(Trajectory.positionAt(traj, t + 1.1), Vector3.new(28.6, 14.4, 0), 1e-4, "target")
		local g, k = BallSim.feelFor("Set")
		expect.near(traj.gravity, g, 1e-12, "Set gravity")
		expect.near(traj.drag, k, 1e-12, "Set drag")
	end)

	test("set R, same camera: passes (-44.6, 14.4, 0) (T-063; was -35)", function()
		local old = setOld()
		local t = T0 + 0.5
		local traj = TouchMath.buildSet(old, t, Vector3.xAxis, Vector3.xAxis, true, 1)
		expect.vecNear(Trajectory.positionAt(traj, t + 1.1), Vector3.new(-44.6, 14.4, 0), 1e-4, "back target")
	end)

	test("set pitch 60 -> distance 20.333; power scales; facing fallback (T-063; was 15)", function()
		expect.near(TouchMath.setDistance(60), 12.2 + 24.4 / 3, 1e-9, "pitch 60")
		expect.near(TouchMath.setDistance(-60), 12.2 + 24.4 / 3, 1e-9, "pitch -60")
		expect.near(TouchMath.setDistance(0), 36.6, 1e-9, "level")
		expect.near(TouchMath.setDistance(90), 12.2, 1e-9, "straight up")
		local old = setOld()
		local t = T0 + 0.5
		local aim60 = Vector3.new(math.cos(math.rad(60)), math.sin(math.rad(60)), 0)
		local traj = TouchMath.buildSet(old, t, Vector3.xAxis, aim60, false, 1)
		expect.vecNear(
			Trajectory.positionAt(traj, t + 1.1),
			Vector3.new(-8 + 12.2 + 24.4 / 3, 14.4, 0),
			1e-4,
			"pitch 60 target"
		)
		local weak = TouchMath.buildSet(old, t, Vector3.xAxis, Vector3.xAxis, false, 0.7)
		expect.vecNear(
			Trajectory.positionAt(weak, t + 1.1),
			Vector3.new(-8 + 36.6 * 0.7, 14.4, 0),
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

	test("R-007: set box, waist up, facing +X, root (0,3,0)", function()
		local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
		local function inSet(p: Vector3, mult: number?, tol: number?): boolean
			return TouchMath.setSweepHit(p, p, root, mult or 1, tol or 0)
		end
		-- T-225: the edges from Config's box (was literal 3.2 tall, 4.6 wide, 3 deep, up 1.6). T-141 / A-140: every face
		-- + TouchMath.touchGrowth() 0.1875.
		local S, g = Config.Set, TouchMath.touchGrowth()
		expect.near(g, 0.1875, 1e-12, "growth")
		local cy = 3 + S.BoxUp
		local waist, top = cy - S.BoxSize.Height / 2 - g, cy + S.BoxSize.Height / 2 + g
		local halfW, halfD = S.BoxSize.Width / 2 + g, S.BoxSize.Depth / 2 + g
		expect.truthy(waist < 3 and waist > 2, `the bottom stays at the waist ({waist})`)
		expect.truthy(inSet(Vector3.new(0, cy, 0)), "the centre: in")
		expect.truthy(inSet(Vector3.new(0, waist + 0.0875, 0)), "just above the grown waist: in")
		expect.equal(inSet(Vector3.new(0, waist - 0.1125, 0)), false, "below the waist: out")
		expect.equal(inSet(Vector3.new(0, cy, halfW + 0.1125)), false, "beyond the half-width: out")
		expect.truthy(inSet(Vector3.new(halfD - 0.0875, cy, 0)), "inside the half-depth: in")
		expect.equal(inSet(Vector3.new(halfD + 0.1125, cy, 0)), false, "beyond the half-depth: out")
		expect.truthy(inSet(Vector3.new(0, top - 0.0875, 0)), "just below the top: in")
		expect.equal(inSet(Vector3.new(0, top + 0.0625, 0)), false, "above the top: out")
		expect.truthy(
			inSet(Vector3.new(0, cy, S.BoxSize.Width / 2 * 1.15 + g - 0.03), 1.15),
			"Zone x1.15: the wider half-width"
		)
		expect.truthy(
			inSet(Vector3.new(halfD + 0.1125, cy, 0), 1, Config.Net.HitTolerance),
			"server tolerance: in"
		)
	end)

	test("R-007: set box follows yaw only and is swept", function()
		-- Facing +Z: width now runs along X, depth along Z; pitching the root doesn't tilt the box.
		local root = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(0, 4, 1))
		local box = TouchMath.setBox(root, 1)
		expect.vecNear(box.LookVector, Vector3.zAxis, 1e-6, "look horizontal")
		-- T-225: from Config's box (was x 2.2 in, z 1.8 out at half-depth 1.5)
		local S, g = Config.Set, TouchMath.touchGrowth()
		local cy = 3 + S.BoxUp
		local pw = Vector3.new(S.BoxSize.Width / 2 - 0.1, cy, 0)
		expect.truthy(TouchMath.setSweepHit(pw, pw, root, 1, 0), "x inside the half-width: in")
		local pd = Vector3.new(0, cy, S.BoxSize.Depth / 2 + g + 0.1125)
		expect.equal(
			TouchMath.setSweepHit(pd, pd, root, 1, 0),
			false,
			"z beyond the half-depth + growth: out"
		)
		-- A fast ball crossing the box between two frames is caught; one passing below the waist is not.
		local fx = CFrame.new(Vector3.new(0, 3, 0), Vector3.new(1, 3, 0))
		local frac = TouchMath.setSweepFraction(Vector3.new(-5, cy, 0), Vector3.new(5, cy, 0), fx, 1, 0)
		local halfD = S.BoxSize.Depth / 2
		expect.near(frac :: number, (-halfD - g + 5) / 10, 1e-6, "first contact at x = -half-depth - growth")
		local below = cy - S.BoxSize.Height / 2 - g - 0.3
		local low = TouchMath.setSweepHit(Vector3.new(-5, below, 0), Vector3.new(5, below, 0), fx, 1, 0)
		expect.equal(low, false, "below the waist: miss")
	end)
	-- T-019 -----------------------------------------------------------------------------------------------------
	local SPIKE_CONTACT = Vector3.new(-3, 14.7, 0)

	local function spikeOld(): Trajectory.Trajectory
		-- A live ball that is at SPIKE_CONTACT at T0 + 0.5.
		local g, k = BallSim.feelFor("Set")
		local start = SPIKE_CONTACT + Vector3.new(-4, -3, 0)
		local v0 = BallSim.solveLaunch(start, SPIKE_CONTACT, 0.5, g, k)
		return Trajectory.new(start, v0, T0, nil, g, k)
	end

	test("T-019: spike charge 1, aim (1,-0.3,0), power 1 -> |v0| MaxSpeed along aim", function()
		local aim = Vector3.new(1, -0.3, 0).Unit
		local old = spikeOld()
		local t = T0 + 0.5
		local traj = TouchMath.buildSpike(old, t, aim, 1, 1)
		expect.vecNear(traj.p0, SPIKE_CONTACT, 1e-5, "contact")
		expect.near(traj.t0, t, 1e-12, "t0 = t")
		expect.near(traj.v0.Magnitude, Config.Spike.MaxSpeed, 1e-4, "speed") -- T-226: 194.13 (was 140)
		expect.vecNear(traj.v0.Unit, aim, 1e-6, "along aim")
		local g, k = BallSim.feelFor("Spike")
		expect.near(traj.gravity, g, 1e-12, "spike gravity")
		expect.near(traj.drag, k, 1e-12, "spike drag")
	end)

	test("T-019: spike speed lerps 60..140, scales with power, charge from hold time", function()
		local lo, hi = Config.Spike.MinSpeed, Config.Spike.MaxSpeed -- T-226: 60..194.13 (was 60..140)
		expect.near(TouchMath.spikeSpeed(0), lo, 1e-12, "charge 0")
		expect.near(TouchMath.spikeSpeed(0.5), (lo + hi) / 2, 1e-12, "charge 0.5")
		expect.near(TouchMath.spikeSpeed(2), hi, 1e-12, "charge clamped")
		expect.near(
			TouchMath.spikeVelocity(Vector3.xAxis * 5, 1, 0.7).Magnitude,
			hi * 0.7,
			1e-4,
			"power 0.7 (Vector3 is float32)"
		)
		expect.near(TouchMath.spikeCharge(0.225), 0.5, 1e-12, "0.225 s of 0.45 (T-263)")
		expect.near(TouchMath.spikeCharge(1), 1, 1e-12, "capped")
	end)

	-- T-234 prep: the receive charge is a pure helper (ActionController's was inline), held time / Receive.ChargeTime
	test("T-234: receiveCharge = held / Receive.ChargeTime, clamped 0..1, read live", function()
		local ct = Tune.get("Receive.ChargeTime")
		expect.near(TouchMath.receiveCharge(0), 0, 1e-12, "no hold")
		expect.near(TouchMath.receiveCharge(ct / 2), 0.5, 1e-12, "half the charge time")
		expect.near(TouchMath.receiveCharge(ct), 1, 1e-12, "full at Receive.ChargeTime")
		expect.near(TouchMath.receiveCharge(ct + 5), 1, 1e-12, "capped")
		expect.near(TouchMath.receiveCharge(-1), 0, 1e-12, "a negative hold is 0")
		Tune.withOverrides({ ["Receive.ChargeTime"] = 0.5 }, function()
			expect.near(TouchMath.receiveCharge(0.25), 0.5, 1e-12, "reads the live tune")
		end)
	end)

	-- T-263 (human 7:2x PM Dec 8: "change it all to 0.45"; was 0.57 T-234, measured 2:05 AM Dec 7): spike, set and receive
	-- all reach full charge after 0.45 s held. The literal 0.45 is the human's number: any one action's ChargeTime back to
	-- its T-234 value 0.57 (or the older 0.4 / 0.35 / 0.35) fails its row.
	test("T-263: spike, set and receive are full after 0.45 s held, half at 0.225 s", function()
		local HUMAN = 0.45
		local rows = {
			{ "Spike", TouchMath.spikeCharge, 0.4 },
			{ "Set", TouchMath.setCharge, 0.35 },
			{ "Receive", TouchMath.receiveCharge, 0.35 },
		}
		for _, row in rows do
			local name, charge, old = row[1] :: string, row[2] :: (number) -> number, row[3] :: number
			expect.near(Tune.get(`{name}.ChargeTime`), HUMAN, 1e-12, `{name}.ChargeTime = the human's 0.45 s`)
			expect.near(charge(HUMAN), 1, 0.001, `{name}: full at 0.45 s held`)
			expect.near(charge(HUMAN / 2), 0.5, 0.001, `{name}: half at 0.225 s held`)
			expect.near(charge(0), 0, 1e-12, `{name}: no hold = 0`)
			expect.near(charge(5), 1, 1e-12, `{name}: capped at 1`)
			expect.truthy(charge(HUMAN - 1 / 60) < 1 - 0.01, `{name}: one 60 fps frame short is not full`)
			expect.truthy(charge(old) < 0.95, `{name}: the pre-T-234 {old} s hold is still not a full charge`)
			expect.truthy(
				charge(0.57 / 2) > 0.6,
				`{name}: half the T-234 0.57 s hold is past half now (0.45 s, not 0.57)`
			)
			-- the helper reads the live tune, no literal
			Tune.withOverrides({ [`{name}.ChargeTime`] = 0.5 }, function()
				expect.near(charge(0.25), 0.5, 1e-12, `{name}: reads {name}.ChargeTime`)
			end)
		end
		expect.near(
			Tune.get("Jump.ChargeTime"),
			0.33,
			1e-12,
			"Jump.ChargeTime: T-246 human 10:02 PM Dec 7 (measured; was 0.5)"
		)
		expect.near(Tune.get("SelfToss.ChargeTime"), 0.8, 1e-12, "the toss unchanged (not measured)")
	end)

	test("T-052: LMB held from the ground starts the spike charge at our take-off", function()
		expect.truthy(
			TouchMath.spikeStartFromGround(true, false, true),
			"held + our jump -> start at take-off"
		)
		expect.truthy(
			not TouchMath.spikeStartFromGround(true, true, true),
			"held but consumed by a receive -> no"
		)
		expect.truthy(
			not TouchMath.spikeStartFromGround(false, false, true),
			"released before take-off -> no"
		)
		expect.truthy(
			not TouchMath.spikeStartFromGround(true, false, false),
			"held + fall without a jump -> no"
		)
		local takeoff = 50
		expect.near(
			TouchMath.spikeCharge((takeoff + 0.225) - takeoff),
			0.5,
			1e-12,
			"take-off + 0.225 s = 0.5 (ChargeTime 0.45, T-263)"
		)
	end)

	test("T-052: the floor cancels a take-off charge only after airborne or the grace", function()
		local grace = Config.Spike.TakeoffGrace
		expect.near(grace, 0.15, 1e-12, "TakeoffGrace default")
		expect.truthy(
			not TouchMath.spikeLandingCancels(false, false, 0, grace),
			"launch frame, still grounded -> keep"
		)
		expect.truthy(
			not TouchMath.spikeLandingCancels(false, false, 0.149, grace),
			"inside the grace -> keep"
		)
		expect.truthy(
			TouchMath.spikeLandingCancels(false, false, 0.15, grace),
			"grace over, never left -> cancel"
		)
		expect.truthy(not TouchMath.spikeLandingCancels(true, true, 0.3, grace), "airborne -> keep")
		expect.truthy(
			TouchMath.spikeLandingCancels(false, true, 0.05, grace),
			"been airborne, landed -> cancel"
		)
		expect.truthy(
			TouchMath.spikeLandingCancels(false, true, nil, grace),
			"air-started charge, landed -> cancel"
		)
		expect.truthy(
			TouchMath.spikeLandingCancels(false, false, nil, grace),
			"no take-off, grounded -> cancel (as T-019)"
		)
	end)

	test("R-029: spikePressKind (press after our jump release, before FloorMaterial = Air)", function()
		local grace = Config.Spike.TakeoffGrace
		local f = 1 / 60
		local rel = 100
		expect.equal(
			TouchMath.spikePressKind(false, nil, rel - f, grace, false),
			"ground",
			"before release -> T-052 path"
		)
		for frames = 0, 3 do
			expect.equal(
				TouchMath.spikePressKind(false, rel, rel + frames * f, grace, false),
				"air",
				`release +{frames} frames, still on the floor -> air`
			)
		end
		expect.equal(TouchMath.spikePressKind(true, rel, rel + 0.4, grace, false), "air", "airborne -> air")
		expect.equal(
			TouchMath.spikePressKind(false, rel, rel + 0.05, grace, true),
			"ground",
			"landed -> ground"
		)
		expect.equal(
			TouchMath.spikePressKind(false, rel, rel + grace + f, grace, false),
			"ground",
			"grace over, never left"
		)
		expect.equal(
			TouchMath.spikePressKind(false, nil, rel + 0.5, grace, false),
			"ground",
			"walk-off, grounded"
		)
		expect.equal(
			TouchMath.spikePressKind(true, nil, rel + 0.5, grace, false),
			"air",
			"walk-off, airborne"
		)
	end)

	test("T-019: spike hitbox sphere around the raised hand, swept", function()
		local root = CFrame.new(Vector3.new(0, 10, 0), Vector3.new(1, 10, 0))
		local centre, radius = TouchMath.spikeHand(root, 1)
		expect.vecNear(centre, Vector3.new(1, 13, 0), 1e-9, "hand = root + up 3 + facing 1")
		expect.near(radius, 5, 1e-12, "radius")
		local function inSpike(p: Vector3, mult: number?, tol: number?): boolean
			return TouchMath.spikeSweepHit(p, p, root, mult or 1, tol or 0)
		end
		-- T-141 / A-140: radius 5 + TouchMath.touchGrowth() 0.1875 = 5.1875
		expect.truthy(inSpike(Vector3.new(1, 18.1, 0)), "5.1 above the hand: in")
		expect.equal(inSpike(Vector3.new(1, 18.3, 0)), false, "5.3 above: out")
		expect.truthy(inSpike(Vector3.new(1, 18.6, 0), 1.15), "Zone x1.15: r 5.75")
		expect.truthy(inSpike(Vector3.new(1, 18.6, 0), 1, Config.Net.HitTolerance), "server tolerance")
		-- A fast ball crossing between two frames is caught at its entry point.
		local frac = TouchMath.spikeSweepFraction(Vector3.new(-9, 13, 0), Vector3.new(11, 13, 0), root, 1, 0)
		expect.near(
			frac :: number,
			(-4 - TouchMath.touchGrowth() + 9) / 20,
			1e-9,
			"enters at x = -4 - growth"
		)
		expect.equal(
			TouchMath.spikeSweepFraction(Vector3.new(-9, 19, 0), Vector3.new(11, 19, 0), root, 1, 0),
			nil,
			"passes above: miss"
		)
		expect.equal(
			TouchMath.spikeSweepFraction(Vector3.new(-20, 13, 0), Vector3.new(-10, 13, 0), root, 1, 0),
			nil,
			"stops short: miss"
		)
	end)

	test(
		"T-019: feint from (-3, 14.7, 0), aim yaw +X: clears 10.5 at the net, lands x in (0, 12.2] (T-063; was 9)",
		function()
			local old = spikeOld()
			local t = T0 + 0.5
			local aim = Vector3.new(1, -0.2, 0).Unit
			local traj = TouchMath.buildFeint(old, t, Vector3.xAxis, aim)
			expect.vecNear(traj.p0, SPIKE_CONTACT, 1e-5, "contact")
			local tc = Trajectory.planeCrossTime(traj, "X", 0)
			expect.truthy(tc, "crosses the net plane")
			local atNet = Trajectory.positionAt(traj, tc :: number)
			expect.truthy(atNet.Y >= 10.5, `y at the net {atNet.Y} >= 10.5`)
			local _, landPos = Trajectory.landing(traj, BallSim.floorContactY())
			expect.truthy(landPos.X > 0 and landPos.X <= 12.2 + 1e-5, `lands at x {landPos.X}`)
			expect.near(landPos.Z, 0, 1e-6, "straight along the yaw")
			local g, k = BallSim.feelFor("Feint")
			expect.near(traj.gravity, g, 1e-12, "feint gravity")
			expect.near(traj.drag, k, 1e-12, "feint drag")
			-- Average horizontal speed contact -> landing point never exceeds Feint.Speed (drag makes the launch a bit faster).
			local landTime = Trajectory.landing(traj, BallSim.floorContactY())
			local average = Vector3.new(landPos.X - traj.p0.X, 0, landPos.Z - traj.p0.Z).Magnitude
				/ (landTime - t)
			expect.truthy(
				average <= Config.Feint.Speed + 1e-5, -- T-063: float32 target at 12.2
				`average horizontal speed {average} <= Feint.Speed`
			)
		end
	)

	test("T-019: feint target follows the yaw, goes straight across when aimed away", function()
		local diag = TouchMath.feintTarget(SPIKE_CONTACT, Vector3.new(1, 0, 1), Vector3.xAxis)
		expect.vecNear(
			diag,
			Vector3.new(12.2, FLOOR_Y, 15.2),
			1e-5,
			"45 deg: 15.2 studs along x and z (T-063; was 9 / 12)"
		)
		local back = TouchMath.feintTarget(SPIKE_CONTACT, -Vector3.xAxis, Vector3.xAxis)
		expect.vecNear(back, Vector3.new(12.2, FLOOR_Y, 0), 1e-5, "aimed away: straight across")
		local fromB = TouchMath.feintTarget(Vector3.new(3, 14.7, 2), -Vector3.xAxis, -Vector3.xAxis)
		expect.vecNear(fromB, Vector3.new(-12.2, FLOOR_Y, 2), 1e-5, "from side B")
		local up = TouchMath.feintTarget(SPIKE_CONTACT, Vector3.yAxis, Vector3.xAxis)
		expect.vecNear(up, Vector3.new(12.2, FLOOR_Y, 0), 1e-5, "camera straight up: facing")
	end)

	test("T-019: feint from low near the net still clears (longer flight)", function()
		local contact = Vector3.new(-1, 8, 0)
		local g, k = BallSim.feelFor("Feint")
		local target = TouchMath.feintTarget(contact, Vector3.xAxis, Vector3.xAxis)
		local flight = TouchMath.feintFlightTime(contact, target, g, k)
		expect.truthy(flight > 7 / Config.Feint.Speed, `flight {flight} longer than the speed limit`)
		local traj = Trajectory.new(contact, BallSim.solveLaunch(contact, target, flight, g, k), 0, nil, g, k)
		local tc = Trajectory.planeCrossTime(traj, "X", 0) :: number
		expect.truthy(Trajectory.positionAt(traj, tc).Y >= 10.5, "clears")
	end)

	test("T-019: reported root plausible within RootTrustDistance of a recent history position", function()
		local recent = { Vector3.new(-6, 3.75, 0), Vector3.new(-6, 4.4, 0), Vector3.new(-6, 5.5, 0) }
		local d = Config.Net.RootTrustDistance
		expect.truthy(
			TouchMath.rootPlausible(Vector3.new(-6, 7.9, 0), recent, d),
			"peak of a jump the server lags"
		)
		expect.truthy(TouchMath.rootPlausible(Vector3.new(-6, 5.5 + d, 0), recent, d), "exactly at the bound")
		expect.equal(TouchMath.rootPlausible(Vector3.new(-6, 5.6 + d, 0), recent, d), false, "past the bound")
		expect.equal(TouchMath.rootPlausible(Vector3.new(20, 4, 0), recent, d), false, "teleport claim")
		expect.equal(TouchMath.rootPlausible(Vector3.new(-6, 4, 0), {}, d), false, "no history")
	end)

	test(
		"T-057 / A-035: RootTrustDistance 14 covers the SPIKED jump trailed 0.25 s at sprint speed",
		function()
			expect.equal(Config.Net.RootTrustDistance, 14)
			-- T-057: vertical 11.95 (v0 72.318 rise with 0.25 s of lag) + a little float -> 12.1 up, + 6 horizontal
			-- (24 studs/s x 0.25 s) = 13.5 from the last sample
			local recent = { Vector3.new(-6, 3, 0) }
			local claim = Vector3.new(-6 + 6, 3 + 12.1, 0)
			expect.truthy(
				TouchMath.rootPlausible(claim, recent, Config.Net.RootTrustDistance),
				"approach spike apex"
			)
			expect.equal(TouchMath.rootPlausible(claim, recent, 12), false, "the old 12 rejected it")
		end
	)

	test("R-010: airborneByHeight measures from the surface below, not from Y = 0", function()
		local hip, half = 2, 1 -- R15 default: standing root Y = 3 above the surface
		local m = Config.Net.AirborneHeightMargin
		expect.equal(TouchMath.airborneByHeight(3, 0, hip, half), false, "standing on the floor")
		expect.equal(
			TouchMath.airborneByHeight(4, 1, hip, half),
			false,
			"standing on a 1-stud part: not airborne"
		)
		expect.truthy(TouchMath.airborneByHeight(4, 0, hip, half), "1 stud above the floor: airborne")
		expect.equal(TouchMath.airborneByHeight(3 + m, 0, hip, half), false, "exactly at the margin")
		expect.truthy(TouchMath.airborneByHeight(3 + m + 0.01, 0, hip, half), "just past the margin")
		expect.truthy(TouchMath.airborneByHeight(3, nil, hip, half), "no surface within the ray")
		local len = TouchMath.airborneRayLength(hip, half)
		expect.truthy(len > hip + half + m, "ray reaches past the airborne threshold")
	end)

	test("A-020: nearestDistance is the distance to the closest history sample", function()
		local recent = { Vector3.new(-6, 3, 0), Vector3.new(-5, 3, 0), Vector3.new(-4, 3, 0) }
		expect.near(
			TouchMath.nearestDistance(Vector3.new(-3, 3, 0), recent),
			1,
			1e-9,
			"walking setter ahead of history"
		)
		expect.near(
			TouchMath.nearestDistance(Vector3.new(-5, 7, 0), recent),
			4,
			1e-9,
			"jump peak above history"
		)
		expect.near(TouchMath.nearestDistance(Vector3.new(-5, 3, 0), recent), 0, 1e-9, "on a sample")
		expect.equal(TouchMath.nearestDistance(Vector3.new(0, 0, 0), {}), math.huge, "no history")
	end)
end
