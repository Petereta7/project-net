--!strict
-- T-111 part 1 item 3: tools/tune_apply's pure core (tests/TuneApply) on the real Config and on small sources.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local Tune = require("../src/shared/Tune")
local TuneApply = require("./TuneApply")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local CONFIG = "src/shared/Config.luau"

-- Run a Config source and return its table (the Roblox types tests/Loader gives this spec visible; Lune's globals
-- are injected into the table by luau.load).
local function loadConfig(src: string): any
	local env = {
		Vector3 = Vector3,
		Vector2 = Vector2,
		CFrame = CFrame,
		Color3 = Color3,
		Enum = Enum,
		NumberRange = NumberRange,
		UDim2 = UDim2,
		UDim = UDim,
	}
	return luau.load(src, { debugName = "Config", environment = env :: any })()
end

local function at(t: any, path: string): any
	for part in string.gmatch(path, "[^%.]+") do
		t = t[part]
	end
	return t
end

local function lines(s: string): { string }
	local out: { string } = {}
	for l in string.gmatch(s .. "\n", "([^\n]*)\n") do
		table.insert(out, l)
	end
	return out
end

local MINI = table.concat({
	"--!strict",
	"-- a { comment = 1 } that must not count",
	"local Config = {",
	"\tA = {",
	'\t\tName = "x = { 2 }", -- string with braces',
	"\t\tSpeed = 1.50, -- keep this comment",
	"\t\tBytes = 16 * 1024, -- an expression",
	"\t\tList = { 0.25, 0.5 },",
	"\t\tFeel = { G = 1.05, Drag = 0.20 },",
	"\t\t--[[ long { comment ]] Low = -2,",
	"\t\tHigh = 3,",
	"\t},",
	"\tRows = {",
	"\t\t{ X = 16 },",
	"\t\t[1] = { Y = 4 },",
	"\t},",
	"}",
	"Config.A.Late = 7",
	"return Config",
}, "\n")

local MINI_ENTRIES = {
	{ path = "A.Speed", min = 0, max = 10 },
	{ path = "A.Bytes", min = 0, max = 1e9 },
	{ path = "A.Feel.G", min = 0.3, max = 3 },
	{ path = "A.Feel.Drag", min = 0, max = 2 },
	{ path = "A.Low", min = -5, max = 5 },
	{ path = "A.High", min = -5, max = 5 },
}
local MINI_PAIRS = { { low = "A.Low", high = "A.High" } }

