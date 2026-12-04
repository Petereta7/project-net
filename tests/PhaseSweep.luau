--!strict
-- A-088 item 1 (tool helper, not shipped): the pure parts of `tools/sim_sweep --phases N [--against <dir>]`.
-- A balance number (side-out, dig, kill, first-ball side-out, pass quality) is the MEAN OVER N GRID PHASES: the same
-- seeds are played at hitter grid offsets k / (N fps), k = 0 .. N-1 (match_record `phase=`), and each phase's pooled
-- ratio is averaged. Phase 0 passes no `phase=` at all, so its report hash is the plain sweep's (the identity hash).
-- An arm comparison (`--against` = another --phases sweep on the same seeds) prints the paired difference of the phase
-- means and its 95 % CI. The CI is a ratio-estimator (delta method) standard error, clustered by seed (one seed's
-- N phases are one cluster: they share the serve order and much of the rally), with a Student t on (seeds - 1) df.
-- tests/PhaseSweep.spec covers it (hand rows, a coverage simulation, a mutation).

local MatchLog = require("../src/shared/MatchLog")
local MatchMetrics = require("./MatchMetrics")
local SimSweep = require("./SimSweep")

local PhaseSweep = {}

PhaseSweep.MAX_PHASES = 8

-- The reported metrics, in report order. `scale` 100 = a percentage, 1 = a mean (pass quality 0..1).
export type Metric = { key: string, label: string, scale: number }
PhaseSweep.METRICS = table.freeze({
	table.freeze({ key = "sideOut", label = "side-out", scale = 100 }),
	table.freeze({ key = "firstBall", label = "first-ball side-out", scale = 100 }),
	table.freeze({ key = "dig", label = "dig (of attacks)", scale = 100 }),
	table.freeze({ key = "kill", label = "kill (of attacks)", scale = 100 }),
	table.freeze({ key = "pass", label = "pass quality", scale = 1 }),
} :: { Metric })

-- A ratio's numerator and denominator in one match.
export type Ratio = { w: number, n: number }
export type Metrics = { [string]: Ratio }
-- One match = one unit: its seed, its phase index (0-based) and its metrics.
-- `crn` (T-123 part 3 0a): the log's header said CRN on (nil / false = off).
export type Unit = { seed: number, phase: number, m: Metrics, crn: boolean? }

-- The grid offset of phase k (0-based) of n, in seconds: k / (n fps).
function PhaseSweep.phaseValue(k: number, n: number, fps: number): number
	return k / (n * fps)
end

-- The match_record option for phase k: nil for phase 0 (so phase 0 is exactly the plain sweep), else `phase=<s>`
-- with 6 decimals (match_record reads `phase=([%d.]+)`; 1/240 s -> 0.004167).
function PhaseSweep.phaseArg(k: number, n: number, fps: number): string?
	if k == 0 then
		return nil
	end
	return string.format("phase=%.6f", PhaseSweep.phaseValue(k, n, fps))
end

-- The sub-folder of phase k inside a --phases sweep's --out.
function PhaseSweep.phaseDir(k: number): string
	return `p{k}`
end

-- The options of phase k's own sweep: the same options with `phase=` added (none for phase 0) and its own folder.
function PhaseSweep.phaseOptions(o: SimSweep.Options, k: number, n: number, out: string): SimSweep.Options
	local sub = table.clone(o)
	sub.extra = table.clone(o.extra)
	local arg = PhaseSweep.phaseArg(k, n, o.fps)
	if arg then
		table.insert(sub.extra, arg)
	end
	sub.out = `{out}/{PhaseSweep.phaseDir(k)}`
	sub.phases = nil
	sub.against = nil
	sub.same = nil
	return sub
end

-- T-123 part 3 (0b): `sim_sweep --same <baseline>`, the "flag 0 / refactor, nothing changed" check. A log is the same as
-- the baseline's log of the same seed x phase when its header (minus the fields below) and every event line are byte-
-- identical. Ignored: `sha` (another commit by definition) and `configHash` (a new flag-0 Config key changes it without
-- changing play; reported as a note). Everything else in the header (seed, fps, phase, crn, tune, options, teams) must
-- match, so a run with other options can't pass as "the same".
PhaseSweep.SAME_IGNORED = table.freeze({ sha = true, configHash = true })

