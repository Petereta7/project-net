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
local CLASSIC_JOINTS = {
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
local CLASSIC_SIZES = {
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

-- T-066 pass 2: the rig every player spawns with since T-062 (Avatar scales normalized; HipHeight 2.0, the classic
-- rig's heights x ~0.952, depth unchanged, bigger head). Attachments dumped from a Play session, 2026-11-25. The dive
-- is fitted on this one (the classic rig sat its prone body ~0.05 higher than the live one).
local T062_JOINTS = {
	{ "Root", "HumanoidRootPart", "LowerTorso", V(0, -1, 0), V(0, -0.2, 0) },
	{ "Waist", "LowerTorso", "UpperTorso", V(0, 0.2, 0), V(0, -0.8, 0) },
	{ "Neck", "UpperTorso", "Head", V(0, 0.8, 0), V(0, -0.586, 0) },
	{ "RightShoulder", "UpperTorso", "RightUpperArm", V(1, 0.563, 0), V(-0.5, 0.3943, 0) },
	{ "LeftShoulder", "UpperTorso", "LeftUpperArm", V(-1, 0.563, 0), V(0.5, 0.3943, 0) },
	{ "RightElbow", "RightUpperArm", "RightLowerArm", V(0, -0.3342, 0), V(0, 0.2586, 0) },
	{ "LeftElbow", "LeftUpperArm", "LeftLowerArm", V(0, -0.3341, 0), V(0, 0.2587, 0) },
	{ "RightWrist", "RightLowerArm", "RightHand", V(0, -0.5009, 0), V(0, 0.125, 0) },
	{ "LeftWrist", "LeftLowerArm", "LeftHand", V(0, -0.5009, 0), V(0, 0.125, 0) },
	{ "RightHip", "LowerTorso", "RightUpperLeg", V(0.5, -0.2, 0), V(0, 0.4208, 0) },
	{ "LeftHip", "LowerTorso", "LeftUpperLeg", V(-0.5, -0.2, 0), V(0, 0.4208, 0) },
	{ "RightKnee", "RightUpperLeg", "RightLowerLeg", V(0, -0.4009, 0), V(0, 0.3792, 0) },
	{ "LeftKnee", "LeftUpperLeg", "LeftLowerLeg", V(0, -0.4011, 0), V(0, 0.379, 0) },
	{ "RightAnkle", "RightLowerLeg", "RightFoot", V(0, -0.5472, 0), V(0, 0.1019, 0) },
	{ "LeftAnkle", "LeftLowerLeg", "LeftFoot", V(0, -0.5472, 0), V(0, 0.1019, 0) },
}
local T062_SIZES = {
	HumanoidRootPart = V(2, 2, 1),
	LowerTorso = V(2, 0.4001, 1),
	UpperTorso = V(2, 1.6, 1),
	Head = V(1.1962, 1.2029, 1.1979),
	RightUpperArm = V(1, 1.1687, 1),
	LeftUpperArm = V(1, 1.1687, 1),
	RightLowerArm = V(1, 1.0519, 1),
	LeftLowerArm = V(1, 1.0519, 1),
	RightHand = V(1, 0.3001, 1),
	LeftHand = V(1, 0.3001, 1),
	RightUpperLeg = V(1, 1.2166, 1),
	LeftUpperLeg = V(1, 1.2166, 1),
	RightLowerLeg = V(1, 1.1931, 1),
	LeftLowerLeg = V(1, 1.1931, 1),
	RightFoot = V(1, 0.3, 1),
	LeftFoot = V(1, 0.3, 1),
}

export type RigName = "Classic" | "T062"
type RigDef = { joints: { any }, sizes: { [string]: Vector3 }, hipHeight: number, rootHalf: number }
local RIGS: { [string]: RigDef } = {
	Classic = { joints = CLASSIC_JOINTS, sizes = CLASSIC_SIZES, hipHeight = 2.1, rootHalf = 1.05 },
	T062 = { joints = T062_JOINTS, sizes = T062_SIZES, hipHeight = 2, rootHalf = 1 },
}

-- T-075: T062 is the default (every player spawns on it since T-062). Classic stays for BlockLeanClient's two-rig row
-- (the lean must hold on whatever rig BodyAnimator reads) and as the record of the pre-T-062 fits.
RigFK.DEFAULT = "T062" :: RigName
RigFK.HIP_HEIGHT = RIGS.T062.hipHeight

local function def(rigName: RigName?): RigDef
	return RIGS[rigName or RigFK.DEFAULT]
end

-- The HumanoidRootPart's CFrame fk stands the rig on (upright at the origin facing -Z, feet on Y 0).
function RigFK.rootCFrame(rigName: RigName?): CFrame
	local d = def(rigName)
	return CFrame.new(0, d.hipHeight + d.rootHalf, 0)
end

-- A part's size on `rigName` (default T062).
function RigFK.size(part: string, rigName: RigName?): Vector3
	return def(rigName).sizes[part]
end

-- A joint's attachments a0 (parent), a1 (child) on `rigName` (default T062).
function RigFK.joint(name: string, rigName: RigName?): (Vector3, Vector3)
	for _, j in def(rigName).joints do
		if j[1] == name then
			return j[4], j[5]
		end
	end
	error(`RigFK.joint: no joint {name}`)
end

-- The leg as BodyAnimator reads it from the rig (the PoseMath.footSpacing / legVector / shuffle arguments): the hip
-- joint's half width, thigh = hip -> knee attachments, shin = knee -> ankle attachments (right leg; the left one differs
-- by <= 2e-4).
function RigFK.leg(rigName: RigName?): { hipHalf: number, thigh: number, shin: number }
	local hip0, hip1 = RigFK.joint("RightHip", rigName)
	local knee0, knee1 = RigFK.joint("RightKnee", rigName)
	local ankle0 = RigFK.joint("RightAnkle", rigName)
	return {
		hipHalf = math.abs(hip0.X),
		thigh = math.abs(hip1.Y) + math.abs(knee0.Y),
		shin = math.abs(knee1.Y) + math.abs(ankle0.Y),
	}
end

-- The rig (part CFrames + sizes) and the world joint positions for `pose`, clamped to §8 as BodyAnimator writes it
-- (`cocking` = the spike's shoulder exception, `kickHip` = A-068's dive kick-hip exception, PoseMath.diveKickHip). The
-- HumanoidRootPart stands upright at the origin facing -Z, feet on Y 0. `rigName` picks the rig (default T062).
-- `rootPre` (T-109 part 2) pre-multiplies the Root joint's Transform, as BodyAnimator's layer.rootPre does.
-- `preClamped` (T-180 part 4): the pose is already clamped the way BodyAnimator writes it (RunCycle.pose runs
-- RunCycle.clampRun, whose run-only hip floor is below §8's -30), so it is drawn as is instead of re-clamped to §8.
function RigFK.fk(
	pose: PoseMath.Pose,
	cocking: boolean?,
	rigName: RigName?,
	kickHip: string?,
	rootPre: CFrame?,
	preClamped: boolean?
): (PoseMetrics.Rig, { [string]: Vector3 })
	local rd = def(rigName)
	if not preClamped then
		pose = PoseMath.clampPose(pose, cocking, kickHip)
	end
	local cfs: { [string]: CFrame } = { HumanoidRootPart = RigFK.rootCFrame(rigName) }
	local joints: { [string]: Vector3 } = {}
	for _, j in rd.joints do
		local name, p0, p1, a0, a1 = j[1], j[2], j[3], j[4], j[5]
		local parent = cfs[p0]
		local t = PoseMath.toCFrame(name, pose[name] or {})
		if rootPre and name == "Root" then
			t = rootPre * t
		end
		cfs[p1] = parent * CFrame.new(a0) * t * CFrame.new(-a1)
		joints[name] = parent * a0
	end
	local rig: PoseMetrics.Rig = {}
	for name, cf in cfs do
		rig[name] = { cf = cf, size = rd.sizes[name] }
	end
	return rig, joints
end

-- T-109 part 2: the Root joint's C0 (the HumanoidRootPart's rig attachment) on `rigName` (default T062).
function RigFK.rootC0(rigName: RigName?): CFrame
	return CFrame.new(def(rigName).joints[1][4])
end

return RigFK
