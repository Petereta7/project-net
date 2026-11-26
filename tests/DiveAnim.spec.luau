--!strict
-- T-066 (+ R-024 fix 2): the dive one-shot sampled as BodyAnimator plays it (tests/DiveSample: PoseMath.sampleSpline
-- through the §10.7b keys with Anim.DiveLags, the T-054 leg slap on top, R15 FK at 60 fps, both reach sides):
-- the spline itself, no stagnant upper-body joint, smoothness, the two-handed platform, floor contact order, chin up,
-- arched back, and the R-021 / R-024 floor limits. Values: lune run tools/dive_fit.

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local DiveSample = require("./DiveSample")
local RigFK = require("./RigFK")
local expect = require("./expect")

local PHASES = Config.Anim.DivePhases

local function reports(): { [boolean]: DiveSample.Report }
	return {
		[false] = DiveSample.report(DiveSample.timeline(false)),
		[true] = DiveSample.report(DiveSample.timeline(true)),
	}
end

return function(test)
	test("T-066 sampleSpline: passes through every key, C1 at the keys, holds the ends", function()
		local keys: { PoseMath.Key } = {
			{ t = 0, pose = { Waist = { pitch = 0 } } },
			{ t = 0.1, pose = { Waist = { pitch = 30, roll = 4 } } },
			{ t = 0.25, pose = { Waist = { pitch = 10 } } },
			{ t = 0.4, pose = { Waist = { pitch = -5 } } },
		}
		for _, k in keys do
			local p = PoseMath.sampleSpline(keys, k.t).Waist :: any
			expect.near(p.pitch, (k.pose.Waist :: any).pitch, 1e-9, `on the key at {k.t}`)
		end
		-- a missing axis counts as 0 at that key
		expect.near((PoseMath.sampleSpline(keys, 0.25).Waist :: any).roll, 0, 1e-9)
		-- C1: the slope just before and just after an interior key match (the eased segments stop there)
		local function pitch(t: number): number
			return (PoseMath.sampleSpline(keys, t).Waist :: any).pitch
		end
		local h = 1e-6
		for _, kt in { 0.1, 0.25 } do
			local before = (pitch(kt) - pitch(kt - h)) / h
			local after = (pitch(kt + h) - pitch(kt)) / h
			expect.near(before, after, 0.1, `C1 at {kt}`)
			expect.truthy(math.abs(before) > 1, `moving through {kt}`)
		end
		expect.near(pitch(-1), 0, 1e-9)
		expect.near(pitch(9), -5, 1e-9)
	end)

	test(
		"T-066 splineTime: lag 0 is the shot clock; a lag keeps both ends, runs behind in the middle, never backwards",
		function()
			local keys: { PoseMath.Key } = {}
			for i, t in { 0, 0.1, 0.25, 0.5, 0.62 } do
				keys[i] = { t = t, pose = {} }
			end
			expect.near(PoseMath.splineTime(keys, 0.3, 0), 0.3, 1e-12)
			expect.near(PoseMath.splineTime(keys, 0, 0.02), 0, 1e-12)
			expect.near(PoseMath.splineTime(keys, 0.62, 0.02), 0.62, 1e-12)
			expect.near(PoseMath.splineTime(keys, 0.3, 0.02), 0.28, 1e-9)
			-- capped at a third of the first segment
			expect.near(PoseMath.splineTime(keys, 0.3, 1), 0.3 - 0.1 / 3, 1e-9)
			local last = -1
			for i = 0, 620 do
				local tj = PoseMath.splineTime(keys, i / 1000, 1)
				expect.truthy(tj >= last - 1e-12, `monotonic at {i / 1000}`)
				last = tj
			end
		end
	)

	test(
		"T-066 no stagnant upper-body joint and no velocity jump > 600 deg/s between frames (both sides)",
		function()
			for mirror, rep in reports() do
				for _, name in DiveSample.UPPER do
					-- a joint may pass through 0 deg/s for one frame where it turns around; never two frames in a row
					expect.truthy(
						(rep.stillRun[name] or 0) <= 1,
						`{name} still for {rep.stillRun[name]} frames at {rep.stillRunAt[name]} (mirror {mirror})`
					)
					expect.truthy(
						(rep.maxJump[name] or 0) <= 600,
						`{name} frame jump {rep.maxJump[name]} at {rep.maxJumpAt[name]} (mirror {mirror})`
					)
				end
			end
		end
	)

	test("T-066 Root, Waist and Neck change between every pair of consecutive dive keys", function()
		local keys = PoseMath.diveKeys(DiveSample.TOTAL, PHASES)
		local function pose(name: string): PoseMath.Pose
			return PoseMath.expand(Config.Anim.Poses[if name == "@from" then "Ready" else name])
		end
		for i = 2, #keys do
			local a, b = pose(keys[i - 1].pose), pose(keys[i].pose)
			for _, joint in { "Root", "Waist", "Neck", "RightShoulder", "RightElbow", "RightWrist" } do
				local x, y = a[joint] or {}, b[joint] or {}
				local same = (x.pitch or 0) == (y.pitch or 0)
					and (x.roll or 0) == (y.roll or 0)
					and (x.yaw or 0) == (y.yaw or 0)
				expect.truthy(not same, `{joint} frozen between {keys[i - 1].pose} and {keys[i].pose}`)
			end
		end
	end)

	test(
		"T-066 two-handed platform: hands together from just after the lunge key to the contact; one-arm reach fails",
		function()
			local from, to = PHASES.Lunge + 0.02, PHASES.Flight
			-- returns the widest surface gap and the closest hand centres (side by side = 1.0; much less = crossed)
			local function maxGap(start: PoseMath.Pose?): (number, number)
				local tl = DiveSample.timeline(false, start)
				local m, c = 0, math.huge
				for i = math.ceil(from * 60 - 1e-9), math.floor(to * 60 + 1e-9) do
					local rig = DiveSample.fk(DiveSample.pose(tl, i / 60))
					m = math.max(m, DiveSample.handGap(rig))
					c = math.min(
						c,
						((rig.RightHand.cf :: CFrame).Position - (rig.LeftHand.cf :: CFrame).Position).Magnitude
					)
				end
				return m, c
			end
			-- T-066 pass 2: the spline's lunge tangent depends on the pose the dive starts from. Live, a dive from Roblox's
			-- idle (elbows ~20 / 12, shoulders ~0) measured 0.36 at the lunge with keys that gave 0.23 from Ready, so the
			-- check runs from both and keeps 0.15 of margin under the spec's 0.3.
			for label, start in
				{ ready = false, idle = { RightElbow = { pitch = 20 }, LeftElbow = { pitch = 12 } } } :: any
			do
				local gap, centres = maxGap(if start then start else nil)
				expect.truthy(gap <= 0.15, `hands {gap} apart (from {label})`)
				expect.truthy(centres >= 0.85, `hands crossed: centres {centres} apart (from {label})`)
			end
			for _, mirror in { false, true } do
				local tl = DiveSample.timeline(mirror)
				-- then they part to about shoulder width before the floor
				local apart =
					DiveSample.handGap((DiveSample.fk(DiveSample.pose(tl, PHASES.HandsFloor + 0.01))))
				expect.truthy(apart > 0.8, `hands part before the floor ({apart})`)
			end
			-- the pre-T-066 one-arm reach (R shoulder 165 / L 155, no adduction) fails the same check
			local oldLunge = PoseMath.expand(Config.Anim.Poses.DiveLunge)
			oldLunge.RightShoulder, oldLunge.LeftShoulder = { pitch = 165 }, { pitch = 155 }
			oldLunge.RightElbow, oldLunge.LeftElbow = { pitch = 10 }, { pitch = 30 }
			local oldFlight = PoseMath.expand(Config.Anim.Poses.DiveFlight)
			oldFlight.RightShoulder, oldFlight.LeftShoulder = { pitch = 175 }, { pitch = 150 }
			oldFlight.RightElbow, oldFlight.LeftElbow = { pitch = 0 }, { pitch = 30 }
			DiveSample.overrides.DiveLunge, DiveSample.overrides.DiveFlight = oldLunge, oldFlight
			local old = maxGap(nil)
			DiveSample.overrides.DiveLunge, DiveSample.overrides.DiveFlight = nil, nil
			expect.truthy(old > 0.3, `old one-arm keys measure {old}`)
		end
	)

	test("T-066 floor: hands / forearms first, then chest, stomach, hips, thighs in order", function()
		for mirror, rep in reports() do
			local ft = rep.firstTouch
			local order = { "hands", "chest", "stomach", "hips", "thighs" }
			for i, part in order do
				expect.truthy(ft[part] ~= nil, `{part} touches the floor (mirror {mirror})`)
				if i > 1 then
					expect.truthy(
						ft[part] > ft[order[i - 1]],
						`{order[i - 1]} {ft[order[i - 1]]} before {part} {ft[part]}`
					)
				end
			end
		end
	end)

	test(
		"R-021 / R-024 fix 2: hands never below -0.05; slide legs on the floor 0.00-0.05, never below -0.05",
		function()
			for mirror, rep in reports() do
				expect.truthy(
					rep.minHand >= -0.05,
					`lowest hand {rep.minHand} at {rep.minHandAt} (mirror {mirror})`
				)
				expect.truthy(rep.maxHandSlide <= 0.07, `hands planted in the slide ({rep.maxHandSlide})`)
				expect.truthy(rep.minLeg >= -0.05, `slide legs {rep.minLeg} at {rep.minLegAt}`)
				expect.truthy(rep.maxLegSlide <= 0.05, `slide legs up to {rep.maxLegSlide}`)
			end
		end
	)

	test(
		"T-066 back arched in the slide (Waist + = extension), chin up from the lunge to the recovery",
		function()
			for mirror, rep in reports() do
				expect.truthy(rep.maxWaist >= 15, `slide arch {rep.maxWaist} (mirror {mirror})`)
			end
			local tl = DiveSample.timeline(false)
			local recoverAt = PoseMath.diveRecoverAt(DiveSample.TOTAL, PHASES)
			for i = math.ceil(PHASES.Lunge * 60), math.floor(recoverAt * 60) do
				local neck = ((DiveSample.pose(tl, i / 60).Neck or {}).pitch or 0) :: number
				expect.truthy(neck >= 40, `Neck {neck} at {i / 60}`)
			end
		end
	)
end
