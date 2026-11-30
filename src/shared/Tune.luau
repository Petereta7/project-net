--!strict
-- Tune (T-031): runtime overrides of the Config values in shared/TuneList (the live tuning menu). Pure: no Instance /
-- `game` access (unit-tested in Lune). Config stays the single source of defaults (GDD 0); an override lasts until the
-- server stops.
--
--   Tune.get(path)            override or Config default. Errors on a path not in TuneList (catches typos).
--   Tune.set(path, value)     rejects unlisted paths and non-number / non-finite values; clamps to the entry range,
--                             then to its TuneList pair (low <= high: pushed past the partner -> the partner's value).
--                             Returns (true, stored value) or (false, nil).
--   Tune.reset(path) / resetAll()
--   Tune.snapshot()           overrides only ({ [path]: value }); a value equal to its default is not an override.
--   Tune.applySnapshot(t)     resetAll, then `set` every entry (same validation; two passes in sorted order so a pair
--                             moved together past its default partner still lands where the snapshot says).
--   Tune.exportLines()        "path = value -- was default" per override, sorted by path, numbers as %.4g.
--   Tune.exportReport()       [] with no overrides, else the header line then each exportLines line prefixed
--                             "[NET] TUNE " (T-034: printed by the server on BindToClose and by the menu's Export).
--   Tune.Changed              fires once (no arguments) after any call that changed a value.
--   Tune.withOverrides(map, fn, ...)  (T-108) runs fn(...) with `map` (path -> value) layered over everything: inside fn,
--                             Tune.get returns the map's value first, then the live overrides, then Config. Nested
--                             calls stack (inner wins), and the layer is popped even if fn errors (the error is re-raised).
--                             The map is validated, not clamped: an unlisted path, a non-number / non-finite value, a
--                             value outside the entry range or a TuneList pair pushed out of order (low > high) errors.
--                             The layer is module-wide, so fn must not yield (MatchSim calls it around each team's
--                             planner / driver calls in one frame). It doesn't touch the live overrides or fire Changed;
--                             snapshot / export never see it.
--   Tune.canEdit(isStudio, allowFlag, isCreator, isOwner?) = isStudio or (allowFlag and isCreator), and, when isOwner is
--                             given (the server's TuneRequest check, T-118), also isOwner (OwnerService:IsOwner: in
--                             Studio the first player / the SetOwner override; live, the creator). isCreator comes from
--                             shared/PlaceOwner (R-011: user- or group-owned place); pure so it can be tested. Clients
--                             still pass three arguments (their panel's visibility; the server is the gate).
--
-- Who may change values (server TuneService) and replication (server -> all, clients only applySnapshot) live outside.
-- Readers call Tune.get at use time; never cache a listed value at require time.

local Signal = require("./Signal")
local TuneList = require("./TuneList")

local Tune = {}

Tune.Changed = Signal.new() :: Signal.Signal<>

local entryOf: { [string]: TuneList.Entry } = {}
local defaults: { [string]: number } = {}
for _, entry in TuneList.Entries do
	entryOf[entry.path] = entry
	defaults[entry.path] = TuneList.defaultOf(entry.path) :: number
end

-- path -> the pair it belongs to and whether it is the low side.
local pairOf: { [string]: { pair: TuneList.Pair, isLow: boolean } } = {}
for _, pair in TuneList.Pairs do
	pairOf[pair.low] = { pair = pair, isLow = true }
	pairOf[pair.high] = { pair = pair, isLow = false }
end

local overrides: { [string]: number } = {}
-- T-108: the merged withOverrides layer (nil outside any call). Checked before `overrides` in get.
local scoped: { [string]: number }? = nil

local function current(path: string): number
	local v = overrides[path]
	if v ~= nil then
		return v
	end
	return defaults[path]
end

local function store(path: string, value: number): boolean
	local before = current(path)
	if value == defaults[path] then
		overrides[path] = nil
	else
		overrides[path] = value
	end
	return before ~= value
end

local function fmt(v: number): string
	return string.format("%.4g", v)
end

function Tune.get(path: string): number
	if scoped then
		local s = scoped[path]
		if s ~= nil then
			return s
		end
	end
	local v = overrides[path]
	if v ~= nil then
		return v
	end
	local d = defaults[path]
	if d == nil then
		error(`Tune.get: {path} is not in TuneList`, 2)
	end
	return d
end

function Tune.isListed(path: unknown): boolean
	return type(path) == "string" and entryOf[path] ~= nil
end

function Tune.default(path: string): number?
	return defaults[path]
end

-- set without firing Changed; returns (ok, stored, changed).
local function setQuiet(path: unknown, value: unknown): (boolean, number?, boolean)
	if type(path) ~= "string" or type(value) ~= "number" then
		return false, nil, false
	end
	local entry = entryOf[path]
	if not entry or value ~= value or value == math.huge or value == -math.huge then
		return false, nil, false
	end
	local v = math.clamp(value, entry.min, entry.max)
	local p = pairOf[path]
	if p then
		if p.isLow then
			v = math.min(v, current(p.pair.high))
		else
			v = math.max(v, current(p.pair.low))
		end
	end
	local changed = store(path, v)
	return true, v, changed
end

function Tune.set(path: unknown, value: unknown): (boolean, number?)
	local ok, v, changed = setQuiet(path, value)
	if changed then
		Tune.Changed:Fire()
	end
	return ok, v
end

function Tune.reset(path: string)
	if overrides[path] ~= nil then
		overrides[path] = nil
		Tune.Changed:Fire()
	end
end

function Tune.resetAll()
	if next(overrides) ~= nil then
		table.clear(overrides)
		Tune.Changed:Fire()
	end
end

function Tune.snapshot(): { [string]: number }
	return table.clone(overrides)
end

function Tune.applySnapshot(t: unknown)
	local before = table.clone(overrides)
	table.clear(overrides)
	if type(t) == "table" then
		local paths: { string } = {}
		for path in t :: { [any]: any } do
			if type(path) == "string" and entryOf[path] then
				table.insert(paths, path)
			end
		end
		table.sort(paths)
		for _ = 1, 2 do
			for _, path in paths do
				setQuiet(path, (t :: any)[path])
			end
		end
	end
	local changed = false
	for path, v in overrides do
		if before[path] ~= v then
			changed = true
		end
	end
	for path in before do
		if overrides[path] == nil then
			changed = true
		end
	end
	if changed then
		Tune.Changed:Fire()
	end
end

function Tune.exportLines(): { string }
	local paths: { string } = {}
	for path in overrides do
		table.insert(paths, path)
	end
	table.sort(paths)
	local lines: { string } = {}
	for _, path in paths do
		table.insert(
			lines,
			string.format("%s = %s -- was %s", path, fmt(overrides[path]), fmt(defaults[path]))
		)
	end
	return lines
end

function Tune.exportReport(): { string }
	local lines = Tune.exportLines()
	if #lines == 0 then
		return {}
	end
	local report = {
		`[NET] Tune export (session end): {#lines} override(s) — paste under "Feel-test notes" in coord/HUMAN.md to keep them`,
	}
	for _, line in lines do
		table.insert(report, "[NET] TUNE " .. line)
	end
	return report
end

local function scopedCurrent(layer: { [string]: number }, path: string): number
	local v = layer[path]
	if v ~= nil then
		return v
	end
	return current(path)
end

function Tune.withOverrides<A..., R...>(map: { [string]: number }, fn: (A...) -> R..., ...: A...): R...
	local outer = scoped
	local layer: { [string]: number } = if outer then table.clone(outer) else {}
	for path, value in map :: { [any]: any } do
		local entry = if type(path) == "string" then entryOf[path] else nil
		if not entry then
			error(`Tune.withOverrides: {tostring(path)} is not in TuneList`, 2)
		end
		if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
			error(`Tune.withOverrides: {path} = {tostring(value)} is not a finite number`, 2)
		end
		if value < entry.min or value > entry.max then
			error(`Tune.withOverrides: {path} = {value} is outside [{entry.min}, {entry.max}]`, 2)
		end
		layer[path] = value
	end
	for path in map do
		local p = pairOf[path]
		if p and scopedCurrent(layer, p.pair.low) > scopedCurrent(layer, p.pair.high) then
			error(`Tune.withOverrides: {p.pair.low} > {p.pair.high}`, 2)
		end
	end
	scoped = layer
	local results = table.pack(pcall(fn, ...))
	scoped = outer
	if not results[1] then
		error(results[2], 0)
	end
	return (table.unpack :: any)(results, 2, results.n)
end

function Tune.canEdit(isStudio: boolean, allowFlag: boolean, isCreator: boolean, isOwner: boolean?): boolean
	if isOwner == false then
		return false
	end
	return isStudio or (allowFlag and isCreator)
end

return Tune
