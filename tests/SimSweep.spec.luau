--!strict
-- T-095: the pure parts of tools/sim_sweep (tests/SimSweep) and the match_record options it passes (latency, Tune
-- params in the header, replayed).

local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")
local SimSweep = require("./SimSweep")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

-- T-123 part 3 (0a): every parsed sweep carries an explicit crn=0|1 (the default unless --crn says otherwise).
local CRN = if SimSweep.DEFAULT_CRN then "crn=1" else "crn=0"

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

-- T-105: a stub of the VM-side lease control. `others` = the other runs' leases as the VM would list them; `marker`
-- = a sweep started the VM. Every action is recorded in rec.calls as "ctl <action>".
local function withLeases(
	r: SimSweep.Runner,
	rec: { calls: { string }, logs: { string } },
	others: { SimSweep.Lease },
	marker: boolean
): { marker: boolean, mine: boolean }
	local vm = { marker = marker, mine = false }
	r.ctl = function(action: string): (boolean, string)
		table.insert(rec.calls, "ctl " .. action)
		if action == "lease" then
			vm.mine = true
		elseif action == "mark" then
			vm.marker = true
		elseif action == "unmark" then
			vm.marker = false
		elseif action == "release" then
			vm.mine = false
			local lines = { "Warning: some ssh banner" }
			for _, l in others do
				table.insert(lines, `lease {l.id} {l.age} {l.pid} {if l.alive then 1 else 0}`)
			end
			table.insert(lines, if vm.marker then "marker 1" else "marker 0")
			table.insert(lines, "end")
			return true, table.concat(lines, "\n")
		end
		return true, ""
	end
	return vm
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
		expect.equal(table.concat(o.extra, " "), "phase=0.016667 stillpoint=0 " .. CRN)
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
			"run tools/match_record out/w2 5 11 30 30 1 6 0 latency=0.06 params=p.json phase=0.01 " .. CRN
		)
		expect.equal(
			table.concat(SimSweep.recordArgs(opts({ "--difficulty", "0.6" }), "d", 1, 2, nil), " "),
			"run tools/match_record d 2 1 set 60 0.6 6 0 " .. CRN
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
				local sum = (a.counts[k] or 0) + (b.counts[k] or 0)
				if v % 1 == 0 and sum % 1 == 0 then
					expect.equal(v, sum, k)
				else
					-- a float total (rallyTime) is summed in another order: equal to rounding (R-063 fix 1's rallies
					-- came out 24.31666666666722 vs 24.316666666667217)
					expect.near(v, sum, 1e-9 * math.max(1, math.abs(sum)), k)
				end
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

	test(
		"T-123 0a: crn in the header only when on, replays; a CRN-off log is byte-identical to a pre-0a one",
		function()
			local on = MatchRecord.record({ fps = 60, teamSize = 6, seed = 4, crn = true }, 2, "test")
			assert(on.err == nil, on.err)
			local head = MatchLog.decode(on.lines[1])
			expect.equal(head.crn, true)
			expect.equal(MatchRecord.optionsOf(head).crn, true)
			expect.truthy(MatchRecord.replay(on.lines).ok)
			local off = MatchRecord.record({ fps = 60, teamSize = 6, seed = 4, crn = false }, 2, "test")
			local none = MatchRecord.record({ fps = 60, teamSize = 6, seed = 4 }, 2, "test")
			expect.equal(MatchLog.decode(off.lines[1]).crn, nil)
			expect.equal(MatchLog.join(off.lines), MatchLog.join(none.lines))
			expect.truthy(MatchRecord.replay(off.lines).ok)
			-- The rng scheme really differs (otherwise the flag would be a no-op): the events after the header differ.
			expect.truthy(MatchLog.join(on.lines) ~= MatchLog.join(off.lines))
			-- Mutation: a replay that dropped the header's crn would not reproduce the CRN log.
			local h2 = table.clone(head)
			h2.crn = nil
			local lines2 = table.clone(on.lines)
			lines2[1] = MatchLog.encode(h2)
			expect.equal(MatchRecord.replay(lines2).ok, false)
		end
	)

	test(
		"T-123 0a parseArgs: --crn / --arg crn= give one explicit crn= in extra; conflicts refused; tags",
		function()
			local function crnOf(args: { string }): (boolean, string)
				local o = opts(args)
				local n = 0
				for _, e in o.extra do
					if string.match(e, "^crn=") then
						n += 1
					end
				end
				expect.equal(n, 1)
				return o.crn, table.concat(o.extra, " ")
			end
			expect.equal(crnOf({}), SimSweep.DEFAULT_CRN)
			local c1, e1 = crnOf({ "--crn", "1", "--arg", "stillpoint=0" })
			expect.equal(c1, true)
			expect.equal(e1, "stillpoint=0 crn=1")
			expect.equal(crnOf({ "--crn=0" }), false)
			expect.equal(crnOf({ "--arg", "crn=1" }), true)
			expect.equal(crnOf({ "--arg", "crn=0" }), false)
			expect.equal(crnOf({ "--crn", "1", "--arg", "crn=1" }), true)
			-- A re-parse of its own extra (what --host / --gha / the GitHub job do) keeps the setting, whatever the default.
			local o = opts({ "--crn", "0" })
			local re = {}
			for _, e in o.extra do
				table.insert(re, "--arg")
				table.insert(re, e)
			end
			expect.equal(opts(re).crn, false)
			for _, bad in
				{
					{ "--crn", "2" },
					{ "--crn", "1", "--arg", "crn=0" },
					{ "--arg", "crn=x" },
					{ "--arg", "crn=0", "--arg", "crn=1" },
				}
			do
				local r, why = SimSweep.parseArgs(bad)
				expect.equal(r, nil)
				expect.truthy(why ~= nil)
			end
			expect.equal(SimSweep.crnTag(opts({ "--crn", "1" })), "-crn")
			expect.equal(SimSweep.crnTag(opts({ "--crn", "0" })), "")
			-- The worker argv carries it.
			local argv = table.concat(SimSweep.recordArgs(opts({ "--crn", "1" }), "d", 1, 2, nil), " ")
			expect.truthy(string.find(argv, " crn=1", 1, true) ~= nil, argv)
		end
	)

	test("parseSimhost: KEY=value lines, comments and blanks ignored", function()
		local t = SimSweep.parseSimhost(
			"SIM_HOST=net-sim\r\n# note\n\n SIM_ZONE = us-central1-f \nallow_start=true\n"
		)
		expect.equal(t.SIM_HOST, "net-sim")
		expect.equal(t.SIM_ZONE, "us-central1-f")
		expect.equal(t.allow_start, "true")
	end)

	test(
		"remoteScript: exact commit in its own worktree, every vCPU, packs a failed run, no unsafe words",
		function()
			local o = opts({ "--matches", "400", "--latency", "0.06", "--arg", "stillpoint=0" })
			local runId = "abc123f-1700000000000-4242"
			local out = SimSweep.remoteOutOf(runId)
			local s = SimSweep.remoteScript("abc123f", o, out, "sweep-x.tgz", "/tmp/p.json", runId)
			local main = SimSweep.REMOTE_DIR
			-- T-105 (a): its own detached worktree at the exact commit; the main checkout is only fetched, never moved
			expect.truthy(
				string.find(s, `git -C {main} worktree add -q --detach "$RUN" abc123f`, 1, true) ~= nil
			)
			expect.truthy(string.find(s, `RUN={SimSweep.RUN_DIR}/{runId}`, 1, true) ~= nil)
			expect.truthy(string.find(s, `worktree remove --force "$RUN"`, 1, true) ~= nil)
			expect.truthy(string.find(s, "trap cleanup EXIT", 1, true) ~= nil)
			expect.truthy(string.find(s, "checkout", 1, true) == nil)
			expect.truthy(string.find(s, `cd {main}`, 1, true) == nil)
			-- the output lives outside the worktree (a retry's --resume still finds it)
			expect.truthy(string.find(out, SimSweep.RUN_DIR, 1, true) == 1)
			expect.truthy(string.find(s, `--out {out}`, 1, true) ~= nil)
			-- (b) the VM-wide lock, taken before the fetch, with the queue message
			local lockAt = string.find(s, "flock -n 9", 1, true) :: number
			expect.truthy(lockAt ~= nil)
			expect.truthy(string.find(s, "waiting for another sweep", 1, true) ~= nil)
			expect.truthy(lockAt < (string.find(s, "fetch -q origin", 1, true) :: number))
			-- (c) the lease carries this script's PID, written before the lock wait (a queued run holds a lease)
			local leaseAt = string.find(s, 'echo "$$" > "$LEASE"', 1, true) :: number
			expect.truthy(leaseAt ~= nil and leaseAt < lockAt)
			expect.throws(function()
				SimSweep.remoteScript("abc123f", o, "x", "t.tgz", nil, "id; reboot")
			end)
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
				SimSweep.remoteScript("abc123f", o, "x; rm -rf ~", "t.tgz", nil, runId)
			end)
			expect.throws(function()
				SimSweep.remoteScript("HEAD; true", o, "x", "t.tgz", nil, runId)
			end)
		end
	)

	test(
		"T-105 ctlScript + parseRelease: release lists the other leases, the marker and an end line",
		function()
			local c = SimSweep.ctlScript("r1")
			expect.truthy(string.find(c, "flock 8", 1, true) ~= nil)
			expect.truthy(string.find(c, 'rm -f "$LEASE"', 1, true) ~= nil)
			expect.truthy(string.find(c, `touch {SimSweep.MARKER}`, 1, true) ~= nil)
			expect.throws(function()
				SimSweep.ctlScript("r1 && halt")
			end)
			-- R-081: the listing carries the recorded PID (0 = none), and `lease` keeps a running script's PID (touch)
			expect.truthy(
				string.find(c, '"lease $(basename "$f") $((now - $(stat -c %Y "$f"))) $pid $alive"', 1, true)
					~= nil
			)
			expect.truthy(
				string.find(
					c,
					'kill -0 "$pid" 2>/dev/null; then touch "$LEASE"; else echo 0 > "$LEASE"; fi',
					1,
					true
				) ~= nil
			)
			local info =
				SimSweep.parseRelease("banner\nlease r2 120 4242 1\r\nlease r3 99999 0 0\nmarker 1\nend\n")
			assert(info)
			expect.equal(#info.leases, 2)
			expect.equal(info.leases[1].id, "r2")
			expect.equal(info.leases[1].pid, 4242)
			expect.equal(info.leases[1].alive, true)
			expect.equal(info.leases[2].age, 99999)
			expect.equal(info.leases[2].pid, 0)
			expect.equal(info.leases[2].alive, false)
			-- the old 3-field line (no PID) is not a lease line
			local old = SimSweep.parseRelease("lease r2 120 1\nmarker 0\nend\n")
			assert(old)
			expect.equal(#old.leases, 0)
			expect.equal(info.marker, true)
			-- cut off before `end` = unknown, not "no leases"
			expect.equal(SimSweep.parseRelease("lease r2 120 4242 1\nmarker 0\n"), nil)
		end
	)

	test(
		"T-105 leases: my lease only -> stop; another live lease -> no stop; only a stale lease -> stop",
		function()
			local H = 3600
			-- my lease only (this run started the VM)
			local r, rec = stubRunner("TERMINATED")
			local vm = withLeases(r, rec, {}, false)
			SimSweep.withVm(r, "vm", "z", true, false, function(_ctx): number
				expect.truthy(vm.mine)
				expect.truthy(vm.marker) -- startVm marked it
				return 0
			end, function(): number
				return 2
			end)
			expect.equal(count(rec.calls, "ctl lease"), 1)
			expect.equal(count(rec.calls, "ctl release"), 1)
			expect.equal(count(rec.calls, "instances stop"), 1)
			expect.equal(vm.marker, false) -- unmarked before the stop
			expect.equal(vm.mine, false)
			-- another live lease: a running script (PID alive, any age) or one between remote steps (PID 0, within
			-- LEASE_GAP_S; R-081)
			local others: { SimSweep.Lease } = {
				{ id = "b", age = 5 * H, pid = 4242, alive = true },
				{ id = "b", age = 60, pid = 4242, alive = true },
				{ id = "b", age = 60, pid = 0, alive = false },
				{ id = "b", age = SimSweep.LEASE_GAP_S - 1, pid = 0, alive = false },
			}
			for _, other in others do
				local r2, rec2 = stubRunner("TERMINATED")
				local vm2 = withLeases(r2, rec2, { other }, false)
				SimSweep.withVm(r2, "vm", "z", true, false, function(_ctx): number
					return 0
				end, function(): number
					return 2
				end)
				expect.equal(count(rec2.calls, "instances stop"), 0)
				expect.equal(vm2.marker, true) -- kept: the other sweep is now the last one out
			end
			-- only a stale lease: stop. R-081: a dead recorded PID is stale at any age (that script died without
			-- clearing it: a hard kill, the laptop slept, the window closed); PID 0 is stale after LEASE_GAP_S (15 min).
			expect.equal(SimSweep.LEASE_GAP_S, 15 * 60)
			local stale: { SimSweep.Lease } = {
				{ id = "old", age = 60, pid = 4242, alive = false }, -- dead PID written 60 s ago
				{ id = "old", age = 1, pid = 4242, alive = false },
				{ id = "old", age = 20 * 60, pid = 0, alive = false }, -- PID 0 at 20 min
				{ id = "old", age = SimSweep.LEASE_GAP_S, pid = 0, alive = false },
				{ id = "old", age = 5 * H, pid = 0, alive = false },
			}
			for _, l in stale do
				local r3, rec3 = stubRunner("TERMINATED")
				withLeases(r3, rec3, { l }, false)
				SimSweep.withVm(r3, "vm", "z", true, false, function(_ctx): number
					return 0
				end, function(): number
					return 2
				end)
				expect.equal(count(rec3.calls, "instances stop"), 1)
			end
			-- the rule itself, through the parsed listing
			local info = SimSweep.parseRelease("lease d 60 4242 0\nlease z 1200 0 0\nlease y 60 0 0\nend\n")
			assert(info)
			expect.equal(SimSweep.leaseLive(info.leases[1]), false)
			expect.equal(SimSweep.leaseLive(info.leases[2]), false)
			expect.equal(SimSweep.leaseLive(info.leases[3]), true)
		end
	)

	test(
		"T-105 leases: a human-started VM is never stopped; the last sweep out stops one a sweep started",
		function()
			-- running at the start, no marker: the human started it
			local r, rec = stubRunner("RUNNING")
			withLeases(r, rec, {}, false)
			SimSweep.withVm(r, "vm", "z", true, false, function(_ctx): number
				return 0
			end, function(): number
				return 2
			end)
			expect.equal(count(rec.calls, "instances start"), 0)
			expect.equal(count(rec.calls, "instances stop"), 0)
			-- running at the start, but another sweep started it (marker) and has left: this run is the last one out
			local r2, rec2 = stubRunner("RUNNING")
			local vm2 = withLeases(
				r2,
				rec2,
				{ { id = "gone", age = SimSweep.LEASE_GAP_S * 2, pid = 0, alive = false } },
				true
			)
			SimSweep.withVm(r2, "vm", "z", true, false, function(_ctx): number
				return 0
			end, function(): number
				return 2
			end)
			expect.equal(count(rec2.calls, "instances stop"), 1)
			expect.equal(vm2.marker, false)
			-- two overlapping runs on one VM: A started it, B joined; B leaves first (keeps it), A leaves last (stops it)
			local shared = { marker = true } -- A's startVm marked it
			local leases: { [string]: boolean } = {}
			local stops = 0
			local function runner(id: string): SimSweep.Runner
				local one, _ = stubRunner("RUNNING")
				one.gcloud = function(args: { string }): (boolean, string)
					local verb = args[2] .. " " .. args[3]
					if verb == "instances stop" then
						stops += 1
					end
					return true, if verb == "instances describe" then "RUNNING" else ""
				end
				one.ctl = function(action: string): (boolean, string)
					if action == "lease" then
						leases[id] = true
					elseif action == "unmark" then
						shared.marker = false
					elseif action == "release" then
						leases[id] = nil
						local lines = {}
						for other in leases do
							table.insert(lines, `lease {other} 10 4242 1`)
						end
						table.insert(lines, if shared.marker then "marker 1" else "marker 0")
						table.insert(lines, "end")
						return true, table.concat(lines, "\n")
					end
					return true, ""
				end
				return one
			end
			SimSweep.withVm(runner("A"), "vm", "z", true, false, function(_ctx): number
				SimSweep.withVm(runner("B"), "vm", "z", true, false, function(_ctx2): number
					expect.truthy(leases.A and leases.B)
					return 0
				end, function(): number
					return 2
				end)
				expect.equal(stops, 0) -- B left while A still ran
				return 0
			end, function(): number
				return 2
			end)
			expect.equal(stops, 1)
			expect.equal(shared.marker, false)
		end
	)

	test(
		"T-105 leases: an unreadable release falls back to R-078 (stop only what this run started)",
		function()
			local r, rec = stubRunner("TERMINATED")
			withLeases(r, rec, {}, false)
			local inner = r.ctl :: (string) -> (boolean, string)
			r.ctl = function(action: string): (boolean, string)
				if action == "release" then
					return false, "ssh: connection reset"
				end
				return inner(action)
			end
			SimSweep.withVm(r, "vm", "z", true, false, function(_ctx): number
				return 0
			end, function(): number
				return 2
			end)
			expect.equal(count(rec.calls, "instances stop"), 1)
			-- running at the start (not ours) and the listing cut off: no stop
			local r2, rec2 = stubRunner("RUNNING")
			r2.ctl = function(_action: string): (boolean, string)
				return true, "lease x 1 4242 1\n" -- no end line
			end
			SimSweep.withVm(r2, "vm", "z", true, false, function(_ctx): number
				return 0
			end, function(): number
				return 2
			end)
			expect.equal(count(rec2.calls, "instances stop"), 0)
		end
	)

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
	-- T-112 (sim_sweep --shard / --merge-only / --gha).
	test(
		"T-112 shardSeeds: N = 1..20 shards cover every seed exactly once, contiguous, deterministic",
		function()
			for _, matches in { 1, 6, 7, 19, 20, 21, 60, 100 } do
				for n = 1, 20 do
					local seen: { [number]: number } = {}
					local prev = 0
					for k = 1, n do
						local mine = SimSweep.shardSeeds(3, matches, k, n)
						expect.equal(
							table.concat(mine, ","),
							table.concat(SimSweep.shardSeeds(3, matches, k, n), ","),
							"same split twice"
						)
						for _, s in mine do
							expect.equal(
								s,
								prev == 0 and 3 or prev + 1,
								`{matches}/{n} contiguous in shard order`
							)
							prev = s
							seen[s] = (seen[s] or 0) + 1
						end
						expect.truthy(#mine <= math.ceil(matches / n), `{matches}/{n} balanced`)
					end
					for s = 3, 3 + matches - 1 do
						expect.equal(seen[s], 1, `{matches}/{n}: seed {s} exactly once`)
					end
					local count = 0
					for _ in seen do
						count += 1
					end
					expect.equal(count, matches, `{matches}/{n}: no extra seeds`)
				end
			end
			local o = opts({ "--seed0", "5", "--matches", "10", "--shard", "2/3" })
			expect.equal(table.concat(SimSweep.seedList(o), ","), "9,10,11")
			expect.equal(SimSweep.workerDir(o, 4), "s2w4")
			expect.equal(SimSweep.workerDir(opts({}), 4), "w4")
		end
	)

	test("T-112 merged shards = the unsharded report + hash (6 matches; 1, 2, 3 and 6 shards)", function()
		local logs: { { seed: number, events: { any } } } = {}
		for _, m in twoMatches() do
			table.insert(logs, m)
		end
		for seed = 3, 6 do
			local rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = seed }, 2, "test")
			assert(rec.err == nil, rec.err)
			table.insert(logs, { seed = seed, events = MatchRecord.decodeAll(rec.lines) })
		end
		local bySeed: { [number]: { seed: number, events: { any } } } = {}
		for _, l in logs do
			bySeed[l.seed] = l
		end
		local whole = SimSweep.statsLines(logs)
		local wholeHash = SimSweep.reportHash(whole)
		for _, n in { 1, 2, 3, 6 } do
			-- Shards finish in any order; the merge job reads them back in folder order.
			local merged: { { seed: number, events: { any } } } = {}
			for k = n, 1, -1 do
				for _, s in SimSweep.shardSeeds(1, 6, k, n) do
					table.insert(merged, bySeed[s])
				end
			end
			expect.equal(#merged, 6, `{n} shards`)
			expect.equal(
				table.concat(SimSweep.statsLines(merged), "\n"),
				table.concat(whole, "\n"),
				`{n} shards`
			)
			expect.equal(SimSweep.reportHash(SimSweep.statsLines(merged)), wholeHash, `{n} shards hash`)
		end
		-- A missing shard changes the hash (the merge can't silently pass with a shard lost).
		local partial = {}
		for _, s in SimSweep.shardSeeds(1, 6, 1, 3) do
			table.insert(partial, bySeed[s])
		end
		expect.truthy(SimSweep.reportHash(SimSweep.statsLines(partial)) ~= wholeHash)
	end)

	test("T-112 parseArgs: --shard / --merge-only / --gha / --shards / --lane and their conflicts", function()
		local o = opts({ "--shard", "3/20", "--out", "x" })
		expect.equal(o.shard and o.shard.k, 3)
		expect.equal(o.shard and o.shard.n, 20)
		expect.equal(opts({ "--merge-only", "--out", "x" }).mergeOnly, true)
		local g = opts({ "--gha=probe-1", "--shards", "5", "--lane", "c" })
		expect.equal(g.gha, "probe-1")
		expect.equal(g.shards, 5)
		expect.equal(g.lane, "c")
		expect.equal(opts({ "--gha" }).gha, "")
		expect.equal(opts({ "--gha" }).shards, 20)
		for _, bad in
			{
				{ "--shard", "0/3" },
				{ "--shard", "4/3" },
				{ "--shard", "3" },
				{ "--shards", "21" },
				{ "--shards", "0" },
				{ "--lane", "d" },
				{ "--gha=bad label" },
				{ "--gha", "--host" },
				{ "--gha", "--shard", "1/2" },
				{ "--gha", "--out", "x" },
				{ "--gha", "--resume" },
				{ "--host", "--shard", "1/2" },
				{ "--merge-only" },
				{ "--merge-only", "--out", "x", "--shard", "1/2" },
			}
		do
			local r, err = SimSweep.parseArgs(bad)
			expect.equal(r, nil, table.concat(bad, " "))
			expect.truthy(type(err) == "string" and #err > 0, table.concat(bad, " "))
		end
	end)

	test(
		"T-112 validateOverrides: TuneList paths in range pass; unknown / out-of-range / non-number / pair order refused",
		function()
			expect.equal((SimSweep.validateOverrides({})), true)
			expect.equal((SimSweep.validateOverrides({ ["Spike.MinSpeed"] = 100 })), true)
			expect.equal(
				(SimSweep.validateOverrides({ ["Spike.MinSpeed"] = 100, ["Spike.MaxSpeed"] = 150 })),
				true
			)
			for _, bad in
				{
					{ ["Spike.NotAThing"] = 1 },
					{ ["Spike.MinSpeed"] = 1000 },
					{ ["Spike.MinSpeed"] = 1 },
					{ ["Spike.MinSpeed"] = "100" },
					{ ["Spike.MinSpeed"] = 0 / 0 },
					{ ["Spike.MinSpeed"] = math.huge },
					{ ["Spike.MaxSpeed"] = 50 }, -- below MinSpeed's default 60 (T-226: was MinSpeed 150 over MaxSpeed 140)
					{ ["Spike.MinSpeed"] = 120, ["Spike.MaxSpeed"] = 110 },
				} :: { any }
			do
				local ok, why = SimSweep.validateOverrides(bad)
				expect.equal(ok, false)
				expect.truthy(type(why) == "string" and #why > 0)
			end
			expect.equal((SimSweep.validateOverrides("{}")), false)
			expect.equal((SimSweep.validateOverrides({ 5 })), false)
		end
	)

	test("T-112 the scratch branch, label and gh dispatch argv are built by pure functions", function()
		expect.equal(SimSweep.laneOf("C:\\Users\\x\\Documents\\project-net-c"), "c")
		expect.equal(SimSweep.laneOf("C:/Users/x/Documents/project-net-b/"), "b")
		expect.equal(SimSweep.laneOf("C:\\Users\\x\\Documents\\project-net"), "a")
		expect.equal(SimSweep.ghaBranch("c", "abc1234", ""), "sweep/c/abc1234-1")
		local ls = "1111\trefs/heads/sweep/c/abc1234-1\n2222\trefs/heads/sweep/c/abc1234-3\n"
			.. "3333\trefs/heads/sweep/c/abc1234-12x\n4444\trefs/heads/sweep/b/abc1234-9\n"
		expect.equal(SimSweep.ghaBranch("c", "abc1234", ls), "sweep/c/abc1234-4")
		expect.equal(SimSweep.ghaLabel("sweep/c/abc1234-4"), "c-abc1234-4")
		local o = opts({
			"--gha",
			"--matches",
			"60",
			"--seed0",
			"7",
			"--fps",
			"30",
			"--latency",
			"0.1",
			"--arg",
			"stillpoint=0",
			"--shards",
			"12",
		})
		expect.equal(
			table.concat(
				SimSweep.ghaDispatchArgs(o, "sweep/c/abc1234-4", "c-abc1234-4", '{"Spike.MinSpeed":100}'),
				" "
			),
			"workflow run sim-sweep.yml --ref sweep/c/abc1234-4 -f seed0=7 -f matches=60 -f length=set -f fps=30 "
				.. "-f team=6 -f difficulty= -f args=latency=0.1 stillpoint=0 "
				.. CRN
				.. ' -f overrides={"Spike.MinSpeed":100} -f shards=12 -f label=c-abc1234-4'
		)
		-- Every -f name is a workflow input.
		local yml = require("@lune/fs").readFile(".github/workflows/sim-sweep.yml")
		for _, kv in SimSweep.ghaInputs(o, "l", "{}") do
			expect.truthy(string.find(yml, "\n      " .. kv[1] .. ":\n", 1, true) ~= nil, kv[1])
		end
	end)

	test(
		"T-102 part 2: serveLines — pass quality from the set contact, styles counted, outside the hash",
		function()
			local BotTeam = require("../src/shared/BotTeam")
			local st = BotTeam.setterTarget(1)
			local function t(who: number, team: string, kind: string, serve: boolean, c: Vector3): any
				return {
					ev = "touch",
					who = who,
					team = team,
					kind = kind,
					serve = serve,
					accepted = true,
					contact = { c.X, c.Y, c.Z },
				}
			end
			local events = {
				t(1, "A", "Serve", true, Vector3.new(-62, 8, 0)),
				t(21, "B", "Receive", false, Vector3.new(40, 4, 0)),
				t(22, "B", "Set", false, st), -- quality 1
				t(1, "A", "Spike", true, Vector3.new(-62, 12, 0)), -- jump serve
				t(23, "B", "Receive", false, Vector3.new(40, 4, 0)),
				t(2, "A", "Receive", false, Vector3.new(-30, 4, 0)), -- back over: 0
				{ ev = "touch", who = 5, team = "A", kind = "Set", accepted = false, contact = { 0, 0, 0 } }, -- refused: skipped
			}
			local lines = SimSweep.serveLines({ { seed = 1, events = events } })
			local text = table.concat(lines, "\n")
			expect.truthy(string.find(text, "floaters 1, jump serves 1", 1, true) ~= nil, text)
			expect.truthy(string.find(text, "mean 0.500 over 2 passes (A -, B 0.500)", 1, true) ~= nil, text)
			-- Not in the hash: statsLines doesn't contain it.
			local stats = table.concat(SimSweep.statsLines({ { seed = 1, events = events } }), "\n")
			expect.equal(string.find(stats, "pass quality", 1, true), nil)
		end
	)
end
