--!strict
-- Court (T-005): corners, line edges, just-outside points, sides. Uses the real Config.Court (122 x 61 since T-063, net 10.4 since T-060).

local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local expect = require("./expect")

local HL = Config.Court.Length / 2 -- 61
local HW = Config.Court.Width / 2 -- 30.5
local JUST = 1e-3 -- studs, "just outside" (well above float32 resolution at these magnitudes)

local function v(x: number, z: number, y: number?): Vector3
	return Vector3.new(x, y or 0, z)
end

return function(test)
	test("T-063: court is 122 x 61 (half 61 x 30.5), out margin 30.5; in/out at the new lines", function()
		expect.equal(Court.halfLength(), 61, "half length")
		expect.equal(Court.halfWidth(), 30.5, "half width")
		expect.truthy(Court.isIn(v(60.9, 0)), "x 60.9 in")
		expect.equal(Court.isIn(v(61.1, 0)), false, "x 61.1 out")
		expect.truthy(Court.isIn(v(-60.9, 0)), "x -60.9 in")
		expect.equal(Court.isIn(v(-61.1, 0)), false, "x -61.1 out")
		expect.truthy(Court.isIn(v(0, 30.4)), "z 30.4 in")
		expect.equal(Court.isIn(v(0, 30.6)), false, "z 30.6 out")
		expect.truthy(Court.isIn(v(0, -30.4)), "z -30.4 in")
		expect.equal(Court.isIn(v(0, -30.6)), false, "z -30.6 out")
		expect.equal(Court.isOutOfBounds(v(91.4, 0)), false, "x 91.4 inside the margin")
		expect.truthy(Court.isOutOfBounds(v(91.6, 0)), "x 91.6 past the margin")
		expect.equal(Court.isOutOfBounds(v(0, 60.9)), false, "z 60.9 inside the margin")
		expect.truthy(Court.isOutOfBounds(v(0, 61.1)), "z 61.1 past the margin")
	end)

	test(
		"T-063: SPIKED court: Width / character height within 12.0 +- 0.3, halves square (Length = 2 x Width)",
		function()
			local c = Config.Court
			expect.near(c.Width / c.CharacterHeight, 12.0, 0.3, "Width / h")
			expect.equal(c.Length, 2 * c.Width, "Length = 2 x Width")
			expect.equal(c.Width, math.round(12 * c.CharacterHeight), "Width = round(12 h)")
		end
	)

	test("T-065: sprint baseline to baseline in 5.0 +- 0.05 s; Walk < RunSpeedThreshold <= Sprint", function()
		local m = Config.Movement
		expect.near(Config.Court.Length / m.SprintSpeed, 5.0, 0.05, "baseline to baseline")
		expect.equal(m.SprintSpeed, math.round(Config.Court.Length / 5 * 10) / 10, "round(Length / 5, 0.1)")
		expect.truthy(m.WalkSpeed < Config.Jump.RunSpeedThreshold, "walk below the running-jump threshold")
		expect.truthy(
			Config.Jump.RunSpeedThreshold <= m.SprintSpeed,
			"sprint reaches the running-jump threshold"
		)
	end)

	test("centre and net line are in", function()
		expect.truthy(Court.isIn(v(0, 0)), "origin")
		expect.truthy(Court.isIn(v(0, HW)), "net at sideline")
	end)

	test("all four corners are in (lines count as in)", function()
		for _, sx in { -1, 1 } do
			for _, sz in { -1, 1 } do
				expect.truthy(Court.isIn(v(sx * HL, sz * HW)), `corner ({sx * HL}, {sz * HW})`)
			end
		end
	end)

	test("line edges are in", function()
		expect.truthy(Court.isIn(v(HL, 0)), "+X baseline")
		expect.truthy(Court.isIn(v(-HL, 0)), "-X baseline")
		expect.truthy(Court.isIn(v(10, HW)), "+Z sideline")
		expect.truthy(Court.isIn(v(-10, -HW)), "-Z sideline")
	end)

	test("just outside each line is out", function()
		expect.equal(Court.isIn(v(HL + JUST, 0)), false, "+X")
		expect.equal(Court.isIn(v(-HL - JUST, 0)), false, "-X")
		expect.equal(Court.isIn(v(0, HW + JUST)), false, "+Z")
		expect.equal(Court.isIn(v(0, -HW - JUST)), false, "-Z")
		expect.equal(Court.isIn(v(HL + JUST, HW + JUST)), false, "outside corner")
	end)

	test("isIn ignores height", function()
		expect.truthy(Court.isIn(v(5, 5, 100)), "high above court")
		expect.equal(Court.isIn(v(HL + 1, 0, 100)), false, "high above out zone")
	end)

	test("sideOf: A is -X, B is +X, net plane is B", function()
		expect.equal(Court.sideOf(v(-0.01, 0)), "A")
		expect.equal(Court.sideOf(v(-HL, HW)), "A")
		expect.equal(Court.sideOf(v(0.01, 0)), "B")
		expect.equal(Court.sideOf(v(HL, -HW)), "B")
		expect.equal(Court.sideOf(v(0, 0)), "B")
		expect.equal(Court.sideOf(v(-50, 0)), "A", "out-of-court points still have a side")
	end)

	test("netTopY comes from Config", function()
		expect.equal(Court.netTopY(), Config.Court.NetHeight)
		expect.equal(Court.netTopY(), 10.4) -- T-060
	end)

	test("isOutOfBounds uses OutMargin", function()
		local m = Config.Court.OutMargin
		expect.equal(Court.isOutOfBounds(v(0, 0)), false, "centre")
		expect.equal(Court.isOutOfBounds(v(HL + m, HW + m)), false, "margin corner")
		expect.truthy(Court.isOutOfBounds(v(HL + m + JUST, 0)), "+X past margin")
		expect.truthy(Court.isOutOfBounds(v(0, -HW - m - JUST)), "-Z past margin")
	end)

	test(
		"R-082: the off-court spawn spot is outside the sideline by SideGap, clear of the antenna, facing the centre",
		function()
			local sp = Config.Court.SpawnOffCourt
			expect.equal(sp.X, 0, "default X = the net line")
			expect.equal(sp.SideGap, 4, "default SideGap")
			local pos = Court.offCourtSpawn(sp.X, sp.SideGap)
			expect.equal(pos.Y, Court.FLOOR_Y, "floor height")
			expect.equal(pos.X, sp.X, "X")
			expect.near(math.abs(pos.Z) - HW, sp.SideGap, 1e-9, "outside the sideline by SideGap")
			expect.truthy(pos.Z < 0, "the -Z side")
			-- clear of the antenna (a thin pole at z = -HW, x = 0): the root's ~2-stud body plus the antenna thickness
			expect.truthy(math.abs(pos.Z) - HW >= 2 + Config.Court.AntennaThickness, "clear of the antenna")
			expect.equal(Court.isIn(pos), false, "not on the court")
			expect.equal(Court.inPlayArea(pos), false, "not in the play area")
			expect.equal(Court.isOutOfBounds(pos), false, "inside the run-off (stands on the out floor)")
			local look = Court.lookToCentre(pos)
			expect.near(look.Magnitude, 1, 1e-9, "unit")
			expect.equal(look.Y, 0, "level")
			expect.near(look.Z, 1, 1e-9, "faces +Z, the court centre")
			-- a tuned X still looks at the centre
			local off = Court.lookToCentre(Court.offCourtSpawn(-20, 4))
			expect.truthy(off.X > 0 and off.Z > 0, "from (-20, -34.5): toward +X / +Z")
			expect.near(Court.lookToCentre(v(0, 0)).Z, 1, 1e-9, "at the centre: +Z fallback")
		end
	)

	test("R-082 / R-056: a Bots match pulls in only side-A players inside the play area", function()
		local gap = Config.Serve.BaselineGap
		local sp = Config.Court.SpawnOffCourt
		local rows: { { any } } = {
			{ v(-30, 0), true, "side A mid-court" },
			{ v(-HL - gap, 0), true, "side A serve spot" },
			{ v(-HL - gap - JUST, 0), false, "behind the serve spot" },
			{ v(-30, -HW), true, "on the -Z sideline" },
			{ v(-30, -HW - JUST), false, "just outside the -Z sideline" },
			{ v(-30, HW + JUST), false, "just outside the +Z sideline" },
			{ v(30, 0), false, "side B" },
			{ v(0, 0), false, "the net line (side B by Court.sideOf)" },
			{ Court.offCourtSpawn(sp.X, sp.SideGap), false, "the spawn spot by the antenna" },
			{ Court.offCourtSpawn(-20, sp.SideGap), false, "a tuned spawn spot on side A, still off court" },
		}
		for _, r in rows do
			expect.equal(Court.joinsSideA(r[1]), r[2], r[3])
		end
		expect.truthy(Court.inPlayArea(v(30, 0)), "side B is in the play area")
		-- mutation check: the pre-R-082 rule (x < 0 only) pulls in a side-A player parked off court
		local function oldRule(p: Vector3): boolean
			return p.X < 0
		end
		local parked = Court.offCourtSpawn(-20, sp.SideGap)
		expect.truthy(oldRule(parked) ~= Court.joinsSideA(parked), "the old rule fails the parked row")
	end)
end
