--!strict
-- T-108 part 3b: run drills (tests/Drills.luau) and print their outcome rates.
-- Usage:
--   lune run tools/drill [<name> | all] [n=20] [seed=1] [fps=60] [team=A]
--       library drill(s), n instances each: outcome counts / rates, mean score with a 95 % CI, void share, s per drill
--   lune run tools/drill --from-heatmap <heatmap-X.json> [top=5] [per=4] [seed=1] [fps=60]
--       attack drills from tools/heatmap's top cells (the defending team = the map's team)
--   lune run tools/drill realism=<matches> [rallies=25] [n=20] [seed=1]
--       the realism comparison: each attack drill's outcome rates vs the same shot class pulled from <matches> full
--       6v6 matches (CRN, no Stillpoint, seeds seed..seed+matches-1), with the difference in points (flag > 5).
--       Lane C runs <= 20 matches locally (PROTOCOL "Third Coder").
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local Drills = require("../tests/Drills")
local MatchLog = require("../src/shared/MatchLog")
local MatchSim = require("../tests/MatchSim")
local Paired = require("../tests/Paired")

local args: { [string]: string } = {}
local positional: { string } = {}
local heatmapPath: string? = nil
local i = 1
while i <= #process.args do
	local a = process.args[i]
	local k, v = string.match(a, "^(%w+)=(.+)$")
	if a == "--from-heatmap" then
		heatmapPath = process.args[i + 1]
		i += 1
	elseif k then
		args[k :: string] = v :: string
	else
		table.insert(positional, a)
	end
	i += 1
end
local function num(key: string, default: number): number
	local v = args[key]
	if v == nil then
		return default
	end
	local n = tonumber(v)
	if n == nil then
		print(`{key}={v} is not a number`)
		process.exit(1)
	end
	return n :: number
end

local seed = num("seed", 1)
local n = num("n", 20)
local fps = num("fps", 60)
local team = args.team or "A"
if team ~= "A" and team ~= "B" then
	print("team must be A or B")
	process.exit(1)
end

type Tally = { counts: { [string]: number }, scores: { number }, total: number, secs: number }

local function newTally(): Tally
	return { counts = {}, scores = {}, total = 0, secs = 0 }
end

local function add(t: Tally, r: Drills.Result, secs: number)
	t.counts[r.outcome] = (t.counts[r.outcome] or 0) + 1
	t.total += 1
	t.secs += secs
	if r.outcome ~= "void" then
		table.insert(t.scores, r.score)
	end
end

local function rate(t: Tally, outcome: string): number?
	local valid = t.total - (t.counts.void or 0)
	if valid <= 0 then
		return nil
	end
	return (t.counts[outcome] or 0) / valid
end

local function line(name: string, t: Tally)
	local parts = {}
	for _, o in Drills.OUTCOMES do
		local c = t.counts[o]
		if c and o ~= "void" then
			table.insert(parts, string.format("%s %d (%.0f %%)", o, c, (rate(t, o) :: number) * 100))
		end
	end
	local score = "-"
	if #t.scores > 0 then
		local s = Paired.summary(t.scores)
		score = string.format("%.3f [%.3f, %.3f]", s.mean, s.lo, s.hi)
	end
	print(
		string.format(
			"%-14s n %d  void %d  %s  score %s  %.2f s / drill",
			name,
			t.total,
			t.counts.void or 0,
			table.concat(parts, ", "),
			score,
			t.secs / math.max(t.total, 1)
		)
	)
end

local function runSpecs(name: string, specs: { Drills.Spec }): Tally
	local t = newTally()
	for _, spec in specs do
		local t0 = os.clock()
		local ok, r = pcall(Drills.run, spec, { fps = fps })
		if not ok then
			print(`{name} #{spec.index}: {string.sub(tostring(r), 1, 2000)}`)
			process.exit(1)
		end
		add(t, r :: Drills.Result, os.clock() - t0)
	end
	line(name, t)
	return t
end

local function library(name: string): Tally
	local specs = {}
	for index = 1, n do
		table.insert(specs, Drills.build(name, seed, index, team))
	end
	return runSpecs(name, specs)
end

if heatmapPath then
	local json = serde.decode("json", fs.readFile(heatmapPath))
	local specs = Drills.fromHeatmap(json, seed, num("per", 4), num("top", 5))
	local byName: { [string]: { Drills.Spec } } = {}
	local order = {}
	for _, s in specs do
		if not byName[s.name] then
			byName[s.name] = {}
			table.insert(order, s.name)
		end
		table.insert(byName[s.name], s)
	end
	print(`{#specs} drills from {heatmapPath} (defending team {json.team})`)
	for _, name in order do
		runSpecs(name, byName[name])
	end
	return
end

local matches = args.realism and num("realism", 0) or nil
if matches then
	local rallies = num("rallies", 25)
	local byShot: { [string]: { [string]: number } } = {}
	local t0 = os.clock()
	for m = 0, matches - 1 do
		local sim = MatchSim.new({
			fps = fps,
			teamSize = 6,
			seed = seed + m,
			record = true,
			crn = true,
			stillpointChance = 0,
		})
		for _ = 1, rallies do
			MatchSim.rally(sim)
		end
		local evs = {}
		for _, l in sim.events :: { string } do
			table.insert(evs, MatchLog.decode(l))
		end
		for _, s in Drills.situations(evs) do
			local c = byShot[s.shot] or { total = 0 }
			byShot[s.shot] = c
			c[s.outcome] = (c[s.outcome] or 0) + 1
			c.total += 1
		end
	end
	print(string.format("%d matches x %d rallies in %.1f s", matches, rallies, os.clock() - t0))
	for _, shot in { "pinLine", "pinCross", "tip", "deepCorner" } do
		local d = library(shot)
		local m = byShot[shot] or { total = 0 }
		local parts = {}
		for _, o in { "kill", "blocked", "dug", "error" } do
			local mr = if m.total > 0 then (m[o] or 0) / m.total else nil
			local dr = rate(d, o)
			local diff = if mr and dr then (dr - mr) * 100 else nil
			table.insert(
				parts,
				string.format(
					"%s match %s drill %s%s",
					o,
					if mr then string.format("%.0f", mr * 100) else "-",
					if dr then string.format("%.0f", dr * 100) else "-",
					if diff
						then string.format(" (%+.0f%s)", diff, if math.abs(diff) > 5 then " !" else "")
						else ""
				)
			)
		end
		print(string.format("  %-11s match n %d: %s", shot, m.total, table.concat(parts, "; ")))
	end
	return
end

local which = positional[1] or "all"
if which == "all" then
	for _, name in Drills.LIBRARY do
		library(name)
	end
else
	local known = false
	for _, name in Drills.LIBRARY do
		known = known or name == which
	end
	if not known then
		print(`unknown drill {which} (known: {table.concat(Drills.LIBRARY, ", ")})`)
		process.exit(1)
	end
	library(which)
end
