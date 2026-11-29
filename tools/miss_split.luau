--!strict
-- A-077 item 2: where the reachable misses come from. Reads MatchLog files (a directory reads every *.jsonl under it,
-- one level of worker folders too) and splits the T-094 `miss` events:
--   * by the touch that sent the ball (the audit's `kind`): Block vs every other touch;
--   * for a Block: the box state at the block touch (`lean` on the touch event: square / lean L / lean R; "?" = a log
--     from before the field), and soft block (the hitter's team gets it back) vs a deflection that ends on the
--     blocker's side;
--   * and the balls the audit never sees: a Block touch whose ball lands In on the BLOCKER's own side untouched (the
--     audit after a touch defends the toucher's opponents, so a deflection into our own court is not audited).
-- Usage: lune run tools/miss_split <dir-or-log> [more...]
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")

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
	else
		table.insert(paths, path)
	end
end
for _, arg in process.args do
	add(arg)
end
if #paths == 0 then
	print("usage: lune run tools/miss_split <dir-or-log> [more...]")
	process.exit(2)
end

local function leanName(lean: any): string
	if lean == nil then
		return "?"
	end
	local n = tonumber(lean) or 0
	return if n < 0 then "lean L" elseif n > 0 then "lean R" else "square"
end

local counts: { [string]: number } = {}
local keys: { string } = {}
local function inc(k: string)
	if counts[k] == nil then
		table.insert(keys, k)
	end
	counts[k] = (counts[k] or 0) + 1
end
local attacks, blockTouches = 0, 0
local blockLean: { [string]: number } = {}
local ownDrops: { [string]: number } = {}
local reachable, all = 0, 0

for _, path in paths do
	local events = MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))
	local last: any = nil
	local before: any = nil -- the touch before `last` (a Block's: the attack it stopped)
	for _, e in events do
		local ev = e.ev
		if ev == "rally" then
			last, before = nil, nil
		elseif ev == "touch" and e.accepted then
			before = last
			if e.kind == "Spike" and not e.serve then
				attacks += 1
			elseif e.kind == "Block" then
				blockTouches += 1
				local ln = leanName(e.lean)
				blockLean[ln] = (blockLean[ln] or 0) + 1
			end
			last = e
		elseif ev == "miss" then
			all += 1
			if e.reachable then
				reachable += 1
				local by = if last and last.kind == "Block"
					then `Block {leanName(last.lean)}`
					else "other touch"
				inc(`{by} | {e.reason}{if e.detail then ":" .. e.detail else ""}`)
				inc(`{by} | (all)`)
				local sl = tonumber(e.slack) or 0
				local bucket = if sl < 0.05
					then "< 0.05"
					elseif sl < 0.1 then "0.05-0.1"
					elseif sl < 0.2 then "0.1-0.2"
					else ">= 0.2"
				inc(`{if last and last.kind == "Block" then "Block" else "other touch"} | slack {bucket} s`)
				if last and last.kind == "Block" then
					local fl = tonumber(e.t) and tonumber(last.t) and (e.t - last.t) or 0
					inc(
						`Block | flight {if fl < 0.3 then "< 0.3" elseif fl < 0.6 then "0.3-0.6" else ">= 0.6"} s, {if (
								last.v0 and last.v0[2] or 0
							) < -20
							then "down (stuff/wipe)"
							else "up / soft"}`
					)
					local hitter = before ~= nil and before.who == e.bot
					inc(
						`Block (any) | blamed = {if hitter
							then "the hitter"
							else `{e.role or "?"} (not the hitter)`}`
					)
				end
			end
		elseif ev == "land" then
			if last and last.kind == "Block" and e.result == "In" and e.side == last.team then
				local ln = leanName(last.lean)
				ownDrops[ln] = (ownDrops[ln] or 0) + 1
			end
			last = nil
		end
	end
end

local function pct(n: number, d: number): string
	return if d > 0 then string.format("%.1f %%", 100 * n / d) else "-"
end
print(string.format("%d logs, %d attacks, %d block touches", #paths, attacks, blockTouches))
local lines = {}
for k, n in blockLean do
	table.insert(lines, `{k} {n} ({pct(n, blockTouches)})`)
end
table.sort(lines)
print("block touches by box state: " .. table.concat(lines, ", "))
print(string.format("misses %d, reachable %d (%s of attacks)", all, reachable, pct(reachable, attacks)))
table.sort(keys, function(a, b)
	if counts[a] ~= counts[b] then
		return counts[a] > counts[b]
	end
	return a < b
end)
for _, k in keys do
	print(string.format("  %-48s %5d  (%s of attacks)", k, counts[k], pct(counts[k], attacks)))
end
local drops = {}
local nDrops = 0
for k, n in ownDrops do
	nDrops += n
	table.insert(drops, `{k} {n}`)
end
table.sort(drops)
print(
	string.format(
		"not audited: a Block's ball landing In untouched on the blocker's own side: %d (%s of attacks) [%s]",
		nDrops,
		pct(nDrops, attacks),
		table.concat(drops, ", ")
	)
)
