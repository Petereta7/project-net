--!strict
-- R-063 fix 3: the dive search (BotBrain.diveOptions / bestDive / diveSearch, Bot.DiveSearch).
--   * the dive table: a ball the old one dive (diveTask: 70 % of the lunge at the descent through 1.6, straight at the
--     ball) can't make, because its fixed lunge needs a start far behind the bot, is planned by the search with a
--     shorter lunge (a different moment of the lunge, not 70 %); a ball beyond every dive gets none;
--   * a ball already inside a short lunge's box from where the bot stands: the start is the bot's own spot (no run);
--   * direction rows (human 1:40 PM Nov 28: "left, right, forward, back and diagonal"): a bot facing the net, a ball
--     only a dive can reach straight left / right / forward / back / each diagonal: the cheapest dive points within
--     one search step (360 / DIVE_DIRS) of the bearing to the ball, and its compass slot alone is feasible too;
--   * never a dive it can't make: for a table of ball paths x bot starts, every option's lunge box at its sample
--     holds the ball by TouchMath's own dive shape (diveSweepFraction, server tolerance 0), its press is after
--     now + reaction (the bot reaches the start by then), and the lunge stays >= NET_CLEAR on our side;
--   * determinism: the same call twice gives the same options; no rng draw in diveOptions;
--   * Bot.DiveSearch modes (0 / 1 / 2) and the TuneList row.
--   * the bid: diveBidCost = s to the press + DivePenalty (the old dive bid), above the arrival cost the search picks by.
-- Mutations (run once, reverted): one fixed lunge moment (u = 70 %) -> 4 rows fail; the bearing slot only (no compass) ->
-- the direction + never-make rows; the start not moved toward the bot -> the no-run row; no NET_CLEAR test -> never-make;
-- the box's sideways / along clamps dropped -> 3 rows each; no band top -> 3 rows; no reachW -> the dive-table row.
-- Equivalent (noted): the box width read as its length (the plan's margin leaves out the ball radius, so 2.25 still holds).
-- R-069 fix 2 / A-062 (Bot.Reflex 2, BotBrain.backupDive; diveOptions' `from`): mutations run in a scratch worktree, 7 of 8
-- killed: `from` ignored (dives from now); the noise not clamped at the decision; kind "dive" (it would own the ball);
-- the goal off the standing height; mode 2 at >= 0.5; the search cut at decideAt + 0.05 (the early-decision row); the
-- backup dive never wired (MatchLog.spec's ownersMiss row). Equivalent: `diveAt >= earliest` (a start exactly on the
-- decision instant needs t - u == from on the 1/120 x 1/60 grid, which the float sums never hit).

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotLimits = require("../src/shared/BotLimits")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local DiveMath = require("../src/shared/DiveMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local NOW = 100
local STAND = BotBrain.STANDING_Y
local G = Config.Ball.Gravity

local function bot(pos: Vector3): BotBrain.BotView
	return {
		id = 14,
		team = "B",
		side = 1,
		pos = Vector3.new(pos.X, STAND, pos.Z),
		facing = BotBrain.netFacing(1),
		airborne = false,
		busy = false,
		stamina = 100,
		role = BotTeam.roleFor(5, 6),
		slot = 5,
		position = 5,
	} :: any
end

local function world(traj: Trajectory.Trajectory, b: BotBrain.BotView): BotBrain.World
	return {
		now = NOW,
		dt = 1 / 60,
		traj = traj,
		plan = BallSim.plan(traj),
		kind = "Spike",
		rally = {
			possession = "A",
			touches = 1,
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

-- A ball dropped (no speed, no drag) from height `h` over (x, z) at NOW, drifting at `v` flat.
local function drop(x: number, z: number, h: number, v: Vector3?): Trajectory.Trajectory
	return Trajectory.new(Vector3.new(x, h, z), v or Vector3.zero, NOW, nil, G, 0)
end

local UNTIL = NOW + 3

local function options(traj: Trajectory.Trajectory, b: BotBrain.BotView): { [number]: BotBrain.DiveOption }
	return BotBrain.diveOptions(world(traj, b), b, traj, UNTIL)
end

local function best(traj: Trajectory.Trajectory, b: BotBrain.BotView): BotBrain.DiveOption?
	return BotBrain.bestDive(options(traj, b))
end

local function flatAngle(a: Vector3, b: Vector3): number
	local ua = Vector3.new(a.X, 0, a.Z).Unit
	local ub = Vector3.new(b.X, 0, b.Z).Unit
	return math.deg(math.acos(math.clamp(ua:Dot(ub), -1, 1)))
end

-- Whether option `o`'s lunge box at its sample holds the ball by TouchMath's dive shape (tolerance 0): the ball's
-- move over the last 1/240 s before the sample touches the box of the predicted root.
local function holds(traj: Trajectory.Trajectory, o: BotBrain.DiveOption): boolean
	local root = DiveMath.predictedRoot(Vector3.new(o.start.X, BotBrain.diveY(), o.start.Z), o.dir, o.into)
	local cf = CFrame.new(root, root + o.dir)
	local from = Trajectory.positionAt(traj, o.t - 1 / 240)
	return TouchMath.diveSweepFraction(from, o.ball, cf, 1, 0) ~= nil
end

local function count(t: { [number]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

return function(test)
	test(
		"R-063 fix 3 dive table: a ball the old 70 % dive can't make, a shorter lunge does; one beyond every dive: none",
		function()
			local b = bot(Vector3.new(20, 0, 0))
			local traj = drop(13, 0, 9)
			local w = world(traj, b)
			-- the old dive (the bid's path at Bot.DiveSearch 0) refuses it: its 70 % lunge starts ~20 studs behind the ball
			local was = Tune.get("Bot.DiveSearch")
			Tune.set("Bot.DiveSearch", 0)
			local old = BotBrain.preDive(w, b, { traj = traj, flight = 3, p = 1 } :: any)
			Tune.set("Bot.DiveSearch", was)
			expect.truthy(old == nil, "the one 70 % dive (diveTask) misses it")
			local o = best(traj, b)
			expect.truthy(o ~= nil, "the search plans a dive")
			local opt = o :: BotBrain.DiveOption
			local dur = Tune.get("Dive.Duration")
			expect.truthy(
				math.abs(opt.into - 0.7 * dur) > 1 / 60,
				`a different moment of the lunge (into {opt.into})`
			)
			expect.truthy(holds(traj, opt), "its box holds the ball")
			-- beyond every dive: 50 studs away, the same drop
			expect.truthy(best(drop(13, 0, 9), bot(Vector3.new(20, 0, 50))) == nil, "50 studs off: no dive")
			expect.truthy(
				best(drop(13, 0, 30), bot(Vector3.new(20, 0, 0))) ~= nil,
				"same spot, more hang: still a dive"
			)
		end
	)

	test(
		"R-063 fix 3: a ball a short lunge's box already reaches from where the bot stands: start = the bot's spot",
		function()
			local b = bot(Vector3.new(20, 0, 0))
			local o = best(drop(17, 3, 9), b) :: BotBrain.DiveOption
			expect.truthy(o ~= nil, "planned")
			expect.near((o.start - Vector3.new(20, 0, 0)).Magnitude, 0, 1e-6, "no run")
			expect.near(
				o.cost,
				BotBrain.reaction(1) + Config.Bot.DivePenalty,
				1e-6,
				"cost = the reaction + DivePenalty"
			)
		end
	)

	test(
		"R-063 fix 3 directions: left / right / forward / back / diagonals, each within one search step of the bearing",
		function()
			expect.equal(BotBrain.DIVE_DIRS, 16, "at least 16 directions (R-063)")
			local step = 360 / BotBrain.DIVE_DIRS
			local here = Vector3.new(20, 0, 0)
			for k = 0, 7 do
				local a = 2 * math.pi * k / 8
				local d = Vector3.new(math.cos(a), 0, math.sin(a))
				local ball = here + d * 16
				local traj = drop(ball.X, ball.Z, 9)
				local b = bot(here)
				-- only a dive: running there by the ball's fall is out of reach
				local tFloor = math.sqrt(2 * (9 - BallSim.floorContactY()) / G)
				local run = (tFloor - BotBrain.reaction(1)) * Config.Movement.SprintSpeed
				expect.truthy(run < 16 - 4.6, `dir {k}: a run (max {run}) can't reach the box`)
				local opts = options(traj, b)
				local o = BotBrain.bestDive(opts)
				expect.truthy(o ~= nil, `dir {k}: a dive is planned`)
				local opt = o :: BotBrain.DiveOption
				expect.truthy(
					flatAngle(opt.dir, d) <= step + 1e-6,
					`dir {k}: dive dir {opt.dir} vs bearing {d}`
				)
				expect.truthy(holds(traj, opt), `dir {k}: the box holds the ball`)
				-- the compass slot of that bearing (2 per 8th) is itself feasible: the full circle is searched
				local slot = k * 2 + 1 -- 16 compass directions: slot 2k + 1 points along the k-th 8th
				expect.truthy(opts[slot] ~= nil, `dir {k}: compass slot {slot} feasible`)
			end
		end
	)

	test(
		"R-063 fix 3: never a dive it can't make (table of paths x bot starts; TouchMath's dive shape, tolerance 0)",
		function()
			local react = BotLimits.reaction()
			local n, planned = 0, 0
			for _, start in { Vector3.new(8, 0, -10), Vector3.new(20, 0, 0), Vector3.new(30, 0, 12) } do
				for _, x in { 4, 12, 22, 34 } do
					for _, z in { -14, -4, 6, 16 } do
						for _, h in { 6, 10, 16 } do
							for _, v in { Vector3.zero, Vector3.new(12, 0, -6), Vector3.new(-30, -10, 4) } do
								local traj = drop(x, z, h, v)
								local b = bot(start)
								local opts = options(traj, b)
								for _, o in opts do
									n += 1
									expect.truthy(
										holds(traj, o),
										`holds: start {start} ball {x},{z},{h} slot {o.slot}`
									)
									expect.truthy(o.diveAt >= NOW + react - 1e-9, "press after the reaction")
									expect.truthy(o.start.X >= BotBrain.NET_CLEAR - 1e-9, "start on our side")
									local lunge = o.start + o.dir * DiveMath.lungeOffset(o.into)
									expect.truthy(lunge.X >= BotBrain.NET_CLEAR - 1e-9, "lunge on our side")
									expect.truthy(
										o.into > 0 and o.into <= Tune.get("Dive.Duration") + 1e-9,
										"into"
									)
								end
								if BotBrain.bestDive(opts) then
									planned += 1
								end
							end
						end
					end
				end
			end
			expect.truthy(n > 500 and planned > 40, `checked {n} options over {planned} planned paths`)
		end
	)

	test(
		"R-063 fix 3: diveOptions is deterministic and draws nothing; diveSearch draws once (the press noise)",
		function()
			local b = bot(Vector3.new(20, 0, 0))
			local traj = drop(10, 5, 9)
			local w = world(traj, b)
			local probe = BotBrain.rng(5)
			local before = BotBrain.range(probe, 0, 1)
			local a = BotBrain.diveOptions(w, b, traj, UNTIL)
			expect.near(BotBrain.range(w.rng, 0, 1), before, 0, "no draw in diveOptions")
			local c = BotBrain.diveOptions(w, b, traj, UNTIL)
			expect.equal(count(a), count(c), "same count")
			for slot, o in a do
				local o2 = c[slot]
				expect.truthy(
					o2 ~= nil and o2.diveAt == o.diveAt and o2.start == o.start and o2.cost == o.cost,
					`slot {slot}`
				)
			end
			local task, opt = BotBrain.diveSearch(world(traj, b), b, traj, UNTIL)
			expect.truthy(task ~= nil and opt ~= nil, "a task")
			local tk = task :: BotBrain.Task
			expect.equal(tk.kind, "dive", "kind")
			expect.near(tk.goalAt, (opt :: BotBrain.DiveOption).diveAt, 1e-9, "goalAt = the press")
			expect.near(
				tk.diveAt :: number,
				tk.goalAt,
				1 / 60,
				"press noise within a frame (difficulty 1: none)"
			)
		end
	)

	test("R-063 fix 3: Bot.DiveSearch modes and the TuneList row (0 .. 2, default 1 since A-187)", function()
		local found = nil
		for _, e in TuneList.Entries do
			if e.path == "Bot.DiveSearch" then
				found = e
			end
		end
		expect.truthy(
			found ~= nil and found.min == 0 and found.max == 2 and found.step == 1,
			"TuneList Bot.DiveSearch 0 .. 2 step 1"
		)
		expect.equal(Config.Bot.DiveSearch, 1, "A-187: default mode 1 (the one-team arm)")
		local was = Tune.get("Bot.DiveSearch")
		for _, case in { { 0, 0 }, { 1, 1 }, { 2, 2 } } do
			Tune.set("Bot.DiveSearch", case[1])
			expect.equal(BotBrain.diveSearchMode(), case[2], `mode at {case[1]}`)
		end
		Tune.set("Bot.DiveSearch", 1)
		local b = bot(Vector3.new(20, 0, 0))
		local traj = drop(13, 0, 9)
		local pre = BotBrain.preDive(world(traj, b), b, { traj = traj, flight = 3, p = 1 } :: any)
		Tune.set("Bot.DiveSearch", was)
		expect.truthy(
			pre ~= nil and (pre :: BotBrain.Task).kind == "predive",
			"mode 1: the lane pre-dive uses the search"
		)
	end)

	test(
		"R-063 fix 3: a searched dive bids the old dive cost (s to the press + DivePenalty), not its arrival",
		function()
			local b = bot(Vector3.new(20, 0, 0))
			local o = best(drop(17, 3, 9), b) :: BotBrain.DiveOption
			expect.truthy(o ~= nil, "planned")
			local bid = BotBrain.diveBidCost(o, NOW)
			expect.near(bid, o.diveAt - NOW + Config.Bot.DivePenalty, 1e-12, "the old dive bid")
			-- a dive from where the bot stands: its arrival is only the reaction, the bid is the wait to the press
			expect.truthy(bid > o.cost + 0.05, `bid {bid} above the arrival cost {o.cost}`)
		end
	)

	test(
		"R-069 fix 2 / A-062: diveOptions' earliest start (from): nil = now (the same options); every dive starts after it",
		function()
			local b = bot(Vector3.new(20, 0, 0))
			local traj = drop(17, 3, 9)
			local w = world(traj, b)
			local a = BotBrain.diveOptions(w, b, traj, UNTIL)
			local c = BotBrain.diveOptions(w, b, traj, UNTIL, NOW)
			expect.truthy(count(a) > 0, "dives")
			expect.equal(count(c), count(a), "from = now: the same slots")
			for slot, o in a do
				local o2 = c[slot]
				expect.truthy(
					o2 ~= nil and o2.diveAt == o.diveAt and o2.start == o.start,
					`slot {slot} the same`
				)
			end
			local first = (BotBrain.bestDive(a) :: BotBrain.DiveOption).diveAt
			local from = first + 0.01 -- the band window is short (~0.02 s of starts on this drop)
			local late = BotBrain.diveOptions(w, b, traj, UNTIL, from)
			expect.truthy(count(late) > 0, "later dives still play it")
			for _, o in late do
				expect.truthy(o.diveAt > from, `dive at {o.diveAt} after from {from}`)
				expect.truthy(holds(traj, o), "its box holds the ball")
			end
			-- past the ball's last diveable moment: none
			expect.equal(
				count(BotBrain.diveOptions(w, b, traj, UNTIL, NOW + 2.9)),
				0,
				"nothing after the landing"
			)
		end
	)

	test(
		'R-069 fix 2 / A-062: backupDive (Bot.Reflex 2): a "backup" dive (not the owner) starting at or after the decision time; modes',
		function()
			local b = bot(Vector3.new(20, 0, 0))
			local traj = drop(17, 3, 9)
			local w = world(traj, b)
			expect.near(
				BotBrain.backupDecideAt(NOW + 0.3),
				NOW + 0.3 + 2 * BotLimits.get("VirtualLatency") + 1 / 60,
				1e-12,
				"A-062's time: the owner's press + 2 x VirtualLatency + 1 frame"
			)
			-- a decision just after the earliest dive: only a later start (a shorter lunge) is left
			local first = (BotBrain.bestDive(BotBrain.diveOptions(w, b, traj, UNTIL)) :: BotBrain.DiveOption).diveAt
			local decideAt = first + 0.01
			local task = BotBrain.backupDive(w, b, traj, decideAt) :: BotBrain.Task
			expect.truthy(task ~= nil, "a dive")
			expect.equal(task.kind, "backup")
			expect.truthy(not BotBrain.ownsBall(task), "never the ball's owner (sticky / prevOwner skip it)")
			local o =
				BotBrain.bestDive(BotBrain.diveOptions(w, b, traj, math.huge, decideAt)) :: BotBrain.DiveOption
			expect.truthy(
				(task.diveAt :: number) >= decideAt,
				"no dive before the owner's touch could be seen"
			)
			expect.near(
				task.diveAt :: number,
				o.diveAt,
				1e-9,
				"the searched dive's press (difficulty 1: no noise)"
			)
			expect.equal(task.goalAt, o.diveAt)
			expect.truthy(
				task.diveDir == o.dir and task.facing == o.dir,
				"faces and dives along the search's direction"
			)
			expect.near(task.goal.X, o.start.X, 1e-9)
			expect.near(task.goal.Z, o.start.Z, 1e-9)
			expect.equal(task.goal.Y, STAND)
			expect.truthy(holds(traj, o), "its box holds the ball")
			-- noise at difficulty 0 never moves the press before the decision
			local w0 = world(traj, b)
			w0.difficulty = 0
			for _ = 1, 40 do
				local t0 = BotBrain.backupDive(w0, b, traj, o.diveAt) :: BotBrain.Task
				if t0 then
					expect.truthy((t0.diveAt :: number) >= o.diveAt, "noise clamped at the decision")
				end
			end
			expect.truthy(
				BotBrain.backupDive(w, b, traj, NOW + 2.9) == nil,
				"decided after the landing: no dive"
			)
			-- decided long before the ball is low: the search still runs to the floor (the dive ~0.3 s after the decision)
			local early = BotBrain.backupDive(w, b, traj, NOW + 0.05) :: BotBrain.Task
			expect.truthy(early ~= nil, "an early decision still finds the dive")
			expect.truthy(
				(early.diveAt :: number) > NOW + 0.3,
				`its dive waits for the ball ({early.diveAt :: number - NOW})`
			)
			local was = Tune.get("Bot.Reflex")
			for _, case in { { 0, 0 }, { 1, 1 }, { 2, 2 } } do
				Tune.set("Bot.Reflex", case[1])
				expect.equal(BotBrain.reflexMode(), case[2], `mode at {case[1]}`)
				expect.equal(BotBrain.reflexOn(), case[2] >= 1, `the press at {case[1]}`)
				-- A-202: only a cover-only backup at mode 2, and never behind a human owner (A-047)
				expect.equal(
					BotBrain.backupDives(nil, false),
					case[2] == 2,
					`cover-only backup dives at {case[1]}`
				)
				expect.equal(
					BotBrain.backupDives(nil, true),
					false,
					`behind a human owner: never ({case[1]})`
				)
				expect.equal(
					BotBrain.backupDives("Receive", false),
					false,
					`a backup with a press: no dive ({case[1]})`
				)
				expect.equal(BotBrain.backupDives("Set", false), false)
			end
			Tune.set("Bot.Reflex", was)
		end
	)
end
