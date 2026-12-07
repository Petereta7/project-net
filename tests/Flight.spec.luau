--!strict
-- T-076 §7–§9: the airborne body never freezes. PoseMath.flightPose (velocity-driven rise / apex hang / fall hold),
-- PoseMath.flightDrift (secondary motion on everything in the air), and the §9 metric over whole sampled flights
-- (tests/FlightSim: a plain jump, a spike, a feint, a set in the air and a block, take-off to touchdown at 60 fps).

local Config = require("../src/shared/Config") :: any
local JumpMath = require("../src/shared/JumpMath")
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local FlightSim = require("./FlightSim")
local RigFK = require("./RigFK")
local expect = require("./expect")

local POSES = FlightSim.POSES
local FLIGHT: PoseMath.FlightPoses =
	{ rise = POSES.FlightRise, hang = POSES.Airborne, fall = POSES.FlightFall }
local FULL = Config.Anim.Flight.FullVy
local LEG = RigFK.leg() -- T-075: the T062 leg BodyAnimator reads from the rig (hip joints +-0.5)
local THIGH, SHIN, HIP_HALF = LEG.thigh, LEG.shin, LEG.hipHalf

local function pitch(pose: PoseMath.Pose, joint: string): number
	local jp = pose[joint]
	return if jp then jp.pitch or 0 else 0
end

local function params(): PoseMath.FlightDriftParams
	local f = Config.Anim.Flight
	return { Amp = f.Amp, Rate = f.Rate, HingeRate = f.HingeRate, HingeMax = f.HingeMax }
end

