--!strict
-- T-226: run a spec's named rows on the spike before T-226 (BallFeel.Spike Spin 0.45 / Drag 0.65, Spike.MaxSpeed 140).
-- Those rows replay scenes found on that spike (a seed's frame, a log case, a block / dive / Stillpoint cell, a MatchSim
-- count) or pin the pre-T-155 feel; on the T-226 spike (≈ 194 studs/s, ≈ plain gravity) the scene is a different ball
-- and the logic it checks would go unchecked. tests/SpikeBallFit.spec checks the T-226 spike itself.
-- Usage, like tests/SetT155: `test = require("./SpikePre226")(test, { "row name", ... })`. A listed name the spec never
-- registers fails this helper's own row.
local Tune = require("../src/shared/Tune")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

local SPIKE_PRE226 = table.freeze({
	["BallFeel.Spike.Spin"] = 0.45,
	["BallFeel.Spike.Drag"] = 0.65,
	["Spike.MaxSpeed"] = 140,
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
				return Tune.withOverrides(SPIKE_PRE226 :: any, fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
	end
	test("T-226: every SpikePre226 pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `SpikePre226 pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end
