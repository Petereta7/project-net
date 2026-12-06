--!strict
-- T-087 step 1: ReplayView — the pure parts of the replay client (ReplayController). No Instance / `game` access.
--
--   * Menu rows: `rowText(header)` (round #, score after, winner, length, ending); `newestFirst(headers)`.
--   * Download: `download(roundId)` + `addChunk(dl, payload)` collects ReplayFetch chunks (untrusted shape, checked) and
--     feeds each in-order run of them to a ReplayTrack.stream; `progress(dl)` for the bar. `playable(dl, seconds)` = the
--     growing track once `seconds` of it (Config.Replay.BufferSeconds, 2) or the whole round is in (T-087: playback
--     starts at frame 1 once 2 s are buffered while the rest keeps arriving); `finish(dl)` = the complete track.
--   * Request pacing: `pacer(rate)` mirrors the server's token bucket (ReplayStore.allow), so the client never sends a
--     request the server would drop as over the rate (opening the menu sends ReplayState + ReplayList at once; a click
--     right after would be the third request in the same second).
--   * Ball: `ballCache(track)` turns the recorded trajectory events into Trajectories once; `ballAt(cache, k0, k1,
--     alpha, gameT)` = Trajectory.positionAt(gameT) of the path in effect at frame k0 (the recorded BallTrajectory
--     payload; one fired after frame k's sample takes effect on frame k + 1), held at its landing point. Where that path's own plan hits the net / an antenna before the next
--     broadcast arrives (the server re-broadcasts at those moments), or where no path is known, it falls back to the
--     recorded check track (lerped). No ball in the check track at k0 → nil (hidden), like the live ball.
--   * `drawnPath(cache, k, gameT)` = that path's Trajectory where ballAt draws from it (T-202 part 2c: the replay rigs'
--     receive-contact layer), nil elsewhere.
--   * Timeline: `markers(track)` → { {x = 0..1 along real time, kind = "touch" | "freeze" | "point"} }.
--   * `frameLabel(k, n, realT)`; `scoreAt(track, k)` (the recorded score shown in the HUD); `scoreTimeline(track)` +
--     `scoreFrom(timeline, before, k)` = the same score with the events decoded once per track (T-139 suspect 11).
--   * `repeatDue(heldFor, fired, hz)`: how many step repeats a held `,` / `.` owes (10 Hz, first one on the press).

local BallSim = require("./BallSim")
local ReplayTrack = require("./ReplayTrack")
local Trajectory = require("./Trajectory")

local ReplayView = {}

-- Menu --------------------------------------------------------------------------------------------------------------

local function scoreText(s: { A: number, B: number }?): string
	if type(s) ~= "table" or type(s.A) ~= "number" or type(s.B) ~= "number" then
		return "?-?"
	end
	return `{s.A}-{s.B}`
end

-- One menu row: "#12  5-3  A won  6.4 s  kill".
function ReplayView.rowText(h: ReplayTrack.Header): string
	local winner = if h.winner == "A" or h.winner == "B" then `{h.winner} won` else "no point"
	local length = if type(h.duration) == "number" then string.format("%.1f s", h.duration) else "?"
	local ending = if type(h.ending) == "string" and h.ending ~= "" then h.ending else "-"
	local truncated = if h.truncated then " (cut)" else ""
	return `#{h.roundId}  {scoreText(h.scoreAfter or h.scoreBefore)}  {winner}  {length}  {ending}{truncated}`
end

-- The server lists oldest first; the menu shows newest first (by roundId; a malformed entry is dropped).
function ReplayView.newestFirst(headers: unknown): { ReplayTrack.Header }
	local out: { ReplayTrack.Header } = {}
	if type(headers) ~= "table" then
		return out
	end
	for _, h in headers :: { any } do
		if type(h) == "table" and type(h.roundId) == "number" and h.roundId == h.roundId then
			table.insert(out, h :: ReplayTrack.Header)
		end
	end
	table.sort(out, function(a: ReplayTrack.Header, b: ReplayTrack.Header): boolean
		return a.roundId > b.roundId
	end)
	return out
end

-- Download ----------------------------------------------------------------------------------------------------------

export type Download = {
	roundId: number,
	count: number?, -- chunk count, from the first chunk
	chunks: { [number]: buffer },
	got: number,
	bytes: number,
	stream: ReplayTrack.Stream, -- chunks 1 .. fed - 1 pushed, in order
	fed: number, -- the next chunk index the stream needs
	err: string?, -- the stream rejected the bytes (a corrupt transfer): no track
}

function ReplayView.download(roundId: number): Download
	return {
		roundId = roundId,
		count = nil,
		chunks = {},
		got = 0,
		bytes = 0,
		stream = ReplayTrack.stream(),
		fed = 1,
		err = nil,
	}
end

-- Pushes every chunk that continues the stream's in-order prefix (chunks may arrive in any order).
local function feed(dl: Download)
	while dl.err == nil and dl.chunks[dl.fed] ~= nil do
		local data = dl.chunks[dl.fed]
		dl.fed += 1
		local ok, err = pcall(function()
			dl.stream:push(data)
		end)
		if not ok then
			dl.err = tostring(err)
		end
	end
end

local function isIndex(v: unknown, max: number): boolean
	return type(v) == "number" and v == v and v % 1 == 0 and v >= 1 and v <= max
end

-- Adds one ReplayFetch payload. Returns "ignored" (malformed / another round / inconsistent count / duplicate),
-- "partial", or "done" (every chunk is in; call `finish`).
function ReplayView.addChunk(dl: Download, payload: unknown): "ignored" | "partial" | "done"
	if type(payload) ~= "table" then
		return "ignored"
	end
	local p = payload :: any
	if p.roundId ~= dl.roundId or typeof(p.data) ~= "buffer" or not isIndex(p.count, 100000) then
		return "ignored"
	end
	if dl.count ~= nil and p.count ~= dl.count then
		return "ignored"
	end
	if not isIndex(p.index, p.count) or dl.chunks[p.index] ~= nil then
		return "ignored"
	end
	dl.count = p.count
	dl.chunks[p.index] = p.data
	dl.got += 1
	dl.bytes += buffer.len(p.data)
	feed(dl)
	return if dl.got == dl.count then "done" else "partial"
end

-- 0..1 (chunks received / count; 0 before the first chunk).
function ReplayView.progress(dl: Download): number
	local n = dl.count
	return if n and n > 0 then dl.got / n else 0
end

-- The complete, parsed round, or (nil, error) for a broken transfer.
function ReplayView.finish(dl: Download): (ReplayTrack.Track?, string?)
	local n = dl.count
	if not n or dl.got ~= n then
		return nil, "incomplete"
	end
	if dl.err then
		return nil, dl.err
	end
	local st = dl.stream
	if not st.complete or not st.track then
		return nil, `ReplayTrack.read: truncated buffer ({st.bytes} bytes, not every frame is in)`
	end
	return st.track, nil
end

-- Real seconds of the round downloaded so far (first frame to the last one in; 0 before the track exists).
function ReplayView.bufferedSeconds(dl: Download): number
	local t = dl.stream.track
	local n = if t then #t.frames else 0
	return if t and n > 0 then t.frames[n].realT - t.frames[1].realT else 0
end

-- The growing track once playback can start: the events and `seconds` of frames are in, or the whole round is (a
-- round shorter than `seconds`). nil before that, or after a corrupt chunk. The same table keeps growing afterwards.
function ReplayView.playable(dl: Download, seconds: number): ReplayTrack.Track?
	local st = dl.stream
	local t = st.track
	if dl.err or not t then
		return nil
	end
	if st.complete then
		return t
	end
	return if #t.frames > 0 and ReplayView.bufferedSeconds(dl) >= seconds then t else nil
end

-- True once every frame of the round is in (and nothing was corrupt).
function ReplayView.complete(dl: Download): boolean
	return dl.err == nil and dl.stream.complete
end

-- Request pacing ----------------------------------------------------------------------------------------------------

export type Pacer = { rate: number, tokens: number, at: number? }

function ReplayView.pacer(rate: number): Pacer
	return { rate = rate, tokens = rate, at = nil }
end

-- May a request go out at real time `now`? Same bucket as ReplayStore.allow (full at the start, `rate` per second).
function ReplayView.take(p: Pacer, now: number): boolean
	local elapsed = if p.at then now - (p.at :: number) else 0
	if elapsed ~= elapsed or elapsed < 0 then
		elapsed = 0
	end
	p.at = now
	p.tokens = math.min(p.rate, p.tokens + elapsed * p.rate)
	if p.tokens >= 1 then
		p.tokens -= 1
		return true
	end
	return false
end

-- Ball --------------------------------------------------------------------------------------------------------------

type Path = { traj: Trajectory.Trajectory, landTime: number, landPos: Vector3, breakTime: number? }

export type BallCache = {
	track: ReplayTrack.Track,
	pathAt: { [number]: Path }, -- per frame: the path in effect (absent = none known / ball cleared)
	byFrame: { [number]: { ReplayTrack.Event } }, -- trajectory events by frame
	upTo: number, -- pathAt is filled for frames 1 .. upTo
	current: Path?, -- the path in effect after frame upTo
}

-- Rebuilds a Trajectory from a recorded trajectory event's JSON (nil for a cleared ball or a malformed payload).
function ReplayView.trajFromData(data: string?): Trajectory.Trajectory?
	local ok, result = pcall(function(): Trajectory.Trajectory?
		local t = ReplayTrack.decodeData(data)
		if type(t) ~= "table" then
			return nil
		end
		local p0, v0 = ReplayTrack.vector(t.p0), ReplayTrack.vector(t.v0)
		if not p0 or not v0 or type(t.t0) ~= "number" then
			return nil
		end
		local curves: { Trajectory.Curve }? = nil
		if type(t.curves) == "table" then
			local list: { Trajectory.Curve } = {}
			for _, c in t.curves do
				local amp = ReplayTrack.vector(c.amplitude)
				if amp and type(c.frequency) == "number" and type(c.phase) == "number" then
					table.insert(list, { amplitude = amp, frequency = c.frequency, phase = c.phase })
				end
			end
			curves = list
		end
		return Trajectory.new(p0, v0, t.t0, curves, t.gravity, t.drag)
	end)
	return if ok then result else nil
end

local function pathOf(traj: Trajectory.Trajectory): Path
	local plan = BallSim.plan(traj)
	local breakTime = plan.netTime or plan.tapeTime or plan.faultTime
	return { traj = traj, landTime = plan.landTime, landPos = plan.landPos, breakTime = breakTime }
end

function ReplayView.ballCache(track: ReplayTrack.Track): BallCache
	local byFrame: { [number]: { ReplayTrack.Event } } = {}
	for _, e in track.events do
		if e.kind == "trajectory" and e.k then
			local k = e.k :: number
			local list = byFrame[k] or {}
			table.insert(list, e)
			byFrame[k] = list
		end
	end
	-- An event tagged k was fired after frame k was sampled (ReplayTrack's writer tags the last frame written, and
	-- ReplayService samples at the end of BotService's Heartbeat, before touches / broadcasts arrive), so frame k still
	-- shows the old path and the new one starts on frame k + 1. Using it on frame k drew the ball 4–8 studs off the
	-- server's on every touch frame (a rewound touch's path is already well past the contact).
	local cache: BallCache = { track = track, pathAt = {}, byFrame = byFrame, upTo = 0, current = nil }
	ReplayView.extendBallCache(cache)
	return cache
end

-- Fills the cache for the frames that arrived since (a growing track, T-087 buffered start): the same result as a
-- fresh ballCache of the longer track.
function ReplayView.extendBallCache(cache: BallCache)
	local current = cache.current
	for k = cache.upTo + 1, #cache.track.frames do
		if current then
			cache.pathAt[k] = current
		end
		local list = cache.byFrame[k]
		if list then
			local last = list[#list] -- several in one frame: the last one fired wins
			local traj = ReplayView.trajFromData(last.data)
			current = if traj then pathOf(traj) else nil
		end
		cache.upTo = k
	end
	cache.current = current
end

local function checkBall(track: ReplayTrack.Track, k0: number, k1: number, alpha: number): Vector3?
	local a = track:ball(k0)
	if not a then
		return nil
	end
	local b = track:ball(k1)
	return if b then a:Lerp(b, alpha) else a
end

-- The recorded path the ball is drawn on at frame k0 and gameT: ballAt's own branch (the ball shown, a path known,
-- before its net / tape / antenna break and before its landing), else nil (hidden, the check track, or held landed).
local function flyingPath(cache: BallCache, k0: number, gameT: number): Path?
	if cache.track:ball(k0) == nil then
		return nil
	end
	local path = cache.pathAt[k0]
	if not path or (path.breakTime and gameT >= (path.breakTime :: number)) or gameT >= path.landTime then
		return nil
	end
	return path
end

-- The replay ball at the clock's view (k0, k1, alpha, gameT); nil = no ball shown.
function ReplayView.ballAt(cache: BallCache, k0: number, k1: number, alpha: number, gameT: number): Vector3?
	local track = cache.track
	if track:ball(k0) == nil then
		return nil
	end
	local flying = flyingPath(cache, k0, gameT)
	if flying then
		return Trajectory.positionAt(flying.traj, gameT)
	end
	local path = cache.pathAt[k0]
	if path and not (path.breakTime and gameT >= (path.breakTime :: number)) then
		return path.landPos -- landed: held at its landing point
	end
	return checkBall(track, k0, k1, alpha) -- no path, or the server re-broadcasts at the net / tape / antenna
end

-- T-202 part 2c (replay path): the trajectory the replay ball on frame k is drawn along at gameT, for the animator's
-- receive-contact layer (BodyAnimator's DrawnPath = { traj, t = gameT }, as live). nil wherever ballAt does not draw
-- from a recorded path (hidden, no path, past the net / tape / antenna break, landed): no contact is predicted there.
function ReplayView.drawnPath(cache: BallCache, k: number, gameT: number): Trajectory.Trajectory?
	local path = flyingPath(cache, k, gameT)
	return if path then path.traj else nil
end

-- Timeline ----------------------------------------------------------------------------------------------------------

export type Marker = { x: number, kind: string, k: number } -- kind: "touch" | "freeze" | "point"

local MARKER_KIND: { [string]: string } = { touch = "touch", freeze = "freeze", score = "point" }

-- The timeline's real-time span: the first frame to the round's end (the header's duration, so a track that is still
-- downloading keeps the whole round's scale; for a complete track it equals the last frame's realT); the last frame in
-- when the header has no duration.
local function span(track: ReplayTrack.Track): (number, number)
	local n = #track.frames
	local t0 = track.frames[1].realT
	local d = track.header.duration
	if type(d) == "number" and d == d and d > 0 then
		return t0, t0 + d
	end
	return t0, track.frames[n].realT
end

-- Markers at their frame's real time along the timeline (0 = first frame, 1 = the round's end). Only downloaded frames
-- have a time, so a growing track gains markers as it arrives (call again after it grows).
function ReplayView.markers(track: ReplayTrack.Track): { Marker }
	local out: { Marker } = {}
	local n = #track.frames
	if n == 0 then
		return out
	end
	local t0, t1 = span(track)
	local width = t1 - t0
	for _, e in track.events do
		local kind = MARKER_KIND[e.kind]
		local k = e.k
		if kind and k and k >= 1 and k <= n then
			local x = if width > 0 then (track.frames[k].realT - t0) / width else 0
			table.insert(out, { x = math.clamp(x, 0, 1), kind = kind, k = k })
		end
	end
	return out
end

-- Real time on the timeline at fraction x (0..1).
function ReplayView.realAtFraction(track: ReplayTrack.Track, x: number): number
	if #track.frames == 0 then
		return 0
	end
	local t0, t1 = span(track)
	return t0 + (t1 - t0) * math.clamp(if x == x then x else 0, 0, 1)
end

-- Fraction (0..1) of the timeline at real time t.
function ReplayView.fractionAtReal(track: ReplayTrack.Track, t: number): number
	if #track.frames == 0 then
		return 0
	end
	local t0, t1 = span(track)
	return if t1 > t0 then math.clamp((t - t0) / (t1 - t0), 0, 1) else 0
end

-- Fraction (0..1) of the timeline already downloaded (1 for a complete track).
function ReplayView.loadedFraction(track: ReplayTrack.Track): number
	local n = #track.frames
	if n == 0 then
		return 0
	end
	return ReplayView.fractionAtReal(track, track.frames[n].realT)
end

-- "frame 37 / 412  0.60 s" (time from the first frame; 412 = the round's frames, downloaded or not).
function ReplayView.frameLabel(track: ReplayTrack.Track, k: number, realT: number): string
	local n = math.max(#track.frames, track.header.frameCount or 0)
	local t0 = if #track.frames > 0 then track.frames[1].realT else 0
	return string.format("frame %d / %d  %.2f s", k, n, realT - t0)
end

-- Recorded score at frame k: the header's score before, then each `score` event's {A, B} up to k.
function ReplayView.scoreAt(track: ReplayTrack.Track, k: number): { A: number, B: number }
	local s = track.header.scoreBefore
	local score = { A = s.A, B = s.B }
	for _, e in track.events do
		if e.kind == "score" and e.k and (e.k :: number) <= k then
			local d = ReplayTrack.decodeData(e.data)
			if type(d) == "table" and type(d.A) == "number" and type(d.B) == "number" then
				score = { A = d.A, B = d.B }
			end
		end
	end
	return score
end

-- T-139 suspect 11: the track's score events decoded once, in event order, as a flat list { k1, A1, B1, k2, A2, B2, ... }
-- (only the events scoreAt would take). `scoreFrom` reads it per frame without decoding or allocating.
function ReplayView.scoreTimeline(track: ReplayTrack.Track): { number }
	local out: { number } = {}
	for _, e in track.events do
		if e.kind == "score" and e.k then
			local d = ReplayTrack.decodeData(e.data)
			if type(d) == "table" and type(d.A) == "number" and type(d.B) == "number" then
				table.insert(out, e.k :: number)
				table.insert(out, d.A)
				table.insert(out, d.B)
			end
		end
	end
	return out
end

-- Same answer as scoreAt(track, k): the last timeline entry with k_i <= k (event order), else the header's score before.
function ReplayView.scoreFrom(
	timeline: { number },
	before: { A: number, B: number },
	k: number
): (number, number)
	local a, b = before.A, before.B
	for i = 1, #timeline, 3 do
		if timeline[i] <= k then
			a, b = timeline[i + 1], timeline[i + 2]
		end
	end
	return a, b
end

-- The serving team (the free camera starts behind its baseline): the team of the first touch's actor, else "A".
function ReplayView.servingSide(track: ReplayTrack.Track): string
	for _, e in track.events do
		if e.kind == "touch" and e.actor then
			local a = track.header.actors[e.actor :: number]
			if a and (a.team == "A" or a.team == "B") then
				return a.team
			end
			break
		end
	end
	return "A"
end

-- Held step key: total steps owed after holding for `heldFor` s (1 on the press, then one per 1 / hz), minus `fired`.
function ReplayView.repeatDue(heldFor: number, fired: number, hz: number): number
	if heldFor ~= heldFor or heldFor < 0 then
		return 0
	end
	local total = 1 + math.floor(heldFor * hz + 1e-9)
	return math.max(0, total - fired)
end

return ReplayView
