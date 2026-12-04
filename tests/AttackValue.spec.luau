--!strict
-- T-158 step 2: AttackValue (the set / ape value, Bot.AttackCal) and its fit (AttackCalib.fit):
--   * flag 0 = the T-083 / T-147 formulas bit for bit on option x blockers 0-3 x good / bad and on apes;
--   * flag 1 = KillBase (KillBaseBad after a bad pass) x BlockKeep, ape = ApeKill x quality x BlockKeep; 3+ blockers = b3;
--   * the bad-pass middle is nil at both flags; quality 0 -> an ape worth 0 at flag 1;
--   * BotTeam.setValue / BotBrain.apeValue are AttackValue at both flags;
--   * Config's BlockKeep is non-increasing from b0 = 1;
--   * the fit recovers known numbers from synthetic cells (so a flat BlockKeep on the real table is the data's, not the
--     fitter's start value) and keeps BlockKeep non-increasing;
--   * the calibration rule (tertiles + killFalls) on a known table, with its mutation (the live check on a flag-1 log is
--     tools/attack_calib --cal: it fails at the a156base fit, Q-128).
local AttackCalib = require("./AttackCalib")
local AttackValue = require("../src/shared/AttackValue")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local OPTIONS = { "outside", "opposite", "middle", "pipe" }

-- The T-083 set value, as BotTeam.setValue computed it before T-158 (the copy the flag-0 row compares with).
local function oldSet(option: string, blockers: number, bad: boolean): number?
	if bad and option == "middle" then
		return nil
	end
	local v = (Config.Bot.SetValue :: any)[option] - Config.Bot.BlockerCost * blockers
	if bad and option == "outside" then
		v += Config.Bot.OutOfSystemBonus
	end
	return v
end

local function cell(n: number, kill: number, quality: number?): AttackCalib.Cell
	return {
		n = n,
		kills = kill * n,
		blockTouches = 0,
		digs = 0,
		errors = 0,
		swaps = 0,
		value = 0,
		quality = (quality or 0) * n,
	}
end

return function(test)
	test("T-158 step 2: flag 0 = the old set and ape formulas, bit for bit", function()
		Tune.withOverrides({ ["Bot.AttackCal"] = 0 }, function()
			for _, o in OPTIONS do
				for n = 0, 3 do
					for _, bad in { false, true } do
						expect.equal(AttackValue.set(o, n, bad), oldSet(o, n, bad), `{o} b{n} bad {bad}`)
					end
				end
			end
			for _, q in { 0, 0.37, 0.8, 1 } do
				for n = 0, 3 do
					expect.equal(
						AttackValue.ape(q, n),
						Tune.get("Bot.ApeValue") * q - Config.Bot.BlockerCost * n,
						`ape q {q} b{n}`
					)
				end
			end
		end)
	end)

	test(
		"T-158 step 2: flag 1 = KillBase x BlockKeep (KillBaseBad after a bad pass), 3+ blockers = b3",
		function()
			-- distinct BlockKeep so a wrong bin shows
			local over = {
				["Bot.AttackCal"] = 1,
				["Bot.BlockKeep.b1"] = 0.9,
				["Bot.BlockKeep.b2"] = 0.7,
				["Bot.BlockKeep.b3"] = 0.5,
			}
			Tune.withOverrides(over, function()
				local keep = { 1, 0.9, 0.7, 0.5 }
				for _, o in OPTIONS do
					for n = 0, 5 do
						local k = keep[math.min(n, 3) + 1]
						expect.near(
							AttackValue.set(o, n, false) :: number,
							Tune.get(`Bot.KillBase.{o}`) * k,
							1e-12,
							o
						)
						if o ~= "middle" then
							expect.near(
								AttackValue.set(o, n, true) :: number,
								Tune.get(`Bot.KillBaseBad.{o}`) * k,
								1e-12,
								`{o} bad`
							)
						end
					end
				end
				expect.near(AttackValue.ape(0.8, 2), Tune.get("Bot.ApeKill") * 0.8 * 0.7, 1e-12, "ape")
				expect.equal(AttackValue.ape(0, 2), 0, "quality 0 -> 0")
				expect.equal(AttackValue.ape(0, 0), 0, "quality 0 -> 0, no blocker")
			end)
		end
	)

	test("T-158 step 2: the bad-pass middle is nil at both flags", function()
		for _, flag in { 0, 1 } do
			Tune.withOverrides({ ["Bot.AttackCal"] = flag }, function()
				for n = 0, 3 do
					expect.equal(AttackValue.set("middle", n, true), nil, `flag {flag} b{n}`)
					expect.truthy(AttackValue.set("middle", n, false) ~= nil, `flag {flag} b{n} good`)
				end
			end)
		end
	end)

	test("T-158 step 2: BotTeam.setValue and BotBrain.apeValue are AttackValue at both flags", function()
		for _, flag in { 0, 1 } do
			Tune.withOverrides({ ["Bot.AttackCal"] = flag }, function()
				local radius = Config.Bot.PassQualityRadius
				for _, o in OPTIONS do
					for n = 0, 3 do
						for _, pe in { 0, radius, radius + 0.01 } do
							local opt = { option = o, hitter = 1, ready = true, blockers = n }
							expect.equal(
								BotTeam.setValue(opt, pe),
								AttackValue.set(o, n, pe > radius),
								`{o} {n} {pe}`
							)
							opt.ready = false
							expect.equal(BotTeam.setValue(opt, pe), nil, "not ready")
						end
					end
				end
				expect.equal(BotBrain.apeValue(0.9, 1), AttackValue.ape(0.9, 1), `ape flag {flag}`)
			end)
		end
	end)

	test(
		"T-158 step 2: Config's fitted numbers: BlockKeep non-increasing from b0 = 1, shares in [0, 1]",
		function()
			local k = Config.Bot.BlockKeep
			expect.equal(k.b0, 1)
			expect.truthy(k.b1 <= k.b0 and k.b2 <= k.b1 and k.b3 <= k.b2, "non-increasing")
			for _, o in OPTIONS do
				local v = (Config.Bot.KillBase :: any)[o]
				expect.truthy(v > 0 and v < 1, o)
			end
			for _, o in AttackCalib.BAD_OPTIONS do
				local v = (Config.Bot.KillBaseBad :: any)[o]
				expect.truthy(v > 0 and v < 1, o .. " bad")
			end
			expect.equal((Config.Bot.KillBaseBad :: any).middle, nil, "no bad-pass middle")
			expect.truthy(Config.Bot.ApeKill > 0 and Config.Bot.ApeKill < 1, "ApeKill")
		end
	)

	test("T-158 step 2: the fit recovers known numbers and keeps BlockKeep non-increasing", function()
		-- exact synthetic cells from KillBase { outside 0.4, opposite 0.6, middle 0.5 }, BlockKeep { 1, 0.8, 0.6, 0.5 },
		-- ApeKill 0.5 (the apes' b0 cell anchors the scale; sets have no b0 cell, as in the real table)
		local kb = { outside = 0.4, opposite = 0.6, middle = 0.5 }
		local keep = { 1, 0.8, 0.6, 0.5 }
		local t = AttackCalib.new()
		for o, base in kb do
			for b = 1, 3 do
				t.cells.set[AttackCalib.setKey(o, b, false)] = cell(100 * b, base * keep[b + 1])
			end
		end
		for _, o in AttackCalib.BAD_OPTIONS do
			t.cells.set[AttackCalib.setKey(o, 2, true)] = cell(80, 0.3 * keep[3])
		end
		for b = 0, 2 do
			t.cells.ape[`b{b}/q3`] = cell(200, 0.5 * 0.9 * keep[b + 1], 0.9)
		end
		t.cells.set[AttackCalib.setKey("pipe", 1, false)] = cell(49, 0.99) -- n < 50: ignored
		local f = AttackCalib.fit(t)
		for o, base in kb do
			expect.near(f.killBase[o], base, 1e-6, o)
		end
		for b = 1, 4 do
			expect.near(f.blockKeep[b], keep[b], 1e-6, `b{b - 1}`)
		end
		expect.near(f.apeKill :: number, 0.5, 1e-6, "ApeKill")
		for _, o in AttackCalib.BAD_OPTIONS do
			expect.near(f.killBaseBad[o], 0.3, 1e-6, o .. " bad")
		end
		-- the pipe has no counted good-pass cell: bad-pass pipe x the pins' good / bad ratio ((0.4 + 0.6) / 0.6)
		expect.truthy(f.pipeFromBad, "pipe from bad")
		expect.near(f.killBase.pipe, 0.3 * 1.0 / 0.6, 1e-6, "pipe")
		for _, r in f.residuals do
			expect.near(r.real, r.fitted, 1e-6, r.key)
		end

		-- kill rising with blockers (as in the real table) can't make BlockKeep rise: it pools and caps at b0's 1
		local up = AttackCalib.new()
		for b = 1, 3 do
			up.cells.set[AttackCalib.setKey("middle", b, false)] = cell(100, 0.4 + 0.05 * b)
		end
		up.cells.ape["b0/q3"] = cell(100, 0.3, 1)
		up.cells.ape["b1/q3"] = cell(100, 0.5, 1)
		local g = AttackCalib.fit(up)
		expect.equal(g.blockKeep[1], 1, "b0")
		for b = 2, 4 do
			expect.truthy(g.blockKeep[b] <= g.blockKeep[b - 1] + 1e-12, `b{b - 1} non-increasing`)
		end
		local flagged = 0
		for _, r in g.residuals do
			flagged += if AttackCalib.flagged(r) then 1 else 0
		end
		expect.equal(flagged, 0, "n 100 < 200: nothing flagged")
	end)

	test("T-158 step 2: pool-adjacent-violators", function()
		local out = AttackCalib.pavDown({ 0.9, 1.1, 0.5 }, { 1, 1, 1 })
		expect.near(out[1], 1.0, 1e-12)
		expect.near(out[2], 1.0, 1e-12)
		expect.near(out[3], 0.5, 1e-12)
		local w = AttackCalib.pavDown({ 0.5, 0.8 }, { 3, 1 })
		expect.near(w[1], 0.575, 1e-12)
		expect.near(w[2], 0.575, 1e-12)
	end)

	test("T-158 step 2: value thirds keep tied values together", function()
		local a = {}
		for i = 1, 9 do
			table.insert(a, { value = if i <= 5 then 0.5 else 0.7, kill = i % 2 == 0 })
		end
		local bins = AttackCalib.tertiles(a)
		-- the cut at 3 moves past the five 0.5s; the cut at 6 stays (6 is a 0.7, same as 7..9 -> they join it)
		expect.equal(bins[1].n, 5)
		expect.equal(bins[1].hi, 0.5)
		expect.equal(bins[2].n + bins[3].n, 4)
		expect.equal(bins[1].n + bins[2].n + bins[3].n, 9)
		expect.equal(
			AttackCalib.killFalls(
				{ { n = 10, kills = 5, lo = 0, hi = 0 }, { n = 10, kills = 3, lo = 1, hi = 1 } },
				0.03
			) ~= nil,
			true
		)
		expect.equal(
			AttackCalib.killFalls({
				{ n = 10, kills = 5, lo = 0, hi = 0 },
				{ n = 0, kills = 0, lo = 1, hi = 1 },
				{ n = 100, kills = 48, lo = 2, hi = 2 },
			}, 0.03),
			nil
		)
	end)

	-- The calibration rule on a known table: 3 thirds whose kill rises with value pass; the values negated (the
	-- mutation hook) put the best attacks in the first third and the row fails. The rule on a real Bot.AttackCal 1 log
	-- is `lune run tools/attack_calib --cal <rallies>`: at the a156base fit it FAILS (STATUS-C T-158 step 2, Q-128), so
	-- no live row pins it until the fit is redone.
	test(
		"T-158 step 2 calibration rule: kill % may not fall across the value thirds; negated values fail",
		function()
			local attacks = {}
			for i = 1, 90 do
				local third = (i - 1) // 30 -- values 0.3 / 0.5 / 0.7, kill 30 / 50 / 70 %
				table.insert(attacks, { value = 0.3 + 0.2 * third, kill = (i - 1) % 10 < 3 + 2 * third })
			end
			local bins = AttackCalib.tertiles(attacks)
			for k, want in { 0.3, 0.5, 0.7 } do
				expect.equal(bins[k].n, 30, `third {k}`)
				expect.near(bins[k].kills / bins[k].n, want, 1e-12, `third {k} kill`)
			end
			expect.equal(AttackCalib.killFalls(bins, 0.03), nil)
			-- Mutation (seen failing, then restored): the values negated -> the order flips and the rule fails.
			AttackCalib._negateForTests = true
			local ok, flipped = pcall(AttackCalib.tertiles, attacks)
			AttackCalib._negateForTests = false
			expect.truthy(ok, "tertiles ran")
			expect.truthy(
				AttackCalib.killFalls(flipped :: any, 0.03) ~= nil,
				"negated values must fail the rule"
			)
		end
	)
end
