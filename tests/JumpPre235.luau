--!strict
-- T-235: run a spec's named rows on the jump float before T-235 (Jump.FloatTime 0.49, Jump.FloatGravityCut 0.5:
-- standing full 0.93 s, running full 0.98 s of air). Those rows replay scenes found on that jump (a seed's frame, a
-- match's score, a block / ape count in a recorded match); on the T-235 float (1.017 / 1.085 s) every bot jump is
-- slower and the scene is a different rally, so the logic it checks would go unchecked. Live twins on today's jump are
-- owed (as T-229 did for SpikePre226). tests/JumpMath.spec checks the T-235 float itself.
-- Usage, like tests/SpikePre226 (and composable with it): `test = require("./JumpPre235")(test, { "row name", ... })`.
-- A listed name the spec never registers fails this helper's own row.
local Tune = require("../src/shared/Tune")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

local JUMP_PRE235 = table.freeze({
	["Jump.FloatTime"] = 0.49,
	["Jump.FloatGravityCut"] = 0.5,
	["Jump.RunFloatGravityCut"] = 0.5, -- T-241: before it both jump kinds shared the cut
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
				return Tune.withOverrides(JUMP_PRE235 :: any, fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
	end
	test("T-235: every JumpPre235 pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `JumpPre235 pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end
