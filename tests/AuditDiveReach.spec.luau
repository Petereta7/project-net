--!strict
-- T-204: the reach audits (BotBrain.auditReadCells / defenceCoverage; recording only, nothing in play reads them) ask the
-- dive search at the default. BotBrain.auditDiveReach: with Bot.DiveSearch >= 1 a cell is dive-reachable only if the
-- search (BotBrain.diveOptions, sampled from the lane path's contact: `ballFrom` = traj.t0) finds a dive; mode 0 keeps
-- diveTask's one geometry (diveStart).
--   * the gate follows the mode: at the default it is the search (every case), and the scene has cells only the search
--     reaches (so mode 0 differs); the mutant (mode check inverted) fails;
--   * the sampling: at the take-off (now < the lane's contact) a search sampled from `now` reads the spike extrapolated
--     backward before the hit. On the slow deep lane to the corner its first sample is under the floor and the scan ends
--     with no dive for any bot; from the contact it finds the dive diveStart also finds;
--   * the two audits agree with the gate: a lane only the search reaches is covered (mask bit set) at the default and not
--     at DiveSearch 0; the mutant flips it.
-- Note (the task's premise): on today's Config no cell was found that diveStart reaches and the search (sampled from the
-- contact) refuses: 0 of 1903 diveStart-reached cases in the T-204 scan (5 contacts x speedPower 0.3 / 0.5 / 0.7 x 15
-- bots on X 3..62 at the sidelines and middle); the "deep starts" in the A-187 note were the backward sampling.
-- T-231 (Bot.PreDiveFromContact, flipped to 1): play's lane pre-dive (BotBrain.preDive) samples the same way. Rows: the slow
-- deep corner lane gets a pre-dive from each of 3 bots at 1 and none at 0; the mutant (ballFrom never passed) fails;
-- flag 0 = the old call (diveSearch without ballFrom) on lanes x bots, rng state included.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y
local CONTACT_AT = 10
local NOW = CONTACT_AT - 0.55 -- the hitter's visible take-off (SeamAudit / IntentDefence's scene)

local function defender(pos: Vector3): BotBrain.BotView
	return {
		id = 30,
		team = "B",
		side = 1,
		pos = pos,
		facing = BotBrain.netFacing(1),
		airborne = false,
		busy = false,
		stamina = 100,
		role = BotTeam.roleFor(6, 6),
		slot = 6,
		position = 6,
	} :: any
end

local function world(b: BotBrain.BotView): BotBrain.World
	local traj = Trajectory.new(Vector3.new(-7, 16, 0), Vector3.zero, NOW)
	return {
		now = NOW,
		dt = 1 / 60,
		traj = traj,
		plan = BallSim.plan(traj),
		kind = "Spike",
		rally = {
			possession = "A",
			touches = 2,
			lastToucher = 1,
			lastWasBlock = false,
			servingTeam = "A",
			serveLive = false,
		},
		bots = { b },
		oneVsOne = false,
		rng = BotBrain.rng(5),
		difficulty = 1,
	} :: any
end

-- Side A spikes from (-7, 16, z) at CONTACT_AT with `speedPower`; side B (+X) defends. The lane read, no defenders.
local function lanes(z: number, speedPower: number): (BotTeam.VisibleAttack, { BotTeam.LaneOdd })
	local visible = BotTeam.visible({
		side = -1,
		hitter = Vector3.new(-3, STAND, z),
		facing = Vector3.xAxis,
		contact = Vector3.new(-7, 16, z),
		contactAt = CONTACT_AT,
		speedPower = speedPower,
		blockers = {},
	})
	return visible, BotTeam.laneOdds(visible, visible.blockers, nil, 0.08)
end

local function gate(mode: number, w: BotBrain.World, b: BotBrain.BotView, o: BotTeam.LaneOdd): boolean
	return Tune.withOverrides(
		{ ["Bot.DiveSearch"] = mode },
		BotBrain.auditDiveReach,
		w,
		b,
		o.traj,
		o.traj.t0 + o.flight
	)
end

local function searched(
	w: BotBrain.World,
	b: BotBrain.BotView,
	o: BotTeam.LaneOdd,
	ballFrom: number?
): boolean
	return BotBrain.bestDive(BotBrain.diveOptions(w, b, o.traj, o.traj.t0 + o.flight, nil, ballFrom)) ~= nil
end

local BOTS = { Vector3.new(24, STAND, 14), Vector3.new(34, STAND, 3), Vector3.new(12, STAND, -8) }

-- Row 1's check, also run under the mutant.
local function modeRow()
	local _, odds = lanes(0, 1)
	local cases, onlySearch = 0, 0
	for _, pos in BOTS do
		local b = defender(pos)
		local w = world(b)
		for _, o in odds do
			local g1 = gate(1, w, b, o)
			local g0 = gate(0, w, b, o)
			expect.equal(
				g1,
				searched(w, b, o, o.traj.t0),
				`bot {pos}: default gate = the search from the contact`
			)
			expect.equal(gate(2, w, b, o), g1, `bot {pos}: mode 2 = mode 1`)
			cases += 1
			if g1 and not g0 then
				onlySearch += 1
			end
		end
	end
	expect.truthy(cases >= 100, `cases {cases}`)
	expect.truthy(onlySearch >= 1, `cells only the search reaches (mode 0 differs): {onlySearch}`)
end

-- A lane and a bot where only the search reaches (row 3), found the same way as row 1.
local function searchOnlyCase(): (BotTeam.VisibleAttack, BotBrain.BotView, BotTeam.LaneOdd)
	local visible, odds = lanes(0, 1)
	for _, pos in BOTS do
		local b = defender(pos)
		local w = world(b)
		for _, o in odds do
			-- not reachable on foot by the ball's time (else the run half covers it at both modes)
			local tR = Trajectory.timeAtHeight(o.traj, STAND + 0.2) or (o.traj.t0 + o.flight)
			local pR = Trajectory.positionAt(o.traj, tR)
			local run = BotBrain.motion.reaches(
				b.pos,
				Vector3.new(pR.X, STAND, pR.Z),
				b.stamina,
				BotBrain.reaction(1),
				w.now,
				tR - 0.1
			)
			if not run and gate(1, w, b, o) and not gate(0, w, b, o) then
				return visible, b, o
			end
		end
	end
	error("no lane only the search reaches")
end

local function auditRow()
	local visible, b, o = searchOnlyCase()
	local tR = Trajectory.timeAtHeight(o.traj, STAND + 0.2) or (o.traj.t0 + o.flight)
	local pR = Trajectory.positionAt(o.traj, tR)
	local ground = Vector3.new(pR.X, STAND, pR.Z)
	local function both(mode: number): (number, number)
		return Tune.withOverrides({ ["Bot.DiveSearch"] = mode }, function()
			local w = world(b)
			local cov = BotBrain.defenceCoverage(w, { b }, { o }, { [b.id] = ground })
			local audit: { [string]: any } = {}
			BotBrain.auditReadCells(w, audit, visible, { b }, { o }, {}, {})
			local bit = -1
			for _, c in audit.cells do
				if math.abs(c[1] - o.cell.X) < 0.01 and math.abs(c[2] - o.cell.Z) < 0.01 then
					bit = c[7] % 2
				end
			end
			return cov, bit
		end)
	end
	local cov1, bit1 = both(1)
	local cov0, bit0 = both(0)
	expect.equal(cov1, 1, "default: the lane only a searched dive reaches is covered")
	expect.equal(bit1, 1, "default: auditReadCells' mask bit set")
	expect.equal(cov0, 0, "DiveSearch 0: diveStart doesn't reach it")
	expect.equal(bit0, 0, "DiveSearch 0: mask bit clear")
end

-- T-231: the slow deep corner lane (speedPower 0.5 to (59.5, -29)) as a sure read (p = 1: the PreDiveMinP gate open).
local function cornerLane(): BotTeam.LaneOdd
	local _, odds = lanes(8, 0.5)
	for _, o in odds do
		if math.abs(o.cell.X - 59.5) < 0.1 and math.abs(o.cell.Z + 29) < 0.1 then
			local c = table.clone(o) :: any
			c.p = 1
			return c
		end
	end
	error("the corner lane is not in the read")
end

local PRE_BOTS = { Vector3.new(16, STAND, -8), Vector3.new(20, STAND, 0), Vector3.new(20, STAND, -16) }

-- each bot's preDive on the corner lane at Bot.PreDiveFromContact `flag` (DiveSearch 1); returns the tasks
local function preDives(flag: number): { BotBrain.Task | false }
	local o = cornerLane()
	local out: { BotBrain.Task | false } = {}
	for i, pos in PRE_BOTS do
		local b = defender(pos)
		out[i] = Tune.withOverrides(
			{ ["Bot.DiveSearch"] = 1, ["Bot.PreDiveFromContact"] = flag },
			BotBrain.preDive,
			world(b),
			b,
			o
		) or false
	end
	return out
end

-- T-231's row: at 1 every bot pre-dives the corner lane (the search from the contact), at 0 none does
local function preDiveRow()
	local o = cornerLane()
	local on, off = preDives(1), preDives(0)
	for i, pos in PRE_BOTS do
		local t1 = on[i]
		expect.truthy(t1 ~= false, `bot {pos}: flag 1 pre-dives the slow deep lane`)
		local t = t1 :: BotBrain.Task
		expect.equal(t.kind, "predive", `bot {pos}: kind`)
		expect.truthy((t.diveAt :: number) > NOW, `bot {pos}: the press is after the take-off`)
		-- the dive's box meets the ball after the contact (never the backward extrapolation)
		local b = defender(pos)
		local opt =
			BotBrain.bestDive(BotBrain.diveOptions(world(b), b, o.traj, o.traj.t0 + o.flight, nil, o.traj.t0))
		assert(opt, "the search from the contact has an option")
		expect.truthy(opt.t >= o.traj.t0, `bot {pos}: the met sample is after the contact`)
		expect.near(t.goalAt, opt.diveAt, 1e-9, `bot {pos}: the task is the searched option`)
		expect.equal(
			off[i],
			false,
			`bot {pos}: flag 0 (from now): no pre-dive (the scan ends under the floor)`
		)
	end
end

local function mutantFails(row: () -> (), name: string)
	BotBrain._auditDiveInvertForTests = true
	local ok = pcall(row)
	BotBrain._auditDiveInvertForTests = false
	expect.truthy(not ok, `mutant (mode check inverted) must fail: {name}`)
end

return function(test)
	test(
		"auditDiveReach: the search from the contact at DiveSearch 1 / 2, diveStart at 0; mutant fails",
		function()
			modeRow()
			mutantFails(modeRow, "the mode row")
		end,
		{ slow = true }
	)

	test(
		"the take-off search reads the lane from its contact, not the spike extrapolated before the hit",
		function()
			-- the slow deep lane to the corner (59.5, -29): launched upward, so backward from the contact it dips under the floor
			local _, odds = lanes(8, 0.5)
			local corner: BotTeam.LaneOdd? = nil
			for _, o in odds do
				if math.abs(o.cell.X - 59.5) < 0.1 and math.abs(o.cell.Z + 29) < 0.1 then
					corner = o
				end
			end
			assert(corner, "the corner lane is in the read")
			local o = corner :: BotTeam.LaneOdd
			expect.truthy(o.traj.t0 > NOW, "the lane's contact is after the take-off")
			local first = Trajectory.positionAt(o.traj, NOW + BotBrain.DIVE_STEP)
			expect.truthy(
				first.Y < BallSim.floorContactY(),
				`the first sample from now is under the floor ({first.Y})`
			)
			local fromNow, fromContact, viaGate, viaStart = 0, 0, 0, 0
			for _, pos in
				{ Vector3.new(16, STAND, -8), Vector3.new(20, STAND, 0), Vector3.new(20, STAND, -16) }
			do
				local b = defender(pos)
				local w = world(b)
				if searched(w, b, o, nil) then
					fromNow += 1
				end
				if searched(w, b, o, o.traj.t0) then
					fromContact += 1
				end
				if gate(1, w, b, o) then
					viaGate += 1
				end
				if gate(0, w, b, o) then
					viaStart += 1
				end
			end
			expect.equal(fromNow, 0, "sampled from now: no dive for any bot (the scan ends under the floor)")
			expect.equal(fromContact, 3, "sampled from the contact: every bot has a dive")
			expect.equal(viaGate, 3, "the default audit gate finds them")
			expect.equal(viaStart, 3, "diveStart (mode 0) reaches them too")
		end
	)

	test(
		"defenceCoverage / auditReadCells: a lane only the search reaches is covered at the default; mutant fails",
		function()
			auditRow()
			mutantFails(auditRow, "the audit row")
		end,
		{ slow = true }
	)

	test("ballFrom nil = the old grid (play's callers unchanged)", function()
		local _, odds = lanes(0, 1)
		local b = defender(Vector3.new(34, STAND, 3))
		local w = world(b)
		local n = 0
		for i = 1, #odds, 6 do
			local o = odds[i]
			local a = BotBrain.diveOptions(w, b, o.traj, o.traj.t0 + o.flight)
			local c = BotBrain.diveOptions(w, b, o.traj, o.traj.t0 + o.flight, nil, nil)
			for slot = 1, BotBrain.DIVE_DIRS + 1 do
				local x, y = a[slot], c[slot]
				expect.equal(x == nil, y == nil, `lane {i} slot {slot}: same presence`)
				if x and y then
					expect.equal(x.diveAt, y.diveAt, `lane {i} slot {slot}: same press`)
					expect.equal(x.start, y.start, `lane {i} slot {slot}: same start`)
					n += 1
				end
			end
		end
		expect.truthy(n > 0, `options compared {n}`)
	end)

	test(
		"T-231: the lane pre-dive searches the slow deep lane from its contact at Bot.PreDiveFromContact 1, none at 0; mutant fails",
		function()
			expect.equal(
				Config.Bot.PreDiveFromContact,
				1,
				"FLIPPED: default 1 (the one-team arm, A-187 rule)"
			)
			local found = nil
			for _, e in TuneList.Entries do
				if e.path == "Bot.PreDiveFromContact" then
					found = e
				end
			end
			expect.truthy(
				found ~= nil and found.min == 0 and found.max == 1 and found.step == 1,
				"TuneList Bot.PreDiveFromContact 0 .. 1 step 1"
			)
			preDiveRow()
			BotBrain._preDiveFromIgnoredForTests = true
			local ok = pcall(preDiveRow)
			BotBrain._preDiveFromIgnoredForTests = false
			expect.truthy(not ok, "mutant (ballFrom ignored) must fail the row")
		end
	)

	test(
		"T-231: Bot.PreDiveFromContact 0 = the old preDive bit for bit (lanes x bots, rng state too)",
		function()
			local _, odds = lanes(0, 1)
			local _, slow = lanes(8, 0.5)
			for _, o in slow do
				table.insert(odds, o)
			end
			local n, dives = 0, 0
			for i = 1, #odds, 3 do
				local o = table.clone(odds[i]) :: any
				o.p = 1
				for _, pos in BOTS do
					local b = defender(pos)
					local wA, wB = world(b), world(b)
					local a = Tune.withOverrides(
						{ ["Bot.DiveSearch"] = 1, ["Bot.PreDiveFromContact"] = 0 },
						BotBrain.preDive,
						wA,
						b,
						o
					)
					-- the old call: diveSearch without ballFrom, as before T-231
					local tEnd = o.traj.t0 + o.flight
					local yR = STAND + 0.2
					local tR = Trajectory.timeAtHeight(o.traj, yR) or tEnd
					local pR = Trajectory.positionAt(o.traj, tR)
					local runs = BotBrain.motion.reaches(
						b.pos,
						Vector3.new(pR.X, STAND, pR.Z),
						b.stamina,
						BotBrain.reaction(1),
						wB.now,
						tR - 0.1
					)
					local old = nil
					if not runs then
						old = Tune.withOverrides({ ["Bot.DiveSearch"] = 1 }, function()
							return (BotBrain.diveSearch(wB, b, o.traj, tEnd))
						end)
					end
					expect.equal(a == nil, old == nil, `lane {i} bot {pos}: same presence`)
					if a and old then
						expect.equal(a.goal, old.goal, `lane {i} bot {pos}: goal`)
						expect.equal(a.diveAt, old.diveAt, `lane {i} bot {pos}: press`)
						expect.equal(a.diveDir, old.diveDir, `lane {i} bot {pos}: dir`)
						dives += 1
					end
					expect.equal(
						BotBrain.range(wA.rng, 0, 1),
						BotBrain.range(wB.rng, 0, 1),
						`lane {i} bot {pos}: rng state`
					)
					n += 1
				end
			end
			expect.truthy(n >= 30 and dives >= 1, `cases {n}, dives {dives}`)
		end
	)
end
