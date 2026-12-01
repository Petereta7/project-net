--!strict
-- T-096 part 3 (A-108 flag rule): MatchRecord.attackOutcome (the kill / dig / block / error rule summarise counts) and
-- KillTable (attack outcome by set option x tempo): labels from setplan + setcontact, "no set" / "unlabelled set",
-- the on-call share and the chosen option's slack, and totals equal to summarise's on the same log.

local KillTable = require("./KillTable")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

local frame = 0
local function touch(kind: string, team: string, who: number, serve: boolean?): any
	frame += 10
	return {
		ev = "touch",
		accepted = true,
		kind = kind,
		team = team,
		who = who,
		frame = frame,
		serve = serve == true,
	}
end

-- A rally: A serves, B receives, B's setter 101 sets with `plan` (setplan + setcontact unless `noLabel`), B's `hitter`
-- spikes, then `after` touches; `winner` wins.
local function rally(opts: {
	option: string?,
	tempo: string?,
	called: number?,
	hitter: number,
	after: { { any } }?,
	winner: string,
	noLabel: boolean?,
	slack: number?,
}): { any }
	local ev: { any } = { { ev = "rally", serving = "A", t = 0 } }
	table.insert(ev, touch("Serve", "A", 1, true))
	table.insert(ev, touch("Receive", "B", 103))
	local called = opts.called or opts.hitter
	if not opts.noLabel then
		table.insert(ev, {
			ev = "setplan",
			team = "B",
			setter = 101,
			hitter = called,
			option = opts.option,
			tempo = opts.tempo,
			options = {
				{ hitter = 999, option = "middle", tempo = "Quick", slack = -3 }, -- a decoy listed first
				{ hitter = called, option = opts.option, tempo = "Low", slack = 9 }, -- same hitter / option, other tempo
				{ hitter = called, option = opts.option, tempo = opts.tempo, slack = opts.slack or 0.5 },
			},
		})
	end
	local set = touch("Set", "B", 101)
	table.insert(ev, set)
	if not opts.noLabel then
		table.insert(
			ev,
			{ ev = "setcontact", team = "B", setter = 101, frame = set.frame, tempo = opts.tempo }
		)
	end
	table.insert(ev, touch("Spike", "B", opts.hitter))
	for _, a in opts.after or {} do
		table.insert(ev, touch(a[1], a[2], a[3]))
	end
	table.insert(ev, { ev = "point", team = opts.winner, reason = "In", t = frame })
	return ev
end

local function concat(rallies: { { any } }): { any }
	local out: { any } = { { ev = "header", seed = 1 } }
	for _, r in rallies do
		for _, e in r do
			table.insert(out, e)
		end
	end
	return out
end

local function outcome(after: { { any } }, winner: string): MatchRecord.AttackOutcome
	local touches = { touch("Set", "B", 101), touch("Spike", "B", 102) }
	for _, a in after do
		table.insert(touches, touch(a[1], a[2], a[3]))
	end
	return MatchRecord.attackOutcome(touches, 2, winner)
end

