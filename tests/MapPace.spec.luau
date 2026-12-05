--!strict
-- R-182: MapPace, the per-frame CPU budget for a bot's Stillpoint map (BotService:OnFreeze). Fake clocks: the cpu clock
-- moves by each cell's cost, the real clock by one frame per yield, in the order BotService drives it (wait one frame
-- after the accept -> resume -> tick before each cell -> on true wait a frame -> resume).
-- Mutation sweep (STANDBY, Coder C, Dec 5): 50 hand-written mutants of src/shared/MapPace.luau (budget's frames-left floor /
-- last-frame / no-cost / base / spread, new's start fields, phase's total / phaseCalls / phaseCpu / resets, resume's cost
-- estimate / remaining / time left / frame count, tick's budget edge / from / unit count / cost / spent / done / return) vs
-- every spec that requires it (MapPace, ClockLint): 33 killed before; the `mutation:` rows below kill 13 more. Equivalent (4):
-- new's `budget = base` -> 0 and `phaseCpu = -math.huge` -> 0 (resume always runs first and sets the budget; os.clock never
-- goes below 0, so max(frameStart, 0) = frameStart); phase without `lastCost = 0` (lastCost is read only once count > 0, and
-- every yield that adds to count writes it first); resume's `count > 0` -> `>= 0` (0 / 0 is NaN, and math.max(base, NaN) =
-- base, the no-cost answer).

local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local MapPace = require("../src/shared/MapPace")
local StillpointMath = require("../src/shared/StillpointMath")
local expect = require("./expect")

local FRAME = Config.Bot.StillpointMapFrame
local BASE = Config.Bot.StillpointMapBudget
-- The real map's shape (tools/stillpoint_bench, Lune, c53122f6 default): 3721 cells at CellSize 1, the first ~918
-- (by the net) have no spike path (~0.009 ms), the drawn ones ~0.12 ms.
local TOTAL = #StillpointMath.cellCentres(-1, 1)
local NIL_CELLS = 918
local function realCost(n: number): number
	return if n <= NIL_CELLS then 0.009e-3 else 0.12e-3
end

-- botPick at max difficulty on that map: ~2033 open cells scored at ~0.035 ms (72 ms in all).
local OPEN = 2033
local PICK_COST = 0.035e-3

type Run = {
	frames: { number }, -- CPU s spent in each frame (frame 1 = the first after the accept)
	cells: number, -- work units done in all (map cells + scored open cells)
	finish: number, -- real time the last unit finished (the freeze started at 0)
}

-- The driver as BotService runs it: a map of `total` cells costing cost(n) s each, then (when `open` > 0) the pick
-- scoring `open` cells at `pickCost` each, the pick due at `think`.
local function run(
	total: number,
	cost: (number) -> number,
	think: number,
	open: number?,
	pickCost: number?
): Run
	local real, cpu = 0, 0
	local reserve = if open then math.ceil(total * (1 + Config.Bot.StillpointPickReserve)) else total
	local p = MapPace.new(reserve, BASE, FRAME, think - FRAME)
	local out: Run = { frames = {}, cells = 0, finish = 0 }
	real += FRAME -- R-182: the accept frame does no map work
	MapPace.resume(p, cpu, real)
	local frameCpu0 = cpu
	local function unit(c: number)
		if MapPace.tick(p, cpu) then
			table.insert(out.frames, cpu - frameCpu0)
			real += FRAME
			MapPace.resume(p, cpu, real)
			frameCpu0 = cpu
		end
		cpu += c
		out.cells += 1
	end
	for n = 1, total do
		unit(cost(n))
	end
	if open then
		MapPace.phase(p, open, cpu)
		for _ = 1, open do
			unit(pickCost :: number)
		end
	end
	table.insert(out.frames, cpu - frameCpu0)
	out.finish = real
	return out
end

local function maxOf(list: { number }): number
	local m = 0
	for _, v in list do
		m = math.max(m, v)
	end
	return m
end

