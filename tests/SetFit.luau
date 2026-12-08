--!strict
-- T-225 (human 9:13 / 9:17 / 9:27 AM PST Dec 6, GDD 3.5): the human's three timed full-power sets from SPIKED, the fit
-- of the set lift model to them (Set.Lift, Set.MaxSpeedLevel, Set.MaxSpeed) and the live readouts through
-- TouchMath.buildSet. Shared by tests/SetLift.spec and tools/set_fit. Ball physics unchanged (the Set feel).
--   (A) full jump set, camera pitch 0, from our baseline: lands x = halfLength / 3 + 2 past the net in 1.37 s;
--   (B) full jump set, camera pitch 45: lands on their back middle (Match.Spots[6], x = 0.7 x halfLength) in 2.07 s;
--   (C) full standing set straight up: back on the floor in 2.61 s, x / z unchanged.
-- T-242 (Dec 7: the human's measurements are exact targets, +-0.005 s / +-0.05 stud): (A) -> Lift + MaxSpeedLevel,
-- (B) -> LiftMid + MaxSpeedMid, (C) -> MaxSpeed, each solved, none least-squared.
-- T-242 refit (human 8:05 / 8:13 / 8:39 / 9:35 PM Dec 7: ONE launch for every contact, a jump only raises the contact):
--   (D) full standing set at a level look across the court: Court.Width (61.0) studs in 1.167 s -> Lift + MaxSpeedLevel;
--   (B) unchanged -> LiftMid + MaxSpeedMid;
--   (C) full standing set at the max look up (Set.TopLook = Camera.MaxPitch 80): 26.0 studs forward in 2.610 s ->
--       LiftTop + MaxSpeed (was: straight up, back on the spot).
--   (A) is replaced by (D) (its row is printed with its miss, report only), as are the checks: the half-power look-up
--   set (14.3 +-1 stud at charge 0.545) and his jump level set (a contact part-way up the jump: 63-68 studs in
--   1.28-1.39 s).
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
SetFit.TIME_D = 1.167 -- 35 frames at 30 fps (the Architect's 1.167; 35 / 30 = 1.16667 is inside +-0.005)
SetFit.DIST_C = 26.0 -- studs forward of the baseline (his picture, +-0.5 until a finer one)
SetFit.TOL_XC = 0.5 -- stud: (C)'s landing is read off a picture (T-242 8:13 PM)
SetFit.TOL_X = 0.05 -- stud (T-242: exact target; was 0.5, T-225's least-squares weight)
SetFit.TOL_T = 0.005 -- s (T-242: exact target; was 0.05)

export type Scenes = {
	apexRise: number,
	jumpContact: Vector3,
	standContact: Vector3,
	xA: number,
	xB: number,
	xC: number,
	distD: number,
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
		xC = -hl + SetFit.DIST_C,
		distD = Config.Court.Width,
	}
end

local function flatLanding(contact: Vector3, pitchDeg: number, configSpeed: number): (number, Vector3)
	local g, k = BallSim.feelFor("Set")
	local r = math.rad(pitchDeg)
	local v0 = Vector3.new(math.cos(r), math.sin(r), 0) * BallSim.ballSpeed(configSpeed)
	local t, pos = Trajectory.landing(Trajectory.new(contact, v0, 0, nil, g, k), BallSim.floorContactY())
	return t, pos
end

-- T-242 refit: (D) exactly: the standing launch through the floor Court.Width away in 1.167 s -> (Set.Lift degrees,
-- Set.MaxSpeedLevel). Was (A) from the jump contact (T-225).
function SetFit.fitLevel(): (number, number)
	local s = SetFit.scenes()
	local g, k = BallSim.feelFor("Set")
	local c = s.standContact
	local v0 =
		BallSim.solveLaunch(c, Vector3.new(c.X + s.distD, BallSim.floorContactY(), c.Z), SetFit.TIME_D, g, k)
	return TouchMath.pitchDegrees(v0), v0.Magnitude / BallSim.ballSpeed(1)
end

-- T-242 refit: (C) exactly: the standing launch through the floor 26.0 forward in 2.61 s -> (Set.LiftTop degrees = its
-- pitch - Set.TopLook, Set.MaxSpeed).
function SetFit.fitTop(): (number, number)
	local s = SetFit.scenes()
	local g, k = BallSim.feelFor("Set")
	local v0 = BallSim.solveLaunch(
		s.standContact,
		Vector3.new(s.xC, BallSim.floorContactY(), s.standContact.Z),
		SetFit.TIME_C,
		g,
		k
	)
	return TouchMath.pitchDegrees(v0) - Tune.get("Set.TopLook"), v0.Magnitude / BallSim.ballSpeed(1)
end

-- T-242: (B) exactly: the launch through their back middle in 2.07 s from the jump contact -> (Set.LiftMid degrees =
-- its pitch - Set.LiftFade, Set.MaxSpeedMid). Same closed form as (A).
function SetFit.fitMid(): (number, number)
	local s = SetFit.scenes()
	local g, k = BallSim.feelFor("Set")
	local v0 =
		BallSim.solveLaunch(s.jumpContact, Vector3.new(s.xB, BallSim.floorContactY(), 0), SetFit.TIME_B, g, k)
	return TouchMath.pitchDegrees(v0) - Tune.get("Set.LiftFade"), v0.Magnitude / BallSim.ballSpeed(1)
end

export type Readout = { name: string, land: Vector3, t: number, wantX: number, wantT: number, traj: any }

-- T-242 refit: the jump level check's contact: part-way up the jump, 5.6 studs above the standing contact (the
-- Architect's read of his clip, 9:35 PM)
SetFit.JUMP_LEVEL_UP = 5.6

-- a live set (TouchMath.buildSet, charge 1, power 1, F) from `contact` with the camera at `pitchDeg` / `yawDeg`
function SetFit.build(
	contact: Vector3,
	pitchDeg: number,
	back: boolean?,
	yawDeg: number?,
	charge: number?
): Trajectory.Trajectory
	local p, y = math.rad(pitchDeg), math.rad(yawDeg or 0)
	local aim = Vector3.new(math.cos(p) * math.cos(y), math.sin(p), math.cos(p) * math.sin(y))
	local old = Trajectory.new(contact, Vector3.new(0, -10, 0), SetFit.T0)
	local facing = TouchMath.flatUnit(aim) or Vector3.xAxis
	return TouchMath.buildSet(old, SetFit.T0, facing, aim, back == true, 1, charge or 1)
end

-- (D), (B), (C) (the targets) then (A), the half-power look-up set and the jump level set (report only) through the
-- live set at the live Config: landing (ball centre at floorContactY) and the flight time. (D) and the jump level set
-- go along +Z (across the court from the left sideline); wantX is then the distance along Z from the contact.
function SetFit.readouts(): { Readout }
	local s = SetFit.scenes()
	local out = {}
	local function row(
		name: string,
		contact: Vector3,
		pitch: number,
		wantX: number,
		wantT: number,
		yaw: number?,
		charge: number?
	)
		local traj = SetFit.build(contact, pitch, false, yaw, charge)
		local t, land = Trajectory.landing(traj, BallSim.floorContactY())
		table.insert(
			out,
			{ name = name, land = land, t = t - SetFit.T0, wantX = wantX, wantT = wantT, traj = traj }
		)
	end
	local top = Config.Camera.MaxPitch -- the steepest look a player can make (not the knot: the mutant moves that)
	row("(D) standing set, look 0, across", s.standContact, 0, s.distD, SetFit.TIME_D, 90)
	row("(B) jump set, look 45", s.jumpContact, 45, s.xB, SetFit.TIME_B)
	row("(C) standing set, max look up", s.standContact, top, s.xC, SetFit.TIME_C)
	row("(A) jump set, look 0 (old, report)", s.jumpContact, 0, s.xA, SetFit.TIME_A)
	row(
		"(half) standing, max look, charge 0.545",
		s.standContact,
		top,
		-Court.halfLength() + 14.3,
		1.92,
		nil,
		0.545
	)
	local jl = s.standContact + Vector3.new(0, SetFit.JUMP_LEVEL_UP, 0)
	row("(jump level) look 0, across", jl, 0, 65.5, 1.335, 90)
	return out
end

-- the readout's landing along its own direction: Z - contact Z for the across rows (they start at z 0), X otherwise
function SetFit.along(r: Readout): number
	return if string.find(r.name, "across", 1, true) then r.land.Z - r.traj.p0.Z else r.land.X
end

return SetFit
