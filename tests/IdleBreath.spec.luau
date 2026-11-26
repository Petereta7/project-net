--!strict
-- T-059: idle breathing. The breath curve at the Config.Anim.IdleBreath params (rate from the stamina fraction, a
-- phase that only advances, inhale peak at Inhale), the idle layer on the neutral pose with both feet planted (leg IK,
-- measured on the live T062 rig with tests/RigFK after PoseMath.footPlant, as BodyAnimator writes it), the arm flare
-- leading the dip's bottom by ArmLead, and the half-amplitude layer on Ready.

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local TuneList = require("../src/shared/TuneList")
local RigFK = require("./RigFK")
local expect = require("./expect")

local IB = Config.Anim.IdleBreath
local PARAMS: PoseMath.IdleBreathParams = {
	Inhale = IB.Inhale,
	WaistLift = IB.WaistLift,
	NeckLift = IB.NeckLift,
	Shrug = IB.Shrug,
	RootDip = IB.RootDip,
	ArmFlare = IB.ArmFlare,
	ArmLead = IB.ArmLead,
}
-- T062 rig leg segments (hip -> knee, knee -> ankle attachments), as BodyAnimator reads them from the rig
local THIGH, SHIN = 0.4208 + 0.4011, 0.379 + 0.5472

local READY = PoseMath.expand(Config.Anim.Poses.Ready)

-- the hold + layer as BodyAnimator writes a grounded hold: feet planted
local function written(hold: PoseMath.Pose, phase: number, amp: number): PoseMath.Pose
	local layer = PoseMath.idleBreathLayer(hold, phase, IB.Rate, amp, THIGH, SHIN, PARAMS)
	return PoseMath.footPlant(PoseMath.addRaw(hold, layer))
end

local function ankles(pose: PoseMath.Pose): (Vector3, Vector3)
	local _, joints = RigFK.fk(pose, false, "T062")
	return joints.LeftAnkle, joints.RightAnkle
end

-- phase (0..1) of the peak of a sampled curve
local function peakPhase(f: (number) -> number): number
	local best, at = -math.huge, 0
	for i = 0, 9999 do
		local v = f(i / 10000)
		if v > best then
			best, at = v, i / 10000
		end
	end
	return at
end

