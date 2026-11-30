--!strict
-- T-123 part 2: the failing tests in a `tests/run` log as a Markdown block for the CI job summary
-- ($GITHUB_STEP_SUMMARY), so a red main names its failing specs on the run page. ci.yml runs it when a test step fails.
-- Usage: lune run tools/ci_failures <log> <job title>
local fs = require("@lune/fs")
local process = require("@lune/process")
local CheckHost = require("../tests/CheckHost")

local path, title = process.args[1], process.args[2] or "tests"
if path == nil then
	print("usage: lune run tools/ci_failures <log> <job title>")
	process.exit(2)
end
local text = if fs.isFile(path :: string) then fs.readFile(path :: string) else ""
local failing = CheckHost.failingTests(text)
print(`### Failing tests: {title}`)
if #failing == 0 then
	print("No failing test lines in the log (the step failed before or outside the tests; see the job log).")
else
	for _, name in failing do
		print(`- \`{name}\``)
	end
end
