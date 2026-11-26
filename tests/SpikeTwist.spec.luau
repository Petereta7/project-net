--!strict
-- T-058: spike hip rotation and split legs. World-space checks (PoseMetrics.spikeTwist / spikeFails) on the R15 forward
-- kinematics of the spike keys (tests/RigFK), the swing's kinetic chain, the SpikeCharge hold (PoseMath.spikeChargePose)
-- and the approach take-off hand-off.

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local RigFK = require("./RigFK")
local expect = require("./expect")

local POSES: { [string]: PoseMath.Pose } = {}
for name, def in Config.Anim.Poses do
	POSES[name] = PoseMath.expand(def)
end
local SHOTS = Config.Anim.OneShots
local SPIKE = SHOTS.Spike
local FWD = Vector3.new(0, 0, -1) -- the ball is ahead of the hitter

local function twist(pose: PoseMath.Pose): (PoseMetrics.SpikeTwist, PoseMetrics.Metrics)
	local rig, joints = RigFK.fk(pose, true)
	return PoseMetrics.spikeTwist(rig, joints, FWD) :: PoseMetrics.SpikeTwist, PoseMetrics.measure(rig)
end

local function fails(pose: PoseMath.Pose, phase: string): { string }
	local t, m = twist(pose)
	return PoseMetrics.spikeFails(t, phase, m.stanceWidth)
end

local function has(list: { string }, name: string): boolean
	return table.find(list, name) ~= nil
end

local function charged(c: number): PoseMath.Pose
	return PoseMath.spikeChargePose(POSES.Airborne, POSES.SpikeCocked, c, SPIKE.Slerp)
end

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

local function swingKeys(): { PoseMath.Key }
	return {
		{ t = 0, pose = POSES.SpikeCocked },
		{ t = 0.1, pose = POSES.SpikeAction },
		{ t = 0.3, pose = POSES.SpikeFollow },
	}
end

-- Root yaw, Waist yaw and the right shoulder's travelled arc (degrees) over the swing at `fps`.
local function chainSeries(fps: number): { [string]: { number } }
	local def = SPIKE
	local series: { [string]: { number } } = { pelvis = {}, trunk = {}, shoulder = {} }
	local prev = PoseMath.toCFrame("RightShoulder", POSES.SpikeCocked.RightShoulder)
	local arc = 0
	for f = 0, math.floor(0.3 * fps) do
		local pose = PoseMath.sampleKeys(swingKeys(), f / fps, def.Delays, def.Easing, def.Ends, def.Slerp)
		table.insert(series.pelvis, (pose.Root :: PoseMath.JointPose).yaw or 0)
		table.insert(series.trunk, (pose.Waist :: PoseMath.JointPose).yaw or 0)
		local cf = PoseMath.toCFrame("RightShoulder", pose.RightShoulder)
		local _, angle = prev:ToObjectSpace(cf):ToAxisAngle()
		prev = cf
		arc += math.deg(angle)
		table.insert(series.shoulder, arc)
	end
	return series
end

