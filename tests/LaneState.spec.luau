--!strict
-- T-240 part 1: Lane Status v1, the pure half (tests/LaneState). Rows: the stream-json parser on part 0's real
-- 90-s recording (tests/data/LaneStream-wait90.jsonl) and on the documented shapes (api_retry, rate_limit rejected,
-- compaction, results summed across turns, LOOP_RESULT), the hook-event parser, every state and the transitions between
-- them, ±1 check around each threshold, the 2-check confirmation, learned p95 budgets, staleness, the schema.
--
-- Mutations (each fails a row): STALLED on a single check (Confirm 2 → 1: "hung child" row); a wall-clock-only stall
-- (stall on elapsed > hard, ignoring ticks: "long sweep with ticks" row); a stale file read as its last value
-- (read() without the age test: "stale = UNKNOWN" row); DEAD on one check (dead row); `>=` → `>` on the no-progress limit
-- (±1 row); the CPU signal ignored (hung vs busy row); usage limit as BACKOFF / STALLED (usage-limit rows).

local fs = require("@lune/fs")
local serde = require("@lune/serde")

local LaneState = require("./LaneState")
local expect = require("./expect")

local T0 = 1_800_000_000
local MIN = 60

local function obs(live: LaneState.Live, now: number, extra: { [string]: any }?): LaneState.Obs
	local o: any = {
		now = now,
		lane = "C",
		loopAlive = true,
		beat = { state = "run" },
		live = live,
	}
	if extra then
		for k, v in extra do
			o[k] = v
		end
	end
	return o :: LaneState.Obs
end

local function tool(name: string, input: string, id: string): any
	return {
		type = "assistant",
		message = {
			role = "assistant",
			content = { { type = "tool_use", id = id, name = name, input = { command = input } } },
		},
		session_id = "s-1",
	}
end

local function toolResult(id: string, err: boolean?, text: string?): any
	return {
		type = "user",
		message = {
			role = "user",
			content = {
				{ type = "tool_result", tool_use_id = id, content = text or "ok", is_error = err == true },
			},
		},
	}
end

local function heartbeat(id: string, elapsed: number): any
	return {
		type = "tool_progress",
		tool_use_id = `{id}-heartbeat-0`,
		parent_tool_use_id = id,
		tool_name = "Bash",
		elapsed_time_seconds = elapsed,
		heartbeat = true,
	}
end

-- Runs `checks` judges from `mem`, one CheckSeconds apart, calling `at(i, now)` to change the world before each.
local function run(
	live: LaneState.Live,
	start: number,
	checks: number,
	extra: { [string]: any }?,
	at: ((number, number) -> ())?
): ({ string }, LaneState.Memory, LaneState.Verdict)
	local mem = LaneState.newMemory()
	local states = {}
	local last: LaneState.Verdict = nil :: any
	for i = 1, checks do
		local now = start + (i - 1) * LaneState.CheckSeconds
		if at then
			at(i, now)
		end
		local v
		v, mem = LaneState.judge(obs(live, now, extra), mem)
		table.insert(states, v.state)
		last = v
	end
	return states, mem, last
end

