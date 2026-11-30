--!strict
-- T-097 part 2 slice 2c (A-100): the team's intent board kept across plan points (World.intent), the lane read frozen
-- once per attack, the claims locked at the take-off commit, and BotDriver.intentTick at Config.Bot.IntentTickHz.
--   * frozen snapshot: the read made at the opponents' set (assign -> readSpots) is the one the take-off pass uses,
--     however far the defenders moved in between (same cells, same p); a read rebuilt from the moved defenders
--     differs, so the row has teeth (the "recompute at take-off" mutation fails it);
--   * another hitter on the same set: a new read id and a fresh board, built from the defenders as they stood at the
--     first read (not from where they moved);
--   * the take-off commit locks the kept board: BotBrain.intentTick gives nothing after it;
--   * the tick between the set and the take-off: bots standing on their claims get no new task over 0.6 s of ticks
--     (no dithering); a bot whose current task is not its claimed spot is sent back to it; a blocker is never a member;
--   * BotDriver.intentTick: board 0 returns before building a world; only the opponents' set; one pass per
--     1 / IntentTickHz; passive / busy bodies keep their task;
--   * no World.intent = the slice 2b behaviour (assign's picks identical).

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

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

return function(test)
	test(
		"the read frozen at the set is the one the take-off pass uses, however the defenders moved",
		function()
			Tune.withOverrides({ ["Bot.IntentBoard"] = 1 }, function()
				local traj = pinSet()
				local intent = BotBrain.newIntent()
				local tasks = BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
				local memo = intent.B
				expect.truthy(memo ~= nil and memo.odds ~= nil, "the set's read is kept")
				local frozen = (memo :: BotBrain.IntentMemo).odds :: { BotTeam.LaneOdd }
				local id0 = (memo :: BotBrain.IntentMemo).id
				local hitter0 = (memo :: BotBrain.IntentMemo).hitter
				expect.truthy(#frozen > 0, "a read at the set")
				local now = takeoffAt(traj)
				local w = pinWorld(traj, now, intent)
				moveTo(w, tasks)
				takeoff(traj, w)
				expect.equal(hitter0, 2, "the set's read predicts A's pin hitter (the one who takes off)")
				local _, odds = BotBrain.commitDefence(w, "B", w.bots[2], nil)
				expect.truthy(odds ~= nil, "a read at the take-off")
				expect.truthy(sameOdds(odds :: any, frozen), "the take-off pass reads the frozen snapshot")
				expect.equal(
					(memo :: BotBrain.IntentMemo).id,
					id0,
					"same read id: the board keeps its claims"
				)
				-- teeth: the take-off read rebuilt from the moved defenders is a different read
				local w2 = pinWorld(traj, now)
				moveTo(w2, tasks)
				takeoff(traj, w2)
				local _, freshOdds = BotBrain.commitDefence(w2, "B", w2.bots[2], nil)
				expect.truthy(
					not sameOdds(freshOdds :: any, frozen),
					"a read from the moved defenders differs (row has teeth)"
				)
			end)
		end
	)

	test(
		"another hitter on the same set: a new read from the defenders as they stood at the first read",
		function()
			Tune.withOverrides({ ["Bot.IntentBoard"] = 1 }, function()
				local traj = pinSet()
				local intent = BotBrain.newIntent()
				local tasks = BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
				local memo = intent.B :: BotBrain.IntentMemo
				local id0, board0 = memo.id, memo.board
				local defs0 = memo.defs :: { BotTeam.Defender }
				local now = takeoffAt(traj)
				local w = pinWorld(traj, now, intent)
				moveTo(w, tasks)
				takeoff(traj, w)
				-- the same body under another id: the read's hitter changed
				w.bots[2].id = 7
				local _, odds = BotBrain.commitDefence(w, "B", w.bots[2], nil)
				expect.equal(memo.id, id0 + 1, "a new read id")
				expect.truthy(memo.board ~= board0, "a fresh board")
				expect.equal(memo.hitter, 7)
				expect.truthy(memo.defs == defs0, "the defenders stay the first read's")
				-- the frozen defenders, not the moved ones: rebuilt by hand from defs0 at the same visible attack
				local w2 = pinWorld(traj, now)
				moveTo(w2, tasks)
				takeoff(traj, w2)
				w2.bots[2].id = 7
				local _, moved = BotBrain.commitDefence(w2, "B", w2.bots[2], nil)
				expect.truthy(
					not sameOdds(odds :: any, moved :: any),
					"not the read from the moved defenders"
				)
			end)
		end
	)

	test("the take-off commit locks the kept board; the tick gives nothing after it", function()
		Tune.withOverrides({ ["Bot.IntentBoard"] = 1 }, function()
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
			Tune.withOverrides({ ["Bot.IntentBoard"] = 1 }, function()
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
			Tune.withOverrides({ ["Bot.IntentBoard"] = 1 }, function()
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
		Tune.withOverrides({ ["Bot.IntentBoard"] = 1 }, function()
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
