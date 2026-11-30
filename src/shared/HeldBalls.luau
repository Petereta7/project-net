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

-- R-035: the local tosser's held-ball override. BallRenderer:PredictToss turns it on (the ball leaves the palm on the
-- press frame, before the server's NetServeHold = false replicates); it stays on only while the attribute is still
-- true (`holding`), so it ends by itself once the server's hold clears, and the next GiveBall shows the ball again.
-- A cancelled toss prediction (refusal / timeout) turns it off, so the held ball comes back. Returns the new value;
-- while it is true the local character's held ball is not drawn.
function HeldBalls.ownTossOverride(on: boolean, holding: boolean): boolean
	return on and holding
end

return HeldBalls
