--!strict
-- R-130: an immediate release fires only on a ball that is inside the box at the last drawn point.
-- InputController's releases come from UserInputService.InputEnded, before this frame's render step, so at the release
-- the last drawn move is R(N-1) -> R(N), wholly before the button went up. The old immediate path fired on any touch
-- of that move (sweep fraction ~= nil) and sent its entry time: a ball that left the box on it fired with a clientTime
-- before the release (a late window one frame long: 33 ms at 30 fps, 7 ms at 144). TouchMath.immediateFire fires only
-- when the point test at R(N) is inside, at max(entry, R(N) time); otherwise the release is armed, and the armed path
-- (ActionController's stepBuffers / stepSpike mirror below: sweep R(M-1) -> R(M), entry interpolated from
-- max(frameStart, releasedAt)) catches a ball that enters or crosses after the release.
--
-- Harness: the real TouchMath hit shapes (receive box, set box, spike sphere) on a root at the origin; a ball on a
-- straight line through the shape's centre; frames at k / fps (the drawn ball = the true path at frame times); the
-- release lands between frames.
-- Rows (30 / 60 / 144, receive / set / spike): leaving 1 frame and 20 ms before the release -> whiff; inside at the
-- release -> fires at the same game time (release just after t = 1, a frame at every rate) and never after the release;
-- crossing the box between the release and the next frame -> the armed path fires. Mutation: the old previous-frame
-- sweep fires the 30 fps leaving rows. Helper table + source rows (all four immediate paths use immediateServerTime).

local fs = require("@lune/fs")

local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Sweep = (from: Vector3, to: Vector3) -> number?
type Kind = { name: string, sweep: Sweep, buffer: number }

local ROOT = CFrame.new(0, 3, 0)

local KINDS: { Kind } = {
	{
		name = "Receive",
		sweep = function(a, b)
			return TouchMath.receiveSweepFraction(a, b, ROOT, 1, 0)
		end,
		buffer = Tune.get("Receive.BufferTime"),
	},
	{
		name = "Set",
		sweep = function(a, b)
			return TouchMath.setSweepFraction(a, b, ROOT, 1, 0)
		end,
		buffer = Tune.get("Set.BufferTime"),
	},
	{
		name = "Spike",
		sweep = function(a, b)
			return TouchMath.spikeSweepFraction(a, b, ROOT, 1, 0)
		end,
		buffer = Tune.get("Spike.BufferTime"),
	},
}

local FPS = { 30, 60, 144 }

local function centreOf(kind: string): Vector3
	return TouchMath.hitShape(kind :: any, ROOT, 1).centre
end

-- How long after passing the centre (moving along +X at `speed`) the ball is still inside (bisection on the point test).
local function insideAfterCentre(k: Kind, speed: number): number
	local c = centreOf(k.name)
	local lo, hi = 0, 10 / speed
	assert(k.sweep(c, c) ~= nil, "centre is inside")
	assert(k.sweep(c + Vector3.xAxis * speed * hi, c + Vector3.xAxis * speed * hi) == nil, "far is outside")
	for _ = 1, 60 do
		local mid = (lo + hi) / 2
		local p = c + Vector3.xAxis * speed * mid
		if k.sweep(p, p) ~= nil then
			lo = mid
		else
			hi = mid
		end
	end
	return lo
end

type Path = (t: number) -> Vector3

-- A ball along +X at `speed` that leaves the shape at time `exitAt`.
local function leavingPath(k: Kind, speed: number, exitAt: number): Path
	local c = centreOf(k.name)
	local centreAt = exitAt - insideAfterCentre(k, speed)
	return function(t)
		return c + Vector3.xAxis * speed * (t - centreAt)
	end
end

type ImmediateFn = (insideNow: boolean, fraction: number?, fromT: number, toT: number) -> number?

local function fixedImmediate(insideNow: boolean, fraction: number?, fromT: number, toT: number): number?
	return TouchMath.immediateFire(insideNow, fraction, fromT, toT)
end

-- Mutation: the old path (any touch of the last drawn move fires at its entry time).
local function oldImmediate(_insideNow: boolean, fraction: number?, fromT: number, toT: number): number?
	return if fraction then TouchMath.entryTime(fromT, toT, fraction) else nil
end

type Fire = { at: number, path: string }

-- One release at `releaseAt`: the immediate path on the last drawn move, then the armed path frame by frame until
-- the buffer runs out. Returns the fire (clientTime + which path) or nil = whiff.
local function release(k: Kind, fps: number, path: Path, releaseAt: number, immediate: ImmediateFn): Fire?
	local dt = 1 / fps
	local n = math.floor(releaseAt * fps + 1e-9) -- R(N): the last drawn frame at or before the release
	local tN, tPrev = n * dt, (n - 1) * dt
	local pN, pPrev = path(tN), path(tPrev)
	local at = immediate(k.sweep(pN, pN) ~= nil, k.sweep(pPrev, pN), tPrev, tN)
	if at then
		return { at = at, path = "immediate" }
	end
	local expires = releaseAt + k.buffer
	local m = n + 1
	while true do
		local t, frameStart = m * dt, (m - 1) * dt
		local fraction = k.sweep(path(frameStart), path(t))
		local from = math.max(frameStart, releaseAt)
		local enteredAt = if fraction then from + (t - from) * fraction else nil
		if enteredAt and enteredAt <= expires then
			return { at = TouchMath.entryTime(frameStart, t, fraction :: number), path = "armed" }
		elseif t > expires then
			return nil
		end
		m += 1
	end
