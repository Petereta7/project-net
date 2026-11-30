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

	test("R-107 registry: every task's planned wall <= 240 s, deadline = planned + 30 s <= 300 s", function()
		for _, sc in EngineCloud.SCENARIOS do
			expect.truthy(
				sc.plannedS > 0 and sc.plannedS <= EngineCloud.MAX_PLANNED_S,
				`{sc.name} planned {sc.plannedS}`
			)
			expect.equal(sc.timeoutS, sc.plannedS + EngineCloud.TIMEOUT_MARGIN_S, sc.name)
			expect.truthy(sc.timeoutS <= EngineCloud.MAX_TASK_S, sc.name)
			if sc.seconds then
				-- live play + 30 s for boot, spawn and the recorder dump fits the plan
				expect.truthy(
					sc.seconds + 30 <= sc.plannedS,
					`{sc.name} {sc.seconds} s live in {sc.plannedS} s`
				)
			end
		end
		expect.equal(EngineCloud.MAX_PLANNED_S, 240)
		expect.equal(EngineCloud.TIMEOUT_MARGIN_S, 30)
		-- the scenario's own clamp: no task asks for more live time than the scenario accepts (Parity clamps 20..200)
		local src = fs.readFile("tests/engine/Parity.luau")
		expect.truthy(
			string.find(src, "math.clamp(args.seconds, 20, 200) else 60", 1, true),
			"Parity default 60 s"
		)
		expect.truthy(string.find(src, "PROGRESS_S = 15", 1, true), "trail every 15 s of game time")
		-- Config is deep-frozen (a write throws on Roblox too): the part's seed goes through BotDebug "seed", which
		-- seeds the spawn's RNG and the recorder header; no engine scenario writes to Config
		expect.truthy(
			string.find(src, 'bot:Invoke("seed", ', 1, true),
			"Parity sets its seed through BotDebug"
		)
		for _, f in fs.readDir("tests/engine") do
			local text = fs.readFile(`tests/engine/{f}`)
			expect.equal(string.find(text, "Config%.[%w_.]+%s*=[^=]"), nil, `{f} writes to Config`)
		end
		local bs = fs.readFile("src/server/Services/BotService.luau")
		expect.truthy(
			string.find(bs, "rng = BotBrain.rng(botSeed())", 1, true),
			"spawn RNG from the seed override"
		)
		expect.truthy(string.find(bs, "seed = botSeed(),", 1, true), "header seed from the seed override")
		expect.truthy(string.find(bs, 'elseif op == "seed" then', 1, true), "BotDebug seed")
	end)

	test(
		"R-107 split plan: parity = 4 tasks x 60 s, seeds seed .. seed + 3, ids parity.1 .. parity.4",
		function()
			local par = EngineCloud.scenario("parity") :: EngineCloud.Scenario
			expect.equal(par.parts, 4)
			expect.equal(par.seconds, 60)
			local ts = EngineCloud.tasksOf(par, 7)
			expect.equal(#ts, 4)
			for k, t in ts do
				expect.equal(t.id, `parity.{k}`)
				expect.equal(t.scenario, "parity")
				expect.equal(t.part, k)
				expect.equal(t.seed, 7 + k - 1)
				expect.equal(t.seconds, 60)
				expect.equal(EngineCloud.task(t.id, 7) and (EngineCloud.task(t.id, 7) :: any).seed, t.seed)
				expect.truthy(
					string.find(
						EngineCloud.taskScript(t.id, 7),
						`Runner.run("parity", \{ seed = {6 + k}, part = {k}, seconds = 60 \})`,
						1,
						true
					),
					t.id
				)
				local b = serde.decode(
					"json",
					EngineCloud.createTaskRequest(U, P, "42", KEY, t.id, 7, encode).body :: string
				)
				expect.equal(b.timeout, "120s")
			end
			-- one-task scenarios keep their name and the base seed; a part number must match the scenario's shape
			local probe = EngineCloud.tasksOf(EngineCloud.scenario("probe") :: EngineCloud.Scenario, 7)
			expect.equal(#probe, 1)
			expect.equal(probe[1].id, "probe")
			expect.equal(probe[1].seed, 7)
			expect.equal(EngineCloud.task("parity", 7), nil, "a split scenario runs only as parts")
			expect.equal(EngineCloud.task("parity.0", 7), nil)
			expect.equal(EngineCloud.task("parity.5", 7), nil)
			expect.equal(EngineCloud.task("probe.1", 7), nil)
			expect.equal(EngineCloud.task("nope.1", 7), nil)
			expect.throws(function()
				EngineCloud.taskScript("parity", 7)
			end)
			-- the 10-incomplete-tasks limit counts tasks: parity is 4 of them
			local l = EngineCloud.parseScenarios("probe,parity,leanblock")
			expect.equal(l and #l, 3)
			local saved = EngineCloud.SCENARIOS
			local many = table.clone(saved)
			table.insert(
				many,
				{ name = "big", plannedS = 60, timeoutS = 90, about = "", parts = 7, seconds = 20 }
			)
			EngineCloud.SCENARIOS = many
			local ok, why = pcall(function()
				return select(2, EngineCloud.parseScenarios("parity,big"))
			end)
			EngineCloud.SCENARIOS = saved
			expect.equal(ok, true)
			expect.equal(why, "at most 10 tasks (10 incomplete tasks per place); these are 11")
		end
	)

	test("R-107 merge parts: ok only if every part is present and ok; logs + per-part seeds kept", function()
		local par = EngineCloud.scenario("parity") :: EngineCloud.Scenario
		local function part(ok: boolean, lines: { string }?, wall: number): any
			return {
				scenario = "parity",
				ok = ok,
				summary = if ok then "fine" else "bad",
				wallS = wall,
				data = { lines = lines },
			}
		end
		local m = EngineCloud.mergeParts(par, 5, {
			part(true, { "h1", "x" }, 80),
			part(true, { "h2" }, 95),
			part(true, { "h3" }, 70),
			part(true, { "h4" }, 88),
		})
		expect.equal(m.scenario, "parity")
		expect.equal(m.ok, true)
		expect.equal(m.summary, "4/4 parts ok")
		expect.equal(m.wallS, 95)
		expect.equal(#m.data.logs, 4)
		expect.equal(m.data.logs[1][2], "x")
		for k, p in m.data.parts do
			expect.equal(p.seed, 5 + k - 1)
		end
		-- a missing part (the task left no verdict) and a failed one: not ok, said which; the others' logs still merge
		local m2 = EngineCloud.mergeParts(
			par,
			5,
			{ [1] = part(true, { "h1" }, 80), [3] = part(false, nil, 120), [4] = part(true, { "h4" }, 60) }
		)
		expect.equal(m2.ok, false)
		expect.equal(m2.summary, "2/4 parts ok, no verdict from part 2")
		expect.equal(#m2.data.logs, 2)
		expect.equal(m2.data.parts[2].summary, "no verdict")
		expect.equal(m2.data.parts[3].ok, false)
		-- a missing part alone (the other three passed) is still not ok: the run didn't do what it planned
		local m3 = EngineCloud.mergeParts(
			par,
			5,
			{ [1] = part(true, { "h1" }, 80), [2] = part(true, { "h2" }, 80), [4] = part(true, { "h4" }, 80) }
		)
		expect.equal(m3.ok, false)
		expect.equal(m3.summary, "3/4 parts ok, no verdict from part 3")
		expect.throws(function()
			EngineCloud.mergeParts(EngineCloud.scenario("probe") :: EngineCloud.Scenario, 5, {})
		end)
		-- engine_post merges before its check and reads every part's file by task id
		local post = fs.readFile("tools/engine_post.luau")
		local mergeAt = string.find(post, "EngineCloud.mergeParts(s, seed, parts)", 1, true) :: number
		local checkAt = string.find(post, "local ok, summary, data = parity(v)", 1, true) :: number
		expect.truthy(mergeAt and checkAt and mergeAt < checkAt, "merge, then parity")
		expect.truthy(string.find(post, "EngineParity.merge(lives)", 1, true), "parity on the merged log")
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

	test(
		"retry: 5xx back off (Retry-After or 2^n capped at 60), 429 = max(Retry-After, backoff), others never",
		function()
			expect.equal(EngineCloud.retryDelay(429, "7", 1, 6), 7)
			expect.equal(EngineCloud.retryDelay(429, "0", 1, 6), 2, "429: the backoff is the floor")
			expect.equal(
				EngineCloud.retryDelay(429, "5", 4, 6),
				16,
				"429: a short Retry-After doesn't cut the backoff"
			)
			expect.equal(EngineCloud.retryDelay(503, "0", 1, 6), 1, "5xx path unchanged")
			expect.equal(EngineCloud.retryDelay(503, "7", 4, 6), 7, "5xx: Retry-After as before")
			expect.equal(EngineCloud.retryDelay(429, nil, 1, 6), 2)
			expect.equal(EngineCloud.retryDelay(429, nil, 3, 6), 8)
			expect.equal(EngineCloud.retryDelay(503, "junk", 2, 6), 4)
			expect.equal(EngineCloud.retryDelay(429, "9999", 2, 6), 4, "absurd Retry-After ignored")
			expect.equal(EngineCloud.retryDelay(429, "nan", 2, 6), 4)
			expect.equal(EngineCloud.retryDelay(500, nil, 9, 99), 60, "capped")
			expect.equal(EngineCloud.retryDelay(503, nil, 6, 6), nil, "5xx: attempts used up")
			expect.equal(EngineCloud.retryDelay(429, nil, 6, 6, 100), 60, "429: the try count doesn't end it")
			expect.equal(
				EngineCloud.retryDelay(429, nil, 9, 8, EngineCloud.RATE_GIVE_UP_S),
				nil,
				"429: time used up"
			)
			expect.equal(
				EngineCloud.retryDelay(429, nil, 1, 6, 0, 1),
				2 + EngineCloud.RATE_JITTER_S,
				"jitter on top"
			)
			expect.equal(
				EngineCloud.retryDelay(429, nil, 1, 6, 0, 7),
				2 + EngineCloud.RATE_JITTER_S,
				"jitter clamped"
			)
			for _, s in { 400, 401, 403, 404, 409 } do
				expect.equal(EngineCloud.retryDelay(s, "5", 1, 6), nil, tostring(s))
			end
			expect.equal(EngineCloud.pollDelay(1), 2)
			expect.equal(EngineCloud.pollDelay(2), 3)
			expect.equal(EngineCloud.pollDelay(30), 15)
		end
	)

	-- R-111: the 429 plan the way tools/engine_cloud's call() runs it, for a run of 429s that all say `retryAfter`.
	local function plan429(retryAfter: string?, rd: typeof(EngineCloud.retryDelay)): { number }
		local waits: { number } = {}
		local waited = 0
		for attempt = 1, 1000 do
			local d = rd(429, retryAfter, attempt, 8, waited, 0)
			if not d then
				break
			end
			table.insert(waits, d)
			waited += d
		end
		return waits
	end
	local function sumTo(w: { number }, n: number): number
		local t = 0
		for i = 1, math.min(n, #w) do
			t += w[i]
		end
		return t
	end

	test(
		"R-111: a run of 429s with Retry-After 5 waits past one 60 s window by try 5 and gives up after >= 240 s",
		function()
			for _, ra in { "5" :: string?, "1", "0", nil } do
				local w = plan429(ra, EngineCloud.retryDelay)
				local label = tostring(ra)
				expect.truthy(sumTo(w, 5) > 61, `{label}: 5 waits {sumTo(w, 5)} s`)
				local total = sumTo(w, #w)
				expect.truthy(total >= EngineCloud.RATE_GIVE_UP_S, `{label}: gave up after {total} s`)
				expect.truthy(
					total < EngineCloud.RATE_GIVE_UP_S + 61,
					`{label}: no more than one wait past the cap`
				)
				expect.truthy(#w + 1 > 8, `{label}: {#w + 1} tries, more than the old 8`)
			end
			-- run 46344588420: 7 waits x 5 s = 35 s, inside one window. The old rule (Retry-After alone, 8 tries) fails both.
			local function old(status: number, ra: string?, attempt: number, maxAttempts: number): number?
				if attempt >= maxAttempts then
					return nil
				end
				local n = if ra then tonumber(ra) else nil
				if n and n >= 0 and n <= 300 then
					return math.max(n, 1)
				end
				return math.min(2 ^ attempt, 60)
			end
			local w = plan429("5", old :: any)
			expect.truthy(
				sumTo(w, 5) <= 61 and sumTo(w, #w) < EngineCloud.RATE_GIVE_UP_S,
				"mutation: the old rule is caught"
			)
			-- mutation: give up on the try count again (8 tries) -> the time cap row fails.
			local function capped(
				status: number,
				ra: string?,
				attempt: number,
				m: number,
				waited: number?,
				j: number?
			): number?
				if attempt >= m then
					return nil
				end
				return EngineCloud.retryDelay(status, ra, attempt, m, waited, j)
			end
			local wc = plan429("5", capped :: any)
			expect.truthy(sumTo(wc, #wc) < EngineCloud.RATE_GIVE_UP_S, "mutation: a try-count cap is caught")
		end
	)

	test("R-111: the create stagger never puts more than 5 creates in a 60 s window", function()
		local combos = { "probe", "parity", "probe,parity,leanblock", "parity,leanblock", "probe,leanblock" }
		for _, text in combos do
			local m = EngineCloud.matrixJson(text) :: string
			local times: { number } = {}
			local ids: { string } = {}
			for id in string.gmatch(m, '"([^"]+)"') do
				local i = EngineCloud.taskIndex(text, id)
				expect.equal(i, #ids + 1, `{text}: {id} is matrix entry {#ids + 1}`)
				table.insert(ids, id)
				table.insert(times, EngineCloud.createAt(1000, i :: number))
			end
			expect.truthy(
				EngineCloud.maxCreatesPerMinute(times) <= EngineCloud.CREATES_PER_MIN,
				`{text}: {EngineCloud.maxCreatesPerMinute(times)} creates in one window`
			)
			expect.truthy(times[1] >= 1000 + 30, "the first create leaves time for the job's start-up")
		end
		-- any length up to the 10-task cap
		for n = 1, EngineCloud.MAX_PARALLEL do
			local times: { number } = {}
			for i = 1, n do
				table.insert(times, EngineCloud.createAt(0, i))
			end
			expect.truthy(EngineCloud.maxCreatesPerMinute(times) <= EngineCloud.CREATES_PER_MIN, `{n} tasks`)
		end
		expect.equal(
			EngineCloud.maxCreatesPerMinute({ 0, 0, 0, 0, 0, 0 }),
			6,
			"the window count sees a burst"
		)
		expect.equal(EngineCloud.maxCreatesPerMinute({ 0, 12, 24, 36, 48, 59.9 }), 6, "a 12 s gap is caught")
		expect.equal(EngineCloud.taskIndex("probe,parity", "nope"), nil)
		expect.equal(EngineCloud.taskIndex("bogus", "probe"), nil)
		-- the workflow hands the stamp + the scenario list to every task
		local wf = fs.readFile(".github/workflows/engine-test.yml")
		expect.truthy(
			string.find(wf, "ENGINE_STAGGER_AT: ${{ needs.build.outputs.stagger_at }}", 1, true),
			"stamp passed"
		)
		expect.truthy(string.find(wf, 'echo "at=$(date +%s)" >> "$GITHUB_OUTPUT"', 1, true), "stamp made")
		expect.truthy(string.find(wf, "SCENARIOS: ${{ inputs.scenarios }}", 1, true), "scenario list in env")
		local tool = fs.readFile("tools/engine_cloud.luau")
		expect.truthy(
			string.find(tool, "EngineCloud.createAt(stamp, index)", 1, true),
			"the tool waits for its slot"
		)
		expect.truthy(string.find(tool, "MAX_ATTEMPTS,%s+waited,"), "the tool passes the time waited")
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
		local wf = fs.readFile(".github/workflows/engine-test.yml")
		expect.truthy(
			string.find(wf, 'lune run tools/engine_post "$SCENARIO" "$SEED" out', 1, true),
			"the workflow runs the post-check"
		)
		-- R-107: the matrix is task ids, one task per entry; the post-check runs once per scenario after every task
		expect.truthy(
			string.find(wf, 'lune run tools/engine_cloud run "$VERSION" "$TASK" "$SEED" out', 1, true)
		)
		expect.truthy(string.find(wf, "needs: [build, scenario]", 1, true), "post waits for every task")
		local postAt = string.find(wf, "\n  post:\n", 1, true) :: number
		expect.truthy(
			postAt and (string.find(wf, "engine_post", 1, true) :: number) > postAt,
			"post-check in the post job"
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
		expect.equal(
			EngineCloud.matrixJson("probe,parity,leanblock"),
			'["probe","parity.1","parity.2","parity.3","parity.4","leanblock"]'
		)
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
