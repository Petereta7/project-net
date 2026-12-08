--!strict
-- T-240 part 2: scripted stand-ins for `claude -p --output-format stream-json --verbose`, for the loop's dry runs
-- (`coder-loop.ps1 -DryRun -FakeClaude <s> -FakeKind <kind>` plays one through tools/fake_claude, whose stdout goes
-- through the same tee as the real call) and for the LaneLive rows. Shapes follow part 0's real recording
-- (tests/data/LaneStream-wait90.jsonl) and the documented ones for what part 0 could not observe (api_retry, a rejected
-- rate limit, StopFailure: research §3.1 / §8).
--
-- Kinds (`seconds` = the scenario's length):
--   idle  : init, one short tool call, result "LOOP_RESULT: IDLE" (the old -FakeClaude dry run)
--   long  : one Bash call with a tool_progress heartbeat every 30 s for `seconds`, then result WORKED
--   hung  : one Bash call that never reports again (no heartbeat, no result); the process ends after `seconds`
--   retry : api_retry attempts 1..n every 30 s (529 overloaded), then a reply and result WORKED
--   usage : a rejected rate_limit_event with resetsAt = start + 3 h, then an error result with no LOOP_RESULT
--   crash : init, a tool call, then two stderr lines and the end of output (no result line)

local serde = require("@lune/serde")

local FakeStream = {}

export type Step = { at: number, line: any } -- `line`: a table (JSON) or a string (a raw stderr line)

FakeStream.KINDS = { "idle", "long", "hung", "retry", "usage", "crash" }
FakeStream.Beat = 30 -- seconds between tool_progress heartbeats (part 0)

local function sys(sub: string, sid: string, extra: { [string]: any }?): any
	local m: { [string]: any } = { type = "system", subtype = sub, session_id = sid }
	if extra then
		for k, v in extra do
			m[k] = v
		end
	end
	return m
end

local function toolUse(id: string, command: string, sid: string): any
	return {
		type = "assistant",
		message = {
			role = "assistant",
			content = { { type = "tool_use", id = id, name = "Bash", input = { command = command } } },
		},
		session_id = sid,
	}
end

local function toolResult(id: string, text: string, sid: string): any
	return {
		type = "user",
		message = { role = "user", content = { { type = "tool_result", tool_use_id = id, content = text } } },
		parent_tool_use_id = nil,
		session_id = sid,
	}
end

local function reply(text: string, sid: string): any
	return {
		type = "assistant",
		message = { role = "assistant", content = { { type = "text", text = text } } },
		session_id = sid,
	}
end

local function result(text: string, sid: string, ms: number, isError: boolean?, subtype: string?): any
	return {
		type = "result",
		subtype = subtype or "success",
		is_error = isError == true,
		duration_ms = ms,
		num_turns = 3,
		result = text,
		stop_reason = "end_turn",
		terminal_reason = "completed",
		total_cost_usd = 0.01,
		permission_denials = {},
		session_id = sid,
	}
end

-- The scripted lines of one kind and the time the process ends (`seconds`); `start` = the unix time the call started
-- (usage's resetsAt is start + 3 h).
function FakeStream.script(kind: string, seconds: number, sid: string, start: number?): ({ Step }, number)
	local t0 = start or 0
	local s: { Step } = {
		{ at = 0, line = sys("session_state_changed", sid, { state = "running" }) },
		{ at = 0, line = sys("init", sid, { model = "fake", claude_code_version = "fake" }) },
	}
	local function add(at: number, line: any)
		table.insert(s, { at = at, line = line })
	end
	local id = "toolu_fake_1"
	if kind == "idle" then
		add(0, toolUse(id, "git pull --rebase", sid))
		add(math.min(1, seconds), toolResult(id, "Already up to date.", sid))
		add(seconds, result(`fake claude call ({seconds} s)\nLOOP_RESULT: IDLE`, sid, seconds * 1000))
	elseif kind == "long" then
		add(0, toolUse(id, "lune run tools/check_all", sid))
		local k = 0
		while (k + 1) * FakeStream.Beat <= seconds do
			k += 1
			add(k * FakeStream.Beat, {
				type = "tool_progress",
				tool_use_id = `{id}-heartbeat-{k - 1}`,
				tool_name = "Bash",
				parent_tool_use_id = id,
				elapsed_time_seconds = k * FakeStream.Beat,
				heartbeat = true,
				session_id = sid,
			})
		end
		add(seconds, toolResult(id, "[check_all] PASS", sid))
		add(seconds, result("Done.\n\nLOOP_RESULT: WORKED", sid, seconds * 1000))
	elseif kind == "hung" then
		add(0, toolUse(id, "tail -n +1 -f run.txt | grep -m1 '^end'", sid))
		-- nothing more: the process just ends at `seconds` (the loop sees no result)
	elseif kind == "retry" then
		local n = math.max(1, math.floor(seconds / 30))
		for a = 1, n do
			add(
				(a - 1) * 30,
				sys(
					"api_retry",
					sid,
					{ attempt = a, max_retries = 10, error_status = 529, error = "overloaded" }
				)
			)
		end
		add(seconds, reply("Back.", sid))
		add(seconds, result("Done after retries.\n\nLOOP_RESULT: WORKED", sid, seconds * 1000))
	elseif kind == "usage" then
		add(0, {
			type = "rate_limit_event",
			rate_limit_info = { status = "rejected", resetsAt = t0 + 3 * 3600, rateLimitType = "five_hour" },
			session_id = sid,
		})
		add(
			seconds,
			result(
				"Claude AI usage limit reached|" .. tostring(t0 + 3 * 3600),
				sid,
				200,
				true,
				"error_during_execution"
			)
		)
	elseif kind == "crash" then
		add(0, toolUse(id, "lune run tools/check_all", sid))
		add(seconds, "Error: fake crash: socket hang up")
		add(seconds, "    at fake (claude.js:1:1)")
	else
		error(`FakeStream: unknown kind '{kind}'`)
	end
	add(
		seconds,
		if kind == "crash" or kind == "hung"
			then nil
			else sys("session_state_changed", sid, { state = "idle" })
	)
	local out = {}
	for _, step in s do
		if step.line ~= nil then
			table.insert(out, step)
		end
	end
	return out, seconds
end

-- One step's line as the text claude would print (JSON lines encoded, stderr lines as they are).
function FakeStream.text(line: any): string
	if type(line) == "string" then
		return line
	end
	return serde.encode("json" :: any, line, false)
end

return FakeStream
