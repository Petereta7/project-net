--!strict
-- T-078: the SpikeCharge wind-up builds through the whole charge (SPIKED clip: the body keeps leaning / twisting every frame
-- from take-off to release). PoseMath.spikeWindupWeight: SpikeWindupFirst (0.65) of the way from what was on screen to
-- SpikeCocked by SpikeCockBlend (0.13), then linearly to 1 at SpikeWindupTime (0.5). PoseMath.spikeWindupPose: the pelvis
-- and legs keep the switch's QuadOut blend, the upper body follows the wind-up weight. BodyAnimator / FlightSim use both.

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local ANIM = Config.Anim
local POSES: { [string]: PoseMath.Pose } = {}
for name, def in ANIM.Poses do
	POSES[name] = PoseMath.expand(def)
end
local SLERP = ANIM.OneShots.Spike.Slerp
local BLEND, FIRST, FULL = ANIM.SpikeCockBlend, ANIM.SpikeWindupFirst, ANIM.SpikeWindupTime
local ARM = ANIM.SpikeWindupFirstArm -- T-184: the hitting arm's own first (PoseMath.SpikeHittingArm)
local FPS = 60

local function w(age: number, first: number?): number
	return PoseMath.spikeWindupWeight(age, BLEND, first or FIRST, FULL)
end

-- The hold pose `age` s into the charge, from `from`, as BodyAnimator composes it (k = the switch's QuadOut; T-184: the
-- hitting arm on its own weight, w(age, ARM); `first` overrides both, the T-078 single-weight pose).
local function hold(from: PoseMath.Pose, age: number, first: number?): PoseMath.Pose
	local k = PoseMath.ease("QuadOut", age / BLEND)
	return PoseMath.spikeWindupPose(from, POSES.SpikeCocked, k, w(age, first), SLERP, w(age, first or ARM))
end

-- Rotation (degrees) between two samples of one joint.
local function turned(name: string, a: PoseMath.JointPose?, b: PoseMath.JointPose?): number
	local ca = PoseMath.toCFrame(name, a or {})
	local cb = PoseMath.toCFrame(name, b or {})
	local _, angle = (ca:Inverse() * cb):ToAxisAngle()
	return math.deg(math.abs(angle))
end

-- The pose on screen at the switch: the flight hold (Airborne = the apex hang).
local FROM = POSES.Airborne

