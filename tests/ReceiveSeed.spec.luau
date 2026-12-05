--!strict
-- ReceiveSeed (T-193): a human's receive error is drawn from a per-rally seed + the player's accepted-receive count,
-- both sent in the owner's PlayerState, so the client's predicted receive matches the server's (no 0.1 s swerve).
--
-- Mutations (Coder C, T-193; each run against this spec, each fails the named row):
--   * the client predicts with a stale / other seed (unsynced)           -> "client and server agree" (the mutation row
--                                                                            below pins that it is caught)
--   * DrawReceiveError forgets the count (state.count += 1 dropped)      -> "a second receive in the rally ..."
--   * newRally keeps a used seed                                          -> "different rallies give different errors"
--   * newRally re-seeds an unused seed                                    -> "an unused seed survives the new rally"
--   * unit() drops the count term (error per seed only)                   -> "a second receive ..." + KS (per-seed run)
--   * mul32 done as a plain (a x b) % 2^32 (inexact past 2^53)            -> "mul32 is exact"
--   * errorDeg as u x maxError (one-sided)                                -> KS rows + "bounded"
--   * validSeed accepts a fraction / negative                             -> "untrusted payload" (dropping only the NaN
--                                                                            check is equivalent: NaN % 1 ~= 0 already)
--   * the client keeps error 0 / the server keeps rng for humans          -> "source"

local ReceiveSeed = require("../src/shared/ReceiveSeed")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local TWO32 = 4294967296

-- A deterministic nextInteger stub (an LCG), standing in for the server's Random:NextInteger.
local function lcg(seed: number): (number, number) -> number
	local x = seed
	return function(lo: number, hi: number): number
		x = (x * 1103515245 + 12345) % 2147483648
		return lo + x % (hi - lo + 1)
	end
end

-- Kolmogorov-Smirnov D of `xs` against the uniform CDF on [-m, m] (the old `(Random:NextNumber() x 2 - 1) x m`).
local function ksUniform(xs: { number }, m: number): number
	table.sort(xs)
	local n = #xs
	local d = 0
	for i, x in xs do
		local f = math.clamp((x + m) / (2 * m), 0, 1)
		d = math.max(d, math.abs(i / n - f), math.abs(f - (i - 1) / n))
	end
	return d
end

-- The client's view of the server's last PlayerState (what ActionController keeps).
local function payloadOf(state: ReceiveSeed.State): { receiveSeed: number, receiveCount: number }
	return { receiveSeed = state.seed, receiveCount = state.count }
end

