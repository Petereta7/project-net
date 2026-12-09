--!strict
-- T-268 T2 / R-241: the server ball's event chain, pure (BallService holds the live state and calls these).
--
-- A net bounce / tape / antenna drop replaces the live path at once but keeps the path it replaced (`prior`) and the
-- event time (`eventTime`), so a request rewound to before the event (within Net.MaxRewind, BallSim.pathIndexAt) is
-- judged on the path that was live then and, if accepted, undoes the event. A touch or launch starts a new chain.
--
-- R-241: (1) the Stillpoint activation reverts the live ball to the path live at its press (`revertTarget`), as an
-- accepted touch does, so the freeze holds the pre-event ball; (2) a request's view applies only on the thread that
-- set it (`viewApplies`): if anything inside a judged request ever yields, `step()` (another thread) sees the live
-- ball, never the request's view (no false "event undone", no dropped held fault).

local BallSim = require("./BallSim")

local BallChain = {}

-- The fields of a ball state the chain reads (BallService's BallState has them all).
export type Link = {
	prior: any?,
	eventTime: number?,
	landed: boolean,
	pendingLanded: any?,
}

-- The chain from `state` back through every event-replaced path (newest first), and its event times
-- (times[k] = the event that replaced chain[k + 1] by chain[k]).
function BallChain.chainOf<S>(state: S): ({ S }, { number })
	local chain: { S }, times: { number } = { state }, {}
	local s = state :: any
	while s.prior and s.eventTime do
		table.insert(times, s.eventTime)
		s = s.prior
		table.insert(chain, s :: S)
	end
	return chain, times
end

-- The path that was live at `t` (nil = the live state itself), and the time it ends at (the event that replaced it;
-- nil = its own plan). A rally already over (landed with nothing pending) is never re-opened.
function BallChain.viewed<S>(state: S?, t: number?, now: number): (S?, number?)
	local s = state :: any
	if s == nil or t == nil or (s.landed and not s.pendingLanded) then
		return state, nil
	end
	local chain, times = BallChain.chainOf(state :: S)
	local k = BallSim.pathIndexAt(times, t, now)
	return chain[k], if k > 1 then times[k - 1] else nil
end

-- R-241 item 2: a view set by `viewThread` applies only while that same thread runs (`running` =
-- coroutine.running()). No view (nil) never applies.
function BallChain.viewApplies(viewT: number?, viewThread: thread?, running: thread?): boolean
	return viewT ~= nil and viewThread ~= nil and viewThread == running
end

-- What a reverted / undone chain undid, for the log line: a held antenna fault, or a net / tape event.
function BallChain.undoneWhat(live: Link): string
	return if live.pendingLanded then "antenna fault" else "net / tape event"
end

-- R-241 item 1: the older path of `live`'s chain that was live at `t` (the Stillpoint press), and the event time it
-- ended at; nil when the live path is already the one live at t (no event since t inside the grace, no chain, no ball,
-- or the rally is over).
function BallChain.revertTarget<S>(live: S?, t: number, now: number): (S?, number?)
	local seen, endTime = BallChain.viewed(live, t, now)
	if seen == nil or rawequal(seen, live) then
		return nil, nil
	end
	return seen, endTime
end

-- R-241 item 1: make `target` (from revertTarget) the live path: its own chain link is cut (it is live again, a new
-- chain start), and the replaced live state's held fault is dropped (it never fires). Returns `target`.
function BallChain.revert<S>(live: S, target: S): S
	local l, g = live :: any, target :: any
	l.pendingLanded = nil
	g.prior = nil
	g.eventTime = nil
	return target
end

return BallChain
