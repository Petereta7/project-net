--!strict
-- T-148 step 2 (Bot.ThreatRead): the block reads the real threat, not the set's destination.
--   * every early-attack scene of step 1's trace (tests/ThreatScenes: a middle taking the outside set at 0.3 / 0.5 /
--     0.7 of a Medium and 0.5 / 0.7 / 0.9 of a Quick, the middle's own Quick, apes off a tight pass) has a defending
--     blocker in the air on a block at the hitter's contact, at 60 fps (all scenes) and 30 / 144 fps (one of each kind);
--   * mutation: the same scenes with Bot.ThreatRead 0 (the threat = the set's destination) have none;
--   * the control (the pin hitting its own Medium set) still has its block up, peaking nearer the contact than before;
--   * a fake (the ape's run-in without the jump) pulls no block and no take-off;
--   * the ape cue: under a pass, an airborne opponent is read only facing the net (a jump setter faces along it), and
--     only with Bot.ThreatRead on;
--   * BotBrain.retimeBlock: no change inside Bot.ThreatRetimeMin; the highest chargeable charge peaking at the crossing
--     (from now, or from a charge already held); jump now when no peak can be reached.
--   * A-147 (in the way, not just in the air): where a front-row body can reach the read crossing (mid0.3 Medium, the
--     middle's Quick, the apes) some blocker's box is on it at the read's crossing time (gap <= the box's half span
--     + 0.5); in mid0.3 Medium that is the middle blocker re-assigned on the read and the set-destination blocker
--     (16 studs off) goes back to defend; mutation (BotDriver._retimeOnlyForTests: any block task counts) leaves only
--     that far box, > 10 studs off. mid0.5 / mid0.7 Medium: nobody can cover (both front blockers' slack < 0), the
--     re-time stands (documented, A-147 report). BotBrain.glideReach = the driver's own glide arc; crossSlack signs.

local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local ThreatScenes = require("./ThreatScenes")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local SEED = 14800

local function scene(name: string): (any) -> any
	for _, sc in ThreatScenes.list do
		if sc.name == name then
			return sc.build
		end
	end
	error(`no scene {name}`)
end

local function run(name: string, fps: number, threat: number, hooks: { [string]: any }?): { [string]: any }
	local out: { [string]: any }? = nil
	Tune.withOverrides({ ["Bot.ThreatRead"] = threat }, function()
		out = ThreatScenes.run(scene(name), fps, SEED, hooks)
	end)
	assert(out, `scene {name} built`)
	return out
end

-- the blocker in the air on a block at the hitter's contact (apexIn set), or nil
local function upAtContact(r: { [string]: any }): { [string]: any }?
	for _, b in r.blockers do
		if b.apexIn ~= nil then
			return b
		end
	end
	return nil
end

local EARLY = {
	"mid0.3Medium",
	"mid0.5Medium",
	"mid0.7Medium",
	"mid0.5Quick",
	"mid0.7Quick",
	"mid0.9Quick",
	"quick",
	"ape4",
	"ape6",
	"ape7",
}

return function(test)
	-- T-155: bot scenes / seeds found on the pre-T-155 ball, kept on it until B re-finds them (tests/OldBall)
	test = require("./OldBall")(test, {
		"T-148: every early attack meets a block in the air at its contact (60 fps)",
		"T-148: the pin's own Medium set keeps its block, peaking nearer the contact",
		"A-147: where the crossing is reachable, a box is on the read crossing at its time",
		"T-148 mutation: Bot.ThreatRead 0 (the set's destination only) leaves the early attacks unblocked",
	})
	test("T-148: every early attack meets a block in the air at its contact (60 fps)", function()
		for _, name in EARLY do
			local r = run(name, 60, 1)
			assert(r.contact ~= nil, `{name}: the scripted hitter spiked`)
			assert(upAtContact(r), `{name}: a blocker in the air at the contact`)
		end
	end)

	test("T-148: the same at 30 and 144 fps (a middle intercept of each tempo, an ape)", function()
		for _, fps in { 30, 144 } do
			for _, name in { "mid0.5Medium", "mid0.5Quick", "ape6" } do
				local r = run(name, fps, 1)
				assert(r.contact ~= nil, `{name} @{fps}: the scripted hitter spiked`)
				assert(upAtContact(r), `{name} @{fps}: a blocker in the air at the contact`)
			end
		end
	end)

	test(
		"T-148 mutation: Bot.ThreatRead 0 (the set's destination only) leaves the early attacks unblocked",
		function()
			for _, name in { "mid0.3Medium", "mid0.5Medium", "mid0.7Medium", "mid0.5Quick", "ape6" } do
				local r = run(name, 60, 0)
				assert(r.contact ~= nil, `{name}: the scripted hitter spiked`)
				expect.equal(upAtContact(r), nil, `{name}: no blocker up with the flag off`)
			end
		end
	)

	test("T-148: the pin's own Medium set keeps its block, peaking nearer the contact", function()
		local off = upAtContact(run("pinMedium", 60, 0))
		local on = upAtContact(run("pinMedium", 60, 1))
		assert(off and on, "blocked both ways")
		assert(
			math.abs(on.apexIn) < math.abs(off.apexIn),
			`peak nearer the contact: {on.apexIn} vs {off.apexIn}`
		)
	end)

	test("T-148: a fake (the run-in without the jump) pulls no block", function()
		for _, name in { "fake4", "fake6", "fake7" } do
			local r = run(name, 60, 1)
			expect.equal(r.contact, nil, `{name}: no spike`)
			expect.equal(#r.blockers, 0, `{name}: no block task on the defence`)
			expect.equal(r.commitAt, nil, `{name}: no take-off commit`)
		end
	end)

	test("T-148: the ape cue (attackTakeoff under a pass): facing the net, flag on", function()
		-- the defence's world on the first frame the ape is seen in the air (BotBrain.attackTakeoff wrapped)
		local got: { w: BotBrain.World, team: string, hitter: BotBrain.BotView }? = nil
		local orig = BotBrain.attackTakeoff
		BotBrain.attackTakeoff = function(w: BotBrain.World, team: string): BotBrain.BotView?
			local h = orig(w, team)
			if h and not got and team == "B" then
				-- the world's rally is the sim's live table (it moves on with the rally): keep this frame's copy
				local snap = table.clone(w)
				snap.rally = table.clone(w.rally)
				got = { w = snap, team = team, hitter = h }
			end
			return h
		end
		local ok, err = pcall(run, "ape6", 60, 1)
		BotBrain.attackTakeoff = orig
		assert(ok, err)
		local g = got :: { w: BotBrain.World, team: string, hitter: BotBrain.BotView }
		assert(g, "the ape was seen in the air")
		expect.equal(g.w.kind, "Receive", "under the pass")
		local function withFacing(f: Vector3): BotBrain.World
			local w = table.clone(g.w)
			local bots = {}
			for i, o in g.w.bots do
				bots[i] = if o.id == g.hitter.id then table.clone(o) else o
				if o.id == g.hitter.id then
					bots[i].facing = f
				end
			end
			w.bots = bots
			return w
		end
		Tune.withOverrides({ ["Bot.ThreatRead"] = 1 }, function()
			local net = BotBrain.netFacing(g.hitter.side)
			local h = BotBrain.attackTakeoff(withFacing(net), g.team)
			expect.equal(h and h.id, g.hitter.id, "facing the net: read")
			local along = Vector3.new(0, 0, 1)
			expect.equal(
				BotBrain.attackTakeoff(withFacing(along), g.team),
				nil,
				"facing along the net: not read"
			)
		end)
		Tune.withOverrides({ ["Bot.ThreatRead"] = 0 }, function()
			expect.equal(BotBrain.attackTakeoff(g.w, g.team), nil, "flag off: a pass is never read")
		end)
	end)

	-- A-147: the smallest box gap to the read crossing among the blockers up at the contact
	local function readGap(r: { [string]: any }): number
		local best = math.huge
		for _, b in r.blockers do
			if b.readGap then
				best = math.min(best, b.readGap)
			end
		end
		return best
	end

	test("A-147: where the crossing is reachable, a box is on the read crossing at its time", function()
		local half = BotBrain.blockHalfSpan()
		for _, name in { "mid0.3Medium", "quick", "ape4", "ape6", "ape7" } do
			local r = run(name, 60, 1)
			assert(r.contact ~= nil, `{name}: the scripted hitter spiked`)
			local gap = readGap(r)
			assert(gap <= half + 0.5, `{name}: a box on the read crossing ({gap} > {half} + 0.5)`)
		end
		-- mid0.3 Medium (the human's report): the middle blocker went up, the far pin blocker didn't
		local r = run("mid0.3Medium", 60, 1)
		local up: { number } = {}
		for _, b in r.blockers do
			if b.tookOff then
				table.insert(up, b.id)
			end
		end
		expect.equal(#up, 1, "one blocker up")
		assert(r.blockers[1].tookOff == nil, "the set-destination blocker stayed down")
	end)

	test("A-147 mutation: re-time only (any block task counts) leaves mid0.3 Medium's box far off", function()
		BotDriver._retimeOnlyForTests = true
		local ok, r = pcall(run, "mid0.3Medium", 60, 1)
		BotDriver._retimeOnlyForTests = false
		assert(ok, r)
		local gap = readGap(r)
		assert(gap > 10, `the re-timed far blocker only: gap {gap}`)
	end)

	test("A-147: glideReach is the driver's glide arc; crossSlack signs", function()
		for _, dt in { 0.05, 0.2, 0.36, 0.5 } do
			local air: any = { t0 = 0, hvel = Vector3.zero, landAt = 2, block = true }
			BotDriver.steerAir(air, 0, 1, Vector3.new(-1, 0, 0))
			local off = BotDriver.airCarry(air, dt)
			expect.near(BotBrain.glideReach(dt), math.abs(off.Z), 1e-9, `reach at {dt}`)
		end
		expect.equal(BotBrain.glideReach(0), 0, "no time, no reach")
		Tune.withOverrides({ ["Bot.BlockGlide"] = 0 }, function()
			expect.equal(BotBrain.glideReach(0.5), 0, "no glide")
		end)
		local root = Vector3.new(1.5, BotBrain.STANDING_Y, 0)
		local b: any =
			{ id = 1, team = "B", side = 1, pos = root, facing = Vector3.new(-1, 0, 0), stamina = 1 }
		local w: any = { now = 0, difficulty = 1 }
		local dt = 0.36
		local edge = BotBrain.blockHalfSpan() + BotBrain.glideReach(dt)
		local function bp(z: number): any
			return { jumpAt = 1, charge = 1, spot = root, crossAt = 1 + dt, cross = Vector3.new(0, 15, z) }
		end
		expect.near(BotBrain.crossSlack(w, b, root, 0.5, 1, bp(edge - 1)), 1, 1e-4, "1 stud to spare")
		expect.near(BotBrain.crossSlack(w, b, root, 0.5, 1, bp(-(edge + 2))), -2, 1e-4, "2 studs short")
	end)

	test("T-148: retimeBlock", function()
		local ct = Tune.get("Jump.ChargeTime")
		local function apex(c: number): number
			return BotBrain.apexTime(BotBrain.launchVy(c, false))
		end
		local bp: BotBrain.BlockPlan = {
			jumpAt = 10 - apex(0.8),
			charge = 0.8,
			spot = Vector3.new(1.5, BotBrain.STANDING_Y, 0),
			crossAt = 10,
			cross = Vector3.new(0, 15, 0),
		}
		local function task(jumpAt: number, charge: number): BotBrain.Task
			return {
				kind = "block",
				goal = Vector3.new(1.5, BotBrain.STANDING_Y, 0),
				goalAt = jumpAt - charge * ct,
				facing = Vector3.new(-1, 0, 0),
				jumpAt = jumpAt,
				jumpCharge = charge,
			} :: any
		end
		-- inside ThreatRetimeMin: unchanged
		local min = Tune.get("Bot.ThreatRetimeMin")
		local j0, c0 = BotBrain.retimeBlock(task(10 - apex(0.8) + min * 0.9, 0.8), bp, 8, nil)
		expect.equal(j0, nil, "inside the margin")
		expect.equal(c0, nil, "inside the margin")
		-- plenty of time: the read's charge, peaking at the crossing
		local j1, c1 = BotBrain.retimeBlock(task(11, 0.5), bp, 8, nil)
		expect.near(c1 :: number, 0.8, 1e-9, "full read charge")
		expect.near((j1 :: number) + apex(c1 :: number), 10, 1e-9, "peaks at the crossing")
		-- short of time, not charging: the highest charge whose charge starts no earlier than now
		local now = 10 - apex(0.8) - 0.2
		local j2, c2 = BotBrain.retimeBlock(task(11, 0.5), bp, now, nil)
		assert(j2 and c2, "a retime")
		assert(c2 < 0.8, "less than the read's charge")
		assert(j2 - c2 * ct >= now - 1e-9, "the charge starts no earlier than now")
		expect.near(j2 + apex(c2), 10, 1e-9, "peaks at the crossing")
		local up = c2 + 0.8 / 20
		assert(10 - apex(up) - up * ct < now, "the next charge step can't be charged in time")
		-- already charging since now - 0.2: the held charge counts
		local j3, c3 = BotBrain.retimeBlock(task(11, 0.5), bp, now, now - 0.2)
		assert(j3 and c3, "a retime")
		assert(c3 > c2, "a held charge allows more")
		assert(j3 - (now - 0.2) >= c3 * ct - 1e-9 and j3 >= now, "charged by the jump, not in the past")
		-- the crossing comes before any jump can peak: jump now with what is held
		local late = 10 - apex(0) + 0.05
		local j4, c4 = BotBrain.retimeBlock(task(11, 0.5), bp, late, late - 0.1)
		expect.equal(j4, late, "jump now")
		expect.near(c4 :: number, 0.1 / ct, 1e-9, "the held charge")
		local j5, c5 = BotBrain.retimeBlock(task(11, 0.5), bp, late, nil)
		expect.equal(j5, late, "jump now")
		expect.equal(c5, 0, "nothing held")
	end)
end
