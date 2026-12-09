--!strict
-- T-104 part 1: bots run in for attacks, with the player's measured flight (part 0).
--   * JumpMath.carry: held = constant speed; released at take-off at sprint speed it stops in 0.17-0.20 s after
--     ~2.4 studs (part 0's measured rows), linearly, never reversing; carryTotal = the carry's end;
--   * running vs standing apex = GDD 14.8 / 13 (full) and 9 / 7 (tap);
--   * the run-up stamina cost, and a hitter below it plans standing;
--   * the net plane: over sets whose contact moves toward the net, every running plan's take-off and landing stay
--     >= NET_CLEAR from it, and a body driven through BotDriver on that plan never passes the net margin;
--   * the planner runs in when there's room and time, and stands when there isn't (at the net, late, low stamina,
--     Bot.RunAttack 0);
--   * the reader (R-077 item 3, Bot.ReadRun): a hitter with room is read on a running take-off, earlier and higher than
--     the standing read, and closer to the hitter's real (running) plan.
--   * R-093 (Bot.ReadRunGate): the reader picks run / stand with the hitter's own gate (runBeatsStandQ on planQuality):
--     a running plan that loses on spike quality is read standing, one that wins is read running, and with the gate
--     made unable to bind (RunSpeedTie at its max) the read is the old earliest-of-two read exactly.
--   * R-109 (Bot.RunKindVisible): the hitter's run / stand is BotBrain.attackKind's (its choice on the canonical grid,
--     visible inputs only) at every hidden plan offset, and the read's kind is the same: 0 mismatches on 4000
--     (set, offset) plans, both kinds and plan charges 0.5 / 1 present; RunKindVisible 0 is the control (the kind
--     moves with the offset). Only the contact time follows the offset.
--   * R-184 item 1: the same parity on the one ball (T-155) at TimeScale 0.85 / 0.9 / 1; a run kind whose contacts fit
--     between two offset-grid points keeps running on its canonical plan.

local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local BotLimits = require("../src/shared/BotLimits")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local JumpMath = require("../src/shared/JumpMath")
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
local SIDE = -1 -- side A attacks toward +X
local FACING = BotBrain.netFacing(SIDE)

-- A set from the setter at (-10, 9, 0) to a point `netX` studs from the net at `z`.
local function setTo(netX: number, z: number): Trajectory.Trajectory
	local from = Vector3.new(-10, 9, 0)
	local old = Trajectory.new(from, Vector3.zero, 0)
	local point = BotTeam.spot(SIDE, netX, z)
	local dir, aim = BotBrain.setAim(from, point, SIDE)
	return TouchMath.buildSet(old, 0, dir, aim, false, 1)
end

local function hitter(pos: Vector3, stamina: number): BotBrain.BotView
	return {
		id = 1,
		team = "A",
		side = SIDE,
		pos = pos,
		facing = FACING,
		airborne = false,
		busy = false,
		stamina = stamina,
		role = "outside",
		slot = 4,
		position = 4,
	}
end

local function withTune(path: string, value: number, fn: () -> ())
	local saved = Tune.get(path)
	Tune.set(path, value)
	local ok, err = pcall(fn)
	Tune.set(path, saved)
	if not ok then
		error(err, 0)
	end
end

-- A-077 item 1: Bot.RunSpeedTie at its max (0.6 > 1 - Spike.MinSpeed / Spike.MaxSpeed), so the spike-quality gate never
-- binds, and Bot.RunRetryFull 0: the choice is T-104 part 1's (by contact height, Bot.RunTie).
local function heightOnly(fn: () -> ())
	withTune("Bot.RunSpeedTie", 0.6, function()
		withTune("Bot.RunRetryFull", 0, fn)
	end)
end

local function apexOf(charge: number, running: boolean): number
	local vy = BotBrain.launchVy(charge, running)
	return BotBrain.rise(vy, BotBrain.apexTime(vy, running), running) -- T-241: the kind's own float
end

return function(test)
	-- T-263 (Spike / Set / Receive.ChargeTime 0.57 -> 0.45): scenes found on the 0.57 s charge (tests/ChargePre263); live
	-- twins on 0.45 s owed. Applied first, so the older pins win where they overlap.
	test = require("./ChargePre263")(test, {
		"A-077 item 1: default choice never takes a weaker spike (live ball)",
		"A-077 item 1: default choice never takes a weaker spike (slowed run-up)",
		"R-093: a running plan that loses the hitter's spike-quality gate is read standing (live ball)",
		"R-093: a running plan that loses the hitter's spike-quality gate is read standing (slowed run-up)",
	})
	-- T-253 B slice 3: scenes found on the bots' jump before T-253 (tests/JumpPre253: binary run / stand heights,
	-- 8 + 4c stamina, no drain or lockout). T-253 B report slice 4: R-093's twins are its "(slowed run-up)" rows. A-077's row
	-- fails with the pin lifted (9 flips of 64 runs, bar 10); its weaker-spike half's twin is "(slowed run-up)" (RESCUE_GRID,
	-- no pin). The RunRetryFull rescue half still has no live scene: 0 rescues on RESCUE_GRID on today's jump at the
	-- default scale and at TimeScale 1, Bot.DescentSpike 0 and 1 (Dec 8); the pinned row keeps checking it.
	test = require("./JumpPre253")(test, {
		"A-077 item 1: default choice never takes a weaker spike; RunRetryFull rescues runs with a full spike",
		"R-093: a running plan that loses the hitter's spike-quality gate is read standing",
	})
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"R-093: a running plan that loses the hitter's spike-quality gate is read standing",
		"R-093: a running plan that loses the hitter's spike-quality gate is read standing (live ball)",
		"R-109: the read's run / stand = the hitter's at every plan offset (16 offsets, plan charge 0.5 / 1)",
	})
	-- T-234: scenes found on the charge times before T-234 (0.4 / 0.35 s) (tests/ChargePre234). T-234 re-pin pass: A-077's
	-- live twin checks the weaker-spike half (the rescue half has no live scene); R-184 item 1 has none (see the rows)
	test = require("./ChargePre234")(test, {
		"A-077 item 1: default choice never takes a weaker spike; RunRetryFull rescues runs with a full spike",
		"R-184 item 1: a run kind the offset grid steps over keeps running (the canonical plan)",
	})
	-- T-235: constructed scenes placed on the jump float before T-235 (the hitter x where all six lose the gate; the run contacts between two grid points) (tests/JumpPre235)
	-- T-234 re-pin pass: R-093's live twin at x -12 (see the row)
	test = require("./JumpPre235")(test, {
		"R-093: a running plan that loses the hitter's spike-quality gate is read standing",
		"R-184 item 1: a run kind the offset grid steps over keeps running (the canonical plan)",
	})
	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a full sprint through the charge, RUNUP of
	-- run-up; tests/RunPreSlow). The slowed run-up takes off slower and lands shorter, so a hitter at these x now runs
	-- (or stands) on other sets; the twins on today's run-up are the "(slowed run-up)" rows (scans in their comments).
	-- T-253 B report (slice 1), the two pins with no "(slowed run-up)" row: R-109's base row on today's run-up keeps
	-- 4000 plans, 0 mismatches, but runs 3776 of 4000 (the "both kinds" bar is <= 3500); its live twin is the
	-- `(live box)` row (decided at now 0.1), which runs unpinned and passes on 825e222e. R-184 item 1 still has no
	-- live scene: its finder (netX 2/3/4/5/6/8 x z -20..20 step 4 x z factor 0.7 / 1 x hitter x -18..-6 step 2, Dec 8)
	-- gives 802 running sets at the default scale and 548 at TimeScale 1, the running grid steps over >= 2 offsets in
	-- none of them, and the property (every offset runs, a stepped-over one takes the canonical plan) holds on all.
	test = require("./RunPreSlow")(test, {
		"A-077 item 1: default choice never takes a weaker spike (live ball)",
		"R-093: a running plan that loses the hitter's spike-quality gate is read standing",
		"R-093: a running plan that loses the hitter's spike-quality gate is read standing (live box)",
		"R-093: a running plan that loses the hitter's spike-quality gate is read standing: read tc within a read step of the plan (live box)",
		"R-109: the read's run / stand = the hitter's at every plan offset (16 offsets, plan charge 0.5 / 1)",
		"R-184 item 1: a run kind the offset grid steps over keeps running (the canonical plan)",
	})
	test = require("./BallTime1")(test, {
		"choice: running with room and time; standing with no room, late, tired or Bot.RunAttack 0",
		"fullSpike (A-077 retry; T-171.1 deleted the RunFullSpike probe): a running plan meets the ball only with a full spike charge",
		"A-077 item 1: default choice never takes a weaker spike; RunRetryFull rescues runs with a full spike",
		"A-077 item 1: default choice never takes a weaker spike (live ball)",
		"R-093: a running plan that loses the hitter's spike-quality gate is read standing",
		"R-093: planQuality at a plan's own contact = that plan's attackQuality (the planner's pick, both kinds)",
	})
	test(
		"carry: held keeps the speed; released stops in 0.17-0.20 s after ~2.4 studs, linear, no reverse",
		function()
			local v = Vector3.new(24.4, 0, 0)
			local delay, accel = Tune.get("Bot.AirInputDelay"), Tune.get("Bot.AirAccel")
			local off, vel = JumpMath.carry(v, 0.5, nil, nil)
			expect.vecNear(off, v * 0.5, 1e-9, "held: hvel x tau")
			expect.vecNear(vel, v, 1e-9, "held: speed kept")
			local stopAt = delay + 24.4 / accel
			expect.truthy(stopAt >= 0.17 and stopAt <= 0.2, `stops at {stopAt}`)
			local total = JumpMath.carryTotal(24.4, delay, accel)
			expect.truthy(math.abs(total - 2.4) <= 0.15, `carry {total} vs measured 2.4`)
			local last = -1
			for i = 0, 60 do
				local tau = i / 60
				local o, hv = JumpMath.carry(v, tau, delay, accel)
				expect.truthy(o.X >= last - 1e-9, `monotone at {tau}`)
				expect.truthy(hv.X >= 0 and hv.X <= 24.4 + 1e-9, `no reverse at {tau}`)
				if tau > delay then
					expect.near(
						hv.X,
						math.max(24.4 - accel * (tau - delay), 0),
						1e-5,
						`linear at {tau} (float32)`
					)
				end
				last = o.X
			end
			expect.near(last, total, 1e-5, "the end of the carry = carryTotal")
			local o0 = JumpMath.carry(Vector3.zero, 0.5, delay, accel)
			expect.vecNear(o0, Vector3.zero, 1e-12, "no speed, no carry")
		end
	)

	test("apex: running (sprint press, T-253 B) 14.627 / 8.627, standing 13 / 7 (GDD 3.3)", function()
		local bonus = Config.Movement.SprintSpeed / Config.Jump.RunBonusDivisor -- 24.4 / 15 (was RunMax 14.8 / RunMin 9)
		expect.near(apexOf(1, true), Config.Jump.MaxHeight + bonus, 0.02, "running full")
		expect.near(apexOf(0, true), Config.Jump.MinHeight + bonus, 0.02, "running tap")
		expect.near(apexOf(1, false), Config.Jump.MaxHeight, 0.02, "standing full")
		expect.near(apexOf(0, false), Config.Jump.MinHeight, 0.02, "standing tap")
	end)

	test(
		"run-up stamina: sprint x RUNUP + jump (T-253 B: 9 + charge bonus) + spike; below it the hitter stands",
		function()
			-- A-077 item 1: the running-plan mechanics under the T-104 part 1 (height-only) choice
			heightOnly(function()
				local st = Config.Stamina
				-- T-253 B slice 5: the sprint is paid over the whole run-up (BotBrain.runLead: max(RUNUP, the charge's fill))
				local function sprintCost(charge: number): number
					return Tune.get("Stamina.SprintCostPerSecond") * BotBrain.runLead(charge)
				end
				expect.near(
					BotBrain.runLead(1),
					Tune.get("Jump.ChargeTime"),
					1e-12,
					"full charge: the 0.33 s hold"
				)
				expect.near(BotBrain.runLead(0.5), BotBrain.RUNUP, 1e-12, "half charge: RUNUP")
				expect.near(
					BotBrain.runupStamina(1),
					sprintCost(1)
						+ st.JumpBaseCost
						+ (Config.Jump.MaxHeight - Config.Jump.MinHeight)
						+ st.SpikeCost,
					1e-9,
					"full charge: 9 + 6"
				)
				expect.near(
					BotBrain.runupStamina(0.5),
					sprintCost(0.5) + st.JumpBaseCost + Config.Jump.MeterBonus * 0.5 + st.SpikeCost,
					1e-9,
					"half charge: 9 + 3.333"
				)
				local traj = setTo(4, -16)
				local pos = Vector3.new(-14, STAND, -16)
				local run = BotBrain.planAttackChoice(hitter(pos, 100), traj, 0, 3, FACING)
				expect.truthy(
					run and run.running and run.airRelease == 0,
					"full stamina: a running plan, released at take-off"
				)
				local low =
					BotBrain.planAttackChoice(hitter(pos, BotBrain.runupStamina(0) - 0.5), traj, 0, 3, FACING)
				expect.truthy(low and not low.running and low.airRelease == nil, "below the cost: standing")
			end)
		end
	)

	test(
		"net plane: every running plan's take-off and landing stay off the net; the driven body never passes it",
		function()
			local plans = 0
			for _, netX in { 0.5, 1, 1.5, 2, 3, 4, 6 } do
				for _, z in { -16, 0, 16 } do
					local traj = setTo(netX, z)
					local b = hitter(Vector3.new(-16, STAND, z), 100)
					local a = BotBrain.planAttack(b, traj, 0, 3, FACING, true, false)
					if a then
						plans += 1
						local tau = a.tc - a.jumpAt
						local _, total = BotBrain.runCarry(FACING, tau, BotBrain.runTakeoffSpeed(a.charge)) -- T-253 B slice 5
						local landing = a.takeoff + FACING * total
						local name = `netX {netX} z {z}`
						expect.truthy(
							a.takeoff.X * SIDE >= BotBrain.NET_CLEAR,
							`{name}: take-off {a.takeoff}`
						)
						expect.truthy(landing.X * SIDE >= BotBrain.NET_CLEAR, `{name}: landing {landing}`)
						-- T-253 B slice 5: the plan's take-off plus the slowed take-off's carry to the contact is the root
						-- under the ball (ball minus facing x Spike.HandForward)
						local ball = Trajectory.positionAt(traj, a.tc)
						local root = Vector3.new(ball.X, 0, ball.Z) - FACING * Config.Spike.HandForward
						local reached = a.takeoff
							+ BotBrain.runCarry(FACING, tau, BotBrain.runTakeoffSpeed(a.charge))
						expect.near(reached.X, root.X, 1e-6, `{name}: contact root X`)
						expect.near(reached.Z, root.Z, 1e-6, `{name}: contact root Z`)
						-- drive a body on the plan's task through the shared driver
						local body: BotDriver.Body = {
							pos = b.pos,
							prevPos = b.pos,
							vel = Vector3.zero,
							facing = FACING,
							side = SIDE,
							blockHeld = false,
							stance = false,
							passive = false,
							task = {
								kind = "attack",
								goal = a.goal,
								goalAt = a.goalAt,
								facing = FACING,
								jumpAt = a.jumpAt,
								jumpCharge = a.charge,
								running = true,
								runFrom = a.runFrom,
								airRelease = a.airRelease,
							},
						}
						local adapter: BotDriver.Adapter = {
							staminaValue = function(): number
								return 100
							end,
							stamina = function() end,
							jumpCharge = function(c: number): number
								return c
							end,
							diveAllowed = function(): boolean
								return false
							end,
							takeoff = function() end,
							landed = function() end,
							grounded = function() end,
							dove = function() end,
							toss = function() end,
							pressAllowed = function(): boolean
								return false
							end,
							pressed = function() end,
							pressExpired = function() end,
							finish = function() end,
						}
						local g, f, flew = 0, 0, false
						while g < a.jumpAt + 1.2 do
							f += 1
							local gNext = f / 60
							BotDriver.stepBody(body, adapter, g, gNext)
							g = gNext
							local air = body.air
							if air and not flew then
								-- T-253 B slice 5: the driven run-up (slowed while the charge is held) takes off where the
								-- plan put the take-off, at the plan's take-off speed
								expect.near(air.start.X, a.takeoff.X, 1e-3, `{name}: driven take-off X`)
								expect.near(air.start.Z, a.takeoff.Z, 1e-3, `{name}: driven take-off Z`)
								expect.near(
									air.hvel.Magnitude,
									BotBrain.runTakeoffSpeed(a.charge),
									1e-3,
									`{name}: driven take-off speed`
								)
							end
							if
								air
								and g - air.t0 >= a.tc - a.jumpAt
								and g - air.t0 < a.tc - a.jumpAt + 1 / 60
							then
								-- at the contact frame the root is on the plan's carry (the hand meets the ball)
								local off =
									BotBrain.runCarry(FACING, g - air.t0, BotBrain.runTakeoffSpeed(a.charge))
								expect.near(
									body.pos.X,
									(a.takeoff + off).X,
									1e-3,
									`{name}: root on the planned carry`
								)
							end
							flew = flew or air ~= nil
							expect.truthy(
								body.pos.X * SIDE >= BotDriver.NET_MARGIN - 1e-6,
								`{name}: root {body.pos} at {g}`
							)
							if flew and body.air == nil then
								break
							end
						end
						expect.truthy(flew, `{name}: took off`)
					end
				end
			end
			expect.truthy(plans >= 6, `running plans tested: {plans}`)
			-- a ball rising fast along the net, just off it: a quick (tau < the 0.19 s stop) running contact would carry the
			-- body on into the net after the hit; the planner keeps the landing off it (mutation: drop that bound -> fails)
			for _, h in { 6, 7, 8, 9 } do
				local quick = Trajectory.new(
					Vector3.new(-0.62 + Config.Spike.HandForward, h, -10),
					Vector3.new(0, 40, 8),
					0
				)
				local q = BotBrain.planAttack(
					hitter(Vector3.new(-14, STAND, 0), 100),
					quick,
					0,
					3,
					FACING,
					true,
					false
				)
				if q then
					-- T-253 B slice 5: the take-off's own (slowed) speed
					local _, total =
						BotBrain.runCarry(FACING, q.tc - q.jumpAt, BotBrain.runTakeoffSpeed(q.charge))
					expect.truthy(
						(q.takeoff + FACING * total).X * SIDE >= BotBrain.NET_CLEAR,
						`quick ball h {h}: landing kept off the net`
					)
				end
			end
		end
	)

	test(
		"choice: running with room and time; standing with no room, late, tired or Bot.RunAttack 0",
		humanLimits(function()
			-- A-077 item 1: the running-plan mechanics under the T-104 part 1 (height-only) choice
			heightOnly(function()
				local traj = setTo(4, -16)
				local b = hitter(Vector3.new(-14, STAND, -16), 100)
				local run = BotBrain.planAttackChoice(b, traj, 0, 3, FACING) :: BotBrain.AttackPlan
				local stand = BotBrain.planAttack(b, traj, 0, 3, FACING, false, false) :: BotBrain.AttackPlan
				expect.truthy(run.running, "room and time: runs in")
				expect.truthy(
					Trajectory.positionAt(traj, run.tc).Y
						>= Trajectory.positionAt(traj, stand.tc).Y - Tune.get("Bot.RunTie"),
					"its contact is not lower than the standing one (beyond the tie)"
				)
				expect.truthy(
					run.goal.X * SIDE > run.takeoff.X * SIDE + 1,
					"the run-up starts behind the take-off"
				)
				expect.near(
					run.runFrom :: number,
					run.jumpAt - BotBrain.runLead(run.charge), -- T-253 B slice 5: max(RUNUP, the charge's fill)
					1e-9,
					"a RUNUP sprint before take-off"
				)
				-- no room: a hitter still at the net has to back off for a run-up; its running contact comes later and lower,
				-- so it jumps standing, and once the set is close no running plan fits at all
				-- T-253 B slice 5: x -2 (was -4): the slowed run-up covers less ground, so from x -4 a running plan now fits
				-- as high as the standing one; scan (Dec 8, TimeScale 1): every claim below holds at x -2.6..-0.6
				local atNet = hitter(Vector3.new(-2, STAND, -16), 100)
				local nr = BotBrain.planAttack(atNet, traj, 0, 3, FACING, true, false) :: BotBrain.AttackPlan
				local ns = BotBrain.planAttack(atNet, traj, 0, 3, FACING, false, false) :: BotBrain.AttackPlan
				expect.truthy(
					Trajectory.positionAt(traj, nr.tc).Y
						< Trajectory.positionAt(traj, ns.tc).Y - Tune.get("Bot.RunTie"),
					"at the net: the running contact is lower"
				)
				local c0 = BotBrain.planAttackChoice(atNet, traj, 0, 3, FACING)
				expect.truthy(c0 and not c0.running, "at the net: standing")
				expect.equal(
					BotBrain.planAttack(atNet, traj, 0.25, 3, FACING, true, false),
					nil,
					"late: no running plan"
				)
				local cl = BotBrain.planAttackChoice(atNet, traj, 0.25, 3, FACING)
				expect.truthy(cl and not cl.running, "late: standing")
				withTune("Bot.RunAttack", 0, function()
					local off = BotBrain.planAttackChoice(b, traj, 0, 3, FACING) :: BotBrain.AttackPlan
					expect.truthy(not off.running, "RunAttack 0: standing")
					expect.equal(off.tc, stand.tc, "RunAttack 0 = the old standing plan")
				end)
			end)
		end)
	)

	test(
		"read (R-077 item 3): a hitter with room is read running in, earlier and closer to its real plan",
		function()
			-- A-077 item 1: the running-plan mechanics under the T-104 part 1 (height-only) choice
			heightOnly(function()
				local errOn, errOff, n = 0, 0, 0
				for _, z in { -16, -8, 0, 8, 16 } do
					for _, netX in { 3, 4, 6 } do
						local traj = setTo(netX, z)
						local b = hitter(Vector3.new(-14, STAND, z), 100)
						local plan = BotBrain.planAttackChoice(b, traj, 0, 3, FACING)
						local tOn = BotBrain.readContact(traj, b, 0, 3, FACING)
						local tOff: number? = nil
						withTune("Bot.ReadRun", 0, function()
							tOff = BotBrain.readContact(traj, b, 0, 3, FACING)
						end)
						if plan and plan.running and tOn and tOff then
							n += 1
							expect.truthy(
								tOn <= (tOff :: number) + 1e-9,
								`z {z} netX {netX}: running read no later`
							)
							errOn += math.abs(tOn - plan.tc)
							errOff += math.abs((tOff :: number) - plan.tc)
						end
					end
				end
				expect.truthy(n >= 8, `running hitters read: {n}`)
				expect.truthy(errOn < errOff, `mean |read - plan| on {errOn / n} vs off {errOff / n}`)
			end)
		end
	)

	test(
		"fullSpike (A-077 retry; T-171.1 deleted the RunFullSpike probe): a running plan meets the ball only with a full spike charge",
		function()
			local n = 0
			for _, z in { -16, -8, 0, 8, 16 } do
				for _, netX in { 3, 4, 6 } do
					local traj = setTo(netX, z)
					local a = BotBrain.planAttack(
						hitter(Vector3.new(-14, STAND, z), 100),
						traj,
						0,
						3,
						FACING,
						true,
						false,
						nil,
						nil,
						true
					)
					if a then
						n += 1
						expect.truthy(
							a.tc - a.jumpAt >= Tune.get("Spike.ChargeTime") - 1e-9,
							`z {z} netX {netX}`
						)
					end
				end
			end
			local early = 0
			for _, z in { -16, -8, 0, 8, 16 } do
				for _, netX in { 3, 4, 6 } do
					local a = BotBrain.planAttack(
						hitter(Vector3.new(-14, STAND, z), 100),
						setTo(netX, z),
						0,
						3,
						FACING,
						true,
						false
					)
					if a and a.tc - a.jumpAt < Tune.get("Spike.ChargeTime") then
						early += 1
					end
				end
			end
			expect.truthy(
				early > 0,
				`off (default): some running plans meet the ball before a full charge ({early}; n on {n})`
			)
		end
	)

	-- A-077 item 1: running vs standing by spike quality.
	local GRID_Z, GRID_NX, GRID_HX = { -16, -8, 0, 8, 16 }, { 2, 3, 4, 6, 8 }, { -10, -14, -18 }
	-- R-184 (T-155 one ball, off tests/OldBall): the RunRetryFull rescue half runs on a denser grid: on the one ball (at
	-- TimeScale 1) the grid above has 4 rescues, this one 64 of 378 sets
	local RESCUE_GRID = {
		{ -16, -12, -8, -4, 0, 4, 8, 12, 16 },
		{ 2, 3, 4, 5, 6, 7, 8 },
		{ -8, -10, -12, -14, -16, -18 },
	}
	local function eachSet(
		fn: (traj: Trajectory.Trajectory, b: BotBrain.BotView, tag: string) -> (),
		grid: { { number } }?
	)
		local gz, gnx, ghx = GRID_Z, GRID_NX, GRID_HX
		if grid then
			gz, gnx, ghx = grid[1], grid[2], grid[3]
		end
		for _, z in gz do
			for _, netX in gnx do
				for _, hx in ghx do
					fn(setTo(netX, z), hitter(Vector3.new(hx, STAND, z), 100), `z {z} netX {netX} hx {hx}`)
				end
			end
		end
	end
	local function yAt(traj: Trajectory.Trajectory, p: BotBrain.AttackPlan): number
		return Trajectory.positionAt(traj, p.tc).Y
	end

	test("A-077 item 1: attack quality = spikeSpeed(charge held from take-off) / Spike.MaxSpeed", function()
		local ct = Tune.get("Spike.ChargeTime")
		local lo, hi = Tune.get("Spike.MinSpeed"), Tune.get("Spike.MaxSpeed")
		local function q(tau: number): number
			return BotBrain.attackQuality({ tc = 2 + tau, jumpAt = 2 } :: any)
		end
		expect.near(q(0), lo / hi, 1e-9, "contact at take-off: MinSpeed")
		expect.near(q(ct / 2), (lo + hi) / 2 / hi, 1e-9, "half the charge time")
		expect.near(q(ct), 1, 1e-9, "a full charge")
		expect.near(q(ct + 0.3), 1, 1e-9, "capped at 1")
	end)

	test("A-077 item 1: the choice table (spike-quality gap x contact-height gap)", function()
		local traj = setTo(4, -16)
		local ct = Tune.get("Spike.ChargeTime")
		local lo, hi = Tune.get("Spike.MinSpeed"), Tune.get("Spike.MaxSpeed")
		local function plan(tc: number, q: number): BotBrain.AttackPlan
			local tau = (q * hi - lo) / (hi - lo) * ct
			return { tc = tc, jumpAt = tc - tau } :: any
		end
		local tie, hTie = Tune.get("Bot.RunSpeedTie"), Tune.get("Bot.RunTie")
		expect.near(tie, 0.05, 1e-9, "Bot.RunSpeedTie default (A-077)")
		expect.equal(Config.Bot.RunRetryFull, 1, "Bot.RunRetryFull ships on (measured, b91d744b)")
		local tStand = 1.0
		local quad = { ["run"] = 0, ["q loses"] = 0, ["h loses"] = 0, ["both lose"] = 0 }
		for _, qGap in { -0.2, -0.0501, -0.0499, 0, 0.05 } do
			for _, tRun in { 0.6, 0.8, 0.9, 1.0, 1.1, 1.2, 1.4 } do
				local stand, run = plan(tStand, 0.9), plan(tRun, 0.9 + qGap)
				local hGap = yAt(traj, run) - yAt(traj, stand)
				local qOk, hOk = qGap >= -tie, hGap >= -hTie
				local got = BotBrain.runBeatsStand(traj, run, stand)
				expect.equal(got, qOk and hOk, `q gap {qGap} height gap {string.format("%.2f", hGap)}`)
				local key = if qOk and hOk
					then "run"
					elseif hOk then "q loses"
					elseif qOk then "h loses"
					else "both lose"
				quad[key] += 1
			end
		end
		for key, n in quad do
			expect.truthy(n >= 1, `the table covers "{key}" ({n})`)
		end
	end)

	test(
		"A-077 item 1: RunSpeedTie at its max = the T-104 part 1 choice; RunSpeedTie 0 + RunTie at its max = by quality",
		function()
			local n = 0
			heightOnly(function()
				eachSet(function(traj, b, tag)
					local stand = BotBrain.planAttack(b, traj, 0, 3, FACING, false, false)
					local run = BotBrain.planAttack(b, traj, 0, 3, FACING, true, false)
					local old = if run == nil
						then stand
						elseif stand == nil then run
						elseif yAt(traj, run) >= yAt(traj, stand) - Tune.get("Bot.RunTie") then run
						else stand
					local got = BotBrain.planAttackChoice(b, traj, 0, 3, FACING)
					expect.equal(got and got.tc, old and old.tc, `{tag}: tc`)
					expect.equal(got and got.running, old and old.running, `{tag}: running`)
					n += 1
				end)
			end)
			expect.equal(n, #GRID_Z * #GRID_NX * #GRID_HX, "every set")
			withTune("Bot.RunSpeedTie", 0, function()
				withTune("Bot.RunTie", 2, function()
					withTune("Bot.RunRetryFull", 0, function()
						eachSet(function(traj, b, tag)
							local stand = BotBrain.planAttack(b, traj, 0, 3, FACING, false, false)
							local run = BotBrain.planAttack(b, traj, 0, 3, FACING, true, false)
							local got = BotBrain.planAttackChoice(b, traj, 0, 3, FACING)
							if run and stand and yAt(traj, run) >= yAt(traj, stand) - 2 then
								local want = BotBrain.attackQuality(run) >= BotBrain.attackQuality(stand)
								expect.equal(got and got.running, want, `{tag}: by quality`)
							end
						end)
					end)
				end)
			end)
		end
	)

	local A077_ROW =
		"A-077 item 1: default choice never takes a weaker spike; RunRetryFull rescues runs with a full spike"
	-- rescue: also the RunRetryFull half (the live twin has no scene for it)
	local function a077Row(rescue: boolean, grid: { { number } }?)
		do
			local runs, flips = 0, 0
			eachSet(function(traj, b, tag)
				local stand = BotBrain.planAttack(b, traj, 0, 3, FACING, false, false) :: BotBrain.AttackPlan
				local got = BotBrain.planAttackChoice(b, traj, 0, 3, FACING) :: BotBrain.AttackPlan
				local old: BotBrain.AttackPlan? = nil
				heightOnly(function()
					old = BotBrain.planAttackChoice(b, traj, 0, 3, FACING)
				end)
				if got.running then
					runs += 1
					expect.truthy(
						BotBrain.attackQuality(got)
							>= BotBrain.attackQuality(stand) - Tune.get("Bot.RunSpeedTie") - 1e-9,
						`{tag}: running spike within the tie`
					)
				end
				if old and old.running and not got.running then
					flips += 1
				end
			end, grid)
			expect.truthy(
				flips >= 10,
				`the gate turns weaker running spikes into standing ones ({flips}; runs {runs})`
			)
			if not rescue then
				return
			end
			local rescued = 0
			withTune("Bot.RunRetryFull", 1, function()
				eachSet(function(traj, b, tag)
					local stand =
						BotBrain.planAttack(b, traj, 0, 3, FACING, false, false) :: BotBrain.AttackPlan
					local first = BotBrain.planAttack(b, traj, 0, 3, FACING, true, false)
					local got = BotBrain.planAttackChoice(b, traj, 0, 3, FACING) :: BotBrain.AttackPlan
					if got.running and first and not BotBrain.runBeatsStand(traj, first, stand) then
						rescued += 1
						expect.near(BotBrain.attackQuality(got), 1, 1e-9, `{tag}: the retry is a full spike`)
						expect.truthy(got.tc > first.tc, `{tag}: met later on the same set`)
						expect.truthy(BotBrain.runBeatsStand(traj, got, stand), `{tag}: and beats standing`)
					end
				end, RESCUE_GRID)
			end)
			expect.truthy(rescued >= 10, `RunRetryFull 1 rescues running attacks ({rescued})`)
		end
	end
	test(A077_ROW, function()
		a077Row(true)
	end)
	-- T-234 re-pin pass: the weaker-spike half of the row above on today's ball (the row above keeps its ChargePre234 pin;
	-- both keep BallTime1, the TimeScale 1 path: at the default scale this grid has 7 flips of 66 runs, bar 10). The
	-- RunRetryFull rescue half has no live scene: at Bot.DescentSpike 0 (today's default) no running full spike meets the
	-- ball before its apex at the 0.57 s charge (0 rescues, tests/DescentSpike.spec pins it as the T-234 regression,
	-- Q-181), and at flag 1 the retry's descent contact is 2.1-5.5 studs under the standing one on this grid (47
	-- candidates, 0 rescues at Bot.RunTie 0.25, printed by DescentSpike.spec). Its pinned original keeps checking it.
	-- Mutant (by hand, Dec 7): Bot.RunSpeedTie 0.6 (the gate never binds) fails "the gate turns weaker running spikes
	-- into standing ones" (0 flips).
	test("A-077 item 1: default choice never takes a weaker spike (live ball)", function()
		a077Row(false)
	end)
	-- T-253 B slice 5: the weaker-spike half on the slowed run-up, on the default ball (no BallTime1). Count (Dec 8,
	-- 243eb678 + the slowdown): the 5 x 5 x 3 grid above has 5 flips of 70 runs (TimeScale 1: 9 of 64), RESCUE_GRID 14 of
	-- 350 (TimeScale 1: 86 of 268), so this twin runs on RESCUE_GRID (bar 10). Mutant (by hand, Dec 8): Bot.RunSpeedTie
	-- 0.6 (the gate never binds) fails "the gate turns weaker running spikes into standing ones" (0 flips).
	test("A-077 item 1: default choice never takes a weaker spike (slowed run-up)", function()
		a077Row(false, RESCUE_GRID)
	end)

	-- R-093: the reader's read under the gate on and off.
	local function readBoth(traj: Trajectory.Trajectory, b: BotBrain.BotView): ({ any }, { any })
		local on = table.pack(BotBrain.readContact(traj, b, 0, 3, FACING))
		local off: { any } = {}
		withTune("Bot.ReadRunGate", 0, function()
			off = table.pack(BotBrain.readContact(traj, b, 0, 3, FACING))
		end)
		return on, off
	end

	local R093_ROW = "R-093: a running plan that loses the hitter's spike-quality gate is read standing"
	-- `noTc`: skip the read-tc-vs-plan bar; `noGate`: skip "the old read runs" (A-254: on the timed read the earliest
	-- of the two stands too, see the rows); `timing`: Bot.ReadTiming for the row (nil = the default)
	local function r093Row(hx: number, noTc: boolean?, noGate: boolean?, timing: number?): () -> ()
		return humanLimits(function()
			if timing ~= nil then
				withTune("Bot.ReadTiming", timing, function()
					r093Row(hx, noTc, noGate)()
				end)
				return
			end
			local n = 0
			for _, z in { -8, 8 } do
				for _, netX in { 2, 3, 4 } do
					local traj = setTo(netX, z)
					-- R-184 (T-155 one ball, off tests/OldBall): x -9.5, was -10; on the one ball (TimeScale 1) a hitter
					-- at -10 wins the gate on netX 2 / 3 and runs; -9.5 is the x where all six lose it (-9: netX 4's
					-- old read already stands)
					local b = hitter(Vector3.new(hx, STAND, z), 100)
					local where = `z {z} netX {netX}`
					local plan = BotBrain.planAttackChoice(b, traj, 0, 3, FACING) :: BotBrain.AttackPlan
					local run = BotBrain.planAttack(b, traj, 0, 3, FACING, true, false) :: BotBrain.AttackPlan
					local stand =
						BotBrain.planAttack(b, traj, 0, 3, FACING, false, false) :: BotBrain.AttackPlan
					expect.truthy(plan and run and stand, `{where}: plans`)
					expect.truthy(not plan.running, `{where}: the hitter stands`)
					expect.truthy(
						BotBrain.attackQuality(run)
							< BotBrain.attackQuality(stand) - Tune.get("Bot.RunSpeedTie"),
						`{where}: running loses on spike quality`
					)
					local on, off = readBoth(traj, b)
					if not noGate then
						expect.equal(off[4], "run", `{where}: the old read runs`)
					end
					expect.equal(on[4], "stand", `{where}: the gated read stands`)
					if not noTc then
						expect.truthy(
							math.abs(on[1] - plan.tc) <= BotBrain.READ_STEP + 1e-6,
							`{where}: read tc {on[1]} vs plan {plan.tc}`
						)
					end
					n += 1
				end
			end
			expect.equal(n, 6)
		end)
	end
	test(R093_ROW, r093Row(-9.5))
	-- T-234 re-pin pass: the same row on today's ball (the row above keeps its JumpPre235 + BallTime1 pins), at the
	-- default Ball.TimeScale. Scan (Dec 7, today's Config, hitter x -20..-5 step 0.25): all six sets pass at x -14..-10
	-- (-14.5 / -14.25: 2 of 6, the other four run; -9.75 / -9.5: 4 of 6, netX 4 runs; elsewhere every set runs), so the
	-- twin stands in the middle, x -12. Mutant (by hand, Dec 7): Bot.ReadRunGate 0 for both reads fails "the gated read
	-- stands".
	test(`{R093_ROW} (live ball)`, r093Row(-12))
	-- T-244 batch report, slice 4: the two rows above keep their HitPre244 pin. Scan (Dec 8, bfbf7249, unpinned, hitter
	-- x -24..-2 step 0.5, then -9.5..-6.5 step 0.25): all six sets lose the gate, stand, the old read runs and the gated
	-- read stands at x -8.5..-6 (x -12 now runs on every set: the 0.33 s charge (T-246) gives the run a full spike). But
	-- the read's tc is 0.083-0.150 s after the plan's everywhere in that window (bar READ_STEP 1/60). Cause, one value at
	-- a time at x -7.5: Jump.ChargeTime 0.5 alone brings the plans back to charge 0.5 = Bot.ReadCharge (read within a
	-- frame); the box and the buffers change nothing. On 0.33 the standing hitter takes a full charge and meets the set
	-- earlier and higher than the half-charge apex the reader assumes (A-145's stale read, now on standing contacts).
	-- So the twin asserts the gate half at x -7.5 and the tc half is pending on Q-199. Mutant (by hand, Dec 8):
	-- Bot.ReadRunGate 0 for both reads fails "the gated read stands".
	-- T-253 B slice 4 (A-254, Bot.ReadTiming 1): the reader now takes the charge from the hitter's visible timing, so
	-- this twin keeps the read before A-254 (ReadTiming 0) for its gate half. Scan (Dec 8, 125696e2 + A-254, hitter x
	-- -24..-2 step 0.5) on the timed read: all six "old read runs / gated read stands" nowhere (x -8.5: 4 of 6, -9 and
	-- -24: 2, -23.5: 4): with the full charge in the read, the earliest of the two contacts is the standing one too
	-- (the hitter's own pick), so there is no live scene for the gate half; the pinned rows keep checking it.
	test(`{R093_ROW} (live box)`, r093Row(-7.5, true, false, 0))
	-- A-254 (Q-199's tc half, was pending): the same scene on the timed read: the hitter stands, the gated read stands,
	-- and its tc is within one READ_STEP of the plan on all six (worst 0.017 s at x -8.5..-2; ReadTiming 0: 0.083-0.150
	-- at x -8.5..-6.5). "The old read runs" is skipped (the timed earliest-of-two stands, as above). Mutant (by hand,
	-- Dec 8): readScan with ReadCharge alone (READ_CHARGES ignored) fails "read tc" (z -8 netX 2: 1.220 vs plan 1.120).
	test(`{R093_ROW}: read tc within a read step of the plan (live box)`, r093Row(-7.5, false, true))
	-- T-253 B slice 5: the three rows above keep their scenes on the old run-up (tests/RunPreSlow): on the slowed run-up
	-- a hitter at x -7.5 runs on every set. Scan (Dec 8, 243eb678 + the slowdown, default ball and read, hitter x
	-- -24..-2 step 0.5): all six sets stand, lose the gate, the old read runs, the gated read stands and its tc is within
	-- one READ_STEP of the plan at x -15.5..-14 (-16 / -16.5: 2 of 6; -13.5: 4; x -6.5..-2 stand but the old read
	-- stands too), so the full row (both halves) is live again at x -14.75. Mutants (by hand, Dec 8): Bot.ReadRunGate
	-- 0 for both reads fails "the gated read stands"; readScan with ReadCharge alone fails "read tc".
	test(`{R093_ROW} (slowed run-up)`, r093Row(-14.75))

	test("R-093: a running plan that wins the gate is read running, as before", function()
		for _, z in { -8, 8 } do
			for _, netX in { 2, 3, 4 } do
				local traj = setTo(netX, z)
				local b = hitter(Vector3.new(-14, STAND, z), 100)
				local where = `z {z} netX {netX}`
				local plan = BotBrain.planAttackChoice(b, traj, 0, 3, FACING) :: BotBrain.AttackPlan
				expect.truthy(plan and plan.running, `{where}: the hitter runs`)
				local on, off = readBoth(traj, b)
				expect.equal(on[4], "run", `{where}: read running`)
				for i = 1, 4 do
					expect.equal(on[i], off[i], `{where}: value {i} = the old read`)
				end
			end
		end
	end)

	-- (R-109: the reader's own run / stand pick, so with Bot.RunKindVisible 0)
	test("R-093: RunSpeedTie at its max (the gate can't bind on quality) = the old read exactly", function()
		local n, ran = 0, 0
		withTune("Bot.RunKindVisible", 0, function()
			withTune("Bot.RunSpeedTie", 0.6, function()
				for _, hx in { -14, -10, -7, -5 } do
					for _, z in { -8, 0, 8 } do
						for _, netX in { 2, 3, 4, 6, 8 } do
							local traj = setTo(netX, z)
							local on, off = readBoth(traj, hitter(Vector3.new(hx, STAND, z), 100))
							for i = 1, 4 do
								expect.equal(on[i], off[i], `hx {hx} z {z} netX {netX}: value {i}`)
							end
							n += 1
							if on[4] == "run" then
								ran += 1
							end
						end
					end
				end
			end)
		end)
		expect.equal(n, 60)
		expect.truthy(ran >= 20, `running reads in the grid: {ran}`)
	end)

	test(
		"R-093: planQuality at a plan's own contact = that plan's attackQuality (the planner's pick, both kinds)",
		function()
			local n, low = 0, 0
			for _, running in { false, true } do
				for _, hx in { -14, -10, -7, -5 } do
					for _, z in { -8, 0, 8 } do
						for _, netX in { 2, 3, 4, 6, 8 } do
							local traj = setTo(netX, z)
							local b = hitter(Vector3.new(hx, STAND, z), 100)
							local p = BotBrain.planAttack(b, traj, 0, 3, FACING, running, false)
							if p then
								local q = BotBrain.planQuality(
									b,
									Trajectory.positionAt(traj, p.tc),
									p.tc,
									0,
									FACING,
									running
								)
								expect.equal(
									q,
									BotBrain.attackQuality(p),
									`running {running} hx {hx} z {z} netX {netX}`
								)
								n += 1
								if (q :: number) < 0.9 then
									low += 1
								end
							end
						end
					end
				end
			end
			expect.equal(n, 120)
			-- the planner often needs the high charge's early (weak) contact to get there in time: the read must see that
			expect.truthy(low >= 30, `plans below quality 0.9: {low}`)
		end
	)
	-- R-109: the hitter's run / stand kind vs the read's, over the hitter's hidden tc-grid offset (16 per step), on 125
	-- sets x 2 hitter placements. Returns plans, kind mismatches, running plans, the sets whose hitter kind changes with
	-- the offset, and plans / mismatches by the plan's jump charge (0 / 0.5 / 1).
	-- `now` (default 0): the decision time for the read and the plans (T-244 batch report: the live-box twin decides
	-- 0.2 s into the set, where half-charge plans exist again)
	local function kindGrid(
		now: number?
	): (number, number, number, number, { [number]: { n: number, mis: number } })
		local t0 = now or 0
		local n, mis, ran, varies = 0, 0, 0, 0
		local byCharge: { [number]: { n: number, mis: number } } = {}
		for _, zf in { 0.7, 1 } do
			for _, hx in { -16, -12, -10, -8, -6 } do
				for _, z in { -20, -8, 0, 8, 20 } do
					for _, netX in { 2, 3, 4, 6, 8 } do
						local traj = setTo(netX, z)
						local b = hitter(Vector3.new(hx, STAND, z * zf), 100)
						local kind = select(4, BotBrain.readContact(traj, b, t0, 3, FACING))
						local seen: { [boolean]: boolean } = {}
						for k = 0, 15 do
							local offset = k / 16 * BotBrain.ATTACK_STEP
							local plan = BotBrain.planAttackChoice(b, traj, t0, 3, FACING, offset)
							if plan then
								n += 1
								seen[plan.running] = true
								local row = byCharge[plan.charge] or { n = 0, mis = 0 }
								byCharge[plan.charge] = row
								row.n += 1
								if plan.running then
									ran += 1
								end
								if kind ~= (if plan.running then "run" else "stand") then
									mis += 1
									row.mis += 1
								end
							end
						end
						if seen[true] and seen[false] then
							varies += 1
						end
					end
				end
			end
		end
		return n, mis, ran, varies, byCharge
	end

	-- R-184 item 1: on the one ball (T-155) at the default scale and at the two scales where a full-spike run's contact
	-- window fits between two offset-grid points (TimeScale 0.9: 40, 1: 22 mismatches before the fix).
	local function gridRow(
		now: number?
	): (number, number, number, number, { [number]: { n: number, mis: number } })
		local n, mis, ran, varies, byCharge = kindGrid(now)
		for _, scale in { 0.9, 1 } do
			Tune.withOverrides({ ["Ball.TimeScale"] = scale }, function()
				local ns, miss, _, variess = kindGrid(now)
				expect.equal(ns, 4000, `TimeScale {scale}: every (set, offset) has a plan`)
				expect.equal(miss, 0, `TimeScale {scale}: kind mismatches {miss} / {ns}`)
				expect.equal(
					variess,
					0,
					`TimeScale {scale}: the hitter's kind never moves with its hidden offset`
				)
			end)
		end
		return n, mis, ran, varies, byCharge
	end

	local R109_ROW =
		"R-109: the read's run / stand = the hitter's at every plan offset (16 offsets, plan charge 0.5 / 1)"
	-- `controlTiming`: Bot.ReadTiming for the RunKindVisible 0 control half (nil = the default)
	local function r109Row(now: number?, controlTiming: number?)
		local n, mis, ran, varies, byCharge = gridRow(now)
		expect.equal(n, 4000, "every (set, offset) has a plan")
		expect.equal(mis, 0, `kind mismatches {mis} / {n}`)
		for _, charge in { 0.5, 1 } do
			local row = byCharge[charge] or { n = 0, mis = 0 }
			expect.truthy(row.n >= 200, `charge {charge}: {row.n} plans`)
			expect.equal(row.mis, 0, `charge {charge}: mismatches`)
		end
		expect.equal(varies, 0, "the hitter's kind never moves with its hidden offset")
		-- both kinds present (R-184 item 1: the one ball runs more, 3232 of 4000 at 0.85; the old ball ran 1000-3000)
		expect.truthy(ran >= 1000 and ran <= n - 500, `both kinds in the grid: {ran} running of {n}`)
		-- the same grid with RunKindVisible 0 (the kind at the hidden offset, R-093's read): the row's control
		Tune.withOverrides({
			["Bot.RunKindVisible"] = 0,
			["Bot.ReadTiming"] = controlTiming or Tune.get("Bot.ReadTiming"),
		}, function()
			local n0, mis0, _, varies0 = kindGrid(now)
			expect.equal(n0, n)
			-- R-184 item 1: the one ball at 0.85 moves fewer kinds with the offset (26 sets, 836 mismatches); the old
			-- bound holds at TimeScale 1, where this row used to be pinned (90 sets, 800 mismatches)
			expect.truthy(varies0 >= 20, `RunKindVisible 0: kind moves with the offset in {varies0} sets`)
			expect.truthy(mis0 >= 400, `RunKindVisible 0: kind mismatches {mis0} / {n0}`)
			Tune.withOverrides({ ["Ball.TimeScale"] = 1 }, function()
				local _, mis1, _, varies1 = kindGrid(now)
				expect.truthy(varies1 >= 60, `TimeScale 1, RunKindVisible 0: kind moves in {varies1} sets`)
				expect.truthy(mis1 >= 400, `TimeScale 1, RunKindVisible 0: kind mismatches {mis1}`)
			end)
		end)
	end
	test(R109_ROW, function()
		r109Row()
	end, { slow = true })
	-- T-244 batch report, slice 4: the row above keeps its HitPre244 pin. Unpinned on bfbf7249 (Dec 8) the grid at
	-- now 0 still has 4000 plans, 0 mismatches, 0 kind moves, 2304 running, but only 4 half-charge plans (bar 200):
	-- the 0.33 s jump charge (T-246) leaves time for a full charge on almost every set. Decided later into the set the
	-- half charges come back (default scale: now 0.05: 176, 0.1: 388, 0.2: 686, 0.3: 1068). The twin decides at 0.1,
	-- where every scale (0.85 / 0.9 / 1) has 0 mismatches and 0 kind moves. Report only (STATUS-B slice 4): at
	-- TimeScale 1 the read misses the kind from now 0.15 on (192 / 4000 at 0.15 and 0.2, 384 at 0.25, 608 at 0.3); the
	-- default and 0.9 stay at 0. Mutant: the control half (Bot.RunKindVisible 0) is in the body.
	-- T-253 B slice 4 (A-254): the main half runs on the timed read (0 mismatches, 0 kind moves); the control half keeps
	-- the read before A-254 (ReadTiming 0): on the timed read RunKindVisible 0 gives 374 mismatches at the default
	-- scale (bar 400, written for R-093's read), still a control (0 vs 374), so the bar is kept on its own read.
	test(`{R109_ROW} (live box)`, function()
		r109Row(0.1, 0)
	end, { slow = true })

	-- R-184 item 1: the cause row. At TimeScale 1 on the one ball, the outside set 4 studs off the net at z -8 with the
	-- hitter at (-8, -5.6) is a running attack on the canonical grid, but the full-spike run's contacts fit between two
	-- grid points at offset 2 / 16: the running scan at that offset finds nothing. The hitter keeps the visible kind and
	-- takes the canonical running plan (before: the choice at the offset, a standing plan, so the read was wrong).
	-- T-234 re-pin pass: no live scene (pins stay). The row's finder (attackKind "run", then the 16 offsets: every one
	-- runs, its own run or else the canonical one, >= 2 offsets stepped over) on today's Config, netX 2/3/4/5/6/8 x z
	-- -20..20 step 4 x z factor 0.7 / 1 x hitter x -18..-6: at the default scale 1470 running sets, at TimeScale 1 876, and
	-- the running grid steps over no offset in any of them (the same at Bot.DescentSpike 1); the property itself held on
	-- every one. The gap this row guards needs a narrow full-spike running window, which the 0.57 s charge no longer gives.
	test("R-184 item 1: a run kind the offset grid steps over keeps running (the canonical plan)", function()
		Tune.withOverrides({ ["Ball.TimeScale"] = 1 }, function()
			local traj = setTo(4, -8)
			local b = hitter(Vector3.new(-8, STAND, -8 * 0.7), 100)
			local kind, full, canon = BotBrain.attackKind(b, traj, 0, 3, FACING)
			expect.equal(kind, "run", "the canonical grid runs")
			local skipped = 0
			for k = 0, 15 do
				local offset = k / 16 * BotBrain.ATTACK_STEP
				local own = BotBrain.planAttack(
					b,
					traj,
					0,
					3,
					FACING,
					true,
					false,
					nil,
					offset,
					if full then true else nil
				)
				local plan = BotBrain.planAttackChoice(b, traj, 0, 3, FACING, offset) :: BotBrain.AttackPlan
				expect.truthy(plan.running, `offset {k} / 16: the hitter runs`)
				if own then
					expect.equal(plan.tc, own.tc, `offset {k} / 16: the run at the offset`)
				else
					skipped += 1
					expect.equal(
						plan.tc,
						(canon :: BotBrain.AttackPlan).tc,
						`offset {k} / 16: the canonical run`
					)
					expect.equal(
						plan.jumpAt,
						(canon :: BotBrain.AttackPlan).jumpAt,
						`offset {k} / 16: same take-off`
					)
				end
			end
			-- the scene still has the gap (else the row tests nothing): offsets 2, 3 and 10-15 at the time of writing
			expect.truthy(skipped >= 2, `offsets the running grid steps over: {skipped}`)
		end)
	end)

	-- R-184 item 1: a phase that is a start time (whole steps + the offset; apeChoice passes its ape window this way)
	-- never gets a contact before the step it starts on. On the one ball the set 2 off the net at z -20 with the hitter
	-- at (-16, -14) runs on the canonical grid (contact ~1.0 s), and from ~36 steps on no run is left: the fallback scans
	-- the canonical grid from the phase's own step, never from offset 0 (that would hand back the 1.0 s contact).
	test("R-184 item 1: a start-time phase never plans a contact before its start step", function()
		local traj = setTo(2, -20)
		local b = hitter(Vector3.new(-16, STAND, -20 * 0.7), 100)
		local kind, full, canon = BotBrain.attackKind(b, traj, 0, 3, FACING)
		expect.equal(kind, "run", "the canonical grid runs")
		local gridStart = BotLimits.reaction() + 0.2 -- scanAttack's first contact at now 0, phase 0
		local late = 0
		for j = 30, 40 do
			for k = 0, 15, 5 do
				local phase = (j + k / 16) * BotBrain.ATTACK_STEP
				local start = gridStart + j * BotBrain.ATTACK_STEP
				local own = BotBrain.planAttack(
					b,
					traj,
					0,
					3,
					FACING,
					true,
					false,
					nil,
					phase,
					if full then true else nil
				)
				if own == nil and (canon :: BotBrain.AttackPlan).tc < start then
					late += 1
				end
				local plan = BotBrain.planAttackChoice(b, traj, 0, 3, FACING, phase)
				if plan then
					expect.truthy(
						plan.tc >= start - 1e-6,
						`phase {j} + {k} / 16 steps: contact {plan.tc} before its start step {start}`
					)
				end
			end
		end
		-- the scene still reaches the fallback with the canonical run before the start (else the row tests nothing)
		expect.truthy(late >= 10, `phases past the last run: {late}`)
	end)

	test(
		"R-109: the hitter plans attackKind's kind at its own offset (only the contact time follows the offset)",
		function()
			local n, moved = 0, 0
			for _, hx in { -14, -10, -6 } do
				for _, z in { -8, 8 } do
					for _, netX in { 2, 4, 8 } do
						local traj = setTo(netX, z)
						local b = hitter(Vector3.new(hx, STAND, z), 100)
						local kind, full, canon = BotBrain.attackKind(b, traj, 0, 3, FACING)
						expect.truthy(kind and canon, `hx {hx} z {z} netX {netX}: a canonical plan`)
						local c0 = BotBrain.planAttackChoice(b, traj, 0, 3, FACING, 0) :: BotBrain.AttackPlan
						expect.equal(
							c0.tc,
							(canon :: BotBrain.AttackPlan).tc,
							"offset 0 = the canonical plan"
						)
						for k = 1, 15 do
							local offset = k / 16 * BotBrain.ATTACK_STEP
							local plan =
								BotBrain.planAttackChoice(b, traj, 0, 3, FACING, offset) :: BotBrain.AttackPlan
							local want = BotBrain.planAttack(
								b,
								traj,
								0,
								3,
								FACING,
								kind == "run",
								false,
								nil,
								offset,
								if full then true else nil
							) :: BotBrain.AttackPlan
							expect.equal(plan.running, kind == "run", "kind kept")
							expect.equal(plan.tc, want.tc, "the kind's plan at the offset")
							n += 1
							if plan.tc ~= c0.tc then
								moved += 1
							end
						end
					end
				end
			end
			expect.equal(n, 270)
			expect.truthy(moved >= 200, `the contact follows the offset: {moved} / {n}`)
		end
	)

	test("R-109: RunAttack 0 = standing plans and standing reads, whatever RunKindVisible", function()
		withTune("Bot.RunAttack", 0, function()
			for _, vis in { 0, 1 } do
				withTune("Bot.RunKindVisible", vis, function()
					local traj = setTo(4, 8)
					local b = hitter(Vector3.new(-14, STAND, 8), 100)
					local plan =
						BotBrain.planAttackChoice(b, traj, 0, 3, FACING, 1 / 90) :: BotBrain.AttackPlan
					expect.truthy(plan and not plan.running, `vis {vis}: standing plan`)
				end)
			end
		end)
	end)
end
