--!strict
-- R-093 step 1: does the defenders' contact read (BotBrain.readContact) match the hitter's real take-off? Reads MatchLog
-- files (a directory reads every *.jsonl under it, one level of worker folders too) and pairs each `attack` event with
-- the defending team's `blockplan` reads of that set (logged since the last non-Spike touch, by the same hitter):
--   * kind mismatches: the read's run / stand (`readKind`) vs the attack's `running`, for the LAST read before the
--     contact and for the FIRST read of the set;
--   * |tc error|: |readTc - the attack's time| p50 / p90, by the attack's real kind (last read);
--   * attacks with no read, and with a read of another hitter (not paired).
-- Logs from before R-093 have no `readKind`; those reads are counted as "no kind".
-- Usage: lune run tools/read_kind <dir-or-log> [more...]
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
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
if #process.args == 0 then
	print("usage: lune run tools/read_kind <dir-or-log> [more...]")
	process.exit(2)
end
for _, a in process.args do
	add(a)
end

type Read = { kind: string?, tc: number, hitter: number? }
local c: { [string]: number } = {}
local function inc(k: string, n: number?)
	c[k] = (c[k] or 0) + (n or 1)
end
local errs: { [string]: { number } } = { run = {}, stand = {} }

for _, path in paths do
	local reads: { [string]: { Read } } = {} -- defending team -> this set's reads, in order
	for line in string.gmatch(fs.readFile(path), "[^\n]+") do
		local e = MatchLog.decode(line) :: any
		local ev = e.ev
		if ev == "touch" and e.accepted and e.kind ~= "Spike" then
			reads = {}
		elseif ev == "blockplan" and e.readTc and e.team then
			local list = reads[e.team] or {}
			reads[e.team] = list
			table.insert(list, { kind = e.readKind, tc = e.readTc, hitter = e.readHitter })
		elseif ev == "attack" then
			inc("attacks")
			local real = if e.running then "run" else "stand"
			inc(`attacks_{real}`)
			local mine: { Read } = {}
			local other = false
			for team, list in reads do
				if team ~= e.team then
					for _, r in list do
						if r.hitter == nil or r.hitter == e.hitter then
							table.insert(mine, r)
						else
							other = true
						end
					end
				end
			end
			if #mine == 0 then
				inc(if other then "otherHitter" else "noRead")
			else
				local first, last = mine[1], mine[#mine]
				if last.kind == nil then
					inc("noKind")
				else
					inc("paired")
					inc(`paired_{real}`)
					if last.kind ~= real then
						inc("mismatchLast")
						inc(`mismatchLast_{real}`)
					end
					if first.kind ~= real then
						inc("mismatchFirst")
					end
					table.insert(errs[real], math.abs(last.tc - e.t))
				end
			end
		end
	end
end

local function pct(a: number?, b: number?): string
	if not b or b == 0 then
		return "n/a"
	end
	return string.format("%.1f %%", 100 * (a or 0) / b)
end
local function q(list: { number }, p: number): string
	if #list == 0 then
		return "n/a"
	end
	table.sort(list)
	return string.format("%.3f", list[math.clamp(math.ceil(p * #list), 1, #list)])
end

print(`logs {#paths}  attacks {c.attacks or 0} (running {c.attacks_run or 0}, standing {c.attacks_stand or 0})`)
print(
	`paired {c.paired or 0}  no read {c.noRead or 0}  read of another hitter only {c.otherHitter or 0}  no kind (old log) {c.noKind or 0}`
)
print(
	`kind mismatch (last read) {c.mismatchLast or 0} / {c.paired or 0} = {pct(c.mismatchLast, c.paired)}  `
		.. `(real running read stand {c.mismatchLast_run or 0} / {c.paired_run or 0}, real standing read run {c.mismatchLast_stand or 0} / {c.paired_stand or 0})`
)
print(`kind mismatch (first read) {c.mismatchFirst or 0} / {c.paired or 0} = {pct(c.mismatchFirst, c.paired)}`)
for _, k in { "run", "stand" } do
	print(`|tc error| real {k}: n {#errs[k]}  p50 {q(errs[k], 0.5)} s  p90 {q(errs[k], 0.9)} s`)
end
