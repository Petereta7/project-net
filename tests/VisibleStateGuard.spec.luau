--!strict
-- Q-052 / A-087 item 3: VisibleStateGuard.check (the R-075 row moved out of MatchSim.spec) as bot_tune's guard.
-- Rows: the defaults pass; a param layer of the defaults passes through Tune.withOverrides; the mutation (a defence plan
-- that reads the hitter's hidden choice) fails; BotTune.visibleGuard prefixes the reason; the cost of one call. (The
-- shifted-planner oracle row, R-066, is inside the check itself.) A-089: two scenes (outside / opposite pin); the
-- defaults are non-vacuous in both; vacuous = every scene's precondition failed; each scene alone catches the oracle.

local BotBrain = require("../src/shared/BotBrain")
local BotTune = require("./BotTune")
local Tune = require("../src/shared/Tune")
local Timing = require("./Timing")
local TuneList = require("../src/shared/TuneList")
local VisibleStateGuard = require("./VisibleStateGuard")
local expect = require("./expect")

-- T-116: rows whose scenarios were built for the old human-like limits run with them on file (Bot.HumanLimits 1;
-- perfect bots have more time, so these hand-made situations no longer arise at the defaults).
local function humanLimits(fn: () -> ()): () -> ()
	return function()
		Tune.withOverrides({ ["Bot.HumanLimits"] = 1 }, fn)
	end