return function(test)
	test("spikeTwist signs: Root yaw -30 / Waist -25 -> pelvis -30, shoulders -55, separation 25", function()
		local t = twist({ Root = { yaw = -30 }, Waist = { yaw = -25 } })
		expect.near(t.pelvisYaw, -30, 1e-3, "pelvis")
		expect.near(t.shoulderYaw, -55, 1e-3, "shoulders")
		expect.near(t.separation, 25, 1e-3, "separation")
		-- the turned pelvis alone carries the left hip (0.5 off the centre) forward and the right hip back
		expect.near(t.kneeLead, 2 * 0.5 * math.sin(math.rad(30)), 1e-3, "pelvis turn -> left knee ahead")
		-- left thigh forward 30 -> left knee ahead by thigh * sin 30
		local lead = twist({ LeftHip = { pitch = 30 } })
		expect.near(
			lead.kneeLead,
			0.8628 * math.sin(math.rad(30)),
			1e-3,
			"kneeLead (hip -> knee 0.4418 + 0.421)"
		)
		-- right knee bent back -> its heel rises behind
		local heel = twist({ RightKnee = { pitch = -90 } })
		expect.truthy(heel.heelBack > 0.5 and heel.heelUp > 0.5, `heel back {heel.heelBack} up {heel.heelUp}`)
		-- head turned 20 to the left -> 20 off the ball straight ahead
		expect.near(twist({ Neck = { yaw = 20 } }).headToBall :: number, 20, 1e-3, "head")
	end)

	test(
		"SpikeCocked (charge 1) passes every T-058 cocked check and the §3 bow; today's symmetric legs fail",
		function()
			local f = fails(charged(1), "cocked")
			expect.equal(#f, 0, "fails: " .. table.concat(f, ","))
			local rig, joints = RigFK.fk(charged(1), true)
			local bow = PoseMetrics.bowFails(PoseMetrics.bow(rig, "Right", joints) :: PoseMetrics.Bow)
			expect.equal(#bow, 0, "bow fails: " .. table.concat(bow, ","))
			-- the pre-T-058 keys: Root yaw -10, Hips -10 / roll 25, Knees -90 (both heels straight back)
			local old = table.clone(POSES.SpikeCocked)
			old.Root = { pitch = 5, yaw = -10 }
			old.LeftHip = { pitch = -10, roll = 25 }
			old.RightHip = { pitch = -10, roll = 25 }
			old.LeftKnee = { pitch = -90 }
			old.RightKnee = { pitch = -90 }
			local of = fails(old, "cocked")
			for _, name in { "pelvisYaw", "kneeLead", "heelBack" } do
				expect.truthy(has(of, name), `old keys should fail {name} (fails: {table.concat(of, ",")})`)
			end
		end
	)

	test("charge 0.5: pelvis and split legs already cocked; the trunk turn draws with the charge", function()
		local t = twist(charged(0.5))
		local f = PoseMetrics.spikeFails(t, "cocked")
		for _, name in { "pelvisYaw", "kneeLead", "heelBack", "heelUp", "headToBall" } do
			expect.truthy(not has(f, name), `c 0.5 fails {name}`)
		end
		-- shoulders halfway between the pelvis turn and the full cock
		expect.truthy(t.shoulderYaw < t.pelvisYaw and t.shoulderYaw > -55, `c 0.5 shoulders {t.shoulderYaw}`)
	end)

	test("SpikeAction passes the contact checks, SpikeFollow the landing checks", function()
		local a = fails(POSES.SpikeAction, "contact")
		expect.equal(#a, 0, "contact fails: " .. table.concat(a, ","))
		local l = fails(POSES.SpikeFollow, "landing")
		expect.equal(#l, 0, "landing fails: " .. table.concat(l, ","))
		-- the swing's last frame (contact -> follow-through key) too
		local def = SPIKE
		local last = PoseMath.sampleKeys(swingKeys(), 0.3, def.Delays, def.Easing, def.Ends, def.Slerp)
		local lf = fails(last, "landing")
		expect.equal(#lf, 0, "end of swing: " .. table.concat(lf, ","))
	end)

	test(
		"kinetic chain: pelvis peaks >= 0.02 s before the trunk, the trunk before the hitting shoulder",
		function()
			local order60 = PoseMetrics.peakOrder({ "pelvis", "trunk", "shoulder" }, chainSeries(60), 1 / 60)
			expect.truthy(
				PoseMetrics.inOrder(order60, { "pelvis", "trunk", "shoulder" }),
				"60 fps order " .. table.concat(order60, ",")
			)
			-- 60 fps puts the trunk and the shoulder in the same frame step; 600 fps resolves the times
			local _, at = PoseMetrics.peakOrder({ "pelvis", "trunk", "shoulder" }, chainSeries(600), 1 / 600)
			expect.truthy(at.trunk - at.pelvis >= 0.02, `pelvis {at.pelvis} trunk {at.trunk}`)
			expect.truthy(at.shoulder > at.trunk, `trunk {at.trunk} shoulder {at.shoulder}`)
			-- contact stays at 0.10: pelvis and trunk on the SpikeAction yaw there
			local contact =
				PoseMath.sampleKeys(swingKeys(), 0.1, SPIKE.Delays, SPIKE.Easing, SPIKE.Ends, SPIKE.Slerp)
			expect.near((contact.Root :: PoseMath.JointPose).yaw :: number, 15, 1e-6, "Root yaw at contact")
			expect.near((contact.Waist :: PoseMath.JointPose).yaw :: number, 10, 1e-6, "Waist yaw at contact")
		end
	)

	test("spikeChargePose: pelvis + legs from the cocked pose at any charge, the rest lerps", function()
		local p0 = charged(0)
		for name in PoseMath.SpikeLowerBody do
			expect.equal(p0[name], POSES.SpikeCocked[name], name)
		end
		expect.near((p0.Waist :: PoseMath.JointPose).yaw or 0, 0, 1e-9, "trunk still square at c 0")
		expect.near((charged(1).Waist :: PoseMath.JointPose).yaw :: number, -25, 1e-9, "trunk cocked at c 1")
	end)

	test(
		"approach take-off -> cocked: Root yaw -20 -> -30, never back towards 0 (LMB held / pressed in the air)",
		function()
			local approachDip = PoseMath.addRaw(PoseMath.dipPose(POSES.Dip, 1), POSES.Approach)
			expect.equal(PoseMath.takeoffShot(false, true), "ApproachTakeoff")
			local function rootYaw(pose: PoseMath.Pose): number
				return (pose.Root or {}).yaw or 0
			end
			-- held from the ground: the take-off's hold is the SpikeCharge hold from its first frame
			local hold = charged(0)
			local duration = SHOTS.ApproachTakeoff.Keys[#SHOTS.ApproachTakeoff.Keys].t
			local prev = rootYaw(approachDip)
			for f = 0, math.ceil(duration * 60) do
				local y = rootYaw(sampleShot("ApproachTakeoff", approachDip, hold, f / 60))
				expect.truthy(y <= -20 + 1e-6, `held: frame {f} Root yaw {y}`)
				expect.truthy(y <= prev + 1e-6, `held: frame {f} turned back {prev} -> {y}`)
				prev = y
			end
			-- pressed in the air during the take-off: the hold switch blends the take-off's output into SpikeCharge
			local mid = sampleShot("ApproachTakeoff", approachDip, POSES.Airborne, 0.12)
			expect.truthy(rootYaw(mid) <= -20 + 1e-6, `take-off holds the approach turn ({rootYaw(mid)})`)
			for i = 0, 10 do
				local y = rootYaw(PoseMath.lerpPose(mid, charged(0.3), PoseMath.ease("QuadOut", i / 10)))
				expect.truthy(y <= -20 + 1e-6, `pressed: blend {i} Root yaw {y}`)
			end
		end
	)

	test("feint blends from the new cocked pose without a pop; every spike frame inside §8", function()
		local cocked = charged(1)
		local prev = sampleShot("Feint", cocked, POSES.Airborne, 0)
		for name, jp in cocked do
			local p = prev[name] or {}
			expect.near(p.yaw or 0, jp.yaw or 0, 1e-6, `feint frame 0 {name}`)
		end
		-- the joints T-058 changed, no step above 15 deg (QuadOut first frame of the right knee -105 -> -20 is 13.6; the
		-- feint's own arm raise is fast by design and unchanged)
		local changed = { "Root", "Waist", "Neck", "LeftHip", "RightHip", "LeftKnee", "RightKnee" }
		for f = 1, 24 do
			local pose = sampleShot("Feint", cocked, POSES.Airborne, f / 60)
			for _, name in changed do
				local jp = pose[name] or {}
				local p = prev[name] or {}
				for _, axis in { "pitch", "roll", "yaw" } do
					local d = math.abs(((jp :: any)[axis] or 0) - ((p :: any)[axis] or 0))
					expect.truthy(d <= 15, `feint frame {f} {name}.{axis} jumped {d}`)
				end
			end
			prev = pose
		end
		for f = 0, 36 do -- T-071: the shot is 0.6 s
			local pose = sampleShot("Spike", cocked, POSES.Airborne, f / 60)
			local _, clamped = PoseMath.clampPose(pose, true)
			expect.equal(#clamped, 0, `spike frame {f} clamped: {table.concat(clamped, ",")}`)
		end
		for _, c in { 0, 0.5, 1 } do
			local _, clamped = PoseMath.clampPose(charged(c), true)
			expect.equal(#clamped, 0, `cocked c {c} clamped: {table.concat(clamped, ",")}`)
		end
	end)
end
