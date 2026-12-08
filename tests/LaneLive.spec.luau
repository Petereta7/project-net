--!strict
-- T-240 part 2: the live lane file (tests/LaneLive) that the coder loops refresh every ~15 s from the stream file and
-- the lane-events hook file, and the dry-run scenarios (tests/FakeStream) the loops play with -FakeKind. Each scenario
-- is written the way the tee writes it (line by line as time passes), folded at the loop's cadence, and judged by
-- tests/LaneState at the watchdog's 60-s cadence: long -> WORKING, hung -> STALLED (2nd check only), retry ->
-- BLOCKED api_retry, usage -> BLOCKED usage_limit with resetsAt, crash -> stderr kept + no result, idle -> IDLE.
-- Mutations (each fails a row): the offset advancing past a half-written line (take: "split anywhere" row); hook lines
-- of other sessions folded ("sessions" row); a stream file that shrank not restarted ("replaced" row).

local fs = require("@lune/fs")

local FakeStream = require("./FakeStream")
local LaneLive = require("./LaneLive")
local LaneState = require("./LaneState")
local expect = require("./expect")

local T0 = 1_800_000_000
local SID = "11111111-2222-4333-8444-555555555555"

-- The stream text a tee has written by `t` seconds into the scenario.
local function written(steps: { FakeStream.Step }, t: number): string
	local parts = {}
	for _, s in steps do
		if s.at <= t then
			table.insert(parts, FakeStream.text(s.line) .. "\n")
		end
	end
	return table.concat(parts)
end

