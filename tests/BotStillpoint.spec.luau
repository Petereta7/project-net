--!strict
-- T-082 (human 2:33 AM): bots use Stillpoint. The pick on the bot's own coverage map (StillpointMath.botPick), the
-- cooldown rule (bots always get the real cooldown) and the pick's trip through the latency queue.

local BotBrain = require("../src/shared/BotBrain")
local BotLatency = require("../src/shared/BotLatency")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local StillpointMath = require("../src/shared/StillpointMath")
local TechniqueMath = require("../src/shared/TechniqueMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Cell = StillpointMath.Cell

local function cell(x: number, z: number, covered: boolean): Cell
	return { pos = Vector3.new(x, 0, z), covered = covered, reason = if covered then "receive" else nil }
end

local function defenderAt(x: number, z: number): StillpointMath.Defender
	local pos = Vector3.new(x, 3, z)
	return {
		root = CFrame.lookAt(pos, pos + Vector3.new(-1, 0, 0)),
		block = false,
		receive = true,
		hitboxMult = 1,
	}
end

-- rand() returning the given values in turn.
local function seq(values: { number }): () -> number
	local i = 0
	return function(): number
		i += 1
		return values[math.min(i, #values)]
	end
end

return function(test)
	test("max difficulty picks the open cell with the largest margin", function()
		local cells = {
			cell(10, 0, true),
			cell(10, 2, true),
			cell(12, 0, false), -- 2 from (10, 0)
			cell(20, 0, false), -- 10 from (10, 0) and from the defender at (30, 0)
			cell(40, 10, false), -- sqrt(200) from the defender
			cell(31, 1, false), -- sqrt(2) from the defender
		}
		local pick = StillpointMath.botPick(cells, { defenderAt(30, 0) }, 1, seq({ 0 }), 0.7)
		assert(pick, "pick")
		expect.near(pick.pos.X, 40, 1e-9)
		expect.near(pick.pos.Z, 10, 1e-9)
		expect.equal(pick.covered, false)
		expect.near(pick.margin, math.sqrt(200), 1e-9)
	end)

	test("margin = distance to the nearest covered cell or defender root", function()
		local covered = { cell(10, 0, true) }
		expect.near(StillpointMath.cellMargin(Vector3.new(13, 0, 4), covered, {}), 5, 1e-9)
		expect.near(StillpointMath.cellMargin(Vector3.new(13, 0, 4), covered, { defenderAt(13, 5) }), 1, 1e-9)
		expect.equal(StillpointMath.cellMargin(Vector3.new(13, 0, 4), {}, {}), math.huge)
	end)

	test(
		"max difficulty: ties go to map order; all covered -> the first covered cell; empty -> nil",
		function()
			local tie = StillpointMath.botPick(
				{ cell(0, 5, false), cell(0, -5, false), cell(0, 0, true) },
				{},
				1,
				seq({ 0 }),
				0.7
			)
			assert(tie, "tie pick")
			expect.near(tie.pos.Z, 5, 1e-9)
			local blue = StillpointMath.botPick(
				{ cell(3, 3, true), cell(4, 4, true) },
				{},
				1,
				seq({ 0 }),
				0.7
			)
			assert(blue, "blue pick")
			expect.equal(blue.covered, true)
			expect.near(blue.pos.X, 3, 1e-9)
			expect.equal(blue.margin, 0)
			expect.equal(StillpointMath.botPick({}, {}, 1, seq({ 0 }), 0.7), nil)
		end
	)

	test(
		"lower difficulty: open with redChance, else covered (falls back when one colour is empty)",
		function()
			local cells = { cell(1, 0, false), cell(2, 0, false), cell(3, 0, true), cell(4, 0, true) }
			-- 0.5 < 0.7 -> open; index 0.6 -> 2nd open
			local a = StillpointMath.botPick(cells, {}, 0.5, seq({ 0.5, 0.6 }), 0.7)
			assert(a, "a")
			expect.equal(a.covered, false)
			expect.near(a.pos.X, 2, 1e-9)
			-- 0.9 >= 0.7 -> covered; index 0 -> 1st covered
			local b = StillpointMath.botPick(cells, {}, 0.5, seq({ 0.9, 0 }), 0.7)
			assert(b, "b")
			expect.equal(b.covered, true)
			expect.near(b.pos.X, 3, 1e-9)
			-- wants covered but there is none -> open
			local c = StillpointMath.botPick({ cell(1, 0, false) }, {}, 0, seq({ 0.99, 0.99 }), 0.7)
			assert(c, "c")
			expect.equal(c.covered, false)
			-- wants open but there is none -> covered
			local d = StillpointMath.botPick({ cell(3, 0, true) }, {}, 0, seq({ 0, 0 }), 0.7)
			assert(d, "d")
			expect.equal(d.covered, true)
		end
	)

	test("T-083: on a real coverage map the max-difficulty pick is scored by intercept time", function()
		-- Hitter on side A at the net, a blocker-free side B with two grounded receivers.
		local defs = { defenderAt(16, 10), defenderAt(34, -10) }
		local cells = StillpointMath.coverage(Vector3.new(-3, 14.5, 0), -1, 1, defs, 2)
		expect.truthy(#cells > 50, "map has cells")
		local pick = StillpointMath.botPick(cells, defs, 1, seq({ 0 }), 0.7)
		assert(pick, "pick")
		expect.equal(pick.covered, false)
		expect.equal(pick.byTime, true)
		local runners = StillpointMath.interceptDefenders(defs)
		local best = -math.huge
		local covered = 0
		for _, c in cells do
			if c.covered then
				covered += 1
			else
				local m = StillpointMath.cellTimeMargin(c, runners)
				assert(m, "coverage gives every cell its path")
				-- Same model as the attack cells (BotTeam.pathMargin, sprint after the reaction).
				expect.near(m, BotTeam.pathMargin(c.traj :: any, c.flight :: number, runners), 1e-12)
				best = math.max(best, m)
			end
		end
		expect.truthy(covered > 0, "the receivers cover some cells")
		expect.truthy(
			pick.margin >= best - Tune.get("Bot.StillpointPickTie") - 1e-12,
			"within the tie window"
		)
		expect.truthy(pick.margin <= best + 1e-12, "no better than the best")
	end)

	test(
		"T-083: near-best cells (within StillpointPickTie s) are drawn by seed, not always the same corner",
		function()
			local defs = { defenderAt(40, 0) } -- one defender on the centre line, contact Z 0: mirrored near-best cells
			local cells = StillpointMath.coverage(Vector3.new(-3, 14.5, 0), -1, 1, defs, 2)
			local runners = StillpointMath.interceptDefenders(defs)
			local best = -math.huge
			for _, c in cells do
				if not c.covered then
					best = math.max(best, StillpointMath.cellTimeMargin(c, runners) :: number)
				end
			end
			local tie = Tune.get("Bot.StillpointPickTie")
			local near = {}
			for _, c in cells do
				if not c.covered and (StillpointMath.cellTimeMargin(c, runners) :: number) >= best - tie then
					table.insert(near, c)
				end
			end
			expect.truthy(#near >= 2, `several near-best cells ({#near})`)
			local first = StillpointMath.botPick(cells, defs, 1, seq({ 0 }), 0.7) :: StillpointMath.BotPick
			local last = StillpointMath.botPick(cells, defs, 1, seq({ 0.999 }), 0.7) :: StillpointMath.BotPick
			expect.equal(first.pos, near[1].pos)
			expect.equal(last.pos, near[#near].pos)
			expect.truthy(first.pos ~= last.pos, "different seeds, different cells")
			-- A zero tie window: only cells exactly at the best margin (here the mirrored pair) are candidates.
			Tune.set("Bot.StillpointPickTie", 0)
			local a = StillpointMath.botPick(cells, defs, 1, seq({ 0 }), 0.7) :: StillpointMath.BotPick
			local b = StillpointMath.botPick(cells, defs, 1, seq({ 0.999 }), 0.7) :: StillpointMath.BotPick
			Tune.reset("Bot.StillpointPickTie")
			expect.near(b.margin, best, 1e-12)
			expect.near(a.margin, best, 1e-12)
		end
	)

	test(
		"T-083: intercept runners: sprint after READ_DELAY (= the on-file human reaction, T-116); airborne ones land first",
		function()
			expect.equal(StillpointMath.READ_DELAY, Config.Bot.HumanLimitValues.Reaction)
			local g = BotBrain.gravityParams()
			local pos = Vector3.new(20, 8, 0)
			local air: StillpointMath.Defender = {
				root = CFrame.lookAt(pos, pos - Vector3.xAxis),
				block = true,
				receive = false,
				hitboxMult = 1,
				motion = { vel = Vector3.new(0, 10, 0), g = g.g, w = g.w, c = g.c, floorY = 3 },
			}
			local runners = StillpointMath.interceptDefenders({ defenderAt(10, 0), air })
			expect.equal(runners[1].delay, StillpointMath.READ_DELAY)
			expect.equal(runners[1].speed, Tune.get("Movement.SprintSpeed"))
			local JumpMath = require("../src/shared/JumpMath")
			local land = JumpMath.timeToLand(5, 10, g.g, g.w, g.c)
			expect.truthy(land > 0.1, "it is still in the air")
			expect.near(runners[2].delay, StillpointMath.READ_DELAY + land, 1e-12)
		end
	)

	test("bots always get the real cooldown, even in practice", function()
		local cd, pcd = Config.Techniques.Stillpoint.Cooldown, Config.Techniques.Stillpoint.PracticeCooldown
		expect.equal(TechniqueMath.cooldownForActor(true, true, cd, pcd), cd)
		expect.equal(TechniqueMath.cooldownForActor(true, false, cd, pcd), pcd)
		expect.equal(TechniqueMath.cooldownForActor(false, true, cd, pcd), cd)
		expect.equal(TechniqueMath.cooldownForActor(false, false, cd, pcd), cd)
		expect.equal(cd, 90)
	end)

	test("the pick goes through the latency queue and arrives inside the freeze", function()
		local bot = Config.Bot
		-- T-116: the slower of the two HumanLimits values
		local lat = math.max(bot.VirtualLatency, bot.HumanLimitValues.VirtualLatency)
		expect.truthy(lat > 0, "the guard runs at the on-file latency")
		expect.truthy(
			bot.StillpointThinkMin >= 0.4 - 1e-9 and bot.StillpointThinkMax <= 1.2 + 1e-9,
			"think 0.4..1.2"
		)
		expect.truthy(
			bot.StillpointThinkMax + lat < Config.Techniques.Stillpoint.FreezeTime,
			"the slowest pick still arrives before the freeze times out"
		)
		local q = BotLatency.new()
		local start, think = 100, bot.StillpointThinkMax
		BotLatency.queue(q, start + think, lat, "pick")
		expect.equal(#BotLatency.drain(q, start + think + lat - 1e-6), 0)
		local out = BotLatency.drain(q, start + think + lat)
		expect.equal(#out, 1)
		expect.equal(out[1], "pick")
	end)
end
