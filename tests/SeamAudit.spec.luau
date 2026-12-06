--!strict
-- A-124 (a): the take-off read audit for the seam cause table (BotBrain.auditReadCells, MatchSim seamAudit,
-- tools/match_record seamaudit=1, tools/line_defence's cause table).
--   * recording only: a board 1 and a board 0 match with seamAudit on are line for line the seamAudit-off match once the
--     read events' `cells` / `members` (and the header's seamAudit) are taken out;
--   * the cells are the read (boards 0 and 1): a shadowed cell has mass 0 (the read drops what the block covers; A-124 (b)'s
--     Bot.ReadShadowKeep was deleted in T-171.3), the masses sum to 1, the read's top cell is the heaviest cell,
--     every claim names a cell, the masks only name members;
--   * the cells re-derive the read's own coverage (BotBrain.defenceCoverage: a member's spot within BotTeam.reach() of a
--     cell's receive point and its reach gate bit set, or a human) to 1e-3 on every audited read; a cell whose rounded
--     (0.01) receive point is within 0.02 stud of the reach edge may count either way (the recount brackets it);
--   * pure scene (the dive half of the reach gate (T-204: the dive search at the default, sampled from the lane's contact); the 6-rally match has no dive-only cell since T-129's 21-stud dive):
--     one bot placed around the top lane's receive point, auditReadCells' mask bit = defenceCoverage's gate (the bot's
--     spot on that receive point) for every lane, and at least one lane only a dive reaches (no run by the ball's time).

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local RALLIES = 6

local function record(board: number, audit: boolean): { string }
	local rec = MatchRecord.record({
		fps = 60,
		teamSize = 6,
		seed = 8503,
		tune = {
			["Bot.IntentBoard"] = board,
		},
		seamAudit = audit,
	}, RALLIES, "spec")
	expect.equal(rec.err, nil, "no invariant")
	return rec.lines
end

local function strip(line: string): string
	local s = string.gsub(line, ',?"cells":%b[]', "")
	s = string.gsub(s, ',?"cells":{}', "") -- A-146: a read with no lanes (ThreatRead's take-off read) encodes its empty list as {}
	s = string.gsub(s, ',?"members":%b[]', "")
	s = string.gsub(s, ',?"seamAudit":true', "")
	return s
end

local function audited(lines: { string }): { any }
	local out = {}
	for _, line in lines do
		if string.find(line, '"cells":', 1, true) then
			table.insert(out, MatchLog.decode(line))
		end
	end
	return out
end

local cache: { [number]: { on: { string }, off: { string } } } = {}
local function runs(board: number): { on: { string }, off: { string } }
	local c = cache[board]
	if not c then
		c = { on = record(board, true), off = record(board, false) }
		cache[board] = c
	end
	return c
end

-- The pure scene (IntentDefence.spec's): side A spikes from (-7, 16, z) at CONTACT_AT, side B defends, now = the take-off.
local STAND = BotBrain.STANDING_Y
local CONTACT_AT = 10
local NOW = CONTACT_AT - 0.55

local function defender(id: number, pos: Vector3): BotBrain.BotView
	return {
		id = id,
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

local function sceneWorld(bots: { BotBrain.BotView }): BotBrain.World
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
		bots = bots,
		oneVsOne = false,
		rng = BotBrain.rng(5),
		difficulty = 1,
	} :: any
end

local function groundAt(o: BotTeam.LaneOdd): (number, Vector3)
	local tR = Trajectory.timeAtHeight(o.traj, STAND + 0.2) or (o.traj.t0 + o.flight)
	local p = Trajectory.positionAt(o.traj, tR)
	return tR, Vector3.new(p.X, STAND, p.Z)
end

return function(test)
	-- T-204: the audit's dive half is the search now (seconds per placement), so the full scene is a slow row; the fast
	-- row keeps one distance as the file's smoke check (mask bit = gate only).
	local function pureScene(distances: { number }): (number, number, number)
		local visible = BotTeam.visible({
			side = -1,
			hitter = Vector3.new(-3, STAND, 8),
			facing = Vector3.xAxis,
			contact = Vector3.new(-7, 16, 8),
			contactAt = CONTACT_AT,
			speedPower = 1,
			blockers = {},
		})
		local probe = defender(30, Vector3.new(24, STAND, 0))
		local odds = BotTeam.laneOdds(visible, visible.blockers, {
			{ pos = probe.pos, speed = Config.Movement.SprintSpeed, delay = BotBrain.reaction(1) },
		})
		expect.truthy(#odds >= 4, `lanes {#odds}`)
		local _, top = groundAt(odds[1])
		local diveOnly, runReach, compared = 0, 0, 0
		for _, d in distances do
			for _, dir in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
				local b = defender(30, top + dir * d)
				local w = sceneWorld({ b })
				local audit: { [string]: any } = {}
				BotBrain.auditReadCells(w, audit, visible, { b }, odds, {}, {})
				local byKey: { [string]: { number } } = {}
				for _, c in audit.cells do
					byKey[`{c[1]},{c[2]}`] = c
				end
				for _, o in odds do
					local tR, ground = groundAt(o)
					local c = byKey[`{math.floor(o.cell.X * 100 + 0.5) / 100},{math.floor(
						o.cell.Z * 100 + 0.5
					) / 100}`]
					expect.truthy(c ~= nil, "every lane has an audit cell")
					local gate = BotBrain.defenceCoverage(w, { b }, { o }, { [30] = ground }) > 0
					local run = BotBrain.motion.reaches(
						b.pos,
						ground,
						b.stamina,
						BotBrain.reaction(1),
						w.now,
						tR - 0.1
					)
					expect.equal(
						c[7] % 2 == 1,
						gate,
						`bot {d} studs off along {dir}: mask bit vs the coverage gate`
					)
					compared += 1
					if gate and not run then
						diveOnly += 1
					elseif run then
						runReach += 1
					end
				end
			end
		end
		return compared, runReach, diveOnly
	end

	test(
		"pure scene: the audit's mask bit = defenceCoverage's reach gate, dive-only lanes included",
		function()
			local compared, runReach, diveOnly = pureScene({ 3, 6, 9, 12, 15, 18, 21, 24 })
			expect.truthy(runReach > 0, `lanes a run reaches {runReach} of {compared}`)
			expect.truthy(diveOnly > 0, `lanes only a dive reaches {diveOnly} of {compared}`)
		end,
		{ slow = true }
	)

	test("pure scene, smoke (one distance): the audit's mask bit = defenceCoverage's reach gate", function()
		local compared = pureScene({ 12 })
		expect.truthy(compared > 0, `lanes compared {compared}`)
	end)

	for _, board in { 1, 0 } do
		test(`board {board}: recording only (seamAudit on = off once the audit fields are out)`, function()
			local r = runs(board)
			expect.equal(#r.on, #r.off, "same number of lines")
			for i = 1, #r.off do
				if strip(r.on[i]) ~= r.off[i] then
					error(`line {i} differs:\n{string.sub(r.on[i], 1, 300)}\n{string.sub(r.off[i], 1, 300)}`)
				end
			end
			local n = #audited(r.on)
			expect.truthy(n >= 4, `audited reads {n}`)
			expect.equal(#audited(r.off), 0, "no audit fields without seamAudit")
			expect.truthy(string.find(r.on[1], '"seamAudit":true', 1, true) ~= nil, "header says so")
		end, { slow = true })

		test(`board {board}: the cells are the read (shadow mass, sum 1, top cell, claims, masks)`, function()
			for _, e in audited(runs(board).on) do
				local sum, top, nShadow = 0, nil :: any, 0
				for _, c in e.cells do
					expect.equal(#c, 7, "7 numbers per cell")
					expect.truthy(c[3] >= 0, "mass >= 0")
					if c[4] == 1 then
						nShadow += 1
						expect.equal(c[3], 0, "a shadowed cell has no mass")
					end
					sum += c[3]
					if top == nil or c[3] > top[3] then
						top = c
					end
					expect.truthy(
						c[7] >= 0 and c[7] < 2 ^ #e.members and c[7] % 1 == 0,
						"mask names members only"
					)
				end
				if nShadow < #e.cells then
					expect.near(sum, 1, 2e-3, "the read's masses sum to 1")
					expect.near(top[1], e.cell[1], 0.01, "top cell X")
					expect.near(top[2], e.cell[3], 0.01, "top cell Z")
				end
				for _, m in e.members do
					expect.truthy(m[6] >= 0 and m[6] <= #e.cells, "claim index")
				end
			end
		end, { slow = true })

		test(`board {board}: the cells re-derive the read's coverage (defenceCoverage's rule)`, function()
			local radius = BotTeam.reach()
			local n = 0
			for _, e in audited(runs(board).on) do
				if type(e.coverage) == "number" then
					local total, lo, hi = 0, 0, 0
					for _, c in e.cells do
						if c[3] > 0 then
							local sure, maybe = false, false
							for k, m in e.members do
								local gate = math.floor(c[7] / 2 ^ (k - 1)) % 2 == 1
								local dx, dz = m[4] - c[5], m[5] - c[6]
								local d = math.sqrt(dx * dx + dz * dz)
								if gate or m[7] == 1 then
									sure = sure or d <= radius - 0.02
									maybe = maybe or d <= radius + 0.02
								end
							end
							total += c[3]
							lo += if sure then c[3] else 0
							hi += if maybe then c[3] else 0
						end
					end
					local loS = if total > 0 then lo / total else 0
					local hiS = if total > 0 then hi / total else 0
					expect.truthy(
						e.coverage >= loS - 1e-3 and e.coverage <= hiS + 1e-3,
						`coverage at frame {e.frame}: {e.coverage} outside [{loS}, {hiS}]`
					)
					n += 1
				end
			end
			expect.truthy(n >= 4, `reads with coverage {n}`)
		end, { slow = true })
	end
end
