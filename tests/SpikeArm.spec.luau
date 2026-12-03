--!strict
-- T-077: the spike's hitting arm (RightShoulder / RightElbow / RightWrist) travels Anim.SpikeArmSpeed x faster with
-- the same start times (PoseMath.jointTimeFast via Spike.FastJoints). Sampled as BodyAnimator.sampleOneShot does.
-- T-078: the default is 2.5 with the delays scaled too (Spike.FastJointsScaleDelays, PoseMath.fastFinishes); the T-077
-- rows keep their 1.5 / kept-delay / dial-0 setting as rows of jointTimeFast's plain mode.

local Config = require("../src/shared/Config") :: any
local JumpMath = require("../src/shared/JumpMath")
local PoseMath = require("../src/shared/PoseMath")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local POSES: { [string]: PoseMath.Pose } = {}
for name, def in Config.Anim.Poses do
	POSES[name] = PoseMath.expand(def)
end
local SPIKE = Config.Anim.OneShots.Spike
local ARM = { "RightShoulder", "RightElbow", "RightWrist" }
local FPS = 60

-- The spike's keys with @from = full cocking, @hold = Airborne, the tuck dial at `dial` (the T-077 rows: 0, the key set
-- they were written on; T-078: Config's 1).
local function keysOf(named: { PoseMath.NamedKey }, dial: number?): { PoseMath.Key }
	local out: { PoseMath.Key } = {}
	for i, k in
		PoseMath.activeKeys(named, SPIKE.Exaggerate, function()
			return dial or 0
		end)
	do
		local pose = if k.pose == "@from"
			then PoseMath.spikeChargePose(POSES.Airborne, POSES.SpikeCocked, 1, SPIKE.Slerp)
			elseif k.pose == "@hold" then POSES.Airborne
			else POSES[k.pose]
		local scaled = SPIKE.Exaggerate[k.pose]
		if scaled then
			pose = PoseMath.exaggerate(POSES[scaled.from], pose, dial or 0)
		end
		out[i] = { t = k.t, pose = pose }
	end
	return out
end
local KEYS = keysOf(SPIKE.Keys)
local KEYS78 = keysOf(SPIKE.Keys, Config.Anim.SpikeScrunch)
local FRAME = PoseMath.FastTieFrame

local function speeds(s: number): { [string]: number }
	local out = {}
	for name in SPIKE.FastJoints do
		out[name] = s
	end
	return out
end

local function sample(
	keys: { PoseMath.Key },
	t: number,
	fast: { [string]: number }?,
	scaleDelays: boolean?
): PoseMath.Pose
	return PoseMath.sampleKeys(
		keys,
		t,
		SPIKE.Delays,
		SPIKE.Easing,
		SPIKE.Ends,
		SPIKE.Slerp,
		fast,
		scaleDelays
	)
end

local function jt(keys: { PoseMath.Key }, name: string, t: number, s: number): number
	return PoseMath.jointTimeFast(keys, t, SPIKE.Delays[name] or 0, SPIKE.Ends[name], keys[2].t, s)
end

local function same(a: PoseMath.JointPose?, b: PoseMath.JointPose?): boolean
	local x, y = a or {} :: PoseMath.JointPose, b or {} :: PoseMath.JointPose
	return math.abs((x.pitch or 0) - (y.pitch or 0)) < 1e-9
		and math.abs((x.yaw or 0) - (y.yaw or 0)) < 1e-9
		and math.abs((x.roll or 0) - (y.roll or 0)) < 1e-9
end

-- Peak angular speed (deg/s) of `name` over [0, tEnd], sampled at 1200 Hz, and the first 60 fps frame it moves.
local function peakSpeed(name: string, fast: { [string]: number }?, tEnd: number): (number, number)
	local dt = 1 / 1200
	local peak = 0
	local prev = PoseMath.toCFrame(name, sample(KEYS, 0, fast)[name] or {})
	for i = 1, math.floor(tEnd / dt) do
		local cf = PoseMath.toCFrame(name, sample(KEYS, i * dt, fast)[name] or {})
		local _, angle = (prev:Inverse() * cf):ToAxisAngle()
		peak = math.max(peak, math.deg(math.abs(angle)) / dt)
		prev = cf
	end
	local first = sample(KEYS, 0, fast)[name]
	local startFrame = -1
	for f = 1, FPS do
		if not same(sample(KEYS, f / FPS, fast)[name], first) then
			startFrame = f
			break
		end
	end
	return peak, startFrame
