--!strict
-- R-187: how often the take-off read picks a different hitter at Bot.TakeoffJumpRead 1 than at 0, on the same worlds.
-- Plays headless bot matches at flag 1. On every BotBrain.attackTakeoff call it re-reads the same world at flag 0, and at
-- flag 1 with the R-187 ranking off (BotBrain._rankReachedForTests = false: earliest contact only). Counts the picks
-- (calls with a hitter at flag 1) and the picks whose hitter differs.
-- Usage: lune run tools/takeoff_pick_diff [seed0=8500] [seeds=20] [rallies=40]
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BotBrain = require("../src/shared/BotBrain")
local MatchSim = require("../tests/MatchSim")
local Tune = require("../src/shared/Tune")

local seed0 = tonumber(process.args[1]) or 8500
local seeds = tonumber(process.args[2]) or 20
local rallies = tonumber(process.args[3]) or 40

local orig = BotBrain.attackTakeoff
local n = { calls = 0, picks = 0, diff0 = 0, diffRank = 0, none0 = 0 }
local busy = false
BotBrain.attackTakeoff = function(w: any, team: string): any
	local got = orig(w, team)
	if busy then
		return got
	end
	busy = true
	n.calls += 1
	if got ~= nil then
		n.picks += 1
		local at0: any = nil
		Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 0 }, function()
			at0 = orig(w, team)
		end)
		if at0 == nil then
			n.none0 += 1
		elseif at0.id ~= got.id then
			n.diff0 += 1
		end
		BotBrain._rankReachedForTests = false
		local okR, atR = pcall(orig, w, team)
		BotBrain._rankReachedForTests = true
		assert(okR, atR)
		if atR ~= nil and (atR :: any).id ~= got.id then
			n.diffRank += 1
		end
	end
	busy = false
	return got
end

local t0 = os.clock()
Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 1 }, function()
	for s = seed0, seed0 + seeds - 1 do
		local ok, err = pcall(MatchSim.run, { fps = 60, teamSize = 6, seed = s, practice = true }, rallies)
		assert(ok, err)
	end
end)
BotBrain.attackTakeoff = orig
print(
	string.format(
		"seeds %d-%d x %d rallies, flag 1: attackTakeoff calls %d, picks %d; hitter differs vs flag 0: %d (%.1f %%), "
			.. "flag 0 none: %d; differs vs flag 1 ranking off: %d (%.1f %%) (%.0f s)",
		seed0,
		seed0 + seeds - 1,
		rallies,
		n.calls,
		n.picks,
		n.diff0,
		100 * n.diff0 / math.max(n.picks, 1),
		n.none0,
		n.diffRank,
		100 * n.diffRank / math.max(n.picks, 1),
		os.clock() - t0
	)
)
