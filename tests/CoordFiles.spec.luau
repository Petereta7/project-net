--!strict
-- T-123 part 1: per-lane STATUS / CLAIMS files (tests/CoordFiles): the split helpers, and a lint over the real
-- coord/coder/STATUS-<lane>.md files (every heading in a lane's file belongs to that lane).

local CoordFiles = require("./CoordFiles")
local expect = require("./expect")
local fs = require("@lune/fs")

local OLD = table.concat({
	"# Coder status reports",
	"> header",
	"",
	"### T-001 — DONE @ 0453ad1",
	"- old, no lane (Coder A's)",
	"",
	"### T-002 — DONE @ 1111111 (Coder B)",
	"- b's first",
	"### R-150 + R-151 — FIXED @ 24cae49 (Coder A)",
	"- both",
	"",
	"",
	"### T-002 part 2 — DONE @ 2222222 (Coder B; 3333333 before the rebase)",
	"- b's newest",
	"### T-102 part 2 (serve-intent wiring, A-076) — DONE @ 172771e (Coder C)",
	"- c",
	"### T-999 — DONE @ 9 (Coder A)",
	"- closed item",
}, "\n")

return function(test)
	test(
		"entries: preamble + one entry per ### heading, text verbatim without trailing blank lines",
		function()
			local pre, list = CoordFiles.entries(OLD)
			expect.equal(pre, "# Coder status reports\n> header")
			expect.equal(#list, 6)
			expect.equal(list[1].text, "### T-001 — DONE @ 0453ad1\n- old, no lane (Coder A's)")
			expect.equal(list[3].text, "### R-150 + R-151 — FIXED @ 24cae49 (Coder A)\n- both")
			local _, crlf = CoordFiles.entries(string.gsub(OLD, "\n", "\r\n"))
			expect.equal(crlf[3].text, list[3].text, "CRLF reads the same")
		end
	)

	test("headingLane / headingIds", function()
		expect.equal(CoordFiles.headingLane("### T-1 — DONE @ x (Coder B; was y)"), "B")
		expect.equal(CoordFiles.headingLane("### R-076 FIXED @ 0ea309d (Coder A): notes"), "A")
		expect.equal(CoordFiles.headingLane("### T-001 — DONE @ 0453ad1"), nil)
		expect.equal(CoordFiles.headingLane("### T-1 — DONE (Coder Bee)"), nil, "a whole letter only")
		expect.equal(
			table.concat(CoordFiles.headingIds("### R-150 + R-151 — FIXED @ x"), ","),
			"R-150,R-151"
		)
		expect.equal(
			table.concat(
				CoordFiles.headingIds("### T-102 part 2 (serve-intent wiring, A-076) — DONE @ 1"),
				","
			),
			"T-102"
		)
		expect.equal(
			table.concat(CoordFiles.headingIds("### R-076 FIXED @ 0ea309d (Coder A): R-099"), ","),
			"R-076"
		)
		expect.equal(table.concat(CoordFiles.headingIds("### X-009: results (see T-082)"), ","), "X-009")
	end)

	test("seed: the lane's newest entry per open item, old order, no-lane headings are A's", function()
		local _, list = CoordFiles.entries(OLD)
		local open = CoordFiles.openIds(
			"# Tasks\n### T-001 — x\n### T-002 — y\n### T-102 — z\n",
			"### R-151 — minor\n",
			"### X-006 — OPEN (x)\n### X-007 — DONE\n"
		)
		expect.equal(open["X-006"], true)
		expect.equal(open["X-007"], nil, "a DONE request is not open")
		expect.equal(open["T-999"], nil)
		local function heads(lane)
			local out = {}
			for _, e in CoordFiles.seed(list, open, lane) do
				table.insert(out, string.match(e.heading, "^### (%S+)"))
			end
			return table.concat(out, ",")
		end
		expect.equal(
			heads("A"),
			"T-001,R-150",
			"the no-lane T-001 + R-150/151 (one entry for R-151); T-999 closed"
		)
		expect.equal(heads("B"), "T-002", "only B's newest T-002 entry")
		expect.equal(
			CoordFiles.seed(list, open, "B")[1].text,
			"### T-002 part 2 — DONE @ 2222222 (Coder B; 3333333 before the rebase)\n- b's newest"
		)
		expect.equal(heads("C"), "T-102")
	end)

	test("lintStatus: seed headings of the lane (or none), new headings end with (Coder <lane>)", function()
		local good = table.concat({
			"# Coder A status",
			CoordFiles.SEED_MARK,
			"### T-001 — DONE @ 0453ad1",
			"### R-150 — FIXED @ x (Coder A; y before the rebase)",
			CoordFiles.ENTRIES_MARK,
			"### T-123 part 1 — DONE (Coder A)",
			"- x",
		}, "\n")
		expect.equal(
			#CoordFiles.lintStatus(good, "A"),
			0,
			table.concat(CoordFiles.lintStatus(good, "A"), "; ")
		)
		expect.equal(
			#CoordFiles.lintStatus(good .. "\n### T-124 — DONE (Coder B)", "A"),
			1,
			"another lane's entry"
		)
		expect.equal(
			#CoordFiles.lintStatus(good .. "\n### T-124 — DONE @ abc", "A"),
			1,
			"no lane on a new entry"
		)
		expect.equal(
			#CoordFiles.lintStatus(good .. "\n### T-124 — DONE (Coder A) extra", "A"),
			1,
			"must end with it"
		)
		expect.equal(
			#CoordFiles.lintStatus(string.gsub(good, "@ x %(Coder A", "@ x (Coder C"), "A"),
			1,
			"seed of C"
		)
		expect.equal(
			#CoordFiles.lintStatus(string.gsub(good, CoordFiles.ENTRIES_MARK, "## x"), "A"),
			1,
			"no entries mark"
		)
	end)

	test(
		"answeredQs + splitQuestions: a Q with an A-### heading citing it is archived, the rest stay",
		function()
			local answered = CoordFiles.answeredQs({
				"### A-002 (re Q-001 — require convention)\nbody mentions Q-003\n",
				"### A-090 (re Q-055, C; and Q-056): x\n",
			})
			expect.equal(answered["Q-001"], true)
			expect.equal(answered["Q-055"], true)
			expect.equal(answered["Q-056"], true)
			expect.equal(answered["Q-003"], nil, "a body mention is not an answer")
			local _, list = CoordFiles.entries(
				"# Q\n### Q-001 — a\nx\n### Q-003 — b\n### Q-055 — c\n### note — d\n"
			)
			local keep, move = CoordFiles.splitQuestions(list, answered)
			expect.equal(#keep, 2)
			expect.equal(keep[1].heading, "### Q-003 — b")
			expect.equal(keep[2].heading, "### note — d")
			expect.equal(#move, 2)
		end
	)

	test("openClaimLine: the lane's last unreleased claim line", function()
		local claims = table.concat({
			"R-150 + R-151 (x) claimed by A @ t1",
			"T-096 part 3 slice 2c (y) claimed by B @ t2",
			"R-150 + R-151 claim released by A (FIXED @ 24cae49) @ t3",
			"T-097 part 2 real-spike re-auction (z) claimed by C @ t4",
			"T-123 part 1 (w) claimed by A @ t5",
		}, "\n")
		expect.equal(CoordFiles.openClaimLine(claims, "A"), "T-123 part 1 (w) claimed by A @ t5")
		expect.equal(CoordFiles.openClaimLine(claims, "B"), "T-096 part 3 slice 2c (y) claimed by B @ t2")
		expect.equal(CoordFiles.openClaimLine(claims .. "\nT-123 part 1 claim released by A @ t6", "A"), nil)
	end)

	test("the repo's STATUS-<lane>.md files pass the lint (when present)", function()
		for _, lane in { "A", "B", "C" } do
			local path = `coord/coder/STATUS-{lane}.md`
			if fs.isFile(path) then
				local problems = CoordFiles.lintStatus(fs.readFile(path), lane)
				expect.equal(#problems, 0, `{path}: {table.concat(problems, "; ")}`)
			end
		end
	end)
end
