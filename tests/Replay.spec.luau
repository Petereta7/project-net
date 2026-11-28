--!strict
-- T-086: ReplayTrack (format round trip, clamps, value types, chunks, truncation, malformed input), ReplayClock (advance /
-- step / scrub across a freeze, ends, speeds, touch markers) and the sim fidelity proof (a MatchSim 6v6 round recorded at
-- 30 / 60 / 144 fps reads back within quantisation, and the ball rebuilt from the recorded trajectories matches).

local Config = require("../src/shared/Config")
local MatchSim = require("./MatchSim")
local ReplayClock = require("../src/shared/ReplayClock")
local ReplayTrack = require("../src/shared/ReplayTrack")
local ReplayView = require("../src/shared/ReplayView")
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
	buf: buffer,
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
		buf = buf,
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

	-- T-087 2 s buffered start --------------------------------------------------------------------------------------

	test(
		"ReplayTrack.stream: pushed in pieces of any size, the track appears once the events are in, frames grow in place, the end = read",
		function()
			local w = ReplayTrack.writer(header(3))
			local NF = 120
			for k = 1, NF do
				local t = k / 60
				w:frame(t, t * 0.5, {
					{ cf = CFrame.new(k * 0.1, 3, 1) },
					{
						cf = CFrame.new(-k * 0.1, 3, 2) * CFrame.Angles(0, k * 0.01, 0),
						airborne = k % 2 == 0,
					},
					{ cf = CFrame.new(5, 3, k * 0.05), dive = k % 3 == 0 },
				}, Vector3.new(0, 10 + k * 0.01, 0))
				if k % 10 == 0 then
					w:event({ kind = "touch", actor = 1 + k % 3, name = "Bump", value = Vector3.new(k, 1, 2) })
					w:event({ kind = "trajectory", data = string.rep("x", 300) })
				end
				if k % 25 == 0 then
					w:event({
						kind = "attr",
						actor = 2,
						name = "NetPose",
						value = `pose{k}`,
						data = "character",
					})
				end
			end
			w:event({ kind = "score", data = '{"A":1,"B":0}' })
			local buf = w:finish({ scoreAfter = { A = 1, B = 0 }, winner = "A", ending = "kill" })
			local full = ReplayTrack.read(buf)
			local len = buffer.len(buf)
			local FRAME_BYTES = 16 + 3 * 15 + 7 -- every actor present + the ball
			local eventsEnd = len - NF * FRAME_BYTES
			expect.truthy(
				eventsEnd > 0 and eventsEnd < len - FRAME_BYTES,
				"events come before the frames (v2)"
			)
			for _, piece in { 1, 7, 64, 1000, len } do
				local st = ReplayTrack.stream()
				local pushed = 0
				local framesTable = nil
				while pushed < len do
					local size = math.min(piece, len - pushed)
					local b = buffer.create(size)
					buffer.copy(b, 0, buf, pushed, size)
					st:push(b)
					pushed += size
					expect.equal(st.bytes, pushed)
					if pushed < eventsEnd then
						expect.equal(
							st.track,
							nil,
							`piece {piece}: no track before the events are in ({pushed} bytes)`
						)
					else
						local t = st.track :: ReplayTrack.Track
						expect.truthy(t, `piece {piece}: a track once the events are in ({pushed} bytes)`)
						expect.equal(#t.events, #full.events)
						expect.equal(t.header.frameCount, NF)
						expect.equal(
							#t.frames,
							(pushed - eventsEnd) // FRAME_BYTES,
							`piece {piece} at {pushed}`
						)
						if framesTable then
							expect.equal(t.frames, framesTable, "the frames table grows in place")
						end
						framesTable = t.frames
					end
					expect.equal(st.complete, pushed == len)
				end
				local t = st.track :: ReplayTrack.Track
				for k = 1, NF do
					local a, b = t.frames[k], full.frames[k]
					expect.equal(a.realT, b.realT)
					expect.equal(a.gameT, b.gameT)
					expect.equal(a.ball, b.ball)
					for i = 1, 3 do
						expect.equal(a.actors[i].pos, b.actors[i].pos)
						expect.equal(a.actors[i].airborne, b.actors[i].airborne)
						expect.equal(a.actors[i].dive, b.actors[i].dive)
					end
				end
				for i, e in t.events do
					local f = full.events[i]
					expect.equal(e.k, f.k)
					expect.equal(e.kind, f.kind)
					expect.equal(e.name, f.name)
					expect.equal(e.value, f.value)
					expect.equal(e.data, f.data)
				end
				local ok, err = pcall(function()
					st:push(buffer.create(1))
				end)
				expect.equal(ok, false, "a byte after the end")
				expect.truthy(string.find(tostring(err), "trailing", 1, true), tostring(err))
			end
			-- a corrupt event kind errors from push (not a wait for more bytes)
			local bad = buffer.create(len)
			buffer.copy(bad, 0, buf, 0, len)
			-- the first event's kind byte: 4 magic + 2 version + 4 header size + header + 8 (counts) + 4 (its frame index)
			local firstEvent = 10 + buffer.readu32(buf, 6) + 8 + 4
			buffer.writeu8(bad, firstEvent, 200)
			local st = ReplayTrack.stream()
			local ok, err = pcall(function()
				st:push(bad)
			end)
			expect.equal(ok, false)
			expect.truthy(string.find(tostring(err), "bad event kind", 1, true), tostring(err))
		end
	)

	test(
		"ReplayView download: playback can start once BufferSeconds are in; out-of-order chunks wait; a short round plays complete; corrupt = no track",
		function()
			local function round(seconds: number): buffer
				local w = ReplayTrack.writer(header(2))
				for k = 0, math.floor(seconds * 60) do
					local t = 10 + k / 60
					w:frame(
						t,
						t,
						{ { cf = CFrame.new(k * 0.01, 3, 0) }, { cf = CFrame.new(0, 3, k * 0.01) } },
						nil
					)
					if k % 30 == 0 then
						w:event({ kind = "touch", actor = 1, name = "Set", value = Vector3.one })
					end
				end
				return w:finish()
			end
			local function payloads(buf: buffer, bytes: number): { any }
				local out = {}
				for _, c in ReplayTrack.split(buf, bytes) do
					table.insert(out, { roundId = 4, index = c.index, count = c.count, data = c.data })
				end
				return out
			end
			local B = Config.Replay.BufferSeconds
			expect.equal(B, 2)
			-- 6 s round, 1000-byte chunks
			local buf = round(6)
			local full = ReplayTrack.read(buf)
			local dl = ReplayView.download(4)
			local startedAt: number? = nil
			local playing: ReplayTrack.Track? = nil
			for i, p in payloads(buf, 1000) do
				local result = ReplayView.addChunk(dl, p)
				local t = ReplayView.playable(dl, B)
				if not startedAt then
					if t then
						startedAt = i
						playing = t
						expect.truthy(ReplayView.bufferedSeconds(dl) >= B, "starts with >= 2 s in")
						expect.equal(ReplayView.complete(dl), false, "it starts before the download ends")
					else
						expect.truthy(ReplayView.bufferedSeconds(dl) < B)
					end
				else
					expect.equal(t, playing, "the same track keeps growing")
				end
				if result ~= "done" then
					local ft, err = ReplayView.finish(dl)
					expect.equal(ft, nil)
					expect.equal(err, "incomplete")
				end
			end
			expect.truthy(
				startedAt and startedAt <= (dl.count :: number) // 2,
				`started at chunk {startedAt} of {dl.count}`
			)
			local ft = ReplayView.finish(dl) :: ReplayTrack.Track
			expect.equal(ft, playing, "finish = the track already playing")
			expect.equal(#ft.frames, #full.frames)
			expect.equal(ft.frames[#ft.frames].realT, full.frames[#full.frames].realT)
			expect.equal(ReplayView.bufferedSeconds(dl), full.header.duration)
			-- out of order: chunk 2 before chunk 1 waits; chunk 1 then feeds both
			local dl2 = ReplayView.download(4)
			local ps = payloads(buf, 1000)
			ReplayView.addChunk(dl2, ps[2])
			expect.equal(dl2.stream.track, nil, "no prefix without chunk 1")
			ReplayView.addChunk(dl2, ps[1])
			expect.equal(
				dl2.stream.bytes,
				buffer.len(ps[1].data) + buffer.len(ps[2].data),
				"both fed in order"
			)
			-- a round shorter than the buffer plays once complete
			local short = round(1)
			local dl3 = ReplayView.download(4)
			local sp = payloads(short, 500)
			for i, p in sp do
				ReplayView.addChunk(dl3, p)
				local t = ReplayView.playable(dl3, B)
				if i < #sp then
					expect.equal(t, nil, `short round, chunk {i}`)
				else
					expect.truthy(t, "a 1 s round plays once it is all in")
				end
			end
			-- corrupt: a bad event kind in chunk 1 → no track ever, finish gives the error
			local bad = buffer.create(buffer.len(buf))
			buffer.copy(bad, 0, buf, 0, buffer.len(buf))
			buffer.writeu8(bad, 10 + buffer.readu32(buf, 6) + 8 + 4, 200)
			local dl4 = ReplayView.download(4)
			for _, p in payloads(bad, 1000) do
				ReplayView.addChunk(dl4, p)
				expect.equal(ReplayView.playable(dl4, B), nil)
			end
			local t4, err4 = ReplayView.finish(dl4)
			expect.equal(t4, nil)
			expect.truthy(string.find(tostring(err4), "bad event kind", 1, true), tostring(err4))
		end
	)

	test(
		"buffered start on a MatchSim 6v6 round: the growing ball cache / markers = the complete track's; bytes before the start",
		function()
			local r = simFidelity(60, 8711)
			local buf = r.buf
			local full = ReplayTrack.read(buf)
			local fullCache = ReplayView.ballCache(full)
			local fullMarkers = ReplayView.markers(full)
			local dl = ReplayView.download(1)
			local cache: ReplayView.BallCache? = nil
			local startBytes, startFrames = nil, nil
			for _, c in ReplayTrack.split(buf, Config.Replay.ChunkBytes // 8) do
				ReplayView.addChunk(dl, { roundId = 1, index = c.index, count = c.count, data = c.data })
				local t = dl.stream.track
				if t then
					if not cache then
						cache = ReplayView.ballCache(t)
					else
						ReplayView.extendBallCache(cache :: ReplayView.BallCache)
					end
					local bc = cache :: ReplayView.BallCache
					expect.equal(bc.upTo, #t.frames)
					for k = 1, #t.frames do
						local f = t.frames[k]
						local a = ReplayView.ballAt(bc, k, k, 0, f.gameT)
						local b = ReplayView.ballAt(fullCache, k, k, 0, f.gameT)
						expect.equal(a, b, `ball at frame {k} with {#t.frames} frames in`)
					end
					local byK: { [string]: number } = {}
					for _, m in fullMarkers do
						byK[`{m.kind}{m.k}`] = m.x
					end
					for _, m in ReplayView.markers(t) do
						expect.equal(
							m.x,
							byK[`{m.kind}{m.k}`],
							`marker {m.kind} at {m.k}: same place as complete`
						)
					end
					expect.truthy(ReplayView.loadedFraction(t) <= 1)
					if not startBytes and ReplayView.playable(dl, Config.Replay.BufferSeconds) then
						startBytes, startFrames = dl.stream.bytes, #t.frames
					end
				end
			end
			expect.equal(ReplayView.loadedFraction(full), 1)
			local t = dl.stream.track :: ReplayTrack.Track
			expect.equal(#t.frames, #full.frames)
			if startBytes then
				print(
					string.format(
						"        [T-087 buffered start] %d frames %d bytes (%.1f s): playback starts with %d bytes in (%.0f %%, %d frames); at %d B/s that is %.2f s vs %.2f s for all",
						#full.frames,
						buffer.len(buf),
						full.header.duration :: number,
						startBytes,
						100 * startBytes / buffer.len(buf),
						startFrames :: number,
						Config.Replay.SendBytesPerSecond,
						startBytes / Config.Replay.SendBytesPerSecond,
						buffer.len(buf) / Config.Replay.SendBytesPerSecond
					)
				)
			else
				expect.truthy(
					(full.header.duration :: number) < Config.Replay.BufferSeconds,
					"short rally: complete start"
				)
			end
		end
	)

	test(
		"ReplayClock partial: holds (buffering) at the downloaded end, plays on after grow, stops once complete",
		function()
			local realT, gameT = {}, {}
			for k = 1, 31 do
				realT[k] = (k - 1) / 60
				gameT[k] = realT[k]
			end
			local c = ReplayClock.new(table.clone(realT), table.clone(gameT), nil)
			ReplayClock.grow(c, table.clone(realT), table.clone(gameT), false)
			expect.equal(c.partial, true)
			ReplayClock.play(c)
			ReplayClock.advance(c, 1)
			expect.equal(c.k, 31)
			expect.equal(c.playing, true, "still playing at a partial end")
			expect.equal(ReplayClock.buffering(c), true)
			ReplayClock.play(c)
			expect.equal(c.k, 31, "play at a partial end waits, doesn't restart")
			ReplayClock.advance(c, 5)
			expect.equal(c.k, 31, "time doesn't run on while buffering")
			for k = 32, 61 do
				realT[k] = (k - 1) / 60
				gameT[k] = realT[k]
			end
			ReplayClock.grow(c, table.clone(realT), table.clone(gameT), false)
			expect.equal(ReplayClock.buffering(c), false)
			ReplayClock.advance(c, 1 / 60)
			expect.equal(c.k, 32, "plays on from where it held (no jump over the stall)")
			ReplayClock.pause(c)
			ReplayClock.step(c, 1)
			expect.equal(c.k, 33)
			ReplayClock.grow(c, table.clone(realT), table.clone(gameT), true)
			expect.equal(c.partial, false)
			ReplayClock.play(c)
			ReplayClock.advance(c, 10)
			expect.equal(c.k, 61)
			expect.equal(c.playing, false, "a complete end stops playback")
			expect.equal(ReplayClock.buffering(c), false)
			ReplayClock.play(c)
			expect.equal(c.k, 1, "play at a complete end restarts")
			expect.equal(
				pcall(function()
					ReplayClock.grow(c, { 0 }, { 0 }, true)
				end),
				false,
				"a track only grows"
			)
		end
	)
end
