--!strict
-- T-190: coder-loop watchdog (tests/Watchdog): the heartbeat parse, the failure signature, the restart decision table
-- (alive / dead / stale heartbeat / long sleep / rate cap / STOP / moved / clean exit), the stuck-call threshold and the
-- alert rules, all with an injected clock; plus source rows that the loops write the heartbeat and the launchers start
-- the watchdog.
--
-- Mutations (each fails a row below): Stale `>` -> `>=` or dropping the declared-sleep exemption (stale rows); the
-- StuckCall `>` -> `>=` (threshold row); dropping the killedClaude guard (kill-once row); RestartCap `>=` -> `>` (cap
-- row); the window prune `<` -> `<=` (cap expiry row); alertable() returning true for usage limits (usage-limit row);
-- the failing hold dropped (dead + failing row); mayAlert's AlertRepeat ignored (dedupe row); `exit` honoured while
-- the PID is alive (exit-but-alive row); killLoop false on a stale alive loop (stale row).

local fs = require("@lune/fs")

local Watchdog = require("./Watchdog")
local expect = require("./expect")

local T0 = 1_800_000_000

local function beat(fields: { [string]: any }): Watchdog.Beat
	local lines = { "lane=C", "pid=4242", "dir=C:\\clones\\project-net-c" }
	table.insert(lines, `time={fields.time or T0}`)
	table.insert(lines, `state={fields.state or "sleep"}`)
	for _, k in { "until", "claudeStart", "jobPid", "failSig", "failRun" } do
		if fields[k] ~= nil then
			table.insert(lines, `{k}={fields[k]}`)
		end
	end
	local b = Watchdog.parseBeat(table.concat(lines, "\n"))
	assert(b, "test beat parses")
	return b
end

local function input(
	now: number,
	b: Watchdog.Beat?,
	alive: boolean,
	extra: { [string]: any }?
): Watchdog.Input
	local e = extra or {}
	return { now = now, beat = b, loopAlive = alive, stop = e.stop == true, movedTo = e.movedTo }
end

local function kinds(d: Watchdog.Decision): string
	local out = {}
	for _, a in d.actions do
		table.insert(out, a.kind)
	end
	return table.concat(out, ",")
end

