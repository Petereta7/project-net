--!strict
-- T-024 Dive: lunge profile, timing windows, dive box and pop. Real Config: Distance 21 (T-129, was 14), Duration 0.35, Recovery 0.8,
-- HitWindowAfter 0.2, box 3.5 x 2 x 5 at root + facing 1.5 - up 1.5, PopTargetX 15 (T-040), PopApexY 22, Dive feel.

local BallSim = require("../src/shared/BallSim")
local FLOOR_Y = BallSim.floorContactY() -- T-141: the ball centre on the floor (= the radius, 0.75 before)
local Config = require("../src/shared/Config")
local DiveMath = require("../src/shared/DiveMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local T0 = 500

return function(test)
	test = require("./BallTime1")(test, {
		"dive pop from (-27, 1.2, 6) on side A: apex 22, lands (-20.3, floor contact, 3) (T-063 court; was -20 -> -15)",
		"dive pop on side B mirrors the target",
	})
	test("lungeOffset: endpoints 0 and 21 (T-129), monotonic, clamped", function()
		expect.near(DiveMath.lungeOffset(0), 0, 1e-9, "offset(0)")
		expect.near(DiveMath.lungeOffset(Config.Dive.Duration), 21, 1e-9, "offset(Duration)")
		expect.near(DiveMath.lungeOffset(-1), 0, 1e-9, "before start")
		expect.near(DiveMath.lungeOffset(5), 21, 1e-9, "after end")
		local prev = -1
		for i = 0, 100 do
			local v = DiveMath.lungeOffset(Config.Dive.Duration * i / 100)
			expect.truthy(v > prev, `monotonic at step {i}`)
			prev = v
		end
		expect.truthy(
			DiveMath.lungeOffset(0.175) > 10.5,
			"ease-out: more than half the distance at half time"
		)
	end)

	test("lungeSpeed is the derivative of lungeOffset, 0 outside the lunge", function()
		local h = 1e-5
		for _, t in { 0.01, 0.1, 0.2, 0.3 } do
			local numeric = (DiveMath.lungeOffset(t + h) - DiveMath.lungeOffset(t - h)) / (2 * h)
			expect.near(DiveMath.lungeSpeed(t), numeric, 1e-3, `speed at {t}`)
		end
		expect.near(DiveMath.lungeSpeed(0), 120, 1e-9, "initial speed 2 x 21 / 0.35")
		expect.equal(DiveMath.lungeSpeed(-0.01), 0, "before")
		expect.equal(DiveMath.lungeSpeed(0.35), 0, "at the end")
	end)

	-- R-190: the client sets the lunge velocity once per frame and holds it for the whole frame. Integrate that frame by frame
	-- at a constant `fps` (set at elapsed = k x dt, held dt, the lunge ends once elapsed >= Duration) with a given drive.
	local function lungeTotal(drive: (number, number) -> number, fps: number): number
		local dt = 1 / fps
		local total, k = 0, 0
		while k * dt < Config.Dive.Duration do
			total += drive(k * dt, dt) * dt
			k += 1
		end
		return total
	end
	local function stepDrive(e: number, dt: number): number
		return DiveMath.lungeStepSpeed(e, dt)
	end
	local function startOfFrameDrive(e: number, _dt: number): number
		return DiveMath.lungeSpeed(e)
	end

	-- Mutation (seen, restored): lungeStepSpeed returning lungeSpeed(elapsed) -> this row (23.05 at 30 fps) and the edge row fail.
	test("R-190: lungeStepSpeed sums to Dive.Distance at 30 / 60 / 144 fps (21 and 14)", function()
		for _, fps in { 30, 60, 144 } do
			expect.near(lungeTotal(stepDrive, fps), 21, 0.01, `Distance 21 at {fps} fps`)
		end
		Tune.withOverrides({ ["Dive.Distance"] = 14 }, function()
			for _, fps in { 30, 60, 144 } do
				expect.near(lungeTotal(stepDrive, fps), 14, 0.01, `Distance 14 at {fps} fps`)
			end
		end)
	end)

	test(
		"R-190 mutation: driving at the start-of-frame lungeSpeed overshoots (23.0 / 22.0 / 21.4) and fails the bar",
		function()
			local want = { [30] = 23.0, [60] = 22.0, [144] = 21.41 }
			for _, fps in { 30, 60, 144 } do
				local got = lungeTotal(startOfFrameDrive, fps)
				expect.near(got, want[fps], 0.05, `lungeSpeed drive at {fps} fps`)
				expect.truthy(math.abs(got - 21) > 0.01, `fails the 21 +- 0.01 bar at {fps} fps`)
			end
		end
	)

	test(
		"R-190: lungeStepSpeed edges (remainder frame, dt 0, before / after the lunge, never above lungeSpeed(0))",
		function()
			local d = Config.Dive.Duration
			-- last frame past Duration covers only the remainder
			local e, dt = d - 0.01, 1 / 30
			expect.near(
				DiveMath.lungeStepSpeed(e, dt) * dt,
				21 - DiveMath.lungeOffset(e),
				1e-9,
				"remainder only"
			)
			expect.equal(DiveMath.lungeStepSpeed(0.1, 0), 0, "dt 0")
			expect.equal(DiveMath.lungeStepSpeed(0.1, -1 / 60), 0, "dt < 0")
			expect.equal(DiveMath.lungeStepSpeed(-0.01, 1 / 60), 0, "before the start")
			expect.equal(DiveMath.lungeStepSpeed(d, 1 / 60), 0, "at the end")
			expect.equal(DiveMath.lungeStepSpeed(d + 0.1, 1 / 60), 0, "after the end")
			-- HistoryStamp's peak bound (lungeSpeed(0) = 120) stays >= every per-frame drive
			for _, fps in { 30, 60, 144, 240 } do
				expect.truthy(
					DiveMath.lungeStepSpeed(0, 1 / fps) <= DiveMath.lungeSpeed(0),
					`bounded at {fps} fps`
				)
			end
			-- the average over the frame: below the start speed, above the end-of-frame speed
			expect.truthy(
				DiveMath.lungeStepSpeed(0.1, 1 / 60) < DiveMath.lungeSpeed(0.1),
				"below start-of-frame"
			)
			expect.truthy(
				DiveMath.lungeStepSpeed(0.1, 1 / 60) > DiveMath.lungeSpeed(0.1 + 1 / 60),
				"above end-of-frame"
			)
		end
	)

	test("hit window [0, 0.55] and busy [0, 1.15) after the dive start", function()
		expect.equal(DiveMath.inHitWindow(T0, nil), false, "no dive")
		expect.equal(DiveMath.inHitWindow(T0 - 0.01, T0), false, "before")
		expect.equal(DiveMath.inHitWindow(T0, T0), true, "start")
		expect.equal(DiveMath.inHitWindow(T0 + 0.55, T0), true, "end of lunge + 0.2")
		expect.equal(DiveMath.inHitWindow(T0 + 0.56, T0), false, "after")
		expect.equal(DiveMath.busy(T0 + 1.14, T0), true, "recovering")
		expect.equal(DiveMath.busy(T0 + 1.16, T0), false, "recovered")
		expect.equal(DiveMath.busy(T0, nil), false, "no dive")
	end)

	test("cost and canAfford (Zone reduces the cost)", function()
		expect.equal(DiveMath.canAfford(15, false), true, "exactly 15")
		expect.equal(DiveMath.canAfford(14.9, false), false, "< 15 does nothing")
		expect.near(DiveMath.cost(true), 15 * 0.7, 1e-9, "Zone cost")
		expect.equal(DiveMath.canAfford(10.5, true), true, "Zone: 10.5 is enough")
	end)

	test("direction: move direction, else facing, horizontal", function()
		expect.vecNear(DiveMath.direction(Vector3.new(0, 0, 2), Vector3.xAxis), Vector3.zAxis, 1e-9, "move")
		expect.vecNear(
			DiveMath.direction(Vector3.zero, Vector3.new(-1, 0.5, 0)),
			-Vector3.xAxis,
			1e-9,
			"facing"
		)
	end)

	-- Mutation (seen, restored): dropOnDeath with `health < 0` -> the "0, diving" row fails.
	test("R-193: dropOnDeath drops a running dive at Health <= 0 only", function()
		expect.equal(DiveMath.dropOnDeath(100, true), false, "alive, diving")
		expect.equal(DiveMath.dropOnDeath(0.01, true), false, "barely alive, diving")
		expect.equal(DiveMath.dropOnDeath(0, true), true, "0, diving")
		expect.equal(DiveMath.dropOnDeath(-5, true), true, "-5, diving")
		expect.equal(DiveMath.dropOnDeath(0, false), false, "0, not diving")
		expect.equal(DiveMath.dropOnDeath(100, false), false, "alive, not diving")
	end)

	-- Mutation (seen, restored): deathVelocity keeping v.X -> the "flat zeroed" row fails; returning v.Y unguarded ->
	-- the NaN / inf rows fail.
	test("R-193 part 2: deathVelocity zeroes the flat part, keeps Y, NaN-safe", function()
		-- Exact component checks (not vecNear: a NaN component compares false against any tolerance and would pass).
		local function same(v: Vector3, x: number, y: number, z: number, what: string)
			expect.equal(v.X, x, what .. " X")
			expect.equal(v.Y, y, what .. " Y")
			expect.equal(v.Z, z, what .. " Z")
		end
		same(DiveMath.deathVelocity(Vector3.new(117, -3, 82.9)), 0, -3, 0, "flat zeroed, Y kept")
		same(DiveMath.deathVelocity(Vector3.new(-40, 12.5, 0)), 0, 12.5, 0, "rising, -X")
		same(DiveMath.deathVelocity(Vector3.zero), 0, 0, 0, "still body (fall-out death, no dive)")
		same(DiveMath.deathVelocity(Vector3.new(5, 0 / 0, 5)), 0, 0, 0, "NaN Y -> 0")
		same(DiveMath.deathVelocity(Vector3.new(0 / 0, 4, 0 / 0)), 0, 4, 0, "NaN flat -> 0")
		same(DiveMath.deathVelocity(Vector3.new(1, math.huge, 1)), 0, 0, 0, "inf Y -> 0")
		same(DiveMath.deathVelocity(Vector3.new(1, -math.huge, 1)), 0, 0, 0, "-inf Y -> 0")
	end)

	-- Mutation (seen, restored): dropping the Died hook, the deathVelocity write or the remove() disconnect -> this row fails.
	test(
		"R-193 part 2: the server zeroes a dead character's flat velocity on Humanoid.Died (source rows)",
		function()
			local fs = require("@lune/fs")
			local src = fs.readFile("src/server/Services/PlayerStateService.luau")
			expect.truthy(
				string.find(src, "state.diedConn = humanoid.Died:Once(function()", 1, true),
				"Died hook per character"
			)
			expect.truthy(string.find(src, "stopDeadBody(character)", 1, true), "the hook stops the body")
			expect.truthy(
				string.find(
					src,
					"part.AssemblyLinearVelocity = DiveMath.deathVelocity(part.AssemblyLinearVelocity)",
					1,
					true
				),
				"every part's velocity goes through deathVelocity"
			)
			local _, removeAt = string.find(src, "local function remove(player: Actor)", 1, true)
			expect.truthy(removeAt, "remove() found")
			expect.truthy(
				string.find(src, "state.diedConn:Disconnect()", removeAt, true),
				"remove() disconnects the hook"
			)
		end
	)

	test("dive box hugs the floor ahead of the root", function()
		local root = CFrame.lookAt(Vector3.new(-20, 3, 6), Vector3.new(-20, 3, 7)) -- facing +Z
		local box, size = TouchMath.diveBox(root, 1)
		expect.vecNear(box.Position, Vector3.new(-20, 1.5, 7.5), 1e-6, "centre")
		expect.vecNear(size, Vector3.new(3.5, 2, 5), 1e-9, "size")
		expect.vecNear(box.LookVector, Vector3.zAxis, 1e-6, "along the dive")
		-- Ball centre at floor contact height 3.5 studs ahead (inside), and 7 studs ahead (outside).
		local inside = Vector3.new(-20, FLOOR_Y, 9.5)
		expect.truthy(TouchMath.diveSweepHit(inside, inside, root, 1, 0), "inside")
		local outside = Vector3.new(-20, FLOOR_Y, 13)
		expect.equal(TouchMath.diveSweepHit(outside, outside, root, 1, 0), false, "outside")
		-- A ball falling through the box between two frames is caught by the sweep.
		expect.truthy(
			TouchMath.diveSweepHit(Vector3.new(-20, 6, 8), Vector3.new(-20, -1, 8), root, 1, 0),
			"swept"
		)
	end)

	test(
		"dive pop from (-27, 1.2, 6) on side A: apex 22, lands (-20.3, floor contact, 3) (T-063 court; was -20 -> -15)",
		function()
			local contact = Vector3.new(-27, 1.2, 6)
			-- Incoming ball whose position at T0 is the contact.
			local old = Trajectory.new(contact, Vector3.new(5, -20, 0), T0, nil, 80, 0)
			local traj, flight = TouchMath.buildDive(old, T0, -1)
			expect.vecNear(traj.p0, contact, 1e-9, "starts at the contact")
			expect.equal(traj.t0, T0, "t0 = touch time")
			local g, k = BallSim.feelFor("Dive")
			expect.near(traj.gravity, g, 1e-9, "Dive feel gravity")
			expect.near(traj.drag, k, 1e-9, "Dive feel drag")
			local apex = Trajectory.positionAt(traj, Trajectory.apexTime(traj))
			expect.near(apex.Y, 22, 1e-3, "apex y")
			local landTime, landPos = Trajectory.landing(traj, BallSim.floorContactY())
			expect.vecNear(landPos, Vector3.new(-20.3, FLOOR_Y, 3), 1e-3, "lands mid-court")
			expect.near(landTime - T0, flight, 1e-3, "flight time")
			expect.truthy(flight > 1.4 and flight < 1.9, `flight time {flight} in (1.4, 1.9)`)
			print(string.format("        dive pop flight time %.4f s", flight))
		end
	)

	test("dive pop on side B mirrors the target", function()
		local target = TouchMath.divePopTarget(Vector3.new(15, 1, -8), 1)
		expect.vecNear(
			target,
			Vector3.new(20.3, FLOOR_Y, -4),
			1e-5,
			"side B target (T-063: PopTargetX 20.3, float32)"
		)
	end)

	test("A-025: claimed root near the predicted lunge path passes, far off fails", function()
		local start = Vector3.new(-6, 3, 0)
		local dir = -Vector3.xAxis
		local predicted = DiveMath.predictedRoot(start, dir, 0.2)
		expect.vecNear(predicted, Vector3.new(-6 - DiveMath.lungeOffset(0.2), 3, 0), 1e-9, "predicted x")
		local trust = Config.Net.RootTrustDistance
		expect.truthy(
			DiveMath.lungeRootPlausible(predicted + Vector3.new(0, 0, 1), start, dir, 0.2, trust),
			"1 stud off passes"
		)
		expect.near(
			DiveMath.lungeRootOffset(predicted + Vector3.new(0, 0, 1), start, dir, 0.2),
			1,
			1e-9,
			"offset 1"
		)
		expect.truthy(
			not DiveMath.lungeRootPlausible(predicted + Vector3.new(trust + 1, 0, 0), start, dir, 0.2, trust),
			"past the bound fails"
		)
		-- The trailing server copy (still at the start) would be 11.7 studs from the claim: with the old bound of 8 the
		-- history check alone rejected it (A-035 raised the bound to 12, T-057 to 14; the lunge check still covers longer lunges).
		expect.truthy((predicted - start).Magnitude > 8, "history alone would reject at the old bound")
	end)

	test("A-025: validDirection accepts finite horizontal vectors, flattens and normalises", function()
		expect.vecNear(
			DiveMath.validDirection(Vector3.new(-3, 5, 0)) :: Vector3,
			-Vector3.xAxis,
			1e-9,
			"flattened unit"
		)
		expect.equal(DiveMath.validDirection(Vector3.new(0, 1, 0)), nil, "vertical")
		expect.equal(DiveMath.validDirection(Vector3.zero), nil, "zero")
		expect.equal(DiveMath.validDirection(Vector3.new(0 / 0, 0, 1)), nil, "NaN")
		expect.equal(DiveMath.validDirection(Vector3.new(math.huge, 0, 1)), nil, "inf")
		expect.equal(DiveMath.validDirection("x"), nil, "string")
		expect.equal(DiveMath.validDirection(nil), nil, "nil")
		expect.equal(DiveMath.validDirection({ X = 1, Y = 0, Z = 0 }), nil, "table")
	end)

	test("T-038 inHitWindow reads Dive.Duration through Tune at use time", function()
		Tune.resetAll()
		Tune.set("Dive.Duration", 0.5)
		expect.truthy(DiveMath.inHitWindow(T0 + 0.6, T0), "0.6 < 0.5 + 0.2")
		expect.truthy(not DiveMath.inHitWindow(T0 + 0.75, T0), "0.75 > 0.7")
		expect.truthy(DiveMath.busy(T0 + 1.2, T0), "busy until 0.5 + 0.8")
		Tune.resetAll()
		expect.truthy(not DiveMath.inHitWindow(T0 + 0.6, T0), "default 0.35 + 0.2 = 0.55")
	end)
end
