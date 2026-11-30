--!strict
-- AnimStateBook (R-116): the per-frame bookkeeping of BodyAnimator's live character states, pure so it is table-tested.
--
-- Every frame the animator is handed the characters that exist (each player's Character, each practice bot rig). A
-- character keeps its one state for as long as it is in that list, alive or not: a dead character (Health 0 until
-- Player.Character moves to the respawned model, RespawnTime) is kept and not stepped, instead of being dropped and
-- rebuilt every frame. A state is dropped (and `drop` called on it once, which disconnects what it connected) only
-- when its character leaves the list.

local AnimStateBook = {}

-- `states`: the live states by character (mutated: new states stored, gone ones removed).
-- `keys`: the characters present this frame, in step order (no duplicates).
-- `make(key)`: builds a state for a character that has none yet (nil = no rig yet; tried again next frame).
-- `alive(key, st)`: whether this state is stepped this frame.
-- `drop(st)`: called once for every state removed.
-- Returns the characters to step this frame, in `keys` order.
function AnimStateBook.sweep<K, S>(
	states: { [K]: S },
	keys: { K },
	make: (K) -> S?,
	alive: (K, S) -> boolean,
	drop: (S) -> ()
): { K }
	local seen: { [K]: boolean } = {}
	local live: { K } = {}
	for _, key in keys do
		local st: S? = states[key]
		if st == nil then
			st = make(key)
			if st == nil then
				continue
			end
			states[key] = st :: S
		end
		-- seen before the alive check: a dead character's state stays until the character itself goes away
		seen[key] = true
		if alive(key, st :: S) then
			table.insert(live, key)
		end
	end
	local gone: { K } = {}
	for key in states do
		if not seen[key] then
			table.insert(gone, key)
		end
	end
	for _, key in gone do
		local st = states[key]
		states[key] = nil
		drop(st)
	end
	return live
end

return AnimStateBook
