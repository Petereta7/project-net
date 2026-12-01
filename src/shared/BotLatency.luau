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

-- T-139 suspect 6: true when the queue head is due at `now` (= `drain(q, now)` would return something). The server
-- checks this first every frame so a frame with nothing due builds no tables, closures or sort (BotService.deliver).
function BotLatency.due<T>(q: Queue<T>, now: number): boolean
	local head = q.items[1]
	return head ~= nil and head.due <= now
end

-- A shared, frozen empty drain for a bot with nothing due (read-only: deliverPass never writes its inputs).
BotLatency.NONE = table.freeze({}) :: { any }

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

-- R-114: one frame's delivery over every bot's drained messages (`drained[i]` = bot i's, in its queue order), in the
-- order tests/MatchSim judges a frame's touches: each bot's messages up to its first touch go first (a bot's stance /
-- toss / air edge still reaches the server before its own touch), then those first touches earliest clientTime first
-- (`touchAt(msg)`, nil = not a touch; ties by bot index), then each bot's remaining messages in its own order. Once a
-- touch in this pass replaced the live ball (`deliver` returned true), a later touch still aimed at the ball it
-- replaced (`aimedAtReplaced(msg)`) is never delivered: the sim never judges the rest of a frame's candidates after
-- the winner, and on the server they could only be answered `stale` for a ball no bot can see any more. Earlier, the
-- bots' order in the list decided who got the ball, and the loser was rejected `stale` (R-114, live only: long frames
-- under load put two bots' touches on one ball in the same frame). Returns the dropped touches.
function BotLatency.deliverPass<T>(
	drained: { { T } },
	touchAt: (T) -> number?,
	deliver: (body: number, msg: T) -> boolean,
	aimedAtReplaced: (T) -> boolean
): { { body: number, msg: T } }
	local dropped: { { body: number, msg: T } } = {}
	local anyMsg = false
	for _, msgs in drained do
		if #msgs > 0 then
			anyMsg = true
			break
		end
	end
	if not anyMsg then
		return dropped -- T-139 suspect 6: nothing to deliver: no closure, no per-pass tables, no sort
	end
	local replaced = false
	local function one(i: number, msg: T)
		if replaced and touchAt(msg) ~= nil and aimedAtReplaced(msg) then
			table.insert(dropped, { body = i, msg = msg })
		elseif deliver(i, msg) then
			replaced = true
		end
	end
	local firsts: { { body: number, at: number, k: number } } = {}
	local rest: { number } = {}
	for i, msgs in drained do
		local k = #msgs + 1
		for j, msg in msgs do
			local at = touchAt(msg)
			if at ~= nil then
				k = j
				table.insert(firsts, { body = i, at = at, k = j })
				break
			end
			one(i, msg)
		end
		rest[i] = k
	end
	table.sort(firsts, function(x, y)
		if x.at ~= y.at then
			return x.at < y.at
		end
		return x.body < y.body
	end)
	for _, f in firsts do
		one(f.body, drained[f.body][f.k])
	end
	for i, msgs in drained do
		for j = rest[i] + 1, #msgs do
			one(i, msgs[j])
		end
	end
	return dropped
end

-- T-139 suspect 7: the server's action-state change detection (BotService.sendAction) without a key string per bot
-- per frame. Same decision as the old `"{sprinting}|{stance}|{blocking}|{pose}|{floor(poseCharge * 10)}"` compare:
-- the charge counts in tenths (floor), and the bin compare matches the old string compare even for -0 / NaN.
export type ActionKey = {
	set: boolean,
	sprinting: boolean,
	stance: boolean,
	blocking: boolean,
	pose: string,
	bin: number,
}

function BotLatency.newActionKey(): ActionKey
	return { set = false, sprinting = false, stance = false, blocking = false, pose = "", bin = 0 }
end

local function sameBin(a: number, b: number): boolean
	if a ~= a then
		return b ~= b -- tostring(NaN) == tostring(NaN)
	end
	return a == b and (a ~= 0 or 1 / a == 1 / b) -- "-0" ~= "0"
end

-- True when this state differs from the last one recorded in `last` (or nothing was recorded yet). Records it in
-- place either way, so the caller's next frame compares against this one.
function BotLatency.actionChanged(
	last: ActionKey,
	sprinting: boolean,
	stance: boolean,
	blocking: boolean,
	pose: string,
	poseCharge: number
): boolean
	local bin = math.floor(poseCharge * 10)
	if
		last.set
		and last.sprinting == sprinting
		and last.stance == stance
		and last.blocking == blocking
		and last.pose == pose
		and sameBin(last.bin, bin)
	then
		return false
	end
	last.set = true
	last.sprinting = sprinting
	last.stance = stance
	last.blocking = blocking
	last.pose = pose
	last.bin = bin
	return true
end

-- Drop everything in flight (bot removed / mode change).
function BotLatency.clear<T>(q: Queue<T>)
	table.clear(q.items)
	q.lastDue = -math.huge
end

return BotLatency
