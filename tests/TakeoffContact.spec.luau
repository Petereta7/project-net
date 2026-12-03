--!strict
-- A-153(b) (R-184 item 2): the take-off read's contact comes from the hitter's observed jump, behind
-- Bot.TakeoffJumpRead (default 0: at 1 the phase standard vs 177f502c costs dig -6.9, Q-116). Every row but the flag-0
-- one runs at 1.
--   * flag 0 (the default): the flat pass, even with vy given.
--   * BotBrain.predictContact with the hitter's visible vertical speed (BotView.vy): never before the hand on that jump
--     can be at the ball. A set that crosses the hand column while the hitter is still low is read where the hand comes
--     up to within APEX_REACH of it (rising), or at the apex when the ball is inside the hit sphere there; a ball
--     above the sphere at the apex keeps the flat pass. Without vy (and under the mutation
--     BotBrain._flatContactForTests) the read is the flat pass, as before.
--   * Every ThreatScenes scene with a spike: the take-off read's contact time is within 0.01 s of the scripted hitter's
--     real contact (the quick was 0.133 s early on the flat rule; the mutation brings that back).
--   * at flag 1 the middle's Quick meets a box over the ball on the read crossing; its touch is owed to A-151b (the
--     angled spike crosses ~5.5 studs off the straight-spike read crossing).
--   * BotViewOf passes vy only while airborne; the vy the views pass (BotBrain.vyAfter) is the arc's own vertical
--     speed (finite difference of BotBrain.rise); MatchSim's view passes it for a bot on an arc.

local BotBrain = require("../src/shared/BotBrain")
local BotViewOf = require("../src/shared/BotViewOf")
local MatchSim = require("./MatchSim")
local ThreatScenes = require("./ThreatScenes")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local STEP = 1 / 60

-- a hitter just off the floor on a full running jump, facing +X, at the origin
local function hitter(vy: number?): any
	return {
		pos = Vector3.new(0, BotBrain.STANDING_Y + 0.05, 0),
		facing = Vector3.xAxis,
		vy = vy,
	}
end

local function handAt(h: any, t: number): number
	return h.pos.Y + Tune.get("Spike.HandUp") + BotBrain.rise(h.vy, t)
end

-- the hand column's flat point
local function column(): Vector3
	return Vector3.new(Tune.get("Spike.HandForward"), 0, Tune.get("Spike.HandSide"))
end

-- the take-off read's contact vs the real one, for every scene that spikes (s, relative to the set)
local function sceneErrors(): { [string]: number }
	local orig = BotBrain.takeoffRead
	local out: { [string]: number } = {}
	for _, sc in ThreatScenes.list do
		local rd: { [string]: any } = {}
		BotBrain.takeoffRead = function(w: any, team: string, h: any, takeoffAt: number): any
			local pa = orig(w, team, h, takeoffAt)
			if team == "B" and rd.done == nil then
				rd.done = true
				rd.tc = if pa then pa.tc - w.traj.t0 else nil
			end
			return pa
		end
		local ok, r = pcall(function(): any
			local res: any = nil
			Tune.withOverrides({ ["Bot.ThreatRead"] = 1 }, function()
				res = ThreatScenes.run(sc.build, 60, 14800)
			end)
			return res
		end)
		BotBrain.takeoffRead = orig
		assert(ok, r)
		if r and r.contact and rd.tc then
			out[sc.name] = rd.tc - r.contact
		end
	end
	return out
end

