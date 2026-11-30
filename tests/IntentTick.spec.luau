--!strict
-- T-097 part 2 slice 2c (A-100, A-106, R-144): the team's intent board kept across plan points (World.intent), the set
-- read frozen once per attack for the plan points and ticks, the take-off commit's own live read, and
-- BotDriver.intentTick at Config.Bot.IntentTickHz.
--   * A-106 take-off: the commit reads the defenders where they stand at the take-off (= a commit with no kept board on
--     the same world; differs from the frozen set read after the defenders moved, so the row has teeth), under a new
--     read id, and locks the board right after (no tick changes anything); another hitter at the take-off reads now too;
--   * the take-off commit locks the kept board: BotBrain.intentTick gives nothing after it;
--   * the tick between the set and the take-off: bots standing on their claims get no new task over 0.6 s of ticks
--     (no dithering); a bot whose current task is not its claimed spot is sent back to it; a blocker is never a member;
--   * R-144: a bot that loses its claim (in a tick or at the commit) while on an intent run gets the planner's task from
--     the last plan point back (memo.base), re-stamped; a member with no pick on a non-intent task keeps it;
--   * BotDriver.intentTick: board 0 returns before building a world; only the opponents' set; one pass per
--     1 / IntentTickHz; passive / busy bodies keep their task;
--   * no World.intent = the slice 2b behaviour (assign's picks identical);
--   * A-107 Bot.IntentKeep: the rows above are the kept board (1); with 0 every plan point and the take-off commit read
--     the defenders now on a fresh board (= the plain slice 2b call on the same world, and the take-off read moved with
--     the defenders), no read / board is kept, no tick runs (the driver builds no world); R-144's commit row runs for
--     both values; with 1 a later plan point keeps the set's read (the "IntentKeep ignored" mutation's teeth).

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local TeamIntent = require("../src/shared/TeamIntent")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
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

-- A sets its opposite pin; B defends with its front row at the net (IntentDefence's pin world).
local function pinSet(): Trajectory.Trajectory
	local from = Vector3.new(-10, 9, 0)
	local old = Trajectory.new(from, Vector3.zero, 0)
	local point = BotTeam.attackPoint(-1, "opposite", 0)
	local dir, aim = BotBrain.setAim(from, point, -1)
	return TouchMath.buildSet(old, 0, dir, aim, false, 1)
end

local function pinWorld(
	traj: Trajectory.Trajectory,
	now: number,
	intent: { [string]: BotBrain.IntentMemo }?
): BotBrain.World
	local pin = Court.halfWidth() - Config.Bot.PinInset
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
		bots = {
			bot(1, "A", Vector3.new(-10, STAND, 0), 1),
			bot(2, "A", Vector3.new(-6, STAND, pin), 2),
			bot(3, "A", Vector3.new(-30, STAND, -10), 3),
			bot(4, "A", Vector3.new(-40, STAND, 10), 4),
			bot(5, "A", Vector3.new(-40, STAND, -10), 5),
			bot(6, "A", Vector3.new(-25, STAND, 0), 6),
			bot(11, "B", Vector3.new(2, STAND, -pin), 2),
			bot(12, "B", Vector3.new(2, STAND, 0), 3),
			bot(13, "B", Vector3.new(2, STAND, pin), 4),
			bot(14, "B", Vector3.new(40, STAND, 14), 5),
			bot(15, "B", Vector3.new(40, STAND, -14), 1),
			bot(16, "B", Vector3.new(26, STAND, 0), 6),
		},
		oneVsOne = false,
		rng = BotBrain.rng(9),
		difficulty = 1,
		intent = intent,
	}
end

local function never(): boolean
	return false
end

