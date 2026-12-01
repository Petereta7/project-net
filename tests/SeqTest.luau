--!strict
-- T-123 part 3 (tool helper, not shipped): the stopping rule of `tools/sim_sweep --early-stop`. Pure maths, no Config.
--
-- A phase-standard comparison (`--phases N --against <dir>`) runs its seeds in LOOKS of `LOOK_SIZE` sets (every phase of
-- each set), in the same seed order as a full run, so a stopped run is exactly a prefix of the full one. After look k of K
-- (K = matches / LOOK_SIZE, 6 for the 60 x set standard), for every metric declared up front on the command line:
--   * the paired difference d (this - baseline) and its clustered-by-seed SE come from PhaseSweep.pairedDiff (unchanged);
--   * looks 1 .. K-1: d / SE is compared with the O'Brien-Fleming boundary c_k = C sqrt(K / k) for K looks at two-sided
--     alpha / M (M = the number of declared metrics: Bonferroni), turned into a Student t boundary on (seeds - 1) df at the
--     same tail probability (the SE is estimated from few clusters early on). The repeated confidence interval (RCI) at
--     look k is d +- t_k SE (Jennison & Turnbull ch. 9). "differs" when the RCI excludes 0 (|d / SE| >= t_k); "same within
--     margin" when the RCI lies inside (-margin, +margin) (the equivalence / futility stop: two one-sided tests at alpha / 2
--     each, so it is no weaker than TOST at 5 %).
--   * look K: the same test with the LAST boundary z_K solved so that one metric's whole run (looks 1 .. K-1 at the
--     alpha / M boundaries, then z_K) has a null crossing probability of exactly alpha / M (`finalZ`; = the
--     O'Brien-Fleming boundary C(K, alpha / M)): 2.053 for one metric of 6 looks, 2.47 for three. So the family of M
--     metrics says "differs" for no real change in <= alpha of runs (10,000-run spec rows: 1 and 3 metrics). The plain
--     95 % CI of today's report (1.96) at the last look would push one metric's null rate to ~6 % (the interim looks
--     spend alpha too), above the task's 5.5 % cap. So a run that goes the distance can say "no verdict" where
--     today's report says "differs" only when |t| lies between the two bounds; the report prints both.
-- A metric keeps the first verdict it reaches. The run stops when every declared metric has one.
--
-- C(K, alpha) is computed by recursive numerical integration of the group-sequential null distribution (Armitage,
-- McPherson & Rowe 1969): `crossProb` is P(any |Z_k| >= c_k) under H0 for equally spaced looks. tests/SeqTest.spec checks
-- the engine against the published O'Brien-Fleming and Pocock constants (Jennison & Turnbull 2000, tables 2.1 / 2.3).
--
-- Every distribution function here (Phi, Student t) is computed from the regularised incomplete gamma / beta functions
-- (Numerical Recipes 6.1-6.4), accurate far into the tails the early boundaries need (look 1 of 6: p ~ 5e-7).

local SeqTest = {}

SeqTest.LOOK_SIZE = 10 -- sets per look (each set = one seed at every phase)
SeqTest.ALPHA = 0.05 -- two-sided, per decision family
SeqTest.MAX_LOOKS = 10

-- Published O'Brien-Fleming constants C_B(K, 0.05), K = 1 .. 10 (Jennison & Turnbull 2000, table 2.3).
SeqTest.OBF_05 = table.freeze({ 1.960, 1.977, 2.004, 2.024, 2.040, 2.053, 2.063, 2.072, 2.080, 2.087 })
-- Published Pocock constants C_P(K, 0.05), K = 1 .. 10 (ibid., table 2.1): a second check of the integration engine.
SeqTest.POCOCK_05 = table.freeze({ 1.960, 2.178, 2.289, 2.361, 2.413, 2.453, 2.485, 2.512, 2.535, 2.555 })

-- The default margins of `--early-stop default` (T-123 part 3: side-out +-1.5 points, kill / dig +-2 points).
SeqTest.DEFAULT_SPEC = "sideOut:1.5,kill:2,dig:2"

---------------------------------------------------------------------------------------------------------------------
-- Special functions
---------------------------------------------------------------------------------------------------------------------

local LANCZOS = {
	76.18009172947146,
	-86.50532032941677,
	24.01409824083091,
	-1.231739572450155,
	0.1208650973866179e-2,
	-0.5395239384953e-5,
}

-- log Gamma(x), x > 0 (Lanczos, |error| < 2e-10).
function SeqTest.lgamma(x: number): number
	local y = x
	local tmp = x + 5.5
	tmp -= (x + 0.5) * math.log(tmp)
	local ser = 1.000000000190015
	for j = 1, 6 do
		y += 1
		ser += LANCZOS[j] / y
	end
	return -tmp + math.log(2.5066282746310005 * ser / x)
end

local EPS = 1e-15
local FPMIN = 1e-300

-- Regularised upper incomplete gamma Q(a, x).
local function gammq(a: number, x: number): number
	if x <= 0 then
		return 1
	end
	local gln = SeqTest.lgamma(a)
	if x < a + 1 then
		-- series for P
		local ap, sum = a, 1 / a
		local del = sum
		for _ = 1, 1000 do
			ap += 1
			del *= x / ap
			sum += del
			if math.abs(del) < math.abs(sum) * EPS then
				break
			end
		end
		return 1 - sum * math.exp(-x + a * math.log(x) - gln)
	end
	-- continued fraction for Q (modified Lentz)
	local b = x + 1 - a
	local c = 1 / FPMIN
	local d = 1 / b
	local h = d
	for i = 1, 1000 do
		local an = -i * (i - a)
		b += 2
		d = an * d + b
		if math.abs(d) < FPMIN then
			d = FPMIN
		end
		c = b + an / c
		if math.abs(c) < FPMIN then
			c = FPMIN
		end
		d = 1 / d
		local del = d * c
		h *= del
		if math.abs(del - 1) < EPS then
			break
		end
	end
	return math.exp(-x + a * math.log(x) - gln) * h
end

-- Upper tail of the standard normal, 1 - Phi(z), accurate in the far tail.
function SeqTest.normUpper(z: number): number
	if z >= 0 then
		return 0.5 * gammq(0.5, z * z / 2)
	end
	return 1 - 0.5 * gammq(0.5, z * z / 2)
end

function SeqTest.normCdf(z: number): number
	return 1 - SeqTest.normUpper(z)
end

local INV_SQRT_2PI = 0.3989422804014327

function SeqTest.normPdf(z: number): number
	return INV_SQRT_2PI * math.exp(-0.5 * z * z)
end

-- z with normUpper(z) = q, 0 < q < 1 (bisection; 1e-12).
function SeqTest.normQuantileUpper(q: number): number
	assert(q > 0 and q < 1, "SeqTest.normQuantileUpper: 0 < q < 1")
	local lo, hi = -40, 40
	for _ = 1, 200 do
		local mid = (lo + hi) / 2
		if SeqTest.normUpper(mid) > q then
			lo = mid
		else
			hi = mid
		end
		if hi - lo < 1e-12 then
			break
		end
	end
	return (lo + hi) / 2
end

-- Continued fraction of the incomplete beta (modified Lentz).
local function betacf(a: number, b: number, x: number): number
	local qab, qap, qam = a + b, a + 1, a - 1
	local c = 1
	local d = 1 - qab * x / qap
	if math.abs(d) < FPMIN then
		d = FPMIN
	end
	d = 1 / d
	local h = d
	for m = 1, 1000 do
		local m2 = 2 * m
		local aa = m * (b - m) * x / ((qam + m2) * (a + m2))
		d = 1 + aa * d
		if math.abs(d) < FPMIN then
			d = FPMIN
		end
		c = 1 + aa / c
		if math.abs(c) < FPMIN then
			c = FPMIN
		end
		d = 1 / d
		h *= d * c
		aa = -(a + m) * (qab + m) * x / ((a + m2) * (qap + m2))
		d = 1 + aa * d
		if math.abs(d) < FPMIN then
			d = FPMIN
		end
		c = 1 + aa / c
		if math.abs(c) < FPMIN then
			c = FPMIN
		end
		d = 1 / d
		local del = d * c
		h *= del
		if math.abs(del - 1) < EPS then
			break
		end
	end
	return h
end

-- Regularised incomplete beta I_x(a, b).
function SeqTest.betai(a: number, b: number, x: number): number
	if x <= 0 then
		return 0
	elseif x >= 1 then
		return 1
	end
	local bt = math.exp(
		SeqTest.lgamma(a + b) - SeqTest.lgamma(a) - SeqTest.lgamma(b) + a * math.log(x) + b * math.log(1 - x)
	)
	if x < (a + 1) / (a + b + 2) then
		return bt * betacf(a, b, x) / a
	end
	return 1 - bt * betacf(b, a, 1 - x) / b
end

-- Upper tail of Student's t with df degrees of freedom: P(T > t).
function SeqTest.tUpper(t: number, df: number): number
	assert(df > 0, "SeqTest.tUpper: df > 0")
	local half = 0.5 * SeqTest.betai(df / 2, 0.5, df / (df + t * t))
	return if t >= 0 then half else 1 - half
end

-- t > 0 with tUpper(t, df) = q, 0 < q < 0.5 (bisection on a log scale; relative 1e-12).
function SeqTest.tQuantileUpper(q: number, df: number): number
	assert(q > 0 and q < 0.5, "SeqTest.tQuantileUpper: 0 < q < 0.5")
	local lo, hi = 0, 1
	while SeqTest.tUpper(hi, df) > q do
		lo = hi
		hi *= 2
		assert(hi < 1e12, "SeqTest.tQuantileUpper: no bound")
	end
	for _ = 1, 300 do
		local mid = (lo + hi) / 2
		if SeqTest.tUpper(mid, df) > q then
			lo = mid
		else
			hi = mid
		end
		if hi - lo < 1e-12 * hi then
			break
		end
	end
	return (lo + hi) / 2
end

---------------------------------------------------------------------------------------------------------------------
-- Group-sequential boundaries
---------------------------------------------------------------------------------------------------------------------

local GRID_STEP = 0.04 -- Simpson step on the score scale (S_k = Z_k sqrt(k)); the published-table spec rows hold to 3 decimals

-- Simpson nodes and weights on (-B, B).
local function grid(B: number): ({ number }, { number })
	local m = math.max(2, 2 * math.ceil(B / GRID_STEP))
	local h = 2 * B / m
	local xs, ws = table.create(m + 1), table.create(m + 1)
	for i = 0, m do
		xs[i + 1] = -B + i * h
		ws[i + 1] = (h / 3) * (if i == 0 or i == m then 1 elseif i % 2 == 1 then 4 else 2)
	end
	return xs, ws
end

-- P(|Z_k| >= z[k] for some k) under H0, for equally spaced looks k = 1 .. #z (Z_k = S_k / sqrt(k), S_k a sum of k
-- independent N(0, 1) steps). Recursive integration over the continuation region on the S scale.
function SeqTest.crossProb(z: { number }): number
	local K = #z
	local B1 = z[1]
	local total = 2 * SeqTest.normUpper(B1)
	if K == 1 then
		return total
	end
	local xs, ws = grid(B1)
	local f = table.create(#xs)
	for i, x in xs do
		f[i] = SeqTest.normPdf(x)
	end
	for k = 2, K do
		local B = z[k] * math.sqrt(k)
		-- exit at look k
		local exit = 0
		for i, u in xs do
			exit += ws[i] * f[i] * (SeqTest.normUpper(B - u) + SeqTest.normUpper(B + u))
		end
		total += exit
		if k == K then
			break
		end
		-- density of S_k on look k's continuation region
		local ys, vs = grid(B)
		local g = table.create(#ys)
		for j, y in ys do
			local acc = 0
			for i, u in xs do
				local dlt = y - u
				acc += ws[i] * f[i] * INV_SQRT_2PI * math.exp(-0.5 * dlt * dlt)
			end
			g[j] = acc
		end
		xs, ws, f = ys, vs, g
	end
	return total
end

local function solve(K: number, alpha: number, shape: (k: number, K: number) -> number): number
	local function crossing(c: number): number
		local z = table.create(K)
		for k = 1, K do
			z[k] = c * shape(k, K)
		end
		return SeqTest.crossProb(z)
	end
	local lo, hi = 1, 8
	for _ = 1, 60 do
		local mid = (lo + hi) / 2
		if crossing(mid) > alpha then
			lo = mid
		else
			hi = mid
		end
		if hi - lo < 1e-7 then
			break
		end
	end
	return (lo + hi) / 2
end

local obfCache: { [string]: number } = {}

-- The O'Brien-Fleming constant C(K, alpha): boundaries c_k = C sqrt(K / k) give a two-sided crossing probability alpha.
function SeqTest.obfConstant(K: number, alpha: number): number
	assert(K >= 1 and K <= SeqTest.MAX_LOOKS and K == math.floor(K), "SeqTest.obfConstant: K in 1..MAX_LOOKS")
	assert(alpha > 0 and alpha < 1, "SeqTest.obfConstant: 0 < alpha < 1")
	local id = string.format("%d/%.12g", K, alpha)
	local c = obfCache[id]
	if c == nil then
		c = solve(K, alpha, function(k: number, n: number): number
			return math.sqrt(n / k)
		end)
		obfCache[id] = c
	end
	return c :: number
end

-- The Pocock constant C(K, alpha) (flat boundaries); used only to check the engine against a second published table.
function SeqTest.pocockConstant(K: number, alpha: number): number
	return solve(K, alpha, function(_k: number, _n: number): number
		return 1
	end)
end

-- The z boundaries of K looks at two-sided alpha.
function SeqTest.obfBoundaries(K: number, alpha: number): { number }
	local C = SeqTest.obfConstant(K, alpha)
	local z = table.create(K)
	for k = 1, K do
		z[k] = C * math.sqrt(K / k)
	end
	return z
end

local finalCache: { [string]: number } = {}

-- The last look's z boundary: with looks 1 .. K-1 at the O'Brien-Fleming boundaries of K looks at alpha / m, the z_K that
-- makes one metric's null crossing probability over all K looks exactly alpha / m (Bonferroni over the m declared
-- metrics; it equals C(K, alpha / m), solved here from the run's own interim bounds). K = 1 -> the plain quantile.
function SeqTest.finalZ(K: number, m: number, alpha: number?): number
	local a = alpha or SeqTest.ALPHA
	local id = string.format("%d/%d/%.12g", K, m, a)
	local cached = finalCache[id]
	if cached then
		return cached
	end
	local interim = SeqTest.obfBoundaries(K, a / m)
	local z = table.create(K)
	for k = 1, K - 1 do
		z[k] = interim[k]
	end
	local lo, hi = 1, 8
	for _ = 1, 60 do
		local mid = (lo + hi) / 2
		z[K] = mid
		if SeqTest.crossProb(z) > a / m then
			lo = mid
		else
			hi = mid
		end
		if hi - lo < 1e-7 then
			break
		end
	end
	local v = (lo + hi) / 2
	finalCache[id] = v
	return v
end

-- Two-sided 95 % Student t quantile (the plain CI of today's report; exact, not PhaseSweep's table).
local t975Cache: { [number]: number } = {}

function SeqTest.t975(df: number): number
	local v = t975Cache[df]
	if v == nil then
		v = SeqTest.tQuantileUpper(0.025, df)
		t975Cache[df] = v
	end
	return v :: number
end

---------------------------------------------------------------------------------------------------------------------
-- Declared metrics
---------------------------------------------------------------------------------------------------------------------

-- Metric names accepted on the command line -> PhaseSweep.METRICS keys.
local NAMES: { [string]: string } = {
	sideOut = "sideOut",
	["side-out"] = "sideOut",
	sideout = "sideOut",
	so = "sideOut",
	firstBall = "firstBall",
	["first-ball"] = "firstBall",
	firstball = "firstBall",
	fb = "firstBall",
	dig = "dig",
	kill = "kill",
	pass = "pass",
}
-- Display scale per key (100 = percentage points, 1 = raw; PhaseSweep.METRICS' scale).
local SCALE: { [string]: number } = { sideOut = 100, firstBall = 100, dig = 100, kill = 100, pass = 1 }
local LABEL: { [string]: string } = {
	sideOut = "side-out",
	firstBall = "first-ball side-out",
	dig = "dig",
	kill = "kill",
	pass = "pass quality",
}

-- One declared metric: its PhaseSweep key, the margin as typed (points, or raw for pass) and as a ratio.
export type Spec = { key: string, margin: number, ratioMargin: number, label: string, scale: number }

-- "sideOut:1.5,kill:2" (or "default") -> specs in the order given; (nil, why) on a bad spec. Margins must be > 0;
-- each metric at most once.
function SeqTest.parseSpec(text: string): ({ Spec }?, string?)
	if text == "default" then
		text = SeqTest.DEFAULT_SPEC
	end
	local specs: { Spec } = {}
	local seen: { [string]: boolean } = {}
	for item in string.gmatch(text, "[^,]+") do
		local name, value = string.match(item, "^%s*([%w%-]+)%s*:%s*([%d%.]+)%s*$")
		if name == nil or value == nil then
			return nil, `--early-stop: '{item}' is not <metric>:<margin>`
		end
		local key = NAMES[name :: string]
		if key == nil then
			return nil, `--early-stop: unknown metric '{name}' (side-out, first-ball, dig, kill, pass)`
		end
		local m = tonumber(value)
		if m == nil or m <= 0 then
			return nil, `--early-stop: {name}'s margin must be a number > 0`
		end
		if seen[key] then
			return nil, `--early-stop: {name} declared twice`
		end
		seen[key] = true
		table.insert(specs, {
			key = key,
			margin = m :: number,
			ratioMargin = (m :: number) / SCALE[key],
			label = LABEL[key],
			scale = SCALE[key],
		})
	end
	if #specs == 0 then
		return nil, "--early-stop needs at least one <metric>:<margin>"
	end
	return specs, nil
end

---------------------------------------------------------------------------------------------------------------------
-- The decision at one look
---------------------------------------------------------------------------------------------------------------------

export type Verdict = "differs" | "same" | "differs+same" | "none"

export type Decision = {
	verdict: Verdict, -- "none" = go on (or, at the last look, no verdict)
	z: number, -- d / se (+-inf when se is 0 and d is not)
	bound: number, -- the |t| a "differs" needs at this look
	lo: number, -- the (repeated) confidence interval
	hi: number,
	final: boolean, -- the last look (bound = finalZ as t; plain = today's 95 % CI half-width factor, for the report)
	plain: number,
}

local boundCache: { [string]: number } = {}

-- The decision for one metric at look k of K with `m` declared metrics. d / se in ratio units, df = seeds - 1,
-- margin in ratio units.
function SeqTest.decide(
	d: number,
	se: number,
	df: number,
	k: number,
	K: number,
	m: number,
	margin: number
): Decision
	assert(k >= 1 and k <= K, "SeqTest.decide: 1 <= k <= K")
	local final = k == K
	local id = `{k}/{K}/{m}/{df}`
	local bound = boundCache[id]
	if bound == nil then
		if final then
			bound = SeqTest.tQuantileUpper(SeqTest.normUpper(SeqTest.finalZ(K, m)), df)
		else
			local zc = SeqTest.obfBoundaries(K, SeqTest.ALPHA / m)[k]
			bound = SeqTest.tQuantileUpper(SeqTest.normUpper(zc), df)
		end
		boundCache[id] = bound
	end
	local z = if se > 0 then d / se elseif d == 0 then 0 else (if d > 0 then math.huge else -math.huge)
	local b: number = bound :: number
	local lo, hi = d - b * se, d + b * se
	local differs = lo > 0 or hi < 0
	local same = lo > -margin and hi < margin
	local verdict: Verdict = if differs and same
		then "differs+same"
		elseif differs then "differs"
		elseif same then "same"
		else "none"
	return { verdict = verdict, z = z, bound = b, lo = lo, hi = hi, final = final, plain = SeqTest.t975(df) }
end

---------------------------------------------------------------------------------------------------------------------
-- Looks over paired units (PhaseSweep units)
---------------------------------------------------------------------------------------------------------------------

-- The paired difference of one metric over a prefix: { d, se, seeds } or (nil, why). Injected so this module needs no
-- PhaseSweep (PhaseSweep.pairedDiff in the tools; a stub in the spec's synthetic rows).
export type PairFn = (
	thisUnits: { any },
	baseUnits: { any },
	key: string
) -> ({ d: number, se: number, seeds: number }?, string?)

export type MetricRow = {
	spec: Spec,
	d: number?,
	decision: Decision?,
	why: string?, -- no comparison (e.g. fewer than 2 seeds)
	decidedAt: number?, -- the look this metric got its verdict (it keeps it)
}

export type LookState = {
	K: number,
	specs: { Spec },
	rows: { MetricRow },
	look: number, -- the last look evaluated
	sets: number, -- sets in that look's prefix
	stopped: boolean, -- every declared metric has a verdict (or the last look is done)
}

function SeqTest.newState(specs: { Spec }, K: number): LookState
	assert(K >= 1 and K <= SeqTest.MAX_LOOKS, "SeqTest.newState: K in 1..MAX_LOOKS")
	local rows: { MetricRow } = {}
	for _, s in specs do
		table.insert(rows, { spec = s })
	end
	return { K = K, specs = specs, rows = rows, look = 0, sets = 0, stopped = false }
end

-- Evaluate look k on the prefix units (both arms: the same `sets` seeds). Metrics with a verdict keep it; the others
-- get this look's decision. Returns state.stopped.
function SeqTest.evaluate(
	state: LookState,
	k: number,
	sets: number,
	thisUnits: { any },
	baseUnits: { any },
	pair: PairFn
): boolean
	assert(k == state.look + 1, "SeqTest.evaluate: looks in order")
	state.look = k
	state.sets = sets
	local all = true
	for _, row in state.rows do
		if row.decidedAt == nil then
			local diff, why = pair(thisUnits, baseUnits, row.spec.key)
			if diff then
				row.d = diff.d
				row.why = nil
				row.decision = SeqTest.decide(
					diff.d,
					diff.se,
					diff.seeds - 1,
					k,
					state.K,
					#state.specs,
					row.spec.ratioMargin
				)
				if (row.decision :: Decision).verdict ~= "none" then
					row.decidedAt = k
				end
			else
				row.why = why
				row.decision = nil
			end
			if row.decidedAt == nil then
				all = false
			end
		end
	end
	state.stopped = all or k == state.K
	return state.stopped
end

-- The seeds of look k (1-based) of a seed list in run order, and the prefix through look k.
function SeqTest.lookSeeds(seeds: { number }, lookSize: number, k: number): ({ number }, { number })
	local block, prefix = {}, {}
	for i, s in seeds do
		if i <= k * lookSize then
			table.insert(prefix, s)
			if i > (k - 1) * lookSize then
				table.insert(block, s)
			end
		end
	end
	return block, prefix
end

-- The number of looks of a run of `matches` sets: matches must be a multiple of lookSize, 2 .. MAX_LOOKS looks.
function SeqTest.looksOf(matches: number, lookSize: number): (number?, string?)
	if matches % lookSize ~= 0 then
		return nil, `--early-stop runs looks of {lookSize} sets: --matches must be a multiple of {lookSize}`
	end
	local K = matches // lookSize
	if K < 2 or K > SeqTest.MAX_LOOKS then
		return nil,
			`--early-stop needs 2..{SeqTest.MAX_LOOKS} looks of {lookSize} sets (--matches {2 * lookSize}..{SeqTest.MAX_LOOKS * lookSize})`
	end
	return K, nil
end

-- Keep only the units whose seed is in `seeds`.
function SeqTest.prefixUnits(units: { any }, seeds: { number }): { any }
	local keep: { [number]: boolean } = {}
	for _, s in seeds do
		keep[s] = true
	end
	local out = {}
	for _, u in units do
		if keep[u.seed] then
			table.insert(out, u)
		end
	end
	return out
end

-- Replay the rule over two finished sweeps (the replay check; also what sim_sweep does on a cache hit): look by look
-- on the prefixes, until it stops. `seeds` in run order.
function SeqTest.replay(
	thisUnits: { any },
	baseUnits: { any },
	seeds: { number },
	specs: { Spec },
	lookSize: number,
	pair: PairFn
): LookState
	local K = assert(SeqTest.looksOf(#seeds, lookSize))
	local state = SeqTest.newState(specs, K)
	for k = 1, K do
		local _, prefix = SeqTest.lookSeeds(seeds, lookSize, k)
		if
			SeqTest.evaluate(
				state,
				k,
				#prefix,
				SeqTest.prefixUnits(thisUnits, prefix),
				SeqTest.prefixUnits(baseUnits, prefix),
				pair
			)
		then
			break
		end
	end
	return state
end

---------------------------------------------------------------------------------------------------------------------
-- Report
---------------------------------------------------------------------------------------------------------------------

local function fmt(v: number, scale: number): string
	if v == math.huge then
		return "inf"
	elseif v == -math.huge then
		return "-inf"
	end
	return if scale == 100 then string.format("%.1f", 100 * v) else string.format("%.3f", v)
end

local function signed(v: number, scale: number): string
	return (if v >= 0 then "+" else "") .. fmt(v, scale)
end

local VERDICT_TEXT: { [string]: string } = {
	differs = "DIFFERS",
	same = "SAME within margin",
	["differs+same"] = "DIFFERS (but inside the margin)",
	none = "no verdict",
}

-- One line per metric for the look just evaluated (used for the running log and the report).
function SeqTest.lookLines(state: LookState): { string }
	local lines = {
		string.format("look %d of %d (%d sets):", state.look, state.K, state.sets),
	}
	for _, row in state.rows do
		local s = row.spec
		local unit = if s.scale == 100 then " pts" else ""
		if row.decidedAt ~= nil and row.decidedAt < state.look then
			table.insert(
				lines,
				`  {s.label}: {VERDICT_TEXT[(row.decision :: Decision).verdict]} at look {row.decidedAt} (kept)`
			)
		elseif row.decision then
			local dc = row.decision :: Decision
			table.insert(
				lines,
				string.format(
					"  %s: diff %s%s  %s [%s, %s]  |t| %s vs %s  margin +-%s%s -> %s",
					s.label,
					signed(row.d :: number, s.scale),
					unit,
					if dc.final then "final CI" else "RCI",
					fmt(dc.lo, s.scale),
					fmt(dc.hi, s.scale),
					if dc.z == math.huge or dc.z == -math.huge
						then "inf"
						else string.format("%.2f", math.abs(dc.z)),
					string.format("%.2f", dc.bound),
					tostring(s.margin),
					unit,
					if dc.verdict == "none" and not dc.final then "go on" else VERDICT_TEXT[dc.verdict]
				)
					.. (
						if dc.final
							then string.format(
								" (today's plain 95 %% CI: |t| >= %.2f -> %s)",
								dc.plain,
								if math.abs(dc.z) >= dc.plain then "excludes 0" else "spans 0"
							)
							else ""
					)
			)
		else
			table.insert(lines, `  {s.label}: no comparison ({row.why or "?"})`)
		end
	end
	return lines
end

-- The head and verdict block of an --early-stop report.
function SeqTest.report(state: LookState, lookSize: number, phases: number, history: { string }): { string }
	local K = state.K
	local m = #state.specs
	local zs = SeqTest.obfBoundaries(K, SeqTest.ALPHA / m)
	local zText = {}
	for k = 1, K - 1 do
		table.insert(zText, string.format("%.3f", zs[k]))
	end
	local declared = {}
	for _, s in state.specs do
		table.insert(declared, `{s.label} +-{s.margin}{if s.scale == 100 then " pts" else ""}`)
	end
	local lines = {
		`early stop (T-123 part 3, tests/SeqTest): looks of {lookSize} sets x {phases} phases, at most {K} looks ({K * lookSize} sets); declared: {table.concat(
			declared,
			", "
		)}`,
		string.format(
			"  looks 1-%d: O'Brien-Fleming, two-sided alpha %.3g / %d metric(s) (C = %.4f; z bounds %s); look %d: z %.3f (the rest of alpha %.3g / %d per metric); all as t on seeds - 1 df. same = the CI inside +-margin",
			K - 1,
			SeqTest.ALPHA,
			m,
			SeqTest.obfConstant(K, SeqTest.ALPHA / m),
			table.concat(zText, " / "),
			K,
			SeqTest.finalZ(K, m),
			SeqTest.ALPHA,
			m
		),
	}
	local verdicts = {}
	for _, row in state.rows do
		local s = row.spec
		local unit = if s.scale == 100 then " pts" else ""
		if row.decision then
			local dc = row.decision :: Decision
			table.insert(
				verdicts,
				string.format(
					"%s %s (diff %s%s, %s [%s, %s], look %s)",
					s.label,
					VERDICT_TEXT[dc.verdict],
					signed(row.d :: number, s.scale),
					unit,
					if dc.final then "final CI" else "RCI",
					fmt(dc.lo, s.scale),
					fmt(dc.hi, s.scale),
					tostring(row.decidedAt or state.look)
				)
			)
		else
			table.insert(verdicts, `{s.label} no comparison ({row.why or "?"})`)
		end
	end
	local allDecided = true
	for _, row in state.rows do
		if row.decidedAt == nil then
			allDecided = false
		end
	end
	table.insert(
		lines,
		string.format(
			"EARLY STOP VERDICT: %s at look %d of %d (%d of %d sets): %s",
			if state.look < K then "STOPPED" elseif allDecided then "decided" else "ran the distance",
			state.look,
			K,
			state.sets,
			K * lookSize,
			table.concat(verdicts, "; ")
		)
	)
	table.insert(
		lines,
		"  (the table below is the stopped prefix; metrics not declared are shown for information, not corrected)"
	)
	for _, h in history do
		table.insert(lines, h)
	end
	return lines
end

return SeqTest
