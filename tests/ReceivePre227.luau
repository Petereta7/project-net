--!strict
-- T-227: run a spec's named rows on the receive before T-227: Receive.LongDistance 52.9, ShortDistance 16.3,
-- ArcHeight 16 (the T-063 / T-032 numbers). Those rows check the receive model's math (the apex by charge x power, the
-- distance by pitch, the drag solve) or bot scenes built for that pass on the old numbers; the model is unchanged, so they
-- still check it. tests/ReceiveFit.spec checks the T-227 numbers themselves (his two timed full receives).
-- Usage, like tests/SetT155: `test = require("./ReceivePre227")(test, { "row name", ... })`. A listed name the spec never
-- registers fails this helper's own row.
local Tune = require("../src/shared/Tune")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

local RECEIVE_PRE227 = table.freeze({
	["Receive.LongDistance"] = 52.9,
	["Receive.ShortDistance"] = 16.3,
	["Receive.ArcHeight"] = 16,
	["Receive.ArcHeightSteep"] = 16, -- T-242: one apex at every pitch (the pre-T-242 model)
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
				return Tune.withOverrides(RECEIVE_PRE227 :: any, fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
	end
	test("T-227: every ReceivePre227 pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `ReceivePre227 pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end
