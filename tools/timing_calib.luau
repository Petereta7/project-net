--!strict
-- R-105: print the calibration loop's median time, for tests/Timing.CALIB_REF_MS.
--   lune run tools/timing_calib [rounds]
-- Each round is one Timing.calibrate() (median of CALIB_RUNS). Run it when the PC is quiet (no sim, no suite, no Studio
-- Play) and commit the lowest round as CALIB_REF_MS. Under load, the rounds show the scale the budget rows would get.

local process = require("@lune/process")
local roblox = require("@lune/roblox") :: any

-- Same environment as tests/run: it injects the Roblox globals through getfenv(), which turns off Luau's safe-env
-- fastcalls for every module loaded after it (the loop runs ~4x slower than in a plain script). The budget rows run
-- under that, so the reference must be measured under it too.
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end

local Timing = require("../tests/Timing")

local rounds = tonumber(process.args[1]) or 10
local lowest = math.huge
for k = 1, rounds do
	local ms = Timing.calibrate()
	lowest = math.min(lowest, ms)
	print(
		string.format(
			"round %d: %.3f ms (scale %.2f vs ref %.2f)",
			k,
			ms,
			Timing.scaleFor(ms),
			Timing.CALIB_REF_MS
		)
	)
end
print(string.format("lowest %.3f ms (committed CALIB_REF_MS %.2f)", lowest, Timing.CALIB_REF_MS))
