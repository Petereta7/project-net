--!strict
-- T-139 part 2: one `perf` line per minute in a recorded match, so the next live session tells client vs server vs
-- network. Pure (tests/PerfMinute.spec); RecorderService (server), PerfReportController (client) and the headless
-- recorder (tests/MatchRecord, option `perf`) are the thin wrappers.
--
--   server   every Heartbeat's step (its deltaTime, ms) -> `addStep`; `serverStats` = n / p50 / p99 / max for the line
--            and starts the next minute. Samples are capped at Recording.PerfMaxSamples; past it n and max still count,
--            the percentiles use the first samples (as PerfProbe).
--   client   every rendered frame's dt (ms) -> `addFrame`; once per Recording.PerfSeconds `clientReport` = the payload
--            { perf = { frames, spikes, worst, mem } } (spikes = frames longer than Recording.PerfSpikeMs, worst = the
--            longest frame ms, mem = Stats total memory MB) and starts the next minute. Sent on the existing reliable
--            ReplayState remote (NetNames: its other payload is { open }); no per-frame traffic.
--   server   `validReport` checks the untrusted payload (a table, every field a finite number in range, frames and
--            spikes whole numbers, spikes <= frames; anything else -> nil = dropped). `allow` is the per-player rate
--            limit: at most one report per Recording.PerfMinGapSeconds (a refused one is dropped, not queued).
--            `perfEvent` = the line's fields: { server = stats, players = { [userId string] = report } } with the
--            last report each player sent since the previous line.
-- Every ms value in a line is rounded to 0.01 ms (memory to 0.1 MB) so the log stays short.

local PerfProbe = require("./PerfProbe")

local PerfMinute = {}

export type Limits = {
	PerfSpikeMs: number,
	PerfMinGapSeconds: number,
	PerfMaxSamples: number,
	PerfMaxFrames: number,
	PerfMaxFrameMs: number,
	PerfMaxMemoryMb: number,
}

export type ServerTally = { samples: { number }, n: number, max: number }
export type ServerStats = { n: number, p50: number, p99: number, max: number }
export type ClientTally = { frames: number, spikes: number, worst: number, elapsed: number }
export type Report = { frames: number, spikes: number, worst: number, mem: number }
export type Gate = { last: { [number]: number } }

local function round(v: number, perUnit: number): number
	return math.floor(v * perUnit + 0.5) / perUnit -- divide by a whole number: 812.3 stays 812.3
end

local function ms(v: number): number
	return round(v, 100)
end

-- Server ----------------------------------------------------------------------------------------------------------

function PerfMinute.newServer(): ServerTally
	return { samples = {}, n = 0, max = 0 }
end

-- One server step (ms). Non-finite or negative steps are ignored.
function PerfMinute.addStep(t: ServerTally, stepMs: number, limits: Limits)
	if stepMs ~= stepMs or stepMs < 0 or stepMs == math.huge then
		return
	end
	t.n += 1
	if stepMs > t.max then
		t.max = stepMs
	end
	if #t.samples < limits.PerfMaxSamples then
		table.insert(t.samples, stepMs)
	end
end

-- The minute's numbers, and the tally starts over.
function PerfMinute.serverStats(t: ServerTally): ServerStats
	local s = {
		n = t.n,
		p50 = ms(PerfProbe.percentile(t.samples, 0.5)),
		p99 = ms(PerfProbe.percentile(t.samples, 0.99)),
		max = ms(t.max),
	}
	table.clear(t.samples)
	t.n = 0
	t.max = 0
	return s
end

-- Client ----------------------------------------------------------------------------------------------------------

function PerfMinute.newClient(): ClientTally
	return { frames = 0, spikes = 0, worst = 0, elapsed = 0 }
end

