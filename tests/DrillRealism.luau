--!strict
-- T-108 part 3c (A-087 item 2): the drills' realism guard. A guarded drill (Drills.GUARDED) must play like the same shot
-- class in full matches, or a tuner fitting it fits a situation the game doesn't have.
--
--   * Match side: N full 6v6 matches (CRN, no Stillpoint, seeds seed .. seed + N - 1), every non-serve attack classified
--     by Drills.situations (the same classifier the drills use). A-090 item 1: the verdict compares only the drill's own
--     situation (DrillRealism.inSituation): a first-ball attack (the attacking team received the serve) after a pass of
--     quality >= PASS_MIN, from Drills.PIN_ROTATIONS, same class. The unfiltered table (every attack of the class) is
--     kept beside it for the report only. A class needs >= MIN_SITUATIONS filtered situations; under that it is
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
DrillRealism.PASS_MIN = Drills.PASS_MIN -- A-090: the drill's pass is a good one (a served drill voids the rest)
DrillRealism.DEFENCE_TOL = 1 -- studs: A-090 item 2's defenders-at-contact row (drill median vs the filtered matches')
-- 2: the verdicts compare the filtered situations (A-090 item 1); 3: the guarded drills start from a real serve and the
-- table carries the defenders-at-contact medians (A-090 item 2); 4: the classes and the drills' gate start at
-- Drills.SIDE_Z (A-225: the first-ball swap), not at the pins. An older cache is stale.
DrillRealism.VERSION = 4

export type Situation = Drills.Situation

-- Is match situation `s` the guarded drills' own situation (A-090 item 1)? The class is compared separately.
function DrillRealism.inSituation(s: Situation): boolean
	return s.firstBall == true
		and s.pass ~= nil
		and (s.pass :: number) >= DrillRealism.PASS_MIN
		and s.rotation ~= nil
		and table.find(Drills.PIN_ROTATIONS, s.rotation :: number) ~= nil
