--!strict
-- T-096 part 1 (GDD 3.5): the tempo set. TouchMath.buildSet with a charge: distance = lerp(Set.ShortDistance,
-- Set.LongDistance, charge) x power, apex above the contact from the camera pitch (setApex: quick / medium / high),
-- travel = up to the apex and back down to the contact height (setTempoFlight). Real Config (Set feel g = 80 x 0.82,
-- drag 0.12; apex 3 / 8 / 16 at pitch <= -30 / 0 / >= 30; distance 12.2 .. 36.6).

local BallSim = require("../src/shared/BallSim")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local T0 = 1000
local CONTACT = Vector3.new(-8, 9, 0)
local PITCHES = { -90, -60, -30, -20, -10, 0, 10, 20, 30, 60, 90 }
local CHARGES = { 0, 0.25, 0.5, 0.75, 1 }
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

type Row = { apex: number, travel: number, distance: number, endY: number }

local function measure(contact: Vector3, pitch: number, charge: number, power: number?): Row
	local t = T0 + 0.5
	local traj = TouchMath.buildSet(oldAt(contact), t, Vector3.xAxis, aimAt(pitch), false, power or 1, charge)
	local travel = TouchMath.setTravelTime(aimAt(pitch), charge)
	local top = Trajectory.positionAt(traj, Trajectory.apexTime(traj))
	local finish = Trajectory.positionAt(traj, t + travel)
	return {
		apex = top.Y - contact.Y,
		travel = travel,
		distance = Vector3.new(finish.X - contact.X, 0, finish.Z - contact.Z).Magnitude,
		endY = finish.Y,
	}
end

