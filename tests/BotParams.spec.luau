--!strict
-- BotParams (T-108 part 1): the tunable bot list, range refusal, unit-box encoding, the exact encode string.

local BotParams = require("./BotParams")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

return function(test)
	test("the list = TuneList's Bots group minus the non-skill numbers; defaults = Config", function()
		local seen: { [string]: boolean } = {}
		for _, p in BotParams.list() do
			seen[p.path] = true
			expect.equal(p.default, TuneList.defaultOf(p.path), p.path)
			expect.truthy(p.min <= p.default and p.default <= p.max, `{p.path} default outside its range`)
		end
		for _, e in TuneList.Entries do
			if e.group == "Bots" then
				local excluded = e.path == "Bot.VirtualLatency"
					or e.path == "Bot.Difficulty"
					or e.path == "Bot.PracticeDifficulty"
					or e.path == "Bot.AirAccel"
					or e.path == "Bot.AirInputDelay"
					or e.path == "Bot.ServeDelay"
					-- T-116: the human-like limits and their switch
					or e.path == "Bot.HumanLimits"
					or e.path == "Bot.Reaction"
					or e.path == "Bot.ServeAimErrorMin"
					or e.path == "Bot.GlideNoise"
				expect.equal(seen[e.path] == true, not excluded, e.path)
			else
				expect.equal(seen[e.path], nil, `{e.path} is not a Bots entry`)
			end
		end
		expect.truthy(BotParams.isParam("Bot.ReadTemperature"))
		expect.truthy(not BotParams.isParam("Bot.VirtualLatency"))
		expect.truthy(not BotParams.isParam(5))
	end)

	test("switches are discrete; timings are not", function()
		for _, path in
			{ "Bot.ReadMatch", "Bot.PartialBlock", "Bot.RunAttack", "Bot.ReadRun", "Bot.ReadRunGate" }
		do
			expect.truthy((BotParams.param(path) :: BotParams.Param).discrete, path)
		end
		expect.truthy(not (BotParams.param("Bot.ReadTemperature") :: BotParams.Param).discrete)
	end)

	test("validate accepts the defaults and in-range sets", function()
		expect.equal(BotParams.validate(BotParams.defaults()), true)
		expect.equal(BotParams.validate({}), true)
		expect.equal(BotParams.validate({ ["Bot.ReadTemperature"] = 0.5, ["Bot.PartialBlock"] = 2 }), true)
	end)

	test(
		"validate refuses out of range, unknown, non-finite, fractional switches, pairs out of order",
		function()
			local function refused(set: any, why: string)
				local ok, reason = BotParams.validate(set)
				expect.equal(ok, false, why)
				expect.truthy(type(reason) == "string", why)
			end
			refused({ ["Bot.ReadTemperature"] = 0.51 }, "above max")
			refused({ ["Bot.ReadTemperature"] = -0.01 }, "below min")
			refused({ ["Bot.VirtualLatency"] = 0 }, "excluded path")
			refused({ ["Spike.MaxSpeed"] = 140 }, "not a bot path")
			refused({ ["Bot.ReadTemperature"] = 0 / 0 }, "NaN")
			refused({ ["Bot.ReadTemperature"] = math.huge }, "inf")
			refused({ ["Bot.ReadTemperature"] = "0.1" }, "string")
			refused({ ["Bot.PartialBlock"] = 1.5 }, "fractional switch")
			refused({ ["Bot.StillpointThinkMin"] = 1.2, ["Bot.StillpointThinkMax"] = 1.0 }, "think min > max")
			refused("nope", "not a table")
		end
	)

	test("toUnit / fromUnit round-trip; fromUnit clamps, rounds switches, keeps pairs ordered", function()
		local paths = { "Bot.ReadTemperature", "Bot.BlockReaimEvery", "Bot.PartialBlock" }
		local u = BotParams.toUnit(BotParams.defaults(), paths)
		local back = BotParams.fromUnit(u, paths)
		for _, path in paths do
			expect.near(back[path], (BotParams.param(path) :: BotParams.Param).default, 1e-12, path)
		end
		local clamped = BotParams.fromUnit({ 1.7, -0.4, 0.3 }, paths)
		expect.equal(clamped["Bot.ReadTemperature"], 0.5)
		expect.equal(clamped["Bot.BlockReaimEvery"], 0)
		expect.equal(clamped["Bot.PartialBlock"], 1) -- 0.3 x 2 = 0.6 -> 1
		expect.equal(BotParams.validate(clamped), true)
		local pair = { "Bot.StillpointThinkMin", "Bot.StillpointThinkMax" }
		local fixed = BotParams.fromUnit({ 1, 0 }, pair)
		expect.equal(BotParams.validate(fixed), true)
		expect.truthy(fixed["Bot.StillpointThinkMin"] <= fixed["Bot.StillpointThinkMax"])
	end)

	test("encode is sorted and exact", function()
		local s = BotParams.encode({ ["Bot.ReadNoise"] = 0.1, ["Bot.AimCommit"] = 1 / 3 })
		expect.equal(s, "Bot.AimCommit=0.33333333333333331;Bot.ReadNoise=0.10000000000000001")
		expect.equal(tonumber(string.match(s, "AimCommit=([^;]+)")), 1 / 3)
	end)
end
