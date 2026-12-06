--!strict
-- T-206 (Coder C; R-205 item 2): how close the forearms really come to the ball on real receives / digs / dives, from
-- match_record logs (tools/receive_coverage replays each log and hands this module every accepted Receive / Dive touch
-- with the toucher's root (position + facing) and the incoming path at that touch). Read-only use of ReceiveContact /
-- ArmReach / PoseMath (lane A's): nothing here changes play, the pose or the hash.
--
-- Per contact (`measure`), exactly as tests/ReceiveContact.spec row 27 drives the layer: the incoming path is played
-- frame by frame from its own t0 at `fps` (60 in the tool) with the root held at the touch's root:
--     ReceiveContact.frame -> ReceiveContact.body -> ArmReach.lean (MaxLean x the budget's spine share)
--     -> ArmReach.solvePlatform -> apply at f.w
-- and the gap (platform point -> ball centre) is taken on the frame nearest the real touch (row 27 takes the frame
-- nearest the predicted contact; `measure` with tAt = that contact gives row 27's numbers). "off" = row 27's gapOff:
-- the platform solve on the Stance with Anim.Reach.Lean, no body layer. A frame with no contact ahead (frame nil) or no
-- IK weight (w <= 1e-3) = "not reached for": on and off are then the Stance's own platform point.
-- The drive then goes on as if untouched to the layer's own predicted contact (row 27's frame: nearest tc with w > 1e-3)
-- for `missAtTc` (timing vs reach: bots touch at the box entry, the layer aims at the closest approach to the sweet spot,
-- and BodyAnimator passes no entry time), and `lead` = that contact - the touch.
-- The miss = |gap - ball radius| (0 = the ball resting on the forearms). "on + cheat" = what is left after
-- ReceiveContact.cheat (the draw-only nudge, CheatMax 0.5, eased over CheatLead before the predicted contact) closes
-- the on-miss at the touch's time; the cheat is specified (T-202 step 7) but not wired yet.
-- Zones (`zoneOf`): the ball at the touch in the root's own frame from the sweet spot (d); "Outside" when |d.X| is past
-- the whole sideways budget (ReceiveContact.reachTotal), else the strongest of zonesFor's nine weights.
--
-- T-207 (Coder C): which moment a real touch fires at, and what each contact-time source buys.
--   * entryOf(traj, frames, kind, t, earliest): the toucher's box entry on the incoming path, by MatchSim `detect`'s own
--     swept test (TouchMath.bodySegment + receive / dive sweep, tolerance 0) over the recorded body frames, walking back
--     from the touch frame while the ball is already inside at a frame's start.
--   * classify(entry, t, tol): "entry" (the touch is the box entry, |t - entry| <= tol, 1 frame at 60 fps in the tool)
--     or "inside" (the press / dive started with the ball already in the box: t later than the entry by > tol).
--   * frameAt(...): ReceiveContact.frame copied verbatim but for an `entryT` handed to `predict` (frame has no entry
--     argument yet; lane A's file). `measure(..., opts)` drives the copy with opts.entryT, opts.p (Params overrides,
--     never Config) and opts.align (the frame grid laid so one frame falls on the touch, so the timing sources compare
--     without the grid's own half-frame).
--   * withParams(over): a copy of Config.Anim.ReceiveContact with `over` applied (Q-146's options).
local ArmReach = require("../src/shared/ArmReach")
local Config = require("../src/shared/Config") :: any
local MatchLog = require("../src/shared/MatchLog")
local PoseMath = require("../src/shared/PoseMath")
local ReceiveContact = require("../src/shared/ReceiveContact")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")

local ReceiveCoverage = {}

local P: ReceiveContact.Params = Config.Anim.ReceiveContact
ReceiveCoverage.RADIUS = Config.Ball.Diameter / 2
ReceiveCoverage.BANDS = table.freeze({ 0.15, 0.5, 1.0 }) -- studs from resting on the forearms (T-206)
ReceiveCoverage.KINDS = table.freeze({ Receive = true, Dive = true }) -- the touches the receive layer is for
ReceiveCoverage.OUTSIDE = "Outside"

local STANCE = PoseMath.expand(Config.Anim.Poses.Stance)
local RIG = ArmReach.T062
local SOFT = Config.Anim.Reach.Soft
-- the T062 legs (tests/ReceiveContact.spec LEGS)
local LEGS = { hipHalfWidth = 0.5, thigh = 0.863, shin = 0.9725, reach = Config.Anim.FootPin.Reach }

local function finite(x: any): boolean
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local function vec(a: any): Vector3?
	if type(a) ~= "table" or not finite(a[1]) or not finite(a[2]) or not finite(a[3]) then
		return nil
	end
	return Vector3.new(a[1], a[2], a[3])
end
ReceiveCoverage.vec = vec

-- The toucher's root frame from its position and facing (flat). nil for a non-finite position or a facing with no
-- horizontal part (malformed).
function ReceiveCoverage.rootOf(pos: Vector3, facing: Vector3): CFrame?
	if not (finite(pos.X) and finite(pos.Y) and finite(pos.Z)) then
		return nil
	end
	local flat = Vector3.new(facing.X, 0, facing.Z)
	if not (finite(flat.X) and finite(flat.Z)) or flat.Magnitude < 1e-6 then
		return nil
	end
	return CFrame.lookAt(pos, pos + flat.Unit)
end

export type Touch = { who: number, kind: string, contact: Vector3, t: number }

-- One log line -> the touch this tool measures, or (nil, reason). reason "skip" = a well-formed line that isn't an
-- accepted Receive / Dive touch; anything else = malformed (counted, never fatal).
function ReceiveCoverage.touchOf(line: string): (Touch?, string?)
	local ok, e = pcall(MatchLog.decode, line)
	if not ok or type(e) ~= "table" then
		return nil, "undecodable"
	end
	if e.ev ~= "touch" or e.accepted ~= true or not ReceiveCoverage.KINDS[e.kind] then
		return nil, "skip"
	end
	local contact = vec(e.contact)
	if contact == nil then
		return nil, "contact"
	end
	if not finite(e.t) then
		return nil, "t"
	end
	if not finite(e.who) then
		return nil, "who"
	end
	return { who = e.who, kind = e.kind, contact = contact, t = e.t }, nil
end

-- The time on `traj` where it passes `contact` (searched in [t - 0.5, t + 0.05], not before t0) and the distance
-- there (~0 for the incoming path of that touch).
function ReceiveCoverage.touchTime(traj: Trajectory.Trajectory, contact: Vector3, t: number): (number, number)
	local lo = math.max(traj.t0, t - 0.5)
	local hi = t + 0.05
	local bestT, best = lo, math.huge
	local step = 1 / 1200
	local s = lo
	while s <= hi do
		local d = (Trajectory.positionAt(traj, s) - contact).Magnitude
		if d < best then
			bestT, best = s, d
		end
		s += step
	end
	-- golden refine in the bracket
	local a, b = math.max(lo, bestT - step), math.min(hi, bestT + step)
	for _ = 1, 40 do
		local m1, m2 = a + (b - a) * 0.382, a + (b - a) * 0.618
		if
			(Trajectory.positionAt(traj, m1) - contact).Magnitude
			< (Trajectory.positionAt(traj, m2) - contact).Magnitude
		then
			b = m2
		else
			a = m1
		end
	end
	local tt = (a + b) / 2
	local d = (Trajectory.positionAt(traj, tt) - contact).Magnitude
	if d > best then
		return bestT, best
	end
	return tt, d
end

-- The zone of a ball at `ball` for `root` (see the header).
function ReceiveCoverage.zoneOf(root: CFrame, ball: Vector3): string
	local d = root:VectorToObjectSpace(ball - ReceiveContact.sweetSpot(root, P))
	if math.abs(d.X) > ReceiveContact.reachTotal(P) then
		return ReceiveCoverage.OUTSIDE
	end
	local b = ReceiveContact.budget(d, P)
	local zones = ReceiveContact.zonesFor(b, d, P)
	local bestK, bestW = "WaistCentre", -1
	for _, h in ReceiveContact.HEIGHTS do
		for _, s in ReceiveContact.SIDES do
			local w = zones[h .. s] or 0
			if w > bestW + 1e-9 then
				bestK, bestW = h .. s, w
			end
		end
	end
	return bestK
end

export type Measure = {
	gapOn: number, -- platform point -> ball centre at the measured frame, body layer on
	gapOff: number, -- the same, platform only (row 27's gapOff)
	missOn: number, -- |gapOn - radius|
	missOff: number,
	missCheat: number, -- what the cheat leaves of missOn
	missAtTc: number, -- the on-miss had the touch come at the layer's own predicted contact (row 27's frame; inf: none)
	lead: number?, -- the predicted contact - the touch (s): > 0 = the touch came before the layer's contact
	reached: boolean, -- a contact was predicted and the IK weight was up at the measured frame
	t: number, -- the measured frame's time
	tc: number?, -- the layer's predicted contact there
	ball: Vector3, -- the ball centre at the measured frame
	zone: string,
	budgetMiss: number?, -- T-207: the budget's own leftover (ReceiveContact.budget's miss, past the cheat) at the frame
}

local function platformGap(
	root: CFrame,
	pose: PoseMath.Pose,
	lean: number,
	f: ReceiveContact.FrameOut,
	ball: Vector3,
	p: ReceiveContact.Params
): (number, Vector3)
	local leaned = ArmReach.lean("Receive", root, pose, f.target, RIG, lean, f.w)
	local torso = ArmReach.torsoFrame(root, leaned, RIG)
	local solved = ArmReach.solvePlatform(torso, leaned, f.target, RIG, SOFT, p.Proximal, p.Passes)
	local posed = leaned
	for _, s in ArmReach.Arms.Receive do
		local a = solved[s]
		posed = ArmReach.apply(posed, s, a[1], a[2], a[3], a[4], f.w)
	end
	local pp = ArmReach.platformPoint(torso, posed, RIG, p.Proximal)
	return (pp - ball).Magnitude, pp
end

-- The forearm platform point of the plain Stance (no layer, no solve).
local function stanceGap(root: CFrame, ball: Vector3, p: ReceiveContact.Params): (number, Vector3)
	local torso = ArmReach.torsoFrame(root, STANCE, RIG)
	local pp = ArmReach.platformPoint(torso, STANCE, RIG, p.Proximal)
	return (pp - ball).Magnitude, pp
end

-- The on-gap (with the lean by the budget's spine share) and the off-gap of a frame; the Stance's own point when the
-- frame has no contact or no IK weight (not reached for).
local function gapsOf(
	root: CFrame,
	f: ReceiveContact.FrameOut?,
	pose: PoseMath.Pose,
	ball: Vector3,
	p: ReceiveContact.Params
): (number, number, Vector3, boolean)
	if f and f.w > 1e-3 then
		local lr = ReceiveContact.leanReach(p)
		local need = if lr > 0
			then math.clamp(Vector3.new(f.b.spine.X, 0, f.b.spine.Z).Magnitude / lr, 0, 1)
			else 0
		local gapOn, ppOn = platformGap(root, pose, p.MaxLean * need, f, ball, p)
		local gapOff = platformGap(root, STANCE, Config.Anim.Reach.Lean, f, ball, p)
		return gapOn, gapOff, ppOn, true
	end
	local g, pp = stanceGap(root, ball, p)
	return g, g, pp, false
end

-- T-207: ReceiveContact.frame, copied verbatim (lane A's file; frame takes no entry yet) but for `entryT`, handed to
-- `predict`. With entryT nil it is the module's frame (spec row 5). If frame gains an entry argument (T-202 part 2c),
-- call it instead and drop this copy.
function ReceiveCoverage.frameAt(
	state: ReceiveContact.FrameState,
	traj: Trajectory.Trajectory,
	t: number,
	dt: number,
	root: CFrame,
	radius: number,
	p: ReceiveContact.Params,
	entryT: number?
): ReceiveContact.FrameOut?
	local sweet = ReceiveContact.sweetSpot(root, p)
	local c = ReceiveContact.predict(traj, t, sweet, p, entryT)
	if c == nil then
		state.spring, state.tc, state.pc, state.miss = nil, nil, nil, nil
		state.zones, state.zFrom, state.zSince = nil, nil, nil
		return nil
	end
	local tc, goal, miss = c.tc, c.pc, c.miss
	if tc - t <= 1e-4 then -- the ball is at or past its closest approach
		if state.tc == nil or state.pc == nil then
			return nil -- first seen already leaving: never reached for
		end
		-- the kept contact, and its own miss (part 2b: not the receding ball's, which would gate the release away)
		tc, goal, miss = state.tc :: number, state.pc :: Vector3, state.miss or miss
	else
		state.tc, state.pc, state.miss = tc, goal, miss
	end
	local sp = ReceiveContact.spring(state.spring, goal, dt, p)
	state.spring = sp
	local vIn = Trajectory.velocityAt(traj, tc)
	local target, n = ReceiveContact.platform(
		sp.pos,
		vIn,
		ReceiveContact.passDir(root, p),
		radius,
		sp.pos - root.Position,
		vIn.Magnitude >= p.DigSpeed,
		p
	)
	local gate = ReceiveContact.gate(miss, p)
	local w = ReceiveContact.ikWeight(t, tc, dt, p) * gate
	local d = root:VectorToObjectSpace(sp.pos - sweet)
	local b = ReceiveContact.budget(d, p)
	local goalZones = ReceiveContact.zonesFor(b, d, p)
	if sp.repicked and state.zones then
		state.zFrom, state.zSince = state.zones, 0
	elseif state.zSince then
		state.zSince = (state.zSince :: number) + math.max(dt, 0)
	end
	local zones = goalZones
	if state.zFrom and state.zSince then
		if (state.zSince :: number) >= p.Inertia then
			state.zFrom, state.zSince = nil, nil
		else
			zones = ReceiveContact.zoneBlend(
				state.zFrom :: ReceiveContact.Zones,
				goalZones,
				state.zSince :: number,
				p
			)
		end
	end
	state.zones = zones
	local bw = ReceiveContact.bodyWeight(t, tc, dt, p) * gate
	return {
		w = w,
		target = target,
		n = n,
		tc = tc,
		pc = sp.pos,
		miss = miss,
		bw = bw,
		b = b,
		zones = zones,
	}
end

-- T-207: a copy of the receive layer's Params with `over` applied (tool-only; Config is never written).
function ReceiveCoverage.withParams(over: { [string]: number }?): ReceiveContact.Params
	local p = table.clone(P) :: any
	if over then
		for k, v in over do
			assert(p[k] ~= nil, `withParams: unknown param {k}`)
			p[k] = v
		end
	end
	return p
end

-- T-207 measure options: `p` Params (default Config's), `entryT` the contact time handed to predict (nil = the closest
-- approach, today), `align` lays the frame grid so one frame falls exactly on tAt. Any opts -> the frameAt copy.
export type MeasureOpts = { p: ReceiveContact.Params?, entryT: number?, align: boolean? }

-- Drive the layer on `traj` (root held) at `fps` from traj.t0 and measure on the frame nearest `tAt`; the drive goes
-- on (no touch) to the layer's own predicted contact for `missAtTc` (row 27's frame: nearest tc with w > 1e-3).
-- No opts = T-206's drive (the module's frame, the grid from traj.t0).
function ReceiveCoverage.measure(
	traj: Trajectory.Trajectory,
	root: CFrame,
	tAt: number,
	fps: number,
	opts: MeasureOpts?
): Measure
	local R = ReceiveCoverage.RADIUS
	local p: ReceiveContact.Params = if opts and opts.p then opts.p else P
	local entryT = if opts then opts.entryT else nil
	local dt = 1 / fps
	local base = PoseMath.anklePoints(STANCE, LEGS.hipHalfWidth, LEGS.thigh, LEGS.shin)
	local st: ReceiveContact.FrameState = {}
	local prev: ReceiveContact.BodyPrev? = nil
	local start = traj.t0
	if opts and opts.align and tAt > traj.t0 then
		start = tAt - math.floor((tAt - traj.t0) / dt + 1e-9) * dt
	end
	local frames = math.max(0, math.floor((tAt - start) / dt + 0.5))
	local atF: ReceiveContact.FrameOut? = nil
	local atPose: PoseMath.Pose = STANCE
	local tLast = start
	local tcF: ReceiveContact.FrameOut? = nil
	local tcPose: PoseMath.Pose = STANCE
	local tcT, bestDt = 0, math.huge
	local i = 0
	while true do
		local t = start + i * dt
		local f = if opts
			then ReceiveCoverage.frameAt(st, traj, t, dt, root, R, p, entryT)
			else ReceiveContact.frame(st, traj, t, dt, root, R, p)
		local pose = STANCE
		if f then
			local out, info = ReceiveContact.body(STANCE, f.b, f.zones, f.bw, LEGS, base, p, prev, dt)
			prev = if info then { shift = info.shift, pose = info.pose } else nil
			pose = out
			if math.abs(t - f.tc) < bestDt and f.w > 1e-3 then
				bestDt, tcF, tcPose, tcT = math.abs(t - f.tc), f, pose, t
			end
		end
		if i == frames then
			atF, atPose, tLast = f, pose, t
		end
		-- past the touch frame: stop once past the predicted contact (or nothing is predicted), at most 4 s of path
		if i >= frames and (f == nil or t > f.tc + dt or t - traj.t0 > 4) then
			break
		end
		i += 1
	end
	local ball = Trajectory.positionAt(traj, tLast)
	local f = atF
	local gapOn, gapOff, ppOn, reached = gapsOf(root, f, atPose, ball, p)
	local tc = if f then f.tc else nil
	local missOn = math.abs(gapOn - R)
	-- the cheat moves the drawn ball toward resting on the platform: the error is (gap - R) along the platform -> ball
	-- line; ReceiveContact.cheat caps it (vertical first) and eases it in before the predicted contact
	local missCheat = missOn
	if missOn > 0 then
		local u = ball - ppOn
		u = if u.Magnitude > 1e-9 then u.Unit else Vector3.yAxis
		local err = u * (gapOn - R) -- ball - its resting point
		local nudge = ReceiveContact.cheat(-err, tLast, tc or tAt, p)
		missCheat = (err + nudge).Magnitude
	end
	local missAtTc = math.huge
	if tcF then
		local g = gapsOf(root, tcF, tcPose, Trajectory.positionAt(traj, tcT), p)
		missAtTc = math.abs(g - R)
	end
	return {
		gapOn = gapOn,
		gapOff = gapOff,
		missOn = missOn,
		missOff = math.abs(gapOff - R),
		missCheat = missCheat,
		missAtTc = missAtTc,
		lead = if tc then tc - tLast else nil,
		reached = reached,
		t = tLast,
		tc = tc,
		ball = ball,
		zone = ReceiveCoverage.zoneOf(root, ball),
		budgetMiss = if f then f.b.miss else nil,
	}
end

-- T-207 item 1 -------------------------------------------------------------------------------------------------------

-- One sim frame of a body: the frame's game times and the bot's samples (MatchSim's b.prevPos / b.pos / b.facing at the
-- frame's end, the Zone hitbox multiplier).
export type BodyFrame = {
	gPrev: number,
	g: number,
	prevPos: Vector3,
	pos: Vector3,
	facing: Vector3,
	mult: number,
}

local function rootAtFrame(f: BodyFrame, t: number): Vector3
	local span = f.g - f.gPrev
	if span <= 1e-12 then
		return f.pos
	end
	return f.prevPos:Lerp(f.pos, math.clamp((t - f.gPrev) / span, 0, 1))
end

-- MatchSim detect's swept test for `kind` (tolerance 0) over the ball's move [a, b] in frame `f`: the fraction or nil.
function ReceiveCoverage.sweep(
	traj: Trajectory.Trajectory,
	f: BodyFrame,
	kind: string,
	a: number,
	b: number
): number?
	local root = CFrame.lookAt(f.pos, f.pos + f.facing)
	local from, to = TouchMath.bodySegment(
		Trajectory.positionAt(traj, a),
		Trajectory.positionAt(traj, b),
		rootAtFrame(f, a),
		rootAtFrame(f, b),
		f.pos
	)
	if kind == "Dive" then
		return TouchMath.diveSweepFraction(from, to, root, f.mult, 0)
	end
	return TouchMath.receiveSweepFraction(from, to, root, f.mult, 0)
end

-- The box entry of a touch at `t` (see the header): `frames` oldest .. newest, the last = the touch's frame; `earliest`
-- = the first time the bots could see the path (its t0, or a spike's visibleAt). Returns (entry, why): entry nil with
-- "no_entry" when the touch frame's sweep misses (the touch isn't on the box), "history" when the ball was inside for
-- the whole recorded history (entry = the oldest frame's start).
function ReceiveCoverage.entryOf(
	traj: Trajectory.Trajectory,
	frames: { BodyFrame },
	kind: string,
	t: number,
	earliest: number
): (number?, string?)
	local entry: number? = nil
	for i = #frames, 1, -1 do
		local f = frames[i]
		local a = math.max(f.gPrev, earliest)
		local b = f.g
		if b <= a then
			break -- the path starts after this frame (entry already found, or none)
		end
		local frac = ReceiveCoverage.sweep(traj, f, kind, a, b)
		if frac == nil then
			if entry == nil then
				return nil, "no_entry"
			end
			break
		end
		entry = TouchMath.entryTime(a, b, frac)
		if frac > 0 or a <= earliest then
			return math.min(entry :: number, t), nil
		end
		if i == 1 then
			return math.min(entry :: number, t), "history"
		end
	end
	if entry == nil then
		return nil, "no_entry"
	end
	return math.min(entry :: number, t), nil
end

ReceiveCoverage.TOL = 1 / 60 -- one frame at 60 fps

-- "entry" when the touch is the box entry (t - entry <= tol), else "inside" (see the header).
function ReceiveCoverage.classify(entry: number, t: number, tol: number): string
	if t - entry <= tol + 1e-9 then
		return "entry"
	end
	return "inside"
end

-- Report --------------------------------------------------------------------------------------------------------------

export type Row = { label: string, kind: string, incoming: string, m: Measure }

local function sorted(xs: { number }): { number }
	local s = table.clone(xs)
	table.sort(s)
	return s
end

-- nearest-rank percentile (p in (0, 1]); nil for an empty list
function ReceiveCoverage.percentile(xs: { number }, p: number): number?
	if #xs == 0 then
		return nil
	end
	local s = sorted(xs)
	return s[math.clamp(math.ceil(p * #s), 1, #s)]
end

function ReceiveCoverage.median(xs: { number }): number?
	if #xs == 0 then
		return nil
	end
	local s = sorted(xs)
	local n = #s
	return if n % 2 == 1 then s[(n + 1) / 2] else (s[n / 2] + s[n / 2 + 1]) / 2
end

export type Stat = { n: number, within: { number }, median: number?, p95: number?, max: number? }

-- shares (0..1) within each band, median / p95 / max
function ReceiveCoverage.stat(xs: { number }): Stat
	local within = {}
	for i, band in ReceiveCoverage.BANDS do
		local k = 0
		for _, x in xs do
			if x <= band + 1e-9 then
				k += 1
			end
		end
		within[i] = if #xs > 0 then k / #xs else 0
	end
	local mx = nil
	for _, x in xs do
		mx = if mx == nil then x else math.max(mx, x)
	end
	return {
		n = #xs,
		within = within,
		median = ReceiveCoverage.median(xs),
		p95 = ReceiveCoverage.percentile(xs, 0.95),
		max = mx,
	}
end

local function fmtStat(s: Stat): string
	local function n(x: number?): string
		return if x then string.format("%.2f", x) else "-"
	end
	local shares = {}
	for i in ReceiveCoverage.BANDS do
		shares[i] = string.format("%3.0f", s.within[i] * 100)
	end
	return `{table.concat(shares, "/")} %  med {n(s.median)} p95 {n(s.p95)} max {n(s.max)}`
end

-- The zone keys in report order.
function ReceiveCoverage.zoneKeys(): { string }
	local out = {}
	for _, h in ReceiveContact.HEIGHTS do
		for _, s in ReceiveContact.SIDES do
			table.insert(out, h .. s)
		end
	end
	table.insert(out, ReceiveCoverage.OUTSIDE)
	return out
end

-- Zone counts of a set of rows.
function ReceiveCoverage.zoneCounts(rows: { Row }): { [string]: number }
	local out: { [string]: number } = {}
	for _, r in rows do
		out[r.m.zone] = (out[r.m.zone] or 0) + 1
	end
	return out
end

-- The table: one line per group (all, by kind / incoming, by zone): n, then off / on / on + cheat as
-- "<=0.15/<=0.5/<=1.0 %  med p95 max" of the miss (|gap - radius|, studs), and how many weren't reached for.
function ReceiveCoverage.report(rows: { Row }, notes: { [string]: number }?): { string }
	local lines = {}
	local bands = {}
	for i, b in ReceiveCoverage.BANDS do
		bands[i] = string.format("%.2f", b)
	end
	table.insert(
		lines,
		`miss = |platform point -> ball centre - radius| (studs) at the real touch, 60 fps; shares within {table.concat(
			bands,
			" / "
		)}; off = platform only (row 27's gapOff), on = body layer + lean + platform, cheat = on + ReceiveContact.cheat (CheatMax {P.CheatMax}, not wired yet), on at tc = on had the touch come at the layer's predicted contact (row 27's frame), lead = predicted contact - touch`
	)
	local function group(label: string, sel: { Row })
		local off, on, ch, atTc, lead, unreached = {}, {}, {}, {}, {}, 0
		for _, r in sel do
			table.insert(off, r.m.missOff)
			table.insert(on, r.m.missOn)
			table.insert(ch, r.m.missCheat)
			table.insert(atTc, r.m.missAtTc)
			if r.m.lead then
				table.insert(lead, r.m.lead)
			end
			if not r.m.reached then
				unreached += 1
			end
		end
		if #sel == 0 then
			table.insert(lines, string.format("%-22s n %4d", label, 0))
			return
		end
		table.insert(
			lines,
			string.format(
				"%-22s n %4d  off %s | on %s | cheat %s | on at tc %s | lead med %.2f s | not reached %d",
				label,
				#sel,
				fmtStat(ReceiveCoverage.stat(off)),
				fmtStat(ReceiveCoverage.stat(on)),
				fmtStat(ReceiveCoverage.stat(ch)),
				fmtStat(ReceiveCoverage.stat(atTc)),
				ReceiveCoverage.median(lead) or 0,
				unreached
			)
		)
	end
	group("all", rows)
	local byKey: { [string]: { Row } } = {}
	local keys: { string } = {}
	for _, r in rows do
		local k = `{r.kind}/{r.incoming}`
		if not byKey[k] then
			byKey[k] = {}
			table.insert(keys, k)
		end
		table.insert(byKey[k], r)
	end
	table.sort(keys)
	for _, k in keys do
		group(k, byKey[k])
	end
	for _, z in ReceiveCoverage.zoneKeys() do
		local sel = {}
		for _, r in rows do
			if r.m.zone == z then
				table.insert(sel, r)
			end
		end
		group(`zone {z}`, sel)
	end
	if notes then
		local nk = {}
		for k in notes do
			table.insert(nk, k)
		end
		table.sort(nk)
		local parts = {}
		for _, k in nk do
			table.insert(parts, `{k} {notes[k]}`)
		end
		if #parts > 0 then
			table.insert(lines, "notes: " .. table.concat(parts, ", "))
		end
	end
	return lines
end

-- T-207 report ---------------------------------------------------------------------------------------------------------

-- The ball in the root's own frame from the sweet spot (X right, Y up, Z back), as zoneOf reads it.
function ReceiveCoverage.localOf(root: CFrame, ball: Vector3): Vector3
	return root:VectorToObjectSpace(ball - ReceiveContact.sweetSpot(root, P))
end

-- Q-146's options (item 4), tool-only Params overrides; option 1 needs lane A's pose.
ReceiveCoverage.OPTIONS = table.freeze({
	{ name = "opt2 SlideMax 0.6", over = { SlideMax = 0.6 } },
	{ name = "opt2 SlideMax 0.8", over = { SlideMax = 0.8 } },
	{ name = "opt3 CheatMax 0.75", over = { CheatMax = 0.75 } },
	{ name = "opt2+3 Slide 0.6 Cheat 0.75", over = { SlideMax = 0.6, CheatMax = 0.75 } },
	{ name = "opt2+3 Slide 0.8 Cheat 0.75", over = { SlideMax = 0.8, CheatMax = 0.75 } },
})
ReceiveCoverage.SOURCES = table.freeze({ "none", "entry", "oracle" })
ReceiveCoverage.SIDE_BINS = table.freeze({ 5.5, 6.0 }) -- Outside |side| bins: (reachTotal, 5.5], (5.5, 6.0], > 6.0

export type Item = {
	kind: string,
	incoming: string,
	class: string, -- "entry" | "inside"
	t: number, -- the touch
	entry: number, -- the box entry
	today: Measure, -- T-206's drive (module frame, grid from t0)
	src: { [string]: Measure }, -- aligned grid: none / entry / oracle
	opts: { [string]: { today: Measure, oracle: Measure } },
	d: Vector3, -- the ball at the touch, root-local from the sweet spot
	height: number, -- the ball's height above the root at the touch
}

local function q(xs: { number }, p: number): string
	local v = ReceiveCoverage.percentile(xs, p)
	return if v then string.format("%+.3f", v) else "-"
end

local function med(xs: { number }): string
	local v = ReceiveCoverage.median(xs)
	return if v then string.format("%+.3f", v) else "-"
end

local function pickItems(items: { Item }, pred: (Item) -> boolean): { Item }
	local out = {}
	for _, it in items do
		if pred(it) then
			table.insert(out, it)
		end
	end
	return out
end

local function misses(items: { Item }, get: (Item) -> Measure, cheat: boolean): { number }
	local xs = {}
	for _, it in items do
		local m = get(it)
		table.insert(xs, if cheat then m.missCheat else m.missOn)
	end
	return xs
end

local function fmtShort(s: Stat): string
	local function n(x: number?): string
		return if x then string.format("%.2f", x) else "-"
	end
	local shares = {}
	for i in ReceiveCoverage.BANDS do
		shares[i] = string.format("%3.0f", s.within[i] * 100)
	end
	return `{table.concat(shares, "/")} % med {n(s.median)} p95 {n(s.p95)}`
end

-- The groups items 1-2 report by: all, receives only, dives, then each kind / incoming; each split by class.
local function groups(items: { Item }): { { label: string, sel: { Item } } }
	local out = {}
	table.insert(out, { label = "all", sel = items })
	table.insert(out, {
		label = "receives only",
		sel = pickItems(items, function(it)
			return it.kind == "Receive"
		end),
	})
	local keys, seen = {}, {}
	for _, it in items do
		local k = `{it.kind}/{it.incoming}`
		if not seen[k] then
			seen[k] = true
			table.insert(keys, k)
		end
	end
	table.sort(keys)
	for _, k in keys do
		table.insert(out, {
			label = k,
			sel = pickItems(items, function(it)
				return `{it.kind}/{it.incoming}` == k
			end),
		})
	end
	return out
end

function ReceiveCoverage.report207(items: { Item }, notes: { [string]: number }?): { string }
	local lines = {}
	local function add(s: string)
		table.insert(lines, s)
	end
	local tolMs = math.floor(ReceiveCoverage.TOL * 1000 + 0.5)
	add(
		`T-207 item 1: touch moment (entry = the touch within {tolMs} ms of the box entry; inside = the press / dive began with the ball already in the box). lead = the layer's predicted contact (today, T-206's drive) - the touch; entry - t (s), median [p5 .. p95]`
	)
	for _, g in groups(items) do
		local byClass = { entry = {}, inside = {} }
		local late = 0 -- at entry, but the press began after the skin later in the same frame (the touch = the press)
		for _, it in g.sel do
			table.insert(byClass[it.class], it)
			if it.class == "entry" and it.t - it.entry > 0.001 then
				late += 1
			end
		end
		local parts = {}
		for _, cl in { "entry", "inside" } do
			local sel = byClass[cl]
			local lead, ent = {}, {}
			for _, it in sel do
				if it.today.lead then
					table.insert(lead, it.today.lead :: number)
				end
				table.insert(ent, it.entry - it.t)
			end
			table.insert(
				parts,
				`{cl} {#sel} ({if #g.sel > 0 then string.format("%.0f", #sel / #g.sel * 100) else "0"} %): lead {med(
					lead
				)} [{q(lead, 0.05)} .. {q(lead, 0.95)}], entry-t {med(ent)} [{q(ent, 0.05)} .. {q(
					ent,
					0.95
				)}]`
			)
		end
		add(
			string.format("  %-16s n %4d  ", g.label, #g.sel)
				.. table.concat(parts, " | ")
				.. ` | entry with t - entry > 1 ms (the press later in the entry's frame): {late}`
		)
	end
	add(
		"T-207 item 2: the layer's contact time = none (closest approach, today) / the box entry / the real touch (oracle); aligned grid (a frame on the touch); miss within 0.15/0.5/1.0, median, p95; on | on + cheat"
	)
	for _, g in groups(items) do
		for _, cl in { "all", "entry", "inside" } do
			local sel = if cl == "all"
				then g.sel
				else pickItems(g.sel, function(it)
					return it.class == cl
				end)
			if #sel == 0 then
				continue
			end
			local parts = {}
			for _, src in ReceiveCoverage.SOURCES do
				local function get(it: Item): Measure
					return it.src[src]
				end
				table.insert(
					parts,
					`{src}: {fmtShort(ReceiveCoverage.stat(misses(sel, get, false)))} | {fmtShort(
						ReceiveCoverage.stat(misses(sel, get, true))
					)}`
				)
			end
			add(string.format("  %-16s %-6s n %4d  ", g.label, cl, #sel) .. table.concat(parts, " || "))
		end
	end
	local rec = pickItems(items, function(it)
		return it.kind == "Receive"
	end)
	add(
		"T-207 item 3: receives only (the 80-ish Receive contacts, dives apart), T-206's drive (today): on + cheat"
	)
	local function todayCheat(it: Item): Measure
		return it.today
	end
	add(
		string.format("  %-16s n %4d  ", "receives", #rec)
			.. fmtShort(ReceiveCoverage.stat(misses(rec, todayCheat, true)))
	)
	for _, g in groups(rec) do
		if g.label ~= "all" and g.label ~= "receives only" then
			local s = ReceiveCoverage.stat(misses(g.sel, todayCheat, true))
			local k = math.floor(s.within[2] * #g.sel + 0.5)
			add(
				string.format("  %-16s n %4d  ", g.label, #g.sel)
					.. `{fmtShort(s)}  ({k} / {#g.sel} within 0.5)`
			)
		end
	end
	add(
		"T-207 item 4: Q-146's options on the receives (and all), today's timing (aligned, none) | oracle; on + cheat"
	)
	add("  opt1 (shuffle-lunge far step): n/a (needs the pose)")
	for _, set in { { "receives", rec }, { "all", items } } do
		local label, sel = set[1] :: string, set[2] :: { Item }
		local function base(src: string): string
			local function get(it: Item): Measure
				return it.src[src]
			end
			return fmtShort(ReceiveCoverage.stat(misses(sel, get, true)))
		end
		add(string.format("  %-8s %-28s ", label, "today's Params") .. `{base("none")} | {base("oracle")}`)
		for _, o in ReceiveCoverage.OPTIONS do
			local function getT(it: Item): Measure
				return it.opts[o.name].today
			end
			local function getO(it: Item): Measure
				return it.opts[o.name].oracle
			end
			add(
				string.format("  %-8s %-28s ", label, o.name)
					.. `{fmtShort(ReceiveCoverage.stat(misses(sel, getT, true)))} | {fmtShort(
						ReceiveCoverage.stat(misses(sel, getO, true))
					)}`
			)
		end
	end
	add(
		"T-207 item 4b: budget vs pose at the oracle timing: the budget's own leftover past the cheat (ReceiveContact.budget miss, what the per-axis caps promise) vs the measured on + cheat miss; median, share within 0.5"
	)
	for _, set in
		{
			{ "receives", rec },
			{ "dives", pickItems(items, function(it)
				return it.kind == "Dive"
			end) },
			{
				"Outside",
				pickItems(items, function(it)
					return it.today.zone == ReceiveCoverage.OUTSIDE
				end),
			},
		}
	do
		local label, sel = set[1] :: string, set[2] :: { Item }
		local promised, got = {}, {}
		for _, it in sel do
			local m = it.src.oracle
			table.insert(promised, m.budgetMiss or math.huge)
			table.insert(got, m.missCheat)
		end
		local sp, sg = ReceiveCoverage.stat(promised), ReceiveCoverage.stat(got)
		add(
			string.format(
				"  %-10s n %4d  budget leftover med %.2f, %3.0f %% within 0.5 | measured med %.2f, %3.0f %% within 0.5",
				label,
				#sel,
				sp.median or 0,
				sp.within[2] * 100,
				sg.median or 0,
				sg.within[2] * 100
			)
		)
	end
	local total = ReceiveContact.reachTotal(P)
	local most = total
	for _, o in ReceiveCoverage.OPTIONS do
		most = math.max(most, ReceiveContact.reachTotal(ReceiveCoverage.withParams(o.over)))
	end
	local out = pickItems(items, function(it)
		return it.today.zone == ReceiveCoverage.OUTSIDE
	end)
	add(
		string.format(
			"T-207 item 5: Outside (|side| > reachTotal %.2f) %d; |side| bins (%.2f, %.2f] / (%.2f, %.2f] / > %.2f; height above the root med [min .. max]; within the widest option (%.2f)",
			total,
			#out,
			total,
			ReceiveCoverage.SIDE_BINS[1],
			ReceiveCoverage.SIDE_BINS[1],
			ReceiveCoverage.SIDE_BINS[2],
			ReceiveCoverage.SIDE_BINS[2],
			most
		)
	)
	for _, g in groups(out) do
		if g.label == "receives only" then
			continue
		end
		local bins = { 0, 0, 0 }
		local hs = {}
		local reach = 0
		for _, it in g.sel do
			local s = math.abs(it.d.X)
			local k = if s <= ReceiveCoverage.SIDE_BINS[1]
				then 1
				elseif s <= ReceiveCoverage.SIDE_BINS[2] then 2
				else 3
			bins[k] += 1
			table.insert(hs, it.height)
			if s <= most + 1e-9 then
				reach += 1
			end
		end
		add(
			string.format(
				"  %-16s n %4d  bins %d / %d / %d  height ",
				g.label,
				#g.sel,
				bins[1],
				bins[2],
				bins[3]
			)
				.. `{med(hs)} [{q(hs, 0.0001)} .. {q(hs, 1)}]  within {string.format("%.2f", most)}: {reach}`
		)
	end
	if notes then
		local nk = {}
		for k in notes do
			table.insert(nk, k)
		end
		table.sort(nk)
		local parts = {}
		for _, k in nk do
			table.insert(parts, `{k} {notes[k]}`)
		end
		if #parts > 0 then
			add("notes: " .. table.concat(parts, ", "))
		end
	end
	return lines
end

return ReceiveCoverage
