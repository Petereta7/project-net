--!strict
-- PoseStepper (T-169.1): the anime style's held poses ("on twos"), pure so it runs in Lune. T-169.3 wires it into
-- BodyAnimator behind Anim.Style.Anime 0: the final drawn pose of every character goes through `step` once a frame.
--
-- The step clock ticks at Anim.Style.StepRate per second from its origin (the first frame, or the last contact):
--   * on a tick (the first frame at or past origin + k / rate) the held pose is the live pose of that frame (drawn as is);
--   * between ticks the drawn pose is the held pose eased HoldDrift x u of the way to the live pose, u = how far
--     through the step the clock is (0 .. 1). It depends only on the clock and the held pose, never on how many
--     frames ran, so 30 / 60 / 144 fps draw the same pose at the same time (up to one frame of tick lateness);
--   * a contact (set / receive / spike / block / serve) snaps to the live pose that frame and re-phases the clock there,
--     so the contact frame always draws the exact live pose;
--   * StepRate 0 (or less) = off: `step` hands back the live pose itself, untouched.
-- A clock that runs backwards (a replay scrub, a freeze-clock step back) or a changed rate also snaps and re-phases.
-- Cosmetic only: the ball, the camera, the root / character movement and the hitboxes never read it.
--
--     local p = PoseStepper.params()            -- Tune values
--     local st = PoseStepper.new()              -- one per character
--     local drawn, ticked = PoseStepper.step(st, livePose, now, contactThisFrame, p)

local Config = require("./Config")
local PoseMath = require("./PoseMath")
local Tune = require("./Tune")

local PoseStepper = {}

export type Params = { rate: number, drift: number }

export type State = {
	held: PoseMath.Pose?, -- the pose taken on the last tick (nil = nothing yet)
	origin: number, -- the clock's origin (s): ticks fall on origin + k / rate
	index: number, -- the last tick's k
	last: number?, -- the last frame's time (s)
	rate: number, -- the rate the clock was phased at
}

-- Below this, a tick index counts as reached (float error on exact boundaries, e.g. 4 / 60 at 15 Hz).
local EPS = 1e-9

function PoseStepper.params(get: ((string) -> number)?): Params
	local g: (string) -> number = get or Tune.get
	return {
		rate = g("Anim.Style.StepRate"),
		drift = math.clamp(g("Anim.Style.HoldDrift"), 0, 1),
	}
end

-- The Config defaults (no Tune overrides).
function PoseStepper.defaults(): Params
	local style = Config.Anim.Style :: any
	return { rate = style.StepRate, drift = math.clamp(style.HoldDrift, 0, 1) }
end

function PoseStepper.new(): State
	return { held = nil, origin = 0, index = 0, last = nil, rate = 0 }
end

-- Forget the held pose: the next `step` snaps and re-phases.
function PoseStepper.reset(state: State)
	state.held = nil
	state.last = nil
end

-- The clock's position in steps since its origin (k + u).
local function clockOf(state: State, now: number): number
	return (now - state.origin) * state.rate
end

-- This frame's drawn pose for `live` at time `now` (s, any monotonic clock; BodyAnimator's frame time), and whether the
-- clock ticked (snapped) this frame, for T-169.2's smears. `contact` = a touch lands this frame.
function PoseStepper.step(
	state: State,
	live: PoseMath.Pose,
	now: number,
	contact: boolean,
	p: Params
): (PoseMath.Pose, boolean)
	if p.rate <= 0 then
		PoseStepper.reset(state)
		return live, false
	end
	local last = state.last
	if state.held == nil or contact or last == nil or now < last or p.rate ~= state.rate then
		state.held = live
		state.origin = now
		state.index = 0
		state.last = now
		state.rate = p.rate
		return live, true
	end
	state.last = now
	local c = clockOf(state, now)
	local k = math.floor(c + EPS)
	if k > state.index then
		state.held = live
		state.index = k
		return live, true
	end
	local held = state.held :: PoseMath.Pose
	local w = p.drift * math.clamp(c - state.index, 0, 1)
	if w <= 0 then
		return held, false
	end
	return PoseMath.lerpPose(held, live, w), false
end

-- The time of the next tick (s), for rows and T-169.2.
function PoseStepper.nextTick(state: State): number
	return state.origin + (state.index + 1) / math.max(state.rate, 1e-6)
end

return PoseStepper
