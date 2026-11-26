--!strict
-- T-081 §5 (local only, not CI): headless bot matches with random seeds, real Stillpoint cooldown. Prints rally length,
-- touches per rally, point reasons, side-out %, serve ace / fault %, spike kill %, block %, Stillpoint pick -> point %
-- (red vs blue), and every invariant violation with its seed (the match is skipped from the totals).
-- Usage: lune run tools/match_report [rallies=10000] [fps=60]
-- Replay one match and print its full violation: lune run tools/match_report <rallies> <fps> <seed> [team] [practice]
-- (team defaults to seed % 6 + 1; "practice" = the practice Stillpoint cooldown, as the CI spec uses)
-- R-050: a 6th argument "safety=<studs>" replays with that map block safety (safety=0 = the map before R-050)
-- T-083: a fixed team size for every random match: lune run tools/match_report <rallies> <fps> team<N> (e.g. team6)
local roblox = require("@lune/roblox") :: any
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local MatchSim = require("../tests/MatchSim")

local PER_MATCH = 50
local rallies = tonumber(process.args[1]) or 10000
local fps = tonumber(process.args[2]) or 60
local replay = tonumber(process.args[3])
local fixedTeam = if process.args[3] then tonumber(string.match(process.args[3], "^team(%d)$")) else nil

-- T-089: "latency=<s>" anywhere in the arguments sets the sim's spike-path latency (default Bot.VirtualLatency, 0 = off)
local latency: number? = nil
for _, a in process.args do
	local v = tonumber(string.match(a, "^latency=([%d.]+)$") or "")
	if v then
		latency = v
	end
end

local function teamSize(seed: number): number
	return fixedTeam or seed % 6 + 1
end

if replay then
	local team = tonumber(process.args[4]) or teamSize(replay)
	local practice = process.args[5] == "practice"
	local safety = tonumber(string.match(process.args[6] or "", "^safety=([%d.]+)$") or "")
	local ok, err = pcall(
		MatchSim.run,
		{
			fps = fps,
			teamSize = team,
			seed = replay,
			practice = practice,
			mapBlockSafety = safety,
			latency = latency,
		},
		rallies
	)
	print(if ok then "no violation" else tostring(err))
	return
end

local total: { [string]: number } = {}
local violations: { string } = {}
local base = os.time() % 1000000 * 100
local played = 0
local matches = 0
local t0 = os.clock()
while played < rallies do
	matches += 1
	local seed = base + matches
	local ok, err = pcall(function()
		local stats =
			MatchSim.run({ fps = fps, teamSize = teamSize(seed), seed = seed, latency = latency }, PER_MATCH)
		for k, v in stats do
			total[k] = (total[k] or 0) + v
		end
	end)
	if ok then
		played += PER_MATCH
	else
		local text = tostring(err)
		table.insert(violations, string.sub(text, 1, (string.find(text, "\nlog:", 1, true) or 400) - 1))
	end
end

local function n(k: string): number
	return total[k] or 0
end
local function pct(a: number, b: number): string
	return if b > 0 then string.format("%.1f %%", 100 * a / b) else "-"
end

local r = n("rallies")
print(
	string.format(
		"== T-081 match report: %d rallies at %d fps, team %s (%d matches, %.0f s)",
		r,
		fps,
		if fixedTeam then tostring(fixedTeam) else "1..6",
		matches,
		os.clock() - t0
	)
)
print(string.format("rally length      %.2f s game time (mean)", n("rallyTime") / math.max(r, 1)))
print(string.format("touches / rally   %.2f (serve included)", n("rallyTouches") / math.max(r, 1)))
local reasons = {}
for k, v in total do
	if string.sub(k, 1, 7) == "reason_" then
		table.insert(reasons, string.format("%s %d (%s)", string.sub(k, 8), v, pct(v, r)))
	end
end
table.sort(reasons)
print("point reasons     " .. table.concat(reasons, ", "))
print("side-out          " .. pct(n("sideOuts"), r))
local serves = n("rallies")
print(
	string.format(
		"serve             ace %s, fault %s (floaters %d, jump serves %d, jump serve with no plan %d)",
		pct(n("aces"), serves),
		pct(n("serveFaults"), serves),
		n("floaters"),
		n("jumpServes"),
		n("jumpServeNoPlan")
	)
)
print(
	"spike kill        "
		.. pct(n("kills"), n("touch_Spike"))
		.. string.format(" of %d spikes", n("touch_Spike"))
)
print(
	"block             "
		.. pct(n("blockedSpikes"), n("touch_Spike"))
		.. string.format(
			" of spikes blocked (%d blocks, %d wipes, %d server-resolved)",
			n("touch_Block"),
			n("wipes"),
			n("serverResolvedBlocks")
		)
)
print(
	string.format(
		"Stillpoint        %d activations, %d timeouts; red picks %d -> point %s; blue picks %d -> point %s",
		n("stillpoints"),
		n("freezeTimeouts"),
		n("pickRed"),
		pct(n("pickRedPoints"), n("pickRed")),
		n("pickBlue"),
		pct(n("pickBluePoints"), n("pickBlue"))
	)
)
local other = {}
for k, v in total do
	if string.find(k, "^reject_") or string.find(k, "^pressExpired_") or string.find(k, "^touch_") then
		table.insert(other, string.format("%s %d", k, v))
	end
end
table.sort(other)
print("touches / misses  " .. table.concat(other, ", "))
print(string.format("violations        %d", #violations))
for _, v in violations do
	print("  " .. string.gsub(v, "\n", "\n  "))
end
