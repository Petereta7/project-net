--!strict
-- A-085 step 1: the recording-only audits tools/firstball_split reads, and the per-team params header.
--   * a 6v6 recording carries `setplan` (the set choice: option, hitter, every option's HitterReady slack), a
--     `setcontact` before every bot Set touch (the setter's 5 teammates with their task goals), `defMotion` on every
--     `attack` (the 6 defenders' flat speed / airborne / task) and `top` on every aim commit (the AimTop cells with
--     their margins and the commit's own block-check verdict);
--   * the audits change no play: the same match with and without recording ends with the same score, rally count
--     and touches;
--   * a recording with teamParams (tools/match_record teamparams=<file>) keeps them in the header and replays with
--     0 mismatches; without them the header has no teamParams;
--   * (fast) tools/sim_sweep's --arg takes a file path (teamparams=.cache/a085/tp.json) and still refuses a bare word.

local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")
local MatchSim = require("./MatchSim")
local SimSweep = require("./SimSweep")
local expect = require("./expect")

local OPTIONS = { outside = true, opposite = true, middle = true, pipe = true }

local function events(lines: { string }): { any }
	local out = {}
	for _, line in lines do
		table.insert(out, MatchLog.decode(line))
	end
	return out
end

return function(test)
	test("sim_sweep --arg passes a teamparams file path through, still refuses a non key=value", function()
		local o, err =
			SimSweep.parseArgs({ "--arg", "teamparams=.cache/a085/a-off_1.json", "--arg", "phase=0.0083" })
		expect.equal(err, nil)
		local opts = o :: SimSweep.Options
		expect.equal(opts.extra[1], "teamparams=.cache/a085/a-off_1.json")
		expect.equal(opts.extra[2], "phase=0.0083")
		local bad, why = SimSweep.parseArgs({ "--arg", "teamparams" })
		expect.equal(bad, nil)
		expect.truthy(why ~= nil, "a bare word is refused")
		local spaced = SimSweep.parseArgs({ "--arg", "teamparams=a b.json" })
		expect.equal(spaced, nil, "no spaces (one process argument)")
	end)

	test(
		"6v6 recording: setplan / setcontact / defMotion / aim-commit top are recorded and well formed",
		function()
			local rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = 8402, difficulty = 1 }, 12, "t")
			expect.equal(rec.err, nil)
			local evs = events(rec.lines)
			local plans, contacts, sets, attacks, commits = 0, 0, 0, 0, 0
			local empty = 0
			local lastContact: any = nil
			for _, e in evs do
				if e.ev == "setplan" then
					plans += 1
					expect.truthy(e.team == "A" or e.team == "B", "setplan team")
					expect.truthy(type(e.passError) == "number", "passError")
					-- R-153: a plan with no free hitter (every other bot busy / airborne; seed 8402 frame 6054, out of
					-- system) records an empty list and chooses nothing; most plans have options (checked below)
					if #e.options == 0 then
						-- A-146: with Bot.ThreatRead 1 the block peaks at the hitter's contact, so on an out-of-system dig
						-- (passError -1) right after a spike the front row is often still in the air: no free hitter is
						-- expected there. In-system plans must still have options.
						if e.passError >= 0 then
							empty += 1
						end
						expect.equal(e.option, nil, "no options -> no chosen option")
					end
					for _, o in e.options do
						expect.truthy(OPTIONS[o.option], `option {o.option}`)
						expect.truthy(type(o.slack) == "number" and type(o.dist) == "number", "slack / dist")
					end
					if e.option ~= nil then
						expect.truthy(
							OPTIONS[e.option] and type(e.hitter) == "number",
							"chosen option + hitter"
						)
					end
				elseif e.ev == "setcontact" then
					contacts += 1
					lastContact = e
					expect.equal(#e.mates, 5, "the setter's 5 teammates")
				elseif e.ev == "touch" and e.accepted and e.kind == "Set" then
					sets += 1
					expect.truthy(
						lastContact ~= nil and lastContact.setter == e.who and lastContact.frame == e.frame,
						"a setcontact on the Set's frame, by its setter"
					)
				elseif e.ev == "attack" then
					attacks += 1
					expect.equal(#e.defMotion, 6, "6 defenders' motion")
					for _, d in e.defMotion do
						expect.truthy(type(d.speed) == "number" and type(d.air) == "boolean", "speed / air")
					end
				elseif e.ev == "decision" and e.action == "aim_commit" then
					commits += 1
					expect.truthy(#e.params.top > 0, "aim commit top cells")
					for _, c in e.params.top do
						expect.truthy(
							type(c.margin) == "number" and type(c.covered) == "boolean",
							"margin / covered"
						)
					end
				end
			end
			print(
				`    setplan {plans}  setcontact {contacts}  sets {sets}  attacks {attacks}  aim commits {commits}`
			)
			expect.truthy(plans > 0 and sets > 0 and attacks > 0 and commits > 0, "every audit appears")
			expect.truthy(
				empty * 10 <= plans,
				`most set plans have options ({empty} in-system of {plans} empty)`
			)
			expect.equal(contacts, sets, "one setcontact per bot Set")
		end,
		{ slow = true }
	)

	test("the audits change no play: recording on / off end the same", function()
		local function run(record: boolean): MatchSim.Sim
			local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = 8403, difficulty = 1, record = record })
			for _ = 1, 8 do
				MatchSim.rally(sim)
			end
			return sim
		end
		local a, b = run(true), run(false)
		expect.equal(a.score.A, b.score.A)
		expect.equal(a.score.B, b.score.B)
		expect.equal(a.rallyNo, b.rallyNo)
		expect.equal(a.frame, b.frame, "same frame count")
	end, { slow = true })

	test("teamParams go into the header and replay with 0 mismatches", function()
		local tp = { A = { ["Bot.ReceiveIntercept"] = 0 }, B = {} }
		local rec = MatchRecord.record(
			{ fps = 60, teamSize = 6, seed = 8404, difficulty = 1, teamParams = tp },
			4,
			"t"
		)
		expect.equal(rec.err, nil)
		local header = MatchLog.decode(rec.lines[1])
		expect.equal(header.teamParams.A["Bot.ReceiveIntercept"], 0)
		local r = MatchRecord.replay(rec.lines)
		expect.equal(r.ok, true, `{r.reason} line {r.line}: {r.expected} / {r.got}`)
		local plain = MatchRecord.record({ fps = 60, teamSize = 6, seed = 8404, difficulty = 1 }, 1, "t")
		expect.equal(MatchLog.decode(plain.lines[1]).teamParams, nil, "no teamParams key without them")
	end, { slow = true })
end
