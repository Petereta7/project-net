--!strict
-- T-240 part 2: plays one tests/FakeStream scenario to stdout in real time, standing in for
-- `claude -p --output-format stream-json --verbose` in the coder loops' dry runs (coder-loop.ps1 -DryRun -FakeClaude <s>
-- -FakeKind <kind>), so the dry run goes through the same tee / live-file / iter_log path as a real call.
--   lune run tools/fake_claude <kind> <seconds> <session id>
local process = require("@lune/process")
local stdio = require("@lune/stdio")
local task = require("@lune/task")
local FakeStream = require("../tests/FakeStream")

local kind, seconds, sid = process.args[1], tonumber(process.args[2]), process.args[3]
if not kind or not seconds or not sid then
	print(
		"usage: lune run tools/fake_claude <"
			.. table.concat(FakeStream.KINDS, "|")
			.. "> <seconds> <session id>"
	)
	process.exit(2)
end
local start = os.time()
local steps, endAt = FakeStream.script(kind :: string, seconds :: number, sid :: string, start)
local t0 = os.clock()
local function waitUntil(at: number)
	local d = at - (os.clock() - t0)
	if d > 0 then
		task.wait(d)
	end
end
for _, step in steps do
	waitUntil(step.at)
	local line = FakeStream.text(step.line)
	if type(step.line) == "string" then
		stdio.ewrite(line .. "\n") -- stderr: the loop merges it into the stream file (2>&1)
	else
		stdio.write(line .. "\n")
	end
end
waitUntil(endAt)
process.exit(if kind == "crash" then 1 else 0)
