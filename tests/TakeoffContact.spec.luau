--!strict
-- A-153(b) (R-184 item 2): the take-off read's contact comes from the hitter's observed jump, behind
-- Bot.TakeoffJumpRead (default 0: at 1 the phase standard vs 177f502c costs dig -6.9, Q-116). Every row but the flag-0
-- one runs at 1.
--   * flag 0 (the default): the flat pass, even with vy given.
--   * BotBrain.predictContact with the hitter's visible vertical speed (BotView.vy): never before the hand on that jump
--     can be at the ball. A set that crosses the hand column while the hitter is still low is read where the hand comes
--     up to within APEX_REACH of it (rising), or at the apex when the ball is inside the hit sphere there; a ball
--     above the sphere at the apex keeps the flat pass. Without vy (and under the mutation
--     BotBrain._flatContactForTests) the read is the flat pass, as before.
--   * Every ThreatScenes scene with a spike: the take-off read's contact time is within 0.01 s of the scripted hitter's
--     real contact (the quick was 0.133 s early on the flat rule; the mutation brings that back).
--   * at flag 1 the middle's Quick meets a box over the ball on the read crossing; its touch is owed to A-151b (the
--     angled spike crosses ~5.5 studs off the straight-spike read crossing).
--   * R-187 (flag 1): a reach needs -sphere <= gap <= APEX_REACH (apex: |gap| <= sphere); predictContact's third value
--     `reached`; attackTakeoff ranks a body whose seen jump meets the ball before an earlier flat-only decoy (flag 0 and
--     the mutation BotBrain._rankReachedForTests = false keep the earliest flat pass: the decoy).
--   * BotViewOf passes vy only while airborne; the vy the views pass (BotBrain.vyAfter) is the arc's own vertical
--     speed (finite difference of BotBrain.rise); MatchSim's view passes it for a bot on an arc.

local BotBrain = require("../src/shared/BotBrain")
local BotViewOf = require("../src/shared/BotViewOf")
local MatchSim = require("./MatchSim")
local ThreatScenes = require("./ThreatScenes")
local Trajectory = require("../src/shared/Trajectory")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local STEP = 1 / 60

-- a hitter just off the floor on a full running jump, facing +X, at the origin
local function hitter(vy: number?): any
	return {
		pos = Vector3.new(0, BotBrain.STANDING_Y + 0.05, 0),
		facing = Vector3.xAxis,
		vy = vy,
	}
end

local function handAt(h: any, t: number): number
	return h.pos.Y + Tune.get("Spike.HandUp") + BotBrain.rise(h.vy, t)
end

-- the hand column's flat point
local function column(): Vector3
	return Vector3.new(Tune.get("Spike.HandForward"), 0, Tune.get("Spike.HandSide"))
end

