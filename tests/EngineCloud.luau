--!strict
-- T-114: engine tests on Roblox's servers (Open Cloud Luau Execution against a Saved version of the private test place).
-- Pure helpers, shared by tools/engine_cloud (runs inside the GitHub workflow, holds the key) and tools/engine_test
-- (the coders' --gha entry) and table-tested in tests/EngineCloud.spec. No I/O here.
--
-- Endpoints (create.roblox.com/docs/cloud/reference/features/luau-execution, .../places; read 2026-11-29):
--   upload   POST  https://apis.roblox.com/universes/v1/{u}/places/{p}/versions?versionType=Saved   (rbxlx body)
--            -> { versionNumber }
--   create   POST  https://apis.roblox.com/cloud/v2/universes/{u}/places/{p}/versions/{v}/luau-execution-session-tasks
--            body { script, timeout } -> task { path, state, ... }; it does not wait for the task.
--   poll     GET   https://apis.roblox.com/cloud/v2/{task.path}          state QUEUED / PROCESSING / COMPLETE / FAILED / CANCELLED
--   logs     GET   https://apis.roblox.com/cloud/v2/{task.path}/logs?view=FLAT  -> luauExecutionSessionTaskLogs[].messages
-- Limits: a task runs ≤ 5 min; ≤ 10 incomplete tasks per place (more = HTTP 429); 5 creates / min per key owner;
-- return values ≤ 4 MB (JSON); logs ≤ 450 KB. The docs say physics does not run in a task and the place's scripts don't
-- start by themselves (the probe, spec 0, measures what does run).
--
-- Hard rules (TASKS T-114): Saved versions only, never Published; only the private test place (ids from the workflow's
-- vars); the key only ever travels in a request header and is never part of a printed line (`describe` redacts it).

local EngineCloud = {}

EngineCloud.API = "https://apis.roblox.com"
EngineCloud.WORKFLOW = "engine-test.yml"
EngineCloud.MAX_RESULT_BYTES = 4 * 1024 * 1024
EngineCloud.MAX_TASK_S = 300
EngineCloud.MAX_PARALLEL = 10

export type Request = {
	url: string,
	method: string,
	headers: { [string]: string },
	body: string?,
}

export type Scenario = {
	name: string,
	plannedS: number, -- R-107: the planned wall time of one task's script (boot + play + dump), ≤ MAX_PLANNED_S
	timeoutS: number, -- the task's own deadline = plannedS + TIMEOUT_MARGIN_S (≤ MAX_TASK_S)
	about: string,
	post: string?, -- T-114 part 2: a Lune check run on the verdict after the task (tools/engine_post), nil = none
	parts: number?, -- R-107: run as this many tasks <name>.1 .. <name>.N (seeds seed + k - 1), merged by engine_post
	seconds: number?, -- R-107: live play time per task, passed to the scenario as args.seconds
}

-- R-107: a scenario's tasks must fit well inside the 5 min task limit (the first 230 s parity run timed out with an
-- empty log). Every task's planned wall time ≤ 240 s, and its deadline is that plus 30 s.
EngineCloud.MAX_PLANNED_S = 240
EngineCloud.TIMEOUT_MARGIN_S = 30

-- The scenario registry: the names tests/engine/Runner knows, in run order. A scenario that isn't here can't be
-- dispatched (the tool and the workflow both check).
EngineCloud.SCENARIOS = {
	{
		name = "probe",
		plannedS = 90, -- 10 + 2 + 30 s of waits + boot
		timeoutS = 120,
		about = "spec 0: IsServer, Heartbeat + game time over 10 s, physics, Players, the game's services start",
	},
	{
		name = "parity",
		plannedS = 90, -- 60 s live + boot + spawn + the recorder dump
		timeoutS = 120,
		about = "(a) Bots6 bots-only, 4 tasks x 60 s live (seeds seed .. seed + 3), the merged MatchLog vs MatchSim (tools/engine_post)",
		post = "parity",
		parts = 4,
		seconds = 60,
	},
	{
		name = "leanblock",
		plannedS = 210,
		timeoutS = 240,
		about = "(b) R-087 server-resolved leaned bot block at injected lag 0 / 0.1 / 0.2, controls (tests/engine/LeanPlan)",
	},
} :: { Scenario }

