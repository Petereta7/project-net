--!strict
-- T-094: BotTeam.missAudit — every reason, picked in MISS_REASONS order, and an unreachable ball is never a miss.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y
local SPEED = Config.Movement.SprintSpeed
local DELAY = Config.Bot.HumanLimitValues.Reaction -- T-116: the audit takes the delay as input; these tasks are timed for 0.12
local FRAME = 1 / 60

-- A soft ball from side B landing at (-30, 0, 0) on side A (~1.6 s up).
local function lob(): (Trajectory.Trajectory, { t: number, pos: Vector3 })
	local g, k = BallSim.feelFor("Receive")
	local p0 = Vector3.new(20, 8, 0)
	local traj =
		Trajectory.new(p0, BallSim.solveLaunch(p0, Vector3.new(-30, STAND + 0.2, 0), 1.6, g, k), 0, nil, g, k)
	local plan = BallSim.plan(traj)
	return traj, { t = plan.landTime, pos = plan.landPos }
end

local function defender(id: number, x: number, z: number): BotTeam.AuditDefender
	return { id = id, pos = Vector3.new(x, STAND, z), speed = SPEED, delay = DELAY }
end

local function task(kind: string, at: number, goal: Vector3, extra: { [string]: any }?): BotTeam.AuditTask
	local t: any = { kind = kind, at = at, goal = goal }
	for k, v in extra or {} do
		t[k] = v
	end
	return t
end

local function run(
	defs: { BotTeam.AuditDefender },
	tasks: { [number]: { BotTeam.AuditTask } },
	presses: { [number]: { BotTeam.AuditPress } }?
): BotTeam.Miss
	local traj, landing = lob()
	return BotTeam.missAudit(traj, landing, defs, tasks, presses or {}, FRAME)
end

