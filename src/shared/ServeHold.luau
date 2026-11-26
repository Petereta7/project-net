--!strict
-- R-059: who holds the serve ball (pure; ServeService owns one State keyed by Actor, tests key it by strings).
-- There is one ball, so at most one holder: give() takes it from every other holder first. clearAll() is the reset
-- (Bots mode change / rally start). remove() is an actor leaving (a Player's PlayerRemoving, a bot's
-- Actors.BotRemoving): its hold, its toss rate-limit stamp and the live toss if it was theirs.
-- Every function returns the actors whose hold it ended, so the caller can turn their NetServeHold attribute off.

local ServeHold = {}

export type Live<K> = { player: K, faulted: boolean }

export type State<K> = {
	holding: { [K]: boolean },
	lastToss: { [K]: number },
	live: Live<K>?,
}

function ServeHold.new<K>(): State<K>
	return { holding = {}, lastToss = {}, live = nil }
end

-- Every holder, in no particular order.
function ServeHold.holders<K>(s: State<K>): { K }
	local out: { K } = {}
	for k in s.holding do
		table.insert(out, k)
	end
	return out
end

-- `a` no longer holds. true if it did.
function ServeHold.take<K>(s: State<K>, a: K): boolean
	if s.holding[a] then
		s.holding[a] = nil
		return true
	end
	return false
end

-- `to` holds the one ball (the ball in play is cleared, so no toss is live). Returns the other holders it was taken from.
function ServeHold.give<K>(s: State<K>, to: K): { K }
	local taken: { K } = {}
	for k in s.holding do
		if k ~= to then
			table.insert(taken, k)
		end
	end
	for _, k in taken do
		s.holding[k] = nil
	end
	s.holding[to] = true
	s.live = nil
	return taken
end

-- Reset: nobody holds, no live toss, no toss stamps. Returns the former holders.
function ServeHold.clearAll<K>(s: State<K>): { K }
	local taken = ServeHold.holders(s)
	table.clear(s.holding)
	table.clear(s.lastToss)
	s.live = nil
	return taken
end

-- `a` is gone: drop its hold, its toss stamp and the live toss if it is theirs. true if it held the ball.
function ServeHold.remove<K>(s: State<K>, a: K): boolean
	local held = ServeHold.take(s, a)
	s.lastToss[a] = nil
	local l = s.live
	if l and l.player == a then
		s.live = nil
	end
	return held
end

return ServeHold