-- One rendered frame (dt in ms). Non-finite or negative frames are ignored.
function PerfMinute.addFrame(c: ClientTally, dtMs: number, limits: Limits)
	if dtMs ~= dtMs or dtMs < 0 or dtMs == math.huge then
		return
	end
	c.frames += 1
	if dtMs > limits.PerfSpikeMs then
		c.spikes += 1
	end
	if dtMs > c.worst then
		c.worst = dtMs
	end
end

-- One rendered frame of dtSeconds: tallied, and true when a report is due (PerfSeconds of summed frame time since the
-- last one; the sum restarts at 0, so a report never comes twice in a frame and the period doesn't drift by > 1 frame).
function PerfMinute.clientStep(
	c: ClientTally,
	dtSeconds: number,
	limits: Limits & { PerfSeconds: number }
): boolean
	PerfMinute.addFrame(c, dtSeconds * 1000, limits)
	if dtSeconds == dtSeconds and dtSeconds > 0 and dtSeconds ~= math.huge then
		c.elapsed += dtSeconds
	end
	if c.elapsed >= limits.PerfSeconds then
		c.elapsed = 0
		return true
	end
	return false
end

-- The payload the client sends once per PerfSeconds (memMb = Stats:GetTotalMemoryUsageMb()), and the tally starts over.
function PerfMinute.clientReport(c: ClientTally, memMb: number): { perf: Report }
	local r: Report = { frames = c.frames, spikes = c.spikes, worst = ms(c.worst), mem = round(memMb, 10) }
	c.frames, c.spikes, c.worst = 0, 0, 0
	return { perf = r }
end

-- Server: the untrusted payload -> a clean report, or nil (dropped).
local function finiteIn(v: unknown, lo: number, hi: number): number?
	if type(v) ~= "number" or v ~= v or v < lo or v > hi then
		return nil
	end
	return v
end

local function wholeIn(v: unknown, lo: number, hi: number): number?
	local n = finiteIn(v, lo, hi)
	if n == nil or n ~= math.floor(n) then
		return nil
	end
	return n
end

function PerfMinute.validReport(payload: unknown, limits: Limits): Report?
	if type(payload) ~= "table" then
		return nil
	end
	local p = (payload :: { [any]: unknown }).perf
	if type(p) ~= "table" then
		return nil
	end
	local r = p :: { [any]: unknown }
	local frames = wholeIn(r.frames, 0, limits.PerfMaxFrames)
	local spikes = wholeIn(r.spikes, 0, limits.PerfMaxFrames)
	local worst = finiteIn(r.worst, 0, limits.PerfMaxFrameMs)
	local mem = finiteIn(r.mem, 0, limits.PerfMaxMemoryMb)
	if frames == nil or spikes == nil or worst == nil or mem == nil or spikes > frames then
		return nil
	end
	return { frames = frames, spikes = spikes, worst = ms(worst), mem = round(mem, 10) }
end

-- Rate limit ------------------------------------------------------------------------------------------------------

function PerfMinute.newGate(): Gate
	return { last = {} }
end

-- At most one accepted report per player per PerfMinGapSeconds (`now` = the server's real clock). A refused report
-- doesn't move the window.
function PerfMinute.allow(g: Gate, userId: number, now: number, limits: Limits): boolean
	local last = g.last[userId]
	if last ~= nil and now - last < limits.PerfMinGapSeconds then
		return false
	end
	g.last[userId] = now
	return true
end

-- A player left: its window goes (no table growth over a long server).
function PerfMinute.forget(g: Gate, userId: number)
	g.last[userId] = nil
end

-- The line ------------------------------------------------------------------------------------------------------------

-- The `perf` event's fields (RecorderService:Emit adds ev / frame / t). `reports`: userId -> the player's last report
-- since the previous line (players who sent none are absent). `seconds` = the real time the line covers.
function PerfMinute.perfEvent(
	server: ServerStats,
	reports: { [number]: Report },
	seconds: number
): { [string]: any }
	local players: { [string]: Report } = {}
	for userId, r in reports do
		players[tostring(userId)] = r
	end
	return { seconds = round(seconds, 100), server = server, players = players }
end

return PerfMinute
