--!strict
-- T-234: run a spec's named rows on the charge times before T-234 (Spike.ChargeTime 0.4, Set.ChargeTime 0.35,
-- Receive.ChargeTime 0.35). Those rows replay bot scenes found on those charges (a seed's frame, a match's score, a
-- Quick read / block scene, a RunRetryFull rescue on the rising branch); at the human's 0.57 s (2:05 AM Dec 7) every
-- bot spike before its apex is weaker and planned differently, so the scene is a different rally and the logic it
-- checks would go unchecked. Live twins on the 0.57 s charge are owed (as T-229 did for SpikePre226).
-- tests/TouchMath.spec and tests/DescentSpike.spec check the 0.57 s charge itself.
-- Usage, like tests/JumpPre235 (and composable with it): `test = require("./ChargePre234")(test, { "row name", ... })`.
-- A listed name the spec never registers fails this helper's own row.
local Tune = require("../src/shared/Tune")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

local CHARGE_PRE234 = table.freeze({
	["Spike.ChargeTime"] = 0.4,
	["Set.ChargeTime"] = 0.35,
	["Receive.ChargeTime"] = 0.35,
})

return function(test: TestFn, names: { string }): TestFn
	local seen: { [string]: boolean } = {}
	for _, n in names do
		seen[n] = false
	end
	local function wrapped(name: string, fn: (...any) -> ...any, opts: any?)
		if seen[name] == false then
			seen[name] = true
			test(name, function(...)
				return Tune.withOverrides(CHARGE_PRE234 :: any, fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
	end
	test("T-234: every ChargePre234 pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `ChargePre234 pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end
