--!strict
-- T-263: run a spec's named rows on the charge times before T-263 (Spike / Set / Receive.ChargeTime 0.57, T-234 to
-- 825e222e). Those rows replay bot scenes found on that charge (a seed's rally, a Quick read / block scene, a full
-- spike after the apex): at the human's 0.45 s (7:2x PM Dec 8) a full-charge jump meets the ball on its rising branch
-- (standing apex 0.500 s, running 0.545 s; tests/DescentSpike), so the bots plan, time and charge differently, the
-- rally is a different one and the logic the row checks would go unchecked. Live twins on 0.45 s are owed (as the
-- T-234 re-pin pass did for ChargePre234). tests/TouchMath.spec / DescentSpike.spec / HumanSet.spec check 0.45 itself.
-- Usage, like tests/RunPreSlow (composable): `test = require("./ChargePre263")(test, { "row name", ... })`, applied
-- first in a spec's chain so the older pins (ChargePre234 and the rest) win where they overlap. A listed name the spec
-- never registers fails this helper's own row.
local Tune = require("../src/shared/Tune")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

local CHARGE_PRE263 = table.freeze({
	["Spike.ChargeTime"] = 0.57,
	["Set.ChargeTime"] = 0.57,
	["Receive.ChargeTime"] = 0.57,
})

local function wrap(test: TestFn, names: { string }): TestFn
	local seen: { [string]: boolean } = {}
	for _, n in names do
		seen[n] = false
	end
	local function wrapped(name: string, fn: (...any) -> ...any, opts: any?)
		if seen[name] == false then
			seen[name] = true
			test(name, function(...)
				return Tune.withOverrides(CHARGE_PRE263 :: any, fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
	end
	test("T-263: every ChargePre263 pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `ChargePre263 pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end

return wrap
