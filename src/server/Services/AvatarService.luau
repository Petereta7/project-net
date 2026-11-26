--!strict
-- AvatarService (T-062): every player gets the same body size. On each character spawn the server waits for the
-- avatar to finish loading (Config.Avatar.AppearanceWait at most), copies Avatar.targetScales() (Config.Avatar.Scales,
-- the Roblox defaults) onto the character's applied HumanoidDescription and calls Humanoid:ApplyDescriptionAsync.
-- Only the six scales change: clothing / colours / accessories / faces stay the player's own.
--
-- ApplyDescriptionAsync (ApplyDescription is deprecated) is server-only and yields, so each spawn runs in its own task. When it is done (or skipped:
-- already normalized, not R15, an error), the character attribute Avatar.ReadyAttribute ("NetAvatarReady") is set to
-- true; BodyAnimator re-reads the rig (leg lengths, joints) on that change.
--
-- The game assumes R15. A non-R15 character is logged and left alone.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Avatar = require(ReplicatedStorage.Shared.Avatar)
local Config = require(ReplicatedStorage.Shared.Config)

local HUMANOID_WAIT = 10 -- seconds to wait for the Humanoid in a new character (engine timing, not gameplay)
local POLL = 0.1 -- seconds between appearance-loaded checks

local AvatarService = {}

local function alive(player: Player, character: Model): boolean
	return player.Parent ~= nil and player.Character == character and character.Parent ~= nil
end

-- Wait until the player's avatar has loaded (accessories and scales applied by the engine), the character is gone,
-- or the timeout passes. Normalizing before the load finishes could be overwritten by the engine's own apply.
local function waitForAppearance(player: Player, character: Model)
	local deadline = os.clock() + Config.Avatar.AppearanceWait
	while not player:HasAppearanceLoaded() and alive(player, character) and os.clock() < deadline do
		task.wait(POLL)
	end
end

local function readScales(desc: HumanoidDescription): { [string]: number }
	local current: { [string]: number } = {}
	for _, name in Avatar.ScaleProperties do
		current[name] = (desc :: any)[name]
	end
	return current
end

local function normalize(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", HUMANOID_WAIT)
	if not humanoid or not humanoid:IsA("Humanoid") then
		warn(string.format("[NET] Avatar: no Humanoid in %s's character", player.Name))
		return
	end
	if humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		warn(
			string.format(
				"[NET] Avatar: %s's character is %s, not R15 - left as is",
				player.Name,
				humanoid.RigType.Name
			)
		)
		character:SetAttribute(Avatar.ReadyAttribute, true)
		return
	end
	waitForAppearance(player, character)
	if not alive(player, character) then
		return
	end
	local okDesc, desc = pcall(humanoid.GetAppliedDescription, humanoid)
	if not okDesc or typeof(desc) ~= "Instance" or not desc:IsA("HumanoidDescription") then
		warn(
			string.format(
				"[NET] Avatar: GetAppliedDescription failed for %s: %s",
				player.Name,
				tostring(desc)
			)
		)
		character:SetAttribute(Avatar.ReadyAttribute, true)
		return
	end
	local current = readScales(desc)
	local target = Avatar.targetScales()
	if Avatar.differs(current, target) then
		for name, value in target do
			(desc :: any)[name] = value
		end
		local okApply, err = pcall(humanoid.ApplyDescriptionAsync, humanoid, desc)
		if not alive(player, character) then
			return
		end
		if okApply then
			print(
				string.format(
					"[NET] Avatar normalized %s (was H %.3f W %.3f D %.3f Head %.3f P %.3f BT %.3f)",
					player.Name,
					current.HeightScale,
					current.WidthScale,
					current.DepthScale,
					current.HeadScale,
					current.ProportionScale,
					current.BodyTypeScale
				)
			)
		else
			warn(
				string.format(
					"[NET] Avatar: ApplyDescriptionAsync failed for %s: %s",
					player.Name,
					tostring(err)
				)
			)
		end
	end
	character:SetAttribute(Avatar.ReadyAttribute, true)
end

local function watchPlayer(player: Player)
	player.CharacterAdded:Connect(function(character)
		task.spawn(normalize, player, character)
	end)
	if player.Character then
		task.spawn(normalize, player, player.Character)
	end
end

function AvatarService:Init() end

function AvatarService:Start()
	Players.PlayerAdded:Connect(watchPlayer)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
end

return AvatarService
