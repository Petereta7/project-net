--!strict
-- JumpMath (T-036): jump float — launch height keeps the apex, air time grows. Numbers from the T-036 table.

local JumpMath = require("../src/shared/JumpMath")
local Config = require("../src/shared/Config")
local expect = require("./expect")

local G = 196.2
local W = 12
local C = 0.5

return function(test)
	test("floatExtraHeight = w²/(2g) · c/(1−c)", function()
		expect.near(JumpMath.floatExtraHeight(G, W, C), 0.36697, 1e-4)
		expect.equal(JumpMath.floatExtraHeight(G, W, 0), 0)
		expect.equal(JumpMath.floatExtraHeight(G, 0, C), 0)
	end)

	test("launchHeight lowers full and tap jumps by the extra rise", function()
		expect.near(JumpMath.launchHeight(7, G, W, C), 6.6330, 1e-4)
		expect.near(JumpMath.launchHeight(3, G, W, C), 2.6330, 1e-4)
	end)

	test("airTime: 0.642 s full, 0.450 s tap", function()
		expect.near(JumpMath.airTime(7, G, W, C), 0.6424, 1e-3)
		expect.near(JumpMath.airTime(3, G, W, C), 0.4500, 1e-3)
	end)

	test("no float (c = 0 or w = 0) leaves the jump unchanged", function()
		expect.equal(JumpMath.launchHeight(7, G, W, 0), 7)
		expect.equal(JumpMath.launchHeight(7, G, 0, C), 7)
		expect.near(JumpMath.airTime(7, G, W, 0), 0.5342, 1e-3)
	end)

	test("whole jump inside the window: launch = target · (1 − c)", function()
		expect.near(JumpMath.launchHeight(0.2, G, W, C), 0.1, 1e-9)
	end)

	test("launchHeight is continuous at the window boundary", function()
		local hw = W * W / (2 * G)
		local edge = hw / (1 - C)
		expect.near(JumpMath.launchHeight(edge + 1e-9, G, W, C), JumpMath.launchHeight(edge, G, W, C), 1e-6)
	end)

	test("numerical: integrating the floated jump from the launch speed reaches the target apex", function()
		for _, target in { 7, 3, 0.2 } do
			local v = math.sqrt(2 * G * JumpMath.launchHeight(target, G, W, C))
			local y = 0
			local dt = 1e-4
			local t = 0
			while v > 0 do
				local g = if math.abs(v) < W then G * (1 - C) else G
				y += v * dt - 0.5 * g * dt * dt
				v -= g * dt
				t += dt
			end
			expect.near(y, target, 0.01, `apex for target {target}`)
			expect.near(2 * t, JumpMath.airTime(target, G, W, C), 0.002, `air time for target {target}`)
		end
	end)

	test("T-038 windowFromTime(0.245, 196.2, 0.5) = 12.01725; time path keeps apex and air times", function()
		local w = JumpMath.windowFromTime(0.245, G, C)
		expect.near(w, 12.01725, 1e-5)
		expect.near(JumpMath.airTime(7, G, w, C), 0.6425, 1e-3, "full")
		expect.near(JumpMath.airTime(3, G, w, C), 0.4501, 1e-3, "tap")
		expect.near(
			JumpMath.launchHeight(7, G, w, C) + JumpMath.floatExtraHeight(G, w, C),
			7,
			1e-9,
			"apex full"
		)
		expect.near(
			JumpMath.launchHeight(3, G, w, C) + JumpMath.floatExtraHeight(G, w, C),
			3,
			1e-9,
			"apex tap"
		)
		expect.equal(JumpMath.windowFromTime(0, G, C), 0)
		expect.equal(JumpMath.windowFromTime(0.245, G, 0), 0.245 * G / 2)
	end)

	test("T-038 the window really floats for FloatTime (up and down through the apex)", function()
		local w = JumpMath.windowFromTime(0.4, G, C)
		expect.near(2 * w / (G * (1 - C)), 0.4, 1e-12)
	end)

	test(
		"T-047 Config default FloatTime 0.49: window 24.0345, extra 1.4721, full / tap launch, v0 and air",
		function()
			expect.equal(Config.Jump.FloatTime, 0.49)
			local c = Config.Jump.FloatGravityCut
			expect.equal(c, C)
			local w = JumpMath.windowFromTime(Config.Jump.FloatTime, G, c)
			expect.near(w, 24.0345, 1e-3, "window")
			expect.near(JumpMath.floatExtraHeight(G, w, c), 1.4721, 1e-3, "extra rise")
			local full = JumpMath.launchHeight(Config.Jump.MaxHeight, G, w, c)
			expect.near(full, 5.5279, 1e-3, "full launch")
			expect.near(math.sqrt(2 * G * full), 46.574, 1e-3, "full v0")
			expect.near(JumpMath.airTime(Config.Jump.MaxHeight, G, w, c), 0.7198, 1e-3, "full air")
			local tap = JumpMath.launchHeight(Config.Jump.MinHeight, G, w, c)
			expect.near(tap, 1.5279, 1e-3, "tap launch")
			expect.near(math.sqrt(2 * G * tap), 24.486, 1e-3, "tap v0")
			expect.near(JumpMath.airTime(Config.Jump.MinHeight, G, w, c), 0.4946, 1e-3, "tap air")
			-- tap is just above the whole-jump-inside-window threshold hw / (1 - c) = 2.944
			expect.near(w * w / (2 * G) / (1 - c), 2.944, 1e-3, "threshold")
			local edge = w * w / (2 * G) / (1 - c)
			expect.near(
				JumpMath.launchHeight(edge + 1e-9, G, w, c),
				JumpMath.launchHeight(edge, G, w, c),
				1e-6,
				"continuous"
			)
			-- numerical integration still reaches the apex
			for _, target in { Config.Jump.MaxHeight, Config.Jump.MinHeight } do
				local v = math.sqrt(2 * G * JumpMath.launchHeight(target, G, w, c))
				local y = 0
				local dt = 1e-4
				while v > 0 do
					local g = if math.abs(v) < w then G * (1 - c) else G
					y += v * dt - 0.5 * g * dt * dt
					v -= g * dt
				end
				expect.near(y, target, 0.01, `apex for target {target}`)
			end
		end
	)

	test("R-012 floatOn: off until launched, then |vy| < window", function()
		expect.equal(JumpMath.floatOn(false, 0, 12), false)
		expect.equal(JumpMath.floatOn(true, 50, 12), false)
		expect.equal(JumpMath.floatOn(true, 5, 12), true)
		expect.equal(JumpMath.floatOn(true, -11.9, 12), true)
		expect.equal(JumpMath.floatOn(true, -12, 12), false)
	end)
end
