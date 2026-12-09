--!strict
-- BallService: authoritative ball (T-006, ARCHITECTURE 3).
--
-- Holds the current Trajectory and broadcasts it via Net.BallTrajectory only when it changes (never per frame).
-- Collisions are planned analytically once per trajectory (BallSim.plan); Heartbeat only compares the server
-- clock against the planned times, plus an out-of-bounds check on the current position.
--
--   net hit   -> new trajectory from the hit point (BallSim.netBounce), broadcast
--   tape      -> (centre within one radius above the net top, T-014) "[NET] Ball tape ...", new trajectory
--                continuing over the net, slowed (BallSim.tapeDeflect), broadcast
--   antenna   -> (crossing outside the crossing space, T-010) rally ends at the crossing time:
--                "[NET] Ball fault Antenna ...", Landed:Fire(pos, false, side, "Antenna") where side is the side
--                the ball came from; the ball stops at the crossing point and drops (BallSim.dropAt), broadcast.
--                T-268 T2: Landed fires Config.Net.LandingGrace after the crossing (like a landing), not at once
--   T-268 T2:    net / tape / antenna replace the path at once, but keep the old one for Net.MaxRewind: a touch request
--                rewound to before the event is judged on it (ViewAt, BallSim.pathIndexAt) and, if accepted, undoes
--                the event ("[NET] Touch at t ... event undone (T-268 T2)"); a held antenna fault then never fires
--   floor     -> "[NET] Ball landed IN|OUT side A|B", BallService.Landed:Fire(pos, isIn, side, "In"|"Out");
--                ball rests there (pos is the ball centre, Y = radius). R-003: clients draw the landing at the planned
--                time, but the server only makes it final (log + Landed) Config.Net.LandingGrace later
--                (BallSim.landingFinal); until then the ball stays live so a late lag-compensated touch can win.
--   far out   -> (court + Config.Court.OutMargin) same as floor with isIn = false, reason "Out"
--
-- After landing the trajectory is kept (clients clamp it to the landing point), so the ball stays visible on
-- the floor until something calls BallService:Clear() or sets a new trajectory.
-- Payload nil on Net.BallTrajectory = no ball (clients hide it).
--
-- Debug bridge (Studio, and engine-test tasks: DebugGate): Studio MCP `execute_luau` runs in its own Luau VM, where `require` returns a fresh,
-- un-Init'ed copy of this module. So in Studio, Start() also creates ServerStorage.NetDebug.BallDebugLaunch
-- (BindableFunction: (p0, v0, curves?, kind?) -> ()) that forwards to the live BallService:DebugLaunch. Instances are
-- shared across VMs. Usage: game.ServerStorage.NetDebug.BallDebugLaunch:Invoke(Vector3.new(...), Vector3.new(...))

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local DebugGate = require(script.Parent.Parent.DebugGate)
local BallChain = require(ReplicatedStorage.Shared.BallChain)
local BallSim = require(ReplicatedStorage.Shared.BallSim)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local Config = require(ReplicatedStorage.Shared.Config)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Court = require(ReplicatedStorage.Shared.Court)
local FeedbackMath = require(ReplicatedStorage.Shared.FeedbackMath)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Signal)
local TechniqueMath = require(ReplicatedStorage.Shared.TechniqueMath)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Types = require(ReplicatedStorage.Shared.Types)

type Trajectory = Trajectory.Trajectory
export type LandedReason = "In" | "Out" | "Antenna"

