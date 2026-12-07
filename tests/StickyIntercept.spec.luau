--!strict
-- R-070: a live intercept is sticky (BotBrain.stickyIntercept inside BotBrain.assign), and a block deflection gets a
-- full call on either side. The spike row is T-094's clearest `not_assigned:dropped` case (seed 8512 frame 2435):
-- bot 2's pre-dive covered the real spike, the planner's exact intercept was out of reach, so the replan sent
-- every side-A bot back to base.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local DiveMath = require("../src/shared/DiveMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

-- T-116: rows whose scenarios were built for the old human-like limits run with them on file (Bot.HumanLimits 1;
-- perfect bots have more time, so these hand-made situations no longer arise at the defaults).
local function humanLimits(fn: () -> ()): () -> ()
	return function()
		Tune.withOverrides({ ["Bot.HumanLimits"] = 1 }, fn)
	end
end

local STAND = BotBrain.STANDING_Y

-- Seed 8512's spike by 104 (side B) into side A, seen at now = t0 + 2 frames.
local T0 = 0
local NOW = T0 + 2 / 60
local function spike(): Trajectory.Trajectory
	local g, k = BallSim.feelFor("Spike")
	return Trajectory.new(Vector3.new(7.31, 15.84, -26.54), Vector3.new(-93.69, -2.6, 104.0), T0, nil, g, k)
end

-- Side A's bots where they stood at that replan (bot 5 in the air at the block).
local SPOTS: { [number]: { number } } = {
	{ -36.97, 7.51 },
	{ -37.62, 18.40 },
	{ -8.61, 13.26 },
	{ -14.70, -13.70 },
	{ -1.5, -26.6 },
	{ -32, -29 },
}

local function bots(override: { [number]: Vector3 }?): { BotBrain.BotView }
	local out: { BotBrain.BotView } = {}
	for i, s in SPOTS do
		local pos = if override and override[i] then override[i] else Vector3.new(s[1], STAND, s[2])
		table.insert(out, {
			id = i,
			team = "A",
			side = -1,
			pos = pos,
			facing = Vector3.xAxis,
			airborne = i == 5,
			busy = i == 5,
			stamina = 100,
			role = BotTeam.roleFor(i, 6),
			slot = i,
			position = i,
		})
	end
	return out
end

local function world(
	traj: Trajectory.Trajectory,
	kind: string,
	rally: BotBrain.Rally,
	views: { BotBrain.BotView },
	prev: { [number]: BotBrain.Task }?
): BotBrain.World
	return {
		now = NOW,
		dt = 1 / 60,
		traj = traj,
		plan = BallSim.plan(traj),
		kind = kind,
		toucher = 104,
		rally = rally,
		bots = views,
		oneVsOne = false,
		rng = BotBrain.rng(3),
		difficulty = 1,
		prev = prev,
	}
end

local SPIKED: BotBrain.Rally = {
	possession = "B",
	touches = 3,
	lastToucher = 104,
	lastWasBlock = false,
	servingTeam = "A",
	serveLive = false,
}

-- Bot 2's pre-dive from the read at the hitter's take-off (as logged), relative to T0. T-229: `diveAt` (relative to
-- T0) is the live twin's free parameter (the read's dive time on a faster spike); nil = the logged 0.292.
local function predive(diveAt: number?): BotBrain.Task
	local dir = Vector3.new(0.7854, 0, 0.619)
	local at = T0 + (diveAt or 0.292)
	return {
		kind = "predive",
		defence = "predive",
		goal = Vector3.new(-37.02, STAND, 18.87),
		goalAt = at,
		facing = dir,
		diveAt = at,
		diveDir = dir,
	}
end

-- T-229: a scene = the spike, the read's pre-dive time and where the spike lands (the pinned one: seed 8512's logged
-- spike on the pre-T-226 ball, landing ~(-33.9, 19.2); the live twin: TouchMath.buildSpikeTo from the same contact).
type Scene = { traj: Trajectory.Trajectory, diveAt: number, land: Vector3 }
local PINNED_LAND = Vector3.new(-33.9, 0, 19.2)
local function pinnedScene(): Scene
	return { traj = spike(), diveAt = 0.292, land = PINNED_LAND }
end
local CONTACT = Vector3.new(7.31, 15.84, -26.54)
local function liveScene(target: Vector3, power: number, diveAt: number): Scene?
	local traj = TouchMath.buildSpikeTo(CONTACT, target, power, 1, T0)
	if not traj then
		return nil
	end
	return { traj = traj, diveAt = diveAt, land = target }
end

