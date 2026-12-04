--!strict
-- R-192: the attack-assignment swap cause table (tests/SwapCause): one set per seed, in process.
-- Usage: lune run tools/swap_cause [--seeds 8500-8519] [Key=V,...]
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local SwapCause = require("../tests/SwapCause")

local args = process.args
local from, to = 8500, 8519
local tune: { [string]: number }? = nil
local i = 1
while i <= #args do
	local a = args[i]
	if a == "--seeds" then
		local s0, s1 = string.match(args[i + 1] or "", "^(%d+)%-(%d+)$")
		if not s0 then
			print("usage: lune run tools/swap_cause [--seeds 8500-8519] [Key=V,...]")
			process.exit(2)
		end
		from, to = tonumber(s0) :: number, tonumber(s1) :: number
		i += 2
	else
		local t: { [string]: number } = tune or {}
		for _, kv in string.split(a, ",") do
			local k, v = string.match(kv, "^([%w%.]+)=([%-%d%.]+)$")
			if not k then
				print(`bad override: {kv}`)
				process.exit(2)
			end
			t[k :: string] = tonumber(v) :: number
		end
		tune = t
		i += 1
	end
end

local all: { SwapCause.Row } = {}
for seed = from, to do
	local rows = SwapCause.record(seed, tune)
	for _, r in rows do
		table.insert(all, r)
	end
end
for _, line in SwapCause.report(all) do
	print(line)
end
