--!strict
-- T-081 headless bot matches: fixed-seed CI runs (200 rallies at 60 fps, 50 at 30, 50 at 144; team sizes 1..6) with zero
-- invariant violations, plus one deliberately broken state per invariant to prove it fires.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotLimits = require("../src/shared/BotLimits")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local MatchRecord = require("./MatchRecord")
local MatchSim = require("./MatchSim")
local Rules = require("../src/shared/Rules")
local StillpointMath = require("../src/shared/StillpointMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local VisibleStateGuard = require("./VisibleStateGuard")
local expect = require("./expect")

local Checks = MatchSim.Checks

-- Runs `sims` matches of `rallies` rallies each (team size cycling 1..6, practice cooldown so Stillpoint is used a lot).
-- T-083: odd matches at max difficulty (no noise), even ones at difficulty 0 (T-081's noise: blocks and dives).
local function runBatch(fps: number, seed0: number, sims: number, rallies: number): MatchSim.Stats
	local total: MatchSim.Stats = {}
	for i = 1, sims do
		local opts: MatchSim.Options = {
			fps = fps,
			teamSize = (i - 1) % 6 + 1,
			seed = seed0 + i,
			practice = true,
			difficulty = if i % 2 == 1 then 1 else 0,
		}
		local ok, stats = pcall(MatchSim.run, opts, rallies)
		if not ok then
			-- T-084: re-run the failing match recorded (deterministic) and keep its log for the CI artifact.
			local path = MatchRecord.saveFailure(opts, rallies)
			error(`{stats}\nmatch log: {path}`, 0)
		end
		for k, v in stats do
			total[k] = (total[k] or 0) + v
		end
	end
	return total
end

local function fires(fn: () -> (), needle: string)
	local ok, err = pcall(fn)
	expect.equal(ok, false, `expected a violation containing "{needle}"`)
	local text = tostring(err)
	expect.truthy(string.find(text, needle, 1, true) ~= nil, `"{needle}" in: {string.sub(text, 1, 200)}`)
	expect.truthy(string.find(text, "seed", 1, true) ~= nil, "the violation names the seed")
end

local function bot(): MatchSim.Bot
	local sim = MatchSim.new({ fps = 60, teamSize = 1, seed = 1 })
	return sim.bots[1]
end

return function(test)
	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a running bot sprinting through its
	-- charge, RUNUP of run-up; tests/RunPreSlow): the slowed run-up takes off earlier and slower and lands shorter,
	-- so these seeds / scenes play differently. Their live twins come in the T-253 B report commit.
	test = require("./RunPreSlow")(test, {
		"R-075: the defence's plans don't change with the hitter's hidden choices",
	})
	test = require("./BallTime1")(test, {
		"R-075: the defence's plans don't change with the hitter's hidden choices",
	})
	test("CI: 200 rallies at 60 fps, zero violations", function()
		local s = runBatch(60, 81000, 10, 20)
		expect.equal(s.rallies, 200)
		expect.truthy(
			(s.touch_Spike or 0) > 0 and (s.touch_Receive or 0) > 0 and (s.touch_Set or 0) > 0,
			"touches"
		)
		expect.truthy((s.touch_Block or 0) > 0 and (s.touch_Dive or 0) > 0, "blocks and dives")
		expect.truthy(
			(s.stillpoints or 0) > 0 and (s.pickRed or 0) + (s.pickBlue or 0) > 0,
			"Stillpoint picks"
		)
	end, { slow = true })

	test("T-083: 6v6 at max difficulty, 100 rallies at 60 fps, zero violations", function()
		local total: MatchSim.Stats = {}
		for i = 1, 2 do
			local stats = MatchSim.run(
				{ fps = 60, teamSize = 6, seed = 83000 + i, practice = true, difficulty = 1 },
				50
			)
			for k, v in stats do
				total[k] = (total[k] or 0) + v
			end
		end
		expect.equal(total.rallies, 100)
		expect.truthy((total.touch_Set or 0) > 50 and (total.touch_Spike or 0) > 50, "sets and spikes")
		expect.truthy((total.kills or 0) > 0 and (total.touch_Block or 0) > 0, "kills and blocks")
		expect.truthy((total.touch_Receive or 0) + (total.touch_Dive or 0) > 50, "serves and attacks dug")
		expect.truthy((total.stillpoints or 0) > 0, "Stillpoint used")
	end, { slow = true })

	test(
		"T-094: stillpointChance 0 -> no Stillpoint at all; the same match without it uses Stillpoint",
		function()
			local opts: MatchSim.Options =
				{ fps = 60, teamSize = 6, seed = 83001, practice = true, difficulty = 1 }
			local base = MatchSim.run(opts, 25)
			expect.truthy((base.stillpoints or 0) > 0, "the control match uses Stillpoint")
			local off = table.clone(opts)
			off.stillpointChance = 0
			local s = MatchSim.run(off, 25)
			expect.equal(s.rallies, 25)
			expect.equal(s.stillpoints or 0, 0)
			expect.equal((s.pickRed or 0) + (s.pickBlue or 0), 0)
		end,
		{ slow = true }
	)

	test(
		"R-053 / T-089: 6v6 max difficulty, latency on: blocks happen (some server-resolved), no rejected touch",
		function()
			-- T-116: "latency on" = the on-file human limits (the default latency is 0: no server-resolved blocks)
			Tune.withOverrides({ ["Bot.HumanLimits"] = 1 }, function()
				-- T-090 part 7: hitters that see the rising block exactly (mapDefenders at the contact time) aim around it
				-- almost always (~1 % of attacks blocked), so this row turns their block check off to exercise the blocks.
				local stats = MatchSim.run(
					{ fps = 60, teamSize = 6, seed = 8519, difficulty = 1, aimIgnoresBlock = true },
					40
				)
				expect.truthy((stats.touch_Block or 0) > 5, "blocks happen")
				local touches = 0
				for k, v in stats do
					if string.sub(k, 1, 6) == "touch_" then
						touches += v
					end
				end
				print(
					string.format(
						"    T-089 6v6 latency %.3f s: block touch %.1f %% (%d of %d touches), %d of %d spikes blocked, %d server-resolved",
						BotLimits.get("VirtualLatency"),
						100 * (stats.touch_Block or 0) / math.max(touches, 1),
						stats.touch_Block or 0,
						touches,
						stats.blockedSpikes or 0,
						stats.touch_Spike or 0,
						stats.serverResolvedBlocks or 0
					)
				)
				-- The first ~0.06 s of a spike path is in the past when it reaches the blockers: only the server can block there.
				expect.truthy((stats.serverResolvedBlocks or 0) > 0, "server-resolved blocks happen")
				for k, v in stats do
					expect.truthy(string.sub(k, 1, 7) ~= "reject_", `{k} = {v}`)
				end
			end)
		end,
		{ slow = true }
	)

	test(
		"T-090: 6v6 max difficulty: the defence reads every attack, commits / pre-dives, no rejected touch",
		function()
			local stats = MatchSim.run({ fps = 60, teamSize = 6, seed = 8519, difficulty = 1 }, 40)
			print(
				string.format(
					"    T-090 6v6: %d reads, %d commits, %d pre-dive plans, %d pre-dives (%d kept over a re-plan), %d dive touches of %d spikes",
					stats.reads or 0,
					stats.commits or 0,
					stats.preDivePlans or 0,
					stats.preDives or 0,
					stats.preDivesKept or 0,
					stats.touch_Dive or 0,
					stats.touch_Spike or 0
				)
			)
			expect.truthy((stats.reads or 0) > 10, "reads at the take-off")
			expect.truthy((stats.commits or 0) > 0, "commits")
			expect.truthy((stats.preDives or 0) > 0, "pre-dives")
			for k, v in stats do
				expect.truthy(string.sub(k, 1, 7) ~= "reject_", `{k} = {v}`)
			end
		end,
		{ slow = true }
	)

	test("CI: 50 rallies at 30 fps, zero violations", function()
		expect.equal(runBatch(30, 83000, 5, 10).rallies, 50)
	end, { slow = true })

	test("CI: 50 rallies at 144 fps, zero violations", function()
		expect.equal(runBatch(144, 84000, 5, 10).rallies, 50)
	end, { slow = true })

	test("same seed -> same match (reproducible)", function()
		local a = MatchSim.run({ fps = 60, teamSize = 3, seed = 7, practice = true }, 5)
		local b = MatchSim.run({ fps = 60, teamSize = 3, seed = 7, practice = true }, 5)
		for k, v in a do
			expect.equal(b[k], v, k)
		end
	end)

	-- One broken state per invariant ---------------------------------------------------------------------------

	test("net: a crossing below the net top / outside the antennas is reported, a clean one isn't", function()
		expect.truthy(Checks.crossing(Vector3.new(0, Court.netTopY() - 0.5, 0)), "through the net")
		expect.truthy(
			Checks.crossing(Vector3.new(0, 20, BallSim.crossingHalfWidth() + 0.5)),
			"outside the antenna"
		)
		expect.equal(Checks.crossing(Vector3.new(0, Court.netTopY() + 2, 0)), nil)
	end)

	test("net: the frame loop catches a ball whose plan lost its net hit (broken state)", function()
		local sim = MatchSim.new({ fps = 60, teamSize = 1, seed = 5 })
		sim.lastSide = -1
		local traj = Trajectory.new(Vector3.new(-10, 5, 0), Vector3.new(40, 0, 0), 0, nil, 0.0001, 0)
		local plan = BallSim.plan(traj)
		expect.truthy(plan.netTime ~= nil, "this path hits the net")
		plan.netTime, plan.netPos = nil, nil
		sim.ball = {
			traj = traj,
			plan = plan,
			kind = "Spike",
			toucher = 1,
			issuedAt = 0,
			version = 1,
			serve = false,
		}
		sim.plan.key = 1
		fires(function()
			for _ = 1, 60 do
				MatchSim.frame(sim)
			end
		end, "passed through the net")
	end)

	test("touches: the recount predicts Rules' faults and flags a mismatch", function()
		local r: MatchSim.Recount =
			{ team = nil, count = 0, last = nil, lastBlock = false, serving = "A", serveLive = false }
		Checks.applyRecount(r, "Serve", 1, "A")
		expect.equal(Checks.predictFault(r, "Receive", 2, "A", false), "ServeTouch")
		Checks.applyRecount(r, "Receive", 101, "B")
		expect.equal(Checks.predictFault(r, "Set", 101, "B", false), "DoubleTouch")
		expect.equal(Checks.predictFault(r, "Set", 101, "B", true), nil, "1v1 allows it")
		Checks.applyRecount(r, "Set", 102, "B")
		Checks.applyRecount(r, "Spike", 103, "B")
		expect.equal(Checks.predictFault(r, "Receive", 101, "B", false), "FourTouches")
		expect.equal(Checks.predictFault(r, "Block", 1, "A", false), nil)
		Checks.applyRecount(r, "Block", 1, "A")
		expect.equal(Checks.predictFault(r, "Receive", 1, "A", false), nil, "after its own block")
		local state = Rules.newRally("A")
		state.possession, state.touches, state.lastToucher = "B", 4, 103
		expect.truthy(Checks.touches(state, r), "4 touches")
		state.touches = 2
		expect.truthy(Checks.touches(state, r), "Rules vs recount")
	end)

	test("score: a change without a rally end, or by 2, is reported", function()
		expect.truthy(Checks.score({ A = 3, B = 4 }, { A = 4, B = 4 }, nil), "no rally end")
		expect.truthy(Checks.score({ A = 3, B = 4 }, { A = 5, B = 4 }, "A"), "two points")
		expect.truthy(Checks.score({ A = 3, B = 4 }, { A = 4, B = 4 }, "B"), "wrong team")
		expect.equal(Checks.score({ A = 3, B = 4 }, { A = 4, B = 4 }, "A"), nil)
		expect.equal(Checks.score({ A = 24, B = 23 }, { A = 0, B = 0 }, "A"), nil, "set over")
	end)

	test("score: the recount's winner agrees with Rules.pointWinner", function()
		local r: MatchSim.Recount =
			{ team = "B", count = 1, last = 101, lastBlock = false, serving = "A", serveLive = false }
		local s = Rules.newRally("A")
		s.possession = "B"
		for _, case in
			{ { "A", true, "In" }, { "B", true, "In" }, { "A", false, "Out" }, { "B", false, "Antenna" } }
		do
			local side, isIn, reason = case[1] :: string, case[2] :: boolean, case[3] :: string
			expect.equal(
				Checks.expectedWinner(r, side, isIn, reason),
				Rules.pointWinner(s, side :: any, isIn, reason :: any),
				`{side} {reason}`
			)
		end
	end)

	test("stuck: over-long jump charge / serve hold / dive / press buffer are reported", function()
		local dt = 1 / 60
		local b = bot()
		b.chargeFrom = 0
		expect.truthy(Checks.stuck(b, Config.Jump.ChargeTime + 2 * dt, dt), "charge")
		expect.equal(Checks.stuck(b, Config.Jump.ChargeTime + dt * 0.5, dt), nil)
		-- R-147 item 2: a charge carried to a retimed take-off may be held past ChargeTime; with no take-off left it is stuck
		local late = Config.Jump.ChargeTime + 2 * dt
		b.task = {
			kind = "block",
			goal = b.pos,
			goalAt = 0,
			facing = b.facing,
			jumpAt = late + 0.1,
			jumpCharge = 1,
		}
		expect.equal(Checks.stuck(b, late, dt), nil, "charge carried to a take-off ahead")
		b.passive = true
		expect.truthy(Checks.stuck(b, late, dt), "passive: no take-off left")
		b.passive = false
		b.task = { kind = "dig", goal = b.pos, goalAt = 0, facing = b.facing }
		expect.truthy(Checks.stuck(b, late, dt), "a task without a take-off")
		b.task = nil
		b.chargeFrom = nil
		b.serveHoldFrom = 0
		expect.truthy(Checks.stuck(b, Config.Serve.Clock + 2 * dt, dt), "serve hold")
		b.serveHoldFrom = nil
		b.dive = { at = 0, dir = Vector3.xAxis, start = Vector3.zero, used = false }
		expect.truthy(Checks.stuck(b, Config.Dive.Duration + Config.Dive.Recovery + 2 * dt, dt), "dive")
		b.dive = nil
		b.press = { kind = "Set", from = 0, untilT = Config.Set.BufferTime }
		expect.truthy(Checks.stuck(b, Config.Set.BufferTime + 2 * dt, dt), "press")
		b.press = nil
		b.air = { t0 = 0, start = Vector3.zero, hvel = Vector3.zero, vy0 = 1, landAt = 1 }
		expect.truthy(Checks.stuck(b, 30, dt), "air")
	end)

	test("stuck: a rally that never ends is reported (broken state)", function()
		local sim = MatchSim.new({ fps = 60, teamSize = 1, seed = 3 })
		sim.rallyStart = -MatchSim.MAX_RALLY - 1
		fires(function()
			MatchSim.frame(sim)
		end, "rally running")
	end)

	test("freeze: over-long or a moving ball is reported", function()
		local dt = 1 / 60
		local p = Vector3.new(1, 2, 3)
		expect.truthy(
			Checks.freeze(0, Config.Techniques.Stillpoint.FreezeTime + 2 * dt, dt, p, p),
			"too long"
		)
		expect.truthy(Checks.freeze(0, 0.5, dt, p, p + Vector3.new(0, 0.01, 0)), "moved")
		expect.equal(Checks.freeze(0, 0.5, dt, p, p), nil)
	end)

	test(
		"ranges: stamina / Zone points outside their bounds are reported (broken state in a running sim)",
		function()
			local b = bot()
			b.stamina.value = -1
			expect.truthy(Checks.ranges(b), "stamina < 0")
			b.stamina.value = 10
			b.zone.points = Config.Zone.MaxPoints + 1
			expect.truthy(Checks.ranges(b), "Zone > max")
			local sim = MatchSim.new({ fps = 60, teamSize = 2, seed = 9 })
			sim.bots[2].stamina.value = -5
			fires(function()
				MatchSim.frame(sim)
			end, "stamina")
		end
	)

	test("clock: game time going backwards is reported", function()
		expect.truthy(Checks.clock(5, 4.99))
		expect.equal(Checks.clock(5, 5), nil)
	end)

	test("pick: red touched / blue untouched / landing off the cell are reported", function()
		local function pick(blue: boolean, touched: string?): MatchSim.Pick
			return {
				hitter = 1,
				cell = Vector3.new(20.5, 0, 3.5),
				blue = blue,
				reason = if blue then "block" else nil,
				version = 1,
				defenders = {},
				touched = touched,
				nearest = nil,
				landed = false,
				done = true,
			}
		end
		local on = Vector3.new(20.5, BallSim.floorContactY(), 3.5)
		expect.truthy(Checks.pick(pick(false, "block"), nil, "touch"), "red touched")
		expect.truthy(Checks.pick(pick(true, nil), on, "In"), "blue untouched")
		expect.truthy(Checks.pick(pick(false, nil), on + Vector3.new(0.2, 0, 0), "In"), "off the cell")
		expect.truthy(Checks.pick(pick(false, nil), nil, "net"), "not a landing")
		expect.equal(Checks.pick(pick(false, nil), on + Vector3.new(0.05, 0, 0), "In"), nil)
		expect.equal(Checks.pick(pick(true, "block"), nil, "touch"), nil)
		-- R-050 follow-up (found by T-084's recordings, seed 3 / 60 fps / 6v6): the map grows block boxes by
		-- MapBlockSafety, so a blue (block) pick that misses the real box by <= that is the map's deliberate graze.
		local graze = pick(true, nil)
		graze.nearest = 0.02
		expect.equal(Checks.pick(graze, on, "In", 0.05), nil)
		expect.truthy(Checks.pick(graze, on, "In", 0), "no safety: still a violation")
		graze.nearest = 0.1
		expect.truthy(Checks.pick(graze, on, "In", 0.05), "missed by more than the safety")
		local wide = pick(true, nil)
		wide.reason, wide.nearest = "receive", 0.02
		expect.truthy(Checks.pick(wide, on, "In", 0.05), "receive boxes get no safety")
		expect.truthy(Checks.pick(graze, nil, "net", 1), "a graze still has to land")
		-- A-088 item 2 (seed 8546): a graze the real block then touches is what blue predicts; only within the safety
		graze.nearest = 0.02
		expect.equal(Checks.pick(graze, nil, "touch", 0.05), nil, "a graze ended by a defender's touch")
		expect.truthy(Checks.pick(graze, nil, "touch", 0), "no safety: still a violation")
		expect.truthy(Checks.pick(pick(true, nil), nil, "touch", 0.05), "no nearest: still a violation")
		-- R-155 (seed 8522 crn=1): the map's chord vs the flown path at a box surface; any blue pick may miss by the edge
		-- tolerance (a block box by the safety on top), a red one may graze inside it
		local edge = StillpointMath.EDGE_TOLERANCE
		local rcv = pick(true, nil)
		rcv.reason, rcv.nearest = "receive", edge
		expect.equal(Checks.pick(rcv, on, "In", 0), nil, "a receive graze inside the edge band")
		expect.equal(Checks.pick(rcv, nil, "touch", 0), nil, "... that the real ball then touched")
		rcv.nearest = 0.02
		expect.truthy(Checks.pick(rcv, on, "In", 0), "a receive miss past the band: still a violation")
		graze.nearest = 0.05 + edge
		expect.equal(Checks.pick(graze, on, "In", 0.05), nil, "a block graze: safety + edge")
		local red = pick(false, nil)
		red.nearest = edge
		expect.equal(Checks.pick(red, nil, "touch", 0), nil, "a red pick touched inside the edge band")
		expect.equal(Checks.pick(red, on, "In", 0), nil, "... or landed")
		red.nearest = 0.02
		expect.truthy(
			Checks.pick(red, nil, "touch", 0),
			"a red pick ended by a touch it never came near: a violation"
		)
	end)

	test("BotBrain: attack plan puts the spike hand at the ball at the contact time", function()
		local side = -1
		local facing = BotBrain.netFacing(side)
		local g = 80
		local traj = Trajectory.new(Vector3.new(-6, 14, 0), Vector3.new(0, 15, 0), 0, nil, g, 0)
		local me: BotBrain.BotView = {
			id = 1,
			team = "A",
			side = side,
			pos = Vector3.new(-8, BotBrain.STANDING_Y, 0),
			facing = facing,
			airborne = false,
			busy = false,
			stamina = 100,
			role = "hitter",
			slot = 2,
		}
		local a = BotBrain.planAttack(me, traj, 0, 2, facing, false, false)
		expect.truthy(a, "a plan")
		local plan = a :: BotBrain.AttackPlan
		local tau = plan.tc - plan.jumpAt
		local rootY = BotBrain.STANDING_Y + BotBrain.rise(BotBrain.launchVy(plan.charge, false), tau)
		local hand = Vector3.new(plan.takeoff.X, rootY, plan.takeoff.Z)
			+ Vector3.yAxis * Config.Spike.HandUp
			+ facing * Config.Spike.HandForward
		local ball = Trajectory.positionAt(traj, plan.tc)
		expect.truthy((hand - ball).Magnitude <= 1.5, `hand {hand} vs ball {ball}`)
	end)

	-- R-075 (A-059) invariance row, keep forever: the defence reads the hitter from visible state only. With the same
	-- visible state, the hitter's hidden choices (planAttack grid phase, a planned charge / contactAt / jumpAt, an aim
	-- commit, being a human) must give identical defence plans, before the take-off (block + read spots) and at it
	-- (commitDefence). This is the row that would have caught R-066's oracle (predictedAttack re-ran planAttack).
	test("R-075: the defence's plans don't change with the hitter's hidden choices", function()
		-- Q-052: the body lives in tests/VisibleStateGuard.luau (bot_tune runs the same check on every candidate).
		expect.equal(VisibleStateGuard.check(), nil)
	end)
	-- T-253 B slice 5: the row above is pinned (BallTime1 + RunPreSlow): on TimeScale 1 the slowed run-up's read no
	-- longer blocks the "outside" scene (a precondition, not a leak: checkInvariance finds no invariance failure there).
	-- This twin runs the whole check on today's ball and run-up, where both scenes block and every compare holds
	-- (checked Dec 8: no notes, not vacuous). Keep forever, like the row above.
	test(
		"R-075: the defence's plans don't change with the hitter's hidden choices (slowed run-up)",
		function()
			expect.equal(Tune.get("Bot.ChargeSlowRun"), 1)
			expect.equal(VisibleStateGuard.check(), nil)
		end
	)
end
