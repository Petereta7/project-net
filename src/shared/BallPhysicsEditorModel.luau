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
-- * resetBatches(paths, isChanged, batch): Reset mode's {reset = path} requests in batches under TuneService's rate limit.

local BallPhysicsEdit = require("./BallPhysicsEdit")
local BallSim = require("./BallSim")
local Config = require("./Config")
local Court = require("./Court")
local HitboxEditorModel = require("./HitboxEditorModel")
local ReplayCam = require("./ReplayCam")
local Trajectory = require("./Trajectory")

type Mode = BallPhysicsEdit.Mode
type Flight = BallPhysicsEdit.Flight
type Trajectory = Trajectory.Trajectory

export type View = "Baseline" | "Behind" | "Side"
export type Phase = "hold" | "fly" | "rest"
export type Demo = { phase: Phase, pos: Vector3, loop: number, u: number }
export type Context = HitboxEditorModel.Context & { otherOpen: boolean }

local BallPhysicsEditorModel = {}

local C = Config.BallPhysicsEditor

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
	local v0 = BallSim.solveLaunch(from, to, C.IncomingTime, g, k)
	return Trajectory.new(from, v0, -C.IncomingTime, nil, g, k)
end

function BallPhysicsEditorModel.holdTime(mode: Mode): number
	return if mode == "Receive" then C.IncomingTime else C.HoldTime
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

-- Reset mode: {reset = path} for each changed path, split into batches of at most `batch` (one batch per second).
function BallPhysicsEditorModel.resetBatches(
	paths: { string },
	isChanged: (string) -> boolean,
	batch: number
): { { { reset: string } } }
	local size = math.max(1, math.floor(batch))
	local out: { { { reset: string } } } = {}
	local cur: { { reset: string } } = {}
	for _, p in paths do
		if isChanged(p) then
			table.insert(cur, { reset = p })
			if #cur >= size then
				table.insert(out, cur)
				cur = {}
			end
		end
	end
	if #cur > 0 then
		table.insert(out, cur)
	end
	return out
end

table.freeze(BallPhysicsEditorModel)

return BallPhysicsEditorModel