export type SameResult = { same: boolean, why: string?, note: string? }

local function headerOf(line: string?): { [string]: any }?
	if line == nil then
		return nil
	end
	local ok, v = pcall(MatchLog.decode, line)
	if ok and type(v) == "table" and v.ev == "header" then
		return v
	end
	return nil
end

local function where(line: string?): string
	if line == nil then
		return "end of log"
	end
	local ok, v = pcall(MatchLog.decode, line)
	if not ok or type(v) ~= "table" then
		return "not JSON"
	end
	return `ev {tostring(v.ev)}{if v.frame ~= nil then ` frame {tostring(v.frame)}` else ""}`
end

-- `this` / `base`: the two logs' lines (MatchLog.split). same = false names the first difference.
function PhaseSweep.sameLog(this: { string }, base: { string }): SameResult
	local a, b = headerOf(this[1]), headerOf(base[1])
	if a == nil or b == nil then
		return { same = false, why = `no header in {if a == nil then "this log" else "the baseline log"}` }
	end
	local keys: { [string]: boolean } = {}
	for k in a do
		keys[k] = true
	end
	for k in b do
		keys[k] = true
	end
	local sorted: { string } = {}
	for k in keys do
		if not PhaseSweep.SAME_IGNORED[k] then
			table.insert(sorted, k)
		end
	end
	table.sort(sorted)
	for _, k in sorted do
		local va, vb = MatchLog.encode(a[k]), MatchLog.encode(b[k])
		if va ~= vb then
			return {
				same = false,
				why = `header {k} differs (this {va}, baseline {vb}): not the same run setup`,
			}
		end
	end
	local note = if a.configHash ~= b.configHash
		then `Config hash {tostring(a.configHash)} vs baseline {tostring(b.configHash)} (Config changed; play didn't)`
		else nil
	for i = 2, math.max(#this, #base) do
		if this[i] ~= base[i] then
			return {
				same = false,
				why = `line {i} differs (this: {where(this[i])}; baseline: {where(base[i])}); {#this} vs {#base} lines`,
				note = note,
			}
		end
	end
	return { same = true, note = note }
end

export type SameDiff = { phase: number, seed: number, why: string }

-- The verdict lines of a --same run. `diff` = the first differing set (phase order, then seed order) or nil;
-- `checked` = the sets compared; `phasesRun` = the phases that ran (a run stops after the first phase with a difference).
function PhaseSweep.sameReport(
	diff: SameDiff?,
	checked: number,
	seeds: number,
	n: number,
	phasesRun: number,
	baseLabel: string,
	notes: { string }
): { string }
	local lines: { string } = {}
	if diff then
		table.insert(
			lines,
			`SAME CHECK: DIFFERS from {baseLabel} at phase {diff.phase} seed {diff.seed}: {diff.why}`
		)
		table.insert(
			lines,
			`  ({checked} set(s) compared; stopped after phase {phasesRun - 1} of {n}: a "nothing changed" claim fails)`
		)
	else
		table.insert(
			lines,
			`SAME CHECK: IDENTICAL: {seeds} seeds x {n} phases = {checked} sets bit-identical to {baseLabel} (events + header; sha / configHash ignored)`
		)
	end
	for _, note in notes do
		table.insert(lines, `  note: {note}`)
	end
	return lines
end

-- One match's metrics from its digest (tests/MatchMetrics; side-out / dig / kill = MatchRecord.summarise's counts, so
-- they are the numbers of the plain report; pass = the serve / pass totals over both teams). The same numbers whether
-- the digest came from a log (matchMetrics) or from a --metrics-only file.
function PhaseSweep.metricsOf(d: MatchMetrics.Digest): Metrics
	local c = d.summary.counts
	local p = d.pass
	local ps, pn = 0, 0
	for team, v in p.sum do
		ps += v
		pn += p.n[team] or 0
	end
	-- Plain locals, then one table per field: a single nested constructor here came out with kill.n = "B" on the
	-- second match of a lune 0.11.1 process (dig.n, the same counter, was right); tests/PhaseSweep.spec "on a real match".
	local rallies: number = tonumber(c.rallies) or 0
	local sideOuts: number = tonumber(c.sideOuts) or 0
	local attacks: number = tonumber(c.attacks) or 0
	local digs: number = tonumber(c.digs) or 0
	local kills: number = tonumber(c.kills) or 0
	local fbW: number = tonumber(d.firstBall.w) or 0
	local fbN: number = tonumber(d.firstBall.n) or 0
	local m: Metrics = {}
	m.sideOut = { w = sideOuts, n = rallies }
	m.firstBall = { w = fbW, n = fbN }
	m.dig = { w = digs, n = attacks }
	m.kill = { w = kills, n = attacks }
	m.pass = { w = ps, n = pn }
	return m