end

return function(test)
	test(
		"Config: T-078 Anim.SpikeArmSpeed 2.5 in TuneList (1-3.5, step 0.1), delays scaled; FastJoints = the hitting arm only",
		function()
			expect.equal(Config.Anim.SpikeArmSpeed, 2.5)
			expect.equal(SPIKE.FastJointsScaleDelays, true)
			local found
			for _, e in TuneList.Entries do
				if e.path == "Anim.SpikeArmSpeed" then
					found = e
				end
			end
			expect.truthy(found ~= nil, "TuneList entry")
			local e = found :: any
			expect.equal(e.min, 1)
			expect.equal(e.max, 3.5)
			expect.equal(e.step, 0.1)
			local n = 0
			for name, tune in SPIKE.FastJoints do
				expect.truthy(table.find(ARM, name) ~= nil, name)
				expect.equal(tune, "Anim.SpikeArmSpeed")
				n += 1
			end
			expect.equal(n, 3)
		end
	)

	test("speed 1 reproduces today's samples on every 60 fps frame", function()
		for f = 0, math.ceil(SPIKE.Duration * FPS) do
			local t = f / FPS
			local a, b = sample(KEYS, t, nil), sample(KEYS, t, speeds(1))
			for name, jp in a do
				expect.truthy(same(jp, b[name]), `frame {f} {name}`)
			end
		end
	end)

	test(
		"speed 1.5: shoulder / elbow / wrist reach SpikeAction at 0.09 / 0.10 / 0.1233; starts unchanged",
		function()
			for name, want in { RightShoulder = 0.09, RightElbow = 0.1, RightWrist = 0.12333 } do
				local d, e = SPIKE.Delays[name], SPIKE.Ends[name]
				local reach = d + (e - d) / 1.5
				expect.near(reach, want, 1e-4, name)
				expect.near(jt(KEYS, name, reach, 1.5), KEYS[2].t, 1e-9, `{name} at contact key`)
				expect.truthy(jt(KEYS, name, want - 1 / FPS, 1.5) < KEYS[2].t, `{name} not early by a frame`)
				expect.equal(jt(KEYS, name, d, 1.5), KEYS[1].t, `{name} still at its delay`)
			end
			-- proximal -> distal order kept
			local function fin(n: string): number
				return SPIKE.Delays[n] + (SPIKE.Ends[n] - SPIKE.Delays[n]) / 1.5
			end
			expect.truthy(
				fin("RightShoulder") < fin("RightElbow") and fin("RightElbow") < fin("RightWrist"),
				"order"
			)
		end
	)

	test("speed 1.5: shoulder peak angular speed x1.5 +- 5%, first moving frame unchanged", function()
		local p1, f1 = peakSpeed("RightShoulder", nil, 0.12)
		local p15, f15 = peakSpeed("RightShoulder", speeds(1.5), 0.12)
		expect.equal(f15, f1, "start frame")
		expect.near(p15 / p1, 1.5, 0.075, `peak {p1} -> {p15}`)
	end)

	test("speed 1.5: SpikeFollow arm pose reached at ~0.37 (dial 0, no fit), then the hold", function()
		local follow
		for _, k in SPIKE.Keys do
			if k.pose == "SpikeFollow" then
				follow = k.t
			end
		end
		for _, name in ARM do
			local before = jt(KEYS, name, 0.36, 1.5)
			local after = jt(KEYS, name, 0.38, 1.5)
			expect.truthy(before < follow and after > follow, `{name} {before} {after}`)
			-- today it was ~0.50
			expect.truthy(jt(KEYS, name, 0.49, 1) < follow, `{name} today`)
		end
		-- the arm holds the last key (the live @hold) once its clock runs out, the shot itself still ends at 0.6
		expect.equal(jt(KEYS, "RightShoulder", 0.45, 1.5), KEYS[#KEYS].t)
	end)

	test(
		"speed 1.5: no §8 clamp on the arm, the slerped elbow stays above the shoulder's start through the whip",
		function()
			for f = 0, math.ceil(SPIKE.Duration * FPS) do
				local pose = sample(KEYS, f / FPS, speeds(1.5))
				local clamped = PoseMath.clampPose(pose, true)
				for _, name in ARM do
					expect.truthy(same(pose[name], clamped[name]), `frame {f} {name} clamped`)
				end
			end
			-- slerp still used: the fast shoulder equals slerpJoint between the keys at its own clock
			local t = 0.06
			local u = PoseMath.ease(
				SPIKE.Easing,
				(jt(KEYS, "RightShoulder", t, 1.5) - KEYS[1].t) / (KEYS[2].t - KEYS[1].t)
			)
			local want = PoseMath.slerpJoint(
				"RightShoulder",
				KEYS[1].pose.RightShoulder,
				KEYS[2].pose.RightShoulder,
				u,
				true
			)
			expect.truthy(same(sample(KEYS, t, speeds(1.5)).RightShoulder, want), "slerp path")
		end
	)

	test(
		"with the R-034 fit: a tap spike's arm reaches SpikeFollow before touchdown, sooner than at speed 1",
		function()
			local G, CUT = 196.2, Config.Jump.FloatGravityCut
			local W = JumpMath.windowFromTime(Config.Jump.FloatTime, G, CUT)
			local tLand = JumpMath.timeToLand(7, 0, G, W, CUT)
			local contact, unfold
			for _, k in SPIKE.Keys do
				if k.pose == SPIKE.FitToAir.Contact then
					contact = k.t
				elseif k.pose == SPIKE.FitToAir.Unfold then
					unfold = k.t
				end
			end
			local fitted = PoseMath.fitKeysToAir(
				SPIKE.Keys,
				contact,
				unfold,
				tLand,
				Config.Anim.SpikeLandMargin,
				Config.Anim.SpikeFitMinScale
			)
			local keys = keysOf(fitted)
			local followT
			for _, k in keys do
				if k.pose == POSES.SpikeFollow then
					followT = k.t
				end
			end
			local function reach(s: number): number
				for f = 0, 360 do
					if jt(keys, "RightShoulder", f / 600, s) >= followT then
						return f / 600
					end
				end
				return math.huge
			end
			local fast, slow = reach(1.5), reach(1)
			expect.truthy(fast < tLand and fast < slow, `fast {fast} slow {slow} touchdown {tLand}`)
		end
	)

	-- T-078 rows: the default shot (speed 2.5, delays / speed, chain tie-break, the dial-1 tuck keys)
	local S = Config.Anim.SpikeArmSpeed
	local function fin78(frame: number): { [string]: number }
		return PoseMath.fastFinishes(SPIKE.Delays, SPIKE.Ends, speeds(S), frame)
	end
	local function jt78(keys: { PoseMath.Key }, name: string, t: number): number
		return PoseMath.jointTimeFast(
			keys,
			t,
			SPIKE.Delays[name] or 0,
			SPIKE.Ends[name],
			keys[2].t,
			S,
			true,
			fin78(FRAME)[name]
		)
	end

	test(
		"T-078 2.5 scaled: shoulder / elbow / wrist reach SpikeAction at 0.048 / 0.048 + 1 frame / elbow + 1 frame",
		function()
			local f = fin78(FRAME)
			expect.near(f.RightShoulder, 0.012 + 0.09 / 2.5, 1e-9, "shoulder 0.048")
			-- the elbow's own end (0.024 + 0.06 / 2.5 = 0.048) ties the shoulder's: it waits one frame
			expect.near(0.024 + 0.06 / 2.5, 0.048, 1e-9, "elbow's own end ties")
			expect.near(f.RightElbow, 0.048 + FRAME, 1e-9, "elbow")
			-- the wrist's own end (0.036 + 0.05 / 2.5 = 0.056) is before the elbow's now: it waits one frame after it
			expect.near(f.RightWrist, 0.048 + 2 * FRAME, 1e-9, "wrist")
			expect.truthy(
				f.RightShoulder < f.RightElbow and f.RightElbow < f.RightWrist,
				"proximal -> distal"
			)
			for _, name in ARM do
				expect.near(jt78(KEYS78, name, f[name]), KEYS78[2].t, 1e-9, `{name} at the contact key`)
				expect.truthy(jt78(KEYS78, name, f[name] - 1 / 600) < KEYS78[2].t, `{name} not early`)
				expect.equal(
					jt78(KEYS78, name, SPIKE.Delays[name] / S),
					KEYS78[1].t,
					`{name} still at delay / speed`
				)
			end
			-- mutation: no tie-break (frame 0) -> shoulder and elbow land on the same instant
			local m = fin78(0)
			expect.near(m.RightElbow, m.RightShoulder, 1e-9, "mutation: tie kept without the frame step")
			-- not used at speed 1 or for joints without an end
			local none = PoseMath.fastFinishes(SPIKE.Delays, SPIKE.Ends, speeds(1), FRAME)
			expect.equal(next(none), nil, "speed 1: no finishes")
		end
	)

	test(
		"T-078 the shoulder moves on frame 1 after the release; mutation: kept delays (T-077) hold it",
		function()
			local first = sample(KEYS78, 0, speeds(S), true).RightShoulder
			expect.truthy(
				not same(sample(KEYS78, 1 / FPS, speeds(S), true).RightShoulder, first),
				"moves on frame 1"
			)
			-- the T-077 mode (delay 0.03 kept) still sits on frame 1
			expect.truthy(
				same(sample(KEYS78, 1 / FPS, speeds(S), false).RightShoulder, first),
				"mutation: kept delay"
			)
		end
	)

	test("T-078 speed 1 with the flag on reproduces the flag-off samples on every frame", function()
		for f = 0, math.ceil(SPIKE.Duration * FPS) do
			local t = f / FPS
			local a, b = sample(KEYS78, t, nil), sample(KEYS78, t, speeds(1), true)
			for name, jp in a do
				expect.truthy(same(jp, b[name]), `frame {f} {name}`)
			end
		end
	end)

	test(
		"T-078 default shot: arm at SpikeFollow ~contact + 0.4 / 2.5, no §8 clamp on any frame, slerped shoulder",
		function()
			local followT
			for _, k in SPIKE.Keys do
				if k.pose == "SpikeFollow" then
					followT = k.t
				end
			end
			for _, name in ARM do
				local reach = math.huge
				for i = 0, 600 do
					if jt78(KEYS78, name, i / 1000) >= followT then
						reach = i / 1000
						break
					end
				end
				expect.near(reach, KEYS78[2].t + (followT - KEYS78[2].t) / S, 0.02, `{name} follow {reach}`)
			end
			for f = 0, math.ceil(SPIKE.Duration * FPS) do
				local pose = sample(KEYS78, f / FPS, speeds(S), true)
				local clamped = PoseMath.clampPose(pose, true)
				for _, name in ARM do
					expect.truthy(same(pose[name], clamped[name]), `frame {f} {name} clamped`)
				end
			end
			local t = 0.03
			local u = PoseMath.ease(
				SPIKE.Easing,
				(jt78(KEYS78, "RightShoulder", t) - KEYS78[1].t) / (KEYS78[2].t - KEYS78[1].t)
			)
			local want = PoseMath.slerpJoint(
				"RightShoulder",
				KEYS78[1].pose.RightShoulder,
				KEYS78[2].pose.RightShoulder,
				u,
				true
			)
			expect.truthy(same(sample(KEYS78, t, speeds(S), true).RightShoulder, want), "slerp path")
		end
	)
end
