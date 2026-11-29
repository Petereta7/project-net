--!strict
-- Q-052 / A-087 item 3: VisibleStateGuard.check (the R-075 row moved out of MatchSim.spec) as bot_tune's guard.
-- Rows: the defaults pass; a param layer of the defaults passes through Tune.withOverrides; the mutation (a defence plan
-- that reads the hitter's hidden choice) fails; BotTune.visibleGuard prefixes the reason; the cost of one call. (The
-- shifted-planner oracle row, R-066, is inside the check itself.)

local BotBrain = require("../src/shared/BotBrain")
local BotTune = require("./BotTune")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local VisibleStateGuard = require("./VisibleStateGuard")
local expect = require("./expect")

-- Runs fn with BotBrain.assign / commitDefence wrapped so team B's plans read the hitter's (id 2) hidden planned
-- contact time from w.prev: the R-066-class oracle the guard exists to catch. Restores the originals.
local function withOracle<R>(fn: () -> R): R
	local assign, commitDefence = BotBrain.assign, BotBrain.commitDefence
	local function leak(w: any, tasks: any)
		local hidden = w.prev and w.prev[2]
		if hidden and hidden.contactAt then
			for _, t in tasks do
				if t.goalAt then
					t.goalAt += hidden.contactAt * 1e-3
				end
			end
		end
		return tasks
	end
	BotBrain.assign = function(w: any, team: any, ...: any): any
		local tasks = assign(w, team, ...)
		return if team == "B" then leak(w, tasks) else tasks
	end :: any
	BotBrain.commitDefence = function(w: any, team: any, ...: any): any
		local tasks = commitDefence(w, team, ...)
		return if team == "B" then leak(w, tasks) else tasks
	end :: any
	local ok, out = pcall(fn)
	BotBrain.assign, BotBrain.commitDefence = assign, commitDefence
	if not ok then
		error(out, 0)
	end
	return out
end

return function(test)
	test("Q-052: the defaults pass the moved R-075 check", function()
		expect.equal(VisibleStateGuard.check(), nil)
	end)

	test(
		"Q-052: a param layer passes through Tune.withOverrides (defaults as a layer, and a tunable moved)",
		function()
			local same = { ["Bot.ReadTemperature"] = TuneList.defaultOf("Bot.ReadTemperature") :: number }
			expect.equal(Tune.withOverrides(same, VisibleStateGuard.check), nil)
			local moved = { ["Bot.ReadTemperature"] = 0.3, ["Bot.AimCommit"] = 0.25 }
			local guard = BotTune.visibleGuard(VisibleStateGuard.checkInvariance)
			expect.equal(guard(moved), nil)
			-- the layer is popped after the call
			expect.equal(Tune.get("Bot.ReadTemperature"), TuneList.defaultOf("Bot.ReadTemperature"))
		end
	)

	test(
		"Q-054: a candidate that only breaks the precondition is vacuous for the tuner, still a failure for the row",
		function()
			-- bot_tune smoke gen 1 #1 (seed 1): the defence doesn't block the row's set at difficulty 0 with these params
			local set = {
				["Bot.MinBlockValue"] = 0.80679153801888548,
				["Bot.ReadSpreadTc"] = 0.217533971943425,
				["Bot.ReadTemperature"] = 0.32271835264212578,
			}
			local strict = Tune.withOverrides(set, VisibleStateGuard.check)
			expect.truthy(
				strict ~= nil and string.find(strict, "the defence blocks", 1, true) ~= nil,
				tostring(strict)
			)
			local why, notes = Tune.withOverrides(set, VisibleStateGuard.checkInvariance)
			expect.equal(why, nil)
			expect.equal(#notes, 1)
			local g, vacuous = BotTune.visibleGuard(VisibleStateGuard.checkInvariance)(set)
			expect.equal(g, nil)
			expect.equal(vacuous, true)
			expect.equal(select(2, BotTune.visibleGuard(VisibleStateGuard.checkInvariance)({})), false)
			-- the message carries no machine path
			expect.truthy(string.sub(strict :: string, 1, 6) == "tests/", strict)
		end
	)

	test("Q-052 mutation: a defence plan that reads the hitter's hidden choice fails the check", function()
		local why = withOracle(VisibleStateGuard.check)
		expect.truthy(why ~= nil, "the oracle must fail the guard")
		expect.truthy(string.find(why :: string, "variant", 1, true) ~= nil, `names the variant: {why}`)
		local inv = withOracle(VisibleStateGuard.checkInvariance)
		expect.truthy(
			inv ~= nil and string.find(inv, "variant", 1, true) ~= nil,
			`the tuner's check too: {inv}`
		)
		-- and through the guard, with the prefix bot_tune's report looks for
		local g = withOracle(function()
			return BotTune.visibleGuard(VisibleStateGuard.checkInvariance)({})
		end)
		expect.truthy(
			g ~= nil and string.sub(g, 1, #BotTune.GUARD_PREFIX) == BotTune.GUARD_PREFIX,
			tostring(g)
		)
		-- the originals are back
		expect.equal(VisibleStateGuard.check(), nil)
	end)

	test("Q-052: cost of one guard call (pure BotBrain, no sim) is well under a drill", function()
		local guard = BotTune.visibleGuard(VisibleStateGuard.checkInvariance)
		local n = 3
		local t = os.clock()
		for _ = 1, n do
			expect.equal(guard({}), nil)
		end
		local ms = (os.clock() - t) * 1000 / n
		print(string.format("  [VisibleStateGuard] %.1f ms / call", ms))
		expect.truthy(ms < 2000, `{ms} ms / call`)
	end)
end