local function idOk(s: string): boolean
	return string.match(s, "^%d+$") ~= nil
end

function EngineCloud.scenario(name: string): Scenario?
	for _, s in EngineCloud.SCENARIOS do
		if s.name == name then
			return s
		end
	end
	return nil
end

-- "probe,a" -> the scenario list, or nil + why. Empty, unknown, duplicate or more than MAX_PARALLEL names are refused.
function EngineCloud.parseScenarios(text: string): ({ Scenario }?, string?)
	local out: { Scenario } = {}
	local seen: { [string]: boolean } = {}
	for name in string.gmatch(text, "[^,%s]+") do
		local s = EngineCloud.scenario(name)
		if not s then
			return nil, `unknown scenario '{name}'`
		end
		if seen[name] then
			return nil, `scenario '{name}' listed twice`
		end
		seen[name] = true
		table.insert(out, s)
	end
	if #out == 0 then
		return nil, "no scenarios"
	end
	local n = 0
	for _, sc in out do
		n += sc.parts or 1
	end
	if n > EngineCloud.MAX_PARALLEL then
		return nil, `at most {EngineCloud.MAX_PARALLEL} tasks (10 incomplete tasks per place); these are {n}`
	end
	return out, nil
end

export type Task = {
	id: string, -- the matrix entry + verdict file name: <name> or <name>.<k>
	scenario: string,
	part: number?, -- 1 .. parts, nil for a one-task scenario
	seed: number, -- the seed this task runs (part k: base seed + k - 1)
	seconds: number?,
}

-- R-107: the tasks of one scenario for a base seed, in order.
function EngineCloud.tasksOf(s: Scenario, seed: number): { Task }
	if not s.parts then
		return { { id = s.name, scenario = s.name, seed = seed, seconds = s.seconds } }
	end
	local out: { Task } = {}
	for k = 1, s.parts do
		table.insert(
			out,
			{ id = `{s.name}.{k}`, scenario = s.name, part = k, seed = seed + k - 1, seconds = s.seconds }
		)
	end
	return out
end

-- A task id ("probe", "parity.3") for a base seed -> its task, or nil (unknown scenario, a part out of range, a part
-- number on a one-task scenario or none on a split one).
function EngineCloud.task(id: string, seed: number): Task?
	local name, k = string.match(id, "^([%w_]+)%.(%d+)$")
	local s = EngineCloud.scenario(name or id)
	if not s then
		return nil
	end
	local list = EngineCloud.tasksOf(s, seed)
	if k == nil then
		return if s.parts then nil else list[1]
	end
	return if s.parts then list[tonumber(k) :: number] else nil
end

function EngineCloud.uploadRequest(universe: string, place: string, key: string, rbxlx: string): Request
	assert(idOk(universe) and idOk(place), "EngineCloud.uploadRequest: universe / place must be numeric ids")
	assert(key ~= "", "EngineCloud.uploadRequest: no key")
	return {
		-- Saved, never Published (hard rule): the published game the place may serve is never touched.
		url = `{EngineCloud.API}/universes/v1/{universe}/places/{place}/versions?versionType=Saved`,
		method = "POST",
		headers = { ["x-api-key"] = key, ["Content-Type"] = "application/xml" },
		body = rbxlx,
	}
end

-- The Luau the task runs: switch the engine-test folder on, run one scenario, return its verdict (results[1]).
-- `id` = a task id (EngineCloud.task); `seed` = the base seed (a part runs seed + k - 1).
function EngineCloud.taskScript(id: string, seed: number): string
	assert(seed == math.floor(seed) and seed >= 0 and seed < 2 ^ 31, "EngineCloud.taskScript: seed")
	local t = EngineCloud.task(id, seed)
	assert(t ~= nil, "EngineCloud.taskScript: unknown scenario / task")
	local args = { `seed = {string.format("%d", t.seed)}` }
	if t.part then
		table.insert(args, `part = {string.format("%d", t.part)}`)
	end
	if t.seconds then
		table.insert(args, `seconds = {string.format("%d", t.seconds)}`)
	end
	return table.concat({
		'workspace:SetAttribute("NetEngineTest", true)',
		'local Runner = require(game:GetService("ServerScriptService"):WaitForChild("EngineTest"):WaitForChild("Runner"))',
		`return Runner.run("{t.scenario}", \{ {table.concat(args, ", ")} \})`,
	}, "\n")