return function(test)
	test("attackOutcome: kill / dig / stuff / soft block dug / error / attacker plays it again", function()
		local o = outcome({}, "B") -- lands in
		expect.truthy(o.kill and not o.dug and not o.blockTouch and not o.error)
		o = outcome({}, "A") -- the spike's last touch, B lost: an error
		expect.truthy(o.error and not o.kill)
		o = outcome({ { "Block", "A", 2 } }, "A") -- stuffed
		expect.truthy(o.stuff and o.blockTouch and not o.kill and not o.error)
		o = outcome({ { "Block", "A", 2 } }, "B") -- block off, lands in: still a kill
		expect.truthy(o.kill and o.blockTouch and not o.stuff)
		o = outcome({ { "Block", "A", 2 }, { "Dive", "A", 4 }, { "Set", "A", 1 } }, "A") -- soft block dug
		expect.truthy(o.dug and o.blockTouch and not o.kill and not o.stuff)
		o = outcome({ { "Receive", "A", 3 } }, "B") -- a Receive that was the last touch is a shank, not a dig
		expect.truthy(o.kill and not o.dug)
		o = outcome({ { "Block", "A", 2 }, { "Receive", "B", 103 } }, "B") -- covered, won later: not this spike's kill
		expect.truthy(not o.kill and not o.dug)
	end)

	test(
		"labels: option x tempo from the setter's plan, legacy, no set, unlabelled set, on call, chosen slack",
		function()
			local t = KillTable.new()
			KillTable.addEvents(
				t,
				concat({
					rally({ option = "outside", tempo = "High", hitter = 102, winner = "B", slack = 0.4 }),
					rally({
						option = "outside",
						tempo = "High",
						hitter = 102,
						winner = "A",
						slack = 0.8,
						after = {
							{ "Dive", "A", 3 },
							{ "Set", "A", 1 },
						},
					}),
					rally({ option = "pipe", tempo = "Medium", called = 105, hitter = 104, winner = "B" }),
					rally({ option = "opposite", hitter = 104, winner = "B" }), -- no tempo: legacy
					rally({ hitter = 102, winner = "B", noLabel = true }),
				})
			)
			-- a second-ball attack (Receive -> Spike, no set)
			KillTable.addEvents(t, {
				{ ev = "rally", serving = "A", t = 0 },
				touch("Serve", "A", 1, true),
				touch("Receive", "B", 103),
				touch("Spike", "B", 102),
				{ ev = "point", team = "B", reason = "In", t = 1 },
			})
			local hi = t.rows["outside x High"]
			expect.equal(hi.attacks, 2)
			expect.equal(hi.kills, 1)
			expect.equal(hi.digs, 1)
			expect.equal(hi.onCall, 2)
			expect.near(hi.slack / hi.slackN, 0.6, 1e-9) -- the chosen option's slack, not the other option's -3
			local pm = t.rows["pipe x Medium"]
			expect.equal(pm.attacks, 1)
			expect.equal(pm.onCall, 0) -- 104 hit a set called for 105
			expect.equal(t.rows["opposite x legacy"].attacks, 1)
			expect.equal(t.rows["unlabelled set"].attacks, 1)
			expect.equal(t.rows["no set"].attacks, 1)
			expect.equal(t.total.attacks, 6)
			expect.equal(t.total.kills, 5)
			expect.equal(t.sets, 4)
			local lines = KillTable.report(t)
			expect.equal(#lines, 1 + 5 + 1) -- header, 5 labels, total
			expect.truthy(string.find(lines[#lines], "^total") ~= nil)
		end
	)

	test(
		"the other team's set doesn't label our spike; our label is by the Set touch's frame and setter",
		function()
			local t = KillTable.new()
			local ev = rally({ option = "outside", tempo = "High", hitter = 102, winner = "B" })
			-- an A setplan + setcontact at a different frame, after B's: must not relabel B's set
			table.insert(
				ev,
				2,
				{ ev = "setplan", team = "A", setter = 1, hitter = 2, option = "pipe", tempo = "Quick" }
			)
			table.insert(ev, 3, { ev = "setcontact", team = "A", setter = 1, frame = -5, tempo = "Quick" })
			KillTable.addEvents(t, concat({ ev }))
			expect.equal(t.rows["outside x High"].attacks, 1)
			expect.equal(t.rows["pipe x Quick"], nil)
			-- A's labelled set goes over the net and B attacks it at once: B's attack is "no set", not A's label
			local fA = frame + 30 -- the Set is the third touch below
			KillTable.addEvents(t, {
				{ ev = "rally", serving = "B", t = 0 },
				touch("Serve", "B", 101, true),
				touch("Receive", "A", 3),
				{ ev = "setplan", team = "A", setter = 1, hitter = 2, option = "outside", tempo = "Medium" },
				{ ev = "setcontact", team = "A", setter = 1, frame = fA, tempo = "Medium" },
				touch("Set", "A", 1),
				touch("Spike", "B", 104),
				{ ev = "point", team = "B", reason = "In", t = 1 },
			})
			expect.equal(t.rows["no set"].attacks, 1)
			expect.equal(t.rows["outside x Medium"], nil)
			-- B's plan named setter 101 but 105 set it: the option is "none" (the plan wasn't this setter's), not on call
			local f5 = frame + 30
			KillTable.addEvents(t, {
				{ ev = "rally", serving = "A", t = 0 },
				touch("Serve", "A", 1, true),
				touch("Receive", "B", 101),
				{
					ev = "setplan",
					team = "B",
					setter = 101,
					hitter = 102,
					option = "outside",
					tempo = "High",
				},
				{ ev = "setcontact", team = "B", setter = 105, frame = f5, tempo = "High" },
				touch("Set", "B", 105),
				touch("Spike", "B", 102),
				{ ev = "point", team = "B", reason = "In", t = 1 },
			})
			expect.equal(t.rows["none x High"].attacks, 1)
			expect.equal(t.rows["none x High"].onCall, 0)
			expect.equal(t.rows["outside x High"].attacks, 1)
		end
	)

	test(
		"totals equal MatchRecord.summarise's attacks / kills / digs / block touches on the same log",
		function()
			local log = concat({
				rally({ option = "outside", tempo = "High", hitter = 102, winner = "B" }),
				rally({
					option = "outside",
					tempo = "Medium",
					hitter = 102,
					winner = "A",
					after = { { "Block", "A", 2 } },
				}),
				rally({
					option = "pipe",
					tempo = "Medium",
					hitter = 105,
					winner = "A",
					after = {
						{ "Receive", "A", 3 },
						{ "Set", "A", 1 },
						{ "Spike", "A", 2 },
					},
				}),
				rally({
					option = "middle",
					tempo = "Quick",
					hitter = 103,
					winner = "B",
					after = { { "Block", "A", 4 } },
				}),
				rally({ option = "opposite", hitter = 104, winner = "A" }),
			})
			local t = KillTable.new()
			KillTable.addEvents(t, log)
			local c = MatchRecord.summarise({ log }).counts
			expect.equal(t.total.attacks, c.attacks)
			expect.equal(t.total.kills, c.kills)
			expect.equal(t.total.digs, c.digs)
			expect.equal(t.total.blockTouches, c.blockTouches)
			expect.equal(t.total.stuffs, c.stuffBlocks)
			expect.equal(t.total.errors, c.attackErrors)
			expect.equal(c.attacks, 6) -- 5 B spikes + A's counter
			expect.equal(t.rows["no set"], nil) -- A's counter came off A's own set (unlabelled), not "no set"
			expect.equal(t.rows["unlabelled set"].attacks, 1)
		end
	)

	test(
		"timing: the hitter's own attack decision after our pass to the setter (plan lag, lead, jump charge, full share, tau)",
		function()
			local function timed(
				tSet: number,
				decisions: { { any } },
				tSpike: number,
				option: string,
				tempo: string
			): { any }
				local ev = rally({ option = option, tempo = tempo, hitter = 102, winner = "B" })
				local out: { any } = {}
				for _, e in ev do
					if e.ev == "touch" and e.kind == "Receive" then
						e.t = tSet - 0.8 -- the pass to the setter
					end
					if e.ev == "touch" and e.kind == "Set" then
						e.t = tSet
						for _, d in decisions do -- { t, bot, jumpCharge, jumpAt, contactAt }, before the Set in the log
							table.insert(out, {
								ev = "decision",
								action = "attack",
								bot = d[2],
								t = d[1],
								params = { jumpCharge = d[3], jumpAt = d[4], contactAt = d[5] },
							})
						end
					elseif e.ev == "touch" and e.kind == "Spike" then
						e.t = tSpike
					end
					table.insert(out, e)
				end
				return out
			end
			local log = concat({
				-- 102's stale plan (before the Set) is replaced by its replan 0.02 s after it; 103's later plan is not 102's
				timed(
					1.0,
					{ { 0.5, 102, 1, 0.9, 1.4 }, { 1.02, 102, 0.5, 1.5, 1.8 }, { 1.03, 103, 1, 1.6, 2.1 } },
					1.84,
					"outside",
					"Medium"
				),
				-- the setter-call rule: a plan made at the pass (after it, before the Set) counts, plan lag < 0
				timed(5.0, { { 4.6, 102, 0.5, 5.2, 5.5 } }, 5.9, "outside", "Medium"),
				-- a full jump
				timed(9.0, { { 9.025, 102, 1, 9.4, 9.8 } }, 9.95, "outside", "High"),
				-- only a plan made before the pass (an earlier attack's): no timing
				timed(13.0, { { 12.0, 102, 1, 13.4, 13.8 } }, 13.9, "outside", "High"),
			})
			local t = KillTable.new()
			KillTable.addEvents(t, log)
			local m = t.rows["outside x Medium"]
			expect.equal(m.attacks, 2)
			expect.equal(m.timedN, 2)
			expect.near(m.planLag, 0.02 - 0.4, 1e-9)
			expect.near(m.lead, 0.84 + 0.9, 1e-9)
			expect.near(m.jumpCharge, 1.0, 1e-9)
			expect.equal(m.fullJump, 0)
			expect.near(m.tau, 0.3 + 0.3, 1e-9)
			local h = t.rows["outside x High"]
			expect.equal(h.attacks, 2)
			expect.equal(h.timedN, 1)
			expect.equal(h.fullJump, 1)
			expect.near(h.tau, 0.4, 1e-9)
			expect.equal(t.total.timedN, 3)
			local lines = KillTable.report(t)
			expect.truthy(string.find(lines[1], "jump c", 1, true) ~= nil)
		end
	)
end
