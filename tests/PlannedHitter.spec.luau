--!strict
-- R-192 (Bot.PlannedHitter): the touch-3 plan on our own set gives the attack to the set plan's hitter. Measured: it
-- doesn't pay (side-out -9.9 vs 177f502c), so the flag stays 0 and the earliest contact is the rule (Q-130).
-- At 177f502c the touch-3 plan always took the earliest contact, so an outside running in from the pin met a middle
-- set ~0.03 s before the middle the set was planned (and its blockers charged) for: 78 % of middle sets (T-158 step 1,
-- tools/swap_cause). Now:
--   * BotBrain.pickAttacker: the planned hitter wins whenever it has an attack plan on the set, else the earliest
--     contact (the first of equal ones); no planned hitter = the earliest contact (the old rule);
--   * BotBrain.setForOf: the planned hitter is the setter's set task's `setFor` in w.prev (flag 0 = nil);
--   * in a recorded match (tests/SwapCause) every touch-3 plan whose planned hitter had a plan gives it the attack,
--     and the bot that spikes is the planned hitter on almost every set; at flag 0 the same seed has "later" swaps;
--   * mutation: BotBrain._pickEarliestForTests (the old rule) brings the "later" swaps back at flag 1;
--   * SwapCause's hooks only read: its log is the plain recording's.
local BotBrain = require("../src/shared/BotBrain")
local MatchRecord = require("./MatchRecord")
local SwapCause = require("./SwapCause")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Task = BotBrain.Task

local function view(id: number, role: string): BotBrain.BotView
	return {
		id = id,
		team = "A",
		side = -1,
		pos = Vector3.new(-5, 3, 0),
		facing = Vector3.new(1, 0, 0),
		airborne = false,
		busy = false,
		stamina = 100,
		role = role,
		slot = id,
	}
end

local function option(id: number, role: string, tc: number): BotBrain.AttackOption
	return {
		bot = view(id, role),
		plan = {
			tc = tc,
			jumpAt = tc - 0.5,
			charge = 1,
			running = false,
			takeoff = Vector3.new(-3, 3, 0),
			goal = Vector3.new(-3, 3, 0),
			goalAt = tc - 0.6,
		},
	}
end

local function withEarliest<T>(fn: () -> T): T
	local prev = BotBrain._pickEarliestForTests
	BotBrain._pickEarliestForTests = true
	local ok, got = pcall(fn)
	BotBrain._pickEarliestForTests = prev
	assert(ok, got)
	return got
end

local function rows(flag: number, rallies: number): { SwapCause.Row }
	local r = SwapCause.record(8500, { ["Bot.PlannedHitter"] = flag }, rallies)
	return r
end

-- counts of the rows by SwapCause.cause, and the rows whose planned hitter had a plan but the touch-3 plan chose
-- another bot
local function tally(rs: { SwapCause.Row }): ({ [string]: number }, number, number)
	local by: { [string]: number } = {}
	local hadPlan, notChosen = 0, 0
	for _, r in rs do
		local c = SwapCause.cause(r)
		by[c] = (by[c] or 0) + 1
		if r.plannedTc ~= nil then
			hadPlan += 1
			if r.chosen ~= r.planned then
				notChosen += 1
			end
		end
	end
	return by, hadPlan, notChosen
end

local RALLIES = 24

