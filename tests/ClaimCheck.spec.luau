--!strict
-- T-160 item 3 (handbook 02 rule M1): the commit-msg claim check (tests/ClaimCheck; IO in tools/hook_claim, installed
-- by tools/setup). Warning only.
local fs = require("@lune/fs")
local ClaimCheck = require("./ClaimCheck")
local expect = require("./expect")

local CLAIMS = table.concat({
	"# Coder C claims",
	"",
	"> Append-only.",
	"T-160 slice 1 = items 3 + 4 (...) claimed by C @ 2026-12-03 15:40 local",
	"A-163 (Q-118: compile gate ...) claimed by C @ 2026-12-03 14:42 local",
	"T-168.1 (pure shared/RunCycle ...) claimed by A",
	"- R-187 claimed by C",
	"see T-999 in the middle of a line (not a claim)",
}, "\n")

local CODE = { "src/shared/Config.luau", "coord/coder/STATUS-C.md" }

return function(test)
	test("T-160 M1: the subject's unit ID, base form; other subjects aren't checked", function()
		local rows: { { any } } = {
			{ "T-160: claim hook", "T-160" },
			{ "T-160 slice 1: claim hook", "T-160" },
			{ "T-168.1: run cycle", "T-168" },
			{ "R-187: fix", "R-187" },
			{ "A-163 (Q-118, Coder C): gate", "A-163" },
			{ "# a git comment\n\nT-12: after comments", "T-12" },
			{ "claim T-160 slice 1 (Coder C)", nil },
			{ "architect: review", nil },
			{ "X-011: results", nil },
			{ "Q-118: question", nil },
			{ "T-1600x", "T-1600" },
			{ "", nil },
		}
		for _, r in rows do
			expect.equal(ClaimCheck.commitId(r[1]), r[2], r[1])
		end
	end)

	test("T-160 M1: claim lines are lines whose first token is the ID (base form)", function()
		local ids = ClaimCheck.claimIds(CLAIMS)
		expect.truthy(ids["T-160"] and ids["A-163"] and ids["T-168"] and ids["R-187"], "claims found")
		expect.equal(ids["T-999"], nil)
		expect.equal(ids["Q-118"], nil)
	end)

	test("T-160 M1: the lane from git config, else the clone folder", function()
		expect.equal(ClaimCheck.laneOf("C\n", "/x/whatever"), "C")
		expect.equal(ClaimCheck.laneOf("b", "/x/whatever"), "B")
		expect.equal(ClaimCheck.laneOf(nil, "C:/Users/Ahmet/Documents/project-net"), "A")
		expect.equal(ClaimCheck.laneOf("", "C:\\Users\\Ahmet\\Documents\\project-net-b"), "B")
		expect.equal(ClaimCheck.laneOf(nil, "C:/Users/Ahmet/OneDrive/Documents/project-net-c/"), "C")
		expect.equal(ClaimCheck.laneOf("Z", "/x/project-net-d"), nil)
		expect.equal(ClaimCheck.laneOf(nil, "/tmp/wt-sweep"), nil)
	end)

	test("T-160 M1: decide warns only for an unclaimed unit commit touching src/ or tests/", function()
		-- Mutation (T-160, seen): make claimIds return {} and the first two nil rows fail.
		expect.equal(ClaimCheck.decide("T-160 slice 1: x", CODE, "C", CLAIMS), nil)
		expect.equal(ClaimCheck.decide("T-168.1: x", { "tests/RunCycle.spec.luau" }, "C", CLAIMS), nil)
		local w = ClaimCheck.decide("T-161: x", CODE, "C", CLAIMS)
		expect.truthy(w and string.find(w, "CLAIMS-C.md has no line starting with T-161", 1, true), w)
		expect.truthy(w and string.find(w, "warning only", 1, true), w)
		-- no src / tests path -> nothing to say
		expect.equal(
			ClaimCheck.decide("T-161: x", { "tools/x.luau", "coord/coder/STATUS-C.md" }, "C", CLAIMS),
			nil
		)
		-- not a unit commit -> nothing to say
		expect.equal(ClaimCheck.decide("refactor: x", CODE, "C", CLAIMS), nil)
		-- unknown lane / unreadable file -> a hint, not a claim warning
		local u = ClaimCheck.decide("T-161: x", CODE, nil, CLAIMS)
		expect.truthy(u and string.find(u, "lane is unknown", 1, true), u)
		local r = ClaimCheck.decide("T-161: x", CODE, "B", nil)
		expect.truthy(r and string.find(r, "CLAIMS-B.md can't be read", 1, true), r)
	end)

	test("T-160 M1: the real CLAIMS files parse (each lane has claim lines)", function()
		for _, lane in { "A", "B", "C" } do
			local file = ClaimCheck.claimsFile(lane)
			expect.truthy(fs.isFile(file), file)
			local n = 0
			for _ in ClaimCheck.claimIds(fs.readFile(file)) do
				n += 1
			end
			expect.truthy(n >= 5, `{file}: {n} claim IDs`)
		end
	end)
end
