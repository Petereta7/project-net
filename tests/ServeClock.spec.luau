--!strict
-- T-268 K2 (audit K2, P1): the serve clock for a human server in a Bots match. Before it, a human who held the serve and
-- went AFK, left, or had no character at the hand-out stalled the match (no ball ever in play, no rally end).
-- Pure rows on ServeClock (check / mate), each with an in-row mutant, plus source pins on BotService's wiring.

local Config = require("../src/shared/Config")
local ServeClock = require("../src/shared/ServeClock")
local expect = require("./expect")

local LIMIT = Config.Serve.Clock

-- A held serve given at t 100, checked at `t` with the holder present and holding, no toss waiting.
local function held(t: number): ServeClock.Verdict
	return ServeClock.check(ServeClock.start(7, 1, 100, LIMIT, true), t, true, true, false)
end

-- A mutant of `check` with a non-strict limit (>=), and one that never times out.
local function checkGe(c: ServeClock.Clock, now: number, holding: boolean): ServeClock.Verdict
	if not holding then
		return "served"
	end
	return if now - c.from >= c.limit then "timeout" else "wait"
end

local function sorted(can: { number }): { [number]: boolean }
	local out: { [number]: boolean } = {}
	for _, s in can do
		out[s] = true
	end
	return out
end

-- Mutant of `mate`: starts at slot + 1 (the holder's freed slot is never refilled first).
local function mateFromNext(slot: number, teamSize: number, can: { [number]: boolean }): number?
	for k = 1, teamSize do
		local s = (slot - 1 + k) % teamSize + 1
		if can[s] then
			return s
		end
	end
	return nil
end

return function(test)
	test("the clock is GDD 3.10's 8 s (Config.Serve.Clock)", function()
		expect.equal(LIMIT, 8)
	end)

	test(
		"AFK holder: wait up to the limit (strict, as MatchSim's serveClock), timeout after; mutant >= caught",
		function()
			local c = ServeClock.start(7, 1, 100, LIMIT, true)
			for _, t in { 100, 104, 107.99, 100 + LIMIT } do
				expect.equal(held(t), "wait", `t {t}`)
			end
			expect.equal(held(100 + LIMIT + 1 / 60), "timeout")
			expect.equal(held(200), "timeout")
			-- mutant: >= times out a toss at exactly the limit, which MatchSim accepts
			expect.equal(checkGe(c, 100 + LIMIT, true), "timeout")
			expect.truthy(
				checkGe(c, 100 + LIMIT, true) ~= held(100 + LIMIT),
				"the >= mutant differs at the limit"
			)
		end
	)

	test("a toss ends the clock (served) at any time, even past the limit", function()
		local c = ServeClock.start(7, 1, 100, LIMIT, true)
		expect.equal(ServeClock.check(c, 101, true, false, false), "served")
		expect.equal(ServeClock.check(c, 100 + LIMIT + 5, true, false, false), "served")
	end)

	test("a toss waiting for the ground re-check (R-214) is never cut by the clock", function()
		local c = ServeClock.start(7, 1, 100, LIMIT, true)
		expect.equal(ServeClock.check(c, 100 + LIMIT + 0.01, true, true, true), "wait")
		-- the same frame with the wait ignored (mutant) would pass the serve away from a tossing player
		expect.equal(ServeClock.check(c, 100 + LIMIT + 0.01, true, true, false), "timeout")
	end)

	test("the holder left (or lost its slot): left at once, before the limit, whatever it holds", function()
		local c = ServeClock.start(7, 1, 100, LIMIT, true)
		expect.equal(ServeClock.check(c, 100.1, false, false, false), "left")
		expect.equal(ServeClock.check(c, 100.1, false, true, false), "left")
		expect.equal(ServeClock.check(c, 100.1, false, true, true), "left")
	end)

	test(
		"GiveServe false (no character): no_character at once, not a 'served' (the hold never started)",
		function()
			local c = ServeClock.start(7, 1, 100, LIMIT, false)
			expect.equal(ServeClock.check(c, 100, true, false, false), "no_character")
			-- mutant: without the given flag the empty hold reads as a toss and the match stalls
			local unflagged = ServeClock.start(7, 1, 100, LIMIT, true)
			expect.equal(ServeClock.check(unflagged, 100, true, false, false), "served")
		end
	)

	test(
		"mate: the next slot in rotation order that can serve, wrapping; the holder's slot only when marked",
		function()
			-- 3 v 3, the holder in slot 2 timed out; bots in 1 and 3
			expect.equal(ServeClock.mate(2, 3, sorted({ 1, 3 })), 3)
			-- holder in slot 3: wraps to 1
			expect.equal(ServeClock.mate(3, 3, sorted({ 1, 2 })), 1)
			-- 6 v 6, slots 3 and 4 are AFK / skipped humans
			expect.equal(ServeClock.mate(3, 6, sorted({ 1, 2, 5, 6 })), 5)
			-- left: the holder's own slot is marked (a mate fills it at the rally start) and comes first
			expect.equal(ServeClock.mate(2, 3, sorted({ 1, 2, 3 })), 2)
			expect.equal(
				mateFromNext(2, 3, sorted({ 1, 2, 3 })),
				3,
				"mutant: from slot + 1 skips the refilled slot"
			)
		end
	)

	test(
		"mate: nobody can serve -> nil (1 v N alone and AFK: the ServeClock fault); teamSize 0 -> nil",
		function()
			expect.equal(ServeClock.mate(1, 1, {}), nil)
			expect.equal(ServeClock.mate(2, 3, {}), nil)
			expect.equal(ServeClock.mate(1, 0, sorted({ 1 })), nil)
			-- 1 v N alone and left: its slot is refilled by a mate
			expect.equal(ServeClock.mate(1, 1, sorted({ 1 })), 1)
		end
	)

	test(
		"a chain of passes ends: every pass skips one more human, so mate runs out (no endless re-serve)",
		function()
			-- 3 humans, no bots, all AFK: slot 1 -> 2 -> 3 -> nil
			local can = sorted({ 2, 3 })
			local m1 = ServeClock.mate(1, 3, can)
			expect.equal(m1, 2)
			can[2] = nil
			local m2 = ServeClock.mate(2, 3, can)
			expect.equal(m2, 3)
			can[3] = nil
			expect.equal(ServeClock.mate(3, 3, can), nil)
		end
	)

	test(
		"T-268 K2 wiring: BotService starts the clock at the hand-out, checks it each step, passes / faults",
		function()
			local fs = require("@lune/fs")
			local bots = fs.readFile("src/server/Services/BotService.luau")
			local serve = fs.readFile("src/server/Services/ServeService.luau")
			local function has(src: string, needle: string, what: string)
				expect.truthy(string.find(src, needle, 1, true) ~= nil, what)
			end
			has(
				bots,
				"local given = not state.serveSkip[h.UserId] and PracticeService:GiveServe(h, SideSwap.sign(humanTeam))",
				"GiveServe's answer is kept (no_character), a skipped human isn't given the ball again"
			)
			has(
				bots,
				"state.serveClock = ServeClock.start(h.UserId, slot, g, Config.Serve.Clock, given)",
				"the clock starts at the hand-out"
			)
			has(
				bots,
				"local slot = mateSlot or serverIdx[serving]",
				"startRally serves the mate's slot this once"
			)
			has(bots, "startRally(serving, mate)", "a pass restarts the rally with the mate serving")
			has(
				bots,
				'state.pendingFault = { team = serving, fault = "ServeClock" }',
				"no mate: the serving team faults"
			)
			has(bots, "ServeService:IsTossWaiting(p)", "a waiting toss is passed to the clock")
			has(serve, "return ServeHold.isWaiting(state, player)", "IsTossWaiting reads ServeHold")
			-- the check runs every step, after the next-serve block (a fresh rally's clock is checked on its own frame)
			local stepAt = string.find(bots, "local function step()", 1, true) :: number
			local stepBody = string.sub(bots, stepAt, string.find(bots, "\nend\n", stepAt, true) :: number)
			has(stepBody, "checkServeClock(g)", "step checks the clock")
			-- every reset clears the clock: startRally, a point (onLanded), despawn (mode change)
			for _, fn in
				{ "local function startRally(", "local function onLanded(", "local function despawn()" }
			do
				local i = string.find(bots, fn, 1, true) :: number
				local body = string.sub(bots, i, string.find(bots, "\nend\n", i, true) :: number)
				has(body, "state.serveClock = nil", `{fn} clears the clock`)
			end
		end
	)
end
