--!strict
-- T-139 part 1: where do frame stalls come from? A per-frame handler probe.
--
-- Pure tally (tests/PerfProbe.spec): `record` adds one handler call's ms to the tally and to the current frame, `endFrame`
-- closes a frame with its real duration (dtMs) and heap (gcinfo KB), `summary` gives per handler n / mean / p50 / p99 /
-- max ms, the frame-time histogram (<= 16.7 / <= 33 / <= 50 / > 50 ms) and every spike frame (dt > SPIKE_MS) with the
-- handlers that ran in it (top 3 by ms), our handlers' total ms in it, its heap drop (> GC_DROP_KB = a GC ran) and the
-- marks set during it (rally start, swap, banner ... set by the harness).
--
-- Wrapper: every per-frame handler in src is connected through `PerfProbe.wrap(name, fn)`. When the probe is not
-- available (live game with Config.Debug.PerfProbe false) `wrap` returns `fn` itself: zero cost. When available (Studio,
-- or the flag), each call is wrapped in debug.profilebegin(name) / profileend (named bars in the MicroProfiler, Ctrl+F6),
-- and timed with os.clock only while a tally is active (PerfProbe.start, from the Studio debug bridges in
-- PerfProbeController / PerfProbeService). The frame boundary (endFrame) is driven by those thin wrappers.
-- A handler that errors skips its profileend (the engine closes the dangling label at the frame end) and its record.

local PerfProbe = {}

PerfProbe.SPIKE_MS = 33 -- a frame longer than this is a spike frame (T-139: "handlers running in any frame whose dt > 33 ms")
PerfProbe.GC_DROP_KB = 5 * 1024 -- a heap drop of more than 5 MB across a spike frame = a GC ran in it
PerfProbe.BUCKETS = { 16.7, 33, 50 } -- histogram edges; the last bucket is > 50 ms
PerfProbe.MAX_SAMPLES = 60000 -- per handler (~16 min at 60 Hz); beyond it n / mean / max still count, percentiles use the first ones
PerfProbe.MAX_SPIKES = 500

export type HandlerTally = { n: number, sum: number, max: number, samples: { number } }
export type Spike = {
	frame: number,
	dtMs: number,
	ourMs: number, -- sum of every wrapped handler's ms in that frame
	heapDropKb: number, -- heap before - heap after (positive = memory freed)
	gc: boolean,
	top: { { name: string, ms: number } },
	marks: { string },
}
export type Tally = {
	handlers: { [string]: HandlerTally },
	frames: number,
	hist: { number },
	current: { [string]: number },
	currentMarks: { string },
	lastHeapKb: number?,
	spikes: { Spike },
	spikeCount: number,
	worstDtMs: number,
	frameSumMs: number,
	gcFrames: number,
	ourSamples: { number }, -- per frame: every wrapped handler's ms summed (the whole step of our code)
	ourMax: number,
}

function PerfProbe.newTally(): Tally
	return {
		handlers = {},
		frames = 0,
		hist = { 0, 0, 0, 0 },
		current = {},
		currentMarks = {},
		lastHeapKb = nil,
		spikes = {},
		spikeCount = 0,
		worstDtMs = 0,
		frameSumMs = 0,
		gcFrames = 0,
		ourSamples = {},
		ourMax = 0,
	}
end

function PerfProbe.record(t: Tally, name: string, ms: number)
	local h = t.handlers[name]
	if not h then
		h = { n = 0, sum = 0, max = 0, samples = {} }
		t.handlers[name] = h
	end
	h.n += 1
	h.sum += ms
	if ms > h.max then
		h.max = ms
	end
	if #h.samples < PerfProbe.MAX_SAMPLES then
		table.insert(h.samples, ms)
	end
	t.current[name] = (t.current[name] or 0) + ms
end

function PerfProbe.mark(t: Tally, label: string)
	table.insert(t.currentMarks, label)
end

-- The histogram bucket of one frame time: 1 = <= 16.7, 2 = <= 33, 3 = <= 50, 4 = > 50 ms.
function PerfProbe.bucket(dtMs: number): number
	for i, edge in PerfProbe.BUCKETS do
		if dtMs <= edge then
			return i
		end
	end
	return #PerfProbe.BUCKETS + 1
end

local function topOf(current: { [string]: number }, k: number): ({ { name: string, ms: number } }, number)
	local list: { { name: string, ms: number } } = {}
	local total = 0
	for name, ms in current do
		table.insert(list, { name = name, ms = ms })
		total += ms
	end
	table.sort(list, function(a, b)
		if a.ms ~= b.ms then
			return a.ms > b.ms
		end
		return a.name < b.name
	end)
	while #list > k do
		table.remove(list)
	end
	return list, total
end

-- Closes the current frame. dtMs = the frame's real duration; heapKb = gcinfo() at the boundary (nil = not measured).
function PerfProbe.endFrame(t: Tally, dtMs: number, heapKb: number?)
	t.frames += 1
	t.frameSumMs += dtMs
	t.hist[PerfProbe.bucket(dtMs)] += 1
	if dtMs > t.worstDtMs then
		t.worstDtMs = dtMs
	end
	local drop = 0
	if heapKb and t.lastHeapKb then
		drop = t.lastHeapKb - heapKb
	end
	local gc = drop > PerfProbe.GC_DROP_KB
	local top, total = topOf(t.current, 3)
	if #t.ourSamples < PerfProbe.MAX_SAMPLES then
		table.insert(t.ourSamples, total)
	end
	if total > t.ourMax then
		t.ourMax = total
	end
	if dtMs > PerfProbe.SPIKE_MS then
		t.spikeCount += 1
		if gc then
			t.gcFrames += 1
		end
		if #t.spikes < PerfProbe.MAX_SPIKES then
			table.insert(t.spikes, {
				frame = t.frames,
				dtMs = dtMs,
				ourMs = total,
				heapDropKb = drop,
				gc = gc,
				top = top,
				marks = t.currentMarks,
			})
		end
	end
	if heapKb then
		t.lastHeapKb = heapKb
	end
	t.current = {}
	t.currentMarks = {}
