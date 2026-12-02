--!strict
-- T-120 part C slice 3: the live match report (tools/live_report), pure. One recorded match (MatchLog v1 lines + the
-- `track` lines LiveRecording writes) -> what the Architect reads: the Bug! marks first (±MARK_WINDOW s, sample by
-- sample: every actor's position / facing / state and the bot's last task), then the twitch events found in the
-- track, every rejected touch, the reachable misses (T-094), the Performance section (T-151: a stutter verdict per
-- match right after the marks; per match the server step / worst minute, each player's spikes per minute, worst frame
-- and memory trend, then T-139 part 2's per-minute perf lines) and the match_stats summary (tests/MatchRecord).
-- Table-tested in tests/LiveReport.spec. No I/O here.
--
-- Twitch (R-117's detector rule, on the track): an actor whose flat net displacement over TWITCH.window s is
-- < TWITCH.net studs while the flat path summed sample to sample is > TWITCH.path studs, inside live-ball time
-- (a `rally` event to its `point`), with no sample gap. The track has no task goals, so R-117's "stuck" (goal > 1 stud
-- away, no motion) can't be judged from it; B's StuckDetect (R-117) can replace `LiveReport.twitches` when it lands
-- (same input: per-actor samples). The track runs at Config.Recording.TrackHz (10 Hz): a jitter faster than that
-- shows only as far as the 10 Hz samples catch it.

local LiveRecording = require("../src/shared/LiveRecording")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")

local LiveReport = {}

LiveReport.MARK_WINDOW = 10 -- s each side of a Bug! mark
LiveReport.TWITCH = { window = 1.0, net = 0.5, path = 2.0 }
LiveReport.MAX_GAP_SAMPLES = 1.5 -- a gap longer than this many sample periods breaks a twitch window

export type Mark = { by: any, t: number, frame: number, note: string? }
export type Twitch = { id: string, from: number, to: number, net: number, path: number }
export type Rejected = { kind: string, reason: string, who: any, frame: number, t: number }
-- T-139 part 2: one `perf` line (src/shared/PerfMinute.perfEvent), decoded.
export type PerfPlayer = { id: string, frames: number, spikes: number, worst: number, mem: number }
export type PerfRow = {
	t: number,
	seconds: number,
	n: number,
	p50: number,
	p99: number,
	max: number,
	players: { PerfPlayer },
}
export type Window = {
	mark: Mark,
	samples: { LiveRecording.Sample },
	tasks: { { [string]: string } }, -- per sample: actor id -> its last `decision` action at that time
	events: { { [string]: any } }, -- every non-track event inside the window
}
export type Match = {
	name: string,
	header: { [string]: any }?,
	lines: number,
	bad: number, -- lines that didn't decode
	hz: number,
	samples: { LiveRecording.Sample },
	spans: { { number } }, -- live-ball time: { rally t, point t }
	marks: { Mark },
	rejected: { Rejected },
	twitches: { Twitch },
	summary: MatchRecord.Summary,
	events: { { [string]: any } },
	missing: { number }?, -- chunk numbers not fetched (live_fetch's meta)
	capped: boolean, -- R-123: the day cap turned the track off (meta.entry.capped)
	stopped: boolean, -- R-123: past EventsStopFactor x the cap, chunks stopped too
	dropped: number, -- R-124: chunks / lines the server lost (meta.entry.dropped)
	perf: { PerfRow }, -- T-139 part 2: the perf lines in time order
	perfSummary: PerfSummary, -- T-151: the match's Performance summary + verdict
}

-- Live-ball spans from the events: each `rally` to the next `point` (a rally without a point runs to the log's end).
function LiveReport.spans(events: { { [string]: any } }): { { number } }
	local out = {}
	local open: number? = nil
	local lastT = 0
	for _, e in events do
		if type(e.t) == "number" then
			lastT = math.max(lastT, e.t)
		end
		if e.ev == "rally" and type(e.t) == "number" then
			if open then
				table.insert(out, { open, e.t })
			end
			open = e.t
		elseif e.ev == "point" and open and type(e.t) == "number" then
			table.insert(out, { open, e.t })
			open = nil
		end
	end
	if open then
		table.insert(out, { open, lastT })
	end
	return out
end

local function inSpan(spans: { { number } }, a: number, b: number): boolean
	for _, s in spans do
		if a >= s[1] and b <= s[2] then
			return true
		end
	end
	return false
end

local function flat(a: LiveRecording.ActorSample, b: LiveRecording.ActorSample): number
	local dx, dz = a.x - b.x, a.z - b.z
	return math.sqrt(dx * dx + dz * dz)
end

-- Twitch events per actor (the ball is left out), merged where windows overlap, sorted by (from, id).
function LiveReport.twitches(samples: { LiveRecording.Sample }, spans: { { number } }, hz: number): { Twitch }
	local T = LiveReport.TWITCH
	local maxGap = LiveReport.MAX_GAP_SAMPLES / hz
	local ids: { [string]: boolean } = {}
	for _, s in samples do
		for id in s.actors do
			if id ~= "ball" then
				ids[id] = true
			end
		end
	end
	local sorted = {}
	for id in ids do
		table.insert(sorted, id)
	end
	table.sort(sorted)
	local out: { Twitch } = {}
	for _, id in sorted do
		-- the actor's runs of consecutive samples (present, no gap)
		local runs: { { { t: number, a: LiveRecording.ActorSample } } } = {}
		local cur: { { t: number, a: LiveRecording.ActorSample } } = {}
		for _, s in samples do
			local a = s.actors[id]
			local prev = cur[#cur]
			if a == nil or (prev and s.t - prev.t > maxGap) then
				if #cur > 1 then
					table.insert(runs, cur)
				end
				cur = {}
			end
			if a then
				table.insert(cur, { t = s.t, a = a })
			end
		end
		if #cur > 1 then
			table.insert(runs, cur)
		end
		local open: Twitch? = nil
		for _, run in runs do
			local j = 1
			local path = 0
			for i = 1, #run do
				if j < i then
					j, path = i, 0
				end
				while j < #run and run[j].t - run[i].t < T.window - 1e-9 do
					path += flat(run[j + 1].a, run[j].a)
					j += 1
				end
				if run[j].t - run[i].t < T.window - 1e-9 then
					break -- the rest of the run is shorter than a window
				end
				local net = flat(run[j].a, run[i].a)
				if net < T.net and path > T.path and inSpan(spans, run[i].t, run[j].t) then
					if open and run[i].t <= open.to + 1e-9 then
						open.to = run[j].t
						open.net = math.min(open.net, net)
						open.path = math.max(open.path, path)
					else
						open = { id = id, from = run[i].t, to = run[j].t, net = net, path = path }
						table.insert(out, open :: Twitch)
					end
				end
				-- slide: drop the first step of the window
				if i + 1 <= j then
					path -= flat(run[i + 1].a, run[i].a)
				end
			end
			open = nil
		end
	end
	table.sort(out, function(a, b)
		if a.from ~= b.from then
			return a.from < b.from
		end
		return a.id < b.id
	end)
	return out
end

local function fmt2(v: number): string
	return string.format("%.2f", v)
end

local function num(v: any): number
	return if type(v) == "number" and v == v then v else 0
end

-- T-139 part 2: the perf rows of a match's events (players sorted by id; a malformed line is skipped).
function LiveReport.perfRows(events: { { [string]: any } }): { PerfRow }
	local rows: { PerfRow } = {}
	for _, e in events do
		if e.ev ~= "perf" or type(e.server) ~= "table" then
			continue
		end
		local players: { PerfPlayer } = {}
		if type(e.players) == "table" then
			for id, p in e.players do
				if type(p) == "table" then
					table.insert(players, {
						id = tostring(id),
						frames = num(p.frames),
						spikes = num(p.spikes),
						worst = num(p.worst),
						mem = num(p.mem),
					})
				end
			end
		end
		table.sort(players, function(a, b)
			return a.id < b.id
		end)
		table.insert(rows, {
			t = num(e.t),
			seconds = num(e.seconds),
			n = num(e.server.n),
			p50 = num(e.server.p50),
			p99 = num(e.server.p99),
			max = num(e.server.max),
			players = players,
		})
	end
	table.sort(rows, function(a, b)
		return a.t < b.t
	end)
	return rows
end

-- The perf section's lines: one line per minute, then per player the totals (spike frames, worst frame, peak memory).
function LiveReport.perfLines(rows: { PerfRow }): { string }
	local out = {}
	local totals: { [string]: PerfPlayer } = {}
	local ids = {}
	local worstServer = 0
	for _, r in rows do
		local ps = {}
		for _, p in r.players do
			table.insert(
				ps,
				`{p.id} {p.spikes}/{p.frames} spikes worst {string.format("%.1f", p.worst)} ms {string.format(
					"%.0f",
					p.mem
				)} MB`
			)
			local tot = totals[p.id]
			if not tot then
				tot = { id = p.id, frames = 0, spikes = 0, worst = 0, mem = 0 }
				totals[p.id] = tot
				table.insert(ids, p.id)
			end
			tot.frames += p.frames
			tot.spikes += p.spikes
			tot.worst = math.max(tot.worst, p.worst)
			tot.mem = math.max(tot.mem, p.mem)
		end
		worstServer = math.max(worstServer, r.max)
		table.insert(
			out,
			`- t {string.format("%.1f", r.t)} ({string.format("%.0f", r.seconds)} s): server step p50 {fmt2(
				r.p50
			)} / p99 {fmt2(r.p99)} / max {fmt2(r.max)} ms over {r.n} frames{if #ps > 0
				then "; " .. table.concat(ps, "; ")
				else "; no client reports"}`
		)
	end
	if #rows > 0 then
		table.sort(ids)
		local parts = {}
		for _, id in ids do
			local tot = totals[id]
			table.insert(
				parts,
				`{id} {tot.spikes}/{tot.frames} spikes, worst {string.format("%.1f", tot.worst)} ms, peak {string.format(
					"%.0f",
					tot.mem
				)} MB`
			)
		end
		table.insert(
			out,
			`- **match:** server worst step {fmt2(worstServer)} ms{if #parts > 0
				then "; " .. table.concat(parts, "; ")
				else ""}`
		)
	end
	return out
end

-- T-151: the Performance summary and the one-line stutter verdict of a match.
--   server   p50 = the frame-weighted median of the minutes' p50s; p99 = the worst minute's p99 (an upper bound: the
--            minutes' samples aren't kept); max = the worst step; the worst minute = the one with the largest max.
--   players  spike frames (> Recording.PerfSpikeMs) per reported minute (mean and the worst minute), the worst frame,
--            memory first -> last (the trend) and the peak.
--   verdict  "server hitch" = a minute with server max > PERF.hitchMs and a client spike in that same minute;
--            "client stutter <players>" = a player's spikes in a minute where the server stayed <= hitchMs;
--            "network" = no client spike at all but players' touches rejected for timing (PERF.networkReasons: late /
--            stale requests); "clean" = none of these (a slow server step nobody felt is noted). Several can hold:
--            joined by "; ". No perf lines -> "no perf lines" (nothing to judge). Bots (id <= 0) are not players.
LiveReport.PERF = {
	hitchMs = 33, -- a server step over two 60 Hz frames
	networkReasons = { stale = true, no_ball = true, too_old = true, future = true } :: { [string]: boolean },
}

export type PerfPlayerSummary = {
	id: string,
	minutes: number,
	frames: number,
	spikes: number,
	perMinute: number,
	maxMinute: number,
	worst: number,
	memFirst: number,
	memLast: number,
	memPeak: number,
}
export type PerfSummary = {
	minutes: number,
	frames: number,
	p50: number,
	p99: number,
	max: number,
	worst: PerfRow?,
	hitches: { number }, -- t of each server-hitch minute
	stutter: { string }, -- players with spikes in a server-clean minute
	network: number, -- players' touches rejected for timing
	verdict: string,
	kind: string, -- the first verdict word: "server hitch" | "client stutter" | "network" | "clean" | "no perf lines"
	players: { PerfPlayerSummary },
}

local function isPlayer(who: any): boolean
	local n = tonumber(who)
	return n ~= nil and n > 0
end

function LiveReport.perfSummary(rows: { PerfRow }, rejected: { Rejected }): PerfSummary
	local P = LiveReport.PERF
	local network = 0
	for _, r in rejected do
		if P.networkReasons[r.reason] and isPlayer(r.who) then
			network += 1
		end
	end
	local frames, maxStep, p99 = 0, 0, 0
	local worst: PerfRow? = nil
	local byP50 = table.clone(rows)
	local hitches: { number } = {}
	local stutterSet: { [string]: boolean } = {}
	local anySpike = false
	local slowUnfelt: PerfRow? = nil
	local players: { [string]: PerfPlayerSummary } = {}
	local ids: { string } = {}
	for _, r in rows do
		frames += r.n
		p99 = math.max(p99, r.p99)
		if worst == nil or r.max > (worst :: PerfRow).max then
			worst = r
		end
		maxStep = math.max(maxStep, r.max)
		local spiking: { string } = {}
		for _, p in r.players do
			local s = players[p.id]
			if not s then
				s = {
					id = p.id,
					minutes = 0,
					frames = 0,
					spikes = 0,
					perMinute = 0,
					maxMinute = 0,
					worst = 0,
					memFirst = p.mem,
					memLast = p.mem,
					memPeak = p.mem,
				}
				players[p.id] = s
				table.insert(ids, p.id)
			end
			s.minutes += 1
			s.frames += p.frames
			s.spikes += p.spikes
			s.maxMinute = math.max(s.maxMinute, p.spikes)
			s.worst = math.max(s.worst, p.worst)
			s.memLast = p.mem
			s.memPeak = math.max(s.memPeak, p.mem)
			if p.spikes > 0 then
				table.insert(spiking, p.id)
			end
		end
		anySpike = anySpike or #spiking > 0
		if r.max > P.hitchMs then
			if #spiking > 0 then
				table.insert(hitches, r.t)
			elseif slowUnfelt == nil or r.max > (slowUnfelt :: PerfRow).max then
				slowUnfelt = r
			end
		else
			for _, id in spiking do
				stutterSet[id] = true
			end
		end
	end
	table.sort(ids)
	local list: { PerfPlayerSummary } = {}
	local stutter: { string } = {}
	for _, id in ids do
		local s = players[id]
		s.perMinute = s.spikes / s.minutes
		table.insert(list, s)
		if stutterSet[id] then
			table.insert(stutter, id)
		end
	end
	-- frame-weighted median of the minutes' p50s
	table.sort(byP50, function(a, b)
		return a.p50 < b.p50
	end)
	local p50, acc = 0, 0
	for _, r in byP50 do
		acc += r.n
		p50 = r.p50
		if acc * 2 >= frames then
			break
		end
	end
	local parts: { string } = {}
	local kind = "clean"
	if #rows == 0 then
		kind = "no perf lines"
		table.insert(parts, "no perf lines")
	else
		if #hitches > 0 then
			local ts = {}
			for _, t in hitches do
				table.insert(ts, string.format("%.0f", t))
			end
			table.insert(parts, `server hitch (minute at t {table.concat(ts, ", ")})`)
		end
		if #stutter > 0 then
			table.insert(parts, `client stutter {table.concat(stutter, ", ")}`)
		end
		if not anySpike and network > 0 then
			table.insert(parts, `network ({network} player touch(es) rejected late / stale)`)
		end
		if #parts == 0 then
			table.insert(
				parts,
				if slowUnfelt
					then `clean (server step {fmt2((slowUnfelt :: PerfRow).max)} ms at t {string.format(
						"%.0f",
						(slowUnfelt :: PerfRow).t
					)}, no client spike)`
					else "clean"
			)
		end
		kind = if #hitches > 0
			then "server hitch"
			elseif #stutter > 0 then "client stutter"
			elseif not anySpike and network > 0 then "network"
			else "clean"
	end
	return {
		minutes = #rows,
		frames = frames,
		p50 = p50,
		p99 = p99,
		max = maxStep,
		worst = worst,
		hitches = hitches,
		stutter = stutter,
		network = network,
		verdict = table.concat(parts, "; "),
		kind = kind,
		players = list,
	}
end

-- The Performance section's summary lines (before the per-minute lines).
function LiveReport.perfSummaryLines(s: PerfSummary): { string }
	local out = { `- **verdict:** {s.verdict}` }
	if s.minutes == 0 then
		return out
	end
	local w = s.worst :: PerfRow
	table.insert(
		out,
		`- **server step:** p50 {fmt2(s.p50)} / p99 ≤ {fmt2(s.p99)} / max {fmt2(s.max)} ms over {s.frames} frames in {s.minutes} minute line(s); worst minute t {string.format(
			"%.1f",
			w.t
		)}: p50 {fmt2(w.p50)} / p99 {fmt2(w.p99)} / max {fmt2(w.max)} ms`
	)
	for _, p in s.players do
		local d = p.memLast - p.memFirst
		table.insert(
			out,
			`- **{p.id}:** {string.format("%.1f", p.perMinute)} spikes / min (worst minute {p.maxMinute}, {p.spikes} over {p.minutes} min), worst frame {string.format(
				"%.1f",
				p.worst
			)} ms, memory {string.format("%.0f", p.memFirst)} -> {string.format("%.0f", p.memLast)} MB ({if d
					>= 0
				then "+"
				else ""}{string.format("%.0f", d)}), peak {string.format("%.0f", p.memPeak)} MB`
		)
	end
	if s.network > 0 then
		table.insert(out, `- players' touches rejected for timing (late / stale): {s.network}`)
	end
	return out
end

-- One match from its log text. `meta` = live_fetch's sidecar ({ missing = { chunk numbers } }) or nil.
function LiveReport.analyse(name: string, text: string, meta: any): Match
	local events: { { [string]: any } } = {}
	local samples: { LiveRecording.Sample } = {}
	local header: { [string]: any }? = nil
	local bad, n = 0, 0
	local hz = 10
	for _, line in MatchLog.split(text) do
		n += 1
		local ok, e = pcall(MatchLog.decode, line)
		if not ok or type(e) ~= "table" then
			bad += 1
			continue
		end
		if e.ev == "track" then
			local okT, s = pcall(LiveRecording.decodeTrack, e)
			if okT then
				hz = if type(e.hz) == "number" and e.hz > 0 then e.hz else hz
				for _, x in s do
					table.insert(samples, x)
				end
			else
				bad += 1
			end
			continue
		end
		if e.ev == "header" and header == nil then
			header = e
		end
		table.insert(events, e)
	end
	table.sort(samples, function(a, b)
		return a.t < b.t
	end)
	local marks: { Mark } = {}
	local rejected: { Rejected } = {}
	for _, e in events do
		if e.ev == "mark" then
			table.insert(marks, { by = e.by, t = e.t or 0, frame = e.frame or 0, note = e.note })
		elseif e.ev == "touch" and e.accepted == false then
			table.insert(rejected, {
				kind = tostring(e.kind),
				reason = tostring(e.reason),
				who = e.who,
				frame = e.frame or 0,
				t = e.t or 0,
			})
		end
	end
	local spans = LiveReport.spans(events)
	local entry = if type(meta) == "table" and type(meta.entry) == "table" then meta.entry else {}
	local perf = LiveReport.perfRows(events)
	return {
		name = name,
		header = header,
		lines = n,
		bad = bad,
		hz = hz,
		samples = samples,
		spans = spans,
		marks = marks,
		rejected = rejected,
		twitches = LiveReport.twitches(samples, spans, hz),
		summary = MatchRecord.summarise({ events }),
		events = events,
		missing = if type(meta) == "table" and type(meta.missing) == "table" then meta.missing else nil,
		capped = entry.capped == true,
		stopped = entry.stopped == true,
		dropped = tonumber(entry.dropped) or 0,
		perf = perf,
		perfSummary = LiveReport.perfSummary(perf, rejected),
	}
end

-- The frames around a mark: every sample within ±MARK_WINDOW s, each actor's last task (`decision` action) at that
-- sample's time, and the events inside the window.
function LiveReport.window(m: Match, mark: Mark): Window
	local from, to = mark.t - LiveReport.MARK_WINDOW, mark.t + LiveReport.MARK_WINDOW
	local samples, tasks = {}, {}
	local last: { [string]: string } = {}
	local ei = 1
	local events = m.events
	for _, s in m.samples do
		while ei <= #events and (events[ei].t or 0) <= s.t do
			local e = events[ei]
			if e.ev == "decision" and e.bot ~= nil then
				last[tostring(e.bot)] = tostring(e.action)
			end
			ei += 1
		end
		if s.t >= from and s.t <= to then
			table.insert(samples, s)
			table.insert(tasks, table.clone(last))
		end
	end
	local inside = {}
	for _, e in events do
		if type(e.t) == "number" and e.t >= from and e.t <= to and e.ev ~= "header" then
			table.insert(inside, e)
		end
	end
	return { mark = mark, samples = samples, tasks = tasks, events = inside }
end

local function f2(v: number): string
	return string.format("%.2f", v)
end

local function sampleLine(s: LiveRecording.Sample, tasks: { [string]: string }): string
	local ids = {}
	for id in s.actors do
		table.insert(ids, id)
	end
	table.sort(ids)
	local parts = {}
	for _, id in ids do
		local a = s.actors[id]
		local extra = ""
		if a.state then
			extra ..= " " .. a.state
		end
		if tasks[id] then
			extra ..= " task " .. tasks[id]
		end
		table.insert(parts, `{id} ({f2(a.x)}, {f2(a.y)}, {f2(a.z)}) {a.yaw}°{extra}`)
	end
	return `- t {string.format("%.3f", s.t)} frame {s.frame}: {table.concat(parts, "; ")}`
end

local function eventLine(e: { [string]: any }): string
	local keys = {}
	for k in e do
		if k ~= "ev" and k ~= "t" and k ~= "frame" then
			table.insert(keys, k)
		end
	end
	table.sort(keys)
	local parts = {}
	for _, k in keys do
		local v = e[k]
		table.insert(parts, `{k}={if type(v) == "table" then MatchLog.encode(v) else tostring(v)}`)
	end
	return `- t {string.format("%.3f", e.t or 0)} frame {tostring(e.frame)} **{tostring(e.ev)}** {table.concat(
		parts,
		" "
	)}`
end

-- The markdown report over matches: every Bug! mark first (all matches), then each match's sections.
function LiveReport.markdown(matches: { Match }, title: string?): string
	local out: { string } = { `# {title or "Live match report"}`, "" }
	local nMarks, nTw, nRej, nMiss = 0, 0, 0, 0
	for _, m in matches do
		nMarks += #m.marks
		nTw += #m.twitches
		nRej += #m.rejected
		nMiss += m.summary.counts.missReachable or 0
	end
	table.insert(
		out,
		`{#matches} match(es); Bug! marks {nMarks}; twitch events {nTw}; rejected touches {nRej}; reachable misses {nMiss}`
	)
	table.insert(out, "")
	table.insert(out, "## Bug! marks")
	if nMarks == 0 then
		table.insert(out, "none")
	end
	for _, m in matches do
		for _, mark in m.marks do
			local w = LiveReport.window(m, mark)
			table.insert(out, "")
			table.insert(
				out,
				`### {m.name}: mark at t {string.format("%.3f", mark.t)} frame {mark.frame} by {tostring(
					mark.by
				)}{if mark.note then ` — "{mark.note}"` else ""}`
			)
			table.insert(out, `events within ±{LiveReport.MARK_WINDOW} s:`)
			for _, e in w.events do
				table.insert(out, eventLine(e))
			end
			table.insert(out, `samples within ±{LiveReport.MARK_WINDOW} s ({#w.samples}):`)
			for i, s in w.samples do
				table.insert(out, sampleLine(s, w.tasks[i]))
			end
		end
	end
	-- T-151: one stutter verdict per match, right after the Bug! marks
	table.insert(out, "")
	table.insert(out, "## Performance")
	if #matches == 0 then
		table.insert(out, "none")
	end
	for _, m in matches do
		table.insert(out, `- {m.name}: **{m.perfSummary.verdict}**`)
	end
	for _, m in matches do
		table.insert(out, "")
		table.insert(out, `## {m.name}`)
		local h = m.header or {}
		table.insert(
			out,
			`job {tostring(h.job)}, place version {tostring(h.placeVersion)}, sha {tostring(h.sha)}; {m.lines} lines ({m.bad} unreadable), {#m.samples} track samples at {m.hz} Hz, {#m.spans} rallies`
		)
		if m.missing and #m.missing > 0 then
			local ms = {}
			for _, c in m.missing do
				table.insert(ms, tostring(c))
			end
			table.insert(out, `**chunks missing:** {table.concat(ms, ", ")} (dropped or not written yet)`)
		end
		if m.dropped > 0 then
			table.insert(
				out,
				`**server dropped {m.dropped} chunk(s) / line(s)** (write give-ups or the pending cap)`
			)
		end
		if m.stopped then
			table.insert(
				out,
				"**day cap x1.25: chunks stopped** (only Bug! marks and their track after that)"
			)
		elseif m.capped then
			table.insert(out, "**day cap reached: track off** (events kept; track only around Bug! marks)")
		end
		table.insert(out, "")
		table.insert(out, `### Twitch events ({#m.twitches})`)
		for _, tw in m.twitches do
			table.insert(
				out,
				`- {tw.id}: t {string.format("%.2f", tw.from)}–{string.format("%.2f", tw.to)}, net {f2(
					tw.net
				)} studs, path {f2(tw.path)} studs per {LiveReport.TWITCH.window} s`
			)
		end
		table.insert(out, "")
		table.insert(out, `### Rejected touches ({#m.rejected})`)
		for _, r in m.rejected do
			table.insert(
				out,
				`- {r.kind} {r.reason} by {tostring(r.who)} at frame {r.frame} t {string.format("%.3f", r.t)}`
			)
		end
		table.insert(out, "")
		table.insert(out, `### Performance (T-151; {#m.perf} perf lines)`)
		for _, line in LiveReport.perfSummaryLines(m.perfSummary) do
			table.insert(out, line)
		end
		if #m.perf > 0 then
			table.insert(out, "per minute:")
		end
		for _, line in LiveReport.perfLines(m.perf) do
			table.insert(out, line)
		end
		table.insert(out, "")
		table.insert(out, "### Misses (T-094)")
		for _, line in MatchRecord.missReport(m.summary) do
			table.insert(out, "    " .. line)
		end
		table.insert(out, "")
		table.insert(out, "### Summary (match_stats)")
		for _, line in MatchRecord.report(m.summary) do
			table.insert(out, "    " .. line)
		end
	end
	table.insert(out, "")
	return table.concat(out, "\n")
end

-- The JSON report (a plain table; the tool encodes it): per match the counts, marks with their windows' samples,
-- twitches, rejected touches and reachable misses.
function LiveReport.json(matches: { Match }): { [string]: any }
	local list = {}
	for _, m in matches do
		local marks = {}
		for _, mark in m.marks do
			local w = LiveReport.window(m, mark)
			table.insert(marks, { mark = mark, samples = w.samples, tasks = w.tasks, events = w.events })
		end
		local misses = {}
		for _, x in m.summary.misses or {} do
			if x.reachable then
				table.insert(misses, x)
			end
		end
		table.insert(list, {
			name = m.name,
			header = m.header,
			lines = m.lines,
			bad = m.bad,
			samples = #m.samples,
			rallies = #m.spans,
			missing = m.missing,
			capped = m.capped,
			stopped = m.stopped,
			dropped = m.dropped,
			marks = marks,
			twitches = m.twitches,
			rejected = m.rejected,
			misses = misses,
			perf = m.perf,
			perfSummary = m.perfSummary,
			counts = m.summary.counts,
		})
	end
	return { v = 1, matches = list }
end

return LiveReport
