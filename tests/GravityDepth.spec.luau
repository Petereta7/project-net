--!strict
-- T-097 part 2, A-104: the gravity depth `dg` (BotTeam.gravityDepth) that replaces the straight-line graze depth
-- d = hb * dc / (hc - hb) as "how deep a block's shadow reaches":
--   * the no-drag closed form (g 80, scale 1, drag 0; contact 4 studs off the net at 17.0, crossing at 16.0, speed 100):
--     launch -13.12 deg, dg 37.61 (landing at Y 0), the straight line 64.0; the real Spike feel gives dg < 37.61;
--   * monotone: a higher crossing gives a larger dg, and dg <= d in every case (downward shots);
--   * the read already is this rule: for every downward read lane whose net crossing is inside a wall's Z span,
--     BotTeam.pathBlocked (the lane's own spike path vs the box top + ball radius) == "the cell is shorter than the dg of
--     its own crossing Z" (pins / middle x contact depth / height x wall top x speed x wall offset; the only misses
--     are float ties within 0.05 stud of dg). Lofted lanes near the speed's maximum range are left out on purpose:
--     there depth falls again as the crossing rises, so "clears the wall => lands at >= dg" does not hold (A-104
--     assumes the flatter, downward spike).

local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

-- The straight line from the contact through (0, y) to Y = 0 (A-102's d; math.huge when it never comes down).
local function straight(contact: Vector3, y: number): number
	local hc, dc = contact.Y, math.abs(contact.X)
	return if hc > y then y * dc / (hc - y) else math.huge
end

return function(test)
	test = require("./BallTime1")(test, {
		"A-104 closed form: no drag dg 37.61 (launch -13.12 deg) vs straight 64.0; the Spike feel lands shorter",
		"A-104: the read's block test (pathBlocked on each lane's own path) is the dg rule, lane by lane",
	})
	test(
		"A-104 closed form: no drag dg 37.61 (launch -13.12 deg) vs straight 64.0; the Spike feel lands shorter",
		function()
			-- The closed form, solved here independently: the flatter launch angle through (4, -1) at 100 studs/s, g 80.
			local v, g = 100, 80
			local function yAt(th: number, x: number): number
				local t = x / (v * math.cos(th))
				return v * math.sin(th) * t - g / 2 * t * t
			end
			local lo, hi = math.rad(-40), math.rad(10)
			for _ = 1, 200 do
				local m = (lo + hi) / 2
				if yAt(m, 4) > -1 then
					hi = m
				else
					lo = m
				end
			end
			local vx, vy = v * math.cos(lo), v * math.sin(lo)
			local closed = vx * (vy + math.sqrt(vy * vy + 2 * g * 17)) / g - 4
			expect.near(math.deg(lo), -13.12, 0.01, "launch angle")
			expect.near(closed, 37.61, 0.01, "the closed form itself")
			local c = Vector3.new(-4, 17, 0)
			local dg = BotTeam.gravityDepth(c, 16, 0, 100, 80, 0, 0)
			expect.truthy(dg ~= nil, "a spike exists")
			expect.near(dg :: number, closed, 0.01, "gravityDepth = the closed form")
			expect.near(straight(c, 16), 64.0, 1e-9, "the straight line")
			local real = BotTeam.gravityDepth(c, 16, 0, 100, nil, nil, 0)
			expect.truthy(
				real ~= nil and real < 37.61,
				`the real Spike gravity scale and drag land shorter: {real}`
			)
		end
	)

	test("A-104 monotone: a higher crossing gives a larger dg, and dg <= d in every case", function()
		local n = 0
		for _, cx in { -2.5, -4, -6 } do
			for _, hc in { 16.5, 17.5, 18.8, 20 } do
				for _, speed in { 70, 85, 100 } do
					for _, feel in { "none", "spike" } do
						local g: number?, k: number? = nil, nil
						if feel == "none" then
							g, k = 80, 0
						end
						local c = Vector3.new(cx, hc, 6)
						local prev = 0
						local y = 12
						while y < hc - 0.25 do
							local dg = BotTeam.gravityDepth(c, y, 6, speed, g, k, 0)
							expect.truthy(dg ~= nil, `a spike through {y} from {c} at {speed}`)
							local d = straight(c, y)
							expect.truthy(
								(dg :: number) <= d + 1e-6,
								`dg {dg} <= d {d} (y {y}, {c}, {speed}, {feel})`
							)
							expect.truthy(
								(dg :: number) > prev,
								`monotone: dg {dg} after {prev} (y {y}, {c}, {feel})`
							)
							prev = dg :: number
							n += 1
							y += 0.5
						end
					end
				end
			end
		end
		expect.truthy(n > 500, `cases {n}`)
		expect.equal(
			BotTeam.gravityDepth(Vector3.new(0, 17, 0), 16, 0, 100),
			nil,
			"a contact on the net plane: none"
		)
		expect.equal(
			BotTeam.gravityDepth(Vector3.new(-4, 17, 0), 16, 0, 1),
			nil,
			"too slow to reach the net: none"
		)
	end)

	test(
		"A-104: the read's block test (pathBlocked on each lane's own path) is the dg rule, lane by lane",
		function()
			local r = Config.Ball.Diameter / 2
			local half = Tune.get("Block.Width") / 2 + r
			local n, same, ties = 0, 0, 0
			local blockedN, openN = 0, 0
			for _, cz in { -27.5, 0, 12, 27.5 } do
				for _, cx in { -2.5, -4, -6 } do
					for _, cy in { 16, 17.5, 18.8 } do
						for _, top in { 14, 15.4, 16.5 } do
							for _, power in { 0.7, 1 } do
								local speed = Tune.get("Spike.MaxSpeed") * power
								for _, off in { -3, 0, 3 } do
									local bz = cz + off
									local wall = { { pos = Vector3.new(2, 3, bz), top = top } }
									local c = Vector3.new(cx, cy, cz)
									for _, cell in BotTeam.targetCells(-1, 6) do
										local traj = TouchMath.buildSpikeTo(c, cell, power, -1, 0)
										if not traj or traj.v0.Y > 0 then
											continue
										end
										local tX = Trajectory.planeCrossTime(traj, "X", 0)
										if not tX then
											continue
										end
										local p = Trajectory.positionAt(traj, tX)
										if math.abs(p.Z - bz) > half then
											continue
										end
										local dg = BotTeam.gravityDepth(c, top + r, p.Z, speed)
										local short = dg == nil or cell.X < (dg :: number)
										local blocked = BotTeam.pathBlocked(traj, wall)
										n += 1
										if blocked then
											blockedN += 1
										else
											openN += 1
										end
										if blocked == short then
											same += 1
										else
											expect.truthy(
												dg ~= nil and math.abs(cell.X - (dg :: number)) < 0.05,
												`cell {cell} from {c} wall {bz} top {top} power {power}: blocked {blocked}, dg {dg}`
											)
											ties += 1
										end
									end
								end
							end
						end
					end
				end
			end
			expect.truthy(
				n > 5000 and blockedN > 500 and openN > 500,
				`lanes {n}: blocked {blockedN}, open {openN}`
			)
			expect.truthy(ties <= n * 0.001, `float ties {ties} of {n}`)
		end
	)
end
