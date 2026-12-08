--!strict
-- T-240 part 1: Lane Status v1, the pure half (research docs/research/library/CODER_OBSERVABILITY.md §6).
--
-- What each coder lane is doing right now, and why it stopped, decided from facts the PC already has:
--   * the stream-json lines of the running `claude -p --output-format stream-json --verbose` (part 2's wrapper tees them;
--     applyStream folds each decoded line into a Live record, stamped with the wrapper's receipt time),
--   * the fast hook's one-line events (`.cache/lane-events-<lane>.jsonl`, applyHook folds them into the same Live record),
--   * the declared step (`lune run tools/lane step …`, part 4) and the loop's heartbeat / child CPU / output / git facts
--     the watchdog reads (part 3).
-- judge(obs, mem) is the state machine of §6.2, with the step budgets of §6.3 (learned p95 after LearnMin samples) and the
-- two-consecutive-check confirmation for STALLED and DEAD. status() builds the published JSON (schema below), read()
-- turns a published file back into a state for a reader: a stale file is UNKNOWN, never its last value; a stale host file
-- is HOST_DOWN. No I/O here: every clock is injected (unix seconds), every JSON line arrives decoded.
--
-- States: WORKING · SLOW · STALLED · LOOPING · BLOCKED(kind) · IDLE · BACKOFF · STOPPED · DEAD · UNKNOWN · HOST_DOWN.

local LaneState = {}

LaneState.Schema = 1
LaneState.CheckSeconds = 60 -- the watchdog judges every lane every 60 s
LaneState.Confirm = 2 -- STALLED / DEAD only on the 2nd consecutive check that sees it
LaneState.StaleGrace = 5 * 60 -- a status file older than 2 × its interval + 5 min is UNKNOWN
LaneState.HostStale = 15 * 60 -- a host file older than this is HOST_DOWN
LaneState.RepublishSeconds = 10 * 60 -- with no transition, republish every 10 min while running
LaneState.LearnMin = 5 -- samples per step type before the learned p95 replaces the starting limits
LaneState.LearnKeep = 50 -- samples kept per step type
LaneState.CpuBusy = 0.01 -- child-tree CPU share over a check that counts as progress (1 %)
LaneState.LoopRepeat = 3 -- the same failing call 3 × in a step, or the same check_all signature in 3 iterations
LaneState.InputMax = 120 -- short input kept per tool call

LaneState.STATES = {
	"WORKING",
	"SLOW",
	"STALLED",
	"LOOPING",
	"BLOCKED",
	"IDLE",
	"BACKOFF",
	"STOPPED",
	"DEAD",
	"UNKNOWN",
	"HOST_DOWN",
}

export type Budget = {
	noProgress: number?, -- seconds with every progress signal stale → stall candidate (nil: never stalls)
	soft: number?, -- elapsed beyond → SLOW (progress still arriving)
	hard: number?, -- elapsed beyond, with no work progress for noProgress → stall candidate
	blocking: boolean?, -- ci_wait / human / lock / usage_limit: BLOCKED with its own until-time, never STALLED
}

-- §6.3 starting limits (seconds). sim_sweep's soft / hard come from the ETA when ticks give one.
LaneState.STEPS = {
	llm_turn = { noProgress = 20 * 60, hard = 60 * 60 },
	check_all = { noProgress = 10 * 60, soft = 15 * 60, hard = 40 * 60 },
	check_all_full = { noProgress = 10 * 60, soft = 45 * 60, hard = 90 * 60 },
	sim_sweep = { noProgress = 15 * 60, soft = 90 * 60, hard = 180 * 60 },
	studio = { noProgress = 5 * 60, soft = 15 * 60, hard = 30 * 60 },
	tool = { noProgress = 20 * 60, soft = 30 * 60, hard = 60 * 60 }, -- any other tool call
	ci_wait = { blocking = true },
	human = { blocking = true },
	lock = { blocking = true },
	usage_limit = { blocking = true },
} :: { [string]: Budget }

--------------------------------------------------------------------------------------------------------------------
-- Live: what the stream + hook events say about the running claude session.

export type Tool = {
	id: string?,
	name: string,
	input: string?, -- short: the Bash command's first line, an MCP tool's name, a file path
	startedAt: number,
	progressAt: number?, -- the last tool_progress heartbeat for it
	elapsed: number?, -- the heartbeat's elapsed_time_seconds
}

export type Live = {
	sessionId: string?,
	startedAt: number?, -- system/init or the first event
	lastEventAt: number?, -- any stream line or hook event
	sessionState: string?, -- running | idle | requires_action
	tool: Tool?, -- the main-conversation tool call running now
	lastToolAt: number?, -- the last tool call started (llm_turn's hard budget)
	apiRetry: { attempt: number, max: number?, error: string?, at: number }?,
	rateLimit: { status: string, resetsAt: number?, at: number }?,
	compacting: boolean,
	compactions: number,
	failures: { [string]: number }, -- failing call key (tool | normalised input | error) → count in this iteration
	loopKey: string?, -- the first key that reached LoopRepeat
	lastError: string?,
	results: number, -- result lines seen (a background notification starts a new turn: part 0)
	turns: number, -- num_turns summed over every result
	durationMs: number, -- duration_ms summed over every result
	costUsd: number, -- the last result's total_cost_usd (claude keeps a running total)
	result: {
		subtype: string?,
		isError: boolean,
		terminalReason: string?,
		stopReason: string?,
		permissionDenials: number,
	}?,
	loopResult: string?, -- WORKED | IDLE | STOP from the last result text
	ended: boolean, -- SessionEnd hook or the final session_state idle after a result
}

function LaneState.newLive(): Live
	return {
		compacting = false,
		compactions = 0,
		failures = {},
		results = 0,
		turns = 0,
		durationMs = 0,
		costUsd = 0,
		ended = false,
	}
end

local function oneLine(s: string): string
	local first = string.match(s, "^[^\r\n]*") or ""
	first = string.gsub(first, "%s+", " ")
	if #first > LaneState.InputMax then
		first = string.sub(first, 1, LaneState.InputMax)
	end
	return first
end

-- The short input shown for a tool call: Bash → the command's first line; file tools → the path; else nil.
function LaneState.shortInput(name: string?, input: any): string?
	if type(input) == "string" then
		return oneLine(input)
	end
	if type(input) ~= "table" then
		return nil
	end
	local v = input.command or input.file_path or input.path or input.pattern or input.description
	if type(v) == "string" then
		return oneLine(v)
	end
	return nil
end

-- Digits → '#', whitespace folded, lower case: the same failing call / check signature compares equal across runs.
function LaneState.normalise(s: string?): string
	local t = string.lower(s or "")
	t = string.gsub(t, "%d+", "#")
	t = string.gsub(t, "%s+", " ")
	return oneLine(t)
end

function LaneState.loopResultOf(text: string?): string?
	if type(text) ~= "string" then
		return nil
	end
	local last: string? = nil
	for word in string.gmatch(text, "LOOP_RESULT:%s*(%u+)") do
		last = word
	end
	return last
end

local function startTool(live: Live, id: string?, name: string, input: string?, now: number)
	live.tool = { id = id, name = name, input = input, startedAt = now }
	live.lastToolAt = now
end

local function failCall(live: Live, name: string?, input: string?, err: string?)
	live.lastError = if err then oneLine(err) else live.lastError
	local key = `{name or "?"}|{LaneState.normalise(input)}|{LaneState.normalise(err)}`
	local n = (live.failures[key] or 0) + 1
	live.failures[key] = n
	if n >= LaneState.LoopRepeat and live.loopKey == nil then
		live.loopKey = key
	end
end

local function endTool(live: Live, id: string?)
	local t = live.tool
	if t and (id == nil or t.id == nil or t.id == id) then
		live.tool = nil
	end
end

local function contentText(c: any): string?
	if type(c) == "string" then
		return c
	end
	if type(c) == "table" then
		local parts = {}
		for _, b in c do
			if type(b) == "table" and type(b.text) == "string" then
				table.insert(parts, b.text)
			end
		end
		return table.concat(parts, "\n")
	end
	return nil
end

-- Folds one decoded stream-json line (received at `now`) into `live`. Unknown lines only refresh lastEventAt.
function LaneState.applyStream(live: Live, msg: any, now: number)
	if type(msg) ~= "table" then
		return
	end
	live.lastEventAt = now
	live.startedAt = live.startedAt or now
	if type(msg.session_id) == "string" then
		live.sessionId = msg.session_id
	end
	local kind, sub = msg.type, msg.subtype
	if kind == "system" then
		if sub == "session_state_changed" then
			live.sessionState = msg.state
			if msg.state == "idle" and live.result ~= nil then
				live.ended = true
			elseif msg.state == "running" then
				live.ended = false
			end
		elseif sub == "api_retry" then
			live.apiRetry = {
				attempt = tonumber(msg.attempt) or 1,
				max = tonumber(msg.max_retries),
				error = if type(msg.error) == "string" then msg.error else msg.error_status,
				at = now,
			}
		elseif sub == "status" then
			live.compacting = msg.status == "compacting"
		elseif sub == "compact_boundary" then
			live.compacting = false
			live.compactions += 1
		end
	elseif kind == "rate_limit_event" then
		local info = msg.rate_limit_info
		if type(info) == "table" and type(info.status) == "string" then
			live.rateLimit = { status = info.status, resetsAt = tonumber(info.resetsAt), at = now }
		end
	elseif kind == "assistant" then
		live.apiRetry = nil -- a model reply = the request went through
		local m = msg.message
		if msg.parent_tool_use_id == nil and type(m) == "table" and type(m.content) == "table" then
			for _, b in m.content do
				if type(b) == "table" and b.type == "tool_use" and type(b.name) == "string" then
					startTool(live, b.id, b.name, LaneState.shortInput(b.name, b.input), now)
				end
			end
		end
	elseif kind == "user" then
		local m = msg.message
		if msg.parent_tool_use_id == nil and type(m) == "table" and type(m.content) == "table" then
			for _, b in m.content do
				if type(b) == "table" and b.type == "tool_result" then
					local t = live.tool
					if
						b.is_error == true
						or (
							type(b.content) == "string"
							and string.find(b.content, "<tool_use_error>", 1, true)
						)
					then
						failCall(
							live,
							if t then t.name else nil,
							if t then t.input else nil,
							contentText(b.content)
						)
					end
					endTool(live, b.tool_use_id)
				end
			end
		end
	elseif kind == "tool_progress" then
		local t = live.tool
		local parent = msg.parent_tool_use_id or msg.tool_use_id
		if t and (t.id == nil or t.id == parent) then
			t.progressAt = now
			t.elapsed = tonumber(msg.elapsed_time_seconds)
		end
	elseif kind == "result" then
		live.results += 1
		live.turns += tonumber(msg.num_turns) or 0
		live.durationMs += tonumber(msg.duration_ms) or 0
		-- total_cost_usd is the session's running total (a 2-result recording: 0.0078 then 0.0082), not per result
		live.costUsd = tonumber(msg.total_cost_usd) or live.costUsd
		local denials = if type(msg.permission_denials) == "table" then #msg.permission_denials else 0
		live.result = {
			subtype = msg.subtype,
			isError = msg.is_error == true,
			terminalReason = msg.terminal_reason,
			stopReason = msg.stop_reason,
			permissionDenials = denials,
		}
		live.loopResult = LaneState.loopResultOf(msg.result) or live.loopResult
		live.tool = nil
		live.apiRetry = nil
		if msg.is_error == true and type(msg.result) == "string" then
			live.lastError = oneLine(msg.result)
		end
	end
end

-- Folds one hook event line { ts, event, session_id, tool_name, tool_use_id, input, duration_ms, error } into `live`
-- (part 2's hook writes it; `now` = its ts). Nothing fires during a long tool call: PreToolUse without its Post = running.
function LaneState.applyHook(live: Live, ev: any, now: number)
	if type(ev) ~= "table" or type(ev.event) ~= "string" then
		return
	end
	live.lastEventAt = math.max(live.lastEventAt or now, now)
	if type(ev.session_id) == "string" then
		live.sessionId = ev.session_id
	end
	local e = ev.event
	if e == "PreToolUse" and type(ev.tool_name) == "string" then
		startTool(live, ev.tool_use_id, ev.tool_name, LaneState.shortInput(ev.tool_name, ev.input), now)
	elseif e == "PostToolUse" then
		endTool(live, ev.tool_use_id)
	elseif e == "PostToolUseFailure" then
		if ev.is_interrupt ~= true then
			failCall(live, ev.tool_name, LaneState.shortInput(ev.tool_name, ev.input), ev.error)
		end
		endTool(live, ev.tool_use_id)
	elseif e == "StopFailure" then
		local err = if type(ev.error) == "string" then ev.error else "stop_failure"
		live.lastError = err
		if err == "rate_limit" then
			-- no reset time in the hook: the stream's rate_limit_event, if any, keeps its resetsAt
			local r = live.rateLimit
			live.rateLimit = { status = "rejected", resetsAt = if r then r.resetsAt else nil, at = now }
		end
	elseif e == "PreCompact" then
		live.compacting = true
	elseif e == "SessionEnd" then
		live.ended = true
		live.tool = nil
	end
end

--------------------------------------------------------------------------------------------------------------------
-- Steps: the declared one (tools/lane step …) or the one the running tool implies.

export type Step = {
	type: string,
	startedAt: number,
	expected: number?, -- declared expected seconds
	total: number?,
	progress: number?,
	progressAt: number?, -- the last tick
	blocked: string?, -- `lane blocked <kind>`: ci_wait | human | lock | studio | …
	ref: string?,
	untilTime: number?,
}

-- The step in force: a declared step wins; else the running tool's kind; else the model's own turn.
function LaneState.stepOf(live: Live, declared: Step?, fallbackAt: number?): Step
	if declared ~= nil then
		return declared
	end
	local t = live.tool
	if t then
		local cmd = t.input or ""
		local kind = "tool"
		if string.find(t.name, "^mcp__Roblox_Studio__") then
			kind = "studio"
		elseif t.name == "Bash" and string.find(cmd, "tools/check_all", 1, true) then
			kind = if string.find(cmd, "--full", 1, true) then "check_all_full" else "check_all"
		elseif t.name == "Bash" and string.find(cmd, "tools/sim_sweep", 1, true) then
			kind = "sim_sweep"
		end
		return { type = kind, startedAt = t.startedAt, progressAt = t.progressAt }
	end
	return { type = "llm_turn", startedAt = live.lastEventAt or live.startedAt or fallbackAt or 0 }
end

-- Nearest-rank p95 of the samples (nil when empty).
function LaneState.p95(samples: { number }): number?
	if #samples == 0 then
		return nil
	end
	local s = table.clone(samples)
	table.sort(s)
	return s[math.max(1, math.ceil(0.95 * #s))]
end

function LaneState.p50(samples: { number }): number?
	if #samples == 0 then
		return nil
	end
	local s = table.clone(samples)
	table.sort(s)
	return s[math.max(1, math.ceil(0.5 * #s))]
end

export type History = { [string]: { number } } -- step type → finished durations (s), newest last

function LaneState.learn(history: History, stepType: string, seconds: number)
	local list = history[stepType] or {}
	table.insert(list, seconds)
	while #list > LaneState.LearnKeep do
		table.remove(list, 1)
	end
	history[stepType] = list
end

-- The budget for one step: the starting limits, replaced by 1.5 × / 3 × the learned p95 once LearnMin samples exist
-- (sim_sweep: 1.5 × / 3 × its tick ETA when it has one); a declared `expected` acts as one more floor for soft / hard.
function LaneState.budget(step: Step, history: History?): Budget
	local base = LaneState.STEPS[step.type] or LaneState.STEPS.tool
	if base.blocking then
		return base
	end
	local b: Budget = { noProgress = base.noProgress, soft = base.soft, hard = base.hard }
	local samples = if history then history[step.type] else nil
	if samples and #samples >= LaneState.LearnMin and step.type ~= "llm_turn" then
		local p = LaneState.p95(samples) :: number
		b.soft = 1.5 * p
		b.hard = 3 * p
	end
	if step.type == "sim_sweep" then
		local eta = LaneState.eta(step, step.progressAt or step.startedAt)
		if eta then
			local total = eta - step.startedAt
			b.soft = 1.5 * total
			b.hard = 3 * total
		end
	end
	if step.expected and b.soft and b.hard then
		b.soft = math.max(b.soft, 1.5 * step.expected)
		b.hard = math.max(b.hard, 3 * step.expected)
	end
	return b
end

-- The finishing time projected from the ticks (start + elapsed × total / progress), nil without progress.
function LaneState.eta(step: Step, now: number): number?
	local total, done = step.total, step.progress
	if total == nil or done == nil or done <= 0 or total <= 0 then
		return nil
	end
	local at = step.progressAt or now
	return step.startedAt + (at - step.startedAt) * total / done
end

--------------------------------------------------------------------------------------------------------------------
-- The judge.

export type Obs = {
	now: number,
	lane: string,
	stop: boolean?, -- coord/STOP exists
	movedTo: string?, -- coord/hosts/<lane> names another computer
	loopAlive: boolean, -- the loop process (PowerShell / sh) is alive
	beat: { state: string, untilTime: number?, failSig: string?, failRun: number?, exitReason: string? }?,
	live: Live,
	step: Step?, -- declared (tools/lane step); nil → stepOf(live)
	cpuShare: number?, -- the claude tree's CPU share over the last check (TotalProcessorTime delta / wall)
	outputAt: number?, -- the active child's last output line
	transcriptAt: number?, -- the session transcript's mtime
	iterationId: string?,
	iterationAt: number?,
	exitCode: number?, -- the loop's exit code when it is gone
	recentCheckSigs: { string }?, -- check_all failure signatures of the last iterations, newest last
	unpushed: number?,
	lastLocalCommitAt: number?,
	claim: string?,
	studioResponding: boolean?,
	history: History?, -- finished step durations (learned p95)
}

export type Memory = {
	seq: number,
	state: string?,
	since: number?,
	stallSeen: number, -- consecutive checks with a stall candidate
	deadSeen: number, -- consecutive checks with the loop gone without a clean stop
	publishedAt: number?,
	publishedState: string?,
}

function LaneState.newMemory(): Memory
	return { seq = 0, stallSeen = 0, deadSeen = 0 }
end

export type Verdict = {
	state: string,
	kind: string?, -- BLOCKED's kind
	reason: string, -- never empty
	untilTime: number?, -- BLOCKED / IDLE / BACKOFF
	step: Step?,
	budget: Budget?,
	suspect: string?, -- "stall 1/2" / "dead 1/2" while a confirmation is pending
	page: boolean, -- §6.4: worth a push to the human's phone (the Architect still dedupes per lane:state:iteration)
}

-- The newest moment anything showed progress: stream / hook events, tool heartbeats, step ticks, child output,
-- transcript growth, and (only when `withCpu`) now if the child tree burned ≥ CpuBusy over the last check.
function LaneState.lastProgressAt(obs: Obs, step: Step, withCpu: boolean): number
	local at = step.startedAt
	local function take(t: number?)
		if t and t > at then
			at = t
		end
	end
	take(obs.live.lastEventAt)
	local tool = obs.live.tool
	if tool then
		take(tool.progressAt)
	end
	take(step.progressAt)
	take(obs.outputAt)
	take(obs.transcriptAt)
	if withCpu and (obs.cpuShare or 0) >= LaneState.CpuBusy then
		take(obs.now)
	end
	return at
end

-- Only the work itself (step ticks, tool heartbeats, stream events): CPU and raw output don't count past the hard budget.
local function lastWorkAt(obs: Obs, step: Step): number
	local at = step.startedAt
	for _, t in
		{ obs.live.lastEventAt, step.progressAt, if obs.live.tool then obs.live.tool.progressAt else nil }
	do
		if t and t > at then
			at = t
		end
	end
	return at
end

local function mins(s: number): string
	return `{math.floor(s / 60 + 0.5)}m`
end

local function verdict(state: string, reason: string, extra: { [string]: any }?): Verdict
	local v: Verdict = { state = state, reason = reason, page = false }
	if extra then
		for k, x in extra do
			(v :: any)[k] = x
		end
	end
	return v
end

local function sameTail(sigs: { string }?, n: number): string?
	if sigs == nil or #sigs < n then
		return nil
	end
	local last = sigs[#sigs]
	if last == nil or last == "" then
		return nil
	end
	for i = #sigs - n + 1, #sigs do
		if sigs[i] ~= last then
			return nil
		end
	end
	return last
end

-- One lane, one check. Pure: returns the verdict and the next memory (mem is not changed).
function LaneState.judge(obs: Obs, mem: Memory): (Verdict, Memory)
	local nextMem: Memory = table.clone(mem)
	nextMem.stallSeen = 0
	nextMem.deadSeen = 0
	local now = obs.now
	local live = obs.live
	local beat = obs.beat

	local function done(v: Verdict): (Verdict, Memory)
		if v.state ~= nextMem.state then
			nextMem.since = now
		end
		nextMem.state = v.state
		return v, nextMem
	end

	-- the previous state, kept while a STALLED / DEAD confirmation is pending (never jump on one check)
	-- (a stall suspicion inside a running iteration shows WORKING / SLOW; a dead suspicion with no history UNKNOWN)
	local function pending(what: string, reason: string): (Verdict, Memory)
		local prev = mem.state
		if what == "stall" then
			prev = if prev == "SLOW" then "SLOW" else "WORKING"
		elseif prev == nil or prev == "STALLED" or prev == "DEAD" then
			prev = "UNKNOWN"
		end
		return done(verdict(prev, reason, { suspect = `{what} 1/{LaneState.Confirm}` }))
	end

	-- 1. stopped on purpose
	if obs.stop then
		return done(verdict("STOPPED", "coord/STOP"))
	end
	if obs.movedTo then
		return done(verdict("STOPPED", `lane moved to {obs.movedTo}`))
	end
	if beat and beat.state == "exit" then
		local why = beat.exitReason
			or (if live.loopResult == "STOP" then "LOOP_RESULT STOP" else "loop exited")
		if not obs.loopAlive then
			local unclean = why == "ctrl_c" or why == "unknown"
			return done(verdict("STOPPED", why, { page = unclean }))
		end
	end

	-- 2. the loop is gone without a clean stop → DEAD on the 2nd check
	if not obs.loopAlive then
		nextMem.deadSeen = mem.deadSeen + 1
		local why = `loop process gone{if obs.exitCode then ` (exit {obs.exitCode})` else ""}`
		if nextMem.deadSeen < LaneState.Confirm then
			return pending("dead", why)
		end
		return done(verdict("DEAD", why, { page = true }))
	end

	-- 3. between iterations: the loop's declared wait
	if beat and beat.state == "sleep" then
		local failRun = beat.failRun or 0
		local rl = live.rateLimit
		if rl and rl.status == "rejected" and (rl.resetsAt == nil or rl.resetsAt > now) then
			return done(verdict("BLOCKED", "usage limit", { kind = "usage_limit", untilTime = rl.resetsAt }))
		end
		if failRun > 0 then
			local sig = beat.failSig or "error"
			return done(
				verdict("BACKOFF", `{sig} ×{failRun}`, { untilTime = beat.untilTime, page = failRun >= 5 })
			)
		end
		if live.loopResult == "IDLE" then
			-- a missed wake: still asleep past `until` by more than 2 × the wait itself (from when IDLE began)
			local began = if mem.state == "IDLE" then mem.since else now
			local late = beat.untilTime ~= nil
				and began ~= nil
				and now - beat.untilTime > 2 * math.max(LaneState.CheckSeconds, beat.untilTime - began)
			return done(verdict("IDLE", "empty queue", { untilTime = beat.untilTime, page = late }))
		end
		return done(verdict("IDLE", "between iterations", { untilTime = beat.untilTime }))
	end

	-- 4. inside an iteration
	local step = LaneState.stepOf(live, obs.step, obs.iterationAt or now)
	local budget = LaneState.budget(step, obs.history)

	local rl = live.rateLimit
	if rl and rl.status == "rejected" and (rl.resetsAt == nil or rl.resetsAt > now) then
		return done(
			verdict("BLOCKED", "usage limit", { kind = "usage_limit", untilTime = rl.resetsAt, step = step })
		)
	end
	local retry = live.apiRetry
	if retry then
		local of = if retry.max then `/{retry.max}` else ""
		return done(
			verdict(
				"BLOCKED",
				`api_retry {retry.attempt}{of}{if retry.error then " " .. retry.error else ""}`,
				{
					kind = "api_retry",
					step = step,
				}
			)
		)
	end
	if step.blocked or budget.blocking then
		local kind = step.blocked or step.type
		local expected = step.expected
		local over = expected ~= nil and now - step.startedAt > 2 * expected
		local reason =
			`{kind}{if step.ref then " " .. step.ref else ""}{if over then " (over 2 × expected)" else ""}`
		local humanLong = kind == "human" and now - step.startedAt > 30 * 60
		return done(
			verdict(
				"BLOCKED",
				reason,
				{ kind = kind, untilTime = step.untilTime, step = step, page = humanLong }
			)
		)
	end
	-- LOOPING: the same failing call 3 × in this iteration, or the same check_all failure in 3 iterations
	if live.loopKey then
		return done(
			verdict("LOOPING", `same failing call ×{LaneState.LoopRepeat}: {live.loopKey}`, { step = step })
		)
	end
	local sig = sameTail(obs.recentCheckSigs, LaneState.LoopRepeat)
	if sig then
		return done(
			verdict(
				"LOOPING",
				`same check_all failure in {LaneState.LoopRepeat} iterations: {sig}`,
				{ step = step }
			)
		)
	end

	-- STALLED (confirmed) / SLOW / WORKING
	local elapsed = now - step.startedAt
	local quiet = now
		- LaneState.lastProgressAt(obs, step, not (step.type == "studio" and obs.studioResponding == false))
	local workQuiet = now - lastWorkAt(obs, step)
	local limit = budget.noProgress
	local candidate: string? = nil
	if limit then
		if step.type == "llm_turn" then
			local sinceTool = now - (live.lastToolAt or live.startedAt or step.startedAt)
			if quiet >= limit then
				candidate = `no stream event or transcript growth for {mins(quiet)}`
			elseif budget.hard and sinceTool >= budget.hard then
				candidate = `no tool call for {mins(sinceTool)}`
			end
		elseif quiet >= limit then
			candidate = `{step.type}: no progress for {mins(quiet)}`
		elseif budget.hard and elapsed > budget.hard and workQuiet >= limit then
			candidate =
				`{step.type}: {mins(elapsed)} > hard {mins(budget.hard)}, no ticks for {mins(workQuiet)}`
		end
	end
	if candidate then
		nextMem.stallSeen = mem.stallSeen + 1
		if nextMem.stallSeen < LaneState.Confirm then
			return pending("stall", candidate)
		end
		return done(verdict("STALLED", candidate, { step = step, budget = budget, page = true }))
	end
	local what = step.type .. (if live.tool then ` · tool {live.tool.name}` else "")
	if budget.soft and elapsed > budget.soft then
		return done(
			verdict(
				"SLOW",
				`{what} {mins(elapsed)} > soft {mins(budget.soft)}`,
				{ step = step, budget = budget }
			)
		)
	end
	return done(verdict("WORKING", `{what} {mins(elapsed)}`, { step = step, budget = budget }))
end

--------------------------------------------------------------------------------------------------------------------
-- The published status (status/<lane>.json on the `status` branch, part 3).

export type Status = {
	schema: number,
	lane: string,
	state: string,
	kind: string?,
	reason: string,
	since: number,
	["until"]: number?,
	suspect: string?,
	page: boolean,
	published_at: number,
	seq: number,
	unpushed_commits: number,
	last_local_commit_at: number?,
	claim: string?,
	iteration: { id: string?, started_at: number?, session_id: string? },
	step: {
		type: string,
		started_at: number,
		expected_s: number?,
		progress: number?,
		total: number?,
		eta: number?,
	}?,
	tool: { name: string, input: string?, since: number }?,
	last_error: string?,
	turns: number,
	loop_result: string?,
}

-- The status document for one verdict; also bumps mem.seq / publishedAt (call only when publishing).
function LaneState.status(obs: Obs, v: Verdict, mem: Memory): Status
	mem.seq += 1
	mem.publishedAt = obs.now
	mem.publishedState = v.state
	local step: any = nil
	local st = v.step
	if st then
		step = {
			type = st.type,
			started_at = st.startedAt,
			expected_s = st.expected,
			progress = st.progress,
			total = st.total,
			eta = LaneState.eta(st, obs.now),
		}
	end
	local t = obs.live.tool
	return {
		schema = LaneState.Schema,
		lane = obs.lane,
		state = v.state,
		kind = v.kind,
		reason = if v.reason ~= "" then v.reason else "?",
		since = mem.since or obs.now,
		["until"] = v.untilTime,
		suspect = v.suspect,
		page = v.page,
		published_at = obs.now,
		seq = mem.seq,
		unpushed_commits = obs.unpushed or 0,
		last_local_commit_at = obs.lastLocalCommitAt,
		claim = obs.claim,
		iteration = { id = obs.iterationId, started_at = obs.iterationAt, session_id = obs.live.sessionId },
		step = step,
		tool = if t then { name = t.name, input = t.input, since = t.startedAt } else nil,
		last_error = obs.live.lastError,
		turns = obs.live.turns,
		loop_result = obs.live.loopResult,
	}
end

-- Publish now? On every state change, else every RepublishSeconds while the lane is running (WORKING / SLOW / BLOCKED).
function LaneState.shouldPublish(v: Verdict, mem: Memory, now: number): boolean
	if mem.publishedAt == nil or mem.publishedState ~= v.state then
		return true
	end
	local running = v.state == "WORKING" or v.state == "SLOW" or v.state == "BLOCKED"
	return running and now - mem.publishedAt >= LaneState.RepublishSeconds
end

local KNOWN: { [string]: boolean } = {}
for _, s in LaneState.STATES do
	KNOWN[s] = true
end

-- Schema check for a decoded status document: (true, {}) or (false, problems).
function LaneState.validate(doc: any): (boolean, { string })
	local bad = {}
	local function need(cond: boolean, what: string)
		if not cond then
			table.insert(bad, what)
		end
	end
	if type(doc) ~= "table" then
		return false, { "not an object" }
	end
	need(doc.schema == LaneState.Schema, "schema")
	need(type(doc.lane) == "string" and doc.lane ~= "", "lane")
	need(type(doc.state) == "string" and KNOWN[doc.state] == true, "state")
	need(type(doc.reason) == "string" and doc.reason ~= "", "reason (never empty)")
	need(type(doc.published_at) == "number", "published_at")
	need(type(doc.seq) == "number" and doc.seq >= 1, "seq")
	need(type(doc.since) == "number", "since")
	need(type(doc.unpushed_commits) == "number" and doc.unpushed_commits >= 0, "unpushed_commits")
	need(
		doc.last_local_commit_at == nil or type(doc.last_local_commit_at) == "number",
		"last_local_commit_at"
	)
	need(doc.claim == nil or type(doc.claim) == "string", "claim")
	need(type(doc.iteration) == "table", "iteration")
	if doc.state == "BLOCKED" then
		need(type(doc.kind) == "string", "BLOCKED needs kind")
	end
	if doc.step ~= nil then
		need(type(doc.step) == "table" and type(doc.step.type) == "string", "step.type")
		need(type(doc.step) == "table" and type(doc.step.started_at) == "number", "step.started_at")
	end
	need(doc.last_error == nil or type(doc.last_error) == "string", "last_error")
	return #bad == 0, bad
end

-- What a reader (the Architect) takes from a published file: a stale lane file is UNKNOWN (never its last value), a
-- stale host file is HOST_DOWN (it hides lane alerts). `interval` = how often the file is republished at most.
function LaneState.read(doc: any, hostAt: number?, now: number, interval: number?): (string, string)
	if hostAt == nil or now - hostAt > LaneState.HostStale then
		return "HOST_DOWN", if hostAt then `host file {mins(now - hostAt)} old` else "no host file"
	end
	local ok = LaneState.validate(doc)
	if not ok then
		return "UNKNOWN", "no valid status file"
	end
	local every = interval or LaneState.RepublishSeconds
	local age = now - doc.published_at
	if age > 2 * every + LaneState.StaleGrace then
		return "UNKNOWN", `status {mins(age)} old (last said {doc.state})`
	end
	return doc.state, doc.reason
end

-- The one-line view: `C WORKING · check_all 212/340 · 6m (p50 9m) · tool Bash 4m`.
function LaneState.line(doc: Status, now: number, history: History?): string
	local parts = { `{doc.lane} {doc.state}{if doc.kind then "(" .. doc.kind .. ")" else ""}` }
	local st = doc.step
	if st then
		local s = st.type
		if st.progress and st.total then
			s ..= ` {st.progress}/{st.total}`
		end
		local typical = if history and history[st.type] then LaneState.p50(history[st.type]) else nil
		s ..= ` · {mins(now - st.started_at)}{if typical then ` (p50 {mins(typical)})` else ""}`
		table.insert(parts, s)
	else
		table.insert(parts, doc.reason)
	end
	if doc.tool then
		table.insert(parts, `tool {doc.tool.name} {mins(now - doc.tool.since)}`)
	end
	if doc["until"] then
		table.insert(parts, `until +{mins(doc["until"] - now)}`)
	end
	if doc.unpushed_commits > 0 then
		table.insert(parts, `{doc.unpushed_commits} unpushed`)
	end
	return table.concat(parts, " · ")
end

return LaneState
