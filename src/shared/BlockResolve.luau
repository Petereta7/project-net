--!strict
-- BlockResolve (T-089 / A-049): the server-resolved block on the hitter's rewound path.
--
-- A spike accepted with rewind r starts a path whose first r seconds are already in the past, and that is exactly when
-- it crosses a block at the net: no blocker (bot or human) can have seen it, so nobody can request the block. Blocking
-- is intent (block held + airborne + in net range), and the server knows all three for every blocker at the rewound
-- time, so it resolves that past part itself. The future part (after the path reached the clients) stays client-
-- requested, as before.
--
-- BlockResolve.resolve(traj, t0, t1, blockers, step) walks the spike path over [t0, t1] in steps of at most `step`
-- (Config.Net.HitSweepTime). Per step and blocker:
--   * the ball's move is taken relative to the blocker's body (TouchMath.bodySegment with the blocker's roots at both
--     ends, box built on the end root: the client's relativeSegment form; R-046, and R-051's teleport guard returns the
--     world segment);
--   * TouchMath.blockSweepFraction with tolerance 0 (no client claim to forgive), x the blocker's hitbox mult at the end;
--     R-087 (T-109): the box rolled by the blocker's lean side at the end (`leanAt`, nil / 0 = upright); the
--     deflection (applyHit -> buildBlock) ignores the lean, like a client-requested leaned block;
--   * the block must be active at the entry time (TouchMath.blockActive(held, airborne, root)) and the ball incoming
--     there (TouchMath.blockIncoming(velocityAt(entry), root)); a step that fails this is skipped and the walk goes on
--     (the blocker may still take off while the ball is in the box).
-- Result: the earliest entry over all blockers ({ id, t, fraction } with `fraction` along that step); a tie goes to
-- the lower |id| (deterministic). nil if none, or if t1 <= t0.
--
-- BlockResolve.windowEnd(traj, now): the end of the resolve window, game time now but never past the path's first net /
-- tape / antenna event or its landing (a ball stopped by the net can't be blocked behind it).
--
-- BlockResolve.apply(spikeTraj, kind, t0, t1, blockers, step, hooks): resolve, then the Block of the winning blocker at
-- the entry time through the block() internals: that blocker's root at the entry, hooks.zone(id, entry) multipliers,
-- hooks.spend(id, Stamina.BlockCost, entry) x Zone power, hooks.addTouch(id), TouchMath.buildBlock with the spike's kind
-- (the wipe band). Returns { hit, traj, wipe, power, root } or nil. The caller broadcasts only the Block.
--
-- BlockResolve.lateRequestBlocked(...): a client Block request on a ball the server already blocked this way is
-- answered already_blocked when it comes from the blocker's side (the resolving blocker or a teammate at the net).
--
-- R-080: that rule needs the blocked ball to still be live. A late Block request that arrives after the block path
-- has landed (no_ball, lag >= 0.2) or after the next touch (stale) is answered already_blocked too, but only for the
-- credited blocker itself and only until the next serve: BlockResolve.lateBlockReason(kind, reason, credits, requester)
-- with `credits` = the players whose server-resolved Block was applied this rally (TouchService keeps it; cleared when
-- BlockResolve.creditsReset(toucher, serve) says a new rally started). Every other late request keeps its reason.
--
-- R-073 (A-058) continuous resolve: a path that was not blocked at acceptance stays watched. BlockResolve.newPending
-- opens a window [from, cap] with cap = the path's first net / tape / antenna event or landing, its exit from every
-- block box's reach on the defending side (BlockResolve.netExit), and contact + MaxRewind. BlockResolve.advance (every
-- Heartbeat) walks each blocker from where it got to (`progress`) up to its own coverage: the newest time its history
-- is final (a bot: the server's newest sample; a human: its newest accepted RootReport, held back while a stamped
-- block flag in it is still unconfirmed, never older than now - MaxRewind; fix 4: the part past a human's reports is
-- passed over untested, BlockResolve.coverage). The earliest entry wins once it is
-- definitive: every other blocker has been checked up to it. Then the caller applies it at its entry time
-- (BlockResolve.applyHit), exactly like the acceptance-time one; a late client request for it is already_blocked.
--
-- Pure: no services, no clock. TouchService (game) and tests/MatchSim (sim) both call it.

local BallSim = require("./BallSim")
local Config = require("./Config")
local Trajectory = require("./Trajectory")
local TouchMath = require("./TouchMath")
local Tune = require("./Tune")

