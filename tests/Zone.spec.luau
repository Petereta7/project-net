--!strict
-- Zone (T-008): required cases from the task, real Config values.

local Config = require("../src/shared/Config")
local Tune = require("../src/shared/Tune")
local Zone = require("../src/shared/Zone")
local expect = require("./expect")

local function full()
	local z = Zone.new()
	for _ = 1, 100 do
		Zone.addTouch(z, 0)
	end
	return z
end

return function(test)
	test("99 touches can't activate, 100 can; points capped", function()
		local z = Zone.new()
		for _ = 1, 99 do
			Zone.addTouch(z, 0)
		end
		expect.equal(Zone.canActivate(z, 0), false, "99")
		Zone.addTouch(z, 0)
		expect.truthy(Zone.canActivate(z, 0), "100")
		Zone.addTouch(z, 0)
		expect.equal(z.points, Config.Zone.MaxPoints, "capped")
	end)

	test("activate at t=5: active at 24.9, inactive at 25.0, points 0", function()
		local z = full()
		expect.truthy(Zone.activate(z, 5), "activated")
		expect.equal(z.points, 0, "drained")
		expect.truthy(Zone.isActive(z, 24.9), "active at 24.9")
		expect.equal(Zone.isActive(z, 25.0), false, "inactive at 25.0")
	end)

	test("can't activate while active or when not full", function()
		local z = Zone.new()
		expect.equal(Zone.activate(z, 0), false, "empty")
		z = full()
		Zone.activate(z, 0)
		for _ = 1, 100 do
			Zone.addTouch(z, 20)
		end
		expect.equal(Zone.canActivate(z, 10), false, "already active")
		expect.truthy(Zone.canActivate(z, 20), "after it ends")
	end)

	test("R-002: touch during Zone earns nothing; touch after it ends earns 1", function()
		local z = full()
		Zone.activate(z, 5)
		Zone.addTouch(z, 10)
		expect.equal(z.points, 0, "during Zone")
		Zone.addTouch(z, 24.9)
		expect.equal(z.points, 0, "just before the end")
		Zone.addTouch(z, 25)
		expect.equal(z.points, Config.Zone.PointsPerTouch, "after it ends")
	end)

	test("multipliers", function()
		local z = full()
		local off = Zone.multipliers(z, 0)
		expect.equal(off.power, 1)
		expect.equal(off.hitbox, 1)
		expect.equal(off.staminaCost, 1)
		Zone.activate(z, 0)
		local on = Zone.multipliers(z, 1)
		expect.equal(on.power, Config.Zone.PowerMultiplier)
		expect.equal(on.hitbox, Config.Zone.HitboxMultiplier)
		expect.equal(on.staminaCost, Config.Zone.StaminaCostMultiplier)
	end)

	test("R-037: multipliers at until - 1e-3 active, at until inactive", function()
		local z = full()
		Zone.activate(z, 5)
		local untilT = z.activeUntil :: number
		expect.equal(Zone.multipliers(z, untilT - 1e-3).hitbox, Config.Zone.HitboxMultiplier, "just before")
		expect.equal(Zone.multipliers(z, untilT).hitbox, 1, "at the end")
		expect.equal(Zone.activeUntilAt(z, untilT - 1e-3), untilT, "replicated end while active")
		expect.equal(Zone.activeUntilAt(z, untilT), nil, "nil once over")
		expect.equal(Zone.activeUntilAt(Zone.new(), 0), nil, "never activated")
	end)

	test("R-037: Zone.activeAt table", function()
		local rows: { { u: number?, t: number, want: boolean } } = {
			{ u = nil, t = 0, want = false },
			{ u = 0, t = -1, want = false }, -- 0 = inactive (NetZoneUntil)
			{ u = 10, t = 9.999, want = true },
			{ u = 10, t = 10, want = false },
			{ u = 10, t = 10.001, want = false },
			{ u = 10, t = 0, want = true },
		}
		for i, row in rows do
			expect.equal(Zone.activeAt(row.u, row.t), row.want, "row " .. i)
		end
	end)

	test("R-037: multipliersAt (client) == multipliers (server) around the end", function()
		local z = full()
		Zone.activate(z, 0)
		local untilT = z.activeUntil :: number
		for _, dt in { -0.05, -1e-3, 0, 1e-3, 0.05 } do
			local t = untilT + dt
			local server = Zone.multipliers(z, t)
			local client = Zone.multipliersAt(Config.Zone :: any, untilT, t)
			expect.equal(client.hitbox, server.hitbox, "hitbox " .. dt)
			expect.equal(client.power, server.power, "power " .. dt)
			expect.equal(client.staminaCost, server.staminaCost, "cost " .. dt)
		end
	end)

	-- Mutation rows (STANDBY, Coder C, Dec 4): a 27-mutant sweep over src/shared/Zone.luau, run against Zone.spec and
	-- InputWindows.spec (the fast specs that require Zone), left 9 survivors.
	-- The real Config hides 8 of them: PointsPerTouch is 1, Power == Hitbox (1.15) and Tune's Zone.Duration default
	-- equals Config's 20. The 2 rows below give each read a distinct value and kill those 8 (each mutant survived before
	-- the rows and fails them now). The 9th is equivalent for game time: isActive's `untilTime ~= nil and now < untilTime`
	-- -> `now < (untilTime or 0)` only differs at now < 0, and GameClock time is never negative.
	test("mutation: an injected config: touch step, cap, Duration, each multiplier", function()
		-- kills: addTouch `+ PointsPerTouch` -> `+ 1`; activate always Tune.get; new's `tuned = cfg == nil` -> true;
		-- multipliers / multipliersAt power <-> hitbox swaps
		local cfg = {
			PointsPerTouch = 4,
			MaxPoints = 10,
			Duration = 3,
			PowerMultiplier = 1.5,
			HitboxMultiplier = 2,
			StaminaCostMultiplier = 0.5,
		}
		local z = Zone.new(cfg)
		Zone.addTouch(z, 0)
		Zone.addTouch(z, 0)
		expect.equal(z.points, 8, "2 touches x 4")
		expect.equal(Zone.canActivate(z, 0), false, "8 < 10")
		Zone.addTouch(z, 0)
		expect.equal(z.points, 10, "capped at the injected MaxPoints")
		expect.truthy(Zone.activate(z, 1), "activated")
		expect.equal(z.activeUntil, 4, "1 + the injected Duration 3, not Tune's Zone.Duration")
		local on = Zone.multipliers(z, 2)
		expect.equal(on.power, 1.5, "power")
		expect.equal(on.hitbox, 2, "hitbox")
		expect.equal(on.staminaCost, 0.5, "cost")
		local client = Zone.multipliersAt(cfg, 4, 2)
		expect.equal(client.power, 1.5, "client power")
		expect.equal(client.hitbox, 2, "client hitbox")
		expect.equal(client.staminaCost, 0.5, "client cost")
	end)

	test("mutation: the default Zone reads Zone.Duration through Tune at activation (T-038)", function()
		-- kills: activate always `z.config.Duration`; new's `tuned = cfg == nil` -> false
		local z = full() -- made outside the override: the live value is read when it activates
		Tune.withOverrides({ ["Zone.Duration"] = 7 }, function()
			expect.truthy(Zone.activate(z, 5), "activated")
		end)
		expect.equal(z.activeUntil, 12, "5 + the tuned 7, not Config's 20")
	end)
end
