--!strict
-- T-066 (+ R-024 fix 2) / T-106: the dive one-shot sampled as BodyAnimator plays it (tests/DiveSample:
-- PoseMath.sampleSpline through the §10.7c pancake keys with Anim.DiveLags, R15 FK at 60 fps, both reach sides): the
-- spline itself, no stagnant upper-body joint, smoothness, the §10.7c key angles on world segments (tests/DiveAngles),
-- the reach / kick side, floor contact order, chin up, arched back, and the floor limits.
-- Values: lune run tools/dive_fit (timeline) and lune run tools/dive_pancake_fit check (key angles).

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local DiveAngles = require("./DiveAngles")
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

	-- Q-030: §8 caps hip extension at -30, so the scorpion kick at its peak reaches about -57 on world segments (waist
	-- arch 34) instead of -79. Until that's answered the row holds the kick to the best the clamp allows.
	local KICK_AT_CLAMP = { DiveKickPeak = -50 }

	-- The angles of the dive as played (the spline with its lags) at a key's time, measured on the reach side.
	local function keyAngles(
		mirror: boolean,
		pose: string,
		overrides: { [string]: PoseMath.Pose }?
	): DiveAngles.Angles
		for name, p in overrides or {} do
			DiveSample.overrides[name] = p
		end
		local tl = DiveSample.timeline(mirror)
		for name in overrides or {} do
			DiveSample.overrides[name] = nil
		end
		local at = 0
		for _, k in PoseMath.diveKeys(DiveSample.TOTAL, PHASES) do
			if k.pose == pose then
				at = k.t
			end
		end
		local _, joints = RigFK.fk(DiveSample.pose(tl, at), nil, DiveSample.RIG)
		return DiveAngles.measure(joints, mirror)
	end

	local function missesAt(
		mirror: boolean,
		pose: string,
		overrides: { [string]: PoseMath.Pose }?
	): { string }
		local a = keyAngles(mirror, pose, overrides)
		local target = table.clone(DiveAngles.TARGETS[pose]) :: any
		local clamp = KICK_AT_CLAMP[pose]
		local out = {}
		if clamp then
			if a.kickHip > clamp then
				table.insert(out, string.format("kickHip %.1f above the clamp bound %g", a.kickHip, clamp))
			end
			target.kickHip = a.kickHip
		end
		for _, m in DiveAngles.misses(a, target) do
			table.insert(out, m)
		end
		return out
	end

	test(
		"T-106 §10.7c: every key's world-segment angles within ±12 of the table, both reach sides",
		function()
			for _, mirror in { false, true } do
				for _, pose in DiveAngles.KEYS do
					local m = missesAt(mirror, pose)
					expect.equal(#m, 0, `{pose} (mirror {mirror}): {table.concat(m, ", ")}`)
				end
			end
		end
	)

	test(
		"T-106 mutation: the old two-hand platform at Contact and a swapped kick leg both fail the angle rows",
		function()
			-- the T-066 platform: both arms forward and adducted, hands together under the ball
			local platform = PoseMath.expand(Config.Anim.Poses.DiveContact)
			platform.RightShoulder, platform.LeftShoulder =
				{ pitch = 150, roll = -32 }, { pitch = 150, roll = -32 }
			platform.RightElbow, platform.LeftElbow = { pitch = 25 }, { pitch = 25 }
			expect.truthy(#missesAt(false, "DiveContact", { DiveContact = platform }) > 0, "platform passes")
			-- the legs swapped at every key: the step leg kicks and the kick leg steps
			local swapped: { [string]: PoseMath.Pose } = {}
			for _, name in DiveAngles.KEYS do
				local p = PoseMath.expand(Config.Anim.Poses[name])
				for _, j in { "Hip", "Knee", "Ankle" } do
					p["Left" .. j], p["Right" .. j] = p["Right" .. j], p["Left" .. j]
				end
				swapped[name] = p
			end
			local failed = 0
			for _, name in DiveAngles.KEYS do
				if #missesAt(false, name, swapped) > 0 then
					failed += 1
				end
			end
			expect.truthy(failed >= 5, `swapped kick leg fails only {failed} of {#DiveAngles.KEYS} keys`)
		end
	)

	test(
		"T-106 sides: the reach arm and the kick leg are the ball's side, the step leg the other (both ways)",
		function()
			-- the ball on the right of the dive line (or straight ahead) -> the sheet as written; on the left -> mirrored
			expect.equal(PoseMath.diveReachLeft(Vector3.new(2, 0, -4)), false)
			expect.equal(PoseMath.diveReachLeft(Vector3.new(0, 0, -4)), false)
			expect.equal(PoseMath.diveReachLeft(Vector3.new(-2, 0, -4)), true)
			for _, mirror in { false, true } do
				local reach = if mirror then "Left" else "Right"
				local other = if mirror then "Right" else "Left"
				local tl = DiveSample.timeline(mirror)
				-- at Contact the reach arm is far more overhead than the support arm; at the kick peak the kick thigh is
				-- behind the body and the step thigh isn't
				local _, j = RigFK.fk(DiveSample.pose(tl, PHASES.Contact), nil, DiveSample.RIG)
				local onReach = DiveAngles.measure(j, mirror)
				local onOther = DiveAngles.measure(j, not mirror)
				expect.truthy(
					onReach.reachShoulder > onOther.reachShoulder + 60,
					`{reach} arm reaches ({onReach.reachShoulder} vs {other} {onOther.reachShoulder})`
				)
				local _, k = RigFK.fk(DiveSample.pose(tl, PHASES.KickPeak), nil, DiveSample.RIG)
				local peak = DiveAngles.measure(k, mirror)
				expect.truthy(peak.kickHip < -40, `{reach} leg kicks ({peak.kickHip})`)
				expect.truthy(peak.stepHip > -15, `{other} leg steps ({peak.stepHip})`)
			end
		end
	)

	-- T-106: the pancake keeps the kick leg up and the step knee bent, so the wave ends at the stomach (LowerTorso).
	test("T-066 / T-106 floor: hands / forearms first, then chest, then stomach", function()
		for mirror, rep in reports() do
			local ft = rep.firstTouch
			local order = { "hands", "chest", "stomach" }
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
		"R-021 / T-106: nothing below -0.05 the whole dive; the reach hand within 0.15 of the floor from Contact on",
		function()
			for mirror, rep in reports() do
				expect.truthy(
					rep.minAll >= -0.05,
					`lowest {rep.minAllPart} {rep.minAll} at {rep.minAllAt} (mirror {mirror})`
				)
				expect.truthy(
					rep.maxReachHand <= 0.15,
					`reach hand {rep.maxReachHand} above the floor at {rep.maxReachHandAt} (mirror {mirror})`
				)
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
