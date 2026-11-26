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
-- Pure: no services, no clock. TouchService (game) and tests/MatchSim (sim) both call it.

local BallSim = require("./BallSim")
local Config = require("./Config")
local Trajectory = require("./Trajectory")
local TouchMath = require("./TouchMath")

export type Blocker = {
	id: number,
	rootAt: (t: number) -> CFrame?,
	heldAt: (t: number) -> boolean,
	airborneAt: (t: number) -> boolean,
	hitboxMult: (t: number) -> number,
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
			local fraction = TouchMath.blockSweepFraction(relFrom, relTo, rootB, b.hitboxMult(tb), 0)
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

return BlockResolve
