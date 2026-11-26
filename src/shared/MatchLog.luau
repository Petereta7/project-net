--!strict
-- T-084: MatchLog v1 — a match as JSON Lines (one event per line). Pure: used by the headless recorder (tests/MatchSim,
-- tools/match_replay, tools/match_stats) and later by the Studio RecorderService (lane A).
--
-- Line 1 is the header ({ev = "header", version, sha, configHash, seed, fps, ...}); every other line is an event
-- {ev, frame, t, ...}. Encoding is deterministic (object keys sorted, numbers in the shortest form that round-trips,
-- Vector3 as [x, y, z]), so two runs of the same match give byte-identical lines and a replay compares strings.
-- Non-finite numbers encode as null (JSON has no NaN / inf).

local MatchLog = {}

MatchLog.VERSION = 1

export type Event = { [string]: any }

local function encodeNumber(n: number): string
	if n ~= n or n == math.huge or n == -math.huge then
		return "null"
	end
	if n == math.floor(n) and math.abs(n) < 2 ^ 53 then
		return string.format("%d", n)
	end
	local s = string.format("%.15g", n)
	if tonumber(s) ~= n then
		s = string.format("%.17g", n)
	end
	return s
end

local ESCAPES: { [string]: string } = {
	['"'] = '\\"',
	["\\"] = "\\\\",
	["\n"] = "\\n",
	["\r"] = "\\r",
	["\t"] = "\\t",
}

local function encodeString(s: string): string
	return '"'
		.. string.gsub(s, '[%c"\\]', function(c: string): string
			return ESCAPES[c] or string.format("\\u%04x", string.byte(c))
		end)
		.. '"'
end

local function isArray(t: { [any]: any }): boolean
	local n = 0
	for k in t do
		if type(k) ~= "number" then
			return false
		end
		n += 1
	end
	return n == #t
end

local encodeValue: (v: any, depth: number) -> string

encodeValue = function(v: any, depth: number): string
	assert(depth < 32, "MatchLog.encode: nesting too deep")
	local kind = typeof(v)
	if v == nil then
		return "null"
	elseif kind == "boolean" then
		return if v then "true" else "false"
	elseif kind == "number" then
		return encodeNumber(v)
	elseif kind == "string" then
		return encodeString(v)
	elseif kind == "Vector3" then
		return "[" .. encodeNumber(v.X) .. "," .. encodeNumber(v.Y) .. "," .. encodeNumber(v.Z) .. "]"
	elseif kind == "table" then
		if next(v) == nil then
			return "{}"
		end
		local parts = {}
		if isArray(v) then
			for _, item in ipairs(v) do
				table.insert(parts, encodeValue(item, depth + 1))
			end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		local keys = {}
		for k, item in v do
			if typeof(item) ~= "function" then
				table.insert(keys, tostring(k))
			end
		end
		table.sort(keys)
		for _, k in keys do
			local item = v[k]
			if item == nil then
				item = v[tonumber(k) :: any]
			end
			table.insert(parts, encodeString(k) .. ":" .. encodeValue(item, depth + 1))
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	return "null" -- functions, userdata: not part of a log
end

-- One value (an event table) → one JSON line (no newline).
function MatchLog.encode(v: any): string
	return encodeValue(v, 0)
end

