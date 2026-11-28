--!strict
-- T-094 spec 2: MissTracker — the audit bookkeeping MatchSim and BotService share (start / noteTask / notePress /
-- finish), its skip rules, and the Studio line.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local MissTracker = require("../src/shared/MissTracker")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y
local FRAME = 1 / 60

-- A soft ball from side B landing at (-30, 0, 0) on side A (~1.6 s up).
local function lob(): (Trajectory.Trajectory, number, Vector3)
	local g, k = BallSim.feelFor("Receive")
	local p0 = Vector3.new(20, 8, 0)
	local traj =
		Trajectory.new(p0, BallSim.solveLaunch(p0, Vector3.new(-30, STAND + 0.2, 0), 1.6, g, k), 0, nil, g, k)
	local plan = BallSim.plan(traj)
	return traj, plan.landTime, plan.landPos
end

local function views(): { BotBrain.BotView }
	local function v(id: number, team: string, x: number, z: number, airborne: boolean?): BotBrain.BotView
		return {
			id = id,
			team = team,
			side = if team == "A" then -1 else 1,
			pos = Vector3.new(x, STAND, z),
			facing = Vector3.new(if team == "A" then 1 else -1, 0, 0),
			airborne = airborne == true,
			busy = airborne == true,
			stamina = 100,
			role = "outside",
			slot = 1,
			position = 1,
		} :: any
	end
	return { v(-1, "A", -30, 6), v(7, "A", -10, 0, true), v(-2, "B", 10, 0), v(-3, "A", -20, -10) }
end

return function(test)
	test(
		"defenders: the team's views in order, BotBrain.defenders' delay; a filter leaves a human out",
		function()
			local all = MissTracker.defenders(views(), "A", 0.25)
			expect.equal(#all, 3)
			expect.equal(all[1].id, -1)
			expect.equal(all[2].id, 7)
			expect.equal(all[3].id, -3)
			expect.near(all[1].delay, 0.25, 1e-12)
			expect.near(all[2].delay, 0.75, 1e-12) -- airborne: +0.5 (BotBrain.defenders)
			expect.near(all[1].speed, Config.Movement.SprintSpeed, 1e-9)
			local bots = MissTracker.defenders(views(), "A", 0.25, function(id: number): boolean
				return id < 0
			end)
			expect.equal(#bots, 2)
			expect.equal(bots[2].id, -3)
		end
	)

	test(
		"noteTask copies a new task table once (at its time); notePress answers the last press of its kind",
		function()
			local traj, _, land = lob()
			local defs = MissTracker.defenders(views(), "A", 0.25)
			local base = { kind = "base", goal = Vector3.new(-30, STAND, 6) }
			local a = MissTracker.start(traj, "A", -2, "Spike", defs, { [-1] = base }, 1)
			expect.equal(#a.tasks[-1], 1)
			expect.equal(a.tasks[-1][1].at, 1)
			expect.equal(#a.tasks[7], 0)
			MissTracker.noteTask(a, -1, base, 1.1) -- the same table: not a new task
			expect.equal(#a.tasks[-1], 1)
			local recv = { kind = "receive", goal = land, pressKind = "Receive", diveAt = 2 }
			MissTracker.noteTask(a, -1, recv, 1.2)
			expect.equal(#a.tasks[-1], 2)
			expect.equal(a.tasks[-1][2].pressKind, "Receive")
			expect.equal(a.tasks[-1][2].diveAt, 2)
			recv.diveAt = nil -- the runner clears it as it fires: the copy keeps the plan
			expect.equal(a.tasks[-1][2].diveAt, 2)
			MissTracker.noteTask(a, 99, recv, 1.3) -- not a defender: ignored
			expect.equal(a.tasks[99], nil)
			MissTracker.notePress(a, -1, "Set", 1.4) -- only Receive / Dive are audited
			expect.equal(#a.presses[-1], 0)
			MissTracker.notePress(a, -1, "Receive", 1.5)
			expect.equal(a.presses[-1][1].result, "missed")
			MissTracker.notePress(a, -1, "Receive", 1.5, "stale")
			expect.equal(#a.presses[-1], 1)
			expect.equal(a.presses[-1][1].result, "stale")
			MissTracker.notePress(a, -1, "Dive", 1.6, "no_stamina") -- an answer with no open press of its kind: a new row
			expect.equal(#a.presses[-1], 2)
			expect.equal(a.presses[-1][2].result, "no_stamina")
		end
	)

	test("finish: skipped after a path change, a pick is never audited, else the miss fields", function()
		local traj, landTime, land = lob()
		local defs = MissTracker.defenders(views(), "A", 0.25)
		local a = MissTracker.start(traj, "A", -2, "Spike", defs, {}, 0)
		local f, skip = MissTracker.finish(a, {}, traj, landTime, land, 0, FRAME)
		expect.equal(f, nil)
		expect.equal(skip, "missAuditSkipped")
		local pick = MissTracker.start(traj, "A", -2, "Stillpoint", defs, {}, 0)
		f, skip = MissTracker.finish(pick, traj, traj, landTime, land, 0, FRAME)
		expect.equal(f, nil)
		expect.equal(skip, "missAuditPick")
		f, skip = MissTracker.finish(a, traj, traj, landTime, land, 0, FRAME)
		expect.equal(skip, nil)
		local m = f :: MissTracker.Fields
		expect.equal(m.team, "A")
		expect.equal(m.hitter, -2)
		expect.equal(m.kind, "Spike")
		expect.equal(m.reachable, true) -- -1 stands 6 studs from the landing of a 1.6 s lob
		expect.equal(m.reason, "not_assigned")
		expect.equal(m.landPos, land)
		-- Seen late: the slack shrinks by exactly the extra delay (the reach model is linear in it).
		local late = (MissTracker.finish(a, traj, traj, landTime, land, 0.3, FRAME)) :: MissTracker.Fields
		expect.equal(late.bot, m.bot)
		expect.near(late.slack, m.slack - 0.3, 1e-9)
		local early = (MissTracker.finish(a, traj, traj, landTime, land, -1, FRAME)) :: MissTracker.Fields
		expect.near(early.slack, m.slack, 1e-9) -- a negative lateness is clamped to 0
	end)

	test("line: the T-094 Studio format, reason:detail when there is a detail", function()
		local base = {
			team = "A",
			hitter = -2,
			kind = "Spike",
			bot = -1,
			reachable = true,
			reason = "not_assigned",
			slack = 0.33849,
			studs = 0,
			landPos = Vector3.zero,
		}
		expect.equal(
			MissTracker.line("Bot A2", base),
			"[NET] Missed reachable ball: Bot A2 not_assigned slack 0.338"
		)
		local d = table.clone(base) :: any
		d.detail = "dropped"
		expect.equal(
			MissTracker.line("Bot A2", d),
			"[NET] Missed reachable ball: Bot A2 not_assigned:dropped slack 0.338"
		)
	end)
end
