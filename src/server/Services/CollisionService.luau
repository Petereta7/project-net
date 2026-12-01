--!strict
-- CollisionService (T-128): registers the collision groups (CollisionGroups) and puts every character part in
-- "Characters" (the root in "CharacterRoots", the one part the net wall stops): players on every spawn / respawn and avatar load (parts added later, e.g. accessories or the body
-- parts ApplyDescription swaps in, are caught by DescendantAdded), bots and practice dummies through tagModel (their
-- services call it when they build a rig). Characters don't collide with each other, stand on the floor and are
-- stopped by the net wall (CourtService). Replay rigs stay in Default (no wall, no collisions: CanCollide false).
-- Exits: a character's DescendantAdded connection dies with the character (Destroy on respawn / leave).

local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CollisionGroups = require(ReplicatedStorage.Shared.CollisionGroups)

local CollisionService = {}

local function tagPart(d: Instance)
	if d:IsA("BasePart") then
		d.CollisionGroup = CollisionGroups.groupOf(d.Name)
	end
end

-- Every BasePart of `model` (now and added later) goes into its group (CollisionGroups.groupOf).
function CollisionService.tagModel(model: Model)
	CollisionGroups.ensure(PhysicsService :: any)
	for _, d in model:GetDescendants() do
		tagPart(d)
	end
	model.DescendantAdded:Connect(tagPart)
end

local function watchPlayer(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		CollisionService.tagModel(character)
	end)
	if player.Character then
		CollisionService.tagModel(player.Character)
	end
end

function CollisionService:Init()
	CollisionGroups.ensure(PhysicsService :: any)
end

function CollisionService:Start()
	Players.PlayerAdded:Connect(watchPlayer)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
end

return CollisionService
