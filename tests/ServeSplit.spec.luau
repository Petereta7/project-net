--!strict
-- T-102 part 3 step 2 (Q-043 item 2): tests/ServeSplit, the serve -> side-out diagnosis behind tools/serve_split.

local BallSim = require("../src/shared/BallSim")
local BotServe = require("../src/shared/BotServe")
local BotTeam = require("../src/shared/BotTeam")
local MatchRecord = require("./MatchRecord")
local ServeSplit = require("./ServeSplit")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local function arr(v: Vector3): { number }
	return { v.X, v.Y, v.Z }
end

local HEADER = {
	ev = "header",
	teams = {
		A = { { id = 1, role = "outside", slot = 1 }, { id = 2, role = "middle", slot = 2 } },
		B = { { id = 101, role = "outside", slot = 1 }, { id = 102, role = "setter", slot = 2 } },
	},
}
local CONTACT = Vector3.new(-63.8, 5.25, 0)
local V0 = Vector3.new(100, 40, -10)
-- Snap roots in header order: A1, A2, B101, B102.
local ROOTS = { { -65, 3, 0 }, { -10, 3, 0 }, { 40, 3, 10 }, { 30, 3, -12 } }

local function serve(t: number): any
	return {
		ev = "touch",
		accepted = true,
		serve = true,
		kind = "Serve",
		team = "A",
		who = 1,
		t = t,
		contact = arr(CONTACT),
		v0 = arr(V0),
	}
end

local function touch(t: number, team: string, who: number, kind: string, contact: Vector3): any
	return {
		ev = "touch",
		accepted = true,
		serve = false,
		kind = kind,
		team = team,
		who = who,
		t = t,
		contact = arr(contact),
		v0 = { 0, 10, 0 },
	}
end

-- Rally 1: serve, B101 receives, B102 sets on the setter target, B101 spikes to the short pin corner, B wins (a kill).
-- Rally 2: serve, A wins with no receiving touch (an ace). Rally 3: serve, B wins with no receiving touch (an error).
local function events(): { any }
	local setter = BotTeam.setterTarget(1)
	return {
		HEADER,
		{ ev = "rally", t = 0 },
		{ ev = "snap", t = 0.5, roots = ROOTS },
		{ ev = "decision", action = "serve", bot = 1, params = { aim = { 0.8, 0.6, 0 } } },
		serve(1),
		touch(2, "B", 101, "Receive", Vector3.new(36, 4, 7)),
		touch(3, "B", 102, "Set", Vector3.new(setter.X, 6, setter.Z)),
		touch(4, "B", 101, "Spike", Vector3.new(7, 17, 20)),
		{ ev = "digreach", t = 4, landPos = { -5, 0.75, -25 } },
		{ ev = "point", t = 4.5, team = "B" },
		{ ev = "rally", t = 5 },
		serve(6),
		{ ev = "point", t = 7, team = "A" },
		{ ev = "rally", t = 8 },
		serve(9),
		{ ev = "point", t = 10, team = "B" },
	}
end

