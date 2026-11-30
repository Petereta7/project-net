--!strict
-- Lune test runner (T-003, tiers T-093). Usage:
--     lune run tests/run                  everything (what CLAUDE.md runs before every commit; CI runs the same set)
--     lune run tests/run --fast           the fast tier, for the edit loop (every test not marked slow)
--     lune run tests/run --slow           only the tests marked slow (CI's second, parallel job)
--     lune run tests/run --times          also print each test's time, the per-file times and the 10 slowest tests
--     lune run tests/run --shard 2/3      the 2nd of 3 time-balanced parts of the selected tests (CI splits the slow tier)
--     lune run tests/run --count          load every spec, print how many tests are registered, run none (A-066's
--                                         coverage check in tools/test_all)
--     lune run tests/run <substring>      only the spec files whose name contains it (works with every flag)
--     lune run tests/run --select <file>  only the tests the file lists (T-123 part 2, tools/check_all's affected mode):
--                                         one entry per line, `X.spec.luau` = every test in it, `X.spec.luau > name` =
--                                         that one test. Unlisted tests aren't counted at all (not "not run"); an entry
--                                         that names no spec file / no test fails the run. Works with every flag.
--
-- Discovers every `tests/*.spec.luau`, runs it, prints PASS/FAIL per test and exits 1 on any failure.
--
-- Spec format: a spec module returns a function that receives `test(name, fn, opts?)` and registers its tests:
--     return function(test)
--         test("adds", function() expect.equal(1 + 1, 2) end)
--         test("a 100-rally sim row", function() ... end, { slow = true })
--     end
-- `--fast` and `--slow` together cover every test exactly once, and so do the shards 1/n .. n/n of one tier, so CI's
-- parallel jobs still run the whole suite. The shards are time-balanced (A-066 follow-up): every spec is loaded first,
-- then the tier's tests are split greedy longest-first by tests/ShardTimes.luau (tests/ShardPlan; a test the table
-- doesn't list costs the table's median). Refresh the table with `lune run tools/shard_times` after adding a slow
-- test. Every spec file must keep at least one fast test (a smoke row), so a break in any module still shows in the fast tier:
-- a file whose tests are all marked slow fails the run, in every tier.
--
-- Roblox datatypes: Lune's `@lune/roblox` provides real Vector3/CFrame/etc. They are injected into the global
-- environment here, before any spec (and thus any src module) is required, so shared modules can use `Vector3`
-- exactly as in Roblox. `typeof` already reports "Vector3" for them in Lune.
--
-- Requires: src modules use relative string requires (`require("./Config")`), which both Roblox and Lune
-- resolve relative to the requiring file (see Q-001). Specs require src via `require("../src/shared/X")`.

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox") :: any
local ShardPlan = require("./ShardPlan")
local ShardTimes = require("./ShardTimes") :: { [string]: number }

local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end

type TestFn = () -> ()
type TestOpts = { slow: boolean? }
type Spec = ((name: string, fn: TestFn, opts: TestOpts?) -> ()) -> ()

-- Flags go anywhere in the args; the first non-flag arg is the file-name substring filter.
local tier: "all" | "fast" | "slow" = "all"
local showTimes = false
local countOnly = false
local only: string? = nil
local shardK, shardN = 1, 1
local selectPath: string? = nil
local args = process.args
local ai = 1
while ai <= #args do
	local arg = args[ai]
	ai += 1
	if arg == "--shard" then
		local spec = args[ai] or ""
		ai += 1
		local k, n = string.match(spec, "^(%d+)/(%d+)$")
		shardK, shardN = tonumber(k) or 0, tonumber(n) or 0
		assert(
			shardN >= 1 and shardK >= 1 and shardK <= shardN,
			`--shard wants k/n with 1 <= k <= n, got "{spec}"`
		)
	elseif arg == "--fast" or arg == "--slow" then
		local want: "fast" | "slow" = if arg == "--fast" then "fast" else "slow"
		assert(tier == "all" or tier == want, "--fast and --slow together: drop both to run everything")
		tier = want
	elseif arg == "--times" then
		showTimes = true
	elseif arg == "--count" then
		countOnly = true
	elseif arg == "--select" then
		selectPath = args[ai]
		ai += 1
		assert(selectPath ~= nil and selectPath ~= "", "--select wants a file")
	elseif string.sub(arg, 1, 2) == "--" then
		error(`unknown flag {arg} (known: --fast, --slow, --shard k/n, --times, --count, --select <file>)`)
	elseif only == nil then
		only = arg
	end
end

-- `lune run tests/run` resolves this script relative to the CWD, so read the dir the same way.
local TESTS_DIR = "tests"

-- --select: file -> true (every test) or { [test name] = true }
local selection: { [string]: true | { [string]: boolean } }? = nil
if selectPath then
	local sel: { [string]: true | { [string]: boolean } } = {}
	for _, raw in string.split(fs.readFile(selectPath), "\n") do
		local line = (string.gsub(raw, "^%s*(.-)%s*$", "%1"))
		if line ~= "" then
			local file, name = string.match(line, "^(.-) > (.+)$")
			if file == nil then
				sel[line] = true
			elseif sel[file] ~= true then
				local names = (sel[file] or {}) :: { [string]: boolean }
				names[name :: string] = true
				sel[file :: string] = names
			end
		end
	end
	selection = sel
end

local specFiles = {}
for _, entry in fs.readDir(TESTS_DIR) do
	if
		string.sub(entry, -10) == ".spec.luau"
		and (only == nil or string.find(entry, only, 1, true) ~= nil)
		and (selection == nil or selection[entry] ~= nil)
	then
		table.insert(specFiles, entry)
	end
end
table.sort(specFiles)

local passed, failed, skipped = 0, 0, 0
local registered = 0 -- every test the spec files register, in every tier (--count prints it)
local failures: { string } = {}
-- os.clock is Luau's monotonic high-resolution timer (wall time, not CPU time), so these times move with machine load.
local fileTimes: { { file: string, secs: number, ran: number, slow: number } } = {}
local testTimes: { { name: string, secs: number, slow: boolean } } = {}
local runStart = os.clock()

local function fail(line: string, shown: string)
	failed += 1
	table.insert(failures, line)
	print(shown)
end

type Test = { name: string, fn: TestFn, slow: boolean, key: string }
type Loaded = { file: string, tests: { Test }, loadErr: string?, loadSecs: number, slowAll: boolean }

-- Pass 1: load every spec (registering is cheap), so the shard split sees the whole tier.
local loaded: { Loaded } = {}
for _, file in specFiles do
	local moduleName = string.sub(file, 1, -6) -- strip ".luau"
	local loadStart = os.clock()
	local tests: { Test } = {}
	local seen: { [string]: number } = {}
	local loadOk, loadErr = pcall(function()
		local spec = (require :: any)("./" .. moduleName) :: Spec
		assert(type(spec) == "function", "spec must return function(test)")
		spec(function(name: string, fn: TestFn, opts: TestOpts?)
			assert(type(name) == "string" and type(fn) == "function", "test(name, fn, opts?)")
			assert(opts == nil or type(opts) == "table", `test "{name}": opts must be a table`)
			-- A repeated name in one file gets " #2", " #3" in its key, so every test has its own shard.
			local key = ShardPlan.key(file, name)
			seen[key] = (seen[key] or 0) + 1
			if seen[key] > 1 then
				key ..= ` #{seen[key]}`
			end
			table.insert(tests, { name = name, fn = fn, slow = opts ~= nil and opts.slow == true, key = key })
		end)
	end)
	-- the tier rule looks at every test in the file, selected or not
	local slowAll = #tests > 0
	for _, t in tests do
		slowAll = slowAll and t.slow
	end
	local names = if selection then selection[file] else nil
	if type(names) == "table" then
		local kept: { Test } = {}
		local found: { [string]: boolean } = {}
		for _, t in tests do
			if names[t.name] then
				found[t.name] = true
				table.insert(kept, t)
			end
		end
		for name in names do
			if not found[name] and loadOk then
				loadOk, loadErr = false, `--select names a test the file doesn't register: "{name}"`
			end
		end
		tests = kept
	end
	table.insert(loaded, {
		file = file,
		tests = tests,
		loadErr = if loadOk then nil else tostring(loadErr),
		loadSecs = os.clock() - loadStart,
		slowAll = slowAll,
	})
end

-- a --select entry that names no spec file fails the run (a stale smoke name must not pass silently)
local missingSelected: { string } = {}
if selection then
	local present: { [string]: boolean } = {}
	for _, f in specFiles do
		present[f] = true
	end
	for f in selection do
		if not present[f] and (only == nil or string.find(f, only, 1, true) ~= nil) then
			table.insert(missingSelected, f)
		end
	end
	table.sort(missingSelected)
end

local function inTier(t: Test): boolean
	return not ((tier == "fast" and t.slow) or (tier == "slow" and not t.slow))
end

-- The time-balanced shard split over the tier's tests (A-066 follow-up; nil = one shard, run them all).
local shardOf: { [string]: number }? = nil
local shardLoads: { number } = {}
if shardN > 1 and not countOnly then
	local keys: { string } = {}
	for _, l in loaded do
		if l.loadErr == nil then
			for _, t in l.tests do
				if inTier(t) then
					table.insert(keys, t.key)
				end
			end
		end
	end
	shardOf, shardLoads = ShardPlan.assign(keys, ShardTimes, shardN)
end

for _, f in missingSelected do
	fail(`{f}: --select names a spec file that doesn't exist`, `\n{f}\n  FAIL  (select) no such spec file`)
end

-- Pass 2: run.
for _, l in loaded do
	local file, tests = l.file, l.tests
	if not countOnly then
		print(`\n{file}`)
	end
	local fileStart = os.clock() - l.loadSecs
	if l.loadErr ~= nil then
		fail(`{file}: failed to load: {l.loadErr}`, `  FAIL  (load) {l.loadErr}`)
		continue
	end

	registered += #tests
	if countOnly then
		continue
	end

	local slowCount = 0
	for _, t in tests do
		if t.slow then
			slowCount += 1
		end
	end
	if l.slowAll then
		fail(
			`{file}: every test is marked slow; keep at least one fast smoke test (T-093)`,
			"  FAIL  (tiers) every test is marked slow; keep at least one fast smoke test (T-093)"
		)
	end

	local ran = 0
	for _, t in tests do
		if not inTier(t) or (shardOf ~= nil and shardOf[t.key] ~= shardK) then
			skipped += 1
			continue
		end
		ran += 1
		local t0 = os.clock()
		local ok, err = pcall(t.fn)
		local secs = os.clock() - t0
		table.insert(testTimes, { name = `{file} > {t.name}`, secs = secs, slow = t.slow })
		local tag = (if t.slow then " [slow]" else "")
			.. (if showTimes then string.format(" (%.2f s)", secs) else "")
		if ok then
			passed += 1
			print(`  PASS  {t.name}{tag}`)
		else
			fail(`{file} > {t.name}: {err}`, `  FAIL  {t.name}{tag}\n        {err}`)
		end
	end
	table.insert(fileTimes, { file = file, secs = os.clock() - fileStart, ran = ran, slow = slowCount })
end

if countOnly then
	print(
		string.format(
			"\n[tests] %d spec file(s), %d registered, %d failed to load",
			#specFiles,
			registered,
			failed
		)
	)
	if failed > 0 then
		print("\nFailures:")
		for _, line in failures do
			print(`  - {line}`)
		end
		process.exit(1)
	end
	process.exit(0)
end

local total = os.clock() - runStart
local where = if shardN > 1 then `tier {tier} shard {shardK}/{shardN}` else `tier {tier}`
if showTimes then
	table.sort(fileTimes, function(a, b)
		return a.secs > b.secs
	end)
	print(`\n[times] per spec file ({where}), slowest first:   secs  ran  marked slow`)
	for _, f in fileTimes do
		print(string.format("  %7.2f  %4d  %3d  %s", f.secs, f.ran, f.slow, f.file))
	end
	table.sort(testTimes, function(a, b)
		return a.secs > b.secs
	end)
	if #shardLoads > 0 then
		local parts: { string } = {}
		for k, secs in shardLoads do
			table.insert(parts, string.format("%d/%d %.1f s", k, shardN, secs))
		end
		print(`\n[times] predicted shard loads (tests/ShardTimes): {table.concat(parts, ", ")}`)
	end
	print("\n[times] 10 slowest tests:")
	for i = 1, math.min(10, #testTimes) do
		local t = testTimes[i]
		print(string.format("  %7.2f  %s%s", t.secs, t.name, if t.slow then " [slow]" else ""))
	end
end

local skippedNote = if skipped > 0 then `, {skipped} not run` else ""
print(
	string.format(
		"\n[tests] %d spec file(s), %d passed, %d failed%s, %s, %.1f s",
		#specFiles,
		passed,
		failed,
		skippedNote,
		where,
		total
	)
)
if failed > 0 then
	print("\nFailures:")
	for _, line in failures do
		print(`  - {line}`)
	end
	process.exit(1)
end
