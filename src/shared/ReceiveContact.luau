--!strict
-- ReceiveContact (T-202 part 1; the human 10:40 AM PST Dec 5: "when receiving the ball your arms should meet the ball in
-- your hitbox rather than just reflecting off", pick "lean to make up the distance, kind of like a lunge";
-- docs/research/library/RECEIVE_CONTACT.md §4.2). Pure maths for the receive-contact layer; BodyAnimator wires it in
-- part 2 (zone keys, the platform IK on the forearms, the contact key on time, the recoil after the IK). Client
-- presentation only: the hitbox, the touch timing, the server and the sim never read it (the hash doesn't move).
--
--   * sweetSpot(root, p): the platform sweet spot, Forward studs ahead of and Up above the root, turning with it
--     (= BallPhysicsEditor.RootOffset.Receive: Back 1.4, Down 0.2).
--   * predict(traj, now, sweet, p, entryT?): the predicted contact { tc, pc, miss } on the drawn path: the closest
--     approach of the ball's centre to the sweet spot over [now, now + Horizon] (a scan then a golden-section refine),
--     or, when `entryT` is given (a buffered press or a bot: the touch fires the moment the ball meets the box skin) and
--     lies in [now, now + Horizon], that entry, early or late (R-207: the entry *is* the touch, even when the closest
--     approach comes first, outside the box). nil when the closest approach is past PredictRadius (never for a given entry).
--   * spring(state, goal, dt, p): `pc` smoothed by a critically damped spring (half-life HalfLife, speed capped at
--     MaxSpeed); a goal that jumps more than Repick studs from the last goal flags a zone re-pick (`repicked`), which
--     zoneBlend inertializes over Inertia s.
--   * budget(d, p): splits the needed horizontal reach `d` (studs, root-local, from the sweet spot to `pc`) in order
--     lunge (the zone pose, LungeReach) -> hips (HipShift) -> spine (LeanReach = SpineHeight x sin MaxLean) -> foot
--     slide (SlideMax) -> ball cheat (CheatMax); what's left is `miss` (the visible miss the research allows).
--   * zoneWeights(side, height): the 3 x 3 zone blend (low / waist / high x left / centre / right) by tent weights; the
--     nine weights sum to 1. `side` in [-1, 1] (= the lunge share's X / LungeReach, right +), `height` = the contact's
--     height above the root (studs) against LowY / WaistY / HighY.
--   * zoneBlend(from, to, since, p): from -> to over Inertia s (smoothstep) after a re-pick.
--   * rateLimit(prev, goal, maxSpeed, dt): a vector moved toward `goal` by at most maxSpeed x dt (the hips' 12 studs/s).
--   * ramp(t, start, full): 0 before `start`, smoothstep to 1 at `full`.
--   * ikWeight(t, tc, frame, p): the platform IK's weight: 0 until tc - IkLead, full by tc - IkFull, held until
--     tc + one frame, then out over IkRelease s.
--   * leanDeg(t, tc, share, p): the spine lean (deg, <= MaxLean) from tc - LeanLead, by the spine's share of the reach.
--   * stepLimit(dt, t, tc, p): the most a joint may turn this frame (deg): Rate x dt (LastRate in the last LastWindow s
--     before tc), never above FrameCap.
--   * platform(ball, vIn, vOut, radius, toBall, dig, p): the forearm target on the ball's surface along the platform
--     normal n = normalize(normalize(-vIn) + normalize(vOut)) (tipped up DigBias deg on a dig), and n. The platform stays
--     on the body's side of the ball: a normal pointing back at the body (along -toBall) is flattened.
--   * forearmPoint(lWrist, rWrist, lElbow, rElbow, proximal): the platform point, `proximal` studs up each forearm from
--     the wrist, midway between the arms (the IK aims this, not the hands).
--   * cheat(gap, t, tc, p): the drawn ball's draw-only offset toward the platform at time t (eased in over the CheatLead s
--     before tc, capped at CheatMax with the vertical part first); a gap within the cap is closed fully on the first frame
--     at or after tc. decay(offset, along, since, p): `since` s after the touch the sideways part is gone by SideTime s and
--     the along-path part is x AlongDecay per 60-fps frame (AlongDecay ^ (since x 60)). Seconds, not frames (R-206: the
--     same look at 30 / 60 / 144 fps).

local Trajectory = require("./Trajectory")

local ReceiveContact = {}

-- Config.Anim.ReceiveContact (live through Tune). Studs, seconds, degrees.
export type Params = {
	Forward: number, -- studs: the sweet spot ahead of the root
	Up: number, -- studs: ... and above it
	Horizon: number, -- s of drawn path the prediction scans
	ScanStep: number, -- s between scan samples (then refined)
	PredictRadius: number, -- studs: a closest approach further than this from the sweet spot is no contact
	HalfLife: number, -- s: the pc spring's half-life
	MaxSpeed: number, -- studs/s: the pc spring's speed cap
	Repick: number, -- studs: a goal jump past this re-picks the zone
	Inertia: number, -- s: the zone re-pick blend
	ZoneLead: number, -- s before tc the zone pose starts blending in
	LungeReach: number, -- studs the lunge (side zone pose) reaches
	HipShift: number, -- studs the root / hips shift toward pc
	HipSpeed: number, -- studs/s cap on the hip shift
	SpineHeight: number, -- studs from the hips to the shoulder line (the lean's lever)
	MaxLean: number, -- deg the spine leans toward the ball
	LeanLead: number, -- s before tc the lean starts
	SlideMax: number, -- studs the feet may slide on the widest balls (human pick)
	LowY: number, -- studs above the root: the low zone's centre
	WaistY: number, -- studs: the waist zone's centre
	HighY: number, -- studs: the high zone's centre
	IkLead: number, -- s before tc the platform IK starts
	IkFull: number, -- s before tc it is full
	IkRelease: number, -- s it blends out after tc + one frame
	Rate: number, -- deg/s a joint may turn (6 deg a 60-fps frame)
	LastRate: number, -- deg/s in the last LastWindow s before tc (12 a 60-fps frame)
	LastWindow: number, -- s
	FrameCap: number, -- deg: never more in one frame, any fps
	Proximal: number, -- studs up the forearm from the wrist: the platform point
	DigSpeed: number, -- studs/s: an incoming ball at or above this is a dig
	DigBias: number, -- deg the normal tips up on a dig
	CheatMax: number, -- studs the drawn ball may be nudged
	CheatLead: number, -- s before tc the cheat eases in over (R-206)
	SideTime: number, -- s after the touch the sideways cheat is gone in (R-206)
	AlongDecay: number, -- per 60-fps frame: the along-path cheat's decay after the touch (applied as ^ (s x 60))
	On: number, -- T-202 part 2a: 1 = the platform layer drives the Receive reach (0 = T-161's hands on the ball)
	PassRise: number, -- T-202 part 2a: the nominal pass before the touch rises PassRise : 1 along the facing
	Passes: number, -- T-202 part 2a: forearm-point solve passes (ArmReach.solvePlatform), stops under 0.01 studs
}

export type Contact = { tc: number, pc: Vector3, miss: number }
export type Spring = { pos: Vector3, vel: Vector3, goal: Vector3?, repicked: boolean }
export type Budget = {
	lunge: Vector3,
	hips: Vector3,
	spine: Vector3,
	slide: Vector3,
	cheat: Vector3,
	miss: number,
}
export type Zones = { [string]: number }

ReceiveContact.HEIGHTS = table.freeze({ "Low", "Waist", "High" })
ReceiveContact.SIDES = table.freeze({ "Left", "Centre", "Right" })

local GOLDEN = (math.sqrt(5) - 1) / 2
local LN2 = math.log(2)

local function finite(x: number): boolean
	return x == x and x ~= math.huge and x ~= -math.huge
end

local function smooth(u: number): number
	u = math.clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- The platform sweet spot for a root at `root` (the rig faces its LookVector).
function ReceiveContact.sweetSpot(root: CFrame, p: Params): Vector3
	local look = flat(root.LookVector)
	local facing = if look.Magnitude > 1e-6 then look.Unit else Vector3.new(0, 0, -1)
	return root.Position + facing * p.Forward + Vector3.yAxis * p.Up
end

-- The predicted contact (see the header).
function ReceiveContact.predict(
	traj: Trajectory.Trajectory,
	now: number,
	sweet: Vector3,
	p: Params,
	entryT: number?
): Contact?
	local function dist(t: number): number
		return (Trajectory.positionAt(traj, t) - sweet).Magnitude
	end
	local step = math.max(p.ScanStep, 1e-3)
	local n = math.max(1, math.ceil(p.Horizon / step))
	local bestI, best = 0, dist(now)
	for i = 1, n do
		local d = dist(now + i * step)
		if d < best then
			bestI, best = i, d
		end
	end
	-- golden-section refine in the bracket round the best sample
	local a, b = now + math.max(bestI - 1, 0) * step, now + math.min(bestI + 1, n) * step
	local c, d = b - GOLDEN * (b - a), a + GOLDEN * (b - a)
	local fc, fd = dist(c), dist(d)
	for _ = 1, 40 do
		if b - a < 1e-5 then
			break
		end
		if fc < fd then
			b, d, fd = d, c, fc
			c = b - GOLDEN * (b - a)
			fc = dist(c)
		else
			a, c, fc = c, d, fd
			d = a + GOLDEN * (b - a)
			fd = dist(d)
		end
	end
	local tc = (a + b) / 2
	if dist(tc) > best then
		tc = now + bestI * step
	end
	local miss = dist(tc)
	if entryT and finite(entryT) and entryT >= now and entryT <= now + p.Horizon then
		-- R-207: a given box entry is the touch (a buffered press / a bot fires on it), whether it comes before or after
		-- the closest approach; the ball is in the box then, so no PredictRadius test.
		tc = entryT
		miss = dist(tc)
	elseif miss > p.PredictRadius then
		return nil
	end
	return { tc = tc, pc = Trajectory.positionAt(traj, tc), miss = miss }
end

-- One step of the pc spring toward `goal` (see the header). A fresh state (nil) starts at the goal.
function ReceiveContact.spring(state: Spring?, goal: Vector3, dt: number, p: Params): Spring
	if not state then
		return { pos = goal, vel = Vector3.zero, goal = goal, repicked = false }
	end
	local repicked = state.goal ~= nil and (goal - (state.goal :: Vector3)).Magnitude > p.Repick
	if not (dt > 0) then
		return { pos = state.pos, vel = state.vel, goal = goal, repicked = repicked }
	end
	-- critically damped (Holden's halflife form): y = 2 ln2 / halflife
	local y = 2 * LN2 / math.max(p.HalfLife, 1e-4)
	local j0 = state.pos - goal
	local j1 = state.vel + j0 * y
	local e = math.exp(-y * dt)
	local pos = goal + (j0 + j1 * dt) * e
	local vel = (state.vel - j1 * (y * dt)) * e
	-- the speed cap: never further than MaxSpeed x dt from the last position, never faster than MaxSpeed
	local move = pos - state.pos
	local cap = p.MaxSpeed * dt
	if move.Magnitude > cap then
		pos = state.pos + move.Unit * cap
	end
	if vel.Magnitude > p.MaxSpeed then
		vel = vel.Unit * p.MaxSpeed
	end
	return { pos = pos, vel = vel, goal = goal, repicked = repicked }
end

local function share(rest: number, cap: number): number
	return math.clamp(rest, 0, math.max(cap, 0))
end

-- The lean's reach (studs) at MaxLean.
function ReceiveContact.leanReach(p: Params): number
	return p.SpineHeight * math.sin(math.rad(p.MaxLean))
end

-- Splits the horizontal reach `d` (root-local studs, Y ignored) across the layers, in order (see the header).
function ReceiveContact.budget(d: Vector3, p: Params): Budget
	local h = flat(d)
	local len = h.Magnitude
	local dir = if len > 1e-9 then h / len else Vector3.zero
	local rest = len
	local function take(cap: number): Vector3
		local s = share(rest, cap)
		rest -= s
		return dir * s
	end
	local lunge = take(p.LungeReach)
	local hips = take(p.HipShift)
	local spine = take(ReceiveContact.leanReach(p))
	local slide = take(p.SlideMax)
	local cheat = take(p.CheatMax)
	return { lunge = lunge, hips = hips, spine = spine, slide = slide, cheat = cheat, miss = rest }
end

local function tent(x: number, centre: number, lo: number, hi: number): number
	-- 1 at `centre`, 0 at the neighbouring centres lo / hi (clamped outside the end ones by the caller)
	if x <= centre then
		return if centre <= lo then 1 else math.clamp((x - lo) / (centre - lo), 0, 1)
	end
	return if hi <= centre then 1 else math.clamp((hi - x) / (hi - centre), 0, 1)
end

-- The 3 x 3 zone weights (keys "<Height><Side>", e.g. "WaistCentre", "LowLeft"); they sum to 1.
function ReceiveContact.zoneWeights(side: number, height: number, p: Params): Zones
	local s = math.clamp(if finite(side) then side else 0, -1, 1)
	local y = math.clamp(if finite(height) then height else p.WaistY, p.LowY, p.HighY)
	local sw = {
		Left = tent(s, -1, -1, 0),
		Centre = tent(s, 0, -1, 1),
		Right = tent(s, 1, 0, 1),
	}
	local hw = {
		Low = tent(y, p.LowY, p.LowY, p.WaistY),
		Waist = tent(y, p.WaistY, p.LowY, p.HighY),
		High = tent(y, p.HighY, p.WaistY, p.HighY),
	}
	local out: Zones = {}
	for _, hn in ReceiveContact.HEIGHTS do
		for _, sn in ReceiveContact.SIDES do
			out[hn .. sn] = hw[hn] * sw[sn]
		end
	end
	return out
end

-- from -> to over Inertia s after a re-pick (`since` = s since the re-pick).
function ReceiveContact.zoneBlend(from: Zones, to: Zones, since: number, p: Params): Zones
	local u = if p.Inertia > 0 then smooth(since / p.Inertia) else 1
	local out: Zones = {}
	for k, v in to do
		out[k] = (from[k] or 0) * (1 - u) + v * u
	end
	for k, v in from do
		if out[k] == nil then
			out[k] = v * (1 - u)
		end
	end
	return out
end

function ReceiveContact.rateLimit(prev: Vector3, goal: Vector3, maxSpeed: number, dt: number): Vector3
	local d = goal - prev
	local cap = math.max(maxSpeed * dt, 0)
	if d.Magnitude <= cap then
		return goal
	end
	return prev + d.Unit * cap
end

function ReceiveContact.ramp(t: number, start: number, full: number): number
	if full <= start then
		return if t >= full then 1 else 0
	end
	return smooth((t - start) / (full - start))
end

function ReceiveContact.ikWeight(t: number, tc: number, frame: number, p: Params): number
	local hold = tc + math.max(frame, 0)
	if t <= hold then
		return ReceiveContact.ramp(t, tc - p.IkLead, tc - p.IkFull)
	end
	if not (p.IkRelease > 0) then
		return 0
	end
	return 1 - smooth((t - hold) / p.IkRelease)
end

function ReceiveContact.leanDeg(t: number, tc: number, spineShare: number, p: Params): number
	local lr = ReceiveContact.leanReach(p)
	local need = if lr > 0 then math.clamp(spineShare / lr, 0, 1) else 0
	return p.MaxLean * need * ReceiveContact.ramp(t, tc - p.LeanLead, tc - p.IkFull)
end

function ReceiveContact.stepLimit(dt: number, t: number, tc: number, p: Params): number
	local late = t >= tc - p.LastWindow and t <= tc
	return math.min((if late then p.LastRate else p.Rate) * math.max(dt, 0), p.FrameCap)
end

-- The platform target and normal (see the header). `toBall` = horizontal direction from the body to the ball.
function ReceiveContact.platform(
	ball: Vector3,
	vIn: Vector3,
	vOut: Vector3,
	radius: number,
	toBall: Vector3,
	dig: boolean,
	p: Params
): (Vector3, Vector3)
	local a = if vIn.Magnitude > 1e-6 then -vIn.Unit else Vector3.yAxis
	local b = if vOut.Magnitude > 1e-6 then vOut.Unit else Vector3.yAxis
	local n = a + b
	n = if n.Magnitude > 1e-6 then n.Unit else Vector3.yAxis
	if dig and p.DigBias ~= 0 then
		local axis = n:Cross(Vector3.yAxis)
		if axis.Magnitude > 1e-6 then
			local up = math.acos(math.clamp(n.Y, -1, 1))
			n = CFrame.fromAxisAngle(axis.Unit, math.min(math.rad(p.DigBias), up)):VectorToWorldSpace(n)
		end
	end
	local tb = flat(toBall)
	if tb.Magnitude > 1e-6 then
		local u = tb.Unit
		local back = n:Dot(u)
		if back < 0 then -- the normal points back at the body: the platform would sit past the ball
			n = n - u * back
			n = if n.Magnitude > 1e-6 then n.Unit else Vector3.yAxis
		end
	end
	return ball - n * radius, n
end

function ReceiveContact.forearmPoint(
	lWrist: Vector3,
	rWrist: Vector3,
	lElbow: Vector3,
	rElbow: Vector3,
	proximal: number
): Vector3
	local function up(w: Vector3, e: Vector3): Vector3
		local d = e - w
		return if d.Magnitude > 1e-9 then w + d.Unit * math.min(proximal, d.Magnitude) else w
	end
	return (up(lWrist, lElbow) + up(rWrist, rElbow)) / 2
end

-- The draw-only nudge at time `t` toward closing `gap`: eased in over [tc - CheatLead, tc], full from tc on (R-206).
function ReceiveContact.cheat(gap: Vector3, t: number, tc: number, p: Params): Vector3
	local ease = if p.CheatLead > 0
		then math.clamp((t - (tc - p.CheatLead)) / p.CheatLead, 0, 1)
		else (if t >= tc then 1 else 0)
	local want = gap * ease
	local cap = math.max(p.CheatMax, 0)
	if want.Magnitude <= cap then
		return want
	end
	local vy = math.clamp(want.Y, -cap, cap)
	local room = math.sqrt(math.max(cap * cap - vy * vy, 0))
	local h = flat(want)
	local hm = h.Magnitude
	local hs = if hm > 1e-9 then h / hm * math.min(hm, room) else Vector3.zero
	return Vector3.new(hs.X, vy, hs.Z)
end

-- The cheat `since` s after the touch: the part across `along` (the outgoing path) gone by SideTime s (linear), the
-- part along it x AlongDecay per 60-fps frame (R-206: seconds, so 30 / 60 / 144 fps look the same).
function ReceiveContact.decay(offset: Vector3, along: Vector3, since: number, p: Params): Vector3
	local u = if along.Magnitude > 1e-9 then along.Unit else Vector3.zero
	local a = u * offset:Dot(u)
	local s = offset - a
	local sec = math.max(since, 0)
	local sk = if p.SideTime > 0 then math.clamp(1 - sec / p.SideTime, 0, 1) else 0
	return a * (p.AlongDecay ^ (sec * 60)) + s * sk
end

-- T-202 part 2a: the pre-contact platform layer, one character, one frame (BodyAnimator's Receive reach).
export type FrameState = { spring: Spring?, tc: number?, pc: Vector3? }
export type FrameOut = { w: number, target: Vector3, n: Vector3, tc: number, pc: Vector3, miss: number }

-- The nominal outgoing pass for the platform normal before the touch (the server's real path isn't known yet): up and
-- forward along the root's facing, PassRise : 1.
function ReceiveContact.passDir(root: CFrame, p: Params): Vector3
	local look = flat(root.LookVector)
	local f = if look.Magnitude > 1e-6 then look.Unit else Vector3.new(0, 0, -1)
	return (f + Vector3.yAxis * math.max(p.PassRise, 0)).Unit
end

-- The whole reach budget (studs): lunge + hips + spine + slide + cheat.
function ReceiveContact.reachTotal(p: Params): number
	return p.LungeReach + p.HipShift + ReceiveContact.leanReach(p) + p.SlideMax + p.CheatMax
end

-- 1 while the predicted miss is within the reach budget, fading to 0 at PredictRadius (a ball passing a body further
-- than it can reach gets no platform).
function ReceiveContact.gate(miss: number, p: Params): number
	local full = ReceiveContact.reachTotal(p)
	if not finite(miss) then
		return 0
	end
	if miss <= full then
		return 1
	end
	if p.PredictRadius <= full then
		return 0
	end
	return 1 - smooth((miss - full) / (p.PredictRadius - full))
end

-- Each of `next`'s angles moved at most `cap` degrees from `prev`'s (nil prev: `next` as is).
function ReceiveContact.limitAngles(prev: { number }?, next: { number }, cap: number): { number }
	if not prev then
		return table.clone(next)
	end
	local out = table.create(#next)
	for i, v in next do
		local a = prev[i]
		out[i] = if a == nil then v else math.clamp(v, a - cap, a + cap)
	end
	return out
end

-- One frame of the pre-contact layer on the drawn path `traj` at its time `t` (the drawn ball's server time): predict,
-- spring pc, place the platform on the smoothed ball along the platform normal, weight it by the IK envelope x the
-- reach gate. Once the closest approach is behind (the scan's best is its first sample), the last contact time and
-- point are kept, so a ball that passes untouched lets go after tc + one frame like a touched one. nil = no contact
-- ahead (the state is cleared).
function ReceiveContact.frame(
	state: FrameState,
	traj: Trajectory.Trajectory,
	t: number,
	dt: number,
	root: CFrame,
	radius: number,
	p: Params
): FrameOut?
	local sweet = ReceiveContact.sweetSpot(root, p)
	local c = ReceiveContact.predict(traj, t, sweet, p)
	if c == nil then
		state.spring, state.tc, state.pc = nil, nil, nil
		return nil
	end
	local tc, goal = c.tc, c.pc
	if tc - t <= 1e-4 then -- the ball is at or past its closest approach
		if state.tc == nil or state.pc == nil then
			return nil -- first seen already leaving: never reached for
		end
		tc, goal = state.tc :: number, state.pc :: Vector3
	else
		state.tc, state.pc = tc, goal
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
	local w = ReceiveContact.ikWeight(t, tc, dt, p) * ReceiveContact.gate(c.miss, p)
	return { w = w, target = target, n = n, tc = tc, pc = sp.pos, miss = c.miss }
end

return ReceiveContact
