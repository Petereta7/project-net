--!strict
-- T-123 part 3: tests/SeqTest (the stopping rule of sim_sweep --early-stop). The integration engine against the
-- published O'Brien-Fleming / Pocock tables, the declared-metric parser, single decisions by hand, the look prefix,
-- and synthetic runs at the real per-seed SD: the null "differs" rate (<= 5.5 %), the power at a 3-point side-out
-- difference, and the equivalence stop.

local SeqTest = require("./SeqTest")
local expect = require("./expect")

-- The real per-seed SD of the 4-phase paired side-out difference (T-137's 60 x 4 sweep vs def60, CRN off: 3.8 pts;
-- the sweeps this replay check reads give 3.0 .. 4.1 pts for side-out / kill / dig).
local REAL_SD = 0.038

-- One synthetic unit per seed: its paired difference per metric (the PairFn below reads it straight).
type SynthUnit = { seed: number, x: { [string]: number } }

-- The clustered paired difference of the stub: the mean of the per-seed differences, SE = sample SD / sqrt(n).
local function pair(
	thisUnits: { any },
	_baseUnits: { any },
	key: string
): ({ d: number, se: number, seeds: number }?, string?)
	local n = #thisUnits
	if n < 2 then
		return nil, "fewer than 2 seeds"
	end
	local sum = 0
	for _, u in thisUnits do
		sum += u.x[key]
	end
	local mean = sum / n
	local ss = 0
	for _, u in thisUnits do
		ss += (u.x[key] - mean) ^ 2
	end
	return { d = mean, se = math.sqrt(ss / (n - 1)) / math.sqrt(n), seeds = n }, nil
end

local function gauss(): number
	local u1 = math.max(math.random(), 1e-300)
	return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * math.random())
end

-- One synthetic run of `sets` seeds: per metric a true difference `delta[key]` and the per-seed SD.
local function synth(sets: number, delta: { [string]: number }, sd: number): ({ SynthUnit }, { number })
	local units: { SynthUnit } = {}
	local seeds: { number } = {}
	for i = 1, sets do
		local x: { [string]: number } = {}
		for key, dl in delta do
			x[key] = dl + sd * gauss()
		end
		table.insert(units, { seed = 8499 + i, x = x })
		table.insert(seeds, 8499 + i)
	end
	return units, seeds
end

type RunStats = { runs: number, differs: number, stopEarly: number, sameShare: number, meanSets: number }

-- `runs` synthetic runs of 60 sets in looks of 10 through SeqTest.replay with `spec`.
local function simulate(runs: number, spec: string, delta: { [string]: number }, seed: number): RunStats
	math.randomseed(seed)
	local specs = assert(SeqTest.parseSpec(spec))
	local differs, early, same, sets = 0, 0, 0, 0
	for _ = 1, runs do
		local units, seeds = synth(60, delta, REAL_SD)
		local st = SeqTest.replay(units, units, seeds, specs, 10, pair)
		local anyDiff, allSame = false, true
		for _, row in st.rows do
			local v = if row.decision then (row.decision :: SeqTest.Decision).verdict else "none"
			if v == "differs" or v == "differs+same" then
				anyDiff = true
			end
			if v ~= "same" then
				allSame = false
			end
		end
		if anyDiff then
			differs += 1
		end
		if allSame then
			same += 1
		end
		if st.look < st.K then
			early += 1
		end
		sets += st.sets
	end
	return {
		runs = runs,
		differs = differs / runs,
		stopEarly = early / runs,
		sameShare = same / runs,
		meanSets = sets / runs,
	}
end

