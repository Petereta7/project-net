--!strict
-- T-114 part 2, scenario (a) "parity": a bots-only Bots6 session on the live server, recorded by the game's own
-- RecorderService (DebugGate turns recording on in an engine task), returned as MatchLog lines. The comparison with
-- MatchSim on the same seed runs after the task, in Lune (tools/engine_post -> tests/EngineParity), because MatchSim
-- lives in tests/ and needs no server. Settings that make the two comparable: both teams at difficulty 1 (BotDebug
-- difficulty 1; teammates are always 1), Stillpoint never (the sim's stillpointChance 0), the part's seed through
-- BotDebug "seed" before the spawn (the header carries it).
-- args: seed (default Config.Bot.Seed), seconds (live play time, default 60), part (R-107: which of the split tasks this is;
-- tests/EngineCloud runs 4 x 60 s with seeds seed .. seed + 3, each task's deadline 120 s, and tools/engine_post merges
-- them). R-107 trail: a line after boot and spawn, then one every PROGRESS_S of game time (points so far, game time,
-- Heartbeat count, wall), so a task that times out still shows how far it got (if Roblox keeps its log).
-- Everything goes through the NetDebug bridges, so the same module can be dry-run in Studio Play.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Boot = require(script.Parent:WaitForChild("Boot"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local MatchLog = require(Shared:WaitForChild("MatchLog")) :: any
local GameClock = require(Shared:WaitForChild("GameClock")) :: any

local PROGRESS_S = 15 -- game seconds between trail lines
local STALL_S = 20 -- wall seconds without a trail line (game time stalled) -> a line anyway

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
	local seconds = if type(args.seconds) == "number" then math.clamp(args.seconds, 20, 200) else 60
	local part = if type(args.part) == "number" then args.part else nil
	local w0 = os.clock()
	local beats = 0
	local hb = RunService.Heartbeat:Connect(function()
		beats += 1
	end)
	local boot = Boot.services()
	say(
		"booted",
		`{boot.count} services in {string.format("%.1f", os.clock() - w0)} s, part {tostring(part)}`
	)
	local bot = Boot.bridge("BotDebug")
	local rec = Boot.bridge("RecorderDump")

	bot:Invoke("mode", "Off")
	rec:Invoke("clear")
	-- R-107: Config is frozen (deepFreeze), so the part's seed goes through BotDebug "seed" (spawn RNG + header)
	local seed = bot:Invoke("seed", if type(args.seed) == "number" and args.seed >= 1 then args.seed else nil)
	bot:Invoke("stillpoint", "never")
	bot:Invoke("difficulty", 1)
	bot:Invoke("mode", "Bots6", nil, true)
	say("seed", seed)
	local t0 = os.clock()
	local g0 = GameClock.now()
	local nextGame, lastSay = g0 + PROGRESS_S, t0
	while os.clock() - t0 < seconds do
		task.wait(1)
		local g, w = GameClock.now(), os.clock()
		if g >= nextGame or w - lastSay >= STALL_S then
			nextGame = g + PROGRESS_S
			lastSay = w
			local s = bot:Invoke("stats")
			say(
				"progress",
				string.format(
					"game %.0f s, wall %.0f s, points %d (score %s-%s), heartbeats %d",
					g - g0,
					w - w0,
					(tonumber(s.scoreA) or 0) + (tonumber(s.scoreB) or 0),
					tostring(s.scoreA),
					tostring(s.scoreB),
					beats
				)
			)
		end
	end
	hb:Disconnect()
	local statsRaw = bot:Invoke("stats")
	bot:Invoke("mode", "Off")
	bot:Invoke("difficulty", nil)
	bot:Invoke("stillpoint", "auto")
	bot:Invoke("seed", nil)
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
			tostring(seed),
			if hasHeader then "" else ", NO HEADER (recording off?)"
		),
		data = {
			lines = lines,
			stats = stats,
			seconds = seconds,
			seed = seed,
			part = part,
			heartbeats = beats,
			settings = { stillpoint = "never", difficulty = 1, teamSize = 6, spectate = true },
			booted = boot.booted,
		},
	}
end
