--!strict
-- BotParams (T-108 part 1): the bot numbers a tuner may change, and param sets over them. Pure (tools / tests only).
--
-- The list = TuneList's "Bots" group minus the numbers that are not brain skill:
--   Bot.VirtualLatency (R-044 fairness vs humans), the T-116 limits (Bot.HumanLimits, Bot.Reaction, Bot.ServeAimErrorMin,
--   Bot.GlideNoise), Bot.Difficulty / Bot.PracticeDifficulty (the level knob itself),
--   Bot.AirAccel / Bot.AirInputDelay (measured player physics, T-104 part 0: same physics as players),
--   Bot.ServeDelay (match pace, not play).
-- Each param keeps its TuneList range. A param whose TuneList step is 1 over an integer range is a switch / mode
-- (Bot.ReadMatch, Bot.PartialBlock, Bot.RunAttack, Bot.ReadRun): `discrete`, integer values only.
--
-- A param set is a map path -> value. Defaults = today's Config (TuneList.defaultOf).
--   BotParams.list()             { Param } in TuneList order (frozen).
--   BotParams.isParam(path)
--   BotParams.defaults()         every param -> its Config default (fresh table).
--   BotParams.validate(set)      (true, nil) or (false, reason). Refused: an unknown path, a non-number / non-finite
--                                value, a value outside the range, a non-integer discrete value, a pair out of order
--                                (TuneList.Pairs plus Bot.StillpointThinkMin <= Bot.StillpointThinkMax).
--   BotParams.complete(set)      defaults with `set` laid over (not validated).
--   BotParams.toUnit(set, paths) the chosen params as a vector in [0, 1]^n (0 = min, 1 = max); missing = default.
--   BotParams.fromUnit(u, paths) the inverse: clamps to [0, 1], rounds discrete params; a pair pushed out of order
--                                lands with high = low. Always a valid set (of just those paths).
--   BotParams.encode(set)        "path=value;..." sorted by path, %.17g (exact; the run hash's input).

local TuneList = require("../src/shared/TuneList")

local BotParams = {}

export type Param = {
	path: string,
	min: number,
	max: number,
	default: number,
	discrete: boolean,
}
export type Set = { [string]: number }

local EXCLUDED = table.freeze({
	["Bot.VirtualLatency"] = true,
	-- T-116: the human-like limits (BotLimits) and their switch are not brain skill either
	["Bot.HumanLimits"] = true,
	["Bot.Reaction"] = true,
	["Bot.ServeAimErrorMin"] = true,
	["Bot.GlideNoise"] = true,
	["Bot.Difficulty"] = true,
	["Bot.PracticeDifficulty"] = true,
	["Bot.AirAccel"] = true,
	["Bot.AirInputDelay"] = true,
	["Bot.ServeDelay"] = true,
})

local params: { Param } = {}
local paramOf: { [string]: Param } = {}
for _, entry in TuneList.Entries do
	if entry.group == "Bots" and not EXCLUDED[entry.path] then
		local p: Param = table.freeze({
			path = entry.path,
			min = entry.min,
			max = entry.max,
			default = TuneList.defaultOf(entry.path) :: number,
			discrete = entry.step == 1 and entry.min % 1 == 0 and entry.max % 1 == 0,
		})
		table.insert(params, p)
		paramOf[entry.path] = p
	end
end
table.freeze(params)

local pairs_: { TuneList.Pair } = { { low = "Bot.StillpointThinkMin", high = "Bot.StillpointThinkMax" } }
for _, pair in TuneList.Pairs do
	if paramOf[pair.low] and paramOf[pair.high] then
		table.insert(pairs_, pair)
	end
end

function BotParams.list(): { Param }
	return params
end

function BotParams.isParam(path: unknown): boolean
	return type(path) == "string" and paramOf[path] ~= nil
end

function BotParams.param(path: string): Param?
	return paramOf[path]
end

function BotParams.defaults(): Set
	local set: Set = {}
	for _, p in params do
		set[p.path] = p.default
	end
	return set
end

function BotParams.complete(set: Set): Set
	local out = BotParams.defaults()
	for path, v in set do
		out[path] = v
	end
	return out
end

function BotParams.validate(set: unknown): (boolean, string?)
	if type(set) ~= "table" then
		return false, "not a table"
	end
	for path, v in set :: { [any]: any } do
		local p = if type(path) == "string" then paramOf[path] else nil
		if not p then
			return false, `{tostring(path)} is not a bot param`
		end
		if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
			return false, `{path} = {tostring(v)} is not a finite number`
		end
		if v < p.min or v > p.max then
			return false, `{path} = {v} is outside [{p.min}, {p.max}]`
		end
		if p.discrete and v % 1 ~= 0 then
			return false, `{path} = {v} must be a whole number`
		end
	end
	local full = BotParams.complete(set :: Set)
	for _, pair in pairs_ do
		if full[pair.low] > full[pair.high] then
			return false, `{pair.low} = {full[pair.low]} > {pair.high} = {full[pair.high]}`
		end
	end
	return true, nil
end

local function must(path: string): Param
	local p = paramOf[path]
	if not p then
		error(`BotParams: {path} is not a bot param`, 3)
	end
	return p
end

function BotParams.toUnit(set: Set, paths: { string }): { number }
	local u = table.create(#paths)
	for i, path in paths do
		local p = must(path)
		local v = set[path]
		if v == nil then
			v = p.default
		end
		u[i] = if p.max > p.min then (v - p.min) / (p.max - p.min) else 0
	end
	return u
end

function BotParams.fromUnit(u: { number }, paths: { string }): Set
	assert(#u == #paths, "BotParams.fromUnit: vector and path list differ in length")
	local set: Set = {}
	for i, path in paths do
		local p = must(path)
		local x = math.clamp(u[i], 0, 1)
		local v = p.min + x * (p.max - p.min)
		if p.discrete then
			v = math.clamp(math.floor(v + 0.5), p.min, p.max)
		end
		set[path] = v
	end
	for _, pair in pairs_ do
		local lo, hi = set[pair.low], set[pair.high]
		if lo ~= nil or hi ~= nil then
			local loV = if lo ~= nil then lo else paramOf[pair.low].default
			local hiV = if hi ~= nil then hi else paramOf[pair.high].default
			if loV > hiV then
				if hi ~= nil then
					set[pair.high] = loV
				else
					set[pair.low] = hiV
				end
			end
		end
	end
	return set
end

function BotParams.encode(set: Set): string
	local paths: { string } = {}
	for path in set do
		table.insert(paths, path)
	end
	table.sort(paths)
	local parts = table.create(#paths)
	for i, path in paths do
		parts[i] = string.format("%s=%.17g", path, set[path])
	end
	return table.concat(parts, ";")
end

return BotParams
