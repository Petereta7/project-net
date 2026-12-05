--!strict
-- T-173 part 2: AttackProbe.netYaw / facingYaw (the attack event's facingYaw) and tests/AimCue (tools/aim_cue): the
-- hitter's facing yaw vs the spike's flat yaw, by difficulty.
-- Mutations (run by hand, both killed): netYaw's sign flipped (-n:Cross(d).Y) -> the netYaw row and both fixtures fail;
-- AimCue.records keeps commits across a "rally" event -> the commit-scope row fails.
local AimCue = require("./AimCue")
local AttackProbe = require("../src/shared/AttackProbe")
local BotBrain = require("../src/shared/BotBrain")
local MatchLog = require("../src/shared/MatchLog")
local MatchSim = require("./MatchSim")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

-- A flat direction `deg` degrees from the side's net normal, positive toward the side where n:Cross(d).Y > 0 (the
-- declared sign rule; q = yAxis x n gives n:Cross(q) = yAxis).
local function dirAt(side: number, deg: number): Vector3
	local n = BotBrain.netFacing(side)
	local q = Vector3.yAxis:Cross(n)
	local a = math.rad(deg)
	return n * math.cos(a) + q * math.sin(a)
end

local function arr(v: Vector3): { number }
	return { v.X, v.Y, v.Z }
end

local CONTACT = Vector3.new(-3, 10, 0)

-- One bot spike by A's hitter 7 at time t: optional aim_commit `lead` s before, the Spike touch (v0 at `spikeDeg`,
-- 60 studs/s flat + 10 down) and the attack event with `facing` (nil = no facingYaw field).
local function spike(out: { any }, t: number, spikeDeg: number, facing: number?, lead: number?, kind: string?)
	if lead then
		table.insert(out, { ev = "decision", bot = 7, action = "aim_commit", t = t - lead })
	end
	local v0 = dirAt(-1, spikeDeg) * 60 + Vector3.new(0, -10, 0)
	table.insert(out, {
		ev = "touch",
		accepted = true,
		serve = false,
		kind = kind or "Spike",
		team = "A",
		who = 7,
		t = t,
		contact = arr(CONTACT),
		v0 = arr(v0),
	})
	table.insert(
		out,
		{ ev = "attack", hitter = 7, team = "A", t = t, contact = arr(CONTACT), facingYaw = facing }
	)
end

-- Flag 1 at difficulty 1: five signed spikes (four agree, one wrong way), one near the normal (no sign row), a feint.
local function flagOneLog(): { any }
	local ev: { any } = { { ev = "header", difficulty = 1 }, { ev = "rally", t = 0 } }
	spike(ev, 1, 20, 20, 0.15)
	spike(ev, 2, -40, -30, 0.15)
	spike(ev, 3, 50, 30, 0.25)
	spike(ev, 4, -12, -12, 0.15)
	spike(ev, 5, 25, -10, nil) -- wrong way, no commit
	spike(ev, 6, 3, 3, 0.15) -- |spike| < 5: not signed
	spike(ev, 7, 30, 30, 0.15, "Feint") -- skipped
	return ev
end

