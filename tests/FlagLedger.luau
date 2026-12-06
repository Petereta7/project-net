--!strict
-- T-160 item 2 (A2, docs/handbook/07): the flag ledger, read from the FLAG tags in src/shared/Config.luau.
--
-- Every 0 / 1 experiment switch in Config has a tag on the line right above its key:
--   -- FLAG <lane> made:<id> decide:<id> rule:<id> state:<STATE>
-- lane A / B / C (who built it); made = the unit that built it; decide = the unit that decided it, or the one that will
-- (e.g. T-161.D); rule = where the decision rule was written before measuring (`none` when there wasn't one);
-- state = BUILT (in, flag at legacy, unmeasured) / MEASURED (compared, not yet decided) / FLIPPED (default is the new
-- side) / KILLED (decided "stays at legacy", code not deleted) / RELEASE (a mode switch that stays, not an experiment).
-- `state:` is this module's addition to the handbook's tag: without it the report can't tell BUILT from KILLED.
-- BUILT + MEASURED are the undecided experiment flags; above UNDECIDED_CAP (4) check_all prints a warning (not a
-- failure: rule A2). An untagged key whose comment reads like a switch is reported too (`untagged`), so a new flag
-- without a tag shows up in tools/flags and check_all (a heuristic; the tag is the rule).
-- Pure: text in, records out (tools/flags and tools/check_all do the IO).

local FlagLedger = {}

FlagLedger.CONFIG = "src/shared/Config.luau"
FlagLedger.UNDECIDED_CAP = 4
FlagLedger.STATES = { "BUILT", "MEASURED", "FLIPPED", "KILLED", "RELEASE" }
local STATE_SET: { [string]: boolean } = {}
for _, s in FlagLedger.STATES do
	STATE_SET[s] = true
end
local LANES: { [string]: boolean } = { A = true, B = true, C = true }

export type Flag = {
	path: string, -- "Bot.Ape"
	value: number,
	lane: string,
	made: string,
	decide: string,
	rule: string,
	state: string,
	line: number, -- the key's line
}
export type Ledger = {
	flags: { Flag },
	errors: { string }, -- "line <n>: <why>"
	untagged: { string }, -- "Bot.X (line <n>)"
}

local ID = "^[ATRQ]%-%d+[%w%.]*$" -- T-160.5, A-153, T-161.D, A-151b

-- The tag's fields (nil + why when malformed).
function FlagLedger.parseTag(text: string): ({ [string]: string }?, string?)
	local body = string.match(text, "^%s*%-%- FLAG (.*)$")
	if body == nil then
		return nil, "not a FLAG tag"
	end
	local words = string.split(string.gsub(body :: string, "%s+$", ""), " ")
	local lane = words[1]
	if lane == nil or not LANES[lane] then
		return nil, `lane must be A / B / C, got {lane or "nothing"}`
	end
	local f: { [string]: string } = { lane = lane }
	for i = 2, #words do
		local k, v = string.match(words[i], "^(%a+):(.+)$")
		if k == nil or v == nil then
			return nil, `bad field '{words[i]}'`
		end
		if f[k :: string] then
			return nil, `field {k} twice`
		end
		f[k :: string] = v :: string
	end
	for _, k in { "made", "decide", "rule", "state" } do
		if f[k] == nil then
			return nil, `missing {k}:`
		end
	end
	for _, k in { "made", "decide" } do
		if not string.match(f[k], ID) then
			return nil, `{k}:{f[k]} is not a unit ID`
		end
	end
	if f.rule ~= "none" and not string.match(f.rule, ID) then
		return nil, `rule:{f.rule} is not a unit ID or none`
	end
	if not STATE_SET[f.state] then
		return nil, `state:{f.state} is not one of {table.concat(FlagLedger.STATES, " / ")}`
	end
	for k in f do
		if k ~= "lane" and k ~= "made" and k ~= "decide" and k ~= "rule" and k ~= "state" then
			return nil, `unknown field {k}:`
		end
	end
	return f, nil
end

-- A key line whose comment reads like a 0 / 1 switch (the untagged-flag heuristic).
function FlagLedger.looksLikeSwitch(line: string): boolean
	local value, comment = string.match(line, "^%s*[%a_][%w_]* = (%d+),%s*%-%-(.*)$")
	if value ~= "0" and value ~= "1" then
		return false
	end
	local c = comment :: string
	return string.find(c, "TUNE switch", 1, true) ~= nil
		or string.find(c, "(0 / 1)", 1, true) ~= nil
		or string.find(c, "(board 1 only)", 1, true) ~= nil
		or string.match(c, "TUNE[^:]*: 1 = ") ~= nil
		or string.match(c, "%(discrete%): 1 = ") ~= nil
end

-- A tagged key's value: 0 / 1, or (A-194, the first multi-mode flip: `Bot.CommitMatch` 2) a whole number >= 2 on a key
-- whose own comment names it a `TUNE switch` (a discrete mode switch, its modes listed there). Anything else (3 with no
-- comment, a fraction, a negative) is not a switch.
function FlagLedger.switchValue(line: string, value: string): boolean
	if value == "0" or value == "1" then
		return true
	end
	if not string.match(value, "^%d+$") then
		return false
	end
	local comment = string.match(line, "^%s*[%a_][%w_]* = %d+,%s*%-%-(.*)$")
	return comment ~= nil and string.find(comment, "TUNE switch", 1, true) ~= nil
end

-- Reads Config's text: the table path of each key from the brace nesting (one `Name = {` per line, `}` closes;
-- one-line tables `{ ... }` open and close on their line), the tags above keys.
function FlagLedger.parse(text: string): Ledger
	local ledger: Ledger = { flags = {}, errors = {}, untagged = {} }
	local stack: { string } = {}
	local pending: { [string]: string }? = nil
	local pendingLine = 0
	local lines = string.split(text, "\n")
	for n, raw in lines do
		local line = string.gsub(raw, "\r$", "")
		local code = string.gsub(line, "%-%-.*$", "") -- comment stripped (no `--` inside Config strings)
		local isTag = string.match(line, "^%s*%-%- FLAG ") ~= nil
		if isTag then
			if pending then
				table.insert(ledger.errors, `line {pendingLine}: FLAG tag not followed by a key line`)
			end
			local f, why = FlagLedger.parseTag(line)
			if f == nil then
				table.insert(ledger.errors, `line {n}: {why}`)
				pending = nil
			else
				pending = f
				pendingLine = n
			end
			continue
		end
		local opened = string.match(code, "^%s*([%a_][%w_]*) = {%s*$")
		if opened then
			if pending then
				table.insert(
					ledger.errors,
					`line {pendingLine}: FLAG tag above a table ({opened}), not a switch`
				)
				pending = nil
			end
			table.insert(stack, opened)
			continue
		end
		if string.match(code, "^%s*}[,;]?%s*$") then
			if pending then
				table.insert(ledger.errors, `line {pendingLine}: FLAG tag not followed by a key line`)
				pending = nil
			end
			table.remove(stack)
			continue
		end
		local key, value = string.match(code, "^%s*([%a_][%w_]*) = (%-?[%d%.]+),")
		-- (`local Config = {` isn't a `Name = {` line, so the stack holds the path below Config)
		local path = if key then table.concat(stack, ".") .. (if #stack > 0 then "." else "") .. key else nil
		if pending then
			local f = pending
			pending = nil
			if key == nil then
				table.insert(ledger.errors, `line {pendingLine}: FLAG tag not followed by a key line`)
			elseif not FlagLedger.switchValue(line, value) then
				table.insert(ledger.errors, `line {n}: {path} = {value} is not a 0 / 1 switch`)
			else
				table.insert(ledger.flags, {
					path = path :: string,
					value = tonumber(value) :: number,
					lane = f.lane,
					made = f.made,
					decide = f.decide,
					rule = f.rule,
					state = f.state,
					line = n,
				})
			end
		elseif key and FlagLedger.looksLikeSwitch(line) then
			table.insert(ledger.untagged, `{path} (line {n})`)
		end
	end
	if pending then
		table.insert(ledger.errors, `line {pendingLine}: FLAG tag not followed by a key line`)
	end
	return ledger
end

-- Value / state mismatches that make a tag a lie: BUILT / KILLED must sit at the legacy 0, FLIPPED off it (1, or the
-- mode a multi-mode switch was flipped to, e.g. Bot.CommitMatch 2)
-- (board-1-only switches that ship at 1 under a killed parent are tagged KILLED with value 1: allowed for KILLED).
function FlagLedger.inconsistencies(l: Ledger): { string }
	local out = {}
	for _, f in l.flags do
		if (f.state == "BUILT" or f.state == "MEASURED") and f.value ~= 0 then
			table.insert(out, `{f.path} is {f.state} but its default is {f.value} (legacy = 0 until decided)`)
		elseif f.state == "FLIPPED" and f.value == 0 then
			table.insert(out, `{f.path} is FLIPPED but its default is {f.value}`)
		end
	end
	return out
end

function FlagLedger.undecided(l: Ledger): { Flag }
	local out = {}
	for _, f in l.flags do
		if f.state == "BUILT" or f.state == "MEASURED" then
			table.insert(out, f)
		end
	end
	return out
end

-- check_all's lines: one summary line, plus a WARN line per problem. (lines, warn)
function FlagLedger.checkLines(l: Ledger): ({ string }, boolean)
	local counts: { [string]: number } = {}
	for _, f in l.flags do
		counts[f.state] = (counts[f.state] or 0) + 1
	end
	local parts = {}
	for _, s in FlagLedger.STATES do
		table.insert(parts, `{s} {counts[s] or 0}`)
	end
	local undecided = FlagLedger.undecided(l)
	local lines =
		{ `[check_all] flags: {#l.flags} tagged ({table.concat(parts, ", ")}); lune run tools/flags` }
	local warn = false
	if #undecided > FlagLedger.UNDECIDED_CAP then
		warn = true
		local names = {}
		for _, f in undecided do
			table.insert(names, `{f.path} ({f.state}, {f.decide})`)
		end
		table.insert(
			lines,
			`[check_all] WARN flags: {#undecided} undecided experiment flags > {FlagLedger.UNDECIDED_CAP} (rule A2: decide one before building another): {table.concat(
				names,
				", "
			)}`
		)
	end
	for _, e in l.errors do
		warn = true
		table.insert(lines, `[check_all] WARN flags: malformed FLAG tag, {FlagLedger.CONFIG} {e}`)
	end
	for _, u in l.untagged do
		warn = true
		table.insert(lines, `[check_all] WARN flags: switch without a FLAG tag: {u}`)
	end
	for _, s in FlagLedger.inconsistencies(l) do
		warn = true
		table.insert(lines, `[check_all] WARN flags: {s}`)
	end
	return lines, warn
end

-- tools/flags: the ledger grouped by state (undecided first), FLIPPED / KILLED marked "not deleted" (a delete task is
-- owed for each, handbook 07; this report can't see whether one is queued).
function FlagLedger.report(l: Ledger): string
	local order = { "BUILT", "MEASURED", "KILLED", "FLIPPED", "RELEASE" }
	local heading: { [string]: string } = {
		BUILT = "BUILT (undecided: flag at legacy 0, not measured yet)",
		MEASURED = "MEASURED (undecided: compared, waiting for the decision)",
		KILLED = "KILLED, not deleted (stays at legacy; the losing branch is still in the code)",
		FLIPPED = "FLIPPED, not deleted (default is the new side; the legacy branch is still in the code)",
		RELEASE = "RELEASE (a mode switch that stays)",
	}
	local out = { `Flag ledger ({FlagLedger.CONFIG} FLAG tags, handbook 07)` }
	local undecided = #FlagLedger.undecided(l)
	table.insert(
		out,
		`{#l.flags} tagged; undecided {undecided} (cap {FlagLedger.UNDECIDED_CAP}{if undecided
				> FlagLedger.UNDECIDED_CAP
			then ": OVER"
			else ""})`
	)
	for _, s in order do
		local rows = {}
		for _, f in l.flags do
			if f.state == s then
				table.insert(rows, f)
			end
		end
		if #rows > 0 then
			table.sort(rows, function(a, b)
				return a.path < b.path
			end)
			table.insert(out, "")
			table.insert(out, `{heading[s]}: {#rows}`)
			for _, f in rows do
				table.insert(
					out,
					string.format(
						"  %-24s = %d  lane %s  made %-8s decide %-9s rule %-6s (line %d)",
						f.path,
						f.value,
						f.lane,
						f.made,
						f.decide,
						f.rule,
						f.line
					)
				)
			end
		end
	end
	local problems = FlagLedger.inconsistencies(l)
	if #l.errors + #l.untagged + #problems > 0 then
		table.insert(out, "")
		table.insert(out, "Problems:")
		for _, e in l.errors do
			table.insert(out, `  malformed tag: {e}`)
		end
		for _, u in l.untagged do
			table.insert(out, `  switch without a FLAG tag: {u}`)
		end
		for _, p in problems do
			table.insert(out, `  {p}`)
		end
	end
	return table.concat(out, "\n") .. "\n"
end

return FlagLedger
