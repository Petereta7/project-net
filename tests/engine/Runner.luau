--!strict
-- T-114: the engine-test runner. Built only into engine-test.project.json (ServerScriptService.EngineTest), never the
-- real game. Everything here is a ModuleScript, so nothing runs unless a Luau Execution task requires it, and `run`
-- refuses unless the task script set Workspace attribute NetEngineTest first (tests/EngineCloud.taskScript does).
-- A scenario module returns `function(args) -> verdict` with verdict = { scenario, ok, summary, data } (JSON-able,
-- ≤ 4 MB). Every finding is also printed as it's measured, so a task that times out still leaves its logs.

local Runner = {}

-- name -> module (the same names as tests/EngineCloud.SCENARIOS; tests/EngineCloud.spec checks both lists agree)
local SCENARIOS: { [string]: string } = {
	probe = "Probe",
	parity = "Parity", -- T-114 part 2 (a)
	leanblock = "LeanBlock", -- T-114 part 2 (b)
}

function Runner.run(name: string, args: { [string]: any }?): { [string]: any }
	if workspace:GetAttribute("NetEngineTest") ~= true then
		error(
			"EngineTest.Runner: NetEngineTest is not set (engine tests run only from an engine-test task)",
			0
		)
	end
	local moduleName = SCENARIOS[name]
	if not moduleName then
		return { scenario = name, ok = false, summary = `unknown scenario '{name}'`, data = {} }
	end
	print(`[ENGINE] scenario {name} start`)
	local fn = require(script.Parent:WaitForChild(moduleName)) :: any
	local ok, verdict = pcall(fn, args or {})
	if not ok then
		print(`[ENGINE] scenario {name} error: {verdict}`)
		return { scenario = name, ok = false, summary = `error: {verdict}`, data = {} }
	end
	verdict.scenario = name
	print(`[ENGINE] scenario {name} {if verdict.ok then "PASS" else "FAIL"}: {verdict.summary}`)
	return verdict
end

return Runner