return function(test)
	test(
		"stream parser on part 0's real 90-s Bash recording: tool, heartbeats, result, session id",
		function()
			local live = LaneState.newLive()
			local lines = string.split(fs.readFile("tests/data/LaneStream-wait90.jsonl"), "\n")
			local now = T0
			local sawTool, sawBeats = false, 0
			for _, l in lines do
				if l ~= "" then
					local msg = serde.decode("json", l)
					if msg.type == "tool_progress" then
						now = T0 + msg.elapsed_time_seconds
					else
						now += 1
					end
					LaneState.applyStream(live, msg, now)
					if live.tool and live.tool.name == "Bash" then
						sawTool = true
						if msg.type == "tool_progress" then
							sawBeats += 1
							expect.equal(live.tool.progressAt, now, "heartbeat stamps the running tool")
							expect.equal(live.tool.elapsed, msg.elapsed_time_seconds)
							-- mid-tool: WORKING (a 90-s tool is far below every limit)
							local v = LaneState.judge(obs(live, now), LaneState.newMemory())
							expect.equal(v.state, "WORKING")
							assert(v.step)
							expect.equal(v.step.type, "tool")
						end
					end
				end
			end
			expect.equal(sawTool, true)
			expect.equal(sawBeats, 3, "3 heartbeats at 30 / 60 / 90 s")
			expect.equal(live.tool, nil, "tool_result ends the call")
			expect.equal(live.sessionId, "11111111-2222-4333-8444-555555555241")
			expect.equal(live.results, 1)
			expect.equal(live.turns, 2)
			expect.equal(live.durationMs, 94589)
			assert(live.result)
			expect.equal(live.result.terminalReason, "completed")
			expect.equal(live.result.subtype, "success")
			expect.equal(live.sessionState, "idle")
			expect.equal(live.ended, true, "idle after a result = the session ended")
			assert(live.rateLimit)
			expect.equal(live.rateLimit.status, "allowed")
			expect.equal(live.rateLimit.resetsAt, 1796695200)
		end
	)

	test(
		"stream parser: documented shapes (api_retry, rate limit rejected, compaction, results summed, LOOP_RESULT)",
		function()
			local live = LaneState.newLive()
			LaneState.applyStream(live, { type = "system", subtype = "init", session_id = "abc" }, T0)
			LaneState.applyStream(live, {
				type = "system",
				subtype = "api_retry",
				attempt = 3,
				max_retries = 10,
				error = "overloaded",
			}, T0 + 1)
			assert(live.apiRetry)
			expect.equal(live.apiRetry.attempt, 3)
			expect.equal(live.apiRetry.max, 10)
			local v = LaneState.judge(obs(live, T0 + 2), LaneState.newMemory())
			expect.equal(v.state, "BLOCKED")
			expect.equal(v.kind, "api_retry")
			expect.equal(v.reason, "api_retry 3/10 overloaded")
			LaneState.applyStream(live, tool("Bash", "git status", "t1"), T0 + 3)
			expect.equal(live.apiRetry, nil, "a model reply clears the retry")
			LaneState.applyStream(live, toolResult("t1"), T0 + 4)
			LaneState.applyStream(
				live,
				{ type = "system", subtype = "status", status = "compacting" },
				T0 + 5
			)
			expect.equal(live.compacting, true)
			LaneState.applyStream(
				live,
				{ type = "system", subtype = "compact_boundary", pre_tokens = 1 },
				T0 + 6
			)
			expect.equal(live.compacting, false)
			expect.equal(live.compactions, 1)
			-- two results (a background task's notification starts a second turn: part 0) are summed
			LaneState.applyStream(live, {
				type = "result",
				subtype = "success",
				num_turns = 40,
				duration_ms = 1000,
				result = "waiting",
			}, T0 + 7)
			LaneState.applyStream(live, {
				type = "result",
				subtype = "success",
				num_turns = 2,
				duration_ms = 500,
				total_cost_usd = 0.5,
				terminal_reason = "completed",
				result = "done.\nLOOP_RESULT: WORKED",
			}, T0 + 8)
			expect.equal(live.results, 2)
			expect.equal(live.turns, 42)
			expect.equal(live.durationMs, 1500)
			expect.equal(live.loopResult, "WORKED")
			expect.equal(
				LaneState.loopResultOf("x LOOP_RESULT: IDLE\nLOOP_RESULT: STOP"),
				"STOP",
				"the last one wins"
			)
			expect.equal(LaneState.loopResultOf("no marker"), nil)
			-- junk lines only refresh the clock
			LaneState.applyStream(live, "not a table" :: any, T0 + 9)
			LaneState.applyStream(live, { type = "mystery" }, T0 + 10)
			expect.equal(live.lastEventAt, T0 + 10)
			-- a subagent's tool_use (parent_tool_use_id set) is not the main call
			local fresh = LaneState.newLive()
			local sub = tool("Bash", "ls", "t9")
			sub.parent_tool_use_id = "task1"
			LaneState.applyStream(fresh, sub, T0)
			expect.equal(fresh.tool, nil)
		end
	)

	test(
		"hook events: Pre / Post / Failure / StopFailure rate_limit / PreCompact / SessionEnd; interrupts don't count",
		function()
			local live = LaneState.newLive()
			LaneState.applyHook(live, {
				event = "PreToolUse",
				tool_name = "Bash",
				tool_use_id = "h1",
				input = { command = "lune run tools/check_all\nx" },
			}, T0)
			assert(live.tool)
			expect.equal(live.tool.input, "lune run tools/check_all")
			expect.equal(LaneState.stepOf(live, nil).type, "check_all")
			LaneState.applyHook(live, { event = "PostToolUse", tool_use_id = "h1", duration_ms = 5 }, T0 + 5)
			expect.equal(live.tool, nil)
			for i = 1, 2 do
				LaneState.applyHook(live, {
					event = "PostToolUseFailure",
					tool_name = "Bash",
					input = { command = "x" },
					error = "boom",
					is_interrupt = true,
				}, T0 + 5 + i)
			end
			expect.equal(live.loopKey, nil, "interrupts are not failures")
			LaneState.applyHook(live, { event = "PreCompact" }, T0 + 9)
			expect.equal(live.compacting, true)
			LaneState.applyHook(live, { event = "StopFailure", error = "rate_limit" }, T0 + 10)
			assert(live.rateLimit)
			expect.equal(live.rateLimit.status, "rejected")
			expect.equal(live.lastError, "rate_limit")
			LaneState.applyHook(live, { event = "SessionEnd", reason = "other" }, T0 + 11)
			expect.equal(live.ended, true)
			LaneState.applyHook(live, { nope = 1 }, T0 + 12)
			expect.equal(live.lastEventAt, T0 + 11, "a junk hook line changes nothing")
			-- a late hook line (ts in the past) never moves the clock back
			LaneState.applyHook(live, { event = "Notification" }, T0)
			expect.equal(live.lastEventAt, T0 + 11)
		end
	)

	test("step kinds from the running tool; a declared step wins", function()
		local live = LaneState.newLive()
		LaneState.applyStream(live, tool("Bash", "lune run tools/check_all --full", "a"), T0)
		expect.equal(LaneState.stepOf(live, nil).type, "check_all_full")
		LaneState.applyStream(live, tool("Bash", "lune run tools/sim_sweep --host x", "b"), T0)
		expect.equal(LaneState.stepOf(live, nil).type, "sim_sweep")
		LaneState.applyStream(live, tool("mcp__Roblox_Studio__execute_luau", "print(1)", "c"), T0)
		expect.equal(LaneState.stepOf(live, nil).type, "studio")
		LaneState.applyStream(live, tool("Read", "x", "d"), T0)
		expect.equal(LaneState.stepOf(live, nil).type, "tool")
		LaneState.applyStream(live, toolResult("d"), T0 + 1)
		expect.equal(LaneState.stepOf(live, nil).type, "llm_turn")
		local declared: LaneState.Step =
			{ type = "sim_sweep", startedAt = T0 - 100, total = 60, progress = 3 }
		expect.equal(LaneState.stepOf(live, declared), declared)
	end)

	test("every state is reachable, reason never empty, and each document passes the schema", function()
		local reached: { [string]: boolean } = {}
		local function see(v: LaneState.Verdict, o: LaneState.Obs, mem: LaneState.Memory)
			reached[v.state] = true
			expect.equal(v.reason ~= "", true, `{v.state} has a reason`)
			local doc = LaneState.status(o, v, mem)
			local ok, bad = LaneState.validate(serde.decode("json", serde.encode("json", doc)))
			expect.equal(ok, true, `{v.state} doc: {table.concat(bad, ", ")}`)
		end
		local function one(o: LaneState.Obs, mem: LaneState.Memory?)
			local v, m = LaneState.judge(o, mem or LaneState.newMemory())
			see(v, o, m)
			return v, m
		end
		local live = LaneState.newLive()
		LaneState.applyStream(live, tool("Bash", "lune run tools/check_all", "w"), T0)
		one(obs(live, T0 + MIN))
		one(obs(live, T0 + 20 * MIN, { outputAt = T0 + 20 * MIN })) -- SLOW
		local m0 = LaneState.newMemory()
		m0.stallSeen = 1
		one(obs(live, T0 + 11 * MIN), m0) -- STALLED (2nd check)
		local rl = LaneState.newLive()
		LaneState.applyStream(
			rl,
			{ type = "rate_limit_event", rate_limit_info = { status = "rejected", resetsAt = T0 + 3600 } },
			T0
		)
		one(obs(rl, T0 + 1))
		one(obs(LaneState.newLive(), T0, { beat = { state = "sleep", untilTime = T0 + 600 } })) -- IDLE
		one(
			obs(
				LaneState.newLive(),
				T0,
				{ beat = { state = "sleep", untilTime = T0 + 600, failSig = "x", failRun = 1 } }
			)
		)
		one(obs(LaneState.newLive(), T0, { stop = true }))
		local md = LaneState.newMemory()
		md.deadSeen = 1
		one(obs(LaneState.newLive(), T0, { loopAlive = false }), md)
		local lp = LaneState.newLive()
		LaneState.applyStream(lp, tool("Bash", "x", "l"), T0)
		for i = 1, 3 do
			LaneState.applyStream(lp, tool("Bash", "lune run tests/run Foo", `l{i}`), T0 + i)
			LaneState.applyStream(lp, toolResult(`l{i}`, true, `failed at line {i}`), T0 + i)
		end
		one(obs(lp, T0 + 5))
		local pending = LaneState.newMemory()
		one(obs(LaneState.newLive(), T0, { loopAlive = false }), pending) -- dead 1/2: previous (none) = UNKNOWN
		expect.equal(LaneState.read({ state = "WORKING" }, T0 - 16 * MIN, T0), "HOST_DOWN")
		reached.HOST_DOWN = true
		for _, s in LaneState.STATES do
			expect.equal(reached[s], true, `state {s} reached`)
		end
	end)

	test(
		"±1 check around the no-progress limit (check_all 10 min, CPU idle): candidate at 10:00, STALLED one check later",
		function()
			local live = LaneState.newLive()
			LaneState.applyStream(live, tool("Bash", "lune run tools/check_all", "c"), T0)
			-- 9 min quiet → WORKING, no suspicion
			local v, m = LaneState.judge(obs(live, T0 + 9 * MIN, { cpuShare = 0 }), LaneState.newMemory())
			expect.equal(v.state, "WORKING")
			expect.equal(v.suspect, nil)
			expect.equal(m.stallSeen, 0)
			-- 10 min → candidate (1/2), still WORKING
			v, m = LaneState.judge(obs(live, T0 + 10 * MIN, { cpuShare = 0 }), m)
			expect.equal(v.state, "WORKING")
			expect.equal(v.suspect, "stall 1/2")
			-- 11 min → STALLED, paged
			v, m = LaneState.judge(obs(live, T0 + 11 * MIN, { cpuShare = 0 }), m)
			expect.equal(v.state, "STALLED")
			expect.equal(v.page, true)
			-- the next tick clears it at once
			live.tool.progressAt = T0 + 12 * MIN
			v, m = LaneState.judge(obs(live, T0 + 12 * MIN, { cpuShare = 0 }), m)
			expect.equal(v.state, "WORKING")
			expect.equal(m.stallSeen, 0)
			-- 9:59 is not a candidate (the `>=` edge)
			v = LaneState.judge(
				obs(live, T0 + 12 * MIN + 10 * MIN - 1, { cpuShare = 0 }),
				LaneState.newMemory()
			)
			expect.equal(v.suspect, nil)
		end
	)

	test(
		"a hung child with no CPU goes STALLED on the 2nd check only; a busy child (CPU ≥ 1 %) never does",
		function()
			local live = LaneState.newLive()
			LaneState.applyStream(live, tool("Bash", "lune run tools/check_all", "h"), T0)
			local states = run(live, T0 + 5 * MIN, 12, { cpuShare = 0.0 })
			-- checks at 5..16 min: candidate from 10 min (check 6), STALLED from check 7
			expect.equal(states[5], "WORKING")
			expect.equal(states[6], "WORKING", "1st check over the limit is only a suspicion")
			expect.equal(states[7], "STALLED", "2nd consecutive check confirms")
			expect.equal(states[12], "STALLED")
			local busy = run(live, T0 + 5 * MIN, 12, { cpuShare = 0.5 })
			for i, s in busy do
				expect.equal(s ~= "STALLED", true, `busy check {i}: {s}`) -- WORKING, then SLOW past the 15-min soft budget
			end
			expect.equal(busy[6], "WORKING")
			-- CPU just under 1 % does not count
			local low = run(live, T0 + 5 * MIN, 12, { cpuShare = 0.009 })
			expect.equal(low[7], "STALLED")
		end
	)

	test(
		"one quiet check then a sign of life resets the confirmation (no stall from two separate gaps)",
		function()
			local live = LaneState.newLive()
			LaneState.applyStream(live, tool("Bash", "lune run tools/check_all", "g"), T0)
			local states = run(live, T0 + 10 * MIN, 4, { cpuShare = 0 }, function(i, now)
				if i == 2 then
					live.tool.progressAt = now -- life between the two quiet checks
				end
			end)
			expect.equal(states[1], "WORKING")
			expect.equal(states[2], "WORKING")
			expect.equal(states[3], "WORKING", "only 1 quiet check since the tick")
		end
	)

	test(
		"a long sweep with ticks stays WORKING / SLOW past every starting limit; no ticks past the hard budget = STALLED",
		function()
			local live = LaneState.newLive()
			LaneState.applyStream(live, tool("Bash", "lune run tools/sim_sweep --host", "s"), T0)
			local step: LaneState.Step =
				{ type = "sim_sweep", startedAt = T0, total = 240, progress = 0, progressAt = T0 }
			-- 4 h sweep, a tick every 60 s (1 case per min), no stream events (one long tool call), CPU 0 on this side (VM)
			local states = run(live, T0 + MIN, 240, { step = step, cpuShare = 0 }, function(i, now)
				step.progress = i
				step.progressAt = now
			end)
			for i, s in states do
				expect.equal(s == "WORKING" or s == "SLOW", true, `tick {i}: {s}`)
			end
			-- ETA from ticks: soft = 1.5 × ETA, so an on-pace sweep is never SLOW
			expect.equal(states[240], "WORKING")
			-- the same sweep with ticks that stop at case 100: STALLED 2 checks after the 15-min limit
			local live2 = LaneState.newLive()
			LaneState.applyStream(live2, tool("Bash", "lune run tools/sim_sweep --host", "s2"), T0)
			local step2: LaneState.Step =
				{ type = "sim_sweep", startedAt = T0, total = 240, progress = 0, progressAt = T0 }
			local s2 = run(live2, T0 + MIN, 140, { step = step2, cpuShare = 0 }, function(i, now)
				if i <= 100 then
					step2.progress = i
					step2.progressAt = now
				end
			end)
			expect.equal(s2[115], "WORKING", "15 min quiet: candidate only")
			expect.equal(s2[116], "STALLED")
		end
	)

	test(
		"past the hard budget, CPU alone is not progress; within it, CPU keeps a quiet step alive",
		function()
			local live = LaneState.newLive()
			LaneState.applyStream(live, tool("Bash", "lune run tools/check_all", "x"), T0)
			-- 39 min, busy CPU, no output: WORKING/SLOW (CPU counts)
			local v = LaneState.judge(obs(live, T0 + 39 * MIN, { cpuShare = 0.9 }), LaneState.newMemory())
			expect.equal(v.state, "SLOW")
			-- 41 min (> hard 40), busy CPU, no tick / event for 41 min → candidate, STALLED next check
			local v1, m1 =
				LaneState.judge(obs(live, T0 + 41 * MIN, { cpuShare = 0.9 }), LaneState.newMemory())
			expect.equal(v1.suspect, "stall 1/2")
			local v2 = LaneState.judge(obs(live, T0 + 42 * MIN, { cpuShare = 0.9 }), m1)
			expect.equal(v2.state, "STALLED")
			-- past the hard budget with a heartbeat 2 min ago: SLOW, not stalled
			live.tool.progressAt = T0 + 50 * MIN
			local v3 = LaneState.judge(obs(live, T0 + 52 * MIN, { cpuShare = 0.9 }), LaneState.newMemory())
			expect.equal(v3.state, "SLOW")
		end
	)

	test(
		"llm_turn: 20 min with no event / transcript growth = candidate; transcript growth keeps it alive; 60 min without a tool",
		function()
			local live = LaneState.newLive()
			LaneState.applyStream(live, { type = "system", subtype = "init" }, T0)
			local v = LaneState.judge(obs(live, T0 + 19 * MIN), LaneState.newMemory())
			expect.equal(v.state, "WORKING")
			assert(v.step)
			expect.equal(v.step.type, "llm_turn")
			local v1, m1 = LaneState.judge(obs(live, T0 + 20 * MIN), LaneState.newMemory())
			expect.equal(v1.suspect, "stall 1/2")
			expect.equal((LaneState.judge(obs(live, T0 + 21 * MIN), m1)).state, "STALLED")
			expect.equal(
				(LaneState.judge(obs(live, T0 + 21 * MIN, { transcriptAt = T0 + 20 * MIN }), m1)).state,
				"WORKING",
				"transcript growth is progress"
			)
			-- events keep arriving (thinking tokens) but no tool call for 60 min
			local talk = LaneState.newLive()
			LaneState.applyStream(talk, tool("Read", "x", "r"), T0)
			LaneState.applyStream(talk, toolResult("r"), T0 + 1)
			talk.lastEventAt = T0 + 59 * MIN
			local _, m = LaneState.judge(obs(talk, T0 + 59 * MIN), LaneState.newMemory())
			expect.equal(m.stallSeen, 0)
			talk.lastEventAt = T0 + 60 * MIN
			local w, mm = LaneState.judge(obs(talk, T0 + 60 * MIN), LaneState.newMemory())
			expect.equal(w.suspect, "stall 1/2")
			talk.lastEventAt = T0 + 61 * MIN
			local w2 = LaneState.judge(obs(talk, T0 + 61 * MIN), mm)
			expect.equal(w2.state, "STALLED")
			expect.equal(string.find(w2.reason, "no tool call", 1, true) ~= nil, true)
		end
	)

	test(
		"usage limit: BLOCKED(usage_limit) until resetsAt, inside a run and between runs; never STALLED, never paged",
		function()
			local live = LaneState.newLive()
			LaneState.applyStream(live, tool("Bash", "lune run tools/check_all", "u"), T0)
			LaneState.applyStream(live, {
				type = "rate_limit_event",
				rate_limit_info = {
					status = "rejected",
					resetsAt = T0 + 5 * 3600,
					rateLimitType = "five_hour",
				},
			}, T0 + 1)
			local states, _, last = run(live, T0 + MIN, 60, { cpuShare = 0 })
			for i, s in states do
				expect.equal(s, "BLOCKED", `check {i}`)
			end
			expect.equal(last.kind, "usage_limit")
			expect.equal(last.untilTime, T0 + 5 * 3600)
			expect.equal(last.page, false)
			-- between iterations (the loop's backoff wait, failRun 1): still BLOCKED, not BACKOFF
			local v = LaneState.judge(
				obs(live, T0 + 2 * 3600, {
					beat = {
						state = "sleep",
						untilTime = T0 + 2 * 3600 + 900,
						failSig = "usage limit",
						failRun = 1,
					},
				}),
				LaneState.newMemory()
			)
			expect.equal(v.state, "BLOCKED")
			expect.equal(v.kind, "usage_limit")
			-- past resetsAt it no longer holds
			local after = LaneState.judge(
				obs(live, T0 + 5 * 3600 + 1, { beat = { state = "sleep", failSig = "x", failRun = 1 } }),
				LaneState.newMemory()
			)
			expect.equal(after.state, "BACKOFF")
			-- the hook's StopFailure rate_limit with no reset time holds too
			local h = LaneState.newLive()
			LaneState.applyHook(h, { event = "StopFailure", error = "rate_limit" }, T0)
			expect.equal((LaneState.judge(obs(h, T0 + 3600), LaneState.newMemory())).kind, "usage_limit")
		end
	)

	test(
		"declared blocks: ci_wait / human / lock never stall; human > 30 min pages; over 2 × expected is noted",
		function()
			local live = LaneState.newLive()
			local step: LaneState.Step = {
				type = "ci_wait",
				startedAt = T0,
				expected = 20 * MIN,
				blocked = "ci_wait",
				ref = "run 123",
			}
			local v = LaneState.judge(
				obs(live, T0 + 5 * 3600, { step = step, cpuShare = 0 }),
				LaneState.newMemory()
			)
			expect.equal(v.state, "BLOCKED")
			expect.equal(v.kind, "ci_wait")
			expect.equal(v.reason, "ci_wait run 123 (over 2 × expected)")
			expect.equal(v.page, false)
			local hs: LaneState.Step = { type = "human", startedAt = T0, blocked = "human", ref = "Q-183" }
			expect.equal(
				(LaneState.judge(obs(live, T0 + 30 * MIN, { step = hs }), LaneState.newMemory())).page,
				false
			)
			expect.equal(
				(LaneState.judge(obs(live, T0 + 31 * MIN, { step = hs }), LaneState.newMemory())).page,
				true
			)
		end
	)

	test(
		"LOOPING: the same failing call 3 × in an iteration (digits normalised), or the same check_all signature 3 iterations",
		function()
			local live = LaneState.newLive()
			for i = 1, 2 do
				LaneState.applyStream(live, tool("Bash", "lune run tests/run Foo", `f{i}`), T0 + i)
				LaneState.applyStream(
					live,
					toolResult(`f{i}`, true, `Foo.spec:{10 + i}: expected 1, got {i}`),
					T0 + i
				)
			end
			expect.equal(
				(LaneState.judge(obs(live, T0 + 5), LaneState.newMemory())).state,
				"WORKING",
				"2 × is not a loop"
			)
			LaneState.applyStream(live, tool("Bash", "lune run tests/run Foo", "f3"), T0 + 3)
			LaneState.applyStream(live, toolResult("f3", true, "Foo.spec:13: expected 1, got 3"), T0 + 3)
			expect.equal((LaneState.judge(obs(live, T0 + 5), LaneState.newMemory())).state, "LOOPING")
			-- different errors don't add up
			local mixed = LaneState.newLive()
			for i, e in { "boom", "bang", "boom" } do
				LaneState.applyStream(mixed, tool("Bash", "x", `m{i}`), T0)
				LaneState.applyStream(mixed, toolResult(`m{i}`, true, e), T0)
			end
			expect.equal((LaneState.judge(obs(mixed, T0 + 5), LaneState.newMemory())).state, "WORKING")
			local sigs = { "a", "selene: unused x", "selene: unused x" }
			expect.equal(
				(LaneState.judge(
					obs(LaneState.newLive(), T0, { recentCheckSigs = sigs }),
					LaneState.newMemory()
				)).state,
				"WORKING"
			)
			table.insert(sigs, "selene: unused x")
			expect.equal(
				(LaneState.judge(
					obs(LaneState.newLive(), T0, { recentCheckSigs = sigs }),
					LaneState.newMemory()
				)).state,
				"LOOPING"
			)
		end
	)

	test(
		"DEAD only on the 2nd check with the loop gone; STOPPED for clean exits; Ctrl+C / unknown exit pages",
		function()
			local states, _, last = run(LaneState.newLive(), T0, 3, { loopAlive = false, exitCode = -1 })
			expect.equal(states[1], "UNKNOWN", "1st check: suspicion only")
			expect.equal(states[2], "DEAD")
			expect.equal(last.reason, "loop process gone (exit -1)")
			expect.equal(last.page, true)
			-- a WORKING lane keeps WORKING on the first gone check
			local mem = LaneState.newMemory()
			mem.state = "WORKING"
			local v, m = LaneState.judge(obs(LaneState.newLive(), T0, { loopAlive = false }), mem)
			expect.equal(v.state, "WORKING")
			expect.equal(v.suspect, "dead 1/2")
			-- back alive on the 2nd check: no DEAD
			local live = LaneState.newLive()
			live.lastEventAt = T0
			local v2 = LaneState.judge(obs(live, T0 + MIN), m)
			expect.equal(v2.state, "WORKING")
			-- clean exits
			local stop = LaneState.newLive()
			stop.loopResult = "STOP"
			local s = LaneState.judge(
				obs(stop, T0, { loopAlive = false, beat = { state = "exit" } }),
				LaneState.newMemory()
			)
			expect.equal(s.state, "STOPPED")
			expect.equal(s.reason, "LOOP_RESULT STOP")
			expect.equal(s.page, false)
			local c = LaneState.judge(
				obs(stop, T0, { loopAlive = false, beat = { state = "exit", exitReason = "ctrl_c" } }),
				LaneState.newMemory()
			)
			expect.equal(c.state, "STOPPED")
			expect.equal(c.page, true)
			expect.equal(
				(LaneState.judge(obs(stop, T0, { movedTo = "LAPTOP" }), LaneState.newMemory())).reason,
				"lane moved to LAPTOP"
			)
			-- `exit` written but the process still alive: not stopped yet
			local live2 = LaneState.newLive()
			live2.lastEventAt = T0
			expect.equal(
				(LaneState.judge(obs(live2, T0 + 1, { beat = { state = "exit" } }), LaneState.newMemory())).state,
				"WORKING"
			)
		end
	)

	test("IDLE and BACKOFF between iterations; a missed wake pages; 5 × the same failure pages", function()
		local idle = LaneState.newLive()
		idle.loopResult = "IDLE"
		local beat = { state = "sleep", untilTime = T0 + 10 * MIN }
		local v, m = LaneState.judge(obs(idle, T0, { beat = beat }), LaneState.newMemory())
		expect.equal(v.state, "IDLE")
		expect.equal(v.reason, "empty queue")
		expect.equal(v.untilTime, T0 + 10 * MIN)
		expect.equal(v.page, false)
		-- the wait was 10 min: still asleep 20 min after `until` is fine, 20 min + 1 s is a missed wake
		local ok = LaneState.judge(obs(idle, T0 + 30 * MIN, { beat = beat }), m)
		expect.equal(ok.page, false)
		local late = LaneState.judge(obs(idle, T0 + 30 * MIN + 1, { beat = beat }), m)
		expect.equal(late.page, true)
		local b4 = LaneState.judge(
			obs(
				LaneState.newLive(),
				T0,
				{ beat = { state = "sleep", failSig = "error: login", failRun = 4 } }
			),
			LaneState.newMemory()
		)
		expect.equal(b4.state, "BACKOFF")
		expect.equal(b4.reason, "error: login ×4")
		expect.equal(b4.page, false)
		local b5 = LaneState.judge(
			obs(
				LaneState.newLive(),
				T0,
				{ beat = { state = "sleep", failSig = "error: login", failRun = 5 } }
			),
			LaneState.newMemory()
		)
		expect.equal(b5.page, true)
	end)

	test(
		"budgets: starting limits, learned p95 after 5 samples (1.5 × / 3 ×), sweep ETA, declared expected as a floor",
		function()
			local st: LaneState.Step = { type = "check_all", startedAt = T0 }
			local b = LaneState.budget(st, nil)
			expect.equal(b.soft, 15 * MIN)
			expect.equal(b.hard, 40 * MIN)
			local h: LaneState.History = {}
			for _, s in { 100, 200, 300, 400 } do
				LaneState.learn(h, "check_all", s)
			end
			expect.equal(LaneState.budget(st, h).soft, 15 * MIN, "4 samples: starting limits")
			LaneState.learn(h, "check_all", 600)
			local learned = LaneState.budget(st, h)
			expect.equal(learned.soft, 900)
			expect.equal(learned.hard, 1800)
			expect.equal(learned.noProgress, 10 * MIN, "the no-progress limit is not learned")
			expect.equal(LaneState.p95({ 5, 1, 4, 2, 3 }), 5)
			expect.equal(LaneState.p95({}), nil)
			expect.equal(LaneState.p50({ 5, 1, 4, 2, 3 }), 3)
			for i = 1, 60 do
				LaneState.learn(h, "check_all", i)
			end
			expect.equal(#h.check_all, LaneState.LearnKeep)
			expect.equal(h.check_all[1], 11, "oldest dropped")
			-- learned budget moves the SLOW line: 16 min elapsed with p95 = 600 s → soft 900 → SLOW
			local live = LaneState.newLive()
			LaneState.applyStream(live, tool("Bash", "lune run tools/check_all", "b"), T0)
			local hh: LaneState.History = { check_all = { 600, 600, 600, 600, 600 } }
			expect.equal(
				(LaneState.judge(
					obs(live, T0 + 16 * MIN, { history = hh, outputAt = T0 + 16 * MIN }),
					LaneState.newMemory()
				)).state,
				"SLOW"
			)
			expect.equal(
				(LaneState.judge(
					obs(live, T0 + 14 * MIN, { history = hh, outputAt = T0 + 14 * MIN }),
					LaneState.newMemory()
				)).state,
				"WORKING"
			)
			-- sweep ETA: 10 of 100 cases in 10 min → ETA 100 min → soft 150, hard 300 min
			local sw: LaneState.Step =
				{ type = "sim_sweep", startedAt = T0, total = 100, progress = 10, progressAt = T0 + 10 * MIN }
			expect.equal(LaneState.eta(sw, T0 + 10 * MIN), T0 + 100 * MIN)
			local sb = LaneState.budget(sw, nil)
			expect.equal(sb.soft, 150 * MIN)
			expect.equal(sb.hard, 300 * MIN)
			expect.equal(LaneState.eta({ type = "x", startedAt = T0 }, T0), nil)
			-- declared expected 60 min on a check_all → soft ≥ 90, hard ≥ 180 min
			local de = LaneState.budget({ type = "check_all", startedAt = T0, expected = 60 * MIN }, nil)
			expect.equal(de.soft, 90 * MIN)
			expect.equal(de.hard, 180 * MIN)
			expect.equal(LaneState.budget({ type = "ci_wait", startedAt = T0 }, nil).blocking, true)
		end
	)

	test(
		"staleness: a stale status is UNKNOWN (never its last value); a stale host file is HOST_DOWN; schema problems = UNKNOWN",
		function()
			local live = LaneState.newLive()
			LaneState.applyStream(live, tool("Bash", "lune run tools/check_all", "z"), T0)
			local o = obs(
				live,
				T0 + MIN,
				{ unpushed = 2, lastLocalCommitAt = T0 - 100, claim = "T-240 part 1", iterationId = "C-77" }
			)
			local v, mem = LaneState.judge(o, LaneState.newMemory())
			local doc = LaneState.status(o, v, mem)
			expect.equal(doc.seq, 1)
			expect.equal(doc.unpushed_commits, 2)
			expect.equal(doc.claim, "T-240 part 1")
			expect.equal(doc.iteration.id, "C-77")
			assert(doc.step and doc.tool)
			expect.equal(doc.step.type, "check_all")
			expect.equal(doc.tool.input, "lune run tools/check_all")
			local limit = 2 * LaneState.RepublishSeconds + LaneState.StaleGrace
			local s1 = LaneState.read(doc, doc.published_at + limit, doc.published_at + limit, nil)
			expect.equal(s1, "WORKING", "at the limit: still its value")
			local s2, why =
				LaneState.read(doc, doc.published_at + limit + 1 - 60, doc.published_at + limit + 1, nil)
			expect.equal(s2, "UNKNOWN", "one second past: UNKNOWN")
			expect.equal(string.find(why, "last said WORKING", 1, true) ~= nil, true)
			expect.equal(
				(LaneState.read(doc, T0 + MIN - LaneState.HostStale, T0 + MIN)),
				"WORKING",
				"host exactly 15 min"
			)
			expect.equal((LaneState.read(doc, T0 + MIN - LaneState.HostStale - 1, T0 + MIN)), "HOST_DOWN")
			expect.equal((LaneState.read(doc, nil, T0)), "HOST_DOWN")
			expect.equal((LaneState.read({ state = "WORKING" }, T0, T0)), "UNKNOWN")
			local bad = table.clone(doc) :: any
			bad.reason = ""
			local ok, problems = LaneState.validate(bad)
			expect.equal(ok, false)
			expect.equal(problems[1], "reason (never empty)")
			bad.reason = "x"
			bad.state = "BLOCKED"
			expect.equal((LaneState.validate(bad)), false, "BLOCKED without kind")
			expect.equal((LaneState.validate("x")), false)
			-- seq is monotonic per publish; since is when the state began
			local v2, mem2 = LaneState.judge(obs(live, T0 + 2 * MIN), mem)
			local doc2 = LaneState.status(obs(live, T0 + 2 * MIN), v2, mem2)
			expect.equal(doc2.seq, 2)
			expect.equal(doc2.since, T0 + MIN)
		end
	)

	test("publish on a transition, else every 10 min while running; the one-line view", function()
		local live = LaneState.newLive()
		LaneState.applyStream(live, tool("Bash", "lune run tools/check_all", "p"), T0)
		local step: LaneState.Step =
			{ type = "check_all", startedAt = T0, total = 340, progress = 212, progressAt = T0 + 6 * MIN }
		local o = obs(live, T0 + 6 * MIN, { step = step, unpushed = 1 })
		local v, mem = LaneState.judge(o, LaneState.newMemory())
		expect.equal(LaneState.shouldPublish(v, mem, o.now), true, "first publish")
		local doc = LaneState.status(o, v, mem)
		expect.equal(LaneState.shouldPublish(v, mem, o.now + 10 * MIN - 1), false)
		expect.equal(LaneState.shouldPublish(v, mem, o.now + 10 * MIN), true)
		local idle: LaneState.Verdict = { state = "IDLE", reason = "x", page = false }
		expect.equal(LaneState.shouldPublish(idle, mem, o.now + 1), true, "transition")
		mem.publishedState = "IDLE"
		expect.equal(LaneState.shouldPublish(idle, mem, o.now + 60 * MIN), false, "IDLE is not republished")
		local hist: LaneState.History = { check_all = { 540, 540, 540 } }
		expect.equal(
			LaneState.line(doc, T0 + 6 * MIN, hist),
			"C WORKING · check_all 212/340 · 6m (p50 9m) · tool Bash 6m · 1 unpushed"
		)
	end)
end
