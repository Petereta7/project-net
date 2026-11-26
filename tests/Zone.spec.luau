--!strict
-- Zone (T-008): required cases from the task, real Config values.

local Config = require("../src/shared/Config")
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
end
