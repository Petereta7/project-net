--!strict
-- A-126 item 1: dig by attack quality, flag 0 vs flag 1 (tests/DigSplit). Each arm is a sweep folder (or log); the
-- arms are paired by seed. Prints the 8 buckets (hit y x full-charge jump): n, mean spike speed, dig / kill / block for
-- each arm, the flag 1 - flag 0 dig difference with a match-clustered bootstrap 95 % CI, and A-126 item 2's rule.
-- The margin defaults to the dig margin `--early-stop default` declares (tests/SeqTest.DEFAULT_SPEC).
-- Then, for each bucket that fails the rule, the same paired comparison inside it by the set's option (KillTable's
-- label without its tempo, which never matches across the arms: flag 0 sets are "legacy") with each arm's option x tempo
-- mix, and by spike-speed band (|v0| below Spike.MaxSpeed - 10, up to the cap, at the cap: most spikes are clamped at
-- MaxSpeed, so quantiles collapse), so the table says whether the drop follows a set option or the faster spikes.
-- These breakdowns are information, not the rule.
-- Usage: lune run tools/dig_split <flag0-dir> <flag1-dir> [--margin <points>]
-- Exit 0 = the rule passes, 1 = a judged bucket fails, 2 = usage / no logs.
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local DigSplit = require("../tests/DigSplit")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local SeqTest = require("../tests/SeqTest")
local Config = require("../src/shared/Config")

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
	end
end

local function defaultMargin(): number
	local specs = SeqTest.parseSpec("default")
	for _, s in specs or {} do
		if s.key == "dig" then
			return s.margin
		end
	end
	return 2
end

local arms: { string } = {}
local margin = defaultMargin()
local i = 1
while i <= #process.args do
	local a = process.args[i]
	if a == "--margin" then
		margin = tonumber(process.args[i + 1]) or -1
		i += 2
	else
		table.insert(arms, a)
		i += 1
	end
end
if #arms ~= 2 or margin <= 0 then
	print("usage: lune run tools/dig_split <flag0-dir> <flag1-dir> [--margin <points>]")
	process.exit(2)
end

local matches: { { DigSplit.Match } } = {}
for k, dir in arms do
	local paths = {}
	collect(dir, paths)
	if #paths == 0 then
		print(`no *.jsonl logs under {dir}`)
		process.exit(2)
	end
	matches[k] = {}
	for _, path in paths do
		table.insert(matches[k], DigSplit.addEvents(MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))))
	end
	print(`flag {k - 1}: {dir} ({#paths} logs)`)
end
local r = DigSplit.compare(matches[1], matches[2], margin)
for _, line in DigSplit.report(r, margin) do
	print(line)
end

local function breakdown(title: string, keyOf: (DigSplit.Attack) -> string?, keys: { string })
	print("")
	print(title)
	local sub = DigSplit.compare(
		DigSplit.regroup(matches[1], keyOf, keys),
		DigSplit.regroup(matches[2], keyOf, keys),
		margin
	)
	local lines = DigSplit.report(sub, margin, keys)
	for k = 1, #lines - 1 do -- the last line is the rule, which belongs to the 8 buckets only
		print(lines[k])
	end
end

local function optionOf(label: string): string
	return (string.match(label, "^(.-) x ") or label) :: string
end

local CAP = Config.Spike.MaxSpeed
local AT_CAP = CAP - 0.05
local bands = {
	string.format("speed < %g", CAP - 10),
	string.format("speed %g-%g", CAP - 10, CAP),
	string.format("speed at the cap %g", CAP),
}

for _, row in r.rows do
	if row.fails then
		local b = row.bucket
		local count: { [string]: number } = {}
		local mix: { { [string]: number } } = { {}, {} }
		for k, arm in matches do
			for _, m in arm do
				for _, a in m.attacks do
					if a.bucket == b then
						local o = optionOf(a.option)
						count[o] = (count[o] or 0) + 1
						mix[k][a.option] = (mix[k][a.option] or 0) + 1
					end
				end
			end
		end
		local options: { string } = {}
		for o in count do
			table.insert(options, o)
		end
		table.sort(options, function(x, y)
			return if count[x] ~= count[y] then count[x] > count[y] else x < y
		end)
		breakdown(`{DigSplit.name(b)}: by the set's option`, function(a)
			return if a.bucket == b then optionOf(a.option) else nil
		end, options)
		for k = 1, 2 do
			local labels: { string } = {}
			for l in mix[k] do
				table.insert(labels, l)
			end
			table.sort(labels, function(x, y)
				return if mix[k][x] ~= mix[k][y] then mix[k][x] > mix[k][y] else x < y
			end)
			local parts: { string } = {}
			for _, l in labels do
				table.insert(parts, `{l} {mix[k][l]}`)
			end
			print(`  flag {k - 1} option x tempo mix: {table.concat(parts, ", ")}`)
		end
		breakdown(`{DigSplit.name(b)}: by spike speed`, function(a)
			if a.bucket ~= b then
				return nil
			end
			return bands[if a.speed >= AT_CAP then 3 elseif a.speed >= CAP - 10 then 2 else 1]
		end, bands)
	end
end
process.exit(if r.pass then 0 else 1)
