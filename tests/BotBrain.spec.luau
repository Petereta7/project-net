--!strict
-- T-082: BotBrain (src/shared) jump timing tables against JumpMath (the launch players use). The attack-plan /
-- spike-hand table lives in MatchSim.spec.

local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local JumpMath = require("../src/shared/JumpMath")
local expect = require("./expect")

local G, W, CUT = BotBrain.G, BotBrain.W, BotBrain.CUT

return function(test)
	test("launch speed grows with charge and running, from JumpMath.chargedLaunchHeight", function()
		for _, running in { false, true } do
			local prev = -1
			for _, charge in { 0, 0.25, 0.5, 0.75, 1 } do
				local vy = BotBrain.launchVy(charge, running)
				local h = JumpMath.chargedLaunchHeight(charge, running, Config.Jump :: any, G, W, CUT)
				expect.near(vy, math.sqrt(2 * G * h), 1e-9, "launchVy = sqrt(2 g h)")
				expect.truthy(vy >= prev, `charge {charge} running {running} monotonic`)
				prev = vy
			end
		end
	end)

	test("apexTime is the top of JumpMath.riseAfter, and airTime matches JumpMath.timeToLand", function()
		for _, running in { false, true } do
			for _, charge in { 0, 0.5, 1 } do
				local vy = BotBrain.launchVy(charge, running)
				local ta = BotBrain.apexTime(vy)
				local top = JumpMath.riseAfter(vy, ta, G, W, CUT)
				expect.near(BotBrain.rise(vy, ta), top, 1e-9)
				for _, d in { 0.01, 0.03, 0.08 } do
					expect.truthy(JumpMath.riseAfter(vy, ta - d, G, W, CUT) < top + 1e-9, `before apex {d}`)
					expect.truthy(JumpMath.riseAfter(vy, ta + d, G, W, CUT) < top + 1e-9, `after apex {d}`)
				end
				local air = BotBrain.airTime(vy)
				expect.near(air, JumpMath.timeToLand(0, vy, G, W, CUT), 1e-9)
				expect.truthy(air > ta, "lands after the apex")
				expect.near(JumpMath.riseAfter(vy, air, G, W, CUT), 0, 0.05, "back on the floor at airTime")
			end
		end
	end)

	test("frame noise stays within -3..+3 whole frames and the RNG is reproducible", function()
		local a, b = BotBrain.rng(82), BotBrain.rng(82)
		for _ = 1, 500 do
			local n = BotBrain.frameNoise(a)
			expect.truthy(n >= -3 and n <= 3 and n == math.floor(n), `noise {n}`)
			expect.equal(BotBrain.frameNoise(b), n)
		end
	end)
end
