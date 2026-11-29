--!strict
-- T-108 part 2 (spec 3): paired evaluation of a candidate against the champion (a test / tool helper, not shipped).
--
-- Both play the identical situations (MatchSim's CRN streams, the same drill seeds), so the score difference per seed is
-- the measurement. A per-seed difference cancels most of the situation's own noise (a hard drill is hard for both).
--
-- Sequential test: look after every `batch` seeds, up to `cap`, and stop as soon as the CI of the mean difference excludes 0.
-- Looking K times at a plain 95 % CI would reject "no difference" far more often than 5 %. So each look uses the Pocock
-- constant for K equally spaced looks: two-sided alpha 0.05 over the whole run (Pocock 1977). Pocock's constants assume a
-- known variance. Here the sd is estimated, so each look converts the constant to the Student t quantile at the same tail
-- level with n - 1 degrees of freedom (Paired.tBound). With the plain constant, 5 looks of 10 seeds decided 8.7 % of
-- no-difference runs. The reported CI uses the same bound.

local Paired = {}

-- Pocock's two-sided 0.05 boundaries for K = 1..10 equally spaced looks.
Paired.POCOCK = { 1.960, 2.178, 2.289, 2.361, 2.413, 2.453, 2.485, 2.512, 2.535, 2.555 }

-- The Student t quantile with `df` degrees of freedom at the tail level of the standard normal quantile `z` (the
-- Cornish-Fisher expansion, Abramowitz & Stegun 26.7.5; vs the t table: within 0.03 for df >= 4, 0.001 for df >= 9 at z 1.96).
function Paired.tBound(z: number, df: number): number
	assert(df >= 1, "Paired.tBound: df >= 1")
	local z2 = z * z
	local g1 = (z2 + 1) * z / 4
	local g2 = ((5 * z2 + 16) * z2 + 3) * z / 96
	local g3 = (((3 * z2 + 19) * z2 + 17) * z2 - 15) * z / 384
	return z + g1 / df + g2 / df ^ 2 + g3 / df ^ 3
end

export type Summary = {
	n: number,
	mean: number,
	sd: number, -- the sample standard deviation (n - 1); 0 for n < 2
	se: number,
	lo: number,
	hi: number,
}

-- Mean, sd, se and the mean's CI at `z` (default 1.96) of a list of per-seed differences (candidate - champion).
function Paired.summary(diffs: { number }, z: number?): Summary
	local n = #diffs
	assert(n > 0, "Paired.summary: no differences")
	local sum = 0
	for _, d in diffs do
		assert(d == d and math.abs(d) ~= math.huge, "Paired.summary: a non-finite difference")
		sum += d
	end
	local mean = sum / n
	local ss = 0
	for _, d in diffs do
		ss += (d - mean) ^ 2
	end
	local sd = if n > 1 then math.sqrt(ss / (n - 1)) else 0
	local se = sd / math.sqrt(n)
	local zz = z or 1.96
	return { n = n, mean = mean, sd = sd, se = se, lo = mean - zz * se, hi = mean + zz * se }
end

export type Decision = "better" | "worse" | "undecided"

export type Result = Summary & {
	decision: Decision, -- better: the CI is above 0; worse: below 0; undecided: it holds 0 at the cap
	looks: number, -- how many looks were taken
	z: number, -- the normal boundary of every look (Pocock); the last look's bound is tBound(z, n - 1)
	diffs: { number },
}

export type SequentialOpts = {
	batch: number, -- seeds per look (>= 5)
	cap: number, -- the most seeds (a multiple of batch gives equal looks; at most 10 looks)
}

-- Runs `diff(i)` (i = 1, 2, ...: the i-th seed's candidate - champion score) in batches, and stops at the first look whose CI
-- excludes 0, or at the cap.
function Paired.sequential(diff: (i: number) -> number, opts: SequentialOpts): Result
	local batch, cap = opts.batch, opts.cap
	assert(batch >= 5 and batch % 1 == 0, "Paired.sequential: batch must be a whole number >= 5")
	assert(cap >= batch and cap % 1 == 0, "Paired.sequential: cap must be a whole number >= batch")
	local k = math.ceil(cap / batch)
	local z = Paired.POCOCK[k]
	assert(z, `Paired.sequential: {k} looks; at most {#Paired.POCOCK} (raise batch)`)
	local diffs: { number } = {}
	local looks = 0
	local s: Summary
	local decision: Decision = "undecided"
	repeat
		local upto = math.min(#diffs + batch, cap)
		for i = #diffs + 1, upto do
			diffs[i] = diff(i)
		end
		looks += 1
		s = Paired.summary(diffs, Paired.tBound(z, #diffs - 1))
		if s.lo > 0 then
			decision = "better"
		elseif s.hi < 0 then
			decision = "worse"
		end
	until decision ~= "undecided" or #diffs >= cap
	return {
		n = s.n,
		mean = s.mean,
		sd = s.sd,
		se = s.se,
		lo = s.lo,
		hi = s.hi,
		decision = decision,
		looks = looks,
		z = z,
		diffs = diffs,
	}
end

return Paired
