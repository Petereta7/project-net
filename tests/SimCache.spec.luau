--!strict
-- T-123 part 3 (0c): tests/SimCache (the sim_sweep --phases baseline cache keyed by the sim's inputs): the input
-- lines, the closure, the key, the verify pick, the store folder and entry format, and an end-to-end run of
-- tools/sim_sweep (miss -> registered, hit -> checked + pointer, a corrupted cached log -> check fails, entry dropped).
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local SimCache = require("./SimCache")
local SimSweep = require("./SimSweep")
local TestImpact = require("./TestImpact")
local ImpactIO = require("../tools/ImpactIO")
local expect = require("./expect")

local function opts(args: { string }): SimSweep.Options
	local o, err = SimSweep.parseArgs(args)
	assert(o, err)
	return o
end

local function sha(s: string): string
	return serde.hash("sha256", s)
end

-- params files by name -> content hash (nil = unreadable)
local function files(map: { [string]: string }): (path: string) -> string?
	return function(path: string): string?
		local c = map[path]
		return if c then sha(c) else nil
	end
end

local function linesOf(args: { string }, map: { [string]: string }?): { string }
	local o = opts(args)
	local l, why = SimCache.inputLines(o, o.phases or 4, files(map or {}))
	assert(l, why)
	return l
end

local function same(a: { string }, b: { string }): boolean
	return table.concat(a, "\n") == table.concat(b, "\n")
end

local function graphOf(sources: { [string]: string }): TestImpact.Graph
	local paths: { string } = { "rokit.toml" }
	for p in sources do
		table.insert(paths, p)
	end
	return TestImpact.graph(sources, paths, nil)
end

local SIM_FIXTURE: { [string]: string } = {
	["tools/match_record.luau"] = 'local M = require("../tests/MatchSim")\nreturn M\n',
	["tests/MatchSim.luau"] = 'local C = require("../src/shared/Config")\nreturn C\n',
	["src/shared/Config.luau"] = "return { v = 1 }\n",
	["src/shared/Unrelated.luau"] = "return {}\n",
	["tools/sim_sweep.luau"] = 'local R = require("./match_record")\nreturn R\n',
}

return function(test)
	test(
		"T-123 0c: inputLines — workers / out / resume / sha don't count; seeds, fps, crn, options, phases do",
		function()
			local base = { "--phases", "4", "--matches", "60", "--seed0", "8500" }
			local a = linesOf(base)
			expect.equal(#a, 3 + 4)
			expect.equal(a[2], "seeds 8500-8559")
			expect.truthy(string.find(a[5], "phase=0.004167", 1, true) ~= nil, a[5])
			expect.truthy(string.find(a[4], "<DIR>", 1, true) ~= nil, a[4])
			expect.equal(opts(base).noCache, false)
			expect.equal(opts({ "--phases", "4", "--no-cache" }).noCache, true)
			expect.truthy(
				same(a, linesOf({ "--phases", "4", "--matches", "60", "--seed0", "8500", "--no-cache" }))
			)
			local b = linesOf({
				"--phases",
				"4",
				"--matches",
				"60",
				"--seed0",
				"8500",
				"--workers",
				"3",
				"--out",
				"x/y",
			})
			expect.truthy(same(a, b), "workers / out changed the key lines")
			expect.truthy(
				same(a, linesOf({ "--phases", "4", "--matches", "60", "--seed0", "8500", "--resume" }))
			)
			for _, other in
				{
					{ "--phases", "4", "--matches", "60", "--seed0", "8501" },
					{ "--phases", "4", "--matches", "61", "--seed0", "8500" },
					{ "--phases", "2", "--matches", "60", "--seed0", "8500" },
					{ "--phases", "4", "--matches", "60", "--seed0", "8500", "--fps", "30" },
					{ "--phases", "4", "--matches", "60", "--seed0", "8500", "--crn", "1" },
					{ "--phases", "4", "--matches", "60", "--seed0", "8500", "--length", "25" },
					{ "--phases", "4", "--matches", "60", "--seed0", "8500", "--difficulty", "0.5" },
					{ "--phases", "4", "--matches", "60", "--seed0", "8500", "--arg", "aimcommit=0.1" },
				}
			do
				expect.truthy(not same(a, linesOf(other)), table.concat(other, " "))
			end
		end
	)

	test(
		"T-123 0c: inputLines — params / teamparams by content, not by name; unreadable = no key",
		function()
			local j1 = '{"Bot.IntentBoard": 1}'
			local function l(p: string, map: { [string]: string }): { string }
				return linesOf(
					{ "--phases", "2", "--matches", "4", "--params", p, "--arg", "teamparams=t.json" },
					map
				)
			end
			local x = l("a.json", { ["a.json"] = j1, ["t.json"] = "{}" })
			local y = l("other/b.json", { ["other/b.json"] = j1, ["t.json"] = "{}" })
			expect.truthy(same(x, y), "same JSON under another name is the same input")
			expect.truthy(string.find(x[4], "params=#" .. sha(j1), 1, true) ~= nil, x[4])
			expect.truthy(string.find(x[4], "teamparams=#" .. sha("{}"), 1, true) ~= nil, x[4])
			local z = l("a.json", { ["a.json"] = '{"Bot.IntentBoard": 0}', ["t.json"] = "{}" })
			expect.truthy(not same(x, z), "an edited params file under the same name is another input")
			local w = l("a.json", { ["a.json"] = j1, ["t.json"] = '{"A": {}}' })
			expect.truthy(not same(x, w), "teamparams content counts")
			local o = opts({ "--phases", "2", "--params", "gone.json" })
			local none, why = SimCache.inputLines(o, 2, files({}))
			expect.equal(none, nil)
			expect.equal(why, "params=gone.json can't be read")
		end
	)

	test(
		"T-123 0c: inputFiles — match_record's closure + rokit.toml; a dynamic require = no cache",
		function()
			local fl, dirs, why = SimCache.inputFiles(graphOf(SIM_FIXTURE))
			assert(fl and dirs, why)
			expect.equal(
				table.concat(fl, " "),
				"rokit.toml src/shared/Config.luau tests/MatchSim.luau tools/match_record.luau"
			)
			expect.equal(#dirs, 0)
			local dyn = table.clone(SIM_FIXTURE)
			dyn["tests/MatchSim.luau"] = "local n = 'Config'\nlocal C = require(n)\nreturn C\n"
			local f2, _, why2 = SimCache.inputFiles(graphOf(dyn))
			expect.equal(f2, nil)
			expect.truthy(string.find(why2 or "", "dynamic require", 1, true) ~= nil, why2)
			local none = table.clone(SIM_FIXTURE)
			none["tools/match_record.luau"] = nil
			local f3, _, why3 = SimCache.inputFiles(graphOf(none))
			expect.equal(f3, nil)
			expect.truthy(string.find(why3 or "", "not in the require graph", 1, true) ~= nil, why3)
		end
	)

	test(
		"T-123 0c: the real closure — Config / MatchSim / BotBrain in, sweep / report / test code out",
		function()
			local g = ImpactIO.graph()
			assert(g, "git ls-files failed")
			local fl, _, why = SimCache.inputFiles(g)
			assert(fl, why)
			local set: { [string]: boolean } = {}
			for _, f in fl do
				set[f] = true
			end
			for _, f in
				{
					"tools/match_record.luau",
					"tests/MatchSim.luau",
					"tests/MatchRecord.luau",
					"src/shared/Config.luau",
					"src/shared/BotBrain.luau",
					"src/shared/TuneList.luau",
					"rokit.toml",
				}
			do
				expect.truthy(set[f], `{f} missing from the sim's inputs`)
			end
			for _, f in
				{
					"tools/sim_sweep.luau",
					"tests/PhaseSweep.luau",
					"tests/SimSweep.luau",
					"tests/SimCache.luau",
				}
			do
				expect.truthy(not set[f], `{f} is not a sim input (it can't change a log)`)
			end
		end
	)

	test(
		"T-123 0c: key — a byte in any input file changes it; a file outside the closure doesn't",
		function()
			local g = graphOf(SIM_FIXTURE)
			local fl, dirs = SimCache.inputFiles(g)
			assert(fl and dirs)
			local content: { [string]: string } = table.clone(SIM_FIXTURE)
			content["rokit.toml"] = 'lune = "1"\n'
			local function hashOf(kind: string, p: string): string?
				if kind ~= "file" then
					return nil
				end
				local c = content[p]
				return if c then sha(c) else nil
			end
			local lines = linesOf({ "--phases", "2", "--matches", "2" })
			local k1 = SimCache.key(lines, fl, dirs, hashOf, sha)
			assert(k1)
			expect.equal(SimCache.key(lines, fl, dirs, hashOf, sha), k1)
			content["src/shared/Unrelated.luau"] = "return { changed = true }\n"
			content["tools/sim_sweep.luau"] = "return 2\n"
			expect.equal(SimCache.key(lines, fl, dirs, hashOf, sha), k1)
			for _, p in
				{ "src/shared/Config.luau", "tests/MatchSim.luau", "tools/match_record.luau", "rokit.toml" }
			do
				local old = content[p]
				content[p] = old .. " "
				expect.truthy(SimCache.key(lines, fl, dirs, hashOf, sha) ~= k1, `{p} edit kept the key`)
				content[p] = old
			end
			expect.equal(SimCache.key(lines, fl, dirs, hashOf, sha), k1)
			local other = linesOf({ "--phases", "2", "--matches", "3" })
			expect.truthy(SimCache.key(other, fl, dirs, hashOf, sha) ~= k1)
			content["tests/MatchSim.luau"] = nil
			local none, _, why = SimCache.key(lines, fl, dirs, hashOf, sha)
			expect.equal(none, nil)
			expect.equal(why, "tests/MatchSim.luau can't be read")
			-- a folder read whole (path literal) is hashed as a tree
			local kd, manifest = SimCache.key(
				lines,
				fl,
				{ "tests/fixtures" },
				function(kind: string, p: string)
					return if kind == "tree" then "T" else hashOf(kind, p) or sha(p)
				end,
				sha
			)
			expect.truthy(kd ~= nil and manifest ~= nil)
			expect.equal((manifest :: { string })[#(manifest :: { string })], "t tests/fixtures T")
		end
	)

	test("T-123 0c: pickVerify — deterministic, in range, varies with the key", function()
		local seeds = { 8500, 8501, 8502, 8503, 8504, 8505, 8506, 8507 }
		local seen: { [string]: boolean } = {}
		local distinct = 0
		for i = 1, 64 do
			local key = sha(tostring(i))
			local s, p = SimCache.pickVerify(key, seeds, 4)
			local s2, p2 = SimCache.pickVerify(key, seeds, 4)
			expect.equal(s, s2)
			expect.equal(p, p2)
			expect.truthy(table.find(seeds, s) ~= nil and p >= 0 and p <= 3 and p == math.floor(p), `{s} {p}`)
			if not seen[`{s}/{p}`] then
				seen[`{s}/{p}`] = true
				distinct += 1
			end
		end
		expect.truthy(distinct >= 16, `only {distinct} distinct picks of 32`)
	end)

	test(
		"T-123 0c: dir — PNET_SIMCACHE, else next to the test cache (PNET_TESTCACHE doesn't move it)",
		function()
			expect.equal(SimCache.dir({ PNET_SIMCACHE = "D:\\x\\sc" }, "windows"), "D:/x/sc")
			expect.equal(
				SimCache.dir(
					{ LOCALAPPDATA = "C:\\Users\\u\\AppData\\Local", PNET_TESTCACHE = "E:/t" },
					"windows"
				),
				"C:/Users/u/AppData/Local/ProjectNET/simcache"
			)
			expect.equal(SimCache.dir({ HOME = "/home/u" }, "linux"), "/home/u/.cache/ProjectNET/simcache")
			expect.equal(SimCache.dir({}, "linux"), nil)
		end
	)

	test("T-123 0c: entry + pointer round trips; a torn or foreign entry is no entry", function()
		local e: SimCache.Entry =
			{ dir = "C:/r/.cache/sweeps/abc/s1-n60-f60-ph4", sha = "abc1234", seeds = "1-60", phases = 4 }
		local text = SimCache.encodeEntry("k1", e)
		local d = SimCache.decodeEntry("k1", text)
		assert(d)
		expect.equal(d.dir, e.dir)
		expect.equal(d.sha, e.sha)
		expect.equal(d.seeds, e.seeds)
		expect.equal(d.phases, 4)
		expect.equal(SimCache.decodeEntry("k2", text), nil)
		expect.equal(SimCache.decodeEntry("k1", string.sub(text, 1, 20)), nil)
		expect.equal(SimCache.pointerDir(SimCache.encodePointer("k1", e)), e.dir)
		expect.equal(SimCache.pointerDir("nothing"), nil)
		expect.equal(SimCache.absolute("C:\\a\\b", ".cache/x"), "C:/a/b/.cache/x")
		expect.equal(SimCache.absolute("C:/a/b/", "./x"), "C:/a/b/x")
		expect.equal(SimCache.absolute("C:/a", "D:\\y"), "D:/y")
		expect.equal(SimCache.absolute("/a", "/y"), "/y")
	end)

	test(
		"T-123 0c: end to end — miss + register, hit + check + pointer (--against / --same), corrupted log -> dropped",
		function()
			local root = `.cache/test-simcache-{process.os}-{math.random(1, 2 ^ 30)}`
			local store = `{root}/store`
			local env = { PNET_SIMCACHE = store }
			local function sweep(out: string, more: { string }?): (string, number)
				local args = {
					"run",
					"tools/sim_sweep",
					"--phases",
					"2",
					"--matches",
					"2",
					"--seed0",
					"5",
					"--length",
					"2",
					"--workers",
					"2",
					"--out",
					`{root}/{out}`,
				}
				for _, m in more or {} do
					table.insert(args, m)
				end
				local r = process.exec("lune", args, { env = env })
				return r.stdout .. r.stderr, r.code
			end
			local ok, err = pcall(function()
				local t1, c1 = sweep("a")
				expect.equal(c1, 0, t1)
				expect.truthy(string.find(t1, "%[sim cache%] inputs %x+ %(%d+ files%): MISS") ~= nil, t1)
				expect.truthy(string.find(t1, "[sim cache] registered inputs", 1, true) ~= nil, t1)
				expect.truthy(fs.isFile(`{root}/a/inputs.txt`))
				local t2, c2 = sweep("b", { "--workers", "1" })
				expect.equal(c2, 0, t2)
				expect.truthy(
					string.find(t2, "HIT .- check: seed %d+ phase %d re%-run bit%-identical") ~= nil,
					t2
				)
				expect.truthy(not fs.isDir(`{root}/b/p0`), "a hit runs no phases")
				expect.truthy(fs.isFile(`{root}/b/{SimCache.POINTER}`))
				local hashA =
					string.match(fs.readFile(`{root}/a/report.txt`), "phase report hashes: ([^\n]+)")
				local hashB =
					string.match(fs.readFile(`{root}/b/report.txt`), "phase report hashes: ([^\n]+)")
				expect.truthy(hashA ~= nil and hashA == hashB, `{hashA} vs {hashB}`)
				local t3, c3 = sweep("c", { "--same", `{root}/b`, "--matches", "2" })
				expect.equal(c3, 0, t3)
				expect.truthy(string.find(t3, "SAME CHECK: IDENTICAL", 1, true) ~= nil, t3)
				expect.truthy(string.find(t3, "[sim cache]", 1, true) == nil, "--same never uses the cache")
				-- corrupt the log the check re-runs: the hit fails its check, the entry is dropped, the sweep runs
				local seed, phase = string.match(t2, "check: seed (%d+) phase (%d)")
				local found: string? = nil
				for _, w in fs.readDir(`{root}/a/p{phase}`) do
					-- R-158: the phase folder also holds files (report.txt …); a path under a file is ENOTDIR on Linux
					local wd = `{root}/a/p{phase}/{w}`
					local p = `{wd}/match-{seed}-60.jsonl`
					if fs.isDir(wd) and fs.isFile(p) then
						found = p
					end
				end
				assert(found, "cached log not found")
				local lines = string.split(fs.readFile(found), "\n")
				local edited = 0
				for i = 2, #lines do
					if string.find(lines[i], '"frame":%d') then
						lines[i] = string.gsub(lines[i], '"frame":(%d+)', '"frame":9%1', 1)
						edited = i
						break
					end
				end
				expect.truthy(edited > 0, "no event line with a frame")
				fs.writeFile(found, table.concat(lines, "\n"))
				local t4, c4 = sweep("d")
				expect.equal(c4, 0, t4)
				expect.truthy(
					string.find(t4, `FAILED its check: seed %d+ phase %d: line {edited} differs`) ~= nil,
					t4
				)
				expect.truthy(fs.isDir(`{root}/d/p1`), "the sweep ran in full")
				expect.truthy(string.find(t4, "registered inputs", 1, true) ~= nil, t4)
				-- --no-cache: neither reuse nor register
				local t5, c5 = sweep("e", { "--no-cache" })
				expect.equal(c5, 0, t5)
				expect.truthy(string.find(t5, "[sim cache] off (--no-cache)", 1, true) ~= nil, t5)
				expect.truthy(fs.isDir(`{root}/e/p1`))
			end)
			pcall(fs.removeDir, root)
			if not ok then
				error(err, 0)
			end
		end
	)
end
