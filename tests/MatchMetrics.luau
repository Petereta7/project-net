--!strict
-- T-123 part 3 (0d) (tool helper, not shipped): one match's numbers without its log. `tools/match_record metrics=1`
-- (sim_sweep --metrics-only) writes match-<seed>-<fps>.metrics.json instead of the event log:
--   line 1 = the log's header line, verbatim (so PhaseSweep.sameLog / the cache check read it like a log's)
--   line 2 = the digest: MatchRecord.summarise of this match alone + the serve / pass totals + first-ball side-out.
-- A sweep report merges the digests in seed order (mergeSummaries) into exactly the Summary that summarise() gives over
-- all the logs, so the report lines and the report hash are the log run's (tests/MatchMetrics.spec, real matches).
-- Every count is a whole number except the ones in FLOAT_COUNTS, whose per-rally increments the Summary keeps as a list
-- and the merge adds up in the same order summarise() does (a float sum depends on the order).

local BotServe = require("../src/shared/BotServe")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")

local MatchMetrics = {}

MatchMetrics.VERSION = 1

-- count key -> the Summary list of its increments (MatchRecord.summarise fills both).
MatchMetrics.FLOAT_COUNTS = { rallyTime = "rallyTimes" }

-- The Summary's list fields, concatenated by the merge in seed order (summarise appends them match by match).
MatchMetrics.LISTS = { "rejected", "contests", "reach", "probes", "misses", "runY", "standY", "rallyTimes" }

export type Ratio = { w: number, n: number }
export type PassTotals =
	{ sum: { [string]: number }, n: { [string]: number }, floaters: number, jumps: number }

export type Digest = {
	v: number,
	seed: number?,
	events: number, -- event lines incl. the header
	invariant: boolean, -- the match hit an invariant (its last event is invariant_fail)
	crn: boolean,
	summary: MatchRecord.Summary,
	pass: PassTotals,
	firstBall: Ratio,
	header: { [string]: any }?, -- the decoded header (not in line 2; set by parse / digest)
}