end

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
	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a running bot sprinting through its
	-- charge, RUNUP of run-up; tests/RunPreSlow): the slowed run-up takes off earlier and slower and lands shorter,
	-- so these seeds / scenes play differently. T-253 B report slice 2: twins "<row> (slowed run-up)" below.
	test = require("./RunPreSlow")(test, {
		"A-089: the defaults are non-vacuous in both scenes, and the scenes are a different set and attack",
		"Q-052 mutation: a defence plan that reads the hitter's hidden choice fails the check",
		"Q-052: a param layer passes through Tune.withOverrides (defaults as a layer, and a tunable moved)",
		"Q-052: the defaults pass the moved R-075 check",
	})
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"Q-054: a candidate that only breaks the precondition is vacuous for the tuner, still a failure for the row",
		"Q-054: a candidate that only breaks the precondition is vacuous for the tuner, still a failure for the row (live ball)",
	})
	-- T-235: the Q-054 candidate's two scenes were placed on the jump float before T-235 (tests/JumpPre235)
	test = require("./JumpPre235")(test, {
		"Q-054: a candidate that only breaks the precondition is vacuous for the tuner, still a failure for the row",
	})
	test = require("./BallTime1")(test, {
		"Q-052: the defaults pass the moved R-075 check",
		"Q-052: a param layer passes through Tune.withOverrides (defaults as a layer, and a tunable moved)",
		"Q-054: a candidate that only breaks the precondition is vacuous for the tuner, still a failure for the row",
		"Q-054: a candidate that only breaks the precondition is vacuous for the tuner, still a failure for the row (live ball)",
		"Q-054: a candidate that only breaks the precondition is vacuous for the tuner, still a failure for the row (live box)",
		"A-089: the defaults are non-vacuous in both scenes, and the scenes are a different set and attack",
		"Q-052 mutation: a defence plan that reads the hitter's hidden choice fails the check",
	})
	local Q052_DEFAULTS = "Q-052: the defaults pass the moved R-075 check"
	local function q052Defaults()
		expect.equal(VisibleStateGuard.check(), nil)
	end
	test(Q052_DEFAULTS, q052Defaults)

	local Q052_LAYER =
		"Q-052: a param layer passes through Tune.withOverrides (defaults as a layer, and a tunable moved)"
	local function q052Layer()
		local same = { ["Bot.ReadTemperature"] = TuneList.defaultOf("Bot.ReadTemperature") :: number }
		expect.equal(Tune.withOverrides(same, VisibleStateGuard.check), nil)
		local moved = { ["Bot.ReadTemperature"] = 0.3, ["Bot.AimCommit"] = 0.25 }
		local guard = BotTune.visibleGuard(VisibleStateGuard.checkInvariance)
		expect.equal(guard(moved), nil)
		-- the layer is popped after the call
		expect.equal(Tune.get("Bot.ReadTemperature"), TuneList.defaultOf("Bot.ReadTemperature"))
	end
	test(Q052_LAYER, q052Layer)

	local Q054_ROW =
		"Q-054: a candidate that only breaks the precondition is vacuous for the tuner, still a failure for the row"
	local function q054Scene(minBlockValue: number)
		return humanLimits(function()
			-- bot_tune smoke gen 1 #1 (seed 1): the defence doesn't block the row's set at difficulty 0 with these params.
			-- T-127 (Block box 5.8 x 6.8, up 0.2): at its MinBlockValue 0.807 neither scene blocks any more (vacuous, both
			-- notes), so the bar is re-pinned to 0.25 (default 0.1): outside still loses its block (it does from 0.1 up),
			-- opposite still blocks (it does up to ~0.34), i.e. exactly one scene's precondition is broken again.
			-- A-155: pinned at Bot.ChargedPeak 0 (the scene's pre-A-155 block options; with the narrowed charged block the
			-- outside scene blocks again at 0.25, so neither precondition breaks).
			local set = {
				["Bot.ChargedPeak"] = 0,
				["Bot.MinBlockValue"] = minBlockValue,
				["Bot.ReadSpreadTc"] = 0.217533971943425,
				["Bot.ReadTemperature"] = 0.32271835264212578,
			}
			local strict = Tune.withOverrides(set, VisibleStateGuard.check)
			expect.truthy(
				strict ~= nil and string.find(strict, "the defence blocks", 1, true) ~= nil,
				tostring(strict)
			)
			local why, notes, both = Tune.withOverrides(set, VisibleStateGuard.checkInvariance)
			expect.equal(why, nil)
			expect.equal(#notes, 1)
			expect.truthy(string.sub(notes[1], 1, 8) == "outside ", notes[1])
			-- A-089: the opposite scene still blocks, so the set is not vacuous (vacuous = every scene failed)
			expect.equal(both, false)
			local g, vacuous = BotTune.visibleGuard(VisibleStateGuard.checkInvariance)(set)
			expect.equal(g, nil)
			expect.equal(vacuous, false)
			-- with the outside scene alone (the pre-A-089 guard) the same set is vacuous
			local outside = { VisibleStateGuard.SCENES[1] }
			local g1, vacuous1 = BotTune.visibleGuard(function()
				return VisibleStateGuard.checkInvariance(outside)
			end)(set)
			expect.equal(g1, nil)
			expect.equal(vacuous1, true)
			-- and a set fails both only when each scene's precondition fails: the outside scene twice stands in for it
			local _, n2, both2 = Tune.withOverrides(set, function()
				return VisibleStateGuard.checkInvariance({ outside[1], outside[1] })
			end)
			expect.equal(#n2, 2)
			expect.equal(both2, true)
			expect.equal(select(2, BotTune.visibleGuard(VisibleStateGuard.checkInvariance)({})), false)
			-- the message carries no machine path
			expect.truthy(string.sub(strict :: string, 1, 6) == "tests/", strict)
		end)
	end
	local q054Row = q054Scene(0.25)
	test(Q054_ROW, q054Row)
	-- T-234 re-pin pass: the same row on today's jump (the row above keeps its JumpPre235 pin; both keep BallTime1, which
	-- this pass doesn't touch). Both scenes pass as is. Mutant (by hand, Dec 7, on this twin): checkInvariance's
	-- `vacuous` never cleared (always true) fails "the opposite scene still blocks".
	test(`{Q054_ROW} (live ball)`, q054Row)
	-- T-244 batch report, slice 5: the two rows above keep their HitPre244 pin. Unpinned on bfbf7249 (Dec 8, still at
	-- Ball.TimeScale 1 via BallTime1, which this pass doesn't touch) the bar 0.25 breaks neither scene: both still block.
	-- Scan Bot.MinBlockValue 0.02..1 step 0.02 (the row's other params kept): 0.02-0.30 neither breaks, 0.32-0.42 only
	-- outside breaks (the row's case), 0.44 up both break. The twin uses the middle, 0.37. Mutant (by hand, Dec 8):
	-- checkInvariance's `vacuous` never cleared (always true) fails "the opposite scene still blocks".
	test(`{Q054_ROW} (live box)`, q054Scene(0.37))

	local A089_ROW =
		"A-089: the defaults are non-vacuous in both scenes, and the scenes are a different set and attack"
	local function a089Row()
		expect.equal(#VisibleStateGuard.SCENES, 2)
		for _, scene in VisibleStateGuard.SCENES do
			-- check() asserts every precondition: nil = the defence blocks and the hidden phase moves the hitter here
			expect.equal(VisibleStateGuard.check({ scene }), nil)
			local why, notes, vacuous = VisibleStateGuard.checkInvariance({ scene })
			expect.equal(why, nil)
			expect.equal(#notes, 0)
			expect.equal(vacuous, false)
		end
		local why, notes, vacuous = VisibleStateGuard.checkInvariance()
		expect.equal(why, nil)
		expect.equal(#notes, 0)
		expect.equal(vacuous, false)
		local a, b = VisibleStateGuard.SCENES[1], VisibleStateGuard.SCENES[2]
		expect.truthy(
			a.z ~= b.z and a.setTime ~= b.setTime and a.hitterRole ~= b.hitterRole,
			"different set + attack"
		)
	end
	test(A089_ROW, a089Row)

	local Q052_MUTATION =
		"Q-052 mutation: a defence plan that reads the hitter's hidden choice fails the check"
	local function q052Mutation()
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
		-- A-089: each scene catches the oracle on its own
		for _, scene in VisibleStateGuard.SCENES do
			local one = withOracle(function()
				return VisibleStateGuard.check({ scene })
			end)
			expect.truthy(
				one ~= nil and string.find(one, scene.name .. " d ", 1, true) ~= nil,
				`{scene.name}: {one}`
			)
		end
		-- the originals are back
		expect.equal(VisibleStateGuard.check(), nil)
	end
	test(Q052_MUTATION, q052Mutation)

	-- T-253 B report slice 2: the four rows above keep their pins (BallTime1 + RunPreSlow: the scenes were placed on
	-- TimeScale 1 and the old run-up). On TimeScale 1 with the slowed run-up the outside scene's precondition breaks
	-- ("outside d 0: the defence blocks"; checkInvariance: no invariance failure, a note only). These twins run the same
	-- bodies on today's ball and run-up (neither pin), where both scenes block at d 1 and d 0, the hidden phase moves
	-- the hitter and every compare holds (checked Dec 8 on 825e222e, as MatchSim's "R-075 ... (slowed run-up)" twin).
	-- The mutation twin is the twins' mutant: the R-066-class oracle fails the guard in both scenes on this physics.
	for _, row in
		{
			{ Q052_DEFAULTS, q052Defaults },
			{ Q052_LAYER, q052Layer },
			{ A089_ROW, a089Row },
			{ Q052_MUTATION, q052Mutation },
		} :: { { any } }
	do
		local name, fn = row[1] :: string, row[2] :: () -> ()
		test(`{name} (slowed run-up)`, function()
			expect.equal(Tune.get("Bot.ChargeSlowRun"), 1)
			expect.equal(Tune.get("Ball.TimeScale"), TuneList.defaultOf("Ball.TimeScale"))
			fn()
		end)
	end

	test("Q-052: cost of one guard call (pure BotBrain, no sim) is well under a drill", function()
		local guard = BotTune.visibleGuard(VisibleStateGuard.checkInvariance)
		-- R-105: 3 calls per run, the 2000 ms / call budget via tests/Timing (min of runs, calibration-scaled)
		local r = Timing.budgetOk(function(): number?
			for _ = 1, 3 do
				expect.equal(guard({}), nil)
			end
			return 3
		end, 2000)
		print(string.format("  [VisibleStateGuard] %.1f ms / call (%s)", r.bestMs, r.text))
		expect.truthy(r.ok, `per call: {r.text}`)
	end, { nocache = true }) -- a wall-clock budget row (T-123 part 2 amendment): never cached
end
