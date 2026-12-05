--!strict
-- T-123 part 2 amendment: tests/TestCache (the shared content-hash result cache of `tests/run --cache`). Pure rows over
-- fake file systems, the plan from TestImpact, a lint that wall-clock budget rows are `nocache`, and end-to-end rows
-- that run the real runner in Lune processes over a fixture tree: a fixture-only change re-runs only its reader, a
-- `nocache` row always runs, and a sign flipped two requires below a spec re-runs it and fails it.
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local TestCache = require("./TestCache")
local TestImpact = require("./TestImpact")
local expect = require("./expect")

-- the platform the key rows use (R-194 part 2)
local P = "linux/x86_64"

local function sha(s: string): string
	return serde.hash("sha256", s)
end

-- A fake fs: path -> content (files) and folders implied by the paths.
local function fakeFs(files: { [string]: string }): any
	local f = {}
	local function isDir(p: string): boolean
		for path in files do
			if string.sub(path, 1, #p + 1) == p .. "/" then
				return true
			end
		end
		return false
	end
	f.files = files
	f.isFile = function(p: string): boolean
		return files[p] ~= nil
	end
	f.isDir = isDir
	f.readFile = function(p: string): string
		local c = files[p]
		if c == nil then
			error(`no file {p}`)
		end
		return c
	end
	f.readDir = function(p: string): { string }
		local seen: { [string]: boolean } = {}
		local out: { string } = {}
		for path in files do
			if string.sub(path, 1, #p + 1) == p .. "/" then
				local name = string.match(string.sub(path, #p + 2), "^[^/]+") :: string
				if not seen[name] then
					seen[name] = true
					table.insert(out, name)
				end
			end
		end
		return out
	end
	f.metadata = function(p: string): any
		return { exists = files[p] ~= nil }
	end
	f.writeFile = function(p: string, c: string)
		files[p] = c
	end
	f.writeDir = function(_p: string) end
	f.removeFile = function(p: string)
		files[p] = nil
	end
	f.move = function(a: string, b: string, _o: any)
		files[b] = files[a]
		files[a] = nil
	end
	return f
end

local function depText(deps: { TestCache.Dep }): string
	local parts = {}
	for _, d in deps do
		table.insert(parts, `{d.kind}:{d.path}`)
	end
	return table.concat(parts, " ")
end

return function(test)
	test("normalize + repoPath: relative, absolute inside / outside the repo, Windows drive case", function()
		expect.equal(TestCache.normalize("a/./b/../c/"), "a/c")
		expect.equal(TestCache.normalize("a\\b\\..\\c"), "a/c")
		expect.equal(TestCache.normalize("../x"), "../x")
		local cwd = "C:\\Users\\Me\\repo"
		expect.equal(TestCache.repoPath(cwd, "src/shared/Config.luau"), "src/shared/Config.luau")
		expect.equal(TestCache.repoPath(cwd, "./tests/../src/X.luau"), "src/X.luau")
		expect.equal(TestCache.repoPath(cwd, "c:/users/me/repo/tests/a.luau"), "tests/a.luau")
		expect.equal(TestCache.repoPath(cwd, "C:\\Users\\Me\\repo"), "")
		expect.equal(TestCache.repoPath(cwd, "C:/Users/Me/repo2/a.luau"), nil, "a sibling folder is outside")
		expect.equal(TestCache.repoPath(cwd, "C:/Temp/x"), nil)
		expect.equal(TestCache.repoPath(cwd, "../other/x"), nil)
		expect.equal(TestCache.repoPath("/home/me/repo", "/home/me/repo/a/b"), "a/b")
	end)

	test(
		"deps: globals + the static closure + load and test reads, sorted, minus what the test wrote",
		function()
			local load = TestCache.newRecord()
			TestCache.addRead(load, "file", "tests/fixtures/x.txt")
			local run = TestCache.newRecord()
			TestCache.addRead(run, "dir", "coord/coder")
			TestCache.addRead(run, "file", "src/shared/Config.luau") -- also static: one entry
			TestCache.addWrite(run, ".cache/tmp")
			TestCache.addRead(run, "file", ".cache/tmp/out.txt") -- its own output
			TestCache.addRead(run, "file", ".cache/tmp") -- the folder itself too
			local deps = TestCache.deps(
				{ "src/shared/Config.luau", "tests/A.spec.luau" },
				{ "tests/engine" },
				load,
				run
			)
			local text = depText(deps)
			for _, g in TestCache.GLOBAL_DEPS do
				expect.truthy(string.find(text, `file:{g}`, 1, true), `global dep {g}`)
			end
			expect.truthy(string.find(text, "dir:coord/coder", 1, true))
			expect.truthy(string.find(text, "file:tests/fixtures/x.txt", 1, true))
			expect.truthy(string.find(text, "tree:tests/engine", 1, true))
			expect.equal(
				string.find(text, ".cache/tmp", 1, true),
				nil,
				"reads of its own writes are not deps"
			)
			local _, n = string.gsub(text, "file:src/shared/Config%.luau", "")
			expect.equal(n, 1, "one entry per dep")
			for i = 2, #deps do
				local a, b = deps[i - 1], deps[i]
				expect.truthy(a.path < b.path or (a.path == b.path and a.kind < b.kind), "sorted")
			end
		end
	)

	test("encodeDeps / decodeDeps round trip; another id or version is no entry", function()
		local deps = { { kind = "file", path = "a b/c.luau" }, { kind = "tree", path = "tests/engine" } }
		local text = TestCache.encodeDeps("X.spec.luau > t", deps)
		local back = TestCache.decodeDeps("X.spec.luau > t", text)
		assert(back)
		expect.equal(depText(back), depText(deps))
		expect.equal(TestCache.decodeDeps("X.spec.luau > other", text), nil)
		expect.equal(
			TestCache.decodeDeps("X.spec.luau > t", (string.gsub(text, "^# [^ ]+", "# testcache-0"))),
			nil
		)
		expect.equal(
			TestCache.decodeDeps("X.spec.luau > t", `# {TestCache.VERSION} X.spec.luau > t\nno tab here\n`),
			nil
		)
	end)

	-- R-194 part 2: a pass on one OS / arch never vouches for another. Mutation: drop `platform` from the key's parts
	-- -> the first expect fails (windows and linux keys equal).
	test(
		"key (R-194): the platform is in the key; same platform, same key; testcache-3 drops older entries",
		function()
			local files = { ["a.luau"] = "return 1" }
			local h = TestCache.hasher(fakeFs(files), sha)
			local deps = { { kind = "file", path = "a.luau" } }
			local win = TestCache.key("T", deps, h.hashOf, sha, "windows/x86_64")
			local linux = TestCache.key("T", deps, h.hashOf, sha, "linux/x86_64")
			expect.truthy(win ~= nil and linux ~= nil and win ~= linux, "windows vs linux: different keys")
			expect.truthy(
				TestCache.key("T", deps, h.hashOf, sha, "windows/aarch64") ~= win,
				"the arch is in the key too"
			)
			expect.equal(
				TestCache.key("T", deps, h.hashOf, sha, "windows/x86_64"),
				win,
				"same platform, same key"
			)
			expect.equal(TestCache.platform({ os = "windows", arch = "x86_64" }), "windows/x86_64")
			expect.equal(TestCache.platform(process), `{process.os}/{process.arch}`)
			expect.equal(
				TestCache.VERSION,
				"testcache-3",
				"bumped with the key change: every old entry misses once"
			)
			expect.equal(
				TestCache.decodeDeps("T", "# testcache-2 T\nfile\ta.luau\n"),
				nil,
				"a testcache-2 dep list is no entry"
			)
		end
	)

	test(
		"key: same inputs -> same key; any dep's bytes, the id or the dep list change it; unreadable -> nil",
		function()
			local files = { ["a.luau"] = "return 1", ["b.luau"] = "return 2" }
			local h = TestCache.hasher(fakeFs(files), sha)
			local deps = { { kind = "file", path = "a.luau" }, { kind = "file", path = "b.luau" } }
			local k1 = TestCache.key("T", deps, h.hashOf, sha, P)
			expect.equal(TestCache.key("T", deps, h.hashOf, sha, P), k1)
			expect.truthy(TestCache.key("U", deps, h.hashOf, sha, P) ~= k1, "the id is in the key")
			expect.truthy(
				TestCache.key("T", { deps[1] }, h.hashOf, sha, P) ~= k1,
				"the dep list is in the key"
			)
			files["b.luau"] = "return -2"
			local h2 = TestCache.hasher(fakeFs(files), sha)
			expect.truthy(TestCache.key("T", deps, h2.hashOf, sha, P) ~= k1, "a changed byte changes the key")
			files["b.luau"] = nil
			local h3 = TestCache.hasher(fakeFs(files), sha)
			local k3 = TestCache.key("T", deps, h3.hashOf, sha, P)
			expect.truthy(k3 ~= nil and k3 ~= k1, "a deleted file hashes as absent")
			expect.equal(TestCache.key("T", { { kind = "weird", path = "a.luau" } }, h3.hashOf, sha, P), nil)
		end
	)

	test(
		"hasher: dir = the names, stat = the kind, tree = every file under it; seen() catches a change",
		function()
			local files = { ["d/x.txt"] = "1", ["d/sub/y.txt"] = "2", ["f.txt"] = "3" }
			local h = TestCache.hasher(fakeFs(files), sha)
			local dir0, tree0 = h.hashOf("dir", "d"), h.hashOf("tree", "d")
			expect.equal(h.hashOf("stat", "f.txt"), "file")
			expect.equal(h.hashOf("stat", "d"), "dir")
			expect.equal(h.hashOf("stat", "nope"), "absent")
			expect.equal(h.hashOf("dir", "nope"), "absent")
			files["d/sub/y.txt"] = "22"
			local hb = TestCache.hasher(fakeFs(files), sha)
			expect.equal(hb.hashOf("dir", "d"), dir0, "a dir listing ignores the contents")
			expect.truthy(hb.hashOf("tree", "d") ~= tree0, "a tree sees a nested file's bytes")
			files["d/z.txt"] = "new"
			local hc = TestCache.hasher(fakeFs(files), sha)
			expect.truthy(hc.hashOf("dir", "d") ~= dir0, "a new name changes the listing")
			-- memo: the first hash sticks within a process; seen() reports bytes that differ from it
			expect.equal(hc.seen("file", "f.txt", "3"), true)
			expect.equal(hc.hashOf("file", "f.txt"), sha("3"))
			expect.equal(hc.seen("file", "f.txt", "3"), true)
			expect.equal(hc.seen("file", "f.txt", "changed"), false)
		end
	)

	test(
		"decide: smoke / nocache run; an entry is cached on a hit and runs on a miss; no entry runs if selected",
		function()
			local function d(smoke, nocache, selected, hasEntry, hit): TestCache.Decision
				return TestCache.decide({
					smoke = smoke,
					nocache = nocache,
					selected = selected,
					hasEntry = hasEntry,
					hit = hit,
				})
			end
			for _, sel in { true, false } do
				for _, entry in { true, false } do
					for _, hit in { true, false } do
						expect.equal(d(true, false, sel, entry, hit), "run", "smoke always runs")
						expect.equal(d(false, true, sel, entry, hit), "run", "nocache always runs")
					end
				end
				expect.equal(d(false, false, sel, true, true), "cached")
				expect.equal(
					d(false, false, sel, true, false),
					"run",
					"a changed input runs, selected or not"
				)
			end
			expect.equal(d(false, false, true, false, false), "run")
			expect.equal(d(false, false, false, false, false), "unaffected")
		end
	)

	test("dir: the override, LOCALAPPDATA on Windows, XDG / HOME elsewhere (outside the clone)", function()
		expect.equal(TestCache.dir({ PNET_TESTCACHE = "D:\\tc", LOCALAPPDATA = "C:\\L" }, "windows"), "D:/tc")
		expect.equal(
			TestCache.dir({ LOCALAPPDATA = "C:\\Users\\Me\\AppData\\Local" }, "windows"),
			"C:/Users/Me/AppData/Local/ProjectNET/testcache"
		)
		expect.equal(
			TestCache.dir({ XDG_CACHE_HOME = "/x", HOME = "/h" }, "linux"),
			"/x/ProjectNET/testcache"
		)
		expect.equal(TestCache.dir({ HOME = "/h" }, "linux"), "/h/.cache/ProjectNET/testcache")
		expect.equal(TestCache.dir({}, "linux"), nil)
	end)

	test("plan: encode / decode round trip, smoke entries merge per file", function()
		local plan: TestCache.Plan = {
			specs = {
				["A.spec.luau"] = {
					selected = true,
					files = { "src/A.luau", "tests/A.spec.luau" },
					trees = {},
				},
				["B.spec.luau"] = {
					selected = false,
					files = { "tests/B.spec.luau" },
					trees = { "tests/engine" },
					nocache = "dynamic require (x: y)",
				},
			},
			smoke = { ["C.spec.luau"] = true, ["M.spec.luau"] = { ["row one"] = true, ["row > two"] = true } },
		}
		local back = TestCache.decodePlan(TestCache.encodePlan(plan))
		expect.equal(back.specs["A.spec.luau"].selected, true)
		expect.equal(table.concat(back.specs["A.spec.luau"].files, ","), "src/A.luau,tests/A.spec.luau")
		expect.equal(back.specs["A.spec.luau"].nocache, nil)
		expect.equal(back.specs["B.spec.luau"].selected, false)
		expect.equal(back.specs["B.spec.luau"].trees[1], "tests/engine")
		expect.equal(back.specs["B.spec.luau"].nocache, "dynamic require (x: y)")
		expect.equal(back.smoke["C.spec.luau"], true)
		local m = back.smoke["M.spec.luau"] :: { [string]: boolean }
		expect.truthy(m["row one"] and m["row > two"])
		local ok = pcall(TestCache.decodePlan, "f src/x.luau\n")
		expect.equal(ok, false, "a file line before any spec")
	end)

	test(
		"recordingFs: reads recorded, writes excluded, outside-the-repo reads make the test nocache",
		function()
			local files = { ["src/a.luau"] = "x", ["/repo/src/a.luau"] = "x", ["coord/f.md"] = "y" }
			local real = fakeFs(files)
			local rec: TestCache.Record? = nil
			local seen: { string } = {}
			local rfs = TestCache.recordingFs(real, "/repo", function()
				return rec
			end, function(_r, kind, path, content)
				table.insert(seen, `{kind}:{path}:{content or "-"}`)
			end)
			expect.equal(rfs.readFile("src/a.luau"), "x", "no recording outside a test")
			expect.equal(#seen, 0)
			local r = TestCache.newRecord()
			rec = r
			expect.equal(rfs.readFile("/repo/src/a.luau"), "x")
			rfs.readDir("coord")
			rfs.isFile("nope.txt")
			rfs.writeFile(".cache/out/x.txt", "z")
			expect.equal(rfs.readFile(".cache/out/x.txt"), "z")
			expect.equal(rfs.files, files, "everything else falls through to the real table")
			expect.truthy(r.reads["file\tsrc/a.luau"] and r.reads["dir\tcoord"] and r.reads["stat\tnope.txt"])
			expect.equal(seen[1], "file:src/a.luau:x")
			local deps = depText(TestCache.deps({}, {}, TestCache.newRecord(), r))
			expect.equal(string.find(deps, ".cache/out", 1, true), nil)
			expect.equal(r.nocache, nil)
			-- a temp file it wrote outside the repo is fine; one it didn't write is not
			rfs.writeFile("/tmp/mine.txt", "m")
			files["/tmp/mine.txt"] = "m"
			rfs.readFile("/tmp/mine.txt")
			expect.equal(r.nocache, nil)
			files["/etc/other"] = "o"
			rfs.readFile("/etc/other")
			expect.truthy(r.nocache and string.find(r.nocache, "outside the repo", 1, true))
		end
	)

	test("recordingProcess: running a process makes the test nocache; the rest falls through", function()
		local calls = 0
		local real = {
			exec = function(_p: string, _a: { string })
				calls += 1
				return { ok = true }
			end,
			os = "windows",
		}
		local rec: TestCache.Record? = nil
		local rp = TestCache.recordingProcess(real, function()
			return rec
		end)
		expect.equal(rp.os, "windows")
		rp.exec("git", {})
		expect.equal(calls, 1)
		local r = TestCache.newRecord()
		rec = r
		rp.exec("lune", { "run", "x" })
		expect.truthy(r.nocache and string.find(r.nocache, "exec lune", 1, true))
	end)

	test("store: save then entry + hit; a missing result is a miss; a clash on the id is no entry", function()
		local files: { [string]: string } = {}
		local st = TestCache.store(fakeFs(files), "C:/tc", sha)
		expect.equal(st.entry("T"), nil)
		local deps = { { kind = "file", path = "a.luau" } }
		expect.equal(st.save("T", deps, "k1", 0.25), true)
		local e = st.entry("T")
		assert(e)
		expect.equal(depText(e), "file:a.luau")
		expect.equal(st.hit("k1"), true)
		expect.equal(st.hit("k2"), false)
		for p in files do
			expect.equal(string.find(p, "%.tmp$"), nil, "no temp file left behind")
		end
		-- another id hashed to the same name (forced): decodeDeps refuses it
		for p, c in files do
			if string.find(p, "/deps/") then
				files[p] = (string.gsub(c, "^# ([^ ]+) T", "# %1 Other"))
			end
		end
		expect.equal(st.entry("T"), nil)
	end)

	test(
		"TestImpact.cachePlan: each spec's closure, selected per the selection (all when full), the smoke set",
		function()
			local sources = {
				["src/C.luau"] = "return 1\n",
				["src/B.luau"] = 'return require("./C")\n',
				["tests/Top.spec.luau"] = 'local B = require("../src/B")\nreturn function(test) end\n',
				["tests/Lint.spec.luau"] = 'local p = "tests/engine/"\nreturn function(test) end\n',
				["tests/engine/X.luau"] = "return 1\n",
			}
			for i = 1, 6 do
				sources[`tests/Pad{i}.spec.luau`] = "return function(test) end\n"
			end
			local paths = {}
			for p in sources do
				table.insert(paths, p)
			end
			local g = TestImpact.graph(sources, paths, {})
			local plan = TestImpact.cachePlan(g, TestImpact.select(g, { "src/C.luau" }))
			local top = plan.specs["Top.spec.luau"]
			expect.equal(top.selected, true)
			expect.equal(table.concat(top.files, ","), "src/B.luau,src/C.luau,tests/Top.spec.luau")
			expect.equal(plan.specs["Pad1.spec.luau"].selected, false)
			expect.equal(plan.specs["Lint.spec.luau"].trees[1], "tests/engine")
			expect.equal(plan.smoke["CommitGuard.spec.luau"], true)
			local full = TestImpact.cachePlan(g, TestImpact.select(g, { "rokit.toml" }))
			expect.equal(full.specs["Pad1.spec.luau"].selected, true, "a full selection selects every spec")
		end
	)

	test(
		"lint: every spec timing through Timing.budgetOk registers its budget row with nocache = true",
		function()
			local found = 0
			for _, entry in fs.readDir("tests") do
				if string.sub(entry, -10) == ".spec.luau" and entry ~= "Timing.spec.luau" then
					local src = fs.readFile(`tests/{entry}`)
					local _, uses = string.gsub(src, "Timing%.budgetOk%(", "")
					if uses > 0 then
						found += 1
						local _, marks = string.gsub(src, "nocache = true", "")
						expect.truthy(
							marks >= uses,
							`{entry}: {uses} budgetOk row(s), {marks} nocache mark(s): a wall-clock row must not be cached`
						)
					end
				end
			end
			-- MatchLog + VisibleStateGuard (ReadMatch.spec's perf row went with Bot.ReadMatch, T-171.4)
			expect.truthy(found >= 2, "the two budget specs are still found")
		end
	)

	-- ── End to end: the real runner over a fixture tree, in Lune processes ──────────────────────────────────────────
	test(
		"end to end: a run records, the next is cached; a fixture-only change re-runs its reader; nocache always runs; a sign flipped two requires down re-runs and fails the spec",
		function()
			local root = ".cache/test_cache/e2e"
			if fs.isDir(root) then
				fs.removeDir(root)
			end
			for _, d in { "src", "tests", "fixtures", "cache" } do
				fs.writeDir(`{root}/{d}`)
			end
			-- the runner and what it loads, copied as they are
			for _, f in { "run.luau", "Loader.luau", "ShardPlan.luau", "ShardTimes.luau", "TestCache.luau" } do
				fs.writeFile(`{root}/tests/{f}`, fs.readFile(`tests/{f}`))
			end
			local sources: { [string]: string } = {
				["src/C.luau"] = "return { sign = 1 }\n",
				["src/B.luau"] = 'local C = require("./C")\nreturn { value = function(x) return C.sign * x end }\n',
				["tests/Top.spec.luau"] = table.concat({
					'local B = require("../src/B")',
					"return function(test)",
					'\ttest("top", function() assert(B.value(2) == 2, "B.value(2) should be 2") end)',
					"end",
				}, "\n"),
				["tests/Fix.spec.luau"] = table.concat({
					'local fs = require("@lune/fs")',
					"return function(test)",
					'\ttest("fix", function() assert(#fs.readFile("fixtures/data.txt") > 0) end)',
					"end",
				}, "\n"),
				["tests/Budget.spec.luau"] = table.concat({
					"return function(test)",
					'\ttest("budget", function() end, { nocache = true })',
					"end",
				}, "\n"),
				["tests/Other.spec.luau"] = 'return function(test)\n\ttest("other", function() end)\nend\n',
				["fixtures/data.txt"] = "one\n",
			}
			local function write()
				for p, s in sources do
					fs.writeFile(`{root}/{p}`, s)
				end
				local luau: { [string]: string } = {}
				local paths: { string } = {}
				for p, s in sources do
					table.insert(paths, p)
					if string.sub(p, -5) == ".luau" then
						luau[p] = s
					end
				end
				local g = TestImpact.graph(luau, paths, {})
				local sel = TestImpact.select(g, { "rokit.toml" }) -- full: every spec selected
				fs.writeFile(`{root}/plan.txt`, TestCache.encodePlan(TestImpact.cachePlan(g, sel)))
			end
			local cacheDir = `{process.cwd}/{root}/cache`
			local function run(): (number, string)
				local res = process.exec("lune", { "run", "tests/run", "--cache", "plan.txt" }, {
					cwd = root,
					env = { PNET_TESTCACHE = cacheDir },
				})
				return res.code, res.stdout .. res.stderr
			end
			local function line(out: string, name: string): string
				for l in string.gmatch(out, "[^\n]+") do
					local state, rest = string.match(l, "^  (%u+)  (.*)$")
					if
						state and (rest == name or string.sub(rest :: string, 1, #name + 2) == name .. " (")
					then
						return state :: string
					end
				end
				return "missing"
			end
			local function states(out: string): string
				return `top={line(out, "top")} fix={line(out, "fix")} budget={line(out, "budget")} other={line(
					out,
					"other"
				)}`
			end

			write()
			local code, out = run()
			expect.equal(code, 0, out)
			expect.equal(states(out), "top=PASS fix=PASS budget=PASS other=PASS", out)
			code, out = run()
			expect.equal(code, 0, out)
			expect.equal(states(out), "top=CACHED fix=CACHED budget=PASS other=CACHED", "the second run")
			expect.truthy(string.find(out, "1 passed, 0 failed, 3 cached, 0 unaffected", 1, true), out)

			sources["fixtures/data.txt"] = "two\n" -- only the fixture changes
			write()
			code, out = run()
			expect.equal(code, 0, out)
			expect.equal(
				states(out),
				"top=CACHED fix=PASS budget=PASS other=CACHED",
				"the fixture's reader re-runs"
			)

			sources["src/C.luau"] = "return { sign = -1 }\n" -- the mutation, two requires below Top
			write()
			code, out = run()
			expect.equal(code, 1, "the mutated module fails the run")
			expect.equal(states(out), "top=FAIL fix=CACHED budget=PASS other=CACHED", out)
			code, out = run()
			expect.equal(line(out, "top"), "FAIL", "a failure is never cached")

			sources["src/C.luau"] = "return { sign = 1 }\n" -- reverted: the old pass is still on file
			write()
			code, out = run()
			expect.equal(code, 0, out)
			expect.equal(line(out, "top"), "CACHED", "the reverted inputs hit the earlier pass")
			fs.removeDir(root)
		end,
		{ slow = true }
	)
end
