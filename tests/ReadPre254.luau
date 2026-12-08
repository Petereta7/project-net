--!strict
-- T-253 part B slice 4 (A-254): run a spec's named rows on the threat read before A-254 (Bot.ReadTiming 0: every read
-- assumes Bot.ReadCharge 0.5, up to 125696e2). Those rows replay scenes found on that read (a seed's rally, a block
-- read, a committed defence); on the timed read (the charge from the hitter's visible timing) the blockers and
-- defenders time the same set differently, so the rally is a different one and the logic the row checks would go
-- unchecked. Their live twins (the same finder on today's read) come in T-253 B's report commit. Usage, like
-- tests/HitPre244 / tests/JumpPre253 (composable with them):
--   `test = require("./ReadPre254")(test, { "row name", ... })`. A listed name the spec never registers fails this
-- helper's own row.
local Tune = require("../src/shared/Tune")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

local READ_PRE254 = table.freeze({ ["Bot.ReadTiming"] = 0 })

local function wrap(test: TestFn, names: { string }): TestFn
	local seen: { [string]: boolean } = {}
	for _, n in names do
		seen[n] = false
	end
	local function wrapped(name: string, fn: (...any) -> ...any, opts: any?)
		if seen[name] == false then
			seen[name] = true
			test(name, function(...)
				return Tune.withOverrides(READ_PRE254 :: any, fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
	end
	test("A-254: every ReadPre254 pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `ReadPre254 pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end

return wrap
