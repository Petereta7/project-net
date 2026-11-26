--!strict
-- T-072 input-window matrix (lune run tools/input_windows): every input x state transition at −3 … +3 frames
-- (tests/InputWindows + tests/InputSim over src/shared/InputLogic). ✓ ok, d by design, ? open question, ✗ gap,
-- · n/a. `lune run tools/input_windows notes` also prints each non-✓ cell's note; `... notes 144` (or `... - 30`) runs at
-- another frame rate (T-079, default 60). Not part of the game build.
local process = require("@lune/process")
local roblox = require("@lune/roblox") :: any
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end

local Windows = require("../tests/InputWindows")

local showNotes = process.args[1] == "notes"
local fps = tonumber(process.args[2]) or 60
print(string.format("fps %d", fps))
local header = "| input | transition |"
for _, o in Windows.OFFSETS do
	header ..= string.format(" %+d |", o)
end
print(header)
print("|---|---|" .. string.rep("---|", #Windows.OFFSETS))
local fails = 0
local notes = {}
for _, row in Windows.evaluate(fps) do
	local line = string.format("| %s | %s |", row.case.input, row.case.transition)
	for _, cell in row.cells do
		line ..= " " .. Windows.SYMBOL[cell.status] .. " |"
		if cell.status == "fail" then
			fails += 1
		end
		if cell.note and cell.status ~= "ok" then
			table.insert(
				notes,
				string.format("%s %+d: %s %s", row.case.id, cell.offset, cell.status, cell.note)
			)
		end
	end
	print(line)
end
if showNotes then
	print("")
	for _, n in notes do
		print(n)
	end
end
print(string.format("\n%d gap(s)", fails))
process.exit(if fails > 0 then 1 else 0)
