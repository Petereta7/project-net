--!strict
-- T-123 part 2: tests/TestImpact (which specs a change can reach) over fixture trees, the full-run fallbacks, the real
-- repo's graph and smoke set, and a mutation check that runs real Lune processes on a fixture two requires deep.
local fs = require("@lune/fs")
local process = require("@lune/process")
local TestImpact = require("./TestImpact")
local expect = require("./expect")

-- A fixture: path -> source. Ten filler specs keep a small selection under FULL_SHARE.
local function fixture(extra: { [string]: string }): { [string]: string }
	local t: { [string]: string } = {
		["src/shared/C.luau"] = "return { v = 1 }\n",
		["src/shared/B.luau"] = 'local C = require("./C")\nreturn { v = C.v + 1 }\n',
		["src/shared/A.luau"] = 'local B = require("./B")\nreturn { v = B.v + 1 }\n',
		["src/shared/D.luau"] = "return {}\n",
		["tests/A.spec.luau"] = 'local A = require("../src/shared/A")\nreturn function(test) end\n',
		["tests/B.spec.luau"] = 'local B = require("../src/shared/B")\nreturn function(test) end\n',
		["tests/C.spec.luau"] = 'local C = require("../src/shared/C")\nreturn function(test) end\n',
		["tests/D.spec.luau"] = 'local D = require("../src/shared/D")\nreturn function(test) end\n',
	}
	for i = 1, 10 do
		t[`tests/Filler{i}.spec.luau`] = "return function(test) end\n"
	end
	for p, s in extra do
		t[p] = s
	end
	return t
end

local function graphOf(sources: { [string]: string }, more: { string }?, mounts: { [string]: string }?)
	local paths: { string } = {}
	for p in sources do
		table.insert(paths, p)
	end
	for _, p in more or {} do
		table.insert(paths, p)
	end
	return TestImpact.graph(sources, paths, mounts)
end

-- The selected spec files minus the smoke set's.
local function picked(sel: TestImpact.Selection): string
	local out = {}
	for _, s in sel.specs do
		if sel.why[s] ~= "smoke" then
			table.insert(out, s)
		end
	end
	return table.concat(out, " ")
end

local MOUNTS = {
	["ReplicatedStorage.Shared"] = "src/shared",
	["ServerScriptService.Server"] = "src/server",
	["StarterPlayer.StarterPlayerScripts.Client"] = "src/client",
}

