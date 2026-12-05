--!strict
-- A-066: the pure half of tools/test_all (tests/TestAll): the plan, the summary parsers and the pass / fail verdict,
-- including the coverage check (the processes' "passed" counts must add up to the plain `tests/run` count).

local TestAll = require("./TestAll")
local expect = require("./expect")

local function sum(
	passed: number,
	failed: number,
	notRun: number,
	cached: number?,
	unaffected: number?,
	pending: number?
): TestAll.Summary
	return {
		files = 93,
		passed = passed,
		failed = failed,
		notRun = notRun,
		cached = cached or 0,
		unaffected = unaffected or 0,
		pending = pending or 0,
	}
end

-- A clean run over a 100-test suite: 70 fast, 30 slow split 10 / 10 / 10.
local function clean(): { TestAll.Result }
	return {
		{ name = "fast", code = 0, summary = sum(70, 0, 30), secs = 40 },
		{ name = "slow 1/3", code = 0, summary = sum(10, 0, 90), secs = 60 },
		{ name = "slow 2/3", code = 0, summary = sum(10, 0, 90), secs = 75 },
		{ name = "slow 3/3", code = 0, summary = sum(10, 0, 90), secs = 50 },
	}
end
local COUNT: TestAll.Count = { files = 93, registered = 100, failedToLoad = 0 }

local function hasReason(why: { string }, needle: string): boolean
	for _, line in why do
		if string.find(line, needle, 1, true) then
			return true
		end
	end
	return false
end

return function(test)
	test("parseSummary reads tests/run's last line, with and without 'not run'", function()
		local s = TestAll.parseSummary(
			"...\n  PASS  x\n\n[tests] 93 spec file(s), 812 passed, 0 failed, 275 not run, tier fast, 41.2 s\n"
		)
		assert(s)
		expect.equal(s.files, 93)
		expect.equal(s.passed, 812)
		expect.equal(s.failed, 0)
		expect.equal(s.notRun, 275)
		local all = TestAll.parseSummary(
			"[tests] 93 spec file(s), 1087 passed, 2 failed, tier all, 400.0 s\n\nFailures:"
		)
		assert(all)
		expect.equal(all.passed, 1087)
		expect.equal(all.failed, 2)
		expect.equal(all.notRun, 0)
		expect.equal(TestAll.parseSummary("thread 'main' panicked"), nil)
	end)

	test(
		"T-195: parseSummary reads 'pending'; judge counts pending rows as accounted for, not as dropped",
		function()
			local s = TestAll.parseSummary(
				"[tests] 93 spec file(s), 68 passed, 0 failed, 30 not run, 2 pending, tier fast, 3.0 s\n"
			)
			assert(s)
			expect.equal(s.passed, 68)
			expect.equal(s.notRun, 30)
			expect.equal(s.pending, 2)
			local none =
				TestAll.parseSummary("[tests] 93 spec file(s), 12 passed, 0 failed, tier all, 3.0 s\n")
			assert(none)
			expect.equal(none.pending, 0)
			-- two of the 70 fast tests are pending: listed by the fast process, not run, not dropped
			local run = clean()
			run[1].summary = sum(68, 0, 30, 0, 0, 2)
			local ok, why = TestAll.judge(run, COUNT, 0)
			expect.truthy(ok, table.concat(why, "; "))
			-- the mutation: a pending row the processes don't report is a dropped test
			run[1].summary = sum(68, 0, 30)
			ok, why = TestAll.judge(run, COUNT, 0)
			expect.equal(ok, false)
			expect.truthy(hasReason(why, "coverage: the processes passed 98 tests, the plain count is 100"))
		end
	)

	test("parseCount reads the --count line", function()
		local c = TestAll.parseCount("\n[tests] 93 spec file(s), 1087 registered, 0 failed to load\n")
		assert(c)
		expect.equal(c.registered, 1087)
		expect.equal(c.files, 93)
		expect.equal(c.failedToLoad, 0)
		expect.equal(TestAll.parseCount("[tests] 93 spec file(s), 1087 passed, 0 failed"), nil)
	end)

	test("plan: the fast tier + the slow tier as 3 shards; count runs nothing", function()
		local p = TestAll.plan()
		expect.equal(#p, 4)
		expect.equal(table.concat(p[1].args, " "), "run tests/run --fast")
		for k = 1, 3 do
			expect.equal(table.concat(p[k + 1].args, " "), `run tests/run --slow --shard {k}/3`)
		end
		expect.equal(table.concat(TestAll.countArgs(), " "), "run tests/run --count")
	end)

	test("judge: a clean run passes; slowest is the longest process", function()
		local ok, why = TestAll.judge(clean(), COUNT, 0)
		expect.truthy(ok, table.concat(why, "; "))
		expect.equal(#why, 0)
		local slow = TestAll.slowest(clean())
		assert(slow)
		expect.equal(slow.name, "slow 2/3")
	end)

	test("judge coverage: a dropped or a doubled test fails even when every process exits 0", function()
		-- A shard split that loses a test: shard 3 runs 9, the dropped one is "not run" everywhere.
		local dropped = clean()
		dropped[4].summary = sum(9, 0, 91)
		local ok, why = TestAll.judge(dropped, COUNT, 0)
		expect.equal(ok, false)
		expect.truthy(hasReason(why, "coverage: the processes passed 99 tests, the plain count is 100"))
		-- Overlapping shards: one test runs in two shards.
		local doubled = clean()
		doubled[3].summary = sum(11, 0, 89)
		ok, why = TestAll.judge(doubled, COUNT, 0)
		expect.equal(ok, false)
		expect.truthy(hasReason(why, "passed 101 tests"))
		-- A plan without shard 3 at all (the mutation: SLOW_SHARDS processes not all spawned).
		local short = clean()
		table.remove(short, 4)
		ok, why = TestAll.judge(short, COUNT, 0)
		expect.equal(ok, false)
		expect.truthy(hasReason(why, "coverage"))
	end)

	test("judge: a failing, crashed or empty process fails the run", function()
		local failing = clean()
		failing[2] = { name = "slow 1/3", code = 1, summary = sum(9, 1, 90), secs = 60 }
		local ok, why = TestAll.judge(failing, COUNT, 0)
		expect.equal(ok, false)
		expect.truthy(hasReason(why, "slow 1/3: 1 failed (exit 1)"))

		local crashed = clean()
		crashed[1] = { name = "fast", code = 1, summary = nil, secs = 3 }
		ok, why = TestAll.judge(crashed, COUNT, 0)
		expect.equal(ok, false)
		expect.truthy(hasReason(why, 'fast: no "[tests]" summary line'))

		-- A shard with 0 tests, even if the sum still adds up.
		local empty = clean()
		empty[2].summary = sum(20, 0, 80)
		empty[3].summary = sum(0, 0, 100)
		ok, why = TestAll.judge(empty, COUNT, 0)
		expect.equal(ok, false)
		expect.truthy(hasReason(why, "slow 2/3: ran 0 tests"))

		-- A process that sees a different suite (a spec file appeared mid-run).
		local other = clean()
		other[1].summary = sum(70, 0, 31)
		ok, why = TestAll.judge(other, COUNT, 0)
		expect.equal(ok, false)
		expect.truthy(hasReason(why, "fast: sees 101 tests"))
	end)

	test("judge: a crashed count or a spec that fails to load fails the run", function()
		local ok, why = TestAll.judge(clean(), nil, 1)
		expect.equal(ok, false)
		expect.truthy(hasReason(why, "count: no"))
		ok, why = TestAll.judge(clean(), { files = 93, registered = 100, failedToLoad = 1 }, 1)
		expect.equal(ok, false)
		expect.truthy(hasReason(why, "failed to load"))
	end)

	test(
		"T-123 part 2: --select goes to every process; a process may run 0 selected tests, the run may not",
		function()
			for _, p in TestAll.plan(nil, ".cache/checks/select.txt") do
				local n = #p.args
				expect.equal(`{p.args[n - 1]} {p.args[n]}`, "--select .cache/checks/select.txt", p.name)
			end
			expect.equal(
				table.concat(TestAll.countArgs(".cache/checks/select.txt"), " "),
				"run tests/run --count --select .cache/checks/select.txt"
			)
			-- 17 selected, all fast: the slow shards run nothing
			local results: { TestAll.Result } = {
				{ name = "fast", code = 0, summary = sum(17, 0, 0), secs = 3 },
				{ name = "slow 1/3", code = 0, summary = sum(0, 0, 17), secs = 1 },
				{ name = "slow 2/3", code = 0, summary = sum(0, 0, 17), secs = 1 },
				{ name = "slow 3/3", code = 0, summary = sum(0, 0, 17), secs = 1 },
			}
			local count: TestAll.Count = { files = 2, registered = 17, failedToLoad = 0 }
			local ok, why = TestAll.judge(results, count, 0, true)
			expect.equal(ok, true, table.concat(why, "; "))
			-- without the selection flag the same run is refused (the old rule stands for the full suite)
			local okFull, whyFull = TestAll.judge(results, count, 0)
			expect.equal(okFull, false)
			expect.truthy(hasReason(whyFull, "ran 0 tests"))
			-- coverage still holds over the selection, and an empty selection is refused
			results[1] = { name = "fast", code = 0, summary = sum(16, 0, 1), secs = 3 }
			local okShort, whyShort = TestAll.judge(results, count, 0, true)
			expect.equal(okShort, false)
			expect.truthy(hasReason(whyShort, "coverage"))
			local empty: { TestAll.Result } = {
				{ name = "fast", code = 0, summary = sum(0, 0, 0), secs = 1 },
			}
			local okEmpty, whyEmpty =
				TestAll.judge(empty, { files = 0, registered = 0, failedToLoad = 0 }, 0, true)
			expect.equal(okEmpty, false)
			expect.truthy(hasReason(whyEmpty, "0 tests selected"))
		end
	)

	test(
		"T-123 amendment: parseSummary reads cached / unaffected; plan passes --cache to every test process",
		function()
			local s = TestAll.parseSummary(
				"[tests] 93 spec file(s), 12 passed, 0 failed, 30 not run, 50 cached, 8 unaffected, tier fast, 3.0 s\n"
			)
			assert(s)
			expect.equal(s.passed, 12)
			expect.equal(s.notRun, 30)
			expect.equal(s.cached, 50)
			expect.equal(s.unaffected, 8)
			local plain =
				TestAll.parseSummary("[tests] 93 spec file(s), 12 passed, 0 failed, tier all, 3.0 s\n")
			assert(plain)
			expect.equal(plain.cached, 0)
			expect.equal(plain.unaffected, 0)
			local p = TestAll.plan(nil, nil, ".cache/checks/plan.txt")
			expect.equal(#p, 4)
			expect.equal(table.concat(p[1].args, " "), "run tests/run --fast --cache .cache/checks/plan.txt")
			expect.equal(
				table.concat(p[4].args, " "),
				"run tests/run --slow --shard 3/3 --cache .cache/checks/plan.txt"
			)
			expect.equal(
				table.concat(TestAll.countArgs(), " "),
				"run tests/run --count",
				"the count is the whole suite"
			)
		end
	)

	test(
		"T-123 amendment judge: passed + cached + unaffected = the plain count; nothing run at all fails",
		function()
			-- 100 tests: fast 20 passed + 40 cached + 10 unaffected; the slow shards 10 each, two of them partly cached
			local runs: { TestAll.Result } = {
				{ name = "fast", code = 0, summary = sum(20, 0, 30, 40, 10), secs = 5 },
				{ name = "slow 1/3", code = 0, summary = sum(10, 0, 90), secs = 60 },
				{ name = "slow 2/3", code = 0, summary = sum(0, 0, 90, 10, 0), secs = 1 },
				{ name = "slow 3/3", code = 0, summary = sum(4, 0, 90, 3, 3), secs = 20 },
			}
			local ok, why = TestAll.judge(runs, COUNT, 0, true)
			expect.truthy(ok, table.concat(why, "; "))
			-- a cached test counted twice / lost
			local lost = table.clone(runs)
			lost[3] = { name = "slow 2/3", code = 0, summary = sum(0, 0, 90, 9, 0), secs = 1 }
			ok, why = TestAll.judge(lost, COUNT, 0, true)
			expect.equal(ok, false)
			expect.truthy(hasReason(why, "coverage: the processes passed 99 tests"))
			expect.truthy(hasReason(why, "slow 2/3: sees 99 tests"))
			-- everything cached and unaffected: the smoke set always runs, so 0 run means something is wrong
			local none: { TestAll.Result } = {
				{ name = "fast", code = 0, summary = sum(0, 0, 30, 60, 10), secs = 1 },
				{ name = "slow 1/3", code = 0, summary = sum(0, 0, 90, 10, 0), secs = 1 },
				{ name = "slow 2/3", code = 0, summary = sum(0, 0, 90, 10, 0), secs = 1 },
				{ name = "slow 3/3", code = 0, summary = sum(0, 0, 90, 10, 0), secs = 1 },
			}
			ok, why = TestAll.judge(none, COUNT, 0, true)
			expect.equal(ok, false)
			expect.truthy(hasReason(why, "ran 0 tests"))
		end
	)
end
