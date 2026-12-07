--!strict
-- R-165 (live game: 0 jump sets in 101 bot sets with Bot.JumpSet 1; the sim ~5-7 %):
--   * JumpSetTally: one count per pass (a replan of the same ball overwrites, a new ball closes it), the open ball in
--     the counts, contacts / air / executed, the reasons summed, the printed line.
--   * BotBrain.jumpSetCandidates / jumpSetPick `why`: each turned-down charge / jump counted under its first failing
--     rule; the result is the same with or without `why`.
--   * BotViewOf: busy / zoneUntil rules (BotService's NetZoneUntil 0 = MatchSim's nil).
--   * Live vs sim world: at every plan point of a 6v6 match, the views BotService's view() builds from what it reads
--     (PlayerStateService stamina, the NetZoneUntil attribute, the body's air / dive / charge) are MatchSim's views
--     field by field, and the setters' jump set candidates on both worlds are the same.
--   * MatchSim: the tally's numbers agree with the match (contacts = bot Set touches, executed = airborne jump-set
--     contacts in the log, picked >= executed > 0 with JumpSet 1; nothing looked for with JumpSet 0).
--   * R-165 step 3: every closed pick ends as exec / ground / task / none (the first set contact after the pick decides);
--     in the sim, picked = executed + lost (+ the open ball's pending pick).

local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local BotViewOf = require("../src/shared/BotViewOf")
local JumpSetTally = require("../src/shared/JumpSetTally")
local MatchLog = require("../src/shared/MatchLog")
local Tune = require("../src/shared/Tune")
local Zone = require("../src/shared/Zone")
local MatchRecord = require("./MatchRecord")
local MatchSim = require("./MatchSim")
local expect = require("./expect")

local function same(a: any, b: any, what: string)
	for k, x in a do
		expect.truthy(x == b[k], `{what}: {k} {x} vs {b[k]}`)
	end
	for k, y in b do
		expect.truthy(a[k] == y, `{what}: {k} {a[k]} vs {y}`)
	end
end

return function(test)
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	test = require("./SpikePre226")(test, {
		"MatchSim: the tally agrees with the match (JumpSet 1 and 0)",
	})
	test("JumpSetTally: one count per pass, replans overwrite, the open pass counts, the line", function()
		local t = JumpSetTally.new()
		local k1, k2, k3 = {}, {}, {}
		JumpSetTally.plan(t, "A", k1, true, 2, true, { drift = 1 })
		JumpSetTally.plan(t, "A", k1, true, 0, false, { reach = 3 }) -- a replan of the same ball overwrites
		local c = JumpSetTally.counts(t, "A")
		expect.equal(c.planned, 1, "one pass")
		expect.equal(c.candidates, 0, "the last plan's candidates")
		expect.equal(c.picked, 0, "the last plan's pick")
		expect.equal(c.why.reach, 3, "the last plan's reasons")
		expect.equal(c.why.drift, nil, "the overwritten plan's reasons are gone")
		JumpSetTally.plan(t, "A", k2, true, 3, true, { drift = 2 }) -- a new ball closes k1
		JumpSetTally.plan(t, "A", k3, false, 0, false, nil) -- out of system / flag off
		JumpSetTally.plan(t, "B", k3, true, 1, false, { value = 1 })
		JumpSetTally.contact(t, "A", true, true)
		JumpSetTally.contact(t, "A", false, false)
		JumpSetTally.contact(t, "A", true, false) -- a jump set task that contacted on the ground: not executed
		JumpSetTally.contact(t, "B", false, true) -- airborne without a jump set task: air, not executed
		c = JumpSetTally.counts(t, "A")
		expect.equal(c.planned, 3, "A passes")
		expect.equal(c.inSystem, 2, "A in system")
		expect.equal(c.candidates, 1, "A with a candidate")
		expect.equal(c.picked, 1, "A picked")
		expect.equal(c.executed, 1, "A executed")
		expect.equal(c.contacts, 3, "A contacts")
		expect.equal(c.air, 1, "A air")
		expect.equal(c.why.reach, 3, "A reach")
		expect.equal(c.why.drift, 2, "A drift")
		local d = JumpSetTally.counts(t, "B")
		expect.equal(d.planned, 1, "B passes")
		expect.equal(d.executed, 0, "B executed")
		expect.equal(d.air, 1, "B air")
		-- counts() is a read: calling it twice changes nothing
		same(JumpSetTally.counts(t, "A").why, c.why, "counts is a read")
		expect.equal(JumpSetTally.counts(t, "A").planned, 3, "counts is a read")
		expect.equal(
			JumpSetTally.line(t, { "A", "B" }),
			"A planned 3 in 2 cand 1 picked 1 exec 1 air 1/3 (no: drift 2, reach 3) (lost: none 1)"
				.. " | B planned 1 in 1 cand 1 picked 0 exec 0 air 1/1 (no: value 1)",
			"the line"
		)
		expect.equal(
			JumpSetTally.line(JumpSetTally.new(), { "A" }),
			"A planned 0 in 0 cand 0 picked 0 exec 0 air 0/0",
			"an empty team"
		)
	end)

	test(
		"R-165 step 3: each closed pick's outcome (exec / ground / task / none), the first contact decides",
		function()
			local t = JumpSetTally.new()
			local k = { {}, {}, {}, {}, {}, {}, {} }
			JumpSetTally.plan(t, "A", k[1], true, 1, true, nil)
			JumpSetTally.contact(t, "A", true, true) -- exec: not lost
			JumpSetTally.contact(t, "A", true, false) -- a 2nd contact on the same entry decides nothing
			JumpSetTally.plan(t, "A", k[2], true, 1, true, nil)
			JumpSetTally.contact(t, "A", true, false) -- the jump set task, on the ground
			JumpSetTally.plan(t, "A", k[3], true, 1, true, nil)
			JumpSetTally.contact(t, "A", false, true) -- airborne, but the task lost the jump: "task"
			JumpSetTally.plan(t, "A", k[4], true, 1, true, nil)
			JumpSetTally.plan(t, "A", k[4], true, 1, true, nil) -- replanned, still picked
			JumpSetTally.plan(t, "A", k[5], true, 1, false, nil) -- k4 closed with no set contact: "none"
			JumpSetTally.contact(t, "A", false, false) -- k5 not picked: no outcome
			JumpSetTally.plan(t, "A", k[6], true, 1, true, nil)
			JumpSetTally.contact(t, "A", true, true)
			JumpSetTally.plan(t, "A", k[6], true, 1, true, nil) -- a replan after the contact keeps "exec"
			JumpSetTally.plan(t, "A", k[7], true, 1, true, nil) -- open and pending: not lost yet
			local c = JumpSetTally.counts(t, "A")
			same(c.lost, { ground = 1, task = 1, none = 1 }, "lost outcomes")
			expect.equal(c.picked, 6, "picked (open included)")
			expect.equal(c.executed, 2, "executed")
			expect.equal(c.picked, c.executed + 3 + 1, "picked = exec + lost + the pending open pick")
			JumpSetTally.plan(t, "A", k[1], true, 0, false, nil) -- closes k7 with no contact
			same(
				JumpSetTally.counts(t, "A").lost,
				{ ground = 1, task = 1, none = 2 },
				"the pending pick closed: none"
			)
			local u = JumpSetTally.new()
			JumpSetTally.plan(u, "B", k[1], true, 1, true, nil)
			JumpSetTally.contact(u, "A", true, false) -- the other team's contact decides nothing for B
			JumpSetTally.plan(u, "B", k[2], true, 0, false, nil)
			same(JumpSetTally.counts(u, "B").lost, { none = 1 }, "per team")
			expect.equal(
				JumpSetTally.line(u, { "B" }),
				"B planned 2 in 2 cand 1 picked 1 exec 0 air 0/0 (lost: none 1)",
				"the line names the lost picks"
			)
		end
	)

	-- mutation: STANDBY sweep (Coder B, Dec 5): 32 line-targeted mutants over src/shared/JumpSetTally.luau; 27 killed by the rows
	-- above, these 5 survived and this row kills each: addWhy's sum (`n` for `(into[k] or 0) + n`), plan's `why` clone
	-- (`why or {}`), contact's `e.picked` test (an unpicked plan's contact becomes the outcome a later replan's pick inherits),
	-- counts' `lost` clone, and line's `table.sort` (the reasons in hash order).
	test(
		"mutation: reasons sum over passes, the tally owns its tables, a contact before the pick decides nothing, sorted line",
		function()
			local t = JumpSetTally.new()
			local why = { drift = 1, reach = 2 }
			JumpSetTally.plan(t, "A", {}, true, 1, false, why)
			why.drift, why.time = 50, 7 -- the caller reuses its table: the tally kept a copy
			JumpSetTally.plan(t, "A", {}, true, 1, false, { drift = 3 }) -- closes the first pass
			JumpSetTally.plan(t, "A", {}, true, 1, false, { drift = 4, reach = 1 }) -- closes the second
			same(
				JumpSetTally.counts(t, "A").why,
				{ drift = 8, reach = 3 },
				"reasons summed over 3 passes, the copy kept"
			)

			local u = JumpSetTally.new()
			local k = {}
			JumpSetTally.plan(u, "A", k, true, 1, false, nil)
			JumpSetTally.contact(u, "A", false, false) -- the set contact, before any pick: decides nothing
			JumpSetTally.plan(u, "A", k, true, 1, true, nil) -- a replan after the contact picks a jump
			JumpSetTally.plan(u, "A", {}, true, 0, false, nil) -- closes it with no contact after the pick
			local lost = JumpSetTally.counts(u, "A").lost
			same(lost, { none = 1 }, "no set contact after the pick: none")
			lost.none, lost.task = 99, 1 -- the caller writes into what counts returned
			same(JumpSetTally.counts(u, "A").lost, { none = 1 }, "counts' lost is a copy")

			local s = JumpSetTally.new()
			JumpSetTally.plan(s, "A", {}, true, 1, false, {
				value = 1,
				time = 2,
				stamina = 3,
				reach = 4,
				passOff = 5,
				net = 6,
				move = 7,
				lower = 8,
				later = 9,
				higher = 10,
				drift = 11,
			})
			expect.equal(
				JumpSetTally.line(s, { "A" }),
				"A planned 1 in 1 cand 1 picked 0 exec 0 air 0/0 (no: drift 11, higher 10, later 9, lower 8, move 7, net 6,"
					.. " passOff 5, reach 4, stamina 3, time 2, value 1)",
				"the reasons sorted by name"
			)
		end
	)

	test("jumpSetPick why: each jump counted under its first failing rule, same pick", function()
		local dummy = {} :: any
		local stand: BotBrain.SetPick = { t = 1.0, y = 4.6, drift = 4, value = 0.2, passOff = 4 }
		local function jump(over: { [string]: any }): BotBrain.SetPick
			local j: any = { t = 0.8, y = 14.6, drift = 1.5, value = 0.2, passOff = 4, jump = dummy }
			for k, v in over do
				j[k] = v
			end
			return j
		end
		local js = {
			jump({ y = 15 }), -- taken
			jump({ y = 14 }), -- passes but lower than the taken one: "higher"
			jump({ value = 0.1 }), -- "value"
			jump({ t = 1.0 }), -- "later"
			jump({ y = 4.6 }), -- "lower"
			jump({ drift = 6.5 }), -- "drift" (4 + 2 slack < 6.5)
			{ t = 0.5, y = 20, drift = 0, value = 0.2, passOff = 4 } :: BotBrain.SetPick, -- the stand itself: not a jump
		}
		local why = {}
		local best = BotBrain.jumpSetPick(stand, js, why)
		expect.truthy(best == js[1], "the highest passing jump")
		expect.truthy(BotBrain.jumpSetPick(stand, js) == best, "same pick without why")
		same(why, { higher = 1, value = 1, later = 1, lower = 1, drift = 1 }, "reasons")
		local off = {}
		local far: BotBrain.SetPick = { t = 1.0, y = 4.6, drift = 9, value = 0.2, passOff = 9 }
		expect.truthy(BotBrain.jumpSetPick(far, js, off) == far, "a pass off the target stands")
		same(off, { passOff = 1 }, "the pass-off reason, once")
	end)

	test("BotViewOf: busy and the no-Zone rule (NetZoneUntil 0 = nil)", function()
		local base = {
			id = -3,
			team = "B",
			side = 1,
			pos = Vector3.new(10, 3, 2),
			facing = Vector3.new(-1, 0, 0),
			air = false,
			dive = false,
			charging = false,
			stamina = 55,
			role = "setter",
			slot = 1,
			position = 2,
			human = nil,
			zoneUntil = nil,
		}
		local function v(over: { [string]: any }): BotViewOf.View
			local s: any = table.clone(base)
			for k, x in over do
				s[k] = x
			end
			return BotViewOf.view(s)
		end
		expect.equal(v({}).busy, false, "idle")
		expect.equal(v({ dive = true }).busy, true, "diving")
		expect.equal(v({ charging = true }).busy, true, "charging")
		expect.equal(v({ air = true }).busy, true, "in the air")
		expect.equal(v({ air = true }).airborne, true, "airborne")
		expect.equal(v({ charging = true }).airborne, false, "charging is on the ground")
		expect.equal(v({ zoneUntil = 0 }).zoneUntil, nil, "NetZoneUntil 0 = no Zone")
		expect.equal(v({ zoneUntil = -1 }).zoneUntil, nil, "negative = no Zone")
		expect.equal(v({ zoneUntil = 12.5 }).zoneUntil, 12.5, "a Zone end is kept")
		expect.equal(v({}).stamina, 55, "stamina")
		expect.equal(v({ human = true }).human, true, "human")
	end)

	test("live vs sim world: BotService's view inputs = MatchSim's, same jump set candidates", function()
		local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = 8402, difficulty = 1 })
		local plan = MatchSim.planAdapter(sim)
		local planWorld = plan.world
		local worlds, setterChecks, candidates = 0, 0, 0
		plan.world = function(team: string): BotBrain.World
			local w = planWorld(team)
			worlds += 1
			-- what BotService's view() reads for each body: PlayerStateService's stamina value, the NetZoneUntil
			-- attribute (PlayerStateService writes activeUntil while active, else 0), the body's air / dive / charge / arc vy
			local live: { BotBrain.BotView } = {}
			for _, b in sim.bots do
				local attr = if Zone.isActive(b.zone, sim.game) then b.zone.activeUntil or 0 else 0
				table.insert(
					live,
					BotViewOf.view({
						id = b.id,
						team = b.team,
						side = b.side,
						pos = b.pos,
						facing = b.facing,
						air = b.air ~= nil,
						dive = b.dive ~= nil,
						charging = b.chargeFrom ~= nil,
						stamina = b.stamina.value,
						role = b.role,
						slot = b.slot,
						position = BotTeam.courtPosition(b.slot, sim.serverIdx[b.team], sim.opts.teamSize),
						zoneUntil = attr,
						-- A-153(b): BotService's vy (the arc's vertical speed at the game clock)
						vy = if b.air
							then BotBrain.vyAfter(b.air.vy0, sim.game - b.air.t0, b.air.run)
							else nil,
						run = if b.air then b.air.run else nil, -- T-241 (BotService's view)
					}) :: any
				)
			end
			expect.equal(#live, #w.bots, "one view per bot")
			for i, v in w.bots do
				same(v, live[i], `world {worlds} bot {v.id}`)
			end
			-- the setters' jump set candidates on both worlds (any live ball on their side)
			local wl = table.clone(w)
			wl.bots = live
			local untilT = BotBrain.planEnd(w.plan)
			for i, v in w.bots do
				if v.role == "setter" and v.team == team then
					local a = BotBrain.jumpSetCandidates(w, v, w.traj, untilT, v.side)
					local b = BotBrain.jumpSetCandidates(wl, live[i], wl.traj, untilT, v.side)
					expect.equal(#a, #b, "same candidate count")
					for j, c in a do
						same(c, b[j], `world {worlds} setter {v.id} candidate {j}`)
					end
					setterChecks += 1
					candidates += #a
				end
			end
			return w
		end
		Tune.withOverrides({ ["Bot.JumpSet"] = 1 }, function()
			for _ = 1, 6 do
				MatchSim.rally(sim)
			end
		end)
		print(
			string.format(
				"  [JumpSetTally] live vs sim: %d plan worlds, %d setter checks, %d candidates, all equal",
				worlds,
				setterChecks,
				candidates
			)
		)
		expect.truthy(worlds > 20, `plan worlds {worlds}`)
		expect.truthy(candidates > 0, "some candidates compared")
	end)

	-- The tally-vs-match row as a function of the ball it runs on (T-229: the pinned row keeps the pre-T-226 spike).
	local function tallyMatchRow()
		local function run(flag: number)
			local rec, sim
			Tune.withOverrides({ ["Bot.JumpSet"] = flag }, function()
				rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = 8500, difficulty = 1 }, 30, "t")
			end)
			sim = rec.sim
			expect.equal(rec.err, nil, "no invariant failure")
			local logged, airJumps = 0, 0
			for _, line in rec.lines do
				local e = MatchLog.decode(line)
				if e.ev == "setcontact" then
					logged += 1
					if e.jumpSet == true then
						airJumps += 1
					end
				end
			end
			local total =
				{ planned = 0, inSystem = 0, candidates = 0, picked = 0, executed = 0, contacts = 0, air = 0 }
			for _, team in { "A", "B" } do
				local c = JumpSetTally.counts(sim.jumpSetTally, team)
				for k in total do
					total[k] += (c :: any)[k]
				end
				-- R-165 step 3: every closed pick is executed or lost; the open ball's pick may still be pending
				local lost = 0
				for _, n in c.lost do
					lost += n
				end
				local open = (sim.jumpSetTally :: any).teams[team]
					and (sim.jumpSetTally :: any).teams[team].open
				local pending = if open and open.picked and open.outcome == nil then 1 else 0
				expect.equal(c.picked, c.executed + lost + pending, `{team}: picked = exec + lost + pending`)
			end
			print(
				string.format(
					"  [JumpSetTally] seed 8500 30 rallies JumpSet %d: %s",
					flag,
					JumpSetTally.line(sim.jumpSetTally, { "A", "B" })
				)
			)
			expect.equal(total.contacts, logged, "contacts = setcontact events")
			expect.equal(total.contacts, sim.stats.touch_Set or 0, "contacts = bot Set touches")
			expect.truthy(total.planned >= total.contacts, "a contact was planned")
			return total, airJumps
		end
		local on, airJumps = run(1)
		expect.truthy(on.executed > 0, "jump sets executed")
		expect.truthy(on.picked >= on.executed, "picked >= executed")
		expect.truthy(on.candidates >= on.picked and on.inSystem >= on.candidates, "nested counts")
		expect.equal(on.executed, airJumps, "executed = logged jump-set contacts (all in the air)")
		local off = run(0)
		expect.equal(off.inSystem, 0, "flag 0: no plan looks for a jump")
		expect.equal(off.candidates + off.picked + off.executed, 0, "flag 0: nothing")
		expect.truthy(off.planned > 0, "flag 0: sets are still counted")
	end
	test("MatchSim: the tally agrees with the match (JumpSet 1 and 0)", tallyMatchRow)
	-- T-229 live twin: the row passes on the T-226 spike as is (seed 8500, 30 rallies x JumpSet 1 / 0; the live tally lines
	-- are in STATUS-B).
	test(
		"MatchSim: the tally agrees with the match (JumpSet 1 and 0) (live ball)",
		tallyMatchRow,
		{ slow = true }
	)
	-- T-229 mutant: the setter never takes a jump (BotBrain.jumpSetPick always the standing set) -> "jump sets executed"
	-- fails at JumpSet 1. (The tally module is frozen, so the pick is the seam.)
	test(
		"T-229 mutation: a setter that never picks the jump fails the tally-vs-match row (live ball)",
		function()
			local orig = BotBrain.jumpSetPick
			BotBrain.jumpSetPick = function(stand: BotBrain.SetPick): BotBrain.SetPick
				return stand
			end :: any
			local ok = pcall(tallyMatchRow)
			BotBrain.jumpSetPick = orig
			expect.equal(ok, false, "the tally-vs-match row fails when no jump is picked")
		end,
		{ slow = true }
	)
end
