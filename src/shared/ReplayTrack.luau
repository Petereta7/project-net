--!strict
-- T-086 spec 1: ReplayTrack — one round of play as the server saw it, frame by frame, in one `buffer`. Pure (no Instance /
-- `game` access): ReplayService (server) writes it, T-087's ReplaySource (client) reads it, tests round-trip it.
--
-- Design (T-086, binding): a replay plays back RECORDED state, it doesn't re-simulate. MatchLog stays the testing log;
-- this is the per-frame visual record. Both carry the same roundId.
--
-- Layout (little endian; strings are u16 length + bytes unless noted):
--   "NRPT" magic, u16 version, u32 header bytes, header, u32 frame count, u32 event count, events, frames.
--   (v2: the events come before the frames, so a download's prefix plays as soon as the events and the first frames are
--   in; `stream` reads it chunk by chunk. Rounds live only in server memory, so no older version is read.)
--   Header: u32 roundId, str mode, u16 ×2 score before (A, B), u16 ×2 score after, str winner, str ending,
--           f64 real duration, u32 out-of-range count, u8 truncated, u8 actor count, per actor
--           { str key, str name, str team, u8 isBot, str rigTemplate }.
--   Frame:  f64 realT, f64 gameT, per actor u8 flags (FLAG_*) and when present 3 × i16 position (1/200 stud, relative to
--           the court centre = the origin, ±163.8 studs) + 4 × i16 quaternion (x, y, z, w × 32767, w ≥ 0), then the ball:
--           u8 flags (FLAG_PRESENT / FLAG_OUT_OF_RANGE) and when present 3 × i16 position.
--   Event:  u32 frame index, u8 kind code, u8 actor (0 = none), str name, tagged value, u32-length string data.
--           Tagged value: u8 tag (0 nil, 1 false, 2 true, 3 f64 number, 4 string (u32 length), 5 Vector3 as 3 × f64).
--           `data` carries a JSON payload (MatchLog.encode: deterministic, numbers round-trip exactly) for trajectory /
--           freeze / pick / score events, "" otherwise.
--
-- Game time stands still during a Stillpoint freeze while real time keeps going: the timeline uses realT, everything
-- that animates uses gameT (see ReplayClock).

local MatchLog = require("./MatchLog")

local ReplayTrack = {}

ReplayTrack.VERSION = 2 -- v2 (T-087 buffered start): events moved ahead of the frames
ReplayTrack.MAGIC = "NRPT"
ReplayTrack.POS_SCALE = 200 -- i16 units per stud
ReplayTrack.POS_LIMIT = 32767 / 200 -- studs from the court centre, per axis
ReplayTrack.ROT_SCALE = 32767

ReplayTrack.FLAG_PRESENT = 1
ReplayTrack.FLAG_AIRBORNE = 2
ReplayTrack.FLAG_DIVE = 4
ReplayTrack.FLAG_OUT_OF_RANGE = 8

-- Event kinds (code = index). Names are the API; codes are the wire format (append only).
ReplayTrack.KINDS = table.freeze({
	"attr", -- a Net* attribute changed: actor, name, value, holder in `data` ("holder" | "character")
	"trajectory", -- a BallTrajectory payload exactly as fired (`data` = JSON)
	"freeze", -- Stillpoint freeze payload (`data`)
	"unfreeze", -- Stillpoint unfreeze payload (`data`)
	"pick", -- Stillpoint pick cell (`value` = Vector3, `data` optional)
	"touch", -- a touch: actor, name = kind, value = contact point (timeline markers)
	"score", -- a score change (`data` = JSON {A, B, ...})
	"present", -- actor appears (value true) / despawns (value false)
} :: { string })

local KIND_CODE: { [string]: number } = {}
for i, k in ReplayTrack.KINDS do
	KIND_CODE[k] = i
end

export type Actor = {
	key: string, -- stable per round: "p<UserId>" / "bot<id>"
	name: string,
	team: string,
	isBot: boolean,
	rigTemplate: string, -- ReplicatedStorage.ReplayRigs child name
}

export type Header = {
	version: number?,
	roundId: number,
	mode: string,
	scoreBefore: { A: number, B: number },
	scoreAfter: { A: number, B: number }?,
	winner: string?,
	ending: string?,
	duration: number?, -- real seconds (filled by finish)
	frameCount: number?, -- (filled by finish / read)
	outOfRange: number?, -- samples clamped into range (filled by finish)
	truncated: boolean?, -- cut off at maxSeconds (filled by finish)
	actors: { Actor },
}

