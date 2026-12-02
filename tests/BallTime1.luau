--!strict
-- T-140: run a spec's named rows at Ball.TimeScale 1. Those rows pin the TimeScale 1 ball: a launch speed, a flight
-- time, a toss window, or a bot hand scene / seed built on that physics. tests/TimeScale.spec proves every touch kind's
-- path at the default scale is the TimeScale 1 path at t / s (same points, same landing), so a path / time / speed pin
-- at 1 still checks the path the game draws, only the clock differs. Bot scenes and seeds are re-found on the new
-- default in Coder B's T-140 re-baseline; until then they keep checking their logic on the physics they were built on
-- (A-127's precedent: the R-070 scene pinned Dive.Distance 14).
-- Usage, first line of a spec's body: `test = require("./BallTime1")(test, { "row name", ... })`. A listed name that
-- the spec never registers fails the spec's last row, so a renamed row can't silently lose its pin.
local Tune = require("../src/shared/Tune")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

return function(test: TestFn, names: { string }): TestFn
	local seen: { [string]: boolean } = {}
	for _, n in names do
		seen[n] = false
	end
	local pending = #names
	local function wrapped(name: string, fn: (...any) -> ...any, opts: any?)
		if seen[name] == false then
			seen[name] = true
			pending -= 1
			test(name, function(...)
				return Tune.withOverrides({ ["Ball.TimeScale"] = 1 }, fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
		if pending == 0 then
			pending = -1
		end
	end
	-- The stale-name check runs as a row of its own when the spec module finishes registering (deferred to run time:
	-- every name must have been registered by then).
	test("T-140: every BallTime1 pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `BallTime1 pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end
