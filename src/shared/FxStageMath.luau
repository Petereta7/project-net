--!strict
-- T-269 FxStageMath: the pure parts of FxStage (client, Studio only), the stage that serves a ball and fires any touch
-- at any grade on demand so lane A can film every effect in the real game (the vfx-designer film loop).
--
--   * KINDS: the stage kinds (Spike, JumpServe, FloatServe, Set, Receive, Dig, Dive, Block, Feint) -> the touch kind
--     the real path sends, the Impact kind the views draw, the incoming ball's kind (so RallyAudio.isServeTouch makes a
--     spike off a JumpToss the jump serve and a plain spike stays a spike) and the grades the stage accepts.
--   * plan: one touch on a fixed court spot (side A; `mirror` = the same touch on side B, the remote toucher's spot): the
--     incoming ball (solveLaunch from `from` into the contact, the incoming kind's ball feel), the contact time and the
--     outgoing path from the REAL builders (TouchMath.buildSpike / buildServe / buildSet / buildReceive / buildDive /
--     buildBlock / buildFeint, error 0, power 1), the requested grade passed through unchanged, and the tier the own
--     view will draw (FeedbackMath.impactTier: what the film should show).
--   * cameraCFrame: the fixed presets `side10` / `side30` / `side60` (a viewer 10 / 30 / 60 studs off the contact,
--     square to the ball's flight, level), `top` (straight down); `own` = nil (the real shoulder camera). T-270:
--     `floor` / `floor_noball` (look-dev, nobody's game view): ON the ball's outgoing path where its centre is FLOOR_EYE
--     up, looking straight back up the path, so the ball comes head-on; `floor_noball` also hides the ball (hidesBall).
--   * retime: a plan's path moved onto the game clock (same p0 / v0 / feel).
--   * schedule: a sequence's start and contact times (each touch starts `gap` after the previous contact).
--   * remoteStage: the Impact publish a remote touch gets (ContactFeedback's onTrajectory remote branch, verbatim).
--   * allowed: the bridge's gate, DebugGate's rule (Studio, or the engine-test attribute exactly true).
-- The stage's layout numbers (spots, heights, flight times) are debug tooling, not gameplay: they live here.
--   * netWarning (R-247): the print when a touch's outgoing path is planned into the net / tape / antenna.

local BallSim = require("./BallSim")
local FeedbackMath = require("./FeedbackMath")
local Trajectory = require("./Trajectory")
local TouchMath = require("./TouchMath")
local Types = require("./Types")

local FxStageMath = {}

export type Kind = {
	touch: Types.TouchKind, -- what the real path sends / predicts
	impact: string, -- the Impact kind the views draw
	incoming: Types.TouchKind, -- the incoming ball's kind (the drawn path before the touch)
	grades: { string }, -- accepted grades, the first is the default ("" = ungraded)
}

-- The stage kinds. JumpServe = a Spike off a JumpToss (isServeTouch -> FeedbackMath.impactKind "JumpServe"); a plain
-- Spike comes off a Set so it stays a spike. Dig = a Receive drawn with the Dig rows (no live path names a "Dig" yet).
FxStageMath.KINDS = {
	Spike = { touch = "Spike", impact = "Spike", incoming = "Set", grades = { "perfect", "good", "late" } },
	JumpServe = {
		touch = "Spike",
		impact = "JumpServe",
		incoming = "JumpToss",
		grades = { "perfect", "good", "late" },
	},
	FloatServe = { touch = "Serve", impact = "Serve", incoming = "Toss", grades = { "" } },
	Set = { touch = "Set", impact = "Set", incoming = "Receive", grades = { "perfect", "good" } },
	Receive = {
		touch = "Receive",
		impact = "Receive",
		incoming = "Serve",
		grades = { "perfect", "good", "late" },
	},
	Dig = { touch = "Receive", impact = "Dig", incoming = "Spike", grades = { "perfect", "good", "late" } },
	Dive = { touch = "Dive", impact = "Dive", incoming = "Spike", grades = { "" } },
	Block = { touch = "Block", impact = "Block", incoming = "Spike", grades = { "stuff", "soft" } },
	Feint = { touch = "Feint", impact = "Feint", incoming = "Set", grades = { "" } },
} :: { [string]: Kind }

-- Every stage kind in film order (the default `sequence` list).
FxStageMath.ORDER =
	{ "Spike", "JumpServe", "FloatServe", "Set", "Receive", "Dig", "Dive", "Block", "Feint" } :: { string }

FxStageMath.PRESETS = { "own", "side10", "side30", "side60", "top", "floor", "floor_noball" } :: { string }

-- T-270: the floor camera's lens height (studs above the floor, the vfx-designer skill's Cameras.P.FloorEye) and the
-- fallback distance along the flight when there is no path to follow (the skill's 30).
FxStageMath.FLOOR_EYE = 1.5
FxStageMath.FLOOR_FALLBACK = 30

FxStageMath.DEFAULT_GAP = 1.2 -- s between one contact and the next touch's start

-- Layout (side A = -X, facing +X toward the net). `stand` = the toucher's floor spot, `contact` = the ball's contact point
-- (floor-relative), `from` = where the incoming ball leaves, `flight` = its time to the contact, `aim` = the default aim.
-- R-247: every crossing kind (Spike, JumpServe, FloatServe, Feint) passes x = 0 at >= NetHeight + Ball.Diameter / 2 + 0.5
-- and lands IN (FxStage269 row 13). Spike contact 9.5 -> 13.0 (`from` +3.5; crosses at 12.00, bar 11.84); JumpServe
-- 10 -> 18 (`from` +8, the aim kept; crosses at 13.41, lands x 51.0; the real full-jump contact is BotBrain.fullHitY()
-- 18.75): at 14 no aim both cleared the bar and landed in (-0.04 lands 61.9, out; -0.05 crosses 11.54).
type Layout = { stand: Vector3, contact: Vector3, from: Vector3, flight: number, aim: Vector3 }
local LAYOUT: { [string]: Layout } = {
	Spike = {
		stand = Vector3.new(-3, 0, 0),
		contact = Vector3.new(-2.2, 13.0, 0),
		from = Vector3.new(-5, 10.5, 6),
		flight = 0.9,
		aim = Vector3.new(1, -0.45, 0.15),
	},
	JumpServe = {
		stand = Vector3.new(-31, 0, 0),
		contact = Vector3.new(-30.2, 18, 0),
		from = Vector3.new(-30.2, 13, 0),
		flight = 0.7,
		aim = Vector3.new(1, -0.12, 0),
	},
	FloatServe = {
		stand = Vector3.new(-31, 0, 0),
		contact = Vector3.new(-30.4, 7, 0),
		from = Vector3.new(-30.4, 4.5, 0),
		flight = 0.6,
		aim = Vector3.new(1, 0.2, 0),
	},
	Set = {
		stand = Vector3.new(-2, 0, 4),
		contact = Vector3.new(-2, 6.8, 4),
		from = Vector3.new(-12, 3.5, -2),
		flight = 1.1,
		aim = Vector3.new(0.2, 0.55, -1),
	},
	Receive = {
		stand = Vector3.new(-14, 0, 0),
		contact = Vector3.new(-13.2, 3.4, 0),
		from = Vector3.new(14, 8, 2),
		flight = 1.2,
		aim = Vector3.new(1, 0.6, 0),
	},
	Dig = {
		stand = Vector3.new(-12, 0, 3),
		contact = Vector3.new(-11.3, 2.6, 3),
		from = Vector3.new(1, 10, 0),
		flight = 0.4,
		aim = Vector3.new(1, 0.7, -0.2),
	},
	Dive = {
		stand = Vector3.new(-12, 0, -3),
		contact = Vector3.new(-10.5, 1, -3),
		from = Vector3.new(1, 10, 0),
		flight = 0.45,
		aim = Vector3.new(1, 0.5, 0),
	},
	Block = {
		stand = Vector3.new(-1.3, 0, 0),
		contact = Vector3.new(-0.5, 9.6, 0),
		from = Vector3.new(3, 11, 0),
		flight = 0.12,
		aim = Vector3.new(1, 0, 0),
	},
	Feint = {
		stand = Vector3.new(-3, 0, -3),
		contact = Vector3.new(-2.2, 9.5, -3),
		from = Vector3.new(-5, 7, 3),
		flight = 0.9,
		aim = Vector3.new(1, -0.3, 0.2),
	},
}

local FACING = Vector3.new(1, 0, 0) -- side A faces +X
-- A-274: the Block root heights (floor-relative). Soft = a standing root (the contact 9.6 is in the box's top wipe
-- band); stuff = the root this far below the contact (box centre = root + 0.2 up, so the contact sits 1.0 above the
-- centre: inside the box, under the 1-stud wipe band).
local BLOCK_SOFT_ROOT_Y = 3
local BLOCK_STUFF_ROOT_DROP = 1.2
-- R-250: the Block grades raised by this much (studs): the contact and the incoming `from` go up together and the root
-- follows (stuff: contact.Y - BLOCK_STUFF_ROOT_DROP; soft: BLOCK_SOFT_ROOT_Y + the raise), so A-274's geometry and the
-- incoming velocity stay the same. At 0 the incoming spike passes x = 0 at 9.85 (through the tape: the bar is
-- NetHeight + Ball.Diameter / 2 = 11.34) and the stuff is planned into the net at y 9.28. Each value = the first 0.1
-- step where the incoming crosses x = 0 at >= the bar, the outgoing path has no net / tape / antenna event and lands on
-- its side (stuff: the hitter's, soft: ours) and blockOutcome still reads the grade, + 0.3: stuff 2.1 + 0.3 (contact
-- 12.0, root 10.8, inside the standing block jump; incoming crosses at 12.25), soft 1.5 + 0.3 (contact 11.4, root 4.8;
-- incoming crosses at 11.65). The search table is in STATUS-C (R-250).
local BLOCK_RAISE: { [string]: number } = { stuff = 2.4, soft = 1.8 }

export type Opts = {
	speed: number?, -- the outgoing speed (studs/s); nil = the builder's own
	from: Vector3?, -- where the incoming ball leaves (side A coordinates, before the mirror)
	aim: Vector3?, -- the aim (side A coordinates, before the mirror)
	mirror: boolean?, -- the same touch on side B (the remote toucher's spot)
}

export type Plan = {
	kind: string, -- the stage kind
	touch: Types.TouchKind,
	impact: string,
	incomingKind: Types.TouchKind,
	grade: string?, -- passed through unchanged (nil = ungraded)
	stand: CFrame, -- the toucher's floor spot, facing the net
	incoming: Trajectory.Trajectory, -- t0 = 0
	contactT: number, -- the incoming path's time at the contact
	outgoing: Trajectory.Trajectory, -- t0 = contactT
	tier: string?, -- the row the own view draws (FeedbackMath.impactTier), nil = no row
}

local function mirrored(v: Vector3, on: boolean): Vector3
	return if on then Vector3.new(-v.X, v.Y, -v.Z) else v
end

-- The grade the stage uses for `kind`: `grade` if the kind accepts it, the kind's default if nil; error otherwise.
function FxStageMath.gradeFor(kind: string, grade: string?): string?
	local k = FxStageMath.KINDS[kind]
	assert(k ~= nil, `FxStage: unknown kind {kind}`)
	local want = grade or k.grades[1]
	for _, g in k.grades do
		if g == want then
			return if g == "" then nil else g
		end
	end
	error(`FxStage: {kind} takes grade {table.concat(k.grades, " / ")}, not {tostring(grade)}`)
end

-- One staged touch (see the header). Pure: the same inputs give the same paths.
function FxStageMath.plan(kind: string, grade: string?, opts: Opts?): Plan
	local o: Opts = opts or {}
	local k = FxStageMath.KINDS[kind]
	assert(k ~= nil, `FxStage: unknown kind {kind}`)
	local g = FxStageMath.gradeFor(kind, grade)
	local lay = LAYOUT[kind]
	local m = o.mirror == true
	-- R-250: a Block is raised per grade (the contact, the default `from` and the root together)
	local raise = if kind == "Block" then BLOCK_RAISE[g :: string] or 0 else 0
	local up = Vector3.new(0, raise, 0)
	local contact = mirrored(lay.contact + up, m)
	local from = mirrored(o.from or (lay.from + up), m)
	local aim = mirrored((o.aim or lay.aim).Unit, m)
	local facing = mirrored(FACING, m)
	local standPos = mirrored(lay.stand, m)
	local stand = CFrame.lookAt(standPos, standPos + facing)

	local gi, ki = BallSim.feelFor(k.incoming)
	local incoming =
		Trajectory.new(from, BallSim.solveLaunch(from, contact, lay.flight, gi, ki), 0, nil, gi, ki)
	local t = lay.flight
	local side = if m then 1 else -1
	local out: Trajectory.Trajectory
	if k.touch == "Spike" then
		out = TouchMath.buildSpike(incoming, t, aim, 1, 1)
	elseif k.touch == "Serve" then
		out = TouchMath.buildServe(incoming, t, facing, aim, side, 1)
	elseif k.touch == "Set" then
		out = TouchMath.buildSet(incoming, t, facing, aim, false, 1, 1)
	elseif k.touch == "Receive" then
		out = TouchMath.buildReceive(incoming, t, facing, aim, 1, 0, 1)
	elseif k.touch == "Dive" then
		out = TouchMath.buildDive(incoming, t, side)
	elseif k.touch == "Block" then
		-- A-274: the grade is made by the geometry, so the stage runs the match's own judge (blockOutcome on the drawn
		-- ball). Soft: the standing root, the contact above the hands -> buildBlock's wipe (up, over to our side).
		-- Stuff: the root at the top of the block jump, the contact mid-box below the wipe band -> blockVelocity sends
		-- the ball down along the facing, onto the hitter's side.
		local rootY = if g == "stuff" then contact.Y - BLOCK_STUFF_ROOT_DROP else BLOCK_SOFT_ROOT_Y + raise
		out = TouchMath.buildBlock(incoming, t, stand + Vector3.new(0, rootY, 0), 1, 1, "Spike")
	else
		out = TouchMath.buildFeint(incoming, t, facing, aim, nil)
	end
	if o.speed ~= nil and o.speed > 0 and out.v0.Magnitude > 1e-6 then
		out = Trajectory.new(out.p0, out.v0.Unit * o.speed, out.t0, out.curves, out.gravity, out.drag)
	end
	local tier = FeedbackMath.impactTier(k.impact, out.v0.Magnitude, g, true, 0, false)
	return {
		kind = kind,
		touch = k.touch,
		impact = k.impact,
		incomingKind = k.incoming,
		grade = g,
		stand = stand,
		incoming = incoming,
		contactT = t,
		outgoing = out,
		tier = if tier then tier.tier else nil,
	}
end

-- R-247 item 3: the line FxStage prints when a touch's outgoing path is planned into the net (BallSim.plan's netPos), the
-- tape (tapePos) or an antenna (faultPos), the first event in flight order; nil = a clean path. The defaults clear the
-- net (rows); a `from` / `aim` / `speed` override may not, so A sees it before filming.
function FxStageMath.netWarning(kind: string, outgoing: Trajectory.Trajectory): string?
	local pl = BallSim.plan(outgoing)
	local what, pos = nil :: string?, nil :: Vector3?
	if pl.faultPos then
		what, pos = "antenna", pl.faultPos
	elseif pl.netPos then
		what, pos = "net", pl.netPos
	elseif pl.tapePos then
		what, pos = "tape", pl.tapePos
	end
	if what == nil or pos == nil then
		return nil
	end
	return string.format(
		"[NET] FxStage %s: the outgoing path hits the %s at (%.2f, %.2f, %.2f)",
		kind,
		what,
		pos.X,
		pos.Y,
		pos.Z
	)
end

-- `traj` moved in time to start at `t0` (the same path: FxStage draws a plan on the game clock).
function FxStageMath.retime(traj: Trajectory.Trajectory, t0: number): Trajectory.Trajectory
	return Trajectory.new(traj.p0, traj.v0, t0, traj.curves, traj.gravity, traj.drag)
end

-- A camera preset at a touch: `contact` = the contact point, `out` = the ball's outgoing velocity (its flat part sets
-- the side). side<d> = level, d studs off the contact square to the flight (on the +right of the flight), looking at the
-- contact; top = 30 studs straight above, looking down (up = the flight). `own` (or unknown) = nil: the real camera.
-- T-270 floor / floor_noball: on `path` (the outgoing trajectory) where the ball's centre comes down to FLOOR_EYE,
-- looking back along -velocity there (the ball arrives dead centre). No path: the straight line along `out` (if it
-- goes down), else FLOOR_FALLBACK studs along the flat flight at eye height looking back at the contact.
function FxStageMath.cameraCFrame(
	preset: string,
	contact: Vector3,
	out: Vector3,
	path: Trajectory.Trajectory?
): CFrame?
	local flat = Vector3.new(out.X, 0, out.Z)
	local along = if flat.Magnitude > 1e-6 then flat.Unit else FACING
	local right = along:Cross(Vector3.yAxis) -- level, square to the flight
	local d = if preset == "side10"
		then 10
		elseif preset == "side30" then 30
		elseif preset == "side60" then 60
		else nil
	if d then
		return CFrame.lookAt(contact + right * d, contact)
	elseif preset == "top" then
		return CFrame.lookAt(contact + Vector3.yAxis * 30, contact, along)
	elseif preset == "floor" or preset == "floor_noball" then
		local eye = FxStageMath.FLOOR_EYE
		local t = if path and contact.Y > eye then FxStageMath.timeAtEye(path, eye) else nil
		if path and t then
			local pos = Trajectory.positionAt(path, t)
			local v = Trajectory.velocityAt(path, t)
			if v.Magnitude > 1e-6 then
				return CFrame.lookAt(pos, pos - v.Unit)
			end
		end
		if out.Y < -1e-3 and out.Magnitude > 1e-6 and contact.Y > eye then
			local look = out.Unit
			local pos = contact + look * ((contact.Y - eye) / -look.Y)
			return CFrame.lookAt(pos, pos - look)
		end
		local pos = contact + along * FxStageMath.FLOOR_FALLBACK + Vector3.new(0, eye - contact.Y, 0)
		return CFrame.lookAt(pos, contact)
	end
	return nil
end

-- T-270: the first time after the path's apex (or its start) that the ball's centre is down to `eye` (positionAt, so
-- the curves count). Bisection to 1e-9 s; nil if it never gets there within 20 s.
function FxStageMath.timeAtEye(path: Trajectory.Trajectory, eye: number): number?
	local lo = math.max(path.t0, Trajectory.apexTime(path))
	if Trajectory.positionAt(path, lo).Y <= eye then
		return lo
	end
	local step = 0.05
	local hi = lo + step
	while Trajectory.positionAt(path, hi).Y > eye do
		lo = hi
		step *= 2
		hi = lo + step
		if hi - path.t0 > 20 then
			return nil
		end
	end
	for _ = 1, 60 do
		local m = (lo + hi) / 2
		if Trajectory.positionAt(path, m).Y > eye then
			lo = m
		else
			hi = m
		end
	end
	return hi
end

-- T-270: the presets that hide the ball (the effect alone, head-on).
function FxStageMath.hidesBall(preset: string): boolean
	return preset == "floor_noball"
end

-- A sequence's times from its start: entry i starts at `gap` after contact i - 1 (the first at 0) and its contact is
-- `leads[i]` (its plan's contactT) later. Returns the starts and the contacts.
function FxStageMath.schedule(leads: { number }, gap: number?): ({ number }, { number })
	local g = gap or FxStageMath.DEFAULT_GAP
	local starts, contacts = {}, {}
	local at = 0
	for i, lead in leads do
		if i > 1 then
			at = contacts[i - 1] + g
		end
		starts[i] = at
		contacts[i] = at + lead
	end
	return starts, contacts
end

-- The Impact a remote touch publishes (ContactFeedback onTrajectory's remote branch): stage "remote", no grade (the
-- speed rows), the predict layers, the public perfect marker from the touch's `perfect` flag.
export type RemoteStage = {
	stage: "remote",
	kind: string,
	grade: string?,
	layers: FeedbackMath.Layers,
	perfect: boolean,
}
function FxStageMath.remoteStage(kind: string, grade: string?): RemoteStage
	local k = FxStageMath.KINDS[kind]
	assert(k ~= nil, `FxStage: unknown kind {kind}`)
	return {
		stage = "remote",
		kind = k.impact,
		grade = nil,
		layers = FeedbackMath.confirmLayers("predict"),
		perfect = FxStageMath.gradeFor(kind, grade) == "perfect",
	}
end

-- The bridge's gate (DebugGate.allowed, which lives on the server): Studio, or the engine-test attribute exactly true.
function FxStageMath.allowed(isStudio: boolean, engineAttribute: unknown): boolean
	return isStudio == true or engineAttribute == true
end

-- R-240 item 1: the stage gives itself the practice ball without SelfToss.press's gate, so it refuses the same world
-- states that would draw a ball in two places: the match ball's server path in flight (TossPractice would replace the
-- drawn match ball) and our character holding the serve ball (checkPractice ends the practice the next frame). nil = go.
export type StageWorld = { ballLive: boolean, holdingServe: boolean }

function FxStageMath.refusal(w: StageWorld): string?
	if w.ballLive then
		return "match ball live"
	elseif w.holdingServe then
		return "holding the serve ball"
	end
	return nil
end

-- T-271 item 3: the lab parks the match. Workspace attribute NetFxLab exactly true, honoured only where the debug
-- bridges are (Studio, or the engine-test attribute: a live game server never parks by a stray attribute). While it is
-- on, the server refuses every mode that would put a match ball in the air (bots modes with bots, any ball-machine mode
-- but Off) and turns a running one Off when it is set, so FxStage is never refused for "match ball live". The dummies
-- (FxStage's remote stand-in) stay allowed.
FxStageMath.LAB_ATTRIBUTE = "NetFxLab"

function FxStageMath.labOn(isStudio: boolean, engineAttribute: unknown, labAttribute: unknown): boolean
	return FxStageMath.allowed(isStudio, engineAttribute) and labAttribute == true
end

-- May the server switch to `requested` now? kind "opponents" (BotService: Off / Dummies / Bots1 / Bots3 / Bots6) or
-- "machine" (PracticeService's modes). Not parked: always.
function FxStageMath.parkAllows(parked: boolean, kind: string, requested: string): boolean
	if not parked or requested == "Off" then
		return true
	end
	return kind == "opponents" and requested == "Dummies"
end

-- T-271 item 3: FxStage `step { e }`'s argument. nil = resume (the effect clocks run on from where they were pinned);
-- a number in [0, maxLife] = pin every FxKit effect clock at e s since its contact (past maxLife the kit's safety stop
-- would end the effect). Returns (e, nil) or (nil, error); resume is (nil, nil).
function FxStageMath.stepArg(e: unknown, maxLife: number): (number?, string?)
	if e == nil then
		return nil, nil
	end
	if type(e) ~= "number" or e ~= e or e < 0 or e > maxLife then
		return nil, `step: e must be a number in [0, {maxLife}] s (or nil to resume)`
	end
	return e, nil
end

-- T-271 (A-283): FxStage `snapshot { frames? }`'s frames (60 fps frame numbers since the contact; README §4's default
-- f0 / f6 / f12 / f24). Each a whole number in [0, maxLife x 60]; nil = the default. Returns (frames, nil) or
-- (nil, error).
FxStageMath.SNAPSHOT_FRAMES = { 0, 6, 12, 24 }

function FxStageMath.snapshotFrames(frames: unknown, maxLife: number): ({ number }?, string?)
	if frames == nil then
		return table.clone(FxStageMath.SNAPSHOT_FRAMES), nil
	end
	local why = `snapshot: frames must be a list of whole 60 fps frames in [0, {maxLife * 60}]`
	if type(frames) ~= "table" then
		return nil, why
	end
	local list = frames :: { any }
	if #list == 0 then
		return nil, why
	end
	local out: { number } = {}
	for i, f in list do
		if
			type(i) ~= "number"
			or type(f) ~= "number"
			or f ~= f
			or f < 0
			or f > maxLife * 60
			or f % 1 ~= 0
		then
			return nil, why
		end
		out[i] = f
	end
	return out, nil
end

return FxStageMath
