--!strict
-- SfxMath (T-189 part C): the pure rules behind SfxPlayer and ContactFeedback's layered contact audio. No Instances.
--
--     local i = SfxMath.pick(4, last, rng:NextNumber())      -- a take 1..4, never `last` again
--     local layers = SfxMath.contactLayers("Spike", 0.9, nil, false, true)
--     -- { {bank = "SpikeHeavy", main = true}, {bank = "SpikeSweetener", volume = 0.56}, {bank = "SpikeSub", volume = 0.5} }
--     if SfxMath.ducks("Block", 0, true) then duckAt = now end
--     crowd.Volume = SfxMath.groupVolume("Crowd", slider, master, SfxMath.duckDb(now - duckAt))
--
-- Values in Config.Audio (banks, groups, duck) and Config.Feedback.Tiers (HeavyPower, the Incoming speeds).

local Config = require("./Config")
local Tune = require("./Tune")

local SfxMath = {}

local function finite(x: number?): number?
	if x == nil or x ~= x or x == math.huge or x == -math.huge then
		return nil
	end
	return x
end

-- A take 1..n from `r` (0 <= r < 1, the caller's uniform draw), never `last` when n > 1 and Config.Audio.NoRepeat:
-- uniform over the other n - 1 takes. n < 1 -> nil (nothing uploaded). `last` nil / out of range = no previous take.
function SfxMath.pick(n: number, last: number?, r: number): number?
	if n < 1 then
		return nil
	elseif n == 1 then
		return 1
	end
	local u = math.clamp(finite(r) or 0, 0, 1 - 1e-12)
	if not Config.Audio.NoRepeat or last == nil or last < 1 or last > n then
		return math.floor(u * n) + 1
	end
	local i = math.floor(u * (n - 1)) + 1 -- 1..n-1
	return if i >= last then i + 1 else i
end

-- The indices of `ids` that hold an uploaded asset (not ""), in order.
function SfxMath.uploaded(ids: { string }): { number }
	local out = {}
	for i, id in ids do
		if id ~= "" then
			table.insert(out, i)
		end
	end
	return out
end

-- One sound layer of a contact: `bank` (Config.Audio.Banks name), `main` = the kind's own thump (its volume and pitch
-- come from FeedbackMath.touchSound), else `volume` = the layer's volume before the master.
export type Layer = { bank: string, main: boolean, volume: number? }

-- The receive bank by incoming speed (studs/s): soft below Tiers.Incoming.SoftSpeed, hard from HardSpeed, firm in
-- between; unknown speed = soft.
function SfxMath.receiveBank(incoming: number?): string
	local inc = Config.Feedback.Tiers.Incoming
	local v = finite(incoming)
	if v == nil or v < inc.SoftSpeed then
		return "ReceiveSoft"
	elseif v < inc.HardSpeed then
		return "ReceiveFirm"
	end
	return "ReceiveHard"
end

-- The layers a touch plays (GAMEFEEL_CASE_STUDIES §3; docs/art/sfx/README "What plays when"):
-- - Receive: one receive take by incoming speed; Dive: a dig; Set / Feint: the clean set tick; Serve: the float pop;
-- - Spike: light below Tiers.HeavyPower, heavy from it; from HeavyPower also the sweetener (every viewer, volume
--   Banks.SpikeSweetener.Volume -> Audio.SweetenerHigh over HeavyPower -> 1) and, on the hitter's own screen (`own`),
--   the sub thump;
-- - Block: a touch, or a stuff (`stuffed`) with the net rattle and the crowd roar under it.
-- `power` 0..1 (the spike's outgoing power), `incoming` studs/s. Unknown kinds -> none.
function SfxMath.contactLayers(
	kind: string,
	power: number?,
	incoming: number?,
	stuffed: boolean?,
	own: boolean?
): { Layer }
	local audio = Config.Audio
	if kind == "Receive" then
		return { { bank = SfxMath.receiveBank(incoming), main = true } }
	elseif kind == "Dive" then
		return { { bank = "Dig", main = true } }
	elseif kind == "Set" or kind == "Feint" then
		return { { bank = "Set", main = true } }
	elseif kind == "Serve" then
		return { { bank = "ServeFloat", main = true } }
	elseif kind == "Spike" then
		local heavy = Config.Feedback.Tiers.HeavyPower
		local p = math.clamp(finite(power) or 0, 0, 1)
		if p < heavy then
			return { { bank = "SpikeLight", main = true } }
		end
		local u = if heavy < 1 then (p - heavy) / (1 - heavy) else 1
		local low = audio.Banks.SpikeSweetener.Volume
		local layers: { Layer } = {
			{ bank = "SpikeHeavy", main = true },
			{ bank = "SpikeSweetener", main = false, volume = low + (audio.SweetenerHigh - low) * u },
		}
		if own then
			table.insert(layers, { bank = "SpikeSub", main = false, volume = audio.Banks.SpikeSub.Volume })
		end
		return layers
	elseif kind == "Block" then
		if not stuffed then
			return { { bank = "BlockTouch", main = true } }
		end
		return {
			{ bank = "BlockStuff", main = true },
			{ bank = "NetRattle", main = false, volume = audio.StuffRattle },
			{ bank = "CrowdRoar", main = false, volume = audio.StuffRoar },
		}
	end
	return {}
end

-- Does this touch duck the crowd? A heavy spike (power >= Tiers.HeavyPower) or a stuff block; nothing else.
function SfxMath.ducks(kind: string, power: number?, stuffed: boolean?): boolean
	if kind == "Spike" then
		return math.clamp(finite(power) or 0, 0, 1) >= Config.Feedback.Tiers.HeavyPower
	end
	return kind == "Block" and stuffed == true
end

-- The crowd's duck (dB, <= 0) `age` s after the duck started: Audio.Duck.Db for Hold s, back to 0 linearly over
-- Release s, 0 before the start (negative age), after it, or with no duck (nil / NaN age).
function SfxMath.duckDb(age: number?): number
	local a = finite(age)
	if a == nil or a < 0 then
		return 0
	end
	local db = Config.Audio.Duck.Db
	local hold = Tune.get("Audio.Duck.Hold")
	local release = Tune.get("Audio.Duck.Release")
	if a < hold then
		return db
	elseif release > 0 and a < hold + release then
		return db * (1 - (a - hold) / release)
	end
	return 0
end

-- A SoundGroup's volume: Audio.Groups[group] x the player's `slider` (0..1) x `duckDb` (as a gain); Crowd and UI also
-- x the master SoundVolume (`master`; Effects sounds take it per sound). Unknown group -> 0. Non-numbers / NaN -> 0.
function SfxMath.groupVolume(group: string, slider: number?, master: number?, duckDb: number?): number
	local base = (Config.Audio.Groups :: any)[group] :: number?
	if base == nil then
		return 0
	end
	local s = math.clamp(finite(slider) or 0, 0, 1)
	local m = if group == "Effects" then 1 else math.clamp(finite(master) or 0, 0, 1)
	local d = math.min(finite(duckDb) or 0, 0)
	return base * s * m * 10 ^ (d / 20)
end

return SfxMath
