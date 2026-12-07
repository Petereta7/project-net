--!strict
-- T-070: serve body animations. World-space checks on the R15 forward kinematics (tests/RigFK) of the serve keys: the
-- held ball on the left palm (Anim.ServeCarry), the toss release hand at the toss start (TouchMath.serveHoldPoint), the
-- trunk turn and the §9 chain of the floater punch, §8 limits, soles on the floor, and the one-shot hand-offs.

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local TouchMath = require("../src/shared/TouchMath")
local TuneList = require("../src/shared/TuneList")
local RigFK = require("./RigFK")
local expect = require("./expect")

local POSES: { [string]: PoseMath.Pose } = {}
for name, def in Config.Anim.Poses do
	POSES[name] = PoseMath.expand(def)
end
local SHOTS = Config.Anim.OneShots
local ROOT = RigFK.rootCFrame() -- RigFK's root: upright at the origin, facing -Z
local RADIUS = Config.Ball.Diameter / 2
local SOLE = RigFK.size("LeftFoot").Y / 2 -- RigFK foot half height
local SERVE_POSES = {
	"ServeHold",
	"ServeTossRelease",
	"ServeTossUp",
	"ServePunch",
	"ServeStop",
	"JumpTossRelease",
	"JumpTossUp",
}

-- A one-shot from Config sampled like BodyAnimator.sampleOneShot at full weight ("@from" / "@hold" given).
local function sampleShot(name: string, from: PoseMath.Pose, hold: PoseMath.Pose, t: number): PoseMath.Pose
	local def = SHOTS[name]
	local keys: { PoseMath.Key } = {}
	for i, k in def.Keys do
		keys[i] = {
			t = k.t,
			pose = if k.pose == "@from" then from elseif k.pose == "@hold" then hold else POSES[k.pose],
		}
	end
	return PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, def.Slerp)
end

-- As BodyAnimator writes a grounded serve pose: feet planted, §8 clamp with the serve cocking exception.
local function fk(pose: PoseMath.Pose): (PoseMetrics.Rig, { [string]: Vector3 })
	return RigFK.fk(PoseMath.footPlant(pose), true)
end

local function local_(p: Vector3): Vector3
	return ROOT:PointToObjectSpace(p)
end

local function tossStart(): Vector3
	return TouchMath.serveHoldPoint(ROOT)
end

local function maxJointDiff(a: PoseMath.Pose, b: PoseMath.Pose): number
	local worst = 0
	for _, name in PoseMath.Joints do
		local ca = PoseMath.toCFrame(name, a[name] or {})
		local cb = PoseMath.toCFrame(name, b[name] or {})
		local _, angle = ca:ToObjectSpace(cb):ToAxisAngle()
		worst = math.max(worst, math.deg(math.abs(angle)))
	end
	return worst
end

