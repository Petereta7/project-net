--!strict
-- T-175: the coder reading diet (tests/ReadDiet) and check_all's hot-file size warning.
local ReadDiet = require("./ReadDiet")
local expect = require("./expect")

local KB = ReadDiet.KB

return function(test)
	test("tasksHeader: up to the first line that is exactly ---, CR / trailing spaces allowed", function()
		expect.equal(ReadDiet.tasksHeader("# T\nrules\n---\n### T-1\n---\n"), "# T\nrules\n")
		expect.equal(ReadDiet.tasksHeader("# T\r\nrules\r\n---\r\nrest"), "# T\r\nrules\r\n", "CRLF")
		expect.equal(ReadDiet.tasksHeader("a\n---  \nb"), "a\n", "trailing spaces")
		expect.equal(ReadDiet.tasksHeader("---\nb"), "", "first line")
		-- not a rule line: text after the dashes, a longer rule, an indented one
		expect.equal(
			ReadDiet.tasksHeader("a\n--- x\n----\n ---\nb"),
			"a\n--- x\n----\n ---\nb",
			"no --- line: all"
		)
		expect.equal(ReadDiet.tasksHeader("a\nb\n---"), "a\nb\n", "--- as the last line, no newline")
	end)

	test("tailLines: the last n lines like tail -n", function()
		expect.equal(ReadDiet.tailLines("1\n2\n3\n4\n", 2), "3\n4\n")
		expect.equal(ReadDiet.tailLines("1\n2\n3\n4", 2), "3\n4\n", "no final newline")
		expect.equal(ReadDiet.tailLines("1\n2\n", 2), "1\n2\n", "exactly n: whole text")
		expect.equal(ReadDiet.tailLines("1\n2", 2), "1\n2", "exactly n, no final newline: verbatim (m8)")
		expect.equal(ReadDiet.tailLines("1\n2\n", 5), "1\n2\n", "fewer than n")
		expect.equal(ReadDiet.tailLines("1\n2\n", 0), "")
		expect.equal(ReadDiet.tailLines("", 3), "")
	end)

	test("newestEntries: everything before the (n+1)-th ### heading (ANSWERS is newest first)", function()
		local a = "# Answers\n> hdr\n\n### A-3 x\nthree\n### A-2\ntwo\n### A-1\none\n"
		expect.equal(ReadDiet.newestEntries(a, 2), "# Answers\n> hdr\n\n### A-3 x\nthree\n### A-2\ntwo\n")
		expect.equal(ReadDiet.newestEntries(a, 3), a, "n = all entries")
		expect.equal(ReadDiet.newestEntries(a, 0), "# Answers\n> hdr\n\n", "header only")
		expect.equal(
			ReadDiet.newestEntries("x ### A-9\n####y\n", 0),
			"x ### A-9\n####y\n",
			"line starts only"
		)
	end)

	test("sizeLines: WARN only above each limit (equal passes), one line per file over", function()
		local at = { tasksHeader = 20 * KB, reviews = 30 * KB, state = 15 * KB }
		local lines, warn = ReadDiet.sizeLines(at)
		expect.equal(warn, false, "at the limits")
		expect.equal(#lines, 1)
		expect.equal(
			lines[1],
			"[check_all] coord sizes: TASKS header 20.0 KB / 20, REVIEWS 30.0 KB / 30, STATE 15.0 KB / 15 KB (tests/ReadDiet)"
		)
		for _, key in { "tasksHeader", "reviews", "state" } do
			local s = table.clone(at) :: any
			s[key] += 1
			local l, w = ReadDiet.sizeLines(s)
			expect.equal(w, true, key)
			expect.equal(#l, 2, key)
			expect.truthy(string.find(l[2], "[check_all] WARN coord size: ", 1, true) == 1, l[2])
		end
		local l3 = ReadDiet.sizeLines({ tasksHeader = 155176, reviews = 55453, state = 1 })
		expect.equal(
			l3[2],
			"[check_all] WARN coord size: TASKS header 151.5 KB > 20 KB (Architect: trim / archive; T-175)"
		)
		expect.equal(
			l3[3],
			"[check_all] WARN coord size: REVIEWS 54.2 KB > 30 KB (Architect: trim / archive; T-175)"
		)
		expect.equal(#l3, 3)
	end)

	test("diet: the bytes step 3 reads, file by file, claims sorted by name", function()
		local status = string.rep("s\n", 200) -- 150 lines read = 300 bytes
		local claims = string.rep("c\n", 40) -- 15 lines = 30 bytes
		local rows, total = ReadDiet.diet({
			tasks = "hdr\n---\nbody that is not read\n",
			reviews = "rrrr",
			answers = "h\n### A-6\n### A-5\n### A-4\n### A-3\n### A-2\n### A-1\nold\n",
			status = status,
			claims = { ["CLAIMS-B.md"] = claims, ["CLAIMS-A.md"] = claims, ["CLAIMS-C.md"] = "one\n" },
		})
		local got = {}
		for _, r in rows do
			table.insert(got, `{r.name}={r.bytes}`)
		end
		expect.equal(
			table.concat(got, "; "),
			"TASKS.md to the first ---=4; REVIEWS.md=4; ANSWERS.md newest 5=42; STATUS tail 150 lines=300; "
				.. "CLAIMS-A.md last 15 lines=30; CLAIMS-B.md last 15 lines=30; CLAIMS-C.md last 15 lines=4"
		)
		expect.equal(total, 4 + 4 + 42 + 300 + 30 + 30 + 4)
		expect.equal(ReadDiet.DIET_LIMIT, 100 * KB, "the task's acceptance bound")
		expect.equal(ReadDiet.CLAIMS_TAIL, 15)
	end)
end
