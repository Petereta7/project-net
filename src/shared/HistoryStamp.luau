--!strict
-- HistoryStamp (R-064, A-055): a human's lag-compensation history stamped with the client time it describes.
--
-- Roblox replicates a client-owned character through an interpolation buffer, so the server's copy of a human's
-- HumanoidRootPart is ~0.23 s old even at zero network lag (Q-020). The client therefore reports its own root every
-- Heartbeat (Net.RootReport { clientTime, root }, at most Config.Net.RootReportRate / s, plus take-off / touchdown
-- edges), and the server keeps the accepted reports here, at their clientTime. TouchService's rewound samples
-- (sampleAt: BlockResolve, the R-046 sweeps, the toss root), ServeService's toss ground ray and BotService's hitter
-- commit read the root through this.
--
-- R-073 (A-058, was R-068 item 4): a report may also carry the client's own `airborne` / `blockHeld` flags at its
-- clientTime, so the block flags sit on the same clock as the root (the server's own flags arrive ~one latency late,
-- so at lag 0.1 the stamped root can be in the path while the server still says "not blocking"). A reported flag
-- counts only as far as the server agrees (stampFlag): true needs the server's own flag true somewhere within
-- +-tolerance of that time (Config.Net.MaxRewind until R-068's per-player delay), false is taken as is (it can only
-- cost the reporter), absent = the server's flag. While a reported true is not confirmed yet and could still be
-- (now < time + tolerance), the history after the report before it isn't final (safeUntil): BlockResolve waits.
-- R-087 (T-109): a report may also carry `lean`, the body's lean at its clientTime (T-255 part C item 3: a fraction of
-- Block.LeanAngle up to +-AirLeanAngle / LeanAngle (1.2), the air lean; was exactly -1 / 0 / 1; anything else drops the whole report, the same rule
-- as the Block request's lean, TouchMath.validLean). leanAt(t) = the lean of the newest report at or before t (the
-- client reports every frame up to RootReportRate and sends an edge report when the lean changes direction, so it
-- holds from one report to the next); nil where rootAt has no report or that report carries no side (the caller: upright).
-- The side only shapes the box; it never makes a block active (that stays the stamped blockHeld / airborne).
--
-- Trust (no looser than the touch / toss root claims, R-043): a report counts only if
--   * it parses (a table with a finite number clientTime and a CFrame root with a finite position and look);
--   * the player is inside its rate budget (RootReportRate x RootReportRateMargin reports per 1 s window of arrival);
--   * clientTime is not in the future (> now + RootReportFutureSlack: dropped; within the slack: clamped to now),
--     not older than now - maxAge (R-068 #3, below), and strictly later than the last accepted report;
--   * its position is within RootTrustDistance of the server's own history since clientTime - MaxRewind (the check
--     TouchService's resolveRoot makes for touch claims), or (R-172 step 2, A-025's dive allowance) of the point on the
--     lunge path of the player's server-accepted dive at clientTime (DiveMath.lungeTrustPoint, passed in by
--     RootReportService): the server's copy of a client-owned root trails a 120 studs/s lunge by 14-22 studs;
--   * it is physically plausible from the previous accepted report: horizontal move <= maxHorizontalSpeed x dt +
--     slack, vertical move <= maxVerticalSpeed x dt + slack (HistoryStamp.limits; R-172: the dive lunge's peak).
-- A report that fails the trust or plausibility check is dropped and counted; after RootReportMaxFails such failures
-- in a row the player falls back to the server root (reports cleared) until the next trusted report re-anchors it.
--
-- R-175 (server placements: auto positions at every rally start, the side swap, a serve spot, parking): `place` resets
-- the history with the placed root as an accepted report at the placement time. Until the client's move has landed
-- (its first accepted report after the placement, at most Net.PlacementGrace after it), the client keeps reporting
-- where it was: a report stamped before the placement, or one within RootTrustDistance of an old spot (the newest
-- accepted report / the server root before the move) and nearer that spot than the placed root (R-180), is dropped as "pre_placement" (not a
-- failure: no fallback). After that, an old-spot report is judged like any other (a forged one is untrusted).
--
-- R-068 #3 (functional leftover; the anti-exploit items stay deferred): a per-player one-way delay estimate. Every
-- report that reaches `offer` feeds `state.delay`, an EWMA (gain Net.RootReportDelayGain, seeded by the first report)
-- of its age now - clientTime (>= 0). A report is too old past maxAge = clamp(delay + Net.RootReportDelayMargin,
-- MaxRewind, Net.RootReportMaxAge): a player under ~0.2 s one-way keeps the flat MaxRewind bound exactly as before;
-- a 0.3 s player's reports (age ~0.3) are accepted instead of every one being dropped "too_old" (the stream used to go
-- dark above 0.25 s and the server fell back to its own copy, ~0.5 s stale there). Past RootReportMaxAge they are still
-- dropped (uncounted: no fallback), and RootReportService logs the player once. The rewind itself (TouchMath.rewindTime,
-- the flag tolerance) stays the flat MaxRewind; a lookup at now - MaxRewind reads the newest report held for `fresh`.
--
-- Lookups: rootAt(t) interpolates between the two accepted reports around t; past the newest report it holds that
-- report for up to RootReportFresh (= Net.MaxRewind, A-064) seconds. nil (the caller uses the server's own sample) when there is no report,
-- t is before the oldest one, the reports around t are more than RootReportFresh apart, or the newest is older.

local Config = require("./Config")
local Tune = require("./Tune")

local HistoryStamp = {}

export type Report = { time: number, cframe: CFrame, airborne: boolean?, blockHeld: boolean?, lean: number? }

export type Limits = {
	maxRewind: number,
	futureSlack: number,
	ratePerWindow: number, -- reports accepted per 1 s window of arrival
	trustDistance: number,
	maxHorizontalSpeed: number,
	maxVerticalSpeed: number,
	slack: number,
	maxFails: number,
	fresh: number,
	historySeconds: number,
	placementGrace: number, -- R-175, s: the longest a placement forgives old-spot reports
	maxReportAge: number, -- R-068 #3, s: the hard cap on maxAge
	delayMargin: number, -- R-068 #3, s: maxAge = delay + this (jitter), clamped to [maxRewind, maxReportAge]
	delayGain: number, -- R-068 #3: the EWMA weight of each new report's age
}

export type State = {
	reports: { Report },
	windowStart: number,
	windowCount: number,
	fails: number, -- trust / plausibility failures in a row
	dropped: number, -- every dropped report (any reason), for logs
	fallbacks: number, -- times this player fell back to the server root
	placement: Placement?, -- R-175: the open placement grace (nil = none / closed)
	delay: number?, -- R-068 #3: the one-way delay estimate (EWMA of report ages, s); nil = no report yet
}

-- R-175: a server placement whose grace is still open.
export type Placement = { at: number, root: Vector3, oldSpots: { Vector3 } }

export type Reason =
	"rate"
	| "future"
	| "too_old"
	| "out_of_order"
	| "pre_placement"
	| "untrusted"
	| "implausible"

local function finite(x: number): boolean
	return x == x and math.abs(x) ~= math.huge
end

-- The take-off speed of the highest jump (Jump.RunMaxHeight) under gravity `g`: no jump rises or falls faster on our
-- court (the float only lowers the launch speed).
function HistoryStamp.verticalSpeed(g: number): number
	return math.sqrt(2 * math.max(g, 0) * Config.Jump.RunMaxHeight)
end

-- The fastest a root moves sideways: the sprint or the dive lunge's peak. R-172: the lunge is ease-out
-- (DiveMath.lungeSpeed), so its peak at the start is 2 x Dive.Distance / Dive.Duration, twice its average; the
-- average let every dive at Distance 21 (and at 14 on a 30 Hz client) fail RootReportMaxFails reports in a row and
-- fall back to the server root. Read through Tune at call time (limits() is built per call), so the bound follows a
-- live Dive.Distance change. Tune, not DiveMath, to stay out of DiveMath's TouchMath dependency.
function HistoryStamp.horizontalSpeed(): number
	return math.max(
		Tune.get("Movement.SprintSpeed"),
		2 * Tune.get("Dive.Distance") / Tune.get("Dive.Duration")
	)
end

-- The limits from Config, with the character gravity `g` (Workspace.Gravity).
function HistoryStamp.limits(g: number): Limits
	local n = Config.Net
	return {
		maxRewind = n.MaxRewind,
		futureSlack = n.RootReportFutureSlack,
		ratePerWindow = n.RootReportRate * n.RootReportRateMargin,
		trustDistance = n.RootTrustDistance,
		maxHorizontalSpeed = HistoryStamp.horizontalSpeed() * n.RootReportSpeedMargin,
		maxVerticalSpeed = HistoryStamp.verticalSpeed(g) * n.RootReportSpeedMargin,
		slack = n.RootReportSlack,
		maxFails = n.RootReportMaxFails,
		fresh = n.MaxRewind, -- R-073 fix 4 (A-064): RootReportFresh = MaxRewind, one number
		historySeconds = n.HistorySeconds,
		placementGrace = n.PlacementGrace,
		maxReportAge = n.RootReportMaxAge,
		delayMargin = n.RootReportDelayMargin,
		delayGain = n.RootReportDelayGain,
	}
end

function HistoryStamp.new(): State
	return { reports = {}, windowStart = -math.huge, windowCount = 0, fails = 0, dropped = 0, fallbacks = 0 }
end

-- Client pacing (RootReportController): is a regular report due at local clock `clock`, given the next due time
-- `nextDue` (nil = never sent)? Returns (send, the new nextDue). Half a period of tolerance, so a 60 fps client whose
-- frame lands a hair early still sends every frame; the due time advances one period per send, so a faster client
-- never averages more than `rate` (a stall resumes at once, without a burst).
function HistoryStamp.nextSend(nextDue: number?, clock: number, rate: number): (boolean, number?)
	local period = 1 / rate
	if nextDue == nil then
		return true, clock + period
	end
	if clock < nextDue - period / 2 then
		return false, nextDue
	end
	return true, math.max(nextDue + period, clock + period / 2)
end

-- R-068 #3: fold one report's age (now - clientTime, at least 0) into the delay estimate.
function HistoryStamp.noteDelay(state: State, clientTime: number, now: number, limits: Limits)
	local age = math.max(now - clientTime, 0)
	local d = state.delay
	state.delay = if d == nil then age else d + limits.delayGain * (age - d)
end

-- R-068 #3: the oldest a report may be for this player (see the header).
function HistoryStamp.maxAge(state: State, limits: Limits): number
	local d = state.delay
	if d == nil then
		return limits.maxRewind
	end
	return math.clamp(d + limits.delayMargin, limits.maxRewind, limits.maxReportAge)
end

-- Forget every report (respawn, teleport, fallback) and any open placement grace. The rate window, the counters and
-- the delay estimate (a property of the connection, not the character) stay.
function HistoryStamp.reset(state: State)
	table.clear(state.reports)
	state.fails = 0
	state.placement = nil
end

-- R-175: the server placed the root at `cframe` at server time `now`. The history restarts with that root as an accepted
-- report at `now`, and the placement grace opens: `oldSpots` = where the client may still report from (the newest
-- accepted report before the move, the server root before it; see the header).
function HistoryStamp.place(state: State, cframe: CFrame, now: number, oldSpots: { Vector3 })
	local newest = state.reports[#state.reports]
	local spots = table.clone(oldSpots)
	if newest then
		table.insert(spots, newest.cframe.Position)
	end
	HistoryStamp.reset(state)
	table.insert(state.reports, { time = now, cframe = cframe })
	state.placement = { at = now, root = cframe.Position, oldSpots = spots }
end

-- R-175: is a report at `pos` (stamped `clientTime`, arriving at `now`) a client that hasn't seen `placement` yet?
-- Pure; the grace window and closing it are `offer`'s.
function HistoryStamp.prePlacement(
	placement: Placement,
	clientTime: number,
	pos: Vector3,
	now: number,
	limits: Limits
): boolean
	if clientTime < placement.at then
		return true
	end
	if now > placement.at + limits.placementGrace then
		return false
	end
	-- R-180: classify by the nearer spot, not by the trust radius around the placed root (a short placement's old spot
	-- lies inside that radius, so its stale reports used to reach `plausible` from the placed-root seed and count).
	-- Same spot (dOld = dRoot) or nearer the placed root -> not pre_placement: judged as usual.
	local dOld = math.huge
	for _, spot in placement.oldSpots do
		dOld = math.min(dOld, (pos - spot).Magnitude)
	end
	return dOld <= limits.trustDistance and dOld < (pos - placement.root).Magnitude
end

export type Flags = { airborne: boolean?, blockHeld: boolean?, lean: number? }

-- Type-check an untrusted Net.RootReport payload. Returns (clientTime, root, flags) or nil. R-073: `airborne` /
-- `blockHeld` are optional; present but not a boolean = malformed (the whole report is dropped). R-087: `lean` is
-- optional; present but not a finite number within +-1.2 (TouchMath.leanBound) = malformed (T-255 part C item 3; was exactly -1 / 0 / 1).
function HistoryStamp.parse(payload: unknown): (number?, CFrame?, Flags?)
	if type(payload) ~= "table" then
		return nil, nil, nil
	end
	local p = payload :: { [any]: unknown }
	local clientTime, root = p.clientTime, p.root
	if type(clientTime) ~= "number" or not finite(clientTime) then
		return nil, nil, nil
	end
	if typeof(root) ~= "CFrame" then
		return nil, nil, nil
	end
	local c = root :: CFrame
	local pos, look = c.Position, c.LookVector
	if not (finite(pos.X) and finite(pos.Y) and finite(pos.Z)) then
		return nil, nil, nil
	end
	if not (finite(look.X) and finite(look.Y) and finite(look.Z)) then
		return nil, nil, nil
	end
	local airborne, blockHeld = p.airborne, p.blockHeld
	if airborne ~= nil and type(airborne) ~= "boolean" then
		return nil, nil, nil
	end
	if blockHeld ~= nil and type(blockHeld) ~= "boolean" then
		return nil, nil, nil
	end
	local lean = p.lean
	local unit = Tune.get("Block.LeanAngle")
	local bound = math.max(1, if unit > 0 then math.max(0, Tune.get("Block.AirLeanAngle")) / unit else 0) -- = TouchMath.leanBound
	if lean ~= nil and not (type(lean) == "number" and lean >= -bound and lean <= bound) then -- = TouchMath.validLean
		return nil, nil, nil
	end
	return clientTime,
		c,
		{ airborne = airborne :: boolean?, blockHeld = blockHeld :: boolean?, lean = lean :: number? }
end

-- One report arriving at server time `now`: true if it is inside the rate budget (and counts it).
function HistoryStamp.allowRate(state: State, now: number, limits: Limits): boolean
	if now - state.windowStart >= 1 then
		state.windowStart = now
		state.windowCount = 0
	end
	if state.windowCount >= limits.ratePerWindow then
		return false
	end
	state.windowCount += 1
	return true
end

-- Is `cframe` at `t` a plausible move from the report `from`?
function HistoryStamp.plausible(from: Report, t: number, cframe: CFrame, limits: Limits): boolean
	local dt = t - from.time
	if dt <= 0 then
		return false
	end
	local d = cframe.Position - from.cframe.Position
	local horizontal = Vector3.new(d.X, 0, d.Z).Magnitude
	return horizontal <= limits.maxHorizontalSpeed * dt + limits.slack
		and math.abs(d.Y) <= limits.maxVerticalSpeed * dt + limits.slack
end

local function nearestDistance(p: Vector3, positions: { Vector3 }): number
	local best = math.huge
	for _, q in positions do
		local d = (p - q).Magnitude
		if d < best then
			best = d
		end
	end
	return best
end

local function drop(state: State, reason: Reason, counts: boolean, limits: Limits): (Reason, boolean)
	state.dropped += 1
	if not counts then
		return reason, false
	end
	state.fails += 1
	if state.fails >= limits.maxFails then
		HistoryStamp.reset(state)
		state.fallbacks += 1
		return reason, true
	end
	return reason, false
end

-- Offer a parsed report (rate already checked) arriving at server time `now`. `serverPositions` = the server's own
-- history root positions since clientTime - MaxRewind (TouchService). `lungePoint` (R-172 step 2) = the accepted
-- dive's lunge path point at the report's time (DiveMath.lungeTrustPoint), nil outside a dive: the trust test also
-- passes within RootTrustDistance of it. Plausibility still runs after it. Returns (nil, false) when accepted, else
-- (reason, fellBack) where fellBack is true on the failure that made this player fall back to the server root.
function HistoryStamp.offer(
	state: State,
	clientTime: number,
	root: CFrame,
	now: number,
	serverPositions: { Vector3 },
	limits: Limits,
	flags: Flags?,
	lungePoint: Vector3?
): (Reason?, boolean)
	HistoryStamp.noteDelay(state, clientTime, now, limits)
	if clientTime > now + limits.futureSlack then
		return drop(state, "future", false, limits)
	end
	if clientTime < now - HistoryStamp.maxAge(state, limits) then
		return drop(state, "too_old", false, limits)
	end
	local placement = state.placement
	if placement then
		if HistoryStamp.prePlacement(placement, clientTime, root.Position, now, limits) then
			return drop(state, "pre_placement", false, limits)
		end
		if now > placement.at + limits.placementGrace then
			state.placement = nil
		end
	end
	local t = math.min(clientTime, now)
	local reports = state.reports
	local last = reports[#reports]
	if last and t <= last.time then
		return drop(state, "out_of_order", false, limits)
	end
	if
		nearestDistance(root.Position, serverPositions) > limits.trustDistance
		and not (lungePoint and (root.Position - lungePoint).Magnitude <= limits.trustDistance)
	then
		return drop(state, "untrusted", true, limits)
	end
	if last and not HistoryStamp.plausible(last, t, root, limits) then
		return drop(state, "implausible", true, limits)
	end
	state.fails = 0
	state.placement = nil -- R-175: the client's move has landed
	table.insert(reports, {
		time = t,
		cframe = root,
		airborne = flags and flags.airborne,
		blockHeld = flags and flags.blockHeld,
		lean = flags and flags.lean,
	})
	local cutoff = now - limits.historySeconds
	while #reports > 0 and reports[1].time < cutoff do
		table.remove(reports, 1)
	end
	return nil, false
end

-- R-172 step 2: where a dive that started at `diveAt` started, for its lunge trust point: the player's own accepted
-- report at diveAt (rootAt: tighter than the server's copy, which trails a sprint by ~7-10 studs), else `serverRoot`
-- (the server's own sample at diveAt, as A-025's TouchService lungeRoot uses), else nil.
function HistoryStamp.diveStart(state: State, diveAt: number, limits: Limits, serverRoot: Vector3?): Vector3?
	local reported = HistoryStamp.rootAt(state, diveAt, limits)
	return if reported then reported.Position else serverRoot
end

-- The reported root at time t (see the header), or nil for the server's own sample.
function HistoryStamp.rootAt(state: State, t: number, limits: Limits): CFrame?
	local reports = state.reports
	local n = #reports
	if n == 0 then
		return nil
	end
	local newest = reports[n]
	if t >= newest.time then
		return if t - newest.time <= limits.fresh then newest.cframe else nil
	end
	for i = n - 1, 1, -1 do
		local a = reports[i]
		if a.time <= t then
			local b = reports[i + 1]
			if b.time - a.time > limits.fresh then
				return nil
			end
			return a.cframe:Lerp(b.cframe, (t - a.time) / (b.time - a.time))
		end
	end
	return nil -- before the oldest report
end

-- R-073: the reported flags at time t: from the reports around t, permissive like the server's own samples (true if
-- either says true; nil if neither carries the flag). Past the newest report: its flags while it is fresh. (nil, nil)
-- where rootAt has no report.
function HistoryStamp.flagsAt(state: State, t: number, limits: Limits): (boolean?, boolean?)
	local reports = state.reports
	local n = #reports
	if n == 0 then
		return nil, nil
	end
	local newest = reports[n]
	if t >= newest.time then
		if t - newest.time <= limits.fresh then
			return newest.airborne, newest.blockHeld
		end
		return nil, nil
	end
	local function either(x: boolean?, y: boolean?): boolean?
		if x == nil and y == nil then
			return nil
		end
		return x == true or y == true
	end
	for i = n - 1, 1, -1 do
		local a = reports[i]
		if a.time <= t then
			local b = reports[i + 1]
			if b.time - a.time > limits.fresh then
				return nil, nil
			end
			return either(a.airborne, b.airborne), either(a.blockHeld, b.blockHeld)
		end
	end
	return nil, nil
end

-- R-245: the jump-serve take-off X from the player's own stream: the root X of the newest accepted report at or before
-- t whose `airborne` is false (root and flag from one client instant, R-073; the client sends an edge report on the
-- take-off, and a dropped edge report leaves the last grounded one before it). nil (the caller uses the server
-- history's X) when the stream isn't fresh at t (past the newest report by more than limits.fresh, as flagsAt), t is
-- before the oldest report, the walk back meets a gap wider than limits.fresh (the player may have landed in it) or a
-- report without the flag, or no grounded report is kept.
function HistoryStamp.groundedXAt(state: State, t: number, limits: Limits): number?
	local reports = state.reports
	local n = #reports
	if n == 0 or t - t ~= 0 then
		return nil
	end
	local i = n
	while i >= 1 and reports[i].time > t do
		i -= 1
	end
	if i < 1 then
		return nil
	end
	if i == n and t - reports[n].time > limits.fresh then
		return nil
	end
	if i < n and reports[i + 1].time - reports[i].time > limits.fresh then
		return nil
	end
	for j = i, 1, -1 do
		local r = reports[j]
		if r.airborne == nil then
			return nil
		elseif r.airborne == false then
			return r.cframe.Position.X
		end
		if j > 1 and r.time - reports[j - 1].time > limits.fresh then
			return nil
		end
	end
	return nil
end

-- R-087: the reported block lean side at time t (see the header): the newest report at or before t, nil where rootAt
-- has none (past the newest report: while it is fresh; between two reports more than `fresh` apart: none) or that
-- report carries no side.
function HistoryStamp.leanAt(state: State, t: number, limits: Limits): number?
	local reports = state.reports
	local n = #reports
	if n == 0 then
		return nil
	end
	local newest = reports[n]
	if t >= newest.time then
		return if t - newest.time <= limits.fresh then newest.lean else nil
	end
	for i = n - 1, 1, -1 do
		local a = reports[i]
		if a.time <= t then
			if reports[i + 1].time - a.time > limits.fresh then
				return nil
			end
			return a.lean
		end
	end
	return nil
end

-- R-073: one stamped flag. `reported` = the report's flag (nil = none), `serverAt` = the server's own flag at that
-- time, `serverWithin()` = was the server's flag true anywhere within +-tolerance (only asked for a reported true).
function HistoryStamp.stampFlag(reported: boolean?, serverAt: boolean, serverWithin: () -> boolean): boolean
	if reported == nil then
		return serverAt
	end
	if reported == false then
		return false
	end
	return serverWithin()
end

-- R-073: how far the stamped history is final over (from, to]. A report that says airborne and blockHeld (an active
-- block) whose flags the server has not confirmed (`confirmed(time)`) while it still could (now < time + tolerance)
-- holds it back: the result is the report before it (or `from`), since the permissive flagsAt already uses its flags
-- after that one. `to` when nothing is pending.
function HistoryStamp.safeUntil(
	state: State,
	from: number,
	to: number,
	confirmed: (t: number) -> boolean,
	tolerance: number,
	now: number
): number
	local before = from
	for _, r in state.reports do
		if r.time > to then
			break
		end
		if r.time > from then
			if
				r.airborne == true
				and r.blockHeld == true
				and now < r.time + tolerance
				and not confirmed(r.time)
			then
				return before
			end
			before = r.time
		end
	end
	return to
end

-- R-073: the newest accepted report's time, or nil.
function HistoryStamp.newestTime(state: State): number?
	local r = state.reports[#state.reports]
	return if r then r.time else nil
end

-- R-150: the reported root velocity at time t, measured backward from t over reports that have really arrived: b = the
-- newest report at or before t, a = the newest report at least `window` older than b; both within limits.fresh of t.
-- Returns (b - a) / (b.time - a.time), or nil without such a pair (no reports, a gap past fresh). Reports after t are
-- never read: online, the report stamped just after a press reaches the server after the press request, so a window
-- centred on t would mix the newest report with a span that claims the later one (about half the speed).
function HistoryStamp.velocityAt(state: State, t: number, limits: Limits, window: number): Vector3?
	local reports = state.reports
	local bi: number? = nil
	for i = #reports, 1, -1 do
		if reports[i].time <= t then
			bi = i
			break
		end
	end
	if bi == nil then
		return nil
	end
	local b = reports[bi]
	if t - b.time > limits.fresh then
		return nil
	end
	for i = bi - 1, 1, -1 do
		local a = reports[i]
		if t - a.time > limits.fresh then
			return nil
		end
		local span = b.time - a.time
		if span >= window - 1e-9 and span > 0 then
			return (b.cframe.Position - a.cframe.Position) / span
		end
	end
	return nil
end

-- The newest report carried to time t: (position, velocity), or nil when it is older than RootReportFresh. The
-- velocity is the finite difference to the newest report at least VELOCITY_SPAN older (zero without one within
-- RootReportFresh). For BotService's hitter commit (T-090 part 8 / A-054).
local VELOCITY_SPAN = 1 / 30
function HistoryStamp.latest(state: State, t: number, limits: Limits): (Vector3?, Vector3?, number?)
	local reports = state.reports
	local n = #reports
	if n == 0 then
		return nil, nil, nil
	end
	local newest = reports[n]
	local age = t - newest.time
	if age > limits.fresh then
		return nil, nil, nil
	end
	local velocity = Vector3.zero
	for i = n - 1, 1, -1 do
		local r = reports[i]
		local span = newest.time - r.time
		if span > limits.fresh then
			break
		end
		if span >= VELOCITY_SPAN - 1e-9 then
			velocity = (newest.cframe.Position - r.cframe.Position) / span
			break
		end
	end
	return newest.cframe.Position + velocity * math.max(age, 0), velocity, newest.time
end

return HistoryStamp