end

-- One match's metrics from its decoded events.
function PhaseSweep.matchMetrics(events: { any }): Metrics
	return PhaseSweep.metricsOf(MatchMetrics.digest(events))
end

-- Pooled ratio per phase: { [phase] = { w, n } } for one metric.
local function pooled(units: { Unit }, key: string): { [number]: Ratio }
	local t: { [number]: Ratio } = {}
	for _, u in units do
		local r = u.m[key]
		local acc = t[u.phase]
		if not acc then
			acc = { w = 0, n = 0 }
			t[u.phase] = acc
		end
		acc.w += r.w
		acc.n += r.n
	end
	return t
end

export type PhaseRow = { perPhase: { number? }, mean: number?, spread: number? }

-- Per phase (index k + 1 = phase k) the pooled ratio (nil = no denominator), the mean over the phases that have one
-- (nil if any phase has none: a mean over fewer phases is not the standard) and the spread (max - min).
function PhaseSweep.phaseRow(units: { Unit }, key: string, n: number): PhaseRow
	local t = pooled(units, key)
	local per: { number? } = {}
	local sum, lo, hi, all = 0, math.huge, -math.huge, true
	for k = 0, n - 1 do
		local r = t[k]
		local v = if r and r.n > 0 then r.w / r.n else nil
		per[k + 1] = v
		if v then
			sum += v
			lo = math.min(lo, v)
			hi = math.max(hi, v)
		else
			all = false
		end
	end
	return {
		perPhase = per,
		mean = if all then sum / n else nil,
		spread = if all then hi - lo else nil,
	}
end

-- Two-sided 95 % Student t quantile for df degrees of freedom (table to 30, then 1.96 + 2.5 / df, within 0.003).
local T975 = {
	12.706,
	4.303,
	3.182,
	2.776,
	2.571,
	2.447,
	2.365,
	2.306,
	2.262,
	2.228,
	2.201,
	2.179,
	2.160,
	2.145,
	2.131,
	2.120,
	2.110,
	2.101,
	2.093,
	2.086,
	2.080,
	2.074,
	2.069,
	2.064,
	2.060,
	2.056,
	2.052,
	2.048,
	2.045,
	2.042,
}
function PhaseSweep.t975(df: number): number
	assert(df >= 1, "PhaseSweep.t975: df >= 1")
	local d = math.floor(df)
	return T975[d] or (1.96 + 2.5 / d)
end

export type Diff = {
	d: number, -- this arm's phase mean - the other arm's
	se: number,
	lo: number,
	hi: number,
	seeds: number, -- clusters used
	df: number,
}

