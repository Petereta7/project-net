--!strict
-- T-059: idle breathing, the human's 9:25 PM FINAL SPEC (a SPIKED idle clip from behind): 0.75 Hz (1.1 at zero stamina),
-- the upper body rises at the Waist (offset 0.2 in the clip; default 0.08, A-158 interim; pitch 2, shrug 0, Neck -1 keeps the head level; A-158: the clip's
-- ~0.2 head rise) with the legs straight and planted (RootDip 0), the arms flare out 12 deg and back (hand span
-- +0.65, A-158), trailing the rise peak by 0.24 s, on a legs-apart
-- Idle base pose (Poses.Idle: foot centres 1.6 +- 0.1, toe-out <= 10, soles 0.00 +- 0.03). Tested: the breath curve at
-- the config params (rate from the stamina fraction, a phase that only advances, inhale peak at Inhale), the rise / flare
-- on the live T062 rig (tests/RigFK after PoseMath.footPlant), leg joints identical with the layer on and off, and the
-- half-amplitude layer on Ready. The dip (leg IK, feet planted) mechanism stays tunable; it is tested at the 7:30 PM
-- clip values (MECH).

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local TuneList = require("../src/shared/TuneList")
local PoseMetrics = require("../src/shared/PoseMetrics")
local RigFK = require("./RigFK")
local expect = require("./expect")

local IB = Config.Anim.IdleBreath
local PARAMS: PoseMath.IdleBreathParams = {
	Inhale = IB.Inhale,
	WaistLift = IB.WaistLift,
	WaistRise = IB.WaistRise,
	NeckLift = IB.NeckLift,
	Shrug = IB.Shrug,
	RootDip = IB.RootDip,
	ArmFlare = IB.ArmFlare,
	ArmLag = IB.ArmLag,
}
-- the 7:30 PM SPIKED-clip values (no longer the defaults): exercise the dip / flare mechanism
local MECH: PoseMath.IdleBreathParams = {
	Inhale = 0.4,
	WaistLift = 2,
	WaistRise = 0,
	NeckLift = -1,
	Shrug = 0.04,
	RootDip = 0.28,
	ArmFlare = 9,
	ArmLag = 0.18,
}
local MECH_RATE = 0.73
-- A-158: the clip's rise (WaistRise 0.2). The default is the interim 0.08 (the Architect, 10:33 AM Dec 3: on the
-- classic R15 the rise opens a waist seam gap as tall as itself) until the human picks; the clip rows stay at 0.2.
local CLIP: PoseMath.IdleBreathParams = table.clone(PARAMS)
CLIP.WaistRise = 0.2
-- T062 rig leg segments (hip -> knee, knee -> ankle attachments), as BodyAnimator reads them from the rig
local THIGH, SHIN = 0.4208 + 0.4011, 0.379 + 0.5472
local LEGS = { "Root", "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" }