return function(test)
	test(
		"budget: base until a cost is measured; even spread over the frames left; no limit at the last frame",
		function()
			expect.equal(MapPace.budget(1000, nil, 0.5, 1 / 60, 0.004), 0.004)
			expect.near(MapPace.budget(1000, 1e-4, 10 / 60, 1 / 60, 0.004), 0.01, 1e-12) -- 0.1 s of work / 10 frames
			expect.equal(MapPace.budget(10, 1e-4, 10 / 60, 1 / 60, 0.004), 0.004) -- light work: the base
			expect.equal(MapPace.budget(1000, 1e-4, 1 / 60, 1 / 60, 0.004), math.huge) -- one frame left: finish now
			expect.equal(MapPace.budget(1000, 1e-4, -0.2, 1 / 60, 0.004), math.huge) -- past the deadline
		end
	)

	test(
		"a yield ends the frame; the cell it preceded opens the next one (every frame makes progress)",
		function()
			local p = MapPace.new(10, 0.004, 1 / 60, 1)
			MapPace.resume(p, 5, 0)
			expect.equal(MapPace.tick(p, 5), false) -- before cell 1
			expect.equal(MapPace.tick(p, 5.003), false) -- before cell 2: 3 ms used
			expect.equal(MapPace.tick(p, 5.005), true) -- before cell 3: 5 ms >= 4 -> yield, 2 cells done
			expect.equal(p.done, 2)
			expect.near(p.lastCost, 0.0025, 1e-12)
			local r = run(50, function(): number
				return 0.02 -- every cell over a frame's budget
			end, 0.6)
			expect.equal(r.cells, 50)
			for i, ms in r.frames do
				expect.truthy(ms > 0, `frame {i} did no cell`)
			end
		end
	)

	test("BotService:OnFreeze: no map work in the accept frame; the map runs paced (source row)", function()
		local src = fs.readFile("src/server/Services/BotService.luau")
		local a = string.find(src, "function BotService:OnFreeze", 1, true)
		local b = a and string.find(src, "\nend\n", a, true)
		assert(a and b, "OnFreeze found")
		local body = string.sub(src, a, b)
		local spawnAt = string.find(body, "task.spawn(function()", 1, true)
		local waitAt = spawnAt and string.find(body, "task.wait()", spawnAt, true)
		local defsAt = string.find(body, "StillpointMath.defendersFromPayload(", 1, true)
		local mapAt = string.find(body, "StillpointMath.coverage,", 1, true)
		assert(spawnAt and waitAt and defsAt and mapAt, "OnFreeze shape")
		-- the spawned thread waits a frame before any map work (task.spawn runs it inside the accept Heartbeat)
		expect.truthy(waitAt < defsAt and waitAt < mapAt, "task.wait() before the map")
		expect.truthy(string.find(body, "MapPace.tick(pace, ", 1, true) ~= nil, "MapPace drives the yields")
		expect.equal(string.find(body, "MapCellsPerFrame", 1, true), nil) -- not the client's fixed chunks
		for _, think in { Config.Bot.StillpointThinkMin, Config.Bot.StillpointThinkMax } do
			local r = run(TOTAL, realCost, think)
			expect.truthy(r.frames[1] <= BASE + 0.12e-3 + 1e-12, `first map frame {r.frames[1] * 1000} ms`)
		end
	end)

	test("the real map's shape: every cell once, done by the pick time, frames spread evenly", function()
		for _, think in { Config.Bot.StillpointThinkMin, 0.8, Config.Bot.StillpointThinkMax } do
			local r = run(TOTAL, realCost, think)
			expect.equal(r.cells, TOTAL)
			expect.truthy(r.finish <= think + 1e-9, `think {think}: finished at {r.finish}`)
			local work = NIL_CELLS * 0.009e-3 + (TOTAL - NIL_CELLS) * 0.12e-3
			local frames = math.floor((think - FRAME) / FRAME) - 1 -- the map's frames: after the accept, before the deadline
			local even = math.max(BASE, work / frames)
			-- the cost estimate starts on the cheap cells by the net, so the spread is not perfect: within 1.5x the even share
			local worst = maxOf(r.frames)
			expect.truthy(
				worst <= 1.5 * even + 0.12e-3,
				`think {think}: worst {worst * 1000} ms vs even {even * 1000} ms`
			)
			print(
				string.format(
					"    think %.1f s: %d map frames, worst %.2f ms (even share %.2f), done %.3f s",
					think,
					#r.frames,
					worst * 1000,
					even * 1000,
					r.finish
				)
			)
		end
	end)

	test(
		"before R-182 (900 cells a frame, the first chunk in the accept frame) the same map cost ~100 ms frames",
		function()
			-- the old schedule, for the record: chunks of Techniques.Stillpoint.MapCellsPerFrame
			local per = Config.Techniques.Stillpoint.MapCellsPerFrame
			local worst = 0
			local chunk = 0
			for n = 1, TOTAL do
				if n % per == 0 then
					worst, chunk = math.max(worst, chunk), 0
				end
				chunk += realCost(n)
			end
			worst = math.max(worst, chunk)
			expect.truthy(worst > 0.09, `old worst chunk {worst * 1000} ms`)
			local new = maxOf(run(TOTAL, realCost, Config.Bot.StillpointThinkMin).frames)
			expect.truthy(new < worst / 3, `new worst {new * 1000} ms`)
		end
	)

	test("a map too heavy for the time left finishes at the deadline frame, not after it", function()
		local r = run(2000, function(): number
			return 1e-3 -- 2 s of work for a 0.4 s think
		end, 0.4)
		expect.equal(r.cells, 2000)
		expect.truthy(r.finish <= 0.4 + 1e-9, `finished at {r.finish}`)
	end)

	test("light work never goes over the base budget", function()
		local r = run(TOTAL, function(): number
			return 1e-6
		end, Config.Bot.StillpointThinkMin)
		expect.truthy(maxOf(r.frames) <= BASE + 1e-6 + 1e-12, "light map")
	end)

	test(
		"the pick is paced on the same budget: map + max-difficulty pick done by the pick time, frames spread",
		function()
			for _, think in { Config.Bot.StillpointThinkMin, 0.8, Config.Bot.StillpointThinkMax } do
				local r = run(TOTAL, realCost, think, OPEN, PICK_COST)
				expect.equal(r.cells, TOTAL + OPEN)
				expect.truthy(r.finish <= think + 1e-9, `think {think}: finished at {r.finish}`)
				local work = NIL_CELLS * 0.009e-3 + (TOTAL - NIL_CELLS) * 0.12e-3 + OPEN * PICK_COST
				local even = math.max(BASE, work / (math.floor((think - FRAME) / FRAME) - 1))
				local worst = maxOf(r.frames)
				expect.truthy(
					worst <= 1.5 * even + 0.12e-3,
					`think {think}: worst {worst * 1000} ms vs even {even * 1000} ms`
				)
				print(
					string.format(
						"    + pick, think %.1f s: %d frames, worst %.2f ms (even share %.2f), done %.3f s",
						think,
						#r.frames,
						worst * 1000,
						even * 1000,
						r.finish
					)
				)
			end
		end
	)

	test(
		"botPick's yield runs once per open cell scored at max difficulty and changes nothing in the pick",
		function()
			local defs: { StillpointMath.Defender } = {}
			for _, p in { Vector3.new(2, 3, -6), Vector3.new(2, 3, 6), Vector3.new(20, 3, 0) } do
				table.insert(defs, {
					root = CFrame.lookAt(p, p + Vector3.new(-1, 0, 0)),
					block = p.X < 5,
					receive = p.X >= 5,
					hitboxMult = 1,
				})
			end
			local cells = StillpointMath.coverage(Vector3.new(-3, 13, 0), -1, 1, defs, 3)
			local open = 0
			for _, c in cells do
				if not c.covered then
					open += 1
				end
			end
			assert(open > 10, "an open court")
			local function draws(): () -> number
				local v = { 0.3, 0.8, 0.1 }
				local i = 0
				return function(): number
					i += 1
					return v[(i - 1) % #v + 1]
				end
			end
			for _, level in { 1, 0.5 } do
				local plain = StillpointMath.botPick(cells, defs, level, draws(), 0.7)
				local yields = 0
				local paced = StillpointMath.botPick(cells, defs, level, draws(), 0.7, function()
					yields += 1
				end)
				assert(plain and paced, "picks")
				expect.equal(paced.pos, plain.pos)
				expect.equal(paced.margin, plain.margin)
				expect.equal(paced.covered, plain.covered)
				expect.equal(yields, if level >= 1 then open else 0)
			end
		end
	)

	test(
		"mutation: frames left counts a whole frame a float division lands just under (0.3 / 0.1 = 2.9999...)",
		function()
			expect.near(MapPace.budget(300, 1e-3, 0.3, 0.1, 0), 0.1, 1e-12) -- 0.3 s of work over 3 frames, not 2
		end
	)

	test("mutation: the budget is used up at exactly its edge; frames counts every resume", function()
		local p = MapPace.new(10, 0.125, 0.25, 100)
		expect.equal(p.frames, 0)
		MapPace.resume(p, 0, 0)
		expect.equal(p.frames, 1)
		expect.equal(MapPace.tick(p, 0), false)
		expect.equal(MapPace.tick(p, 0.125), true) -- 0.125 s spent of 0.125: yield
		MapPace.resume(p, 0.125, 0.25)
		expect.equal(p.frames, 2)
	end)

	test(
		"mutation: the cost is the slower of the phase average and the last frame; remaining = total - done",
		function()
			-- exact binary clocks: frame 0.125 s, deadline 125 s -> 1000 / 999 / 998 frames left at real 0 / 0.125 / 0.25
			local p = MapPace.new(1000, 1e-4, 0.125, 125)
			MapPace.resume(p, 0, 0)
			expect.equal(p.budget, 1e-4) -- nothing measured yet: the base
			expect.equal(MapPace.tick(p, 0), false)
			expect.equal(MapPace.tick(p, 0.002), true) -- frame 1: one dear cell, 2 ms
			expect.near(p.lastCost, 0.002, 1e-15)
			MapPace.resume(p, 0.002, 0.125)
			expect.near(p.budget, 999 * 0.002 / 999, 1e-15)
			for _, cpu in { 0.002, 0.0025, 0.003, 0.0035 } do
				expect.equal(MapPace.tick(p, cpu), false)
			end
			expect.equal(MapPace.tick(p, 0.004), true) -- frame 2: five cheap cells, 0.4 ms each
			expect.equal(p.done, 6)
			expect.equal(p.count, 6)
			expect.near(p.spent, 0.004, 1e-15)
			expect.near(p.lastCost, 0.0004, 1e-15)
			MapPace.resume(p, 0.004, 0.25)
			-- the average (4 ms / 6 cells) beats the last frame (0.4 ms), over the 994 cells not done and 998 frames left
			expect.near(p.budget, 994 * (0.004 / 6) / 998, 1e-15)
		end
	)

	test(
		"mutation: a phase counts only its own cells, from its own start; a yield on its first tick adds nothing",
		function()
			local p = MapPace.new(100, 0.004, 1 / 60, 10)
			MapPace.resume(p, 0, 0)
			expect.equal(MapPace.tick(p, 0), false)
			expect.equal(MapPace.tick(p, 0.005), true) -- map frame: 1 cell, 5 ms
			MapPace.resume(p, 0.005, 1 / 60)
			expect.equal(p.count, 1)
			for _, cpu in { 0.005, 0.0055, 0.006 } do
				expect.equal(MapPace.tick(p, cpu), false) -- 3 map cells, the last one ends at 6.5 ms
			end
			MapPace.phase(p, 50, 0.0065)
			expect.equal(p.total, p.calls + 50) -- the ticks so far (5) + the pick's cells, not done (1) + 50
			expect.equal(p.count, 0)
			expect.equal(p.spent, 0)
			expect.equal(MapPace.tick(p, 0.0065), false)
			expect.equal(MapPace.tick(p, 0.007), false)
			expect.equal(MapPace.tick(p, 0.0095), true) -- 4.5 ms in this frame: yield
			-- this frame held 3 map cells and 2 pick cells; only the pick's count, priced from the phase start
			expect.equal(p.count, 2)
			expect.near(p.spent, 0.003, 1e-15)
			expect.near(p.lastCost, 0.0015, 1e-15)
			expect.equal(p.done, 7)

			-- the phase begins in a frame already spent: the first tick yields with none of its cells done
			local q = MapPace.new(100, 0.004, 1 / 60, 10)
			MapPace.resume(q, 0, 0)
			expect.equal(MapPace.tick(q, 0), false)
			MapPace.phase(q, 20, 0.003)
			expect.equal(MapPace.tick(q, 0.005), true)
			expect.equal(q.count, 0)
			expect.equal(q.spent, 0)
			expect.equal(q.lastCost, 0)
		end
	)
end
