--!strict
-- T-108 part 3c (A-087 item 2): the drills' realism guard. A guarded drill (Drills.GUARDED) must play like the same shot
-- class in full matches, or a tuner fitting it fits a situation the game doesn't have.
--
--   * Match side: N full 6v6 matches (CRN, no Stillpoint, seeds seed .. seed + N - 1), every non-serve attack classified
--     by Drills.situations (the same classifier the drills use). A class needs >= MIN_SITUATIONS of them; under that it is
--     "unguarded" (too rare (n)).
--   * Drill side: n runs per guarded drill; only the forced runs count (forced = the class was played; the classDenied
--     runs score for the tuner but are not the class).
--   * Verdict per drill: "refuse" when, for any of kill / blocked / dug, the 95 % CI of (drill - match) lies entirely
--     outside +-MARGIN points (Paired.newcombe; at n ~ 100 a +-5 point check on the point difference alone fails half the
--     time on noise); "pass" otherwise. Every class and outcome gets its point difference and CI in the table.
--   * The *Cell variants are played alongside and shown for reference only; they are never the comparison (A-087's
--     mutation: comparing the drill against its own cell variant would pass a 40 % vs 92 % drill).
--
-- Verdicts are cached in CACHE, keyed by the tools/check_all fingerprint (tests/CommitGuard) of the tree they were
-- measured on; tools/bot_tune refuses a guarded drill whose cached verdict is missing, stale or "refuse"
-- (DrillRealism.gate). tools/drill realism=N writes the cache.

local Drills = require("./Drills")
local MatchLog = require("../src/shared/MatchLog")
local MatchSim = require("./MatchSim")
local Paired = require("./Paired")

local DrillRealism = {}

DrillRealism.MIN_SITUATIONS = 100
DrillRealism.MARGIN = 5 -- points
DrillRealism.OUTCOMES = { "kill", "blocked", "dug" }
DrillRealism.CACHE = ".cache/drills/realism.json"
DrillRealism.VERSION = 1

export type Situation = { shot: string, outcome: string, team: string }
export type Run = { outcome: string, forced: boolean?, classDenied: boolean?, shot: string? }
export type Row = {
	outcome: string,
	match: number, -- proportions 0..1
	drill: number,
	diff: number, -- points (drill - match)
	lo: number,
	hi: number,
	cell: number?, -- the *Cell variant's rate (reference only)
}
export type Verdict = {
	drill: string,
	class: string,
	verdict: string, -- "pass" / "refuse" / "unguarded"
	reason: string,
	nMatch: number,
	nDrill: number, -- forced runs
	runs: number, -- every run (incl. classDenied / void)
	denied: number, -- classDenied runs
	rows: { Row },
}

-- One full match's situations (the match side). Plays `rallies` rallies from 0-0.
function DrillRealism.matchSituations(seed: number, rallies: number, fps: number?): { Situation }
	local sim = MatchSim.new({
		fps = fps or 60,
		teamSize = 6,
		seed = seed,
		record = true,
		crn = true,
		stillpointChance = 0,
	})
	for _ = 1, rallies do
		MatchSim.rally(sim)
	end
	local evs = {}
	for _, l in sim.events :: { string } do
		table.insert(evs, MatchLog.decode(l))
	end
	return Drills.situations(evs)
end

-- Runs `from` .. `to` of drill `name` (run seed `seed`), as the guard reads them.
function DrillRealism.drillRuns(name: string, seed: number, from: number, to: number, fps: number?): { Run }
	local out = {}
	for index = from, to do
		local r = Drills.run(Drills.build(name, seed, index), { fps = fps or 60 })
		table.insert(
			out,
			{ outcome = r.outcome, forced = r.forced, classDenied = r.classDenied, shot = r.shot }
		)
	end
	return out
end

local function counts(list: { { outcome: string } }): ({ [string]: number }, number)
	local c: { [string]: number } = {}
	for _, s in list do
		c[s.outcome] = (c[s.outcome] or 0) + 1
	end
	return c, #list
end