local READY = PoseMath.expand(Config.Anim.Poses.Ready)
local IDLE = PoseMath.expand(Config.Anim.Poses.Idle)
local LEG = RigFK.leg()
-- A-158: the shoulders (the UpperTorso's shoulder joints) rise within this of the head rise
local SHOULDER_TOL = 0.03

-- the hold + layer as BodyAnimator writes a grounded hold: feet planted
local function written(
	hold: PoseMath.Pose,
	phase: number,
	amp: number,
	params: PoseMath.IdleBreathParams?,
	rate: number?
): PoseMath.Pose
	local p = params or PARAMS
	local rate = rate or if params then MECH_RATE else IB.Rate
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
	test("config: the 9:25 PM final spec values, all in TuneList Animation", function()
		expect.equal(IB.Rate, 0.75)
		expect.equal(IB.TiredRate, 1.1)
		expect.equal(IB.Inhale, 0.4)
		expect.equal(IB.RootDip, 0)
		expect.equal(IB.ArmFlare, 12)
		expect.equal(IB.ArmLag, 0.18)
		expect.near(IB.ArmLag / IB.Rate, 0.24, 1e-9) -- the clip's 0.24 s at full stamina
		expect.equal(IB.WaistLift, 2)
		expect.equal(IB.WaistRise, 0.08) -- A-158 interim (the clip's 0.2 is CLIP)
		expect.equal(IB.NeckLift, -1)
		expect.equal(IB.Shrug, 0)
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

	test("rate: Rate at full stamina, TiredRate at zero, linear between; period 1.33 s / 0.91 s", function()
		expect.near(PoseMath.idleBreathRate(1, IB.Rate, IB.TiredRate), 0.75, 1e-9)
		expect.near(PoseMath.idleBreathRate(0, IB.Rate, IB.TiredRate), 1.1, 1e-9)
		expect.near(PoseMath.idleBreathRate(0.5, IB.Rate, IB.TiredRate), 0.925, 1e-9)
		expect.near(PoseMath.idleBreathRate(2, IB.Rate, IB.TiredRate), 0.75, 1e-9) -- clamped
		expect.near(PoseMath.idleBreathRate(-1, IB.Rate, IB.TiredRate), 1.1, 1e-9)
		-- a full cycle of phase steps takes 1 / rate s
		for _, case in { { 1, 1 / 0.75 }, { 0, 1 / 1.1 } } do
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
		expect.truthy(math.abs((a.LeftShoulder :: any).roll - (b.LeftShoulder :: any).roll) < 1) -- one frame of motion at 1.1 Hz, no jump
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
		"config layer: Waist rise / chest / head / shrug at the inhale peak, 0 exhaled; no Root or leg change",
		function()
			local peak = PoseMath.idleBreathLayer(IDLE, IB.Inhale, IB.Rate, 1, THIGH, SHIN, PARAMS)
			local bottom = PoseMath.idleBreathLayer(IDLE, 0, IB.Rate, 1, THIGH, SHIN, PARAMS)
			expect.near((peak.Waist :: any).pitch, 2, 1e-9)
			expect.near((peak.Waist :: any).offset.Y, IB.WaistRise, 1e-6)
			expect.near((peak.Neck :: any).pitch, -1, 1e-9)
			expect.near((peak.LeftShoulder :: any).offset.Y, 0, 1e-6)
			expect.near((bottom.Waist :: any).pitch, 0, 1e-9)
			expect.near((bottom.Waist :: any).offset.Y, 0, 1e-9)
			for i = 0, 20 do
				local layer = PoseMath.idleBreathLayer(IDLE, i / 20, IB.Rate, 1, THIGH, SHIN, PARAMS)
				expect.near((layer.Root :: any).offset.Y, 0, 1e-9)
				for _, joint in { "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" } do
					expect.equal(layer[joint], nil)
				end
			end
		end
	)

	-- head top / torso shoulders / hand span rise over one breath on the T062 rig, feet planted
	local function rigBreath(params: PoseMath.IdleBreathParams): (number, number, number)
		local headLow, headHigh, shoulderLow, shoulderHigh = math.huge, -math.huge, math.huge, -math.huge
		local spanLow, spanHigh = math.huge, -math.huge
		for i = 0, 200 do
			local pose = written(IDLE, i / 200, 1, params, IB.Rate)
			-- knees 0: the legs stay straight all breath
			for _, knee in { "LeftKnee", "RightKnee" } do
				expect.near(((pose[knee] or {}) :: any).pitch or 0, 0, 1e-9, `{knee} at {i / 200}`)
			end
			local rig, joints = RigFK.fk(pose)
			local head = rig.Head.cf.Position.Y + rig.Head.size.Y / 2
			-- the torso's shoulders (joint positions on the UpperTorso), not the UpperArm centres the flare lifts
			local shoulder = (joints.LeftShoulder.Y + joints.RightShoulder.Y) / 2
			local span = (rig.LeftHand.cf.Position - rig.RightHand.cf.Position).Magnitude
			headLow, headHigh = math.min(headLow, head), math.max(headHigh, head)
			shoulderLow, shoulderHigh = math.min(shoulderLow, shoulder), math.max(shoulderHigh, shoulder)
			spanLow, spanHigh = math.min(spanLow, span), math.max(spanHigh, span)
			for _, foot in { rig.LeftFoot, rig.RightFoot } do
				expect.near(foot.cf.Position.Y - foot.size.Y / 2, 0, 0.03, `sole at phase {i / 200}`)
			end
			-- Neck -1 keeps the head level: the face looks within 2 deg of horizontal all breath
			expect.truthy(
				math.abs(math.deg(math.asin(rig.Head.cf.LookVector.Y))) <= 2,
				`head tilt at {i / 200}`
			)
		end
		return headHigh - headLow, shoulderHigh - shoulderLow, spanHigh - spanLow
	end

	test(
		"final spec on the T062 rig (A-158 clip, WaistRise 0.2): head + shoulders rise, soles planted, head level, arms flare out",
		function()
			-- A-158: the rise is in the upper body (Waist 0.2, no shrug): the head top rises the clip's 0.20 and the
			-- shoulders rise with it (T062: 0.199 / 0.199; the UpperArm centres rise 0.254, that extra is the flare)
			local headRise, shoulderRise, span = rigBreath(CLIP)
			expect.near(headRise, 0.2, 0.02, "head rise")
			expect.near(shoulderRise, headRise, SHOULDER_TOL, "shoulders rise with the head")
			-- 12 deg of shoulder roll: hand span +0.65 +- 0.05 stud (the clip's +13 % of the height)
			expect.near(span, 0.65, 0.05, "hand span change")
		end
	)

	test(
		"default on the T062 rig (A-158 interim, WaistRise 0.08): head + shoulders rise 0.08, hands +0.65",
		function()
			local headRise, shoulderRise, span = rigBreath(PARAMS)
			expect.near(headRise, 0.08, 0.01, "head rise")
			expect.near(shoulderRise, headRise, SHOULDER_TOL, "shoulders rise with the head")
			expect.near(span, 0.65, 0.05, "hand span change")
		end
	)

	test("arm flare outward on both sides (PoseMetrics abduction rises with the flare)", function()
		local function abduction(phase: number): (number, number)
			local m = PoseMetrics.measure(RigFK.fk(written(IDLE, phase, 1)))
			return m.Left.abduction :: number, m.Right.abduction :: number
		end
		local l0, r0 = abduction(IB.ArmLag) -- the arm curve's exhaled point: ArmLag after phase 0
		local l1, r1 = abduction(IB.Inhale + IB.ArmLag) -- the arm peak
		expect.truthy(l1 - l0 >= 7 and r1 - r0 >= 7, `abduction {l0} -> {l1} / {r0} -> {r1}`)
		expect.near(l1 - l0, r1 - r0, 1e-3, "both arms the same")
	end)

	test(
		"arm flare peaks ArmLag of a breath (0.24 s at full stamina) after the rise peak (the arms trail the chest)",
		function()
			local function flare(p: number): number
				local layer = PoseMath.idleBreathLayer(IDLE, p, IB.Rate, 1, THIGH, SHIN, PARAMS)
				return (layer.LeftShoulder :: any).roll or 0
			end
			local function rise(p: number): number
				local layer = PoseMath.idleBreathLayer(IDLE, p, IB.Rate, 1, THIGH, SHIN, PARAMS)
				return (layer.Waist :: any).offset.Y
			end
			local armAt, riseAt = peakPhase(flare), peakPhase(rise)
			expect.near(flare(armAt), IB.ArmFlare, 1e-6)
			expect.near(riseAt, IB.Inhale, 1e-3)
			expect.near((armAt - riseAt) % 1, IB.ArmLag, 2e-3)
			expect.near(((armAt - riseAt) % 1) / IB.Rate, 0.24, 3e-3)
			expect.truthy(flare((armAt + 0.5) % 1) < 0.5 * IB.ArmFlare, "the arms come back in")
		end,
		{ slow = true }
	)

	test(
		"Idle base pose: legs apart (foot centres 1.6 +- 0.1), hip roll 7-10, toe-out <= 10, soles level",
		function()
			local spacing = PoseMath.footSpacing(IDLE, LEG.hipHalf, LEG.thigh, LEG.shin)
			expect.near(spacing, 1.6, 0.1, "foot spacing")
			for _, side in { "LeftHip", "RightHip" } do
				local roll = (IDLE[side] :: any).roll
				expect.truthy(roll >= 7 and roll <= 10, `{side} roll {roll}`)
				expect.equal(IDLE[side .. "Knee"], nil) -- straight legs, as in the clip
			end
			local rig = RigFK.fk(PoseMath.footPlant(IDLE))
			local m = PoseMetrics.measure(rig)
			for _, side in { "Left", "Right" } do
				expect.truthy(math.abs(m[side].toeOut :: number) <= 10, `{side} toe-out {m[side].toeOut}`)
				expect.near(math.abs(m[side].footPitch :: number), 0, 0.5, `{side} foot pitch`)
				local foot = rig[side .. "Foot"]
				expect.near(foot.cf.Position.Y - foot.size.Y / 2, 0, 0.03, `{side} sole`)
				-- footPlant levels the foot sideways too: its right vector is horizontal
				expect.near(foot.cf.RightVector.Y, 0, 1e-3, `{side} sole roll`)
			end
		end
	)

	test(
		"leg joints identical with the breath layer on and off (Idle and half-amp Ready, as written)",
		function()
			for _, case in { { IDLE, 1 }, { READY, 0.5 } } do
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
				local pose = written(
					if params == MECH then {} else IDLE,
					i / 20,
					1,
					if params == MECH then MECH else nil
				)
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