-- JSON text → value (objects / arrays → tables, null → nil). Errors on malformed text.
function MatchLog.decode(text: string): any
	local pos = 1
	local len = #text

	local function skip()
		pos = string.find(text, "[^ \t\r\n]", pos) or len + 1
	end

	local function fail(what: string): never
		error(`MatchLog.decode: {what} at {pos}`, 0)
	end

	local parse: () -> any

	local function parseString(): string
		pos += 1 -- opening quote
		local out = {}
		while true do
			local c = string.sub(text, pos, pos)
			if c == "" then
				fail("unterminated string")
			elseif c == '"' then
				pos += 1
				return table.concat(out)
			elseif c == "\\" then
				local e = string.sub(text, pos + 1, pos + 1)
				if e == "u" then
					local hex = string.sub(text, pos + 2, pos + 5)
					local code = tonumber(hex, 16)
					if not code or #hex ~= 4 then
						fail("bad \\u escape")
					end
					table.insert(out, utf8.char(code :: number))
					pos += 6
				else
					local map = {
						n = "\n",
						r = "\r",
						t = "\t",
						b = "\b",
						f = "\f",
						['"'] = '"',
						["\\"] = "\\",
						["/"] = "/",
					}
					local r = map[e]
					if not r then
						fail("bad escape")
					end
					table.insert(out, r)
					pos += 2
				end
			else
				local stop = string.find(text, '["\\]', pos) or len + 1
				table.insert(out, string.sub(text, pos, stop - 1))
				pos = stop
			end
		end
	end

	parse = function(): any
		skip()
		local c = string.sub(text, pos, pos)
		if c == "{" then
			pos += 1
			local obj = {}
			skip()
			if string.sub(text, pos, pos) == "}" then
				pos += 1
				return obj
			end
			while true do
				skip()
				if string.sub(text, pos, pos) ~= '"' then
					fail("expected a key")
				end
				local k = parseString()
				skip()
				if string.sub(text, pos, pos) ~= ":" then
					fail("expected ':'")
				end
				pos += 1
				obj[k] = parse()
				skip()
				local d = string.sub(text, pos, pos)
				pos += 1
				if d == "}" then
					return obj
				elseif d ~= "," then
					fail("expected ',' or '}'")
				end
			end
		elseif c == "[" then
			pos += 1
			local arr = {}
			skip()
			if string.sub(text, pos, pos) == "]" then
				pos += 1
				return arr
			end
			local i = 0
			while true do
				i += 1
				arr[i] = parse()
				skip()
				local d = string.sub(text, pos, pos)
				pos += 1
				if d == "]" then
					return arr
				elseif d ~= "," then
					fail("expected ',' or ']'")
				end
			end
		elseif c == '"' then
			return parseString()
		elseif string.sub(text, pos, pos + 3) == "true" then
			pos += 4
			return true
		elseif string.sub(text, pos, pos + 4) == "false" then
			pos += 5
			return false
		elseif string.sub(text, pos, pos + 3) == "null" then
			pos += 4
			return nil
		end
		local s, e = string.find(text, "^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
		if not s then
			fail("unexpected character")
		end
		local n = tonumber(string.sub(text, s :: number, e :: number))
		if n == nil then
			fail("bad number")
		end
		pos = (e :: number) + 1
		return n
	end

	local v = parse()
	skip()
	if pos <= len then
		fail("trailing text")
	end
	return v
end

-- A whole log (lines joined by "\n", trailing newline) and back. Blank lines are ignored.
function MatchLog.join(lines: { string }): string
	return table.concat(lines, "\n") .. "\n"
end

function MatchLog.split(text: string): { string }
	local out = {}
	for line in string.gmatch(text, "[^\r\n]+") do
		if string.find(line, "%S") then
			table.insert(out, line)
		end
	end
	return out
end

-- FNV-1a (32-bit) of a string, as 8 hex digits.
function MatchLog.hash(s: string): string
	local h = 2166136261
	for i = 1, #s do
		h = bit32.bxor(h, string.byte(s, i))
		-- h * 16777619 mod 2^32 without losing precision: split the multiplier (2^24 + 403).
		h = (bit32.lshift(h, 24) + h * 403) % 4294967296
	end
	return string.format("%08x", h)
end

-- The Config hash in the header: a replay against a different Config is reported as such, not as a mismatch.
function MatchLog.configHash(config: any): string
	return MatchLog.hash(MatchLog.encode(config))
end

-- First differing line of two logs (header compared without `sha`): (line number, expected, got) or nil when equal.
function MatchLog.firstMismatch(expected: { string }, got: { string }): (number?, string?, string?)
	local n = math.max(#expected, #got)
	for i = 1, n do
		local a, b = expected[i], got[i]
		if i == 1 and a and b then
			local ha, hb = MatchLog.decode(a), MatchLog.decode(b)
			ha.sha, hb.sha = nil, nil
			a, b = MatchLog.encode(ha), MatchLog.encode(hb)
		end
		if a ~= b then
			return i, expected[i], got[i]
		end
	end
	return nil, nil, nil
end

return MatchLog