-- One actor in one frame (nil / absent = not present).
export type Sample = {
	cf: CFrame, -- root, world space (court centre = origin)
	airborne: boolean?,
	dive: boolean?,
}

export type Event = {
	k: number?, -- frame index (writer: defaults to the frame being written next − 1, i.e. the last written frame; ≥ 1)
	kind: string,
	actor: number?, -- actor index (1-based) or nil
	name: string?,
	value: any, -- nil / boolean / number / string / Vector3
	data: string?, -- JSON payload (see KINDS)
}

export type ReadSample = {
	pos: Vector3,
	cf: CFrame,
	airborne: boolean,
	dive: boolean,
	outOfRange: boolean,
}

export type Frame = {
	realT: number,
	gameT: number,
	actors: { [number]: ReadSample }, -- absent actors have no entry
	ball: Vector3?,
	ballOutOfRange: boolean,
}

export type Track = {
	header: Header,
	frames: { Frame },
	events: { Event },
	sample: (self: Track, actorIndex: number, k: number) -> ReadSample?,
	ball: (self: Track, k: number) -> Vector3?,
	eventsIn: (self: Track, k0: number, k1: number) -> { Event },
	frameAtReal: (self: Track, t: number) -> number,
	touchFrames: (self: Track) -> { number },
	realTimes: (self: Track) -> { number },
	gameTimes: (self: Track) -> { number },
}

export type Writer = {
	frame: (
		self: Writer,
		realT: number,
		gameT: number,
		samples: { [number]: Sample? },
		ball: Vector3?
	) -> boolean,
	event: (self: Writer, ev: Event) -> boolean,
	finish: (
		self: Writer,
		result: { scoreAfter: { A: number, B: number }?, winner: string?, ending: string? }?
	) -> buffer,
	frameCount: (self: Writer) -> number,
	bytes: (self: Writer) -> number,
	truncated: (self: Writer) -> boolean,
}

export type Chunk = { index: number, count: number, data: buffer }

-- Byte writer ------------------------------------------------------------------------------------------------------

type Out = { buf: buffer, n: number }

local function newOut(size: number): Out
	return { buf = buffer.create(math.max(size, 64)), n = 0 }
end

local function reserve(o: Out, more: number)
	local need = o.n + more
	local cap = buffer.len(o.buf)
	if need <= cap then
		return
	end
	while cap < need do
		cap *= 2
	end
	local nb = buffer.create(cap)
	buffer.copy(nb, 0, o.buf, 0, o.n)
	o.buf = nb
end

local function u8(o: Out, v: number)
	reserve(o, 1)
	buffer.writeu8(o.buf, o.n, v)
	o.n += 1
end

local function u16(o: Out, v: number)
	reserve(o, 2)
	buffer.writeu16(o.buf, o.n, v)
	o.n += 2
end

local function u32(o: Out, v: number)
	reserve(o, 4)
	buffer.writeu32(o.buf, o.n, v)
	o.n += 4
end

local function i16(o: Out, v: number)
	reserve(o, 2)
	buffer.writei16(o.buf, o.n, v)
	o.n += 2
end

local function f64(o: Out, v: number)
	reserve(o, 8)
	buffer.writef64(o.buf, o.n, v)
	o.n += 8
end

