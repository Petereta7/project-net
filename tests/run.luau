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
--     lune run tests/run --cache <plan>   T-123 part 2 amendment (tools/check_all's default): skip a test whose inputs
--                                         passed before (tests/TestCache: the shared content-hash result cache) and a
--                                         never-recorded test TestImpact didn't select; record every pass. The plan
--                                         (TestCache.decodePlan) carries each spec's static closure and selection.
--                                         `cached` / `unaffected` tests count in the summary line; CI and --full never
--                                         pass a plan. A test registered with `{ nocache = true }` (wall-clock budget
--                                         rows) always runs.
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
local TestCache = require("./TestCache")
local serde = require("@lune/serde")

local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end

type TestFn = () -> ()
type TestOpts = { slow: boolean?, nocache: boolean? }
type Spec = ((name: string, fn: TestFn, opts: TestOpts?) -> ()) -> ()

-- Flags go anywhere in the args; the first non-flag arg is the file-name substring filter.
local tier: "all" | "fast" | "slow" = "all"
local showTimes = false
local countOnly = false
local only: string? = nil
local shardK, shardN = 1, 1
local selectPath: string? = nil
local planPath: string? = nil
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
	elseif arg == "--cache" then
		planPath = args[ai]
		ai += 1
		assert(planPath ~= nil and planPath ~= "", "--cache wants a plan file")
	elseif string.sub(arg, 1, 2) == "--" then
		error(
			`unknown flag {arg} (known: --fast, --slow, --shard k/n, --times, --count, --select <file>, --cache <plan>)`
		)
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

-- --cache (T-123 part 2 amendment): the plan, the shared store, and the recording @lune/fs / @lune/process that every
-- module required from here on gets (Lune's own tables are read-only, so the global `require` is wrapped; relative
-- paths are re-based onto this file, so each module still loads once per process).
type CacheState = {
	plan: TestCache.Plan,
	store: TestCache.Store,
	hasher: TestCache.Hasher,
	hash: TestCache.Hash,
	current: TestCache.Record?,
}
local cache: CacheState? = nil
if planPath and not countOnly then
	local function sha(data: string): string
		return serde.hash("sha256", data)
	end
	local dir = TestCache.dir(process.env, process.os)
	if dir == nil then
		print("[tests] --cache: no cache dir (set PNET_TESTCACHE); running without the cache")
	else
		local hasher = TestCache.hasher(fs, sha)
		local state: CacheState = {
			plan = TestCache.decodePlan(fs.readFile(planPath)),
			store = TestCache.store(fs, dir, sha),
			hasher = hasher,
			hash = sha,
			current = nil,
		}
		cache = state
		local function sink(): TestCache.Record?
			return state.current
		end
		local cwd = process.cwd
		local recFs = TestCache.recordingFs(fs, cwd, sink, function(rec, kind, path, content)
			if not hasher.seen(kind, path, content) then
				TestCache.markNocache(rec, `{path} changed during the run`)
			end
		end)
		local recProcess = TestCache.recordingProcess(process, sink)
		local realRequire = require
		local hereDir = (string.match(TestCache.normalize(debug.info(1, "s")), "^(.*)/[^/]*$")) :: string
		local function relFromHere(target: string): string
			local tp, bp = string.split(target, "/"), string.split(hereDir, "/")
			local i = 1
			while i <= #tp and i <= #bp and string.lower(tp[i]) == string.lower(bp[i]) do
				i += 1
			end
			local rel: { string } = {}
			for _ = i, #bp do
				table.insert(rel, "..")
			end
			for j = i, #tp do
				table.insert(rel, tp[j])
			end
			local r = table.concat(rel, "/")
			return if string.sub(r, 1, 2) == ".." then r else "./" .. r
		end
		globals.require = function(path: string): any
			if path == "@lune/fs" then
				return recFs
			elseif path == "@lune/process" then
				return recProcess
			elseif string.sub(path, 1, 1) == "@" then
				return realRequire(path)
			end
			local callerDir = string.match(TestCache.normalize(debug.info(2, "s")), "^(.*)/[^/]*$") or "."
			return realRequire(relFromHere(TestCache.normalize(`{callerDir}/{path}`)))
		end
	end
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
local cachedCount, unaffectedCount = 0, 0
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

type Test = { name: string, fn: TestFn, slow: boolean, nocache: boolean, key: string }
type Loaded = {
	file: string,
	tests: { Test },
	loadErr: string?,
	loadSecs: number,
	slowAll: boolean,
	loadRec: TestCache.Record,
}

-- Pass 1: load every spec (registering is cheap), so the shard split sees the whole tier.
local loaded: { Loaded } = {}
for _, file in specFiles do
	local moduleName = string.sub(file, 1, -6) -- strip ".luau"
	local loadStart = os.clock()
	local tests: { Test } = {}
	local seen: { [string]: number } = {}
	local loadRec = TestCache.newRecord()
	if cache then
		cache.current = loadRec
	end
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
			table.insert(tests, {
				name = name,
				fn = fn,
				slow = opts ~= nil and opts.slow == true,
				nocache = opts ~= nil and opts.nocache == true,
				key = key,
			})
		end)
	end)
	if cache then
		cache.current = nil
	end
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
		loadRec = loadRec,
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
		-- --cache: skip a test whose recorded inputs are unchanged, or one never recorded that the change doesn't reach
		local rec: TestCache.Record? = nil
		local c = cache
		if c then
			local ps = c.plan.specs[file]
			local smoke = c.plan.smoke[file]
			local isSmoke = smoke == true or (type(smoke) == "table" and smoke[t.name] == true)
			local entry = c.store.entry(t.key)
			local hit = false
			if entry and not t.nocache and not isSmoke then
				local k = TestCache.key(t.key, entry, c.hasher.hashOf, c.hash)
				hit = k ~= nil and c.store.hit(k)
			end
			local decision = TestCache.decide({
				smoke = isSmoke,
				nocache = t.nocache or ps == nil or ps.nocache ~= nil,
				selected = ps == nil or ps.selected,
				hasEntry = entry ~= nil,
				hit = hit,
			})
			if decision == "cached" then
				cachedCount += 1
				print(`  CACHED  {t.name}`)
				continue
			elseif decision == "unaffected" then
				unaffectedCount += 1
				continue
			end
			rec = TestCache.newRecord()
			if t.nocache then
				TestCache.markNocache(rec :: TestCache.Record, "marked nocache")
			elseif ps == nil then
				TestCache.markNocache(rec :: TestCache.Record, "not in the plan")
			elseif ps.nocache then
				TestCache.markNocache(rec :: TestCache.Record, ps.nocache)
			end
			c.current = rec
		end
		ran += 1
		local t0 = os.clock()
		local ok, err = pcall(t.fn)
		local secs = os.clock() - t0
		local notCached = "" -- --cache: why a pass wasn't recorded
		if c then
			c.current = nil
			local r = rec :: TestCache.Record
			local ps = c.plan.specs[file]
			local why = r.nocache or (if l.loadRec.nocache then `load: {l.loadRec.nocache}` else nil)
			if ok and why == nil and ps then
				local deps = TestCache.deps(ps.files, ps.trees, l.loadRec, r)
				local k = TestCache.key(t.key, deps, c.hasher.hashOf, c.hash)
				if k == nil then
					why = "a dep can't be hashed"
				elseif not c.store.save(t.key, deps, k, secs) then
					why = "the cache dir can't be written"
				end
			end
			if why then
				notCached = ` (not cached: {why})`
			end
		end
		table.insert(testTimes, { name = `{file} > {t.name}`, secs = secs, slow = t.slow })
		local tag = (if t.slow then " [slow]" else "")
			.. (if showTimes then string.format(" (%.2f s)", secs) else "")
			.. notCached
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

local skippedNote = (if skipped > 0 then `, {skipped} not run` else "")
	.. (if cache then `, {cachedCount} cached, {unaffectedCount} unaffected` else "")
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