return function(test)
	test(
		"ServeSplit: the landing is the serve's own Serve-feel trajectory to the floor, zone and flight from it",
		function()
			local recs = ServeSplit.records(events())
			expect.equal(#recs, 3)
			local g, k = BallSim.feelFor("Serve")
			local landT, land =
				Trajectory.landing(Trajectory.new(CONTACT, V0, 1, nil, g, k), BallSim.floorContactY())
			local r = recs[1]
			expect.vecNear(r.land, land, 1e-9)
			expect.near(r.flight, landT - 1, 1e-9)
			expect.equal(r.zone, BotServe.zone(land, 1))
			expect.equal(r.style, "floater")
			expect.near(r.aimPitch :: number, math.deg(math.atan2(0.6, 0.8)), 1e-6)
			expect.truthy(
				r.netY ~= nil and (r.netY :: number) > CONTACT.Y,
				"crosses the net above the contact"
			)
		end
	)

	test(
		"ServeSplit: receiver, moved, seam gap, pass quality and the first-ball attack come from the right touches",
		function()
			local r = ServeSplit.records(events())[1]
			expect.equal(r.firstKind, "Receive")
			expect.equal(r.receiver, 101)
			expect.equal(r.receiverRole, "outside")
			expect.near(r.firstDt :: number, 1, 1e-9)
			expect.near(r.moved :: number, math.sqrt(4 * 4 + 3 * 3), 1e-9) -- root (40, 10) -> contact (36, 7)
			local d1 = math.sqrt((40 - r.land.X) ^ 2 + (10 - r.land.Z) ^ 2)
			local d2 = math.sqrt((30 - r.land.X) ^ 2 + (-12 - r.land.Z) ^ 2)
			expect.near(r.nearest :: number, math.min(d1, d2), 1e-9)
			expect.near(r.seamGap :: number, math.abs(d1 - d2), 1e-9)
			-- The pass is read at the receiving team's NEXT touch (the set on the target = 1), not at the reception itself.
			expect.near(r.passQ :: number, 1, 1e-9)
			expect.equal(r.attackerRole, "outside")
			expect.equal(r.attackResult, "kill")
			expect.vecNear(r.attackLand :: Vector3, Vector3.new(-5, 0.75, -25), 1e-9)
			expect.equal(ServeSplit.attackLandBin(r), "short pin corner")
			expect.truthy(r.sideOut and not r.ace and not r.err)
		end
	)

	test(
		"ServeSplit: no receiving touch = an ace for the serving team, a serve error for the receivers",
		function()
			local recs = ServeSplit.records(events())
			expect.truthy(recs[2].ace and not recs[2].err and not recs[2].sideOut, "rally 2 is an ace")
			expect.truthy(recs[3].err and not recs[3].ace and recs[3].sideOut, "rally 3 is a serve error")
			expect.equal(recs[2].passQ, nil)
			expect.equal(ServeSplit.attackBin(recs[2]), "(no reception)")
		end
	)

	test(
		"ServeSplit: a serving-team touch after the attack = dug / block; the ball back to the server first = no first attack",
		function()
			local ev = events()
			-- Rally 1: the serving team digs the spike (before the point) -> "dug".
			table.insert(ev, 10, touch(4.2, "A", 2, "Dive", Vector3.new(-5, 2, -25)))
			local r = ServeSplit.records(ev)[1]
			expect.equal(r.attackResult, "dug")
			local ev2 = events()
			table.insert(ev2, 10, touch(4.2, "A", 2, "Block", Vector3.new(-1, 14, 20)))
			expect.equal(ServeSplit.records(ev2)[1].attackResult, "block")
			-- The serving team plays it before any receiving attack: the later spike is not a first-ball attack.
			local ev3 = events()
			table.insert(ev3, 8, touch(3.5, "A", 2, "Receive", Vector3.new(-20, 3, 0)))
			local r3 = ServeSplit.records(ev3)[1]
			expect.equal(r3.attackerRole, nil)
			expect.equal(ServeSplit.attackBin(r3), "(no first attack)")
		end
	)

	test(
		"ServeSplit: split rows count and share per bin; repeats groups by the serve and reads the modal cell",
		function()
			local recs = ServeSplit.records(events())
			local rows = ServeSplit.split(recs, function(r)
				return if r.ace then "ace" else "other"
			end)
			expect.equal(#rows, 2)
			expect.equal(rows[1].label, "ace")
			expect.equal(rows[1].n, 1)
			expect.near(rows[1].sideOut, 0, 1e-12)
			expect.equal(rows[2].n, 2)
			expect.near(rows[2].sideOut, 1, 1e-12)
			expect.near(rows[2].err, 0.5, 1e-12)
			local only = ServeSplit.split(recs, ServeSplit.depth, function(r)
				return r.ace
			end)
			expect.equal(#only, 1)
			expect.equal(only[1].n, 1)
			local lines = ServeSplit.lines("t", rows)
			expect.equal(#lines, 5)
			-- Same serve, same attack cell twice -> 1 group, share 1; then a different cell -> share 2/3.
			local a = table.clone(recs[1])
			local b = table.clone(recs[1])
			local n, groups, share = ServeSplit.repeats({ a, b })
			expect.equal(n, 2)
			expect.equal(groups, 1)
			expect.near(share, 1, 1e-12)
			local c = table.clone(recs[1])
			c.attackLand = Vector3.new(30, 0.75, 0)
			n, groups, share = ServeSplit.repeats({ a, b, c })
			expect.equal(n, 3)
			expect.equal(groups, 1)
			expect.near(share, 2 / 3, 1e-12)
			-- A different launch is a different serve.
			local d = table.clone(recs[1])
			d.v0 = V0 + Vector3.new(5, 0, 0)
			_, groups = ServeSplit.repeats({ a, d })
			expect.equal(groups, 2)
		end
	)

	test(
		"ServeSplit: on a real short MatchSim log every record has one outcome and floaters land in the court's frame",
		function()
			local rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = 3 }, 4, "test")
			assert(rec.err == nil, rec.err)
			local evs = MatchRecord.decodeAll(rec.lines)
			local points = 0
			for _, e in evs do
				if e.ev == "point" then
					points += 1
				end
			end
			local recs = ServeSplit.records(evs)
			expect.truthy(#recs >= 1 and #recs <= points, `{#recs} records for {points} points`)
			for _, r in recs do
				local outcomes = (if r.ace then 1 else 0) + (if r.err then 1 else 0)
				expect.truthy(outcomes <= 1)
				expect.truthy(r.flight > 0 and r.flight < 3, `flight {r.flight}`)
				expect.truthy((r.land.X < 0) ~= (r.contact.X < 0), "the serve lands on the other side")
				if r.firstKind then
					expect.truthy(
						r.passQ ~= nil,
						"a reception always gets a pass quality (0 if the next touch isn't theirs)"
					)
				end
			end
		end
	)
end