end
export type Run = {
	outcome: string,
	forced: boolean?,
	classDenied: boolean?,
	shot: string?,
	voidWhy: string?, -- served drills: "pass" / "no pass"
	defence: { number }?, -- the defenders' studs to base at the attack's contact
}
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
	nMatch: number, -- the filtered match situations (the comparison)
	nMatchAll: number, -- every match attack of the class (report only)
	nDrill: number, -- forced runs
	runs: number, -- every run (incl. classDenied / void)
	denied: number, -- classDenied runs
	rows: { Row }, -- drill vs the filtered matches (the verdict)
	allRows: { Row }, -- drill vs every match attack of the class (report only)
	voids: { [string]: number }, -- void runs by reason ("pass", "no pass", "situation" = not the class's attack)
	-- A-090 item 2: the median studs from a defender to its base at the hitter's contact, pooled over the defenders of
	-- the filtered match situations / the forced drill runs (nil = no samples), and |drill - match| <= DEFENCE_TOL
	defMatch: number?,
	defDrill: number?,
	defOk: boolean?,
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
	local defence = Drills.watchDefence(sim)
	for _ = 1, rallies do
		MatchSim.rally(sim)
	end
	local evs = {}
	for _, l in sim.events :: { string } do
		table.insert(evs, MatchLog.decode(l))
	end
	return Drills.situations(evs, defence)
end

-- Runs `from` .. `to` of drill `name` (run seed `seed`), as the guard reads them.
function DrillRealism.drillRuns(name: string, seed: number, from: number, to: number, fps: number?): { Run }
	local out = {}
	for index = from, to do
		local r = Drills.run(Drills.build(name, seed, index), { fps = fps or 60 })
		table.insert(out, {
			outcome = r.outcome,
			forced = r.forced,
			classDenied = r.classDenied,
			shot = r.shot,
			voidWhy = r.voidWhy,
			defence = r.defence,
		})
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
		local match, matchAll = {}, {}
		for _, s in situations do
			if s.shot == class then
				table.insert(matchAll, s)
				if DrillRealism.inSituation(s) then
					table.insert(match, s)
				end
			end
		end
		local all = runs[name] or {}
		local forced, denied = {}, 0
		local voids: { [string]: number } = {}
		local defDrill = {}
		for _, r in all do
			if r.outcome == "void" then
				local why = r.voidWhy or "situation"
				voids[why] = (voids[why] or 0) + 1
			elseif r.forced == true then
				table.insert(forced, r)
				for _, d in r.defence or {} do
					table.insert(defDrill, d)
				end
			elseif r.classDenied then
				denied += 1
			end
		end
		local defMatchList = {}
		for _, s in match do
			for _, d in s.defence or {} do
				table.insert(defMatchList, d)
			end
		end
		local defM, defD = Drills.median(defMatchList), Drills.median(defDrill)
		local mn = #match
		local dc, dn = counts(forced)
		local cellRuns = {}
		for _, r in runs[name .. "Cell"] or {} do
			if r.forced == true then
				table.insert(cellRuns, r)
			end
		end
		local cc, cn = counts(cellRuns)
		local function rowsVs(list: { Situation }): { Row }
			local mc, n = counts(list)
			local rows: { Row } = {}
			if dn > 0 and n > 0 then
				for _, o in DrillRealism.OUTCOMES do
					local d, lo, hi = Paired.newcombe(dc[o] or 0, dn, mc[o] or 0, n)
					table.insert(rows, {
						outcome = o,
						match = (mc[o] or 0) / n,
						drill = (dc[o] or 0) / dn,
						diff = d * 100,
						lo = lo * 100,
						hi = hi * 100,
						cell = if cn > 0 then (cc[o] or 0) / cn else nil,
					})
				end
			end
			return rows
		end
		local rows = rowsVs(match)
		local allRows = rowsVs(matchAll)
		local verdict, reason = "pass", ""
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
			nMatchAll = #matchAll,
			nDrill = dn,
			runs = #all,
			denied = denied,
			rows = rows,
			allRows = allRows,
			voids = voids,
			defMatch = defM,
			defDrill = defD,
			defOk = if defM and defD then math.abs(defD - defM) <= DrillRealism.DEFENCE_TOL else nil,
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
					"%-11s %s: %s  (match n %d first-ball / pass >= %.2f / pin rotations, of %d; drill forced n %d of %d runs, classDenied %d = %.0f %%)",
					name,
					string.upper(v.verdict),
					v.reason,
					v.nMatch,
					DrillRealism.PASS_MIN,
					v.nMatchAll or 0,
					v.nDrill,
					v.runs,
					v.denied,
					if v.runs > 0 then v.denied / v.runs * 100 else 0
				)
			)
			local voids = {}
			for _, why in { "pass", "no pass", "situation" } do
				local c = (v.voids or {})[why]
				if c then
					table.insert(voids, `{why} {c}`)
				end
			end
			table.insert(
				out,
				string.format(
					"    void %s;  defenders to base at contact: match median %s, drill %s studs%s",
					if #voids > 0 then table.concat(voids, ", ") else "0",
					if v.defMatch then string.format("%.2f", v.defMatch) else "-",
					if v.defDrill then string.format("%.2f", v.defDrill) else "-",
					if v.defOk == nil
						then ""
						elseif v.defOk then ` (within {DrillRealism.DEFENCE_TOL} stud)`
						else ` (NOT within {DrillRealism.DEFENCE_TOL} stud)`
				)
			)
			for _, t in { { "filtered", v.rows }, { "all", v.allRows or {} } } do
				for _, r in t[2] :: { Row } do
					table.insert(
						out,
						string.format(
							"    %-8s %-8s match %5.1f %%  drill %5.1f %%  diff %+5.1f [%+5.1f, %+5.1f] pts%s",
							t[1] :: string,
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
