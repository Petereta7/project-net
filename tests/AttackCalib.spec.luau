--!strict
-- T-158 step 1: AttackCalib (set attacks by option x blockers charged x pass, apes by blockers x planned quality, next
-- to their real outcome): bin edges, a set attack matched to its own plan (ApeCalib's rule, flag 0 plans), the chosen
-- option's blockers, the value at the pass, apes, the skip counters and the report.

local AttackCalib = require("./AttackCalib")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local expect = require("./expect")

local function touch(kind: string, team: string, who: number): any
	return {
		ev = "touch",
		accepted = true,
		kind = kind,
		team = team,
		who = who,
		serve = kind == "Serve",
		contact = { 20, 5, 0 },
		v0 = { 0, 0, 0 },
	}
end

-- A flag-0 setplan of team B (no ape fields): chose `option` for `hitter`, every option charged `blockers` except the
-- chosen one, charged `chosenBlockers`.
local function plan(option: string, hitter: number, chosenBlockers: number, passError: number): any
	local options = {}
	for k, o in { "outside", "middle", "opposite", "pipe" } do
		table.insert(options, {
			option = o,
			hitter = 101 + k,
			blockers = if o == option and 101 + k == hitter then chosenBlockers else 3,
			slack = 0.5,
			dist = 10,
		})
	end
	return {
		ev = "setplan",
		team = "B",
		setter = 101,
		option = option,
		hitter = hitter,
		passError = passError,
		options = options,
	}
end

local function rally(list: { any }, winner: string): { any }
	local ev: { any } = { { ev = "rally", serving = "A", t = 0 } }
	for _, e in list do
		table.insert(ev, e)
	end
	table.insert(ev, { ev = "point", team = winner, reason = "In", t = 1 })
	return ev
end

-- Team B: receive, a re-planned set, the attack. The first plan (outside to 102, 2 blockers) was replaced by the
-- plan before the Set (middle to 103, 0 blockers): the attack by 103 belongs to the second.
local function setRally(winner: string): { any }
	return rally({
		touch("Serve", "A", 1),
		touch("Receive", "B", 104),
		plan("outside", 102, 2, 1.5),
		plan("middle", 103, 0, 1.5),
		touch("Set", "B", 101),
		touch("Spike", "B", 103),
	}, winner)
end

return function(test)
	test(
		"bins: blockers 0 / 1 / 2 / 3+, quality < 0.5 / 0.5-0.8 / >= 0.8, pass good <= radius, -1 = bad",
		function()
			expect.equal(AttackCalib.blockersBin(0), 0)
			expect.equal(AttackCalib.blockersBin(2), 2)
			expect.equal(AttackCalib.blockersBin(3), 3)
			expect.equal(AttackCalib.blockersBin(5), 3)
			expect.equal(AttackCalib.apeKey(1, 0.49), "b1/q1")
			expect.equal(AttackCalib.apeKey(1, 0.5), "b1/q2")
			expect.equal(AttackCalib.apeKey(0, 0.79), "b0/q2")
			expect.equal(AttackCalib.apeKey(4, 0.8), "b3/q3")
			local r = Config.Bot.PassQualityRadius
			expect.equal(AttackCalib.badPass(r), false)
			expect.equal(AttackCalib.badPass(r + 0.01), true)
			expect.equal(AttackCalib.badPass(0), false)
			expect.equal(AttackCalib.badPass(-1), true) -- out of system
			expect.equal(AttackCalib.setKey("pipe", 1, true), "pipe/b1/bad")
		end
	)

	-- Mutation (seen, restored): AttackCalib._firstPlanForTests = true (the rally's first plan) -> this row fails
	-- (outside/b2/good gets the attack as a swap, middle/b0/good has none).
	test(
		"set: matched to its own plan (the last before the Set), the chosen option's blockers, value at the pass",
		function()
			local t = AttackCalib.new()
			AttackCalib.addEvents(t, setRally("B"))
			expect.equal(t.unmatched.set, 0)
			expect.equal(t.otherHitter, 0)
			expect.equal(t.cells.set["outside/b2/good"], nil)
			local c = t.cells.set["middle/b0/good"]
			expect.truthy(c ~= nil, "cell middle / 0 blockers / good pass")
			local cell = c :: AttackCalib.Cell
			expect.equal(cell.n, 1)
			expect.equal(cell.kills, 1)
			expect.equal(cell.errors, 0)
			expect.equal(cell.swaps, 0)
			local v =
				BotTeam.setValue({ option = "middle", hitter = 103, ready = true, blockers = 0 }, 1.5) :: number
			expect.near(cell.value, v, 1e-12)
		end
	)

	test("mutation hook: the first plan of the rally takes the attack (the row above would fail)", function()
		AttackCalib._firstPlanForTests = true
		local t = AttackCalib.new()
		AttackCalib.addEvents(t, setRally("B"))
		AttackCalib._firstPlanForTests = false
		-- the first plan named 102 (outside, 2 blockers), so 103's attack lands there as a swap and middle/b0 stays empty
		expect.equal(t.otherHitter, 1)
		expect.equal(t.cells.set["middle/b0/good"], nil)
		expect.equal((t.cells.set["outside/b2/good"] :: AttackCalib.Cell).swaps, 1)
	end)

	test(
		"set: bad pass (out of system) bins as bad, value with the out-of-system bonus; a lost attack is an error",
		function()
			local t = AttackCalib.new()
			AttackCalib.addEvents(
				t,
				rally({
					touch("Serve", "A", 1),
					touch("Receive", "B", 104),
					plan("outside", 102, 1, -1),
					touch("Set", "B", 101),
					touch("Spike", "B", 102),
				}, "A")
			)
			local cell = t.cells.set["outside/b1/bad"] :: AttackCalib.Cell
			expect.truthy(cell ~= nil, "cell outside / 1 blocker / bad")
			expect.equal(cell.kills, 0)
			expect.equal(cell.errors, 1)
			local v = Config.Bot.SetValue.outside - Config.Bot.BlockerCost + Config.Bot.OutOfSystemBonus
			expect.near(cell.value, v, 1e-12)
		end
	)

	test(
		"set: another hitter than planned stays in the plan's cell as a swap; no entry / no plan are counted, not binned",
		function()
			local t = AttackCalib.new()
			local noEntry = plan("pipe", 105, 0, 2)
			noEntry.hitter = 109 -- a plan whose choice has no options entry (no option ready / a "Max" set)
			AttackCalib.addEvents(
				t,
				rally({
					touch("Receive", "B", 104),
					plan("outside", 102, 0, 2),
					touch("Set", "B", 101),
					touch("Spike", "B", 104), -- not the planned 102
				}, "B")
			)
			AttackCalib.addEvents(
				t,
				rally(
					{ touch("Receive", "B", 104), noEntry, touch("Set", "B", 101), touch("Spike", "B", 109) },
					"B"
				)
			)
			AttackCalib.addEvents(
				t,
				rally({ touch("Receive", "B", 104), touch("Set", "B", 101), touch("Spike", "B", 102) }, "B")
			)
			expect.equal(t.otherHitter, 1)
			expect.equal(t.noEntry, 1)
			expect.equal(t.unmatched.set, 1)
			local swapped = t.cells.set["outside/b0/good"] :: AttackCalib.Cell
			expect.truthy(swapped ~= nil, "the swapped attack is in its plan's cell")
			expect.equal(swapped.n, 1)
			expect.equal(swapped.swaps, 1)
			local cells = 0
			for _ in t.cells.set do
				cells += 1
			end
			expect.equal(cells, 1)
		end
	)

	test(
		"ape: its own plan's blockers x quality, value = apeValue; a plan that took no ape doesn't match it",
		function()
			local t = AttackCalib.new()
			local apePlan = plan("outside", 102, 0, 1)
			apePlan.apeLooked, apePlan.apeValue, apePlan.apeQuality, apePlan.apeBlockers = true, 0.42, 0.9, 1
			apePlan.ape = 103
			AttackCalib.addEvents(
				t,
				rally(
					{ touch("Serve", "A", 1), touch("Receive", "B", 104), apePlan, touch("Spike", "B", 103) },
					"B"
				)
			)
			AttackCalib.addEvents(
				t,
				rally({
					touch("Serve", "A", 1),
					touch("Receive", "B", 104),
					plan("outside", 102, 0, 1),
					touch("Spike", "B", 103),
				}, "A")
			)
			local cell = t.cells.ape["b1/q3"] :: AttackCalib.Cell
			expect.truthy(cell ~= nil, "cell 1 blocker / quality >= 0.8")
			expect.equal(cell.n, 1)
			expect.equal(cell.kills, 1)
			expect.near(cell.value, 0.42, 1e-12)
			expect.equal(t.unmatched.ape, 1)
		end
	)

	test("report: counts line, both sections, small cells marked", function()
		local t = AttackCalib.new()
		AttackCalib.addEvents(t, setRally("B"))
		local text = table.concat(AttackCalib.report(t), "\n")
		expect.truthy(string.find(text, "set attacks: unmatched (no plan) 0", 1, true) ~= nil, text)
		expect.truthy(string.find(text, "swap", 1, true) ~= nil, text)
		expect.truthy(string.find(text, "middle/b0/good", 1, true) ~= nil, text)
		expect.truthy(string.find(text, "(n < 50)", 1, true) ~= nil, text)
		expect.truthy(string.find(text, "ape: blockers charged", 1, true) ~= nil, text)
	end)
end