-- Plays a scenario: folds every `fold` s (the loop's LiveEvery), judges every 60 s (LaneState.CheckSeconds), and
-- returns the verdict states by check, the final live state and the verdicts.
local function play(kind: string, seconds: number, checks: number, extra: { [string]: any }?)
	local steps, endAt = FakeStream.script(kind, seconds, SID, T0)
	local st = LaneLive.new(
		"C",
		"20261208-060000",
		"logs/stream-C-x.jsonl",
		".cache/lane-events-C.jsonl",
		SID,
		T0,
		0
	)
	local mem = LaneState.newMemory()
	local states, verdicts = {}, {}
	local t = 0
	for c = 1, checks do
		while t < c * LaneState.CheckSeconds do
			t += 15
			local final = t >= endAt and kind ~= "hung" -- a hung call never ends on its own
			LaneLive.feedStream(st, written(steps, t), T0 + t, final)
		end
		local o: any =
			{ now = T0 + t, lane = "C", loopAlive = true, beat = { state = "run" }, live = st.live }
		if extra then
			for k, v in extra do
				o[k] = v
			end
		end
		local v
		v, mem = LaneState.judge(o :: LaneState.Obs, mem)
		states[c] = v.state
		verdicts[c] = v
	end
	return states, st, verdicts
end

return function(test)
	test(
		"take: complete lines only; a half-written line waits for the next fold; final takes the tail",
		function()
			local lines, off = LaneLive.take("a\nbb\ncc", 0, false)
			expect.equal(#lines, 2)
			expect.equal(lines[2], "bb")
			expect.equal(off, 5, "past 'a\\nbb\\n', not into 'cc'")
			local more, off2 = LaneLive.take("a\nbb\nccc\n", off, false)
			expect.equal(#more, 1)
			expect.equal(more[1], "ccc", "the half line is read whole next time")
			expect.equal(off2, 9)
			local tail, off3 = LaneLive.take("a\nbb\ncc", off, true)
			expect.equal(tail[1], "cc", "final: the unterminated tail")
			expect.equal(off3, 7)
			local none, same = LaneLive.take("a\n", 2, false)
			expect.equal(#none, 0)
			expect.equal(same, 2)
		end
	)

	test("the real 2-result recording split anywhere folds to the same live state as one read", function()
		local text = fs.readFile("tests/data/LaneStream-tworesult.jsonl")
		local whole = LaneLive.new("C", "i", "s", "e", SID, T0)
		LaneLive.feedStream(whole, text, T0 + 10, true)
		expect.equal(whole.live.results, 2)
		expect.equal(whole.live.turns, 3)
		expect.equal(whole.live.loopResult, "WORKED")
		expect.equal(whole.live.durationMs, 3908 + 1600)
		expect.near(whole.live.costUsd, 0.0082493, 1e-9, "the running total, not the sum")
		expect.equal(whole.live.sessionId, SID)
		expect.equal(whole.lines, 19)
		expect.equal(whole.jsonLines, 19)
		for _, chunk in { 1, 7, 97, 1000, 4096 } do
			local s = LaneLive.new("C", "i", "s", "e", SID, T0)
			local n = 0
			while n < #text do
				n = math.min(#text, n + chunk)
				LaneLive.feedStream(s, string.sub(text, 1, n), T0 + 10, false)
			end
			LaneLive.feedStream(s, text, T0 + 10, true)
			expect.equal(s.lines, 19, `chunk {chunk}: no line lost or split`)
			expect.equal(s.jsonLines, 19, `chunk {chunk}: every line still JSON`)
			expect.equal(s.live.results, 2, `chunk {chunk}`)
			expect.equal(s.live.loopResult, "WORKED", `chunk {chunk}`)
			expect.equal(#s.stderr, 0, `chunk {chunk}: no half line taken as stderr`)
		end
		-- CRLF + a BOM (Windows PowerShell writers) read the same
		local crlf = "\u{FEFF}" .. string.gsub(text, "\n", "\r\n")
		local w = LaneLive.new("C", "i", "s", "e", SID, T0)
		LaneLive.feedStream(w, crlf, T0, true)
		expect.equal(w.jsonLines, 19, "CRLF / BOM")
		expect.equal(w.live.loopResult, "WORKED")
	end)

	test("replaced: a stream / events file that shrank is read from the start", function()
		local s = LaneLive.new("C", "i", "s", "e", SID, T0)
		LaneLive.feedStream(s, '{"type":"system","subtype":"init","session_id":"x"}\n"junk"\n', T0, false)
		expect.equal(s.lines, 2)
		LaneLive.feedStream(s, "short\n", T0 + 1, false)
		expect.equal(s.lines, 3, "the new file's line was read")
		expect.equal(s.stderr[#s.stderr], "short")
		LaneLive.feedEvents(s, '{"ts":1,"event":"PreCompact","session_id":"' .. SID .. '"}\n', T0, false)
		expect.equal(s.hookLines, 1)
		expect.equal(s.eventsOffset > 0, true)
	end)

	test(
		"sessions: hook lines of another session skipped; ts kept but never past now; junk skipped",
		function()
			local s = LaneLive.new("C", "i", "s", "e", SID, T0, 0)
			local ev = table.concat({
				'{"ts":'
					.. (T0 - 5)
					.. ',"event":"PreToolUse","session_id":"'
					.. SID
					.. '","tool_name":"Bash","tool_use_id":"t1","input":"lune run tools/check_all"}',
				'{"ts":'
					.. (T0 - 4)
					.. ',"event":"PreToolUse","session_id":"other","tool_name":"Read","tool_use_id":"t9"}',
				"not json",
				'{"no_event":1}',
				'{"ts":' .. (T0 + 999) .. ',"event":"PreCompact","session_id":"' .. SID .. '"}',
			}, "\n") .. "\n"
			LaneLive.feedEvents(s, ev, T0, false)
			expect.equal(s.hookLines, 2, "mine only")
			expect.equal(s.live.tool and s.live.tool.name, "Bash", "the other session's Read is not our tool")
			expect.equal(s.live.compacting, true)
			expect.equal((s.live.lastEventAt :: number) <= T0, true, "a ts past now is clamped")
			-- an events file that already held lines when the iteration started: only the new bytes count
			local pre = '{"ts":1,"event":"SessionEnd","session_id":"' .. SID .. '","reason":"old"}\n'
			local s2 = LaneLive.new("C", "i", "s", "e", SID, T0, #pre)
			LaneLive.feedEvents(s2, pre, T0, false)
			expect.equal(s2.hookLines, 0, "lines before the start offset are the previous iteration's")
			expect.equal(s2.live.ended, false)
		end
	)

	test("encode / decode round trip; empty tables come back; broken / other schema = nil", function()
		local s = LaneLive.new("C", "20261208-060000", "logs/stream-C-x.jsonl", "e", SID, T0)
		local back = LaneLive.decode(LaneLive.encode(s))
		expect.truthy(back, "decodes")
		local b = back :: LaneLive.State
		expect.equal(b.lane, "C")
		expect.equal(b.iteration, "20261208-060000")
		expect.equal(type(b.stderr), "table")
		expect.equal(type(b.live.failures), "table")
		expect.equal(b.live.results, 0)
		LaneLive.feedStream(
			b,
			'{"type":"system","subtype":"init","session_id":"' .. SID .. '"}\n',
			T0 + 1,
			false
		)
		expect.equal(b.jsonLines, 1, "a decoded state folds on")
		expect.equal(LaneLive.decode("{broken"), nil)
		expect.equal(LaneLive.decode('{"schema":2,"lane":"C"}'), nil)
		expect.equal(LaneLive.decode(nil), nil)
		expect.equal(LaneLive.decode(""), nil)
	end)

	test(
		"dry-run scenarios through the live file and the judge: long / idle / retry / usage / crash",
		function()
			-- long: a 20-min check_all with a heartbeat every 30 s: WORKING, SLOW past its 15-min soft budget, never a stall
			-- suspicion, until it ends WORKED
			local long, ls, lv = play("long", 1200, 21)
			for c = 1, 19 do
				expect.equal(long[c], if c <= 15 then "WORKING" else "SLOW", `long check {c}`)
				expect.equal(lv[c].suspect, nil, `long check {c}: no suspicion`)
			end
			expect.equal(ls.live.loopResult, "WORKED")
			expect.equal(ls.live.results, 1)
			expect.equal(ls.live.tool, nil, "the tool ended")
			-- idle: the old -FakeClaude dry run
			local _, is = play("idle", 30, 2)
			expect.equal(is.live.loopResult, "IDLE")
			-- retry: api_retry attempts while the API is down -> BLOCKED api_retry, never STALLED; a reply clears it
			local retry, rs, rv = play("retry", 600, 12)
			for c = 1, 9 do
				expect.equal(retry[c], "BLOCKED", `retry check {c}`)
				expect.equal(rv[c].kind, "api_retry", `retry check {c}`)
			end
			expect.equal(rs.live.apiRetry, nil, "the reply cleared it")
			expect.equal(rs.live.loopResult, "WORKED")
			-- usage: a rejected rate limit -> BLOCKED usage_limit until resetsAt (start + 3 h), never paged
			local usage, us, uv = play("usage", 120, 4)
			expect.equal(usage[1], "BLOCKED")
			expect.equal(uv[1].kind, "usage_limit")
			expect.equal(uv[1].untilTime, T0 + 3 * 3600)
			expect.equal(uv[1].page, false)
			expect.equal(us.live.rateLimit and us.live.rateLimit.status, "rejected")
			expect.equal(us.live.loopResult, nil, "no marker in the error result")
			-- crash: no result; the two stderr lines are kept for the report
			local _, cs = play("crash", 60, 2)
			expect.equal(cs.live.results, 0)
			expect.equal(#cs.stderr, 2)
			expect.equal(cs.stderr[1], "Error: fake crash: socket hang up")
		end
	)

	test(
		"dry-run hung child (the 9-h tail -f | grep -m1 case): STALLED on the 2nd check over the limit only",
		function()
			local hung, hs, hv = play("hung", 3600, 40, { cpuShare = 0 })
			local first: number? = nil
			for c, s in hung do
				if s == "STALLED" then
					first = first or c
				end
			end
			expect.truthy(first, "goes STALLED")
			local f = first :: number
			expect.equal(hv[f - 1].suspect, "stall 1/2", "the check before was only a suspicion")
			expect.equal(hung[f - 1] ~= "STALLED", true)
			for c = f, #hung do
				expect.equal(hung[c], "STALLED", `stays STALLED at check {c}`)
			end
			expect.equal(hs.live.tool and hs.live.tool.name, "Bash")
			expect.truthy(
				string.find((hs.live.tool :: any).input or "", "tail -n +1 -f", 1, true),
				"the command line is in the status"
			)
			-- the same call with the child busy (CPU >= 1 %) inside its hard budget is not STALLED at the same check
			local busy = play("hung", 3600, f, { cpuShare = 0.5 })
			expect.equal(busy[f] ~= "STALLED", true, "CPU counts as progress inside the hard budget")
		end
	)
end