type BallState = {
	traj: Trajectory,
	plan: BallSim.Plan,
	kind: Types.TouchKind,
	toucher: number?,
	landed: boolean,
	touchTime: number, -- t0 of the last touch/launch; kept across net bounces (for logs)
	-- R-004: server time at which this trajectory became authoritative. Touches: the time the server processed the
	-- touch (no client could have hit the new path before then). Bounce/tape/drop and practice/debug launches: the
	-- event time traj.t0 (clients predict those locally, so a touch after t0 on that path is legitimate).
	issuedAt: number,
	requestTime: number?, -- R-005: the touch request's raw clientTime, echoed to clients; nil otherwise
	serve: boolean?, -- T-048: a serve's path (kept across its net bounce / tape / drop), echoed as payload.serve
	spikeLostBy: number?, -- T-067: UserId whose Stillpoint timed out on this drop (TouchService rejects their spike)
	serverResolved: boolean?, -- T-089: a Block the server resolved on the hitter's rewound path (echoed in the payload)
	spike: Types.ResolvedSpikePayload?, -- R-062: with serverResolved, the spike it stopped (echoed in the payload)
	freezeDrop: boolean?, -- R-038 slice 5 (A-112): a Stillpoint freeze's own timeout / "left" drop (echoed in the payload)
	-- T-268 T2: a net bounce / tape / antenna drop keeps the path it replaced (`prior`) and its event time; a touch
	-- request rewound to before the event is judged on `prior` (BallSim.pathIndexAt, within Net.MaxRewind) and, if
	-- accepted, undoes the event. A touch or launch starts a new chain (no prior).
	prior: BallState?,
	eventTime: number?,
	-- T-268 T2: an antenna fault's rally end, held like a landing (BallSim.landingFinal from eventTime) so a touch
	-- before the crossing can still undo it; fired by step() or when anything but that touch replaces the drop.
	pendingLanded: { pos: Vector3, side: Court.Side, reason: LandedReason }?,
}

local BallService = {}

-- Server-side event: (pos: Vector3, isIn: boolean, side: "A" | "B", reason: LandedReason). Fired once per rally end.
BallService.Landed = Instance.new("BindableEvent")
BallService.Landed.Name = "BallLanded"

-- T-082: fired by every SetTrajectory (touches, tosses, launches, fault drops; not by net bounces / tape / landing) with
-- (kind, toucher UserId or nil, serve flag). BotService counts the rally's touches from it (Rules.applyTouch).
BallService.Changed = Signal.new() :: Signal.Signal<Types.TouchKind, number?, boolean>

-- R-104: fired after a tape deflection replaced the live path, with (old trajectory, new trajectory). BotService's
-- missed-ball audit follows the ball onto the post-tape path (MissTracker.retape).
BallService.Taped = Signal.new() :: Signal.Signal<Trajectory, Trajectory>

-- T-086: fired with every Net.BallTrajectory payload exactly as broadcast (nil = no ball); ReplayService records it.
BallService.Broadcast = Signal.new() :: Signal.Signal<Types.BallTrajectoryPayload?>

local current: BallState? = nil
local remote: RemoteEvent
-- T-268 T2: while TouchService judges one request (BallService:ViewAt), the rewound time `t` it is judged at; the
-- Get* readers then return the path that was live at t (viewed()). nil outside a request.
local viewT: number? = nil
-- R-241 item 2: the thread that set the view; the view applies only on it (BallChain.viewApplies), so if anything
-- inside a judged request ever yields, step() on another thread still sees the live ball.
local viewThread: thread? = nil

-- R-241 item 2: the view's t when it applies on the running thread, else nil.
local function viewTime(): number?
	return if BallChain.viewApplies(viewT, viewThread, coroutine.running()) then viewT else nil
end

-- T-268 T2: the state the Get* readers see, and the time it ends at (nil = its own plan): the live state, or inside a
-- viewed request the path that was live at the request's t (BallChain.viewed / BallSim.pathIndexAt). A rally already
-- over (landed with nothing pending) is never re-opened.
local function viewed(): (BallState?, number?)
	return BallChain.viewed(current, viewTime(), GameClock.now())
end
-- T-203 item 3 (A-192): each player's last graded touch time (GameClock, the touch's own t), for the public bit's
-- anti-mash only (FeedbackMath.publicMash). Cleared on leave.
local mashBook: FeedbackMath.MashBook = {}

local function toPayload(state: BallState): Types.BallTrajectoryPayload
	return {
		p0 = state.traj.p0,
		v0 = state.traj.v0,
		t0 = state.traj.t0,
		curves = state.traj.curves,
		gravity = state.traj.gravity,
		drag = state.traj.drag,
		kind = state.kind,
		toucher = state.toucher,
		requestTime = state.requestTime,
		serve = state.serve,
		serverResolved = state.serverResolved,
		spike = state.spike,
		freezeDrop = state.freezeDrop,
		-- R-243: a path that replaced another at a net / tape / antenna event (a touch from before it may still undo
		-- it): the toucher's client keeps its prediction over it. A touch, launch, serve, freeze drop and RevertTo's
		-- re-issued path (chain cut) send nil.
		undoable = if state.prior ~= nil and state.eventTime ~= nil then true else nil,
	}
