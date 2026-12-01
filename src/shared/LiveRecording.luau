--!strict
-- T-120 part C: LiveRecording — the pure core of live match recording (no Instance / `game` access, so Lune rows
-- drive it). RecorderService's live writer and tools/live_fetch + tools/live_report share it.
--
--   * DataStore names: store `NetMatchRecordings` (v1), chunk keys `<yyyymmdd>/<job>/<matchN>/<chunk>` and one index
--     key per day `<yyyymmdd>/index` (UTC days). DataStore keys are at most 50 characters, so `<job>` is the JobId
--     without its hyphens (32 hex digits) and a key that is still too long is refused (`chunkKey` returns nil).
--   * The position track: every player + bot root (cm ints), facing (whole degrees), state and the ball, sampled at
--     Config.Recording.TrackHz, written as `track` lines in the MatchLog v1 stream. A track line holds up to
--     TrackBlockSamples samples, delta-coded against the line's own earlier samples (each line decodes alone):
--       {ev = "track", v = 1, hz, ids = {actor ids by slot}, states = {state names by index}, s = {sample rows}}
--     A sample row is a flat int array: frame, t (ms), then groups. The first row's frame / t are absolute, later
--     rows hold the difference to the row before. A group is `slot, dx, dy, dz, dyaw, state` (the change since that
--     slot's last group in this line; a slot's first group is absolute; state 0 = none) for an actor that is new or
--     changed, or `-slot` alone for an actor that left. An actor that is present and unchanged is left out (run
--     length: a standing player costs nothing).
--   * Chunks: MatchLog lines packed into texts of at most ChunkBytes whose stored (JSON string) size stays under
--     ValueLimitBytes / ValueMargin; a single line too big for a chunk is dropped and counted.
--   * The day index: one entry per (job, match), merged on every chunk write; oldest entries drop past IndexMaxEntries.
--   * Retention: which day keys are older than KeepDays (the server-start sweep deletes only those).
--   * The write queue: DataStore writes wait for budget and back off on failure, never block the game; past
--     MaxPendingChunks the oldest chunk is dropped (the writer logs `[NET] recording dropped`).

local LiveRecording = {}

LiveRecording.STORE = "NetMatchRecordings"
LiveRecording.VERSION = 1
LiveRecording.KEY_MAX = 50 -- DataStore key length limit (characters)

-- Dates (UTC, proleptic Gregorian; days since 1970-01-01) ---------------------------------------------------------

