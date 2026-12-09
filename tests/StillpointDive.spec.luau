--!strict
-- T-092 slice 1: the Stillpoint map models a defender who is mid-dive at the freeze. A diver has only its dive box
-- (TouchMath.diveBox at DiveMath.predictedRoot, facing the dive direction), and only while DiveMath.inHitWindow holds at
-- the ball's time on the pick flight's clock (0 = the unfreeze). Rows: the coverage table against a fine brute-force
-- sweep, the window edges, a diver keeps no receive / block box, and the payload validation table (parseDive /
-- defendersFromPayload).
-- R-152: a player diver's `start` is the lowered dive root (DiveMath.diveRootY); rows for the helper, a path the standing
-- root's box would cover but the lowered one misses, the brute force at the lowered start, and the server's fill.

local fs = require("@lune/fs")
local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local DiveMath = require("../src/shared/DiveMath")
local StillpointMath = require("../src/shared/StillpointMath")
local Trajectory = require("../src/shared/Trajectory")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local SIDE_A = -1
local CONTACT = Vector3.new(-3, 13, 0)
local STAND_Y = 3
local GRAVITY = { g = 196.2, w = 0.3, c = 0.5 }

local function window(): number
	return Tune.get("Dive.Duration") + Tune.get("Dive.HitWindowAfter")
end

-- A defender on side B, diving along +Z from `start`, `from` s from the unfreeze (negative = under way).
local function diver(
	start: Vector3,
	from: number,
	extra: { block: boolean?, receive: boolean? }?
): StillpointMath.Defender
	local e = extra or {}
	return {
		root = CFrame.lookAt(start, start - Vector3.xAxis),
		block = e.block == true,
		receive = e.receive == true,
		hitboxMult = 1,
		dive = { from = from, dir = Vector3.zAxis, start = start },
	}
end

-- Brute force: does the path to the cell, swept in `n` steps, touch the dive box (grown by `grow`) at a step whose
-- time is inside the hit window?
local function bruteHits(
	traj: Trajectory.Trajectory,
	flight: number,
	d: StillpointMath.Defender,
	grow: number,
	n: number
): boolean
	local v = d.dive :: StillpointMath.DiveView
	local prev = Trajectory.positionAt(traj, traj.t0)
	for i = 1, n do
		local ta, tb = flight * (i - 1) / n, flight * i / n
		local p = Trajectory.positionAt(traj, traj.t0 + tb)
		local tm = (ta + tb) / 2
		if DiveMath.inHitWindow(tm, v.from) then
			local root = DiveMath.predictedRoot(v.start, v.dir, tm - v.from)
			local shape = TouchMath.hitShape("Dive", CFrame.lookAt(root, root + v.dir), 1)
			if TouchMath.segmentHitsShape(prev, p, shape, BallSim.radius() + grow) then
				return true
			end
		end
		prev = p
	end
	return false
end

local CELL = Config.Techniques.Stillpoint.CellSize

local function coverageOf(defs: { StillpointMath.Defender }): { StillpointMath.Cell }
	return StillpointMath.coverage(CONTACT, SIDE_A, 1, defs, CELL)
end

