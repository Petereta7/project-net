--!strict
-- T-108 part 4: the tuner's core (tests/BotTune.luau).
--   * the run file is validated (unknown keys, non-params incl. the excluded fairness / physics numbers and Zone*, > 12
--     params, duplicates, unknown drills, bad weights / fps / phases) and filled with its defaults;
--   * instances are deterministic, new each generation, the same for every candidate in one, and the held-out ones are
--     another seed; conditions cycle fps x clock phase; latency on unless the run says off;
--   * the disqualify rules: an invariant failure, more rejected touches or reachable misses than the defaults on the
--     same instances (+ tolerance); equal counts pass. Mutation (checked by hand, STATUS): disqualify returning nil for
--     the miss rule fails the "more misses" row;
--   * fitness = the weighted mean paired gain over instances valid for both;
--   * on a synthetic drill runner (score = a known function of the params) the tuner's champion reaches the optimum,
--     and a disqualified region is never the champion;
--   * resume: 3 generations, a JSON round trip of the state, 3 more = 6 uninterrupted (the run hash and the champion);
--   * (slow) on real drills: the defaults' empty set = BotParams.defaults() on the scored team (the same scores), and a
--     tiny real generation gives the same hash twice.
--   * part 4b, the full-match check: the run file's fullMatch block (refusals, defaults); match instances are
--     deterministic, alternate the candidate's team, are new per check and held out on another seed; per-team counts
--     follow MatchRecord.summarise's kill / dig rules (a synthetic rally list, and A + B = summarise on a real match);
--     the check bans a failing champion and goes back to the last passed one, runs every K generations, never
--     re-crowns a banned set; resume with checks = uninterrupted. Mutations (by hand, STATUS): no ban -> the "goes
--     back" row fails; a dig counted on the last touch -> the counts rows fail.

local serde = require("@lune/serde")
local BotParams = require("./BotParams")
local BotTune = require("./BotTune")
local Drills = require("./Drills")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

local function baseRun(extra: { [string]: any }?): { [string]: any }
	local r: { [string]: any } = {
		name = "t",
		seed = 3,
		params = { "Bot.ReadTemperature", "Bot.SealMargin" },
		drills = { pinLine = 1, pinCross = 2 },
		perDrill = 4,
		heldOut = 5,
		generations = 3,
	}
	for k, v in extra or {} do
		r[k] = v
	end
	return r
end

local function valid(extra: { [string]: any }?): BotTune.RunFile
	local run, why = BotTune.validate(baseRun(extra))
	assert(run, why)
	return run
end

-- A fake drill: the score is a smooth function of two params (optimum at ReadTemperature 0.3, SealMargin 1.5),
-- plus a per-instance offset that pairing cancels. SealMargin < -2 "rejects a touch".
local OPT_T, OPT_M = 0.3, 1.5
local function fakeRunner(inst: BotTune.Instance, set: BotParams.Set): Drills.Result
	local t = set["Bot.ReadTemperature"] or 0.08
	local m = set["Bot.SealMargin"] or 1
	local offset = ((inst.index * 7919 + inst.seed * 104729) % 1000) / 4000
	local score = offset - ((t - OPT_T) / 0.5) ^ 2 - ((m - OPT_M) / 6) ^ 2
	local stats: { [string]: number } = {}
	if m < -2 then
		stats.reject_Block_out_of_range = 1
	end
	local void = inst.index % 5 == 0
	return (
		{
			outcome = if void then "void" else "dug",
			score = if void then 0 / 0 else score,
			hash = "",
			events = {},
			stats = stats,
		} :: any
	) :: Drills.Result
end

