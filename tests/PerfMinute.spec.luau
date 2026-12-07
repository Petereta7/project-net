--!strict
-- T-139 part 2: src/shared/PerfMinute (the per-minute perf line of the live recording), its server / client wiring, the
-- headless recorder's perf=1 option and live_report's Perf section.
-- Mutation notes (STANDBY, Coder C, 2026-12-05): 54 hand-written mutants of src/shared/PerfMinute.luau (round / ms scale;
-- addStep's NaN / negative / inf guards, max, sample cap, n; serverStats' percentiles, rounding and reset; addFrame's guards,
-- spike edge, worst; clientStep's ms scale, dt guards, due edge and reset; clientReport's rounding and reset; validReport's
-- finite / whole tests, caps, spikes <= frames and rounding; allow's gap edge and window; forget; perfEvent's seconds and key)
-- against every spec that requires it (PerfMinute; MatchRecord / LiveReport reach it only through this spec's rows).
-- 37 killed before; the "mutation:" rows below kill 12 more (ms -> 0.1 ms; a 0 ms step / frame counts; an inf frame is
-- ignored; clientStep's negative / inf dt guards and its `>=` due edge; client and server worst rounding; server mem
-- rounding; worst's own cap; the userId string key). 5 equivalent: addStep / addFrame `> max` -> `>=` (the same value is
-- kept), clientStep `dt > 0` -> `>= 0` (adds 0), clientStep without `dt == dt` (NaN > 0 is already false), and
-- validReport's spikes cap -> math.huge (spikes <= frames <= PerfMaxFrames).

local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local LiveReport = require("./LiveReport")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")
local PerfMinute = require("../src/shared/PerfMinute")
local expect = require("./expect")

local R = Config.Recording

local function limits(over: { [string]: number }?): any
	local l = table.clone(R) :: any
	for k, v in over or {} do
		l[k] = v
	end
	return l
end

local function strip(src: string): string
	return (string.gsub(src, "%-%-[^\n]*", ""))
end

return function(test)
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	test = require("./SpikePre226")(test, {
		"T-139 p2 match_record perf=1: a perf line per PerfSeconds of game time; replay passes; perf off = no line",
	})
	test(
		"T-139 p2 server stats: n / p50 / p99 / max over a minute, rounded to 0.01 ms, then a fresh minute",
		function()
			local t = PerfMinute.newServer()
			for i = 100, 1, -1 do
				PerfMinute.addStep(t, i + 0.004, R)
			end
			local s = PerfMinute.serverStats(t)
			expect.equal(s.n, 100)
			expect.near(s.p50, 50, 1e-9)
			expect.near(s.p99, 99, 1e-9)
			expect.near(s.max, 100, 1e-9)
			local again = PerfMinute.serverStats(t)
			expect.equal(`{again.n} {again.p50} {again.p99} {again.max}`, "0 0 0 0")
			-- non-finite / negative steps are not counted
			PerfMinute.addStep(t, 0 / 0, R)
			PerfMinute.addStep(t, math.huge, R)
			PerfMinute.addStep(t, -1, R)
			PerfMinute.addStep(t, 16.7, R)
			local one = PerfMinute.serverStats(t)
			expect.equal(one.n, 1)
			expect.near(one.max, 16.7, 1e-9)
		end
	)

	test(
		"T-139 p2 server stats: past PerfMaxSamples n and max still count, percentiles use the kept samples",
		function()
			local l = limits({ PerfMaxSamples = 10 })
			local t = PerfMinute.newServer()
			for _ = 1, 10 do
				PerfMinute.addStep(t, 16, l)
			end
			PerfMinute.addStep(t, 250, l) -- the hitch after the cap: still the max
			expect.equal(#t.samples, 10)
			local s = PerfMinute.serverStats(t)
			expect.equal(s.n, 11)
			expect.near(s.max, 250, 1e-9)
			expect.near(s.p99, 16, 1e-9)
		end
	)

	test(
		"T-139 p2 client: spike = a frame over PerfSpikeMs, exactly at it is not; worst; reset after a report",
		function()
			local c = PerfMinute.newClient()
			for _, dt in { 16.7, 50, 50.01, 33, 120, 0 / 0, -5 } do
				PerfMinute.addFrame(c, dt, R)
			end
			expect.equal(c.frames, 5)
			expect.equal(c.spikes, 2)
			local p = PerfMinute.clientReport(c, 812.345)
			expect.equal(`{p.perf.frames} {p.perf.spikes} {p.perf.worst} {p.perf.mem}`, "5 2 120 812.3")
			expect.equal(`{c.frames} {c.spikes} {c.worst}`, "0 0 0")
		end
	)

	test(
		"T-139 p2 client: one report per PerfSeconds at 30 / 60 / 144 fps, within one frame of the period",
		function()
			for _, fps in { 30, 60, 144 } do
				local c = PerfMinute.newClient()
				local dt = 1 / fps
				local reports, lastAt, frames = {}, 0, 0
				-- 10 minutes + 20 frames: the float sum of dt can land a hair under 60 s, so a report may take one more frame
				for i = 1, fps * 600 + 20 do
					if PerfMinute.clientStep(c, dt, R) then
						frames = i
						local p = PerfMinute.clientReport(c, 500)
						table.insert(reports, p.perf)
						local gap = i * dt - lastAt
						lastAt = i * dt
						expect.truthy(
							gap >= R.PerfSeconds - 1e-9 and gap <= R.PerfSeconds + dt + 1e-9,
							`{fps} fps: report gap {gap} s`
						)
					end
				end
				expect.equal(#reports, 10, `{fps} fps reports`)
				local counted = 0
				for _, r in reports do
					counted += r.frames
					expect.equal(r.spikes, 0)
				end
				expect.equal(counted, frames, `{fps} fps: every frame up to the last report is in a report`)
			end
			-- a 3 s hitch counts as one spike frame and doesn't produce two reports in one frame
			local c = PerfMinute.newClient()
			local due = 0
			for _ = 1, 59 * 60 do
				if PerfMinute.clientStep(c, 1 / 60, R) then
					due += 1
				end
			end
			expect.equal(due, 0)
			expect.truthy(PerfMinute.clientStep(c, 3, R), "the hitch frame makes the report due")
			local p = PerfMinute.clientReport(c, 1)
			expect.equal(`{p.perf.spikes} {p.perf.worst}`, "1 3000")
			expect.equal(c.elapsed, 0)
		end
	)

	test(
		"T-139 p2 validation: a clean report passes (round trip); every malformed payload is dropped",
		function()
			local c = PerfMinute.newClient()
			PerfMinute.addFrame(c, 70, R)
			PerfMinute.addFrame(c, 16, R)
			local sent = PerfMinute.clientReport(c, 1024.06)
			local got = PerfMinute.validReport(sent, R)
			expect.truthy(got ~= nil, "clean report")
			local g = got :: PerfMinute.Report
			expect.equal(`{g.frames} {g.spikes} {g.worst} {g.mem}`, "2 1 70 1024.1")
			local extra = PerfMinute.validReport(
				{ perf = { frames = 1, spikes = 0, worst = 1, mem = 1, junk = "x" } },
				R
			)
			expect.truthy(extra ~= nil and (extra :: any).junk == nil, "extra fields are dropped, not copied")
			local function bad(label: string, payload: any)
				expect.equal(PerfMinute.validReport(payload, R), nil, label)
			end
			local ok = { frames = 3600, spikes = 2, worst = 80, mem = 900 }
			local function with(k: string, v: any): any
				local p = table.clone(ok) :: any
				p[k] = v
				return { perf = p }
			end
			bad("nil", nil)
			bad("number", 5)
			bad("string", "perf")
			bad("open payload", { open = true })
			bad("perf not a table", { perf = 1 })
			bad("empty perf", { perf = {} })
			for _, k in { "frames", "spikes", "worst", "mem" } do
				bad(`{k} missing`, with(k, nil))
				bad(`{k} string`, with(k, "1"))
				bad(`{k} NaN`, with(k, 0 / 0))
				bad(`{k} inf`, with(k, math.huge))
				bad(`{k} negative`, with(k, -1))
				bad(`{k} boolean`, with(k, true))
			end
			bad("fractional frames", with("frames", 10.5))
			bad("fractional spikes", with("spikes", 1.5))
			bad("spikes > frames", with("spikes", 3601))
			bad("frames over PerfMaxFrames", with("frames", R.PerfMaxFrames + 1))
			bad("worst over PerfMaxFrameMs", with("worst", R.PerfMaxFrameMs + 1))
			bad("mem over PerfMaxMemoryMb", with("mem", R.PerfMaxMemoryMb + 1))
			expect.truthy(
				PerfMinute.validReport(with("frames", R.PerfMaxFrames), R) ~= nil,
				"at the frame cap"
			)
			expect.truthy(
				PerfMinute.validReport({ perf = { frames = 0, spikes = 0, worst = 0, mem = 0 } }, R) ~= nil
			)
		end
	)

	test(
		"T-139 p2 rate limit: one report per player per PerfMinGapSeconds; refused ones don't move it; forget",
		function()
			local g = PerfMinute.newGate()
			local gap = R.PerfMinGapSeconds
			expect.truthy(PerfMinute.allow(g, 1, 100, R), "first")
			expect.truthy(not PerfMinute.allow(g, 1, 100, R), "same instant")
			expect.truthy(not PerfMinute.allow(g, 1, 100 + gap - 0.01, R), "just inside the gap")
			expect.truthy(PerfMinute.allow(g, 2, 100.5, R), "another player has its own window")
			expect.truthy(PerfMinute.allow(g, 1, 100 + gap, R), "at the gap (refusals didn't move it)")
			-- a flood: 600 sends in 60 s -> 2 accepted
			local g2 = PerfMinute.newGate()
			local accepted = 0
			for i = 0, 599 do
				if PerfMinute.allow(g2, 7, i * 0.1, R) then
					accepted += 1
				end
			end
			expect.equal(accepted, math.ceil(60 / gap))
			PerfMinute.forget(g, 1)
			expect.equal(g.last[1], nil)
			expect.truthy(PerfMinute.allow(g, 1, 101, R), "after forget")
		end
	)

	test("T-139 p2 the line: perfEvent fields encode as one MatchLog line with players by userId", function()
		local ev = PerfMinute.perfEvent(
			{ n = 3600, p50 = 16.67, p99 = 18.2, max = 41.5 },
			{ [123] = { frames = 3500, spikes = 4, worst = 220.5, mem = 1500.2 } },
			60.004
		)
		ev.ev = "perf"
		local line = MatchLog.encode(ev)
		expect.truthy(string.find(line, '"ev":"perf"', 1, true) ~= nil, line)
		local back = MatchLog.decode(line)
		expect.equal(back.seconds, 60)
		expect.equal(back.server.max, 41.5)
		expect.equal(back.players["123"].spikes, 4)
	end)

	test(
		"T-139 p2 wiring: the server listener validates + rate-limits before storing; client wrapped + no clock",
		function()
			local rec = strip(fs.readFile("src/server/Services/RecorderService.luau"))
			local s = string.find(rec, "Net.ReplayState().OnServerEvent:Connect(", 1, true)
			expect.truthy(s ~= nil, "RecorderService listens on ReplayState")
			local body = string.sub(rec, s :: number, (s :: number) + 600)
			local v = string.find(body, "PerfMinute.validReport(payload, R)", 1, true)
			local a = string.find(body, "PerfMinute.allow(perfGate, player.UserId", 1, true)
			local store = string.find(body, "perfReports[player.UserId] = report", 1, true)
			expect.truthy(
				v and a and store and v < (store :: number) and a < (store :: number),
				"validate + allow before store"
			)
			expect.truthy(
				string.find(body, "active or liveOn()", 1, true) ~= nil,
				"only while a match records"
			)
			expect.truthy(
				string.find(rec, "PerfMinute.forget(perfGate, player.UserId)", 1, true) ~= nil,
				"forget on leave"
			)
			-- the server step comes from the Heartbeat deltaTime, the line from PerfSeconds of real time
			expect.truthy(string.find(rec, "PerfMinute.addStep(perfServer, dt * 1000, R)", 1, true) ~= nil)
			expect.truthy(string.find(rec, "real - perfFrom >= R.PerfSeconds", 1, true) ~= nil)
			local cli = strip(fs.readFile("src/client/Controllers/PerfReportController.luau"))
			expect.truthy(
				string.find(cli, 'PerfProbe.wrap("PerfReportController.frame", frame)', 1, true) ~= nil
			)
			expect.truthy(string.find(cli, "os.clock", 1, true) == nil, "client sums frame dt, no clock read")
			local fires = 0
			for _ in string.gmatch(cli, "FireServer%(") do
				fires += 1
			end
			expect.equal(fires, 1, "one send site, inside the clientStep-due branch")
			expect.truthy(string.find(cli, "if PerfMinute.clientStep(tally, dt, R) then", 1, true) ~= nil)
			-- ReplayService still ignores a { perf } payload
			local ReplayStore = require("../src/shared/ReplayStore")
			expect.equal(
				ReplayStore.validState({ perf = { frames = 1, spikes = 0, worst = 1, mem = 1 } }),
				nil
			)
		end
	)

	-- The perf=1 row as a function of the ball it runs on (T-229: the pinned row keeps the pre-T-226 spike); `perf` false is
	-- the T-229 mutant (a recorder that drops perf=1).
	local function perfRecordRow(perf: boolean, rallies: number)
		local opts: any = { fps = 30, teamSize = 6, seed = 8501 }
		local plain = MatchRecord.record(opts, rallies, "t")
		local o2 = table.clone(opts)
		o2.perf = perf
		local rec = MatchRecord.record(o2, rallies, "t")
		expect.equal(rec.err, nil)
		local perfLines, others = {}, {}
		for i, l in rec.lines do
			if string.find(l, '"ev":"perf"', 1, true) then
				table.insert(perfLines, MatchLog.decode(l))
			elseif i > 1 then
				table.insert(others, l)
			end
		end
		local game = rec.sim.game
		expect.truthy(game >= 2 * R.PerfSeconds, `{rallies} rallies cover {game} s of game time`)
		local nLines = #perfLines
		expect.truthy(
			nLines >= 1 and nLines <= math.floor(game / R.PerfSeconds),
			`{nLines} perf lines in {game} s`
		)
		local last = 0
		for _, p in perfLines do
			expect.truthy(
				p.seconds >= R.PerfSeconds
					and p.seconds < R.PerfSeconds + Config.Rules.PointScoredDuration + 1,
				`covers {p.seconds} s`
			) -- a point-scored pause can fall in the last frame step
			expect.truthy(p.t - last >= R.PerfSeconds - 1e-6, "a minute apart")
			last = p.t
			expect.truthy(p.server.n > 0 and p.server.p50 <= p.server.p99 and p.server.p99 <= p.server.max)
			expect.equal(next(p.players), nil, "no clients in the sim")
		end
		-- every other line is the perf=0 log's (the header aside): recording only
		expect.equal(#others, #plain.lines - 1)
		for i, l in others do
			if l ~= plain.lines[i + 1] then
				expect.equal(l, plain.lines[i + 1], `line {i + 1}`)
			end
		end
		expect.truthy(string.find(rec.lines[1], '"perf":true', 1, true) ~= nil, "header says perf")
		expect.truthy(string.find(plain.lines[1], '"perf"', 1, true) == nil, "perf off: no header field")
		for _, l in plain.lines do
			expect.truthy(string.find(l, '"ev":"perf"', 1, true) == nil, "perf off: no perf line")
		end
		-- replay: wall times differ, perf lines compare by position; another event still fails
		local r = MatchRecord.replay(rec.lines)
		expect.truthy(r.ok, `replay {tostring(r.reason)} at {tostring(r.line)}`)
		local broken = table.clone(rec.lines)
		local idx = #broken
		broken[idx] = string.gsub(broken[idx], '"frame":', '"frame":9', 1)
		expect.truthy(not MatchRecord.replay(broken).ok, "a changed non-perf line still mismatches")
	end
	test(
		"T-139 p2 match_record perf=1: a perf line per PerfSeconds of game time; replay passes; perf off = no line",
		function()
			perfRecordRow(true, 24) -- T-235: 24 (was 12; 12 rallies now cover 71.8 s)
		end
	)
	-- T-229 live twin. On the T-226 spike the rallies are shorter: seed 8501's 12 rallies cover 100.6 s of game time, under
	-- the row's 2 x PerfSeconds (120 s), so the pinned scene fails. Scan (12 / 14 / 16 / 18 / 20 rallies: 100.6 / 116.0 /
	-- 136.9 / 153.0 / 169.0 s): the twin records 18 rallies. T-235 (whole-jump float): 18 rallies cover 103.9 s; scan
	-- (20 / 22 / 24 / 26: 120.6 / 133.0 / 145.3 / 153.6 s): 24 rallies.
	test(
		"T-139 p2 match_record perf=1: a perf line per PerfSeconds of game time; replay passes; perf off = no line (live ball)",
		function()
			perfRecordRow(true, 24)
		end,
		{ slow = true }
	)
	-- T-229 mutant: a recorder that drops perf=1 (the option not passed) -> no perf line, the row fails.
	test("T-229 mutation: perf=1 dropped fails the perf record row (live ball)", function()
		local ok = pcall(perfRecordRow, false, 24)
		expect.equal(ok, false, "the perf record row fails with perf dropped")
	end, { slow = true })

	test("T-139 p2 live_report: Perf section per minute + match totals; JSON carries the rows", function()
		local lines = {
			MatchLog.encode({ ev = "header", sha = "live", job = "j", placeVersion = 9 }),
			MatchLog.encode({
				ev = "perf",
				t = 120,
				frame = 7200,
				seconds = 60,
				server = { n = 3600, p50 = 16.67, p99 = 17.1, max = 33.4 },
				players = {
					["55"] = { frames = 3500, spikes = 0, worst = 30.2, mem = 900 },
					["12"] = { frames = 3400, spikes = 3, worst = 140, mem = 1200 },
				},
			}),
			MatchLog.encode({
				ev = "perf",
				t = 60,
				frame = 3600,
				seconds = 60,
				server = { n = 3600, p50 = 16.6, p99 = 18, max = 72.25 },
				players = { ["12"] = { frames = 3550, spikes = 1, worst = 61, mem = 1100 } },
			}),
			MatchLog.encode({ ev = "perf", t = 130, server = "broken" }),
		}
		local m = LiveReport.analyse("m1", MatchLog.join(lines), nil)
		expect.equal(#m.perf, 2, "the malformed line is skipped")
		expect.equal(m.perf[1].t, 60, "time order")
		expect.equal(`{m.perf[2].players[1].id} {m.perf[2].players[2].id}`, "12 55", "players by id")
		local md = LiveReport.markdown({ m })
		expect.truthy(string.find(md, "### Performance (T-151; 2 perf lines)", 1, true) ~= nil, md)
		expect.truthy(
			string.find(
				md,
				"server step p50 16.60 / p99 18.00 / max 72.25 ms over 3600 frames; 12 1/3550 spikes worst 61.0 ms 1100 MB",
				1,
				true
			) ~= nil,
			md
		)
		expect.truthy(
			string.find(
				md,
				"**match:** server worst step 72.25 ms; 12 4/6950 spikes, worst 140.0 ms, peak 1200 MB; 55 0/3500 spikes, worst 30.2 ms, peak 900 MB",
				1,
				true
			) ~= nil,
			md
		)
		local j = LiveReport.json({ m })
		expect.equal(#j.matches[1].perf, 2)
		local empty = LiveReport.analyse("m2", lines[1], nil)
		expect.equal(#LiveReport.perfLines(empty.perf), 0)
	end)

	test("mutation: every ms value rounds to 0.01 ms (not 0.1)", function()
		local t = PerfMinute.newServer()
		PerfMinute.addStep(t, 16.674, R)
		expect.equal(PerfMinute.serverStats(t).max, 16.67)
		local got = PerfMinute.validReport({ perf = { frames = 1, spikes = 0, worst = 16.674, mem = 1 } }, R)
		expect.equal((got :: PerfMinute.Report).worst, 16.67)
		local c = PerfMinute.newClient()
		PerfMinute.addFrame(c, 16.674, R)
		expect.equal(PerfMinute.clientReport(c, 1).perf.worst, 16.67)
		-- memory to 0.1 MB on the server too (not only in the client's own report)
		local m = PerfMinute.validReport({ perf = { frames = 1, spikes = 0, worst = 1, mem = 812.345 } }, R)
		expect.equal((m :: PerfMinute.Report).mem, 812.3)
	end)

	test(
		"mutation: worst and mem are accepted up to their own caps (PerfMaxFrameMs / PerfMaxMemoryMb)",
		function()
			expect.truthy(R.PerfMaxFrameMs > R.PerfMaxMemoryMb, "the caps differ, so a swapped cap shows")
			local w = PerfMinute.validReport(
				{ perf = { frames = 1, spikes = 1, worst = R.PerfMaxFrameMs, mem = R.PerfMaxMemoryMb } },
				R
			)
			expect.truthy(w ~= nil, "both at their caps")
		end
	)

	test("mutation: perfEvent keys players by the userId string (JSON object, not an array)", function()
		local r = { frames = 1, spikes = 0, worst = 1, mem = 1 }
		local ev = PerfMinute.perfEvent({ n = 0, p50 = 0, p99 = 0, max = 0 }, { [1] = r, [123] = r }, 60)
		expect.equal(ev.players["1"], r)
		expect.equal(ev.players["123"], r)
		expect.equal(ev.players[1], nil)
	end)

	test("mutation: a 0 ms step / frame counts (only negative, NaN or inf ones are ignored)", function()
		local t = PerfMinute.newServer()
		PerfMinute.addStep(t, 0, R)
		expect.equal(PerfMinute.serverStats(t).n, 1)
		local c = PerfMinute.newClient()
		PerfMinute.addFrame(c, 0, R)
		PerfMinute.addFrame(c, math.huge, R)
		expect.equal(`{c.frames} {c.spikes} {c.worst}`, "1 0 0")
	end)

	test(
		"mutation: clientStep - a frame of exactly PerfSeconds is due; NaN / inf / negative dt never move the period",
		function()
			local P = R.PerfSeconds
			local c = PerfMinute.newClient()
			expect.truthy(PerfMinute.clientStep(c, P, R), "exactly PerfSeconds is due")
			expect.equal(c.elapsed, 0)
			-- an inf frame is not counted and doesn't make a report due
			expect.truthy(not PerfMinute.clientStep(c, math.huge, R), "inf dt: not due")
			expect.equal(`{c.frames} {c.elapsed}`, "1 0")
			-- a NaN frame doesn't poison the sum: the period still ends on time
			expect.truthy(not PerfMinute.clientStep(c, 0 / 0, R), "NaN dt: not due")
			expect.truthy(not PerfMinute.clientStep(c, P - 1, R))
			expect.truthy(PerfMinute.clientStep(c, 1, R), "due after NaN")
			-- a negative frame doesn't take time back
			expect.truthy(not PerfMinute.clientStep(c, P - 1, R))
			expect.truthy(not PerfMinute.clientStep(c, -10, R), "negative dt: not due")
			expect.truthy(PerfMinute.clientStep(c, 1, R), "due after a negative dt")
		end
	)
end
