--!strict
-- T-225: run a spec's named rows on the set before T-225: the T-155 launch (Set.Lift 0, Set.MaxSpeed =
-- Set.MaxSpeedLevel = 63.5: the look's own pitch at one full speed) and the R-007 box (BoxUp 1.6, Height 3.2, Depth 3).
-- Those rows check the bot planner's reach logic (an out-of-reach tempo -> nil, a pin that slides, a Max fall-back
-- that falls short, a tired setter with no reachable tempo, a called tempo that falls back, a tight pass jump set) on
-- scenes built for that set; on the T-225 set (≈ 86-95 studs/s, a taller box) every scene is in reach and the logic
-- would go unchecked. tests/SetLift.spec checks the T-225 set itself and the planner's round trip on it.
-- Usage, like tests/BallTime1: `test = require("./SetT155")(test, { "row name", ... })`. A listed name the spec never
-- registers fails this helper's own row.
local Tune = require("../src/shared/Tune")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

local SET_T155 = table.freeze({
	["Set.Lift"] = 0,
	["Set.MaxSpeed"] = 63.5,
	["Set.MaxSpeedLevel"] = 63.5,
	["Set.LiftMid"] = 0, -- T-242: no middle knot (one speed, the look's own pitch)
	["Set.MaxSpeedMid"] = 63.5,
	["Set.TopLook"] = 90, -- T-242 refit: no top knot below straight up
	["Set.LiftTop"] = 0,
	["Set.BoxUp"] = 1.6,
	["Set.BoxSize.Height"] = 3.2,
	["Set.BoxSize.Depth"] = 3,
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
				return Tune.withOverrides(SET_T155 :: any, fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
	end
	test("T-225: every SetT155 pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `SetT155 pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end
