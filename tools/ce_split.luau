--!strict
-- R-110 step 1: split the reachable `committed_elsewhere` misses of a spike (MatchLog `miss`, kind Spike) by what the
-- blamed defender was doing and why it didn't play the ball:
--   * the audit slack (how much time the audit's reach model had to spare from where it stood at the contact);
--   * its task at the spike (last non-move `decision` before the spike touch: action / defence role) and how long
--     before the contact it was committed;
--   * whether the read was wrong: the commit goal's flat distance from the real landing;
--   * whether the ball changed after the contact (a `net` / tape event between the spike and the miss);
--   * what the spike's replan gave it (its first decision after the spike touch: action / defence, or "kept" when the
--     replan left it its task) and whether ANY bot of its team got the ball then (a receive / dive / free / predive
--     decision after the spike touch = "owner"; none = "no owner").
-- Usage: lune run tools/ce_split <arm dir> [more arm dirs...]
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local MatchLog = require("../src/shared/MatchLog")

if #process.args == 0 then
	print("usage: lune run tools/ce_split <arm dir> [more arm dirs...]")
	process.exit(2)
end

local function logs(dir: string, out: { string })
	local names = fs.readDir(dir)
	table.sort(names)
	for _, name in names do
		local full = dir .. "/" .. name
		if fs.isDir(full) then
			logs(full, out)
		elseif string.sub(name, -6) == ".jsonl" then
			table.insert(out, full)
		end
	end
end

local function v3(a: any): Vector3?
	return if type(a) == "table" and #a == 3 then Vector3.new(a[1], a[2], a[3]) else nil
end

local function flatDist(a: Vector3, b: Vector3): number
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

local function bin(v: number, edges: { number }, unit: string): string
	for i, e in edges do
		if v < e then
			return if i == 1 then `<{e}{unit}` else `{edges[i - 1]}-{e}{unit}`
		end
	end
	return `>={edges[#edges]}{unit}`
end

local OWNS = { receive = true, dive = true, free = true, predive = true }

type Dec = { label: string, t: number, goal: Vector3?, owns: boolean }

for _, dir in process.args do
	local paths = {}
	logs(dir, paths)
	local tally: { [string]: { [string]: number } } = {}
	local function inc(dim: string, k: string)
		local t = tally[dim] or {}
		tally[dim] = t
		t[k] = (t[k] or 0) + 1
	end
	local total, spikes, misses = 0, 0, 0
	for _, path in paths do
		local lastDec: { [number]: Dec } = {} -- bot -> last non-move decision
		local atSpike: { [number]: Dec } = {} -- bot -> that decision at the last spike touch
		local after: { [number]: Dec } = {} -- bot -> its first decision after the last spike touch
		local spikeT: number? = nil
		local ownerAfter = false
		local tape = false
		for line in string.gmatch(fs.readFile(path), "[^\n]+") do
			local e = MatchLog.decode(line) :: any
			local ev = e.ev
			if ev == "decision" and e.bot and e.action ~= "move" then
				local p = e.params or {}
				local d = p.defence
				local dec: Dec = {
					label = if d then `{e.action}/{d}` else e.action,
					t = e.t,
					goal = v3(p.goal),
					owns = OWNS[e.action] == true or d == "commit",
				}
				lastDec[e.bot] = dec
				if spikeT and e.t > (spikeT :: number) - 1e-9 and after[e.bot] == nil then
					after[e.bot] = dec
					if dec.owns and dec.label ~= "base/commit" then
						ownerAfter = true
					end
				end
			elseif ev == "touch" and e.accepted then
				if e.kind == "Spike" then
					spikes += 1
					spikeT = e.t
					atSpike = table.clone(lastDec)
					after = {}
					ownerAfter, tape = false, false
				else
					spikeT = nil
				end
			elseif ev == "net" then
				tape = true
			elseif ev == "miss" and e.kind == "Spike" then
				misses += 1
				if e.reachable and e.reason == "committed_elsewhere" and e.bot then
					total += 1
					local bot = e.bot
					inc("slack", bin(e.slack or 0, { 0.02, 0.05, 0.1, 0.2 }, "s"))
					local d = atSpike[bot]
					local land = v3(e.landPos)
					if d and spikeT then
						inc("task at spike", d.label)
						inc("committed before contact", bin(spikeT - d.t, { 0.15, 0.3, 0.6 }, "s"))
						if d.goal and land then
							inc(
								"commit goal -> landing",
								bin(flatDist(d.goal, land), { 4, 8, 12, 20 }, " studs")
							)
						end
					else
						inc("task at spike", "none")
					end
					inc("tape after the spike", if tape then "yes" else "no")
					local a = after[bot]
					inc("its task from the spike replan", if a then a.label else "kept")
					inc("team owner from the spike replan", if ownerAfter then "owner" else "no owner")
					inc(
						"owner x slack",
						`{if ownerAfter then "owner" else "no owner"} {bin(e.slack or 0, { 0.05, 0.1 }, "s")}`
					)
				end
			end
		end
	end
	print(
		`== {dir}  ({#paths} logs, {spikes} spikes, {misses} spike misses, {total} reachable committed_elsewhere)`
	)
	local dims = {}
	for k in tally do
		table.insert(dims, k)
	end
	table.sort(dims)
	for _, dim in dims do
		local t = tally[dim]
		local ks = {}
		for k in t do
			table.insert(ks, k)
		end
		table.sort(ks, function(a, b)
			return t[a] > t[b] or (t[a] == t[b] and a < b)
		end)
		local out = {}
		for _, k in ks do
			table.insert(out, string.format("%s %d (%.0f %%)", k, t[k], 100 * t[k] / math.max(total, 1)))
		end
		print(`  {dim}: {table.concat(out, ", ")}`)
	end
end
