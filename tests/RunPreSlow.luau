--!strict
-- T-253 part B slice 5: run a spec's named rows on the running bots' old run-up (Bot.ChargeSlowRun 0: a running bot
-- sprints through its jump charge at full speed, RUNUP of run-up, up to 243eb678). Those rows replay scenes found on
-- that run-up (a seed's rally, a hand-built running take-off, a read / plan grid): with the charge slowdown the
-- running take-offs start earlier, land shorter and take off slower, so the rally is a different one and the logic the
-- row checks would go unchecked. Usage, like tests/ReadPre254 / tests/JumpPre253 (composable with them):
--   `test = require("./RunPreSlow")(test, { "row name", ... })`. A listed name the spec never registers fails this
-- helper's own row.
local Tune = require("../src/shared/Tune")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

local RUN_PRE_SLOW = table.freeze({ ["Bot.ChargeSlowRun"] = 0 })

local function wrap(test: TestFn, names: { string }): TestFn
	local seen: { [string]: boolean } = {}
	for _, n in names do
		seen[n] = false
	end
	local function wrapped(name: string, fn: (...any) -> ...any, opts: any?)
		if seen[name] == false then
			seen[name] = true
			test(name, function(...)
				return Tune.withOverrides(RUN_PRE_SLOW :: any, fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
	end
	test("T-253 B slice 5: every RunPreSlow pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `RunPreSlow pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end

return wrap
