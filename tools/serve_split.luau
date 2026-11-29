--!strict
-- T-102 part 3 step 2 (Q-043 item 2): side-out after each kind of serve, split by landing zone, aim pitch, flight
-- time, the nearest receiver, the naive slack, the height over the net and the first receiving touch (tests/ServeSplit).
-- Each argument is one arm: a MatchLog file or a directory (every *.jsonl under it, worker folders too).
-- Usage: lune run tools/serve_split <dir-or-log> [more arms...] [--style floater|jump|all]   (default floater)
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local ServeSplit = require("../tests/ServeSplit")

local function collect(path: string, into: { string })
	if fs.isDir(path) then
		local names = fs.readDir(path)
		table.sort(names)
		for _, name in names do
			local full = path .. "/" .. name
			if fs.isDir(full) then
				collect(full, into)
			elseif string.sub(name, -6) == ".jsonl" then
				table.insert(into, full)
			end
		end
	else
		table.insert(into, path)
	end
end

local arms: { string } = {}
local style = "floater"
local i = 1
while i <= #process.args do
	local a = process.args[i]
	if a == "--style" then
		style = process.args[i + 1] or ""
		i += 1
	else
		table.insert(arms, a)
	end
	i += 1
end
if #arms == 0 or (style ~= "floater" and style ~= "jump" and style ~= "all") then
	print("usage: lune run tools/serve_split <dir-or-log> [more arms...] [--style floater|jump|all]")
	process.exit(2)
end

local function only(r: ServeSplit.Rec): boolean
	return style == "all" or r.style == style
end

for _, arm in arms do
	local paths: { string } = {}
	collect(arm, paths)
	local recs: { ServeSplit.Rec } = {}
	for _, p in paths do
		for _, r in ServeSplit.records(MatchRecord.decodeAll(MatchLog.split(fs.readFile(p)))) do
			table.insert(recs, r)
		end
	end
	print(`## {arm} ({#paths} logs, {#recs} serves; style {style})`)
	for _, line in
		ServeSplit.lines(
			"all",
			ServeSplit.split(recs, function(r)
				return r.style
			end)
		)
	do
		print(line)
	end
	local tables: { { string | (ServeSplit.Rec) -> string? } } = {
		{ "depth", ServeSplit.depth },
		{ "zone (depth d0 short .. d2 deep, lateral)", ServeSplit.depthLateral },
		{ "aim pitch (floater grid)", ServeSplit.aimPitchBin },
		{ "flight time", ServeSplit.flightBin },
		{ "nearest receiver to the landing", ServeSplit.nearestBin },
		{ "naive slack (flight - nearest / sprint)", ServeSplit.slackBin },
		{ "height over the net tape", ServeSplit.netBin },
		{ "seam gap (2nd nearest - nearest receiver)", ServeSplit.seamBin },
		{ "receiver moved (snap root -> contact)", ServeSplit.movedBin },
		{ "receiver role", ServeSplit.roleBin },
		{ "pass quality", ServeSplit.passBin },
		{ "first receiving touch", ServeSplit.firstKindBin },
		{ "first-ball attack result", ServeSplit.attackResultBin },
		{ "first-ball attacker -> result", ServeSplit.attackBin },
		{ "first-ball attack landing (with a dig read)", ServeSplit.attackLandBin },
	}
	for _, t in tables do
		local key = t[2] :: (ServeSplit.Rec) -> string?
		for _, line in ServeSplit.lines(t[1] :: string, ServeSplit.split(recs, key, only)) do
			print(line)
		end
	end
	local n, groups, share = ServeSplit.repeats(recs, only)
	print(
		string.format(
			"repeats: %d first-ball attacks with a dig read after %d distinct serves (server + launch v0 X / Y); %.0f %% land in their serve's most common 6-stud cell",
			n,
			groups,
			share * 100
		)
	)
	print("")
end
