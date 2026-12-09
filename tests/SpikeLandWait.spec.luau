--!strict
-- T-268 lane A B3 slice 1 (docs/research/PUBLISHED_ONLY_AUDIT.md B3): a remote bot's spike swing starts when its touch
-- arrives, so with lag, jitter or a short air it used to be cut by the landing edge before its contact / tuck ("bot spikes
-- dont even do the full animation"). Two client-only fixes, pure in PoseMath and wired in BodyAnimator:
--   1. the air fit budgets the touch's hit-stop: the post-contact keys fit in airLeft - hold (PoseMath.airBudget), so the
--      unfold (SpikeFollow) still lands Anim.SpikeLandMargin before touchdown with the hold spent at the contact key;
--   2. a touchdown that comes before the swing's unfold key holds the landing one-shot until the unfold
--      (PoseMath.keyLeft -> landingWait, <= Anim.SpikeLandWaitMax; landWaitStep per frame: land on the first frame at or
--      after it, drop on a new jump / a new shot, land at once when the swing ends).
-- Slice 2 (replicated touch time + the server's planned landing) is not here.

local Config = require("../src/shared/Config") :: any
local HitStop = require("../src/shared/HitStop")
local PoseMath = require("../src/shared/PoseMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")
local fs = require("@lune/fs")

local SPIKE = Config.Anim.OneShots.Spike
local FIT = SPIKE.FitToAir

local function keyTime(pose: string): number
	for _, k in SPIKE.Keys do
		if k.pose == pose then
			return k.t
		end
	end
	error(pose)
end
local CONTACT, UNFOLD = keyTime(FIT.Contact), keyTime(FIT.Unfold)

-- BodyAnimator.fitToAir's fit for a swing started airborne with `tLand` live s of air, its hit-stop `hold` live s
-- (`budget` false = the pre-B3 fit, the mutant). Returns the live s from the shot's start to its unfold key, the hold
-- spent standing at the contact key (HitStop.warp).
local function unfoldAt(tLand: number, hold: number, budget: boolean): number
	local toDef = SPIKE.Duration / math.max(Tune.get("Anim.OneShots.Spike.Duration"), 1e-3)
	local air = if budget then PoseMath.airBudget(tLand, hold) else tLand
	local keys = PoseMath.fitKeysToAir(
		SPIKE.Keys,
		CONTACT,
		UNFOLD,
		air * toDef,
		Tune.get("Anim.SpikeLandMargin") * toDef,
		Tune.get("Anim.SpikeFitMinScale")
	)
	local unfoldDef = UNFOLD
	for _, k in keys do
		if k.pose == FIT.Unfold then
			unfoldDef = k.t
		end
	end
	return unfoldDef / toDef + hold
end

-- One touchdown replayed frame by frame at `fps` (BodyAnimator.stepCharacter's edge branch + the waiting landing):
-- the swing reaches its unfold `d` s after the touchdown frame (d <= 0: already past it). Returns the frame (0 = the
-- touchdown frame) the landing one-shot starts on, or nil if it never starts within 1 s. `maxWait` = the cap.
local function landingFrame(fps: number, d: number, maxWait: number): number?
	local dt = 1 / fps
	local t0 = 10 -- the touchdown frame's clock
	local k = 1.7 -- any clock rate: keyLeft is in live s
	-- the swing's clock on the touchdown frame, so that its unfold key is d live s ahead
	local clock = UNFOLD - d * k
	local wait = PoseMath.landingWait(PoseMath.keyLeft(SPIKE.Keys, FIT.Unfold, clock, k), maxWait)
	if wait <= 0 then
		return 0
	end
	local untilAt = t0 + wait
	for f = 1, fps do
		local verdict = PoseMath.landWaitStep(t0 + f * dt, untilAt, false, true, false)
		if verdict == "land" then
			return f
		end
		expect.equal(verdict, "wait", `fps {fps} d {d} frame {f}`)
	end
	return nil
end

return function(test)
	test("airBudget: air left less the hold, never below 0", function()
		for _, r in
			{
				{ 0.2, 0.05, 0.15 },
				{ 0.2, nil, 0.2 },
				{ 0.2, 0, 0.2 },
				{ 0.2, -0.1, 0.2 }, -- a negative hold is no hold
				{ 0.03, 0.05, 0 },
				{ 0, 0.05, 0 },
			}
		do
			expect.near(PoseMath.airBudget(r[1], r[2]), r[3], 1e-12, `({r[1]}, {r[2]})`)
		end
	end)

	test("keyLeft: live s to the unfold key over the spike's keys", function()
		expect.near(PoseMath.keyLeft(SPIKE.Keys, FIT.Unfold, 0, 1), UNFOLD, 1e-12, "from 0 at k 1")
		expect.near(PoseMath.keyLeft(SPIKE.Keys, FIT.Unfold, 0, 2), UNFOLD / 2, 1e-12, "k 2 halves it")
		expect.near(
			PoseMath.keyLeft(SPIKE.Keys, FIT.Unfold, CONTACT, 1),
			UNFOLD - CONTACT,
			1e-12,
			"from the contact"
		)
		expect.equal(PoseMath.keyLeft(SPIKE.Keys, FIT.Unfold, UNFOLD, 1), 0, "at the key")
		expect.equal(PoseMath.keyLeft(SPIKE.Keys, FIT.Unfold, UNFOLD + 0.1, 1), 0, "past it")
		expect.equal(PoseMath.keyLeft(SPIKE.Keys, "NoSuchPose", 0, 1), 0, "no key: nothing to wait for")
		expect.truthy(PoseMath.keyLeft(SPIKE.Keys, FIT.Unfold, 0, 0) > 0, "k 0 stays finite")
	end)

	test("landingWait / landWaitStep: the rules", function()
		expect.equal(PoseMath.landingWait(0, 0.12), 0, "at the unfold: land now")
		expect.equal(PoseMath.landingWait(-0.01, 0.12), 0, "past it")
		expect.near(PoseMath.landingWait(0.05, 0.12), 0.05, 1e-12, "short of it: wait to it")
		expect.near(PoseMath.landingWait(0.5, 0.12), 0.12, 1e-12, "capped")
		expect.equal(PoseMath.landingWait(0.05, 0), 0, "cap 0 = the old cut")
		-- landWaitStep(now, untilAt, airborne, swingLive, shotNone)
		expect.equal(PoseMath.landWaitStep(1, 2, false, true, false), "wait", "before")
		expect.equal(PoseMath.landWaitStep(2, 2, false, true, false), "land", "at")
		expect.equal(PoseMath.landWaitStep(3, 2, false, true, false), "land", "after")
		expect.equal(PoseMath.landWaitStep(1, 2, true, true, false), "drop", "a new jump")
		expect.equal(
			PoseMath.landWaitStep(1, 2, false, false, false),
			"drop",
			"a new shot replaced the swing"
		)
		expect.equal(PoseMath.landWaitStep(1, 2, false, false, true), "land", "the swing ended early")
		expect.equal(PoseMath.landWaitStep(1, 2, true, false, true), "drop", "airborne wins")
	end)

	test(
		"touchdown -3..+3 frames around the unfold at 30 / 60 / 144: the landing starts within one frame of it",
		function()
			local maxWait = Tune.get("Anim.SpikeLandWaitMax")
			expect.truthy(maxWait > 0, "Anim.SpikeLandWaitMax > 0")
			for _, fps in { 30, 60, 144 } do
				local dt = 1 / fps
				for n = -3, 3 do
					local d = n * dt
					local f = landingFrame(fps, d, maxWait) :: number
					expect.truthy(f ~= nil, `fps {fps} n {n}: landed`)
					if d <= 0 then
						expect.equal(f, 0, `fps {fps} n {n}: past the unfold lands on the touchdown frame`)
					else
						-- the first frame at or after the unfold: never before it, never a frame late
						expect.truthy(f * dt >= d - 1e-9, `fps {fps} n {n}: not before the unfold ({f})`)
						expect.truthy((f - 1) * dt < d - 1e-9, `fps {fps} n {n}: not a frame late ({f})`)
					end
				end
				-- the cap: a swing 1 s short still lands by maxWait (one frame of rounding)
				local f = landingFrame(fps, 1, maxWait) :: number
				expect.truthy(
					f * dt >= maxWait - 1e-9 and (f - 1) * dt < maxWait - 1e-9,
					`fps {fps} capped ({f})`
				)
			end
		end
	)

	test("mutant: cap 0 (the old landing edge) cuts the swing before its unfold", function()
		for _, fps in { 30, 60, 144 } do
			local dt = 1 / fps
			for n = 1, 3 do
				expect.equal(
					landingFrame(fps, n * dt, 0),
					0,
					`fps {fps} n {n}: the old cut lands at touchdown`
				)
			end
		end
	end)

	test(
		"the air fit budgets the hit-stop: the unfold lands the margin before touchdown with the hold spent",
		function()
			local m = Tune.get("Anim.SpikeLandMargin")
			local default = HitStop.length(Config.Anim.HitStopFrames)
			local mutantLate = 0
			for _, hold in { default, HitStop.length(5) } do
				-- airs where the fit squeezes above its min scale (contact 0.1, unfold 0.5: from ~0.32 + hold); a shorter air
				-- clamps at SpikeFitMinScale and its unfold falls past touchdown: the landing wait above covers that case
				for _, tLand in { 0.45, 0.5, 0.55, 0.6 } do
					local at = unfoldAt(tLand, hold, true)
					expect.truthy(
						at <= tLand - m + 1e-9,
						`hold {hold} tLand {tLand}: unfold {at} <= {tLand - m}`
					)
					local old = unfoldAt(tLand, hold, false)
					if old > tLand - m + 1e-9 then
						mutantLate += 1
					end
				end
			end
			expect.truthy(mutantLate > 0, "mutant: the unbudgeted fit puts the unfold past the margin")
			-- no hold: the fit is the R-034 one unchanged
			for _, tLand in { 0.3, 0.4 } do
				expect.near(
					unfoldAt(tLand, 0, true),
					unfoldAt(tLand, 0, false),
					1e-12,
					`tLand {tLand} no hold`
				)
			end
		end
	)

	test("wiring pins (BodyAnimator)", function()
		local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		local function at(needle: string): number
			local i = string.find(src, needle, 1, true)
			expect.truthy(i ~= nil, needle)
			return i :: number
		end
		at("local tLand = PoseMath.airBudget(airLeft(st), if shot.stop then shot.stop.len else nil)")
		-- the remote stop is armed before the air fit inside startOneShot
		local start = at("local function startOneShot(")
		local stop = string.find(src, "shot.stop = newStop(shot, nil, frames, ground)", start, true) :: number
		local fit = string.find(src, "fitToAir(st, shot, def.FitToAir)", start, true) :: number
		expect.truthy(stop ~= nil and fit ~= nil and stop < fit, "stop armed before the fit")
		at('PoseMath.landingWait(unfoldLeft(st, now), Tune.get("Anim.SpikeLandWaitMax"))')
		at("PoseMath.landWaitStep(now, lw.untilAt, airborne, swing == lw.swing, swing == nil)")
		at("return PoseMath.keyLeft(shot.keys or shot.def.Keys, fit.Unfold, clock, k)")
		at("local clock = HitStop.warp(now - shot.start, shot.stop, k) * k")
		at("st.landWait = nil -- T-268 B3: and no waiting landing starts over it")
		local fieldsEnd = at("-- AnimCheckpoint:fields-end")
		local field = at('\t"landWait", -- T-268 B3')
		expect.truthy(field < fieldsEnd, "landWait is a checkpoint field")
	end)
end
