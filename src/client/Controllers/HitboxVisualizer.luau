--!strict
-- HitboxVisualizer (T-022, debug): with Config.Debug.ShowHitboxes, draws every touch hitbox that exists in code for
-- every character in the game, plus the ball's collision sphere. Local-only parts (created on this client, so never
-- replicated): Anchored, CanCollide / CanTouch / CanQuery false, CastShadow false, Neon.
--
-- Geometry comes from the same shared functions the touch checks use (TouchMath.receiveHitbox / setHitbox), updated
-- every RenderStepped, so the drawing can't disagree with the real check (the server additionally adds
-- Config.Net.HitTolerance, which is not drawn: the client checks with tolerance 0, like ActionController).
--   * Colour per kind: receive blue, set yellow (spike red, block purple, dive orange reserved for T-019+).
--   * Lit (LIT_TRANSPARENCY) while the move is possible, dim (DIM_TRANSPARENCY) while it isn't, green while the
--     drawn ball (BallRenderer:GetBallPosition) is inside it.
--   * Receive is possible for the local player in bump stance on the ground (same rule as ActionController). Other
--     players' stance and Zone state are not replicated to this client, so their receive box is always dim and drawn
--     with Zone multiplier 1. Set is possible whenever the character is alive (ground or air).
--   * Ball collision sphere: a SphereHandleAdornment of radius Ball.Diameter / 2 (AlwaysOnTop) at the drawn ball.
-- Parts are created once per player and reused (no per-frame Instance creation); destroyed when the player leaves.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Types = require(ReplicatedStorage.Shared.Types)
local BallRenderer = require(script.Parent.BallRenderer)
local InputController = require(script.Parent.InputController)

-- Debug look (not gameplay values).
local LIT_TRANSPARENCY = 0.8
local DIM_TRANSPARENCY = 0.92
local INSIDE_TRANSPARENCY = 0.7
local INSIDE_COLOR = Color3.fromRGB(60, 255, 90)
local BALL_SPHERE_COLOR = Color3.fromRGB(255, 255, 255)
local BALL_SPHERE_TRANSPARENCY = 0.6

type HitboxKind = "Receive" | "Set"

type KindDef = {
	kind: HitboxKind,
	color: Color3,
}

-- Drawing order and colours. Spike (red 255,60,60), Block (purple 170,80,255), Dive (orange 255,150,40) get
-- added here when their hitboxes exist in code.
local KINDS: { KindDef } = {
	{ kind = "Receive", color = Color3.fromRGB(60, 140, 255) },
	{ kind = "Set", color = Color3.fromRGB(255, 220, 40) },
}

type Visual = {
	part: Part,
	color: Color3?,
	transparency: number?,
}

local HitboxVisualizer = {}

local player = Players.LocalPlayer
local folder: Folder
local ballSphere: SphereHandleAdornment
local visuals: { [Player]: { [HitboxKind]: Visual } } = {}
local localZoneActive = false

