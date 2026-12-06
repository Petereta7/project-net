--!strict
-- T-087 step 1: the replay client's pure parts (ReplayView: menu rows, download, request pacing vs the server's bucket,
-- the replay ball vs the recorded trajectory, timeline, key repeat) and the free camera (ReplayCam).

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local ReplayCam = require("../src/shared/ReplayCam")
local ReplayStore = require("../src/shared/ReplayStore")
local ReplayTrack = require("../src/shared/ReplayTrack")
local ReplayView = require("../src/shared/ReplayView")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local FPS = 60
local DT = 1 / FPS
local POS_EPS = 0.0025 + 1.6e-5 -- ReplayTrack quantisation (T-086 tolerance)

local ACTORS: { ReplayTrack.Actor } = {
	{ key = "p1", name = "Human", team = "A", isBot = false, rigTemplate = "p1" },
	{ key = "bot2", name = "Bot 2", team = "B", isBot = true, rigTemplate = "bot2" },
}

-- A recorded round: `frames` frames at 60 fps from gameT = 100. `trajAt[k]` = a trajectory fired on frame k (or
-- false = ball cleared). The check-track ball follows the latest trajectory (held at its landing point), like
-- BallService:GetPosition. `freeze` = {k0, k1}: gameT stands still on those frames.
-- Server order (ReplayService): frame k is sampled first, then the events fired after it (a touch / broadcast arrives
-- after BotService's Heartbeat), which the writer tags with k. So frame k's ball is still on the old path; the
-- trajectory fired on frame k is the ball from frame k + 1 on (Studio T-087 row 2: 8 / 8 touch frames).
local function record(
	frames: number,
	trajAt: { [number]: Trajectory.Trajectory | false },
	opts: {
		freeze: { number }?,
		noBall: { [number]: boolean }?,
		events: { ReplayTrack.Event }?,
	}?
): (buffer, { [number]: Vector3? })
	local o = opts or {}
	local w =
		ReplayTrack.writer({ roundId = 7, mode = "Bots", scoreBefore = { A = 2, B = 3 }, actors = ACTORS })
	local truth: { [number]: Vector3? } = {}
	local current: Trajectory.Trajectory? = nil
	local g = 100
	for k = 1, frames do
		local real = 50 + (k - 1) * DT
		if k > 1 then
			local f = o.freeze
			if not (f and k > f[1] and k <= f[2]) then
				g += DT
			end
		end
		local t = trajAt[k]
		local ballPos: Vector3? = nil
		if current and not (o.noBall and o.noBall[k]) then
			local land = BallSim.plan(current)
			ballPos = if g >= land.landTime then land.landPos else Trajectory.positionAt(current, g)
		end
		truth[k] = ballPos
		local samples = {
			[1] = { cf = CFrame.new(-10 + k * 0.1, 3, 2) },
			[2] = { cf = CFrame.new(10, 3, -2 + k * 0.05) },
		}
		w:frame(real, g, samples, ballPos)
		if t ~= nil then
			current = if t then t else nil
			w:event({ kind = "trajectory", data = if t then ReplayTrack.encodeData(t) else "" })
		end
		for _, e in o.events or {} do
			if e.k == k then
				w:event({ kind = e.kind, actor = e.actor, name = e.name, value = e.value, data = e.data })
			end
		end
	end
	return w:finish({ scoreAfter = { A = 3, B = 3 }, winner = "A", ending = "kill" }), truth
end

local function serve(g0: number): Trajectory.Trajectory
	-- from behind A's baseline over the net into B's court
	return Trajectory.new(Vector3.new(-30, 8, 1), Vector3.new(30, 25, -1), g0, nil, Config.Ball.Gravity, 0)
end

local function chunksOf(b: buffer, size: number): { ReplayTrack.Chunk }
	return ReplayTrack.split(b, size)
end

return function(test)
	test("menu rows: newest first, malformed entries dropped, row text", function()
		local list = ReplayView.newestFirst({
			{ roundId = 3, scoreBefore = { A = 0, B = 0 }, actors = {} },
			"junk",
			{ roundId = 0 / 0 },
			{
				roundId = 9,
				scoreBefore = { A = 1, B = 1 },
				scoreAfter = { A = 2, B = 1 },
				winner = "A",
				duration = 6.43,
				ending = "kill",
				actors = {},
			},
			{ roundId = 5, scoreBefore = { A = 0, B = 0 }, actors = {} },
		})
		expect.equal(#list, 3)
		expect.equal(list[1].roundId, 9)
		expect.equal(list[3].roundId, 3)
		expect.equal(ReplayView.rowText(list[1]), "#9  2-1  A won  6.4 s  kill")
		expect.equal(ReplayView.rowText(list[3]), "#3  0-0  no point  ?  -")
		expect.equal(#ReplayView.newestFirst(nil), 0)
		expect.equal(#ReplayView.newestFirst("x"), 0)
	end)

	test(
		"download: shuffled chunks join byte-equal; malformed / foreign / duplicate chunks are ignored",
		function()
			local buf = record(120, { [1] = serve(100) })
			local chunks = chunksOf(buf, 1000)
			assert(#chunks >= 3, "several chunks")
			local dl = ReplayView.download(7)
			local bad: { any } = {
				nil,
				"x",
				{},
				{ roundId = 8, index = 1, count = #chunks, data = chunks[1].data },
				{ roundId = 7, index = 1, count = #chunks, data = "notabuffer" },
				{ roundId = 7, index = 0, count = #chunks, data = chunks[1].data },
				{ roundId = 7, index = #chunks + 1, count = #chunks, data = chunks[1].data },
				{ roundId = 7, index = 1.5, count = #chunks, data = chunks[1].data },
				{ roundId = 7, index = 1, count = 0 / 0, data = chunks[1].data },
				{ roundId = 7, index = 1, count = 0, data = chunks[1].data },
				{ roundId = 7, index = 1, count = 1e300, data = chunks[1].data },
			}
			for i, p in bad do
				expect.equal(ReplayView.addChunk(dl, p), "ignored", `bad row {i}`)
			end
			expect.equal(ReplayView.progress(dl), 0)
			local order = {}
			for i = #chunks, 1, -1 do
				table.insert(order, i)
			end
			for j, i in order do
				local c = chunks[i]
				local r =
					ReplayView.addChunk(dl, { roundId = 7, index = c.index, count = c.count, data = c.data })
				expect.equal(r, if j == #order then "done" else "partial", `chunk {i}`)
				if j == 1 then
					-- a duplicate, and a chunk claiming another count, after the first one
					expect.equal(
						ReplayView.addChunk(
							dl,
							{ roundId = 7, index = c.index, count = c.count, data = c.data }
						),
						"ignored"
					)
					expect.equal(
						ReplayView.addChunk(
							dl,
							{ roundId = 7, index = 1, count = c.count + 1, data = c.data }
						),
						"ignored"
					)
				end
			end
			expect.equal(ReplayView.progress(dl), 1)
			expect.equal(dl.bytes, buffer.len(buf))
			local t = ReplayView.finish(dl) :: ReplayTrack.Track
			expect.equal(#t.frames, 120)
			expect.equal(t.header.roundId, 7)
		end
	)

	test("download: incomplete and corrupt transfers give no track", function()
		local buf = record(60, { [1] = serve(100) })
		local chunks = chunksOf(buf, 500)
		local dl = ReplayView.download(7)
		ReplayView.addChunk(dl, { roundId = 7, index = 1, count = #chunks, data = chunks[1].data })
		local t, err = ReplayView.finish(dl)
		expect.equal(t, nil)
		expect.equal(err, "incomplete")
		local bad = ReplayView.download(7)
		local junk = buffer.create(40)
		buffer.fill(junk, 0, 0xFF)
		expect.equal(ReplayView.addChunk(bad, { roundId = 7, index = 1, count = 1, data = junk }), "done")
		local t2, err2 = ReplayView.finish(bad)
		expect.equal(t2, nil)
		expect.truthy(err2 and #err2 > 0, "an error message")
	end)

	test(
		"request pacing = the server's bucket: every request the pacer lets out is allowed by ReplayStore",
		function()
			local store = ReplayStore.new({
				maxRounds = Config.Replay.MaxRounds,
				maxBytes = Config.Replay.MaxBytes,
				chunkBytes = Config.Replay.ChunkBytes,
				sendBytesPerSecond = Config.Replay.SendBytesPerSecond,
				requestsPerSecond = Config.Replay.RequestsPerSecond,
			})
			local p = ReplayView.pacer(Config.Replay.RequestsPerSecond)
			-- open (state + list at once), a click 0.1 s later, then spam every frame for 3 s
			local sent, allowed = 0, 0
			local now = 10
			for f = 0, 180 do
				now = 10 + f * DT
				if ReplayView.take(p, now) then
					sent += 1
					if store:allow("me", now) then
						allowed += 1
					end
				end
			end
			expect.equal(sent, allowed, "no paced request is dropped by the server")
			expect.truthy(sent >= 2 + 5 and sent <= 2 + 7, `~2 + 2/s over 3 s, got {sent}`)
			local q = ReplayView.pacer(2)
			expect.equal(ReplayView.take(q, 0), true)
			expect.equal(ReplayView.take(q, 0), true)
			expect.equal(ReplayView.take(q, 0.1), false, "third in the same moment waits")
			expect.equal(ReplayView.take(q, 0.6), true, "one more after 0.5 s")
			expect.equal(ReplayView.take(q, 0 / 0), false, "NaN time refills nothing")
		end
	)

	test(
		"ball = the recorded trajectory at the clock's gameT (frames and between them), held at landing",
		function()
			local traj = serve(100)
			local buf, truth = record(150, { [1] = traj })
			local t = ReplayTrack.read(buf)
			local cache = ReplayView.ballCache(t)
			local land = BallSim.plan(traj)
			expect.equal(
				ReplayView.ballAt(cache, 1, 1, 0, t.frames[1].gameT),
				nil,
				"fired after frame 1's sample"
			)
			for k = 2, 149 do
				local g = t.frames[k].gameT
				local pos = ReplayView.ballAt(cache, k, k, 0, g) :: Vector3
				expect.vecNear(pos, truth[k] :: Vector3, POS_EPS, `frame {k}`)
				-- halfway to the next frame: the path, not a straight line between samples
				local gm = (g + t.frames[k + 1].gameT) / 2
				local mid = ReplayView.ballAt(cache, k, k + 1, 0.5, gm) :: Vector3
				local want = if gm >= land.landTime then land.landPos else Trajectory.positionAt(traj, gm)
				expect.vecNear(mid, want, 1e-4, `frame {k}.5`)
			end
		end
	)

	test(
		"ball: a touch fired after frame k's sample (rewound path) shows from frame k + 1; frame k = the old path",
		function()
			-- a receive on frame 40 whose path starts 0.1 s back (lag-compensated contact), like the Studio row-2 frames
			local g40 = 100 + 39 * DT
			local touch = Trajectory.new(
				Vector3.new(15, 4, 0),
				Vector3.new(-5, 30, 2),
				g40 - 0.1,
				nil,
				Config.Ball.Gravity,
				0
			)
			local buf, truth = record(80, { [1] = serve(100), [40] = touch })
			local t = ReplayTrack.read(buf)
			local cache = ReplayView.ballCache(t)
			for k = 2, 80 do
				local pos = ReplayView.ballAt(cache, k, k, 0, t.frames[k].gameT) :: Vector3
				expect.vecNear(pos, truth[k] :: Vector3, POS_EPS, `frame {k} = the server's sample`)
			end
			local old = Trajectory.positionAt(serve(100), g40)
			local new = Trajectory.positionAt(touch, g40)
			expect.truthy(
				(old - new).Magnitude > 1,
				"the two paths are far apart on frame 40 (the row can fail)"
			)
		end
	)

	test("ball: no check-track ball = hidden; a cleared ball = hidden; no path = the check track", function()
		local buf = record(40, { [1] = serve(100), [20] = false }, { noBall = { [5] = true } })
		local t = ReplayTrack.read(buf)
		local cache = ReplayView.ballCache(t)
		expect.equal(ReplayView.ballAt(cache, 5, 6, 0.5, t.frames[5].gameT), nil, "no sample on frame 5")
		expect.equal(ReplayView.ballAt(cache, 25, 25, 0, t.frames[25].gameT), nil, "cleared")
		-- a track whose trajectory event is unreadable: the check track (lerped)
		local w = ReplayTrack.writer({ roundId = 1, mode = "x", scoreBefore = { A = 0, B = 0 }, actors = {} })
		w:frame(0, 0, {}, Vector3.new(0, 5, 0))
		w:event({ kind = "trajectory", data = "{broken" })
		w:frame(DT, DT, {}, Vector3.new(1, 5, 0))
		local t2 = ReplayTrack.read(w:finish(nil))
		local c2 = ReplayView.ballCache(t2)
		expect.vecNear(ReplayView.ballAt(c2, 1, 2, 0.5, DT / 2) :: Vector3, Vector3.new(0.5, 5, 0), POS_EPS)
	end)

	test("ball: a path that hits the net falls back to the check track from the net time on", function()
		-- low over-the-court shot into the net
		local net =
			Trajectory.new(Vector3.new(-10, 5, 0), Vector3.new(30, 5, 0), 100, nil, Config.Ball.Gravity, 0)
		local plan = BallSim.plan(net)
		assert(plan.netTime, "hits the net")
		local buf = record(60, { [1] = net })
		local t = ReplayTrack.read(buf)
		local cache = ReplayView.ballCache(t)
		for k = 1, 60 do
			local g = t.frames[k].gameT
			local pos = ReplayView.ballAt(cache, k, k, 0, g) :: Vector3
			local check = t:ball(k) :: Vector3
			if g >= (plan.netTime :: number) then
				expect.vecNear(pos, check, 1e-6, `frame {k}: check track after the net`)
			end
		end
	end)

	test("drawnPath (T-202 part 2c): the path ballAt draws from, nil where it doesn't", function()
		local traj = serve(100)
		local land = BallSim.plan(traj)
		local buf = record(150, { [1] = traj, [140] = false }, { noBall = { [30] = true } })
		local t = ReplayTrack.read(buf)
		local cache = ReplayView.ballCache(t)
		local flying, landed = 0, 0
		for k = 1, 150 do
			local g = t.frames[k].gameT
			local path = ReplayView.drawnPath(cache, k, g)
			local pos = ReplayView.ballAt(cache, k, k, 0, g)
			if k == 1 or k == 30 or k > 140 then
				expect.equal(path, nil, `frame {k}: hidden / old ball / cleared`)
			elseif g >= land.landTime then
				expect.equal(path, nil, `frame {k}: landed`)
				landed += 1
			else
				expect.truthy(path ~= nil, `frame {k}: flying`)
				expect.vecNear(
					Trajectory.positionAt(path :: Trajectory.Trajectory, g),
					pos :: Vector3,
					1e-9,
					`frame {k}`
				)
				flying += 1
			end
		end
		expect.truthy(flying > 30 and landed > 5, `both cases seen ({flying} flying, {landed} landed)`)
		-- a path into the net: nil from the net time on (ballAt draws the check track there)
		local net =
			Trajectory.new(Vector3.new(-10, 5, 0), Vector3.new(30, 5, 0), 100, nil, Config.Ball.Gravity, 0)
		local netT = BallSim.plan(net).netTime :: number
		local c2 = ReplayView.ballCache(ReplayTrack.read((record(60, { [1] = net }))))
		local before, after = 0, 0
		for k = 2, 60 do
			local g = c2.track.frames[k].gameT
			local path = ReplayView.drawnPath(c2, k, g)
			if g >= netT then
				expect.equal(path, nil, `net frame {k}`)
				after += 1
			else
				expect.truthy(path ~= nil, `net frame {k}: before the net`)
				before += 1
			end
		end
		expect.truthy(before > 0 and after > 0, `both sides of the net time ({before} / {after})`)
	end)

	test("ball during a freeze: gameT flat → the ball holds", function()
		local buf = record(90, { [1] = serve(100) }, { freeze = { 20, 50 } })
		local t = ReplayTrack.read(buf)
		local cache = ReplayView.ballCache(t)
		local a = ReplayView.ballAt(cache, 21, 21, 0, t.frames[21].gameT) :: Vector3
		local b = ReplayView.ballAt(cache, 45, 45, 0, t.frames[45].gameT) :: Vector3
		expect.vecNear(a, b, 0, "held")
	end)

	test("timeline markers, score, serving side, labels", function()
		local events: { ReplayTrack.Event } = {
			{ k = 10, kind = "touch", actor = 2, name = "Serve", value = Vector3.new(1, 2, 3) },
			{ k = 30, kind = "freeze", data = ReplayTrack.encodeData({ active = true }) },
			{ k = 40, kind = "unfreeze", data = ReplayTrack.encodeData({ active = false }) },
			{
				k = 61,
				kind = "score",
				name = "A",
				data = ReplayTrack.encodeData({ A = 3, B = 3, reason = "kill" }),
			},
		}
		local buf = record(61, { [1] = serve(100) }, { events = events })
		local t = ReplayTrack.read(buf)
		local m = ReplayView.markers(t)
		expect.equal(#m, 3)
		expect.equal(m[1].kind, "touch")
		expect.near(m[1].x, 9 / 60, 1e-9)
		expect.equal(m[2].kind, "freeze")
		expect.equal(m[3].kind, "point")
		expect.near(m[3].x, 1, 1e-9)
		expect.equal(ReplayView.scoreAt(t, 60).A, 2)
		expect.equal(ReplayView.scoreAt(t, 61).A, 3)
		expect.equal(ReplayView.servingSide(t), "B")
		expect.equal(ReplayView.frameLabel(t, 31, t.frames[31].realT), "frame 31 / 61  0.50 s")
		expect.near(ReplayView.fractionAtReal(t, ReplayView.realAtFraction(t, 0.25)), 0.25, 1e-9)
		expect.equal(ReplayView.realAtFraction(t, 0 / 0), t.frames[1].realT)
	end)

	test("held step key: 1 on the press, then StepRepeatHz per second", function()
		local hz = Config.Replay.StepRepeatHz
		local rows = {
			{ 0, 0, 1 },
			{ 0.05, 1, 0 },
			{ 0.1, 1, 1 },
			{ 0.35, 2, 2 },
			{ 1, 11, 0 },
			{ -1, 0, 0 },
			{ 0 / 0, 0, 0 },
		}
		for _, r in rows do
			expect.equal(ReplayView.repeatDue(r[1], r[2], hz), r[3], `held {r[1]} fired {r[2]}`)
		end
	end)

	test(
		"free camera: start behind the serving baseline looking at the net, bounds, speeds, wheel, look",
		function()
			local R = Config.Replay
			local a = ReplayCam.start("A")
			expect.vecNear(
				a.pos,
				Vector3.new(-(Court.halfLength() + R.FreeCamStartBack), R.FreeCamStartHeight, 0),
				1e-6
			)
			local look = ReplayCam.cframe(a).LookVector
			expect.truthy(
				look.X > 0.8 and look.Y < 0 and math.abs(look.Z) < 1e-6,
				`A looks at the net: {look}`
			)
			local b = ReplayCam.start("B")
			expect.truthy(b.pos.X > 0 and ReplayCam.cframe(b).LookVector.X < -0.8, "B mirrored")
			-- speeds: 1 s forward at base / fast / slow (flat look)
			for _, row in
				{ { false, false, 1 }, { true, false, R.FreeCamFastMul }, { false, true, R.FreeCamSlowMul } }
			do
				local c = { pos = Vector3.new(0, 20, 0), yaw = 0, pitch = 0, baseSpeed = R.FreeCamSpeed }
				ReplayCam.step(c, Vector3.new(0, 0, 1), 0.5, ReplayCam.multiplier(row[1], row[2]))
				expect.near(-c.pos.Z, R.FreeCamSpeed * 0.5 * row[3], 1e-4, "forward = -Z at yaw 0")
			end
			local c = { pos = Vector3.new(0, 20, 0), yaw = 0, pitch = 0, baseSpeed = R.FreeCamSpeed }
			ReplayCam.step(c, Vector3.new(1, 0, 0), 0.1, 1)
			expect.truthy(c.pos.X > 0, "right = +X at yaw 0")
			ReplayCam.step(c, Vector3.new(1, 1, 1), 0.1, 1)
			-- bounds
			local lo, hi = ReplayCam.bounds()
			local far = { pos = Vector3.new(0, 20, 0), yaw = 0, pitch = 0, baseSpeed = R.FreeCamMaxSpeed }
			ReplayCam.step(far, Vector3.new(0, 0, 1), 100, 3)
			expect.near(far.pos.Z, lo.Z, 1e-6, "clamped at -Z")
			ReplayCam.step(far, Vector3.new(0, 1, 0), 100, 3)
			expect.near(far.pos.Y, hi.Y, 1e-6, "max height")
			ReplayCam.step(far, Vector3.new(0, -1, 0), 100, 3)
			expect.near(far.pos.Y, Court.FLOOR_Y + R.FreeCamMinHeight, 1e-6, "min height")
			expect.near(hi.X, Court.halfLength() + R.FreeCamMargin, 1e-6)
			expect.vecNear(
				ReplayCam.clamp(Vector3.new(0 / 0, 0 / 0, 0 / 0)),
				Vector3.new(0, lo.Y, 0),
				0,
				"NaN-safe"
			)
			-- wheel
			local w = { pos = Vector3.zero, yaw = 0, pitch = 0, baseSpeed = R.FreeCamSpeed }
			ReplayCam.wheel(w, 1)
			expect.near(w.baseSpeed, R.FreeCamSpeed * R.FreeCamWheelStep, 1e-9)
			ReplayCam.wheel(w, -100)
			expect.equal(w.baseSpeed, R.FreeCamMinSpeed)
			ReplayCam.wheel(w, 100)
			expect.equal(w.baseSpeed, R.FreeCamMaxSpeed)
			ReplayCam.wheel(w, 0 / 0)
			expect.equal(w.baseSpeed, R.FreeCamMaxSpeed)
			-- look: mouse right turns right, pitch clamped
			local l = { pos = Vector3.zero, yaw = 0, pitch = 0, baseSpeed = 1 }
			ReplayCam.look(l, 100, 0)
			expect.truthy(ReplayCam.lookVector(l.yaw, l.pitch).X > 0, "mouse right → look right")
			ReplayCam.look(l, 0, 100000)
			expect.equal(l.pitch, -89)
			ReplayCam.step(l, Vector3.zero, 0 / 0, 1)
			expect.vecNear(l.pos, Vector3.zero, 0)
		end
	)
end
