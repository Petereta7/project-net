--!strict
-- T-108 part 4: the tuner's core (tests/BotTune.luau).
--   * the run file is validated (unknown keys, non-params incl. the excluded fairness / physics numbers and Zone*, > 12
--     params, duplicates, unknown drills, bad weights / fps / phases) and filled with its defaults;
--   * instances are deterministic, new each generation, the same for every candidate in one, and the held-out ones are
--     another seed; conditions cycle fps x clock phase; latency on unless the run says off;
--   * the disqualify rules: an invariant failure, more rejected touches than the defaults on the same instances
--     (+ tolerance), or more reachable misses on evidence (R-103: a one-sided exact sign test at missAlpha; the hand
--     rows (4, 0) / (9, 1) / (8, 2) / (15, 5) / (0, 0), and 2000 equal Poisson(5) pairs ban <= 5 %). Mutations (checked
--     by hand, STATUS): disqualify returning nil for the miss rule fails the "more misses" row; the old `c > d` rule
--     fails the Poisson row;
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
--   * R-102, the validation set: the run file's validate / validateEvery; on a null runner (no real gain, +-1 noise
--     with p 0.3) on the pilot shape the old max-training champion shows >= 0.2 while the validated champion is within
--     2 SE of 0 and the held-out verdict is "no"; validation instances are deterministic, on their own seed, the same
--     every validation, the defaults played once; a resume mid-pool = uninterrupted. Mutation (by hand, STATUS): the
--     champion back to the max training fitness -> the null-runner row fails.
--   * part 5, the league: the run file's league block (needs fullMatch; refusals, defaults); archive entries validated,
--     the snapshot sorted / own id dropped / a duplicate refused; the sample is deterministic, without replacement and
--     skips excluded sets; opponents = the current champion + the sample, every opponent meets the same seeds; the
--     opponent's params go on the other team (empty = no layer); a trick that only beats the defaults passes without
--     the league and is banned with it, a real gain passes with per-opponent win rates; resume = uninterrupted, the
--     league in the hash; (slow) a real match vs an empty opponent = the plain match, an archived opponent changes it.
--     Mutations (by hand, STATUS): the pooled-CI rule removed -> the trick row fails; the opponent dropped from
--     matchTeamParams -> the team-params row and the slow row fail.

