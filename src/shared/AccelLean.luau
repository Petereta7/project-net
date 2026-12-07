--!strict
-- AccelLean (T-182 part C; docs/research/library/MOTION_WEIGHT_BALANCE.md §3 items 4-5): the acceleration lean and the
-- arms' drag, pure (no services, no Instances) so the Lune specs cover it. BodyAnimator's wiring is T-182 part A.
--
-- A second-order filter on the root's ground acceleration (world XZ):
--     x'' = w^2 (u - x) - 2 Damp w x',   w = 2 pi Freq,
-- where u = the ground acceleration over the frame, (v - vPrev) / dt, held constant across the frame. The filter is
-- stepped with its exact solution for a constant input (no Euler error), so the response to the same velocity history
-- is the same at 30 / 60 / 144 fps: a velocity ramp agrees to rounding, a one-frame velocity step agrees to the width
-- of the frame's pulse (TASKS rule L5). Damp < 1 (underdamped: one overshoot, then it settles).
--
-- From the filtered acceleration `a` (world), read in the root's own frame at this frame (fwd = a . look, side = a .
-- right, right = look x up):
--   * Root pitch = -clamp(PerAccel x fwd, +-Max): Root - = lean forward, so a start leans forward, a stop leans back;
--   * Root roll = -clamp(Bank x side, +-Max): a turn's centripetal acceleration points into the turn, and roll + is a
--     tilt to the character's left, so a turn to the right (side > 0) leans right;
--   * knees (both): StopKnees x the stop's share of Max (the back lean / Max, 0 .. 1): "on a stop the knees add -10";
--   * drag: shoulders pitch -clamp(Drag x fwd, +-DragMax) (a start trails the arms back, a stop throws them forward),
--     wrists twice that lag (clamped at 2 x DragMax);
--   * Neck: -HeadHold x the Root pitch / roll added here, so the head keeps its world orientation (HeadHold 1).
-- Max = 0 turns the whole layer off (zero pose, the filter still runs so turning it on mid-run doesn't jump). No new
-- flag: the ledger is at its cap (T-182).
--
-- Exits (TASKS rule L6): AccelLean.new() is the reset state; the first frame after it has no previous velocity and
-- adds nothing. A frame with dt <= 0, dt > MaxDt (a hitch, a freeze, a respawn's first frame), a non-finite input, or
-- a velocity jump bigger than SnapSpeed in one frame (a teleport, a velocity write) restarts the filter at rest.
-- BodyAnimator resets it on CharacterAdded / death / teleport / the practice change (part A).
--
--     local st = AccelLean.new()
--     local p = AccelLean.params()
--     local out = AccelLean.step(st, groundVelocity, rootLook, dt, p)   -- st is updated in place
--     pose = PoseMath.add(pose, AccelLean.toPose(out))

local Tune = require("./Tune")

local AccelLean = {}

export type Params = {
	perAccel: number, -- deg of Root pitch per stud/s^2 of forward acceleration
	max: number, -- deg: the lean / bank clamp (0 = off)
	bank: number, -- deg of Root roll per stud/s^2 of sideways acceleration
	freq: number, -- Hz: the filter's natural frequency
	damp: number, -- the filter's damping ratio (< 1)
	stopKnees: number, -- deg added to both knees at a full stop lean (knee - = bend)
	drag: number, -- deg of shoulder pitch per stud/s^2 (wrists x 2)
	dragMax: number, -- deg: the shoulders' drag clamp (wrists 2 x)
	headHold: number, -- 0 .. 1: the share of the added Root pitch / roll the Neck takes back
	maxDt: number, -- s: a longer frame restarts the filter
	snapSpeed: number, -- studs/s: a bigger one-frame velocity change restarts the filter
}

export type State = {
	prevVel: Vector3?, -- the last frame's ground velocity (Y dropped); nil = no previous frame
	x: Vector3, -- the filtered acceleration (world XZ, studs/s^2)
	dx: Vector3, -- its rate
}

export type Out = {
	pitch: number, -- Root pitch added (deg)
	roll: number, -- Root roll added (deg)
	knees: number, -- both knees' pitch added (deg)
	shoulders: number, -- both shoulders' pitch added (deg)
	wrists: number, -- both wrists' pitch added (deg)
	neckPitch: number,
	neckRoll: number,
	fwd: number, -- the filtered acceleration in the root's frame (studs/s^2), for the rows / readouts
	side: number,
}

local UP = Vector3.new(0, 1, 0)
local ZERO_OUT: Out = table.freeze({
	pitch = 0,
	roll = 0,
	knees = 0,
	shoulders = 0,
	wrists = 0,
	neckPitch = 0,
	neckRoll = 0,
	fwd = 0,
	side = 0,
})

AccelLean.ZERO = ZERO_OUT

-- The live parameters (Tune.get, or `get` for tests: path -> number).
function AccelLean.params(get: ((string) -> number)?): Params
	local g: (string) -> number = get or Tune.get
	return {
		perAccel = g("Anim.AccelLean.PerAccel"),
		max = g("Anim.AccelLean.Max"),
		bank = g("Anim.AccelLean.Bank"),
		freq = g("Anim.AccelLean.Freq"),
		damp = g("Anim.AccelLean.Damp"),
		stopKnees = g("Anim.AccelLean.StopKnees"),
		drag = g("Anim.AccelLean.Drag"),
		dragMax = g("Anim.AccelLean.DragMax"),
		headHold = g("Anim.AccelLean.HeadHold"),
		maxDt = g("Anim.AccelLean.MaxDt"),
		snapSpeed = g("Anim.AccelLean.SnapSpeed"),
	}
end

function AccelLean.new(): State
	return { prevVel = nil, x = Vector3.zero, dx = Vector3.zero }
end

function AccelLean.reset(st: State)
	st.prevVel, st.x, st.dx = nil, Vector3.zero, Vector3.zero
end

local function finite(v: Vector3): boolean
	local s = v.X + v.Y + v.Z
	return s == s and s ~= math.huge and s ~= -math.huge
end

local function clamp(v: number, lim: number): number
	return math.clamp(v, -lim, lim)
end

-- One exact step of x'' = w^2 (u - x) - 2 z w x' over dt with u constant (0 < z < 1). Returns x(dt), x'(dt).
-- With e = x - u: e(t) = E (e0 cos(wd t) + (e0' + s e0) / wd sin(wd t)), e'(t) = E (e0' cos - (s e0' + w^2 e0) / wd sin),
-- s = z w, wd = w sqrt(1 - z^2), E = exp(-s t).
function AccelLean.filterStep(
	x: Vector3,
	dx: Vector3,
	u: Vector3,
	dt: number,
	freq: number,
	damp: number
): (Vector3, Vector3)
	local w = 2 * math.pi * math.max(freq, 1e-3)
	local z = math.clamp(damp, 0.01, 0.99)
	local s = z * w
	local wd = w * math.sqrt(1 - z * z)
	local e0 = x - u
	local c, sn, ex = math.cos(wd * dt), math.sin(wd * dt), math.exp(-s * dt)
	local e1 = (e0 * c + (dx + e0 * s) * (sn / wd)) * ex
	local de1 = (dx * c - (dx * s + e0 * (w * w)) * (sn / wd)) * ex
	return u + e1, de1
end

-- The pose numbers from a filtered acceleration `a` (world) and the root's look (world).
function AccelLean.read(a: Vector3, look: Vector3, p: Params): Out
	if p.max <= 0 then
		return ZERO_OUT
	end
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-6 then
		return ZERO_OUT
	end
	local f = flat.Unit
	local right = f:Cross(UP)
	local fwd, side = a:Dot(f), a:Dot(right)
	local lean = clamp(p.perAccel * fwd, p.max)
	local pitch = -lean
	local roll = -clamp(p.bank * side, p.max)
	local stopShare = math.clamp(-lean / p.max, 0, 1)
	local shoulders = -clamp(p.drag * fwd, p.dragMax)
	local wrists = -clamp(2 * p.drag * fwd, 2 * p.dragMax)
	return {
		pitch = pitch,
		roll = roll,
		knees = p.stopKnees * stopShare,
		shoulders = shoulders,
		wrists = wrists,
		neckPitch = -p.headHold * pitch,
		neckRoll = -p.headHold * roll,
		fwd = fwd,
		side = side,
	}
end

-- One frame: `vel` = the root's ground velocity (world; Y ignored), `look` = the root's LookVector, `dt` = this frame's
-- length. Updates `st` in place and returns this frame's pose numbers.
function AccelLean.step(st: State, vel: Vector3, look: Vector3, dt: number, p: Params): Out
	local v = Vector3.new(vel.X, 0, vel.Z)
	local prev = st.prevVel
	if dt ~= dt or dt <= 0 or dt > p.maxDt or not finite(v) or not finite(look) then
		AccelLean.reset(st)
		return ZERO_OUT
	end
	if prev == nil or (v - prev).Magnitude > p.snapSpeed then
		AccelLean.reset(st)
		st.prevVel = v
		return ZERO_OUT
	end
	local u = (v - prev) / dt
	st.x, st.dx = AccelLean.filterStep(st.x, st.dx, u, dt, p.freq, p.damp)
	st.prevVel = v
	return AccelLean.read(st.x, look, p)
end

-- The layer as a delta pose for PoseMath.add (joint names from PoseMath.Joints; zero joints left out).
function AccelLean.toPose(o: Out): { [string]: { pitch: number?, roll: number? } }
	local pose: { [string]: { pitch: number?, roll: number? } } = {}
	if o.pitch ~= 0 or o.roll ~= 0 then
		pose.Root = { pitch = o.pitch, roll = o.roll }
	end
	if o.neckPitch ~= 0 or o.neckRoll ~= 0 then
		pose.Neck = { pitch = o.neckPitch, roll = o.neckRoll }
	end
	if o.knees ~= 0 then
		pose.LeftKnee = { pitch = o.knees }
		pose.RightKnee = { pitch = o.knees }
	end
	if o.shoulders ~= 0 then
		pose.LeftShoulder = { pitch = o.shoulders }
		pose.RightShoulder = { pitch = o.shoulders }
	end
	if o.wrists ~= 0 then
		pose.LeftWrist = { pitch = o.wrists }
		pose.RightWrist = { pitch = o.wrists }
	end
	return pose
end

return AccelLean
