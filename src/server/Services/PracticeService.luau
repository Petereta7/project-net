--!strict
-- PracticeService (T-013): solo practice ball machine (ROADMAP Tier 1). Active while Config.Practice.Enabled.
--
-- T-048 mode "Serve" (key 5): the machine is idle. On entering the mode and Practice.Interval after each serve lands
-- (or after a fault: the foot-fault drop / a missed toss land too), the player is moved to the serve spot
-- (-(Court.halfLength() + Serve.BaselineGap), standing, 0) facing +X and ServeService:GiveBall hands them the ball.
-- Leaving the mode (or another player taking the machine) takes the ball back.
--
-- A player picks a mode with Net.PracticeCommand { mode } (keys 5/6/7/8/9/0, see Actions). The machine then aims at
-- that player (the last one who chose a mode): the first ball goes Config.Practice.StartDelay after the choice, and
-- each next one Config.Practice.Interval after the previous rally ends (BallService.Landed, which also covers net
-- bounces that land, antenna faults and balls touched by the player). "Off" stops it. Launch maths is pure, in
-- PracticeMath; balls are sent with BallService:SetTrajectory(traj, launch.kind) (the touch kind the mode imitates,
-- with its BallFeel gravity + drag, T-016) and logged:
--     [NET] Practice launch Receive p0=(...) v0=(...) target=(...) T=1.20 s
-- The machine itself is a visual-only Part on side B that slides to each launch's Z.
-- T-118: the machine never aims at a spectator (RoleRules.machineTarget: the chooser while it plays, else the
-- earliest-joined Player; nobody = it looks again Practice.Interval later). A serve-holder who starts spectating gives
-- the ball back and the machine picks again.
--
-- Debug bridge (Studio only, see BallService): ServerStorage.NetDebug.PracticeDebug is a BindableFunction
-- (userId: number, mode: string) -> boolean, same effect as that player sending PracticeCommand.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Court = require(ReplicatedStorage.Shared.Court)
local FxStageMath = require(ReplicatedStorage.Shared.FxStageMath)
local Net = require(ReplicatedStorage.Shared.Net)
local PracticeMath = require(ReplicatedStorage.Shared.PracticeMath)
local RoleRules = require(ReplicatedStorage.Shared.RoleRules)
local Signal = require(ReplicatedStorage.Shared.Signal)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local DebugGate = require(script.Parent.Parent.DebugGate)
local BallService = require(script.Parent.BallService)
local OwnerService = require(script.Parent.OwnerService)
local ReplayService = require(script.Parent.ReplayService)
local RoleService = require(script.Parent.RoleService)
local RootReportService = require(script.Parent.RootReportService)
local ServeService = require(script.Parent.ServeService)

type Mode = PracticeMath.Mode

-- Machine visual (not gameplay): a box behind and below the launch point.
local MACHINE_NAME = "PracticeMachine"
local MACHINE_WIDTH = 2 -- studs, X and Z
local MACHINE_GAP_BELOW_LAUNCH = 1 -- studs between the machine top and the launch point
local MACHINE_COLOR = Color3.fromRGB(60, 60, 70)

local PracticeService = {}

-- R-039: fired after every mode change (TechniqueService ends a running Stillpoint freeze on it).
PracticeService.ModeChanged = Signal.new() :: Signal.Signal<string>

local mode: Mode = "Off"
local target: Player? = nil -- the player who chose the mode
local aimed: Player? = nil -- T-118: who the last launch / serve went to (never a spectator)
local nextLaunchAt: number? = nil
local rng = Random.new()
local machine: Part? = nil

local function now(): number
	return GameClock.now()
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function moveMachine(z: number)
	if machine then
		local p = Config.Practice
		local height = p.MachineHeight - MACHINE_GAP_BELOW_LAUNCH
		machine.Position = Vector3.new(p.MachineNetDistance + MACHINE_WIDTH / 2, height / 2, z)
	end
end

