--!strict
-- T-098 spec 5: decision-level parity (sim brain = game brain). Pure.
--
-- The game (BotService, Studio only, BotDebug "parity") captures each planner decision as it happens: the exact
-- inputs (the World given to BotBrain.assign / commitDefence, the rng state before the call, the Stillpoint-ready
-- answers, the blockers, the Tune overrides) and what the brain chose. tools/decision_parity replays every record
-- through the same planner calls under Lune (the sim's runtime) and diffs the choices field by field.
--
-- Records are MatchLog JSON lines. MatchLog writes Vector3 as [x, y, z] and every key as a string, which is not
-- reversible on its own, so `plain` tags them first: a Vector3 becomes { v3 = { x, y, z } } and a number key k
-- becomes the string "#k". Numbers round-trip exactly (MatchLog's shortest exact form; Vector3 parts are float32,
-- so Vector3.new on the decoded parts gives the same vector). Functions are dropped; a table reached twice is
-- copied twice (the planner never compares tables by identity).

local MatchLog = require("./MatchLog")

local DecisionParity = {}

DecisionParity.VERSION = 1

local MAX_DEPTH = 24

local function plainValue(v: any, depth: number): any
	assert(depth < MAX_DEPTH, "DecisionParity.plain: nesting too deep")
	local kind = typeof(v)
	if kind == "Vector3" then
		return { v3 = { v.X, v.Y, v.Z } }
	elseif kind == "table" then
		local out: { [any]: any } = {}
		local n = 0
		for k in v do
			n = if type(k) == "number" then n + 1 else -math.huge
		end
		if n > 0 and n == #v then -- an array (1..n): MatchLog writes it as one, which decodes back to 1..n
			for i, item in ipairs(v) do
				out[i] = plainValue(item, depth + 1)
			end
			return out
		end
		for k, item in v do
			if typeof(item) == "function" then
				continue
			end
			local key = if type(k) == "number" then "#" .. MatchLog.encode(k) else k
			assert(type(key) == "string", "DecisionParity.plain: key type")
			out[key] = plainValue(item, depth + 1)
		end
		return out
	elseif kind == "number" or kind == "string" or kind == "boolean" or v == nil then
		return v
	elseif kind == "function" then
		return nil
	end
	error(`DecisionParity.plain: can't record a {kind}`)
end

-- A deep, JSON-safe copy of `v` (see the header). Take it at the moment of the decision: later mutations of the
-- live tables don't reach it.
function DecisionParity.plain(v: any): any
	return plainValue(v, 0)
end

local function reviveValue(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local v3 = v.v3
	if type(v3) == "table" and #v3 == 3 and next(v, (next(v))) == nil then
		return Vector3.new(v3[1], v3[2], v3[3])
	end
	local out = {}
	for k, item in v do
		local key: any = k
		if type(k) == "string" and string.sub(k, 1, 1) == "#" then
			key = tonumber(string.sub(k, 2))
			assert(key ~= nil, "DecisionParity.revive: bad number key")
		end
		out[key] = reviveValue(item)
	end
	return out
end

-- The inverse of `plain`.
function DecisionParity.revive(v: any): any
	return reviveValue(v)
end

function DecisionParity.encode(record: any): string
	return MatchLog.encode(DecisionParity.plain(record))
end

function DecisionParity.decode(line: string): any
	return DecisionParity.revive(MatchLog.decode(line))
end

export type Mismatch = { path: string, expected: any, got: any }

local function describe(v: any): string
	if typeof(v) == "Vector3" then
		return string.format("(%.9g, %.9g, %.9g)", v.X, v.Y, v.Z)
	elseif type(v) == "table" then
		return "{…}"
	end
	return tostring(v)
end

DecisionParity.describe = describe

local function sortedKeys(a: any, b: any): { any }
	local seen, keys = {}, {}
	for _, t in { a, b } do
		if type(t) == "table" then
			for k in t do
				if not seen[k] then
					seen[k] = true
					table.insert(keys, k)
				end
			end
		end
	end
	table.sort(keys, function(x, y)
		return tostring(x) < tostring(y)
	end)
	return keys
end

local function diffInto(
	expected: any,
	got: any,
	path: string,
	out: { Mismatch },
	skip: { [string]: boolean }?
)
	local te, tg = typeof(expected), typeof(got)
	if te == "table" and tg == "table" then
		for _, k in sortedKeys(expected, got) do
			if skip and skip[tostring(k)] then
				continue
			end
			diffInto(expected[k], got[k], path .. "." .. tostring(k), out, skip)
		end
	elseif te == "number" and tg == "number" then
		-- exact, but NaN == NaN here (a NaN on both sides is the same decision)
		if expected ~= got and not (expected ~= expected and got ~= got) then
			table.insert(out, { path = path, expected = expected, got = got })
		end
	elseif expected ~= got then
		table.insert(out, { path = path, expected = expected, got = got })
	end
end

-- Every leaf where `got` differs from `expected` (exact; Vector3 by value). `skip`: key names ignored at any depth.
function DecisionParity.diff(expected: any, got: any, skip: { [string]: boolean }?): { Mismatch }
	local out: { Mismatch } = {}
	diffInto(expected, got, "", out, skip)
	return out
end

-- The largest |expected - got| over the numeric / Vector3 mismatches (0 if none are numeric).
function DecisionParity.maxAbs(mismatches: { Mismatch }): number
	local m = 0
	for _, x in mismatches do
		if type(x.expected) == "number" and type(x.got) == "number" then
			m = math.max(m, math.abs(x.expected - x.got))
		elseif typeof(x.expected) == "Vector3" and typeof(x.got) == "Vector3" then
			m = math.max(m, (x.expected - x.got).Magnitude)
		end
	end
	return m
end

-- The capture side (BotService in Studio; the spec on the sim's adapters). A record is opened when the driver asks
-- for the planner's world (its inputs are copied then: nothing changes them before the planner call) and closed
-- when the driver reports the choice.
export type Recorder = { on: boolean, max: number, records: { any }, open: any? }

function DecisionParity.newRecorder(max: number): Recorder
	return { on = false, max = max, records = {}, open = nil }
end

-- Open a record for `team`'s next planner call (`decision` "assign" | "commit") on world `w`: the world as the
-- planner gets it (rng = its state before the call), the Tune overrides, and `extra` (e.g. assign's `prev`,
-- commitDefence's `blocking`), all copied now.
function DecisionParity.begin(
	r: Recorder,
	decision: string,
	team: string,
	w: any,
	tune: { [string]: number },
	extra: { [string]: any }
)
	r.open = nil
	if not r.on or #r.records >= r.max then
		return
	end
	local copy = table.clone(w)
	copy.rng = nil
	copy.jumpSetTally = nil -- R-165: a recording-only tally (keyed by trajectories), not a planner input
	local rec: { [string]: any } = {
		version = DecisionParity.VERSION,
		decision = decision,
		team = team,
		rng0 = w.rng.state,
		world = DecisionParity.plain(copy),
		tune = table.clone(tune),
		ready = {},
	}
	for k, v in extra do
		rec[k] = DecisionParity.plain(v)
	end
	r.open = rec
end

-- assign's Stillpoint-ready callback answered `ok` for body `id`.
function DecisionParity.ready(r: Recorder, id: number, ok: boolean)
	local rec = r.open
	if rec and rec.decision == "assign" then
		rec.ready[id] = ok
	end
end

-- assign returned `tasks` (rng state now `rngState`): close the record.
function DecisionParity.planned(r: Recorder, team: string, tasks: any, rngState: number)
	local rec = r.open
	if rec and rec.decision == "assign" and rec.team == team then
		rec.tasks = DecisionParity.plain(tasks)
		rec.rng1 = rngState
		table.insert(r.records, rec)
		r.open = nil
	end
end

-- commitDefence read `hitter` with lane odds `odds`: close the record; the applied tasks follow (assigned).
-- `blocking` (optional): the block views commitDefence was given, taken at the read (A-146: with Bot.ThreatRead the
-- take-off re-plan moves or assigns block tasks after `begin`, so a view built there is stale); replaces begin's.
function DecisionParity.read(
	r: Recorder,
	team: string,
	hitter: any,
	odds: any,
	rngState: number,
	blocking: any?
)
	local rec = r.open
	if rec and rec.decision == "commit" and rec.team == team then
		if blocking ~= nil then
			rec.blocking = DecisionParity.plain(blocking)
		end
		rec.hitter = DecisionParity.plain(hitter)
		rec.odds = DecisionParity.plain(odds)
		rec.applied = {}
		rec.rng1 = rngState
		table.insert(r.records, rec)
	end
end

-- The commit's task for body `id` was applied.
function DecisionParity.assigned(r: Recorder, id: number, task: any)
	local rec = r.open
	if rec and rec.decision == "commit" and rec.applied then
		rec.applied[id] = DecisionParity.plain(task)
	end
end

-- Every closed record, one line each.
function DecisionParity.dump(r: Recorder): string
	local lines = table.create(#r.records)
	for _, rec in r.records do
		table.insert(lines, DecisionParity.encode(rec))
	end
	return table.concat(lines, "\n")
end

return DecisionParity
