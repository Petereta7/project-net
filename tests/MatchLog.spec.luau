--!strict
-- T-084: MatchLog v1 (JSON Lines) encode / decode, recorded headless matches, deterministic replay, match_stats.

local BotBrain = require("../src/shared/BotBrain")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")
local Timing = require("./Timing")
local expect = require("./expect")
local serde = (require :: any)("@lune/serde")

-- `ulps`: numbers may differ by a relative 1e-15 (Lune's serde parses some 17-digit floats one ulp off; MatchLog's
-- own decode is exact, checked by the re-encode).
local function deepEqual(a: any, b: any, ulps: boolean?): boolean
	if type(a) == "number" and type(b) == "number" and ulps then
		return math.abs(a - b) <= 1e-15 * math.max(1, math.abs(a))
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for k, v in a do
		if not deepEqual(v, b[k], ulps) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function indexOf(lines: { string }, needle: string, from: number?): number?
	for i = from or 2, #lines do
		if string.find(lines[i], needle, 1, true) then
			return i
		end
	end
	return nil
end

-- One recorded 6v6 match shared by the replay tests (recorded once).
local cached: MatchRecord.Recording? = nil
local function match6(): MatchRecord.Recording
	if not cached then
		cached = MatchRecord.record(
			-- T-116: recorded with the old human-like limits (the miss rows need balls that come down untouched)
			{
				fps = 60,
				teamSize = 6,
				seed = 8542, -- R-184 (T-155 one ball, off tests/OldBall): was 8505 (seeds 8505-8541 bring no untouched ball in 12 rallies on the one ball; 8542 / 8574: 1). T-153: was 8467 (light receives now pass lower; seeds 8467-8504 bring none in 12 rallies, 8505 / 8508 / 8513: 1). T-141: was 8445 (with the 0.9375 ball, seeds 8445-8466 bring none in 12 rallies; 8467: 1); T-129: was 8401
				practice = true,
				difficulty = 1,
				-- T-140: and at Ball.TimeScale 1 (the slower ball gives every bot more time; the row needs untouched balls);
				-- A-155: and Bot.ChargedPeak 0 (the narrowed charged block moves this seed's rallies: no untouched ball in 12)
				-- A-187: and Bot.DiveSearch 0 (the search digs this seed's untouched balls: none in 12)
				-- A-194: and Bot.CommitMatch 0 (the matched commit digs them too: none in 12 at 2)
				-- T-225: and the set box before T-225 (the human's taller box moves this seed's rallies: none in 12)
				-- T-227: and the receive before T-227 (the fitted 40.6-stud pass gives every bot more time: none in 12)
				tune = {
					["Bot.HumanLimits"] = 1,
					["Ball.TimeScale"] = 1,
					["Bot.ChargedPeak"] = 0,
					["Bot.DiveSearch"] = 0,
					["Bot.CommitMatch"] = 0,
					["Set.BoxUp"] = 1.6,
					["Set.BoxSize.Height"] = 3.2,
					["Set.BoxSize.Depth"] = 3,
					["Receive.ArcHeight"] = 16,
					["Receive.ArcHeightSteep"] = 16, -- T-242
					["Receive.LongDistance"] = 52.9,
					["Receive.ShortDistance"] = 16.3,
				},
			},
			12,
			"test"
		)
	end
	return cached :: MatchRecord.Recording
end

-- R-070 / T-129 (A-127): the recorded scene for the sticky-intercept rows. `noSticky` switches BotBrain.stickyIntercept
-- off (test-only BotBrain._noStickyForTests) for the contrast row; restored even if the recording errors.
local function recordR070(noSticky: boolean, seed: number?): MatchRecord.Recording
	BotBrain._noStickyForTests = noSticky
	local ok, rec = pcall(function()
		return MatchRecord.record({
			fps = 60,
			teamSize = 6,
			seed = seed or 8556, -- R-184 (T-155 one ball): was 8534 (its case gone on the one ball; see the row)
			difficulty = 1,
			tune = {
				["Bot.PartialBlock"] = 0,
				["Bot.RunAttack"] = 0,
				["Bot.ReadRun"] = 0,
				["Bot.ReceiveIntercept"] = 0,
				["Bot.AttackGridRandom"] = 0,
				["Bot.HumanLimits"] = 1, -- T-116: and with the old human-like limits, for the same reason
				["Bot.BlockCoverWindow"] = 0, -- R-108: and without the block-rebound dive window, for the same reason
				["Bot.RunUpEndsAtTakeoff"] = 0, -- R-117: and with the run-up on after landing, for the same reason
				["Bot.AttackCoverWindow"] = 0, -- R-110: and without the spike dive window, for the same reason
				["Dive.Distance"] = 14, -- T-129 / A-127: and with the old 14-stud dive, for the same reason
				["Ball.TimeScale"] = 1, -- T-140: and with the TimeScale 1 ball, for the same reason
				["Bot.DiveSearch"] = 0, -- A-187: and with the old dive path (no dive search), for the same reason
			},
		}, 7, "t")
	end)
	BotBrain._noStickyForTests = false
	if not ok then
		error(rec, 0)
	end
	return rec
end

-- R-070: bot `bot`'s covering pre-dive survives the spike by `spiker`, `frame` = a few frames after it (sticky on)
local function r070Regression(seed: number, frame: number, spiker: number, bot: number)
	local rec = recordR070(false, seed)
	local r = MatchRecord.replay(rec.lines, frame)
	expect.truthy(r.ok and r.stopped and r.sim ~= nil, `stopped: {r.reason}`)
	local sim = r.sim :: any
	expect.equal(sim.ball.kind, "Spike")
	expect.equal(sim.ball.toucher, spiker)
	local task = sim.byId[bot].task
	expect.truthy(
		task ~= nil and task.kind == "predive",
		`bot {bot} still plays the ball ({task and task.kind})`
	)
	for _, line in rec.lines do
		local e = MatchLog.decode(line)
		if e.ev == "miss" then
			expect.truthy(e.detail ~= "dropped", `a dropped intercept at frame {e.frame}`)
		end
	end
end
-- R-070 contrast: the same seed with the sticky intercept off has a `dropped` miss
local function r070Contrast(seed: number)
	local rec = recordR070(true, seed)
	local dropped = 0
	for _, line in rec.lines do
		local e = MatchLog.decode(line)
		if e.ev == "miss" and e.detail == "dropped" then
			dropped += 1
		end
	end
	expect.truthy(
		dropped >= 1,
		"no `dropped` miss without the sticky intercept: the R-070 scene is gone, re-find it (seeds 8500-8559)"
	)
end

return function(test)
	-- T-263 (Spike / Set / Receive.ChargeTime 0.57 -> 0.45): scenes found on the 0.57 s charge (tests/ChargePre263); live
	-- twins on 0.45 s owed. Applied first, so the older pins win where they overlap.
	test = require("./ChargePre263")(test, {
		"R-070 regression: bot 102's covering pre-dive survives the spike's replan (seed 8512 frame 1626) (live box)",
		"R-070 contrast: seed 8512 with the sticky intercept off drops the ball (else the row above is empty) (live box)",
		"R-070 regression: bot 1's covering pre-dive survives the spike's replan (seed 8522 frame 2354) (live ball)",
		"R-070 contrast: seed 8522 with the sticky intercept off drops the ball (else the row above is empty) (live ball)",
		"R-070 regression: bot 102's covering pre-dive survives the spike's replan (seed 8585 frame 1606) (slowed run-up)",
		"R-070 contrast: seed 8585 with the sticky intercept off drops the ball (else the row above is empty) (slowed run-up)",
	})
	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a running bot sprinting through its
	-- charge, RUNUP of run-up; tests/RunPreSlow): the slowed run-up takes off earlier and slower and lands shorter,
	-- so these seeds / scenes play differently. Live twins: the `(slowed run-up)` rows (T-253 B report slice 3).
	test = require("./RunPreSlow")(test, {
		"R-070 contrast (T-129 / A-127): the same scene with the sticky intercept off drops the ball (else the row above is empty)",
		"R-070 contrast: seed 8512 with the sticky intercept off drops the ball (else the row above is empty) (live box)",
		"R-070 contrast: seed 8522 with the sticky intercept off drops the ball (else the row above is empty) (live ball)",
		"R-070 regression: bot 1's covering pre-dive survives the spike's replan (seed 8522 frame 2354) (live ball)",
		"R-070 regression: bot 102's covering pre-dive survives the spike's replan (seed 8512 frame 1626) (live box)",
		"R-074 / R-065: owners that never press (ownersMiss): backups are assigned, and nothing is refused (no stale backup) (live box)",
	})
	-- T-253 B slice 4 (A-254): scenes found on the threat read before A-254 (tests/ReadPre254: Bot.ReadTiming 0, every
	-- read at Bot.ReadCharge); live twins: T-253 B's report commit
	test = require("./ReadPre254")(test, {
		"R-070 contrast: seed 8522 with the sticky intercept off drops the ball (else the row above is empty) (live ball)",
		"R-070 regression (seed 8556 frame 720 on the one ball (R-184); seed 8534 frame 1488 at Dive 14 + TimeScale 1 (T-140 / T-141); seed 8524 frame 1879 before T-141, seed 8523 frame 2014 before T-127, seed 8507 frame 2497 before R-153, seed 8506 frame 2429 before R-066 step 3, frame 2929 before R-075, seed 8512 frame 2435 before R-074): bot 5's covering pre-dive survives the spike's replan",
		"R-070 regression: bot 1's covering pre-dive survives the spike's replan (seed 8522 frame 2354) (live ball)",
		"R-070 regression: bot 102's covering pre-dive survives the spike's replan (seed 8512 frame 1626) (live box)",
	})
	-- T-253 B slice 3: scenes found on the bots' jump before T-253 (tests/JumpPre253: binary run / stand heights,
	-- 8 + 4c stamina, no drain or lockout). T-253 B report slice 4: every row here also carries RunPreSlow except
	-- the seed-list R-070 regression (8556), which fails with this pin lifted ("expected Spike, got Receive": another
	-- rally); all of them share the `(slowed run-up)` twins (8585 / 8515, no pin: today's jump, run-up and read).
	test = require("./JumpPre253")(test, {
		"R-070 regression: bot 1's covering pre-dive survives the spike's replan (seed 8522 frame 2354) (live ball)",
		"R-070 contrast: seed 8512 with the sticky intercept off drops the ball (else the row above is empty) (live box)",
		"R-074 / R-065: owners that never press (ownersMiss): backups are assigned, and nothing is refused (no stale backup) (live box)",
		"R-070 regression (seed 8556 frame 720 on the one ball (R-184); seed 8534 frame 1488 at Dive 14 + TimeScale 1 (T-140 / T-141); seed 8524 frame 1879 before T-141, seed 8523 frame 2014 before T-127, seed 8507 frame 2497 before R-153, seed 8506 frame 2429 before R-066 step 3, frame 2929 before R-075, seed 8512 frame 2435 before R-074): bot 5's covering pre-dive survives the spike's replan",
		"R-070 contrast (T-129 / A-127): the same scene with the sticky intercept off drops the ball (else the row above is empty)",
		"R-070 contrast: seed 8522 with the sticky intercept off drops the ball (else the row above is empty) (live ball)",
		"R-070 regression: bot 102's covering pre-dive survives the spike's replan (seed 8512 frame 1626) (live box)",
	})
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"R-070 regression (seed 8556 frame 720 on the one ball (R-184); seed 8534 frame 1488 at Dive 14 + TimeScale 1 (T-140 / T-141); seed 8524 frame 1879 before T-141, seed 8523 frame 2014 before T-127, seed 8507 frame 2497 before R-153, seed 8506 frame 2429 before R-066 step 3, frame 2929 before R-075, seed 8512 frame 2435 before R-074): bot 5's covering pre-dive survives the spike's replan",
		"R-070 regression: bot 1's covering pre-dive survives the spike's replan (seed 8522 frame 2354) (live ball)",
		"R-070 contrast: seed 8522 with the sticky intercept off drops the ball (else the row above is empty) (live ball)",
		"R-074 / R-065: owners that never press (ownersMiss): backups are assigned, and nothing is refused (no stale backup)",
		"R-074 / R-065: owners that never press (ownersMiss): backups are assigned, and nothing is refused (no stale backup) (live ball)",
	})
	-- T-234: scenes found on the charge times before T-234 (0.4 / 0.35 s); tests/ChargePre234; live twins: T-234 re-pin pass
	test = require("./ChargePre234")(test, {
		"R-070 contrast (T-129 / A-127): the same scene with the sticky intercept off drops the ball (else the row above is empty)",
		"R-074 / R-065: owners that never press (ownersMiss): backups are assigned, and nothing is refused (no stale backup)",
		"R-070 regression (seed 8556 frame 720 on the one ball (R-184); seed 8534 frame 1488 at Dive 14 + TimeScale 1 (T-140 / T-141); seed 8524 frame 1879 before T-141, seed 8523 frame 2014 before T-127, seed 8507 frame 2497 before R-153, seed 8506 frame 2429 before R-066 step 3, frame 2929 before R-075, seed 8512 frame 2435 before R-074): bot 5's covering pre-dive survives the spike's replan",
	})
	-- T-227: scenes built on the pre-T-227 pass (ArcHeight 16, 52.9 / 16.3); the taller fitted pass changes the play
	-- (set options, timing, seeds), not the logic these rows check (tests/ReceivePre227)
	-- T-229 part 2: no live scene on today's receive either: the part 1 scan below ran with no pin at all (today's spike
	-- and today's receive together), seeds 8500-8999, and found no `dropped` miss; both pins stay
	test = require("./ReceivePre227")(test, {
		"R-070 contrast (T-129 / A-127): the same scene with the sticky intercept off drops the ball (else the row above is empty)",
		"R-070 regression (seed 8556 frame 720 on the one ball (R-184); seed 8534 frame 1488 at Dive 14 + TimeScale 1 (T-140 / T-141); seed 8524 frame 1879 before T-141, seed 8523 frame 2014 before T-127, seed 8507 frame 2497 before R-153, seed 8506 frame 2429 before R-066 step 3, frame 2929 before R-075, seed 8512 frame 2435 before R-074): bot 5's covering pre-dive survives the spike's replan",
	})
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	-- T-229: no live scene for the two R-070 rows. Their finder (recordR070's tune, sticky intercept off, 7 rallies, a
	-- `not_assigned` / `dropped` miss, then sticky on: no drop and the bot's pre-dive kept after the spike) re-run on
	-- today's spike + receive (no pins), seeds 8500-8999: no seed has a `dropped` miss at all. Miss tally with sticky
	-- off, seeds 8500-8559: old balls unreachable 112, not_assigned 137, dropped 3, committed_elsewhere 1, wrong_press 2;
	-- live unreachable 122, not_assigned 118, dropped 0, wrong_press 2. The same finder on the old balls finds 8556
	-- (frame 741, bot 3, spike 717 by 102: pre-dive kept), so the scan works; the live ball gives no covering pre-dive
	-- for a replan to drop. The pins keep guarding the sticky intercept.
	test = require("./SpikePre226")(test, {
		"R-070 regression (seed 8556 frame 720 on the one ball (R-184); seed 8534 frame 1488 at Dive 14 + TimeScale 1 (T-140 / T-141); seed 8524 frame 1879 before T-141, seed 8523 frame 2014 before T-127, seed 8507 frame 2497 before R-153, seed 8506 frame 2429 before R-066 step 3, frame 2929 before R-075, seed 8512 frame 2435 before R-074): bot 5's covering pre-dive survives the spike's replan",
		"R-070 contrast (T-129 / A-127): the same scene with the sticky intercept off drops the ball (else the row above is empty)",
	})
	-- T-235: the same scenes on the jump float before T-235 (tests/JumpPre235)
	test = require("./JumpPre235")(test, {
		"R-070 regression (seed 8556 frame 720 on the one ball (R-184); seed 8534 frame 1488 at Dive 14 + TimeScale 1 (T-140 / T-141); seed 8524 frame 1879 before T-141, seed 8523 frame 2014 before T-127, seed 8507 frame 2497 before R-153, seed 8506 frame 2429 before R-066 step 3, frame 2929 before R-075, seed 8512 frame 2435 before R-074): bot 5's covering pre-dive survives the spike's replan",
		"R-070 contrast (T-129 / A-127): the same scene with the sticky intercept off drops the ball (else the row above is empty)",
	})
	test("encode: sorted keys, Vector3 as [x,y,z], shortest exact numbers, escapes, NaN as null", function()
		expect.equal(MatchLog.encode({ b = 1, a = "x", c = true }), '{"a":"x","b":1,"c":true}')
		expect.equal(MatchLog.encode(Vector3.new(1, -2, 0.5)), "[1,-2,0.5]")
		expect.equal(MatchLog.encode({ 1, 2, 3 }), "[1,2,3]")
		expect.equal(MatchLog.encode({}), "{}")
		expect.equal(MatchLog.encode(0.1), "0.1")
		expect.equal(MatchLog.decode(MatchLog.encode(1 / 3)), 1 / 3)
		expect.equal(MatchLog.decode(MatchLog.encode(-1e-300)), -1e-300)
		expect.equal(MatchLog.encode(0 / 0), "null")
		expect.equal(MatchLog.encode(math.huge), "null")
		expect.equal(MatchLog.encode('a"b\\c\nd\1'), '"a\\"b\\\\c\\nd\\u0001"')
		expect.equal(MatchLog.decode(MatchLog.encode('a"b\\c\nd\1')), 'a"b\\c\nd\1')
		expect.equal(MatchLog.encode({ f = function() end, x = 1 }), '{"x":1}')
	end)

	test("decode: objects, arrays, literals, nesting; malformed text errors", function()
		local v = MatchLog.decode(' {"a": [1, 2.5e1, -3], "b": {"c": null, "d": false}, "e": "\\u0041"} ')
		expect.truthy(deepEqual(v, { a = { 1, 25, -3 }, b = { d = false }, e = "A" }), "decoded")
		for _, bad in { "{", '{"a" 1}', "[1,]", "tru", '"open', "1 2", '{"a":1,}', "" } do
			expect.equal(pcall(MatchLog.decode, bad), false, `malformed: {bad}`)
		end
	end)

	test("hash: FNV-1a 32 test vectors; the Config hash is stable", function()
		expect.equal(MatchLog.hash(""), "811c9dc5")
		expect.equal(MatchLog.hash("a"), "e40c292c")
		expect.equal(MatchLog.hash("foobar"), "bf9cf968")
		local Config = require("../src/shared/Config")
		expect.equal(MatchLog.configHash(Config), MatchLog.configHash(Config))
	end)

	test("a recorded match round-trips: every line decodes and re-encodes to itself; serde agrees", function()
		local rec = match6()
		expect.equal(rec.err, nil)
		expect.truthy(#rec.lines > 200, `events: {#rec.lines}`)
		local kinds: { [string]: number } = {}
		for i, line in rec.lines do
			local v = MatchLog.decode(line)
			expect.equal(MatchLog.encode(v), line, `line {i}`)
			if i <= 50 or i % 97 == 0 then
				expect.truthy(deepEqual(v, serde.decode("json", line), true), `serde line {i}`)
			end
			kinds[v.ev] = (kinds[v.ev] or 0) + 1
		end
		for _, ev in { "header", "rally", "decision", "touch", "point", "snap", "land" } do
			expect.truthy((kinds[ev] or 0) > 0, `has {ev} events`)
		end
		expect.equal(kinds.header, 1)
		expect.equal(kinds.point, 12)
		expect.truthy((kinds.freeze or 0) > 0, "practice Stillpoint: freeze events")
		local whole = MatchLog.join(rec.lines)
		expect.truthy(deepEqual(MatchLog.split(whole), rec.lines), "join / split")
	end, { slow = true })

	test("CI: one 6v6 match records and replays with 0 mismatches (cost guard < 30 ms / event)", function()
		-- R-105: timed through tests/Timing (a run = record + replay; min of up to 5 runs, stops at the first under the
		-- limit, so a pass costs one match; the limit is the budget x the calibration scale). Every run is the same
		-- seeded match; the assertions below check the last one.
		local rec: MatchRecord.Recording = nil :: any
		local r: MatchRecord.ReplayResult = nil :: any
		local timing = Timing.budgetOk(function(): number?
			rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = 8402, difficulty = 1 }, 12, "ci")
			r = MatchRecord.replay(rec.lines)
			return #rec.lines
		end, 30)
		print(
			string.format(
				"    6v6 12 rallies: %d events, record + replay per event: %s",
				#rec.lines,
				timing.text
			)
		)
		expect.equal(rec.err, nil)
		expect.equal(r.ok, true, `{r.reason} line {r.line}: {r.expected} / {r.got}`)
		-- The cost guard, per event (record + replay) so it doesn't move with rally length. T-090 part 7: a total of
		-- 12 s (8 before T-090) broke when fewer spikes were blocked: the same 12 rallies went from 1305 to 1595 events
		-- (more digs). Measured 6.6-7.3 ms / event alone, ~8.5 ms in the full suite (under Lune the replay, the second
		-- match in one process, runs ~2x slower than the first; Luau has no full collectgarbage).
		-- T-093 3b: os.clock is wall time in Luau (Lune has no CPU clock), so the 12 ms / event bound failed whenever Studio
		-- or another coder's sim loaded the PC. The row is in the slow tier now, and the bound is a generous catastrophe
		-- guard (~3.5x the 8.5 ms / event seen in the full suite): it still catches an accidental O(n^2) or a per-frame deep
		-- copy, not load. The 0-mismatch assertions above stay strict.
		-- R-105: the same 30 ms / event, now min-of-runs vs the calibration-scaled limit (a load flake failed at 30.70).
		expect.truthy(timing.ok, `ms / event: {timing.text}`)
	end, { slow = true, nocache = true }) -- a wall-clock budget row (T-123 part 2 amendment): never cached

	test("50-rally recordings replay with 0 mismatches at 30 / 60 / 144 fps", function()
		for _, fps in { 30, 60, 144 } do
			-- 1v1 keeps CI fast (spikes, digs and Stillpoint included); tools/match_record runs 6v6 at every fps.
			local rec =
				MatchRecord.record({ fps = fps, teamSize = 1, seed = 8410 + fps, practice = true }, 50, "t")
			expect.equal(rec.err, nil, `fps {fps}`)
			local r = MatchRecord.replay(rec.lines)
			expect.equal(r.ok, true, `fps {fps}: {r.reason} line {r.line}`)
		end
	end, { slow = true })

	test("an altered log is caught: a touch power, a decision, the Config hash", function()
		local lines = table.clone(match6().lines)
		local i = indexOf(lines, '"accepted":true') :: number
		local e = MatchLog.decode(lines[i])
		e.power += 0.5
		lines[i] = MatchLog.encode(e)
		local r = MatchRecord.replay(lines)
		expect.equal(r.ok, false)
		expect.equal(r.reason, "mismatch")
		expect.equal(r.line, i)

		lines = table.clone(match6().lines)
		local d = indexOf(lines, '"action":"jump"') :: number
		local dec = MatchLog.decode(lines[d])
		dec.params.charge = (dec.params.charge or 0) + 0.1
		lines[d] = MatchLog.encode(dec)
		r = MatchRecord.replay(lines)
		expect.equal(r.line, d, "a changed decision")

		lines = table.clone(match6().lines)
		local h = MatchLog.decode(lines[1])
		h.configHash = "00000000"
		lines[1] = MatchLog.encode(h)
		r = MatchRecord.replay(lines)
		expect.equal(r.reason, "config")

		-- A truncated log, with a different sha (ignored: a replay on a later commit with the same Config is fine):
		-- the only mismatch is the missing last event.
		lines = MatchRecord.record({ fps = 60, teamSize = 1, seed = 8430, practice = true }, 4, "t").lines
		table.remove(lines)
		h = MatchLog.decode(lines[1])
		h.sha = "abcdef0"
		lines[1] = MatchLog.encode(h)
		r = MatchRecord.replay(lines)
		expect.equal(r.reason, "mismatch", "a truncated log")
		expect.equal(r.line, #lines + 1)
	end, { slow = true })

	test("an invariant failure ends the log with invariant_fail (name + dump)", function()
		local rec = MatchRecord.record({ fps = 60, teamSize = 2, seed = 8420 }, 3, "t", function(sim)
			sim.bots[1].stamina.value = -5
		end)
		expect.truthy(rec.err ~= nil, "violation")
		local last = MatchLog.decode(rec.lines[#rec.lines])
		expect.equal(last.ev, "invariant_fail")
		expect.truthy(string.find(last.name, "stamina", 1, true) ~= nil, last.name)
		expect.truthy(string.find(last.dump, "bot 1", 1, true) ~= nil, "dump")
	end)

	test(
		"match_stats: kill / stuff block / ace / serve error / dig / Stillpoint point / rejections",
		function()
			local function touch(team: string, kind: string, serve: boolean?): any
				return {
					ev = "touch",
					team = team,
					kind = kind,
					serve = serve == true,
					accepted = true,
					t = 0,
					frame = 0,
				}
			end
			local function rally(serving: string, t: number): any
				return { ev = "rally", serving = serving, t = t }
			end
			local function point(team: string, reason: string, t: number): any
				return { ev = "point", team = team, reason = reason, t = t, score = { A = 0, B = 0 } }
			end
			local events = {
				-- 1: ace
				rally("A", 0),
				touch("A", "Serve", true),
				point("A", "In", 2),
				-- 2: receive, set, spike -> kill (side-out)
				rally("A", 2),
				touch("A", "Serve", true),
				touch("B", "Receive"),
				touch("B", "Set"),
				touch("B", "Spike"),
				point("B", "In", 6),
				-- 3: spike stuffed by a block
				rally("B", 6),
				touch("B", "Serve", true),
				touch("A", "Receive"),
				touch("A", "Set"),
				touch("A", "Spike"),
				touch("B", "Block"),
				point("B", "In", 10),
				-- 4: serve out
				rally("B", 10),
				touch("B", "Serve", true),
				point("A", "Out", 11),
				-- 5: spike dug, played on, then the attack goes out; a Stillpoint by A; one rejected touch
				rally("A", 11),
				touch("A", "Serve", true),
				touch("B", "Receive"),
				touch("B", "Set"),
				{ ev = "freeze", team = "B", t = 13 },
				touch("B", "Spike"),
				{
					ev = "touch",
					team = "A",
					kind = "Block",
					accepted = false,
					reason = "late",
					who = 3,
					t = 14,
					frame = 840,
				},
				-- R-053: a contest: 1 won, 2 (later, never judged) and 4 (earlier, rejected) lost
				{
					ev = "contest",
					who = 1,
					team = "A",
					kind = "Dive",
					at = 14.5,
					frame = 870,
					losers = {
						{ who = 2, team = "A", kind = "Dive", at = 14.51, reason = "stale" },
						{ who = 4, team = "B", kind = "Block", at = 14.49, reason = "already_blocked" },
					},
				},
				touch("A", "Dive"),
				touch("A", "Set"),
				touch("A", "Spike"),
				point("B", "Out", 17),
			}
			local s = MatchRecord.summarise({ events })
			local c = s.counts
			expect.equal(c.rallies, 5)
			expect.equal(c.serves, 5)
			expect.equal(c.aces, 1)
			expect.equal(c.serveErrors, 1)
			expect.equal(c.sideOuts, 3) -- rallies 2, 4, 5
			expect.equal(c.attacks, 4)
			expect.equal(c.kills, 1)
			expect.equal(c.stuffBlocks, 1)
			expect.equal(c.blockTouches, 1)
			expect.equal(c.attackErrors, 1)
			expect.equal(c.digs, 1)
			expect.equal(c.stillpoints, 1)
			expect.equal(c.stillpointPoints, 1)
			expect.equal(c.rejected, 1)
			expect.equal(s.rejected[1].reason, "late")
			expect.equal(c["points_Out"], 2)
			local text = table.concat(MatchRecord.report(s), "\n")
			expect.truthy(string.find(text, "Block_late: 1", 1, true) ~= nil, text)
			expect.equal(c.contests, 1)
			expect.equal(c.contestLosers, 2)
			expect.equal(c.contestWonLater or 0, 0) -- the earlier loser was rejected for its own reason
			expect.near(s.contests[1].gap, 0.01, 1e-9)
			expect.equal(s.contests[2].sameTeam, false)
			expect.truthy(string.find(text, "won by a later request 0", 1, true) ~= nil, text)
		end
	)

	test(
		"R-054 dig reach rows: un-blocked attacks with a digreach event only; slack = flight - tti; histogram",
		function()
			local function touch(team: string, kind: string, who: number): any
				return { ev = "touch", team = team, kind = kind, who = who, accepted = true, t = 0, frame = 0 }
			end
			local function reach(who: number, tti: number, ideal: number, isIn: boolean): any
				return {
					ev = "digreach",
					who = who,
					team = "B",
					flight = 0.25,
					tti = tti,
					ttiIdeal = ideal,
					ttiNoReact = 0.1,
					isIn = isIn,
					t = 0,
					frame = 0,
				}
			end
			local events = {
				-- un-blocked kill, unreachable at contact, reachable from the ideal spot
				{ ev = "rally", serving = "A", t = 0 },
				touch("A", "Serve", 1),
				touch("B", "Receive", 7),
				touch("B", "Spike", 8),
				reach(8, 0.75, 0.2, true),
				{ ev = "point", team = "B", reason = "In", t = 3, score = { A = 0, B = 1 } },
				-- blocked: excluded
				{ ev = "rally", serving = "B", t = 3 },
				touch("B", "Spike", 9),
				reach(9, 0.2, 0.2, true),
				touch("A", "Block", 2),
				{ ev = "point", team = "A", reason = "In", t = 5, score = { A = 1, B = 1 } },
				-- reachable and dug
				{ ev = "rally", serving = "A", t = 5 },
				touch("B", "Spike", 10),
				reach(10, 0.2, 0.1, true),
				touch("A", "Receive", 3),
				touch("A", "Set", 4),
				{ ev = "point", team = "B", reason = "In", t = 8, score = { A = 1, B = 2 } },
				-- lands out: a row, but not in the in-court histogram
				{ ev = "rally", serving = "A", t = 8 },
				touch("B", "Spike", 11),
				reach(11, 0.5, 0.5, false),
				{ ev = "point", team = "A", reason = "Out", t = 9, score = { A = 2, B = 2 } },
			}
			local s = MatchRecord.summarise({ events })
			expect.equal(#s.reach, 3)
			expect.near(s.reach[1].slack, -0.5, 1e-9)
			expect.near(s.reach[1].slackIdeal, 0.05, 1e-9)
			expect.equal(s.reach[1].dug, false)
			expect.equal(s.reach[2].dug, true)
			expect.equal(s.reach[3].isIn, false)
			local text = table.concat(MatchRecord.reachReport(s), "\n")
			expect.truthy(string.find(text, "2 un-blocked attacks landing in, 1 out", 1, true) ~= nil, text)
			expect.truthy(string.find(text, "at contact      reachable 50.0 %", 1, true) ~= nil, text)
			expect.truthy(string.find(text, "ideal spot      reachable 100.0 %", 1, true) ~= nil, text)
			expect.truthy(string.find(text, "dug when reachable at contact: 1 / 1", 1, true) ~= nil, text)
		end
	)
	test(
		"T-094: miss events carry a known reason and a consistent slack; --stop replays up to a miss's frame",
		function()
			local BotTeam = require("../src/shared/BotTeam")
			local known: { [string]: boolean } = { unreachable = true }
			for _, r in BotTeam.MISS_REASONS do
				known[r] = true
			end
			local events = {}
			local first: any = nil
			for _, line in match6().lines do
				local e = MatchLog.decode(line)
				table.insert(events, e)
				if e.ev == "miss" then
					expect.truthy(known[e.reason], `reason {e.reason}`)
					expect.equal(e.reachable, e.reason ~= "unreachable")
					if e.reachable then
						expect.truthy(e.slack >= 0, `reachable slack {e.slack}`)
					else
						expect.truthy(e.slack < 0, `unreachable slack {e.slack}`)
					end
					first = first or e
				end
			end
			expect.truthy(first ~= nil, "12 rallies have at least one ball that came down untouched")
			local s = MatchRecord.summarise({ events })
			local text = table.concat(MatchRecord.missReport(s), "\n")
			expect.truthy(string.find(text, "missed balls (T-094)", 1, true) ~= nil, text)
			local r = MatchRecord.replay(match6().lines, first.frame)
			expect.truthy(r.ok and r.stopped, `stopped: {r.reason}`)
			expect.truthy(
				r.sim ~= nil and (r.sim :: any).frame == first.frame,
				"the sim is handed back at the miss's frame"
			)
		end,
		{ slow = true }
	)
	test(
		"R-070 regression (seed 8556 frame 720 on the one ball (R-184); seed 8534 frame 1488 at Dive 14 + TimeScale 1 (T-140 / T-141); seed 8524 frame 1879 before T-141, seed 8523 frame 2014 before T-127, seed 8507 frame 2497 before R-153, seed 8506 frame 2429 before R-066 step 3, frame 2929 before R-075, seed 8512 frame 2435 before R-074): bot 5's covering pre-dive survives the spike's replan",
		function()
			-- Bot 102's spike at frame 720. Without the sticky intercept the replan after it drops bot 3's covering task and
			-- the ball comes down at frame 744 (`not_assigned:dropped`); with it, 3's pre-dive is kept (it holds it from
			-- frame 700, dives at 742) and nothing is dropped.
			-- (R-184, T-155's one ball, off tests/OldBall: seed 8534's case is gone; found again the same way, seeds
			-- 8500-8559: only 8556 qualifies.)
			-- (T-140 / T-141: recorded at Ball.TimeScale 1; the 0.9375 ball (not tunable) changed the rallies, so seed
			-- 8524's case is gone; found again the same way, seeds 8500-8559: only 8534 qualifies.)
			-- (T-127's block hitbox (Block.BoxUp / Height / Width) changed the rallies, so seed 8523's case is gone; found
			-- again the same way, seeds 8500-8559: only 8524 qualifies.)
			-- (R-153's lowered bot dive root changed the rallies, so seed 8507's case is gone; found again the same way,
			-- seeds 8500-8539: 8523, 8524 and 8539 qualify.)
			-- (R-074, R-075's visible-state read, then R-066 step 3's actions at the planned instant changed the rallies,
			-- so the earlier cases are gone; each was found again with the sticky call switched off, seeds 8500-8519.)
			-- T-090 part 9c: recorded with part 7's block (Bot.PartialBlock 0) so the rally is the one this row was found on;
			-- T-104 part 1: and with standing attacks / reads (Bot.RunAttack 0, Bot.ReadRun 0), for the same reason.
			-- R-063 fix 1: and with the old exact-point receive (Bot.ReceiveIntercept 0), for the same reason.
			-- A-088 item 2: and with the fixed attack grid (Bot.AttackGridRandom 0), for the same reason.
			-- T-129 / A-127: and with the old 14-stud dive, for the same reason (at 21 no seed 8500-8559 has the case); the
			-- contrast row below records the same scene with the sticky call off and must see the `dropped` miss.
			r070Regression(8556, 722, 102, 3)
		end,
		{ slow = true }
	)
	test(
		"R-070 contrast (T-129 / A-127): the same scene with the sticky intercept off drops the ball (else the row above is empty)",
		function()
			r070Contrast(8556)
		end,
		{ slow = true }
	)
	-- T-234 re-pin pass: both R-070 rows on today's Config (the rows above keep their ChargePre234 / ReceivePre227 /
	-- SpikePre226 / JumpPre235 pins). The finder (recordR070's tune, sticky intercept off, 7 rallies, a `dropped` miss;
	-- then sticky on: no drop and the bot's pre-dive kept after the spike) re-run Dec 7, seeds 8500-8999: three `dropped`
	-- misses (T-229 found none on its ball): 8522 (bot 1, spike 2349 by 105, ball down 2381), 8625 (bot 102, spike 2044
	-- by 5), 8812 (bot 3, spike 1952 by 104); all three pass sticky on (pre-dive at spike + 1 / 3 / 5 / 10 frames, 0
	-- drops). Miss tally sticky off: not_assigned 552, dropped 3, unreachable 854, wrong_press 78, committed_elsewhere 9.
	-- The twins take 8522, 5 frames after the spike. Mutant (by hand, Dec 7): the sticky intercept off through the
	-- recording and the replay fails the regression twin, "bot 1 still plays the ball (base)"; the contrast twin is that
	-- recording's `dropped` miss.
	test(
		"R-070 regression: bot 1's covering pre-dive survives the spike's replan (seed 8522 frame 2354) (live ball)",
		function()
			r070Regression(8522, 2354, 105, 1)
		end,
		{ slow = true }
	)
	test(
		"R-070 contrast: seed 8522 with the sticky intercept off drops the ball (else the row above is empty) (live ball)",
		function()
			r070Contrast(8522)
		end,
		{ slow = true }
	)
	local R074_ROW =
		"R-074 / R-065: owners that never press (ownersMiss): backups are assigned, and nothing is refused (no stale backup)"
	local function r074Row(seed: number?)
		-- seed 8502, 20 rallies: 10 set / 2 receive backups. Each backup decides at the owner's press + 2 x latency +
		-- one frame (BotBrain.backupDecideAt), so it presses only if its box still meets the ball from then. Today
		-- none does: the ball is past every box by then (Q-025), and the backup stays as cover.
		local rec = MatchRecord.record({
			fps = 60,
			teamSize = 6,
			seed = seed or 8502,
			difficulty = 1,
			ownersMiss = true,
			tune = { ["Ball.TimeScale"] = 1 }, -- T-140: the rallies this row was counted on
		}, 20, "t")
		local logs = {}
		local skipped = 0
		for _, line in rec.lines do
			local e = MatchLog.decode(line)
			table.insert(logs, e)
			if e.ev == "decision" and e.action == "skip_press" then
				skipped += 1
			end
		end
		local c = MatchRecord.summarise({ logs }).counts
		expect.truthy(skipped > 0, "owners skipped their presses")
		expect.truthy((c.backupsSet or 0) + (c.backupsReceive or 0) > 0, "backups assigned")
		expect.equal(c.rejected or 0, 0, "no refused touch (no stale backup)")
		expect.equal(c.invariantFails or 0, 0)
	end
	test(R074_ROW, function()
		r074Row()
	end, { slow = true })
	-- T-234 re-pin pass: the same row on today's Config (the row above keeps its ChargePre234 pin). Seed 8502 passes as
	-- is. Mutant (by hand, Dec 7, on this twin): BotBrain.backupWorth always false fails "backups assigned". (A
	-- backupDecideAt with no 2 x latency wait still passes here: with ownersMiss no owner touch lands for a backup to
	-- be stale behind.)
	test(`{R074_ROW} (live ball)`, function()
		r074Row()
	end, { slow = true })
	-- T-244 batch report, slice 3: the R-070 / R-074 rows on today's box (the rows above keep their HitPre244 pin). Both
	-- finders re-run Dec 8 on bfbf7249, seeds 8500-8999, unpinned:
	-- * R-070 (recordR070's tune, sticky off, 7 rallies): 65 `dropped` misses (3 on 1cb2ec23; seed 8522's is gone). Sticky
	--   on: 49 keep the bot's pre-dive at spike + 1 / 3 / 5 / 10 frames with 0 drops; 15 diverge before the spike (a
	--   different rally, no scene); 1 fails: seed 8904 (spike 901 by 3): B's replan keeps 105's pre-dive and replaces
	--   106's, 105 dives and misses, the ball drops at 106 (frame 928, slack 0.038). Reported in STATUS-B (slice 3), not
	--   a twin. The twins take 8512 (bot 102, spike 1621 by 4, ball down 1644), 5 frames after the spike. Mutant (by
	--   hand, Dec 8): the sticky intercept off through the recording and the replay fails the regression twin.
	-- * R-074 (ownersMiss, 20 rallies): seed 8502 has no backup today (20 receive plans, slack >= Bot.BackupSlack on
	--   every one: the box 0.55 forward / 0.95 up reaches the serve sooner). 179 of 500 seeds have backups, none refused,
	--   no invariant fail; the twin takes 8541 (2 set + 2 receive backups, 4 saves). Mutant (by hand, Dec 8):
	--   BotBrain.backupWorth always false fails "backups assigned".
	test(
		"R-070 regression: bot 102's covering pre-dive survives the spike's replan (seed 8512 frame 1626) (live box)",
		function()
			r070Regression(8512, 1626, 4, 102)
		end,
		{ slow = true }
	)
	test(
		"R-070 contrast: seed 8512 with the sticky intercept off drops the ball (else the row above is empty) (live box)",
		function()
			r070Contrast(8512)
		end,
		{ slow = true }
	)
	test(`{R074_ROW} (live box)`, function()
		r074Row(8541)
	end, { slow = true })

	-- T-253 B report slice 3: the R-070 / R-074 rows on the slowed run-up (Bot.ChargeSlowRun 1, hash 825e222e; the rows
	-- above keep their RunPreSlow pins: with it lifted 8556 / 8522 / 8512 have no `dropped` miss, 8522 / 8512 replay
	-- another rally and 8541 has no backup). Both finders re-run Dec 8, unpinned:
	-- * R-070 (recordR070's tune, sticky off, 7 rallies), seeds 8500-8999: 4 `dropped` misses, 8585 (bot 102, spike 1601
	--   by 3, ball down 1620), 8707 (bot 6, spike 1328 by 102), 8734 (bot 3, spike 2388 by 103), 8774 (bot 101, spike
	--   435 by 5); all four pass sticky on (the same spike, pre-dive at spike + 1 / 3 / 5 / 10 frames, 0 drops). The twins
	--   take 8585, 5 frames after the spike. Mutant (by hand, STATUS-B slice 3): the sticky intercept off through the
	--   recording and the replay fails the regression twin (at the spike check: without it the rally already differs
	--   before frame 1601).
	-- * R-074 (ownersMiss, 20 rallies), seeds 8500-8559: 27 have backups, none refused, no invariant fail; every one is a
	--   receive backup (0 set backups on all 60; the old run-up too: 18 seeds, all receive). The twin takes 8515 (3
	--   receive backups, 3 saves). Mutant (by hand, STATUS-B slice 3): BotBrain.backupWorth always false fails "backups
	--   assigned".
	test(
		"R-070 regression: bot 102's covering pre-dive survives the spike's replan (seed 8585 frame 1606) (slowed run-up)",
		function()
			r070Regression(8585, 1606, 3, 102)
		end,
		{ slow = true }
	)
	test(
		"R-070 contrast: seed 8585 with the sticky intercept off drops the ball (else the row above is empty) (slowed run-up)",
		function()
			r070Contrast(8585)
		end,
		{ slow = true }
	)
	test(`{R074_ROW} (slowed run-up)`, function()
		r074Row(8515)
	end, { slow = true })

	test(
		"R-069 fix 2 / A-062: ownersMiss with Bot.Reflex 2: the backup dives for the visibly missed ball and saves more than at 0",
		function()
			-- seed 8502, 20 rallies (measured: backup saves 1 at Bot.Reflex 0, 3 at 2; seeds 8500-8509: 15 -> 28, then
			-- 15 -> 86 with A-202's runtime trigger: 59 runtime dives). A backup with no press dives (BotBrain.backupDive),
			-- and a missed owner's ball is dived for by the backup / nearest free body (BotDriver.reflex's rescue), never
			-- before the owner's touch could be seen.
			local saves: { [number]: number } = {}
			local dives = 0
			for _, mode in { 0, 2 } do
				local rec = MatchRecord.record({
					fps = 60,
					teamSize = 6,
					seed = 8502,
					difficulty = 1,
					ownersMiss = true,
					tune = { ["Ball.TimeScale"] = 1, ["Bot.Reflex"] = mode },
				}, 20, "t")
				local logs = {}
				for _, line in rec.lines do
					local e = MatchLog.decode(line)
					table.insert(logs, e)
					if mode == 2 and e.ev == "touch" and e.task == "backup" and e.kind == "Dive" then
						dives += 1
					end
				end
				local c = MatchRecord.summarise({ logs }).counts
				saves[mode] = c.backupSaves or 0
				expect.equal(c.rejected or 0, 0, `no refused touch at {mode}`)
				expect.equal(c.invariantFails or 0, 0, `no invariant fail at {mode}`)
			end
			expect.truthy(saves[2] > saves[0], `backup saves {saves[2]} at 2 vs {saves[0]} at 0`)
			expect.truthy(dives > 0, "a backup's save is a dive")
		end,
		{ slow = true }
	)
end
