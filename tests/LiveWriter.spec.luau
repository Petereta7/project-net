--!strict
-- T-120 part C slice 2: LiveWriter (the live recording writer) against a fake DataStore: a whole match round trip
-- (chunks concatenate back to the exact log, the track line decodes, the day index), budget waits that never block,
-- backoff + give-up, the MaxPendingChunks cap, the index write coalescing, Bug! marks, BindToClose (closing ignores
-- the backoff, no sweep), a match over midnight, and the 7-day retention sweep (only expired keys, paged lists, only
-- while nothing waits to be written, one remove request of budget left for the game).
local Config = require("../src/shared/Config")
local LiveRecording = require("../src/shared/LiveRecording")
local LiveWriter = require("../src/shared/LiveWriter")
local LiveCloud = require("./LiveCloud")
local LiveReport = require("./LiveReport")
local MatchLog = require("../src/shared/MatchLog")
local expect = require("./expect")
local fs = require("@lune/fs")

local JOB = "8f1c2a7e-3b4d-4e5f-9a6b-1c2d3e4f5a6b"
local JOBPART = "8f1c2a7e3b4d4e5f9a6b1c2d3e4f5a6b"
local NOV30 = 1795996800 -- 2026-11-30 00:00 UTC

type Fake = {
	data: { [string]: any },
	budget: { [string]: number },
	clock: number,
	unix: number,
	failSet: number, -- the next N SetAsync calls fail
	failUpdate: number,
	failList: { [string]: boolean },
	failKey: { [string]: number }, -- R-124: SetAsync of this key fails N more times
	pageSize: number,
	logs: { string },
	calls: { string },
}