return function(test)
	test(
		"T-123 p3: engine = the published O'Brien-Fleming and Pocock constants to 3 decimals (K = 1..10)",
		function()
			for K = 1, 10 do
				-- Jennison & Turnbull print 3 decimals: the computed constant must round to the printed one (+-0.0005).
				expect.near(SeqTest.obfConstant(K, 0.05), SeqTest.OBF_05[K], 0.0006, `OBF K={K}`)
				expect.near(SeqTest.pocockConstant(K, 0.05), SeqTest.POCOCK_05[K], 0.0006, `Pocock K={K}`)
			end
			-- One metric of 6 looks: the last boundary that spends exactly alpha is the O'Brien-Fleming constant itself.
			expect.near(SeqTest.finalZ(6, 1), 2.053, 0.0006)
			-- Three metrics: Bonferroni over the whole run, so the last bound is the O'Brien-Fleming boundary at alpha / 3.
			-- (Mutation, run and reverted: solving the last look for alpha instead of alpha / m gave 1.97 here and a 13.8 %
			-- family null rate in the 10,000-run row.)
			expect.near(SeqTest.finalZ(6, 3), SeqTest.obfConstant(6, 0.05 / 3), 1e-5)
			expect.truthy(SeqTest.finalZ(6, 3) > 2.4, `finalZ(6, 3) {SeqTest.finalZ(6, 3)}`)
			-- The boundaries fall as c sqrt(K / k): look 1 of 6 at alpha 0.05 is 2.053 sqrt 6 = 5.029.
			local b = SeqTest.obfBoundaries(6, 0.05)
			expect.near(b[1], 2.0528 * math.sqrt(6), 0.002)
			expect.near(b[6], 2.0528, 0.001)
			-- Special functions: Phi and Student t against known values.
			expect.near(SeqTest.normUpper(1.959964), 0.025, 1e-6)
			expect.near(SeqTest.normUpper(5), 2.8665e-7, 1e-10)
			expect.near(SeqTest.t975(9), 2.262157, 1e-5)
			expect.near(SeqTest.t975(59), 2.000995, 1e-5)
		end
	)

	test("T-123 p3: parseSpec — default, aliases, refusals", function()
		local d = assert(SeqTest.parseSpec("default"))
		expect.equal(#d, 3)
		expect.equal(d[1].key, "sideOut")
		expect.near(d[1].ratioMargin, 0.015, 1e-12)
		expect.equal(d[2].key, "kill")
		expect.equal(d[3].key, "dig")
		expect.near(d[3].ratioMargin, 0.02, 1e-12)
		local a = assert(SeqTest.parseSpec("so:1, first-ball:2.5 ,pass:0.01"))
		expect.equal(a[1].key, "sideOut")
		expect.equal(a[2].key, "firstBall")
		expect.near(a[2].ratioMargin, 0.025, 1e-12)
		expect.equal(a[3].key, "pass")
		expect.near(a[3].ratioMargin, 0.01, 1e-12) -- pass quality is raw, not points
		for _, bad in { "", "sideOut", "sideOut:0", "sideOut:-1", "blocks:2", "so:1,sideOut:2", "kill:x" } do
			local s, why = SeqTest.parseSpec(bad)
			expect.equal(s, nil, `'{bad}' accepted`)
			expect.truthy(why ~= nil and string.find(why, "--early-stop", 1, true) ~= nil, `'{bad}': {why}`)
		end
	end)

	test("T-123 p3: decide by hand — differs, same within margin, go on, the last look", function()
		-- d 3 pts, SE 0.5 pts at look 3 of 6 (one metric): t 6 >> the boundary (~2.9) -> differs; RCI clear of 0.
		local dc = SeqTest.decide(0.03, 0.005, 29, 3, 6, 1, 0.015)
		expect.equal(dc.verdict, "differs")
		expect.truthy(dc.bound > 2.9 and dc.bound < 3.2, `bound {dc.bound}`)
		expect.truthy(dc.lo > 0)
		-- d 0.1 pts, SE 0.3 pts at look 4 -> RCI about +-0.8 pts, inside +-1.5 -> same.
		expect.equal(SeqTest.decide(0.001, 0.003, 39, 4, 6, 1, 0.015).verdict, "same")
		-- the same numbers at look 1 (boundary ~5.5 as t on 9 df): RCI too wide for either -> go on.
		local early = SeqTest.decide(0.001, 0.003, 9, 1, 6, 1, 0.015)
		expect.equal(early.verdict, "none")
		expect.equal(early.final, false)
		-- More metrics -> a higher interim boundary (Bonferroni).
		expect.truthy(SeqTest.decide(0, 0.01, 29, 3, 6, 3, 0.015).bound > dc.bound)
		-- The last look: bound = finalZ turned into t on the df; `plain` = today's 95 % CI factor.
		local last = SeqTest.decide(0.01, 0.005, 59, 6, 6, 1, 0.015)
		expect.near(last.bound, SeqTest.tQuantileUpper(SeqTest.normUpper(SeqTest.finalZ(6, 1)), 59), 1e-9)
		expect.near(last.plain, SeqTest.t975(59), 1e-12)
		expect.equal(last.final, true)
		expect.equal(last.verdict, "none") -- t 2.0: under the 2.09 bound; today's plain CI (2.001) would just exclude 0
		-- SE 0: a non-zero d is +-inf (differs), a zero d is same.
		expect.equal(SeqTest.decide(0.01, 0, 9, 2, 6, 1, 0.015).verdict, "differs+same")
		expect.equal(SeqTest.decide(0, 0, 9, 2, 6, 1, 0.015).verdict, "same")
	end)

	test("T-123 p3: looks are prefixes of the full run's seed order; looksOf refusals", function()
		local seeds = {}
		for i = 1, 60 do
			seeds[i] = 8499 + i
		end
		local seen: { [number]: boolean } = {}
		for k = 1, 6 do
			local block, prefix = SeqTest.lookSeeds(seeds, 10, k)
			expect.equal(#block, 10)
			expect.equal(#prefix, 10 * k)
			for i, s in prefix do
				expect.equal(s, seeds[i]) -- exactly the full run's first 10 k seeds, same order
			end
			for _, s in block do
				expect.equal(seen[s], nil) -- the looks' blocks partition the seeds
				seen[s] = true
			end
		end
		expect.equal(SeqTest.looksOf(60, 10), 6)
		expect.equal(SeqTest.looksOf(40, 20), 2)
		for _, bad in { { 55, 10 }, { 10, 10 }, { 120, 10 } } do
			local K, why = SeqTest.looksOf(bad[1], bad[2])
			expect.equal(K, nil)
			expect.truthy(why ~= nil)
		end
		-- A replay that stops early has evaluated exactly the prefix: sets = look x 10, and the units it saw are the
		-- full run's first seeds (a 6-point difference at SD 3.8 stops at look 1 or 2).
		math.randomseed(7)
		local units = synth(60, { sideOut = 0.06 }, REAL_SD)
		local specs = assert(SeqTest.parseSpec("sideOut:1.5"))
		local st = SeqTest.replay(units, units, seeds, specs, 10, pair)
		expect.truthy(st.look < 6, `stopped at look {st.look}`)
		expect.equal(st.sets, 10 * st.look)
		local _, prefix = SeqTest.lookSeeds(seeds, 10, st.look)
		local d = assert(pair(SeqTest.prefixUnits(units, prefix), {}, "sideOut"))
		expect.near((st.rows[1] :: any).d, d.d, 1e-15)
		-- A metric keeps its first verdict; the report names the stop.
		local text = table.concat(SeqTest.report(st, 10, 4, SeqTest.lookLines(st)), "\n")
		expect.truthy(string.find(text, "STOPPED at look", 1, true) ~= nil, text)
	end)

	test(
		"T-123 p3: 10,000 null runs at the real per-seed SD -> 'differs' <= 5.5 % (1 and 3 declared metrics)",
		function()
			local one = simulate(10000, "sideOut:1.5", { sideOut = 0 }, 101)
			print(
				string.format(
					"  null, 1 metric: differs %.2f %%, same %.1f %%, stopped before look 6 %.1f %%, mean sets %.1f",
					100 * one.differs,
					100 * one.sameShare,
					100 * one.stopEarly,
					one.meanSets
				)
			)
			expect.truthy(one.differs <= 0.055, `1 metric: differs {one.differs}`)
			expect.truthy(one.differs >= 0.035, `1 metric: differs {one.differs} (the rule spends its alpha)`)
			local three = simulate(10000, "default", { sideOut = 0, kill = 0, dig = 0 }, 202)
			print(
				string.format(
					"  null, 3 metrics (default): any differs %.2f %%, all same %.1f %%, stopped before look 6 %.1f %%, mean sets %.1f",
					100 * three.differs,
					100 * three.sameShare,
					100 * three.stopEarly,
					three.meanSets
				)
			)
			expect.truthy(three.differs <= 0.055, `3 metrics: differs {three.differs}`)
			-- The equivalence stop is what saves seeds when nothing changed (with no futility stop a null run never stops
			-- early); its share at the real SD and the +-1.5 margin is printed above and in STATUS.
			expect.truthy(one.stopEarly > 0.25, `null runs stopped early {one.stopEarly}`)
		end,
		{ slow = true }
	)

	test("T-123 p3: a true 3-point side-out difference stops before look 6 in most runs", function()
		local one = simulate(2000, "sideOut:1.5", { sideOut = 0.03 }, 303)
		print(
			string.format(
				"  +3 pts, 1 metric: differs %.1f %%, stopped before look 6 %.1f %%, mean sets %.1f",
				100 * one.differs,
				100 * one.stopEarly,
				one.meanSets
			)
		)
		expect.truthy(one.stopEarly > 0.5, `stopped early {one.stopEarly}`)
		expect.truthy(one.differs > 0.9, `power {one.differs}`)
		local three = simulate(2000, "default", { sideOut = 0.03, kill = 0, dig = 0 }, 404)
		print(
			string.format(
				"  +3 pts side-out, 3 metrics (kill / dig null): side-out differs in %.1f %%, run stopped before look 6 %.1f %%, mean sets %.1f",
				100 * three.differs,
				100 * three.stopEarly,
				three.meanSets
			)
		)
		expect.truthy(three.differs > 0.85, `power, 3 metrics {three.differs}`)
	end, { slow = true })
end
