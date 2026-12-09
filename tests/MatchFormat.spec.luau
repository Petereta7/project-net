--!strict
-- T-131: the match format in MatchSim (opts.matchFormat / MatchRecord length "match"): best of 3, 25 / 25 / 15, win by
-- 2, side swap after every set with a Rules.SetBreak pause, the set's first server (Rules.firstServer). The pure rules
-- are in Rules.spec; this file checks the sim plays them, and that the format changes nothing inside a set (so every
-- `length set` / rally-count run keeps its hash).

local BotBrain = require("../src/shared/BotBrain")
local BotParams = require("./BotParams")
local Config = require("../src/shared/Config")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")
local MatchSim = require("./MatchSim")
local Rules = require("../src/shared/Rules")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

-- The event lines without T-131's `match` field (the only thing the format adds to a point inside a set).
local function stripMatch(lines: { string }): { string }
	local out = {}
	for _, line in lines do
		local e = MatchLog.decode(line)
		e.match = nil
		table.insert(out, MatchLog.encode(e))
	end
	return out
end

-- Per set (by team): the score when the set ended, from the point events' `match` fields.
type SetEnd = { set: number, winner: string, A: number, B: number }
local function setEnds(lines: { string }): ({ SetEnd }, { any })
	local ends: { SetEnd } = {}
	local swaps = {}
	local pts = { A = 0, B = 0 }
	for _, line in lines do
		local e = MatchLog.decode(line)
		if e.ev == "point" then
			local m = e.match
			assert(m, "a match-format point carries `match`")
			pts[m.team] += 1
			if e.set then
				table.insert(ends, { set = m.set, winner = m.team, A = pts.A, B = pts.B })
				pts = { A = 0, B = 0 }
			end
		elseif e.ev == "swap" then
			table.insert(swaps, e)
		end
	end
	return ends, swaps
end

-- Rallies whose server isn't on the team that should hold the serving side: the header's teams give each bot's team
-- (= its set-1 side); every `swap` event flips which team stands on which side. Also counts the serve spots on the
-- wrong side of the net.
local function wrongServers(lines: { string }): (number, number)
	local header = MatchLog.decode(lines[1])
	local teamOf: { [number]: string } = {}
	for team, list in header.teams do
		for _, e in list do
			teamOf[e.id] = team
		end
	end
	local swapped = false
	local wrongTeam, wrongSide = 0, 0
	for i = 2, #lines do
		local e = MatchLog.decode(lines[i])
		if e.ev == "swap" then
			swapped = not swapped
		elseif e.ev == "rally" then
			local want = if swapped then Rules.other(e.serving) else e.serving
			if teamOf[e.server] ~= want then
				wrongTeam += 1
			end
			if math.sign(e.spot[1]) ~= BotBrain.sideSign(e.serving) then
				wrongSide += 1
			end
		end
	end
	return wrongTeam, wrongSide
end

