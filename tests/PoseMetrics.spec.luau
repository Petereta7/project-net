--!strict
-- PoseMetrics (T-046): world-space measures on hand-built R15 CFrames.

local PoseMetrics = require("../src/shared/PoseMetrics")
local expect = require("./expect")

local rad = math.rad

local function part(pos: Vector3, rot: CFrame?, size: Vector3?): PoseMetrics.Part
	return { cf = CFrame.new(pos) * (rot or CFrame.new()), size = size or Vector3.new(1, 1.2, 1) }
end

-- Straight standing R15 body facing -Z (default orientation), every part unrotated.
local function standing(): PoseMetrics.Rig
	return {
		HumanoidRootPart = part(Vector3.new(0, 3, 0), nil, Vector3.new(2, 2, 1)),
		LowerTorso = part(Vector3.new(0, 2.6, 0)),
		UpperTorso = part(Vector3.new(0, 3.6, 0)),
		Head = part(Vector3.new(0, 4.8, 0)),
		LeftUpperArm = part(Vector3.new(-1.5, 3.6, 0)),
		LeftLowerArm = part(Vector3.new(-1.5, 2.5, 0)),
		RightUpperArm = part(Vector3.new(1.5, 3.6, 0)),
		RightLowerArm = part(Vector3.new(1.5, 2.5, 0)),
		LeftUpperLeg = part(Vector3.new(-0.5, 1.8, 0)),
		LeftLowerLeg = part(Vector3.new(-0.5, 0.7, 0)),
		LeftFoot = part(Vector3.new(-0.5, 0.15, 0), nil, Vector3.new(1, 0.3, 1.5)),
		RightUpperLeg = part(Vector3.new(0.5, 1.8, 0)),
		RightLowerLeg = part(Vector3.new(0.5, 0.7, 0)),
		RightFoot = part(Vector3.new(0.5, 0.15, 0), nil, Vector3.new(1, 0.3, 1.5)),
	}
end

local function with(rig: PoseMetrics.Rig, name: string, rot: CFrame): PoseMetrics.Rig
	local p = rig[name]
	rig[name] = { cf = CFrame.new(p.cf.Position) * rot, size = p.size }
	return rig
end

