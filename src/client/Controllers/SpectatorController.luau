--!strict
-- SpectatorController (T-118 part A, GDD 2b): the local player's spectator state on the client.
--
-- The server sets the Player attribute NetRole ("Player" | "Spectator", OwnerMenuModel.role); only the owner can change
-- it (OwnerCommand). While "Spectator":
--   * the character's controls are off (InputController:BlockControls "Spectator": WASD / Space don't walk it; the
--     server parks it beside the court) and every gameplay press is dropped (menu mode "Spectator": only Menu / FreeMouse
--     stay; the server refuses a spectator's touches and actions anyway, reason `spectator`);
--   * CameraController flies the free camera (CameraMath.cameraMode "spectate");
--   * a small banner says "SPECTATING — WASD / Q / E, hold right mouse to look".
-- Back to "Player" undoes each step (the camera eases back to the aim camera). The state follows the attribute only, so
-- a respawn or a reconnect keeps it, and leaving the game needs no cleanup.
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.SpectatorDebug BindableFunction () -> { role, active,
-- banner } (what the client applied; the server's role is the attribute).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local OwnerMenuModel = require(ReplicatedStorage.Shared.OwnerMenuModel)
local ActionController = require(script.Parent.ActionController)
local CharacterController = require(script.Parent.CharacterController)
local InputController = require(script.Parent.InputController)

local OWNER = "Spectator"

local SpectatorController = {}

local player = Players.LocalPlayer
local active = false
local banner: ScreenGui? = nil

local function setBanner(on: boolean)
	local existing = banner
	if not on then
		banner = nil
		if existing then
			existing:Destroy()
		end
		return
	end
	if existing then
		return
	end
	local screen = Instance.new("ScreenGui")
	screen.Name = "NetSpectating"
	screen.ResetOnSpawn = false
	screen.DisplayOrder = 40
	local label = Instance.new("TextLabel")
	label.Name = "Banner"
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0, Config.HUD.SpectatorTop) -- R-174: below the score / set banner / practice lines
	label.Size = UDim2.fromOffset(Config.HUD.SpectatorWidth, Config.HUD.SpectatorHeight)
	label.BackgroundColor3 = Color3.fromRGB(25, 60, 110)
	label.BackgroundTransparency = 0.2
	label.BorderSizePixel = 0
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 16
	label.Text = OwnerMenuModel.SPECTATOR_BANNER
	label.Parent = screen
	screen.Parent = player:WaitForChild("PlayerGui")
	banner = screen
end

local function apply()
	local now = OwnerMenuModel.role(player:GetAttribute(OwnerMenuModel.ROLE_ATTRIBUTE)) == "Spectator"
	if now == active then
		return
	end
	active = now
	InputController:SetMenuOpen(now, OWNER) -- R-115: its releases are "forced" (no touch)
	if now then
		ActionController:DropAll() -- R-115: no charge or armed touch survives into Spectator
		CharacterController:DropAll() -- R-134: nor the dive's lunge or a jump charge
	end
	InputController:BlockControls(OWNER, now)
	setBanner(now)
	print(string.format("[NET] Role %s (T-118)", if now then "Spectator" else "Player"))
end

function SpectatorController:IsSpectating(): boolean
	return active
end

function SpectatorController:Init() end

function SpectatorController:Start()
	player:GetAttributeChangedSignal(OwnerMenuModel.ROLE_ATTRIBUTE):Connect(apply)
	apply()

	if RunService:IsStudio() then
		local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
		folder.Name = "NetDebugClient"
		folder.Parent = ReplicatedStorage
		local fn = Instance.new("BindableFunction")
		fn.Name = "SpectatorDebug"
		fn.OnInvoke = function(): any
			return {
				role = OwnerMenuModel.role(player:GetAttribute(OwnerMenuModel.ROLE_ATTRIBUTE)),
				active = active,
				banner = banner ~= nil,
			}
		end
		fn.Parent = folder
	end
end

return SpectatorController
