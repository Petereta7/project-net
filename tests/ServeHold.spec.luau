--!strict
-- R-059: one serve ball. ServeHold is ServeService's holder state; these rows follow the call order ServeService /
-- BotService use (GiveBall = give, the Bots setMode / rally reset = clearAll then give, Actors.BotRemoving = remove).
-- Mutation sweep (STANDBY, Coder C): 24 hand-written mutants of src/shared/ServeHold.luau (holders, take, give, clearAll,
-- remove, new) against this spec, the only one that requires it. 22 killed before; the two `mutation:` rows below kill the
-- other two (new() starting with a live toss; give() wiping the toss rate-limit stamps) -> 24 of 24, none equivalent.

local ServeHold = require("../src/shared/ServeHold")
local expect = require("./expect")

local function sorted(list: { string }): string
	local c = table.clone(list)
	table.sort(c)
	return table.concat(c, ",")
end

return function(test)
	test("GiveBall A then GiveBall B: only B holds, A's hold is taken (attribute off)", function()
		local s = ServeHold.new() :: ServeHold.State<string>
		expect.equal(sorted(ServeHold.give(s, "A")), "")
		expect.equal(sorted(ServeHold.give(s, "B")), "A")
		expect.equal(sorted(ServeHold.holders(s)), "B")
		expect.equal(s.holding.A, nil)
	end)

	test("giving the holder the ball again takes nothing", function()
		local s = ServeHold.new() :: ServeHold.State<string>
		ServeHold.give(s, "A")
		expect.equal(sorted(ServeHold.give(s, "A")), "")
		expect.equal(sorted(ServeHold.holders(s)), "A")
	end)

	test("give ends the live toss (the ball in play is cleared)", function()
		local s = ServeHold.new() :: ServeHold.State<string>
		s.live = { player = "A", faulted = false }
		ServeHold.give(s, "B")
		expect.equal(s.live, nil)
	end)

	test(
		"human holds, then setMode Bots6 (clearAll + a bot's give): the human doesn't hold, one bot does",
		function()
			local s = ServeHold.new() :: ServeHold.State<string>
			ServeHold.give(s, "human")
			s.lastToss.human = 10
			expect.equal(sorted(ServeHold.clearAll(s)), "human")
			expect.equal(sorted(ServeHold.holders(s)), "")
			expect.equal(s.lastToss.human, nil)
			ServeHold.give(s, "bot-1")
			expect.equal(sorted(ServeHold.holders(s)), "bot-1")
		end
	)

	test("Bots -> Off while holding: clearAll leaves no hold and no live toss", function()
		local s = ServeHold.new() :: ServeHold.State<string>
		ServeHold.give(s, "human")
		s.live = { player = "bot-2", faulted = false }
		ServeHold.clearAll(s)
		expect.equal(#ServeHold.holders(s), 0)
		expect.equal(s.live, nil)
	end)

	test(
		"despawn (BotRemoving -> remove): no bot keys left in holding / lastToss, their live toss dropped",
		function()
			local s = ServeHold.new() :: ServeHold.State<string>
			ServeHold.give(s, "bot-1")
			s.lastToss["bot-1"] = 5
			s.lastToss["bot-2"] = 6
			s.lastToss.human = 7
			s.live = { player = "bot-2", faulted = false }
			expect.equal(ServeHold.remove(s, "bot-1"), true)
			expect.equal(ServeHold.remove(s, "bot-2"), false)
			expect.equal(s.holding["bot-1"], nil)
			expect.equal(s.lastToss["bot-1"], nil)
			expect.equal(s.lastToss["bot-2"], nil)
			expect.equal(s.lastToss.human, 7)
			expect.equal(s.live, nil)
		end
	)

	test("remove keeps someone else's live toss", function()
		local s = ServeHold.new() :: ServeHold.State<string>
		s.live = { player = "human", faulted = true }
		ServeHold.remove(s, "bot-1")
		local l = s.live
		expect.equal(l and l.player, "human")
	end)

	test("take: true once, then false", function()
		local s = ServeHold.new() :: ServeHold.State<string>
		ServeHold.give(s, "A")
		expect.equal(ServeHold.take(s, "A"), true)
		expect.equal(ServeHold.take(s, "A"), false)
	end)

	test("mutation: new() starts empty (no holder, no toss stamp, no live toss)", function()
		local s = ServeHold.new() :: ServeHold.State<string>
		expect.equal(#ServeHold.holders(s), 0)
		expect.equal(next(s.lastToss), nil)
		expect.equal(s.live, nil)
	end)

	test(
		"mutation: give keeps every toss stamp (a ball hand-off doesn't reset the toss rate limit)",
		function()
			local s = ServeHold.new() :: ServeHold.State<string>
			s.lastToss.A = 3
			s.lastToss.B = 4
			ServeHold.give(s, "A")
			ServeHold.give(s, "B")
			expect.equal(s.lastToss.A, 3)
			expect.equal(s.lastToss.B, 4)
		end
	)

	-- R-214: the toss's ground re-check (onToss -> wait; the next Heartbeat -> resume before re-entering onToss).
	test("R-214: wait -> resume true once, then false", function()
		local s = ServeHold.new() :: ServeHold.State<string>
		expect.equal(ServeHold.resume(s, "A"), false)
		ServeHold.wait(s, "A")
		expect.equal(ServeHold.resume(s, "A"), true)
		expect.equal(ServeHold.resume(s, "A"), false)
	end)

	test(
		"R-214 mutation: wait -> remove (the actor left) -> resume false (no re-check for a departed actor)",
		function()
			local s = ServeHold.new() :: ServeHold.State<string>
			ServeHold.give(s, "A")
			ServeHold.wait(s, "A")
			ServeHold.wait(s, "B")
			ServeHold.remove(s, "A")
			expect.equal(ServeHold.isWaiting(s, "A"), false)
			expect.equal(ServeHold.resume(s, "A"), false)
			expect.equal(ServeHold.resume(s, "B"), true) -- someone else's wait is kept
		end
	)

	test(
		"R-214: wait -> clearAll (mode change) -> resume true; the re-check finds no hold (toss_not_holding)",
		function()
			local s = ServeHold.new() :: ServeHold.State<string>
			ServeHold.give(s, "human")
			ServeHold.wait(s, "human")
			ServeHold.clearAll(s)
			expect.equal(ServeHold.resume(s, "human"), true)
			expect.equal(s.holding.human, nil) -- onToss's `not state.holding[player]` -> refuse("toss_not_holding")
		end
	)

	test(
		"R-214: a second toss while waiting reads the same flag (toss_waiting); after resume it doesn't",
		function()
			local s = ServeHold.new() :: ServeHold.State<string>
			ServeHold.give(s, "A")
			expect.equal(ServeHold.isWaiting(s, "A"), false)
			ServeHold.wait(s, "A")
			expect.equal(ServeHold.isWaiting(s, "A"), true) -- onToss: waitStart == nil and isWaiting -> refuse("toss_waiting")
			expect.equal(ServeHold.isWaiting(s, "B"), false)
			ServeHold.resume(s, "A")
			expect.equal(ServeHold.isWaiting(s, "A"), false)
		end
	)

	test("R-214 mutation: give / take don't drop a pending wait (the re-check still runs)", function()
		local s = ServeHold.new() :: ServeHold.State<string>
		ServeHold.wait(s, "A")
		ServeHold.give(s, "B")
		ServeHold.take(s, "A")
		expect.equal(ServeHold.isWaiting(s, "A"), true)
	end)
end
