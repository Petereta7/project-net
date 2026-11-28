--!strict
-- T-098 spec 5: decision-level parity. Replays every planner decision the game captured in Studio (BotDebug
-- "parity" "dump", saved as a .jsonl) through the same planner calls under Lune (tests/DecisionReplay) and diffs
-- each choice field by field. Exit 1 on any mismatch.
-- Usage: lune run tools/decision_parity <parity.jsonl> [--all]   (--all: list every record, not only mismatches)
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local DecisionParity = require("../src/shared/DecisionParity")
local DecisionReplay = require("../tests/DecisionReplay")
local MatchLog = require("../src/shared/MatchLog")

local path: string? = nil
local all = false
for _, arg in process.args do
	if arg == "--all" then
		all = true
	else
		path = arg
	end
end
if not path then
	print("usage: lune run tools/decision_parity <parity.jsonl> [--all]")
	process.exit(2)
end

local lines = MatchLog.split(fs.readFile(path :: string))
local byKind: { [string]: { n: number, bad: number } } = {}
local total, bad, choices, rngBad, planBad, missing = 0, 0, 0, 0, 0, 0
local worst = 0
local shown = 0
for i, line in lines do
	local r = DecisionReplay.run(DecisionParity.decode(line))
	total += 1
	choices += r.choices
	missing += r.missingReady
	local key = `{r.decision} on {r.kind or "?"}`
	local k = byKind[key] or { n = 0, bad = 0 }
	byKind[key] = k
	k.n += 1
	local ok = #r.mismatches == 0 and r.rngMatch
	if not r.rngMatch then
		rngBad += 1
	end
	if r.planMismatches > 0 then
		planBad += 1
	end
	if not ok then
		bad += 1
		k.bad += 1
		worst = math.max(worst, DecisionParity.maxAbs(r.mismatches))
	end
	if all or not ok then
		print(
			string.format(
				"#%-4d %-6s team %s %-9s %2d choices  %s  rng %s  %s",
				i,
				r.decision,
				r.team,
				r.kind or "?",
				r.choices,
				if ok then "same" else `{#r.mismatches} DIFF`,
				if r.rngMatch then "=" else "≠",
				r.summary
			)
		)
	end
	for _, m in r.mismatches do
		if shown < 40 then
			shown += 1
			print(
				`      {m.path}: game {DecisionParity.describe(m.expected)}  lune {DecisionParity.describe(
					m.got
				)}`
			)
		end
	end
end

print("")
local keys = {}
for key in byKind do
	table.insert(keys, key)
end
table.sort(keys)
for _, key in keys do
	print(string.format("  %-22s %4d records, %d differ", key, byKind[key].n, byKind[key].bad))
end
print(
	string.format(
		"decision parity: %d records, %d task choices, %d differ (rng end state differs on %d, plan on %d, max |Δ| %.3g); %d ready() answers missing",
		total,
		choices,
		bad,
		rngBad,
		planBad,
		worst,
		missing
	)
)
if bad > 0 then
	process.exit(1)
end
