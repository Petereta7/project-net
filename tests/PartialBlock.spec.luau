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
			local mid = BotBrain.bestBlockOption(lanes, nil, spot, (planStart + peakAt) / 2, bp, 0, dt, nil)
			expect.equal(mid and mid.kind, "peak", "between the charge start and the uncharged take-off")
			expect.near((mid :: BotBrain.BlockOption).jumpAt, peakAt, 1e-9)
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
end
