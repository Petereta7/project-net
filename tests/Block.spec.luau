--!strict
-- T-023 Block (+ wipe): pure geometry and launch velocities from TouchMath. Real Config: Block box Width x Height x
-- Depth at root + up BoxUp + facing BoxForward (T-127: 5.8 x 6.8 x 1.2, up 0.2, facing 0.6), ReflectSpeedMultiplier 0.6,
-- DownAngle 30, WipeCarry 0.8, WipeLift 0.25, wipe band 1. Contact heights are derived from the box, not pinned.

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local T0 = 1000
local V_IN = Vector3.new(-100, -30, 0)
-- Blocker on side A (X < 0), 1 stud from the net, root at y 5 (mid-jump), facing +X (toward the net).
local ROOT_A = CFrame.lookAt(Vector3.new(-1, 5, 0), Vector3.new(0, 5, 0))
-- Box centre y = 5 + BoxUp, top = centre + Height / 2, wipe band = y >= top - WipeBandHeight (T-127: 5.2 / 8.6 / 7.6).
-- LOW sits 1.1 below the band (inside the box), TOP 0.4 under the top (inside the band); x -0.4 = the box centre.
local BOX_TOP_Y = 5 + Config.Block.BoxUp + Config.Block.Height / 2
local BAND_Y = BOX_TOP_Y - Config.Spike.WipeBandHeight
local LOW_CONTACT = Vector3.new(-0.4, BAND_Y - 1.1, 0)
local TOP_CONTACT = Vector3.new(-0.4, BOX_TOP_Y - 0.4, 0)

-- A straight (drag-free) incoming path with velocity exactly V_IN at T0 (so velocityAt(T0) = V_IN).
local function incoming(contact: Vector3): Trajectory.Trajectory
	return Trajectory.new(contact, V_IN, T0, nil, 80, 0)
end