local function plan(w: BotBrain.World): { [number]: BotBrain.Task }
	return BotBrain.assign(w, "A", function()
		return false
	end)
end

local function owners(tasks: { [number]: BotBrain.Task }): { number }
	local out = {}
	for id, t in tasks do
		if BotBrain.ownsBall(t) then
			table.insert(out, id)
		end
	end
	table.sort(out)
	return out
end

return function(test0)
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	test0 = require("./SpikePre226")(test0, {
		"seed 8512 frame 2435 case: the spike comes down on side A and the exact intercept is out of reach",
		"A-187: the dive search owns the seed 8512 ball with no previous task (the old path's 'no owner')",
		"sticky: the covering pre-dive is kept, retimed to the real path, when the call finds no owner",
		"not sticky: an intercept that doesn't cover the new path, a dive already pressed, a non-playing task",
		"hand-off: when the call has an owner, the old intercept is not kept",
		"T-229 mutation: one mutant per scene row fails it (pinned scene)",
	})
	test0 = require("./BallTime1")(test0, {
		"seed 8512 frame 2435 case: the spike comes down on side A and the exact intercept is out of reach",
		"sticky: the covering pre-dive is kept, retimed to the real path, when the call finds no owner",
		"sticky: a commit run that covers the path becomes a receive on the new path",
		"not sticky: an intercept that doesn't cover the new path, a dive already pressed, a non-playing task",
		"A-187: the dive search owns the seed 8512 ball with no previous task (the old path's 'no owner')",
	})
	-- R-063 fix 1: these worlds are built so the planner's exact intercept is out of reach (the case the sticky call
	-- exists for). The box-aware receive reaches some of them, so the rows run on the old exact point
	-- (Bot.ReceiveIntercept 0); with the box the sticky call still runs whenever no bot's box makes the ball.
	-- R-110: the same for the spike's dive window (Bot.AttackCoverWindow 0): it finds a short lunge in some of them.
	-- A-187: and for the dive search (Bot.DiveSearch 0, the default since A-187): it dives the seed 8512 ball with no
	-- previous task at all (the row "A-187: the dive search owns ..." below), so the sticky call has nothing to do.
	local function test(name: string, fn: () -> (), opts: any?)
		test0(name, function()
			local was = Tune.get("Bot.ReceiveIntercept")
			local wasWindow = Tune.get("Bot.AttackCoverWindow")
			local wasDive = Tune.get("Bot.DiveSearch")
			Tune.set("Bot.ReceiveIntercept", 0)
			Tune.set("Bot.AttackCoverWindow", 0)
			Tune.set("Bot.DiveSearch", 0)
			local ok, err = pcall(fn)
			Tune.set("Bot.ReceiveIntercept", was)
			Tune.set("Bot.AttackCoverWindow", wasWindow)
			Tune.set("Bot.DiveSearch", wasDive)
			if not ok then
				error(err, 0)
			end
		end, opts)
	end
	-- T-229: the five scene rows as functions of the scene (pinned or live); each registration below adds the same
	-- flag wrappers as before (test = the old exact point / no window / no dive search; test0 = defaults).
	local function caseRow(sc: Scene)
		local traj = sc.traj
		local p = BallSim.plan(traj)
		expect.truthy(p.landPos.X < 0 and p.faultTime == nil, "lands In on side A")
		expect.near(p.landPos.X, sc.land.X, 1.5)
		expect.near(p.landPos.Z, sc.land.Z, 1.5)
		expect.truthy(
			BotTeam.taskCovers(predive(sc.diveAt).goal, true, traj, BotBrain.planEnd(p) - traj.t0),
			"the pre-dive covers the real path (the audit's test)"
		)
		-- Without the bots' previous tasks (the old behaviour): nobody plays it.
		local tasks = plan(world(traj, "Spike", SPIKED, bots(), nil))
		expect.equal(#owners(tasks), 0, "no owner without prev")
	end

	local function searchRow(sc: Scene)
		local traj = sc.traj
		local function ownersAt(params: { [string]: number }): { number }
			return Tune.withOverrides(params, function()
				return owners(plan(world(traj, "Spike", SPIKED, bots(), nil)))
			end)
		end
		local old = { ["Bot.ReceiveIntercept"] = 0, ["Bot.AttackCoverWindow"] = 0, ["Bot.DiveSearch"] = 0 }
		expect.equal(#ownersAt(old), 0, "the old path: nobody")
		local search = table.clone(old)
		search["Bot.DiveSearch"] = 1
		local got = ownersAt(search)
		expect.equal(#got, 1, "the search alone: one owner")
		local t = Tune.withOverrides(search, function()
			return plan(world(traj, "Spike", SPIKED, bots(), nil))
		end)[got[1]]
		expect.truthy(t.kind == "dive" or t.kind == "predive", `a dive ({t.kind})`)
		expect.equal(#ownersAt({}), 1, "the default: one owner")
	end

	local function stickyRow(sc: Scene)
		local traj = sc.traj
		local pd = predive(sc.diveAt)
		local base: BotBrain.Task = { kind = "base", goal = Vector3.zero, goalAt = 0, facing = Vector3.xAxis }
		local tasks = plan(world(traj, "Spike", SPIKED, bots(), { [2] = pd, [1] = base }))
		local t = tasks[2]
		expect.equal(t.kind, "predive", "bot 2 keeps its pre-dive")
		expect.equal(t.goal, pd.goal, "from the same start")
		expect.truthy(not rawequal(t, pd), "a copy (the old task is untouched)")
		expect.near(pd.diveAt :: number, T0 + sc.diveAt, 1e-9)
		expect.equal(#owners(tasks), 1, "exactly one bot plays the ball")
		-- Retimed: the lunge's box reaches the path's descent through height 1.6 at that moment.
		local tLow = Trajectory.timeAtHeight(traj, 1.6) :: number
		local into = tLow - (t.diveAt :: number)
		expect.truthy(into >= 0 and into <= Tune.get("Dive.Duration") + 1e-9, `inside the lunge ({into})`)
		local low = Trajectory.positionAt(traj, tLow)
		local reach = DiveMath.lungeOffset(into) + Config.Dive.BoxForward
		local flatD = Vector3.new(low.X - pd.goal.X, 0, low.Z - pd.goal.Z).Magnitude
		expect.truthy(
			math.abs(reach - flatD) < 1e-6 or (into == Tune.get("Dive.Duration") and flatD > reach),
			`box meets the ball: reach {reach}, distance {flatD}`
		)
		local d = t.diveDir :: Vector3
		expect.near(
			d:Dot(Vector3.new(low.X - pd.goal.X, 0, low.Z - pd.goal.Z).Unit),
			1,
			1e-6,
			"toward the ball"
		)
		-- The real spike comes later than the read assumed: the old timing dives early (the 35 wrong_press:early).
		expect.truthy((t.diveAt :: number) > (pd.diveAt :: number), "later than the read's dive")
	end

	test("retimeDive: nil once the ball's low point or the dive start has passed", function()
		local traj = spike()
		local tLow = Trajectory.timeAtHeight(traj, 1.6) :: number
		expect.equal(BotBrain.retimeDive(predive(), traj, tLow + 0.01, 99), nil, "ball already low")
		expect.equal(BotBrain.retimeDive(predive(), traj, NOW, tLow - 0.01), nil, "ball dead before")
		local re = BotBrain.retimeDive(predive(), traj, NOW, 99) :: BotBrain.Task
		expect.truthy(re ~= nil)
		local at = re.diveAt :: number
		expect.equal(BotBrain.retimeDive(predive(), traj, at, 99), nil, "too late to start the lunge")
		expect.near(
			(BotBrain.retimeDive(predive(), traj, at - 1e-3, 99) :: BotBrain.Task).diveAt :: number,
			at,
			1e-9
		)
	end)

	test("sticky: a commit run that covers the path becomes a receive on the new path", function()
		local traj = spike()
		local run: BotBrain.Task = {
			kind = "base",
			defence = "commit",
			goal = Vector3.new(-36, STAND, 17),
			goalAt = T0 + 0.4,
			facing = Vector3.xAxis,
		}
		local tasks = plan(world(traj, "Spike", SPIKED, bots(), { [2] = run }))
		local t = tasks[2]
		expect.equal(t.kind, "receive")
		expect.equal(t.pressKind, "Receive")
		local tR = Trajectory.timeAtHeight(traj, STAND + 0.2) :: number
		local pR = Trajectory.positionAt(traj, tR)
		expect.near(t.goal.X, pR.X, 1e-6)
		expect.near(t.goal.Z, pR.Z, 1e-6)
		expect.near(t.goalAt, tR - 0.1, 1e-9)
	end)

	local function notStickyRow(sc: Scene)
		local traj = sc.traj
		local far = predive(sc.diveAt)
		far.goal = Vector3.new(-37.02, STAND, -10)
		expect.equal(#owners(plan(world(traj, "Spike", SPIKED, bots(), { [2] = far }))), 0, "a far pre-dive")
		local gone = predive(sc.diveAt)
		gone.diveAt = NOW - 1 / 60
		expect.equal(
			#owners(plan(world(traj, "Spike", SPIKED, bots(), { [2] = gone }))),
			0,
			"dive time passed"
		)
		local spot: BotBrain.Task = {
			kind = "base",
			defence = "deep",
			goal = Vector3.new(-36, STAND, 17),
			goalAt = 3,
			facing = Vector3.xAxis,
		}
		expect.equal(
			#owners(plan(world(traj, "Spike", SPIKED, bots(), { [2] = spot }))),
			0,
			"a read spot only"
		)
	end

	local function handOffRow(sc: Scene)
		local traj = sc.traj
		local tR = Trajectory.timeAtHeight(traj, STAND + 0.2) :: number
		local pR = Trajectory.positionAt(traj, tR)
		local views = bots({ [1] = Vector3.new(pR.X, STAND, pR.Z) })
		local pd = predive(sc.diveAt)
		Tune.withOverrides({ ["Bot.CallPrevOwner"] = 0 }, function()
			local tasks = plan(world(traj, "Spike", SPIKED, views, { [2] = pd }))
			expect.equal(tasks[1].kind, "receive", "flag 0: bot 1, on the spot, owns it")
			expect.truthy(not rawequal(tasks[2], pd), "flag 0: bot 2 hands it off")
			expect.equal(owners(tasks)[1], 1)
		end)
		-- A-188 (Bot.CallPrevOwner 1, the default): bot 2's pre-dive made it the ball's owner, and it still makes the
		-- ball, so the call keeps it as the owner (T-083's hysteresis). It gets the call's fresh receive; the old
		-- intercept object is still not kept.
		local tasks = plan(world(traj, "Spike", SPIKED, views, { [2] = pd }))
		expect.equal(tasks[2].kind, "receive", "default: the old owner keeps the ball with a fresh receive")
		expect.truthy(not rawequal(tasks[2], pd), "default: the old intercept is not kept")
		expect.equal(tasks[1].kind, "base", "default: bot 1 doesn't take it")
		expect.equal(#owners(tasks), 1)
		expect.equal(owners(tasks)[1], 2)
	end

	local NAMES = {
		case = "seed 8512 frame 2435 case: the spike comes down on side A and the exact intercept is out of reach",
		search = "A-187: the dive search owns the seed 8512 ball with no previous task (the old path's 'no owner')",
		sticky = "sticky: the covering pre-dive is kept, retimed to the real path, when the call finds no owner",
		notSticky = "not sticky: an intercept that doesn't cover the new path, a dive already pressed, a non-playing task",
		hand = "hand-off: when the call has an owner, the old intercept is not kept",
	}
	-- the rows in registration form: { key, register, wrap human limits, row }
	local ROWS: { { any } } = {
		{ "case", test, true, caseRow },
		{ "search", test0, true, searchRow },
		{ "sticky", test, true, stickyRow },
		{ "notSticky", test, true, notStickyRow },
		{ "hand", test, false, handOffRow },
	}
	local function rowFn(r: { any }, scene: () -> Scene): () -> ()
		local fn = function()
			r[4](scene())
		end
		return if r[3] then humanLimits(fn) else fn
	end
	for _, r in ROWS do
		r[2](NAMES[r[1]], rowFn(r, pinnedScene))
	end

	-- T-229 (live twins). Scan (Dec 6; the same spike contact (7.31, 15.84, -26.54), TouchMath.buildSpikeTo on today's
	-- spike to every landing x -42 .. -26 x z 8 .. 26 step 1 at power 1 / 0.9 / 0.8 / 0.7 / 0.6 / 0.5, read pre-dive
	-- time 0.02 .. 0.40):
	--   * rows case / search / sticky / not sticky hold together at 230 cells at power 1 / 0.8 (incl. full power to
	--     (-34, 19), next to the logged landing, pre-dive read 0.04 .. 0.34), but at full power the ball reaches the dive
	--     height before any full lunge could start, so a far pre-dive is refused by retimeDive's timing and the
	--     not-sticky row no longer checks the coverage gate (its mutant survives). With each row's mutant required to
	--     fail too: 169 cells, power 0.9 .. 0.6. Twin S1 = power 0.9 to (-33, 23), pre-dive read at 0.20 (an interior
	--     cell: all 8 neighbours qualify);
	--   * hand-off holds (with the pre-dive still covering the real path) at 40 cells, none of them S1's: on today's
	--     spike, whenever bot 2 makes the ball at the perfect limits (the hand-off's A-188 part) someone also makes it
	--     at the human limits (the case row's "no owner"), at every one of 1862 cells of a 0.5-stud scan around bot 2.
	--     The hand-off twin S2 = power 0.8 to (-40, 23) (an interior cell of its band).
	local function s1(): Scene
		return liveScene(Vector3.new(-33, 0, 23), 0.9, 0.20) :: Scene
	end
	local function s2(): Scene
		return liveScene(Vector3.new(-40, 0, 23), 0.8, 0.20) :: Scene
	end
	for _, r in ROWS do
		r[2](`{NAMES[r[1]]} (live ball)`, rowFn(r, if r[1] == "hand" then s2 else s1))
	end

	-- T-229 mutants, one per row, each must fail its row on the pinned scene and on the live twin:
	--   case: taskCovers always false (the pre-dive no longer covers); search: the dive search finds nothing;
	--   sticky: no sticky intercept (_noStickyForTests); not sticky: taskCovers always true (a far pre-dive is kept);
	--   hand-off: no previous owner (the A-188 hysteresis off).
	local function patch(mod: any, key: string, value: any): () -> ()
		local was = mod[key]
		mod[key] = value
		return function()
			mod[key] = was
		end
	end
	local MUTANTS: { [string]: () -> () -> () } = {
		case = function()
			return patch(BotTeam, "taskCovers", function()
				return false
			end)
		end,
		search = function()
			return patch(BotBrain, "diveOptions", function()
				return {}
			end)
		end,
		sticky = function()
			return patch(BotBrain, "_noStickyForTests", true)
		end,
		notSticky = function()
			return patch(BotTeam, "taskCovers", function()
				return true
			end)
		end,
		hand = function()
			return patch(BotBrain, "prevOwnerOf", function()
				return nil
			end)
		end,
	}
	local function mutationRow(live: boolean)
		local caught = {}
		for _, r in ROWS do
			local params: any = { ["Bot.HumanLimits"] = if r[3] then 1 else nil }
			if r[2] == test then
				params["Bot.ReceiveIntercept"] = 0
				params["Bot.AttackCoverWindow"] = 0
				params["Bot.DiveSearch"] = 0
			end
			local scene = if not live then pinnedScene() elseif r[1] == "hand" then s2() else s1()
			local undo = MUTANTS[r[1]]()
			local ok = pcall(Tune.withOverrides, params, r[4], scene)
			undo()
			if ok then
				table.insert(caught, r[1])
			end
		end
		expect.equal(#caught, 0, `mutants not caught: {table.concat(caught, ", ")}`)
	end
	test0("T-229 mutation: one mutant per scene row fails it (pinned scene)", function()
		mutationRow(false)
	end)
	test0("T-229 mutation: one mutant per scene row fails it (live ball)", function()
		mutationRow(true)
	end)

	-- Block deflections: every new trajectory gets the full call (both drivers replan on every new path).
	local function deflection(toX: number, z: number): Trajectory.Trajectory
		local g, k = BallSim.feelFor("Receive")
		local p0 = Vector3.new(-0.5, 13, z)
		return Trajectory.new(
			p0,
			BallSim.solveLaunch(p0, Vector3.new(toX, STAND + 0.2, z), 0.9, g, k),
			T0,
			nil,
			g,
			k
		)
	end

	test(
		"block deflection back onto the hitter's side (A hit, B blocked): side A is called on the block touch",
		function()
			local traj = deflection(-14, 4)
			local views = bots({ [3] = Vector3.new(-12, STAND, 4) })
			local rally: BotBrain.Rally = {
				possession = "B", -- the blocker's team touched last (a block: touches 0)
				touches = 0,
				lastToucher = 103,
				lastWasBlock = true,
				servingTeam = "A",
				serveLive = false,
			}
			local tasks = plan(world(traj, "Block", rally, views, nil))
			expect.equal(owners(tasks)[1], 3, "the nearest bot receives the deflection")
			expect.equal(tasks[3].pressKind, "Receive")
		end
	)

	test(
		"block deflection into the blockers' own court (B hit, A blocked): side A is called, the blocker too",
		function()
			local traj = deflection(-14, 4)
			local views = bots({ [3] = Vector3.new(-12, STAND, 4) })
			local rally: BotBrain.Rally = {
				possession = "A", -- our block touched it last: it doesn't count, touch 1 is ours
				touches = 0,
				lastToucher = 3,
				lastWasBlock = true,
				servingTeam = "A",
				serveLive = false,
			}
			local tasks = plan(world(traj, "Block", rally, views, nil))
			expect.equal(owners(tasks)[1], 3, "the blocker may play its own block")
		end
	)
end
