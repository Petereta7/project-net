--!strict
-- T-120 part C slice 2: LiveWriter — the live recording writer's state machine, pure (the DataStore, the budget and
-- the clocks come in as functions), so Lune rows drive it with a fake store. RecorderService is the Roblox glue: it
-- feeds MatchLog lines in, runs `pump` from one writer coroutine (the DataStore calls yield there, never in the game
-- loop) and calls `close` from BindToClose.
--
--   * One server = one job; every Bots-mode start is a new match (1, 2, ...). A match's chunks and its index entry go
--     under the UTC day the match began, so a match over midnight stays under one prefix.
--   * `line` / `track` buffer encoded MatchLog lines; `flush` packs them (LiveRecording.pack: <= ChunkBytes, stored
--     under ValueLimitBytes / ValueMargin) into chunk writes, then queues one index write (UpdateAsync with
--     LiveRecording.indexUpdate). A queued index write for the same match is replaced by the newer one (the merge
--     keeps maxima, so the newest entry says everything the older one did), unless its DataStore call is running.
--   * `pump` does at most one DataStore request: the next write the queue allows (budget, backoff), else one step of
--     the retention sweep (only while nothing waits to be written; a removal leaves one remove request of budget for
--     the game). Failures back off; a write dropped after MaxWriteAttempts or by the MaxPendingChunks cap is logged
--     `[NET] recording dropped ...`.
--   * The retention sweep (one per server start): for each day LiveRecording.sweepDays names, list the keys with that
--     day's prefix page by page and remove every key LiveRecording.isExpired picks (only those).
--   * R-123 day cap: every index write's UpdateAsync transform sums `bytes` over the day's entries (all servers), and
--     the writer keeps that day total (no extra request). A flush that would take the day to MaxBytesPerDay turns the
--     match's track off (`capped`: events still written, one log line); events alone reaching EventsStopFactor x the
--     cap stop its chunks (`stopped`; index writes go on). Capped track lines are held for MarkTrackSeconds, so a Bug!
--     mark still writes MarkTrackSeconds of track on each side (the mark event itself is always written).
--   * R-124: the index's `dropped` counts this match's lost chunks / lines (a drop queues a fresh index write).

local LiveRecording = require("./LiveRecording")

local LiveWriter = {}

export type Limits = {
	ChunkBytes: number,
	ValueLimitBytes: number,
	ValueMargin: number,
	KeepDays: number,
	SweepLookbackDays: number,
	MaxPendingChunks: number,
	RetryMinSeconds: number,
	RetryMaxSeconds: number,
	MaxWriteAttempts: number,
	IndexMaxEntries: number,
	MaxBytesPerDay: number,
	EventsStopFactor: number,
	MarkTrackSeconds: number,
}

export type RequestKind = "write" | "update" | "list" | "remove"

export type Deps = {
	now: () -> number, -- real seconds (backoff)
	unix: () -> number, -- unix seconds (day keys, index times)
	budget: (kind: RequestKind) -> number,
	set: (key: string, value: string) -> (boolean, string?), -- SetAsync
	update: (key: string, transform: (old: any) -> any) -> (boolean, string?), -- UpdateAsync
	listPage: (prefix: string, cursor: any) -> (boolean, { string }?, any, string?), -- ok, keys, next cursor (nil = done), err
	remove: (key: string) -> (boolean, string?), -- RemoveAsync
	log: (msg: string) -> (),
}

-- A buffered MatchLog line. t0 / t1 (game s of its first / last sample) are set on `track` lines only; `keep` = a
-- line written even after the match stopped (the Bug! mark event). `bytes` = LiveRecording.storedBytes(text), counted once
-- when the line is added (T-139 suspect 8: the 60 s flush no longer re-scans a minute of lines up to three times).
type Line = { text: string, bytes: number, t0: number?, t1: number?, keep: boolean? }

type Match = {
	n: number,
	day: string,
	start: number,
	chunks: number,
	players: number,
	marks: number,
	lines: { Line },
	bytes: number, -- stored bytes of the chunks queued
	indexed: number, -- `bytes` of the last index entry written (already in the day total)
	dropped: number,
	capped: boolean,
	stopped: boolean,
	ended: boolean,
	held: { Line }, -- capped track lines of the last MarkTrackSeconds (a mark writes them)
	windows: { { number } }, -- mark windows {from, to} (game s): track inside them is written over the cap
}

type Sweep =
	{ days: { string }, prefix: string?, cursor: any, keys: { string }, today: string, done: boolean }

