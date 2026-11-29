--!strict
-- T-111 part 1 item 3: the pure half of tools/tune_apply. It rewrites the matching numbers in src/shared/Config.luau
-- from a Tune.exportLines dump (the live tune menu's / hitbox editor's Export, or the "[NET] TUNE ..." session-end
-- report lines), so the human's edits become the game's defaults.
--
-- * parseExport(text): one item per "<path> = <number> [-- was <d>]" line. A "[NET] TUNE " prefix (anywhere before the
--   path, so a Studio log timestamp is fine) is dropped; blank lines, "--" / "#" comment lines and the "[NET] Tune
--   export" header are skipped. Anything else is an error: a value that isn't a number, trailing text, a malformed line,
--   the same path twice with different values.
-- * scanConfig(source): every `key = <value>` slot under `local Config = { ... }`, by dotted path (no "Config."
--   prefix), with the byte span of the value's number literal and whether the value is a plain literal (`1.5`, `-2`,
--   `0.20`) or an expression (`16 * 1024`, a name, a string). A small tokenizer: strings, long strings and comments are
--   skipped, so a `{` or `=` inside them never counts; array entries (`{ X = 16 }` in a list) and `[1] = {` get no path.
-- * plan(source, text, entries, pairs): checks every item (listed in TuneList, in its [min, max], a plain literal at
--   exactly one Config slot, every TuneList pair still low <= high afterwards) and returns the new source + a
--   line diff. Any error refuses the whole file: nothing is half-applied. Only the number's characters change, so
--   comments, spacing and every other line stay byte-identical.

local TuneApply = {}

export type Item = { path: string, value: number, line: number }
export type Slot = { start: number, finish: number, text: string, literal: boolean, line: number }
export type Entry = { path: string, min: number, max: number }
export type Pair = { low: string, high: string }
export type Plan = {
	ok: boolean,
	errors: { string },
	source: string, -- the new Config source (= the input when not ok or nothing changed)
	diff: { string }, -- "-<line no>: <old line>" / "+<line no>: <new line>" per changed line
	changed: number,
	unchanged: number, -- items whose Config number is already that value
}

local function trim(s: string): string
	return (string.gsub(s, "^%s+", ""):gsub("%s+$", ""))
end

function TuneApply.parseExport(text: string): ({ Item }, { string })
	local items: { Item } = {}
	local errors: { string } = {}
	local seen: { [string]: number } = {}
	local n = 0
	for raw in string.gmatch(text .. "\n", "([^\n]*)\n") do
		n += 1
		local line = trim((string.gsub(raw, "\r$", "")))
		local afterTag = string.match(line, "%[NET%] TUNE (.*)$")
		if afterTag then
			line = trim(afterTag)
		end
		if line == "" or string.sub(line, 1, 2) == "--" or string.sub(line, 1, 1) == "#" then
			continue
		end
		if string.find(line, "[NET] Tune export", 1, true) then
			continue
		end
		local path, value, rest = string.match(line, "^([%a_][%w_%.]*)%s*=%s*(%S+)%s*(.*)$")
		if not path then
			table.insert(errors, `line {n}: not "<path> = <number>": {line}`)
			continue
		end
		assert(path and value and rest)
		if rest ~= "" and string.sub(rest, 1, 2) ~= "--" then
			table.insert(errors, `line {n}: trailing text after the value: {line}`)
			continue
		end
		local v = tonumber(value)
		if v == nil or v ~= v or v == math.huge or v == -math.huge then
			table.insert(errors, `line {n}: {path}: "{value}" is not a number`)
			continue
		end
		if seen[path] ~= nil then
			if seen[path] ~= v then
				table.insert(errors, `line {n}: {path} appears twice with different values`)
			end
			continue
		end
		seen[path] = v
		table.insert(items, { path = path, value = v, line = n })
	end
	return items, errors
end

