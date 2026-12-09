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
--   * A-147 (in the way, not just in the air): where a front-row body can reach the read crossing (R-184, one ball:
--     mid0.7 Medium, mid0.7 / mid0.9 Quick, the middle's Quick, the apes) some blocker's box is on it at the read's
--     crossing time (gap <= the box's half span + 0.5); mutation (BotDriver._retimeOnlyForTests: any block task
--     counts) leaves no box there in the three middle hits. mid0.3 / mid0.5 Medium and mid0.5 Quick: nobody can
--     cover, the re-time stands (mid0.3 Medium row: on the one ball its read crossing is above any box that can still
--     get there; on the pre-T-155 ball it was re-assigned to the middle). BotBrain.glideReach = the driver's own
--     glide arc; crossSlack signs.
--   * R-184 / A-155 (Bot.ChargedPeak 1, the narrowed rule, default since A-155 step 4): the middle's Quick is blocked
--     by a charged box; at 0 nobody goes up on it; mutation (BotBrain._cpeakReadOnlyForTests: the quick gate from the
--     read's contact time alone) leaves it unblocked.
--   * R-186: every row runs at the live default (Config / Tune). A scene that fails a row at the default is listed in
--     OWED_DEFAULT with its reason (left out of the default row); a guard row fails if an owed scene starts passing at
--     the default (lift it) or names no scene of the rows. Empty since A-155's flip.

local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local ThreatScenes = require("./ThreatScenes")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local SEED = 14800

-- T-234 re-pin pass: the quick scene's live twin (outside ThreatScenes.list; see the twins' comment below)
local QUICK_LIVE = "quick@16,-1"
-- T-244 batch report, slice 4: the quick scene's twin on today's box
local QUICK_BOX = "quick@13,-2"
local EXTRA: { [string]: (any) -> any } = {
	[QUICK_LIVE] = ThreatScenes.quickFrom(16, -1),
	[QUICK_BOX] = ThreatScenes.quickFrom(13, -2),
}

local function scene(name: string): (any) -> any
	for _, sc in ThreatScenes.list do
		if sc.name == name then
			return sc.build
		end
	end
	if EXTRA[name] then
		return EXTRA[name]
	end
	error(`no scene {name}`)
end

-- R-186: Bot.ChargedPeak is the live default unless `chargedPeak` is given (0 = the pre-R-184 contrast)
local function run(
	name: string,
	fps: number,
	threat: number,
	hooks: { [string]: any }?,
	chargedPeak: number?
): { [string]: any }
	local out: { [string]: any }? = nil
	local over: { [string]: any } = { ["Bot.ThreatRead"] = threat }
	if chargedPeak ~= nil then
		over["Bot.ChargedPeak"] = chargedPeak
	end
	Tune.withOverrides(over, function()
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

-- R-186: scenes that fail a default row (left out of the default rows only, with the reason). Empty since A-155's
-- flip (Bot.ChargedPeak 1 lifted "quick").
local OWED_DEFAULT: { [string]: string } = {}

local function without(list: { string }, owed: { [string]: string }): { string }
	local out = {}
	for _, name in list do
		if not owed[name] then
			table.insert(out, name)
		end
	end
	return out
end

-- every early attack scene in `names` has a blocker in the air at its contact (60 fps)
local function allUp(names: { string }, chargedPeak: number?)
	for _, name in names do
		local r = run(name, 60, 1, nil, chargedPeak)
		assert(r.contact ~= nil, `{name}: the scripted hitter spiked`)
		assert(upAtContact(r), `{name}: a blocker in the air at the contact`)
	end
end

return function(test)
	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a running bot sprinting through its
	-- charge, RUNUP of run-up; tests/RunPreSlow): the slowed run-up takes off earlier and slower and lands shorter,
	-- so these seeds / scenes play differently. T-253 B report (slice 1): the default row's twin is "(slowed run-up)"
	-- below; the mutant and the contrast have no live scene (the scan is in the twin's comment).
	test = require("./RunPreSlow")(test, {
		"A-155 mutation: the quick gate without A-151's threat leaves the middle's Quick unblocked",
		"A-155 mutation: the quick gate without A-151's threat leaves the middle's Quick unblocked (live ball)",
		"A-155 mutation: the quick gate without A-151's threat leaves the middle's Quick unblocked (live box)",
		"R-184 contrast: with Bot.ChargedPeak 0 nobody goes up on the middle's Quick",
		"R-184 contrast: with Bot.ChargedPeak 0 nobody goes up on the middle's Quick (live ball)",
		"R-184 contrast: with Bot.ChargedPeak 0 nobody goes up on the middle's Quick (live box)",
	})
	-- T-253 B slice 3: scenes found on the bots' jump before T-253 (tests/JumpPre253: binary run / stand heights,
	-- 8 + 4c stamina, no drain or lockout). T-253 B report slice 4: the mutant / contrast pins also carry RunPreSlow and have no
	-- live scene (slice 1's scan, below); the "(live box)" default row passes unpinned and its twin on today's jump is
	-- "(slowed run-up)" (the same quickBlockedRow(QUICK_BOX), no pin), with its ChargeSlowRun 0 mutant row.
	test = require("./JumpPre253")(test, {
		"A-155 mutation: the quick gate without A-151's threat leaves the middle's Quick unblocked",
		"R-184 contrast: with Bot.ChargedPeak 0 nobody goes up on the middle's Quick",
		"A-155 mutation: the quick gate without A-151's threat leaves the middle's Quick unblocked (live ball)",
		"R-184 contrast: with Bot.ChargedPeak 0 nobody goes up on the middle's Quick (live ball)",
		"R-184 / A-155: at the default the middle's Quick is blocked by a charged box (live box)",
	})
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"R-184 / A-155: at the default the middle's Quick is blocked by a charged box",
		"A-155 mutation: the quick gate without A-151's threat leaves the middle's Quick unblocked",
		"R-184 contrast: with Bot.ChargedPeak 0 nobody goes up on the middle's Quick",
		"R-184 / A-155: at the default the middle's Quick is blocked by a charged box (live ball)",
		"A-155 mutation: the quick gate without A-151's threat leaves the middle's Quick unblocked (live ball)",
		"R-184 contrast: with Bot.ChargedPeak 0 nobody goes up on the middle's Quick (live ball)",
	})
	-- T-234: scenes found on the charge times before T-234 (0.4 / 0.35 s); tests/ChargePre234; live twins: T-234 re-pin pass
	test = require("./ChargePre234")(test, {
		"R-184: mid0.3 Medium on the one ball: the read crossing is out of reach, no block on the read",
		"A-155 mutation: the quick gate without A-151's threat leaves the middle's Quick unblocked",
		"R-184 contrast: with Bot.ChargedPeak 0 nobody goes up on the middle's Quick",
	})
	-- T-235: the quick-gate mutation and the ChargedPeak contrast replay the middle's Quick scene as found on the jump float before T-235 (tests/JumpPre235)
	test = require("./JumpPre235")(test, {
		"A-155 mutation: the quick gate without A-151's threat leaves the middle's Quick unblocked",
		"R-184 contrast: with Bot.ChargedPeak 0 nobody goes up on the middle's Quick",
	})
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	test = require("./SpikePre226")(test, {
		"R-184: mid0.3 Medium on the one ball: the read crossing is out of reach, no block on the read",
		"T-229 mutation: Bot.MinBlockValue 0 fails the out-of-reach row",
	})
	-- T-241: scenes found on the T-235 jump (one shared float); tests/JumpPre241; live twins: T-234 re-pin pass
	test = require("./JumpPre241")(test, {
		"R-184 / A-155: at the default the middle's Quick is blocked by a charged box",
	})
	-- R-184: every row runs on the one ball (T-155); R-186: at the live default.
	test("T-148: every early attack meets a block in the air at its contact (60 fps)", function()
		allUp(without(EARLY, OWED_DEFAULT))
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

	-- R-184 re-statement: on the one ball the set read's own jump already peaks within Bot.ThreatRetimeMin of the
	-- take-off read's crossing, so the take-off read leaves it (no re-time; both flags peak 0.10 s after the contact).
	-- On the pre-T-155 ball the re-time moved it strictly nearer. The row keeps: blocked both ways, never further.
	test(
		"T-148: the pin's own Medium set keeps its block, its peak never further from the contact",
		function()
			local off = upAtContact(run("pinMedium", 60, 0))
			local on = upAtContact(run("pinMedium", 60, 1))
			assert(off and on, "blocked both ways")
			assert(
				math.abs(on.apexIn) <= math.abs(off.apexIn) + 1e-9,
				`peak not further from the contact: {on.apexIn} vs {off.apexIn}`
			)
		end
	)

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

	-- R-184 re-statement (one ball): the scenes where a box reaches the read crossing are the late middle hits
	-- (mid0.7 Medium, mid0.7 / mid0.9 Quick), the middle's Quick and the apes. mid0.3 Medium moved to the
	-- uncoverable group with mid0.5 Medium / Quick: the faster set puts its read crossing at 14.7 studs 0.31 s after
	-- the take-off is seen, above an uncharged box (top 13.6 + the ball's radius) with no time to charge, so the
	-- block on the read finds nothing worth Bot.MinBlockValue and the re-time stands (row below).
	local REACH = { "mid0.7Medium", "mid0.7Quick", "mid0.9Quick", "quick", "ape4", "ape6", "ape7" }
	local function onCrossing(names: { string }, chargedPeak: number?)
		local half = BotBrain.blockHalfSpan()
		for _, name in names do
			local r = run(name, 60, 1, nil, chargedPeak)
			assert(r.contact ~= nil, `{name}: the scripted hitter spiked`)
			local gap = readGap(r)
			assert(gap <= half + 0.5, `{name}: a box on the read crossing ({gap} > {half} + 0.5)`)
		end
	end
	test("A-147: where the crossing is reachable, a box is on the read crossing at its time", function()
		onCrossing(without(REACH, OWED_DEFAULT))
	end)

	-- R-186 guard: an owed scene is one of the rows' scenes, and it still fails at the default (when it passes,
	-- lift it from OWED_DEFAULT so the default rows check it again).
	test("R-186: every OWED_DEFAULT scene is a row scene that still fails at the default", function()
		local inRows: { [string]: boolean } = {}
		for _, name in EARLY do
			inRows[name] = true
		end
		for _, name in REACH do
			inRows[name] = true
		end
		for name, why in OWED_DEFAULT do
			assert(inRows[name], `owed scene {name} names no row scene ({why})`)
			local r = run(name, 60, 1)
			assert(
				upAtContact(r) == nil or readGap(r) > BotBrain.blockHalfSpan() + 0.5,
				`{name} passes at the default now: lift it from OWED_DEFAULT ({why})`
			)
		end
	end)

	-- The out-of-reach row as a function of its scene (T-229: the pinned row keeps mid0.3Medium on the pre-T-226 spike).
	local function outOfReachRow(name: string)
		do
			local took = 0
			local orig = BotBrain.takeoffBlock
			BotBrain.takeoffBlock = function(w: BotBrain.World, team: string, pa: BotBrain.PredictedAttack)
				local t = orig(w, team, pa)
				for _ in t do
					took += 1
				end
				return t
			end
			local ok, r = pcall(run, name, 60, 1)
			BotBrain.takeoffBlock = orig
			assert(ok, r)
			assert(r.contact ~= nil, "the scripted hitter spiked")
			expect.equal(took, 0, "the block on the read takes nobody")
			assert(readGap(r) > 10, `only the set-destination blocker's re-time: gap {readGap(r)}`)
		end
	end
	test(
		"R-184: mid0.3 Medium on the one ball: the read crossing is out of reach, no block on the read",
		function()
			outOfReachRow("mid0.3Medium")
		end
	)
	-- T-229 live twin. Scan (every ThreatScenes scene, plus the middle taking the Quick at 0.4 / 0.45 / 0.55 / 0.6 of its
	-- flight added for the scan only; 4:5x PM Dec 6): on the T-226 spike mid0.3 Medium's read crossing is reachable (the
	-- block on the read takes 1). The only scene where nobody is taken on the read and the re-time stands (gap > 10) is
	-- mid0.5 Quick, and it is a narrow one: at 0.45 the read takes 1, at 0.55 a box gets within 9.47 of the crossing.
	test(
		"R-184: mid0.3 Medium on the one ball: the read crossing is out of reach, no block on the read (live ball)",
		function()
			outOfReachRow("mid0.5Quick")
		end
	)
	-- T-229 mutant: the MinBlockValue gate off (Bot.MinBlockValue 0: any block on the read is worth taking) -> the block on
	-- the read takes 2 bots on both scenes.
	local function noGateMutant(name: string)
		local ok = pcall(Tune.withOverrides, { ["Bot.MinBlockValue"] = 0 }, outOfReachRow, name)
		expect.equal(ok, false, "the out-of-reach row fails with the MinBlockValue gate off")
	end
	test("T-229 mutation: Bot.MinBlockValue 0 fails the out-of-reach row", function()
		noGateMutant("mid0.3Medium")
	end)
	test("T-229 mutation: Bot.MinBlockValue 0 fails the out-of-reach row (live ball)", function()
		noGateMutant("mid0.5Quick")
	end)

	test("A-147 mutation: re-time only (any block task counts) leaves no box on the read crossing", function()
		BotDriver._retimeOnlyForTests = true
		local ok, err = pcall(function()
			for _, name in { "mid0.7Medium", "mid0.7Quick", "mid0.9Quick" } do
				local gap = readGap(run(name, 60, 1))
				assert(gap > 10, `{name}: the re-timed blocker only: gap {gap}`)
			end
		end)
		BotDriver._retimeOnlyForTests = false
		assert(ok, err)
	end)

	-- R-184 item 2: the middle's own Quick (the set read's charge start is about the set contact on the faster ball):
	-- the middle blocker charges as high as fits from its arrival (Bot.ChargedPeak) and touches the quick; with the
	-- pre-R-184 options (plan / uncharged peak / late) no option is worth Bot.MinBlockValue and nobody blocks.
	local function quickBlockedRow(name: string)
		local r = run(name, 60, 1)
		local b = upAtContact(r)
		assert(b, "a blocker in the air at the contact")
		expect.equal(r.after, `Block by {b.id}`, "block touch")
	end
	local QUICK_BLOCKED = "R-184 / A-155: at the default the middle's Quick is blocked by a charged box"
	test(QUICK_BLOCKED, function()
		quickBlockedRow("quick")
	end)

	-- A-155 step 3 mutation: the set read places the middle's contact at the set's destination (not a quick), so with
	-- the quick gate from the read's contact time alone (no A-151 threat) the narrowed cpeak never goes up on it.
	local function cpeakGateMutant(name: string)
		BotBrain._cpeakReadOnlyForTests = true
		local ok, err = pcall(function()
			local r = run(name, 60, 1, nil, 1)
			assert(upAtContact(r) == nil, "mutation: nobody in the air at the contact")
		end)
		BotBrain._cpeakReadOnlyForTests = false
		assert(ok, err)
	end
	local CPEAK_MUTANT =
		"A-155 mutation: the quick gate without A-151's threat leaves the middle's Quick unblocked"
	test(CPEAK_MUTANT, function()
		cpeakGateMutant("quick")
	end)

	-- R-186 item 4, re-stated on A-155's flip: the contrast, pre-R-184 options only (Bot.ChargedPeak 0)
	local function noPeakContrast(name: string)
		local o = run(name, 60, 1, nil, 0)
		expect.equal(#o.blockers, 0, "flag 0: no block task")
		assert(not string.find(o.after or "", "^Block"), `flag 0: no block touch ({o.after})`)
	end
	local NO_PEAK = "R-184 contrast: with Bot.ChargedPeak 0 nobody goes up on the middle's Quick"
	test(NO_PEAK, function()
		noPeakContrast("quick")
	end)

	-- T-234 re-pin pass: live twins of the three quick rows above (they keep their ChargePre234 / JumpPre235 / JumpPre241
	-- pins). On today's Config the list's "quick" (the middle from (12, 1)) puts blocker 103 in the air but the spike
	-- passes it (Dive by 104), and someone goes up under the mutant and at ChargedPeak 0 too, on every seed 14800-14809
	-- (the seed doesn't change the scene). Scan (Dec 7, ThreatScenes.quickFrom, seed 14800): the middle's start X 8-16 x
	-- Z -3..3 x the Quick point Z -2 / 0 / 2 x the set's flight 0.8-1.2 of the Quick tempo: 118 of 300 starts are
	-- blocked at the default, 13 also pass the mutant and the contrast. At the real Quick flight (scale 1) and point
	-- (Z 0), start X 14-18 step 1 x Z -2..1 step 0.5: 5 of 35 blocked, 2 pass all three ((16, -1) and (15, 0)): a narrow
	-- scene. The twins use (16, -1). Each twin is the others' mutant: the gate mutant / ChargedPeak 0 leave this
	-- Quick unblocked, and the default blocks it, so the three rows assert three different outcomes of one scene.
	test(`{QUICK_BLOCKED} (live ball)`, function()
		quickBlockedRow(QUICK_LIVE)
	end)
	test(`{CPEAK_MUTANT} (live ball)`, function()
		cpeakGateMutant(QUICK_LIVE)
	end)
	test(`{NO_PEAK} (live ball)`, function()
		noPeakContrast(QUICK_LIVE)
	end)
	-- T-244 batch report, slice 4: the six rows above keep their HitPre244 pin. Unpinned on bfbf7249 (Dec 8, seed
	-- 14800): (16, -1) is no longer blocked (Dive by 104) and nobody goes up under the mutant or at ChargedPeak 0 either;
	-- the list's "quick" (12, 1) is blocked by 103 at the default but someone goes up under the mutant and at 0 too.
	-- Scan: the middle's start X 8..18 x Z -3..3 step 0.5 (143 starts): 86 blocked at the default, 2 pass all three,
	-- (13, -2) and (13, -2.5). The twins use (13, -2); as before, each twin is the others' mutant (three different
	-- outcomes of one scene).
	test(`{QUICK_BLOCKED} (live box)`, function()
		quickBlockedRow(QUICK_BOX)
	end)
	test(`{CPEAK_MUTANT} (live box)`, function()
		cpeakGateMutant(QUICK_BOX)
	end)
	test(`{NO_PEAK} (live box)`, function()
		noPeakContrast(QUICK_BOX)
	end)
	-- T-253 B report (slice 1): the RunPreSlow pins above (the mutant and the contrast, all three scenes) have no live
	-- scene on the slowed run-up (825e222e). Scan (Dec 8, ThreatScenes.quickFrom, seed 14800): the middle's start
	-- X 6..26 x Z -5..5 step 1 (231 starts): 124 blocked at the default, every one of them by 103, and every one is also
	-- blocked by 103 under the gate mutant and at Bot.ChargedPeak 0 (one block task, "Block by 103"); the closer scan
	-- X 8..18 x Z -3..3 step 0.5 (143 starts) the same (63 blocked, 0 pass the mutant or the contrast). The middle's
	-- slowed run-up takes off earlier and slower, so the pre-R-184 options (plan / uncharged peak) reach its Quick and
	-- the narrowed quick gate decides none of these scenes (reported to the Architect, T-253 B report). The default
	-- claim keeps a twin on today's run-up: (13, -2) (the live box scene) is still blocked. Its mutant is the old run-up
	-- (Bot.ChargeSlowRun 0: the middle sprints through its charge): the same Quick then beats the block ("Dive by 104",
	-- Dec 8); Bot.ThreatRead 0, BotDriver._retimeOnlyForTests and Bot.MinBlockValue 1 all still block it (103).
	test(`{QUICK_BLOCKED} (slowed run-up)`, function()
		quickBlockedRow(QUICK_BOX)
	end)
	test(
		"T-253 B report mutation: on the old run-up (Bot.ChargeSlowRun 0) the (13, -2) Quick beats the block",
		function()
			local r: any = nil
			Tune.withOverrides({ ["Bot.ChargeSlowRun"] = 0 }, function()
				r = run(QUICK_BOX, 60, 1)
			end)
			assert(not string.find(r.after or "", "^Block"), `the old run-up: no block touch ({r.after})`)
		end
	)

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
