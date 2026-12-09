--!strict
-- T-096 part 1b (GDD 3.5, human 8:12 PM correction): a charged set leaves along the full camera look (pitch included; R
-- mirrors the horizontal part, keeps the elevation) at lerp(Set.MinSpeed, Set.MaxSpeed, charge) x power. No apex /
-- pitch tables, no tempo categories, no snapping. Tempo = timing (human 8:20 PM): TouchMath.setLaunchFor solves the
-- look + charge that reach a spot at a flight time (bots, part 3). Sets in every body state, diving included (8:24 PM).
-- Real Config (T-155 one ball): Set feel g = Ball.Gravity 80, drag Ball.Drag 0.2; MinSpeed 33.4 (was 20 / 56 on g 65.6, drag 0.12).
-- T-225 (human 9:13 AM Dec 6): the launch is the look lifted by Set.Lift (fading out by Set.LiftFade) at a full speed from
-- Set.MaxSpeedLevel (level) to Set.MaxSpeed (>= LiftFade); the rows here read those through Config / TouchMath, the fit
-- itself is tests/SetLift.spec.

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local DiveMath = require("../src/shared/DiveMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local T0 = 1000
local CONTACT = Vector3.new(-8, 9, 0)
-- Lune's Vector3 is float32 (~4e-6 at 40 studs): rows measured from positions use this; same-input rows stay at 1e-6.
local POS_EPS = 1e-4

-- A live ball that is at `contact` at T0 + 0.5 (dropping in from above, Receive feel).
local function oldAt(contact: Vector3): Trajectory.Trajectory
	local g, k = BallSim.feelFor("Receive")
	local start = contact + Vector3.new(-3, 6, 0)
	return Trajectory.new(start, BallSim.solveLaunch(start, contact, 0.5, g, k), T0, nil, g, k)
end

local function aimAt(pitchDeg: number, yawDeg: number?): Vector3
	local p, y = math.rad(pitchDeg), math.rad(yawDeg or 0)
	return Vector3.new(math.cos(p) * math.cos(y), math.sin(p), math.cos(p) * math.sin(y))
end

local function setFrom(
	contact: Vector3,
	aim: Vector3,
	charge: number?,
	back: boolean?,
	power: number?
): Trajectory.Trajectory
	return TouchMath.buildSet(oldAt(contact), T0 + 0.5, Vector3.xAxis, aim, back == true, power or 1, charge)
end

-- (apex above the contact, horizontal distance when back at the contact height, flight time) of a rising set.
local function measure(traj: Trajectory.Trajectory): (number, number, number)
	local flight = TouchMath.setFlightTime(traj) :: number
	local top = Trajectory.positionAt(traj, Trajectory.apexTime(traj))
	local finish = Trajectory.positionAt(traj, traj.t0 + flight)
	local flat = Vector3.new(finish.X - traj.p0.X, 0, finish.Z - traj.p0.Z)
	return top.Y - traj.p0.Y, flat.Magnitude, flight
end

local LOOKS: { { any } } = {
	{ "level +X", Vector3.xAxis },
	{ "straight up", Vector3.yAxis },
	{ "straight down", -Vector3.yAxis },
	{ "below horizontal", aimAt(-25, 40) },
	{ "up and out", aimAt(45, -30) },
	{ "steep", aimAt(80, 135) },
	{ "unnormalised (3, 4, 0)", Vector3.new(3, 4, 0) },
}

return function(test)
	test = require("./BallTime1")(test, {
		"velocity = unit look x setSpeed(charge) x power exactly, any look (up / down / below horizontal)",
		"sets in every body state: no state gate; standing, running, airborne and diving roots all set",
		"legacy set (charge nil) unchanged: Set.TravelTime path",
		"live tuning: MinSpeed / MaxSpeed are read at use time",
	})
	test("setSpeed: lerp(MinSpeed, MaxSpeed, charge), a tap = MinSpeed, clamped, monotone", function()
		local lo, hi, level = Config.Set.MinSpeed, Config.Set.MaxSpeed, Config.Set.MaxSpeedLevel
		expect.near(TouchMath.setSpeed(0), 33.4, 1e-12, "tap (T-155 MinSpeed 33.4)")
		expect.near(TouchMath.setSpeed(0.5), (lo + hi) / 2, 1e-12, "half")
		expect.near(
			TouchMath.setSpeed(1),
			hi,
			1e-12,
			"full (T-225: no pitch = a look >= LiftFade = MaxSpeed)"
		)
		expect.near(TouchMath.setSpeed(1, 0), level, 1e-12, "full, level look (T-225 MaxSpeedLevel)")
		expect.near(TouchMath.setSpeed(0, 0), 33.4, 1e-12, "tap, level look: MinSpeed")
		expect.near(TouchMath.setSpeed(-2), 33.4, 1e-12, "clamped low")
		expect.near(TouchMath.setSpeed(7), hi, 1e-12, "clamped high")
		local last = -math.huge
		for i = 0, 20 do
			local s = TouchMath.setSpeed(i / 20)
			expect.truthy(s > last, `monotone at {i / 20}`)
			last = s
		end
		expect.near(TouchMath.setCharge(0), 0, 1e-12, "no hold = charge 0 (a tap is charge 0, no minimum)")
		expect.near(TouchMath.setCharge(0.225), 0.5, 1e-12, "half of 0.45 s (T-263)")
	end)

	test(
		"velocity = unit look x setSpeed(charge) x power exactly, any look (up / down / below horizontal)",
		function()
			for _, row in LOOKS do
				local name, look = row[1] :: string, row[2] :: Vector3
				for _, charge in { 0, 0.3, 1 } do
					for _, power in { 1, 0.7 } do
						local traj = setFrom(CONTACT, look, charge, false, power)
						-- T-225: the lifted launch direction at the look pitch's full speed
						local want = TouchMath.setLaunchDirection(look, Vector3.xAxis, false)
							* (TouchMath.setSpeed(charge, TouchMath.pitchDegrees(look)) * power)
						expect.vecNear(traj.v0, want, 1e-5, `{name} charge {charge} power {power}`)
						expect.vecNear(traj.p0, CONTACT, 1e-5, `{name}: contact`)
					end
				end
			end
			-- a look below horizontal goes down: no flight back to the contact height (T-242 refit: Set.Lift 28.06 lifts a
			-- -25° look to +3°, so the look is -40: launched at -11.9°)
			local down = setFrom(CONTACT, aimAt(-40), 0.5)
			expect.truthy(down.v0.Y < 0, "below horizontal: launched downward")
			expect.equal(TouchMath.setFlightTime(down), nil)
			-- a zero look falls back to the facing (horizontal)
			local zero = setFrom(CONTACT, Vector3.zero, 1)
			-- T-225: a level look: lifted by Set.Lift at MaxSpeedLevel
			local lift = math.rad(Config.Set.Lift)
			expect.vecNear(
				zero.v0,
				Vector3.new(math.cos(lift), math.sin(lift), 0) * Config.Set.MaxSpeedLevel,
				1e-4,
				"zero look -> facing"
			)
		end
	)

	test("R mirrors the horizontal part only (elevation kept)", function()
		for _, row in LOOKS do
			local name, look = row[1] :: string, row[2] :: Vector3
			local f = setFrom(CONTACT, look, 0.6, false)
			local b = setFrom(CONTACT, look, 0.6, true)
			expect.vecNear(b.v0, Vector3.new(-f.v0.X, f.v0.Y, -f.v0.Z), 1e-5, name)
		end
	end)

	test(
		"the tap (T-155, GDD 3.1b; was the human's '1' at 2-4 studs): look straight up + tap -> rises 6.6 studs (1.3 bodies), comes down at the setter",
		function()
			local apex, dist, flight = measure(setFrom(CONTACT, Vector3.yAxis, 0))
			print(
				string.format(
					"    [fit] tap straight up: apex %.2f studs, back at the hands after %.3f s",
					apex,
					flight
				)
			)
			expect.near(apex, 6.6, 0.1, "tap rise 6.6 +- 0.1 (the tap-set clip)")
			expect.truthy(dist <= 1.5, `lands {dist} studs from the setter`)
			-- a near-vertical tap (85° up, toward the hitter) still rises ~ as high and comes down near the setter (2.2
			-- studs out: the faster tap carries farther than the old 3-stud one, which stayed within 1.5)
			local a2, d2 = measure(setFrom(CONTACT, aimAt(85, 30), 0))
			expect.truthy(a2 >= 6 and a2 <= 6.7 and d2 <= 2.5, `85° tap: apex {a2}, {d2} studs`)
			-- straight up + full charge: a very high ball over the setter
			local a3, d3, f3 = measure(setFrom(CONTACT, Vector3.yAxis, 1))
			print(string.format("    [fit] straight up full charge: apex %.2f studs, %.3f s", a3, f3))
			expect.truthy(a3 > 12, `full charge straight up apex {a3} > 12`)
			expect.truthy(d3 <= 1e-3, "over the setter")
		end
	)

	test(
		"the long set (T-242, was T-225's 91.6 / T-155's 43.7 studs): full charge at a 45° look leaves LiftMid off the look at Set.MaxSpeedMid and comes back to the contact height ~ 90.4 studs out",
		function()
			local _, dist, flight = measure(setFrom(CONTACT, aimAt(45, 0), 1))
			print(
				string.format(
					"    [fit] full charge 45°: %.2f studs (43.6 at MaxSpeed 56 on the old Set feel) in %.3f s",
					dist,
					flight
				)
			)
			-- T-225 (human 9:00 AM Dec 6: "a full power 45 degree set should land directly back middle from baseline";
			-- was Q-066 (c)'s ~44 studs). T-242 (exact 2.07 s): the 45° knot launches LiftMid (-3.07°) off the look at
			-- Set.MaxSpeedMid (tests/SetLift.spec fits both)
			local traj = setFrom(CONTACT, aimAt(45, 0), 1)
			expect.vecNear(
				traj.v0.Unit,
				aimAt(45 + Config.Set.LiftMid, 0),
				1e-6,
				"45°: LiftMid off the look"
			)
			expect.near(
				traj.v0.Magnitude,
				BallSim.ballSpeed(Config.Set.MaxSpeedMid),
				1e-4,
				"45°: Set.MaxSpeedMid (ball time)"
			)
			expect.near(dist, 90.4, 0.5, "45° full charge ~ 90.4 studs back at the contact height")
			-- teeth: MaxSpeed 56 on the one-ball feel (g 80, drag 0.2) comes back down at 34.6, well short
			Tune.withOverrides(
				{ ["Set.MaxSpeed"] = 56, ["Set.MaxSpeedMid"] = 56, ["Set.LiftMid"] = 0 },
				function()
					local _, old = measure(setFrom(CONTACT, aimAt(45, 0), 1))
					expect.near(old, 34.6, 0.5, "MaxSpeed 56 on one ball: 34.6 studs")
				end
			)
		end
	)

	test("speed monotone in charge: the same look goes further / higher with more charge", function()
		for _, pitch in { 10, 30, 45, 60, 89 } do
			local lastApex, lastDist = -1, -1
			for i = 0, 10 do
				local apex, dist = measure(setFrom(CONTACT, aimAt(pitch), i / 10))
				expect.truthy(apex > lastApex, `pitch {pitch} charge {i / 10}: apex grows`)
				expect.truthy(dist >= lastDist, `pitch {pitch} charge {i / 10}: distance grows`)
				lastApex, lastDist = apex, dist
			end
		end
	end)

	test(
		"no target snapping: two looks 10° apart give two different landing points, each along its own look",
		function()
			for _, pitch in { 20, 45, 70 } do
				for _, charge in { 0.3, 0.8 } do
					local a = setFrom(CONTACT, aimAt(pitch, 0), charge)
					local b = setFrom(CONTACT, aimAt(pitch, 10), charge)
					local c = setFrom(CONTACT, aimAt(pitch + 10, 0), charge)
					local _, pa = Trajectory.landing(a, BallSim.floorContactY())
					local _, pb = Trajectory.landing(b, BallSim.floorContactY())
					local _, pc = Trajectory.landing(c, BallSim.floorContactY())
					local where = `pitch {pitch} charge {charge}`
					expect.truthy((pa - pb).Magnitude > 0.5, `{where}: yaw +10° lands elsewhere`)
					expect.truthy((pa - pc).Magnitude > 0.5, `{where}: pitch +10° lands elsewhere`)
					local bearing = math.deg(math.atan2(pb.Z - CONTACT.Z, pb.X - CONTACT.X))
					expect.near(bearing, 10, 1e-3, `{where}: lands along the 10° look`)
				end
			end
		end
	)

	test("client prediction = server to 1e-6 (raw payload charge vs the parsed, clamped one)", function()
		for _, raw in { 0, 0.3, 1, 1.7, -0.3, 1e300 } do
			local ok, parsed = TouchMath.parseSetCharge(raw)
			expect.truthy(ok, `{raw}: parsed`)
			for _, pitch in { -60, -10, 0, 25, 70, 90 } do
				local aim = aimAt(pitch, 20)
				local client = setFrom(CONTACT, aim, raw, false, 0.85)
				local server = setFrom(CONTACT, aim, parsed, false, 0.85)
				for i = 0, 20 do
					local at = T0 + 0.5 + i * 0.08
					expect.vecNear(
						Trajectory.positionAt(client, at),
						Trajectory.positionAt(server, at),
						1e-6,
						`charge {raw} pitch {pitch} at +{i * 0.08}`
					)
				end
			end
		end
	end)

	test("malformed setCharge: NaN / inf / non-number dropped, nil = legacy, finite clamped", function()
		for _, bad in { 0 / 0, math.huge, -math.huge, "1", true, {} } :: { any } do
			local ok, value = TouchMath.parseSetCharge(bad)
			expect.equal(ok, false, `{tostring(bad)} dropped`)
			expect.equal(value, nil)
		end
		local okNil, valueNil = TouchMath.parseSetCharge(nil)
		expect.truthy(okNil and valueNil == nil, "nil = legacy")
		local _, clamped = TouchMath.parseSetCharge(4)
		expect.equal(clamped, 1)
	end)

	test(
		"jump set: an airborne contact with the same inputs = the same velocity, the path shifted up",
		function()
			local high = CONTACT + Vector3.new(0, 7.5, 0)
			for _, pitch in { -45, 0, 45, 90 } do
				for _, charge in { 0, 0.6, 1 } do
					local ground = setFrom(CONTACT, aimAt(pitch), charge)
					local air = setFrom(high, aimAt(pitch), charge)
					expect.vecNear(air.v0, ground.v0, 1e-9, `pitch {pitch} charge {charge}: same launch`)
					for i = 0, 15 do
						local at = T0 + 0.5 + i * 0.1
						expect.vecNear(
							Trajectory.positionAt(air, at) - Trajectory.positionAt(ground, at),
							high - CONTACT,
							POS_EPS,
							`pitch {pitch} charge {charge} at +{i * 0.1}`
						)
					end
				end
			end
		end
	)

	test(
		"sets in every body state: no state gate; standing, running, airborne and diving roots all set",
		function()
			local function hitAt(root: CFrame): boolean
				-- the ball falls through the box centre (TouchMath.setBox)
				local centre = TouchMath.setBox(root, 1).Position
				return TouchMath.setSweepHit(
					centre + Vector3.new(0, 1, 0),
					centre - Vector3.new(0, 1, 0),
					root,
					1,
					Config.Net.HitTolerance
				)
			end
			local states: { { any } } = {
				{ "standing", CFrame.new(-8, 3, 0) },
				{
					"running (any heading; no speed / state input)",
					CFrame.new(-8, 3, 0) * CFrame.Angles(0, 0.7, 0),
				},
				{ "airborne (jump set)", CFrame.new(-8, 10, 0) },
				{
					"diving (lunge root tilted 70° forward, low)",
					CFrame.new(-8, 1.6, 0) * CFrame.Angles(-math.rad(70), 0, 0),
				},
			}
			for _, row in states do
				expect.truthy(hitAt(row[2] :: CFrame), `{row[1]}: set box hit`)
			end
			-- the diving set = a Set inside the hit window of an unused dive; it is the player's look x charge set, not the pop
			local diveAt = T0
			local window = Tune.get("Dive.Duration") + Tune.get("Dive.HitWindowAfter")
			expect.equal(DiveMath.divingSet(T0 - 0.01, diveAt, false), false, "before the dive")
			expect.equal(DiveMath.divingSet(T0 + 0.1, diveAt, false), true, "inside the window")
			expect.equal(DiveMath.divingSet(T0 + window, diveAt, false), true, "window end")
			expect.equal(DiveMath.divingSet(T0 + window + 0.01, diveAt, false), false, "after the window")
			expect.equal(DiveMath.divingSet(T0 + 0.1, diveAt, true), false, "dive already touched")
			expect.equal(DiveMath.divingSet(T0 + 0.1, nil, false), false, "no dive")
			local diving = setFrom(Vector3.new(-8, 2.5, 0), aimAt(60, 0), 0.4)
			expect.vecNear(
				diving.v0,
				aimAt(TouchMath.setLaunchPitch(60), 0) * TouchMath.setSpeed(0.4, 60), -- T-242: the 60° look's lift / speed
				1e-5,
				"diving set = look x charge"
			)
		end
	)

	test(
		"setLaunchFor round trip: the solved look + charge through buildSet pass the target at the flight time",
		function()
			local solved, tried = 0, 0
			for _, tempo in { "Set.TempoQuick", "Set.TempoMedium", "Set.TempoHigh" } do
				local flight = Tune.get(tempo)
				for _, dist in { 2, 6, 12, 20, 30 } do
					for _, rise in { -1, 2, 5 } do
						for _, yaw in { 0, 35, 160 } do
							tried += 1
							local y = math.rad(yaw)
							local target = CONTACT + Vector3.new(math.cos(y) * dist, rise, math.sin(y) * dist)
							local look, charge = TouchMath.setLaunchFor(CONTACT, target, flight)
							if look and charge then
								solved += 1
								expect.truthy(charge >= 0 and charge <= 1, "charge in 0..1")
								local traj = setFrom(CONTACT, look, charge)
								local off = (Trajectory.positionAt(traj, T0 + 0.5 + flight) - target).Magnitude
								expect.truthy(
									off <= 0.05,
									`{tempo} dist {dist} rise {rise} yaw {yaw}: {off} studs off`
								)
							end
						end
					end
				end
			end
			print(
				string.format("    [fit] setLaunchFor: %d of %d tempo x spot cells reachable", solved, tried)
			)
			expect.truthy(solved >= tried / 2, `most cells reachable ({solved} / {tried})`)
		end
	)

	test("tempo = timing: the same tempo to a far spot is flatter and faster, not a shorter set", function()
		for _, tempo in { "Set.TempoMedium", "Set.TempoHigh" } do
			local flight = Tune.get(tempo)
			local nearLook, nearCharge =
				TouchMath.setLaunchFor(CONTACT, CONTACT + Vector3.new(8, 2, 0), flight)
			local farLook, farCharge =
				TouchMath.setLaunchFor(CONTACT, CONTACT + Vector3.new(22, 2, 0), flight)
			assert(nearLook and nearCharge and farLook and farCharge, `{tempo}: both reachable`)
			expect.truthy(farCharge > nearCharge, `{tempo}: far = more charge`)
			expect.truthy(
				TouchMath.pitchDegrees(farLook) < TouchMath.pitchDegrees(nearLook),
				`{tempo}: far = flatter look`
			)
			local reached = Trajectory.positionAt(setFrom(CONTACT, farLook, farCharge), T0 + 0.5 + flight)
			expect.near(reached.X - CONTACT.X, 22, 0.05, `{tempo}: the far spot itself, not short of it`)
		end
	end)

	test("setLaunchFor out of range -> nil (faster than MaxSpeed, slower than a tap, bad input)", function()
		local quick = Tune.get("Set.TempoQuick")
		local look, charge = TouchMath.setLaunchFor(CONTACT, CONTACT + Vector3.new(45, 0, 0), quick)
		expect.equal(look, nil, "a quick 45 studs away needs > MaxSpeed")
		expect.equal(charge, nil)
		expect.equal(
			TouchMath.setLaunchFor(CONTACT, CONTACT + Vector3.new(0.5, 0, 0), 0.2),
			nil,
			"slower than a tap"
		)
		expect.equal(TouchMath.setLaunchFor(CONTACT, CONTACT + Vector3.new(5, 0, 0), 0), nil, "flight 0")
		expect.equal(
			TouchMath.setLaunchFor(CONTACT, CONTACT + Vector3.new(5, 0, 0), 0 / 0),
			nil,
			"flight NaN"
		)
		-- weaker power: a far set that full power reaches is out of range at power 0.5
		local target = CONTACT + Vector3.new(30, 0, 0)
		expect.truthy(TouchMath.setLaunchFor(CONTACT, target, 1.0) ~= nil, "power 1 reaches")
		expect.equal(TouchMath.setLaunchFor(CONTACT, target, 1.0, 0.5), nil, "power 0.5 doesn't")
	end)

	test("tempo TUNEs: quick < medium < high (bots + tests only); no apex / pitch tables left", function()
		local set = Config.Set :: any
		expect.near(set.TempoQuick, 0.45, 1e-12)
		expect.near(set.TempoMedium, 0.8, 1e-12)
		expect.near(set.TempoHigh, 1.05, 1e-12) -- A-108 (a)
		expect.truthy(set.TempoQuick < set.TempoMedium and set.TempoMedium < set.TempoHigh, "ordered")
		for _, gone in { "ApexQuick", "ApexMedium", "ApexHigh", "PitchQuick", "PitchMedium", "PitchHigh" } do
			expect.equal(set[gone], nil, `Set.{gone} removed`)
		end
		expect.equal((TouchMath :: any).setApex, nil, "setApex removed")
	end)

	test("legacy set (charge nil) unchanged: Set.TravelTime path", function()
		local traj = setFrom(CONTACT, Vector3.xAxis, nil)
		expect.vecNear(
			Trajectory.positionAt(traj, T0 + 0.5 + 1.1),
			Vector3.new(28.6, 14.4, 0),
			1e-4,
			"T-018 target"
		)
		expect.near(TouchMath.setFlightTime(traj, true) :: number, 1.1, 1e-12, "legacy travel")
	end)

	test("live tuning: MinSpeed / MaxSpeed are read at use time", function()
		Tune.set("Set.MinSpeed", 16)
		Tune.set("Set.MaxSpeed", 40)
		expect.near(setFrom(CONTACT, Vector3.yAxis, 0).v0.Y, 16, 1e-5, "MinSpeed 16")
		expect.near(setFrom(CONTACT, Vector3.yAxis, 1).v0.Y, 40, 1e-5, "MaxSpeed 40")
		Tune.resetAll()
		expect.near(setFrom(CONTACT, Vector3.yAxis, 0).v0.Y, 33.4, 1e-5, "reset")
	end)
end