export type Blocker = {
	id: number,
	rootAt: (t: number) -> CFrame?,
	heldAt: (t: number) -> boolean,
	airborneAt: (t: number) -> boolean,
	hitboxMult: (t: number) -> number,
	leanAt: ((t: number) -> number)?, -- R-087: the held lean side -1 / 0 / 1 at t (nil = always upright)
}

export type Hit = {
	id: number,
	t: number,
	fraction: number,
}

export type Hooks = {
	zone: (id: number, t: number) -> { power: number, hitbox: number }?,
	spend: (id: number, cost: number, t: number) -> number,
	addTouch: (id: number) -> (),
}

export type Applied = {
	hit: Hit,
	traj: Trajectory.Trajectory,
	wipe: boolean,
	power: number,
	root: CFrame,
}

-- R-073: a watched spike / feint path (newPending / advance).
export type Pending = {
	traj: Trajectory.Trajectory,
	kind: string,
	from: number, -- every blocker's walk starts here
	cap: number, -- nothing is resolved past this (see the header)
	progress: { [number]: number }, -- per blocker id: walked up to here with no entry before it
	entries: { [number]: Hit }, -- per blocker id: its first entry (the winner once definitive)
	done: boolean,
}

local BlockResolve = {}

-- Earliest legal entry of one blocker over [t0, t1] (n equal steps), or nil.
local function firstEntry(
	traj: Trajectory.Trajectory,
	t0: number,
	t1: number,
	n: number,
	b: Blocker
): (number?, number?)
	local dt = (t1 - t0) / n
	local ta = t0
	local rootA = b.rootAt(ta)
	local from = Trajectory.positionAt(traj, ta)
	for i = 1, n do
		local tb = if i == n then t1 else t0 + dt * i
		local rootB = b.rootAt(tb)
		local to = Trajectory.positionAt(traj, tb)
		if rootA and rootB then
			local relFrom, relTo =
				TouchMath.bodySegment(from, to, rootA.Position, rootB.Position, rootB.Position)
			local leanAt = b.leanAt
			local lean = if leanAt then leanAt(tb) else nil
			local fraction = TouchMath.blockSweepFraction(relFrom, relTo, rootB, b.hitboxMult(tb), 0, lean)
			if fraction and leanAt and leanAt(TouchMath.entryTime(ta, tb, fraction)) ~= lean then
				-- R-087: the side changed inside this step; the box is the one held at the entry (a press after the
				-- ball got there can't reach back, a release before it can't keep the leaned box). Re-swept once
				-- with that side; still a different side at the new entry = no entry in this step.
				lean = leanAt(TouchMath.entryTime(ta, tb, fraction))
				fraction = TouchMath.blockSweepFraction(relFrom, relTo, rootB, b.hitboxMult(tb), 0, lean)
				if fraction and leanAt(TouchMath.entryTime(ta, tb, fraction)) ~= lean then
					fraction = nil
				end
			end
			if fraction then
				local entry = TouchMath.entryTime(ta, tb, fraction)
				local root = b.rootAt(entry) or rootB
				if
					TouchMath.blockActive(b.heldAt(entry), b.airborneAt(entry), root.Position)
					and TouchMath.blockIncoming(Trajectory.velocityAt(traj, entry), root)
				then
					return entry, fraction
				end
			end
		end
		ta, rootA, from = tb, rootB, to
	end
	return nil, nil
end

function BlockResolve.resolve(
	traj: Trajectory.Trajectory,
	t0: number,
	t1: number,
	blockers: { Blocker },
	step: number
): Hit?
	if not (t1 > t0) or not (step > 0) then
		return nil
	end
	local n = math.max(1, math.ceil((t1 - t0) / step - 1e-9))
	local best: Hit? = nil
	for _, b in blockers do
		local t, fraction = firstEntry(traj, t0, t1, n, b)
		if t and fraction then
			local cur = best
			if cur == nil or t < cur.t or (t == cur.t and math.abs(b.id) < math.abs(cur.id)) then
				best = { id = b.id, t = t, fraction = fraction }
			end
		end
	end
	return best
end

function BlockResolve.windowEnd(traj: Trajectory.Trajectory, now: number): number
	local plan = BallSim.plan(traj)
	local t1 = math.min(now, plan.landTime)
	for _, et in { plan.netTime, plan.tapeTime, plan.faultTime } do
		if et then
			t1 = math.min(t1, et)
		end
	end
	return t1
end