local function fake(): (Fake, LiveWriter.Deps)
	local f: Fake = {
		data = {},
		budget = { write = 100, update = 100, list = 100, remove = 100 },
		clock = 0,
		unix = NOV30 + 12 * 3600,
		failSet = 0,
		failUpdate = 0,
		failList = {},
		failKey = {},
		pageSize = 3,
		logs = {},
		calls = {},
	}
	local deps: LiveWriter.Deps = {
		now = function(): number
			return f.clock
		end,
		unix = function(): number
			return f.unix
		end,
		budget = function(kind: LiveWriter.RequestKind): number
			return f.budget[kind]
		end,
		set = function(key: string, value: string): (boolean, string?)
			table.insert(f.calls, `set {key}`)
			if f.failSet > 0 then
				f.failSet -= 1
				return false, "503"
			end
			if (f.failKey[key] or 0) > 0 then
				f.failKey[key] -= 1
				return false, "503"
			end
			f.data[key] = value
			return true, nil
		end,
		update = function(key: string, transform: (old: any) -> any): (boolean, string?)
			table.insert(f.calls, `update {key}`)
			if f.failUpdate > 0 then
				f.failUpdate -= 1
				return false, "503"
			end
			f.data[key] = transform(f.data[key])
			return true, nil
		end,
		listPage = function(prefix: string, cursor: any): (boolean, { string }?, any, string?)
			table.insert(f.calls, `list {prefix} {cursor or 0}`)
			if f.failList[prefix] then
				return false, nil, nil, "500"
			end
			local all = {}
			for k in f.data do
				if string.sub(k, 1, #prefix) == prefix then
					table.insert(all, k)
				end
			end
			table.sort(all)
			local from = (cursor or 0) :: number
			local page = {}
			for i = from + 1, math.min(#all, from + f.pageSize) do
				table.insert(page, all[i])
			end
			local nextCursor = if from + f.pageSize < #all then from + f.pageSize else nil
			return true, page, nextCursor, nil
		end,
		remove = function(key: string): (boolean, string?)
			table.insert(f.calls, `remove {key}`)
			f.data[key] = nil
			return true, nil
		end,
		log = function(msg: string)
			table.insert(f.logs, msg)
		end,
	}
	return f, deps
end

local function limits(overrides: { [string]: number }?): LiveWriter.Limits
	local R = Config.Recording
	local l: LiveWriter.Limits = {
		ChunkBytes = R.ChunkBytes,
		ValueLimitBytes = R.ValueLimitBytes,
		ValueMargin = R.ValueMargin,
		KeepDays = R.KeepDays,
		SweepLookbackDays = R.SweepLookbackDays,
		MaxPendingChunks = R.MaxPendingChunks,
		RetryMinSeconds = R.RetryMinSeconds,
		RetryMaxSeconds = R.RetryMaxSeconds,
		MaxWriteAttempts = R.MaxWriteAttempts,
		IndexMaxEntries = R.IndexMaxEntries,
		MaxBytesPerDay = R.MaxBytesPerDay,
		EventsStopFactor = R.EventsStopFactor,
		MarkTrackSeconds = R.MarkTrackSeconds,
	}
	for k, v in overrides or {} do
		(l :: any)[k] = v
	end
	return l
end

-- pump until nothing more happens (bounded)
local function drain(w: LiveWriter.Writer, closing: boolean?): number
	local n = 0
	while LiveWriter.pump(w, closing) do
		n += 1
		assert(n < 10000, "pump never settles")
	end
	return n
end

-- the stored chunks of (day, match) in chunk order, concatenated
local function stored(f: Fake, day: string, match: number): (string, number)
	local parts: { [number]: string } = {}
	local count = 0
	for k, v in f.data do
		local info = LiveRecording.parseKey(k)
		if info and not info.index and info.day == day and info.match == match then
			parts[info.chunk :: number] = v
			count += 1
		end
	end
	local out = {}
	for i = 1, count do
		expect.truthy(parts[i] ~= nil, `chunk {i} of match {match} present`)
		table.insert(out, parts[i])
	end
	return table.concat(out), count
end

local function indexEntry(f: Fake, day: string, match: number): LiveRecording.IndexEntry?
	local idx = f.data[LiveRecording.indexKey(day)]
	if idx == nil then
		return nil
	end
	for _, e in idx.entries do
		if e.job == JOBPART and e.match == match then
			return e
		end
	end
	return nil
end

local function header(): string
	return MatchLog.encode({ ev = "header", version = MatchLog.VERSION, sha = "live", teamSize = 6, fps = 0 })
end

local function event(i: number): string
	return MatchLog.encode({ ev = "decision", bot = -(i % 12) - 1, action = "move", frame = i, t = i / 60 })
end

local function countLogs(f: Fake, pattern: string): number
	local n = 0
	for _, l in f.logs do
		if string.find(l, pattern, 1, true) then
			n += 1
		end
	end
	return n
end

return function(test)
	test(
		"T-120 writer: a match round trip — chunks concatenate to the exact log, the track decodes, the index",
		function()
			local f, deps = fake()
			local w = LiveWriter.new(limits({ ChunkBytes = 4000 }), deps, JOB)
			local all = { header() }
			LiveWriter.begin(w, all[1])
			expect.equal(LiveWriter.current(w), 1, "match 1")
			local tr = LiveRecording.newTrack(10)
			for k = 1, 30 do
				LiveRecording.addSample(tr, k * 6, k / 10, {
					["-1"] = {
						x = k * 0.37,
						y = 3,
						z = -k * 0.11,
						yaw = k * 7,
						state = if k % 5 == 0 then "air" else nil,
					},
					["123"] = { x = 4, y = 3, z = 5, yaw = 90 },
					ball = { x = 0, y = 10 - k * 0.2, z = k * 0.5, yaw = 0 },
				})
			end
			for i = 1, 400 do
				local line = event(i)
				table.insert(all, line)
				LiveWriter.line(w, line)
				if i == 200 then
					local trackLine = MatchLog.encode(LiveRecording.trackEvent(tr) :: { [string]: any })
					table.insert(all, trackLine)
					LiveWriter.line(w, trackLine)
					LiveWriter.players(w, 3)
					LiveWriter.flush(w, false) -- the 60 s flush
					drain(w)
				end
			end
			LiveWriter.players(w, 2) -- fewer later: the index keeps the most
			LiveWriter.stop(w)
			expect.equal(LiveWriter.active(w), false, "stopped")
			drain(w)
			expect.equal(LiveWriter.pending(w), 0, "everything written")
			local text, count = stored(f, "20261130", 1)
			expect.equal(text, MatchLog.join(all), "the stored chunks are the exact log, in order")
			expect.truthy(count >= 3, `more than one chunk per flush at 4000 B ({count})`)
			for k, v in f.data do
				if type(v) == "string" then
					expect.truthy(#v <= 4000, `{k} <= ChunkBytes`)
					expect.truthy(#k <= LiveRecording.KEY_MAX, `{k} <= 50 chars`)
				end
			end
			-- the track line comes back from the stored text
			local found = false
			for _, line in MatchLog.split(text) do
				local ev = MatchLog.decode(line)
				if ev.ev == "track" then
					local samples = LiveRecording.decodeTrack(ev)
					expect.equal(#samples, 30, "30 samples")
					expect.near(
						samples[17].actors["-1"].x,
						math.round(17 * 0.37 * 100) / 100,
						1e-9,
						"cm exact"
					)
					expect.equal(samples[15].actors["-1"].state, "air", "state")
					found = true
				end
			end
			expect.truthy(found, "the track line is stored")
			local e = indexEntry(f, "20261130", 1) :: LiveRecording.IndexEntry
			expect.truthy(e ~= nil, "index entry")
			expect.equal(e.chunks, count, "index chunk count = stored chunks")
			expect.equal(e.ended, true, "ended")
			expect.equal(e.players, 3, "most players at once")
			expect.equal(e.start, NOV30 + 12 * 3600, "start")
			expect.equal(w.stats.dropped, 0, "nothing dropped")
		end
	)

	test(
		"T-120 writer: no budget = nothing written and nothing blocks; the index waits for read + write budget",
		function()
			local f, deps = fake()
			local w = LiveWriter.new(limits(), deps, JOB)
			f.budget.write, f.budget.update, f.budget.list, f.budget.remove = 0, 0, 0, 0
			LiveWriter.startSweep(w)
			LiveWriter.begin(w, header())
			for i = 1, 50 do
				LiveWriter.line(w, event(i))
			end
			LiveWriter.flush(w, false)
			expect.equal(LiveWriter.pump(w), false, "pump returns at once with no budget")
			expect.equal(#f.calls, 0, "no request made")
			expect.equal(LiveWriter.pending(w), 2, "chunk + index queued")
			f.budget.write = 5
			expect.equal(LiveWriter.pump(w), true, "the chunk goes with write budget")
			expect.equal(LiveWriter.pump(w), false, "the index waits for update budget")
			expect.equal(f.calls[1], "set 20261130/" .. JOBPART .. "/1/1", "chunk key")
			f.budget.update = 1
			drain(w)
			expect.equal(LiveWriter.pending(w), 0, "all written")
			expect.truthy(indexEntry(f, "20261130", 1) ~= nil, "index written")
			-- the sweep never ran: list budget 0
			for _, c in f.calls do
				expect.truthy(string.sub(c, 1, 4) ~= "list", "no list without list budget")
			end
		end
	)

	test(
		"T-120 writer: failed writes back off 1, 2, 4 s, then succeed; 6 failures drop the chunk with the log",
		function()
			local f, deps = fake()
			local w = LiveWriter.new(limits(), deps, JOB)
			LiveWriter.begin(w, header())
			LiveWriter.line(w, event(1))
			LiveWriter.flush(w, false)
			f.failSet = 3
			expect.equal(LiveWriter.pump(w), true, "try 1 (fails)")
			expect.equal(LiveWriter.pump(w), true, "the index is not held back by the chunk's backoff")
			expect.equal(LiveWriter.pump(w), false, "the chunk waits 1 s")
			f.clock = 0.99
			expect.equal(LiveWriter.pump(w), false, "still waiting at 0.99 s")
			f.clock = 1
			expect.equal(LiveWriter.pump(w), true, "try 2 at 1 s (fails)")
			f.clock = 2.99
			expect.equal(LiveWriter.pump(w), false, "waits 2 s")
			f.clock = 3
			expect.equal(LiveWriter.pump(w), true, "try 3 at 3 s (fails)")
			f.clock = 6.99
			expect.equal(LiveWriter.pump(w), false, "waits 4 s")
			f.clock = 7
			expect.equal(LiveWriter.pump(w), true, "try 4 succeeds")
			expect.equal(LiveWriter.pending(w), 0, "written")
			expect.truthy(f.data["20261130/" .. JOBPART .. "/1/1"] ~= nil, "chunk stored")
			expect.equal(w.stats.failures, 3, "3 failures counted")
			-- give-up
			LiveWriter.line(w, event(2))
			LiveWriter.flush(w, false)
			f.failSet = 99
			for _ = 1, 20 do
				f.clock += 61
				LiveWriter.pump(w)
			end
			expect.equal(
				countLogs(f, "[NET] recording dropped 20261130/" .. JOBPART .. "/1/2 after 6 failed writes"),
				1,
				"logged once"
			)
			expect.equal(w.stats.dropped, 1, "one dropped")
			expect.equal(LiveWriter.pending(w), 0, "nothing left")
		end
	)

	test("T-120 writer: past MaxPendingChunks the oldest chunk drops (logged), the index stays", function()
		local f, deps = fake()
		local w = LiveWriter.new(limits({ MaxPendingChunks = 4 }), deps, JOB)
		f.budget.write, f.budget.update = 0, 0
		LiveWriter.begin(w, header())
		for i = 1, 7 do
			LiveWriter.line(w, event(i))
			LiveWriter.flush(w, false) -- one chunk each
		end
		expect.equal(countLogs(f, "[NET] recording dropped chunk"), 3, "3 oldest chunks dropped")
		expect.equal(countLogs(f, "/1/1: more than 4 waiting"), 1, "chunk 1 is the first dropped")
		expect.equal(LiveWriter.pending(w), 5, "4 chunks + 1 index (coalesced)")
		f.budget.write, f.budget.update = 100, 100
		drain(w)
		local e = indexEntry(f, "20261130", 1) :: LiveRecording.IndexEntry
		expect.equal(e.chunks, 7, "the index counts every chunk made (the reader tolerates gaps)")
		expect.equal(e.dropped, 3, "R-124: and says 3 of them were dropped")
		expect.equal(f.data["20261130/" .. JOBPART .. "/1/3"], nil, "chunk 3 dropped")
		expect.truthy(f.data["20261130/" .. JOBPART .. "/1/4"] ~= nil, "chunk 4 kept")
	end)

	test("T-120 writer: queued index writes for one match coalesce into one UpdateAsync", function()
		local f, deps = fake()
		local w = LiveWriter.new(limits(), deps, JOB)
		f.budget.update = 0
		LiveWriter.begin(w, header())
		LiveWriter.players(w, 4)
		LiveWriter.players(w, 1) -- one before any write: the entry still says 4
		for i = 1, 5 do
			LiveWriter.line(w, event(i))
			LiveWriter.flush(w, false)
		end
		drain(w)
		f.budget.update = 100
		drain(w)
		local updates = 0
		for _, c in f.calls do
			if string.sub(c, 1, 6) == "update" then
				updates += 1
			end
		end
		expect.equal(updates, 1, "one index write for 5 flushes")
		expect.equal((indexEntry(f, "20261130", 1) :: LiveRecording.IndexEntry).chunks, 5, "the newest entry")
		expect.equal(
			(indexEntry(f, "20261130", 1) :: LiveRecording.IndexEntry).players,
			4,
			"most players at once"
		)
	end)

	test(
		"T-120 writer: a Bug! mark counts in the index and flushes at once; Begin ends the running match",
		function()
			local f, deps = fake()
			local w = LiveWriter.new(limits(), deps, JOB)
			LiveWriter.begin(w, header())
			LiveWriter.line(w, event(1))
			LiveWriter.line(w, MatchLog.encode({ ev = "mark", by = 42, frame = 9, t = 1 }))
			LiveWriter.mark(w, 1)
			drain(w)
			local text = stored(f, "20261130", 1)
			expect.truthy(string.find(text, '"ev":"mark"', 1, true) ~= nil, "the mark line is stored at once")
			local e = indexEntry(f, "20261130", 1) :: LiveRecording.IndexEntry
			expect.equal(e.marks, 1, "1 mark")
			expect.equal(e.ended, false, "still running")
			LiveWriter.line(w, event(2))
			LiveWriter.begin(w, header()) -- Bots mode restarted without a Stop
			drain(w)
			expect.equal(
				(indexEntry(f, "20261130", 1) :: LiveRecording.IndexEntry).ended,
				true,
				"match 1 ended"
			)
			expect.truthy(
				string.find(stored(f, "20261130", 1), event(2), 1, true) ~= nil,
				"match 1 got its last line"
			)
			expect.equal(LiveWriter.current(w), 2, "match 2 runs")
			LiveWriter.mark(LiveWriter.new(limits(), deps, JOB), 1) -- no match: nothing
			expect.equal(LiveWriter.pending(w), 0, "nothing queued")
		end
	)

	test(
		"T-120 writer: a match over midnight stays under its start day; lines too big are dropped and logged",
		function()
			local f, deps = fake()
			local w = LiveWriter.new(limits({ ChunkBytes = 300 }), deps, JOB)
			f.unix = NOV30 - 10 -- 2026-11-29 23:59:50
			LiveWriter.begin(w, header())
			f.unix = NOV30 + 50
			LiveWriter.line(w, event(1))
			LiveWriter.line(w, string.rep("x", 400)) -- alone over ChunkBytes
			LiveWriter.stop(w)
			drain(w)
			local text, count = stored(f, "20261129", 1)
			expect.truthy(count >= 1, "chunks under 20261129")
			expect.equal(text, MatchLog.join({ header(), event(1) }), "the big line is gone, the rest kept")
			local e = indexEntry(f, "20261129", 1) :: LiveRecording.IndexEntry
			expect.equal(e.finish, NOV30 + 50, "finish is the last write")
			expect.equal(f.data[LiveRecording.indexKey("20261130")], nil, "no index on the next day")
			expect.equal(countLogs(f, "[NET] recording dropped 1 line(s) too big"), 1, "logged")
		end
	)

	test(
		"T-120 writer: BindToClose — closing ignores the backoff, never sweeps; ended match flushed",
		function()
			local f, deps = fake()
			local w = LiveWriter.new(limits(), deps, JOB)
			f.data["20261101/x/1/1"] = "old"
			LiveWriter.startSweep(w)
			LiveWriter.begin(w, header())
			LiveWriter.line(w, event(1))
			LiveWriter.flush(w, false)
			f.failSet = 1
			LiveWriter.pump(w) -- fails, backs off 1 s
			LiveWriter.line(w, event(2))
			LiveWriter.stop(w)
			drain(w, true) -- clock never moves
			expect.equal(LiveWriter.pending(w), 0, "all written while closing, backoff ignored")
			expect.equal(
				stored(f, "20261130", 1),
				MatchLog.join({ header(), event(1), event(2) }),
				"the whole match"
			)
			expect.equal((indexEntry(f, "20261130", 1) :: LiveRecording.IndexEntry).ended, true, "ended")
			expect.equal(f.data["20261101/x/1/1"], "old", "no sweep while closing")
			for _, c in f.calls do
				expect.truthy(string.sub(c, 1, 4) ~= "list", "no list while closing")
			end
		end
	)

	test(
		"T-120 sweep: only keys > 7 days old go, paged, only while nothing waits, one remove of budget left",
		function()
			local f, deps = fake()
			local w = LiveWriter.new(limits(), deps, JOB)
			local today = LiveRecording.dayKey(f.unix) -- 20261130
			local n = LiveRecording.dayNumber(today) :: number
			local expected: { [string]: boolean } = {}
			for back = 0, 12 do
				local day = LiveRecording.dayFromNumber(n - back)
				for m = 1, 2 do
					for c = 1, 3 do
						local key = LiveRecording.chunkKey(day, JOB, m, c) :: string
						f.data[key] = "x"
						expected[key] = back < 7
					end
				end
				f.data[LiveRecording.indexKey(day)] = { v = 1, entries = {} }
				expected[LiveRecording.indexKey(day)] = back < 7
			end
			local tomorrow = LiveRecording.dayFromNumber(n + 1)
			f.data[tomorrow .. "/index"] = { v = 1, entries = {} }
			expected[tomorrow .. "/index"] = true
			-- a day 40 back is past the 30-day lookback: left (one sweep per start is bounded)
			local far = LiveRecording.dayFromNumber(n - 40) .. "/index"
			f.data[far] = {}
			expected[far] = true
			f.failList[LiveRecording.dayFromNumber(n - 9) .. "/"] = true -- a failed list skips that day
			expected[LiveRecording.dayFromNumber(n - 9) .. "/index"] = true
			for c = 1, 3 do
				for m = 1, 2 do
					expected[LiveRecording.chunkKey(LiveRecording.dayFromNumber(n - 9), JOB, m, c) :: string] =
						true
				end
			end
			LiveWriter.startSweep(w)
			-- a queued write holds the sweep back
			LiveWriter.begin(w, header())
			LiveWriter.line(w, event(1))
			LiveWriter.flush(w, false)
			f.budget.write, f.budget.update = 0, 0
			expect.equal(LiveWriter.pump(w), false, "no sweep while writes wait")
			expect.equal(#f.calls, 0, "no request")
			f.budget.write, f.budget.update = 100, 100
			-- removes need 2 budget (one left for the game)
			f.budget.remove = 1
			drain(w)
			local removes = 0
			for _, c in f.calls do
				if string.sub(c, 1, 6) == "remove" then
					removes += 1
				end
			end
			expect.equal(removes, 0, "no remove at budget 1")
			f.budget.remove = 100
			drain(w)
			expect.equal(LiveWriter.sweepDone(w), true, "sweep done")
			for key, keep in expected do
				if keep then
					expect.truthy(f.data[key] ~= nil, `{key} kept`)
				else
					expect.equal(f.data[key], nil, `{key} removed`)
				end
			end
			expect.truthy(f.data["20261130/" .. JOBPART .. "/1/1"] ~= nil, "today's new chunk kept")
			expect.equal(
				w.stats.removed,
				5 * 7,
				"35 keys removed (days 7, 8, 10, 11, 12: 6 chunks + the index each)"
			)
			expect.equal(
				countLogs(f, "list " .. LiveRecording.dayFromNumber(n - 9) .. "/ failed"),
				1,
				"list failure logged"
			)
			local pagedLists = 0
			for _, c in f.calls do
				if c == `list {LiveRecording.dayFromNumber(n - 8)}/ 3` then
					pagedLists += 1
				end
			end
			expect.equal(pagedLists, 1, "a 7-key day is listed in pages of 3")
			-- every sweep request after the drain is over: pump idles
			expect.equal(LiveWriter.pump(w), false, "idle")
		end
	)

	test(
		"T-120 RecorderService: DataStore calls only inside startLive, pumped from one task.spawn writer",
		function()
			local src = fs.readFile("src/server/Services/RecorderService.luau")
			local from = string.find(src, "\nlocal function startLive%(") :: number
			local to = string.find(src, "\nfunction RecorderService:Init%(") :: number
			expect.truthy(from ~= nil and to ~= nil and from < to, "startLive found")
			local calls = 0
			for pos in string.gmatch(src, "()[%w_]+Async%(") do
				calls += 1
				expect.truthy(pos > from and pos < to, `a DataStore call at byte {pos} outside startLive`)
			end
			expect.truthy(calls >= 5, `Set / Update / ListKeys / AdvanceToNextPage / Remove ({calls})`)
			local _, pumps = string.gsub(src, "LiveWriter%.pump%(", "")
			expect.equal(pumps, 1, "one pump call site")
			local spawnAt = string.find(src, "task%.spawn%(function%(%) %-%- the one writer") :: number
			local pumpAt = string.find(src, "LiveWriter%.pump%(") :: number
			expect.truthy(
				spawnAt ~= nil and pumpAt > spawnAt and pumpAt - spawnAt < 200,
				"the pump runs in the writer task"
			)
		end
	)
	-- R-123 / R-124 ---------------------------------------------------------------------------------------------------

	-- a deterministic synthetic match: 12 bots + the ball at 10 Hz, 70 % of the bots moving each sample (up to 16
	-- studs/s, the sprint), the ball always moving; one `track` line per 100 samples. Returns the lines with their
	-- spans (game s).
	local function synthTrack(
		fromT: number,
		seconds: number,
		seed0: number?
	): { { text: string, t0: number, t1: number } }
		local seed = seed0 or 12345
		local function rnd(): number
			seed = (seed * 1103515245 + 12345) % 2147483648
			return seed / 2147483648
		end
		local ids, pos = {}, {}
		for i = 1, 12 do
			local id = tostring(-i)
			table.insert(ids, id)
			pos[id] = { x = (i % 6) * 6 - 15, y = 3, z = if i <= 6 then -15 else 15, yaw = 0 }
		end
		table.insert(ids, "ball")
		pos.ball = { x = 0, y = 10, z = 0, yaw = 0 }
		local out = {}
		local tr = LiveRecording.newTrack(10)
		local n = math.round(seconds * 10)
		for k = 1, n do
			local actors = {}
			for _, id in ids do
				local p = pos[id]
				if id == "ball" or rnd() < 0.7 then
					p.x += (rnd() * 2 - 1) * 1.6
					p.z += (rnd() * 2 - 1) * 1.6
					p.yaw += math.floor((rnd() * 2 - 1) * 30)
					if id == "ball" then
						p.y += (rnd() * 2 - 1) * 2
					end
				end
				actors[id] = { x = p.x, y = p.y, z = p.z, yaw = p.yaw }
			end
			local t = fromT + (k - 1) / 10
			LiveRecording.addSample(tr, math.round(t * 60), t, actors)
			if LiveRecording.trackSamples(tr) >= 100 or k == n then
				local ev = LiveRecording.trackEvent(tr) :: { [string]: any }
				local t0, t1 = LiveRecording.trackSpan(tr)
				ev.frame, ev.t = math.round(t * 60), t
				table.insert(out, { text = MatchLog.encode(ev), t0 = t0, t1 = t1 })
				tr = LiveRecording.newTrack(10)
			end
		end
		return out
	end

	-- the stored track sample times of (day, match)
	local function storedTimes(f: Fake, day: string, match: number): { number }
		local times = {}
		for _, line in MatchLog.split((stored(f, day, match))) do
			local e = MatchLog.decode(line)
			if e.ev == "track" then
				for _, s in LiveRecording.decodeTrack(e) do
					table.insert(times, s.t)
				end
			end
		end
		table.sort(times)
		return times
	end

	local function countTrackLines(text: string): number
		local _, n = string.gsub(text, '"ev":"track"', "")
		return n
	end

	-- another server's entry already in the day index, holding `bytes`
	local function prefill(f: Fake, day: string, bytes: number)
		f.data[LiveRecording.indexKey(day)] = {
			v = 1,
			entries = {
				{
					job = "otherjob",
					match = 1,
					chunks = 9,
					start = NOV30,
					finish = NOV30 + 600,
					players = 1,
					marks = 0,
					ended = true,
					bytes = bytes,
				},
			},
		}
	end

	test(
		"R-123 (a): a synthetic 10-min match is 0.98 MB +- 20 %; the index's bytes = the stored (JSON-escaped) chunk sizes",
		function()
			local f, deps = fake()
			local w = LiveWriter.new(limits(), deps, JOB)
			LiveWriter.begin(w, header())
			local raw = 0
			for i, ln in synthTrack(0, 600) do
				raw += #ln.text + 1
				LiveWriter.track(w, ln.text, ln.t0, ln.t1)
				LiveWriter.line(w, event(i)) -- events have quotes: escaping adds bytes
				if i % 6 == 0 then
					LiveWriter.flush(w, false) -- the 60 s flush
					drain(w)
				end
			end
			LiveWriter.stop(w)
			drain(w)
			expect.truthy(
				raw >= 0.8 * 980000 and raw <= 1.2 * 980000,
				`10 min of track = {raw} B (R-123 measured 0.98 MB)`
			)
			local storedSum, rawSum = 0, 0
			for _, v in f.data do
				if type(v) == "string" then
					storedSum += LiveRecording.storedBytes(v)
					rawSum += #v
				end
			end
			local e = indexEntry(f, "20261130", 1) :: LiveRecording.IndexEntry
			expect.equal(e.bytes, storedSum, "bytes = what the DataStore stores (JSON string)")
			expect.truthy(storedSum > rawSum, "escaping counted (the mutation that counts #text fails here)")
			expect.equal(LiveWriter.dayBytes(w, "20261130"), storedSum, "the day total the writer saw")
			expect.equal(e.capped, false, "far under the cap")
		end
	)

	test(
		"T-139 suspect 8: a flush scans no line again (storedBytes once per line, at add); bytes = stored sizes, capped day too",
		function()
			local realStored = LiveRecording.storedBytes
			local calls = 0
			local inFlush = false
			LiveRecording.storedBytes = function(text: string): number
				if inFlush then
					calls += 1
				end
				return realStored(text)
			end
			local ok, err = pcall(function()
				for _, start in { 0, Config.Recording.MaxBytesPerDay - 60000 } do
					local f, deps = fake()
					if start > 0 then
						prefill(f, "20261130", start) -- the cap turns on mid-match: choose's two sums + held lines
					end
					local w = LiveWriter.new(limits(), deps, JOB)
					LiveWriter.begin(w, header())
					drain(w)
					local adds = 0
					for i, ln in synthTrack(0, 180) do
						LiveWriter.track(w, ln.text, ln.t0, ln.t1)
						LiveWriter.line(w, event(i))
						adds += 2
						if i == 9 then
							LiveWriter.mark(w, ln.t1) -- held track goes back through choose
						end
						if i % 6 == 0 then
							inFlush = true
							LiveWriter.flush(w, false)
							inFlush = false
							drain(w)
						end
					end
					inFlush = true
					LiveWriter.stop(w)
					inFlush = false
					drain(w)
					expect.equal(calls, 0, `start {start}: no storedBytes call inside flush`)
					local storedSum = 0
					for _, v in f.data do
						if type(v) == "string" then
							storedSum += realStored(v)
						end
					end
					local e = indexEntry(f, "20261130", 1) :: LiveRecording.IndexEntry
					expect.equal(e.bytes, storedSum, `start {start}: index bytes = the stored chunk sizes`)
					expect.equal(e.capped, start > 0, `start {start}: capped as expected`)
					expect.truthy(adds > 0, "lines added")
				end
			end)
			LiveRecording.storedBytes = realStored
			if not ok then
				error(err, 0)
			end
		end
	)

	test(
		"R-123 (b): an index at MaxBytesPerDay - 1 KB → the next flush keeps events, no track, logs once, capped",
		function()
			local f, deps = fake()
			local cap = Config.Recording.MaxBytesPerDay
			prefill(f, "20261130", cap - 1000)
			local w = LiveWriter.new(limits(), deps, JOB)
			LiveWriter.begin(w, header())
			drain(w) -- the begin index write learns the day total
			expect.equal(LiveWriter.dayBytes(w, "20261130"), cap - 1000, "the day total from the transform")
			local lines = synthTrack(0, 60)
			for i, ln in lines do
				LiveWriter.track(w, ln.text, ln.t0, ln.t1)
				LiveWriter.line(w, event(i))
			end
			LiveWriter.flush(w, false)
			drain(w)
			local more = synthTrack(60, 60, 777)
			for i, ln in more do
				LiveWriter.track(w, ln.text, ln.t0, ln.t1)
				LiveWriter.line(w, event(100 + i))
			end
			LiveWriter.flush(w, false)
			drain(w)
			local text = stored(f, "20261130", 1)
			expect.equal(countTrackLines(text), 0, "no track line written over the cap")
			for i = 1, #lines do
				expect.truthy(string.find(text, event(i), 1, true) ~= nil, `event {i} kept`)
			end
			expect.truthy(string.find(text, event(101), 1, true) ~= nil, "later events kept")
			expect.equal(countLogs(f, "[NET] recording: day cap reached ("), 1, "logged once")
			local e = indexEntry(f, "20261130", 1) :: LiveRecording.IndexEntry
			expect.equal(e.capped, true, "index entry capped")
			expect.equal(e.stopped, false, "events alone are under 1.25 x the cap")
			expect.equal(e.dropped, 0, "cap skips are not drops")
		end
	)

	test(
		"R-123: events alone at 1.25 x the cap stop the chunks; the mark event and the index still go",
		function()
			local f, deps = fake()
			local cap = Config.Recording.MaxBytesPerDay
			prefill(f, "20261130", math.ceil(cap * Config.Recording.EventsStopFactor))
			local w = LiveWriter.new(limits(), deps, JOB)
			LiveWriter.begin(w, header())
			drain(w)
			LiveWriter.line(w, event(1))
			local markLine = MatchLog.encode({ ev = "mark", by = 42, frame = 9, t = 5 })
			LiveWriter.line(w, markLine, true)
			LiveWriter.mark(w, 5)
			drain(w)
			LiveWriter.line(w, event(2))
			LiveWriter.stop(w)
			drain(w)
			local text = stored(f, "20261130", 1)
			expect.equal(text, markLine .. "\n", "only the mark event")
			local e = indexEntry(f, "20261130", 1) :: LiveRecording.IndexEntry
			expect.equal(e.stopped, true, "stopped")
			expect.equal(e.capped, true, "capped")
			expect.equal(e.ended, true, "the index still says the match ended")
			expect.equal(countLogs(f, "chunks off"), 1, "logged once")
		end
	)

	test("R-123 (c): a Bug! mark over the cap gets +- MarkTrackSeconds of track, and no more", function()
		local f, deps = fake()
		prefill(f, "20261130", Config.Recording.MaxBytesPerDay)
		local w = LiveWriter.new(limits(), deps, JOB)
		LiveWriter.begin(w, header())
		drain(w)
		local lines = synthTrack(0, 120) -- 12 lines of 10 s
		local MARK = 35.05
		local S = Config.Recording.MarkTrackSeconds
		for i = 1, 4 do -- 0 .. 40 s, flushed while capped: held, not written
			LiveWriter.track(w, lines[i].text, lines[i].t0, lines[i].t1)
		end
		LiveWriter.flush(w, false)
		drain(w)
		expect.equal(countTrackLines(stored(f, "20261130", 1)), 0, "capped: no track yet")
		LiveWriter.line(w, MatchLog.encode({ ev = "mark", by = 42, frame = 2103, t = MARK }), true)
		LiveWriter.mark(w, MARK)
		for i = 5, 12 do -- 40 .. 120 s
			LiveWriter.track(w, lines[i].text, lines[i].t0, lines[i].t1)
			LiveWriter.flush(w, false)
		end
		LiveWriter.stop(w)
		drain(w)
		local times = storedTimes(f, "20261130", 1)
		local inWin = 0
		for k = 0, 2 * S * 10 do
			local t = MARK - S + k / 10
			for _, x in times do
				if math.abs(x - t) < 0.051 then
					inWin += 1
					break
				end
			end
		end
		expect.equal(inWin, 2 * S * 10 + 1, "every 0.1 s sample within +- 10 s of the mark is stored")
		expect.truthy(times[1] >= MARK - S - 10, `nothing older than one line before (first {times[1]})`)
		expect.truthy(times[#times] <= MARK + S + 10, `nothing past one line after (last {times[#times]})`)
		expect.truthy(#times <= 400, `a mark costs <= 4 lines of track ({#times} samples)`)
	end)

	test(
		"R-123 (d): the day total is per UTC day — a match on the next day starts at 0 and writes track",
		function()
			local f, deps = fake()
			prefill(f, "20261130", Config.Recording.MaxBytesPerDay)
			local w = LiveWriter.new(limits(), deps, JOB)
			LiveWriter.begin(w, header())
			drain(w)
			for _, ln in synthTrack(0, 20) do
				LiveWriter.track(w, ln.text, ln.t0, ln.t1)
			end
			LiveWriter.flush(w, false)
			drain(w)
			expect.equal(
				(indexEntry(f, "20261130", 1) :: LiveRecording.IndexEntry).capped,
				true,
				"day 1 capped"
			)
			f.unix += 86400 -- 2026-12-01
			LiveWriter.begin(w, header())
			drain(w)
			expect.equal(LiveWriter.dayBytes(w, "20261201"), 0, "the new day's total starts at 0")
			for _, ln in synthTrack(0, 20) do
				LiveWriter.track(w, ln.text, ln.t0, ln.t1)
			end
			LiveWriter.flush(w, false)
			drain(w)
			expect.equal(countTrackLines(stored(f, "20261201", 2)), 2, "track written on the new day")
			local e = indexEntry(f, "20261201", 2) :: LiveRecording.IndexEntry
			expect.equal(e.capped, false, "not capped")
			expect.truthy(LiveWriter.dayBytes(w, "20261201") > 0, "the new day's total grows")
		end
	)

	test(
		"R-124: a chunk failing 6 times → index chunks 3, dropped 1; the fetch side decodes 1 and 3 with one gap",
		function()
			local f, deps = fake()
			local w = LiveWriter.new(limits(), deps, JOB)
			LiveWriter.begin(w, header())
			f.failKey["20261130/" .. JOBPART .. "/1/2"] = 6
			for i = 1, 3 do
				LiveWriter.line(w, event(i))
				LiveWriter.flush(w, false) -- one chunk each
			end
			LiveWriter.stop(w)
			for _ = 1, 30 do
				f.clock += 61
				drain(w)
			end
			expect.equal(LiveWriter.pending(w), 0, "settled")
			local e = indexEntry(f, "20261130", 1) :: LiveRecording.IndexEntry
			expect.equal(e.chunks, 3, "chunks = the highest chunk number")
			expect.equal(e.dropped, 1, "one chunk dropped")
			-- the slice-3 fetch: list the match's keys, decode what exists, the gap is a missing chunk, not an error
			local keys = {}
			for k in f.data do
				table.insert(keys, k)
			end
			local groups = LiveCloud.group(keys)
			expect.equal(#groups, 1, "one match listed")
			local g = groups[1]
			expect.equal(table.concat(g.chunks, ","), "1,3", "chunks 1 and 3 listed")
			local texts = {}
			for _, c in g.chunks do
				texts[c] = f.data[g.keys[c]]
			end
			local text = LiveCloud.assemble(g, texts) :: string
			expect.equal(text, MatchLog.join({ header(), event(1), event(3) }), "chunks 1 + 3 decode")
			expect.equal(table.concat(LiveCloud.missing(g, e.chunks), ","), "2", "one gap: chunk 2")
			local report =
				LiveReport.markdown({ LiveReport.analyse("m", text, { missing = { 2 }, entry = e }) })
			local _, gaps = string.gsub(report, "chunks missing:%*%* 2 ", "")
			expect.equal(gaps, 1, "the report prints the gap once")
			expect.truthy(
				string.find(report, "server dropped 1 chunk", 1, true) ~= nil,
				"and the server's count"
			)
			local capped =
				LiveReport.markdown({ LiveReport.analyse("m", text, { entry = { capped = true } }) })
			expect.truthy(
				string.find(capped, "day cap reached: track off", 1, true) ~= nil,
				"a capped match says so"
			)
		end
	)
end
