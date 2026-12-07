--!strict
-- T-236 part C (human 2:12 AM PST Dec 7: "a quick should always be a full power set if the bot setting is not able to
-- reach full power it should be as much charge as it can possibly achieve in that instance"): the pure solver
-- TouchMath.setLookAtCharge(contact, target, charge, power) -> (look?, flight?) = the flattest look whose set at that
-- charge x power passes `target` (the inverse of buildSet through setLookFor: the T-225 lift and the pitch's full speed).
-- Rows: the round trip through the live buildSet to <= 1e-4 studs at the target over distances 3..25, rises -2..+16,
-- power 0.6 / 0.85 / 1, three yaws, charge 1 and 0.6; the flattest root against an independent fine scan of every root
-- (the lofted root is later and steeper); nil just past full reach and found just inside it (an independent sweep of
-- every look at that charge); charge 1 is the fastest; junk -> nil; client = server (the look and charge as sent).
-- Mutants (run by hand, STATUS): the lofted root returned -> the flattest row fails; the look = the launch pitch (no
-- lift inverse) -> the round trip fails; power ignored -> the round trip fails.

local BallSim = require("../src/shared/BallSim")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local T0 = 100
local MISS_BAR = 1e-4 -- the task's bar (studs at the target)
local CONTACTS = { Vector3.new(-6, 5.3, 2), Vector3.new(-3.5, 9.4, -11) }
local YAWS = { 0, 35, -70 }
local POWERS = { 0.6, 0.85, 1 }

local function flatAt(yawDeg: number): Vector3
	local y = math.rad(yawDeg)
	return Vector3.new(math.cos(y), 0, math.sin(y))
end

-- the set the server builds from a live ball at `contact`: aim = facing = `look`, F
local function setWith(contact: Vector3, look: Vector3, charge: number, power: number): Trajectory.Trajectory
	local old = Trajectory.new(contact, Vector3.new(0, -10, 0), T0)
	return TouchMath.buildSet(old, T0, look, look, false, power, charge)
end

-- independent of the solver: the speed excess at flight T through BallSim.solveLaunch + setLookFor + buildSet's speed
-- (nil = no look launches that way)
local function excessAt(contact: Vector3, target: Vector3, charge: number, power: number, t: number): number?
	local g, k = BallSim.feelFor("Set")
	local v0 = BallSim.solveLaunch(contact, target, t, g, k)
	local look = TouchMath.setLookFor(v0.Unit)
	if look == nil then
		return nil
	end
	local speed = BallSim.ballSpeed(TouchMath.setSpeed(charge, TouchMath.pitchDegrees(look))) * power
	return v0.Magnitude - speed
end

-- every root of the excess over T in (0.001, 8] on a fine grid (sign changes either way)
local function allRoots(contact: Vector3, target: Vector3, charge: number, power: number): { number }
	local roots = {}
	local step = 0.0025
	local prevT, prevF = 0.001, excessAt(contact, target, charge, power, 0.001)
	local t = prevT
	while t < 8 do
		t += step
		local f = excessAt(contact, target, charge, power, t)
		if prevF ~= nil and f ~= nil and (prevF > 0) ~= (f > 0) then
			table.insert(roots, (prevT + t) / 2)
		end
		prevT, prevF = t, f
	end
	return roots
end

-- independent of the solver: the highest a set at (charge, power) can be when it is `dist` studs out horizontally,
-- over every look pitch -89..89 in 0.02 degree steps (buildSet's own launch, the drag closed form)
local function bestHeightAt(contact: Vector3, dist: number, charge: number, power: number): number
	local best = -math.huge
	for i = -8900, 8900, 2 do
		local pitch = i / 100
		local r = math.rad(pitch)
		local look = Vector3.new(math.cos(r), math.sin(r), 0)
		local set = setWith(contact, look, charge, power)
		local t = Trajectory.planeCrossTime(set, "X", contact.X + dist)
		if t then
			best = math.max(best, Trajectory.positionAt(set, t).Y)
		end
	end
	return best
end

return function(test)
	test(
		"T-236: setLookAtCharge round trip through buildSet <= 1e-4 studs at the target (d 3..25, rise -2..16, power 0.6/0.85/1)",
		function()
			local worst, solved, cells = 0, 0, 0
			local fullSolved, fullCells = 0, 0
			for _, contact in CONTACTS do
				for _, yaw in YAWS do
					for dist = 3, 25, 2 do
						for rise = -2, 16, 2 do
							local target = contact + flatAt(yaw) * dist + Vector3.new(0, rise, 0)
							for _, power in POWERS do
								for _, charge in { 1, 0.6 } do
									cells += 1
									local look, flight =
										TouchMath.setLookAtCharge(contact, target, charge, power)
									if charge == 1 and power == 1 then
										fullCells += 1
									end
									if look and flight then
										solved += 1
										if charge == 1 and power == 1 then
											fullSolved += 1
										end
										expect.near(look.Magnitude, 1, 1e-5, "the look is a unit vector")
										local set = setWith(contact, look, charge, power)
										local miss = (Trajectory.positionAt(set, T0 + flight) - target).Magnitude
										worst = math.max(worst, miss)
									end
								end
							end
						end
					end
				end
			end
			print(`[SetLookAtCharge] round trip: {solved} of {cells} cells solved, worst miss {worst}`)
			expect.equal(fullSolved, fullCells, "every cell is in reach of a full-power set at power 1")
			expect.equal(solved > cells / 2, true, "most cells solve")
			expect.equal(worst <= MISS_BAR, true, `worst miss {worst} > {MISS_BAR}`)
		end
	)

	test(
		"T-236: setLookAtCharge returns the flattest root (shortest flight, lowest look) of every look that passes",
		function()
			local checked, twoRoots = 0, 0
			local contact = CONTACTS[1]
			for dist = 3, 25, 4 do
				for rise = -2, 16, 6 do
					for _, power in POWERS do
						local target = contact + flatAt(35) * dist + Vector3.new(0, rise, 0)
						local look, flight = TouchMath.setLookAtCharge(contact, target, 1, power)
						local roots = allRoots(contact, target, 1, power)
						if look and flight then
							checked += 1
							expect.equal(#roots >= 1, true, "the scan finds the solver's root")
							expect.near(
								flight,
								roots[1],
								0.003,
								`d {dist} rise {rise} power {power}: the first root`
							)
							if #roots >= 2 then
								twoRoots += 1
								local g, k = BallSim.feelFor("Set")
								local lofted = TouchMath.setLookFor(
									BallSim.solveLaunch(contact, target, roots[#roots], g, k).Unit
								) :: Vector3
								expect.equal(
									flight < roots[#roots] - 0.01,
									true,
									"faster than the lofted root"
								)
								expect.equal(
									TouchMath.pitchDegrees(look) < TouchMath.pitchDegrees(lofted) - 1,
									true,
									"flatter than the lofted root"
								)
							end
						else
							expect.equal(
								#roots,
								0,
								`d {dist} rise {rise} power {power}: nil but a look passes`
							)
						end
					end
				end
			end
			print(`[SetLookAtCharge] flattest: {checked} cells, {twoRoots} with a lofted root too`)
			expect.equal(checked >= 30, true, "enough solved cells")
			expect.equal(
				twoRoots >= 20,
				true,
				"enough cells where the lofted root exists (the mutant must be caught)"
			)
		end
	)

	test(
		"T-236: setLookAtCharge is nil just past full reach and solves just inside it (every look swept)",
		function()
			local contact = CONTACTS[1]
			for _, case in { { 10, 1, 1 }, { 18, 1, 0.6 }, { 25, 0.6, 1 }, { 40, 1, 1 } } do
				local dist, charge, power = case[1], case[2], case[3]
				local top = bestHeightAt(contact, dist, charge, power)
				local over = contact + Vector3.new(dist, top - contact.Y + 0.05, 0)
				local under = contact + Vector3.new(dist, top - contact.Y - 0.25, 0)
				local lookOver = TouchMath.setLookAtCharge(contact, over, charge, power)
				local lookUnder = TouchMath.setLookAtCharge(contact, under, charge, power)
				print(
					`[SetLookAtCharge] reach d {dist} charge {charge} power {power}: top {top - contact.Y} above the contact`
				)
				expect.equal(lookOver, nil, `d {dist}: 0.05 above the highest reach must be nil`)
				expect.equal(lookUnder ~= nil, true, `d {dist}: 0.25 under the highest reach must solve`)
			end
		end
	)

	test(
		"T-236: a full-power set is the fastest (flight shrinks as the charge rises), and the charge clamps to 0..1",
		function()
			local contact = CONTACTS[1]
			local target = contact + Vector3.new(12, 6, 3)
			local prev = math.huge
			for _, charge in { 0.5, 0.7, 0.85, 1 } do
				local look, flight = TouchMath.setLookAtCharge(contact, target, charge, 1)
				expect.equal(look ~= nil, true, `charge {charge} solves`)
				expect.equal(
					(flight :: number) < prev,
					true,
					`charge {charge} is faster than the one below it`
				)
				prev = flight :: number
			end
			local _, f1 = TouchMath.setLookAtCharge(contact, target, 1, 1)
			local _, f2 = TouchMath.setLookAtCharge(contact, target, 3, 1)
			expect.equal(f1, f2, "charge 3 clamps to 1")
		end
	)

	test("T-236: setLookAtCharge junk -> nil (power <= 0, NaN, inf, no horizontal distance)", function()
		local c = CONTACTS[1]
		local t = c + Vector3.new(10, 4, 0)
		local nan = 0 / 0
		local cases: { { any } } = {
			{ c, t, 1, 0 },
			{ c, t, 1, -1 },
			{ c, t, 1, math.huge },
			{ c, t, nan, 1 },
			{ c, t, 1, nan },
			{ c, c + Vector3.new(0, 6, 0), 1, 1 },
			{ c, Vector3.new(nan, 5, 0), 1, 1 },
			{ c, Vector3.new(10, math.huge, 0), 1, 1 },
		}
		for i, case in cases do
			local look, flight = TouchMath.setLookAtCharge(case[1], case[2], case[3], case[4])
			expect.equal(look, nil, `case {i}: look`)
			expect.equal(flight, nil, `case {i}: flight`)
		end
		local look = TouchMath.setLookAtCharge(c, t, 1)
		expect.equal(look ~= nil, true, "power defaults to 1")
	end)

	test("T-236: client = server: the look and charge as sent build the same set on both sides", function()
		local contact = CONTACTS[2]
		local target = contact + flatAt(-70) * 14 + Vector3.new(0, 7, 0)
		local look, flight = TouchMath.setLookAtCharge(contact, target, 1, 0.85)
		expect.equal(look ~= nil, true, "solves")
		local client = setWith(contact, look :: Vector3, 1, 0.85)
		local ok, parsed = TouchMath.parseSetCharge(1)
		expect.equal(ok, true, "the payload charge parses")
		local sent = Vector3.new((look :: Vector3).X, (look :: Vector3).Y, (look :: Vector3).Z) -- the aim on the wire
		local server = setWith(contact, sent, parsed :: number, 0.85)
		expect.vecNear(server.v0, client.v0, 1e-6, "same launch")
		local at = T0 + (flight :: number)
		expect.vecNear(
			Trajectory.positionAt(server, at),
			Trajectory.positionAt(client, at),
			1e-6,
			"same point"
		)
	end)
end
