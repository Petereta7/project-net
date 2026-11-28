--!strict
-- T-091: bot root render interpolation (BotInterp). 30 Hz replicated samples drawn at 60 / 144 fps are monotone with
-- no repeated (zero-move) frames, a teleport snaps, a stalled stream holds, rotation takes the shortest arc.

local BotInterp = require("../src/shared/BotInterp")
local Config = require("../src/shared/Config") :: any
local expect = require("./expect")

local DELAY = Config.Anim.BotRenderDelay
local MAX_STEP = Config.Net.MaxRootStep
local SPRINT = 24.4

-- A bot running +X at `speed`, replicated at 30 Hz (each sample received on the first client frame at or after its
-- send time), drawn at `fps` for `seconds`. Returns the drawn X per frame.
local function runAt(fps: number, seconds: number, speed: number): { number }
	local buf = BotInterp.new()
	local dt = 1 / fps
	local nextSend = 0
	local xs = {}
	for frame = 0, math.floor(seconds * fps) do
		local now = frame * dt
		while nextSend <= now + 1e-9 do
			BotInterp.push(buf, now, CFrame.new(speed * nextSend, 3, 0), MAX_STEP)
			nextSend += 1 / 30
		end
		local cf = BotInterp.sample(buf, now - DELAY)
		table.insert(xs, (cf :: CFrame).Position.X)
	end
	return xs
end

local function checkSmooth(fps: number)
	local xs = runAt(fps, 2, SPRINT)
	local warm = math.ceil(0.2 * fps) -- the first frames hold the first sample (no history yet)
	local minStep, maxStep = math.huge, 0
	for i = warm + 1, #xs do
		local d = xs[i] - xs[i - 1]
		expect.truthy(d > 0, `fps {fps} frame {i}: step {d} (monotone, no zero-move frame)`)
		minStep = math.min(minStep, d)
		maxStep = math.max(maxStep, d)
	end
	-- a 2-frame step (the raw 30 Hz look) would be ~2x the mean; interpolation keeps steps within ~1.6x of each other
	local mean = SPRINT / fps
	expect.truthy(maxStep < mean * 1.6, `fps {fps}: max step {maxStep} vs mean {mean}`)
	expect.truthy(minStep > mean * 0.4, `fps {fps}: min step {minStep} vs mean {mean}`)
end

return function(test)
	test("render delay default is one 30 Hz interval", function()
		expect.near(DELAY, 1 / 30, 1e-9)
	end)

	test("30 Hz samples at 60 fps: monotone, no 2-frame steps", function()
		checkSmooth(60)
	end)

	test("30 Hz samples at 144 fps: monotone, no 2-frame steps", function()
		checkSmooth(144)
	end)

	test("empty buffer samples nil; one sample holds", function()
		local buf = BotInterp.new()
		expect.equal(BotInterp.sample(buf, 1), nil)
		BotInterp.push(buf, 1, CFrame.new(1, 2, 3), MAX_STEP)
		expect.equal((BotInterp.sample(buf, 0) :: CFrame).Position, Vector3.new(1, 2, 3))
		expect.equal((BotInterp.sample(buf, 5) :: CFrame).Position, Vector3.new(1, 2, 3))
	end)

	test("midpoint lerps position", function()
		local buf = BotInterp.new()
		BotInterp.push(buf, 0, CFrame.new(0, 3, 0), MAX_STEP)
		BotInterp.push(buf, 0.1, CFrame.new(1, 3, 0), MAX_STEP)
		expect.near((BotInterp.sample(buf, 0.05) :: CFrame).Position.X, 0.5, 1e-6)
	end)

	test("a teleport snaps with no blend", function()
		local buf = BotInterp.new()
		BotInterp.push(buf, 0, CFrame.new(0, 3, 0), MAX_STEP)
		BotInterp.push(buf, 1 / 30, CFrame.new(0.8, 3, 0), MAX_STEP)
		local tele = BotInterp.push(buf, 2 / 30, CFrame.new(40, 3, 10), MAX_STEP)
		expect.truthy(tele, "jump > MaxRootStep is a teleport")
		-- even a render time between the old samples shows the new place
		expect.equal((BotInterp.sample(buf, 1 / 60) :: CFrame).Position, Vector3.new(40, 3, 10))
		expect.equal((BotInterp.sample(buf, 2 / 30) :: CFrame).Position, Vector3.new(40, 3, 10))
		local small = BotInterp.push(buf, 3 / 30, CFrame.new(40.8, 3, 10), MAX_STEP)
		expect.equal(small, false, "a running step is not a teleport")
	end)

	test("a stalled stream holds the latest sample (no extrapolation)", function()
		local buf = BotInterp.new()
		for k = 0, 5 do
			BotInterp.push(buf, k / 30, CFrame.new(0.8 * k, 3, 0), MAX_STEP)
		end
		for _, renderT in { 5 / 30, 0.3, 1, 10 } do
			expect.near((BotInterp.sample(buf, renderT) :: CFrame).Position.X, 4, 1e-6)
		end
	end)

	test("rotation takes the shortest arc", function()
		local buf = BotInterp.new()
		local a = CFrame.Angles(0, math.rad(170), 0)
		local b = CFrame.Angles(0, math.rad(-170), 0)
		BotInterp.push(buf, 0, a, MAX_STEP)
		BotInterp.push(buf, 1, b, MAX_STEP)
		local mid = BotInterp.sample(buf, 0.5) :: CFrame
		-- the short way passes through 180 (look vector ~ +Z), the long way through 0 (look ~ -Z)
		local look = mid.LookVector
		expect.truthy(look.Z > 0.99, `mid look {look} should face +Z (yaw 180)`)
	end)

	test("receive times never go backwards", function()
		local buf = BotInterp.new()
		BotInterp.push(buf, 1, CFrame.new(0, 3, 0), MAX_STEP)
		BotInterp.push(buf, 0.5, CFrame.new(1, 3, 0), MAX_STEP)
		expect.equal((BotInterp.sample(buf, 1) :: CFrame).Position.X, 1)
	end)
end
