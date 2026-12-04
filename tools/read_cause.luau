--!strict
-- A-161 (Q-116): the take-off read cause table (tests/ReadCause): one set per seed, in process, per arm.
-- Usage: lune run tools/read_cause [--seeds 8500-8519] [--arm <name> <flag> <shift> [Key=V,...]]... [--out <file>]
--        lune run tools/read_cause --table <arm.json> [more...]
-- With no --arm: three arms, "flag 0" (0, 0), "flag 1" (1, 0), "flag 1 -0.1" (1, -0.1). --out writes each arm's numbers
-- (one JSON line per arm) so arms can run in separate processes and --table prints them side by side.
-- Q-117: a shift ending in "t" (e.g. -0.1t) is time-only (the read's place stays at the unshifted read).
-- A-165: an --arm may end with a Tune list "Key=V[,Key=V...]" (e.g. Bot.DirectionRead=1) applied to that arm only.
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local MatchLog = require("../src/shared/MatchLog")
local ReadCause = require("../tests/ReadCause")

local args = process.args
local function usage()
	print(
		"usage: lune run tools/read_cause [--seeds 8500-8519] [--arm <name> <flag> <shift> [Key=V,...]]... [--out <file>]"
	)
	print("       lune run tools/read_cause --table <arm.json> [more...]")
	process.exit(2)
end

if args[1] == "--table" then
	local list = {}
	for i = 2, #args do
		for _, line in string.split(fs.readFile(args[i]), "\n") do
			if line ~= "" then
				table.insert(list, MatchLog.decode(line))
			end
		end
	end
	for _, line in ReadCause.reportStats(list) do
		print(line)
	end
	return
end

local from, to = 8500, 8519
local arms: { { name: string, flag: number, shift: number, timeOnly: boolean, extra: { [string]: number }? } } =
	{}
local out: string? = nil
local i = 1
while i <= #args do
	local a = args[i]
	if a == "--seeds" then
		local s0, s1 = string.match(args[i + 1] or "", "^(%d+)%-(%d+)$")
		if not s0 then
			usage()
		end
		from, to = tonumber(s0) :: number, tonumber(s1) :: number
		i += 2
	elseif a == "--arm" then
		local raw = args[i + 3] or ""
		local timeOnly = string.sub(raw, -1) == "t"
		local flag = tonumber(args[i + 2] or "")
		local shift = tonumber(if timeOnly then string.sub(raw, 1, -2) else raw)
		if not flag or not shift then
			usage()
		end
		local extra: { [string]: number }? = nil
		local list = args[i + 4]
		if list and string.sub(list, 1, 2) ~= "--" then
			local e: { [string]: number } = {}
			for _, kv in string.split(list, ",") do
				local k, v = string.match(kv, "^([%w%.]+)=([%-%d%.]+)$")
				local n = tonumber(v or "")
				if not k or not n then
					usage()
				end
				e[k :: string] = n :: number
			end
			extra = e
		end
		table.insert(arms, {
			name = args[i + 1],
			flag = flag :: number,
			shift = shift :: number,
			timeOnly = timeOnly,
			extra = extra,
		})
		i += if extra then 5 else 4
	elseif a == "--out" then
		out = args[i + 1]
		i += 2
	else
		usage()
	end
end
if #arms == 0 then
	arms = {
		{ name = "flag 0", flag = 0, shift = 0, timeOnly = false },
		{ name = "flag 1", flag = 1, shift = 0, timeOnly = false },
		{ name = "flag 1 -0.1", flag = 1, shift = -0.1, timeOnly = false },
	}
end
local seeds = {}
for s = from, to do
	table.insert(seeds, s)
end

local done = {}
local lines = {}
for _, spec in arms do
	local t0 = os.clock()
	local arm = ReadCause.arm(spec.name, seeds, spec.flag, spec.shift, spec.timeOnly, spec.extra)
	print(
		`{spec.name}: {#seeds} sets, {arm.reads} reads, {arm.unpaired} unpaired ({string.format(
			"%.0f",
			os.clock() - t0
		)} s)`
	)
	table.insert(done, arm)
	table.insert(lines, ReadCause.encodeArm(arm))
end
for _, line in ReadCause.report(done) do
	print(line)
end
if out then
	fs.writeFile(out, table.concat(lines, "\n") .. "\n")
end