return function(test)
	local traj, landing = lob()
	local spot = Vector3.new(landing.pos.X, STAND, landing.pos.Z)
	local receive = { pressKind = "Receive" }

	test("unreachable: a defender far away is never a miss; studs short = -slack x speed", function()
		-- A hard, short spike into side A; the only defender stands in the far corner, with full tasks and a press:
		-- unreachable is never blamed on them.
		local spike = Trajectory.new(Vector3.new(-2, 12, 0), Vector3.new(-90, -30, 0), 0, nil, nil, nil)
		local sp = BallSim.plan(spike)
		local u = BotTeam.missAudit(
			spike,
			{ t = sp.landTime, pos = sp.landPos },
			{ defender(7, -28, 28) },
			{ [7] = { task("receive", 0, sp.landPos, receive) } },
			{ [7] = { { kind = "Receive", t = 0.1, result = "missed" } } },
			FRAME
		)
		expect.equal(u.reachable, false)
		expect.equal(u.reason, "unreachable")
		expect.equal(u.bot, 7)
		expect.truthy(u.slack < 0, "missed by a positive time")
		expect.near(u.studs, -u.slack * SPEED, 1e-9)
		local none = BotTeam.missAudit(spike, { t = sp.landTime, pos = sp.landPos }, {}, {}, {}, FRAME)
		expect.equal(none.reachable, false)
		expect.equal(none.bot, nil)
	end)

	test("not_assigned: no task, or only a read-defence spot / base task", function()
		expect.equal(run({ defender(1, spot.X, spot.Z + 6) }, {}).reason, "not_assigned")
		local m = run(
			{ defender(1, spot.X, spot.Z + 6) },
			{ [1] = { task("base", 0, spot, { defence = "line" }) } }
		)
		expect.equal(m.reachable, true)
		expect.equal(m.reason, "not_assigned")
		expect.equal(m.bot, 1)
	end)

	test("committed_elsewhere: its receive / commit / pre-dive goal is off the ball's low path", function()
		-- T-129: 30 studs off (was 20): diveReach is 23.1 with the 21-stud dive, so a goal 20 off now covers the path
		local far = Vector3.new(spot.X, STAND, spot.Z + 30)
		for _, extra in { receive, { defence = "commit" }, { diveAt = 1 } } do
			local m = run({ defender(1, spot.X, spot.Z + 6) }, { [1] = { task("receive", 0.2, far, extra) } })
			expect.equal(m.reason, "committed_elsewhere")
		end
		-- The same goal on the path: covered (no longer committed_elsewhere).
		local m = run({ defender(1, spot.X, spot.Z + 6) }, { [1] = { task("receive", 0.2, spot, receive) } })
		expect.truthy(m.reason ~= "committed_elsewhere", m.reason)
	end)

	test("dropped / moved: a later order before the intercept replaced the covering task", function()
		local d = defender(1, spot.X, spot.Z + 6)
		local far = Vector3.new(spot.X, STAND, spot.Z + 20)
		local covering = task("predive", -0.2, spot, { diveAt = 0.6, defence = "predive" })
		-- MatchSim seed 8500 frame 9342: a pre-dive at the landing, then a plain base task one frame after the spike.
		local dropped = run({ d }, { [1] = { covering, task("base", FRAME, far) } })
		expect.equal(dropped.reason, "not_assigned")
		expect.equal(dropped.detail, "dropped")
		local moved = run({ d }, { [1] = { covering, task("receive", FRAME, far, receive) } })
		expect.equal(moved.reason, "committed_elsewhere")
		expect.equal(moved.detail, "moved")
		-- A replacement that still covers the ball (a receive at the same spot) is not a drop.
		local kept = run({ d }, { [1] = { covering, task("receive", FRAME, spot, receive) } })
		expect.equal(kept.reason, "wrong_press")
		-- An order after the intercept (the ball already past) changes nothing.
		local after = run({ d }, { [1] = { covering, task("base", landing.t + 1, far) } })
		expect.equal(after.reason, "wrong_press")
	end)

	test(
		"late_start: the covering task came more than one frame after the delay; on time within a frame",
		function()
			local d = defender(1, spot.X, spot.Z + 6)
			local onTime = DELAY + FRAME * 0.9
			local m = run({ d }, { [1] = { task("receive", onTime, spot, receive) } })
			expect.truthy(m.reason ~= "late_start", m.reason)
			local late = DELAY + FRAME + 0.05
			local m2 = run({ d }, { [1] = { task("receive", late, spot, receive) } })
			expect.equal(m2.reason, "late_start")
			expect.near(m2.by :: number, late - DELAY, 1e-9)
			-- An earlier task elsewhere then a late covering one: the covering one decides.
			local far = Vector3.new(spot.X, STAND, spot.Z + 20)
			local m3 = run(
				{ d },
				{ [1] = { task("receive", 0, far, receive), task("receive", late, spot, receive) } }
			)
			expect.equal(m3.reason, "late_start")
		end
	)

	test("wrong_press: none / early / late / wrong kind; rejected carries the server reason", function()
		local d = defender(1, spot.X, spot.Z + 6)
		local tasks = { [1] = { task("receive", 0.1, spot, receive) } }
		local none = run({ d }, tasks)
		expect.equal(none.reason, "wrong_press")
		expect.equal(none.detail, "none")
		local early = run({ d }, tasks, { [1] = { { kind = "Receive", t = 0.3, result = "missed" } } })
		expect.equal(early.reason, "wrong_press")
		expect.equal(early.detail, "early")
		expect.truthy((early.by :: number) < 0)
		local late = run(
			{ d },
			tasks,
			{ [1] = { { kind = "Receive", t = landing.t + 0.1, result = "out_of_range" } } }
		)
		expect.equal(late.detail, "late")
		expect.truthy((late.by :: number) > 0)
		local rej = run({ d }, tasks, { [1] = { { kind = "Receive", t = 1, result = "not_in_stance" } } })
		expect.equal(rej.reason, "rejected")
		expect.equal(rej.detail, "not_in_stance")
		-- The last press decides: a missed Receive then a refused Dive = rejected.
		local both = run({ d }, tasks, {
			[1] = {
				{ kind = "Receive", t = 1, result = "missed" },
				{ kind = "Dive", t = 1.2, result = "dive_used" },
			},
		})
		expect.equal(both.reason, "rejected")
		expect.equal(both.detail, "dive_used")
	end)

	test("wrong_press wrong_kind: a Receive press where only a dive reaches", function()
		-- Far enough that standing reach is late but a dive is in time: find such a distance on the lob.
		local found = false
		for dz = 6, 90, 0.5 do
			local d = defender(1, spot.X, spot.Z + dz)
			local m = run(
				{ d },
				{ [1] = { task("dive", 0, spot, { diveAt = 1 }) } },
				{ [1] = { { kind = "Receive", t = 1, result = "missed" } } }
			)
			if m.reachable and m.detail == "wrong_kind" then
				found = true
				break
			end
		end
		expect.truthy(found, "some distance is dive-only on the lob")
	end)

	test("blocked_path: a teammate in the straight run (clear of both ends), or the net", function()
		local d = defender(1, spot.X, spot.Z + 10)
		local mate = defender(2, spot.X, spot.Z + 5)
		local tasks = { [1] = { task("receive", 0.1, spot, receive) } }
		local m = run({ d, mate }, tasks)
		expect.equal(m.bot, 1)
		expect.equal(m.reason, "blocked_path")
		-- The mate beside the run (not in it): just a missing press.
		local beside = defender(2, spot.X + 4, spot.Z + 5)
		local m2 = run({ d, beside }, tasks)
		expect.equal(m2.bot, 1, "bot 1 got further (wrong_press) than bot 2 (not_assigned)")
		expect.equal(m2.reason, "wrong_press")
	end)

	test("blame: the reachable bot furthest down the reasons, then the most slack", function()
		local a = defender(1, spot.X, spot.Z + 3) -- closest: not assigned
		local b = defender(2, spot.X, spot.Z - 8) -- assigned, pressed early
		local m = run(
			{ a, b },
			{ [2] = { task("receive", 0.1, spot, receive) } },
			{ [2] = { { kind = "Receive", t = 0.3, result = "missed" } } }
		)
		expect.equal(m.bot, 2)
		expect.equal(m.reason, "wrong_press")
		-- Two not-assigned bots: the one with more slack.
		local m2 = run({ a, b }, {})
		expect.equal(m2.bot, 1)
		expect.equal(m2.reason, "not_assigned")
	end)

	test("digReach is unchanged by the shared sampling (slack = -pathMargin)", function()
		local defs = { defender(1, spot.X, spot.Z + 6), defender(2, -10, -10) }
		local flight = landing.t - traj.t0
		expect.near(
			BotTeam.digReach(traj, flight, defs :: any).slack,
			-BotTeam.pathMargin(traj, flight, defs :: any),
			1e-12
		)
	end)
end
