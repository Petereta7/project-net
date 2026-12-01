--!strict
-- T-139 server suspects 2 / 3 (Coder B): tests/ServerBench, the offline timing tally tools/server_bench runs over a
-- MatchSim match. Rows: the wrapper is transparent (arguments, every return incl. nil holes, a whole match plays the
-- same with every target wrapped), nested calls are inclusive per name but counted once per frame, a shrinking heap
-- is a gcHit (not negative KB), the worst-frame list, patch / install undo, frozen modules refused.

local MatchSim = require("./MatchSim")
local ServerBench = require("./ServerBench")
local expect = require("./expect")

-- A fake clock / heap the test steps by hand.
type Fake = { t: number, kb: number }
local function fakeBench(): (ServerBench.Bench, Fake)
	local f: Fake = { t = 0, kb = 1000 }
	local b = ServerBench.new(function(): number
		return f.t
	end, function(): number
		return f.kb
	end)
	return b, f
end

local function statsLine(stats: MatchSim.Stats): string
	local keys = {}
	for k in stats do
		table.insert(keys, k)
	end
	table.sort(keys)
	local parts = {}
	for _, k in keys do
		table.insert(parts, k .. "=" .. tostring(stats[k]))
	end
	return table.concat(parts, " ")
end

local function runMatch(): (string, string)
	local stats, sim = MatchSim.run({ fps = 60, teamSize = 6, seed = 7, practice = true, record = true }, 3)
	return statsLine(stats), table.concat((sim :: any).events, "\n")
end

return function(test)
	test("wrap passes the arguments and every result through, nil holes included", function()
		local b = ServerBench.new()
		local f = ServerBench.wrap(b, "f", function(a: number, c: string?): (number?, string?, number?)
			return nil, c, a * 2
		end)
		local x, y, z = f(4, "k")
		expect.equal(select("#", f(4, nil)), 3, "result count")
		expect.equal(x, nil)
		expect.equal(y, "k")
		expect.equal(z, 8)
		expect.equal(b.rows.f.n, 2, "two calls")
		expect.equal(b.depth, 0, "depth back to 0")
	end)

	test("a nested call is inclusive in its own row; the frame counts only the top-level call", function()
		local b, f = fakeBench()
		local inner = ServerBench.wrap(b, "inner", function()
			f.t += 0.002 -- 2 ms
			f.kb += 10
		end)
		local outer = ServerBench.wrap(b, "outer", function()
			f.t += 0.001
			inner()
			f.t += 0.001
		end)
		outer()
		ServerBench.endFrame(b, 9)
		expect.near(b.rows.outer.sumMs, 4, 1e-9, "outer inclusive")
		expect.near(b.rows.inner.sumMs, 2, 1e-9, "inner own")
		expect.equal(b.rows.inner.top, 0, "inner not top-level")
		expect.equal(b.rows.outer.top, 1)
		expect.near(b.frameMs[1], 4, 1e-9, "frame total = outer only (not 6)")
		expect.equal(b.simMs[1], 9)
		expect.equal(b.rows.inner.kb[1], 10, "KB per call")
	end)

	test("a heap that shrinks during a call is a gcHit, not a negative KB sample", function()
		local b, f = fakeBench()
		local g = ServerBench.wrap(b, "g", function()
			f.kb -= 500
		end)
		g()
		expect.equal(b.rows.g.gcHit, 1)
		expect.equal(#b.rows.g.kb, 0, "no KB sample")
		expect.equal(#b.rows.g.ms, 1, "ms still sampled")
	end)

	test(
		"worst frames: sorted by our ms, capped at WORST, top 3 names each; empty frames are not kept",
		function()
			local b = ServerBench.new()
			for i = 1, ServerBench.WORST + 5 do
				ServerBench.record(b, "a", i, 0, true)
				ServerBench.record(b, "b", i / 2, 0, true)
				ServerBench.record(b, "c", 0.1, 0, true)
				ServerBench.record(b, "d", 0.01, 0, true)
				ServerBench.endFrame(b, 100)
			end
			ServerBench.endFrame(b, 1) -- nothing of ours ran
			expect.equal(#b.frameMs, ServerBench.WORST + 6)
			expect.equal(#b.worst, ServerBench.WORST)
			expect.equal(b.worst[1].frame, ServerBench.WORST + 5, "worst first")
			expect.near(b.worst[1].ourMs, (ServerBench.WORST + 5) * 1.5 + 0.11, 1e-9)
			expect.equal(#b.worst[1].top, 3)
			expect.equal(b.worst[1].top[1].name, "a")
			expect.equal(b.worst[1].top[3].name, "c", "d is 4th, dropped")
			expect.equal(b.frameMs[#b.frameMs], 0)
			local text = ServerBench.format(b)
			expect.truthy(string.find(text, "worst frame 15: ours", 1, true), "format names the worst frame")
		end
	)

	test("patch / install undo restore the originals; a frozen module is refused", function()
		local b = ServerBench.new()
		local m = {
			f = function(): number
				return 1
			end,
		}
		local orig = m.f
		local undo = ServerBench.patch(b, m, "f", "m.f")
		expect.truthy(m.f ~= orig, "wrapped")
		expect.equal(m.f(), 1)
		undo()
		expect.equal(m.f, orig, "restored")
		expect.throws(function()
			ServerBench.patch(b, table.freeze({ f = orig }), "f", "frozen")
		end, "frozen refused")
		local before = {}
		for _, t in ServerBench.targets() do
			table.insert(before, t[1][t[2]])
		end
		local undoAll = ServerBench.install(b)
		for i, t in ServerBench.targets() do
			expect.truthy(t[1][t[2]] ~= before[i], `{t[3]} wrapped`)
		end
		undoAll()
		for i, t in ServerBench.targets() do
			expect.equal(t[1][t[2]], before[i], `{t[3]} restored`)
		end
	end)

	test("a match with every target wrapped plays exactly as the plain one (stats + event log)", function()
		local plainStats, plainEvents = runMatch()
		local b = ServerBench.new()
		local undo = ServerBench.install(b)
		local ok, wrappedStats, wrappedEvents = pcall(runMatch)
		undo()
		assert(ok, tostring(wrappedStats))
		expect.equal(wrappedStats, plainStats, "stats")
		expect.truthy(wrappedEvents == plainEvents, "event log identical")
		expect.truthy(#plainEvents > 1000, "the log is a real match")
		expect.truthy(
			b.rows["BotDriver.replan"].n > 0 and b.rows["BotBrain.assign"].n > 0,
			"the planner ran wrapped"
		)
		expect.truthy(b.rows["MatchLog.encode"].n > 0, "the recorder ran wrapped")
	end)
end
