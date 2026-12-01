--!strict
-- T-123 part 3 (0d): tests/MatchMetrics (sim_sweep --metrics-only): per-match digests merged in seed order give exactly
-- the log run's Summary, report lines, report hash, serve lines and phase metrics; the file round trip; the float-sum
-- rule; the options; and an end-to-end run of tools/sim_sweep (logs vs digests, --against across them, the cache's
-- digest check, a corrupted digest caught).
local fs = require("@lune/fs")
local process = require("@lune/process")
local MatchLog = require("../src/shared/MatchLog")
local MatchMetrics = require("./MatchMetrics")
local MatchRecord = require("./MatchRecord")
local PhaseSweep = require("./PhaseSweep")
local SimCache = require("./SimCache")
local SimSweep = require("./SimSweep")
local expect = require("./expect")

local function opts(args: { string }): SimSweep.Options
	local o, err = SimSweep.parseArgs(args)
	assert(o, err)
	return o
end

local function joined(t: { string }): string
	return table.concat(t, "\n")
end

-- Three short real matches (lines + decoded events), recorded once for the rows below.
type Match = { seed: number, lines: { string }, events: { any } }
local recorded: { Match }? = nil
local function matches(): { Match }
	if recorded then
		return recorded
	end
	local out: { Match } = {}
	for _, seed in { 11, 12, 13 } do
		local rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = seed }, 8, "test")
		assert(rec.err == nil, rec.err)
		table.insert(out, { seed = seed, lines = rec.lines, events = MatchRecord.decodeAll(rec.lines) })
	end
	recorded = out
	return out
end

local function summary(rallyTimes: { number }, counts: { [string]: number }): MatchRecord.Summary
	local c = table.clone(counts)
	local total: number? = nil
	for _, x in rallyTimes do
		total = (total or 0) + x
	end
	c.rallyTime = total
	return {
		counts = c,
		rejected = {},
		contests = {},
		reach = {},
		probes = {},
		misses = {},
		runY = {},
		standY = {},
		rallyTimes = rallyTimes,
	}
end

