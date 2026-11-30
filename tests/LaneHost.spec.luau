--!strict
-- T-121: moving a Coder lane between computers (tests/LaneHost): host parse, the leave decision, the WIP branch
-- name picker, the claim-release line and the apply-only-when-clean rule.

local LaneHost = require("./LaneHost")
local expect = require("./expect")

local CLAIMS = table.concat({
	"T-119 (check_all --host ...) claimed by C @ 2026-11-29 21:36 local",
	"R-109 (resumed ...) claimed by B @ 2026-11-30 05:41 PST",
	"T-121 (move a lane ...) claimed by C @ 2026-11-30 06:10 local",
}, "\n")

return function(test)
	test(
		"parseHost: missing / empty / garbage = any computer; a name (with or without the time) = that name",
		function()
			expect.equal(LaneHost.parseHost(nil), nil, "missing file")
			expect.equal(LaneHost.parseHost(""), nil, "empty")
			expect.equal(LaneHost.parseHost("\n\n"), nil, "blank lines")
			expect.equal(LaneHost.parseHost("move A to the laptop please"), nil, "a sentence is garbage")
			expect.equal(LaneHost.parseHost("<<<<<<< HEAD"), nil, "conflict marker")
			expect.equal(LaneHost.parseHost("PC/LAPTOP @ now"), nil, "slash")
			expect.equal(LaneHost.parseHost(string.rep("A", 64)), nil, "too long")
			expect.equal(LaneHost.parseHost("DESKTOP-K3J9 @ 2026-11-30 08:00 local\n"), "DESKTOP-K3J9")
			expect.equal(
				LaneHost.parseHost("laptop-ahmet"),
				"LAPTOP-AHMET",
				"hand-edited on github.com, lower case"
			)
			expect.equal(
				LaneHost.parseHost("  LAPTOP-AHMET  \r\nsecond line ignored"),
				"LAPTOP-AHMET",
				"CRLF + spaces"
			)
		end
	)

	test("decide: leave only when the file names another valid computer", function()
		expect.equal(LaneHost.decide(nil, "DESKTOP-K3J9").move, false, "missing")
		expect.equal(LaneHost.decide("garbage text here", "DESKTOP-K3J9").move, false, "garbage")
		expect.equal(LaneHost.decide("DESKTOP-K3J9 @ t", "DESKTOP-K3J9").move, false, "same")
		expect.equal(LaneHost.decide("desktop-k3j9 @ t", "DESKTOP-K3J9").move, false, "same, other case")
		local d = LaneHost.decide("LAPTOP-AHMET @ t", "DESKTOP-K3J9")
		expect.equal(d.move, true, "other")
		expect.equal(d.other, "LAPTOP-AHMET")
		expect.equal(LaneHost.decide("LAPTOP-AHMET", "").move, false, "this computer unknown: stay")
	end)

	test("hostLine round-trips through parseHost", function()
		local line = LaneHost.hostLine("desktop-k3j9", "2026-11-30 08:00 local")
		expect.equal(line, "DESKTOP-K3J9 @ 2026-11-30 08:00 local\n")
		expect.equal(LaneHost.parseHost(line), "DESKTOP-K3J9")
	end)

	test(
		"wipBranchName: plain name first, then the stamp, then -2, -3 (never reuse a remote or local name)",
		function()
			expect.equal(
				LaneHost.wipBranchName("a", "desktop-k3j9", {}, "20261130-0810"),
				"wip/A-DESKTOP-K3J9"
			)
			expect.equal(
				LaneHost.wipBranchName("A", "DESKTOP-K3J9", { "origin/wip/A-DESKTOP-K3J9" }, "20261130-0810"),
				"wip/A-DESKTOP-K3J9-20261130-0810",
				"remote taken"
			)
			expect.equal(
				LaneHost.wipBranchName(
					"A",
					"DESKTOP-K3J9",
					{ "  remotes/origin/wip/A-DESKTOP-K3J9", "* wip/A-DESKTOP-K3J9-20261130-0810" },
					"20261130-0810"
				),
				"wip/A-DESKTOP-K3J9-20261130-0810-2",
				"both taken (git branch -a forms)"
			)
			expect.equal(
				LaneHost.wipBranchName(
					"A",
					"PC",
					{ "wip/A-PC", "wip/A-PC-s", "refs/heads/wip/A-PC-s-2" },
					"s"
				),
				"wip/A-PC-s-3"
			)
			expect.equal(
				LaneHost.wipBranchName("B", "PC", { "wip/A-PC" }, "s"),
				"wip/B-PC",
				"another lane's branch doesn't block"
			)
		end
	)

	test("branchComputer: lane prefix, stamp cut off, hyphenated names kept", function()
		expect.equal(LaneHost.branchComputer("A", "origin/wip/A-LAPTOP-AHMET"), "LAPTOP-AHMET")
		expect.equal(
			LaneHost.branchComputer("A", "refs/remotes/origin/wip/A-LAPTOP-AHMET-20261130-0810"),
			"LAPTOP-AHMET"
		)
		expect.equal(LaneHost.branchComputer("A", "wip/A-LAPTOP-AHMET-20261130-0810-3"), "LAPTOP-AHMET")
		expect.equal(LaneHost.branchComputer("A", "wip/B-LAPTOP-AHMET"), nil, "other lane")
		expect.equal(LaneHost.branchComputer("A", "main"), nil)
		expect.equal(LaneHost.branchComputer("A", "wip/A-"), nil, "no computer")
	end)

	test("openClaim: the lane's last claim, cleared by a later release of the same item", function()
		expect.equal(LaneHost.openClaim(CLAIMS, "C"), "T-121")
		expect.equal(LaneHost.openClaim(CLAIMS, "B"), "R-109")
		expect.equal(LaneHost.openClaim(CLAIMS, "A"), nil, "no A claim")
		local released = CLAIMS .. "\nT-121 claim released by C (Coder C moved to LAPTOP; no WIP) @ t"
		expect.equal(LaneHost.openClaim(released, "C"), nil, "released")
		local otherRelease = CLAIMS .. "\nT-119 claim released by C (old) @ t"
		expect.equal(
			LaneHost.openClaim(otherRelease, "C"),
			"T-121",
			"a different item's release keeps it open"
		)
		local prefix =
			"R-112 SettingsService (save ...) claimed by C @ t\nR-112 claim released by C (T-118 interrupt) @ t"
		expect.equal(LaneHost.openClaim(prefix, "C"), nil, "release by id prefix")
		expect.equal(LaneHost.openClaim("T-1 claimed by C @ t\r\n", "C"), "T-1", "CRLF, no parenthesis")
	end)

	test(
		"moveLine + movedCount: the release line names the item, the new computer and the WIP branch",
		function()
			local line = LaneHost.moveLine(
				"c",
				"T-121",
				"laptop-ahmet",
				"wip/C-DESKTOP-K3J9",
				"2026-11-30 08:10 local"
			)
			expect.equal(
				line,
				"T-121 claim released by C (Coder C moved to LAPTOP-AHMET; WIP on wip/C-DESKTOP-K3J9) @ 2026-11-30 08:10 local"
			)
			expect.equal(LaneHost.openClaim(CLAIMS .. "\n" .. line, "C"), nil, "the line releases the claim")
			local none = LaneHost.moveLine("A", nil, "PC", nil, "t")
			expect.equal(none, "Coder A moved to PC (no open claim; no WIP) @ t")
			local text =
				table.concat({ CLAIMS, line, none, "Coder A moved to PC2 (no open claim; no WIP) @ t" }, "\n")
			expect.equal(LaneHost.movedCount(text, "C", "LAPTOP-AHMET"), 1)
			expect.equal(LaneHost.movedCount(text, "A", "pc"), 1, "PC2 doesn't count as PC")
			expect.equal(LaneHost.movedCount(text, "B", "PC"), 0, "other lane")
		end
	)

	test("pickApply: newest branch from another computer, only into a clean clone, never twice", function()
		local refs = {
			{ name = "origin/wip/A-DESKTOP-K3J9", sha = "own111" },
			{ name = "origin/wip/A-LAPTOP-AHMET-20261130-0810", sha = "new222" },
			{ name = "origin/wip/A-LAPTOP-AHMET", sha = "old333" },
		}
		local p = LaneHost.pickApply("A", "DESKTOP-K3J9", true, refs, {})
		expect.truthy(p.apply, p.reason)
		expect.equal((p.apply :: LaneHost.Ref).sha, "new222", "skips its own branch, takes the newest other")
		local dirty = LaneHost.pickApply("A", "DESKTOP-K3J9", false, refs, {})
		expect.equal(dirty.apply, nil, "dirty clone: no apply")
		expect.truthy(string.find(dirty.reason, "uncommitted", 1, true), dirty.reason)
		local again = LaneHost.pickApply("A", "DESKTOP-K3J9", true, refs, { new222 = true })
		expect.equal(again.apply, nil, "already applied")
		expect.truthy(string.find(again.reason, "already applied", 1, true), again.reason)
		local own = LaneHost.pickApply("A", "desktop-k3j9", true, { refs[1] }, {})
		expect.equal(own.apply, nil, "only its own branch")
		expect.equal(
			LaneHost.pickApply("B", "DESKTOP-K3J9", true, refs, {}).apply,
			nil,
			"other lane's branches"
		)
	end)
end
