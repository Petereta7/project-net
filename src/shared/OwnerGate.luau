--!strict
-- OwnerGate (T-118 part C, GDD §2b): who is the owner? Pure, so tests/OwnerGate.spec runs the same rule OwnerService does.
--
--   OwnerGate.isOwner(userId, creatorType, creatorId, groupRank, isStudio, studioOwnerUserId) -> boolean
--     isStudio            true in Studio, or when a NetDebug SetOwner override is set (OwnerService passes
--                         RunService:IsStudio() or override ~= nil; the override exists only under DebugGate).
--                         Then the owner is exactly studioOwnerUserId (the first player in the server, the next earliest
--                         when they leave, or the override); nil = nobody.
--     otherwise           creatorId 0 (an unpublished place) = nobody. A user game: userId == creatorId. A group game:
--                         the player's rank in group creatorId is 255 (the group owner); groupRank nil (not read yet,
--                         or the read failed) = not the owner.
-- The server decides; a client only reads Workspace NetOwnerUserId (shown by OwnerService).

local OwnerGate = {}

export type CreatorType = "User" | "Group"

OwnerGate.GROUP_OWNER_RANK = 255
OwnerGate.ATTRIBUTE = "NetOwnerUserId" -- Workspace, number; 0 = nobody
OwnerGate.ROLE_ATTRIBUTE = "NetRole" -- Player, "Player" | "Spectator" (set by B's OwnerCommand handler)

function OwnerGate.isOwner(
	userId: number,
	creatorType: CreatorType,
	creatorId: number,
	groupRank: number?,
	isStudio: boolean,
	studioOwnerUserId: number?
): boolean
	if isStudio then
		return studioOwnerUserId ~= nil and studioOwnerUserId ~= 0 and userId == studioOwnerUserId
	end
	if creatorId == 0 then
		return false
	end
	if creatorType == "Group" then
		return groupRank == OwnerGate.GROUP_OWNER_RANK
	end
	return userId == creatorId
end

-- The Studio owner: the override if set, else the earliest player still in the server (joinOrder is in join order).
function OwnerGate.studioOwner(joinOrder: { number }, override: number?): number?
	if override ~= nil and override ~= 0 then
		return override
	end
	return joinOrder[1]
end

-- Enum.CreatorType -> the pure CreatorType ("Group" only for Enum.CreatorType.Group).
function OwnerGate.creatorTypeOf(isGroup: boolean): CreatorType
	return if isGroup then "Group" else "User"
end

table.freeze(OwnerGate)

return OwnerGate
