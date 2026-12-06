--!strict
-- R-105: tests/Timing.budgetOk, the load-robust wall-clock budget (min of repeats, calibration-scaled limit).
-- Fake machines: an injected clock that only the fake workload advances, and an injected calibration.

local fs = require("@lune/fs")
local Timing = require("./Timing")
local expect = require("./expect")

-- Specs that read os.clock without a budget: they print a cost, never assert one (R-105 item 2). A new spec that times
-- something has to go through Timing.budgetOk or join this list with its reason.
local PRINT_ONLY: { [string]: string } = {
	["ClockLint.spec.luau"] = "the clock lint's own patterns and fixtures",
	-- not print-only, but no absolute budget either: a ratio of two loops timed interleaved on the same machine
	["Loader.spec.luau"] = "T-124 JIT row: loader vs interpreter ratio (interleaved, min of 3), load cancels out",
	["Replay.spec.luau"] = "T-086 sampler + encode cost, printed",
	["ReceiveContact.spec.luau"] = "R-216 cost readout: rigidReceive vs solvePlatform per call over row 51's grid, printed",
	["StillpointAccuracy.spec.luau"] = "R-050 scan / reference-map times, printed",
	["StillpointMap.spec.luau"] = "coverage time, printed",
}

local REF = Timing.CALIB_REF_MS
local BUDGET = 2 -- ms

