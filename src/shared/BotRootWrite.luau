--!strict
-- BotRootWrite (T-139 suspect 5, server half): when a server bot's anchored root needs a CFrame write. Pure.
--
-- BotService draws each bot's root from its body model (`pos`, `facing`) through `rootCF`, a pure function of the two.
-- Its per-frame `finish` used to write `root.CFrame` every frame for all 12 bots, even at rest, where the value is the
-- same as the last write. Nothing else moves a bot root (anchored, written only by BotService), so the root still holds
-- that last write: skipping it changes nothing. A placement / swap / debug write passes `always` and writes as before.
--
--   local memo = BotRootWrite.new()
--   if BotRootWrite.take(memo, pos, facing, always) then root.CFrame = rootCF(pos, facing) end
--
-- Guarantee (tests/BotRootWrite.spec): over any sequence, the root after every frame equals the always-write
-- reference's, with no write while `pos` and `facing` are unchanged since the last one.

local BotRootWrite = {}

export type Memo = { pos: Vector3?, facing: Vector3? }

function BotRootWrite.new(): Memo
	return { pos = nil, facing = nil }
end

-- True when the root must be written now (always, the first write, or `pos` / `facing` differ from the last write's,
-- compared exactly); records the pair it returns true for. NaN never equals itself, so a NaN pair is always written.
function BotRootWrite.take(m: Memo, pos: Vector3, facing: Vector3, always: boolean): boolean
	if not always and m.pos == pos and m.facing == facing then
		return false
	end
	m.pos, m.facing = pos, facing
	return true
end

return BotRootWrite