export type Writer = {
	limits: Limits,
	deps: Deps,
	job: string,
	queue: LiveRecording.Queue,
	match: Match?,
	matches: number,
	sweep: Sweep?,
	stats: {
		chunks: number,
		indexes: number,
		dropped: number,
		removed: number,
		failures: number,
		skipped: number, -- lines the day cap left out (not losses)
	},
	dayBytes: { [string]: number }, -- R-123: the day total each day's last index write saw (all servers)
	owners: { [LiveRecording.Write]: Match }, -- queued write -> its match (R-124 drops, R-123 indexed bytes)
	inflight: LiveRecording.Write?, -- the write whose DataStore call is running (never coalesced into)
}

function LiveWriter.new(limits: Limits, deps: Deps, jobId: string): Writer
	return {
		limits = limits,
		deps = deps,
		job = jobId,
		queue = LiveRecording.newQueue({
			maxPendingChunks = limits.MaxPendingChunks,
			retryMinSeconds = limits.RetryMinSeconds,
			retryMaxSeconds = limits.RetryMaxSeconds,
			maxWriteAttempts = limits.MaxWriteAttempts,
		}),
		match = nil,
		matches = 0,
		sweep = nil,
		stats = { chunks = 0, indexes = 0, dropped = 0, removed = 0, failures = 0, skipped = 0 },
		dayBytes = {},
		owners = {},
		inflight = nil,
	}
end

function LiveWriter.active(w: Writer): boolean
	return w.match ~= nil
end

-- The match being recorded: its number and day (nil when none).
function LiveWriter.current(w: Writer): (number?, string?)
	local m = w.match
	if m then
		return m.n, m.day
	end
	return nil, nil
end

-- R-123: the day total this server last saw for `day` (0 before any index write that day).
function LiveWriter.dayBytes(w: Writer, day: string): number
	return w.dayBytes[day] or 0
end

