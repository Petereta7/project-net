--!strict
-- A-066: the full local check as parallel Lune processes. Runs `tests/run --fast`, `tests/run --slow --shard k/3`
-- (k = 1..3) and `tests/run --count` at the same time, prints each process's summary line and time and the slowest
-- one, and exits 1 if any process fails, any test process runs 0 tests, or the "passed" counts don't add up to the
-- plain `lune run tests/run` count (the --count process). Same tests as a plain run, in parallel; it satisfies
-- CLAUDE.md's pre-commit `lune run tests/run` (A-066). `--fast` alone is for the edit loop, never the pre-commit check.
--
-- Usage: lune run tools/test_all [--select <file> | --cache <plan>]
--   --select  T-123 part 2: only the tests a `tests/run --select` file lists (check_all --host's affected mode); the
--             same parallel processes and the same coverage rule, over the selected tests.
--   --cache   T-123 part 2 amendment (check_all's default): every process gets `--cache <plan>` (tests/TestCache: tests
--             whose inputs already passed are "cached", never-recorded tests the change doesn't reach "unaffected");
--             the coverage rule counts passed + cached + unaffected against the plain count of the whole suite.
-- Each process's full output goes to .cache/test_all/<name>.log; a failing process's failure list is printed here.
local fs = require("@lune/fs")
local process = require("@lune/process")
local task = require("@lune/task")
local DateTime = require("@lune/datetime")
local TestAll = require("../tests/TestAll")

local select: string? = nil
local cachePlan: string? = nil
if #process.args == 2 and process.args[1] == "--select" and process.args[2] ~= "" then
	select = process.args[2]
elseif #process.args == 2 and process.args[1] == "--cache" and process.args[2] ~= "" then
	cachePlan = process.args[2]
elseif #process.args > 0 then
	print(
		"usage: lune run tools/test_all [--select <file> | --cache <plan>]   (no arguments: the whole suite)"
	)
	process.exit(2)
end

local function nowSecs(): number
	return DateTime.now().unixTimestampMillis / 1000
end

local LOG_DIR = ".cache/test_all"
fs.writeDir(LOG_DIR)

local function logName(name: string): string
	return (string.gsub(name, "[^%w]+", "-"))
end

local t0 = nowSecs()
local results: { TestAll.Result } = {}
local outputs: { [string]: string } = {}
local count: TestAll.Count? = nil
local countCode = -1
local pending = 0

local function spawnProc(
	name: string,
	args: { string },
	done: (code: number, out: string, secs: number) -> ()
)
	pending += 1
	task.spawn(function()
		local start = nowSecs()
		local res = process.exec("lune", args)
		local out = res.stdout .. res.stderr
		fs.writeFile(
			`{LOG_DIR}/{logName(name)}.log`,
			`$ lune {table.concat(args, " ")}\n{out}exit {res.code}\n`
		)
		done(res.code, out, nowSecs() - start)
		pending -= 1
	end)
end

local procs = TestAll.plan(nil, select, cachePlan)
print(
	`test_all: {#procs} test processes + 1 count process, logs in {LOG_DIR}/{if select
		then ` (selection {select})`
		elseif cachePlan then ` (result cache, plan {cachePlan})`
		else ""}`
)
for i, p in procs do
	spawnProc(p.name, p.args, function(code, out, secs)
		results[i] = { name = p.name, code = code, summary = TestAll.parseSummary(out), secs = secs }
		outputs[p.name] = out
	end)
end
spawnProc("count", TestAll.countArgs(select), function(code, out)
	count = TestAll.parseCount(out)
	countCode = code
	outputs.count = out
end)
while pending > 0 do
	task.wait(0.2)
end
local wall = nowSecs() - t0

for _, r in results do
	local s = r.summary
	local line = if s
		then string.format(
			"%d passed, %d failed, %d not run%s%s (%d spec files)",
			s.passed,
			s.failed,
			s.notRun,
			if cachePlan then string.format(", %d cached, %d unaffected", s.cached, s.unaffected) else "",
			if s.pending > 0 then string.format(", %d pending", s.pending) else "",
			s.files
		)
		else "no summary line"
	print(string.format("  %-10s %6.1f s  exit %d  %s", r.name, r.secs, r.code, line))
end
local c = count
print(
	if c
		then string.format("  %-10s %d tests registered in %d spec files", "count", c.registered, c.files)
		else `  count      no count line (exit {countCode})`
)
local slow = TestAll.slowest(results)
if slow then
	print(string.format("test_all: slowest process %s %.1f s, wall %.1f s", slow.name, slow.secs, wall))
end

local ok, why = TestAll.judge(results, count, countCode, select ~= nil or cachePlan ~= nil)
if ok then
	local passed, cached, unaffected, pending = 0, 0, 0, 0
	for _, r in results do
		local s = r.summary :: TestAll.Summary
		passed += s.passed
		cached += s.cached
		unaffected += s.unaffected
		pending += s.pending
	end
	local pendingNote = if pending > 0 then ` + {pending} pending` else ""
	if cachePlan then
		print(
			`test_all: PASS  {passed} passed + {cached} cached + {unaffected} unaffected{pendingNote} = the plain count ({passed + cached + unaffected + pending})`
		)
	else
		print(
			`test_all: PASS  {passed} passed{pendingNote} = the {if select then "selected" else "plain"} count`
		)
	end
	process.exit(0)
end
print("test_all: FAIL")
for _, line in why do
	print(`  - {line}`)
end
for _, r in results do
	local out = outputs[r.name]
	local failuresAt = out and string.find(out, "\nFailures:\n", 1, true)
	if r.code ~= 0 and out then
		print(`\n[{r.name}] {if failuresAt then string.sub(out, failuresAt + 1) else string.sub(out, -2000)}`)
	end
end
process.exit(1)
