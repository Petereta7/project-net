--!strict
-- T-066 / T-106 offline check of the dive (lune run tools/dive_fit): samples the dive one-shot as BodyAnimator plays it
-- (tests/DiveSample: spline keys, R15 forward kinematics) at 60 fps for both reach sides and prints the stagnant-joint /
-- smoothness report, floor contact order, chin, arch, the reach hand on the floor from Contact and the lowest points
-- (R-021 / R-024 / T-106). The key angles: lune run tools/dive_pancake_fit check. `lune run tools/dive_fit frames`
-- also prints every frame. Not part of the game build.

local roblox = require("@lune/roblox") :: any
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame" } do
	globals[name] = roblox[name]
end

local DiveSample = require("../tests/DiveSample")

local function f(x: number?): string
	return if x then string.format("%7.3f", x) else "    nil"
end

for _, mirror in { false, true } do
	local tl = DiveSample.timeline(mirror)
	print(`== dive {if mirror then "left (mirrored)" else "right"} — keys to {f(tl.finish)} s`)
	if process.args[1] == "frames" and not mirror then
		for i = 0, math.floor(tl.finish * 60) do
			local t = i / 60
			local rig = DiveSample.fk(DiveSample.pose(tl, t))
			print(
				string.format(
					"%.3f face %+6.1f reach %+.3f support %+.3f fore %+.3f chest %+.3f belly %+.3f thighTop %+.3f",
					t,
					DiveSample.facePitch(rig),
					DiveSample.lowest(rig.RightHand),
					DiveSample.lowest(rig.LeftHand),
					math.min(DiveSample.lowest(rig.RightLowerArm), DiveSample.lowest(rig.LeftLowerArm)),
					DiveSample.lowest(rig.UpperTorso),
					DiveSample.lowest(rig.LowerTorso),
					math.min(
						DiveSample.lowestEnd(rig.RightUpperLeg, true),
						DiveSample.lowestEnd(rig.LeftUpperLeg, true)
					)
				)
			)
		end
	end
	local rep = DiveSample.report(tl)
	for _, name in DiveSample.UPPER do
		print(
			string.format(
				"  %-14s min speed %7.1f deg/s @ %.3f  still frames %d   max frame jump %7.1f deg/s @ %.3f",
				name,
				rep.minSpeed[name] or -1,
				rep.minSpeedAt[name] or -1,
				rep.stillRun[name] or 0,
				rep.maxJump[name] or -1,
				rep.maxJumpAt[name] or -1
			)
		)
	end
	print(`  face min {f(rep.minFace)} @ {f(rep.minFaceAt)}   slide Waist max {f(rep.maxWaist)}`)
	print(
		`  reach hand (Contact .. recovery) max {f(rep.maxReachHand)} @ {f(rep.maxReachHandAt)}   lowest hand {f(
			rep.minHand
		)} @ {f(rep.minHandAt)}   lowest forearm {f(rep.minForearm)} @ {f(rep.minForearmAt)}`
	)
	print(
		`  lowest part {f(rep.minAll)} @ {f(rep.minAllAt)} ({rep.minAllPart})   lowest leg {f(rep.minLegAll)}`
	)
	local order = ""
	for _, part in { "hands", "chest", "stomach", "hips" } do
		order ..= ` {part} {f(rep.firstTouch[part])}`
	end
	print(`  first floor touch:{order}`)
end
