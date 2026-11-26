--!strict
-- T-086: ReplayTrack (format round trip, clamps, value types, chunks, truncation, malformed input), ReplayClock (advance /
-- step / scrub across a freeze, ends, speeds, touch markers) and the sim fidelity proof (a MatchSim 6v6 round recorded at
-- 30 / 60 / 144 fps reads back within quantisation, and the ball rebuilt from the recorded trajectories matches).

local Config = require("../src/shared/Config")
local MatchSim = require("./MatchSim")
local ReplayClock = require("../src/shared/ReplayClock")
local ReplayTrack = require("../src/shared/ReplayTrack")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

-- Half a quantisation step (1/400 stud) + float32 slack: Vector3 is float32, one ulp at 163 studs is 1.5e-5.
local POS_EPS = 0.0025 + 1.6e-5
local ROT_EPS_DEG = 0.05

local function header(n: number): ReplayTrack.Header
	local actors = {}
	for i = 1, n do
		table.insert(actors, {
			key = `bot{i}`,
			name = `Bot {i}`,
			team = if i % 2 == 0 then "B" else "A",
			isBot = i ~= 1,
			rigTemplate = `rig{i}`,
		})
	end
	return { roundId = 7, mode = "Bots6", scoreBefore = { A = 3, B = 4 }, actors = actors }
end

-- Angle in degrees between two rotations.
local function rotAngle(a: CFrame, b: CFrame): number
	local ax, ay, az, aw = ReplayTrack.quatOf(a)
	local bx, by, bz, bw = ReplayTrack.quatOf(b)
	local d = math.min(1, math.abs(ax * bx + ay * by + az * bz + aw * bw))
	return math.deg(2 * math.acos(d))
end

local function errMsg(fn: () -> ()): string
	local ok, err = pcall(fn)
	expect.equal(ok, false, "expected an error")
	return tostring(err)
end

-- Deterministic pseudo-random numbers for the round trip (no global rng state).
local function lcg(seed: number): () -> number
	local s = seed
	return function(): number
		s = (s * 1103515245 + 12345) % 2147483648
		return s / 2147483648
	end
end

-- Rebuilds a Trajectory from a recorded trajectory event's JSON.
local function trajFrom(data: string?): Trajectory.Trajectory
	local t = ReplayTrack.decodeData(data)
	local curves = nil
	if t.curves then
		curves = {}
		for _, c in t.curves do
			table.insert(curves, {
				amplitude = ReplayTrack.vector(c.amplitude) :: Vector3,
				frequency = c.frequency,
				phase = c.phase,
			})
		end
	end
	return Trajectory.new(
		ReplayTrack.vector(t.p0) :: Vector3,
		ReplayTrack.vector(t.v0) :: Vector3,
		t.t0,
		curves :: any,
		t.gravity,
		t.drag
	)
end