local function makePart(name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = Enum.PartType.Ball
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Transparency = LIT_TRANSPARENCY
	return part
end

local function visualsFor(owner: Player): { [HitboxKind]: Visual }
	local existing = visuals[owner]
	if existing then
		return existing
	end
	local created: { [HitboxKind]: Visual } = {}
	for _, def in KINDS do
		created[def.kind] = { part = makePart(`{owner.Name}_{def.kind}Hitbox`) }
	end
	visuals[owner] = created
	return created
end

local function hideAll(set: { [HitboxKind]: Visual })
	for _, v in set do
		v.part.Parent = nil
	end
end

local function destroyFor(owner: Player)
	local set = visuals[owner]
	if set then
		for _, v in set do
			v.part:Destroy()
		end
		visuals[owner] = nil
	end
end

local function aliveRoot(character: Model?): (Humanoid?, BasePart?)
	if not character then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") or humanoid.Health <= 0 then
		return nil, nil
	end
	return humanoid, root
end

-- Geometry (centre, radius) of `kind` for a root part, from the shared TouchMath functions.
local function geometry(kind: HitboxKind, root: BasePart, hitboxMult: number): (Vector3, number)
	if kind == "Receive" then
		return TouchMath.receiveHitbox(root.Position, root.CFrame.LookVector, hitboxMult)
	end
	return TouchMath.setHitbox(root.Position, hitboxMult)
end

-- Is the drawn ball inside `kind`? The same check ActionController runs before sending a request (tolerance 0).
local function inside(kind: HitboxKind, ballPos: Vector3, root: BasePart, hitboxMult: number): boolean
	if kind == "Receive" then
		return TouchMath.inReceiveHitbox(ballPos, root.Position, root.CFrame.LookVector, hitboxMult, 0)
	end
	return TouchMath.inSetHitbox(ballPos, root.Position, hitboxMult, 0)
end

-- Is `kind` currently possible for this character? Only known for the local player's receive (bump stance).
local function possible(kind: HitboxKind, owner: Player, humanoid: Humanoid): boolean
	if kind == "Receive" then
		return owner == player
			and InputController:IsDown("BumpStance")
			and humanoid.FloorMaterial ~= Enum.Material.Air
	end
	return true
end

local function style(v: Visual, color: Color3, transparency: number)
	if v.color ~= color then
		v.part.Color = color
		v.color = color
	end
	if v.transparency ~= transparency then
		v.part.Transparency = transparency
		v.transparency = transparency
	end
end

local function render()
	local ballPos = BallRenderer:GetBallPosition()
	if ballPos then
		ballSphere.CFrame = CFrame.new(ballPos)
		ballSphere.Visible = true
	else
		ballSphere.Visible = false
	end

	for _, owner in Players:GetPlayers() do
		local humanoid, root = aliveRoot(owner.Character)
		local set = visualsFor(owner)
		if not humanoid or not root then
			hideAll(set)
			continue
		end
		local hitboxMult = if owner == player and localZoneActive then Config.Zone.HitboxMultiplier else 1
		for _, def in KINDS do
			local v = set[def.kind]
			local centre, radius = geometry(def.kind, root, hitboxMult)
			local diameter = radius * 2
			if v.part.Size.X ~= diameter then
				v.part.Size = Vector3.one * diameter
			end
			v.part.CFrame = CFrame.new(centre)
			if ballPos and inside(def.kind, ballPos, root, hitboxMult) then
				style(v, INSIDE_COLOR, INSIDE_TRANSPARENCY)
			elseif possible(def.kind, owner, humanoid) then
				style(v, def.color, LIT_TRANSPARENCY)
			else
				style(v, def.color, DIM_TRANSPARENCY)
			end
			if v.part.Parent ~= folder then
				v.part.Parent = folder
			end
		end
	end
end

function HitboxVisualizer:Init()
	if not Config.Debug.ShowHitboxes then
		return
	end
	folder = Instance.new("Folder")
	folder.Name = "NetHitboxes"
	folder.Parent = Workspace

	ballSphere = Instance.new("SphereHandleAdornment")
	ballSphere.Name = "BallCollisionSphere"
	ballSphere.Radius = Config.Ball.Diameter / 2
	ballSphere.Color3 = BALL_SPHERE_COLOR
	ballSphere.Transparency = BALL_SPHERE_TRANSPARENCY
	ballSphere.AlwaysOnTop = true
	ballSphere.ZIndex = 1
	ballSphere.Visible = false
	ballSphere.Adornee = Workspace.Terrain -- identity CFrame, so the adornment's CFrame is in world space
	ballSphere.Parent = folder
end

function HitboxVisualizer:Start()
	if not Config.Debug.ShowHitboxes then
		return
	end
	Net.PlayerState().OnClientEvent:Connect(function(payload: Types.PlayerStatePayload)
		localZoneActive = payload.zoneActive
	end)
	Players.PlayerRemoving:Connect(destroyFor)
	RunService.RenderStepped:Connect(render)
end

return HitboxVisualizer
