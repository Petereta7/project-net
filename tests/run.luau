--!strict
-- Lune test runner (T-003). Usage: `lune run tests/run` (optional: `lune run tests/run <substring>` runs only the spec
-- files whose name contains it; CI runs them all)
--
-- Discovers every `tests/*.spec.luau`, runs it, prints PASS/FAIL per test and exits 1 on any failure.
--
-- Spec format: a spec module returns a function that receives `test(name, fn)` and registers its tests:
--     return function(test)
--         test("adds", function() expect.equal(1 + 1, 2) end)
--     end
--
-- Roblox datatypes: Lune's `@lune/roblox` provides real Vector3/CFrame/etc. They are injected into the global
-- environment here, before any spec (and thus any src module) is required, so shared modules can use `Vector3`
-- exactly as in Roblox. `typeof` already reports "Vector3" for them in Lune.
--
-- Requires: src modules use relative string requires (`require("./Config")`), which both Roblox and Lune
-- resolve relative to the requiring file (see Q-001). Specs require src via `require("../src/shared/X")`.

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox") :: any

local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end

type TestFn = () -> ()
type Spec = ((name: string, fn: TestFn) -> ()) -> ()

-- `lune run tests/run` resolves this script relative to the CWD, so read the dir the same way.
local TESTS_DIR = "tests"

local specFiles = {}
for _, entry in fs.readDir(TESTS_DIR) do
	local only = process.args[1]
	if
		string.sub(entry, -10) == ".spec.luau" and (only == nil or string.find(entry, only, 1, true) ~= nil)
	then
		table.insert(specFiles, entry)
	end
end
table.sort(specFiles)

local passed, failed = 0, 0
local failures: { string } = {}

for _, file in specFiles do
	local moduleName = string.sub(file, 1, -6) -- strip ".luau"
	print(`\n{file}`)

	local tests: { { name: string, fn: TestFn } } = {}
	local loadOk, loadErr = pcall(function()
		local spec = (require :: any)("./" .. moduleName) :: Spec
		assert(type(spec) == "function", "spec must return function(test)")
		spec(function(name: string, fn: TestFn)
			table.insert(tests, { name = name, fn = fn })
		end)
	end)
	if not loadOk then
		failed += 1
		local line = `{file}: failed to load: {loadErr}`
		table.insert(failures, line)
		print(`  FAIL  (load) {loadErr}`)
		continue
	end

	for _, t in tests do
		local ok, err = pcall(t.fn)
		if ok then
			passed += 1
			print(`  PASS  {t.name}`)
		else
			failed += 1
			table.insert(failures, `{file} > {t.name}: {err}`)
			print(`  FAIL  {t.name}\n        {err}`)
		end
	end
end

print(`\n[tests] {#specFiles} spec file(s), {passed} passed, {failed} failed`)
if failed > 0 then
	print("\nFailures:")
	for _, line in failures do
		print(`  - {line}`)
	end
	process.exit(1)
end
