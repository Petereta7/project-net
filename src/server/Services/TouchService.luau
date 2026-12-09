--!strict
-- TouchService (T-015, ARCHITECTURE 3.4): validates client touch requests and turns valid ones into trajectories.
--
-- History: every Heartbeat each player's HumanoidRootPart CFrame (and the grounded / airborne flags, see Sample) is appended
-- to a per-player buffer; samples older than Config.Net.HistorySeconds are dropped. Lookups interpolate between the
-- two samples around the requested time (lag compensation). R-064: the server's copy of a human's root trails the
-- client by ~0.23 s (Roblox's physics interpolation, Q-020), so a human's rewound root (sampleAt) is the client's own
-- report stamped at its clientTime (RootReportService / HistoryStamp) when one is fresh; the server's root stays as
-- the fallback and as the trust anchor every claim and report is checked against (recentPositions).
--
-- Net.TouchRequest { kind, aim, charge, clientTime } (Types.TouchRequestPayload), every field untrusted:
--   * malformed payloads (not a table, wrong types, NaN / inf, zero aim) are dropped silently;
--   * charge is clamped to 0..1, aim normalised, t = TouchMath.rewindTime(clientTime, now)
--     (clamp(clientTime, now - Config.Net.MaxRewind, now));
--   * optional setBack must be a boolean if present (T-018);
--   * kinds "Receive", "Set", "Spike", "Feint", "Block" and "Dive" are handled so far (others -> "unsupported_kind").
-- Receive checks, in order (failures -> Net.TouchRejected { kind, clientTime, reason } to that client):
--   own_touch      R-086 (every kind but Block / Serve, before the kind checks): the live ball is this player's own
--                  touch from less than Net.OwnRetouchGuard ago (TouchMath.ownRetouch): a double press, refused, no fault.
--   no_ball        no ball in play (none, or its landing is final / it faulted, or t is at/after its landing).
--                  R-003: BallService keeps the ball live for Config.Net.LandingGrace after the planned landing, so
--                  a request with t < landTime that arrives a few ms late is still judged against it.
--   stale          the current trajectory started at or after t (another touch / bounce happened since; this is
--                  also what makes the first valid request win within one trajectory). R-044: when t was earlier
--                  than the winning touch's t0, "[NET] Contested: ..." is logged with both times.
--   no_character   no character / root part / history
--   not_grounded   the character was in the air at t: the server's sample AND the player's own reported flag at t
--                  (T-268 T5, receiveGrounded; bots: the sample only)
--   not_in_stance  the client has not reported bump stance (Net.ActionState.bumpStance)
--   out_of_range   T-021/R-006: the ball path over [t - Net.HitSweepTime, t + Net.HitSweepTime] (TouchMath.
--                  serverSweepSegment; not before the trajectory's t0) misses
--                  the receive box of the rewound root CFrame (TouchMath.receiveSweepHit: box x Zone hitbox mult, half-
--                  extents + ball radius + Config.Net.HitTolerance). T-133: for a player (never a bot) a miss at t
--                  is retried back through [t - Receive.LateGrace, t) (TouchMath.lateContactTime, the body at t); a
--                  touch there receives with the contact at that time (log "[NET] Receive late grace ...").
-- On success: power = SpendForTouch(ReceiveCost) x Zone power (A-009), AddTouch, yaw = rewound facing, pitch from
-- aim, error drawn in +-TouchMath.receiveMaxErrorDegrees(charge) (T-193: a human's from its rally seed,
-- PlayerStateService:DrawReceiveError = the client's prediction; a bot's from the server RNG), distance x receiveChargeFactor(charge) (T-033, the
-- client's charge clamped 0..1), new trajectory from the *rewound contact* (R-003:
-- p0 = old trajectory at t, t0 = t; clients evaluate it at the current time, so there is no backwards jump),
-- BallService:SetTrajectory(traj, "Receive", userId), and a "[NET] Receive by <name> charge ..." log line.
--
-- Set (T-018, GDD 3.5), in every body state (standing, running, airborne, diving: T-096 part 1b "total freedom"), no
-- stance, no setter-only rule: the same no_ball / stale / no_character checks, then
--   out_of_range   R-007: the ball centre's path over TouchMath.serverSweepSegment(traj, t) misses the set
--                  box of the rewound root CFrame (TouchMath.setSweepHit: waist-up box x Zone hitbox mult, half-
--                  extents + Config.Net.HitTolerance)
--   A diving set (DiveMath.divingSet: t inside the hit window of an unused dive) may use the dive's lunge-path root
--   (A-025, as the Dive kind does) and marks the dive touched, so the dive's automatic pop can't follow it.
-- On success: power = SpendForTouch(SetCost) x Zone power, AddTouch, TouchMath.buildSet (no random error; T-096 part
-- 1b: with setCharge, camera look x lerp(Set.MinSpeed, Set.MaxSpeed, charge) x power; none = the legacy set), log
-- "[NET] Set by <name> ...", BallService:SetTrajectory(traj, "Set", userId).
--
-- Spike / Feint (T-019, GDD 3.6), in the air only: the same no_ball / stale / no_character checks, then
--   root_mismatch  the request's `root` (the hitter's own root CFrame; the server's copy of a client-owned character
--                  trails it by ~0.23 s mid-jump) is farther than Config.Net.RootTrustDistance from every history
--                  sample since t - MaxRewind (TouchMath.rootPlausible). A plausible `root` replaces the rewound sample.
--   not_airborne   on the ground at t: the history airborne flag (the state or the FloorMaterial says air, see Sample)
--                  is false and the reported root is not AirborneHeightMargin above standing height over the collidable
--                  surface below it (R-010: downward ray, characters excluded, TouchMath.airborneByHeight)
--   out_of_range   the ball centre's path over TouchMath.serverSweepSegment(traj, t) misses the spike sphere around
--                  the raised hand of that root (TouchMath.spikeSweepHit: radius x Zone hitbox mult + Config.Net.HitTolerance)
-- On success: power = SpendForTouch(SpikeCost) x Zone power (a feint costs the same), AddTouch, TouchMath.buildSpike
-- (aim x lerp(MinSpeed, MaxSpeed, charge) x power) or TouchMath.buildFeint (placement, no power), log
-- "[NET] Spike|Feint by <name> ...", BallService:SetTrajectory(traj, kind, userId).
--
-- T-023 Feint: TouchMath.buildFeint gets the block box tops of every active opposing blocker (blockerTops: other actors
-- whose block was held at t (R-141: the stamped flag at t, not IsBlocking at arrival) and whose rewound sample at t is
-- airborne, in net range and on the other side of the net from the hitter), so the feint clears their hands by
-- Feint.BlockerClearance.
--
-- T-089 (A-049) server-resolved block: an accepted Spike / Feint (not a jump serve) starts a path whose first
-- now - t seconds are already in the past, before any blocker could see it. BlockResolve walks that part [t, now]
-- (clamped to the path's first net / tape / antenna event) against every opposing actor's history (root, blockHeld,
-- airborne, Zone hitbox); on a hit the blocker's Block is applied at the entry time (BlockCost stamina, AddTouch, wipe
-- band) and only it is broadcast (BallService:SetResolvedBlock: the spike still fires Changed for Rules / the
-- recorder, the payload carries serverResolved = true). Log "[NET] Block by <blocker> (server-resolved) on <kind> by
-- <hitter> ...". A Stillpoint pick resolves over [freeze instant, game time now] (the frozen interval doesn't count).
-- R-073 (A-058) continuous resolve: a path not blocked at acceptance stays watched (`watched`). After every Heartbeat's
-- samples, BlockResolve.advance walks each opposing blocker up to how far its history is final (coverageOf: a bot
-- = the newest sample; a human = the newest fresh RootReport, held back while a stamped active block in it is
-- unconfirmed, never older than now - MaxRewind), until the path's net / tape / antenna event, landing, net-range
-- exit or contact + MaxRewind, or the next trajectory. A definitive entry is applied at its entry time and broadcast
-- as a late server-resolved Block (BallService:SetLateResolvedBlock, log "... (server-resolved, late) ..."); a
-- client request for the same entry is already_blocked as below. A human's airborne / blockHeld for the resolve are
-- stamped on the root's clock (RootReport flags, HistoryStamp.stampFlag: a true needs the server's own flag within
-- +-MaxRewind). Hitters of both kinds (bot or human) and blockers of both kinds go through the same path.
-- Entries the server never covered (past the cap, or past a human's reports: R-073 fix 4, A-064) stay
-- client-requested; they are never resolved on the stale server root.
--
-- Block (T-023, GDD 3.7), in the air only, sent automatically by the client when the ball enters its active block box:
-- the same no_ball / stale / no_character checks, then
--   already_blocked  the live trajectory is this player's own Block (or wipe): the same hands can't block it again;
--                    or (T-089) a server-resolved Block and this player is on the resolving blocker's side (one log
--                    line per blocker per ball); or (R-080) the request failed no_ball / stale but this player's
--                    server-resolved Block was applied this rally (BlockResolve.lateBlockReason; `credits`, cleared at
--                    the next serve / launch; one log line per blocker per rally)
--   root_mismatch    as for the others (A-020)
--   not_airborne     as for Spike
--   too_far_from_net the (reported) root is farther than Block.MaxNetDistance from the net plane
--   not_blocking     the client has not reported the block held (Net.ActionState.blocking)
--   wrong_direction  the ball at t is not moving into the blocker's own court (TouchMath.blockIncoming)
--   out_of_range     the ball path over TouchMath.serverSweepSegment(traj, t) misses the block box (TouchMath.
--                    blockSweepHit: x Zone hitbox mult, half-extents + ball radius + Config.Net.HitTolerance)
--                    T-109: the box rolled by the request's `lean` (-1 / 0 / 1, held since `leanAt`) if that side was
--                    held at t (TouchMath.blockLeanAtContact), else upright; a malformed lean drops the request
--                    (TouchMath.parseBlockLean). The deflection ignores the lean.
-- R-087: the lean side is in the history too (Sample.lean): a bot's from its body (bot.blockLean, set by BotService;
-- nil = upright), a human's from its stamped RootReport at t (RootReportService:LeanAt, HistoryStamp.leanAt; no report
-- = upright). Server-resolved blocks (BlockResolve, Blocker.leanAt) and the feint clearance (blockerTops ->
-- TouchMath.blockTopY) use the side at the rewound time. Like the request's lean, it only shapes the box.
-- On success: power = SpendForTouch(BlockCost) x Zone power, AddTouch (Zone points; it is not a team touch once Rules
-- exist), TouchMath.buildBlock with the live trajectory's kind (an incoming Spike in the top Spike.WipeBandHeight is a
-- wipe), log "[NET] Block by <name> ..." or "[NET] Wipe off <name> ...", BallService:SetTrajectory(traj, "Block", userId).
--
-- Dive (T-024, GDD 3.8), sent automatically by the client when the ball enters its active dive box: the same no_ball /
-- stale / no_character checks, then
--   not_diving    t is outside the hit window of the player's last accepted dive (DiveMath.inHitWindow: [diveAt,
--                 diveAt + Dive.Duration + Dive.HitWindowAfter (+ Dive.PlayerExtraWindow for a player, T-133; bots 0)];
--                 PlayerStateService:GetDive, the dive start was paid
--                 and validated there)
--   dive_used     this dive already received the ball
--   root_mismatch as for the others (A-020), except that (A-025) a claimed root that fails the history check is still
--                 accepted if it is within RootTrustDistance of the predicted lunge position
--                 DiveMath.predictedRoot(server root at diveAt, stored dive direction, t - diveAt): the lunge starts at
--                 2 x Dive.Distance / Dive.Duration (120 studs/s at T-129's 21), so the server's trailing copy can be
--                 12-24 studs behind the client's root (Q-003 measured 8-16 at the old 14). Logged
--                 "[NET] root offset X.XX (Dive lunge path by <name>)".
--   out_of_range  the ball path over TouchMath.serverSweepSegment(traj, t) misses the dive box (TouchMath.diveSweepHit:
--                 x Zone hitbox mult, half-extents + ball radius + Config.Net.HitTolerance)
-- On success: no stamina (paid at the dive start), MarkDiveTouched, AddTouch, TouchMath.buildDive toward the diver's
-- own mid-court (side of the root), log "[NET] Dive by <name> ...", BallService:SetTrajectory(traj, "Dive", userId).
--
-- Serve (T-048, GDD 3.10), the floater hit on the server's own toss. Before every kind: TouchMath.tossTouchReason on
-- the live ball (BallService:GetLiveTouch) -> "toss" (a Toss is only hittable by its toucher with a Serve; the
-- foot-fault drop has no toucher) or "not_toss" (a Serve on anything but a Toss). Then the same no_ball / stale /
-- no_character / root_mismatch checks, and
--   out_of_range   the ball path over TouchMath.serverSweepSegment(traj, t) misses the serve sphere of the root
--                  (TouchMath.serveTouch: Serve.HitRadius x Zone hitbox mult + Config.Net.HitTolerance), or the
--                  ball is not falling at t (A-044 serveHittable: no rising graze)
--   airborne       the rewound sample is not grounded (the jump serve is a Spike / Feint, below)
--   foot_fault     the reported root or the rewound sample is not behind the server's own baseline
--                  (Court.behindBaseline; side = the side the toss started on). ServeService:Fault logs
--                  "[NET] Serve fault: foot_fault (x = ...)" and drops the toss.
-- On success: no stamina (GDD has no serve cost), power = Zone power, AddTouch, TouchMath.buildServe, log
-- "[NET] Serve by <name> ...", ServeService:OnServeHit, BallService:SetTrajectory(traj, "Serve", userId, clientTime,
-- serve = true).
--
-- Jump serve (T-049, GDD 3.10): a Spike / Feint on the player's own JumpToss (tossTouchReason) runs the normal spike
-- checks (Spike rules, stamina, buildSpike / buildFeint unchanged), then
--   foot_fault     the take-off X is not behind the server's own baseline (TouchMath.jumpServeFootFault; side = the
--                  side the toss started on). R-245: take-off X = TouchMath.takeoffX of the player's own report stream
--                  (RootReportService:GroundedXAt at t) and the rewound sample's groundedX (the history's root X where it
--                  rose past the standing height, TouchMath.carryTakeoffX), the report only within Serve.TakeoffTrust. ServeService:Fault logs it and drops the toss.
-- On success it is logged "[NET] Spike (jump serve) by ...", ServeService:OnServeHit, and broadcast with serve = true.
--
-- A-020: every kind above (Receive, Set, Spike / Feint, Block, Dive) judges against the request's `root` when present (resolveRoot:
-- root_mismatch if it is farther than RootTrustDistance from every history sample since t - MaxRewind; otherwise it
-- replaces the rewound sample for the hitbox and facing) and logs "[NET] root offset X.XX (<kind> by <name>)" per
-- accepted touch: the distance from the reported root to the nearest history sample. Without `root` the rewound
-- sample is used.
--
-- T-067 Stillpoint: all times are game time (GameClock: real time minus frozen intervals). Before every kind:
--   frozen      the world is frozen now, or clientTime is a frozen clock's reading (inside a freeze)
--   spike_lost  (Spike / Feint) the live ball is this player's timed-out Stillpoint drop (BallService:GetSpikeLost)
-- No history samples are recorded while frozen. TouchService:CheckSpikeContact runs the spike checks for the
-- Stillpoint activation without hitting. T-068: TouchService:StillpointSpike sends the pick (full-power Spike to a point,
-- TouchMath.buildSpikeTo), StillpointPower = 1 x Zone power.
--
-- Debug bridge (Studio only): ServerStorage.NetDebug.TouchDebugRequest (BindableFunction (userId, payload) -> string)
-- runs the same handler for that player and returns "ok", "ignored" (malformed) or the rejection reason.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local BallSim = require(ReplicatedStorage.Shared.BallSim)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local BlockResolve = require(ReplicatedStorage.Shared.BlockResolve)
local HistoryStamp = require(ReplicatedStorage.Shared.HistoryStamp)
local Config = require(ReplicatedStorage.Shared.Config)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Court = require(ReplicatedStorage.Shared.Court)
local DiveMath = require(ReplicatedStorage.Shared.DiveMath)
local Net = require(ReplicatedStorage.Shared.Net)
local TechniqueMath = require(ReplicatedStorage.Shared.TechniqueMath)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local ReplayStore = require(ReplicatedStorage.Shared.ReplayStore)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local BallService = require(script.Parent.BallService)
local PlayerStateService = require(script.Parent.PlayerStateService)
local RecorderService = require(script.Parent.RecorderService)
local RoleService = require(script.Parent.RoleService)
local RootReportService = require(script.Parent.RootReportService)
local ServeService = require(script.Parent.ServeService)
local Actors = require(script.Parent.Parent.Actor)

