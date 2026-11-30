--!strict
-- T-120 part C slice 3: LiveCloud (tools/live_fetch's pure side). The Open Cloud request builders (no network: the
-- exact URLs, only the x-api-key header, the key never in a printed line), the list / get answer readers, the day
-- window, and the chunk assembly: keys listed in any order -> each match's exact MatchLog text, with the missing chunk
-- numbers reported.
local Config = require("../src/shared/Config")
local EngineCloud = require("./EngineCloud")
local LiveCloud = require("./LiveCloud")
local LiveRecording = require("../src/shared/LiveRecording")
local MatchLog = require("../src/shared/MatchLog")
local expect = require("./expect")
local fs = require("@lune/fs")
local serde = require("@lune/serde")

local KEY = "secret-key-ABC123"
local U = "1234567890"
local JOB = "8f1c2a7e-3b4d-4e5f-9a6b-1c2d3e4f5a6b"
local JOBPART = "8f1c2a7e3b4d4e5f9a6b1c2d3e4f5a6b"
local NOV30 = 1795996800 -- 2026-11-30 00:00 UTC

local function decode(s: string): any
	return serde.decode("json", s)
end

local function lines(n: number, tag: string): { string }
	local out = {}
	for i = 1, n do
		table.insert(
			out,
			MatchLog.encode({
				ev = "touch",
				who = i,
				kind = tag,
				t = i / 10,
				frame = i,
				pad = string.rep("x", 200),
			})
		)
	end
	return out
end