end

local SPEED = 12 -- studs / s: slow enough that R(N-1) is still inside at 30 fps when the ball left 1 frame early

return function(test)
	test("immediateFire table", function()
		expect.equal(TouchMath.immediateFire(false, 0.5, 1, 2), nil)
		expect.equal(TouchMath.immediateFire(false, nil, 1, 2), nil)
		expect.equal(TouchMath.immediateFire(true, 0, 1, 2), 2) -- inside the whole move: at R(N), not R(N-1)
		expect.equal(TouchMath.immediateFire(true, 0.5, 1, 2), 2)
		expect.equal(TouchMath.immediateFire(true, 1, 1, 2), 2)
		expect.equal(TouchMath.immediateFire(true, nil, 1, 2), 2) -- inside at a point the sweep rounded out
	end)

	for _, k in KINDS do
		for _, fps in FPS do
			local dt = 1 / fps
			local releaseAt = 1 + 0.5 * dt -- mid-frame
			for _, lead in { { label = "1 frame", s = dt }, { label = "20 ms", s = 0.020 } } do
				test(`{k.name} {fps} fps: a ball leaving {lead.label} before the release -> whiff`, function()
					local path = leavingPath(k, SPEED, releaseAt - lead.s)
					expect.equal(release(k, fps, path, releaseAt, fixedImmediate), nil)
				end)
			end

			test(`{k.name} {fps} fps: a ball inside at the release fires at the last drawn point`, function()
				local c = centreOf(k.name)
				local path: Path = function(t)
					return c + Vector3.xAxis * SPEED * (t - 1) -- at the centre at t = 1
				end
				local rel = 1 + 0.25 * dt
				local f = release(k, fps, path, rel, fixedImmediate)
				assert(f, "fires")
				expect.equal(f.path, "immediate")
				expect.near(f.at, 1, 1e-9) -- the same game time at every fps (t = 1 is a frame at 30 / 60 / 144)
				expect.truthy(f.at <= rel)
			end)

			test(
				`{k.name} {fps} fps: a ball crossing the box between the release and the next frame -> armed fire`,
				function()
					local c = centreOf(k.name)
					local half = insideAfterCentre(k, 1) -- inside half-width in studs along X (speed 1)
					local speed = 2 * half / (0.4 * dt) -- crosses the whole box in 0.4 frame
					local rel = 1 + 0.2 * dt
					local centreAt = 1 + 0.6 * dt -- inside over (0.4 .. 0.8) dt: after the release, before R(N+1)
					local path: Path = function(t)
						return c + Vector3.xAxis * speed * (t - centreAt)
					end
					local f = release(k, fps, path, rel, fixedImmediate)
					assert(f, "fires")
					expect.equal(f.path, "armed")
					expect.truthy(f.at > rel and f.at < 1 + dt)
				end
			)
		end

		test(`{k.name} mutation: the old previous-frame sweep fires the 30 fps leaving rows`, function()
			local dt = 1 / 30
			local releaseAt = 1 + 0.5 * dt
			for _, lead in { dt, 0.020 } do
				local f = release(k, 30, leavingPath(k, SPEED, releaseAt - lead), releaseAt, oldImmediate)
				assert(f, "the old path fires")
				expect.equal(f.path, "immediate")
				expect.truthy(f.at < releaseAt) -- a clientTime before the button went up
			end
		end)
	end

	test("source: the four immediate paths fire through immediateServerTime with a point test", function()
		local s = fs.readFile("src/client/Controllers/ActionController.luau")
		local function body(name: string): string
			local a = assert(string.find(s, `local function {name}%(`), name)
			local b = assert(string.find(s, "\nend\n", a, true), name)
			return string.sub(s, a, b)
		end
		for _, case in
			{
				{ "releaseReceive", "receiveBoxFraction(root, true)" },
				{ "releaseSet", "setBoxFraction(root, true)" },
				{ "releaseSpike", "spikeFraction(root, true)" },
				{ "tryServe", "serveFireFraction(root, true)" },
			}
		do
			local b = body(case[1])
			expect.truthy(string.find(b, "immediateServerTime(", 1, true) ~= nil)
			expect.truthy(string.find(b, case[2], 1, true) ~= nil)
			expect.truthy(string.find(b, "entryServerTime(", 1, true) == nil)
		end
		expect.truthy(string.find(body("immediateServerTime"), "TouchMath.immediateFire(", 1, true) ~= nil)
	end)
end
