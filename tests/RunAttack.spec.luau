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

local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local JumpMath = require("../src/shared/JumpMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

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

local function apexOf(charge: number, running: boolean): number
	local vy = BotBrain.launchVy(charge, running)
	return BotBrain.rise(vy, BotBrain.apexTime(vy))
end

return function(test)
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

	test("apex: running 14.8 / 9, standing 13 / 7 (GDD 3.3)", function()
		expect.near(apexOf(1, true), Config.Jump.RunMaxHeight, 0.02, "running full")
		expect.near(apexOf(0, true), Config.Jump.RunMinHeight, 0.02, "running tap")
		expect.near(apexOf(1, false), Config.Jump.MaxHeight, 0.02, "standing full")
		expect.near(apexOf(0, false), Config.Jump.MinHeight, 0.02, "standing tap")
	end)

	test("run-up stamina: sprint x RUNUP + jump + charge + spike; below it the hitter stands", function()
		local st = Config.Stamina
		expect.near(
			BotBrain.runupStamina(1),
			Tune.get("Stamina.SprintCostPerSecond") * BotBrain.RUNUP
				+ st.JumpCost
				+ st.JumpChargeCost
				+ st.SpikeCost,
			1e-9,
			"full charge"
		)
		local traj = setTo(4, -16)
		local pos = Vector3.new(-14, STAND, -16)
		local run = BotBrain.planAttackChoice(hitter(pos, 100), traj, 0, 3, FACING)
		expect.truthy(
			run and run.running and run.airRelease == 0,
			"full stamina: a running plan, released at take-off"
		)
		local low = BotBrain.planAttackChoice(hitter(pos, BotBrain.runupStamina(0) - 0.5), traj, 0, 3, FACING)
		expect.truthy(low and not low.running and low.airRelease == nil, "below the cost: standing")
	end)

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
						local _, total = BotBrain.runCarry(FACING, tau)
						local landing = a.takeoff + FACING * total
						local name = `netX {netX} z {z}`
						expect.truthy(
							a.takeoff.X * SIDE >= BotBrain.NET_CLEAR,
							`{name}: take-off {a.takeoff}`
						)
						expect.truthy(landing.X * SIDE >= BotBrain.NET_CLEAR, `{name}: landing {landing}`)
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
							flew = flew or body.air ~= nil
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
					local _, total = BotBrain.runCarry(FACING, q.tc - q.jumpAt)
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
		function()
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
				run.jumpAt - BotBrain.RUNUP,
				1e-9,
				"a RUNUP sprint before take-off"
			)
			-- no room: a hitter still at the net has to back off for a run-up; its running contact comes later and lower,
			-- so it jumps standing, and once the set is close no running plan fits at all
			local atNet = hitter(Vector3.new(-4, STAND, -16), 100)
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
		end
	)

	test(
		"read (R-077 item 3): a hitter with room is read running in, earlier and closer to its real plan",
		function()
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
		end
	)

	test(
		"RunFullSpike 1 (A-072 probe): a running plan meets the ball only with a full spike charge",
		function()
			local n = 0
			withTune("Bot.RunFullSpike", 1, function()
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
							false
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
			end)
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
end
