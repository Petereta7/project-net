--!strict
-- T-130: the share of Stillpoint pick spikes blocked vs normal spikes, from MatchLog files (tests/PickBlock counts:
-- every accepted non-serve Spike; blocked = the other team's Block is the next accepted touch).
-- Usage: lune run tools/pick_block_share <sweep-dir-or-log> [more...]   (a directory reads every *.jsonl under it)
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local MatchLog = require("../src/shared/MatchLog")
local PickBlock = require("../tests/PickBlock")

local function collect(path: string, out: { string })
	if fs.isDir(path) then
		local names = fs.readDir(path)
		table.sort(names)
		for _, name in names do
			local full = path .. "/" .. name
			if fs.isDir(full) then
				collect(full, out)
			elseif string.sub(name, -6) == ".jsonl" then
				table.insert(out, full)
			end
		end
	elseif fs.isFile(path) then
		table.insert(out, path)
	else
		print(`not found: {path}`)
		process.exit(2)
	end
end

if #process.args == 0 then
	print("usage: lune run tools/pick_block_share <sweep-dir-or-log> [more...]")
	process.exit(2)
end
local files: { string } = {}
for _, a in process.args do
	collect(a, files)
end
local t = PickBlock.new()
for _, file in files do
	local events = {}
	for _, line in MatchLog.split(fs.readFile(file)) do
		if line ~= "" then
			table.insert(events, MatchLog.decode(line))
		end
	end
	PickBlock.add(t, events)
end
print(`{#files} logs`)
print("| attack | n | blocked | share | 95 % CI |")
print("|---|---|---|---|---|")
local function row(label: string, c: PickBlock.Counts)
	local p, lo, hi = PickBlock.share(c)
	print(
		string.format(
			"| %s | %d | %d | %.1f %% | [%.1f, %.1f] |",
			label,
			c.n,
			c.blocked,
			100 * p,
			100 * lo,
			100 * hi
		)
	)
end
row("normal spike", t.normal)
row(
	"Stillpoint pick (all)",
	{ n = t.pickBlue.n + t.pickRed.n, blocked = t.pickBlue.blocked + t.pickRed.blocked }
)
row("  pick, map blue", t.pickBlue)
row("  pick, map red", t.pickRed)
