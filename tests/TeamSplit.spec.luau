--!strict
-- A-187: tests/TeamSplit (per-team numbers of a crossed teamparams run) and PassDist.collect's team filter.
--   * labels: no teamParams -> the letter; {} -> "default"; a set -> BotParams.encode; Bot.DiveSearch is a BotParam;
--   * a hand-built crossed match: side-out / first-ball on the receiver, kill on the attacker, dig on the defender,
--     point and set shares; a "swap" event moves the labels with the bots;
--   * the pass filter: A's passes + B's passes = both teams' (PassDist), and TeamSplit's digIn / serveIn read them;
--   * merge adds ratios and splits.
-- Mutations (run once, reverted): see the notes at the end of the file.
local BotParams = require("./BotParams")
local BotTeam = require("../src/shared/BotTeam")
local PassDist = require("./PassDist")
local TeamSplit = require("./TeamSplit")
local expect = require("./expect")

local function v(p: Vector3): { number }
	return { p.X, p.Y, p.Z }
end

local function touch(team: string, kind: string, at: Vector3?, extra: { [string]: any }?): any
	local e: { [string]: any } =
		{ ev = "touch", team = team, kind = kind, contact = v(at or Vector3.zero), accepted = true }
	for k, x in extra or {} do
		e[k] = x
	end
	return e
end

-- a { w, n } ratio equals { w = w, n = n }
local function ratio(r: { w: number, n: number }, want: { w: number, n: number }, message: string?)
	expect.equal(r.w, want.w, `{message or ""} w`)
	expect.equal(r.n, want.n, `{message or ""} n`)
end

local TA = BotTeam.setterTarget(-1)
local TB = BotTeam.setterTarget(1)
local ON = "Bot.DiveSearch=1"

-- A = the search team (on), B = default (off).
local function header(): any
	return { ev = "header", seed = 1, teamParams = { A = { ["Bot.DiveSearch"] = 1 }, B = {} } }
end

