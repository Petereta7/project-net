--!strict
-- HeldBalls (R-143): which characters show the cosmetic held serve ball (T-048). No Instances.
--
-- BallRenderer passes every character that can hold the serve: the Players' characters and the practice bots' rigs
-- (Workspace.NetBots, T-082; ServeService:GiveBall sets NetServeHold on the rig the same way). A character is a holder
-- when it has a root part and its NetServeHold attribute is true.
--
--     local list = HeldBalls.holders(characters, rootOf, isHolding) -- { { character = rig, root = hrp }, ... }

local HeldBalls = {}

export type Holder<C, R> = { character: C, root: R }

function HeldBalls.holders<C, R>(characters: { C }, rootOf: (C) -> R?, isHolding: (C) -> boolean): { Holder<C, R> }
	local out: { Holder<C, R> } = {}
	for _, character in characters do
		local root = rootOf(character)
		if root ~= nil and isHolding(character) then
			table.insert(out, { character = character, root = root })
		end
	end
	return out
end

return HeldBalls
