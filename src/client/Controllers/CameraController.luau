--!strict
-- CameraController (T-028): mouse-locked over-the-shoulder aim camera + centre crosshair (GDD 2, 3.4-3.6).
--
-- Replaces Roblox's default camera (Camera.CameraType = Scriptable), so RMB (bump stance / block / feint) no longer
-- swings the view and touches aim with the crosshair: ActionController still reads Workspace.CurrentCamera.CFrame
-- .LookVector, which is this camera's look. Maths in shared/CameraMath (tested); numbers in Config.Camera.
--
--   * Mouse lock is active while Config.Camera.LockMouse and not (FreeMouse held, a TextBox focused, the Roblox menu
--     open). While active, MouseBehavior = LockCenter and the icon is hidden every frame (other scripts may reset them)
--     and UserInputService:GetMouseDelta() turns the camera. Otherwise the cursor is free and the angles stay put.
--   * Mouse wheel zooms between MinZoom and MaxZoom by ZoomStep.
--   * Position = CameraMath.desiredPosition, pulled in front of obstacles by a ray from the focus (player characters
--     and the hitbox visuals excluded; the ball / landing marker are CanQuery = false).
--   * Config.Camera.LockMouse = false leaves Roblox's default camera in charge (pre-T-028 behaviour, no crosshair);
--     GetLook / GetYaw then report that camera's look.
--   * Character facing (Config.Camera.FaceCamera) is CharacterController's job; it reads GetLook.
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.CameraLook BindableEvent (yaw, pitch) in degrees sets
-- the angles, because MCP can't produce GetMouseDelta reliably.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local CameraMath = require(ReplicatedStorage.Shared.CameraMath)
local Config = require(ReplicatedStorage.Shared.Config)
local InputController = require(script.Parent.InputController)

local CameraController = {}

local CAM = Config.Camera
local player = Players.LocalPlayer

local yaw = 0
local pitch = 0
local distance = CAM.Distance
local lockActive = false
local crosshair: Frame
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

local function rgb(c: { R: number, G: number, B: number }): Color3
	return Color3.fromRGB(c.R, c.G, c.B)
end

local function rootOf(character: Model?): BasePart?
	if not character then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function wantsLock(): boolean
	return CAM.LockMouse
		and not InputController:IsDown("FreeMouse")
		and UserInputService:GetFocusedTextBox() == nil
		and not GuiService.MenuIsOpen
end

local function refreshRayFilter()
	local exclude: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	local hitboxes = Workspace:FindFirstChild("NetHitboxes")
	if hitboxes then
		table.insert(exclude, hitboxes)
	end
	rayParams.FilterDescendantsInstances = exclude
end

local function step()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end

	lockActive = wantsLock()
	if lockActive then
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		UserInputService.MouseIconEnabled = false
		local delta = UserInputService:GetMouseDelta()
		yaw, pitch = CameraMath.applyDelta(
			yaw,
			pitch,
			delta.X,
			delta.Y,
			CAM.YawDegreesPerPixel,
			CAM.PitchDegreesPerPixel,
			CAM.MaxPitch
		)
	else
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
	end
	crosshair.Visible = lockActive

	local root = rootOf(player.Character)
	if not root then
		return
	end
	local focus = root.Position + Vector3.new(0, CAM.FocusHeight, 0)
	local desired = CameraMath.desiredPosition(focus, yaw, pitch, distance, CAM.ShoulderRight)
	refreshRayFilter()
	local hit = Workspace:Raycast(focus, desired - focus, rayParams)
	local hitDistance = if hit then (hit.Position - focus).Magnitude else nil
	local pos = CameraMath.pullIn(focus, desired, hitDistance, CAM.CollisionPadding, CAM.MinDistance)
	camera.CFrame = CFrame.new(pos) * CameraMath.rotation(yaw, pitch)
	camera.Focus = CFrame.new(focus)
end

local function onCharacter(character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if root and root:IsA("BasePart") then
		yaw = CameraMath.yawFromLook(root.CFrame.LookVector)
		pitch = 0
	end
	local camera = Workspace.CurrentCamera
	if camera then
		camera.CameraType = Enum.CameraType.Scriptable
	end
end

local function buildCrosshair()
	local gui = Instance.new("ScreenGui")
	gui.Name = "NetCrosshair"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	local dot = Instance.new("Frame")
	dot.Name = "Dot"
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.5)
	dot.Size = UDim2.fromOffset(CAM.CrosshairSize, CAM.CrosshairSize)
	dot.BackgroundColor3 = rgb(CAM.CrosshairColour)
	dot.BorderSizePixel = 0
	dot.Visible = false
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = CAM.CrosshairStroke
	stroke.Color = rgb(CAM.CrosshairStrokeColour)
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = dot
	dot.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")
	crosshair = dot
end

-- Current yaw in degrees (0 = looking along -Z).
function CameraController:GetYaw(): number
	if not CAM.LockMouse then
		local camera = Workspace.CurrentCamera
		return if camera then CameraMath.yawFromLook(camera.CFrame.LookVector) else yaw
	end
	return yaw
end

-- Current unit look direction of the camera.
function CameraController:GetLook(): Vector3
	if not CAM.LockMouse then
		local camera = Workspace.CurrentCamera
		return if camera then camera.CFrame.LookVector else CameraMath.lookVector(yaw, pitch)
	end
	return CameraMath.lookVector(yaw, pitch)
end

-- Is the mouse lock (and so the crosshair) active this frame?
function CameraController:IsMouseLocked(): boolean
	return lockActive
end

function CameraController:Init() end

function CameraController:Start()
	if not CAM.LockMouse then
		return -- Roblox's default camera stays in charge
	end
	buildCrosshair()

	UserInputService.InputChanged:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed or input.UserInputType ~= Enum.UserInputType.MouseWheel then
			return
		end
		distance = math.clamp(distance - input.Position.Z * CAM.ZoomStep, CAM.MinZoom, CAM.MaxZoom)
	end)

	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
	RunService:BindToRenderStep("NetCamera", Enum.RenderPriority.Camera.Value, step)

	if RunService:IsStudio() then
		local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
		folder.Name = "NetDebugClient"
		folder.Parent = ReplicatedStorage
		local look = Instance.new("BindableEvent")
		look.Name = "CameraLook"
		look.Event:Connect(function(newYaw: unknown, newPitch: unknown)
			if type(newYaw) ~= "number" or type(newPitch) ~= "number" then
				warn("CameraLook(yaw: number, pitch: number)")
				return
			end
			yaw = newYaw
			pitch = math.clamp(newPitch, -CAM.MaxPitch, CAM.MaxPitch)
		end)
		look.Parent = folder
	end
end

return CameraController
