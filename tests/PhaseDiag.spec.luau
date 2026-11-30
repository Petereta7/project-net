--!strict
-- R-066 step 1: PhaseDiag pairs each Spike with its hitter's last attack plan, and each dive with its planned diveAt.

local BotBrain = require("../src/shared/BotBrain")
local BotLimits = require("../src/shared/BotLimits")
local PhaseDiag = require("./PhaseDiag")
local expect = require("./expect")

local STEP = BotBrain.ATTACK_STEP
local LEAD = BotLimits.reaction() + 0.2

local function attackPlan(bot: number, t: number, k: number, phase: number, charge: number): any
	return {
		ev = "decision",
		bot = bot,
		action = "attack",
		t = t,
		params = {
			contactAt = t + LEAD + phase + k * STEP,
			jumpAt = t + LEAD + phase + k * STEP - 0.4,
			jumpCharge = charge,
		},
	}
end

local function touch(who: number, kind: string, t: number, power: number): any
	return { ev = "touch", who = who, kind = kind, t = t, power = power, accepted = true }
end

return function(test)
	test("R-066: a spike's grid index, charge, set -> contact and execution errors", function()
		local phase = 1 / 60
		local plan = attackPlan(3, 10, 4, phase, 0.5)
		local tc = plan.params.contactAt
		local d = PhaseDiag.new()
		PhaseDiag.add(d, {
			{ ev = "header", gridPhase = phase },
			{ ev = "rally" },
			touch(2, "Set", 10 - 0.05, 30),
			plan,
			{ ev = "decision", bot = 3, action = "jump", t = plan.params.jumpAt + 0.004, params = {} },
			touch(3, "Spike", tc + 0.009, 140),
		})
		expect.equal(d.spikes, 1)
		expect.equal(d.unmatched, 0)
		expect.equal(d.gridK[4], 1)
		expect.equal(d.charge["0.5"], 1)
		expect.near(d.jumpErr[1], 0.004, 1e-9)
		expect.near(d.contactErr[1], 0.009, 1e-9)
		expect.near(d.setToContact[1], tc + 0.009 - 9.95, 1e-9)
		expect.equal(d.power[1], 140)
	end)

	test(
		"A-088 item 2: a plan's own gridOffset beats the header phase; aim err = landing vs committed cell",
		function()
			local off = 0.021
			local plan = attackPlan(3, 10, 2, off, 1)
			plan.params.gridOffset = off
			local tc = plan.params.contactAt
			local d = PhaseDiag.new()
			PhaseDiag.add(d, {
				{ ev = "header", gridPhase = 1 / 120 },
				{ ev = "rally" },
				plan,
				touch(3, "Spike", tc, 140),
				{ ev = "attack", hitter = 3, cell = Vector3.new(30, 0, 5), landing = Vector3.new(33, 1, 9) },
				{ ev = "attack", hitter = 3, cell = { 30, 0, 5 }, landing = { 30, 0.75, 7 } }, -- decoded log arrays
				{ ev = "attack", hitter = 3 }, -- no committed cell: not counted
			})
			expect.equal(d.gridK[2], 1, "k from the plan's own offset")
			expect.near(d.offsets[1], off, 1e-12)
			expect.equal(#d.aimErr, 2)
			expect.near(d.aimErr[1], 5, 1e-9, "flat 3-4-5")
			expect.near(d.aimErr[2], 2, 1e-9, "decoded arrays, height ignored")
		end
	)

	test(
		"R-066: the last plan before the touch counts; a new rally clears plans; a serve spike is skipped",
		function()
			local d = PhaseDiag.new()
			local late = attackPlan(3, 10.2, 1, 0, 1)
			PhaseDiag.add(d, {
				{ ev = "header" },
				{ ev = "rally" },
				attackPlan(3, 10, 6, 0, 0),
				late,
				touch(3, "Spike", late.params.contactAt, 130),
				{ ev = "rally" },
				attackPlan(5, 20, 2, 0, 0),
				{ ev = "rally" },
				touch(5, "Spike", 21, 120), -- the plan was in the previous rally
				{ ev = "touch", who = 7, kind = "Spike", serve = true, t = 30, power = 90, accepted = true },
			})
			expect.equal(d.spikes, 2)
			expect.equal(d.unmatched, 1)
			expect.equal(d.gridK[1], 1)
			expect.equal(d.gridK[6], nil)
			expect.equal(d.charge["1"], 1)
			expect.equal(#d.setToContact, 0) -- neither spike had a touch before it in its rally
		end
	)

	test("R-066: dive and pre-dive start errors against the planned diveAt", function()
		local d = PhaseDiag.new()
		PhaseDiag.add(d, {
			{ ev = "header" },
			{ ev = "rally" },
			{ ev = "decision", bot = 1, action = "predive", t = 5, params = { diveAt = 5.5 } },
			{ ev = "decision", bot = 1, action = "dive", t = 5.51, params = { predive = true } },
			{ ev = "decision", bot = 2, action = "dive", t = 5.6, params = { diveAt = 5.58 } },
			{ ev = "decision", bot = 2, action = "dive", t = 5.6, params = {} }, -- no plan: skipped
			{ ev = "decision", bot = 4, action = "receive", t = 6, params = { diveAt = 6.3 } },
			{ ev = "decision", bot = 4, action = "dive", t = 6.3125, params = { predive = false } },
		})
		expect.equal(#d.preDiveErr, 1)
		expect.near(d.preDiveErr[1], 0.01, 1e-9)
		expect.equal(#d.diveErr, 1)
		expect.near(d.diveErr[1], 0.0125, 1e-9)
	end)

	test("R-066: bins and stats", function()
		local m, lo, hi = PhaseDiag.stats({ 1, 2, 6 })
		expect.equal(m, 3)
		expect.equal(lo, 1)
		expect.equal(hi, 6)
		expect.equal(PhaseDiag.stats({}), nil)
		local b = PhaseDiag.bins({ 0.95, 1.0, 1.04, 1.1 }, 0.1)
		expect.equal(b[0.9], 1)
		expect.equal(b[1], 2)
		expect.equal(b[1.1], 1)
		expect.equal(PhaseDiag.histLine({ [2] = 1, [10] = 3 }, 4), "2:25% 10:75%")
	end)
end