-- Rally 1: A serves, B receives (exactly IN_SYSTEM studs off its target: in system), sets, spikes; A never touches again -> B's first-ball kill.
-- Rally 2: B serves, A receives, sets (in system), spikes; B digs (a Dive, 20 off), sets, spikes; A digs it (Receive,
-- then A's set 10 off), A spikes out -> B wins. Rally 3 (B serves again): ace.
local function match(): { any }
	return {
		header(),
		{ ev = "rally", serving = "A" },
		touch("A", "Serve", nil, { serve = true }),
		touch("B", "Receive"),
		touch("B", "Set", TB + Vector3.new(PassDist.IN_SYSTEM, 0, 0)),
		touch("B", "Spike"),
		{ ev = "point", team = "B" },
		{ ev = "rally", serving = "B" },
		touch("B", "Serve", nil, { serve = true }),
		touch("A", "Receive"),
		touch("A", "Set", TA),
		touch("A", "Spike"),
		touch("B", "Dive"),
		touch("B", "Set", TB + Vector3.new(0, 0, 20)),
		touch("B", "Spike"),
		touch("A", "Receive"),
		touch("A", "Set", TA + Vector3.new(10, 0, 0)),
		touch("A", "Spike"),
		{ ev = "point", team = "B" },
		{ ev = "rally", serving = "B" },
		touch("B", "Serve", nil, { serve = true }),
		{ ev = "point", team = "B", set = "B" },
	}
end

return function(test)
	test(
		"A-187: labels (letter without teamParams, default for {}, BotParams.encode); Bot.DiveSearch is a param",
		function()
			expect.equal(TeamSplit.labelOf(nil, "A"), "A")
			expect.equal(TeamSplit.labelOf({ A = {} }, "A"), "default")
			expect.equal(
				TeamSplit.labelOf({ A = { ["Bot.DiveSearch"] = 1 } }, "B"),
				"default",
				"a missing team = default"
			)
			expect.equal(TeamSplit.labelOf({ A = { ["Bot.DiveSearch"] = 1 } }, "A"), ON)
			expect.truthy(BotParams.isParam("Bot.DiveSearch"), "A-187: Bot.DiveSearch is a BotParam")
			local ok = BotParams.validate({ ["Bot.DiveSearch"] = 1 })
			expect.truthy(ok, "mode 1 validates")
			expect.equal((BotParams.validate({ ["Bot.DiveSearch"] = 1.5 })), false, "a mode is an integer")
		end
	)

	test(
		"A-187: a crossed match: side-out / first-ball on the receiver, kill on the attacker, dig on the defender",
		function()
			local s = TeamSplit.collect(match())
			local on, off = s[ON], s.default
			expect.truthy(on ~= nil and off ~= nil, "both labels")
			-- receiving: B received rally 1 (won, first ball); A received rallies 2 and 3 (lost both)
			ratio(off.m.sideOut, { w = 1, n = 1 }, "B side-out")
			ratio(off.m.firstBall, { w = 1, n = 1 }, "B first ball")
			ratio(on.m.sideOut, { w = 0, n = 2 }, "A side-out")
			ratio(on.m.firstBall, { w = 0, n = 2 }, "A first ball")
			-- attacks: B spiked twice (rally 1 kill; rally 2 dug by A), A twice (dug by B; the last one out)
			ratio(off.m.kill, { w = 1, n = 2 }, "B kills")
			ratio(on.m.kill, { w = 0, n = 2 }, "A kills")
			ratio(on.m.dig, { w = 1, n = 2 }, "A dug one of B's two attacks")
			ratio(off.m.dig, { w = 1, n = 2 }, "B dug A's first attack, not the one that went out")
			ratio(off.m.point, { w = 3, n = 3 }, "B won every rally")
			ratio(on.m.point, { w = 0, n = 3 })
			ratio(off.m.set, { w = 1, n = 1 }, "B won the set")
			ratio(on.m.set, { w = 0, n = 1 })
		end
	)

	test("A-187: pass distances per team; digIn / serveIn", function()
		local s = TeamSplit.collect(match())
		local on, off = s[ON], s.default
		expect.equal(#off.pass.serve.dists, 1, "B's serve pass")
		expect.near(off.pass.serve.dists[1], PassDist.IN_SYSTEM, 1e-9)
		ratio(off.m.serveIn, { w = 1, n = 1 }, "IN_SYSTEM itself is in system")
		expect.equal(#off.pass.dig.dists, 1, "B's dig")
		expect.near(off.pass.dig.dists[1], 20, 1e-9)
		expect.equal(#on.pass.serve.dists, 1, "A's serve pass")
		expect.near(on.pass.serve.dists[1], 0, 1e-9)
		expect.equal(#on.pass.dig.dists, 1, "A's dig")
		expect.near(on.pass.dig.dists[1], 10, 1e-9)
		ratio(on.m.serveIn, { w = 1, n = 1 })
		ratio(on.m.digIn, { w = 0, n = 1 }, "10 > IN_SYSTEM")
		ratio(off.m.digIn, { w = 0, n = 1 })
		-- the filter splits PassDist's both-team numbers exactly
		local both = PassDist.collect(match())
		local a, b = PassDist.collect(match(), "A"), PassDist.collect(match(), "B")
		for _, key in { "serve", "dig" } do
			expect.equal(#a[key].dists + #b[key].dists, #both[key].dists, key)
			expect.equal(a[key].noSecond + b[key].noSecond, both[key].noSecond, key)
		end
		-- noSecond goes to the passing team: B passes the serve and A touches next (an overpass)
		local over = PassDist.collect({
			{ ev = "rally", serving = "A" },
			touch("A", "Serve", nil, { serve = true }),
			touch("B", "Receive"),
			touch("A", "Receive"),
			{ ev = "rally", serving = "B" },
		}, "B")
		expect.equal(over.serve.noSecond, 1, "B's overpass")
		expect.equal(over.dig.noSecond, 0, "A's dig with no touch 2 is not B's")
	end)

	test("A-187: a swap moves the labels with the bots", function()
		local ev = match()
		table.insert(ev, { ev = "swap" })
		-- after the swap the search team plays as B: B serves, A (default) receives and kills first ball
		table.insert(ev, { ev = "rally", serving = "B" })
		table.insert(ev, touch("B", "Serve", nil, { serve = true }))
		table.insert(ev, touch("A", "Receive"))
		table.insert(ev, touch("A", "Set", TA + Vector3.new(0, 0, 4)))
		table.insert(ev, touch("A", "Spike"))
		table.insert(ev, { ev = "point", team = "A" })
		local s = TeamSplit.collect(ev)
		local on, off = s[ON], s.default
		ratio(off.m.sideOut, { w = 2, n = 2 }, "default received again (as A) and sided out")
		ratio(on.m.sideOut, { w = 0, n = 2 }, "the search team served")
		ratio(off.m.point, { w = 4, n = 4 })
		ratio(off.m.kill, { w = 2, n = 3 })
		expect.equal(#off.pass.serve.dists, 2, "default's serve passes on both sides")
		expect.near(off.pass.serve.dists[2], 4, 1e-9, "read against A's target after the swap")
		-- the passes before the swap keep their labels (B's 20-stud dig was default's, A's serve pass the search team's)
		expect.equal(#off.pass.dig.dists, 1)
		expect.near(off.pass.dig.dists[1], 20, 1e-9)
		expect.equal(#on.pass.serve.dists, 1)
		expect.near(on.pass.serve.dists[1], 0, 1e-9)
	end)

	test(
		"A-187: a serving-team Block keeps the first ball; a side-out after the server played it isn't one",
		function()
			local s = TeamSplit.collect({
				header(),
				-- rally 1: B's attack is blocked by A, B covers and kills: first ball (A's Block doesn't count as playing it)
				{ ev = "rally", serving = "A" },
				touch("A", "Serve", nil, { serve = true }),
				touch("B", "Receive"),
				touch("B", "Set", TB),
				touch("B", "Spike"),
				touch("A", "Block"),
				touch("B", "Receive"),
				touch("B", "Set", TB),
				touch("B", "Spike"),
				{ ev = "point", team = "B" },
				-- rally 2: A digs B's attack and attacks; B digs and kills: a side-out, not a first-ball one
				{ ev = "rally", serving = "A" },
				touch("A", "Serve", nil, { serve = true }),
				touch("B", "Receive"),
				touch("B", "Set", TB),
				touch("B", "Spike"),
				touch("A", "Receive"),
				touch("A", "Set", TA),
				touch("A", "Spike"),
				touch("B", "Dive"),
				touch("B", "Set", TB),
				touch("B", "Spike"),
				{ ev = "point", team = "B" },
			})
			local on, off = s[ON], s.default
			ratio(off.m.sideOut, { w = 2, n = 2 }, "B sided out twice")
			ratio(off.m.firstBall, { w = 1, n = 2 }, "only rally 1 was first ball")
			ratio(off.m.kill, { w = 2, n = 4 }, "the blocked-and-covered spike and the dug one aren't kills")
			ratio(on.m.dig, { w = 1, n = 4 }, "A's Block is not a dig; A dug one of B's four attacks")
			ratio(off.m.dig, { w = 1, n = 1 }, "B dug A's one attack")
			ratio(on.m.sideOut, { w = 0, n = 0 }, "A never received")
		end
	)

	test(
		"A-194: pre-dives per team: a started pre-dive dive, by the bot's header team, through a swap",
		function()
			local function dive(bot: number, predive: boolean?): any
				return { ev = "decision", bot = bot, action = "dive", params = { predive = predive } }
			end
			local ev = match()
			ev[1].teams = { A = { { id = 1 }, { id = 2 } }, B = { { id = 101 } } }
			table.insert(ev, dive(1, true))
			table.insert(ev, dive(2, true))
			table.insert(ev, dive(101, true))
			table.insert(ev, dive(101, nil)) -- a plain dive
			table.insert(
				ev,
				{ ev = "decision", bot = 1, action = "predive", params = { defence = "predive" } }
			) -- planned only
			table.insert(ev, { ev = "swap" })
			table.insert(ev, dive(1, true)) -- bot 1 plays as B now: still the search team's
			table.insert(ev, dive(999, true)) -- not in the header: nobody's
			local s = TeamSplit.collect(ev)
			expect.equal(s[ON].preDives, 3, "the search team's bots 1, 2, then 1 after the swap")
			expect.equal(s.default.preDives, 1, "bot 101's pre-dive; its plain dive doesn't count")
			local t = TeamSplit.newTally()
			TeamSplit.merge(t, s[ON])
			TeamSplit.merge(t, s.default)
			expect.equal(t.preDives, 4, "merge adds pre-dives")
		end
	)

	test("A-187: merge adds ratios and pass splits", function()
		local t = TeamSplit.newTally()
		local s = TeamSplit.collect(match())
		TeamSplit.merge(t, s.default)
		TeamSplit.merge(t, s.default)
		ratio(t.m.sideOut, { w = 2, n = 2 })
		ratio(t.m.dig, { w = 2, n = 4 })
		expect.equal(#t.pass.dig.dists, 2)
		ratio(t.m.digIn, { w = 0, n = 2 })
	end)
end

-- Mutations (A-187, run once, reverted; 13 of 13 killed): labels not swapped at a swap; no pass flush at the swap; dig
-- credited to the attacker; side-out credited to the server; a serving-team Block counted as playing the ball; first ball
-- = any side-out; {} labelled by encode (not "default"); in system strictly below IN_SYSTEM; set winner reversed; dig read
-- from .kill; merge drops w; PassDist's noSecond not filtered by team; PassDist's distances not filtered by team.
-- A-194 pre-dive count (run once, reverted): the predive test dropped (every dive) -> the pre-dive row; the label read
-- from the letter at the event (moves at a swap) -> the pre-dive row; merge drops preDives -> the pre-dive row.
