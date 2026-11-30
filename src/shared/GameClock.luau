--!strict
-- GameClock (T-067, GDD 3.12b): the game-time clock every gameplay system reads instead of workspace:GetServerTimeNow()
-- / os.clock(), so a Stillpoint freeze pauses the ball, the timers and the lag-compensation history at once.
-- See FreezeClock for the mapping (game time = real time minus the frozen intervals before it).
--
-- Server: owns the FreezeClock. GameClock.freeze(untilReal) / GameClock.unfreeze() start and end a freeze and publish
-- it on Workspace attributes (one string so a client never sees half an update; FreezeClock.encode / decode):
--   NetFreezeClock = "total frozen time of finished freezes,real start of the running freeze or 0,its real untilT or 0"
--   NetFrozen      = true while a freeze runs (readability / other scripts)
-- Client: mirrors the attribute. now() = server time minus the finished total, held at the freeze's start while one
-- runs (capped at its untilT, like the server). localNow() is the same idea on os.clock for client-only timers (charge,
-- jump float, animation): it stops while frozen and, on unfreeze, skips exactly the server's frozen duration.
--
-- GameClock.Changed fires (frozen: boolean) on both sides when a freeze starts / ends (client: when the attribute
-- arrives).

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local FreezeClock = require("./FreezeClock")
local Signal = require("./Signal")

local ATTRIBUTE = "NetFreezeClock"
local FROZEN_ATTRIBUTE = "NetFrozen"

local GameClock = {}

GameClock.Changed = Signal.new() :: Signal.Signal<boolean>

local isServer = RunService:IsServer()

local function realNow(): number
	return Workspace:GetServerTimeNow()
end

-- Server state.
local clock = FreezeClock.new()

-- Client mirror.
local mirrorTotal = 0
local mirrorStart = 0
local mirrorUntil = 0
local localFrozenTotal = 0
local localFreezeAt: number? = nil

local function publish()
	local f = FreezeClock.active(clock)
	Workspace:SetAttribute(
		ATTRIBUTE,
		FreezeClock.encode(
			FreezeClock.totalFinished(clock),
			if f then f.start else 0,
			if f then f.untilT else 0
		)
	)
	Workspace:SetAttribute(FROZEN_ATTRIBUTE, f ~= nil)
end

local function clientFrozen(t: number): boolean
	return mirrorStart > 0 and t >= mirrorStart and t < mirrorUntil
end

-- Real server time (unaffected by freezes): for countdowns to a freeze's untilT.
function GameClock.realNow(): number
	return realNow()
end

-- Game time on the server clock (the clock trajectories, touch requests and timers use).
function GameClock.now(): number
	local t = realNow()
	if isServer then
		return FreezeClock.shift(clock, t)
	end
	if mirrorStart > 0 and t >= mirrorStart then
		return t - mirrorTotal - (math.min(t, mirrorUntil) - mirrorStart)
	end
	return t - mirrorTotal
end

-- Client-local game clock (os.clock based): stands still while frozen. Server: same as os.clock minus frozen time.
function GameClock.localNow(): number
	local t = os.clock()
	if isServer then
		return t - FreezeClock.frozenBetween(clock, -math.huge, realNow())
	end
	local at = localFreezeAt
	if at then
		return t - localFrozenTotal - math.min(t - at, mirrorUntil - mirrorStart)
	end
	return t - localFrozenTotal
end

function GameClock.isFrozen(): boolean
	local t = realNow()
	if isServer then
		return FreezeClock.isFrozen(clock, t)
	end
	return clientFrozen(t)
end

-- Real untilT of the running freeze (nil when not frozen).
function GameClock.frozenUntil(): number?
	if isServer then
		local f = FreezeClock.active(clock)
		return if f then f.untilT else nil
	end
	return if mirrorStart > 0 then mirrorUntil else nil
end

-- T-067: was game time g taken inside a freeze (a frozen clock's reading)? Server only.
function GameClock.insideFreeze(g: number): boolean
	return FreezeClock.insideFreeze(clock, g)
end

-- Server: start a freeze now, lasting until real time untilReal at the latest. (ok, reason) as FreezeClock.begin.
-- R-038: `lead` = game seconds from the hitter's press to now (FreezeClock Freeze.lead; insideFreeze covers it).
function GameClock.freeze(untilReal: number, lead: number?): (boolean, string?)
	assert(isServer, "GameClock.freeze is server-only")
	local ok, reason = FreezeClock.begin(clock, realNow(), untilReal, lead)
	if ok then
		publish()
		GameClock.Changed:Fire(true)
	end
	return ok, reason
end

-- Server: end the running freeze now. Returns the frozen duration (nil if none ran).
function GameClock.unfreeze(): number?
	assert(isServer, "GameClock.unfreeze is server-only")
	local duration = FreezeClock.finish(clock, realNow())
	if duration then
		publish()
		GameClock.Changed:Fire(false)
	end
	return duration
end

local function onAttribute()
	local newTotal, start, untilT = FreezeClock.decode(Workspace:GetAttribute(ATTRIBUTE))
	if not newTotal or not start or not untilT then
		return
	end
	local wasFrozen = mirrorStart > 0
	local frozenDelta = newTotal - mirrorTotal
	mirrorTotal, mirrorStart, mirrorUntil = newTotal, start, untilT
	local frozen = mirrorStart > 0
	if frozen and not wasFrozen then
		localFreezeAt = os.clock()
	elseif not frozen and wasFrozen then
		-- Skip exactly the server's frozen duration, so client timers resume where they stopped.
		localFreezeAt = nil
		localFrozenTotal += math.max(0, frozenDelta)
	end
	if frozen ~= wasFrozen then
		GameClock.Changed:Fire(frozen)
	end
end

if not isServer then
	Workspace:GetAttributeChangedSignal(ATTRIBUTE):Connect(onAttribute)
	onAttribute()
end

return GameClock
