--!strict
-- T-222 (human 8:34 AM PST Dec 6: "make the stamina recharge 15 percent faster aswell"): Stamina.RegenPerSecond 6.1 ->
-- 7.015 and Stamina.RechargePerSecond (holding V) 30 -> 34.5, both x 1.15; RegenDelay 0.3 unchanged. The client's
-- prediction (Stamina.predict) and the server's tick (Stamina.tick / stepServer) read the same tuned config
-- (Stamina.tunedConfig), so after 5 s idle and 1.5 s of V-hold (1.667 s fills from 0) they agree to 1e-6 at the
-- new rates. Mutation: a server path left on a literal 6.1 / 30 -> the rows fail.
-- T-253 part C (SPIKED client dump): RechargePerSecond 34.5 -> 60 (+1 a 60 fps frame, 0 -> 100 in 1.667 s); the V-hold
-- strip shortened from 2.5 s to 1.5 s so it stays below Max.

local Config = require("../src/shared/Config")
local Stamina = require("../src/shared/Stamina")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local FPS = 60

-- the server: `secs` of ticks at FPS from value `v0`, last spend at 0, starting at t = 0
local function serverAfter(v0: number, secs: number, recharging: boolean, cfg: Stamina.StaminaConfig): number
	local s = Stamina.new(0, cfg)
	s.value = v0
	s.lastSpendTime = 0
	local dt = 1 / FPS
	for i = 1, math.floor(secs * FPS + 0.5) do
		Stamina.tick(s, dt, i * dt, recharging)
	end
	return s.value
end

local function clientAfter(v0: number, secs: number, recharging: boolean, cfg: Stamina.StaminaConfig): number
	return Stamina.predict(v0, if recharging then "recharge" else "idle", 0, secs, cfg.RegenDelay, 0, cfg)
end

return function(test)
	test("T-222: the human's +15 % regen (6.1 -> 7.015), delay unchanged; T-253 part C: V-hold 60", function()
		expect.near(Config.Stamina.RegenPerSecond, 6.1 * 1.15, 1e-9, "RegenPerSecond = 6.1 x 1.15")
		expect.near(
			Config.Stamina.RechargePerSecond,
			60,
			1e-9,
			"RechargePerSecond = 60 (T-253 part C, was 34.5)"
		)
		expect.near(Config.Stamina.RegenDelay, 0.3, 1e-12, "RegenDelay unchanged")
		local c = Stamina.tunedConfig()
		expect.near(c.RegenPerSecond, Config.Stamina.RegenPerSecond, 1e-12, "tunedConfig reads the new regen")
		expect.near(
			c.RechargePerSecond,
			Config.Stamina.RechargePerSecond,
			1e-12,
			"tunedConfig reads the new V-hold"
		)
		local full = Config.Stamina.RegenDelay + Config.Stamina.Max / Config.Stamina.RegenPerSecond
		print(string.format("    empty -> full idle: %.2f s (was %.2f)", full, 0.3 + 100 / 6.1))
		expect.near(full, 14.555, 0.01, "empty -> full in ~14.3 s after the 0.3 s delay")
	end)

	test(
		"T-222: client prediction = server tick after 5 s idle and 1.5 s of V-hold, at the new rates",
		function()
			local c = Stamina.tunedConfig()
			local idleS, idleC = serverAfter(10, 5, false, c), clientAfter(10, 5, false, c)
			expect.near(idleS, idleC, 1e-6, "idle: client = server")
			expect.near(
				idleS,
				10 + Config.Stamina.RegenPerSecond * (5 - Config.Stamina.RegenDelay),
				1e-6,
				"idle amount"
			)
			local vS, vC = serverAfter(0, 1.5, true, c), clientAfter(0, 1.5, true, c)
			expect.near(vS, vC, 1e-6, "V-hold: client = server")
			expect.near(vS, Config.Stamina.RechargePerSecond * 1.5, 1e-6, "V-hold amount")
			-- live tuning reaches both paths the same way
			Tune.withOverrides(
				{ ["Stamina.RegenPerSecond"] = 9, ["Stamina.RechargePerSecond"] = 20 },
				function()
					local t = Stamina.tunedConfig()
					expect.near(
						serverAfter(10, 5, false, t),
						clientAfter(10, 5, false, t),
						1e-6,
						"tuned idle"
					)
					expect.near(
						serverAfter(0, 2.5, true, t),
						clientAfter(0, 2.5, true, t),
						1e-6,
						"tuned V-hold"
					)
				end
			)
		end
	)

	test("T-222 mutation: a server path left on a literal 6.1 / 30 -> client != server", function()
		local c = Stamina.tunedConfig()
		local stale = table.clone(c)
		stale.RegenPerSecond = 6.1
		stale.RechargePerSecond = 30
		local idle = math.abs(serverAfter(10, 5, false, stale) - clientAfter(10, 5, false, c))
		local v = math.abs(serverAfter(0, 1.5, true, stale) - clientAfter(0, 1.5, true, c))
		expect.truthy(idle > 1, `stale regen caught ({idle})`)
		expect.truthy(v > 1, `stale V-hold caught ({v})`)
	end)
end
