--!strict
-- T-043: contact feedback rules (volume / pitch per kind, bounce volume curve, puff sizes, echo dedupe).

local fs = require("@lune/fs")
local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local DeadBall = require("../src/shared/DeadBall")
local FeedbackMath = require("../src/shared/FeedbackMath")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local ME = 111
local OTHER = 222
-- T-226: the spike power ends read from Config (Spike.MaxSpeed 140 -> 194.13)
local LO, HI = Config.Spike.MinSpeed, Config.Spike.MaxSpeed
local MID = (LO + HI) / 2
local SPIKE_TIER = Config.Feedback.Impact.Speed.Spike
local SERVE_TIER = Config.Feedback.Impact.Speed.Serve -- R-222: the jump serve's
local SET_TIER = Config.Feedback.Impact.Speed.Set

return function(test)
	test("volume and pitch per kind (spec table), x master", function()
		local cases = {
			{ "Receive", 0.6, 1.0 },
			{ "Set", 0.5, 1.15 },
			{ "Spike", 0.9, 0.85 },
			{ "Feint", 0.4, 1.2 },
			{ "Block", 0.8, 0.9 },
			{ "Dive", 0.6, 1.0 },
			{ "Serve", 0.7, 1.06 }, -- T-187 item 1: the float serve is no longer silent
		}
		for _, c in cases do
			local v, p = FeedbackMath.touchSound(c[1], 1)
			expect.near(v, c[2], 1e-9, `{c[1]} volume`)
			expect.near(p, c[3], 1e-9, `{c[1]} pitch`)
		end
		local v = FeedbackMath.touchSound("Spike", 0.8)
		expect.near(v, 0.72, 1e-9, "Spike at master 0.8")
		expect.equal((FeedbackMath.touchSound("Receive", 0)), 0, "master 0 = silent")
		expect.near((FeedbackMath.touchSound("Receive", 5)), 0.6, 1e-9, "master clamped to 1")
		expect.equal((FeedbackMath.touchSound("Toss", 1)), 0, "unknown kind = silent")
	end)

	test("bounce volume: silent at <= 4, linear to the 0.7 cap at 20", function()
		expect.equal(FeedbackMath.bounceVolume(0, 1), 0, "0")
		expect.equal(FeedbackMath.bounceVolume(4, 1), 0, "4 -> 0")
		expect.near(FeedbackMath.bounceVolume(12, 1), 0.35, 1e-9, "12 -> half")
		expect.near(FeedbackMath.bounceVolume(20, 1), 0.7, 1e-9, "20 -> 0.7")
		expect.near(FeedbackMath.bounceVolume(60, 1), 0.7, 1e-9, "capped")
		expect.near(FeedbackMath.bounceVolume(20, 0.5), 0.35, 1e-9, "x master")
	end)

	test("puff sizes: 0.8 -> 3.0, spike x1.3", function()
		local a, b = FeedbackMath.puffSizes("Receive")
		expect.near(a, 0.8, 1e-9, "receive start")
		expect.near(b, 3.0, 1e-9, "receive end")
		a, b = FeedbackMath.puffSizes("Spike")
		expect.near(a, 1.04, 1e-9, "spike start")
		expect.near(b, 3.9, 1e-9, "spike end")
	end)

	-- T-187 item 2. Mutation notes: centre at the contact (old behaviour) -> the overlap rows fail; +vOut instead of -vOut
	-- -> the "behind" row fails; the START radius in place of the end radius -> the fallback row's distance check fails.
	test(
		"T-187: the puff sits behind the ball (along -vOut) and never covers it, even fully grown",
		function()
			local ballR = Config.Ball.Diameter / 2
			local contact = Vector3.new(3, 9, -4)
			for _, kind in { "Receive", "Set", "Spike", "Serve", "Block", "Dive", "Feint" } do
				local _, to = FeedbackMath.puffSizes(kind)
				for _, v in { Vector3.new(0, 30, 10), Vector3.new(40, -25, 0), Vector3.new(-3, 12, -60) } do
					local c = FeedbackMath.puffCentre(contact, v, kind, nil)
					expect.truthy((c - contact):Dot(v) < 0, `{kind}: behind the ball`)
					expect.near((c - contact).Unit:Dot(-v.Unit), 1, 1e-5, `{kind}: on the -vOut line`)
					-- the grown puff (end radius) clears the ball at the contact and every later sample (the ball leaves)
					for i = 0, 18 do
						local t = i / 100
						local ball = contact + v * t + Vector3.new(0, -0.5 * Config.Ball.Gravity * t * t, 0)
						local gap = (ball - c).Magnitude - ballR - to / 2
						expect.truthy(gap > 0, `{kind} t {t}: puff overlaps the ball by {-gap}`)
					end
				end
			end
		end
	)

	test(
		"T-187: a ball leaving at no speed puts the puff away from the viewer (fallback), else below",
		function()
			local contact = Vector3.new(0, 8, 0)
			local look = Vector3.new(0, 0, -1)
			local c = FeedbackMath.puffCentre(contact, Vector3.zero, "Set", look)
			expect.truthy((c - contact):Dot(look) > 0, "away from the camera")
			c = FeedbackMath.puffCentre(contact, nil, "Set", nil)
			expect.truthy(c.Y < contact.Y, "no direction at all: below")
			local _, to = FeedbackMath.puffSizes("Set")
			expect.near(
				(c - contact).Magnitude,
				Config.Ball.Diameter / 2 + to / 2 + Config.Feedback.PuffBehindGap,
				1e-5,
				"distance"
			)
		end
	)

	test("dedupe: the hitter's predicted touch suppresses its echo once; others play", function()
		local played = FeedbackMath.newPlayed()
		FeedbackMath.remember(played, 10.5)
		local echo = { toucher = ME, requestTime = 10.5 }
		expect.equal(FeedbackMath.shouldPlayTouch(echo, ME, played), false, "own echo skipped")
		expect.equal(
			FeedbackMath.shouldPlayTouch(echo, ME, played),
			true,
			"a second copy is not suppressed again"
		)
		expect.equal(
			FeedbackMath.shouldPlayTouch({ toucher = OTHER, requestTime = 10.5 }, ME, played),
			true,
			"another player's touch plays"
		)
		FeedbackMath.remember(played, 11)
		expect.equal(
			FeedbackMath.shouldPlayTouch({ toucher = OTHER, requestTime = 11 }, ME, played),
			true,
			"same time, other toucher plays"
		)
		expect.equal(
			FeedbackMath.shouldPlayTouch({ toucher = ME, requestTime = 12 }, ME, played),
			true,
			"own touch never predicted plays"
		)
	end)

	test("non-touch broadcasts never play (bounces, tape, drops, launches)", function()
		local played = FeedbackMath.newPlayed()
		expect.equal(
			FeedbackMath.shouldPlayTouch({ toucher = OTHER }, ME, played),
			false,
			"net bounce: no requestTime"
		)
		expect.equal(FeedbackMath.shouldPlayTouch({ requestTime = 3 }, ME, played), false, "no toucher")
		expect.equal(FeedbackMath.shouldPlayTouch({}, ME, played), false, "launch")
	end)

	test("remembered request times are bounded", function()
		local played = FeedbackMath.newPlayed()
		for i = 1, Config.Feedback.DedupeMemory + 5 do
			FeedbackMath.remember(played, i)
		end
		expect.equal(#played.times, Config.Feedback.DedupeMemory, "bounded")
		expect.equal(played.times[1], 6, "oldest dropped first")
	end)

	test("DeadBall counts floor impacts with the impact speed", function()
		local d = DeadBall.new(Vector3.new(5, BallSim.floorContactY(), 0), Vector3.new(0, -20, 0), 0)
		DeadBall.advanceTo(d, 0.05)
		expect.equal(d.impacts, 1, "first landing is an impact")
		expect.truthy(d.lastImpactSpeed >= 20, `impact speed {d.lastImpactSpeed}`)
		DeadBall.advanceTo(d, 10)
		expect.truthy(d.impacts >= 2, `bounces counted: {d.impacts}`)
		expect.truthy(d.lastImpactSpeed < 20, "later impacts slower")
	end)
	-- T-189 part 0. Mutation notes: the jitter clamp dropped -> the jitter 3 row exceeds 0.5 st; the Power ladder's
	-- HeavyPower gate dropped (u = p) -> the p 0.5 row != Soft; the +dB gain sign flipped -> the hard-dig row fails;
	-- the Grade term dropped -> the perfect-set row fails; the no-power path tiered -> the legacy row fails.
	local function st(pitch: number, base: number): number
		return 12 * math.log(pitch / base, 2)
	end
	test(
		"T-189: the spike thump rises with power: Soft below HeavyPower, to Heavy at 1, pitch to -2 st",
		function()
			local ladder = Config.Feedback.Tiers.Power.Spike
			local heavy = Config.Feedback.Tiers.HeavyPower
			local v0, p0 = FeedbackMath.touchSound("Spike", 1, 0)
			local v5 = FeedbackMath.touchSound("Spike", 1, 0.5)
			local v1, p1 = FeedbackMath.touchSound("Spike", 1, 1)
			expect.near(v0, ladder.Soft, 1e-12, "p 0 = Soft")
			expect.near(v5, ladder.Soft, 1e-12, "p 0.5 = Soft (below HeavyPower)")
			expect.near(v1, ladder.Heavy, 1e-12, "p 1 = Heavy")
			expect.near(st(p0, 0.85), 0, 1e-9, "no shift when soft")
			expect.near(st(p1, 0.85), ladder.HeavySemitones, 1e-9, "-2 st at p 1")
			local lastV, lastSt = -1, 1
			for i = 0, 20 do
				local v, p = FeedbackMath.touchSound("Spike", 1, i / 20)
				expect.truthy(v >= lastV, `volume never falls with power (p {i / 20})`)
				expect.truthy(st(p, 0.85) <= lastSt + 1e-12, "pitch moves toward HeavySemitones only")
				lastV, lastSt = v, st(p, 0.85)
			end
			local vh = FeedbackMath.touchSound("Spike", 1, heavy + 0.15)
			expect.truthy(vh > ladder.Soft and vh < ladder.Heavy, "between")
			expect.near((FeedbackMath.touchSound("Spike", 0.5, 1)), ladder.Heavy * 0.5, 1e-12, "x master")
			expect.near((FeedbackMath.touchSound("Spike", 1, 7)), ladder.Heavy, 1e-12, "power clamped")
		end
	)

	test("T-189: a hard dig is lower and louder (-3 st, +3 dB from 50 to 90 studs/s)", function()
		local soft, sp = FeedbackMath.touchSound("Receive", 1, 0.3, 40)
		local hard, hp = FeedbackMath.touchSound("Receive", 1, 0.3, 120)
		local mid, mp = FeedbackMath.touchSound("Receive", 1, 0.3, 70)
		expect.near(soft, 0.6, 1e-12, "soft receive = the flat volume")
		expect.near(sp, 1.0, 1e-12, "soft receive = the flat pitch")
		expect.near(hard, 0.6 * 10 ^ (3 / 20), 1e-9, "+3 dB")
		expect.near(st(hp, 1.0), -3, 1e-9, "-3 st")
		expect.near(st(mp, 1.0), -1.5, 1e-9, "half way")
		expect.truthy(mid > soft and mid < hard, "volume between")
		local _, dp = FeedbackMath.touchSound("Dive", 1, 0.3, 120)
		expect.near(st(dp, 1.0), -3, 1e-9, "a dive dig too")
		local _, bp = FeedbackMath.touchSound("Block", 1, 0.3, 120)
		expect.near(bp, 0.9, 1e-12, "a block isn't an Incoming kind")
	end)

	test("T-189: grade semitones (a perfect set rings +2 st) and the flat path is unchanged", function()
		local _, good = FeedbackMath.touchSound("Set", 1, 0.5, nil, "good")
		local _, perfect = FeedbackMath.touchSound("Set", 1, 0.5, nil, "perfect")
		expect.near(good, 1.15, 1e-12, "good: no shift")
		expect.near(st(perfect, 1.15), 2, 1e-9, "perfect +2 st")
		local _, sp = FeedbackMath.touchSound("Spike", 1, 0.5, nil, "perfect")
		expect.near(sp, 0.85, 1e-12, "no grade entry for the spike")
		for _, kind in { "Receive", "Set", "Spike", "Feint", "Block", "Dive", "Serve" } do
			local v, p = FeedbackMath.touchSound(kind, 1)
			local spec = (Config.Feedback.Kinds :: any)[kind]
			expect.equal(v, spec.Volume, `{kind}: no power = the flat volume`)
			expect.equal(p, spec.Pitch, `{kind}: no power = the flat pitch`)
		end
		expect.equal((FeedbackMath.touchSound("Toss", 1, 1, 100, "perfect", 1)), 0, "unknown kind silent")
	end)

	test("T-189: the random pitch spread is bounded at +-0.5 st and leaves the volume alone", function()
		local spread = Config.Feedback.Tiers.SpreadSemitones
		expect.equal(spread, 0.5, "§3: +-0.5 st")
		for _, kind in { "Receive", "Set", "Spike", "Block", "Serve" } do
			local v0, p0 = FeedbackMath.touchSound(kind, 1, 0.8, 60, "good", 0)
			for _, j in { -3, -1, -0.4, 0.25, 1, 3, 0 / 0 } do
				local v, p = FeedbackMath.touchSound(kind, 1, 0.8, 60, "good", j)
				local d = st(p, p0)
				expect.truthy(math.abs(d) <= spread + 1e-9, `{kind} jitter {j}: {d} st`)
				expect.equal(v, v0, `{kind} jitter {j}: volume`)
			end
			local _, hi = FeedbackMath.touchSound(kind, 1, 0.8, 60, "good", 1)
			local _, lo = FeedbackMath.touchSound(kind, 1, 0.8, 60, "good", -1)
			expect.near(st(hi, p0), spread, 1e-9, `{kind} +0.5 st at jitter 1`)
			expect.near(st(lo, p0), -spread, 1e-9, `{kind} -0.5 st at jitter -1`)
		end
	end)

	-- T-188 part 1: the touch impact tiers (GAMEFEEL_IMPACT_VFX §3 / §4) and the per-touch palette. Mutation notes in
	-- STATUS-A (remote reading the grade, early -> good, the uncapped R4 floor, cull < vs <=, the core kept white, the
	-- speed gate > vs >=, sparks rounded up).
	local LADDERS = {
		{ "Spike", { "perfect", "good", "late" } },
		{ "JumpServe", { "perfect", "good", "late" } },
		{ "Set", { "perfect", "good", "late" } },
		{ "Receive", { "perfect", "good", "late" } },
	}
	local FIELDS = { "holdFrames", "sparks", "life", "alpha", "flashFrames" }

	local function own(kind: string, grade: string?, speed: number?): FeedbackMath.ImpactTier
		return FeedbackMath.impactTier(kind, speed or 0, grade, true, 0) :: FeedbackMath.ImpactTier
	end

	test("T-188: within a kind perfect > good > late (size strictly, every other column >=)", function()
		for _, l in LADDERS do
			for i = 1, #l[2] - 1 do
				local a, b = own(l[1], l[2][i]), own(l[1], l[2][i + 1])
				expect.equal(a.tier, l[2][i], `{l[1]} {l[2][i]} row`)
				expect.truthy(a.size > b.size, `{l[1]} {l[2][i]} size > {l[2][i + 1]}`)
				for _, f in FIELDS do
					expect.truthy((a :: any)[f] >= (b :: any)[f], `{l[1]} {l[2][i]} {f} >= {l[2][i + 1]}`)
				end
			end
		end
		local stuff, soft = own("Block", "stuff"), own("Block", "soft")
		expect.truthy(
			stuff.size > soft.size and stuff.holdFrames > soft.holdFrames and stuff.sparks > soft.sparks,
			"stuff > soft"
		)
		expect.truthy(stuff.bothHold and not soft.bothHold, "a stuff holds the hitter too")
		local hard, light = own("Dive", nil, 95), own("Dive", nil, 40)
		expect.equal(hard.tier, "hard", "dive 95 = hard")
		expect.equal(light.tier, "soft", "dive 40 = soft")
		expect.truthy(hard.size > light.size and hard.holdFrames > light.holdFrames, "hard dive > soft dive")
		local late, float = own("JumpServe", "late"), own("Serve", "late")
		expect.truthy(
			late.size > float.size and late.holdFrames > float.holdFrames,
			"a jump serve's late row > a floater"
		)
	end)

	test("T-251: only the attack bursts; spike > jump serve > stuff; a set / receive never bursts", function()
		-- docs/art/vfx/pass3/PER_ACTION.md: the burst follows how much the touch changes the ball and matters
		local tops = { own("Spike", "perfect"), own("JumpServe", "perfect"), own("Block", "stuff") }
		for i = 1, #tops - 1 do
			local a, b = tops[i], tops[i + 1]
			expect.truthy(a.burst and b.burst, `{a.kind} / {b.kind} burst`)
			expect.truthy(a.size > b.size, `{a.kind} size > {b.kind}`)
			expect.truthy(a.holdFrames >= b.holdFrames, `{a.kind} hit-stop >= {b.kind}`)
		end
		expect.near(
			tops[1].size,
			12.65,
			1e-9,
			"spike perfect: 12.65 studs (T-270 N13; was 6.0, T-258 motion_v2)"
		)
		expect.near(tops[2].size, 4.4, 1e-9, "jump serve perfect: 4.4 (the old spike 5.5 x 0.8)")
		expect.equal(tops[1].sparks, 4, "spike perfect 4 fanned sparks (T-258 v2)")
		expect.equal(tops[1].linger, 0, "spike perfect: no lingering sparks (T-258 v2)")
		expect.equal(tops[1].holdFrames, 3, "spike perfect at p 0: floor(2 x 1.5) = 3 (T-188 part C)")
		expect.truthy(not tops[1].ring and not tops[1].floor, "T-258 v2: the spike perfect draws no rings")
		expect.truthy(tops[2].ring and not tops[2].floor, "jump serve perfect: the ring, no floor ring")
		local stuff = own("Block", "stuff")
		expect.truthy(stuff.band and stuff.ring and stuff.netRing, "stuff: the band + the net-plane ring")
		for _, kind in { "Set", "Feint", "Receive", "Dig", "Dive" } do
			for _, g in { "perfect", "good", "late" } do
				for _, isLocal in { true, false } do
					local t = FeedbackMath.impactTier(kind, 95, g, isLocal, 10) :: FeedbackMath.ImpactTier
					local at = `{kind} {g} local {isLocal}`
					expect.truthy(not t.burst and not t.floor, `{at}: no burst, no floor ring`)
					expect.equal(t.sparks, 0, `{at}: no sparks`)
					expect.equal(t.white, false, `{at}: no white`)
					local wantRing = kind ~= "Set" and kind ~= "Feint"
					expect.equal(t.ring, wantRing, `{at}: ring`)
					expect.equal(t.netRing, false, `{at}: across v_out`)
				end
			end
		end
		local soft = own("Block", "soft")
		expect.truthy(
			not soft.burst and soft.ring and soft.netRing,
			"soft block: the small net-plane ring only"
		)
		local float = own("Serve", "perfect")
		expect.truthy(float.burst and not float.ring and float.size <= 0.9, "the floater: one 0.9-stud pop")
		-- T-251 slice 2 / T-256 item 2: the touch-only layer counts (own, then every other player)
		local COUNTS = {
			-- kind, grade, speed, own { glints, puffs, dust, linger }, remote
			{ "Set", "perfect", 60, { 2, 0, 0, 0 }, { 0, 0, 0, 0 } },
			{ "Set", "good", 50, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } },
			{ "Feint", "perfect", 200, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } }, -- a feint on the set rows: nothing
			{ "Receive", "perfect", 95, { 0, 2, 0, 0 }, { 0, 0, 0, 0 } },
			{ "Receive", "good", 60, { 0, 2, 0, 0 }, { 0, 0, 0, 0 } },
			{ "Receive", "late", 30, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } },
			{ "Dive", nil, 95, { 0, 0, 4, 0 }, { 0, 0, 3, 0 } },
			{ "Dive", nil, 30, { 0, 0, 4, 0 }, { 0, 0, 3, 0 } },
			{ "Spike", "perfect", 200, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } }, -- T-258 v2: no lingering on the spike
			{ "Spike", "good", 130, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } },
			{ "Spike", "late", 0, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } },
			{ "JumpServe", "perfect", 200, { 0, 0, 0, 3 }, { 0, 0, 0, 0 } },
			{ "Block", "stuff", 0, { 0, 0, 0, 3 }, { 0, 0, 0, 0 } },
			{ "Block", "soft", 0, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } },
			{ "Serve", nil, 100, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } },
		}
		for _, c in COUNTS do
			for i, isLocal in { true, false } do
				local t = FeedbackMath.impactTier(c[1], c[3], c[2], isLocal, 10) :: FeedbackMath.ImpactTier
				local want = c[3 + i]
				local got = { t.glints, t.puffs, t.dust, t.linger }
				for j = 1, 4 do
					expect.equal(got[j], want[j], `{c[1]} {c[2] or ""} local {isLocal}: count {j}`)
				end
				if isLocal then
					expect.near(t.scale, 1, 1e-9, `{c[1]}: own scale 1`)
				else
					-- <= 1: the MinPixels floor may lift a tiny row (the set's 0.35) back to its own size
					expect.truthy(t.scale > 0 and t.scale <= 1, `{c[1]}: remote scale {t.scale} in (0, 1]`)
					if c[1] == "Dive" then
						expect.near(t.scale, 0.6, 1e-9, "a remote dive: the Remote Scale 0.6")
					end
				end
			end
		end
	end)

	test(
		"T-188 / T-251: spike perfect, jump serve perfect, block stuff are white, only the own touch flashes",
		function()
			for kind, rows in Config.Feedback.Impact.Rows :: any do
				for tier in rows do
					local grade = tier
					-- R-222: the Serve table's graded rows are the jump serve's; a "Serve" touch is the floater
					local k = if kind == "Serve" and tier ~= "float" then "JumpServe" else kind
					local t = FeedbackMath.impactTier(k, 0, grade, true, 0) :: FeedbackMath.ImpactTier
					if kind ~= "Block" and kind ~= "Dive" then
						expect.equal(t.tier, tier, `{kind} {tier} reached`)
					end
					local white = (kind == "Spike" and t.tier == "perfect")
						or (kind == "Serve" and t.tier == "perfect") -- T-251: the jump serve is spike class
						or (kind == "Block" and t.tier == "stuff")
					expect.equal(t.white, white, `{kind} {t.tier} white`)
					local r = FeedbackMath.impactTier(k, 0, grade, false, 10) :: FeedbackMath.ImpactTier
					expect.equal(r.white, false, `{kind} {tier} remote never white`)
					expect.equal(r.flashFrames, 0, `{kind} {tier} remote never flashes`)
					expect.equal(r.flashFill, 1, `{kind} {tier} remote fill clear`)
				end
			end
			expect.equal(own("Spike", "perfect").flashFrames, 2, "own spike perfect flashes 2 frames")
			expect.equal(own("Spike", "late").flashFrames, 0, "spike late: no flash")
		end
	)

	test(
		"T-188 / T-251: remote <= local on every column, size x the row's Remote.Scale, alpha x0.8 / x0.6",
		function()
			local kinds = { "Spike", "Feint", "Block", "Serve", "JumpServe", "Set", "Receive", "Dig", "Dive" }
			local speeds = { 0, 40, 50, 60, 89.9, 90, 95, 115, 140 }
			local dists = { 0, 5, 20, 45, 80, 90 }
			for _, kind in kinds do
				for _, v in speeds do
					local mine = FeedbackMath.impactTier(kind, v, nil, true, 0) :: FeedbackMath.ImpactTier
					for _, d in dists do
						for _, mate in { false, true } do
							local r =
								FeedbackMath.impactTier(kind, v, nil, false, d, mate) :: FeedbackMath.ImpactTier
							local at = `{kind} v {v} d {d} mate {mate}`
							expect.equal(r.tier, mine.tier, `{at}: same speed tier`)
							expect.truthy(r.size <= mine.size + 1e-9, `{at}: size`)
							expect.truthy(
								r.alpha <= mine.alpha and r.sparks <= mine.sparks,
								`{at}: alpha / sparks`
							)
							expect.truthy(r.visible, `{at}: visible inside the cull`)
						end
					end
				end
			end
			local s = own("Spike", "good")
			local good = (SPIKE_TIER.Top + SPIKE_TIER.Mid) / 2 -- R-221: inside the public "good" band
			local near = FeedbackMath.impactTier("Spike", good, nil, false, 1) :: FeedbackMath.ImpactTier
			local mate =
				FeedbackMath.impactTier("Spike", good, nil, false, 1, true) :: FeedbackMath.ImpactTier
			local rs = (Config.Feedback.Impact.Rows :: any).Spike
			expect.near(near.size, s.size * rs.good.Remote.Scale, 1e-9, "other: x Remote.Scale (0.55)")
			expect.near(near.alpha, 0.6, 1e-9, "other x0.6 alpha")
			expect.near(
				mate.size,
				s.size * rs.good.Remote.Scale,
				1e-9,
				"teammate: the same Remote.Scale (T-251)"
			)
			expect.near(mate.alpha, 0.8, 1e-9, "teammate x0.8 alpha")
			expect.near(near.life, rs.good.Remote.Life, 1e-9, "other: Remote.Life 0.18 s")
			expect.equal(near.sparks, 2, "5 sparks -> 2 (half, rounded down)")
			expect.equal(mate.sparks, 2, "a teammate's sparks are halved too")
			-- T-251: the Remote sub-row's fields replace the row's; T-270: the spike perfect is a Same row (N13 "others =
			-- same"): every other viewer gets the own row whole (its own sparks, life, ink, size, alpha, the white core)
			local top =
				FeedbackMath.impactTier("Spike", SPIKE_TIER.Top, nil, false, 1) :: FeedbackMath.ImpactTier
			local mine = own("Spike", "perfect")
			expect.equal(rs.perfect.Remote, nil, "T-270: spike perfect has no Remote sub-row")
			expect.equal(top.tier, "perfect", "remote at Top: the perfect row")
			for _, f in
				{
					"sparks",
					"life",
					"ink",
					"inkFleck", -- A-279
					"size",
					"alpha",
					"white",
					"burst",
					"ring",
					"floor",
					"scale",
					"same",
				}
			do
				expect.equal((top :: any)[f], (mine :: any)[f], `T-270 Same: remote spike perfect {f} = own`)
			end
			expect.truthy(top.white and top.same, "T-270: the remote viewer gets the white core")
			-- A-279: spec.md layer 13's "7 big tongues + 9 flecks" (was the export's merged 16), every viewer alike
			expect.truthy(
				mine.ink == 7 and mine.inkFleck == 9 and top.ink == 7 and top.inkFleck == 9,
				"A-279: own and remote spike perfect: 7 tongues + 9 flecks"
			)
			expect.equal(own("Spike", "good").inkFleck, 0, "A-279: spike good draws no flecks")
			expect.equal(own("Block", "stuff").inkFleck, 0, "A-279: the stuff keeps its 2 ink, no flecks")
			for _, mate in { false, true } do
				local far =
					FeedbackMath.impactTier("Spike", SPIKE_TIER.Top, nil, false, 80, mate) :: FeedbackMath.ImpactTier
				expect.near(far.size, mine.size, 1e-9, `T-270 Same: 80 studs off (mate {mate}) the own size`)
				expect.near(far.alpha, mine.alpha, 1e-9, `T-270 Same: mate {mate} alpha 1`)
			end
			-- the hitter's own body flash stays the hitter's; a non-Same row keeps its Remote (spike good x0.55)
			expect.equal(top.flashFrames, 0, "T-270 Same: no body flash on another viewer's screen")
			expect.equal(near.same, false, "spike good is not a Same row")
		end
	)

	test(
		"R-221: the public spike tiers keep T-188's charge shares on the T-226 spike (real speed, from Config)",
		function()
			-- a full-power spike's REAL outgoing speed at `charge` (the remote path's |vOut|: TouchMath.spikeVelocity)
			local function real(charge: number): number
				return BallSim.ballSpeed(TouchMath.spikeSpeed(charge))
			end
			local function remote(charge: number): string
				local t =
					FeedbackMath.impactTier("Spike", real(charge), nil, false, 10) :: FeedbackMath.ImpactTier
				return t.tier
			end
			-- T-188 put Top at charge 0.941 (115 on the 60..140 spike) and Mid at 0.574 (90)
			local cases = {
				{ 1, "perfect" },
				{ 0.95, "perfect" },
				{ 0.93, "good" },
				{ 0.58, "good" },
				{ 0.56, "late" },
				{ 0, "late" },
			}
			for _, c in cases do
				expect.equal(remote(c[1]), c[2], `remote spike at charge {c[1]} ({real(c[1])} studs/s)`)
			end
			-- the Config values sit on those shares (0.05 = the 1-decimal rounding)
			local s = Config.Ball.TimeScale
			for name, old in { Top = 115, Mid = 90 } do
				local c = (old / s - 60) / (140 - 60)
				expect.near((SPIKE_TIER :: any)[name], real(c), 0.05, `Spike {name} = the charge share {c}`)
			end
		end
	)

	test("R-222: impactKind maps a jump serve to JumpServe; every other touch keeps its kind", function()
		expect.equal(FeedbackMath.impactKind("Spike", true), "JumpServe", "Spike + serve -> JumpServe")
		expect.equal(FeedbackMath.impactKind("Spike", nil), "Spike", "Spike + nil -> Spike")
		expect.equal(FeedbackMath.impactKind("Spike", false), "Spike", "Spike + false -> Spike")
		expect.equal(FeedbackMath.impactKind("Serve", true), "Serve", "the floater stays Serve")
		expect.equal(FeedbackMath.impactKind("Serve", nil), "Serve", "Serve -> Serve")
		expect.equal(FeedbackMath.impactKind("Set", nil), "Set", "Set -> Set")
		expect.equal(FeedbackMath.impactKind("Feint", true), "Feint", "a feint on the toss keeps Feint")
	end)

	test(
		"R-222: the floater is always the float row; a jump serve reads the Serve rows by grade / speed",
		function()
			local floatRow = (Config.Feedback.Impact.Rows :: any).Serve.float
			for _, g in { "perfect", "good", "late", "early" } do
				local t = own("Serve", g, 140)
				expect.equal(t.tier, "float", `own floater grade {g} -> float`)
				expect.near(t.size, floatRow.Size, 1e-9, `own floater {g}: the 0.9-stud pop`)
			end
			for _, v in { 0, 60, 200 } do
				local r = FeedbackMath.impactTier("Serve", v, nil, false, 10) :: FeedbackMath.ImpactTier
				expect.equal(r.tier, "float", `remote floater at {v} -> float`)
			end
			-- a jump serve: a full-power spike on the toss, REAL outgoing speed (the remote path's |vOut|)
			local function real(charge: number): number
				return BallSim.ballSpeed(TouchMath.spikeSpeed(charge))
			end
			for _, c in { { 0.66, "perfect" }, { 0.64, "good" }, { 0.36, "good" }, { 0.34, "late" } } do
				local r = FeedbackMath.impactTier(
					FeedbackMath.impactKind("Spike", true),
					real(c[1]),
					nil,
					false,
					10
				) :: FeedbackMath.ImpactTier
				expect.equal(r.kind, "Serve", `jump serve at charge {c[1]}: the Serve rows`)
				expect.equal(r.tier, c[2], `remote jump serve at charge {c[1]} ({real(c[1])} studs/s)`)
			end
			local good = own("JumpServe", "good", 0)
			expect.equal(good.tier, "good", "own jump serve graded good")
			expect.near(
				good.size,
				(Config.Feedback.Impact.Rows :: any).Serve.good.Size,
				1e-9,
				"the Serve good row"
			)
			expect.near(good.size, 3.3, 1e-9, "Size 3.3 studs (T-251: 4.4 x 3 / 4)")
			expect.equal(good.white, false, "no white core on a jump serve")
			-- the remote jump serve's hold is the Serve row's (3 / 2 / 2 own), not the spike's power hold
			expect.equal(
				FeedbackMath.holdFrames("JumpServe", "perfect", 0, "own"),
				3,
				"jump serve perfect hold 3"
			)
			expect.equal(FeedbackMath.holdFrames("JumpServe", "late", 0, "own"), 2, "jump serve late hold 2")
			-- the Config values sit on the shares (0.05 = the 1-decimal rounding)
			local s = Config.Ball.TimeScale
			for name, old in { Top = 95, Mid = 75 } do
				local c = (old / s - 60) / (140 - 60)
				expect.near((SERVE_TIER :: any)[name], real(c), 0.05, `Serve {name} = the charge share {c}`)
			end
		end
	)

	test("R-222: the public set tiers sit on T-188's charge shares in real speed (the level set)", function()
		local function real(charge: number): number
			return BallSim.ballSpeed(TouchMath.setSpeed(charge, 0))
		end
		for _, c in { { 0.73, "perfect" }, { 0.70, "good" }, { 0.40, "good" }, { 0.37, "late" } } do
			local r = FeedbackMath.impactTier("Set", real(c[1]), nil, false, 10) :: FeedbackMath.ImpactTier
			expect.equal(r.tier, c[2], `remote set at charge {c[1]} ({real(c[1])} studs/s)`)
		end
		-- T-188 put Top / Mid at Config-unit shares 0.7176 / 0.3854 of the old 33.4..63.5 set
		for name, old in { Top = 55, Mid = 45 } do
			local c = (old - 33.4) / (63.5 - 33.4)
			expect.near((SET_TIER :: any)[name], real(c), 0.05, `Set {name} = the charge share {c}`)
		end
	end)

	test("T-188: R4 cull past 90 studs (remote only) and the 24 px floor, capped at the own size", function()
		local at90 = FeedbackMath.impactTier("Spike", 128, nil, false, 90) :: FeedbackMath.ImpactTier
		local past = FeedbackMath.impactTier("Spike", 128, nil, false, 90.01) :: FeedbackMath.ImpactTier
		expect.truthy(at90.visible and not past.visible, "visible at 90, culled at 90.01")
		expect.truthy(
			(FeedbackMath.impactTier("Spike", 128, "perfect", true, 500) :: FeedbackMath.ImpactTier).visible,
			"own: never culled"
		)
		-- floor = 24 x 2 d tan(fov / 2) / 1080 studs at the default FOV setting (T-255 part C: 80, was 70): at 80 studs
		-- 2.983 (2.489 at 70) > the remote good spike's 4.1 x 0.55 = 2.255 (T-251)
		local floor80 = 24 * 2 * 80 * math.tan(math.rad(Config.Settings.Defaults.FieldOfView / 2)) / 1080
		expect.near(floor80, 2.983465, 1e-5, "the 80-degree reference camera")
		local far = FeedbackMath.impactTier("Spike", 128, nil, false, 80) :: FeedbackMath.ImpactTier
		expect.near(far.size, floor80, 1e-9, "a far remote burst keeps 24 px")
		local setFar = FeedbackMath.impactTier("Set", 30, nil, false, 80) :: FeedbackMath.ImpactTier
		expect.near(
			setFar.size,
			(Config.Feedback.Impact.Rows :: any).Set.late.Size,
			1e-9,
			"the floor never grows a burst past the own size"
		)
	end)

	test(
		"T-188: R5 a remote tier reads the speed only; the own grade wins over the speed; early = late",
		function()
			for _, g in { "perfect", "good", "late", "early" } do
				for _, v in { 20, 100, 130 } do
					local a = FeedbackMath.impactTier("Spike", v, g, false, 10) :: FeedbackMath.ImpactTier
					local b = FeedbackMath.impactTier("Spike", v, nil, false, 10) :: FeedbackMath.ImpactTier
					expect.equal(a.tier, b.tier, `remote grade {g} at {v} ignored`)
					local o = FeedbackMath.impactTier("Spike", v, g, true, 0) :: FeedbackMath.ImpactTier
					expect.equal(o.tier, if g == "early" then "late" else g, `own grade {g} at {v}`)
				end
			end
			-- the public speed gates (>= Top / >= Mid)
			local cases = {
				{ "Spike", SPIKE_TIER.Top, "perfect" },
				{ "Spike", SPIKE_TIER.Top - 0.1, "good" },
				{ "Spike", SPIKE_TIER.Mid, "good" },
				{ "Spike", SPIKE_TIER.Mid - 0.1, "late" },
				{ "Set", SET_TIER.Top, "perfect" },
				{ "Set", SET_TIER.Top - 0.1, "good" },
				{ "Set", SET_TIER.Mid, "good" },
				{ "Set", SET_TIER.Mid - 0.1, "late" },
				{ "JumpServe", SERVE_TIER.Top, "perfect" },
				{ "JumpServe", SERVE_TIER.Mid - 0.1, "late" },
				{ "Receive", 49.9, "late" },
				{ "Dive", 90, "hard" },
				{ "Dive", 89.9, "soft" },
			}
			for _, c in cases do
				expect.equal(own(c[1], nil, c[2]).tier, c[3], `{c[1]} at {c[2]}`)
			end
			expect.equal(
				own("Spike", "bogus", SPIKE_TIER.Top + 10).tier,
				"perfect",
				"an unknown grade falls back to the speed"
			)
			expect.equal(own("Spike", nil, 0 / 0).tier, "late", "NaN speed -> the bottom row")
			expect.equal(
				own("Block", nil, 140).tier,
				"soft",
				"Block: no qualifier = soft, whatever the speed"
			)
			expect.equal(
				own("Serve", "perfect", 140).tier,
				"float",
				"R-222: an own floater is float, grade ignored"
			)
			expect.equal(
				(FeedbackMath.impactTier("Serve", 200, nil, false, 10) :: FeedbackMath.ImpactTier).tier,
				"float",
				"R-222: a remote floater at 200 is float (public)"
			)
			expect.equal(FeedbackMath.impactTier("Toss", 50, nil, true, 0), nil, "not a touch -> nil")
		end
	)

	test(
		"T-188: kinds map to rows and palettes (Feint: set rows, spike colours; Dig / Dive: receive colours)",
		function()
			local cases = {
				{ "Spike", "Spike", "Spike" },
				{ "Feint", "Set", "Spike" },
				{ "Block", "Block", "Block" },
				{ "Serve", "Serve", "Serve" },
				{ "JumpServe", "Serve", "Serve" },
				{ "Set", "Set", "Set" },
				{ "Receive", "Receive", "Receive" },
				{ "Dig", "Receive", "Receive" },
				{ "Dive", "Dive", "Receive" },
			}
			for _, c in cases do
				local t = own(c[1], nil, 60)
				expect.equal(t.kind, c[2], `{c[1]} rows`)
				expect.equal(t.palette, c[3], `{c[1]} palette`)
				expect.truthy(
					(Config.Feedback.Impact.Palette :: any)[t.palette] ~= nil,
					`{c[1]} palette exists`
				)
			end
		end
	)

	local function hex(h: string): { number }
		return {
			tonumber(string.sub(h, 1, 2), 16) :: number,
			tonumber(string.sub(h, 3, 4), 16) :: number,
			tonumber(string.sub(h, 5, 6), 16) :: number,
		}
	end

	test("T-188: the palette is the human's table (7:20 AM Dec 5); set is mint, never gold", function()
		local want = {
			Spike = { "FFFFFF", "FFE0F4", "FF5FC8", "9B4DFF" },
			Block = { "FFFFFF", "D8F8FF", "3FD0FF", "1E6BFF" },
			Receive = { "FFFFFF", "FFE6CC", "FF9A3C", "D2452A" },
			Set = { "FFFFFF", "DDFFF0", "3FE0A0", "129C6A" },
			Serve = { "FFFFFF", "F2F6FF", "B9C8FF", "7487C8" },
		}
		local roles = { "Core", "Inner", "Mid", "Outer" }
		for name, hexes in want do
			local pal = (Config.Feedback.Impact.Palette :: any)[name]
			for i, role in roles do
				local c, w = pal[role], hex(hexes[i])
				expect.truthy(c[1] == w[1] and c[2] == w[2] and c[3] == w[3], `{name} {role} = #{hexes[i]}`)
			end
		end
		for _, role in { "Inner", "Mid", "Outer" } do
			local c = Config.Feedback.Impact.Palette.Set[role]
			expect.truthy(not (c[1] > 180 and c[2] > 130 and c[3] < 110), `set {role} is not gold`)
		end
	end)

	test(
		"T-188: impactColors swaps every spike impact layer's colours by role; non-white cores take the inner",
		function()
			local spike = Config.Feedback.Impact.Palette.Spike
			local function isSpikeColour(k: { number }): boolean
				for _, c in spike :: any do
					if k[2] == c[1] and k[3] == c[2] and k[4] == c[3] then
						return true
					end
				end
				return false
			end
			local count = 0
			for _, layer in Config.Anim.Fx.Layers.Spike :: any do
				if layer.EmitAt >= 0 then
					for _, k in layer.Color do
						expect.truthy(isSpikeColour(k), `{layer.Name} key {k[1]} is a spike palette colour`)
						count += 1
					end
					local same = FeedbackMath.impactColors(layer.Color, "Spike", true)
					for i, k in layer.Color do
						for j = 1, 4 do
							expect.equal(same[i][j], k[j], `{layer.Name} spike + white = unchanged`)
						end
					end
				end
			end
			expect.truthy(count >= 10, "checked the impact layers' keys")
			local keys = {
				{ 0, 255, 255, 255 },
				{ 0.2, 255, 224, 244 },
				{ 0.5, 255, 95, 200, 0.4 },
				{ 1, 155, 77, 255 },
				{ 1, 1, 2, 3 },
			}
			local block = FeedbackMath.impactColors(keys, "Block", true)
			local bp = Config.Feedback.Impact.Palette.Block
			expect.equal(block[1][2] + block[1][3] + block[1][4], 765, "white core kept white")
			expect.truthy(
				block[2][2] == bp.Inner[1] and block[2][3] == bp.Inner[2] and block[2][4] == bp.Inner[3],
				"inner -> block inner"
			)
			expect.truthy(
				block[3][2] == bp.Mid[1] and block[3][4] == bp.Mid[3] and block[3][5] == 0.4,
				"mid -> block mid, 5th field kept"
			)
			expect.truthy(block[4][2] == bp.Outer[1] and block[4][3] == bp.Outer[2], "outer -> block outer")
			expect.truthy(block[5][2] == 1 and block[5][4] == 3, "another colour is kept")
			expect.equal(block[3][1], 0.5, "times kept")
			local dull = FeedbackMath.impactColors(keys, "Set", false)
			local sp = Config.Feedback.Impact.Palette.Set
			expect.truthy(
				dull[1][2] == sp.Inner[1] and dull[1][3] == sp.Inner[2] and dull[1][4] == sp.Inner[3],
				"non-white core -> the inner colour"
			)
			expect.equal(keys[1][2], 255, "the input keys are not changed")
		end
	)
	-- T-188 part C (GAMEFEEL_CASE_STUDIES §3): the hold by power x grade, per viewer; the block outcomes; anti-mash; the
	-- two-layer confirmation; the public perfect marker. Mutation notes (each seen failing, then reverted; 2026-12-05):
	--   (c1) the spike hold without Hold.Cap: the p 1 perfect row gets 7.
	--   (c2) baseHold ignoring g (g = 1 always): the perfect / late columns fail.
	--   (c3) viewerScale with Remote and Teammate swapped: the viewer row fails (teammate 3, remote 4).
	--   (c4) mashGrade with `<=` MashWindow: the 0.25 s row caps.
	--   (c5) confirmLayers with `<` EchoLate: the 0.15 s row loses the sparkle.
	--   (c6) publicMarker shown to "remote": the opponent row fails.
	--   (c7) blockOutcome without the facing check (any downward ball = stuff): the "down, back over the blocker" row fails.
	--   (c8) the receive hold without the incoming weight (w = 1): the incoming 40 row holds.
	test("T-188 part C: spike hold = floor((2 + 3p) x g), cap 6; early = late", function()
		-- speed -> p: MinSpeed -> 0, the middle -> 0.5, MaxSpeed -> 1 (T-226: 60 / 127.065 / 194.13; was 60 / 100 / 140)
		local rows = {
			{ LO, { perfect = 3, good = 2, late = 1 } },
			{ MID, { perfect = 5, good = 3, late = 2 } },
			{ HI, { perfect = 6, good = 5, late = 3 } },
		}
		for _, r in rows do
			for grade, want in r[2] :: { [string]: number } do
				expect.equal(
					FeedbackMath.holdFrames("Spike", grade, r[1], "own"),
					want,
					`spike {r[1]} {grade}`
				)
			end
			expect.equal(
				FeedbackMath.holdFrames("Spike", "early", r[1], "own"),
				(r[2] :: any).late,
				`spike {r[1]} early = late`
			)
		end
		expect.near(FeedbackMath.spikePower(0 / 0), 0, 1e-9, "NaN speed -> p 0")
		expect.near(FeedbackMath.spikePower(500), 1, 1e-9, "clamped at 1")
		local own = FeedbackMath.impactTier("Spike", HI, "perfect", true, 0) :: FeedbackMath.ImpactTier
		expect.equal(own.holdFrames, 6, "impactTier carries the hold")
	end)

	test(
		"T-188 part C: the viewer's factor (own 1, teammate x0.75, remote / spectator x0.5, rounded down)",
		function()
			expect.equal(FeedbackMath.holdFrames("Spike", "perfect", HI, "own"), 6, "own 6")
			expect.equal(
				FeedbackMath.holdFrames("Spike", "perfect", HI, "teammate"),
				4,
				"teammate floor(4.5)"
			)
			expect.equal(FeedbackMath.holdFrames("Spike", "perfect", HI, "remote"), 3, "remote 3")
			expect.equal(
				FeedbackMath.holdFrames("Spike", "perfect", HI, "spectator"),
				3,
				"spectator = remote"
			)
			local mate = FeedbackMath.impactTier("Spike", HI, nil, false, 10, true) :: FeedbackMath.ImpactTier
			local other = FeedbackMath.impactTier("Spike", HI, nil, false, 10) :: FeedbackMath.ImpactTier
			expect.equal(mate.holdFrames, 4, "impactTier teammate (perfect by speed)")
			expect.equal(other.holdFrames, 3, "impactTier remote")
			for _, kind in { "Spike", "Set", "Receive", "Dig", "Dive", "Serve", "JumpServe", "Block" } do
				for _, v in { 0, 50, 70, 90, 115, 140 } do
					for _, g in { "perfect", "good", "late" } do
						local o = FeedbackMath.holdFrames(kind, g, v, "own")
						local t = FeedbackMath.holdFrames(kind, g, v, "teammate")
						local r = FeedbackMath.holdFrames(kind, g, v, "remote")
						expect.truthy(
							o >= t and t >= r and r >= 0 and o <= 6,
							`{kind} {g} {v}: own >= mate >= remote`
						)
					end
				end
			end
		end
	)

	test(
		"T-188 part C: set holds only on perfect; receive / dig / dive by incoming weight x g (digger only)",
		function()
			expect.equal(FeedbackMath.holdFrames("Set", "perfect", 50, "own"), 1, "set perfect 1")
			expect.equal(FeedbackMath.holdFrames("Set", "good", 63, "own"), 0, "set good 0")
			expect.equal(FeedbackMath.holdFrames("Set", "late", 63, "own"), 0, "set late 0")
			expect.equal(
				FeedbackMath.holdFrames("Set", "perfect", 50, "teammate"),
				0,
				"a teammate's set: floor(0.75)"
			)
			for _, kind in { "Receive", "Dig", "Dive" } do
				for _, g in { "perfect", "good", "late" } do
					expect.equal(
						FeedbackMath.holdFrames(kind, g, 40, "own"),
						0,
						`{kind} {g}: soft ball, no hold`
					)
					expect.equal(
						FeedbackMath.holdFrames(kind, g, 0 / 0, "own"),
						0,
						`{kind} {g}: NaN, no hold`
					)
				end
				expect.equal(FeedbackMath.holdFrames(kind, "perfect", 90, "own"), 3, `{kind} hard perfect`)
				expect.equal(FeedbackMath.holdFrames(kind, "good", 90, "own"), 2, `{kind} hard good`)
				expect.equal(FeedbackMath.holdFrames(kind, "late", 90, "own"), 1, `{kind} hard late`)
				expect.equal(FeedbackMath.holdFrames(kind, "good", 70, "own"), 1, `{kind} 70 good (w 0.5)`)
				expect.equal(FeedbackMath.holdFrames(kind, "late", 70, "own"), 0, `{kind} 70 late`)
			end
			local mine = FeedbackMath.impactTier("Receive", 95, "perfect", true, 0) :: FeedbackMath.ImpactTier
			expect.equal(mine.holdFrames, 3, "impactTier receive")
			expect.equal(mine.spikerHold, 0, "no spiker hold from a dig")
		end
	)

	test("T-188 part C: block holds stuff 3 / 5, soft 2 / 0, joust 4 / 4, per body's viewer", function()
		local function both(o: string, bv: string, sv: string): string
			local b, s = FeedbackMath.blockHolds(o, bv, sv)
			return `{b}/{s}`
		end
		expect.equal(both("stuff", "own", "own"), "3/5", "stuff")
		expect.equal(both("soft", "own", "own"), "2/0", "soft")
		expect.equal(both("joust", "own", "own"), "4/4", "joust")
		expect.equal(both("stuff", "remote", "teammate"), "1/3", "stuff seen from the spiker's teammate")
		expect.equal(both("nope", "own", "own"), "2/0", "unknown -> soft")
		local t = FeedbackMath.impactTier("Block", 0, "stuff", true, 0) :: FeedbackMath.ImpactTier
		expect.equal(t.holdFrames, 3, "impactTier stuff: blocker 3")
		expect.equal(t.spikerHold, 2, "impactTier stuff: the spiker (an opponent) floor(5 x 0.5)")
		local look = Vector3.new(1, 0, 0)
		expect.equal(
			FeedbackMath.blockOutcome(Vector3.new(20, -30, 2), look, nil),
			"stuff",
			"down onto the hitter"
		)
		expect.equal(FeedbackMath.blockOutcome(Vector3.new(20, 5, 0), look, nil), "soft", "up: soft")
		expect.equal(
			FeedbackMath.blockOutcome(Vector3.new(-5, -10, 0), look, nil),
			"soft",
			"down, back over the blocker"
		)
		expect.equal(FeedbackMath.blockOutcome(Vector3.new(20, 5, 0), look, true), "joust", "joust flag")
	end)

	test("T-188 part C: anti-mash caps a perfect within 0.25 s of the last graded press at good", function()
		expect.equal(FeedbackMath.mashGrade("perfect", 10.1, 10), "good", "0.1 s: capped")
		expect.equal(FeedbackMath.mashGrade("perfect", 10.249, 10), "good", "0.249 s: capped")
		expect.equal(FeedbackMath.mashGrade("perfect", 10.25, 10), "perfect", "0.25 s: free")
		expect.equal(FeedbackMath.mashGrade("perfect", 10, nil), "perfect", "first press")
		expect.equal(FeedbackMath.mashGrade("late", 10.1, 10), "late", "only a perfect is capped")
		expect.equal(FeedbackMath.mashGrade(nil, 10.1, 10), nil, "no grade stays none")
		expect.equal(
			FeedbackMath.mashGrade("perfect", 9.9, 10),
			"perfect",
			"an older press than the last: not capped"
		)
		expect.truthy(
			Config.Feedback.Impact.MashWindow > Config.Net.OwnRetouchGuard,
			"the window covers the 0.15 s double press"
		)
		expect.equal(FeedbackMath.mashEcho("perfect", true), "good", "a mashed press's echo")
		expect.equal(FeedbackMath.mashEcho("perfect", false), "perfect", "an unmashed echo")
		expect.equal(FeedbackMath.mashEcho("late", true), "late", "late stays")
	end)

	test(
		"T-188 part A: impactKnown (the kinds the Impact view draws) and wholeLayers (an unpredicted own touch)",
		function()
			for _, k in { "Spike", "Feint", "Block", "Serve", "JumpServe", "Set", "Receive", "Dig", "Dive" } do
				expect.truthy(FeedbackMath.impactKnown(k), `{k} has rows`)
				expect.truthy(FeedbackMath.impactTier(k, 50, nil, true, 0) ~= nil, `{k}: impactTier agrees`)
			end
			for _, k in { "Toss", "JumpToss", "", "spike" } do
				expect.truthy(not FeedbackMath.impactKnown(k), `{k}: no rows (the puff)`)
				expect.equal(FeedbackMath.impactTier(k, 50, nil, true, 0), nil, `{k}: impactTier agrees`)
			end
			local w = FeedbackMath.wholeLayers()
			expect.truthy(
				w.thump and w.burst and w.grade and w.callout and w.sparkle,
				"whole: every layer at once"
			)
		end
	)

	test(
		"T-188 part C: two-layer confirmation: neutral on predict, graded on echo, no sparkle past 150 ms",
		function()
			local p = FeedbackMath.confirmLayers("predict")
			expect.truthy(
				p.thump and p.burst and not p.grade and not p.callout and not p.sparkle,
				"predict: neutral"
			)
			local e = FeedbackMath.confirmLayers("echo", 0.15)
			expect.truthy(
				not e.thump and not e.burst and e.grade and e.callout and e.sparkle,
				"echo at 150 ms: all"
			)
			local late = FeedbackMath.confirmLayers("echo", 0.1501)
			expect.truthy(
				late.grade and late.callout and not late.sparkle,
				"echo past 150 ms: no sparkle, callout kept"
			)
			expect.truthy(not FeedbackMath.confirmLayers("echo", nil).sparkle, "unknown delay: no sparkle")
			expect.truthy(not FeedbackMath.confirmLayers("echo", 0 / 0).sparkle, "NaN delay: no sparkle")
		end
	)

	test(
		"T-188 part C: the public perfect marker: teammates and spectators, perfect dig / set only",
		function()
			expect.near(
				FeedbackMath.publicMarker("Set", "perfect", "teammate") :: number,
				0.6,
				1e-9,
				"teammate"
			)
			expect.near(
				FeedbackMath.publicMarker("Receive", "perfect", "spectator") :: number,
				0.6,
				1e-9,
				"spectator"
			)
			expect.near(FeedbackMath.publicMarker("Dig", "perfect", "teammate") :: number, 0.6, 1e-9, "a dig")
			expect.equal(FeedbackMath.publicMarker("Set", "perfect", "remote"), nil, "an opponent sees none")
			expect.equal(
				FeedbackMath.publicMarker("Set", "perfect", "own"),
				nil,
				"the toucher has its own layer"
			)
			expect.equal(FeedbackMath.publicMarker("Set", "good", "teammate"), nil, "good: none")
			expect.equal(FeedbackMath.publicMarker("Spike", "perfect", "teammate"), nil, "a spike: none")
			expect.equal(TouchMath.publicPerfect("Receive", "perfect"), true, "server bit: receive perfect")
			expect.equal(TouchMath.publicPerfect("Set", "perfect"), true, "server bit: set perfect")
			expect.equal(TouchMath.publicPerfect("Spike", "perfect"), nil, "server bit: no spike")
			expect.equal(TouchMath.publicPerfect("Set", "good"), nil, "server bit: no good")
			expect.equal(TouchMath.publicPerfect("Set", nil), nil, "server bit: no grade")
		end
	)

	test("T-188 part C: viewerOf by court side", function()
		expect.equal(FeedbackMath.viewerOf(ME, ME, "A", "B"), "own", "own")
		expect.equal(FeedbackMath.viewerOf(OTHER, ME, "A", "A"), "teammate", "same side")
		expect.equal(FeedbackMath.viewerOf(OTHER, ME, "A", "B"), "remote", "other side")
		expect.equal(FeedbackMath.viewerOf(OTHER, ME, "A", nil), "spectator", "no side of our own")
		expect.equal(FeedbackMath.viewerOf(nil, ME, "A", "A"), "teammate", "no toucher id")
	end)

	-- (R-204: the T-189 C incomingSpeed row moved to ReceiveRecoil.spec row 14: one incoming speed, ReceiveRecoil's.)

	test("R-222 item 4 / R-221 (A): BodyAnimator's holds read impactKind and the real spike speed", function()
		local ba = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		local function has(needle: string)
			expect.truthy(string.find(ba, needle, 1, true) ~= nil, `BodyAnimator has {needle}`)
		end
		-- both payload callers of touchHold (the remote spike / jump serve, the set) pass impactKind
		has("then touchHold(FeedbackMath.impactKind(kind, payload.serve), payload.v0.Magnitude, viewer)")
		has(
			"local frames = touchHold(\n\t\t\tFeedbackMath.impactKind(kind, payload.serve),\n\t\t\tpayload.v0.Magnitude,"
		)
		expect.truthy(
			string.find(ba, "touchHold(kind, payload", 1, true) == nil,
			"no payload caller without impactKind"
		)
		has("serve = payload.serve,") -- the live touch payload carries the flag
		-- the own spike's hold speed: the real launch (Tune + TimeScale), as TouchMath.spikeVelocity
		has("local speed = BallSim.ballSpeed(TouchMath.spikeSpeed(report.charge)) * report.power")
		expect.truthy(string.find(ba, "Config.Spike.MinSpeed", 1, true) == nil, "no Config-unit spike speed")
		-- what it buys: a remote jump serve at a full-power charge-0.5 spike's speed holds the Serve rows, not the Spike's
		local v = BallSim.ballSpeed(TouchMath.spikeSpeed(0.5))
		local js = FeedbackMath.impactTier(FeedbackMath.impactKind("Spike", true), v, nil, false, 0, false)
		local sp = FeedbackMath.impactTier("Spike", v, nil, false, 0, false)
		expect.truthy(js ~= nil and sp ~= nil, "both tiers")
		expect.equal((js :: any).kind, "Serve", "a jump serve reads the Serve rows")
		expect.equal((sp :: any).kind, "Spike", "a spike reads the Spike rows")
	end)
end
