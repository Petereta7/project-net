--!strict
-- A-066 follow-up: refresh tests/ShardTimes.luau, the per-test times the time-balanced `tests/run --shard` split uses.
-- Runs the slow tier as 3 parallel `tests/run --slow --shard k/3 --times` processes (the same load as tools/test_all,
-- so the times are measured the way they're used), reads every test's time, and writes the table. Refuses to write
-- when a process fails or when the table would miss a slow test. Run it after adding or re-marking a slow test, then
-- run stylua on the result and commit it.
--
-- Usage: lune run tools/shard_times
local fs = require("@lune/fs")
local process = require("@lune/process")
local task = require("@lune/task")
local DateTime = require("@lune/datetime")
local ShardPlan = require("../tests/ShardPlan")
local TestAll = require("../tests/TestAll")

local N = TestAll.SLOW_SHARDS
local OUT = "tests/ShardTimes.luau"

local outs: { string } = {}
local codes: { number } = {}
local pending = N
for k = 1, N do
	task.spawn(function()
		local res = process.exec("lune", { "run", "tests/run", "--slow", "--shard", `{k}/{N}`, "--times" })
		outs[k] = res.stdout .. res.stderr
		codes[k] = res.code
		pending -= 1
	end)
end
print(`shard_times: running the slow tier as {N} parallel shards with --times ...`)
while pending > 0 do
	task.wait(0.5)
end

local times: { [string]: number } = {}
local slowPassed = 0
local bad = false
for k = 1, N do
	local t, failedLines = ShardPlan.parseTimes(outs[k])
	local s = TestAll.parseSummary(outs[k])
	if codes[k] ~= 0 or failedLines > 0 or s == nil then
		print(`shard_times: shard {k}/{N} failed (exit {codes[k]}, {failedLines} FAIL lines); not writing`)
		print(string.sub(outs[k], -1500))
		bad = true
		continue
	end
	slowPassed += (s :: TestAll.Summary).passed
	for key, secs in t do
		times[key] = secs
	end
end
if bad then
	process.exit(1)
end
local n = 0
for _ in times do
	n += 1
end
if n ~= slowPassed then
	print(`shard_times: read {n} test times but the shards passed {slowPassed} tests; not writing`)
	process.exit(1)
end

local _, loads = ShardPlan.assign(
	(function()
		local keys = {}
		for key in times do
			table.insert(keys, key)
		end
		return keys
	end)(),
	times,
	N
)
local total = 0
for _, secs in times do
	total += secs
end
local stamp = DateTime.now():formatLocalTime("%Y-%m-%d %H:%M")
fs.writeFile(
	OUT,
	ShardPlan.render(
		times,
		`{n} slow tests, {string.format("%.0f", total)} s in all, measured {stamp} (3 parallel shards)`
	)
)
local parts: { string } = {}
for k, secs in loads do
	table.insert(parts, string.format("%d/%d %.1f s", k, N, secs))
end
print(
	`shard_times: wrote {OUT}: {n} tests, {string.format("%.1f", total)} s; balanced loads {table.concat(
		parts,
		", "
	)}`
)
