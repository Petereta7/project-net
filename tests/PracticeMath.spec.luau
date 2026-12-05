--!strict
-- PracticeMath + BallSim.solveLaunch (T-013, T-016 drag). Real Config (g = 80, net top 10.4 since T-060, ball radius 0.75).
-- Launches fly with their BallFeel gravity + drag (launch.gravity / launch.drag).

local BallSim = require("../src/shared/BallSim")
local FLOOR_Y = BallSim.floorContactY() -- T-141: the ball centre on the floor (= the radius, 0.75 before)
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local PracticeMath = require("../src/shared/PracticeMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local G = 80
local T0 = 1000

local function constant(value: number): () -> number
	return function()
		return value
	end
end

local function trajOf(launch: PracticeMath.Launch): Trajectory.Trajectory
	return Trajectory.new(launch.p0, launch.v0, T0, nil, launch.gravity, launch.drag)
end

local function expectClean(launch: PracticeMath.Launch, label: string)
	local plan = BallSim.plan(trajOf(launch))
	expect.equal(plan.netTime, nil, `{label}: no net hit`)
	expect.equal(plan.faultTime, nil, `{label}: no fault`)
end

return function(test)
	test = require("./BallTime1")(test, {
		"Receive: from the machine, lands within ReceiveSpread of the player at flightTime",
		"Set: lands SetLeadDistance net-side of the player",
		"Block: attack from side B at y 18.8 (T-057), down the player's lane, lands on side A",
	})
	test("solveLaunch: passes through the target at exactly flightTime", function()
		local p0 = Vector3.new(24, 9, 0)
		local target = Vector3.new(-6, FLOOR_Y, 3)
		local v0 = BallSim.solveLaunch(p0, target, 1.2, G)
		local traj = Trajectory.new(p0, v0, T0, nil, G)
		expect.vecNear(Trajectory.positionAt(traj, T0 + 1.2), target, 1e-4, "at t0 + 1.2")
	end)

	test("solveLaunch: default gravity is Config.Ball.Gravity", function()
		local p0, target = Vector3.new(0, 5, 0), Vector3.new(10, 5, 0)
		expect.vecNear(
			BallSim.solveLaunch(p0, target, 0.5),
			BallSim.solveLaunch(p0, target, 0.5, Config.Ball.Gravity)
		)
	end)

	test("isMode", function()
		for _, mode in PracticeMath.Modes do
			expect.truthy(PracticeMath.isMode(mode), mode)
		end
		expect.equal(PracticeMath.isMode("Jump"), false, "unknown string")
		expect.truthy(PracticeMath.isMode("Serve"), "T-048 Serve")
		expect.equal(PracticeMath.hasMachine("Serve"), false, "Serve has no machine")
		expect.equal(PracticeMath.hasMachine("Off"), false, "Off has no machine")
		expect.truthy(PracticeMath.hasMachine("Receive"), "Receive machine")
		expect.equal(PracticeMath.isMode(1), false, "number")
		expect.equal(PracticeMath.isMode(nil), false, "nil")
	end)

	test("Receive: from the machine, lands within ReceiveSpread of the player at flightTime", function()
		local player = Vector3.new(-15, 3, 2)
		for _, r in { 0, 0.25, 0.5, 0.999 } do
			local launch = PracticeMath.launch("Receive", player, constant(r))
			expect.near(launch.p0.X, Config.Practice.MachineNetDistance, 1e-4, "machine x (float32)")
			expect.equal(launch.p0.Y, Config.Practice.MachineHeight, "machine y")
			expect.truthy(math.abs(launch.p0.Z) <= Config.Practice.MachineZRange, "machine z in range")
			local plan = BallSim.plan(trajOf(launch))
			expect.near(plan.landTime - T0, Config.Practice.ReceiveFlightTime, 1e-6, "lands at flightTime")
			expect.vecNear(plan.landPos, launch.target, 1e-4, "lands at the target")
			local flat = Vector3.new(plan.landPos.X - player.X, 0, plan.landPos.Z - player.Z)
			expect.truthy(
				flat.Magnitude <= Config.Practice.ReceiveSpread + 1e-6,
				`within spread ({flat.Magnitude})`
			)
			expectClean(launch, "receive")
		end
	end)

	test("Receive: a player on side B / at the net still gets a ball that clears it", function()
		local launch = PracticeMath.launch("Receive", Vector3.new(5, 3, 0), constant(0.5))
		expect.truthy(
			launch.target.X <= -Config.Practice.ReceiveMinNetDistance + 1e-4,
			"target pushed to side A (float32)"
		)
		expectClean(launch, "receive from side B")
	end)

	test("Set: lands SetLeadDistance net-side of the player", function()
		local player = Vector3.new(-10, 3, -4)
		local launch = PracticeMath.launch("Set", player, constant(0.5))
		local plan = BallSim.plan(trajOf(launch))
		expect.near(plan.landTime - T0, Config.Practice.SetFlightTime, 1e-6, "lands at flightTime")
		expect.vecNear(
			plan.landPos,
			Vector3.new(-10 + Config.Practice.SetLeadDistance, FLOOR_Y, -4),
			1e-4,
			"landing"
		)
		expect.truthy(
			Trajectory.positionAt(trajOf(launch), Trajectory.apexTime(trajOf(launch))).Y > 20,
			"high ball"
		)
		expectClean(launch, "set")
	end)

	test(
		"Spike: apex 3 studs from the net on side A at net top + 0.6 max jump + 3, in the player's lane",
		function()
			local player = Vector3.new(-6, 3, 5)
			local launch = PracticeMath.launch("Spike", player, constant(0.5))
			local traj = trajOf(launch)
			local apexT = Trajectory.apexTime(traj)
			expect.near(apexT - T0, launch.flightTime, 1e-6, "target is the apex")
			local apex = Trajectory.positionAt(traj, apexT)
			expect.near(PracticeMath.spikeApexY(), 10.4 + 14.8 * 0.6 + 3, 1e-9, "apex formula") -- T-060: 22.28
			expect.vecNear(apex, Vector3.new(-3, 22.28, 5), 1e-4, "apex point")
			expect.truthy(launch.p0.X < 0, "set comes from side A")
			expectClean(launch, "spike set")
		end
	)

	test("Block: attack from side B at y 18.8 (T-057), down the player's lane, lands on side A", function()
		local player = Vector3.new(-1.5, 3, -6)
		local launch = PracticeMath.launch("Block", player, constant(0.5))
		expect.vecNear(launch.p0, Vector3.new(2, 18.8, -6), 1e-9, "spiker point")
		local plan = BallSim.plan(trajOf(launch))
		expect.vecNear(
			plan.landPos,
			Vector3.new(-16.3, FLOOR_Y, -6),
			1e-4,
			"landing pushed to BlockMinNetDistance"
		)
		expect.equal(Court.sideOf(plan.landPos), "A", "side A")
		local distance = (Vector3.new(-16.3, FLOOR_Y, -6) - launch.p0).Magnitude
		expect.near(
			launch.flightTime,
			distance / Config.Practice.BlockSpeed,
			1e-9,
			"flight time from BlockSpeed"
		)
		expect.truthy(launch.v0.Y < 0, "aimed down")
		expectClean(launch, "block")
	end)

	test("every mode clears the net and the antennas anywhere on side A", function()
		local checked = 0
		for _, mode in { "Receive", "Set", "Spike", "Block" } :: { PracticeMath.Mode } do
			for x = -44, -0.5, 2.5 do -- T-040: whole side A of the 90 x 45 court
				for z = -22.5, 22.5, 4.5 do
					for _, r in { 0, 0.5, 0.999 } do
						local launch = PracticeMath.launch(mode, Vector3.new(x, 3, z), constant(r))
						expectClean(launch, `{mode} at ({x}, {z}) r={r}`)
						checked += 1
					end
				end
			end
		end
		expect.truthy(checked > 1000, "swept many cases")
	end)

	test("each mode flies with the ball feel of the touch it imitates (T-016)", function()
		local expected = { Receive = "Serve", Set = "Receive", Spike = "Set", Block = "Spike" }
		for mode, kind in expected do
			local launch =
				PracticeMath.launch(mode :: PracticeMath.Mode, Vector3.new(-12, 3, 0), constant(0.5))
			local g, k = BallSim.feelFor(kind :: any)
			expect.equal(launch.kind, kind, `{mode} kind`)
			expect.equal(launch.gravity, g, `{mode} gravity`)
			expect.equal(launch.drag, k, `{mode} drag`)
			expect.vecNear(
				Trajectory.positionAt(trajOf(launch), T0 + launch.flightTime),
				launch.target,
				1e-4,
				`{mode} passes through the target`
			)
		end
	end)

	test("launch rejects Off", function()
		expect.throws(function()
			PracticeMath.launch("Off", Vector3.zero, constant(0))
		end, "Off")
	end)

	test("T-082: key 4 cycles Off -> Dummies -> Bots1 -> Bots3 -> Bots6 -> Off", function()
		local m: PracticeMath.Opponents = "Off"
		local seen = {}
		for _ = 1, 5 do
			m = PracticeMath.nextOpponents(m)
			table.insert(seen, m)
		end
		expect.equal(table.concat(seen, ","), "Dummies,Bots1,Bots3,Bots6,Off")
		expect.equal(PracticeMath.botCount("Off"), 0)
		expect.equal(PracticeMath.botCount("Dummies"), 0)
		expect.equal(PracticeMath.botCount("Bots1"), 1)
		expect.equal(PracticeMath.botCount("Bots3"), 3)
		expect.equal(PracticeMath.botCount("Bots6"), 6)
		expect.truthy(PracticeMath.isOpponents("Bots3"))
		expect.truthy(not PracticeMath.isOpponents("Bots4"))
		expect.truthy(not PracticeMath.isOpponents(3))
	end)

	test("R-052: label text from the server's mode + opponents", function()
		local rows: { { any } } = {
			{ "Off", "Off", "Practice: Off" },
			{ "Receive", "Off", "Practice: Receive" },
			{ "Serve", "Off", "Practice: Serve: HINT" },
			{ "Off", "Dummies", "Practice: Off + dummies" },
			{ "Spike", "Dummies", "Practice: Spike + dummies" },
			{ "Off", "Bots1", "Practice: Off vs 1 bot" },
			{ "Off", "Bots3", "Practice: Off vs 3 bots" },
			{ "Off", "Bots6", "Practice: Off vs 6 bots" },
		}
		for _, r in rows do
			expect.equal(PracticeMath.label(r[1], r[2], "HINT"), r[3], `{r[1]} / {r[2]}`)
		end
	end)

	test("R-056: label with a friend on team A", function()
		expect.equal(PracticeMath.label("Off", "Bots6", "HINT", 2), "Practice: Off: you + friend vs 6 bots")
		expect.equal(
			PracticeMath.label("Off", "Bots3", "HINT", 3),
			"Practice: Off: you + 2 friends vs 3 bots"
		)
		expect.equal(PracticeMath.label("Off", "Bots6", "HINT", 1), "Practice: Off vs 6 bots")
		expect.equal(PracticeMath.label("Off", "Bots6", "HINT", 0), "Practice: Off vs 6 bots") -- spectate
		expect.equal(PracticeMath.label("Off", "Dummies", "HINT", 2), "Practice: Off + dummies")
	end)

	test("R-056: lineup(nHumans, n): human slots + bot teammates", function()
		local rows: { { any } } = {
			{ 1, 6, { 2 }, 5 },
			{ 2, 6, { 2, 3 }, 4 },
			{ 2, 1, { 1, 2 }, 0 }, -- 2 v 1 is allowed (practice)
			{ 0, 6, {}, 6 }, -- spectate
			{ 1, 1, { 1 }, 0 },
			{ 1, 3, { 2 }, 2 },
			{ 3, 3, { 2, 3, 1 }, 0 }, -- the setter slot goes last
			{ 4, 3, { 2, 3, 1, 4 }, 0 },
		}
		for _, r in rows do
			local l = PracticeMath.lineup(r[1], r[2])
			local label = `lineup({r[1]}, {r[2]})`
			expect.equal(#l.humans, #r[3], label .. " count")
			for i, s in r[3] do
				expect.equal(l.humans[i], s, `{label} human {i}`)
			end
			expect.equal(l.mates, r[4], label .. " mates")
		end
	end)

	test("R-056: nextHumanSlot fills a freed slot, keeps the others", function()
		-- player in slot 2 stays; the one in slot 3 left -> the next joiner takes 3
		expect.equal(PracticeMath.nextHumanSlot(6, { [2] = true }), 3)
		-- slot 2 freed while 3 is taken -> 2
		expect.equal(PracticeMath.nextHumanSlot(6, { [3] = true }), 2)
		expect.equal(PracticeMath.nextHumanSlot(1, { [1] = true }), 2)
	end)

	test("R-052: attribute values parse; nextOpponents from every value", function()
		expect.equal(PracticeMath.asMode("Set"), "Set")
		expect.equal(PracticeMath.asMode(nil), "Off")
		expect.equal(PracticeMath.asMode("Bots3"), "Off")
		expect.equal(PracticeMath.asMode(4), "Off")
		expect.equal(PracticeMath.asOpponents("Bots6"), "Bots6")
		expect.equal(PracticeMath.asOpponents(nil), "Off")
		expect.equal(PracticeMath.asOpponents("Receive"), "Off")
		local nexts = { Off = "Dummies", Dummies = "Bots1", Bots1 = "Bots3", Bots3 = "Bots6", Bots6 = "Off" }
		for from, to in nexts do
			expect.equal(PracticeMath.nextOpponents(PracticeMath.asOpponents(from)), to, from)
		end
		-- an unknown attribute value starts the cycle like Off
		expect.equal(PracticeMath.nextOpponents(PracticeMath.asOpponents("garbage")), "Dummies")
	end)

	-- Mutation sweep (STANDBY, Coder C, Dec 5): 72 hand-written mutants of src/shared/PracticeMath.luau run against
	-- PracticeMath / AutoPositions / OwnerMenu / TimeScale specs. 50 killed before the rows below; they kill 13 more -> 63 killed.
	-- Equivalent (9): isMode / isOpponents without the type() check (table.find of a non-string finds nothing);
	-- nextOpponents without the % wrap (Opponents[6] is nil -> "Off" is the same step); label `friends > 1` as `>= 1` / `> 0`
	-- (friends == 1 is caught first, humans is a count); nextHumanSlot `n >= 2` as `n >= 1` (the 2..1 loop is empty);
	-- `n >= 1 and not taken[1]` as `n >= 0` and the overflow start `max(n, 1) + 1` as `n + 1` (differ only at n = 0;
	-- AutoPositions passes the Bots N team size, 1 / 3 / 6, and lineup has no src caller); Block's
	-- floorTarget(playerPos.X, playerPos.Z, ...) instead of laneZ (floorTarget clamps the same Z).

	test(
		"mutation: every lane / target Z is clamped to the crossing space, a Z inside it is kept exactly",
		function()
			local half = BallSim.crossingHalfWidth()
			for _, sign in { 1, -1 } do
				local outside = Vector3.new(-12, 3, sign * (half + 5))
				local edge = sign * half
				local receive = PracticeMath.launch("Receive", outside, constant(0)) -- angle 0, radius 0
				expect.near(receive.target.Z, edge, 1e-4, `receive target z ({sign})`)
				local set = PracticeMath.launch("Set", outside, constant(0.5))
				expect.near(set.target.Z, edge, 1e-4, `set target z ({sign})`)
				local spike = PracticeMath.launch("Spike", outside, constant(0.5))
				expect.near(spike.p0.Z, edge, 1e-4, `spike setter z ({sign})`)
				expect.near(spike.target.Z, edge, 1e-4, `spike apex z ({sign})`)
				local block = PracticeMath.launch("Block", outside, constant(0.5))
				expect.near(block.p0.Z, edge, 1e-4, `block spiker z ({sign})`)
				expect.near(block.target.Z, edge, 1e-4, `block target z ({sign})`)
				-- 1 stud inside the edge: no clamp (a half-width clamp would move it)
				local inside = Vector3.new(-12, 3, sign * (half - 1))
				expect.near(
					PracticeMath.launch("Set", inside, constant(0.5)).target.Z,
					sign * (half - 1),
					1e-4,
					`set inside ({sign})`
				)
				expect.near(
					PracticeMath.launch("Spike", inside, constant(0.5)).p0.Z,
					sign * (half - 1),
					1e-4,
					`spike inside ({sign})`
				)
			end
		end
	)

	test("mutation: the machine's Z spans -MachineZRange .. +MachineZRange", function()
		local range = Config.Practice.MachineZRange
		local player = Vector3.new(-15, 3, 0)
		expect.near(PracticeMath.launch("Receive", player, constant(0)).p0.Z, -range, 1e-4, "rand 0")
		expect.near(PracticeMath.launch("Set", player, constant(0.75)).p0.Z, range / 2, 1e-4, "rand 0.75")
		expect.near(PracticeMath.launch("Set", player, constant(0.5)).p0.Z, 0, 1e-4, "rand 0.5")
	end)

	test(
		"mutation: the receive target is uniform over the disc (angle rand x 2 pi, radius sqrt(rand) x spread)",
		function()
			-- rand 0.25: angle pi / 2, radius 0.5 x ReceiveSpread, straight +Z of the player
			local player = Vector3.new(-15, 3, 2)
			local launch = PracticeMath.launch("Receive", player, constant(0.25))
			expect.vecNear(
				launch.target,
				Vector3.new(-15, FLOOR_Y, 2 + 0.5 * Config.Practice.ReceiveSpread),
				1e-4,
				"rand 0.25"
			)
		end
	)

	test("mutation: Block's flight time uses the scaled ball speed (BlockSpeed x TimeScale)", function()
		Tune.withOverrides({ ["Ball.TimeScale"] = 0.5 }, function()
			local launch = PracticeMath.launch("Block", Vector3.new(-1.5, 3, -6), constant(0.5))
			local distance = (launch.target - launch.p0).Magnitude
			expect.near(
				launch.flightTime,
				distance / (Config.Practice.BlockSpeed * 0.5),
				1e-9,
				"TimeScale 0.5"
			)
		end)
	end)

	test("mutation: an unknown opponents value starts the key-4 cycle like Off", function()
		expect.equal(PracticeMath.nextOpponents("garbage" :: any), "Dummies")
	end)

	test(
		"mutation: nextHumanSlot on a team of 2 keeps the setter slot for last; overflow skips taken slots",
		function()
			expect.equal(PracticeMath.nextHumanSlot(2, {}), 2, "n 2: slot 2 first")
			local two = PracticeMath.lineup(2, 2)
			expect.equal(two.humans[1], 2, "lineup(2, 2) first")
			expect.equal(two.humans[2], 1, "lineup(2, 2) second")
			expect.equal(
				PracticeMath.nextHumanSlot(1, { [1] = true, [2] = true }),
				3,
				"past a taken overflow slot"
			)
			local three = PracticeMath.lineup(3, 1)
			expect.equal(table.concat(three.humans, ","), "1,2,3", "lineup(3, 1)")
		end
	)
end
