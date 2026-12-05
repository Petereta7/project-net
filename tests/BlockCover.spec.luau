--!strict
-- R-108: the attacking team covers its own block rebound. A drill (MatchSim.drill) starts from team A's spike and team
-- B's block touch that sends the ball back onto A's side; A's other bots stand in their cover spots
-- (BotTeam.coverSpots around the hitter's take-off) and the hitter is out of play (in the game it is still in the
-- air). Rows:
--   * soft rebounds landing 3 / 4.5 / 6 studs inside A's court ~0.25 s after the block, at z -6 / 0 / 6, and the
--     stuffed one (block contact 14.7 high, 70 studs/s back, landing ~18 inside 0.27 s later, as in the R-106 logs):
--     a covering A bot plays it (an accepted A touch), or the audit says it was unreachable with a reason;
--   * three R-106 log cases (seeds 8500 / 8506 / 8509: every grounded A bot where it stood, 18 - 180 ms of audit
--     slack) are played by a cover's dive;
--   * mutation: BotBrain.windowDive stubbed out (the old single diveTask dive) -> the log cases are left unassigned again.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local MatchLog = require("../src/shared/MatchLog")
local MatchSim = require("./MatchSim")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local V = Vector3.new

-- Plays one rebound; returns "played" (an accepted touch by A after the block), "unreachable" (the audit's miss says
-- so, with its reason) or the miss reason ("not_assigned", ...).
local function play(
	place: { [number]: Vector3 },
	blockContact: Vector3,
	blockV0: Vector3,
	fps: number?,
	hitter: number?,
	blocker: number?
): (string, string)
	local sim = MatchSim.new({ fps = fps or 60, teamSize = 6, seed = 108, record = true, crn = true })
	local lead: { MatchSim.DrillLead } = {
		{
			bot = hitter or 2,
			kind = "Spike",
			rule = "Spike",
			contact = V(-1.2, blockContact.Y, blockContact.Z),
			v0 = V(70, -30, 0),
			feel = "Spike",
		},
		{
			bot = blocker or 101,
			kind = "Block",
			rule = "Block",
			contact = blockContact,
			v0 = blockV0,
			feel = "Block",
		},
	}
	MatchSim.drill(sim, {
		key = 108,
		serving = "B",
		place = place,
		lead = lead,
		stop = function(s)
			return s.rally.possession == "A" and s.rally.touches >= 1
		end,
	})
	local result, detail = "none", ""
	for _, line in sim.events do
		local e = MatchLog.decode(line) :: any
		if e.ev == "touch" and e.accepted and e.team == "A" and e.frame > 0 then
			return "played", e.kind
		elseif e.ev == "miss" and e.team == "A" then
			result = if e.reachable then e.reason else "unreachable"
			detail = `{e.reason} slack {string.format("%.3f", e.slack)} bot {e.bot}`
		end
	end
	return result, detail
end

-- A's bots in the cover cup around the hitter's take-off at z; the hitter (2) out of play; B's blocker at the net.
local function coverPlace(z: number): { [number]: Vector3 }
	local hp = V(-2, BotBrain.STANDING_Y, z)
	local spots = BotTeam.coverSpots(-1, hp)
	local place: { [number]: Vector3 } =
		{ [2] = V(-50, BotBrain.STANDING_Y, 25), [101] = V(1.5, BotBrain.STANDING_Y, z) }
	local i = 0
	for _, id in { 1, 3, 4, 5, 6 } do
		i += 1
		place[id] = spots[i] or V(-30, BotBrain.STANDING_Y, 0)
	end
	return place
end

local function softV0(contact: Vector3, inside: number, flight: number): Vector3
	local g, k = BallSim.feelFor("Block")
	return BallSim.solveLaunch(contact, V(-inside, BallSim.floorContactY(), contact.Z), flight, g, k)
end

local STUFF_V0 = V(-71.28, -41.15, 0)

