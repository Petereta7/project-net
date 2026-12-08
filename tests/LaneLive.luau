--!strict
-- T-240 part 2: the live lane file (`.cache/lane-<lane>.json`), pure half. tools/coder-loop.ps1 / .sh tee claude's
-- stream-json to logs/stream-<lane>-<iteration>.jsonl, and the fast hook appends one line per tool / notification /
-- compaction / stop event to .cache/lane-events-<lane>.jsonl. Every ~15 s the loop runs tools/lane_live, which reads
-- the bytes added to both files since the last fold and folds them here (LaneState.applyStream / applyHook) into the
-- state it keeps in the live file. Part 3's watchdog reads that file; it never acts on it (A-236: observe only).
--
-- Byte offsets only advance past the last complete line, so a half-written line is read again on the next fold (no
-- carry kept). A final fold (the call ended) takes the unterminated tail too. Stream lines carry no timestamp: they get
-- the fold's `now` (≤ 15 s late); hook lines carry their own `ts`. Lines that aren't JSON (claude's stderr is merged
-- into the stream file) are kept, the last StderrKeep of them, for the crash report.
local serde = require("@lune/serde")

local LaneState = require("./LaneState")

local LaneLive = {}

LaneLive.Schema = 1
LaneLive.StderrKeep = 20
LaneLive.StderrMax = 300 -- characters kept per stderr line

export type State = {
	schema: number,
	lane: string,
	iteration: string, -- the loop's iteration id (yyyyMMdd-HHmmss): names the stream file
	stream: string, -- the stream file's path
	events: string, -- the hook events file's path
	sessionId: string?, -- the --session-id the loop passed; hook lines of other sessions are skipped
	startedAt: number,
	updatedAt: number,
	streamOffset: number, -- bytes of the stream file already folded
	eventsOffset: number, -- bytes of the events file already folded (its size when the iteration started)
	lines: number, -- stream lines folded
	jsonLines: number, -- of which JSON
	hookLines: number, -- hook lines folded for this session
	stderr: { string }, -- the last non-JSON stream lines
	final: boolean, -- the claude call has ended (the loop's last fold)
	live: LaneState.Live,
}

function LaneLive.new(
	lane: string,
	iteration: string,
	stream: string,
	events: string,
	sessionId: string?,
	now: number,
	eventsOffset: number?
): State
	local live = LaneState.newLive()
	live.sessionId = sessionId
	return {
		schema = LaneLive.Schema,
		lane = lane,
		iteration = iteration,
		stream = stream,
		events = events,
		sessionId = sessionId,
		startedAt = now,
		updatedAt = now,
		streamOffset = 0,
		eventsOffset = eventsOffset or 0,
		lines = 0,
		jsonLines = 0,
		hookLines = 0,
		stderr = {},
		final = false,
		live = live,
	}
end

local function decode(line: string): any
	local first = string.sub(line, 1, 1)
	if first ~= "{" and first ~= "[" then
		return nil
	end
	local ok, v = pcall(serde.decode, "json" :: any, line)
	if ok and type(v) == "table" then
		return v
	end
	return nil
end

-- The complete lines of `text` from byte `offset` + 1 on (all of the rest when `final`), and the new offset.
function LaneLive.take(text: string, offset: number, final: boolean): ({ string }, number)
	local out = {}
	local pos = offset + 1
	local n = #text
	while pos <= n do
		local nl = string.find(text, "\n", pos, true)
		if not nl then
			if final then
				table.insert(out, string.sub(text, pos))
				pos = n + 1
			end
			break
		end
		table.insert(out, string.sub(text, pos, nl - 1))
		pos = nl + 1
	end
	return out, pos - 1
end

local function clean(line: string): string
	line = string.gsub(line, "\r$", "")
	if string.sub(line, 1, 3) == "\u{FEFF}" then
		line = string.sub(line, 4)
	end
	return line
end

-- Folds the stream file's text (the whole file as read now; only bytes past streamOffset are new).
function LaneLive.feedStream(s: State, text: string, now: number, final: boolean?)
	if #text < s.streamOffset then
		s.streamOffset = 0 -- the file was replaced: start over
	end
	local lines, offset = LaneLive.take(text, s.streamOffset, final == true)
	s.streamOffset = offset
	for _, raw in lines do
		local line = clean(raw)
		if string.match(line, "^%s*$") == nil then
			s.lines += 1
			local msg = decode(line)
			if msg then
				s.jsonLines += 1
				LaneState.applyStream(s.live, msg, now)
			else
				table.insert(s.stderr, string.sub(line, 1, LaneLive.StderrMax))
				if #s.stderr > LaneLive.StderrKeep then
					table.remove(s.stderr, 1)
				end
				s.live.lastEventAt = now
			end
		end
	end
	s.updatedAt = math.max(s.updatedAt, now)
end

-- Folds the hook events file's text. A line of another session (another claude in the same clone) is skipped.
function LaneLive.feedEvents(s: State, text: string, now: number, final: boolean?)
	if #text < s.eventsOffset then
		s.eventsOffset = 0
	end
	local lines, offset = LaneLive.take(text, s.eventsOffset, final == true)
	s.eventsOffset = offset
	for _, raw in lines do
		local ev = decode(clean(raw))
		if ev and type(ev.event) == "string" then
			local sid = ev.session_id
			if s.sessionId == nil or sid == nil or sid == s.sessionId then
				s.hookLines += 1
				local ts = tonumber(ev.ts)
				LaneState.applyHook(s.live, ev, if ts then math.min(ts, now) else now)
			end
		end
	end
	s.updatedAt = math.max(s.updatedAt, now)
end

function LaneLive.encode(s: State): string
	return serde.encode("json" :: any, s, false)
end

-- The state from the live file's text, or nil when it is missing / broken / another schema. JSON drops empty
-- tables, so the record's tables are put back.
function LaneLive.decode(text: string?): State?
	if type(text) ~= "string" then
		return nil
	end
	local v = decode(text)
	if type(v) ~= "table" or v.schema ~= LaneLive.Schema or type(v.lane) ~= "string" then
		return nil
	end
	if type(v.live) ~= "table" then
		v.live = LaneState.newLive()
	end
	local base = LaneState.newLive()
	for k, d in base :: any do
		if v.live[k] == nil then
			v.live[k] = d
		end
	end
	if type(v.live.failures) ~= "table" then
		v.live.failures = {}
	end
	if type(v.stderr) ~= "table" then
		v.stderr = {}
	end
	return v :: State
end

return LaneLive
