--!strict
-- R-105: wall-clock budget rows that survive machine load (three coders + Studio share one PC).
--
-- Under Lune, os.clock is wall time, so a busy PC makes a correct workload look slow. Two things make a budget row
-- load-robust without loosening it on a quiet machine:
--   1. The workload runs up to `repeats` times (5) and the row keeps the **minimum**. Load only ever adds time, so the
--      minimum is the least load-sensitive estimate. "min <= limit" is settled as soon as one run is under its limit, so
--      a passing row stops early and costs one run; only a failing row pays every repeat.
--   2. Each run's limit is the budget **scaled by a calibration loop** timed right before that run: a fixed pure-Luau
--      workload (~10 ms: arithmetic, short-lived tables, strings), the median of `CALIB_RUNS`, divided by `CALIB_REF_MS`
--      (the loop's median on a quiet machine, measured once with tools/timing_calib and committed). A machine that runs
--      the loop 3x slower at that moment gets a 3x limit. The scale never goes below 1: a budget is never stricter than
--      the number written in the row.
--      The calibration uses the median, not the minimum: it has to report the sustained slowdown the workload sees
--      (CPU share, shared caches / turbo, GC), and a 10 ms loop's fastest run can slip into a quiet slice.
--   So the verdict is min over runs of (ms / scale) <= budget.
--
-- A real regression still fails: a 2x slower workload on a machine whose calibration is at its reference is 2x the budget
-- in every repeat. `budgetOk` takes an injectable clock and calibration so tests/Timing.spec can play fake machines.

local Timing = {}

-- Median calibration time (ms) on a quiet machine, in the test runner's environment: `lune run tools/timing_calib`,
-- the lowest round. T-124 (2026-11-30, coders' PC, 3 runs x 10 rounds: 1.977 / 1.972 / 1.963): tests/run now loads
-- every module through tests/Loader with Lune's JIT and safe-env fastcalls on (the old global injection measured
-- 10.4 ms on 2026-11-29 and 8.1 ms the same hour as these rounds). tools/timing_calib reproduces the runner's
-- environment, so measure with it, not a bare script.
Timing.CALIB_REF_MS = 1.97
Timing.CALIB_RUNS = 5
Timing.REPEATS = 5

-- The fixed calibration workload. It mixes what the budget rows do (number crunching, short-lived tables, strings) so
-- the scale follows the same kinds of slowdown. Returns a checksum so nothing is optimised out.
function Timing.calibrationWork(): number
	local acc = 0
	for i = 1, 45000 do
		local t = { i, i * 0.5, i % 7 }
		acc += math.sqrt(t[1] * t[2] + t[3]) * 1e-3
		if i % 500 == 0 then
			acc += #string.format("%d:%.3f", i, acc) * 1e-6
		end
	end
	return acc
end

export type Clock = () -> number

export type Options = {
	repeats: number?, -- workload runs at most (default REPEATS)
	clock: Clock?, -- seconds; default os.clock
	calibrate: (() -> number)?, -- replaces the loop: returns the calibration ms before each run (tests only)
	noScale: boolean?, -- compare against the raw budget (tests / mutation only)
}

export type Result = {
	ok: boolean,
	bestMs: number, -- raw ms per unit of the run with the lowest ms / scale
	normMs: number, -- min over runs of ms / scale (the verdict compares this with the budget)
	scale: number, -- that run's scale
	calibMs: number, -- that run's calibration
	limitMs: number, -- budget x that run's scale
	runs: number, -- workload runs made
	text: string, -- one line for the row's message / print
}

local function median(xs: { number }): number
	table.sort(xs)
	local n = #xs
	if n % 2 == 1 then
		return xs[(n + 1) // 2]
	end
	return (xs[n // 2] + xs[n // 2 + 1]) / 2
end

-- Median-of-CALIB_RUNS time of the calibration workload, ms.
function Timing.calibrate(clock: Clock?): number
	local now = clock or os.clock
	local times = {}
	for k = 1, Timing.CALIB_RUNS do
		local t0 = now()
		Timing.calibrationWork()
		times[k] = (now() - t0) * 1000
	end
	return median(times)
end

function Timing.scaleFor(calibMs: number): number
	if calibMs ~= calibMs or calibMs <= 0 then
		return 1
	end
	return math.max(1, calibMs / Timing.CALIB_REF_MS)
end

-- `fn` runs the workload once and returns how many units it timed (events, reads, calls); the budget is per unit.
-- Returning nothing = 1 unit.
function Timing.budgetOk(fn: () -> number?, budgetMs: number, opts: Options?): Result
	local o: Options = opts or {}
	local now: Clock = o.clock or os.clock
	local repeats = math.max(1, o.repeats or Timing.REPEATS)
	local best = { norm = math.huge, ms = math.huge, scale = 1, calib = 0 }
	local runs = 0
	for _ = 1, repeats do
		local calibMs = if o.calibrate then o.calibrate() else Timing.calibrate(now)
		local scale = if o.noScale then 1 else Timing.scaleFor(calibMs)
		local t0 = now()
		local units = fn() or 1
		local ms = (now() - t0) * 1000 / math.max(units, 1)
		runs += 1
		if ms / scale < best.norm then
			best = { norm = ms / scale, ms = ms, scale = scale, calib = calibMs }
		end
		if best.norm <= budgetMs then
			break
		end
	end
	local limitMs = budgetMs * best.scale
	return {
		ok = best.norm <= budgetMs,
		bestMs = best.ms,
		normMs = best.norm,
		scale = best.scale,
		calibMs = best.calib,
		limitMs = limitMs,
		runs = runs,
		text = string.format(
			"best %.4f ms vs limit %.4f ms (budget %.4f x scale %.2f; calib %.2f ms, ref %.2f) after %d run(s)",
			best.ms,
			limitMs,
			budgetMs,
			best.scale,
			best.calib,
			Timing.CALIB_REF_MS,
			runs
		),
	}
end

return Timing
