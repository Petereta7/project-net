--!strict
-- T-091: bot root render interpolation (BotInterp). 30 Hz replicated samples drawn at 60 / 144 fps are monotone with
-- no repeated (zero-move) frames, a teleport snaps, a stalled stream holds, rotation takes the shortest arc.

local BotInterp = require("../src/shared/BotInterp")
local Config = require("../src/shared/Config") :: any
local expect = require("./expect")

local DELAY = Config.Anim.BotRenderDelay
local MAX_STEP = Config.Net.MaxRootStep
local SPRINT = 24.4

local function intervalFor(delay: number): number
	return math.max(delay, 1 / 30) -- what BotLocomotion passes
end

-- A bot replicated at 30 Hz (each sample received on the first client frame at or after its send time), drawn at
-- `fps` with render delay `delay` for `seconds`. It stands at X = 0 (one sample sent at `restSample`) until `startAt`,
-- then runs +X at `speed`. A still bot sends nothing (its CFrame doesn't change). Returns the drawn X per frame.
local function runAt(
	fps: number,
	seconds: number,
	speed: number,
	delay: number,
	startAt: number,
	restSample: number?
): { number }
	local buf = BotInterp.new()
	local dt = 1 / fps
	local interval = intervalFor(delay)
	local nextSend = startAt
	local restSent = restSample == nil
	local xs = {}
	for frame = 0, math.floor(seconds * fps) do
		local now = frame * dt
		if not restSent and now + 1e-9 >= (restSample :: number) then
			BotInterp.push(buf, now, CFrame.new(0, 3, 0), MAX_STEP, interval)
			restSent = true
		end
		while nextSend <= now + 1e-9 do
			-- the sample sent at nextSend shows the move made during the tick before it
			local x = speed * (nextSend - startAt + (restSample and 1 / 30 or 0))
			BotInterp.push(buf, now, CFrame.new(x, 3, 0), MAX_STEP, interval)
			nextSend += 1 / 30
		end
		local cf = BotInterp.sample(buf, now - delay)
		table.insert(xs, if cf then cf.Position.X else 0)
	end
	return xs
end

-- From frame `from` on, every step is > 0 (no zero-move frame) and within 0.4-1.6x the mean step.
local function checkSteps(xs: { number }, from: number, fps: number, label: string)
	local mean = SPRINT / fps
	local minStep, maxStep = math.huge, 0
	for i = from + 1, #xs do
		local d = xs[i] - xs[i - 1]
		expect.truthy(d > 0, `{label} frame {i}: step {d} (monotone, no zero-move frame)`)
		minStep = math.min(minStep, d)
		maxStep = math.max(maxStep, d)
	end
	-- a 2-frame step (the raw 30 Hz look) would be ~2x the mean; interpolation keeps steps within ~1.6x of each other
	expect.truthy(maxStep < mean * 1.6, `{label}: max step {maxStep} vs mean {mean}`)
	expect.truthy(minStep > mean * 0.4, `{label}: min step {minStep} vs mean {mean}`)
end

local function checkSmooth(fps: number, delay: number)
	local xs = runAt(fps, 2, SPRINT, delay, 0)
	-- the first frames hold the first sample (no history yet)
	checkSteps(xs, math.ceil((delay + 0.2) * fps), fps, `fps {fps} delay {delay}`)
end

-- R-076 item 1: still from 0 to 1 s (last sample at 0.5), then 24.4 studs/s at 30 Hz.
local function checkStart(fps: number)
	local xs = runAt(fps, 2, SPRINT, DELAY, 1, 0.5)
	local first = nil
	for i = 2, #xs do
		if xs[i] - xs[i - 1] > 1e-9 then
			first = i - 1
			break
		end
	end
	expect.truthy(first ~= nil, `fps {fps}: the bot never moved`)
	checkSteps(xs, first :: number, fps, `start fps {fps}`)
end

return function(test)
	test("render delay default is one 30 Hz interval", function()
		expect.near(DELAY, 1 / 30, 1e-9)
	end)

	test("30 Hz samples at 60 fps: monotone, no 2-frame steps", function()
		checkSmooth(60, DELAY)
	end)

	test("30 Hz samples at 144 fps: monotone, no 2-frame steps", function()
		checkSmooth(144, DELAY)
	end)

	test("R-076: 30 Hz samples at 30 fps (class F): monotone, even steps", function()
		checkSmooth(30, DELAY)
	end)

	test("R-076: render delay 0.2 (TuneList max) at 60 fps: still interpolated", function()
		checkSmooth(60, 0.2)
	end)

	test("R-076: start from rest at 30 / 60 / 144 fps: no whole-step jump, no stall after it", function()
		for _, fps in { 30, 60, 144 } do
			checkStart(fps)
		end
	end)

	test("R-076: a rest gap inserts the held pose one interval before the new sample", function()
		local buf = BotInterp.new()
		BotInterp.push(buf, 0.5, CFrame.new(0, 3, 0), MAX_STEP, 1 / 30)
		BotInterp.push(buf, 1, CFrame.new(0.8, 3, 0), MAX_STEP, 1 / 30)
		expect.near((BotInterp.sample(buf, 0.9) :: CFrame).Position.X, 0, 1e-6)
		expect.near((BotInterp.sample(buf, 1 - 1 / 60) :: CFrame).Position.X, 0.4, 1e-6)
		-- a normal 30 Hz stream (gap = 1 interval, or 1.5 with a late frame) inserts nothing
		BotInterp.push(buf, 1 + 1.5 / 30, CFrame.new(1.6, 3, 0), MAX_STEP, 1 / 30)
		expect.equal(#buf.samples, 4)
	end)

	test("empty buffer samples nil; one sample holds", function()
		local buf = BotInterp.new()
		expect.equal(BotInterp.sample(buf, 1), nil)
		BotInterp.push(buf, 1, CFrame.new(1, 2, 3), MAX_STEP, 1 / 30)
		expect.equal((BotInterp.sample(buf, 0) :: CFrame).Position, Vector3.new(1, 2, 3))
		expect.equal((BotInterp.sample(buf, 5) :: CFrame).Position, Vector3.new(1, 2, 3))
	end)

	test("midpoint lerps position", function()
		local buf = BotInterp.new()
		BotInterp.push(buf, 0, CFrame.new(0, 3, 0), MAX_STEP, 1) -- interval 1: no rest-gap copy
		BotInterp.push(buf, 0.1, CFrame.new(1, 3, 0), MAX_STEP, 1) -- interval 1: no rest-gap copy
		expect.near((BotInterp.sample(buf, 0.05) :: CFrame).Position.X, 0.5, 1e-6)
	end)

	test("a teleport snaps with no blend", function()
		local buf = BotInterp.new()
		BotInterp.push(buf, 0, CFrame.new(0, 3, 0), MAX_STEP, 1 / 30)
		BotInterp.push(buf, 1 / 30, CFrame.new(0.8, 3, 0), MAX_STEP, 1 / 30)
		local tele = BotInterp.push(buf, 2 / 30, CFrame.new(40, 3, 10), MAX_STEP, 1 / 30)
		expect.truthy(tele, "jump > MaxRootStep is a teleport")
		-- even a render time between the old samples shows the new place
		expect.equal((BotInterp.sample(buf, 1 / 60) :: CFrame).Position, Vector3.new(40, 3, 10))
		expect.equal((BotInterp.sample(buf, 2 / 30) :: CFrame).Position, Vector3.new(40, 3, 10))
		local small = BotInterp.push(buf, 3 / 30, CFrame.new(40.8, 3, 10), MAX_STEP, 1 / 30)
		expect.equal(small, false, "a running step is not a teleport")
	end)

	test("a stalled stream holds the latest sample (no extrapolation)", function()
		local buf = BotInterp.new()
		for k = 0, 5 do
			BotInterp.push(buf, k / 30, CFrame.new(0.8 * k, 3, 0), MAX_STEP, 1 / 30)
		end
		for _, renderT in { 5 / 30, 0.3, 1, 10 } do
			expect.near((BotInterp.sample(buf, renderT) :: CFrame).Position.X, 4, 1e-6)
		end
	end)

	test("rotation takes the shortest arc", function()
		local buf = BotInterp.new()
		local a = CFrame.Angles(0, math.rad(170), 0)
		local b = CFrame.Angles(0, math.rad(-170), 0)
		BotInterp.push(buf, 0, a, MAX_STEP, 1) -- interval 1: no rest-gap copy
		BotInterp.push(buf, 1, b, MAX_STEP, 1) -- interval 1: no rest-gap copy
		local mid = BotInterp.sample(buf, 0.5) :: CFrame
		-- the short way passes through 180 (look vector ~ +Z), the long way through 0 (look ~ -Z)
		local look = mid.LookVector
		expect.truthy(look.Z > 0.99, `mid look {look} should face +Z (yaw 180)`)
	end)

	test("receive times never go backwards", function()
		local buf = BotInterp.new()
		BotInterp.push(buf, 1, CFrame.new(0, 3, 0), MAX_STEP, 1 / 30)
		BotInterp.push(buf, 0.5, CFrame.new(1, 3, 0), MAX_STEP, 1 / 30)
		expect.equal((BotInterp.sample(buf, 1) :: CFrame).Position.X, 1)
	end)

	-- STANDBY mutation rows (Coder B, Dec 4): a 39-mutant sweep over src/shared/BotInterp.luau vs this spec (the only
	-- one that requires it) left 15 survivors; the rows below kill 12. Equivalent (noted, no row): `t < last.t` ->
	-- `t <= last.t` (an equal time is clamped to itself), `renderT <= s[1].t` -> `<` and `renderT >= a.t` -> `>`
	-- (the boundary time falls to the neighbouring pair, which lerps at alpha 0 / 1 to the same sample).
	test("mutation: the buffer keeps exactly the newest 16 samples", function()
		local buf = BotInterp.new()
		for k = 0, 39 do
			BotInterp.push(buf, k / 30, CFrame.new(0.5 * k, 3, 0), MAX_STEP, 1 / 30)
		end
		expect.equal(#buf.samples, 16)
		expect.near(buf.samples[1].t, 24 / 30, 1e-9)
		expect.near(buf.samples[16].cf.Position.X, 0.5 * 39, 1e-6)
	end)

	test("mutation: teleport threshold is a step strictly over MaxRootStep", function()
		expect.equal(MAX_STEP, 6) -- the steps below are picked around 6 (halved / doubled mutants)
		local function step(d: number): boolean
			local buf = BotInterp.new()
			BotInterp.push(buf, 0, CFrame.new(0, 3, 0), MAX_STEP, 1 / 30)
			return BotInterp.push(buf, 1 / 30, CFrame.new(d, 3, 0), MAX_STEP, 1 / 30)
		end
		expect.equal(step(MAX_STEP * 0.8), false, "a step under MaxRootStep blends")
		expect.equal(step(MAX_STEP), false, "a step of exactly MaxRootStep blends")
		expect.equal(step(MAX_STEP * 1.5), true, "a step 1.5x MaxRootStep is a teleport")
	end)

	test("mutation: the rest gap inserts a copy only past 2 intervals", function()
		local function count(gap: number): number
			local buf = BotInterp.new()
			BotInterp.push(buf, 0, CFrame.new(0, 3, 0), MAX_STEP, 0.25)
			BotInterp.push(buf, gap, CFrame.new(1, 3, 0), MAX_STEP, 0.25)
			return #buf.samples
		end
		expect.equal(count(0.5), 2, "a gap of exactly 2 intervals inserts nothing")
		expect.equal(count(0.625), 3, "a gap of 2.5 intervals inserts the held pose")
	end)

	test("mutation: a late sample is clamped to the newest receive time", function()
		local buf = BotInterp.new()
		BotInterp.push(buf, 1, CFrame.new(0, 3, 0), MAX_STEP, 1 / 30)
		BotInterp.push(buf, 0.5, CFrame.new(1, 3, 0), MAX_STEP, 1 / 30)
		expect.equal(buf.samples[2].t, 1)
		-- before the clamped time the bot still holds the first sample
		expect.equal((BotInterp.sample(buf, 0.75) :: CFrame).Position.X, 0)
	end)

	test("mutation: a render time before the oldest of several samples holds the oldest", function()
		local buf = BotInterp.new()
		BotInterp.push(buf, 0, CFrame.new(0, 3, 0), MAX_STEP, 1 / 30)
		BotInterp.push(buf, 1 / 30, CFrame.new(0.8, 3, 0), MAX_STEP, 1 / 30)
		expect.equal((BotInterp.sample(buf, -1) :: CFrame).Position.X, 0)
	end)

	test("mutation: a span under 1e-9 s draws the newer sample (no divide by ~0)", function()
		local buf = BotInterp.new()
		BotInterp.push(buf, 1, CFrame.new(0, 3, 0), MAX_STEP, 1)
		BotInterp.push(buf, 1 + 1e-10, CFrame.new(1, 3, 0), MAX_STEP, 1)
		expect.equal((BotInterp.sample(buf, 1 + 5e-11) :: CFrame).Position.X, 1)
	end)

	test("mutation: a NaN render time (class D) draws the newest sample, never nil", function()
		local buf = BotInterp.new()
		BotInterp.push(buf, 0, CFrame.new(0, 3, 0), MAX_STEP, 1 / 30)
		BotInterp.push(buf, 1 / 30, CFrame.new(0.8, 3, 0), MAX_STEP, 1 / 30)
		local cf = BotInterp.sample(buf, 0 / 0)
		expect.truthy(cf ~= nil, "NaN render time returned nil")
		expect.near((cf :: CFrame).Position.X, 0.8, 1e-6)
	end)
end