end

-- `encode` = a JSON encoder (Lune's serde / HttpService), injected so this module stays pure.
function EngineCloud.createTaskRequest(
	universe: string,
	place: string,
	version: string,
	key: string,
	scenario: string,
	seed: number,
	encode: (any) -> string
): Request
	assert(
		idOk(universe) and idOk(place) and idOk(version),
		"EngineCloud.createTaskRequest: ids must be numeric"
	)
	local t = EngineCloud.task(scenario, seed)
	assert(t, "EngineCloud.createTaskRequest: unknown scenario / task")
	local s = EngineCloud.scenario(t.scenario) :: Scenario
	return {
		url = `{EngineCloud.API}/cloud/v2/universes/{universe}/places/{place}/versions/{version}/luau-execution-session-tasks`,
		method = "POST",
		headers = { ["x-api-key"] = key, ["Content-Type"] = "application/json" },
		body = encode({ script = EngineCloud.taskScript(scenario, seed), timeout = `{s.timeoutS}s` }),
	}
end

-- A task path from the create response, checked so a poll can only ever go to a task of this place.
function EngineCloud.taskPathOk(path: string, universe: string, place: string): boolean
	local pattern = "^universes/"
		.. universe
		.. "/places/"
		.. place
		.. "/versions/%d+/luau%-execution%-sessions/[%w%-_]+/tasks/[%w%-_]+$"
	return string.match(path, pattern) ~= nil
end

function EngineCloud.pollRequest(path: string, key: string): Request
	return { url = `{EngineCloud.API}/cloud/v2/{path}`, method = "GET", headers = { ["x-api-key"] = key } }
end

function EngineCloud.logsRequest(path: string, key: string): Request
	return {
		url = `{EngineCloud.API}/cloud/v2/{path}/logs?view=FLAT&maxPageSize=10000`,
		method = "GET",
		headers = { ["x-api-key"] = key },
	}
end

-- A request as one printable line: method + url + header names only. The key never reaches a log through this.
function EngineCloud.describe(r: Request): string
	local names: { string } = {}
	for k in r.headers do
		table.insert(names, k)
	end
	table.sort(names)
	return `{r.method} {r.url} [headers: {table.concat(names, ", ")}; values redacted] body {if r.body
		then #r.body
		else 0} B`
end

EngineCloud.TERMINAL = { COMPLETE = true, FAILED = true, CANCELLED = true } :: { [string]: boolean }

-- R-111: Luau Execution allows 5 creates / min per key owner, and Roblox's 429 answer carries a short Retry-After (5 s
-- in run 46344588420) that can't outlast the 60 s window. So a 429 waits max(Retry-After, backoff) and gives up on
-- the total time waited, not on the try count.
EngineCloud.RATE_GIVE_UP_S = 240 -- a 429 run gives up once this much has been waited in total
EngineCloud.RATE_JITTER_S = 2 -- up to this much extra on each 429 wait, so parallel tasks don't retry in step
EngineCloud.CREATES_PER_MIN = 5
-- R-111: the workflow staggers creates. Task i (1-based, matrix order) creates at stamp + CREATE_LEAD_S + (i - 1) ×
-- CREATE_GAP_S, where stamp = the build job's end; 6 × 13 = 78 > 60, so no 60 s window ever holds more than 5 creates.
EngineCloud.CREATE_GAP_S = 13
EngineCloud.CREATE_LEAD_S = 60 -- covers a matrix job's start-up (checkout + tool install) after the build job