return function(test)
	test(
		"Config + TuneList: SpikeWindupFirst 0.65, SpikeWindupTime 0.5, SpikeCockBlend 0.13 (all tunable)",
		function()
			expect.equal(FIRST, 0.65)
			expect.equal(FULL, 0.5)
			expect.equal(BLEND, 0.13)
			local found: { [string]: any } = {}
			for _, e in TuneList.Entries do
				found[e.path] = e
			end
			for _, path in { "Anim.SpikeWindupFirst", "Anim.SpikeWindupTime", "Anim.SpikeCockBlend" } do
				expect.truthy(found[path] ~= nil, path)
				expect.equal(found[path].group, "Animation")
			end
			expect.truthy(found["Anim.SpikeWindupFirst"].max <= 1, "first <= 1")
			expect.truthy(found["Anim.SpikeWindupTime"].min > BLEND, "full time above the cock blend")
		end
	)

	test(
		"weight: 0 at the start, 0.65 at 0.13, linear to 1 at 0.5, 1 after; slope continuous at 0.13",
		function()
			expect.equal(w(0), 0)
			expect.equal(w(-0.1), 0)
			expect.near(w(BLEND), FIRST, 1e-9, "first at the blend")
			expect.near(w(FULL), 1, 1e-9, "full at 0.5")
			expect.equal(w(0.9), 1)
			local r = (1 - FIRST) / (FULL - BLEND)
			for _, t in { 0.2, 0.3, 0.4, 0.45 } do
				expect.near(w(t), FIRST + r * (t - BLEND), 1e-9, `linear at {t}`)
			end
			local h = 1e-5
			local left = (w(BLEND) - w(BLEND - h)) / h
			local right = (w(BLEND + h) - w(BLEND)) / h
			expect.near(left, right, 1e-3 * right + 1e-3, `slope {left} vs {right}`)
			-- a fast start (the clip's first frames), still rising at 0.13
			expect.truthy(w(1 / FPS) > 0.12, `frame 1 {w(1 / FPS)}`)
		end
	)

	test("weight only rises (1200 Hz, 0 .. 0.6) at the defaults and across the TuneList ranges", function()
		for _, first in { 0, 0.3, 0.65, 0.9, 1 } do
			for _, full in { 0.15, 0.3, 0.5, 1, 1.5 } do
				local prev = -1
				for i = 0, 720 do
					local v = PoseMath.spikeWindupWeight(i / 1200, BLEND, first, full)
					expect.truthy(
						v >= prev - 1e-12 and v >= 0 and v <= 1,
						`first {first} full {full} i {i}: {v}`
					)
					prev = v
				end
				expect.equal(PoseMath.spikeWindupWeight(full + BLEND + 0.01, BLEND, first, full), 1)
			end
		end
	end)

	test(
		"-3 .. +3 frames around 0.13 and 0.5 (30 / 60 / 144 fps): 65 % at 0.13 +- 1 frame, 100 % at 0.5 +- 1 frame",
		function()
			for _, fps in { 30, 60, 144 } do
				local dt = 1 / fps
				for d = -3, 3 do
					local a = w(BLEND + d * dt)
					local b = w(FULL + d * dt)
					if d < 0 then
						expect.truthy(a < FIRST and b < 1, `{fps} fps {d}: {a} {b}`)
					elseif d == 0 then
						expect.near(a, FIRST, 1e-9)
						expect.near(b, 1, 1e-9)
					else
						expect.truthy(a > FIRST and b == 1, `{fps} fps +{d}: {a} {b}`)
					end
				end
				-- within one frame of each mark the weight is within one frame's travel of it
				local r = (1 - FIRST) / (FULL - BLEND)
				expect.truthy(math.abs(w(BLEND + dt) - FIRST) <= r * dt + 1e-9, `{fps} after 0.13`)
			end
		end
	)

	test(
		"first = 1 is the old blend (QuadOut over SpikeCockBlend, then held): the T-076 timing, bit for bit",
		function()
			for f = 0, 40 do
				local t = f / FPS
				expect.near(w(t, 1), PoseMath.ease("QuadOut", t / BLEND), 1e-12, `frame {f}`)
			end
			-- full at or below the blend: the same
			expect.near(
				PoseMath.spikeWindupWeight(0.05, BLEND, 0.65, 0.1),
				PoseMath.ease("QuadOut", 0.05 / BLEND),
				1e-12
			)
		end
	)

	test(
		"pose: pelvis + legs by the switch blend, everything else by the wind-up; the hitting shoulder slerped",
		function()
			local p = PoseMath.spikeWindupPose(FROM, POSES.SpikeCocked, 0.9, 0.4, SLERP)
			for name in PoseMath.SpikeLowerBody do
				local want = PoseMath.lerpJoint(FROM[name], POSES.SpikeCocked[name], 0.9)
				expect.truthy(turned(name, p[name], want) < 1e-4, `{name} by the blend`)
			end
			for _, name in { "Waist", "Neck", "LeftShoulder", "LeftElbow", "RightElbow", "RightWrist" } do
				local want = PoseMath.lerpJoint(FROM[name], POSES.SpikeCocked[name], 0.4)
				expect.truthy(turned(name, p[name], want) < 1e-4, `{name} by the wind-up`)
			end
			local sh = PoseMath.slerpJoint(
				"RightShoulder",
				FROM.RightShoulder,
				POSES.SpikeCocked.RightShoulder,
				0.4,
				true
			)
			expect.truthy(turned("RightShoulder", p.RightShoulder, sh) < 1e-4, "shoulder slerped")
			-- ends: from at 0 / 0, the whole cocked pose at 1 / 1
			local done = PoseMath.spikeWindupPose(FROM, POSES.SpikeCocked, 1, 1, SLERP)
			for name, jp in POSES.SpikeCocked do
				expect.truthy(turned(name, done[name], jp) < 1e-4, `{name} cocked at 1`)
			end
		end
	)

	test(
		"65 % of the way at 0.13 (the hitting arm 90 %, T-184), then every upper-body joint keeps moving to 0.5 (no drift needed); mutation: the old blend holds",
		function()
			local moved: { [string]: number } = {}
			for name in POSES.SpikeCocked do
				if not PoseMath.SpikeLowerBody[name] then
					local d = turned(name, FROM[name], POSES.SpikeCocked[name])
					if d >= 10 then
						moved[name] = d
					end
				end
			end
			expect.truthy(next(moved) ~= nil, "some upper-body joints travel")
			local at = hold(FROM, BLEND)
			for name, d in moved do
				-- 65 % of its travel (Euler lerp -> exactly; the slerped shoulder along its arc); T-184: the hitting arm 90 %
				local frac = turned(name, FROM[name], at[name]) / d
				local want = if PoseMath.SpikeHittingArm[name] then ARM else FIRST
				expect.near(frac, want, 0.02, `{name} at 0.13`)
			end
			local function stillFrames(first: number?): (number, string?)
				local worst, who = 0, nil
				for name in moved do
					local run = 0
					for f = math.ceil(BLEND * FPS), math.floor(FULL * FPS) - 1 do
						local a, b = hold(FROM, f / FPS, first), hold(FROM, (f + 1) / FPS, first)
						local speed = turned(name, a[name], b[name]) * FPS
						run = if speed < 5 then run + 1 else 0
						if run > worst then
							worst, who = run, name
						end
					end
				end
				return worst, who
			end
			local worst, who = stillFrames()
			expect.equal(worst, 0, `{who} still {worst} frames between 0.13 and 0.5`)
			local old, oldWho = stillFrames(1)
			expect.truthy(old >= 20, `mutation (old blend): {oldWho} only {old} still frames`)
		end
	)

	test("each Euler joint goes one way from the switch to 0.5 (no turnaround inside the wind-up)", function()
		for name, jp in POSES.SpikeCocked do
			if not (SLERP and SLERP[name]) then
				for _, axis in { "pitch", "yaw", "roll" } do
					local a = ((FROM[name] or {}) :: any)[axis] or 0
					local b = (jp :: any)[axis] or 0
					if math.abs(b - a) > 1e-9 then
						local sign = if b > a then 1 else -1
						local prev = a
						for f = 1, math.ceil(FULL * FPS) do
							local v = ((hold(FROM, f / FPS)[name] or {}) :: any)[axis] or 0
							expect.truthy(
								(v - prev) * sign >= -1e-9,
								`{name}.{axis} turned back at frame {f}`
							)
							prev = v
						end
					end
				end
			end
		end
	end)
end
