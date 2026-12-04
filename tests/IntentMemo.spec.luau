--!strict
-- T-097 part 2 slice 2c + A-107 + R-144 (T-171.2: Bot.IntentKeep's kept board, the frozen set read, the intent tick and
-- Config.Bot.IntentTickHz deleted): the team's memo kept across plan points (World.intent) holds only R-144's base
-- tasks; every plan point and the take-off commit read the defenders now on a fresh board.
--   * the take-off commit reads the defenders now (= the plain slice 2b call on the same world; the read moved with the
--     defenders, so the row has teeth); the memo keeps the base tasks and nothing else;
--   * a later plan point reads the defenders now (= the plain call on the same world; teeth: the drifted world gives
--     other tasks than the set's plan point);
--   * R-144: at the take-off commit a member with no pick on an intent run gets the planner's task from the last plan
--     point back (memo.base), re-stamped;
--   * board 0 keeps no memo; no World.intent = the slice 2b behaviour (assign's picks identical).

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

-- Tune overrides: the intent board on.
local BOARD: { [string]: number } = { ["Bot.IntentBoard"] = 1 }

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
		"R-144: at the take-off commit a member with no pick leaves its intent spot for its planner task",
		function()
			Tune.withOverrides(BOARD, function()
				local traj = pinSet()
				local intent = BotBrain.newIntent()
				local tasks = BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
				local memo = intent.B :: BotBrain.IntentMemo
				local lost: number? = nil
				for bid, t in tasks do
					if bid >= 11 and t.defence == "intent" and (lost == nil or bid < (lost :: number)) then
						lost = bid
					end
				end
				expect.truthy(lost ~= nil, "some bot claimed a cell at the set")
				local base = (memo.base :: { [number]: BotBrain.Task })[lost :: number]
				expect.truthy(
					base ~= nil and base.defence ~= "intent",
					"the planner's task at the set is kept"
				)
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
				expect.near(t.goalAt, now + 3, 1e-9)
				-- mutation teeth: without the memo (no World.intent) the same commit leaves the bot's intent task alone
				local w2 = pinWorld(traj, now)
				moveTo(w2, tasks)
				takeoff(traj, w2)
				for _, b in w2.bots do
					if b.id == lost then
						b.pos = Vector3.new(400, STAND, 0)
					end
				end
				w2.prev = tasks
				expect.equal(
					BotBrain.commitDefence(w2, "B", w2.bots[2], nil)[lost :: number],
					nil,
					"no memo: no base task to go back to"
				)
			end)
		end
	)

	test(
		"A-107: the take-off commit reads the defenders now on a fresh board; the memo keeps the base only",
		function()
			Tune.withOverrides(BOARD, function()
				local traj = pinSet()
				local intent = BotBrain.newIntent()
				local tasks = BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
				local memo = intent.B :: BotBrain.IntentMemo
				expect.truthy(memo ~= nil and memo.base ~= nil, "R-144's base tasks are kept")
				local fields = 0
				for k in memo :: any do
					expect.truthy(k == "key" or k == "base", `memo field {k}`)
					fields += 1
				end
				expect.equal(fields, 2, "the memo holds the set key and the base tasks only")
				local now = takeoffAt(traj)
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
			end)
		end
	)

	test("A-107: a later plan point reads the defenders now on a fresh board", function()
		Tune.withOverrides(BOARD, function()
			local traj = pinSet()
			local intent = BotBrain.newIntent()
			local first = BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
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
			local got = BotBrain.assign(w, "B", never)
			local w2 = pinWorld(traj, 0.2)
			drift(w2)
			local plain = BotBrain.assign(w2, "B", never)
			expect.truthy(sameTasks(got, plain), "the second plan point = a fresh read + board")
			-- teeth (the mutation "the set's read kept"): the drifted world's tasks differ from the set's plan point
			expect.truthy(not sameTasks(got, first), "the drifted defenders give other tasks")
		end)
	end)

	test("board 0 keeps no memo", function()
		local traj = pinSet()
		local intent = BotBrain.newIntent()
		BotBrain.assign(pinWorld(traj, 0.05, intent), "B", never)
		expect.equal(intent.B, nil, "board 0 keeps no read")
	end)

	test("no World.intent: assign and commitDefence are the slice 2b ones (same picks)", function()
		Tune.withOverrides(BOARD, function()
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
