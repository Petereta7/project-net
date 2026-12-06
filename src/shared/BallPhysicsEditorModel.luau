--!strict
-- T-135 slice 2: the pure half of the Ball Physics editor's window (BallPhysicsController). No Instance / `game` access.
-- The physics half (sliders -> Tune paths, the demo shot, the flight, the drawn line, Export) is shared/BallPhysicsEdit.
--
-- * decide(open, event, ctx): HitboxEditorModel.decide's table plus one rule: it never opens while another camera
--   tool (the hitbox editor) holds the camera.
-- * cameraFor(mode, view, speed): the free camera's start. "Baseline" = behind side A's baseline looking down the court
--   at the contact (the human's words: "looking at the player spike from the baseline"); "Behind" = close behind the
--   stand-in; "Side" = outside the -Z sideline, square to the flight.
-- * rootFor(mode, yaw): where the stand-in (the owner's own character, anchored and posed as the hitbox editor does)
--   stands so its posed hands are at the mode's contact, facing the aim's flat direction.
-- * demoAt(flight, t, incoming?): the demo loop. hold (the ball waits at the contact, or the Receive's served ball flies
--   in) -> fly (the ball follows the flight, BallPhysicsEdit.positionAt) -> rest (at the landing) -> repeat.
-- * poseFor(mode, phase): the held pose per phase (the cocked arm then the action, set hands then the extension, the
--   stance then the forearm contact).
-- * fraction / valueAt / sliderText: a slider bar's maths (linear, clamped).
-- * merge(pending, changes): a drag's queued Tune.set requests, one per path, the latest value winning, first-seen order.
-- * summary(flight, contact): the readout under the sliders (time, distance, speed left, where it lands, in / out).
-- * resetRequests(paths, isChanged, inFlight) / dropPaths(pending, paths): Reset mode (R-183): a {reset = path} for every
--   path the server's echo shows changed or that has a value on its way; the drag queue's entries for those paths go.
--   Pacing and re-sends are shared/TuneSync's.
-- * T-143 slice 2, the handles: handles(mode, flight) (ball / landing / peak / time and where they are), pick (the
--   handle under a mouse ray), dragTarget (mouse ray -> the solver's target: a floor point, an apex height, a point on
--   the aim sphere, a flight time), nearestTime (the line's time nearest a ray), rayPlane / raySphere, undoPush /
--   undoRequests (Ctrl+Z), sections(advanced) (the simple panel vs Advanced), dragNote (the readout's "max").
-- * T-146, the look height: LOOK_PRESETS / presetPitch / defaultPitch / lookPitch (the demo pitch, clamped to the bar),
--   lookText (the readout's look line), compareFlights ("Show other looks": the same shot at each CompareLooks pitch).
-- * T-156, heights and seconds: touchFacts / chargeLines / factsText / chargeText (the Tap and Full lines: apex in studs
--   and bodies, time to the top, back down to the contact height and how far out), ballText ("The ball (every
--   touch)": the global speed and each touch's effective gravity).

local BallPhysicsEdit = require("./BallPhysicsEdit")
local BallSim = require("./BallSim")
local Config = require("./Config")
local Court = require("./Court")
local HitboxEditorModel = require("./HitboxEditorModel")
local ReplayCam = require("./ReplayCam")
local Trajectory = require("./Trajectory")
local Tune = require("./Tune")
local TuneList = require("./TuneList")

type Mode = BallPhysicsEdit.Mode
type Flight = BallPhysicsEdit.Flight
type Trajectory = Trajectory.Trajectory

export type View = "Baseline" | "Behind" | "Side"
export type Phase = "hold" | "fly" | "rest"
export type Demo = { phase: Phase, pos: Vector3, loop: number, u: number }
export type Context = HitboxEditorModel.Context & { otherOpen: boolean }

local BallPhysicsEditorModel = {}

local C = Config.BallPhysicsEditor

-- pair role of a Tune path ("low" / "high"), for undo's request order
local pairRole: { [string]: string } = {}
for _, p in TuneList.Pairs do
	pairRole[p.low] = "low"
	pairRole[p.high] = "high"
end

BallPhysicsEditorModel.VIEWS = table.freeze({ "Baseline", "Behind", "Side" } :: { View })

BallPhysicsEditorModel.LIVE_NOTE = HitboxEditorModel.LIVE_NOTE

function BallPhysicsEditorModel.decide(
	open: boolean,
	event: HitboxEditorModel.Event,
	ctx: Context
): ("enter" | "exit")?
	if not open and ctx.otherOpen then
		return nil
	end
	return HitboxEditorModel.decide(open, event, ctx)
end

function BallPhysicsEditorModel.nextView(view: View): View
	local views = BallPhysicsEditorModel.VIEWS
	for i, v in views do
		if v == view then
			return views[(i % #views) + 1]
		end
	end
	return views[1]
end

local function flatAim(yawDeg: number): Vector3
	local a = BallPhysicsEdit.aim(yawDeg, 0)
	return Vector3.new(a.X, 0, a.Z).Unit
end

function BallPhysicsEditorModel.cameraFor(mode: Mode, view: View, speed: number): ReplayCam.Cam
	local contact = BallPhysicsEdit.contact(mode)
	local pos: Vector3
	local target: Vector3
	if view == "Behind" then
		pos = contact + Vector3.new(-C.BehindBack, C.BehindRise, 0)
		target = contact + Vector3.new(C.BehindBack, 0, 0)
	elseif view == "Side" then
		local mid = Vector3.new(contact.X / 2, contact.Y / 2, 0)
		pos = Vector3.new(mid.X, C.CameraHeight, -(Court.halfWidth() + C.SideOut))
		target = Vector3.new(mid.X, mid.Y, 0)
	else
		pos = Vector3.new(-(Court.halfLength() + C.BaselineBack), Court.FLOOR_Y + C.CameraHeight, contact.Z)
		target = contact
	end
	pos = ReplayCam.clamp(pos)
	local cam = ReplayCam.fromCFrame(CFrame.lookAt(pos, target))
	cam.baseSpeed = speed
	return cam
end

function BallPhysicsEditorModel.rootFor(mode: Mode, yawDeg: number): CFrame
	local contact = BallPhysicsEdit.contact(mode)
	local off = (C.RootOffset :: any)[mode]
	local facing = flatAim(yawDeg)
	local pos = contact - facing * off.Back - Vector3.yAxis * off.Down
	return CFrame.lookAt(pos, pos + facing)
end

-- Receive only: the served ball that flies in during the hold (side B -> the contact, Serve feel).
function BallPhysicsEditorModel.incoming(mode: Mode): Trajectory?
	if mode ~= "Receive" then
		return nil
	end
	local from = Vector3.new(C.IncomingFrom.X, C.IncomingFrom.Y, C.IncomingFrom.Z)
	local to = BallPhysicsEdit.contact(mode)
	local g, k = BallSim.feelFor("Serve")
	local incoming = BallSim.flightTime(C.IncomingTime) -- T-140: the served ball flies in ball time
	local v0 = BallSim.solveLaunch(from, to, incoming, g, k)
	return Trajectory.new(from, v0, -incoming, nil, g, k)
end

function BallPhysicsEditorModel.holdTime(mode: Mode): number
	return if mode == "Receive" then BallSim.flightTime(C.IncomingTime) else C.HoldTime
end

-- The loop length: hold + the flight (touch at t = 0 -> landing) + rest.
function BallPhysicsEditorModel.loopLength(mode: Mode, flight: Flight): number
	return BallPhysicsEditorModel.holdTime(mode) + math.max(flight.landTime, 0) + C.LingerTime
end

-- `t` = seconds since the loop began (any value; wrapped). u = 0..1 progress inside the phase.
function BallPhysicsEditorModel.demoAt(mode: Mode, flight: Flight, t: number, incoming: Trajectory?): Demo
	local hold = BallPhysicsEditorModel.holdTime(mode)
	local fly = math.max(flight.landTime, 0)
	local loop = BallPhysicsEditorModel.loopLength(mode, flight)
	local tt = if t == t and math.abs(t) ~= math.huge then t % loop else 0
	if tt < hold then
		local pos = if incoming
			then Trajectory.positionAt(incoming, tt - hold)
			else BallPhysicsEdit.contact(mode)
		return { phase = "hold", pos = pos, loop = loop, u = tt / hold }
	end
	tt -= hold
	if tt < fly then
		return { phase = "fly", pos = BallPhysicsEdit.positionAt(flight, tt), loop = loop, u = tt / fly }
	end
	tt -= fly
	return { phase = "rest", pos = flight.landPos, loop = loop, u = math.min(tt / C.LingerTime, 1) }
end

BallPhysicsEditorModel.POSES = table.freeze({
	Spike = { hold = "SpikeCharge", fly = "SpikeAction" },
	Set = { hold = "SetReady", fly = "SetExtend" },
	Receive = { hold = "Stance", fly = "ReceiveContact" },
} :: { [string]: { [string]: string } })

function BallPhysicsEditorModel.poseFor(mode: Mode, phase: Phase): string
	local p = BallPhysicsEditorModel.POSES[mode]
	return if phase == "hold" then p.hold else p.fly
end

-- Slider bar maths. A non-finite input gives the low end / min.
function BallPhysicsEditorModel.fraction(value: number, lo: number, hi: number): number
	if value ~= value or hi <= lo then
		return 0
	end
	return math.clamp((value - lo) / (hi - lo), 0, 1)
end

function BallPhysicsEditorModel.valueAt(frac: number, lo: number, hi: number): number
	local f = if frac == frac then math.clamp(frac, 0, 1) else 0
	return lo + (hi - lo) * f
end

function BallPhysicsEditorModel.sliderText(value: number): string
	return string.format("x%.2f", value)
end

export type Request = { path: string, value: number }

-- Queue a drag's changes: one entry per path, the latest value wins, first-seen order kept (so a pair's safe order
-- from BallPhysicsEdit.changes survives as long as the pair moves the same way).
function BallPhysicsEditorModel.merge(pending: { Request }, changes: { BallPhysicsEdit.Change }): { Request }
	local out: { Request } = table.clone(pending)
	for _, c in changes do
		local found = false
		for i, p in out do
			if p.path == c.path then
				out[i] = { path = c.path, value = c.value }
				found = true
				break
			end
		end
		if not found then
			table.insert(out, { path = c.path, value = c.value })
		end
	end
	return out
end

export type Summary = {
	time: number,
	distance: number, -- horizontal, contact -> landing
	speed: number, -- launch speed
	speedLeft: number, -- horizontal speed left at the landing / at the launch (0..1)
	side: "A" | "B",
	inCourt: boolean,
	fromNet: number,
	events: { string },
	text: string,
}

function BallPhysicsEditorModel.summary(flight: Flight, contact: Vector3): Summary
	local first = flight.segments[1].traj
	local last = flight.segments[#flight.segments].traj
	local v0 = Trajectory.velocityAt(first, first.t0)
	local vEnd = Trajectory.velocityAt(last, flight.landTime)
	local h0 = Vector3.new(v0.X, 0, v0.Z).Magnitude
	local h1 = Vector3.new(vEnd.X, 0, vEnd.Z).Magnitude
	local land = flight.landPos
	local d = Vector3.new(land.X - contact.X, 0, land.Z - contact.Z).Magnitude
	local side: "A" | "B" = if land.X > 0 then "B" else "A"
	local inCourt = math.abs(land.X) <= Court.halfLength() and math.abs(land.Z) <= Court.halfWidth()
	local s: Summary = {
		time = flight.landTime - first.t0,
		distance = d,
		speed = v0.Magnitude,
		speedLeft = if h0 > 1e-9 then h1 / h0 else 0,
		side = side,
		inCourt = inCourt,
		fromNet = math.abs(land.X),
		events = flight.events,
		text = "",
	}
	local tail = if #flight.events > 0 then ` · {table.concat(flight.events, ", ")}` else ""
	s.text = string.format(
		"%.2f s · %.1f studs · %.0f studs/s · %d%% speed left\nLands side %s, %.1f from the net, %s%s",
		s.time,
		s.distance,
		s.speed,
		math.round(s.speedLeft * 100),
		side,
		s.fromNet,
		if inCourt then "IN" else "OUT",
		tail
	)
	return s
end

-- Reset mode (R-183): {reset = path} for each path that `isChanged` (the server's echo: Tune.get ~= default) or that
-- `inFlight` (a value queued or sent but not answered yet: the echo doesn't show it, the server will apply it). In
-- `paths` order. Nothing changed and nothing on its way -> {}.
function BallPhysicsEditorModel.resetRequests(
	paths: { string },
	isChanged: (string) -> boolean,
	inFlight: (string) -> boolean
): { { reset: string } }
	local out: { { reset: string } } = {}
	for _, p in paths do
		if isChanged(p) or inFlight(p) then
			table.insert(out, { reset = p })
		end
	end
	return out
end

-- The readout's sync line (R-183): "syncing..." while a request is queued or unanswered, and the last refusal the
-- server gave (range / owner / disabled / payload; "rate" refusals are re-sent, never shown).
function BallPhysicsEditorModel.syncNote(busy: boolean, lastRefusal: string?): string
	local out = if busy then "\nsyncing..." else ""
	if lastRefusal then
		out ..= "\nrefused: " .. lastRefusal
	end
	return out
end

-- The drag queue without `paths` (a reset must not be followed by the drag values it replaces).
function BallPhysicsEditorModel.dropPaths(pending: { Request }, paths: { string }): { Request }
	local drop: { [string]: boolean } = {}
	for _, p in paths do
		drop[p] = true
	end
	local out: { Request } = {}
	for _, r in pending do
		if not drop[r.path] then
			table.insert(out, r)
		end
	end
	return out
end

-- T-143 slice 2: the handles in the 3D view ---------------------------------------------------------------------

export type HandleName = "landing" | "peak" | "time" | "ball"
export type Handle = { name: HandleName, pos: Vector3 }
export type Shot = BallPhysicsEdit.Shot

-- Pick order when two handles overlap under the mouse: the ball first (aim), then landing, peak, time.
BallPhysicsEditorModel.HANDLES = table.freeze({ "ball", "landing", "peak", "time" } :: { HandleName })

-- Ray (origin + dir x t, t >= 0) onto the plane through `point` with `normal`; nil when parallel or behind.
function BallPhysicsEditorModel.rayPlane(
	origin: Vector3,
	dir: Vector3,
	point: Vector3,
	normal: Vector3
): Vector3?
	local den = dir:Dot(normal)
	if math.abs(den) < 1e-6 then
		return nil
	end
	local t = (point - origin):Dot(normal) / den
	if not (t >= 0) or t == math.huge then
		return nil
	end
	return origin + dir * t
end

-- The ray's nearest entry into a sphere (t >= 0), nil on a miss. `dir` need not be unit.
function BallPhysicsEditorModel.raySphere(origin: Vector3, dir: Vector3, center: Vector3, r: number): number?
	local a = dir:Dot(dir)
	if not (a > 1e-12) then
		return nil
	end
	local oc = origin - center
	local b = oc:Dot(dir)
	local c = oc:Dot(oc) - r * r
	local disc = b * b - a * c
	if disc < 0 then
		return nil
	end
	local sq = math.sqrt(disc)
	local t = (-b - sq) / a
	if t < 0 then
		t = (-b + sq) / a
	end
	if t < 0 then
		return nil
	end
	return t
end

-- When the time handle sits: the mode's TimeMark s after the touch, but never past TimeMarkMax of the flight. A fixed
-- time, not a share of the flight, so after a time drag the handle stays where it was dropped.
function BallPhysicsEditorModel.timeMark(mode: Mode, flight: Flight): number
	local t0 = flight.segments[1].startTime
	return t0 + math.min((C.TimeMark :: any)[mode], C.TimeMarkMax * math.max(flight.landTime - t0, 0))
end

-- The handles drawn for a flight: ball (the contact), landing (the landing), peak (the first path's highest point;
-- left out while it is within PeakHideGap of the contact, i.e. a shot leaving level or down), time (TimeMark).
function BallPhysicsEditorModel.handles(mode: Mode, flight: Flight): { Handle }
	local contact = BallPhysicsEdit.contact(mode)
	local out: { Handle } = {
		{ name = "ball", pos = contact },
		{ name = "landing", pos = flight.landPos },
	}
	local peak = BallPhysicsEdit.peakOf(flight)
	if (peak - contact).Magnitude > C.PeakHideGap then
		table.insert(out, { name = "peak", pos = peak })
	end
	table.insert(out, {
		name = "time",
		pos = BallPhysicsEdit.positionAt(flight, BallPhysicsEditorModel.timeMark(mode, flight)),
	})
	return out
end

-- The handle under a mouse ray: every handle whose centre is within HandlePick of the ray, nearest along the ray;
-- equal distance -> HANDLES order. nil when none.
function BallPhysicsEditorModel.pick(handles: { Handle }, origin: Vector3, dir: Vector3): HandleName?
	local best: HandleName? = nil
	local bestT = math.huge
	for _, name in BallPhysicsEditorModel.HANDLES do
		for _, h in handles do
			if h.name == name then
				local t = BallPhysicsEditorModel.raySphere(origin, dir, h.pos, C.HandlePick)
				if t and t < bestT - 1e-9 then
					best, bestT = name, t
				end
			end
		end
	end
	return best
end

-- The line's time nearest the ray (closest approach of the ray to each line piece). With `near` (the drag's last
-- time): walk from the piece at `near` toward the ray to the first local closest approach, if it is within HandlePick
-- (else the global nearest). A camera in the path's plane (Baseline / Behind at yaw 0) sees an arc edge-on, and one
-- ray crosses the line twice: the drag stays on its branch. Pass a dense line (TimeLineSamples) so the two crossings
-- near the fold fall in different pieces.
function BallPhysicsEditorModel.nearestTime(
	points: { { t: number, pos: Vector3 } },
	origin: Vector3,
	dir: Vector3,
	near: number?
): number
	local u = dir.Unit
	local ds: { number } = {}
	local ts: { number } = {}
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		local ab = b.pos - a.pos
		local len2 = ab:Dot(ab)
		-- closest points of the two lines, the piece's share clamped to [0, 1], then the ray's own projection
		local w = 0
		if len2 > 1e-12 then
			local abu = ab / math.sqrt(len2)
			local d = u:Dot(abu)
			local r = a.pos - origin
			local den = 1 - d * d
			local sPiece = if den > 1e-9 then (d * r:Dot(u) - r:Dot(abu)) / den else -r:Dot(abu)
			w = math.clamp(sPiece / math.sqrt(len2), 0, 1)
		end
		local p = a.pos + ab * w
		local s = math.max((p - origin):Dot(u), 0)
		table.insert(ds, (origin + u * s - p).Magnitude)
		table.insert(ts, a.t + (b.t - a.t) * w)
	end
	if #ds == 0 then
		return points[1].t
	end
	local bestI = 1
	for i = 2, #ds do
		if ds[i] < ds[bestI] then
			bestI = i
		end
	end
	if near then
		-- follow the line from the piece at `near` downhill (toward the ray) to the first local closest approach
		local i = #ts
		for k = 1, #ts do
			if ts[k] >= near then
				i = k
				break
			end
		end
		while true do
			if i > 1 and ds[i - 1] < ds[i] then
				i -= 1
			elseif i < #ds and ds[i + 1] < ds[i] then
				i += 1
			else
				break
			end
		end
		if ds[i] <= C.HandlePick then
			return ts[i]
		end
	end
	return ts[bestI]
end

export type Target = {
	point: Vector3?,
	apexY: number?,
	landTime: number?,
	lineT: number?,
	tip: Vector3?, -- ball: the lever tip at the press (contact + aim x BallHandleRadius) ...
	anchor: Vector3?, -- ... where the press ray met the camera-facing plane through it ...
	normal: Vector3?, -- ... and that plane's normal (the camera's look at the press)
}

-- The press on the ball handle (T-143 Studio row): the lever tip along the demo aim `shot`, the camera-facing plane
-- through it (vertical), and where the press ray meets that plane. dragTarget("ball", ...) moves the tip by the mouse's offset
-- from this anchor, so a press without a move keeps the aim; screen-up raises the pitch, screen-sideways (Baseline /
-- Behind) turns the yaw. (The old target, the ray's first hit on a sphere around the contact, is the camera-facing
-- side: every press swung the aim to the yaw clamp.) nil when the ray can't meet the plane.
function BallPhysicsEditorModel.ballGrab(
	mode: Mode,
	shot: Shot,
	origin: Vector3,
	dir: Vector3,
	look: Vector3
): Target?
	-- a vertical plane facing the camera (as the peak's), so screen-up is world-up even with the camera tilted
	local n = Vector3.new(look.X, 0, look.Z)
	if n.Magnitude < 1e-6 then
		n = Vector3.new(dir.X, 0, dir.Z)
	end
	if n.Magnitude < 1e-6 then
		return nil
	end
	local tip = BallPhysicsEdit.contact(mode) + BallPhysicsEdit.aim(shot.yaw, shot.pitch) * C.BallHandleRadius
	local normal = n.Unit
	local anchor = BallPhysicsEditorModel.rayPlane(origin, dir, tip, normal)
	if not anchor then
		return nil
	end
	return { point = tip, tip = tip, anchor = anchor, normal = normal }
end

-- Where a handle drag points, from the mouse ray (`look` = the camera's look vector):
--   landing: the ray on the horizontal plane at the landing's height -> a floor point;
--   peak: the ray on the vertical plane through the peak facing the camera -> its height (apexY);
--   ball: needs `prev` from ballGrab (the press): the ray on the camera-facing plane through the lever tip, moved by
--     its offset from the press point -> the new tip (aim = tip - contact; a press without a move keeps the aim);
--   time: the line's point nearest the ray at time t' -> the flight time that puts the ball there at the mark,
--     landTime x mark / t' (exact for the global ball speed, T-150: the same path flown at another pace).
-- `flight` / `line` are the flight and a dense line (path(flight, TimeLineSamples)) when the drag began; `prev` = the drag's last target (the time
-- handle keeps its branch of the line through it). nil when the ray can't say (parallel plane).
function BallPhysicsEditorModel.dragTarget(
	name: HandleName,
	mode: Mode,
	flight: Flight,
	line: { { t: number, pos: Vector3 } },
	origin: Vector3,
	dir: Vector3,
	look: Vector3,
	prev: Target?
): Target?
	if name == "landing" then
		local p = BallPhysicsEditorModel.rayPlane(origin, dir, flight.landPos, Vector3.yAxis)
		return if p then { point = Vector3.new(p.X, 0, p.Z) } else nil
	elseif name == "peak" then
		local peak = BallPhysicsEdit.peakOf(flight)
		local n = Vector3.new(look.X, 0, look.Z)
		if n.Magnitude < 1e-6 then
			n = Vector3.new(dir.X, 0, dir.Z)
		end
		if n.Magnitude < 1e-6 then
			return nil
		end
		local p = BallPhysicsEditorModel.rayPlane(origin, dir, peak, n.Unit)
		return if p then { apexY = p.Y } else nil
	elseif name == "ball" then
		if not (prev and prev.tip and prev.anchor and prev.normal) then
			return nil
		end
		local tip = prev.tip :: Vector3
		local hit = BallPhysicsEditorModel.rayPlane(origin, dir, tip, prev.normal :: Vector3)
		if not hit then
			return nil
		end
		return {
			point = tip + (hit - (prev.anchor :: Vector3)),
			tip = tip,
			anchor = prev.anchor,
			normal = prev.normal,
		}
	end
	local t0 = flight.segments[1].startTime
	local mark = BallPhysicsEditorModel.timeMark(mode, flight) - t0
	local span = flight.landTime - t0
	if not (mark > 0) or not (span > 0) then
		return nil
	end
	local near = if prev and prev.lineT then prev.lineT else t0 + mark
	local lineT = BallPhysicsEditorModel.nearestTime(line, origin, dir, near)
	local at = math.clamp(lineT - t0, 0.05 * span, span)
	return { landTime = span * mark / at, lineT = lineT }
end

-- Undo (Ctrl+Z): each drag pushes what it changed, as it was before the drag.
export type UndoEntry = { mode: Mode, shot: Shot, before: { [string]: number } }

-- The stack with `entry` on top, at most `depth` deep (the oldest falls off). `shot` is the demo aim before the drag
-- (the ball handle changes only that, so its entry has an empty `before`).
function BallPhysicsEditorModel.undoPush(stack: { UndoEntry }, entry: UndoEntry, depth: number): { UndoEntry }
	local out = table.clone(stack)
	table.insert(out, entry)
	while #out > math.max(1, math.floor(depth)) do
		table.remove(out, 1)
	end
	return out
end

-- The requests that undo `entry`: a path back at its default -> {reset = path}, else {path, value}. Order: as
-- BallPhysicsEdit.changes does, so TuneService's pair clamp (Tune.set) never cuts a value: a pair moving up sends its
-- high side first, moving down its low side first; the rest by path name.
function BallPhysicsEditorModel.undoRequests(
	entry: UndoEntry,
	defaultOf: (string) -> number?,
	current: (string) -> number
): { { [string]: any } }
	local paths: { string } = {}
	for p in entry.before do
		table.insert(paths, p)
	end
	table.sort(paths)
	local first: { { [string]: any } } = {}
	local rest: { { [string]: any } } = {}
	for _, p in paths do
		local v = entry.before[p]
		local r = if defaultOf(p) == v then { reset = p } else { path = p, value = v }
		local role = pairRole[p]
		local up = v >= current(p)
		if (up and role == "high") or (not up and role == "low") then
			table.insert(first, r)
		else
			table.insert(rest, r)
		end
	end
	for _, r in rest do
		table.insert(first, r)
	end
	return first
end

-- The panel's sections (T-143: the simple panel = mode / view / readout / Reset / Export; the aim bars and BALL
-- sliders live under Advanced, kept for exact values).
-- T-146: the look-height row (slider + Down / Straight / Up / Reset + "Show other looks") is always shown.
export type Sections = { aim: boolean, sliders: boolean, rows: boolean, handlesHint: boolean, look: boolean }

function BallPhysicsEditorModel.sections(advanced: boolean): Sections
	return { aim = advanced, sliders = advanced, rows = advanced, handlesHint = true, look = true }
end

-- The readout's drag line: the handle being dragged and "max" when its target was out of reach. T-150: the timing
-- handle says what it changes (the one global ball speed, every touch).
function BallPhysicsEditorModel.dragNote(name: HandleName?, reached: boolean): string
	if not name then
		return ""
	end
	local what = if name == "time" then "timing = ball speed (affects Spike, Set and Receive)" else name
	return if reached then `\nDragging {what}` else `\nDragging {what} · max`
end

-- T-150: the readout's ball-speed line, every mode: "Ball speed x1.00 (all touches)".
function BallPhysicsEditorModel.speedText(multiplier: number): string
	return `Ball speed {BallPhysicsEditorModel.sliderText(multiplier)} (all touches)`
end

-- T-146: the simple panel's look height = the demo look's pitch (the white-ball handle moves the same value). These
-- only give a pitch; a look change is never a Tune path (the controller's setLook only writes the demo aim).
export type LookPreset = "Down" | "Straight" | "Up"
local LOOK_PRESETS: { LookPreset } = { "Down", "Straight", "Up" }
BallPhysicsEditorModel.LOOK_PRESETS = table.freeze(LOOK_PRESETS)

-- `value` clamped to the pitch slider's range (-PitchDown .. PitchUp); a non-finite value keeps `current`.
function BallPhysicsEditorModel.lookPitch(value: number, current: number): number
	if value ~= value or value == math.huge or value == -math.huge then
		return current
	end
	return math.clamp(value, -C.PitchDown, C.PitchUp)
end

-- A preset button's pitch (Config LookPresets), nil for an unknown name.
function BallPhysicsEditorModel.presetPitch(name: string): number?
	local v = (C.LookPresets :: any)[name]
	if type(v) ~= "number" then
		return nil
	end
	return BallPhysicsEditorModel.lookPitch(v, 0)
end

-- "Reset to default" for the mode's look.
function BallPhysicsEditorModel.defaultPitch(mode: Mode): number
	return (C.DefaultPitch :: any)[mode]
end

-- The readout's look line: "Look: −12° down, straight ahead" / "Look: +30° up, 20° left" / "Look: 0° level, ...".
-- Yaw + turns toward -Z (TouchMath.rotateYaw), which is the demo player's left (it faces +X).
function BallPhysicsEditorModel.lookText(yawDeg: number, pitchDeg: number): string
	local p = math.round(pitchDeg)
	local y = math.round(yawDeg)
	local pitchPart = if p < 0 then `−{-p}° down` elseif p > 0 then `+{p}° up` else "0° level"
	local yawPart = if y > 0 then `{y}° left` elseif y < 0 then `{-y}° right` else "straight ahead"
	return `Look: {pitchPart}, {yawPart}`
end

-- "Show other looks": the same shot (yaw, charge, the live ball physics) at each of `pitches` (default Config
-- CompareLooks), each = BallPhysicsEdit.flight(demoShot(mode, yaw, pitch_i, charge)) unless `flightOf` is given.
export type CompareLine = { pitch: number, flight: Flight, inCourt: boolean }

function BallPhysicsEditorModel.compareFlights(
	mode: Mode,
	shot: BallPhysicsEdit.Shot,
	pitches: { number }?,
	flightOf: BallPhysicsEdit.FlightOf?
): { CompareLine }
	local out: { CompareLine } = {}
	local contact = BallPhysicsEdit.contact(mode)
	for _, raw in pitches or C.CompareLooks do
		local pitch = BallPhysicsEditorModel.lookPitch(raw, 0)
		local s = { yaw = shot.yaw, pitch = pitch, charge = shot.charge }
		local f = if flightOf
			then flightOf(mode, s)
			else BallPhysicsEdit.flight(BallPhysicsEdit.demoShot(mode, s.yaw, s.pitch, s.charge))
		table.insert(out, {
			pitch = pitch,
			flight = f,
			inCourt = BallPhysicsEditorModel.summary(f, contact).inCourt,
		})
	end
	return out
end

-- T-156 (research brief §4: designers think in apex height and hang time): what a touch does, in heights and seconds.
-- Read from the touch's own launch path (the trajectory the game's builder returns, before any net / tape / antenna
-- chaining), with the live Tune values (the caller wraps it in its live layer). Readouts only: nothing here changes
-- a flight.
--   apex: highest point above the contact (studs; 0 for a shot leaving level or down), bodies = apex /
--     Court.CharacterHeight; apexTime: s from the touch to that point; hang: s from the touch back down to the
--     contact height, distance: the horizontal studs covered by then (both nil for a shot that never comes back up
--     to the contact height, i.e. one leaving level or down); floorTime / floorDistance: such a shot's time and
--     horizontal studs to the floor instead (nil for a rising shot).
export type TouchFacts = {
	apex: number,
	bodies: number,
	apexTime: number,
	hang: number?,
	distance: number?,
	floorTime: number?,
	floorDistance: number?,
}

function BallPhysicsEditorModel.touchFacts(traj: Trajectory): TouchFacts
	local y0 = traj.p0.Y
	local tApex = Trajectory.apexTime(traj)
	local apex = math.max(Trajectory.positionAt(traj, tApex).Y - y0, 0)
	local hang: number? = nil
	local distance: number? = nil
	local floorTime: number? = nil
	local floorDistance: number? = nil
	if not (apex > 1e-6) then
		local tLand, pLand = Trajectory.landing(traj, BallSim.floorContactY())
		floorTime = tLand - traj.t0
		floorDistance = Vector3.new(pLand.X - traj.p0.X, 0, pLand.Z - traj.p0.Z).Magnitude
	else
		local tBack = Trajectory.timeAtHeight(traj, y0)
		if tBack and tBack > tApex then
			hang = tBack - traj.t0
			local p = Trajectory.positionAt(traj, tBack)
			distance = Vector3.new(p.X - traj.p0.X, 0, p.Z - traj.p0.Z).Magnitude
		end
	end
	return {
		apex = apex,
		bodies = apex / Config.Court.CharacterHeight,
		apexTime = if apex > 1e-6 then tApex - traj.t0 else 0,
		hang = hang,
		distance = distance,
		floorTime = floorTime,
		floorDistance = floorDistance,
	}
end

-- The panel's Tap (charge 0) and Full (charge 1) lines at the demo look (yaw, pitch): the same TouchMath builder the
-- game uses (BallPhysicsEdit.demoShot), unless `shotOf` is given (tests).
export type ChargeLines = { tap: TouchFacts, full: TouchFacts }

function BallPhysicsEditorModel.chargeLines(
	mode: Mode,
	yawDeg: number,
	pitchDeg: number,
	shotOf: ((Mode, number, number, number) -> Trajectory)?
): ChargeLines
	local build: (Mode, number, number, number) -> Trajectory = shotOf
		or function(m: Mode, y: number, p: number, c: number): Trajectory
			return BallPhysicsEdit.demoShot(m, y, p, c)
		end
	return {
		tap = BallPhysicsEditorModel.touchFacts(build(mode, yawDeg, pitchDeg, 0)),
		full = BallPhysicsEditorModel.touchFacts(build(mode, yawDeg, pitchDeg, 1)),
	}
end

-- One line: "Tap: up 3.0 studs (0.59 bodies) · top 0.38 s · back down 0.77 s, 2.9 studs out". A shot that never
-- rises: "Tap: no rise (leaves level / down) · floor 0.41 s, 22.0 studs out".
function BallPhysicsEditorModel.factsText(label: string, f: TouchFacts): string
	if not (f.apex > 1e-6) then
		local floor = if f.floorTime and f.floorDistance
			then string.format(" · floor %.2f s, %.1f studs out", f.floorTime, f.floorDistance)
			else ""
		return `{label}: no rise (leaves level / down){floor}`
	end
	local tail = if f.hang and f.distance
		then string.format(" · back down %.2f s, %.1f studs out", f.hang, f.distance)
		else ""
	return string.format(
		"%s: up %.1f studs (%.2f bodies) · top %.2f s%s",
		label,
		f.apex,
		f.bodies,
		f.apexTime,
		tail
	)
end

function BallPhysicsEditorModel.chargeText(lines: ChargeLines): string
	return BallPhysicsEditorModel.factsText("Tap", lines.tap)
		.. "\n"
		.. BallPhysicsEditorModel.factsText("Full", lines.full)
end

-- T-156 (11:10 AM Dec 3, one ball): the touch panel's own Spin line under its Tap / Full lines, with the gravity that
-- touch flies with (BallSim.feelFor = Ball.Gravity x TimeScale^2 x (1 + Spin)):
--   "Spin +45 % · falls at 83.8 studs/s²" or "Spin none · falls at 57.8 studs/s² (the plain ball)".
function BallPhysicsEditorModel.spinText(mode: Mode): string
	local spin = Tune.get(`BallFeel.{mode}.Spin`)
	local g = BallSim.feelFor(mode)
	if spin ~= 0 then
		return string.format("Spin %+d %% · falls at %.1f studs/s²", math.round(spin * 100), g)
	end
	return string.format("Spin none · falls at %.1f studs/s² (the plain ball)", g)
end

-- "The ball (every touch)" (T-155, GDD 3.1b one ball): the global speed, then the ONE gravity and air drag every touch
-- flies with (Ball.Gravity x TimeScale^2, Ball.Drag x TimeScale: BallSim.feelFor of a Spin-0 touch), then each mode's
-- Spin pull where it has one ("Set +20 % spin"; T-226: signed, the fitted Spike is "Spike -4 % spin"). `mode` is marked with "<".
function BallPhysicsEditorModel.ballText(mode: Mode, speedMultiplier: number): string
	local g, k = BallSim.feelFor("Set")
	local spins: { string } = {}
	for _, m in BallPhysicsEdit.MODES do
		local spin = Tune.get(`BallFeel.{m}.Spin`)
		if spin ~= 0 then
			table.insert(
				spins,
				string.format("%s %+d %% spin%s", m, math.round(spin * 100), if m == mode then " <" else "")
			)
		end
	end
	local spinText = if #spins > 0 then " · " .. table.concat(spins, " · ") else ""
	return `The ball (every touch): {BallPhysicsEditorModel.speedText(speedMultiplier)}\n`
		.. string.format("Gravity %.1f studs/s² · air drag %.3f /s", g, k)
		.. spinText
end

table.freeze(BallPhysicsEditorModel)

return BallPhysicsEditorModel
