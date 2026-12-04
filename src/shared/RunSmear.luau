--!strict
-- RunSmear (T-168.3): the run cycle's smear frames (docs/research/RUN_CYCLE_CLIP.md "Smear VFX"), pure so it runs in
-- Lune. The parts / Beams stand-in until T-170's flipbook sheets: white brush strokes drawn as curved Beams.
--
-- When (RunSmear.frame), on the run cycle's own clock (shared/RunCycle phase, step A on [0, 1), step B on [1, 2)):
--   "switch": for Show s after each step switch (the clip: 1 frame at 30 fps), and on any frame that crossed a switch
--             (so a frame longer than Show still draws it once): arcs around the hips / legs and at the feet;
--   "streak": for StreakLead s before the next switch (the clip: 1 frame earlier, f6 / f14): one arc trailing the
--             step's back leg only (step A: the left leg; step B: the right).
-- Time comes from the phase (seconds per step = StepTime / rate), so any frame rate shows the same window.
--
-- Where (RunSmear.strokes), in world space from the drawn rig (hip joints, foot centres, the root's look / up):
-- each stroke is a cubic Bezier from p0 to p1 whose handles run along t0 / t1 (Beam: Attachment0 at p0 with its Axis
-- = t0, CurveSize0 = c0; Attachment1 at p1 with Axis = t1, CurveSize1 = c1), a circular arc in the leg's swing
-- plane (look / up), sweeping backward (the way the legs pass under the body). Angles are degrees from straight
-- down, forward positive.
--
--     local p = RunSmear.params()
--     local kind, side = RunSmear.frame(prevPhase, phase, wasRunning, running, secPerStep, p)
--     local list = RunSmear.strokes(kind, rig, side, p)   -- {} for "none"

local Config = require("./Config")
local Tune = require("./Tune")

local RunSmear = {}

export type Kind = "none" | "switch" | "streak"
export type Side = "Left" | "Right"

-- One hip arc: radius = Radius x the hip -> foot length (at most the hip's height above the lower foot's centre),
-- around the front (Front true) or back leg's hip.
export type HipArc = { Radius: number, Front: boolean }

export type Params = {
	show: number,
	streakLead: number,
	pad: number,
	minSpan: number,
	hipArcs: { HipArc },
	footRadius: number,
	footFrom: number, -- degrees behind straight down (the arc runs from -footFrom to -footTo)
	footTo: number,
	streakSpan: number,
	widthHead: number,
	widthTail: number,
}

export type Stroke = {
	p0: Vector3,
	p1: Vector3,
	t0: Vector3, -- unit handle direction at p0 (the Beam's Attachment0.Axis)
	t1: Vector3, -- unit handle direction at p1 (Attachment1.Axis; the curve arrives along it)
	c0: number, -- handle lengths (CurveSize0 / CurveSize1), studs
	c1: number,
	w0: number, -- widths at the head (p0) / tail (p1), studs
	w1: number,
}

export type Rig = {
	hipLeft: Vector3,
	hipRight: Vector3,
	footLeft: Vector3,
	footRight: Vector3,
	look: Vector3, -- the root's LookVector
	up: Vector3, -- the root's UpVector
}

-- Beams one character can draw at once: the switch frame's hip arcs + one per foot (the streak is one).
function RunSmear.maxStrokes(p: Params): number
	return #p.hipArcs + 2
end

-- The live parameters (Tune.get, or `get` for tests: path -> number). The hip arc list is Config's (not tunable).
function RunSmear.params(get: ((string) -> number)?): Params
	local g: (string) -> number = get or Tune.get
	return {
		show = g("Anim.Smear.Show"),
		streakLead = g("Anim.Smear.StreakLead"),
		pad = g("Anim.Smear.Pad"),
		minSpan = g("Anim.Smear.MinSpan"),
		hipArcs = Config.Anim.Smear.HipArcs :: { HipArc },
		footRadius = g("Anim.Smear.FootRadius"),
		footFrom = g("Anim.Smear.FootFrom"),
		footTo = g("Anim.Smear.FootTo"),
		streakSpan = g("Anim.Smear.StreakSpan"),
		widthHead = g("Anim.Smear.WidthHead"),
		widthTail = g("Anim.Smear.WidthTail"),
	}
end

-- The Config defaults (no Tune overrides).
function RunSmear.defaults(): Params
	return RunSmear.params(function(path: string): number
		local node: any = Config
		for part in string.gmatch(path, "[^%.]+") do
			node = node[part]
		end
		return node :: number
	end)
end

-- R-189: true on the frame the run crosses into its other step (it played last frame too and the step changed).
function RunSmear.crossed(prevPhase: number, phase: number, wasRunning: boolean): boolean
	local step = if (phase % 2) >= 1 then 1 else 0
	return wasRunning and (if (prevPhase % 2) >= 1 then 1 else 0) ~= step
end

-- The smear this frame. prevPhase / wasRunning = last frame's run phase and whether the Run hold played; phase /
-- running = this frame's; armed (R-189) = the run has crossed a step since it was entered (a run start, phase 0, is
-- not a step switch); secPerStep = seconds per step at this frame's speed (RunCycle StepTime / rate). Returns the
-- kind and, for "streak", the trailing (back) leg's side; for "switch", the new step's front leg's side.
function RunSmear.frame(
	prevPhase: number,
	phase: number,
	wasRunning: boolean,
	running: boolean,
	armed: boolean,
	secPerStep: number,
	p: Params
): (Kind, Side?)
	if not running then
		return "none", nil
	end
	local q = phase % 2
	local step = if q >= 1 then 1 else 0
	local u = q - step
	-- step A (0) has the right leg forward, the left leg trailing; step B mirrors it
	local front: Side = if step == 0 then "Right" else "Left"
	local back: Side = if step == 0 then "Left" else "Right"
	local crossed = RunSmear.crossed(prevPhase, phase, wasRunning)
	if crossed or (armed and u * secPerStep < p.show) then
		return "switch", front
	end
	if (1 - u) * secPerStep <= p.streakLead then
		return "streak", back
	end
	return "none", nil
end

-- Signed angle (degrees, forward positive) of `v` from straight down, in the look / up plane.
function RunSmear.legAngle(v: Vector3, look: Vector3, up: Vector3): number
	return math.deg(math.atan2(v:Dot(look), -v:Dot(up)))
end

-- The point at angle `a` (degrees from straight down, forward positive), radius r around `centre`.
function RunSmear.arcPoint(centre: Vector3, r: number, a: number, look: Vector3, up: Vector3): Vector3
	local rad = math.rad(a)
	return centre + (look * math.sin(rad) - up * math.cos(rad)) * r
end

-- The circular arc from angle `from` to `to` (degrees, from > to: sweeping backward), radius r around `centre`, as a
-- Bezier stroke (handles 4/3 tan(span / 4) r: the standard circle fit, within 0.03 % of r up to 90 degrees).
function RunSmear.arc(
	centre: Vector3,
	r: number,
	from: number,
	to: number,
	look: Vector3,
	up: Vector3,
	w0: number,
	w1: number
): Stroke
	local function tangent(a: number): Vector3
		-- d/da of arcPoint is (look cos a + up sin a) r; sweeping toward smaller a reverses it
		local rad = math.rad(a)
		return -(look * math.cos(rad) + up * math.sin(rad))
	end
	local span = math.rad(math.abs(from - to))
	local handle = 4 / 3 * math.tan(span / 4) * r
	return {
		p0 = RunSmear.arcPoint(centre, r, from, look, up),
		p1 = RunSmear.arcPoint(centre, r, to, look, up),
		t0 = tangent(from),
		t1 = tangent(to),
		c0 = handle,
		c1 = handle,
		w0 = w0,
		w1 = w1,
	}
end

-- The strokes for `kind` on `rig`. side = what RunSmear.frame returned (the trailing leg for "streak").
function RunSmear.strokes(kind: Kind, rig: Rig, side: Side?, p: Params): { Stroke }
	local out: { Stroke } = {}
	if kind == "none" then
		return out
	end
	local look, up = rig.look, rig.up
	local legL, legR = rig.footLeft - rig.hipLeft, rig.footRight - rig.hipRight
	local aL, aR = RunSmear.legAngle(legL, look, up), RunSmear.legAngle(legR, look, up)
	if kind == "streak" then
		-- one arc behind the trailing foot, from the leg's own angle backward, at the leg's length
		local hip = if side == "Right" then rig.hipRight else rig.hipLeft
		local leg = if side == "Right" then legR else legL
		local a = if side == "Right" then aR else aL
		table.insert(
			out,
			RunSmear.arc(hip, leg.Magnitude, a, a - p.streakSpan, look, up, p.widthHead, p.widthTail)
		)
		return out
	end
	-- "switch": arcs around the hips spanning both legs' swing (front leg's angle + Pad down to the back leg's - Pad),
	-- then one small arc behind each foot
	local frontIsLeft = aL >= aR
	local from = math.max(aL, aR) + p.pad
	local to = math.min(aL, aR) - p.pad
	if from - to < p.minSpan then
		local mid = (from + to) / 2
		from, to = mid + p.minSpan / 2, mid - p.minSpan / 2
	end
	-- a hip arc's lowest point stays at or above the lower foot's centre (the floor is below it): radius <= the hip's
	-- height above that foot, since the running hips sit lower than a standing leg's length
	local lowFoot = math.min(rig.footLeft:Dot(up), rig.footRight:Dot(up))
	for _, arc in p.hipArcs do
		local useLeft = (arc.Front == frontIsLeft)
		local hip = if useLeft then rig.hipLeft else rig.hipRight
		local length = (if useLeft then legL else legR).Magnitude
		local r = math.min(length * arc.Radius, hip:Dot(up) - lowFoot)
		table.insert(out, RunSmear.arc(hip, r, from, to, look, up, p.widthHead, p.widthTail))
	end
	for _, foot in { rig.footLeft, rig.footRight } do
		table.insert(
			out,
			RunSmear.arc(foot, p.footRadius, -p.footFrom, -p.footTo, look, up, p.widthHead * 0.6, p.widthTail)
		)
	end
	return out
end

return RunSmear
