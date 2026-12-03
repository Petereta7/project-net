--!strict
-- T-120 part C slice 3: pull the live match recordings (DataStore NetMatchRecordings, written by RecorderService's
-- live writer) through Open Cloud into .cache/live/<day>/<job>-<match>.jsonl (MatchLog v1 + `track` lines) and a
-- <job>-<match>.meta.json sidecar (the index entry + the chunk numbers that weren't there). Read-only: it lists and
-- gets, nothing else.
--
--   ROBLOX_API_KEY=... ROBLOX_LIVE_UNIVERSE_ID=... lune run tools/live_fetch [hours=24] [out=.cache/live]
--
-- The key comes from the environment only (the live-report workflow's secret) and travels only in the x-api-key
-- header; every printed request is EngineCloud.describe (header names only). Matches already fetched whole (ended,
-- no chunk missing) are not fetched again.
--
-- T-159: since Jul 2026 Open Cloud DataStore calls share the live game's DataStore budget, so every `list` (and
-- `get`) here counts against that game's limits: keep runs few and the window small.

local fs = require("@lune/fs")
local net = require("@lune/net")
local process = require("@lune/process")
local serde = require("@lune/serde")
local task = require("@lune/task")
local EngineCloud = require("../tests/EngineCloud")
local LiveCloud = require("../tests/LiveCloud")
local LiveRecording = require("../src/shared/LiveRecording")

local MAX_ATTEMPTS = 6

local function env(name: string): string
	local v = process.env[name]
	if v == nil or v == "" then
		print(`live_fetch: {name} is not set (workflow secret / repo variable; see HUMAN.md)`)
		process.exit(2)
	end
	return v :: string
end

local function decode(s: string): any
	return serde.decode("json", s)
end

-- One GET with EngineCloud's retry rule (429 / 5xx). Returns (status, body).
local function call(r: LiveCloud.Request): (number, string)
	local attempt, waited = 0, 0
	while true do
		attempt += 1
		local ok, res = pcall(net.request, { url = r.url, method = r.method :: any, headers = r.headers })
		local status = if ok then (res :: any).statusCode else 0
		local body = if ok then (res :: any).body else tostring(res)
		if ok and status >= 200 and status < 300 then
			return status, body
		end
		local ra = if ok then ((res :: any).headers or {})["retry-after"] else nil
		local delay = EngineCloud.retryDelay(
			if status == 0 then 503 else status,
			ra,
			attempt,
			MAX_ATTEMPTS,
			waited,
			math.random()
		)
		print(`live_fetch: {EngineCloud.describe(r :: any)} -> HTTP {status}: {string.sub(body, 1, 300)}`)
		if not delay then
			return status, body
		end
		task.wait(delay)
		waited += delay
	end
end

local args: { [string]: string } = {}
for _, a in process.args do
	local k, v = string.match(a, "^(%w+)=(.*)$")
	if k then
		args[k] = v
	else
		print("usage: lune run tools/live_fetch [hours=24] [out=.cache/live]")
		process.exit(2)
	end
end
local hours = tonumber(args.hours or "24")
if not hours or hours <= 0 or hours > 24 * 7 then
	print("live_fetch: hours must be in (0, 168] (recordings are kept 7 days)")
	process.exit(2)
end
local outDir = args.out or ".cache/live"
local universe, key = env("ROBLOX_LIVE_UNIVERSE_ID"), env("ROBLOX_API_KEY")
if not string.match(universe, "^%d+$") then
	print("live_fetch: ROBLOX_LIVE_UNIVERSE_ID must be digits")
	process.exit(2)
end

local now = os.time()
local fetched, skipped, failed = 0, 0, 0
for _, day in LiveCloud.days(now, hours :: number) do
	-- the day's index: which matches overlap the window, and how many chunks each should have
	local s, b = call(LiveCloud.getRequest(universe, key, LiveRecording.indexKey(day)))
	if s == 404 then
		print(`live_fetch: {day}: no index (no recorded match that day)`)
		continue
	elseif s < 200 or s >= 300 then
		print(
			`live_fetch: {day}: index read failed, HTTP {s} (401 / 403 = the key's DataStore permission, HUMAN.md)`
		)
		failed += 1
		continue
	end
	local index = LiveCloud.entryValue(decode(b), decode)
	local wanted: { [string]: LiveRecording.IndexEntry } = {}
	local nWanted = 0
	for _, e in LiveCloud.inWindow(index, now, hours :: number) do
		wanted[`{e.job}/{e.match}`] = e
		nWanted += 1
	end
	print(`live_fetch: {day}: {nWanted} match(es) in the last {hours} h`)
	if nWanted == 0 then
		continue
	end
	-- every key of the day, page by page
	local keys: { string } = {}
	local token: string? = nil
	local pages = 0
	repeat
		pages += 1
		local ls, lb = call(LiveCloud.listRequest(universe, key, `{day}/`, token))
		if ls < 200 or ls >= 300 then
			print(`live_fetch: {day}: list failed, HTTP {ls}`)
			failed += 1
			break
		end
		local ids, nextToken = LiveCloud.parseList(decode(lb))
		if not ids then
			print(`live_fetch: {day}: list answer unreadable`)
			failed += 1
			break
		end
		for _, id in ids do
			table.insert(keys, id)
		end
		token = nextToken
	until token == nil or pages >= LiveCloud.MAX_PAGES
	local dir = `{outDir}/{day}`
	fs.writeDir(dir)
	for _, m in LiveCloud.group(keys) do
		local entry = wanted[`{m.job}/{m.match}`]
		if not entry then
			continue
		end
		local file = `{dir}/{LiveCloud.fileName(m)}`
		local metaFile = string.gsub(file, "%.jsonl$", ".meta.json")
		if fs.isFile(file) and fs.isFile(metaFile) then
			local ok, old = pcall(decode, fs.readFile(metaFile))
			if
				ok
				and type(old) == "table"
				and old.ended == true
				and type(old.missing) == "table"
				and #old.missing == 0
			then
				skipped += 1
				continue
			end
		end
		local texts: { [number]: string } = {}
		for _, c in m.chunks do
			local gs, gb = call(LiveCloud.getRequest(universe, key, m.keys[c]))
			if gs >= 200 and gs < 300 then
				local v = LiveCloud.entryValue(decode(gb), decode)
				if type(v) == "string" then
					texts[c] = v
				end
			end
		end
		local gotAll = {}
		for c, _ in texts do
			gotAll[c] = true
		end
		local present =
			{ day = m.day, job = m.job, match = m.match, chunks = {}, keys = {} } :: LiveCloud.MatchKeys
		for _, c in m.chunks do
			if gotAll[c] then
				table.insert(present.chunks, c)
				present.keys[c] = m.keys[c]
			end
		end
		local text, why = LiveCloud.assemble(present, texts)
		if not text then
			print(`live_fetch: {day}/{m.job}/{m.match}: {why}`)
			failed += 1
			continue
		end
		local missing = LiveCloud.missing(present, entry.chunks)
		fs.writeFile(file, text)
		fs.writeFile(
			metaFile,
			serde.encode("json", {
				day = day,
				job = m.job,
				match = m.match,
				entry = entry,
				chunks = present.chunks,
				missing = missing,
				ended = entry.ended == true,
			}, true)
		)
		fetched += 1
		print(
			`live_fetch: {file}: {#present.chunks} chunk(s), {#text} B{if #missing > 0
				then `, missing {#missing}`
				else ""}{if entry.ended then "" else " (match still running)"}`
		)
	end
end
print(`live_fetch: {fetched} fetched, {skipped} already whole, {failed} failed`)
process.exit(if failed > 0 then 1 else 0)
