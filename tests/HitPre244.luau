--!strict
-- T-244 / T-246 / T-249 / T-247 part B (human 9:58 / 10:02 / 10:05 PM PST Dec 7, the urgent hitbox + timing batch): run a
-- spec's named rows on the values before that batch: the thin receive slab centred on the root (Receive.BoxForward 0,
-- BoxUp 0, BoxSize.Thickness 1.6), the receive arcs before T-244 step 3's re-fit for the new contact (ArcHeight /
-- ArcHeightSteep), the 0.5 s jump charge, the 0.5 s receive / set / spike buffers, and the slow walk-only bump stance
-- (Movement.BumpStanceSpeedMultiplier 0.6, read from Config, so the bots' stance model in BotBrain.motion is swapped
-- for the pre-T-247 one for the row's duration). Those rows replay scenes found on the old values (a seed's
-- match, captured worlds, a ball that met the thin slab); on the new box / timings the scene is a different rally, so
-- the logic they check would go unchecked. Their live twins (the same finder on today's Config) come in the batch's
-- deferred commit. Usage, like tests/SetPre242R (composable with it):
--   `test = require("./HitPre244")(test, { "row name", ... })`. A listed name the spec never registers fails this
-- helper's own row.
local Tune = require("../src/shared/Tune")
local BotBrain = require("../src/shared/BotBrain")

type TestFn = (name: string, fn: (...any) -> ...any, opts: any?) -> ()

local HIT_PRE244 = table.freeze({
	["Receive.BoxForward"] = 0,
	["Receive.BoxUp"] = 0,
	["Receive.BoxSize.Thickness"] = 1.6,
	["Jump.ChargeTime"] = 0.5,
	["Receive.BufferTime"] = 0.5,
	["Set.BufferTime"] = 0.5,
	["Spike.BufferTime"] = 0.5,
	["Receive.ArcHeight"] = 39.057315, -- T-244 step 3 re-fit the arcs for the new contact; the old world used these
	["Receive.ArcHeightSteep"] = 42.167484,
})
local STANCE_MULT_PRE247 = 0.6

-- The pre-T-247 bot stance: walk x 0.6, never sprints (BotBrain.motion before T-247).
local function withOldStance(fn: (...any) -> ...any, ...: any): ...any
	local motion = BotBrain.motion
	local savedSpeed, savedStanceSpeed = motion.speed, motion.stanceSpeed
	motion.stanceSpeed = function(_stamina: number?): number
		return Tune.get("Movement.WalkSpeed") * STANCE_MULT_PRE247
	end
	motion.speed = function(need: number, stamina: number, stance: boolean): number
		if stance then
			return Tune.get("Movement.WalkSpeed") * STANCE_MULT_PRE247
		end
		return savedSpeed(need, stamina, false)
	end
	local res = table.pack(pcall(fn, ...))
	motion.speed, motion.stanceSpeed = savedSpeed, savedStanceSpeed
	if not res[1] then
		error(res[2], 0)
	end
	return table.unpack(res, 2, res.n)
end

local function pinned(fn: (...any) -> ...any, ...: any): ...any
	return Tune.withOverrides(HIT_PRE244 :: any, withOldStance, fn, ...)
end

local function wrap(test: TestFn, names: { string }): TestFn
	local seen: { [string]: boolean } = {}
	for _, n in names do
		seen[n] = false
	end
	local function wrapped(name: string, fn: (...any) -> ...any, opts: any?)
		if seen[name] == false then
			seen[name] = true
			test(name, function(...)
				return pinned(fn, ...)
			end, opts)
		else
			test(name, fn, opts)
		end
	end
	test("T-244 batch: every HitPre244 pin names a row of this spec", function()
		local missing = {}
		for n, s in seen do
			if not s then
				table.insert(missing, n)
			end
		end
		table.sort(missing)
		assert(#missing == 0, `HitPre244 pins name no row: {table.concat(missing, " | ")}`)
	end)
	return wrapped
end

return wrap
