--!strict
-- T-094 spec 2: MissTracker — the audit bookkeeping MatchSim and BotService share (start / noteTask / notePress /
-- finish), its skip rules, and the Studio line.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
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

	-- Mutation rows (STANDBY, Coder B): a 65-mutant sweep over src/shared/MissTracker.luau against this spec and
	-- TapeRead (its fast requirers; MatchSim / EngineParity / BallService / BotService feed it) left 25 survivors. The
	-- two rows below kill all 25: the task copy's fields, the defenders' pos, retape keeping what was noted, noteTask's
	-- seen write and time, notePress's answer rule (same kind, an open "missed" row, a result) and a non-defender, and
	-- every argument and field finish hands to / takes from BotTeam.missAudit.

	test(
		"mutation: the task copy keeps every field; a repeated task / a press by a non-defender adds nothing; retape keeps the lists",
		function()
			local traj, _, land = lob()
			local defs = MissTracker.defenders(views(), "A", 0.25)
			expect.equal(defs[1].pos, Vector3.new(-30, STAND, 6))
			expect.equal(defs[3].pos, Vector3.new(-20, STAND, -10))
			local commit = { kind = "base", goal = land, defence = "commit" }
			local a = MissTracker.start(traj, "A", -2, "Spike", defs, { [-1] = commit }, 1)
			local c = a.tasks[-1][1]
			expect.equal(c.kind, "base")
			expect.equal(c.goal, land)
			expect.equal(c.defence, "commit")
			expect.equal(c.pressKind, nil)
			local dive = { kind = "dive", goal = land, diveAt = 1.8 }
			MissTracker.noteTask(a, -1, dive, 1.25)
			MissTracker.noteTask(a, -1, dive, 1.3) -- the same table again: still one copy, at its first time
			expect.equal(#a.tasks[-1], 2)
			expect.equal(a.tasks[-1][2].kind, "dive")
			expect.equal(a.tasks[-1][2].at, 1.25)
			-- notePress: an answer only closes an open "missed" press of its own kind; a press with no answer is a new row.
			MissTracker.notePress(a, -1, "Receive", 1.4)
			MissTracker.notePress(a, -1, "Dive", 1.45, "ok") -- other kind: a new row, the Receive stays missed
			expect.equal(#a.presses[-1], 2)
			expect.equal(a.presses[-1][1].result, "missed")
			expect.equal(a.presses[-1][2].t, 1.45)
			MissTracker.notePress(a, -1, "Dive", 1.5, "stale") -- last Dive is "ok", not open: a new row
			expect.equal(#a.presses[-1], 3)
			expect.equal(a.presses[-1][2].result, "ok")
			MissTracker.notePress(a, -3, "Dive", 1.55)
			MissTracker.notePress(a, -3, "Dive", 1.6) -- a second press (no answer) with one still open: a new row
			expect.equal(#a.presses[-3], 2)
			expect.equal(a.presses[-3][1].result, "missed")
			expect.equal(a.presses[-3][2].t, 1.6)
			MissTracker.notePress(a, 99, "Receive", 1.7) -- not a defender: no error, nothing kept
			expect.equal(a.presses[99], nil)
			-- retape: a defender still in the post-tape set keeps what was noted before the tape.
			MissTracker.retape(a, {}, defs)
			expect.equal(#a.tasks[-1], 2)
			expect.equal(#a.presses[-1], 3)
			expect.equal(#a.presses[-3], 2)
		end
	)

	-- finish against BotTeam.missAudit called by hand on the same record (seenLate 0): every field equal, in four
	-- scenes that exercise by / detail / studs / an unreachable closest bot.
	local function same(f: MissTracker.Fields?, m: BotTeam.Miss, why: string)
		local g = f :: MissTracker.Fields
		expect.equal(g.bot, m.bot, why .. " bot")
		expect.equal(g.reachable, m.reachable, why .. " reachable")
		expect.equal(g.reason, m.reason, why .. " reason")
		expect.near(g.slack, m.slack, 1e-12)
		expect.near(g.studs, m.studs, 1e-12)
		expect.equal(g.by, m.by, why .. " by")
		expect.equal(g.detail, m.detail, why .. " detail")
	end

	test(
		"mutation: finish hands missAudit the defenders, landing, tasks, presses and frame unchanged",
		function()
			local traj, landTime, land = lob()
			local defs = MissTracker.defenders(views(), "A", 0.25)
			local function direct(a: MissTracker.Audit): BotTeam.Miss
				return BotTeam.missAudit(
					traj,
					{ t = landTime, pos = land },
					a.defenders,
					a.tasks,
					a.presses,
					FRAME
				)
			end
			-- 1. A receive handed out 0.75 s after -1's on-time start: late_start, by 0.75.
			local a = MissTracker.start(traj, "A", -2, "Spike", defs, {}, 0)
			MissTracker.noteTask(a, -1, { kind = "receive", goal = land, pressKind = "Receive" }, 1)
			local f = MissTracker.finish(a, traj, traj, landTime, land, 0, FRAME)
			local m = direct(a)
			expect.equal(m.reason, "late_start")
			expect.equal(m.bot, -1)
			expect.near(m.by :: number, 0.75, 1e-9)
			same(f, m, "late")
			-- 2. 0.05 s late: more than one 60 Hz frame (late_start), less than a 10 Hz one.
			local b = MissTracker.start(traj, "A", -2, "Spike", defs, {}, 0)
			MissTracker.noteTask(b, -1, { kind = "receive", goal = land, pressKind = "Receive" }, 0.3)
			f = MissTracker.finish(b, traj, traj, landTime, land, 0, FRAME)
			m = direct(b)
			expect.equal(m.reason, "late_start")
			expect.near(m.by :: number, 0.05, 1e-9)
			same(f, m, "one frame")
			-- 3. On time, pressed early and missed: wrong_press early, by = press - intercept (< 0).
			local c = MissTracker.start(traj, "A", -2, "Spike", defs, {}, 0)
			MissTracker.noteTask(c, -1, { kind = "receive", goal = land, pressKind = "Receive" }, 0.25)
			MissTracker.notePress(c, -1, "Receive", 0.5)
			f = MissTracker.finish(c, traj, traj, landTime, land, 0, FRAME)
			m = direct(c)
			expect.equal(m.reason, "wrong_press")
			expect.equal(m.detail, "early")
			expect.truthy((m.by :: number) < 0, "pressed before the intercept")
			same(f, m, "early")
			-- 4. Nobody can reach it: unreachable, the closest bot and how many studs short.
			local slow = {
				{ id = 4, pos = Vector3.new(-2, STAND, 35), speed = 1, delay = 0.25 },
				{ id = 5, pos = Vector3.new(-45, STAND, -30), speed = 1.5, delay = 0.25 },
			}
			local d = MissTracker.start(traj, "A", -2, "Spike", slow, {}, 0)
			f = MissTracker.finish(d, traj, traj, landTime, land, 0, FRAME)
			m = direct(d)
			expect.equal(m.reachable, false)
			expect.equal(m.reason, "unreachable")
			expect.equal(m.bot, 5)
			expect.truthy(m.studs > 1, "studs short")
			same(f, m, "unreachable")
		end
	)
end
