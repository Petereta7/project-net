--!strict
-- A-066: the pure half of tools/test_all (the full local check as parallel Lune processes). Which processes run, how
-- their `[tests]` summary lines are read, and when the combined run counts as a pass. tools/test_all spawns the
-- processes; tests/TestAll.spec.luau holds the rows.
--
-- The plan: the fast tier, the slow tier as 3 shards, and a `--count` process that loads every spec and counts the
-- registered tests without running them (the plain `lune run tests/run` count). The run passes only if every process
-- exits 0, every test process runs at least one test, every test process sees the same suite, and the four "passed"
-- counts add up to the plain count (so no test is skipped or run twice by the tier / shard split).
--
-- T-123 part 2: with a selection file (tools/check_all's affected mode) every process gets `--select <file>`, so the
-- count is the selected tests' count and the same coverage rule holds over them. A tier / shard may then hold none of
-- the selected tests, so "ran 0 tests" is allowed per process (judge's `selected`), but not for the run as a whole.
--
-- T-123 part 2 amendment: with a cache plan (`--cache <plan>`, tools/check_all's default) every process skips the tests
-- the shared result cache vouches for ("cached") and the never-recorded ones the change doesn't reach ("unaffected").
-- The coverage rule then reads passed + cached + unaffected = the plain count: every registered test is accounted for
-- exactly once. The count process loads the whole suite (no plan, no selection).
--
-- T-195: a test registered `{ pending = "R-### ..." }` (a ready check for owed work) is listed, never run. Its process
-- reports it as "N pending", and the coverage rule counts it as accounted for (passed + cached + unaffected + pending).

local TestAll = {}

export type Proc = { name: string, args: { string } }
export type Summary = {
	files: number,
	passed: number,
	failed: number,
	notRun: number,
	cached: number,
	unaffected: number,
	pending: number,
}
export type Count = { files: number, registered: number, failedToLoad: number }
export type Result = { name: string, code: number, summary: Summary?, secs: number }

TestAll.SLOW_SHARDS = 3

-- The test processes (the count process is separate: see countArgs).
-- `select`: a `tests/run --select` file (nil = the whole suite). `cachePlan`: a `tests/run --cache` plan.
function TestAll.plan(shards: number?, select: string?, cachePlan: string?): { Proc }
	local n = shards or TestAll.SLOW_SHARDS
	local procs: { Proc } = { { name = "fast", args = { "run", "tests/run", "--fast" } } }
	for k = 1, n do
		table.insert(
			procs,
			{ name = `slow {k}/{n}`, args = { "run", "tests/run", "--slow", "--shard", `{k}/{n}` } }
		)
	end
	if select then
		for _, p in procs do
			table.insert(p.args, "--select")
			table.insert(p.args, select)
		end
	end
	if cachePlan then
		for _, p in procs do
			table.insert(p.args, "--cache")
			table.insert(p.args, cachePlan)
		end
	end
	return procs
end

function TestAll.countArgs(select: string?): { string }
	if select then
		return { "run", "tests/run", "--count", "--select", select }
	end
	return { "run", "tests/run", "--count" }
end

-- tests/run's last line: "[tests] 93 spec file(s), 812 passed, 0 failed, 275 not run, tier fast, 41.2 s".
-- Returns nil when the line is missing (the process crashed before the end).
function TestAll.parseSummary(out: string): Summary?
	local files, passed, failed =
		string.match(out, "%[tests%] (%d+) spec file%(s%), (%d+) passed, (%d+) failed")
	if files == nil then
		return nil
	end
	local rest = string.match(out, "%[tests%] %d+ spec file%(s%), %d+ passed, %d+ failed([^\n]*)") or ""
	local notRun = string.match(rest, "^, (%d+) not run")
	local cached = string.match(rest, ", (%d+) cached")
	local unaffected = string.match(rest, ", (%d+) unaffected")
	local pending = string.match(rest, ", (%d+) pending")
	return {
		files = tonumber(files) :: number,
		passed = tonumber(passed) :: number,
		failed = tonumber(failed) :: number,
		notRun = tonumber(notRun or "0") :: number,
		cached = tonumber(cached or "0") :: number,
		unaffected = tonumber(unaffected or "0") :: number,
		pending = tonumber(pending or "0") :: number,
	}
end

-- `tests/run --count`'s line: "[tests] 93 spec file(s), 1087 registered, 0 failed to load".
function TestAll.parseCount(out: string): Count?
	local files, registered, bad =
		string.match(out, "%[tests%] (%d+) spec file%(s%), (%d+) registered, (%d+) failed to load")
	if files == nil then
		return nil
	end
	return {
		files = tonumber(files) :: number,
		registered = tonumber(registered) :: number,
		failedToLoad = tonumber(bad) :: number,
	}
end

-- The verdict. `count` is the parsed count process (nil = it crashed), `countCode` its exit code.
-- Returns ok and the reasons it isn't (empty when ok).
-- `selected`: the run used a selection file or a cache plan (a process may then run 0 tests; the run as a whole may
-- not).
function TestAll.judge(
	results: { Result },
	count: Count?,
	countCode: number,
	selected: boolean?
): (boolean, { string })
	local why: { string } = {}
	if count == nil then
		table.insert(why, `count: no "[tests] ... registered" line (exit {countCode})`)
	elseif countCode ~= 0 or count.failedToLoad > 0 then
		table.insert(why, `count: {count.failedToLoad} spec file(s) failed to load (exit {countCode})`)
	end
	local sumPassed = 0 -- passed, or vouched for by the cache plan (cached / unaffected), or pending (T-195)
	local sumRan = 0
	for _, r in results do
		local s = r.summary
		if s == nil then
			table.insert(why, `{r.name}: no "[tests]" summary line (exit {r.code}): crashed?`)
			continue
		end
		sumPassed += s.passed + s.cached + s.unaffected + s.pending
		sumRan += s.passed + s.failed
		if r.code ~= 0 or s.failed > 0 then
			table.insert(why, `{r.name}: {s.failed} failed (exit {r.code})`)
		end
		if s.passed + s.failed == 0 and not selected then
			table.insert(why, `{r.name}: ran 0 tests`)
		end
		local sees = s.passed + s.failed + s.notRun + s.cached + s.unaffected + s.pending
		if count ~= nil and sees ~= count.registered then
			table.insert(why, `{r.name}: sees {sees} tests, the plain count is {count.registered}`)
		end
	end
	if selected and count ~= nil and count.registered == 0 then
		table.insert(why, "selection: 0 tests selected")
	end
	if selected and #results > 0 and sumRan == 0 then
		table.insert(why, "the run as a whole ran 0 tests (the smoke set always runs)")
	end
	if count ~= nil and sumPassed ~= count.registered then
		table.insert(
			why,
			`coverage: the processes passed {sumPassed} tests, the plain count is {count.registered}`
		)
	end
	return #why == 0, why
end

-- The slowest test process (its time is the run's wall time, give or take the spawn).
function TestAll.slowest(results: { Result }): Result?
	local best: Result? = nil
	for _, r in results do
		if best == nil or r.secs > best.secs then
			best = r
		end
	end
	return best
end

return TestAll
