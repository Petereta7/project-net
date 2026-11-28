--!strict
-- T-059: idle breathing, REVISED by the human (2026-11-25 ~9:15 PM PST): chest only. Config.Anim.IdleBreath has RootDip 0
-- and ArmFlare 0, so the layer never moves the legs, the Root or the arm roll: only Waist / Neck / shoulder shrug. Tested:
-- the breath curve at the config params (rate from the stamina fraction, a phase that only advances, inhale peak at
-- Inhale), leg joints identical with the layer on and off, and the half-amplitude layer on Ready. The dip (leg IK, feet
-- planted on the live T062 rig with tests/RigFK after PoseMath.footPlant) and arm-flare mechanism stays tunable; it is
-- tested at the earlier SPIKED-clip values (MECH).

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
-- the 7:30 PM SPIKED-clip values (no longer the defaults): exercise the dip / flare mechanism
local MECH: PoseMath.IdleBreathParams = {
	Inhale = 0.4,
	WaistLift = 2,
	NeckLift = -1,
	Shrug = 0.04,
	RootDip = 0.28,
	ArmFlare = 9,
	ArmLead = 0.25,
}
local MECH_RATE = 0.73
-- T062 rig leg segments (hip -> knee, knee -> ankle attachments), as BodyAnimator reads them from the rig
local THIGH, SHIN = 0.4208 + 0.4011, 0.379 + 0.5472
local LEGS = { "Root", "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" }

local READY = PoseMath.expand(Config.Anim.Poses.Ready)

