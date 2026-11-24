--!strict
-- Stamina (T-008): required cases from the task, real Config values.

local Config = require("../src/shared/Config")
local Stamina = require("../src/shared/Stamina")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

return function(test)
	test("spend 10 at t=0, no regen before the delay, regen after it (capped)", function()
		local s = Stamina.new(0)
		expect.equal(s.value, Config.Stamina.Max, "starts full")
		expect.truthy(Stamina.spend(s, 10, 0), "spend ok")
		expect.near(s.value, 90, 1e-9, "after spend")
		Stamina.tick(s, 0.5, 0.5, false)
		expect.near(s.value, 90, 1e-9, "inside regen delay")
		Stamina.tick(s, 1.5, 2.0, false)
		expect.near(s.value, 100, 1e-9, "90 + 10 x (2.0 - 1.0), capped at Max")
	end)

	test("regen counts only the part of dt after the delay", function()
		local s = Stamina.new(0)
		Stamina.spend(s, 50, 0)
		Stamina.tick(s, 1.5, 1.5, false) -- 0.5 s past the delay
		expect.near(s.value, 55, 1e-9)
	end)

	test("recharging from 50 for 1 s -> 80, ignoring the delay", function()
		local s = Stamina.new(0)
		Stamina.spend(s, 50, 0)
		Stamina.tick(s, 1, 1, true)
		expect.near(s.value, 80, 1e-9)
	end)

	test("spend 20 with 15 left fails and changes nothing", function()
		local s = Stamina.new(0)
		Stamina.spend(s, 85, 0)
		expect.equal(Stamina.spend(s, 20, 3), false, "refused")
		expect.near(s.value, 15, 1e-9, "unchanged")
		expect.equal(s.lastSpendTime, 0, "lastSpendTime unchanged")
	end)

	test("drain 12/s for 10 s from 100 -> 0, never negative", function()
		local s = Stamina.new(0)
		local dt = 1 / 60
		local t = 0
		for _ = 1, 600 do
			t += dt
			Stamina.drain(s, 12, dt, t)
			expect.truthy(s.value >= 0, "non-negative")
		end
		expect.near(s.value, 0, 1e-9)
		expect.near(s.lastSpendTime, 10, 1e-9, "drain resets the regen delay")
	end)

	test("jumpCost(0) = 8, jumpCost(1) = 12, clamped", function()
		expect.equal(Stamina.jumpCost(0), 8)
		expect.equal(Stamina.jumpCost(1), 12)
		expect.equal(Stamina.jumpCost(0.5), 10)
		expect.equal(Stamina.jumpCost(5), 12, "clamped above")
		expect.equal(Stamina.jumpCost(-1), 8, "clamped below")
	end)

	test("powerMultiplier: exhausted only at 0", function()
		local s = Stamina.new(0)
		expect.equal(Stamina.powerMultiplier(s), 1)
		Stamina.spend(s, 100, 0)
		expect.equal(Stamina.powerMultiplier(s), Config.Stamina.ExhaustedPowerMultiplier)
	end)

	test("injected config is used", function()
		local cfg = table.clone(Config.Stamina) :: any
		cfg.Max = 50
		cfg.RegenPerSecond = 1
		local s = Stamina.new(0, cfg)
		expect.equal(s.value, 50)
		Stamina.spend(s, 10, 0)
		Stamina.tick(s, 3, 3, false)
		expect.near(s.value, 42, 1e-9)
	end)
	test(
		"spendForTouch(10): full pay -> 1, short pay -> exhausted multiplier, never refused (T-012)",
		function()
			local s = Stamina.new(0)
			expect.equal(Stamina.spendForTouch(s, 10, 1), 1, "100 pays in full")
			expect.near(s.value, 90, 1e-9)
			s.value = 5
			expect.equal(Stamina.spendForTouch(s, 10, 2), 0.7, "5 pays short")
			expect.equal(s.value, 0)
			expect.equal(s.lastSpendTime, 2, "resets the regen delay")
			expect.equal(Stamina.spendForTouch(s, 10, 3), 0.7, "0 pays nothing")
			expect.equal(s.value, 0)
			expect.equal(s.lastSpendTime, 3)
		end
	)

	test("affordableJumpCharge: 10 -> 0.5, 6 -> 0, 12+ -> 1 (T-012)", function()
		expect.near(Stamina.affordableJumpCharge(10), 0.5, 1e-9, "8 + 4 x 0.5 = 10")
		expect.equal(Stamina.affordableJumpCharge(6), 0, "base not affordable")
		expect.equal(Stamina.affordableJumpCharge(12), 1)
		expect.equal(Stamina.affordableJumpCharge(100), 1)
	end)

	test(
		"spendForJump: charge reduced to affordable; unaffordable base -> charge 0, stamina 0 (T-012)",
		function()
			local s = Stamina.new(0)
			s.value = 10
			expect.near(Stamina.spendForJump(s, 1, 1), 0.5, 1e-9, "full charge requested, 0.5 affordable")
			expect.near(s.value, 0, 1e-9)
			s.value = 6
			expect.equal(Stamina.spendForJump(s, 1, 2), 0, "charge 0")
			expect.equal(s.value, 0, "stamina goes to 0")
			expect.equal(s.lastSpendTime, 2)
			s.value = 0
			expect.equal(Stamina.spendForJump(s, 0.3, 3), 0, "jump still happens at 0")
			expect.equal(s.value, 0)
			s.value = 100
			expect.near(Stamina.spendForJump(s, 0.5, 4), 0.5, 1e-9, "affordable charge unchanged")
			expect.near(s.value, 90, 1e-9)
		end
	)

	test("spendForJump with a cost multiplier (Zone 0.7): 7 stamina affords charge 0.5", function()
		local s = Stamina.new(0)
		s.value = 7 -- 7 / 0.7 = 10 base budget
		expect.near(Stamina.spendForJump(s, 1, 1, 0.7), 0.5, 1e-9)
		expect.near(s.value, 0, 1e-9)
	end)

	test(
		"T-038 tunedConfig: RegenDelay overridden to 2 -> no regen 1.5 s after a spend, regen at 2.5 s",
		function()
			Tune.resetAll()
			Tune.set("Stamina.RegenDelay", 2)
			local s = Stamina.new(0, Stamina.tunedConfig())
			expect.equal(s.config.RegenDelay, 2)
			Stamina.spend(s, 30, 0)
			Stamina.tick(s, 1.5, 1.5, false)
			expect.near(s.value, Config.Stamina.Max - 30, 1e-9, "no regen at 1.5 s")
			Stamina.tick(s, 1, 2.5, false)
			expect.near(
				s.value,
				Config.Stamina.Max - 30 + Config.Stamina.RegenPerSecond * 0.5,
				1e-9,
				"regen from 2 s"
			)
			Tune.resetAll()
			expect.equal(Stamina.tunedConfig().RegenDelay, Config.Stamina.RegenDelay)
			expect.equal(Stamina.tunedConfig().Max, Config.Stamina.Max)
		end
	)
end
