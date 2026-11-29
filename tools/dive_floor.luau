-- R-021 Studio harness (paste into MCP execute_luau, datamodel = Client, during Play; not part of the game build).
-- Starts a real key-input dive (NetDebugClient.InputInject "Dive") and samples every PostSimulation from the key press:
-- the root's drop below its standing height, the lowest point of every leg part (oriented-box corners, world Y = height
-- above Court.FLOOR_Y = 0) and of the torso / hands. Prints every frame plus a summary: the lowest leg point over the
-- whole dive and the leg range over the slide window (SLIDE_FROM .. SLIDE_TO s after the key, from the slap on).

local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SLIDE_FROM, SLIDE_TO = 0.31, 0.86 -- T-106: DivePhases.Land .. recovery start (+ one frame each side); the pancake keeps the kick leg up, so read the leg range as "nothing below the floor", not "flat"
local DURATION = 1.3

local char = game.Players.LocalPlayer.Character
local root = char.HumanoidRootPart
local inj = RS.NetDebugClient.InputInject

local LEGS = { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot" }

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

local function legLow(): (number, string)
	local m, who = math.huge, ""
	for _, n in LEGS do
		local v = lowest(char[n])
		if v < m then
			m, who = v, n
		end
	end
	return m, who
end

task.wait(0.5)
root.CFrame = CFrame.lookAt(Vector3.new(-15, root.Position.Y, 0), Vector3.new(-15, root.Position.Y, 10))
task.wait(1)
local standY = root.Position.Y
local rows = {}
local worst, worstAt, worstWho = math.huge, 0, ""
local slideMin, slideMax = math.huge, -math.huge
local t0: number? = nil
local con = RunService.PostSimulation:Connect(function()
	if not t0 then
		return
	end
	local t = os.clock() - t0
	local m, who = legLow()
	if m < worst then
		worst, worstAt, worstWho = m, t, who
	end
	if t >= SLIDE_FROM and t <= SLIDE_TO then
		slideMin, slideMax = math.min(slideMin, m), math.max(slideMax, m)
	end
	table.insert(
		rows,
		string.format(
			"%.3f root%+.2f leg%+.3f %-13s torso%+.2f hands%+.2f",
			t,
			root.Position.Y - standY,
			m,
			who,
			math.min(lowest(char.UpperTorso), lowest(char.LowerTorso)),
			math.min(lowest(char.LeftHand), lowest(char.RightHand))
		)
	)
end)
t0 = os.clock()
inj:Fire("Dive", true)
task.wait()
inj:Fire("Dive", false)
task.wait(DURATION)
con:Disconnect()
table.insert(rows, string.format("WORST leg %+.3f (%s) @ %.3f", worst, worstWho, worstAt))
table.insert(
	rows,
	string.format("SLIDE %.2f-%.2f legs %+.3f .. %+.3f", SLIDE_FROM, SLIDE_TO, slideMin, slideMax)
)
return table.concat(rows, "\n")