-- How long to wait before try `attempt + 1` of a call whose try `attempt` (1-based) got `status`. Returns nil = don't
-- retry. 5xx: Retry-After when it's a sane number of seconds (0..300), else exponential 2, 4, 8 … capped at 60 s; at
-- most `maxAttempts` tries. 429 (rate limit / 10 incomplete tasks): max(sane Retry-After, that backoff) + jitter01 ×
-- RATE_JITTER_S, until `waitedS` (the sum of this call's earlier waits) reaches RATE_GIVE_UP_S; the try count doesn't
-- end a 429 run. Other 4xx (401 / 403 / 404 / 409) never retry.
function EngineCloud.retryDelay(
	status: number,
	retryAfter: string?,
	attempt: number,
	maxAttempts: number,
	waitedS: number?,
	jitter01: number?
): number?
	local is429 = status == 429
	if not is429 and not (status >= 500 and status <= 599) then
		return nil
	end
	local ra = if retryAfter then tonumber(retryAfter) else nil
	local sane = ra ~= nil and ra == ra and ra >= 0 and ra <= 300
	local backoff = math.min(2 ^ attempt, 60)
	if is429 then
		if (waitedS or 0) >= EngineCloud.RATE_GIVE_UP_S then
			return nil
		end
		local j = math.clamp(jitter01 or 0, 0, 1)
		return math.max(if sane then ra :: number else 0, backoff) + j * EngineCloud.RATE_JITTER_S
	end
	if attempt >= maxAttempts then
		return nil
	end
	if sane then
		return math.max(ra :: number, 1)
	end
	return backoff
end

-- R-111: a task's 1-based position in the workflow matrix for `scenarios` (matrixJson's order), or nil.
function EngineCloud.taskIndex(scenarios: string, id: string): number?
	local list = EngineCloud.parseScenarios(scenarios)
	if not list then
		return nil
	end
	local i = 0
	for _, s in list do
		for _, t in EngineCloud.tasksOf(s, 0) do
			i += 1
			if t.id == id then
				return i
			end
		end
	end
	return nil
end

-- R-111: when task `index` may send its create, for the build job's end `stamp` (unix s).
function EngineCloud.createAt(stamp: number, index: number): number
	return stamp + EngineCloud.CREATE_LEAD_S + (index - 1) * EngineCloud.CREATE_GAP_S
end

-- R-111: the most creates in any 60 s window [t, t + 60) for these create times (a window starting at each time
-- is enough).
function EngineCloud.maxCreatesPerMinute(times: { number }): number
	local best = 0
	for _, t0 in times do
		local n = 0
		for _, t in times do
			if t >= t0 and t < t0 + 60 then
				n += 1
			end
		end
		best = math.max(best, n)
	end
	return best
end

-- The poll interval while a task is QUEUED / PROCESSING: 2 s, then ×1.5 up to 15 s (200 polls / min / key owner is
-- far above this even for 10 parallel tasks).
function EngineCloud.pollDelay(n: number): number
	return math.min(2 * 1.5 ^ math.max(n - 1, 0), 15)
end

export type Verdict = {
	scenario: string,
	ok: boolean,
	summary: string,
	data: any,
}

