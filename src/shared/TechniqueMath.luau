--!strict
-- TechniqueMath (T-067, GDD 3.12b): pure rules for technique activation. No Instance / `game` access (loads in Lune).
-- TechniqueService gathers the facts (cooldown, freeze state, TouchService's spike checks) and asks here for the verdict,
-- so the order of the checks and the readout text are testable offline.

local DiveMath = require("./DiveMath")
local Trajectory = require("./Trajectory")

local TechniqueMath = {}

export type StillpointFacts = {
	enabled: boolean, -- Config.Techniques.StillpointEnabled
	slot: number, -- requested slot (Stillpoint is slot 1)
	cooldownLeft: number, -- game seconds until ready (<= 0 = ready)
	frozen: boolean, -- a freeze is running
	contactReason: string?, -- TouchService:CheckSpikeContact's rejection (nil = a legal spike contact now)
}

-- First failing check, nil = accept. Order: disabled, wrong_slot, frozen, cooldown, then the spike contact
-- (not_airborne / out_of_range / no_ball / own_touch / ...), so a spam of presses during a freeze reads "frozen".
-- R-121: the spike contact also starts with TouchMath.preReason, so `contactReason` can be "in_replay" (replay menu
-- open) or "frozen" (the press's time was read inside a freeze, though the freeze has ended by the time it arrives).
function TechniqueMath.stillpointReason(f: StillpointFacts): string?
	if not f.enabled then
		return "disabled"
	end
	if f.slot ~= 1 then
		return "wrong_slot"
	end
	if f.frozen then
		return "frozen"
	end
	if f.cooldownLeft > 0 then
		return "cooldown"
	end
	return f.contactReason
end

-- R-038 (A-110 §1): an accepted Stillpoint judged at game time `t` (the clamped press time) and received at game time
-- `gR`, real time `realNow`. Returns (d, untilReal): d = gR - t clamped to [0, maxRewind] (the lead the freeze starts
-- late by), untilReal = realNow - d + freezeTime (the freeze ends freezeTime after the press, not after the receipt).
function TechniqueMath.freezeShift(
	t: number,
	gR: number,
	realNow: number,
	freezeTime: number,
	maxRewind: number
): (number, number)
	local d = gR - t
	if d ~= d then
		d = 0
	end
	d = math.clamp(d, 0, maxRewind)
	return d, realNow - d + freezeTime
end

-- R-038: the live path re-issued `d` game seconds later (same p0, v0, curves, gravity, drag; t0 + d), so the ball
-- that was at positionAt(traj, t) at the press is there at the freeze's instant t + d. d <= 0 -> the same table.
function TechniqueMath.shiftTrajectory(traj: Trajectory.Trajectory, d: number): Trajectory.Trajectory
	if not (d > 0) then
		return traj
	end
	return Trajectory.new(traj.p0, traj.v0, traj.t0 + d, traj.curves, traj.gravity, traj.drag)
end

-- Finite in every component (x - x is NaN for NaN and for +-inf).
local function finiteVec(v: Vector3?): boolean
	return v ~= nil and v.X - v.X == 0 and v.Y - v.Y == 0 and v.Z - v.Z == 0
end

-- R-038 slice 3 (A-110 §1, last bullet): where the server anchors the hitter. `resolved` = the root the spike check
-- resolved at the press time t (the trusted claimed root, or the history sample); `velocity` = the reported root
-- velocity at t (R-150: HistoryStamp.velocityAt, backward from t; nil = none). Returns (anchor CFrame, velocity): nil
-- anchor (not finite, or no resolved root) = anchor where the root is now; nil velocity (none, not finite, or no
-- anchor) = keep the reading at the anchoring.
function TechniqueMath.hitterAnchor(resolved: CFrame?, velocity: Vector3?): (CFrame?, Vector3?)
	local anchor: CFrame? = nil
	if resolved and finiteVec(resolved.Position) and finiteVec(resolved.LookVector) then
		anchor = resolved
	end
	if anchor and finiteVec(velocity) then
		return anchor, velocity
	end
	return anchor, nil
end

-- The rotation a held root keeps: the report's (`facing`, RootReportService:RootAt) when its axes are finite, else the
-- server copy's. Shared by defenderHold and diveHoldPath (R-251 item 3).
function TechniqueMath.holdTurn(server: CFrame, facing: CFrame?): CFrame
	return if facing
			and finiteVec(facing.LookVector)
			and finiteVec(facing.UpVector)
			and finiteVec(facing.RightVector)
		then facing.Rotation
		else server.Rotation
end

-- T-268 B2 (audit B2): where the server holds a human who isn't the hitter. The freeze anchors every player's root on
-- the server, and an anchored root is server-owned, so the server's copy replicates back to that player: his own copy
-- (a trip behind his client) snapped him back ~4-5 studs when sprinting at 150 ms. He is held instead at his newest
-- RootReport carried to the freeze (`reported` / `velocity` = RootReportService:Latest(player, now before the freeze);
-- nil = no fresh report: keep the server copy), facing as `facing` (the newest report's root; nil = the server's). The
-- carried root never sinks below `minY` (the standing root: a falling player's straight-line carry can pass the floor).
-- Returns (the hold CFrame, the velocity he gets back at the unfreeze: nil = keep the reading at the anchoring,
-- `lifted`: R-251 N10b, the floor clamp raised the reported Y by more than LIFT_EPS). A lifted hold's velocity has no
-- upward part (TechniqueMath.noRiseAfterLift): a root still rising out of a dive's lowered HipHeight is clamped to the
-- standing root, so the release starts flat there instead of hopping ~0.6 studs on the restored rise.
local LIFT_EPS = 0.001

-- R-251 item 4 (A's N12b): `maxY` (nil / NaN = no ceiling; TechniqueMath.holdCeilingY) caps the held Y: a grounded report
-- carried up at a stale rise is held at the standing root, never above it. The 4th return `capped` = the ceiling cut
-- the Y by more than LIFT_EPS; a capped hold's velocity has no upward part either (as a lift).
function TechniqueMath.defenderHold(
	server: CFrame,
	reported: Vector3?,
	velocity: Vector3?,
	facing: CFrame?,
	minY: number,
	maxY: number?
): (CFrame, Vector3?, boolean, boolean)
	if not reported or not finiteVec(reported) or minY - minY ~= 0 then
		return server, nil, false, false
	end
	local lifted = minY - reported.Y > LIFT_EPS
	local y = math.max(reported.Y, minY)
	local capped = false
	if maxY and maxY - maxY == 0 then
		capped = y - maxY > LIFT_EPS
		y = math.min(y, maxY)
	end
	local pos = Vector3.new(reported.X, y, reported.Z)
	local vel = if finiteVec(velocity)
		then TechniqueMath.noRiseAfterLift(velocity :: Vector3, lifted or capped)
		else nil
	return CFrame.new(pos) * TechniqueMath.holdTurn(server, facing), vel, lifted, capped
end

-- R-251 item 4 (A's N12b): the ceiling holdOne passes defenderHold. A player who is NOT diving at the freeze and whose
-- report at that instant says grounded (`airborne == false`, RootReportService:FlagsAt) is never held above his
-- standing root `standY`: the report carried at a stale rise (a root still coming up out of a dive's restored
-- HipHeight) would hold him at up to 3.39 and drop him at the release. Diving, a real jump (`true`) or no fresh flag
-- (nil) -> nil (no ceiling).
function TechniqueMath.holdCeilingY(standY: number, diving: boolean, airborne: boolean?): number?
	if diving or airborne ~= false then
		return nil
	end
	return standY
end

-- R-251 item 3 (A's N12, class G / K): is a diver held on his dive's own path instead of his report? Yes when there is
-- no fresh report (`reportStamp` nil / not finite) or the newest report was stamped before `diveAt + settle`
-- (Stillpoint.DiveReportSettle: R-152's ~0.09 s fall of the root to the dive root, plus a frame): such a report shows
-- him standing, carried at his pre-dive velocity, so it misses both the lowered root and the lunge. A report stamped
-- at or after `diveAt + settle` -> false (today's hold).
function TechniqueMath.diveHold(reportStamp: number?, diveAt: number, settle: number): boolean
	if reportStamp == nil or reportStamp - reportStamp ~= 0 then
		return true
	end
	return reportStamp < diveAt + settle
end

-- R-251 item 3: the hold on the dive's own path `elapsed` s after the dive start: the point the server trusts reports
-- against (DiveMath.predictedRoot of `start`, already at DiveMath.diveRootY, along `dir`), turned as defenderHold turns,
-- and the lunge velocity there (dir x DiveMath.lungeSpeed(elapsed), Y 0: 0 once the lunge is over).
function TechniqueMath.diveHoldPath(
	server: CFrame,
	facing: CFrame?,
	start: Vector3,
	dir: Vector3,
	elapsed: number
): (CFrame, Vector3)
	local pos = DiveMath.predictedRoot(start, dir, elapsed)
	local v = dir * DiveMath.lungeSpeed(elapsed)
	return CFrame.new(pos) * TechniqueMath.holdTurn(server, facing), Vector3.new(v.X, 0, v.Z)
end

-- R-251 N10b: the velocity a held root gets back at the unfreeze after a floor lift: Y = min(v.Y, 0), X / Z kept. Not
-- lifted -> `v` unchanged. (Also applied by the server to the anchoring reading when the report had no velocity.)
function TechniqueMath.noRiseAfterLift(v: Vector3, lifted: boolean): Vector3
	if not lifted or not (v.Y > 0) then
		return v
	end
	return Vector3.new(v.X, 0, v.Z)
end

-- R-251 N10 (class K): a human's dive pressed within one uplink before a Stillpoint freeze reaches the server after
-- holdRoots ran, so he was clamped to the standing root (R-244's floor saw "not diving"). When that dive is accepted
-- during the freeze, his hold is re-run with the dive known. Re-hold (true) only when the dive is live at the freeze's
-- instant (`busy` = DiveMath.busy(liveNow, at)), the root wasn't anchored by someone else, he is a human (a bot has no
-- report and no dive remote) and the new hold is LOWER (only lower, never lift: `newY < heldY`). NaN -> false.
function TechniqueMath.lateDiveRehold(
	heldY: number,
	newY: number,
	busy: boolean,
	wasAnchored: boolean,
	isBot: boolean
): boolean
	return busy and not wasAnchored and not isBot and newY < heldY
end

-- R-244: the floor clamp defenderHold gets (its `minY`): the root height the player really has. A diver's client lowers
-- HipHeight to standingHip x Anim.DiveHipHeightScale for the whole dive, so his reported root sits at
-- DiveMath.diveRootY(standY, hip) (0.8 studs under the standing root); clamping him to `standY` would lift him for the
-- whole freeze and drop him at the unfreeze. Not diving -> `standY`.
function TechniqueMath.holdFloorY(standY: number, hip: number, diving: boolean): number
	return if diving then DiveMath.diveRootY(standY, hip) else standY
end

-- Cooldown to apply after an activation: the practice cooldown while any practice mode is on.
function TechniqueMath.cooldownFor(practiceOn: boolean, cooldown: number, practiceCooldown: number): number
	return if practiceOn then practiceCooldown else cooldown
end

-- T-082: the cooldown an actor gets. Bots always get the real one, even in practice (the practice cooldown is for a
-- human testing; bots must not spam freezes).
function TechniqueMath.cooldownForActor(
	practiceOn: boolean,
	isBot: boolean,
	cooldown: number,
	practiceCooldown: number
): number
	return TechniqueMath.cooldownFor(practiceOn and not isBot, cooldown, practiceCooldown)
end

-- Game seconds left until readyAt (0 when ready; nil readyAt = never used).
function TechniqueMath.cooldownLeft(readyAt: number?, now: number): number
	if not readyAt then
		return 0
	end
	return math.max(0, readyAt - now)
end

-- `[NET] Stillpoint <accepted|rejected reason> (cooldown left x.x s)`
function TechniqueMath.readout(result: string, cooldownLeft: number): string
	local verdict = if result == "accepted" then "accepted" else `rejected {result}`
	return string.format("[NET] Stillpoint %s (cooldown left %.1f s)", verdict, cooldownLeft)
end

-- Is a remote request too soon after the previous one (rate limit)? `last` nil = first request.
function TechniqueMath.rateLimited(last: number?, now: number, interval: number): boolean
	return last ~= nil and now - last < interval
end

-- R-039: what a freeze event does. Events:
--   "pick"           a valid pick whose spike was built (unfreeze, no drop)
--   "timeout"        untilT passed; also a pick whose spike couldn't be built
--   "left"           the hitter's humanoid died, its character was removed, or the player left
--   "practice"       PracticeService's mode changed during the freeze
--   "other_respawn" / "other_join"   another player's new character / a new player during the freeze (stays frozen,
--                                    the new root is anchored with zero velocity)
-- `sameBall`: the live trajectory is still the one frozen (a new ball launched during the freeze isn't dropped).
-- drop = the live ball drops from the held contact (BallSim.dropAt); spikeLost = BallService:SetSpikeLost(hitter).
export type FreezeExit = { unfreeze: boolean, anchorNew: boolean, drop: boolean, spikeLost: boolean }

local STAY: FreezeExit = table.freeze({ unfreeze = false, anchorNew = true, drop = false, spikeLost = false })

function TechniqueMath.freezeExit(event: string, sameBall: boolean): FreezeExit
	if event == "other_respawn" or event == "other_join" then
		return STAY
	end
	local lost = event ~= "pick" and sameBall
	return { unfreeze = true, anchorNew = false, drop = lost, spikeLost = lost }
end

-- R-129: the Stillpoint hitter's reset (forget the spike charge / buffers: the spike is used up by the freeze). The
-- client's input is live again as soon as GameClock.isFrozen() turns false, which on a timeout is at untilT (the
-- mirror judges `t < untilT` per use), a one-way latency plus a server frame before the freeze attribute arrives and
-- GameClock.Changed(false) fires. So the reset is due at the first of: real time reached untilT, or the freeze was seen
-- running and is not running now. `sawFrozen` keeps a Net.Freeze that arrives before the attribute (not frozen yet,
-- before untilT) from resetting at the freeze's start.
export type HitterReset = {
	wasHitter: boolean, -- we started the running freeze (Net.Freeze hitterId)
	untilT: number?, -- that freeze's untilT (real server time)
	sawFrozen: boolean, -- GameClock.isFrozen() was seen true since
}

function TechniqueMath.hitterIdle(): HitterReset
	return { wasHitter = false, untilT = nil, sawFrozen = false }
end

function TechniqueMath.hitterResetDue(h: HitterReset, frozen: boolean, realNow: number): boolean
	if not h.wasHitter then
		return false
	end
	if h.untilT ~= nil and realNow >= h.untilT then
		return true
	end
	return h.sawFrozen and not frozen
end

return TechniqueMath
