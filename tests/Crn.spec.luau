--!strict
-- T-108 part 2 (spec 3): common random numbers in MatchSim + the paired sequential test (tests/Paired).
--   * streamSeed is pure, in range, and distinct over every (seed, key, stream) a tuning run uses;
--   * reseed restarts the streams exactly; CRN off keeps the one shared sim.rng (no streams);
--   * two CRN runs with the same params give the same event hash;
--   * isolation: a param that changes how often one stream draws (the Stillpoint chance) leaves every rally's serve spot
--     (the serve stream's first draw) identical. Mutation: with CRN off (one shared rng) the same comparison differs;
--   * Paired: summary maths, the Pocock boundary keeps the false "better / worse" rate near 5 % over all looks (the
--     plain 1.96 at every look does not), a real shift is found, the zero-variance cases, the argument checks.

local BotBrain = require("../src/shared/BotBrain")
local MatchLog = require("../src/shared/MatchLog")
local MatchSim = require("./MatchSim")
local Paired = require("./Paired")
local expect = require("./expect")

local NSTREAMS = 2 * #MatchSim.STREAMS

local function opts(seed: number, chance: number, crn: boolean): MatchSim.Options
	return {
		fps = 60,
		teamSize = 6,
		seed = seed,
		practice = true,
		stillpointChance = chance,
		record = true,
		crn = crn,
	}
end

-- Plays `rallies` rallies; per rally: the serving team and the serve spot's Z (from the recorded "rally" event).
local function serves(o: MatchSim.Options, rallies: number): ({ { team: string, z: number } }, MatchSim.Sim)
	local sim = MatchSim.new(o)
	local out = {}
	for _ = 1, rallies do
		MatchSim.rally(sim)
	end
	for _, line in sim.events :: { string } do
		local ev = MatchLog.decode(line)
		if ev.ev == "rally" then
			table.insert(out, { team = ev.serving, z = ev.spot[3] })
		end
	end
	return out, sim
end

-- The rallies (same number, same serving team in both runs) whose serve spot differs.
local function spotMismatches(
	a: { { team: string, z: number } },
	b: { { team: string, z: number } }
): (number, number)
	local same, differ = 0, 0
	for i = 1, math.min(#a, #b) do
		if a[i].team == b[i].team then
			same += 1
			if a[i].z ~= b[i].z then
				differ += 1
			end
		end
	end
	return same, differ
end

-- A standard normal from a Park-Miller stream (Box-Muller).
local function normal(r: BotBrain.Rng): number
	local u1 = math.max(BotBrain.next(r), 1e-12)
	local u2 = BotBrain.next(r)
	return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2)
end

-- The share of `trials` sequential runs on N(shift, 1) differences that end "better" or "worse", with boundary `z` forced.
local function rejectRate(shift: number, trials: number, z: number?): number
	local r = BotBrain.rng(4242)
	local saved = Paired.POCOCK
	if z then
		Paired.POCOCK = table.create(10, z)
	end
	local rejected = 0
	local ok, err = pcall(function()
		for _ = 1, trials do
			local res = Paired.sequential(function(_i: number): number
				return shift + normal(r)
			end, { batch = 10, cap = 50 })
			if res.decision ~= "undecided" then
				rejected += 1
			end
		end
	end)
	Paired.POCOCK = saved
	if not ok then
		error(err, 0)
	end
	return rejected / trials
end

return function(test)
	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a running bot sprinting through its
	-- charge, RUNUP of run-up; tests/RunPreSlow): the slowed run-up takes off earlier and slower and lands shorter,
	-- so these seeds / scenes play differently. T-253 B report slice 2: the live twin is the "(live box)" row below, which
	-- carries no pin, so it already runs on the slowed run-up (Dec 8, 825e222e: seed 42 gives 6 same-server rallies of 12
	-- (bar 6), 0 moved; the shared-rng mutation 4 of 5 differ).
	test = require("./RunPreSlow")(test, {
		"isolation: a Stillpoint-chance change keeps every serve spot (CRN); one shared rng does not (mutation)",
	})
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"isolation: a Stillpoint-chance change keeps every serve spot (CRN); one shared rng does not (mutation)",
	})
	test("streamSeed: pure, in range, distinct over seeds x keys x streams", function()
		expect.equal(MatchSim.streamSeed(7, 3, 5), MatchSim.streamSeed(7, 3, 5), "pure")
		local seen: { [number]: string } = {}
		for _, seed in { 0, 1, 2, 11, 1000003 } do
			for key = 0, 300 do
				for index = 1, NSTREAMS do
					local s = MatchSim.streamSeed(seed, key, index)
					expect.truthy(s >= 0 and s < 2147483647 and s % 1 == 0, `seed {s} out of range`)
					local id = `{seed}/{key}/{index}`
					expect.equal(seen[s], nil, `{id} collides with {seen[s]}`)
					seen[s] = id
				end
			end
		end
	end)

	test("reseed restarts every stream exactly; CRN off keeps the shared sim.rng", function()
		local off = MatchSim.new(opts(5, 0.3, false))
		expect.equal(off.streams, nil, "no streams with CRN off")
		MatchSim.reseed(off, 1)
		expect.equal(off.streams, nil, "reseed is a no-op with CRN off")
		expect.truthy(MatchSim.rngOf(off, "aim", "A") == off.rng, "CRN off: every purpose draws from sim.rng")
		expect.truthy(
			MatchSim.rngOf(off, "serve", "B") == off.rng,
			"CRN off: every purpose draws from sim.rng"
		)

		local on = MatchSim.new(opts(5, 0.3, true))
		local first = MatchSim.rngOf(on, "aim", "A") -- before any rally: the key-0 streams
		expect.truthy(first ~= on.rng, "CRN on: not the shared rng")
		MatchSim.reseed(on, 4)
		local states: { [string]: number } = {}
		local n = 0
		for name, r in on.streams :: { [string]: BotBrain.Rng } do
			states[name] = r.state
			n += 1
		end
		expect.equal(n, NSTREAMS, "one stream per purpose and team")
		for name, r in on.streams :: { [string]: BotBrain.Rng } do
			BotBrain.next(r) -- draw on every stream
			expect.truthy(r.state ~= states[name], name)
		end
		MatchSim.reseed(on, 4)
		for name, r in on.streams :: { [string]: BotBrain.Rng } do
			expect.equal(r.state, states[name], `{name} restarts`)
		end
		expect.truthy(
			MatchSim.rngOf(on, "aim", "A") ~= MatchSim.rngOf(on, "aim", "B"),
			"teams have their own streams"
		)
		expect.truthy(
			MatchSim.rngOf(on, "aim", "A") ~= MatchSim.rngOf(on, "plan", "A"),
			"purposes have their own"
		)
		local ok = pcall(MatchSim.rngOf, on, "nope", "A")
		expect.truthy(not ok, "an unknown purpose errors")
	end)

	test("two CRN runs with the same params give the same event hash; another seed differs", function()
		local _, a = serves(opts(21, 0.3, true), 4)
		local _, b = serves(opts(21, 0.3, true), 4)
		local _, c = serves(opts(22, 0.3, true), 4)
		local ha = MatchLog.hash(MatchLog.join(a.events :: { string }))
		expect.equal(MatchLog.hash(MatchLog.join(b.events :: { string })), ha, "same params, same hash")
		expect.truthy(
			MatchLog.hash(MatchLog.join(c.events :: { string })) ~= ha,
			"another seed, another match"
		)
	end, { slow = true })

	local CRN_ROW =
		"isolation: a Stillpoint-chance change keeps every serve spot (CRN); one shared rng does not (mutation)"
	local function crnRow()
		local RALLIES = 12
		-- T-225 (the human's set box + set lift, stamina +15 %): seed 42 (seed 41 left only 5 same-server rallies of 12).
		-- A-188 (Bot.CallPrevOwner 1): seed 41 (seed 38 left only 5 same-server rallies of 12; 39 / 40 have 6, 39's
		-- shared-rng mutation only 3; 41: 7 same, mutation 8 of 9 differ). A-155 (Bot.ChargedPeak 1): seed 38 (seed 37 left the shared-rng mutation only 2 same-server rallies of 12). T-153 (lower light passes): seed 37 (seed 36 left only 4 same-server rallies of 12). A-146 (Bot.ThreatRead 1): seed 36 (seed 35 left only 4 same-server rallies of 12). T-129: seed 35 (the 21-stud dive left seed 34 only 5 same-server rallies of 12); R-063 fix 1: seed 34 (was 33,
		-- after A-077 item 1 31; the box-aware receive left seed 33 only 5 same-server rallies of 12)
		local lowOn, simLow = serves(opts(42, 0.1, true), RALLIES)
		local highOn, simHigh = serves(opts(42, 0.9, true), RALLIES)
		-- Not vacuous: the two runs really played differently.
		expect.truthy(
			(simLow.stats.stillpoints or 0) ~= (simHigh.stats.stillpoints or 0),
			"the chance change should change the Stillpoints used"
		)
		local same, differ = spotMismatches(lowOn, highOn)
		expect.truthy(same >= 6, `only {same} rallies with the same serving team to compare`)
		expect.equal(differ, 0, `CRN: {differ} of {same} serve spots moved with an unrelated param`)

		-- Mutation: the one shared sim.rng (CRN off). The extra Stillpoint draws shift the later serve spots.
		local lowOff = serves(opts(42, 0.1, false), RALLIES)
		local highOff = serves(opts(42, 0.9, false), RALLIES)
		local sameOff, differOff = spotMismatches(lowOff, highOff)
		print(
			`    CRN seed 42: {same} same-server rallies of {RALLIES}; shared-rng mutation {differOff} of {sameOff} differ`
		)
		expect.truthy(
			sameOff >= 3 and differOff > 0,
			`shared rng: {differOff} of {sameOff} differ (the row must fail)`
		)
	end
	test(CRN_ROW, crnRow, { slow = true })
	-- T-244 batch report, slice 6: unpinned on bfbf7249 (Dec 8) seed 42 still gives 8 same-server rallies of 12, 0 moved,
	-- and the shared-rng mutation 7 of 8 differ, so the live twin keeps the seed and its built-in mutant.
	test(`{CRN_ROW} (live box)`, crnRow, { slow = true })

	test("Paired.summary: mean, sd (n - 1), se, CI; one value; refusals", function()
		local s = Paired.summary({ 1, 2, 3, 4 })
		expect.near(s.mean, 2.5, 1e-12)
		expect.near(s.sd, math.sqrt(5 / 3), 1e-12)
		expect.near(s.se, math.sqrt(5 / 3) / 2, 1e-12)
		expect.near(s.lo, 2.5 - 1.96 * s.se, 1e-12)
		expect.near(s.hi, 2.5 + 1.96 * s.se, 1e-12)
		local one = Paired.summary({ 0.5 }, 2)
		expect.equal(one.sd, 0)
		expect.equal(one.lo, 0.5)
		expect.truthy(not pcall(Paired.summary, {}), "empty refused")
		expect.truthy(not pcall(Paired.summary, { 1, 0 / 0 }), "NaN refused")
		expect.truthy(not pcall(Paired.summary, { math.huge }), "inf refused")
	end)

	test("Paired.tBound matches the t table", function()
		expect.near(Paired.tBound(1.96, 9), 2.262, 0.002, "t(0.975, 9)")
		expect.near(Paired.tBound(1.96, 4), 2.776, 0.01, "t(0.975, 4)")
		expect.near(Paired.tBound(1.96, 49), 2.010, 0.001, "t(0.975, 49)")
		expect.near(Paired.tBound(2.576, 5), 4.032, 0.03, "t(0.995, 5)")
		expect.near(Paired.tBound(2.576, 1000), 2.576, 0.005, "large df -> z")
		expect.truthy(not pcall(Paired.tBound, 1.96, 0), "df 0 refused")
	end)

	test(
		"Paired.sequential: about 5 % false decisions over 5 looks (plain 1.96 is worse); a real shift is found",
		function()
			local pocock = rejectRate(0, 2000)
			local naive = rejectRate(0, 2000, 1.96)
			expect.truthy(pocock > 0.025 and pocock < 0.075, `Pocock false decision rate {pocock}`)
			expect.truthy(
				naive > pocock + 0.03,
				`the plain 1.96 at every look should over-reject: {naive} vs {pocock}`
			)
			expect.truthy(rejectRate(1, 300) > 0.99, "a shift of 1 sd is found")
			-- A clear shift stops at the first look.
			local r = BotBrain.rng(9)
			local res = Paired.sequential(function(_i: number): number
				return 3 + 0.1 * normal(r)
			end, { batch = 10, cap = 50 })
			expect.equal(res.decision, "better")
			expect.equal(res.looks, 1)
			expect.equal(res.n, 10)
			expect.equal(res.z, Paired.POCOCK[5])
			local worse = Paired.sequential(function(_i: number): number
				return -3 + 0.1 * normal(r)
			end, { batch = 10, cap = 50 })
			expect.equal(worse.decision, "worse")
		end
	)

	test("Paired.sequential: zero variance, the cap, argument checks", function()
		local tie = Paired.sequential(function(_i: number): number
			return 0
		end, { batch = 5, cap = 12 })
		expect.equal(tie.decision, "undecided", "identical scores: no difference")
		expect.equal(tie.n, 12, "runs to the cap (not past it)")
		expect.equal(tie.looks, 3)
		expect.equal(tie.z, Paired.POCOCK[3])
		local up = Paired.sequential(function(_i: number): number
			return 0.25
		end, { batch = 5, cap = 10 })
		expect.equal(up.decision, "better", "a constant gain with no noise is decided")
		local calls = 0
		Paired.sequential(function(i: number): number
			calls += 1
			expect.equal(i, calls, "seeds in order")
			return if i % 2 == 0 then 1 else -1
		end, { batch = 5, cap = 20 })
		expect.equal(calls, 20)
		expect.truthy(not pcall(Paired.sequential, function()
			return 0
		end, { batch = 4, cap = 20 }), "batch < 5 refused")
		expect.truthy(not pcall(Paired.sequential, function()
			return 0
		end, { batch = 5, cap = 60 }), "more than 10 looks refused")
		expect.truthy(not pcall(Paired.sequential, function()
			return 0
		end, { batch = 5, cap = 3 }), "cap < batch refused")
	end)
end
