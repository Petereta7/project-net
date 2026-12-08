--!strict
-- Test / tool helper (not a spec), T-106: the §10.7c pancake-dive angles measured on RigFK world segments the way the
-- reference clip was measured (MediaPipe, side view): every segment is projected onto the character's sagittal plane
-- (the HumanoidRootPart's Y / Z plane: RigFK stands it upright facing -Z) and measured there.
--   trunk    hip centre -> shoulder centre vs the horizontal (0 = flat, + = shoulders above the hips)
--   hip      thigh (hip -> knee) vs the trunk line pointing down the body: + flexion (toward the body's front), - extension
--   shoulder upper arm (shoulder -> elbow) vs the same line: 0 along the body, 180 overhead (past overhead reads > 180)
--   knee / elbow  flexion between the two segments (0 = straight)
-- Sides (§10.7c): reach arm and kick leg = the ball's side (Right for the unmirrored sheet), support arm and step leg =
-- the other side. Needs the Roblox datatypes as globals.

local RigFK = require("./RigFK")

local DiveAngles = {}

export type Angles = {
	trunk: number,
	reachShoulder: number,
	reachElbow: number,
	supportShoulder: number,
	supportElbow: number,
	stepHip: number,
	stepKnee: number,
	kickHip: number,
	kickKnee: number,
}

DiveAngles.COLUMNS = {
	"trunk",
	"reachShoulder",
	"reachElbow",
	"supportShoulder",
	"supportElbow",
	"stepHip",
	"stepKnee",
	"kickHip",
	"kickKnee",
}

-- §10.7c R15 design targets (trunk = 90 + Root pitch), default right reach, per key pose name.
DiveAngles.TARGETS = {
	DiveLunge = {
		trunk = 20,
		reachShoulder = 125,
		reachElbow = 12,
		supportShoulder = 110,
		supportElbow = 28,
		stepHip = 85,
		stepKnee = 45,
		kickHip = 40,
		kickKnee = 20,
	},
	DivePushOff = {
		trunk = -8,
		reachShoulder = 150,
		reachElbow = 6,
		supportShoulder = 120,
		supportElbow = 25,
		stepHip = 88,
		stepKnee = 30,
		kickHip = 15,
		kickKnee = 18,
	},
	DiveKickRise = {
		trunk = -10,
		reachShoulder = 162,
		reachElbow = 10,
		supportShoulder = 105,
		supportElbow = 45,
		stepHip = 55,
		stepKnee = 8,
		kickHip = -14,
		kickKnee = 6, -- T-186 part C slice 2 (§3): 14 -> 6, "still straight"
	},
	DiveContact = {
		trunk = -10,
		reachShoulder = 172, -- T-186 part C slice 2: §3's 175 on the sheet held back (Q-190: the reach hand leaves the floor)
		reachElbow = 4,
		supportShoulder = 72,
		supportElbow = 72,
		stepHip = 42,
		stepKnee = 8,
		kickHip = -22,
		kickKnee = 10, -- T-186 part C slice 2 (§3): 22 -> 10, a straight line fingertip to toe
	},
	-- T-186 part C slice 2 (§3): the moving hold 0.05 s after Contact: the reach on 3 deg (world 164 -> 167), the support
	-- arm on its way down (bent to absorb), the rest ~15 % toward DiveLand
	DiveContactHold = {
		trunk = -10,
		reachShoulder = 167,
		reachElbow = 4,
		supportShoulder = 55,
		supportElbow = 86,
		stepHip = 38,
		stepKnee = 9,
		kickHip = -23,
		kickKnee = 13,
	},
	DiveLand = {
		trunk = -5,
		reachShoulder = 176,
		reachElbow = 3,
		supportShoulder = 42,
		supportElbow = 70,
		stepHip = 10,
		stepKnee = 15,
		kickHip = -36,
		kickKnee = 30,
	},
	DiveSlide = {
		trunk = -2,
		reachShoulder = 180,
		reachElbow = 3,
		supportShoulder = 15,
		supportElbow = 45,
		stepHip = 0,
		stepKnee = 35,
		kickHip = -66,
		kickKnee = 18,
	},
	DiveKickPeak = {
		trunk = 0,
		reachShoulder = 180,
		reachElbow = 4,
		supportShoulder = 8,
		supportElbow = 25,
		stepHip = 0,
		stepKnee = 65,
		kickHip = -79,
		kickKnee = 10,
	},
} :: { [string]: Angles }

-- The §10.7c keys in timeline order.
DiveAngles.KEYS = {
	"DiveLunge",
	"DivePushOff",
	"DiveKickRise",
	"DiveContact",
	"DiveContactHold",
	"DiveLand",
	"DiveSlide",
	"DiveKickPeak",
}

DiveAngles.TOLERANCE = 12

-- (forward, up) of a world vector in the sagittal plane: forward = -Z.
local function flat(v: Vector3): Vector2
	return Vector2.new(-v.Z, v.Y)
end

local function dot(a: Vector2, b: Vector2): number
	return a.X * b.X + a.Y * b.Y
end

local function between(a: Vector2, b: Vector2): number
	local c = dot(a.Unit, b.Unit)
	return math.deg(math.acos(math.clamp(c, -1, 1)))
end

-- The angles of a pose's world joints (RigFK.fk's second result). `left` = the reach / kick side is Left (mirrored).
function DiveAngles.measure(joints: { [string]: Vector3 }, left: boolean?): Angles
	local reach = if left then "Left" else "Right"
	local other = if left then "Right" else "Left"
	local hipMid = (joints.LeftHip + joints.RightHip) / 2
	local shoulderMid = (joints.LeftShoulder + joints.RightShoulder) / 2
	local up = flat(shoulderMid - hipMid).Unit
	local down = -up
	local front = Vector2.new(up.Y, -up.X) -- the trunk line turned 90 deg toward the body's front
	local function rel(seg: Vector2): number
		return math.deg(math.atan2(dot(seg, front), dot(seg, down)))
	end
	local function hip(side: string): number
		return rel(flat(joints[side .. "Knee"] - joints[side .. "Hip"]))
	end
	local function shoulder(side: string): number
		local a = rel(flat(joints[side .. "Elbow"] - joints[side .. "Shoulder"]))
		return if a < -90 then a + 360 else a
	end
	local function knee(side: string): number
		return between(
			flat(joints[side .. "Knee"] - joints[side .. "Hip"]),
			flat(joints[side .. "Ankle"] - joints[side .. "Knee"])
		)
	end
	local function elbow(side: string): number
		return between(
			flat(joints[side .. "Elbow"] - joints[side .. "Shoulder"]),
			flat(joints[side .. "Wrist"] - joints[side .. "Elbow"])
		)
	end
	return {
		trunk = math.deg(math.asin(math.clamp(up.Y, -1, 1))),
		reachShoulder = shoulder(reach),
		reachElbow = elbow(reach),
		supportShoulder = shoulder(other),
		supportElbow = elbow(other),
		stepHip = hip(other),
		stepKnee = knee(other),
		kickHip = hip(reach),
		kickKnee = knee(reach),
	}
end

-- Measure a pose on a rig (default the dive's T062 rig).
function DiveAngles.ofPose(pose: any, left: boolean?, rigName: RigFK.RigName?, kickHip: string?): Angles
	local _, joints = RigFK.fk(pose, nil, rigName or "T062", kickHip)
	return DiveAngles.measure(joints, left)
end

-- The columns more than TOLERANCE off their target: { "kickHip 30.0 vs -79" , ... }.
function DiveAngles.misses(a: Angles, target: Angles, tol: number?): { string }
	local out = {}
	local lim = tol or DiveAngles.TOLERANCE
	for _, col in DiveAngles.COLUMNS do
		local got, want = (a :: any)[col] :: number, (target :: any)[col] :: number
		if math.abs(got - want) > lim then
			table.insert(out, string.format("%s %.1f vs %g", col, got, want))
		end
	end
	return out
end

return DiveAngles
