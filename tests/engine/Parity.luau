--!strict
-- T-114 part 2, scenario (a) "parity": a bots-only Bots6 session on the live server, recorded by the game's own
-- RecorderService (DebugGate turns recording on in an engine task), returned as MatchLog lines. The comparison with
-- MatchSim on the same seed runs after the task, in Lune (tools/engine_post -> tests/EngineParity), because MatchSim
-- lives in tests/ and needs no server. Settings that make the two comparable: both teams at difficulty 1 (BotDebug
-- difficulty 1; teammates are always 1), Stillpoint never (the sim's stillpointChance 0), the seed in Config.Bot.Seed
-- before the spawn (the header carries it; in Studio, where this VM's Config is a copy, the header says which seed ran).
-- args: seed (default Config's), seconds (live play time, default 230; the task's deadline is 290 s).
-- Everything goes through the NetDebug bridges, so the same module can be dry-run in Studio Play.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Boot = require(script.Parent:WaitForChild("Boot"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local MatchLog = require(Shared:WaitForChild("MatchLog")) :: any

-- The events tools/engine_post needs (tests/EngineParity + the header); the rest (decisions, reads, plans) stays out
-- of the result to keep it small.
local KEEP = {
	header = true,
	rally = true,
	touch = true,
	point = true,
	land = true,
	miss = true,
	rotation = true,
	attack = true,
	freeze = true,
	unfreeze = true,
} :: { [string]: boolean }

local function say(k: string, v: any)
	print(`[ENGINE] parity {k} = {tostring(v)}`)
end

return function(args: { [string]: any }): { [string]: any }
	local seconds = if type(args.seconds) == "number" then math.clamp(args.seconds, 20, 260) else 230
	local boot = Boot.services()
	local bot = Boot.bridge("BotDebug")
	local rec = Boot.bridge("RecorderDump")

	bot:Invoke("mode", "Off")
	rec:Invoke("clear")
	if type(args.seed) == "number" and args.seed >= 1 then
		Config.Bot.Seed = args.seed
	end
	bot:Invoke("stillpoint", "never")
	bot:Invoke("difficulty", 1)
	bot:Invoke("mode", "Bots6", nil, true)
	say("seed", Config.Bot.Seed)
	local t0 = os.clock()
	local nextSay = 30
	while os.clock() - t0 < seconds do
		task.wait(1)
		if os.clock() - t0 >= nextSay then
			nextSay += 30
			local s = bot:Invoke("stats")
			say("progress", `{math.floor(os.clock() - t0)} s, score {s.scoreA}-{s.scoreB}`)
		end
	end
	local statsRaw = bot:Invoke("stats")
	bot:Invoke("mode", "Off")
	bot:Invoke("difficulty", nil)
	bot:Invoke("stillpoint", "auto")
	local text = rec:Invoke("dump")
	local lines: { string } = {}
	local points, rallies = 0, 0
	for _, line in MatchLog.split(text) do
		local ev = string.match(line, '"ev":"([%w_]+)"')
		if ev and KEEP[ev] then
			table.insert(lines, line)
			if ev == "point" then
				points += 1
			elseif ev == "rally" then
				rallies += 1
			end
		end
	end
	local stats: { [string]: any } = {}
	for k, v in statsRaw do
		stats[tostring(k)] = if type(v) == "number" or type(v) == "string" then v else tostring(v)
	end
	local bytes = 0
	for _, l in lines do
		bytes += #l + 1
	end
	say("rallies", rallies)
	say("points", points)
	say("lines", `{#lines} ({bytes} B)`)
	local hasHeader = lines[1] ~= nil and string.find(lines[1], '"ev":"header"', 1, true) ~= nil
	local ok = hasHeader and points >= 1
	return {
		ok = ok,
		summary = string.format(
			"live %d rallies, %d points in %d s (seed %s)%s",
			rallies,
			points,
			seconds,
			tostring(Config.Bot.Seed),
			if hasHeader then "" else ", NO HEADER (recording off?)"
		),
		data = {
			lines = lines,
			stats = stats,
			seconds = seconds,
			seed = Config.Bot.Seed,
			settings = { stillpoint = "never", difficulty = 1, teamSize = 6, spectate = true },
			booted = boot.booted,
		},
	}
end