-- R-106 log cases (tools/read_error, arm on, seeds 8500-8509 on ffad608): A's bots at the block frame (the airborne
-- hitter out of play, the blocker on the floor at the net), the block touch's contact and launch, and the audit slack.
type LogCase = {
	name: string,
	hitter: number,
	blocker: number,
	place: { [number]: Vector3 },
	contact: Vector3,
	v0: Vector3,
}
local OUT = V(-50, 3, 25)
local LOG_CASES: { LogCase } = {
	{
		name = "8500 f4967 (slack 0.018)",
		hitter = 2,
		blocker = 101,
		place = {
			[1] = V(-12.49, 3, -11.81),
			[2] = OUT,
			[3] = V(-32.45, 3, -28.2),
			[4] = V(-38.42, 3, -7.40),
			[5] = V(-12.86, 3, -14.08),
			[6] = V(-9.36, 3, -15.46),
			[101] = V(1.5, 3, -25.2),
		},
		contact = V(-0.447, 14.71, -24.978),
		v0 = V(-71.28, -41.15, 0),
	},
	{
		name = "8506 f8026 (slack 0.120)",
		hitter = 2,
		blocker = 103,
		place = {
			[1] = V(-13.50, 3, -9.14),
			[2] = OUT,
			[3] = V(-10.55, 3, -10.11),
			[4] = V(-24.88, 3, -11.74),
			[5] = V(-15.05, 3, -17.55),
			[6] = V(-39.57, 3, -5.52),
			[103] = V(1.5, 3, -23.32),
		},
		contact = V(-0.448, 12.202, -25.297),
		v0 = V(-60.020, -34.652, 0),
	},
	{
		name = "8509 f9029 (slack 0.180)",
		hitter = 4,
		blocker = 101,
		place = {
			[1] = V(-8.50, 3, 15.06),
			[2] = V(-15.90, 3, 8.12),
			[3] = V(-32.00, 3, 9.68),
			[4] = OUT,
			[5] = V(-25.94, 3, 1.58),
			[6] = V(-15.30, 3, 4.47),
			[101] = V(1.5, 3, 25.28),
		},
		contact = V(-0.448, 12.052, 20.950),
		v0 = V(-57.059, -32.943, 0),
	},
}

local function playLog(c: LogCase): (string, string)
	return play(c.place, c.contact, c.v0, 60, c.hitter, c.blocker)
end

local function okResult(r: string): boolean
	return r == "played" or r == "unreachable"
end

return function(test)
	test(
		"R-108: soft block rebounds 3 / 4.5 / 6 studs inside, z -6 / 0 / 6: covered (or unreachable)",
		function()
			for _, z in { -6, 0, 6 } do
				for _, inside in { 3, 4.5, 6 } do
					local c = V(-0.45, 11.5, z)
					local r, d = play(coverPlace(z), c, softV0(c, inside, 0.25))
					expect.truthy(okResult(r), `z {z} inside {inside}: {r} ({d})`)
				end
			end
		end
	)

	test(
		"R-108: the stuffed rebound (70 studs/s, ~0.27 s) at z -6 / 0 / 6 is played by a cover, 30 / 60 / 144 fps",
		function()
			for _, fps in { 30, 60, 144 } do
				for _, z in { -6, 0, 6 } do
					local r, d = play(coverPlace(z), V(-0.447, 14.71, z), STUFF_V0, fps)
					expect.equal(r, "played", `fps {fps} z {z}: {d}`)
				end
			end
		end
	)

	test(
		"R-108: the R-106 log cases (every grounded bot where it stood) are played by a cover's dive",
		function()
			for _, c in LOG_CASES do
				local r, d = playLog(c)
				expect.equal(r, "played", `{c.name}: {d}`)
				expect.equal(d, "Dive", `{c.name}: the cover dives (no run makes it)`)
			end
		end
	)

	test("R-108 mutation: without the window dive the log cases are left unassigned again", function()
		local real = BotBrain.windowDive
		BotBrain.windowDive = function(): BotBrain.Task?
			return nil
		end
		-- A-187 (Bot.DiveSearch 1, the default): the dive search plays these balls without windowDive, so the
		-- mutation reads the flag-0 path, where windowDive is the only dive that makes them.
		local ok, err = pcall(function()
			Tune.withOverrides({ ["Bot.DiveSearch"] = 0 }, function()
				for _, c in LOG_CASES do
					local r, d = playLog(c)
					expect.equal(r, "not_assigned", `{c.name}: {d}`)
				end
			end)
		end)
		BotBrain.windowDive = real
		assert(ok, err)
	end)

	test(
		"R-108: Bot.BlockCoverWindow 0 (the old hash) = no window dive: the log cases are unassigned",
		function()
			expect.equal(Tune.get("Bot.BlockCoverWindow"), 1, "on by default")
			local ok, err = pcall(function()
				-- A-187: at the old hash's dive path (DiveSearch 0); the search plays them with no window dive at all
				Tune.withOverrides({ ["Bot.BlockCoverWindow"] = 0, ["Bot.DiveSearch"] = 0 }, function()
					for _, c in LOG_CASES do
						local r, d = playLog(c)
						expect.equal(r, "not_assigned", `{c.name}: {d}`)
					end
				end)
			end)
			assert(ok, err)
		end
	)
end
