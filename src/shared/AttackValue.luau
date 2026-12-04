--!strict
-- AttackValue (T-158 step 2): the value of a set option and of an ape, one place for both (BotTeam.setValue and
-- BotBrain.apeValue call it). Pure: Config / Tune only.
--   Bot.AttackCal 0: the old formulas, bit for bit: a set = Bot.SetValue[option] - Bot.BlockerCost x blockers
--     (+ Bot.OutOfSystemBonus on a bad-pass outside); an ape = Bot.ApeValue x quality - Bot.BlockerCost x blockers.
--   Bot.AttackCal 1: the predicted kill share, fitted on real outcomes (tests/AttackCalib.fit, tools/attack_calib
--     --fit): a set = Bot.KillBase[option] (Bot.KillBaseBad[option] after a bad pass) x Bot.BlockKeep[b]; an ape =
--     Bot.ApeKill x quality x Bot.BlockKeep[b] (b = blockers, 3+ = the top bin). Bot.ApeTouchDiscount / Bot.ApeMargin
--     are then kill-share points.
-- At both flags the middle after a bad pass is not allowed (nil).
local Config = require("./Config")
local Tune = require("./Tune")

local AttackValue = {}

AttackValue.MAX_BLOCKERS = 3 -- Bot.BlockKeep's top bin (b3 = 3 or more)

local function keep(blockers: number): number
	local b = math.clamp(math.floor(blockers), 0, AttackValue.MAX_BLOCKERS)
	return Tune.get(`Bot.BlockKeep.b{b}`)
end

function AttackValue.calibrated(): boolean
	return Tune.get("Bot.AttackCal") >= 0.5
end

-- The value of setting `option` to a hitter `blockers` opponents can close on in time; `bad` = the pass landed farther
-- than Bot.PassQualityRadius from the setter target. nil = not allowed.
function AttackValue.set(option: string, blockers: number, bad: boolean): number?
	if bad and option == "middle" then
		return nil
	end
	if AttackValue.calibrated() then
		local base = if bad then `Bot.KillBaseBad.{option}` else `Bot.KillBase.{option}`
		return Tune.get(base) * keep(blockers)
	end
	local v = Config.Bot.SetValue[option] - Config.Bot.BlockerCost * blockers
	if bad and option == "outside" then
		v += Config.Bot.OutOfSystemBonus
	end
	return v
end

-- The value of an ape of planned spike quality `quality` (1 = a full spike) `blockers` opponents can close on.
function AttackValue.ape(quality: number, blockers: number): number
	if AttackValue.calibrated() then
		return Tune.get("Bot.ApeKill") * quality * keep(blockers)
	end
	return Tune.get("Bot.ApeValue") * quality - Config.Bot.BlockerCost * blockers
end

return AttackValue
