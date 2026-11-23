--!strict
-- HUDMath (T-025): required cases from the task, real Config values.

local Config = require("../src/shared/Config")
local HUDMath = require("../src/shared/HUDMath")
local expect = require("./expect")

return function(test)
	test("fill clamps and guards max <= 0", function()
		expect.near(HUDMath.fill(73, 100), 0.73, 1e-12)
		expect.equal(HUDMath.fill(150, 100), 1)
		expect.equal(HUDMath.fill(5, 0), 0)
		expect.equal(HUDMath.fill(-5, 100), 0)
	end)

	test("ease is exponential", function()
		expect.near(HUDMath.ease(0, 1, 1 / 60, 12), 1 - math.exp(-0.2), 1e-12)
		expect.near(HUDMath.ease(0, 1, 1 / 60, 12), 0.18127, 1e-5)
		expect.equal(HUDMath.ease(0.4, 0.4, 0.1, 12), 0.4)
	end)

	test("pickCharge priority Spike/Feint > Receive > Jump", function()
		local label, f = HUDMath.pickCharge(0.5, "Spike", 0.25)
		expect.equal(label, "Spike")
		expect.equal(f, 0.25)
		label, f = HUDMath.pickCharge(0.5, nil, 0)
		expect.equal(label, "Jump")
		expect.equal(f, 0.5)
		label, f = HUDMath.pickCharge(nil, "Feint", 0.8)
		expect.equal(label, "Feint")
		expect.equal(f, 0.8)
		label, f = HUDMath.pickCharge(nil, nil, 0)
		expect.equal(label, nil)
		expect.equal(f, 0)
		label, f = HUDMath.pickCharge(0.9, "Receive", 0.3)
		expect.equal(label, "Receive")
		expect.equal(f, 0.3)
	end)

	test("stamina turns low below SpikeCost", function()
		expect.equal(Config.Stamina.SpikeCost, 10)
		expect.equal(HUDMath.staminaColourState(9.9), "low")
		expect.equal(HUDMath.staminaColourState(10), "normal")
	end)

	test("ghostTop covers only drops within GhostTime", function()
		local drops: { HUDMath.Drop } =
			{ { at = 0, from = 1 }, { at = 0.1, from = 0.98 }, { at = 0.3, from = 0.95 } }
		expect.equal(HUDMath.ghostTop(drops, 0.35, 0.4), 1)
		expect.equal(HUDMath.ghostTop(drops, 0.45, 0.4), 0.98)
		expect.equal(#drops, 2)
		expect.equal(HUDMath.ghostTop(drops, 0.65, 0.4), 0.95)
		expect.equal(HUDMath.ghostTop(drops, 0.75, 0.4), nil)
		expect.equal(#drops, 0)
	end)

	test("zoneFill: points, then time left while active", function()
		expect.equal(Config.Zone.Duration, 20)
		expect.near(HUDMath.zoneFill(40, false, 0), 0.4, 1e-12)
		expect.near(HUDMath.zoneFill(100, true, 5), 0.75, 1e-12)
		expect.equal(HUDMath.zoneFill(100, true, 25), 0)
	end)
end
