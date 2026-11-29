--!strict
-- A-066: the full local check as parallel Lune processes. Runs `tests/run --fast`, `tests/run --slow --shard k/3`
-- (k = 1..3) and `tests/run --count` at the same time, prints each process's summary line and time and the slowest
-- one, and exits 1 if any process fails, any test process runs 0 tests, or the "passed" counts don't add up to the
-- plain `lune run tests/run` count (the --count process). Same tests as a plain run, in parallel; it satisfies
-- CLAUDE.md's pre-commit `lune run tests/run` (A-066). `--fast` alone is for the edit loop, never the pre-commit check.
--
-- Usage: lune run tools/test_all
-- Each process's full output goes to .cache/test_all/<name>.log; a failing process's failure list is printed here.
local fs = require("@lune/fs")
local process = require("@lune/process")
local task = require("@lune/task")
local DateTime = require("@lune/datetime")
local TestAll = require("../tests/TestAll")

if #process.args > 0 then
	print("usage: lune run tools/test_all   (no arguments: it always runs the whole suite)")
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

local procs = TestAll.plan()
print(`test_all: {#procs} test processes + 1 count process, logs in {LOG_DIR}/`)
for i, p in procs do
	spawnProc(p.name, p.args, function(code, out, secs)
		results[i] = { name = p.name, code = code, summary = TestAll.parseSummary(out), secs = secs }
		outputs[p.name] = out
	end)
end
spawnProc("count", TestAll.countArgs(), function(code, out)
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
			"%d passed, %d failed, %d not run (%d spec files)",
			s.passed,
			s.failed,
			s.notRun,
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

local ok, why = TestAll.judge(results, count, countCode)
if ok then
	local passed = 0
	for _, r in results do
		passed += (r.summary :: TestAll.Summary).passed
	end
	print(`test_all: PASS  {passed} passed = the plain count`)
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
