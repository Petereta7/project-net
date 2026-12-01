--!strict
-- R-164 (A-122): another actor's corner spike adopted late on an in-reach client (drawn clock = real clock, R-072 /
-- A-064). Until the spike's path arrives the drawn ball keeps flying on the set; at the adoption the R-072 offset is
-- split: its part in the spike's vertical plane decays over Ball.ReconcileTime (as before), its sideways part over
-- Ball.SideCatchupFrames drawn frames. Model of Q-078's frame table: contact at t = 0, the path adopted at t = lateness,
-- frames at 30 / 60 / 144 fps; "lateral" = distance off the spike's vertical plane.

local Config = require("../src/shared/Config")
local Reconcile = require("../src/shared/Reconcile")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local CONTACT = Vector3.new(-3.86, 19.57, 0)
local SET_V = Vector3.new(19, -2, 0) -- Q-078: the set past the contact, ~19 studs/s
local CORNER_TO = Vector3.new(42.6, 0, 21.27) -- 24.6 deg corner
local STRAIGHT_TO = Vector3.new(42.6, 0, 0)

local function spikeVelocity(to: Vector3): Vector3
	local h = Vector3.new(to.X - CONTACT.X, 0, to.Z - CONTACT.Z).Unit * 140
	return Vector3.new(h.X, -25, h.Z)
end

type Row = { t: number, pos: Vector3, lateral: number, clock: number, adopted: boolean, frame: number }

-- Drawn frames from the contact to +0.3 s. `mode`: "split" (R-164), "plain" (R-072 before: one smoothstep offset).
local function run(to: Vector3, lateness: number, fps: number, mode: "split" | "plain"): { Row }
	local set = Trajectory.new(CONTACT, SET_V, 0)
	local spikeV = spikeVelocity(to)
	local spike = Trajectory.new(CONTACT, spikeV, 0)
	local n = Vector3.new(-spikeV.Z, 0, spikeV.X).Unit
	local frames = Tune.get("Ball.SideCatchupFrames")
	local rows: { Row } = {}
	local lastPos: Vector3? = nil
	local along: Vector3?, side: Vector3?, offset: Vector3? = nil, nil, nil
	local frame = 0
	local dt = 1 / fps
	local phase = dt * 0.37 -- frames not aligned with the contact or the adoption
	local t = phase
	while t <= 0.3 do
		local clock = t -- in reach: drawn clock = real clock (unchanged by R-164)
		local pos: Vector3
		if t < lateness then
			pos = Trajectory.positionAt(set, clock)
		else
			if not offset then
				-- adoption between the previous frame and this one: offset = where the ball is drawn - the path now
				local from = lastPos or Trajectory.positionAt(set, lateness)
				offset = Reconcile.offsetFrom(from, Trajectory.positionAt(spike, lateness))
				along, side = Reconcile.splitOffset(offset :: Vector3, Trajectory.velocityAt(spike, lateness))
			end
			local elapsed = t - lateness
			frame += 1
			pos = Trajectory.positionAt(spike, clock)
			if elapsed < Config.Ball.ReconcileTime then
				if mode == "split" then
					pos += Reconcile.splitOffsetAt(
						along :: Vector3,
						side :: Vector3,
						elapsed,
						Config.Ball.ReconcileTime,
						frame,
						frames
					)
				else
					pos += Reconcile.offsetAt(offset :: Vector3, elapsed, Config.Ball.ReconcileTime)
				end
			end
		end
		table.insert(rows, {
			t = t,
			pos = pos,
			lateral = (pos - CONTACT):Dot(n),
			clock = clock,
			adopted = t >= lateness,
			frame = frame,
		})
		lastPos = pos
		t += dt
	end
	return rows
end

local function maxLateral(rows: { Row }, fromFrame: number): number
	local m = 0
	for _, r in rows do
		if r.adopted and r.frame >= fromFrame then
			m = math.max(m, math.abs(r.lateral))
		end
	end
	return m
end

local function lateralAtAdoption(rows: { Row }): number
	local last = 0
	for _, r in rows do
		if r.adopted then
			break
		end
		last = math.abs(r.lateral)
	end
	return last
end

