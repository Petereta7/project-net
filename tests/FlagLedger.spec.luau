--!strict
-- T-160 item 2 (A2, docs/handbook/07): the flag ledger (tests/FlagLedger; report tools/flags, warning in check_all).
local fs = require("@lune/fs")
local FlagLedger = require("./FlagLedger")
local expect = require("./expect")

-- a Config-shaped fixture: nesting, a one-line table, a tagged switch per state, an untagged switch, a non-switch
local FIXTURE = table.concat({
	"local Config = {",
	"\tBall = {",
	"\t\tShape = 0, -- T-111 TUNE (discrete): hit shape, 0 = Box, 1 = Sphere",
	"\t},",
	"\tBot = {",
	"\t\tHumanLimitValues = {",
	"\t\t\tReaction = 0.2,",
	"\t\t},",
	"\t\tSetValue = { outside = 1.0, middle = 1.2 }, -- one line",
	"\t\t-- FLAG B made:T-147 decide:T-158 rule:A-150 state:MEASURED",
	"\t\tApe = 0, -- T-147 TUNE (0 / 1)",
	"\t\t-- FLAG B made:A-153 decide:A-161 rule:A-161 state:BUILT",
	"\t\tTakeoffJumpRead = 0, -- A-153(b) TUNE (0 / 1)",
	"\t\t-- FLAG B made:T-148 decide:A-146 rule:A-146 state:FLIPPED",
	"\t\tThreatRead = 1, -- T-148 TUNE (0 / 1)",
	"\t\t-- FLAG C made:A-159 decide:A-159 rule:A-159 state:KILLED",
	"\t\tBoardCover = 1, -- A-159 TUNE (board 1 only): 1 = cover",
	"\t\t-- FLAG B made:T-116 decide:T-116 rule:none state:RELEASE",
	"\t\tHumanLimits = 0, -- T-116 TUNE switch: 0 = perfect bots",
	"\t\tNewThing = 0, -- T-999 TUNE switch: 1 = the new thing",
	"\t\tVirtualLatency = 0, -- R-044 TUNE (BotLimits), s; T-116: 0 = no added latency",
	"\t},",
	"\tAnim = {",
	"\t\t-- FLAG A made:T-161 decide:T-161.D rule:none state:BUILT",
	"\t\tArmReach = 0, -- T-161 TUNE (discrete): 1 = the arm-reach layer on",
	"\t},",
	"}",
}, "\n")

local function paths(l: FlagLedger.Ledger): { [string]: FlagLedger.Flag }
	local out = {}
	for _, f in l.flags do
		out[f.path] = f
	end
	return out
end

