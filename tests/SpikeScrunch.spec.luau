--!strict
-- T-071: the spike's post-contact scrunch (tuck). The Spike one-shot sampled as BodyAnimator does (sampleKeys with the
-- shot's delays / ends / slerp), measured on the live T062 rig (tests/RigFK): the tuck metrics at the peak
-- (PoseMetrics.scrunch), the leg "fling" speed, the unfold by 0.50, no §8 clamp and no left / right leg overlap on any
-- frame, and the Anim.SpikeScrunch exaggeration dial (PoseMath.exaggerate).

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local TuneList = require("../src/shared/TuneList")
local RigFK = require("./RigFK")
local expect = require("./expect")

local POSES: { [string]: PoseMath.Pose } = {}
for name, def in Config.Anim.Poses do
	POSES[name] = PoseMath.expand(def)
end
local SHOTS = Config.Anim.OneShots
local SPIKE = SHOTS.Spike

local function charged(c: number): PoseMath.Pose
	return PoseMath.spikeChargePose(POSES.Airborne, POSES.SpikeCocked, c, SPIKE.Slerp)
end

-- The Spike one-shot at time t from `from`, held on Airborne, with the scrunch dial at `k` (BodyAnimator.keyLayer /
-- PoseMath.activeKeys). These tuck tests run the fitted scrunch (k = 1, T-078's default) unless given.
local function sample(from: PoseMath.Pose, t: number, k: number?): PoseMath.Pose
	local dial = k or 1
	local keys: { PoseMath.Key } = {}
	for i, key in
		PoseMath.activeKeys(SPIKE.Keys, SPIKE.Exaggerate, function()
			return dial
		end)
	do
		local pose = if key.pose == "@from"
			then from
			elseif key.pose == "@hold" then POSES.Airborne
			else POSES[key.pose]
		local scaled = SPIKE.Exaggerate[key.pose]
		if scaled then
			pose = PoseMath.exaggerate(POSES[scaled.from], pose, dial)
		end
		keys[i] = { t = key.t, pose = pose }
	end
	return PoseMath.sampleKeys(keys, t, SPIKE.Delays, SPIKE.Easing, SPIKE.Ends, SPIKE.Slerp)
end

local function pitch(pose: PoseMath.Pose, name: string): number
	return (pose[name] or {} :: PoseMath.JointPose).pitch or 0
end

return function(test)
	test(
		"T-078 timeline: contact 0.10, tuck 0.17 held to 0.37 (TuckHold), unfold 0.50, hold 0.60 = Duration",
		function()
			local times, poses = {}, {}
			for _, k in SPIKE.Keys do
				table.insert(times, k.t)
				table.insert(poses, k.pose)
			end
			expect.equal(table.concat(times, ","), "0,0.1,0.17,0.37,0.5,0.6")
			expect.equal(
				table.concat(poses, ","),
				"@from,SpikeAction,SpikeScrunch,SpikeTuckHold,SpikeFollow,@hold"
			)
			-- tucked 2 frames (at 30 fps) after contact, held 0.2 s (SPIKED clip)
			expect.near(SPIKE.Keys[3].t - SPIKE.Keys[2].t, 0.07, 1e-9, "tuck at contact + 0.07")
			expect.near(SPIKE.Keys[4].t - SPIKE.Keys[2].t, 0.27, 1e-9, "held to contact + 0.27")
			-- both tuck keys scale with the dial (0 drops both)
			for _, name in { "SpikeScrunch", "SpikeTuckHold" } do
				local e = SPIKE.Exaggerate[name]
				expect.truthy(e ~= nil and e.from == "SpikeAction" and e.tune == "Anim.SpikeScrunch", name)
			end
			expect.equal(SPIKE.Duration, 0.6)
			-- the landing one-shot is untouched by the spike (it still starts on Landed and replaces the spike from its
			-- output); T-212 part C re-timed it: key 0.08 -> 0.12, Duration 0.35 -> 0.41 (the low point at ~0.2 s)
			expect.equal(SHOTS.Landing.Duration, 0.41)
			expect.equal(SHOTS.Landing.Keys[2].t, 0.12)
			-- the feint keeps its own soft follow-through
			for _, k in SHOTS.Feint.Keys do
				expect.truthy(k.pose ~= "SpikeScrunch" and k.pose ~= "SpikeTuckHold", "feint has no scrunch")
			end
		end
	)

	test("tuck (0.17 and the hold to 0.35, dial 1) passes the tuck gates on the T062 rig", function()
		-- T-076: hips / knees reach contact at 0.06 (Ends), so their clock runs ahead after it: T-078's 0.17-0.37 hold
		-- plays at 0.136-0.352 (the trunk, on its own clock, tucks at 0.17)
		for _, t in { 0.17, 0.2, 0.25, 0.3, 0.35 } do
			local pose = sample(charged(1), t)
			local rig, joints = RigFK.fk(pose, true, "T062")
			local sc = PoseMetrics.scrunch(rig, joints)
			local fails = PoseMetrics.scrunchFails(sc)
			expect.equal(#fails, 0, `t {t} fails: {table.concat(fails, ",")}`)
		end
		-- the spec's first guess (hips 105 / knees -120 / Root -15 / Waist -40) leaves the legs hanging
		local guess = table.clone(POSES.SpikeScrunch)
		guess.Root = { pitch = -15, yaw = 15 }
		guess.Waist = { pitch = -40, yaw = 10 }
		guess.LeftHip = { pitch = 105, roll = 12, yaw = -9 }
		guess.RightHip = { pitch = 105, roll = 12, yaw = -9 }
		guess.LeftKnee = { pitch = -120 }
		guess.RightKnee = { pitch = -120 }
		local rig, joints = RigFK.fk(guess, true, "T062")
		local gf = PoseMetrics.scrunchFails(PoseMetrics.scrunch(rig, joints))
		expect.truthy(table.find(gf, "Left.footAboveHip") ~= nil, "guess: feet hang below the gate")
	end)

	test("fling: hip speed >= 700 deg/s between 0.10 and 0.22, knees trail the hips", function()
		local from = charged(1)
		for _, side in { "LeftHip", "RightHip" } do
			local peak = 0
			for f = 6, 13 do -- 0.10 .. 0.2167 at 60 fps
				local a, b = sample(from, f / 60), sample(from, (f + 1) / 60)
				peak = math.max(peak, (pitch(b, side) - pitch(a, side)) * 60)
			end
			expect.truthy(peak >= 700, `{side} peak {peak} deg/s`)
		end
		-- one frame after contact the hips are already flinging up (T-076: the knees no longer trail them; the legs
		-- reach the contact key at 0.06)
		local p = sample(from, 7 / 60)
		expect.truthy(pitch(p, "LeftHip") > pitch(POSES.SpikeAction, "LeftHip") + 15, "hips already flinging")
	end)

	test("unfolded by 0.50: hips <= 30, knees >= -40", function()
		local pose = sample(charged(1), 0.5)
		for _, name in { "LeftHip", "RightHip" } do
			expect.truthy(pitch(pose, name) <= 30 + 1e-6, `{name} {pitch(pose, name)}`)
		end
		for _, name in { "LeftKnee", "RightKnee" } do
			expect.truthy(pitch(pose, name) >= -40, `{name} {pitch(pose, name)}`)
		end
	end)

	test(
		"every frame 0 .. 0.60 (charge 0 / 0.5 / 1): no §8 clamp, no leg overlap, ends on the hold",
		function()
			for _, c in { 0, 0.5, 1 } do
				local from = charged(c)
				for f = 0, 36 do
					local pose = sample(from, f / 60)
					local _, clamped = PoseMath.clampPose(pose, true)
					expect.equal(#clamped, 0, `c {c} frame {f} clamped: {table.concat(clamped, ",")}`)
					local rig = RigFK.fk(pose, true, "T062")
					local depth, pair = PoseMetrics.legOverlap(rig)
					expect.truthy(depth <= 0, `c {c} frame {f}: {pair} overlap {depth}`)
				end
				local last = sample(from, 0.6)
				for name, jp in POSES.Airborne do
					expect.near(last[name].pitch or 0, jp.pitch or 0, 1e-6, `c {c} end {name}`)
				end
			end
		end
	)

	test("dial: Anim.SpikeScrunch 0 = no scrunch, 1 = the pose, 1.5 overshoots and §8 caps it", function()
		local entry
		for _, e in TuneList.Entries do
			if e.path == "Anim.SpikeScrunch" then
				entry = e
			end
		end
		expect.truthy(entry ~= nil, "listed in the P menu")
		expect.equal(entry.group, "Animation")
		expect.equal(entry.min, 0)
		expect.equal(entry.max, 1.5)
		expect.equal(Config.Anim.SpikeScrunch, 1) -- T-078 human: the SPIKED tuck back on (T-076 had 0)

		local action, scrunch = POSES.SpikeAction, POSES.SpikeScrunch
		local k0 = PoseMath.exaggerate(action, scrunch, 0)
		local k1 = PoseMath.exaggerate(action, scrunch, 1)
		for _, name in { "LeftHip", "RightKnee", "Waist" } do
			expect.near(pitch(k0, name), pitch(action, name), 1e-9, `k 0 {name}`)
			expect.near(pitch(k1, name), pitch(scrunch, name), 1e-9, `k 1 {name}`)
		end
		local big = PoseMath.clampPose(PoseMath.exaggerate(action, scrunch, 1.5), true)
		expect.near(pitch(big, "LeftHip"), PoseMath.Limits.LeftHip.pitch.max, 1e-9, "k 1.5 hip capped")
		expect.near(pitch(big, "LeftKnee"), PoseMath.Limits.LeftKnee.pitch.min, 1e-9, "k 1.5 knee capped")
		-- dial 0: the legs never go past the contact / follow-through range
		local maxHip = -math.huge
		for f = 0, 36 do
			maxHip = math.max(maxHip, pitch(sample(charged(1), f / 60, 0), "RightHip"))
		end
		expect.truthy(maxHip <= 30 + 1e-6, `k 0 max hip {maxHip}`)
	end)
end
