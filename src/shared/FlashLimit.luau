--!strict
-- FlashLimit (T-189 part C): the global flash limiter (WCAG 2.3.1 / XAG 118). Every effect that starts a flash (a
-- white core, a rim flash, a screen-bright burst) asks first; the answer is shared across all of them (FlashGate).
--
--     local state = FlashLimit.new()
--     if FlashLimit.allow(state, os.clock(), reduced) then -- start the flash
--
-- A start is allowed when fewer than MaxPerSecond starts happened in the last 1 s and the last one is at least MinGap s
-- ago (Config.FlashLimit; the Reduced* pair when `reduced`). An allowed start is recorded; a refused one is not.

local Config = require("./Config")
local Tune = require("./Tune")

local FlashLimit = {}

export type State = { starts: { number } } -- allowed start times, oldest first (at most the last second's)

function FlashLimit.new(): State
	return { starts = {} }
end

local WINDOW = 1 -- s: "per second" (WCAG: in any one-second period)

function FlashLimit.allow(state: State, now: number, reduced: boolean?): boolean
	if now ~= now then
		return false
	end
	local lim = Config.FlashLimit
	local maxPer = if reduced then lim.ReducedMaxPerSecond else lim.MaxPerSecond
	local gap = if reduced then Tune.get("FlashLimit.ReducedMinGap") else Tune.get("FlashLimit.MinGap")
	local starts = state.starts
	while #starts > 0 and now - starts[1] >= WINDOW do
		table.remove(starts, 1)
	end
	local last: number? = starts[#starts]
	if last ~= nil and now < last then
		-- the clock went back (a new session's clock): forget the old starts rather than refuse forever
		table.clear(starts)
		last = nil
	end
	if #starts >= maxPer or (last ~= nil and now - last < gap) then
		return false
	end
	table.insert(starts, now)
	return true
end

-- A-193: the multiplier on each flash's peak (brightness / opacity): FlashLimit.ReducedIntensity with Reduce flashing
-- on, 1 with it off. The views (SpikeFx / StillpointFx / the rim flash, T-189 part A) scale their peak by it.
function FlashLimit.intensity(reduced: boolean?): number
	if not reduced then
		return 1
	end
	return math.clamp(Tune.get("FlashLimit.ReducedIntensity"), 0, 1)
end

return FlashLimit
