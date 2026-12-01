--!strict
-- T-090 part 9b (A-057, Q-022): the read-defence spots go to the members by a min-max-arrival match.
--   * BotTeam.matchMinMax: the smallest latest cost over every injective spot -> member map (brute force agrees on
--     random 5 x 6 / 4 x 5 / 3 x 3 tables); a table the greedy spot order gets wrong; ties: the lower total, then the
--     lexicographic first (row 1 takes the lowest column); 0 rows -> {};
--   * readDefence on the standard left-pin / right-pin set (2 blockers, the other 4 at their defence spots): the tip
--     (block cover) player arrives <= tc, and the latest arrival is <= the greedy order's;
--   * a spot nobody reaches before tc is not filled; one member left over goes to "open", a lane cell it reaches before
--     the ball lands there; without `now` every spot is filled as before;
--   * the member order doesn't change the result (members are matched in id order);
--   * perf: matchMinMax <= 0.1 ms per read for 6 bots (5 spots x 6 members).

local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local Timing = require("./Timing")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y
local SPEED = Config.Movement.SprintSpeed
local REACTION = BotBrain.reaction(1)
local TC = 10

local function block(z: number, n: number): { BotTeam.BlockView }
	local hw = Court.halfWidth() - 1
	local toward = if z > 0 then -1 else 1
	local out = {}
	for i = 1, n do
		local bz = math.clamp(z + toward * (i - 1) * Config.Block.Width, -hw, hw)
		table.insert(out, { pos = Vector3.new(1.5, STAND, bz), top = BotBrain.blockTop(0) })
	end
	return out
end

-- A pin attack from side A at `z` against B's 2-man block.
local function pin(z: number): BotTeam.VisibleAttack
	return BotTeam.visible({
		side = -1,
		hitter = Vector3.new(-3, STAND, z),
		facing = Vector3.xAxis,
		contact = Vector3.new(-7, 16, z),
		contactAt = TC,
		speedPower = 1,
		blockers = block(z, 2),
	})
end

-- B's non-blockers at their defence spots: the back row (1, 5, 6) and the front-row player farthest from the pin.
local function defenders(z: number): { BotTeam.ReadMember }
	local front = { 2, 3, 4 }
	table.sort(front, function(a, b)
		return math.abs(BotTeam.defenceSpot(1, a).Z - z) > math.abs(BotTeam.defenceSpot(1, b).Z - z)
	end)
	local out = {}
	for i, p in { 1, 5, 6, front[1] } do
		table.insert(out, { id = i, pos = BotTeam.defenceSpot(1, p), speed = SPEED })
	end
	return out
end

local function arrive(m: BotTeam.ReadMember, p: Vector3): number
	local dx, dz = m.pos.X - p.X, m.pos.Z - p.Z
	return REACTION + math.sqrt(dx * dx + dz * dz) / m.speed
end

-- The old assignment (before 9b): each spot in order takes the free member with the earliest arrival.
local function greedyMax(spots: { Vector3 }, ms: { BotTeam.ReadMember }): number
	local free = table.clone(ms)
	local worst = 0
	for _, s in spots do
		local best, bestT = 0, math.huge
		for i, m in free do
			local t = arrive(m, s)
			if t < bestT then
				best, bestT = i, t
			end
		end
		worst = math.max(worst, bestT)
		table.remove(free, best)
	end
	return worst
end

-- Brute-force min max over the injective maps.
local function bruteMinMax(cost: { { number } }, nr: number, nc: number): number
	local best = math.huge
	local used = {}
	local function go(r: number, mx: number)
		if r > nr then
			best = math.min(best, mx)
			return
		end
		for c = 1, nc do
			if not used[c] then
				used[c] = true
				go(r + 1, math.max(mx, cost[r][c]))
				used[c] = false
			end
		end
	end
	go(1, -math.huge)
	return best
end

local function maxOf(cost: { { number } }, match: { number }): number
	local mx = -math.huge
	for r, c in match do
		mx = math.max(mx, cost[r][c])
	end
	return mx
end

