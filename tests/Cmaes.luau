--!strict
-- Cmaes (T-108 part 1): a pure, seeded CMA-ES (Hansen's (mu/mu_w, lambda) tutorial version, full covariance) over the
-- unit box [0, 1]^n. It minimises; pass -fitness to maximise. Tools / tests only.
--
--   local es = Cmaes.new({ n = 3, mean = {..}?, sigma = 0.3?, lambda = nil?, seed = 1 })
--   local xs = Cmaes.ask(es)            -- lambda points, each inside [0, 1]^n (mirrored at the walls)
--   Cmaes.tell(es, xs, fitnesses)       -- fitnesses[i] for xs[i]; lower = better
--   es.best / es.bestF / es.generation
--
-- The state is plain data (finite numbers and arrays; the rng is one integer). Cmaes.toData(es) turns every number into
-- its exact "%.17g" string (a JSON encoder's float printing isn't guaranteed to round-trip the last bit) and
-- Cmaes.fromData(t) reads it back, so `.cache/tune/<run>` saves toData as JSON and a resumed run equals an
-- uninterrupted one (Cmaes.spec checks a JSON round-trip mid-run).
-- Box handling: a sample outside [0, 1] is mirrored back in; the update uses the mirrored point, so the
-- distribution learns from what was really evaluated.

local Cmaes = {}

export type State = {
	n: number,
	lambda: number,
	mu: number,
	weights: { number },
	mueff: number,
	cc: number,
	cs: number,
	c1: number,
	cmu: number,
	damps: number,
	chiN: number,
	mean: { number },
	sigma: number,
	C: { { number } },
	B: { { number } },
	D: { number },
	pc: { number },
	ps: { number },
	generation: number,
	rng: number,
	spare: number?,
	pending: { { number } }?,
	best: { number }?,
	bestF: number?,
}

export type Options = {
	n: number,
	mean: { number }?,
	sigma: number?,
	lambda: number?,
	seed: number,
}

-- Park–Miller minimal standard (exact in doubles: 48271 * (2^31 - 1) < 2^53).
local M = 2147483647

local function nextUniform(es: State): number
	es.rng = (es.rng * 48271) % M
	return es.rng / M
end

local function nextNormal(es: State): number
	local spare = es.spare
	if spare ~= nil then
		es.spare = nil
		return spare
	end
	local u1 = nextUniform(es)
	local u2 = nextUniform(es)
	local r = math.sqrt(-2 * math.log(u1))
	es.spare = r * math.sin(2 * math.pi * u2)
	return r * math.cos(2 * math.pi * u2)
end

local function identity(n: number): { { number } }
	local m = table.create(n)
	for i = 1, n do
		local row = table.create(n, 0)
		row[i] = 1
		m[i] = row
	end
	return m
end

-- Cyclic Jacobi eigen-decomposition of a symmetric matrix: returns (eigenvalues, eigenvector columns).
local function eigen(A: { { number } }, n: number): ({ number }, { { number } })
	local a = table.create(n)
	for i = 1, n do
		a[i] = table.clone(A[i])
	end
	local v = identity(n)
	for _ = 1, 100 do
		local off = 0
		for i = 1, n - 1 do
			for j = i + 1, n do
				off += a[i][j] * a[i][j]
			end
		end
		if off < 1e-30 then
			break
		end
		for p = 1, n - 1 do
			for q = p + 1, n do
				local apq = a[p][q]
				if math.abs(apq) > 1e-300 then
					local theta = (a[q][q] - a[p][p]) / (2 * apq)
					local t = (if theta >= 0 then 1 else -1)
						/ (math.abs(theta) + math.sqrt(theta * theta + 1))
					local c = 1 / math.sqrt(t * t + 1)
					local s = t * c
					for k = 1, n do
						local akp, akq = a[k][p], a[k][q]
						a[k][p] = c * akp - s * akq
						a[k][q] = s * akp + c * akq
					end
					for k = 1, n do
						local apk, aqk = a[p][k], a[q][k]
						a[p][k] = c * apk - s * aqk
						a[q][k] = s * apk + c * aqk
					end
					for k = 1, n do
						local vkp, vkq = v[k][p], v[k][q]
						v[k][p] = c * vkp - s * vkq
						v[k][q] = s * vkp + c * vkq
					end
				end
			end
		end
	end
	local d = table.create(n)
	for i = 1, n do
		d[i] = a[i][i]
	end
	return d, v
end

local function mirror(x: number): number
	-- Fold onto [0, 2) then reflect (period 2).
	local y = x % 2
	return if y > 1 then 2 - y else y
end

function Cmaes.new(opts: Options): State
	local n = opts.n
	assert(n >= 1 and n % 1 == 0, "Cmaes.new: n must be a positive integer")
	local lambda = opts.lambda or (4 + math.floor(3 * math.log(n)))
	assert(lambda >= 2, "Cmaes.new: lambda must be >= 2")
	local mu = math.floor(lambda / 2)
	local weights = table.create(mu)
	local sum = 0
	for i = 1, mu do
		weights[i] = math.log(mu + 0.5) - math.log(i)
		sum += weights[i]
	end
	local sumSq = 0
	for i = 1, mu do
		weights[i] /= sum
		sumSq += weights[i] * weights[i]
	end
	local mueff = 1 / sumSq
	local cc = (4 + mueff / n) / (n + 4 + 2 * mueff / n)
	local cs = (mueff + 2) / (n + mueff + 5)
	local c1 = 2 / ((n + 1.3) ^ 2 + mueff)
	local cmu = math.min(1 - c1, 2 * (mueff - 2 + 1 / mueff) / ((n + 2) ^ 2 + mueff))
	local damps = 1 + 2 * math.max(0, math.sqrt((mueff - 1) / (n + 1)) - 1) + cs
	local mean = table.create(n, 0.5)
	if opts.mean then
		assert(#opts.mean == n, "Cmaes.new: mean has the wrong length")
		for i = 1, n do
			mean[i] = math.clamp(opts.mean[i], 0, 1)
		end
	end
	local seed = math.floor(opts.seed) % M
	if seed <= 0 then
		seed += M - 1
	end
	return {
		n = n,
		lambda = lambda,
		mu = mu,
		weights = weights,
		mueff = mueff,
		cc = cc,
		cs = cs,
		c1 = c1,
		cmu = cmu,
		damps = damps,
		chiN = math.sqrt(n) * (1 - 1 / (4 * n) + 1 / (21 * n * n)),
		mean = mean,
		sigma = opts.sigma or 0.3,
		C = identity(n),
		B = identity(n),
		D = table.create(n, 1),
		pc = table.create(n, 0),
		ps = table.create(n, 0),
		generation = 0,
		rng = seed,
		spare = nil,
		pending = nil,
		best = nil,
		bestF = nil,
	}
end

function Cmaes.ask(es: State): { { number } }
	local n = es.n
	local xs = table.create(es.lambda)
	for k = 1, es.lambda do
		local z = table.create(n)
		for i = 1, n do
			z[i] = nextNormal(es) * es.D[i]
		end
		local x = table.create(n)
		for i = 1, n do
			local y = 0
			for j = 1, n do
				y += es.B[i][j] * z[j]
			end
			x[i] = mirror(es.mean[i] + es.sigma * y)
		end
		xs[k] = x
	end
	es.pending = xs
	return xs
end

function Cmaes.tell(es: State, xs: { { number } }, fitness: { number })
	local n, lambda, mu = es.n, es.lambda, es.mu
	assert(#xs == lambda and #fitness == lambda, "Cmaes.tell: wants one fitness per asked point")
	for k = 1, lambda do
		local f = fitness[k]
		assert(type(f) == "number" and f == f, "Cmaes.tell: fitness must be a number (not NaN)")
	end
	local order = table.create(lambda)
	for k = 1, lambda do
		order[k] = k
	end
	-- Stable: ties keep ask order, so a run is reproducible.
	table.sort(order, function(a, b)
		if fitness[a] ~= fitness[b] then
			return fitness[a] < fitness[b]
		end
		return a < b
	end)
	local bestF = es.bestF
	if bestF == nil or fitness[order[1]] < bestF then
		es.bestF = fitness[order[1]]
		es.best = table.clone(xs[order[1]])
	end

	local old = es.mean
	local sigma = es.sigma
	local mean = table.create(n, 0)
	local ys = table.create(mu)
	for r = 1, mu do
		local x = xs[order[r]]
		local y = table.create(n)
		for i = 1, n do
			mean[i] += es.weights[r] * x[i]
			y[i] = (x[i] - old[i]) / sigma
		end
		ys[r] = y
	end
	local yw = table.create(n)
	for i = 1, n do
		yw[i] = (mean[i] - old[i]) / sigma
	end

	-- C^(-1/2) yw = B D^-1 B^T yw
	local bt = table.create(n)
	for j = 1, n do
		local s = 0
		for i = 1, n do
			s += es.B[i][j] * yw[i]
		end
		bt[j] = s / es.D[j]
	end
	local csFactor = math.sqrt(es.cs * (2 - es.cs) * es.mueff)
	local psNorm2 = 0
	for i = 1, n do
		local s = 0
		for j = 1, n do
			s += es.B[i][j] * bt[j]
		end
		es.ps[i] = (1 - es.cs) * es.ps[i] + csFactor * s
		psNorm2 += es.ps[i] * es.ps[i]
	end
	local psNorm = math.sqrt(psNorm2)
	local g = es.generation + 1
	local hsig = psNorm / math.sqrt(1 - (1 - es.cs) ^ (2 * g)) / es.chiN < 1.4 + 2 / (n + 1)
	local ccFactor = math.sqrt(es.cc * (2 - es.cc) * es.mueff)
	for i = 1, n do
		es.pc[i] = (1 - es.cc) * es.pc[i] + (if hsig then ccFactor * yw[i] else 0)
	end
	local c1, cmu = es.c1, es.cmu
	local dh = if hsig then 0 else es.cc * (2 - es.cc)
	for i = 1, n do
		for j = 1, i do
			local rankMu = 0
			for r = 1, mu do
				rankMu += es.weights[r] * ys[r][i] * ys[r][j]
			end
			local v = (1 - c1 - cmu) * es.C[i][j]
				+ c1 * (es.pc[i] * es.pc[j] + dh * es.C[i][j])
				+ cmu * rankMu
			es.C[i][j] = v
			es.C[j][i] = v
		end
	end
	es.sigma = sigma * math.exp((es.cs / es.damps) * (psNorm / es.chiN - 1))
	-- The box is the unit cube: a step wider than it only mirrors noise.
	es.sigma = math.min(es.sigma, 1)

	local d, B = eigen(es.C, n)
	for i = 1, n do
		d[i] = math.sqrt(math.max(d[i], 1e-20))
	end
	es.D = d
	es.B = B
	es.mean = mean
	es.generation = g
	es.pending = nil
end

local function encodeNumbers(v: any): any
	if type(v) == "number" then
		return string.format("%.17g", v)
	elseif type(v) == "table" then
		local out = {}
		for k, x in v do
			out[k] = encodeNumbers(x)
		end
		return out
	end
	return v
end

local function decodeNumbers(v: any): any
	if type(v) == "string" then
		local x = tonumber(v)
		assert(x ~= nil, `Cmaes.fromData: {v} is not a number`)
		return x
	elseif type(v) == "table" then
		local out = {}
		for k, x in v do
			out[k] = decodeNumbers(x)
		end
		return out
	end
	return v
end

function Cmaes.toData(es: State): { [string]: any }
	return encodeNumbers(es)
end

function Cmaes.fromData(t: { [string]: any }): State
	return decodeNumbers(t) :: State
end

Cmaes._mirror = mirror
Cmaes._eigen = eigen

return Cmaes
