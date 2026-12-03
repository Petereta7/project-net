--!strict
-- T-090 part 9c (human 8:05 PM): a block that can't be perfect still goes up.
--   * blockLanes: equal shares summing to 1, every lane crosses the net plane above the net, one contact when the
--     read's spread is 0;
--   * blockTopAt: nil before take-off and after landing, = blockTop at the apex, rising before it;
--   * blockLaneValue: a box over the lanes' crossing takes the most, a box a court away and a box not up yet take 0,
--     `covered` lanes are skipped and `mark` covers them (a second identical box adds 0);
--   * bestBlockOption: "plan" if there by the charge start, "peak" if by the uncharged take-off, "late" (take-off on
--     arrival) if still before the crossing, nil after it; a late jump that is still rising at the crossing takes lanes;
--   * assign on a pin set (6v6, side A attacking, B blocking), the nearest front-row blocker moved away along the net:
--     with Bot.PartialBlock 1 a block goes up at every distance part 7's single planned spot does, and at some where
--     it doesn't; the search never leaves a blocker down that could still take >= Bot.MinBlockValue (audit noTry)
--     while part 7 does; mode 2 (default) = part 7's tasks whenever part 7 puts someone up, else the search's;
--     Bot.PartialBlock 0 = part 7's tasks (same goals / take-offs as before the search existed);
--   * the wipe band: a lane only the box's top band (or its top) meets counts +share x Bot.BlockWipeShare.
-- T-090 part 9d (A-070, seal the line; ships off, Bot.SealLine 0):
--   * lineLane: nil for a middle contact; at the pin its side is the contact's and the outer crossing grows (never
--     shrinks) with Bot.SealLate; sealSpot: off = unchanged, on = moved toward the pin only, to outer + SealMargin -
--     half (court-clamped), a spot already outside left alone;
--   * assign with Bot.SealLine 1 on the pin set: the part 7 blocker's box holds the line lane SealMargin inside its outer
--     edge, and wherever SealLine 0 puts a block up, SealLine 1 does too (the read's spot when the sealed one is out of
--     reach);
--   * readDefence: a sealed pin attack moves the "line" spot to the short cross; off, a middle contact or a block that
--     doesn't cover the contact's line keeps the line spot.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y

-- A full-power set from the setter (A, X < 0) to the opposite pin (+Z).
local function pinSet(): Trajectory.Trajectory
	local from = Vector3.new(-10, 9, 0)
	local old = Trajectory.new(from, Vector3.zero, 0)
	local point = BotTeam.attackPoint(-1, "opposite", 0)
	local dir, aim = BotBrain.setAim(from, point, -1)
	return TouchMath.buildSet(old, 0, dir, aim, false, 1)
end

local function bot(id: number, team: string, pos: Vector3, position: number): BotBrain.BotView
	local side = if team == "A" then -1 else 1
	return {
		id = id,
		team = team,
		side = side,
		pos = pos,
		facing = BotBrain.netFacing(side),
		airborne = false,
		busy = false,
		stamina = 100,
		role = BotTeam.roleFor(position, 6),
		slot = position,
		position = position,
	}
end

-- Side A: the opposite hitter under the pin set, the rest back. Side B: its front row (positions 2, 3, 4) at the net,
-- the one nearest the pin `dz` studs farther along the net toward -Z; the back row deep.
local function pinWorld(traj: Trajectory.Trajectory, dz: number, audit: boolean): BotBrain.World
	local pin = Court.halfWidth() - Config.Bot.PinInset
	local bots: { BotBrain.BotView } = {
		bot(1, "A", Vector3.new(-10, STAND, 0), 1),
		bot(2, "A", Vector3.new(-6, STAND, pin), 2),
		bot(3, "A", Vector3.new(-30, STAND, -10), 3),
		bot(4, "A", Vector3.new(-40, STAND, 10), 4),
		bot(5, "A", Vector3.new(-40, STAND, -10), 5),
		bot(6, "A", Vector3.new(-25, STAND, 0), 6),
		bot(11, "B", Vector3.new(2, STAND, -pin), 2),
		bot(12, "B", Vector3.new(2, STAND, 0), 3),
		bot(13, "B", Vector3.new(2, STAND, pin - dz), 4),
		bot(14, "B", Vector3.new(40, STAND, 14), 5),
		bot(15, "B", Vector3.new(40, STAND, -14), 1),
		bot(16, "B", Vector3.new(26, STAND, 0), 6),
	}
	return {
		now = 0.05,
		dt = 1 / 60,
		traj = traj,
		plan = BallSim.plan(traj),
		kind = "Set",
		toucher = 1,
		rally = {
			possession = "A",
			touches = 2,
			lastToucher = 1,
			lastWasBlock = false,
			servingTeam = "A",
			serveLive = false,
		},
		bots = bots,
		oneVsOne = false,
		rng = BotBrain.rng(9),
		difficulty = 1,
		blockAudit = if audit then {} else nil,
	}
