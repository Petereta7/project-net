--!strict
-- Test / tool helper (not a spec): forward kinematics of the default R15 rig for a PoseMath pose, so world-space
-- PoseMetrics checks run offline. Attachment positions dumped from a Play session (T-055 recharge_fit); every attachment
-- is identity-oriented, so child = parent * CFrame.new(a0) * Transform * CFrame.new(-a1).
-- Needs the Roblox datatypes as globals (tests/run injects them; tools inject them the same way).

local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")

local RigFK = {}

local V = Vector3.new
-- joint = { name, parent part, child part, a0 (parent attachment), a1 (child attachment) }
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
RigFK.HIP_HEIGHT = 2.1

-- The rig (part CFrames + sizes) and the world joint positions for `pose`, clamped to §8 as BodyAnimator writes it
-- (`cocking` = the spike's shoulder exception). The HumanoidRootPart stands upright at the origin facing -Z.
function RigFK.fk(pose: PoseMath.Pose, cocking: boolean?): (PoseMetrics.Rig, { [string]: Vector3 })
	pose = PoseMath.clampPose(pose, cocking)
	local cfs: { [string]: CFrame } = { HumanoidRootPart = CFrame.new(0, RigFK.HIP_HEIGHT + 1.05, 0) }
	local joints: { [string]: Vector3 } = {}
	for _, j in JOINTS do
		local name, p0, p1, a0, a1 = j[1], j[2], j[3], j[4], j[5]
		local parent = cfs[p0]
		local t = PoseMath.toCFrame(name, pose[name] or {})
		cfs[p1] = parent * CFrame.new(a0) * t * CFrame.new(-a1)
		joints[name] = parent * a0
	end
	local rig: PoseMetrics.Rig = {}
	for name, cf in cfs do
		rig[name] = { cf = cf, size = SIZES[name] }
	end
	return rig, joints
end

return RigFK