return function(test)
	test(
		"netYaw: 0 along the normal, signed by n x d, mirrored per side; zero / NaN -> nil; facingYaw rounds to 0.1",
		function()
			for _, side in { -1, 1 } do
				expect.near(AttackProbe.netYaw(BotBrain.netFacing(side), side) :: number, 0, 1e-4)
				expect.near(AttackProbe.netYaw(dirAt(side, 20), side) :: number, 20, 1e-4)
				expect.near(AttackProbe.netYaw(dirAt(side, -50), side) :: number, -50, 1e-4)
				expect.near(
					math.abs(AttackProbe.netYaw(-BotBrain.netFacing(side), side) :: number),
					180,
					1e-4
				)
				-- the vertical part is ignored
				expect.near(
					AttackProbe.netYaw(dirAt(side, 33) * 5 + Vector3.new(0, -40, 0), side) :: number,
					33,
					1e-4
				)
			end
			-- one world direction reads opposite signs from the two sides' normals' frames only by the declared rule
			expect.near(AttackProbe.netYaw(Vector3.new(1, 0, 1), -1) :: number, -45, 1e-4)
			expect.near(AttackProbe.netYaw(Vector3.new(-1, 0, 1), 1) :: number, 45, 1e-4)
			expect.equal(AttackProbe.netYaw(Vector3.zero, -1), nil)
			expect.equal(AttackProbe.netYaw(Vector3.new(0, 5, 0), 1), nil)
			expect.equal(AttackProbe.netYaw(Vector3.new(0 / 0, 0, 1), 1), nil)
			expect.equal(AttackProbe.facingYaw(dirAt(-1, 12.34), -1), 12.3)
			expect.equal(AttackProbe.facingYaw(dirAt(-1, -12.36), -1), -12.4)
			expect.equal(AttackProbe.facingYaw(BotBrain.netFacing(1), 1), 0)
			expect.equal(AttackProbe.facingYaw(Vector3.zero, 1), nil)
		end
	)

	test("yawDiff wraps; median", function()
		expect.near(AimCue.yawDiff(170, -170), 20, 1e-4)
		expect.near(AimCue.yawDiff(-30, 20), 50, 1e-4)
		expect.near(AimCue.yawDiff(0, 180), 180, 1e-4)
		expect.equal(AimCue.median({}), nil)
		expect.equal(AimCue.median({ 3, 1, 2 }), 2)
		expect.equal(AimCue.median({ 4, 1, 3, 2 }), 2.5)
	end)

	test("flag 1 fixture: sign agreement, mean |d|, cue lead, feint skipped", function()
		local recs = AimCue.records(flagOneLog())
		expect.equal(#recs, 6)
		expect.near(recs[2].spikeYaw, -40, 1e-4)
		local rows = AimCue.summarise(recs)
		local r = rows["1.00"]
		expect.equal(r.n, 6)
		expect.equal(r.withFacing, 6)
		expect.equal(r.signed, 5)
		expect.equal(r.agree, 4)
		expect.equal(r.noSign, 0)
		-- |d| = 0 + 10 + 20 + 0 + 35 + 0
		expect.near(r.absDiffSum / r.withFacing, 65 / 6, 1e-4)
		expect.equal(#r.leads, 5)
		expect.near(AimCue.median(r.leads) :: number, 0.15, 1e-4)
		expect.equal(rows.all.n, 6)
		local lines = AimCue.report(rows)
		expect.equal(#lines, 3) -- header, 1.00, all
		expect.truthy(string.find(lines[2], "80.0%", 1, true) ~= nil)
	end)

	test(
		"flag 0 fixture (facing 0): agreement 0 %, every signed spike in no sign; mean |d| = mean |spike|",
		function()
			local ev = flagOneLog()
			for _, e in ev do
				if e.ev == "attack" then
					e.facingYaw = 0
				end
			end
			local r = AimCue.summarise(AimCue.records(ev))["1.00"]
			expect.equal(r.signed, 5)
			expect.equal(r.agree, 0)
			expect.equal(r.noSign, 5)
			expect.near(r.absDiffSum / r.withFacing, (20 + 40 + 50 + 12 + 25 + 3) / 6, 1e-4)
		end
	)

	test("difficulty from the header, old logs without facingYaw, landing fallback, commit scope", function()
		local ev: { any } = { { ev = "header", difficulty = 0 }, { ev = "rally", t = 0 } }
		spike(ev, 1, 20, nil, 0.25) -- a log from before facingYaw
		-- no touch at the contact: the direction comes from landing - contact
		table.insert(ev, { ev = "decision", bot = 7, action = "aim_commit", t = 1.5 })
		table.insert(ev, { ev = "rally", t = 1.8 }) -- the rally ends: that commit is dropped
		table.insert(ev, {
			ev = "attack",
			hitter = 7,
			team = "B",
			t = 2,
			contact = arr(CONTACT),
			landing = arr(CONTACT + dirAt(1, -25) * 30 - Vector3.new(0, 9, 0)),
			facingYaw = -25,
		})
		-- a touch at a different time is not this contact's (falls back to the landing; none here -> skipped)
		table.insert(ev, {
			ev = "touch",
			accepted = true,
			serve = false,
			kind = "Spike",
			team = "A",
			who = 7,
			t = 2.5,
			v0 = { 1, 0, 0 },
		})
		table.insert(
			ev,
			{ ev = "attack", hitter = 7, team = "A", t = 3, contact = arr(CONTACT), facingYaw = 0 }
		)
		local recs = AimCue.records(ev)
		expect.equal(#recs, 2)
		expect.equal(recs[1].difficulty, 0)
		expect.equal(recs[1].facingYaw, nil)
		expect.near(recs[1].lead :: number, 0.25, 1e-4)
		expect.near(recs[2].spikeYaw, -25, 1e-4)
		expect.equal(recs[2].lead, nil)
		local rows = AimCue.summarise(recs)
		expect.equal(rows["0.00"].withFacing, 1)
		expect.equal(rows["0.00"].agree, 1)
		local lines = AimCue.report(AimCue.summarise({ recs[1] }))
		expect.truthy(string.find(lines[2], "-", 1, true) ~= nil)
	end)

	-- 12 rallies of MatchSim at seed 8500 under `map` -> the AimCue summary over every bot attack (each one has facingYaw).
	local function simCue(map: { [string]: number })
		return Tune.withOverrides(map, function()
			local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = 8500, record = true })
			local events: { any } = {}
			local attacks = 0
			for _ = 1, 12 do
				MatchSim.rally(sim)
			end
			for _, line in sim.events :: { string } do
				local e = MatchLog.decode(line)
				table.insert(events, e)
				if e.ev == "attack" then
					attacks += 1
					expect.equal(type(e.facingYaw), "number")
				end
			end
			expect.truthy(attacks > 0, "12 rallies give at least one attack")
			return AimCue.summarise(AimCue.records(events)).all
		end)
	end

	test(
		"MatchSim's attack events carry facingYaw; at Bot.AimTurn 0 every bot hitter faces its net normal",
		function()
			local r = simCue({ ["Bot.AimTurn"] = 0 })
			expect.equal(r.withFacing, r.n)
			expect.equal(r.agree, 0)
			expect.equal(r.noSign, r.signed)
		end
	)

	-- T-173 flip: the default (Bot.AimTurn 1) turns every committed bot spike's body to the spike's side (C's readout:
	-- 100 % sign agreement over 3741 signed spikes at MaxDeg 15). Mutation (by hand): Config AimTurn back to 0 -> fails.
	test("at the default (Bot.AimTurn 1) bot hitters face the side they spike to", function()
		local r = simCue({})
		expect.equal(r.withFacing, r.n)
		expect.truthy(r.signed > 0, "at least one signed spike")
		expect.truthy(r.agree >= 0.9 * r.signed, `sign agreement {r.agree} / {r.signed} below 90 %`)
	end)
end
