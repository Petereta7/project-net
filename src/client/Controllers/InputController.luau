--!strict
-- InputController (T-009): raw input -> Actions (remappable, see shared/Actions).
--
-- The only module that reads UserInputService for actions. Others subscribe:
--     InputController.Changed:Connect(function(action: Actions.Action, isDown: boolean) ... end)
--     InputController:IsDown("Sprint")
-- Changed fires only on real transitions (an action with two bound inputs is down while either is held).
--
-- Move (WASD) is not emitted: Roblox's default PlayerModule keeps driving the Humanoid, and controllers read
-- Humanoid.MoveDirection. Presses are ignored while a TextBox (chat) has focus; releases are always processed so
-- nothing gets stuck down. Everything is released when the window loses focus.
--
-- Debug bridge (Studio only, A-012): ReplicatedStorage.NetDebugClient.InputInject is a client-local BindableEvent
-- (action: string, isDown: boolean) that presses / releases an action as if from a real input, so MCP playtests
-- don't depend on OS window focus. Usage from execute_luau (Client):
--     game.ReplicatedStorage.NetDebugClient.InputInject:Fire("BumpStance", true)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Actions = require(ReplicatedStorage.Shared.Actions)
local Signal = require(ReplicatedStorage.Shared.Signal)

type Action = Actions.Action

-- Binding recorded for debug-injected presses (no real input uses it).
local DEBUG_BINDING: Actions.Binding = Enum.UserInputType.None

local InputController = {}

InputController.Changed = Signal.new() :: Signal.Signal<Action, boolean>

local byKeyCode: { [Enum.KeyCode]: { Action } } = {}
local byInputType: { [Enum.UserInputType]: { Action } } = {}
-- action -> set of inputs currently held for it
local held: { [Action]: { [Actions.Binding]: true } } = {}

local function bind(action: Action, binding: Actions.Binding)
	local map: { [any]: { Action } } = if typeof(binding) == "EnumItem"
			and binding.EnumType == Enum.KeyCode
		then byKeyCode
		else byInputType
	local list = map[binding] or {}
	table.insert(list, action)
	map[binding] = list
end

local function inputOf(input: InputObject): (Actions.Binding?, { Action }?)
	if input.UserInputType == Enum.UserInputType.Keyboard then
		return input.KeyCode, byKeyCode[input.KeyCode]
	end
	return input.UserInputType, byInputType[input.UserInputType]
end

local function setHeld(action: Action, binding: Actions.Binding, down: boolean)
	local set = held[action]
	local wasDown = next(set) ~= nil
	if down then
		set[binding] = true
	else
		set[binding] = nil
	end
	local isDown = next(set) ~= nil
	if isDown ~= wasDown then
		InputController.Changed:Fire(action, isDown)
	end
end

local function releaseAll()
	for action, set in held do
		for binding in set do
			setHeld(action :: Action, binding, false)
		end
	end
end

function InputController:IsDown(action: Action): boolean
	local set = held[action]
	return set ~= nil and next(set) ~= nil
end

function InputController:Init()
	for _, action in Actions.List do
		held[action :: Action] = {}
	end
	for action, bindings in Actions.DefaultBindings do
		for _, binding in bindings do
			bind(action :: Action, binding)
		end
	end
end

function InputController:Start()
	UserInputService.InputBegan:Connect(function(input: InputObject, _gameProcessed: boolean)
		if UserInputService:GetFocusedTextBox() then
			return
		end
		local binding, actions = inputOf(input)
		if binding and actions then
			for _, action: Action in actions :: { Action } do
				setHeld(action, binding, true)
			end
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject, _gameProcessed: boolean)
		local binding, actions = inputOf(input)
		if binding and actions then
			for _, action: Action in actions :: { Action } do
				setHeld(action, binding, false)
			end
		end
	end)
	UserInputService.WindowFocusReleased:Connect(releaseAll)

	if RunService:IsStudio() then
		local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
		folder.Name = "NetDebugClient"
		folder.Parent = ReplicatedStorage
		local inject = Instance.new("BindableEvent")
		inject.Name = "InputInject"
		inject.Event:Connect(function(action: unknown, isDown: unknown)
			if type(action) ~= "string" or held[action :: Action] == nil or type(isDown) ~= "boolean" then
				warn("InputInject(action: Action, isDown: boolean)")
				return
			end
			setHeld(action :: Action, DEBUG_BINDING, isDown)
		end)
		inject.Parent = folder
	end
end

return InputController
