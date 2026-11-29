--!strict
-- T-111 part 1 item 3: save tuned values permanently. Rewrites the matching numbers in src/shared/Config.luau from a
-- Tune.exportLines dump (the tune menu's / hitbox editor's Export, or the "[NET] TUNE ..." lines of the session-end
-- report). Only the numbers change; comments and every other line stay as they are. Unknown paths, values outside the
-- TuneList range, a non-number, or a Config value that isn't a plain number refuse the whole file (nothing is written).
-- Prints a line diff. The logic is tests/TuneApply (pure); this file is only the IO.
--
-- Usage (from the repo root):
--     lune run tools/tune_apply <export file>            apply, print the diff
--     lune run tools/tune_apply <export file> --check    print the diff only, write nothing
-- Then run `lune run tools/check_all` and commit as usual.

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox") :: any

local globals = getfenv()
for _, name in { "Vector3", "CFrame", "Color3", "Enum", "NumberRange", "Vector2", "UDim2", "UDim" } do
	globals[name] = roblox[name]
end

local TuneApply = require("../tests/TuneApply")
local TuneList = require("../src/shared/TuneList")

local CONFIG = "src/shared/Config.luau"

local exportPath: string? = nil
local checkOnly = false
for _, arg in process.args do
	if arg == "--check" then
		checkOnly = true
	elseif exportPath == nil then
		exportPath = arg
	else
		print(`tune_apply: unexpected argument {arg}`)
		process.exit(1)
	end
end
if exportPath == nil then
	print("usage: lune run tools/tune_apply <export file> [--check]")
	process.exit(1)
end
assert(exportPath)
if not fs.isFile(exportPath) then
	print(`tune_apply: no file {exportPath}`)
	process.exit(1)
end

local source = fs.readFile(CONFIG)
local plan = TuneApply.plan(source, fs.readFile(exportPath), TuneList.Entries, TuneList.Pairs)
if not plan.ok then
	print(`tune_apply: REFUSED, {#plan.errors} error(s); {CONFIG} not changed:`)
	for _, e in plan.errors do
		print("  " .. e)
	end
	process.exit(1)
end
for _, line in plan.diff do
	print(line)
end
print(`tune_apply: {plan.changed} number(s) changed, {plan.unchanged} already at that value`)
if checkOnly then
	print("tune_apply: --check, nothing written")
elseif plan.changed > 0 then
	fs.writeFile(CONFIG, plan.source)
	print(`tune_apply: wrote {CONFIG}; now run lune run tools/check_all`)
end
