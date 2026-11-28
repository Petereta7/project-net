--!strict
-- T-095: the pure parts of tools/sim_sweep (tests/SimSweep) and the match_record options it passes (latency, Tune
-- params in the header, replayed).

local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")
local SimSweep = require("./SimSweep")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local function opts(args: { string }): SimSweep.Options
	local o, err = SimSweep.parseArgs(args)
	assert(o, err)
	return o
end

-- Two short matches, decoded (shared by the merge rows).
local cached: { { seed: number, events: { any } } }? = nil
local function twoMatches(): { { seed: number, events: { any } } }
	if cached then
		return cached
	end
	local out = {}
	for seed = 1, 2 do
		local rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = seed }, 2, "test")
		assert(rec.err == nil, rec.err)
		table.insert(out, { seed = seed, events = MatchRecord.decodeAll(rec.lines) })
	end
	cached = out
	return out
end

-- R-078: a stub gcloud. `status` is what describe answers (start flips it to RUNNING); every call is recorded.
local function stubRunner(status: string): (SimSweep.Runner, { calls: { string }, logs: { string } })
	local rec = { calls = {} :: { string }, logs = {} :: { string } }
	local state = status
	local clock = 0
	local r: SimSweep.Runner = {
		gcloud = function(args: { string }): (boolean, string)
			local verb = args[2] .. " " .. args[3]
			table.insert(rec.calls, verb)
			if verb == "instances describe" then
				return true, state .. " \t"
			elseif verb == "instances start" then
				state = "RUNNING"
			elseif verb == "instances stop" then
				state = "TERMINATED"
			end
			return true, ""
		end,
		wait = function(s: number)
			clock += s * 1000
		end,
		now = function(): number
			clock += 1
			return clock
		end,
		log = function(line: string)
			table.insert(rec.logs, line)
		end,
	}
	return r, rec
end

local function count(list: { string }, item: string): number
	local n = 0
	for _, v in list do
		if v == item then
			n += 1
		end
	end
	return n
end

