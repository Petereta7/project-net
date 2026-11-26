--!strict
-- T-086 step 2: ReplayService's pure core. ReplayStore (validators, rate limit, fetch refusals, eviction alone and with a
-- transfer in flight, template refcounts, pacing, serve hold) and ReplayRecorder (present / attr / tail / truncation),
-- plus the Studio-free run: fake actors recorded through ReplayRecorder, stored, listed, fetched chunk by chunk at the
-- configured pace and joined byte-equal.

local Config = require("../src/shared/Config")
local ReplayRecorder = require("../src/shared/ReplayRecorder")
local ReplayStore = require("../src/shared/ReplayStore")
local ReplayTrack = require("../src/shared/ReplayTrack")
local expect = require("./expect")

local NAN = 0 / 0

local function deepEqual(actual: { any }, expected: { any }, message: string?)
	local a: { string } = {}
	for _, v in actual do
		table.insert(a, tostring(v))
	end
	local e: { string } = {}
	for _, v in expected do
		table.insert(e, tostring(v))
	end
	expect.equal(table.concat(a, ", "), table.concat(e, ", "), message)
end

local function limits(over: { [string]: number }?): ReplayStore.Limits
	local l: ReplayStore.Limits = {
		maxRounds = Config.Replay.MaxRounds,
		maxBytes = Config.Replay.MaxBytes,
		chunkBytes = Config.Replay.ChunkBytes,
		sendBytesPerSecond = Config.Replay.SendBytesPerSecond,
		requestsPerSecond = Config.Replay.RequestsPerSecond,
	}
	for k, v in over or {} do
		(l :: any)[k] = v
	end
	return l
end

local function fakeRound(id: number, size: number): (ReplayTrack.Header, buffer)
	local b = buffer.create(size)
	for i = 0, size - 1 do
		buffer.writeu8(b, i, (i * 7 + id) % 256)
	end
	return { roundId = id, mode = "Bots6", scoreBefore = { A = 0, B = 0 }, actors = {} }, b
end

local function sameBuffer(a: buffer, b: buffer): boolean
	return buffer.len(a) == buffer.len(b) and buffer.tostring(a) == buffer.tostring(b)
end

-- Pumps at 60 Hz until `key`'s transfer ends; returns every chunk sent and the real time each went out.
local function drain(
	store: ReplayStore.Store,
	key: any,
	maxSeconds: number
): ({ ReplayStore.Send }, { number })
	local sends: { ReplayStore.Send } = {}
	local times: { number } = {}
	local t = 0
	local first = true
	while (store:busy(key) or first) and t <= maxSeconds do
		local out = store:pump(if first then 0 else 1 / 60)
		first = false
		for _, s in out do
			if s.key == key then
				table.insert(sends, s)
				table.insert(times, t)
			end
		end
		t += 1 / 60
	end
	return sends, times
end

local function fakeActors(n: number): { ReplayTrack.Actor }
	local out: { ReplayTrack.Actor } = {}
	for i = 1, n do
		local key = if i == 1 then "p1001" else `bot{i}`
		table.insert(out, {
			key = key,
			name = key,
			team = if i % 2 == 0 then "B" else "A",
			isBot = i ~= 1,
			rigTemplate = key,
		})
	end
	return out
end

