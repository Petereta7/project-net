--!strict
-- T-120 part C slice 3: LiveReport (tools/live_report's pure side). Live-ball spans, the track twitch detector
-- (R-117's rule: net < 0.5 stud over 1 s while the path > 2 studs, live-ball time only; walking, standing, the ball,
-- dead-ball time and a sample gap are not twitches), and the report on a recorded match (MatchSim through
-- MatchRecord, the same MatchLog v1 the live recorder writes) with a synthetic track, a Bug! mark and a rejected
-- touch: the marks come first with every sample of ±10 s, each bot's last task, the twitch, the rejected touch, the
-- miss report and the summary; the JSON report encodes.
local LiveRecording = require("../src/shared/LiveRecording")
local LiveReport = require("./LiveReport")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")
local serde = require("@lune/serde")

type Pos = { x: number, z: number, state: string? }

-- A track line per 100 samples at 10 Hz from t0 to t1, `at(id, t)` -> position (nil = absent).
local function trackLines(ids: { string }, t0: number, t1: number, at: (string, number) -> Pos?): { string }
	local out = {}
	local tr = LiveRecording.newTrack(10)
	local k = 0
	local t = t0
	while t <= t1 + 1e-9 do
		local actors = {}
		for _, id in ids do
			local p = at(id, t)
			if p then
				actors[id] = { x = p.x, y = 3, z = p.z, yaw = 90, state = p.state }
			end
		end
		LiveRecording.addSample(tr, math.round(t * 60), t, actors)
		k += 1
		if LiveRecording.trackSamples(tr) >= 100 then
			table.insert(out, MatchLog.encode(LiveRecording.trackEvent(tr)))
			tr = LiveRecording.newTrack(10)
		end
		t = t0 + k / 10
	end
	local last = LiveRecording.trackEvent(tr)
	if last then
		table.insert(out, MatchLog.encode(last))
	end
	return out
end

local function decodeAll(ls: { string }): { LiveRecording.Sample }
	local out = {}
	for _, l in ls do
		for _, s in LiveRecording.decodeTrack(MatchLog.decode(l)) do
			table.insert(out, s)
		end
	end
	return out
end

-- 0.4 stud side to side every sample: net ≤ 0.4, path 10 steps × 0.4 = 4 studs per second
local function jitter(t: number): number
	return if math.round(t * 10) % 2 == 0 then 0 else 0.4
end

return function(test)
	test("T-120 live_report spans: rally -> point, an open rally runs to the log's end", function()
		local s = LiveReport.spans({
			{ ev = "header" },
			{ ev = "rally", t = 1 },
			{ ev = "touch", t = 2 },
			{ ev = "point", t = 5 },
			{ ev = "rally", t = 8 },
			{ ev = "rally", t = 12 },
			{ ev = "touch", t = 20 },
		})
		expect.equal(#s, 3)
		expect.equal(`{s[1][1]}-{s[1][2]} {s[2][1]}-{s[2][2]} {s[3][1]}-{s[3][2]}`, "1-5 8-12 12-20")
	end)

	test(
		"T-120 live_report twitch: jitter in live play only; walking / still / ball / dead ball / gap are not",
		function()
			local spans = { { 0, 10 } }
			local ids = { "-1", "-2", "-3", "ball", "7", "-9" }
			local samples = decodeAll(trackLines(ids, 0, 20, function(id: string, t: number): Pos?
				if id == "-1" then
					-- twitches from 2 to 5 s, walks before and after
					return if t >= 2 and t <= 5
						then { x = 4 + jitter(t), z = 0 }
						else { x = if t < 2 then 2 * t / 2 else 4 + (t - 5), z = 0 }
				elseif id == "-2" then
					return { x = 10, z = t * 3 } -- walks 3 studs/s
				elseif id == "-3" then
					return { x = -5, z = -5, state = if t > 3 then "block" else nil } -- still
				elseif id == "ball" then
					return { x = jitter(t), z = 0 } -- the ball shakes too: never reported
				elseif id == "7" then
					return if t >= 12 then { x = jitter(t), z = 7 } else { x = 0, z = 7 } -- jitter only in dead-ball time
				else
					-- jitter 2.5 .. 2.9 (path 2.0) and 3.2 .. 3.6 (1.6) around a 0.3 s hole (3.0, 3.1 absent): each run alone
					-- stays at path <= 2, but a window across the hole (2.4 -> 3.4: 2.0 + 0.4 + 0.8 = 3.2) would be a twitch
					if t > 2.95 and t < 3.15 then
						return nil
					end
					local on = (t > 2.45 and t < 2.95) or (t > 3.15 and t < 3.65)
					return if on then { x = jitter(t), z = 9 } else { x = 0, z = 9 }
				end
			end))
			local tw = LiveReport.twitches(samples, spans, 10)
			expect.equal(#tw, 1, "exactly one twitch event")
			local e = tw[1]
			expect.equal(e.id, "-1")
			expect.truthy(e.from >= 1.95 and e.from <= 2.05, `from {e.from}`)
			-- the event runs to the end of the last 1 s window that still holds enough of the jitter (walking 1 stud/s after it)
			expect.truthy(e.to >= 4.95 and e.to <= 6.05, `to {e.to}`)
			expect.truthy(e.net < 0.5 and e.path > 2, "net / path in the event")
			-- whole samples missing (a lost chunk / a skipped sampler), not just the actor: the same pattern with the
			-- 3.0 / 3.1 samples gone from the stream; a window across the 0.3 s gap would be a twitch, the gap breaks it
			local gapped = {}
			for _, sm in
				decodeAll(trackLines({ "-9" }, 0, 6, function(_, t)
					local on = (t > 2.45 and t < 2.95) or (t > 3.15 and t < 3.65)
					return { x = if on then jitter(t) else 0, z = 9 }
				end))
			do
				if not (sm.t > 2.95 and sm.t < 3.15) then
					table.insert(gapped, sm)
				end
			end
			expect.equal(#LiveReport.twitches(gapped, spans, 10), 0, "a sample gap breaks the window")
			-- the same jitter at 0.2 stud: path 10 × 0.2 = 2.0, not > 2 -> no event (the boundary)
			local small = decodeAll(trackLines({ "-1" }, 0, 5, function(_, t)
				return { x = jitter(t) / 2, z = 0 }
			end))
			expect.equal(#LiveReport.twitches(small, spans, 10), 0, "path exactly 2 is not a twitch")
			local over = decodeAll(trackLines({ "-1" }, 0, 5, function(_, t)
				return { x = jitter(t) * 0.525, z = 0 } -- 0.21 stud steps: path 2.1
			end))
			expect.equal(#LiveReport.twitches(over, spans, 10), 1, "path just over 2 is")
		end
	)

	test(
		"T-120 live_report on a recorded match: marks first with ±10 s frames + tasks, twitch, rejects, misses",
		function()
			local rec =
				MatchRecord.record({ fps = 60, teamSize = 6, seed = 4242, difficulty = 1 } :: any, 3, "live")
			expect.equal(rec.err, nil)
			local events = MatchRecord.decodeAll(rec.lines)
			local spans = LiveReport.spans(events)
			expect.truthy(#spans >= 3, "three rallies")
			local first = spans[1]
			local tEnd = 0
			local bot: number? = nil
			for _, e in events do
				tEnd = math.max(tEnd, e.t or 0)
				if e.ev == "decision" and bot == nil then
					bot = e.bot
				end
			end
			local twitchAt = first[1] + 0.5
			local ids = { tostring(bot), "ball" }
			local track = trackLines(ids, 0, tEnd, function(id: string, t: number): Pos?
				if id == "ball" then
					return { x = 0, z = t }
				end
				if t >= twitchAt and t <= twitchAt + 2 then
					return { x = -6 + jitter(t), z = 1 }
				end
				return { x = -6, z = 1 + t / 4 }
			end)
			-- the live stream: the header, events and track lines interleaved by time, a mark and a rejected touch
			local markT = first[1] + 1
			local out = { rec.lines[1] }
			local extra = {
				{
					t = markT,
					line = MatchLog.encode({
						ev = "mark",
						by = 99,
						note = "bot shakes",
						t = markT,
						frame = 1,
					}),
				},
				{
					t = markT + 0.2,
					line = MatchLog.encode({
						ev = "touch",
						who = 99,
						kind = "Set",
						accepted = false,
						reason = "stale",
						t = markT + 0.2,
						frame = 2,
					}),
				},
			}
			for i = 2, #rec.lines do
				local e = MatchLog.decode(rec.lines[i])
				table.insert(extra, { t = e.t or 0, line = rec.lines[i] })
			end
			for _, l in track do
				table.insert(extra, { t = tEnd + 1, line = l }) -- track lines may come late (a 10 s block); order kept by t
			end
			table.sort(extra, function(a, b)
				return a.t < b.t
			end)
			for _, x in extra do
				table.insert(out, x.line)
			end
			table.insert(out, "not json")
			local m = LiveReport.analyse("20261130/job-1", MatchLog.join(out), { missing = { 4 } })
			expect.equal(m.bad, 1, "one unreadable line counted")
			expect.equal(#m.marks, 1)
			expect.equal(#m.rejected, 1)
			expect.equal(m.rejected[1].reason, "stale")
			expect.equal(#m.twitches, 1, "the synthetic twitch")
			expect.equal(m.twitches[1].id, tostring(bot))
			expect.equal(m.summary.counts.matches, 1)
			expect.equal(m.summary.counts.rallies, #spans)
			local w = LiveReport.window(m, m.marks[1])
			-- ±10 s at 10 Hz = 201 samples, clipped at t 0
			local expectN = 0
			for _, s in m.samples do
				if s.t >= markT - 10 and s.t <= markT + 10 then
					expectN += 1
				end
			end
			expect.equal(#w.samples, expectN)
			expect.truthy(#w.samples >= 100, "a mark window has the frames around it")
			-- the bot's task at the sample after its first decision is that decision's action
			local sawTask = false
			for i, s in w.samples do
				if w.tasks[i][tostring(bot)] ~= nil and s.actors[tostring(bot)] then
					sawTask = true
				end
			end
			expect.truthy(sawTask, "tasks per sample")
			local md = LiveReport.markdown({ m })
			local iMarks = string.find(md, "## Bug! marks", 1, true) :: number
			local iMark = string.find(md, 'by 99 — "bot shakes"', 1, true) :: number
			local iMatch = string.find(md, "\n## 20261130/job-1", 1, true) :: number
			local iTw = string.find(md, "### Twitch events (1)", 1, true) :: number
			local iRej = string.find(md, "### Rejected touches (1)", 1, true) :: number
			expect.truthy(iMarks and iMark and iMatch and iTw and iRej, "every section is there")
			expect.truthy(
				iMarks < iMark and iMark < iMatch and iMatch < iTw and iTw < iRej,
				"marks come first"
			)
			expect.truthy(string.find(md, "**chunks missing:** 4", 1, true), "missing chunks shown")
			expect.truthy(string.find(md, "**mark**", 1, true), "the mark event is in its window")
			expect.truthy(string.find(md, "Set stale by 99", 1, true))
			local j = LiveReport.json({ m })
			local text = serde.encode("json", j)
			local back = serde.decode("json", text)
			expect.equal(back.matches[1].marks[1].mark.note, "bot shakes")
			expect.equal(#back.matches[1].marks[1].samples, #w.samples)
			expect.equal(#back.matches[1].twitches, 1)
		end
	)
end