return function(test)
	test("config: measured clip values, all in TuneList Animation", function()
		expect.equal(IB.Rate, 0.73)
		expect.equal(IB.TiredRate, 1.0)
		expect.equal(IB.RootDip, 0.28)
		expect.equal(IB.ArmFlare, 9)
		expect.equal(IB.ArmLead, 0.25)
		expect.equal(IB.WaistLift, 2)
		expect.equal(IB.NeckLift, -1)
		expect.equal(IB.Shrug, 0.04)
		expect.equal(Config.Anim.IdleMaxSpeed, 0.5)
		local groups = {}
		for _, e in TuneList.Entries do
			groups[e.path] = e.group
		end
		for key in IB do
			expect.equal(groups["Anim.IdleBreath." .. key], "Animation")
		end
		expect.equal(groups["Anim.IdleMaxSpeed"], "Animation")
	end)

	test("rate: Rate at full stamina, TiredRate at zero, linear between; period 1.37 s / 1.00 s", function()
		expect.near(PoseMath.idleBreathRate(1, IB.Rate, IB.TiredRate), 0.73, 1e-9)
		expect.near(PoseMath.idleBreathRate(0, IB.Rate, IB.TiredRate), 1.0, 1e-9)
		expect.near(PoseMath.idleBreathRate(0.5, IB.Rate, IB.TiredRate), 0.865, 1e-9)
		expect.near(PoseMath.idleBreathRate(2, IB.Rate, IB.TiredRate), 0.73, 1e-9) -- clamped
		expect.near(PoseMath.idleBreathRate(-1, IB.Rate, IB.TiredRate), 1.0, 1e-9)
		-- a full cycle of phase steps at 60 Hz takes 1 / rate s
		for _, case in { { 1, 1 / 0.73 }, { 0, 1 } } do
			local rate = PoseMath.idleBreathRate(case[1], IB.Rate, IB.TiredRate)
			local phase, t, wraps, firstWrap = 0, 0, 0, nil
			local dt = 1 / 600
			while wraps < 3 do
				local nextPhase = PoseMath.advanceBreathPhase(phase, rate, dt)
				t += dt
				if nextPhase < phase then
					wraps += 1
					firstWrap = firstWrap or t
				end
				phase = nextPhase
			end
			expect.near(t / 3, case[2], 2 * dt)
		end
	end)

	test("inhale peak at Inhale of the cycle; exhaled (0) at the wrap", function()
		expect.near(
			peakPhase(function(p)
				return PoseMath.breathCurve(p, 1, IB.Inhale)
			end),
			IB.Inhale,
			1e-3
		)
		expect.near(PoseMath.breathCurve(0, 1, IB.Inhale), 0, 1e-9)
		expect.near(PoseMath.breathCurve(0.99999, 1, IB.Inhale), 0, 1e-6)
	end)

	test("phase continuous across a stamina (rate) change mid-breath", function()
		local phase = 0.3
		local dt = 1 / 60
		local before = PoseMath.breathCurve(phase, 1, IB.Inhale)
		-- stamina drops from full to empty on this frame: the phase moves one frame at the new rate, no jump
		local after = PoseMath.advanceBreathPhase(phase, IB.TiredRate, dt)
		expect.near(after - phase, IB.TiredRate * dt, 1e-9)
		expect.truthy(math.abs(PoseMath.breathCurve(after, 1, IB.Inhale) - before) < 0.05)
		-- and the layer itself is continuous across it
		local a = PoseMath.idleBreathLayer({}, phase, IB.Rate, 1, THIGH, SHIN, PARAMS)
		local b = PoseMath.idleBreathLayer({}, after, IB.TiredRate, 1, THIGH, SHIN, PARAMS)
		expect.truthy(math.abs((a.Root :: any).offset.Y - (b.Root :: any).offset.Y) < 0.02)
		expect.truthy(math.abs(((a.LeftShoulder :: any).roll or 0) - ((b.LeftShoulder :: any).roll or 0)) < 1)
	end)

	test("advanceBreathPhase wraps into 0..1 and ignores negative dt", function()
		expect.near(PoseMath.advanceBreathPhase(0.9, 1, 0.25), 0.15, 1e-9)
		expect.near(PoseMath.advanceBreathPhase(0.4, 1, -1), 0.4, 1e-9)
	end)

	test("per-character phase offset: deterministic, 0..1, differs between players", function()
		local seen = {}
		local distinct = 0
		for i = 1, 20 do
			local key = tostring(1000 + i * 37)
			local o = PoseMath.breathPhaseOffset(key)
			expect.truthy(o >= 0 and o < 1)
			expect.equal(o, PoseMath.breathPhaseOffset(key))
			local bucket = math.floor(o * 10)
			if not seen[bucket] then
				seen[bucket] = true
				distinct += 1
			end
		end
		expect.truthy(distinct >= 5) -- spread over the cycle, not clumped
		expect.truthy(PoseMath.breathPhaseOffset("Player1") ~= PoseMath.breathPhaseOffset("Player2"))
	end)

	test(
		"idle layer: body dips RootDip at the exhale bottom, 0 at the inhale peak; chest / head / shrug at the peak",
		function()
			local bottom = PoseMath.idleBreathLayer({}, 0, IB.Rate, 1, THIGH, SHIN, PARAMS)
			local peak = PoseMath.idleBreathLayer({}, IB.Inhale, IB.Rate, 1, THIGH, SHIN, PARAMS)
			expect.near((bottom.Root :: any).offset.Y, -0.28, 1e-6) -- Vector3 components are float32
			expect.near((peak.Root :: any).offset.Y, 0, 1e-9)
			expect.near((peak.Waist :: any).pitch, 2, 1e-9)
			expect.near((peak.Neck :: any).pitch, -1, 1e-9)
			expect.near((peak.LeftShoulder :: any).offset.Y, 0.04, 1e-6)
			expect.near((bottom.Waist :: any).pitch, 0, 1e-9)
			-- knees bend at the bottom (R15 knee flexion is negative), straight at the peak
			expect.truthy(((bottom.LeftKnee :: any).pitch or 0) < -10)
			expect.equal(peak.LeftKnee, nil)
			expect.equal(next(PoseMath.idleBreathLayer({}, 0, IB.Rate, 0, THIGH, SHIN, PARAMS)), nil)
		end
	)

	test("idle pose: soles planted (ankle joints within 0.03 of standing) over the whole breath", function()
		local l0, r0 = ankles({})
		local worst = 0
		for i = 0, 40 do
			local l, r = ankles(written({}, i / 40, 1))
			worst = math.max(worst, (l - l0).Magnitude, (r - r0).Magnitude)
		end
		expect.truthy(worst <= 0.03, `ankle moved {worst}`)
	end)

	test("arm flare: ±ArmFlare shoulder roll, peaks ArmLead s before the bottom of the dip", function()
		local function flare(p: number): number
			local layer = PoseMath.idleBreathLayer({}, p, IB.Rate, 1, THIGH, SHIN, PARAMS)
			return (layer.LeftShoulder :: any).roll or 0
		end
		local at = peakPhase(flare)
		expect.near(flare(at), IB.ArmFlare, 1e-6)
		-- the dip's bottom is phase 0 (= 1); the flare peak is ArmLead x Rate of a cycle before it
		expect.near((1 - at) / IB.Rate, IB.ArmLead, 2e-3 / IB.Rate)
		-- both arms flare outward the same (roll is anatomical per side)
		local layer = PoseMath.idleBreathLayer({}, at, IB.Rate, 1, THIGH, SHIN, PARAMS)
		expect.near((layer.RightShoulder :: any).roll, (layer.LeftShoulder :: any).roll, 1e-9)
	end)

	test("half layer on Ready = 0.5 x the idle layer (upper body), feet still planted", function()
		for _, p in { 0, 0.2, IB.Inhale, 0.7 } do
			local full = PoseMath.idleBreathLayer({}, p, IB.Rate, 1, THIGH, SHIN, PARAMS)
			local half = PoseMath.idleBreathLayer(READY, p, IB.Rate, 0.5, THIGH, SHIN, PARAMS)
			expect.near((half.Root :: any).offset.Y, 0.5 * (full.Root :: any).offset.Y, 1e-6)
			expect.near((half.Waist :: any).pitch, 0.5 * (full.Waist :: any).pitch, 1e-9)
			expect.near((half.Neck :: any).pitch, 0.5 * (full.Neck :: any).pitch, 1e-9)
			expect.near((half.LeftShoulder :: any).roll, 0.5 * (full.LeftShoulder :: any).roll, 1e-9)
			expect.near(
				(half.RightShoulder :: any).offset.Y,
				0.5 * (full.RightShoulder :: any).offset.Y,
				1e-6
			)
		end
		local l0, r0 = ankles(PoseMath.footPlant(READY))
		local worst = 0
		for i = 0, 40 do
			local l, r = ankles(written(READY, i / 40, 0.5))
			worst = math.max(worst, (l - l0).Magnitude, (r - r0).Magnitude)
		end
		expect.truthy(worst <= 0.03, `Ready ankle moved {worst}`)
	end)

	test("written idle pose stays inside the §8 limits over the breath", function()
		for i = 0, 20 do
			local pose = written({}, i / 20, 1)
			local clamped = PoseMath.clampPose(pose, false)
			for _, name in { "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftShoulder", "RightShoulder" } do
				local a, c = pose[name] or {}, clamped[name] or {}
				expect.near((a :: any).pitch or 0, (c :: any).pitch or 0, 1e-6)
				expect.near((a :: any).roll or 0, (c :: any).roll or 0, 1e-6)
			end
		end
	end)
end