return function(rawTest)
	-- every row at Bot.TakeoffJumpRead 1 unless registered on rawTest
	local function test(name: string, fn: () -> ())
		rawTest(name, function()
			Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 1 }, fn)
		end)
	end

	rawTest("A-153(b): flag 0 (the default) keeps the flat pass even with the seen jump", function()
		local h = hitter(BotBrain.launchVy(1, true))
		local c = column()
		local traj = Trajectory.new(Vector3.new(c.X, 24, c.Z), Vector3.zero, 0, nil, 30)
		Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 0 }, function()
			expect.equal(BotBrain.predictContact(traj, h, 0, 1.5), 0, "flag 0: the flat pass")
		end)
	end)

	test(
		"A-153(b) flag 1: the middle's Quick meets a box on the read crossing (touch owed to A-151b)",
		function()
			local r: any = nil
			Tune.withOverrides({ ["Bot.ThreatRead"] = 1 }, function()
				for _, sc in ThreatScenes.list do
					if sc.name == "quick" then
						r = ThreatScenes.run(sc.build, 60, 14800)
					end
				end
			end)
			assert(r, "the quick scene ran")
			local up: any = nil
			for _, b in r.blockers do
				if b.apexIn ~= nil then
					up = b
				end
			end
			assert(up, "a blocker in the air at the contact")
			expect.truthy(up.crossTop > r.crossY + 2, `box top {up.crossTop} over the ball {r.crossY}`)
			expect.truthy(
				up.readGap <= BotBrain.blockHalfSpan() + 0.5,
				`box on the read crossing: {up.readGap}`
			)
			expect.truthy(
				math.abs(r.crossZ - r.readCrossZ) > BotBrain.blockHalfSpan() + 0.5,
				`the angled spike crosses off the read crossing: {r.crossZ} vs {r.readCrossZ}`
			)
		end
	)

	test(
		"A-153(b): a set over the column while the hitter rises is read where the hand comes up to it",
		function()
			local vy = BotBrain.launchVy(1, true)
			local h = hitter(vy)
			local c = column()
			-- a ball falling straight down the hand column from 24 studs: the flat pass is now (it never leaves the column)
			local traj = Trajectory.new(Vector3.new(c.X, 24, c.Z), Vector3.zero, 0, nil, 30)
			local tc = BotBrain.predictContact(traj, h, 0, 1.5) :: number
			expect.truthy(tc ~= nil and tc > 0.1, `read after the flat pass (got {tc})`)
			local gap = Trajectory.positionAt(traj, tc).Y - handAt(h, tc)
			expect.truthy(
				gap <= BotBrain.APEX_REACH,
				`ball within APEX_REACH above the hand at the read ({gap})`
			)
			local gapBefore = Trajectory.positionAt(traj, tc - STEP).Y - handAt(h, tc - STEP)
			expect.truthy(
				gapBefore > BotBrain.APEX_REACH,
				`one step earlier it is out of reach ({gapBefore})`
			)
			expect.truthy(tc < BotBrain.apexTime(vy), "met on the way up")
			-- without the seen jump, and under the mutation: the flat pass (the first scan step)
			expect.equal(BotBrain.predictContact(traj, hitter(nil), 0, 1.5), 0, "no vy: the flat pass")
			BotBrain._flatContactForTests = true
			local ok, flatTc = pcall(BotBrain.predictContact, traj, h, 0, 1.5)
			BotBrain._flatContactForTests = false
			assert(ok, flatTc)
			expect.equal(flatTc, 0, "mutation: the flat pass")
		end
	)

	test(
		"A-153(b): a ball above APEX_REACH at the apex is met there inside the sphere, else the flat pass",
		function()
			local vy = BotBrain.launchVy(1, true)
			local h = hitter(vy)
			local c = column()
			local ta = BotBrain.apexTime(vy)
			local apexHand = handAt(h, ta)
			local sphere = Tune.get("Spike.HitboxRadius")
			-- (almost) hovering balls: a tiny gravity keeps them level over the scan
			local inside = Trajectory.new(
				Vector3.new(c.X, apexHand + (BotBrain.APEX_REACH + sphere) / 2, c.Z),
				Vector3.zero,
				0,
				nil,
				1e-6
			)
			local tc = BotBrain.predictContact(inside, h, 0, 1.5) :: number
			expect.truthy(math.abs(tc - ta) <= STEP / 2 + 1e-9, `at the apex step (tc {tc}, apex {ta})`)
			local above =
				Trajectory.new(Vector3.new(c.X, apexHand + sphere + 1, c.Z), Vector3.zero, 0, nil, 1e-6)
			expect.equal(BotBrain.predictContact(above, h, 0, 1.5), 0, "above the sphere: the flat pass")
			-- outside the column (flat) stays nil, with or without vy
			local far = Trajectory.new(Vector3.new(c.X, 18, c.Z + 20), Vector3.zero, 0, nil, 1e-6)
			expect.equal(BotBrain.predictContact(far, h, 0, 1.5), nil, "outside the column: none")
			expect.equal(
				BotBrain.predictContact(far, hitter(nil), 0, 1.5),
				nil,
				"outside the column, no vy: none"
			)
		end
	)

	test("A-153(b): every scene's take-off read lands on the real contact (quick included)", function()
		local errs = sceneErrors()
		expect.truthy(errs["quick"] ~= nil, "the quick scene spikes and is read")
		expect.truthy(errs["pinMedium"] ~= nil, "the pin control is read")
		local n = 0
		for name, e in errs do
			n += 1
			expect.truthy(math.abs(e) <= 0.01, `{name}: read - contact {e}`)
		end
		expect.truthy(n >= 10, `scenes read: {n}`)
	end)

	test("A-153(b) mutation: the flat pass reads the quick's contact >= 0.1 s early", function()
		BotBrain._flatContactForTests = true
		local ok, errs = pcall(sceneErrors)
		BotBrain._flatContactForTests = false
		assert(ok, errs)
		local e = (errs :: any)["quick"]
		expect.truthy(e ~= nil and e <= -0.1, `quick: read - contact {e}`)
	end)

	test("A-153(b): BotViewOf passes vy only in the air; MatchSim's view vy is the arc's", function()
		local base: any = {
			id = 1,
			team = "A",
			side = -1,
			pos = Vector3.new(-5, 3, 0),
			facing = Vector3.xAxis,
			air = false,
			dive = false,
			charging = false,
			stamina = 100,
			role = "middle",
			slot = 3,
			vy = 12,
		}
		expect.equal(BotViewOf.view(base).vy, nil, "on the ground: nil")
		local airborne = table.clone(base)
		airborne.air = true
		expect.equal(BotViewOf.view(airborne).vy, 12, "in the air: kept")
		-- the arc's height (BotBrain.rise, as BotDriver.airRoot) changes at the vy the views pass (vyAfter)
		local vy0 = BotBrain.launchVy(1, true)
		local land = BotBrain.airTime(vy0)
		local h = 1e-4
		local checked = 0
		for tau = 0.02, land - 0.02, 0.02 do
			local fd = (BotBrain.rise(vy0, tau + h) - BotBrain.rise(vy0, tau - h)) / (2 * h)
			expect.near(BotBrain.vyAfter(vy0, tau), fd, 0.05, `vy at {tau}`)
			checked += 1
		end
		-- MatchSim's view: a bot put on that arc 0.2 s ago passes vyAfter(vy0, 0.2); on the ground, nil
		local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = 8500 })
		local b: any = sim.bots[1]
		local function viewOf(): any
			for _, v in MatchSim.view(sim) do
				if v.id == b.id then
					return v
				end
			end
			return nil
		end
		expect.equal(viewOf().vy, nil, "sim view on the ground: nil")
		b.air = {
			t0 = sim.game - 0.2,
			start = b.pos,
			hvel = Vector3.zero,
			vy0 = vy0,
			landAt = land,
			block = false,
			spike = true,
		}
		expect.near(viewOf().vy, BotBrain.vyAfter(vy0, 0.2), 1e-9, "sim view in the air: the arc's vy")
		b.air = nil
		expect.truthy(checked >= 20, `arc samples checked: {checked}`)
	end)
end
