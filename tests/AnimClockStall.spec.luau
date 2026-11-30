--!strict
-- R-138: one time base for the procedural animation after a freeze. On the client GameClock.isFrozen() turns false at
-- the freeze's server untilT, but GameClock.localNow() (the animation clock) stopped when the freeze attribute arrived
-- and stays stopped for the freeze's length from there, so it resumes one one-way latency after untilT. BodyAnimator
-- (and BotLocomotion) used to animate through that gap with the frame dt while every localNow-timed layer stood still.
-- PoseMath.animTick(frozen, now, lastNow, frameDt) holds the frame while frozen or while localNow hasn't moved, and
-- otherwise returns dt = now - lastNow.
--
-- Model = GameClock's client mirror as it was at R-138 (isFrozen per use from the attribute; localNow on os.clock,
-- stopped at the attribute's arrival, capped at untilT - start, skipping the frozen duration on unfreeze), stepped
-- frame by frame in real server time, with os.clock = server time + a constant offset. R-038 slice 2 moved the mirror
-- into FreezeMirror, whose localNow stalls exactly while isFrozen (no stall past untilT; FreezePredict.spec). The model
-- stays here as a clock that does stall, so animTick keeps its guard against one; the source row pins the delegation.
-- Rows: helper table; timeout freeze 1.0 s, attribute 0.08 s late, at 30 / 60 / 144 fps -> the helper holds exactly
-- the frames in [untilT, untilT + 0.08], no frame animates on a stalled clock, the animated dts add up to localNow's
-- travel; a pick (early unfreeze) -> no stall holds. Mutation (no stall check: frameDt when not frozen, the old code)
-- -> animates on a stalled clock for those frames at every fps.

local fs = require("@lune/fs")

local PoseMath = require("../src/shared/PoseMath")
local expect = require("./expect")

type TickFn = (frozen: boolean, now: number, lastNow: number?, frameDt: number) -> number?

local S = 1000.0123 -- freeze start (real server time); off the frame grid on purpose
local FREEZE = 1.0
local LATE = 0.08 -- one-way latency: both attributes arrive this long after the server publishes them
local OS_OFFSET = -873.25 -- os.clock = server time + this

local function oldTick(frozen: boolean, _now: number, _lastNow: number?, frameDt: number): number?
	-- the pre-R-138 BodyAnimator.step: hold only while isFrozen(), animate with PreSimulation's dt
	if frozen then
		return nil
	end
	return frameDt
end

type Result = {
	stallHeld: number, -- frames held while not frozen (the localNow stall)
	expectedStall: number, -- frames with t in [untilT, untilT + LATE] (localNow still stopped there)
	frozenHeld: number,
	stalledAnimated: number, -- frames that animated while localNow equalled the last animated frame's
	sumDt: number,
	travel: number, -- localNow(last animated frame) - localNow(first frame)
	maxDtAfter: number, -- biggest dt on the animated frames after the freeze
}

