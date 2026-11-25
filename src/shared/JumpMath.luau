--!strict
-- JumpMath (T-036, GDD 3.3): pure jump-float math. No Instance / `game` access (unit-tested in Lune).
--
-- Float: while |vertical speed| < w (the float window) a fraction c (Jump.FloatGravityCut) of gravity g is cancelled,
-- so the character hangs near the apex. To keep the apex at the target height (spike reach and block heights are tuned
-- around Jump.MinHeight / MaxHeight) the launch height handed to the Humanoid is lowered by the extra rise the float adds.
--
-- hw = w² / (2g) is the rise from speed w to 0 at full gravity; inside the window the reduced gravity g(1 − c) makes that
-- hw / (1 − c), i.e. hw · c / (1 − c) more (floatExtraHeight). Expected (g 196.2, w 12, c 0.5): extra 0.36697, launch
-- 6.633 / 2.633 for apex 7 / 3, air time 0.642 / 0.450 s.
--
-- T-038: the float is tuned as a time T (Jump.FloatTime): inside the window the character decelerates at g(1 − c), so it
-- spends 2w / (g(1 − c)) there (up and down). windowFromTime inverts that: w = T · g · (1 − c) / 2
-- (T 0.245, g 196.2, c 0.5 -> w 12.01725; T-047 default T 0.49 -> w 24.0345).

local JumpMath = {}

-- c is a fraction of gravity: keep it in [0, MAX_CUT] so 1 − c never reaches 0.
local MAX_CUT = 0.99

local function clampCut(c: number): number
	return math.clamp(c, 0, MAX_CUT)
end

-- T-038: the speed window w whose float (up and down through the apex) lasts `T` seconds.
function JumpMath.windowFromTime(T: number, g: number, c: number): number
	return math.max(T, 0) * math.max(g, 0) * (1 - clampCut(c)) / 2
end

-- Extra rise (studs) the float adds to a launch faster than the window.
function JumpMath.floatExtraHeight(g: number, w: number, c: number): number
	c = clampCut(c)
	if g <= 0 or w <= 0 or c <= 0 then
		return 0
	end
	return w * w / (2 * g) * c / (1 - c)
end

-- Launch height (the Humanoid JumpHeight, i.e. v0 = √(2g·h)) whose floated apex is `target`.
function JumpMath.launchHeight(target: number, g: number, w: number, c: number): number
	c = clampCut(c)
	if g <= 0 or w <= 0 or c <= 0 then
		return target
	end
	local hw = w * w / (2 * g)
	if target > hw / (1 - c) then
		return target - JumpMath.floatExtraHeight(g, w, c)
	end
	-- The whole jump is inside the window: apex = v0² / (2g(1 − c)).
	return target * (1 - c)
end

-- Air time (seconds, flat ground) of a floated jump whose apex is `target`.
function JumpMath.airTime(target: number, g: number, w: number, c: number): number
	if g <= 0 then
		return 0
	end
	c = clampCut(c)
	local v0 = math.sqrt(2 * g * math.max(JumpMath.launchHeight(target, g, w, c), 0))
	local up
	if v0 > w then
		up = (v0 - w) / g + w / (g * (1 - c))
	else
		up = v0 / (g * (1 - c))
	end
	return 2 * up
end

-- R-012 (A-027): the float force is on only once the jump has really launched (a step saw vy > LAUNCH_VY after
-- release) and |vy| is inside the window. Before launch the root is still grounded at vy ~ 0, which would otherwise
-- turn the force on for the launch frame and add ~0.35 studs to the apex.
JumpMath.LAUNCH_VY = 1
function JumpMath.floatOn(launched: boolean, vy: number, w: number): boolean
	return launched and math.abs(vy) < w
end

return JumpMath
