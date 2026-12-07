--!strict
-- T-211 part C: the spike and serve keys by real technique (docs/research/library/technique-audit/attack_serve.md S3, S6,
-- S9, F2 / F3, V2, V7, J2). FK on the T062 rig (tests/RigFK, root at the origin facing -Z, feet on Y 0) of the Config keys;
-- client pose only (no hitbox, ball, charge or contact timing changes). Rows:
--   1. the cocked elbow (S6): the hitting elbow at or above the shoulder, the wrist well above it, the hand near
--      head-centre height, the upper arm above horizontal (bow-and-arrow low, [GT22]);
--   2. the contact reach (S9): the hand above the head top and in front of the shoulder, the right shoulder over the left
--      (the see-saw from the cock), the arm ~130 deg to the trunk ([R10] 130 +- 8);
--   3. the approach plant (S3): both soles on the floor at every dip depth, the plant knees asymmetric (left open, right
--      ~90), the left foot ahead;
--   4. the feint (F2 / F3): the hand in front of the shoulder and above the head top at a 0.10 contact key, the wrist
--      pushes after it; the body joints step <= 12 deg a frame out of the cock (T-214's guard);
--   5. the serves: the float toss draws the hitting arm back by ~0.3 s (V2), the finish stays high and long (V7, its
--      keys 0.10-0.30), the jump-serve toss steps onto the right foot with the right arm up (J2); the gameplay-synced keys
--      (spike contact 0.10, serve contact 0.033, toss releases 0.1 / 0.08) unchanged;
--   6. every new or changed key passes T-214's PoseGuard;
--   7. mutation rows: the pre-T-211 values fail rows 1-5.
-- The §3 bow and the "contact" spikeFails bars (PoseMetrics) widened with this task; tests/SpikeBow and tests/SpikeTwist run
-- them. Kept as the human picked them (flag only, unchanged): the SPIKED tuck, the x2.5 arm whip, the slow-sink landing,
-- the instant minimum wind-up.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-06): see the STATUS-C entry for T-211 part C.

local Config = require("../src/shared/Config") :: any
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local RigBalance = require("./RigBalance")
local RigFK = require("./RigFK")
local expect = require("./expect")

type Pose = PoseMath.Pose

local POSES = Config.Anim.Poses
local SHOTS = Config.Anim.OneShots
local DEPTHS = { Config.Anim.DipMinScale, (Config.Anim.DipMinScale + 1) / 2, 1 }

local function fmt(x: number): string
	return string.format("%.2f", x)
end

local function with(base: any, over: { [string]: any }): any
	local t = table.clone(base)
	for k, v in over do
		t[k] = v
	end
	return t
end

