--!strict
-- T-180 part 3 offline silhouette check of the run cycle (lune run tools/run_fit [Key.Field=value ...]): poses the run at
-- the clip's four compared frames (f1 / f5 = step B, f9 / f13 = step A; 33 ms and 167 ms after the step switch, as in
-- part 2's Studio pairs) on the T062 rig (tests/RigFK) and projects every part's corners through the clip camera's
-- direction (horizontal, near side, Angle degrees off the running line; part 2: 78). Prints per frame: head top ÷ hip
-- height above the lowest sole (clip ~2.1 / 2.9 / 2.7 / 2.7), silhouette width ÷ height (clip 1.84 / 1.88 / 2.27 / 2.12),
-- and the forward hand's top above / below the head's centre (part 2: the arm hid the head at f9 / f13). Overrides are
-- Tune keys under Anim.Run, e.g. `Start.FrontShoulder=122 Bob=0.3`. An orthographic projection: Studio's perspective
-- pairs read a little differently, so the Studio re-capture stays the bar. Not part of the game build.
-- T-180 part 5 (pick run-on, "lower the front arm"): a second table per frame for the forward arm: the upper arm's
-- world angle above horizontal, the elbow's height above the chin (the head's bottom; - = below it) and above the
-- chest (the UpperTorso's centre), and the hand's centre out from the chest's midline along the trunk's side axis
-- (+ = out on its own side, - = across the chest), the hand's height above the chest, and tests/ClipCamera's offline
-- stand-in for the Studio head-ray check (of 162; part 5 aims for >= 30 at f9 / f13).

local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end

local ClipCamera = require("../tests/ClipCamera")
local RigFK = require("../tests/RigFK")
local RunCycle = require("../src/shared/RunCycle")
local Tune = require("../src/shared/Tune")

local ANGLE = 78
local CLIP = {
	{ name = "f1", phase = 1 + 0.033 / 0.267, ratio = 2.1, wh = 1.84 },
	{ name = "f5", phase = 1 + 0.167 / 0.267, ratio = 2.9, wh = 1.88 },
	{ name = "f9", phase = 0.033 / 0.267, ratio = 2.7, wh = 2.27 },
	{ name = "f13", phase = 0.167 / 0.267, ratio = 2.7, wh = 2.12 },
}

local over: { [string]: number } = {}
for _, a in process.args do
	local k, v = string.match(a, "^([%w%.]+)=(%-?[%d%.]+)$")
	if k and v then
		if k == "Angle" then
			ANGLE = tonumber(v) :: number
		else
			over["Anim.Run." .. k] = tonumber(v) :: number
		end
	else
		error(`run_fit: bad argument {a} (want Key.Field=number)`)
	end
end

local function corners(cf: CFrame, size: Vector3): { Vector3 }
	local out = {}
	local h = size / 2
	for _, x in { -1, 1 } do
		for _, y in { -1, 1 } do
			for _, z in { -1, 1 } do
				table.insert(out, cf:PointToWorldSpace(Vector3.new(h.X * x, h.Y * y, h.Z * z)))
			end
		end
	end
	return out
end

Tune.withOverrides(over, function()
	local p = RunCycle.params()
	local G = RunCycle.T062
	-- the rig runs toward -Z; the image's horizontal axis for a camera Angle degrees off the running line
	local a = math.rad(ANGLE)
	local right = Vector3.new(math.sin(a), 0, -math.cos(a))
	print(string.format("run_fit: camera %d deg off the running line; overrides %d", ANGLE, #(function()
		local n = {}
		for k in over do
			table.insert(n, k)
		end
		return n
	end)()))
	print("frame  head/hip (clip)   w/h (clip)   fwd hand top - head centre   hipY   headTopY")
	for _, f in CLIP do
		local rig: any = RigFK.fk(RunCycle.pose(f.phase, p, G), false, "T062", nil, nil, true)
		local lowY, hiY, minU, maxU = math.huge, -math.huge, math.huge, -math.huge
		for part, v in rig do
			if part ~= "HumanoidRootPart" then
				for _, c in corners(v.cf, RigFK.size(part, "T062")) do
					lowY = math.min(lowY, c.Y)
					hiY = math.max(hiY, c.Y)
					local u = c:Dot(right)
					minU = math.min(minU, u)
					maxU = math.max(maxU, u)
				end
			end
		end
		local headTop = -math.huge
		for _, c in corners(rig.Head.cf, RigFK.size("Head", "T062")) do
			headTop = math.max(headTop, c.Y)
		end
		local hipY = rig.LowerTorso.cf.Position.Y
		-- step A (phase < 1): left arm forward; step B: right
		local hand = if f.phase < 1 then "LeftHand" else "RightHand"
		local handTop = -math.huge
		for _, c in corners(rig[hand].cf, RigFK.size(hand, "T062")) do
			handTop = math.max(handTop, c.Y)
		end
		print(
			string.format(
				"%-5s  %5.2f (%3.1f)      %4.2f (%4.2f)   %+6.2f                       %5.2f  %5.2f",
				f.name,
				(headTop - lowY) / (hipY - lowY),
				f.ratio,
				(maxU - minU) / (hiY - lowY),
				f.wh,
				handTop - rig.Head.cf.Position.Y,
				hipY - lowY,
				headTop - lowY
			)
		)
	end
	print(
		"frame  upper arm deg   elbow - chin   elbow - chest   hand out from midline   hand - chest   head rays /162"
	)
	for _, f in CLIP do
		local rig: any = RigFK.fk(RunCycle.pose(f.phase, p, G), false, "T062", nil, nil, true)
		local side = if f.phase < 1 then "Left" else "Right"
		local arm = ClipCamera.arm(rig, side, "T062")
		print(
			string.format(
				"%-5s  %+6.1f          %+6.2f         %+6.2f          %+6.2f                  %+6.2f         %3d",
				f.name,
				arm.elevation,
				arm.elbowChin,
				arm.elbowChest,
				arm.handOut,
				arm.handChest,
				ClipCamera.headRays(rig, "T062")
			)
		)
	end
	-- RunCycle.spec row 16's measure: the head's height peak to peak over one cycle, % of standing height
	local lo, hi = math.huge, -math.huge
	for i = 0, 479 do
		local rig: any = RigFK.fk(RunCycle.pose(i / 240, p, G), false, "T062", nil, nil, true)
		local y = rig.Head.cf.Position.Y
		lo, hi = math.min(lo, y), math.max(hi, y)
	end
	print(
		string.format(
			"head Y peak to peak %.3f stud = %.1f %% of 5.187 (row 16 bar 6 %%)",
			hi - lo,
			(hi - lo) / 5.18745 * 100
		)
	)
end)
