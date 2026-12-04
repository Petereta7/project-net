--!strict
-- T-160 item 4 (handbook 11 rule A3): wall clocks, unseeded randomness, the engine and dictionary iteration stay out of
-- shared and sim code, except where tests/DeterminismAllow.luau says why. Rules and scope: tests/DeterminismLint.luau.
local fs = require("@lune/fs")
local DeterminismAllow = require("./DeterminismAllow")
local DeterminismLint = require("./DeterminismLint")
local ImpactIO = require("../tools/ImpactIO")
local TestImpact = require("./TestImpact")
local expect = require("./expect")

local KEYED = DeterminismLint.KEYED

-- Every scoped file lives under one of these. Written as path literals so tests/TestImpact reaches this spec (and the
-- test cache re-runs the real-tree row) whenever a file in them changes; the last row checks the list covers the scope.
local SCAN_DIRS = { "src/shared", "tests", "tools" }

-- (source, sim path?, kind, expected count). Mutation (T-160, seen): drop the frontier from the tick rule (`tick%s*%(`)
-- and the `Stamina.tick(` row fails with 1; drop INDEX_NAMES' `i` and the `for i, v in list` row fails with 1.
-- `os.clock` + CALL: tests/Timing.spec lints raw spec text for a clock call; these are fixtures, not reads.
local CALL = "()"
local CASES: { { any } } = {
	{ "local t = os.clock" .. CALL, false, "os.clock", 1 },
	{ "local clock = os.clock", false, "os.clock", 1 },
	{ "local t = tick()", false, "tick", 1 },
	{ "Stamina.tick(b, dt)", false, "tick", 0 },
	{ "local tick = 3", false, "tick", 0 },
	{ "local s = os.time() .. os.date()", false, "os.time", 1 },
	{ "local s = os.date('%c')", false, "os.date", 1 },
	{ "local d = DateTime.now()", false, "DateTime", 1 },
	{ "local r = math.random(1, 6)", false, "math.random", 1 },
	{ "local rng = Random.new()", false, "Random.new()", 1 },
	{ "local rng = Random.new(seed)", false, "Random.new()", 0 },
	{ 'local S = game:GetService("RunService")', false, "game:", 1 },
	{ "type G = { game: number }", false, "game:", 0 },
	{ "local g = sim.game:Clone()", false, "game:", 0 },
	-- STANDBY Dec 4: Roblox's global clocks and the workspace global. Mutation (seen): drop the time rule's frontier
	-- (`time%s*%(`) and the `os.time()` row fails with 1; drop `[.:]%a` from the workspace rule and the type-field row
	-- fails with 1.
	{ "local t = time()", false, "time()", 1 },
	{ "local t = os.time()", false, "time()", 0 },
	{ "local t = GameClock.time()", false, "time()", 0 },
	{ "local t = clock:time()", false, "time()", 0 },
	{ "local dt = elapsedTime()", false, "elapsedTime()", 1 },
	{ "local g = workspace.Gravity", false, "workspace", 1 },
	{ "local r = workspace:Raycast(o, d)", false, "workspace", 1 },
	{ "type W = { workspace: Workspace }", false, "workspace", 0 },
	{ "local s = self.workspace.Gravity", false, "workspace", 0 },
	{ "local now = Workspace:GetServerTimeNow()", false, "GetServerTimeNow", 1 },
	{ "local d = ws.DistributedGameTime", false, "DistributedGameTime", 1 },
	{ "local d = ws.DistributedGameTimeX", false, "DistributedGameTime", 0 },
	{ "-- os.clock" .. CALL .. " and game:GetService in a comment", false, "os.clock", 0 },
	{ "--[[ tick() math.random() ]] local x = 1", false, "tick", 0 },
	{ 'print("os.clock' .. CALL .. ' in a string")', false, "os.clock", 0 },
	{ "local s = [[ os.clock" .. CALL .. " ]]", false, "os.clock", 0 },
	{ "for k, v in pairs(t) do end", true, "pairs", 1 },
	{ "for k, v in pairs(t) do end", true, KEYED, 0 },
	{ "for i, v in ipairs(t) do end", true, "pairs", 0 },
	{ "for k, v in next, t do end", true, "in next", 1 },
	{ "if next(t) == nil then end", true, "in next", 0 },
	{ "for k, v in map do\nend", true, KEYED, 1 },
	{ "for id in board.log do\nend", true, KEYED, 1 },
	{ "for k: string in set :: { [string]: boolean } do\nend", true, KEYED, 1 },
	{ "for _, v in list do\nend", true, KEYED, 0 },
	{ "for i, v in list do\nend", true, KEYED, 0 },
	{ 'for w in string.gmatch(s, "%a+") do\nend', true, KEYED, 0 },
	{ 'for w in s:gmatch("%a+") do\nend', true, KEYED, 0 },
	{ "for i = 1, #ins do\nend", true, KEYED, 0 },
	-- off the sim path the iteration rules don't run
	{ "for k, v in pairs(t) do end", false, "pairs", 0 },
	{ "for k, v in map do\nend", false, KEYED, 0 },
}

