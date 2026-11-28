--!strict
-- T-099 part 1: the conceded-point heat map — HeatMap (frame, grid, top, breakdown, decay), HeatMapLog (a synthetic
-- MatchLog -> the exact grid, mirroring, how each point was scored, the breakdown fields, read-but-uncovered),
-- AttackProbe.defenders, BotBrain.preDiveFate, and a recorded match end to end.

local AttackProbe = require("../src/shared/AttackProbe")
local BotBrain = require("../src/shared/BotBrain")
local HeatMap = require("../src/shared/HeatMap")
local HeatMapLog = require("./HeatMapLog")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

local function header(): any
	local function team(base: number): { any }
		local roles = { "setter", "outside", "middle", "opposite", "outside", "middle" }
		local out = {}
		for i, r in roles do
			out[i] = { id = base + i, role = r, slot = i }
		end
		return out
	end
	return { ev = "header", seed = 7, teams = { A = team(0), B = team(100) } }
end

-- One rally: A serves, `hitterTeam`'s bot `hitter` spikes from `contact`, it lands at `land` (In) and the other
-- team concedes. The conceder read `readCell`; its defenders stood at `defenders` at contact.
local function rally(
	n: number,
	hitter: number,
	hitterTeam: string,
	contact: { number },
	land: { number },
	readCell: { number }?,
	defenders: { any }?,
	extra: { any }?
): { any }
	local conceder = if hitterTeam == "A" then "B" else "A"
	local t = n * 10
	local ev: { any } = {
		{ ev = "rally", n = n, t = t },
		{
			ev = "touch",
			who = 1,
			team = "A",
			kind = "Serve",
			serve = true,
			accepted = true,
			contact = { -63, 5, 0 },
			power = 130,
			t = t + 0.1,
		},
		{
			ev = "touch",
			who = 101,
			team = "B",
			kind = "Receive",
			accepted = true,
			contact = { 40, 3, 0 },
			power = 40,
			t = t + 0.6,
		},
	}
	if readCell then
		table.insert(ev, {
			ev = "read",
			team = conceder,
			hitter = hitter,
			cell = readCell,
			p = 0.3,
			lanes = 20,
			t = t + 1.0,
		})
	end
	table.insert(ev, {
		ev = "touch",
		who = hitter,
		team = hitterTeam,
		kind = "Spike",
		accepted = true,
		contact = contact,
		power = 140,
		t = t + 1.5,
	})
	table.insert(
		ev,
		{ ev = "attack", hitter = hitter, team = hitterTeam, jumpers = 1, defenders = defenders, t = t + 1.5 }
	)
	for _, e in extra or {} do
		table.insert(ev, e)
	end
	table.insert(ev, { ev = "land", pos = land, result = "In", side = conceder, t = t + 1.75 })
	table.insert(ev, { ev = "point", team = hitterTeam, reason = "In", t = t + 1.75, frame = 100 * n })
	return ev
end

local function log(rallies: { { any } }): { any }
	local out = { header() }
	for _, r in rallies do
		for _, e in r do
			table.insert(out, e)
		end
	end
	return out
end

