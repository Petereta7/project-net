--!strict
-- SideSwap (T-131 slice 2b): the live server's physical side swap after a set (BotService.swapSides / applySides).
--   * the pure pieces: side sign, { A, B } exchange, the serve memory moved with its team, the target side after a
--     point / set / match pause;
--   * a bot body swap: team + side sign flip, base spot of the new side, at rest; twice = back home;
--   * A-119 (5): a swapped bot's net-wall clamp is on its NEW side (30 / 60 / 144 fps), with a mutation (side sign
--     not flipped -> pinned on the old side, caught);
--   * where a human is moved: at the swap every one on the other half (turned about the centre, off the wall); at a
--     rally start only one inside the play area; the off-court spawn (X 0) never;
--   * the live label model (BotService: every team label is a court side, as MatchSim): a 2-1 match where the humans'
--     team wins every rally it plays on its current side -> Team 1 is credited on both sides, the swap runs after
--     sets 1 and 2, the match end puts the humans back on side A; mutation: no physical swap -> the humans' rally is
--     scored for the other team (caught);
--   * source wiring: BotService has no fixed human side left (LIVE_SWAP on, the swap at the SetBreak's start), the
--     practice serve spot and the replay label follow the humans' side.

local fs = require("@lune/fs")

local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local BotServe = require("../src/shared/BotServe")
local Court = require("../src/shared/Court")
local MatchFlow = require("../src/shared/MatchFlow")
local Rules = require("../src/shared/Rules")
local SideSwap = require("../src/shared/SideSwap")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y

type SwapBody = BotDriver.Body & { team: any, slot: number }

local function newBody(team: string, slot: number, teamSize: number): SwapBody
	local side = SideSwap.sign(team)
	local p = BotBrain.baseSpot(side, slot, teamSize)
	local pos = Vector3.new(p.X, STAND, p.Z)
	return {
		team = team,
		slot = slot,
		pos = pos,
		prevPos = pos,
		vel = Vector3.zero,
		facing = BotBrain.netFacing(side),
		side = side,
		air = nil,
		lastAir = nil,
		chargeFrom = nil,
		spikeFrom = nil,
		blockHeld = false,
		stance = false,
		dive = nil,
		press = nil,
		task = nil,
		passive = false,
	} :: any
end

local function adapter(): BotDriver.Adapter
	return {
		staminaValue = function(): number
			return 100
		end,
		stamina = function(_dt: number, _g: number, _s: boolean) end,
		jumpCharge = function(charge: number, _g: number): number
			return charge
		end,
		diveAllowed = function(_g: number): boolean
			return true
		end,
		takeoff = function(_g: number, _info: BotDriver.Takeoff) end,
		landed = function(_air: BotDriver.Air, _held: boolean, _g: number) end,
		grounded = function(_g: number) end,
		dove = function(_g: number, _predive: boolean) end,
		toss = function(task: any, _g: number)
			task.tossAt = nil
		end,
		pressAllowed = function(_task: any, _kind: string, _g: number): boolean
			return true
		end,
		pressed = function(_kind: string, _g: number) end,
		pressExpired = function(_kind: string) end,
		finish = function(_g: number) end,
	}
end

-- Walks body `b` toward a goal 6 studs past the net (on the side it came from) for 4 s at `fps`; returns the
-- smallest X * side seen and the last root.
local function runAtNet(b: SwapBody, fps: number): (number, Vector3)
	local towards = BotBrain.netFacing(b.side)
	b.task = {
		kind = "base",
		goal = Vector3.new(-b.side * 6, STAND, 0),
		goalAt = 0.5,
		facing = towards,
	} :: any
	local a = adapter()
	local g, f = 0, 0
	local least = math.huge
	while g < 4 do
		f += 1
		local gNext = f / fps
		BotDriver.stepBody(b, a, g, gNext)
		g = gNext
		least = math.min(least, b.pos.X * b.side)
	end
	return least, b.pos
end

-- BotService's label model (pure): `humans` = the court side the humans' team stands on; `target` / `pending` =
-- sideTarget and swapAt (applied before the next rally). `physicalSwap` false = the mutant that never moves anyone.
type Live =
	{ m: Rules.Match, humans: string, target: string, pending: boolean, swaps: number, serverIdx: any }

local function newLive(): Live
	return {
		m = MatchFlow.new("B"),
		humans = "A",
		target = "A",
		pending = false,
		swaps = 0,
		serverIdx = { A = 1, B = 4 },
	}
end

local function applySides(l: Live, physicalSwap: boolean)
	l.pending = false
	if l.humans ~= l.target and physicalSwap then
		l.humans = Rules.other(l.humans :: any)
		l.serverIdx = SideSwap.exchange(l.serverIdx)
		l.swaps += 1
	end
end

-- One rally won by court side `side` (onLanded): pending swap first, the point, the next target.
local function rally(l: Live, side: string, physicalSwap: boolean): MatchFlow.Outcome
	applySides(l, physicalSwap)
	if not MatchFlow.canScore(l.m) then
		l.m = MatchFlow.new("B")
		l.target = "A"
		applySides(l, physicalSwap)
	end
	local o = MatchFlow.point(l.m, side :: any, true, nil, "B")
	l.target = SideSwap.target(l.m, o.pause)
	l.pending = l.humans ~= l.target
	return o
end

local function src(rel: string): string
	return (string.gsub(fs.readFile("src/" .. rel), "%-%-[^\n]*", ""))
end

return function(test)
	test("T-131 2b: side sign, { A, B } exchange, the serve memory moves with its team", function()
		expect.equal(SideSwap.sign("A"), -1)
		expect.equal(SideSwap.sign("B"), 1)
		local idx = SideSwap.exchange({ A = 2, B = 5 })
		expect.equal(idx.A, 5)
		expect.equal(idx.B, 2)
		local mem = BotServe.newMemory()
		BotServe.notePass(mem, "A", -12, 0.9) -- a receiver of the team on side A (the humans' mates in set 1)
		local swapped = SideSwap.memory(mem)
		expect.equal(
			BotServe.passOf(swapped, "B", -12),
			BotServe.passOf(mem, "A", -12),
			"the book follows the team"
		)
		expect.equal(swapped.passes.A, nil)
		local back = SideSwap.memory(swapped)
		expect.equal(BotServe.passOf(back, "A", -12), BotServe.passOf(mem, "A", -12))
	end)

	test(
		"T-131 2b: the humans' target side: mid-set unchanged, after set 1 side B, after set 2 side A, after the match side A",
		function()
			local m = MatchFlow.new("B")
			local o = MatchFlow.point(m, "A", true)
			expect.equal(SideSwap.target(m, o.pause), "A", "mid-set")
			assert(MatchFlow.setScore(m, 24, 20, 0, 0, true))
			o = MatchFlow.point(m, "A", true) -- set 1 to team A
			expect.equal(o.pause, "set")
			expect.equal(SideSwap.target(m, o.pause), "B", "set 2: the humans' team plays on side B")
			o = MatchFlow.point(m, "B", true) -- the humans' team, now on side B, scores
			expect.equal(o.team, "A")
			expect.equal(SideSwap.target(m, o.pause), "B")
			assert(MatchFlow.setScore(m, 20, 24, 1, 0, true)) -- set 2, team B leads
			o = MatchFlow.point(m, "A", true) -- side A holds team B in set 2
			expect.equal(o.team, "B")
			expect.equal(o.pause, "set")
			expect.equal(SideSwap.target(m, o.pause), "A", "set 3: back on side A")
			assert(MatchFlow.setScore(m, 14, 10, 1, 1, true))
			o = MatchFlow.point(m, "A", true)
			expect.equal(o.pause, "match")
			expect.equal(SideSwap.target(m, o.pause), "A", "a new match starts unswapped")
			-- a match won 2-0 ends with the teams swapped: the target is still side A (the swap back)
			local m2 = MatchFlow.new("B")
			assert(MatchFlow.setScore(m2, 24, 0, 1, 0, true))
			expect.equal(Rules.sideOf(m2, "A"), "B")
			o = MatchFlow.point(m2, "B", true)
			expect.equal(o.pause, "match")
			expect.equal(SideSwap.target(m2, o.pause), "A")
		end
	)

	test(
		"T-131 2b: a bot body swap: team + side flip, base spot of the new side, at rest; twice = home",
		function()
			for _, n in { 1, 2, 3, 6 } do
				for slot = 1, n do
					local b = newBody("B", slot, n)
					local home = b.pos
					b.air = { start = b.pos } :: any
					b.dive = { at = 0 } :: any
					b.chargeFrom, b.spikeFrom, b.stance, b.blockHeld = 1, 2, true, true
					b.task = { kind = "base" } :: any
					b.vel = Vector3.new(3, 0, 1)
					SideSwap.swapBody(b :: any, n)
					local tag = `{n} v {n} slot {slot}`
					expect.equal(b.team, "A", tag)
					expect.equal(b.side, -1, tag)
					local spot = BotBrain.baseSpot(-1, slot, n)
					expect.near(b.pos.X, spot.X, 1e-9, tag)
					expect.near(b.pos.Z, spot.Z, 1e-9, tag)
					expect.equal(b.pos.Y, STAND, tag)
					expect.truthy(b.pos.X < 0, `{tag}: on side A`)
					expect.equal(b.prevPos, b.pos, tag)
					expect.equal(b.facing, Vector3.xAxis, `{tag}: faces the net from side A`)
					expect.equal(b.vel, Vector3.zero, tag)
					expect.truthy(
						b.air == nil
							and b.dive == nil
							and b.chargeFrom == nil
							and b.spikeFrom == nil
							and b.task == nil,
						tag
					)
					expect.truthy(not b.stance and not b.blockHeld, tag)
					SideSwap.swapBody(b :: any, n)
					expect.equal(b.team, "B", tag)
					expect.equal(b.side, 1, tag)
					expect.near(b.pos.X, home.X, 1e-9, `{tag}: home again`)
					expect.near(b.pos.Z, home.Z, 1e-9, tag)
				end
			end
		end
	)

	test(
		"T-131 2b (A-119 (5)): a swapped bot's net-wall clamp is on its new side (30 / 60 / 144 fps) + mutation",
		function()
			local clear = Court.netClear()
			for _, fps in { 30, 60, 144 } do
				for _, from in { "A", "B" } do
					local b = newBody(from, 3, 6)
					SideSwap.swapBody(b :: any, 6)
					expect.equal(b.side, -SideSwap.sign(from))
					local least, last = runAtNet(b, fps)
					local tag = `{fps} fps, from side {from}`
					expect.truthy(least >= clear - 1e-6, `{tag}: never past the wall ({least})`)
					expect.near(last.X, b.side * clear, 1e-5, `{tag}: pinned at the wall on its new side`)
				end
				-- mutation: a swap that flips the team but not the side sign -> the clamp still holds the OLD side: the bot is
				-- dragged back across the net to it (caught: its root ends on the other team's half)
				local bad = newBody("B", 3, 6)
				SideSwap.swapBody(bad :: any, 6)
				bad.side = 1 -- the mutant
				local _, last = runAtNet(bad, fps)
				expect.truthy(last.X > 0, `mutant {fps} fps: pinned on the old side ({last.X})`)
				expect.truthy(
					SideSwap.sign(bad.team) * last.X < 0,
					"the mutant stands on the other team's half"
				)
			end
		end
	)

	test(
		"T-131 2b: where a human is moved (swap: everyone on the other half; rally start: in the play area only)",
		function()
			local clear = Court.netClear()
			local half = Court.halfLength()
			-- the swap to side B: a receiver deep on side A is turned about the centre
			local p = SideSwap.humanSpot(Vector3.new(-12, 3, 5), 1, true) :: Vector3
			expect.equal(p, Vector3.new(12, 3, -5))
			-- the old serve spot (behind side A's baseline) -> side B's serve spot
			local serve = -(half + 2)
			p = SideSwap.humanSpot(Vector3.new(serve, 3, 0), 1, true) :: Vector3
			expect.near(p.X, half + 2, 1e-9)
			-- at the net on side A -> kept off the wall on side B
			p = SideSwap.humanSpot(Vector3.new(-0.1, 3, 2), 1, true) :: Vector3
			expect.near(p.X, clear, 1e-6)
			expect.equal(p.Z, -2)
			-- already on the target side: stays (both kinds)
			expect.equal(SideSwap.humanSpot(Vector3.new(8, 3, 1), 1, true), nil)
			expect.equal(SideSwap.humanSpot(Vector3.new(-8, 3, 1), -1, false), nil)
			-- the off-court spawn beside the antenna (X 0): never moved
			local spawn = Court.offCourtSpawn(0, 4)
			expect.equal(SideSwap.humanSpot(spawn, 1, true), nil)
			expect.equal(SideSwap.humanSpot(spawn, 1, false), nil)
			-- rally start: a joiner / respawn inside the play area on the other half -> moved; outside the play area (off
			-- the sideline) -> left alone
			p = SideSwap.humanSpot(Vector3.new(-6, 3, -3), 1, false) :: Vector3
			expect.equal(p, Vector3.new(6, 3, 3))
			expect.equal(SideSwap.humanSpot(Vector3.new(-6, 3, Court.halfWidth() + 3), 1, false), nil)
			-- the same off-sideline player is moved at a swap
			expect.truthy(SideSwap.humanSpot(Vector3.new(-6, 3, Court.halfWidth() + 3), 1, true) ~= nil)
			-- and the other direction (back to side A)
			p = SideSwap.humanSpot(Vector3.new(10, 3, 4), -1, true) :: Vector3
			expect.equal(p, Vector3.new(-10, 3, -4))
		end
	)

	test(
		"T-131 2b: the live label model: a 2-1 match with the swaps + mutation (no physical swap)",
		function()
			local l = newLive()
			-- set 1: the humans' team wins 25-0 on side A
			local o: MatchFlow.Outcome
			for _ = 1, 25 do
				o = rally(l, l.humans, true)
				expect.equal(o.team, "A", "set 1: Team 1 scores on side A")
			end
			expect.equal(l.m.sets.A, 1)
			expect.truthy(l.pending, "the swap waits for the SetBreak")
			expect.equal(l.humans, "A", "nobody moves inside the point pause")
			applySides(l, true) -- swapAt
			expect.equal(l.humans, "B")
			expect.equal(l.serverIdx.B, 1, "the humans' rotation index went with them")
			expect.equal(l.serverIdx.A, 4)
			-- set 2: the other team wins 25-0 (it now stands on side A)
			for _ = 1, 25 do
				o = rally(l, Rules.other(l.humans :: any), true)
				expect.equal(o.team, "B", "set 2: Team 2 scores on side A")
			end
			expect.equal(l.m.sets.B, 1)
			applySides(l, true)
			expect.equal(l.humans, "A", "set 3: back on side A")
			-- set 3 to 15: the humans' team wins it on side A
			for _ = 1, 15 do
				o = rally(l, l.humans, true)
				expect.equal(o.team, "A")
			end
			expect.equal(o.pause, "match")
			expect.equal(l.m.winner, "A")
			expect.equal(l.swaps, 2)
			expect.equal(l.pending, false, "a 2-1 match ends on side A: no swap back")
			-- a 2-0 match ends swapped: the swap back runs in the match-end pause, the next match is unswapped
			local w = newLive()
			for _ = 1, 25 do
				rally(w, w.humans, true)
			end
			applySides(w, true)
			for _ = 1, 25 do
				o = rally(w, w.humans, true)
				expect.equal(o.team, "A", "set 2: Team 1 scores on side B")
			end
			expect.equal(o.pause, "match")
			expect.truthy(w.pending)
			applySides(w, true)
			expect.equal(w.humans, "A")
			o = rally(w, "A", true) -- the next match's first rally: side A = Team 1 again
			expect.equal(o.team, "A")
			expect.equal(w.m.set, 1)
			-- mutation: the match swaps but nobody moves -> in set 2 the humans' rally on side A is scored for Team 2
			local bad = newLive()
			for _ = 1, 25 do
				rally(bad, bad.humans, false)
			end
			applySides(bad, false)
			o = rally(bad, bad.humans, false)
			expect.equal(o.team, "B", "the mutant gives the humans' point to the other team (caught)")
		end
	)

	test(
		"T-131 2b: source wiring: no fixed human side in BotService; serve spot and replay label follow the side",
		function()
			local bot = src("server/Services/BotService.luau")
			expect.truthy(not string.find(bot, "HUMAN_TEAM", 1, true), "no fixed human team constant")
			expect.truthy(not string.find(bot, "OPP_TEAM", 1, true), "no fixed opponent team constant")
			expect.truthy(string.find(bot, "local LIVE_SWAP = true", 1, true) ~= nil, "LIVE_SWAP on")
			expect.truthy(
				not string.find(bot, "side = -1,", 1, true),
				"the human view's side follows the humans"
			)
			expect.truthy(
				string.find(
					bot,
					'state.swapAt = if humanTeam ~= state.sideTarget then now() + Tune.get("Practice.Interval")',
					1,
					true
				) ~= nil,
				"the swap starts with the SetBreak (after the point pause)"
			)
			expect.truthy(
				string.find(bot, "PracticeService:GiveServe(h, SideSwap.sign(humanTeam))", 1, true) ~= nil
			)
			-- the definition + every call site: the step's swap time, the rally start, both in onLanded, the owner setscore
			local _, calls = string.gsub(bot, "applySides%(%)", "")
			expect.equal(calls, 6)
			local practice = src("server/Services/PracticeService.luau")
			expect.truthy(
				not string.find(practice, "Vector3.xAxis", 1, true),
				"the serve spot faces the net from either side"
			)
			local replay = src("server/Services/ReplayService.luau")
			expect.truthy(
				not string.find(replay, 'return "A"', 1, true),
				"the replay's human team label follows the side"
			)
		end
	)
end