return function(test)
	test(
		"T-160 A3: each rule catches its pattern and skips comments, strings, fields and seeded / index forms",
		function()
			for _, c in CASES do
				local src, sim, kind, want = c[1] :: string, c[2] :: boolean, c[3] :: string, c[4] :: number
				local got = DeterminismLint.scan(src, sim)[kind] or 0
				expect.equal(got, want, `{kind} in {src} (sim path {sim})`)
			end
		end
	)

	test(
		"T-160 A3: scope = src/shared + the sim closure (specs out), iteration rules on the closure only",
		function()
			local s = DeterminismLint.scope({
				"src/shared/Config.luau",
				"src/shared/Net.luau",
				"src/server/Services/BallService.luau",
				"tests/MatchSim.luau",
				"tests/MatchSim.spec.luau",
				"tests/Other.luau",
				"tools/match_record.luau",
				"tools/sim_sweep.luau",
				"docs/x.md",
			}, {
				["tools/match_record.luau"] = true,
				["tests/MatchSim.luau"] = true,
				["tests/MatchSim.spec.luau"] = true,
				["src/shared/Config.luau"] = true,
				["rokit.toml"] = true,
			})
			expect.equal(s["src/shared/Config.luau"], true)
			expect.equal(s["src/shared/Net.luau"], false)
			expect.equal(s["tests/MatchSim.luau"], true)
			expect.equal(s["tools/match_record.luau"], true)
			for _, out in
				{
					"src/server/Services/BallService.luau",
					"tests/MatchSim.spec.luau",
					"tests/Other.luau",
					"tools/sim_sweep.luau",
					"docs/x.md",
					"rokit.toml",
				}
			do
				expect.equal(s[out], nil, out)
			end
		end
	)

	test("T-160 A3: check fails over the cap, flags stale and malformed entries", function()
		local hits = { ["a.luau"] = { ["os.clock"] = 2, [KEYED] = 1 }, ["b.luau"] = { pairs = 1 } }
		local allow: { DeterminismLint.Allow } = {
			{ file = "a.luau", kind = "os.clock", max = 1, reason = "a reason that is long enough" },
			{ file = "a.luau", kind = KEYED, max = 1, reason = "a reason that is long enough" },
			{ file = "c.luau", kind = "tick", max = 1, reason = "a reason that is long enough" },
			{ file = "b.luau", kind = "pairs", max = 1, reason = "short" },
			{ file = "b.luau", kind = "nope", max = 1, reason = "a reason that is long enough" },
		}
		local bad, stale, malformed = DeterminismLint.check(hits, allow)
		expect.equal(table.concat(bad, "; "), "a.luau: 2 x os.clock" .. " (allowed 1)")
		expect.equal(#stale, 2) -- c.luau has no hit; b.luau has no "nope" hit
		expect.equal(#malformed, 2) -- the short reason, the unknown kind
	end)

	test("T-160 A3: the real tree — every hit is in tests/DeterminismAllow.luau, no stale entry", function()
		local g = ImpactIO.graph()
		assert(g, "git ls-files failed")
		local c = TestImpact.closure(g, "tools/match_record.luau")
		expect.equal(#c.dynamic, 0, `dynamic require in the sim closure: {c.dynamic[1]}`)
		local all: { string } = {}
		for p in g.tree.files do
			table.insert(all, p)
		end
		local scope = DeterminismLint.scope(all, c.files)
		local hits: { [string]: DeterminismLint.Counts } = {}
		local nSim, nShared = 0, 0
		for p, sim in scope do
			if sim then
				nSim += 1
			else
				nShared += 1
			end
			local h = DeterminismLint.scan(fs.readFile(p), sim)
			if next(h) ~= nil then
				hits[p] = h
			end
		end
		expect.truthy(nSim >= 30 and nShared >= 30, `scope too small: {nSim} sim, {nShared} shared-only`)
		expect.truthy(
			scope["tests/MatchSim.luau"] and scope["src/shared/BotBrain.luau"],
			"sim path lost MatchSim"
		)
		for p in scope do
			local covered = false
			for _, d in SCAN_DIRS do
				covered = covered or string.sub(p, 1, #d + 1) == d .. "/"
			end
			expect.truthy(covered, `{p} is in scope but outside SCAN_DIRS (add its folder there)`)
		end
		local bad, stale, malformed = DeterminismLint.check(hits, DeterminismAllow)
		expect.equal(
			#bad,
			0,
			"use GameClock / a seeded Random / sorted keys or an array, or add an entry with a reason to "
				.. "tests/DeterminismAllow.luau: "
				.. table.concat(bad, "; ")
		)
		expect.equal(#stale, 0, table.concat(stale, "; "))
		expect.equal(#malformed, 0, table.concat(malformed, "; "))
	end)
end
