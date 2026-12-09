--!strict
-- A-141: the block-touch audit for the block-out cause table (MatchSim blockAudit / emitBlockAudit, tools/match_record
-- blockaudit=1, tools/block_out).
--   * recording only: a match with blockAudit on is line for line the blockAudit-off match once the `blockaudit` lines
--     (and the header's blockAudit) are taken out, and there is one audit line right after every accepted Block;
--   * each audit line is the touch the server made: wipe = the contact's upright height is in the top
--     Spike.WipeBandHeight (TouchMath.blockInWipeBand) for an incoming Spike, and the Block line's launch agrees (a wipe
--     leaves upward, a reflect Block.DownAngle down); the contact is inside the box grown by the hit test's inflation
--     (ball radius + Net.HitTolerance) on every axis; the jump fields describe a real arc (0 <= tau, apex > 0, root at or
--     below the arc's apex height).

local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local RALLIES = 12
-- A scene = the seed + the tune it records with.
-- R-184 (T-155 one ball, off tests/OldBall): 8510 audits 2 blocks (2 wipes, 0 reflects) on the 177f502c default;
-- 8519 audits 11 (6 wipes, 5 reflects), the most of 8510-8525 at 12 rallies. Pinned (SpikePre226): 8519 with
-- A-194's board-0 commit as before the Bot.CommitMatch 2 flip (at 2 this seed audits 1 block in 12, no reflect).
-- T-229 (live ball): scan of seeds 8500-8540 x 12 rallies on today's default (c266769b; and at CommitMatch 0): at the
-- default, 5 seeds audit >= 3 blocks with both kinds (8500 3 = 1 wipe + 2 reflects, 8513 3 = 2 + 1, 8518 3 = 2 + 1,
-- 8527 3 = 1 + 2, 8528 3 = 1 + 2); the most any seed audits is 3 (the pinned 8519 audits 2 = 1 + 1 now). Twin = 8518
-- with no tune (it also gives 3 = 2 + 1 at CommitMatch 0).
-- T-234 re-pin pass (today's Config: charge 0.57, the T-241 jump, the T-242 set / receive; hash 1cb2ec23): 8518 audits 2
-- (too few for "recording only"). Re-scan seeds 8500-8559 x 12 rallies: 40 of 60 audit >= 3 blocks with both kinds;
-- the most are 8538 (9 = 4 wipes + 5 reflects), 8536 (8 = 3 + 5), then 7 on 8501, 8514, 8519, 8531, 8552. Twin = 8538.
type Scene = { key: string, seed: number, tune: { [string]: any }? }
local PINNED: Scene = { key = "pinned", seed = 8519, tune = { ["Bot.CommitMatch"] = 0 } }
local LIVE: Scene = { key = "live", seed = 8538, tune = nil }
-- T-244 batch report, slice 6: on bfbf7249 (Dec 8; the T-244 box, the 0.33 s charge, the 0.85 s buffers) 8538 audits 7 =
-- 7 wipes + 0 reflects, so its "server's touch" row keeps a HitPre244 pin. Re-scan 8500-8559 x 12 rallies: 47 of 60 audit
-- >= 3 blocks with both kinds; the most are 8519 (10 = 4 wipes + 6 reflects), 8510 / 8514 (9 = 4 + 5), 8516 (9 = 6 + 3).
-- Twin = 8519 with no tune.
local LIVE_BOX: Scene = { key = "live box", seed = 8519, tune = nil }
-- T-253 B report slice 2: on 825e222e (the slowed run-up, the T-253 jump, the A-254 read; no pin) re-scan 8500-8559 x 12
-- rallies (blockAudit on): 38 of 60 audit >= 3 blocks with both kinds; the most are 8501 (14 = 1 wipe + 13 reflects),
-- 8554 (13 = 2 + 11), 8506 (11 = 1 + 10). Twin = 8501 with no tune.
local LIVE_RUN: Scene = { key = "live run", seed = 8501, tune = nil }

local function record(scene: Scene, audit: boolean): { string }
	local rec = MatchRecord.record({
		fps = 60,
		teamSize = 6,
		seed = scene.seed,
		blockAudit = audit,
		tune = scene.tune,
	}, RALLIES, "spec")
	expect.equal(rec.err, nil, "no invariant")
	return rec.lines
end

local cache: { [string]: { on: { string }, off: { string } } } = {}
-- T-234: keyed by the charge times too (a ChargePre234 row records on 0.4 / 0.35 s, the others on 0.57 s); T-242: and the ball (SetPre242)
-- T-244 batch report, slice 6: and the HitPre244 values (box, jump charge, buffers, bot stance speed): the pinned "(live
-- ball)" server-touch row shared the unpinned "(live ball)" recording before
local function runs(scene: Scene): { on: { string }, off: { string } }
	local key = `{scene.key}|{Tune.get("Spike.ChargeTime")}|{Tune.get("Set.ChargeTime")}|{Tune.get(
		"Receive.ChargeTime"
	)}|{Tune.get("Set.MaxSpeed")}|{Tune.get("Set.MaxSpeedMid")}|{Tune.get("Set.LiftMid")}|{Tune.get(
		"Set.TopLook"
	)}|{Tune.get("Set.LiftTop")}|{Tune.get("Receive.ArcHeight")}|{Tune.get("Receive.ArcHeightSteep")}|{Tune.get(
		"Jump.FloatTime"
	)}|{Tune.get("Jump.FloatGravityCut")}|{Tune.get("Jump.RunFloatGravityCut")}|{Tune.get(
		"Receive.BoxForward"
	)}|{Tune.get("Receive.BoxUp")}|{Tune.get("Receive.BoxSize.Thickness")}|{Tune.get("Jump.ChargeTime")}|{Tune.get(
		"Receive.BufferTime"
	)}|{Tune.get("Set.BufferTime")}|{Tune.get("Spike.BufferTime")}|{BotBrain.motion.stanceSpeed(nil)}|{Tune.get(
		"Bot.ChargeSlowRun"
	)}`
	local c = cache[key]
	if not c then
		c = { on = record(scene, true), off = record(scene, false) }
		cache[key] = c
	end
	return c :: any
end

local function isAudit(line: string): boolean
	return string.find(line, '"ev":"blockaudit"', 1, true) ~= nil
end

local function vec(v: any): Vector3
	return Vector3.new(v[1], v[2], v[3])
end

return function(test)
	-- T-263 (Spike / Set / Receive.ChargeTime 0.57 -> 0.45): scenes found on the 0.57 s charge (tests/ChargePre263); live
	-- twins on 0.45 s owed. Applied first, so the older pins win where they overlap.
	test = require("./ChargePre263")(test, {
		"each audit line is the server's touch (wipe band, launch, inside the inflated box, a real arc) (live ball)",
		"each audit line is the server's touch (wipe band, launch, inside the inflated box, a real arc) (live box)",
		"each audit line is the server's touch (wipe band, launch, inside the inflated box, a real arc) (slowed run-up)",
	})
	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a running bot sprinting through its
	-- charge, RUNUP of run-up; tests/RunPreSlow): the slowed run-up takes off earlier and slower and lands shorter,
	-- so these seeds / scenes play differently. T-253 B report slice 2: twins "<row> (slowed run-up)" at the end.
	test = require("./RunPreSlow")(test, {
		"each audit line is the server's touch (wipe band, launch, inside the inflated box, a real arc) (live ball)",
		"recording only (blockAudit on = off once the audit lines are out; one after every Block) (live ball)",
	})
	-- T-253 B slice 3: scenes found on the bots' jump before T-253 (tests/JumpPre253: binary run / stand heights,
	-- 8 + 4c stamina, no drain or lockout). T-253 B report slice 4: the "(live box)" row (seed 8519) sees no wipe on today's
	-- jump (wipes 0, reflects 7); its twin is the server-touch "(slowed run-up)" row (seed 8501, no pin: today's jump,
	-- run-up and read), with that row's mutants. The "(live ball)" pair's twins are the same "(slowed run-up)" rows.
	test = require("./JumpPre253")(test, {
		"recording only (blockAudit on = off once the audit lines are out; one after every Block) (live ball)",
		"each audit line is the server's touch (wipe band, launch, inside the inflated box, a real arc) (live ball)",
		"each audit line is the server's touch (wipe band, launch, inside the inflated box, a real arc) (live box)",
	})
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"each audit line is the server's touch (wipe band, launch, inside the inflated box, a real arc) (live ball)",
	})
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	test = require("./SpikePre226")(test, {
		"recording only (blockAudit on = off once the audit lines are out; one after every Block)",
		"each audit line is the server's touch (wipe band, launch, inside the inflated box, a real arc)",
	})
	-- T-235: the pinned scene (seed 8519) was found on the old jump float too
	test = require("./JumpPre235")(test, {
		"recording only (blockAudit on = off once the audit lines are out; one after every Block)",
		"each audit line is the server's touch (wipe band, launch, inside the inflated box, a real arc)",
	})
	local function recordingOnly(scene: Scene)
		local r = runs(scene)
		local kept = {}
		local audits, blocks = 0, 0
		for i, line in r.on do
			if isAudit(line) then
				audits += 1
				local prev = MatchLog.decode(r.on[i - 1])
				expect.equal(prev.ev, "touch", "an audit line follows its touch")
				expect.equal(prev.kind, "Block", "... a Block")
				expect.equal(prev.who, MatchLog.decode(line).who, "... by the same blocker")
			else
				if
					string.find(line, '"kind":"Block"', 1, true)
					and string.find(line, '"accepted":true', 1, true)
				then
					blocks += 1
				end
				table.insert(kept, (string.gsub(line, '"blockAudit":true,', "")))
			end
		end
		expect.equal(#kept, #r.off, "same number of lines")
		for i = 1, #r.off do
			if kept[i] ~= r.off[i] then
				error(`line {i} differs:\n{string.sub(kept[i], 1, 300)}\n{string.sub(r.off[i], 1, 300)}`)
			end
		end
		expect.truthy(audits >= 3, `audited blocks {audits}`)
		expect.equal(audits, blocks, "one audit line per accepted Block")
		for _, line in r.off do
			expect.truthy(not isAudit(line), "no audit lines without blockAudit")
		end
		expect.truthy(string.find(r.on[1], '"blockAudit":true', 1, true) ~= nil, "header says so")
	end

	local function serverTouch(scene: Scene)
		local r = runs(scene)
		local band = Config.Spike.WipeBandHeight
		local inflate = Config.Ball.Diameter / 2 + Config.Net.HitTolerance
		local wipes, reflects = 0, 0
		for i, line in r.on do
			if isAudit(line) then
				local e = MatchLog.decode(line)
				local touch = MatchLog.decode(r.on[i - 1])
				local inBand = e.upY >= e.upHalfY - band
				expect.equal(
					e.wipe,
					e.incoming == "Spike" and inBand,
					"wipe = an incoming Spike in the top band"
				)
				expect.equal(vec(touch.v0).Y > 0, e.wipe, "a wipe leaves upward, a reflect downward")
				expect.near(e.r, Config.Ball.Diameter / 2, 1e-9, "ball radius")
				local p, half = vec(e.box), vec(e.half)
				expect.truthy(
					math.abs(p.X) <= half.X + inflate + 1e-3,
					`sideways {p.X} in {half.X} + {inflate}`
				)
				expect.truthy(
					math.abs(p.Y) <= half.Y + inflate + 1e-3,
					`height {p.Y} in {half.Y} + {inflate}`
				)
				expect.truthy(math.abs(p.Z) <= half.Z + inflate + 1e-3, `depth {p.Z} in {half.Z} + {inflate}`)
				local air = e.air
				expect.truthy(air ~= nil, "a blocker is airborne")
				expect.truthy(air.tau >= 0 and air.apex > 0, "tau >= 0, apex > 0")
				expect.truthy(vec(e.root).Y <= air.peakY + 1e-3, `root {vec(e.root).Y} <= apex {air.peakY}`)
				if e.wipe then
					wipes += 1
				else
					reflects += 1
				end
			end
		end
		expect.truthy(wipes >= 1 and reflects >= 1, `both kinds seen (wipes {wipes}, reflects {reflects})`)
	end

	local ROWS: { { any } } = {
		{
			"recording only (blockAudit on = off once the audit lines are out; one after every Block)",
			recordingOnly,
		},
		{
			"each audit line is the server's touch (wipe band, launch, inside the inflated box, a real arc)",
			serverTouch,
		},
	}
	for _, r in ROWS do
		test(r[1], function()
			r[2](PINNED)
		end)
	end
	-- T-229 live twins (seed 8518 at today's default; T-234 re-pin pass: seed 8538). Mutants (tests/MatchSim emitBlockAudit, by hand, Dec 6): the audit
	-- line only for wipes (reflects skipped) fails "recording only" on both scenes (audits < blocks); the line's wipe
	-- inverted fails "the server's touch" on both scenes (wipe = an incoming Spike in the top band). Both re-checked by hand on
	-- 8538 (T-234 re-pin pass, Dec 7): the wipes-only line fails "recording only", the inverted wipe fails "the server's touch".
	for _, r in ROWS do
		test(`{r[1]} (live ball)`, function()
			r[2](LIVE)
		end)
	end
	-- T-244 batch report, slice 6: the server-touch twin on today's box (LIVE_BOX above). Mutant (by hand, Dec 8): the audit
	-- line's wipe inverted fails it ("wipe = an incoming Spike in the top band").
	test(`{ROWS[2][1]} (live box)`, function()
		serverTouch(LIVE_BOX)
	end)
	-- T-253 B report slice 2: both rows on the slowed run-up (LIVE_RUN above; the "(live ball)" pair keeps its RunPreSlow
	-- + JumpPre253 pins, the "(live box)" row its JumpPre253 pin). Mutants (by hand, Dec 8, on 8501): the audit line only
	-- for wipes fails "recording only" (audits < blocks); the line's wipe inverted fails "the server's touch".
	for _, r in ROWS do
		test(`{r[1]} (slowed run-up)`, function()
			expect.equal(Tune.get("Bot.ChargeSlowRun"), 1)
			r[2](LIVE_RUN)
		end)
	end
end