return function(test)
	test(
		"splitOffset: sideways = off the path's vertical plane, horizontal, sums back to the offset",
		function()
			local offset = Vector3.new(1.6, -0.3, 0.2)
			local dir = Vector3.new(130, -25, 60)
			local along, side = Reconcile.splitOffset(offset, dir)
			expect.vecNear(along + side, offset, 1e-6, "sum")
			expect.near(side.Y, 0, 1e-9, "sideways is horizontal")
			expect.near(side:Dot(Vector3.new(dir.X, 0, dir.Z)), 0, 1e-5, "normal to the path's heading")
			expect.near(along:Dot(Vector3.new(-dir.Z, 0, dir.X)), 0, 1e-5, "the rest is in the plane")
			local a2, s2 = Reconcile.splitOffset(offset, Vector3.new(0, -40, 0))
			expect.vecNear(a2, offset, 1e-12, "a vertical path: no split")
			expect.vecNear(s2, Vector3.zero, 1e-12, "a vertical path: no sideways")
			local a3, s3 = Reconcile.splitOffset(Vector3.new(2, 0.5, 0), Vector3.new(140, -25, 0))
			expect.vecNear(a3, Vector3.new(2, 0.5, 0), 1e-12, "in-plane offset stays whole")
			expect.vecNear(s3, Vector3.zero, 1e-12, "in-plane offset: no sideways")
		end
	)

	test(
		"sideAt / splitOffsetAt: linear over the frames, gone after them, 0 frames = gone at once",
		function()
			local side = Vector3.new(0, 0, -0.66)
			expect.vecNear(Reconcile.sideAt(side, 0, 2), side, 1e-12, "frame 0 = whole")
			expect.vecNear(Reconcile.sideAt(side, 1, 2), side * 0.5, 1e-12, "frame 1 of 2 = half")
			expect.vecNear(Reconcile.sideAt(side, 2, 2), Vector3.zero, 1e-12, "frame 2 of 2 = gone")
			expect.vecNear(Reconcile.sideAt(side, 7, 2), Vector3.zero, 1e-12, "stays gone")
			expect.vecNear(Reconcile.sideAt(side, 1, 0), Vector3.zero, 1e-12, "0 frames")
			local along = Vector3.new(1.5, -0.2, 0)
			expect.vecNear(
				Reconcile.splitOffsetAt(along, side, 0.03, 0.1, 5, 2),
				Reconcile.offsetAt(along, 0.03, 0.1),
				1e-12,
				"after the sideways frames: the plain R-072 decay of the in-plane part"
			)
			expect.equal(Tune.get("Ball.SideCatchupFrames"), 2, "default")
		end
	)

	test(
		"Q-078 corner spike, near viewer, lag 0.1 (lateness 0.116): sideways <= 0.1 from frame 2 at 30 / 60 / 144 fps",
		function()
			for _, fps in { 30, 60, 144 } do
				local rows = run(CORNER_TO, 0.116, fps, "split")
				local before = lateralAtAdoption(rows)
				local after1 = maxLateral(rows, 1)
				local after2 = maxLateral(rows, 2)
				print(
					string.format(
						"[R-164] %d fps lag 0.1: lateral at the adoption %.3f, max after %.3f, from frame 2 %.3f",
						fps,
						before,
						after1,
						after2
					)
				)
				expect.truthy(before > 0.4, `{fps} fps: the overshoot on the set is there ({before})`)
				expect.truthy(
					after1 <= before * 0.5 + 0.05,
					`{fps} fps: frame 1 halves it ({after1} vs {before})`
				)
				expect.truthy(after2 <= 0.1, `{fps} fps: <= 0.1 from frame 2 ({after2})`)
			end
		end
	)

	test("frame table at 60 fps, lag 0.1 (Q-078 layout)", function()
		local rows = run(CORNER_TO, 0.116, 60, "split")
		local plain = run(CORNER_TO, 0.116, 60, "plain")
		for i, r in rows do
			print(
				string.format(
					"[R-164]  t %+.3f  %s  drawn %.2f / %.2f / %.2f  lateral %+.3f  (before R-164 %+.3f)",
					r.t,
					if r.adopted then `frame {r.frame}` else "on the set",
					r.pos.X,
					r.pos.Y,
					r.pos.Z,
					r.lateral,
					plain[i].lateral
				)
			)
			expect.equal(r.clock, plain[i].clock, "the drawn clock is the same with and without the split")
		end
	end)

	test("mutation: no split (the R-072 offset as one) keeps the kink, caught at every fps", function()
		for _, fps in { 30, 60, 144 } do
			local after2 = maxLateral(run(CORNER_TO, 0.116, fps, "plain"), 2)
			expect.truthy(after2 > 0.1, `{fps} fps: plain catch-up still {after2} sideways at frame 2`)
		end
	end)

	test(
		"straight spike: drawn positions identical to the R-072 catch-up (nothing sideways to split)",
		function()
			for _, fps in { 30, 60, 144 } do
				local a, b = run(STRAIGHT_TO, 0.116, fps, "split"), run(STRAIGHT_TO, 0.116, fps, "plain")
				expect.equal(#a, #b, "same frames")
				for i in a do
					expect.vecNear(a[i].pos, b[i].pos, 1e-9, `{fps} fps frame {i}`)
				end
			end
		end
	)

	test("lag 0 (lateness 0.032): sideways stays small before and after", function()
		for _, fps in { 30, 60, 144 } do
			local rows = run(CORNER_TO, 0.032, fps, "split")
			expect.truthy(lateralAtAdoption(rows) <= 0.3, `{fps} fps before`)
			expect.truthy(maxLateral(rows, 2) <= 0.1, `{fps} fps after`)
		end
	end)
end
