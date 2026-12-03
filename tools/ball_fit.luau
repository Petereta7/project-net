--!strict
-- T-155 (GDD 3.1b one ball): the calibration numbers of the one-ball model, from the live Config (+ Tune overrides).
--   * the tap set: look straight up, charge 0, full stamina -> rise above contact (target 6.6 = 1.3 x CharacterHeight)
--     and the round trip back to contact height (target 0.95 s +- 0.1, the tap-set clip), plus the Set.MinSpeed that
--     gives exactly 6.6 (BallSim.apexLaunchSpeed at the Set feel, before TimeScale: the rise doesn't depend on it);
--   * the long set: full charge at a 45° look, distance back at contact height (was 43.6 at MaxSpeed 56, T-096);
--   * per touch kind, the same launch (30 studs/s at 30° up from 9 studs, TimeScale 1) with the pre-T-155 feel
--     (GravityScale, Drag) and the one-ball feel: landing distance and flight time to the floor.
-- Usage: lune run tools/ball_fit [Path=value ...]   (Tune overrides, e.g. Set.MaxSpeed=62)
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")

local T0 = 1000
local CONTACT = Vector3.new(-8, 9, 0)

-- the pre-T-155 per-touch feel (Config at be2d6d5b), for the before / after table
local OLD: { [string]: { number } } = {
	Serve = { 1.05, 0.20 },
	Receive = { 0.95, 0.22 },
	Set = { 0.82, 0.12 },
	Spike = { 1.45, 0.65 },
	Feint = { 1.15, 0.30 },
	Block = { 1.35, 0.35 },
	Dive = { 0.90, 0.20 },
}
local KINDS = { "Serve", "Receive", "Set", "Spike", "Feint", "Block", "Dive" }

local function oldBall(contact: Vector3): Trajectory.Trajectory
	local g, k = BallSim.feelFor("Receive")
	local start = contact + Vector3.new(-3, 6, 0)
	return Trajectory.new(start, BallSim.solveLaunch(start, contact, 0.5, g, k), T0, nil, g, k)
end

local function setFrom(aim: Vector3, charge: number): Trajectory.Trajectory
	return TouchMath.buildSet(oldBall(CONTACT), T0 + 0.5, Vector3.xAxis, aim, false, 1, charge)
end

-- (rise above contact, horizontal distance back at contact height, time back at contact height)
local function measure(traj: Trajectory.Trajectory): (number, number, number)
	local flight = TouchMath.setFlightTime(traj) :: number
	local top = Trajectory.positionAt(traj, Trajectory.apexTime(traj))
	local finish = Trajectory.positionAt(traj, traj.t0 + flight)
	local flat = Vector3.new(finish.X - traj.p0.X, 0, finish.Z - traj.p0.Z)
	return top.Y - traj.p0.Y, flat.Magnitude, flight
end

local overrides: { [string]: number } = {}
for _, arg in process.args do
	local path, value = string.match(arg, "^([%w%.]+)=([%d%.%-]+)$")
	assert(path and tonumber(value), `bad override {arg}`)
	overrides[path :: string] = tonumber(value) :: number
end

local function run()
	print(
		string.format(
			"TimeScale %.3f  Ball.Gravity %g  Ball.Drag %.3f  Set.MinSpeed %g  Set.MaxSpeed %g",
			Tune.get("Ball.TimeScale"),
			Config.Ball.Gravity,
			Tune.get("Ball.Drag"),
			Tune.get("Set.MinSpeed"),
			Tune.get("Set.MaxSpeed")
		)
	)
	do
		local g, k = BallSim.feelFor("Set")
		local s = BallSim.timeScale()
		local target = 1.3 * Config.Court.CharacterHeight
		print(
			string.format(
				"Set feel g %.3f k %.4f (real); MinSpeed for a %.3f-stud tap rise: %.3f studs/s (Config, before TimeScale)",
				g,
				k,
				target,
				BallSim.apexLaunchSpeed(target, g / (s * s), k / s)
			)
		)
		local rise, dist, flight = measure(setFrom(Vector3.yAxis, 0))
		print(
			string.format(
				"tap straight up: rise %.3f studs (%.2f bodies), back at the hands %.3f s, %.2f studs off",
				rise,
				rise / Config.Court.CharacterHeight,
				flight,
				dist
			)
		)
		local riseF, _, flightF = measure(setFrom(Vector3.yAxis, 1))
		print(string.format("full straight up: rise %.3f studs, %.3f s", riseF, flightF))
		local p = math.rad(45)
		local _, d45, f45 = measure(setFrom(Vector3.new(math.cos(p), math.sin(p), 0), 1))
		print(string.format("full 45° look: %.2f studs at contact height in %.3f s", d45, f45))
	end

	print("same launch per kind (30 studs/s, 30° up, from y 9 to the floor, TimeScale 1): old -> new")
	Tune.withOverrides({ ["Ball.TimeScale"] = 1 }, function()
		local floorY = BallSim.floorContactY()
		local v0 = Vector3.new(30 * math.cos(math.rad(30)), 30 * math.sin(math.rad(30)), 0)
		for _, kind in KINDS do
			local o = OLD[kind]
			local og, ok = Config.Ball.Gravity * o[1], o[2]
			local ng, nk = BallSim.feelFor(kind :: any)
			local tOld, pOld =
				Trajectory.landing(Trajectory.new(Vector3.new(0, 9, 0), v0, 0, nil, og, ok), floorY)
			local tNew, pNew =
				Trajectory.landing(Trajectory.new(Vector3.new(0, 9, 0), v0, 0, nil, ng, nk), floorY)
			print(
				string.format(
					"  %-8s g %6.1f k %.2f -> g %6.1f k %.2f | land %6.2f -> %6.2f studs (%+.2f) | %.3f -> %.3f s",
					kind,
					og,
					ok,
					ng,
					nk,
					pOld.X,
					pNew.X,
					pNew.X - pOld.X,
					tOld,
					tNew
				)
			)
		end
	end)
end

Tune.withOverrides(overrides, run)