local function run(fps: number, tick: TickFn, endAt: number?): Result
	local frame = 1 / fps
	local serverEnd = endAt or (S + FREEZE) -- the server's real unfreeze (timeout = untilT)
	local untilT = S + FREEZE
	-- client mirror (GameClock's locals)
	local mirrorTotal, mirrorStart, mirrorUntil = 0, 0, 0
	local localFrozenTotal = 0
	local localFreezeAt: number? = nil
	local startArrived, endArrived = false, false
	local function arrive(t: number)
		if not startArrived and t >= S + LATE then
			startArrived = true
			mirrorStart, mirrorUntil = S, untilT
			localFreezeAt = t + OS_OFFSET
		end
		if not endArrived and t >= serverEnd + LATE then
			endArrived = true
			local newTotal = mirrorTotal + (serverEnd - S)
			local delta = newTotal - mirrorTotal
			mirrorTotal, mirrorStart, mirrorUntil = newTotal, 0, 0
			localFreezeAt = nil
			localFrozenTotal += math.max(0, delta)
		end
	end
	local function isFrozen(t: number): boolean
		return mirrorStart > 0 and t >= mirrorStart and t < mirrorUntil
	end
	local function localNow(t: number): number
		local o = t + OS_OFFSET
		local at = localFreezeAt
		if at then
			return o - localFrozenTotal - math.min(o - at, mirrorUntil - mirrorStart)
		end
		return o - localFrozenTotal
	end

	local r: Result = {
		stallHeld = 0,
		expectedStall = 0,
		frozenHeld = 0,
		stalledAnimated = 0,
		sumDt = 0,
		travel = 0,
		maxDtAfter = 0,
	}
	local t0 = S - 0.5 + 0.00071
	local firstNow: number? = nil
	local lastNow: number? = nil
	local lastAnimated: number? = nil
	local i = 0
	while true do
		local t = t0 + i * frame
		if t > untilT + 0.5 then
			break
		end
		i += 1
		arrive(t)
		local frozen = isFrozen(t)
		local now = localNow(t)
		firstNow = firstNow or now
		if endAt == nil and t >= untilT and t <= untilT + LATE then
			r.expectedStall += 1
		end
		local dt = tick(frozen, now, lastNow, frame)
		if dt == nil then
			if frozen then
				r.frozenHeld += 1
			else
				r.stallHeld += 1
			end
		else
			if lastAnimated ~= nil and now <= lastAnimated then
				r.stalledAnimated += 1
			end
			if t > serverEnd then
				r.maxDtAfter = math.max(r.maxDtAfter, dt)
			end
			r.sumDt += dt
			lastNow = now
			lastAnimated = now
		end
	end
	r.travel = (lastAnimated or 0) - (firstNow or 0)
	return r
end

return function(test)
	test("animTick table", function()
		local tick = PoseMath.animTick
		expect.equal(tick(true, 10, 9, 1 / 60), nil, "frozen -> hold")
		expect.equal(tick(true, 10, nil, 1 / 60), nil, "frozen, first frame -> hold")
		expect.equal(tick(false, 10, 10, 1 / 60), nil, "clock stalled (now == lastNow) -> hold")
		expect.equal(tick(false, 9.5, 10, 1 / 60), nil, "clock behind -> hold")
		expect.near(tick(false, 10.02, 10, 1 / 60) :: number, 0.02, 1e-9, "dt = now - lastNow")
		expect.near(tick(false, 10, nil, 1 / 60) :: number, 1 / 60, 1e-12, "first frame -> frameDt")
	end)

	test(
		"timeout freeze, attribute 0.08 s late: holds exactly the stall frames at 30 / 60 / 144 fps",
		function()
			for _, fps in { 30, 60, 144 } do
				local r = run(fps, PoseMath.animTick)
				local tag = `fps={fps}`
				expect.truthy(
					r.expectedStall >= math.floor(LATE * fps),
					`{tag}: the window has frames ({r.expectedStall})`
				)
				expect.equal(r.stallHeld, r.expectedStall, `{tag}: held frames in [untilT, untilT + 0.08]`)
				expect.equal(r.stalledAnimated, 0, `{tag}: no frame animates on a stalled clock`)
				expect.near(
					r.sumDt,
					r.travel + 1 / fps,
					1e-6,
					`{tag}: animated dts = the first frameDt + localNow's travel`
				)
				expect.truthy(
					r.maxDtAfter <= 1 / fps + 1e-6,
					`{tag}: no catch-up jump after the stall ({r.maxDtAfter})`
				)
				expect.truthy(r.frozenHeld > 0, `{tag}: the freeze itself holds`)
				print(
					`  R-138 {tag}: frozen held {r.frozenHeld}, stall held {r.stallHeld} (window {r.expectedStall})`
				)
			end
		end
	)

	test(
		"pick (server unfreezes at +0.5 s, attribute 0.08 s later): no stall holds, one time base",
		function()
			for _, fps in { 30, 60, 144 } do
				local r = run(fps, PoseMath.animTick, S + 0.5)
				local tag = `fps={fps}`
				expect.equal(r.stallHeld, 0, `{tag}: still frozen until the attribute, then localNow runs on`)
				expect.equal(r.stalledAnimated, 0, tag)
				expect.near(r.sumDt, r.travel + 1 / fps, 1e-6, tag)
				expect.truthy(r.maxDtAfter <= 1 / fps + 1e-6, `{tag}: no jump ({r.maxDtAfter})`)
			end
		end
	)

	test(
		"mutation: no stall check (the old frame-dt step) -> animates on a stalled clock at every fps",
		function()
			for _, fps in { 30, 60, 144 } do
				local r = run(fps, oldTick)
				expect.equal(r.stallHeld, 0, `fps={fps}`)
				expect.equal(
					r.stalledAnimated,
					r.expectedStall,
					`fps={fps}: every stall frame animated stalled`
				)
				expect.truthy(r.stalledAnimated > 0, `fps={fps}`)
			end
		end
	)

	test(
		"source: GameClock's client mirror is FreezeMirror; BodyAnimator and BotLocomotion step through animTick",
		function()
			local gc = fs.readFile("src/shared/GameClock.luau")
			for _, line in
				{
					"return FreezeMirror.localNow(mirror, t)",
					"return FreezeMirror.isFrozen(mirror, t)",
				}
			do
				expect.truthy(string.find(gc, line, 1, true) ~= nil, `GameClock: {line}`)
			end
			for _, path in
				{ "src/client/Controllers/BodyAnimator.luau", "src/client/Controllers/BotLocomotion.luau" }
			do
				local s = fs.readFile(path)
				expect.truthy(
					string.find(s, "PoseMath.animTick(GameClock.isFrozen(), now, last", 1, true) ~= nil,
					`{path}: animTick call`
				)
				local stepAt = string.find(s, "local function step(frameDt: number)", 1, true)
				expect.truthy(stepAt ~= nil, `{path}: step(frameDt)`)
				local body = string.sub(s, stepAt :: number, (stepAt :: number) + 1200)
				expect.truthy(
					string.find(body, "if GameClock.isFrozen() then", 1, true) == nil,
					`{path}: no bare freeze gate`
				)
			end
		end
	)
end
