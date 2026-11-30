--!strict
-- T-120 part C slice 2: LiveWriter — the live recording writer's state machine, pure (the DataStore, the budget and
-- the clocks come in as functions), so Lune rows drive it with a fake store. RecorderService is the Roblox glue: it
-- feeds MatchLog lines in, runs `pump` from one writer coroutine (the DataStore calls yield there, never in the game
-- loop) and calls `close` from BindToClose.
--
--   * One server = one job; every Bots-mode start is a new match (1, 2, ...). A match's chunks and its index entry go
--     under the UTC day the match began, so a match over midnight stays under one prefix.
--   * `line` buffers encoded MatchLog lines; `flush` packs them (LiveRecording.pack: <= ChunkBytes, stored under
--     ValueLimitBytes / ValueMargin) into chunk writes, then queues one index write (UpdateAsync with
--     LiveRecording.indexUpdate). A queued index write for the same match is replaced by the newer one (the merge
--     keeps maxima, so the newest entry says everything the older one did).
--   * `pump` does at most one DataStore request: the next write the queue allows (budget, backoff), else one step of
--     the retention sweep (only while nothing waits to be written; a removal leaves one remove request of budget for
--     the game). Failures back off; a write dropped after MaxWriteAttempts or by the MaxPendingChunks cap is logged
--     `[NET] recording dropped ...`.
--   * The retention sweep (one per server start): for each day LiveRecording.sweepDays names, list the keys with that
--     day's prefix page by page and remove every key LiveRecording.isExpired picks (only those).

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

type Match = {
	n: number,
	day: string,
	start: number,
	chunks: number,
	players: number,
	marks: number,
	lines: { string },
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
	stats: { chunks: number, indexes: number, dropped: number, removed: number, failures: number },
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
		stats = { chunks = 0, indexes = 0, dropped = 0, removed = 0, failures = 0 },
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

local function queueIndex(w: Writer, m: Match, ended: boolean)
	local entry: LiveRecording.IndexEntry = {
		job = LiveRecording.jobPart(w.job),
		match = m.n,
		chunks = m.chunks,
		start = m.start,
		finish = w.deps.unix(),
		players = m.players,
		marks = m.marks,
		ended = ended,
	}
	local key = LiveRecording.indexKey(m.day)
	for _, q in w.queue.items do
		if q.kind == "index" and q.key == key and q.value.match == m.n then
			q.value = entry -- the merge keeps maxima: the newer entry covers the older one
			return
		end
	end
	LiveRecording.push(w.queue, "index", key, entry)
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
	local chunks, tooBig = LiveRecording.pack(
		lines,
		{ chunkBytes = L.ChunkBytes, valueLimitBytes = L.ValueLimitBytes, valueMargin = L.ValueMargin }
	)
	if tooBig > 0 then
		w.stats.dropped += tooBig
		w.deps.log(`[NET] recording dropped {tooBig} line(s) too big for a chunk (match {m.n})`)
	end
	for _, text in chunks do
		local key = LiveRecording.chunkKey(m.day, w.job, m.n, m.chunks + 1)
		if not key then
			w.stats.dropped += 1
			w.deps.log(`[NET] recording dropped a chunk: key too long (match {m.n}, chunk {m.chunks + 1})`)
			continue
		end
		m.chunks += 1
		local old = LiveRecording.push(w.queue, "chunk", key, text)
		if old then
			w.stats.dropped += 1
			w.deps.log(`[NET] recording dropped chunk {old.key}: more than {L.MaxPendingChunks} waiting`)
		end
	end
	if #chunks > 0 or ended then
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
		lines = { header },
	}
end

function LiveWriter.line(w: Writer, text: string)
	local m = w.match
	if m then
		table.insert(m.lines, text)
	end
end

-- Most humans seen at once (the index's `players`).
function LiveWriter.players(w: Writer, count: number)
	local m = w.match
	if m then
		m.players = math.max(m.players, count)
	end
end

-- A Bug! mark: counted in the index, and the lines so far are flushed at once (a crash after the mark keeps it).
function LiveWriter.mark(w: Writer)
	local m = w.match
	if m then
		m.marks += 1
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
	-- the first write the queue allows now (LiveRecording.nextWrite's pick), asked with its own request type's budget
	local ready: LiveRecording.Write? = nil
	for _, item in q.items do
		if closing or now >= item.retryAt then
			ready = item
			break
		end
	end
	if ready then
		local kind: RequestKind = if ready.kind == "index" then "update" else "write"
		local wr = LiveRecording.nextWrite(q, now, deps.budget(kind), closing)
		if wr then
			local ok, err
			if wr.kind == "index" then
				local entry = wr.value :: LiveRecording.IndexEntry
				local max = w.limits.IndexMaxEntries
				ok, err = deps.update(wr.key, function(old: any): any
					return LiveRecording.indexUpdate(old, entry, max)
				end)
			else
				ok, err = deps.set(wr.key, wr.value :: string)
			end
			if ok then
				LiveRecording.writeDone(q, wr)
				if wr.kind == "index" then
					w.stats.indexes += 1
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
				end
			end
			return true
		end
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