-- The arm / head numbers of a raw pose (cocking: the spike's shoulder exception, as BodyAnimator writes the spike keys).
type Arm = {
	elbowUp: number, -- hitting elbow joint - hitting shoulder joint, world Y
	wristUp: number, -- wrist joint - shoulder joint, world Y
	handHead: number, -- hand centre - head centre, world Y
	handTop: number, -- hand centre - head top, world Y
	handAhead: number, -- hand centre ahead of the hitting shoulder joint (-Z)
	shoulders: number, -- right shoulder joint - left, world Y (+ = the hitting shoulder over)
	armTrunk: number, -- the upper arm's axis to the trunk's down axis, degrees (0 = hanging, 180 = straight up the trunk)
	upperArmUp: number, -- the upper arm's axis above horizontal, degrees
	guards: { string },
}

local function arm(raw: any): Arm
	local rig, j = RigFK.fk(PoseMath.expand(raw), true)
	local head = rig.Head.cf.Position
	local hand = rig.RightHand.cf.Position
	local sh = j.RightShoulder
	local armDir = -(rig.RightUpperArm.cf.UpVector :: Vector3)
	local trunkDown = -(rig.UpperTorso.cf.UpVector :: Vector3)
	return {
		elbowUp = j.RightElbow.Y - sh.Y,
		wristUp = j.RightWrist.Y - sh.Y,
		handHead = hand.Y - head.Y,
		handTop = hand.Y - (head.Y + rig.Head.size.Y / 2),
		handAhead = sh.Z - hand.Z,
		shoulders = j.RightShoulder.Y - j.LeftShoulder.Y,
		armTrunk = math.deg(math.acos(math.clamp(armDir:Dot(trunkDown), -1, 1))),
		upperArmUp = math.deg(math.asin(math.clamp(armDir.Y, -1, 1))),
		guards = PoseGuard.check(rig),
	}
end

local function cockFails(raw: any): { string }
	local a = arm(raw)
	local out = {}
	local function bar(ok: boolean, msg: string)
		if not ok then
			table.insert(out, msg)
		end
	end
	bar(a.elbowUp >= 0.1, `elbow {fmt(a.elbowUp)} vs the shoulder (>= 0.1: at or above it)`)
	bar(a.wristUp >= 0.6, `wrist {fmt(a.wristUp)} above the shoulder (>= 0.6)`)
	bar(math.abs(a.handHead) <= 0.3, `hand {fmt(a.handHead)} vs head-centre height (+- 0.3)`)
	bar(a.upperArmUp >= 20, `upper arm {fmt(a.upperArmUp)} deg above horizontal (>= 20)`)
	return out
end

local function contactFails(raw: any): { string }
	local a = arm(raw)
	local out = {}
	local function bar(ok: boolean, msg: string)
		if not ok then
			table.insert(out, msg)
		end
	end
	bar(a.handTop >= 0.3, `hand {fmt(a.handTop)} above the head top (>= 0.3)`)
	bar(a.handAhead >= 0.3, `hand {fmt(a.handAhead)} ahead of the shoulder (>= 0.3)`)
	bar(a.shoulders >= 0.5, `shoulder line {fmt(a.shoulders)} (>= 0.5: the hitting shoulder over)`)
	bar(
		a.armTrunk >= 122 and a.armTrunk <= 146,
		`arm {fmt(a.armTrunk)} deg to the trunk (130 +- 8, +- 8 rig slack)`
	)
	return out
end

-- As BodyAnimator builds the approach charge: the Dip scaled to `depth`, Approach added raw, feet levelled (footPlant).
local function approachRig(approach: any, depth: number): any
	local pose = PoseMath.footPlant(
		PoseMath.addRaw(PoseMath.dipPose(PoseMath.expand(POSES.Dip), depth), PoseMath.expand(approach))
	)
	local rig = RigFK.fk(pose, nil, RigBalance.RIG)
	return rig, pose
end

local function soleOf(rig: any, foot: string): number
	return RigBalance.soleY({ LeftFoot = rig[foot], RightFoot = rig[foot] } :: any)
end

local function plantFails(approach: any): { string }
	local out = {}
	for _, depth in DEPTHS do
		local rig, pose = approachRig(approach, depth)
		for _, foot in { "LeftFoot", "RightFoot" } do
			local s = soleOf(rig, foot)
			if s < -0.1 or s > 0.08 then
				table.insert(out, `depth {fmt(depth)} {foot} sole {fmt(s)} (-0.1 .. 0.08)`)
			end
		end
		local lead = rig.RightFoot.cf.Position.Z - rig.LeftFoot.cf.Position.Z
		if lead < 0.8 or lead > 1.2 then
			table.insert(out, `depth {fmt(depth)} left foot {fmt(lead)} ahead (0.8 .. 1.2)`)
		end
		if depth == 1 then
			local l = 180 + PoseMath.clampPose(pose).LeftKnee.pitch
			local r = 180 + PoseMath.clampPose(pose).RightKnee.pitch
			if l < 110 or l > 125 then
				table.insert(out, `left (plant) knee {fmt(l)} deg (110 .. 125, [F19] 116-121)`)
			end
			if r < 85 or r > 100 then
				table.insert(out, `right knee {fmt(r)} deg (85 .. 100, [F19] 90-96)`)
			end
		end
	end
	return out
end

local function feintFails(raw: any): { string }
	local a = arm(raw)
	local out = {}
	if a.handAhead < 0.25 then
		table.insert(out, `feint hand {fmt(a.handAhead)} ahead of the shoulder (>= 0.25)`)
	end
	if a.handTop < 0.25 then
		table.insert(out, `feint hand {fmt(a.handTop)} above the head top (>= 0.25)`)
	end
	if a.shoulders < 0.2 then
		table.insert(out, `feint shoulder line {fmt(a.shoulders)} (>= 0.2)`)
	end
	return out
end

-- A one-shot from Config (or `def`) sampled like BodyAnimator.sampleOneShot at full weight.
local function sampleShot(def: any, from: Pose, hold: Pose, t: number): Pose
	local keys: { PoseMath.Key } = {}
	for i, k in def.Keys do
		keys[i] = {
			t = k.t,
			pose = if k.pose == "@from"
				then from
				elseif k.pose == "@hold" then hold
				else PoseMath.expand(POSES[k.pose]),
		}
	end
	return PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, def.Slerp)
