--!strict
-- T-088: bots move with the players' locomotion animations. Pure parts: PoseMath.observedVelocity (a bot's anchored
-- root reports no velocity, so the client differences its replicated position) and LocomotionMath (the R15 Animate
-- script's idle / walk / run / jump / fall thresholds), plus a bot path at 60 fps driving the shuffle layer's weight.

local Config = require("../src/shared/Config") :: any
local LocomotionMath = require("../src/shared/LocomotionMath")
local PoseMath = require("../src/shared/PoseMath")
local expect = require("./expect")

local TAU = Config.Anim.BotVelocitySmooth
local MAX_STEP = Config.Net.MaxRootStep
local SPRINT = 24.4

-- Walk a root at `vel` for `seconds` at `fps`; positions replicate every `replicateEvery` frames (1 = every frame).
local function run(vel: Vector3, fps: number, seconds: number, replicateEvery: number?): Vector3
	local dt = 1 / fps
	local every = replicateEvery or 1
	local truePos = Vector3.new(0, 3, 0)
	local prevPos: Vector3? = truePos -- the bot stood here (seen) before it started moving at t = 0
	local v = Vector3.zero
	local seen = truePos
	for frame = 1, math.floor(seconds * fps + 0.5) do
		truePos += vel * dt
		if frame % every == 0 then
			seen = truePos
		end
		v = PoseMath.observedVelocity(prevPos, seen, dt, v, TAU, MAX_STEP)
		prevPos = seen
	end
	return v
end

return function(test)
	-- An exponential smoother started from rest leaves exp(-t / tau) of the step: at tau 0.08 that is 2.35 % at 0.3 s
	-- and 1.25 % at 0.35 s, so the T-088 "2 % after 0.3 s" row is checked as <= 2.5 % at 0.3 s and <= 2 % at 0.35 s.
	test(
		"T-088 observedVelocity: 24.4 studs/s within 2.5 % at 0.3 s, 2 % at 0.35 s, at 30 / 60 / 144 fps",
		function()
			local vel = Vector3.new(SPRINT * 0.6, 0, -SPRINT * 0.8)
			for _, fps in { 30, 60, 144 } do
				local at3 = run(vel, fps, 0.3)
				expect.truthy(
					math.abs(at3.Magnitude - SPRINT) <= 0.025 * SPRINT,
					`{fps} fps @0.3: {at3.Magnitude}`
				)
				local v = run(vel, fps, 0.35)
				expect.truthy(
					math.abs(v.Magnitude - SPRINT) <= 0.02 * SPRINT,
					`{fps} fps: speed {v.Magnitude} vs {SPRINT}`
				)
				expect.truthy(
					(v - vel).Magnitude <= 0.02 * SPRINT,
					`{fps} fps: direction off by {(v - vel).Magnitude}`
				)
			end
		end
	)

	test(
		"T-088 observedVelocity: a teleport frame gives zero; dt = 0 keeps the previous value; first frame = 0",
		function()
			local prev = Vector3.new(10, 0, 0)
			local p0 = Vector3.new(0, 3, 0)
			expect.vecNear(
				PoseMath.observedVelocity(
					p0,
					p0 + Vector3.new(MAX_STEP + 0.5, 0, 0),
					1 / 60,
					prev,
					TAU,
					MAX_STEP
				),
				Vector3.zero,
				1e-9
			)
			expect.vecNear(
				PoseMath.observedVelocity(p0, p0 + Vector3.new(3, 0, 0), 0, prev, TAU, MAX_STEP),
				prev,
				1e-9
			)
			expect.vecNear(
				PoseMath.observedVelocity(p0, p0 + Vector3.new(3, 0, 0), -0.01, prev, TAU, MAX_STEP),
				prev,
				1e-9
			)
			expect.vecNear(
				PoseMath.observedVelocity(nil, p0, 1 / 60, prev, TAU, MAX_STEP),
				Vector3.zero,
				1e-9
			)
		end
	)

	test("T-088 observedVelocity: vertical speed observed too (jump launch, rising)", function()
		local v = run(Vector3.new(0, 30, 0), 60, 0.35)
		expect.near(v.Y, 30, 0.6)
	end)

	test(
		"T-088 observedVelocity: positions replicated at 20 Hz into a 60 fps client still read ~24.4",
		function()
			local vel = Vector3.new(0, 0, SPRINT)
			-- average over the last 0.2 s (the ripple between replication frames is smoothed, not removed)
			local sum, n = 0, 0
			for i = 0, 11 do
				local v = run(vel, 60, 0.4 + i / 60, 3)
				sum += v.Magnitude
				n += 1
			end
			expect.near(sum / n, SPRINT, 0.05 * SPRINT)
		end
	)

	test("T-088 LocomotionMath.state: Animate thresholds", function()
		local rows: { { any } } = {
			-- speed, airborne, vy -> state, playback speed
			{ 0, false, 0, "Idle", 1 },
			{ 0.75, false, 0, "Idle", 1 }, -- Animate: speed > 0.75 to walk
			{ 0.76, false, 0, "Walk", 0.76 / 16 },
			{ 6, false, 0, "Walk", 6 / 16 },
			{ 9.5, false, 0, "Walk", 9.5 / 16 }, -- runSpeed 0.742 < the fade midpoint 0.75
			{ 9.7, false, 0, "Run", 9.7 / 16 },
			{ 16, false, 0, "Run", 1 },
			{ SPRINT, false, 0, "Run", SPRINT / 16 },
			{ 0, true, 20, "Jump", 1 },
			{ SPRINT, true, 0.01, "Jump", 1 },
			{ 0, true, 0, "Fall", 1 },
			{ 10, true, -15, "Fall", 1 },
		}
		for _, r in rows do
			local s, speed = LocomotionMath.state(r[1], r[2], r[3])
			expect.equal(s, r[4], `speed {r[1]} air {r[2]} vy {r[3]}`)
			expect.near(speed, r[5] :: number, 1e-9, `playback at speed {r[1]}`)
		end
		-- heightScale 1.5: the idle threshold scales (Animate onRunning)
		expect.equal((LocomotionMath.state(1, false, 0, 1.5)), "Idle")
		expect.equal((LocomotionMath.state(1.2, false, 0, 1.5)), "Walk")
	end)

	test("T-088 LocomotionMath.blend: Animate setRunSpeed walk / run weights", function()
		local slow = LocomotionMath.blend(4) -- runSpeed 0.3125
		expect.near(slow.walkWeight, 1, 1e-9)
		expect.near(slow.runWeight, LocomotionMath.MIN_WEIGHT, 1e-12)
		expect.near(slow.walkSpeed, 0.3125 / 0.5, 1e-9)
		local mid = LocomotionMath.blend(9.6) -- runSpeed 0.75: half way
		expect.near(mid.walkWeight, 0.5, 1e-9)
		expect.near(mid.runWeight, 0.5, 1e-9)
		expect.near(mid.walkSpeed, 1, 1e-9)
		expect.near(mid.runSpeed, 1, 1e-9)
		local sprint = LocomotionMath.blend(SPRINT)
		expect.near(sprint.runWeight, 1, 1e-9)
		expect.near(sprint.walkWeight, LocomotionMath.MIN_WEIGHT, 1e-12)
		expect.near(sprint.runSpeed, SPRINT / 16 * 1.25, 1e-9)
		-- weights always sum to ~1 and never go negative
		for speed = 0, 30, 0.5 do
			local b = LocomotionMath.blend(speed)
			expect.truthy(b.walkWeight >= 0 and b.runWeight >= 0, `negative weight at {speed}`)
			expect.near(b.walkWeight + b.runWeight, 1, 2 * LocomotionMath.MIN_WEIGHT, `sum at {speed}`)
		end
	end)

	test("T-088 a bot path at 60 fps drives the shuffle layer (weight > 0.5 while moving)", function()
		-- a bot shuffling to its receive spot at 8 studs/s, then sprinting: before T-088 the animator read speed 0
		local fade = Config.Anim.Shuffle.FadeSpeed
		for _, speed in { 8, SPRINT } do
			for _, every in { 1, 3 } do
				local v = run(Vector3.new(speed, 0, 0), 60, 0.2, every)
				local w = PoseMath.shuffleWeight(Vector3.new(v.X, 0, v.Z).Magnitude, fade)
				expect.truthy(w > 0.5, `speed {speed} replicate/{every}: shuffle weight {w}`)
			end
		end
		expect.equal(PoseMath.shuffleWeight(0, fade), 0) -- the old reading: anchored root, velocity 0
	end)
end
