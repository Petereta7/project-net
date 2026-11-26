--!strict
-- FreezeController (T-067, GDD 3.12b Stillpoint part 1): what every client does while the world is frozen.
--
-- Driven by GameClock.Changed (the replicated NetFreezeClock attribute), so it is in step with every other client system
-- that reads GameClock:
--   freeze   -> a ColorCorrectionEffect "NetFreezeGray" in Lighting (Saturation -1, slight darken); our own root is
--               anchored (client-owned physics) with its linear / angular velocity stored; every character's playing
--               Animator tracks are paused (AdjustSpeed 0, BodyAnimator holds its own last pose on top).
--   unfreeze -> the effect is removed, our root unanchored (always: see onUnfreeze) with its velocities restored (a jump continues the same
--               jump), the tracks resume at their old speeds.
-- Net.Freeze only adds the console line `[NET] Stillpoint freeze by <name> at (x, y, z)` (a bot's rig name; R-052: the
-- unfreeze line is the server's only). Input is dropped by InputController and ActionController while frozen.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)

local EFFECT_NAME = "NetFreezeGray"
local SATURATION = -1
local BRIGHTNESS = -0.08

local FreezeController = {}

local player = Players.LocalPlayer

type HeldRoot = { root: BasePart, velocity: Vector3, angular: Vector3 }

local heldRoot: HeldRoot? = nil
-- Our root's velocities on the last frame it was free: the server's Anchored = true can replicate before the freeze
-- attribute, and an anchored part reads zero velocity, so the freeze stores these instead of the current reading.
local lastFree: { root: BasePart?, velocity: Vector3, angular: Vector3 } =
	{ root = nil, velocity = Vector3.zero, angular = Vector3.zero }
local pausedTracks: { [AnimationTrack]: number } = {}
local effect: ColorCorrectionEffect? = nil

local function ownRoot(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function pauseCharacter(character: Instance?)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if animator then
		for _, track in animator:GetPlayingAnimationTracks() do
			pausedTracks[track] = track.Speed
			track:AdjustSpeed(0)
		end
	end
end

local function pauseTracks()
	for _, p in Players:GetPlayers() do
		pauseCharacter(p.Character)
	end
	-- T-088: practice bots play locomotion tracks too (BotLocomotion)
	local bots = Workspace:FindFirstChild("NetBots")
	for _, rig in if bots then bots:GetChildren() else {} do
		if rig:IsA("Model") then
			pauseCharacter(rig)
		end
	end
end

local function resumeTracks()
	for track, speed in pausedTracks do
		if track.IsPlaying then
			track:AdjustSpeed(speed)
		end
	end
	pausedTracks = {}
end

local function onFreeze()
	if not effect then
		local e = Instance.new("ColorCorrectionEffect")
		e.Name = EFFECT_NAME
		e.Saturation = SATURATION
		e.Brightness = BRIGHTNESS
		e.Parent = Lighting
		effect = e
	end
	local root = ownRoot()
	if root and not heldRoot then
		local fresh = lastFree.root == root
		heldRoot = {
			root = root,
			velocity = if fresh then lastFree.velocity else root.AssemblyLinearVelocity,
			angular = if fresh then lastFree.angular else root.AssemblyAngularVelocity,
		}
		root.Anchored = true
	end
	pauseTracks()
end

local function onUnfreeze()
	if effect then
		effect:Destroy()
		effect = nil
	end
	local h = heldRoot
	heldRoot = nil
	if h and h.root.Parent then
		-- Characters are only ever anchored by a freeze (the server unanchors its side too), so always let go: what
		-- the root read at the freeze may already have been the server's replicated anchor.
		h.root.Anchored = false
		h.root.AssemblyLinearVelocity = h.velocity
		h.root.AssemblyAngularVelocity = h.angular
	end
	resumeTracks()
end

local function onFreezeEvent(payload: Types.FreezePayload)
	if type(payload) ~= "table" or typeof(payload.contactPos) ~= "Vector3" then
		return
	end
	if not payload.active then
		return -- R-052: the server prints the unfreeze line (one line, not two in a Play Solo output)
	end
	local hitter = Players:GetPlayerByUserId(payload.hitterId)
	local name = if hitter then hitter.Name else nil
	if not name then
		-- R-052: a bot hitter's name (its rig in Workspace.NetBots carries NetBotId = its negative UserId)
		local bots = Workspace:FindFirstChild("NetBots")
		for _, rig in (if bots then bots:GetChildren() else {}) do
			if rig:GetAttribute("NetBotId") == payload.hitterId then
				name = rig.Name
			end
		end
	end
	local p = payload.contactPos
	print(
		string.format(
			"[NET] Stillpoint freeze by %s at (%.2f, %.2f, %.2f)",
			name or tostring(payload.hitterId),
			p.X,
			p.Y,
			p.Z
		)
	)
end

-- T-067: is the world frozen right now (as this client sees it)?
function FreezeController:IsFrozen(): boolean
	return GameClock.isFrozen()
end

function FreezeController:Init() end

function FreezeController:Start()
	GameClock.Changed:Connect(function(frozen: boolean)
		if frozen then
			onFreeze()
		else
			onUnfreeze()
		end
	end)
	Net.Freeze().OnClientEvent:Connect(onFreezeEvent)
	RunService.Heartbeat:Connect(function()
		local root = ownRoot()
		if root and not root.Anchored then
			lastFree.root = root
			lastFree.velocity = root.AssemblyLinearVelocity
			lastFree.angular = root.AssemblyAngularVelocity
		end
	end)
	-- R-039: a new character of ours during a freeze (respawn) is held too, with zero velocity (the server anchors it
	-- on its side as well).
	player.CharacterAdded:Connect(function(character: Model)
		if not GameClock.isFrozen() then
			return
		end
		local root = character:WaitForChild("HumanoidRootPart", 5)
		if not root or not root:IsA("BasePart") or not GameClock.isFrozen() then
			return
		end
		heldRoot = { root = root, velocity = Vector3.zero, angular = Vector3.zero }
		root.Anchored = true
	end)
	if GameClock.isFrozen() then
		onFreeze() -- joined mid-freeze
	end
end

return FreezeController