return function(test)
	test("matchMinMax: brute force agrees on random tables; every row gets a distinct column", function()
		local rng = BotBrain.rng(9090)
		for _, shape in { { 5, 6 }, { 4, 5 }, { 3, 3 }, { 5, 5 }, { 1, 4 } } do
			local nr, nc = shape[1], shape[2]
			for _ = 1, 40 do
				local cost = {}
				for r = 1, nr do
					cost[r] = {}
					for c = 1, nc do
						cost[r][c] = BotBrain.range(rng, 0, 3)
					end
				end
				local match = BotTeam.matchMinMax(cost, nr, nc)
				local seen = {}
				for r = 1, nr do
					local c = match[r]
					expect.truthy(c ~= nil and c >= 1 and c <= nc, `{nr}x{nc}: row {r} matched`)
					expect.truthy(not seen[c], `{nr}x{nc}: column {c} used once`)
					seen[c] = true
				end
				expect.near(maxOf(cost, match), bruteMinMax(cost, nr, nc), 1e-9, `{nr}x{nc}: min max`)
			end
		end
		expect.equal(#BotTeam.matchMinMax({}, 0, 4), 0, "no rows -> {}")
	end)

	test(
		"matchMinMax: beats the greedy spot order; ties -> the lower total, then row 1 the lowest column",
		function()
			-- Greedy: row 1 takes column 1 (1.0), row 2 is left with column 2 (5.0) -> max 5. The match: max 2.
			local m = BotTeam.matchMinMax({ { 1, 2 }, { 1.5, 5 } }, 2, 2)
			expect.equal(m[1], 2)
			expect.equal(m[2], 1)
			-- Both maps have max 3: totals 6 vs 4 -> the second.
			m = BotTeam.matchMinMax({ { 3, 1 }, { 3, 3 } }, 2, 2)
			expect.equal(m[1], 2)
			expect.equal(m[2], 1)
			-- All equal: the lexicographic first (the identity), every time.
			for _ = 1, 3 do
				m = BotTeam.matchMinMax({ { 1, 1, 1 }, { 1, 1, 1 }, { 1, 1, 1 } }, 3, 3)
				expect.equal(m[1], 1)
				expect.equal(m[2], 2)
				expect.equal(m[3], 3)
			end
			-- Equal within 1e-9 counts as a tie.
			m = BotTeam.matchMinMax({ { 2 + 1e-12, 2 }, { 1, 1 } }, 2, 2)
			expect.equal(m[1], 1)
		end
	)

	test(
		"readDefence 9b: left / right pin -> the tip player arrives <= tc; latest arrival <= the greedy order's",
		function()
			for _, z in { -26, 26 } do
				local v = pin(z)
				local ms = defenders(z)
				local now = TC - 2.0 -- the read early in the set: every spot is reachable by someone
				local spots, roles = BotTeam.readDefence(v, ms, { match = true, now = now, arrive = arrive })
				local byRole: { [string]: number } = {}
				local worst = 0
				local filled: { Vector3 } = {}
				for id, p in spots do
					byRole[roles[id]] = id
					worst = math.max(worst, arrive(ms[id], p))
				end
				for _, role in { "line", "cross", "deep", "tip" } do
					expect.truthy(byRole[role] ~= nil, `z {z}: {role} filled`)
					table.insert(filled, spots[byRole[role]])
				end
				local tipId = byRole.tip
				local tipT = arrive(ms[tipId], spots[tipId])
				expect.truthy(tipT <= TC - now, `z {z}: tip arrives {tipT} <= {TC - now}`)
				-- The old greedy order on the same 4 spots is never better on the latest arrival.
				expect.truthy(worst <= greedyMax(filled, ms) + 1e-9, `z {z}: max {worst} <= greedy`)
			end
		end
	)

	test(
		"readDefence 9b: an unreachable tip is not filled; the left-over member goes to a reachable open lane",
		function()
			for _, z in { -26, 26 } do
				local v = pin(z)
				local ms = defenders(z)
				local now = TC - 1.2 -- the tip behind the far block is > 1.2 s from everyone
				local spots, roles = BotTeam.readDefence(v, ms, { match = true, now = now, arrive = arrive })
				local byRole: { [string]: number } = {}
				local n = 0
				for id, _ in spots do
					byRole[roles[id]] = id
					n += 1
				end
				expect.equal(n, 4, `z {z}: every member placed`)
				expect.equal(byRole.tip, nil, `z {z}: tip not filled`)
				expect.truthy(byRole.open ~= nil, `z {z}: one member on an open lane`)
				for _, role in { "line", "cross", "deep" } do
					expect.truthy(byRole[role] ~= nil, `z {z}: {role} filled`)
				end
				-- The open cell is one of laneOdds' cells and the member gets there before the ball lands on it.
				local id = byRole.open
				local cell = spots[id]
				local found = false
				for _, o in BotTeam.laneOdds(v, v.blockers, {}) do
					if math.abs(o.cell.X - cell.X) < 1e-9 and math.abs(o.cell.Z - cell.Z) < 1e-9 then
						found = true
						expect.truthy(
							arrive(ms[id], cell) <= o.traj.t0 + o.flight - now,
							`z {z}: open cell reached`
						)
					end
				end
				expect.truthy(found, `z {z}: open cell is a lane cell`)
				expect.near(cell.Y, STAND, 1e-9)
				-- Without `now` (no time limit) the tip is filled as before.
				local _, roles0 = BotTeam.readDefence(v, ms)
				local has = false
				for _, r in roles0 do
					has = has or r == "tip"
				end
				expect.truthy(has, `z {z}: no now -> tip filled`)
			end
		end
	)

	test(
		"readDefence 9b: late reads -> every open member reaches its cell before the ball lands there",
		function()
			for _, z in { -26, 0, 26 } do
				local v = pin(z)
				local ms = defenders(z)
				for _, lead in { 0.3, 0.5, 0.8 } do
					local now = TC - lead
					local spots, roles =
						BotTeam.readDefence(v, ms, { match = true, now = now, arrive = arrive })
					local odds = BotTeam.laneOdds(v, v.blockers, {})
					local opens = 0
					for id, cell in spots do
						if roles[id] == "open" then
							opens += 1
							for _, o in odds do
								if
									math.abs(o.cell.X - cell.X) < 1e-9
									and math.abs(o.cell.Z - cell.Z) < 1e-9
								then
									expect.truthy(
										arrive(ms[id], cell) <= o.traj.t0 + o.flight - now,
										`z {z} lead {lead}: open cell reached in time`
									)
								end
							end
						end
					end
					expect.truthy(opens >= 1, `z {z} lead {lead}: some spot unreachable -> open`)
				end
			end
		end
	)

	test("readDefence 9b: the member order doesn't change the assignment (equal arrivals too)", function()
		local v = pin(26)
		local ms = defenders(26)
		-- Two members on the same spot: equal costs, so only the id order decides.
		table.insert(ms, { id = 7, pos = ms[1].pos, speed = SPEED })
		ms[1] = { id = 9, pos = ms[1].pos, speed = SPEED }
		local a, ra = BotTeam.readDefence(v, ms, { match = true, now = TC - 2, arrive = arrive })
		local rev = {}
		for i = #ms, 1, -1 do
			table.insert(rev, ms[i])
		end
		local b, rb = BotTeam.readDefence(v, rev, { match = true, now = TC - 2, arrive = arrive })
		for id, p in a do
			expect.equal(rb[id], ra[id])
			expect.near((b[id] - p).Magnitude, 0, 1e-9)
		end
	end)

	test(
		"Bot.ReadMatch default 0 (Q-031): no opts / match off = the greedy spot order, arrival = distance / speed",
		function()
			expect.equal(Config.Bot.ReadMatch, 0)
			for _, z in { -26, 26 } do
				local v = pin(z)
				local ms = defenders(z)
				local spots, roles = BotTeam.readDefence(v, ms)
				local spots2, roles2 = BotTeam.readDefence(v, ms, { match = false })
				-- The greedy order by hand: line, cross, deep, tip each take the earliest free distance / speed.
				local order = { "line", "cross", "deep", "tip" }
				local byRole: { [string]: number } = {}
				for id, _ in spots do
					byRole[roles[id]] = id
					expect.equal(roles2[id], roles[id])
					expect.near((spots2[id] - spots[id]).Magnitude, 0, 1e-12)
				end
				local free: { [number]: boolean } = {}
				for _, m in ms do
					free[m.id] = true
				end
				for _, role in order do
					local p = spots[byRole[role]]
					local best, bestT = 0, math.huge
					for _, m in ms do
						local t = (Vector3.new(m.pos.X, 0, m.pos.Z) - Vector3.new(p.X, 0, p.Z)).Magnitude
							/ m.speed
						if free[m.id] and t < bestT then
							best, bestT = m.id, t
						end
					end
					expect.equal(byRole[role], best, `z {z}: {role} greedy`)
					free[best] = false
				end
			end
		end
	)

	test("perf: matchMinMax <= 0.1 ms per read for 6 bots (5 spots x 6 members)", function()
		local rng = BotBrain.rng(4242)
		local cost = {}
		for r = 1, 5 do
			cost[r] = {}
			for c = 1, 6 do
				cost[r][c] = BotBrain.range(rng, 0.2, 2.5)
			end
		end
		-- R-105: min of 5 runs of 200 reads, the 0.1 ms budget scaled by the calibration loop (tests/Timing)
		local r = Timing.budgetOk(function(): number?
			for _ = 1, 200 do
				BotTeam.matchMinMax(cost, 5, 6)
			end
			return 200
		end, 0.1)
		expect.truthy(r.ok, `per match: {r.text}`)
	end, { nocache = true }) -- a wall-clock budget row (T-123 part 2 amendment): never cached
end