-- The verdict from a finished task (the decoded poll body) and the raw body's byte size. Refuses: a non-COMPLETE
-- state (with the task's error), a missing result, a result over 4 MB, a result that isn't a verdict, and a verdict
-- for a different scenario.
function EngineCloud.parseVerdict(task: any, rawBytes: number, scenario: string): (Verdict?, string?)
	if type(task) ~= "table" then
		return nil, "task body is not an object"
	end
	local state = task.state
	if state ~= "COMPLETE" then
		local err = task.error
		local why = if type(err) == "table"
			then `{err.code or "?"}: {err.message or ""}`
			else "no error given"
		return nil, `task {tostring(state)} ({why})`
	end
	if rawBytes > EngineCloud.MAX_RESULT_BYTES then
		return nil, `result {rawBytes} B is over the 4 MB limit`
	end
	local output = task.output
	local results = if type(output) == "table" then output.results else nil
	local v = if type(results) == "table" then results[1] else nil
	if type(v) ~= "table" then
		return nil, "task returned no verdict"
	end
	if type(v.scenario) ~= "string" or type(v.ok) ~= "boolean" or type(v.summary) ~= "string" then
		return nil, "result is not a verdict (scenario / ok / summary)"
	end
	if v.scenario ~= scenario then
		return nil, `verdict is for '{v.scenario}', expected '{scenario}'`
	end
	return { scenario = v.scenario, ok = v.ok, summary = v.summary, data = v.data }, nil
end

-- R-107: one verdict for a split scenario from its parts' verdicts (parts[k] = the decoded <name>.<k>.verdict.json,
-- nil when that task left none). ok = every part present and ok; data.logs[k] = part k's MatchLog lines (a missing
-- or empty part gives none), data.parts[k] = { seed, ok, summary, wallS }; wallS = the slowest part. The post-check
-- (tools/engine_post) then runs on the merged verdict, so its gates see all parts together.
function EngineCloud.mergeParts(s: Scenario, seed: number, parts: { [number]: any }): { [string]: any }
	assert(s.parts, "EngineCloud.mergeParts: not a split scenario")
	local n = s.parts :: number
	local logs: { { string } } = {}
	local info: { any } = {}
	local ok, okCount, wall = true, 0, 0
	local missing: { string } = {}
	for k = 1, n do
		local v = parts[k]
		if type(v) ~= "table" then
			ok = false
			table.insert(missing, tostring(k))
			table.insert(info, { seed = seed + k - 1, ok = false, summary = "no verdict" })
		else
			local partOk = v.ok == true
			ok = ok and partOk
			if partOk then
				okCount += 1
			end
			local w = if type(v.wallS) == "number" then v.wallS else 0
			wall = math.max(wall, w)
			table.insert(info, { seed = seed + k - 1, ok = partOk, summary = tostring(v.summary), wallS = w })
			local lines = if type(v.data) == "table" then v.data.lines else nil
			if type(lines) == "table" and #lines > 0 then
				table.insert(logs, lines)
			end
		end
	end
	local summary = `{okCount}/{n} parts ok`
	if #missing > 0 then
		summary ..= `, no verdict from part {table.concat(missing, ", ")}`
	end
	return {
		scenario = s.name,
		ok = ok,
		summary = summary,
		data = { logs = logs, parts = info },
		wallS = wall,
	}
end

-- The coder's lane from the clone folder (project-net = a, project-net-b = b, project-net-c = c), as SimSweep.laneOf
-- (not required from there: SimSweep loads the sim, which needs Roblox datatypes).
function EngineCloud.laneOf(cwd: string): string
	local tail = string.match(string.gsub(cwd, "[/\\]+$", ""), "([^/\\]+)$") or ""
	return string.match(string.lower(tail), "%-([abc])$") or "a"
end

-- The scratch branch engine/<lane>/<sha>-<n> (the same rule as T-112's sweep branches; ci.yml ignores engine/**).
function EngineCloud.ghaBranch(lane: string, sha: string, lsRemote: string): string
	assert(
		string.match(lane, "^[abc]$") and string.match(sha, "^%x+$"),
		"EngineCloud.ghaBranch: bad lane / sha"
	)
	local top = 0
	for n in string.gmatch(lsRemote, "refs/heads/engine/" .. lane .. "/" .. sha .. "%-(%d+)%f[%s%z]") do
		top = math.max(top, tonumber(n) :: number)
	end
	return `engine/{lane}/{sha}-{top + 1}`
end

function EngineCloud.ghaDispatchArgs(branch: string, scenarios: { Scenario }, seed: number): { string }
	local names: { string } = {}
	for _, s in scenarios do
		table.insert(names, s.name)
	end
	return {
		"workflow",
		"run",
		EngineCloud.WORKFLOW,
		"--ref",
		branch,
		"-f",
		`scenarios={table.concat(names, ",")}`,
		"-f",
		`seed={string.format("%d", seed)}`,
	}
end

-- The workflow's matrix for `scenarios` (a JSON array of task ids: a split scenario gives <name>.1 .. <name>.N),
-- or nil + why.
function EngineCloud.matrixJson(text: string): (string?, string?)
	local list, err = EngineCloud.parseScenarios(text)
	if not list then
		return nil, err
	end
	local q: { string } = {}
	for _, s in list do
		for _, t in EngineCloud.tasksOf(s, 0) do
			table.insert(q, `"{t.id}"`)
		end
	end
	return `[{table.concat(q, ",")}]`, nil
end

return EngineCloud
