--!strict
-- BotLimits (T-116, human 10:12 AM PST Nov 29: "remove the limits for now but keep them in memory"): the one reader of
-- the built-in human-like limits a bot plays with. Pure (Tune + Config only; unit-tested in Lune).
--
--   Bot.HumanLimits (TUNE 0 / 1, default 0 = off): perfect bots. Each limit reads its live TUNE `Bot.<name>`, whose
--     Config default is the perfect value (Reaction 0, VirtualLatency 0, ServeAimErrorMin 0, GlideNoise 0,
--     PracticeDifficulty 1). The live TUNE still moves it (the engine scenarios inject Bot.VirtualLatency this way).
--   Bot.HumanLimits 1: every limit is the old value kept on file in Config.Bot.HumanLimitValues (Reaction 0.12,
--     VirtualLatency 0.06, ServeAimErrorMin 0.5, GlideNoise 0.5, PracticeDifficulty 0.6): today's play before T-116,
--     bit for bit (the 60 x set hash row). The live TUNE of a limit is ignored while the switch is on.
--
--   BotLimits.NAMES        the five limit names (frozen).
--   BotLimits.on()         Bot.HumanLimits >= 0.5.
--   BotLimits.get(name)    the value in force now (errors on an unknown name).
--   BotLimits.reaction()   = get("Reaction"): s before a bot starts moving for a new ball at max difficulty. 0 means the
--                          first frame the bot sees after the event (it plans on that frame), never before it.
--
-- Only the player side is out of scope: input buffers, the frame windows, RootReport / rewind tolerances and every
-- human-timing test row stay as they are (a row lists those keys). Readers call get at use time (never cache).

local Config = require("./Config")
local Tune = require("./Tune")

local BotLimits = {}

BotLimits.NAMES =
	table.freeze({ "Reaction", "VirtualLatency", "ServeAimErrorMin", "GlideNoise", "PracticeDifficulty" })

local known: { [string]: boolean } = {}
for _, name in BotLimits.NAMES do
	known[name] = true
end

function BotLimits.on(): boolean
	return Tune.get("Bot.HumanLimits") >= 0.5
end

function BotLimits.get(name: string): number
	if not known[name] then
		error(`BotLimits: unknown limit {name}`)
	end
	if BotLimits.on() then
		return (Config.Bot.HumanLimitValues :: any)[name] :: number
	end
	return Tune.get(`Bot.{name}`)
end

function BotLimits.reaction(): number
	return BotLimits.get("Reaction")
end

return table.freeze(BotLimits)
