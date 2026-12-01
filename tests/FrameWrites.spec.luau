--!strict
-- T-139 static read: per-frame writes that are skipped when nothing changed (behaviour-neutral fixes).
--   * CameraController writes rayParams.FilterDescendantsInstances only when the excluded list changes
--     (CameraMath.sameList).
--   * HitboxVisualizer writes a hidden hitbox part's Parent only when it is not already nil.

local fs = require("@lune/fs")
local CameraMath = require("../src/shared/CameraMath")
local expect = require("./expect")

local function strip(src: string): string
	return (string.gsub(string.gsub(src, "%-%-[^\n]*", ""), "%s+", " "))
end

-- Every `<x>.Parent = nil` write in the source that is not inside an `if <x>.Parent ~= nil then` guard.
local function unguardedParentNil(src: string): { string }
	local bad = {}
	local flat = strip(src)
	local from = 1
	while true do
		local s, e, target = string.find(flat, "([%w_%.]+)%.Parent = nil", from)
		if not s then
			break
		end
		local before = string.sub(flat, math.max(1, s - 80), s - 1)
		local guard = `if {target}.Parent ~= nil then `
		if string.sub(before, -#guard) ~= guard then
			table.insert(bad, target)
		end
		from = e + 1
	end
	return bad
end

-- The filter write must sit inside a `not CameraMath.sameList(` guard.
local function filterGuarded(src: string): boolean
	local flat = strip(src)
	local s = string.find(flat, "rayParams.FilterDescendantsInstances = exclude", 1, true)
	if not s then
		return false
	end
	local before = string.sub(flat, math.max(1, s - 80), s - 1)
	return string.find(before, "if not CameraMath.sameList(exclude, rayExcluded) then", 1, true) ~= nil
end

return function(test)
	test("sameList: same items in the same order", function()
		local a, b, c = {}, {}, {}
		expect.equal(CameraMath.sameList({}, {}), true)
		expect.equal(CameraMath.sameList({ a, b }, { a, b }), true)
		expect.equal(CameraMath.sameList({ a, b }, { b, a }), false, "order matters")
		expect.equal(CameraMath.sameList({ a, b }, { a, b, c }), false, "a new character")
		expect.equal(CameraMath.sameList({ a, b, c }, { a, b }), false, "a character left")
		expect.equal(CameraMath.sameList({ a, b }, { a, c }), false, "a respawned character (new model)")
		expect.equal(CameraMath.sameList({ a }, {}), false)
	end)

	test("CameraController writes the ray filter only when the list changed", function()
		local src = fs.readFile("src/client/Controllers/CameraController.luau")
		expect.truthy(filterGuarded(src), "guarded filter write")
		expect.truthy(
			string.find(strip(src), "rayExcluded = exclude", 1, true) ~= nil,
			"the written list is kept"
		)
		-- Mutation: the old unconditional write is caught.
		local mutated = string.gsub(src, "if not CameraMath%.sameList%(exclude, rayExcluded%) then", "do")
		expect.equal(filterGuarded(mutated), false, "mutation caught")
	end)

	test("HitboxVisualizer: every Parent = nil write on a hitbox part is guarded", function()
		local src = fs.readFile("src/client/Controllers/HitboxVisualizer.luau")
		local bad = unguardedParentNil(src)
		expect.equal(#bad, 0, `unguarded: {table.concat(bad, ", ")}`)
		-- Mutation: hideAll without its guard is caught.
		local mutated = string.gsub(
			src,
			"if v%.part%.Parent ~= nil then %-%- T%-139 static read[^\n]*\n%s*v%.part%.Parent = nil\n%s*end",
			"v.part.Parent = nil",
			1
		)
		expect.truthy(mutated ~= src, "mutation applied")
		expect.equal(#unguardedParentNil(mutated), 1, "mutation caught")
	end)
end