-- The paired difference of the phase means (`this` - `base`) for one metric, over the (seed, phase) units both arms
-- have, with its 95 % CI. Returns (diff, nil) or (nil, reason). The units must pair one to one: a unit in one arm
-- only is refused (a sweep half done is not a paired comparison).
-- Delta method: each phase mean R_p = W_p / N_p; unit i of phase p moves it by (w_i - R_p n_i) / N_p. Summing a seed's
-- phases (/ n) for both arms gives that seed's influence u_s on the difference; SE^2 = m / (m - 1) * sum u_s^2.
function PhaseSweep.pairedDiff(this: { Unit }, base: { Unit }, key: string, n: number): (Diff?, string?)
	local function index(units: { Unit }): { [string]: Unit }
		local t = {}
		for _, u in units do
			t[`{u.seed}/{u.phase}`] = u
		end
		return t
	end
	local a, b = index(this), index(base)
	for id in a do
		if not b[id] then
			return nil, `unit seed/phase {id} is only in this sweep`
		end
	end
	for id in b do
		if not a[id] then
			return nil, `unit seed/phase {id} is only in the --against sweep`
		end
	end
	local ta, tb = pooled(this, key), pooled(base, key)
	local ra, rb = PhaseSweep.phaseRow(this, key, n), PhaseSweep.phaseRow(base, key, n)
	if ra.mean == nil or rb.mean == nil then
		return nil, "a phase has no denominator"
	end
	local inf: { [number]: number } = {}
	local seeds: { number } = {}
	for _, u in this do
		local v = b[`{u.seed}/{u.phase}`]
		local pa, pb = ta[u.phase], tb[u.phase]
		local Ra, Rb = pa.w / pa.n, pb.w / pb.n
		local x = ((u.m[key].w - Ra * u.m[key].n) / pa.n - (v.m[key].w - Rb * v.m[key].n) / pb.n) / n
		if inf[u.seed] == nil then
			inf[u.seed] = 0
			table.insert(seeds, u.seed)
		end
		inf[u.seed] += x
	end
	local m = #seeds
	if m < 2 then
		return nil, "fewer than 2 seeds"
	end
	local ss = 0
	for _, s in seeds do
		ss += inf[s] * inf[s]
	end
	local se = math.sqrt(m / (m - 1) * ss)
	local d = (ra.mean :: number) - (rb.mean :: number)
	local t = PhaseSweep.t975(m - 1)
	return { d = d, se = se, lo = d - t * se, hi = d + t * se, seeds = m, df = m - 1 }, nil
end

-- T-123 part 3 (0a): nil if every unit of both arms has the same CRN setting, else why not. Two arms with different
-- rng schemes are not a paired comparison of the arm alone.
function PhaseSweep.crnMismatch(this: { Unit }, base: { Unit }): string?
	local function setting(units: { Unit }): string
		local on, off = 0, 0
		for _, u in units do
			if u.crn then
				on += 1
			else
				off += 1
			end
		end
		return if on > 0 and off > 0 then "mixed" elseif on > 0 then "on" else "off"
	end
	local a, b = setting(this), setting(base)
	if a == "mixed" or b == "mixed" or a ~= b then
		return `CRN differs (this sweep {a}, --against {b}): re-run one arm with the other's --crn`
	end
	return nil
end

export type Correlation = {
	r: number?, -- Pearson r of the two arms' per-seed ratios (nil if either arm's ratios don't vary)
	sdDiff: number, -- SD (n - 1) of the per-seed difference (this - that)
	seeds: number,
}

-- T-123 part 3 (0a): how much two arms move together seed by seed. Per seed, each arm's ratio pooled over its phases
-- (sum w / sum n); then the Pearson r between the arms and the SD of the per-seed difference. CRN is worth having when
-- it raises r (the paired SD shrinks by sqrt(1 - r) roughly). Seeds with no denominator in either arm are skipped;
-- nil if fewer than 2 seeds remain.
function PhaseSweep.armCorrelation(this: { Unit }, base: { Unit }, key: string): Correlation?
	local function perSeed(units: { Unit }): { [number]: Ratio }
		local t: { [number]: Ratio } = {}
		for _, u in units do
			local acc = t[u.seed]
			if not acc then
				acc = { w = 0, n = 0 }
				t[u.seed] = acc
			end
			acc.w += u.m[key].w
			acc.n += u.m[key].n
		end
		return t
	end
	local a, b = perSeed(this), perSeed(base)
	local xs, ys = {}, {}
	local seeds: { number } = {}
	for seed in a do
		table.insert(seeds, seed)
	end
	table.sort(seeds)
	for _, seed in seeds do
		local ra, rb = a[seed], b[seed]
		if rb and ra.n > 0 and rb.n > 0 then
			table.insert(xs, ra.w / ra.n)
			table.insert(ys, rb.w / rb.n)
		end
	end
	local m = #xs
	if m < 2 then
		return nil
	end
	local mx, my, md = 0, 0, 0
	for i = 1, m do
		mx += xs[i] / m
		my += ys[i] / m
		md += (xs[i] - ys[i]) / m
	end
	local sxx, syy, sxy, sdd = 0, 0, 0, 0
	for i = 1, m do
		local dx, dy = xs[i] - mx, ys[i] - my
		sxx += dx * dx
		syy += dy * dy
		sxy += dx * dy
		local dd = (xs[i] - ys[i]) - md
		sdd += dd * dd
	end
	local r = if sxx > 0 and syy > 0 then sxy / math.sqrt(sxx * syy) else nil
	return { r = r, sdDiff = math.sqrt(sdd / (m - 1)), seeds = m }
