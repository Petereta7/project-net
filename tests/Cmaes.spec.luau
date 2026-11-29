--!strict
-- Cmaes (T-108 part 1): the optimiser reaches the optimum of known convex functions inside the unit box, is seeded,
-- and a run resumed from a JSON copy of its state equals the uninterrupted run.

local serde = require("@lune/serde")
local Cmaes = require("./Cmaes")
local expect = require("./expect")

type Fn = ({ number }) -> number

local function run(es: Cmaes.State, f: Fn, generations: number)
	for _ = 1, generations do
		local xs = Cmaes.ask(es)
		local fs = table.create(#xs)
		for k, x in xs do
			fs[k] = f(x)
		end
		Cmaes.tell(es, xs, fs)
	end
end

local function sphere(target: { number }): Fn
	return function(x)
		local s = 0
		for i, t in target do
			s += (x[i] - t) ^ 2
		end
		return s
	end
end

-- A rotated, ill-conditioned ellipsoid (condition 1e4) centred inside the box.
local function rotatedEllipsoid(n: number, centre: { number }): Fn
	return function(x)
		local s = 0
		for i = 1, n do
			local y = 0
			for j = 1, i do
				y += x[j] - centre[j]
			end
			s += 10 ^ (4 * (i - 1) / math.max(n - 1, 1)) * y * y
		end
		return s
	end
end

return function(test)
	test("reaches the optimum of a 5-D sphere inside the box", function()
		local target = { 0.3, 0.7, 0.15, 0.9, 0.5 }
		local es = Cmaes.new({ n = 5, seed = 7 })
		run(es, sphere(target), 150)
		local best = es.best :: { number }
		for i, t in target do
			expect.near(best[i], t, 1e-4, `coord {i}`)
		end
		expect.truthy((es.bestF :: number) < 1e-8, `bestF {es.bestF}`)
	end)

	test("reaches the optimum of a rotated ill-conditioned 4-D ellipsoid", function()
		local centre = { 0.6, 0.4, 0.55, 0.35 }
		local es = Cmaes.new({ n = 4, seed = 11 })
		run(es, rotatedEllipsoid(4, centre), 300)
		local best = es.best :: { number }
		for i, c in centre do
			expect.near(best[i], c, 1e-3, `coord {i}`)
		end
	end)

	test("finds an optimum on the wall of the box (mirrored sampling)", function()
		local target = { 1, 0, 0.5 }
		local es = Cmaes.new({ n = 3, seed = 3 })
		run(es, sphere(target), 150)
		local best = es.best :: { number }
		for i, t in target do
			expect.near(best[i], t, 1e-3, `coord {i}`)
		end
	end)

	test("every asked point is inside [0, 1]^n", function()
		local es = Cmaes.new({ n = 3, seed = 5, sigma = 1, mean = { 0.95, 0.05, 0.5 } })
		for _ = 1, 20 do
			local xs = Cmaes.ask(es)
			local fs = {}
			for k, x in xs do
				for _, v in x do
					expect.truthy(v >= 0 and v <= 1, `out of box {v}`)
				end
				fs[k] = sphere({ 0.5, 0.5, 0.5 })(x)
			end
			Cmaes.tell(es, xs, fs)
		end
	end)

	test("same seed = same run; another seed differs", function()
		local f = sphere({ 0.2, 0.8 })
		local a = Cmaes.new({ n = 2, seed = 42 })
		local b = Cmaes.new({ n = 2, seed = 42 })
		local c = Cmaes.new({ n = 2, seed = 43 })
		run(a, f, 10)
		run(b, f, 10)
		run(c, f, 10)
		expect.equal(serde.encode("json", a), serde.encode("json", b))
		expect.truthy(serde.encode("json", a) ~= serde.encode("json", c), "seeds 42 / 43 gave the same run")
	end)

	test("resume from a JSON copy of the state equals the uninterrupted run", function()
		local f = rotatedEllipsoid(3, { 0.3, 0.6, 0.5 })
		local whole = Cmaes.new({ n = 3, seed = 9 })
		run(whole, f, 40)
		local first = Cmaes.new({ n = 3, seed = 9 })
		run(first, f, 17)
		local resumed = Cmaes.fromData(serde.decode("json", serde.encode("json", Cmaes.toData(first))))
		run(resumed, f, 23)
		expect.equal(serde.encode("json", resumed), serde.encode("json", whole))
	end)

	test("tell refuses a wrong fitness count and NaN", function()
		local es = Cmaes.new({ n = 2, seed = 1 })
		local xs = Cmaes.ask(es)
		expect.throws(function()
			Cmaes.tell(es, xs, { 1 })
		end)
		local nan = {}
		for k = 1, #xs do
			nan[k] = if k == 2 then 0 / 0 else 1
		end
		expect.throws(function()
			Cmaes.tell(es, xs, nan)
		end)
	end)

	test("mirror folds into [0, 1]; eigen rebuilds a symmetric matrix", function()
		expect.near(Cmaes._mirror(1.2), 0.8)
		expect.near(Cmaes._mirror(-0.3), 0.3)
		expect.near(Cmaes._mirror(2.25), 0.25)
		expect.near(Cmaes._mirror(0.4), 0.4)
		local A = { { 4, 1, 0.5 }, { 1, 3, 0.2 }, { 0.5, 0.2, 2 } }
		local d, V = Cmaes._eigen(A, 3)
		for i = 1, 3 do
			for j = 1, 3 do
				local s = 0
				for k = 1, 3 do
					s += V[i][k] * d[k] * V[j][k]
				end
				expect.near(s, A[i][j], 1e-9, `A[{i}][{j}]`)
			end
		end
	end)
end