end

-- T-165 part 1: `grade` (a pressed touch's timing grade) goes to the toucher alone: its copy of the payload carries it
-- (TouchMath.withGrade), every other client and the replay recorder get the shared payload without it. No grade, a
-- bot toucher or a toucher who left = the plain FireAllClients.
local function broadcast(grade: TouchMath.TimingGrade?)
	local payload = if current then toPayload(current) else nil
	if payload and current then
		-- T-188 part C: public, after contact only; T-203 item 3: from the anti-mash-capped grade (the toucher's own
		-- copy below keeps the uncapped `grade`)
		local publicGrade =
			FeedbackMath.publicMash(mashBook, payload.toucher, grade, current.touchTime) :: any
		payload.perfect = TouchMath.publicPerfect(payload.kind, publicGrade)
	end
	local owner = if payload
			and grade
			and payload.toucher
		then Players:GetPlayerByUserId(payload.toucher)
		else nil
	if payload and grade and owner then
		local own = TouchMath.withGrade(payload, grade)
		for _, player in Players:GetPlayers() do
			remote:FireClient(player, if player == owner then own else payload)
		end
	else
		remote:FireAllClients(payload)
	end
	BallService.Broadcast:Fire(payload)
end

local function land(state: BallState, pos: Vector3, isIn: boolean, time: number)
	state.landed = true
	local side = Court.sideOf(pos)
	local reason: LandedReason = if isIn then "In" else "Out"
	print(
		string.format(
			"[NET] Ball landed %s side %s at (%.2f, %.2f, %.2f), %.3f s after touch",
			string.upper(reason),
			side,
			pos.X,
			pos.Y,
			pos.Z,
			time - state.touchTime
		)
	)
	BallService.Landed:Fire(pos, isIn, side, reason)
end

-- T-268 T2 / R-243: the path a net bounce / tape / antenna drop replaced and the event time, linked on the new state
-- before it is broadcast (so its payload says `undoable`).
type Chain = { prior: BallState, eventTime: number }

-- Forward declared: fault() replaces the trajectory with the drop.
local setState: (
	traj: Trajectory,
	kind: Types.TouchKind,
	toucher: number?,
	touchTime: number,
	issuedAt: number,
	requestTime: number?,
	serve: boolean?,
	serverResolved: boolean?,
	spike: Types.ResolvedSpikePayload?,
	freezeDrop: boolean?,
	grade: TouchMath.TimingGrade?,
	chain: Chain?
) -> ()

local function fault(state: BallState, pos: Vector3, reason: LandedReason, time: number)
	-- Side the ball came from (the faulting side); the crossing point itself is on the net plane.
	local side: Court.Side = if Trajectory.velocityAt(state.traj, time).X > 0 then "A" else "B"
	print(
		string.format(
			"[NET] Ball fault %s by side %s at (%.2f, %.2f, %.2f), %.3f s after touch",
			reason,
			side,
			pos.X,
			pos.Y,
			pos.Z,
			time - state.touchTime
		)
	)
	local drop = BallSim.dropAt(state.traj, time)
	-- T-268 T2: the rally ends like a landing, LandingGrace after the crossing (step / settle), unless a touch from
	-- before the crossing undoes it meanwhile (chained before the broadcast, R-243).
	setState(
		drop,
		state.kind,
		state.toucher,
		state.touchTime,
		drop.t0,
		nil,
		state.serve,
		nil,
		nil,
		nil,
		nil,
		{ prior = state, eventTime = time }
	)
	local dropped = current :: BallState
	dropped.landed = true -- the drop is visual only
	dropped.pendingLanded = { pos = pos, side = side, reason = reason }
end

-- T-268 T2: fire a held antenna fault's Landed now (once).
local function firePending(state: BallState)
	local p = state.pendingLanded
	if p then
		state.pendingLanded = nil
		BallService.Landed:Fire(p.pos, false, p.side, p.reason)
	end
end

-- T-268 T2: the live state is about to be replaced. By a touch judged on an older path of the chain (viewed() isn't
-- the live state): the events since are undone, with a log line, and a held fault never fires. By anything else: a
-- held fault fires first (the rally was over).
local function replacing()
	local old = current
	if not old then
		return
	end
	local seen: BallState?, endTime: number? = old, nil
	local t = viewTime() -- R-241 item 2: only the judging thread's view
	if t ~= nil then
		seen, endTime = viewed()
	end
	if seen ~= old and seen ~= nil then
		print(
			string.format(
				"[NET] Touch at t %.3f before the %s at %.3f: event undone (T-268 T2)",
				t :: number,
				BallChain.undoneWhat(old),
				endTime or 0
			)
		)
		old.pendingLanded = nil
		return
	end
	firePending(old)
end

function setState(
	traj: Trajectory,
	kind: Types.TouchKind,
	toucher: number?,
	touchTime: number,
	issuedAt: number,
	requestTime: number?,
	serve: boolean?,
	serverResolved: boolean?,
	spike: Types.ResolvedSpikePayload?,
	freezeDrop: boolean?,
	grade: TouchMath.TimingGrade?,
	chain: Chain?
)
	replacing()
	current = {
		traj = traj,
		plan = BallSim.plan(traj),
		kind = kind,
		toucher = toucher,
		landed = false,
		touchTime = touchTime,
		issuedAt = issuedAt,
		requestTime = requestTime,
		serve = serve,
		serverResolved = serverResolved,
		spike = spike,
		freezeDrop = freezeDrop,
		prior = if chain then chain.prior else nil,
		eventTime = if chain then chain.eventTime else nil,
	}
	broadcast(grade)
end

-- Replace the ball's trajectory and broadcast it. `kind`/`toucher` are passed through to clients.
-- `requestTime` (R-004/R-005): set for player touches = the request's raw clientTime. It is echoed to clients so
-- the hitter recognises the answer, and marks the trajectory as issued now (touches before now are stale).
-- nil for practice/debug launches: issued at traj.t0. `serve` (T-048): true for a serve's trajectory.
-- `issuedAt` (R-035): overrides "issued now" for a path its toucher already drew from earlier (a predicted serve toss
-- starts at the press: issued at its t0, so the tosser's own serve hit is never `stale` against it).
-- `freezeDrop` (R-038 slice 5, A-112): true only on a Stillpoint freeze's own timeout / "left" drop
-- (TechniqueService); clients draw it from its start (the R-072 catch-up) instead of switching to it at once.
-- `grade` (T-165 part 1): a pressed touch's timing grade, sent on the toucher's copy of this one broadcast only.
function BallService:SetTrajectory(
	traj: Trajectory,
	kind: Types.TouchKind,
	toucher: number?,
	requestTime: number?,
	serve: boolean?,
	issuedAt: number?,
	freezeDrop: boolean?,
	grade: TouchMath.TimingGrade?
)
	local issued = issuedAt or if requestTime then GameClock.now() else traj.t0
	setState(
		traj,
		kind,
		toucher,
		traj.t0,
		issued,
		requestTime,
		serve,
		nil,
		nil,
		if freezeDrop then true else nil,
		grade
	)
	BallService.Changed:Fire(kind, toucher, serve == true)
end

-- T-089 (A-049): a Spike / Feint whose rewound path the server found blocked before any client could see it
-- (BlockResolve). The spike is the hitter's touch (Changed fires for it, so Rules / the recorder count it) but it is
-- never broadcast: the one broadcast is the Block (`blockTraj`, toucher = the blocker, t0 = the entry time,
-- payload.serverResolved = true). `requestTime` = the block's entry time (non-nil: clients play the blocker's contact,
-- and touches before now on the block path are stale like any answered touch).
-- R-062: the Block payload also carries the spike (`spike`: its path, kind, hitter and `spikeRequestTime`, the spike
-- request's raw clientTime, nil for a Stillpoint pick), so clients play the hitter's swing and draw contact -> entry.
-- Only this one broadcast carries it; the block path's later net bounce / fault broadcasts don't.
function BallService:SetResolvedBlock(
	spikeTraj: Trajectory,
	spikeKind: Types.TouchKind,
	hitter: number,
	blockTraj: Trajectory,
	blocker: number,
	spikeRequestTime: number?
)
	replacing()
	local issuedAt = GameClock.now()
	current = {
		traj = spikeTraj,
		plan = BallSim.plan(spikeTraj),
		kind = spikeKind,
		toucher = hitter,
		landed = false,
		touchTime = spikeTraj.t0,
		issuedAt = issuedAt,
		requestTime = nil,
		serve = nil,
	}
	BallService.Changed:Fire(spikeKind, hitter, false)
	local spike: Types.ResolvedSpikePayload = {
		p0 = spikeTraj.p0,
		v0 = spikeTraj.v0,
		t0 = spikeTraj.t0,
		curves = spikeTraj.curves,
		gravity = spikeTraj.gravity,
		drag = spikeTraj.drag,
		kind = spikeKind,
		toucher = hitter,
		requestTime = spikeRequestTime,
	}
	setState(blockTraj, "Block", blocker, blockTraj.t0, issuedAt, blockTraj.t0, nil, true, spike)
	BallService.Changed:Fire("Block", blocker, false)
end

-- R-073 (A-058): a Block the server's continuous resolve found on a spike / feint path that was already broadcast (the
-- blocker's stamped history reached the entry only after the acceptance). Broadcast like a requested Block with
-- requestTime = the entry time (touches before now on the block path are stale), serverResolved = true (a late client
-- request from the blocker's side is already_blocked; the blocker's own client plays its BlockPress), and no `spike`:
-- every client already drew the spike, so the block path is caught up from the drawn ball (BallRenderer, R-072)
-- instead of BlockReveal replaying the spike, and the hitter's swing isn't played twice.
function BallService:SetLateResolvedBlock(blockTraj: Trajectory, blocker: number)
	setState(blockTraj, "Block", blocker, blockTraj.t0, GameClock.now(), blockTraj.t0, nil, true, nil)
	BallService.Changed:Fire("Block", blocker, false)
end

-- R-038 (A-110 §1): a Stillpoint freeze that started `d` game seconds after the hitter's press re-issues the live path
-- `d` later (TechniqueMath.shiftTrajectory), so the held ball is where the hitter pressed. Same kind, toucher and serve
-- flag; no touch counted (Changed doesn't fire), no requestTime (clients take it like a bounce / drop, no contact
-- effects), not a server-resolved block event; touchTime and issuedAt move with it. Broadcast. Returns the live
-- trajectory afterwards (the same one when d <= 0), nil without a live ball.
function BallService:Retime(d: number): Trajectory?
	local state = current
	if not state or state.landed then
		return nil
	end
	local shifted = TechniqueMath.shiftTrajectory(state.traj, d)
	if shifted == state.traj then
		return shifted
	end
	current = {
		traj = shifted,
		plan = BallSim.plan(shifted),
		kind = state.kind,
		toucher = state.toucher,
		landed = false,
		touchTime = state.touchTime + d,
		issuedAt = state.issuedAt + d,
		requestTime = nil,
		serve = state.serve,
		spikeLostBy = state.spikeLostBy,
	}
	broadcast()
	return shifted
end

-- Remove the ball (clients hide it).
function BallService:Clear()
	replacing()
	current = nil
	broadcast()
end

-- T-086: where the server's ball is now (nil = no ball): on its trajectory, held at the planned landing point after it.
-- ReplayService's check track.
function BallService:GetPosition(): Vector3?
	local state = current
	if not state then
		return nil
	end
	return Trajectory.positionAt(state.traj, math.min(GameClock.now(), state.plan.landTime))
end

function BallService:GetTrajectory(): Trajectory?
	return if current then current.traj else nil
end

-- T-015: the current trajectory while the ball is still in play (nil when there is no ball or it has landed /
-- faulted), plus its planned landing time and (R-004) the server time it became authoritative.
function BallService:GetLiveTrajectory(): (Trajectory?, number?, number?)
	local state, endTime = viewed()
	if not state or state.landed then
		return nil, nil, nil
	end
	-- T-268 T2: an older path of the chain ends at the event that replaced it
	local landTime = if endTime then math.min(state.plan.landTime, endTime) else state.plan.landTime
	return state.traj, landTime, state.issuedAt
end

-- T-268 T2: TouchService judges one request at rewound time `t` (nil = done): until cleared, the live readers
-- (GetLiveTrajectory / GetLiveTouch / GetSpikeLost / IsServerResolved) return the path that was live at t, and a
-- SetTrajectory from that request undoes the net / tape / antenna events after it.
-- R-241 item 2: the view belongs to the calling thread (nil t clears both).
function BallService:ViewAt(t: number?)
	viewT = t
	viewThread = if t ~= nil then coroutine.running() else nil
end

-- R-241 item 1 (the Stillpoint activation, TechniqueService.startFreeze, before it reads the live path): if the path
-- live at the press `t` is an older one of the chain (a net / tape / antenna event since t, within Net.MaxRewind),
-- make it the live path again: the events since are undone (log line), a held antenna fault never fires, and it is
-- broadcast like a bounce (no requestTime: no contact effects; Retime re-issues it right after). Otherwise a no-op.
-- Returns whether it reverted.
-- R-242: `now` = the game time startFreeze planned with (RevertTarget's), so a freeze started in between (which may
-- shift GameClock.now() by its lead) can't change pathIndexAt's answer; nil = GameClock.now().
function BallService:RevertTo(t: number, now: number?): boolean
	local live = current
	local target, endTime = BallChain.revertTarget(live, t, now or GameClock.now())
	if not live or not target then
		return false
	end
	print(
		string.format(
			"[NET] Stillpoint at t %.3f before the %s at %.3f: event undone (T-268 T2)",
			t,
			BallChain.undoneWhat(live),
			endTime or 0
		)
	)
	current = BallChain.revert(live, target)
	target.requestTime = nil
	broadcast()
	return true
end

-- R-242: the read half of RevertTo, nothing changes: the trajectory RevertTo(t, now) would make live (nil = it would be a
-- no-op). startFreeze reads it before GameClock.freeze can refuse, and commits with RevertTo only after.
function BallService:RevertTarget(t: number, now: number): Trajectory?
	local target = BallChain.revertTarget(current, t, now)
	return if target and not target.landed then target.traj else nil
end

-- T-023: the touch kind and toucher (UserId, nil for launches) of the live trajectory; nil when no ball is in play.
-- Net bounces keep the kind of the touch that sent the ball (a spike off the net is still a Spike).
function BallService:GetLiveTouch(): (Types.TouchKind?, number?)
	local state = viewed()
	if not state or state.landed then
		return nil, nil
	end
	return state.kind, state.toucher
end

-- T-268 T6: is the live trajectory its toucher's own requested touch (a player request answered with a requestTime,
-- not a server-resolved block)? His client predicted it and drew it from its t0 (TouchMath.issuedFor).
function BallService:IsLiveOwnRequest(): boolean
	local state = viewed()
	return state ~= nil and not state.landed and state.requestTime ~= nil and state.serverResolved ~= true
end

-- T-089: is the live trajectory a Block the server resolved on the hitter's rewound path (SetResolvedBlock)?
function BallService:IsServerResolved(): boolean
	local state = viewed()
	return state ~= nil and not state.landed and state.serverResolved == true
end

-- T-067: mark the current trajectory (a Stillpoint timeout drop) as lost by this player: TouchService rejects their
-- Spike / Feint on it ("spike_lost"). Cleared by the next trajectory.
function BallService:SetSpikeLost(userId: number)
	local state = current
	if state then
		state.spikeLostBy = userId
	end
end

-- T-067: the UserId whose Stillpoint spike was lost on the live trajectory, nil otherwise.
function BallService:GetSpikeLost(): number?
	local state = viewed()
	return if state and not state.landed then state.spikeLostBy else nil
end

-- Debug (server only, for MCP execute_luau / tests): launch from p0 with v0 starting now. `kind` (default "Serve")
-- picks the ball feel (gravity + drag, Config.BallFeel, T-016) and is broadcast as the touch kind.
function BallService:DebugLaunch(p0: Vector3, v0: Vector3, curves: { Types.Curve }?, kind: Types.TouchKind?)
	local launchKind: Types.TouchKind = kind or "Serve"
	local g, k = BallSim.feelFor(launchKind)
	local traj = Trajectory.new(p0, v0, GameClock.now(), curves, g, k)
	print(
		string.format(
			"[NET] DebugLaunch %s g=%.1f drag=%.2f p0=(%.2f, %.2f, %.2f) v0=(%.2f, %.2f, %.2f)",
			launchKind,
			g,
			k,
			p0.X,
			p0.Y,
			p0.Z,
			v0.X,
			v0.Y,
			v0.Z
		)
	)
	BallService:SetTrajectory(traj, launchKind)
end

local function step()
	local state = current
	if state and state.pendingLanded and BallSim.landingFinal(state.eventTime :: number, GameClock.now()) then
		firePending(state) -- T-268 T2: the antenna fault is final
	end
	if not state or state.landed then
		return
	end
	local now = GameClock.now()
	local plan = state.plan

	local netTime = plan.netTime
	if netTime and now >= netTime then
		local netPos = plan.netPos :: Vector3
		print(
			string.format(
				"[NET] Ball hit the net at (%.2f, %.2f, %.2f), %.3f s after touch",
				netPos.X,
				netPos.Y,
				netPos.Z,
				netTime - state.touchTime
			)
		)
		setState(
			BallSim.netBounce(state.traj, netTime),
			state.kind,
			state.toucher,
			state.touchTime,
			netTime,
			nil,
			state.serve,
			nil,
			nil,
			nil,
			nil,
			{ prior = state, eventTime = netTime } -- T-268 T2, linked before the broadcast (R-243)
		)
		return
	end

	local tapeTime = plan.tapeTime
	if tapeTime and now >= tapeTime then
		local tapePos = plan.tapePos :: Vector3
		print(
			string.format(
				"[NET] Ball tape at (%.2f, %.2f, %.2f), %.3f s after touch",
				tapePos.X,
				tapePos.Y,
				tapePos.Z,
				tapeTime - state.touchTime
			)
		)
		local old = state.traj
		setState(
			BallSim.tapeDeflect(state.traj, tapeTime),
			state.kind,
			state.toucher,
			state.touchTime,
			tapeTime,
			nil,
			state.serve,
			nil,
			nil,
			nil,
			nil,
			{ prior = state, eventTime = tapeTime } -- T-268 T2, linked before the broadcast (R-243)
		)
		local live = current
		if live then
			BallService.Taped:Fire(old, live.traj)
		end
		return
	end

	local faultTime = plan.faultTime
	if faultTime and now >= faultTime then
		fault(
			state,
			plan.faultPos :: Vector3,
			(plan.faultReason :: BallSim.FaultReason) :: LandedReason,
			faultTime
		)
		return
	end

	if now >= plan.landTime then
		-- R-003: landing grace; no out-of-bounds check meanwhile (the ball is resting at landPos).
		if BallSim.landingFinal(plan.landTime, now) then
			land(state, plan.landPos, Court.isIn(plan.landPos), plan.landTime)
		end
		return
	end

	local pos = Trajectory.positionAt(state.traj, now)
	if Court.isOutOfBounds(pos) then
		land(state, pos, false, now)
	end
end

function BallService:Init()
	remote = Net.BallTrajectory()
end

function BallService:Start()
	-- Late joiners get the current ball. Remote events queue on the client until its listener connects.
	Players.PlayerAdded:Connect(function(player: Player)
		local state = current
		if state then
			remote:FireClient(player, toPayload(state))
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		FeedbackMath.forgetMash(mashBook, player.UserId) -- T-203 item 3: a rejoin starts clean
	end)
	RunService.Heartbeat:Connect(PerfProbe.wrap("BallService.step", step))

	if DebugGate.on() then -- Studio, or an engine-test task (T-114 part 2)
		local folder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
		folder.Name = "NetDebug"
		folder.Parent = ServerStorage
		local launch = Instance.new("BindableFunction")
		launch.Name = "BallDebugLaunch"
		launch.OnInvoke = function(p0: Vector3, v0: Vector3, curves: { Types.Curve }?, kind: string?)
			assert(
				typeof(p0) == "Vector3" and typeof(v0) == "Vector3",
				"BallDebugLaunch(p0: Vector3, v0: Vector3, curves?, kind?)"
			)
			assert(
				kind == nil or (Config.BallFeel :: any)[kind] ~= nil and kind ~= "Default",
				"BallDebugLaunch: unknown kind"
			)
			BallService:DebugLaunch(p0, v0, curves, kind :: Types.TouchKind?)
		end
		launch.Parent = folder
	end
end

return BallService