local function bytes(o: Out, s: string)
	reserve(o, #s)
	buffer.writestring(o.buf, o.n, s)
	o.n += #s
end

local function str16(o: Out, s: string)
	assert(#s <= 65535, "ReplayTrack: string longer than 65535 bytes")
	u16(o, #s)
	bytes(o, s)
end

local function str32(o: Out, s: string)
	u32(o, #s)
	bytes(o, s)
end

local function toBuffer(o: Out): buffer
	local b = buffer.create(o.n)
	buffer.copy(b, 0, o.buf, 0, o.n)
	return b
end

-- Byte reader (every read is bounds-checked: a malformed buffer errors with a message, never reads past the end) -----

type In = { buf: buffer, n: number, len: number }

local function need(r: In, k: number)
	if r.n + k > r.len then
		error(`ReplayTrack.read: truncated buffer at byte {r.n} (need {k} more of {r.len})`, 0)
	end
end

local function ru8(r: In): number
	need(r, 1)
	local v = buffer.readu8(r.buf, r.n)
	r.n += 1
	return v
end

local function ru16(r: In): number
	need(r, 2)
	local v = buffer.readu16(r.buf, r.n)
	r.n += 2
	return v
end

local function ru32(r: In): number
	need(r, 4)
	local v = buffer.readu32(r.buf, r.n)
	r.n += 4
	return v
end

local function ri16(r: In): number
	need(r, 2)
	local v = buffer.readi16(r.buf, r.n)
	r.n += 2
	return v
end

local function rf64(r: In): number
	need(r, 8)
	local v = buffer.readf64(r.buf, r.n)
	r.n += 8
	return v
end

local function rbytes(r: In, k: number): string
	need(r, k)
	local s = buffer.readstring(r.buf, r.n, k)
	r.n += k
	return s
end

local function rstr16(r: In): string
	return rbytes(r, ru16(r))
end

local function rstr32(r: In): string
	return rbytes(r, ru32(r))
end

-- Quantisation -------------------------------------------------------------------------------------------------------

-- One coordinate → i16 (clamped), and whether it was out of range.
local function qpos(v: number): (number, boolean)
	if v ~= v then
		return 0, true
	end
	local q = math.floor(v * ReplayTrack.POS_SCALE + 0.5)
	if q > 32767 then
		return 32767, true
	elseif q < -32767 then
		return -32767, true
	end
	return q, false
end

local function writePos(o: Out, p: Vector3): boolean
	local x, ox = qpos(p.X)
	local y, oy = qpos(p.Y)
	local z, oz = qpos(p.Z)
	i16(o, x)
	i16(o, y)
	i16(o, z)
	return ox or oy or oz
end

local function readPos(r: In): Vector3
	local s = ReplayTrack.POS_SCALE
	local x = ri16(r) / s
	local y = ri16(r) / s
	local z = ri16(r) / s
	return Vector3.new(x, y, z)
end

-- Rotation matrix (from CFrame:GetComponents) → unit quaternion (x, y, z, w) with w ≥ 0.
local function quatOf(cf: CFrame): (number, number, number, number)
	local _, _, _, r00, r01, r02, r10, r11, r12, r20, r21, r22 = cf:GetComponents()
	local x, y, z, w
	local trace = r00 + r11 + r22
	if trace > 0 then
		local s = math.sqrt(trace + 1) * 2
		w = 0.25 * s
		x = (r21 - r12) / s
		y = (r02 - r20) / s
		z = (r10 - r01) / s
	elseif r00 > r11 and r00 > r22 then
		local s = math.sqrt(1 + r00 - r11 - r22) * 2
		w = (r21 - r12) / s
		x = 0.25 * s
		y = (r01 + r10) / s
		z = (r02 + r20) / s
	elseif r11 > r22 then
		local s = math.sqrt(1 + r11 - r00 - r22) * 2
		w = (r02 - r20) / s
		x = (r01 + r10) / s
		y = 0.25 * s
		z = (r12 + r21) / s
	else
		local s = math.sqrt(1 + r22 - r00 - r11) * 2
		w = (r10 - r01) / s
		x = (r02 + r20) / s
		y = (r12 + r21) / s
		z = 0.25 * s
	end
	local len = math.sqrt(x * x + y * y + z * z + w * w)
	if len < 1e-9 or len ~= len then
		return 0, 0, 0, 1
	end
	if w < 0 then
		len = -len
	end
	return x / len, y / len, z / len, w / len
end

ReplayTrack.quatOf = quatOf

local function qrot(v: number): number
	return math.clamp(math.floor(v * ReplayTrack.ROT_SCALE + 0.5), -32767, 32767)
end

-- Spherical blend of two unit quaternions (shortest arc). Returns (x, y, z, w).
local function slerp(
	ax: number,
	ay: number,
	az: number,
	aw: number,
	bx: number,
	by: number,
	bz: number,
	bw: number,
	t: number
): (number, number, number, number)
	local d = ax * bx + ay * by + az * bz + aw * bw
	if d < 0 then
		bx, by, bz, bw, d = -bx, -by, -bz, -bw, -d
	end
	local s0, s1
	if d > 0.9995 then
		s0, s1 = 1 - t, t
	else
		local th = math.acos(math.min(d, 1))
		local sn = math.sin(th)
		s0, s1 = math.sin((1 - t) * th) / sn, math.sin(t * th) / sn
	end
	local x, y, z, w = s0 * ax + s1 * bx, s0 * ay + s1 * by, s0 * az + s1 * bz, s0 * aw + s1 * bw
	local len = math.sqrt(x * x + y * y + z * z + w * w)
	return x / len, y / len, z / len, w / len
end

-- Tagged values -------------------------------------------------------------------------------------------------------

local function writeValue(o: Out, v: any)
	local t = typeof(v)
	if v == nil then
		u8(o, 0)
	elseif t == "boolean" then
		u8(o, if v then 2 else 1)
	elseif t == "number" then
		u8(o, 3)
		f64(o, v)
	elseif t == "string" then
		u8(o, 4)
		str32(o, v)
	elseif t == "Vector3" then
		u8(o, 5)
		f64(o, v.X)
		f64(o, v.Y)
		f64(o, v.Z)
	else
		error(`ReplayTrack: event value of type {t} is not recordable`, 0)
	end
end

local function readValue(r: In): any
	local tag = ru8(r)
	if tag == 0 then
		return nil
	elseif tag == 1 then
		return false
	elseif tag == 2 then
		return true
	elseif tag == 3 then
		return rf64(r)
	elseif tag == 4 then
		return rstr32(r)
	elseif tag == 5 then
		local x = rf64(r)
		local y = rf64(r)
		local z = rf64(r)
		return Vector3.new(x, y, z)
	end
	error(`ReplayTrack.read: bad value tag {tag} at byte {r.n - 1}`, 0)
end

-- Header ---------------------------------------------------------------------------------------------------------------

local function writeHeader(o: Out, h: Header)
	u32(o, h.roundId)
	str16(o, h.mode)
	local before = h.scoreBefore
	local after = h.scoreAfter or before
	u16(o, before.A)
	u16(o, before.B)
	u16(o, after.A)
	u16(o, after.B)
	str16(o, h.winner or "")
	str16(o, h.ending or "")
	f64(o, h.duration or 0)
	u32(o, h.outOfRange or 0)
	u8(o, if h.truncated then 1 else 0)
	assert(#h.actors <= 255, "ReplayTrack: more than 255 actors")
	u8(o, #h.actors)
	for _, a in h.actors do
		str16(o, a.key)
		str16(o, a.name)
		str16(o, a.team)
		u8(o, if a.isBot then 1 else 0)
		str16(o, a.rigTemplate)
	end
end

local function readHeader(r: In): Header
	local h: Header = {
		roundId = ru32(r),
		mode = rstr16(r),
		scoreBefore = { A = ru16(r), B = ru16(r) },
		scoreAfter = { A = ru16(r), B = ru16(r) },
		actors = {},
	}
	local winner = rstr16(r)
	local ending = rstr16(r)
	h.winner = if winner ~= "" then winner else nil
	h.ending = if ending ~= "" then ending else nil
	h.duration = rf64(r)
	h.outOfRange = ru32(r)
	h.truncated = ru8(r) == 1
	local n = ru8(r)
	for i = 1, n do
		local key = rstr16(r)
		local name = rstr16(r)
		local team = rstr16(r)
		local isBot = ru8(r) == 1
		local rig = rstr16(r)
		h.actors[i] = { key = key, name = name, team = team, isBot = isBot, rigTemplate = rig }
	end
	return h
end

-- Writer ----------------------------------------------------------------------------------------------------------------

-- `maxSeconds`: real seconds after the first frame past which frames / events are dropped and the round is flagged
-- truncated (ReplayService passes Config.Replay.MaxRoundSeconds).
function ReplayTrack.writer(header: Header, maxSeconds: number?): Writer
	assert(type(header.roundId) == "number" and header.roundId >= 0, "ReplayTrack.writer: roundId")
	local limit = maxSeconds or math.huge
	local nActors = #header.actors
	local frames = newOut(262144)
	local events = newOut(1024)
	local frameCount, eventCount, outOfRange = 0, 0, 0
	local firstReal: number? = nil
	local lastReal = 0
	local truncated = false
	local finished = false

	local w = {} :: any

	function w.frame(
		_self: Writer,
		realT: number,
		gameT: number,
		samples: { [number]: Sample? },
		ball: Vector3?
	): boolean
		assert(not finished, "ReplayTrack: writer already finished")
		if truncated then
			return false
		end
		local first = firstReal or realT
		firstReal = first
		if realT - first > limit then
			truncated = true
			return false
		end
		frameCount += 1
		lastReal = realT
		f64(frames, realT)
		f64(frames, gameT)
		for i = 1, nActors do
			local s = samples[i]
			if not s then
				u8(frames, 0)
				continue
			end
			local flags = ReplayTrack.FLAG_PRESENT
			if s.airborne then
				flags += ReplayTrack.FLAG_AIRBORNE
			end
			if s.dive then
				flags += ReplayTrack.FLAG_DIVE
			end
			local at = frames.n
			u8(frames, flags)
			if writePos(frames, s.cf.Position) then
				buffer.writeu8(frames.buf, at, flags + ReplayTrack.FLAG_OUT_OF_RANGE)
				outOfRange += 1
			end
			local qx, qy, qz, qw = quatOf(s.cf)
			i16(frames, qrot(qx))
			i16(frames, qrot(qy))
			i16(frames, qrot(qz))
			i16(frames, qrot(qw))
		end
		if ball then
			local at = frames.n
			u8(frames, ReplayTrack.FLAG_PRESENT)
			if writePos(frames, ball) then
				buffer.writeu8(frames.buf, at, ReplayTrack.FLAG_PRESENT + ReplayTrack.FLAG_OUT_OF_RANGE)
				outOfRange += 1
			end
		else
			u8(frames, 0)
		end
		return true
	end

	function w.event(_self: Writer, ev: Event): boolean
		assert(not finished, "ReplayTrack: writer already finished")
		if truncated then
			return false
		end
		local code = KIND_CODE[ev.kind]
		assert(code, `ReplayTrack: unknown event kind {ev.kind}`)
		local k = ev.k or math.max(frameCount, 1)
		local actor = ev.actor or 0
		assert(actor >= 0 and actor <= nActors, `ReplayTrack: event actor {actor} out of range`)
		local vt = typeof(ev.value)
		assert(
			ev.value == nil or vt == "boolean" or vt == "number" or vt == "string" or vt == "Vector3",
			`ReplayTrack: event value of type {vt} is not recordable`
		) -- checked before any byte is written, so a rejected event leaves the stream intact
		eventCount += 1
		u32(events, k)
		u8(events, code)
		u8(events, actor)
		str16(events, ev.name or "")
		writeValue(events, ev.value)
		str32(events, ev.data or "")
		return true
	end

	function w.finish(
		_self: Writer,
		result: { scoreAfter: { A: number, B: number }?, winner: string?, ending: string? }?
	): buffer
		assert(not finished, "ReplayTrack: writer already finished")
		finished = true
		local h = table.clone(header)
		if result then
			h.scoreAfter = result.scoreAfter or h.scoreAfter
			h.winner = result.winner or h.winner
			h.ending = result.ending or h.ending
		end
		h.duration = if firstReal then lastReal - (firstReal :: number) else 0
		h.outOfRange = outOfRange
		h.truncated = truncated
		local head = newOut(256)
		writeHeader(head, h)
		local out = newOut(16 + head.n + frames.n + events.n)
		bytes(out, ReplayTrack.MAGIC)
		u16(out, ReplayTrack.VERSION)
		u32(out, head.n)
		reserve(out, head.n)
		buffer.copy(out.buf, out.n, head.buf, 0, head.n)
		out.n += head.n
		u32(out, frameCount)
		u32(out, eventCount)
		-- events before frames (v2): any prefix of the buffer is playable once the events are in (buffered start)
		reserve(out, events.n)
		buffer.copy(out.buf, out.n, events.buf, 0, events.n)
		out.n += events.n
		reserve(out, frames.n)
		buffer.copy(out.buf, out.n, frames.buf, 0, frames.n)
		out.n += frames.n
		return toBuffer(out)
	end

	function w.frameCount(_self: Writer): number
		return frameCount
	end

	function w.bytes(_self: Writer): number
		return frames.n + events.n
	end

	function w.truncated(_self: Writer): boolean
		return truncated
	end

	return w :: Writer
end

-- Reader ----------------------------------------------------------------------------------------------------------------

local function openIn(b: buffer): (In, number)
	if typeof(b) ~= "buffer" then
		error("ReplayTrack.read: not a buffer", 0)
	end
	local r: In = { buf = b, n = 0, len = buffer.len(b) }
	if rbytes(r, 4) ~= ReplayTrack.MAGIC then
		error("ReplayTrack.read: bad magic", 0)
	end
	local version = ru16(r)
	if version ~= ReplayTrack.VERSION then
		error(`ReplayTrack.read: unsupported version {version}`, 0)
	end
	local headBytes = ru32(r)
	need(r, headBytes)
	return r, r.n + headBytes
end

-- Only the header (cheap: ReplayList sends these). frameCount is filled in.
function ReplayTrack.readHeader(b: buffer): Header
	local r, headEnd = openIn(b)
	local h = readHeader(r)
	if r.n ~= headEnd then
		error("ReplayTrack.read: header size mismatch", 0)
	end
	h.frameCount = ru32(r)
	h.version = ReplayTrack.VERSION
	return h
end

local function bsearchReal(frames: { Frame }, t: number): number
	local lo, hi = 1, #frames
	if hi == 0 then
		return 0
	end
	if t <= frames[1].realT then
		return 1
	end
	if t >= frames[hi].realT then
		return hi
	end
	while lo < hi do
		local mid = (lo + hi + 1) // 2
		if frames[mid].realT <= t then
			lo = mid
		else
			hi = mid - 1
		end
	end
	return lo
end

-- Bytes of the next frame when all of it is in the buffer, else nil (peeks the presence flags; reads nothing).
-- An actor sample is flags + position (3 × i16) + quaternion (4 × i16); the ball is flags + position.
local function frameBytes(r: In, nActors: number): number?
	local left = r.len - r.n
	local size = 16
	for i = 1, nActors + 1 do
		if size + 1 > left then
			return nil
		end
		local flags = buffer.readu8(r.buf, r.n + size)
		size += 1
		if bit32.band(flags, ReplayTrack.FLAG_PRESENT) ~= 0 then
			size += if i <= nActors then 14 else 6
		end
	end
	return if size <= left then size else nil
end

local function readFrame(r: In, nActors: number): Frame
	local s = ReplayTrack.ROT_SCALE
	local realT = rf64(r)
	local gameT = rf64(r)
	local actors: { [number]: ReadSample } = {}
	for i = 1, nActors do
		local flags = ru8(r)
		if bit32.band(flags, ReplayTrack.FLAG_PRESENT) == 0 then
			continue
		end
		local pos = readPos(r)
		local qx = ri16(r) / s
		local qy = ri16(r) / s
		local qz = ri16(r) / s
		local qw = ri16(r) / s
		local len = math.sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
		if len < 1e-6 then
			qx, qy, qz, qw, len = 0, 0, 0, 1, 1
		end
		actors[i] = {
			pos = pos,
			cf = CFrame.new(pos.X, pos.Y, pos.Z, qx / len, qy / len, qz / len, qw / len),
			airborne = bit32.band(flags, ReplayTrack.FLAG_AIRBORNE) ~= 0,
			dive = bit32.band(flags, ReplayTrack.FLAG_DIVE) ~= 0,
			outOfRange = bit32.band(flags, ReplayTrack.FLAG_OUT_OF_RANGE) ~= 0,
		}
	end
	local bflags = ru8(r)
	local ball: Vector3? = nil
	if bit32.band(bflags, ReplayTrack.FLAG_PRESENT) ~= 0 then
		ball = readPos(r)
	end
	return {
		realT = realT,
		gameT = gameT,
		actors = actors,
		ball = ball,
		ballOutOfRange = bit32.band(bflags, ReplayTrack.FLAG_OUT_OF_RANGE) ~= 0,
	}
end

local function readEvent(r: In, nActors: number): Event
	local k = ru32(r)
	local code = ru8(r)
	local kind = ReplayTrack.KINDS[code]
	if not kind then
		error(`ReplayTrack.read: bad event kind {code}`, 0)
	end
	local actor = ru8(r)
	if actor > nActors then
		error(`ReplayTrack.read: event actor {actor} out of range`, 0)
	end
	local name = rstr16(r)
	local value = readValue(r)
	local data = rstr32(r)
	return {
		k = k,
		kind = kind,
		actor = if actor > 0 then actor else nil,
		name = if name ~= "" then name else nil,
		value = value,
		data = if data ~= "" then data else nil,
	}
end

-- A track over `events` with no frames yet (the stream appends them to `frames` in place).
local function makeTrack(header: Header, events: { Event }): Track
	-- Events in frame order (stable: a writer appends them in order already; sorting guards hand-built buffers).
	local eventCount = #events
	local order = table.create(eventCount)
	for i = 1, eventCount do
		order[i] = i
	end
	table.sort(order, function(a: number, b2: number): boolean
		local ka, kb = events[a].k :: number, events[b2].k :: number
		if ka ~= kb then
			return ka < kb
		end
		return a < b2
	end)
	local sorted: { Event } = table.create(eventCount)
	for i, j in order do
		sorted[i] = events[j]
	end

	local track = { header = header, frames = {}, events = sorted } :: any

	function track.sample(self: Track, actorIndex: number, k: number): ReadSample?
		local f = self.frames[k]
		return if f then f.actors[actorIndex] else nil
	end

	function track.ball(self: Track, k: number): Vector3?
		local f = self.frames[k]
		return if f then f.ball else nil
	end

	-- Events with k0 ≤ k ≤ k1, in order.
	function track.eventsIn(self: Track, k0: number, k1: number): { Event }
		local out = {}
		for _, e in self.events do
			local k = e.k :: number
			if k > k1 then
				break
			end
			if k >= k0 then
				table.insert(out, e)
			end
		end
		return out
	end

	-- The last frame whose realT ≤ t (clamped to 1..frameCount; 0 for an empty track).
	function track.frameAtReal(self: Track, t: number): number
		return bsearchReal(self.frames, t)
	end

	-- Frame indexes of the touch events (sorted, unique).
	function track.touchFrames(self: Track): { number }
		local out = {}
		for _, e in self.events do
			if e.kind == "touch" and out[#out] ~= e.k then
				table.insert(out, e.k :: number)
			end
		end
		return out
	end

	function track.realTimes(self: Track): { number }
		local out = table.create(#self.frames)
		for k, f in self.frames do
			out[k] = f.realT
		end
		return out
	end

	function track.gameTimes(self: Track): { number }
		local out = table.create(#self.frames)
		for k, f in self.frames do
			out[k] = f.gameT
		end
		return out
	end

	return track :: Track
end

-- Streaming reader (T-087 2 s buffered start) ---------------------------------------------------------------------------
-- Bytes are pushed in order as chunks arrive. `track` exists once the header and every event are in (they come first in
-- the layout); its `frames` then grow in place with each push (the same table, so whoever holds the track sees the new
-- frames). `complete` once every frame is in. A malformed buffer errors from `push` with the same messages as `read`.

export type Stream = {
	track: Track?,
	complete: boolean,
	frameCount: number?, -- frames in the whole round (from the header block); nil before it is in
	bytes: number, -- bytes pushed so far
	push: (self: Stream, b: buffer) -> number, -- appends bytes; returns the frames this push added
}

local function isTruncation(err: any): boolean
	return type(err) == "string" and string.find(err, "truncated buffer", 1, true) ~= nil
end

function ReplayTrack.stream(): Stream
	local r: In = { buf = buffer.create(4096), n = 0, len = 0 }
	local header: Header? = nil
	local frameCount, eventCount, nActors = 0, 0, 0
	local events: { Event } = {}
	local frames: { Frame } = {}

	local st = { track = nil, complete = false, frameCount = nil, bytes = 0 } :: any

	-- Runs `fn` at the current position; on a truncation, rewinds and returns nil (wait for more bytes).
	local function try<T>(fn: () -> T): T?
		local at = r.n
		local ok, result = pcall(fn)
		if ok then
			return result
		end
		r.n = at
		if isTruncation(result) then
			return nil
		end
		error(result, 0)
	end

	function st.push(self: Stream, b: buffer): number
		if typeof(b) ~= "buffer" then
			error("ReplayTrack.read: not a buffer", 0)
		end
		local add = buffer.len(b)
		if self.complete and add > 0 then
			error(`ReplayTrack.read: {add} trailing bytes`, 0)
		end
		if r.len + add > buffer.len(r.buf) then
			local cap = buffer.len(r.buf)
			while cap < r.len + add do
				cap *= 2
			end
			local nb = buffer.create(cap)
			buffer.copy(nb, 0, r.buf, 0, r.len)
			r.buf = nb
		end
		buffer.copy(r.buf, r.len, b, 0, add)
		r.len += add
		self.bytes = r.len
		if not header then
			local got = try(function(): { h: Header, frames: number, events: number }
				local view = buffer.create(r.len)
				buffer.copy(view, 0, r.buf, 0, r.len)
				local r2, headEnd = openIn(view) -- magic / version / header size (errors as `read`)
				r.n = r2.n
				local h = readHeader(r)
				if r.n ~= headEnd then
					error("ReplayTrack.read: header size mismatch", 0)
				end
				return { h = h, frames = ru32(r), events = ru32(r) }
			end)
			if not got then
				return 0
			end
			header = got.h
			frameCount, eventCount = got.frames, got.events
			got.h.frameCount = frameCount
			got.h.version = ReplayTrack.VERSION
			nActors = #got.h.actors
			self.frameCount = frameCount
		end
		if not self.track then
			while #events < eventCount do
				local e = try(function(): Event
					return readEvent(r, nActors)
				end)
				if not e then
					return 0
				end
				table.insert(events, e)
			end
			local track = makeTrack(header :: Header, events)
			frames = track.frames
			self.track = track
		end
		local before = #frames
		while #frames < frameCount do
			if not frameBytes(r, nActors) then
				break
			end
			table.insert(frames, readFrame(r, nActors))
		end
		if #frames == frameCount then
			if r.n ~= r.len then
				error(`ReplayTrack.read: {r.len - r.n} trailing bytes`, 0)
			end
			self.complete = true
		end
		return #frames - before
	end

	return st :: Stream
end

function ReplayTrack.read(b: buffer): Track
	-- a cheap check first: the counts must fit the buffer (a frame is >= 16 + nActors + 1 bytes, an event >= 12), so an
	-- absurd count errors at once
	local r, headEnd = openIn(b)
	local h = readHeader(r)
	if r.n ~= headEnd then
		error("ReplayTrack.read: header size mismatch", 0)
	end
	local frameCount = ru32(r)
	local eventCount = ru32(r)
	if frameCount * (17 + #h.actors) + eventCount * 12 > r.len - r.n then
		error(
			`ReplayTrack.read: frame count {frameCount} / event count {eventCount} larger than the buffer`,
			0
		)
	end
	local st = ReplayTrack.stream()
	st:push(b)
	if not st.complete then
		error(`ReplayTrack.read: truncated buffer ({st.bytes} bytes, not every frame is in)`, 0)
	end
	return st.track :: Track
end

-- Interpolated root between two recorded frames (lerp position, slerp rotation); nil when absent in either frame
-- (an actor that appears / despawns doesn't blend: the nearer frame wins).
function ReplayTrack.blend(track: Track, actorIndex: number, k0: number, k1: number, alpha: number): CFrame?
	local a = track:sample(actorIndex, k0)
	local b = track:sample(actorIndex, k1)
	if not a or not b then
		local s = if alpha < 0.5 then a else b
		return if s then s.cf else nil
	end
	local ax, ay, az, aw = quatOf(a.cf)
	local bx, by, bz, bw = quatOf(b.cf)
	local x, y, z, w = slerp(ax, ay, az, aw, bx, by, bz, bw, alpha)
	local p = a.pos:Lerp(b.pos, alpha)
	return CFrame.new(p.X, p.Y, p.Z, x, y, z, w)
end

-- JSON payload helpers (events' `data`): MatchLog encodes Vector3 as [x, y, z].
function ReplayTrack.encodeData(v: any): string
	return MatchLog.encode(v)
end

function ReplayTrack.decodeData(s: string?): any
	if s == nil or s == "" then
		return nil
	end
	return MatchLog.decode(s)
end

function ReplayTrack.vector(v: any): Vector3?
	if
		type(v) == "table"
		and type(v[1]) == "number"
		and type(v[2]) == "number"
		and type(v[3]) == "number"
	then
		return Vector3.new(v[1], v[2], v[3])
	end
	return nil
end

-- Transfer chunks ---------------------------------------------------------------------------------------------------------

-- Splits a buffer into chunks of at most chunkBytes (in byte order = frame order: the header and early frames first).
function ReplayTrack.split(b: buffer, chunkBytes: number): { Chunk }
	assert(chunkBytes >= 1 and chunkBytes == math.floor(chunkBytes), "ReplayTrack.split: chunkBytes")
	local len = buffer.len(b)
	local count = math.max(1, math.ceil(len / chunkBytes))
	local out: { Chunk } = table.create(count)
	for i = 1, count do
		local from = (i - 1) * chunkBytes
		local size = math.min(chunkBytes, len - from)
		local c = buffer.create(size)
		buffer.copy(c, 0, b, from, size)
		out[i] = { index = i, count = count, data = c }
	end
	return out
end

-- Joins chunks in any order. Errors on a missing, duplicated or inconsistent chunk.
function ReplayTrack.join(chunks: { Chunk }): buffer
	if #chunks == 0 then
		error("ReplayTrack.join: no chunks", 0)
	end
	local count = chunks[1].count
	if type(count) ~= "number" or count < 1 or count ~= math.floor(count) then
		error("ReplayTrack.join: bad chunk count", 0)
	end
	local byIndex: { [number]: buffer } = {}
	for _, c in chunks do
		if c.count ~= count then
			error("ReplayTrack.join: chunks disagree on the count", 0)
		end
		local i = c.index
		if type(i) ~= "number" or i < 1 or i > count or i ~= math.floor(i) then
			error(`ReplayTrack.join: bad chunk index {i}`, 0)
		end
		if byIndex[i] then
			error(`ReplayTrack.join: duplicate chunk {i}`, 0)
		end
		if typeof(c.data) ~= "buffer" then
			error(`ReplayTrack.join: chunk {i} has no buffer`, 0)
		end
		byIndex[i] = c.data
	end
	local total = 0
	for i = 1, count do
		local d = byIndex[i]
		if not d then
			error(`ReplayTrack.join: missing chunk {i} of {count}`, 0)
		end
		total += buffer.len(d)
	end
	local out = buffer.create(total)
	local at = 0
	for i = 1, count do
		local d = byIndex[i]
		buffer.copy(out, at, d, 0, buffer.len(d))
		at += buffer.len(d)
	end
	return out
end

return ReplayTrack
