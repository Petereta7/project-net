--!strict
-- T-120 part C slice 3: the Open Cloud side of the live recordings (tools/live_fetch). Pure: request builders, the
-- answer readers and the chunk assembly, table-tested in tests/LiveCloud.spec. No I/O, no network here.
--
-- Endpoints (Open Cloud data stores v2, create.roblox.com/docs/cloud/reference/features/storage; read 2026-11-30):
--   list  GET https://apis.roblox.com/cloud/v2/universes/{u}/data-stores/{ds}/entries
--             ?maxPageSize=256&filter=id.startsWith("<prefix>")[&pageToken=<t>]
--             -> { dataStoreEntries = { { id, path } }, nextPageToken }   (scope universe-datastores.objects:list)
--   get   GET https://apis.roblox.com/cloud/v2/universes/{u}/data-stores/{ds}/entries/{id}
--             -> { id, value, ... }                                         (scope universe-datastores.objects:read)
-- The key travels only in the `x-api-key` header; every printed request goes through EngineCloud.describe (header
-- names only). Read-only: no builder here writes, deletes or lists anything but NetMatchRecordings.
-- Not checked against a live answer yet (the key's DataStore permission + ROBLOX_LIVE_UNIVERSE_ID are owed, HUMAN.md):
-- `entryValue` accepts the value as the stored JSON value itself or as its JSON text, whichever the API sends.

local LiveRecording = require("../src/shared/LiveRecording")

local LiveCloud = {}

LiveCloud.API = "https://apis.roblox.com"
LiveCloud.PAGE = 256 -- maxPageSize (the API clamps higher values to 256)
LiveCloud.MAX_PAGES = 400 -- a guard against a token loop: 400 × 256 keys per day prefix

export type Request = {
	url: string,
	method: string,
	headers: { [string]: string },
	body: string?,
}

-- RFC 3986 unreserved characters stay, everything else is %XX (so "/" inside an entry id becomes %2F).
function LiveCloud.urlEncode(s: string): string
	return (
		string.gsub(s, "[^%w%-%._~]", function(c: string)
			return string.format("%%%02X", string.byte(c))
		end)
	)
end

local function idOk(u: string): boolean
	return string.match(u, "^%d+$") ~= nil
end

local function base(universe: string): string
	assert(idOk(universe), "LiveCloud: the universe id must be digits")
	return `{LiveCloud.API}/cloud/v2/universes/{universe}/data-stores/{LiveRecording.STORE}/entries`
end

local function headers(key: string): { [string]: string }
	assert(key ~= "", "LiveCloud: no API key")
	return { ["x-api-key"] = key }
end

-- One page of the keys under `prefix` (a day "yyyymmdd/").
function LiveCloud.listRequest(universe: string, key: string, prefix: string, pageToken: string?): Request
	local filter = `id.startsWith("{prefix}")`
	local url = `{base(universe)}?maxPageSize={LiveCloud.PAGE}&filter={LiveCloud.urlEncode(filter)}`
	if pageToken and pageToken ~= "" then
		url ..= `&pageToken={LiveCloud.urlEncode(pageToken)}`
	end
	return { url = url, method = "GET", headers = headers(key) }
end

-- One entry by its key.
function LiveCloud.getRequest(universe: string, key: string, entryKey: string): Request
	return { url = `{base(universe)}/{LiveCloud.urlEncode(entryKey)}`, method = "GET", headers = headers(key) }
end

-- A decoded list answer -> (entry keys, next page token or nil). Garbage -> nil.
function LiveCloud.parseList(v: any): ({ string }?, string?)
	if type(v) ~= "table" then
		return nil, nil
	end
	local out: { string } = {}
	local list = v.dataStoreEntries
	if list ~= nil and type(list) ~= "table" then
		return nil, nil
	end
	for _, e in list or {} do
		local id = if type(e) == "table" then e.id else nil
		if type(id) ~= "string" and type(e) == "table" and type(e.path) == "string" then
			-- only `path` given: its last segment is the (encoded) id
			local last = string.match(e.path, "/entries/([^/]+)$")
			id = if last
				then (string.gsub(last, "%%(%x%x)", function(h: string)
					return string.char(tonumber(h, 16) :: number)
				end))
				else nil
		end
		if type(id) == "string" then
			table.insert(out, id)
		end
	end
	local token = v.nextPageToken
	return out, if type(token) == "string" and token ~= "" then token else nil
end

-- A decoded get answer -> the stored value (a chunk's text, or the index table). The API may give the value itself or
-- its JSON text; `decodeJson` (serde) unwraps the latter. nil when there is no value.
function LiveCloud.entryValue(v: any, decodeJson: (string) -> any): any
	if type(v) ~= "table" then
		return nil
	end
	local value = v.value
	if type(value) ~= "string" then
		return value -- the index table (or nil)
	end
	-- the value as its JSON text: a JSON string (a chunk) or the index object. A chunk's own text is MatchLog lines,
	-- which either don't decode (2+ lines) or decode to a line without `entries`: those stay as they are.
	local ok, inner = pcall(decodeJson, value)
	if ok and (type(inner) == "string" or (type(inner) == "table" and type(inner.entries) == "table")) then
		return inner
	end
	return value
end

-- The UTC day prefixes ("yyyymmdd/") that hold matches touching the last `hours` hours before `now` (unix s).
function LiveCloud.days(now: number, hours: number): { string }
	local out: { string } = {}
	local first = LiveRecording.dayNumber(LiveRecording.dayKey(now - hours * 3600)) :: number
	local last = LiveRecording.dayNumber(LiveRecording.dayKey(now)) :: number
	for d = first, last do
		table.insert(out, LiveRecording.dayFromNumber(d))
	end
	return out
end

-- The index entries of one day that overlap the window [now - hours × 3600, now] (finish ≥ the window start).
function LiveCloud.inWindow(index: any, now: number, hours: number): { LiveRecording.IndexEntry }
	local out = {}
	if type(index) ~= "table" or type(index.entries) ~= "table" then
		return out
	end
	local from = now - hours * 3600
	for _, e in index.entries do
		if
			type(e) == "table"
			and type(e.job) == "string"
			and type(e.match) == "number"
			and type(e.finish) == "number"
			and e.finish >= from
		then
			table.insert(out, e)
		end
	end
	return out
end

export type MatchKeys = {
	day: string,
	job: string,
	match: number,
	chunks: { number }, -- sorted
	keys: { [number]: string }, -- chunk -> key
}

-- A day's listed keys -> its matches (sorted by job, match), chunks in number order. Index keys and keys this game
-- didn't write are left out.
function LiveCloud.group(keys: { string }): { MatchKeys }
	local by: { [string]: MatchKeys } = {}
	local order: { MatchKeys } = {}
	for _, k in keys do
		local info = LiveRecording.parseKey(k)
		if not info or info.index or not info.job or not info.match or not info.chunk then
			continue
		end
		local id = `{info.day}/{info.job}/{info.match}`
		local m = by[id]
		if not m then
			m = {
				day = info.day,
				job = info.job :: string,
				match = info.match :: number,
				chunks = {},
				keys = {},
			}
			by[id] = m
			table.insert(order, m)
		end
		if m.keys[info.chunk :: number] == nil then
			table.insert(m.chunks, info.chunk :: number)
		end
		m.keys[info.chunk :: number] = k
	end
	for _, m in order do
		table.sort(m.chunks)
	end
	table.sort(order, function(a, b)
		if a.day ~= b.day then
			return a.day < b.day
		elseif a.job ~= b.job then
			return a.job < b.job
		end
		return a.match < b.match
	end)
	return order
end

-- Chunk numbers 1 .. max(expected, highest listed) that weren't listed (dropped, or still waiting on the server).
function LiveCloud.missing(m: MatchKeys, expected: number?): { number }
	local top = math.max(expected or 0, m.chunks[#m.chunks] or 0)
	local out = {}
	for c = 1, top do
		if m.keys[c] == nil then
			table.insert(out, c)
		end
	end
	return out
end

-- The match's MatchLog text from its chunk texts (chunk -> text). Chunks are whole lines (LiveRecording.pack), so
-- the concatenation in number order is the log, with whole lines missing where a chunk is missing. A text that
-- doesn't end in "\n" (not a chunk this game wrote) is refused: nil + why.
function LiveCloud.assemble(m: MatchKeys, texts: { [number]: string }): (string?, string?)
	local parts: { string } = {}
	for _, c in m.chunks do
		local t = texts[c]
		if t == nil then
			continue
		end
		if type(t) ~= "string" or t == "" or string.sub(t, -1) ~= "\n" then
			return nil, `chunk {c} is not whole MatchLog lines`
		end
		table.insert(parts, t)
	end
	return table.concat(parts), nil
end

-- The cache file name of a match (under .cache/live/<day>/).
function LiveCloud.fileName(m: MatchKeys): string
	return `{m.job}-{m.match}.jsonl`
end

return LiveCloud