return function(test)
	test(
		"T-076 flightPose: hang at vy 0, rise at +FullVy, fall at -FullVy, clamped beyond, linear between",
		function()
			for _, joint in { "Neck", "LeftShoulder", "LeftElbow", "LeftHip", "LeftKnee" } do
				expect.near(
					pitch(PoseMath.flightPose(FLIGHT, 0, FULL), joint),
					pitch(POSES.Airborne, joint),
					1e-9,
					joint
				)
				expect.near(
					pitch(PoseMath.flightPose(FLIGHT, FULL, FULL), joint),
					pitch(POSES.FlightRise, joint),
					1e-9,
					joint
				)
				expect.near(
					pitch(PoseMath.flightPose(FLIGHT, -FULL, FULL), joint),
					pitch(POSES.FlightFall, joint),
					1e-9,
					joint
				)
				expect.near(
					pitch(PoseMath.flightPose(FLIGHT, 3 * FULL, FULL), joint),
					pitch(POSES.FlightRise, joint),
					1e-9,
					`{joint} clamp`
				)
				local mid = pitch(PoseMath.flightPose(FLIGHT, -FULL / 2, FULL), joint)
				expect.near(
					mid,
					(pitch(POSES.Airborne, joint) + pitch(POSES.FlightFall, joint)) / 2,
					1e-9,
					`{joint} linear`
				)
				-- continuous through the apex
				local up = pitch(PoseMath.flightPose(FLIGHT, 1e-6, FULL), joint)
				local down = pitch(PoseMath.flightPose(FLIGHT, -1e-6, FULL), joint)
				expect.near(up, down, 1e-3, `{joint} apex`)
			end
			-- knees bend and the legs reach forward through the whole flight (rise -> hang -> fall)
			expect.truthy(
				pitch(POSES.FlightRise, "LeftKnee") > pitch(POSES.Airborne, "LeftKnee"),
				"knees: rise straighter"
			)
			expect.truthy(
				pitch(POSES.Airborne, "LeftKnee") > pitch(POSES.FlightFall, "LeftKnee"),
				"knees: fall bent"
			)
			expect.truthy(
				pitch(POSES.FlightRise, "LeftHip") < pitch(POSES.FlightFall, "LeftHip"),
				"hips flex in the fall"
			)
		end
	)

	test("T-076 FullVy covers the fastest launch (the rise blend never clamps into a static pose)", function()
		local g, j = 196.2, Config.Jump
		-- T-241: the running jump's own float
		local w = JumpMath.windowFromTime(j.FloatTime, g, j.RunFloatGravityCut)
		local v = math.sqrt(2 * g * JumpMath.launchHeight(j.RunMaxHeight, g, w, j.RunFloatGravityCut))
		expect.truthy(FULL >= v, `FullVy {FULL} < running full launch {v}`)
		expect.truthy(
			FULL <= v + 5,
			`FullVy {FULL} far above the running full launch {v} (tap jumps barely rise)`
		)
	end)

	test("T-076 flight poses: feet >= 1.4 apart, §8, no leg overlap, at every vy", function()
		for vy = -FULL, FULL, FULL / 8 do
			local pose = PoseMath.flightPose(FLIGHT, vy, FULL)
			local spacing = PoseMath.footSpacing(pose, HIP_HALF, THIGH, SHIN)
			expect.truthy(spacing >= 1.4, `vy {vy}: feet {spacing}`)
			local _, clamped = PoseMath.clampPose(pose)
			expect.equal(#clamped, 0, `vy {vy}: §8 clamped {table.concat(clamped, ", ")}`)
			local depth, pair = PoseMetrics.legOverlap(RigFK.fk(pose, true, "T062"))
			expect.truthy(depth <= 0, `vy {vy}: {pair} overlap {depth}`)
		end
	end)

	test(
		"T-076 flightDrift: circles at a constant speed, hinges flex steadily to the cap, off at weight 0",
		function()
			local p = params()
			expect.equal(next(PoseMath.flightDrift(0.3, 0, 0, 0, p)), nil, "weight 0: empty")
			local dt = 1 / 600
			for _, joint in { "Root", "Waist", "Neck", "LeftShoulder", "RightWrist", "LeftHip" } do
				local lo, hi = math.huge, 0
				for f = 0, 600 do
					local a = PoseMath.flightDrift(f * dt, 0.37, 1, 1, p)[joint]
					local b = PoseMath.flightDrift((f + 1) * dt, 0.37, 1, 1, p)[joint]
					local ca, cb = PoseMath.toCFrame(joint, a), PoseMath.toCFrame(joint, b)
					local _, angle = (ca.Rotation:Inverse() * cb.Rotation):ToAxisAngle()
					local speed = math.deg(math.abs(angle)) / dt
					lo, hi = math.min(lo, speed), math.max(hi, speed)
				end
				expect.truthy(lo >= 5, `{joint}: drift slowest {lo} deg/s`)
				expect.truthy(hi <= lo * 1.1, `{joint}: drift speed varies {lo} .. {hi}`)
			end
			-- every angle stays within the spec's +-1-2 degrees (x the joint's scale)
			for f = 0, 60 do
				for joint, jp in PoseMath.flightDrift(f / 60, 0, 1, 0, p) do
					for _, axis in { "pitch", "yaw", "roll" } do
						local v = (jp :: any)[axis] or 0
						expect.truthy(math.abs(v) <= 1.5 * p.Amp + 1e-9, `{joint}.{axis} {v}`)
					end
				end
			end
			local flex = function(t: number): number
				return pitch(PoseMath.flightDrift(t, 0, 1, 1, p), "LeftKnee")
			end
			expect.near(flex(0), 0, 1e-9, "knee flex starts at 0")
			expect.near(flex(0.5), -p.HingeRate * 0.5, 1e-9, "knee flex rate")
			expect.near(flex(10), -p.HingeMax, 1e-9, "knee flex cap")
			expect.near(
				pitch(PoseMath.flightDrift(0.5, 0, 1, 1, p), "RightElbow"),
				p.HingeRate * 0.5,
				1e-9,
				"elbows soften"
			)
			expect.near(
				pitch(PoseMath.flightDrift(0.5, 0, 1, 0.5, p), "RightElbow"),
				p.HingeRate * 0.25,
				1e-9,
				"hinge fade"
			)
		end
	)

	test(
		"T-076 §9 every flight: no joint still for 2+ frames, hold frames change speed <= 600 deg/s",
		function()
			for _, scn in FlightSim.scenarios() do
				local frames = FlightSim.run(scn)
				expect.truthy(#frames > 30, `{scn.name}: {#frames} frames`)
				local rep = FlightSim.report(frames)
				for _, joint in FlightSim.JOINTS do
					expect.truthy(
						(rep.stillRun[joint] or 0) <= 1,
						`{scn.name}: {joint} still {rep.stillRun[joint]} frames at {rep.stillAt[joint]}`
					)
					expect.truthy(
						(rep.holdJump[joint] or 0) <= FlightSim.MAX_JUMP,
						`{scn.name}: {joint} speed jump {rep.holdJump[joint]} at {rep.holdJumpAt[joint]} (flight hold)`
					)
				end
			end
		end
	)

	-- T-079 class F: the same flights at 30 and 144 fps. A joint is "still" below STILL_SPEED deg/s (a speed, so the
	-- per-frame angle threshold scales with dt); the longest still run must stay under 0.033 s (2 frames at 60), i.e.
	-- at most 1 frame at 30 fps and 4 frames at 144 fps.
	test("T-079 §9 every flight at 30 / 144 fps: no joint still for 0.033 s or longer", function()
		for _, fps in { 30, 144 } do
			FlightSim.FPS = fps
			local maxRun = math.max(1, math.ceil(0.033 * fps) - 1)
			for _, scn in FlightSim.scenarios() do
				local rep = FlightSim.report(FlightSim.run(scn))
				for _, joint in FlightSim.JOINTS do
					local run = rep.stillRun[joint] or 0
					if run > maxRun then
						FlightSim.FPS = 60
						error(
							`{fps} fps {scn.name}: {joint} still {run} frames at {rep.stillAt[joint]} (max {maxRun})`
						)
					end
				end
			end
		end
		FlightSim.FPS = 60
	end)

	test(
		"T-076 §7 one-shots end into the flight blend: no speed step (<= 600 deg/s) when a shot hands over",
		function()
			local dt = 1 / FlightSim.FPS
			local function speed(frames: { FlightSim.Frame }, i: number, joint: string): number
				local ca = PoseMath.toCFrame(joint, frames[i - 1].pose[joint] or {})
				local cb = PoseMath.toCFrame(joint, frames[i].pose[joint] or {})
				local _, angle = (ca.Rotation:Inverse() * cb.Rotation):ToAxisAngle()
				return math.deg(math.abs(angle)) / dt
			end
			local handovers = 0
			for _, scn in FlightSim.scenarios() do
				local frames = FlightSim.run(scn)
				for i = 3, #frames do
					if frames[i - 1].shot ~= nil and frames[i].shot == nil then
						handovers += 1
						for _, joint in FlightSim.JOINTS do
							local step = math.abs(speed(frames, i, joint) - speed(frames, i - 1, joint))
							expect.truthy(
								step <= FlightSim.MAX_JUMP,
								`{scn.name}: {joint} speed steps {step} deg/s as {frames[i - 1].shot} ends`
							)
						end
					end
				end
			end
			expect.truthy(handovers >= 6, `only {handovers} one-shot hand-overs in the air`)
		end
	)
end