return function(test)
	test = require("./BallTime1")(test, {
		"block sweep: a spike through the hands hits (with ball radius), one passing above misses",
	})
	test(
		"normal block: side A facing +X, v_in (-100,-30,0), power 1 -> (54.2,-31.3,0), speed 62.6",
		function()
			local v = TouchMath.blockVelocity(V_IN, ROOT_A, 1)
			expect.vecNear(v, Vector3.new(54.25, -31.32, 0), 0.05, "v_out")
			expect.near(v.Magnitude, V_IN.Magnitude * 0.6, 1e-3, "speed = |v_in| x 0.6")
			expect.near(v.Magnitude, 62.6, 0.05, "speed 62.6")
			local traj, wipe = TouchMath.buildBlock(incoming(LOW_CONTACT), T0, ROOT_A, 1, 1, "Spike")
			expect.equal(wipe, false, "low contact of a spike is a normal block")
			expect.vecNear(traj.v0, v, 1e-4, "buildBlock uses blockVelocity")
			expect.vecNear(traj.p0, LOW_CONTACT, 1e-6, "starts at the rewound contact")
			expect.equal(traj.t0, T0, "t0 = touch time")
			local g, k = BallSim.feelFor("Block")
			expect.near(traj.gravity, g, 1e-9, "Block feel gravity")
			expect.near(traj.drag, k, 1e-9, "Block feel drag")
		end
	)

	test("power scales a normal block", function()
		local v = TouchMath.blockVelocity(V_IN, ROOT_A, 0.7)
		expect.near(v.Magnitude, V_IN.Magnitude * 0.6 * 0.7, 1e-3, "x power")
	end)

	test("wipe: incoming Spike in the top band -> (-80, 26.1, 0)", function()
		expect.truthy(TouchMath.blockInWipeBand(TOP_CONTACT, ROOT_A, 1), "top contact in band")
		expect.equal(TouchMath.blockInWipeBand(LOW_CONTACT, ROOT_A, 1), false, "low contact not in band")
		local traj, wipe = TouchMath.buildBlock(incoming(TOP_CONTACT), T0, ROOT_A, 1, 1, "Spike")
		expect.equal(wipe, true, "wipe")
		expect.vecNear(traj.v0, Vector3.new(-80, 26.1, 0), 0.05, "wipe v_out")
		expect.vecNear(
			TouchMath.wipeVelocity(V_IN),
			Vector3.new(-80, V_IN.Magnitude * 0.25, 0),
			1e-4,
			"formula"
		)
	end)

	test("top-band contact of a non-spike is a normal block", function()
		local traj, wipe = TouchMath.buildBlock(incoming(TOP_CONTACT), T0, ROOT_A, 1, 1, "Set")
		expect.equal(wipe, false, "a set is never wiped")
		expect.vecNear(traj.v0, TouchMath.blockVelocity(V_IN, ROOT_A, 1), 1e-4, "normal block")
	end)

	test("facing -X (wrong way, into own court) -> mirrored incoming horizontal", function()
		local wrong = CFrame.lookAt(Vector3.new(-1, 5, 0), Vector3.new(-2, 5, 0))
		local v = TouchMath.blockVelocity(V_IN, wrong, 1)
		expect.vecNear(v, Vector3.new(54.25, -31.32, 0), 0.05, "same as facing the net for a straight ball")
		local angled = Vector3.new(-100, -30, 40)
		local va = TouchMath.blockVelocity(angled, wrong, 1)
		local flat = Vector3.new(va.X, 0, va.Z).Unit
		expect.vecNear(flat, Vector3.new(100, 0, 40).Unit, 1e-4, "horizontal = mirrored (vx -> -vx, vz kept)")
		expect.near(TouchMath.pitchDegrees(va), -30, 1e-3, "still DownAngle down")
		expect.near(va.Magnitude, angled.Magnitude * 0.6, 1e-3, "speed")
		-- Facing the net at an angle: the facing is used as is.
		local diag = CFrame.lookAt(Vector3.new(-1, 5, 0), Vector3.new(0, 5, 1))
		local vd = TouchMath.blockVelocity(V_IN, diag, 1)
		expect.vecNear(Vector3.new(vd.X, 0, vd.Z).Unit, Vector3.new(1, 0, 1).Unit, 1e-4, "diagonal facing")
	end)

	test("side B blocker facing -X sends the ball back to side A", function()
		local rootB = CFrame.lookAt(Vector3.new(1.5, 5, 0), Vector3.new(0, 5, 0))
		local v = TouchMath.blockVelocity(Vector3.new(100, -30, 0), rootB, 1)
		expect.vecNear(v, Vector3.new(-54.25, -31.32, 0), 0.05, "mirror of side A")
		expect.equal(TouchMath.blockerSide(rootB), 1, "side B")
		expect.equal(TouchMath.blockerSide(ROOT_A), -1, "side A")
	end)

	test("block box: inactive beyond 4 studs from the net, airborne + held required", function()
		expect.truthy(TouchMath.blockActive(true, true, Vector3.new(-4, 5, 0)), "exactly 4 studs")
		expect.truthy(TouchMath.blockActive(true, true, Vector3.new(3.9, 5, 3)), "side B, 3.9 studs")
		expect.equal(TouchMath.blockActive(true, true, Vector3.new(-4.01, 5, 0)), false, "beyond 4 (A)")
		expect.equal(TouchMath.blockActive(true, true, Vector3.new(6, 5, 0)), false, "beyond 4 (B)")
		expect.equal(TouchMath.blockActive(true, false, Vector3.new(-1, 3, 0)), false, "grounded")
		expect.equal(TouchMath.blockActive(false, true, Vector3.new(-1, 5, 0)), false, "RMB not held")
	end)

	test("block box geometry: above the head, yaw only, Zone multiplier", function()
		local box, size = TouchMath.blockBox(ROOT_A, 1)
		local b = Config.Block
		expect.vecNear(box.Position, Vector3.new(-1 + b.BoxForward, 5 + b.BoxUp, 0), 1e-5, "centre")
		expect.vecNear(size, Vector3.new(b.Width, b.Height, b.Depth), 1e-6, "size")
		expect.vecNear(box.LookVector, Vector3.xAxis, 1e-5, "looks along the facing")
		local tilted = ROOT_A * CFrame.Angles(math.rad(40), 0, 0)
		local box2 = TouchMath.blockBox(tilted, 1)
		expect.vecNear(box2.LookVector, Vector3.xAxis, 1e-5, "pitch of the root ignored")
		local _, zoned = TouchMath.blockBox(ROOT_A, 1.15)
		expect.vecNear(zoned, size * 1.15, 1e-5, "Zone")
		expect.near(TouchMath.blockTopY(ROOT_A, 1), 5 + b.BoxUp + b.Height / 2, 1e-5, "top y")
	end)

	test(
		"block sweep: a spike through the hands hits (with ball radius), one passing above misses",
		function()
			-- T-127: y 9 -> 7 stays under the top (+ radius) where it reaches the front face (x 0.95: y 8.32).
			expect.truthy(
				BOX_TOP_Y + BallSim.radius() > 8.4,
				"the through path's height is still inside the box"
			)
			local through =
				TouchMath.blockSweepFraction(Vector3.new(3, 9, 0), Vector3.new(-3, 7, 0), ROOT_A, 1, 0)
			expect.truthy(through ~= nil, "through the box")
			local frac = through :: number
			-- Box front face (toward the net) at x = -0.4 + 0.6 = 0.2 (depth 1.2), + ball radius 0.9375 (T-141; was 0.75)
			-- -> enters at x 1.1375.
			expect.near(
				3 + -6 * frac,
				0.2 + BallSim.radius(),
				1e-4,
				"enters one radius before the front face"
			)
			expect.near(BallSim.radius(), 0.9375, 1e-12, "the T-141 radius")
			-- Above: from top + 1.8 down to top + 0.8 over x 3 -> -3. Over the inflated box (x -1.9375 .. 1.1375) it stays
			-- above top + 0.977 > top + 0.9375 (miss); with tolerance 1 (x -2.9375 .. 2.1375) it dips to top + 0.81 < top + 1.9375.
			local aboveFrom, aboveTo = Vector3.new(3, BOX_TOP_Y + 1.8, 0), Vector3.new(-3, BOX_TOP_Y + 0.8, 0)
			local above = TouchMath.blockSweepFraction(aboveFrom, aboveTo, ROOT_A, 1, 0)
			expect.equal(above, nil, "above the hands")
			expect.truthy(
				TouchMath.blockSweepHit(aboveFrom, aboveTo, ROOT_A, 1, 1.0),
				`server tolerance 1 reaches it (top {BOX_TOP_Y} + radius + 1)`
			)
		end
	)

	test("blockIncoming: only balls moving into the blocker's court", function()
		expect.truthy(TouchMath.blockIncoming(V_IN, ROOT_A), "B -> A at a side A blocker")
		expect.equal(
			TouchMath.blockIncoming(Vector3.new(54, -31, 0), ROOT_A),
			false,
			"already blocked, leaving"
		)
		expect.equal(TouchMath.blockIncoming(Vector3.new(0, -10, 5), ROOT_A), false, "no X motion")
	end)

	test("feint clears an active blocker's hands by BlockerClearance", function()
		local netClear = Court.netTopY() + Config.Feint.NetClearance
		expect.near(TouchMath.feintClearY(nil), netClear, 1e-9, "no blockers")
		expect.near(TouchMath.feintClearY({ 7 }), netClear, 1e-9, "low blocker: net clearance wins")
		-- T-060: blocker tops above net top + 3 - 1.5 (the net is 10.4)
		expect.near(TouchMath.feintClearY({ 12.6, 14 }), 14 + Config.Feint.BlockerClearance, 1e-9, "highest")

		local contact = Vector3.new(-2, 12, 0)
		local old = Trajectory.new(contact, Vector3.new(0, 0, 0), T0, nil, 80, 0)
		-- A side B blocker whose hands top out 0.8 above netClear - BlockerClearance (so its clearance beats the net's);
		-- the root height is derived from the box (T-127: top 12.7 -> root y 9.1).
		local wantTop = netClear - Config.Feint.BlockerClearance + 0.8
		local rootY = wantTop - Config.Block.BoxUp - Config.Block.Height / 2
		local top = TouchMath.blockTopY(CFrame.lookAt(Vector3.new(1, rootY, 0), Vector3.new(0, rootY, 0)), 1)
		expect.near(top, wantTop, 1e-4, "blocker top")
		local traj = TouchMath.buildFeint(old, T0, Vector3.xAxis, Vector3.xAxis, { top })
		local tc = Trajectory.planeCrossTime(traj, "X", 0) :: number
		expect.truthy(
			Trajectory.positionAt(traj, tc).Y >= top + Config.Feint.BlockerClearance - 1e-3,
			`clears blocker top {top} + 1.5`
		)
		local _, landPos = Trajectory.landing(traj, BallSim.floorContactY())
		expect.near(landPos.X, Config.Feint.MaxLandingDistanceFromNet, 1e-3, "still lands 6 past the net")
		local plain = TouchMath.buildFeint(old, T0, Vector3.xAxis, Vector3.xAxis)
		local tcPlain = Trajectory.planeCrossTime(plain, "X", 0) :: number
		expect.truthy(
			Trajectory.positionAt(plain, tcPlain).Y < top + Config.Feint.BlockerClearance,
			"without the blocker it would have been lower (the test means something)"
		)
	end)
end
