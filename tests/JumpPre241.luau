--!strict
-- T-241: run a spec's named rows on the jump float before T-241 (T-235's shared float: Jump.FloatTime 1.085, one cut
-- 0.487 for both kinds: standing full 1.017 s, running full 1.085 s of air). Those rows replay scenes found on that jump
-- (a seed's match, a constructed rally, a block read, a pose's touchdown frame); on the T-241 float (1.000 / 1.100 s)
-- the scene is a different rally, so the logic it checks would go unchecked. Their live twins on today's jump come with
-- T-234's single re-pin pass after T-242. tests/JumpMath.spec checks the T-241 float itself.
-- Usage, like tests/JumpPre235 (and composable with it): `test = require("./JumpPre241")(test, { "row name", ... })`.
-- A listed name the spec never registers fails this helper's own row.
local Tune = require("../src/shared/Tune")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

local JUMP_PRE241 = table.freeze({
	["Jump.FloatTime"] = 1.085,
	["Jump.FloatGravityCut"] = 0.487,
	["Jump.RunFloatGravityCut"] = 0.487, -- T-235: one cut for both kinds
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
				return Tune.withOverrides(JUMP_PRE241 :: any, fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
	end
	test("T-241: every JumpPre241 pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `JumpPre241 pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end
