--!strict
-- T-114: the coders' entry to engine tests on Roblox's servers (.github/workflows/engine-test.yml).
--
--   lune run tools/engine_test --gha probe[,b,...] [--seed N]
--       pushes the working tree (tracked files) to a scratch branch engine/<lane>/<sha>-<n> (T-112's path), dispatches
--       engine-test.yml on it, watches the run, downloads engine-verdicts into .cache/engine/<sha>/<n>, prints
--       PASS / FAIL per scenario + the wall time, deletes the branch. Needs `gh` logged in. The key never touches
--       this machine: it's a GitHub Actions secret the workflow reads.
--   lune run tools/engine_test --matrix probe,b      (the workflow's plan step) prints `matrix=["probe","b"]`
--   lune run tools/engine_test --list                the scenario registry

local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local task = require("@lune/task")
local EngineCloud = require("../tests/EngineCloud")

local function git(args: { string }): string?
	local r = process.exec("git", args)
	return if r.ok then (string.gsub(r.stdout, "%s+$", "")) else nil
end

local function gh(args: { string }): (boolean, string, string)
	local ok, r = pcall(process.exec, "gh", args)
	if not ok then
		return false, "", tostring(r)
	end
	return r.ok, r.stdout, r.stderr
end

local function runGha(list: { EngineCloud.Scenario }, seed: number): number
	local t0 = os.time()
	if not (gh({ "auth", "status" })) then
		print(
			"engine_test: --gha needs the GitHub CLI installed and logged in: run `gh auth login` (HUMAN.md)"
		)
		return 2
	end
	local head = git({ "rev-parse", "HEAD" }) or ""
	local stash = git({ "stash", "create", "T-114 engine_test --gha working tree" })
	local commit = if stash and stash ~= "" then stash else head
	local sha = string.sub(commit, 1, 7)
	if commit ~= head then
		print(`engine_test: the working tree has uncommitted changes; the test runs them as {sha}`)
	end
	local untracked = git({ "ls-files", "--others", "--exclude-standard", "src", "tests", "tools" })
	if untracked and untracked ~= "" then
		print("engine_test: WARNING: untracked files are NOT part of the run (git add them): " .. untracked)
	end
	local lane = EngineCloud.laneOf(process.cwd)
	local ls = git({ "ls-remote", "origin", `refs/heads/engine/{lane}/{sha}-*` }) or ""
	local branch = EngineCloud.ghaBranch(lane, sha, ls)
	local pushed = process.exec("git", { "push", "-q", "origin", `{commit}:refs/heads/{branch}` })
	if not pushed.ok then
		print(`engine_test: could not push {branch}: {pushed.stderr}`)
		return 1
	end
	print(`engine_test: pushed {sha} to {branch}; dispatching {EngineCloud.WORKFLOW}`)
	local function body(): number
		local okd, _, errd = gh(EngineCloud.ghaDispatchArgs(branch, list, seed))
		if not okd then
			print(`engine_test: gh workflow run failed: {errd}`)
			return 1
		end
		local runId: string? = nil
		for _ = 1, 40 do
			task.wait(3)
			local okl, out = gh({
				"run",
				"list",
				"--workflow",
				EngineCloud.WORKFLOW,
				"--branch",
				branch,
				"--event",
				"workflow_dispatch",
				"--limit",
				"1",
				"--json",
				"databaseId",
				"--jq",
				".[0].databaseId // empty",
			})
			local id = string.match(out, "%d+")
			if okl and id then
				runId = id
				break
			end
		end
		if not runId then
			print(`engine_test: no run of {EngineCloud.WORKFLOW} appeared on {branch} within 2 min`)
			return 1
		end
		print(`engine_test: run {runId}: watching (gh run watch)`)
		local okw = gh({ "run", "watch", runId, "--exit-status", "--interval", "15" })
		local dir = `.cache/engine/{sha}/{runId}`
		fs.writeDir(dir)
		local okdl, _, errdl = gh({ "run", "download", runId, "-n", "engine-verdicts", "-D", dir })
		if not okdl then
			print(`engine_test: run {runId}: could not download engine-verdicts: {errdl}`)
		end
		local allOk = okw and okdl
		for _, s in list do
			local f = `{dir}/{s.name}.verdict.json`
			if fs.isFile(f) then
				local v = serde.decode("json", fs.readFile(f))
				print(`engine_test: {s.name}: {if v.ok then "PASS" else "FAIL"}: {v.summary}`)
				allOk = allOk and v.ok == true
			else
				print(`engine_test: {s.name}: FAIL: no verdict`)
				allOk = false
			end
		end
		print(
			`engine_test: run {runId} {if allOk then "PASS" else "FAIL"}, wall {os.time() - t0} s (dispatch to download); files in {dir}`
		)
		return if allOk then 0 else 1
	end
	local ok, code = pcall(body)
	local del = process.exec("git", { "push", "-q", "origin", "--delete", branch })
	if not del.ok then
		print(`engine_test: could not delete {branch}: {del.stderr}`)
	end
	if not ok then
		error(code, 0)
	end
	return code
end

local a = process.args
if a[1] == "--matrix" and a[2] then
	local m, err = EngineCloud.matrixJson(a[2])
	if not m then
		print(`engine_test: {err}`)
		process.exit(2)
		return
	end
	print(`matrix={m}`)
	process.exit(0)
elseif a[1] == "--list" then
	for _, s in EngineCloud.SCENARIOS do
		print(`{s.name}  ({s.timeoutS} s)  {s.about}`)
	end
	process.exit(0)
elseif a[1] == "--gha" and a[2] then
	local list, err = EngineCloud.parseScenarios(a[2])
	local seed = 1
	if a[3] == "--seed" then
		seed = tonumber(a[4]) or -1
	end
	if not list or seed < 0 or seed ~= math.floor(seed) then
		print(`engine_test: {err or "--seed must be a whole number"}`)
		process.exit(2)
		return
	end
	process.exit(runGha(list, seed))
else
	print("usage: engine_test --gha <scenarios> [--seed N] | --matrix <scenarios> | --list")
	process.exit(2)
end