return function(test)
	test(
		"T-086 ReplayFetch / ReplayState validators: malformed payloads are ignored, never an error",
		function()
			local badFetch: { any } = {
				nil,
				"1",
				7,
				true,
				{},
				{ roundId = "3" },
				{ roundId = NAN },
				{ roundId = math.huge },
				{ roundId = -math.huge },
				{ roundId = -1 },
				{ roundId = 1.5 },
				{ roundId = 1e300 },
				{ roundId = true },
				{ roundId = Vector3.new(1, 2, 3) },
				{ roundId = { 1 } },
				{ 3 },
			}
			for i = 1, 16 do
				local v = badFetch[i]
				expect.equal(ReplayStore.validFetch(v), nil, `fetch row {i}`)
			end
			expect.equal(ReplayStore.validFetch({ roundId = 0 }), 0)
			expect.equal(ReplayStore.validFetch({ roundId = 42, extra = "x" }), 42) -- extra fields: ignored
			local badState: { any } =
				{ nil, "open", 1, {}, { open = 1 }, { open = "true" }, { open = NAN }, { true } }
			for i = 1, 8 do
				expect.equal(ReplayStore.validState(badState[i]), nil, `state row {i}`)
			end
			expect.equal(ReplayStore.validState({ open = true }), true)
			expect.equal(ReplayStore.validState({ open = false, extra = 1 }), false)
		end
	)

	test(
		"T-086 rate limit: a flood gets RequestsPerSecond through, then one per 1 / rate s; NaN time doesn't crash",
		function()
			local store = ReplayStore.new(limits())
			local rate = Config.Replay.RequestsPerSecond
			local ok = 0
			for _ = 1, 100 do
				if store:allow("p", 10) then
					ok += 1
				end
			end
			expect.equal(ok, rate)
			expect.equal(store:allow("p", 10 + 0.9 / rate), false)
			expect.equal(store:allow("p", 10 + 1.01 / rate), true)
			expect.equal(store:allow("other", 10), true) -- per player
			expect.equal(store:allow("q", NAN), true)
			expect.equal(store:allow("q", NAN), true) -- (burst of `rate` = 2)
			expect.equal(store:allow("q", NAN), false)
			expect.equal(store:allow("q", -5), false) -- time going backwards refills nothing
			store:forget("p")
			expect.equal(store:allow("p", 10), true) -- a fresh bucket after leaving
		end
	)

	test("T-086 fetch: unknown round and a second fetch in flight are refused", function()
		local store = ReplayStore.new(limits())
		local h, b = fakeRound(1, 1000)
		store:add(h, b, {})
		expect.equal(store:fetch("p", 2), "unknown")
		expect.equal(store:fetch("p", 1), nil)
		expect.equal(store:fetch("p", 1), "busy")
		expect.equal(store:fetch("other", 1), nil) -- another player may fetch the same round
		store:cancel("p")
		expect.equal(store:busy("p"), false)
		expect.equal(store:fetch("p", 1), nil)
	end)

	test(
		"T-086 eviction: MaxRounds and MaxBytes, oldest first; templates freed when no stored round uses them",
		function()
			local store = ReplayStore.new(limits({ maxRounds = 3, maxBytes = 10000 }))
			local freedAll: { string } = {}
			for id = 1, 5 do
				local h, b = fakeRound(id, 1000)
				local templates = if id <= 2 then { "bot1", `only{id}` } else { "bot1" }
				local evicted, freed = store:add(h, b, templates)
				for _, f in freed do
					table.insert(freedAll, f)
				end
				if id == 4 then
					deepEqual(evicted, { 1 })
					deepEqual(freed, { "only1" })
				elseif id == 5 then
					deepEqual(evicted, { 2 })
					deepEqual(freed, { "only2" })
				end
			end
			expect.equal(#store.rounds, 3)
			expect.equal(store.rounds[1].roundId, 3)
			expect.equal(store:usesTemplate("bot1"), true)
			expect.equal(store:usesTemplate("only1"), false)
			-- byte cap: a 9 000-byte round pushes out the oldest until it fits (3 × 1 000 + 9 000 > 10 000; 1 000 + 9 000 fits)
			local h, b = fakeRound(6, 9000)
			local evicted = store:add(h, b, {})
			deepEqual(evicted, { 3, 4 })
			expect.equal(store.totalBytes, 10000)
			local headers = store:list()
			expect.equal(#headers, 2)
			expect.equal(headers[1].roundId, 5)
			expect.equal(headers[2].roundId, 6)
		end
	)

	test(
		"T-086 eviction with a transfer in flight: the round being sent stays until its transfer ends",
		function()
			local store = ReplayStore.new(limits({ maxRounds = 1 }))
			local h1, b1 = fakeRound(1, 100000)
			store:add(h1, b1, { "rigA" })
			expect.equal(store:fetch("p", 1), nil)
			local h2, b2 = fakeRound(2, 1000)
			local evicted = store:add(h2, b2, { "rigB" })
			-- over the cap (2 > 1), but round 1 is being sent and round 2 is the newest: both stay for now
			deepEqual(evicted, {})
			expect.equal(store:get(1) ~= nil and store:get(2) ~= nil, true)
			local h3, b3 = fakeRound(3, 1000)
			evicted = store:add(h3, b3, {})
			deepEqual(evicted, { 2 }) -- the oldest one not being sent
			expect.equal(store:usesTemplate("rigB"), false)
			expect.equal(store:usesTemplate("rigA"), true)
			local sends = drain(store, "p", 30)
			expect.equal(#sends, math.ceil(100000 / Config.Replay.ChunkBytes))
			-- transfer over → eviction runs again: round 1 goes, its template is freed
			expect.equal(store:get(1), nil)
			expect.equal(store:usesTemplate("rigA"), false)
			expect.equal(#store.rounds, 1)
			expect.equal(store.totalBytes, 1000)
			-- a cancelled transfer releases the round the same way
			local h5, b5 = fakeRound(5, 50000)
			store:add(h5, b5, {})
			expect.equal(store:fetch("q", 5), nil)
			local h6, b6 = fakeRound(6, 1000)
			store:add(h6, b6, {})
			expect.equal(store:get(5) ~= nil, true)
			evicted = store:cancel("q")
			deepEqual(evicted, { 5 })
			-- and so does the player leaving
			expect.equal(store:fetch("r", 6), nil)
			local h7, b7 = fakeRound(7, 1000)
			store:add(h7, b7, {})
			expect.equal(store:get(6) ~= nil, true)
			evicted = store:forget("r")
			deepEqual(evicted, { 6 })
		end
	)

	test(
		"T-086 pacing: chunks in index order at SendBytesPerSecond, the first at once, joined byte-equal",
		function()
			local store = ReplayStore.new(limits())
			local h, b = fakeRound(9, 100000)
			store:add(h, b, {})
			expect.equal(store:fetch("p", 9), nil)
			local sends, times = drain(store, "p", 30)
			local chunkBytes = Config.Replay.ChunkBytes
			local rate = Config.Replay.SendBytesPerSecond
			expect.equal(#sends, math.ceil(100000 / chunkBytes))
			expect.equal(times[1], 0)
			for i, s in sends do
				expect.equal(s.index, i)
				expect.equal(s.roundId, 9)
				if i >= 2 then
					-- each next chunk waits for its bytes at the rate (±1 frame)
					local wait = buffer.len(s.data) / rate
					expect.near(times[i] - times[i - 1], wait, 1 / 60 + 1e-9)
				end
			end
			local chunks: { ReplayTrack.Chunk } = {}
			for _, s in sends do
				table.insert(chunks, { index = s.index, count = s.count, data = s.data })
			end
			expect.equal(sameBuffer(ReplayTrack.join(chunks), b), true)
			-- total time ≈ (bytes − first chunk) / rate
			expect.near(times[#times], (100000 - chunkBytes) / rate, 2 / 60)
			-- a long hitch doesn't burst: credit is capped at two chunks
			expect.equal(store:fetch("p", 9), nil)
			local burst = store:pump(10)
			expect.equal(#burst, 2)
			expect.equal(#store:pump(NAN), 0) -- NaN dt: no credit, no crash
		end
	)

	test("T-086 serve hold: only while every player (at least one) is in a replay", function()
		expect.equal(ReplayStore.holdServe({}), false)
		expect.equal(ReplayStore.holdServe({ true }), true)
		expect.equal(ReplayStore.holdServe({ true, false }), false)
		expect.equal(ReplayStore.holdServe({ true, true }), true)
		expect.equal(ReplayStore.holdServe({ false }), false)
	end)

	test(
		"T-086 ReplayRecorder: present / despawn, attribute dedupe, unrecordable values, tail, point result",
		function()
			local actors = fakeActors(3)
			local r = ReplayRecorder.new({
				roundId = 4,
				mode = "Bots3",
				scoreBefore = { A = 2, B = 1 },
				actors = actors,
				maxSeconds = 120,
				tailSeconds = 1.5,
			})
			r:attr(1, "holder", "NetBlocking", false)
			r:attr(1, "holder", "NetBlocking", false) -- same value: not written
			r:attr(2, "character", "NetPose", "Ready")
			expect.equal(r:attr(2, "character", "NetColor", Color3.new(1, 0, 0)), false) -- not recordable
			expect.equal(r.skipped, 1)
			expect.equal(r:attr(9, "holder", "NetX", 1), false) -- no such actor
			local function cf(x: number): CFrame
				return CFrame.new(x, 3, 0)
			end
			for k = 1, 120 do
				local samples: { [number]: ReplayTrack.Sample? } = {
					[1] = { cf = cf(k * 0.1) },
					[2] = if k <= 60 then { cf = cf(-k * 0.1), airborne = k > 30 } else nil, -- bot 2 despawns at 61
					[3] = if k >= 10 then { cf = cf(5) } else nil, -- bot 3 appears at 10
				}
				r:frame(k / 60, k / 60, samples, Vector3.new(0, 10, 0))
				if k == 30 then
					r:attr(1, "holder", "NetBlocking", true)
					r:event({ kind = "touch", actor = 1, name = "Receive", value = Vector3.new(1, 2, 3) })
				end
				if k == 90 then
					r:landed(k / 60, "In")
				end
			end
			expect.equal(r:due(90 / 60 + 1.49), false)
			expect.equal(r:due(90 / 60 + 1.5), true)
			r:result({ scoreAfter = { A = 3, B = 1 }, winner = "A", ending = "kill" })
			local data, header = r:finish()
			expect.equal(header.ending, "kill") -- the point's reason beats the landing's "In"
			expect.equal(header.winner, "A")
			expect.equal(header.scoreAfter and header.scoreAfter.A, 3)
			local track = ReplayTrack.read(data)
			local present: { string } = {}
			local attrs: { string } = {}
			for _, ev in track.events do
				if ev.kind == "present" then
					table.insert(present, `{ev.actor}:{ev.value}@{ev.k}`)
				elseif ev.kind == "attr" then
					table.insert(attrs, `{ev.actor}:{ev.name}={ev.value}({ev.data})@{ev.k}`)
				end
			end
			deepEqual(present, { "1:true@1", "2:true@1", "3:true@10", "2:false@61" })
			deepEqual(attrs, {
				"1:NetBlocking=false(holder)@1",
				"2:NetPose=Ready(character)@1",
				"1:NetBlocking=true(holder)@30",
			})
			expect.equal(track:sample(2, 61), nil)
			expect.equal(track:sample(2, 40) and track:sample(2, 40).airborne, true)
			deepEqual(track:touchFrames(), { 30 })
			deepEqual(r:templates(), { "p1001", "bot2", "bot3" })
		end
	)

	test("T-086 ReplayRecorder: a round past MaxRoundSeconds is due (truncated) without a landing", function()
		local r = ReplayRecorder.new({
			roundId = 1,
			mode = "Serve",
			scoreBefore = { A = 0, B = 0 },
			actors = fakeActors(1),
			maxSeconds = 2,
			tailSeconds = 1.5,
		})
		local k = 0
		while not r:due(k / 60) and k < 1000 do
			k += 1
			r:frame(k / 60, k / 60, { [1] = { cf = CFrame.new() } }, nil)
		end
		expect.equal(k < 1000, true)
		local _, header = r:finish({ ending = "cut" })
		expect.equal(header.truncated, true)
		expect.equal(header.ending, "cut")
		expect.near(header.duration :: number, 2, 1 / 60 + 1e-9)
	end)

	test(
		"T-086 Studio-free service run: fake actors recorded, listed, fetched at the pace, joined byte-equal",
		function()
			local store = ReplayStore.new(limits())
			-- 12 actors (you + 11 bots), a 6 s rally + the tail, one bot despawns mid-round, a freeze in the middle
			local actors = fakeActors(12)
			local r = ReplayRecorder.new({
				roundId = 1,
				mode = "Bots6",
				scoreBefore = { A = 0, B = 0 },
				actors = actors,
				maxSeconds = Config.Replay.MaxRoundSeconds,
				tailSeconds = Config.Replay.TailSeconds,
			})
			r:event({
				kind = "trajectory",
				data = ReplayTrack.encodeData({ p0 = Vector3.new(-30, 8, 0), t0 = 0 }),
			})
			local g = 0
			local k = 0
			local real = 0
			while not r:due(real) do
				k += 1
				real = k / 60
				local frozen = k > 120 and k <= 240 -- a 2 s Stillpoint freeze: game time stands still
				if not frozen then
					g += 1 / 60
				end
				local samples: { [number]: ReplayTrack.Sample? } = {}
				for i = 1, 12 do
					if not (i == 7 and k > 200) then
						samples[i] =
							{ cf = CFrame.new(i * 3 - 18, 3 + math.sin(g * 3 + i), g), airborne = i % 3 == 0 }
					end
				end
				r:frame(real, g, samples, Vector3.new(g, 10, 0))
				if k == 121 then
					r:event({
						kind = "freeze",
						actor = 3,
						data = ReplayTrack.encodeData({ active = true, hitterId = -3 }),
					})
				elseif k == 240 then
					r:event({
						kind = "unfreeze",
						actor = 3,
						data = ReplayTrack.encodeData({ active = false }),
					})
				elseif k == 360 then
					r:landed(real, "In")
					r:result({ scoreAfter = { A = 1, B = 0 }, winner = "A", ending = "kill" })
				end
				expect.equal(k < 10000, true)
			end
			local templates = r:templates()
			local data, header = r:finish()
			store:add(header, data, templates)
			-- list
			local listed = store:list()
			expect.equal(#listed, 1)
			expect.equal(listed[1].roundId, 1)
			expect.equal(listed[1].frameCount, k)
			expect.equal(listed[1].ending, "kill")
			expect.equal(#listed[1].actors, 12)
			-- fetch + join
			expect.equal(store:allow("you", 0), true)
			expect.equal(store:fetch("you", ReplayStore.validFetch({ roundId = 1 }) :: number), nil)
			local sends, times = drain(store, "you", 60)
			local chunks: { ReplayTrack.Chunk } = {}
			for i = #sends, 1, -1 do -- (any order)
				local s = sends[i]
				table.insert(chunks, { index = s.index, count = s.count, data = s.data })
			end
			local joined = ReplayTrack.join(chunks)
			expect.equal(sameBuffer(joined, data), true)
			local track = ReplayTrack.read(joined)
			expect.equal(#track.frames, k)
			expect.equal(track:sample(7, 201), nil)
			expect.near(track.frames[200].gameT, track.frames[130].gameT, 1e-12) -- frozen
			print(
				string.format(
					"    T-086 stub run: %d actors, %d frames (%.2f s real, %.2f s game), %d bytes (%.1f KB/s), %d chunks in %.2f s",
					#actors,
					k,
					real,
					g,
					buffer.len(data),
					buffer.len(data) / real / 1024,
					#sends,
					times[#times]
				)
			)
		end
	)
end
