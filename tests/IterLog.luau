--!strict
-- T-125: per-iteration metrics for the coder loops. tools/coder-loop.ps1 / .sh run claude with
-- `--output-format json`; tools/iter_log turns that output into (1) the text the loop scans for LOOP_RESULT (the
-- `.result` field, or the raw output when it isn't JSON) and (2) one line of logs/iterations-<lane>.jsonl.
-- tools/iter_report prints per lane per day: iterations, median duration, turns, WORKED / IDLE counts.
-- Every field is optional: a missing or renamed field leaves that key out, never breaks the loop.
-- T-240 part 2: the loops now run `--output-format stream-json --verbose` and tee it to logs/stream-<lane>-<iter>.jsonl;
-- iter_log reads that file. A `-p` call prints one `result` line per turn (a background task's notification starts a
-- new turn, T-240 part 0), so the record sums duration / turns / tokens over every result (the old JSON output held
-- only the last turn's; cost and API time are running totals, so the last result's), and the text scanned for
-- LOOP_RESULT is every result's text in order, so the last marker wins. With one result (almost every iteration)
-- the text is exactly the old `.result`, so routing is unchanged.
local serde = require("@lune/serde")

local Watchdog = require("./Watchdog")

local IterLog = {}

export type Record = { [string]: any }

local function tryJson(text: string): any
	local ok, v = pcall(serde.decode, "json" :: any, text)
	if ok and type(v) == "table" then
		return v
	end
	return nil
end

-- The claude result object: a table with type == "result" (or a `result` / `num_turns` field). A `--verbose` run
-- prints an array of messages; take its last result element.
local function pickResult(v: any): { [string]: any }?
	if type(v) ~= "table" then
		return nil
	end
	if v.type == "result" or v.num_turns ~= nil or type(v.result) == "string" then
		return v
	end
	if #v > 0 then
		for i = #v, 1, -1 do
			local e = v[i]
			if type(e) == "table" and e.type == "result" then
				return e
			end
		end
	end
	return nil
end

-- The JSON result object inside claude's output, or nil. stderr is merged into the output (`2>&1`), so try the
-- whole text, then each line from the last, then the span from the first '{' / '[' to the last '}' / ']'.
function IterLog.parseOutput(text: string?): { [string]: any }?
	if type(text) ~= "string" or text == "" then
		return nil
	end
	-- Windows PowerShell 5's `Set-Content -Encoding UTF8` writes a byte-order mark
	if string.sub(text, 1, 3) == "\u{FEFF}" then
		text = string.sub(text, 4)
	end
	local whole = string.match(text, "^%s*(.-)%s*$") :: string
	local r = pickResult(tryJson(whole))
	if r then
		return r
	end
	local lines = string.split(text, "\n")
	for i = #lines, 1, -1 do
		local line = string.match(lines[i], "^%s*(.-)%s*$") :: string
		local first = string.sub(line, 1, 1)
		if first == "{" or first == "[" then
			r = pickResult(tryJson(line))
			if r then
				return r
			end
		end
	end
	local a = string.find(text, "[%{%[]")
	local b: number? = nil
	for i = #text, 1, -1 do
		local c = string.sub(text, i, i)
		if c == "}" or c == "]" then
			b = i
			break
		end
	end
	if a and b and b > a then
		return pickResult(tryJson(string.sub(text, a, b)))
	end
	return nil
end

-- The text the loop logs and scans: `.result` (plus a `(claude: <subtype>)` line for an error subtype such as
-- error_max_turns, so the loop's "max turns" check still fires), or the raw output when it isn't claude JSON.
function IterLog.resultText(text: string?, parsed: { [string]: any }?): string
	local raw = if type(text) == "string" then text else ""
	local r = parsed
	if r == nil then
		return raw
	end
	local out = if type(r.result) == "string" then r.result else ""
	if type(r.subtype) == "string" and string.sub(r.subtype, 1, 5) == "error" then
		out ..= (if out == "" then "" else "\n") .. `(claude: {r.subtype})`
	end
	if out == "" then
		return raw
	end
	return out
end

export type Stream = {
	results: { { [string]: any } }, -- every `type: result` line, in order
	sessionId: string?,
	stderr: { string }, -- the non-JSON lines (claude's stderr is merged into the stream file)
	lines: number,
	lastType: string?, -- the last JSON line's type (/ subtype)
}

local STREAM_TYPES = {
	system = true,
	assistant = true,
	user = true,
	result = true,
	rate_limit_event = true,
	tool_progress = true,
	stream_event = true,
}

-- T-240 part 2: claude's stream-json output, or nil when no line of the text is a stream message (old JSON output
-- with one result line also parses: it is a one-line stream).
function IterLog.parseStream(text: string?): Stream?
	if type(text) ~= "string" or text == "" then
		return nil
	end
	if string.sub(text, 1, 3) == "\u{FEFF}" then
		text = string.sub(text, 4)
	end
	local st: Stream = { results = {}, stderr = {}, lines = 0 }
	local any = false
	for _, raw in string.split(text :: string, "\n") do
		local line = string.match(raw, "^%s*(.-)%s*$") :: string
		if line ~= "" then
			st.lines += 1
			local v = if string.sub(line, 1, 1) == "{" then tryJson(line) else nil
			if v and type(v.type) == "string" and STREAM_TYPES[v.type] then
				any = true
				st.lastType = if type(v.subtype) == "string" then `{v.type}/{v.subtype}` else v.type
				if type(v.session_id) == "string" then
					st.sessionId = v.session_id
				end
				if v.type == "result" then
					table.insert(st.results, v)
				end
			elseif v == nil then
				table.insert(st.stderr, line)
			end
		end
	end
	return if any then st else nil
end

-- The text the loop logs and scans for a stream: every result's text in order (see resultText), or, when the call
-- ended without a result (a crash, a kill), its stderr lines, else one line naming how far the stream got.
function IterLog.streamText(st: Stream): string
	if #st.results == 0 then
		if #st.stderr > 0 then
			return table.concat(st.stderr, "\n")
		end
		return `(claude stream ended without a result: {st.lines} lines, last {st.lastType or "none"})`
	end
	local parts = {}
	for _, r in st.results do
		local t = IterLog.resultText("", r)
		if t == "" then
			t = `(claude: {if type(r.subtype) == "string" then r.subtype else "result"}, empty result)`
		end
		table.insert(parts, t)
	end
	return table.concat(parts, "\n")
end

-- What the loop logs and scans: the stream's text when the output is a stream with a result or with nothing JSON but
-- stream lines, else the old rule (resultText of the parsed JSON, or the raw output).
function IterLog.text(output: string?): string
	local st = IterLog.parseStream(output)
	if st then
		return IterLog.streamText(st)
	end
	return IterLog.resultText(output, IterLog.parseOutput(output))
end

-- The claim an iteration made: from `git diff <before> <after> -- coord/coder/CLAIMS-<lane>.md`, the last added line
-- with "claimed by", cut to its id (the text before " (" or " claimed by"), or nil.
function IterLog.claimOf(diff: string?): string?
	if type(diff) ~= "string" then
		return nil
	end
	local last: string? = nil
	for _, line in string.split(diff, "\n") do
		if
			string.sub(line, 1, 1) == "+"
			and string.sub(line, 1, 3) ~= "+++"
			and string.find(line, "claimed by", 1, true)
		then
			local body = string.sub(line, 2)
			local cut = string.find(body, " (", 1, true) or string.find(body, " claimed by", 1, true)
			if cut then
				body = string.sub(body, 1, cut - 1)
			end
			body = string.match(body, "^%s*(.-)%s*$") :: string
			if #body > 60 then
				body = string.sub(body, 1, 60)
			end
			if body ~= "" then
				last = body
			end
		end
	end
	return last
end

-- The last `LOOP_RESULT: X` in the text ("" when none): the same rule the loops used before T-125.
function IterLog.loopResult(text: string?): string
	if type(text) ~= "string" then
		return ""
	end
	local last = ""
	for word in string.gmatch(text, "LOOP_RESULT: (%u+)") do
		last = word
	end
	return last
end

local function num(v: any): number?
	if type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge then
		return v
	end
	return nil
end

local function str(v: any): string?
	if type(v) == "string" and v ~= "" then
		return v
	end
	return nil
end

export type RecordArgs = {
	lane: string,
	start: number?, -- unix seconds
	finish: number?, -- unix seconds
	headBefore: string?,
	headAfter: string?,
	output: string?, -- claude's raw output (T-240: the stream file)
	claim: string?, -- IterLog.claimOf over the iteration's CLAIMS diff
	stream: string?, -- the stream file's path
}

local function sumOf(results: { { [string]: any } }, get: (r: { [string]: any }) -> any): number?
	local total, any = 0, false
	for _, r in results do
		local v = num(get(r))
		if v then
			total += v
			any = true
		end
	end
	return if any then total else nil
end

local function usageOf(r: { [string]: any }): { [string]: any }
	return if type(r.usage) == "table" then r.usage else {}
end

-- One jsonl record. duration_ms is claude's when it reports one, else (end - start) * 1000.
function IterLog.record(a: RecordArgs): Record
	local st = IterLog.parseStream(a.output)
	local results: { { [string]: any } } = if st then st.results else {}
	local parsed = if st then results[#results] else IterLog.parseOutput(a.output)
	if parsed then
		results = if st then results else { parsed }
	end
	local p: { [string]: any } = parsed or {}
	local start, finish = num(a.start), num(a.finish)
	local wall = if start and finish then (finish - start) * 1000 else nil
	local text = IterLog.text(a.output)
	local rec: Record = {
		lane = a.lane,
		start = start,
		["end"] = finish,
		duration_ms = sumOf(results, function(r)
			return r.duration_ms
		end) or wall,
		wall_ms = wall,
		-- duration_api_ms and total_cost_usd are running totals in a stream (the 2-result recording: cost 0.0078 then
		-- 0.0082, api 3253 then 4502 ms); duration_ms / num_turns / usage are per result
		duration_api_ms = num(p.duration_api_ms),
		num_turns = sumOf(results, function(r)
			return r.num_turns
		end),
		input_tokens = sumOf(results, function(r)
			return usageOf(r).input_tokens
		end),
		output_tokens = sumOf(results, function(r)
			return usageOf(r).output_tokens
		end),
		cache_read_tokens = sumOf(results, function(r)
			return usageOf(r).cache_read_input_tokens
		end),
		cache_creation_tokens = sumOf(results, function(r)
			return usageOf(r).cache_creation_input_tokens
		end),
		cost_usd = num(p.total_cost_usd) or num(p.cost_usd),
		subtype = str(p.subtype),
		is_error = if type(p.is_error) == "boolean" then p.is_error else nil,
		json = parsed ~= nil,
		loop_result = IterLog.loopResult(text),
		head_before = str(a.headBefore),
		head_after = str(a.headAfter),
		-- T-240 part 2
		results = if st then #st.results else nil,
		session_id = if st then st.sessionId else str(p.session_id),
		terminal_reason = str(p.terminal_reason),
		stop_reason = str(p.stop_reason),
		permission_denials = if type(p.permission_denials) == "table" then #p.permission_denials else nil,
		claim = str(a.claim),
		stream = str(a.stream),
	}
	if rec.loop_result == "" then
		rec.loop_result = "NONE"
		rec.fail_sig = Watchdog.failureSig(text)
	end
	return rec
end

function IterLog.encode(rec: Record): string
	return serde.encode("json" :: any, rec, false)
end

-- Records from a jsonl text; blank or broken lines are skipped (a half-written last line never breaks the report).
function IterLog.parseLines(text: string?): { Record }
	local out = {}
	if type(text) ~= "string" then
		return out
	end
	for _, line in string.split(text, "\n") do
		local v = tryJson(line)
		if v and type(v.lane) == "string" then
			table.insert(out, v)
		end
	end
	return out
end

local function median(xs: { number }): number?
	if #xs == 0 then
		return nil
	end
	table.sort(xs)
	local n = #xs
	if n % 2 == 1 then
		return xs[(n + 1) // 2]
	end
	return (xs[n // 2] + xs[n // 2 + 1]) / 2
end

export type Row = {
	lane: string,
	day: string,
	iterations: number,
	medianMin: number?,
	medianTurns: number?,
	worked: number,
	idle: number,
	other: number,
	costUsd: number?,
}

-- Per lane per day (the day of `start`, shifted by utcOffsetHours; default -8 = PST), sorted by day then lane.
function IterLog.summarize(records: { Record }, utcOffsetHours: number?): { Row }
	local off = (utcOffsetHours or -8) * 3600
	local groups: { [string]: { Record } } = {}
	local keys = {}
	for _, r in records do
		local t = num(r.start) or num(r["end"])
		local day = if t then os.date("!%Y-%m-%d", math.floor(t + off)) :: string else "unknown"
		local key = `{day}\t{r.lane}`
		if not groups[key] then
			groups[key] = {}
			table.insert(keys, key)
		end
		table.insert(groups[key], r)
	end
	table.sort(keys)
	local rows = {}
	for _, key in keys do
		local day, lane = string.match(key, "^(.-)\t(.*)$")
		local durs, turns = {}, {}
		local worked, idle, other, cost, anyCost = 0, 0, 0, 0, false
		for _, r in groups[key] do
			local d = num(r.wall_ms) or num(r.duration_ms) -- T-240: wall time (duration_ms was the last turn's only)
			if d then
				table.insert(durs, d / 60000)
			end
			local t = num(r.num_turns)
			if t then
				table.insert(turns, t)
			end
			if r.loop_result == "WORKED" then
				worked += 1
			elseif r.loop_result == "IDLE" then
				idle += 1
			else
				other += 1
			end
			local c = num(r.cost_usd)
			if c then
				cost += c
				anyCost = true
			end
		end
		table.insert(rows, {
			lane = lane :: string,
			day = day :: string,
			iterations = #groups[key],
			medianMin = median(durs),
			medianTurns = median(turns),
			worked = worked,
			idle = idle,
			other = other,
			costUsd = if anyCost then cost else nil,
		})
	end
	return rows
end

local function cell(v: number?, fmt: string): string
	return if v then string.format(fmt, v) else "-"
end

function IterLog.formatReport(rows: { Row }): string
	local lines = {
		"| day | lane | iterations | median min | median turns | WORKED | IDLE | other | cost $ |",
		"|---|---|---|---|---|---|---|---|---|",
	}
	for _, r in rows do
		table.insert(
			lines,
			`| {r.day} | {r.lane} | {r.iterations} | {cell(r.medianMin, "%.1f")} | {cell(r.medianTurns, "%g")} | {r.worked} | {r.idle} | {r.other} | {cell(
				r.costUsd,
				"%.2f"
			)} |`
		)
	end
	if #rows == 0 then
		table.insert(lines, "(no iterations logged)")
	end
	return table.concat(lines, "\n")
end

-- T-174 part 1 (plan U0): the usage baseline. Records whose start (or end) falls in [since, until) (either bound
-- may be nil = open), with the same iteration logged twice (an old and a new logs/ folder both read) kept once,
-- keyed by lane + start + head_before.
function IterLog.window(records: { Record }, since: number?, untilT: number?): { Record }
	local out = {}
	local seen: { [string]: boolean } = {}
	for _, r in records do
		local t = num(r.start) or num(r["end"])
		if t and (since == nil or t >= since) and (untilT == nil or t < untilT) then
			local key = `{r.lane}|{t}|{str(r.head_before) or ""}`
			if not seen[key] then
				seen[key] = true
				table.insert(out, r)
			end
		end
	end
	return out
end

export type LaneTotals = {
	lane: string,
	iterations: number,
	worked: number,
	idle: number,
	other: number,
	errors: number, -- claude reported is_error (usage limit, API error): no LOOP_RESULT, counted in `other` too
	withUsage: number, -- iterations whose record carries claude's usage (JSON output)
	input: number,
	output: number,
	cacheRead: number,
	cacheWrite: number,
	total: number, -- input + output + cache read + cache write
	cacheReadShare: number?, -- cacheRead / total
	perWorked: number?, -- total / worked: tokens per unit of work (every token, the IDLE ones included)
	idleTokens: number, -- tokens spent by IDLE iterations
	costUsd: number?,
}

-- Per lane over the given records (call window() first), sorted by lane. `units` overrides the per-unit divisor
-- for a lane (e.g. the Architect's accepted count); by default the unit is a WORKED iteration.
function IterLog.laneTotals(records: { Record }, units: { [string]: number }?): { LaneTotals }
	local byLane: { [string]: LaneTotals } = {}
	local lanes = {}
	for _, r in records do
		local lane = if type(r.lane) == "string" then r.lane else "?"
		local t = byLane[lane]
		if not t then
			t = {
				lane = lane,
				iterations = 0,
				worked = 0,
				idle = 0,
				other = 0,
				errors = 0,
				withUsage = 0,
				input = 0,
				output = 0,
				cacheRead = 0,
				cacheWrite = 0,
				total = 0,
				idleTokens = 0,
			}
			byLane[lane] = t
			table.insert(lanes, lane)
		end
		t.iterations += 1
		if r.loop_result == "WORKED" then
			t.worked += 1
		elseif r.loop_result == "IDLE" then
			t.idle += 1
		else
			t.other += 1
		end
		if r.is_error == true then
			t.errors += 1
		end
		local i, o, cr, cw =
			num(r.input_tokens), num(r.output_tokens), num(r.cache_read_tokens), num(r.cache_creation_tokens)
		if i or o or cr or cw then
			t.withUsage += 1
		end
		local sum = (i or 0) + (o or 0) + (cr or 0) + (cw or 0)
		t.input += i or 0
		t.output += o or 0
		t.cacheRead += cr or 0
		t.cacheWrite += cw or 0
		t.total += sum
		if r.loop_result == "IDLE" then
			t.idleTokens += sum
		end
		local c = num(r.cost_usd)
		if c then
			t.costUsd = (t.costUsd or 0) + c
		end
	end
	table.sort(lanes)
	local rows = {}
	for _, lane in lanes do
		local t = byLane[lane]
		if t.total > 0 then
			t.cacheReadShare = t.cacheRead / t.total
		end
		local u = if units and units[lane] then units[lane] else t.worked
		if u > 0 and t.withUsage > 0 then
			t.perWorked = t.total / u
		end
		table.insert(rows, t)
	end
	return rows
end

local function mtok(v: number?): string
	return if v then string.format("%.2f", v / 1e6) else "-"
end

function IterLog.formatLaneTotals(rows: { LaneTotals }): string
	local lines = {
		"| lane | iterations | WORKED | IDLE | other | of which errors | input | output | cache read | cache write | total Mtok | cache-read share | Mtok / unit | IDLE Mtok | cost $ |",
		"|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|",
	}
	for _, r in rows do
		table.insert(
			lines,
			`| {r.lane} | {r.iterations} | {r.worked} | {r.idle} | {r.other} | {r.errors} | {r.input} | {r.output} | {r.cacheRead} | {r.cacheWrite} | {mtok(
				r.total
			)} | {cell(if r.cacheReadShare then r.cacheReadShare * 100 else nil, "%.1f %%")} | {mtok(
				r.perWorked
			)} | {mtok(r.idleTokens)} | {cell(r.costUsd, "%.2f")} |`
		)
	end
	if #rows == 0 then
		table.insert(lines, "(no iterations logged)")
	end
	return table.concat(lines, "\n")
end

return IterLog
