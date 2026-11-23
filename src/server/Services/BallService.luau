--!strict
-- BallService: authoritative ball (T-006, ARCHITECTURE 3).
--
-- Holds the current Trajectory and broadcasts it via Net.BallTrajectory only when it changes (never per frame).
-- Collisions are planned analytically once per trajectory (BallSim.plan); Heartbeat only compares the server
-- clock against the planned times, plus an out-of-bounds check on the current position.
--
--   net hit   -> new trajectory from the hit point (BallSim.netBounce), broadcast
--   floor     -> "[NET] Ball landed IN|OUT side A|B", BallService.Landed:Fire(pos, isIn, side); ball rests there
--   far out   -> (court + Config.Court.OutMargin) same as floor with isIn = false
--
-- After landing the trajectory is kept (clients clamp it to the landing point), so the ball stays visible on
-- the floor until something calls BallService:Clear() or sets a new trajectory.
-- Payload nil on Net.BallTrajectory = no ball (clients hide it).
--
-- Debug bridge (Studio only): Studio MCP `execute_luau` runs in its own Luau VM, where `require` returns a fresh,
-- un-Init'ed copy of this module. So in Studio, Start() also creates ServerStorage.NetDebug.BallDebugLaunch
-- (BindableFunction: (p0, v0, curves?) -> ()) that forwards to the live BallService:DebugLaunch. Instances are
-- shared across VMs. Usage: game.ServerStorage.NetDebug.BallDebugLaunch:Invoke(Vector3.new(...), Vector3.new(...))

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local BallSim = require(ReplicatedStorage.Shared.BallSim)
local Court = require(ReplicatedStorage.Shared.Court)
local Net = require(ReplicatedStorage.Shared.Net)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Types = require(ReplicatedStorage.Shared.Types)

type Trajectory = Trajectory.Trajectory

type BallState = {
	traj: Trajectory,
	plan: BallSim.Plan,
	kind: Types.TouchKind,
	toucher: number?,
	landed: boolean,
	touchTime: number, -- t0 of the last touch/launch; kept across net bounces (for logs)
}

local BallService = {}

-- Server-side event: (pos: Vector3, isIn: boolean, side: "A" | "B"). Fired once per landing.
BallService.Landed = Instance.new("BindableEvent")
BallService.Landed.Name = "BallLanded"

local current: BallState? = nil
local remote: RemoteEvent

local function toPayload(state: BallState): Types.BallTrajectoryPayload
	return {
		p0 = state.traj.p0,
		v0 = state.traj.v0,
		t0 = state.traj.t0,
		curves = state.traj.curves,
		kind = state.kind,
		toucher = state.toucher,
	}
end

local function broadcast()
	remote:FireAllClients(if current then toPayload(current) else nil)
end

local function land(state: BallState, pos: Vector3, isIn: boolean, time: number)
	state.landed = true
	local side = Court.sideOf(pos)
	print(
		string.format(
			"[NET] Ball landed %s side %s at (%.2f, %.2f, %.2f), %.3f s after touch",
			if isIn then "IN" else "OUT",
			side,
			pos.X,
			pos.Y,
			pos.Z,
			time - state.touchTime
		)
	)
	BallService.Landed:Fire(pos, isIn, side)
end

local function setState(traj: Trajectory, kind: Types.TouchKind, toucher: number?, touchTime: number)
	current = {
		traj = traj,
		plan = BallSim.plan(traj),
		kind = kind,
		toucher = toucher,
		landed = false,
		touchTime = touchTime,
	}
	broadcast()
end

-- Replace the ball's trajectory (a new touch) and broadcast it. `kind`/`toucher` are passed through to clients.
function BallService:SetTrajectory(traj: Trajectory, kind: Types.TouchKind, toucher: number?)
	setState(traj, kind, toucher, traj.t0)
end

-- Remove the ball (clients hide it).
function BallService:Clear()
	current = nil
	broadcast()
end

function BallService:GetTrajectory(): Trajectory?
	return if current then current.traj else nil
end

-- Debug (server only, for MCP execute_luau / tests): launch from p0 with v0 starting now.
function BallService:DebugLaunch(p0: Vector3, v0: Vector3, curves: { Types.Curve }?)
	local traj = Trajectory.new(p0, v0, Workspace:GetServerTimeNow(), curves)
	print(
		string.format(
			"[NET] DebugLaunch p0=(%.2f, %.2f, %.2f) v0=(%.2f, %.2f, %.2f)",
			p0.X,
			p0.Y,
			p0.Z,
			v0.X,
			v0.Y,
			v0.Z
		)
	)
	BallService:SetTrajectory(traj, "Serve")
end

local function step()
	local state = current
	if not state or state.landed then
		return
	end
	local now = Workspace:GetServerTimeNow()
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
		setState(BallSim.netBounce(state.traj, netTime), state.kind, state.toucher, state.touchTime)
		return
	end

	if now >= plan.landTime then
		land(state, plan.landPos, Court.isIn(plan.landPos), plan.landTime)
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
	RunService.Heartbeat:Connect(step)

	if RunService:IsStudio() then
		local folder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
		folder.Name = "NetDebug"
		folder.Parent = ServerStorage
		local launch = Instance.new("BindableFunction")
		launch.Name = "BallDebugLaunch"
		launch.OnInvoke = function(p0: Vector3, v0: Vector3, curves: { Types.Curve }?)
			assert(
				typeof(p0) == "Vector3" and typeof(v0) == "Vector3",
				"BallDebugLaunch(p0: Vector3, v0: Vector3)"
			)
			BallService:DebugLaunch(p0, v0, curves)
		end
		launch.Parent = folder
	end
end

return BallService