return function(test)
	test(
		"parseBeat: fields, CRLF, junk lines; missing time / state or an unknown state = no heartbeat",
		function()
			local b = Watchdog.parseBeat(
				"lane=B\r\npid=77\r\ndir=C:\\x\r\ntime=123\r\nstate=run\r\nclaudeStart=100\r\njobPid=88\r\n"
					.. "failSig=error: login expired\r\nfailRun=3\r\n# junk\r\n"
			)
			assert(b)
			expect.equal(b.lane, "B")
			expect.equal(b.pid, 77)
			expect.equal(b.dir, "C:\\x")
			expect.equal(b.time, 123)
			expect.equal(b.state, "run")
			expect.equal(b.claudeStart, 100)
			expect.equal(b.jobPid, 88)
			expect.equal(b.failSig, "error: login expired")
			expect.equal(b.failRun, 3)
			local s = Watchdog.parseBeat("time=5\nstate=sleep\nuntil=900\n")
			assert(s)
			expect.equal(s.untilTime, 900)
			expect.equal(s.failRun, 0, "no failRun = 0")
			expect.equal(s.failSig, nil)
			expect.equal(Watchdog.parseBeat(nil), nil, "no file")
			expect.equal(Watchdog.parseBeat(""), nil, "empty (half-written)")
			expect.equal(Watchdog.parseBeat("pid=1\nstate=run\n"), nil, "no time")
			expect.equal(Watchdog.parseBeat("time=1\n"), nil, "no state")
			expect.equal(Watchdog.parseBeat("time=1\nstate=dancing\n"), nil, "unknown state")
			expect.equal(Watchdog.parseBeat("time=-1\nstate=run\n"), nil, "negative time")
			local bad = Watchdog.parseBeat("time=1\nstate=run\npid=abc\nfailRun=x\n")
			assert(bad)
			expect.equal(bad.pid, nil, "non-numeric pid")
			expect.equal(bad.failRun, 0, "non-numeric failRun")
		end
	)

	test("failureSig: the error line, digits folded, same cause = same sig; empty; capped length", function()
		local a =
			Watchdog.failureSig("starting\nError: 401 Unauthorized - please run /login (req 88812)\nmore")
		local b =
			Watchdog.failureSig("starting\nError: 401 Unauthorized - please run /login (req 90001)\nmore")
		expect.equal(a, "error: # unauthorized - please run /login (req #)")
		expect.equal(a, b, "request ids drop out")
		expect.equal(
			Watchdog.failureSig("just some text\nsecond"),
			"just some text",
			"no error line -> first line"
		)
		expect.equal(Watchdog.failureSig(""), "empty output")
		expect.equal(Watchdog.failureSig(nil), "empty output")
		expect.equal(Watchdog.failureSig("  \n\t\n"), "empty output")
		expect.equal(Watchdog.failureSig("\239\187\191"), "empty output", "a lone BOM (PS 5.1 UTF8) is empty")
		expect.equal(Watchdog.failureSig("\239\187\191Error: x"), "error: x", "BOM stripped")
		expect.equal(#Watchdog.failureSig("error " .. string.rep("x", 500)), Watchdog.SigMax)
		expect.equal(Watchdog.failureSig("Error:   a\t\tb"), "error: a b", "spaces folded")
	end)

	test(
		"alertable: usage / rate limits and turn limits are not (the loop's backoff waits them out)",
		function()
			expect.equal(Watchdog.alertable("error: # unauthorized - please run /login"), true)
			expect.equal(Watchdog.alertable("claude usage limit reached|#"), false)
			expect.equal(Watchdog.alertable("error: rate limit exceeded"), false)
			expect.equal(Watchdog.alertable('{"type":"error","error":{"type":"overloaded_error"}}'), false)
			expect.equal(Watchdog.alertable("error: reached max turns (#)"), false)
			expect.equal(Watchdog.alertable(nil), false)
			expect.equal(Watchdog.alertable(""), false)
		end
	)

	test(
		"decide: no heartbeat / STOP / moved / clean exit = no action, even when the loop is dead",
		function()
			local mem = Watchdog.newMemory()
			local dead = beat({ time = T0 - 5000, state = "run", claudeStart = T0 - 5000 })
			expect.equal(kinds(Watchdog.decide("C", input(T0, nil, false), mem)), "", "never ran here")
			expect.equal(
				kinds(Watchdog.decide("C", input(T0, dead, false, { stop = true }), mem)),
				"",
				"STOP"
			)
			local moved = Watchdog.decide("C", input(T0, dead, false, { movedTo = "LAPTOP" }), mem)
			expect.equal(kinds(moved), "", "moved")
			expect.equal(moved.reason, "lane moved to LAPTOP")
			expect.equal(
				kinds(
					Watchdog.decide("C", input(T0, beat({ state = "exit", time = T0 - 99999 }), false), mem)
				),
				"",
				"clean exit (Ctrl+C / STOP / MaxIter)"
			)
			-- STOP also holds a stuck call: no kill either.
			local stuck = beat({ time = T0, state = "run", claudeStart = T0 - 99999, jobPid = 9 })
			expect.equal(
				kinds(Watchdog.decide("C", input(T0, stuck, true, { stop = true }), mem)),
				"",
				"STOP + stuck"
			)
		end
	)

	test(
		"decide: alive with a fresh heartbeat = nothing; an exit beat with the PID alive is not trusted",
		function()
			local mem = Watchdog.newMemory()
			expect.equal(kinds(Watchdog.decide("C", input(T0, beat({ time = T0 - 30 }), true), mem)), "")
			expect.equal(
				kinds(Watchdog.decide("C", input(T0, beat({ time = T0 - 30, state = "exit" }), true), mem)),
				"",
				"exit + alive + fresh: still nothing to do"
			)
			local ex = Watchdog.decide("C", input(T0, beat({ time = T0 - 3000, state = "exit" }), true), mem)
			expect.equal(kinds(ex), "restart", "exit + alive + stale: a hung process, not an exit")
		end
	)

	test(
		"decide: loop process gone -> restart (no kill of a loop that is gone; the leftover claude job is)",
		function()
			local mem = Watchdog.newMemory()
			local d = Watchdog.decide("C", input(T0, beat({ time = T0 - 10 }), false), mem)
			expect.equal(kinds(d), "restart")
			expect.equal(d.reason, "loop process gone")
			expect.equal(d.actions[1].killLoop, false)
			expect.equal(d.actions[1].killJob, nil, "sleeping: no claude job")
			local r = Watchdog.decide(
				"C",
				input(T0, beat({ time = T0 - 10, state = "run", claudeStart = T0 - 20, jobPid = 555 }), false),
				mem
			)
			expect.equal(kinds(r), "restart")
			expect.equal(r.actions[1].killJob, 555, "window closed mid-call: its claude job goes too")
		end
	)

	test(
		"decide: stale heartbeat at the 20 min edge; a declared long sleep is not stale until it ends",
		function()
			local mem = Watchdog.newMemory()
			local S = Watchdog.Stale
			local at = beat({ time = T0 - S, state = "run", claudeStart = T0 - S })
			expect.equal(
				kinds(Watchdog.decide("C", input(T0, at, true), mem)),
				"",
				"exactly Stale old: fresh"
			)
			local over = beat({ time = T0 - S - 1, state = "start" })
			local d = Watchdog.decide("C", input(T0, over, true), mem)
			expect.equal(kinds(d), "restart", "Stale + 1 s: stale")
			expect.equal(d.reason, "heartbeat stale")
			expect.equal(d.actions[1].killLoop, true, "the hung loop is killed first")
			local sleeping = beat({ time = T0 - 3 * S, state = "sleep", ["until"] = T0 + 1 })
			expect.equal(
				kinds(Watchdog.decide("C", input(T0, sleeping, true), mem)),
				"",
				"inside a declared wait"
			)
			local ended = beat({ time = T0 - S - 1, state = "sleep", ["until"] = T0 })
			expect.equal(
				kinds(Watchdog.decide("C", input(T0, ended, true), mem)),
				"restart",
				"the wait ended"
			)
			local noUntil = beat({ time = T0 - S - 1, state = "sleep" })
			expect.equal(
				kinds(Watchdog.decide("C", input(T0, noUntil, true), mem)),
				"restart",
				"sleep without until"
			)
		end
	)

	test(
		"decide: stuck claude call killed past 60 min, once per call; a new call can be killed again",
		function()
			local mem = Watchdog.newMemory()
			local K = Watchdog.StuckCall
			local at = beat({ time = T0 - 5, state = "run", claudeStart = T0 - K, jobPid = 321 })
			expect.equal(kinds(Watchdog.decide("C", input(T0, at, true), mem)), "", "exactly 60 min: not yet")
			local over = beat({ time = T0 - 5, state = "run", claudeStart = T0 - K - 1, jobPid = 321 })
			local d = Watchdog.decide("C", input(T0, over, true), mem)
			expect.equal(kinds(d), "kill_claude")
			expect.equal(d.actions[1].killJob, 321)
			expect.equal(d.reason, "claude call running 60 min")
			Watchdog.remember(mem, d, over, T0)
			expect.equal(mem.killedClaude, T0 - K - 1)
			expect.equal(
				kinds(Watchdog.decide("C", input(T0 + 120, over, true), mem)),
				"",
				"the same call: killed once"
			)
			local nextCall =
				beat({ time = T0 + 4000, state = "run", claudeStart = T0 + 4000 - K - 1, jobPid = 322 })
			expect.equal(
				kinds(Watchdog.decide("C", input(T0 + 4000, nextCall, true), mem)),
				"kill_claude",
				"a later call"
			)
			local sleeping =
				beat({ time = T0 - 5, state = "sleep", claudeStart = T0 - 2 * K, ["until"] = T0 + 60 })
			expect.equal(
				kinds(Watchdog.decide("C", input(T0, sleeping, true), mem)),
				"",
				"not running: no kill"
			)
		end
	)

	test(
		"decide: rate cap 3 restarts an hour, then one alert and no restart; frees up after the hour",
		function()
			local mem = Watchdog.newMemory()
			local dead = beat({ time = T0 - 10 })
			local t = T0
			for n = 1, 3 do
				local d = Watchdog.decide("C", input(t, dead, false), mem)
				expect.equal(kinds(d), "restart", `restart {n}`)
				Watchdog.remember(mem, d, dead, t)
				t += Watchdog.TickSeconds
			end
			local capped = Watchdog.decide("C", input(t, dead, false), mem)
			expect.equal(kinds(capped), "alert", "4th in the hour: alert")
			expect.equal(capped.actions[1].key, "cap")
			expect.truthy(string.find(capped.actions[1].message or "", "Coder C: restarted 3 times", 1, true))
			expect.equal(capped.reason, "loop process gone; held: restart cap")
			Watchdog.remember(mem, capped, dead, t)
			t += Watchdog.TickSeconds
			expect.equal(
				kinds(Watchdog.decide("C", input(t, dead, false), mem)),
				"",
				"held, alert not repeated"
			)
			-- the first restart was at T0: the window frees one slot at exactly T0 + RestartWindow
			local free = T0 + Watchdog.RestartWindow
			expect.equal(
				kinds(Watchdog.decide("C", input(free - 1, dead, false), mem)),
				"",
				"1 s before the hour"
			)
			expect.equal(
				kinds(Watchdog.decide("C", input(free, dead, false), mem)),
				"restart",
				"the oldest aged out"
			)
			Watchdog.remember(mem, Watchdog.decide("C", input(free, dead, false), mem), dead, free)
			expect.equal(#mem.restarts, 3, "pruned to the window (T0 dropped, the new one added)")
		end
	)

	test(
		"decide: the same alertable failure 5 times -> alert once (6 h), no restart while it holds",
		function()
			local mem = Watchdog.newMemory()
			local sig = "error: # unauthorized - please run /login"
			local four = beat({ time = T0 - 10, failSig = sig, failRun = 4 })
			expect.equal(
				kinds(Watchdog.decide("C", input(T0, four, true), mem)),
				"",
				"4 in a row: nothing yet"
			)
			local five = beat({ time = T0 - 10, failSig = sig, failRun = 5 })
			local d = Watchdog.decide("C", input(T0, five, true), mem)
			expect.equal(kinds(d), "alert")
			expect.equal(d.actions[1].key, "fail:" .. sig)
			expect.truthy(
				string.find(d.actions[1].message or "", "the same failure 5 times in a row", 1, true)
			)
			expect.equal(d.reason, "alive, failing")
			Watchdog.remember(mem, d, five, T0)
			expect.equal(kinds(Watchdog.decide("C", input(T0 + 120, five, true), mem)), "", "dedupe")
			local deadFive = beat({ time = T0 - 10, failSig = sig, failRun = 6 })
			local held = Watchdog.decide("C", input(T0 + 240, deadFive, false), mem)
			expect.equal(kinds(held), "", "dead + failing: held, no restart")
			expect.equal(held.reason, "loop process gone; held: same failure x6")
			local later = Watchdog.decide("C", input(T0 + Watchdog.AlertRepeat, deadFive, false), mem)
			expect.equal(kinds(later), "alert", "repeated after AlertRepeat")
			local other = beat({ time = T0 - 10, failSig = "error: network unreachable", failRun = 5 })
			expect.equal(
				kinds(Watchdog.decide("C", input(T0 + 300, other, true), mem)),
				"alert",
				"another cause: new key"
			)
		end
	)

	test("decide: usage-limit streaks never alert or hold; a dead loop with one still restarts", function()
		local mem = Watchdog.newMemory()
		local usage = beat({ time = T0 - 10, failSig = "claude usage limit reached|#", failRun = 20 })
		expect.equal(kinds(Watchdog.decide("C", input(T0, usage, true), mem)), "", "alive")
		expect.equal(kinds(Watchdog.decide("C", input(T0, usage, false), mem)), "restart", "dead")
	end)

	test("remember: alert / restart / kill bookkeeping; memory is per lane", function()
		local mem = Watchdog.newMemory()
		mem.restarts = { T0 - Watchdog.RestartWindow - 1, T0 - 10 }
		Watchdog.remember(mem, { reason = "x", actions = {} }, nil, T0)
		expect.equal(#mem.restarts, 1, "old restart pruned")
		local other = Watchdog.newMemory()
		expect.equal(#other.restarts, 0, "fresh memory is independent")
	end)

	test("HUMAN.md line: appended at the end of 'Needs human action', before the next section", function()
		local line = Watchdog.humanLine("Coder B: x", "2026-12-04 23:50:00 local")
		expect.equal(line, "- [ ] (T-190 / coder watchdog, 2026-12-04 23:50:00 local) Coder B: x")
		local text =
			"# Human\n\n## Needs human action\n<!-- c -->\n- [ ] one\n- [ ] two\n\n## Feel notes\n- n\n"
		expect.equal(
			Watchdog.insertHumanLine(text, "L"),
			"# Human\n\n## Needs human action\n<!-- c -->\n- [ ] one\n- [ ] two\nL\n\n## Feel notes\n- n\n"
		)
		expect.equal(Watchdog.insertHumanLine("# H\n", "L"), "# H\nL\n", "no section: end of file")
		expect.equal(Watchdog.insertHumanLine("# H", "L"), "# H\nL\n", "no trailing newline")
		expect.equal(Watchdog.insertHumanLine("## Needs human action\n", "L"), "## Needs human action\nL\n")
	end)

	test("source rows: the loops write the heartbeat; the launchers start the watchdog detached", function()
		local ps = fs.readFile("tools/coder-loop.ps1")
		expect.truthy(string.find(ps, '$Beat = ".cache\\heartbeat-$Lane"', 1, true), "ps1 heartbeat path")
		for _, s in
			{
				'Write-Beat "run"',
				'Write-Beat "sleep"',
				'Write-Beat "exit"',
				"jobPid = $jobPid",
				"Update-Failure $out",
			}
		do
			expect.truthy(string.find(ps, s, 1, true), `ps1: {s}`)
		end
		local sh = fs.readFile("tools/coder-loop.sh")
		for _, s in
			{ "BEAT=.cache/heartbeat-$LANE", "beat exit", 'beat run "claudeStart=', 'beat sleep "until=' }
		do
			expect.truthy(string.find(sh, s, 1, true), `sh: {s}`)
		end
		for _, f in { "tools/start.ps1", "tools/start-b.ps1" } do
			expect.truthy(string.find(fs.readFile(f), '"coder-watchdog.ps1") -Detach', 1, true), f)
		end
		expect.truthy(
			string.find(fs.readFile("tools/coder-watchdog.ps1"), "Win32_Process", 1, true),
			"detached via WMI"
		)
	end)
end
