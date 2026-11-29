--!strict
-- T-080: every touch's hitbox vs the posed body at its contact pose, so a later pose or hitbox change can't move one
-- away from the other. R15 forward kinematics (tests/RigFK) of the T062 rig every player spawns with, root upright at
-- (0, 3, 0) facing -Z (right = +X), poses from Config.Anim.Poses with the foot plant; hitboxes from TouchMath at Zone
-- multiplier 1. Part centres are tested. tools/hitbox_body prints the same numbers.
--   Receive (ReceiveContact): both forearms inside the receive box.
--   Set (SetExtend): both hands inside the set box.
--   Block (Block): both hands inside the block box.
--   Dive (DiveContact, T-106 pancake): the reach hand inside the dive box (the support arm is coming down).
--   Spike (SpikeAction) and Feint (Feint): right hand inside the spike sphere.
--   Serve (ServePunch): right hand within 0.3 of the serve sphere centre (TouchMath.serveHand).

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local RigFK = require("./RigFK")
local expect = require("./expect")

local ROOT = CFrame.new(0, 3, 0) -- the T062 rig's root (HipHeight 2 + half the 2-stud root part)
local SERVE_HAND_TOLERANCE = 0.3

local function rig(poseName: string, cocking: boolean): PoseMetrics.Rig
	local def = Config.Anim.Poses[poseName]
	assert(def, `no pose {poseName}`)
	local r = RigFK.fk(PoseMath.footPlant(PoseMath.expand(def)), cocking, "T062")
	return r
end

-- The smallest distance from the part centre to a face of the box (> 0 = inside).
local function boxMargin(box: CFrame, size: Vector3, p: Vector3): number
	local l = box:PointToObjectSpace(p)
	return math.min(size.X / 2 - math.abs(l.X), size.Y / 2 - math.abs(l.Y), size.Z / 2 - math.abs(l.Z))
end

local function expectInBox(label: string, poseName: string, box: CFrame, size: Vector3, parts: { string })
	local r = rig(poseName, false)
	for _, part in parts do
		local m = boxMargin(box, size, r[part].cf.Position)
		expect.truthy(m > 0, `{label}: {part} at {poseName} is {string.format("%.3f", -m)} outside the box`)
	end
end

return function(test)
	test("Receive: forearms inside the receive box at ReceiveContact", function()
		local box, size = TouchMath.receiveBox(ROOT, 1)
		expectInBox("Receive", "ReceiveContact", box, size, { "RightLowerArm", "LeftLowerArm" })
	end)

	test("Set: hands inside the set box at SetExtend", function()
		local box, size = TouchMath.setBox(ROOT, 1)
		expectInBox("Set", "SetExtend", box, size, { "RightHand", "LeftHand" })
	end)

	test("Block: hands inside the block box at Block", function()
		local box, size = TouchMath.blockBox(ROOT, 1)
		expectInBox("Block", "Block", box, size, { "RightHand", "LeftHand" })
	end)

	test("Dive: the reach hand inside the dive box at DiveContact", function()
		local box, size = TouchMath.diveBox(ROOT, 1)
		expectInBox("Dive", "DiveContact", box, size, { "RightHand" })
	end)

	test("Spike and Feint: right hand inside the spike sphere", function()
		local centre, radius = TouchMath.spikeHand(ROOT, 1)
		for _, poseName in { "SpikeAction", "Feint" } do
			local hand = rig(poseName, true).RightHand.cf.Position
			local d = (hand - centre).Magnitude
			expect.truthy(
				d < radius,
				`{poseName}: right hand {string.format("%.3f", d)} from the centre, radius {radius}`
			)
		end
	end)

	test("Serve: right hand within 0.3 of the serve sphere centre at ServePunch", function()
		local centre = TouchMath.serveHand(ROOT, 1)
		local hand = rig("ServePunch", true).RightHand.cf.Position
		local d = (hand - centre).Magnitude
		expect.truthy(
			d <= SERVE_HAND_TOLERANCE,
			`ServePunch right hand {hand} is {string.format("%.3f", d)} from the serve centre {centre}`
		)
	end)

	test("Serve: the floater toss falls through the serve sphere (T-080: the hand is reachable)", function()
		local g, k = BallSim.feelFor("Toss")
		local toss =
			Trajectory.new(TouchMath.serveHoldPoint(ROOT), TouchMath.floaterTossVelocity(ROOT), 0, nil, g, k)
		local centre = TouchMath.serveHand(ROOT, 1)
		local t = Trajectory.timeAtHeight(toss, centre.Y) :: number
		expect.truthy(t ~= nil, "the toss reaches the hand's height on the way down")
		expect.vecNear(
			Trajectory.positionAt(toss, t),
			centre,
			1e-3,
			"at the hand's height the ball is on the centre"
		)
	end)
end
