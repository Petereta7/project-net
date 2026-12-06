--!strict
-- T-225 (human 9:13 / 9:17 / 9:27 AM PST Dec 6, GDD 3.5): the human's three timed full-power sets from SPIKED, the fit
-- of the set lift model to them (Set.Lift, Set.MaxSpeedLevel, Set.MaxSpeed) and the live readouts through
-- TouchMath.buildSet. Shared by tests/SetLift.spec and tools/set_fit. Ball physics unchanged (the Set feel).
--   (A) full jump set, camera pitch 0, from our baseline: lands x = halfLength / 3 + 2 past the net in 1.37 s;
--   (B) full jump set, camera pitch 45: lands on their back middle (Match.Spots[6], x = 0.7 x halfLength) in 2.07 s;
--   (C) full standing set straight up: back on the floor in 2.61 s, x / z unchanged.
-- Jump contact = the full standing jump's root apex + Set.BoxUp (the set box centre); standing = STANDING_Y + BoxUp.
local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")

local SetFit = {}

SetFit.T0 = 1000
SetFit.TIME_A = 1.37
SetFit.TIME_B = 2.07
SetFit.TIME_C = 2.61
SetFit.TOL_X = 0.5 -- stud, "lands on" (the B distance's weight in the MaxSpeed fit)
SetFit.TOL_T = 0.05 -- s, a hand timing (the C time's weight)

export type Scenes = {
	apexRise: number,
	jumpContact: Vector3,
	standContact: Vector3,
	xA: number,
	xB: number,
}

-- the root's apex rise of a full-charge standing jump (sampled at 1 ms, then refined; the float makes it flat-topped)
local function apexRise(): number
	local vy = BotBrain.launchVy(1, false)
	local best, bestTau = -math.huge, 0
	for i = 0, 3000 do
		local r = BotBrain.rise(vy, i * 0.001)
		if r > best then
			best, bestTau = r, i * 0.001
		end
	end
	for i = -100, 100 do
		local r = BotBrain.rise(vy, math.max(bestTau + i * 1e-5, 0))
		best = math.max(best, r)
	end
	return best
end

function SetFit.scenes(): Scenes
	local hl = Court.halfLength()
	local rise = apexRise()
	local up = Tune.get("Set.BoxUp")
	return {
		apexRise = rise,
		jumpContact = Vector3.new(-hl, BotBrain.STANDING_Y + rise + up, 0),
		standContact = Vector3.new(-hl, BotBrain.STANDING_Y + up, 0),
		xA = hl / 3 + 2,
		xB = Config.Match.Spots[6].x * hl,
	}
end

local function flatLanding(contact: Vector3, pitchDeg: number, configSpeed: number): (number, Vector3)
	local g, k = BallSim.feelFor("Set")
	local r = math.rad(pitchDeg)
	local v0 = Vector3.new(math.cos(r), math.sin(r), 0) * BallSim.ballSpeed(configSpeed)
	local t, pos = Trajectory.landing(Trajectory.new(contact, v0, 0, nil, g, k), BallSim.floorContactY())
	return t, pos
end

-- (A) exactly: the launch through 2 behind their 10-ft line in 1.37 s -> (Set.Lift degrees, Set.MaxSpeedLevel).
function SetFit.fitLevel(): (number, number)
	local s = SetFit.scenes()
	local g, k = BallSim.feelFor("Set")
	local v0 =
		BallSim.solveLaunch(s.jumpContact, Vector3.new(s.xA, BallSim.floorContactY(), 0), SetFit.TIME_A, g, k)
	return TouchMath.pitchDegrees(v0), v0.Magnitude / BallSim.ballSpeed(1)
end

-- the normalised squared error of a look >= LiftFade full speed `speed` against (B)'s distance and (C)'s time
function SetFit.steepError(speed: number): number
	local s = SetFit.scenes()
	local _, landB = flatLanding(s.jumpContact, Tune.get("Set.LiftFade"), speed)
	local tC = flatLanding(s.standContact, 90, speed)
	local eB = (landB.X - s.xB) / SetFit.TOL_X
	local eC = (tC - SetFit.TIME_C) / SetFit.TOL_T
	return eB * eB + eC * eC
end

-- (B) + (C), least squares: golden-section search over 30..200 studs/s (the error is one smooth bowl there)
function SetFit.fitSteep(): number
	local a, b = 30, 200
	local phi = (math.sqrt(5) - 1) / 2
	local c, d = b - phi * (b - a), a + phi * (b - a)
	local fc, fd = SetFit.steepError(c), SetFit.steepError(d)
	for _ = 1, 100 do
		if fc < fd then
			b, d, fd = d, c, fc
			c = b - phi * (b - a)
			fc = SetFit.steepError(c)
		else
			a, c, fc = c, d, fd
			d = a + phi * (b - a)
			fd = SetFit.steepError(d)
		end
	end
	return (a + b) / 2
end

export type Readout = { name: string, land: Vector3, t: number, wantX: number, wantT: number, traj: any }

-- a live set (TouchMath.buildSet, charge 1, power 1, F) from `contact` with the camera at `pitchDeg` / `yawDeg`
function SetFit.build(
	contact: Vector3,
	pitchDeg: number,
	back: boolean?,
	yawDeg: number?
): Trajectory.Trajectory
	local p, y = math.rad(pitchDeg), math.rad(yawDeg or 0)
	local aim = Vector3.new(math.cos(p) * math.cos(y), math.sin(p), math.cos(p) * math.sin(y))
	local old = Trajectory.new(contact, Vector3.new(0, -10, 0), SetFit.T0)
	local facing = TouchMath.flatUnit(aim) or Vector3.xAxis
	return TouchMath.buildSet(old, SetFit.T0, facing, aim, back == true, 1, 1)
end

-- (A), (B), (C) through the live set at the live Config: landing (ball centre at floorContactY) and the flight time
function SetFit.readouts(): { Readout }
	local s = SetFit.scenes()
	local out = {}
	local function row(name: string, contact: Vector3, pitch: number, wantX: number, wantT: number)
		local traj = SetFit.build(contact, pitch)
		local t, land = Trajectory.landing(traj, BallSim.floorContactY())
		table.insert(
			out,
			{ name = name, land = land, t = t - SetFit.T0, wantX = wantX, wantT = wantT, traj = traj }
		)
	end
	row("(A) jump set, look 0", s.jumpContact, 0, s.xA, SetFit.TIME_A)
	row("(B) jump set, look 45", s.jumpContact, 45, s.xB, SetFit.TIME_B)
	row("(C) standing set, look 90", s.standContact, 90, s.standContact.X, SetFit.TIME_C)
	return out
end

return SetFit
