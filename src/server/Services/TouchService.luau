--!strict
-- TouchService (T-015, ARCHITECTURE 3.4): validates client touch requests and turns valid ones into trajectories.
--
-- History: every Heartbeat each player's HumanoidRootPart CFrame (and whether the Humanoid is grounded) is appended
-- to a per-player buffer; samples older than Config.Net.HistorySeconds are dropped. Lookups interpolate between the
-- two samples around the requested time (lag compensation).
--
-- Net.TouchRequest { kind, aim, charge, clientTime } (Types.TouchRequestPayload), every field untrusted:
--   * malformed payloads (not a table, wrong types, NaN / inf, zero aim) are dropped silently;
--   * charge is clamped to 0..1, aim normalised, t = TouchMath.rewindTime(clientTime, now)
--     (clamp(clientTime, now - Config.Net.MaxRewind, now));
--   * optional setBack must be a boolean if present (T-018);
--   * kinds "Receive" and "Set" are handled so far (others -> "unsupported_kind").
-- Receive checks, in order (failures -> Net.TouchRejected { kind, clientTime, reason } to that client):
--   no_ball        no ball in play (none, or its landing is final / it faulted, or t is at/after its landing).
--                  R-003: BallService keeps the ball live for Config.Net.LandingGrace after the planned landing, so
--                  a request with t < landTime that arrives a few ms late is still judged against it.
--   stale          the current trajectory started at or after t (another touch / bounce happened since; this is
--                  also what makes the first valid request win within one trajectory)
--   no_character   no character / root part / history
--   not_grounded   the character was in the air at t
--   not_in_stance  the client has not reported bump stance (Net.ActionState.bumpStance)
--   out_of_range   T-021: the ball path over [t - Config.Net.HitSweepTime, t] (not before the trajectory's t0) misses
--                  the receive box of the rewound root CFrame (TouchMath.receiveSweepHit: box x Zone hitbox mult, half-
--                  extents + ball radius + Config.Net.HitTolerance)
-- On success: power = SpendForTouch(ReceiveCost) x Zone power (A-009), AddTouch, yaw = rewound facing, pitch from
-- aim, error drawn in +-TouchMath.receiveMaxErrorDegrees(charge), new trajectory from the *rewound contact* (R-003:
-- p0 = old trajectory at t, t0 = t; clients evaluate it at the current time, so there is no backwards jump),
-- BallService:SetTrajectory(traj, "Receive", userId), and a "[NET] Receive by <name> charge ..." log line.
--
-- Set (T-018, GDD 3.5), on the ground or in the air, no stance: the same no_ball / stale / no_character checks, then
--   out_of_range   R-007: the ball centre's path over [t - Config.Net.HitSweepTime, t] (not before t0) misses the set
--                  box of the rewound root CFrame (TouchMath.setSweepHit: waist-up box x Zone hitbox mult, half-
--                  extents + Config.Net.HitTolerance)
-- On success: power = SpendForTouch(SetCost) x Zone power, AddTouch, TouchMath.buildSet (no random error), log
-- "[NET] Set by <name> ...", BallService:SetTrajectory(traj, "Set", userId).
--
-- Debug bridge (Studio only): ServerStorage.NetDebug.TouchDebugRequest (BindableFunction (userId, payload) -> string)
-- runs the same handler for that player and returns "ok", "ignored" (malformed) or the rejection reason.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local BallSim = require(ReplicatedStorage.Shared.BallSim)
local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Types = require(ReplicatedStorage.Shared.Types)
local BallService = require(script.Parent.BallService)
local PlayerStateService = require(script.Parent.PlayerStateService)

type Sample = {
	time: number,
	cframe: CFrame,
	grounded: boolean,
}

type Request = {
	kind: Types.TouchKind,
	aim: Vector3,
	charge: number,
	clientTime: number,
	setBack: boolean,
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

local history: { [Player]: { Sample } } = {}
local rejectedRemote: RemoteEvent
local rng = Random.new()

local function now(): number
	return Workspace:GetServerTimeNow()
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
	return {
		kind = kind :: Types.TouchKind,
		aim = a.Unit,
		charge = math.clamp(charge, 0, 1),
		clientTime = clientTime,
		setBack = setBack == true,
	}
end

-- Root CFrame + grounded flag at time t, interpolated from the history buffer.
local function sampleAt(player: Player, t: number): Sample?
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
			return { time = t, cframe = a.cframe:Lerp(b.cframe, alpha), grounded = nearest.grounded }
		end
	end
	return buffer[1]
end

local function record()
	local t = now()
	local cutoff = t - Config.Net.HistorySeconds
	for player, buffer in history do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and root:IsA("BasePart") and humanoid then
			local grounded = PlayerStateService:IsGroundedState(humanoid:GetState())
				or humanoid.FloorMaterial ~= Enum.Material.Air
			table.insert(buffer, { time = t, cframe = root.CFrame, grounded = grounded })
		end
		while #buffer > 0 and buffer[1].time < cutoff do
			table.remove(buffer, 1)
		end
	end
end

local function reject(player: Player, request: Request, reason: string): string
	local payload: Types.TouchRejectedPayload = {
		kind = request.kind,
		clientTime = request.clientTime,
		reason = reason,
	}
	rejectedRemote:FireClient(player, payload)
	return reason
end

-- Checks shared by every touch kind: a live ball that can be hit at t, and the rewound character sample.
-- Returns (live trajectory, sample) or (nil, nil, rejection reason).
local function liveBallAndSample(player: Player, t: number): (Trajectory.Trajectory?, Sample?, string?)
	local traj, landTime, issuedAt = BallService:GetLiveTrajectory()
	if not traj or not landTime or not issuedAt then
		return nil, nil, "no_ball"
	end
	local windowReason = TouchMath.touchWindowReason(t, traj.t0, landTime, issuedAt)
	if windowReason then
		return nil, nil, windowReason
	end
	local sample = sampleAt(player, t)
	if not sample then
		return nil, nil, "no_character"
	end
	return traj, sample, nil
end

local function receive(player: Player, request: Request, t: number): string
	local traj, sample, reason = liveBallAndSample(player, t)
	if not traj or not sample then
		return reject(player, request, reason or "no_ball")
	end
	if not sample.grounded then
		return reject(player, request, "not_grounded")
	end
	if not PlayerStateService:IsInBumpStance(player) then
		return reject(player, request, "not_in_stance")
	end
	local zone = PlayerStateService:GetZoneMultipliers(player)
	local hitboxMult = if zone then zone.hitbox else 1
	local look = sample.cframe.LookVector
	local ballBefore = Trajectory.positionAt(traj, math.max(t - Config.Net.HitSweepTime, traj.t0))
	local ballAtT = Trajectory.positionAt(traj, t)
	if
		not TouchMath.receiveSweepHit(ballBefore, ballAtT, sample.cframe, hitboxMult, Config.Net.HitTolerance)
	then
		return reject(player, request, "out_of_range")
	end

	local power = PlayerStateService:SpendForTouch(player, Config.Stamina.ReceiveCost)
		* (if zone then zone.power else 1)
	PlayerStateService:AddTouch(player)
	local maxError = TouchMath.receiveMaxErrorDegrees(request.charge)
	local errorDeg = (rng:NextNumber() * 2 - 1) * maxError
	local pitch = TouchMath.pitchDegrees(request.aim)
	-- R-003: contact = the ball at the rewound time t (t < landTime, so never below the floor). The new path starts
	-- there at t0 = t; clients evaluate it at the current time, as if the hit happened at t. T-017: the same shared
	-- builder predicts this on the hitting client (with error 0).
	local tNow = now()
	local newTraj = TouchMath.buildReceive(traj, t, look, request.aim, errorDeg, power)
	local contact = newTraj.p0
	local _, landPos = Trajectory.landing(newTraj, BallSim.floorContactY())
	print(
		string.format(
			"[NET] Receive by %s charge %.2f power %.2f pitch %.1f error %.1f rewind %.3f s contact (%.2f, %.2f, %.2f) -> lands (%.2f, %.2f, %.2f), %.2f studs",
			player.Name,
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
	BallService:SetTrajectory(newTraj, "Receive", player.UserId, request.clientTime)
	return "ok"
end

local function set(player: Player, request: Request, t: number): string
	local traj, sample, reason = liveBallAndSample(player, t)
	if not traj or not sample then
		return reject(player, request, reason or "no_ball")
	end
	local zone = PlayerStateService:GetZoneMultipliers(player)
	local hitboxMult = if zone then zone.hitbox else 1
	local ballBefore = Trajectory.positionAt(traj, math.max(t - Config.Net.HitSweepTime, traj.t0))
	local ballAtT = Trajectory.positionAt(traj, t)
	if not TouchMath.setSweepHit(ballBefore, ballAtT, sample.cframe, hitboxMult, Config.Net.HitTolerance) then
		return reject(player, request, "out_of_range")
	end

	local power = PlayerStateService:SpendForTouch(player, Config.Stamina.SetCost)
		* (if zone then zone.power else 1)
	PlayerStateService:AddTouch(player)
	local look = sample.cframe.LookVector
	local newTraj = TouchMath.buildSet(traj, t, look, request.aim, request.setBack, power)
	local contact = newTraj.p0
	local target = Trajectory.positionAt(newTraj, t + Config.Set.TravelTime)
	local apex = Trajectory.positionAt(newTraj, Trajectory.apexTime(newTraj))
	print(
		string.format(
			"[NET] Set %s by %s power %.2f pitch %.1f %s rewind %.3f s contact (%.2f, %.2f, %.2f) -> target (%.2f, %.2f, %.2f), %.2f studs, apex y %.2f",
			if request.setBack then "back" else "forward",
			player.Name,
			power,
			TouchMath.pitchDegrees(request.aim),
			if sample.grounded then "ground" else "air",
			now() - t,
			contact.X,
			contact.Y,
			contact.Z,
			target.X,
			target.Y,
			target.Z,
			Vector3.new(target.X - contact.X, 0, target.Z - contact.Z).Magnitude,
			apex.Y
		)
	)
	BallService:SetTrajectory(newTraj, "Set", player.UserId, request.clientTime)
	return "ok"
end

-- Net.TouchRequest handler. Returns a result string for the debug bridge.
local function onTouchRequest(player: Player, payload: unknown): string
	local request = parse(payload)
	if not request then
		return "ignored"
	end
	local t = TouchMath.rewindTime(request.clientTime, now())
	if request.kind == "Receive" then
		return receive(player, request, t)
	elseif request.kind == "Set" then
		return set(player, request, t)
	end
	return reject(player, request, "unsupported_kind")
end

local function addPlayer(player: Player)
	history[player] = history[player] or {}
end

function TouchService:Init()
	rejectedRemote = Net.TouchRejected()
	Net.TouchRequest().OnServerEvent:Connect(function(player: Player, payload: unknown)
		onTouchRequest(player, payload)
	end)
end

function TouchService:Start()
	Players.PlayerAdded:Connect(addPlayer)
	Players.PlayerRemoving:Connect(function(player: Player)
		history[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		addPlayer(player)
	end
	RunService.Heartbeat:Connect(record)

	if RunService:IsStudio() then
		local folder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
		folder.Name = "NetDebug"
		folder.Parent = ServerStorage
		local fn = Instance.new("BindableFunction")
		fn.Name = "TouchDebugRequest"
		fn.OnInvoke = function(userId: number, payload: unknown): string
			local player = Players:GetPlayerByUserId(userId)
			assert(player, `TouchDebugRequest: no player with UserId {userId}`)
			return onTouchRequest(player, payload)
		end
		fn.Parent = folder
	end
end

return TouchService
