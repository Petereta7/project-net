--!strict
-- T-082: BotBrain (src/shared) jump timing tables against JumpMath (the launch players use). The attack-plan /
-- spike-hand table lives in MatchSim.spec.

local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local JumpMath = require("../src/shared/JumpMath")
local Stamina = require("../src/shared/Stamina")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local G, W, CUT = BotBrain.G, BotBrain.window(), BotBrain.cut()

return function(test)
	test(
		"launch speed grows with charge and running, from JumpMath.heightFor at the press speed (T-253 B)",
		function()
			for _, running in { false, true } do
				local W, CUT = BotBrain.window(running), BotBrain.cut(running) -- T-241: the kind's own float
				local prev = -1
				for _, charge in { 0, 0.25, 0.5, 0.75, 1 } do
					local vy = BotBrain.launchVy(charge, running)
					local v = if running then Config.Movement.SprintSpeed else 0
					local h =
						JumpMath.launchHeight(JumpMath.heightFor(charge, v, Config.Jump :: any), G, W, CUT)
					expect.near(vy, math.sqrt(2 * G * h), 1e-9, "launchVy = sqrt(2 g h)")
					expect.truthy(vy >= prev, `charge {charge} running {running} monotonic`)
					prev = vy
				end
			end
		end
	)

	test(
		"T-253 B: a bot's jump costs 9 + its charge bonus; short -> stamina 0 and the bonus capped at 1",
		function()
			local st = Config.Stamina
			expect.near(BotBrain.jumpCost(0), st.JumpBaseCost, 1e-9, "a tap: 9")
			expect.near(
				BotBrain.jumpCost(0.5),
				st.JumpBaseCost + 0.5 * Config.Jump.MeterBonus,
				1e-9,
				"half: 12.333"
			)
			expect.near(BotBrain.jumpCost(0.825), st.JumpBaseCost + 6, 1e-9, "the full zone: 15")
			expect.near(BotBrain.jumpCost(1), 15, 1e-9, "full: 15")
			expect.near(BotBrain.jumpSetCost(1), 15 + st.SetCost, 1e-9, "jump set full")
			-- payJump: the server's rule on a sim stamina state
			local s = Stamina.new(0)
			s.value = 100
			expect.near(BotBrain.payJump(s, 1, 1, 1), 1, 1e-9, "paid in full: flies full")
			expect.near(s.value, 85, 1e-9, "100 - 15")
			s.value = 10
			local c = BotBrain.payJump(s, 1, 2, 1)
			expect.near(s.value, 0, 1e-9, "short: stamina -> 0")
			expect.near(
				c,
				st.JumpShortBonusCap / Config.Jump.MeterBonus,
				1e-9,
				"short: the bonus capped at 1 (charge 0.15)"
			)
			s.value = 30
			expect.near(BotBrain.payJump(s, 1, 3, Config.Zone.StaminaCostMultiplier), 1, 1e-9, "Zone x")
			expect.near(s.value, 30 - 15 * Config.Zone.StaminaCostMultiplier, 1e-9, "Zone cost")
			expect.near(BotBrain.chargeForBonus(0.4, 99), 0.4, 1e-12, "whole bonus paid: the charge kept")
		end
	)

	test("apexTime is the top of JumpMath.riseAfter, and airTime matches JumpMath.timeToLand", function()
		for _, running in { false, true } do
			local W, CUT = BotBrain.window(running), BotBrain.cut(running) -- T-241: the kind's own float
			for _, charge in { 0, 0.5, 1 } do
				local vy = BotBrain.launchVy(charge, running)
				local ta = BotBrain.apexTime(vy, running)
				local top = JumpMath.riseAfter(vy, ta, G, W, CUT)
				expect.near(BotBrain.rise(vy, ta, running), top, 1e-9)
				for _, d in { 0.01, 0.03, 0.08 } do
					expect.truthy(JumpMath.riseAfter(vy, ta - d, G, W, CUT) < top + 1e-9, `before apex {d}`)
					expect.truthy(JumpMath.riseAfter(vy, ta + d, G, W, CUT) < top + 1e-9, `after apex {d}`)
				end
				local air = BotBrain.airTime(vy, running)
				expect.near(air, JumpMath.timeToLand(0, vy, G, W, CUT), 1e-9)
				expect.truthy(air > ta, "lands after the apex")
				expect.near(JumpMath.riseAfter(vy, air, G, W, CUT), 0, 0.05, "back on the floor at airTime")
			end
		end
	end)

	test(
		"T-241 / T-253 B: bots' full jumps hang as the human's: standing 1.000 s, running = the player's sprint press (bonus 1.627: between the 1.000 / 1.100 knots); mutant: the standing cut",
		function()
			local stand = BotBrain.airTime(BotBrain.launchVy(1, false), false)
			local run = BotBrain.airTime(BotBrain.launchVy(1, true), true)
			expect.near(stand, 1.000, 0.005, "standing full")
			-- T-253 B: the player's own rule at a sprint press (CharacterController: heightFor + floatForBonus)
			local j = Config.Jump
			local sprint = Config.Movement.SprintSpeed
			local bonus = sprint / j.RunBonusDivisor
			local w, c = JumpMath.floatForBonus(
				bonus,
				j.FloatTime,
				G,
				j.FloatGravityCut,
				j.RunFloatGravityCut,
				j.RunMaxHeight - j.MaxHeight
			)
			local apex = JumpMath.heightFor(1, sprint, j :: any)
			local playerAir = JumpMath.airTime(apex, G, w, c)
			expect.near(apex, 13 + bonus, 1e-9, "running full apex 14.627 at sprint 24.4 (was 14.8)")
			expect.near(run, playerAir, 1e-6, "running full hang = the player's at a sprint press")
			expect.truthy(run > 1.000 + 0.005 and run < 1.100 - 0.005, `between the knots: {run}`)
			local vyR = BotBrain.launchVy(1, true)
			expect.near(BotBrain.rise(vyR, BotBrain.apexTime(vyR, true), true), apex, 0.05, "running apex")
			expect.near(BotBrain.cut(true), c, 1e-12, "running cut (interpolated by the bonus)")
			expect.near(BotBrain.cut(), Config.Jump.FloatGravityCut, 0, "standing cut (nil)")
			-- mutant: a running jump read on the standing float (the jump kind dropped) misses both its apex and its hang
			local wrongAir = BotBrain.airTime(vyR)
			expect.truthy(
				math.abs(wrongAir - playerAir) > 0.005,
				`running on the standing float would pass: {wrongAir}`
			)
			expect.truthy(
				math.abs(BotBrain.rise(vyR, BotBrain.apexTime(vyR)) - apex) > 0.05,
				"running apex on the standing float would pass"
			)
		end
	)

	test("frame noise stays within -3..+3 whole frames and the RNG is reproducible", function()
		local a, b = BotBrain.rng(82), BotBrain.rng(82)
		for _ = 1, 500 do
			local n = BotBrain.frameNoise(a)
			expect.truthy(n >= -3 and n <= 3 and n == math.floor(n), `noise {n}`)
			expect.equal(BotBrain.frameNoise(b), n)
		end
	end)

	test(
		"set direction: the shortest set never crosses the net (Studio: Bot1 at x 7.6 set to x -0.5)",
		function()
			local short = Tune.get("Set.ShortDistance")
			local rows = {
				-- p, target, side
				{ Vector3.new(7.56, 6.2, 0), Vector3.new(4, 3, -9.29), 1 },
				{ Vector3.new(-7.56, 6.2, 0), Vector3.new(-4, 3, 9), -1 },
				{ Vector3.new(3, 6, 2), Vector3.new(2, 3, 2), 1 }, -- straight at the net, no Z: still turns along it
				{ Vector3.new(1, 6, -5), Vector3.new(0.5, 3, -5), 1 }, -- setter right at the net: runs along it
			}
			for i, r in rows do
				local p, target, side = r[1], r[2], r[3]
				local dir = BotBrain.setDirection(p, target, side)
				expect.near(dir.Magnitude, 1, 1e-6, `row {i} unit`)
				expect.near(dir.Y, 0, 1e-9)
				local d = math.max((Vector3.new(target.X - p.X, 0, target.Z - p.Z)).Magnitude, short)
				expect.truthy(
					(p.X + dir.X * d) * side >= 2 - 1e-6 or p.X * side < 2,
					`row {i} lands on our side`
				)
				expect.truthy(dir.X * side <= 1e-9, `row {i} never away-from-net flip`)
			end
			-- A long set to a far hitter is untouched.
			local far = BotBrain.setDirection(Vector3.new(20, 6, 0), Vector3.new(4, 3, 10), 1)
			local want = Vector3.new(-16, 0, 10).Unit
			expect.near((far - want).Magnitude, 0, 1e-6)
		end
	)

	test(
		"R-049: bots jump with the live-tuned float / heights (Tune at use time, not Config at load)",
		function()
			Tune.resetAll()
			local vyDefault = BotBrain.launchVy(1, false)
			local apexDefault = BotBrain.apexTime(vyDefault)
			local ok, err = pcall(function()
				local ft = Config.Jump.FloatTime + 0.1
				local cut = math.min(Config.Jump.FloatGravityCut + 0.1, 0.9)
				Tune.set("Jump.FloatTime", ft)
				Tune.set("Jump.FloatGravityCut", cut)
				Tune.set("Jump.MaxHeight", Config.Jump.MaxHeight + 1)
				local w = JumpMath.windowFromTime(ft, G, cut)
				expect.near(BotBrain.window(), w, 1e-12)
				expect.equal(BotBrain.cut(), cut)
				local h = JumpMath.chargedLaunchHeight(1, false, {
					MinHeight = Config.Jump.MinHeight,
					MaxHeight = Config.Jump.MaxHeight + 1,
					RunMinHeight = Config.Jump.RunMinHeight,
					RunMaxHeight = Config.Jump.RunMaxHeight,
				}, G, w, cut)
				local vy = BotBrain.launchVy(1, false)
				expect.near(vy, math.sqrt(2 * G * h), 1e-9, "launch from the tuned height + float")
				-- Apex time = where JumpMath's vy (tuned window / cut) reaches 0.
				local ta = BotBrain.apexTime(vy)
				expect.near(JumpMath.vyAfter(vy, ta, G, w, cut), 0, 1e-6, "apex: vy 0 under the tuned float")
				expect.near(BotBrain.rise(vy, ta), JumpMath.riseAfter(vy, ta, G, w, cut), 1e-9)
				expect.near(BotBrain.airTime(vy), JumpMath.timeToLand(0, vy, G, w, cut), 1e-9)
				expect.truthy(math.abs(ta - apexDefault) > 1e-3, "the tune changed the bot's apex")
				local gp = BotBrain.gravityParams()
				expect.equal(gp.w, w)
				expect.equal(gp.c, cut)
			end)
			Tune.resetAll()
			if not ok then
				error(err, 0)
			end
			expect.near(BotBrain.launchVy(1, false), vyDefault, 1e-12, "back to Config after the reset")
		end
	)
	test("R-053: blockFire fires once per box entry, incoming only, never on its own Block", function()
		-- { latched, inBox, incoming, ownBlock } -> { fire, latched after }
		local rows = {
			{ false, false, true, false, false, false }, -- not in the box: nothing, latch released
			{ true, false, true, false, false, false }, -- left the box: latch released
			{ false, true, true, false, true, true }, -- entry, incoming: fire + latch
			{ true, true, true, false, false, true }, -- still inside: no second fire
			{ false, true, false, false, false, true }, -- entry, leaving the court: no fire, still latched
			{ false, true, true, true, false, true }, -- its own deflection: no fire
		}
		for i, r in rows do
			local fire, latched = BotBrain.blockFire(r[1], r[2], r[3], r[4])
			expect.equal(fire, r[5], `row {i} fire`)
			expect.equal(latched, r[6], `row {i} latched`)
		end
		-- A ball that stays in the box for three frames fires once.
		local latched, fires = false, 0
		for _ = 1, 3 do
			local fire
			fire, latched = BotBrain.blockFire(latched, true, true, false)
			fires += if fire then 1 else 0
		end
		expect.equal(fires, 1, "one fire per entry")
	end)
end