return function(test)
	test(
		"T-123 0d: digests merged = summarise over the logs (Summary, stats lines + hash, serve lines, metrics)",
		function()
			local ms = matches()
			local logs, all, ds = {}, {}, {}
			for _, m in ms do
				table.insert(logs, { seed = m.seed, events = m.events })
				table.insert(all, m.events)
			end
			-- given out of seed order: the merge sorts by seed like statsLines does
			for i = #ms, 1, -1 do
				table.insert(ds, MatchMetrics.digest(ms[i].events))
			end
			local parts = {}
			for _, d in MatchMetrics.bySeed(ds) do
				table.insert(parts, d.summary)
			end
			expect.equal(
				MatchLog.encode(MatchMetrics.mergeSummaries(parts)),
				MatchLog.encode(MatchRecord.summarise(all)),
				"the merged Summary is summarise's, every field and bit"
			)
			local fromLogs = SimSweep.statsLines(logs)
			local fromDigests = SimSweep.statsLinesFromDigests(ds)
			expect.equal(joined(fromDigests), joined(fromLogs))
			expect.equal(SimSweep.reportHash(fromDigests), SimSweep.reportHash(fromLogs))
			expect.equal(joined(SimSweep.serveLinesFromDigests(ds)), joined(SimSweep.serveLines(logs)))
			for _, m in ms do
				local d = MatchMetrics.digest(m.events)
				expect.equal(d.seed, m.seed)
				expect.equal(d.invariant, false)
				expect.equal(d.crn, false)
				expect.equal(d.events, #m.lines)
				expect.equal(
					MatchLog.encode(PhaseSweep.metricsOf(d)),
					MatchLog.encode(PhaseSweep.matchMetrics(m.events))
				)
				local fbW, fbN = MatchMetrics.firstBall(m.events)
				expect.equal(d.firstBall.w, fbW)
				expect.equal(d.firstBall.n, fbN)
			end
		end
	)

	test("T-123 0d: the digest file round trip changes no number; parse refuses what isn't one", function()
		local ms = matches()
		local logs, parsed = {}, {}
		for _, m in ms do
			table.insert(logs, { seed = m.seed, events = m.events })
			local text = MatchMetrics.encode(m.lines[1], MatchMetrics.digest(m.events))
			local lines = MatchLog.split(text)
			expect.equal(#lines, 2)
			expect.equal(lines[1], m.lines[1], "line 1 = the log's header line, verbatim")
			expect.truthy(#text < #MatchLog.join(m.lines), "smaller than the log")
			local d, why = MatchMetrics.parse(text)
			assert(d, why)
			expect.equal((d.header :: any).seed, m.seed)
			expect.equal(MatchMetrics.encode(m.lines[1], d), text, "parse -> encode = the same file")
			table.insert(parsed, d)
			-- a digest file compares like a log (header minus sha / configHash, then line 2)
			expect.truthy(PhaseSweep.sameLog(lines, lines).same)
		end
		expect.equal(joined(SimSweep.statsLinesFromDigests(parsed)), joined(SimSweep.statsLines(logs)))
		local good = MatchMetrics.encode(ms[1].lines[1], MatchMetrics.digest(ms[1].events))
		local body = MatchLog.split(good)[2]
		expect.equal((MatchMetrics.parse(body)), nil, "one line")
		expect.equal((MatchMetrics.parse(MatchLog.join({ body, body }))), nil, "no header")
		local old = string.gsub(body, '"v":1', '"v":0')
		expect.equal((MatchMetrics.parse(MatchLog.join({ ms[1].lines[1], old }))), nil, "another version")
		-- another match's numbers under the same header: sameLog names line 2
		local other = MatchLog.encode((function()
			local d = MatchMetrics.digest(ms[2].events) :: any
			d.header = nil
			return d
		end)())
		local r = PhaseSweep.sameLog({ ms[1].lines[1], other }, MatchLog.split(good))
		expect.equal(r.same, false)
		expect.truthy(string.find(r.why or "", "line 2 differs", 1, true) ~= nil, r.why)
	end)

	test(
		"T-129 / A-127: the report counts rallies over 30 s and 60 s across merged matches (MAX_RALLY is a backstop)",
		function()
			local a = summary({ 8, 30, 30.5 }, { rallies = 3, matches = 1 })
			local b = summary({ 61.2, 12 }, { rallies = 2, matches = 1 })
			local text = table.concat(MatchRecord.report(MatchMetrics.mergeSummaries({ a, b })), "\n")
			expect.truthy(
				string.find(text, "long rallies: > 30 s 2  > 60 s 1  max 61.2 s", 1, true) ~= nil,
				text
			)
		end
	)

	test(
		"T-123 0d: mergeSummaries — float counts summed in rally order, whole counts added, lists concatenated",
		function()
			local a = summary({ 0.1, 0.2 }, { rallies = 2, sideOuts = 1, matches = 1 })
			local b = summary({ 0.3 }, { rallies = 1, matches = 1, kills = 2 })
			local m = MatchMetrics.mergeSummaries({ a, b })
			expect.equal(
				m.counts.rallyTime,
				((0 + 0.1) + 0.2) + 0.3,
				"the running sum, not (0.1 + 0.2) + (0.3)"
			)
			expect.equal(m.counts.rallies, 3)
			expect.equal(m.counts.matches, 2)
			expect.equal(m.counts.sideOuts, 1)
			expect.equal(m.counts.kills, 2)
			expect.equal(MatchLog.encode(m.rallyTimes), MatchLog.encode({ 0.1, 0.2, 0.3 }))
			local none = MatchMetrics.mergeSummaries({ summary({}, { matches = 1 }) })
			expect.equal(none.counts.rallyTime, nil, "no rally: no rallyTime, like summarise")
			local bad = summary({}, { matches = 1, oddCount = 1.5 })
			expect.truthy(
				not pcall(MatchMetrics.mergeSummaries, { bad }),
				"an unlisted fractional count is an error"
			)
			local lost = summary({}, { matches = 1 })
			lost.counts.rallyTime = 0.4
			expect.truthy(
				not pcall(MatchMetrics.mergeSummaries, { lost }),
				"a float count without its list is an error"
			)
		end
	)

	test("T-123 0d: file names, --metrics-only options, the cache key ignores it", function()
		expect.equal(MatchMetrics.fileName(8500, 60), "match-8500-60.metrics.json")
		expect.equal(MatchMetrics.seedOf("match-8500-60.metrics.json", 60), 8500)
		expect.equal(MatchMetrics.seedOf("match-8500-60.jsonl", 60), nil)
		expect.equal(MatchMetrics.seedOf("match-8500-30.metrics.json", 60), nil)
		local s, isLog = SimSweep.runOf("match-7-60.jsonl", 60)
		expect.equal(s, 7)
		expect.equal(isLog, true)
		s, isLog = SimSweep.runOf("match-7-60.metrics.json", 60)
		expect.equal(s, 7)
		expect.equal(isLog, false)
		local o = opts({ "--metrics-only", "--phases", "4" })
		expect.equal(o.metricsOnly, true)
		local argv = SimSweep.recordArgs(o, "d", 1, 2, nil)
		expect.equal(argv[#argv], "metrics=1")
		expect.equal(opts({}).metricsOnly, false)
		local plain = SimSweep.recordArgs(opts({}), "d", 1, 2, nil)
		expect.truthy(not table.find(plain, "metrics=1"))
		for _, bad in
			{
				{ "--metrics-only", "--same", "x" },
				{ "--metrics-only", "--host" },
				{ "--metrics-only", "--gha" },
				{ "--metrics-only", "--shard", "1/2" },
				{ "--arg", "metrics=1" },
			}
		do
			local r, why = SimSweep.parseArgs(bad)
			expect.equal(r, nil, table.concat(bad, " "))
			expect.truthy(why ~= nil)
		end
		local function key(args: { string }): string
			local oo = opts(args)
			local l, why = SimCache.inputLines(oo, 4, function()
				return "h"
			end)
			assert(l, why)
			return joined(l)
		end
		expect.equal(
			key({ "--phases", "4", "--metrics-only" }),
			key({ "--phases", "4" }),
			"logs or digests: same input"
		)
	end)

	test(
		"T-123 0d: end to end — --metrics-only = the log run's hashes, --against across, cache digest check",
		function()
			local root = `.cache/test-metrics-{process.os}-{math.random(1, 2 ^ 30)}`
			local function sweep(out: string, store: string, more: { string }?): (string, number)
				local args = {
					"run",
					"tools/sim_sweep",
					"--phases",
					"2",
					"--matches",
					"2",
					"--seed0",
					"5",
					"--length",
					"2",
					"--workers",
					"2",
					"--out",
					`{root}/{out}`,
				}
				for _, m in more or {} do
					table.insert(args, m)
				end
				local r = process.exec("lune", args, { env = { PNET_SIMCACHE = `{root}/{store}` } })
				return r.stdout .. r.stderr, r.code
			end
			local function hashes(out: string): string?
				return string.match(fs.readFile(`{root}/{out}/report.txt`), "phase report hashes: ([^\n]+)")
			end
			local function files(out: string, pattern: string): { string }
				local found = {}
				for _, p in { "p0", "p1" } do
					for _, w in fs.readDir(`{root}/{out}/{p}`) do
						if fs.isDir(`{root}/{out}/{p}/{w}`) then
							for _, f in fs.readDir(`{root}/{out}/{p}/{w}`) do
								if string.find(f, pattern) then
									table.insert(found, `{root}/{out}/{p}/{w}/{f}`)
								end
							end
						end
					end
				end
				return found
			end
			local ok, err = pcall(function()
				local t1, c1 = sweep("logs", "s1", { "--no-cache" })
				expect.equal(c1, 0, t1)
				local t2, c2 = sweep("met", "s2", { "--metrics-only" })
				expect.equal(c2, 0, t2)
				expect.truthy(string.find(t2, "MISS", 1, true) ~= nil, t2)
				local h1, h2 = hashes("logs"), hashes("met")
				expect.truthy(h1 ~= nil and h1 == h2, `phase hashes {h1} vs {h2}`)
				expect.equal(#files("met", "%.jsonl$"), 0, "no event logs")
				expect.equal(#files("met", "%.metrics%.json$"), 4, "one digest per seed x phase")
				expect.truthy(
					string.find(
						fs.readFile(`{root}/met/p0/report.txt`),
						"metrics only (no event logs",
						1,
						true
					) ~= nil
				)
				-- the metric table is the same
				local function table_(out: string): string
					local t = fs.readFile(`{root}/{out}/report.txt`)
					return string.match(t, "metric | .-\n\n") or string.match(t, "metric | .*$") or ""
				end
				expect.equal(table_("met"), table_("logs"))
				-- --against across logs and digests: every paired difference is 0
				local t3, c3 =
					sweep("met2", "s3", { "--metrics-only", "--no-cache", "--against", `{root}/logs` })
				expect.equal(c3, 0, t3)
				for _, label in
					{ "side%-out", "first%-ball side%-out", "dig %(of attacks%)", "kill %(of attacks%)" }
				do
					local pat = `\n  {label}: ([%d.]+) %-> %1  diff %+0%.0 pts  95 %% CI %[0%.0, 0%.0%]`
					expect.truthy(string.find(t3, pat) ~= nil, `{label} diff not 0: {t3}`)
				end
				-- the cache: a second metrics-only sweep hits the registered digest sweep, checked as a digest
				local t4, c4 = sweep("met3", "s2", { "--metrics-only" })
				expect.equal(c4, 0, t4)
				expect.truthy(
					string.find(t4, "HIT .- check: seed %d+ phase %d re%-run bit%-identical") ~= nil,
					t4
				)
				expect.equal(hashes("met3"), h1)
				-- a corrupted digest at the checked seed x phase: the check fails on line 2, the entry is dropped
				local seed, phase = string.match(t4, "check: seed (%d+) phase (%d)")
				local target: string? = nil
				for _, f in files("met", "%.metrics%.json$") do
					if
						string.find(f, `/p{phase}/`, 1, true) and string.find(f, `match-{seed}-60`, 1, true)
					then
						target = f
					end
				end
				assert(target, "cached digest not found")
				local text = fs.readFile(target)
				local bumped = string.gsub(text, '"rallies":(%d+)', function(n: string): string
					return `"rallies":{tonumber(n) :: number + 1}`
				end, 1)
				fs.writeFile(target, bumped)
				local t5, c5 = sweep("met4", "s2", { "--metrics-only" })
				expect.equal(c5, 0, t5)
				expect.truthy(string.find(t5, "FAILED its check", 1, true) ~= nil, t5)
				expect.truthy(string.find(t5, "line 2 differs", 1, true) ~= nil, t5)
				-- --same refuses a metrics-only run
				local _, c6 = sweep("same", "s2", { "--metrics-only", "--same", `{root}/logs` })
				expect.equal(c6, 2)
			end)
			pcall(fs.removeDir, root)
			assert(ok, err)
		end
	)
end
