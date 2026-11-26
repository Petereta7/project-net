--!strict
-- T-058 offline check of the spike keys (lune run tools/spike_fit): R15 forward kinematics (tests/RigFK) of SpikeCocked
-- (charge 1 and 0.5, as the SpikeCharge hold builds it), SpikeAction and SpikeFollow, printing PoseMetrics.spikeTwist,
-- the failed T-058 checks, the §3 bow checks of the cocked arm, foot spacing and the swing's peak-speed order.
-- Not part of the game build.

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
local SPIKE = Config.Anim.OneShots.Spike
local FWD = Vector3.new(0, 0, -1)

local function fmt(x: number?): string
	return if x then string.format("%7.3f", x) else "    nil"
end

local function report(label: string, pose: PoseMath.Pose, phase: string)
	local rig, joints = RigFK.fk(pose, true)
	local t = PoseMetrics.spikeTwist(rig, joints, FWD) :: PoseMetrics.SpikeTwist
	local m = PoseMetrics.measure(rig)
	local fails = PoseMetrics.spikeFails(t, phase, m.stanceWidth)
	local spacing = PoseMath.footSpacing(pose, 0.5, 0.863, 0.9725)
	print(
		`{label}: pelvis {fmt(t.pelvisYaw)} shoulders {fmt(t.shoulderYaw)} sep {fmt(t.separation)} kneeLead {fmt(
			t.kneeLead
		)} heelBack {fmt(t.heelBack)} heelUp {fmt(t.heelUp)} head {fmt(t.headToBall)} spacing {fmt(spacing)} width {fmt(
			m.stanceWidth
		)} fails [{table.concat(fails, ",")}]`
	)
	if phase == "cocked" then
		local b = PoseMetrics.bow(rig, "Right", joints) :: PoseMetrics.Bow
		print(
			`  bow: elbowUp {fmt(b.elbowUp)} out {fmt(b.elbowOut)} back {fmt(b.elbowBack)} forearm {fmt(
				b.forearm
			)} handOut {fmt(b.handOut)} handUp {fmt(b.handUp)} handBack {fmt(b.handBack)} fails [{table.concat(
				PoseMetrics.bowFails(b),
				","
			)}]`
		)
		-- left arm towards the ball: the upper arm's direction vs straight ahead-up
		local la = -rig.LeftUpperArm.cf.UpVector
		print(`  left arm: dir ({fmt(la.X)},{fmt(la.Y)},{fmt(la.Z)})`)
	end
end

local cocked = POSES.SpikeCocked
local PoseMathAny = PoseMath :: any
local function charged(c: number): PoseMath.Pose
	if PoseMathAny.spikeChargePose then
		return PoseMathAny.spikeChargePose(POSES.Airborne, cocked, c, SPIKE.Slerp)
	end
	return PoseMath.lerpPose(POSES.Airborne, cocked, c, SPIKE.Slerp)
end
report("cocked c=1  ", charged(1), "cocked")
report("cocked c=0.5", charged(0.5), "cocked")
report("action      ", POSES.SpikeAction, "contact")
report("follow      ", POSES.SpikeFollow, "landing")

-- the swing at 60 fps (and 600 fps): the §9 chain on the joints themselves - Root yaw (pelvis), Waist yaw (trunk) and
-- the right shoulder's rotation (arc length travelled, degrees)
local keys = {
	{ t = 0, pose = cocked },
	{ t = 0.1, pose = POSES.SpikeAction },
	{ t = 0.3, pose = POSES.SpikeFollow },
}
local cockedShoulder = PoseMath.toCFrame("RightShoulder", cocked.RightShoulder)
for _, fps in { 60, 600 } do
	local series: { [string]: { number } } = { pelvis = {}, trunk = {}, shoulder = {} }
	local worst = math.huge
	local prevShoulder, arc = cockedShoulder, 0
	for f = 0, math.floor(0.3 * fps) do
		local pose = PoseMath.sampleKeys(keys, f / fps, SPIKE.Delays, SPIKE.Easing, SPIKE.Ends, SPIKE.Slerp)
		table.insert(series.pelvis, pose.Root.yaw or 0)
		table.insert(series.trunk, pose.Waist.yaw or 0)
		local cf = PoseMath.toCFrame("RightShoulder", pose.RightShoulder)
		local _, angle = prevShoulder:ToObjectSpace(cf):ToAxisAngle()
		prevShoulder = cf
		arc += math.deg(angle)
		table.insert(series.shoulder, arc)
		worst = math.min(worst, PoseMath.footSpacing(pose, 0.5, 0.863, 0.9725))
	end
	local order, peakAt = PoseMetrics.peakOrder({ "pelvis", "trunk", "shoulder" }, series, 1 / fps)
	print(
		`swing peaks @{fps}: {table.concat(order, " < ")} (pelvis {fmt(peakAt.pelvis)} trunk {fmt(
			peakAt.trunk
		)} shoulder {fmt(peakAt.shoulder)}), min foot spacing {fmt(worst)}`
	)
end
