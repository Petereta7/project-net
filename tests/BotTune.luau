--!strict
-- BotTune (T-108 part 4): the tuner's pure core. tools/bot_tune.luau is the CLI around it (files, workers, report).
-- Tools / tests only; it never edits Config (the output is a param file; adoption is an Architect / human decision).
--
-- A run file (JSON) says what to tune and how to score it:
--   { "name": "pilot", "seed": 1, "params": ["Bot.X", ...] (<= 12 BotParams), "drills": { "pinLine": 1, "pinCross": 1 }
--     (drill name -> weight > 0), "perDrill": 6 (training drills per name per generation), "heldOut": 20 (per name, the
--     report's seeds), "generations": 8, "lambda": nil (CMA-ES default), "sigma": 0.3, "fps": [30, 60, 144],
--     "phases": 2 (clock phases per fps: 0, 1/(2 fps)), "latency": true (Bot.VirtualLatency on; false = 0),
--     "missAlpha": 0.05, "rejectTolerance": 0,
--     "fullMatch": nil | { "every": K, "matches": M, "rallies": R, "heldOut": H },   (part 4b)
--     "league": nil | { "sample": S, "matches": L },   (part 5; needs fullMatch)
--     "validate": 2 x perDrill (validation instances per drill name), "validateEvery": 2,   (R-102)
--     "unguarded": [] (A-087: attack drills used without a realism guard; tools/bot_tune refuses tip / *Cell / a
--     too-rare class unless listed here, and a guarded drill without a fresh "pass" in tests/DrillRealism's cache) }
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
--
-- R-102, the champion is chosen on a fixed validation set, not on training scores: each generation's training batch is
-- fresh, so the max training fitness over every candidate of every generation is the luckiest batch (on a null runner
-- the max of 56 noisy scores is ~+0.36 with no real gain). Each generation adds its best qualified training candidate
-- AND the CMA-ES mean (after tell) to a pool. Every `validateEvery` generations and after the run's last one, the pool's
-- sets not validated before play the validation instances (`validate` per drill name, seed + BotTune.VALIDATION_SALT,
-- disjoint from training and held-out; the same instances every time), paired with the defaults' validation eval
-- (played once, kept in the state). The same disqualify rules (+ the guard) apply there. Champion = the best validation
-- fitness of a qualified, not banned validated set (a tie keeps the earlier one); its training fitness rides along.
-- Disqualified (BotTune.disqualify): an invariant failure (a drill errored), more rejected touches than the defaults
-- on the same instances (+ rejectTolerance; the defaults reject none in today's sim), or more reachable misses on
-- evidence (R-103: BotTune.missesWorse, a one-sided exact sign test on the paired counts at run.missAlpha; a fixed
-- tolerance banned an equally good champion ~40 % of the time, because misses are noisy counts). The visible-state (anti-oracle) guard is the `guard` hook of BotTune.step (Q-052).
--
-- Full-match check (part 4b, run file `fullMatch`): after every K-th generation the champion (if it changed since the
-- last check) plays M paired full 6v6 matches of R rallies (MatchSim.rally from 0-0, CRN, Stillpoint off) against the
-- defaults: match k puts the champion on team A for odd k, B for even k (the other team at the defaults), and the
-- defaults-vs-defaults match on the same seed / fps / clock phase / latency is its pair. The check is a gate, not a
-- fitness term: a champion that fails BotTune.disqualify on the matches (invariant, more rejects, more reachable misses
-- than the paired default matches) is banned and the champion goes back to the last one that passed a check (nil if
-- none did). Each check's record (point-share gain with a 95 % CI, the candidate team's side-out / kill / dig vs the
-- defaults' on the same team) is part of the state and the hash. Held-out matches (H, another seed) are report-only.
--
-- League (part 5, run file `league`): an archive of past champions (.cache/tune/league/<run>.json, one per finished run
-- whose champion passed its full-match check; tools/bot_tune writes and reads it). A new run takes a snapshot of the
-- archive into its state (BotTune.new), so a resume or a re-run meets the same league whatever was archived since. A
-- champion that passed the vs-defaults check then plays L matches against each league opponent: the current champion
-- (st.passed, the last one that passed a check) and S past champions sampled from the snapshot (seeded by run seed and
-- check number, without replacement; a set equal to the candidate's is skipped). Each league match has a pair: the
-- defaults against the same opponent on the same seed / fps / clock phase / latency / team. Per opponent the record has
-- the candidate's and the defaults' win rate (a match won = more than half its rallies, a tie = 1/2) and point share,
-- and the paired point-share gain. The league is a gate too: BotTune.disqualify on all league matches, and a pooled
-- paired gain whose 95 % CI lies entirely below 0 (n >= 2: the candidate does worse than the defaults against past
-- champions, on evidence; a trick that only beats the defaults) bans the champion like a failed check.
--
-- The state is plain data: the Cmaes state (Cmaes.toData), the history, the champion (best fitness so far, with its
-- set). BotTune.toData / fromData round-trip it through JSON exactly, so a resumed run equals an uninterrupted one.

local BotParams = require("./BotParams")
local MatchSim = require("./MatchSim")
local Cmaes = require("./Cmaes")
local Drills = require("./Drills")
local MatchLog = require("../src/shared/MatchLog")
local Paired = require("./Paired")
local Tune = require("../src/shared/Tune")

local BotTune = {}

BotTune.MAX_PARAMS = 12
BotTune.DISQUALIFIED = 1e3
BotTune.HELD_OUT_SALT = 1000003
BotTune.VALIDATION_SALT = 2000003 -- R-102: validation instances' seed offset (held-out = HELD_OUT_SALT, matches = MATCH_SALT)
BotTune.MATCH_SALT = 2000029 -- full-match instances' seed offset (held-out matches add HELD_OUT_SALT too)
BotTune.LEAGUE_SALT = 3000017 -- part 5: league matches' seed offset (held-out league matches add HELD_OUT_SALT too)
BotTune.LEAGUE_MAX_SAMPLE = 16
BotTune.LEAGUE_PREFIX = "league: "
BotTune.MATCH_STREAM = 5000 -- MatchSim.streamSeed key of a full match's sim seed (drills use 1000 + name)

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
	missAlpha: number, -- R-103: the misses sign test's level, in (0, 0.5] (default 0.05)
	rejectTolerance: number,
	fullMatch: FullMatch?,
	validate: number, -- R-102: validation instances per drill name (default 2 x perDrill)
	validateEvery: number, -- R-102: validate the pool every this many generations (default 2) and after the last one
	unguarded: { string }, -- A-087: the attack drills used without a realism guard (tip, *Cell, a too-rare class)
	league: League?, -- part 5
}

export type FullMatch = { every: number, matches: number, rallies: number, heldOut: number }

-- Part 5: sample = past champions drawn per check (besides the current one), matches = matches per opponent.
export type League = { sample: number, matches: number }

-- Part 5: one archived champion (id = the run name that produced it).
export type LeagueEntry = { id: string, set: BotParams.Set }

-- Part 5: the candidate vs one league opponent (and the defaults vs the same opponent on the same matches).
export type LeagueRecord = {
	id: string, -- "current (<generation>)" for st.passed, else the archive id
	n: number, -- paired matches
	winRate: number, -- % of matches the candidate's team won (a tie = 1/2)
	baseWinRate: number, -- the defaults' on the same matches
	candidate: Rates,
	defaults: Rates,
	gain: Paired.Summary, -- paired point-share gain (candidate - defaults) per match
}

-- One drill to play: the spec's (name, seed, index) and its conditions.
export type Instance = {
	name: string,
	seed: number,
	index: number,
	fps: number,
	gridPhase: number,
	latency: number?, -- nil = Tune's Bot.VirtualLatency (on), 0 = off
	team: string?, -- full matches (name "match"): the team the set plays for
	rallies: number?, -- full matches: rallies played
	opponent: BotParams.Set?, -- part 5, league matches: the other team's set (nil = the defaults)
	opponentId: string?, -- part 5: the opponent's league id (report / grouping)
}

-- One team's counts in a full match (BotTune.teamCounts).
export type Counts = {
	rallies: number,
	points: number, -- rallies the team won
	receiving: number, -- rallies the other team served
	sideOuts: number, -- of those, won
	attacks: number, -- the team's (non-serve) spikes
	kills: number, -- won off the spike, not dug, the attacker didn't touch again
	oppAttacks: number, -- the other team's spikes
	digs: number, -- of those, the team's Receive / Dive before the attacker touched again (not the rally's last touch)
}

-- What one param set did on a list of instances.
export type Eval = {
	scores: { number | false }, -- per instance; false = void (not a sample)
	rejects: number,
	misses: number, -- missReachable
	invariant: string?, -- the first drill error, if any (the rest weren't played)
	counts: { [number]: Counts }?, -- full matches: the set's team's counts per instance
}

-- Q-052: the visible-state guard: (set) -> (reason?, vacuous?). A reason disqualifies; vacuous = the check's
-- precondition didn't hold for this set (counted and reported, not disqualifying; Q-054).
export type Guard = (BotParams.Set) -> (string?, boolean?)

export type GenRecord = {
	generation: number,
	best: number, -- the best fitness this generation (paired gain vs defaults; -DISQUALIFIED if all were out)
	mean: number, -- the mean fitness of the qualified candidates
	defaults: number, -- the defaults' own weighted score on this generation's instances
	disqualified: number,
	reasons: { string },
	sigma: number,
	validated: number?, -- R-102: sets validated after this generation (0 = no validation ran)
	championValidation: number?, -- R-102: the champion's validation fitness after it (-DISQUALIFIED = no champion)
	guarded: number?, -- Q-052: guard calls this generation (candidates + validation members); nil = no guard was passed
	guardFailed: number?, -- Q-052: how many of them the guard disqualified
	guardVacuous: number?, -- Q-054: how many had a precondition that didn't hold (not disqualified)
}

-- fitness = the validation fitness (R-102); trainFitness = its training fitness in its generation; gains = per drill
-- name, the validation / training mean paired gains (the report's columns).
export type Champion = {
	set: BotParams.Set,
	fitness: number,
	generation: number,
	trainFitness: number?,
	gains: { [string]: number }?,
	trainGains: { [string]: number }?,
	guardVacuous: boolean?, -- A-089: the visible-state guard's preconditions failed in every scene (not adoptable)
}

-- R-102: a pool member waiting for validation. kind "best" = the generation's best qualified training candidate,
-- "mean" = the CMA-ES mean after the generation's tell (its trainFitness = nil: it wasn't played in training).
export type PoolEntry = {
	set: BotParams.Set,
	generation: number,
	kind: string,
	trainFitness: number?,
	trainGains: { [string]: number }?,
}

-- R-102: one validated set. fitness = -DISQUALIFIED when disqualified (reason in `disqualify`).
export type Validated = {
	set: BotParams.Set,
	generation: number,
	kind: string,
	trainFitness: number?,
	trainGains: { [string]: number }?,
	fitness: number,
	gains: { [string]: number },
	disqualify: string?,
	at: number, -- the generation after which it was validated
	guardVacuous: boolean?, -- A-089: the guard ran and its preconditions failed in every scene
}

-- Rates (%) over a list of instances' Counts (BotTune.rates).
export type Rates = { pointShare: number, sideOut: number, kill: number, dig: number, n: number }

-- One full-match check (part 4b).
export type CheckRecord = {
	generation: number, -- the generation it ran after
	champion: Champion, -- the set checked
	gain: Paired.Summary, -- paired point-share gain (candidate's team - same team at the defaults), per match
	candidate: Rates,
	defaults: Rates,
	rejects: { number }, -- { candidate, defaults }
	misses: { number },
	disqualify: string?, -- nil = passed
	league: { LeagueRecord }?, -- part 5: per opponent (nil = no league ran: no league in the run, or the check failed first)
	leagueGain: Paired.Summary?, -- part 5: the pooled paired point-share gain over every league match
}

export type State = {
	run: RunFile,
	es: Cmaes.State,
	history: { GenRecord },
	champion: Champion?,
	checks: { CheckRecord },
	passed: Champion?, -- the last champion that passed a full-match check
	pool: { PoolEntry }, -- R-102: waiting for validation
	validated: { Validated }, -- R-102: every validated set, in order
	valBase: Eval?, -- R-102: the defaults on the validation instances (played once)
	league: { LeagueEntry }, -- part 5: the archive snapshot taken at the run's start (sorted by id)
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
		missAlpha = true,
		rejectTolerance = true,
		fullMatch = true,
		validate = true,
		validateEvery = true,
		unguarded = true,
		league = true,
	}
	for k in r do
		if k == "missTolerance" then
			return nil, "missTolerance was replaced by missAlpha (R-103: misses are judged by a sign test)"
		end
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
	local unguarded: { string } = {}
	if r.unguarded ~= nil then
		if type(r.unguarded) ~= "table" then
			return nil, "unguarded must be a list of drill names"
		end
		for _, name in r.unguarded do
			if type(name) ~= "string" or not r.drills[name] then
				return nil, `unguarded: {tostring(name)} is not one of the run's drills`
			end
			if not Drills.ATTACK_SHOTS[name] then
				return nil, `unguarded: {name} is not an attack drill (no realism guard applies)`
			end
			if table.find(unguarded, name) then
				return nil, `unguarded: {name} is listed twice`
			end
			table.insert(unguarded, name)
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
	if r.rejectTolerance ~= nil and not wholeAtLeast(r.rejectTolerance, 0) then
		return nil, "rejectTolerance must be a whole number >= 0"
	end
	if
		r.missAlpha ~= nil and (type(r.missAlpha) ~= "number" or not (r.missAlpha > 0 and r.missAlpha <= 0.5))
	then
		return nil, "missAlpha must be in (0, 0.5]"
	end
	for _, k in { "validate", "validateEvery" } do
		if r[k] ~= nil and not wholeAtLeast(r[k], 1) then
			return nil, `{k} must be a whole number >= 1`
		end
	end
	local full: FullMatch? = nil
	if r.fullMatch ~= nil then
		local f = r.fullMatch
		if type(f) ~= "table" then
			return nil, "fullMatch must be an object"
		end
		for k in f do
			if k ~= "every" and k ~= "matches" and k ~= "rallies" and k ~= "heldOut" then
				return nil, `fullMatch: unknown key {tostring(k)}`
			end
		end
		for _, k in { "every", "matches", "rallies" } do
			if not wholeAtLeast(f[k], 1) then
				return nil, `fullMatch.{k} must be a whole number >= 1`
			end
		end
		if f.heldOut ~= nil and not wholeAtLeast(f.heldOut, 0) then
			return nil, "fullMatch.heldOut must be a whole number >= 0"
		end
		if f.rallies > 200 then
			return nil, "fullMatch.rallies must be <= 200"
		end
		full = { every = f.every, matches = f.matches, rallies = f.rallies, heldOut = f.heldOut or f.matches }
	end
	local league: League? = nil
	if r.league ~= nil then
		local l = r.league
		if type(l) ~= "table" then
			return nil, "league must be an object"
		end
		if full == nil then
			return nil, "league needs fullMatch (the league plays at the full-match checks)"
		end
		for k in l do
			if k ~= "sample" and k ~= "matches" then
				return nil, `league: unknown key {tostring(k)}`
			end
		end
		local sample = if l.sample == nil then 3 else l.sample
		if not wholeAtLeast(sample, 0) or sample > BotTune.LEAGUE_MAX_SAMPLE then
			return nil, `league.sample must be a whole number in 0..{BotTune.LEAGUE_MAX_SAMPLE}`
		end
		if l.matches ~= nil and not wholeAtLeast(l.matches, 1) then
			return nil, "league.matches must be a whole number >= 1"
		end
		league = { sample = sample, matches = l.matches or (full :: FullMatch).matches }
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
		missAlpha = r.missAlpha or 0.05,
		rejectTolerance = r.rejectTolerance or 0,
		fullMatch = full,
		validate = r.validate or 2 * r.perDrill,
		validateEvery = r.validateEvery or 2,
		unguarded = unguarded,
		league = league,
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

-- R-102: the validation instances: `validate` per drill name on their own seed, the same list every validation.
function BotTune.validationInstances(run: RunFile): { Instance }
	local out = {}
	for _, name in BotTune.drillNames(run) do
		for k = 1, run.validate do
			table.insert(out, conditions(run, name, run.seed + BotTune.VALIDATION_SALT, k))
		end
	end
	return out
end

-- Full-match check c's instances (c = 1, 2, ...): `matches` per check, new indices each check; the champion's team
-- alternates A / B by index. heldOut = the report's matches (another seed, never a gate).
function BotTune.matchInstances(run: RunFile, check: number, heldOut: boolean?): { Instance }
	local f = run.fullMatch
	assert(f, "BotTune.matchInstances: the run has no fullMatch")
	local count = if heldOut then f.heldOut else f.matches
	local seed = run.seed + BotTune.MATCH_SALT + (if heldOut then BotTune.HELD_OUT_SALT else 0)
	local out = {}
	for k = 1, count do
		local index = (check - 1) * count + k
		local inst = conditions(run, "match", seed, index)
		inst.team = if index % 2 == 1 then "A" else "B"
		inst.rallies = f.rallies
		table.insert(out, inst)
	end
	return out
end

local function zeroCounts(): Counts
	return {
		rallies = 0,
		points = 0,
		receiving = 0,
		sideOuts = 0,
		attacks = 0,
		kills = 0,
		oppAttacks = 0,
		digs = 0,
	}
end

-- One team's counts from a decoded MatchLog event list (rally / accepted touch / point events), with
-- MatchRecord.summarise's kill and dig rules split by team: a dig = the defence's Receive / Dive after the spike,
-- before the attacker's team touches again, and not the rally's last touch; a kill = the attacker's team won, nobody
-- dug and the attacker's team didn't touch again.
function BotTune.teamCounts(events: { any }, team: string): Counts
	local c = zeroCounts()
	local serving: string? = nil
	local touches: { any } = {}
	for _, e in events do
		if e.ev == "rally" then
			serving = e.serving
			touches = {}
		elseif e.ev == "touch" and serving and e.accepted then
			table.insert(touches, e)
		elseif e.ev == "point" and serving then
			local winner = e.team
			c.rallies += 1
			if winner == team then
				c.points += 1
			end
			if serving ~= team then
				c.receiving += 1
				if winner == team then
					c.sideOuts += 1
				end
			end
			for i, t in touches do
				if t.kind == "Spike" and not t.serve then
					local attacker = t.team
					local n = #touches - i
					local again, dug = false, false
					for k = 1, n do
						local a = touches[i + k]
						if a.team == attacker then
							again = true
						elseif
							not again
							and not dug
							and (a.kind == "Receive" or a.kind == "Dive")
							and k < n
						then
							dug = true
						end
					end
					if attacker == team then
						c.attacks += 1
						if not again and not dug and winner == team then
							c.kills += 1
						end
					else
						c.oppAttacks += 1
						if dug then
							c.digs += 1
						end
					end
				end
			end
			serving = nil
		end
	end
	return c
end

-- MatchSim's teamParams for a full match: `set` on `team`, `opponent` (part 5's league) on the other team; an empty
-- set = no layer (the defaults' code path), so a defaults-vs-defaults match stays bit-identical to before.
function BotTune.matchTeamParams(
	team: string,
	set: BotParams.Set,
	opponent: BotParams.Set?
): { [string]: BotParams.Set }?
	local out: { [string]: BotParams.Set } = {}
	if next(set) ~= nil then
		out[team] = set
	end
	if opponent and next(opponent) ~= nil then
		out[if team == "A" then "B" else "A"] = opponent
	end
	return if next(out) == nil then nil else out
end

-- Plays one full match: `inst.rallies` rallies from 0-0 (CRN, recording, Stillpoint off), `set` on `inst.team`.
-- score = the team's point share; stats = the sim's (rejects / reachable misses for the disqualify rule). The third
-- result is the decoded event list (rows).
function BotTune.playMatch(inst: Instance, set: BotParams.Set): (Drills.Result, Counts, { any })
	local team = inst.team
	assert(team == "A" or team == "B", "BotTune.playMatch: the instance has no team")
	local sim = MatchSim.new({
		fps = inst.fps,
		teamSize = 6,
		seed = MatchSim.streamSeed(inst.seed, inst.index, BotTune.MATCH_STREAM),
		record = true,
		crn = true,
		latency = inst.latency,
		gridPhase = inst.gridPhase,
		stillpointChance = 0,
		teamParams = BotTune.matchTeamParams(team, set, inst.opponent),
	})
	for _ = 1, inst.rallies or 1 do
		MatchSim.rally(sim)
	end
	local lines = sim.events :: { string }
	local events = table.create(#lines)
	for i, line in lines do
		events[i] = MatchLog.decode(line)
	end
	local c = BotTune.teamCounts(events, team)
	local result = {
		outcome = "kill", -- not used for matches (Drills.Result's field); the score is what counts
		score = c.points / math.max(c.rallies, 1),
		stats = sim.stats,
	} :: any
	return result :: Drills.Result, c, events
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

-- Plays every instance with one set: drills, or full matches for instances named "match" (their counts go in
-- e.counts). An error (an invariant failure, a refused param set) stops it: `invariant`.
function BotTune.evaluate(set: BotParams.Set, instances: { Instance }, runner: DrillRunner?): Eval
	local play = runner or BotTune.playDrill
	local e: Eval = { scores = {}, rejects = 0, misses = 0, invariant = nil }
	for i, inst in instances do
		local ok, r, counts
		if inst.name == "match" and runner == nil then
			ok, r, counts = pcall(BotTune.playMatch, inst, set)
		else
			ok, r = pcall(play, inst, set)
		end
		if ok and counts then
			local all = e.counts or {}
			e.counts = all
			all[i] = counts
		end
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

-- R-103: the one-sided exact sign-test p-value for "the candidate misses more": with c candidate misses and d default
-- misses on the same instances (n = c + d), P(Binom(n, 1/2) >= c). The terms are summed in logs, so a long match
-- (n in the thousands) doesn't underflow 2^-n. c = 0 -> 1.
function BotTune.missesP(c: number, d: number): number
	local n = c + d
	if c <= 0 then
		return 1
	end
	local half = n * math.log(0.5)
	-- log C(n, c)
	local logC = 0
	for i = 1, c do
		logC += math.log(n - c + i) - math.log(i)
	end
	local p = 0
	for k = c, n do
		p += math.exp(logC + half)
		if k < n then
			logC += math.log(n - k) - math.log(k + 1)
		end
	end
	return math.min(p, 1)
end

-- R-103: ban on evidence only. True when P(Binom(c + d, 1/2) >= c) < alpha.
function BotTune.missesWorse(c: number, d: number, alpha: number): boolean
	return BotTune.missesP(c, d) < alpha
end

-- Why a candidate is out, or nil. `base` = the defaults on the same instances.
function BotTune.disqualify(e: Eval, base: Eval, run: RunFile): string?
	if e.invariant then
		return `invariant: {e.invariant}`
	end
	if e.rejects > base.rejects + run.rejectTolerance then
		return `rejected touches {e.rejects} > defaults {base.rejects} + {run.rejectTolerance}`
	end
	if BotTune.missesWorse(e.misses, base.misses, run.missAlpha) then
		return string.format(
			"reachable misses %d vs defaults %d (sign test p %.4f < %g)",
			e.misses,
			base.misses,
			BotTune.missesP(e.misses, base.misses),
			run.missAlpha
		)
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

-- Per drill name: the mean paired gain over the defaults (names with no instance valid for both are absent).
function BotTune.gains(e: Eval, base: Eval, instances: { Instance }): { [string]: number }
	local means: { [string]: number } = {}
	for name, diffs in BotTune.pairedDiffs(e, base, instances) do
		local s = 0
		for _, d in diffs do
			s += d
		end
		means[name] = s / #diffs
	end
	return means
end

-- Fitness = the weighted mean paired gain over the defaults.
function BotTune.fitness(e: Eval, base: Eval, instances: { Instance }, run: RunFile): number
	return weighted(run, BotTune.gains(e, base, instances))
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

function BotTune.new(run: RunFile, league: { LeagueEntry }?): State
	local es = Cmaes.new({
		n = #run.params,
		mean = BotParams.toUnit(BotParams.defaults(), run.params),
		sigma = run.sigma or 0.3,
		lambda = run.lambda,
		seed = run.seed,
	})
	return {
		run = run,
		es = es,
		history = {},
		champion = nil,
		checks = {},
		passed = nil,
		pool = {},
		validated = {},
		valBase = nil,
		league = if run.league then BotTune.leagueSnapshot(league or {}, run.name) else {},
	}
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
			local c = r.counts and r.counts[j - job.from + 1]
			if c then
				local all = e.counts or {}
				e.counts = all
				all[j] = c
			end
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

-- Summed rates (%) over every instance's counts in `e` (instances without counts are skipped).
function BotTune.rates(e: Eval): Rates
	local t: { [string]: number } = zeroCounts() :: any
	local n = 0
	for _, c in (e.counts or {}) :: { [number]: Counts } do
		n += 1
		for k, v in c :: any do
			t[k] += v
		end
	end
	local function pct(a: number, b: number): number
		return 100 * a / math.max(b, 1)
	end
	return {
		pointShare = pct(t.points, t.rallies),
		sideOut = pct(t.sideOuts, t.receiving),
		kill = pct(t.kills, t.attacks),
		dig = pct(t.digs, t.oppAttacks),
		n = n,
	}
end

-- The paired full-match comparison of a candidate's eval vs the defaults' on the same matches.
function BotTune.matchCompare(
	run: RunFile,
	generation: number,
	champion: Champion,
	champ: Eval,
	base: Eval,
	instances: { Instance }
): CheckRecord
	local diffs = BotTune.pairedDiffs(champ, base, instances).match or {}
	return {
		generation = generation,
		champion = champion,
		gain = if #diffs > 0
			then Paired.summary(diffs)
			else { n = 0, mean = 0, sd = 0, se = 0, lo = 0, hi = 0 },
		candidate = BotTune.rates(champ),
		defaults = BotTune.rates(base),
		rejects = { champ.rejects, base.rejects },
		misses = { champ.misses, base.misses },
		disqualify = BotTune.disqualify(champ, base, run),
	}
end

local function sameChampion(a: Champion?, b: Champion?): boolean
	return a ~= nil
		and b ~= nil
		and a.generation == b.generation
		and a.fitness == b.fitness
		and BotParams.encode(a.set) == BotParams.encode(b.set)
end

-- Q-052 / A-087 item 3: the visible-state (anti-oracle) guard for BotTune.step: runs `check` (bot_tune passes
-- VisibleStateGuard.checkInvariance, the R-075 row) with the candidate's params layered over Config; an invariance
-- failure disqualifies with GUARD_PREFIX + its message; `vacuous` (A-089: a precondition failed in every scene) only marks
-- the set vacuous (counted; a vacuous champion is not a candidate for adoption).
BotTune.GUARD_PREFIX = "visible-state guard: "
function BotTune.visibleGuard(check: () -> (string?, { string }?, boolean?)): Guard
	return function(set: BotParams.Set): (string?, boolean?)
		local why, _, vacuous = Tune.withOverrides(set, check)
		return if why then BotTune.GUARD_PREFIX .. why else nil, vacuous == true
	end
end

-- The report's guard line from the state: PASS (n checks) when every generation ran the guard and none failed; FAIL with
-- the first failure (#k in generation g, or a validation member) otherwise; NOT RUN when no generation had it (a state
-- from before Q-052, or no generations), "PARTIAL" when only some did (a resumed old state).
function BotTune.guardLine(st: State): string
	local n, failed, ran, missing, vacuous = 0, 0, 0, 0, 0
	local first: string? = nil
	for _, h in st.history do
		if h.guarded == nil then
			missing += 1
		else
			ran += 1
			n += h.guarded
			failed += h.guardFailed or 0
			vacuous += h.guardVacuous or 0
			if first == nil then
				for _, r in h.reasons do
					local k, why = string.match(r, "^(#%d+): (.*)$")
					if k and why and string.sub(why, 1, #BotTune.GUARD_PREFIX) == BotTune.GUARD_PREFIX then
						first = `gen {h.generation} {k}: {string.sub(why, #BotTune.GUARD_PREFIX + 1)}`
						break
					end
				end
			end
		end
	end
	if first == nil then
		for _, v in st.validated do
			local why = v.disqualify
			if why and string.sub(why, 1, #BotTune.GUARD_PREFIX) == BotTune.GUARD_PREFIX then
				first = `validation (gen {v.at}, {v.kind} of gen {v.generation}): {string.sub(
					why,
					#BotTune.GUARD_PREFIX + 1
				)}`
				break
			end
		end
	end
	local head = "visible-state (anti-oracle) guard: "
	if ran == 0 then
		return head .. "NOT RUN (no generation ran it; a state from before Q-052)"
	end
	local scope = if missing > 0
		then ` in {ran} of {ran + missing} generations (PARTIAL: {missing} ran before Q-052)`
		else ""
	local vac = if vacuous > 0
		then `; {vacuous} vacuous: a precondition failed in every guard scene, compares still ran`
		else ""
	if failed == 0 then
		return head .. `PASS ({n} candidates{scope}{vac})`
	end
	return head .. `FAIL ({failed} of {n} candidates{scope}{vac}; first {first or "?"})`
end

-- A set that failed a full-match check can't be champion again.
function BotTune.banned(st: State, set: BotParams.Set): boolean
	local key = BotParams.encode(set)
	for _, c in st.checks do
		if c.disqualify and BotParams.encode(c.champion.set) == key then
			return true
		end
	end
	return false
end

-- League (part 5) -------------------------------------------------------------------------------------------------

-- An archive file's entry (tools/bot_tune writes { id, params, ... }), validated: id = letters, digits, _ or -;
-- params = a valid BotParams set (ranges, pairs). Returns (entry, nil) or (nil, reason).
function BotTune.leagueEntry(t: unknown): (LeagueEntry?, string?)
	if type(t) ~= "table" then
		return nil, "not an object"
	end
	local r = t :: { [string]: any }
	if type(r.id) ~= "string" or not string.match(r.id, "^[%w_%-]+$") then
		return nil, "id must be letters, digits, _ or -"
	end
	local ok, why = BotParams.validate(r.params)
	if not ok then
		return nil, `params: {why}`
	end
	return { id = r.id, set = table.clone(r.params) }, nil
end

-- The run's league snapshot: the archive sorted by id, without the run's own entry (a re-run of the same name), each
-- id once (a duplicate is an error: the archive is one file per id).
function BotTune.leagueSnapshot(entries: { LeagueEntry }, runName: string): { LeagueEntry }
	local out: { LeagueEntry } = {}
	local seen: { [string]: boolean } = {}
	for _, e in entries do
		assert(not seen[e.id], `BotTune: league id {e.id} is listed twice`)
		seen[e.id] = true
		if e.id ~= runName then
			table.insert(out, { id = e.id, set = table.clone(e.set) })
		end
	end
	table.sort(out, function(a, b)
		return a.id < b.id
	end)
	return out
end

-- Check `check`'s sample of past champions: up to run.league.sample entries of the snapshot, drawn without replacement
-- (a partial Fisher-Yates driven by MatchLog.hash of the run seed, the check number and the draw), skipping sets whose
-- encoding is in `exclude`. Deterministic: the same state and check = the same sample.
function BotTune.leagueSample(st: State, check: number, exclude: { string }): { LeagueEntry }
	local l = st.run.league
	if l == nil then
		return {}
	end
	local pool: { LeagueEntry } = {}
	for _, e in st.league do
		if not table.find(exclude, BotParams.encode(e.set)) then
			table.insert(pool, e)
		end
	end
	local out: { LeagueEntry } = {}
	for i = 1, math.min(l.sample, #pool) do
		local h = tonumber(MatchLog.hash(`league {st.run.seed} {check} {i}`), 16) :: number
		local j = i + h % (#pool - i + 1)
		pool[i], pool[j] = pool[j], pool[i]
		table.insert(out, pool[i])
	end
	return out
end

-- Check `check`'s league opponents for `champ`: the current champion (st.passed, unless it is the candidate's set),
-- then the sample of past champions.
function BotTune.leagueOpponents(st: State, check: number, champ: Champion): { LeagueEntry }
	local out: { LeagueEntry } = {}
	local exclude = { BotParams.encode(champ.set) }
	local cur = st.passed
	if cur and BotParams.encode(cur.set) ~= exclude[1] then
		table.insert(out, { id = `current (gen {cur.generation})`, set = cur.set })
		table.insert(exclude, BotParams.encode(cur.set))
	end
	for _, e in BotTune.leagueSample(st, check, exclude) do
		table.insert(out, e)
	end
	return out
end

-- The league matches of check `check` (heldOut = the report's: fullMatch.heldOut per opponent on another seed): per
-- opponent, the same indices (so every opponent meets the same seeds / conditions), the candidate's team alternating.
function BotTune.leagueInstances(
	run: RunFile,
	check: number,
	opponents: { LeagueEntry },
	heldOut: boolean?
): { Instance }
	local l, f = run.league, run.fullMatch
	assert(l and f, "BotTune.leagueInstances: the run has no league")
	local count = if heldOut then f.heldOut else l.matches
	local seed = run.seed + BotTune.LEAGUE_SALT + (if heldOut then BotTune.HELD_OUT_SALT else 0)
	local out = {}
	for _, opp in opponents do
		for k = 1, count do
			local index = (check - 1) * count + k
			local inst = conditions(run, "match", seed, index)
			inst.team = if index % 2 == 1 then "A" else "B"
			inst.rallies = f.rallies
			inst.opponent = opp.set
			inst.opponentId = opp.id
			table.insert(out, inst)
		end
	end
	return out
end

-- A match's result from its score (the team's point share): won = 1, tie = 1/2, lost = 0.
local function winOf(score: number): number
	return if score > 0.5 then 1 elseif score == 0.5 then 0.5 else 0
end

-- The candidate's and the defaults' evals on league instances -> one record per opponent (in the instances' order)
-- and the pooled paired point-share gain over every match valid for both (nil when none is).
function BotTune.leagueCompare(
	champ: Eval,
	base: Eval,
	instances: { Instance }
): ({ LeagueRecord }, Paired.Summary?)
	local order: { string } = {}
	local groups: { [string]: { number } } = {}
	for i, inst in instances do
		local id = inst.opponentId or "defaults"
		if not groups[id] then
			groups[id] = {}
			table.insert(order, id)
		end
		table.insert(groups[id], i)
	end
	local function sub(e: Eval, idx: { number }): Eval
		local counts: { [number]: Counts } = {}
		for k, i in idx do
			local c = e.counts and e.counts[i]
			if c then
				counts[k] = c
			end
		end
		return { scores = {}, rejects = 0, misses = 0, counts = counts }
	end
	local records: { LeagueRecord } = {}
	local all: { number } = {}
	for _, id in order do
		local idx = groups[id]
		local diffs: { number } = {}
		local wins, baseWins = 0, 0
		for _, i in idx do
			local a, b = champ.scores[i], base.scores[i]
			if a ~= false and b ~= false and a ~= nil and b ~= nil then
				table.insert(diffs, (a :: number) - (b :: number))
				table.insert(all, (a :: number) - (b :: number))
				wins += winOf(a :: number)
				baseWins += winOf(b :: number)
			end
		end
		local n = #diffs
		table.insert(records, {
			id = id,
			n = n,
			winRate = 100 * wins / math.max(n, 1),
			baseWinRate = 100 * baseWins / math.max(n, 1),
			candidate = BotTune.rates(sub(champ, idx)),
			defaults = BotTune.rates(sub(base, idx)),
			gain = if n > 0
				then Paired.summary(diffs)
				else { n = 0, mean = 0, sd = 0, se = 0, lo = 0, hi = 0 },
		})
	end
	return records, if #all > 0 then Paired.summary(all) else nil
end

-- The league gate: the disqualify rules on every league match (vs the defaults against the same opponents), then the
-- pooled paired gain: banned when its 95 % CI lies entirely below 0 (n >= 2). nil = passed.
function BotTune.leagueDisqualify(champ: Eval, base: Eval, run: RunFile, pooled: Paired.Summary?): string?
	local why = BotTune.disqualify(champ, base, run)
	if why then
		return BotTune.LEAGUE_PREFIX .. why
	end
	if pooled and pooled.n >= 2 and pooled.hi < 0 then
		return BotTune.LEAGUE_PREFIX
			.. string.format(
				"point share %+.4f [%+.4f, %+.4f] vs the defaults against the same opponents over %d matches: worse on evidence",
				pooled.mean,
				pooled.lo,
				pooled.hi,
				pooled.n
			)
	end
	return nil
end

-- Plays `champ` and the defaults against the league opponents of check `check` and fills rec.league / leagueGain /
-- disqualify. No opponent (an empty archive and no passed champion yet) = an empty league record, passed.
function BotTune.leagueCheck(st: State, check: number, champ: Champion, rec: CheckRecord, evalMany: EvalMany)
	local opponents = BotTune.leagueOpponents(st, check, champ)
	if #opponents == 0 then
		rec.league = {}
		return
	end
	local instances = BotTune.leagueInstances(st.run, check, opponents)
	local evals = evalMany({ champ.set, {} }, instances)
	assert(evals[2].invariant == nil, `BotTune: the defaults failed a league match: {evals[2].invariant}`)
	local records, pooled = BotTune.leagueCompare(evals[1], evals[2], instances)
	rec.league = records
	rec.leagueGain = pooled
	rec.disqualify = BotTune.leagueDisqualify(evals[1], evals[2], st.run, pooled)
end

-- The full-match check after generation g (BotTune.step calls it when g is a multiple of fullMatch.every). Plays the
-- champion if it changed since the last check; a failure bans it and the champion goes back to `passed`. Returns the
-- record, or nil when nothing was checked (no fullMatch, no champion, or the champion was already checked).
function BotTune.fullCheck(st: State, g: number, evalMany: EvalMany): CheckRecord?
	local run = st.run
	local champ = st.champion
	if run.fullMatch == nil or champ == nil then
		return nil
	end
	local last = st.checks[#st.checks]
	if last and sameChampion(last.champion, champ) then
		return nil
	end
	local check = #st.checks + 1
	local instances = BotTune.matchInstances(run, check)
	local evals = evalMany({ champ.set, {} }, instances)
	assert(evals[2].invariant == nil, `BotTune: the defaults failed a full match: {evals[2].invariant}`)
	local rec = BotTune.matchCompare(run, g, champ, evals[1], evals[2], instances)
	-- part 5: a champion that passed the defaults plays the league (the current champion + past ones) before st.passed
	-- moves to it
	if rec.disqualify == nil and run.league then
		BotTune.leagueCheck(st, check, champ, rec, evalMany)
	end
	table.insert(st.checks, rec)
	if rec.disqualify then
		st.champion = st.passed
	else
		st.passed = champ
	end
	return rec
end

-- R-102: plays the pool's sets not validated before (by encoded set) on the validation instances, paired with the
-- defaults' validation eval (played in the same batch the first time, then kept), disqualifies by the same rules (+ the
-- guard), records them in st.validated and crowns a qualified, not banned one whose validation fitness beats the
-- champion's (a tie keeps the earlier one). Clears the pool. Returns how many sets it validated.
function BotTune.validatePool(st: State, g: number, evalMany: EvalMany, guard: Guard?): number
	local run = st.run
	local done: { [string]: boolean } = {}
	for _, v in st.validated do
		done[BotParams.encode(v.set)] = true
	end
	local todo: { PoolEntry } = {}
	for _, p in st.pool do
		local key = BotParams.encode(p.set)
		if not done[key] then
			done[key] = true
			table.insert(todo, p)
		end
	end
	st.pool = {}
	if #todo == 0 then
		return 0
	end
	local instances = BotTune.validationInstances(run)
	local sets = table.create(#todo + 1)
	for k, p in todo do
		sets[k] = p.set
	end
	local needBase = st.valBase == nil
	if needBase then
		sets[#todo + 1] = {}
	end
	local evals = evalMany(sets, instances)
	if needBase then
		local b = evals[#todo + 1]
		assert(b.invariant == nil, `BotTune: the defaults failed on the validation set: {b.invariant}`)
		st.valBase = b
	end
	local base = st.valBase :: Eval
	for k, p in todo do
		local why = BotTune.disqualify(evals[k], base, run)
		local vacuous: boolean? = nil
		if why == nil and guard then
			why, vacuous = guard(p.set)
		end
		vacuous = if vacuous then true else nil
		local gains = if why then {} else BotTune.gains(evals[k], base, instances)
		local f = if why then -BotTune.DISQUALIFIED else weighted(run, gains)
		table.insert(st.validated, {
			set = p.set,
			generation = p.generation,
			kind = p.kind,
			trainFitness = p.trainFitness,
			trainGains = p.trainGains,
			fitness = f,
			gains = gains,
			disqualify = why,
			at = g,
			guardVacuous = vacuous,
		})
		local champ = st.champion
		if why == nil and (champ == nil or f > champ.fitness) and not BotTune.banned(st, p.set) then
			st.champion = {
				set = p.set,
				fitness = f,
				generation = p.generation,
				trainFitness = p.trainFitness,
				gains = gains,
				trainGains = p.trainGains,
				guardVacuous = vacuous,
			}
		end
	end
	return #todo
end

-- One generation: ask, evaluate (the defaults go last in the same batch), disqualify, tell, record.
-- `guard(set)` (optional) = the visible-state guard: a reason string disqualifies. R-102: the generation's best qualified
-- (not banned) candidate and the CMA-ES mean go to the pool; every validateEvery generations and after the run's last
-- one, the pool is validated (BotTune.validatePool), which is where the champion changes.
function BotTune.step(st: State, evalMany: EvalMany, guard: Guard?): GenRecord
	local run = st.run
	local g = st.es.generation + 1
	-- Q-052: count the guard's calls / failures for the record (the report's "visible-state guard" line).
	local guarded, guardFailed, guardVacuous = 0, 0, 0
	if guard then
		local inner = guard
		guard = function(set: BotParams.Set): (string?, boolean?)
			guarded += 1
			local why, vacuous = inner(set)
			if why then
				guardFailed += 1
			end
			if vacuous then
				guardVacuous += 1
			end
			return why, vacuous
		end
	end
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
	local bestK: number?, bestF = nil, -BotTune.DISQUALIFIED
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
			if (bestK == nil or f > bestF) and not BotTune.banned(st, sets[k]) then
				bestK, bestF = k, f
			end
		end
	end
	Cmaes.tell(st.es, xs, fit)
	if bestK then
		table.insert(st.pool, {
			set = sets[bestK],
			generation = g,
			kind = "best",
			trainFitness = bestF,
			trainGains = BotTune.gains(evals[bestK], base, instances),
		})
	end
	table.insert(st.pool, {
		set = BotParams.fromUnit(st.es.mean, run.params),
		generation = g,
		kind = "mean",
	})
	local nValidated = 0
	if g % run.validateEvery == 0 or g == run.generations then
		nValidated = BotTune.validatePool(st, g, evalMany, guard)
	end
	local rec: GenRecord = {
		generation = g,
		best = best,
		mean = if nOk > 0 then sum / nOk else -BotTune.DISQUALIFIED,
		defaults = BotTune.score(base, instances, run),
		disqualified = #xs - nOk,
		reasons = reasons,
		sigma = st.es.sigma,
		validated = nValidated,
		championValidation = if st.champion then st.champion.fitness else -BotTune.DISQUALIFIED,
		guarded = if guard then guarded else nil,
		guardFailed = if guard then guardFailed else nil,
		guardVacuous = if guard then guardVacuous else nil,
	}
	table.insert(st.history, rec)
	local full = run.fullMatch
	if full and g % full.every == 0 then
		BotTune.fullCheck(st, g, evalMany)
	end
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
		checks = enc(st.checks),
		passed = if st.passed then enc(st.passed) else nil,
		pool = enc(st.pool),
		validated = enc(st.validated),
		valBase = if st.valBase then enc(st.valBase) else nil,
		league = enc(st.league),
	}
end

function BotTune.fromData(t: { [string]: any }): State
	local run = dec(t.run)
	-- a run name of digits must stay a string
	run.name = t.run.name
	local champ = if t.champion then dec(t.champion) else nil
	-- R-102: a state saved before validation existed gets the run file's defaults
	run.validate = run.validate or 2 * run.perDrill
	run.validateEvery = run.validateEvery or 2
	-- R-103: a state saved before the sign test still reports (its run keeps missTolerance, so --resume refuses it as a
	-- different run file)
	run.missAlpha = run.missAlpha or 0.05
	-- part 5: league ids are strings even when they look like numbers (dec would turn "7" into 7)
	local league = dec(t.league or {})
	for i, e in league do
		e.id = t.league[i].id
	end
	local checks = dec(t.checks or {})
	for i, c in checks do
		for k, r in c.league or {} do
			r.id = t.checks[i].league[k].id
		end
	end
	return {
		run = run,
		es = Cmaes.fromData(t.es),
		history = dec(t.history or {}),
		champion = champ,
		checks = checks,
		passed = if t.passed then dec(t.passed) else nil,
		pool = dec(t.pool or {}),
		validated = dec(t.validated or {}),
		valBase = if t.valBase then dec(t.valBase) else nil,
		league = league,
	}
end

-- The run hash: the run file, every generation's record, the validation state (R-102), the checks and the champion
-- (a re-run = the same hash).
function BotTune.hash(st: State): string
	local parts = { BotParams.encode(st.run.drills), table.concat(st.run.params, ",") }
	for _, h in st.history do
		table.insert(
			parts,
			string.format(
				"%d %.17g %.17g %.17g %d %.17g %d %.17g",
				h.generation,
				h.best,
				h.mean,
				h.defaults,
				h.disqualified,
				h.sigma,
				h.validated or 0,
				h.championValidation or -BotTune.DISQUALIFIED
			)
		)
	end
	for _, p in st.pool do
		table.insert(
			parts,
			string.format(
				"pool %d %s %s %.17g",
				p.generation,
				p.kind,
				BotParams.encode(p.set),
				p.trainFitness or 0
			)
		)
	end
	for _, v in st.validated do
		table.insert(
			parts,
			string.format(
				"val %d %d %s %s %.17g %.17g %s",
				v.at,
				v.generation,
				v.kind,
				BotParams.encode(v.set),
				v.fitness,
				v.trainFitness or 0,
				v.disqualify or "-"
			)
		)
	end
	local vb = st.valBase
	if vb then
		table.insert(
			parts,
			string.format(
				"valBase %.17g %d %d",
				BotTune.score(vb, BotTune.validationInstances(st.run), st.run),
				vb.rejects,
				vb.misses
			)
		)
	end
	for _, c in st.checks do
		table.insert(
			parts,
			string.format(
				"check %d %s %.17g %.17g %.17g %.17g %.17g %d %d %d %d %s",
				c.generation,
				BotParams.encode(c.champion.set),
				c.gain.mean,
				c.candidate.pointShare,
				c.candidate.sideOut,
				c.candidate.kill,
				c.candidate.dig,
				c.rejects[1],
				c.rejects[2],
				c.misses[1],
				c.misses[2],
				c.disqualify or "-"
			)
		)
		for _, r in (c.league or {}) :: { LeagueRecord } do
			table.insert(
				parts,
				string.format(
					"league %s %d %.17g %.17g %.17g",
					r.id,
					r.n,
					r.winRate,
					r.baseWinRate,
					r.gain.mean
				)
			)
		end
	end
	for _, e in st.league do
		table.insert(parts, `leagueEntry {e.id} {BotParams.encode(e.set)}`)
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

-- The champion file's / report's adoption line (A-089): a champion the guard found vacuous in every scene is not a
-- candidate whatever its held-out verdict (its block-path reads weren't checked); else a candidate only when the held-out
-- gain is positive, its CI excludes 0 and it passes its own disqualify check there. verdict nil = no report yet.
BotTune.ADOPTION_VACUOUS = "not a candidate (guard vacuous)"
function BotTune.adoption(champ: Champion, verdict: HeldOut?): string
	if champ.guardVacuous then
		return BotTune.ADOPTION_VACUOUS
	end
	if verdict ~= nil and verdict.excludes0 and verdict.overall > 0 and verdict.disqualify == nil then
		return "a candidate (an Architect / human decision)"
	end
	return "not a candidate"
end

-- Champion vs defaults on held-out instances: per drill name and over all, the paired summary (95 % CI).
-- R-102: lo / hi = the weighted gain's 95 % CI (the per-drill summaries' SEs, weights w / sum w, independent drills);
-- excludes0 = the CI excludes 0 (the report's verdict; "no" = not a candidate for adoption).
export type HeldOut = {
	perDrill: { [string]: Paired.Summary },
	overall: number, -- the weighted mean gain
	lo: number,
	hi: number,
	excludes0: boolean,
	champion: number, -- the champion's weighted score
	defaults: number,
	disqualify: string?, -- the champion's own disqualify check on the held-out instances
}

function BotTune.heldOut(run: RunFile, champ: Eval, base: Eval, instances: { Instance }): HeldOut
	local per: { [string]: Paired.Summary } = {}
	for name, diffs in BotTune.pairedDiffs(champ, base, instances) do
		per[name] = Paired.summary(diffs)
	end
	local overall = BotTune.fitness(champ, base, instances, run)
	local wsum, var = 0, 0
	for _, name in BotTune.drillNames(run) do
		if per[name] then
			wsum += run.drills[name]
		end
	end
	for _, name in BotTune.drillNames(run) do
		local sm = per[name]
		if sm then
			local w = run.drills[name] / wsum
			var += w * w * sm.se * sm.se
		end
	end
	local half = 1.96 * math.sqrt(var)
	local lo, hi = overall - half, overall + half
	return {
		perDrill = per,
		overall = overall,
		lo = lo,
		hi = hi,
		excludes0 = wsum > 0 and (lo > 0 or hi < 0),
		champion = BotTune.score(champ, instances, run),
		defaults = BotTune.score(base, instances, run),
		disqualify = BotTune.disqualify(champ, base, run),
	}
end

return BotTune