return function(test)
	-- T-263 (Spike / Set / Receive.ChargeTime 0.57 -> 0.45): scenes found on the 0.57 s charge (tests/ChargePre263); live
	-- twins on 0.45 s owed. Applied first, so the older pins win where they overlap.
	test = require("./ChargePre263")(test, {
		"R-192: in play the planned hitter takes the set (seed 8500; flag 0 swaps, mutation swaps)",
	})
	test(
		"R-192: pickAttacker gives the set to the planned hitter when it has a plan, else the earliest",
		function()
			local outside = option(2, "outside", 10.40) -- runs in from the pin, meets the set first
			local middle = option(3, "middle", 10.43) -- the set plan's hitter
			local pipe = option(5, "outside", 10.50)
			local opts = { outside, middle, pipe }
			expect.equal(
				(BotBrain.pickAttacker(opts, 3) :: any).bot.id,
				3,
				"the planned middle, though 0.03 s later"
			)
			expect.equal(
				(BotBrain.pickAttacker(opts, nil) :: any).bot.id,
				2,
				"no planned hitter: the earliest contact"
			)
			expect.equal(
				(BotBrain.pickAttacker(opts, 6) :: any).bot.id,
				2,
				"planned hitter has no plan: the earliest"
			)
			expect.equal(
				(BotBrain.pickAttacker({ middle, pipe }, 5) :: any).bot.id,
				5,
				"the planned pipe, last in order"
			)
			local tie = { option(4, "opposite", 10.4), option(2, "outside", 10.4) }
			expect.equal((BotBrain.pickAttacker(tie, nil) :: any).bot.id, 4, "equal contacts: the first")
			expect.equal(BotBrain.pickAttacker({}, 3), nil, "no plans: none")
			withEarliest(function()
				expect.equal(
					(BotBrain.pickAttacker(opts, 3) :: any).bot.id,
					2,
					"mutation: the earliest contact"
				)
			end)
		end
	)

	test("R-192: setForOf reads the setter's set task's setFor (flag 1 only)", function()
		local mine = { view(1, "setter"), view(2, "outside"), view(3, "middle") }
		local setTask: Task = {
			kind = "set",
			goal = Vector3.new(-3, 3, 0),
			goalAt = 10,
			facing = Vector3.new(0, 0, 1),
			setFor = 3,
		}
		local base: Task =
			{ kind = "base", goal = Vector3.new(-10, 3, 0), goalAt = 10, facing = Vector3.new(1, 0, 0) }
		local prev: { [number]: Task } = { [1] = setTask, [3] = base }
		Tune.withOverrides({ ["Bot.PlannedHitter"] = 1 }, function()
			expect.equal(BotBrain.setForOf(prev, mine), 3, "the setter's planned hitter")
			expect.equal(BotBrain.setForOf(nil, mine), nil, "no prev")
			expect.equal(BotBrain.setForOf({ [3] = base }, mine), nil, "no set task")
			local other = { view(7, "setter") } -- the other team's setter task isn't ours
			expect.equal(BotBrain.setForOf(prev, other), nil, "not a teammate's")
		end)
		Tune.withOverrides({ ["Bot.PlannedHitter"] = 0 }, function()
			expect.equal(BotBrain.setForOf(prev, mine), nil, "flag 0: none")
		end)
	end)

	test(
		"R-192: in play the planned hitter takes the set (seed 8500; flag 0 swaps, mutation swaps)",
		function()
			local on = rows(1, RALLIES)
			local byOn, hadOn, notOn = tally(on)
			local off = rows(0, RALLIES)
			local byOff = tally(off)
			local mut = withEarliest(function()
				return rows(1, RALLIES)
			end)
			local byMut, _, notMut = tally(mut)
			local n = #on - (byOn.noplan or 0) - (byOn.nospike or 0)
			print(
				string.format(
					"  [PlannedHitter] seed 8500, %d rallies: flag 1 same %d / later %d / after %d of %d; flag 0 later %d; mutation later %d",
					RALLIES,
					byOn.same or 0,
					byOn.later or 0,
					byOn.after or 0,
					n,
					byOff.later or 0,
					byMut.later or 0
				)
			)
			expect.truthy(hadOn > 10, `enough touch-3 plans with a planned hitter's plan ({hadOn})`)
			expect.equal(notOn, 0, "flag 1: every planned hitter with a plan gets the attack")
			expect.truthy(
				(byOn.same or 0) >= 0.95 * n,
				`flag 1: the planned hitter spikes ({byOn.same} of {n})`
			)
			expect.truthy((byOff.later or 0) > 0, "flag 0: another bot meets the set first")
			expect.truthy(notMut > 0 and (byMut.later or 0) > 0, "mutation: the earliest contact swaps again")
		end,
		{ slow = true }
	)

	test("R-192: SwapCause's hooks only read (its log = the plain recording's)", function()
		local _, lines = SwapCause.record(8501, { ["Bot.PlannedHitter"] = 1 }, 8)
		local plain: MatchRecord.Recording? = nil
		Tune.withOverrides({ ["Bot.PlannedHitter"] = 1 }, function()
			plain = MatchRecord.record({ fps = 60, teamSize = 6, seed = 8501 }, 8, "swap_cause")
		end)
		local p = (plain :: MatchRecord.Recording).lines
		expect.equal(#lines, #p, "same line count")
		for i = 2, #p do -- line 1 is the header (its tune list differs: the recording's own override)
			if lines[i] ~= p[i] then
				error(`line {i} differs: {lines[i]} vs {p[i]}`, 0)
			end
		end
	end, { slow = true })
end
