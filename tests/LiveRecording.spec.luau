--!strict
-- T-120 part C: LiveRecording (the pure core of live match recording): UTC day keys, DataStore key names (<= 50
-- characters), the 7-day retention pick, the delta-coded position track (exact to the cm), chunk packing under the
-- 1 MB / 4 MB guards, the day index merge and the budget / backoff write queue.
local Config = require("../src/shared/Config")
local LiveRecording = require("../src/shared/LiveRecording")
local MatchLog = require("../src/shared/MatchLog")
local expect = require("./expect")

local JOB = "8f1c2a7e-3b4d-4e5f-9a6b-1c2d3e4f5a6b"
local R = Config.Recording

local function limits(): LiveRecording.PackLimits
	return { chunkBytes = R.ChunkBytes, valueLimitBytes = R.ValueLimitBytes, valueMargin = R.ValueMargin }
end

local function qlimits(): LiveRecording.QueueLimits
	return {
		maxPendingChunks = R.MaxPendingChunks,
		retryMinSeconds = R.RetryMinSeconds,
		retryMaxSeconds = R.RetryMaxSeconds,
		maxWriteAttempts = R.MaxWriteAttempts,
	}
end

-- A deterministic little generator (no math.random state shared with other specs).
local function lcg(seed: number): () -> number
	local s = seed
	return function(): number
		s = (s * 1103515245 + 12345) % 2147483648
		return s / 2147483648
	end
end