-- days since the epoch → year, month, day (H. Hinnant's civil_from_days)
local function civilFromDays(days: number): (number, number, number)
	local z = days + 719468
	local era = (if z >= 0 then z else z - 146096) // 146097
	local doe = z - era * 146097
	local yoe = (doe - doe // 1460 + doe // 36524 - doe // 146096) // 365
	local y = yoe + era * 400
	local doy = doe - (365 * yoe + yoe // 4 - yoe // 100)
	local mp = (5 * doy + 2) // 153
	local d = doy - (153 * mp + 2) // 5 + 1
	local m = if mp < 10 then mp + 3 else mp - 9
	return (if m <= 2 then y + 1 else y), m, d
end

-- year, month, day → days since the epoch (days_from_civil)
local function daysFromCivil(y: number, m: number, d: number): number
	y = if m <= 2 then y - 1 else y
	local era = (if y >= 0 then y else y - 399) // 400
	local yoe = y - era * 400
	local mp = if m > 2 then m - 3 else m + 9
	local doy = (153 * mp + 2) // 5 + d - 1
	local doe = yoe * 365 + yoe // 4 - yoe // 100 + doy
	return era * 146097 + doe - 719468
end

-- days since the epoch → "yyyymmdd"
function LiveRecording.dayFromNumber(days: number): string
	local y, m, d = civilFromDays(days)
	return string.format("%04d%02d%02d", y, m, d)
end

-- Unix time (s) → the UTC day "yyyymmdd"
function LiveRecording.dayKey(unixSeconds: number): string
	return LiveRecording.dayFromNumber(unixSeconds // 86400)
end

-- "yyyymmdd" → days since the epoch, or nil for anything that isn't a real date
function LiveRecording.dayNumber(day: string): number?
	if type(day) ~= "string" or not string.match(day, "^%d%d%d%d%d%d%d%d$") then
		return nil
	end
	local y = tonumber(string.sub(day, 1, 4)) :: number
	local m = tonumber(string.sub(day, 5, 6)) :: number
	local d = tonumber(string.sub(day, 7, 8)) :: number
	if m < 1 or m > 12 or d < 1 or d > 31 then
		return nil
	end
	local n = daysFromCivil(y, m, d)
	if LiveRecording.dayFromNumber(n) ~= day then
		return nil -- e.g. 20261131
	end
	return n
end

-- Keys --------------------------------------------------------------------------------------------------------------

-- JobId → the key's job part: hyphens out, anything outside [0-9A-Za-z] out; "" (Studio) → "studio".
function LiveRecording.jobPart(jobId: string): string
	local s = string.gsub(jobId, "[^%w]", "")
	return if s == "" then "studio" else s
end

-- The chunk key, or nil when it would be longer than KEY_MAX (or a number isn't a positive int).
function LiveRecording.chunkKey(day: string, jobId: string, match: number, chunk: number): string?
	if match < 1 or match ~= math.floor(match) or chunk < 1 or chunk ~= math.floor(chunk) then
		return nil
	end
	local key = string.format("%s/%s/%d/%d", day, LiveRecording.jobPart(jobId), match, chunk)
	return if #key <= LiveRecording.KEY_MAX then key else nil
end

function LiveRecording.indexKey(day: string): string
	return day .. "/index"
end

export type KeyInfo = { day: string, index: boolean, job: string?, match: number?, chunk: number? }

-- A key → its parts, or nil for a key this module didn't write.
function LiveRecording.parseKey(key: string): KeyInfo?
	local day = string.match(key, "^(%d%d%d%d%d%d%d%d)/index$")
	if day and LiveRecording.dayNumber(day) then
		return { day = day, index = true }
	end
	local d, job, match, chunk = string.match(key, "^(%d%d%d%d%d%d%d%d)/(%w+)/(%d+)/(%d+)$")
	if d and LiveRecording.dayNumber(d) then
		return {
			day = d,
			index = false,
			job = job,
			match = tonumber(match),
			chunk = tonumber(chunk),
		}
	end
	return nil
end

-- Retention ---------------------------------------------------------------------------------------------------------

-- Is this key from a day older than the kept window (today and the keepDays - 1 days before it)? Keys this module
-- can't read, and future days, are never expired.
function LiveRecording.isExpired(key: string, today: string, keepDays: number): boolean
	local info = LiveRecording.parseKey(key)
	local t = LiveRecording.dayNumber(today)
	if info == nil or t == nil then
		return false
	end
	local n = LiveRecording.dayNumber(info.day) :: number
	return n <= t - keepDays
end

-- The day prefixes the server-start sweep lists and deletes: the `lookback` days just before the kept window, oldest
-- first.
function LiveRecording.sweepDays(today: string, keepDays: number, lookback: number): { string }
	local t = LiveRecording.dayNumber(today)
	local out = {}
	if t == nil then
		return out
	end
	for n = t - keepDays - lookback + 1, t - keepDays do
		table.insert(out, LiveRecording.dayFromNumber(n))
	end
	return out
end

-- The position track ------------------------------------------------------------------------------------------------

export type ActorSample = { x: number, y: number, z: number, yaw: number, state: string? }
export type Sample = { frame: number, t: number, actors: { [string]: ActorSample } }

type Q = { x: number, y: number, z: number, yaw: number, st: number }

export type Track = {
	hz: number,
	ids: { string },
	slotOf: { [string]: number },
	states: { string },
	stateOf: { [string]: number },
	last: { [number]: Q }, -- the slot's last written values in this line
	present: { [number]: boolean },
	rows: { { number } },
	frame: number,
	ms: number,
}

local function cm(v: number): number
	return math.round(v * 100)
end

local function deg(v: number): number
	return math.round(v) % 360
end

function LiveRecording.newTrack(hz: number): Track
	return {
		hz = hz,
		ids = {},
		slotOf = {},
		states = {},
		stateOf = {},
		last = {},
		present = {},
		rows = {},
		frame = 0,
		ms = 0,
	}
end

function LiveRecording.trackSamples(track: Track): number
	return #track.rows
end

-- One sample: `actors` maps an actor id (UserId as text, bot name, "ball") to its root position (studs), facing
-- (degrees) and state name.
function LiveRecording.addSample(track: Track, frame: number, t: number, actors: { [string]: ActorSample })
	local ms = math.round(t * 1000)
	local first = #track.rows == 0
	local row: { number } = {
		if first then frame else frame - track.frame,
		if first then ms else ms - track.ms,
	}
	track.frame, track.ms = frame, ms
	-- new actors get slots in id order (deterministic lines)
	local newIds = {}
	for id in actors do
		if track.slotOf[id] == nil then
			table.insert(newIds, id)
		end
	end
	table.sort(newIds)
	for _, id in newIds do
		table.insert(track.ids, id)
		track.slotOf[id] = #track.ids
	end
	for slot, id in track.ids do
		local a = actors[id]
		if a == nil then
			if track.present[slot] then
				track.present[slot] = nil
				table.insert(row, -slot)
			end
			continue
		end
		local st = 0
		if a.state ~= nil then
			st = track.stateOf[a.state] or 0
			if st == 0 then
				table.insert(track.states, a.state)
				st = #track.states
				track.stateOf[a.state] = st
			end
		end
		local q: Q = { x = cm(a.x), y = cm(a.y), z = cm(a.z), yaw = deg(a.yaw), st = st }
		local prev = track.last[slot] or { x = 0, y = 0, z = 0, yaw = 0, st = 0 }
		local changed = prev.x ~= q.x
			or prev.y ~= q.y
			or prev.z ~= q.z
			or prev.yaw ~= q.yaw
			or prev.st ~= q.st
		if changed or not track.present[slot] then
			-- the state is written as itself (an index), the rest as a change
			table.insert(row, slot)
			table.insert(row, q.x - prev.x)
			table.insert(row, q.y - prev.y)
			table.insert(row, q.z - prev.z)
			table.insert(row, q.yaw - prev.yaw)
			table.insert(row, q.st)
			track.last[slot] = q
			track.present[slot] = true
		end
	end
	table.insert(track.rows, row)
end

-- R-123: the game time (s) of the track's first and last sample (0, 0 when empty).
function LiveRecording.trackSpan(track: Track): (number, number)
	local first = track.rows[1]
	if first == nil then
		return 0, 0
	end
	return first[2] / 1000, track.ms / 1000
end

-- The `track` event for the samples so far (nil when there are none); the caller emits it and starts a new track.
function LiveRecording.trackEvent(track: Track): { [string]: any }?
	if #track.rows == 0 then
		return nil
	end
	return {
		ev = "track",
		v = LiveRecording.VERSION,
		hz = track.hz,
		ids = table.clone(track.ids),
		states = table.clone(track.states),
		s = table.clone(track.rows),
	}
end

-- A `track` event (decoded from its line) → its samples: positions in studs at cm resolution, facing in whole degrees.
-- Errors on a malformed line.
function LiveRecording.decodeTrack(ev: { [string]: any }): { Sample }
	assert(
		ev.ev == "track" and ev.v == LiveRecording.VERSION,
		"LiveRecording.decodeTrack: not a v1 track line"
	)
	local ids: { string } = ev.ids or {}
	local states: { string } = ev.states or {}
	local last: { [number]: Q } = {}
	local present: { [number]: boolean } = {}
	local out: { Sample } = {}
	local frame, ms = 0, 0
	for i, row in ev.s :: { { number } } do
		assert(#row >= 2, "LiveRecording.decodeTrack: short row")
		if i == 1 then
			frame, ms = row[1], row[2]
		else
			frame, ms = frame + row[1], ms + row[2]
		end
		local j = 3
		while j <= #row do
			local slot = row[j]
			if slot < 0 then
				present[-slot] = nil
				j += 1
			else
				assert(ids[slot] ~= nil and j + 5 <= #row, "LiveRecording.decodeTrack: bad group")
				local prev = last[slot] or { x = 0, y = 0, z = 0, yaw = 0, st = 0 }
				last[slot] = {
					x = prev.x + row[j + 1],
					y = prev.y + row[j + 2],
					z = prev.z + row[j + 3],
					yaw = prev.yaw + row[j + 4],
					st = row[j + 5],
				}
				present[slot] = true
				j += 6
			end
		end
		local actors: { [string]: ActorSample } = {}
		for slot in present do
			local q = last[slot]
			actors[ids[slot]] = {
				x = q.x / 100,
				y = q.y / 100,
				z = q.z / 100,
				yaw = q.yaw,
				state = if q.st > 0 then states[q.st] else nil,
			}
		end
		table.insert(out, { frame = frame, t = ms / 1000, actors = actors })
	end
	return out
end

-- Chunks ------------------------------------------------------------------------------------------------------------

-- Bytes the text takes once stored as a JSON string (DataStore counts the encoded value): the quotes, two bytes for
-- each of " \ / \n \r \t, six (\uXXXX, the worst case) for every other control byte (\b and \f included), DEL and
-- every non-ASCII byte.
function LiveRecording.storedBytes(text: string): number
	local n = #text + 2
	local _, two = string.gsub(text, '["\\/\n\r\t]', "")
	local _, six = string.gsub(text, "[\0-\8\11\12\14-\31\127-\255]", "")
	return n + two + six * 5
end

export type PackLimits = { chunkBytes: number, valueLimitBytes: number, valueMargin: number }

-- MatchLog lines → chunk texts (MatchLog.join form: each line + "\n", in order), each at most chunkBytes and stored
-- under valueLimitBytes / valueMargin. Returns the chunks, how many lines were dropped (a line alone too big), and each
-- chunk's storedBytes. T-139 suspect 8: `stored[i]` = storedBytes(lines[i]) when the caller already has it (LiveWriter
-- counts each line once when it is added); storedBytes is additive over concatenation, so a line + "\n" stores
-- storedBytes(line) + 2 and a chunk stores 2 + the sum of its pieces' (storedBytes(piece) - 2) - no scan of the chunk.
function LiveRecording.pack(
	lines: { string },
	limits: PackLimits,
	stored: { number }?
): ({ string }, number, { number })
	local maxStored = limits.valueLimitBytes / limits.valueMargin
	local chunks: { string } = {}
	local sizes: { number } = {}
	local parts: { string } = {}
	local bytes, total = 0, 2
	local dropped = 0
	local function close()
		if #parts > 0 then
			table.insert(chunks, table.concat(parts))
			table.insert(sizes, total)
			parts, bytes, total = {}, 0, 2
		end
	end
	for i, line in lines do
		local piece = line .. "\n"
		local b = #piece
		-- the piece's stored bytes without the quotes: storedBytes(line .. "\n") - 2 = storedBytes(line)
		local s = if stored then stored[i] else LiveRecording.storedBytes(line)
		if b > limits.chunkBytes or s + 2 > maxStored then
			dropped += 1
			continue
		end
		if bytes + b > limits.chunkBytes or total + s > maxStored then
			close()
		end
		table.insert(parts, piece)
		bytes += b
		total += s
	end
	close()
	return chunks, dropped, sizes
end

-- The day index -----------------------------------------------------------------------------------------------------

export type IndexEntry = {
	job: string,
	match: number,
	chunks: number,
	start: number, -- unix s
	finish: number, -- unix s of the last write
	players: number, -- most humans seen at once
	marks: number, -- Bug! marks so far
	ended: boolean,
	bytes: number?, -- R-123, stored (JSON-string) bytes of the chunks this match wrote
	dropped: number?, -- R-124, chunks + lines lost (write give-ups, the pending cap, too-big lines); never cap skips
	capped: boolean?, -- R-123, the day cap turned this match's track off
	stopped: boolean?, -- R-123, EventsStopFactor x the cap: this match stopped writing chunks
}

export type Index = { v: number, entries: { IndexEntry } }

local function validEntry(e: any): boolean
	return type(e) == "table"
		and type(e.job) == "string"
		and type(e.match) == "number"
		and type(e.chunks) == "number"
		and type(e.start) == "number"
		and type(e.finish) == "number"
end

-- The day index after one write (UpdateAsync's transform: `old` is whatever the key held, maybe nil or garbage).
-- The (job, match) entry is merged (counts only grow, start only moves earlier); the oldest entries by start drop
-- past maxEntries.
function LiveRecording.indexUpdate(old: any, entry: IndexEntry, maxEntries: number): Index
	local entries: { IndexEntry } = {}
	if type(old) == "table" and type(old.entries) == "table" then
		for _, e in old.entries do
			if validEntry(e) then
				table.insert(entries, table.clone(e))
			end
		end
	end
	local found = false
	for _, e in entries do
		if e.job == entry.job and e.match == entry.match then
			e.chunks = math.max(e.chunks, entry.chunks)
			e.start = math.min(e.start, entry.start)
			e.finish = math.max(e.finish, entry.finish)
			e.players = math.max(e.players or 0, entry.players)
			e.marks = math.max(e.marks or 0, entry.marks)
			e.ended = e.ended == true or entry.ended
			e.bytes = math.max(tonumber(e.bytes) or 0, entry.bytes or 0)
			e.dropped = math.max(tonumber(e.dropped) or 0, entry.dropped or 0)
			e.capped = e.capped == true or entry.capped == true
			e.stopped = e.stopped == true or entry.stopped == true
			found = true
			break
		end
	end
	if not found then
		table.insert(entries, table.clone(entry))
	end
	table.sort(entries, function(a, b)
		if a.start ~= b.start then
			return a.start < b.start
		elseif a.job ~= b.job then
			return a.job < b.job
		end
		return a.match < b.match
	end)
	while #entries > maxEntries do
		table.remove(entries, 1)
	end
	return { v = LiveRecording.VERSION, entries = entries }
end

-- R-123: the day total, the sum of `bytes` over an index's entries (entries without it count 0).
function LiveRecording.dayBytes(index: Index): number
	local n = 0
	for _, e in index.entries do
		n += tonumber(e.bytes) or 0
	end
	return n
end

-- The write queue ---------------------------------------------------------------------------------------------------

export type QueueLimits = {
	maxPendingChunks: number,
	retryMinSeconds: number,
	retryMaxSeconds: number,
	maxWriteAttempts: number,
}

export type Write = {
	kind: "chunk" | "index",
	key: string,
	value: any,
	attempts: number,
	retryAt: number,
}

export type Queue = { limits: QueueLimits, items: { Write } }

function LiveRecording.newQueue(limits: QueueLimits): Queue
	return { limits = limits, items = {} }
end

-- Queue a write. Past maxPendingChunks queued chunks the oldest chunk is dropped and returned (the caller logs it);
-- index writes are never dropped here.
function LiveRecording.push(q: Queue, kind: "chunk" | "index", key: string, value: any): Write?
	table.insert(q.items, { kind = kind, key = key, value = value, attempts = 0, retryAt = -math.huge })
	if kind ~= "chunk" then
		return nil
	end
	local count, oldest = 0, nil
	for i, w in q.items do
		if w.kind == "chunk" then
			count += 1
			oldest = oldest or i
		end
	end
	if count > q.limits.maxPendingChunks then
		return table.remove(q.items, oldest :: number)
	end
	return nil
end

-- The write to try now, or nil: the first queued write whose backoff is over (`closing` ignores the backoff), and
-- only with `budget` >= 1 (DataStoreService:GetRequestBudgetForRequestType). Writes keep their order; one waiting
-- on its backoff doesn't hold back the others.
function LiveRecording.nextWrite(q: Queue, now: number, budget: number, closing: boolean?): Write?
	if budget < 1 then
		return nil
	end
	for _, w in q.items do
		if closing or now >= w.retryAt then
			return w
		end
	end
	return nil
end

local function remove(q: Queue, w: Write)
	local i = table.find(q.items, w)
	if i then
		table.remove(q.items, i)
	end
end

function LiveRecording.writeDone(q: Queue, w: Write)
	remove(q, w)
end

-- A failed write: back off retryMin * 2^(attempts - 1) s, capped at retryMax; after maxWriteAttempts tries it is
-- dropped (returns true; the caller logs it).
function LiveRecording.writeFailed(q: Queue, w: Write, now: number): boolean
	w.attempts += 1
	if w.attempts >= q.limits.maxWriteAttempts then
		remove(q, w)
		return true
	end
	local wait = math.min(q.limits.retryMaxSeconds, q.limits.retryMinSeconds * 2 ^ (w.attempts - 1))
	w.retryAt = now + wait
	return false
end

function LiveRecording.pending(q: Queue): number
	return #q.items
end

return LiveRecording
