--!strict
-- T-139 server suspects 2 / 3 (Coder B): per-call cost of the server-side pure hot paths, measured offline.
-- Usage: lune run tools/server_bench [seed=1] [rallies=20] [teamSize=6]
-- Runs one headless MatchSim match (practice, recording on as the live game's recorder is) with every listed module
-- function wrapped by tests/ServerBench (inclusive ms + heap KB per call; top-level calls summed per sim frame).
-- Prints the table (by total ms), our per-frame total p50 / p99 / max and the 10 worst frames with their top 3.
-- The wrapped list is ServerBench.targets() (BotViewOf is frozen: replan minus assign is the world build).
-- Read-only: no gameplay value changes; the wrappers are installed on this process's module tables only.
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local MatchSim = require("../tests/MatchSim")
local ServerBench = require("../tests/ServerBench")

local seed = tonumber(process.args[1]) or 1
local rallies = tonumber(process.args[2]) or 20
local teamSize = tonumber(process.args[3]) or 6

local b = ServerBench.new()
local undo = ServerBench.install(b)
local frame = MatchSim.frame
MatchSim.frame = function(sim)
	local t0 = os.clock()
	frame(sim)
	ServerBench.endFrame(b, (os.clock() - t0) * 1000)
end

local t0 = os.clock()
local ok, err = pcall(MatchSim.run, {
	fps = 60,
	teamSize = teamSize,
	seed = seed,
	practice = true,
	record = true,
}, rallies)
MatchSim.frame = frame
undo()
if not ok then
	print(string.sub(tostring(err), 1, 3000))
	process.exit(1)
end
print(
	`server_bench seed {seed} rallies {rallies} teamSize {teamSize} ({string.format("%.1f", os.clock() - t0)} s)`
)
print(ServerBench.format(b))