-- The verdict of every guarded drill. `situations` = the match side (all classes), `runs` = drill name -> its runs (the
-- guarded drills, and optionally their *Cell variants for the reference column).
function DrillRealism.verdicts(situations: { Situation }, runs: { [string]: { Run } }): { [string]: Verdict }
	local out: { [string]: Verdict } = {}
	for _, name in Drills.GUARDED do
		local class = Drills.CLASS_OF[name]
		local match = {}
		for _, s in situations do
			if s.shot == class then
				table.insert(match, s)
			end
		end
		local all = runs[name] or {}
		local forced, denied = {}, 0
		for _, r in all do
			if r.forced == true then
				table.insert(forced, r)
			elseif r.classDenied then
				denied += 1
			end
		end
		local mc, mn = counts(match)
		local dc, dn = counts(forced)
		local cellRuns = {}
		for _, r in runs[name .. "Cell"] or {} do
			if r.forced == true then
				table.insert(cellRuns, r)
			end
		end
		local cc, cn = counts(cellRuns)
		local rows: { Row } = {}
		local verdict, reason = "pass", ""
		if dn > 0 and mn > 0 then
			for _, o in DrillRealism.OUTCOMES do
				local d, lo, hi = Paired.newcombe(dc[o] or 0, dn, mc[o] or 0, mn)
				table.insert(rows, {
					outcome = o,
					match = (mc[o] or 0) / mn,
					drill = (dc[o] or 0) / dn,
					diff = d * 100,
					lo = lo * 100,
					hi = hi * 100,
					cell = if cn > 0 then (cc[o] or 0) / cn else nil,
				})
			end
		end
		if mn < DrillRealism.MIN_SITUATIONS then
			verdict, reason = "unguarded", `too rare ({mn} match situations < {DrillRealism.MIN_SITUATIONS})`
		elseif dn == 0 then
			verdict, reason = "refuse", "no forced drill runs"
		else
			local bad = {}
			for _, row in rows do
				if row.lo > DrillRealism.MARGIN or row.hi < -DrillRealism.MARGIN then
					table.insert(
						bad,
						string.format("%s %+.1f [%+.1f, %+.1f]", row.outcome, row.diff, row.lo, row.hi)
					)
				end
			end
			if #bad > 0 then
				verdict, reason =
					"refuse", `CI outside +-{DrillRealism.MARGIN} points: {table.concat(bad, "; ")}`
			else
				reason = `every CI reaches +-{DrillRealism.MARGIN} points`
			end
		end
		out[name] = {
			drill = name,
			class = class,
			verdict = verdict,
			reason = reason,
			nMatch = mn,
			nDrill = dn,
			runs = #all,
			denied = denied,
			rows = rows,
		}
	end
	return out
end

export type Cache = {
	version: number,
	fingerprint: string,
	matches: number,
	rallies: number,
	n: number,
	seed: number,
	verdicts: { [string]: Verdict },
}

-- The guard for a tuning run: nil = every attack drill it uses may be used; else the reason it may not.
-- `drills` = the run's drill names, `unguarded` = the run file's "unguarded" list, `cache` = the decoded CACHE (nil if
-- missing), `fingerprint` = the tree's check_all fingerprint now.
function DrillRealism.gate(
	drills: { string },
	unguarded: { string },
	cache: { [string]: any }?,
	fingerprint: string?
): string?
	local listed: { [string]: boolean } = {}
	for _, n in unguarded do
		listed[n] = true
	end
	for _, name in drills do
		local why = Drills.UNGUARDED[name]
		if why then
			if not listed[name] then
				return `{name} has no realism guard ({why}); list it in "unguarded" to tune on it`
			end
		elseif table.find(Drills.GUARDED, name) then
			if cache == nil then
				return `{name}: no realism verdict ({DrillRealism.CACHE} missing); run tools/drill realism=40`
			end
			local c = cache :: { [string]: any }
			if c.version ~= DrillRealism.VERSION then
				return `{name}: the realism cache is version {tostring(c.version)}, not {DrillRealism.VERSION}; run tools/drill realism=40`
			end
			if fingerprint == nil or c.fingerprint ~= fingerprint then
				return `{name}: the realism verdict is stale (measured on fingerprint {string.sub(
					tostring(c.fingerprint),
					1,
					12
				)}, the tree is {string.sub(tostring(fingerprint), 1, 12)}); run tools/drill realism=40`
			end
			local v = (c.verdicts or {})[name]
			if type(v) ~= "table" then
				return `{name}: no realism verdict in the cache; run tools/drill realism=40`
			end
			if v.verdict == "refuse" then
				return `{name}: the realism guard refused it ({tostring(v.reason)})`
			elseif v.verdict == "unguarded" then
				if not listed[name] then
					return `{name} is unguarded ({tostring(v.reason)}); list it in "unguarded" to tune on it`
				end
			elseif v.verdict ~= "pass" then
				return `{name}: unknown realism verdict {tostring(v.verdict)}`
			end
		end
	end
	return nil
end

-- The report table: one line per guarded drill + one per outcome.
function DrillRealism.lines(verdicts: { [string]: Verdict }): { string }
	local out = {}
	for _, name in Drills.GUARDED do
		local v = verdicts[name]
		if v then
			table.insert(
				out,
				string.format(
					"%-11s %s: %s  (match n %d; drill forced n %d of %d runs, classDenied %d = %.0f %%)",
					name,
					string.upper(v.verdict),
					v.reason,
					v.nMatch,
					v.nDrill,
					v.runs,
					v.denied,
					if v.runs > 0 then v.denied / v.runs * 100 else 0
				)
			)
			for _, r in v.rows do
				table.insert(
					out,
					string.format(
						"    %-8s match %5.1f %%  drill %5.1f %%  diff %+5.1f [%+5.1f, %+5.1f] pts%s",
						r.outcome,
						r.match * 100,
						r.drill * 100,
						r.diff,
						r.lo,
						r.hi,
						if r.cell then string.format("  (cell variant %5.1f %%)", r.cell * 100) else ""
					)
				)
			end
		end
	end
	for _, name in Drills.LIBRARY do
		local why = Drills.UNGUARDED[name]
		if why then
			table.insert(out, `{name}: unguarded ({why})`)
		end
	end
	return out
end

return DrillRealism
