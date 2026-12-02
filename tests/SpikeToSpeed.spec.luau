--!strict
-- R-166: TouchMath.buildSpikeTo (and BotTeam.gravityDepth) find the flatter flight time through one helper,
-- TouchMath.flatterFlightTime, whose scan starts at the no-drag bound lo = (-s + sqrt(s^2 + 2 g |delta|)) / g, not at the
-- straight time |delta| / s. On a downward shot gravity supplies part of the drop, so the straight time can already
-- "fit" (launch <= s); a scan from there returned a launch up to 3.7 % under the charge's speed (279 of 4,328 read
-- lanes of the table below; worst 95.26 of 98 studs/s).
--   * row 1: a downward shot whose straight time fits: the launch = the requested speed (1e-4 relative);
--   * row 2: the read-lane table (4 Z x 3 depths x 3 heights x 2 powers x the 6-stud target cells): 0 lanes > 0.01 % slow;
--   * row 3: the helper vs the no-drag closed form (the smaller root of g^2/4 u^2 + (g dy - s^2) u + |delta|^2 = 0, u = T^2);
--   * row 4: nil when no T <= maxT reaches (too slow), and the bound itself never skips a fit.
-- The A-104 closed-form row (37.61) stays in tests/GravityDepth.spec.

local BallSim = require("../src/shared/BallSim")
local BotTeam = require("../src/shared/BotTeam")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local function floorOf(cell: Vector3): Vector3
	return Vector3.new(cell.X, BallSim.floorContactY(), cell.Z)
end

return function(test)
	test = require("./BallTime1")(test, {
		"R-166 row 1: a downward shot whose straight time fits launches at the requested speed",
		"R-166 row 2: no read lane launches more than 0.01 % slow (or fast)",
	})
	test("R-166 row 1: a downward shot whose straight time fits launches at the requested speed", function()
		local contact = Vector3.new(-2.5, 16, -27.5)
		local target = Vector3.new(8.4, 0, -29)
		local power = 0.7
		local speed = Tune.get("Spike.MaxSpeed") * power
		local g, k = BallSim.feelFor("Spike")
		local straight = (floorOf(target) - contact).Magnitude / speed
		expect.truthy(
			BallSim.solveLaunch(contact, floorOf(target), straight, g, k).Magnitude <= speed,
			"precondition: the straight time already fits (the old scan's start)"
		)
		local traj, why, flight = TouchMath.buildSpikeTo(contact, target, power, -1, 0)
		expect.truthy(traj ~= nil, `a path: {why}`)
		local s = (traj :: any).v0.Magnitude
		expect.truthy(math.abs(s - speed) <= 1e-4 * speed, `launch {s} = requested {speed}`)
		expect.truthy((traj :: any).v0.Y < 0, "a downward shot")
		expect.truthy(
			(flight :: number) < straight,
			`flight {flight} shorter than the straight time {straight}: gravity supplies part of the drop`
		)
	end)

	test("R-166 row 2: no read lane launches more than 0.01 % slow (or fast)", function()
		local n, slow, fast, worst = 0, 0, 0, 0
		for _, cz in { -27.5, 0, 12, 27.5 } do
			for _, cx in { -2.5, -4, -6 } do
				for _, cy in { 16, 17.5, 18.8 } do
					for _, power in { 0.7, 1 } do
						local speed = Tune.get("Spike.MaxSpeed") * power
						local c = Vector3.new(cx, cy, cz)
						for _, cell in BotTeam.targetCells(-1, 6) do
							local traj = TouchMath.buildSpikeTo(c, cell, power, -1, 0)
							if traj then
								n += 1
								local rel = (traj.v0.Magnitude - speed) / speed
								if rel < -1e-4 then
									slow += 1
								elseif rel > 1e-4 then
									fast += 1
								end
								worst = math.max(worst, math.abs(rel))
							end
						end
					end
				end
			end
		end
		expect.truthy(n > 4000, `lanes {n}`)
		expect.equal(slow, 0, `slow lanes of {n} (worst {worst})`)
		expect.equal(fast, 0, `fast lanes of {n}`)
	end)

	test("R-166 row 3: flatterFlightTime = the no-drag closed form (smaller root)", function()
		local g = 80
		for _, case in
			{
				{ 10, -16, 2, 98 },
				{ 30, -15, 5, 120 },
				{ 4, -1, 0, 100 },
				{ 20, 3, -6, 90 },
				{ 50, -18, 10, 70 },
			}
		do
			local dx, dy, dz, s = case[1], case[2], case[3], case[4]
			local d2 = dx * dx + dy * dy + dz * dz
			local b = g * dy - s * s
			local u = (-b - math.sqrt(b * b - g * g * d2)) / (g * g / 2)
			local closed = math.sqrt(u)
			local T = TouchMath.flatterFlightTime(dx, dy, dz, s, g, 0, 3, 0.02, 40)
			expect.truthy(T ~= nil, "a time")
			expect.near(T :: number, closed, 1e-6, `({dx}, {dy}, {dz}) at {s}`)
		end
	end)

	test("R-166 row 4: nil when too slow; the lower bound never skips the fit", function()
		expect.equal(
			TouchMath.flatterFlightTime(60, -10, 0, 5, 80, 0, 3, 0.02, 24),
			nil,
			"5 studs/s never reaches"
		)
		expect.equal(TouchMath.flatterFlightTime(60, -10, 0, 0, 80, 0, 3, 0.02, 24), nil, "speed 0")
		-- Brute force on a fine grid: the first T whose launch <= s is never below the helper's answer by more than a step.
		local g, k = BallSim.feelFor("Spike")
		for _, case in { { 10, -16, 2, 68.6 }, { 6, -15, -1, 98 }, { 40, -17, 8, 98 } } do
			local dx, dy, dz, s = case[1], case[2], case[3], case[4]
			local T = TouchMath.flatterFlightTime(dx, dy, dz, s, g, k, 3, 0.02, 40) :: number
			local first = nil
			for i = 1, 300000 do
				local t = i * 1e-5
				if BallSim.solveLaunch(Vector3.zero, Vector3.new(dx, dy, dz), t, g, k).Magnitude <= s then
					first = t
					break
				end
			end
			expect.truthy(first ~= nil, "brute force finds a fit")
			expect.near(T, first :: number, 1.1e-5, `({dx}, {dy}, {dz}) at {s}`)
		end
	end)
end
