--!strict
-- JumpMath (T-036): jump float — launch height keeps the apex, air time grows. Numbers from the T-036 table.

local JumpMath = require("../src/shared/JumpMath")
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
end
