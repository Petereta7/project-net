--!strict
-- RallyAudio (T-199): the pure rules behind the crowd that builds over a rally and the near-miss cues
-- (GAMEFEEL_CASE_STUDIES §3.5, rec. 10). Client-only and cosmetic: nothing here feeds gameplay. No Instances.
--
--     local rally = RallyAudio.new()
--     RallyAudio.reset(rally)                                   -- a serve toss: a new rally, intensity 0
--     local i, swell = RallyAudio.touch(rally, vOut.Magnitude, false)
--     volume *= RallyAudio.sizeScale(i)                         -- the 8th touch sounds bigger than the 1st (<= +15 %)
--     SfxPlayer:SetBed(RallyAudio.bedGain(i))                   -- the crowd bed rises with the rally
--     if RallyAudio.landing(pos) == "justOut" then ... "ohh" end
--     pitch = RallyAudio.pingPitch(speed)                       -- the tape / antenna ping, 0.8 -> 1.3 with speed
--
-- Values in Config.Audio.Rally and Config.Audio.NearMiss.

local Config = require("./Config")
local Court = require("./Court")
local Tune = require("./Tune")

local RallyAudio = {}

-- One rally's running tally: `touches` player touches after the serve, `speedSum` their outgoing speeds (studs/s),
-- `intensity` the running peak 0..1, `swelled` the crowd swell already played this rally.
export type State = { touches: number, speedSum: number, intensity: number, swelled: boolean }

export type Landing = "in" | "justOut" | "out"

local function finite(x: number?): number?
	if x == nil or x ~= x or x == math.huge or x == -math.huge then
		return nil
	end
	return x
end

function RallyAudio.new(): State
	return { touches = 0, speedSum = 0, intensity = 0, swelled = false }
end

-- A new rally (the serve toss): everything back to 0.
function RallyAudio.reset(s: State)
	s.touches, s.speedSum, s.intensity, s.swelled = 0, 0, 0, false
end

-- The intensity of a rally with `touches` touches after the serve at `avgSpeed` (studs/s) average outgoing speed:
-- min(touches / FullTouches, 1) x (SpeedFloor + (1 - SpeedFloor) x min(avgSpeed / FullSpeed, 1)). 0 with no touch.
function RallyAudio.raw(touches: number, avgSpeed: number?): number
	local r = Config.Audio.Rally
	local n = math.max(finite(touches) or 0, 0)
	if n <= 0 then
		return 0
	end
	local v = math.max(finite(avgSpeed) or 0, 0)
	local count = math.min(n / r.FullTouches, 1)
	local speed = r.SpeedFloor + (1 - r.SpeedFloor) * math.min(v / r.FullSpeed, 1)
	return math.clamp(count * speed, 0, 1)
end

-- Is this touch the serve itself (intensity stays 0)? The server's serve flag, a float serve's kind, or the ball
-- was on a toss (`prevKind` = the kind of the path it was on: our own predicted jump serve has no flag yet).
function RallyAudio.isServeTouch(kind: string, serveFlag: boolean?, prevKind: string?): boolean
	return serveFlag == true or kind == "Serve" or prevKind == "Toss" or prevKind == "JumpToss"
end

-- One player touch sending the ball off at `speed` studs/s (`serve` = RallyAudio.isServeTouch: resets instead).
-- Returns the intensity after it (never lower than before in the same rally: a slow touch late in a long rally
-- doesn't quieten the crowd) and whether the crowd swell starts now (the first time the intensity reaches SwellAt).
function RallyAudio.touch(s: State, speed: number?, serve: boolean): (number, boolean)
	if serve then
		RallyAudio.reset(s)
		return 0, false
	end
	s.touches += 1
	s.speedSum += math.max(finite(speed) or 0, 0)
	s.intensity = math.max(s.intensity, RallyAudio.raw(s.touches, s.speedSum / s.touches))
	local swell = not s.swelled and s.intensity >= Config.Audio.Rally.SwellAt
	if swell then
		s.swelled = true
	end
	return s.intensity, swell
end

-- The feedback size at intensity `i`: 1 + SizeGrowth x i (SizeGrowth <= 0.15, the task's cap).
function RallyAudio.sizeScale(i: number?): number
	local g = math.clamp(Config.Audio.Rally.SizeGrowth, 0, 0.15)
	return 1 + g * math.clamp(finite(i) or 0, 0, 1)
end

-- The crowd bed's gain at intensity `i`: BedLow at the serve -> 1 at full intensity.
function RallyAudio.bedGain(i: number?): number
	local low = Config.Audio.Rally.BedLow
	return low + (1 - low) * math.clamp(finite(i) or 0, 0, 1)
end

-- Move the bed's gain `current` toward `target` over `dt` s: a full 0 -> 1 change takes Audio.Rally.BedTime s
-- (no jump when a new rally drops the intensity to 0). BedTime 0 = at once.
function RallyAudio.slew(current: number, target: number, dt: number): number
	local time = Tune.get("Audio.Rally.BedTime")
	local step = if time > 0 then math.max(finite(dt) or 0, 0) / time else math.huge
	if current < target then
		return math.min(current + step, target)
	end
	return math.max(current - step, target)
end

-- Where a dead ball first touches the floor at `pos` (Y ignored): "in" (Court.isIn), "justOut" (outside the lines by
-- at most NearMiss.JustOut studs on the worse axis) or "out".
function RallyAudio.landing(pos: Vector3): Landing
	if Court.isIn(pos) then
		return "in"
	end
	local over = math.max(math.abs(pos.X) - Court.halfLength(), math.abs(pos.Z) - Court.halfWidth())
	return if over <= Config.Audio.NearMiss.JustOut then "justOut" else "out"
end

-- Did a ball crossing the net plane at `pos` actually hit an antenna (not just pass wide of it)? The antenna stands
-- on each sideline from the net's bottom to AntennaHeight above its top; a hit = the ball's centre within its
-- radius + half the antenna's thickness of the pole, inside that height.
function RallyAudio.antennaHit(pos: Vector3): boolean
	local c = Config.Court
	local reach = Config.Ball.Diameter / 2 + c.AntennaThickness / 2
	local top = Court.netTopY()
	if pos.Y < top - c.NetDepth - reach or pos.Y > top + c.AntennaHeight + reach then
		return false
	end
	return math.abs(math.abs(pos.Z) - Court.halfWidth()) <= reach
end

-- The tape / antenna ping's PlaybackSpeed for a ball arriving at `speed` studs/s: PingLow at PingSlow or slower,
-- PingHigh at PingFast or faster, linear between (Rocket League's crossbar ping). Unknown speed = PingLow.
function RallyAudio.pingPitch(speed: number?): number
	local m = Config.Audio.NearMiss
	local v = finite(speed) or 0
	local u = if m.PingFast > m.PingSlow
		then math.clamp((v - m.PingSlow) / (m.PingFast - m.PingSlow), 0, 1)
		else 1
	return m.PingLow + (m.PingHigh - m.PingLow) * u
end

return RallyAudio
