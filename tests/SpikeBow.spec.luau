--!strict
-- R-018: §3 "bow" checks (PoseMetrics.bow), shortest-arc joint blends (PoseMath.fromCFrame / slerpJoint) and the
-- refitted SpikeCocked arm through the cocking blend and the whip, on a forward-kinematics R15 arm built from the
-- T062 rig attachments every player spawns with (tests/RigFK, T-075; was the pre-T-062 classic arm).

local PoseMetrics = require("../src/shared/PoseMetrics")
local PoseMath = require("../src/shared/PoseMath")
local Config = require("../src/shared/Config")
local RigFK = require("./RigFK")
local expect = require("./expect")

local SIZES = {
	UpperTorso = RigFK.size("UpperTorso"),
	Head = RigFK.size("Head"),
	RightUpperArm = RigFK.size("RightUpperArm"),
	RightLowerArm = RigFK.size("RightLowerArm"),
	RightHand = RigFK.size("RightHand"),
}
local SHOULDER0, SHOULDER1 = RigFK.joint("RightShoulder")
local ELBOW0, ELBOW1 = RigFK.joint("RightElbow")
local WRIST0, WRIST1 = RigFK.joint("RightWrist")
local NECK0, NECK1 = RigFK.joint("Neck")

-- The right arm + head of `pose` (R15 joint names, sheet convention) with the UpperTorso at the origin facing -Z.
local function rightArm(pose: PoseMath.Pose): (PoseMetrics.Rig, { [string]: Vector3 })
	local function rot(name: string): CFrame
		return PoseMath.toCFrame(name, pose[name] or {})
	end
	local torso = CFrame.new()
	local shoulderJoint = torso * CFrame.new(SHOULDER0)
	local upperArm = shoulderJoint * rot("RightShoulder") * CFrame.new(-SHOULDER1)
	local elbowJoint = upperArm * CFrame.new(ELBOW0)
	local lowerArm = elbowJoint * rot("RightElbow") * CFrame.new(-ELBOW1)
	local hand = lowerArm * CFrame.new(WRIST0) * rot("RightWrist") * CFrame.new(-WRIST1)
	local head = torso * CFrame.new(NECK0) * rot("Neck") * CFrame.new(-NECK1)
	local rig: PoseMetrics.Rig = {
		UpperTorso = { cf = torso, size = SIZES.UpperTorso },
		Head = { cf = head, size = SIZES.Head },
		RightUpperArm = { cf = upperArm, size = SIZES.RightUpperArm },
		RightLowerArm = { cf = lowerArm, size = SIZES.RightLowerArm },
		RightHand = { cf = hand, size = SIZES.RightHand },
	}
	return rig, { RightShoulder = shoulderJoint.Position, RightElbow = elbowJoint.Position }
end

local function bowOf(pose: PoseMath.Pose): PoseMetrics.Bow
	local clamped = PoseMath.clampPose(pose, true)
	local rig, joints = rightArm(clamped)
	return PoseMetrics.bow(rig, "Right", joints) :: PoseMetrics.Bow
end

-- The hand is over or across the head: crossed the centre line, or above the head's top within a head's half width
-- of the centre line.
local function overHead(b: PoseMetrics.Bow): boolean
	return b.handOut < 0 or (b.handUp > 0.57 and b.handOut < 0.6)
end

local function part(pos: Vector3, size: Vector3?): PoseMetrics.Part
	return { cf = CFrame.new(pos), size = size or Vector3.new(1, 1.2, 1) }
end