end

-- T-160 item 6 (N4, handbook 05): every ratio's denominator, so a moved ratio can be told from a moved denominator.
-- `key` = the metric whose `n` it is (dig and kill share attacks).
export type Denominator = { label: string, key: string }
PhaseSweep.DENOMINATORS = table.freeze({
	table.freeze({ label = "rallies", key = "sideOut" }),
	table.freeze({ label = "first-ball receptions", key = "firstBall" }),
	table.freeze({ label = "attacks", key = "dig" }),
	table.freeze({ label = "passes", key = "pass" }),
} :: { Denominator })
-- N4: a denominator that moves by more than this share (|this - base| / base) between two arms means the ratio moved
-- for another reason (more attacks, shorter rallies): investigate before accepting the ratio's difference.
PhaseSweep.DENOM_SHIFT_WARN = 0.05

-- Each denominator summed over every unit (all phases).
function PhaseSweep.denominatorTotals(units: { Unit }): { [string]: number }
	local t: { [string]: number } = {}
	for _, d in PhaseSweep.DENOMINATORS do
		local sum = 0
		for _, u in units do
			sum += u.m[d.key].n
		end
		t[d.key] = sum
	end
	return t
end

export type DenomShift = {
	label: string,
	this: number,
	base: number,
	shift: number?, -- (this - base) / base; nil when base is 0
	warn: boolean, -- |shift| > DENOM_SHIFT_WARN, or base 0 and this > 0
}

-- The arms' denominators over the (seed, phase) units both arms have (the units the paired difference uses), and their
-- relative shift, in DENOMINATORS order.
function PhaseSweep.denominatorShifts(this: { Unit }, base: { Unit }): { DenomShift }
	local inBase: { [string]: boolean } = {}
	local inThis: { [string]: boolean } = {}
	for _, u in base do
		inBase[`{u.seed}/{u.phase}`] = true
	end
	for _, u in this do
		inThis[`{u.seed}/{u.phase}`] = true
	end
	local a: { Unit }, b: { Unit } = {}, {}
	for _, u in this do
		if inBase[`{u.seed}/{u.phase}`] then
			table.insert(a, u)
		end
	end
	for _, u in base do
		if inThis[`{u.seed}/{u.phase}`] then
			table.insert(b, u)
		end
	end
	local ta, tb = PhaseSweep.denominatorTotals(a), PhaseSweep.denominatorTotals(b)
	local out: { DenomShift } = {}
	for _, d in PhaseSweep.DENOMINATORS do
		local x, y = ta[d.key], tb[d.key]
		local shift = if y > 0 then (x - y) / y else nil
		table.insert(out, {
			label = d.label,
			this = x,
			base = y,
			shift = shift,
			warn = if shift then math.abs(shift) > PhaseSweep.DENOM_SHIFT_WARN else x > 0,
		})
	end
	return out
end

local function fmt(v: number?, scale: number): string
	if v == nil then
		return "-"
	end
	return if scale == 100 then string.format("%.1f", 100 * v) else string.format("%.3f", v)
end

