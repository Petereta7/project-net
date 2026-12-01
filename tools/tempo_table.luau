--!strict
-- T-096 part 3: the set-tempo mix from MatchLog files (a directory reads every *.jsonl under it, worker folders too).
-- Per bot Set (`setcontact`): its tempo ("legacy" when the set has none: Bot.SetByTempo 0 or no 6v6 option), and the
-- option the plan (`setplan`) chose for it. Prints sets by tempo, by option and by option x tempo, and the share of
-- plans with no option (the fall-back attack spot, a legacy set). T-096 part 3 step 3: the pin slide histogram (the
-- chosen option's slide toward the setter, setplan `slide`, by option x tempo of the set that followed).
-- Usage: lune run tools/tempo_table <dir-or-log> [more...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local MatchLog = require("../src/shared/MatchLog")

local paths: { string } = {}
local function add(path: string)
	if fs.isDir(path) then
		local names = fs.readDir(path)
		table.sort(names)
		for _, name in names do
			local full = path .. "/" .. name
			if fs.isDir(full) then
				add(full)
			elseif string.sub(name, -6) == ".jsonl" then
				table.insert(paths, full)
			end
		end
	elseif fs.isFile(path) then
		table.insert(paths, path)
	else
		print(`not found: {path}`)
		process.exit(2)
	end
end
for _, arg in process.args do
	add(arg)
end

local sets = 0
local byTempo: { [string]: number } = {}
local byOption: { [string]: number } = {}
local cross: { [string]: number } = {}
local plans, noOption = 0, 0
local slides: { [string]: number } = {} -- "<option> x <tempo> <slide>" -> sets
for _, path in paths do
	local lastPlan: { [string]: any } = {} -- by team
	for _, line in MatchLog.split(fs.readFile(path)) do
		local e = MatchLog.decode(line)
		if e.ev == "setplan" then
			plans += 1
			lastPlan[e.team] = e
			if e.option == nil then
				noOption += 1
			end
		elseif e.ev == "setcontact" then
			sets += 1
			local tempo = e.tempo or "legacy"
			local plan = lastPlan[e.team]
			local option = if plan and plan.setter == e.setter and plan.option then plan.option else "none"
			byTempo[tempo] = (byTempo[tempo] or 0) + 1
			byOption[option] = (byOption[option] or 0) + 1
			local key = `{option} x {tempo}`
			cross[key] = (cross[key] or 0) + 1
			if option == "outside" or option == "opposite" then
				local slide = if plan and plan.setter == e.setter then tonumber(plan.slide) or 0 else 0
				local sk = string.format("%s %4.1f", key, slide)
				slides[sk] = (slides[sk] or 0) + 1
			end
		end
	end
end

local function show(title: string, t: { [string]: number })
	local keys = {}
	for k in t do
		table.insert(keys, k)
	end
	table.sort(keys)
	print(title)
	for _, k in keys do
		print(string.format("  %-22s %6d  %5.1f %%", k, t[k], 100 * t[k] / math.max(sets, 1)))
	end
end
print(`{#paths} logs, {sets} bot sets, {plans} 6v6 set plans ({noOption} with no option)`)
show("by tempo:", byTempo)
show("by option (the plan's):", byOption)
show("option x tempo:", cross)
show("pin slide (studs toward the setter):", slides)