return function(test)
	test("frame: team A depth = -x, lateral = z; team B mirrored (depth = x, lateral = -z)", function()
		local d, l = HeatMap.toFrame(-14, 16.5, "A")
		expect.near(d, 14, 1e-9)
		expect.near(l, 16.5, 1e-9)
		d, l = HeatMap.toFrame(14, -16.5, "B")
		expect.near(d, 14, 1e-9)
		expect.near(l, 16.5, 1e-9)
	end)

	test(
		"grid: 10-stud cells over a 61 x 61 half -> 6 x 6 (the last band 11 wide, no sliver), edges clamp in, outside is refused",
		function()
			local m = HeatMap.new(10)
			expect.equal(m.rows, 6)
			expect.equal(m.cols, 6)
			local d0, d1, l0, l1 = HeatMap.bounds(m, 6, 6)
			expect.near(d0, 50, 1e-9)
			expect.near(d1, 61, 1e-9)
			expect.near(l0, 19.5, 1e-9)
			expect.near(l1, 30.5, 1e-9)
			expect.equal(HeatMap.new(20).rows, 3) -- 61 / 20 = 3.05
			expect.equal(HeatMap.new(25).rows, 2) -- 61 / 25 = 2.44
			local r, c = HeatMap.cellOf(m, 14, 16.5)
			expect.equal(r, 2)
			expect.equal(c, 5)
			r, c = HeatMap.cellOf(m, 61, 30.5) -- on the baseline / sideline (lines are in)
			expect.equal(r, 6)
			expect.equal(c, 6)
			r, c = HeatMap.cellOf(m, 0, -30.5)
			expect.equal(r, 1)
			expect.equal(c, 1)
			expect.equal(HeatMap.cellOf(m, -0.1, 0), nil)
			expect.equal(HeatMap.cellOf(m, 61.1, 0), nil)
			expect.equal(HeatMap.cellOf(m, 10, 30.6), nil)
			expect.equal(HeatMap.add(m, { depth = 70, lateral = 0 }), false)
			expect.equal(m.total, 0)
		end
	)

	test("a synthetic log -> the exact grid, and team B's points mirror into the same cell", function()
		local events = log({
			-- B's outside (102) at z = -24 kills into A's half at (-14, 16.5): A frame (14, 16.5) -> row 2, col 5.
			rally(1, 102, "B", { 8, 16, -24 }, { -14, 0.75, 16.5 }),
			rally(2, 102, "B", { 8, 16, -24 }, { -15, 0.75, 17 }),
			-- A's opposite (4) mirrors it into B's half at (14, -16.5): B frame (14, 16.5) -> row 2, col 5.
			rally(3, 4, "A", { -8, 16, 24 }, { 14, 0.75, -16.5 }),
			-- A deep corner: (-58, 0.75, -29) -> A frame (58, -29) -> row 6, col 1.
			rally(4, 103, "B", { 8, 16, 2 }, { -58, 0.75, -29 }),
		})
		local parsed = HeatMapLog.parse(events)
		expect.equal(#parsed.points, 4)
		local maps = HeatMapLog.maps(parsed, 10)
		local ga, gb = HeatMap.grid(maps.A), HeatMap.grid(maps.B)
		for r = 1, 6 do
			for c = 1, 6 do
				local wantA = if r == 2 and c == 5 then 2 elseif r == 6 and c == 1 then 1 else 0
				local wantB = if r == 2 and c == 5 then 1 else 0
				expect.equal(ga[r][c], wantA)
				expect.equal(gb[r][c], wantB)
			end
		end
		expect.equal(maps.A.total, 3)
		expect.equal(maps.B.total, 1)
		local top = HeatMap.top(maps.A, 5)
		expect.equal(#top, 2)
		expect.equal(top[1].row, 2)
		expect.equal(top[1].col, 5)
		expect.equal(top[1].count, 2)
	end)

	test(
		"breakdown: hitter role + pin, how, shot, flight, speed, blockers, read distance / same cell, nearest defender, miss",
		function()
			local defenders = { { id = 1, pos = { -10, 3, 10 } }, { id = 2, pos = { -30, 3, 0 } } }
			local miss =
				{ ev = "miss", team = "A", reachable = true, reason = "late_start", studs = 1.5, t = 11.75 }
			local events = log({
				rally(1, 102, "B", { 8, 16, -24 }, { -14, 0.75, 16.5 }, { -16, 0, 18 }, defenders, { miss }),
			})
			local maps = HeatMapLog.maps(HeatMapLog.parse(events), 10)
			local b = HeatMap.breakdown(maps.A, 2, 5)
			expect.equal(b.count, 1)
			-- 102 is B's outside; z = -24 is B's right (B faces -X, its right is -Z).
			expect.equal(b.hitter, "outside right")
			expect.near(b.hitterShare, 1, 1e-9)
			expect.equal(b.how, "spike")
			expect.equal(b.shot, "cross") -- dz 40.5 over dx 22: ~61 degrees off straight
			expect.near(b.flight :: number, 0.25, 1e-9)
			expect.equal(b.speed, 140)
			expect.equal(b.blockers, 1)
			expect.near(b.readDist :: number, math.sqrt(4 + 2.25), 1e-9)
			expect.near(b.readSameShare :: number, 1, 1e-9)
			expect.near(b.nearest :: number, math.sqrt(16 + 6.5 ^ 2), 1e-9)
			expect.near(b.reachableShare :: number, 1, 1e-9)
			expect.equal(b.missReason, "late_start")
			local kills, same, share = HeatMapLog.readButUncovered(maps.A)
			expect.equal(kills, 1)
			expect.equal(same, 1)
			expect.near(share, 1, 1e-9)
		end
	)

	test(
		"shot and pin: straight down the sideline is line, a read cell elsewhere is not the same cell",
		function()
			local events = log({
				rally(1, 102, "B", { 8, 16, 24 }, { -14, 0.75, 22 }, { -40, 0, -10 }),
			})
			local parsed = HeatMapLog.parse(events)
			local p: any = parsed.points[1]
			expect.equal(p.shot, "line")
			expect.equal(p.pin, "left") -- z = +24 is B's left
			local maps = HeatMapLog.maps(parsed, 10)
			expect.equal(p.readSame, false)
			local kills, same = HeatMapLog.readButUncovered(maps.A)
			expect.equal(kills, 1)
			expect.equal(same, 0)
			expect.equal(HeatMapLog.pinOf(-8, 2, "A"), "middle")
			expect.equal(HeatMapLog.shotOf("Feint", { 0, 0, 0 }, { 1, 0, 1 }), "tip")
		end
	)

	test(
		"how: ace, block kill, touched, blockout, error, fault; only in-half ones are on the grid",
		function()
			local h = header()
			local events: { any } = { h }
			local function add(list: { any })
				for _, e in list do
					table.insert(events, e)
				end
			end
			-- ace: A's serve lands in B's half untouched.
			add({
				{ ev = "rally", n = 1 },
				{
					ev = "touch",
					who = 1,
					team = "A",
					kind = "Serve",
					serve = true,
					accepted = true,
					contact = { -63, 5, 0 },
					power = 130,
					t = 0.1,
				},
				{ ev = "land", pos = { 50, 0.75, 0 }, result = "In", side = "B", t = 1 },
				{ ev = "point", team = "A", reason = "In", t = 1 },
			})
			-- block kill: B's spike, A's block (3) puts it down in B's half.
			add({
				{ ev = "rally", n = 2 },
				{
					ev = "touch",
					who = 102,
					team = "B",
					kind = "Spike",
					accepted = true,
					contact = { 5, 16, 0 },
					power = 140,
					t = 1,
				},
				{
					ev = "touch",
					who = 3,
					team = "A",
					kind = "Block",
					accepted = true,
					contact = { -1, 14, 0 },
					power = 80,
					t = 1.05,
				},
				{ ev = "land", pos = { 5, 0.75, 3 }, result = "In", side = "B", t = 1.3 },
				{ ev = "point", team = "A", reason = "In", t = 1.3 },
			})
			-- touched: B's spike, A's dig (5) drops in A's half.
			add({
				{ ev = "rally", n = 3 },
				{
					ev = "touch",
					who = 102,
					team = "B",
					kind = "Spike",
					accepted = true,
					contact = { 5, 16, 0 },
					power = 140,
					t = 1,
				},
				{
					ev = "touch",
					who = 5,
					team = "A",
					kind = "Receive",
					accepted = true,
					contact = { -30, 3, 0 },
					power = 40,
					t = 1.2,
				},
				{ ev = "land", pos = { -35, 0.75, 4 }, result = "In", side = "A", t = 1.6 },
				{ ev = "point", team = "B", reason = "In", t = 1.6 },
			})
			-- blockout: B's spike off A's block goes out.
			add({
				{ ev = "rally", n = 4 },
				{
					ev = "touch",
					who = 102,
					team = "B",
					kind = "Spike",
					accepted = true,
					contact = { 5, 16, 0 },
					power = 140,
					t = 1,
				},
				{
					ev = "touch",
					who = 3,
					team = "A",
					kind = "Block",
					accepted = true,
					contact = { -1, 14, 0 },
					power = 80,
					t = 1.05,
				},
				{ ev = "land", pos = { -70, 0.75, 0 }, result = "Out", side = "A", t = 1.6 },
				{ ev = "point", team = "B", reason = "Out", t = 1.6 },
			})
			-- error: A's spike out.
			add({
				{ ev = "rally", n = 5 },
				{
					ev = "touch",
					who = 4,
					team = "A",
					kind = "Spike",
					accepted = true,
					contact = { -5, 16, 0 },
					power = 140,
					t = 1,
				},
				{ ev = "land", pos = { 70, 0.75, 0 }, result = "Out", side = "B", t = 1.4 },
				{ ev = "point", team = "B", reason = "Out", t = 1.4 },
			})
			-- fault: A's serve clock (no touch at all).
			add({ { ev = "rally", n = 6 }, { ev = "point", team = "B", reason = "ServeClock", t = 8 } })
			local parsed = HeatMapLog.parse(events)
			local hows = {}
			for _, p in parsed.points do
				table.insert(hows, `{p.team}:{p.how}`)
			end
			expect.equal(table.concat(hows, ","), "B:ace,B:block,A:touched,A:blockout,A:error,A:fault")
			expect.equal(parsed.offGrid.A.blockout, 1)
			expect.equal(parsed.offGrid.A.error, 1)
			expect.equal(parsed.offGrid.A.fault, 1)
			local maps = HeatMapLog.maps(parsed, 10)
			expect.equal(maps.A.total, 1)
			expect.equal(maps.B.total, 2)
			-- the touched point keeps the hitter (the winner's last touch before it)
			local touched: any = parsed.points[3]
			expect.equal(touched.hitterId, 102)
			expect.equal(touched.role, "outside")
		end
	)

	test("decay scales every weight and drops what falls under the floor", function()
		local m = HeatMap.new(10)
		HeatMap.add(m, { depth = 5, lateral = 0 })
		HeatMap.add(m, { depth = 5, lateral = 0 })
		HeatMap.add(m, { depth = 55, lateral = 0, w = 0.2 })
		HeatMap.decay(m, 0.5, 0.15)
		expect.near(m.total, 1, 1e-9)
		local g = HeatMap.grid(m)
		expect.near(g[1][4], 1, 1e-9)
		expect.equal(g[6][4], 0)
		expect.equal(#HeatMap.top(m, 5), 1)
	end)

	test("outputs: ASCII rows / SVG cells / JSON grid agree with the map", function()
		local events = log({ rally(1, 102, "B", { 8, 16, -24 }, { -14, 0.75, 16.5 }) })
		local parsed = HeatMapLog.parse(events)
		local maps = HeatMapLog.maps(parsed, 10)
		local lines = HeatMapLog.ascii(maps.A, "A")
		expect.equal(#lines, 3 + 6)
		expect.truthy(string.find(lines[5], "1", 9, true) ~= nil)
		local svg = HeatMapLog.svg(maps.A, "A")
		local _, rects = string.gsub(svg, "<rect ", "")
		expect.equal(rects, 1 + 36)
		expect.truthy(string.find(svg, ">NET<", 1, true) ~= nil)
		local j = HeatMapLog.json(maps.A, "A", parsed.offGrid.A)
		expect.equal(j.grid[2][5], 1)
		expect.equal(j.top[1].row, 2)
		expect.equal(j.readButUncovered.kills, 0)
		expect.equal(HeatMapLog.ramp(0), "#EFF6FC")
		expect.equal(HeatMapLog.ramp(1), "#08306B")
	end)

	test("AttackProbe.defenders: each body's root at the time (airborne on its arc), by id", function()
		local ground = Vector3.new(-5, BotBrain.STANDING_Y, 3)
		local list = AttackProbe.defenders({
			{
				id = 9,
				ground = Vector3.new(-20, BotBrain.STANDING_Y, 0),
				facing = Vector3.xAxis,
				held = false,
				mult = 1,
				zoneUntil = 0,
			} :: any,
			{
				id = 2,
				ground = ground,
				facing = Vector3.xAxis,
				air = { t0 = 1, start = ground, hvel = Vector3.zero, vy0 = 40, landAt = 1 },
				held = true,
				mult = 1,
				zoneUntil = 0,
			} :: any,
		}, 1.2)
		expect.equal(#list, 2)
		expect.equal(list[1].id, 2)
		expect.truthy(list[1].pos.Y > BotBrain.STANDING_Y + 1)
		expect.equal(list[2].id, 9)
		expect.near(list[2].pos.X, -20, 1e-9)
	end)

	test(
		"preDiveFate: kept by keepTask, the same dive, retimed, replaced; nil for anything not a pending pre-dive",
		function()
			local goal = Vector3.new(-20, 3, 5)
			local old: any = { kind = "predive", goal = goal, goalAt = 2, diveAt = 2, facing = Vector3.xAxis }
			expect.equal(
				BotBrain.preDiveFate(old, { kind = "base", goal = goal, goalAt = 0 } :: any, true),
				"kept"
			)
			expect.equal(BotBrain.preDiveFate(old, table.clone(old), false), "kept")
			local re = table.clone(old)
			re.diveAt = 2.1
			expect.equal(BotBrain.preDiveFate(old, re, false), "retimed")
			local moved = table.clone(re)
			moved.goal = goal + Vector3.new(2, 0, 0)
			expect.equal(BotBrain.preDiveFate(old, moved, false), "replaced")
			expect.equal(
				BotBrain.preDiveFate(old, { kind = "receive", goal = goal, goalAt = 2 } :: any, false),
				"replaced"
			)
			expect.equal(BotBrain.preDiveFate(old, nil, false), "replaced")
			expect.equal(
				BotBrain.preDiveFate(
					{ kind = "dive", goal = goal, goalAt = 2, diveAt = 2 } :: any,
					nil,
					false
				),
				nil
			)
			expect.equal(
				BotBrain.preDiveFate({ kind = "predive", goal = goal, goalAt = 2 } :: any, nil, false),
				nil
			)
			expect.equal(BotBrain.preDiveFate(nil, nil, true), nil)
		end
	)

	test(
		"a recorded match: every attack carries the 6 defenders, every point is parsed, pre-dive fates are logged",
		function()
			local rec = MatchRecord.record({ seed = 8500, fps = 60, difficulty = 1, teamSize = 6 } :: any, 12)
			expect.equal(rec.err, nil)
			local events = MatchRecord.decodeAll(rec.lines)
			local attacks, points, fates = 0, 0, 0
			for _, e in events do
				if e.ev == "attack" then
					attacks += 1
					expect.equal(#e.defenders, 6)
					for _, d in e.defenders do
						local team = if d.id > 100 then "B" else "A"
						expect.truthy(team ~= e.team)
					end
				elseif e.ev == "point" then
					points += 1
				elseif e.ev == "decision" and string.sub(e.action, 1, 8) == "predive_" then
					fates += 1
				end
			end
			expect.truthy(attacks > 0)
			local parsed = HeatMapLog.parse(events)
			expect.equal(#parsed.points, points)
			local maps = HeatMapLog.maps(parsed, 10)
			local off = 0
			for _, t in parsed.offGrid do
				for _, n in t do
					off += n
				end
			end
			expect.equal(maps.A.total + maps.B.total + off, points)
			-- the MatchLog round trip keeps the new fields
			expect.equal(
				MatchLog.decode(MatchLog.encode({ defenders = { { id = 1, pos = Vector3.new(1, 2, 3) } } })).defenders[1].pos[2],
				2
			)
			print(`  recorded 12 rallies: {attacks} attacks, {points} points, {fates} pre-dive fates`)
		end,
		{ slow = true }
	)
end