end

local function jointAngle(name: string, a: Pose, b: Pose): number
	local ca = PoseMath.toCFrame(name, a[name] or {})
	local _, angle = ca:ToObjectSpace(PoseMath.toCFrame(name, b[name] or {})):ToAxisAngle()
	return math.deg(math.abs(angle))
end

-- The float toss: the first 60 fps frame at which the hitting arm is within 2 deg of ServeTossUp's draw, and the
-- largest per-frame step of the hitting arm on the way.
local function drawTime(def: any): (number, number)
	local hold = PoseMath.expand(POSES.ServeHold)
	local up = PoseMath.expand(POSES.ServeTossUp)
	local prev = sampleShot(def, hold, hold, 0)
	local worst = 0
	for f = 1, 60 do
		local pose = sampleShot(def, hold, hold, f / 60)
		for _, name in { "RightShoulder", "RightElbow" } do
			worst = math.max(worst, jointAngle(name, prev, pose))
		end
		prev = pose
		if jointAngle("RightShoulder", pose, up) <= 2 and jointAngle("RightElbow", pose, up) <= 2 then
			return f / 60, worst
		end
	end
	return math.huge, worst
end

local function stopFails(raw: any): { string }
	local rig, j = RigFK.fk(PoseMath.footPlant(PoseMath.expand(raw)), true)
	local hand = rig.RightHand.cf.Position
	local out = {}
	if j.RightShoulder.Z - hand.Z < 1.2 then
		table.insert(out, `finish hand {fmt(j.RightShoulder.Z - hand.Z)} ahead of the shoulder (>= 1.2)`)
	end
	if hand.Y < j.RightShoulder.Y - 0.6 then
		table.insert(out, `finish hand {fmt(hand.Y - j.RightShoulder.Y)} vs the shoulder (>= -0.6)`)
	end
	return out
end

local function tossStepFails(raw: any): { string }
	local rig = RigFK.fk(PoseMath.footPlant(PoseMath.expand(raw)), true)
	local out = {}
	local lead = rig.LeftFoot.cf.Position.Z - rig.RightFoot.cf.Position.Z
	if lead < 0.6 then
		table.insert(out, `right foot {fmt(lead)} ahead of the left (>= 0.6: the first step of the run)`)
	end
	return out
end