-- The report lines. `hashes[k + 1]` = phase k's report hash; `base` = the --against sweep's units (or nil).
function PhaseSweep.report(
	units: { Unit },
	n: number,
	fps: number,
	hashes: { string },
	base: { Unit }?,
	baseLabel: string?
): { string }
	local seeds: { [number]: boolean } = {}
	local count = 0
	for _, u in units do
		if not seeds[u.seed] then
			seeds[u.seed] = true
			count += 1
		end
	end
	local head = { "metric" }
	for k = 0, n - 1 do
		table.insert(head, if k == 0 then "phase 0" else string.format("%d/%d fr", k, n))
	end
	table.insert(head, "MEAN")
	table.insert(head, "spread")
	local lines = {
		`phase sweep (A-088): {count} seeds x {n} phases (grid offset k / ({n} x {fps} fps)); balance numbers = the MEAN column`,
		"phase report hashes: " .. table.concat(hashes, " / ") .. "  (phase 0 = the plain sweep's hash)",
		table.concat(head, " | "),
	}
	for _, metric in PhaseSweep.METRICS do
		local row = PhaseSweep.phaseRow(units, metric.key, n)
		local cells = { metric.label .. (if metric.scale == 100 then " %" else "") }
		for k = 1, n do
			table.insert(cells, fmt(row.perPhase[k], metric.scale))
		end
		table.insert(cells, fmt(row.mean, metric.scale))
		table.insert(cells, fmt(row.spread, metric.scale))
		table.insert(lines, table.concat(cells, " | "))
	end
	local totals = PhaseSweep.denominatorTotals(units)
	local parts: { string } = {}
	for _, d in PhaseSweep.DENOMINATORS do
		table.insert(parts, `{d.label} {totals[d.key]}`)
	end
	table.insert(lines, "denominators (all phases): " .. table.concat(parts, ", "))
	local mismatch = if base then PhaseSweep.crnMismatch(units, base) else nil
	if base and mismatch then
		table.insert(lines, "")
		table.insert(lines, `no paired difference vs {baseLabel or "--against"}: {mismatch}`)
	elseif base then
		table.insert(lines, "")
		table.insert(
			lines,
			`paired difference vs {baseLabel or "--against"} (this - that; same seed x phase; 95 % CI clustered by seed, t on seeds - 1 df):`
		)
		for _, metric in PhaseSweep.METRICS do
			local diff, why = PhaseSweep.pairedDiff(units, base, metric.key, n)
			local unit = if metric.scale == 100 then " pts" else ""
			if diff then
				local sb = PhaseSweep.phaseRow(base, metric.key, n)
				table.insert(
					lines,
					string.format(
						"  %s: %s -> %s  diff %s%s  95 %% CI [%s, %s]  (%d seeds)%s",
						metric.label,
						fmt(sb.mean, metric.scale),
						fmt(PhaseSweep.phaseRow(units, metric.key, n).mean, metric.scale),
						(if diff.d >= 0 then "+" else "") .. fmt(diff.d, metric.scale),
						unit,
						fmt(diff.lo, metric.scale),
						fmt(diff.hi, metric.scale),
						diff.seeds,
						if diff.lo > 0 or diff.hi < 0 then "  *" else ""
					)
				)
			else
				table.insert(lines, `  {metric.label}: no comparison ({why})`)
			end
		end
		table.insert(lines, "  (* = the CI excludes 0)")
		-- T-160 item 6 (N4): the denominators of both arms and their shift.
		local shifts = PhaseSweep.denominatorShifts(units, base)
		local moved: { string } = {}
		table.insert(
			lines,
			`denominators (N4; both arms over the paired units, all phases; a shift above {math.floor(
				100 * PhaseSweep.DENOM_SHIFT_WARN + 0.5
			)} % = the ratio moved for another reason):`
		)
		for _, s in shifts do
			local pct = if s.shift then string.format("%+.1f %%", 100 * s.shift) else "base 0"
			table.insert(
				lines,
				string.format(
					"  %s: %d -> %d  (%s)%s",
					s.label,
					s.base,
					s.this,
					pct,
					if s.warn then "  !!" else ""
				)
			)
			if s.warn then
				table.insert(moved, `{s.label} {pct}`)
			end
		end
		if #moved > 0 then
			table.insert(
				lines,
				`WARN denominators moved: {table.concat(moved, ", ")}: investigate before accepting a ratio difference (N4)`
			)
		end
		table.insert(
			lines,
			`per-seed arm correlation (CRN {if units[1] and units[1].crn then "on" else "off"}; r of the two arms' per-seed ratios, SD of the per-seed difference):`
		)
		for _, metric in PhaseSweep.METRICS do
			local c = PhaseSweep.armCorrelation(units, base, metric.key)
			if c then
				table.insert(
					lines,
					string.format(
						"  %s: r %s  SD diff %s%s  (%d seeds)",
						metric.label,
						if c.r then string.format("%+.2f", c.r) else "-",
						fmt(c.sdDiff, metric.scale),
						if metric.scale == 100 then " pts" else "",
						c.seeds
					)
				)
			else
				table.insert(lines, `  {metric.label}: -`)
			end
		end
	end
	return lines
end

return PhaseSweep
