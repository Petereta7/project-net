--!strict
-- T-139 (offline part, Coder A): where does the server-side bot / ball code spend its frame time?
--
-- Runs one MatchSim match twice on the same seed:
--   1. plain: only MatchSim.frame is timed (the true per-frame cost, no wrapper overhead inside it);
--   2. wrapped: every exported function of the hot shared modules (BotBrain, BotDriver, BotTeam, BallSim, ...) goes through
--      a timing wrapper that keeps inclusive and self time (self = inclusive minus wrapped callees) and the heap growth
--      (gcinfo delta, KB) per call.
-- The wrapped run's stats must equal the plain run's (the wrappers change nothing); the tool says so or stops.
--
-- Prints: frame ms p50 / p99 / max (plain), heap growth per frame, then per function: calls, calls per frame, self ms
-- total + share of the frame budget used, inclusive mean / p99 / max ms, heap KB per call; then the 10 costliest frames of
-- the wrapped run with their top 3 functions by self time (bursts: a new ball, an aim commit, a Stillpoint prepare).
--
-- Caveats (say them with the numbers):
--   * Lune JIT on the coder's PC, not Roblox's server VM: compare rows with each other, not with the 16.7 ms budget 1:1.
--   * Heap growth is a lower bound: Luau's incremental GC can free memory inside a call; a call whose delta is negative
--     counts as "gc" and is left out of the KB mean.
--   * The wrapper's own cost (measured, printed) lands in the caller's self time once per wrapped callee.
--   * MatchSim is not BotService: BotService's own world() rebuilds, deliver / BotLatency and Recorder sends are not in
--     here (MatchLog.encode is, with --record, because MatchSim emits the same events when recording).
--
-- Usage: lune run tools/perf_bench [seed=8500] [rallies=20] [team=6] [--record] [--top=25]
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local MatchSim = require("../tests/MatchSim")
local PerfProbe = require("../src/shared/PerfProbe")

local MODULES: { { name: string, mod: any } } = {
	{ name = "BotBrain", mod = require("../src/shared/BotBrain") },
	{ name = "BotDriver", mod = require("../src/shared/BotDriver") },
	{ name = "BotTeam", mod = require("../src/shared/BotTeam") },
	{ name = "BotServe", mod = require("../src/shared/BotServe") },
	{ name = "BotViewOf", mod = require("../src/shared/BotViewOf") },
	{ name = "BallSim", mod = require("../src/shared/BallSim") },
	{ name = "BlockResolve", mod = require("../src/shared/BlockResolve") },
	{ name = "StillpointMath", mod = require("../src/shared/StillpointMath") },
	{ name = "TouchMath", mod = require("../src/shared/TouchMath") },
	{ name = "Rules", mod = require("../src/shared/Rules") },
	{ name = "MatchLog", mod = require("../src/shared/MatchLog") },
	{ name = "AttackProbe", mod = require("../src/shared/AttackProbe") },
}

local positional: { string } = {}
local record = false
local top = 25
for _, a in process.args do
	if a == "--record" then
		record = true
	elseif string.sub(a, 1, 6) == "--top=" then
		top = tonumber(string.sub(a, 7)) or top
	else
		table.insert(positional, a)
	end
end
local seed = tonumber(positional[1]) or 8500
local rallies = tonumber(positional[2]) or 20
local teamSize = tonumber(positional[3]) or 6

local function opts(): MatchSim.Options
	return { fps = 60, teamSize = teamSize, seed = seed, practice = true, record = record }
end

local function statsLine(stats: { [string]: number }): string
	local keys = {}
	for k in stats do
		table.insert(keys, k)
	end
	table.sort(keys)
	local parts = {}
	for _, k in keys do
		table.insert(parts, k .. "=" .. string.format("%.6g", stats[k]))
	end
	return table.concat(parts, " ")
end

-- ---------------------------------------------------------------- frame timing (both runs)
type FrameLog = { ms: { number }, kb: { number }, gcFrames: number }
local frameLog: FrameLog = { ms = {}, kb = {}, gcFrames = 0 }
local rawFrame = MatchSim.frame
local onFrameEnd: ((ms: number) -> ())? = nil
local function timedFrame(sim: any)
	local k0 = gcinfo()
	local t0 = os.clock()
	rawFrame(sim)
	local ms = (os.clock() - t0) * 1000
	local kb = gcinfo() - k0
	table.insert(frameLog.ms, ms)
	if kb >= 0 then
		table.insert(frameLog.kb, kb)
	else
		frameLog.gcFrames += 1
	end
	local hook = onFrameEnd
	if hook then
		hook(ms)
	end
end
MatchSim.frame = timedFrame :: any

