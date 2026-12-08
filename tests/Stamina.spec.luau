--!strict
-- Stamina (T-008): required cases from the task, real Config values.

local Config = require("../src/shared/Config")
local Stamina = require("../src/shared/Stamina")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

return function(test)
	test("spend 10 at t=0, no regen before the delay, regen after it (capped)", function()
		local c = Config.Stamina
		local s = Stamina.new(0)
		expect.equal(s.value, c.Max, "starts full")
		expect.truthy(Stamina.spend(s, 10, 0), "spend ok")
		expect.near(s.value, c.Max - 10, 1e-9, "after spend")
		local inside = c.RegenDelay * 0.5
		Stamina.tick(s, inside, inside, false)
		expect.near(s.value, c.Max - 10, 1e-9, "inside regen delay")
		local late = c.RegenDelay + 10 / c.RegenPerSecond + 1
		Stamina.tick(s, late - inside, late, false)
		expect.near(s.value, c.Max, 1e-9, "regen past the delay, capped at Max")
	end)

	test("regen counts only the part of dt after the delay", function()
		local c = Config.Stamina
		local s = Stamina.new(0)
		Stamina.spend(s, 50, 0)
		local t = c.RegenDelay + 0.5
		Stamina.tick(s, t, t, false) -- 0.5 s past the delay
		expect.near(s.value, c.Max - 50 + c.RegenPerSecond * 0.5, 1e-9)
	end)

	test(
		"T-069 SPIKED timings: sprint drains 100 in 8.16 s, refills in 16.4 s / 1.15 (T-222) after ~0.3 s",
		function()
			local c = Config.Stamina
			expect.near(c.Max / c.SprintCostPerSecond, 8.16, 0.05, "full -> empty sprinting")
			-- T-222 (human 8:34 AM Dec 6): regen +15 % on T-069's 16.4 s
			expect.near(c.Max / c.RegenPerSecond, 16.4 / 1.15, 0.1, "empty -> full regen")
			expect.near(c.RegenDelay, 0.3, 1e-9, "regen delay")
			-- sim: empty at t = 0, stand still; full at RegenDelay + 16.4 s (dt 1/60)
			local s = Stamina.new(0)
			Stamina.spend(s, c.Max, 0)
			local t, dt = 0, 1 / 60
			while s.value < c.Max and t < 30 do
				t += dt
				Stamina.tick(s, dt, t, false)
			end
			expect.near(t, c.RegenDelay + c.Max / c.RegenPerSecond, 2 * dt, "full again")
		end
	)

	test(
		"recharging from 50 for 0.5 s -> 50 + RechargePerSecond / 2 (80, T-253 part C), ignoring the delay",
		function()
			local s = Stamina.new(0)
			Stamina.spend(s, 50, 0)
			Stamina.tick(s, 0.5, 0.5, true)
			expect.near(s.value, 50 + Config.Stamina.RechargePerSecond * 0.5, 1e-9)
			expect.near(s.value, 80, 1e-9, "T-253 part C: 60 /s (was 34.5, T-222)")
		end
	)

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
		cfg.RegenDelay = 1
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
		"T-038 tunedConfig: RegenDelay overridden to 0.8 -> no regen 0.6 s after a spend, regen at 1.3 s",
		function()
			Tune.resetAll()
			Tune.set("Stamina.RegenDelay", 0.8) -- inside the TuneList range (max = default x 3)
			local s = Stamina.new(0, Stamina.tunedConfig())
			expect.equal(s.config.RegenDelay, 0.8)
			Stamina.spend(s, 30, 0)
			Stamina.tick(s, 0.6, 0.6, false)
			expect.near(s.value, Config.Stamina.Max - 30, 1e-9, "no regen at 0.6 s")
			Stamina.tick(s, 0.7, 1.3, false)
			expect.near(
				s.value,
				Config.Stamina.Max - 30 + Config.Stamina.RegenPerSecond * 0.5,
				1e-9,
				"regen from 0.8 s"
			)
			Tune.resetAll()
			expect.equal(Stamina.tunedConfig().RegenDelay, Config.Stamina.RegenDelay)
			expect.equal(Stamina.tunedConfig().Max, Config.Stamina.Max)
		end
	)

	-- Mutation rows (STANDBY, Coder C, Dec 4): a 61-mutant sweep over src/shared/Stamina.luau, run against Stamina.spec,
	-- DiveStamina.spec, SprintLock.spec, JumpForcedRelease.spec and BlockResolve.spec (every spec that requires Stamina;
	-- all fast), left 16 survivors. Most hid behind the real Config (Tune's RechargePerSecond default == Config's 30;
	-- jumpCost(0.5) and affordableJumpCharge(10) give the same answer under Config and the tests' configs) or behind
	-- spends at the time the state was made. The 5 rows below kill 15 (each mutant survived before the rows and fails
	-- them now). The 16th is equivalent: rebaseLastSpend without its NaN check returns math.max(localAt, NaN), and
	-- Luau's math.max(x, NaN) is x, the same localAt the check returns.
	test("mutation: an injected config reaches jumpCost / affordableJumpCharge / spendForJump", function()
		-- kills: jumpCost / affordableJumpCharge ignore cfg; spendForJump's affordable charge or its cost use Config
		local cfg = table.clone(Config.Stamina) :: any
		cfg.Max = 200
		cfg.JumpCost = 5
		cfg.JumpChargeCost = 10
		expect.equal(Stamina.jumpCost(1, cfg), 15, "5 + 10 (Config: 12)")
		expect.near(Stamina.affordableJumpCharge(7, cfg), 0.2, 1e-9, "(7 - 5) / 10 (Config: 0)")
		local s = Stamina.new(0, cfg)
		s.value = 7
		expect.near(Stamina.spendForJump(s, 1, 1), 0.2, 1e-9, "the state's config picks the charge")
		expect.near(s.value, 0, 1e-9)
		s.value = 50
		expect.equal(Stamina.spendForJump(s, 1, 2), 1)
		expect.near(s.value, 35, 1e-9, "the state's config prices it: 50 - 15 (Config: 38)")
	end)

	test("mutation: a jump with no charge surcharge is all or nothing at exactly the base cost", function()
		-- kills: the JumpChargeCost <= 0 branch removed (0 / 0) or narrowed to < 0; its budget >= base -> >
		local cfg = table.clone(Config.Stamina) :: any
		cfg.JumpChargeCost = 0
		expect.equal(Stamina.affordableJumpCharge(cfg.JumpCost, cfg), 1, "exactly the base cost")
		expect.equal(Stamina.affordableJumpCharge(cfg.JumpCost - 0.1, cfg), 0)
		expect.equal(Stamina.affordableJumpCharge(100, cfg), 1)
	end)

	test(
		"mutation: spendForJump scales the cost by the multiplier and clamps a negative charge to 0",
		function()
			-- kills: the cost spent without the multiplier; the requested charge not clamped
			local s = Stamina.new(0)
			expect.equal(Stamina.spendForJump(s, 1, 1, 0.5), 1)
			expect.near(s.value, 100 - 12 * 0.5, 1e-9, "half of 8 + 4")
			expect.equal(Stamina.spendForJump(s, -0.5, 2), 0, "charge clamped to 0")
			expect.near(s.value, 94 - 8, 1e-9)
		end
	)

	test(
		"mutation: spends stamp their own time; exact pays are full; a negative allowance adds nothing",
		function()
			-- kills: new's lastSpendTime = 0; spend / spendWithAllowance not stamping lastSpendTime; spendForTouch's
			-- paid-in-full >= -> >; spendWithAllowance using a negative allowance
			local s = Stamina.new(4)
			expect.equal(s.lastSpendTime, 4, "a new state starts its regen delay at its own time")
			expect.truthy(Stamina.spend(s, 10, 6))
			expect.equal(s.lastSpendTime, 6, "spend stamps")
			s.value = 10
			expect.equal(Stamina.spendForTouch(s, 10, 7), 1, "exactly enough pays in full")
			expect.equal(s.value, 0)
			s.value = 10
			expect.truthy(
				Stamina.spendWithAllowance(s, 8, -5, 9),
				"10 covers 8; the -5 allowance counts as 0"
			)
			expect.near(s.value, 2, 1e-9)
			expect.equal(s.lastSpendTime, 9, "spendWithAllowance stamps")
		end
	)

	test("mutation: tunedConfig reads Stamina.RechargePerSecond through Tune (T-038)", function()
		-- kills: tunedConfig keeping Config's RechargePerSecond (Tune's default equals it)
		local c = Tune.withOverrides({ ["Stamina.RechargePerSecond"] = 45 }, function()
			return Stamina.tunedConfig()
		end)
		expect.equal(c.RechargePerSecond, 45)
		expect.equal(Stamina.tunedConfig().RechargePerSecond, Config.Stamina.RechargePerSecond, "scoped")
	end)
end
