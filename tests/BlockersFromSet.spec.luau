--!strict
-- T-233 (Q-171 / A-222, Bot.BlockersFromSet): the set choice counts an option's blockers from the set's contact, not
-- from now. chooseSet runs at the pass; on today's pass (T-225 / T-227: ≈ 2.2 s from the receive to the set) the window
-- "now until the hitter meets the set" lets the whole front row close on every option (3 blockers each), so the
-- middle's SetValue 1.2 beats the pins' 1.0 every time and no first-ball attack comes from a pin (0 of 118 on seeds
-- 8500-8509). The opponents read the set when it is made: at flag 1 only the time after the set's contact counts.
-- Rows:
--   * BotBrain.setBlockWindow: flag 0 = the whole window (before T-233), flag 1 = the part after the set contact, a
--     contact already past = the whole window; mutation BotBrain._setBlockWindowNowForTests (always from now);
--   * in play (seeds 8500-8501, 12 rallies): flag 0 = every first-ball plan is the middle, every option charged the whole
--     front row (the bug, pinned); flag 1 = the pins are planned and spiked from a pin (|Z| >= Bot.SealPinZ), a pin
--     charged fewer blockers than the middle; the mutation at flag 1 = flag 0's picks.
-- KILLED (kept): the phase standard's first-ball side-out falls 24.7 pts at flag 1 (Config comment, Q-173).
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local MatchRecord = require("./MatchRecord")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local SEEDS = { 8500, 8501 }
local RALLIES = 12

type FirstBall = {
	plans: number,
	chosen: { [string]: number },
	blockers: { [string]: { n: number, sum: number } },
	spikes: number,
	pinSpikes: number,
}

-- the receiving team's first set plan after each serve, and its first spike (Spike / Feint touch) before the serving
-- team plays the ball again
local function firstBalls(flag: number, seeds: { number }?): FirstBall
	local out: FirstBall = { plans = 0, chosen = {}, blockers = {}, spikes = 0, pinSpikes = 0 }
	local pinZ = Config.Bot.SealPinZ
	for _, seed in seeds or SEEDS do
		local rec = MatchRecord.record(
			{ fps = 60, teamSize = 6, seed = seed, difficulty = 1, tune = { ["Bot.BlockersFromSet"] = flag } },
			RALLIES
		)
		assert(rec.err == nil, rec.err)
		local receiving: string? = nil
		local planned, spiked = false, false
		for _, e in MatchRecord.decodeAll(rec.lines) do
			if e.ev == "touch" and e.accepted and e.serve then
				receiving = if e.team == "A" then "B" else "A"
				planned, spiked = false, false
			elseif receiving and e.ev == "setplan" and e.team == receiving and not planned then
				planned = true
				out.plans += 1
				local o = e.option or "none"
				out.chosen[o] = (out.chosen[o] or 0) + 1
				for _, opt in e.options do
					local b = out.blockers[opt.option] or { n = 0, sum = 0 }
					b.n += 1
					b.sum += opt.blockers
					out.blockers[opt.option] = b
				end
			elseif receiving and e.ev == "touch" and e.accepted and not spiked then
				if e.team ~= receiving and e.kind ~= "Block" then
					receiving = nil -- the serving team played it: no first ball any more
				elseif e.team == receiving and (e.kind == "Spike" or e.kind == "Feint") then
					spiked = true
					out.spikes += 1
					if math.abs(e.contact[3]) >= pinZ then
						out.pinSpikes += 1
					end
				end
			end
		end
	end
	return out
end

local function mean(fb: FirstBall, option: string): number
	local b = fb.blockers[option]
	return if b and b.n > 0 then b.sum / b.n else math.huge
end

local function line(name: string, fb: FirstBall): string
	local picks = {}
	for o, n in fb.chosen do
		table.insert(picks, `{o} {n}`)
	end
	table.sort(picks)
	return string.format(
		"  [BlockersFromSet] %s: %d first-ball plans (%s); blockers outside %.2f / opposite %.2f / middle %.2f / pipe %.2f; pin spikes %d of %d",
		name,
		fb.plans,
		table.concat(picks, ", "),
		mean(fb, "outside"),
		mean(fb, "opposite"),
		mean(fb, "middle"),
		mean(fb, "pipe"),
		fb.pinSpikes,
		fb.spikes
	)
end