local serde = require("@lune/serde")
local BotParams = require("./BotParams")
local BotTune = require("./BotTune")
local Drills = require("./Drills")
local MatchRecord = require("./MatchRecord")
local MatchLog = require("../src/shared/MatchLog")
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
		expect.equal(run.missAlpha, 0.05)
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
			{ { missTolerance = 0 }, "replaced by missAlpha" },
			{ { missAlpha = 0 }, "missAlpha" },
			{ { missAlpha = 0.6 }, "missAlpha" },
			{ { missAlpha = "x" }, "missAlpha" },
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

	test("R-103 misses sign test: hand rows, large n, equal Poisson(5) pairs ban <= 5 %", function()
		-- (c, d) -> p, banned at 0.05 (checked by hand: sums of C(n, k) / 2^n)
		local rows: { { number } } = {
			{ 4, 0, 1 / 16, 0 },
			{ 9, 1, 11 / 1024, 1 },
			{ 8, 2, 56 / 1024, 0 },
			{ 15, 5, 21700 / 1048576, 1 },
			{ 0, 0, 1, 0 },
			{ 3, 3, 42 / 64, 0 },
		}
		for _, r in rows do
			local c, d = r[1], r[2]
			expect.near(BotTune.missesP(c, d), r[3], 1e-12, `p({c}, {d})`)
			expect.equal(BotTune.missesWorse(c, d, 0.05), r[4] == 1, `banned({c}, {d})`)
		end
		-- n = 2000: no underflow; 1000 vs 1000 -> just over 1/2; 1100 vs 900 -> tiny but > 0
		local pEq = BotTune.missesP(1000, 1000)
		expect.truthy(pEq > 0.5 and pEq < 0.52, `p(1000, 1000) = {pEq}`)
		local pFar = BotTune.missesP(1100, 900)
		expect.truthy(pFar > 0 and pFar < 1e-5, `p(1100, 900) = {pFar}`)
		-- 2000 draws of equally good teams (Poisson(5) each, a seeded LCG): the ban rate stays at the level
		local x = 12345
		local function u(): number
			x = (1664525 * x + 1013904223) % 4294967296
			return (x + 0.5) / 4294967296
		end
		local function poisson(lambda: number): number
			local l, k, p = math.exp(-lambda), 0, 1
			repeat
				k += 1
				p *= u()
			until p <= l
			return k - 1
		end
		local bans, oldBans = 0, 0
		for _ = 1, 2000 do
			local c, d = poisson(5), poisson(5)
			if BotTune.missesWorse(c, d, 0.05) then
				bans += 1
			end
			if c > d then
				oldBans += 1
			end
		end
		expect.truthy(bans / 2000 <= 0.05, `sign-test ban rate {bans / 2000}`)
		expect.truthy(oldBans / 2000 > 0.3, `the old c > d rule bans {oldBans / 2000} (the R-103 problem)`)
	end)

	test(
		"disqualify: invariant, more rejects / reachable misses (sign test) than the defaults; equal passes",
		function()
			local run = valid()
			local base: BotTune.Eval = { scores = {}, rejects = 0, misses = 2 }
			local function e(rejects: number, misses: number, inv: string?): BotTune.Eval
				return { scores = {}, rejects = rejects, misses = misses, invariant = inv }
			end
			expect.equal(BotTune.disqualify(e(0, 2), base, run), nil, "equal")
			expect.equal(BotTune.disqualify(e(0, 6), base, run), nil, "6 vs 2: p 0.145, no evidence")
			expect.truthy(
				string.find(BotTune.disqualify(e(0, 12), base, run) or "", "misses", 1, true),
				"12 vs 2: p 0.0065, banned"
			)
			expect.equal(
				BotTune.disqualify(e(0, 12), base, valid({ missAlpha = 0.005 })),
				nil,
				"the run's missAlpha is the level"
			)
			expect.truthy(
				string.find(BotTune.disqualify(e(1, 0), base, run) or "", "rejected", 1, true),
				"a reject"
			)
			expect.truthy(
				string.find(BotTune.disqualify(e(0, 0, "x"), base, run) or "", "invariant", 1, true)
			)
			-- evaluate turns a drill error into `invariant` and stops
			local played = 0
			local ev = BotTune.evaluate({}, BotTune.trainInstances(run, 1), function(inst, set)
				played += 1
				if played == 2 then
					error("MatchSim violation: test")
				end
				return fakeRunner(inst, set)
			end)
			expect.truthy(
				ev.invariant and string.find(ev.invariant, "violation", 1, true),
				"invariant caught"
			)
			expect.equal(played, 2, "stopped at the error")
			-- stats counted from the results
			local ev2 =
				BotTune.evaluate({ ["Bot.SealMargin"] = -3 }, BotTune.trainInstances(run, 1), fakeRunner)
			expect.equal(ev2.rejects, 8)
		end
	)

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

	-- R-102: the champion on a fixed validation set ---------------------------------------------------------------

	-- A null runner: every set's true score is the defaults' (0 / 1 by instance); a non-empty set's score flips with
	-- p 0.3, seeded per (set, instance). So every paired diff is -1 / 0 / +1 with mean 0: there is no real gain.
	local function unitHash(s: string): number
		-- FNV-1a's high bits barely move with the last characters; its low bits do
		return ((tonumber(MatchLog.hash(s), 16) :: number) % 10007) / 10007
	end
	local function nullRunner(inst: BotTune.Instance, set: BotParams.Set): Drills.Result
		local b = if unitHash(`base {inst.name} {inst.seed} {inst.index}`) < 0.5 then 1 else 0
		local score = b
		if
			next(set) ~= nil
			and unitHash(`{BotParams.encode(set)} {inst.name} {inst.seed} {inst.index}`) < 0.3
		then
			score = 1 - b
		end
		return ({ outcome = "dug", score = score, hash = "", events = {}, stats = {} } :: any) :: Drills.Result
	end
	local PILOT = {
		params = { "Bot.ReadTemperature", "Bot.MinBlockValue", "Bot.ReadSpreadTc" },
		drills = { pinLine = 1, pinCross = 1 },
		perDrill = 6,
		heldOut = 20,
		generations = 8,
	}

	test(
		"R-102 run file: validate defaults to 2 x perDrill, validateEvery to 2; bad values refused",
		function()
			local run = valid()
			expect.equal(run.validate, 8)
			expect.equal(run.validateEvery, 2)
			expect.equal(valid({ validate = 3, validateEvery = 1 }).validate, 3)
			for _, extra in
				{ { validate = 0 }, { validate = 2.5 }, { validateEvery = 0 }, { validateEvery = "2" } }
			do
				local r, why = BotTune.validate(baseRun(extra :: any))
				expect.equal(r, nil, `refused {BotParams.encode(extra :: any)}`)
				expect.truthy(type(why) == "string")
			end
		end
	)

	test(
		"R-102 null runner (pilot shape): the old max-training champion shows a fake gain; the validated one doesn't",
		function()
			local run = valid(PILOT)
			local st = BotTune.new(run)
			expect.equal(st.es.lambda, 7, "the pilot's lambda")
			local many = BotTune.serialEvalMany(nullRunner)
			local oldRule = -math.huge -- the 4a rule: the max training fitness over every candidate of every generation
			for _ = 1, run.generations do
				local rec = BotTune.step(st, many)
				oldRule = math.max(oldRule, rec.best)
			end
			-- documented bias row: on noise alone the old rule's champion "gains" >= 0.2 (R-102: ~+0.36 on average)
			expect.truthy(oldRule >= 0.2, `old rule champion training fitness {oldRule}`)
			local champ = st.champion :: BotTune.Champion
			expect.truthy(champ ~= nil, "a champion")
			expect.equal(#st.pool, 0, "the last generation validated the pool")
			-- every generation added its best + the mean; all validated (distinct sets)
			expect.equal(#st.validated, 2 * run.generations)
			-- the champion = the best validation fitness of the validated sets
			local bestVal = -math.huge
			for _, v in st.validated do
				bestVal = math.max(bestVal, v.fitness)
			end
			expect.equal(champ.fitness, bestVal)
			-- its validation fitness is within 2 SE of 0 (the SE of its own validation diffs)
			local vinst = BotTune.validationInstances(run)
			local ev = many({ champ.set, {} }, vinst)
			expect.near(BotTune.fitness(ev[1], ev[2], vinst, run), champ.fitness, 1e-12)
			local v = BotTune.heldOut(run, ev[1], ev[2], vinst)
			local se = (v.hi - v.lo) / (2 * 1.96)
			expect.truthy(
				math.abs(champ.fitness) <= 2 * se,
				`validation fitness {champ.fitness} vs 2 SE {2 * se} (old rule {oldRule})`
			)
			expect.truthy(champ.fitness < oldRule, "below the old rule's noise winner")
			-- and the held-out verdict is "no"
			local hinst = BotTune.heldOutInstances(run)
			local hev = many({ champ.set, {} }, hinst)
			local h = BotTune.heldOut(run, hev[1], hev[2], hinst)
			expect.equal(h.excludes0, false, `held-out {h.overall} [{h.lo}, {h.hi}]`)
			-- not one lucky seed: over seeds 1..10 the validated champion's mean is well under the old rule's, and the
			-- held-out gain averages ~0 (the validated max of ~16 sets on one set still leans high: STATUS R-102)
			local sumOld, sumVal, sumHeld = 0, 0, 0
			for seed = 1, 10 do
				local r = valid({
					params = PILOT.params,
					drills = PILOT.drills,
					perDrill = 6,
					heldOut = 20,
					generations = 8,
					seed = seed,
				})
				local s2 = BotTune.new(r)
				local o = -math.huge
				for _ = 1, r.generations do
					o = math.max(o, BotTune.step(s2, many).best)
				end
				local c = s2.champion :: BotTune.Champion
				local hi = BotTune.heldOutInstances(r)
				local e2 = many({ c.set, {} }, hi)
				sumOld += o
				sumVal += c.fitness
				sumHeld += BotTune.heldOut(r, e2[1], e2[2], hi).overall
			end
			expect.truthy(sumVal / 10 < sumOld / 10 - 0.1, `validated {sumVal / 10} vs old {sumOld / 10}`)
			expect.truthy(math.abs(sumHeld / 10) < 0.05, `held-out mean {sumHeld / 10}`)
		end
	)

	test(
		"R-102 validation instances: deterministic, disjoint from training / held-out / matches, the same every validation",
		function()
			local run = valid({
				generations = 6,
				validateEvery = 2,
				fullMatch = { every = 3, matches = 2, rallies = 5 },
			})
			local v = BotTune.validationInstances(run)
			expect.equal(#v, 2 * run.validate, "validate per drill name")
			expect.equal(
				serde.encode("json", BotTune.encodeNumbers(v)),
				serde.encode("json", BotTune.encodeNumbers(BotTune.validationInstances(run))),
				"same twice"
			)
			local vSeed = run.seed + BotTune.VALIDATION_SALT
			local others: { BotTune.Instance } = {}
			for g = 1, 6 do
				table.move(BotTune.trainInstances(run, g), 1, 2 * run.perDrill, #others + 1, others)
			end
			table.move(BotTune.heldOutInstances(run), 1, 2 * run.heldOut, #others + 1, others)
			table.move(BotTune.matchInstances(run, 1), 1, 2, #others + 1, others)
			table.move(BotTune.matchInstances(run, 1, true), 1, 2, #others + 1, others)
			for _, i in v do
				expect.equal(i.seed, vSeed)
			end
			for _, o in others do
				expect.truthy(o.seed ~= vSeed, `{o.name} #{o.index} shares the validation seed`)
			end
			-- a run: every validation call gets exactly this list; the defaults play it once
			local calls, baseCalls = 0, 0
			local want = serde.encode("json", BotTune.encodeNumbers(v))
			local spy: BotTune.EvalMany = function(sets, instances)
				if instances[1] and instances[1].seed == vSeed then
					calls += 1
					expect.equal(
						serde.encode("json", BotTune.encodeNumbers(instances)),
						want,
						"the same instances"
					)
					if next(sets[#sets]) == nil then
						baseCalls += 1
					end
				end
				return BotTune.serialEvalMany(fakeRunner)(sets, instances)
			end
			local st = BotTune.new(run)
			for _ = 1, 6 do
				local rec = BotTune.step(st, spy)
				expect.equal(
					(rec.validated or 0) > 0,
					rec.generation % 2 == 0,
					`gen {rec.generation} validated`
				)
			end
			expect.equal(calls, 3, "validated after gens 2, 4, 6")
			expect.equal(baseCalls, 1, "the defaults' validation eval is played once")
		end
	)

	test("R-102 resume mid-pool (after generation 1 of validateEvery 2) = uninterrupted", function()
		local run = valid({ generations = 5, validateEvery = 2 })
		local a = BotTune.new(run)
		for _ = 1, 5 do
			BotTune.step(a, BotTune.serialEvalMany(fakeRunner))
		end
		local b = BotTune.new(run)
		BotTune.step(b, BotTune.serialEvalMany(fakeRunner))
		expect.truthy(#b.pool >= 1, "a pool waits after generation 1")
		expect.equal(b.champion, nil, "no champion before the first validation")
		local c = BotTune.fromData(serde.decode("json", serde.encode("json", BotTune.toData(b))))
		expect.equal(BotTune.hash(c), BotTune.hash(b), "the pool survives the round trip")
		for _ = 1, 4 do
			BotTune.step(c, BotTune.serialEvalMany(fakeRunner))
		end
		expect.equal(BotTune.hash(c), BotTune.hash(a), "run hash")
		expect.equal(BotParams.encode((c.champion :: any).set), BotParams.encode((a.champion :: any).set))
		expect.equal((c.champion :: any).fitness, (a.champion :: any).fitness)
		-- and the validation state is in the hash
		local d = BotTune.fromData(serde.decode("json", serde.encode("json", BotTune.toData(a))))
		d.validated[1].fitness += 1e-9
		expect.truthy(BotTune.hash(d) ~= BotTune.hash(a), "validated records change the hash")
	end)
	test(
		"Q-052: the guard disqualifies, is counted per generation and is named in the report line",
		function()
			local run = valid({ generations = 4, sigma = 0.3, validateEvery = 2 })
			-- no guard: NOT RUN, no counts
			local none = BotTune.new(run)
			local r0 = BotTune.step(none, BotTune.serialEvalMany(fakeRunner))
			expect.equal(r0.guarded, nil)
			expect.truthy(
				string.find(BotTune.guardLine(none), "NOT RUN", 1, true) ~= nil,
				BotTune.guardLine(none)
			)
			-- a guard that bans ReadTemperature > 0.2 (like a param that makes the defence read hidden state)
			-- and marks SealMargin > 1.5 vacuous (counted, not disqualified)
			local guard = function(set: BotParams.Set): (string?, boolean?)
				local t = set["Bot.ReadTemperature"]
				local m = set["Bot.SealMargin"] or 1
				return if t and t > 0.2 then BotTune.GUARD_PREFIX .. `variant 3 moved at {t}` else nil,
					m > 1.5
			end
			local st = BotTune.new(run)
			local calls, outs, vac = 0, 0, 0
			for _ = 1, run.generations do
				local rec = BotTune.step(st, BotTune.serialEvalMany(fakeRunner), guard)
				expect.truthy(rec.guarded ~= nil and (rec.guarded :: number) >= 0, "counted")
				calls += rec.guarded :: number
				outs += rec.guardFailed :: number
				vac += rec.guardVacuous :: number
				expect.truthy(
					(rec.guardFailed :: number) <= rec.disqualified + (rec.validated or 0),
					"a guard out is an out"
				)
			end
			expect.truthy(calls > 0 and outs > 0, `calls {calls} outs {outs}`)
			local champ = st.champion :: any
			expect.truthy(
				champ == nil or (champ.set["Bot.ReadTemperature"] or 0) <= 0.2,
				"a guarded-out set is never champion"
			)
			local line = BotTune.guardLine(st)
			expect.truthy(string.find(line, `FAIL ({outs} of {calls} candidates`, 1, true) ~= nil, line)
			expect.truthy(string.find(line, "variant 3 moved", 1, true) ~= nil, line)
			expect.truthy(vac > 0 and string.find(line, `; {vac} vacuous`, 1, true) ~= nil, `{vac}: {line}`)
			-- a guard that passes everything: PASS (n)
			local ok = BotTune.new(run)
			local n = 0
			for _ = 1, 2 do
				n += BotTune.step(ok, BotTune.serialEvalMany(fakeRunner), function()
					return nil
				end).guarded :: number
			end
			expect.equal(BotTune.guardLine(ok), `visible-state (anti-oracle) guard: PASS ({n} candidates)`)
			-- a resumed old state (generations without the guard) reads PARTIAL
			BotTune.step(none, BotTune.serialEvalMany(fakeRunner), function()
				return nil
			end)
			expect.truthy(
				string.find(BotTune.guardLine(none), "PARTIAL", 1, true) ~= nil,
				BotTune.guardLine(none)
			)
			-- counts survive the state round trip
			local back = BotTune.fromData(serde.decode("json", serde.encode("json", BotTune.toData(st))))
			expect.equal(BotTune.guardLine(back), line)
		end
	)

	test(
		"A-089: a champion the guard found vacuous in every scene is not a candidate for adoption",
		function()
			local run = valid({ generations = 2, sigma = 0.3, validateEvery = 1 })
			local good: BotTune.HeldOut = {
				perDrill = {},
				overall = 0.05,
				lo = 0.01,
				hi = 0.09,
				excludes0 = true,
				champion = 1,
				defaults = 0.95,
			}
			-- every set vacuous (a guard that passes but reports vacuous): the champion carries the flag
			local st = BotTune.new(run)
			for _ = 1, run.generations do
				BotTune.step(st, BotTune.serialEvalMany(fakeRunner), function()
					return nil, true
				end)
			end
			local champ = st.champion :: BotTune.Champion
			expect.truthy(champ ~= nil, "a champion")
			expect.equal(champ.guardVacuous, true)
			for _, v in st.validated do
				expect.equal(v.guardVacuous, true)
			end
			-- whatever its held-out verdict
			expect.equal(BotTune.adoption(champ, good), BotTune.ADOPTION_VACUOUS)
			expect.equal(BotTune.adoption(champ, nil), BotTune.ADOPTION_VACUOUS)
			-- the flag survives the state round trip (a resumed run reports the same adoption)
			local back = BotTune.fromData(serde.decode("json", serde.encode("json", BotTune.toData(st))))
			expect.equal(BotTune.adoption(back.champion :: BotTune.Champion, good), BotTune.ADOPTION_VACUOUS)
			-- controls: the same run with a non-vacuous guard (or none) gives a champion the held-out verdict decides
			local notVacuous: BotTune.Guard = function()
				return nil, false
			end
			for _, case in { { guard = notVacuous }, { guard = nil :: BotTune.Guard? } } do
				local ok = BotTune.new(run)
				for _ = 1, run.generations do
					BotTune.step(ok, BotTune.serialEvalMany(fakeRunner), case.guard)
				end
				local c = ok.champion :: BotTune.Champion
				expect.equal(c.guardVacuous, nil)
				expect.equal(BotTune.adoption(c, good), "a candidate (an Architect / human decision)")
				expect.equal(BotTune.adoption(c, nil), "not a candidate")
				local zero = table.clone(good)
				zero.excludes0, zero.lo = false, -0.01
				expect.equal(BotTune.adoption(c, zero), "not a candidate")
				local dq = table.clone(good)
				dq.disqualify = "more rejects"
				expect.equal(BotTune.adoption(c, dq), "not a candidate")
			end
		end
	)

	-- Part 5: the league -------------------------------------------------------------------------------------------

	local function leagueRun(extra: { [string]: any }?): BotTune.RunFile
		local r: { [string]: any } = {
			generations = 4,
			fullMatch = { every = 1, matches = 4, rallies = 5 },
			league = { sample = 2, matches = 3 },
		}
		for k, v in extra or {} do
			r[k] = v
		end
		return valid(r)
	end
	local GOOD = { ["Bot.ReadTemperature"] = 0.3, ["Bot.SealMargin"] = 1.5 }
	local TRICK = { ["Bot.ReadTemperature"] = 0.3, ["Bot.SealMargin"] = 2.8 }
	local ARCHIVE: { BotTune.LeagueEntry } = {
		{ id = "zeta", set = { ["Bot.ReadTemperature"] = 0.2, ["Bot.SealMargin"] = 0.5 } },
		{ id = "alpha", set = { ["Bot.ReadTemperature"] = 0.25, ["Bot.SealMargin"] = 1.2 } },
		{ id = "mid", set = { ["Bot.ReadTemperature"] = 0.1, ["Bot.SealMargin"] = 2 } },
	}
	-- A league-aware fake match: the fake drill score, plus a "trick" (SealMargin > 2.5) that gains 0.3 against the
	-- defaults but loses 0.6 against any non-empty opponent: it only beats the defaults.
	local function leagueRunner(inst: BotTune.Instance, set: BotParams.Set): Drills.Result
		local r = fakeRunner(inst, set) :: any
		local m = set["Bot.SealMargin"] or 1
		if m > 2.5 and r.outcome ~= "void" then
			local vsLeague = inst.opponent ~= nil and next(inst.opponent) ~= nil
			r.score += if vsLeague then -0.6 else 0.3
		end
		return r :: Drills.Result
	end
	local leagueMany = BotTune.serialEvalMany(leagueRunner)

	test("league: run file refusals and defaults", function()
		local run = leagueRun({ league = {} })
		local l = run.league :: BotTune.League
		expect.equal(l.sample, 3, "default sample")
		expect.equal(l.matches, 4, "default matches = fullMatch.matches")
		expect.equal(valid().league, nil, "no league by default")
		local bad: { { any } } = {
			{ { league = { sample = 1 } }, "needs fullMatch" },
			{
				{ fullMatch = { every = 1, matches = 2, rallies = 3 }, league = { sample = -1 } },
				"league.sample",
			},
			{
				{ fullMatch = { every = 1, matches = 2, rallies = 3 }, league = { sample = 17 } },
				"league.sample",
			},
			{
				{ fullMatch = { every = 1, matches = 2, rallies = 3 }, league = { matches = 0 } },
				"league.matches",
			},
			{ { fullMatch = { every = 1, matches = 2, rallies = 3 }, league = { x = 1 } }, "unknown key" },
			{ { fullMatch = { every = 1, matches = 2, rallies = 3 }, league = 3 }, "must be an object" },
		}
		for _, case in bad do
			local run2, why = BotTune.validate(baseRun(case[1]))
			expect.equal(run2, nil, case[2])
			expect.truthy(string.find(why or "", case[2], 1, true) ~= nil, `{case[2]}: got {tostring(why)}`)
		end
	end)

	test(
		"league: archive entries validated; the snapshot is sorted, drops the run's own id, refuses a duplicate",
		function()
			local e, why = BotTune.leagueEntry({ id = "pilot-1", params = GOOD })
			expect.equal(why, nil)
			expect.equal((e :: BotTune.LeagueEntry).id, "pilot-1")
			expect.equal(BotParams.encode((e :: BotTune.LeagueEntry).set), BotParams.encode(GOOD))
			for _, case in
				{
					{ { id = "a b", params = GOOD }, "id" },
					{ { id = 7, params = GOOD }, "id" },
					{ { id = "x", params = { ["Bot.SealMargin"] = 9 } }, "outside" },
					{ { id = "x", params = { ["Zone.Duration"] = 1 } }, "not a bot param" },
					{ 3, "not an object" },
				}
			do
				local e2, why2 = BotTune.leagueEntry(case[1])
				expect.equal(e2, nil, case[2])
				expect.truthy(
					string.find(why2 or "", case[2], 1, true) ~= nil,
					`{case[2]}: got {tostring(why2)}`
				)
			end
			local snap = BotTune.leagueSnapshot(ARCHIVE, "mid")
			expect.equal(#snap, 2)
			expect.equal(snap[1].id, "alpha")
			expect.equal(snap[2].id, "zeta")
			expect.truthy(
				not pcall(BotTune.leagueSnapshot, { ARCHIVE[1], ARCHIVE[1] }, "t"),
				"a duplicate id"
			)
			local st = BotTune.new(leagueRun(), ARCHIVE)
			expect.equal(#st.league, 3, "the snapshot is in the state")
			expect.equal(#BotTune.new(valid(), ARCHIVE).league, 0, "no league in the run, no snapshot")
		end
	)

	test(
		"league: the sample is deterministic, without replacement, skips excluded sets, changes by check",
		function()
			local archive: { BotTune.LeagueEntry } = {}
			for i = 1, 8 do
				table.insert(archive, {
					id = `c{i}`,
					set = { ["Bot.ReadTemperature"] = i / 20, ["Bot.SealMargin"] = 0 },
				})
			end
			local st = BotTune.new(leagueRun({ league = { sample = 3, matches = 2 } }), archive)
			local seen: { [string]: boolean } = {}
			local differs = false
			local first = BotTune.leagueSample(st, 1, {})
			for check = 1, 10 do
				local a = BotTune.leagueSample(st, check, {})
				local b = BotTune.leagueSample(st, check, {})
				expect.equal(#a, 3)
				local ids: { [string]: boolean } = {}
				for k, e in a do
					expect.equal(e.id, b[k].id, "deterministic")
					expect.truthy(not ids[e.id], "without replacement")
					ids[e.id] = true
					seen[e.id] = true
					if e.id ~= first[k].id then
						differs = true
					end
				end
			end
			expect.truthy(differs, "the sample changes between checks")
			local n = 0
			for _ in seen do
				n += 1
			end
			expect.truthy(n >= 6, `10 checks reach most of the archive ({n} of 8)`)
			local skip = BotParams.encode(archive[2].set)
			for check = 1, 10 do
				for _, e in BotTune.leagueSample(st, check, { skip }) do
					expect.truthy(e.id ~= "c2", "an excluded set is never drawn")
				end
			end
			local small =
				BotTune.new(leagueRun({ league = { sample = 5, matches = 2 } }), { archive[1], archive[2] })
			expect.equal(#BotTune.leagueSample(small, 1, {}), 2, "at most the archive")
		end
	)

	test(
		"league: opponents = the current champion + the sample; instances share seeds across opponents",
		function()
			local run = leagueRun()
			local st = BotTune.new(run, ARCHIVE)
			local champ = { set = GOOD, fitness = 0.1, generation = 2 }
			local opp = BotTune.leagueOpponents(st, 1, champ)
			expect.equal(#opp, 2, "no passed champion yet: the sample only")
			st.passed = { set = ARCHIVE[1].set, fitness = 0.05, generation = 1 }
			opp = BotTune.leagueOpponents(st, 1, champ)
			expect.equal(opp[1].id, "current (gen 1)")
			for k = 2, #opp do
				expect.truthy(opp[k].id ~= "zeta", "the current champion's set isn't drawn again")
			end
			st.passed = champ
			expect.truthy(
				BotTune.leagueOpponents(st, 1, champ)[1].id ~= "current (gen 2)",
				"a champion never plays itself"
			)
			local inst = BotTune.leagueInstances(run, 2, { ARCHIVE[1], ARCHIVE[2] })
			expect.equal(#inst, 6, "3 matches per opponent")
			for k = 1, 3 do
				local a, b = inst[k], inst[k + 3]
				expect.equal(a.index, b.index, "the same seeds per opponent")
				expect.equal(a.index, 3 + k, "check 2 meets new matches")
				expect.equal(a.fps, b.fps)
				expect.equal(a.team, if a.index % 2 == 1 then "A" else "B")
				expect.equal(a.opponentId, "zeta")
				expect.equal(b.opponentId, "alpha")
				expect.equal(BotParams.encode(a.opponent :: any), BotParams.encode(ARCHIVE[1].set))
				expect.equal(a.rallies, 5)
			end
			local held = BotTune.leagueInstances(run, 1, { ARCHIVE[1] }, true)
			expect.equal(#held, 4, "fullMatch.heldOut (= matches) per opponent")
			expect.truthy(held[1].seed ~= inst[1].seed, "held-out league matches use another seed")
			expect.truthy(
				inst[1].seed ~= BotTune.matchInstances(run, 1)[1].seed,
				"league seeds != check seeds"
			)
		end
	)

	test("league: opponent params go on the other team; an empty opponent = no layer", function()
		expect.equal(BotTune.matchTeamParams("A", {}, nil), nil)
		expect.equal(
			BotTune.matchTeamParams("B", {}, {}),
			nil,
			"defaults vs defaults: no layer (bit-identical)"
		)
		local tp = BotTune.matchTeamParams("A", GOOD, TRICK) :: any
		expect.equal(BotParams.encode(tp.A), BotParams.encode(GOOD))
		expect.equal(BotParams.encode(tp.B), BotParams.encode(TRICK))
		local tp2 = BotTune.matchTeamParams("B", {}, TRICK) :: any
		expect.equal(tp2.B, nil)
		expect.equal(BotParams.encode(tp2.A), BotParams.encode(TRICK))
	end)

	test(
		"league: a trick that only beats the defaults is banned; a real gain passes with win rates per opponent",
		function()
			local run = leagueRun()
			-- control: without the league the trick passes the vs-defaults check
			local plain = BotTune.new(valid({ fullMatch = { every = 1, matches = 4, rallies = 5 } }))
			plain.champion = { set = TRICK, fitness = 0.3, generation = 1 }
			local r0 = BotTune.fullCheck(plain, 1, leagueMany) :: BotTune.CheckRecord
			expect.equal(r0.disqualify, nil, "the defaults alone can't see the trick")
			expect.truthy(r0.gain.mean > 0)
			-- with the league: banned on the pooled paired gain, back to nothing
			local st = BotTune.new(run, ARCHIVE)
			st.champion = { set = TRICK, fitness = 0.3, generation = 1 }
			local r1 = BotTune.fullCheck(st, 1, leagueMany) :: BotTune.CheckRecord
			expect.truthy(
				r1.disqualify ~= nil
					and string.sub(r1.disqualify, 1, #BotTune.LEAGUE_PREFIX) == BotTune.LEAGUE_PREFIX,
				r1.disqualify
			)
			expect.truthy(
				string.find(r1.disqualify or "", "worse on evidence", 1, true) ~= nil,
				r1.disqualify
			)
			expect.equal(st.champion, nil)
			expect.truthy(BotTune.banned(st, TRICK))
			local league = r1.league :: { BotTune.LeagueRecord }
			expect.equal(#league, 2)
			for _, rec in league do
				expect.equal(rec.n, 3)
				expect.truthy(rec.gain.hi < 0, `vs {rec.id}`)
			end
			-- a real gain: passes, records win rates, then plays as the current champion
			local good = { set = GOOD, fitness = 0.2, generation = 2 }
			st.champion = good
			local r2 = BotTune.fullCheck(st, 2, leagueMany) :: BotTune.CheckRecord
			expect.equal(r2.disqualify, nil)
			expect.equal(st.passed, good)
			local total = 0
			for _, rec in r2.league :: { BotTune.LeagueRecord } do
				total += rec.n
				expect.truthy(rec.gain.mean > 0, `vs {rec.id}`)
				expect.truthy(rec.winRate >= 0 and rec.winRate <= 100)
				expect.truthy(rec.baseWinRate >= 0 and rec.baseWinRate <= 100)
			end
			expect.truthy(total >= 4, "the void matches aren't samples, the rest are")
			expect.equal((r2.leagueGain :: any).n, total, "pooled over every league match")
			local next = {
				set = { ["Bot.ReadTemperature"] = 0.29, ["Bot.SealMargin"] = 1.5 },
				fitness = 0.25,
				generation = 3,
			}
			st.champion = next
			local r3 = BotTune.fullCheck(st, 3, leagueMany) :: BotTune.CheckRecord
			expect.equal((r3.league :: any)[1].id, "current (gen 2)", "the current champion is an opponent")
			-- a trick that also rejects: the plain disqualify rules run on league matches too (prefixed)
			local rej = BotTune.leagueDisqualify(
				{ scores = { 0.5 }, rejects = 2, misses = 0 },
				{ scores = { 0.5 }, rejects = 0, misses = 0 },
				run,
				nil
			)
			expect.truthy(rej ~= nil and string.find(rej, "league: rejected", 1, true) ~= nil, rej)
			-- n = 1 never bans on the CI (no spread to judge)
			expect.equal(
				BotTune.leagueDisqualify(
					{ scores = { 0.1 }, rejects = 0, misses = 0 },
					{ scores = { 0.5 }, rejects = 0, misses = 0 },
					run,
					{ n = 1, mean = -0.4, sd = 0, se = 0, lo = -0.4, hi = -0.4 }
				),
				nil
			)
		end
	)

	test("league: win rate = matches won (tie = 1/2), per opponent", function()
		local inst: { BotTune.Instance } = {}
		for k = 1, 4 do
			table.insert(
				inst,
				{ name = "match", seed = 1, index = k, fps = 60, gridPhase = 0, opponentId = "x" }
			)
		end
		local recs, pooled = BotTune.leagueCompare(
			{ scores = { 0.6, 0.5, 0.4, false }, rejects = 0, misses = 0 },
			{ scores = { 0.4, 0.4, 0.6, 0.6 }, rejects = 0, misses = 0 },
			inst
		)
		expect.equal(#recs, 1)
		expect.equal(recs[1].n, 3, "a void match isn't a sample")
		expect.equal(recs[1].winRate, 100 * 1.5 / 3)
		expect.equal(recs[1].baseWinRate, 100 / 3)
		expect.truthy(math.abs((pooled :: any).mean - (0.2 + 0.1 - 0.2) / 3) < 1e-12)
	end)

	test(
		"league: resume = uninterrupted; the league is in the hash; numeric ids survive the round trip",
		function()
			local run = leagueRun({ generations = 6, fullMatch = { every = 2, matches = 2, rallies = 5 } })
			local archive = table.clone(ARCHIVE)
			table.insert(
				archive,
				{ id = "42", set = { ["Bot.ReadTemperature"] = 0.15, ["Bot.SealMargin"] = 1 } }
			)
			local a = BotTune.new(run, archive)
			for _ = 1, 6 do
				BotTune.step(a, leagueMany)
			end
			local b = BotTune.new(run, archive)
			for _ = 1, 3 do
				BotTune.step(b, leagueMany)
			end
			local c = BotTune.fromData(serde.decode("json", serde.encode("json", BotTune.toData(b))))
			expect.equal(c.league[1].id, "42", "a digits id stays a string")
			for _ = 1, 3 do
				BotTune.step(c, leagueMany)
			end
			expect.equal(BotTune.hash(c), BotTune.hash(a), "run hash")
			local ran = 0
			for _, chk in a.checks do
				if chk.league and #chk.league > 0 then
					ran += 1
				end
			end
			expect.truthy(ran >= 1, "a league ran")
			local none = BotTune.new(run, {})
			for _ = 1, 6 do
				BotTune.step(none, leagueMany)
			end
			expect.truthy(BotTune.hash(none) ~= BotTune.hash(a), "the league is in the hash")
		end
	)

	test(
		"real league match: an empty opponent = the plain match; an archived opponent changes the match",
		function()
			local run =
				leagueRun({ fps = { 60 }, phases = 1, fullMatch = { every = 1, matches = 2, rallies = 3 } })
			local plain = BotTune.matchInstances(run, 1)[1]
			local vsEmpty = BotTune.leagueInstances(run, 1, { { id = "d", set = {} } })[1]
			vsEmpty.seed, vsEmpty.index = plain.seed, plain.index
			local _, c1, e1 = BotTune.playMatch(plain, {})
			local _, c2, e2 = BotTune.playMatch(vsEmpty, {})
			expect.equal(BotParams.encode(c2 :: any), BotParams.encode(c1 :: any))
			expect.equal(#e2, #e1)
			local vsOpp = table.clone(vsEmpty)
			vsOpp.opponent = { ["Bot.ReadTemperature"] = 0.5, ["Bot.SealMargin"] = -3 }
			local _, _, e3 = BotTune.playMatch(vsOpp, {})
			local same = #e3 == #e1
			if same then
				for i, ev in e3 do
					if serde.encode("json", ev) ~= serde.encode("json", e1[i]) then
						same = false
						break
					end
				end
			end
			expect.truthy(not same, "the opponent's params reach the other team")
		end,
		{ slow = true }
	)
end