return function(test)
	test("scan: string / cast / Rojo requires; comments, strings and long strings hold no require", function()
		local s = TestImpact.scan(table.concat({
			'local A = require("./A")',
			"local B = (require :: any)('../B')",
			"local C = require(script.Parent.C) :: any",
			'-- local X = require("./X")',
			'--[[ require("./Y") ]]',
			'local src = "local Z = require(\\"./Z\\")"',
			'local long = [==[ require("./W") ]==]',
			'local f = `{require("./I")}` -- an interpolation hole is skipped',
			"obj.require(1)",
			'local fs = require("@lune/fs")',
		}, "\n"))
		local got = {}
		for _, r in s.requires do
			table.insert(got, `{r.kind}:{r.text}`)
		end
		expect.equal(table.concat(got, " "), "string:./A string:../B rojo:script.Parent.C string:@lune/fs")
	end)

	test(
		"A requires B requires C: change C -> the specs of A, B and C; change D -> D's spec + smoke",
		function()
			local g = graphOf(fixture({}))
			local c = TestImpact.select(g, { "src/shared/C.luau" })
			expect.equal(c.full, false)
			expect.equal(picked(c), "A.spec.luau B.spec.luau C.spec.luau")
			expect.equal(c.why["A.spec.luau"], "reaches src/shared/C.luau")
			local d = TestImpact.select(g, { "src\\shared\\D.luau" })
			expect.equal(picked(d), "D.spec.luau")
			-- the smoke set rides along: whole files listed as specs, single tests after them in the --select lines
			expect.truthy(table.find(d.specs, "CommitGuard.spec.luau"), "smoke file")
			expect.equal(d.lines[#d.lines], "MatchSim.spec.luau > same seed -> same match (reproducible)")
			expect.equal(
				TestImpact.summary(d),
				`[check_all] affected: {#d.specs} of 14 specs + 1 smoke test(s) (1 reached by 1 changed file(s))`
			)
			-- a changed spec selects itself; nothing reached -> smoke only
			expect.equal(picked(TestImpact.select(g, { "tests/Filler3.spec.luau" })), "Filler3.spec.luau")
			local none = TestImpact.select(g, { "docs/GDD.md" })
			expect.equal(none.full, false)
			expect.equal(picked(none), "")
			expect.equal(none.reason, "no spec reaches the change; smoke only")
		end
	)

	test(
		"Rojo paths: services, local aliases, :WaitForChild, script.Parent and init folders resolve",
		function()
			local src = fixture({
				["src/server/Services/Svc.luau"] = table.concat({
					'local ReplicatedStorage = game:GetService("ReplicatedStorage")',
					"local Shared = ReplicatedStorage.Shared",
					"local C = require(ReplicatedStorage.Shared.C)",
					'local B = require(Shared:WaitForChild("B"))',
					"local Peer = require(script.Parent.Peer)",
					"local Up = require(script.Parent.Parent.Up)",
					'local Pkg = require(game:GetService("ServerScriptService").Server.Pkg)',
					"return {}",
				}, "\n"),
				["src/server/Services/Peer.luau"] = "return {}\n",
				["src/server/Up.luau"] = "return {}\n",
				["src/server/Pkg/init.luau"] = "return {}\n",
				["src/client/init.client.luau"] = "for _, c in script.Controllers:GetChildren() do require(c) end\n",
				["src/client/Controllers/Ctl.luau"] = "local x = require(script.Parent.Parent.Lib)\nreturn {}\n",
				["src/client/Lib.luau"] = "return {}\n",
			})
			local g = graphOf(src, nil, MOUNTS)
			expect.equal(
				table.concat(g.modules["src/server/Services/Svc.luau"].deps, " "),
				"src/shared/C.luau src/shared/B.luau src/server/Services/Peer.luau src/server/Up.luau src/server/Pkg/init.luau"
			)
			expect.equal(#g.modules["src/server/Services/Svc.luau"].unresolved, 0)
			expect.equal(
				table.concat(g.modules["src/client/Controllers/Ctl.luau"].deps, " "),
				"src/client/Lib.luau"
			)
			-- the init script's `require(c)` is dynamic (listed in DYNAMIC_OK)
			expect.equal(#g.modules["src/client/init.client.luau"].unresolved, 1)
			expect.equal(TestImpact.resolveRojo(g.tree, "src/server/Services/Svc.luau", "Nope.Thing"), nil)
			expect.equal(
				TestImpact.mounts({ tree = { ReplicatedStorage = { Shared = { ["$path"] = "src/shared" } } } })["ReplicatedStorage.Shared"],
				"src/shared"
			)
		end
	)

	test("a changed tests/ helper selects its dependents; a deleted module selects its requirers", function()
		local g = graphOf(fixture({
			["tests/Helper.luau"] = 'local B = require("../src/shared/B")\nreturn {}\n',
			["tests/UsesHelper.spec.luau"] = 'local H = require("./Helper")\nreturn function(test) end\n',
		}))
		expect.equal(picked(TestImpact.select(g, { "tests/Helper.luau" })), "UsesHelper.spec.luau")
		-- through the helper, a change two requires below reaches it too
		expect.equal(
			picked(TestImpact.select(g, { "src/shared/C.luau" })),
			"A.spec.luau B.spec.luau C.spec.luau UsesHelper.spec.luau"
		)
		-- B.luau deleted: its file is gone from the tree, A and B's specs still require it
		local src = fixture({})
		src["src/shared/B.luau"] = nil
		local gone = graphOf(src)
		expect.equal(picked(TestImpact.select(gone, { "src/shared/B.luau" })), "A.spec.luau B.spec.luau")
	end)

	-- R-195: CoordFiles.spec builds its STATUS path by interpolation; the folder before the hole (coord/coder/) is a read,
	-- so a STATUS-only change selects it. Mutation: drop the scan.interps loop in TestImpact.module -> both checks fail.
	test(
		"R-195: an interpolated coord/coder/STATUS-{lane}.md path (CoordFiles.spec's form) is selected",
		function()
			local real = fs.readFile("tests/CoordFiles.spec.luau")
			local form = "`coord/coder/STATUS-{lane}.md`"
			assert(
				string.find(real, form, 1, true),
				"CoordFiles.spec no longer uses the interpolated form; update this row"
			)
			local scan = TestImpact.scan(real)
			expect.truthy(table.find(scan.interps, "coord/coder/STATUS-"))
			local g = graphOf(
				fixture({
					["tests/Coord.spec.luau"] = `local path = {form}\nreturn function(test) end\n`,
				}),
				{ "coord/coder/STATUS-A.md", "coord/coder/STATUS-B.md", "coord/coder/STATUS-C.md" }
			)
			expect.equal(picked(TestImpact.select(g, { "coord/coder/STATUS-B.md" })), "Coord.spec.luau")
		end
	)

	test(
		"path literals: a linted file, a read folder, an interpolated folder and a run tool are edges",
		function()
			local g = graphOf(
				fixture({
					["tests/Lint.spec.luau"] = 'local text = fs.readFile("src/shared/D.luau")\nreturn function(test) end\n',
					["tests/Walk.spec.luau"] = 'for _, f in fs.readDir("src/client") do end\nreturn function(test) end\n',
					["tests/Engine.spec.luau"] = "local p = `tests/engine/{mod}.luau`\nreturn function(test) end\n",
					["tests/Coord.spec.luau"] = 'local s = "coord/coder/STATUS-C.md"\nreturn function(test) end\n',
					["tests/RunsTool.spec.luau"] = 'process.exec("lune", { "run", "tools/thing" })\nreturn function(test) end\n',
					["tools/thing.luau"] = 'local C = require("../src/shared/C")\n',
					["src/client/X.luau"] = "return {}\n",
					["tests/engine/Probe.luau"] = "return {}\n",
					-- a fixture path that names nothing in the repo is no edge
					["tests/Fixture.spec.luau"] = 'local p = "src/a.luau"\nreturn function(test) end\n',
				}),
				{ "coord/coder/STATUS-C.md" }
			)
			expect.equal(picked(TestImpact.select(g, { "src/shared/D.luau" })), "D.spec.luau Lint.spec.luau")
			expect.equal(picked(TestImpact.select(g, { "src/client/X.luau" })), "Walk.spec.luau")
			expect.equal(picked(TestImpact.select(g, { "tests/engine/Probe.luau" })), "Engine.spec.luau")
			expect.equal(picked(TestImpact.select(g, { "coord/coder/STATUS-C.md" })), "Coord.spec.luau")
			-- the tool is run, so its requires count: C reaches RunsTool through it; a linted file's requires do not
			expect.equal(
				picked(TestImpact.select(g, { "src/shared/C.luau" })),
				"A.spec.luau B.spec.luau C.spec.luau RunsTool.spec.luau"
			)
		end
	)

	test(
		"dynamic requires: a spec reaching one always runs; a changed file with one runs everything",
		function()
			local g = graphOf(fixture({
				["tests/DynLoader.luau"] = 'local name = "X"\nreturn require("./" .. name)\n',
				["tests/Dyn.spec.luau"] = 'local L = require("./DynLoader")\nreturn function(test) end\n',
			}))
			local d = TestImpact.select(g, { "src/shared/D.luau" })
			expect.equal(picked(d), "D.spec.luau Dyn.spec.luau")
			expect.truthy(
				string.find(d.why["Dyn.spec.luau"], "dynamic require", 1, true),
				d.why["Dyn.spec.luau"]
			)
			local full = TestImpact.select(g, { "tests/DynLoader.luau" })
			expect.equal(full.full, true)
			expect.truthy(string.find(full.reason, "can't resolve", 1, true), full.reason)
			-- a listed loader (DYNAMIC_OK) is neither
			local ok = graphOf(fixture({
				["src/client/init.client.luau"] = "require(child)\n",
			}))
			expect.equal(TestImpact.select(ok, { "src/client/init.client.luau" }).full, false)
			expect.equal(picked(TestImpact.select(ok, { "src/shared/D.luau" })), "D.spec.luau")
		end
	)

	test(
		"full-run fallbacks: configs / .github / project files, the runner and guard, > 60 % reached",
		function()
			local g = graphOf(fixture({}))
			for _, p in
				{
					"rokit.toml",
					"selene.toml",
					"stylua.toml",
					"default.project.json",
					"engine-test.project.json",
					".github/workflows/ci.yml",
				}
			do
				local s = TestImpact.select(g, { "src/shared/D.luau", p })
				expect.equal(s.full, true, p)
				expect.equal(s.reason, `{p} is outside src/ tests/ tools/`)
			end
			for _, p in TestImpact.FULL_FILES do
				local s = TestImpact.select(g, { p })
				expect.equal(s.full, true, p)
				expect.equal(s.reason, `{p} decides what runs`)
			end
			-- not guarded, not read by a spec: nothing extra
			expect.equal(TestImpact.select(g, { ".gitignore", "coord/HUMAN.md", "CLAUDE.md" }).full, false)
			-- C reaches 3 of 4 real specs without the fillers
			local small = {}
			for p, s in fixture({}) do
				if not string.find(p, "Filler", 1, true) then
					small[p] = s
				end
			end
			local s = TestImpact.select(graphOf(small), { "src/shared/C.luau" })
			expect.equal(s.full, true)
			expect.equal(s.reason, "3 of 4 specs reached (> 60 %)")
			expect.equal(#s.specs, 4)
			expect.equal(
				TestImpact.summary(s),
				"[check_all] full: 4 of 4 specs (3 of 4 specs reached (> 60 %))"
			)
		end
	)

	test(
		"the real repo: every require resolves but the listed loaders; the smoke set exists and is quick",
		function()
			local ImpactIO = require("../tools/ImpactIO")
			local g = ImpactIO.graph()
			assert(g, "git ls-files")
			local bad = {}
			for p, m in g.modules do
				if #m.unresolved > 0 and TestImpact.DYNAMIC_OK[p] == nil then
					table.insert(bad, `{p}: {m.unresolved[1]}`)
				end
			end
			table.sort(bad)
			expect.equal(table.concat(bad, "; "), "")
			for p in TestImpact.DYNAMIC_OK do
				expect.truthy(
					g.modules[p] and #g.modules[p].unresolved > 0,
					`DYNAMIC_OK lists {p}, which has no dynamic require`
				)
			end
			expect.truthy(#g.specs > 100, "found the specs")
			-- BotBrain reaches MatchSim's specs (the slow ones, as T-123 expects), but not the lint-only ones of a tool
			local bb = TestImpact.select(g, { "src/shared/BotBrain.luau" })
			expect.equal(bb.full, false)
			expect.truthy(
				bb.why["MatchSim.spec.luau"] ~= nil and bb.why["BotBrain.spec.luau"] ~= nil,
				"BotBrain's specs"
			)
			expect.equal(TestImpact.select(g, { "src/shared/Config.luau" }).full, true)
			-- every smoke entry names a real spec / test (a stale name would fail tests/run --select)
			local dir = ".cache/test_impact"
			fs.writeDir(dir)
			fs.writeFile(`{dir}/smoke.txt`, table.concat(TestImpact.SMOKE, "\n") .. "\n")
			local res = process.exec("lune", { "run", "tests/run", "--select", `{dir}/smoke.txt`, "--count" })
			expect.equal(res.code, 0, res.stdout .. res.stderr)
			local registered = tonumber(string.match(res.stdout, "(%d+) registered") or "0") :: number
			expect.truthy(registered >= 3, res.stdout)
		end
	)

	test(
		"tests/run --select: one test of a file; a test or spec file it doesn't know fails the run",
		function()
			local dir = ".cache/test_impact"
			fs.writeDir(dir)
			local function run(lines: { string }, extra: { string }?): (number, string)
				fs.writeFile(`{dir}/sel.txt`, table.concat(lines, "\n") .. "\n")
				local args = { "run", "tests/run", "--select", `{dir}/sel.txt` }
				for _, a in extra or {} do
					table.insert(args, a)
				end
				local res = process.exec("lune", args)
				return res.code, res.stdout .. res.stderr
			end
			local code, out = run({ "CommitGuard.spec.luau > parsePass reads the first line only" })
			expect.equal(code, 0, out)
			expect.truthy(string.find(out, "[tests] 1 spec file(s), 1 passed, 0 failed", 1, true), out)
			local c2, o2 = run(
				{ "CommitGuard.spec.luau > parsePass reads the first line only" },
				{ "--count" }
			)
			expect.equal(c2, 0, o2)
			expect.truthy(string.find(o2, "1 registered", 1, true), o2)
			local c3, o3 = run({ "CommitGuard.spec.luau > no such row" })
			expect.equal(c3, 1)
			expect.truthy(string.find(o3, "doesn't register", 1, true), o3)
			local c4, o4 = run({ "NoSuchFile.spec.luau" })
			expect.equal(c4, 1)
			expect.truthy(
				string.find(
					o4,
					"NoSuchFile.spec.luau: --select names a spec file that doesn't exist",
					1,
					true
				),
				o4
			)
		end
	)

	test(
		"CI keeps the full suite on every push: the fast tier + all 3 slow shards, never a selection",
		function()
			local ci = fs.readFile(".github/workflows/ci.yml")
			for _, needle in
				{
					"lune run tests/run --fast --times",
					"lune run tests/run --slow --shard ${{ matrix.shard }}/3 --times",
					"shard: [1, 2, 3]",
					"lune run tools/ci_failures .cache/ci-tests.log",
				}
			do
				expect.truthy(string.find(ci, needle, 1, true), `ci.yml: {needle}`)
			end
			expect.equal(string.find(ci, "--select", 1, true), nil)
			expect.equal(string.find(ci, "test_impact", 1, true), nil)
			expect.equal(string.find(ci, "tests/run %S+%.spec"), nil, "no spec filter in CI")
		end
	)

	test(
		"mutation: a sign flipped two requires below a spec -> the affected run selects and fails it",
		function()
			local root = ".cache/test_impact/mutation"
			if fs.isDir(root) then
				fs.removeDir(root)
			end
			fs.writeDir(`{root}/src`)
			fs.writeDir(`{root}/tests`)
			local sources: { [string]: string } = {
				["src/C.luau"] = "return { sign = 1 }\n",
				["src/B.luau"] = 'local C = require("./C")\nreturn { value = function(x) return C.sign * x end }\n',
				["tests/Top.spec.luau"] = table.concat({
					'local B = require("../src/B")',
					'assert(B.value(2) == 2, "B.value(2) should be 2")',
					'print("ok")',
				}, "\n"),
				["tests/Other.spec.luau"] = 'print("ok")\n',
			}
			for i = 1, 4 do
				sources[`tests/Pad{i}.spec.luau`] = 'print("ok")\n'
			end
			local function write()
				for p, s in sources do
					fs.writeFile(`{root}/{p}`, s)
				end
			end
			local function runSpec(name: string): number
				return process.exec("lune", { "run", `{root}/tests/{name}` }).code
			end
			write()
			expect.equal(runSpec("Top.spec.luau"), 0, "clean tree passes")
			sources["src/C.luau"] = "return { sign = -1 }\n" -- the mutation
			write()
			local sel = TestImpact.select(graphOf(sources), { "src/C.luau" })
			expect.equal(sel.full, false)
			expect.equal(picked(sel), "Top.spec.luau")
			for _, s in sel.specs do
				if sel.why[s] ~= "smoke" then
					expect.truthy(runSpec(s) ~= 0, `{s} fails on the mutation`)
				end
			end
			expect.equal(runSpec("Other.spec.luau"), 0, "an unselected spec still passes")
			fs.removeDir(root)
		end
	)
end
