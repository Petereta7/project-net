--!strict
-- R-167: ControlsPath (which call turns the character's controls off under InputController:BlockControls).
-- Mutation sweep (STANDBY, Coder C, Dec 5): 25 hand-written mutants of src/shared/ControlsPath.luau (pick's gates / order /
-- warn flags / dropped branches, the WARNING text, contextEnabled's blocked / current / ownedOff branches and each return)
-- vs this spec (the only one that requires it): 20 killed before; the two `mutation:` rows below kill the other real ones.
-- Equivalent (3), all in branches where the swapped value is already the returned one: `return false, ownedOff` ->
-- `return current, ownedOff` (current is false there); `return current, false` -> `return current, ownedOff` (ownedOff is
-- false there); `if ownedOff` -> `if ownedOff and not current` (an on context falls through to `return current, false`,
-- which is the same (true, false)).
local fs = require("@lune/fs")

local ControlsPath = require("../src/shared/ControlsPath")
local expect = require("./expect")

-- Source with `--` comments removed, so a row can't pass on a comment.
local function code(path: string): string
	local src = string.gsub(fs.readFile(path), "%-%-%[(=*)%[.-%]%1%]", "")
	return (string.gsub(src, "%-%-[^\n]*", ""))
end

return function(test)
	test("R-167 pick: old GetControls first, then the CharacterContext, else none + warn", function()
		local rows = {
			{ old = true, context = false, path = "old", warn = false, why = "classic PlayerModule" },
			{
				old = true,
				context = true,
				path = "old",
				warn = false,
				why = "both: the old path keeps T-107's behaviour",
			},
			{
				old = false,
				context = true,
				path = "context",
				warn = false,
				why = "new PlayerModule (this engine build)",
			},
			{
				old = false,
				context = false,
				path = "none",
				warn = true,
				why = "nothing found: the sink alone",
			},
		}
		for _, r in rows do
			local p = ControlsPath.pick({ old = r.old, context = r.context })
			expect.equal(p.path, r.path, r.why)
			expect.equal(p.warn, r.warn, r.why)
		end
	end)

	test("R-167 contextEnabled: block turns it off and owns it; release restores only our own", function()
		-- (blocked, current, ownedOff) -> (value, ownedOff)
		local rows = {
			{ true, true, false, false, true, "block: on -> off, ours" },
			{ true, false, true, false, true, "block again (second owner): stays off, still ours" },
			{ true, false, false, false, false, "block: someone else had it off -> off, not ours" },
			{ true, true, true, false, true, "re-enabled under us (respawn): off again, ours" },
			{ false, false, true, true, false, "release: ours -> back on" },
			{ false, false, false, false, false, "release: not ours -> stays off" },
			{ false, true, false, true, false, "release: already on -> on" },
			{
				false,
				true,
				true,
				true,
				false,
				"release: ours but already back on (respawn) -> on, ownership cleared",
			},
		}
		for _, r in rows do
			local value, owned = ControlsPath.contextEnabled(r[1], r[2], r[3])
			expect.equal(value, r[4], r[6])
			expect.equal(owned, r[5], r[6])
		end
		-- a lock / unlock cycle ends where it started
		local v, o = ControlsPath.contextEnabled(true, true, false)
		v, o = ControlsPath.contextEnabled(false, v, o)
		expect.equal(v, true)
		expect.equal(o, false)
	end)

	test("mutation: the warning is the one InputController prints once, naming the sink and R-167", function()
		expect.equal(
			ControlsPath.WARNING,
			"[NET] controls: no disable path; relying on the input sink (R-167)"
		)
	end)

	test("mutation: a release clears ownership even when the context is already back on", function()
		-- kills `return true, current` in the owned release branch (the 8th truth-table row above, alone)
		local value, owned = ControlsPath.contextEnabled(false, true, true)
		expect.equal(value, true)
		expect.equal(owned, false, "a stale ownership would turn it back on after another script's off")
	end)

	test("R-167 InputController routes through ControlsPath and keeps the sink layer", function()
		local src = code("src/client/Controllers/InputController.luau")
		expect.truthy(
			string.find(src, "ControlsPath.pick(", 1, true) ~= nil,
			"applyControls uses ControlsPath.pick"
		)
		expect.truthy(
			string.find(src, "ControlsPath.contextEnabled(", 1, true) ~= nil,
			"context restore rule"
		)
		expect.truthy(string.find(src, "CharacterContext", 1, true) ~= nil, "the new PlayerModule's context")
		expect.truthy(
			string.find(src, "warn(ControlsPath.WARNING)", 1, true) ~= nil,
			"warns when none is found"
		)
		expect.truthy(
			string.find(src, "BindActionAtPriority(", 1, true) ~= nil,
			"the CAS sink stays the first layer"
		)
	end)
end
