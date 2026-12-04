--!strict
-- A-164 step 4 / A-165: the lane-mix table's pieces (tests/LaneMix, tools/lane_mix).
--   * LaneMix.lane on built spikes: a straight one from the middle, an angled one across, one outward from a side
--     contact, and one past the end line;
--   * the width third is seen from the defence (the same aim lands in the same third for both teams);
--   * LaneMix.rows pairs each non-serve Spike with its rally's outcome (kill / block touch with wipe / dug) and skips
--     serves and rejected touches;
--   * LaneMix.collapse: one cell = share 1, entropy 0; every cell the same = entropy 1.

local BallSim = require("../src/shared/BallSim")
local Court = require("../src/shared/Court")
local LaneMix = require("./LaneMix")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local CONTACT_Y = 20

-- the launch velocity that lands a Spike-feel ball from `contact` at `land` (X, Z) in `time` s (search on the flat
-- velocity; the vertical speed solves the drop with the same feel)
local function aimAt(contact: Vector3, land: Vector3, time: number): Vector3
	local g, k = BallSim.feelFor("Spike")
	local vx, vz = (land.X - contact.X) / time, (land.Z - contact.Z) / time
	-- bisect vy so the landing time is `time`, then rescale the flat speed to hit X / Z with drag
	local v = Vector3.new(vx, 0, vz)
	for _ = 1, 40 do
		local lo, hi = -200, 50
		for _ = 1, 60 do
			local mid = (lo + hi) / 2
			local t = Trajectory.landing(
				Trajectory.new(contact, Vector3.new(v.X, mid, v.Z), 0, nil, g, k),
				BallSim.floorContactY()
			)
			if t > time then
				hi = mid
			else
				lo = mid
			end
		end
		local vy = (lo + hi) / 2
		local _, p = Trajectory.landing(
			Trajectory.new(contact, Vector3.new(v.X, vy, v.Z), 0, nil, g, k),
			BallSim.floorContactY()
		)
		local ex, ez = land.X - p.X, land.Z - p.Z
		if math.abs(ex) + math.abs(ez) < 1e-4 then
			return Vector3.new(v.X, vy, v.Z)
		end
		v = Vector3.new(v.X + ex / time, 0, v.Z + ez / time)
	end
	error("aimAt did not converge")
end

local function touch(kind: string, team: string, t: number, extra: { [string]: any }?): any
	local e: { [string]: any } =
		{ ev = "touch", accepted = true, kind = kind, team = team, t = t, serve = false }
	for k, v in extra or {} do
		e[k] = v
	end
	return e
end