return function(test)
	test("T-160 A2: the FLAG tag parses; malformed tags say why", function()
		local f = FlagLedger.parseTag("\t\t-- FLAG B made:T-147 decide:T-158 rule:A-150 state:MEASURED")
		expect.truthy(f, "parsed")
		local t = f :: { [string]: string }
		expect.equal(t.lane, "B")
		expect.equal(t.made, "T-147")
		expect.equal(t.decide, "T-158")
		expect.equal(t.rule, "A-150")
		expect.equal(t.state, "MEASURED")
		expect.truthy(
			FlagLedger.parseTag("-- FLAG A made:T-161 decide:T-161.D rule:none state:BUILT"),
			"a .D unit"
		)
		expect.truthy(
			FlagLedger.parseTag("-- FLAG C made:A-151b decide:T-160.5 rule:Q-031 state:KILLED"),
			"A-151b"
		)
		local bad = {
			{ "-- FLAG made:T-1 decide:T-1 rule:none state:BUILT", "lane" },
			{ "-- FLAG D made:T-1 decide:T-1 rule:none state:BUILT", "lane" },
			{ "-- FLAG B decide:T-1 rule:none state:BUILT", "missing made" },
			{ "-- FLAG B made:T-1 decide:T-1 rule:none", "missing state" },
			{ "-- FLAG B made:T-1 decide:T-1 rule:none state:DONE", "state:DONE" },
			{ "-- FLAG B made:soon decide:T-1 rule:none state:BUILT", "made:soon" },
			{ "-- FLAG B made:T-1 decide:T-1 rule:maybe state:BUILT", "rule:maybe" },
			{ "-- FLAG B made:T-1 decide:T-1 rule:none state:BUILT owner:me", "unknown field" },
			{ "-- FLAG B made:T-1 made:T-2 decide:T-1 rule:none state:BUILT", "twice" },
			{ "-- FLAG B made T-1", "bad field" },
		}
		for _, r in bad do
			local ok, why = FlagLedger.parseTag(r[1])
			expect.equal(ok, nil, r[1])
			expect.truthy(why and string.find(why, r[2], 1, true), `{r[1]}: {why}`)
		end
	end)

	test(
		"T-160 A2: parse gives the table path, value and tag of each switch; untagged switches listed",
		function()
			local l = FlagLedger.parse(FIXTURE)
			local p = paths(l)
			expect.equal(#l.flags, 6)
			expect.equal(#l.errors, 0)
			expect.equal(p["Bot.Ape"].state, "MEASURED")
			expect.equal(p["Bot.Ape"].value, 0)
			expect.equal(p["Bot.Ape"].line, 11)
			expect.equal(p["Bot.ThreatRead"].value, 1)
			expect.equal(p["Anim.ArmReach"].lane, "A")
			expect.equal(p["Anim.ArmReach"].decide, "T-161.D")
			-- the one-line SetValue table and the closed HumanLimitValues table don't leak into the path
			expect.equal(p["Bot.HumanLimits"].state, "RELEASE")
			-- Mutation (T-160, seen): drop the `}` pop in parse and these paths read Bot.HumanLimitValues.Ape / Bot.Anim...
			expect.equal(table.concat(l.untagged, "; "), "Bot.NewThing (line 20)")
		end
	)

	test("T-160 A2: the switch heuristic (untagged flags) and its misses on numbers", function()
		local rows: { { any } } = {
			{ "\t\tX = 0, -- T-1 TUNE switch: 1 = on", true },
			{ "\t\tX = 1, -- T-1 TUNE (0 / 1)", true },
			{ "\t\tX = 0, -- T-1 TUNE (board 1 only): 1 = on", true },
			{ "\t\tX = 0, -- T-1 part 2 TUNE: 1 = on (0 = off)", true },
			{ "\t\tX = 0, -- T-1 TUNE (discrete): 1 = the layer on", true },
			{ "\t\tX = 2, -- T-1 TUNE switch: 1 = on", false },
			{ "\t\tX = 0, -- R-044 TUNE (BotLimits), s; T-116: 0 = no added latency", false },
			{ "\t\tShape = 0, -- T-111 TUNE (discrete): hit shape, 0 = Box, 1 = Sphere", false },
			{ "\t\tX = 1, -- T-5, studs", false },
			{ "\t\tX = 0.5, -- T-1 TUNE switch: 1 = on", false },
		}
		for _, r in rows do
			expect.equal(FlagLedger.looksLikeSwitch(r[1]), r[2], r[1])
		end
	end)

	test("T-160 A2: errors for a tag not over a 0 / 1 key", function()
		local l = FlagLedger.parse(table.concat({
			"\tBot = {",
			"\t\t-- FLAG B made:T-1 decide:T-1 rule:none state:BUILT",
			"\t\tCount = 3,",
			"\t\t-- FLAG B made:T-2 decide:T-2 rule:none state:BUILT",
			"\t\tSub = {",
			"\t\t},",
			"\t\t-- FLAG B made:T-3 decide:T-3 rule:none state:BUILT",
			"\t\t-- a comment between",
			"\t\tX = 0,",
			"\t\t-- FLAG Q made:T-4 decide:T-4 rule:none state:BUILT",
			"\t\tY = 0,",
			"\t},",
			"\t\t-- FLAG B made:T-5 decide:T-5 rule:none state:BUILT",
		}, "\n"))
		expect.equal(#l.flags, 0)
		local all = table.concat(l.errors, " | ")
		expect.equal(#l.errors, 5, all)
		expect.truthy(string.find(all, "Bot.Count = 3 is not a 0 / 1 switch", 1, true), all)
		expect.truthy(string.find(all, "above a table (Sub)", 1, true), all)
		expect.truthy(string.find(all, "line 7: FLAG tag not followed by a key line", 1, true), all)
		expect.truthy(string.find(all, "line 10: lane", 1, true), all)
		expect.truthy(string.find(all, "line 13: FLAG tag not followed", 1, true), all)
	end)

	test(
		"A-194: a multi-mode TUNE switch flipped to mode 2 is a flag; 2 without the switch comment, 1.5 or -1 are not",
		function()
			local l = FlagLedger.parse(table.concat({
				"\tBot = {",
				"\t\t-- FLAG B made:R-1 decide:A-1 rule:A-1 state:FLIPPED",
				"\t\tMode = 2, -- R-1 TUNE switch: 1 = one way; 2 = the other; 0 = the old hash",
				"\t\t-- FLAG B made:R-2 decide:A-2 rule:none state:BUILT",
				"\t\tCount = 2, -- how many",
				"\t\t-- FLAG B made:R-3 decide:A-3 rule:none state:BUILT",
				"\t\tHalf = 1.5, -- R-3 TUNE switch: half",
				"\t\t-- FLAG B made:R-4 decide:A-4 rule:none state:BUILT",
				"\t\tNeg = -1, -- R-4 TUNE switch: negative",
				"\t},",
			}, "\n"))
			local all = table.concat(l.errors, " | ")
			-- Mutation (A-194, seen): accepting any whole number (no comment test) takes Bot.Count as a flag.
			expect.equal(#l.flags, 1, all)
			expect.equal(l.flags[1].path, "Bot.Mode")
			expect.equal(l.flags[1].value, 2)
			expect.equal(#l.errors, 3, all)
			expect.truthy(string.find(all, "Bot.Count = 2 is not a 0 / 1 switch", 1, true), all)
			expect.truthy(string.find(all, "Bot.Half = 1.5 is not a 0 / 1 switch", 1, true), all)
			expect.truthy(string.find(all, "Bot.Neg = -1 is not a 0 / 1 switch", 1, true), all)
			-- FLIPPED at mode 2 is not a lie (FLIPPED = off the legacy 0); MEASURED at 2 still is.
			-- Mutation (A-194, seen): the old `value ~= 1` FLIPPED test reports Bot.Mode.
			expect.equal(table.concat(FlagLedger.inconsistencies(l), " | "), "")
			l.flags[1].state = "MEASURED"
			expect.equal(#FlagLedger.inconsistencies(l), 1)
		end
	)

	test(
		"T-160 A2: check_all warns above 4 undecided flags, on errors, untagged and state / default lies",
		function()
			local l = FlagLedger.parse(FIXTURE)
			local lines, warn = FlagLedger.checkLines(l)
			-- 3 undecided (Ape, TakeoffJumpRead, ArmReach): no cap warning; the untagged NewThing warns
			expect.truthy(warn, "untagged warns")
			expect.equal(
				lines[1],
				"[check_all] flags: 6 tagged (BUILT 2, MEASURED 1, FLIPPED 1, KILLED 1, RELEASE 1); lune run tools/flags"
			)
			expect.equal(#lines, 2, table.concat(lines, "\n"))
			expect.truthy(string.find(lines[2], "switch without a FLAG tag: Bot.NewThing", 1, true), lines[2])

			local function flag(path: string, state: string, value: number): FlagLedger.Flag
				return {
					path = path,
					value = value,
					lane = "B",
					made = "T-1",
					decide = "T-1.D",
					rule = "none",
					state = state,
					line = 1,
				}
			end
			local four = { flags = {}, errors = {}, untagged = {} } :: FlagLedger.Ledger
			for i = 1, 4 do
				table.insert(four.flags, flag(`Bot.F{i}`, if i % 2 == 0 then "BUILT" else "MEASURED", 0))
			end
			local l4, w4 = FlagLedger.checkLines(four)
			expect.equal(w4, false, "4 undecided = at the cap, no warning")
			expect.equal(#l4, 1)
			table.insert(four.flags, flag("Bot.F5", "BUILT", 0))
			local l5, w5 = FlagLedger.checkLines(four)
			-- Mutation (T-160, seen): `>=` UNDECIDED_CAP makes the 4-flag row warn.
			expect.equal(w5, true, "5 undecided > 4")
			expect.truthy(string.find(l5[2], "5 undecided experiment flags > 4", 1, true), l5[2])
			expect.truthy(string.find(l5[2], "Bot.F5 (BUILT, T-1.D)", 1, true), l5[2])

			local lies = {
				flags = { flag("Bot.A", "BUILT", 1), flag("Bot.B", "FLIPPED", 0), flag("Bot.C", "KILLED", 1) },
				errors = {},
				untagged = {},
			} :: FlagLedger.Ledger
			local ll, lw = FlagLedger.checkLines(lies)
			expect.equal(lw, true)
			expect.equal(#ll, 3, table.concat(ll, "\n")) -- KILLED at 1 is allowed (board-1-only switches under a killed parent)
		end
	)

	test("T-160 A2: tools/flags report groups by state, undecided first, problems last", function()
		local r = FlagLedger.report(FlagLedger.parse(FIXTURE))
		local b = string.find(r, "BUILT (undecided", 1, true)
		local m = string.find(r, "MEASURED (undecided", 1, true)
		local k = string.find(r, "KILLED, not deleted", 1, true)
		local f = string.find(r, "FLIPPED, not deleted", 1, true)
		local p = string.find(r, "Problems:", 1, true)
		expect.truthy(b and m and k and f and p and b < m and m < k and k < f and f < p, r)
		expect.truthy(string.find(r, "undecided 3 (cap 4)", 1, true), r)
	end)

	test(
		"T-160 A2: the real Config: every switch tagged, no malformed tag, no state / default lie",
		function()
			local l = FlagLedger.parse(fs.readFile(FlagLedger.CONFIG))
			expect.equal(table.concat(l.errors, " | "), "")
			expect.equal(table.concat(l.untagged, " | "), "")
			expect.equal(table.concat(FlagLedger.inconsistencies(l), " | "), "")
			local p = paths(l)
			-- the handbook 07 ledger rows, as tagged
			expect.equal(p["Bot.ThreatRead"] and p["Bot.ThreatRead"].state, "FLIPPED")
			expect.equal(p["Bot.ChargedPeak"] and p["Bot.ChargedPeak"].state, "FLIPPED")
			expect.equal(p["Bot.IntentBoard"] and p["Bot.IntentBoard"].state, "KILLED")
			-- A-166 (Dec 4): SetByTempo decided KILLED (kept), was MEASURED
			expect.equal(p["Bot.SetByTempo"] and p["Bot.SetByTempo"].state, "KILLED")
			-- A-169 (T-171.0): Ape and QuickCommit decided KILLED (kept), were MEASURED
			expect.equal(p["Bot.Ape"] and p["Bot.Ape"].state, "KILLED")
			expect.equal(p["Bot.QuickCommit"] and p["Bot.QuickCommit"].state, "KILLED")
			expect.equal(p["Bot.Ape"] and p["Bot.Ape"].decide, "A-169")
			-- A-171 (Q-123): the three block reads decided KILLED (kept) after A-164 step 4, were BUILT
			for _, k in { "Bot.TakeoffJumpRead", "Bot.BlockWipeAware", "Bot.DirectionRead" } do
				expect.equal(p[k] and p[k].state, "KILLED", k)
				expect.equal(p[k] and p[k].decide, "A-171", k)
			end
			-- A-180 (Q-131): SetPredictsHitter decided KILLED (kept), was MEASURED
			expect.equal(p["Bot.SetPredictsHitter"] and p["Bot.SetPredictsHitter"].state, "KILLED")
			expect.equal(p["Bot.SetPredictsHitter"] and p["Bot.SetPredictsHitter"].decide, "A-180")
			-- T-158 step 3 (Dec 4): AttackCal decided KILLED (kept) by its own phase standard under A-150, was BUILT
			expect.equal(p["Bot.AttackCal"] and p["Bot.AttackCal"].state, "KILLED")
			expect.equal(p["Bot.AttackCal"] and p["Bot.AttackCal"].decide, "T-158")
			expect.truthy(#l.flags >= 30, `{#l.flags} tagged`)
		end
	)
end
