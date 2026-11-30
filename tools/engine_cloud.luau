--!strict
-- T-114: the Open Cloud side of an engine test. Runs inside .github/workflows/engine-test.yml only: it reads the key
-- from the environment (ROBLOX_API_KEY, a GitHub Actions secret) and the ids from ROBLOX_UNIVERSE_ID /
-- ROBLOX_PLACE_ID (repo variables). The key goes into request headers and nowhere else; every printed request is
-- EngineCloud.describe (header names only). Coders don't run this; they run `lune run tools/engine_test --gha`.
--
--   lune run tools/engine_cloud upload <place.rbxlx>                   -> a Saved version; prints + outputs version=<n>
--   lune run tools/engine_cloud run <version> <task> <seed> <dir>  -> one task; <dir>/<task>.verdict.json,
--                                                                     .task.json, .log.txt; exit 0 = PASS
-- <task> = a task id from EngineCloud.matrixJson: a scenario name, or <name>.<k> for part k of a split scenario
-- (R-107; that part runs seed + k - 1, and tools/engine_post merges the parts).

local fs = require("@lune/fs")
local net = require("@lune/net")
local process = require("@lune/process")
local serde = require("@lune/serde")
local task = require("@lune/task")
local EngineCloud = require("../tests/EngineCloud")

-- 5xx: at most 8 tries. A 429 retries on time instead (R-111: EngineCloud.retryDelay waits max(Retry-After, backoff)
-- until RATE_GIVE_UP_S has been waited), and the workflow staggers the creates (EngineCloud.createAt).
local MAX_ATTEMPTS = 8

local function env(name: string): string
	local v = process.env[name]
	if v == nil or v == "" then
		print(`engine_cloud: {name} is not set (workflow secrets / vars)`)
		process.exit(2)
	end
	return v :: string
end

local function encode(v: any): string
	return serde.encode("json", v)
end

local function output(k: string, v: string)
	local path = process.env.GITHUB_OUTPUT
	if path and path ~= "" then
		local old = if fs.isFile(path) then fs.readFile(path) else ""
		fs.writeFile(path, old .. `{k}={v}\n`)
	end
end

-- One call with the retry rule (429 / 5xx). Returns (status, body).
local function call(r: EngineCloud.Request): (number, string)
	local attempt = 0
	local waited = 0
	while true do
		attempt += 1
		print(`engine_cloud: {EngineCloud.describe(r)} (try {attempt})`)
		local ok, res = pcall(net.request, {
			url = r.url,
			method = r.method :: any,
			headers = r.headers,
			body = r.body,
		})
		local status = if ok then (res :: any).statusCode else 0
		local body = if ok then (res :: any).body else tostring(res)
		if ok and status >= 200 and status < 300 then
			return status, body
		end
		local ra = if ok then ((res :: any).headers or {})["retry-after"] else nil
		local delay = EngineCloud.retryDelay(
			if status == 0 then 503 else status,
			ra,
			attempt,
			MAX_ATTEMPTS,
			waited,
			math.random()
		)
		print(`engine_cloud: HTTP {status}: {string.sub(body, 1, 400)}`)
		if not delay then
			return status, body
		end
		print(
			`engine_cloud: retrying in {string.format("%.1f", delay)} s (Retry-After {tostring(ra)}, {string.format(
				"%.0f",
				waited
			)} s waited)`
		)
		task.wait(delay)
		waited += delay
	end
end

local function upload(file: string): number
	local universe, place, key = env("ROBLOX_UNIVERSE_ID"), env("ROBLOX_PLACE_ID"), env("ROBLOX_API_KEY")
	local status, body = call(EngineCloud.uploadRequest(universe, place, key, fs.readFile(file)))
	if status < 200 or status >= 300 then
		print(
			`engine_cloud: upload refused, HTTP {status} (401 / 403 = the key's scopes or experience; see HUMAN.md)`
		)
		return 1
	end
	local v = serde.decode("json", body)
	local n = if type(v) == "table" then v.versionNumber else nil
	if type(n) ~= "number" then
		print("engine_cloud: upload answer has no versionNumber")
		return 1
	end
	print(`engine_cloud: Saved version {n}`)
	output("version", string.format("%d", n))
	return 0
end