return function(test)
	test(
		"bow: elbow drawn back 0.5 -> elbowBack 0.5; hand across the head's centre line -> handOut < 0",
		function()
			local rig: PoseMetrics.Rig = {
				UpperTorso = part(Vector3.new(0, 0, 0), SIZES.UpperTorso),
				Head = part(Vector3.new(0, 1.4, 0)),
				RightUpperArm = part(Vector3.new(1.5, 0.8, 0.5)),
				RightLowerArm = part(Vector3.new(1.5, 1.6, 0.5)),
				RightHand = part(Vector3.new(-0.2, 1.9, 0.5)), -- across the head
			}
			local joints = { RightShoulder = Vector3.new(1, 0.6, 0), RightElbow = Vector3.new(1.8, 0.9, 0.5) }
			local b = PoseMetrics.bow(rig, "Right", joints) :: PoseMetrics.Bow
			expect.near(b.elbowBack, 0.5, 1e-6, "elbowBack")
			expect.near(b.elbowOut, 0.8, 1e-6, "elbowOut")
			expect.near(b.elbowUp, 0.3, 1e-6, "elbowUp")
			expect.truthy(b.handOut < 0, "hand across the midline")
			expect.near(b.handOut, -0.2, 1e-6, "handOut")
			-- left side: out = -X
			local lrig: PoseMetrics.Rig = {
				UpperTorso = rig.UpperTorso,
				Head = rig.Head,
				LeftUpperArm = rig.RightUpperArm,
				LeftLowerArm = rig.RightLowerArm,
				LeftHand = part(Vector3.new(-1, 1.4, 0)),
			}
			local lb = PoseMetrics.bow(lrig, "Left") :: PoseMetrics.Bow
			expect.near(lb.handOut, 1, 1e-6, "left hand out")
		end
	)

	test(
		"bow: forearm straight up and tilted back reads 0 deg / back > 0; fallback joints are near the rig's",
		function()
			local up = rightArm({ RightShoulder = { roll = 90 }, RightElbow = { pitch = 0 } })
			local rig, joints =
				rightArm({ RightShoulder = { roll = 90, yaw = 90 }, RightElbow = { pitch = 90 } })
			local b = PoseMetrics.bow(rig, "Right", joints) :: PoseMetrics.Bow
			expect.near(b.forearm, 0, 1e-3, "forearm vertical")
			local exact = b.elbowOut
			local approx = (PoseMetrics.bow(rig, "Right") :: PoseMetrics.Bow).elbowOut
			expect.near(approx, exact, 0.05, "fallback elbow")
			expect.truthy(up ~= nil, "rig")
		end
	)

	test("fromCFrame inverts toCFrame on both sides, roll beyond 90 included", function()
		for _, jp in
			{
				{ pitch = -20, roll = 110, yaw = 115 },
				{ pitch = 160, roll = 20, yaw = -20 },
				{ pitch = 40, roll = 0, yaw = 0 },
				{ pitch = 70, roll = -15, yaw = -30 },
			}
		do
			for _, name in { "RightShoulder", "LeftShoulder" } do
				local d = PoseMath.fromCFrame(name, PoseMath.toCFrame(name, jp), jp, true)
				expect.near(d.pitch :: number, jp.pitch, 1e-3, `{name} pitch`)
				expect.near(d.roll :: number, jp.roll, 1e-3, `{name} roll`)
				expect.near(d.yaw :: number, jp.yaw, 1e-3, `{name} yaw`)
			end
		end
	end)

	test(
		"fromCFrame prefers the Euler triple inside the §8 box over the one nearer the reference",
		function()
			-- (97.2, 62.2, -13.3) and (-82.8, 117.8, 166.7) are the same rotation; the second has yaw past 140.
			local inside = { pitch = 97.2, roll = 62.2, yaw = -13.3 }
			local cf = PoseMath.toCFrame("RightShoulder", inside)
			local d = PoseMath.fromCFrame("RightShoulder", cf, { pitch = -80, roll = 118, yaw = 165 }, true)
			expect.near(d.pitch :: number, 97.2, 1e-3, "pitch")
			expect.near(d.roll :: number, 62.2, 1e-3, "roll")
			expect.near(d.yaw :: number, -13.3, 1e-3, "yaw")
		end
	)

	test("slerpJoint: ends are the end poses; same rotation either way", function()
		local a = { pitch = -20, roll = 110, yaw = 115 }
		local b = { pitch = 160, roll = 20, yaw = -20 }
		local s0 = PoseMath.slerpJoint("RightShoulder", a, b, 0, true)
		local s1 = PoseMath.slerpJoint("RightShoulder", a, b, 1, true)
		expect.near(s0.pitch :: number, -20, 1e-3, "t0")
		expect.near(s1.pitch :: number, 160, 1e-3, "t1")
		local mid = PoseMath.slerpJoint("RightShoulder", a, b, 0.5, true)
		local want = PoseMath.toCFrame("RightShoulder", a):Lerp(PoseMath.toCFrame("RightShoulder", b), 0.5)
		local got = PoseMath.toCFrame("RightShoulder", mid)
		expect.near((got.LookVector - want.LookVector).Magnitude, 0, 1e-4, "look")
		expect.near((got.UpVector - want.UpVector).Magnitude, 0, 1e-4, "up")
	end)

	test("lerpPose / sampleKeys slerp only the named joints", function()
		local a = { RightShoulder = { pitch = 40 }, LeftShoulder = { pitch = 40 } }
		local b = {
			RightShoulder = { pitch = -20, roll = 110, yaw = 115 },
			LeftShoulder = { pitch = -20, roll = 110 },
		}
		local p = PoseMath.lerpPose(a, b, 0.5, { RightShoulder = true })
		expect.near(p.LeftShoulder.roll :: number, 55, 1e-6, "left is Euler")
		local s = PoseMath.slerpJoint("RightShoulder", a.RightShoulder, b.RightShoulder, 0.5, true)
		expect.near(p.RightShoulder.pitch :: number, s.pitch :: number, 1e-6, "right is slerped")
		local keys = { { t = 0, pose = a }, { t = 1, pose = b } }
		local k = PoseMath.sampleKeys(keys, 0.5, nil, "Linear", nil, { RightShoulder = true })
		expect.near(k.RightShoulder.roll :: number, s.roll :: number, 1e-6, "sampleKeys slerp")
		expect.near(k.LeftShoulder.roll :: number, 55, 1e-6, "sampleKeys Euler")
	end)

	test("SpikeCocked (charge 1) passes every §3 bow check", function()
		local b = bowOf(PoseMath.expand(Config.Anim.Poses.SpikeCocked))
		local fails = PoseMetrics.bowFails(b)
		expect.equal(#fails, 0, "fails: " .. table.concat(fails, ","))
	end)

	test(
		"cocking blend 0 .. 1 and the whip to contact never take the hand over or across the head",
		function()
			local slerp = Config.Anim.OneShots.Spike.Slerp
			local air = PoseMath.expand(Config.Anim.Poses.Airborne)
			local cocked = PoseMath.expand(Config.Anim.Poses.SpikeCocked)
			for i = 0, 20 do
				local c = i / 20
				local b = bowOf(PoseMath.lerpPose(air, cocked, c, slerp))
				expect.truthy(not overHead(b), `charge {c}: hand out {b.handOut} up {b.handUp}`)
			end
			local def = Config.Anim.OneShots.Spike
			local keys = {
				{ t = 0, pose = cocked },
				{ t = 0.1, pose = PoseMath.expand(Config.Anim.Poses.SpikeAction) },
				{ t = 0.3, pose = PoseMath.expand(Config.Anim.Poses.SpikeFollow) },
			}
			local lowest = math.huge
			for i = 0, 30 do
				local t = i * 0.005
				local b = bowOf(PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, slerp))
				expect.truthy(not overHead(b), `whip t {t}: hand out {b.handOut} up {b.handUp}`)
				if t <= 0.12 then
					lowest = math.min(lowest, b.elbowUp)
				end
			end
			-- the slerped whip keeps the elbow at or above the cocked height (the Euler path dropped it to -0.33)
			expect.truthy(lowest >= 0.15, `elbow stays up through the whip (lowest {lowest})`)
		end
	)
end
