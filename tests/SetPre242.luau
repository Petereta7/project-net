--!strict
-- T-242: run a spec's named rows on the ball timings before T-242: the T-225 set with one least-squared full speed
-- above level (Set.MaxSpeed 94.936 for the 45° and the straight-up look, no middle knot: LiftMid 0, MaxSpeedMid =
-- MaxSpeed) and the T-227 receive with one apex at every pitch (ArcHeight = ArcHeightSteep = 40.598). Those rows replay
-- scenes found on those balls (a seed's match, a constructed rally); on the exact T-242 timings the scene is a different
-- rally, so the logic it checks would go unchecked. Their live twins on today's ball come with T-234's single re-pin
-- pass (with ChargePre234 / JumpPre235 / JumpPre241). tests/SetLift.spec and tests/ReceiveFit.spec check the T-242
-- numbers themselves.
-- Usage, like tests/JumpPre241 (and composable with it): `test = require("./SetPre242")(test, { "row name", ... })`.
-- A listed name the spec never registers fails this helper's own row.
local Tune = require("../src/shared/Tune")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

local SET_PRE242 = table.freeze({
	["Set.MaxSpeed"] = 94.936,
	["Set.MaxSpeedMid"] = 94.936,
	["Set.LiftMid"] = 0,
	["Set.TopLook"] = 90, -- T-242 refit: the T-225 map (level knot (A), top knot straight up)
	["Set.LiftTop"] = 0,
	["Set.Lift"] = 21.5459,
	["Set.MaxSpeedLevel"] = 86.2445,
	["Receive.ArcHeight"] = 40.598,
	["Receive.ArcHeightSteep"] = 40.598,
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
				return Tune.withOverrides(SET_PRE242 :: any, fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
	end
	test("T-242: every SetPre242 pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `SetPre242 pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end
