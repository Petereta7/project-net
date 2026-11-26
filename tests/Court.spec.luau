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
end
