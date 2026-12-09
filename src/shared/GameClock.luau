--!strict
-- GameClock (T-067, GDD 3.12b): the game-time clock every gameplay system reads instead of workspace:GetServerTimeNow()
-- / os.clock(), so a Stillpoint freeze pauses the ball, the timers and the lag-compensation history at once.
-- See FreezeClock for the mapping (game time = real time minus the frozen intervals before it).
--
-- Server: owns the FreezeClock. GameClock.freeze(untilReal) / GameClock.unfreeze() start and end a freeze and publish
-- it on Workspace attributes (one string so a client never sees half an update; FreezeClock.encode / decode):
--   NetFreezeClock = "total frozen time of finished freezes,real start of the running freeze or 0,its real untilT or 0"
--   NetFrozen      = true while a freeze runs (readability / other scripts)
-- Client: a FreezeMirror of the attribute. now() = server time minus the finished total, held at the freeze's start
-- while one runs (capped at its untilT, like the server). localNow() is the same idea on os.clock for client-only
-- timers (charge, jump float, animation): it stands still while the clock is held and resumes with no step.
-- R-038 (A-110 §3): the Stillpoint hitter predicts its own freeze at the press (predictFreeze): game time stands at the
-- press's game time until pressReal + FreezeTime; the server's freeze absorbs it when its attribute lands (game time
-- moves to the server's instant then; localNow doesn't move); cancelPrediction drops it (rejected / timeout / reset).
--
-- R-246: the Stillpoint pick ends the freeze at the click. Server: GameClock.unfreeze(atReal) (FreezeClock.finishAt: the
-- validated pick stamp; nil = now). Client: the hitter predicts it at the click (predictUnfreeze: the shown freeze ends
-- at that real time, game time resumes from it, Changed(false)); cancelUnfreezePrediction shows the freeze again at the
-- same held instant (Changed(true)); the server's attribute finishing the freeze absorbs it (no Changed).
--
-- GameClock.Changed fires (frozen: boolean) on both sides when a freeze starts / ends (client: when the attribute
-- arrives, or a prediction starts / is cancelled; not when the server's freeze takes over a prediction).

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local FreezeClock = require("./FreezeClock")
local FreezeMirror = require("./FreezeMirror")
local Signal = require("./Signal")

local ATTRIBUTE = "NetFreezeClock"
local FROZEN_ATTRIBUTE = "NetFrozen"

local GameClock = {}

GameClock.Changed = Signal.new() :: Signal.Signal<boolean>

local isServer = RunService:IsServer()

-- The client-local clock source (one os.clock read for localNow and the mirror).
local function osNow(): number
	return os.clock()
end

local function realNow(): number
	return Workspace:GetServerTimeNow()
end

-- Server state.
local clock = FreezeClock.new()

-- Client mirror (R-038: FreezeMirror).
local mirror = FreezeMirror.new()
local cancels = 0 -- R-038 Pass: successful cancelPrediction calls (GameClock.cancelCount)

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
	return FreezeMirror.now(mirror, t)
end

-- Client-local game clock (os.clock based): stands still while frozen. Server: same as os.clock minus frozen time.
function GameClock.localNow(): number
	local t = osNow()
	if isServer then
		return t - FreezeClock.frozenBetween(clock, -math.huge, realNow())
	end
	return FreezeMirror.localNow(mirror, t)
end

function GameClock.isFrozen(): boolean
	local t = realNow()
	if isServer then
		return FreezeClock.isFrozen(clock, t)
	end
	return FreezeMirror.isFrozen(mirror, t)
end

-- Real untilT of the running freeze (nil when not frozen). Client: the server's, else a live prediction's.
function GameClock.frozenUntil(): number?
	if isServer then
		local f = FreezeClock.active(clock)
		return if f then f.untilT else nil
	end
	return FreezeMirror.untilReal(mirror)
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

-- Server: end the running freeze now, or (R-246) at real time `atReal` (the pick's validated click time; clamped by
-- FreezeClock.finishAt: never in the future, never before the freeze's start). Returns the frozen duration and the real
-- time it ended at ((nil, nil) if none ran).
function GameClock.unfreeze(atReal: number?): (number?, number?)
	assert(isServer, "GameClock.unfreeze is server-only")
	local duration, endReal = FreezeClock.finishAt(clock, atReal, realNow())
	if duration then
		publish()
		GameClock.Changed:Fire(false)
	end
	return duration, endReal
end

-- R-246 server: real start of the running freeze (nil when none runs): the pick stamp's lower clamp.
function GameClock.frozenSince(): number?
	assert(isServer, "GameClock.frozenSince is server-only")
	return FreezeClock.startedAt(clock)
end

-- R-038 client: the local Stillpoint hitter's predicted freeze from its press (game time pressGame, ends at real
-- untilReal). true = started (Changed(true) fired); false = refused (a freeze is shown or one is predicted already).
function GameClock.predictFreeze(pressGame: number, untilReal: number): boolean
	assert(not isServer, "GameClock.predictFreeze is client-only")
	local ok = FreezeMirror.predict(mirror, pressGame, untilReal, realNow(), osNow())
	if ok then
		GameClock.Changed:Fire(true)
	end
	return ok
end

-- R-038 client: drop the predicted freeze. true = the clock runs again (Changed(false) fired); false = nothing was
-- predicted, or the server's freeze had already taken it over.
function GameClock.cancelPrediction(): boolean
	assert(not isServer, "GameClock.cancelPrediction is client-only")
	local ok = FreezeMirror.cancel(mirror, osNow())
	if ok then
		cancels += 1 -- before Changed(false): the hold reads it in its handler
		GameClock.Changed:Fire(false)
	end
	return ok
end

-- R-038 Pass (client): how many predictions were cancelled so far. A hold that saw one cancelled since it started knows
-- no end path is coming (the server never froze), so it doesn't wait for one (FreezePredict.cancelledSince).
function GameClock.cancelCount(): number
	return cancels
end

-- R-246 client: may the hitter's pick predict the release now (the server's freeze is shown, nothing predicted)?
function GameClock.canPredictUnfreeze(): boolean
	return not isServer and FreezeMirror.canPredictRelease(mirror, realNow())