-- the hold + layer as BodyAnimator writes a grounded hold: feet planted
local function written(
	hold: PoseMath.Pose,
	phase: number,
	amp: number,
	params: PoseMath.IdleBreathParams?
): PoseMath.Pose
	local p = params or PARAMS
	local rate = if params then MECH_RATE else IB.Rate
	local layer = PoseMath.idleBreathLayer(hold, phase, rate, amp, THIGH, SHIN, p)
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
	test("config: revised chest-only values (human 9:15 PM), all in TuneList Animation", function()
		expect.equal(IB.Rate, 0.25)
		expect.equal(IB.TiredRate, 0.5)
		expect.equal(IB.Inhale, 0.4)
		expect.equal(IB.RootDip, 0)
		expect.equal(IB.ArmFlare, 0)
		expect.equal(IB.WaistLift, 1.5)
		expect.equal(IB.NeckLift, -0.7)
		expect.equal(IB.Shrug, 0.02)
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

	test("rate: Rate at full stamina, TiredRate at zero, linear between; period 4 s / 2 s", function()
		expect.near(PoseMath.idleBreathRate(1, IB.Rate, IB.TiredRate), 0.25, 1e-9)
		expect.near(PoseMath.idleBreathRate(0, IB.Rate, IB.TiredRate), 0.5, 1e-9)
		expect.near(PoseMath.idleBreathRate(0.5, IB.Rate, IB.TiredRate), 0.375, 1e-9)
		expect.near(PoseMath.idleBreathRate(2, IB.Rate, IB.TiredRate), 0.25, 1e-9) -- clamped
		expect.near(PoseMath.idleBreathRate(-1, IB.Rate, IB.TiredRate), 0.5, 1e-9)
		-- a full cycle of phase steps takes 1 / rate s
		for _, case in { { 1, 4 }, { 0, 2 } } do
			local rate = PoseMath.idleBreathRate(case[1], IB.Rate, IB.TiredRate)
			local phase, t, wraps = 0, 0, 0
			local dt = 1 / 600
			while wraps < 3 do
				local nextPhase = PoseMath.advanceBreathPhase(phase, rate, dt)
				t += dt
				if nextPhase < phase then
					wraps += 1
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
		-- and the layer itself is continuous across it (config chest, and the dip / flare mechanism)
		local a = PoseMath.idleBreathLayer({}, phase, IB.Rate, 1, THIGH, SHIN, PARAMS)
		local b = PoseMath.idleBreathLayer({}, after, IB.TiredRate, 1, THIGH, SHIN, PARAMS)
		expect.truthy(math.abs((a.Waist :: any).pitch - (b.Waist :: any).pitch) < 0.1)
		local ma = PoseMath.idleBreathLayer({}, phase, MECH_RATE, 1, THIGH, SHIN, MECH)
		local mb = PoseMath.idleBreathLayer({}, after, 1.0, 1, THIGH, SHIN, MECH)
		expect.truthy(math.abs((ma.Root :: any).offset.Y - (mb.Root :: any).offset.Y) < 0.02)
		expect.truthy(
			math.abs(((ma.LeftShoulder :: any).roll or 0) - ((mb.LeftShoulder :: any).roll or 0)) < 1
		)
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
		"config layer: chest / head / shrug at the inhale peak, 0 exhaled; no Root, leg or arm-roll change",
		function()
			local peak = PoseMath.idleBreathLayer({}, IB.Inhale, IB.Rate, 1, THIGH, SHIN, PARAMS)
			local bottom = PoseMath.idleBreathLayer({}, 0, IB.Rate, 1, THIGH, SHIN, PARAMS)
			expect.near((peak.Waist :: any).pitch, 1.5, 1e-9)
			expect.near((peak.Neck :: any).pitch, -0.7, 1e-9)
			expect.near((peak.LeftShoulder :: any).offset.Y, 0.02, 1e-6)
			expect.near((bottom.Waist :: any).pitch, 0, 1e-9)
			for i = 0, 20 do
				local layer = PoseMath.idleBreathLayer({}, i / 20, IB.Rate, 1, THIGH, SHIN, PARAMS)
				expect.near((layer.Root :: any).offset.Y, 0, 1e-9)
				expect.near((layer.LeftShoulder :: any).roll, 0, 1e-9)
				expect.near((layer.RightShoulder :: any).roll, 0, 1e-9)
				for _, joint in { "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" } do
					expect.equal(layer[joint], nil)
				end
			end
		end
	)

	test(
		"leg joints identical with the breath layer on and off (Idle and half-amp Ready, as written)",
		function()
			for _, case in { { {} :: PoseMath.Pose, 1 }, { READY, 0.5 } } do
				local hold, amp = case[1] :: PoseMath.Pose, case[2] :: number
				local off = PoseMath.footPlant(hold)
				for i = 0, 20 do
					local on = written(hold, i / 20, amp)
					for _, joint in LEGS do
						local a = PoseMath.toCFrame(joint, on[joint] or {})
						local c = PoseMath.toCFrame(joint, off[joint] or {})
						expect.truthy(a:FuzzyEq(c, 1e-6), `{joint} changed at phase {i / 20}`)
					end
				end
			end
		end
	)

	test(
		"dip mechanism (RootDip > 0): body dips at the exhale bottom, 0 at the inhale peak, knees bend",
		function()
			local bottom = PoseMath.idleBreathLayer({}, 0, MECH_RATE, 1, THIGH, SHIN, MECH)
			local peak = PoseMath.idleBreathLayer({}, MECH.Inhale, MECH_RATE, 1, THIGH, SHIN, MECH)
			expect.near((bottom.Root :: any).offset.Y, -0.28, 1e-6) -- Vector3 components are float32
			expect.near((peak.Root :: any).offset.Y, 0, 1e-9)
			-- knees bend at the bottom (R15 knee flexion is negative), straight at the peak
			expect.truthy(((bottom.LeftKnee :: any).pitch or 0) < -10)
			expect.equal(peak.LeftKnee, nil)
			expect.equal(next(PoseMath.idleBreathLayer({}, 0, MECH_RATE, 0, THIGH, SHIN, MECH)), nil)
		end
	)

	test(
		"dip mechanism: soles planted (ankle joints within 0.03 of standing) over the whole breath",
		function()
			local l0, r0 = ankles({})
			local worst = 0
			for i = 0, 40 do
				local l, r = ankles(written({}, i / 40, 1, MECH))
				worst = math.max(worst, (l - l0).Magnitude, (r - r0).Magnitude)
			end
			expect.truthy(worst <= 0.03, `ankle moved {worst}`)
		end
	)

	test("arm flare mechanism (ArmFlare > 0): peaks ArmLead s before the bottom of the dip", function()
		local function flare(p: number): number
			local layer = PoseMath.idleBreathLayer({}, p, MECH_RATE, 1, THIGH, SHIN, MECH)
			return (layer.LeftShoulder :: any).roll or 0
		end
		local at = peakPhase(flare)
		expect.near(flare(at), MECH.ArmFlare, 1e-6)
		-- the dip's bottom is phase 0 (= 1); the flare peak is ArmLead x Rate of a cycle before it
		expect.near((1 - at) / MECH_RATE, MECH.ArmLead, 2e-3 / MECH_RATE)
		-- both arms flare outward the same (roll is anatomical per side)
		local layer = PoseMath.idleBreathLayer({}, at, MECH_RATE, 1, THIGH, SHIN, MECH)
		expect.near((layer.RightShoulder :: any).roll, (layer.LeftShoulder :: any).roll, 1e-9)
	end, { slow = true })

	test("half layer on Ready = 0.5 x the idle layer (config and mechanism), feet still planted", function()
		for _, params in { PARAMS, MECH } do
			local rate = if params == MECH then MECH_RATE else IB.Rate
			for _, p in { 0, 0.2, 0.4, 0.7 } do
				local full = PoseMath.idleBreathLayer({}, p, rate, 1, THIGH, SHIN, params)
				local half = PoseMath.idleBreathLayer(READY, p, rate, 0.5, THIGH, SHIN, params)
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
		end
		local l0, r0 = ankles(PoseMath.footPlant(READY))
		local worst = 0
		for i = 0, 40 do
			local l, r = ankles(written(READY, i / 40, 0.5, MECH))
			worst = math.max(worst, (l - l0).Magnitude, (r - r0).Magnitude)
		end
		expect.truthy(worst <= 0.03, `Ready ankle moved {worst}`)
	end)

	test("written idle pose stays inside the §8 limits over the breath (config and mechanism)", function()
		for _, params in { PARAMS, MECH } do
			for i = 0, 20 do
				local pose = written({}, i / 20, 1, if params == MECH then MECH else nil)
				local clamped = PoseMath.clampPose(pose, false)
				for _, name in
					{ "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftShoulder", "RightShoulder" }
				do
					local a, c = pose[name] or {}, clamped[name] or {}
					expect.near((a :: any).pitch or 0, (c :: any).pitch or 0, 1e-6)
					expect.near((a :: any).roll or 0, (c :: any).roll or 0, 1e-6)
				end
			end
		end
	end)
end