return function(test)
	test("A-164 step 4: LaneMix.lane bins straight / angled across / outward / out", function()
		local hl, hw = Court.halfLength(), Court.halfWidth()
		local c0 = Vector3.new(-2, CONTACT_Y, 0)
		local land, angle, angleBin, dir, depth, cell =
			LaneMix.lane(c0, aimAt(c0, Vector3.new(hl * 0.9, 0, 0), 0.6))
		expect.truthy(
			math.abs(land.X - hl * 0.9) < 0.01 and math.abs(land.Z) < 0.01,
			`lands on the aim ({land})`
		)
		expect.truthy(angle < 1, `straight: {angle}`)
		expect.equal(angleBin, "straight")
		expect.equal(dir, "centre", "a middle contact has no own sideline")
		expect.equal(depth, "deep")
		expect.equal(cell, "deep-C")

		local c1 = Vector3.new(-2, CONTACT_Y, hw * 0.6)
		local _, a1, b1, d1, dep1, cell1 =
			LaneMix.lane(c1, aimAt(c1, Vector3.new(hl * 0.3, 0, -hw * 0.6), 0.5))
		expect.truthy(a1 > 25, `sharp: {a1}`)
		expect.equal(b1, "sharp")
		expect.equal(d1, "across", "toward the other half of the width")
		expect.equal(dep1, "short")
		expect.equal(cell1, "short-L", "+X court: Z < -w/3 is L")

		local _, _, _, d2, _, cell2 = LaneMix.lane(c1, aimAt(c1, Vector3.new(hl * 0.6, 0, hw * 0.9), 0.5))
		expect.equal(d2, "outward", "toward the contact's own sideline")
		expect.equal(cell2, "mid-R")

		local _, _, _, _, dep3, cell3 = LaneMix.lane(c0, aimAt(c0, Vector3.new(hl + 3, 0, 0), 0.7))
		expect.equal(dep3, "out")
		expect.equal(cell3, "out")
	end)

	test("A-164 step 4: the width third is seen from the defence (mirrored by the court's side)", function()
		local hl, hw = Court.halfLength(), Court.halfWidth()
		local cA = Vector3.new(-2, CONTACT_Y, 0)
		local cB = Vector3.new(2, CONTACT_Y, 0)
		local _, _, _, _, _, onPlus = LaneMix.lane(cA, aimAt(cA, Vector3.new(hl * 0.5, 0, -hw * 0.8), 0.5))
		local _, _, _, _, _, onMinus = LaneMix.lane(cB, aimAt(cB, Vector3.new(-hl * 0.5, 0, hw * 0.8), 0.5))
		expect.equal(onPlus, "mid-L")
		expect.equal(onMinus, "mid-L", "the mirrored aim on the other court is the same third")
	end)

	test("A-164 step 4: LaneMix.rows pairs each non-serve Spike with its outcome", function()
		local hl = Court.halfLength()
		local c = Vector3.new(-2, CONTACT_Y, 0)
		local v = aimAt(c, Vector3.new(hl * 0.5, 0, 0), 0.5)
		local cv, vv = { c.X, c.Y, c.Z }, { v.X, v.Y, v.Z }
		local events = {
			{ ev = "rally" },
			touch("Spike", "A", 1, { serve = true, contact = cv, v0 = vv }), -- a jump serve: skipped
			touch("Receive", "B", 2),
			touch("Set", "B", 3),
			touch("Spike", "B", 4, { contact = cv, v0 = vv, accepted = false }), -- rejected: skipped
			touch("Spike", "B", 4.1, { contact = cv, v0 = vv }),
			{ ev = "point", team = "B" }, -- a clean kill
			{ ev = "rally" },
			touch("Spike", "A", 6, { contact = cv, v0 = vv }),
			touch("Block", "B", 6.2, { v0 = { 10, 5, 0 } }), -- a wipe (leaves upward)
			{ ev = "point", team = "A" }, -- off the block: the hitter's point
			{ ev = "rally" },
			touch("Spike", "A", 8, { contact = cv, v0 = vv }),
			touch("Dive", "B", 8.4),
			touch("Set", "B", 9),
			{ ev = "point", team = "A" },
		}
		local rows = LaneMix.rows(events)
		expect.equal(#rows, 3, "serve and rejected spike skipped")
		expect.truthy(rows[1].kill and not rows[1].blockTouch and rows[1].wipe == nil, "clean kill")
		expect.truthy(rows[2].kill and rows[2].blockTouch and rows[2].wipe == true, "off-block kill, wiped")
		expect.truthy(rows[3].dug and not rows[3].kill, "dug")
		expect.equal(rows[1].cell, "mid-C")
	end)

	test("A-164 step 4: LaneMix.collapse", function()
		local one = {}
		for _ = 1, 5 do
			table.insert(one, { cell = "short-L" } :: any)
		end
		local share, h = LaneMix.collapse(one)
		expect.equal(share, 1)
		expect.near(h, 0, 1e-12)
		local even = {}
		for _, c in LaneMix.CELLS do
			table.insert(even, { cell = c } :: any)
		end
		local s2, h2 = LaneMix.collapse(even)
		expect.near(s2, 1 / #LaneMix.CELLS, 1e-12)
		expect.near(h2, 1, 1e-12)
	end)
end
