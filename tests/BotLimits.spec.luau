--!strict
-- T-116 perfect bots: the human-like limits are off by default and kept on file (Config.Bot.HumanLimitValues);
-- shared/BotLimits is their one reader; Bot.HumanLimits 1 restores the old values. The player side is untouched.

local fs = require("@lune/fs")
local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local BotLatency = require("../src/shared/BotLatency")
local BotLimits = require("../src/shared/BotLimits")
local BotServe = require("../src/shared/BotServe")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local BotParams = require("./BotParams")
local VisibleStateGuard = require("./VisibleStateGuard")
local expect = require("./expect")

local ON = { ["Bot.HumanLimits"] = 1 }
local OLD = {
	Reaction = 0.12,
	VirtualLatency = 0.06,
	ServeAimErrorMin = 0.5,
	GlideNoise = 0.5,
	PracticeDifficulty = 0.6,
}
local PERFECT =
	{ Reaction = 0, VirtualLatency = 0, ServeAimErrorMin = 0, GlideNoise = 0, PracticeDifficulty = 1 }

-- The player-side timing keys (input buffers, frame windows, RootReport / rewind tolerances) as they were before T-116.
local PLAYER_KEYS: { [string]: number } = {
	["Dive.HitWindowAfter"] = 0.2,
	["Dive.PlayerExtraWindow"] = 0.1, -- T-133 (players only)
	["Dive.LandBuffer"] = 0.1,
	["Dive.VaultWindow"] = 0.15,
	["Net.AirborneHeightMargin"] = 0.5,
	["Net.HeatMapCell"] = 10,
	["Net.HeatMapRequestInterval"] = 0.5,
	["Net.HeatMapTeamPoll"] = 0.25,
	["Net.HistorySeconds"] = 1,
	["Net.HitSweepTime"] = 1 / 60,
	["Net.LateGraceStep"] = 1 / 240, -- T-133
	["Net.HitTolerance"] = 1,
	["Net.LandingGrace"] = 0.15,
	["Net.MaxRewind"] = 0.25,
	["Net.MaxRootStep"] = 6,
	["Net.OwnRetouchGuard"] = 0.15,
	["Net.RootReportFutureSlack"] = 0.05,
	["Net.RootReportMaxFails"] = 6,
	["Net.PlacementGrace"] = 0.6, -- R-175
	["Net.RootReportRate"] = 60,
	["Net.RootReportRateMargin"] = 1.25,
	["Net.RootReportSlack"] = 0.5,
	["Net.RootReportSpeedMargin"] = 1.25,
	["Net.RootTrustDistance"] = 14,
	["Net.UnreliableMaxBytes"] = 900,
	["Receive.BufferTime"] = 0.5,
	["Receive.LateGrace"] = 0.08, -- T-133 (players only)
	["Serve.BufferTime"] = 0.1,
	["Serve.TossLandBuffer"] = 0.12,
	["Set.BufferTime"] = 0.1,
	["Spike.BufferTime"] = 0.1,
}

local function configAt(path: string): any
	local node: any = Config
	for part in string.gmatch(path, "[^%.]+") do
		node = node[part]
	end
	return node
end

-- Every src file plus the sim (tests/MatchSim reads the latency like the server).
local function sources(): { { path: string, text: string } }
	local out = {}
	local function walk(dir: string)
		for _, name in fs.readDir(dir) do
			local p = `{dir}/{name}`
			if fs.isDir(p) then
				walk(p)
			elseif string.match(name, "%.luau$") then
				table.insert(out, { path = p, text = fs.readFile(p) })
			end
		end
	end
	walk("src")
	table.insert(out, { path = "tests/MatchSim.luau", text = fs.readFile("tests/MatchSim.luau") })
	return out
end

