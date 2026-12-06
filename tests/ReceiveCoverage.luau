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
local ArmReach = require("../src/shared/ArmReach")
local Config = require("../src/shared/Config") :: any
local MatchLog = require("../src/shared/MatchLog")
local PoseMath = require("../src/shared/PoseMath")
local ReceiveContact = require("../src/shared/ReceiveContact")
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
}

local function platformGap(
	root: CFrame,
	pose: PoseMath.Pose,
	lean: number,
	f: ReceiveContact.FrameOut,
	ball: Vector3
): (number, Vector3)
	local leaned = ArmReach.lean("Receive", root, pose, f.target, RIG, lean, f.w)
	local torso = ArmReach.torsoFrame(root, leaned, RIG)
	local solved = ArmReach.solvePlatform(torso, leaned, f.target, RIG, SOFT, P.Proximal, P.Passes)
	local posed = leaned
	for _, s in ArmReach.Arms.Receive do
		local a = solved[s]
		posed = ArmReach.apply(posed, s, a[1], a[2], a[3], a[4], f.w)
	end
	local pp = ArmReach.platformPoint(torso, posed, RIG, P.Proximal)
	return (pp - ball).Magnitude, pp
end

-- The forearm platform point of the plain Stance (no layer, no solve).
local function stanceGap(root: CFrame, ball: Vector3): (number, Vector3)
	local torso = ArmReach.torsoFrame(root, STANCE, RIG)
	local pp = ArmReach.platformPoint(torso, STANCE, RIG, P.Proximal)
	return (pp - ball).Magnitude, pp
end

-- The on-gap (with the lean by the budget's spine share) and the off-gap of a frame; the Stance's own point when the
-- frame has no contact or no IK weight (not reached for).
local function gapsOf(
	root: CFrame,
	f: ReceiveContact.FrameOut?,
	pose: PoseMath.Pose,
	ball: Vector3
): (number, number, Vector3, boolean)
	if f and f.w > 1e-3 then
		local lr = ReceiveContact.leanReach(P)
		local need = if lr > 0
			then math.clamp(Vector3.new(f.b.spine.X, 0, f.b.spine.Z).Magnitude / lr, 0, 1)
			else 0
		local gapOn, ppOn = platformGap(root, pose, P.MaxLean * need, f, ball)
		local gapOff = platformGap(root, STANCE, Config.Anim.Reach.Lean, f, ball)
		return gapOn, gapOff, ppOn, true
	end
	local g, pp = stanceGap(root, ball)
	return g, g, pp, false
end

-- Drive the layer on `traj` (root held) at `fps` from traj.t0 and measure on the frame nearest `tAt`; the drive goes
-- on (no touch) to the layer's own predicted contact for `missAtTc` (row 27's frame: nearest tc with w > 1e-3).
function ReceiveCoverage.measure(traj: Trajectory.Trajectory, root: CFrame, tAt: number, fps: number): Measure
	local R = ReceiveCoverage.RADIUS
	local dt = 1 / fps
	local base = PoseMath.anklePoints(STANCE, LEGS.hipHalfWidth, LEGS.thigh, LEGS.shin)
	local st: ReceiveContact.FrameState = {}
	local prev: ReceiveContact.BodyPrev? = nil
	local frames = math.max(0, math.floor((tAt - traj.t0) / dt + 0.5))
	local atF: ReceiveContact.FrameOut? = nil
	local atPose: PoseMath.Pose = STANCE
	local tLast = traj.t0
	local tcF: ReceiveContact.FrameOut? = nil
	local tcPose: PoseMath.Pose = STANCE
	local tcT, bestDt = 0, math.huge
	local i = 0
	while true do
		local t = traj.t0 + i * dt
		local f = ReceiveContact.frame(st, traj, t, dt, root, R, P)
		local pose = STANCE
		if f then
			local out, info = ReceiveContact.body(STANCE, f.b, f.zones, f.bw, LEGS, base, P, prev, dt)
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
	local gapOn, gapOff, ppOn, reached = gapsOf(root, f, atPose, ball)
	local tc = if f then f.tc else nil
	local missOn = math.abs(gapOn - R)
	-- the cheat moves the drawn ball toward resting on the platform: the error is (gap - R) along the platform -> ball
	-- line; ReceiveContact.cheat caps it (vertical first) and eases it in before the predicted contact
	local missCheat = missOn
	if missOn > 0 then
		local u = ball - ppOn
		u = if u.Magnitude > 1e-9 then u.Unit else Vector3.yAxis
		local err = u * (gapOn - R) -- ball - its resting point
		local nudge = ReceiveContact.cheat(-err, tLast, tc or tAt, P)
		missCheat = (err + nudge).Magnitude
	end
	local missAtTc = math.huge
	if tcF then
		local g = gapsOf(root, tcF, tcPose, Trajectory.positionAt(traj, tcT))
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
	}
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

return ReceiveCoverage
