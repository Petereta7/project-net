--!strict
-- T-179 (human 7:55 / 8:00 PM PST Dec 4): the receive / set / spike press window is 0.5 s for all three. A release before
-- the ball is in the box stays armed Receive / Set / Spike.BufferTime (0.5 s each; Serve's 0.1 is unchanged); a release
-- with the ball already inside fires on that frame.
--
-- Harness: the real hit shapes (TouchMath receive box, set box, spike sphere) on a still root; a real ballistic
-- Trajectory that drops through the shape's centre; the client's drawn ball = the path at frame times (30 / 60 / 144
-- fps, the release between frames). The armed path is InputLogic.bufferStep frame by frame (ActionController's
-- armed receive / set / spike rule); the press-inside path is TouchMath.immediateFire on the last drawn move (R-130).
-- The server half is TouchService's hit test: <kind>SweepHit over TouchMath.serverSweepSegment(traj, clientTime) with
-- Net.HitTolerance, at the clientTime the client sends.
--
-- T-249 (human 10:05 PM Dec 7): 0.85 s for all three (was 0.5). Rows: each kind fires when the ball enters
-- BufferTime - 0.01 s after the release and the server accepts that time; BufferTime + 0.01 s ->
-- expires with no touch; released with the ball inside -> fires at the last drawn frame (never after the release) and
-- the server accepts it. Defaults row (0.85 x 3, Serve 0.1). Mutation row: <kind>.BufferTime 0.1 (the old
-- set / spike value) turns the 0.49 s row into a whiff. Source row: the three arm sites read their own key.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local InputLogic = require("../src/shared/InputLogic")
local Trajectory = require("../src/shared/Trajectory")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Sweep = (from: Vector3, to: Vector3) -> number?
type Hit = (from: Vector3, to: Vector3) -> boolean
type Kind = { name: string, key: string, sweep: Sweep, serverHit: Hit }

local ROOT = CFrame.new(0, 3, 0)
local TOL = Config.Net.HitTolerance

local KINDS: { Kind } = {
	{
		name = "Receive",
		key = "Receive.BufferTime",
		sweep = function(a, b)
			return TouchMath.receiveSweepFraction(a, b, ROOT, 1, 0)
		end,
		serverHit = function(a, b)
			return TouchMath.receiveSweepHit(a, b, ROOT, 1, TOL)
		end,
	},
	{
		name = "Set",
		key = "Set.BufferTime",
		sweep = function(a, b)
			return TouchMath.setSweepFraction(a, b, ROOT, 1, 0)
		end,
		serverHit = function(a, b)
			return TouchMath.setSweepHit(a, b, ROOT, 1, TOL)
		end,
	},
	{
		name = "Spike",
		key = "Spike.BufferTime",
		sweep = function(a, b)
			return TouchMath.spikeSweepFraction(a, b, ROOT, 1, 0)
		end,
		serverHit = function(a, b)
			return TouchMath.spikeSweepHit(a, b, ROOT, 1, TOL)
		end,
	},
}

local FPS = { 30, 60, 144 }
local T0 = 10 -- the path's start (game time)
local FLIGHT = 1.4 -- s from the start to the shape's centre

-- A ball (no drag) whose arc peaks at the shape's centre FLIGHT s after T0, coming in from the side at 10 studs / s,
-- so it stays inside long enough for the press-inside row at 30 fps.
local function pathFor(k: Kind): Trajectory.Trajectory
	local c = TouchMath.hitShape(k.name :: any, ROOT, 1).centre
	local g = Config.Ball.Gravity
	local p0 = c - Vector3.new(14, 0.5 * g * FLIGHT * FLIGHT, 0)
	local v0 = Vector3.new(14 / FLIGHT, g * FLIGHT, 0)
	return Trajectory.new(p0, v0, T0, nil, g, 0)
end

local function inside(k: Kind, traj: Trajectory.Trajectory, t: number): boolean
	local p = Trajectory.positionAt(traj, t)
	return k.sweep(p, p) ~= nil
end

-- The first time the ball is inside the shape (bisection between the start, outside, and the centre time, inside).
local function entryOf(k: Kind, traj: Trajectory.Trajectory): number
	local lo, hi = T0, T0 + FLIGHT
	assert(not inside(k, traj, lo), `{k.name}: the start is outside`)
	assert(inside(k, traj, hi), `{k.name}: the centre is inside`)
	for _ = 1, 60 do
		local mid = (lo + hi) / 2
		if inside(k, traj, mid) then
			hi = mid
		else
			lo = mid
		end
	end
	return hi
end

-- One release at `releaseAt` with the ball outside: the armed path (InputLogic.bufferStep) frame by frame on the drawn
-- ball, the sweep from max(frameStart, release). Returns the clientTime sent (nil = expired, a whiff).
local function armed(
	k: Kind,
	traj: Trajectory.Trajectory,
	fps: number,
	releaseAt: number,
	buffer: number?
): number?
	local dt = 1 / fps
	local expires = releaseAt + (buffer or Tune.get(k.key))
	local m = math.floor(releaseAt * fps + 1e-9) + 1
	for _ = 1, 10 * fps do
		local t, frameStart = m * dt, (m - 1) * dt
		local from = math.max(frameStart, releaseAt)
		local fraction = k.sweep(Trajectory.positionAt(traj, from), Trajectory.positionAt(traj, t))
		local verdict, enteredAt = InputLogic.bufferStep(releaseAt, expires, t, frameStart, fraction)
		if verdict == "fire" then
			return enteredAt
		elseif verdict == "expire" then
			return nil
		end
		m += 1
	end
	error("the armed press neither fired nor expired")
end

local function serverAccepts(k: Kind, traj: Trajectory.Trajectory, clientTime: number): boolean
	local from, to = TouchMath.serverSweepSegment(traj, clientTime)
	return k.serverHit(from, to)
end

return function(test)
	test("T-249 defaults: receive / set / spike 0.85 s (T-179's 0.5 before), serve unchanged 0.1", function()
		for _, k in KINDS do
			expect.near(Tune.get(k.key), 0.85, 1e-12, k.key)
			expect.near(Tune.default(k.key) :: number, 0.85, 1e-12, `{k.key} default`)
		end
		expect.near(Tune.get("Serve.BufferTime"), 0.1, 1e-12, "Serve.BufferTime unchanged")
	end)

	for _, k in KINDS do
		test(
			`{k.name}: released BufferTime - 0.01 (0.84 s) before the ball enters -> touches, the server accepts the time`,
			function()
				local traj = pathFor(k)
				local entry = entryOf(k, traj)
				for _, fps in FPS do
					local r = entry - (Tune.get(k.key) - 0.01)
					assert(r >= T0, "the release is on the path")
					expect.truthy(not inside(k, traj, r), `{fps}: outside at the release`)
					local at = armed(k, traj, fps, r)
					assert(at, `{k.name} {fps} fps: 0.84 s early must touch`)
					expect.near(at, entry, 2e-3, `{fps}: clientTime = the entry`)
					expect.truthy(at >= r, `{fps}: never before the release`)
					expect.truthy(
						serverAccepts(k, traj, at),
						`{k.name} {fps} fps: the server accepts the sent time`
					)
				end
			end
		)

		test(
			`{k.name}: released BufferTime + 0.01 (0.86 s) before the ball enters -> no touch (expires)`,
			function()
				local traj = pathFor(k)
				local entry = entryOf(k, traj)
				for _, fps in FPS do
					local r = entry - (Tune.get(k.key) + 0.01)
					assert(r >= T0, "the release is on the path")
					expect.equal(armed(k, traj, fps, r), nil, `{k.name} {fps} fps: 0.86 s early whiffs`)
				end
			end
		)

		test(`{k.name}: released with the ball already inside -> touches on that frame`, function()
			local traj = pathFor(k)
			local entry = entryOf(k, traj)
			for _, fps in FPS do
				local dt = 1 / fps
				-- the release lands 0.4 of a frame after a drawn frame at least 0.05 s past the entry
				local n = math.ceil((entry + 0.05) * fps)
				local r = (n + 0.4) * dt
				local tN, tPrev = n * dt, (n - 1) * dt
				local pN, pPrev = Trajectory.positionAt(traj, tN), Trajectory.positionAt(traj, tPrev)
				local insideNow = k.sweep(pN, pN) ~= nil
				expect.truthy(insideNow, `{k.name} {fps}: the ball is inside at the last drawn frame`)
				local at = TouchMath.immediateFire(insideNow, k.sweep(pPrev, pN), tPrev, tN)
				assert(at, `{k.name} {fps} fps: a press with the ball inside fires at once`)
				expect.near(at, tN, 1e-9, `{fps}: at the last drawn frame`)
				expect.truthy(at <= r, `{fps}: not after the release`)
				expect.truthy(serverAccepts(k, traj, at), `{k.name} {fps} fps: the server accepts it`)
			end
		end)

		test(`{k.name} mutation: BufferTime 0.1 (the old set / spike value) whiffs the 0.49 s row`, function()
			local traj = pathFor(k)
			local entry = entryOf(k, traj)
			-- passed straight in: TuneList's live range for a 0.5 default ([0.125, 1.5]) refuses 0.1
			for _, fps in FPS do
				expect.equal(armed(k, traj, fps, entry - 0.49, 0.1), nil, `{k.name} {fps} fps at 0.1`)
			end
		end)
	end

	test("source: each arm site reads its own BufferTime key", function()
		local s = fs.readFile("src/client/Controllers/ActionController.luau")
		for _, needle in
			{
				'expires = t + Tune.get("Receive.BufferTime")',
				'expires = t + Tune.get("Spike.BufferTime")',
				'InputLogic.armSet(st, t, charge, back, Tune.get("Set.BufferTime"))',
			}
		do
			expect.truthy(string.find(s, needle, 1, true) ~= nil, needle)
		end
	end)
end
