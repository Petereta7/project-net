--!strict
-- R-117: a pure twitch / stuck detector over actor tracks (MatchSim's onFrame, tools/stuck_detect; T-120's live report
-- feeds it the recorded tracks the same way). One sample per actor per frame: game time, root position, the task goal
-- (nil = none) and whether the sample counts (`live`: the rally is in play and the body is free to move: not in the
-- air, diving, charging a jump or holding the serve). A sample that doesn't count clears that actor's window, so
-- dead-ball time and busy bodies never make an event.
--
-- Over the last WINDOW s of counting samples (the window must be fully covered), with the goal > GOAL_FAR studs away
-- (X / Z) at every sample in it:
--   twitch      net displacement < NET_MAX, the frame-to-frame motion sum > TWITCH_PATH (it moves but goes nowhere) and
--               the heading reverses (> 90 deg between two frame moves) at least MIN_REVERSALS times: an oscillation
--   turnaround  the same with fewer reversals: out and back once or twice (a re-plan sends it back the way it came, e.g. a
--               cover run on the set then back to defence on the spike). Normal play; counted, not a failure.
--   stuck       the frame-to-frame motion sum < STUCK_PATH (it doesn't move at all)
-- An episode opens the first frame its condition holds and lasts while it holds; each episode is one event.

local StuckDetect = {}

StuckDetect.WINDOW = 1.0 -- s
StuckDetect.GOAL_FAR = 1.0 -- studs
StuckDetect.NET_MAX = 0.5 -- studs
StuckDetect.TWITCH_PATH = 2.0 -- studs
StuckDetect.STUCK_PATH = 0.2 -- studs
StuckDetect.MIN_REVERSALS = 4 -- two back-and-forth cycles in WINDOW; a ball event re-plan (set, commit, spike) makes at most ~2
StuckDetect.FAILURES = { twitch = true, stuck = true } -- the kinds R-117 asks to be 0

local EPS = 1e-6

export type Sample = { t: number, x: number, z: number, far: boolean, goal: Vector3? }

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

-- The condition over a window of samples s[i0..#s] (already trimmed to WINDOW): kind or nil, net, path, reversals.
function StuckDetect.classify(s: { Sample }, i0: number): (string?, number, number, number)
	local first, last = s[i0], s[#s]
	if not first.far then
		return nil, 0, 0, 0
	end
	local path, reversals = 0, 0
	local px, pz = 0, 0 -- the last non-zero frame move
	for i = i0 + 1, #s do
		if not s[i].far then
			return nil, 0, 0, 0
		end
		local dx, dz = s[i].x - s[i - 1].x, s[i].z - s[i - 1].z
		local step = math.sqrt(dx * dx + dz * dz)
		path += step
		if step > 1e-4 then
			if (px ~= 0 or pz ~= 0) and dx * px + dz * pz < 0 then
				reversals += 1
			end
			px, pz = dx, dz
		end
	end
	local net = flatDist(last.x, last.z, first.x, first.z)
	if path < StuckDetect.STUCK_PATH then
		return "stuck", net, path, reversals
	elseif net < StuckDetect.NET_MAX and path > StuckDetect.TWITCH_PATH then
		return if reversals >= StuckDetect.MIN_REVERSALS then "twitch" else "turnaround", net, path, reversals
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

-- One frame of actor `id`. Returns the event it opened (nil = none / an episode already open).
function StuckDetect.push(
	d: Detector,
	id: number,
	t: number,
	pos: Vector3,
	goal: Vector3?,
	live: boolean,
	info: { [string]: any }?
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
	table.insert(s, { t = t, x = pos.X, z = pos.Z, far = goalDist > StuckDetect.GOAL_FAR, goal = g })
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
	if open and open.kind == kind then
		open.untilT = t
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
