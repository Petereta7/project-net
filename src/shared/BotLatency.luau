--!strict
-- BotLatency (R-044, T-082): the virtual network delay of a server bot. Pure.
--
-- A human's touch is judged when its request *arrives* (the first valid arrival wins a contested ball), so a bot that
-- runs on the server must not skip the trip. Everything a bot sends that a human sends over the network (touch
-- requests, action state, serve toss) is queued at the bot's decision time and delivered `latency` seconds later,
-- in decision order, to the same server handler a client's message goes to. The request still carries the decision
-- time as its `clientTime`, so the server rewinds it exactly like a human's.
--
--   local q = BotLatency.new()
--   BotLatency.queue(q, decidedAt, latency, payload)
--   for _, payload in BotLatency.drain(q, now) do handle(payload) end
--
-- Guarantees (tests/BotLatency.spec): nothing is delivered before decidedAt + latency; deliveries come out in the
-- order they were queued (a later decision is never delivered before an earlier one, even if the latency was lowered
-- in between: its due time is raised to the previous item's).

local BotLatency = {}

export type Item<T> = { due: number, payload: T }
export type Queue<T> = { items: { Item<T> }, lastDue: number }

function BotLatency.new<T>(): Queue<T>
	return { items = {}, lastDue = -math.huge }
end

-- Queue `payload` decided at `decidedAt` with a one-way delay `latency` (clamped >= 0). Returns its delivery time.
function BotLatency.queue<T>(q: Queue<T>, decidedAt: number, latency: number, payload: T): number
	local due = math.max(decidedAt + math.max(latency, 0), q.lastDue)
	q.lastDue = due
	table.insert(q.items, { due = due, payload = payload })
	return due
end

-- Every payload due at or before `now`, in queue order (removed from the queue).
function BotLatency.drain<T>(q: Queue<T>, now: number): { T }
	local out: { T } = {}
	local n = 0
	for _, item in q.items do
		if item.due > now then
			break
		end
		n += 1
		table.insert(out, item.payload)
	end
	if n > 0 then
		local len = #q.items
		table.move(q.items, n + 1, len, 1)
		for i = len, len - n + 1, -1 do
			q.items[i] = nil
		end
	end
	return out
end

-- Items still in flight.
function BotLatency.pending<T>(q: Queue<T>): number
	return #q.items
end

-- R-057: drop every item in flight whose payload matches `pred` (a bot that yields a ball to a human drops its
-- queued touch requests; stance / movement stay). Order of the rest and `lastDue` are kept. Returns how many dropped.
function BotLatency.dropWhere<T>(q: Queue<T>, pred: (T) -> boolean): number
	local kept: { Item<T> } = {}
	local dropped = 0
	for _, item in q.items do
		if pred(item.payload) then
			dropped += 1
		else
			table.insert(kept, item)
		end
	end
	if dropped > 0 then
		q.items = kept
	end
	return dropped
end

-- Drop everything in flight (bot removed / mode change).
function BotLatency.clear<T>(q: Queue<T>)
	table.clear(q.items)
	q.lastDue = -math.huge
end

return BotLatency