return function(test)
	test("client and server agree for the same seed and count (error and the built receive path)", function()
		local nextInt = lcg(7)
		local incoming = Trajectory.new(Vector3.new(30, 20, 0), Vector3.new(-40, 0, 0), 1000, nil, 80)
		local aim = Vector3.new(0.8, 0.5, 0.1)
		for rally = 1, 50 do
			local server = ReceiveSeed.new(nextInt)
			for _ = 1, 3 do
				for _, charge in { 0, 0.3, 0.75 } do
					local max = TouchMath.receiveMaxErrorDegrees(charge)
					local sent = payloadOf(server) -- the client holds the last PlayerState
					local predicted = ReceiveSeed.predict(sent.receiveSeed, sent.receiveCount, max)
					local applied = ReceiveSeed.draw(server, max)
					expect.equal(predicted, applied, `rally {rally} charge {charge}: same bits`)
					local cli =
						TouchMath.buildReceive(incoming, 1000.5, Vector3.xAxis, aim, charge, predicted, 0.9)
					local srv =
						TouchMath.buildReceive(incoming, 1000.5, Vector3.xAxis, aim, charge, applied, 0.9)
					expect.truthy(cli.p0 == srv.p0 and cli.v0 == srv.v0, "same contact + launch: no swerve")
				end
			end
			ReceiveSeed.newRally(server, nextInt)
		end
	end)

	test("mutation: an unsynced seed (or a stale count) fails the agreement", function()
		local server = ReceiveSeed.new(lcg(11))
		local max = TouchMath.receiveMaxErrorDegrees(0)
		local stale = payloadOf(server)
		local differ = 0
		for i = 1, 200 do
			local other = ReceiveSeed.predict((stale.receiveSeed + i) % ReceiveSeed.MAX_SEED, 0, max)
			local applied = ReceiveSeed.errorDeg(server.seed, 0, max)
			if other ~= applied then
				differ += 1
			end
		end
		expect.equal(differ, 200, "another seed never reproduces the server's error")
		local first = ReceiveSeed.draw(server, max)
		local staleCount = ReceiveSeed.predict(stale.receiveSeed, stale.receiveCount, max) -- count not refreshed
		local second = ReceiveSeed.draw(server, max)
		expect.equal(staleCount, first, "the stale payload reproduces the first draw...")
		expect.truthy(staleCount ~= second, "...but not the second: the count must be sent")
	end)

	test("a second receive in the rally draws a new error (the count moves on)", function()
		local server = ReceiveSeed.new(lcg(3))
		local max = 22
		local seen: { [number]: boolean } = {}
		for i = 1, 20 do
			local e = ReceiveSeed.draw(server, max)
			expect.equal(seen[e], nil, `draw {i} is new`)
			seen[e] = true
		end
		expect.equal(server.count, 20, "20 accepted receives counted")
	end)

	test("different rallies give different errors; an unused seed survives the new rally", function()
		local nextInt = lcg(5)
		local server = ReceiveSeed.new(nextInt)
		local max = 22
		local unusedSeed = server.seed
		expect.equal(ReceiveSeed.newRally(server, nextInt), false, "no receive yet: kept")
		expect.equal(server.seed, unusedSeed, "an unused seed survives the new rally")
		local same = 0
		local prev = ReceiveSeed.draw(server, max)
		for _ = 1, 500 do
			expect.equal(ReceiveSeed.newRally(server, nextInt), true, "used: re-seeded")
			expect.equal(server.count, 0, "count back to 0")
			local e = ReceiveSeed.draw(server, max)
			if e == prev then
				same += 1
			end
			prev = e
		end
		expect.equal(same, 0, "the first receive's error differs rally to rally")
	end)

	test("the error's distribution is unchanged: KS over 10k draws vs the old uniform RNG", function()
		-- Lune has no Random, so the reference is the old draw's exact law: uniform on [-max, max]. Critical D at
		-- alpha 0.01, n = 10000: 1.63 / 100 = 0.0163.
		local max = TouchMath.receiveMaxErrorDegrees(0)
		local crit = 1.63 / math.sqrt(10000)
		-- (a) the live pattern: a fresh server seed each rally, first receive (count 0)
		local nextInt = lcg(2024)
		local a = {}
		for i = 1, 10000 do
			a[i] = ReceiveSeed.errorDeg(ReceiveSeed.newSeed(nextInt), 0, max)
		end
		local da = ksUniform(a, max)
		expect.truthy(da < crit, `fresh seeds: D {da} < {crit}`)
		-- (b) consecutive seeds 0..9999 (worst case for a weak mix)
		local b = {}
		for i = 1, 10000 do
			b[i] = ReceiveSeed.errorDeg(i - 1, 0, max)
		end
		local db = ksUniform(b, max)
		expect.truthy(db < crit, `consecutive seeds: D {db} < {crit}`)
		-- (c) one seed, counts 0..9999 (a long practice session on one seed)
		local c = {}
		for i = 1, 10000 do
			c[i] = ReceiveSeed.errorDeg(123456789, i - 1, max)
		end
		local dc = ksUniform(c, max)
		expect.truthy(dc < crit, `one seed, counts: D {dc} < {crit}`)
		-- bounded and both signs, mean ~0
		local sum, lo, hi = 0, math.huge, -math.huge
		for _, x in a do
			sum += x
			lo = math.min(lo, x)
			hi = math.max(hi, x)
		end
		expect.truthy(lo >= -max and hi < max, "bounded in [-max, max)")
		expect.truthy(lo < -0.99 * max and hi > 0.99 * max, "reaches both ends")
		expect.truthy(math.abs(sum / #a) < 0.02 * max, `mean ~0 ({sum / #a})`)
		print(
			string.format(
				"[ReceiveSeed] KS D: fresh %.4f, consecutive %.4f, one-seed %.4f (crit %.4f)",
				da,
				db,
				dc,
				crit
			)
		)
	end)

	test("charge 1 has no error; the error scales with the receive's max", function()
		expect.equal(ReceiveSeed.errorDeg(42, 0, TouchMath.receiveMaxErrorDegrees(1)), 0, "full charge: 0")
		local u = ReceiveSeed.unit(42, 0)
		expect.near(ReceiveSeed.errorDeg(42, 0, 10), (u * 2 - 1) * 10, 1e-12, "(2u - 1) x max")
		expect.near(
			ReceiveSeed.errorDeg(42, 0, 20),
			2 * ReceiveSeed.errorDeg(42, 0, 10),
			1e-12,
			"linear in max"
		)
	end)

	test("mul32 is exact (the hash gives the same bits on every machine)", function()
		local function slow(a: number, b: number): number
			local alo, ahi = a % 65536, a // 65536
			local blo, bhi = b % 65536, b // 65536
			return (alo * blo + ((ahi * blo + alo * bhi) % 65536) * 65536) % TWO32
		end
		local nextInt = lcg(99)
		for _ = 1, 2000 do
			local x = nextInt(0, 2147483646) * 2 + nextInt(0, 1)
			local h = ReceiveSeed.mix(x)
			-- recompute lowbias32 with the slow multiply
			local y = bit32.bxor(x, bit32.rshift(x, 16))
			y = slow(y, 0x7FEB352D)
			y = bit32.bxor(y, bit32.rshift(y, 15))
			y = slow(y, 0x846CA68B)
			y = bit32.bxor(y, bit32.rshift(y, 16))
			expect.equal(h, y, `mix({x})`)
			expect.truthy(h >= 0 and h < TWO32 and h % 1 == 0, "a 32-bit integer")
		end
		expect.equal(ReceiveSeed.mix(0), 0, "lowbias32(0) = 0")
	end)

	test("untrusted payload: a bad seed / count predicts error 0 (the old behaviour)", function()
		local max = 22
		for _, bad in { "1", 0 / 0, -1, 1.5, math.huge, ReceiveSeed.MAX_SEED + 1, true, {} } do
			expect.equal(ReceiveSeed.predict(bad, 0, max), 0, `seed {tostring(bad)}`)
			expect.equal(ReceiveSeed.predict(5, bad, max), 0, `count {tostring(bad)}`)
		end
		expect.equal(ReceiveSeed.predict(nil, nil, max), 0, "no PlayerState yet")
		expect.truthy(ReceiveSeed.predict(5, 0, max) ~= 0, "a good seed draws")
		expect.equal(ReceiveSeed.validSeed(0), 0, "0 is a seed")
		expect.equal(ReceiveSeed.validSeed(ReceiveSeed.MAX_SEED), ReceiveSeed.MAX_SEED, "MAX_SEED is a seed")
	end)

	test(
		"source: client predicts from the seed, server draws it for humans only, bots keep the RNG",
		function()
			local fs = require("@lune/fs")
			local client = fs.readFile("src/client/Controllers/ActionController.luau")
			local touch = fs.readFile("src/server/Services/TouchService.luau")
			local pss = fs.readFile("src/server/Services/PlayerStateService.luau")
			local function has(src: string, s: string, what: string)
				expect.truthy(string.find(src, s, 1, true) ~= nil, what)
			end
			has(
				client,
				"ReceiveSeed.predict(receiveSeed, receiveCount, TouchMath.receiveMaxErrorDegrees(charge))",
				"client draws the seeded error"
			)
			has(
				client,
				"TouchMath.buildReceive(old, at, root.CFrame.LookVector, payload.aim, charge, errorDeg, power)",
				"client builds its prediction with the seeded error"
			)
			has(client, "receiveSeed = payload.receiveSeed", "client keeps the PlayerState seed")
			has(client, "receiveCount = payload.receiveCount", "client keeps the PlayerState count")
			has(touch, "then (rng:NextNumber() * 2 - 1) * maxError", "bots keep the server RNG")
			has(touch, "else PlayerStateService:DrawReceiveError(player, maxError)", "humans draw the seed")
			has(touch, "PlayerStateService:NewRallySeeds() -- T-193", "a new rally re-seeds")
			has(pss, "receiveSeed = state.receive.seed", "payload carries the seed")
			has(pss, "receiveCount = state.receive.count", "payload carries the count")
			has(pss, "and a.receiveSeed == b.receiveSeed", "a seed change is sent")
			has(pss, "and a.receiveCount == b.receiveCount", "a count change is sent")
			has(pss, "return ReceiveSeed.draw(state.receive, maxError)", "server draw = ReceiveSeed.draw")
			-- the offline sim never reads a seed (its own RNG path; hash unchanged)
			local sim = fs.readFile("tests/MatchSim.luau")
			expect.equal(string.find(sim, "ReceiveSeed", 1, true), nil, "MatchSim keeps its own receive RNG")
		end
	)
end
