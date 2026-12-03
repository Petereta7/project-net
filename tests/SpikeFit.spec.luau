--!strict
-- R-034 (T-076 pass 2b): an airborne spike's post-contact keys are fitted to the air left (JumpMath.timeToLand +
-- PoseMath.fitKeysToAir), so the unfold (SpikeFollow) is reached before touchdown and Landing never cuts a tuck.
-- Sampled as BodyAnimator does (fitted keys, dial x the fit's dial scale), measured on the live T062 rig (tests/RigFK).

local Config = require("../src/shared/Config") :: any
local JumpMath = require("../src/shared/JumpMath")
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local TuneList = require("../src/shared/TuneList")
local RigFK = require("./RigFK")
local expect = require("./expect")

local POSES: { [string]: PoseMath.Pose } = {}
for name, def in Config.Anim.Poses do
	POSES[name] = PoseMath.expand(def)
end
local SPIKE = Config.Anim.OneShots.Spike
local G, CUT = 196.2, Config.Jump.FloatGravityCut
local W = JumpMath.windowFromTime(Config.Jump.FloatTime, G, CUT)
local M, MIN = Config.Anim.SpikeLandMargin, Config.Anim.SpikeFitMinScale

local function keyTime(pose: string): number
	for _, k in SPIKE.Keys do
		if k.pose == pose then
			return k.t
		end
	end
	error(pose)
end
local CONTACT, UNFOLD = keyTime(SPIKE.FitToAir.Contact), keyTime(SPIKE.FitToAir.Unfold)

local function fit(tLand: number)
	return PoseMath.fitKeysToAir(SPIKE.Keys, CONTACT, UNFOLD, tLand, M, MIN)
end

local function charged(c: number): PoseMath.Pose
	return PoseMath.spikeChargePose(POSES.Airborne, POSES.SpikeCocked, c, SPIKE.Slerp)
end

-- BodyAnimator.sampleOneShot for a spike pressed with `tLand` s of air left, the scrunch dial at `dial`.
local function sample(tLand: number, dial: number, t: number): PoseMath.Pose
	local fitted, scale = fit(tLand)
	local k = dial * scale
	local keys: { PoseMath.Key } = {}
	for i, key in
		PoseMath.activeKeys(fitted, SPIKE.Exaggerate, function()
			return k
		end)
	do
		local pose = if key.pose == "@from"
			then charged(1)
			elseif key.pose == "@hold" then POSES.Airborne
			else POSES[key.pose]
		local scaled = SPIKE.Exaggerate[key.pose]
		if scaled then
			pose = PoseMath.exaggerate(POSES[scaled.from], pose, k)
		end
		keys[i] = { t = key.t, pose = pose }
	end
	return PoseMath.sampleKeys(keys, t, SPIKE.Delays, SPIKE.Easing, SPIKE.Ends, SPIKE.Slerp)
end

local function pitch(pose: PoseMath.Pose, name: string): number
	return (pose[name] or {} :: PoseMath.JointPose).pitch or 0
end

return function(test)
	test("timeToLand: the R-034 rows (g 196.2, w 24.0345, c 0.5, ±0.002)", function()
		for _, r in
			{
				{ 13, 0, 0.4653 },
				{ 7, 0, 0.3599 },
				{ 14.8, 0, 0.4911 },
				{ 9, 0, 0.3995 },
				{ 10, -10, 0.3241 },
				{ 8, 10, 0.4923 },
				{ 2, 30, 0.6071 },
				{ 5, -30, 0.1198 },
				{ 0, 5, 0.1019 },
				{ 0, 0, 0 },
				{ -0.1, -5, 0 },
			}
		do
			expect.near(JumpMath.timeToLand(r[1], r[2], 196.2, 24.0345, 0.5), r[3], 0.002, `({r[1]}, {r[2]})`)
		end
		-- equals half the flat-ground air time from the apex
		expect.near(JumpMath.timeToLand(13, 0, G, W, CUT), JumpMath.airTime(13, G, W, CUT) / 2, 1e-3)
	end)

	test(
		"Config: contact 0.10, unfold 0.50, margin 0.04 >= the largest leg delay, both in TuneList",
		function()
			expect.equal(CONTACT, 0.1)
			expect.equal(UNFOLD, 0.5)
			expect.truthy(M >= SPIKE.Delays.Ankles, "margin >= ankle delay")
			local found = {}
			for _, e in TuneList.Entries do
				found[e.path] = true
			end
			expect.truthy(found["Anim.SpikeLandMargin"] and found["Anim.SpikeFitMinScale"], "TuneList")
		end
	)

	test("fitKeysToAir: tap / run tap / standing full / running full / (5, -30)", function()
		local function unfoldOf(keys: { PoseMath.NamedKey }): number
			for _, k in keys do
				if k.pose == "SpikeFollow" then
					return k.t
				end
			end
			error("no unfold")
		end
		local function peakOf(keys: { PoseMath.NamedKey }): number
			for _, k in keys do
				if k.pose == "SpikeScrunch" then
					return k.t
				end
			end
			error("no peak")
		end
		for _, r in
			{
				-- h, vy, s, unfold, dial scale
				{ 7, 0, 0.55, 0.32, 1 },
				{ 9, 0, 0.6488, 0.3595, 1 },
				{ 13, 0, 0.813, 0.425, 1 },
				{ 14.8, 0, 0.878, 0.451, 1 },
				{ 5, -30, 0.45, 0.28, 0 },
			}
		do
			local tLand = JumpMath.timeToLand(r[1], r[2], G, W, CUT)
			local keys, dial = fit(tLand)
			local label = `({r[1]}, {r[2]})`
			expect.near(unfoldOf(keys), r[4], 0.002, label .. " unfold")
			expect.near(
				peakOf(keys),
				CONTACT + (keyTime("SpikeScrunch") - CONTACT) * r[3],
				0.002,
				label .. " peak"
			) -- T-078: 0.17
			expect.near(dial, r[5], 1e-6, label .. " dial scale")
			if r[3] > MIN then
				expect.near(unfoldOf(keys), tLand - M, 1e-6, label .. " unfold = touchdown - margin")
			end
			-- keys up to contact are untouched (contact still at 0.10: the T-052 wind-up rule)
			for i, k in keys do
				if SPIKE.Keys[i].t <= CONTACT then
					expect.equal(k.t, SPIKE.Keys[i].t, label .. " pre-contact key")
				end
				if i > 1 then
					expect.truthy(k.t > keys[i - 1].t, label .. " strictly increasing")
				end
				expect.equal(k.pose, SPIKE.Keys[i].pose)
			end
		end
		-- the expected peak for the tap (R-034: 0.182 with the scrunch key at 0.25; T-078: 0.10 + 0.07 x 0.55 = 0.1385)
		local keys = fit(JumpMath.timeToLand(7, 0, G, W, CUT))
		expect.near(peakOf(keys), 0.1385, 0.001)
		-- plenty of air: the authored keys as they are
		local same, d = fit(2)
		expect.truthy(same == SPIKE.Keys and d == 1, "no fit with time to spare")
	end)

	test(
		"metric: at the Landed frame (0.36 / 0.465 / 0.491, dial 1.5 and 1.0) the legs are unfolded",
		function()
			for _, dial in { 1.5, 1.0 } do
				for _, tLand in { 0.36, 0.465, 0.491 } do
					local pose = sample(tLand, dial, tLand)
					local label = `dial {dial} touchdown {tLand}`
					for _, name in { "LeftHip", "RightHip" } do
						expect.truthy(pitch(pose, name) <= 30 + 1e-6, `{label} {name} {pitch(pose, name)}`)
					end
					for _, name in { "LeftKnee", "RightKnee" } do
						expect.truthy(pitch(pose, name) >= -40, `{label} {name} {pitch(pose, name)}`)
					end
					local rig, joints = RigFK.fk(pose, true, "T062")
					local sc = PoseMetrics.scrunch(rig, joints)
					for _, s in { "Left", "Right" } do
						local below = -(sc :: any)[s].footAboveHip
						expect.truthy(below >= 1.5, `{label} {s} foot {below} below the hip`)
					end
				end
			end
		end
	)

	test(
		"dial 1.5: no leg overlap on any frame to touchdown (tap / full / running full / unfitted)",
		function()
			for _, tLand in { 0.36, 0.465, 0.491, 2 } do
				for f = 0, math.floor(math.min(tLand, SPIKE.Duration) * 60) do
					local rig = RigFK.fk(sample(tLand, 1.5, f / 60), true, "T062")
					local depth, pair = PoseMetrics.legOverlap(rig)
					expect.truthy(depth <= 0, `touchdown {tLand} frame {f}: {pair} overlap {depth}`)
				end
			end
		end
	)

	test(
		"T-078 tuck on (dial 1): a tap spike (fit) lands with the knees >= 150 included, both feet under the hips",
		function()
			expect.equal(Config.Anim.SpikeScrunch, 1)
			for _, h in { 7, 9 } do
				local tLand = JumpMath.timeToLand(h, 0, G, W, CUT)
				local pose = sample(tLand, Config.Anim.SpikeScrunch, tLand)
				local rig, joints = RigFK.fk(pose, true, "T062")
				local sc = PoseMetrics.scrunch(rig, joints)
				for _, s in { "Left", "Right" } do
					local side = (sc :: any)[s]
					expect.truthy(
						side.kneeIncluded >= 150,
						`h {h} {s} knee {side.kneeIncluded} at touchdown {tLand}`
					)
					expect.truthy(
						-side.footAboveHip >= 1.5,
						`h {h} {s} foot {-side.footAboveHip} below the hip`
					)
				end
			end
		end
	)
end