return function(test)
	test("parseArgs: defaults (100 set-length matches from seed 1 at 60 fps, 6v6, local)", function()
		local o = opts({})
		expect.equal(o.matches, 100)
		expect.equal(o.seed0, 1)
		expect.equal(o.length, "set")
		expect.equal(o.fps, 60)
		expect.equal(o.team, 6)
		expect.equal(o.workers, nil)
		expect.equal(o.host, nil)
		expect.equal(o.resume, false)
	end)

	test("parseArgs: every option, both '--k v' and '--k=v'", function()
		local o = opts({
			"--workers",
			"4",
			"--matches=40",
			"--seed0",
			"101",
			"--length",
			"30",
			"--fps=30",
			"--difficulty",
			"0.6",
			"--team",
			"3",
			"--latency=0.06",
			"--params",
			"p.json",
			"--arg",
			"phase=0.016667",
			"--arg=stillpoint=0",
			"--out",
			"x/y",
			"--resume",
			"--host",
			"--no-stop",
		})
		expect.equal(o.workers, 4)
		expect.equal(o.matches, 40)
		expect.equal(o.seed0, 101)
		expect.equal(o.length, "30")
		expect.equal(o.fps, 30)
		expect.equal(o.difficulty, 0.6)
		expect.equal(o.team, 3)
		expect.equal(o.latency, 0.06)
		expect.equal(o.params, "p.json")
		expect.equal(table.concat(o.extra, " "), "phase=0.016667 stillpoint=0")
		expect.equal(o.out, "x/y")
		expect.equal(o.resume, true)
		expect.equal(o.host, "")
		expect.equal(o.noStop, true)
		expect.equal(opts({ "--host=other-vm" }).host, "other-vm")
	end)

	test("parseArgs: bad values are refused with a message", function()
		for _, bad in
			{
				{ "--workers", "0" },
				{ "--workers", "2.5" },
				{ "--matches" },
				{ "--length", "half" },
				{ "--difficulty", "2" },
				{ "--team", "7" },
				{ "--latency", "-1" },
				{ "--arg", "nonsense" },
				{ "--frobnicate" },
			}
		do
			local o, err = SimSweep.parseArgs(bad)
			expect.equal(o, nil, table.concat(bad, " "))
			expect.truthy(type(err) == "string", table.concat(bad, " "))
		end
	end)

	test(
		"workerCount: default 10, never more than cores - 1 locally, every vCPU remotely, never more than matches",
		function()
			expect.equal(SimSweep.workerCount(nil, 14, 100, false), 10)
			expect.equal(SimSweep.workerCount(nil, 8, 100, false), 7)
			expect.equal(SimSweep.workerCount(32, 14, 100, false), 13)
			expect.equal(SimSweep.workerCount(4, 14, 100, false), 4)
			expect.equal(SimSweep.workerCount(nil, 8, 100, true), 8)
			expect.equal(SimSweep.workerCount(nil, 14, 3, false), 3)
			expect.equal(SimSweep.workerCount(nil, 1, 100, false), 1)
		end
	)

	test(
		"slices: every seed exactly once, contiguous, sizes within one, for many (matches, workers)",
		function()
			for _, case in
				{ { 100, 1 }, { 100, 2 }, { 100, 4 }, { 100, 8 }, { 100, 10 }, { 7, 3 }, { 3, 10 }, { 1, 1 } }
			do
				local matches, workers = case[1], case[2]
				local s = SimSweep.slices(5, matches, workers)
				local next0 = 5
				local lo, hi = math.huge, 0
				for _, sl in s do
					expect.equal(sl.seed0, next0, `{matches}/{workers}`)
					next0 += sl.count
					lo = math.min(lo, sl.count)
					hi = math.max(hi, sl.count)
				end
				expect.equal(next0, 5 + matches, `{matches}/{workers} covers all`)
				expect.truthy(hi - lo <= 1, `{matches}/{workers} balanced`)
				expect.equal(#s, math.min(matches, workers))
			end
		end
	)

	test(
		"missingRuns / splitRuns: --resume runs only the seeds without a log, balanced over the workers",
		function()
			local seeds = {}
			for s = 1, 10 do
				table.insert(seeds, s)
			end
			local runs = SimSweep.missingRuns(seeds, { [1] = true, [2] = true, [5] = true, [10] = true })
			expect.equal(#runs, 2)
			expect.equal(runs[1].seed0, 3)
			expect.equal(runs[1].count, 2)
			expect.equal(runs[2].seed0, 6)
			expect.equal(runs[2].count, 4)
			local per = SimSweep.splitRuns(runs, 4)
			expect.equal(#per, 4)
			local got = {}
			for _, mine in per do
				for _, r in mine do
					for k = 0, r.count - 1 do
						table.insert(got, r.seed0 + k)
					end
				end
			end
			expect.equal(table.concat(got, ","), "3,4,6,7,8,9")
			expect.equal(#SimSweep.splitRuns({}, 4), 0)
		end
	)

	test("seedOf / missingSeeds / rangeText", function()
		expect.equal(SimSweep.seedOf("match-17-60.jsonl", 60), 17)
		expect.equal(SimSweep.seedOf("match-17-30.jsonl", 60), nil)
		expect.equal(SimSweep.seedOf("fail-17-60-6.jsonl", 60), nil)
		expect.equal(SimSweep.seedOf("match-17-60.jsonl.tmp", 60), nil)
		local miss =
			SimSweep.missingSeeds(1, 10, { [1] = true, [2] = true, [3] = true, [5] = true, [9] = true })
		expect.equal(SimSweep.rangeText(miss), "4, 6-8, 10")
		expect.equal(SimSweep.rangeText({}), "none")
	end)

	test("recordArgs: the match_record argv per worker run", function()
		local o = opts({
			"--length",
			"30",
			"--fps",
			"30",
			"--latency",
			"0.06",
			"--params",
			"p.json",
			"--arg",
			"phase=0.01",
		})
		expect.equal(
			table.concat(SimSweep.recordArgs(o, "out/w2", 11, 5, nil), " "),
			"run tools/match_record out/w2 5 11 30 30 1 6 0 latency=0.06 params=p.json phase=0.01"
		)
		expect.equal(
			table.concat(SimSweep.recordArgs(opts({ "--difficulty", "0.6" }), "d", 1, 2, nil), " "),
			"run tools/match_record d 2 1 set 60 0.6 6 0"
		)
	end)

	test(
		"merged report = the sum of the single runs (counts add up) and doesn't depend on the order",
		function()
			local two = twoMatches()
			local a = MatchRecord.summarise({ two[1].events })
			local b = MatchRecord.summarise({ two[2].events })
			local both = MatchRecord.summarise({ two[1].events, two[2].events })
			local keys = 0
			for k, v in both.counts do
				expect.equal(v, (a.counts[k] or 0) + (b.counts[k] or 0), k)
				keys += 1
			end
			expect.truthy(keys > 5)
			local fwd = SimSweep.statsLines({ two[1], two[2] })
			local rev = SimSweep.statsLines({ two[2], two[1] })
			expect.equal(table.concat(rev, "\n"), table.concat(fwd, "\n"))
			expect.equal(SimSweep.reportHash(rev), SimSweep.reportHash(fwd))
			expect.truthy(SimSweep.reportHash(SimSweep.statsLines({ two[1] })) ~= SimSweep.reportHash(fwd))
		end
	)

	test("params: Tune overrides go into the header, apply for that match only, and replay", function()
		local before = Tune.get("Bot.AimCommit")
		local rec = MatchRecord.record(
			{ fps = 60, teamSize = 6, seed = 3, tune = { ["Bot.AimCommit"] = 0.05 } },
			2,
			"test"
		)
		assert(rec.err == nil, rec.err)
		expect.equal(Tune.get("Bot.AimCommit"), before, "restored after the match")
		local header = MatchLog.decode(rec.lines[1])
		expect.equal(header.tune["Bot.AimCommit"], 0.05)
		local r = MatchRecord.replay(rec.lines)
		expect.truthy(r.ok, `replay {r.reason} at {r.line}`)
		expect.equal(Tune.get("Bot.AimCommit"), before, "restored after the replay")
		-- A log without the params replays differently from one with them (the header is what reproduces them).
		local plain = MatchRecord.record({ fps = 60, teamSize = 6, seed = 3 }, 2, "test")
		expect.equal(MatchLog.decode(plain.lines[1]).tune, nil)
	end)

	test("latency goes into the header and replays", function()
		local rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = 4, latency = 0 }, 2, "test")
		assert(rec.err == nil, rec.err)
		expect.equal(MatchLog.decode(rec.lines[1]).latency, 0)
		expect.equal(MatchRecord.optionsOf(MatchLog.decode(rec.lines[1])).latency, 0)
		expect.truthy(MatchRecord.replay(rec.lines).ok)
	end)

	test("parseSimhost: KEY=value lines, comments and blanks ignored", function()
		local t = SimSweep.parseSimhost(
			"SIM_HOST=net-sim\r\n# note\n\n SIM_ZONE = us-central1-f \nallow_start=true\n"
		)
		expect.equal(t.SIM_HOST, "net-sim")
		expect.equal(t.SIM_ZONE, "us-central1-f")
		expect.equal(t.allow_start, "true")
	end)

	test("remoteScript: exact commit, every vCPU, packs even a failed run, refuses unsafe words", function()
		local o = opts({ "--matches", "400", "--latency", "0.06", "--arg", "stillpoint=0" })
		local s = SimSweep.remoteScript(
			"abc123f",
			o,
			".cache/sweeps/abc123f/x-remote",
			"sweep-x.tgz",
			"/tmp/p.json"
		)
		expect.truthy(string.find(s, "git checkout -q --detach abc123f", 1, true) ~= nil)
		expect.truthy(string.find(s, "trap 'git checkout -q main' EXIT", 1, true) ~= nil)
		expect.truthy(string.find(s, "--all-cores", 1, true) ~= nil)
		expect.truthy(string.find(s, "--matches 400", 1, true) ~= nil)
		expect.truthy(string.find(s, "--params /tmp/p.json", 1, true) ~= nil)
		expect.truthy(string.find(s, "--arg stillpoint=0", 1, true) ~= nil)
		-- the tar comes after the sweep without `&&`, so a failed sweep still packs its logs
		local sweepAt = string.find(s, "lune run tools/sim_sweep", 1, true) :: number
		local tarAt = string.find(s, "tar czf", 1, true) :: number
		expect.truthy(tarAt > sweepAt)
		expect.truthy(string.find(string.sub(s, sweepAt, tarAt), "&&", 1, true) == nil)
		expect.throws(function()
			SimSweep.remoteScript("abc123f", o, "x; rm -rf ~", "t.tgz", nil)
		end)
		expect.throws(function()
			SimSweep.remoteScript("HEAD; true", o, "x", "t.tgz", nil)
		end)
	end)

	test(
		"R-078: an early return after the VM was started (params upload failed) still stops it, once",
		function()
			local r, rec = stubRunner("TERMINATED")
			local res = SimSweep.withVm(r, "vm", "z", true, false, function(_ctx): number
				return 1 -- the --params upload failed
			end, function(): number
				return 2
			end)
			expect.equal(res, 1)
			expect.equal(count(rec.calls, "instances start"), 1)
			expect.equal(count(rec.calls, "instances stop"), 1)
		end
	)

	test("R-078: an error thrown mid-run stops the VM once and the error still surfaces", function()
		local r, rec = stubRunner("TERMINATED")
		local ok, err = pcall(function()
			SimSweep.withVm(r, "vm", "z", true, false, function(_ctx): number
				error("tar blew up", 0)
			end, function(): number
				return 2
			end)
		end)
		expect.equal(ok, false)
		expect.equal(err, "tar blew up")
		expect.equal(count(rec.calls, "instances stop"), 1)
	end)

	test(
		"R-078: a VM that was already running is never stopped; a restart mid-run (pre-empted) is",
		function()
			local r, rec = stubRunner("RUNNING")
			expect.equal(
				SimSweep.withVm(r, "vm", "z", true, false, function(_ctx): number
					return 0
				end, function(): number
					return 2
				end),
				0
			)
			expect.equal(count(rec.calls, "instances stop"), 0)
			expect.equal(count(rec.calls, "instances start"), 0)
			-- pre-empted during the run, restarted by the sweep: now it is ours to stop
			local r2, rec2 = stubRunner("RUNNING")
			SimSweep.withVm(r2, "vm", "z", true, false, function(ctx): number
				expect.truthy(SimSweep.startVm(r2, ctx, "vm", "z"))
				return 0
			end, function(): number
				return 2
			end)
			expect.equal(count(rec2.calls, "instances stop"), 1)
		end
	)

	test(
		"R-078: --no-stop leaves a started VM running and prints a loud reminder; no allow_start never starts it",
		function()
			local r, rec = stubRunner("TERMINATED")
			SimSweep.withVm(r, "vm", "z", true, true, function(_ctx): number
				return 0
			end, function(): number
				return 2
			end)
			expect.equal(count(rec.calls, "instances stop"), 0)
			local reminded = false
			for _, line in rec.logs do
				if string.find(line, "STILL RUNNING", 1, true) then
					reminded = true
				end
			end
			expect.truthy(reminded)
			local r2, rec2 = stubRunner("TERMINATED")
			local ran = false
			local res = SimSweep.withVm(r2, "vm", "z", false, false, function(_ctx): number
				ran = true
				return 0
			end, function(): number
				return 2
			end)
			expect.equal(res, 2)
			expect.equal(ran, false)
			expect.equal(count(rec2.calls, "instances start"), 0)
			expect.equal(count(rec2.calls, "instances stop"), 0)
		end
	)
end
