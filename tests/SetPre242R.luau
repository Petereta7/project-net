--!strict
-- T-242 refit (human 9:35 PM PST Dec 7, one launch for every contact): run a spec's named rows on the set launch map
-- before the refit (T-242 b6d0e63): the level knot from (A), the jump set from our baseline (Set.Lift 21.5459,
-- Set.MaxSpeedLevel 86.2445), and the top knot straight up (Set.TopLook 90, Set.LiftTop 0, Set.MaxSpeed 92.846065).
-- Those rows replay scenes found on that set (a seed's match, captured worlds); on the refit set the scene is a
-- different rally, so the logic it checks would go unchecked. Their live twins come with T-234's single re-pin pass
-- (with SetPre242 / ChargePre234 / JumpPre241). tests/SetLift.spec checks the refit numbers themselves.
-- Usage, like tests/SetPre242 (and composable with it): `test = require("./SetPre242R")(test, { "row name", ... })`.
-- A listed name the spec never registers fails this helper's own row.
local Tune = require("../src/shared/Tune")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

local SET_PRE242R = table.freeze({
	["Set.Lift"] = 21.5459,
	["Set.MaxSpeedLevel"] = 86.2445,
	["Set.TopLook"] = 90,
	["Set.LiftTop"] = 0,
	["Set.MaxSpeed"] = 92.846065,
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
				return Tune.withOverrides(SET_PRE242R :: any, fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
	end
	test("T-242 refit: every SetPre242R pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `SetPre242R pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end
