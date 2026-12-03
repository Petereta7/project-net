--!strict
-- T-058 offline check of the spike keys (lune run tools/spike_fit): R15 forward kinematics (tests/RigFK) of SpikeCocked
-- (charge 1 and 0.5, as the SpikeCharge hold builds it), SpikeAction and SpikeFollow, printing PoseMetrics.spikeTwist,
-- the failed T-058 checks, the §3 bow checks of the cocked arm, foot spacing and the swing's peak-speed order.
-- Not part of the game build.

local Loader = require("../tests/Loader")
if Loader.boot() then
	return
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
local LEG = RigFK.leg()

local function fmt(x: number?): string
	return if x then string.format("%7.3f", x) else "    nil"
end

local function report(label: string, pose: PoseMath.Pose, phase: string)
	local rig, joints = RigFK.fk(pose, true)
	local t = PoseMetrics.spikeTwist(rig, joints, FWD) :: PoseMetrics.SpikeTwist
	local m = PoseMetrics.measure(rig)
	local fails = PoseMetrics.spikeFails(t, phase, m.stanceWidth)
	local spacing = PoseMath.footSpacing(pose, LEG.hipHalf, LEG.thigh, LEG.shin)
	print(
		`{label}: pelvis {fmt(t.pelvisYaw)} shoulders {fmt(t.shoulderYaw)} sep {fmt(t.separation)} kneeLead {fmt(
			t.kneeLead
		)} heelBack {fmt(t.heelBack)} heelUp {fmt(t.heelUp)} head {fmt(t.headToBall)} spacing {fmt(spacing)} width {fmt(
			m.stanceWidth
		)} fails [{table.concat(fails, ",")}]`
	)
	for _, side in { "Left", "Right" } do
		local leg = (t :: any)[side]
		print(
			`  {side} leg: heelBehindHip {fmt(leg.heelBehindHip)} heelAboveKnee {fmt(leg.heelAboveKnee)} footBelowHip {fmt(
				leg.footBelowHip
			)} kneeIncluded {fmt(leg.kneeIncluded)}`
		)
	end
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
report("cocked c=0.65", charged(0.65), "cocked") -- T-078: the wind-up at SpikeCockBlend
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
		worst = math.min(worst, PoseMath.footSpacing(pose, LEG.hipHalf, LEG.thigh, LEG.shin))
	end
	local order, peakAt = PoseMetrics.peakOrder({ "pelvis", "trunk", "shoulder" }, series, 1 / fps)
	print(
		`swing peaks @{fps}: {table.concat(order, " < ")} (pelvis {fmt(peakAt.pelvis)} trunk {fmt(
			peakAt.trunk
		)} shoulder {fmt(peakAt.shoulder)}), min foot spacing {fmt(worst)}`
	)
end

-- T-071 scrunch: the Spike one-shot from the cocked pose (charge 1) on the live T062 rig, every 1/60 s: hips / knees,
-- the left hip's speed, the tuck metrics (PoseMetrics.scrunch) and the worst left / right leg overlap.
local function shotKeys(k: number): { PoseMath.Key }
	local out: { PoseMath.Key } = {}
	for i, key in
		PoseMath.activeKeys(SPIKE.Keys, SPIKE.Exaggerate, function()
			return k
		end)
	do
		local pose = if key.pose == "@from"
			then charged(1)
			elseif key.pose == "@hold" then POSES.Airborne
			else POSES[key.pose]
		local scaled = SPIKE.Exaggerate and SPIKE.Exaggerate[key.pose]
		if scaled then
			pose = PoseMath.exaggerate(POSES[scaled.from], pose, k)
		end
		out[i] = { t = key.t, pose = pose }
	end
	return out
end
local scrunchKeys = shotKeys(Config.Anim.SpikeScrunch)
local prevHip: number? = nil
for f = 0, math.ceil(SPIKE.Duration * 60) do
	local t = f / 60
	local pose = PoseMath.sampleKeys(scrunchKeys, t, SPIKE.Delays, SPIKE.Easing, SPIKE.Ends, SPIKE.Slerp)
	local rig, joints = RigFK.fk(pose, true, "T062")
	local sc = PoseMetrics.scrunch(rig, joints)
	local overlap, pair = PoseMetrics.legOverlap(rig)
	local _, clamped = PoseMath.clampPose(pose, true)
	local hip = pose.LeftHip.pitch or 0
	local speed = if prevHip then (hip - prevHip) * 60 else 0
	prevHip = hip
	print(
		string.format(
			"scrunch t %.3f hips L %6.1f R %6.1f knees L %6.1f R %6.1f | L hip %5.0f deg/s | trunk %5.1f thigh-trunk %5.1f knee %5.1f foot-hip %5.2f | overlap %6.3f %s",
			t,
			hip,
			pose.RightHip.pitch or 0,
			pose.LeftKnee.pitch or 0,
			pose.RightKnee.pitch or 0,
			speed,
			sc.trunk,
			sc.Left.thighToTrunk,
			sc.Left.kneeIncluded,
			math.min(sc.Left.footAboveHip, sc.Right.footAboveHip),
			overlap,
			pair
		) .. (if #clamped > 0 then " CLAMPED " .. table.concat(clamped, ",") else "")
	)
end
