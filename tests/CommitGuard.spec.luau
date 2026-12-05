--!strict
-- T-113: the commit guard's rules (tests/CommitGuard): which paths need a check, what counts as a commit, the
-- fingerprint, and the allow / deny decision tools/hook_commit_guard makes before every Bash / PowerShell call.

local CommitGuard = require("./CommitGuard")
local expect = require("./expect")

local function h(s: string): string
	-- a stand-in hash: exact (injective) is all the rules need
	return "H" .. s
end

local function files(map: { [string]: string }): { CommitGuard.File }
	local out = {}
	for p, c in map do
		table.insert(out, { path = p, content = c })
	end
	return out
end

local TREE = { ["src/shared/Config.luau"] = "return {\n\tA = 1,\n}\n", ["tests/X.spec.luau"] = "return 1\n" }

local function decide(
	command: string,
	changed: { string },
	current: string?,
	pass: string?
): CommitGuard.Decision
	return CommitGuard.decide({ command = command, changed = changed, current = current, pass = pass })
end

return function(test)
	test(
		"isGuarded: src / tests / tools / .github and the root configs, never coord / docs / *.md",
		function()
			for _, p in
				{
					"src/shared/Config.luau",
					"tests/CommitGuard.spec.luau",
					"tools/check_all.luau",
					".github/workflows/ci.yml",
					"rokit.toml",
					"default.project.json",
					"selene.toml",
					"stylua.toml",
					"tools\\analyze.sh",
					"./src/server/X.server.luau",
				}
			do
				expect.equal(CommitGuard.isGuarded(p), true)
			end
			for _, p in
				{
					"coord/coder/STATUS.md",
					"coord/coder/CLAIMS.md",
					"coord/HUMAN.md",
					"docs/GDD.md",
					"docs/x.png",
					"CLAUDE.md",
					"README.md",
					"src/README.MD",
					"tools/notes.md",
					".simhost",
					"srcfoo/x.luau",
					"build.rbxl",
				}
			do
				expect.equal(CommitGuard.isGuarded(p), false)
			end
		end
	)

	test(
		"isCommitCommand: git commit in any position / form; pull, push, rebase and look-alikes are not commits",
		function()
			for _, c in
				{
					"git commit -m 'T-113: x'",
					'git add -A && git commit -m "x"',
					"git add coord/coder/STATUS.md; git commit -q -m x",
					"cd /c/repo && git -C . commit --amend --no-edit",
					'git -c user.name="C" commit -m x',
					"GIT_AUTHOR_NAME=x git commit -m y",
					"git commit -m x\ngit push",
					'git commit -m "x"; git pull --rebase; git push',
					"(git commit -m x)",
					'"C:/Program Files/Git/bin/git.exe" commit -m x',
					"git pull --rebase && git commit -m x || echo no",
				}
			do
				if not CommitGuard.isCommitCommand(c) then
					error(`not seen as a commit: {c}`)
				end
			end
			for _, c in
				{
					"git pull --rebase",
					"git push",
					"git pull --rebase && git push",
					"git rebase --continue",
					"git status",
					"git log --grep 'git commit'",
					'echo "git commit"',
					"git commit-tree abc",
					"git show HEAD:tools/commit.luau",
					"lune run tests/run CommitGuard",
					"",
				}
			do
				if CommitGuard.isCommitCommand(c) then
					error(`seen as a commit: {c}`)
				end
			end
		end
	)

	test("coord / docs-only changes: a commit is allowed with no pass file at all", function()
		local d = decide(
			"git add coord && git commit -m 'T-113: STATUS'",
			{ "coord/coder/STATUS.md", "coord/coder/CLAIMS.md", "docs/GDD.md", "CLAUDE.md", ".simhost" },
			nil,
			nil
		)
		expect.equal(d.allow, true)
	end)

	-- R-195: 450d06f's STATUS-C heading passed check_all (written after it; *.md isn't fingerprinted) and turned CI red.
	-- Mutations: drop the STATUS check in decide, or the lane capture / `seen` / nil-file guard in statusProblems.
	test(
		"R-195: a changed STATUS file with a lint problem denies the commit, even with a matching pass",
		function()
			local good = table.concat({
				"# Coder B status",
				"## Seed (T-123 part 1)",
				"### T-001 — DONE @ 0453ad1",
				"## Entries",
				"### T-195 — DONE (Coder B)",
				"- x",
			}, "\n")
			local bad = good .. "\n### T-196 — DONE (Coder B): heading not ending with the lane\n"
			local disk: { [string]: string } = {
				["coord/coder/STATUS-B.md"] = bad,
				["coord/coder/STATUS-C.md"] = (string.gsub(good, "Coder B", "Coder C")),
				["coord/coder/STATUS.md"] = bad, -- not a lane file: never linted
				["coord/coder/CLAIMS-B.md"] = bad,
			}
			local function readFile(p: string): string?
				return disk[p]
			end
			local problems = CommitGuard.statusProblems({
				"coord/coder/STATUS-C.md",
				"coord\\coder\\STATUS-B.md",
				"./coord/coder/STATUS-B.md", -- the same file twice: one problem
				"coord/coder/STATUS.md",
				"coord/coder/CLAIMS-B.md",
				"coord/coder/STATUS-A.md", -- deleted (no file): nothing to lint
				"src/shared/Config.luau",
			}, readFile)
			expect.equal(#problems, 1, table.concat(problems, "; "))
			assert(string.find(problems[1], "^coord/coder/STATUS%-B%.md: "), problems[1])
			-- the lane comes from the path: the clean C file linted as lane B fails
			disk["coord/coder/STATUS-B.md"] = disk["coord/coder/STATUS-C.md"]
			expect.equal(#CommitGuard.statusProblems({ "coord/coder/STATUS-B.md" }, readFile), 1)
			expect.equal(#CommitGuard.statusProblems({ "coord/coder/STATUS-C.md" }, readFile), 0)

			local fp = CommitGuard.fingerprint(files(TREE), h)
			local function with(sp: { string }?, changed: { string }, command: string?): CommitGuard.Decision
				return CommitGuard.decide({
					command = command or "git commit -m x",
					changed = changed,
					current = fp,
					pass = fp,
					statusProblems = sp,
				})
			end
			local d = with(problems, { "src/shared/Config.luau", "coord/coder/STATUS-B.md" })
			expect.equal(d.allow, false)
			assert(string.find(d.reason, CommitGuard.STATUS_DENY, 1, true), d.reason)
			assert(string.find(d.reason, "STATUS-B.md", 1, true), d.reason)
			-- a coord-only commit and a `check_all && git commit` are checked too
			expect.equal(with(problems, { "coord/coder/STATUS-B.md" }).allow, false)
			expect.equal(
				with(problems, { "coord/coder/STATUS-B.md" }, "lune run tools/check_all && git commit -m x").allow,
				false
			)
			-- not a commit: never denied; clean or absent problems: the old rules
			expect.equal(with(problems, { "coord/coder/STATUS-B.md" }, "git status").allow, true)
			expect.equal(with({}, { "coord/coder/STATUS-B.md" }).allow, true)
			expect.equal(with(nil, { "src/shared/Config.luau", "coord/coder/STATUS-B.md" }).allow, true)
		end
	)

	test("an edit after a pass is denied, with the check_all message", function()
		local pass = CommitGuard.fingerprint(files(TREE), h)
		local edited = table.clone(TREE)
		edited["src/shared/Config.luau"] = "return {\n\tA = 2,\n}\n"
		local d = decide(
			"git commit -m x",
			{ "src/shared/Config.luau" },
			CommitGuard.fingerprint(files(edited), h),
			pass
		)
		expect.equal(d.allow, false)
		expect.equal(d.reason, CommitGuard.DENY_MESSAGE)
		assert(string.find(d.reason, "lune run tools/check_all", 1, true))
	end)

	test(
		"a pass then no edit: allowed (and still allowed for the STATUS commit after the code commit)",
		function()
			local fp = CommitGuard.fingerprint(files(TREE), h)
			expect.equal(
				decide("git commit -m x", { "src/shared/Config.luau", "tests/X.spec.luau" }, fp, fp).allow,
				true
			)
			-- after the code commit only coord changes; the fingerprint doesn't depend on HEAD either way
			expect.equal(decide("git commit -m s", { "coord/coder/STATUS.md" }, fp, fp).allow, true)
		end
	)

	test("a whitespace-only change still needs a re-check", function()
		local pass = CommitGuard.fingerprint(files(TREE), h)
		for _, variant in
			{
				"return {\n\tA = 1,\n}\n\n", -- trailing newline
				"return {\n    A = 1,\n}\n", -- tab -> spaces
				"return {\r\n\tA = 1,\r\n}\r\n", -- CRLF
				"return {\n\tA = 1, \n}\n", -- trailing space
			}
		do
			local t = table.clone(TREE)
			t["src/shared/Config.luau"] = variant
			local cur = CommitGuard.fingerprint(files(t), h)
			expect.equal(cur == pass, false)
			expect.equal(decide("git commit -m x", { "src/shared/Config.luau" }, cur, pass).allow, false)
		end
	end)

	test("no pass file / unknown fingerprint with code changes: denied", function()
		expect.equal(decide("git commit -m x", { "tools/x.luau" }, "abc", nil).allow, false)
		expect.equal(decide("git commit -m x", { "tools/x.luau" }, nil, "abc").allow, false)
		expect.equal(decide("git commit -m x", { "tools/x.luau" }, nil, nil).allow, false)
	end)

	test("pull / push / rebase are never blocked, even with unchecked code", function()
		for _, c in
			{ "git pull --rebase", "git push", "git rebase --continue", "git pull --rebase && git push" }
		do
			expect.equal(decide(c, { "src/shared/Config.luau" }, "new", "old").allow, true)
		end
	end)

	test("check_all && git commit is allowed; check_all ; / || git commit is not", function()
		local changed = { "src/shared/Config.luau" }
		expect.equal(decide("lune run tools/check_all && git commit -m x", changed, "new", "old").allow, true)
		expect.equal(
			decide("lune run tools/check_all && git add -A && git commit -m x && git push", changed, "n", "o").allow,
			true
		)
		expect.equal(
			decide("lune run tools/check_all.luau && git commit -m x", changed, "n", "o").allow,
			true
		)
		expect.equal(decide("lune run tools/check_all; git commit -m x", changed, "n", "o").allow, false)
		expect.equal(decide("lune run tools/check_all || git commit -m x", changed, "n", "o").allow, false)
		expect.equal(decide("git commit -m x && lune run tools/check_all", changed, "n", "o").allow, false)
		-- a second commit after the chain is broken
		expect.equal(
			decide("lune run tools/check_all && git commit -m a; git commit -m b", changed, "n", "o").allow,
			false
		)
	end)

	test("R-092: only staging / read-only segments may sit between check_all and the commit", function()
		local changed = { "src/shared/Config.luau" }
		local function allowed(c: string): boolean
			return decide(c, changed, "new", "old").allow
		end
		-- the review's rows
		expect.equal(allowed("lune run tools/check_all && stylua src && git commit -m x"), false)
		expect.equal(allowed("lune run tools/check_all && git add -A && git commit -m x"), true)
		expect.equal(allowed("lune run tools/check_all && git add -A && git status && git commit -m x"), true)
		-- the other allowed segments
		for _, c in
			{
				"lune run tools/check_all && git diff --stat && git log -1 --oneline && git commit -m x",
				"lune run tools/check_all && git rm --cached build.rbxl && git commit -m x",
				"lune run tools/check_all && echo ok && git commit -m x",
				"lune run tools/check_all && git -C . add src && git commit -m x",
				"lune run tools/check_all && GIT_AUTHOR_NAME=a git add -A && git commit -m x && git push",
			}
		do
			if not allowed(c) then
				error(`denied: {c}`)
			end
		end
		-- anything that can write the tree ends the chain
		for _, c in
			{
				"lune run tools/check_all && sed -i s/1/2/ src/shared/Config.luau && git commit -am x",
				"lune run tools/check_all && lune run tools/tune_apply x && git commit -am x",
				"lune run tools/check_all && stylua src && git add -A && git commit -m x",
				"lune run tools/check_all && cd ../other && git commit -m x",
				"lune run tools/check_all && git rm src/old.luau && git commit -m x",
				"lune run tools/check_all && git checkout -- src && git commit -m x",
				"lune run tools/check_all && echo x > src/a.luau && git commit -am x",
				"lune run tools/check_all && echo x >> src/a.luau && git commit -am x",
				"lune run tools/check_all && git diff --output=src/a.luau && git commit -am x",
				"lune run tools/check_all > src/a.luau && git commit -am x",
				-- a second commit after a writer, even though the first one was fine
				"lune run tools/check_all && git commit -m a && stylua src && git commit -am b",
			}
		do
			if allowed(c) then
				error(`allowed: {c}`)
			end
		end
		-- a second check_all after the writer restarts the chain
		expect.equal(
			allowed("lune run tools/check_all && stylua src && lune run tools/check_all && git commit -am x"),
			true
		)
	end)

	test(
		"R-092: every root *.project.json is guarded (engine-test.project.json without a pass is denied)",
		function()
			for _, p in
				{
					"engine-test.project.json",
					"default.project.json",
					"Other.PROJECT.JSON",
					"./x.project.json",
				}
			do
				expect.equal(CommitGuard.isGuarded(p), true)
			end
			for _, p in { "docs/x.project.json", "sub/x.project.json", ".project.json", "x.project.json.md" } do
				expect.equal(CommitGuard.isGuarded(p), false)
			end
			expect.equal(decide("git commit -am x", { "engine-test.project.json" }, "abc", nil).allow, false)
			expect.equal(
				decide("git commit -am x", { "engine-test.project.json" }, "abc", "old").allow,
				false
			)
			expect.equal(decide("git commit -am x", { "engine-test.project.json" }, "abc", "abc").allow, true)
			-- and the fingerprint lists them: the root pathspec is in the ls-files call
			local seen = ""
			local deps: CommitGuard.Deps = {
				exec = function(_program, args)
					seen = table.concat(args, " ")
					return true, "engine-test.project.json\0"
				end,
				readFile = function()
					return "{}"
				end,
				hash = h,
			}
			local list = CommitGuard.guardedFiles(deps)
			assert(list)
			expect.equal(#list, 1)
			expect.equal(list[1].path, "engine-test.project.json")
			assert(string.find(seen, ":(glob)*.project.json", 1, true))
		end
	)

	test(
		"fingerprint: order-independent; any content, path, add or delete changes it; deleted != empty",
		function()
			local a = CommitGuard.fingerprint(
				{ { path = "src/a", content = "1" }, { path = "src/b", content = "2" } },
				h
			)
			local b = CommitGuard.fingerprint(
				{ { path = "src/b", content = "2" }, { path = "src/a", content = "1" } },
				h
			)
			expect.equal(a, b)
			local function fp(list: { CommitGuard.File }): string
				return CommitGuard.fingerprint(list, h)
			end
			expect.equal(
				fp({ { path = "src/a", content = "1" }, { path = "src/b", content = "3" } }) == a,
				false
			)
			expect.equal(
				fp({ { path = "src/a", content = "1" }, { path = "src/c", content = "2" } }) == a,
				false
			)
			expect.equal(fp({ { path = "src/a", content = "1" } }) == a, false)
			expect.equal(fp({
				{ path = "src/a", content = "1" },
				{ path = "src/b", content = "2" },
				{ path = "src/c", content = "" },
			}) == a, false)
			expect.equal(
				fp({ { path = "src/x", content = "" } }) == fp({ { path = "src/x", content = nil } }),
				false
			)
			-- content can't masquerade as a path boundary
			expect.equal(
				fp({ { path = "src/a", content = "12" } })
					== fp({ { path = "src/a", content = "1" }, { path = "2", content = "" } }),
				false
			)
		end
	)

	test("parseStatus: staged, unstaged, untracked and both sides of a rename", function()
		local z = " M src/shared/Config.luau\0M  tests/A.spec.luau\0?? tools/new.luau\0R  src/new.luau\0src/old.luau\0"
			.. "A  coord/coder/STATUS.md\0"
		local paths = CommitGuard.parseStatus(z)
		expect.equal(
			table.concat(paths, ","),
			"src/shared/Config.luau,tests/A.spec.luau,tools/new.luau,src/new.luau,src/old.luau,coord/coder/STATUS.md"
		)
		expect.equal(#CommitGuard.parseStatus(""), 0)
		-- a rename out of src into docs still needs a check (the src side is guarded)
		expect.equal(CommitGuard.needsCheck(CommitGuard.parseStatus("R  docs/x.luau\0src/x.luau\0")), true)
	end)

	test(
		"guardedFiles via deps: lists from git, drops *.md, dedups unmerged stages, marks missing files",
		function()
			local calls = {}
			local disk: { [string]: string } = { ["src/a.luau"] = "A", ["tests/b.luau"] = "B" }
			local deps: CommitGuard.Deps = {
				exec = function(program, args)
					table.insert(calls, program .. " " .. table.concat(args, " "))
					return true, "src/a.luau\0src/a.luau\0src/NOTES.md\0tests/b.luau\0tools/gone.luau\0"
				end,
				readFile = function(p)
					return disk[p]
				end,
				hash = h,
			}
			local list = CommitGuard.guardedFiles(deps)
			assert(list)
			expect.equal(#list, 3)
			expect.equal(list[3].path, "tools/gone.luau")
			expect.equal(list[3].content, nil)
			assert(
				string.find(
					calls[1],
					"ls-files -z --cached --others --exclude-standard -- src tests tools .github",
					1,
					true
				)
			)
			local fp1 = CommitGuard.currentFingerprint(deps)
			disk["src/a.luau"] = "A "
			expect.equal(CommitGuard.currentFingerprint(deps) == fp1, false)
			-- git failing -> nil (the hook then refuses rather than guessing)
			local bad: CommitGuard.Deps = {
				exec = function()
					return false, ""
				end,
				readFile = deps.readFile,
				hash = h,
			}
			expect.equal(CommitGuard.currentFingerprint(bad), nil)
			expect.equal(CommitGuard.changedPaths(bad), nil)
		end
	)

	test(
		"T-123: code + coord/coder/STATUS-A.md in one commit after check_all -> allowed; then a STATUS-only edit -> allowed",
		function()
			-- git lists only the guarded roots, so the STATUS file is never part of the fingerprint
			local disk: { [string]: string } = {
				["src/a.luau"] = "A",
				["tests/a.spec.luau"] = "S",
				["coord/coder/STATUS-A.md"] = "### T-123 part 1 — DONE (Coder A)\n",
			}
			local deps: CommitGuard.Deps = {
				exec = function(_program, args)
					if args[1] == "ls-files" then
						return true, "src/a.luau\0tests/a.spec.luau\0"
					end
					return true, ""
				end,
				readFile = function(p)
					return disk[p]
				end,
				hash = h,
			}
			local pass = CommitGuard.currentFingerprint(deps) -- what check_all records
			local code =
				{ "src/a.luau", "tests/a.spec.luau", "coord/coder/STATUS-A.md", "coord/coder/CLAIMS-A.md" }
			expect.equal(
				decide("git commit -m 'T-123: x'", code, CommitGuard.currentFingerprint(deps), pass).allow,
				true
			)
			disk["coord/coder/STATUS-A.md"] ..= "- post-rebase check_all green\n"
			expect.equal(
				CommitGuard.currentFingerprint(deps),
				pass,
				"a STATUS edit leaves the fingerprint alone"
			)
			local d = decide("git commit -m s", { "coord/coder/STATUS-A.md" }, nil, nil)
			expect.equal(d.allow, true, "STATUS-only: no pass needed at all")
			for _, p in
				{
					"coord/coder/STATUS-B.md",
					"coord/coder/CLAIMS-C.md",
					"coord/coder/archive/STATUS-to-2026-11-30.md",
				}
			do
				expect.equal(CommitGuard.isGuarded(p), false, p)
			end
			-- a code edit after the pass still needs a re-check, STATUS in the same commit or not
			disk["src/a.luau"] = "A2"
			expect.equal(
				decide("git commit -m x", code, CommitGuard.currentFingerprint(deps), pass).allow,
				false
			)
		end
	)

	test("parsePass reads the first line only", function()
		expect.equal(CommitGuard.parsePass("abc123\n# all checks passed ...\n"), "abc123")
		expect.equal(CommitGuard.parsePass(nil), nil)
		expect.equal(CommitGuard.parsePass(""), nil)
	end)

	test(
		"T-123 part 2: an affected-mode pass and a --full pass for the same tree both allow the commit",
		function()
			local fp = "0123456789abcdef"
			local affected = `{fp}\n# all checks passed 2026-11-30 on HEAD abc1234 (60 s; step 4 local)\n`
				.. "# mode: affected 5 of 179 specs\n"
				.. "# specs: CheckHost.spec.luau | MatchSim.spec.luau > same seed -> same match (reproducible)\n"
			local full =
				`{fp}\n# all checks passed 2026-11-30 on HEAD abc1234 (320 s; step 4 local)\n# mode: full suite\n`
			for _, text in { affected, full } do
				local pass = CommitGuard.parsePass(text)
				expect.equal(pass, fp)
				expect.equal(decide("git commit -m 'T-123: x'", { "tools/x.luau" }, fp, pass).allow, true)
				expect.equal(
					decide("git commit -m 'T-123: x'", { "tools/x.luau" }, "fedcba9876543210", pass).allow,
					false
				)
			end
		end
	)
end
