--!strict
-- T-155 (GDD 3.1b one ball): run a spec's named rows on the PRE-T-155 ball, the physics their bot hand scene / seed was
-- found on: per-touch gravity and drag (Config.BallFeel GravityScale / Drag at be2d6d5b, below), Ball.TimeScale 0.7,
-- Set.MinSpeed 20, Set.MaxSpeed 56. The same precedent as tests/BallTime1 (T-140, A-127): a bot scene keeps checking
-- its logic on the physics it was built on until Coder B re-finds it on the new default (T-155: "B re-runs the phase
-- standard and re-baselines"); every pinned row is listed in STATUS-C as owed to that re-baseline. Gameplay code never
-- sees this: the row swaps BallSim.feelFor for its own duration only (restored even when the row fails).
-- Usage, first line of a spec's body (after BallTime1 if both): `test = require("./OldBall")(test, { "row name", ... })`.
-- R-184 (B): every spec pin re-found on the one ball and dropped (none left); kept for tools/block_selfnet --old and any
-- future pin.
-- An entry may be `{ "row name", 1 }` to keep the row's TimeScale 1 (a BallTime1 pin) instead of 0.7. A listed name
-- the spec never registers fails the spec's last row, so a renamed row can't silently lose its pin.
local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Tune = require("../src/shared/Tune")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

-- Config.BallFeel before T-155: { GravityScale, Drag }
local OLD_FEEL: { [string]: { number } } = {
	Default = { 1.00, 0 },
	Serve = { 1.05, 0.20 },
	Receive = { 0.95, 0.22 },
	Set = { 0.82, 0.12 },
	Spike = { 1.45, 0.65 },
	Feint = { 1.15, 0.30 },
	Block = { 1.35, 0.35 },
	Dive = { 0.90, 0.20 },
	Toss = { 1, 0 },
}

-- the pre-T-155 BallSim.feelFor (live Tune TimeScale; the per-touch values above)
local function oldFeelFor(kind: any): (number, number)
	local s = BallSim.timeScale()
	local feel = (kind and OLD_FEEL[kind]) or OLD_FEEL.Default
	return Config.Ball.Gravity * feel[1] * s * s, feel[2] * s
end

local OldBall = {}

-- Runs fn(...) on the old ball (TimeScale `timeScale`, default 0.7); restores BallSim.feelFor after, even on error.
function OldBall.run(timeScale: number?, fn: (...any) -> ...any, ...: any): ...any
	local real = BallSim.feelFor
	BallSim.feelFor = oldFeelFor :: any
	local out = table.pack(pcall(Tune.withOverrides, {
		["Ball.TimeScale"] = timeScale or 0.7,
		["Set.MinSpeed"] = 20,
		["Set.MaxSpeed"] = 56,
		["Set.MaxSpeedMid"] = 56, -- T-242: the 45° knot too, so every look >= 45° keeps the one old speed
		["Set.LiftMid"] = 0,
		["Set.TopLook"] = 90, -- T-242 refit: the old map's top knot was straight up, no lift
		["Set.LiftTop"] = 0,
		["Set.Lift"] = 21.5459, -- T-242 refit: the level knot this helper ran on until the refit (T-225 (A))
		["Set.MaxSpeedLevel"] = 86.2445,
	}, fn, ...))
	BallSim.feelFor = real
	if not out[1] then
		error(out[2], 0)
	end
	return table.unpack(out, 2, out.n)
end

local function wrap(test: TestFn, names: { any }): TestFn
	local scaleOf: { [string]: number } = {}
	local seen: { [string]: boolean } = {}
	for _, entry in names do
		local name = if type(entry) == "table" then entry[1] else entry
		scaleOf[name] = if type(entry) == "table" then entry[2] else 0.7
		seen[name] = false
	end
	local function wrapped(name: string, fn: (...any) -> ...any, opts: any?)
		if seen[name] == false then
			seen[name] = true
			test(name, function(...)
				return OldBall.run(scaleOf[name], fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
	end
	test("T-155: every OldBall pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `OldBall pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end

return setmetatable(OldBall, {
	__call = function(_, test: TestFn, names: { any }): TestFn
		return wrap(test, names)
	end,
})
