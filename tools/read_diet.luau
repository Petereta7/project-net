--!strict
-- T-175: prints what tools/coder-prompt.md step 3 reads for a lane, file by file, against the 100 KB diet
-- (tests/ReadDiet), then check_all's coord size line. The picked item's own TASKS section and the answers it cites
-- come on top and aren't counted. Always exits 0 (a report, not a check).
--
-- Usage (repo root): lune run tools/read_diet [A|B|C]   (default C)
local fs = require("@lune/fs")
local process = require("@lune/process")
local ReadDiet = require("../tests/ReadDiet")

local lane = process.args[1] or "C"
if not (lane == "A" or lane == "B" or lane == "C") then
	print("usage: lune run tools/read_diet [A|B|C]")
	process.exit(2)
end

local function read(path: string): string
	return if fs.isFile(path) then fs.readFile(path) else ""
end

local claims = {}
for _, l in { "A", "B", "C" } do
	claims[`CLAIMS-{l}.md`] = read(`coord/coder/CLAIMS-{l}.md`)
end
local tasks = read("coord/architect/TASKS.md")
local reviews = read("coord/architect/REVIEWS.md")
local rows, total = ReadDiet.diet({
	tasks = tasks,
	reviews = reviews,
	answers = read("coord/architect/ANSWERS.md"),
	status = read(`coord/coder/STATUS-{lane}.md`),
	claims = claims,
})
print(`read_diet: lane {lane}, step 3 of tools/coder-prompt.md`)
for _, r in rows do
	print(string.format("  %-32s %9d B  %s", r.name, r.bytes, ReadDiet.kbText(r.bytes)))
end
local verdict = if total <= ReadDiet.DIET_LIMIT then "within" else "OVER"
print(
	string.format(
		"  %-32s %9d B  %s (%s the %d KB diet)",
		"total",
		total,
		ReadDiet.kbText(total),
		verdict,
		ReadDiet.DIET_LIMIT // ReadDiet.KB
	)
)
local lines = ReadDiet.sizeLines({
	tasksHeader = #ReadDiet.tasksHeader(tasks),
	reviews = #reviews,
	state = #read("coord/architect/STATE.md"),
})
for _, l in lines do
	print(l)
end
