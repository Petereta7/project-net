--!strict
-- T-088: which of Roblox's default locomotion tracks (the R15 `Animate` script's idle / walk / run / jump / fall) a
-- practice bot plays, with the Animate script's own thresholds, so bots move with the same animation set as players.
-- Pure: BotLocomotion (client) feeds it the bot's observed velocity (PoseMath.observedVelocity) and NetBotAir.
--
-- Animate (R15, `onRunning`): speed > 0.75 x heightScale -> the "walk" set at playback speed / 16, else idle.
-- `setRunSpeed` blends walk and run: runSpeed = (speed / 16) x 1.25 / heightScale; walk alone up to 0.5, a linear
-- cross-fade to run alone at 1 (both at timewarp 1 inside the fade), walk at runSpeed / 0.5 and run at runSpeed / 1
-- outside it. Airborne: jump while rising, fall while descending (Animate plays jump on Jumping, fall on Freefall).

local LocomotionMath = {}

export type State = "Idle" | "Walk" | "Run" | "Jump" | "Fall"
export type Blend = { walkWeight: number, runWeight: number, walkSpeed: number, runSpeed: number }

LocomotionMath.IDLE_SPEED = 0.75 -- studs/s (x heightScale): Animate's onRunning threshold
LocomotionMath.SPEED_SCALE = 16 -- Animate: setAnimationSpeed(speed / 16)
LocomotionMath.ROOT_MOTION = 1.25 -- Animate rootMotionCompensation: speed x 1.25 / heightScale
LocomotionMath.WALK_NORM = 0.5 -- Animate setRunSpeed: normalizedWalkSpeed
LocomotionMath.RUN_NORM = 1 -- Animate setRunSpeed: normalizedRunSpeed
LocomotionMath.MIN_WEIGHT = 0.0001 -- Animate: smallButNotZero (a track keeps playing at a near-zero weight)

local function scaleOf(heightScale: number?): number
	return math.max(heightScale or 1, 1e-3)
end

-- The Animate blend inputs for a ground speed (studs/s).
function LocomotionMath.runSpeed(speed: number, heightScale: number?): number
	return (speed / LocomotionMath.SPEED_SCALE) * LocomotionMath.ROOT_MOTION / scaleOf(heightScale)
end

-- (state, playbackSpeed). playbackSpeed = speed / 16 on the ground while moving (Animate's AdjustSpeed), else 1.
-- "Walk" while the walk track carries more weight than the run track, "Run" from the cross-fade's midpoint up.
function LocomotionMath.state(
	speed: number,
	airborne: boolean,
	vy: number,
	heightScale: number?
): (State, number)
	if airborne then
		return if vy > 0 then "Jump" else "Fall", 1
	end
	if speed <= LocomotionMath.IDLE_SPEED * scaleOf(heightScale) then
		return "Idle", 1
	end
	local mid = (LocomotionMath.WALK_NORM + LocomotionMath.RUN_NORM) / 2
	local s: State = if LocomotionMath.runSpeed(speed, heightScale) < mid then "Walk" else "Run"
	return s, speed / LocomotionMath.SPEED_SCALE
end

-- Animate's setRunSpeed as four numbers (walkWeight, runWeight, walkSpeed, runSpeed), no table (T-139 suspect 10:
-- BotLocomotion calls it per bot per frame).
function LocomotionMath.blendValues(speed: number, heightScale: number?): (number, number, number, number)
	local rs = LocomotionMath.runSpeed(speed, heightScale)
	local w, r = LocomotionMath.WALK_NORM, LocomotionMath.RUN_NORM
	local tiny = LocomotionMath.MIN_WEIGHT
	if rs <= w then
		return 1, tiny, rs / w, rs / r
	elseif rs < r then
		local fade = (rs - w) / (r - w)
		return 1 - fade, fade, 1, 1
	end
	return tiny, 1, rs / w, rs / r
end

-- Animate's setRunSpeed: track weights and timewarps of the walk / run pair at this ground speed.
function LocomotionMath.blend(speed: number, heightScale: number?): Blend
	local ww, rw, wsp, rsp = LocomotionMath.blendValues(speed, heightScale)
	return { walkWeight = ww, runWeight = rw, walkSpeed = wsp, runSpeed = rsp }
end

-- T-139 suspect 10: AdjustWeight(w, fade) on a track whose fade has already finished at w (target = current = w) is
-- a no-op, so the per-frame call is skipped then. Anything else (a new weight, a fade still running) calls it as before.
function LocomotionMath.weightSettled(target: number, current: number, w: number): boolean
	return target == w and current == w
end

return LocomotionMath
