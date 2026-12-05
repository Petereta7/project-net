--!strict
-- T-125: per-iteration metrics for the coder loops. tools/coder-loop.ps1 / .sh run claude with
-- `--output-format json`; tools/iter_log turns that output into (1) the text the loop scans for LOOP_RESULT (the
-- `.result` field, or the raw output when it isn't JSON) and (2) one line of logs/iterations-<lane>.jsonl.
-- tools/iter_report prints per lane per day: iterations, median duration, turns, WORKED / IDLE counts.
-- Every field is optional: a missing or renamed field leaves that key out, never breaks the loop.
local serde = require("@lune/serde")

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
	output: string?, -- claude's raw output
}

-- One jsonl record. duration_ms is claude's when it reports one, else (end - start) * 1000.
function IterLog.record(a: RecordArgs): Record
	local parsed = IterLog.parseOutput(a.output)
	local p: { [string]: any } = parsed or {}
	local usage = if type(p.usage) == "table" then p.usage else {}
	local start, finish = num(a.start), num(a.finish)
	local wall = if start and finish then (finish - start) * 1000 else nil
	local rec: Record = {
		lane = a.lane,
		start = start,
		["end"] = finish,
		duration_ms = num(p.duration_ms) or wall,
		wall_ms = wall,
		duration_api_ms = num(p.duration_api_ms),
		num_turns = num(p.num_turns),
		input_tokens = num(usage.input_tokens),
		output_tokens = num(usage.output_tokens),
		cache_read_tokens = num(usage.cache_read_input_tokens),
		cache_creation_tokens = num(usage.cache_creation_input_tokens),
		cost_usd = num(p.total_cost_usd) or num(p.cost_usd),
		subtype = str(p.subtype),
		is_error = if type(p.is_error) == "boolean" then p.is_error else nil,
		json = parsed ~= nil,
		loop_result = IterLog.loopResult(IterLog.resultText(a.output, parsed)),
		head_before = str(a.headBefore),
		head_after = str(a.headAfter),
	}
	if rec.loop_result == "" then
		rec.loop_result = "NONE"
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
			local d = num(r.duration_ms)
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
