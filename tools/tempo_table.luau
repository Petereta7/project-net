--!strict
-- T-096 part 3: the set-tempo mix from MatchLog files (a directory reads every *.jsonl under it, worker folders too).
-- Per bot Set (`setcontact`): its tempo ("legacy" when the set has none: Bot.SetByTempo 0 or no 6v6 option), and the
-- option the plan (`setplan`) chose for it. Prints sets by tempo, by option and by option x tempo, and the share of
-- plans with no option (the fall-back attack spot, a legacy set). T-096 part 3 step 3: the pin slide histogram (the
-- chosen option's slide toward the setter, setplan `slide`, by option x tempo of the set that followed).
-- T-236 part B: the Quick sets' charge histogram, flight times (min / median / p90 / max) and pass -> Set touch times
-- (the touch before the Set to the Set; how many under Set.ChargeTime: information only, bots have no hold).
-- Usage: lune run tools/tempo_table <dir-or-log> [more...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local Config = require("../src/shared/Config")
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
local quickCharges: { number } = {} -- T-236 part B
local quickFlights: { number } = {}
local quickPassToSet: { number } = {}
for _, path in paths do
	local lastPlan: { [string]: any } = {} -- by team
	local lastTouchT: number? = nil -- T-236 part B: the last accepted touch's time
	local quickPending = false -- a Quick setcontact waiting for its Set touch
	for _, line in MatchLog.split(fs.readFile(path)) do
		local e = MatchLog.decode(line)
		if e.ev == "rally" then
			lastTouchT, quickPending = nil, false
		elseif e.ev == "touch" and e.accepted then
			if quickPending and e.kind == "Set" and lastTouchT then
				table.insert(quickPassToSet, e.t - lastTouchT)
			end
			quickPending = false
			lastTouchT = e.t
		end
		if e.ev == "setcontact" and e.tempo == "Quick" then
			table.insert(quickCharges, tonumber(e.setCharge) or -1)
			table.insert(quickFlights, tonumber(e.setFlight) or -1)
			quickPending = true
		end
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

-- T-236 part B: the Quicks
local function q(t: { number }, f: number): number
	return t[math.clamp(math.floor(f * (#t - 1) + 0.5) + 1, 1, #t)]
end
table.sort(quickCharges)
table.sort(quickFlights)
table.sort(quickPassToSet)
print(`Quick sets: {#quickCharges}`)
if #quickCharges > 0 then
	local bins = { 0, 0, 0, 0, 0 } -- charge 1, [0.9, 1), [0.7, 0.9), [0.5, 0.7), < 0.5
	for _, c in quickCharges do
		local k = if c >= 1 - 1e-9
			then 1
			elseif c >= 0.9 then 2
			elseif c >= 0.7 then 3
			elseif c >= 0.5 then 4
			else 5
		bins[k] += 1
	end
	print(
		string.format(
			"  charge: median %.3f; 1: %d, [0.9, 1): %d, [0.7, 0.9): %d, [0.5, 0.7): %d, < 0.5: %d",
			q(quickCharges, 0.5),
			bins[1],
			bins[2],
			bins[3],
			bins[4],
			bins[5]
		)
	)
	print(
		string.format(
			"  flight s: min %.3f, median %.3f, p90 %.3f, max %.3f",
			quickFlights[1],
			q(quickFlights, 0.5),
			q(quickFlights, 0.9),
			quickFlights[#quickFlights]
		)
	)
end
if #quickPassToSet > 0 then
	local ct = Config.Set.ChargeTime
	local under = 0
	for _, d in quickPassToSet do
		if d < ct then
			under += 1
		end
	end
	print(
		string.format(
			"  pass -> Set touch s: min %.3f, median %.3f, max %.3f; %d of %d under Set.ChargeTime %.2f (information only)",
			quickPassToSet[1],
			q(quickPassToSet, 0.5),
			quickPassToSet[#quickPassToSet],
			under,
			#quickPassToSet,
			ct
		)
	)
end