return function(test)
	test = require("./BallTime1")(test, {
		"T-116: the visible-state guard (both scenes) still passes with the limits on",
	})
	-- T-155: bot scenes / seeds found on the pre-T-155 ball, kept on it until B re-finds them (tests/OldBall)
	test = require("./OldBall")(test, {
		{ "T-116: the visible-state guard (both scenes) still passes with the limits on", 1 },
	})
	test(
		"T-116: the switch is off by default; the old values are on file, the live defaults are perfect",
		function()
			expect.equal(Config.Bot.HumanLimits, 0)
			expect.equal(BotLimits.on(), false)
			for _, name in BotLimits.NAMES do
				expect.equal((Config.Bot.HumanLimitValues :: any)[name], OLD[name], `on file: {name}`)
				expect.equal((Config.Bot :: any)[name], PERFECT[name], `live default: {name}`)
				expect.equal(BotLimits.get(name), PERFECT[name], `off: {name}`)
			end
			expect.truthy(not pcall(BotLimits.get, "Difficulty"), "an unknown limit errors")
		end
	)

	test("T-116: HumanLimits 1 reads every limit from the file, whatever its live TUNE says", function()
		Tune.withOverrides({
			["Bot.HumanLimits"] = 1,
			["Bot.VirtualLatency"] = 0.2,
			["Bot.Reaction"] = 0.3,
			["Bot.GlideNoise"] = 2,
		}, function()
			expect.equal(BotLimits.on(), true)
			for _, name in BotLimits.NAMES do
				expect.equal(BotLimits.get(name), OLD[name], `on: {name}`)
			end
		end)
		-- off: the live TUNE moves a limit (the engine scenarios inject Bot.VirtualLatency this way)
		Tune.withOverrides({ ["Bot.VirtualLatency"] = 0.1 }, function()
			expect.equal(BotLimits.get("VirtualLatency"), 0.1)
		end)
	end)

	test(
		"T-116: TuneList has the switch + Bot.Reaction in Bots; BotParams never tunes a limit or the switch",
		function()
			local function entry(path: string): TuneList.Entry?
				for _, e in TuneList.Entries do
					if e.path == path then
						return e
					end
				end
				return nil
			end
			local sw = entry("Bot.HumanLimits") :: TuneList.Entry
			expect.truthy(
				sw and sw.group == "Bots" and sw.min == 0 and sw.max == 1 and sw.step == 1,
				"the switch entry"
			)
			local r = entry("Bot.Reaction") :: TuneList.Entry
			expect.truthy(r and r.group == "Bots" and r.min == 0, "Bot.Reaction entry")
			expect.truthy(not BotParams.isParam("Bot.HumanLimits"), "the switch")
			for _, name in BotLimits.NAMES do
				expect.truthy(entry(`Bot.{name}`) ~= nil, `{name} is a live TUNE`)
				expect.truthy(not BotParams.isParam(`Bot.{name}`), `{name} is a limit, not a brain skill`)
			end
		end
	)

	test(
		"T-116 reaction: 0 off (a bot moves from the frame it plans on), the old 0.12 on; difficulty adds as before",
		function()
			expect.equal(BotBrain.reaction(1), 0)
			expect.near(BotBrain.reaction(0), Config.Bot.ExtraReaction, 1e-12)
			local pos, goal = Vector3.new(10, BotBrain.STANDING_Y, 0), Vector3.new(30, BotBrain.STANDING_Y, 0)
			local travel = BotBrain.motion.travel(20, 100)
			local now = 5
			-- off: the goal is reachable by now + travel exactly, never before
			expect.truthy(
				BotBrain.motion.reaches(pos, goal, 100, BotLimits.reaction(), now, now + travel + 1e-9)
			)
			expect.truthy(
				not BotBrain.motion.reaches(pos, goal, 100, BotLimits.reaction(), now, now + travel - 1e-6)
			)
			Tune.withOverrides(ON, function()
				expect.equal(BotBrain.reaction(1), 0.12)
				expect.near(BotBrain.reaction(0), 0.12 + Config.Bot.ExtraReaction, 1e-12)
				expect.truthy(
					not BotBrain.motion.reaches(pos, goal, 100, BotLimits.reaction(), now, now + travel + 0.1)
				)
				expect.truthy(
					BotBrain.motion.reaches(
						pos,
						goal,
						100,
						BotLimits.reaction(),
						now,
						now + travel + 0.12 + 1e-9
					)
				)
			end)
			-- the block re-read reaches the feet a reaction + latency later
			expect.equal(BotBrain.reaimDelay(1), 0)
			Tune.withOverrides(ON, function()
				expect.near(BotBrain.reaimDelay(1), 0.18, 1e-12)
			end)
		end
	)

	test("T-116 latency: 0 off = the request goes out at the decision time; on = 0.06 later", function()
		local q = BotLatency.new()
		expect.equal(BotLatency.queue(q, 3.25, BotLimits.get("VirtualLatency"), "touch"), 3.25)
		expect.equal(#BotLatency.drain(q, 3.25), 1, "drained on the decision frame itself")
		Tune.withOverrides(ON, function()
			local q2 = BotLatency.new()
			expect.near(BotLatency.queue(q2, 3.25, BotLimits.get("VirtualLatency"), "touch"), 3.31, 1e-12)
			expect.equal(#BotLatency.drain(q2, 3.3), 0)
		end)
	end)

	test(
		"T-116 serve: 0 yaw / pitch aim error at difficulty 1 off; up to 0.5 deg on; difficulty still adds",
		function()
			local aim = Vector3.new(-40, 18, 6)
			local function spread(level: number): number
				local worst = 0
				for i = 1, 200 do
					local k = 0
					local u = function(): number
						k += 1
						return ((i * 7919 + k * 104729) % 1000) / 1000
					end
					local out = BotServe.withError(u, aim, level)
					local dyaw = math.abs(math.deg(math.atan2(out.Z, out.X) - math.atan2(aim.Z, aim.X)))
					local dpitch = math.abs(TouchMath.pitchDegrees(out) - TouchMath.pitchDegrees(aim))
					worst = math.max(worst, dyaw, dpitch)
					expect.near(out.Magnitude, aim.Magnitude, 1e-4)
				end
				return worst
			end
			expect.truthy(spread(1) < 1e-4, `off, level 1: {spread(1)} deg`)
			expect.truthy(spread(0.5) > 0.3, "difficulty below 1 still adds its own error")
			Tune.withOverrides(ON, function()
				local s = spread(1)
				expect.truthy(s > 0.3 and s <= 0.5 + 1e-4, `on, level 1: {s} deg`)
			end)
		end
	)

	test("T-116 glide: 0 in-air read error at difficulty 1 off; +-0.5 on", function()
		local worstOff, worstOn = 0, 0
		for id = 1, 12 do
			for k = 0, 40 do
				local g = 10 + k * 0.05
				worstOff = math.max(worstOff, math.abs(BotDriver.glideNoise(id, g, 1)))
				Tune.withOverrides(ON, function()
					worstOn = math.max(worstOn, math.abs(BotDriver.glideNoise(id, g, 1)))
				end)
			end
		end
		expect.equal(worstOff, 0)
		expect.truthy(worstOn > 0.3 and worstOn <= 0.5, `on: {worstOn}`)
	end)

	test(
		"T-116 practice: opponents at 1 off, the old 0.6 on (BotService levelOf reads it through BotLimits)",
		function()
			expect.equal(BotLimits.get("PracticeDifficulty"), 1)
			Tune.withOverrides(ON, function()
				expect.equal(BotLimits.get("PracticeDifficulty"), 0.6)
			end)
			local src = fs.readFile("src/server/Services/BotService.luau")
			local _, n = string.gsub(src, 'BotLimits%.get%("PracticeDifficulty"%)', "")
			expect.equal(n, 2, "levelOf + the BotDebug difficulty reply")
		end
	)

	test(
		"T-116: each limit has one reader (no Tune.get of a limit, no REACTION constant outside BotLimits)",
		function()
			for _, f in sources() do
				if f.path == "src/shared/BotLimits.luau" then
					continue
				end
				for _, name in BotLimits.NAMES do
					expect.truthy(
						not string.find(f.text, `Tune.get("Bot.{name}")`, 1, true),
						`{f.path} reads Bot.{name} past BotLimits`
					)
					expect.truthy(
						not string.find(f.text, `Config.Bot.{name}`, 1, true),
						`{f.path} reads Config.Bot.{name} past BotLimits`
					)
					expect.truthy(
						not string.find(f.text, `HumanLimitValues.{name}`, 1, true),
						`{f.path} reads the on-file {name} past BotLimits`
					)
				end
				expect.truthy(
					not string.find(f.text, "REACTION", 1, true),
					`{f.path} still has a REACTION constant`
				)
			end
		end
	)

	test(
		"T-116: every reader site goes through BotLimits (a site that reads a constant drops its count)",
		function()
			local want: { [string]: { [string]: number } } = {
				["src/server/Services/BotService.luau"] = {
					['BotLimits.get("VirtualLatency")'] = 2, -- send + sendReal (the latency queue)
					['BotLimits.get("PracticeDifficulty")'] = 2, -- levelOf + the session's difficulty
				},
				["src/shared/BotBrain.luau"] = {
					['BotLimits.get("VirtualLatency")'] = 2, -- reaimDelay + the R-065 owner window
					["BotLimits.reaction()"] = 14, -- + BotBrain.calledPlan (T-096 part 3 setter-call rule) + apeChoice's window start (T-147)
				},
				["src/shared/BotDriver.luau"] = { ['BotLimits.get("GlideNoise")'] = 1 },
				["src/shared/BotServe.luau"] = { ['BotLimits.get("ServeAimErrorMin")'] = 1 },
				["tests/MatchSim.luau"] = { ['BotLimits.get("VirtualLatency")'] = 2 }, -- spike path + the R-065 window
			}
			for path, sites in want do
				local text = fs.readFile(path)
				for needle, n in sites do
					local count, from = 0, 1
					while true do
						local i = string.find(text, needle, from, true)
						if not i then
							break
						end
						count += 1
						from = i + #needle
					end
					expect.equal(count, n, `{path}: {needle}`)
				end
			end
		end
	)

	test(
		"T-116: the player side is untouched (input buffers, frame windows, RootReport / rewind tolerances)",
		function()
			for path, value in PLAYER_KEYS do
				expect.near(configAt(path), value, 1e-12, path)
			end
			-- every Net number is listed, so a new one is looked at here
			for k, v in Config.Net do
				if type(v) == "number" then
					expect.truthy(PLAYER_KEYS[`Net.{k}`] ~= nil, `Net.{k} is listed`)
				end
			end
		end
	)

	test("T-116: the visible-state guard (both scenes) still passes with the limits on", function()
		Tune.withOverrides(ON, function()
			expect.equal(VisibleStateGuard.check(), nil)
		end)
	end)
end
