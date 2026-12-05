--!strict
-- T-056: legs apart in the air. Foot spacing across the body (PoseMath.footSpacing, default R15 leg) of every pose used
-- while airborne, the dip at every depth, and sampled jump / spike / block / feint / set timelines at 60 fps.

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local RigFK = require("./RigFK")
local expect = require("./expect")

local LEG = RigFK.leg() -- T-075: the T062 leg BodyAnimator reads from the rig (hip joints +-0.5)
local THIGH, SHIN, HIP_HALF = LEG.thigh, LEG.shin, LEG.hipHalf
local MIN_SPACING = 1.4 -- spec 2: never below this on any frame
local TOLERANCE = 0.1

local POSES: { [string]: PoseMath.Pose } = {}
for name, def in Config.Anim.Poses do
	POSES[name] = PoseMath.expand(def)
end
local SHOTS = Config.Anim.OneShots

local function spacing(pose: PoseMath.Pose): number
	return PoseMath.footSpacing(pose, HIP_HALF, THIGH, SHIN)
end

local function kneeSpacing(pose: PoseMath.Pose): number
	return PoseMath.footSpacing(pose, HIP_HALF, THIGH, 0)
end

-- Sample a one-shot from Config like BodyAnimator.sampleOneShot (full weight): "@from" / "@hold" become the given poses.
local function sampleShot(name: string, from: PoseMath.Pose, hold: PoseMath.Pose, t: number): PoseMath.Pose
	local def = SHOTS[name]
	local keys: { PoseMath.Key } = {}
	for i, k in def.Keys do
		local pose = if k.pose == "@from" then from elseif k.pose == "@hold" then hold else POSES[k.pose]
		keys[i] = { t = k.t, pose = pose, easing = k.Easing }
	end
	return PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, def.Slerp)
end

