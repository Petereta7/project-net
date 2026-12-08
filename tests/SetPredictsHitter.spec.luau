--!strict
-- A-178 (Q-130 item 2, Bot.SetPredictsHitter): the set choice predicts the touch-3 attacker. The earliest-contact rule
-- (R-192, intended) often gives a middle set to the outside running in, so chooseSet now runs the touch-3 pick
-- (BotBrain.predictAttacker = BotBrain.pickAttacker over our teammates' attack plans on each option's planned set path)
-- and counts that bot's blockers at its own contact. Rows:
--   * in play (seed 8500): at flag 1 every set plan names a predicted attacker, and it is the bot that really spikes
--     more often than the planned hitter is (the swap is priced); at flag 0 the log has no prediction;
--   * mutation BotBrain._predictPlannedForTests (predict = the planned hitter only) loses that edge;
--   * scene: an outside running in meets the middle's set before the middle standing under it, so it is the prediction (= the earliest contact);
--     the setter, busy and airborne bots are never predicted; mutation (only the option's own hitter) gives the middle.
-- Near-ties (contacts 0.03-0.07 s apart) are the misses in play: ~76 % right on seed 8500 vs 53 % for the plan.
local BotBrain = require("../src/shared/BotBrain")
local BallSim = require("../src/shared/BallSim")
local BotTeam = require("../src/shared/BotTeam")
local SwapCause = require("./SwapCause")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local SIDE = -1 -- side A attacks toward +X

local function bot(id: number, role: string, position: number, pos: Vector3): BotBrain.BotView
	return {
		id = id,
		team = "A",
		side = SIDE,
		pos = pos,
		facing = BotBrain.netFacing(SIDE),
		airborne = false,
		busy = false,
		stamina = 100,
		role = role,
		slot = position,
		position = position,
	}
end

-- the legacy set from (-10, 9, 0) at t = 0 toward the middle's net point, and that point
local function middleSet(): (Trajectory.Trajectory, Vector3)
	local from = Vector3.new(-10, 9, 0)
	local point = BotTeam.attackPoint(SIDE, "middle", 0)
	local dir, aim = BotBrain.setAim(from, point, SIDE)
	return TouchMath.buildSet(Trajectory.new(from, Vector3.zero, 0), 0, dir, aim, false, 1), point
end

local function withPlanned<T>(fn: () -> T): T
	local prev = BotBrain._predictPlannedForTests
	BotBrain._predictPlannedForTests = true
	local ok, got = pcall(fn)
	BotBrain._predictPlannedForTests = prev
	assert(ok, got)
	return got
end

local RALLIES = 24

local function rows(flag: number, seed: number?): { SwapCause.Row }
	local r = SwapCause.record(seed or 8500, { ["Bot.SetPredictsHitter"] = flag }, RALLIES)
	return r
end

-- among rows with a spike and a set plan: n, predicted == spiker, planned == spiker, rows with a prediction
local function hits(rs: { SwapCause.Row }): (number, number, number, number)
	local n, pred, plan, named = 0, 0, 0, 0
	for _, r in rs do
		if r.spiker ~= nil and r.planned ~= nil then
			n += 1
			if r.predicted ~= nil then
				named += 1
			end
			if r.predicted == r.spiker then
				pred += 1
			end
			if r.planned == r.spiker then
				plan += 1
			end
		end
	end
	return n, pred, plan, named
end

return function(test)
	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a running bot sprinting through its
	-- charge, RUNUP of run-up; tests/RunPreSlow): the slowed run-up takes off earlier and slower and lands shorter,
	-- so these seeds / scenes play differently. Their live twins come in the T-253 B report commit.
	test = require("./RunPreSlow")(test, {
		"A-178: predictAttacker = the touch-3 pick on the planned set path (scene; mutation)",
		"A-178: the set plan predicts the bot that spikes (seed 8500; flag 0 none; mutation)",
		"A-178: the set plan predicts the bot that spikes (seed 8500; flag 0 none; mutation) (live ball)",
	})
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244). Slice 7: its live twin is the seed-8501 (live ball) row below, unpinned, so it runs
	-- on today's box (Dec 8: flag 1 predicted = spiker 32 / planned 19 of 43 = 74.4 %, flag 0 named 0, mutation 19 / 19); the
	-- seed-8500 scene unpinned gives 32 of 49 (65 %, under the 70 % bar), so the pin stays. Its mutant is in the row.
	test = require("./HitPre244")(test, {
		"A-178: the set plan predicts the bot that spikes (seed 8500; flag 0 none; mutation)",
	})
	-- T-242: the seed-8500 share was measured on the ball before T-242 (36 of 52 = 69 % on the T-242 ball, bar 70 %); the
	-- live twin (seed 8501) is the row below it (T-234 re-pin pass) (tests/SetPre242)
	test = require("./SetPre242")(test, {
		"A-178: the set plan predicts the bot that spikes (seed 8500; flag 0 none; mutation)",
	})
	test("A-178: predictAttacker = the touch-3 pick on the planned set path (scene; mutation)", function()
		expect.equal(Tune.get("Bot.SetPredictsHitter"), 0, "default 0 (BUILT, not decided)")
		local path, point = middleSet()
		local w = ({ now = 0 } :: any) :: BotBrain.World
		local setter = bot(1, "setter", 2, Vector3.new(-10, 3, 0))
		local approach = point + Vector3.new(SIDE * 4, 0, 0)
		-- the outside runs in from 10 studs back (meets the set at ~1.00 s), the middle stands 2 studs off its point
		-- (~1.13 s: no run-up); set at t = 0, so nobody moves before the plan
		local outside = bot(2, "outside", 4, Vector3.new(point.X + SIDE * 10, 3, point.Z))
		local middle = bot(3, "middle", 3, Vector3.new(point.X + SIDE * 2, 3, point.Z))
		local mine = { setter, outside, middle }
		local pick = BotBrain.predictAttacker(w, mine, setter.id, path, SIDE, 0, middle.id, approach)
		expect.truthy(pick ~= nil, "someone can attack the set")
		expect.equal(
			(pick :: BotBrain.AttackOption).bot.id,
			outside.id,
			"the outside meets it first, not the middle"
		)
		local tcs: { [number]: number } = {}
		for _, b in { outside, middle } do
			local a = BotBrain.planAttackChoice(
				b,
				path,
				0,
				BotBrain.planEnd(BallSim.plan(path)),
				BotBrain.netFacing(SIDE),
				nil
			)
			if a then
				tcs[b.id] = a.tc
			end
		end
		expect.truthy(tcs[outside.id] ~= nil, "the outside has a plan")
		expect.truthy(
			tcs[middle.id] == nil or tcs[outside.id] <= tcs[middle.id],
			"= the earliest contact (pickAttacker)"
		)
		local mut = withPlanned(function()
			return BotBrain.predictAttacker(w, mine, setter.id, path, SIDE, 0, middle.id, approach)
		end)
		expect.truthy(mut == nil or mut.bot.id == middle.id, "mutation: only the option's hitter")
		-- the setter never; busy / airborne bots never; nobody left = nil
		expect.equal(
			BotBrain.predictAttacker(w, { setter }, setter.id, path, SIDE, 0, middle.id, approach),
			nil,
			"setter only: nil"
		)
		local busy = table.clone(outside)
		busy.busy = true
		local air = table.clone(middle)
		air.airborne = true
		expect.equal(
			BotBrain.predictAttacker(w, { setter, busy, air }, setter.id, path, SIDE, 0, middle.id, approach),
			nil,
			"busy / airborne: nil"
		)
	end)

	local A178_ROW = "A-178: the set plan predicts the bot that spikes (seed 8500; flag 0 none; mutation)"
	local function a178Row(seed: number)
		local n, pred, plan, named = hits(rows(1, seed))
		local n0, _, _, named0 = hits(rows(0, seed))
		local prev = BotBrain._predictPlannedForTests
		BotBrain._predictPlannedForTests = true
		local ok, got = pcall(rows, 1, seed)
		BotBrain._predictPlannedForTests = prev
		assert(ok, got)
		local nm, predM, planM = hits(got :: { SwapCause.Row })
		print(
			string.format(
				"  [SetPredictsHitter] seed %d, %d rallies: flag 1 predicted = spiker %d / planned = spiker %d of %d (named %d); flag 0 named %d of %d; mutation predicted %d / planned %d of %d",
				seed,
				RALLIES,
				pred,
				plan,
				n,
				named,
				named0,
				n0,
				predM,
				planM,
				nm
			)
		)
		expect.truthy(n >= 10, `enough set attacks ({n})`)
		expect.equal(named, n, "flag 1: every set plan names an attacker")
		expect.equal(named0, 0, "flag 0: no prediction in the log")
		expect.truthy(pred > plan, `flag 1: the prediction beats the plan ({pred} vs {plan} of {n})`)
		expect.truthy(pred >= 0.7 * n, `flag 1: the prediction is the spiker on >= 70 % ({pred} of {n})`)
		expect.truthy(predM <= planM, `mutation: no edge over the plan ({predM} vs {planM} of {nm})`)
	end
	test(A178_ROW, function()
		a178Row(8500)
	end, { slow = true })
	-- T-234 re-pin pass: the same row on today's ball (the row above keeps its SetPre242 pin). Scan (Dec 7, today's
	-- Config, seeds 8500-8529, 24 rallies): 26 of 30 pass (prediction share 70.0-90.2 %; 8500 69.2 %, 8505 63.8 %,
	-- 8506 67.4 %, 8524 57.4 % miss the 70 % bar), and on all 26 the row's mutation (predict = the planned hitter) has no
	-- edge (predicted = planned), so it would fail "the prediction beats the plan". The twin takes 8501: 40 of 52 = 76.9 %
	-- vs 20 planned.
	test(`{A178_ROW} (live ball)`, function()
		a178Row(8501)
	end, { slow = true })
end
