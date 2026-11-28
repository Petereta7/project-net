--!strict
-- T-099 part 1: where each team gets scored on, from MatchLogs (tools/match_record or the Studio RecorderService).
-- Usage: lune run tools/heatmap <log dir | log.jsonl ...> [cell=10] [out=<dir>]
-- Writes <out>/heatmap-A.json / .svg and heatmap-B.json / .svg (out defaults to <first arg>/heatmap, or
-- .cache/heatmap for a file) and prints each team's ASCII grid, its top 5 cells with their breakdown, the
-- read-but-uncovered share and the points off the grid. Frames: see src/shared/HeatMap.luau.
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local HeatMap = require("../src/shared/HeatMap")
local HeatMapLog = require("../tests/HeatMapLog")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")

local cell = HeatMap.DEFAULT_CELL
local outDir: string? = nil
local paths = {}
local firstDir: string? = nil
for _, arg in process.args do
	local c = string.match(arg, "^cell=([%d.]+)$")
	local o = string.match(arg, "^out=(.+)$")
	if c then
		cell = tonumber(c) :: number
	elseif o then
		outDir = o
	elseif fs.isDir(arg) then
		firstDir = firstDir or arg
		local names = fs.readDir(arg)
		table.sort(names)
		for _, name in names do
			if string.sub(name, -6) == ".jsonl" then
				table.insert(paths, arg .. "/" .. name)
			end
		end
	else
		table.insert(paths, arg)
	end
end
if #paths == 0 then
	print("usage: lune run tools/heatmap <log dir | log.jsonl ...> [cell=10] [out=<dir>]")
	process.exit(1)
end
local out = outDir or (if firstDir then firstDir .. "/heatmap" else ".cache/heatmap")
fs.writeDir(out)

local parsed: HeatMapLog.Parsed = { points = {}, offGrid = { A = {}, B = {} } }
for _, path in paths do
	HeatMapLog.parse(MatchRecord.decodeAll(MatchLog.split(fs.readFile(path))), parsed)
end
local maps = HeatMapLog.maps(parsed, cell)

local function pct(x: number?): string
	return if x then string.format("%.0f %%", x * 100) else "-"
end
local function num(x: number?, f: string): string
	return if x then string.format(f, x) else "-"
end

print(string.format("%d logs, %d conceded points", #paths, #parsed.points))
for _, team in { "A", "B" } do
	local map = maps[team]
	print("")
	for _, line in HeatMapLog.ascii(map, team) do
		print(line)
	end
	print(string.format("top cells (of %g gridded points):", map.total))
	for i, c in HeatMap.top(map, 5) do
		local b = HeatMap.breakdown(map, c.row, c.col)
		print(
			string.format(
				"  %d. %s: %g | by %s (%s) | %s, shot %s (%s) | flight %s s, %s studs/s, blockers %s | read %s studs away, in the read cell %s | reachable %s%s | nearest defender %s studs",
				i,
				HeatMapLog.cellLabel(map, c.row, c.col),
				c.count,
				b.hitter or "-",
				pct(b.hitterShare),
				b.how or "-",
				b.shot or "-",
				pct(b.shotShare),
				num(b.flight, "%.2f"),
				num(b.speed, "%.0f"),
				num(b.blockers, "%g"),
				num(b.readDist, "%.1f"),
				pct(b.readSameShare),
				pct(b.reachableShare),
				if b.missReason then ", miss " .. b.missReason else "",
				num(b.nearest, "%.1f")
			)
		)
	end
	local kills, same, share = HeatMapLog.readButUncovered(map)
	print(
		string.format(
			"read-but-uncovered: %d of %d kills with a read landed in the read cell (%s)",
			same,
			kills,
			pct(share)
		)
	)
	local off = {}
	for how, n in parsed.offGrid[team] do
		table.insert(off, `{how} {n}`)
	end
	table.sort(off)
	print("off the grid: " .. (if #off > 0 then table.concat(off, ", ") else "none"))
	fs.writeFile(
		`{out}/heatmap-{team}.json`,
		serde.encode("json", HeatMapLog.json(map, team, parsed.offGrid[team]), true)
	)
	fs.writeFile(`{out}/heatmap-{team}.svg`, HeatMapLog.svg(map, team))
end
print(`\nwrote {out}/heatmap-A.json / .svg, heatmap-B.json / .svg`)