local function queueIndex(w: Writer, m: Match, ended: boolean)
	m.ended = m.ended or ended
	local entry: LiveRecording.IndexEntry = {
		job = LiveRecording.jobPart(w.job),
		match = m.n,
		chunks = m.chunks,
		start = m.start,
		finish = w.deps.unix(),
		players = m.players,
		marks = m.marks,
		ended = m.ended,
		bytes = m.bytes,
		dropped = m.dropped,
		capped = m.capped,
		stopped = m.stopped,
	}
	local key = LiveRecording.indexKey(m.day)
	for _, q in w.queue.items do
		if q.kind == "index" and q.key == key and q.value.match == m.n and q ~= w.inflight then
			q.value = entry -- the merge keeps maxima: the newer entry covers the older one
			return
		end
	end
	LiveRecording.push(w.queue, "index", key, entry)
	w.owners[w.queue.items[#w.queue.items]] = m
end

-- R-124: a queued chunk was lost; its match's index says so.
local function chunkLost(w: Writer, item: LiveRecording.Write)
	local m = w.owners[item]
	w.owners[item] = nil
	if m then
		m.dropped += 1
		queueIndex(w, m, m.ended)
	end
end

-- R-123: the day's bytes as far as this server knows: the last total an index write saw, plus what this match has
-- queued since its own last index write.
local function dayEstimate(w: Writer, m: Match): number
	return (w.dayBytes[m.day] or 0) + math.max(0, m.bytes - m.indexed)
end

local function overlaps(ln: Line, win: { number }): boolean
	return (ln.t1 :: number) >= win[1] and (ln.t0 :: number) <= win[2]
end

local function inWindow(m: Match, ln: Line): boolean
	for _, win in m.windows do
		if overlaps(ln, win) then
			return true
		end
	end
	return false
end

-- R-123: a flush's lines -> the texts to write after the day cap (+ their stored bytes); true when capped / stopped just
-- turned on.
local function choose(w: Writer, m: Match, lines: { Line }): ({ string }, { number }, boolean)
	local L = w.limits
	local changed = false
	local base = dayEstimate(w, m)
	if not m.capped then
		local all = 0
		for _, ln in lines do
			all += ln.bytes
		end
		if base + all >= L.MaxBytesPerDay then
			m.capped, changed = true, true
			w.deps.log(`[NET] recording: day cap reached ({base + all}) - track off (match {m.n})`)
		end
	end
	if m.capped and not m.stopped then
		local events = 0
		for _, ln in lines do
			if ln.t0 == nil then
				events += ln.bytes
			end
		end
		if base + events >= L.EventsStopFactor * L.MaxBytesPerDay then
			m.stopped, changed = true, true
			w.deps.log(
				`[NET] recording: day cap x{L.EventsStopFactor} reached ({base + events}) - chunks off (match {m.n})`
			)
		end
	end
	local out: { string } = {}
	local sizes: { number } = {}
	for _, ln in lines do
		if ln.t0 ~= nil then
			if m.capped and not inWindow(m, ln) then
				table.insert(m.held, ln)
				w.stats.skipped += 1
				continue
			end
		elseif m.stopped and not ln.keep then
			w.stats.skipped += 1
			continue
		end
		table.insert(out, ln.text)
		table.insert(sizes, ln.bytes)
	end
	-- held: only the track lines that reach into the last MarkTrackSeconds
	local latest = -math.huge
	for _, ln in m.held do
		latest = math.max(latest, ln.t1 :: number)
	end
	local keep: { Line } = {}
	for _, ln in m.held do
		if (ln.t1 :: number) >= latest - L.MarkTrackSeconds then
			table.insert(keep, ln)
		end
	end
	m.held = keep
	return out, sizes, changed
end

-- Pack the match's buffered lines into chunk writes + one index write. `ended` = the match is over.
function LiveWriter.flush(w: Writer, ended: boolean)
	local m = w.match
	if not m then
		return
	end
	local lines = m.lines
	m.lines = {}
	local L = w.limits
	local texts, sizes, changed = choose(w, m, lines)
	local chunks, tooBig, stored = LiveRecording.pack(
		texts,
		{ chunkBytes = L.ChunkBytes, valueLimitBytes = L.ValueLimitBytes, valueMargin = L.ValueMargin },
		sizes
	)
	if tooBig > 0 then
		w.stats.dropped += tooBig
		m.dropped += tooBig
		w.deps.log(`[NET] recording dropped {tooBig} line(s) too big for a chunk (match {m.n})`)
	end
	for i, text in chunks do
		local key = LiveRecording.chunkKey(m.day, w.job, m.n, m.chunks + 1)
		if not key then
			w.stats.dropped += 1
			m.dropped += 1
			w.deps.log(`[NET] recording dropped a chunk: key too long (match {m.n}, chunk {m.chunks + 1})`)
			continue
		end
		m.chunks += 1
		m.bytes += stored[i]
		local old = LiveRecording.push(w.queue, "chunk", key, text)
		w.owners[w.queue.items[#w.queue.items]] = m
		if old then
			w.stats.dropped += 1
			w.deps.log(`[NET] recording dropped chunk {old.key}: more than {L.MaxPendingChunks} waiting`)
			chunkLost(w, old)
		end
	end
	if #chunks > 0 or ended or changed or tooBig > 0 then
		queueIndex(w, m, ended)
	end
	if ended then
		w.match = nil
	end
end

-- A new match (a running one is ended first). `header` = the encoded MatchLog header line.
function LiveWriter.begin(w: Writer, header: string)
	if w.match then
		LiveWriter.flush(w, true)
	end
	w.matches += 1
	local unix = w.deps.unix()
	w.match = {
		n = w.matches,
		day = LiveRecording.dayKey(unix),
		start = unix,
		chunks = 0,
		players = 0,
		marks = 0,
		lines = { { text = header, bytes = LiveRecording.storedBytes(header) } },
		bytes = 0,
		indexed = 0,
		dropped = 0,
		capped = false,
		stopped = false,
		ended = false,
		held = {},
		windows = {},
	}
	-- R-123: the match shows in the day index at once, and that write tells the writer the day total before its
	-- first flush (a server starting on a capped day doesn't write a minute of track first)
	queueIndex(w, w.match :: Match, false)
end

-- An event line. `keep` = write it even after the match stopped at EventsStopFactor x the cap (the Bug! mark event).
function LiveWriter.line(w: Writer, text: string, keep: boolean?)
	local m = w.match
	if m then
		table.insert(m.lines, { text = text, bytes = LiveRecording.storedBytes(text), keep = keep })
	end
end

-- R-123: a `track` line whose samples run from game time t0 to t1 (s).
function LiveWriter.track(w: Writer, text: string, t0: number, t1: number)
	local m = w.match
	if m then
		table.insert(m.lines, { text = text, bytes = LiveRecording.storedBytes(text), t0 = t0, t1 = t1 })
	end
end

-- Most humans seen at once (the index's `players`).
function LiveWriter.players(w: Writer, count: number)
	local m = w.match
	if m then
		m.players = math.max(m.players, count)
	end
end

-- A Bug! mark at game time `t`: counted in the index, and the lines so far are flushed at once (a crash after the
-- mark keeps it). R-123: over the day cap, the held track of the MarkTrackSeconds before `t` is written now, and the
-- track up to MarkTrackSeconds after it as it comes.
function LiveWriter.mark(w: Writer, t: number)
	local m = w.match
	if m then
		m.marks += 1
		local S = w.limits.MarkTrackSeconds
		local win = { t - S, t + S }
		table.insert(m.windows, win)
		local back: { Line } = {}
		local held: { Line } = {}
		for _, ln in m.held do
			if overlaps(ln, win) then
				table.insert(back, ln) -- older than every buffered line: they go first
			else
				table.insert(held, ln)
			end
		end
		m.held = held
		for _, ln in m.lines do
			table.insert(back, ln)
		end
		m.lines = back
		LiveWriter.flush(w, false)
	end
end

function LiveWriter.stop(w: Writer)
	LiveWriter.flush(w, true)
end

-- Start the retention sweep (once per server start).
function LiveWriter.startSweep(w: Writer)
	local today = LiveRecording.dayKey(w.deps.unix())
	w.sweep = {
		days = LiveRecording.sweepDays(today, w.limits.KeepDays, w.limits.SweepLookbackDays),
		prefix = nil,
		cursor = nil,
		keys = {},
		today = today,
		done = false,
	}
end

function LiveWriter.sweepDone(w: Writer): boolean
	local s = w.sweep
	return s == nil or s.done
end

-- One sweep request, if the budget allows: list the day's next page; once the whole day is listed, remove its
-- expired keys one by one (never between pages: a removal must not move a list cursor); then the next day.
local function sweepStep(w: Writer): boolean
	local s = w.sweep
	if not s or s.done then
		return false
	end
	local deps = w.deps
	if s.prefix == nil and #s.keys > 0 then
		if deps.budget("remove") < 2 then
			return false
		end
		local key = table.remove(s.keys) :: string
		local ok, err = deps.remove(key)
		if ok then
			w.stats.removed += 1
		else
			w.stats.failures += 1
			deps.log(`[NET] recording sweep: remove {key} failed ({err})`)
		end
		return true
	end
	if s.prefix == nil then
		local day = table.remove(s.days, 1)
		if day == nil then
			s.done = true
			return false
		end
		s.prefix = day .. "/"
		s.cursor = nil
	end
	if deps.budget("list") < 1 then
		return false
	end
	local ok, keys, nextCursor, err = deps.listPage(s.prefix :: string, s.cursor)
	if not ok or keys == nil then
		w.stats.failures += 1
		deps.log(`[NET] recording sweep: list {s.prefix} failed ({err}); day skipped`)
		s.prefix, s.cursor = nil, nil
		return true
	end
	for _, key in keys do
		if LiveRecording.isExpired(key, s.today, w.limits.KeepDays) then
			table.insert(s.keys, key)
		end
	end
	if nextCursor == nil then
		s.prefix, s.cursor = nil, nil
	else
		s.cursor = nextCursor
	end
	return true
end

-- At most one DataStore request. Returns true when a request was made (call again soon), false when there is
-- nothing to do now (no budget, backoff, empty queue, sweep done). `closing` (BindToClose) ignores the backoff and
-- skips the sweep.
function LiveWriter.pump(w: Writer, closing: boolean?): boolean
	local deps = w.deps
	local now = deps.now()
	local q = w.queue
	-- the first write the queue allows now whose own request type has budget (one kind out of budget, e.g. the index
	-- waiting on UpdateAsync, doesn't hold back the other)
	local wr: LiveRecording.Write? = nil
	local budgets: { [string]: number } = {}
	for _, item in q.items do
		if closing or now >= item.retryAt then
			local kind: RequestKind = if item.kind == "index" then "update" else "write"
			local b = budgets[kind] or deps.budget(kind)
			budgets[kind] = b
			if b >= 1 then
				wr = item
				break
			end
		end
	end
	if wr then
		local ok, err
		local entry = wr.value :: LiveRecording.IndexEntry
		local total: number? = nil -- R-123: the day total the (last run of the) transform saw
		w.inflight = wr
		if wr.kind == "index" then
			local max = w.limits.IndexMaxEntries
			ok, err = deps.update(wr.key, function(old: any): any
				local idx = LiveRecording.indexUpdate(old, entry, max)
				total = LiveRecording.dayBytes(idx)
				return idx
			end)
		else
			ok, err = deps.set(wr.key, wr.value :: string)
		end
		w.inflight = nil
		if ok then
			LiveRecording.writeDone(q, wr)
			local m = w.owners[wr]
			w.owners[wr] = nil
			if wr.kind == "index" then
				w.stats.indexes += 1
				local info = LiveRecording.parseKey(wr.key)
				if info and total then
					w.dayBytes[info.day] = total
				end
				if m then
					m.indexed = math.max(m.indexed, entry.bytes or 0)
				end
			else
				w.stats.chunks += 1
			end
		else
			w.stats.failures += 1
			if LiveRecording.writeFailed(q, wr, now) then
				w.stats.dropped += 1
				deps.log(
					`[NET] recording dropped {wr.key} after {w.limits.MaxWriteAttempts} failed writes ({err})`
				)
				if wr.kind == "chunk" then
					chunkLost(w, wr)
				else
					w.owners[wr] = nil
				end
			end
		end
		return true
	end
	if closing or #q.items > 0 then
		return false -- the sweep runs only while nothing waits to be written
	end
	return sweepStep(w)
end

function LiveWriter.pending(w: Writer): number
	return LiveRecording.pending(w.queue)
end

return LiveWriter