-- T-131 slice 2b: put `player`'s character at `pos` (root X / Z; the root height comes from its humanoid) looking
-- along `look` (level), still, with the root reports restarted at the placed root (R-064 / R-175: the client reports the
-- old spot until the move lands) and the client asked to face `look` too (R-043: the client owns its root and keeps its own facing, so the two
-- agree). Returns the root position, or nil when the player has no character.
local function place(player: Player, root: BasePart, pos: Vector3, look: Vector3): Vector3?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid then
		return nil
	end
	local y = Court.FLOOR_Y + humanoid.HipHeight + root.Size.Y / 2
	local at = Vector3.new(pos.X, y, pos.Z)
	local from = root.Position
	character:PivotTo(CFrame.lookAt(at, at + look))
	root.AssemblyLinearVelocity = Vector3.zero
	RootReportService:Placed(player, root.CFrame, now(), from) -- R-175: old-spot reports until the move lands are not failures
	local face: Types.FaceRequestPayload = { look = look }
	Net.FaceRequest():FireClient(player, face)
	return at
end

-- T-048: move `player` to the serve spot of court side `sign` (-1 = side A, the practice side; T-131 slice 2b: +1 =
-- side B, where the humans play after a set swap), facing the net, and hand them the ball.
local function giveServe(player: Player, root: BasePart, sign: number?)
	local s = sign or -1
	local x = s * (Court.halfLength() + Config.Serve.BaselineGap)
	local at = place(player, root, Vector3.new(x, 0, 0), Vector3.new(-s, 0, 0))
	if not at then
		return
	end
	ServeService:GiveBall(player)
	print(
		string.format(
			"[NET] Practice serve: %s holds the ball at (%.2f, %.2f, %.2f)",
			player.Name,
			at.X,
			at.Y,
			at.Z
		)
	)
end

-- T-118: the machine never aims at a spectator: the chooser while it plays, else the earliest-joined Player.
local function aimTarget(): Player?
	local id = RoleRules.machineTarget(if target then target.UserId else nil, RoleService:People())
	return if id then Players:GetPlayerByUserId(id) else nil
end

local function launch()
	if mode == "Off" then
		return
	end
	local player = aimTarget()
	local root = player and rootOf(player)
	if not player or not root then
		-- T-118: nobody to aim at (everyone spectating, or no character yet): look again after the interval
		nextLaunchAt = now() + Tune.get("Practice.Interval")
		return
	end
	aimed = player
	ReplayService:BeginRound({ mode = mode }) -- T-086: a machine launch / practice serve starts a replay round
	if mode == "Serve" then
		giveServe(player, root)
		return
	end
	local l = PracticeMath.launch(mode, root.Position, function()
		return rng:NextNumber()
	end)
	if mode == "Receive" or mode == "Set" then
		moveMachine(l.p0.Z)
	end
	print(
		string.format(
			"[NET] Practice launch %s for %s p0=(%.2f, %.2f, %.2f) v0=(%.2f, %.2f, %.2f) target=(%.2f, %.2f, %.2f) T=%.2f s",
			mode,
			player.Name,
			l.p0.X,
			l.p0.Y,
			l.p0.Z,
			l.v0.X,
			l.v0.Y,
			l.v0.Z,
			l.target.X,
			l.target.Y,
			l.target.Z,
			l.flightTime
		)
	)
	BallService:SetTrajectory(Trajectory.new(l.p0, l.v0, now(), nil, l.gravity, l.drag), l.kind)
end

-- Returns false if the mode is invalid or practice is disabled.
-- T-271 item 3: the vfx lab parks the match (Workspace NetFxLab, Studio / engine test only; FxStageMath.labOn).
local function labParked(): boolean
	return FxStageMath.labOn(DebugGate.on(), nil, Workspace:GetAttribute(FxStageMath.LAB_ATTRIBUTE)) -- the gate, then NetFxLab
end

local function setMode(player: Player, newMode: unknown): boolean
	if not Config.Practice.Enabled or not PracticeMath.isMode(newMode) then
		return false
	end
	if not FxStageMath.parkAllows(labParked(), "machine", newMode :: string) then
		print(`[NET] Practice mode {newMode} refused: the lab parks the match ({FxStageMath.LAB_ATTRIBUTE})`)
		return false
	end
	if target then
		ServeService:TakeBall(target) -- T-048: a mode change ends any held serve
	end
	if aimed and aimed ~= target then
		ServeService:TakeBall(aimed) -- T-118: the serve may have gone to another player
	end
	aimed = nil
	mode = newMode :: Mode
	target = player
	ReplayService:Cut() -- T-086: a mode change ends the round being recorded and closes every replay menu
	ReplayService:ClearAll()
	if mode == "Off" then
		nextLaunchAt = nil
	elseif mode == "Serve" then
		nextLaunchAt = now() -- T-048: the ball at once
	else
		nextLaunchAt = now() + Tune.get("Practice.StartDelay")
	end
	print(string.format("[NET] Practice mode %s (%s)", mode, player.Name))
	Workspace:SetAttribute(PracticeMath.MODE_ATTRIBUTE, mode) -- R-052: server-wide machine mode, the client renders it
	PracticeService.ModeChanged:Fire(mode)
	return true