function BlockResolve.apply(
	spikeTraj: Trajectory.Trajectory,
	kind: string,
	t0: number,
	t1: number,
	blockers: { Blocker },
	step: number,
	hooks: Hooks
): Applied?
	local hit = BlockResolve.resolve(spikeTraj, t0, t1, blockers, step)
	if not hit then
		return nil
	end
	return BlockResolve.applyHit(spikeTraj, kind, hit, blockers, hooks)
end

-- The Block of `hit`'s blocker at the entry time (apply's second half; R-073's late hits use it directly).
function BlockResolve.applyHit(
	spikeTraj: Trajectory.Trajectory,
	kind: string,
	hit: Hit,
	blockers: { Blocker },
	hooks: Hooks
): Applied?
	local root: CFrame? = nil
	for _, b in blockers do
		if b.id == hit.id then
			root = b.rootAt(hit.t)
		end
	end
	if not root then
		return nil
	end
	local zone = hooks.zone(hit.id, hit.t)
	local hitboxMult = if zone then zone.hitbox else 1
	local power = hooks.spend(hit.id, Config.Stamina.BlockCost, hit.t) * (if zone then zone.power else 1)
	hooks.addTouch(hit.id)
	local traj, wipe = TouchMath.buildBlock(spikeTraj, hit.t, root, hitboxMult, power, kind)
	return { hit = hit, traj = traj, wipe = wipe, power = power, root = root }
end

-- R-073: the farthest a ball centre can be from the net plane (X = 0) and still touch a block box: a root at
-- Block.MaxNetDistance, the box pushed BoxForward along the facing, its half-diagonal at the largest hitbox multiplier
-- (Zone x Wide Guard), plus the ball radius. R-087: a leaned box (T-109, rolled LeanAngle about the facing axis
-- through the root) reaches wider across the facing: its centre swings BoxUp sin a sideways and its own horizontal
-- half-extent there is half-width cos a + half-height sin a (the larger of that and the upright half-width). T-111: the
-- sizes / offsets are read through Tune.get, and a side offset (Block.BoxSide, either sign) widens `across` by its size.
function BlockResolve.reach(): number
	local mult = math.max(1, Config.Zone.HitboxMultiplier)
		* math.max(1, Config.Techniques.WideGuardHitboxMultiplier)
	local a = math.rad(math.min(90, math.abs(Tune.get("Block.LeanAngle"))))
	local width, height, depth = Tune.get("Block.Width"), Tune.get("Block.Height"), Tune.get("Block.Depth")
	local across = math.max(
		width / 2 * mult,
		math.abs(Tune.get("Block.BoxUp")) * math.sin(a)
			+ (width / 2 * math.cos(a) + height / 2 * math.sin(a)) * mult
	) + math.abs(Tune.get("Block.BoxSide"))
	local halfDiagonal = math.sqrt(across * across + (depth / 2 * mult) ^ 2)
	return Config.Block.MaxNetDistance
		+ math.abs(Tune.get("Block.BoxForward"))
		+ halfDiagonal
		+ Config.Ball.Diameter / 2
end

