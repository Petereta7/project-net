--!strict
-- AutopilotController (T-117 part 2 slice 2; Studio only): plays the bot brain's task for the local player's slot
-- through the same input path as real keys, at human timing.
--
-- BotService sends the task on the debug remote ReplicatedStorage.NetDebugRemote.AutopilotTask (BotDebug "autopilot",
-- userId, true; the remote exists only with the server's debug bridges). Each task becomes a key schedule
-- (Autopilot.presses) merged into the one being played (Autopilot.switch: held keys keep their release, a missed press
-- is not made up late). Every frame (just after Roblox's control module at Input priority, before the controllers read
-- their inputs):
--   * the due presses (Autopilot.due: never before their instant) fire NetDebugClient.InputInject, so InputLogic,
--     ActionController / CharacterController and the server's touch checks see exactly what a person's keys produce;
--   * the character walks with Humanoid:Move toward the task's goal at the bot's own pace (Autopilot.move; Sprint is
--     held through InputInject when the bot would sprint, unless the schedule itself owns Sprint);
--   * the harness look (NetDebugClient.CameraLook: the look the game reads for facing / every aim while locked, T-117
--     part 1) is Autopilot.lookAt.
-- It runs only while the T-107 input lock is on (standing rule 8: the human's real input never reaches a test). A task
-- that arrives unlocked is refused with a warning; the lock going off, `false` on the remote, a respawn or the
-- character going away stops it: every injected key it holds is released and the move input set to zero.
-- R-126: it also plays only while the local role (RoleRules, the NetRole attribute) is Player: a task that arrives for a
-- Spectator is refused, and the role leaving Player stops it on the next frame even before the server's `false`
-- (Autopilot.clientStop).
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.AutopilotDebug BindableFunction () -> { active, kind,
-- tasks, refused, skipped, pending, held: { string } }.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Autopilot = require(ReplicatedStorage.Shared.Autopilot)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local Config = require(ReplicatedStorage.Shared.Config)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local RoleRules = require(ReplicatedStorage.Shared.RoleRules)
local CharacterController = require(script.Parent.CharacterController)
local InputController = require(script.Parent.InputController)

local AutopilotController = {}

local player = Players.LocalPlayer

type Task = Autopilot.Task

local current: Task? = nil
local presses: { Autopilot.Press } = {}
local cursor = Autopilot.cursor()
local airSince = false
local held: { [string]: boolean } = {} -- injected keys this controller holds down
local moveSprint = false -- Sprint held for the walk (not by the schedule)
local counts = { tasks = 0, refused = 0, skipped = 0 }

local function inject(action: string, isDown: boolean)
	local folder = ReplicatedStorage:FindFirstChild("NetDebugClient")
	local event = folder and folder:FindFirstChild("InputInject")
	if event and event:IsA("BindableEvent") then
		event:Fire(action, isDown)
	end
	if isDown then
		held[action] = true
	else
		held[action] = nil
	end
end

local function localRole(): string
	return RoleRules.roleOf(player:GetAttribute(RoleRules.ATTRIBUTE))
end

local function humanoidOf(): (Humanoid?, BasePart?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return humanoid, if root and root:IsA("BasePart") then root else nil
end

-- Let go of everything and stand still (any exit).
local function stop(reason: string)
	if current == nil and next(held) == nil then
		return
	end
	for _, p in Autopilot.releases(held, GameClock.now()) do
		inject(p.action, false)
	end
	moveSprint = false
	current, presses, cursor, airSince = nil, {}, Autopilot.cursor(), false
	local humanoid = humanoidOf()
	if humanoid then
		humanoid:Move(Vector3.zero, false)
	end
	print(string.format("[NET] Autopilot stopped (%s) (T-117)", reason))
end

-- Whether the schedule presses Sprint itself (a running take-off): then the walk's sprint stays off it.
local function scheduleOwnsSprint(): boolean
	if held.Sprint and not moveSprint then
		return true
	end
	for i = cursor.next, #presses do
		if presses[i].action == "Sprint" then
			return true
		end
	end
	return false
end

local function onTask(payload: unknown)
	if payload == false then
		stop("off")
		return
	end
	local task, why = Autopilot.decode(payload)
	if not task then
		counts.refused += 1
		warn(`[NET] Autopilot: refused task ({why})`)
		return
	end
	local blocked = Autopilot.clientStop(InputController:IsInputLocked(), localRole(), true)
	if blocked == "input lock off" then
		counts.refused += 1
		warn("[NET] Autopilot: the input lock is off; turn it on first (T-107, standing rule 8)")
		return
	elseif blocked then
		counts.refused += 1
		warn(`[NET] Autopilot: refused task ({blocked}) (R-126)`)
		return
	end
	if moveSprint then -- the walk's Sprint goes back to the walk rule on the next frame
		inject("Sprint", false)
		moveSprint = false
	end
	local now = GameClock.now()
	local merged, skipped =
		Autopilot.switch(presses, cursor, Autopilot.presses(task, Autopilot.timing()), now)
	presses, cursor, current = merged, Autopilot.cursor(), task
	counts.tasks += 1
	counts.skipped += skipped
end

local function step(dt: number)
	local task = current
	if task == nil then
		return
	end
	local humanoid, root = humanoidOf()
	local why = Autopilot.clientStop(
		InputController:IsInputLocked(),
		localRole(),
		humanoid ~= nil and root ~= nil and humanoid.Health > 0
	)
	if why or not humanoid or not root then
		stop(why or "no character")
		return
	end
	local now = GameClock.now()
	local airborne = humanoid.FloorMaterial == Enum.Material.Air
	airSince = Autopilot.airSince(airSince, airborne, presses[cursor.next], now)
	for _, p in Autopilot.due(presses, cursor, now, not airborne, airSince) do
		if p.action == "Sprint" and moveSprint then
			moveSprint = false -- the schedule takes Sprint over from the walk
		end
		inject(p.action, p.isDown)
	end
	-- the look (facing + every aim while locked)
	local look = Autopilot.lookAt(task, now)
	local yaw, pitch = Autopilot.angles(look, Config.Camera.MaxPitch)
	local folder = ReplicatedStorage:FindFirstChild("NetDebugClient")
	local cameraLook = folder and folder:FindFirstChild("CameraLook")
	if cameraLook and cameraLook:IsA("BindableEvent") then
		cameraLook:Fire(yaw, pitch)
	end
	-- the walk
	local dir, sprint = Autopilot.move(
		task,
		root.Position,
		now,
		math.max(dt, 1e-3),
		CharacterController:GetPredictedStamina()
	)
	humanoid:Move(dir, false)
	if not scheduleOwnsSprint() and sprint ~= moveSprint then
		inject("Sprint", sprint)
		moveSprint = sprint
	end
end

-- After Roblox's control module (Enum.RenderPriority.Input), before Camera (the controllers that read input).
AutopilotController.STEP_PRIORITY = Enum.RenderPriority.Input.Value + 1

function AutopilotController:IsActive(): boolean
	return current ~= nil
end

function AutopilotController:Init() end

function AutopilotController:Start()
	if not RunService:IsStudio() then
		return
	end
	-- Studio batch part 2: one step after Input. Roblox's control module (now hidden: StarterPlayer.PlayerModule's
	-- loader, not PlayerScripts) also steps at Input and calls Humanoid:Move(0) every frame while the lock's sink eats the
	-- keys; at the same priority it ran after this step and erased the walk (the autopiloted human never left its spot).
	-- Still before every controller that reads input (Camera + 1 and later).
	RunService:BindToRenderStep(
		"NetAutopilot",
		AutopilotController.STEP_PRIORITY,
		PerfProbe.wrap("AutopilotController.step", step)
	)
	player.CharacterAdded:Connect(function()
		stop("respawn")
	end)
	local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
	folder.Name = "NetDebugClient"
	folder.Parent = ReplicatedStorage
	local fn = Instance.new("BindableFunction")
	fn.Name = "AutopilotDebug"
	fn.OnInvoke = function(): any
		local list: { string } = {}
		for action in held do
			table.insert(list, action)
		end
		table.sort(list)
		return {
			active = current ~= nil,
			kind = current and current.kind,
			tasks = counts.tasks,
			refused = counts.refused,
			skipped = counts.skipped,
			pending = #presses - cursor.next + 1,
			held = list,
		}
	end
	fn.Parent = folder
	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("NetDebugRemote", 30)
		local remote = remotes and remotes:WaitForChild("AutopilotTask", 30)
		if remote and remote:IsA("RemoteEvent") then
			remote.OnClientEvent:Connect(onTask)
		end
	end)
end

return AutopilotController
