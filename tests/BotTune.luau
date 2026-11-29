--!strict
-- BotTune (T-108 part 4): the tuner's pure core. tools/bot_tune.luau is the CLI around it (files, workers, report).
-- Tools / tests only; it never edits Config (the output is a param file; adoption is an Architect / human decision).
--
-- A run file (JSON) says what to tune and how to score it:
--   { "name": "pilot", "seed": 1, "params": ["Bot.X", ...] (<= 12 BotParams), "drills": { "pinLine": 1, "pinCross": 1 }
--     (drill name -> weight > 0), "perDrill": 6 (training drills per name per generation), "heldOut": 20 (per name, the
--     report's seeds), "generations": 8, "lambda": nil (CMA-ES default), "sigma": 0.3, "fps": [30, 60, 144],
--     "phases": 2 (clock phases per fps: 0, 1/(2 fps)), "latency": true (Bot.VirtualLatency on; false = 0),
--     "missTolerance": 0, "rejectTolerance": 0 }
--
-- Who the params play for: the team a drill's score belongs to (BotTune.scoredTeam): the defence for the attack drills
-- (their score is "the attack didn't score"), the attack for outOfSystem, the receivers for receive. The other team plays
-- the Config defaults, so a candidate can only gain by playing its own side better.
--
-- A generation: CMA-ES asks lambda points in [0, 1]^n -> BotParams.fromUnit -> param sets. Every set AND the defaults
-- play the same instances (the same drill seeds, fps, clock phase; MatchSim's CRN streams), so the per-instance score
-- difference is the measurement (Paired). Each generation draws new training instances (index = (g - 1) * perDrill + k),
-- the same for every candidate in it; held-out instances use another seed (BotTune.HELD_OUT_SALT) and never train.
--
-- Fitness = the weighted mean over drill names of the mean paired gain (candidate - defaults, instances valid for both).
-- CMA-ES minimises -fitness. A disqualified candidate gets BotTune.DISQUALIFIED (worse than any real one).
-- Disqualified (BotTune.disqualify): an invariant failure (a drill errored), more rejected touches than the defaults
-- on the same instances (+ rejectTolerance; the defaults reject none in today's sim), or more reachable misses
-- (+ missTolerance). The visible-state (anti-oracle) guard is the `guard` hook of BotTune.step (Q-052).
--
-- The state is plain data: the Cmaes state (Cmaes.toData), the history, the champion (best fitness so far, with its
-- set). BotTune.toData / fromData round-trip it through JSON exactly, so a resumed run equals an uninterrupted one.

local BotParams = require("./BotParams")
local Cmaes = require("./Cmaes")
local Drills = require("./Drills")
local MatchLog = require("../src/shared/MatchLog")
local Paired = require("./Paired")

local BotTune = {}

BotTune.MAX_PARAMS = 12
BotTune.DISQUALIFIED = 1e3
BotTune.HELD_OUT_SALT = 1000003

export type RunFile = {
	name: string,
	seed: number,
	params: { string },
	drills: { [string]: number },
	perDrill: number,
	heldOut: number,
	generations: number,
	lambda: number?,
	sigma: number?,
	fps: { number },
	phases: number,
	latency: boolean,
	missTolerance: number,
	rejectTolerance: number,
}

-- One drill to play: the spec's (name, seed, index) and its conditions.
export type Instance = {
	name: string,
	seed: number,
	index: number,
	fps: number,
	gridPhase: number,
	latency: number?, -- nil = Tune's Bot.VirtualLatency (on), 0 = off
}

-- What one param set did on a list of instances.
export type Eval = {
	scores: { number | false }, -- per instance; false = void (not a sample)
	rejects: number,
	misses: number, -- missReachable
	invariant: string?, -- the first drill error, if any (the rest weren't played)
}

export type GenRecord = {
	generation: number,
	best: number, -- the best fitness this generation (paired gain vs defaults; -DISQUALIFIED if all were out)
	mean: number, -- the mean fitness of the qualified candidates
	defaults: number, -- the defaults' own weighted score on this generation's instances
	disqualified: number,
	reasons: { string },
	sigma: number,
}

export type State = {
	run: RunFile,
	es: Cmaes.State,
	history: { GenRecord },
	champion: { set: BotParams.Set, fitness: number, generation: number }?,
}

local LIBRARY: { [string]: boolean } = {}
for _, name in Drills.LIBRARY do
	LIBRARY[name] = true
end

local function wholeAtLeast(v: unknown, lo: number): boolean
	return type(v) == "number" and v % 1 == 0 and v >= lo
end

-- Validates and fills the defaults of a decoded run file. Returns (run, nil) or (nil, reason).
function BotTune.validate(t: unknown): (RunFile?, string?)
	if type(t) ~= "table" then
		return nil, "the run file is not an object"
	end
	local r = t :: { [string]: any }
	local known = {
		name = true,
		seed = true,
		params = true,
		drills = true,
		perDrill = true,
		heldOut = true,
		generations = true,
		lambda = true,
		sigma = true,
		fps = true,
		phases = true,
		latency = true,
		missTolerance = true,
		rejectTolerance = true,
	}
	for k in r do
		if not known[k] then
			return nil, `unknown key {tostring(k)}`
		end
	end
	if type(r.name) ~= "string" or not string.match(r.name, "^[%w_%-]+$") then
		return nil, "name must be letters, digits, _ or -"
	end
	if not wholeAtLeast(r.seed, 1) then
		return nil, "seed must be a whole number >= 1"
	end
	if type(r.params) ~= "table" or #r.params < 1 or #r.params > BotTune.MAX_PARAMS then
		return nil, `params must list 1..{BotTune.MAX_PARAMS} bot params`
	end
	local seen: { [string]: boolean } = {}
	for _, p in r.params do
		if not BotParams.isParam(p) then
			return nil, `{tostring(p)} is not a tunable bot param (BotParams)`
		end
		if seen[p] then
			return nil, `{p} is listed twice`
		end
		seen[p] = true
	end
	if type(r.drills) ~= "table" or next(r.drills) == nil then
		return nil, "drills must map drill names to weights"
	end
	for name, w in r.drills do
		if not LIBRARY[name] then
			return nil, `unknown drill {tostring(name)}`
		end
		if type(w) ~= "number" or not (w > 0) or w == math.huge then
			return nil, `drill {name}: the weight must be a number > 0`
		end
	end
	for _, k in { "perDrill", "heldOut", "generations" } do
		if not wholeAtLeast(r[k], 1) then
			return nil, `{k} must be a whole number >= 1`
		end
	end
	if r.lambda ~= nil and not wholeAtLeast(r.lambda, 2) then
		return nil, "lambda must be a whole number >= 2"
	end
	if r.sigma ~= nil and (type(r.sigma) ~= "number" or not (r.sigma > 0 and r.sigma <= 1)) then
		return nil, "sigma must be in (0, 1]"
	end
	local fps = r.fps or { 30, 60, 144 }
	if type(fps) ~= "table" or #fps < 1 then
		return nil, "fps must be a list of frame rates"
	end
	for _, f in fps do
		if not wholeAtLeast(f, 10) or f > 240 then
			return nil, "every fps must be a whole number in 10..240"
		end
	end
	local phases = if r.phases == nil then 2 else r.phases
	if not wholeAtLeast(phases, 1) or phases > 8 then
		return nil, "phases must be a whole number in 1..8"
	end
	if r.latency ~= nil and type(r.latency) ~= "boolean" then
		return nil, "latency must be true / false"
	end
	for _, k in { "missTolerance", "rejectTolerance" } do
		if r[k] ~= nil and not wholeAtLeast(r[k], 0) then
			return nil, `{k} must be a whole number >= 0`
		end
	end
	return {
		name = r.name,
		seed = r.seed,
		params = table.clone(r.params),
		drills = table.clone(r.drills),
		perDrill = r.perDrill,
		heldOut = r.heldOut,
		generations = r.generations,
		lambda = r.lambda,
		sigma = r.sigma,
		fps = table.clone(fps),
		phases = phases,
		latency = r.latency ~= false,
		missTolerance = r.missTolerance or 0,
		rejectTolerance = r.rejectTolerance or 0,
	},
		nil
end

-- Drill names in a fixed order (Drills.LIBRARY order), so instance lists don't depend on table iteration.
function BotTune.drillNames(run: RunFile): { string }
	local out = {}
	for _, name in Drills.LIBRARY do
		if run.drills[name] then
			table.insert(out, name)
		end
	end
	return out
end

-- The team whose score a drill measures (the candidate plays for it). Drills.build's attacking team is A.
function BotTune.scoredTeam(name: string): string
	if name == "outOfSystem" or name == "receive" then
		return "A"
	end
	assert(Drills.ATTACK_SHOTS[name], `BotTune: unknown drill {name}`)
	return "B"
end

local function conditions(run: RunFile, name: string, seed: number, index: number): Instance
	local nf = #run.fps
	local fps = run.fps[(index - 1) % nf + 1]
	local phase = (math.floor((index - 1) / nf) % run.phases) / (run.phases * fps)
	return {
		name = name,
		seed = seed,
		index = index,
		fps = fps,
		gridPhase = phase,
		latency = if run.latency then nil else 0,
	}
end

-- Generation g's training instances: perDrill per drill name, new indices each generation.
function BotTune.trainInstances(run: RunFile, generation: number): { Instance }
	local out = {}
	for _, name in BotTune.drillNames(run) do
		for k = 1, run.perDrill do
			table.insert(out, conditions(run, name, run.seed, (generation - 1) * run.perDrill + k))
		end
	end
	return out
end

-- The held-out instances (the report's): another seed, never trained on.
function BotTune.heldOutInstances(run: RunFile): { Instance }
	local out = {}
	for _, name in BotTune.drillNames(run) do
		for k = 1, run.heldOut do
			table.insert(out, conditions(run, name, run.seed + BotTune.HELD_OUT_SALT, k))
		end
	end
	return out
end

export type DrillRunner = (inst: Instance, set: BotParams.Set) -> Drills.Result

-- Plays one instance with `set` on the scored team (the other team at the defaults).
function BotTune.playDrill(inst: Instance, set: BotParams.Set): Drills.Result
	local spec = Drills.build(inst.name, inst.seed, inst.index)
	local teamParams = if next(set) == nil then nil else { [BotTune.scoredTeam(inst.name)] = set }
	return Drills.run(spec, {
		fps = inst.fps,
		gridPhase = inst.gridPhase,
		latency = inst.latency,
		teamParams = teamParams,
	})
end

-- Plays every instance with one set. An error (an invariant failure, a refused param set) stops it: `invariant`.
function BotTune.evaluate(set: BotParams.Set, instances: { Instance }, runner: DrillRunner?): Eval
	local play = runner or BotTune.playDrill
	local e: Eval = { scores = {}, rejects = 0, misses = 0, invariant = nil }
	for i, inst in instances do
		local ok, r = pcall(play, inst, set)
		if not ok then
			e.invariant =
				`{inst.name} seed {inst.seed} #{inst.index} fps {inst.fps}: {string.sub(tostring(r), 1, 300)}`
			return e
		end
		local res = r :: Drills.Result
		e.scores[i] = if res.outcome == "void" then false else res.score
		for key, n in res.stats or {} do
			if string.sub(key, 1, 7) == "reject_" then
				e.rejects += n
			elseif key == "missReachable" then
				e.misses += n
			end
		end
	end
	return e
end

-- Why a candidate is out, or nil. `base` = the defaults on the same instances.
function BotTune.disqualify(e: Eval, base: Eval, run: RunFile): string?
	if e.invariant then
		return `invariant: {e.invariant}`
	end
	if e.rejects > base.rejects + run.rejectTolerance then
		return `rejected touches {e.rejects} > defaults {base.rejects} + {run.rejectTolerance}`
	end
	if e.misses > base.misses + run.missTolerance then
		return `reachable misses {e.misses} > defaults {base.misses} + {run.missTolerance}`
	end
	return nil
end

-- Per drill name: the paired differences (candidate - defaults) on instances valid for both.
function BotTune.pairedDiffs(e: Eval, base: Eval, instances: { Instance }): { [string]: { number } }
	local out: { [string]: { number } } = {}
	for i, inst in instances do
		local a, b = e.scores[i], base.scores[i]
		if a ~= false and b ~= false and a ~= nil and b ~= nil then
			local list = out[inst.name] or {}
			out[inst.name] = list
			table.insert(list, (a :: number) - (b :: number))
		end
	end
	return out
end

-- The weighted mean over drill names of a per-name mean (names with no sample are left out of the weights).
local function weighted(run: RunFile, means: { [string]: number }): number
	local sum, wsum = 0, 0
	for _, name in BotTune.drillNames(run) do
		local m = means[name]
		if m ~= nil then
			sum += run.drills[name] * m
			wsum += run.drills[name]
		end
	end
	return if wsum > 0 then sum / wsum else 0
end

-- Fitness = the weighted mean paired gain over the defaults.
function BotTune.fitness(e: Eval, base: Eval, instances: { Instance }, run: RunFile): number
	local means: { [string]: number } = {}
	for name, diffs in BotTune.pairedDiffs(e, base, instances) do
		local s = 0
		for _, d in diffs do
			s += d
		end
		means[name] = s / #diffs
	end
	return weighted(run, means)
end

-- The weighted mean score of one eval (the defaults' line in the history).
function BotTune.score(e: Eval, instances: { Instance }, run: RunFile): number
	local sums: { [string]: { number } } = {}
	for i, inst in instances do
		local s = e.scores[i]
		if s ~= false and s ~= nil then
			local t = sums[inst.name] or { 0, 0 }
			sums[inst.name] = t
			t[1] += s :: number
			t[2] += 1
		end
	end
	local means: { [string]: number } = {}
	for name, t in sums do
		means[name] = t[1] / t[2]
	end
	return weighted(run, means)
end

function BotTune.new(run: RunFile): State
	local es = Cmaes.new({
		n = #run.params,
		mean = BotParams.toUnit(BotParams.defaults(), run.params),
		sigma = run.sigma or 0.3,
		lambda = run.lambda,
		seed = run.seed,
	})
	return { run = run, es = es, history = {}, champion = nil }
end

-- Evaluates a list of sets on one instance list; the CLI's version runs them on parallel workers. Index k of the
-- result belongs to sets[k]. Must be a pure function of its inputs (worker count can't change a run).
export type EvalMany = (sets: { BotParams.Set }, instances: { Instance }) -> { Eval }

local function serialEvalMany(runner: DrillRunner?): EvalMany
	return function(sets, instances)
		local out = table.create(#sets)
		for k, set in sets do
			out[k] = BotTune.evaluate(set, instances, runner)
		end
		return out
	end
end
BotTune.serialEvalMany = serialEvalMany

-- Worker jobs: each set's instance list cut into contiguous pieces so that about `workers` jobs exist in all
-- (at least one per set). A job = { set = k, from = i, to = j } (inclusive instance indices).
export type Job = { set: number, from: number, to: number }

function BotTune.jobs(nSets: number, nInstances: number, workers: number): { Job }
	local per = math.max(1, math.min(nInstances, math.ceil(workers / math.max(nSets, 1))))
	local out: { Job } = {}
	for k = 1, nSets do
		local base, rest = nInstances // per, nInstances % per
		local from = 1
		for c = 1, per do
			local count = base + (if c <= rest then 1 else 0)
			if count > 0 then
				table.insert(out, { set = k, from = from, to = from + count - 1 })
				from += count
			end
		end
	end
	return out
end

-- Puts job results (each an Eval over its own instance slice, indexed 1..to-from+1) back into one Eval per set.
-- Pieces after an errored piece of the same set still count their samples; the first invariant (by instance order) wins.
function BotTune.merge(nSets: number, jobs: { Job }, results: { Eval }): { Eval }
	local out = table.create(nSets)
	for k = 1, nSets do
		out[k] = { scores = {}, rejects = 0, misses = 0, invariant = nil } :: Eval
	end
	local order = table.create(#jobs)
	for i = 1, #jobs do
		order[i] = i
	end
	table.sort(order, function(a, b)
		local x, y = jobs[a], jobs[b]
		return if x.set ~= y.set then x.set < y.set else x.from < y.from
	end)
	for _, i in order do
		local job, r = jobs[i], results[i]
		local e = out[job.set]
		for j = job.from, job.to do
			local s = r.scores[j - job.from + 1]
			e.scores[j] = if s == nil then false else s
		end
		e.rejects += r.rejects
		e.misses += r.misses
		if r.invariant and not e.invariant then
			e.invariant = r.invariant
		end
	end
	return out
end

function BotTune.slice<T>(list: { T }, from: number, to: number): { T }
	return table.move(list, from, to, 1, {})
end

-- One generation: ask, evaluate (the defaults go last in the same batch), disqualify, tell, record.
-- `guard(set)` (optional) = the visible-state guard: a reason string disqualifies.
function BotTune.step(st: State, evalMany: EvalMany, guard: ((BotParams.Set) -> string?)?): GenRecord
	local run = st.run
	local g = st.es.generation + 1
	local xs = Cmaes.ask(st.es)
	local sets = table.create(#xs + 1)
	for k, x in xs do
		sets[k] = BotParams.fromUnit(x, run.params)
	end
	sets[#xs + 1] = {} -- the defaults (no layer)
	local instances = BotTune.trainInstances(run, g)
	local evals = evalMany(sets, instances)
	local base = evals[#xs + 1]
	assert(base.invariant == nil, `BotTune: the defaults failed: {base.invariant}`)
	local fit = table.create(#xs)
	local best, sum, nOk = -BotTune.DISQUALIFIED, 0, 0
	local reasons: { string } = {}
	for k = 1, #xs do
		local why = BotTune.disqualify(evals[k], base, run)
		if why == nil and guard then
			why = guard(sets[k])
		end
		if why then
			fit[k] = BotTune.DISQUALIFIED
			table.insert(reasons, `#{k}: {why}`)
		else
			local f = BotTune.fitness(evals[k], base, instances, run)
			fit[k] = -f
			nOk += 1
			sum += f
			if f > best then
				best = f
			end
			local champ = st.champion
			if champ == nil or f > champ.fitness then
				st.champion = { set = sets[k], fitness = f, generation = g }
			end
		end
	end
	Cmaes.tell(st.es, xs, fit)
	local rec: GenRecord = {
		generation = g,
		best = best,
		mean = if nOk > 0 then sum / nOk else -BotTune.DISQUALIFIED,
		defaults = BotTune.score(base, instances, run),
		disqualified = #xs - nOk,
		reasons = reasons,
		sigma = st.es.sigma,
	}
	table.insert(st.history, rec)
	return rec
end

-- Exact JSON round trip (numbers as "%.17g" strings, like Cmaes.toData).
local function enc(v: any): any
	if type(v) == "number" then
		return string.format("%.17g", v)
	elseif type(v) == "table" then
		local out = {}
		for k, x in v do
			out[k] = enc(x)
		end
		return out
	end
	return v
end
local function dec(v: any): any
	if type(v) == "string" then
		local n = tonumber(v)
		if n ~= nil and string.match(v, "^[-%d.eEinfINFnaN]+$") then
			return n
		end
		return v
	elseif type(v) == "table" then
		local out = {}
		for k, x in v do
			out[k] = dec(x)
		end
		return out
	end
	return v
end
BotTune.encodeNumbers = enc
BotTune.decodeNumbers = dec

function BotTune.toData(st: State): { [string]: any }
	return {
		run = enc(st.run),
		es = Cmaes.toData(st.es),
		history = enc(st.history),
		champion = if st.champion then enc(st.champion) else nil,
	}
end

function BotTune.fromData(t: { [string]: any }): State
	local run = dec(t.run)
	-- a run name of digits must stay a string
	run.name = t.run.name
	local champ = if t.champion then dec(t.champion) else nil
	return {
		run = run,
		es = Cmaes.fromData(t.es),
		history = dec(t.history or {}),
		champion = champ,
	}
end

-- The run hash: the run file, every generation's record and the champion (a re-run = the same hash).
function BotTune.hash(st: State): string
	local parts = { BotParams.encode(st.run.drills), table.concat(st.run.params, ",") }
	for _, h in st.history do
		table.insert(
			parts,
			string.format(
				"%d %.17g %.17g %.17g %d %.17g",
				h.generation,
				h.best,
				h.mean,
				h.defaults,
				h.disqualified,
				h.sigma
			)
		)
	end
	local champ = st.champion
	if champ then
		table.insert(
			parts,
			string.format("%s %.17g %d", BotParams.encode(champ.set), champ.fitness, champ.generation)
		)
	end
	return MatchLog.hash(table.concat(parts, "\n"))
end

-- Champion vs defaults on held-out instances: per drill name and over all, the paired summary (95 % CI).
export type HeldOut = {
	perDrill: { [string]: Paired.Summary },
	overall: number, -- the weighted mean gain
	champion: number, -- the champion's weighted score
	defaults: number,
	disqualify: string?, -- the champion's own disqualify check on the held-out instances
}

function BotTune.heldOut(run: RunFile, champ: Eval, base: Eval, instances: { Instance }): HeldOut
	local per: { [string]: Paired.Summary } = {}
	for name, diffs in BotTune.pairedDiffs(champ, base, instances) do
		per[name] = Paired.summary(diffs)
	end
	return {
		perDrill = per,
		overall = BotTune.fitness(champ, base, instances, run),
		champion = BotTune.score(champ, instances, run),
		defaults = BotTune.score(base, instances, run),
		disqualify = BotTune.disqualify(champ, base, run),
	}
end

return BotTune