return function(test)
	test("straight standing body: trunk 0, knees 180, upper arms 0, elbows 180, feet level", function()
		local m = PoseMetrics.measure(standing())
		expect.near(m.trunk :: number, 0, 1e-4)
		expect.near(m.trunkYaw :: number, 0, 1e-4)
		expect.near(m.headPitch :: number, 0, 1e-4)
		expect.near(m.neckPitch :: number, 0, 1e-4)
		for _, s in { m.Left, m.Right } do
			expect.near(s.upperArm :: number, 0, 1e-4)
			expect.near(s.upperArmSagittal :: number, 0, 1e-4)
			expect.near(s.abduction :: number, 0, 1e-4)
			expect.near(s.elbow :: number, 180, 1e-4)
			expect.near(s.thigh :: number, 0, 1e-4)
			expect.near(s.knee :: number, 180, 1e-4)
			expect.near(s.footPitch :: number, 0, 1e-4)
			expect.near(s.toeOut :: number, 0, 1e-4)
			expect.near(s.kneeOverToe :: number, 0, 1e-4)
			expect.near(s.footHalfWidth :: number, 0.5, 1e-9)
		end
		expect.near(m.stanceWidth :: number, 1, 1e-4)
	end)

	test("arm raised forward 90 -> 90; straight up -> 180; back 50 -> -50", function()
		local m = PoseMetrics.measure(with(standing(), "RightUpperArm", CFrame.Angles(rad(90), 0, 0)))
		expect.near(m.Right.upperArm :: number, 90, 1e-4)
		expect.near(m.Right.upperArmSagittal :: number, 90, 1e-4)
		expect.near(m.Right.abduction :: number, 0, 1e-4)
		expect.near(m.Right.elbow :: number, 90, 1e-4, "forearm still hanging -> elbow 90")
		expect.near(m.Left.upperArm :: number, 0, 1e-4)

		m = PoseMetrics.measure(with(standing(), "LeftUpperArm", CFrame.Angles(rad(180), 0, 0)))
		expect.near(m.Left.upperArm :: number, 180, 1e-4)
		expect.near(m.Left.upperArmSagittal :: number, 180, 1e-4)

		m = PoseMetrics.measure(with(standing(), "RightUpperArm", CFrame.Angles(rad(-50), 0, 0)))
		expect.near(m.Right.upperArm :: number, -50, 1e-4)
		expect.near(m.Right.upperArmSagittal :: number, -50, 1e-4)
	end)

	test(
		"arm swung back to horizontal -> -90 (both sides of float noise); over and behind the head -> > 180",
		function()
			for _, a in { -89.9, -90, -90.1 } do
				local m = PoseMetrics.measure(with(standing(), "RightUpperArm", CFrame.Angles(rad(a), 0, 0)))
				expect.near(m.Right.upperArm :: number, a, 0.2, `back {a}`)
				expect.near(m.Right.upperArmSagittal :: number, a, 1e-3, `sagittal {a}`)
			end
			local m = PoseMetrics.measure(with(standing(), "LeftUpperArm", CFrame.Angles(rad(200), 0, 0)))
			expect.near(m.Left.upperArmSagittal :: number, 200, 1e-3)
			expect.near(m.Left.upperArm :: number, 160, 1e-3)
		end
	)

	test("arm out to the side: abduction 90 (+ outward on both sides)", function()
		local rig = with(standing(), "RightUpperArm", CFrame.Angles(0, 0, rad(90)))
		rig = with(rig, "LeftUpperArm", CFrame.Angles(0, 0, rad(-90)))
		local m = PoseMetrics.measure(rig)
		expect.near(m.Right.abduction :: number, 90, 1e-4)
		expect.near(m.Left.abduction :: number, 90, 1e-4)
		expect.near(m.Right.upperArm :: number, 90, 1e-4)
	end)

	test("45 forward lean -> trunk 45 (and -15 arched back)", function()
		local m = PoseMetrics.measure(with(standing(), "UpperTorso", CFrame.Angles(rad(-45), 0, 0)))
		expect.near(m.trunk :: number, 45, 1e-4)
		m = PoseMetrics.measure(with(standing(), "UpperTorso", CFrame.Angles(rad(15), 0, 0)))
		expect.near(m.trunk :: number, -15, 1e-4)
	end)

	test("knee built at 135 -> 135, thigh 45 forward", function()
		local rig = with(standing(), "LeftUpperLeg", CFrame.Angles(rad(45), 0, 0))
		local m = PoseMetrics.measure(rig)
		expect.near(m.Left.thigh :: number, 45, 1e-4)
		expect.near(m.Left.knee :: number, 135, 1e-4)
		expect.near(m.Right.knee :: number, 180, 1e-4)
	end)

	test("facing follows the root yaw (body turned 90 left)", function()
		local turn = CFrame.Angles(0, rad(90), 0)
		local rig = standing()
		for name, p in rig do
			rig[name] = { cf = turn * p.cf, size = p.size }
		end
		rig = with(rig, "UpperTorso", turn * CFrame.Angles(rad(-30), 0, 0))
		local m = PoseMetrics.measure(rig)
		expect.near(m.trunk :: number, 30, 1e-4)
		expect.near(m.trunkYaw :: number, 0, 1e-4)
		expect.near(m.stanceWidth :: number, 1, 1e-4)
	end)

	test("trunk yaw +25 = turned left; head up 30; toes out 20; foot pitched up 10", function()
		local rig = with(standing(), "UpperTorso", CFrame.Angles(0, rad(25), 0))
		rig = with(rig, "Head", CFrame.Angles(rad(30), 0, 0))
		rig = with(rig, "RightFoot", CFrame.Angles(0, rad(-20), 0))
		rig = with(rig, "LeftFoot", CFrame.Angles(0, rad(20), 0) * CFrame.Angles(rad(10), 0, 0))
		local m = PoseMetrics.measure(rig)
		expect.near(m.trunkYaw :: number, 25, 1e-4)
		expect.near(m.headPitch :: number, 30, 1e-4)
		expect.near(m.Right.toeOut :: number, 20, 1e-4)
		expect.near(m.Left.toeOut :: number, 20, 1e-4)
		expect.near(m.Left.footPitch :: number, 10, 1e-4)
		expect.near(m.Right.footPitch :: number, 0, 1e-4)
	end)

	test("knee over toes: knee 0.3 outward of the foot centre", function()
		local rig = standing()
		local p = rig.RightUpperLeg
		rig.RightUpperLeg = { cf = p.cf + Vector3.new(0.3, 0, 0), size = p.size }
		local m = PoseMetrics.measure(rig)
		expect.near(m.Right.kneeOverToe :: number, 0.3, 1e-4)
		p = rig.LeftUpperLeg
		rig.LeftUpperLeg = { cf = p.cf + Vector3.new(0.3, 0, 0), size = p.size }
		m = PoseMetrics.measure(rig)
		expect.near(m.Left.kneeOverToe :: number, -0.3, 1e-4, "left knee moved to +X = inward")
	end)

	test("missing parts give nil measures, no error", function()
		local m = PoseMetrics.measure({ HumanoidRootPart = part(Vector3.new(0, 3, 0)) })
		expect.equal(m.trunk, nil)
		expect.equal(m.Left.knee, nil)
		expect.equal(m.stanceWidth, nil)
		m = PoseMetrics.measure({})
		expect.equal(m.trunk, nil)
	end)

	test("delta / fits", function()
		expect.near(PoseMetrics.delta(53, 45) :: number, 8, 1e-9)
		expect.equal(PoseMetrics.delta(nil, 45), nil)
		expect.truthy(PoseMetrics.fits(53, 45, 8))
		expect.truthy(not PoseMetrics.fits(53.1, 45, 8))
		expect.truthy(not PoseMetrics.fits(nil, 45, 8))
	end)

	test("peakOrder: proximal -> distal by time of peak angular speed", function()
		local dt = 0.01
		local function ramp(center: number): { number }
			local s = {}
			for i = 0, 30 do
				local t = i * dt
				s[i + 1] = 90 / (1 + math.exp(-(t - center) / 0.01))
			end
			return s
		end
		local series = { forearm = ramp(0.16), trunk = ramp(0.05), upperArm = ramp(0.10), hand = ramp(0.2) }
		local order, peakAt =
			PoseMetrics.peakOrder({ "hand", "forearm", "upperArm", "trunk", "none" }, series, dt)
		expect.equal(table.concat(order, ","), "trunk,upperArm,forearm,hand")
		expect.near(peakAt.trunk, 0.05, 0.006)
		expect.near(peakAt.hand, 0.2, 0.006)
		expect.truthy(PoseMetrics.inOrder(order, { "trunk", "upperArm", "forearm", "hand" }))
		expect.truthy(PoseMetrics.inOrder(order, { "trunk", "hand" }))
		expect.truthy(not PoseMetrics.inOrder(order, { "hand", "trunk" }))
		expect.truthy(not PoseMetrics.inOrder(order, { "trunk", "none" }))
	end)
	test("T-055 handOnThigh: palm on the front of the thigh above the knee", function()
		local hand = Vector3.new(0.3, 0.3, 0.3)
		-- thigh pitched 60° forward (knee forward / up, front face up-forward), hip at the origin
		local tilt = CFrame.Angles(rad(60), 0, 0)
		local thighCf = tilt * CFrame.new(0, -1, 0) -- part centre 1 below the hip along the thigh
		local thigh: PoseMetrics.Part = { cf = thighCf, size = Vector3.new(1, 2, 1) }
		local function rigWith(localHand: Vector3): PoseMetrics.Rig
			return { RightUpperLeg = thigh, RightHand = { cf = thighCf * CFrame.new(localHand), size = hand } }
		end
		-- touching: 0.3 above the knee (knee at local y -1), on the front face (z -0.5) + half the hand
		local on =
			PoseMetrics.handOnThigh(rigWith(Vector3.new(0.1, -0.7, -0.65)), "Right") :: PoseMetrics.HandOnThigh
		expect.near(on.above, 0.3, 1e-6)
		expect.near(on.gap, 0, 1e-6)
		expect.truthy(on.front)
		-- 0.3 in front of the thigh: hovering
		local off =
			PoseMetrics.handOnThigh(rigWith(Vector3.new(0.1, -0.7, -0.95)), "Right") :: PoseMetrics.HandOnThigh
		expect.near(off.gap, 0.3, 1e-6)
		-- sunk 0.1 into the thigh
		local sunk =
			PoseMetrics.handOnThigh(rigWith(Vector3.new(0, -0.7, -0.55)), "Right") :: PoseMetrics.HandOnThigh
		expect.near(sunk.gap, -0.1, 1e-6)
		-- behind the thigh / off its side
		local behind =
			PoseMetrics.handOnThigh(rigWith(Vector3.new(0, -0.7, 0.65)), "Right") :: PoseMetrics.HandOnThigh
		expect.truthy(not behind.front)
		local beside =
			PoseMetrics.handOnThigh(rigWith(Vector3.new(0.9, -0.7, -0.3)), "Right") :: PoseMetrics.HandOnThigh
		expect.truthy(not beside.front)
		-- touching the side face (0.64 out, the T-055 first-fit bug) is not "on the front"
		local side =
			PoseMetrics.handOnThigh(rigWith(Vector3.new(0.64, -0.7, -0.4)), "Right") :: PoseMetrics.HandOnThigh
		expect.truthy(side.gap < 0.1)
		expect.truthy(not side.front)
		-- an exact knee position wins over the part-bottom estimate
		local kneeAt = thighCf * Vector3.new(0, -0.9, 0)
		local j =
			PoseMetrics.handOnThigh(rigWith(Vector3.new(0, -0.7, -0.65)), "Right", { RightKnee = kneeAt })
		expect.near((j :: PoseMetrics.HandOnThigh).above, 0.2, 1e-6)
		expect.equal(PoseMetrics.handOnThigh({ RightUpperLeg = thigh }, "Right"), nil)
	end)

	test("T-055 rechargeFails: hand on thigh passes, 0.3 in front fails", function()
		local good: PoseMetrics.HandOnThigh = { above = 0.3, gap = 0.02, front = true }
		local function metrics(): PoseMetrics.Metrics
			return {
				trunk = 50,
				headPitch = -60,
				Left = { elbow = 165, knee = 150 },
				Right = { elbow = 165, knee = 150 },
			}
		end
		expect.equal(#PoseMetrics.rechargeFails(metrics(), { Left = good, Right = good }), 0)
		local hover: PoseMetrics.HandOnThigh = { above = 0.3, gap = 0.3, front = true }
		expect.equal(
			table.concat(PoseMetrics.rechargeFails(metrics(), { Left = good, Right = hover }), ","),
			"R.gap"
		)
		local m = metrics()
		m.headPitch = 25 -- head up (the old pose)
		m.trunk = 40
		m.Left.elbow = 150
		local fails = PoseMetrics.rechargeFails(m, {
			Left = { above = 0.6, gap = -0.06, front = false },
			Right = good,
		})
		expect.equal(table.concat(fails, ","), "trunk,faceDown,L.elbow,L.above,L.gap,L.front")
		expect.equal(
			table.concat(PoseMetrics.rechargeFails(metrics(), { Left = good }), ","),
			"R.above,R.gap,R.front"
		)
	end)
end
