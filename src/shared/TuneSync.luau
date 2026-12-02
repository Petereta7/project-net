--!strict
-- TuneSync (R-183): the client's outgoing queue for Net.TuneRequest, so no live-tuning request is ever lost.
--
-- Why: TuneService allows Config.TuneSync.ServerRate (20) requests per player per 1 s window. The Ball Physics editor's
-- drags, handle solves, undo and Reset mode can go past that in the same second; the server used to drop the rest
-- silently, so the editor said "reset" while the server kept the old values (R-183).
--
-- How (pure: no Roblox services; the caller passes `now` and a `send` function):
--   * put(s, req): queue a request. One entry per key (a path, or "all"): a newer request for the same path replaces the
--     queued one in place (the latest value wins; a reset replaces a value and the other way round); a reset of "all"
--     clears the queue first. First-seen order is kept (BallPhysicsEdit.changes' safe pair order survives).
--   * pump(s, now, send): send queued requests in order, at most ClientRate in any 1 s (a sliding window under the
--     server's fixed one), each with a fresh `seq`. Nothing is sent while a rate refusal's RetryDelay runs. A request
--     with no answer after AckTimeout goes back on the queue (a re-send is harmless: set / reset are idempotent).
--   * ack(s, a, now): the server's answer (Types.TuneAckPayload) for one seq. "applied" / "clamped": done. "refused"
--     for "rate": back on the queue at its old place unless a newer request for the same key is queued, and hold
--     RetryDelay. Any other refusal (range / owner / disabled / payload): dropped, kept in `lastRefusal` for the readout.
--   * pendingOf(s, path): what the editor should read for `path` while it is on its way: ("value", v), ("reset") or
--     nil (nothing queued / in flight: read Tune, which is the server's echo). A queued request wins over one in
--     flight, a later one in flight over an earlier one; "all" counts for every path.
--   * keys(s): every key queued or in flight (the editor's live layer).
--   * busy(s) (anything queued or in flight -> the readout shows "syncing..."), nextPumpIn(s, now) (when pump can next
--     send, nil when the queue is empty).

local Config = require("./Config")

local C = Config.TuneSync

export type Request = { path: string?, value: number?, reset: string? }
export type Ack = { seq: number, result: string, reason: string?, value: number? }
type Entry = { req: Request, order: number }
type Flight = { req: Request, order: number, at: number }
export type State = {
	queue: { Entry },
	inflight: { [number]: Flight },
	sent: { number }, -- send times inside the last 1 s
	nextSeq: number,
	nextOrder: number,
	holdUntil: number,
	lastRefusal: string?,
	retries: number, -- rate refusals + timeouts re-queued (rows / Studio readback)
}

local TuneSync = {}

function TuneSync.new(): State
	return {
		queue = {},
		inflight = {},
		sent = {},
		nextSeq = 1,
		nextOrder = 1,
		holdUntil = -math.huge,
		lastRefusal = nil,
		retries = 0,
	}
end

-- The key a request replaces others by: its path, or "all" for a reset of everything.
function TuneSync.keyOf(req: Request): string
	return (req.reset or req.path) :: string
end

local function insertOrdered(s: State, e: Entry)
	local i = #s.queue + 1
	while i > 1 and s.queue[i - 1].order > e.order do
		i -= 1
	end
	table.insert(s.queue, i, e)
end

local function queuedIndex(s: State, key: string): number?
	for i, e in s.queue do
		if TuneSync.keyOf(e.req) == key then
			return i
		end
	end
	return nil
end

function TuneSync.put(s: State, req: Request)
	local r: Request = { path = req.path, value = req.value, reset = req.reset }
	local key = TuneSync.keyOf(r)
	if r.reset == "all" then
		table.clear(s.queue)
	end
	local i = queuedIndex(s, key)
	if i then
		s.queue[i] = { req = r, order = s.queue[i].order }
		return
	end
	insertOrdered(s, { req = r, order = s.nextOrder })
	s.nextOrder += 1
end

-- Does a newer request (queued or in flight) make `f` stale? A newer one for the same key, or a newer reset of "all".
local function superseded(s: State, key: string, order: number): boolean
	for _, e in s.queue do
		local k = TuneSync.keyOf(e.req)
		if e.order > order and (k == key or k == "all") then
			return true
		end
	end
	for _, g in s.inflight do
		local k = TuneSync.keyOf(g.req)
		if g.order > order and (k == key or k == "all") then
			return true
		end
	end
	return false
end

-- Put an unanswered / rate-refused request back at its old place, unless something newer replaces it. A re-queued
-- reset of "all" would land before newer requests already in flight, so those are re-queued after it too.
local function requeue(s: State, f: Flight)
	local key = TuneSync.keyOf(f.req)
	if superseded(s, key, f.order) then
		return
	end
	local i = queuedIndex(s, key)
	if i then
		table.remove(s.queue, i) -- an older queued one for the same key (cannot be newer: superseded checked)
	end
	insertOrdered(s, { req = f.req, order = f.order })
	s.retries += 1
	if key == "all" then
		for _, g in s.inflight do
			if g.order > f.order and not queuedIndex(s, TuneSync.keyOf(g.req)) then
				insertOrdered(s, { req = g.req, order = g.order })
			end
		end
	end
end

-- Requests still waiting for their answer after AckTimeout go back on the queue.
local function expire(s: State, now: number)
	for seq, f in s.inflight do
		if now - f.at >= C.AckTimeout then
			s.inflight[seq] = nil
			requeue(s, f)
		end
	end
end

local function trimSent(s: State, now: number)
	while #s.sent > 0 and now - s.sent[1] >= 1 do
		table.remove(s.sent, 1)
	end
end

-- Send what the windows allow. Returns how many were sent.
function TuneSync.pump(s: State, now: number, send: ({ [string]: any }) -> ()): number
	expire(s, now)
	if now < s.holdUntil then
		return 0
	end
	trimSent(s, now)
	local n = 0
	while #s.queue > 0 and #s.sent < C.ClientRate do
		local e = table.remove(s.queue, 1) :: Entry
		local seq = s.nextSeq
		s.nextSeq += 1
		s.inflight[seq] = { req = e.req, order = e.order, at = now }
		table.insert(s.sent, now)
		n += 1
		send({ path = e.req.path, value = e.req.value, reset = e.req.reset, seq = seq })
	end
	return n
end

function TuneSync.ack(s: State, a: unknown, now: number)
	if type(a) ~= "table" then
		return
	end
	local p = a :: { [any]: unknown }
	local seq = p.seq
	if type(seq) ~= "number" then
		return
	end
	local f = s.inflight[seq]
	if not f then
		return -- late (timed out and re-queued) or unknown
	end
	s.inflight[seq] = nil
	if p.result ~= "refused" then
		return
	end
	if p.reason == "rate" then
		requeue(s, f)
		s.holdUntil = math.max(s.holdUntil, now + C.RetryDelay)
	else
		s.lastRefusal = `{TuneSync.keyOf(f.req)}: {tostring(p.reason)}`
	end
end

function TuneSync.pendingOf(s: State, path: string): (string?, number?)
	for i = #s.queue, 1, -1 do
		local r = s.queue[i].req
		if r.path == path and r.value ~= nil then
			return "value", r.value
		elseif r.reset == path or r.reset == "all" then
			return "reset", nil
		end
	end
	local best: Flight? = nil
	local bestSeq = -1
	for seq, f in s.inflight do
		local r = f.req
		if seq > bestSeq and (r.path == path or r.reset == path or r.reset == "all") then
			best, bestSeq = f, seq
		end
	end
	if best then
		if best.req.value ~= nil and best.req.path == path then
			return "value", best.req.value
		end
		return "reset", nil
	end
	return nil, nil
end

-- Every key (path or "all") queued or in flight, once each.
function TuneSync.keys(s: State): { string }
	local seen: { [string]: boolean } = {}
	local out: { string } = {}
	local function add(req: Request)
		local k = TuneSync.keyOf(req)
		if not seen[k] then
			seen[k] = true
			table.insert(out, k)
		end
	end
	for _, e in s.queue do
		add(e.req)
	end
	for _, f in s.inflight do
		add(f.req)
	end
	return out
end

function TuneSync.busy(s: State): boolean
	return #s.queue > 0 or next(s.inflight) ~= nil
end

-- Seconds until pump can send again (0 = now), nil when nothing is queued.
function TuneSync.nextPumpIn(s: State, now: number): number?
	if #s.queue == 0 then
		return nil
	end
	local wait = math.max(0, s.holdUntil - now)
	trimSent(s, now)
	if #s.sent >= C.ClientRate then
		wait = math.max(wait, s.sent[1] + 1 - now)
	end
	return wait
end

table.freeze(TuneSync)

return TuneSync
