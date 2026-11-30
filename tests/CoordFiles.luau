--!strict
-- T-123 part 1: the per-lane coordination files. Pure helpers for tools/coord_split (the one-time split of the old
-- coord/coder/STATUS.md / CLAIMS.md / QUESTIONS.md) and the lint that keeps `STATUS-<lane>.md` to its own lane.
--
-- A STATUS-<lane> file has two sections:
--   `## Seed (T-123 part 1)`  the lane's newest entry for every item still open, copied verbatim from the archive.
--                             An old heading that names a Coder must name this lane (headings from before the
--                             two-coder split name none; they are Coder A's).
--   `## Entries`              new entries. Every `### ` heading ends with `(Coder <lane>)`.

local CoordFiles = {}

export type Entry = { heading: string, text: string }

CoordFiles.SEED_MARK = "## Seed (T-123 part 1)"
CoordFiles.ENTRIES_MARK = "## Entries"

local function trimRight(s: string): string
	return (string.gsub(s, "%s+$", ""))
end

-- Splits a markdown file into its preamble (everything before the first `### ` heading) and its `### ` entries.
-- An entry runs to the next `### ` or `## ` heading; the text keeps its own lines verbatim (no trailing blank lines).
function CoordFiles.entries(text: string): (string, { Entry })
	local lines = string.split(string.gsub(text, "\r\n", "\n"), "\n")
	local preamble = {}
	local list: { Entry } = {}
	local cur: { string }? = nil
	local function close()
		if cur then
			table.insert(list, { heading = cur[1], text = trimRight(table.concat(cur, "\n")) })
			cur = nil
		end
	end
	for _, line in lines do
		if string.sub(line, 1, 4) == "### " then
			close()
			cur = { line }
		elseif string.sub(line, 1, 3) == "## " then
			close()
			table.insert(preamble, line)
		elseif cur then
			table.insert(cur, line)
		else
			table.insert(preamble, line)
		end
	end
	close()
	return trimRight(table.concat(preamble, "\n")), list
end

-- The lane a heading names: the first `Coder A|B|C` in it. nil = none (an entry from before the two-coder split).
function CoordFiles.headingLane(heading: string): string?
	return string.match(heading, "Coder ([ABC])%f[^%w]")
end

-- The item IDs (T- / R- / X-###) a STATUS heading reports on: the ones before its first " — ", " @ " or ":".
-- "### R-150 + R-151 — FIXED" → { R-150, R-151 }; "### T-102 part 2 (wiring, A-076) — DONE" → { T-102 }.
function CoordFiles.headingIds(heading: string): { string }
	local h = string.gsub(heading, "^###%s*", "")
	local cut = #h + 1
	for _, sep in { " — ", " @ ", ":" } do
		local s = string.find(h, sep, 1, true)
		if s and s < cut then
			cut = s
		end
	end
	local ids = {}
	local seen = {}
	for id in string.gmatch(string.sub(h, 1, cut - 1), "%f[%w]([TRX]%-%d%d%d)%f[^%w]") do
		if not seen[id] then
			seen[id] = true
			table.insert(ids, id)
		end
	end
	return ids
end

-- The IDs of every `### ` heading in a TASKS / REVIEWS file (the open items once the finished ones are archived),
-- plus every `### X-### — OPEN` request in RUN_REQUESTS.
function CoordFiles.openIds(tasks: string, reviews: string, runRequests: string): { [string]: boolean }
	local set = {}
	for _, text in { tasks, reviews } do
		for line in string.gmatch(text, "[^\r\n]+") do
			local id = string.match(line, "^### ([TR]%-%d%d%d)%f[^%w]")
			if id then
				set[id] = true
			end
		end
	end
	for line in string.gmatch(runRequests, "[^\r\n]+") do
		local id = string.match(line, "^### (X%-%d%d%d) — OPEN")
		if id then
			set[id] = true
		end
	end
	return set
end

-- The lane's seed: for every open ID, the lane's newest entry whose heading reports on it. One entry can serve
-- several IDs; the result keeps the old file's order. A heading with no Coder counts as lane A.
function CoordFiles.seed(list: { Entry }, open: { [string]: boolean }, lane: string): { Entry }
	local newest: { [string]: number } = {}
	for i, e in list do
		if (CoordFiles.headingLane(e.heading) or "A") == lane then
			for _, id in CoordFiles.headingIds(e.heading) do
				if open[id] then
					newest[id] = i
				end
			end
		end
	end
	local keep = {}
	for _, i in newest do
		keep[i] = true
	end
	local out = {}
	for i, e in list do
		if keep[i] then
			table.insert(out, e)
		end
	end
	return out
end

-- Problems in a STATUS-<lane> file ({} = clean): a seed heading that names another lane, a new entry whose heading
-- doesn't end with `(Coder <lane>)`, or a missing / misplaced section mark.
function CoordFiles.lintStatus(text: string, lane: string): { string }
	local problems = {}
	local section = "preamble"
	for line in string.gmatch(string.gsub(text, "\r\n", "\n") .. "\n", "([^\n]*)\n") do
		if line == CoordFiles.SEED_MARK then
			if section ~= "preamble" then
				table.insert(problems, "seed mark after the entries")
			end
			section = "seed"
		elseif line == CoordFiles.ENTRIES_MARK then
			section = "entries"
		elseif string.sub(line, 1, 4) == "### " then
			local named = CoordFiles.headingLane(line)
			if section == "entries" then
				if not string.match(trimRight(line), `%(Coder {lane}%)$`) then
					table.insert(problems, `heading doesn't end with (Coder {lane}): {line}`)
				end
			elseif section == "seed" then
				if named and named ~= lane then
					table.insert(problems, `seed heading of lane {named}: {line}`)
				end
			else
				table.insert(problems, `heading before the section marks: {line}`)
			end
		end
	end
	if section ~= "entries" then
		table.insert(problems, `no {CoordFiles.ENTRIES_MARK} section`)
	end
	return problems
end

-- Every Q-### an answer heading cites (`### A-0xx (re Q-012, ...)`), over the given ANSWERS texts.
function CoordFiles.answeredQs(answerTexts: { string }): { [string]: boolean }
	local set = {}
	for _, text in answerTexts do
		for line in string.gmatch(text, "[^\r\n]+") do
			if string.match(line, "^### A%-%d") then
				for q in string.gmatch(line, "%f[%w](Q%-%d%d%d)%f[^%w]") do
					set[q] = true
				end
			end
		end
	end
	return set
end

-- Splits QUESTIONS entries into the open ones (kept) and the answered ones (archived), order kept. An entry whose
-- heading holds no Q-### stays open.
function CoordFiles.splitQuestions(list: { Entry }, answered: { [string]: boolean }): ({ Entry }, { Entry })
	local keep, move = {}, {}
	for _, e in list do
		local q = string.match(e.heading, "^### (Q%-%d%d%d)%f[^%w]")
		if q and answered[q] then
			table.insert(move, e)
		else
			table.insert(keep, e)
		end
	end
	return keep, move
end

-- The lane's unreleased claim line (the last `claimed by <lane> @` line whose item no later line releases), or nil.
function CoordFiles.openClaimLine(claimsText: string, lane: string): string?
	local open: string? = nil
	local item: string? = nil
	for line in string.gmatch(claimsText, "[^\r\n]+") do
		if string.find(line, `claim released by {lane}`, 1, true) then
			local released = string.match(line, "^(.-)%s+claim released by") or ""
			if item and string.sub(item, 1, #released) == released then
				open, item = nil, nil
			end
		elseif string.find(line, `claimed by {lane} @`, 1, true) then
			local before = string.match(line, "^(.-)%s+claimed by") or ""
			item = string.match(before, "^(.-)%s+%(") or before
			open = line
		end
	end
	return open
end

function CoordFiles.join(list: { Entry }): string
	local parts = {}
	for _, e in list do
		table.insert(parts, e.text)
	end
	return table.concat(parts, "\n\n")
end

return CoordFiles