end

local function none(): boolean
	return false
end

local function blocks(tasks: { [number]: BotBrain.Task }): { [number]: BotBrain.Task }
	local out = {}
	for id, t in tasks do
		if t.kind == "block" then
			out[id] = t
		end
	end
	return out
end

local function count(t: { [number]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

-- A hand-made read of the pin attack: the hitter (A's bot 2) meets the set at its pin.
local function pinRead(traj: Trajectory.Trajectory, spread: number): BotBrain.PredictedAttack
	local tc = Trajectory.timeAtHeight(traj, 14) :: number
	local w = pinWorld(traj, 0, false)
	return {
		hitter = w.bots[2],
		tc = tc,
		kind = "stand",
		spread = spread,
		contact = Trajectory.positionAt(traj, tc),
		speedPower = 1,
		spike = nil,
		window = {},
	}
end

local function plan(lanes: { BotBrain.BlockLane }, crossAt: number): BotBrain.BlockPlan
	local zs = 0
	for _, l in lanes do
		zs += l.z
	end
	local vy = BotBrain.launchVy(0.5, false)
	return {
		jumpAt = crossAt - BotBrain.apexTime(vy),
		charge = 0.5,
		spot = Vector3.new(1.5, STAND, zs / #lanes),
		crossAt = crossAt,
		cross = Vector3.zero,
	}
end

return function(test)
	-- T-155: bot scenes / seeds found on the pre-T-155 ball, kept on it until B re-finds them (tests/OldBall)
	test = require("./OldBall")(test, {
		"9d assign: the sealed box holds the line lane; never fewer part-7 blocks than SealLine 0",
	})
	local traj = pinSet()

	test("blockLanes: equal shares summing to 1, all over the net; spread 0 = one contact", function()
		local pa = pinRead(traj, 1 / 30)
		local lanes = BotBrain.blockLanes(traj, pa, 0, 10)
		local one = BotBrain.blockLanes(traj, pinRead(traj, 0), 0, 10)
		expect.truthy(#lanes > 0 and #one > 0, `lanes {#lanes} / {#one}`)
		expect.truthy(#lanes > 2 * #one, `three contacts give more lanes ({#lanes} vs {#one})`)
		local sum = 0
		for _, l in lanes do
			sum += l.p
			expect.near(l.p, 1 / #lanes, 1e-12)
			expect.truthy(l.y >= Config.Court.NetHeight, `lane over the net (y {l.y})`)
			expect.truthy(l.t > pa.tc - pa.spread - 1e-9, "crosses after its contact")
		end
		expect.near(sum, 1, 1e-9)
		-- The read's contacts outside (now, untilT) give none.
		expect.equal(#BotBrain.blockLanes(traj, pa, 0, pa.tc - pa.spread - 0.01), 0)
	end)

	test("blockTopAt: nil off the ground window, blockTop at the apex, rising before it", function()
		for _, charge in { 0, 0.5, 1 } do
			local vy = BotBrain.launchVy(charge, false)
			local apex = BotBrain.apexTime(vy)
			expect.equal(BotBrain.blockTopAt(charge, -0.01), nil, "before take-off")
			expect.equal(BotBrain.blockTopAt(charge, BotBrain.airTime(vy) + 0.01), nil, "after landing")
			expect.near(BotBrain.blockTopAt(charge, apex) :: number, BotBrain.blockTop(charge), 1e-6)
			local a = BotBrain.blockTopAt(charge, apex * 0.5) :: number
			local b = BotBrain.blockTopAt(charge, apex * 0.9) :: number
			expect.truthy(a < b and b <= BotBrain.blockTop(charge) + 1e-9, `charge {charge}: rising`)
		end
	end)

	test("blockLaneValue: best over the crossing, 0 far away or not up yet; covered / mark", function()
		local pa = pinRead(traj, 1 / 30)
		local lanes = BotBrain.blockLanes(traj, pa, 0, 10)
		local bp = plan(lanes, lanes[1].t)
		local function value(
			z: number,
			jumpAt: number,
			charge: number,
			covered: { [number]: boolean }?
		): number
			return BotBrain.blockLaneValue(lanes, nil, z, jumpAt, charge, covered, false)
		end
		local best, bestZ = -1, 0
		for z = -29, 29, 0.5 do
			local v = value(z, bp.jumpAt, bp.charge)
			if v > best then
				best, bestZ = v, z
			end
		end
		expect.truthy(best > 0.1, `a full block over the pin takes lanes ({best})`)
		expect.truthy(bestZ > 0, `on the pin's side ({bestZ})`)
		expect.equal(value(-bestZ, bp.jumpAt, bp.charge), 0, "a court away")
		expect.equal(value(bestZ, bp.crossAt + 1, 1), 0, "not up yet")
		expect.equal(value(bestZ, bp.crossAt - 5, 1), 0, "landed long ago")
		local covered: { [number]: boolean } = {}
		local got = BotBrain.blockLaneValue(lanes, nil, bestZ, bp.jumpAt, bp.charge, covered, true)
		expect.near(got, best, 1e-12)
		expect.truthy(next(covered) ~= nil, "mark covers lanes")
		expect.equal(value(bestZ, bp.jumpAt, bp.charge, covered), 0, "the same box again adds nothing")
		-- idx = a subset: only those lanes count.
		local idx = {}
		for i, l in lanes do
			if l.z > bestZ then
				table.insert(idx, i)
			end
		end
		local part = BotBrain.blockLaneValue(lanes, idx, bestZ, bp.jumpAt, bp.charge, nil, false)
		expect.truthy(part <= best + 1e-12, "a subset takes at most the whole")
	end)

	test(
		"bestBlockOption: plan / peak / late by arrival, nil after the crossing; late still takes lanes",
		function()
			local pa = pinRead(traj, 1 / 30)
			local lanes = BotBrain.blockLanes(traj, pa, 0, 10)
			local crossAt = lanes[math.ceil(#lanes / 2)].t
			local bp = plan(lanes, crossAt)
			local ct = Tune.get("Jump.ChargeTime")
			local planStart = bp.jumpAt - bp.charge * ct
			local peakAt = bp.crossAt - BotBrain.apexTime(BotBrain.launchVy(0, false))
			expect.truthy(peakAt > planStart, "the uncharged take-off is after the charge start")
			local best, bestZ = -1, 0
			for z = -29, 29, 0.5 do
				local v = BotBrain.blockLaneValue(lanes, nil, z, bp.jumpAt, bp.charge, nil, false)
				if v > best then
					best, bestZ = v, z
				end
			end
			local spot = Vector3.new(1.5, STAND, bestZ)
			local dt = 1 / 60
			local early =
				BotBrain.bestBlockOption(lanes, nil, spot, planStart - 0.1, bp, 0, dt, nil) :: BotBrain.BlockOption
			expect.truthy(early ~= nil and early.value > 0, "early: an option")
			expect.truthy(early.kind == "plan" or early.kind == "peak", `early: plan or peak ({early.kind})`)
			local midArrive = (planStart + peakAt) / 2
			-- Bot.ChargedPeak 0 (pre-R-184): between the charge start and the uncharged take-off = the uncharged peak
			local mid0v = 0
			Tune.withOverrides({ ["Bot.ChargedPeak"] = 0 }, function()
				local mid0 = BotBrain.bestBlockOption(lanes, nil, spot, midArrive, bp, 0, dt, nil)
				mid0v = (mid0 :: BotBrain.BlockOption).value
				expect.equal((mid0 :: BotBrain.BlockOption).alt, nil, "flag 0: no cpeak log field")
				expect.equal(
					mid0 and mid0.kind,
					"peak",
					"flag 0: between the charge start and the uncharged take-off"
				)
				expect.near((mid0 :: BotBrain.BlockOption).jumpAt, peakAt, 1e-9)
				expect.equal((mid0 :: BotBrain.BlockOption).charge, 0, "flag 0: uncharged")
			end)
			-- R-184 (Bot.ChargedPeak 1, default since A-155; bestBlockOption alone is ungated): the highest charge that
			-- still fits from the arrival, peaking at the crossing
			local mid: BotBrain.BlockOption = nil :: any
			Tune.withOverrides({ ["Bot.ChargedPeak"] = 1 }, function()
				mid =
					BotBrain.bestBlockOption(lanes, nil, spot, midArrive, bp, 0, dt, nil) :: BotBrain.BlockOption
			end)
			expect.equal(
				mid and mid.kind,
				"cpeak",
				"between the charge start and the uncharged take-off (A-155 label)"
			)
			-- A-155 log: alt = the best option that is not a cpeak = flag 0's pick at the same spot
			expect.near(mid.alt :: number, mid0v, 1e-12, "alt = flag 0's best")
			local j, c = BotBrain.chargedPeak(bp, midArrive)
			expect.truthy(j ~= nil and c > 0 and c < bp.charge, `a partial charge fits ({c} of {bp.charge})`)
			expect.near(mid.charge, c, 1e-12)
			expect.near(mid.jumpAt, j :: number, 1e-12)
			expect.truthy(
				mid.jumpAt - mid.charge * ct >= midArrive - 1e-9,
				"the charge starts on or after the arrival"
			)
			expect.near(
				mid.jumpAt + BotBrain.apexTime(BotBrain.launchVy(mid.charge, false)),
				bp.crossAt,
				1e-9
			)
			-- the next charge step up no longer fits: it is the highest
			local up = math.min(bp.charge, c + bp.charge / 20)
			local jUp = bp.crossAt - BotBrain.apexTime(BotBrain.launchVy(up, false))
			expect.truthy(jUp - up * ct < midArrive, "one step more charge would start before the arrival")
			local lateArrive = peakAt + 0.5 * (bp.crossAt - peakAt)
			local late =
				BotBrain.bestBlockOption(lanes, nil, spot, lateArrive, bp, 0, dt, nil) :: BotBrain.BlockOption
			expect.equal(late and late.kind, "late")
			expect.near(late.jumpAt, lateArrive, 1e-9)
			expect.equal(late.charge, 0)
			expect.truthy(
				late.value > 0,
				`a late jump still rising at the crossing takes lanes ({late.value})`
			)
			expect.truthy(
				(BotBrain.blockTopAt(0, bp.crossAt - late.jumpAt) :: number) < BotBrain.blockTop(0),
				"it is still rising at the crossing"
			)
			expect.equal(
				BotBrain.bestBlockOption(lanes, nil, spot, bp.crossAt + 0.01, bp, 0, dt, nil),
				nil,
				"too late"
			)
			-- A take-off is never before now.
			local now = lateArrive + 0.01
			local o = BotBrain.bestBlockOption(lanes, nil, spot, 0, bp, now, dt, nil) :: BotBrain.BlockOption
			expect.truthy(o.jumpAt >= now + dt - 1e-9, "take-off after now")
		end
	)

	-- A-155 step 3: Bot.ChargedPeak 1 = the narrowed rule (BotBrain.blockOptionsFor): a cpeak only on a quick read
	-- and only for a bot whose best option that is not a cpeak (over every spot) is below Bot.MinBlockValue.
	test("A-155: the narrowed cpeak: quick read and no block worth MinBlockValue without it", function()
		local pa = pinRead(traj, 1 / 30)
		local lanes = BotBrain.blockLanes(traj, pa, 0, 10)
		local crossAt = lanes[math.ceil(#lanes / 2)].t
		local bp = plan(lanes, crossAt)
		local ct = Tune.get("Jump.ChargeTime")
		local planStart = bp.jumpAt - bp.charge * ct
		local peakAt = bp.crossAt - BotBrain.apexTime(BotBrain.launchVy(0, false))
		local best, bestZ = -1, 0
		for z = -29, 29, 0.5 do
			local v = BotBrain.blockLaneValue(lanes, nil, z, bp.jumpAt, bp.charge, nil, false)
			if v > best then
				best, bestZ = v, z
			end
		end
		local all: { number } = {}
		for i = 1, #lanes do
			table.insert(all, i)
		end
		local dt = 1 / 60
		local midArrive = (planStart + peakAt) / 2
		-- spot 1 (bestZ): arrives between the charge start and the uncharged take-off (cpeak or peak); spot 2 (0.01
		-- farther along): arrives before the charge start (plan)
		local function options(
			n: number,
			quick: boolean
		): ({ [number]: BotBrain.BlockOption }, number, boolean)
			return BotBrain.blockOptionsFor(lanes, { all, all }, n, function(k: number): Vector3
				return Vector3.new(1.5, STAND, bestZ + (k - 1) * 0.01)
			end, function(spot: Vector3): number
				return if spot.Z > bestZ + 0.005 then planStart - 0.1 else midArrive
			end, bp, 0, dt, nil, quick)
		end
		local peakV = 0
		Tune.withOverrides({ ["Bot.ChargedPeak"] = 0 }, function()
			local o, unc, allowed = options(1, true)
			expect.equal(o[1].kind, "peak", "flag 0: the uncharged peak")
			expect.equal(allowed, false, "flag 0: never allowed")
			peakV = o[1].value
			expect.near(unc, peakV, 1e-12, "unc = the best option that is not a cpeak")
		end)
		expect.truthy(peakV > 0 and peakV < 0.99, `the uncharged peak takes some lanes ({peakV})`)
		local just = { ["Bot.ChargedPeak"] = 1, ["Bot.MinBlockValue"] = peakV + 1e-3 }
		local below = { ["Bot.ChargedPeak"] = 1, ["Bot.MinBlockValue"] = peakV - 1e-3 }
		-- quick read, no option worth MinBlockValue without the charge: the cpeak goes up
		Tune.withOverrides(just, function()
			local o, unc, allowed = options(1, true)
			expect.equal(o[1].kind, "cpeak", "quick + no block: cpeak")
			expect.truthy(o[1].value > peakV, "the cpeak takes more than the uncharged peak")
			expect.near(unc, peakV, 1e-12)
			expect.equal(allowed, true)
			-- not a quick read: none
			local o2, _, allowed2 = options(1, false)
			expect.equal(o2[1].kind, "peak", "not a quick: no cpeak")
			expect.equal(allowed2, false)
			-- another spot has a block worth MinBlockValue without the charge: no cpeak at any spot
			local o3, unc3, allowed3 = options(2, true)
			expect.equal(o3[2].kind, "plan", "spot 2: the plan")
			expect.truthy(unc3 >= peakV + 1e-3, `spot 2's plan is worth MinBlockValue ({unc3})`)
			expect.equal(o3[1].kind, "peak", "an existing block is never stretched into a cpeak")
			expect.equal(allowed3, false)
		end)
		-- the uncharged peak itself reaches MinBlockValue: no cpeak (an upgrade)
		Tune.withOverrides(below, function()
			local o, _, allowed = options(1, true)
			expect.equal(o[1].kind, "peak", "upgrade: no cpeak")
			expect.equal(allowed, false)
		end)
		-- mutation: the ungated cpeak (step 2's rule) goes up even off a quick and over an existing block
		BotBrain._ungatedCpeakForTests = true
		local ok, err = pcall(function()
			Tune.withOverrides(below, function()
				local o = options(1, false)
				expect.equal(o[1].kind, "cpeak", "mutation: ungated")
			end)
		end)
		BotBrain._ungatedCpeakForTests = false
		assert(ok, err)
	end)

	test(
		"A-155: quickRead = the read's contact at most halfway between the Quick and Medium flights",
		function()
			local lim = (TouchMath.setTempoTime("Quick") + TouchMath.setTempoTime("Medium")) / 2
			local w = pinWorld(traj, 0, false)
			local pa = pinRead(traj, 0)
			local t0 = traj.t0
			pa.tc = t0 + lim - 0.01
			expect.equal(BotBrain.quickRead(w, pa), true, "just inside")
			pa.tc = t0 + lim + 0.01
			expect.equal(BotBrain.quickRead(w, pa), false, "just outside")
			w.traj = nil :: any
			expect.equal(BotBrain.quickRead(w, pa), false, "no ball path")
		end
	)

	test("assign: partial / late blocks go up where part 7's spot doesn't; no-try only in part 7", function()
		local onAtLeast, onlyOn, noTryOff, noTryOn = 0, 0, 0, 0
		local function run(flag: number, dz: number): ({ [number]: BotBrain.Task }, { [string]: any })
			Tune.set("Bot.PartialBlock", flag)
			local w = pinWorld(traj, dz, true)
			local tasks = BotBrain.assign(w, "B", none)
			Tune.reset("Bot.PartialBlock")
			return blocks(tasks), w.blockAudit :: { [string]: any }
		end
		for dz = 0, 40, 2 do
			local off, aOff = run(0, dz)
			local on, aOn = run(1, dz)
			local fb = run(2, dz)
			if count(off) > 0 then
				expect.truthy(count(on) > 0, `dz {dz}: part 7 blocks, so does the search`)
				-- Mode 2 (default): part 7's blocks unchanged whenever it puts someone up.
				expect.equal(count(fb), count(off), `dz {dz}: mode 2 = part 7`)
				for id, t in off do
					expect.truthy(fb[id] ~= nil, `dz {dz}: same blocker {id}`)
					expect.vecNear(fb[id].goal, t.goal, 1e-12)
					expect.equal(fb[id].jumpCharge, t.jumpCharge)
				end
			else
				expect.equal(count(fb), count(on), `dz {dz}: part 7 puts nobody up -> mode 2 = the search`)
			end
			if count(on) > 0 then
				onAtLeast += 1
			end
			if count(on) > count(off) then
				onlyOn += 1
			end
			for _, t in on do
				expect.near(t.goal.X, 1.5, 1e-9, "the block spot is at the net")
				expect.truthy((t.jumpAt :: number) > 0.05, "take-off after now")
			end
			expect.equal(aOn.team, "B")
			expect.equal(aOn.went, count(on), `dz {dz}: audit counts the search's blocks`)
			expect.equal(aOff.went, count(off), `dz {dz}: audit counts part 7's blocks`)
			if aOn.noTry then
				noTryOn += 1
			end
			if aOff.noTry then
				noTryOff += 1
			end
		end
		expect.truthy(onAtLeast > 0, "the search blocks somewhere")
		expect.truthy(onlyOn > 0, "the search adds a blocker somewhere part 7 leaves down")
		expect.equal(noTryOn, 0, "the search never leaves a worthwhile blocker down")
		expect.truthy(noTryOff > 0, `part 7 does ({noTryOff})`)
	end)

	-- T-111 part 1c: block spots are box centres; with Block.BoxSide the root stands at blockRoot (spot - right x side),
	-- so the box the bot jumps with is centred where the plan put it, in part 7 and in the search.
	test(
		"Block.BoxSide: every block goal is the box-centre spot minus right x BoxSide (modes 0 / 1)",
		function()
			local right = BotBrain.netFacing(BotBrain.sideSign("B")):Cross(Vector3.yAxis)
			local compared = 0
			for _, flag in { 0, 1 } do
				-- T-127: dz 10 (was 14). Under the 6.8-tall box (top 3.6 over the root, was 4.7) the block goes up earlier
				-- (take-off 0.65 s, was 0.71), so at dz >= 11 the search's bot 13 is reach-bound: its root is the farthest
				-- it can reach by take-off whatever BoxSide is, so the box centre moves instead (a different spot, not this
				-- row's subject). dz 10 is the farthest still off that edge, and in mode 0 it takes the pair spot (Z 20.1, not
				-- the pin's 25.9), so both kinds of part-7 spot are still compared.
				for _, dz in { 0, 6, 10 } do
					Tune.set("Bot.PartialBlock", flag)
					local base = blocks(BotBrain.assign(pinWorld(traj, dz, false), "B", none))
					local shifted = Tune.withOverrides({ ["Block.BoxSide"] = 0.5 }, function()
						return blocks(BotBrain.assign(pinWorld(traj, dz, false), "B", none))
					end)
					Tune.reset("Bot.PartialBlock")
					for id, t in base do
						local s2 = shifted[id]
						if s2 and s2.jumpAt == t.jumpAt and s2.jumpCharge == t.jumpCharge then
							compared += 1
							expect.vecNear(
								s2.goal,
								t.goal - right * 0.5,
								1e-9,
								`mode {flag} dz {dz} bot {id}`
							)
						end
					end
				end
			end
			expect.truthy(compared >= 3, `compared {compared} blocks`)
		end
	)

	test("Bot.PartialBlock 0: no audit = no search; tasks equal with and without the audit", function()
		Tune.set("Bot.PartialBlock", 0)
		for _, dz in { 0, 6, 14 } do
			local a = blocks(BotBrain.assign(pinWorld(traj, dz, false), "B", none))
			local b = blocks(BotBrain.assign(pinWorld(traj, dz, true), "B", none))
			expect.equal(count(a), count(b), `dz {dz}`)
			for id, t in a do
				expect.vecNear(t.goal, b[id].goal, 1e-12)
				expect.equal(t.jumpAt, b[id].jumpAt)
				expect.equal(t.jumpCharge, b[id].jumpCharge)
			end
		end
		Tune.reset("Bot.PartialBlock")
		expect.equal(Config.Bot.PartialBlock, 2, "mode 2 (the fallback search) by default")
		expect.equal(Config.Bot.BlockWipeShare, 1, "a wipe-band lane counts like a real block by default")
	end)

	test("blockLaneValue: wipe-band lanes count +share x Bot.BlockWipeShare, real ones +share", function()
		local top = BotBrain.blockTop(0)
		local r = Config.Ball.Diameter / 2
		local band = Config.Spike.WipeBandHeight
		local vy = BotBrain.launchVy(0, false)
		local apex = BotBrain.apexTime(vy)
		local lanes: { BotBrain.BlockLane } = {
			{ z = 0, y = top - band - r - 0.05, t = apex, p = 0.25 }, -- real block
			{ z = 0, y = top - band / 2, t = apex, p = 0.25 }, -- wipe band
			{ z = 0, y = top + r * 0.9, t = apex, p = 0.25 }, -- skims the top: wipe
			{ z = 0, y = top + r + 0.05, t = apex, p = 0.25 }, -- over the hands: not met
		}
		for _, share in { 0, 0.5, 1 } do
			Tune.set("Bot.BlockWipeShare", share)
			local covered: { [number]: boolean } = {}
			local v = BotBrain.blockLaneValue(lanes, nil, 0, 0, 0, covered, true)
			expect.near(v, 0.25 + 2 * 0.25 * share, 1e-12, `share {share}`)
			expect.truthy(
				covered[1] and covered[2] and covered[3] and not covered[4],
				"met lanes are covered"
			)
		end
		Tune.reset("Bot.BlockWipeShare")
	end)

	-- T-090 part 9d -------------------------------------------------------------------------------------------------

	test(
		"9d lineLane / sealSpot: pin side, SealLate grows the lane, toward the pin only, off = unchanged",
		function()
			local pa = pinRead(traj, 1 / 30)
			local half = Config.Block.Width / 2 + Config.Ball.Diameter / 2
			local hw = Court.halfWidth() - 1
			local pin, outer = BotBrain.lineLane(traj, pa, 0, 10)
			expect.truthy(pin ~= nil and outer ~= nil, "a pin read has a line lane")
			expect.equal(pin, if pa.contact.Z > 0 then 1 else -1)
			expect.truthy((outer :: number) > 0, "the lane crosses on the pin's side")
			local last = -math.huge
			for _, late in { 0, 0.05, 0.1, 0.2 } do
				Tune.set("Bot.SealLate", late)
				local _, o = BotBrain.lineLane(traj, pa, 0, 10)
				expect.truthy((o :: number) >= last - 1e-9, `SealLate {late}: the lane never shrinks`)
				last = o :: number
			end
			Tune.reset("Bot.SealLate")
			-- A middle contact has no line lane.
			local mid = table.clone(pa)
			mid.contact = Vector3.new(pa.contact.X, pa.contact.Y, Config.Bot.SealPinZ - 0.5)
			expect.equal(BotBrain.lineLane(traj, mid, 0, 10), nil)
			-- sealSpot
			local p = pin :: number
			local inside = Vector3.new(1.5, STAND, p * ((outer :: number) - half - 3))
			expect.equal(Config.Bot.SealLine, 0, "ships off (every arm that moved the block lost)")
			expect.vecNear(BotBrain.sealSpot(inside, traj, pa, 0, 10), inside, 0, "off = unchanged")
			Tune.set("Bot.SealLine", 1)
			for _, m in { -1, 0, 1, 2 } do
				Tune.set("Bot.SealMargin", m)
				local s = BotBrain.sealSpot(inside, traj, pa, 0, 10)
				local want = math.min((outer :: number) + m - half, hw)
				expect.near(p * s.Z, math.max(want, p * inside.Z), 1e-4, `margin {m}`)
				expect.truthy(p * s.Z >= p * inside.Z - 1e-9, "never inward")
				expect.truthy(math.abs(s.Z) <= hw + 1e-9, "on the court")
				expect.equal(s.X, inside.X)
				-- a spot already past the seal stays
				local outside = Vector3.new(1.5, STAND, p * math.min((outer :: number) + m - half + 1, hw))
				expect.vecNear(
					BotBrain.sealSpot(outside, traj, pa, 0, 10),
					outside,
					0,
					`margin {m}: outside stays`
				)
			end
			Tune.reset("Bot.SealMargin")
			Tune.reset("Bot.SealLine")
		end
	)

	test(
		"9d assign: the sealed box holds the line lane; never fewer part-7 blocks than SealLine 0",
		function()
			local traj = pinSet() -- T-155: this row's set rebuilt on its pinned (pre-T-155) ball (tests/OldBall)
			local half = Config.Block.Width / 2 + Config.Ball.Diameter / 2
			-- T-140 / T-141: the box's half span grew with the ball radius (3.65 -> 3.8375) and assign's read of this
			-- scene puts the line lane's outer crossing at 28.07, so at SealMargin 1 the read spot (25.78) already holds
			-- the lane and the seal never moves (sealSpot's margin rows above cover that rule). This row checks assign's
			-- wiring (a sealed spot when reachable, else the read's), so it runs at SealMargin 2, where the seal moves.
			local margin = 2
			local wasMargin = Tune.get("Bot.SealMargin")
			Tune.set("Bot.SealMargin", margin)
			local sealedSome, fallback = 0, 0
			for dz = 0, 40, 1 do
				Tune.set("Bot.PartialBlock", 0) -- part 7 only: the seal is part 7's
				local off = blocks(BotBrain.assign(pinWorld(traj, dz, false), "B", none))
				Tune.set("Bot.SealLine", 1)
				local w = pinWorld(traj, dz, false)
				local on = blocks(BotBrain.assign(w, "B", none))
				Tune.reset("Bot.SealLine")
				Tune.reset("Bot.PartialBlock")
				expect.truthy(
					count(on) >= count(off),
					`dz {dz}: sealing never loses a block ({count(on)} vs {count(off)})`
				)
				if count(off) > 0 then
					-- the pin blocker = the one nearest the pin
					local pinOn, pinOff = nil, nil
					for _, t in on do
						if not pinOn or math.abs(t.goal.Z) > math.abs(pinOn.goal.Z) then
							pinOn = t
						end
					end
					for _, t in off do
						if not pinOff or math.abs(t.goal.Z) > math.abs(pinOff.goal.Z) then
							pinOff = t
						end
					end
					local a, b = pinOn :: BotBrain.Task, pinOff :: BotBrain.Task
					local p = if b.goal.Z > 0 then 1 else -1
					expect.truthy(
						p * a.goal.Z >= p * b.goal.Z - 1e-9,
						`dz {dz}: the seal moves toward the pin only`
					)
					if math.abs(a.goal.Z - b.goal.Z) > 1e-9 then
						-- moved: the sealed pin spot (its box holds the line lane), or the sealed inner spot (a box
						-- width inside it) when only that one is reached in time
						local hw = Court.halfWidth() - 1
						-- T-140: the lane of the read assign itself makes (predictedAttack; sealSpot's input), not the
						-- hand-made pinRead (contact y 14): the slower ball meets the hitter higher (y 16.5), so pinRead's
						-- lane (29.33) no longer stands in for assign's (28.07)
						local untilT = BotBrain.planEnd(w.plan)
						local pa = BotBrain.predictedAttack(w, "B", untilT)
						assert(pa, "assign's read")
						local _, outer = BotBrain.lineLane(w.traj, pa, w.now, untilT)
						local lane = outer :: number
						local function holds(z: number): boolean
							return math.abs(z) >= hw - 1e-6 or z + half - margin >= lane - 0.5
						end
						local pz = p * a.goal.Z
						expect.truthy(
							holds(pz) or holds(pz + Config.Block.Width),
							`dz {dz}: a moved block is a sealed spot ({pz + half} vs lane {lane})`
						)
						if holds(pz) then
							sealedSome += 1
						end
					else
						fallback += 1
					end
				end
			end
			Tune.set("Bot.SealMargin", wasMargin)
			expect.truthy(sealedSome > 0, `the seal moves the pin blocker somewhere ({sealedSome})`)
			expect.truthy(
				fallback > 0,
				`and keeps the read's spot where the sealed one is out of reach ({fallback})`
			)
		end
	)

	test("9d readDefence: a sealed pin attack moves the line spot to the short cross", function()
		local R = Config.Bot.Read
		local pinZ = Court.halfWidth() - 4
		local function lineSpot(contactZ: number, blockZ: number, flag: number): Vector3
			Tune.set("Bot.SealLine", flag)
			local v = BotTeam.visible({
				side = -1,
				hitter = Vector3.new(-8, STAND, contactZ),
				facing = Vector3.new(1, 0, 0),
				contact = Vector3.new(-8, 16, contactZ),
				contactAt = 1,
				speedPower = 1,
				blockers = { { pos = Vector3.new(1.5, STAND, blockZ), top = 15 } },
			})
			local ms: { BotTeam.ReadMember } = {}
			for i = 1, 5 do
				table.insert(ms, { id = i, pos = Vector3.new(30, STAND, -20 + 10 * (i - 1)), speed = 24 })
			end
			local spots, roles = BotTeam.readDefence(v, ms)
			Tune.reset("Bot.SealLine")
			for id, role in roles do
				if role == "line" then
					return spots[id]
				end
			end
			error("no line spot")
		end
		for _, sgn in { 1, -1 } do
			local c = sgn * pinZ
			local off = lineSpot(c, c - sgn * 1, 0)
			local on = lineSpot(c, c - sgn * 1, 1)
			expect.near(on.X, R.ShortCrossDepth, 1e-9, "short cross depth")
			expect.near(off.X, R.LineDepth, 1e-9, "line depth when off")
			expect.truthy(sgn * on.Z < sgn * c, `pin {sgn}: the short cross is inside the contact`)
			-- the block doesn't cover the contact's line: no shift
			local open = lineSpot(c, c - sgn * 6, 1)
			expect.near(open.X, R.LineDepth, 1e-9, `pin {sgn}: an open line keeps the line spot`)
		end
		-- a middle contact keeps the line spot
		local mid = lineSpot(Config.Bot.SealPinZ - 1, Config.Bot.SealPinZ - 1, 1)
		expect.near(mid.X, R.LineDepth, 1e-9, "middle contact")
	end)
end
