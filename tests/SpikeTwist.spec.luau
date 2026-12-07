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
local LEG = RigFK.leg()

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
			0.8219 * math.sin(math.rad(30)),
			1e-3,
			"kneeLead (T062 left hip -> knee 0.4208 + 0.4011)"
		)
		-- right knee bent back -> its heel rises behind
		local heel = twist({ RightKnee = { pitch = -90 } })
		expect.truthy(heel.heelBack > 0.5 and heel.heelUp > 0.5, `heel back {heel.heelBack} up {heel.heelUp}`)
		-- head turned 20 to the left -> 20 off the ball straight ahead
		expect.near(twist({ Neck = { yaw = 20 } }).headToBall :: number, 20, 1e-3, "head")
	end)

	test(
		"SpikeCocked (charge 1) passes every cocked check (T-076 legs) and the §3 bow; T-058's split legs fail",
		function()
			-- T-078 (human, SPIKED): the build's extra depth turns the pelvis 8 past the §10 window (-35 .. -25) on purpose
			local t = twist(charged(1))
			expect.near(t.pelvisYaw, -38, 1, "T-078 pelvis -38")
			local f = fails(charged(1), "cocked")
			local i = table.find(f, "pelvisYaw")
			if i then
				table.remove(f, i)
			end
			expect.equal(#f, 0, "fails: " .. table.concat(f, ","))
			-- the non-hitting arm straight up, reaching for the ball (T-076 fit; T-078 re-fit after the extra lean)
			local rigL = RigFK.fk(charged(1), true)
			local la = -rigL.LeftUpperArm.cf.UpVector
			expect.truthy(math.deg(math.acos(math.clamp(la.Y, -1, 1))) <= 6, `left arm {la}`)
			local rig, joints = RigFK.fk(charged(1), true)
			local bow = PoseMetrics.bowFails(PoseMetrics.bow(rig, "Right", joints) :: PoseMetrics.Bow)
			expect.equal(#bow, 0, "bow fails: " .. table.concat(bow, ","))
			-- T-058's split (left thigh forward 30 / knee -55): the left heel hangs under the knee, not kicked up behind
			local old = table.clone(POSES.SpikeCocked)
			old.LeftHip = { pitch = 30, roll = 35, yaw = -10 }
			old.RightHip = { pitch = -20, roll = 35, yaw = -10 }
			old.LeftKnee = { pitch = -55 }
			old.RightKnee = { pitch = -105 }
			local of = fails(old, "cocked")
			for _, name in { "Left.heelBehindHip", "Left.heelAboveKnee" } do
				expect.truthy(has(of, name), `T-058 legs should fail {name} (fails: {table.concat(of, ",")})`)
			end
		end
	)

	test(
		"T-078 build 0.65 (the wind-up at SpikeCockBlend): pelvis and legs already cocked; the trunk turn draws on",
		function()
			local t = twist(charged(0.65))
			local f = PoseMetrics.spikeFails(t, "cocked")
			expect.near(t.pelvisYaw, -38, 1, "pelvis already at the full T-078 turn")
			local pose = charged(0.65)
			expect.truthy(PoseMath.footSpacing(pose, LEG.hipHalf, LEG.thigh, LEG.shin) >= 1.4, "feet apart")
			local _, clamped = PoseMath.clampPose(pose, true)
			expect.equal(#clamped, 0, "clamped: " .. table.concat(clamped, ","))
			for _, name in
				{
					"Left.heelBehindHip",
					"Left.heelAboveKnee",
					"Right.heelBehindHip",
					"Right.heelAboveKnee",
					"headToBall",
				}
			do
				expect.truthy(not has(f, name), `c 0.65 fails {name}`)
			end
			-- shoulders part way between the pelvis turn and the full cock
			local full = twist(charged(1))
			expect.truthy(
				t.shoulderYaw < t.pelvisYaw and t.shoulderYaw > full.shoulderYaw,
				`c 0.65 shoulders {t.shoulderYaw} (full {full.shoulderYaw})`
			)
		end
	)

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
			-- (T-211 part C: the SpikeAction yaws are 5 / 0 now, read from Config)
			local want = POSES.SpikeAction :: any
			expect.near(
				(contact.Root :: PoseMath.JointPose).yaw :: number,
				want.Root.yaw,
				1e-6,
				"Root yaw at contact"
			)
			expect.near(
				(contact.Waist :: PoseMath.JointPose).yaw :: number,
				want.Waist.yaw,
				1e-6,
				"Waist yaw at contact"
			)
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

	-- T-076: the Spike one-shot as BodyAnimator plays it at the default dial (Anim.SpikeScrunch 0 drops the scrunch keys).
	local function dialKeys(from: PoseMath.Pose, k: number): { PoseMath.Key }
		local out: { PoseMath.Key } = {}
		for i, key in
			PoseMath.activeKeys(SPIKE.Keys, SPIKE.Exaggerate, function()
				return k
			end)
		do
			local pose = if key.pose == "@from"
				then from
				elseif key.pose == "@hold" then POSES.Airborne
				else POSES[key.pose]
			local scaled = SPIKE.Exaggerate[key.pose]
			if scaled then
				pose = PoseMath.exaggerate(POSES[scaled.from], pose, k)
			end
			out[i] = { t = key.t, pose = pose }
		end
		return out
	end
	local function play(from: PoseMath.Pose, t: number, k: number?): PoseMath.Pose
		return PoseMath.sampleKeys(
			dialKeys(from, k or 0), -- the T-076 rows below are the dial-0 shot (T-078's dial-1 tuck: tests/SpikeScrunch)
			t,
			SPIKE.Delays,
			SPIKE.Easing,
			SPIKE.Ends,
			SPIKE.Slerp
		)
	end

	test(
		"T-076 dial 0: scrunch keys dropped, SpikeAction -> SpikeFollow with no hold; dial > 0 keeps them",
		function()
			local names = {}
			for _, k in dialKeys(charged(1), 0) do
				table.insert(
					names,
					k.pose == POSES.SpikeAction and "A" or k.pose == POSES.SpikeFollow and "F" or "?"
				)
			end
			expect.equal(#dialKeys(charged(1), 0), 4, "from, action, follow, hold")
			expect.equal(names[2] .. names[3], "AF")
			expect.equal(#dialKeys(charged(1), 0.5), 6, "dial 0.5 keeps both scrunch keys")
			-- no hold between contact and the follow-through: the hitting shoulder and the Waist keep moving every frame
			for f = 7, 29 do
				local a, b = play(charged(1), f / 60), play(charged(1), (f + 1) / 60)
				local moved = math.abs(((b.Waist :: any).pitch or 0) - ((a.Waist :: any).pitch or 0))
					+ math.abs(((b.RightShoulder :: any).pitch or 0) - ((a.RightShoulder :: any).pitch or 0))
				expect.truthy(moved > 1e-3, `frame {f} held still`)
			end
		end
	)

	test(
		"T-076 legs first: knees >= 80% open by 0.06, ahead of the pelvis turn; legs straight under at contact",
		function()
			local from = charged(1)
			local function frac(pose: PoseMath.Pose, name: string, axis: string): number
				local a = ((from[name] or {}) :: any)[axis] or 0
				local b = ((POSES.SpikeAction[name] or {}) :: any)[axis] or 0
				return ((((pose[name] or {}) :: any)[axis] or 0) - a) / (b - a)
			end
			local p = play(from, 0.06)
			for _, name in { "LeftKnee", "RightKnee" } do
				expect.truthy(
					frac(p, name, "pitch") >= 0.8,
					`{name} {frac(p, name, "pitch")} of its travel at 0.06`
				)
			end
			expect.truthy(
				frac(p, "Root", "yaw") < frac(p, "LeftKnee", "pitch"),
				"pelvis behind the legs at 0.06"
			)
			-- knees start opening on the first frame after release
			local f1 = play(from, 1 / 60)
			expect.truthy(frac(f1, "RightKnee", "pitch") > 0.2, "knees open from release")
			-- contact frame: both feet >= 1.5 below the hips, knees >= 160 (PoseMetrics.spikeFails "contact")
			local cf = fails(play(from, 0.1), "contact")
			expect.equal(#cf, 0, "contact frame fails: " .. table.concat(cf, ","))
			local rig = RigFK.fk(play(from, 0.1), true)
			local m = PoseMetrics.measure(rig)
			expect.truthy(m.trunk ~= nil and math.abs(m.trunk) <= 15, `trunk straight at contact ({m.trunk})`)
		end
	)

	test(
		"T-076 every frame (dial 0, charge 0 / 0.5 / 1): feet >= 1.4 apart, no leg overlap, §8, ends on the hold",
		function()
			for _, c in { 0, 0.5, 1 } do
				local from = charged(c)
				for f = 0, 36 do
					local pose = play(from, f / 60)
					expect.truthy(
						PoseMath.footSpacing(pose, LEG.hipHalf, LEG.thigh, LEG.shin) >= 1.4,
						`c {c} frame {f} feet`
					)
					local _, clamped = PoseMath.clampPose(pose, true)
					expect.equal(#clamped, 0, `c {c} frame {f} clamped: {table.concat(clamped, ",")}`)
					local depth, pair = PoseMetrics.legOverlap(RigFK.fk(pose, true, "T062"))
					expect.truthy(depth <= 0, `c {c} frame {f}: {pair} overlap {depth}`)
				end
				local last = play(from, 0.6)
				for name, jp in POSES.Airborne do
					expect.near((last[name] :: any).pitch or 0, jp.pitch or 0, 1e-6, `c {c} end {name}`)
				end
			end
			-- the follow-through: arm forward-down, mild pike, legs straight
			local rig = RigFK.fk(POSES.SpikeFollow, true)
			local m = PoseMetrics.measure(rig)
			expect.truthy(m.Left.knee ~= nil and (m.Left.knee :: number) >= 160, "follow: legs straight")
		end
	)
end