local function run(version: string, scenario: string, seedText: string, dir: string): number
	local universe, place, key = env("ROBLOX_UNIVERSE_ID"), env("ROBLOX_PLACE_ID"), env("ROBLOX_API_KEY")
	local seed = tonumber(seedText)
	local t = if seed then EngineCloud.task(scenario, seed) else nil
	if not t or not string.match(version, "^%d+$") then
		print("engine_cloud: run <version> <known task id> <seed> <dir>")
		return 2
	end
	local live = if t.seconds then string.format(", %d s live", t.seconds) else ""
	print(`engine_cloud: task {t.id} = {t.scenario}, seed {t.seed}{live}`)
	fs.writeDir(dir)
	-- R-111: wait for this task's create slot (the workflow passes the build job's end as ENGINE_STAGGER_AT).
	local stamp = tonumber(process.env.ENGINE_STAGGER_AT or "")
	local index = EngineCloud.taskIndex(process.env.SCENARIOS or "", t.id)
	if stamp and index then
		local wait = EngineCloud.createAt(stamp, index) - os.time()
		print(`engine_cloud: create slot {index}: waiting {string.format("%.0f", math.max(wait, 0))} s`)
		if wait > 0 then
			task.wait(wait)
		end
	end
	local t0 = os.time()
	local status, body =
		call(EngineCloud.createTaskRequest(universe, place, version, key, scenario, seed, encode))
	if status < 200 or status >= 300 then
		print(`engine_cloud: create task refused, HTTP {status}`)
		return 1
	end
	local created = serde.decode("json", body)
	local path = if type(created) == "table" then created.path else nil
	if type(path) ~= "string" or not EngineCloud.taskPathOk(path, universe, place) then
		print(`engine_cloud: create answer has no task path for this place: {tostring(path)}`)
		return 1
	end
	print(`engine_cloud: task {path}`)
	local last, raw = created, body
	local n = 0
	while not EngineCloud.TERMINAL[tostring(last.state)] do
		n += 1
		task.wait(EngineCloud.pollDelay(n))
		local s, b = call(EngineCloud.pollRequest(path, key))
		if s < 200 or s >= 300 then
			print(`engine_cloud: poll failed, HTTP {s}`)
			return 1
		end
		raw = b
		last = serde.decode("json", b)
		print(`engine_cloud: state {tostring(last.state)} after {string.format("%.0f", os.time() - t0)} s`)
	end
	fs.writeFile(`{dir}/{scenario}.task.json`, raw)
	local ls, lb = call(EngineCloud.logsRequest(path, key))
	local logText = ""
	if ls >= 200 and ls < 300 then
		local logs = serde.decode("json", lb)
		local lines: { string } = {}
		for _, page in (if type(logs) == "table" then logs.luauExecutionSessionTaskLogs else nil) or {} do
			for _, m in page.messages or {} do
				table.insert(lines, tostring(m))
			end
		end
		logText = table.concat(lines, "\n")
	end
	fs.writeFile(`{dir}/{scenario}.log.txt`, logText)
	print(`--- task log ({scenario}) ---\n{logText}\n--- end log ---`)
	local verdict, why = EngineCloud.parseVerdict(last, #raw, t.scenario)
	local wall = os.time() - t0
	if not verdict then
		print(`engine_cloud: {scenario} FAIL: {why} (wall {string.format("%.0f", wall)} s)`)
		fs.writeFile(
			`{dir}/{scenario}.verdict.json`,
			encode({
				scenario = t.scenario,
				task = t.id,
				part = t.part,
				ok = false,
				summary = why,
				wallS = wall,
			})
		)
		return 1
	end
	fs.writeFile(
		`{dir}/{scenario}.verdict.json`,
		serde.encode("json", {
			scenario = t.scenario,
			task = t.id,
			part = t.part,
			ok = verdict.ok,
			summary = verdict.summary,
			data = verdict.data,
			wallS = wall,
		}, true)
	)
	print(
		`engine_cloud: {scenario} {if verdict.ok then "PASS" else "FAIL"}: {verdict.summary} (wall {string.format(
			"%.0f",
			wall
		)} s)`
	)
	return if verdict.ok then 0 else 1
end

local a = process.args
if a[1] == "upload" and a[2] then
	process.exit(upload(a[2]))
elseif a[1] == "run" and a[5] then
	process.exit(run(a[2], a[3], a[4], a[5]))
else
	print("usage: engine_cloud upload <place.rbxlx> | run <version> <task> <seed> <dir>")
	process.exit(2)
end
