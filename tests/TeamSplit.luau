--!strict
-- A-187 (tool helper, not shipped): the per-team numbers of a crossed run (tools/match_record teamparams=<file>: each team
-- its own BotParams), so a one-team arm reads "our digs got better" apart from "their attacks got worse".
-- A team is named by its params (its label): BotParams.encode(set), "default" for {} ; a log without teamParams uses the
-- team letters. A "swap" event (T-131, match format) swaps the letters' labels: the params go with the bots.
-- Per label, as PhaseSweep ratios { w, n } (so tests/PhaseSweep's phase means and paired CI read them):
--   sideOut    rallies it received (the other team served) and won / rallies it received
--   firstBall  of those, won before the serving team played the ball again (a serving-team Block doesn't count;
--              tests/MatchMetrics.firstBall's rule)
--   dig        the other team's attacks it dug (MatchRecord.attackOutcome .dug) / the other team's attacks
--   kill       its own attacks that were kills / its own attacks
--   point      rallies it won / rallies
--   set        sets it won (the point event's `set`) / sets finished
--   digIn      its dig passes (PassDist "dig") within PassDist.IN_SYSTEM studs / its dig passes with a touch 2
--   serveIn    the same for its serve passes
-- plus `pass`: its PassDist splits (serve / dig distances, for medians), and `preDives`: its bots' pre-dives actually
-- started (A-194: `decision` events with action "dive" and params.predive; a bot's team is its header `teams` entry, so a
-- swap doesn't move it: the params go with the bots).
local BotParams = require("./BotParams")
local MatchRecord = require("./MatchRecord")
local PassDist = require("./PassDist")

local TeamSplit = {}

TeamSplit.KEYS = table.freeze({ "sideOut", "firstBall", "dig", "kill", "point", "set", "digIn", "serveIn" })

export type Ratio = { w: number, n: number }
export type Tally = { m: { [string]: Ratio }, pass: { [string]: PassDist.Split }, preDives: number }

function TeamSplit.newTally(): Tally
	local m: { [string]: Ratio } = {}
	for _, k in TeamSplit.KEYS do
		m[k] = { w = 0, n = 0 }
	end
	return { m = m, pass = PassDist.collect({}), preDives = 0 }
end

-- The label of team `letter` under a header's teamParams (nil = no crossed run: the letter).
function TeamSplit.labelOf(teamParams: any, letter: string): string
	if type(teamParams) ~= "table" then
		return letter
	end
	local set = teamParams[letter]
	if type(set) ~= "table" or next(set) == nil then
		return "default"
	end
	return BotParams.encode(set)
end

-- Adds `more` into `into` (ratios and pass splits).
function TeamSplit.merge(into: Tally, more: Tally)
	for k, r in more.m do
		local t = into.m[k]
		t.w += r.w
		t.n += r.n
	end
	PassDist.merge(into.pass, more.pass)
	into.preDives += more.preDives
end

local function inSystem(t: Tally)
	for key, ratioKey in { dig = "digIn", serve = "serveIn" } do
		local r = t.m[ratioKey]
		r.w, r.n = 0, 0
		for _, d in t.pass[key].dists do
			r.n += 1
			if d <= PassDist.IN_SYSTEM then
				r.w += 1
			end
		end
	end
end

-- { [label] = Tally } from one match's decoded events (MatchRecord.decodeAll; events[1] = its header).
function TeamSplit.collect(events: { any }): { [string]: Tally }
	local head = events[1]
	local tp = if type(head) == "table" and head.ev == "header" then head.teamParams else nil
	local label = { A = TeamSplit.labelOf(tp, "A"), B = TeamSplit.labelOf(tp, "B") }
	local out: { [string]: Tally } = {}
	local function of(letter: string): Tally
		local l = label[letter]
		local t = out[l]
		if not t then
			t = TeamSplit.newTally()
			out[l] = t
		end
		return t
	end
	of("A")
	of("B")
	-- A-194: bot id -> its label, fixed at the header
	local botLabel: { [number]: string } = {}
	local teams = if type(head) == "table" then head.teams else nil
	if type(teams) == "table" then
		for _, letter in { "A", "B" } do
			for _, b in (if type(teams[letter]) == "table" then teams[letter] else {}) :: { any } do
				botLabel[b.id] = label[letter]
			end
		end
	end
	local function other(letter: string): string
		return if letter == "A" then "B" else "A"
	end
	-- Pass distances per segment between swaps (a possession never crosses one: the swap comes after a set's point).
	local segment: { any } = {}
	local function flushPasses()
		for _, letter in { "A", "B" } do
			PassDist.merge(of(letter).pass, PassDist.collect(segment, letter))
		end
		segment = {}
	end
	local serving: string? = nil
	local touches: { any } = {}
	for _, e in events do
		local ev = e.ev
		if ev == "swap" then
			flushPasses()
			label.A, label.B = label.B, label.A
			continue
		end
		table.insert(segment, e)
		if ev == "decision" then
			local params = e.params
			local l = botLabel[e.bot]
			if e.action == "dive" and type(params) == "table" and params.predive == true and l then
				local t = out[l]
				if t then
					t.preDives += 1
				end
			end
		elseif ev == "rally" then
			serving = e.serving
			touches = {}
		elseif ev == "touch" and e.accepted then
			table.insert(touches, e)
		elseif ev == "point" and serving then
			local winner: string = e.team
			local receiving = other(serving)
			for _, letter in { "A", "B" } do
				local p = of(letter).m.point
				p.n += 1
				if winner == letter then
					p.w += 1
				end
			end
			local rt = of(receiving).m
			rt.sideOut.n += 1
			rt.firstBall.n += 1
			if winner == receiving then
				rt.sideOut.w += 1
				local played = false
				for i = 2, #touches do
					local t = touches[i]
					if t.team == serving and t.kind ~= "Block" then
						played = true
						break
					end
				end
				if not played then
					rt.firstBall.w += 1
				end
			end
			for i, tch in touches do
				if tch.kind == "Spike" and not tch.serve then
					local o = MatchRecord.attackOutcome(touches, i, winner)
					local att, def = of(tch.team).m, of(other(tch.team)).m
					att.kill.n += 1
					def.dig.n += 1
					if o.kill then
						att.kill.w += 1
					end
					if o.dug then
						def.dig.w += 1
					end
				end
			end
			if type(e.set) == "string" then
				for _, letter in { "A", "B" } do
					local s = of(letter).m.set
					s.n += 1
					if e.set == letter then
						s.w += 1
					end
				end
			end
			serving = nil
		end
	end
	flushPasses()
	for _, t in out do
		inSystem(t)
	end
	return out
end

return TeamSplit