-- Skip a long bracket ([[ ]], [==[ ]==]) opening at i; returns the index after it, or nil if i isn't one.
local function skipLong(src: string, i: number): number?
	local eq = string.match(src, "^%[(=*)%[", i)
	if eq == nil then
		return nil
	end
	local close = "]" .. eq .. "]"
	local e = string.find(src, close, i + #eq + 2, true)
	return if e then e + #close else #src + 1
end

-- lineAt(i) = the 1-based line of byte i (binary search over the newline positions).
local function lineIndex(src: string): (number) -> number
	local nl: { number } = {}
	local from = 1
	while true do
		local e = string.find(src, "\n", from, true)
		if not e then
			break
		end
		table.insert(nl, e)
		from = e + 1
	end
	return function(i: number): number
		local lo, hi = 1, #nl
		while lo <= hi do
			local mid = (lo + hi) // 2
			if nl[mid] < i then
				lo = mid + 1
			else
				hi = mid - 1
			end
		end
		return lo
	end
end

function TuneApply.scanConfig(source: string): ({ [string]: Slot }, { string })
	local slots: { [string]: Slot } = {}
	local dupes: { string } = {}
	local stack: { string | false } = {}
	local pending: string? = nil
	local i, n = 1, #source
	local lineAt = lineIndex(source)
	local function pathOf(key: string): string?
		if stack[1] ~= "Config" then
			return nil
		end
		local parts: { string } = {}
		for k = 2, #stack do
			local name = stack[k]
			if name == false then
				return nil
			end
			table.insert(parts, name :: string)
		end
		table.insert(parts, key)
		return table.concat(parts, ".")
	end
	while i <= n do
		local c = string.sub(source, i, i)
		if c == "-" and string.sub(source, i + 1, i + 1) == "-" then
			local after = skipLong(source, i + 2)
			if after then
				i = after
			else
				local e = string.find(source, "\n", i, true)
				i = if e then e + 1 else n + 1
			end
		elseif c == '"' or c == "'" or c == "`" then
			local j = i + 1
			while j <= n do
				local d = string.sub(source, j, j)
				if d == "\\" then
					j += 2
				elseif d == c then
					break
				else
					j += 1
				end
			end
			i = j + 1
		elseif c == "[" then
			i = skipLong(source, i) or (i + 1)
		elseif c == "{" then
			table.insert(stack, pending or false)
			pending = nil
			i += 1
		elseif c == "}" then
			table.remove(stack)
			i += 1
		elseif string.match(c, "[%a_]") then
			local ident = string.match(source, "^[%w_]+", i) :: string
			i += #ident
			pending = nil
			local eqAt = string.match(source, "^[ \t]*()=", i) :: number?
			if eqAt and string.sub(source, eqAt + 1, eqAt + 1) ~= "=" then
				local v = string.match(source, "^%s*()", eqAt + 1) :: number
				if string.sub(source, v, v) == "{" then
					pending = ident
					i = v
				else
					local path = pathOf(ident)
					local num = string.match(source, "^%-?[%d%.][%w_%.]*", v)
					if path then
						local literal = false
						local finish = v
						if num and tonumber(num) ~= nil then
							finish = v + #num - 1
							local nextAt = string.match(source, "^[ \t]*()", finish + 1) :: number
							local nc = string.sub(source, nextAt, nextAt + 1)
							local first = string.sub(nc, 1, 1)
							literal = first == ","
								or first == "}"
								or first == ";"
								or first == "\n"
								or first == "\r"
								or first == ""
								or nc == "--"
						end
						if slots[path] then
							table.insert(dupes, path)
						end
						slots[path] = {
							start = v,
							finish = finish,
							text = if num then num else "",
							literal = literal,
							line = lineAt(v),
						}
					end
					i = if num then v + #num else v
				end
			end
		elseif string.match(c, "%d") then
			i += #(string.match(source, "^[%w_%.]+", i) :: string)
		else
			i += 1
		end
	end
	return slots, dupes
end

-- The shortest decimal that reads back as exactly v.
function TuneApply.formatNumber(v: number): string
	if v == math.floor(v) and math.abs(v) < 1e15 then
		return string.format("%d", v)
	end
	for digits = 1, 17 do
		local s = string.format(`%.{digits}g`, v)
		if tonumber(s) == v then
			return s
		end
	end
	return string.format("%.17g", v)
end

local function lineText(src: string, lineNo: number): string
	local k = 0
	for l in string.gmatch(src .. "\n", "([^\n]*)\n") do
		k += 1
		if k == lineNo then
			return (string.gsub(l, "\r$", ""))
		end
	end
	return ""
end

function TuneApply.plan(source: string, text: string, entries: { Entry }, pairs: { Pair }): Plan
	local items, errors = TuneApply.parseExport(text)
	local slots, dupes = TuneApply.scanConfig(source)
	local dupeSet: { [string]: boolean } = {}
	for _, p in dupes do
		dupeSet[p] = true
	end
	local entryOf: { [string]: Entry } = {}
	for _, e in entries do
		entryOf[e.path] = e
	end
	local final: { [string]: number } = {}
	local edits: { { slot: Slot, text: string } } = {}
	local unchanged = 0
	for _, it in items do
		local e = entryOf[it.path]
		local slot = slots[it.path]
		if e == nil then
			table.insert(errors, `line {it.line}: {it.path} is not a TuneList path`)
		elseif it.value < e.min or it.value > e.max then
			table.insert(errors, `line {it.line}: {it.path} = {it.value} is outside [{e.min}, {e.max}]`)
		elseif slot == nil then
			table.insert(
				errors,
				`line {it.line}: {it.path} has no "key = <number>" slot in Config (set it by hand)`
			)
		elseif dupeSet[it.path] then
			table.insert(errors, `line {it.line}: {it.path} appears more than once in Config`)
		elseif not slot.literal then
			table.insert(
				errors,
				`line {it.line}: {it.path} is not a plain number in Config (line {slot.line}: set it by hand)`
			)
		else
			final[it.path] = it.value
			if tonumber(slot.text) == it.value then
				unchanged += 1
			else
				table.insert(edits, { slot = slot, text = TuneApply.formatNumber(it.value) })
			end
		end
	end
	for _, p in pairs do
		if final[p.low] ~= nil or final[p.high] ~= nil then
			local function valueOf(path: string): number?
				if final[path] ~= nil then
					return final[path]
				end
				local s = slots[path]
				return if s then tonumber(s.text) else nil
			end
			local lo, hi = valueOf(p.low), valueOf(p.high)
			if lo and hi and lo > hi then
				table.insert(errors, `{p.low} = {lo} would be above {p.high} = {hi}`)
			end
		end
	end
	if #errors > 0 then
		return { ok = false, errors = errors, source = source, diff = {}, changed = 0, unchanged = unchanged }
	end
	table.sort(edits, function(a, b)
		return a.slot.start > b.slot.start
	end)
	local out = source
	for _, ed in edits do
		out = string.sub(out, 1, ed.slot.start - 1) .. ed.text .. string.sub(out, ed.slot.finish + 1)
	end
	local diff: { string } = {}
	local shown: { [number]: boolean } = {}
	for k = #edits, 1, -1 do
		local ln = edits[k].slot.line
		if not shown[ln] then
			shown[ln] = true
			table.insert(diff, `-{ln}: {lineText(source, ln)}`)
			table.insert(diff, `+{ln}: {lineText(out, ln)}`)
		end
	end
	return { ok = true, errors = {}, source = out, diff = diff, changed = #edits, unchanged = unchanged }
end

return TuneApply
