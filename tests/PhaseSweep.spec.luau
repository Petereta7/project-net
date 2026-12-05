--!strict
-- A-088 item 1: tests/PhaseSweep (sim_sweep --phases N / --against): the phase arguments (phase 0 = the plain sweep),
-- the per-match metrics, the phase mean, the paired difference's 95 % CI (hand rows + a coverage simulation).

local MatchRecord = require("./MatchRecord")
local PhaseSweep = require("./PhaseSweep")
local SimSweep = require("./SimSweep")
local Tune = require("../src/shared/Tune")
local MatchLog = require("../src/shared/MatchLog")
local expect = require("./expect")

type Unit = PhaseSweep.Unit

local function opts(args: { string }): SimSweep.Options
	local o, err = SimSweep.parseArgs(args)
	assert(o, err)
	return o
end

-- A unit with only the side-out ratio set to w / n (the other metrics 0 / 0 unless given).
local function unit(seed: number, phase: number, w: number, n: number): Unit
	return {
		seed = seed,
		phase = phase,
		m = {
			sideOut = { w = w, n = n },
			firstBall = { w = 0, n = 0 },
			dig = { w = 0, n = 0 },
			kill = { w = 0, n = 0 },
			pass = { w = 0, n = 0 },
		},
	}
end

-- The hand example (2 phases x 3 seeds): this = 0.6 / 0.5 per phase, base = 0.4 / 0.5, every base unit at its mean.
local function handArms(): ({ Unit }, { Unit })
	local this = {
		unit(1, 0, 3, 5),
		unit(2, 0, 2, 5),
		unit(3, 0, 4, 5),
		unit(1, 1, 1, 4),
		unit(2, 1, 3, 4),
		unit(3, 1, 2, 4),
	}
	local base = {
		unit(1, 0, 2, 5),
		unit(2, 0, 2, 5),
		unit(3, 0, 2, 5),
		unit(1, 1, 2, 4),
		unit(2, 1, 2, 4),
		unit(3, 1, 2, 4),
	}
	return this, base
end

-- Deterministic LCG in [0, 1) (products stay < 2^53).
local function lcg(seed: number): () -> number
	local x = seed % 2147483647
	if x <= 0 then
		x += 2147483646
	end
	return function(): number
		x = (x * 48271) % 2147483647
		return x / 2147483647
	end
end

-- Coverage of the 95 % CI over `trials` simulated arm pairs: m seeds x 4 phases, 25-55 rallies a match (each arm its
-- own count), a per-seed and
-- a per-phase effect shared by both arms, this arm `delta` higher. Returns the share of CIs that contain delta.
local function coverage(trials: number, m: number, delta: number, rnd: () -> number): number
	local hit = 0
	for _ = 1, trials do
		local this, base = {}, {}
		local f = {}
		for p = 0, 3 do
			f[p] = (rnd() - 0.5) * 0.2
		end
		for s = 1, m do
			local e = (rnd() - 0.5) * 0.2
			for p = 0, 3 do
				local q = 0.5 + e + f[p]
				local wa, wb = 0, 0
				local na, nb = 25 + math.floor(rnd() * 31), 25 + math.floor(rnd() * 31)
				for i = 1, math.max(na, nb) do
					local ra, rb = rnd(), rnd()
					if i <= na and ra < q + delta then
						wa += 1
					end
					if i <= nb and rb < q then
						wb += 1
					end
				end
				table.insert(this, unit(s, p, wa, na))
				table.insert(base, unit(s, p, wb, nb))
			end
		end
		local d = PhaseSweep.pairedDiff(this, base, "sideOut", 4)
		assert(d, "paired")
		if d.lo <= delta and delta <= d.hi then
			hit += 1
		end
	end
	return hit / trials
end

