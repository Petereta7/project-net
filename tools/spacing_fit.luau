--!strict
-- T-056 offline check (lune run tools/spacing_fit): foot spacing across the body (PoseMath.footSpacing, the T062 leg
-- from tests/RigFK) of every pose used in the air, plus the hip roll that would hit a given spacing with the pose's
-- other values kept.
-- Not part of the game build.

local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end

local Config = require("../src/shared/Config")
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local RigFK = require("../tests/RigFK")

-- T-075: the T062 rig every player spawns with (tests/RigFK; was a private copy of the pre-T-062 classic rig).
local LEG = RigFK.leg()
local THIGH, SHIN, HIP_HALF = LEG.thigh, LEG.shin, LEG.hipHalf

local function measure(pose: PoseMath.Pose, plant: boolean): PoseMetrics.Metrics
	return PoseMetrics.measure((RigFK.fk(if plant then PoseMath.footPlant(pose) else pose)))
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