-- 12 players + the ball, moving, for `n` samples at 10 Hz; player 7 leaves at sample 20 and comes back at 40.
local function match(n: number, seed: number): { LiveRecording.Sample }
	local rnd = lcg(seed)
	local out = {}
	local states = { "Idle", "Run", "Jump", "Dive", "Receive" }
	local pos: { [string]: { number } } = {}
	for i = 1, 12 do
		pos[`p{i}`] = { (rnd() - 0.5) * 30, 3, (rnd() - 0.5) * 60, rnd() * 360 }
	end
	pos.ball = { 0, 10, 0, 0 }
	for k = 1, n do
		local actors: { [string]: LiveRecording.ActorSample } = {}
		for id, p in pos do
			if id == "p7" and k >= 20 and k < 40 then
				continue
			end
			local still = id == "p3" -- one player never moves: run length
			if not still then
				p[1] += (rnd() - 0.5) * 2.3456
				p[2] = 3 + math.max(0, math.sin(k / 7)) * 2.71
				p[3] += (rnd() - 0.5) * 2.3456
				p[4] = (p[4] + (rnd() - 0.5) * 40) % 360
			end
			actors[id] = {
				x = p[1],
				y = p[2],
				z = p[3],
				yaw = p[4],
				state = if id == "ball"
					then nil
					elseif still then "Idle"
					else states[1 + (k // 9 + #id) % #states],
			}
		end
		table.insert(out, { frame = 1000 + k * 6, t = 512.25 + k * 0.1 + rnd() * 0.0004, actors = actors })
	end
	return out
end

local function encodeTrack(samples: { LiveRecording.Sample }): { [string]: any }
	local tr = LiveRecording.newTrack(R.TrackHz)
	for _, s in samples do
		LiveRecording.addSample(tr, s.frame, s.t, s.actors)
	end
	return LiveRecording.trackEvent(tr) :: { [string]: any }
end

return function(test)
	test("T-120 UTC day keys: known dates, leap days, garbage refused", function()
		expect.equal(LiveRecording.dayKey(0), "19700101", "epoch")
		expect.equal(LiveRecording.dayKey(86399), "19700101", "last second of day 1")
		expect.equal(LiveRecording.dayKey(951782400), "20000229", "2000-02-29 (400-year leap)")
		expect.equal(LiveRecording.dayKey(1795996800), "20261130", "2026-11-30 00:00 UTC")
		expect.equal(LiveRecording.dayNumber("20240229"), 19782, "2024 leap day")
		expect.equal(LiveRecording.dayNumber("20230229"), nil, "2023 has no Feb 29")
		expect.equal(LiveRecording.dayNumber("20261131"), nil, "Nov 31")
		expect.equal(LiveRecording.dayNumber("2026113"), nil, "7 digits")
		expect.equal(LiveRecording.dayNumber("2026-11-30"), nil, "dashes")
		for n = 19000, 21000, 37 do
			expect.equal(LiveRecording.dayNumber(LiveRecording.dayFromNumber(n)), n, `round trip {n}`)
		end
	end)

	test("T-120 keys: <= 50 characters with a real JobId; too long refused; parse round trip", function()
		local key = LiveRecording.chunkKey("20261130", JOB, 9999, 999) :: string
		expect.truthy(key ~= nil, "a 4-digit match / 3-digit chunk key fits")
		expect.truthy(#key <= 50, `{#key} chars`)
		expect.equal(key, "20261130/8f1c2a7e3b4d4e5f9a6b1c2d3e4f5a6b/9999/999", "hyphens dropped")
		expect.equal(LiveRecording.chunkKey("20261130", JOB, 99999, 999), nil, "51 chars refused")
		expect.equal(LiveRecording.chunkKey("20261130", JOB, 0, 1), nil, "match 0")
		expect.equal(LiveRecording.chunkKey("20261130", JOB, 1, 1.5), nil, "fractional chunk")
		expect.equal(LiveRecording.chunkKey("20261130", "", 1, 1), "20261130/studio/1/1", "Studio job")
		local info = LiveRecording.parseKey(key) :: LiveRecording.KeyInfo
		expect.equal(info.day, "20261130", "day")
		expect.equal(info.index, false, "chunk")
		expect.equal(info.job, "8f1c2a7e3b4d4e5f9a6b1c2d3e4f5a6b", "job")
		expect.equal(info.match, 9999, "match")
		expect.equal(info.chunk, 999, "chunk n")
		local idx = LiveRecording.parseKey(LiveRecording.indexKey("20261130")) :: LiveRecording.KeyInfo
		expect.equal(idx.index, true, "index key")
		for _, bad in { "", "index", "20261131/index", "20261130/x/1", "20261130/a-b/1/1", "x20261130/index" } do
			expect.equal(LiveRecording.parseKey(bad), nil, `garbage {bad}`)
		end
	end)

	test("T-120 retention: only keys older than 7 days expire; garbage / future never", function()
		local today = "20261130"
		local k = R.KeepDays
		expect.equal(k, 7, "Config.Recording.KeepDays")
		expect.equal(LiveRecording.isExpired("20261130/index", today, k), false, "today")
		expect.equal(LiveRecording.isExpired("20261124/abc/1/1", today, k), false, "6 days ago is kept")
		expect.equal(LiveRecording.isExpired("20261123/abc/1/1", today, k), true, "7 days ago expires")
		expect.equal(LiveRecording.isExpired("20261123/index", today, k), true, "its index too")
		expect.equal(LiveRecording.isExpired("20251201/abc/1/1", today, k), true, "a year ago")
		expect.equal(LiveRecording.isExpired("20261201/abc/1/1", today, k), false, "future")
		expect.equal(LiveRecording.isExpired("settings_123", today, k), false, "someone else's key")
		expect.equal(LiveRecording.isExpired("20261123/abc/1/1", "garbage", k), false, "bad today")
		local days = LiveRecording.sweepDays(today, k, 3)
		expect.equal(
			table.concat(days, ","),
			"20261121,20261122,20261123",
			"sweep = the 3 days before the window"
		)
		for _, d in LiveRecording.sweepDays(today, k, R.SweepLookbackDays) do
			expect.equal(LiveRecording.isExpired(LiveRecording.indexKey(d), today, k), true, `sweep day {d}`)
		end
		expect.equal(#LiveRecording.sweepDays("nope", k, 3), 0, "bad today sweeps nothing")
	end)

	test(
		"T-120 track: encode / decode exact to the cm (+ whole degrees, ms), leave and return, states",
		function()
			local samples = match(80, 7)
			local ev = encodeTrack(samples)
			-- through the real line form, as the chunk stores it
			local back = LiveRecording.decodeTrack(MatchLog.decode(MatchLog.encode(ev)))
			expect.equal(#back, #samples, "sample count")
			for i, s in samples do
				local b = back[i]
				expect.equal(b.frame, s.frame, `frame {i}`)
				expect.equal(b.t, math.round(s.t * 1000) / 1000, `t {i}`)
				local n, m = 0, 0
				for id, a in s.actors do
					n += 1
					local d = b.actors[id]
					expect.truthy(d ~= nil, `{id} present at {i}`)
					expect.equal(math.round(d.x * 100), math.round(a.x * 100), `{id} x {i}`)
					expect.equal(math.round(d.y * 100), math.round(a.y * 100), `{id} y {i}`)
					expect.equal(math.round(d.z * 100), math.round(a.z * 100), `{id} z {i}`)
					expect.truthy(math.abs(d.x - a.x) <= 0.005 + 1e-9, `{id} x within half a cm`)
					expect.equal(d.yaw, math.round(a.yaw) % 360, `{id} yaw {i}`)
					expect.equal(d.state, a.state, `{id} state {i}`)
				end
				for _ in b.actors do
					m += 1
				end
				expect.equal(m, n, `no extra actors at {i}`)
			end
			expect.equal(back[25].actors.p7, nil, "p7 gone while away")
			expect.truthy(back[45].actors.p7 ~= nil, "p7 back")
		end
	)

	test("T-120 track: a still actor costs nothing after its first group; leave = one int", function()
		local still = { x = 1.234, y = 3, z = -4.5, yaw = 90, state = "Idle" }
		local tr = LiveRecording.newTrack(10)
		for k = 1, 5 do
			LiveRecording.addSample(tr, k, k / 10, { a = still })
		end
		LiveRecording.addSample(tr, 6, 0.6, {})
		local ev = LiveRecording.trackEvent(tr) :: { [string]: any }
		expect.equal(#ev.s[1], 2 + 6, "first row: frame, t, one absolute group")
		for k = 2, 5 do
			expect.equal(#ev.s[k], 2, `row {k}: unchanged, no group`)
		end
		expect.equal(#ev.s[6], 3, "leave row: frame, t, -slot")
		expect.equal(ev.s[6][3], -1, "-slot")
		expect.equal(LiveRecording.trackEvent(LiveRecording.newTrack(10)), nil, "empty track: no line")
	end)

	test("T-120 track: a 6v6 minute at 10 Hz in blocks stays far under one chunk", function()
		local samples = match(600, 11)
		local lines = {}
		local tr = LiveRecording.newTrack(R.TrackHz)
		for _, s in samples do
			LiveRecording.addSample(tr, s.frame, s.t, s.actors)
			if LiveRecording.trackSamples(tr) >= R.TrackBlockSamples then
				table.insert(lines, MatchLog.encode(LiveRecording.trackEvent(tr)))
				tr = LiveRecording.newTrack(R.TrackHz)
			end
		end
		expect.equal(#lines, 600 // R.TrackBlockSamples, "blocks")
		local total = 0
		for _, l in lines do
			total += #l
			expect.truthy(#l < R.ChunkBytes / 10, `one block {#l} bytes`)
		end
		expect.truthy(total < R.ChunkBytes / 4, `a minute of track = {total} bytes`)
		-- each block decodes alone
		local back = LiveRecording.decodeTrack(MatchLog.decode(lines[3]))
		expect.equal(back[1].frame, samples[201].frame, "block 3 starts at sample 201")
		expect.equal(
			math.round(back[1].actors.p1.x * 100),
			math.round(samples[201].actors.p1.x * 100),
			"absolute"
		)
	end)

	test("T-120 decodeTrack refuses malformed lines", function()
		expect.throws(function()
			LiveRecording.decodeTrack({ ev = "touch" })
		end, "not a track")
		expect.throws(function()
			LiveRecording.decodeTrack({ ev = "track", v = 1, ids = {}, states = {}, s = { { 1 } } })
		end, "short row")
		expect.throws(function()
			LiveRecording.decodeTrack({
				ev = "track",
				v = 1,
				ids = { "a" },
				states = {},
				s = { { 1, 2, 2, 0, 0, 0, 0, 0 } },
			})
		end, "unknown slot")
		expect.throws(function()
			LiveRecording.decodeTrack({
				ev = "track",
				v = 1,
				ids = { "a" },
				states = {},
				s = { { 1, 2, 1, 0, 0 } },
			})
		end, "cut group")
	end)

	test("T-120 storedBytes >= the real JSON string length (escapes, control bytes, UTF-8)", function()
		for _, s in
			{
				"",
				"plain",
				'{"ev":"touch","who":"a\\"b"}\n',
				"tab\tcr\rnl\nff\12bs\8",
				"ctl\1\2\31\127",
				"héllo ⚽",
				"a/b",
			}
		do
			local json = MatchLog.encode(s) -- MatchLog's string form: quotes, \" \\ \n \r \t, \u00XX for controls
			expect.truthy(LiveRecording.storedBytes(s) >= #json, `{#json} <= {LiveRecording.storedBytes(s)}`)
		end
		expect.equal(LiveRecording.storedBytes("abc"), 5, "plain text = + 2 quotes")
		expect.equal(LiveRecording.storedBytes('a"\n'), 3 + 2 + 2, "two escapes")
	end)

	test(
		"T-139 suspect 8: pack with caller sizes = the old pack, chunk sizes = storedBytes(chunk)",
		function()
			-- the pre-T-139 pack, verbatim (storedBytes of every piece, no sizes in or out): the reference
			local function oldPack(lines: { string }, lim: LiveRecording.PackLimits): ({ string }, number)
				local maxStored = lim.valueLimitBytes / lim.valueMargin
				local chunks: { string } = {}
				local parts: { string } = {}
				local bytes, stored = 0, 2
				local dropped = 0
				local function close()
					if #parts > 0 then
						table.insert(chunks, table.concat(parts))
						parts, bytes, stored = {}, 0, 2
					end
				end
				for _, line in lines do
					local piece = line .. "\n"
					local b = #piece
					local s = LiveRecording.storedBytes(piece) - 2
					if b > lim.chunkBytes or s + 2 > maxStored then
						dropped += 1
						continue
					end
					if bytes + b > lim.chunkBytes or stored + s > maxStored then
						close()
					end
					table.insert(parts, piece)
					bytes += b
					stored += s
				end
				close()
				return chunks, dropped
			end
			local alphabet = {
				"a",
				"b",
				" ",
				'"',
				"\\",
				"/",
				"\n",
				"\r",
				"\t",
				"\1",
				"\8",
				"\12",
				"\31",
				"\127",
				"é",
				"⚽",
				"{",
				":",
			}
			local rnd = lcg(139)
			local cases = 0
			for round = 1, 40 do
				local lines: { string } = {}
				for _ = 1, 20 + round * 3 do
					local parts = {}
					for _ = 1, math.floor(rnd() * 120) do
						table.insert(parts, alphabet[1 + math.floor(rnd() * #alphabet)])
					end
					table.insert(lines, table.concat(parts))
				end
				if round % 5 == 0 then
					table.insert(lines, round, string.rep('"', 400)) -- stored alone over the small cap: dropped
				end
				local lim = {
					chunkBytes = 200 + round * 25,
					valueLimitBytes = 500 + round * 40,
					valueMargin = 1 + (round % 3),
				}
				local sizes = {}
				for i, ln in lines do
					sizes[i] = LiveRecording.storedBytes(ln)
				end
				local refC, refD = oldPack(lines, lim)
				for arm = 1, 2 do
					local given: { number }? = if arm == 1 then sizes else nil
					local c, d, st = LiveRecording.pack(lines, lim, given)
					expect.equal(d, refD, `round {round} dropped`)
					expect.equal(#c, #refC, `round {round} chunk count`)
					expect.equal(#st, #c, `round {round} one size per chunk`)
					for i = 1, #refC do
						expect.equal(c[i], refC[i], `round {round} chunk {i} byte-identical`)
						expect.equal(st[i], LiveRecording.storedBytes(c[i]), `round {round} chunk {i} size`)
						cases += 1
					end
				end
			end
			expect.truthy(cases > 150, `{cases} chunks compared`)
			-- cap edges: a chunk that closes exactly at the stored limit, and one byte over
			local edge = { chunkBytes = 10000, valueLimitBytes = 2 + 2 * 12, valueMargin = 1 } -- room for two 12-stored pieces
			local ten = string.rep("x", 10) -- storedBytes 12
			local c, d, st = LiveRecording.pack({ ten, ten, ten }, edge)
			expect.equal(d, 0, "edge: none dropped")
			expect.equal(#c, 2, "edge: two pieces fill a chunk exactly, the third opens the next")
			expect.equal(st[1], 2 + 24, "edge: the full chunk's size = the limit")
			expect.equal(st[1], LiveRecording.storedBytes(c[1]), "edge: = storedBytes")
			local over = { chunkBytes = 10000, valueLimitBytes = 2 + 2 * 12 - 1, valueMargin = 1 }
			local c2 = LiveRecording.pack({ ten, ten }, over)
			local r2 = oldPack({ ten, ten }, over)
			expect.equal(#c2, #r2, "edge - 1: same split as the old pack")
			expect.equal(#c2, 2, "edge - 1: one per chunk")
		end
	)

	test("T-120 pack: chunks <= 1 MB, stored <= 4 MB / 2, order kept, an oversized line dropped", function()
		-- small limits so the row is fast; the defaults are checked against these rules below
		local small = { chunkBytes = 1000, valueLimitBytes = 2400, valueMargin = 2 }
		local lines = {}
		for i = 1, 300 do
			table.insert(
				lines,
				MatchLog.encode({ ev = "touch", frame = i, who = `p{i % 12}`, note = string.rep('"', i % 9) })
			)
		end
		table.insert(lines, 150, string.rep("x", 1200)) -- too big for any chunk
		local chunks, dropped = LiveRecording.pack(lines, small)
		expect.equal(dropped, 1, "one line dropped")
		expect.truthy(#chunks > 1, `{#chunks} chunks`)
		local kept = table.clone(lines)
		table.remove(kept, 150)
		expect.equal(table.concat(chunks), MatchLog.join(kept), "chunks concatenate to the log, in order")
		for i, c in chunks do
			expect.truthy(#c <= small.chunkBytes, `chunk {i} {#c} bytes`)
			expect.truthy(
				LiveRecording.storedBytes(c) <= small.valueLimitBytes / small.valueMargin,
				`chunk {i} stored`
			)
			expect.equal(string.sub(c, -1), "\n", `chunk {i} ends on a line`)
		end
		-- escape-heavy lines: the stored guard (not the byte guard) closes the chunks
		local quotes = {}
		for _ = 1, 50 do
			table.insert(quotes, string.rep('"', 60))
		end
		local qc = LiveRecording.pack(quotes, small)
		for i, c in qc do
			expect.truthy(#c < 700, `quote chunk {i} closed by the stored size ({#c} bytes)`)
			expect.truthy(LiveRecording.storedBytes(c) <= 1200, `quote chunk {i} stored`)
		end
		local none, d0 = LiveRecording.pack({}, small)
		expect.equal(#none, 0, "no lines, no chunk")
		expect.equal(d0, 0, "nothing dropped")
	end)

	test(
		"T-120 Config.Recording: the chunk size leaves the 2x margin under the DataStore value limit",
		function()
			expect.truthy(R.ChunkBytes <= 1000000, "<= 1 MB")
			expect.equal(R.ValueLimitBytes, 4 * 1024 * 1024, "4 MB")
			expect.truthy(R.ValueMargin >= 2, "2x margin")
			expect.equal(R.Live, true, "Live on")
			expect.equal(R.TrackHz, 10, "10 Hz")
			expect.truthy(R.CloseBudgetSeconds < 30, "under Roblox's 30 s BindToClose limit")
			local chunks = LiveRecording.pack({ string.rep("y", R.ChunkBytes - 1) }, limits())
			expect.equal(#chunks, 1, "a 1 MB line fits")
			expect.truthy(LiveRecording.storedBytes(chunks[1]) <= R.ValueLimitBytes / R.ValueMargin, "stored")
			local _, dropped = LiveRecording.pack({ string.rep("y", R.ChunkBytes) }, limits())
			expect.equal(dropped, 1, "a line over 1 MB (with its newline) is dropped")
		end
	)

	test("T-120 day index: merge per (job, match), garbage old value, oldest drop past the cap", function()
		local function e(job: string, match: number, chunks: number, start: number): LiveRecording.IndexEntry
			return {
				job = job,
				match = match,
				chunks = chunks,
				start = start,
				finish = start + chunks * 60,
				players = 2,
				marks = 0,
				ended = false,
			}
		end
		local idx = LiveRecording.indexUpdate(nil, e("j1", 1, 1, 100), 10)
		idx = LiveRecording.indexUpdate(idx, e("j1", 1, 2, 100), 10)
		local m = e("j1", 1, 2, 100)
		m.marks, m.players, m.ended = 1, 5, true
		idx = LiveRecording.indexUpdate(idx, m, 10)
		expect.equal(#idx.entries, 1, "one entry per match")
		local x = idx.entries[1]
		expect.equal(x.chunks, 2, "chunks")
		expect.equal(x.marks, 1, "marks")
		expect.equal(x.players, 5, "players")
		expect.equal(x.ended, true, "ended")
		-- a late, smaller write (an older chunk's retry) never shrinks the entry
		idx = LiveRecording.indexUpdate(idx, e("j1", 1, 1, 100), 10)
		expect.equal(idx.entries[1].chunks, 2, "chunks never shrink")
		expect.equal(idx.entries[1].ended, true, "ended stays")
		idx = LiveRecording.indexUpdate(idx, e("j2", 1, 1, 50), 10)
		expect.equal(idx.entries[1].job, "j2", "sorted by start")
		for _, old in { "garbage", 5, { entries = "x" }, { entries = { 1, { job = 3 } } } } do
			local fresh = LiveRecording.indexUpdate(old, e("j3", 2, 1, 7), 10)
			expect.equal(#fresh.entries, 1, `garbage {typeof(old)} replaced`)
		end
		local cap = nil
		for i = 1, 8 do
			cap = LiveRecording.indexUpdate(cap, e(`j{i}`, 1, 1, i), 5)
		end
		local c = cap :: LiveRecording.Index
		expect.equal(#c.entries, 5, "capped")
		expect.equal(c.entries[1].job, "j4", "the oldest dropped")
		expect.equal(c.v, 1, "version")
	end)

	test(
		"T-120 write queue: waits for budget, backs off 1..60 s, gives up after 6 tries, never reorders",
		function()
			local q = LiveRecording.newQueue(qlimits())
			LiveRecording.push(q, "chunk", "a", "A")
			LiveRecording.push(q, "index", "i", "I")
			expect.equal(LiveRecording.nextWrite(q, 0, 0), nil, "no budget: wait (never block)")
			local w = LiveRecording.nextWrite(q, 0, 1) :: LiveRecording.Write
			expect.equal(w.key, "a", "first in, first out")
			local waits = {}
			local now = 0
			for _ = 1, R.MaxWriteAttempts - 1 do
				expect.equal(LiveRecording.writeFailed(q, w, now), false, "still queued")
				table.insert(waits, w.retryAt - now)
				-- while `a` waits, `i` goes
				expect.equal(
					(LiveRecording.nextWrite(q, now, 1) :: LiveRecording.Write).key,
					"i",
					"the next write goes"
				)
				expect.equal(
					(LiveRecording.nextWrite(q, now, 1, true) :: LiveRecording.Write).key,
					"a",
					"closing: no wait"
				)
				now = w.retryAt
				expect.equal(
					(LiveRecording.nextWrite(q, now, 1) :: LiveRecording.Write).key,
					"a",
					"after its backoff"
				)
			end
			expect.equal(table.concat(waits, ","), "1,2,4,8,16", "doubling from 1 s")
			expect.equal(LiveRecording.writeFailed(q, w, now), true, "dropped on the 6th failure")
			expect.equal(LiveRecording.pending(q), 1, "only the index write left")
			local wi = LiveRecording.nextWrite(q, now, 5) :: LiveRecording.Write
			LiveRecording.writeDone(q, wi)
			expect.equal(LiveRecording.pending(q), 0, "done")
			-- the cap
			local q2 = LiveRecording.newQueue({
				maxPendingChunks = 3,
				retryMinSeconds = 1,
				retryMaxSeconds = 60,
				maxWriteAttempts = 99,
			})
			LiveRecording.push(q2, "index", "i1", 1)
			local droppedKeys = {}
			for i = 1, 5 do
				local d = LiveRecording.push(q2, "chunk", `c{i}`, i)
				if d then
					table.insert(droppedKeys, d.key)
				end
			end
			expect.equal(table.concat(droppedKeys, ","), "c1,c2", "the oldest chunks drop")
			expect.equal(LiveRecording.pending(q2), 4, "index + 3 chunks")
			expect.equal(
				(LiveRecording.nextWrite(q2, 0, 1) :: LiveRecording.Write).key,
				"i1",
				"the index write is kept"
			)
			-- the cap on the backoff
			local w2 = LiveRecording.nextWrite(q2, 0, 1) :: LiveRecording.Write
			for _ = 1, 10 do
				LiveRecording.writeFailed(q2, w2, 0)
			end
			expect.equal(w2.retryAt, 60, "backoff capped at 60 s")
		end
	)
end