return function(test)
	test(
		"ServeHold: the held ball rests on the left palm (Anim.ServeCarry), left foot ahead, soles on the floor",
		function()
			local rig = fk(POSES.ServeHold)
			local carry = TouchMath.serveCarryPoint(ROOT)
			local b = PoseMetrics.ballOnHand(rig, "Left", carry, RADIUS) :: PoseMetrics.BallOnHand
			expect.truthy(b.horizontal <= 0.3, `ball {b.horizontal} off the palm sideways`)
			expect.truthy(math.abs(b.gap) <= 0.3, `ball {b.gap} above / into the palm`)
			-- chest height, in front of the body
			local c = local_(carry)
			expect.truthy(
				c.Y > 0.3 and c.Y < 1.1 and c.Z < -0.6,
				`carry ({c.X}, {c.Y}, {c.Z}) at the chest, in front`
			)
			-- left forearm bent ~90 (elbow included angle 80..100), right arm hanging (upper arm < 20 from vertical)
			local m = PoseMetrics.measure(rig)
			expect.truthy(math.abs((m.Left.elbow :: number) - 90) <= 15, `left elbow {m.Left.elbow}`)
			expect.truthy((m.Right.upperArm :: number) < 20, `right arm relaxed {m.Right.upperArm}`)
			local lf, rf = rig.LeftFoot.cf.Position, rig.RightFoot.cf.Position
			expect.truthy(rf.Z - lf.Z > 0.3, `left foot ahead by {rf.Z - lf.Z}`)
		end
	)

	test("TouchMath.serveCarryPoint: Anim.ServeCarry in the root's space", function()
		local root = CFrame.lookAt(Vector3.new(-48, 4.65, 0), Vector3.new(-47, 4.65, 0)) -- facing +X: right = +Z
		local s = Config.Anim.ServeCarry
		expect.vecNear(
			TouchMath.serveCarryPoint(root),
			Vector3.new(-48 - s.Back, 4.65 + s.Up, s.Right),
			1e-6,
			"carry = root + right x X + up x Y + back x Z"
		)
	end)

	test(
		"every grounded serve pose: soles within 0.05 of the floor after the foot plant, nothing outside §8",
		function()
			for _, name in SERVE_POSES do
				local pose = PoseMath.footPlant(POSES[name])
				local _, clamped = PoseMath.clampPose(pose, true)
				expect.equal(#clamped, 0, `{name} clamped: {table.concat(clamped, ",")}`)
				local rig = RigFK.fk(pose, true)
				for _, side in { "Left", "Right" } do
					local sole = rig[side .. "Foot"].cf.Position.Y - SOLE
					expect.truthy(math.abs(sole) <= 0.05, `{name} {side} sole {sole}`)
				end
			end
		end
	)

	test("floater toss: at the release key the left hand is under the toss start (within 0.5)", function()
		local release = Config.Anim.ServeTossRelease.ServeToss
		local pose = sampleShot("ServeToss", POSES.ServeHold, POSES.ServeHold, release)
		local b = PoseMetrics.ballOnHand(fk(pose), "Left", tossStart(), RADIUS) :: PoseMetrics.BallOnHand
		expect.truthy(b.horizontal <= 0.5, `toss start {b.horizontal} off the hand sideways`)
		expect.truthy(math.abs(b.gap) <= 0.5, `toss start gap {b.gap}`)
		-- the tossing arm is at the ServeTossRelease key itself (the trunk and the right arm start later, §9 delays)
		for _, joint in { "LeftShoulder", "LeftElbow", "LeftWrist" } do
			local a = PoseMath.toCFrame(joint, pose[joint] or {})
			local _, angle = a:ToObjectSpace(PoseMath.toCFrame(joint, POSES.ServeTossRelease[joint] or {}))
				:ToAxisAngle()
			expect.truthy(math.deg(math.abs(angle)) < 1, `{joint} at the release key`)
		end
	end)

	test(
		"jump-serve toss: both hands under the toss start at the release key, then the right arm up ~150",
		function()
			local release = Config.Anim.ServeTossRelease.JumpServeToss
			local pose = sampleShot("JumpServeToss", POSES.ServeHold, POSES.ServeHold, release)
			local rig = fk(pose)
			for _, side in { "Left", "Right" } do
				local b = PoseMetrics.ballOnHand(rig, side, tossStart(), RADIUS) :: PoseMetrics.BallOnHand
				expect.truthy(
					b.horizontal <= 0.5 and math.abs(b.gap) <= 0.5,
					`{side}: {b.horizontal} / {b.gap}`
				)
			end
			-- T-211 part C (attack_serve.md J2): the right arm follows the ball up, the left drops (was both ~150)
			local m = PoseMetrics.measure((fk(POSES.JumpTossUp)))
			local a = m.Right.upperArm :: number
			expect.truthy(math.abs(a - 150) <= 10, `Right upper arm {a}`)
			expect.truthy((m.Left.upperArm :: number) <= 60, `Left upper arm {m.Left.upperArm} dropped`)
		end
	)

	test(
		"toss up: left arm straight up, smaller bow (elbow high, hand beside the head), weight back, pelvis -15 / shoulders -30",
		function()
			local rig, joints = fk(POSES.ServeTossUp)
			local m = PoseMetrics.measure(rig)
			expect.truthy((m.Left.upperArm :: number) > 150, `left arm up {m.Left.upperArm}`)
			expect.truthy((m.Left.elbow :: number) > 165, `left arm straight {m.Left.elbow}`)
			expect.truthy(
				joints.RightElbow.Y > joints.RightShoulder.Y + 0.3,
				"right elbow above the shoulder"
			)
			local hand = local_(rig.RightHand.cf.Position)
			local head = local_(rig.Head.cf.Position)
			expect.truthy(math.abs(hand.Y - head.Y) <= 0.4, `right hand {hand.Y} at head height {head.Y}`)
			expect.truthy(math.abs(hand.Z - head.Z) <= 0.8 and hand.X > 0.3, "right hand beside the head")
			local t = PoseMetrics.spikeTwist(rig, joints, Vector3.new(0, 0, -1)) :: PoseMetrics.SpikeTwist
			expect.near(t.pelvisYaw, -15, 1, "pelvis")
			expect.near(t.shoulderYaw, -30, 1, "shoulders")
			local rootJ = POSES.ServeTossUp.Root :: PoseMath.JointPose
			expect.truthy((rootJ.offset :: Vector3).Z > 0, "weight shifted back")
		end
	)

	test(
		"punch: pelvis +10 / shoulders +15, weight forward, flat wrist; the finish stays high and long toward the target",
		function()
			local rig, joints = fk(POSES.ServePunch)
			local t = PoseMetrics.spikeTwist(rig, joints, Vector3.new(0, 0, -1)) :: PoseMetrics.SpikeTwist
			expect.near(t.pelvisYaw, 10, 1, "pelvis")
			expect.near(t.shoulderYaw, 15, 1, "shoulders")
			expect.truthy(
				((POSES.ServePunch.Root :: PoseMath.JointPose).offset :: Vector3).Z < 0,
				"onto the left foot"
			)
			-- no snap: the punch's wrist flat, the finish's wrist held back (T-211: -10, the palm to the target)
			expect.equal(
				(POSES.ServePunch.RightWrist :: PoseMath.JointPose).pitch or 0,
				0,
				"ServePunch: no wrist snap"
			)
			expect.truthy(
				((POSES.ServeStop.RightWrist :: PoseMath.JointPose).pitch or 0) <= 0,
				"ServeStop: no wrist snap"
			)
			local m = PoseMetrics.measure(rig)
			expect.truthy((m.Right.upperArm :: number) > 150, `punch reaches up {m.Right.upperArm}`)
			-- T-211 part C (attack_serve.md V7): the hand stays high and long toward the target (was ServeFollow's fold
			-- to the chest, hand 0.2 off the centre line at 1.2 below the root top)
			local stopRig, stopJ = fk(POSES.ServeStop)
			local hand = stopRig.RightHand.cf.Position
			local ahead = stopJ.RightShoulder.Z - hand.Z
			expect.truthy(ahead >= 1.2, `finish hand {ahead} ahead of the shoulder (>= 1.2)`)
			expect.truthy(hand.Y >= stopJ.RightShoulder.Y - 0.6, `finish hand {hand.Y} near shoulder height`)
			expect.truthy(local_(hand).X > 0.6, "finish hand on the hitting side, not across the chest")
			local sm = PoseMetrics.measure(stopRig)
			expect.truthy((sm.Right.elbow :: number) >= 160, `finish arm straight {sm.Right.elbow}`)
		end
	)

	test("punch §9 chain: pelvis peak before the shoulders' before the right shoulder's", function()
		local fps = 480
		local series: { [string]: { number } } = { pelvis = {}, shoulders = {}, arm = {} }
		local prev = PoseMath.toCFrame("RightShoulder", POSES.ServeTossUp.RightShoulder)
		local arc = 0
		for f = 0, math.floor(0.12 * fps) do
			local pose = sampleShot("Serve", POSES.ServeTossUp, POSES.ServeHold, f / fps)
			local root = (pose.Root :: PoseMath.JointPose).yaw or 0
			table.insert(series.pelvis, root)
			table.insert(series.shoulders, root + ((pose.Waist :: PoseMath.JointPose).yaw or 0))
			local cf = PoseMath.toCFrame("RightShoulder", pose.RightShoulder)
			local _, angle = prev:ToObjectSpace(cf):ToAxisAngle()
			prev = cf
			arc += math.deg(math.abs(angle))
			table.insert(series.arm, arc)
		end
		local names = { "pelvis", "shoulders", "arm" }
		local order, at = PoseMetrics.peakOrder(names, series, 1 / fps)
		expect.truthy(
			PoseMetrics.inOrder(order, names) and at.pelvis < at.shoulders and at.shoulders < at.arm,
			`order {table.concat(order, ",")} at {at.pelvis} / {at.shoulders} / {at.arm}`
		)
	end)

	test("hand-offs: each serve shot moves within one frame and ends on the hold", function()
		local cases = {
			{ "ServeToss", POSES.ServeHold },
			{ "Serve", POSES.ServeTossUp },
			{ "JumpServeToss", POSES.ServeHold },
		}
		for _, c in cases do
			local name, from = c[1], c[2]
			local moved = maxJointDiff(sampleShot(name, from, POSES.Ready, 1 / 60), from)
			expect.truthy(moved > 0.5, `{name} moved {moved} deg in the first frame`)
			local keys = SHOTS[name].Keys
			expect.equal(keys[#keys].pose, "@hold", `{name} ends on the hold`)
			expect.equal(SHOTS[name].Duration, keys[#keys].t, `{name} Duration`)
		end
		-- the floater toss keeps the arms up until the hit can come (the toss falls out of the hit sphere at 0.54 s)
		-- (T-185 part C: the plateau drifts into ServeDraw, the bow tightening; the toss arm stays where ServeTossUp put it)
		local plateau = SHOTS.ServeToss.Keys[4]
		expect.truthy(
			(plateau.pose == "ServeTossUp" or plateau.pose == "ServeDraw") and plateau.t >= 0.6,
			"toss held until the hit"
		)
		for _, j in { "LeftShoulder", "LeftElbow" } do
			for _, axis in { "pitch", "roll", "yaw" } do
				expect.equal(
					(POSES[plateau.pose][j] :: any)[axis] or 0,
					(POSES.ServeTossUp[j] :: any)[axis] or 0,
					`the toss arm {j}.{axis} stays up through the plateau`
				)
			end
		end
	end)

	test("serveShotFor / shotOffset: remote serves start at the release key", function()
		expect.equal(PoseMath.serveShotFor("Toss"), "ServeToss")
		expect.equal(PoseMath.serveShotFor("JumpToss"), "JumpServeToss")
		expect.equal(PoseMath.serveShotFor("Serve"), "Serve")
		expect.equal(PoseMath.serveShotFor("Spike"), nil, "the jump serve's hit is the normal spike")
		expect.equal(PoseMath.serveShotFor("Receive"), nil)
		expect.near(PoseMath.shotOffset(0.1, 1.4, 1.4), 0.1, 1e-12, "untuned")
		expect.near(PoseMath.shotOffset(0.1, 1.4, 2.8), 0.2, 1e-12, "tuned x2")
		expect.equal(PoseMath.shotOffset(nil, 1.4, 1.4), 0, "no release key")
		for name, t in Config.Anim.ServeTossRelease do
			local found = false
			for _, k in SHOTS[name].Keys do
				found = found or math.abs(k.t - t) < 1e-9
			end
			expect.truthy(found, `{name}: release {t} is a key`)
		end
	end)

	test("TuneList: the serve one-shot durations are tunable", function()
		local want = {
			["Anim.OneShots.ServeToss.Duration"] = true,
			["Anim.OneShots.Serve.Duration"] = true,
			["Anim.OneShots.JumpServeToss.Duration"] = true,
		}
		for _, e in TuneList.Entries do
			want[(e :: any).path] = nil
		end
		expect.equal(next(want), nil, "missing tune entries")
	end)
end
