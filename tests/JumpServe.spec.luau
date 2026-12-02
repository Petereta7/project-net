--!strict
-- T-049 jump serve: TouchMath.jumpToss (Toss feel g 80 / k 0, Serve.JumpTossApexY 18, Serve.JumpTossForward 8), the
-- foot fault from the last grounded root X (carryGroundedX + jumpServeFootFault, court 122 x 61 → baseline 61), and
-- who may touch a JumpToss.

local BallSim = require("../src/shared/BallSim")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local T0 = 1000

return function(test: (string, () -> ()) -> ())
	test = require("./BallTime1")(test, {
		"jump toss from (-48, 4.65, 0) facing +X: vy 46.217, apex 18 at 0.5777 s, vh 13.848",
		"jump toss follows the horizontal facing (pitch ignored)",
	})
	test("jump toss from (-48, 4.65, 0) facing +X: vy 46.217, apex 18 at 0.5777 s, vh 13.848", function()
		local p0 = Vector3.new(-48, 4.65, 0)
		local v0 = TouchMath.jumpToss(p0, Vector3.xAxis)
		expect.near(v0.Y, 46.217, 1e-3, "vy")
		expect.near(v0.X, 13.848, 1e-3, "vh")
		expect.near(v0.Z, 0, 1e-12, "no sideways")
		local g, k = BallSim.feelFor("Toss")
		local toss = Trajectory.new(p0, v0, T0, nil, g, k)
		local apexT = Trajectory.apexTime(toss)
		expect.near(apexT - T0, 0.5777, 1e-4, "apex time")
		local apex = Trajectory.positionAt(toss, apexT)
		expect.near(apex.Y, 18, 1e-4, "apex Y")
		expect.near(apex.X - p0.X, 8, 1e-4, "apex 8 ahead")
		local down = Trajectory.timeAtHeight(toss, 13.15) :: number
		expect.near(down - T0, 0.926, 1e-3, "back down through y 13.15")
		local landT, landPos = Trajectory.landing(toss, 0.75)
		expect.near(landT - T0, 1.2344, 1e-4, "lands at")
		expect.near(landPos.X - p0.X, 17.094, 1e-3, "lands ahead")
	end)

	test("jump toss follows the horizontal facing (pitch ignored)", function()
		local p0 = Vector3.new(60, 4.65, 3)
		local v0 = TouchMath.jumpToss(p0, Vector3.new(-1, 0.5, 0))
		expect.near(v0.X, -13.848, 1e-3, "facing -X")
		expect.near(v0.Z, 0, 1e-12, "z")
		expect.near(v0.Y, 46.217, 1e-3, "vy")
	end)

	test("foot fault: the last grounded X decides (baseline 61)", function()
		-- grounded at -61.5, then airborne samples run into the court: legal.
		local x = TouchMath.carryGroundedX(nil, -61.5, false)
		x = TouchMath.carryGroundedX(x, -59, true)
		x = TouchMath.carryGroundedX(x, -55, true)
		expect.equal(x, -61.5, "carried through the jump")
		expect.equal(TouchMath.jumpServeFootFault(x, "A"), nil, "took off behind the baseline")
		-- took off from -60.5: foot fault.
		local y = TouchMath.carryGroundedX(nil, -60.5, false)
		y = TouchMath.carryGroundedX(y, -58, true)
		expect.equal(TouchMath.jumpServeFootFault(y, "A"), "foot_fault", "took off inside")
		expect.equal(TouchMath.jumpServeFootFault(nil, "A"), "foot_fault", "never grounded")
		expect.equal(TouchMath.jumpServeFootFault(61.5, "B"), nil, "side B")
		expect.equal(TouchMath.jumpServeFootFault(-61.5, "B"), "foot_fault", "wrong side")
	end)

	test("a JumpToss is only hittable by its toucher with a Spike / Feint", function()
		expect.equal(TouchMath.tossTouchReason("JumpToss", 7, 7, "Spike"), nil, "own spike")
		expect.equal(TouchMath.tossTouchReason("JumpToss", 7, 7, "Feint"), nil, "own feint")
		expect.equal(TouchMath.tossTouchReason("JumpToss", 7, 7, "Serve"), "toss", "own floater hit")
		expect.equal(TouchMath.tossTouchReason("JumpToss", 7, 7, "Receive"), "toss", "own receive")
		expect.equal(TouchMath.tossTouchReason("JumpToss", 7, 8, "Spike"), "toss", "other player's spike")
		expect.equal(TouchMath.tossTouchReason("JumpToss", 7, 8, "Block"), "toss", "other player's block")
		expect.equal(TouchMath.tossTouchReason("JumpToss", nil, 7, "Spike"), "toss", "nobody's")
		expect.equal(
			TouchMath.tossTouchReason("Toss", 7, 7, "Spike"),
			"toss",
			"floater toss still Serve-only"
		)
	end)
end
