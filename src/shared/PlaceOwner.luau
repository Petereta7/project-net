--!strict
-- PlaceOwner (R-011): is this player the place's creator?
--   PlaceOwner.isCreator(player) -> boolean   YIELDS for group-owned places (Player:GetRankInGroupAsync).
-- User-owned: player.UserId == game.CreatorId. Group-owned: game.CreatorId is the group id, so the creator is the
-- group owner (rank 255). A failed GetRankInGroupAsync counts as "not the creator". Callers run it in task.spawn and only
-- when it matters (AllowLiveTuning on, not Studio), then feed the result to Tune.canEdit.

local PlaceOwner = {}

local GROUP_OWNER_RANK = 255

function PlaceOwner.isCreator(player: Player): boolean
	if game.CreatorType == Enum.CreatorType.Group then
		local ok, rank = pcall(player.GetRankInGroupAsync, player, game.CreatorId)
		return ok and rank == GROUP_OWNER_RANK
	end
	return player.UserId == game.CreatorId
end

return PlaceOwner
