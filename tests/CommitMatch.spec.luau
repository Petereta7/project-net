--!strict
-- R-069 fix 3: commitDefence on the board-0 path (Bot.IntentBoard 0) dropped a read cell whose nearest member was
-- already taken (`if owner and not chosen[owner.id]`): a nearest-bot partition, "stays in its zone". With
-- Bot.CommitMatch 1 the cells go to the members by BotBrain.matchCells over the pairs a member makes (a run by the
-- cell's receive time - 0.1, or a pre-dive); a cell nobody makes stays unfilled.
--   * matchCells, pure: the greedy-nearest order fails and the match fills both cells; an unreachable cell stays
--     unfilled and its nearest member takes the next cell; the most mass first, then min-max arrival, then the least
--     total; ties are deterministic (same input, same match; first in the search order); n members > cells;
--     a perf row (12 cells x 5 members, every pair reachable);
--   * live through commitDefence (pin attacks at both pins x 3 defender layouts): flag 1 never commits a member to a
--     cell it can't make, never two members on one cell, covers at least the reachable mass flag 0 covers, and on at
--     least one scene fills a cell flag 0 dropped; flag 0 keeps the nearest-owner partition (pinned scene);
--   * board 1 ignores the knob; the TuneList row (0 .. 2, default 2 since the A-194 flip).
-- Mutations (run, reverted; 10 of 10 killed): the flag test dropped -> the live + flag-0 rows; the board test dropped ->
-- the board-1 row; the reach gate dropped (every pair a candidate) -> the live row (a stranded defender's late cell);
-- min-max reversed -> the order row; the total tie-break reversed -> the order row; mass reversed -> 5 rows; a member
-- not marked used -> 5 rows; the cached pre-dive unused -> the live row; the "stay unfilled" branch dropped -> 4 rows;
-- the mass bound off (a pure speed-up) -> the perf row.
-- A-194 variant (b), Bot.CommitMatch 2: the match over run pairs only, then each unfilled cell (read order) goes to its
-- nearest member if still free, which runs or pre-dives as at flag 0. Rows (live, the same 10 scenes): mode 2 runs a
-- member to a cell flag 0 dropped; mode 1 pre-dives a member onto a cell and mode 2 does not; a mode-2 pre-dive is
-- always its cell's nearest member, and a non-owner always makes its cell by a run; a matched member is never
-- reassigned to a leftover cell (pinned: opposite pin, layout 3, the top cell stays unfilled); TuneList 0 .. 2.
-- Mutations (run in a scratch worktree, reverted; 6 of 6 killed): a pre-dive allowed inside the match; the leftover pass
-- skipped; a leftover owner never pre-dives; the leftover ignores "still free"; mode 1 acts as 2 (also the flag-1 row);
-- mode 2 acts as 1.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local Timing = require("./Timing")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y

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

-- A's set to its opposite / outside pin (zSign 1 / -1), B defends (+X)
local function pinSet(option: string): Trajectory.Trajectory
	local from = Vector3.new(-10, 9, 0)
	local old = Trajectory.new(from, Vector3.zero, 0)
	local point = BotTeam.attackPoint(-1, option, 0)
	local dir, aim = BotBrain.setAim(from, point, -1)
	return TouchMath.buildSet(old, 0, dir, aim, false, 1)
end

-- B's three back defenders at `back` (ids 14, 15, 16); B's front row at the net blocks
local function pinWorld(traj: Trajectory.Trajectory, now: number, back: { Vector3 }): BotBrain.World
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
		bot(13, "B", Vector3.new(2, STAND, pin), 4),
		bot(14, "B", back[1], 5),
		bot(15, "B", back[2], 1),
		bot(16, "B", back[3], 6),
	}
	return {
		now = now,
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
	} :: any
end

local LAYOUTS: { { Vector3 } } = {
	{ Vector3.new(40, STAND, 14), Vector3.new(40, STAND, -14), Vector3.new(26, STAND, 0) },
	-- two defenders bunched on one side: the nearest-owner partition leaves the far side to one bot
	{ Vector3.new(30, STAND, 10), Vector3.new(34, STAND, 14), Vector3.new(38, STAND, 6) },
	{ Vector3.new(22, STAND, -12), Vector3.new(26, STAND, -16), Vector3.new(44, STAND, 0) },
	-- one defender stranded in the far back corner: some cells only the other two make
	{ Vector3.new(24, STAND, 12), Vector3.new(28, STAND, 4), Vector3.new(47, STAND, -21) },
	{ Vector3.new(24, STAND, -12), Vector3.new(28, STAND, -4), Vector3.new(47, STAND, 21) },
}

type Commit = {
	tasks: { [number]: BotBrain.Task },
	audit: { [string]: any },
	w: BotBrain.World,
}

-- commitDefence at the hitter's take-off on `option`'s set, for layout `back`
local function commit(option: string, back: { Vector3 }): Commit
	local traj = pinSet(option)
	local tc = Trajectory.timeAtHeight(traj, 14) :: number
	local contact = Trajectory.positionAt(traj, tc)
	local facing = Vector3.xAxis
	local right = facing:Cross(Vector3.yAxis)
	local hand = Vector3.new(contact.X, STAND, contact.Z)
		- facing * Tune.get("Spike.HandForward")
		- right * Tune.get("Spike.HandSide")
	local w = pinWorld(traj, tc - 0.5, back)
	w.bots[2].pos = hand
	w.bots[2].facing = facing
	w.bots[2].airborne = true
	local audit: { [string]: any } = { wantCells = true }
	w.intentAudit = audit
	local tasks = BotBrain.commitDefence(w, "B", w.bots[2], nil)
	return { tasks = tasks, audit = audit, w = w }
end

-- the claimed cells: member id -> the audit cell row ({ X, Z, p, shadowed, receive X, receive Z, mask })
local function claims(c: Commit): { [number]: { number } }
	local out: { [number]: { number } } = {}
	for _, m in c.audit.members do
		if m[6] > 0 then
			out[m[1]] = c.audit.cells[m[6]]
		end
	end
	return out
end

-- does member `id` make the cell at receive point (x, z): a run by the receive time - 0.1 (the matcher's run gate)
local function runsTo(w: BotBrain.World, id: number, task: BotBrain.Task?): boolean
	local b: BotBrain.BotView? = nil
	for _, x in w.bots do
		if x.id == id then
			b = x
		end
	end
	assert(b and task)
	if task.kind == "predive" then
		return task.diveAt ~= nil
	end
	return BotBrain.motion.reaches(b.pos, task.goal, b.stamina, BotBrain.reaction(1), w.now, task.goalAt)
end

local function mass(cl: { [number]: { number } }, reachableOnly: Commit?): number
	local m = 0
	for id, cell in cl do
		if reachableOnly == nil or runsTo(reachableOnly.w, id, reachableOnly.tasks[id]) then
			m += cell[3]
		end
	end
	return m
end

-- is member `id` its claimed cell's nearest member by BotBrain arrival (the flag-0 owner; a tie counts)
local function nearestOf(w: BotBrain.World, id: number, cell: { number }): boolean
	local p = Vector3.new(cell[5], STAND, cell[6])
	local mine, best = math.huge, math.huge
	for _, b in w.bots do
		if b.team == "B" and b.id >= 14 then
			local t =
				BotBrain.motion.travel(Vector3.new(b.pos.X - p.X, 0, b.pos.Z - p.Z).Magnitude, b.stamina)
			best = math.min(best, t)
			if b.id == id then
				mine = t
			end
		end
	end
	return mine <= best + 1e-9
end

return function(test)
	test("R-069 fix 3: matchCells fills both cells where the greedy nearest order drops one", function()
		-- cell 1: member 1 is nearest (1.0 vs 1.2); cell 2: only member 1 makes it. Greedy: 1 -> cell 1, cell 2 dropped.
		local m = BotBrain.matchCells({ 0.5, 0.3 }, { { 1.0, 1.2 }, { 0.9 } }, 2)
		expect.equal(m[1], 2, "member 1 takes the cell only it makes")
		expect.equal(m[2], 1, "member 2 takes the other")
	end)

	test(
		"R-069 fix 3: matchCells leaves an unreachable cell unfilled; its nearest member takes the next",
		function()
			-- cell 1 (the most likely) nobody makes; cell 2 member 2, cell 3 member 1
			local m = BotBrain.matchCells({ 0.4, 0.3, 0.2 }, { {}, { nil :: any, 0.8 }, { 0.7, 0.6 } }, 2)
			expect.equal(m[1], 3)
			expect.equal(m[2], 2)
			local filled = 0
			for _, i in m do
				expect.truthy(i ~= 1, "cell 1 is unreachable")
				filled += 1
			end
			expect.equal(filled, 2)
			-- no pair at all -> empty
			expect.equal(next(BotBrain.matchCells({ 0.5 }, { {} }, 3)), nil)
			expect.equal(next(BotBrain.matchCells({}, {}, 3)), nil)
		end
	)

	test(
		"R-069 fix 3: matchCells order: most mass, then min-max arrival, then least total, then search order",
		function()
			-- mass first: one member, cells 0.2 (fast) vs 0.3 (slow) -> the 0.3 cell
			expect.equal(BotBrain.matchCells({ 0.3, 0.2 }, { { 2.0 }, { 0.1 } }, 1)[1], 1)
			-- two cells can't both be filled by one member: the heavier one; two members, two cells: both
			-- min-max: both matchings cover both cells; (1->1, 2->2) latest 1.5, (1->2, 2->1) latest 1.1
			local mm = BotBrain.matchCells({ 0.3, 0.3 }, { { 0.2, 1.1 }, { 1.0, 1.5 } }, 2)
			expect.equal(mm[1], 2, "min-max: member 1 on cell 2")
			expect.equal(mm[2], 1, "min-max: member 2 on cell 1")
			-- same latest (1.5), totals 2.0 vs 3.0 -> the lower total (found first; the reversed order would take the other)
			local mt = BotBrain.matchCells({ 0.3, 0.3 }, { { 0.5, 1.5 }, { 1.5, 1.5 } }, 2)
			expect.equal(mt[1], 1)
			expect.equal(mt[2], 2)
			-- full tie: the first in the search order (cell 1 tries member 1 first), every run the same
			for _ = 1, 3 do
				local mf = BotBrain.matchCells({ 0.3, 0.3 }, { { 1, 1 }, { 1, 1 } }, 2)
				expect.equal(mf[1], 1)
				expect.equal(mf[2], 2)
			end
			-- more members than cells: one stays free
			local mo = BotBrain.matchCells({ 0.5 }, { { 0.9, 0.4, 0.6 } }, 3)
			expect.equal(mo[2], 1)
			expect.equal(mo[1], nil)
			expect.equal(mo[3], nil)
		end
	)

	test("R-069 fix 3: matchCells perf: 12 cells x 5 members, every pair reachable, <= 5 ms", function()
		local m: { number } = {}
		local cost: { { [number]: number } } = {}
		for i = 1, 12 do
			m[i] = 0.3 / i
			cost[i] = {}
			for j = 1, 5 do
				cost[i][j] = 0.2 + ((i * 7 + j * 3) % 11) / 10
			end
		end
		local out: { [number]: number } = {}
		local timing = Timing.budgetOk(function(): number?
			out = BotBrain.matchCells(m, cost, 5)
			return nil
		end, 5)
		local n = 0
		for _, i in out do
			expect.truthy(i <= 5, "the five heaviest cells")
			n += 1
		end
		expect.equal(n, 5)
		expect.truthy(timing.ok, `matchCells: {timing.text}`)
	end, { nocache = true }) -- a wall-clock budget row: never cached

	test(
		"R-069 fix 3: live commitDefence: flag 1 commits only reachable, distinct cells, covers >= flag 0's reachable mass",
		function()
			local gained = 0
			for _, option in { "opposite", "outside" } do
				for li, back in LAYOUTS do
					local c0 = Tune.withOverrides(
						{ ["Bot.IntentBoard"] = 0, ["Bot.CommitMatch"] = 0 },
						function()
							return commit(option, back)
						end
					)
					local c1 = Tune.withOverrides(
						{ ["Bot.IntentBoard"] = 0, ["Bot.CommitMatch"] = 1 },
						function()
							return commit(option, back)
						end
					)
					local cl0, cl1 = claims(c0), claims(c1)
					local seen: { [number]: number } = {}
					for id, cell in cl1 do
						local t = c1.tasks[id]
						expect.truthy(
							t ~= nil,
							`{option} layout {li}: bot {id} claimed a cell but has no task`
						)
						expect.truthy(
							runsTo(c1.w, id, t),
							`{option} layout {li}: bot {id} committed to a cell it can't make`
						)
						local key = cell[1] * 1000 + cell[2]
						expect.equal(seen[key], nil, `{option} layout {li}: two members on one cell`)
						seen[key] = id
					end
					local r0, m1 = mass(cl0, c0), mass(cl1)
					expect.truthy(
						m1 >= r0 - 1e-9,
						`{option} layout {li}: flag 1 mass {m1} < flag 0 reachable {r0}`
					)
					-- a cell flag 0 dropped (or sent a late member to) that flag 1 fills
					if m1 > r0 + 1e-6 then
						gained += 1
					end
				end
			end
			expect.truthy(
				gained >= 1,
				"no scene where the match covers more than the nearest-owner partition"
			)
		end
	)

	test("R-069 fix 3: flag 0 keeps the nearest-owner partition; board 1 ignores the knob", function()
		for _, back in LAYOUTS do
			local a = Tune.withOverrides({ ["Bot.IntentBoard"] = 0, ["Bot.CommitMatch"] = 0 }, function()
				return commit("opposite", back)
			end)
			-- flag 0: every claimer is its cell's nearest member by BotBrain arrival (the old loop's owner)
			for id, cell in claims(a) do
				local p = Vector3.new(cell[5], STAND, cell[6])
				local mine = math.huge
				local best = math.huge
				for _, b in a.w.bots do
					if b.team == "B" and b.id >= 14 then
						local t = BotBrain.motion.travel(
							Vector3.new(b.pos.X - p.X, 0, b.pos.Z - p.Z).Magnitude,
							b.stamina
						)
						best = math.min(best, t)
						if b.id == id then
							mine = t
						end
					end
				end
				expect.near(mine, best, 1e-9)
			end
			local b0 = Tune.withOverrides({ ["Bot.IntentBoard"] = 1, ["Bot.CommitMatch"] = 0 }, function()
				return commit("opposite", back)
			end)
			local b1 = Tune.withOverrides({ ["Bot.IntentBoard"] = 1, ["Bot.CommitMatch"] = 1 }, function()
				return commit("opposite", back)
			end)
			for id, t in b0.tasks do
				local u = b1.tasks[id]
				expect.truthy(
					u ~= nil and u.kind == t.kind and u.goal == t.goal,
					`board 1 bot {id} moved by the knob`
				)
			end
			for id in b1.tasks do
				expect.truthy(b0.tasks[id] ~= nil, `board 1 bot {id} gained a task from the knob`)
			end
		end
	end)

	test(
		"A-194: CommitMatch 2: runs fill cells flag 0 dropped; no match pre-dives; a pre-dive only by the cell's nearest",
		function()
			local runGain, mode1Only, leftDives = 0, 0, 0
			for _, option in { "opposite", "outside" } do
				for li, back in LAYOUTS do
					local c: { [number]: Commit } = {}
					for mode = 0, 2 do
						c[mode] = Tune.withOverrides(
							{ ["Bot.IntentBoard"] = 0, ["Bot.CommitMatch"] = mode },
							function()
								return commit(option, back)
							end
						)
					end
					local function key(cell: { number }): number
						return cell[1] * 1000 + cell[2]
					end
					local flag0: { [number]: boolean } = {}
					for _, cell in claims(c[0]) do
						flag0[key(cell)] = true
					end
					local seen: { [number]: number } = {}
					for id, cell in claims(c[2]) do
						local t = c[2].tasks[id] :: BotBrain.Task
						local tag = `{option} layout {li} bot {id}`
						expect.equal(seen[key(cell)], nil, `{tag}: two members on one cell`)
						seen[key(cell)] = id
						local nearest = nearestOf(c[2].w, id, cell)
						if t.kind == "predive" then
							-- only the leftover pass pre-dives, and only the cell's flag-0 owner
							expect.truthy(nearest, `{tag}: pre-dives onto a cell it isn't nearest to`)
							leftDives += 1
						else
							expect.truthy(
								nearest or runsTo(c[2].w, id, t),
								`{tag}: a non-owner committed to a cell it can't run to`
							)
							if not flag0[key(cell)] and runsTo(c[2].w, id, t) then
								runGain += 1
							end
						end
					end
					-- a member mode 1 pre-dives onto a cell that mode 2 doesn't
					local cl2 = claims(c[2])
					for id, cell in claims(c[1]) do
						local t1 = c[1].tasks[id] :: BotBrain.Task
						local t2 = c[2].tasks[id]
						local same = cl2[id] ~= nil and key(cl2[id]) == key(cell)
						if t1.kind == "predive" and not (same and t2 and t2.kind == "predive") then
							mode1Only += 1
						end
					end
				end
			end
			-- pinned (opposite pin, layout 3): the most likely cell nobody runs to has bot 14 as its nearest member, but the
			-- match ran 14 elsewhere, so A-194's leftover rule (nearest member, if still free) leaves that cell unfilled
			local p3 = Tune.withOverrides({ ["Bot.IntentBoard"] = 0, ["Bot.CommitMatch"] = 2 }, function()
				return commit("opposite", LAYOUTS[3])
			end)
			local top: { number }? = nil
			for _, cell in p3.audit.cells do
				if top == nil or cell[3] > (top :: { number })[3] then
					top = cell
				end
			end
			assert(top)
			local t14 = p3.tasks[14]
			expect.truthy(
				t14 ~= nil and t14.kind ~= "predive" and runsTo(p3.w, 14, t14),
				"bot 14 keeps its matched run"
			)
			for id, cell in claims(p3) do
				expect.truthy(cell ~= top, `bot {id} took the top cell: a matched member was reassigned`)
			end
			expect.truthy(runGain >= 1, "no scene where mode 2 runs a member to a cell flag 0 dropped")
			expect.truthy(
				mode1Only >= 1,
				"no scene where mode 1 pre-dives a member onto a cell and mode 2 does not"
			)
			expect.truthy(leftDives >= 1, "no leftover cell pre-dived by its owner (the flag-0 rule)")
		end
	)

	test(
		"R-069 fix 3 / A-194: Bot.CommitMatch TuneList row (0 .. 2 step 1, default 2: A-194 flip)",
		function()
			local row = nil
			for _, e in TuneList.Entries do
				if e.path == "Bot.CommitMatch" then
					row = e
				end
			end
			expect.truthy(row ~= nil, "TuneList Bot.CommitMatch")
			local r = row :: any
			expect.equal(r.min, 0)
			expect.equal(r.max, 2)
			expect.equal(r.step, 1)
			expect.equal(Config.Bot.CommitMatch, 2)
		end
	)
end