return function(test)
	test("T-120 live_fetch requests: exact v2 URLs, only x-api-key, the key never printed", function()
		local base =
			"https://apis.roblox.com/cloud/v2/universes/1234567890/data-stores/NetMatchRecordings/entries"
		local r = LiveCloud.listRequest(U, KEY, "20261130/")
		expect.equal(r.method, "GET")
		expect.equal(r.url, base .. "?maxPageSize=256&filter=id.startsWith%28%2220261130%2F%22%29")
		expect.equal(r.body, nil)
		local names = {}
		for k, v in r.headers do
			table.insert(names, k)
			expect.equal(v, KEY)
		end
		expect.equal(table.concat(names, ","), "x-api-key")
		local p = LiveCloud.listRequest(U, KEY, "20261130/", "tok+/=")
		expect.equal(
			p.url,
			base .. "?maxPageSize=256&filter=id.startsWith%28%2220261130%2F%22%29&pageToken=tok%2B%2F%3D"
		)
		local g = LiveCloud.getRequest(U, KEY, `20261130/{JOBPART}/12/3`)
		expect.equal(g.url, base .. `/20261130%2F{JOBPART}%2F12%2F3`)
		expect.equal(g.method, "GET")
		for _, req in { r, p, g } do
			local d = EngineCloud.describe(req :: any)
			expect.equal(string.find(d, KEY, 1, true), nil, "the key is not in the printed line")
			expect.truthy(string.find(d, "x-api-key", 1, true), "header name printed")
		end
		-- every built URL reads only NetMatchRecordings, with GET
		expect.truthy(string.find(g.url, "/data-stores/NetMatchRecordings/entries/", 1, true))
		expect.throws(function()
			LiveCloud.listRequest("12; DROP", KEY, "x")
		end, "a universe id that isn't digits is refused")
		expect.throws(function()
			LiveCloud.getRequest(U, "", "x")
		end, "no key refused")
		expect.equal(LiveCloud.urlEncode('aZ09-._~ /"%'), "aZ09-._~%20%2F%22%25")
	end)

	test(
		"T-120 live_fetch answers: list ids / path-only / next token, entry values in either form",
		function()
			local ids, tok = LiveCloud.parseList({
				dataStoreEntries = {
					{ id = "20261130/index", path = "x" },
					{
						path = `universes/1/data-stores/NetMatchRecordings/entries/20261130%2F{JOBPART}%2F1%2F2`,
					},
					{ nope = true },
				},
				nextPageToken = "abc",
			})
			expect.equal(ids and table.concat(ids, " "), `20261130/index 20261130/{JOBPART}/1/2`)
			expect.equal(tok, "abc")
			local ids2, tok2 = LiveCloud.parseList({ dataStoreEntries = {}, nextPageToken = "" })
			expect.equal(ids2 and #ids2, 0)
			expect.equal(tok2, nil)
			local ids3 = LiveCloud.parseList({})
			expect.equal(ids3 and #ids3, 0, "no entries field = an empty page")
			expect.equal(LiveCloud.parseList("garbage"), nil)
			expect.equal(LiveCloud.parseList({ dataStoreEntries = "x" }), nil)

			local chunk = table.concat(lines(3, "Set"), "\n") .. "\n"
			local one = lines(1, "Set")[1] .. "\n"
			local index =
				{ v = 1, entries = { { job = JOBPART, match = 1, chunks = 2, start = 1, finish = 2 } } }
			expect.equal(LiveCloud.entryValue({ value = chunk }, decode), chunk, "raw chunk text")
			expect.equal(LiveCloud.entryValue({ value = one }, decode), one, "a one-line chunk stays text")
			expect.equal(
				LiveCloud.entryValue({ value = serde.encode("json", chunk) }, decode),
				chunk,
				"chunk as JSON text"
			)
			local t = LiveCloud.entryValue({ value = index }, decode)
			expect.equal(t.entries[1].chunks, 2, "index as a table")
			local t2 = LiveCloud.entryValue({ value = serde.encode("json", index) }, decode)
			expect.equal(t2.entries[1].job, JOBPART, "index as JSON text")
			expect.equal(LiveCloud.entryValue({}, decode), nil)
			expect.equal(LiveCloud.entryValue("x", decode), nil)
		end
	)

	test("T-120 live_fetch window: day prefixes for the last 24 h, index entries that overlap it", function()
		local noon = NOV30 + 12 * 3600
		expect.equal(table.concat(LiveCloud.days(noon, 24), " "), "20261129 20261130")
		expect.equal(table.concat(LiveCloud.days(noon, 6), " "), "20261130")
		expect.equal(table.concat(LiveCloud.days(NOV30, 24 * 3), " "), "20261127 20261128 20261129 20261130")
		local index = {
			v = 1,
			entries = {
				{ job = "a", match = 1, chunks = 1, start = noon - 30 * 3600, finish = noon - 25 * 3600 },
				{ job = "a", match = 2, chunks = 1, start = noon - 30 * 3600, finish = noon - 24 * 3600 },
				{ job = "b", match = 1, chunks = 1, start = noon - 60, finish = noon },
				{ job = "c" },
				"junk",
			},
		}
		local got = LiveCloud.inWindow(index, noon, 24)
		expect.equal(#got, 2)
		expect.equal(`{got[1].job}{got[1].match} {got[2].job}{got[2].match}`, "a2 b1")
		expect.equal(#LiveCloud.inWindow("junk", noon, 24), 0)
	end)

	test(
		"T-120 live_fetch assembly: shuffled keys -> each match's exact log; a missing chunk is reported",
		function()
			local R = Config.Recording
			local lim =
				{ chunkBytes = 2000, valueLimitBytes = R.ValueLimitBytes, valueMargin = R.ValueMargin }
			local logs = { [1] = lines(40, "Spike"), [2] = lines(15, "Dive") }
			local store: { [string]: string } = {}
			local keys: { string } = { "20261130/index", "otherkey", "20261130/x/y/z" }
			for match, ls in logs do
				local chunks = LiveRecording.pack(ls, lim)
				for c, text in chunks do
					local k = LiveRecording.chunkKey("20261130", JOB, match, c) :: string
					store[k] = text
					table.insert(keys, k)
				end
			end
			-- the list order is the API's, not ours: reverse it
			local rev = {}
			for i = #keys, 1, -1 do
				table.insert(rev, keys[i])
			end
			local groups = LiveCloud.group(rev)
			expect.equal(#groups, 2)
			expect.equal(groups[1].match, 1)
			expect.equal(groups[1].job, JOBPART)
			expect.truthy(#groups[1].chunks >= 3, "match 1 spans several chunks")
			for i, m in groups do
				expect.equal(LiveCloud.fileName(m), `{JOBPART}-{m.match}.jsonl`)
				local texts = {}
				for _, c in m.chunks do
					texts[c] = store[m.keys[c]]
				end
				local text = LiveCloud.assemble(m, texts)
				expect.equal(text, MatchLog.join(logs[m.match]), `match {i} is the exact log`)
				expect.equal(#LiveCloud.missing(m, nil), 0)
			end
			-- chunk 2 of match 1 was dropped by the server (never listed); the index says 1 more chunk than listed
			local m1 = groups[1]
			local top = m1.chunks[#m1.chunks]
			local listed = {}
			for _, k in rev do
				if k ~= m1.keys[2] then
					table.insert(listed, k)
				end
			end
			local g2 = LiveCloud.group(listed)[1]
			expect.equal(table.concat(LiveCloud.missing(g2, top + 1), ","), `2,{top + 1}`)
			local texts = {}
			for _, c in g2.chunks do
				texts[c] = store[g2.keys[c]]
			end
			local text = LiveCloud.assemble(g2, texts) :: string
			local whole = MatchLog.split(text)
			for _, line in whole do
				expect.truthy(MatchLog.decode(line).ev == "touch", "every remaining line decodes")
			end
			expect.truthy(#whole < 40, "chunk 2's lines are missing")
			-- a value that isn't whole lines is refused
			texts[g2.chunks[1]] = '{"ev":"touch"'
			local bad, why = LiveCloud.assemble(g2, texts)
			expect.equal(bad, nil)
			expect.truthy(why and string.find(why, "not whole", 1, true))
		end
	)
	test(
		"T-120 live-report.yml + live_fetch: schedule / dispatch only, read-only, the key only in the fetch step",
		function()
			local wf = fs.readFile(".github/workflows/live-report.yml")
			expect.truthy(string.find(wf, "\n  workflow_dispatch:", 1, true))
			expect.truthy(string.find(wf, '\n    - cron: "17 */6 * * *"', 1, true), "every 6 h")
			expect.equal(
				string.find(wf, "pull_request", 1, true),
				nil,
				"no pull_request trigger (a fork can't reach the key)"
			)
			expect.equal(string.find(wf, "\n  push:", 1, true), nil, "no push trigger")
			expect.truthy(string.find(wf, "permissions:\n  contents: read", 1, true))
			local _, nKey = string.gsub(wf, "secrets%.ROBLOX_API_KEY", "")
			expect.equal(nKey, 1, "the key is given to one step")
			local keyAt = string.find(wf, "secrets.ROBLOX_API_KEY", 1, true) :: number
			local fetchAt = string.find(wf, "name: Fetch the recordings", 1, true) :: number
			local reportAt = string.find(wf, "name: Build the report", 1, true) :: number
			expect.truthy(fetchAt < keyAt and keyAt < reportAt, "the key is in the fetch step")
			expect.equal(
				string.find(wf, '${{ inputs.hours }}"', 1, true),
				nil,
				"inputs reach run lines only via env"
			)
			expect.truthy(string.find(wf, "HOURS: ${{ inputs.hours || '24' }}", 1, true))
			local tool = fs.readFile("tools/live_fetch.luau")
			for _, word in { '"POST"', '"DELETE"', '"PATCH"', '"PUT"', "SetAsync", "RemoveAsync" } do
				expect.equal(string.find(tool, word, 1, true), nil, `live_fetch never uses {word}`)
			end
			local _, nReq = string.gsub(tool, "net%.request", "")
			expect.equal(nReq, 1, "one request site")
			expect.truthy(
				string.find(tool, "EngineCloud.describe(r :: any)", 1, true),
				"printed requests are redacted"
			)
			for _, r in { LiveCloud.listRequest(U, KEY, "d/"), LiveCloud.getRequest(U, KEY, "k") } do
				expect.equal(r.method, "GET")
			end
		end
	)
end
