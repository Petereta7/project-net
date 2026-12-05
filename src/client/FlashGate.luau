--!strict
-- FlashGate (T-189 part C): the one global flash limiter every flashing effect asks before it starts a flash (a white
-- core, the 1-frame rim flash, a bright burst). Off with the Hit flashes setting (FlashEffects); "Reduce flashing"
-- (ReduceFlashing) uses the stricter limit. The rule is shared/FlashLimit (<= 3 starts / s, >= 0.34 s apart).
--
--     local FlashGate = require(script.Parent.Parent.FlashGate) -- from a Controller
--     if FlashGate.tryStart() then -- show the flash (it counts against the limit)
--
-- Views wire it in T-188 / T-189 part A (C leaves the VFX view files alone); a refused flash plays its effect without
-- the flash, never later (a late flash would read as a second hit).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FlashLimit = require(ReplicatedStorage.Shared.FlashLimit)
local ClientSettings = require(script.Parent.ClientSettings)

local FlashGate = {}

local state = FlashLimit.new()

-- May a flash start now? `now` defaults to os.clock() (cosmetic, local: the limit is about the screen, not the game).
function FlashGate.tryStart(now: number?): boolean
	if ClientSettings.get("FlashEffects") ~= true then
		return false
	end
	return FlashLimit.allow(state, now or os.clock(), ClientSettings.get("ReduceFlashing") == true)
end

return FlashGate
