--!strict
-- R-117 / R-125: a pure twitch / stuck detector over actor tracks (MatchSim's onFrame, tools/stuck_detect; T-120's live
-- report feeds it the recorded tracks the same way, at any sample rate). One sample per actor per frame: game time, root
-- position, the task goal (nil = none), when the plan means to be there (`goalAt`, optional) and whether the sample
-- counts (`live`: the rally is in play and the body is free to move: not in the air, diving, charging a jump or holding
-- the serve). A sample that doesn't count clears that actor's window, so dead-ball time and busy bodies never make an
-- event.
--
-- Over the last WINDOW s of counting samples (the window must be fully covered), with the goal > GOAL_FAR studs away
-- (X / Z) at every sample in it, and net displacement < NET_MAX:
--   goal stable (it moved < GOAL_FAR over the window: no re-plan) and the distance to it shrank by < NET_MAX: a FAILURE,
--   whatever the path sum (R-125: a body pressed against something jitters by a few hundredths of a stud, and the path
--   sum depends on the sample rate). Kind:
--     twitch    path > TWITCH_PATH x hz / 60 (the R-117 threshold at 60 Hz, scaled to the window's sample rate) or the
--               heading reverses (> 90 deg between two sample moves) at least MIN_REVERSALS times: it moves but goes nowhere
--     stuck     otherwise (it doesn't move)
--     Exempt (on schedule): the last sample's `goalAt` leaves so much time that the speed still needed,
--     (goalDist - GOAL_FAR) / (goalAt - t), is < NET_MAX / WINDOW (a bot timing its arrival may wait or walk slowly).
--   goal moved (a re-plan inside the window):
--     twitch      the goal itself jumped (> GOAL_FAR between two samples) at least MIN_REVERSALS times: the plan flaps
--     turnaround  path > TWITCH_PATH x hz / 60: out and back after a re-plan (e.g. a cover run on the set, then back to
--                 defence on the spike). Normal play; counted, never a failure.
-- An episode opens the first frame its condition holds and lasts while it holds; each episode is one event. A failure
-- episode stays one event while the window keeps failing, even if its kind flips (stuck <-> twitch; a stuck episode
-- that starts twitching is upgraded to twitch).

local StuckDetect = {}

StuckDetect.WINDOW = 1.0 -- s
StuckDetect.GOAL_FAR = 1.0 -- studs
StuckDetect.NET_MAX = 0.5 -- studs
StuckDetect.TWITCH_PATH = 2.0 -- studs at 60 Hz (scaled by hz / 60)
StuckDetect.MIN_REVERSALS = 4 -- two back-and-forth cycles in WINDOW; a ball event re-plan (set, commit, spike) makes at most ~2
StuckDetect.FAILURES = { twitch = true, stuck = true } -- the kinds R-117 asks to be 0

local EPS = 1e-6

export type Sample = {
	t: number,
	x: number,
	z: number,
	far: boolean,
	goal: Vector3,
	gd: number,
	goalAt: number?,
}

export type Event = {
	id: number,
	kind: string, -- "twitch" | "turnaround" | "stuck"
	reversals: number,
	at: number, -- game time the episode was first seen (the window's end)
	from: number, -- the window's start
	untilT: number, -- the last frame it still held
	net: number, -- at the first frame
	path: number,
	goalDist: number, -- at the first frame
	pos: Vector3, -- at the first frame
	goal: Vector3,
	info: { [string]: any }?, -- the caller's context at the first frame (task kind, rally, ...)
}

type Track = { samples: { Sample }, head: number, open: Event? }

export type Detector = { tracks: { [number]: Track }, events: { Event } }

function StuckDetect.new(): Detector
	return { tracks = {}, events = {} }
end

local function flatDist(ax: number, az: number, bx: number, bz: number): number
	local dx, dz = ax - bx, az - bz
	return math.sqrt(dx * dx + dz * dz)
end

-- The twitch path threshold for a window sampled at `hz` (R-125: the path sum grows with the sample rate).
function StuckDetect.twitchPath(hz: number): number
	return StuckDetect.TWITCH_PATH * hz / 60
end

-- Whether the last sample is on schedule: the plan's arrival time leaves a speed < NET_MAX / WINDOW still needed.
function StuckDetect.onSchedule(last: Sample): boolean
	local at = last.goalAt
	if at == nil then
		return false
	end
	local need = (last.gd - StuckDetect.GOAL_FAR) / math.max(at - last.t, EPS)
	return need < StuckDetect.NET_MAX / StuckDetect.WINDOW
end

-- The condition over a window of samples s[i0..#s] (already trimmed to WINDOW): kind or nil, net, path, reversals.
function StuckDetect.classify(s: { Sample }, i0: number): (string?, number, number, number)
	local first, last = s[i0], s[#s]
	if not first.far or #s <= i0 then
		return nil, 0, 0, 0
	end
	local path, reversals, goalMove, goalJumps = 0, 0, 0, 0
	local px, pz = 0, 0 -- the last non-zero sample move
	local g0 = first.goal
	for i = i0 + 1, #s do
		local si, sp = s[i], s[i - 1]
		if not si.far then
			return nil, 0, 0, 0
		end
		local dx, dz = si.x - sp.x, si.z - sp.z
		local step = math.sqrt(dx * dx + dz * dz)
		path += step
		if step > 1e-4 then
			if (px ~= 0 or pz ~= 0) and dx * px + dz * pz < 0 then
				reversals += 1
			end
			px, pz = dx, dz
		end
		goalMove = math.max(goalMove, flatDist(si.goal.X, si.goal.Z, g0.X, g0.Z))
		if flatDist(si.goal.X, si.goal.Z, sp.goal.X, sp.goal.Z) > StuckDetect.GOAL_FAR then
			goalJumps += 1
		end
	end
	local net = flatDist(last.x, last.z, first.x, first.z)
	if net >= StuckDetect.NET_MAX then
		return nil, net, path, reversals
	end
	local hz = (#s - i0) / math.max(last.t - first.t, EPS)
	local twitchPath = StuckDetect.twitchPath(hz)
	if goalMove < StuckDetect.GOAL_FAR then
		if first.gd - last.gd >= StuckDetect.NET_MAX or StuckDetect.onSchedule(last) then
			return nil, net, path, reversals
		end
		local twitch = path > twitchPath or reversals >= StuckDetect.MIN_REVERSALS
		return if twitch then "twitch" else "stuck", net, path, reversals
	end
	if goalJumps >= StuckDetect.MIN_REVERSALS then
		return "twitch", net, path, reversals
	elseif path > twitchPath then
		return "turnaround", net, path, reversals
	end
	return nil, net, path, reversals
end

local function close(tr: Track)
	tr.open = nil
end

-- Clears `id`'s window (dead ball, a busy body, the actor left) and ends its open episode.
function StuckDetect.reset(d: Detector, id: number)
	local tr = d.tracks[id]
	if tr then
		tr.samples, tr.head = {}, 1
		close(tr)
	end
end

-- One frame of actor `id`. `goalAt` (optional) = the game time the plan means to reach `goal` (the on-schedule
-- exemption; nil = none). Returns the event it opened (nil = none / an episode already open).
function StuckDetect.push(
	d: Detector,
	id: number,
	t: number,
	pos: Vector3,
	goal: Vector3?,
	live: boolean,
	info: { [string]: any }?,
	goalAt: number?
): Event?
	if not live or goal == nil then
		StuckDetect.reset(d, id)
		return nil
	end
	local tr = d.tracks[id]
	if not tr then
		tr = { samples = {}, head = 1, open = nil }
		d.tracks[id] = tr
	end
	local s = tr.samples
	local lastS = s[#s]
	if lastS and t <= lastS.t then
		return nil -- game time stood still (a freeze) or went back: no sample
	end
	local g = goal :: Vector3
	local goalDist = flatDist(g.X, g.Z, pos.X, pos.Z)
	table.insert(s, {
		t = t,
		x = pos.X,
		z = pos.Z,
		far = goalDist > StuckDetect.GOAL_FAR,
		goal = g,
		gd = goalDist,
		goalAt = goalAt,
	})
	-- trim: keep the newest sample at / before t - WINDOW as the window's start
	while tr.head + 1 <= #s and s[tr.head + 1].t <= t - StuckDetect.WINDOW + EPS do
		tr.head += 1
	end
	if tr.head > 256 then -- compact now and then (the window is ~60 samples at 60 fps)
		local keep = table.move(s, tr.head, #s, 1, {})
		tr.samples, tr.head = keep, 1
		s = keep
	end
	if s[tr.head].t > t - StuckDetect.WINDOW + EPS then
		close(tr) -- the window isn't covered yet
		return nil
	end
	local kind, net, path, reversals = StuckDetect.classify(s, tr.head)
	local open = tr.open
	if kind == nil then
		close(tr)
		return nil
	end
	if open and (open.kind == kind or (StuckDetect.FAILURES[open.kind] and StuckDetect.FAILURES[kind])) then
		open.untilT = t
		if kind == "twitch" then
			open.kind = "twitch"
		end
		open.reversals = math.max(open.reversals, reversals)
		return nil
	end
	local ev: Event = {
		id = id,
		kind = kind,
		reversals = reversals,
		at = t,
		from = s[tr.head].t,
		untilT = t,
		net = net,
		path = path,
		goalDist = goalDist,
		pos = pos,
		goal = g,
		info = info,
	}
	tr.open = ev
	table.insert(d.events, ev)
	return ev
end

-- Counts by kind: { twitch = n, turnaround = n, stuck = n }.
function StuckDetect.counts(d: Detector): { [string]: number }
	local c = { twitch = 0, turnaround = 0, stuck = 0 }
	for _, e in d.events do
		c[e.kind] += 1
	end
	return c
end

return StuckDetect
