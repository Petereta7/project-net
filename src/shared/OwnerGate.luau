--!strict
-- OwnerGate (T-118 part C, T-122 part 1, GDD §2b): who is the owner? Pure, so tests/OwnerGate.spec runs the same rule
-- OwnerService does.
--
-- The owner is always one Roblox account, Config.Owner.UserId (Peter3ta), in Studio and in the live game. Nobody else
-- is ever the owner: no first-player, place-creator or group-rank fallback. If that account isn't in the server there
-- is no owner (NetOwnerUserId 0).
--
--   OwnerGate.ownerOf(present, ownerUserId, override) -> number
--     The owner's user id now, 0 = nobody. `override` (a DebugGate-only SetOwner stand-in for multi-client Studio
--     harnesses; nil / 0 = none) wins as given. Otherwise ownerUserId if that id is in `present` (the user ids in the
--     server), else 0.
--   OwnerGate.isOwner(userId, ownerUserId, override) -> boolean
--     userId == the override when one is set, else userId == ownerUserId. 0 is never an owner. Presence doesn't
--     matter here: the server asks only about players that are in it.
-- The server decides; a client only reads Workspace NetOwnerUserId (shown by OwnerService).

local OwnerGate = {}

OwnerGate.ATTRIBUTE = "NetOwnerUserId" -- Workspace, number; 0 = nobody
OwnerGate.ROLE_ATTRIBUTE = "NetRole" -- Player, "Player" | "Spectator" (set by B's OwnerCommand handler)

local function activeOverride(override: number?): number?
	if override ~= nil and override ~= 0 then
		return override
	end
	return nil
end

function OwnerGate.isOwner(userId: number, ownerUserId: number, override: number?): boolean
	local id = activeOverride(override) or ownerUserId
	return id ~= 0 and userId == id
end

function OwnerGate.ownerOf(present: { number }, ownerUserId: number, override: number?): number
	local stand = activeOverride(override)
	if stand ~= nil then
		return stand
	end
	if ownerUserId ~= 0 and table.find(present, ownerUserId) ~= nil then
		return ownerUserId
	end
	return 0
end

table.freeze(OwnerGate)

return OwnerGate