type Actor = Actors.Actor

-- T-019: the server's Humanoid state and FloorMaterial of a client-owned character lag the client and often disagree
-- (measured mid-jump: state Running with FloorMaterial Air, or Freefall with Plastic). Each flag is permissive for the
-- move that needs it: `grounded` (receive) if either says ground, `airborne` (spike) if either says air.
type Sample = {
	time: number,
	cframe: CFrame,
	grounded: boolean,
	airborne: boolean,
	groundedX: number?, -- T-049: root X of the last grounded sample up to this one (R-245: humans by root height, TouchMath.carryTakeoffX; bots TouchMath.carryGroundedX)
	blockHeld: boolean, -- T-089: block intent at sample time (Net.ActionState.blocking; bots: their block jump too)
	lean: number, -- R-087: the block lean side -1 / 0 / 1 at sample time (bots: bot.blockLean; humans: sampleAt's report)
}

type Request = {
	kind: Types.TouchKind,
	aim: Vector3,
	charge: number,
	clientTime: number,
	setBack: boolean,
	setCharge: number?, -- T-096 part 1: Set only, clamped 0..1; nil = legacy set
	lean: number, -- T-109: Block only, the lean, a fraction of Block.LeanAngle within +-TouchMath.leanBound (0 upright; TouchMath.parseBlockLean, R-235); other kinds 0
	leanAt: number?, -- T-109: Block only, game time the held side began
	root: CFrame?,
}

local KNOWN_KINDS: { [string]: boolean } = {
	Serve = true,
	Receive = true,
	Set = true,
	Spike = true,
	Feint = true,
	Block = true,
	Dive = true,
}

local TouchService = {}

local history: { [Actor]: { Sample } } = {}
local rejectedRemote: RemoteEvent
local rng = Random.new()

local function now(): number
	return GameClock.now()
end

-- T-268 K5: is this player off the running match's roster (joined after the rally started)? BotService sets it
-- (TouchMath.offRoster over state.matchOn and TeamOfPlayer); default false (no match, nobody has a roster).
local offRoster: (Player) -> boolean = function(_player: Player): boolean
	return false
end

-- T-268 K5: the same fact for any toucher (a bot is never off the roster). The blocker lists (blockerTops,
-- historyBlockers) skip such a player too, so his held block can't count through the server-resolved path either.
local function offRosterActor(actor: Actor): boolean
	local asPlayer = Actors.asPlayer(actor)
	return asPlayer ~= nil and offRoster(asPlayer)
end

-- R-121: the shared pre-checks (TouchMath.preReason): replay menu open, frozen now or a request time read inside a
-- freeze. nil = go on.
local function preReason(player: Actor, clientTime: number): string?
	local asPlayer = Actors.asPlayer(player)
	return TouchMath.preReason({
		offRoster = offRosterActor(player), -- T-268 K5
		inReplay = asPlayer ~= nil and asPlayer:GetAttribute(ReplayStore.ATTRIBUTE) == true,
		frozen = GameClock.isFrozen(),
		insideFreeze = GameClock.insideFreeze(clientTime),
	})
end

local function finite(x: number): boolean
	return x == x and math.abs(x) ~= math.huge
end

-- Type-check an untrusted payload. Returns nil if it is malformed (caller drops it silently).
local function parse(payload: unknown): Request?
	if type(payload) ~= "table" then
		return nil
	end
	local p = payload :: { [any]: unknown }
	local kind, aim, charge, clientTime = p.kind, p.aim, p.charge, p.clientTime
	if type(kind) ~= "string" or not KNOWN_KINDS[kind] then
		return nil
	end
	if typeof(aim) ~= "Vector3" or type(charge) ~= "number" or type(clientTime) ~= "number" then
		return nil
	end
	local a = aim :: Vector3
	if not (finite(a.X) and finite(a.Y) and finite(a.Z)) or a.Magnitude < 1e-6 then
		return nil
	end
	if not finite(charge) or not finite(clientTime) then
		return nil
	end
	local setBack = p.setBack
	if setBack ~= nil and type(setBack) ~= "boolean" then
		return nil
	end
	-- T-096 part 1: like the spike's charge: a finite number, clamped 0..1; anything else drops the request
	local setChargeOk, setCharge = TouchMath.parseSetCharge(p.setCharge)
	if not setChargeOk then
		return nil
	end
	-- T-109: Block only: lean exactly -1 / 0 / 1 with a finite leanAt when non-zero; anything else drops the request.
	-- Other kinds ignore the fields (a lean only exists in a block).
	local leanOk, lean, leanAt = TouchMath.parseBlockLean(p.lean, p.leanAt)
	if kind == "Block" and not leanOk then
		return nil
	end
	local root = p.root
	if root ~= nil then
		if typeof(root) ~= "CFrame" then
			return nil
		end
		local c = root :: CFrame
		local pos, look = c.Position, c.LookVector
		if not (finite(pos.X) and finite(pos.Y) and finite(pos.Z) and finite(look.X) and finite(look.Z)) then
			return nil
		end
	end
	return {
		kind = kind :: Types.TouchKind,
		aim = a.Unit,
		charge = math.clamp(charge, 0, 1),
		clientTime = clientTime,
		setBack = setBack == true,
		setCharge = if kind == "Set" then setCharge else nil,
		lean = if kind == "Block" then lean else 0,
		leanAt = if kind == "Block" then leanAt else nil,
		root = root :: CFrame?,
	}
end

-- Root CFrame + grounded flag at time t, interpolated from the server's history buffer.
local function serverSampleAt(player: Actor, t: number): Sample?
	local buffer = history[player]
	if not buffer or #buffer == 0 then
		return nil
	end
	local newest = buffer[#buffer]
	if t >= newest.time then
		return newest
	end
	for i = #buffer - 1, 1, -1 do
		local a = buffer[i]
		if a.time <= t then
			local b = buffer[i + 1]
			local alpha = (t - a.time) / (b.time - a.time)
			local nearest = if alpha < 0.5 then a else b
			return {
				time = t,
				cframe = a.cframe:Lerp(b.cframe, alpha),
				grounded = nearest.grounded,
				airborne = a.airborne or b.airborne,
				groundedX = a.groundedX, -- the last grounded X at or before t
				blockHeld = a.blockHeld or b.blockHeld, -- permissive, like airborne
				lean = a.lean, -- the side held since the sample at or before t (it changes at a sample)
			}
		end
	end
	return buffer[1]
end

-- R-064: the sample every check reads. A human's root is the client's own report at t (RootReportService, stamped
-- with the client time it describes) when one is fresh; the flags stay the server's (~15 ms behind). Otherwise, and
-- for bots, the server's sample. R-087: a human's lean side is the report's at t (the server has no other source);
-- upright without one.
local function sampleAt(player: Actor, t: number): Sample?
	local sample = serverSampleAt(player, t)
	if not sample then
		return nil
	end
	local reported = RootReportService:RootAt(player, t)
	if not reported then
		return sample
	end
	return {
		time = sample.time,
		cframe = reported,
		grounded = sample.grounded,
		airborne = sample.airborne,
		groundedX = sample.groundedX,
		blockHeld = sample.blockHeld,
		lean = RootReportService:LeanAt(player, t) or 0,
	}
end

-- R-073 (A-058): the spike / feint path the continuous block resolve is watching (one at a time: the live one), set by
-- resolveBlock, stepped by stepWatched (defined with it, below) at the end of every record().
type Watched = {
	pending: BlockResolve.Pending,
	hitter: Actor,
	hitterSide: number,
	t0: number, -- the contact (or a Stillpoint pick's freeze instant)
}
local watched: Watched? = nil
-- R-080: the blockers whose server-resolved Block was applied this rally (BlockResolve.Credits), and who already got
-- the one late already_blocked log line; both cleared when a new rally starts (BlockResolve.creditsReset).
local credits: BlockResolve.Credits = {}
local creditsLogged: { [number]: boolean } = {}
local lateBlocks = 0 -- R-073: blocks found after the acceptance (debug bridge "stats")
-- R-142: 1v1 court (own re-touch allowed); BotService sets it through SetOneVsOne.
local oneVsOne: () -> boolean = function()
	return false
end
local stepWatched: () -> ()

local function record()
	if GameClock.isFrozen() then
		return -- T-067: game time stands still; no samples (equal timestamps would break the interpolation)
	end
	local t = now()
	local cutoff = t - Config.Net.HistorySeconds
	for player, buffer in history do
		local character = Actors.character(player)
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and root:IsA("BasePart") and humanoid then
			local bot = Actors.asBot(player)
			-- T-082: a bot's body is kinematic (anchored root), so its flags come from BotService's body model.
			local stateGrounded = if bot
				then not bot.airborne
				else PlayerStateService:IsGroundedState(humanoid:GetState())
			local floorGrounded = if bot
				then not bot.airborne
				else humanoid.FloorMaterial ~= Enum.Material.Air
			local airborne = not stateGrounded or not floorGrounded
			local previous = buffer[#buffer]
			table.insert(buffer, {
				time = t,
				cframe = root.CFrame,
				grounded = stateGrounded or floorGrounded,
				airborne = airborne,
				-- R-245: humans by root HEIGHT (carryTakeoffX), never the Humanoid state (it replicates ~0.2 s ahead
				-- of the interpolated root); bots keep their kinematic flag (hash unchanged).
				groundedX = if bot
					then TouchMath.carryGroundedX(
						if previous then previous.groundedX else nil,
						root.Position.X,
						airborne
					)
					else TouchMath.carryTakeoffX(
						if previous then previous.groundedX else nil,
						if previous then previous.cframe.Position else nil,
						root.Position,
						TouchMath.standingRootY(humanoid.HipHeight, root.Size.Y / 2)
					),
				blockHeld = (bot ~= nil and bot.blockHeld == true) or PlayerStateService:IsBlocking(player),
				lean = TouchMath.historyLean(if bot then bot.blockLean else nil),
			})
		end
		while #buffer > 0 and buffer[1].time < cutoff do
			table.remove(buffer, 1)
		end
	end
	stepWatched()
end

local function reject(player: Actor, request: Request, reason: string): string
	local payload: Types.TouchRejectedPayload = {
		kind = request.kind,
		clientTime = request.clientTime,
		reason = reason,
	}
	Actors.fireClient(player, rejectedRemote, payload)
	if RecorderService:IsRecording() then
		local userId = Actors.userId(player)
		RecorderService:Emit("touch", {
			who = userId,
			team = RecorderService:TeamOf(userId),
			kind = request.kind,
			clientTime = request.clientTime,
			accepted = false,
			reason = reason,
		})
	end
	return reason
end

-- Checks shared by every touch kind: a live ball that can be hit at t, and the rewound character sample.
-- Returns (live trajectory, sample) or (nil, nil, rejection reason).
local function liveBallAndSample(player: Actor, t: number): (Trajectory.Trajectory?, Sample?, string?)
	local traj, landTime, issuedAt = BallService:GetLiveTrajectory()
	if not traj or not landTime or not issuedAt then
		return nil, nil, "no_ball"
	end
	-- T-268 T6: the toucher's own requested path counts as issued at its t0 for him (he drew it from there)
	local _, liveToucher = BallService:GetLiveTouch()
	local issued = TouchMath.issuedFor(
		issuedAt,
		traj.t0,
		liveToucher,
		Actors.userId(player),
		BallService:IsLiveOwnRequest()
	)
	local windowReason = TouchMath.touchWindowReason(t, traj.t0, landTime, issued)
	if windowReason then
		if windowReason == "stale" and t < traj.t0 then
			-- R-044: a contested touch: this request touched earlier than the one that won (it arrived later).
			local winnerKind, winner = BallService:GetLiveTouch()
			print(
				string.format(
					"[NET] Contested: %s (t %.3f) lost to %s %s (t %.3f) by arrival",
					Actors.name(player),
					t,
					tostring(winnerKind),
					tostring(winner),
					traj.t0
				)
			)
		end
		return nil, nil, windowReason
	end
	local sample = sampleAt(player, t)
	if not sample then
		return nil, nil, "no_character"
	end
	return traj, sample, nil
end

-- T-019: root positions in the history from `fromTime` on (the server's recent view of the character).
local function recentPositions(player: Actor, fromTime: number): { Vector3 }
	local out = {}
	local samples: { Sample } = history[player] or {}
	for _, s in samples do
		if s.time >= fromTime then
			table.insert(out, s.cframe.Position)
		end
	end
	return out
end

-- R-010: is a reported root airborne by height? Casts down from the root against collidable parts only (characters
-- excluded), so standing on any surface - not just the Y = 0 floor - counts as standing. Nil if the character is gone.
local function airborneByHeight(player: Actor, rootPos: Vector3): boolean?
	local character = Actors.character(player)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		return nil
	end
	local half = root.Size.Y / 2
	local exclude = Actors.characters()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	params.RespectCanCollide = true
	local length = TouchMath.airborneRayLength(humanoid.HipHeight, half)
	local hit = Workspace:Raycast(rootPos, Vector3.new(0, -length, 0), params)
	return TouchMath.airborneByHeight(rootPos.Y, hit and hit.Position.Y, humanoid.HipHeight, half)
end

-- A-020: the root CFrame a touch is judged against. The server's copy of a client-owned character trails the client
-- (~0.23 s mid-jump, 1-2 studs for a walking setter), so every touch kind sends its own root; a claim within
-- Config.Net.RootTrustDistance of some history sample since t - MaxRewind replaces the rewound sample. Without a claim
-- the rewound sample is used. Returns (root CFrame, offset to the nearest history sample or nil, airborne at t) or
-- (nil, nil, false, "root_mismatch").
local function resolveRoot(
	player: Actor,
	request: Request,
	t: number,
	sample: Sample
): (CFrame?, number?, boolean, string?)
	local claimed = request.root
	if not claimed then
		return sample.cframe, nil, sample.airborne, nil
	end
	local recent = recentPositions(player, t - Config.Net.MaxRewind)
	local offset = TouchMath.nearestDistance(claimed.Position, recent)
	if offset > Config.Net.RootTrustDistance then
		return nil, nil, false, "root_mismatch"
	end
	local airborne = sample.airborne or airborneByHeight(player, claimed.Position) == true
	return claimed, offset, airborne, nil
end

-- R-046: the history root positions at the two ends of the server sweep (TouchMath.serverSweepTimes) and at t itself;
-- nil without history.
local function rootsOverSweep(
	player: Actor,
	traj: Trajectory.Trajectory,
	t: number
): (Vector3?, Vector3?, Vector3?)
	local tFrom, tTo = TouchMath.serverSweepTimes(traj, t)
	local a, b, at = sampleAt(player, tFrom), sampleAt(player, tTo), sampleAt(player, t)
	if not a or not b or not at then
		return nil, nil, nil
	end
	return a.cframe.Position, b.cframe.Position, at.cframe.Position
end

-- R-046: the server's swept ball segment at rewound time t with the history root's motion over the sweep taken out
-- (TouchMath.serverBodySweep), for the hit test on the trusted claimed root (or the rewound sample), so the server tests
-- the same relative path the client did; HitTolerance then only covers lag, not the body's motion. The motion is
-- measured against the history root at t, never the claimed root: the history trails a jumping client's root.
local function bodySweep(player: Actor, traj: Trajectory.Trajectory, t: number): (Vector3, Vector3)
	return TouchMath.serverBodySweep(traj, t, rootsOverSweep(player, traj, t))
end

-- T-133: the history roots for the late scan's sweep at an earlier time `tau` (a late receive), seen from the body as
-- it was at the request's `t`: the roots at serverSweepTimes(traj, tau) and the root at t. R-169: the segment itself is
-- TouchMath.lateReceiveHits (shared with the client's prediction point): each end shifted by the history root's motion
-- from that end to t, so the box of the root resolved at t tests where the ball was relative to the body at tau.
-- nil = no history (the world segment).
-- R-202: the time of a player's oldest history sample (nil: no history). The late receive scan never goes where its
-- sweep would read a root older than this (serverSampleAt would clamp to it, not interpolate).
local function historyOldest(player: Actor): number?
	local buffer = history[player]
	return if buffer and #buffer > 0 then buffer[1].time else nil
end

local function rootsBack(
	player: Actor,
	traj: Trajectory.Trajectory,
	tau: number,
	t: number
): (Vector3?, Vector3?, Vector3?)
	local tFrom, tTo = TouchMath.serverSweepTimes(traj, tau)
	local a, b, at = sampleAt(player, tFrom), sampleAt(player, tTo), sampleAt(player, t)
	if not a or not b or not at then
		return nil, nil, nil
	end
	return a.cframe.Position, b.cframe.Position, at.cframe.Position
end

-- T-165 part 1: the timing grade of a player's accepted press on the sweep it was accepted on (bots: none, nobody
-- reads it). Feedback only: computed after the hit test passed, it never changes the touch.
local function gradeOf(
	player: Actor,
	kind: TouchMath.GradeKind,
	traj: Trajectory.Trajectory,
	t: number,
	root: CFrame,
	hitboxMult: number,
	ballBefore: Vector3,
	ballAfter: Vector3
): TouchMath.TimingGrade?
	if Actors.isBot(player) then
		return nil
	end
	local mid = TouchMath.sweepMid(traj, t)
	return TouchMath.gradeTouch(kind, root, hitboxMult, ballBefore, ballAfter, mid, Config.Net.HitTolerance)
end

-- A-020: one log line per accepted touch with a reported root.
local function logRootOffset(player: Actor, kind: string, offset: number?)
	if offset then
		print(string.format("[NET] root offset %.2f (%s by %s)", offset, kind, Actors.name(player)))
	end
end

-- T-268 T5: is `player` on the ground for a receive at t? The server's history sample as today, else the player's
-- own reported airborne flag at t (RootReportService:FlagsAt, stamped on the client's clock with its root). Bots: their
-- exact sample only (no reports; hash unchanged). TouchMath.receiveGroundedAt -> (grounded, "server" | "press" | nil).
local function receiveGrounded(player: Actor, t: number, sample: Sample): (boolean, string?)
	local pressAirborne: boolean? = nil
	if not sample.grounded and not Actors.isBot(player) then
		pressAirborne = RootReportService:FlagsAt(player, t)
	end
	return TouchMath.receiveGroundedAt(pressAirborne, sample.grounded)
end

local function receive(player: Actor, request: Request, t: number): string
	local traj, sample, reason = liveBallAndSample(player, t)
	if not traj or not sample then
		return reject(player, request, reason or "no_ball")
	end
	local grounded, groundedHow = receiveGrounded(player, t, sample)
	if not grounded then
		return reject(player, request, "not_grounded")
	end
	if groundedHow == "press" then
		print(
			string.format("[NET] Receive grounded=press (server sample airborne) by %s", Actors.name(player))
		)
	end
	if not PlayerStateService:IsInBumpStance(player) then
		return reject(player, request, "not_in_stance")
	end
	local rootCFrame, offset, _, rootReason = resolveRoot(player, request, t, sample)
	if not rootCFrame then
		return reject(player, request, rootReason or "root_mismatch")
	end
	local zone = PlayerStateService:GetZoneMultipliers(player, t)
	local hitboxMult = if zone then zone.hitbox else 1
	local look = rootCFrame.LookVector
	local ballBefore, ballAfter = bodySweep(player, traj, t)
	local contactT = t
	-- T-165: a late-grace receive (the release came after the ball left the box) is late by definition.
	local grade: TouchMath.TimingGrade? = nil
	if
		not TouchMath.receiveSweepHit(ballBefore, ballAfter, rootCFrame, hitboxMult, Config.Net.HitTolerance)
	then
		-- T-133: a player's release up to Receive.LateGrace after the ball left the box still receives (bots: 0, no
		-- scan). Contact = the latest grid time in [t - grace, t) whose sweep touches the box. R-202: the floor is
		-- TouchMath.lateReceiveFloor(traj, t, oldest history sample), the client's expression: the clamps on t stay,
		-- only the scan floor is t - MaxRewind (was now - MaxRewind, which shrank the grace by the one-way delay and
		-- emptied it past 0.17 s); no root older than the history is ever read (out_of_range instead).
		-- R-169 (A-125): the client predicts from the same TouchMath.lateReceiveContact on its drawn path.
		local late = TouchMath.lateReceiveContact(
			traj,
			t,
			TouchMath.lateReceiveFloor(traj, t, historyOldest(player)),
			TouchMath.receiveLateGrace(Actors.isBot(player)),
			rootCFrame,
			hitboxMult,
			function(tau: number): (Vector3?, Vector3?, Vector3?)
				return rootsBack(player, traj, tau, t)
			end
		)
		if not late then
			return reject(player, request, "out_of_range")
		end
		contactT = late
		grade = if Actors.isBot(player) then nil else "late"
		print(
			string.format(
				"[NET] Receive late grace: %s contact %.3f s before the release",
				Actors.name(player),
				t - late
			)
		)
	end

	local power = PlayerStateService:SpendForTouch(player, Config.Stamina.ReceiveCost, t)
		* (if zone then zone.power else 1)
	PlayerStateService:AddTouch(player)
	local maxError = TouchMath.receiveMaxErrorDegrees(request.charge)
	-- T-193: a human's error comes from the rally seed its client already holds (the prediction draws the same);
	-- bots keep the server RNG (no seed, no PlayerState to predict from).
	local errorDeg = if Actors.isBot(player)
		then (rng:NextNumber() * 2 - 1) * maxError
		else PlayerStateService:DrawReceiveError(player, maxError)
	local pitch = TouchMath.pitchDegrees(request.aim)
	-- R-003: contact = the ball at the rewound time t (t < landTime, so never below the floor). The new path starts
	-- there at t0 = t; clients evaluate it at the current time, as if the hit happened at t. T-017: the same shared
	-- builder predicts this on the hitting client (with error 0). T-133: a late receive starts at contactT instead.
	local tNow = now()
	local newTraj = TouchMath.buildReceive(traj, contactT, look, request.aim, request.charge, errorDeg, power)
	local contact = newTraj.p0
	local _, landPos = Trajectory.landing(newTraj, BallSim.floorContactY())
	print(
		string.format(
			"[NET] Receive by %s charge %.2f power %.2f pitch %.1f error %.1f rewind %.3f s contact (%.2f, %.2f, %.2f) -> lands (%.2f, %.2f, %.2f), %.2f studs",
			Actors.name(player),
			request.charge,
			power,
			pitch,
			errorDeg,
			tNow - t,
			contact.X,
			contact.Y,
			contact.Z,
			landPos.X,
			landPos.Y,
			landPos.Z,
			Vector3.new(landPos.X - contact.X, 0, landPos.Z - contact.Z).Magnitude
		)
	)
	logRootOffset(player, "Receive", offset)
	if contactT == t then
		grade = gradeOf(player, "Receive", traj, t, rootCFrame, hitboxMult, ballBefore, ballAfter)
	end
	BallService:SetTrajectory(
		newTraj,
		"Receive",
		Actors.userId(player),
		request.clientTime,
		nil,
		nil,
		nil,
		grade
	)
	return "ok"
end

-- A-025: a diver's claimed root trusted against the deterministic lunge path from the dive's start sample (the history
-- trails a lunging client). Returns (claimed root, offset) or nil. Used by the Dive kind and the diving set (T-096 1b).
local function lungeRoot(
	player: Actor,
	request: Request,
	t: number,
	diveAt: number,
	diveDir: Vector3?
): (CFrame?, number?)
	if not request.root or not diveDir then
		return nil, nil
	end
	local start = sampleAt(player, diveAt)
	if not start then
		return nil, nil
	end
	local claimed = request.root :: CFrame
	local lungeOffset = DiveMath.lungeRootOffset(claimed.Position, start.cframe.Position, diveDir, t - diveAt)
	if lungeOffset > Config.Net.RootTrustDistance then
		return nil, nil
	end
	return claimed, lungeOffset
end

local function set(player: Actor, request: Request, t: number): string
	local traj, sample, reason = liveBallAndSample(player, t)
	if not traj or not sample then
		return reject(player, request, reason or "no_ball")
	end
	-- T-096 part 1b (GDD 3.5 "total freedom"): a Set works in every body state, diving included.
	local diveAt, diveUsed, diveDir = PlayerStateService:GetDive(player)
	local diving = DiveMath.divingSet(t, diveAt, diveUsed)
	local rootCFrame, offset, airborne, rootReason = resolveRoot(player, request, t, sample)
	local offsetLabel = "Set"
	if not rootCFrame and diving and diveAt then
		local lunge, lungeOffset = lungeRoot(player, request, t, diveAt, diveDir)
		if lunge then
			rootCFrame, offset, offsetLabel = lunge, lungeOffset, "Set dive lunge path"
		end
	end
	if not rootCFrame then
		return reject(player, request, rootReason or "root_mismatch")
	end
	local zone = PlayerStateService:GetZoneMultipliers(player, t)
	local hitboxMult = if zone then zone.hitbox else 1
	local ballBefore, ballAfter = bodySweep(player, traj, t)
	if not TouchMath.setSweepHit(ballBefore, ballAfter, rootCFrame, hitboxMult, Config.Net.HitTolerance) then
		return reject(player, request, "out_of_range")
	end

	local power = PlayerStateService:SpendForTouch(player, Config.Stamina.SetCost, t)
		* (if zone then zone.power else 1)
	if diving then
		PlayerStateService:MarkDiveTouched(player) -- the diving set replaces the dive's automatic pop
	end
	PlayerStateService:AddTouch(player)
	local look = rootCFrame.LookVector
	local newTraj = TouchMath.buildSet(traj, t, look, request.aim, request.setBack, power, request.setCharge)
	local contact = newTraj.p0
	-- T-096 part 1b: the travel = back down to the contact height, or to the floor for a set aimed level / down.
	local travel = TouchMath.setFlightTime(newTraj, request.setCharge == nil)
		or (Trajectory.landing(newTraj, BallSim.floorContactY()) - t)
	local target = Trajectory.positionAt(newTraj, t + travel)
	local apex = Trajectory.positionAt(newTraj, math.max(Trajectory.apexTime(newTraj), t))
	print(
		string.format(
			"[NET] Set %s by %s power %.2f %s pitch %.1f %s rewind %.3f s contact (%.2f, %.2f, %.2f) -> target (%.2f, %.2f, %.2f), %.2f studs, apex y %.2f, travel %.3f s",
			if request.setBack then "back" else "forward",
			Actors.name(player),
			power,
			if request.setCharge then string.format("charge %.2f", request.setCharge) else "legacy",
			TouchMath.pitchDegrees(request.aim),
			if diving then "diving" elseif airborne then "air" else "ground",
			now() - t,
			contact.X,
			contact.Y,
			contact.Z,
			target.X,
			target.Y,
			target.Z,
			Vector3.new(target.X - contact.X, 0, target.Z - contact.Z).Magnitude,
			apex.Y,
			travel
		)
	)
	logRootOffset(player, offsetLabel, offset)
	BallService:SetTrajectory(
		newTraj,
		"Set",
		Actors.userId(player),
		request.clientTime,
		nil,
		nil,
		nil,
		gradeOf(player, "Set", traj, t, rootCFrame, hitboxMult, ballBefore, ballAfter)
	)
	return "ok"
end

-- R-073: was the server's own flag (`field`) of `player` true at any history sample within [lo, hi]?
local function serverFlagWithin(
	player: Actor,
	lo: number,
	hi: number,
	field: "blockHeld" | "airborne"
): boolean
	local samples: { Sample } = history[player] or {}
	for _, s in samples do
		if s.time > hi then
			break
		end
		if s.time >= lo and (if field == "blockHeld" then s.blockHeld else s.airborne) then
			return true
		end
	end
	return false
end

-- R-073: a human's block flag at t, stamped on the root's clock (HistoryStamp.stampFlag over RootReportService's
-- reported flag; tolerance = Net.MaxRewind until R-068's per-player delay). Bots: the server's own (exact) flag.
local function stampedFlag(
	player: Actor,
	t: number,
	field: "blockHeld" | "airborne",
	serverAt: boolean
): boolean
	if Actors.asBot(player) then
		return serverAt
	end
	local airborne, blockHeld = RootReportService:FlagsAt(player, t)
	local tol = Config.Net.MaxRewind
	return HistoryStamp.stampFlag(if field == "blockHeld" then blockHeld else airborne, serverAt, function()
		return serverFlagWithin(player, t - tol, t + tol, field)
	end)
end

-- T-023: block box tops (absolute Y) of every active opposing blocker at time t: other actors whose block was held at t
-- (R-141: stampedFlag at t, the same read as historyBlockers' heldAt, never the flag at the request's arrival), airborne
-- at t (R-145: stampedFlag too, as historyBlockers' airborneAt, not the server sample's lagging flag), within Block.MaxNetDistance of the net, and on the other side from `hitterRoot`.
-- R-087: a leaned blocker's top is its box's highest corner (the sample's lean side at t).
local function blockerTops(hitter: Actor, hitterRoot: CFrame, t: number): { number }
	local candidates: { TouchMath.FeintBlocker } = {}
	for other in history do
		if other ~= hitter and not offRosterActor(other) then
			local s = sampleAt(other, t)
			if s then
				local zone = PlayerStateService:GetZoneMultipliers(other, t) -- R-037
				table.insert(candidates, {
					root = s.cframe,
					airborne = stampedFlag(other, t, "airborne", s.airborne), -- R-145: BlockResolve's airborneAt read
					heldAtT = stampedFlag(other, t, "blockHeld", s.blockHeld),
					hitbox = if zone then zone.hitbox else 1,
					lean = s.lean,
				})
			end
		end
	end
	return TouchMath.feintBlockerTops(candidates, TouchMath.blockerSide(hitterRoot))
end

-- T-089 (A-049): the opposing blockers of a spike by `hitter` (`hitterSide` = its court's X sign) as BlockResolve
-- blockers, read from the history: root, block held, airborne (R-073: stamped for humans) and the Zone hitbox at any
-- rewound time.
local function historyBlockers(
	hitter: Actor,
	hitterSide: number
): ({ BlockResolve.Blocker }, { [number]: Actor })
	local out: { BlockResolve.Blocker } = {}
	local byId: { [number]: Actor } = {}
	for other, buffer in history do
		local newest = buffer[#buffer]
		if
			other ~= hitter
			and newest
			and not offRosterActor(other)
			and TouchMath.blockerSide(newest.cframe) ~= hitterSide
		then
			local id = Actors.userId(other)
			byId[id] = other
			table.insert(out, {
				id = id,
				rootAt = function(t: number): CFrame?
					local s = sampleAt(other, t)
					return if s then s.cframe else nil
				end,
				heldAt = function(t: number): boolean
					local s = sampleAt(other, t)
					return s ~= nil and stampedFlag(other, t, "blockHeld", s.blockHeld)
				end,
				airborneAt = function(t: number): boolean
					local s = sampleAt(other, t)
					return s ~= nil and stampedFlag(other, t, "airborne", s.airborne)
				end,
				hitboxMult = function(t: number): number
					local zone = PlayerStateService:GetZoneMultipliers(other, t)
					return if zone then zone.hitbox else 1
				end,
				leanAt = function(t: number): number -- R-087
					local s = sampleAt(other, t)
					return if s then s.lean else 0
				end,
			})
		end
	end
	return out, byId
end

-- R-073 (A-058): how far `other`'s history is final, for the continuous resolve walked from `from`, and how far of it
-- may be tested (BlockResolve.coverage). A bot: the server's newest sample (its body is server truth). A human: its
-- newest accepted RootReport, held back while a stamped active block in it is not confirmed yet
-- (RootReportService:SafeUntil). Never older than now - MaxRewind: nothing is rewound further, so older data is final
-- as it is. Fix 4 (A-064): past a human's reports nothing is tested on the stale server root; only a human with no
-- report stream (none yet, or the R-064 fallback) is tested on the server's own samples.
local function coverageOf(other: Actor, from: number): (number, number)
	local buffer = history[other]
	local newest = buffer and buffer[#buffer]
	if not newest then
		return -math.huge, -math.huge
	end
	local tNow = now()
	local stream: number? = nil
	if not Actors.asBot(other) then
		local reported = RootReportService:NewestTime(other)
		if reported then
			local tol = Config.Net.MaxRewind
			stream = RootReportService:SafeUntil(other, from, reported, function(at: number): boolean
				return serverFlagWithin(other, at - tol, at + tol, "airborne")
					and serverFlagWithin(other, at - tol, at + tol, "blockHeld")
			end, tol, tNow)
		end
	end
	return BlockResolve.coverage(newest.time, stream, tNow, Config.Net.MaxRewind)
end

-- T-089 / R-073: one resolve step over `w` (BlockResolve.advance with every blocker's coverage); on a definitive hit,
-- that blocker's Block at the entry time (BlockResolve.applyHit: the root at entry, BlockCost stamina, AddTouch, the
-- Zone multipliers at entry, the wipe band), logged. `late` = found after the acceptance (the spike was broadcast).
local function stepResolve(w: Watched, late: boolean): BlockResolve.Applied?
	local blockers, byId = historyBlockers(w.hitter, w.hitterSide)
	local p = w.pending
	local hit = BlockResolve.advance(p, blockers, function(id: number): (number, number?)
		return coverageOf(byId[id], p.progress[id] or p.from)
	end, Config.Net.HitSweepTime)
	if not hit then
		return nil
	end
	local applied = BlockResolve.applyHit(p.traj, p.kind, hit, blockers, {
		zone = function(id: number, at: number)
			return PlayerStateService:GetZoneMultipliers(byId[id], at) :: any
		end,
		spend = function(id: number, cost: number, at: number): number
			return PlayerStateService:SpendForTouch(byId[id], cost, at)
		end,
		addTouch = function(id: number)
			PlayerStateService:AddTouch(byId[id])
		end,
	})
	if not applied then
		return nil
	end
	local te = applied.hit.t
	local blockTraj = applied.traj
	local vIn = Trajectory.velocityAt(p.traj, te)
	local contact = blockTraj.p0
	print(
		string.format(
			"[NET] %s %s (server-resolved%s) on %s by %s: entry +%.3f s after contact, rewind %.3f s, power %.2f v_in (%.1f, %.1f, %.1f) contact (%.2f, %.2f, %.2f) -> v_out (%.1f, %.1f, %.1f)",
			if applied.wipe then "Wipe off" else "Block by",
			Actors.name(byId[applied.hit.id]),
			if late then ", late" else "",
			p.kind,
			Actors.name(w.hitter),
			te - w.t0,
			now() - te,
			applied.power,
			vIn.X,
			vIn.Y,
			vIn.Z,
			contact.X,
			contact.Y,
			contact.Z,
			blockTraj.v0.X,
			blockTraj.v0.Y,
			blockTraj.v0.Z
		)
	)
	return applied
end

-- T-089 (A-049): run the resolve over the past part [t, now] of an accepted Spike / Feint path (not serves: GDD 3.10
-- has no serve block, today's rule); on a definitive hit, broadcast only the Block (BallService:SetResolvedBlock,
-- serverResolved = true) and return true (the caller must not broadcast the spike). R-073: otherwise the path stays
-- watched (`watched`, stepped every Heartbeat after the samples) until its cap or the next trajectory.
local function resolveBlock(
	hitter: Actor,
	kind: Types.TouchKind,
	spikeTraj: Trajectory.Trajectory,
	t: number,
	hitterRoot: CFrame,
	requestTime: number?
): boolean
	local side = TouchMath.blockerSide(hitterRoot)
	local w: Watched = {
		pending = BlockResolve.newPending(
			spikeTraj,
			kind,
			t,
			t,
			-side,
			Config.Net.MaxRewind,
			Config.Net.HitSweepTime
		),
		hitter = hitter,
		hitterSide = side,
		t0 = t,
	}
	watched = nil
	local applied = stepResolve(w, false)
	if not applied then
		if not w.pending.done then
			watched = w -- the caller broadcasts spikeTraj right after this returns
		end
		return false
	end
	BallService:SetResolvedBlock(
		spikeTraj,
		kind,
		Actors.userId(hitter),
		applied.traj,
		applied.hit.id,
		requestTime
	) -- R-062
	credits[applied.hit.id] = true -- R-080
	return true
end

-- R-073: one continuous-resolve step on the watched path (record, after this Heartbeat's samples). Stops when the
-- live ball is no longer that path (any touch, net bounce, landing, clear) or the window is done.
function stepWatched()
	local w = watched
	if not w then
		return
	end
	if BallService:GetLiveTrajectory() ~= w.pending.traj then
		watched = nil
		return
	end
	local applied = stepResolve(w, true)
	if applied then
		watched = nil
		lateBlocks += 1
		BallService:SetLateResolvedBlock(applied.traj, applied.hit.id)
		credits[applied.hit.id] = true -- R-080
	elseif w.pending.done then
		watched = nil
	end
end

-- T-089: one "already blocked" log line per blocker per ball (the live trajectory) for late client Block requests.
local alreadyLogged: { [Actor]: Trajectory.Trajectory } = {}

type SpikeContact = {
	traj: Trajectory.Trajectory,
	sample: Sample,
	root: CFrame,
	offset: number?,
	zone: { power: number, hitbox: number }?,
	ballBefore: Vector3, -- T-165: the body-relative sweep the hit test passed on (for the timing grade)
	ballAfter: Vector3,
}

-- T-019 / T-067: the checks a legal spike contact at t needs (live ball, root, airborne, ball in the spike sphere).
-- Shared by spike() and the Stillpoint activation (TouchService:CheckSpikeContact). (contact) or (nil, reason).
local function spikeContact(player: Actor, request: Request, t: number): (SpikeContact?, string?)
	local traj, sample, reason = liveBallAndSample(player, t)
	if not traj or not sample then
		return nil, reason or "no_ball"
	end
	local rootCFrame, offset, airborne, rootReason = resolveRoot(player, request, t, sample)
	if not rootCFrame then
		return nil, rootReason or "root_mismatch"
	end
	if not airborne then
		return nil, "not_airborne"
	end
	local zone = PlayerStateService:GetZoneMultipliers(player, t)
	local hitboxMult = if zone then zone.hitbox else 1
	local ballBefore, ballAfter = bodySweep(player, traj, t)
	if
		not TouchMath.spikeSweepHit(ballBefore, ballAfter, rootCFrame, hitboxMult, Config.Net.HitTolerance)
	then
		return nil, "out_of_range"
	end
	return {
		traj = traj,
		sample = sample,
		root = rootCFrame,
		offset = offset,
		zone = zone :: any,
		ballBefore = ballBefore,
		ballAfter = ballAfter,
	},
		nil
end

-- T-019: spike or feint (request.kind), mid-air only.
local function spike(player: Actor, request: Request, t: number): string
	if BallService:GetSpikeLost() == Actors.userId(player) then
		return reject(player, request, "spike_lost") -- T-067: this player's Stillpoint timed out on this ball
	end
	local contact0, contactReason = spikeContact(player, request, t)
	if not contact0 then
		return reject(player, request, contactReason or "no_ball")
	end
	local traj, sample, rootCFrame, offset, zone =
		contact0.traj, contact0.sample, contact0.root, contact0.offset, contact0.zone
	-- T-049: a spike / feint on our own JumpToss is the jump serve (tossTouchReason already checked the toucher).
	local liveKind = BallService:GetLiveTouch()
	local isServe = liveKind == "JumpToss"
	if isServe then
		local side: Court.Side = Court.sideOf(traj.p0)
		-- R-245: the take-off X from one instant: the player's own report stream (root + airborne flag together)
		-- within Serve.TakeoffTrust of the server history's height-based X, else the history X.
		local reportX = RootReportService:GroundedXAt(player, t)
		local takeoff = TouchMath.takeoffX(reportX, sample.groundedX, Tune.get("Serve.TakeoffTrust"))
		print(
			string.format(
				"[NET] Jump serve take-off X: report %s, history %s, used %s",
				if reportX then string.format("%.2f", reportX) else "none",
				if sample.groundedX then string.format("%.2f", sample.groundedX) else "none",
				if takeoff then string.format("%.2f", takeoff) else "none"
			)
		)
		if TouchMath.jumpServeFootFault(takeoff, side) then
			ServeService:Fault(player, "foot_fault", takeoff or rootCFrame.Position.X, t, request.clientTime)
			return reject(player, request, "foot_fault")
		end
	end

	local power = PlayerStateService:SpendForTouch(player, Config.Stamina.SpikeCost, t)
		* (if zone then zone.power else 1)
	PlayerStateService:AddTouch(player)
	local isFeint = request.kind == "Feint"
	local newTraj: Trajectory.Trajectory = if isFeint
		then TouchMath.buildFeint(
			traj,
			t,
			rootCFrame.LookVector,
			request.aim,
			blockerTops(player, rootCFrame, t)
		)
		else TouchMath.buildSpike(traj, t, request.aim, request.charge, power)
	local contact = newTraj.p0
	local landTime, landPos = Trajectory.landing(newTraj, BallSim.floorContactY())
	print(
		string.format(
			"[NET] %s%s by %s charge %.2f power %.2f pitch %.1f rewind %.3f s contact (%.2f, %.2f, %.2f) speed %.1f -> lands (%.2f, %.2f, %.2f) after %.3f s (if unblocked by the net)",
			request.kind,
			if isServe then " (jump serve)" else "",
			Actors.name(player),
			request.charge,
			power,
			TouchMath.pitchDegrees(request.aim),
			now() - t,
			contact.X,
			contact.Y,
			contact.Z,
			newTraj.v0.Magnitude,
			landPos.X,
			landPos.Y,
			landPos.Z,
			landTime - t
		)
	)
	logRootOffset(player, request.kind, offset)
	-- T-165: the press's timing grade rides on the toucher's echo; a spike the server blocks on its rewound path is
	-- never broadcast on its own (R-062), so it carries none.
	local grade: TouchMath.TimingGrade? = gradeOf(
		player,
		"Spike",
		traj,
		t,
		rootCFrame,
		if zone then zone.hitbox else 1,
		contact0.ballBefore,
		contact0.ballAfter
	)
	if isServe then
		ServeService:OnServeHit(player)
		BallService:SetTrajectory(
			newTraj,
			request.kind,
			Actors.userId(player),
			request.clientTime,
			true,
			nil,
			nil,
			grade
		)
	elseif not resolveBlock(player, request.kind, newTraj, t, rootCFrame, request.clientTime) then
		BallService:SetTrajectory(
			newTraj,
			request.kind,
			Actors.userId(player),
			request.clientTime,
			nil,
			nil,
			nil,
			grade
		)
	end
	return "ok"
end

-- T-023: block (auto-sent by the client when the ball enters its active block box), mid-air at the net only.
local function block(player: Actor, request: Request, t: number): string
	local traj, sample, reason = liveBallAndSample(player, t)
	if not traj or not sample then
		-- R-080: a late request from the credited blocker after the resolved block landed / was touched again.
		local userId = Actors.userId(player)
		local late = BlockResolve.lateBlockReason("Block", reason or "no_ball", credits, userId)
		if late == "already_blocked" and not creditsLogged[userId] then
			creditsLogged[userId] = true
			print(
				`[NET] Block request by {Actors.name(player)}: already blocked by the server, late ({reason}) (R-080)`
			)
		end
		return reject(player, request, late)
	end
	local incomingKind, toucher = BallService:GetLiveTouch()
	local resolver = if toucher then Actors.byUserId(toucher) else nil
	local resolverSample = if resolver then sampleAt(resolver, t) else nil
	-- T-089: the server already blocked this ball on the rewound path. A late request from the blocker's side (the
	-- resolving blocker or a teammate at the net) is answered already_blocked, logged once per blocker per ball.
	local resolvedHere = BlockResolve.lateRequestBlocked(
		incomingKind,
		BallService:IsServerResolved(),
		toucher,
		Actors.userId(player),
		if resolverSample then TouchMath.blockerSide(resolverSample.cframe) else nil,
		TouchMath.blockerSide(sample.cframe)
	)
	if resolvedHere and alreadyLogged[player] ~= traj then
		alreadyLogged[player] = traj
		print(`[NET] Block request by {Actors.name(player)}: already blocked by the server (T-089)`)
	end
	if resolvedHere or (incomingKind == "Block" and toucher == Actors.userId(player)) then
		return reject(player, request, "already_blocked")
	end
	local rootCFrame, offset, airborne, rootReason = resolveRoot(player, request, t, sample)
	if not rootCFrame then
		return reject(player, request, rootReason or "root_mismatch")
	end
	if not airborne then
		return reject(player, request, "not_airborne")
	end
	if not TouchMath.blockInNetRange(rootCFrame.Position) then
		return reject(player, request, "too_far_from_net")
	end
	if not PlayerStateService:IsBlocking(player) then
		return reject(player, request, "not_blocking")
	end
	local vIn = Trajectory.velocityAt(traj, t)
	if not TouchMath.blockIncoming(vIn, rootCFrame) then
		return reject(player, request, "wrong_direction")
	end
	local zone = PlayerStateService:GetZoneMultipliers(player, t)
	local hitboxMult = if zone then zone.hitbox else 1
	-- T-109: the side held at the rewound contact time (only reached airborne, in net range, blocking); the box rolls,
	-- the deflection below doesn't read it.
	local lean = TouchMath.blockLeanAtContact(request.lean, request.leanAt, t)
	local ballBefore, ballAfter = bodySweep(player, traj, t)
	if
		not TouchMath.blockSweepHit(
			ballBefore,
			ballAfter,
			rootCFrame,
			hitboxMult,
			Config.Net.HitTolerance,
			lean
		)
	then
		return reject(player, request, "out_of_range")
	end

	local power = PlayerStateService:SpendForTouch(player, Config.Stamina.BlockCost, t)
		* (if zone then zone.power else 1)
	PlayerStateService:AddTouch(player)
	local newTraj, wipe = TouchMath.buildBlock(traj, t, rootCFrame, hitboxMult, power, incomingKind)
	local contact = newTraj.p0
	local landTime, landPos = Trajectory.landing(newTraj, BallSim.floorContactY())
	print(
		string.format(
			"[NET] %s %s power %.2f lean %d incoming %s v_in (%.1f, %.1f, %.1f) rewind %.3f s contact (%.2f, %.2f, %.2f) -> v_out (%.1f, %.1f, %.1f), lands (%.2f, %.2f, %.2f) after %.3f s (if unblocked by the net)",
			if wipe then "Wipe off" else "Block by",
			Actors.name(player),
			power,
			lean,
			tostring(incomingKind),
			vIn.X,
			vIn.Y,
			vIn.Z,
			now() - t,
			contact.X,
			contact.Y,
			contact.Z,
			newTraj.v0.X,
			newTraj.v0.Y,
			newTraj.v0.Z,
			landPos.X,
			landPos.Y,
			landPos.Z,
			landTime - t
		)
	)
	logRootOffset(player, "Block", offset)
	BallService:SetTrajectory(newTraj, "Block", Actors.userId(player), request.clientTime)
	return "ok"
end

-- T-024: dive receive (auto-sent by the client when the ball enters its active dive box).
local function dive(player: Actor, request: Request, t: number): string
	local traj, sample, reason = liveBallAndSample(player, t)
	if not traj or not sample then
		return reject(player, request, reason or "no_ball")
	end
	local diveAt, used, diveDir = PlayerStateService:GetDive(player)
	if
		not diveAt or not DiveMath.inHitWindow(t, diveAt, DiveMath.playerExtraWindow(Actors.isBot(player)))
	then
		return reject(player, request, "not_diving") -- T-133: a player's box stays live Dive.PlayerExtraWindow longer
	end
	if used then
		return reject(player, request, "dive_used")
	end
	local rootCFrame, offset, _, rootReason = resolveRoot(player, request, t, sample)
	local offsetLabel = "Dive"
	if not rootCFrame then
		local lunge, lungeOffset = lungeRoot(player, request, t, diveAt, diveDir)
		if lunge then
			rootCFrame, offset, offsetLabel = lunge, lungeOffset, "Dive lunge path"
		end
	end
	if not rootCFrame then
		return reject(player, request, rootReason or "root_mismatch")
	end
	local zone = PlayerStateService:GetZoneMultipliers(player, t)
	local hitboxMult = if zone then zone.hitbox else 1
	local ballBefore, ballAfter = bodySweep(player, traj, t)
	if not TouchMath.diveSweepHit(ballBefore, ballAfter, rootCFrame, hitboxMult, Config.Net.HitTolerance) then
		return reject(player, request, "out_of_range")
	end

	PlayerStateService:MarkDiveTouched(player)
	PlayerStateService:AddTouch(player)
	local newTraj, flight = TouchMath.buildDive(traj, t, TouchMath.blockerSide(rootCFrame))
	local contact = newTraj.p0
	local apex = Trajectory.positionAt(newTraj, Trajectory.apexTime(newTraj))
	local landPos = Trajectory.positionAt(newTraj, t + flight)
	print(
		string.format(
			"[NET] Dive by %s %.3f s into the dive, rewind %.3f s contact (%.2f, %.2f, %.2f) -> apex y %.2f, lands (%.2f, %.2f, %.2f) after %.3f s",
			Actors.name(player),
			t - diveAt,
			now() - t,
			contact.X,
			contact.Y,
			contact.Z,
			apex.Y,
			landPos.X,
			landPos.Y,
			landPos.Z,
			flight
		)
	)
	logRootOffset(player, offsetLabel, offset)
	BallService:SetTrajectory(newTraj, "Dive", Actors.userId(player), request.clientTime)
	return "ok"
end

-- T-048: the floater serve hit on this player's own toss (TouchMath.tossTouchReason already passed).
local function serve(player: Actor, request: Request, t: number): string
	local traj, sample, reason = liveBallAndSample(player, t)
	if not traj or not sample then
		return reject(player, request, reason or "no_ball")
	end
	local rootCFrame, offset, _, rootReason = resolveRoot(player, request, t, sample)
	if not rootCFrame then
		return reject(player, request, rootReason or "root_mismatch")
	end
	local zone = PlayerStateService:GetZoneMultipliers(player, t)
	local hitboxMult = if zone then zone.hitbox else 1
	-- A-044: the sphere and the falling ball (a rising graze is out of range).
	if
		not TouchMath.serveTouch(
			traj,
			t,
			rootCFrame,
			hitboxMult,
			Config.Net.HitTolerance,
			rootsOverSweep(player, traj, t)
		)
	then
		return reject(player, request, "out_of_range")
	end
	if not sample.grounded then
		return reject(player, request, "airborne")
	end
	-- Foot fault: both the reported root and the server's own rewound sample must be behind the baseline (the
	-- reported root alone may be up to RootTrustDistance off).
	local side: Court.Side = Court.sideOf(traj.p0)
	local x = rootCFrame.Position.X
	local sampleX = sample.cframe.Position.X
	if not Court.behindBaseline(x, side) or not Court.behindBaseline(sampleX, side) then
		ServeService:Fault(
			player,
			"foot_fault",
			if Court.behindBaseline(x, side) then sampleX else x,
			t,
			request.clientTime
		)
		return reject(player, request, "foot_fault")
	end

	local power = if zone then zone.power else 1
	PlayerStateService:AddTouch(player)
	local newTraj = TouchMath.buildServe(
		traj,
		t,
		rootCFrame.LookVector,
		request.aim,
		if side == "A" then -1 else 1,
		power
	)
	local contact = newTraj.p0
	local landTime, landPos = Trajectory.landing(newTraj, BallSim.floorContactY())
	local v0 = newTraj.v0
	print(
		string.format(
			"[NET] Serve by %s power %.2f pitch %.1f rewind %.3f s %.3f s after the toss contact (%.2f, %.2f, %.2f) v0 (%.3f, %.3f, %.3f) -> target (%.2f, %.2f, %.2f) after %.3f s (if unblocked by the net)",
			Actors.name(player),
			power,
			TouchMath.pitchDegrees(request.aim),
			now() - t,
			t - traj.t0,
			contact.X,
			contact.Y,
			contact.Z,
			v0.X,
			v0.Y,
			v0.Z,
			landPos.X,
			landPos.Y,
			landPos.Z,
			landTime - t
		)
	)
	logRootOffset(player, "Serve", offset)
	ServeService:OnServeHit(player)
	BallService:SetTrajectory(newTraj, "Serve", Actors.userId(player), request.clientTime, true)
	return "ok"
end

-- Net.TouchRequest handler. Returns a result string for the debug bridge.
-- The checks and the handler for one parsed, unfrozen request at rewound time t.
local function judge(player: Actor, request: Request, t: number): string
	local liveKind, liveToucher = BallService:GetLiveTouch()
	local tossReason = TouchMath.tossTouchReason(liveKind, liveToucher, Actors.userId(player), request.kind)
	if tossReason then
		return reject(player, request, tossReason)
	end
	-- R-086: a second press on our own touch (double tap) within Net.OwnRetouchGuard is refused, not a DoubleTouch fault.
	local liveTraj = BallService:GetLiveTrajectory()
	if
		liveTraj
		and TouchMath.ownRetouch(liveKind, liveToucher, Actors.userId(player), request.kind, t, liveTraj.t0)
	then
		print(
			string.format(
				"[NET] %s by %s refused: own touch %.3f s ago (R-086)",
				request.kind,
				Actors.name(player),
				t - liveTraj.t0
			)
		)
		return reject(player, request, "own_touch")
	end
	if request.kind == "Serve" then
		return serve(player, request, t)
	elseif request.kind == "Receive" then
		return receive(player, request, t)
	elseif request.kind == "Set" then
		return set(player, request, t)
	elseif request.kind == "Spike" or request.kind == "Feint" then
		return spike(player, request, t)
	elseif request.kind == "Block" then
		return block(player, request, t)
	elseif request.kind == "Dive" then
		return dive(player, request, t)
	end
	return reject(player, request, "unsupported_kind")
end

local function onTouchRequest(player: Actor, payload: unknown): string
	local request = parse(payload)
	if not request then
		return "ignored"
	end
	-- T-118: a spectator (parked beside the court) touches nothing.
	if RoleService:Refuse(Actors.asPlayer(player), "TouchRequest") then
		return reject(player, request, "spectator")
	end
	-- R-121 (shared with CheckSpikeContact): T-086 a player with the replay menu open plays no ball; T-067 nothing is
	-- touched while the world is frozen, nor at a time taken inside a freeze (a frozen clock's reading). Requests from
	-- before a freeze that arrive after it are judged at their own game time as usual.
	local pre = preReason(player, request.clientTime)
	if pre then
		return reject(player, request, pre)
	end
	local t = TouchMath.rewindTime(request.clientTime, now())
	-- T-268 T2: judge the request on the path that was live at t: a touch from before a net bounce / tape / antenna
	-- crossing (within Net.MaxRewind) plays the ball before the event and undoes it. The view is cleared on every exit.
	BallService:ViewAt(t)
	local ok, result = pcall(judge, player, request, t)
	BallService:ViewAt(nil)
	if not ok then
		error(result, 0)
	end
	return result
end

-- T-082: a bot's touch request, delivered by BotService after its virtual latency (R-044). Exactly the client path:
-- parse (untrusted), frozen, rewind to clientTime, every check. Returns "ok", "ignored" or the rejection reason.
function TouchService:HandleRequest(player: Actor, payload: unknown): string
	return onTouchRequest(player, payload)
end

-- R-241: CheckSpikeContact's checks at the rewound t, inside BallService's view at t. (true, nil, anchor, velocity)
-- or (false, reason).
local function spikeContactAt(
	player: Actor,
	request: Request,
	t: number
): (boolean, string?, CFrame?, Vector3?)
	local liveKind, liveToucher = BallService:GetLiveTouch()
	local tossReason = TouchMath.tossTouchReason(liveKind, liveToucher, Actors.userId(player), "Spike")
	if tossReason then
		return false, tossReason
	end
	local ownReason = TouchMath.stillpointOwnReason(liveKind, liveToucher, Actors.userId(player), oneVsOne()) -- R-142
	if ownReason then
		return false, ownReason
	end
	local contact, reason = spikeContact(player, request, t)
	if not contact then
		return false, reason
	end
	-- R-150: the velocity from the reports up to t (the one stamped just after the press hasn't arrived yet)
	local anchor, velocity = TechniqueMath.hitterAnchor(contact.root, RootReportService:VelocityAt(player, t))
	return true, nil, anchor, velocity
end

-- T-067 (Stillpoint activation): is a spike by this player legal right now? `payload` = { clientTime: number,
-- root: CFrame? } (untrusted; same rules as a TouchRequest). Runs the spike checks without hitting: the toss rule,
-- live ball, root_mismatch, not_airborne, out_of_range, plus own_touch (the live ball's last toucher is this player).
-- Returns (true, nil, rewound time t, anchor, velocity) or (false, reason). No TouchRejected is sent.
-- R-038 slice 3: anchor / velocity = TechniqueMath.hitterAnchor of the root the check resolved at t and (R-150) the
-- reported root velocity over Stillpoint.AnchorVelocityWindow backward from t (where the server holds the hitter).
function TouchService:CheckSpikeContact(
	player: Actor,
	payload: unknown
): (boolean, string?, number?, CFrame?, Vector3?)
	if type(payload) ~= "table" then
		return false, "malformed"
	end
	local p = payload :: { [any]: unknown }
	local request = parse({
		kind = "Spike",
		aim = Vector3.new(1, 0, 0),
		charge = 1,
		clientTime = p.clientTime,
		root = p.root,
	})
	if not request then
		return false, "malformed"
	end
	-- R-121: the same pre-checks as a TouchRequest. A press read inside a freeze (or on a client whose mirror hasn't
	-- unfrozen yet) would otherwise be judged against the pick's new spike from the freeze instant; a player with the
	-- replay menu open can't touch the ball, so he can't activate on it either.
	local pre = preReason(player, request.clientTime)
	if pre then
		return false, pre
	end
	local t = TouchMath.rewindTime(request.clientTime, now())
	-- R-241: judged on the path that was live at t, as a TouchRequest (T-268 T2): a press from before a net bounce /
	-- tape / antenna crossing (within Net.MaxRewind) sees the ball before the event. TechniqueService.startFreeze then
	-- reverts to that path (BallService:RevertTo). The view is cleared on every exit.
	BallService:ViewAt(t)
	local ok, accepted, reason, anchor, velocity = pcall(spikeContactAt, player, request, t)
	BallService:ViewAt(nil)
	if not ok then
		error(accepted, 0)
	end
	if not accepted then
		return false, reason
	end
	return true, nil, t, anchor, velocity
end

-- T-068 (Stillpoint pick): the hitter's full-power spike from the frozen `contact` to `target`, starting at game time
-- `t` (the freeze instant; called right after the unfreeze). Power = 1 x the Zone power (stamina is spent as for a
-- spike, but the pick is always full power), AddTouch, TouchMath.buildSpikeTo, logged like a spike, broadcast as a
-- Spike by the hitter. Returns the trajectory, or (nil, reason) when buildSpikeTo has no path.
-- R-203: the stamina cost reads the Zone at `pressT`, the rewound press (R-037's rule, as spike() does with its t);
-- `t` is the freeze instant, already one arrival later, so a Zone ending in between would bill the non-Zone cost.
function TouchService:StillpointSpike(
	player: Actor,
	contact: Vector3,
	t: number,
	target: Vector3,
	side: number,
	power: number,
	pressT: number,
	requestTime: number? -- R-246: the pick's clientTime, echoed so the hitter's predicted spike is answered
): (Trajectory.Trajectory?, string?)
	local newTraj, why = TouchMath.buildSpikeTo(contact, target, power, side, t)
	if not newTraj then
		return nil, why
	end
	PlayerStateService:SpendForTouch(player, Config.Stamina.SpikeCost, pressT)
	PlayerStateService:AddTouch(player)
	local landTime, landPos = Trajectory.landing(newTraj, BallSim.floorContactY())
	print(
		string.format(
			"[NET] Spike (Stillpoint) by %s power %.2f contact (%.2f, %.2f, %.2f) speed %.1f -> target (%.2f, %.2f) lands (%.2f, %.2f, %.2f) after %.3f s (if unblocked)",
			Actors.name(player),
			power,
			contact.X,
			contact.Y,
			contact.Z,
			newTraj.v0.Magnitude,
			target.X,
			target.Z,
			landPos.X,
			landPos.Y,
			landPos.Z,
			landTime - t
		)
	)
	-- T-089: the pick starts at the freeze instant; game time stood still, so [t, now] is only the time since the
	-- unfreeze (nothing in the frozen interval counts). Later entries stay client-requested.
	if not resolveBlock(player, "Spike", newTraj, t, CFrame.new(Vector3.new(side, 0, 0)), requestTime) then
		BallService:SetTrajectory(newTraj, "Spike", Actors.userId(player), requestTime)
	end
	return newTraj, nil
end

-- T-092: the root position a player's dive started from (diveAt, the same history sample lungeRoot checks against); nil
-- with no history. (R-152: no trace-back fallback: serverSampleAt returns the oldest sample for a diveAt older than the
-- buffer, and the hit window (0.55 s) is shorter than Net.HistorySeconds, so such a diver has no box anyway.)
function TouchService:DiveStart(player: Actor, diveAt: number): Vector3?
	local start = sampleAt(player, diveAt)
	return if start then start.cframe.Position else nil
end

-- R-073: how many blocks the continuous resolve found after the acceptance (since the server started).
function TouchService:LateBlockCount(): number
	return lateBlocks
end

-- T-068: the power a Stillpoint pick by this player uses (1 x Zone power). R-203: the Zone is read at `t`, the rewound
-- press time (R-037's rule, as spike() does), not at the request's arrival.
function TouchService:StillpointPower(player: Actor, t: number): number
	local zone = PlayerStateService:GetZoneMultipliers(player, t)
	return if zone then zone.power else 1
end

local function addPlayer(player: Actor)
	history[player] = history[player] or {}
end

-- R-043: the root `player`'s serve toss is built from: the request's `claimed` root if it is within
-- Config.Net.RootTrustDistance and Serve.TossFacingTrust degrees of the history sample at the rewound `clientTime`
-- (TouchMath.tossRoot), else that sample. Returns (root, reason) or nil when there is no history yet.
local function tossRoot(player: Actor, claimed: CFrame?, clientTime: number?): (CFrame?, string?)
	local t = now()
	local sample = sampleAt(player, if clientTime then TouchMath.rewindTime(clientTime, t) else t)
	if not sample then
		return nil, nil
	end
	return TouchMath.tossRoot(
		claimed,
		sample.cframe,
		Config.Net.RootTrustDistance,
		Tune.get("Serve.TossFacingTrust")
	)
end

-- R-142: is the court in 1v1 (the same player may touch twice)? BotService sets it (teamSize == 1); default false.
function TouchService:SetOneVsOne(fn: () -> boolean)
	oneVsOne = fn
end

-- T-268 K5: BotService's roster check (see `offRoster` above preReason).
function TouchService:SetRosterCheck(fn: (Player) -> boolean)
	offRoster = fn
end

function TouchService:Init()
	rejectedRemote = Net.TouchRejected()
	ServeService:SetTossRootResolver(tossRoot)
	RootReportService:SetServerHistory(function(player: Player, fromTime: number): { Vector3 }
		return recentPositions(player, fromTime) -- R-064: reports are checked against the server's own roots
	end)
	RootReportService:SetServerRootAt(function(player: Player, t: number): Vector3?
		local sample = serverSampleAt(player, t) -- R-172 step 2: a dive's start without an accepted report there
		return if sample then sample.cframe.Position else nil
	end)
	RootReportService:SetDiveOf(function(player: Player): (number?, Vector3?)
		local diveAt, _, diveDir = PlayerStateService:GetDive(player)
		return diveAt, diveDir
	end)
	Net.TouchRequest().OnServerEvent:Connect(function(player: Actor, payload: unknown)
		onTouchRequest(player, payload)
	end)
end

function TouchService:Start()
	Players.PlayerAdded:Connect(addPlayer)
	Players.PlayerRemoving:Connect(function(player: Player)
		history[player] = nil
		alreadyLogged[player] = nil
	end)
	Actors.BotAdded:Connect(addPlayer) -- T-082: bots have a history like players
	Actors.BotRemoving:Connect(function(bot)
		history[bot] = nil
		alreadyLogged[bot] = nil
	end)
	for _, player in Players:GetPlayers() do
		addPlayer(player)
	end
	BallService.Changed:Connect(function(_kind: Types.TouchKind, toucher: number?, isServe: boolean)
		if BlockResolve.creditsReset(toucher, isServe) then -- R-080: a new rally
			table.clear(credits)
			table.clear(creditsLogged)
			PlayerStateService:NewRallySeeds() -- T-193
		end
	end)
	RunService.Heartbeat:Connect(PerfProbe.wrap("TouchService.record", record))

	if RunService:IsStudio() then
		local folder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
		folder.Name = "NetDebug"
		folder.Parent = ServerStorage
		local fn = Instance.new("BindableFunction")
		fn.Name = "TouchDebugRequest"
		fn.OnInvoke = function(userId: number, payload: unknown): string
			local player = Actors.byUserId(userId)
			assert(player, `TouchDebugRequest: no player / bot with UserId {userId}`)
			return onTouchRequest(player, payload)
		end
		fn.Parent = folder
	end
end

return TouchService