return function(test)
	test("run file: defaults filled; every bad field refused", function()
		local run = valid()
		expect.equal(run.phases, 2)
		expect.equal(run.latency, true)
		expect.equal(#run.fps, 3)
		expect.equal(run.missTolerance, 0)
		local bad: { { any } } = {
			{ { extra = 1 }, "unknown key" },
			{ { params = { "Bot.VirtualLatency" } }, "not a tunable" },
			{ { params = { "Bot.Difficulty" } }, "not a tunable" },
			{ { params = { "Zone.Duration" } }, "not a tunable" },
			{ { params = { "Bot.ReadTemperature", "Bot.ReadTemperature" } }, "twice" },
			{ { params = {} }, "params must" },
			{ { drills = { nope = 1 } }, "unknown drill" },
			{ { drills = { pinLine = 0 } }, "weight" },
			{ { drills = {} }, "drills must" },
			{ { perDrill = 0 }, "perDrill" },
			{ { generations = 1.5 }, "generations" },
			{ { fps = { 5 } }, "fps" },
			{ { phases = 9 }, "phases" },
			{ { sigma = 2 }, "sigma" },
			{ { lambda = 1 }, "lambda" },
			{ { name = "a b" }, "name" },
			{ { latency = 1 }, "latency" },
		}
		for _, case in bad do
			local run2, why = BotTune.validate(baseRun(case[1]))
			expect.equal(run2, nil, case[2])
			expect.truthy(string.find(why or "", case[2], 1, true) ~= nil, `{case[2]}: got {tostring(why)}`)
		end
		local many = {}
		for i, p in BotParams.list() do
			if i <= BotTune.MAX_PARAMS + 1 then
				table.insert(many, p.path)
			end
		end
		expect.equal((BotTune.validate(baseRun({ params = many }))), nil, "13 params refused")
	end)

	test(
		"instances: deterministic, new per generation, held-out on another seed, conditions cycle",
		function()
			local run = valid({ fps = { 30, 60, 144 }, phases = 2 })
			local g1 = BotTune.trainInstances(run, 1)
			expect.equal(#g1, 8)
			expect.equal(
				serde.encode("json", BotTune.trainInstances(run, 1)),
				serde.encode("json", g1),
				"same twice"
			)
			local g2 = BotTune.trainInstances(run, 2)
			local seen: { [string]: boolean } = {}
			for _, i in g1 do
				seen[`{i.name}:{i.index}`] = true
				expect.equal(i.seed, run.seed)
				expect.equal(i.latency, nil, "latency on")
			end
			for _, i in g2 do
				expect.truthy(not seen[`{i.name}:{i.index}`], "generation 2 draws new instances")
			end
			expect.equal(g1[1].name, "pinLine", "Drills.LIBRARY order")
			for _, i in BotTune.heldOutInstances(run) do
				expect.equal(i.seed, run.seed + BotTune.HELD_OUT_SALT)
			end
			local combos: { [string]: boolean } = {}
			for idx = 1, 6 do
				local inst = BotTune.trainInstances(valid({ perDrill = 6 }), 1)[idx]
				combos[`{inst.fps}:{inst.gridPhase}`] = true
			end
			local n = 0
			for _ in combos do
				n += 1
			end
			expect.equal(n, 6, "6 indices cover 3 fps x 2 phases")
			expect.equal(BotTune.trainInstances(valid({ latency = false }), 1)[1].latency, 0, "latency off")
			expect.equal(BotTune.scoredTeam("pinLine"), "B")
			expect.equal(BotTune.scoredTeam("receive"), "A")
			expect.equal(BotTune.scoredTeam("outOfSystem"), "A")
		end
	)

	test("disqualify: invariant, more rejects / reachable misses than the defaults; equal passes", function()
		local run = valid({ missTolerance = 1 })
		local base: BotTune.Eval = { scores = {}, rejects = 0, misses = 2 }
		local function e(rejects: number, misses: number, inv: string?): BotTune.Eval
			return { scores = {}, rejects = rejects, misses = misses, invariant = inv }
		end
		expect.equal(BotTune.disqualify(e(0, 2), base, run), nil, "equal")
		expect.equal(BotTune.disqualify(e(0, 3), base, run), nil, "inside the tolerance")
		expect.truthy(
			string.find(BotTune.disqualify(e(0, 4), base, run) or "", "misses", 1, true),
			"more misses"
		)
		expect.truthy(
			string.find(BotTune.disqualify(e(1, 0), base, run) or "", "rejected", 1, true),
			"a reject"
		)
		expect.truthy(string.find(BotTune.disqualify(e(0, 0, "x"), base, run) or "", "invariant", 1, true))
		-- evaluate turns a drill error into `invariant` and stops
		local played = 0
		local ev = BotTune.evaluate({}, BotTune.trainInstances(run, 1), function(inst, set)
			played += 1
			if played == 2 then
				error("MatchSim violation: test")
			end
			return fakeRunner(inst, set)
		end)
		expect.truthy(ev.invariant and string.find(ev.invariant, "violation", 1, true), "invariant caught")
		expect.equal(played, 2, "stopped at the error")
		-- stats counted from the results
		local ev2 = BotTune.evaluate({ ["Bot.SealMargin"] = -3 }, BotTune.trainInstances(run, 1), fakeRunner)
		expect.equal(ev2.rejects, 8)
	end)

	test("fitness: weighted mean paired gain over instances valid for both", function()
		local run = valid({ drills = { pinLine = 1, pinCross = 3 } })
		local inst: { BotTune.Instance } = {
			{ name = "pinLine", seed = 1, index = 1, fps = 60, gridPhase = 0 },
			{ name = "pinLine", seed = 1, index = 2, fps = 60, gridPhase = 0 },
			{ name = "pinCross", seed = 1, index = 1, fps = 60, gridPhase = 0 },
			{ name = "pinCross", seed = 1, index = 2, fps = 60, gridPhase = 0 },
		}
		local cand: BotTune.Eval = { scores = { 1, 0.5, false, 1 }, rejects = 0, misses = 0 }
		local base: BotTune.Eval = { scores = { 0, 0.5, 1, false }, rejects = 0, misses = 0 }
		-- pinLine: (1 - 0, 0.5 - 0.5) -> 0.5; pinCross: no instance valid for both -> left out
		expect.near(BotTune.fitness(cand, base, inst, run), 0.5, 1e-12)
		base.scores[4] = 0.25
		-- pinCross: 1 - 0.25 = 0.75; weighted (1 * 0.5 + 3 * 0.75) / 4
		expect.near(BotTune.fitness(cand, base, inst, run), (0.5 + 2.25) / 4, 1e-12)
		expect.near(BotTune.score(base, inst, run), (1 * 0.25 + 3 * 0.625) / 4, 1e-12)
	end)

	test("synthetic runner: the champion reaches the optimum; a disqualified region never wins", function()
		local run = valid({ generations = 40, perDrill = 3, sigma = 0.3 })
		local st = BotTune.new(run)
		for _ = 1, run.generations do
			BotTune.step(st, BotTune.serialEvalMany(fakeRunner))
		end
		local champ = st.champion :: any
		expect.near(champ.set["Bot.ReadTemperature"], OPT_T, 0.03)
		expect.near(champ.set["Bot.SealMargin"], OPT_M, 0.4)
		expect.truthy(champ.fitness > 0, "beats the defaults")
		-- every candidate with SealMargin < -2 rejects a touch: start the search there; it must leave and the champion
		-- must not come from that region
		local st2 = BotTune.new(valid({ generations = 15, sigma = 0.15 }))
		st2.es.mean =
			BotParams.toUnit({ ["Bot.ReadTemperature"] = 0.3, ["Bot.SealMargin"] = -2.4 }, run.params)
		local dq = 0
		for _ = 1, 15 do
			dq += BotTune.step(st2, BotTune.serialEvalMany(fakeRunner)).disqualified
		end
		expect.truthy(dq > 0, "some candidates were disqualified")
		local c2 = st2.champion :: any
		expect.truthy(c2.set["Bot.SealMargin"] >= -2, `champion SealMargin {c2.set["Bot.SealMargin"]}`)
	end)

	test(
		"worker jobs: every instance of every set in exactly one job; merged = serial for any worker count",
		function()
			local run = valid({ perDrill = 5 })
			local inst = BotTune.trainInstances(run, 2)
			local sets: { BotParams.Set } = {
				{ ["Bot.ReadTemperature"] = 0.1 },
				{ ["Bot.SealMargin"] = -3 },
				{},
			}
			local serial = BotTune.serialEvalMany(fakeRunner)(sets, inst)
			for _, workers in { 1, 2, 3, 7, 40 } do
				local jobs = BotTune.jobs(#sets, #inst, workers)
				local covered: { [string]: number } = {}
				for _, j in jobs do
					for i = j.from, j.to do
						local key = `{j.set}:{i}`
						covered[key] = (covered[key] or 0) + 1
					end
				end
				for k = 1, #sets do
					for i = 1, #inst do
						expect.equal(covered[`{k}:{i}`], 1, `w {workers}: set {k} instance {i}`)
					end
				end
				local results = {}
				for i, j in jobs do
					results[i] = BotTune.evaluate(sets[j.set], BotTune.slice(inst, j.from, j.to), fakeRunner)
				end
				local merged = BotTune.merge(#sets, jobs, results)
				expect.equal(
					serde.encode("json", BotTune.encodeNumbers(merged)),
					serde.encode("json", BotTune.encodeNumbers(serial)),
					`w {workers}: merged = serial`
				)
			end
		end
	)

	test("resume: a JSON round trip after 3 generations = 6 uninterrupted", function()
		local run = valid({ generations = 6 })
		local a = BotTune.new(run)
		for _ = 1, 6 do
			BotTune.step(a, BotTune.serialEvalMany(fakeRunner))
		end
		local b = BotTune.new(run)
		for _ = 1, 3 do
			BotTune.step(b, BotTune.serialEvalMany(fakeRunner))
		end
		local json = serde.encode("json", BotTune.toData(b))
		local c = BotTune.fromData(serde.decode("json", json))
		for _ = 1, 3 do
			BotTune.step(c, BotTune.serialEvalMany(fakeRunner))
		end
		expect.equal(BotTune.hash(c), BotTune.hash(a), "run hash")
		expect.equal(BotParams.encode((c.champion :: any).set), BotParams.encode((a.champion :: any).set))
		expect.equal(c.es.generation, 6)
		-- and the hash isn't constant: another seed differs
		local d = BotTune.new(valid({ seed = 4 }))
		for _ = 1, 6 do
			BotTune.step(d, BotTune.serialEvalMany(fakeRunner))
		end
		expect.truthy(BotTune.hash(d) ~= BotTune.hash(a), "another seed, another hash")
	end)

	test(
		"real drills: empty set = defaults on the scored team; a tiny generation replays its hash",
		function()
			local run = valid({
				params = { "Bot.ReadTemperature", "Bot.SealMargin" },
				drills = { pinLine = 1, receive = 1 },
				perDrill = 1,
				lambda = 2,
				fps = { 60 },
				phases = 1,
			})
			local inst = BotTune.trainInstances(run, 1)
			local plain = BotTune.evaluate({}, inst)
			local layered = BotTune.evaluate(BotParams.defaults(), inst)
			expect.equal(
				serde.encode("json", BotTune.encodeNumbers(layered.scores)),
				serde.encode("json", BotTune.encodeNumbers(plain.scores))
			)
			expect.equal(plain.invariant, nil)
			local function once(): string
				local st = BotTune.new(run)
				BotTune.step(st, BotTune.serialEvalMany())
				return BotTune.hash(st)
			end
			expect.equal(once(), once(), "same run, same hash")
		end,
		{ slow = true }
	)

	-- T-108 part 4b: the full-match check -------------------------------------------------------------------------

	test("full match: run file block validated, defaults filled", function()
		local run = valid({ fullMatch = { every = 2, matches = 4, rallies = 10 } })
		local f = run.fullMatch :: BotTune.FullMatch
		expect.equal(f.every, 2)
		expect.equal(f.matches, 4)
		expect.equal(f.rallies, 10)
		expect.equal(f.heldOut, 4, "heldOut defaults to matches")
		expect.equal(valid().fullMatch, nil, "no block = no check")
		local bad: { { [string]: any } } = {
			{ fullMatch = 3 },
			{ fullMatch = { every = 0, matches = 4, rallies = 10 } },
			{ fullMatch = { every = 1, matches = 0, rallies = 10 } },
			{ fullMatch = { every = 1, matches = 2, rallies = 0 } },
			{ fullMatch = { every = 1, matches = 2, rallies = 201 } },
			{ fullMatch = { every = 1, matches = 2, rallies = 10, heldOut = -1 } },
			{ fullMatch = { every = 1.5, matches = 2, rallies = 10 } },
			{ fullMatch = { every = 1, matches = 2, rallies = 10, sets = 3 } },
			{ fullMatch = { matches = 2, rallies = 10 } },
		}
		for i, extra in bad do
			local r, why = BotTune.validate(baseRun(extra))
			expect.equal(r, nil, `bad fullMatch #{i} refused`)
			expect.truthy(type(why) == "string", `bad #{i} has a reason`)
		end
	end)

	test(
		"full match: instances deterministic, team alternates, new per check, held-out on another seed",
		function()
			local run =
				valid({ fullMatch = { every = 1, matches = 6, rallies = 7, heldOut = 3 }, fps = { 30, 60 } })
			local a = BotTune.matchInstances(run, 1)
			expect.equal(#a, 6)
			expect.equal(
				serde.encode("json", BotTune.encodeNumbers(a)),
				serde.encode("json", BotTune.encodeNumbers(BotTune.matchInstances(run, 1))),
				"deterministic"
			)
			local nA = 0
			for k, inst in a do
				expect.equal(inst.name, "match")
				expect.equal(inst.rallies, 7)
				expect.equal(inst.team, if k % 2 == 1 then "A" else "B")
				expect.equal(inst.fps, if k % 2 == 1 then 30 else 60, "fps cycles")
				nA += if inst.team == "A" then 1 else 0
			end
			expect.equal(nA, 3, "half the matches on each side")
			local b = BotTune.matchInstances(run, 2)
			expect.equal(b[1].index, 7, "check 2 starts after check 1's indices")
			local h = BotTune.matchInstances(run, 1, true)
			expect.equal(#h, 3)
			expect.truthy(h[1].seed ~= a[1].seed, "held-out seed differs")
			expect.truthy(
				a[1].seed ~= BotTune.trainInstances(run, 1)[1].seed,
				"matches don't share the drills' seed"
			)
		end
	)

	test("full match: team counts by the summarise rules (kill, dig, block, side-out, ace)", function()
		local function touch(team: string, kind: string, serve: boolean?): any
			return { ev = "touch", team = team, kind = kind, serve = serve, accepted = true }
		end
		local events: { any } = {
			-- 1: A serves, B receive / set / spike, A digs, A set / spike, B blocks it back, ball down on A: point B
			{ ev = "rally", serving = "A" },
			touch("A", "Spike", true),
			touch("B", "Receive"),
			touch("B", "Set"),
			touch("B", "Spike"),
			touch("A", "Receive"),
			touch("A", "Set"),
			touch("A", "Spike"),
			touch("B", "Block"),
			{ ev = "touch", team = "A", kind = "Receive", accepted = false }, -- a rejected touch doesn't count
			{ ev = "point", team = "B" },
			-- 2: B serves, A passes, A spikes, nobody touches: A kill + A side-out
			{ ev = "rally", serving = "B" },
			touch("B", "Spike", true),
			touch("A", "Receive"),
			touch("A", "Set"),
			touch("A", "Spike"),
			{ ev = "point", team = "A" },
			-- 3: A serves an ace
			{ ev = "rally", serving = "A" },
			touch("A", "Spike", true),
			{ ev = "point", team = "A" },
			-- 4: A serves, B spikes, A's Dive is the last touch (not a dig), point B
			{ ev = "rally", serving = "A" },
			touch("A", "Spike", true),
			touch("B", "Receive"),
			touch("B", "Spike"),
			touch("A", "Dive"),
			{ ev = "point", team = "B" },
		}
		local a = BotTune.teamCounts(events, "A")
		expect.equal(a.rallies, 4)
		expect.equal(a.points, 2)
		expect.equal(a.receiving, 1)
		expect.equal(a.sideOuts, 1)
		expect.equal(a.attacks, 2, "A's non-serve spikes")
		expect.equal(a.kills, 1, "rally 2 only (rally 1's spike was blocked back)")
		expect.equal(a.oppAttacks, 2)
		expect.equal(a.digs, 1, "rally 1's Receive; rally 4's last-touch Dive isn't one")
		local b = BotTune.teamCounts(events, "B")
		expect.equal(b.points, 2)
		expect.equal(b.receiving, 3)
		expect.equal(b.sideOuts, 2)
		expect.equal(b.attacks, 2)
		expect.equal(b.kills, 1, "rally 4 (rally 1's spike was dug)")
		expect.equal(b.digs, 0, "a Block isn't a dig")
	end)

	-- A fake match eval for the gate rows: the score is the fake drill score; SealMargin < -2 rejects a touch.
	local function fakeMany(sets: { BotParams.Set }, instances: { BotTune.Instance }): { BotTune.Eval }
		return BotTune.serialEvalMany(fakeRunner)(sets, instances)
	end

	test("full match: the check bans a failing champion and goes back to the last passed one", function()
		local run = valid({ fullMatch = { every = 2, matches = 4, rallies = 5 } })
		local st = BotTune.new(run)
		expect.equal(BotTune.fullCheck(st, 0, fakeMany), nil, "no champion, no check")
		local good = {
			set = { ["Bot.ReadTemperature"] = 0.3, ["Bot.SealMargin"] = 1.5 },
			fitness = 0.1,
			generation = 1,
		}
		st.champion = good
		local r1 = BotTune.fullCheck(st, 2, fakeMany) :: BotTune.CheckRecord
		expect.equal(r1.disqualify, nil)
		expect.equal(r1.gain.n, 4, "4 paired matches")
		expect.truthy(r1.gain.mean > 0, "the optimum beats the defaults")
		expect.equal(st.passed, good)
		expect.equal(BotTune.fullCheck(st, 4, fakeMany), nil, "the same champion isn't checked twice")
		expect.equal(#st.checks, 1)
		local bad = {
			set = { ["Bot.ReadTemperature"] = 0.3, ["Bot.SealMargin"] = -3 },
			fitness = 0.2,
			generation = 3,
		}
		st.champion = bad
		local r2 = BotTune.fullCheck(st, 4, fakeMany) :: BotTune.CheckRecord
		expect.truthy(
			r2.disqualify ~= nil and string.find(r2.disqualify, "rejected", 1, true) ~= nil,
			r2.disqualify
		)
		expect.equal(r2.rejects[1], 4)
		expect.equal(st.champion, good, "back to the last passed champion")
		expect.truthy(BotTune.banned(st, bad.set), "banned")
		expect.truthy(not BotTune.banned(st, good.set), "the passed one isn't")
		expect.equal(BotTune.matchInstances(run, 2)[1].index, 5, "check 2 met new matches")
	end)

	test("full match: step runs the check every K generations; a banned set never comes back", function()
		local run = valid({ generations = 6, fullMatch = { every = 2, matches = 2, rallies = 5 } })
		local st = BotTune.new(run)
		local ranAt: { number } = {}
		for _ = 1, 6 do
			local before = #st.checks
			local rec = BotTune.step(st, fakeMany)
			if #st.checks > before then
				table.insert(ranAt, rec.generation)
			end
		end
		for _, g in ranAt do
			expect.equal(g % 2, 0, `a check ran after generation {g}`)
		end
		expect.truthy(#ranAt >= 1, "at least one check")
		-- a search inside the rejecting region: every candidate rejects on drills too, so force a banned champion
		-- through the gate and check the step loop can't re-crown it
		local st2 =
			BotTune.new(valid({ generations = 4, fullMatch = { every = 1, matches = 2, rallies = 5 } }))
		local bad = { ["Bot.ReadTemperature"] = 0.2, ["Bot.SealMargin"] = -3 }
		st2.champion = { set = bad, fitness = 1e-9, generation = 0 }
		BotTune.fullCheck(st2, 0, fakeMany)
		expect.truthy(BotTune.banned(st2, bad))
		expect.equal(st2.champion, nil, "nothing passed yet")
		for _ = 1, 4 do
			BotTune.step(st2, fakeMany)
			local c = st2.champion
			if c then
				expect.truthy(BotParams.encode(c.set) ~= BotParams.encode(bad), "the banned set is back")
			end
		end
	end)

	test("full match: resume with checks = uninterrupted; checks change the hash", function()
		local run = valid({ generations = 6, fullMatch = { every = 2, matches = 2, rallies = 5 } })
		local a = BotTune.new(run)
		for _ = 1, 6 do
			BotTune.step(a, fakeMany)
		end
		local b = BotTune.new(run)
		for _ = 1, 3 do
			BotTune.step(b, fakeMany)
		end
		local c = BotTune.fromData(serde.decode("json", serde.encode("json", BotTune.toData(b))))
		for _ = 1, 3 do
			BotTune.step(c, fakeMany)
		end
		expect.equal(BotTune.hash(c), BotTune.hash(a), "run hash")
		expect.equal(#c.checks, #a.checks)
		local plain = BotTune.new(valid({ generations = 6 }))
		for _ = 1, 6 do
			BotTune.step(plain, fakeMany)
		end
		expect.truthy(#a.checks > 0)
		expect.truthy(BotTune.hash(plain) ~= BotTune.hash(a), "the checks are in the hash")
	end)

	test(
		"real full match: empty set = defaults on the team; team counts add up to MatchRecord.summarise",
		function()
			local run =
				valid({ fps = { 60 }, phases = 1, fullMatch = { every = 1, matches = 2, rallies = 3 } })
			local inst = BotTune.matchInstances(run, 1)[2] -- team B
			local r1, c1, events = BotTune.playMatch(inst, {})
			local r2, c2 = BotTune.playMatch(inst, BotParams.defaults())
			expect.equal(r2.score, r1.score)
			expect.equal(BotParams.encode(c2 :: any), BotParams.encode(c1 :: any))
			local sum = MatchRecord.summarise({ events }).counts
			local a, b = BotTune.teamCounts(events, "A"), BotTune.teamCounts(events, "B")
			expect.equal(a.rallies, sum.rallies or 0)
			expect.equal(b.rallies, sum.rallies or 0)
			expect.equal(a.points + b.points, sum.rallies or 0)
			expect.equal(a.sideOuts + b.sideOuts, sum.sideOuts or 0)
			expect.equal(a.attacks + b.attacks, sum.attacks or 0)
			expect.equal(a.kills + b.kills, sum.kills or 0)
			expect.equal(a.digs + b.digs, sum.digs or 0)
			expect.equal(a.oppAttacks, b.attacks)
			-- through evaluate (the worker path): counts land on the instance
			local e = BotTune.evaluate({}, { inst })
			expect.equal(BotParams.encode((e.counts :: any)[1]), BotParams.encode(c1 :: any))
			expect.equal(e.scores[1], r1.score)
		end,
		{ slow = true }
	)
end