return function(test)
	test("setApex: breakpoints, clamped outside, blends in between", function()
		expect.near(TouchMath.setApex(-90), 3, 1e-12, "straight down = quick")
		expect.near(TouchMath.setApex(-30), 3, 1e-12, "PitchQuick")
		expect.near(TouchMath.setApex(-15), 5.5, 1e-12, "half way quick -> medium")
		expect.near(TouchMath.setApex(0), 8, 1e-12, "level = medium")
		expect.near(TouchMath.setApex(15), 12, 1e-12, "half way medium -> high")
		expect.near(TouchMath.setApex(30), 16, 1e-12, "PitchHigh")
		expect.near(TouchMath.setApex(90), 16, 1e-12, "straight up = high")
		expect.near(TouchMath.setApex(-400), 3, 1e-12, "pitch clamped")
	end)

	test("setCharge / setChargeDistance: 0 -> 1 over Set.ChargeTime, distance lerp, clamped", function()
		expect.near(TouchMath.setCharge(0), 0, 1e-12, "no hold")
		expect.near(TouchMath.setCharge(0.175), 0.5, 1e-12, "half of 0.35 s")
		expect.near(TouchMath.setCharge(5), 1, 1e-12, "capped")
		expect.near(TouchMath.setCharge(-1), 0, 1e-12, "negative hold")
		expect.near(TouchMath.setChargeDistance(0), 12.2, 1e-12, "short")
		expect.near(TouchMath.setChargeDistance(0.5), 24.4, 1e-12, "middle")
		expect.near(TouchMath.setChargeDistance(1), 36.6, 1e-12, "long")
		expect.near(TouchMath.setChargeDistance(3), 36.6, 1e-12, "clamped high")
		expect.near(TouchMath.setChargeDistance(-3), 12.2, 1e-12, "clamped low")
	end)

	test(
		"apex / travel table over pitch x charge: monotone in both, extremes at the stated apex +-0.1",
		function()
			local lines = { "pitch  charge  apex   travel  distance" }
			local prevByCharge: { [number]: Row } = {}
			for _, pitch in PITCHES do
				local prevCharge: Row? = nil
				for _, charge in CHARGES do
					local r = measure(CONTACT, pitch, charge)
					local where = `pitch {pitch} charge {charge}`
					if charge == 0 or charge == 1 then
						table.insert(
							lines,
							string.format(
								"%5d  %5.2f  %6.3f  %6.3f  %7.3f",
								pitch,
								charge,
								r.apex,
								r.travel,
								r.distance
							)
						)
					end
					-- the shape: apex from the pitch, distance from the charge, back at the contact height at the end
					expect.near(r.apex, TouchMath.setApex(pitch), POS_EPS, where .. ": apex")
					expect.near(
						r.distance,
						TouchMath.setChargeDistance(charge),
						POS_EPS,
						where .. ": distance"
					)
					expect.near(r.endY, CONTACT.Y, POS_EPS, where .. ": travel ends at the contact height")
					local before = prevByCharge[charge]
					if before then
						expect.truthy(r.apex >= before.apex - 1e-9, where .. ": apex fell as the pitch rose")
						expect.truthy(
							r.travel >= before.travel - 1e-9,
							where .. ": travel fell as the pitch rose"
						)
						expect.near(
							r.distance,
							before.distance,
							POS_EPS,
							where .. ": the pitch changed the distance"
						)
					end
					if prevCharge then
						expect.truthy(
							r.distance > prevCharge.distance,
							where .. ": distance did not grow with the charge"
						)
						expect.near(
							r.apex,
							prevCharge.apex,
							POS_EPS,
							where .. ": the charge changed the apex"
						)
						expect.near(
							r.travel,
							prevCharge.travel,
							1e-9,
							where .. ": the charge changed the travel"
						)
					end
					prevByCharge[charge] = r
					prevCharge = r
				end
			end
			print(table.concat(lines, "\n"))
			for _, row in { { -90, 3 }, { 0, 8 }, { 90, 16 } } do
				for _, charge in { 0, 1 } do
					local r = measure(CONTACT, row[1], charge)
					expect.near(r.apex, row[2], 0.1, `pitch {row[1]} charge {charge}: stated apex`)
				end
			end
			-- the travel strictly grows from quick to medium to high
			local quick, medium, high =
				measure(CONTACT, -90, 1), measure(CONTACT, 0, 1), measure(CONTACT, 90, 1)
			expect.truthy(
				quick.travel < medium.travel and medium.travel < high.travel,
				"quick < medium < high travel"
			)
		end
	)

	test("power scales the distance only; F / R and yaw follow the camera", function()
		local full, weak = measure(CONTACT, 0, 1, 1), measure(CONTACT, 0, 1, 0.7)
		expect.near(weak.distance, full.distance * 0.7, POS_EPS, "power 0.7")
		expect.near(weak.apex, full.apex, POS_EPS, "power keeps the apex")
		local t = T0 + 0.5
		local old = oldAt(CONTACT)
		local back = TouchMath.buildSet(old, t, Vector3.xAxis, aimAt(0, 90), true, 1, 0.5)
		local fwd = TouchMath.buildSet(old, t, Vector3.xAxis, aimAt(0, 90), false, 1, 0.5)
		local travel = TouchMath.setTravelTime(aimAt(0, 90), 0.5)
		expect.vecNear(
			Trajectory.positionAt(fwd, t + travel),
			CONTACT + Vector3.new(0, 0, 24.4),
			POS_EPS,
			"F along +Z"
		)
		expect.vecNear(
			Trajectory.positionAt(back, t + travel),
			CONTACT + Vector3.new(0, 0, -24.4),
			POS_EPS,
			"R along -Z"
		)
		-- camera straight up: the facing (+X) is the direction, apex high
		local up = TouchMath.buildSet(old, t, Vector3.xAxis, Vector3.yAxis, false, 1, 1)
		local upTravel = TouchMath.setTravelTime(Vector3.yAxis, 1)
		expect.vecNear(
			Trajectory.positionAt(up, t + upTravel),
			CONTACT + Vector3.new(36.6, 0, 0),
			POS_EPS,
			"facing fallback"
		)
	end)

	test("client prediction = server to 1e-6 (raw payload charge vs the parsed, clamped one)", function()
		local t = T0 + 0.5
		local old = oldAt(CONTACT)
		for _, raw in { 0, 0.3, 1, 1.7, -0.3, 1e300 } do
			local ok, parsed = TouchMath.parseSetCharge(raw)
			expect.truthy(ok, `{raw}: parsed`)
			for _, pitch in { -60, -10, 0, 25, 70 } do
				local aim = aimAt(pitch, 20)
				local client = TouchMath.buildSet(old, t, Vector3.xAxis, aim, false, 0.85, raw)
				local server = TouchMath.buildSet(old, t, Vector3.xAxis, aim, false, 0.85, parsed)
				for i = 0, 20 do
					local at = t + i * 0.08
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

	test("jump set: an airborne contact with the same inputs gives the same path, shifted up", function()
		local t = T0 + 0.5
		local high = CONTACT + Vector3.new(0, 7.5, 0)
		for _, pitch in { -45, 0, 45 } do
			for _, charge in { 0, 0.6, 1 } do
				local ground =
					TouchMath.buildSet(oldAt(CONTACT), t, Vector3.xAxis, aimAt(pitch), false, 1, charge)
				local air = TouchMath.buildSet(oldAt(high), t, Vector3.xAxis, aimAt(pitch), false, 1, charge)
				expect.vecNear(air.v0, ground.v0, 1e-9, `pitch {pitch} charge {charge}: same launch`)
				for i = 0, 15 do
					local at = t + i * 0.1
					expect.vecNear(
						Trajectory.positionAt(air, at) - Trajectory.positionAt(ground, at),
						high - CONTACT,
						POS_EPS,
						`pitch {pitch} charge {charge} at +{i * 0.1}`
					)
				end
			end
		end
	end)

	test("legacy set (charge nil) unchanged: Set.TravelTime path, setTravelTime = Set.TravelTime", function()
		local t = T0 + 0.5
		local traj = TouchMath.buildSet(oldAt(CONTACT), t, Vector3.xAxis, Vector3.xAxis, false, 1)
		expect.vecNear(Trajectory.positionAt(traj, t + 1.1), Vector3.new(28.6, 14.4, 0), 1e-4, "T-018 target")
		expect.near(TouchMath.setTravelTime(Vector3.xAxis, nil), 1.1, 1e-12, "legacy travel")
	end)

	test("live tuning: the apex / pitch TUNEs are read at use time", function()
		Tune.set("Set.ApexMedium", 10)
		expect.near(TouchMath.setApex(0), 10, 1e-12, "ApexMedium 10")
		expect.near(measure(CONTACT, 0, 1).apex, 10, POS_EPS, "the set follows")
		Tune.set("Set.PitchHigh", 60)
		expect.near(TouchMath.setApex(30), 13, 1e-12, "PitchHigh 60: half way 10 -> 16")
		Tune.resetAll()
		expect.near(TouchMath.setApex(0), 8, 1e-12, "reset")
	end)
end