-- The hitter (A's bot 2) in the air under the set, contact tc; the world at `now`.
local function takeoff(traj: Trajectory.Trajectory, w: BotBrain.World)
	local tc = Trajectory.timeAtHeight(traj, 14) :: number
	local contact = Trajectory.positionAt(traj, tc)
	local facing = Vector3.xAxis
	local right = facing:Cross(Vector3.yAxis)
	w.bots[2].pos = Vector3.new(contact.X, STAND, contact.Z)
		- facing * Tune.get("Spike.HandForward")
		- right * Tune.get("Spike.HandSide")
	w.bots[2].facing = facing
	w.bots[2].airborne = true
end

local function takeoffAt(traj: Trajectory.Trajectory): number
	return (Trajectory.timeAtHeight(traj, 14) :: number) - 0.5
end

local function sameOdds(a: { BotTeam.LaneOdd }, b: { BotTeam.LaneOdd }): boolean
	if #a ~= #b then
		return false
	end
	for i, o in a do
		if o.cell ~= b[i].cell or math.abs(o.p - b[i].p) > 1e-12 then
			return false
		end
	end
	return true
end

-- Move B's back-row bots onto the goals assign gave them (where their claims took them).
local function moveTo(w: BotBrain.World, tasks: { [number]: BotBrain.Task })
	for _, b in w.bots do
		local t = tasks[b.id]
		if b.team == "B" and t and t.kind ~= "block" then
			b.pos = Vector3.new(t.goal.X, STAND, t.goal.Z)
		end
	end
end

-- Tune overrides: the intent board on, Bot.IntentKeep = `v` (A-107).
local function kept(v: number): { [string]: number }
	return { ["Bot.IntentBoard"] = 1, ["Bot.IntentKeep"] = v }
end

local function sameTasks(a: { [number]: BotBrain.Task }, b: { [number]: BotBrain.Task }): boolean
	for id, t in a do
		local u = b[id]
		if u == nil or t.kind ~= u.kind or t.defence ~= u.defence or (t.goal - u.goal).Magnitude > 1e-12 then
			return false
		end
	end
	for id in b do
		if a[id] == nil then
			return false
		end
	end
	return true
end

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

return function(test)
	test(
		"A-106: the take-off commit reads the defenders where they stand, under a new read id, and locks",
		function()
			Tune.withOverrides(kept(1), function()
				local traj = pinSet()
				local intent = BotBrain.newIntent()
				local tasks = BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
				local memo = intent.B
				expect.truthy(memo ~= nil and memo.odds ~= nil, "the set's read is kept")
				local frozen = (memo :: BotBrain.IntentMemo).odds :: { BotTeam.LaneOdd }
				local id0 = (memo :: BotBrain.IntentMemo).id
				expect.equal(
					(memo :: BotBrain.IntentMemo).hitter,
					2,
					"the set's read predicts A's pin hitter"
				)
				expect.truthy(#frozen > 0, "a read at the set")
				local now = takeoffAt(traj)
				-- ticks before the take-off still see the frozen read
				local wt = pinWorld(traj, now - 0.1, intent)
				moveTo(wt, tasks)
				wt.prev = tasks
				BotBrain.intentTick(wt, "B")
				expect.truthy((memo :: BotBrain.IntentMemo).odds == frozen, "the ticks keep the frozen read")
				local w = pinWorld(traj, now, intent)
				moveTo(w, tasks)
				takeoff(traj, w)
				local _, odds = BotBrain.commitDefence(w, "B", w.bots[2], nil)
				expect.truthy(odds ~= nil, "a read at the take-off")
				-- teeth: the defenders moved since the set, so the live read differs from the frozen one
				expect.truthy(
					not sameOdds(odds :: any, frozen),
					"the take-off reads the moved defenders, not the set read"
				)
				-- and it IS the live read: the same as a commit with no kept board on the same world
				local w2 = pinWorld(traj, now)
				moveTo(w2, tasks)
				takeoff(traj, w2)
				local _, live = BotBrain.commitDefence(w2, "B", w2.bots[2], nil)
				expect.truthy(
					sameOdds(odds :: any, live :: any),
					"the take-off read = the read from the defenders now"
				)
				expect.equal((memo :: BotBrain.IntentMemo).id, id0 + 1, "a new read id")
				expect.truthy(
					TeamIntent.locked((memo :: BotBrain.IntentMemo).board :: TeamIntent.Board, now),
					"locked right after the read"
				)
				local after = pinWorld(traj, now + 0.1, intent)
				local off: { [number]: BotBrain.Task } = {}
				for id in tasks do
					off[id] = { kind = "base", goal = Vector3.new(30, STAND, 0), defence = "intent" }
				end
				after.prev = off
				expect.equal(
					count(BotBrain.intentTick(after, "B")),
					0,
					"no tick changes anything after the lock"
				)
			end)
		end
	)

	test(
		"A-106: another hitter at the take-off just reads now (new id, the defenders where they stand)",
		function()
			Tune.withOverrides(kept(1), function()
				local traj = pinSet()
				local intent = BotBrain.newIntent()
				local tasks = BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
				local memo = intent.B :: BotBrain.IntentMemo
				local id0 = memo.id
				local defs0 = memo.defs
				local now = takeoffAt(traj)
				local w = pinWorld(traj, now, intent)
				moveTo(w, tasks)
				takeoff(traj, w)
				w.bots[2].id = 7
				local _, odds = BotBrain.commitDefence(w, "B", w.bots[2], nil)
				expect.equal(memo.id, id0 + 1, "a new read id")
				expect.equal(memo.hitter, 7)
				expect.truthy(memo.defs ~= defs0, "the defenders are the take-off's, not the set's")
				local w2 = pinWorld(traj, now)
				moveTo(w2, tasks)
				takeoff(traj, w2)
				w2.bots[2].id = 7
				local _, live = BotBrain.commitDefence(w2, "B", w2.bots[2], nil)
				expect.truthy(sameOdds(odds :: any, live :: any), "the read from the defenders now")
			end)
		end
	)

	test("the take-off commit locks the kept board; the tick gives nothing after it", function()
		Tune.withOverrides(kept(1), function()
			local traj = pinSet()
			local intent = BotBrain.newIntent()
			local tasks = BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
			local now = takeoffAt(traj)
			local w = pinWorld(traj, now, intent)
			takeoff(traj, w)
			BotBrain.commitDefence(w, "B", w.bots[2], nil)
			local memo = intent.B :: BotBrain.IntentMemo
			expect.truthy(TeamIntent.locked(memo.board :: TeamIntent.Board, now), "locked at the take-off")
			local wt = pinWorld(traj, now + 0.1, intent)
			local prev: { [number]: BotBrain.Task } = {}
			for id, t in tasks do
				prev[id] = { kind = "base", goal = Vector3.new(30, STAND, 0) }
				local _ = t
			end
			wt.prev = prev -- every bot off its claim: an unlocked tick would send them back
			expect.equal(count(BotBrain.intentTick(wt, "B")), 0, "no tick after the lock")
			-- an earlier lock stays
			TeamIntent.lock(memo.board :: TeamIntent.Board, now + 5)
			expect.near((memo.board :: any).snapshot.lockAt, now, 1e-12)
		end)
	end)

	test(
		"ticks between the set and the take-off: no dithering, a bot off its claim goes back, blockers stay out",
		function()
			Tune.withOverrides(kept(1), function()
				local traj = pinSet()
				local intent = BotBrain.newIntent()
				local tasks = BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
				local claimed: { number } = {}
				for id, t in tasks do
					if id >= 11 and t.defence == "intent" then
						table.insert(claimed, id)
					end
				end
				table.sort(claimed)
				expect.truthy(#claimed >= 1, "some bot claimed a cell at the set")
				-- 0.6 s of ticks at 12 Hz, everybody standing where assign sent it: nothing changes
				local g = 0.05
				local ticks = 0
				while g < 0.65 do
					g += 1 / Config.Bot.IntentTickHz
					local w = pinWorld(traj, g, intent)
					moveTo(w, tasks)
					w.prev = tasks
					local out = BotBrain.intentTick(w, "B")
					expect.equal(count(out), 0, `tick at {g}: a bot standing on its claim was retasked`)
					ticks += 1
				end
				expect.truthy(ticks >= 7, "the ticks ran")
				-- one claimed bot is sent elsewhere (another plan's task): the tick sends it back to its claim's spot
				local id = claimed[1]
				local w = pinWorld(traj, g + 0.01, intent)
				moveTo(w, tasks)
				local prev = table.clone(tasks)
				prev[id] = { kind = "base", goal = Vector3.new(44, STAND, 0) }
				w.prev = prev
				local out = BotBrain.intentTick(w, "B")
				expect.equal(count(out), 1, "only the bot off its claim")
				local t = out[id]
				expect.truthy(t ~= nil, "the bot off its claim is retasked")
				expect.equal(t.defence, "intent")
				expect.near(t.goal.X, tasks[id].goal.X, 1e-9)
				expect.near(t.goal.Z, tasks[id].goal.Z, 1e-9)
				-- a blocker is never a member: even with a stale block task off the claim, it gets nothing
				for bid, bt in tasks do
					if bt.kind == "block" then
						expect.equal(out[bid], nil, `blocker {bid} retasked`)
					end
				end
			end)
		end
	)

	test(
		"R-144: a bot that loses its claim in a tick gets its planner task back, not its old intent spot",
		function()
			Tune.withOverrides(kept(1), function()
				local traj = pinSet()
				local intent = BotBrain.newIntent()
				local tasks = BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
				local memo = intent.B :: BotBrain.IntentMemo
				local id: number? = nil
				for bid, t in tasks do
					if bid >= 11 and t.defence == "intent" and (id == nil or bid < (id :: number)) then
						id = bid
					end
				end
				expect.truthy(id ~= nil, "some bot claimed a cell at the set")
				local lost = id :: number
				local base = (memo.base :: { [number]: BotBrain.Task })[lost]
				expect.truthy(
					base ~= nil and base.defence ~= "intent",
					"the planner's task at the set is kept"
				)
				-- the claimed bot is carried out of reach of every cell: its claim goes, its task is still the intent run
				local g = 0.05 + 1 / Config.Bot.IntentTickHz
				local w = pinWorld(traj, g, intent)
				moveTo(w, tasks)
				for _, b in w.bots do
					if b.id == lost then
						b.pos = Vector3.new(400, STAND, 0)
					end
				end
				w.prev = tasks
				local out = BotBrain.intentTick(w, "B")
				local t = out[lost]
				expect.truthy(t ~= nil, "the bot that lost its claim is retasked")
				expect.truthy(t.defence ~= "intent", "not to an intent spot")
				expect.near(t.goal.X, base.goal.X, 1e-9)
				expect.near(t.goal.Z, base.goal.Z, 1e-9)
				expect.near(t.goalAt, g + 3, 1e-9)
				-- a member with no pick whose task is not an intent run keeps it
				local w2 = pinWorld(traj, g + 1 / Config.Bot.IntentTickHz, intent)
				moveTo(w2, tasks)
				for _, b in w2.bots do
					if b.id == lost then
						b.pos = Vector3.new(400, STAND, 0)
					end
				end
				local prev = table.clone(tasks)
				prev[lost] = t
				w2.prev = prev
				expect.equal(BotBrain.intentTick(w2, "B")[lost], nil, "a non-intent task stays")
			end)
		end
	)

	for _, keep in { 1, 0 } do
		test(
			`R-144 (IntentKeep {keep}): at the take-off commit a member with no pick leaves its intent spot for its planner task`,
			function()
				Tune.withOverrides(kept(keep), function()
					local traj = pinSet()
					local intent = BotBrain.newIntent()
					local tasks = BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
					local memo = intent.B :: BotBrain.IntentMemo
					local lost: number? = nil
					for bid, t in tasks do
						if
							bid >= 11
							and t.defence == "intent"
							and (lost == nil or bid < (lost :: number))
						then
							lost = bid
						end
					end
					expect.truthy(lost ~= nil, "some bot claimed a cell at the set")
					local base = (memo.base :: { [number]: BotBrain.Task })[lost :: number]
					local now = takeoffAt(traj)
					local w = pinWorld(traj, now, intent)
					moveTo(w, tasks)
					takeoff(traj, w)
					for _, b in w.bots do
						if b.id == lost then
							b.pos = Vector3.new(400, STAND, 0)
						end
					end
					w.prev = tasks
					local out = BotBrain.commitDefence(w, "B", w.bots[2], nil)
					local t = out[lost :: number]
					expect.truthy(t ~= nil, "the member with no pick is retasked")
					expect.equal(t.kind, "base")
					expect.truthy(t.defence ~= "intent", "not its old intent spot")
					expect.near(t.goal.X, base.goal.X, 1e-9)
					expect.near(t.goal.Z, base.goal.Z, 1e-9)
				end)
			end
		)
	end

	test(
		"A-107 IntentKeep 0: the take-off commit reads the defenders now on a fresh board; no read kept, no tick",
		function()
			Tune.withOverrides(kept(0), function()
				local traj = pinSet()
				local intent = BotBrain.newIntent()
				local tasks = BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
				local memo = intent.B :: BotBrain.IntentMemo
				expect.truthy(memo ~= nil and memo.base ~= nil, "R-144's base tasks are kept")
				expect.equal(memo.board, nil, "no kept board")
				expect.equal(memo.odds, nil, "no kept read")
				local now = takeoffAt(traj)
				-- no tick: every bot off its claim, still nothing
				local wt = pinWorld(traj, now - 0.1, intent)
				local off: { [number]: BotBrain.Task } = {}
				for id in tasks do
					off[id] = { kind = "base", goal = Vector3.new(30, STAND, 0), defence = "intent" }
				end
				wt.prev = off
				expect.equal(count(BotBrain.intentTick(wt, "B")), 0, "no intent tick with IntentKeep 0")
				-- the take-off commit after the defenders moved
				local w = pinWorld(traj, now, intent)
				moveTo(w, tasks)
				takeoff(traj, w)
				local c, odds = BotBrain.commitDefence(w, "B", w.bots[2], nil)
				-- teeth: the read is live (the defenders where they stood at the set give another read)
				local ws = pinWorld(traj, now)
				takeoff(traj, ws)
				local _, atSet = BotBrain.commitDefence(ws, "B", ws.bots[2], nil)
				expect.truthy(
					not sameOdds(odds :: any, atSet :: any),
					"the take-off read moved with the defenders"
				)
				-- and it is the plain slice 2b commit on the same world (read, picks)
				local w2 = pinWorld(traj, now)
				moveTo(w2, tasks)
				takeoff(traj, w2)
				local c2, live = BotBrain.commitDefence(w2, "B", w2.bots[2], nil)
				expect.truthy(sameOdds(odds :: any, live :: any), "the read from the defenders now")
				expect.truthy(sameTasks(c, c2), "the fresh board's picks")
				expect.equal(memo.board, nil, "still no kept board after the commit")
			end)
		end
	)

	test(
		"A-107 IntentKeep 0: a later plan point reads the defenders now on a fresh board (1 keeps the set's)",
		function()
			local function second(v: number): ({ [number]: BotBrain.Task }, { [number]: BotBrain.Task })
				local got, plain
				Tune.withOverrides(kept(v), function()
					local traj = pinSet()
					local intent = BotBrain.newIntent()
					BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
					-- B's back row drifts 10 studs toward the line side: a fresh read scores other cells open
					local function drift(w: BotBrain.World)
						for _, b in w.bots do
							if b.team == "B" and b.pos.X > 10 then
								b.pos += Vector3.new(0, 0, 10)
							end
						end
					end
					local w = pinWorld(traj, 0.2, intent)
					drift(w)
					got = BotBrain.assign(w, "B", never)
					local w2 = pinWorld(traj, 0.2)
					drift(w2)
					plain = BotBrain.assign(w2, "B", never)
				end)
				return got :: any, plain :: any
			end
			local got0, plain0 = second(0)
			expect.truthy(
				sameTasks(got0, plain0),
				"IntentKeep 0: the second plan point = a fresh read + board"
			)
			-- teeth (the mutation "IntentKeep ignored, always the kept board"): with 1 the frozen read gives other tasks
			local got1, plain1 = second(1)
			expect.truthy(
				not sameTasks(got1, plain1),
				"IntentKeep 1: the kept read differs on the same world"
			)
		end
	)

	test("A-107 IntentKeep 0: BotDriver.intentTick builds no world", function()
		Tune.withOverrides(kept(0), function()
			local traj = pinSet()
			local a: BotDriver.IntentAdapter = {
				ball = function(): (any?, string?)
					return traj, "Set"
				end,
				possession = function(): string?
					return "A"
				end,
				team = function(_team: string): { [number]: BotDriver.Body }
					error("IntentKeep 0 must not read the bodies")
				end,
				world = function(_team: string): BotBrain.World
					error("IntentKeep 0 must not build a world")
				end,
				assigned = function() end,
			}
			expect.equal(BotDriver.intentTick(a, BotDriver.newIntentState(BotBrain.newIntent()), 1), 0)
		end)
	end)

	test("board 0: intentTick gives nothing and the driver builds no world", function()
		local traj = pinSet()
		local intent = BotBrain.newIntent()
		local w = pinWorld(traj, 0.05, intent)
		local tasks = BotBrain.assign(w, "B", never)
		expect.equal(intent.B, nil, "board 0 keeps no read")
		w.prev = tasks
		expect.equal(count(BotBrain.intentTick(w, "B")), 0)
		local a: BotDriver.IntentAdapter = {
			ball = function(): (any?, string?)
				return traj, "Set"
			end,
			possession = function(): string?
				return "A"
			end,
			team = function(_team: string): { [number]: BotDriver.Body }
				error("board 0 must not read the bodies")
			end,
			world = function(_team: string): BotBrain.World
				error("board 0 must not build a world")
			end,
			assigned = function() end,
		}
		expect.equal(BotDriver.intentTick(a, BotDriver.newIntentState(intent), 1), 0)
	end)

	test(
		"BotDriver.intentTick: the opponents' set only, one pass per 1 / IntentTickHz, passive / busy keep their task",
		function()
			Tune.withOverrides(kept(1), function()
				local traj = pinSet()
				local intent = BotBrain.newIntent()
				local tasks = BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
				local claimed: { number } = {}
				for id, t in tasks do
					if id >= 11 and t.defence == "intent" then
						table.insert(claimed, id)
					end
				end
				table.sort(claimed)
				expect.truthy(#claimed >= 2, "two claimed bots for the passive / busy rows")
				local off = Vector3.new(44, STAND, 0)
				local bodies: { [number]: BotDriver.Body } = {}
				for id, t in tasks do
					if id >= 11 then
						bodies[id] = {
							task = if table.find(claimed, id) then { kind = "base", goal = off } else t,
						} :: any
					end
				end
				bodies[claimed[1]].passive = true
				bodies[claimed[2]].dive = {} :: any
				local kind = "Set"
				local worlds = 0
				local got: { [number]: BotBrain.Task } = {}
				local a: BotDriver.IntentAdapter = {
					ball = function(): (any?, string?)
						return traj, kind
					end,
					possession = function(): string?
						return "A"
					end,
					team = function(team: string): { [number]: BotDriver.Body }
						return if team == "B" then bodies else {}
					end,
					world = function(_team: string): BotBrain.World
						worlds += 1
						local w = pinWorld(traj, 0.2, intent)
						moveTo(w, tasks)
						return w
					end,
					assigned = function(id: number, task: BotBrain.Task)
						got[id] = task
					end,
				}
				local st = BotDriver.newIntentState(intent)
				kind = "Spike"
				expect.equal(BotDriver.intentTick(a, st, 0.2), 0, "not on a spike")
				expect.equal(worlds, 0)
				kind = "Set"
				local n = BotDriver.intentTick(a, st, 0.2)
				expect.equal(worlds, 1)
				expect.equal(
					n,
					#claimed - 2,
					"every claimed bot off its spot but the passive and the diving one"
				)
				expect.equal(got[claimed[1]], nil, "passive keeps its task")
				expect.equal(got[claimed[2]], nil, "diving keeps its task")
				expect.equal(
					BotDriver.intentTick(a, st, 0.2 + 0.5 / Config.Bot.IntentTickHz),
					0,
					"inside the period"
				)
				expect.equal(worlds, 1)
				BotDriver.intentTick(a, st, 0.2 + 1 / Config.Bot.IntentTickHz)
				expect.equal(worlds, 2, "the next period")
			end)
		end
	)

	test("no World.intent: assign and commitDefence are the slice 2b ones (same picks)", function()
		Tune.withOverrides(kept(1), function()
			local traj = pinSet()
			local plain = BotBrain.assign(pinWorld(traj, 0.05), "B", never)
			local kept = BotBrain.assign(pinWorld(traj, 0.05, BotBrain.newIntent()), "B", never)
			expect.equal(count(plain), count(kept))
			for id, t in plain do
				expect.truthy(kept[id] ~= nil, `bot {id}`)
				expect.near(t.goal.X, kept[id].goal.X, 1e-12)
				expect.near(t.goal.Z, kept[id].goal.Z, 1e-12)
				expect.equal(t.defence, kept[id].defence)
			end
			local now = takeoffAt(traj)
			local w0 = pinWorld(traj, now)
			takeoff(traj, w0)
			local w1 = pinWorld(traj, now, BotBrain.newIntent())
			takeoff(traj, w1)
			local c0, o0 = BotBrain.commitDefence(w0, "B", w0.bots[2], nil)
			local c1, o1 = BotBrain.commitDefence(w1, "B", w1.bots[2], nil)
			expect.truthy(sameOdds(o0 :: any, o1 :: any), "first read at the take-off = the plain read")
			expect.equal(count(c0), count(c1))
		end)
	end)
end