return function(test)
	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a running bot sprinting through its
	-- charge, RUNUP of run-up; tests/RunPreSlow): the slowed run-up takes off earlier and slower and lands shorter,
	-- so these seeds / scenes play differently. Live twin: the `(slowed run-up)` row (T-253 B report slice 3).
	test = require("./RunPreSlow")(test, {
		"a 2v2 match (seed 4, 30 fps; T-129: seed 2 ends 2-0 with the 21-stud dive): 2-1, sets to 25 / 25 / 15 win by 2, two swaps, replay identical",
		"a 2v2 match (seed 4, 30 fps; T-129: seed 2 ends 2-0 with the 21-stud dive): 2-1, sets to 25 / 25 / 15 win by 2, two swaps, replay identical (live ball)",
	})
	-- T-253 B slice 4 (A-254): scenes found on the threat read before A-254 (tests/ReadPre254: Bot.ReadTiming 0, every
	-- read at Bot.ReadCharge); live twins: T-253 B's report commit
	test = require("./ReadPre254")(test, {
		"a 2v2 match (seed 4, 30 fps; T-129: seed 2 ends 2-0 with the 21-stud dive): 2-1, sets to 25 / 25 / 15 win by 2, two swaps, replay identical (live box)",
	})
	-- T-253 B slice 3: scenes found on the bots' jump before T-253 (tests/JumpPre253: binary run / stand heights,
	-- 8 + 4c stamina, no drain or lockout). T-253 B report slice 4: the "(live box)" row's seed 4 ends in two sets under its
	-- ReadPre254 pin alone; its twin is the "(slowed run-up)" row (twoVTwoRow(4), no pin, 1-2).
	test = require("./JumpPre253")(test, {
		"a 2v2 match (seed 4, 30 fps; T-129: seed 2 ends 2-0 with the 21-stud dive): 2-1, sets to 25 / 25 / 15 win by 2, two swaps, replay identical",
		"a 2v2 match (seed 4, 30 fps; T-129: seed 2 ends 2-0 with the 21-stud dive): 2-1, sets to 25 / 25 / 15 win by 2, two swaps, replay identical (live box)",
	})
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"a 2v2 match (seed 4, 30 fps; T-129: seed 2 ends 2-0 with the 21-stud dive): 2-1, sets to 25 / 25 / 15 win by 2, two swaps, replay identical (live ball)",
	})
	-- T-234: scenes found on the charge times before T-234 (0.4 / 0.35 s); live twins on 0.57 s owed (tests/ChargePre234)
	test = require("./ChargePre234")(test, {
		"a 2v2 match (seed 4, 30 fps; T-129: seed 2 ends 2-0 with the 21-stud dive): 2-1, sets to 25 / 25 / 15 win by 2, two swaps, replay identical",
	})
	-- T-227: scenes built on the pre-T-227 pass (ArcHeight 16, 52.9 / 16.3); the taller fitted pass changes the play
	-- (set options, timing, seeds), not the logic these rows check (tests/ReceivePre227)
	test = require("./ReceivePre227")(test, {
		"a 2v2 match (seed 4, 30 fps; T-129: seed 2 ends 2-0 with the 21-stud dive): 2-1, sets to 25 / 25 / 15 win by 2, two swaps, replay identical",
	})
	-- T-235: and on the jump float before T-235 (tests/JumpPre235)
	test = require("./JumpPre235")(test, {
		"a 2v2 match (seed 4, 30 fps; T-129: seed 2 ends 2-0 with the 21-stud dive): 2-1, sets to 25 / 25 / 15 win by 2, two swaps, replay identical",
	})
	test(
		"swapSides: every bot changes side, rotation / params / sets go with the team, set's first server, break",
		function()
			local tp = { A = BotParams.defaults(), B = BotParams.defaults() }
			local sim =
				MatchSim.new({ fps = 30, teamSize = 2, seed = 5, matchFormat = true, teamParams = tp })
			local m = sim.match :: Rules.Match
			expect.truthy(m ~= nil, "match state")
			expect.equal(m.firstServe, sim.servingTeam, "set 1: the toss's team serves first")
			local before = {}
			for _, b in sim.bots do
				before[b.id] = b.team
			end
			sim.serverIdx = { A = 2, B = 1 }
			sim.sets = { A = 1, B = 0 }
			m.sets.A, m.set, m.swapped = 1, 2, true -- as Rules.matchPoint leaves it after team A won set 1
			local real0, game0 = sim.real, sim.game
			local tpA, tpB = (sim.opts.teamParams :: any).A, (sim.opts.teamParams :: any).B
			MatchSim.swapSides(sim)
			for _, b in sim.bots do
				expect.equal(b.team, Rules.other(before[b.id] :: any), `bot {b.id} team`)
				expect.equal(b.side, BotBrain.sideSign(b.team), `bot {b.id} side sign`)
			end
			expect.equal(sim.serverIdx.A, 1, "side A now holds team B's rotation")
			expect.equal(sim.serverIdx.B, 2, "side B holds team A's rotation")
			expect.equal((sim.opts.teamParams :: any).A, tpB, "params go with the team")
			expect.equal((sim.opts.teamParams :: any).B, tpA)
			expect.equal(sim.sets.A, 0, "sets by side follow the teams")
			expect.equal(sim.sets.B, 1)
			expect.equal(sim.servingTeam, Rules.sideOf(m, Rules.firstServer(m)), "set 2's first server")
			expect.equal(sim.servingTeam, Rules.sideOf(m, Rules.other(m.firstServe)), "set 2: the other team")
			expect.near(sim.real - real0, Config.Rules.SetBreak, 1e-9, "SetBreak (real)")
			expect.near(sim.game - game0, Config.Rules.SetBreak, 1e-9, "SetBreak (game)")
		end
	)

	test("swapSides reads the break from Tune (owner-tunable)", function()
		local sim = MatchSim.new({ fps = 30, teamSize = 1, seed = 5, matchFormat = true })
		local m = sim.match :: Rules.Match
		m.set, m.swapped = 2, true
		Tune.withOverrides({ ["Rules.SetBreak"] = 2 }, function()
			local r0 = sim.real
			MatchSim.swapSides(sim)
			expect.near(sim.real - r0, 2, 1e-9)
		end)
	end)

	test(
		"inside a set the format changes nothing: 4 rallies 6v6 on / off give the same events (but `match`)",
		function()
			local opts = { fps = 60, teamSize = 6, seed = 8500 }
			local off = MatchRecord.record(opts, 4, "t")
			local on = MatchRecord.record(opts, 4, "t", function(sim)
				sim.match = Rules.newMatch(sim.servingTeam :: any)
			end)
			expect.equal(off.err, nil)
			expect.equal(on.err, nil)
			expect.truthy(
				on.sim.match ~= nil and off.sim.match == nil,
				"the mutate hook switched the format on"
			)
			local a, b = stripMatch(off.lines), stripMatch(on.lines)
			expect.equal(#a, #b, "event count")
			for i = 1, #a do
				if a[i] ~= b[i] then
					expect.equal(b[i], a[i], `event {i} differs`)
					break
				end
			end
		end,
		{ slow = true }
	)

	-- T-229 part 2: the row is a function of its seed (the live twin below plays another)
	local function twoVTwoRow(seed: number)
		return function()
			local rec = MatchRecord.record({ fps = 30, teamSize = 2, seed = seed }, "match", "t")
			expect.equal(rec.err, nil, "no invariant")
			local m = rec.sim.match :: Rules.Match
			expect.truthy(m.winner ~= nil, "the match ended")
			expect.equal(m.sets[m.winner :: any], 2, "the winner has 2 sets")
			expect.equal(m.sets.A + m.sets.B, 3, `seed {seed} plays a deciding set`)
			local ends, swaps = setEnds(rec.lines)
			expect.equal(#ends, 3)
			for _, e in ends do
				local target = if e.set == 3 then 15 else 25
				local w = e[e.winner :: any] :: number
				local l = e[Rules.other(e.winner :: any) :: any] :: number
				expect.truthy(w >= target and w - l >= 2, `set {e.set}: {e.A}-{e.B} reaches {target} by 2`)
				expect.truthy(
					w == target or w - l == 2,
					`set {e.set}: {e.A}-{e.B} ended at the first winning point`
				)
			end
			expect.equal(#swaps, 2, "a swap after sets 1 and 2, none after the match")
			expect.equal(swaps[1].set, 2)
			expect.equal(swaps[2].set, 3)
			expect.equal(
				swaps[2].serving,
				Rules.other(m.firstServe),
				"set 3: sides back as set 1; the other team serves"
			)
			-- every rally: the server belongs to the team now on the serving side, and serves from that side
			local wrongTeam, wrongSide = wrongServers(rec.lines)
			expect.equal(wrongTeam, 0, "servers on the wrong team")
			expect.equal(wrongSide, 0, "serve spots on the wrong side")
			local again = MatchRecord.replay(rec.lines)
			expect.truthy(again.ok, `replay: {again.reason} at line {again.line}`)
		end
	end
	test(
		"a 2v2 match (seed 4, 30 fps; T-129: seed 2 ends 2-0 with the 21-stud dive): 2-1, sets to 25 / 25 / 15 win by 2, two swaps, replay identical",
		twoVTwoRow(4),
		{ slow = true }
	)
	-- T-229 part 2 live twin: on today's Config seed 4 ends 0-2. Scan seeds 1-24 (30 fps, 2v2, whole match): a deciding set on
	-- 2, 3, 10, 11, 16 (5 of 24), 0 invariants. Seed 2 (the row's T-129 seed) plays 1-2 now. Mutant (STATUS-B): the swap that
	-- doesn't move the bots (this spec's mutation row) fails this twin too.
	-- T-235 (whole-jump float): seed 2 ends 0-2. Re-scan seeds 1-24: a deciding set on 1, 3, 5, 6, 7, 9, 15, 16, 20, 21, 23
	-- (11 of 24), 0 invariants: the twin plays seed 3. T-234 re-pin pass (today's Config: charge 0.57, the T-241 jump, the
	-- T-242 set / receive; hash 1cb2ec23): seed 3 plays 1-2 and passes as is (re-scan 1-24: a deciding set on 2, 3, 4, 6, 7, 10-13, 16-18, 21, 22, 14 of 24,
	-- 0 invariants); its ChargePre234 / JumpPre241 pins are gone.
	test(
		"a 2v2 match (seed 4, 30 fps; T-129: seed 2 ends 2-0 with the 21-stud dive): 2-1, sets to 25 / 25 / 15 win by 2, two swaps, replay identical (live ball)",
		twoVTwoRow(3),
		{ slow = true }
	)
	-- T-244 batch report, slice 6: on bfbf7249 (Dec 8; the T-244 box, the 0.33 s charge, the 0.85 s buffers) seed 3 ends 2-0,
	-- so the (live ball) row keeps its HitPre244 pin. Re-scan seeds 1-24: a deciding set on 2, 4, 5, 11, 13-17, 19, 20 (11 of
	-- 24), 0 invariants. The twin plays seed 4 (the row's own name seed; 1-2). Its mutant is this spec's mutation row (the
	-- swap that doesn't move the bots).
	test(
		"a 2v2 match (seed 4, 30 fps; T-129: seed 2 ends 2-0 with the 21-stud dive): 2-1, sets to 25 / 25 / 15 win by 2, two swaps, replay identical (live box)",
		twoVTwoRow(4),
		{ slow = true }
	)

	-- T-253 B report slice 3: on today's slowed run-up (Bot.ChargeSlowRun 1, hash 825e222e) the (live box) row's seed 4
	-- ends 1-2 with no pin at all, but that row keeps its ReadPre254 / JumpPre253 pins, and with only RunPreSlow lifted
	-- the two pinned rows (seeds 4 / 3) end in two sets. Scan seeds 1-24 (30 fps, 2v2, whole match, unpinned): a
	-- deciding set on 2, 3, 4, 6, 8, 10, 13, 15, 17, 19, 22, 23, 24 (13 of 24), 0 invariants. The twin plays seed 4
	-- (1-2). Its mutant is this spec's mutation row (the swap that doesn't move the bots), unpinned and still caught.
	test(
		"a 2v2 match (seed 4, 30 fps; T-129: seed 2 ends 2-0 with the 21-stud dive): 2-1, sets to 25 / 25 / 15 win by 2, two swaps, replay identical (slowed run-up)",
		twoVTwoRow(4),
		{ slow = true }
	)

	test("mutation: a swap that doesn't move the bots -> the other team serves from the side", function()
		local real = MatchSim.swapSides
		local ok, rec = pcall(
			MatchRecord.record,
			{ fps = 30, teamSize = 2, seed = 2 },
			"match",
			"t",
			function()
				(MatchSim :: any).swapSides = function(s)
					real(s)
					for _, b in s.bots do -- undo the move
						b.team = Rules.other(b.team :: any)
						b.side = BotBrain.sideSign(b.team)
					end
					s.serverIdx = { A = s.serverIdx.B, B = s.serverIdx.A }
				end
			end
		)
		MatchSim.swapSides = real
		expect.truthy(ok, tostring(rec))
		local wrongTeam = wrongServers((rec :: any).lines)
		expect.truthy(wrongTeam > 0, "caught")
	end, { slow = true })
end