return function(test)
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); the live twin is the (live box) row below (slice 7).
	test = require("./HitPre244")(test, {
		"T-233: first-ball pins come back at flag 1 (seeds 8500-8501; flag 0 pinned; mutation)",
	})
	test(
		"T-233: setBlockWindow counts from the set's contact at flag 1 (flag 0 from now; mutation)",
		function()
			expect.equal(Config.Bot.BlockersFromSet, 0, "default 0 (KILLED by A-222's rule, Q-173)")
			expect.equal(BotBrain.setBlockWindow(3.3, 2.2, 0), 3.3, "flag 0: the whole window")
			Tune.withOverrides({ ["Bot.BlockersFromSet"] = 1 } :: any, function()
				expect.near(BotBrain.setBlockWindow(3.3, 2.2, 0), 1.1, 1e-9, "flag 1: after the set contact")
				expect.near(BotBrain.setBlockWindow(3.3, 12.2, 10), 1.1, 1e-9, "relative to now")
				expect.equal(
					BotBrain.setBlockWindow(1.1, 9.5, 10),
					1.1,
					"a contact already past: the whole window"
				)
				expect.equal(BotBrain.setBlockWindow(1.1, 10, 10), 1.1, "a contact now: the whole window")
				BotBrain._setBlockWindowNowForTests = true
				local ok, got = pcall(BotBrain.setBlockWindow, 3.3, 2.2, 0)
				BotBrain._setBlockWindowNowForTests = false
				assert(ok, got)
				expect.equal(got, 3.3, "mutation: from now")
			end)
		end
	)

	local function pinsRow(seeds: { number }?)
		local off = firstBalls(0, seeds)
		local on = Tune.withOverrides({ ["Bot.BlockersFromSet"] = 1 } :: any, firstBalls, 1, seeds)
		BotBrain._setBlockWindowNowForTests = true
		local ok, mut = pcall(firstBalls, 1, seeds)
		BotBrain._setBlockWindowNowForTests = false
		assert(ok, mut)
		print(line("flag 0", off))
		print(line("flag 1", on))
		print(line("mutation", mut :: FirstBall))
		expect.truthy(off.plans >= 20, `enough first balls ({off.plans})`)
		-- flag 0 (the bug, pinned): the whole front row on every option, the middle every time, no pin spike
		for _, o in { "outside", "middle", "pipe" } do
			expect.equal(mean(off, o), 3, `flag 0: {o} charged the whole front row`)
		end
		expect.equal(off.chosen.middle, off.plans, "flag 0: the middle every time")
		expect.equal(off.pinSpikes, 0, "flag 0: no first-ball spike from a pin")
		-- flag 1: a pin is charged fewer blockers than the middle, the pins are planned and spiked
		expect.truthy(
			mean(on, "outside") < mean(on, "middle"),
			"flag 1: outside fewer blockers than the middle"
		)
		local pins = (on.chosen.outside or 0) + (on.chosen.opposite or 0)
		expect.truthy(pins >= 0.8 * on.plans, `flag 1: the pins are planned ({pins} of {on.plans})`)
		expect.truthy(on.pinSpikes >= 0.6 * on.spikes, `flag 1: pin spikes ({on.pinSpikes} of {on.spikes})`)
		-- mutation: from now again = flag 0's picks
		local m = mut :: FirstBall
		expect.equal(m.chosen.middle, m.plans, "mutation: the middle every time")
		expect.equal(m.pinSpikes, 0, "mutation: no pin spike")
	end
	test("T-233: first-ball pins come back at flag 1 (seeds 8500-8501; flag 0 pinned; mutation)", function()
		pinsRow()
	end, { slow = true })
	-- T-244 batch report, slice 7 (the human's receive box, the 0.33 s jump charge, the 0.85 s buffers; hash bfbf7249): on
	-- today's box 8500's flag 0 plans one pipe (11 middles of 12, every option still charged 3), so the row above keeps
	-- its HitPre244 pin. Scan 8500-8503 (12 rallies, Dec 8): flag 0 = the middle on 11 / 12 / 12 / 11 (the others a pipe
	-- on 8500, a pin on 8503), every option charged the whole front row on all four; flag 1 = a pin on 12 of 12 and 12 of 12
	-- pin spikes on all four. The twin takes 8501-8502 (24 middles of 24 at flag 0); its mutant is the row's own
	-- (setBlockWindow from now = flag 0's picks).
	test(
		"T-233: first-ball pins come back at flag 1 (seeds 8501-8502; flag 0 pinned; mutation) (live box)",
		function()
			pinsRow({ 8501, 8502 })
		end,
		{ slow = true }
	)
end
