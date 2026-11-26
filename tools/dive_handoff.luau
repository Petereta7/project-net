-- R-024 Studio harness (paste into MCP execute_luau, datamodel = Client, during Play; not part of the game build).
-- Real key-input dive (NetDebugClient.InputInject "Dive"), sampled every PostSimulation for 1.6 s:
--   * t 1.15 - 1.6: lowest leg point, the largest leg-joint Transform change from the last frame (degrees) and
--     BodyAnimator's NetAnimTraceLine (hold, weights, one-shot, per-leg-joint base mode a / k / i);
--   * t 0.8 - 1.0: lowest hand point.
-- Pass (R-024): legs >= -0.05 and no joint step > 25 deg in 1.15 - 1.6; hands >= -0.05 in 0.8 - 1.0.

local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local char = game.Players.LocalPlayer.Character
local root = char.HumanoidRootPart
local inj = RS.NetDebugClient.InputInject
local LEGS = { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot" }
local JOINTS = { "LeftHip", "LeftKnee", "LeftAnkle", "RightHip", "RightKnee", "RightAnkle" }

local function lowest(part: BasePart): number
	local cf, s = part.CFrame, part.Size / 2
	local m = math.huge
	for _, x in { -1, 1 } do
		for _, y in { -1, 1 } do
			for _, z in { -1, 1 } do
				m = math.min(m, (cf * Vector3.new(x * s.X, y * s.Y, z * s.Z)).Y)
			end
		end
	end
	return m
end

local motors = {}
for _, n in JOINTS do
	motors[n] = char:FindFirstChild(n, true)
end

task.wait(0.5)
root.CFrame = CFrame.lookAt(Vector3.new(-15, root.Position.Y, 0), Vector3.new(-15, root.Position.Y, 10))
task.wait(1)
char:SetAttribute("NetAnimTrace", true)
local rows = {}
local last: { [string]: CFrame } = {}
local legWorst, stepWorst, handWorst = math.huge, 0, math.huge
local t0: number? = nil
local con = RunService.PostSimulation:Connect(function()
	if not t0 then
		return
	end
	local t = os.clock() - t0
	local step, stepWho = 0, ""
	for n, m in motors do
		local cf = m.Transform
		local prev = last[n]
		if prev then
			local _, ang = (prev:Inverse() * cf):ToAxisAngle()
			if math.deg(ang) > step then
				step, stepWho = math.deg(ang), n
			end
		end
		last[n] = cf
	end
	if t >= 0.8 and t <= 1.0 then
		local h = math.min(lowest(char.LeftHand), lowest(char.RightHand))
		handWorst = math.min(handWorst, h)
		table.insert(rows, string.format("%.3f hands%+.3f", t, h))
	end
	if t >= 1.15 then
		local leg = math.huge
		for _, n in LEGS do
			leg = math.min(leg, lowest(char[n]))
		end
		legWorst = math.min(legWorst, leg)
		stepWorst = math.max(stepWorst, step)
		table.insert(
			rows,
			string.format(
				"%.3f leg%+.3f step %5.1f %-10s | %s",
				t,
				leg,
				step,
				stepWho,
				tostring(char:GetAttribute("NetAnimTraceLine"))
			)
		)
	end
end)
t0 = os.clock()
inj:Fire("Dive", true)
task.wait()
inj:Fire("Dive", false)
task.wait(1.6)
con:Disconnect()
char:SetAttribute("NetAnimTrace", nil)
table.insert(
	rows,
	string.format(
		"WORST legs %+.3f  joint step %.1f deg (1.15-1.6)  hands %+.3f (0.8-1.0)",
		legWorst,
		stepWorst,
		handWorst
	)
)
return table.concat(rows, "\n")