-- R-073: the first time in [t0, tEnd] (sampled every `step`) the ball is on the defending side (`defendSide`, the X
-- sign of the blockers' court) farther than reach() from the net: no block box can touch it from then on. tEnd if
-- it never gets there.
function BlockResolve.netExit(
	traj: Trajectory.Trajectory,
	t0: number,
	defendSide: number,
	tEnd: number,
	step: number
): number
	local reach = BlockResolve.reach()
	local t = t0
	while t < tEnd do
		if Trajectory.positionAt(traj, t).X * defendSide > reach then
			return t
		end
		t += step
	end
	return tEnd
end

-- R-073: watch a spike / feint path (contact `t0`) from `from` (the acceptance window start: the contact, or a
-- Stillpoint pick's freeze instant). `defendSide` = the blockers' court X sign.
function BlockResolve.newPending(
	traj: Trajectory.Trajectory,
	kind: string,
	t0: number,
	from: number,
	defendSide: number,
	maxRewind: number,
	step: number
): Pending
	local cap = math.min(BlockResolve.windowEnd(traj, math.huge), t0 + maxRewind)
	cap = BlockResolve.netExit(traj, from, defendSide, cap, step)
	return {
		traj = traj,
		kind = kind,
		from = from,
		cap = cap,
		progress = {},
		entries = {},
		done = not (cap > from),
	}
end

-- R-073 fix 4 (A-064): one blocker's coverage for advance: (final, tested). `server` = the server's newest sample
-- time; `stream` = how far the blocker's own accepted RootReports reach (held back by an unconfirmed stamped block),
-- nil when it has no report stream (a bot, or a human in the R-064 fallback state). Everything before now -
-- maxRewind is final (nothing is rewound further), but with a stream only the part its reports cover is tested: an
-- entry no report covered is never resolved on the stale server sample (it made false wipes at 0.2 s lag, Q-027); a
-- late client request may still claim it under the usual rules. Without a stream the server sample is tested, as
-- before R-064.
function BlockResolve.coverage(
	server: number,
	stream: number?,
	now: number,
	maxRewind: number
): (number, number)
	local final = math.max(stream or server, now - maxRewind)
	return final, if stream then math.min(stream, final) else final
end

-- R-073: walk every blocker up to min(coverage(id), cap) and return the winning entry once it is definitive (every
-- blocker without an entry has been walked up to it), else nil. `done` is set when a hit is returned or when every
-- blocker has been walked to the cap without one. A blocker missing from a later call (it left) is ignored.
-- coverage(id) returns (final, tested?) (BlockResolve.coverage): the walk is final up to `final` but entries are only
-- searched up to `tested` (default `final`); the part in between is passed over without a test (fix 4, A-064).
function BlockResolve.advance(
	p: Pending,
	blockers: { Blocker },
	coverage: (id: number) -> (number, number?),
	step: number
): Hit?
	if p.done then
		return nil
	end
	for _, b in blockers do
		if not p.entries[b.id] then
			local from = p.progress[b.id] or p.from
			local final, tested = coverage(b.id)
			local to = math.min(final, p.cap)
			if to > from then
				local testTo = math.min(tested or to, to)
				local t, fraction = nil, nil
				if testTo > from then
					local n = math.max(1, math.ceil((testTo - from) / step - 1e-9))
					t, fraction = firstEntry(p.traj, from, testTo, n, b)
				end
				if t and fraction then
					p.entries[b.id] = { id = b.id, t = t, fraction = fraction }
					p.progress[b.id] = t
				else
					p.progress[b.id] = to
				end
			else
				p.progress[b.id] = from
			end
		end
	end
	local best: Hit? = nil
	for _, b in blockers do
		local e = p.entries[b.id]
		if e then
			local cur = best
			if cur == nil or e.t < cur.t or (e.t == cur.t and math.abs(e.id) < math.abs(cur.id)) then
				best = e
			end
		end
	end
	local walkedTo = math.huge -- how far every blocker without an entry has been walked
	for _, b in blockers do
		if not p.entries[b.id] then
			walkedTo = math.min(walkedTo, p.progress[b.id] or p.from)
		end
	end
	if best then
		if walkedTo >= best.t then
			p.done = true
			return best
		end
		return nil
	end
	if walkedTo >= p.cap then
		p.done = true
	end
	return nil
end

-- `liveKind` / `liveToucher` / `liveResolved` = the live trajectory (BallService); `requester` = the requesting
-- blocker's id; the sides are TouchMath.blockerSide of the resolving blocker and of the requester (nil = unknown).
function BlockResolve.lateRequestBlocked(
	liveKind: string?,
	liveResolved: boolean,
	liveToucher: number?,
	requester: number,
	resolverSide: number?,
	requesterSide: number
): boolean
	if liveKind ~= "Block" or not liveResolved or liveToucher == nil then
		return false
	end
	return liveToucher == requester or resolverSide == requesterSide
end

-- R-080: the credited blockers of the rally (UserIds; bots negative) whose Block the server resolved.
export type Credits = { [number]: boolean }

-- R-080: the reason to answer for a rejected touch request before the per-kind checks. A Block from a player in
-- `credits` that failed with no_ball or stale is already_blocked; anything else keeps `reason`.
function BlockResolve.lateBlockReason(
	kind: string,
	reason: string,
	credits: Credits,
	requester: number
): string
	if kind == "Block" and (reason == "no_ball" or reason == "stale") and credits[requester] then
		return "already_blocked"
	end
	return reason
end

-- R-080: does a new trajectory (BallService.Changed: toucher, serve flag) start a new rally, so the credits clear?
-- A serve, or a launch with no toucher (the serve toss, a practice ball, a debug launch).
function BlockResolve.creditsReset(toucher: number?, serve: boolean): boolean
	return serve or toucher == nil
end

return BlockResolve