return function(test)
	test(
		"T-211 S6 the cocked elbow: at or above the hitting shoulder, wrist high, hand at head height",
		function()
			local fails = cockFails(POSES.SpikeCocked)
			expect.equal(#fails, 0, table.concat(fails, "; "))
		end
	)

	test(
		"T-211 S9 the contact reach: hand over the head top and in front, the shoulder see-saw, arm ~130",
		function()
			local fails = contactFails(POSES.SpikeAction)
			expect.equal(#fails, 0, table.concat(fails, "; "))
			-- the see-saw: the cock drops the hitting shoulder, the contact lifts it (attack_serve.md §1.2)
			local cock, hit = arm(POSES.SpikeCocked), arm(POSES.SpikeAction)
			expect.truthy(cock.shoulders <= -0.4, `cocked shoulder line {fmt(cock.shoulders)} (<= -0.4)`)
			expect.truthy(
				hit.shoulders - cock.shoulders >= 1.0,
				`see-saw {fmt(hit.shoulders - cock.shoulders)}`
			)
		end
	)

	test(
		"T-211 S3 the approach plant: both soles down at every dip depth, knees 118 / 90, left foot ahead",
		function()
			local fails = plantFails(POSES.Approach)
			expect.equal(#fails, 0, table.concat(fails, "; "))
		end
	)

	test(
		"T-211 F2 / F3 the feint: hand in front and over the head at a 0.10 contact, the push after, no pop",
		function()
			local fails = feintFails(POSES.Feint)
			expect.equal(#fails, 0, table.concat(fails, "; "))
			local def = SHOTS.Feint
			expect.equal(def.Keys[2].pose, "Feint")
			expect.near(def.Keys[2].t, 0.1, 1e-9, "contact key")
			expect.near(def.Ends.RightWrist, def.Keys[2].t, 1e-9, "the wrist lands at contact")
			expect.equal(def.Cocking, true, "Cocking")
			expect.equal(def.Slerp and def.Slerp.RightShoulder, true, "shoulder slerp")
			expect.truthy(
				POSES.FeintPush.RightWrist.pitch > POSES.Feint.RightWrist.pitch,
				"the wrist pushes through after contact"
			)
			-- out of the full cock, the trunk and neck (now on the 0.10 key, or kept on 0.2 by Ends) step <= 12 deg per
			-- 60 fps frame (T-214) at 30 / 60 / 144; the legs keep the pre-T-211 0.2 s swing frame for frame (the old feint's
			-- own first knee step, 13.6 at 60 fps, is unchanged); the arm's raise is the move itself (reported in STATUS)
			local air = PoseMath.expand(POSES.Airborne)
			local cocked = PoseMath.spikeChargePose(air, PoseMath.expand(POSES.SpikeCocked), 1)
			local oldDef = {
				Easing = def.Easing,
				Keys = { { t = 0, pose = "@from" }, { t = 0.2, pose = "Feint" }, { t = 0.4, pose = "@hold" } },
			}
			for _, fps in { 30, 60, 144 } do
				local prev = sampleShot(def, cocked, air, 0)
				for f = 1, math.ceil(def.Duration * fps) do
					local pose = sampleShot(def, cocked, air, f / fps)
					for _, name in { "Root", "Waist", "Neck" } do
						local step = jointAngle(name, prev, pose)
						local cap = 12 * math.max(1, 60 / fps)
						expect.truthy(step <= cap, `{fps} fps frame {f} {name} stepped {fmt(step)} (> {cap})`)
					end
					if f / fps <= 0.2 then
						local old = sampleShot(oldDef, cocked, air, f / fps)
						for _, name in { "LeftHip", "RightHip", "LeftKnee", "RightKnee" } do
							expect.truthy(
								jointAngle(name, old, pose) <= 1e-3,
								`{fps} fps frame {f} {name} off the old leg swing`
							)
						end
					end
					prev = pose
				end
			end
		end
	)

	test(
		"T-211 V2 / V7 / J2 the serves: arm back by ~0.3 s, the finish high and long, the toss steps right",
		function()
			local t, worst = drawTime(SHOTS.ServeToss)
			expect.truthy(t <= 0.34, `float toss: the hitting arm drawn at {fmt(t)} s (<= 0.34)`)
			expect.truthy(worst <= 12.5, `float toss: the hitting arm stepped {fmt(worst)} deg a frame`)
			local fails = stopFails(POSES.ServeStop)
			for _, f in tossStepFails(POSES.JumpTossUp) do
				table.insert(fails, f)
			end
			expect.equal(#fails, 0, table.concat(fails, "; "))
			-- the finish holds 0.10-0.30, then the hold; the fold key is gone
			local keys = SHOTS.Serve.Keys
			local stops = {}
			for _, k in keys do
				expect.truthy(k.pose ~= "ServeFollow", "the fold key is gone")
				if k.pose == "ServeStop" then
					table.insert(stops, k.t)
				end
			end
			expect.equal(#stops, 2, "ServeStop keys")
			expect.near(stops[1], 0.1, 1e-9)
			expect.near(stops[2], 0.3, 1e-9)
			expect.equal(POSES.ServeFollow, nil, "ServeFollow removed")
		end
	)

	test(
		"T-211 timing: the gameplay-synced keys are unchanged (spike / serve contact, toss releases)",
		function()
			expect.near(SHOTS.Spike.Keys[2].t, 0.1, 1e-9, "Spike contact key")
			expect.equal(SHOTS.Spike.Keys[2].pose, "SpikeAction")
			expect.near(SHOTS.Serve.Keys[2].t, 0.033, 1e-9, "Serve contact key")
			expect.equal(SHOTS.Serve.Keys[2].pose, "ServePunch")
			expect.near(SHOTS.Serve.Duration, 0.533, 1e-9, "Serve duration")
			expect.near(Config.Anim.ServeTossRelease.ServeToss, 0.1, 1e-9)
			expect.near(Config.Anim.ServeTossRelease.JumpServeToss, 0.08, 1e-9)
			expect.near(SHOTS.JumpServeToss.Keys[2].t, 0.08, 1e-9, "jump toss release key")
			expect.near(SHOTS.ServeToss.Keys[2].t, 0.1, 1e-9, "float toss release key")
		end
	)

	test("T-211 guards: every new or changed key passes T-214's PoseGuard", function()
		for _, name in { "SpikeCocked", "SpikeAction", "Feint", "FeintPush" } do
			local g = arm(POSES[name]).guards
			expect.equal(#g, 0, `{name}: {table.concat(g, ", ")}`)
		end
		for _, name in { "ServeStop", "JumpTossUp" } do
			local rig = RigFK.fk(PoseMath.footPlant(PoseMath.expand(POSES[name])), true)
			local g = PoseGuard.check(rig)
			expect.equal(#g, 0, `{name}: {table.concat(g, ", ")}`)
		end
		for _, depth in DEPTHS do
			local g = PoseGuard.check((approachRig(POSES.Approach, depth)))
			expect.equal(#g, 0, `approach depth {depth}: {table.concat(g, ", ")}`)
		end
	end)

	test("T-211 mutation rows: the pre-T-211 values fail rows 1-5", function()
		local oldCock = with(POSES.SpikeCocked, {
			RightShoulder = { pitch = -20, roll = 110, yaw = 115 },
			Waist = with(POSES.SpikeCocked.Waist, { roll = -8 }),
		})
		expect.truthy(#cockFails(oldCock) > 0, "the dropped elbow (roll 110) should fail")
		local oldHit = with(POSES.SpikeAction, {
			Root = { pitch = -5, yaw = 15 },
			Waist = { pitch = -3, yaw = 10 },
			RightShoulder = { pitch = 170, roll = 15, yaw = -20 },
		})
		expect.truthy(#contactFails(oldHit) > 0, "the no-reach contact should fail")
		local oldPlant = with(POSES.Approach, { LeftHip = { pitch = 25 }, RightHip = { pitch = 5 } })
		oldPlant.LeftKnee = nil
		expect.truthy(#plantFails(oldPlant) > 0, "the floating plant should fail")
		local oldFeint = with(POSES.Feint, {
			Waist = { pitch = -5 },
			RightShoulder = { pitch = 178, roll = 5 },
			RightElbow = { pitch = 5 },
			RightWrist = { pitch = 30 },
		})
		expect.truthy(#feintFails(oldFeint) > 0, "the locked feint arm should fail")
		local oldToss = with(SHOTS.ServeToss, {
			Delays = with(SHOTS.ServeToss.Delays, { RightShoulder = 0.05, RightElbow = 0.05 }),
			Ends = with(SHOTS.ServeToss.Ends, { RightShoulder = 0.3, RightElbow = 0.3 }),
		})
		expect.truthy(drawTime(oldToss) > 0.34, "the late draw should fail")
		local oldFollow = with(POSES.ServeStop, {
			RightShoulder = { pitch = 50, yaw = -60 },
			RightElbow = { pitch = 100 },
			RightWrist = { pitch = 0 },
		})
		expect.truthy(#stopFails(oldFollow) > 0, "the fold to the chest should fail")
		local oldJumpToss = with(POSES.JumpTossUp, {
			Root = { offset = Vector3.new(0, -0.06, 0) },
			LeftHip = { pitch = 18, roll = 8 },
			RightHip = { pitch = -8, roll = 8 },
			LeftKnee = { pitch = -12 },
			RightKnee = { pitch = -6 },
		})
		expect.truthy(#tossStepFails(oldJumpToss) > 0, "the standing left-foot toss should fail")
	end)
end