return function(test)
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	test = require("./SpikePre226")(test, {
		"T-092: a diver mid-lunge covers exactly the cells its moving dive box meets in its hit window",
		"T-229 mutation: a map holding the diver's box at its start fails the mid-lunge row",
	})
	-- The mid-lunge row as a function of the diver's start on the floor (x, z; T-229: the pinned row keeps (12, -4) on the
	-- pre-T-226 spike).
	local function midLungeRow(x: number, z: number)
		do
			-- R-152: the lowered player dive root (2.2) too, at one lunge phase
			local lowY = DiveMath.diveRootY(STAND_Y, 2)
			for _, case in { { STAND_Y, -0.1 }, { STAND_Y, -0.25 }, { STAND_Y, 0 }, { lowY, -0.1 } } do
				local start = Vector3.new(x, case[1], z)
				local from = case[2]
				local d = diver(start, from)
				local cells = coverageOf({ d })
				local blue, red, mismatch = 0, 0, 0
				for _, c in cells do
					if c.covered then
						blue += 1
						expect.equal(c.reason, "dive", "the only box is the dive box")
						-- blue: the real path meets the box grown by a hair (sag slack)
						if
							not bruteHits(c.traj :: Trajectory.Trajectory, c.flight :: number, d, 0.06, 600)
						then
							mismatch += 1
						end
					else
						red += 1
						-- red: the real path misses the box shrunk by a hair
						if bruteHits(c.traj :: Trajectory.Trajectory, c.flight :: number, d, -0.06, 600) then
							mismatch += 1
						end
					end
				end
				print(
					`  start y {start.Y} from {from}: {blue} dive cells, {red} red, {mismatch} mismatches vs brute force`
				)
				expect.truthy(blue > 0, `from {from}: some dive cells`)
				expect.truthy(red > 0, `from {from}: some red cells`)
				expect.equal(mismatch, 0, `from {from}: map = brute force`)
			end
		end
	end
	test(
		"T-092: a diver mid-lunge covers exactly the cells its moving dive box meets in its hit window",
		function()
			midLungeRow(12, -4)
		end,
		{ slow = true }
	)
	-- T-229 live twin. Scan (start x 12 .. 44 step 4 x z -12 / -4 / 4, the four lunge cases' dive / red cells counted;
	-- 4:5x PM Dec 6): on the T-226 spike the lowered diver at (12, -4) is under every path (0 dive cells, the ball is
	-- still high 15 studs past the net); every start from x 16 to x 40, at each z, has dive and red cells in all four
	-- cases (x 44 z 4 loses the -0.25 lunge). The twin takes (20, -4), interior; the brute force runs on it as above.
	test(
		"T-092: a diver mid-lunge covers exactly the cells its moving dive box meets in its hit window (live ball)",
		function()
			midLungeRow(20, -4)
		end,
		{ slow = true }
	)
	-- T-229 mutant: the map holds a diver's box where the dive starts (StillpointMath.offsetAt 0 for a diver: no lunge)
	-- -> the box the map tests is not the moving box the brute force sweeps; fails the pinned row and the twin. (Ignoring
	-- the hit window instead changes nothing here: every spike reaches side B well inside the window.)
	local function noLungeMutant(x: number, z: number)
		local real = StillpointMath.offsetAt
		StillpointMath.offsetAt = function(d, dt)
			if d.dive then
				return Vector3.zero
			end
			return real(d, dt)
		end
		local ok = pcall(midLungeRow, x, z)
		StillpointMath.offsetAt = real
		expect.equal(ok, false, "the mid-lunge row fails with the box held at the dive's start")
	end
	test("T-229 mutation: a map holding the diver's box at its start fails the mid-lunge row", function()
		noLungeMutant(12, -4)
	end, { slow = true })
	test(
		"T-229 mutation: a map holding the diver's box at its start fails the mid-lunge row (live ball)",
		function()
			noLungeMutant(20, -4)
		end,
		{ slow = true }
	)

	test(
		"T-092: the lunge moves the box: a mid-lunge diver covers cells its standing box would not",
		function()
			local start = Vector3.new(12, STAND_Y, -4)
			local moving = coverageOf({ diver(start, -0.1) })
			local endRoot = DiveMath.predictedRoot(start, Vector3.zAxis, 10)
			local far = 0
			for _, c in moving do
				if c.covered and c.pos.Z > start.Z + 4 then
					far += 1
				end
			end
			print(`  dive cells past z {start.Z + 4}: {far} (lunge end z {endRoot.Z})`)
			expect.truthy(far > 0, "cells along the lunge, away from the start")
		end
	)

	test("T-092: cells reached after the window closes are red; a passed window covers nothing", function()
		local start = Vector3.new(12, STAND_Y, -4)
		-- window ends 0.05 s after the unfreeze: no spike reaches side B that soon
		for _, from in { 0.05 - window(), -1, -5 } do
			local cells = coverageOf({ diver(start, from) })
			local blue = 0
			for _, c in cells do
				if c.covered then
					blue += 1
				end
			end
			expect.truthy(#cells > 0, "cells drawn")
			expect.equal(blue, 0, `from {from}: no cell covered`)
		end
	end)

	test("T-092: a dive starting after the ball has passed covers nothing", function()
		local cells = coverageOf({ diver(Vector3.new(12, STAND_Y, -4), 3) })
		for _, c in cells do
			expect.equal(c.covered, false, "covered before the dive starts")
		end
	end)

	test("T-092: a diver has no receive box and no block box", function()
		local d = diver(Vector3.new(12, STAND_Y, -4), -0.1, { block = true, receive = true })
		local prepared = StillpointMath.prepare({ d })
		expect.equal(#prepared, 1, "one defender")
		expect.equal(#prepared[1].boxes, 1, "one box")
		expect.equal(prepared[1].boxes[1].kind, "dive", "the dive box")
		-- the same defender without the dive keeps both
		local plain = table.clone(d)
		plain.dive = nil
		local kinds = {}
		for _, b in StillpointMath.prepare({ plain })[1].boxes do
			table.insert(kinds, b.kind)
		end
		expect.equal(table.concat(kinds, ","), "block,receive", "non-diver boxes")
	end)

	test("T-092: offsetAt follows the lunge (0 before the start, Distance after the end)", function()
		local start = Vector3.new(12, STAND_Y, -4)
		local p = StillpointMath.prepare({ diver(start, -0.1) })[1]
		local atZero = DiveMath.predictedRoot(start, Vector3.zAxis, 0.1)
		expect.truthy((p.pos - atZero).Magnitude < 1e-9, "box built at the lunge root at the unfreeze")
		for _, dt in { -0.5, -0.1, 0, 0.05, 0.2, 0.25, 1 } do
			local want = DiveMath.predictedRoot(start, Vector3.zAxis, dt + 0.1)
			local got = p.pos + StillpointMath.offsetAt(p, dt)
			expect.truthy((got - want).Magnitude < 1e-9, `dt {dt}`)
		end
	end)

	test("T-092: parseDive validation table", function()
		local good = { at = 10, dir = Vector3.new(0, 0, 1), start = Vector3.new(5, 3, 2) }
		local v = StillpointMath.parseDive(good, 10.25)
		expect.truthy(v, "good")
		local dv = v :: StillpointMath.DiveView
		expect.truthy(math.abs(dv.from + 0.25) < 1e-12, "from = at - gameT")
		expect.equal(dv.start, good.start, "start")
		local nan = 0 / 0
		local bad: { [string]: any } = {
			["not a table"] = 5,
			["at missing"] = { dir = good.dir, start = good.start },
			["at string"] = { at = "1", dir = good.dir, start = good.start },
			["at NaN"] = { at = nan, dir = good.dir, start = good.start },
			["at inf"] = { at = math.huge, dir = good.dir, start = good.start },
			["dir missing"] = { at = 10, start = good.start },
			["dir table"] = { at = 10, dir = { X = 1 }, start = good.start },
			["dir zero"] = { at = 10, dir = Vector3.zero, start = good.start },
			["dir long"] = { at = 10, dir = Vector3.new(0, 0, 2), start = good.start },
			["dir vertical"] = { at = 10, dir = Vector3.new(0, 1, 0), start = good.start },
			["dir tilted"] = { at = 10, dir = Vector3.new(0.6, 0.1, 0.79), start = good.start },
			["dir NaN"] = { at = 10, dir = Vector3.new(nan, 0, 1), start = good.start },
			["start missing"] = { at = 10, dir = good.dir },
			["start NaN"] = { at = 10, dir = good.dir, start = Vector3.new(1, nan, 0) },
			["start inf"] = { at = 10, dir = good.dir, start = Vector3.new(math.huge, 3, 0) },
		}
		for name, payload in bad do
			expect.equal(StillpointMath.parseDive(payload, 10), nil, name)
		end
		local slightly =
			StillpointMath.parseDive({ at = 1, dir = Vector3.new(0.6, 0, 0.8005), start = good.start }, 1)
		expect.truthy(slightly, "unit within 1e-3")
		expect.truthy(
			math.abs((slightly :: StillpointMath.DiveView).dir.Magnitude - 1) < 1e-6,
			"re-normalised"
		)
	end)

	test("T-092: defendersFromPayload carries a valid dive and drops a bad one (entry kept)", function()
		local base = {
			pos = Vector3.new(12, STAND_Y, -4),
			vel = Vector3.zero,
			airborne = true,
			block = false,
			standY = STAND_Y,
		}
		local withDive = table.clone(base) :: any
		withDive.dive = { at = 4.9, dir = Vector3.zAxis, start = Vector3.new(12, STAND_Y, -5) }
		local badDive = table.clone(base) :: any
		badDive.dive = { at = 4.9, dir = Vector3.new(0, 0, 3), start = Vector3.new(12, STAND_Y, -5) }
		local list = StillpointMath.defendersFromPayload({ a = withDive, b = badDive }, SIDE_A, 5, GRAVITY)
		expect.equal(#list, 2, "both entries kept")
		local a, b = list[1], list[2]
		expect.truthy(a.dive, "valid dive carried")
		expect.truthy(
			math.abs((a.dive :: StillpointMath.DiveView).from + 0.1) < 1e-9,
			"from on the pick clock"
		)
		expect.equal(a.receive, false, "diver: no receive")
		expect.equal(b.dive, nil, "bad dive dropped")
		expect.equal(b.receive, false, "still airborne: no receive")
		expect.equal(#StillpointMath.prepare({ b }), 0, "bad-dive entry covers nothing")
	end)
	test(
		"R-152: DiveMath.diveRootY lowers the root by standingHip x (1 - Anim.DiveHipHeightScale)",
		function()
			expect.truthy(math.abs(DiveMath.diveRootY(3, 2) - 2.2) < 1e-9, "(3, 2) -> 2.2")
			expect.equal(DiveMath.diveRootY(3, 0), 3, "(3, 0) -> 3")
			expect.truthy(
				math.abs(DiveMath.diveRootY(5, 4) - (5 - 4 * (1 - Config.Anim.DiveHipHeightScale))) < 1e-9,
				"(5, 4)"
			)
		end
	)

	test(
		"R-152: a flat path at ball-centre y 2.8 over the box's far half: blue at the standing start, red lowered",
		function()
			-- A near-flat fast ball crossing the dive box along X at z = start + 3 (the box spans z start - 1 ... start + 4
			-- along the dive), 0.04 s after the unfreeze (the dive starts at the unfreeze).
			local function reasonAt(startY: number): string?
				local start = Vector3.new(12, startY, -4)
				local traj = Trajectory.new(Vector3.new(8, 2.8, -1), Vector3.new(100, 0, 0), 0, nil, 1e-6)
				return StillpointMath.pathCoveredByPrepared(
					traj,
					StillpointMath.prepare({ diver(start, 0) }),
					64,
					0.1
				)
			end
			expect.equal(reasonAt(STAND_Y), "dive", "standing start Y 3: the box reaches y 3.25")
			expect.equal(
				reasonAt(DiveMath.diveRootY(STAND_Y, 2)),
				nil,
				"lowered start Y 2.2: the box reaches y 2.45"
			)
			-- a path at y 2.2 is inside both
			local low = Trajectory.new(Vector3.new(8, 2.2, -1), Vector3.new(100, 0, 0), 0, nil, 1e-6)
			local start = Vector3.new(12, DiveMath.diveRootY(STAND_Y, 2), -4)
			expect.equal(
				StillpointMath.pathCoveredByPrepared(
					low,
					StillpointMath.prepare({ diver(start, 0) }),
					64,
					0.1
				),
				"dive",
				"y 2.2 path, lowered box"
			)
		end
	)

	test("R-152: the server sends a player diver's start at the lowered dive root (source rows)", function()
		local ts = fs.readFile("src/server/Services/TechniqueService.luau")
		local fill = string.match(ts, "local function playerDive%(.-\nend\n")
		expect.truthy(fill ~= nil, "playerDive found")
		local body = fill :: string
		expect.truthy(
			string.find(body, "Vector3.new(s.X, DiveMath.diveRootY(standY, hip), s.Z)", 1, true) ~= nil,
			"start.Y = DiveMath.diveRootY(standY, hip)"
		)
		expect.truthy(
			string.find(ts, "playerDive(h.player, gameT, standY, hip)", 1, true) ~= nil,
			"freezeDefenders passes the standing root height and hip"
		)
		expect.truthy(
			string.find(ts, "return TouchMath.standingRootY(hip, root.Size.Y / 2), hip", 1, true) ~= nil,
			"standingY returns the server's standing HipHeight (R-245: the shared TouchMath.standingRootY)"
		)
		local touch = fs.readFile("src/server/Services/TouchService.luau")
		expect.truthy(
			string.find(
				touch,
				"function TouchService:DiveStart(player: Actor, diveAt: number): Vector3?",
				1,
				true
			) ~= nil,
			"DiveStart: the sample at diveAt only (no unreachable trace-back)"
		)
		expect.truthy(
			string.find(
				touch,
				"-- R-073: how many blocks the continuous resolve found after the acceptance (since the server started).\nfunction TouchService:LateBlockCount",
				1,
				true
			) ~= nil,
			"the R-073 comment sits above LateBlockCount again"
		)
	end)
end
