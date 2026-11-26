--!strict
-- Court (T-005): corners, line edges, just-outside points, sides. Uses the real Config.Court (90 x 45 since T-040, net 10.4 since T-060).

local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local expect = require("./expect")

local HL = Config.Court.Length / 2 -- 45
local HW = Config.Court.Width / 2 -- 22.5
local JUST = 1e-3 -- studs, "just outside" (well above float32 resolution at these magnitudes)

local function v(x: number, z: number, y: number?): Vector3
	return Vector3.new(x, y or 0, z)
end

return function(test)
	test("T-040: court is 90 x 45 (half 45 x 22.5), out margin 22.5; in/out at the new lines", function()
		expect.equal(Court.halfLength(), 45, "half length")
		expect.equal(Court.halfWidth(), 22.5, "half width")
		expect.truthy(Court.isIn(v(44.9, 0)), "x 44.9 in")
		expect.equal(Court.isIn(v(45.1, 0)), false, "x 45.1 out")
		expect.truthy(Court.isIn(v(-44.9, 0)), "x -44.9 in")
		expect.equal(Court.isIn(v(-45.1, 0)), false, "x -45.1 out")
		expect.truthy(Court.isIn(v(0, 22.4)), "z 22.4 in")
		expect.equal(Court.isIn(v(0, 22.6)), false, "z 22.6 out")
		expect.truthy(Court.isIn(v(0, -22.4)), "z -22.4 in")
		expect.equal(Court.isIn(v(0, -22.6)), false, "z -22.6 out")
		expect.equal(Court.isOutOfBounds(v(67.4, 0)), false, "x 67.4 inside the margin")
		expect.truthy(Court.isOutOfBounds(v(67.6, 0)), "x 67.6 past the margin")
		expect.equal(Court.isOutOfBounds(v(0, 44.9)), false, "z 44.9 inside the margin")
		expect.truthy(Court.isOutOfBounds(v(0, 45.1)), "z 45.1 past the margin")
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