-- Every 60 fps frame of a one-shot, then `blend` s of QuadOut blend into `nextPose` (a hold switch). Returns the
-- smallest foot spacing seen and its label.
local function worstOf(steps: {
	{
		kind: string,
		name: string?,
		from: PoseMath.Pose?,
		hold: PoseMath.Pose?,
		a: PoseMath.Pose?,
		b: PoseMath.Pose?,
	}
}): (number, string)
	local worst, at = math.huge, ""
	for _, s in steps do
		if s.kind == "shot" then
			local name = s.name :: string
			local duration = SHOTS[name].Keys[#SHOTS[name].Keys].t
			for f = 0, math.ceil(duration * 60) do
				local pose = sampleShot(name, s.from :: PoseMath.Pose, s.hold :: PoseMath.Pose, f / 60)
				local d = spacing(pose)
				if d < worst then
					worst, at = d, `{name} frame {f}`
				end
			end
		else
			for f = 0, 20 do
				local pose = PoseMath.lerpPose(
					s.a :: PoseMath.Pose,
					s.b :: PoseMath.Pose,
					PoseMath.ease("QuadOut", f / 20)
				)
				local d = spacing(pose)
				if d < worst then
					worst, at = d, `{s.name} {f}/20`
				end
			end
		end
	end
	return worst, at
end

return function(test)
	test("T-056 footSpacing of every airborne pose is on its target +-0.1", function()
		local targets = {
			Takeoff = 1.5,
			BlockTakeoff = 1.5,
			Airborne = 1.6,
			SpikeCocked = 1.7,
			SpikeAction = 1.7,
			SpikeFollow = 1.7,
			Feint = 1.7,
			Block = 1.7,
			SetExtend = 1.7,
			SetFollow = 1.7,
			BackSetExtend = 1.7,
			SetReady = 1.6,
		}
		for name, target in targets do
			expect.near(spacing(POSES[name]), target, TOLERANCE, name)
		end
		for _, name in { "Landing", "BlockLanding" } do
			expect.truthy(spacing(POSES[name]) >= 1.6, `{name} spacing {spacing(POSES[name])} < 1.6`)
		end
	end)

	test("T-056 no leg intersection: feet >= 1.3 and knees >= 1.2 apart in every airborne pose", function()
		for _, name in
			{
				"Takeoff",
				"BlockTakeoff",
				"Airborne",
				"SpikeCocked",
				"SpikeAction",
				"SpikeFollow",
				"Feint",
				"Block",
			}
		do
			local pose = POSES[name]
			expect.truthy(spacing(pose) - 1 >= 0.3, `{name} feet {spacing(pose)}`)
			expect.truthy(kneeSpacing(pose) - 1 >= 0.2, `{name} knees {kneeSpacing(pose)}`)
		end
	end)

	test("T-056 hip roll / yaw of the airborne poses inside §8", function()
		local limit = PoseMath.Limits.RightHip
		for _, name in
			{
				"Dip",
				"Takeoff",
				"BlockTakeoff",
				"Airborne",
				"SpikeCocked",
				"SpikeAction",
				"SpikeFollow",
				"Feint",
				"Block",
			}
		do
			for _, side in { "LeftHip", "RightHip" } do
				local hip = POSES[name][side] or {}
				local roll, yaw = hip.roll or 0, hip.yaw or 0
				expect.truthy(roll >= limit.roll.min and roll <= limit.roll.max, `{name}.{side} roll {roll}`)
				expect.truthy(yaw >= limit.yaw.min and yaw <= limit.yaw.max, `{name}.{side} yaw {yaw}`)
			end
		end
	end)

	test("T-056 dipPose keeps the hip roll / yaw at every depth, scales the rest", function()
		local dip = POSES.Dip
		local min = Config.Anim.DipMinScale
		local shallow = PoseMath.dipPose(dip, min)
		expect.near(shallow.LeftHip.roll :: number, dip.LeftHip.roll :: number, 1e-9)
		expect.near(shallow.RightHip.yaw :: number, dip.RightHip.yaw :: number, 1e-9)
		expect.near(shallow.LeftHip.pitch :: number, (dip.LeftHip.pitch :: number) * min, 1e-9)
		expect.near(shallow.LeftKnee.pitch :: number, (dip.LeftKnee.pitch :: number) * min, 1e-9)
		for i = 0, 10 do
			local depth = min + (1 - min) * i / 10
			local pose = PoseMath.dipPose(dip, depth)
			expect.truthy(spacing(pose) >= 1.5, `dip depth {depth}: {spacing(pose)}`)
			local approach = PoseMath.addRaw(pose, POSES.Approach)
			expect.truthy(spacing(approach) >= 1.5, `approach dip depth {depth}: {spacing(approach)}`)
		end
		-- no hip roll in the dip def -> plain scale
		local plain = PoseMath.dipPose({ LeftHip = { pitch = 100 } }, 0.5)
		expect.near(plain.LeftHip.pitch :: number, 50, 1e-9)
		expect.equal(plain.LeftHip.roll, nil)
	end)

	test("T-056 sampled jump timelines (60 fps) never bring the feet closer than 1.4", function()
		local dip = PoseMath.dipPose(POSES.Dip, 1)
		local approachDip = PoseMath.addRaw(dip, POSES.Approach)
		local cocked = POSES.SpikeCocked
		local spikeSlerp = SHOTS.Spike.Slerp
		local paths = {
			jump = {
				{ kind = "blend", name = "Ready->Dip", a = POSES.Ready, b = dip },
				{ kind = "shot", name = "Takeoff", from = dip, hold = POSES.Airborne },
				{ kind = "shot", name = "Landing", from = POSES.Airborne, hold = POSES.Ready },
			},
			spike = {
				{ kind = "shot", name = "ApproachTakeoff", from = approachDip, hold = POSES.Airborne },
				{ kind = "blend", name = "Airborne->SpikeCocked", a = POSES.Airborne, b = cocked },
				-- T-058: LMB held from the ground: the take-off hands over to the cocked pelvis + legs (spikeChargePose)
				{ kind = "shot", name = "ApproachTakeoff", from = approachDip, hold = cocked },
				{ kind = "shot", name = "Spike", from = cocked, hold = POSES.Airborne },
				{ kind = "shot", name = "Landing", from = POSES.Airborne, hold = POSES.Ready },
			},
			feint = {
				{ kind = "shot", name = "Feint", from = cocked, hold = POSES.Airborne },
			},
			block = {
				{ kind = "blend", name = "BlockReady->Dip", a = POSES.BlockReady, b = dip },
				{ kind = "shot", name = "BlockTakeoff", from = dip, hold = POSES.Block },
				{ kind = "shot", name = "BlockLanding", from = POSES.Block, hold = POSES.BlockReady },
			},
			set = {
				{ kind = "blend", name = "Airborne->SetReady", a = POSES.Airborne, b = POSES.SetReady },
				{ kind = "shot", name = "Set", from = POSES.SetReady, hold = POSES.Airborne },
				{ kind = "shot", name = "BackSet", from = POSES.SetReady, hold = POSES.Airborne },
			},
		}
		-- the spike charge blend uses the hitting shoulder slerp; legs are plain lerps, so lerpPose is enough here
		expect.truthy(
			spikeSlerp == nil or spikeSlerp.LeftHip == nil,
			"hip slerp in the spike changes this test"
		)
		for name, steps in paths do
			local worst, at = worstOf(steps :: any)
			expect.truthy(worst >= MIN_SPACING, `{name}: {worst} at {at}`)
		end
		-- every SpikeCharge level in between
		for i = 0, 10 do
			local pose = PoseMath.lerpPose(POSES.Airborne, cocked, i / 10)
			expect.truthy(spacing(pose) >= MIN_SPACING, `spike charge {i / 10}: {spacing(pose)}`)
		end
	end)
end
