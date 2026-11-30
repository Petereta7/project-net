--!strict
-- T-123 part 1: the one-time split of the Coders' coordination files (kept for the record and for a re-run).
--     lune run tools/coord_split
-- Run after the `git mv` of STATUS.md / CLAIMS.md / RUN_RESULTS.md into coord/coder/archive/. Reads the archived
-- STATUS / CLAIMS and the live TASKS / REVIEWS / RUN_REQUESTS / ANSWERS, then writes:
--   coord/coder/STATUS-<lane>.md   seed: the lane's newest entry for every open item (verbatim), then `## Entries`
--   coord/coder/CLAIMS-<lane>.md   the lane's unreleased claim line, if any
--   coord/coder/QUESTIONS.md       the open questions; answered ones appended to archive/QUESTIONS-answered.md
-- Pure logic in tests/CoordFiles.luau.

local fs = require("@lune/fs")
local CoordFiles = require("../tests/CoordFiles")

local ARCHIVE = "coord/coder/archive"
local STATUS_OLD = `{ARCHIVE}/STATUS-to-2026-11-30.md`
local CLAIMS_OLD = `{ARCHIVE}/CLAIMS-to-2026-11-30.md`

local function read(path: string): string
	return (string.gsub(fs.readFile(path), "\r\n", "\n"))
end

local open = CoordFiles.openIds(
	read("coord/architect/TASKS.md"),
	read("coord/architect/REVIEWS.md"),
	read("coord/architect/RUN_REQUESTS.md")
)
local _, statusList = CoordFiles.entries(read(STATUS_OLD))
local claims = read(CLAIMS_OLD)

for _, lane in { "A", "B", "C" } do
	local seed = CoordFiles.seed(statusList, open, lane)
	local body = table.concat({
		`# Coder {lane} status reports`,
		"",
		`> Owner: **Coder {lane}** only (T-123 part 1; the other lanes have their own STATUS-<lane>.md). Append newest at the`,
		"> bottom of `## Entries`, **in the same commit as the code** (no sha follow-ups). Heading ends with the lane:",
		">",
		"> ```",
		`> ### T-### — DONE (Coder {lane})       (or: R-### — FIXED (Coder {lane}), T-### — BLOCKED on Q-### (Coder {lane}))`,
		"> - Checks: check_all result lines | CI | Studio playtest ✓/skipped (why)",
		"> - What changed: ...",
		"> - Notes for Architect: ...",
		"> ```",
		">",
		`> History before 2026-11-30 14:50: \`{STATUS_OLD}\` (grep it by ID, never read it whole).`,
		"> tests/CoordFiles.spec lints this file (every heading names this lane).",
		"",
		CoordFiles.SEED_MARK,
		"",
		`> This lane's newest entry for every item still open in TASKS / REVIEWS / RUN_REQUESTS on 2026-11-30, verbatim.`,
		"",
		CoordFiles.join(seed),
		"",
		CoordFiles.ENTRIES_MARK,
		"",
	}, "\n")
	fs.writeFile(`coord/coder/STATUS-{lane}.md`, body)
	local line = CoordFiles.openClaimLine(claims, lane)
	fs.writeFile(
		`coord/coder/CLAIMS-{lane}.md`,
		table.concat({
			`# Coder {lane} claims (PROTOCOL.md → "Two Coders"; T-123 part 1)`,
			"",
			`> Append-only, **Coder {lane} only**. Read all three CLAIMS-<lane>.md before picking. Before starting a task, append`,
			"> one line, commit and push **just that line**; if the push is rejected, `git pull --rebase`, re-read the three files",
			"> and pick again. A claim is released by the task's STATUS entry (DONE / BLOCKED) or after 90 min without a commit",
			"> from that Coder.",
			">",
			`> Format: \`T-### claimed by {lane} @ YYYY-MM-DD HH:MM PST\`. History: \`{CLAIMS_OLD}\` (grep only).`,
			"",
			if line then line .. "\n" else "",
		}, "\n")
	)
	print(`[coord_split] lane {lane}: {#seed} seed entries; claim: {line or "none"}`)
end

local answerTexts = { read("coord/architect/ANSWERS.md") }
for _, name in fs.readDir("coord/architect/archive") do
	if string.match(name, "^ANSWERS") then
		table.insert(answerTexts, read(`coord/architect/archive/{name}`))
	end
end
local answered = CoordFiles.answeredQs(answerTexts)
local qPre, qList = CoordFiles.entries(read("coord/coder/QUESTIONS.md"))
local keep, move = CoordFiles.splitQuestions(qList, answered)
fs.writeFile(
	"coord/coder/QUESTIONS.md",
	qPre
		.. "\n> Answered questions (an A-### cites them) live in `coord/coder/archive/QUESTIONS-answered.md` (T-123; grep by ID).\n\n"
		.. CoordFiles.join(keep)
		.. "\n"
)
local archPath = `{ARCHIVE}/QUESTIONS-answered.md`
local prior = if fs.isFile(archPath)
	then read(archPath)
	else "# Answered Coder questions (moved verbatim, T-123)\n"
fs.writeFile(archPath, string.gsub(prior, "%s+$", "") .. "\n\n" .. CoordFiles.join(move) .. "\n")
print(`[coord_split] questions: {#keep} open kept, {#move} answered archived`)
