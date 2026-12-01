--!strict
-- T-083 (local only): one headless bot match, every stat on one line (incl. reasonBy_<reason>_<last touch>).
-- Usage: lune run tools/match_one [seed=1] [team=6] [rallies=20] [difficulty=Bot.Difficulty]
-- Practice Stillpoint cooldown (as the CI spec). A violation prints its first 3000 characters.
-- R-165: then the bot setters' jump set tally (JumpSetTally.line, as BotService's rally line).
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local JumpSetTally = require("../src/shared/JumpSetTally")
local MatchSim = require("../tests/MatchSim")

local t0 = os.clock()
local ok, stats, sim = pcall(MatchSim.run, {
	fps = 60,
	teamSize = tonumber(process.args[2]) or 6,
	seed = tonumber(process.args[1]) or 1,
	practice = true,
	difficulty = tonumber(process.args[4]),
}, tonumber(process.args[3]) or 20)
if not ok then
	print(string.sub(tostring(stats), 1, 3000))
	return
end
local keys = {}
for k in stats do
	table.insert(keys, k)
end
table.sort(keys)
local parts = {}
for _, k in keys do
	table.insert(parts, k .. "=" .. string.format("%.4g", stats[k]))
end
print(table.concat(parts, "  "))
-- R-165: the same jump set line BotService's rally line ends with
print("jump sets: " .. JumpSetTally.line((sim :: any).jumpSetTally, { "A", "B" }))
print(string.format("(%.1f s)", os.clock() - t0))