-- R-187: the hit sphere (predictContact's `sphere`)
local function sphereR(): number
	return Tune.get("Spike.HitboxRadius") + TouchMath.touchGrowth()
end

-- R-187: the full running jump's vy whose apex rise is `drop` studs lower than vy0's (bisection; rise grows with vy)
local function vyLower(vy0: number, drop: number): number
	local want = BotBrain.rise(vy0, BotBrain.apexTime(vy0)) - drop
	assert(want > 0, `jump too low for a drop of {drop}`)
	local lo, hi = 0, vy0
	for _ = 1, 60 do
		local mid = (lo + hi) / 2
		if BotBrain.rise(mid, BotBrain.apexTime(mid)) < want then
			lo = mid
		else
			hi = mid
		end
	end
	return (lo + hi) / 2
end

-- R-187 row (a): a decoy whose apex hand is 2 studs outside the sphere under a level ball crosses the column ~0.12 s
-- before the real hitter, whose seen jump comes up to the ball. Returns the world for team B's read and both views.
local function decoyWorld(): (any, any, any)
	local vy = BotBrain.launchVy(1, true)
	local ta = BotBrain.apexTime(vy)
	local y = BotBrain.STANDING_Y + 0.05
	local hit: any =
		{ id = 11, team = "A", airborne = true, pos = Vector3.new(0, y, 0), facing = Vector3.xAxis, vy = vy }
	local apexHand = handAt(hit, ta)
	local H = apexHand + 0.6 -- within APEX_REACH of the hitter's hand at its apex
	local vyD = vyLower(vy, (sphereR() + 2) - 0.6) -- the decoy's apex hand: H - sphere - 2
	local speed = 20
	local dec: any = {
		id = 12,
		team = "A",
		airborne = true,
		pos = Vector3.new(-0.12 * speed, y, 0),
		facing = Vector3.xAxis,
		vy = vyD,
	}
	-- a level ball along +X over both columns, at the hitter's hand column at its apex
	local hx = Tune.get("Spike.HandForward")
	local traj = Trajectory.new(Vector3.new(hx - speed * ta, H, 0), Vector3.new(speed, 0, 0), 0, nil, 1e-6)
	local w: any = {
		rally = { possession = "A", touches = 2 },
		kind = "Set",
		plan = { landTime = 3 },
		bots = { dec, hit },
		traj = traj,
		toucher = nil,
		now = 0,
	}
	return w, hit, dec
end

-- the take-off read's contact vs the real one, for every scene that spikes (s, relative to the set); `scenes` defaults
-- to ThreatScenes.list (T-253 B report: a list of { name, build } for the slowed run-up's twins)
local function sceneErrors(scenes: { any }?): { [string]: number }
	local orig = BotBrain.takeoffRead
	local out: { [string]: number } = {}
	for _, sc in scenes or ThreatScenes.list do
		local rd: { [string]: any } = {}
		BotBrain.takeoffRead = function(w: any, team: string, h: any, takeoffAt: number): any
			local pa = orig(w, team, h, takeoffAt)
			if team == "B" and rd.done == nil then
				rd.done = true
				rd.tc = if pa then pa.tc - w.traj.t0 else nil
			end
			return pa
		end
		local ok, r = pcall(function(): any
			local res: any = nil
			Tune.withOverrides({ ["Bot.ThreatRead"] = 1 }, function()
				res = ThreatScenes.run(sc.build, 60, 14800)
			end)
			return res
		end)
		BotBrain.takeoffRead = orig
		assert(ok, r)
		if r and r.contact and rd.tc then
			out[sc.name] = rd.tc - r.contact
		end
	end
	return out
end

return function(rawTest)
	-- every row at Bot.TakeoffJumpRead 1 unless registered on rawTest
	local function flagTest(name: string, fn: () -> (), opts: any?)
		rawTest(name, function()
			Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 1 }, fn)
		end, opts)
	end
	-- T-235: the threat scenes' take-off reads were placed on the jump float before T-235 (tests/JumpPre235)
	-- T-263 (Spike / Set / Receive.ChargeTime 0.57 -> 0.45): scenes found on the 0.57 s charge (tests/ChargePre263); live
	-- twins on 0.45 s owed. Applied first, so the older pins win where they overlap.
	local test = require("./ChargePre263")(flagTest :: any, {
		"A-153(b) flag 1: the middle's Quick meets a box on the read crossing (touch owed to A-151b) (live ball)",
		"T-234 mutation: the flat pass fails the flag-1 quick box row (live ball)",
		"T-234 mutation: the flat pass fails the flag-1 quick box row (live box)",
		"A-153(b) flag 1: the middle's Quick meets a box on the read crossing (touch owed to A-151b) (slowed run-up)",
		"T-234 mutation: the flat pass fails the flag-1 quick box row (slowed run-up)",
		"A-153(b) mutation: the flat pass reads the quick's contact >= 0.1 s early (slowed run-up)",
	})
	test = require("./JumpPre235")(test, {
		"A-153(b): every scene's take-off read lands on the real contact (quick included)",
	})
	-- T-234: scenes found on the charge times before T-234 (0.4 / 0.35 s); tests/ChargePre234; live twins: T-234 re-pin pass
	test = require("./ChargePre234")(test, {
		"A-153(b) flag 1: the middle's Quick meets a box on the read crossing (touch owed to A-151b)",
	})
	-- T-241: scenes found on the T-235 jump (one shared float); tests/JumpPre241; live twins: T-234 re-pin pass
	test = require("./JumpPre241")(test, {
		"A-153(b) flag 1: the middle's Quick meets a box on the read crossing (touch owed to A-151b)",
	})
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"A-153(b) flag 1: the middle's Quick meets a box on the read crossing (touch owed to A-151b)",
		"T-234 mutation: the flat pass fails the flag-1 quick box row (live ball)",
	})

	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a running bot sprinting through its
	-- charge, RUNUP of run-up; tests/RunPreSlow): the slowed run-up takes off earlier and slower and lands shorter,
	-- so these seeds / scenes play differently. Live twins: the "(slowed run-up)" rows below (T-253 B report, slice 1).
	test = require("./RunPreSlow")(test, {
		"A-153(b) flag 1: the middle's Quick meets a box on the read crossing (touch owed to A-151b)",
		"A-153(b) mutation: the flat pass reads the quick's contact >= 0.1 s early",
		"T-234 mutation: the flat pass fails the flag-1 quick box row (live ball)",
		"T-234 mutation: the flat pass fails the flag-1 quick box row (live box)",
	})

	rawTest("A-153(b): flag 0 (the default) keeps the flat pass even with the seen jump", function()
		local h = hitter(BotBrain.launchVy(1, true))
		local c = column()
		local traj = Trajectory.new(Vector3.new(c.X, 24, c.Z), Vector3.zero, 0, nil, 30)
		Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 0 }, function()
			expect.equal(BotBrain.predictContact(traj, h, 0, 1.5), 0, "flag 0: the flat pass")
		end)
	end)

	local QUICK_BOX_ROW =
		"A-153(b) flag 1: the middle's Quick meets a box on the read crossing (touch owed to A-151b)"
	-- T-253 B report: `build` = another quick scene (ThreatScenes.quickFrom) for the slowed run-up's twins
	local function quickBoxRow(build: ((any) -> any)?)
		local r: any = nil
		Tune.withOverrides({ ["Bot.ThreatRead"] = 1 }, function()
			if build then
				r = ThreatScenes.run(build, 60, 14800)
				return
			end
			for _, sc in ThreatScenes.list do
				if sc.name == "quick" then
					r = ThreatScenes.run(sc.build, 60, 14800)
				end
			end
		end)
		assert(r, "the quick scene ran")
		local up: any = nil
		for _, b in r.blockers do
			if b.apexIn ~= nil then
				up = b
			end
		end
		assert(up, "a blocker in the air at the contact")
		expect.truthy(up.crossTop > r.crossY + 2, `box top {up.crossTop} over the ball {r.crossY}`)
		expect.truthy(up.readGap <= BotBrain.blockHalfSpan() + 0.5, `box on the read crossing: {up.readGap}`)
		expect.truthy(
			math.abs(r.crossZ - r.readCrossZ) > BotBrain.blockHalfSpan() + 0.5,
			`the angled spike crosses off the read crossing: {r.crossZ} vs {r.readCrossZ}`
		)
	end
	test(QUICK_BOX_ROW, function()
		quickBoxRow()
	end)
	-- T-234 re-pin pass: the same row on today's Config (the row above keeps its ChargePre234 / JumpPre241 pins); the
	-- quick scene (tests/ThreatScenes, seed 14800) passes as is.
	test(`{QUICK_BOX_ROW} (live ball)`, function()
		quickBoxRow()
	end)
	-- the flat pass (BotBrain._flatContactForTests) moves the read: on today's Config the hitter's angled spike then
	-- crosses on the read crossing (2.44 vs -1.33, Dec 7), so the row's third check catches it
	test("T-234 mutation: the flat pass fails the flag-1 quick box row (live ball)", function()
		BotBrain._flatContactForTests = true
		local ok, err = pcall(quickBoxRow, nil)
		BotBrain._flatContactForTests = false
		expect.truthy(not ok, "the flat-pass mutant is caught")
		expect.truthy(string.find(tostring(err), "read crossing", 1, true) ~= nil, tostring(err))
	end)
	-- T-244 batch report, slice 5: the row and mutation above keep their HitPre244 pin; `(live ball)` above already runs
	-- unpinned and passes on bfbf7249 (Dec 8: 103 up, apexIn 0.136, box top 17.01 over the ball 13.07, read gap 0.54,
	-- the spike crosses at z 2.72 vs the read's -2.02: 4.75 > 4.34). Under the flat pass on today's box the ball goes
	-- over the block (crosses at y 18.06, box top 16.64) and at z -2.92 vs the read's -1.10 (1.83 < 4.34): the row's
	-- first check catches it before the read-crossing one, so this twin asserts the box-top message and then the
	-- read-crossing miss on its own numbers.
	test("T-234 mutation: the flat pass fails the flag-1 quick box row (live box)", function()
		BotBrain._flatContactForTests = true
		local ok, err = pcall(quickBoxRow, nil)
		local r: any = nil
		local okRun, errRun = pcall(function()
			Tune.withOverrides({ ["Bot.ThreatRead"] = 1 }, function()
				for _, sc in ThreatScenes.list do
					if sc.name == "quick" then
						r = ThreatScenes.run(sc.build, 60, 14800)
					end
				end
			end)
		end)
		BotBrain._flatContactForTests = false
		assert(okRun, errRun)
		expect.truthy(not ok, "the flat-pass mutant is caught")
		expect.truthy(string.find(tostring(err), "over the ball", 1, true) ~= nil, tostring(err))
		assert(r, "the quick scene ran")
		expect.truthy(
			math.abs(r.crossZ - r.readCrossZ) <= BotBrain.blockHalfSpan() + 0.5,
			`the flat pass also puts the spike on the read crossing: {r.crossZ} vs {r.readCrossZ}`
		)
	end)

	-- T-253 B report (slice 1): live twins for the RunPreSlow pins above. On the slowed run-up (825e222e) the list's
	-- "quick" still passes the box row (the `(live ball)` row, unpinned), but the flat pass no longer fails it: the
	-- slower take-off puts the flat read only 0.017 s early (box top / read gap / angled crossing all kept), so neither
	-- mutation twin has a scene there. Scan (Dec 8, ThreatScenes.quickFrom, seed 14800, Bot.ThreatRead 1, flag 1):
	-- the middle's start X 8..20 x Z -3..3 step 0.5 (169 starts read): the take-off read is exact (|read - contact|
	-- <= 0.001 s) on all of them; 94 pass the box row; the flat pass fails it on 7: (13, -3 / -2.5 / -2 / -1.5) (the
	-- ball goes over the box first) and (19, -3 / -2.5 / -2) (only the angled crossing lands on the read). The flat
	-- read is >= 0.1 s early (0.150 s) on 6: (19, 0 / 0.5) and (20, -3 / -2.5 / -2 / -1.5). The twins take each band's
	-- middle: (19, -2.5) for the box row and its mutant (the same "read crossing" message as the `(live ball)`
	-- mutant), (20, -2) for the early-read mutant (with the exact read on the same scene).
	local QUICK_RUN_BOX = ThreatScenes.quickFrom(19, -2.5)
	local QUICK_RUN_EARLY = { { name = "quick@20,-2", build = ThreatScenes.quickFrom(20, -2) } }
	test(`{QUICK_BOX_ROW} (slowed run-up)`, function()
		quickBoxRow(QUICK_RUN_BOX)
	end)
	test("T-234 mutation: the flat pass fails the flag-1 quick box row (slowed run-up)", function()
		BotBrain._flatContactForTests = true
		local ok, err = pcall(quickBoxRow, QUICK_RUN_BOX)
		BotBrain._flatContactForTests = false
		expect.truthy(not ok, "the flat-pass mutant is caught")
		expect.truthy(string.find(tostring(err), "read crossing", 1, true) ~= nil, tostring(err))
	end)
	test(
		"A-153(b) mutation: the flat pass reads the quick's contact >= 0.1 s early (slowed run-up)",
		function()
			local e = sceneErrors(QUICK_RUN_EARLY)["quick@20,-2"]
			expect.truthy(e ~= nil and math.abs(e) <= 0.01, `the take-off read: read - contact {e}`)
			BotBrain._flatContactForTests = true
			local ok, errs = pcall(sceneErrors, QUICK_RUN_EARLY)
			BotBrain._flatContactForTests = false
			assert(ok, errs)
			local f = (errs :: any)["quick@20,-2"]
			expect.truthy(f ~= nil and f <= -0.1, `flat pass: read - contact {f}`)
		end
	)

	test(
		"A-153(b): a set over the column while the hitter rises is read where the hand comes up to it",
		function()
			local vy = BotBrain.launchVy(1, true)
			local h = hitter(vy)
			local c = column()
			-- a ball falling straight down the hand column from 24 studs: the flat pass is now (it never leaves the column)
			local traj = Trajectory.new(Vector3.new(c.X, 24, c.Z), Vector3.zero, 0, nil, 30)
			local tc = BotBrain.predictContact(traj, h, 0, 1.5) :: number
			expect.truthy(tc ~= nil and tc > 0.1, `read after the flat pass (got {tc})`)
			local gap = Trajectory.positionAt(traj, tc).Y - handAt(h, tc)
			expect.truthy(
				gap <= BotBrain.APEX_REACH,
				`ball within APEX_REACH above the hand at the read ({gap})`
			)
			local gapBefore = Trajectory.positionAt(traj, tc - STEP).Y - handAt(h, tc - STEP)
			expect.truthy(
				gapBefore > BotBrain.APEX_REACH,
				`one step earlier it is out of reach ({gapBefore})`
			)
			expect.truthy(tc < BotBrain.apexTime(vy), "met on the way up")
			-- without the seen jump, and under the mutation: the flat pass (the first scan step)
			expect.equal(BotBrain.predictContact(traj, hitter(nil), 0, 1.5), 0, "no vy: the flat pass")
			BotBrain._flatContactForTests = true
			local ok, flatTc = pcall(BotBrain.predictContact, traj, h, 0, 1.5)
			BotBrain._flatContactForTests = false
			assert(ok, flatTc)
			expect.equal(flatTc, 0, "mutation: the flat pass")
		end
	)

	test(
		"A-153(b): a ball above APEX_REACH at the apex is met there inside the sphere, else the flat pass",
		function()
			local vy = BotBrain.launchVy(1, true)
			local h = hitter(vy)
			local c = column()
			local ta = BotBrain.apexTime(vy)
			local apexHand = handAt(h, ta)
			local sphere = Tune.get("Spike.HitboxRadius")
			-- (almost) hovering balls: a tiny gravity keeps them level over the scan
			local inside = Trajectory.new(
				Vector3.new(c.X, apexHand + (BotBrain.APEX_REACH + sphere) / 2, c.Z),
				Vector3.zero,
				0,
				nil,
				1e-6
			)
			local tc = BotBrain.predictContact(inside, h, 0, 1.5) :: number
			expect.truthy(math.abs(tc - ta) <= STEP / 2 + 1e-9, `at the apex step (tc {tc}, apex {ta})`)
			local above =
				Trajectory.new(Vector3.new(c.X, apexHand + sphere + 1, c.Z), Vector3.zero, 0, nil, 1e-6)
			expect.equal(BotBrain.predictContact(above, h, 0, 1.5), 0, "above the sphere: the flat pass")
			-- outside the column (flat) stays nil, with or without vy
			local far = Trajectory.new(Vector3.new(c.X, 18, c.Z + 20), Vector3.zero, 0, nil, 1e-6)
			expect.equal(BotBrain.predictContact(far, h, 0, 1.5), nil, "outside the column: none")
			expect.equal(
				BotBrain.predictContact(far, hitter(nil), 0, 1.5),
				nil,
				"outside the column, no vy: none"
			)
		end
	)

	rawTest(
		"R-187 (a): a decoy that can't reach loses the read to the hitter that does (flag 1); flag 0 keeps the decoy",
		function()
			local w, hit, dec = decoyWorld()
			local untilT = BotBrain.planEnd(w.plan)
			Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 1 }, function()
				local tH, _, rH = BotBrain.predictContact(w.traj, hit, 0, untilT)
				local tD, _, rD = BotBrain.predictContact(w.traj, dec, 0, untilT)
				assert(tH and tD, "both columns are crossed")
				expect.equal(rH, true, "the hitter's seen jump meets the ball")
				expect.equal(rD, false, "the decoy's apex is outside the sphere: no reach")
				expect.near(tH - tD, 0.12, STEP + 1e-6, `decoy crosses ~0.12 s first ({tD} vs {tH})`)
				expect.equal(BotBrain.attackTakeoff(w, "B"), hit, "flag 1: the hitter")
			end)
			Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 0 }, function()
				local _, _, r0 = BotBrain.predictContact(w.traj, hit, 0, untilT)
				expect.equal(r0, false, "flag 0: nobody is reached")
				expect.equal(
					BotBrain.attackTakeoff(w, "B"),
					dec,
					"flag 0: the earliest flat pass (the decoy), as today"
				)
			end)
		end
	)

	test(
		"R-187 (b): a ball more than the sphere under the hand is no reach (the flat pass); inside the sphere is",
		function()
			local vy0 = BotBrain.launchVy(1, true)
			local ta = BotBrain.apexTime(vy0)
			local tau = ta - 0.05 -- just before its apex: the hitter is over the path
			local y = BotBrain.STANDING_Y + 0.05 + BotBrain.rise(vy0, tau)
			local h: any =
				{ pos = Vector3.new(0, y, 0), facing = Vector3.xAxis, vy = BotBrain.vyAfter(vy0, tau) }
			local c = column()
			local hand0 = handAt(h, 0)
			local sphere = sphereR()
			local function hover(gap: number): any
				return Trajectory.new(Vector3.new(c.X, hand0 + gap, c.Z), Vector3.zero, 0, nil, 1e-6)
			end
			-- far under the hand (sphere + 1): the band's lower edge; the hand only rises to the apex, so no reach at all
			local tc, _, reached = BotBrain.predictContact(hover(-(sphere + 1)), h, 0, 1.5)
			expect.equal(tc, 0, "the flat pass")
			expect.equal(reached, false, `{sphere + 1} under the hand: not reached`)
			-- 3 studs under (R-187's example) is inside the {sphere}-stud hit sphere: a reach
			local _, _, r3 = BotBrain.predictContact(hover(-3), h, 0, 1.5)
			expect.equal(r3, sphere >= 3, `3 under, sphere {sphere}`)
		end
	)

	rawTest("R-187 (c) mutation: _rankReachedForTests = false picks the decoy at flag 1", function()
		local w, _, dec = decoyWorld()
		BotBrain._rankReachedForTests = false
		local ok, got = pcall(function(): any
			local out: any = nil
			Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 1 }, function()
				out = BotBrain.attackTakeoff(w, "B")
			end)
			return out
		end)
		BotBrain._rankReachedForTests = true
		assert(ok, got)
		expect.equal(got, dec, "earliest contact only: the decoy")
	end)

	test("A-153(b): every scene's take-off read lands on the real contact (quick included)", function()
		local errs = sceneErrors()
		expect.truthy(errs["quick"] ~= nil, "the quick scene spikes and is read")
		expect.truthy(errs["pinMedium"] ~= nil, "the pin control is read")
		local n = 0
		for name, e in errs do
			n += 1
			expect.truthy(math.abs(e) <= 0.01, `{name}: read - contact {e}`)
		end
		expect.truthy(n >= 10, `scenes read: {n}`)
	end)

	test("A-153(b) mutation: the flat pass reads the quick's contact >= 0.1 s early", function()
		BotBrain._flatContactForTests = true
		local ok, errs = pcall(sceneErrors)
		BotBrain._flatContactForTests = false
		assert(ok, errs)
		local e = (errs :: any)["quick"]
		expect.truthy(e ~= nil and e <= -0.1, `quick: read - contact {e}`)
	end)

	test("A-153(b): BotViewOf passes vy only in the air; MatchSim's view vy is the arc's", function()
		local base: any = {
			id = 1,
			team = "A",
			side = -1,
			pos = Vector3.new(-5, 3, 0),
			facing = Vector3.xAxis,
			air = false,
			dive = false,
			charging = false,
			stamina = 100,
			role = "middle",
			slot = 3,
			vy = 12,
		}
		expect.equal(BotViewOf.view(base).vy, nil, "on the ground: nil")
		local airborne = table.clone(base)
		airborne.air = true
		expect.equal(BotViewOf.view(airborne).vy, 12, "in the air: kept")
		-- the arc's height (BotBrain.rise, as BotDriver.airRoot) changes at the vy the views pass (vyAfter)
		local vy0 = BotBrain.launchVy(1, true)
		local land = BotBrain.airTime(vy0)
		local h = 1e-4
		local checked = 0
		for tau = 0.02, land - 0.02, 0.02 do
			local fd = (BotBrain.rise(vy0, tau + h) - BotBrain.rise(vy0, tau - h)) / (2 * h)
			expect.near(BotBrain.vyAfter(vy0, tau), fd, 0.05, `vy at {tau}`)
			checked += 1
		end
		-- MatchSim's view: a bot put on that arc 0.2 s ago passes vyAfter(vy0, 0.2); on the ground, nil
		local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = 8500 })
		local b: any = sim.bots[1]
		local function viewOf(): any
			for _, v in MatchSim.view(sim) do
				if v.id == b.id then
					return v
				end
			end
			return nil
		end
		expect.equal(viewOf().vy, nil, "sim view on the ground: nil")
		b.air = {
			t0 = sim.game - 0.2,
			start = b.pos,
			hvel = Vector3.zero,
			vy0 = vy0,
			landAt = land,
			block = false,
			spike = true,
		}
		expect.near(viewOf().vy, BotBrain.vyAfter(vy0, 0.2), 1e-9, "sim view in the air: the arc's vy")
		b.air = nil
		expect.truthy(checked >= 20, `arc samples checked: {checked}`)
	end)
end