-- A fake clock and a workload that takes `ms[k]` (ms) on its k-th run (the last entry repeats).
local function fakeMachine(ms: { number }): (Timing.Clock, () -> number?, () -> number)
	local now, k = 0, 0
	local function clock(): number
		return now
	end
	local function work(): number?
		k += 1
		now += ms[math.min(k, #ms)] / 1000
		return nil
	end
	local function count(): number
		return k
	end
	return clock, work, count
end

local function calibs(xs: { number }): () -> number
	local k = 0
	return function(): number
		k += 1
		return xs[math.min(k, #xs)]
	end
end

return function(test)
	test("fake slow machine (calib x 3): a workload at 2.5x the budget passes on the first run", function()
		local clock, work, count = fakeMachine({ 2.5 * BUDGET })
		local r = Timing.budgetOk(work, BUDGET, { clock = clock, calibrate = calibs({ 3 * REF }) })
		expect.truthy(r.ok, r.text)
		expect.near(r.scale, 3, 1e-9)
		expect.near(r.limitMs, 3 * BUDGET, 1e-9)
		expect.equal(r.runs, 1, "a pass stops early")
		expect.equal(count(), 1)
	end)

	test("mutation: the same fake slow machine without the calibration scale fails", function()
		local clock, work = fakeMachine({ 2.5 * BUDGET })
		local r =
			Timing.budgetOk(work, BUDGET, { clock = clock, calibrate = calibs({ 3 * REF }), noScale = true })
		expect.equal(r.ok, false, r.text)
		expect.equal(r.runs, Timing.REPEATS)
	end)

	test("a real 2x regression on a machine at its reference still fails, after every repeat", function()
		local clock, work, count = fakeMachine({ 2 * BUDGET })
		local r = Timing.budgetOk(work, BUDGET, { clock = clock, calibrate = calibs({ REF }) })
		expect.equal(r.ok, false, r.text)
		expect.near(r.scale, 1, 1e-9)
		expect.equal(r.runs, Timing.REPEATS)
		expect.equal(count(), Timing.REPEATS)
		expect.near(r.bestMs, 2 * BUDGET, 1e-9)
	end)

	test(
		"the minimum of the repeats decides: load spikes on runs 1-2 and 4-5, one quiet run passes at run 3",
		function()
			local clock, work = fakeMachine({ 3 * BUDGET, 3 * BUDGET, 0.9 * BUDGET, 3 * BUDGET })
			local r = Timing.budgetOk(work, BUDGET, { clock = clock, calibrate = calibs({ REF }) })
			expect.truthy(r.ok, r.text)
			expect.equal(r.runs, 3)
			expect.near(r.bestMs, 0.9 * BUDGET, 1e-9)
			-- the same spikes with only 2 repeats allowed: fails
			local clock2, work2 = fakeMachine({ 3 * BUDGET, 3 * BUDGET, 0.9 * BUDGET })
			local r2 =
				Timing.budgetOk(work2, BUDGET, { clock = clock2, calibrate = calibs({ REF }), repeats = 2 })
			expect.equal(r2.ok, false, r2.text)
		end
	)

	test("each run uses the calibration timed right before it (load rising between runs)", function()
		-- 2.5x workload every run; the machine gets busier: calib 1x, 1x, 3x -> the 3rd run's limit lets it through
		local clock, work = fakeMachine({ 2.5 * BUDGET })
		local r = Timing.budgetOk(work, BUDGET, { clock = clock, calibrate = calibs({ REF, REF, 3 * REF }) })
		expect.truthy(r.ok, r.text)
		expect.equal(r.runs, 3)
		expect.near(r.scale, 3, 1e-9)
		-- a quiet run's raw time doesn't borrow a busy run's limit: 1.5x at calib 1x then 4x at calib 3x fails
		local clock2, work2 = fakeMachine({ 1.5 * BUDGET, 4 * BUDGET })
		local r2 = Timing.budgetOk(
			work2,
			BUDGET,
			{ clock = clock2, calibrate = calibs({ REF, 3 * REF }), repeats = 2 }
		)
		expect.equal(r2.ok, false, r2.text)
		expect.near(r2.normMs, 4 / 3 * BUDGET, 1e-9)
	end)

	test("a faster machine never tightens the budget (scale >= 1); the budget edge is exact", function()
		expect.equal(Timing.scaleFor(0.5 * REF), 1)
		expect.equal(Timing.scaleFor(0), 1)
		expect.equal(Timing.scaleFor(0 / 0), 1)
		expect.near(Timing.scaleFor(2 * REF), 2, 1e-9)
		local clock, work = fakeMachine({ 0.99 * BUDGET })
		expect.truthy(Timing.budgetOk(work, BUDGET, { clock = clock, calibrate = calibs({ 0.5 * REF }) }).ok)
		local clock2, work2 = fakeMachine({ 1.01 * BUDGET })
		expect.equal(
			Timing.budgetOk(work2, BUDGET, { clock = clock2, calibrate = calibs({ 0.5 * REF }) }).ok,
			false
		)
	end)

	test("the budget is per unit: a run timing 200 reads compares ms / 200", function()
		local now = 0
		local r = Timing.budgetOk(
			function(): number?
				now += 200 * 0.08 / 1000
				return 200
			end,
			0.1,
			{
				clock = function(): number
					return now
				end,
				calibrate = calibs({ REF }),
			}
		)
		expect.truthy(r.ok, r.text)
		expect.near(r.bestMs, 0.08, 1e-9)
	end)

	test(
		"real clock: the calibration loop takes a positive finite time; a trivial workload passes",
		function()
			local c = Timing.calibrate()
			expect.truthy(c > 0 and c < math.huge, `calib {c} ms`)
			local r = Timing.budgetOk(function(): number?
				local s = 0
				for i = 1, 1000 do
					s += i
				end
				return if s > 0 then 1 else 1
			end, 50)
			print(`    [Timing] calib {string.format("%.2f", c)} ms; trivial: {r.text}`)
			expect.truthy(r.ok, r.text)
			expect.truthy(r.scale >= 1)
		end
	)

	test("lint: every spec that reads os.clock is print-only or times through Timing.budgetOk", function()
		local found: { [string]: boolean } = {}
		for _, entry in fs.readDir("tests") do
			if string.sub(entry, -10) == ".spec.luau" and entry ~= "Timing.spec.luau" then
				local src = fs.readFile(`tests/{entry}`)
				if string.find(src, "os%.clock%s*%(") then
					found[entry] = true
					expect.truthy(
						PRINT_ONLY[entry] ~= nil,
						`{entry} reads os.clock: assert budgets through tests/Timing.budgetOk (R-105), or list it as print-only`
					)
				end
			end
		end
		for name in PRINT_ONLY do
			expect.truthy(
				found[name],
				`{name} is listed print-only but no longer reads os.clock: drop it from the list`
			)
		end
	end)
end