end

-- R-246 client: the hitter's pick clicked at real `atReal`: the shown freeze ends there. true = the clock runs again
-- (Changed(false) fired); false = refused (canPredictUnfreeze).
function GameClock.predictUnfreeze(atReal: number): boolean
	assert(not isServer, "GameClock.predictUnfreeze is client-only")
	local ok = FreezeMirror.predictRelease(mirror, atReal, realNow(), osNow())
	if ok then
		GameClock.Changed:Fire(false)
	end
	return ok
end

-- R-246 client: drop the predicted release (pick rejected / unanswered). true = frozen again at the held instant
-- (Changed(true) fired); false = nothing predicted, or the server's attribute already ended the freeze.
function GameClock.cancelUnfreezePrediction(): boolean
	assert(not isServer, "GameClock.cancelUnfreezePrediction is client-only")
	local ok = FreezeMirror.cancelRelease(mirror, realNow(), osNow())
	if ok then
		GameClock.Changed:Fire(true)
	end
	return ok
end

-- R-246 client: is the pick's release predicted (not yet confirmed by the attribute)?
function GameClock.isReleasePredicted(): boolean
	return not isServer and mirror.releaseAt ~= nil
end

-- R-038 client: is a predicted freeze live (not yet taken over by the server's)?
function GameClock.isPredicted(): boolean
	return not isServer and mirror.predicted ~= nil
end

local function onAttribute()
	local newTotal, start, untilT = FreezeClock.decode(Workspace:GetAttribute(ATTRIBUTE))
	if not newTotal or not start or not untilT then
		return
	end
	local changed, held = FreezeMirror.apply(mirror, newTotal, start, untilT, realNow(), osNow())
	if changed then
		GameClock.Changed:Fire(held)
	end
end

if not isServer then
	Workspace:GetAttributeChangedSignal(ATTRIBUTE):Connect(onAttribute)
	onAttribute()
end

return GameClock
