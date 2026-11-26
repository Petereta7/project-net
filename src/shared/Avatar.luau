--!strict
-- Avatar (T-062): the normalized body scales every character gets on spawn. Pure: no Instance / `game` access.
--
-- AvatarService (server) copies `Avatar.targetScales()` onto the character's applied HumanoidDescription and calls
-- Humanoid:ApplyDescriptionAsync. `Avatar.differs` skips that (slow, yielding) call when the avatar is already normalized.

local Config = require("./Config")

local Avatar = {}

-- Character attribute AvatarService sets (true) once the scales are normalized (or normalizing was given up).
Avatar.ReadyAttribute = "NetAvatarReady"

-- The HumanoidDescription scale properties T-062 normalizes, in a fixed order.
Avatar.ScaleProperties = table.freeze({
	"HeightScale",
	"WidthScale",
	"DepthScale",
	"HeadScale",
	"ProportionScale",
	"BodyTypeScale",
})

-- The six target values from Config.Avatar.Scales (a fresh table).
function Avatar.targetScales(): { [string]: number }
	local scales = Config.Avatar.Scales :: { [string]: number }
	local out: { [string]: number } = {}
	for _, name in Avatar.ScaleProperties do
		out[name] = scales[name]
	end
	return out
end

-- True when any of the six values in `current` is not the target (within `eps`, default 1e-4).
function Avatar.differs(current: { [string]: number }, target: { [string]: number }, eps: number?): boolean
	local tolerance = eps or 1e-4
	for _, name in Avatar.ScaleProperties do
		local value = current[name]
		if type(value) ~= "number" or math.abs(value - target[name]) > tolerance then
			return true
		end
	end
	return false
end

return Avatar