-- One match's serve -> pass replay through BotServe's tracker: the pass-quality sum and count per team, and the serves
-- by style (SimSweep.serveLines' per-match part).
function MatchMetrics.passTotals(events: { any }): PassTotals
	local out: PassTotals = { sum = {}, n = {}, floaters = 0, jumps = 0 }
	local mem, tr = BotServe.newMemory(), BotServe.newTrack()
	for _, e in events do
		if e.ev == "touch" and e.accepted and e.contact and e.team and e.who then
			local c = e.contact
			BotServe.onTouch(mem, tr, e.team, e.who, e.serve == true, Vector3.new(c[1], c[2], c[3]))
			if e.serve then
				if e.kind == "Serve" then
					out.floaters += 1
				else
					out.jumps += 1
				end
			end
		end
	end
	BotServe.flush(mem, tr)
	for team, book in mem.passes do
		for _, entry in book do
			out.sum[team] = (out.sum[team] or 0) + entry.sum
			out.n[team] = (out.n[team] or 0) + entry.n
		end
	end
	return out
end

-- First-ball side-out (tools/sideout_split's rule): the receiving team wins the rally before the serving team played
-- the ball again (a serving-team Block doesn't count as playing it). Returns (first-ball side-outs, rallies).
function MatchMetrics.firstBall(events: { any }): (number, number)
	local wins, rallies = 0, 0
	local serving: string? = nil
	local touches: { any } = {}
	for _, e in events do
		if e.ev == "rally" then
			serving = e.serving
			touches = {}
		elseif e.ev == "touch" and e.accepted then
			table.insert(touches, e)
		elseif e.ev == "point" and serving then
			rallies += 1
			local played = false
			for i = 2, #touches do
				local t = touches[i]
				if t.team == serving and t.kind ~= "Block" then
					played = true
					break
				end
			end
			if e.team ~= serving and not played then
				wins += 1
			end
			serving = nil
		end
	end
	return wins, rallies
end

-- The digest of one match's decoded events (events[1] = its header).
function MatchMetrics.digest(events: { any }): Digest
	local head = events[1]
	local header = if type(head) == "table" and head.ev == "header" then head else nil
	local last = events[#events]
	local fbW, fbN = MatchMetrics.firstBall(events)
	local fb: Ratio = { w = fbW, n = fbN }
	return {
		v = MatchMetrics.VERSION,
		seed = if header then header.seed else nil,
		events = #events,
		invariant = type(last) == "table" and last.ev == "invariant_fail",
		crn = header ~= nil and header.crn == true,
		summary = MatchRecord.summarise({ events }),
		pass = MatchMetrics.passTotals(events),
		firstBall = fb,
		header = header,
	}
end

-- The file name next to the log's (match-<seed>-<fps>.jsonl).
function MatchMetrics.fileName(seed: number, fps: number): string
	return `match-{seed}-{fps}.metrics.json`
end

-- The seed of a digest file name, or nil.
function MatchMetrics.seedOf(name: string, fps: number): number?
	local s = string.match(name, "^match%-(%-?%d+)%-" .. fps .. "%.metrics%.json$")
	return if s then tonumber(s) else nil
end

-- The file text: the log's header line verbatim, then the digest (without its header) as one JSON line.
function MatchMetrics.encode(headerLine: string, d: Digest): string
	local body = table.clone(d) :: any
	body.header = nil
	return MatchLog.join({ headerLine, MatchLog.encode(body) })
end

-- (digest, nil) or (nil, why). The digest's `header` is line 1 decoded.
function MatchMetrics.parse(text: string): (Digest?, string?)
	local lines = MatchLog.split(text)
	if #lines ~= 2 then
		return nil, `{#lines} lines, want 2 (header + digest)`
	end
	local okH, header = pcall(MatchLog.decode, lines[1])
	local okB, body = pcall(MatchLog.decode, lines[2])
	if not okH or type(header) ~= "table" or header.ev ~= "header" then
		return nil, "line 1 is not a match header"
	end
	if
		not okB
		or type(body) ~= "table"
		or body.v ~= MatchMetrics.VERSION
		or type(body.summary) ~= "table"
	then
		return nil, `line 2 is not a version {MatchMetrics.VERSION} digest`
	end
	local d = body :: Digest
	d.header = header
	-- JSON has no empty-array / empty-object difference: make sure every list and count table is there.
	local s = d.summary
	s.counts = s.counts or {}
	for _, field in MatchMetrics.LISTS do
		local sa = s :: any
		sa[field] = sa[field] or {}
	end
	d.pass.sum = d.pass.sum or {}
	d.pass.n = d.pass.n or {}
	return d, nil
end

-- The Summary of several matches from their own Summaries, in the given order (= MatchRecord.summarise over all their
-- events in that order; the caller sorts by seed). Errors on a fractional count not in FLOAT_COUNTS (a new float
-- count needs its increments listed, or the merged sum would differ from summarise's in the last bits).
function MatchMetrics.mergeSummaries(parts: { MatchRecord.Summary }): MatchRecord.Summary
	local c: { [string]: number } = {}
	local out: any = { counts = c }
	for _, field in MatchMetrics.LISTS do
		out[field] = {}
	end
	local floats: { [string]: boolean } = {}
	for _, s in parts do
		for k, v in s.counts do
			if MatchMetrics.FLOAT_COUNTS[k] then
				floats[k] = true
			elseif v ~= math.floor(v) then
				error(
					`MatchMetrics.mergeSummaries: count {k} = {v} is not a whole number; list it in FLOAT_COUNTS`
				)
			else
				c[k] = (c[k] or 0) + v
			end
		end
		local sa = s :: any
		for _, field in MatchMetrics.LISTS do
			for _, x in sa[field] or {} do
				table.insert(out[field], x)
			end
		end
	end
	for k in floats do
		local list = out[MatchMetrics.FLOAT_COUNTS[k]]
		if #list == 0 then
			error(`MatchMetrics.mergeSummaries: count {k} without its {MatchMetrics.FLOAT_COUNTS[k]} list`)
		end
		local total: number? = nil
		for _, x in list do
			total = (total or 0) + x
		end
		c[k] = total :: number
	end
	return out :: MatchRecord.Summary
end

-- Sort digests by seed (the report order; no seed = last, stable by input order).
function MatchMetrics.bySeed(ds: { Digest }): { Digest }
	local idx: { [Digest]: number } = {}
	for i, d in ds do
		idx[d] = i
	end
	local sorted = table.clone(ds)
	table.sort(sorted, function(a, b)
		local sa, sb = a.seed or math.huge, b.seed or math.huge
		if sa ~= sb then
			return sa < sb
		end
		return idx[a] < idx[b]
	end)
	return sorted
end

return MatchMetrics
