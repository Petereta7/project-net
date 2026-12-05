--!strict
-- T-174 part 2 (plan U1): the coder loops' idle gate (tests/IdleGate, tools/idle_gate, tools/coder-loop.ps1 / .sh).
-- Pure rows (backoff steps, the watch list, red check runs, the remote slug, the state file, the wake decision), one
-- scratch-repo row that drives tools/idle_gate against a real bare origin (STATE-only push sleeps, TASKS / CLAIMS
-- pushes wake, a red head wakes once), and source rows that both loops use the gate with the same steps.
--
-- Mutations (each fails a row below): STATE.md added to WATCH (STATE-only rows); CLAIMS_PATTERN dropped (CLAIMS rows);
-- the backoff clamp dropped (n = 4 / 9 rows); `cancelled` or an in-progress run counted as red (isRed rows); the
-- redSeen dedupe dropped (red-once rows); a failed diff waking (gate-error row); the loops' old wake-on-any-Architect-
-- commit back (source rows).

local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local IdleGate = require("./IdleGate")
local expect = require("./expect")

local HEAD = "0123456789abcdef0123456789abcdef01234567"
local OTHER = "fedcba9876543210fedcba9876543210fedcba98"

local function runs(list: { { any } }): any
	local out = {}
	for _, r in list do
		table.insert(out, { name = r[1], status = r[2], conclusion = r[3] })
	end
	return { total_count = #out, check_runs = out }
end

return function(test)
	test(
		"backoff: 2 -> 4 -> 8 -> 15 min; after 3 IDLE results the wait is 8 min; never longer than 15",
		function()
			expect.equal(IdleGate.backoff(1), 120)
			expect.equal(IdleGate.backoff(2), 240)
			expect.equal(IdleGate.backoff(3), 480, "after 3 IDLE results")
			expect.equal(IdleGate.backoff(4), 900)
			expect.equal(IdleGate.backoff(9), 900, "capped: the lane still runs every 15 min")
			expect.equal(IdleGate.backoff(0), 120, "clamped low")
			for n = 1, 20 do
				expect.truthy(IdleGate.backoff(n) <= 15 * 60, `n {n}`)
			end
		end
	)

	test("isWatched / hits: the wake list; STATE.md and other files never wake", function()
		for _, p in
			{
				"coord/architect/TASKS.md",
				"coord/architect/REVIEWS.md",
				"coord/architect/ANSWERS.md",
				"coord/architect/RUN_REQUESTS.md",
				"coord/PROTOCOL.md",
				"tools/coder-prompt.md",
				"coord/HUMAN.md",
				"coord/coder/CLAIMS-A.md",
				"coord/coder/CLAIMS-B.md",
				"coord/coder/CLAIMS-C.md",
				"coord\\coder\\CLAIMS-C.md",
				"./coord/HUMAN.md",
			}
		do
			expect.truthy(IdleGate.isWatched(p), p)
		end
		for _, p in
			{
				"coord/architect/STATE.md",
				"coord/architect/archive/TASKS-done.md",
				"coord/coder/STATUS-B.md",
				"coord/coder/CLAIMS.md",
				"coord/coder/archive/CLAIMS-B.md",
				"src/shared/Config.luau",
				"docs/GDD.md",
				"coord/architect/TASKS.md.bak",
			}
		do
			expect.equal(IdleGate.isWatched(p), false, p)
		end
		expect.equal(#IdleGate.hits("coord/architect/STATE.md\n"), 0, "STATE-only")
		expect.equal(#IdleGate.hits(""), 0, "nothing changed")
		local h = IdleGate.hits(
			"coord/architect/STATE.md\r\ncoord/architect/TASKS.md\r\ncoord/coder/CLAIMS-B.md\r\n"
		)
		expect.equal(table.concat(h, ","), "coord/architect/TASKS.md,coord/coder/CLAIMS-B.md")
	end)

	test("isRed: only a completed run with failure / timed_out / startup_failure", function()
		expect.equal(IdleGate.isRed(runs({ { "checks", "completed", "failure" } })), true)
		expect.equal(
			IdleGate.isRed(runs({ { "lint", "completed", "success" }, { "x", "completed", "timed_out" } })),
			true
		)
		expect.equal(IdleGate.isRed(runs({ { "x", "completed", "startup_failure" } })), true)
		expect.equal(
			IdleGate.isRed(runs({ { "lint", "completed", "success" }, { "checks", "in_progress", nil } })),
			false
		)
		expect.equal(
			IdleGate.isRed(runs({ { "x", "completed", "cancelled" } })),
			false,
			"cancelled (a newer push)"
		)
		expect.equal(
			IdleGate.isRed(runs({ { "x", "completed", "skipped" }, { "y", "completed", "neutral" } })),
			false
		)
		expect.equal(IdleGate.isRed(runs({ { "x", "queued", "failure" } })), false, "not completed")
		expect.equal(IdleGate.isRed(runs({})), false, "no runs yet")
		expect.equal(IdleGate.isRed(nil), false)
		expect.equal(IdleGate.isRed({ message = "API rate limit exceeded" }), false)
		expect.equal(IdleGate.isRed("junk"), false)
	end)

	test("repoSlug: https / ssh GitHub remotes; anything else -> nil", function()
		expect.equal(IdleGate.repoSlug("https://github.com/someone/project-net.git\n"), "someone/project-net")
		expect.equal(IdleGate.repoSlug("https://github.com/someone/project-net"), "someone/project-net")
		expect.equal(IdleGate.repoSlug("git@github.com:someone/project-net.git"), "someone/project-net")
		expect.equal(IdleGate.repoSlug("ssh://git@github.com/someone/project-net.git"), "someone/project-net")
		expect.equal(IdleGate.repoSlug("https://gitlab.com/someone/project-net.git"), nil)
		expect.equal(IdleGate.repoSlug("C:/tmp/origin.git"), nil)
		expect.equal(IdleGate.repoSlug("https://github.com/someone/project-net/extra"), nil)
	end)

	test("state file: round trip; missing / junk -> empty; redDue by the stored next time", function()
		local s =
			IdleGate.parseState(IdleGate.formatState({ lastSeen = HEAD, redSeen = OTHER, redNextAt = 1234 }))
		expect.equal(s.lastSeen, HEAD)
		expect.equal(s.redSeen, OTHER)
		expect.equal(s.redNextAt, 1234)
		local e = IdleGate.parseState(nil)
		expect.equal(e.lastSeen, nil)
		expect.equal(e.redNextAt, 0)
		local j = IdleGate.parseState("lastSeen=\r\nredNextAt=x\r\n# junk\r\n")
		expect.equal(j.lastSeen, nil)
		expect.equal(j.redNextAt, 0)
		expect.equal(IdleGate.parseState("lastSeen=abc1234\r\n").lastSeen, "abc1234", "CRLF")
		expect.equal(IdleGate.redDue(100, 0), true, "never checked")
		expect.equal(IdleGate.redDue(159, 160), false)
		expect.equal(IdleGate.redDue(160, 160), true)
	end)

	test(
		"decide: watched change wakes; STATE-only sleeps; a red head wakes once; a failed diff sleeps",
		function()
			local d = IdleGate.decide({ head = HEAD, changed = "coord/architect/STATE.md\n", red = false })
			expect.equal(d.wake, false, "STATE-only")
			d = IdleGate.decide({ head = HEAD, changed = "coord/architect/TASKS.md\n" })
			expect.equal(d.wake, true)
			expect.truthy(string.find(d.reason, "TASKS.md", 1, true), d.reason)
			d = IdleGate.decide({ head = HEAD, changed = "coord/coder/CLAIMS-A.md\n", red = nil })
			expect.equal(d.wake, true, "a CLAIMS release")
			-- red: wake once per red head
			d = IdleGate.decide({ head = HEAD, changed = "", red = true, redSeen = nil })
			expect.equal(d.wake, true, "red head")
			expect.equal(d.redSeen, HEAD)
			local again = IdleGate.decide({ head = HEAD, changed = "", red = true, redSeen = d.redSeen })
			expect.equal(again.wake, false, "same red head: no second wake")
			expect.equal(again.redSeen, HEAD)
			local newer = IdleGate.decide({ head = OTHER, changed = "", red = true, redSeen = HEAD })
			expect.equal(newer.wake, true, "a new red head")
			local unchecked = IdleGate.decide({ head = OTHER, changed = "", red = nil, redSeen = HEAD })
			expect.equal(unchecked.wake, false, "not checked this poll")
			expect.equal(unchecked.redSeen, HEAD, "kept")
			local green = IdleGate.decide({ head = OTHER, changed = "", red = false, redSeen = HEAD })
			expect.equal(green.wake, false)
			-- a watched change on a red head records the head, so the red doesn't wake the lane a second time
			local both =
				IdleGate.decide({ head = OTHER, changed = "coord/HUMAN.md\n", red = true, redSeen = HEAD })
			expect.equal(both.wake, true)
			expect.equal(both.redSeen, OTHER)
			local err = IdleGate.decide({ head = HEAD, changed = nil, red = false })
			expect.equal(err.wake, false, "gate error sleeps (the 15-min cap bounds it)")
			expect.truthy(string.find(err.reason, "gate error", 1, true), err.reason)
		end
	)

	test(
		"tools/idle_gate against a scratch origin: STATE-only sleeps, TASKS / CLAIMS wake, red wakes once",
		function()
			local root = ".cache/idle_gate_spec"
			if fs.isDir(root) then
				fs.removeDir(root)
			end
			fs.writeDir(root)
			local cwd = process.cwd
			local abs = `{cwd}/{root}`
			local function git(dir: string, argv: { string })
				local full = { "-C", dir, "-c", "user.name=t", "-c", "user.email=t@example.invalid" }
				for _, a in argv do
					table.insert(full, a)
				end
				local res = process.exec("git", full)
				assert(res.ok, `git {table.concat(argv, " ")}: {res.stderr}`)
			end
			local function write(rel: string, text: string)
				local p = `{abs}/arch/{rel}`
				local dir = string.match(p, "^(.*)/[^/]*$") :: string
				if not fs.isDir(dir) then
					fs.writeDir(dir)
				end
				fs.writeFile(p, text)
			end
			local function push(rel: string, text: string)
				write(rel, text)
				git(`{abs}/arch`, { "add", "-A" })
				git(`{abs}/arch`, { "commit", "-q", "-m", `edit {rel}` })
				git(`{abs}/arch`, { "push", "-q", "origin", "HEAD:main" })
			end
			local checks = `{abs}/checks.json`
			local function setChecks(conclusion: string)
				fs.writeFile(
					checks,
					serde.encode(
						"json",
						runs({ { "lint", "completed", "success" }, { "checks", "completed", conclusion } })
					)
				)
			end
			local function gate(cmd: string): string
				local res = process.exec("lune", {
					"run",
					"tools/idle_gate",
					cmd,
					"C",
					"--repo",
					`{abs}/work`,
					"--state",
					`{abs}/gate-C`,
					"--checks-file",
					checks,
				})
				assert(res.ok, res.stderr)
				return (string.gsub(res.stdout, "%s+$", ""))
			end

			git(abs, { "init", "-q", "--bare", "origin.git" })
			git(`{abs}/origin.git`, { "symbolic-ref", "HEAD", "refs/heads/main" })
			git(abs, { "clone", "-q", `{abs}/origin.git`, "arch" })
			write("coord/architect/STATE.md", "state 1\n")
			write("coord/architect/TASKS.md", "tasks 1\n")
			push("coord/coder/CLAIMS-B.md", "T-1 claimed by B\n")
			git(abs, { "clone", "-q", `{abs}/origin.git`, "work" })
			setChecks("success")

			expect.truthy(string.find(gate("mark"), "^marked %x+"), "mark")
			expect.equal(gate("poll"), "sleep nothing watched changed")
			push("coord/architect/STATE.md", "state 2\n")
			expect.equal(gate("poll"), "sleep nothing watched changed", "STATE-only commit: no iteration")
			push("coord/architect/TASKS.md", "tasks 1\nnew line\n")
			expect.equal(gate("poll"), "wake watched: coord/architect/TASKS.md", "a new TASKS line")
			gate("mark")
			expect.equal(gate("poll"), "sleep nothing watched changed", "after the mark")
			push("coord/coder/CLAIMS-B.md", "T-1 claimed by B\nT-1 released\n")
			expect.equal(gate("poll"), "wake watched: coord/coder/CLAIMS-B.md", "a CLAIMS release")
			gate("mark")
			setChecks("failure")
			expect.truthy(string.find(gate("poll"), "^wake red main %x+"), "a red main")
			expect.equal(gate("poll"), "sleep nothing watched changed", "the same red head wakes once")
			setChecks("success")
			push("coord/architect/STATE.md", "state 3\n")
			expect.equal(gate("poll"), "sleep nothing watched changed", "green again, STATE-only")
			-- a broken repo sleeps, never wakes
			local bad = process.exec("lune", {
				"run",
				"tools/idle_gate",
				"poll",
				"C",
				"--repo",
				`{abs}/missing`,
				"--state",
				`{abs}/gate-C`,
				"--no-red",
			})
			expect.equal(bad.code, 0)
			expect.truthy(string.find(bad.stdout, "^sleep gate error"), bad.stdout)
			fs.removeDir(root)
		end,
		{ slow = true }
	)

	test(
		"source rows: both loops use the gate with IdleGate's steps; the old wake-on-any-Architect-commit is gone",
		function()
			local ps = fs.readFile("tools/coder-loop.ps1")
			local steps = table.concat(IdleGate.STEPS, ", ")
			expect.truthy(string.find(ps, `$IdleSteps      = @({steps})`, 1, true), "ps1 steps")
			expect.truthy(
				string.find(ps, `$PollEvery      = {IdleGate.PollEvery} `, 1, true),
				"ps1 poll period"
			)
			for _, s in
				{ 'Invoke-Gate "mark"', 'Invoke-Gate "poll"', "lune run tools/idle_gate", "$idleStreak++" }
			do
				expect.truthy(string.find(ps, s, 1, true), `ps1: {s}`)
			end
			local sh = fs.readFile("tools/coder-loop.sh")
			expect.truthy(
				string.find(sh, `IDLE_STEPS=({table.concat(IdleGate.STEPS, " ")})`, 1, true),
				"sh steps"
			)
			expect.truthy(
				string.find(sh, `POLL_EVERY=$\{POLL_EVERY:-{IdleGate.PollEvery}}`, 1, true),
				"sh poll period"
			)
			for _, s in
				{ "gate mark", "gate poll", "lune run tools/idle_gate", "idle_streak=$((idle_streak + 1))" }
			do
				expect.truthy(string.find(sh, s, 1, true), `sh: {s}`)
			end
			for _, src in { ps, sh } do
				expect.equal(
					string.find(src, "--grep", 1, true),
					nil,
					"no wake on any Architect commit (STATE-only)"
				)
				expect.equal(string.find(src, "IdleSleep", 1, true), nil, "no fixed idle sleep")
				expect.equal(string.find(src, "IDLE_SLEEP", 1, true), nil, "no fixed idle sleep")
			end
		end
	)
end