return function(test)
	test(
		"A-088: phase arguments — k / (N fps), phase 0 passes no phase= (the plain sweep's argv)",
		function()
			expect.near(PhaseSweep.phaseValue(1, 4, 60), 1 / 240, 1e-12)
			expect.equal(PhaseSweep.phaseArg(0, 4, 60), nil)
			expect.equal(PhaseSweep.phaseArg(1, 4, 60), "phase=0.004167")
			expect.equal(PhaseSweep.phaseArg(2, 4, 60), "phase=0.008333")
			expect.equal(PhaseSweep.phaseArg(3, 4, 60), "phase=0.012500")
			expect.equal(PhaseSweep.phaseArg(1, 2, 30), "phase=0.016667") -- T-090 part 7's half step
			local o =
				opts({ "--phases", "4", "--matches", "15", "--seed0", "8500", "--arg", "aimcommit=0.15" })
			local p0 = PhaseSweep.phaseOptions(o, 0, 4, "x")
			expect.equal(p0.out, "x/p0")
			expect.equal(p0.phases, nil)
			local plain = SimSweep.recordArgs(o, "d", 8500, 15, nil)
			expect.equal(
				table.concat(SimSweep.recordArgs(p0, "d", 8500, 15, nil), " "),
				table.concat(plain, " ")
			)
			local p3 = PhaseSweep.phaseOptions(o, 3, 4, "x")
			expect.equal(p3.out, "x/p3")
			expect.equal(
				table.concat(SimSweep.recordArgs(p3, "d", 8500, 15, nil), " "),
				table.concat(plain, " ") .. " phase=0.012500"
			)
			expect.equal(#o.extra, 2) -- the caller's options are untouched (aimcommit= + T-123 0a's crn=)
		end
	)

	test("A-088: parseArgs --phases / --against", function()
		local o = opts({ "--phases", "4", "--against", "a/b" })
		expect.equal(o.phases, 4)
		expect.equal(o.against, "a/b")
		expect.equal(opts({ "--phases=1" }).phases, 1)
		expect.equal(opts({}).phases, nil)
		local function refused(args: { string }, needle: string)
			local r, why = SimSweep.parseArgs(args)
			expect.equal(r, nil, table.concat(args, " "))
			expect.truthy(string.find(why or "", needle, 1, true) ~= nil, why)
		end
		refused({ "--phases", "0" }, "1..8")
		refused({ "--phases", "9" }, "1..8")
		refused({ "--phases", "4", "--arg", "phase=0.01" }, "drop --arg phase=")
		refused({ "--phases", "4", "--host" }, "runs locally")
		refused({ "--phases", "4", "--gha" }, "runs locally")
		refused({ "--phases", "4", "--shard", "1/2" }, "runs locally")
		refused({ "--phases", "4", "--merge-only", "--out", "x" }, "runs locally")
		refused({ "--against", "x" }, "add --phases")
	end)

	test(
		"T-123 p3: parseArgs --early-stop / --look-size (60 x set by default, declared metrics checked)",
		function()
			local o = opts({ "--phases", "4", "--against", "a/b", "--early-stop", "default" })
			expect.equal(o.earlyStop, "default")
			expect.equal(o.matches, SimSweep.EARLY_STOP_MATCHES) -- the 60 x set standard = 6 looks of 10
			expect.equal(o.lookSize, 10)
			local g = opts({
				"--phases",
				"4",
				"--against",
				"a/b",
				"--early-stop",
				"so:1",
				"--matches",
				"40",
				"--look-size",
				"20",
			})
			expect.equal(g.matches, 40)
			expect.equal(g.lookSize, 20)
			expect.equal(opts({}).earlyStop, nil)
			local function refused(args: { string }, needle: string)
				local r, why = SimSweep.parseArgs(args)
				expect.equal(r, nil, table.concat(args, " "))
				expect.truthy(string.find(why or "", needle, 1, true) ~= nil, why)
			end
			refused({ "--phases", "4", "--early-stop", "default" }, "--against")
			refused({ "--against", "x", "--early-stop", "default" }, "add --phases")
			refused({ "--phases", "4", "--against", "x", "--early-stop", "blocks:2" }, "unknown metric")
			refused({ "--phases", "4", "--against", "x", "--early-stop", "so:0" }, "> 0")
			refused(
				{ "--phases", "4", "--against", "x", "--early-stop", "so:1", "--matches", "55" },
				"multiple of 10"
			)
			refused(
				{ "--phases", "4", "--against", "x", "--early-stop", "so:1", "--matches", "10" },
				"2..10 looks"
			)
			refused(
				{ "--phases", "4", "--against", "x", "--early-stop", "so:1", "--look-size", "0" },
				"--look-size"
			)
		end
	)

	test(
		"A-088: matchMetrics — first-ball side-out by sideout_split's rule (a Block isn't playing it)",
		function()
			local function t(team: string, kind: string): any
				return { ev = "touch", team = team, kind = kind, accepted = true }
			end
			local events = {
				-- 1: A serves, B receives / sets / spikes, B wins: first-ball.
				{ ev = "rally", serving = "A", t = 0 },
				t("A", "Serve"),
				t("B", "Receive"),
				t("B", "Set"),
				t("B", "Spike"),
				{ ev = "point", team = "B", t = 1 },
				-- 2: an A block touch, then B wins: still first-ball.
				{ ev = "rally", serving = "A", t = 0 },
				t("A", "Serve"),
				t("B", "Receive"),
				t("B", "Spike"),
				t("A", "Block"),
				{ ev = "point", team = "B", t = 1 },
				-- 3: A digs (plays it), then B wins: transition, not first-ball.
				{ ev = "rally", serving = "A", t = 0 },
				t("A", "Serve"),
				t("B", "Spike"),
				t("A", "Receive"),
				{ ev = "point", team = "B", t = 1 },
				-- 4: the serving team wins.
				{ ev = "rally", serving = "B", t = 0 },
				t("B", "Serve"),
				{ ev = "point", team = "B", t = 1 },
				-- a rejected touch doesn't count as playing it
				{ ev = "rally", serving = "A", t = 0 },
				t("A", "Serve"),
				{ ev = "touch", team = "A", kind = "Receive", accepted = false },
				{ ev = "point", team = "B", t = 1 },
			}
			local m = PhaseSweep.matchMetrics(events)
			expect.equal(m.firstBall.w, 3)
			expect.equal(m.firstBall.n, 5)
		end
	)

	test("A-088: matchMetrics on a real match = the plain report's counts", function()
		local rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = 3 }, 4, "test")
		assert(rec.err == nil, rec.err)
		local events = MatchRecord.decodeAll(rec.lines)
		local c = MatchRecord.summarise({ events }).counts
		local m = PhaseSweep.matchMetrics(events)
		expect.equal(m.sideOut.w, c.sideOuts or 0)
		expect.equal(m.sideOut.n, c.rallies)
		expect.equal(m.firstBall.n, c.rallies)
		expect.truthy(m.firstBall.w <= m.sideOut.w, "first-ball side-outs are side-outs")
		expect.equal(m.dig.w, c.digs or 0)
		expect.equal(m.kill.w, c.kills or 0)
		expect.equal(m.dig.n, c.attacks or 0)
		local p = SimSweep.passTotals(events)
		expect.equal(m.pass.n, (p.n.A or 0) + (p.n.B or 0))
	end)

	test(
		"A-088: phaseRow — pooled per phase, the mean of the phases, the spread; a phase with no data = no mean",
		function()
			local this = handArms()
			local r = PhaseSweep.phaseRow(this, "sideOut", 2)
			expect.near(r.perPhase[1] :: number, 0.6, 1e-12)
			expect.near(r.perPhase[2] :: number, 0.5, 1e-12)
			expect.near(r.mean :: number, 0.55, 1e-12)
			expect.near(r.spread :: number, 0.1, 1e-12)
			local missing = PhaseSweep.phaseRow(this, "sideOut", 3)
			expect.equal(missing.perPhase[3], nil)
			expect.equal(missing.mean, nil)
		end
	)

	test("A-088: pairedDiff hand row (delta method, clustered by seed, t on 2 df) + refusals", function()
		local this, base = handArms()
		local d, why = PhaseSweep.pairedDiff(this, base, "sideOut", 2)
		assert(d, why)
		-- u_s = -1/24, 1/120, 1/30 (base units all sit on their phase means); SE^2 = 3/2 * sum u_s^2.
		local se = math.sqrt(1.5 * (1 / 576 + 1 / 14400 + 1 / 900))
		expect.near(d.d, 0.1, 1e-12)
		expect.near(d.se, se, 1e-12)
		expect.near(d.se, 0.0661438, 1e-6)
		expect.equal(d.seeds, 3)
		expect.equal(d.df, 2)
		expect.near(d.lo, 0.1 - 4.303 * se, 1e-9)
		expect.near(d.hi, 0.1 + 4.303 * se, 1e-9)
		-- the same arm against itself: 0, [0, 0]
		local z = PhaseSweep.pairedDiff(this, this, "sideOut", 2)
		assert(z)
		expect.near(z.d, 0, 1e-12)
		expect.near(z.se, 0, 1e-12)
		-- a unit in one arm only
		local short = table.clone(base)
		table.remove(short)
		local none, reason = PhaseSweep.pairedDiff(this, short, "sideOut", 2)
		expect.equal(none, nil)
		expect.truthy(string.find(reason or "", "only in this sweep", 1, true) ~= nil, reason)
		local none2, reason2 = PhaseSweep.pairedDiff(short, this, "sideOut", 2)
		expect.equal(none2, nil)
		expect.truthy(string.find(reason2 or "", "only in the --against", 1, true) ~= nil, reason2)
		-- one seed: no CI
		local one = PhaseSweep.pairedDiff({ unit(1, 0, 1, 2) }, { unit(1, 0, 1, 2) }, "sideOut", 1)
		expect.equal(one, nil)
		expect.near(PhaseSweep.t975(14), 2.145, 1e-9)
		expect.near(PhaseSweep.t975(59), 1.96 + 2.5 / 59, 1e-9) -- true 2.001
	end)

	test(
		"A-088: the 95 % CI covers the true difference 91–98.5 % of the time (equal arms and +5 points, 15 / 30 seeds)",
		function()
			-- Mutation (run, reverted): drop the "- R n" centring in pairedDiff -> SE ~ 4x too big, coverage 1.000 -> fails.
			local rnd = lcg(88001)
			for _, case in { { m = 30, delta = 0 }, { m = 15, delta = 0.05 } } do
				local cov = coverage(250, case.m, case.delta, rnd)
				expect.truthy(cov >= 0.91 and cov <= 0.985, `m {case.m} delta {case.delta}: coverage {cov}`)
			end
		end
	)

	test(
		"A-088: report lines — per phase, MEAN, spread, hashes, the paired lines with * when the CI excludes 0",
		function()
			local this, base = handArms()
			local lines = PhaseSweep.report(this, 2, 60, { "aaaa", "bbbb" }, base, "dir/x")
			local text = table.concat(lines, "\n")
			expect.truthy(string.find(text, "3 seeds x 2 phases", 1, true) ~= nil, text)
			expect.truthy(string.find(text, "aaaa / bbbb", 1, true) ~= nil, text)
			expect.truthy(string.find(text, "side-out % | 60.0 | 50.0 | 55.0 | 10.0", 1, true) ~= nil, text)
			expect.truthy(string.find(text, "side-out: 45.0 -> 55.0  diff +10.0 pts", 1, true) ~= nil, text)
			expect.truthy(string.find(text, "dig (of attacks): no comparison", 1, true) ~= nil, text)
			-- a clear win gets the star
			local hi = {}
			for _, u in base do
				table.insert(hi, unit(u.seed, u.phase, u.m.sideOut.w + 2 + u.seed % 2, u.m.sideOut.n + 2))
			end
			local star = table.concat(PhaseSweep.report(hi, 2, 60, { "a", "b" }, base, nil), "\n")
			expect.truthy(string.find(star, "pts  95 % CI [", 1, true) ~= nil, star)
			expect.truthy(string.find(star, ")  *", 1, true) ~= nil, star)
		end
	)

	test(
		"T-123 0a: armCorrelation — r and the SD of the per-seed difference, pooled over phases (hand rows)",
		function()
			-- Per seed (2 phases each, pooled): this 0.2 / 0.4 / 0.6, base 0.3 / 0.4 / 0.5 -> r +1, differences -0.1 / 0 / +0.1.
			local this = {
				unit(1, 0, 1, 5),
				unit(1, 1, 1, 5),
				unit(2, 0, 2, 5),
				unit(2, 1, 2, 5),
				unit(3, 0, 3, 5),
				unit(3, 1, 3, 5),
			}
			local base = {
				unit(1, 0, 3, 10),
				unit(1, 1, 0, 0),
				unit(2, 0, 2, 5),
				unit(2, 1, 2, 5),
				unit(3, 0, 5, 10),
				unit(3, 1, 0, 0),
			}
			local c = PhaseSweep.armCorrelation(this, base, "sideOut")
			assert(c)
			expect.near(c.r :: number, 1, 1e-12)
			expect.near(c.sdDiff, 0.1, 1e-12)
			expect.equal(c.seeds, 3)
			-- Opposite movement (0.6 / 0.4 / 0.2): r -1; difference +0.3 / 0 / -0.3.
			local flip = {
				unit(1, 0, 3, 5),
				unit(1, 1, 3, 5),
				unit(2, 0, 2, 5),
				unit(2, 1, 2, 5),
				unit(3, 0, 1, 5),
				unit(3, 1, 1, 5),
			}
			local f = PhaseSweep.armCorrelation(flip, base, "sideOut")
			assert(f)
			expect.near(f.r :: number, -1, 1e-12)
			expect.near(f.sdDiff, 0.3, 1e-12)
			-- A constant arm has no r (but an SD); a seed with no denominator is skipped; < 2 seeds -> nil.
			local flat = { unit(1, 0, 1, 2), unit(2, 0, 1, 2), unit(3, 0, 1, 2) }
			local g = PhaseSweep.armCorrelation(flat, base, "sideOut")
			assert(g)
			expect.equal(g.r, nil)
			expect.equal(PhaseSweep.armCorrelation(this, base, "dig"), nil)
			expect.equal(
				PhaseSweep.armCorrelation({ unit(1, 0, 1, 2) }, { unit(1, 0, 1, 3) }, "sideOut"),
				nil
			)
			-- Mutation guard: r is not the r of the per-phase units (here those differ from the pooled per-seed values).
			expect.truthy(c.seeds ~= #this)
		end
	)

	test(
		"T-123 0a: a CRN-on arm against a CRN-off arm is refused in the report; same setting prints r lines",
		function()
			local this, base = handArms()
			expect.equal(PhaseSweep.crnMismatch(this, base), nil)
			local on = {}
			for _, u in this do
				local v = table.clone(u)
				v.crn = true
				table.insert(on, v)
			end
			local why = PhaseSweep.crnMismatch(on, base)
			expect.truthy(
				why ~= nil and string.find(why, "this sweep on, --against off", 1, true) ~= nil,
				why
			)
			local mixed = table.clone(on)
			mixed[1] = this[1]
			expect.truthy(PhaseSweep.crnMismatch(mixed, mixed) ~= nil)
			local refused = table.concat(PhaseSweep.report(on, 2, 60, { "a", "b" }, base, "dir/x"), "\n")
			expect.truthy(
				string.find(refused, "no paired difference vs dir/x: CRN differs", 1, true) ~= nil,
				refused
			)
			expect.equal(string.find(refused, "diff +", 1, true), nil)
			local ok = table.concat(PhaseSweep.report(this, 2, 60, { "a", "b" }, base, "dir/x"), "\n")
			expect.truthy(string.find(ok, "per-seed arm correlation (CRN off", 1, true) ~= nil, ok)
			expect.truthy(string.find(ok, "  side-out: r ", 1, true) ~= nil, ok)
			expect.truthy(string.find(ok, "  dig (of attacks): -", 1, true) ~= nil, ok)
		end
	)
	test(
		"T-123 0b: parseArgs --same defaults to 8 seeds x 4 phases; explicit values win; refusals",
		function()
			local o = opts({ "--same", "base/dir", "--seed0", "8500" })
			expect.equal(o.same, "base/dir")
			expect.equal(o.matches, SimSweep.SMOKE_MATCHES)
			expect.equal(o.matches, 8)
			expect.equal(o.phases, SimSweep.SMOKE_PHASES)
			expect.equal(o.phases, 4)
			local e = opts({ "--same=b", "--matches", "60", "--phases", "2" })
			expect.equal(e.matches, 60)
			expect.equal(e.phases, 2)
			expect.equal(opts({ "--phases", "4" }).same, nil)
			expect.equal(opts({ "--phases", "4" }).matches, 100) -- no --same: the plain default stays
			-- a phase's own sweep never carries --same (the check is the phase loop's, not runLocal's)
			expect.equal(PhaseSweep.phaseOptions(o, 1, 4, "x").same, nil)
			local function refused(args: { string }, needle: string)
				local r, why = SimSweep.parseArgs(args)
				expect.equal(r, nil, table.concat(args, " "))
				expect.truthy(string.find(why or "", needle, 1, true) ~= nil, why)
			end
			refused({ "--same", "b", "--against", "c" }, "pick one")
			refused({ "--same", "b", "--host" }, "runs locally")
			refused({ "--same", "b", "--gha" }, "runs locally")
			refused({ "--same" }, "needs a value")
		end
	)

	test(
		"T-123 0b: sameLog — another sha is the same; a header option, an edited / missing line, or changed play is not",
		function()
			local base = MatchRecord.record({ fps = 60, teamSize = 6, seed = 3 }, 4, "aaaaaaa").lines
			local again = MatchRecord.record({ fps = 60, teamSize = 6, seed = 3 }, 4, "bbbbbbb").lines
			expect.truthy(base[1] ~= again[1]) -- the sha differs ...
			local r = PhaseSweep.sameLog(again, base)
			expect.equal(r.same, true, r.why) -- ... and is ignored
			expect.equal(r.note, nil)
			-- configHash ignored but noted
			local h = MatchLog.decode(again[1])
			h.configHash = "00000000"
			local cfg = table.clone(again)
			cfg[1] = MatchLog.encode(h)
			local rc = PhaseSweep.sameLog(cfg, base)
			expect.equal(rc.same, true, rc.why)
			expect.truthy(rc.note ~= nil and string.find(rc.note, "00000000", 1, true) ~= nil, rc.note)
			-- another run setup: a header field that isn't ignored
			local other =
				MatchRecord.record({ fps = 60, teamSize = 6, seed = 3, crn = true }, 4, "aaaaaaa").lines
			local ro = PhaseSweep.sameLog(other, base)
			expect.equal(ro.same, false)
			expect.truthy(string.find(ro.why or "", "header crn differs", 1, true) ~= nil, ro.why)
			-- one event line edited: named by its line number
			local edited = table.clone(again)
			edited[5] = edited[5] .. " "
			local re = PhaseSweep.sameLog(edited, base)
			expect.equal(re.same, false)
			expect.truthy(string.find(re.why or "", "line 5 differs", 1, true) ~= nil, re.why)
			-- a log cut short
			local short = table.move(again, 1, #again - 1, 1, {})
			local rs = PhaseSweep.sameLog(short, base)
			expect.equal(rs.same, false)
			expect.truthy(string.find(rs.why or "", "this: end of log", 1, true) ~= nil, rs.why)
			-- no header
			expect.equal(PhaseSweep.sameLog({ again[2] }, base).same, false)
			-- Mutation: a change in play with the same header (a "flag 0" that isn't) -> differs at an event line.
			local snap = Tune.snapshot()
			-- (both serve styles' toss: A-187's default serves seed 3's first rallies with jump serves only)
			local ok = Tune.set("Serve.FloaterTossHeight", Tune.get("Serve.FloaterTossHeight") + 0.5)
			expect.truthy(ok)
			expect.truthy(Tune.set("Serve.JumpTossApexY", Tune.get("Serve.JumpTossApexY") + 0.5))
			local okRec, mutated = pcall(function()
				return MatchRecord.record({ fps = 60, teamSize = 6, seed = 3 }, 4, "bbbbbbb").lines
			end)
			Tune.applySnapshot(snap)
			assert(okRec, mutated)
			local rm = PhaseSweep.sameLog(mutated, base)
			expect.equal(rm.same, false)
			expect.truthy(string.find(rm.why or "", "^line %d+ differs") ~= nil, rm.why)
		end
	)

	test("T-123 0b: sameReport — the identical line, the differing set, the notes", function()
		local ok = PhaseSweep.sameReport(nil, 32, 8, 4, 4, "base/x", { "Config hash a vs baseline b" })
		expect.equal(
			ok[1],
			"SAME CHECK: IDENTICAL: 8 seeds x 4 phases = 32 sets bit-identical to base/x (events + header; sha / configHash ignored)"
		)
		expect.equal(ok[2], "  note: Config hash a vs baseline b")
		local bad = PhaseSweep.sameReport(
			{ phase = 1, seed = 8503, why = "line 9 differs" },
			12,
			8,
			4,
			2,
			"base/x",
			{}
		)
		expect.equal(bad[1], "SAME CHECK: DIFFERS from base/x at phase 1 seed 8503: line 9 differs")
		expect.truthy(
			string.find(bad[2], "12 set(s) compared; stopped after phase 1 of 4", 1, true) ~= nil,
			bad[2]
		)
		expect.equal(#bad, 2)
	end)

	-- T-160 item 6 (N4): the denominators. Mutation (seen, restored): `>=` for `>` in denominatorShifts' warn -> the
	-- exactly-5 % row warns and this test fails; dropping the paired-units filter -> the unpaired seed 9 row fails.
	test("T-160 N4: denominator totals and shifts — paired units only, warn above 5 %, base 0", function()
		local function withAttacks(u: Unit, a: number): Unit
			local v = table.clone(u)
			v.m = table.clone(u.m)
			v.m.dig = { w = 0, n = a }
			v.m.kill = { w = 0, n = a }
			return v
		end
		local this, base = handArms()
		local t = PhaseSweep.denominatorTotals(this)
		expect.equal(t.sideOut, 27)
		expect.equal(t.firstBall, 0)
		expect.equal(t.dig, 0)
		expect.equal(t.pass, 0)
		local same = PhaseSweep.denominatorShifts(this, base)
		expect.equal(#same, #PhaseSweep.DENOMINATORS)
		expect.equal(same[1].label, "rallies")
		expect.equal(same[1].this, 27)
		expect.equal(same[1].base, 27)
		expect.equal(same[1].shift, 0)
		expect.equal(same[1].warn, false)
		expect.equal(same[2].shift, nil) -- 0 / 0: nothing to compare, no warning
		expect.equal(same[2].warn, false)
		-- attacks: base 2 units x 10 = 20; this 21 (+5.0 %, not above), 22 (+10 %, warns), 18 (-10 %, warns)
		local function arms(extra: number): ({ Unit }, { Unit })
			local a, b = {}, {}
			for i, u in this do
				local n = if i == 1 then 10 + extra else 10
				table.insert(a, withAttacks(u, if i <= 2 then n else 0))
			end
			for i, u in base do
				table.insert(b, withAttacks(u, if i <= 2 then 10 else 0))
			end
			return a, b
		end
		local function attacks(extra: number): PhaseSweep.DenomShift
			local a, b = arms(extra)
			return PhaseSweep.denominatorShifts(a, b)[3]
		end
		expect.equal(attacks(1).label, "attacks")
		expect.equal(attacks(1).base, 20)
		expect.equal(attacks(1).this, 21)
		expect.near(attacks(1).shift :: number, 0.05, 1e-12)
		expect.equal(attacks(1).warn, false)
		expect.equal(attacks(2).warn, true)
		expect.equal(attacks(-2).warn, true)
		expect.near(attacks(-2).shift :: number, -0.1, 1e-12)
		-- base 0, this > 0: warns with no shift
		local a0 = table.clone(this)
		a0[1] = withAttacks(this[1], 3)
		local s0 = PhaseSweep.denominatorShifts(a0, base)[3]
		expect.equal(s0.shift, nil)
		expect.equal(s0.warn, true)
		-- a unit in one arm only is not counted (the paired difference refuses it; the denominators skip it)
		local extra = table.clone(this)
		table.insert(extra, unit(9, 0, 50, 50))
		expect.equal(PhaseSweep.denominatorShifts(extra, base)[1].this, 27)
		expect.equal(PhaseSweep.denominatorShifts(base, extra)[1].base, 27)
		-- the report: a single-arm line, the paired lines and the WARN only when a denominator moved
		local NL = string.char(10)
		local one = table.concat(PhaseSweep.report(this, 2, 60, { "a", "b" }, nil, nil), NL)
		expect.truthy(
			string.find(
				one,
				"denominators (all phases): rallies 27, first-ball receptions 0, attacks 0, passes 0",
				1,
				true
			) ~= nil,
			one
		)
		expect.equal(string.find(one, "N4;", 1, true), nil)
		local ok = table.concat(PhaseSweep.report(this, 2, 60, { "a", "b" }, base, "dir/x"), NL)
		expect.truthy(string.find(ok, "a shift above 5 % = the ratio moved", 1, true) ~= nil, ok)
		expect.truthy(string.find(ok, "  rallies: 27 -> 27  (+0.0 %)" .. NL, 1, true) ~= nil, ok)
		expect.truthy(string.find(ok, "  first-ball receptions: 0 -> 0  (base 0)" .. NL, 1, true) ~= nil, ok)
		expect.equal(string.find(ok, "WARN denominators", 1, true), nil)
		local a, b = arms(2)
		local bad = table.concat(PhaseSweep.report(a, 2, 60, { "a", "b" }, b, "dir/x"), NL)
		expect.truthy(string.find(bad, "  attacks: 20 -> 22  (+10.0 %)  !!", 1, true) ~= nil, bad)
		expect.truthy(
			string.find(bad, "WARN denominators moved: attacks +10.0 %: investigate", 1, true) ~= nil,
			bad
		)
	end)

	test("T-160 N3: parseArgs --confirm = the disjoint seed range as a phase standard; refusals", function()
		local o = opts({ "--confirm" })
		expect.equal(o.confirm, true)
		expect.equal(o.seed0, SimSweep.CONFIRM_SEED0)
		expect.equal(o.seed0, 10001)
		expect.equal(o.phases, 4)
		expect.equal(o.matches, SimSweep.EARLY_STOP_MATCHES)
		-- disjoint from the tuning range 8500..8559 at the standard size
		expect.truthy(o.seed0 > 8500 + 60 - 1)
		local e = opts({ "--confirm", "--phases", "2", "--matches", "20", "--against", "base/c" })
		expect.equal(e.seed0, 10001)
		expect.equal(e.phases, 2)
		expect.equal(e.matches, 20)
		expect.equal(e.against, "base/c")
		local es = opts({ "--confirm", "--against", "base/c", "--early-stop", "default" })
		expect.equal(es.matches, 60)
		expect.equal(opts({}).confirm, false)
		expect.equal(opts({}).seed0, 1)
		local function refused(args: { string }, needle: string)
			local r, why = SimSweep.parseArgs(args)
			expect.equal(r, nil, table.concat(args, " "))
			expect.truthy(string.find(why or "", needle, 1, true) ~= nil, why)
		end
		refused({ "--confirm", "--seed0", "8500" }, "drop --seed0")
		refused({ "--seed0=10001", "--confirm" }, "drop --seed0")
		refused({ "--confirm", "--same", "b" }, "not with --same")
		refused({ "--confirm", "--host" }, "runs locally")
		refused({ "--confirm", "--gha" }, "runs locally")
	end)
end
