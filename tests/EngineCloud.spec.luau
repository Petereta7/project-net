--!strict
-- T-114: the pure parts of the engine tests (tests/EngineCloud): request builders, retry / backoff, verdict parse,
-- scenario registry, scratch branch + dispatch, the engine-test project, and "the key never reaches a printed line".

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local EngineCloud = require("./EngineCloud")
local expect = require("./expect")

local KEY = "TEST-KEY-ab12cd34ef56-never-print-me"
local U, P = "1234567", "7654321"

local function encode(v: any): string
	return serde.encode("json", v)
end

local function task(state: string, results: any?, err: any?): any
	return { state = state, output = if results ~= nil then { results = results } else nil, error = err }
end

return function(test)
	test("upload: Saved version of the test place, rbxlx body, key only in the header", function()
		local r = EngineCloud.uploadRequest(U, P, KEY, "<roblox/>")
		expect.equal(
			r.url,
			"https://apis.roblox.com/universes/v1/1234567/places/7654321/versions?versionType=Saved"
		)
		expect.equal(r.method, "POST")
		expect.equal(r.headers["x-api-key"], KEY)
		expect.equal(r.headers["Content-Type"], "application/xml")
		expect.equal(r.body, "<roblox/>")
		expect.truthy(string.find(r.url, "Published", 1, true) == nil, "never Published")
		expect.throws(function()
			EngineCloud.uploadRequest("12a", P, KEY, "")
		end)
		expect.throws(function()
			EngineCloud.uploadRequest(U, P, "", "")
		end)
	end)

	test("create task: versioned URL, script + timeout body, unknown scenario refused", function()
		local r = EngineCloud.createTaskRequest(U, P, "42", KEY, "probe", 7, encode)
		expect.equal(
			r.url,
			"https://apis.roblox.com/cloud/v2/universes/1234567/places/7654321/versions/42/luau-execution-session-tasks"
		)
		expect.equal(r.method, "POST")
		expect.equal(r.headers["Content-Type"], "application/json")
		local b = serde.decode("json", r.body :: string)
		expect.equal(b.timeout, "120s")
		expect.equal(b.script, EngineCloud.taskScript("probe", 7))
		expect.truthy(string.find(r.body :: string, KEY, 1, true) == nil, "key not in the body")
		expect.throws(function()
			EngineCloud.createTaskRequest(U, P, "42", KEY, "nope", 1, encode)
		end)
		expect.throws(function()
			EngineCloud.createTaskRequest(U, P, "v42", KEY, "probe", 1, encode)
		end)
	end)

	test("task script: sets NetEngineTest before requiring the runner, seed is a whole number", function()
		local s = EngineCloud.taskScript("probe", 12)
		local set = string.find(s, 'SetAttribute("NetEngineTest", true)', 1, true)
		local req = string.find(s, "Runner", 1, true)
		expect.truthy(set and req and set < req, "attribute first")
		expect.truthy(string.find(s, 'Runner.run("probe", { seed = 12 })', 1, true) ~= nil, s)
		expect.throws(function()
			EngineCloud.taskScript("probe", 1.5)
		end)
		expect.throws(function()
			EngineCloud.taskScript('probe") os.exit() ("', 1)
		end)
	end)

	test("poll / logs URLs come from a task path of this place only", function()
		local path = "universes/1234567/places/7654321/versions/42/luau-execution-sessions/ab-12_c/tasks/9f-x"
		expect.truthy(EngineCloud.taskPathOk(path, U, P))
		expect.equal(EngineCloud.pollRequest(path, KEY).url, "https://apis.roblox.com/cloud/v2/" .. path)
		expect.equal(EngineCloud.pollRequest(path, KEY).method, "GET")
		expect.equal(
			EngineCloud.logsRequest(path, KEY).url,
			"https://apis.roblox.com/cloud/v2/" .. path .. "/logs?view=FLAT&maxPageSize=10000"
		)
		for _, bad in
			{
				"universes/999/places/7654321/versions/42/luau-execution-sessions/a/tasks/b",
				"universes/1234567/places/7654321/versions/42/luau-execution-sessions/a/tasks/b/../../x",
				"universes/1234567/places/7654321/luau-execution-sessions/a/tasks/b",
				"https://evil.example/universes/1234567/places/7654321/versions/42/luau-execution-sessions/a/tasks/b",
				"",
			}
		do
			expect.equal(EngineCloud.taskPathOk(bad, U, P), false, bad)
		end
	end)

	test("retry: 429 / 5xx back off (Retry-After or 2^n capped at 60), other codes never retry", function()
		expect.equal(EngineCloud.retryDelay(429, "7", 1, 6), 7)
		expect.equal(EngineCloud.retryDelay(429, "0", 1, 6), 1)
		expect.equal(EngineCloud.retryDelay(429, nil, 1, 6), 2)
		expect.equal(EngineCloud.retryDelay(429, nil, 3, 6), 8)
		expect.equal(EngineCloud.retryDelay(503, "junk", 2, 6), 4)
		expect.equal(EngineCloud.retryDelay(429, "9999", 2, 6), 4, "absurd Retry-After ignored")
		expect.equal(EngineCloud.retryDelay(429, "nan", 2, 6), 4)
		expect.equal(EngineCloud.retryDelay(500, nil, 9, 99), 60, "capped")
		expect.equal(EngineCloud.retryDelay(429, nil, 6, 6), nil, "attempts used up")
		for _, s in { 400, 401, 403, 404, 409 } do
			expect.equal(EngineCloud.retryDelay(s, "5", 1, 6), nil, tostring(s))
		end
		expect.equal(EngineCloud.pollDelay(1), 2)
		expect.equal(EngineCloud.pollDelay(2), 3)
		expect.equal(EngineCloud.pollDelay(30), 15)
	end)

	test("verdict: a COMPLETE task's results[1] for this scenario, everything else refused", function()
		local good = task("COMPLETE", { { scenario = "probe", ok = true, summary = "s", data = { x = 1 } } })
		local v, err = EngineCloud.parseVerdict(good, 100, "probe")
		expect.truthy(v, err)
		expect.equal((v :: any).ok, true)
		expect.equal((v :: any).data.x, 1)
		local cases: { { any } } = {
			{ task("FAILED", nil, { code = "SCRIPT_ERROR", message = "boom" }), 10, "SCRIPT_ERROR: boom" },
			{ task("CANCELLED"), 10, "CANCELLED" },
			{ task("PROCESSING"), 10, "PROCESSING" },
			{ task("COMPLETE", {}), 10, "no verdict" },
			{ { state = "COMPLETE" }, 10, "no verdict" },
			{ task("COMPLETE", { "just a string" }), 10, "no verdict" },
			{ task("COMPLETE", { { scenario = "probe", ok = "yes", summary = "s" } }), 10, "not a verdict" },
			{
				task("COMPLETE", { { scenario = "other", ok = true, summary = "s" } }),
				10,
				"expected 'probe'",
			},
			{ good, EngineCloud.MAX_RESULT_BYTES + 1, "over the 4 MB" },
			{ "not a table", 1, "not an object" },
		}
		for i, c in cases do
			local vv, why = EngineCloud.parseVerdict(c[1], c[2], "probe")
			expect.equal(vv, nil, `case {i}`)
			expect.truthy(why and string.find(why, c[3], 1, true), `case {i}: {why}`)
		end
	end)

	test("scenario registry: known names, no duplicates, at most 10, matrix JSON", function()
		local names: { [string]: boolean } = {}
		for _, s in EngineCloud.SCENARIOS do
			expect.equal(names[s.name], nil, "unique " .. s.name)
			names[s.name] = true
			expect.truthy(s.timeoutS > 0 and s.timeoutS <= EngineCloud.MAX_TASK_S, s.name)
			expect.truthy(string.match(s.name, "^[%w_]+$"), s.name)
		end
		local runner = fs.readFile("tests/engine/Runner.luau")
		for name in names do
			expect.truthy(string.find(runner, `{name} = "`, 1, true), `Runner knows {name}`)
		end
		-- T-114 part 2: the Runner's modules exist in tests/engine, and both lists hold the same names
		local runnerNames = 0
		for name, mod in string.gmatch(runner, '\n%s+([%w_]+) = "([%w_]+)"') do
			runnerNames += 1
			expect.truthy(names[name], `Runner's {name} is in EngineCloud.SCENARIOS`)
			expect.truthy(fs.isFile(`tests/engine/{mod}.luau`), `tests/engine/{mod}.luau`)
		end
		expect.equal(runnerNames, #EngineCloud.SCENARIOS)
		-- a post-check is one tools/engine_post knows; the workflow runs it after every task
		local post = fs.readFile("tools/engine_post.luau")
		for _, sc in EngineCloud.SCENARIOS do
			if sc.post then
				expect.truthy(
					string.find(post, `s.post ~= "{sc.post}"`, 1, true),
					`engine_post knows {sc.post}`
				)
			end
		end
		expect.truthy(
			string.find(
				fs.readFile(".github/workflows/engine-test.yml"),
				'lune run tools/engine_post "$SCENARIO" "$SEED" out',
				1,
				true
			),
			"the workflow runs the post-check"
		)
		expect.equal(
			EngineCloud.scenario("parity") and (EngineCloud.scenario("parity") :: any).post,
			"parity"
		)
		expect.equal(
			EngineCloud.scenario("leanblock") and (EngineCloud.scenario("leanblock") :: any).post,
			nil
		)
		local l = EngineCloud.parseScenarios(" probe ")
		expect.equal(l and #l, 1)
		expect.equal(select(2, EngineCloud.parseScenarios("probe,nope")), "unknown scenario 'nope'")
		expect.equal(select(2, EngineCloud.parseScenarios("probe,probe")), "scenario 'probe' listed twice")
		expect.equal(select(2, EngineCloud.parseScenarios(" , ")), "no scenarios")
		expect.equal(EngineCloud.matrixJson("probe"), '["probe"]')
		expect.equal(EngineCloud.matrixJson("x"), nil)
	end)

	test("scratch branch engine/<lane>/<sha>-<n> + dispatch argv", function()
		expect.equal(EngineCloud.laneOf("C:\\Users\\x\\project-net-c\\"), "c")
		expect.equal(EngineCloud.laneOf("/home/x/project-net-b"), "b")
		expect.equal(EngineCloud.laneOf("/home/x/project-net"), "a")
		expect.equal(EngineCloud.ghaBranch("c", "abc1234", ""), "engine/c/abc1234-1")
		local ls =
			"x\trefs/heads/engine/c/abc1234-1\ny\trefs/heads/engine/c/abc1234-3\nz\trefs/heads/engine/b/abc1234-9\n"
		expect.equal(EngineCloud.ghaBranch("c", "abc1234", ls), "engine/c/abc1234-4")
		expect.throws(function()
			EngineCloud.ghaBranch("d", "abc1234", "")
		end)
		local probe = EngineCloud.scenario("probe") :: EngineCloud.Scenario
		local a = EngineCloud.ghaDispatchArgs("engine/c/abc1234-1", { probe }, 3)
		expect.equal(
			table.concat(a, " "),
			"workflow run engine-test.yml --ref engine/c/abc1234-1 -f scenarios=probe -f seed=3"
		)
		-- ci.yml must not run on these scratch branches
		expect.truthy(string.find(fs.readFile(".github/workflows/ci.yml"), '- "engine/**"', 1, true))
	end)

	test("engine-test project = the game's project + ServerScriptService.EngineTest only", function()
		local game = serde.decode("json", fs.readFile("default.project.json"))
		local eng = serde.decode("json", fs.readFile("engine-test.project.json"))
		expect.equal(eng.tree.ServerScriptService.EngineTest["$path"], "tests/engine")
		eng.tree.ServerScriptService.EngineTest = nil
		eng.name = game.name
		expect.equal(serde.encode("json", eng), serde.encode("json", game), "same tree otherwise")
		expect.truthy(
			string.find(fs.readFile("default.project.json"), "tests", 1, true) == nil,
			"real build has no tests"
		)
	end)

	test("the key never reaches a printed line", function()
		-- describe() names the headers but never prints a value
		local path = "universes/1234567/places/7654321/versions/42/luau-execution-sessions/a/tasks/b"
		for _, r in
			{
				EngineCloud.uploadRequest(U, P, KEY, "x"),
				EngineCloud.createTaskRequest(U, P, "42", KEY, "probe", 1, encode),
				EngineCloud.pollRequest(path, KEY),
				EngineCloud.logsRequest(path, KEY),
			}
		do
			local d = EngineCloud.describe(r)
			expect.truthy(string.find(d, KEY, 1, true) == nil, d)
			expect.truthy(string.find(d, "x-api-key", 1, true), "header name shown")
		end
		-- the tools: no print / output line interpolates the key; the key is read in one place
		-- (T-114 part 2: engine_post never reads the key at all; its workflow step has no key in env)
		expect.truthy(
			string.find(fs.readFile("tools/engine_post.luau"), "ROBLOX_API_KEY", 1, true) == nil,
			"engine_post: no key"
		)
		for _, f in { "tools/engine_cloud.luau", "tools/engine_test.luau", "tools/engine_post.luau" } do
			for line in string.gmatch(fs.readFile(f), "[^\n]+") do
				if string.find(line, "print(", 1, true) or string.find(line, "output(", 1, true) then
					local l = string.lower(line)
					expect.truthy(
						string.find(l, "{key", 1, true) == nil and string.find(l, "api_key}", 1, true) == nil,
						`{f}: {line}`
					)
				end
			end
		end
		-- the workflow: the secret only in env: blocks, never in a run: / echo line
		local wf = fs.readFile(".github/workflows/engine-test.yml")
		for line in string.gmatch(wf, "[^\n]+") do
			if string.find(line, "secrets.ROBLOX_API_KEY", 1, true) then
				expect.truthy(
					string.match(line, "^%s+ROBLOX_API_KEY: %${{ secrets%.ROBLOX_API_KEY }}$"),
					line
				)
			end
			expect.truthy(string.find(line, "$ROBLOX_API_KEY", 1, true) == nil, line)
		end
		expect.truthy(string.find(wf, "pull_request", 1, true) == nil, "dispatch only")
		expect.truthy(string.find(wf, "\n  push:", 1, true) == nil, "dispatch only")
	end)
end
