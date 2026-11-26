--!strict
-- T-066 offline check of the dive (lune run tools/dive_fit): samples the dive one-shot as BodyAnimator plays it
-- (tests/DiveSample: spline keys + leg slap, R15 forward kinematics) at 60 fps for both reach sides and prints the
-- stagnant-joint / smoothness report, the hands-together gap, floor contact order, chin, arch and the lowest hand / leg
-- points (R-021 / R-024). `lune run tools/dive_fit frames` also prints every frame. Not part of the game build.

local roblox = require("@lune/roblox") :: any
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "CFrame" } do
	globals[name] = roblox[name]
end

local DiveSample = require("../tests/DiveSample")
local RigFK = require("../tests/RigFK")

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
					"%.3f gap %.2f face %+6.1f hand %+.3f fore %+.3f chest %+.3f belly %+.3f thighTop %+.3f",
					t,
					DiveSample.handGap(rig),
					DiveSample.facePitch(rig),
					math.min(DiveSample.lowest(rig.RightHand), DiveSample.lowest(rig.LeftHand)),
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
	print(`  hands gap max (0.05-0.25) {f(rep.maxGap)}   face min {f(rep.minFace)} @ {f(rep.minFaceAt)}`)
	print(
		`  slide Waist max {f(rep.maxWaist)}   lowest hand {f(rep.minHand)} @ {f(rep.minHandAt)}   hands planted max {f(
			rep.maxHandSlide
		)}   lowest forearm {f(rep.minForearm)} @ {f(rep.minForearmAt)}`
	)
	print(
		`  legs: slide {f(rep.minLeg)} @ {f(rep.minLegAt)} .. {f(rep.maxLegSlide)}   whole dive min {f(
			rep.minLegAll
		)}`
	)
	local order = ""
	for _, part in { "hands", "chest", "stomach", "hips", "thighs" } do
		order ..= ` {part} {f(rep.firstTouch[part])}`
	end
	print(`  first floor touch:{order}`)
end
