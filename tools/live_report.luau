--!strict
-- T-120 part C slice 3: the frame-by-frame report on live match recordings (tools/live_fetch's .cache/live files).
-- Bug! marks first (±10 s, every sample: every actor's position / facing / state and its last task), then per match the
-- track twitch events (R-117's rule), every rejected touch, the reachable misses (T-094) and the match_stats summary.
--
--   lune run tools/live_report [dir or .jsonl files ...] [md=<file>] [json=<file>]
--
-- Defaults: every *.jsonl under .cache/live (one level of day directories), md=.cache/live/report.md,
-- json=.cache/live/report.json. Prints the markdown's first line (the counts).

local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local LiveReport = require("../tests/LiveReport")

local paths: { string } = {}
local mdFile, jsonFile = ".cache/live/report.md", ".cache/live/report.json"
local inputs: { string } = {}
for _, a in process.args do
	local k, v = string.match(a, "^(%w+)=(.*)$")
	if k == "md" then
		mdFile = v :: string
	elseif k == "json" then
		jsonFile = v :: string
	else
		table.insert(inputs, a)
	end
end
if #inputs == 0 then
	inputs = { ".cache/live" }
end

local function addDir(dir: string, depth: number)
	local names = fs.readDir(dir)
	table.sort(names)
	for _, name in names do
		local p = `{dir}/{name}`
		if fs.isDir(p) and depth > 0 then
			addDir(p, depth - 1)
		elseif string.sub(name, -6) == ".jsonl" then
			table.insert(paths, p)
		end
	end
end

for _, a in inputs do
	if fs.isDir(a) then
		addDir(a, 1)
	elseif fs.isFile(a) then
		table.insert(paths, a)
	else
		print(`live_report: no such file or directory: {a}`)
		process.exit(2)
	end
end

local matches = {}
for _, p in paths do
	local metaFile = string.gsub(p, "%.jsonl$", ".meta.json")
	local meta = nil
	if fs.isFile(metaFile) then
		local ok, v = pcall(serde.decode, "json", fs.readFile(metaFile))
		meta = if ok then v else nil
	end
	-- the name: <day>/<job>-<match> when it sits in a day directory
	local day, file = string.match(p, "([^/\\]+)[/\\]([^/\\]+)%.jsonl$")
	local name = if day and string.match(day, "^%d%d%d%d%d%d%d%d$") then `{day}/{file}` else (file or p)
	table.insert(matches, LiveReport.analyse(name, fs.readFile(p), meta))
end

local md = LiveReport.markdown(matches, `Live match report ({os.date("!%Y-%m-%d %H:%M")} UTC)`)
for _, f in { mdFile, jsonFile } do
	local dir = string.match(f, "^(.*)[/\\][^/\\]+$")
	if dir and dir ~= "" and not fs.isDir(dir) then
		fs.writeDir(dir)
	end
end
fs.writeFile(mdFile, md)
fs.writeFile(jsonFile, serde.encode("json", LiveReport.json(matches), true))
local counts = string.split(md, "\n")[3]
print(`live_report: {counts}`)
print(`live_report: wrote {mdFile} and {jsonFile}`)
