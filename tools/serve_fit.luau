--!strict
-- T-070 offline check of the serve keys (lune run tools/serve_fit): R15 forward kinematics (tests/RigFK) of ServeHold,
-- the floater toss (ServeTossRelease / ServeTossUp), the punch (ServePunch / ServeFollow) and the jump-serve toss
-- (JumpTossRelease / JumpTossUp), printing the ball-on-hand fit against Anim.ServeCarry and the toss start
-- (TouchMath.serveHoldPoint), the soles after the foot plant, the foot stagger, §8 clamps, the bow and the follow-through
-- hand. Not part of the game build.

local roblox = require("@lune/roblox") :: any
local globals = getfenv()
for _, name in { "Vector3", "CFrame" } do
	globals[name] = roblox[name]
end

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local RigFK = require("../tests/RigFK")

local POSES: { [string]: PoseMath.Pose } = {}
for name, def in Config.Anim.Poses do
	POSES[name] = PoseMath.expand(def)
end
local ROOT = CFrame.new(0, RigFK.HIP_HEIGHT + 1.05, 0)
local RADIUS = Config.Ball.Diameter / 2
local CARRY = ROOT:PointToWorldSpace(
	Vector3.new(Config.Anim.ServeCarry.Right, Config.Anim.ServeCarry.Up, Config.Anim.ServeCarry.Back)
)
local TOSS = ROOT.Position + Vector3.new(0, Config.Serve.HoldUp, -Config.Serve.HoldForward)
local SOLE = 0.315 / 2

local function f(x: number): string
	return string.format("%6.3f", x)
end

local function report(name: string, ball: Vector3?, sides: { string }?)
	local pose = PoseMath.footPlant(POSES[name])
	local _, clamped = PoseMath.clampPose(pose, true)
	local rig, joints = RigFK.fk(pose, true)
	local lf, rf = rig.LeftFoot.cf.Position, rig.RightFoot.cf.Position
	local line = `{name}: soles L {f(lf.Y - SOLE)} R {f(rf.Y - SOLE)} leftAhead {f(rf.Z - lf.Z)}`
	if ball then
		for _, side in sides or { "Left" } do
			local b = PoseMetrics.ballOnHand(rig, side, ball, RADIUS) :: PoseMetrics.BallOnHand
			local d = (rig[side .. "Hand"].cf.Position - ball).Magnitude
			line ..= ` | {side} ball horiz {f(b.horizontal)} gap {f(b.gap)} handToCentre {f(d)}`
		end
	end
	if #clamped > 0 then
		line ..= ` | clamped [{table.concat(clamped, ",")}]`
	end
	print(line)
	return rig, joints
end

report("ServeHold", CARRY)
report("ServeTossRelease", TOSS)
local rig, joints = report("ServeTossUp")
local elbow, shoulder = joints.RightElbow, joints.RightShoulder
local hand = rig.RightHand.cf.Position - ROOT.Position
print(
	`  bow: elbow above shoulder {f(elbow.Y - shoulder.Y)}, right hand (root space) {f(hand.X)} {f(hand.Y)} {f(
		hand.Z
	)}`
)
report("ServePunch")
rig = report("ServeFollow")
hand = rig.RightHand.cf.Position - ROOT.Position
print(`  follow: right hand (root space) {f(hand.X)} {f(hand.Y)} {f(hand.Z)}`)
report("JumpTossRelease", TOSS, { "Left", "Right" })
report("JumpTossUp")
local m = PoseMetrics.measure((RigFK.fk(POSES.JumpTossUp)))
print(`  JumpTossUp upper arms L {f(m.Left.upperArm :: number)} R {f(m.Right.upperArm :: number)}`)
do
	local r = RigFK.fk(PoseMath.footPlant(POSES.ServeHold), true)
	local b = PoseMetrics.ballOnHand(r, "Left", CARRY, RADIUS) :: PoseMetrics.BallOnHand
	local h = r.LeftHand.cf.Position
	local rest = Vector3.new(h.X, CARRY.Y - b.gap, h.Z)
	local l = ROOT:PointToObjectSpace(rest)
	print(`  ServeCarry for a resting ball: {f(l.X)} {f(l.Y)} {f(l.Z)}`)
end