end

local function onCommand(player: Player, payload: unknown)
	if not OwnerService:IsOwner(player) then
		OwnerService:Reject(player, "PracticeCommand") -- T-118: owner only
		return
	end
	if type(payload) ~= "table" then
		return
	end
	setMode(player, (payload :: { [any]: unknown }).mode)
end

local function step()
	local at = nextLaunchAt
	if at and now() >= at then
		nextLaunchAt = nil
		launch()
	end
end

local function createMachine()
	local part = Instance.new("Part")
	part.Name = MACHINE_NAME
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = MACHINE_COLOR
	part.Size =
		Vector3.new(MACHINE_WIDTH, Config.Practice.MachineHeight - MACHINE_GAP_BELOW_LAUNCH, MACHINE_WIDTH)
	part.Parent = Workspace
	machine = part
	moveMachine(0)
end

-- T-082: BotService stops the machine when bots come on (same as `player` choosing a mode).
function PracticeService:SetMode(player: Player, newMode: Mode): boolean
	return setMode(player, newMode)
end

-- T-082: hand `player` the serve ball at the serve spot of court side `sign` (bots mode: the human's side won the
-- rally; T-131 slice 2b: the humans' side, default -1 = side A).
function PracticeService:GiveServe(player: Player, sign: number?): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	giveServe(player, root, sign)
	return true
end

-- T-131 slice 2b: move `player` to `pos` (X / Z; root height from its humanoid) looking along `look`, still, root
-- reports reset, its client asked to face `look` (BotService: the humans' side swap after a set). false = no character.
function PracticeService:Place(player: Player, pos: Vector3, look: Vector3): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	return place(player, root, pos, look) ~= nil
end

function PracticeService:GetMode(): Mode
	return mode
end

function PracticeService:Init() end

function PracticeService:Start()
	if not Config.Practice.Enabled then
		return
	end
	createMachine()
	Workspace:SetAttribute(PracticeMath.MODE_ATTRIBUTE, mode)
	Net.PracticeCommand().OnServerEvent:Connect(onCommand)
	-- T-271 item 3: the lab attribute set while the machine runs turns it Off.
	Workspace:GetAttributeChangedSignal(FxStageMath.LAB_ATTRIBUTE):Connect(function()
		local who = target
		if labParked() and mode ~= "Off" and who then
			setMode(who, "Off")
		end
	end)
	BallService.Landed.Event:Connect(function()
		if mode ~= "Off" then
			nextLaunchAt = now() + Tune.get("Practice.Interval")
		end
	end)
	-- T-118: the player the machine serves to became a spectator: its ball goes back and the next launch picks again.
	RoleService.RoleChanged:Connect(function(player: Player)
		if mode ~= "Off" and player == aimed and RoleService:IsSpectating(player) then
			ServeService:TakeBall(player)
			aimed = nil
			nextLaunchAt = now() + Tune.get("Practice.StartDelay")
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		if player == aimed then
			aimed = nil
		end
		if player == target then
			mode = "Off"
			target = nil
			nextLaunchAt = nil
			Workspace:SetAttribute(PracticeMath.MODE_ATTRIBUTE, mode)
		end
	end)
	RunService.Heartbeat:Connect(PerfProbe.wrap("PracticeService.step", step))

	if RunService:IsStudio() then
		local folder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
		folder.Name = "NetDebug"
		folder.Parent = ServerStorage
		local bridge = Instance.new("BindableFunction")
		bridge.Name = "PracticeDebug"
		bridge.OnInvoke = function(userId: number, newMode: string): boolean
			local player = Players:GetPlayerByUserId(userId)
			return player ~= nil and setMode(player, newMode)
		end
		bridge.Parent = folder
	end
end

return PracticeService
