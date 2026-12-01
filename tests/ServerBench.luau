--!strict
-- T-139 server suspects 2 / 3 (Coder B): an offline timing tally for the server-side pure hot paths, measured inside a
-- headless MatchSim run (tools/server_bench). The live server runs the same shared code (BotDriver / BotBrain / BallSim /
-- MatchLog / BotViewOf / StillpointMath), so their per-call cost here ranks the static-read suspects with numbers.
--
-- `wrap(b, name, fn)` returns a function that calls `fn` with the same arguments and returns its results, timing it with
-- the bench clock and the heap (KB) around it. Every call is tallied **inclusive** by name (a nested wrapped call counts in
-- its own row and in its caller's). Only top-level calls (no wrapped caller) add to the current frame, so a frame's
-- total is never double-counted. `endFrame(b, simMs)` closes a frame; the worst frames by our total are kept with
-- their top 3 names. A heap that shrinks during a call (a GC step ran) is counted as `gcHit`, not as negative KB.
local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local MatchLog = require("../src/shared/MatchLog")
local PerfProbe = require("../src/shared/PerfProbe")
local StillpointMath = require("../src/shared/StillpointMath")

local ServerBench = {}

ServerBench.WORST = 10 -- worst frames kept
ServerBench.MAX_SAMPLES = 200000 -- per name; past it n / sum / max still count

export type Row = {
	n: number,
	sumMs: number,
	maxMs: number,
	ms: { number },
	kb: { number },
	gcHit: number,
	top: number, -- calls with no wrapped caller
}
export type Frame = { frame: number, ourMs: number, simMs: number, top: { { name: string, ms: number } } }
export type Bench = {
	rows: { [string]: Row },
	depth: number,
	frame: number,
	current: { [string]: number },
	frameMs: { number }, -- our total per frame
	simMs: { number }, -- whole sim frame per frame
	worst: { Frame },
	clock: () -> number, -- seconds
	heap: () -> number, -- KB
}

function ServerBench.new(clock: (() -> number)?, heap: (() -> number)?): Bench
	return {
		rows = {},
		depth = 0,
		frame = 0,
		current = {},
		frameMs = {},
		simMs = {},
		worst = {},
		clock = clock or os.clock,
		heap = heap or gcinfo,
	}
end

local function rowOf(b: Bench, name: string): Row
	local r = b.rows[name]
	if not r then
		r = { n = 0, sumMs = 0, maxMs = 0, ms = {}, kb = {}, gcHit = 0, top = 0 }
		b.rows[name] = r
	end
	return r
end

-- One finished call (pure: the spec drives it directly too).
function ServerBench.record(b: Bench, name: string, ms: number, kb: number, top: boolean)
	local r = rowOf(b, name)
	r.n += 1
	r.sumMs += ms
	if ms > r.maxMs then
		r.maxMs = ms
	end
	if #r.ms < ServerBench.MAX_SAMPLES then
		table.insert(r.ms, ms)
		if kb >= 0 then
			table.insert(r.kb, kb)
		end
	end
	if kb < 0 then
		r.gcHit += 1
	end
	if top then
		r.top += 1
		b.current[name] = (b.current[name] or 0) + ms
	end
end

function ServerBench.wrap<A..., R...>(b: Bench, name: string, fn: (A...) -> R...): (A...) -> R...
	local function finish(t0: number, k0: number, ...: any): ...any
		local ms = (b.clock() - t0) * 1000
		local kb = b.heap() - k0
		b.depth -= 1
		ServerBench.record(b, name, ms, kb, b.depth == 0)
		return ...
	end
	-- No `:: any` cast on the tail call: a type assertion keeps only the first value (tests/ServerBench.spec row 1).
	local g: any = function(...)
		b.depth += 1
		local k0 = b.heap()
		local t0 = b.clock()
		return finish(t0, k0, (fn :: any)(...))
	end
	return g
end

-- Closes a frame: our top-level total, the sim frame's own ms, the worst-frame list.
function ServerBench.endFrame(b: Bench, simMs: number)
	b.frame += 1
	local total = 0
	local names = {}
	for name, ms in b.current do
		total += ms
		table.insert(names, { name = name, ms = ms })
	end
	table.sort(names, function(x, y)
		if x.ms ~= y.ms then
			return x.ms > y.ms
		end
		return x.name < y.name
	end)
	local top = {}
	for i = 1, math.min(3, #names) do
		top[i] = names[i]
	end
	table.insert(b.frameMs, total)
	table.insert(b.simMs, simMs)
	if total > 0 then
		table.insert(b.worst, { frame = b.frame, ourMs = total, simMs = simMs, top = top })
		table.sort(b.worst, function(x, y)
			if x.ourMs ~= y.ourMs then
				return x.ourMs > y.ourMs
			end
			return x.frame < y.frame
		end)
		if #b.worst > ServerBench.WORST then
			table.remove(b.worst)
		end
	end
	b.current = {}
end

-- Installs a wrapper over `module[name]` and returns the undo.
function ServerBench.patch(b: Bench, module: any, field: string, label: string): () -> ()
	local original = module[field]
	assert(type(original) == "function", `{label}: not a function`)
	module[field] = ServerBench.wrap(b, label, original)
	return function()
		module[field] = original
	end
end

-- The server hot paths tools/server_bench wraps (module, field, label). BotViewOf is frozen, so it is not wrapped:
-- replan minus assign is the world build. Most of BotBrain's planning is local functions, so it shows inside assign.
function ServerBench.targets(): { { any } }
	return {
		{ BotDriver, "replan", "BotDriver.replan" },
		{ BotDriver, "commitCheck", "BotDriver.commitCheck" },
		{ BotDriver, "intentTick", "BotDriver.intentTick" },
		{ BotDriver, "blockReaim", "BotDriver.blockReaim" },
		{ BotBrain, "assign", "BotBrain.assign" },
		{ BotBrain, "targets", "BotBrain.targets" },
		{ BotBrain, "attackAim", "BotBrain.attackAim" },
		{ BotBrain, "commitDefence", "BotBrain.commitDefence" },
		{ BotBrain, "intentTick", "BotBrain.intentTick" },
		{ BotBrain, "blockReread", "BotBrain.blockReread" },
		{ BotBrain, "serveTask", "BotBrain.serveTask" },
		{ BallSim, "plan", "BallSim.plan" },
		{ MatchLog, "encode", "MatchLog.encode" },
		{ StillpointMath, "prepare", "StillpointMath.prepare" },
	}
end

-- Wraps every ServerBench.targets() entry; returns the undo (restores all, in reverse order).
function ServerBench.install(b: Bench): () -> ()
	local undo = {}
	for _, t in ServerBench.targets() do
		table.insert(undo, ServerBench.patch(b, t[1], t[2], t[3]))
	end
	return function()
		for i = #undo, 1, -1 do
			undo[i]()
		end
	end
end

export type Line = {
	name: string,
	n: number,
	top: number,
	meanMs: number,
	p50: number,
	p99: number,
	maxMs: number,
	kbP50: number,
	kbP99: number,
	gcHit: number,
	totalMs: number,
}

-- Rows sorted by total ms (descending), then name.
function ServerBench.lines(b: Bench): { Line }
	local out: { Line } = {}
	for name, r in b.rows do
		table.insert(out, {
			name = name,
			n = r.n,
			top = r.top,
			meanMs = if r.n > 0 then r.sumMs / r.n else 0,
			p50 = PerfProbe.percentile(r.ms, 0.5),
			p99 = PerfProbe.percentile(r.ms, 0.99),
			maxMs = r.maxMs,
			kbP50 = PerfProbe.percentile(r.kb, 0.5),
			kbP99 = PerfProbe.percentile(r.kb, 0.99),
			gcHit = r.gcHit,
			totalMs = r.sumMs,
		})
	end
	table.sort(out, function(x, y)
		if x.totalMs ~= y.totalMs then
			return x.totalMs > y.totalMs
		end
		return x.name < y.name
	end)
	return out
end

function ServerBench.format(b: Bench): string
	local out = {
		string.format(
			"%-28s %8s %7s %8s %8s %8s %8s %8s %8s %6s %9s",
			"name (inclusive)",
			"n",
			"top",
			"mean ms",
			"p50",
			"p99",
			"max",
			"KB p50",
			"KB p99",
			"gcHit",
			"total ms"
		),
	}
	for _, l in ServerBench.lines(b) do
		table.insert(
			out,
			string.format(
				"%-28s %8d %7d %8.4f %8.4f %8.4f %8.3f %8.1f %8.1f %6d %9.1f",
				l.name,
				l.n,
				l.top,
				l.meanMs,
				l.p50,
				l.p99,
				l.maxMs,
				l.kbP50,
				l.kbP99,
				l.gcHit,
				l.totalMs
			)
		)
	end
	local frames = #b.frameMs
	local over = { 0, 0, 0 }
	for _, ms in b.frameMs do
		if ms > 1 then
			over[1] += 1
		end
		if ms > 4 then
			over[2] += 1
		end
		if ms > 8 then
			over[3] += 1
		end
	end
	table.insert(
		out,
		string.format(
			"frames %d: ours p50 %.3f p99 %.3f max %.3f ms (> 1 ms %d, > 4 ms %d, > 8 ms %d); sim frame p50 %.3f p99 %.3f max %.3f ms",
			frames,
			PerfProbe.percentile(b.frameMs, 0.5),
			PerfProbe.percentile(b.frameMs, 0.99),
			PerfProbe.percentile(b.frameMs, 1),
			over[1],
			over[2],
			over[3],
			PerfProbe.percentile(b.simMs, 0.5),
			PerfProbe.percentile(b.simMs, 0.99),
			PerfProbe.percentile(b.simMs, 1)
		)
	)
	for _, f in b.worst do
		local parts = {}
		for _, t in f.top do
			table.insert(parts, string.format("%s %.3f", t.name, t.ms))
		end
		table.insert(
			out,
			string.format(
				"  worst frame %d: ours %.3f ms (sim %.3f): %s",
				f.frame,
				f.ourMs,
				f.simMs,
				table.concat(parts, ", ")
			)
		)
	end
	return table.concat(out, "\n")
end

return ServerBench
