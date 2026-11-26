--!strict
-- T-056 offline check (lune run tools/spacing_fit): foot spacing across the body (PoseMath.footSpacing, default R15 leg)
-- of every pose used in the air, plus the hip roll that would hit a given spacing with the pose's other values kept.
-- Not part of the game build.

local roblox = require("@lune/roblox") :: any
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame" } do
	globals[name] = roblox[name]
end
local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame

local Config = require("../src/shared/Config")
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")

local THIGH, SHIN, HIP_HALF = 0.863, 0.9725, 0.5

-- R15 forward kinematics as tools/recharge_fit (attachments from a Play session)
local V = Vector3.new
-- joint = { parent part, child part, a0 (parent attachment), a1 (child attachment) }
local JOINTS = {
	{ "Root", "HumanoidRootPart", "LowerTorso", V(0, -1.05, 0), V(0, -0.21, 0) },
	{ "Waist", "LowerTorso", "UpperTorso", V(0, 0.21, 0), V(0, -0.84, 0) },
	{ "Neck", "UpperTorso", "Head", V(0, 0.84, 0), V(0, -0.5567, 0) },
	{ "RightShoulder", "UpperTorso", "RightUpperArm", V(1, 0.5912, 0), V(-0.5, 0.414, 0) },
	{ "LeftShoulder", "UpperTorso", "LeftUpperArm", V(-1, 0.5912, 0), V(0.5, 0.414, 0) },
	{ "RightElbow", "RightUpperArm", "RightLowerArm", V(0, -0.3509, 0), V(0, 0.2715, 0) },
	{ "LeftElbow", "LeftUpperArm", "LeftLowerArm", V(0, -0.3508, 0), V(0, 0.2716, 0) },
	{ "RightWrist", "RightLowerArm", "RightHand", V(0, -0.526, 0), V(0, 0.1313, 0) },
	{ "LeftWrist", "LeftLowerArm", "LeftHand", V(0, -0.526, 0), V(0, 0.1313, 0) },
	{ "RightHip", "LowerTorso", "RightUpperLeg", V(0.5, -0.21, 0), V(0, 0.4418, 0) },
	{ "LeftHip", "LowerTorso", "LeftUpperLeg", V(-0.5, -0.21, 0), V(0, 0.4418, 0) },
	{ "RightKnee", "RightUpperLeg", "RightLowerLeg", V(0, -0.421, 0), V(0, 0.3981, 0) },
	{ "LeftKnee", "LeftUpperLeg", "LeftLowerLeg", V(0, -0.4212, 0), V(0, 0.398, 0) },
	{ "RightAnkle", "RightLowerLeg", "RightFoot", V(0, -0.5745, 0), V(0, 0.107, 0) },
	{ "LeftAnkle", "LeftLowerLeg", "LeftFoot", V(0, -0.5745, 0), V(0, 0.107, 0) },
}
local SIZES = {
	HumanoidRootPart = V(2, 2.1, 1),
	LowerTorso = V(2, 0.4201, 1),
	UpperTorso = V(2, 1.68, 1),
	Head = V(1.1364, 1.1428, 1.138),
	RightUpperArm = V(1, 1.2271, 1),
	LeftUpperArm = V(1, 1.2271, 1),
	RightLowerArm = V(1, 1.1045, 1),
	LeftLowerArm = V(1, 1.1045, 1),
	RightHand = V(1, 0.3151, 1),
	LeftHand = V(1, 0.3151, 1),
	RightUpperLeg = V(1, 1.2774, 1),
	LeftUpperLeg = V(1, 1.2774, 1),
	RightLowerLeg = V(1, 1.2528, 1),
	LeftLowerLeg = V(1, 1.2528, 1),
	RightFoot = V(1, 0.315, 1),
	LeftFoot = V(1, 0.315, 1),
}

local function measure(pose: PoseMath.Pose, plant: boolean): PoseMetrics.Metrics
	pose = PoseMath.clampPose(if plant then PoseMath.footPlant(pose) else pose)
	local cfs: { [string]: CFrame } = { HumanoidRootPart = CFrame.new(0, 3.15, 0) }
	for _, j in JOINTS do
		local name, p0, p1, a0, a1 = j[1], j[2], j[3], j[4], j[5]
		cfs[p1] = cfs[p0] * CFrame.new(a0) * PoseMath.toCFrame(name, pose[name] or {}) * CFrame.new(-a1)
	end
	local rig: PoseMetrics.Rig = {}
	for name, cf in cfs do
		rig[name] = { cf = cf, size = SIZES[name] }
	end
	return PoseMetrics.measure(rig)
end

-- knee centres across the body (root space), as footSpacing for the thigh only
local function kneeSpacing(pose: PoseMath.Pose): number
	return PoseMath.footSpacing(pose, HIP_HALF, THIGH, 0)
end

local P = Config.Anim.Poses

local function spacing(pose: PoseMath.Pose): number
	return PoseMath.footSpacing(pose, HIP_HALF, THIGH, SHIN)
end

local function withRoll(pose: PoseMath.Pose, roll: number): PoseMath.Pose
	local out = table.clone(pose)
	for _, side in { "LeftHip", "RightHip" } do
		local j = table.clone(out[side] or {})
		j.roll = roll
		out[side] = j
	end
	return out
end

local function rollFor(pose: PoseMath.Pose, target: number): number
	local lo, hi = -10, 45
	for _ = 1, 60 do
		local mid = (lo + hi) / 2
		if spacing(withRoll(pose, mid)) < target then
			lo = mid
		else
			hi = mid
		end
	end
	return (lo + hi) / 2
end

local ROWS = {
	{ "Ready", 0, true },
	{ "Stance", 0, true },
	{ "BlockReady", 0, true },
	{ "Dip", 1.6, true },
	{ "Takeoff", 1.5 },
	{ "BlockTakeoff", 1.5 },
	{ "Airborne", 1.6 },
	{ "SpikeCocked", 1.7 },
	{ "SpikeAction", 1.7 },
	{ "SpikeFollow", 1.7 },
	{ "Feint", 1.7 },
	{ "Block", 1.7 },
	{ "SetExtend", 1.7 },
	{ "SetFollow", 1.7 },
	{ "BackSetExtend", 1.7 },
	{ "SetReady", 1.6, true },
	{ "Landing", 1.6, true },
	{ "BlockLanding", 1.6, true },
}
for _, row in ROWS do
	local pose = PoseMath.expand(P[row[1]])
	local hip = pose.RightHip or {}
	local m: any = measure(pose, row[3] == true)
	local l, r = m.Left or {}, m.Right or {}
	local line = string.format(
		"%-14s roll %5.1f yaw %5.1f  feet %.3f knees %.3f  toeOut L %5.1f R %5.1f  thigh L %5.1f R %5.1f  knee L %5.1f R %5.1f",
		row[1],
		hip.roll or 0,
		hip.yaw or 0,
		spacing(pose),
		kneeSpacing(pose),
		l.toeOut or 0,
		r.toeOut or 0,
		l.thigh or 0,
		r.thigh or 0,
		l.knee or 0,
		r.knee or 0
	)
	if row[2] > 0 then
		line ..= string.format("   roll for %.1f: %.2f", row[2], rollFor(pose, row[2]))
	end
	print(line)
end
