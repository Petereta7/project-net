--!strict
-- R-063 addendum: tests/PassDist (pass distance from the setter target, read from MatchLog events).
--   * a serve, its receive and the set: one "serve" pass at the set contact's distance to setterTarget;
--   * a dig after an attack: a "dig" pass; a block touch doesn't count (the touch after it is touch 1);
--   * a pass with no touch 2 (the other team touches next / the rally ends): noSecond;
--   * rejected touches are skipped; median / report numbers.
-- Mutations (run once, reverted): a Block counted as a team touch -> the block row fails; no close() on a team change ->
-- the no-touch-2 row fails; afterServe never set -> 3 rows fail. Equivalent: the block branch's count = 0 (a block always
-- changes the team, which already resets the count) and `count == 2` -> `>= 2` (pending is nil after touch 2).
local BotTeam = require("../src/shared/BotTeam")
local PassDist = require("./PassDist")
local expect = require("./expect")

local function v(p: Vector3): { number }
	return { p.X, p.Y, p.Z }
end

local function touch(team: string, kind: string, at: Vector3, extra: { [string]: any }?): any
	local e: { [string]: any } = { ev = "touch", team = team, kind = kind, contact = v(at), accepted = true }
	for k, x in extra or {} do
		e[k] = x
	end
	return e
end

local TA = BotTeam.setterTarget(-1)
local TB = BotTeam.setterTarget(1)

return function(test)
	test("R-063 addendum: serve -> receive -> set: one serve pass at the set contact's distance", function()
		local s = PassDist.collect({
			{ ev = "rally", n = 1 },
			touch("A", "Serve", Vector3.new(-40, 5, 0), { serve = true }),
			touch("B", "Receive", Vector3.new(20, 2, 3)),
			touch("B", "Set", TB + Vector3.new(3, 4, 4)),
			touch("B", "Spike", Vector3.new(4, 12, 0)),
		})
		expect.equal(#s.serve.dists, 1, "one serve pass")
		expect.near(s.serve.dists[1], 5, 1e-9, "3-4-5 off the target (flat)")
		expect.equal(#s.dig.dists, 0, "no dig")
	end)

	test("R-063 addendum: a dig after an attack; a block touch doesn't count", function()
		local s = PassDist.collect({
			{ ev = "rally", n = 1 },
			touch("A", "Serve", Vector3.new(-40, 5, 0), { serve = true }),
			touch("B", "Receive", Vector3.new(20, 2, 3)),
			touch("B", "Set", TB),
			touch("B", "Spike", Vector3.new(4, 12, 0)),
			touch("A", "Block", Vector3.new(-1, 11, 0)),
			touch("A", "Dig", Vector3.new(-20, 2, 0)),
			touch("A", "Set", TA + Vector3.new(0, 0, 10)),
			{ ev = "touch", team = "A", kind = "Spike", accepted = false, contact = v(Vector3.zero) },
		})
		expect.equal(#s.serve.dists, 1, "the serve pass")
		expect.equal(#s.dig.dists, 1, "the dig after the block")
		expect.near(s.dig.dists[1], 10, 1e-9, "10 off")
	end)

	test("R-063 addendum: no touch 2 (other team next, rally end) -> noSecond", function()
		local s = PassDist.collect({
			{ ev = "rally", n = 1 },
			touch("A", "Serve", Vector3.new(-40, 5, 0), { serve = true }),
			touch("B", "Receive", Vector3.new(20, 2, 3)),
			touch("A", "Dig", Vector3.new(-20, 2, 0)),
			{ ev = "rally", n = 2 },
		})
		expect.equal(s.serve.noSecond, 1, "overpass: serve pass has no touch 2")
		expect.equal(s.dig.noSecond, 1, "the dig died at the rally end")
	end)

	test("R-063 addendum: median and report", function()
		expect.equal(PassDist.median({}), nil)
		expect.near(PassDist.median({ 3, 1, 2 }) :: number, 2, 0)
		expect.near(PassDist.median({ 4, 1, 2, 3 }) :: number, 2.5, 0)
		local lines = PassDist.report({
			serve = { dists = { 1, 9, 7, 20 }, noSecond = 2 },
			dig = { dists = {}, noSecond = 0 },
		})
		expect.truthy(string.find(lines[1], "passes     4", 1, true) ~= nil, lines[1])
		expect.truthy(string.find(lines[1], "50.0 %", 1, true) ~= nil, lines[1])
		expect.truthy(string.find(lines[1], "median  8.00", 1, true) ~= nil, lines[1])
	end)
end
