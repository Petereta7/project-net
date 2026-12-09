--!strict
-- TechniqueService: technique cooldowns and effects (GDD 3.12). T-067: Stillpoint part 1, the world freeze (GDD 3.12b).
--
-- Net.TechniqueRequest { slot, clientTime, root? } (Types.TechniqueRequestPayload), untrusted: requests closer than
-- Techniques.Stillpoint.RequestInterval (real time) per player are dropped, a non-table / non-number slot is dropped.
-- Then TechniqueMath.stillpointReason, in order:
--   disabled      Config.Techniques.StillpointEnabled is false
--   wrong_slot    slot ~= 1 (Stillpoint is Technique slot 1 for everyone until loadouts exist)
--   frozen        a freeze is already running
--   cooldown      the player's Stillpoint cooldown (game time) isn't over
--   <spike>       TouchService:CheckSpikeContact (the Spike rules at the rewound time: toss rule, no_ball / stale,
--                 root_mismatch, not_airborne, out_of_range, plus own_touch = the live ball is this player's touch)
-- Every request gets Net.TechniqueResult { technique = "Stillpoint", result, cooldownLeft, clientTime } (R-038: the request's
-- clientTime echoed, so the hitter's predicted freeze matches the answer to its press) and a server line
-- `[NET] Stillpoint <accepted|rejected reason> (cooldown left x.x s)`.
--
-- Accepted -> freeze (GameClock.freeze): R-038 (A-110 §1) the press was judged at game time t (CheckSpikeContact's
-- clamped clientTime) and arrives at game time gR; d = gR - t (TechniqueMath.freezeShift). The freeze starts now and
-- ends FreezeTime after the press (real untilT = now - d + Stillpoint.FreezeTime), contactPos = the ball at t, and the
-- live path is re-issued d later (BallService:Retime, before Net.Freeze) so the held ball is where the hitter pressed;
-- the freeze records the lead d, so a touch read in [t, gR] answers `frozen`. The ball holds at contactPos (its
-- game time stands still), the cooldown is spent (Stillpoint.Cooldown, or PracticeCooldown while a practice mode is
-- on or the T-068 practice dummies are out), every character root is anchored with its velocities stored, Net.Freeze { active = true, hitterId, contactPos,
-- untilT, pressT = t, shift = d } goes to everyone, `[NET] Stillpoint freeze by <name> at (x, y, z)`.
-- T-268 B2: each player's root is held at his newest RootReport carried to the freeze (holdRoots), not the server's copy.
-- T-268 K3: the clock holds (GameClock.freeze) until holdUntil = untilT + grace, grace = StillpointMath.pickGrace(d, the
-- hitter's RootReportService:Delay, MaxRewind): a pick clicked before the countdown's end (untilT, unchanged in Net.Freeze)
-- still arrives in time across the hitter's uplink. The timeout and "late" are judged at holdUntil.
--
-- Unfreeze (endFreeze): at holdUntil ("timeout") or when the hitter leaves / dies / respawns ("left"): GameClock.unfreeze,
-- every root unanchored with its velocities restored (and network ownership handed back), then the spike is lost: the
-- ball drops straight down from contactPos (BallSim.dropAt at the freeze instant, same kind / toucher, no touch
-- counted) and BallService:SetSpikeLost(hitter) makes TouchService refuse that player's spike on it. Net.Freeze
-- { active = false, reason, duration }, `[NET] Stillpoint unfreeze (<reason>) after x.xxx s`.
-- R-039 (TechniqueMath.freezeExit): the drop / spike lost only happen if the live trajectory is still the frozen one
-- (a ball launched during the freeze isn't touched); a practice mode change (PracticeService.ModeChanged) ends the
-- freeze ("practice"); another player's new character (respawn or join) during the freeze is anchored at once and
-- held with zero velocity until the unfreeze.
--
-- T-068 pick: the freeze payload also carries `side` (X sign of the hitter's court, from its root at the freeze),
-- `power` (1 x its Zone power then) and `gameT` (the held game instant, R-041: defenders' Zone at that time), so the
-- hitter's client builds the same paths for its coverage map.
-- R-048: `defenders` = every other actor (players, BotService bots, practice dummies) with root, facing, velocity,
-- airborne, block box, Zone end and standing height: the map's only defender source. Bots aren't anchored (they pause
-- with game time); at the unfreeze `[NET] Stillpoint bots held: N (max drift d)` (warns if one moved).
-- Net.StillpointPick { target } (untrusted, rate-limited to one per Stillpoint.PickInterval per player):
-- StillpointMath.pickReason (not_frozen, wrong_player, late, malformed / out_of_court, no_path: TouchMath.buildSpikeTo
-- from the held contact). Invalid -> `[NET] Stillpoint pick rejected <reason>` and ignored (the timer keeps running).
-- Valid -> unfreeze ("pick"), then TouchService:StillpointSpike: the ball leaves the contact at the freeze instant as a
-- full-power Spike by the hitter to the target. R-041: every pick that isn't dropped by the rate limit / a non-table
-- payload is answered on Net.TechniqueResult { kind = "pick", result = "picked" | reason }, so the client can re-pick.
-- R-246: a pick's `clientTime` (StillpointMath.pickStamp: finite, clamped to [max(freeze start, now - MaxRewind), now])
-- ends the freeze at the click (GameClock.unfreeze(stamp), Net.Freeze endReal), judges "late" on the click too
-- (stamp >= untilT), and is echoed as the spike's requestTime so the hitter's predicted spike is its answer. Bots and
-- unstamped picks: the freeze ends at receipt, as before.
--
-- T-082 bots: the hitter is an Actor (server/Actor.luau), so a BotService bot's Stillpoint goes through these same
-- handlers (BotService:SetTechniqueHooks; its request and pick arrive through the R-044 virtual-latency queue). Bots
-- always get the real cooldown (TechniqueMath.cooldownForActor), even in practice. A bot hitter that despawns ends the
-- freeze ("left"). At the freeze BotService:OnFreeze(payload) lets a bot hitter build its own map and pick.
--
-- Debug bridge (Studio only): ServerStorage.NetDebug.TechniqueDebugRequest (BindableFunction (userId, payload) -> string)
-- runs the same handler (rate limit included) and returns "accepted", "ignored" or the rejection reason.
-- ServerStorage.NetDebug.StillpointDebugPick (BindableFunction (userId, target: Vector3) -> string) runs the pick
-- handler and returns "picked", "ignored" or the rejection reason.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Actors = require(script.Parent.Parent.Actor)
local BallSim = require(ReplicatedStorage.Shared.BallSim)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local Config = require(ReplicatedStorage.Shared.Config)
local DiveMath = require(ReplicatedStorage.Shared.DiveMath)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Net = require(ReplicatedStorage.Shared.Net)
local TechniqueMath = require(ReplicatedStorage.Shared.TechniqueMath)
local StillpointMath = require(ReplicatedStorage.Shared.StillpointMath)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local BallService = require(script.Parent.BallService)
local BotService = require(script.Parent.BotService)
local DummyService = require(script.Parent.DummyService)
local PlayerStateService = require(script.Parent.PlayerStateService)
local PracticeService = require(script.Parent.PracticeService)
local RecorderService = require(script.Parent.RecorderService)
local ReplayService = require(script.Parent.ReplayService)
local RoleService = require(script.Parent.RoleService)
local RootReportService = require(script.Parent.RootReportService)
local TouchService = require(script.Parent.TouchService)

type HeldRoot = {
	player: Player,
	root: BasePart,
	wasAnchored: boolean,
	velocity: Vector3,
	angular: Vector3,
}

type Actor = Actors.Actor

type FreezeState = {
	hitter: Actor,
	contactPos: Vector3,
	gameT: number, -- the game instant the world holds
	liveNow: number, -- R-251: the game time before the freeze (holdRoots' carry target; a late dive's re-hold reads it)
	pressT: number, -- R-203: the rewound press time (the pick's Zone power and stamina cost read the Zone here)
	untilT: number, -- real server time: the pick deadline (the hitter's countdown end, Net.Freeze untilT)
	grace: number, -- T-268 K3: StillpointMath.pickGrace (the hitter's uplink, <= MaxRewind)
	holdUntil: number, -- T-268 K3: untilT + grace, real: the clock holds and picks are taken until then
	side: number, -- T-068: X sign of the hitter's court
	power: number, -- T-068: the pick's spike power
	traj: Trajectory.Trajectory, -- R-039: the frozen live trajectory (only this one is dropped)
	held: { HeldRoot },
	bots: { [number]: Vector3 }, -- R-048: bot bodies at the freeze (drift check)
	connections: { RBXScriptConnection },
}

local TechniqueService = {}

local readyAt: { [Actor]: number } = {} -- game time the actor's Stillpoint is ready again
local lastRequest: { [Actor]: number } = {} -- real time of the last request (rate limit)
local lastPick: { [Actor]: number } = {} -- T-068: real time of the last pick request (rate limit)
local freeze: FreezeState? = nil
local resultRemote: RemoteEvent
local DUMMY_FOLDER = "NetDummies"
local freezeRemote: RemoteEvent

local function respond(player: Actor, result: string, cooldownLeft: number, clientTime: number?): string
	print(TechniqueMath.readout(result, cooldownLeft) .. ` ({Actors.name(player)})`)
	local payload: Types.TechniqueResultPayload = {
		technique = "Stillpoint",
		result = result,
		cooldownLeft = cooldownLeft,
		clientTime = clientTime, -- R-038: the hitter's prediction matches the answer to its press
	}
	Actors.fireClient(player, resultRemote, payload)
	return result
end

-- R-041: the answer to a pick ("picked" or the rejection reason), so the client can allow another click.
local function answerPick(player: Actor, result: string): string
	local payload: Types.TechniqueResultPayload = {
		technique = "Stillpoint",
		kind = "pick",
		result = result,
		cooldownLeft = TechniqueMath.cooldownLeft(readyAt[player], GameClock.now()),
	}
	Actors.fireClient(player, resultRemote, payload)
	return result
end

local function rootOf(player: Actor): BasePart?
	local character = Actors.character(player)
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- The standing root height and the standing HipHeight (the server's Humanoid keeps the standing HipHeight: the
-- client's dive change doesn't replicate).
local function standingY(model: Model, root: BasePart): (number, number)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local hip = if humanoid then humanoid.HipHeight else 2
	return TouchMath.standingRootY(hip, root.Size.Y / 2), hip
end

-- T-092: a player whose dive is under way at the freeze (`gameT`, DiveMath.busy) and hasn't touched yet carries `dive`
-- (the server's diveAt / diveDir, the root at diveAt: TouchService:DiveStart, the root the lunge check uses); any diver
-- has no receive box and no block box (airborne = true, block = false).
-- R-152: `start` is at the lowered dive root height (DiveMath.diveRootY of the standing `standY` / `hip`): the sample at
-- diveAt is still the standing root (the client lowers HipHeight on that frame), but the real dive box rides the lowered
-- one. (Known residue: the root takes ~0.09 s to fall the 0.8 studs.)
local function playerDive(
	player: Player,
	gameT: number,
	standY: number,
	hip: number
): (boolean, { at: number, dir: Vector3, start: Vector3 }?)
	local diveAt, used, dir = PlayerStateService:GetDive(player)
	if not diveAt or not DiveMath.busy(gameT, diveAt) then
		return false, nil
	end
	if used or not dir then
		return true, nil
	end
	local s = TouchService:DiveStart(player, diveAt)
	if not s then
		return true, nil
	end
	return true, { at = diveAt, dir = dir, start = Vector3.new(s.X, DiveMath.diveRootY(standY, hip), s.Z) }
end

-- T-268 B2: every player's root is anchored where his own client last reported it (TechniqueMath.defenderHold of
-- RootReportService:Latest carried to `liveNow`, the game time before the freeze), not at the server's copy a trip
-- behind: the anchored root is server-owned, so where the server holds it is where that player's own client snaps. No
-- fresh report (or a root someone else had anchored) = held where the server has it. The hitter is moved again to
-- his press anchor right after (anchorHitter).
-- One player's hold (the body of holdRoots, shared with R-251's late-dive re-hold): his newest report carried to
-- `liveNow`, floor-clamped at the root height he really has (R-244: the dive root while his dive is live at liveNow).
-- Returns (the hold CFrame, the velocity he gets back at the unfreeze). R-251 N10b: a lifted hold has no upward
-- velocity, whether it came from the report or from the anchoring reading.
-- R-251 item 3 (A's N12): a diver whose newest report predates his lowering (stamped before diveAt + DiveReportSettle,
-- or no fresh report) is held on the dive's own path (TechniqueMath.diveHoldPath: the lunge trust point, at the dive
-- root, with the lunge velocity). R-251 item 4 (N12b): a grounded, non-diving report is never held above standing.
local function holdOne(h: HeldRoot, liveNow: number): (CFrame, Vector3)
	local p, root = h.player, h.root
	local character = p.Character
	if h.wasAnchored or not character then
		return root.CFrame, h.velocity
	end
	local reported, reportedVel, stamp = RootReportService:Latest(p, liveNow)
	local facing = RootReportService:RootAt(p, liveNow)
	-- R-244: the floor clamp is the root height the player really has: a diver's client lowers HipHeight
	-- (DiveMath.diveRootY), so his report sits 0.8 studs under the standing root.
	local standY, hip = standingY(character, root)
	local diving, dive = playerDive(p, liveNow, standY, hip)
	if dive and TechniqueMath.diveHold(stamp, dive.at, Config.Techniques.Stillpoint.DiveReportSettle) then
		return TechniqueMath.diveHoldPath(root.CFrame, facing, dive.start, dive.dir, liveNow - dive.at)
	end
	local minY = TechniqueMath.holdFloorY(standY, hip, diving)
	local airborne = if diving then nil else RootReportService:FlagsAt(p, liveNow)
	local maxY = TechniqueMath.holdCeilingY(standY, diving, airborne)
	local hold, vel, lifted, capped =
		TechniqueMath.defenderHold(root.CFrame, reported, reportedVel, facing, minY, maxY)
	return hold, vel or TechniqueMath.noRiseAfterLift(h.velocity, lifted or capped)
end

-- T-268 B2: every player's root is anchored where his own client last reported it (TechniqueMath.defenderHold of
-- RootReportService:Latest carried to `liveNow`, the game time before the freeze), not at the server's copy a trip
-- behind: the anchored root is server-owned, so where the server holds it is where that player's own client snaps. No
-- fresh report (or a root someone else had anchored) = held where the server has it. The hitter is moved again to
-- his press anchor right after (anchorHitter).
local function holdRoots(liveNow: number): { HeldRoot }
	local held = {}
	for _, p in Players:GetPlayers() do
		local root = rootOf(p)
		if root then
			local h: HeldRoot = {
				player = p,
				root = root,
				wasAnchored = root.Anchored,
				velocity = root.AssemblyLinearVelocity,
				angular = root.AssemblyAngularVelocity,
			}
			table.insert(held, h)
			root.Anchored = true
			if not h.wasAnchored and p.Character then
				local hold, vel = holdOne(h, liveNow)
				root.CFrame = hold
				h.velocity = vel
			end
		end
	end
	return held
end

-- R-251 N10 (class K): PlayerStateService's late-dive hook. A dive the server accepts during a freeze was pressed before
-- it (the client can't press Dive while frozen), so if it was live at the freeze's instant and arrived after holdRoots
-- clamped that player to his standing root, his hold is re-run with the dive known (holdOne: the dive-root floor), kept
-- only if it is lower (TechniqueMath.lateDiveRehold). The defender map is NOT rebuilt (ruling): the hitter already sees
-- the map the server had at the freeze; a press that arrives later changes the body, not the map.
local function onLateDive(player: Actors.Actor, at: number)
	local state = freeze
	if not state or player == state.hitter or Actors.isBot(player) then
		return
	end
	for _, h in state.held do
		if h.player == player then
			if not h.root.Parent then
				return
			end
			local heldY = h.root.Position.Y
			local hold, vel = holdOne(h, state.liveNow)
			if
				TechniqueMath.lateDiveRehold(
					heldY,
					hold.Position.Y,
					DiveMath.busy(state.liveNow, at),
					h.wasAnchored,
					false
				)
			then
				h.root.CFrame = hold
				h.velocity = vel
				print(
					string.format(
						"[NET] Stillpoint hold re-run for a late dive by %s: y %.2f -> %.2f",
						Actors.name(player),
						heldY,
						hold.Position.Y
					)
				)
			end
			return
		end
	end
end

-- R-038 slice 3 (A-110 §1): the human hitter is held at the root the spike check resolved at the press (where his own
-- client anchored it), with the velocity measured there, not where the server saw him a trip later. Returns the anchor
-- CFrame (Net.Freeze.hitterRoot, other clients blend his body to it), or nil when he isn't held (a bot hitter).
local function anchorHitter(held: { HeldRoot }, hitter: Actor, anchor: CFrame, velocity: Vector3?): CFrame?
	for _, h in held do
		if h.player == hitter then
			h.root.CFrame = anchor
			if velocity then
				h.velocity = velocity
			end
			return anchor
		end
	end
	return nil
end

local function zoneUntilOf(model: Model?): number
	local z = model and model:GetAttribute("NetZoneUntil")
	return if type(z) == "number" then z else 0
end

-- R-042 / R-048: every actor but the hitter as the server holds it at the freeze (Types.FreezeDefender), keyed by
-- tostring(UserId) (string keys replicate as a dictionary): held players (stored velocity, airborne from the root
-- height, block = TouchMath.blockActive of the reported block flag), bots (BotService's body model) and the practice
-- dummies ("dummy:<name>", velocity 0, block = NetDummyBlock). The map and a bot's pick read only this
-- (StillpointMath.defendersFromPayload), so they see exactly the actors the server judges.
local function freezeDefenders(
	hitter: Actor,
	held: { HeldRoot },
	gameT: number
): { [string]: Types.FreezeDefender }
	local out: { [string]: Types.FreezeDefender } = {}
	for _, h in held do
		local character = h.player.Character
		if h.player == hitter or not character then
			continue
		end
		local pos = h.root.Position
		local standY, hip = standingY(character, h.root)
		local airborne = StillpointMath.rootAirborne(pos.Y, standY, Config.Net.AirborneHeightMargin)
		local diving, dive = playerDive(h.player, gameT, standY, hip)
		out[tostring(h.player.UserId)] = {
			pos = pos,
			vel = if h.wasAnchored then Vector3.zero else h.velocity,
			facing = h.root.CFrame.LookVector,
			airborne = airborne or diving,
			block = not diving
				and TouchMath.blockActive(PlayerStateService:IsBlocking(h.player), airborne, pos),
			zoneUntil = zoneUntilOf(character),
			standY = standY,
			dive = dive,
		}
	end
	local hitterKey = tostring(Actors.userId(hitter))
	for key, d in BotService:GetFreezeDefenders() do
		if key ~= hitterKey then -- T-082: a bot hitter isn't its own defender
			out[key] = d
		end
	end
	local dummies = Workspace:FindFirstChild(DUMMY_FOLDER)
	if dummies then
		for _, model in dummies:GetChildren() do
			local root = if model:IsA("Model") then model:FindFirstChild("HumanoidRootPart") else nil
			if root and root:IsA("BasePart") then
				local m = model :: Model
				local standY = (standingY(m, root))
				out["dummy:" .. m.Name] = {
					pos = root.Position,
					vel = Vector3.zero,
					facing = root.CFrame.LookVector,
					airborne = StillpointMath.rootAirborne(
						root.Position.Y,
						standY,
						Config.Net.AirborneHeightMargin
					),
					block = m:GetAttribute("NetDummyBlock") == true,
					zoneUntil = 0,
					standY = standY,
				}
			end
		end
	end
	return out
end

-- R-048: bots pause with game time; warn if one moved while the world was frozen (the map assumed it didn't).
local function checkBotsHeld(before: { [number]: Vector3 })
	local after = BotService:BodySnapshot()
	local n, worst = 0, 0
	for id, p in before do
		local q = after[id]
		if q then
			n += 1
			worst = math.max(worst, (q - p).Magnitude)
		end
	end
	if n > 0 then
		print(string.format("[NET] Stillpoint bots held: %d (max drift %.4f)", n, worst))
		if worst > 1e-4 then
			warn(string.format("[NET] Stillpoint: a bot moved %.4f studs during the freeze", worst))
		end
	end
end

local function releaseRoots(held: { HeldRoot })
	for _, h in held do
		local root = h.root
		if not root.Parent then
			continue
		end
		root.Anchored = h.wasAnchored
		if not h.wasAnchored then
			root.AssemblyLinearVelocity = h.velocity
			root.AssemblyAngularVelocity = h.angular
			-- Anchoring hands a part to the server; give the character back to its player (client-owned physics).
			if h.player.Parent and root:CanSetNetworkOwnership() then
				pcall(function()
					root:SetNetworkOwner(h.player)
				end)
			end
		end
	end
end

-- R-246: a stamped pick (`stamp` = its clamped click time, `requestTime` = its raw clientTime) ends the freeze at the
-- click: game time resumes from there, so at receipt the spike is already as far along as the hitter's client drew it,
-- and the spike broadcast echoes requestTime (the hitter's prediction answer). Unstamped / other exits: now.
local function endFreeze(reason: string, target: Vector3?, stamp: number?, requestTime: number?)
	local state = freeze
	if not state then
		return
	end
	freeze = nil
	for _, c in state.connections do
		c:Disconnect()
	end
	checkBotsHeld(state.bots) -- before game time moves again
	local frozenFor, endReal = GameClock.unfreeze(if reason == "pick" then stamp else nil)
	local duration = frozenFor or 0
	releaseRoots(state.held)
	local picked = false
	local live = BallService:GetLiveTrajectory()
	if reason == "pick" and target and live == state.traj then
		-- T-068: the ball leaves the held contact at the freeze instant (game time resumes there).
		BotService:MarkStillpointPick(true) -- T-094: the pick's flight is not a missed-ball audit
		picked = TouchService:StillpointSpike(
			state.hitter,
			state.contactPos,
			state.gameT,
			target,
			state.side,
			state.power,
			state.pressT,
			requestTime
		) ~= nil
		BotService:MarkStillpointPick(false)
	end
	local exit = TechniqueMath.freezeExit(
		if picked then "pick" elseif reason == "pick" then "timeout" else reason,
		live == state.traj
	)
	if exit.drop then
		-- GDD 3.12b timeout: the spike is lost, the ball just drops from where it is (no hit, no touch counted).
		local kind, toucher = BallService:GetLiveTouch()
		if kind then
			-- R-038 slice 5 (A-112): marked as the freeze's own drop, so clients draw it from contactPos
			BallService:SetTrajectory(
				BallSim.dropAt(state.traj, state.gameT),
				kind :: Types.TouchKind,
				toucher,
				nil,
				nil,
				nil,
				true
			)
		end
	end
	if exit.spikeLost then
		BallService:SetSpikeLost(Actors.userId(state.hitter))
	end
	print(
		string.format(
			"[NET] Stillpoint unfreeze (%s) after %.3f s%s",
			reason,
			duration,
			if stamp and reason == "pick"
				then string.format(
					" (at the click, %.3f s before receipt)",
					GameClock.realNow() - (endReal or 0)
				)
				else ""
		)
	)
	RecorderService:Emit("unfreeze", { bot = Actors.userId(state.hitter), event = reason, picked = picked })
	local payload: Types.FreezePayload = {
		active = false,
		hitterId = Actors.userId(state.hitter),
		contactPos = state.contactPos,
		untilT = state.untilT,
		reason = reason,
		duration = duration,
		endReal = endReal,
	}
	freezeRemote:FireAllClients(payload)
	ReplayService:Freeze(payload)
end

-- R-038 slice 3: the hitter's held root goes to `anchor` (the root resolved at the press) with `anchorVel` stored as
-- the velocity it gets back at the unfreeze; nil = held where it is now (a bot hitter: BotService holds its body).
local function startFreeze(player: Actor, pressT: number, anchor: CFrame?, anchorVel: Vector3?): string?
	-- R-241: the press was judged on the path live at pressT (CheckSpikeContact's view); a net / tape / antenna event
	-- since then is undone, so the freeze holds the ball the hitter pressed on (Retime re-issues that path).
	-- R-242: only read here (RevertTarget); the revert is committed after GameClock.freeze accepts, so a refused
	-- freeze leaves the rally untouched (class D).
	local liveNow = GameClock.now() -- T-268 B2: before the freeze moves game time (the humans' reports carry to it)
	local revertTraj = BallService:RevertTarget(pressT, liveNow)
	local live = revertTraj or BallService:GetLiveTrajectory()
	if not live then
		return "no_ball"
	end
	-- R-038: the freeze ends FreezeTime after the press; the ball holds where it was at the press.
	local shift, untilT = TechniqueMath.freezeShift(
		pressT,
		GameClock.now(),
		GameClock.realNow(),
		Tune.get("Techniques.Stillpoint.FreezeTime"),
		Config.Net.MaxRewind
	)
	-- T-268 K3: the clock holds past the pick deadline by the hitter's uplink (capped at MaxRewind)
	local grace = StillpointMath.pickGrace(
		shift,
		if Actors.isBot(player) then nil else RootReportService:Delay(player),
		Config.Net.MaxRewind
	)
	local holdUntil = untilT + grace
	local ok, why = GameClock.freeze(holdUntil, shift)
	if not ok then
		return why or "frozen"
	end
	if revertTraj then
		BallService:RevertTo(pressT, liveNow) -- R-242: the same now it was planned with
	end
	local gameT = GameClock.now()
	local contactPos = Trajectory.positionAt(live, pressT)
	local traj = BallService:Retime(math.max(0, gameT - pressT)) or live
	local practiceOn = PracticeService:GetMode() ~= "Off" or DummyService:IsOn() or BotService:IsOn()
	local hitterRoot = rootOf(player)
	local hitterCFrame = anchor or (if hitterRoot then hitterRoot.CFrame else nil)
	local side = if hitterCFrame
		then TouchMath.blockerSide(hitterCFrame)
		else (if contactPos.X < 0 then -1 else 1)
	readyAt[player] = gameT
		+ TechniqueMath.cooldownForActor(
			practiceOn,
			Actors.isBot(player),
			Tune.get("Techniques.Stillpoint.Cooldown"),
			Tune.get("Techniques.Stillpoint.PracticeCooldown")
		)
	local state: FreezeState = {
		hitter = player,
		contactPos = contactPos,
		gameT = gameT,
		liveNow = liveNow,
		pressT = pressT,
		untilT = untilT,
		grace = grace,
		holdUntil = holdUntil,
		side = side,
		power = TouchService:StillpointPower(player, pressT), -- R-203: the Zone at the press, not at gameT (arrival)
		traj = traj,
		held = holdRoots(liveNow),
		bots = BotService:BodySnapshot(),
		connections = {},
	}
	freeze = state
	local hitterAnchor = if anchor then anchorHitter(state.held, player, anchor, anchorVel) else nil
	-- Hitter gone / dead / respawned mid-freeze: unfreeze cleanly (timeout path). A bot hitter: Actors.BotRemoving.
	local hitterPlayer = Actors.asPlayer(player)
	if hitterPlayer then
		local character = hitterPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			table.insert(
				state.connections,
				humanoid.Died:Connect(function()
					endFreeze("left")
				end)
			)
		end
		table.insert(
			state.connections,
			hitterPlayer.CharacterRemoving:Connect(function()
				endFreeze("left")
			end)
		)
	end
	print(
		string.format(
			"[NET] Stillpoint freeze by %s at (%.2f, %.2f, %.2f) until +%.2f s (press %.3f s before; pick grace %.3f s)",
			Actors.name(player),
			contactPos.X,
			contactPos.Y,
			contactPos.Z,
			untilT - GameClock.realNow(),
			shift,
			grace
		)
	)
	local payload: Types.FreezePayload = {
		active = true,
		hitterId = Actors.userId(player),
		contactPos = contactPos,
		untilT = untilT,
		side = state.side,
		power = state.power,
		gameT = gameT,
		defenders = freezeDefenders(player, state.held, gameT),
		pressT = pressT,
		shift = shift,
		hitterRoot = hitterAnchor,
	}
	freezeRemote:FireAllClients(payload)
	ReplayService:Freeze(payload)
	RecorderService:Emit("freeze", {
		bot = Actors.userId(player),
		team = RecorderService:TeamOf(Actors.userId(player)),
		contact = contactPos,
	})
	if Actors.isBot(player) then
		BotService:OnFreeze(payload) -- T-082: the bot builds its map and picks (through its latency queue)
	end
	return nil
end

-- R-039: a character added during the freeze (another player's respawn, or a player who joined) is anchored at once
-- and held with zero velocity; the hitter's own respawn already ended the freeze (CharacterRemoving).
local function onCharacterAdded(player: Player, character: Model)
	local state = freeze
	if not state or player == state.hitter then
		return
	end
	local root = character:WaitForChild("HumanoidRootPart", 5)
	if freeze ~= state or not root or not root:IsA("BasePart") or root.Anchored then
		return
	end
	local known = false
	for i = #state.held, 1, -1 do
		if state.held[i].player == player then
			known = true
			table.remove(state.held, i) -- the old character's root (gone)
		end
	end
	if not TechniqueMath.freezeExit(if known then "other_respawn" else "other_join", true).anchorNew then
		return
	end
	table.insert(state.held, {
		player = player,
		root = root,
		wasAnchored = false,
		velocity = Vector3.zero,
		angular = Vector3.zero,
	})
	root.Anchored = true
	print(`[NET] Stillpoint holds {player.Name}'s new character ({if known then "respawn" else "join"})`)
end

local function watchCharacters(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		onCharacterAdded(player, character)
	end)
end

-- Net.TechniqueRequest handler. Returns the result for the debug bridge.
local function onRequest(player: Actor, payload: unknown): string
	local real = GameClock.realNow()
	if TechniqueMath.rateLimited(lastRequest[player], real, Config.Techniques.Stillpoint.RequestInterval) then
		return "ignored"
	end
	lastRequest[player] = real
	if type(payload) ~= "table" then
		return "ignored"
	end
	local slot = (payload :: { [any]: unknown }).slot
	if type(slot) ~= "number" or slot ~= slot then
		return "ignored"
	end
	-- R-038: echoed in the answer (a number only; the request is untrusted and goes back to its own sender)
	local rawTime = (payload :: { [any]: unknown }).clientTime
	local echo: number? = if type(rawTime) == "number" and rawTime == rawTime then rawTime else nil
	if RoleService:Refuse(Actors.asPlayer(player), "TechniqueRequest") then
		return respond(
			player,
			"spectator",
			TechniqueMath.cooldownLeft(readyAt[player], GameClock.now()),
			echo
		) -- T-118
	end
	local left = TechniqueMath.cooldownLeft(readyAt[player], GameClock.now())
	local facts: TechniqueMath.StillpointFacts = {
		enabled = Config.Techniques.StillpointEnabled,
		slot = slot,
		cooldownLeft = left,
		frozen = GameClock.isFrozen(),
		contactReason = nil,
	}
	local pressT: number? = nil
	local anchor: CFrame?, anchorVel: Vector3? = nil, nil
	if TechniqueMath.stillpointReason(facts) == nil then
		local ok, reason, t, root, vel = TouchService:CheckSpikeContact(player, payload)
		facts.contactReason = if ok then nil else (reason or "out_of_range")
		pressT, anchor, anchorVel = t, root, vel
	end
	local result = TechniqueMath.stillpointReason(facts)
	if result then
		return respond(player, result, left, echo)
	end
	local freezeReason = startFreeze(player, pressT or GameClock.now(), anchor, anchorVel)
	if freezeReason then
		return respond(player, freezeReason, left, echo)
	end
	return respond(player, "accepted", TechniqueMath.cooldownLeft(readyAt[player], GameClock.now()), echo)
end

-- T-068: Net.StillpointPick handler. Returns the result for the debug bridge.
local function onPick(player: Actor, payload: unknown): string
	local real = GameClock.realNow()
	if TechniqueMath.rateLimited(lastPick[player], real, Config.Techniques.Stillpoint.PickInterval) then
		return "ignored"
	end
	lastPick[player] = real
	if type(payload) ~= "table" then
		return "ignored"
	end
	if RoleService:Refuse(Actors.asPlayer(player), "StillpointPick") then
		return answerPick(player, "spectator") -- T-118
	end
	local target = (payload :: { [any]: unknown }).target
	local state = freeze
	local side = if state then state.side else -1
	-- R-042 Fix 3: spike to the centre of the cell the point falls in (the coloured cell), not the raw point.
	local snapped, targetReason =
		StillpointMath.pickTarget(target, side, Tune.get("Techniques.Stillpoint.CellSize"))
	-- R-246: the click's time, validated (finite) and clamped to [max(freeze start, now - MaxRewind), now]; nil = unstamped
	local rawTime = (payload :: { [any]: unknown }).clientTime
	local since = if state then GameClock.frozenSince() else nil
	local stamp = if since then StillpointMath.pickStamp(rawTime, since, real, Config.Net.MaxRewind) else nil
	local facts: StillpointMath.PickFacts = {
		frozen = state ~= nil,
		isHitter = state ~= nil and state.hitter == player,
		realNow = real,
		untilT = if state then state.untilT else 0,
		grace = if state then state.grace else 0, -- T-268 K3
		stamp = stamp, -- R-246 item 5
		targetReason = targetReason,
		hasPath = false,
	}
	if state and StillpointMath.pickReason(facts) == "no_path" then
		facts.hasPath = TouchMath.buildSpikeTo(state.contactPos, snapped :: Vector3, state.power, side) ~= nil
	end
	local reason = StillpointMath.pickReason(facts)
	if reason then
		print(`[NET] Stillpoint pick rejected {reason} ({Actors.name(player)})`)
		return answerPick(player, reason)
	end
	local t = snapped :: Vector3
	print(string.format("[NET] Stillpoint pick by %s at (%.2f, %.2f)", Actors.name(player), t.X, t.Z))
	answerPick(player, "picked")
	ReplayService:Pick(player, t)
	endFreeze("pick", t, stamp, if stamp then rawTime :: number else nil)
	return "picked"
end

local function step()
	local state = freeze
	if state and GameClock.realNow() >= state.holdUntil then -- T-268 K3: the same bound as pickReason's "late"
		endFreeze("timeout")
	end
end

-- T-067: the running freeze's hitter and held ball position (nil when not frozen). For part 2 (the pick).
function TechniqueService:GetFreeze(): (Actor?, Vector3?)
	local state = freeze
	if not state then
		return nil, nil
	end
	return state.hitter, state.contactPos
end

function TechniqueService:Init()
	resultRemote = Net.TechniqueResult()
	freezeRemote = Net.Freeze()
	PlayerStateService:SetLateDiveHook(onLateDive) -- R-251: a dive accepted during a freeze re-holds that diver
	Net.TechniqueRequest().OnServerEvent:Connect(function(player: Player, payload: unknown)
		onRequest(player, payload)
	end)
	Net.StillpointPick().OnServerEvent:Connect(function(player: Player, payload: unknown)
		onPick(player, payload)
	end)
	-- T-082: bots reach the same handlers (their messages are delivered by BotService's latency queue).
	BotService:SetTechniqueHooks({
		request = onRequest,
		pick = onPick,
		cooldownLeft = function(bot: Actors.Bot): number
			return TechniqueMath.cooldownLeft(readyAt[bot], GameClock.now())
		end,
		resetCooldown = function(bot: Actors.Bot) -- Studio debug (BotDebug "stillpoint", mode, true)
			readyAt[bot] = nil
		end,
	})
end

function TechniqueService:Start()
	Players.PlayerRemoving:Connect(function(player: Player)
		local state = freeze
		if state and state.hitter == player then
			endFreeze("left")
		end
		readyAt[player] = nil
		lastRequest[player] = nil
		lastPick[player] = nil
	end)
	Players.PlayerAdded:Connect(watchCharacters)
	for _, p in Players:GetPlayers() do
		watchCharacters(p)
	end
	-- R-039: a practice mode change during a freeze ends it (its new ball would otherwise be dropped / held).
	PracticeService.ModeChanged:Connect(function()
		endFreeze("practice")
	end)
	-- T-082: a bot hitter despawning ends its freeze; a removed bot's state goes.
	Actors.BotRemoving:Connect(function(bot: Actors.Bot)
		local state = freeze
		if state and state.hitter == bot then
			endFreeze("left")
		end
		readyAt[bot] = nil
		lastRequest[bot] = nil
		lastPick[bot] = nil
	end)
	RunService.Heartbeat:Connect(PerfProbe.wrap("TechniqueService.step", step))

	if RunService:IsStudio() then
		local folder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
		folder.Name = "NetDebug"
		folder.Parent = ServerStorage
		local fn = Instance.new("BindableFunction")
		fn.Name = "TechniqueDebugRequest"
		fn.OnInvoke = function(userId: number, payload: unknown): string
			local player = Players:GetPlayerByUserId(userId)
			assert(player, `TechniqueDebugRequest: no player with UserId {userId}`)
			return onRequest(player, payload)
		end
		fn.Parent = folder
		local pick = Instance.new("BindableFunction")
		pick.Name = "StillpointDebugPick"
		pick.OnInvoke = function(userId: number, target: unknown): string
			local player = Players:GetPlayerByUserId(userId)
			assert(player, `StillpointDebugPick: no player with UserId {userId}`)
			return onPick(player, { target = target })
		end
		pick.Parent = folder
	end
end

return TechniqueService
