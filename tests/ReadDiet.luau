--!strict
-- T-175 (plan U2 / U3): the coder reading diet and the hot-file size warning.
--
-- Step 3 of tools/coder-prompt.md reads: TASKS.md down to its first `---` line, REVIEWS.md (open items; the Architect
-- splits closed ones out), the newest ANSWERS entries (newest first in the file), the last STATUS_TAIL lines of the
-- lane's STATUS file and the last CLAIMS_TAIL lines of each CLAIMS-*.md. `diet` measures those bytes against
-- DIET_LIMIT (the task's acceptance: <= 100 KB, plus the picked item's own section and the answers it cites, which vary).
-- `sizeLines` is check_all's gate line: a WARN (never a failure) when the TASKS header, REVIEWS or STATE is over its
-- limit. KB = 1024 bytes. Pure: text in, numbers / lines out (tools/read_diet and tools/check_all do the IO).

local ReadDiet = {}

local KB = 1024
ReadDiet.KB = KB
ReadDiet.LIMITS = { tasksHeader = 20 * KB, reviews = 30 * KB, state = 15 * KB }
ReadDiet.DIET_LIMIT = 100 * KB
ReadDiet.STATUS_TAIL = 150
ReadDiet.CLAIMS_TAIL = 15
ReadDiet.ANSWERS_NEWEST = 5

-- TASKS.md up to (not including) the first line that is exactly `---` (trailing spaces / CR allowed); the whole text
-- when there is none.
function ReadDiet.tasksHeader(text: string): string
	local pos = 1
	while pos <= #text do
		local nl = string.find(text, "\n", pos, true)
		local stop = if nl then nl - 1 else #text
		local line = string.sub(text, pos, stop)
		if string.match(line, "^%-%-%-%s*$") then
			return string.sub(text, 1, pos - 1)
		end
		if not nl then
			break
		end
		pos = nl + 1
	end
	return text
end

-- the last n lines of text (a trailing newline doesn't count as an extra empty line), as read by `tail -n`
function ReadDiet.tailLines(text: string, n: number): string
	if n <= 0 or text == "" then
		return ""
	end
	local body = if string.sub(text, -1) == "\n" then string.sub(text, 1, -2) else text
	local lines = string.split(body, "\n")
	if #lines <= n then
		return text
	end
	return table.concat(lines, "\n", #lines - n + 1) .. "\n"
end

-- ANSWERS.md is newest first: everything before the (n + 1)-th `### ` heading.
function ReadDiet.newestEntries(text: string, n: number): string
	local count = 0
	local pos = 1
	while pos <= #text do
		local nl = string.find(text, "\n", pos, true)
		if string.sub(text, pos, pos + 3) == "### " then
			count += 1
			if count > n then
				return string.sub(text, 1, pos - 1)
			end
		end
		if not nl then
			break
		end
		pos = nl + 1
	end
	return text
end

local function kb(bytes: number): string
	return string.format("%.1f KB", bytes / KB)
end
ReadDiet.kbText = kb

export type Sizes = { tasksHeader: number, reviews: number, state: number }

local ORDER = {
	{ key = "tasksHeader", label = "TASKS header" },
	{ key = "reviews", label = "REVIEWS" },
	{ key = "state", label = "STATE" },
}

-- check_all's gate: one summary line, then one WARN line per file over its limit. Returns (lines, anyWarn).
function ReadDiet.sizeLines(sizes: Sizes): ({ string }, boolean)
	local parts = {}
	local warns = {}
	for _, o in ORDER do
		local bytes = (sizes :: any)[o.key] :: number
		local limit = (ReadDiet.LIMITS :: any)[o.key] :: number
		table.insert(parts, `{o.label} {kb(bytes)} / {limit // KB}`)
		if bytes > limit then
			table.insert(
				warns,
				`[check_all] WARN coord size: {o.label} {kb(bytes)} > {limit // KB} KB (Architect: trim / archive; T-175)`
			)
		end
	end
	local lines = { `[check_all] coord sizes: {table.concat(parts, ", ")} KB (tests/ReadDiet)` }
	for _, w in warns do
		table.insert(lines, w)
	end
	return lines, #warns > 0
end

export type Texts = {
	tasks: string,
	reviews: string,
	answers: string,
	status: string, -- the lane's own STATUS-<lane>.md
	claims: { [string]: string }, -- "CLAIMS-A.md" -> text
}
export type Row = { name: string, bytes: number }

-- what step 3 reads, file by file (the item's own TASKS section and its cited answers come on top).
function ReadDiet.diet(t: Texts): ({ Row }, number)
	local rows: { Row } = {
		{ name = "TASKS.md to the first ---", bytes = #ReadDiet.tasksHeader(t.tasks) },
		{ name = "REVIEWS.md", bytes = #t.reviews },
		{
			name = `ANSWERS.md newest {ReadDiet.ANSWERS_NEWEST}`,
			bytes = #ReadDiet.newestEntries(t.answers, ReadDiet.ANSWERS_NEWEST),
		},
		{
			name = `STATUS tail {ReadDiet.STATUS_TAIL} lines`,
			bytes = #ReadDiet.tailLines(t.status, ReadDiet.STATUS_TAIL),
		},
	}
	local names = {}
	for name in t.claims do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in names do
		table.insert(rows, {
			name = `{name} last {ReadDiet.CLAIMS_TAIL} lines`,
			bytes = #ReadDiet.tailLines(t.claims[name], ReadDiet.CLAIMS_TAIL),
		})
	end
	local total = 0
	for _, r in rows do
		total += r.bytes
	end
	return rows, total
end

return ReadDiet