local function frameSummary(label: string, log: FrameLog)
	local sum = 0
	for _, v in log.ms do
		sum += v
	end
	local kbSum = 0
	for _, v in log.kb do
		kbSum += v
	end
	local over16, over33 = 0, 0
	for _, v in log.ms do
		if v > 1000 / 60 then
			over16 += 1
		end
		if v > 33 then
			over33 += 1
		end
	end
	print(
		string.format(
			"%s: %d frames, frame ms p50 %.3f  p99 %.3f  max %.3f  mean %.3f, > 16.7 ms: %d, > 33 ms: %d | heap growth KB/frame p50 %.1f  p99 %.1f  max %.1f  mean %.1f (%d frames with a GC drop)",
			label,
			#log.ms,
			PerfProbe.percentile(log.ms, 0.5),
			PerfProbe.percentile(log.ms, 0.99),
			PerfProbe.percentile(log.ms, 1),
			sum / math.max(1, #log.ms),
			over16,
			over33,
			PerfProbe.percentile(log.kb, 0.5),
			PerfProbe.percentile(log.kb, 0.99),
			PerfProbe.percentile(log.kb, 1),
			kbSum / math.max(1, #log.kb),
			log.gcFrames
		)
	)
end

-- ---------------------------------------------------------------- 1. plain run
local wall0 = os.clock()
local plainStats = MatchSim.run(opts(), rallies)
local plainWall = os.clock() - wall0
local plainLog = frameLog
frameLog = { ms = {}, kb = {}, gcFrames = 0 }

-- ---------------------------------------------------------------- 2. wrapped run
type Row = {
	calls: number,
	selfMs: number,
	childCalls: number,
	incl: { number },
	kbSum: number,
	kbCalls: number,
	gcCalls: number,
}
local rows: { [string]: Row } = {}
local frameSelf: { [string]: number } = {} -- self ms per function in the current frame
local frameOuter: { [string]: number } = {} -- inclusive ms of the outermost wrapped calls (MatchSim's own calls) this frame
local depth = 0
local childMs: { number } = {}
local childCalls: { number } = {}
local overheadMs = 0 -- per wrapped call, measured below; taken off the caller's self time

local function after(name: string, t0: number, k0: number, ...: any): ...any
	local ms = (os.clock() - t0) * 1000
	local kb = gcinfo() - k0
	local nChild = childCalls[depth]
	local selfMs = math.max(0, ms - childMs[depth] - nChild * overheadMs)
	depth -= 1
	if depth > 0 then
		childMs[depth] += ms
		childCalls[depth] += 1
	else
		frameOuter[name] = (frameOuter[name] or 0) + ms
	end
	local r = rows[name]
	if not r then
		r = { calls = 0, selfMs = 0, childCalls = 0, incl = {}, kbSum = 0, kbCalls = 0, gcCalls = 0 }
		rows[name] = r
	end
	r.calls += 1
	r.selfMs += selfMs
	r.childCalls += nChild
	table.insert(r.incl, ms)
	if kb >= 0 then
		r.kbSum += kb
		r.kbCalls += 1
	else
		r.gcCalls += 1
	end
	frameSelf[name] = (frameSelf[name] or 0) + selfMs
	return ...
end

local function wrapFn(name: string, fn: (...any) -> ...any): (...any) -> ...any
	return function(...: any): ...any
		depth += 1
		childMs[depth] = 0
		childCalls[depth] = 0
		return after(name, os.clock(), gcinfo(), fn(...))
	end
end

-- Wrapper overhead: a wrapped no-op, called many times.
do
	local noop = wrapFn("__noop", function() end)
	local n = 200000
	local t0 = os.clock()
	for _ = 1, n do
		noop()
	end
	local per = (os.clock() - t0) * 1e6 / n
	overheadMs = per / 1000
	rows["__noop"] = nil
	table.clear(frameSelf)
	print(
		string.format(
			"wrapper overhead: %.3f us per wrapped call (taken off the caller's self time per wrapped callee)",
			per
		)
	)
end

local originals: { { mod: any, key: string, fn: any } } = {}
for _, m in MODULES do
	if table.isfrozen(m.mod) then
		print(`not wrapped (frozen module table): {m.name}; its time counts in its callers' self time`)
		continue
	end
	for key, fn in m.mod do
		if type(fn) == "function" then
			table.insert(originals, { mod = m.mod, key = key, fn = fn })
			m.mod[key] = wrapFn(m.name .. "." .. key, fn)
		end
	end
end

type Burst = {
	ms: number,
	frame: number,
	tops: { { name: string, ms: number } },
	outer: { { name: string, ms: number } },
}
local bursts: { Burst } = {}
local frameNo = 0
-- the plain run's 10 costliest frames: their wrapped breakdown is kept too (same seed = the same frames)
local plainWorst: { [number]: Burst } = {}
do
	local idx = {}
	for i = 1, #plainLog.ms do
		idx[i] = i
	end
	table.sort(idx, function(a, b)
		return plainLog.ms[a] > plainLog.ms[b]
	end)
	for i = 1, math.min(10, #idx) do
		plainWorst[idx[i]] = { ms = plainLog.ms[idx[i]], frame = idx[i], tops = {}, outer = {} }
	end
end
onFrameEnd = function(ms: number)
	frameNo += 1
	local pw = plainWorst[frameNo]
	if #bursts < 10 or ms > bursts[#bursts].ms or pw then
		local list = {}
		for name, v in frameSelf do
			table.insert(list, { name = name, ms = v })
		end
		table.sort(list, function(a, b)
			return a.ms > b.ms
		end)
		local tops = {}
		for i = 1, math.min(3, #list) do
			tops[i] = list[i]
		end
		local olist = {}
		for name, v in frameOuter do
			table.insert(olist, { name = name, ms = v })
		end
		table.sort(olist, function(a, b)
			return a.ms > b.ms
		end)
		local outer = {}
		for i = 1, math.min(3, #olist) do
			outer[i] = olist[i]
		end
		if pw then
			pw.tops = tops
			pw.outer = outer
		end
		table.insert(bursts, { ms = ms, frame = frameNo, tops = tops, outer = outer })
		table.sort(bursts, function(a, b)
			return a.ms > b.ms
		end)
		if #bursts > 10 then
			table.remove(bursts)
		end
	end
	table.clear(frameSelf)
	table.clear(frameOuter)
	depth = 0 -- an error caught inside a frame would leave the stack open; each frame starts clean
end

wall0 = os.clock()
local wrappedStats = MatchSim.run(opts(), rallies)
local wrappedWall = os.clock() - wall0
onFrameEnd = nil
for _, o in originals do
	o.mod[o.key] = o.fn
end
MatchSim.frame = rawFrame

-- ---------------------------------------------------------------- report
local same = statsLine(plainStats :: any) == statsLine(wrappedStats :: any)
print(
	string.format(
		"perf_bench seed %d, %d rallies, %dv%d, record %s | plain %.1f s, wrapped %.1f s | stats identical: %s",
		seed,
		rallies,
		teamSize,
		teamSize,
		tostring(record),
		plainWall,
		wrappedWall,
		if same then "yes" else "NO"
	)
)
if not same then
	print("plain:   " .. statsLine(plainStats :: any))
	print("wrapped: " .. statsLine(wrappedStats :: any))
	process.exit(1)
end
frameSummary("plain  ", plainLog)
frameSummary("wrapped", frameLog)

local frames = math.max(1, #frameLog.ms)
local list = {}
local selfTotal = 0
for name, r in rows do
	table.insert(list, { name = name, r = r })
	selfTotal += r.selfMs
end
table.sort(list, function(a, b)
	return a.r.selfMs > b.r.selfMs
end)
print(
	string.format(
		"%-40s %9s %8s %9s %6s %9s %9s %9s %9s",
		"function (by self time)",
		"calls",
		"/frame",
		"self ms",
		"share",
		"incl mean",
		"incl p99",
		"incl max",
		"KB/call"
	)
)
for i = 1, math.min(top, #list) do
	local e = list[i]
	local r = e.r
	local inclSum = 0
	for _, v in r.incl do
		inclSum += v
	end
	print(
		string.format(
			"%-40s %9d %8.2f %9.1f %5.1f%% %9.4f %9.4f %9.3f %9.2f",
			e.name,
			r.calls,
			r.calls / frames,
			r.selfMs,
			100 * r.selfMs / math.max(1e-9, selfTotal),
			inclSum / r.calls,
			PerfProbe.percentile(r.incl, 0.99),
			PerfProbe.percentile(r.incl, 1),
			r.kbSum / math.max(1, r.kbCalls)
		)
	)
end
local function burstLines(title: string, shown: { Burst })
	print(title)
	for _, b in shown do
		local parts = {}
		for _, t in b.tops do
			table.insert(parts, string.format("%s %.2f", t.name, t.ms))
		end
		local oparts = {}
		for _, t in b.outer do
			table.insert(oparts, string.format("%s %.2f", t.name, t.ms))
		end
		print(
			string.format(
				"  #%d %.2f ms -> self: %s | entry (incl): %s",
				b.frame,
				b.ms,
				table.concat(parts, ", "),
				table.concat(oparts, ", ")
			)
		)
	end
end
local pwList = {}
for _, b in plainWorst do
	table.insert(pwList, b)
end
table.sort(pwList, function(a, b)
	return a.ms > b.ms
end)
burstLines(
	"10 costliest frames of the PLAIN run (true ms) -> top 3 self ms in the same frame of the wrapped run:",
	pwList
)
burstLines("10 costliest frames (wrapped run): frame ms -> top 3 self ms", bursts)