return function(test)
	test(
		"scanConfig on the real Config: every TuneList path has one plain-number slot = its default, but 3",
		function()
			local slots, dupes = TuneApply.scanConfig(fs.readFile(CONFIG))
			local dupeSet: { [string]: boolean } = {}
			for _, p in dupes do
				dupeSet[p] = true
			end
			local notPlain: { string } = {}
			for _, e in TuneList.Entries do
				local s = slots[e.path]
				expect.truthy(not dupeSet[e.path], `{e.path} once`)
				if s and s.literal then
					expect.equal(tonumber(s.text), TuneList.defaultOf(e.path), `{e.path} default`)
				else
					table.insert(notPlain, e.path)
				end
			end
			-- 1 / 30 and 1 / 60 are expressions; the approach one-shot is copied in code. tune_apply refuses these (row
			-- below), so their export lines are set in Config by hand. A new one here means a new hand-set TUNE.
			table.sort(notPlain)
			expect.equal(
				table.concat(notPlain, ", "),
				"Anim.BotRenderDelay, Anim.OneShots.ApproachTakeoff.Duration, Bot.AirInputDelay",
				"TUNEs without a plain Config number"
			)
			local p = TuneApply.plan(
				fs.readFile(CONFIG),
				"Bot.AirInputDelay = 0.02",
				TuneList.Entries,
				TuneList.Pairs
			)
			expect.equal(p.ok, false, "an expression slot is refused")
			local q = TuneApply.plan(
				fs.readFile(CONFIG),
				"Anim.OneShots.ApproachTakeoff.Duration = 0.2",
				TuneList.Entries,
				TuneList.Pairs
			)
			expect.equal(q.ok, false, "a path with no slot is refused")
		end
	)

	test("scanConfig skips strings / comments, keeps inline tables, gives array entries no path", function()
		local slots = TuneApply.scanConfig(MINI)
		expect.equal(slots["A.Speed"].text, "1.50", "Speed")
		expect.truthy(slots["A.Speed"].literal, "Speed literal")
		expect.truthy(not slots["A.Bytes"].literal, "Bytes is an expression")
		expect.equal(slots["A.Feel.Drag"].text, "0.20", "inline Drag")
		expect.equal(slots["A.Low"].text, "-2", "negative after a long comment")
		expect.equal(slots["A.Name"].literal, false, "a string value is not a number")
		expect.equal(slots["A.comment"], nil, "comment text ignored")
		expect.equal(slots["Rows.X"], nil, "array entry has no path")
		expect.equal(slots["Rows.Y"], nil, "[1] = { } has no path")
		expect.equal(slots["A.Late"], nil, "assignments after the table are not Config slots")
	end)

	test(
		"plan rewrites only the numbers: exact source, comments kept, other lines byte-identical, diff",
		function()
			local text = table.concat({
				"[NET] Tune export (session end): 3 override(s) — paste under ...",
				"12:01:02.345  [NET] TUNE A.Speed = 2.25 -- was 1.5",
				"A.Feel.Drag = 0.3 -- was 0.2",
				"A.High = 3",
				"",
			}, "\n")
			local p = TuneApply.plan(MINI, text, MINI_ENTRIES, MINI_PAIRS)
			expect.truthy(p.ok, table.concat(p.errors, "; "))
			expect.equal(p.changed, 2, "changed")
			expect.equal(p.unchanged, 1, "A.High already 3")
			local before, after = lines(MINI), lines(p.source)
			expect.equal(#after, #before, "same line count")
			for k, l in before do
				if k == 6 then
					expect.equal(after[k], "\t\tSpeed = 2.25, -- keep this comment", "Speed line")
				elseif k == 9 then
					expect.equal(after[k], "\t\tFeel = { G = 1.05, Drag = 0.3 },", "inline Drag line")
				else
					expect.equal(after[k], l, `line {k} untouched`)
				end
			end
			expect.equal(#p.diff, 4, "one -/+ pair per changed line")
			expect.equal(p.diff[1], "-6: \t\tSpeed = 1.50, -- keep this comment", "diff -")
			expect.equal(p.diff[2], "+6: \t\tSpeed = 2.25, -- keep this comment", "diff +")
		end
	)

	test(
		"plan refuses the whole file: unknown path, non-number, out of range, expression slot, pair, junk",
		function()
			local cases = {
				{ "A.Nope = 1", "not a TuneList path" },
				{ "A.Speed = abc", "is not a number" },
				{ "A.Speed = nan", "is not a number" },
				{ "A.Speed = 11", "outside" },
				{ "A.Bytes = 2048", "not a plain number" },
				{ "A.Low = 5", "would be above" },
				{ "A.Speed = 2 extra", "trailing text" },
				{ "just words", 'not "<path> = <number>"' },
				{ "A.Speed = 2\nA.Speed = 3", "twice" },
			}
			for _, case in cases do
				local text = "A.High = 4\n" .. case[1] -- a good line first: still nothing applied
				local p = TuneApply.plan(MINI, text, MINI_ENTRIES, MINI_PAIRS)
				expect.equal(p.ok, false, case[1])
				expect.equal(p.source, MINI, `{case[1]}: source unchanged`)
				expect.equal(#p.diff, 0, `{case[1]}: no diff`)
				expect.truthy(
					string.find(table.concat(p.errors, "\n"), case[2], 1, true) ~= nil,
					`{case[1]}: {case[2]}`
				)
			end
			local unlisted = TuneApply.plan(MINI, "A.Name = 1", MINI_ENTRIES, MINI_PAIRS)
			expect.equal(unlisted.ok, false, "a path in Config but not in TuneList is refused")
		end
	)

	test(
		"the real Config: Tune.exportLines -> plan -> the new Config holds exactly the tuned values",
		function()
			Tune.resetAll()
			local want = {
				["Receive.BoxSize.Width"] = 10.25,
				["Dive.BoxDown"] = 1.2,
				["Spike.HandSide"] = -0.35,
				["BallFeel.Serve.Drag"] = 0.3,
				["Set.MaxSpeed"] = 50,
			}
			for path, v in want do
				local ok = Tune.set(path, v)
				expect.truthy(ok, path)
			end
			local text = table.concat(Tune.exportLines(), "\n")
			Tune.resetAll()
			local source = fs.readFile(CONFIG)
			local p = TuneApply.plan(source, text, TuneList.Entries, TuneList.Pairs)
			expect.truthy(p.ok, table.concat(p.errors, "; "))
			local n = 0
			for _ in want do
				n += 1
			end
			expect.equal(p.changed, n, "one number per tuned path")
			local before, after = lines(source), lines(p.source)
			local diffLines = 0
			for k, l in before do
				if after[k] ~= l then
					diffLines += 1
				end
			end
			expect.equal(diffLines, #p.diff / 2, "only the diff's lines differ")
			local cfg = loadConfig(p.source)
			for _, e in TuneList.Entries do
				local expected = want[e.path] or TuneList.defaultOf(e.path)
				expect.equal(at(cfg, e.path), expected, e.path)
			end
		end
	)

	test("formatNumber: the shortest text that reads back exactly", function()
		for _, case in
			{
				{ 2, "2" },
				{ -3, "-3" },
				{ 0.2, "0.2" },
				{ 10.25, "10.25" },
				{ -0.35, "-0.35" },
				{ 1 / 3, nil },
			}
		do
			local s = TuneApply.formatNumber(case[1] :: number)
			expect.equal(tonumber(s), case[1], `{case[1]} round trip`)
			if case[2] then
				expect.equal(s, case[2], `{case[1]} text`)
			end
		end
	end)
end