end

-- Nearest-rank percentile (p in [0, 1]) of an unsorted list; 0 for an empty list.
function PerfProbe.percentile(samples: { number }, p: number): number
	local n = #samples
	if n == 0 then
		return 0
	end
	local sorted = table.clone(samples)
	table.sort(sorted)
	local rank = math.clamp(math.ceil(p * n), 1, n)
	return sorted[rank]
end

export type HandlerRow = { name: string, n: number, mean: number, p50: number, p99: number, max: number }
export type Summary = {
	frames: number,
	meanDtMs: number,
	worstDtMs: number,
	hist: { number },
	spikeCount: number,
	gcFrames: number,
	our: { p50: number, p99: number, max: number }, -- per frame, all wrapped handlers together
	handlers: { HandlerRow },
	spikes: { Spike },
}

-- Handlers sorted by max ms (descending), then name.
function PerfProbe.summary(t: Tally): Summary
	local rows: { HandlerRow } = {}
	for name, h in t.handlers do
		table.insert(rows, {
			name = name,
			n = h.n,
			mean = if h.n > 0 then h.sum / h.n else 0,
			p50 = PerfProbe.percentile(h.samples, 0.5),
			p99 = PerfProbe.percentile(h.samples, 0.99),
			max = h.max,
		})
	end
	table.sort(rows, function(a, b)
		if a.max ~= b.max then
			return a.max > b.max
		end
		return a.name < b.name
	end)
	return {
		frames = t.frames,
		meanDtMs = if t.frames > 0 then t.frameSumMs / t.frames else 0,
		worstDtMs = t.worstDtMs,
		hist = table.clone(t.hist),
		spikeCount = t.spikeCount,
		gcFrames = t.gcFrames,
		our = {
			p50 = PerfProbe.percentile(t.ourSamples, 0.5),
			p99 = PerfProbe.percentile(t.ourSamples, 0.99),
			max = t.ourMax,
		},
		handlers = rows,
		spikes = t.spikes,
	}
end

-- Text for STATUS / the console.
function PerfProbe.format(s: Summary, maxHandlers: number?, maxSpikes: number?): string
	local lines = {
		string.format(
			"frames %d, mean dt %.2f ms, worst %.1f ms | <=16.7: %d  <=33: %d  <=50: %d  >50: %d | spikes %d (GC in %d)",
			s.frames,
			s.meanDtMs,
			s.worstDtMs,
			s.hist[1],
			s.hist[2],
			s.hist[3],
			s.hist[4],
			s.spikeCount,
			s.gcFrames
		),
		string.format(
			"  our handlers per frame: p50 %.3f  p99 %.3f  max %.2f ms",
			s.our.p50,
			s.our.p99,
			s.our.max
		),
	}
	for i, r in s.handlers do
		if i > (maxHandlers or 15) then
			break
		end
		table.insert(
			lines,
			string.format(
				"  %-34s n %6d  mean %.3f  p50 %.3f  p99 %.3f  max %.2f ms",
				r.name,
				r.n,
				r.mean,
				r.p50,
				r.p99,
				r.max
			)
		)
	end
	for i, sp in s.spikes do
		if i > (maxSpikes or 20) then
			break
		end
		local parts = {}
		for _, h in sp.top do
			table.insert(parts, string.format("%s %.2f", h.name, h.ms))
		end
		table.insert(
			lines,
			string.format(
				"  spike f%d dt %.1f ms, ours %.2f ms, heap drop %.0f KB%s | %s%s",
				sp.frame,
				sp.dtMs,
				sp.ourMs,
				sp.heapDropKb,
				if sp.gc then " (GC)" else "",
				table.concat(parts, ", "),
				if #sp.marks > 0 then " | marks: " .. table.concat(sp.marks, ", ") else ""
			)
		)
	end
	return table.concat(lines, "\n")
end

-- Wrapper state (one per VM: the client and the server each have their own).
local available = false
local active: Tally? = nil
local clock: () -> number = os.clock
local dbg = debug :: any
local profileBegin: (string) -> () = dbg.profilebegin or function(_: string) end
local profileEnd: () -> () = dbg.profileend or function() end

-- Set by the bootstraps before any Start: Studio (or the engine-test gate) or Config.Debug.PerfProbe.
function PerfProbe.setAvailable(on: boolean)
	available = on
end

function PerfProbe.isAvailable(): boolean
	return available
end

-- Starts tallying into `t` (nil stops). Only wrapped handlers count, and only if they were wrapped while available.
function PerfProbe.setActive(t: Tally?)
	active = t
end

function PerfProbe.getActive(): Tally?
	return active
end

-- Tests: a fake clock / profiler.
function PerfProbe._setHooksForTests(c: (() -> number)?, begin: ((string) -> ())?, finish: (() -> ())?)
	clock = c or os.clock
	profileBegin = begin or dbg.profilebegin or function(_: string) end
	profileEnd = finish or dbg.profileend or function() end
end

function PerfProbe.wrap<A...>(name: string, fn: (A...) -> ()): (A...) -> ()
	if not available then
		return fn
	end
	return function(...: A...)
		profileBegin(name)
		local t = active
		if t then
			local c0 = clock()
			fn(...)
			PerfProbe.record(t, name, (clock() - c0) * 1000)
		else
			fn(...)
		end
		profileEnd()
	end
end

return PerfProbe
