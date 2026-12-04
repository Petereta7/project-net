--!strict
-- A-164 step 4 / A-165: the hitters' lane mix and where the kills land, per arm (tests/LaneMix). Each argument is one
-- arm, `name=path`: a MatchLog file or a directory (every *.jsonl under it, e.g. a --phases sweep's --out).
-- Usage: lune run tools/lane_mix [--seeds 8500-8519] <name>=<dir-or-log> [more arms...]
-- --seeds keeps only the logs named match-<seed>-* in that range (so a stopped arm and a full one pair the same seeds).
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local LaneMix = require("../tests/LaneMix")
local MatchLog = require("../src/shared/MatchLog")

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

local argv = table.clone(process.args)
local seedLo, seedHi = -math.huge, math.huge
if argv[1] == "--seeds" then
	local a, b = string.match(argv[2] or "", "^(%d+)%-(%d+)$")
	if not a then
		argv = {}
	else
		seedLo, seedHi = tonumber(a) :: number, tonumber(b) :: number
		table.remove(argv, 1)
		table.remove(argv, 1)
	end
end
if #argv == 0 then
	print("usage: lune run tools/lane_mix [--seeds 8500-8519] <name>=<dir-or-log> [more arms...]")
	process.exit(2)
end

local function inRange(file: string): boolean
	local seed = tonumber(string.match(file, "match%-(%d+)%-[^/]*$") or "")
	return seed == nil or (seed >= seedLo and seed <= seedHi)
end

local arms = {}
for _, a in argv do
	local name, path = string.match(a, "^([^=]+)=(.+)$")
	if not name then
		name, path = a, a
	end
	local all, files = {}, {}
	collect(path :: string, all)
	for _, f in all do
		if inRange(f) then
			table.insert(files, f)
		end
	end
	local rows = {}
	for _, f in files do
		local events = {}
		for _, line in string.split(fs.readFile(f), "\n") do
			-- only the lines LaneMix.rows reads (decoding the decision / snap lines is most of the time)
			if
				string.find(line, '"ev":"touch"', 1, true)
				or string.find(line, '"ev":"point"', 1, true)
				or string.find(line, '"ev":"rally"', 1, true)
			then
				table.insert(events, MatchLog.decode(line))
			end
		end
		for _, r in LaneMix.rows(events) do
			table.insert(rows, r)
		end
	end
	print(`{name}: {#files} logs, {#rows} attacks`)
	table.insert(arms, { name = name :: string, rows = rows })
end
print("")
for _, line in LaneMix.report(arms) do
	print(line)
end