local function p99(xs: { number }): number
	local s = table.clone(xs)
	table.sort(s)
	return s[math.max(1, math.ceil(#s * 0.99))] or 0
end

-- Records one MatchSim 6v6 rally (practice cooldown so Stillpoint freezes happen) into a ReplayTrack and checks every frame.
local function simFidelity(
	fps: number,
	seed: number
): {
	frames: number,
	bytes: number,
	avgMs: number,
	maxMs: number,
	p99Ms: number,
	freezeFrames: number,
}
	local sim = MatchSim.new({ fps = fps, teamSize = 6, seed = seed, practice = true, difficulty = 1 })
	local actors = {}
	for i, b in sim.bots do
		actors[i] =
			{ key = `bot{b.id}`, name = `Bot {b.id}`, team = b.team, isBot = true, rigTemplate = `bot{b.id}` }
	end
	local w =
		ReplayTrack.writer({ roundId = 1, mode = "sim", scoreBefore = { A = 0, B = 0 }, actors = actors })
	local truth: { { roots: { CFrame }, ball: Vector3?, gameT: number } } = {}
	local lastVersion = -1
	local total, worst = 0, 0
	local times: { number } = {}
	sim.onFrame = function(s: any)
		local t0 = os.clock()
		local samples = {}
		local roots = {}
		for i, b in s.bots do
			local cf = CFrame.lookAt(b.pos, b.pos + b.facing)
			roots[i] = cf
			samples[i] = { cf = cf, airborne = b.air ~= nil, dive = b.dive ~= nil }
		end
		local ball = s.ball
		local ballPos = if ball then Trajectory.positionAt(ball.traj, s.game) else nil
		w:frame(s.real, s.game, samples, ballPos)
		if ball and ball.version ~= lastVersion then
			lastVersion = ball.version
			w:event({ kind = "trajectory", data = ReplayTrack.encodeData(ball.traj) })
		end
		local dt = os.clock() - t0
		total += dt
		worst = math.max(worst, dt)
		table.insert(times, dt)
		table.insert(truth, { roots = roots, ball = ballPos, gameT = s.game })
	end
	MatchSim.rally(sim)
	local buf =
		w:finish({ scoreAfter = { A = sim.score.A, B = sim.score.B }, winner = sim.ended, ending = "point" })
	local track = ReplayTrack.read(buf)
	expect.equal(#track.frames, #truth, "frame count")
	local trajIdx = 0
	local traj: Trajectory.Trajectory? = nil
	local trajEvents = {}
	for _, e in track.events do
		if e.kind == "trajectory" then
			table.insert(trajEvents, e)
		end
	end
	local freezeFrames = 0
	for k, tr in truth do
		local f = track.frames[k]
		expect.equal(f.gameT, tr.gameT, `gameT exact at frame {k}`)
		if k > 1 and f.gameT == track.frames[k - 1].gameT then
			freezeFrames += 1
		end
		for i, cf in tr.roots do
			local s = track:sample(i, k) :: ReplayTrack.ReadSample
			local d = s.pos - cf.Position
			assert(
				math.abs(d.X) <= POS_EPS and math.abs(d.Y) <= POS_EPS and math.abs(d.Z) <= POS_EPS,
				`fps {fps} frame {k} actor {i}: root off by {d}`
			)
			local ang = rotAngle(s.cf, cf)
			assert(ang <= ROT_EPS_DEG, `fps {fps} frame {k} actor {i}: rotation off by {ang} deg`)
		end
		while trajEvents[trajIdx + 1] and (trajEvents[trajIdx + 1].k :: number) <= k do
			trajIdx += 1
			traj = trajFrom(trajEvents[trajIdx].data)
		end
		if tr.ball then
			assert(traj, `fps {fps} frame {k}: ball without a recorded trajectory`)
			local p = Trajectory.positionAt(traj :: Trajectory.Trajectory, f.gameT)
			expect.vecNear(p, tr.ball :: Vector3, 1e-4, `fps {fps} frame {k}: rebuilt ball`)
			expect.vecNear(
				f.ball :: Vector3,
				tr.ball :: Vector3,
				POS_EPS,
				`fps {fps} frame {k}: check-track ball`
			)
		end
	end
	return {
		frames = #truth,
		bytes = buffer.len(buf),
		avgMs = total / #truth * 1000,
		maxMs = worst * 1000,
		p99Ms = p99(times) * 1000,
		freezeFrames = freezeFrames,
	}
end

return function(test)
	test(
		"ReplayTrack: write -> read round trip within quantisation (position <= 0.0025, rotation <= 0.05 deg)",
		function()
			local rnd = lcg(42)
			local w = ReplayTrack.writer(header(12))
			local truth = {}
			for k = 1, 120 do
				local samples = {}
				for i = 1, 12 do
					if not (i == 5 and k > 60) then -- actor 5 leaves at frame 61
						local p = Vector3.new(rnd() * 300 - 150, rnd() * 40, rnd() * 300 - 150)
						local cf = CFrame.new(p) * CFrame.Angles(rnd() * 6.3, rnd() * 6.3, rnd() * 6.3)
						samples[i] = { cf = cf, airborne = rnd() < 0.3, dive = rnd() < 0.1 }
					end
				end
				local ball = if k % 7 == 0
					then nil
					else Vector3.new(rnd() * 100 - 50, rnd() * 60, rnd() * 100 - 50)
				truth[k] = { samples = samples, ball = ball }
				expect.truthy(w:frame(k / 60, k / 60 - 0.5, samples, ball))
			end
			w:event({ kind = "present", actor = 5, value = false, k = 61 })
			local buf = w:finish({ scoreAfter = { A = 4, B = 4 }, winner = "A", ending = "kill" })
			local track = ReplayTrack.read(buf)
			local h = track.header
			expect.equal(h.roundId, 7)
			expect.equal(h.mode, "Bots6")
			expect.equal(h.scoreBefore.B, 4)
			expect.equal((h.scoreAfter :: any).A, 4)
			expect.equal(h.winner, "A")
			expect.equal(h.ending, "kill")
			expect.equal(h.frameCount, 120)
			expect.near(h.duration :: number, 119 / 60, 1e-12)
			expect.equal(h.truncated, false)
			expect.equal(h.outOfRange, 0)
			expect.equal(#h.actors, 12)
			expect.equal(h.actors[2].isBot, true)
			expect.equal(h.actors[1].isBot, false)
			expect.equal(h.actors[3].rigTemplate, "rig3")
			local worstPos, worstRot = 0, 0
			for k, tr in truth do
				local f = track.frames[k]
				expect.equal(f.realT, k / 60)
				expect.equal(f.gameT, k / 60 - 0.5)
				for i = 1, 12 do
					local want = tr.samples[i]
					local got = track:sample(i, k)
					if not want then
						expect.equal(got, nil, `actor {i} absent at {k}`)
						continue
					end
					assert(got, `actor {i} present at {k}`)
					local d = got.pos - want.cf.Position
					worstPos = math.max(worstPos, math.abs(d.X), math.abs(d.Y), math.abs(d.Z))
					worstRot = math.max(worstRot, rotAngle(got.cf, want.cf))
					expect.equal(got.airborne, want.airborne == true)
					expect.equal(got.dive, want.dive == true)
					expect.equal(got.outOfRange, false)
				end
				if tr.ball then
					expect.vecNear(track:ball(k) :: Vector3, tr.ball, POS_EPS)
				else
					expect.equal(track:ball(k), nil)
				end
			end
			assert(worstPos <= POS_EPS, `position error {worstPos}`)
			assert(worstRot <= ROT_EPS_DEG, `rotation error {worstRot} deg`)
			-- readHeader alone (what ReplayList sends) agrees.
			local hh = ReplayTrack.readHeader(buf)
			expect.equal(hh.frameCount, 120)
			expect.equal(hh.winner, "A")
		end
	)

	test("ReplayTrack: out-of-range positions clamp, set the flag and are counted", function()
		local w = ReplayTrack.writer(header(2))
		w:frame(0, 0, {
			{ cf = CFrame.new(200, 1, 0) },
			{ cf = CFrame.new(10, 2, -170) },
		}, Vector3.new(0, 500, 0))
		w:frame(1 / 60, 1 / 60, { { cf = CFrame.new(1, 1, 1) } }, Vector3.new(0, 10, 0))
		local track = ReplayTrack.read(w:finish())
		expect.equal(track.header.outOfRange, 3)
		local a = track:sample(1, 1) :: ReplayTrack.ReadSample
		expect.equal(a.outOfRange, true)
		expect.near(a.pos.X, ReplayTrack.POS_LIMIT, 1e-3)
		expect.near(a.pos.Y, 1, POS_EPS)
		local b = track:sample(2, 1) :: ReplayTrack.ReadSample
		expect.equal(b.outOfRange, true)
		expect.near(b.pos.Z, -ReplayTrack.POS_LIMIT, 1e-3)
		expect.equal(track.frames[1].ballOutOfRange, true)
		expect.near((track:ball(1) :: Vector3).Y, ReplayTrack.POS_LIMIT, 1e-3)
		expect.equal((track:sample(1, 2) :: ReplayTrack.ReadSample).outOfRange, false)
		expect.equal(track:sample(2, 2), nil)
		expect.equal(track.frames[2].ballOutOfRange, false)
	end)

	test("ReplayTrack: every event kind and attribute value type round-trips exactly", function()
		local w = ReplayTrack.writer(header(3))
		w:frame(0, 0, {}, nil)
		w:frame(0.1, 0.1, {}, nil)
		local values: { any } = {
			nil,
			false,
			true,
			0,
			-1.5,
			1 / 3,
			1e300,
			"",
			"Spike",
			string.rep("x", 70000),
			Vector3.new(1.25, -2, 1 / 3),
		}
		local n = 11
		for i = 1, n do
			w:event({ kind = "attr", actor = 2, name = "NetAttr" .. i, value = values[i], data = "character" })
		end
		local trajJson =
			ReplayTrack.encodeData({ p0 = Vector3.new(1, 2, 3), t0 = 12.000000001, kind = "Spike" })
		w:event({ kind = "trajectory", data = trajJson })
		w:event({ kind = "freeze", data = '{"until":3.5}', k = 2 })
		w:event({ kind = "unfreeze", data = "{}", k = 2 })
		w:event({ kind = "pick", actor = 1, value = Vector3.new(20, 0, -5), k = 2 })
		w:event({ kind = "touch", actor = 3, name = "Receive", value = Vector3.new(4, 3, 2), k = 2 })
		w:event({ kind = "score", data = '{"A":1,"B":0}', k = 2 })
		w:event({ kind = "present", actor = 3, value = true, k = 1 })
		expect.throws(function()
			w:event({ kind = "bogus" })
		end)
		expect.throws(function()
			w:event({ kind = "attr", actor = 4, value = 1 })
		end)
		expect.throws(function()
			w:event({ kind = "attr", actor = 1, value = {} :: any })
		end)
		local track = ReplayTrack.read(w:finish())
		local attrs = {}
		for _, e in track.events do
			if e.kind == "attr" then
				table.insert(attrs, e)
			end
		end
		expect.equal(#attrs, n)
		for i = 1, n do
			local e = attrs[i]
			expect.equal(e.actor, 2)
			expect.equal(e.name, "NetAttr" .. i)
			expect.equal(e.data, "character")
			expect.equal(e.k, 2, "default frame = the last written frame")
			if typeof(values[i]) == "Vector3" then
				expect.equal(typeof(e.value), "Vector3")
				expect.equal((e.value :: Vector3).X, 1.25)
				expect.equal((e.value :: Vector3).Z, (values[i] :: Vector3).Z) -- float32 stays the same float32
			else
				expect.equal(e.value, values[i], `value {i}`)
			end
		end
		local kinds = {}
		for _, e in track.events do
			kinds[e.kind] = e
		end
		for _, k in ReplayTrack.KINDS do
			expect.truthy(kinds[k], `kind {k} read back`)
		end
		local traj = ReplayTrack.decodeData(kinds.trajectory.data)
		expect.equal(traj.t0, 12.000000001)
		expect.equal(ReplayTrack.vector(traj.p0), Vector3.new(1, 2, 3))
		expect.equal(kinds.touch.name, "Receive")
		expect.equal(kinds.touch.value, Vector3.new(4, 3, 2))
		expect.equal(kinds.present.k, 1)
		expect.equal(kinds.present.value, true)
		-- eventsIn / touchFrames
		local first = track:eventsIn(1, 1)
		expect.equal(#first, 1)
		expect.equal(first[1].kind, "present")
		expect.equal(#track:eventsIn(2, 2), n + 6)
		expect.equal(#track:eventsIn(3, 9), 0)
		local tf = track:touchFrames()
		expect.equal(#tf, 1)
		expect.equal(tf[1], 2)
	end)

	test(
		"ReplayTrack: split / join in any order; missing, duplicate and inconsistent chunks error",
		function()
			local w = ReplayTrack.writer(header(12))
			local rnd = lcg(3)
			for k = 1, 300 do
				local samples = {}
				for i = 1, 12 do
					samples[i] = { cf = CFrame.new(rnd() * 100, rnd() * 10, rnd() * 100) }
				end
				w:frame(k / 60, k / 60, samples, Vector3.new(0, 5, 0))
			end
			local buf = w:finish()
			local chunks = ReplayTrack.split(buf, 1000)
			expect.equal(#chunks, math.ceil(buffer.len(buf) / 1000))
			local shuffled = table.clone(chunks)
			for i = #shuffled, 2, -1 do
				local j = math.floor(rnd() * i) + 1
				shuffled[i], shuffled[j] = shuffled[j], shuffled[i]
			end
			local joined = ReplayTrack.join(shuffled)
			expect.equal(buffer.tostring(joined), buffer.tostring(buf), "byte-equal")
			local missing = table.clone(shuffled)
			table.remove(missing, 3)
			expect.truthy(string.find(
				errMsg(function()
					ReplayTrack.join(missing)
				end),
				"missing chunk",
				1,
				true
			))
			local dup = table.clone(chunks)
			dup[2] = chunks[1]
			expect.truthy(string.find(
				errMsg(function()
					ReplayTrack.join(dup)
				end),
				"duplicate chunk",
				1,
				true
			))
			local bad = table.clone(chunks)
			bad[1] = { index = 1, count = 999, data = chunks[1].data }
			errMsg(function()
				ReplayTrack.join(bad)
			end)
			errMsg(function()
				ReplayTrack.join({})
			end)
			errMsg(function()
				ReplayTrack.join({ { index = 0.5, count = 1, data = buffer.create(1) } })
			end)
			-- one chunk for a small buffer
			local small = ReplayTrack.split(buffer.create(5), 16384)
			expect.equal(#small, 1)
			expect.equal(buffer.len(ReplayTrack.join(small)), 5)
		end
	)

	test("ReplayTrack: a round longer than MaxRoundSeconds is cut off there and flagged truncated", function()
		local maxS = Config.Replay.MaxRoundSeconds
		local w = ReplayTrack.writer(header(1), maxS)
		local kept = 0
		for k = 0, math.floor((maxS + 5) * 10) do
			local t = 100 + k / 10
			if w:frame(t, t, { { cf = CFrame.new() } }, nil) then
				kept += 1
			end
			w:event({ kind = "score", data = "{}" })
		end
		expect.equal(w:truncated(), true)
		local track = ReplayTrack.read(w:finish())
		expect.equal(track.header.truncated, true)
		expect.equal(#track.frames, kept)
		expect.equal(kept, maxS * 10 + 1)
		expect.near(track.header.duration :: number, maxS, 1e-9)
		expect.equal(#track.events, kept, "events after the cut are dropped")
	end)

	test("ReplayTrack: malformed buffers error with a message, never crash", function()
		local w = ReplayTrack.writer(header(3))
		w:frame(0, 0, { { cf = CFrame.new(1, 2, 3) } }, Vector3.new(1, 1, 1))
		w:event({ kind = "touch", actor = 1, name = "Set", value = Vector3.one })
		local good = w:finish()
		local len = buffer.len(good)
		-- every truncation
		for cut = 0, len - 1 do
			local b = buffer.create(cut)
			buffer.copy(b, 0, good, 0, cut)
			local msg = errMsg(function()
				ReplayTrack.read(b)
			end)
			expect.truthy(string.find(msg, "ReplayTrack", 1, true), `cut {cut}: {msg}`)
		end
		-- trailing garbage
		local long = buffer.create(len + 1)
		buffer.copy(long, 0, good, 0, len)
		errMsg(function()
			ReplayTrack.read(long)
		end)
		-- bad magic / version / huge counts / bad tags: flip every byte to 0xFF one at a time; must either read or error
		for i = 0, len - 1 do
			local b = buffer.create(len)
			buffer.copy(b, 0, good, 0, len)
			buffer.writeu8(b, i, 255)
			local ok, err = pcall(ReplayTrack.read, b)
			if not ok then
				expect.truthy(string.find(tostring(err), "ReplayTrack", 1, true), `byte {i}: {err}`)
			end
		end
		errMsg(function()
			ReplayTrack.read("nope" :: any)
		end)
		errMsg(function()
			ReplayTrack.readHeader(buffer.fromstring("NRPT"))
		end)
	end)

	test("ReplayTrack.blend: lerps position, slerps rotation; absent actors don't blend", function()
		local w = ReplayTrack.writer(header(2))
		w:frame(0, 0, { { cf = CFrame.new(0, 0, 0) }, { cf = CFrame.new(5, 0, 0) } }, nil)
		w:frame(0.1, 0.1, { { cf = CFrame.new(10, 0, 0) * CFrame.Angles(0, math.rad(90), 0) } }, nil)
		local track = ReplayTrack.read(w:finish())
		local mid = ReplayTrack.blend(track, 1, 1, 2, 0.5) :: CFrame
		expect.vecNear(mid.Position, Vector3.new(5, 0, 0), POS_EPS)
		local want = CFrame.Angles(0, math.rad(45), 0)
		assert(rotAngle(mid, want) < 0.05, "slerp halfway")
		expect.equal(
			(ReplayTrack.blend(track, 1, 1, 2, 0) :: CFrame).Position,
			(track:sample(1, 1) :: ReplayTrack.ReadSample).pos
		)
		expect.vecNear(
			(ReplayTrack.blend(track, 2, 1, 2, 0.4) :: CFrame).Position,
			Vector3.new(5, 0, 0),
			POS_EPS
		)
		expect.equal(ReplayTrack.blend(track, 2, 1, 2, 0.6), nil)
	end)

	test(
		"ReplayClock: advance / step / scrub across a 2 s freeze, both ends, every speed, touch markers",
		function()
			-- 60 fps real time for 4 s; game time stands still from 1.0 to 3.0 real (a 2 s freeze).
			local realT, gameT = {}, {}
			for k = 1, 241 do
				local r = (k - 1) / 60
				realT[k] = r
				gameT[k] = if r < 1 then r elseif r < 3 then 1 else r - 2
			end
			local c = ReplayClock.new(realT, gameT, { 30, 61, 200 })
			expect.equal(c.k, 1)
			expect.equal(c.playing, false)
			-- paused: advance does nothing
			ReplayClock.advance(c, 1)
			expect.equal(c.k, 1)
			ReplayClock.play(c)
			ReplayClock.advance(c, 0.5 + 0.25 / 60) -- a quarter of the way into the gap after frame 31
			local k0, k1, a, g = ReplayClock.view(c)
			expect.equal(k0, 31)
			expect.equal(k1, 32)
			expect.near(a, 0.25, 1e-6)
			expect.near(g, 0.5 + 0.25 / 60, 1e-9)
			-- through the freeze at real time: 1.5 s later game time hasn't moved
			ReplayClock.advance(c, 1)
			_, _, _, g = ReplayClock.view(c)
			expect.near(g, 1, 1e-9, "gameT flat inside the freeze")
			expect.near(ReplayClock.realNow(c), 1.5 + 0.25 / 60, 1e-9, "real time moves")
			ReplayClock.advance(c, 1.5)
			_, _, _, g = ReplayClock.view(c)
			expect.near(g, 1 + 0.25 / 60, 1e-9, "game time resumes after the freeze")
			-- speeds: every Config speed moves real time by dt × speed
			for _, s in Config.Replay.Speeds do
				ReplayClock.scrubToReal(c, 0.5)
				ReplayClock.setSpeed(c, s)
				expect.equal(c.speed, s)
				ReplayClock.advance(c, 0.4)
				expect.near(ReplayClock.realNow(c), 0.5 + 0.4 * s, 1e-9, `speed {s}`)
			end
			ReplayClock.setSpeed(c, 1.7)
			expect.equal(c.speed, 2, "snaps to the nearest speed")
			ReplayClock.setSpeed(c, 1)
			-- end clamp: playback stops on the last frame
			ReplayClock.advance(c, 100)
			expect.equal(c.k, 241)
			expect.equal(c.frac, 0)
			expect.equal(c.playing, false)
			k0, k1, a = ReplayClock.view(c)
			expect.equal(k0, 241)
			expect.equal(k1, 241)
			expect.equal(a, 0)
			ReplayClock.step(c, 1)
			expect.equal(c.k, 241, "clamped at the end")
			-- play at the end restarts from the first frame
			ReplayClock.play(c)
			expect.equal(c.k, 1)
			ReplayClock.advance(c, 0.1 + 0.5 / 60)
			expect.truthy(c.frac > 0)
			-- step pauses with frac = 0, the stepped frame exact
			ReplayClock.step(c, 1)
			expect.equal(c.playing, false)
			expect.equal(c.frac, 0)
			expect.equal(c.k, 8)
			ReplayClock.play(c)
			ReplayClock.advance(c, 0.5 / 60)
			ReplayClock.step(c, -1) -- between 8 and 9: one back = 8
			expect.equal(c.k, 8)
			ReplayClock.step(c, -1)
			expect.equal(c.k, 7)
			for _ = 1, 20 do
				ReplayClock.step(c, -1)
			end
			expect.equal(c.k, 1, "clamped at the start")
			ReplayClock.scrubToReal(c, -5)
			expect.equal(c.k, 1)
			-- scrub while paused → the frame at or before t, frac 0 (inside the freeze too)
			ReplayClock.scrubToReal(c, 2 + 0.5 / 60)
			expect.equal(c.k, 121)
			expect.equal(c.frac, 0)
			_, _, _, g = ReplayClock.view(c)
			expect.equal(g, 1)
			ReplayClock.scrubToReal(c, 99)
			expect.equal(c.k, 241)
			ReplayClock.scrubToReal(c, 0 / 0)
			expect.equal(c.k, 241, "NaN scrub ignored")
			-- pause sets frac = 0
			ReplayClock.scrubToReal(c, 0)
			ReplayClock.play(c)
			ReplayClock.advance(c, 0.5 / 60)
			ReplayClock.pause(c)
			expect.equal(c.frac, 0)
			-- touches
			ReplayClock.scrubToReal(c, 0)
			ReplayClock.toNextTouch(c)
			expect.equal(c.k, 30)
			ReplayClock.toNextTouch(c)
			expect.equal(c.k, 61)
			ReplayClock.toNextTouch(c)
			expect.equal(c.k, 200)
			ReplayClock.toNextTouch(c)
			expect.equal(c.k, 200, "no touch after the last")
			ReplayClock.toPrevTouch(c)
			expect.equal(c.k, 61)
			ReplayClock.toPrevTouch(c)
			expect.equal(c.k, 30)
			ReplayClock.toPrevTouch(c)
			expect.equal(c.k, 30, "no touch before the first")
			-- between frames 61 and 62: previous touch is 61
			ReplayClock.scrubToReal(c, 1)
			ReplayClock.play(c)
			ReplayClock.advance(c, 0.5 / 60)
			expect.equal(c.k, 61)
			ReplayClock.toPrevTouch(c)
			expect.equal(c.k, 61)
			expect.equal(c.frac, 0)
			-- empty track
			local e = ReplayClock.new({}, {}, nil)
			ReplayClock.play(e)
			ReplayClock.advance(e, 1)
			ReplayClock.step(e, 1)
			expect.equal(e.k, 0)
			local a0, a1, a2, a3 = ReplayClock.view(e)
			expect.equal(a0 + a1 + a2 + a3, 0)
		end
	)

	test(
		"ReplayTrack: a MatchSim 6v6 round recorded at 30 / 60 / 144 fps reads back frame-perfect",
		function()
			for _, fps in { 30, 60, 144 } do
				local r = simFidelity(fps, 8600 + fps)
				print(
					string.format(
						"        [T-086] %d fps: %d frames, %d bytes (%.1f s, %.0f B/s), sampler+encode avg %.4f ms p99 %.4f ms max %.4f ms, frozen frames %d",
						fps,
						r.frames,
						r.bytes,
						r.frames / fps,
						r.bytes / (r.frames / fps),
						r.avgMs,
						r.p99Ms,
						r.maxMs,
						r.freezeFrames
					)
				)
			end
		end
	)
end
