--!strict
-- T-106 part 2 (lune run tools/dive_played [left]): the §10.7c angles of the dive AS PLAYED offline (the DiveSample
-- spline with its lags and the A-068 kick-hip window, RigFK T062 rig) at each key's time, one row per key, next to the
-- §10.7c target. The Studio live-rig table (coord/coder/STATUS.md T-106 part 2) is compared against these rows: the
-- live numbers should equal them, and both should sit within DiveAngles.TOLERANCE of the target. Not part of the build.

local roblox = require("@lune/roblox") :: any
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame" } do
	globals[name] = roblox[name]
end

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local DiveAngles = require("../tests/DiveAngles")
local DiveSample = require("../tests/DiveSample")
local RigFK = require("../tests/RigFK")

local mirror = process.args[1] == "left"
local tl = DiveSample.timeline(mirror)
local SHORT = { "trunk", "rSh", "rEl", "sSh", "sEl", "stHip", "stKn", "kHip", "kKn" }
print(
	string.format(
		"dive as played offline, reach %s (T062 rig); cells = played / target",
		if mirror then "LEFT" else "RIGHT"
	)
)
print("key            t     " .. table.concat(SHORT, "  "))
for _, k in PoseMath.diveKeys(DiveSample.TOTAL, Config.Anim.DivePhases) do
	local target = DiveAngles.TARGETS[k.pose]
	if target then
		local pose, kickHip = DiveSample.pose(tl, k.t)
		local _, joints = RigFK.fk(pose, nil, DiveSample.RIG, kickHip)
		local a = DiveAngles.measure(joints, mirror)
		local cells = {}
		for _, col in DiveAngles.COLUMNS do
			table.insert(cells, string.format("%.0f/%g", (a :: any)[col], (target :: any)[col]))
		end
		local miss = DiveAngles.misses(a, target)
		print(
			string.format(
				"%-13s %.3f  %s%s",
				k.pose,
				k.t,
				table.concat(cells, " "),
				if #miss > 0 then "  MISS " .. table.concat(miss, ", ") else ""
			)
		)
	end
end
