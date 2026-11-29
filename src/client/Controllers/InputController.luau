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
-- T-031 menu mode (InputController:SetMenuOpen): while a menu (the live tuning panel) is open, FreeMouse is held by
-- the menu itself (so the camera releases the mouse exactly as when LeftAlt is held) and the touch / jump / dive
-- actions in MENU_BLOCKED are released and their presses ignored (clicks on the panel must not receive / spike).
-- Movement (Humanoid via PlayerModule) and the other actions keep working.
--
-- T-041 bindings: come from ClientSettings ("Bindings", input names) and are re-applied live whenever that setting
-- changes (InputController:SetBindings); held actions of the old bindings are released first. Menu mode is shared:
-- SetMenuOpen(open, owner) keeps one flag per owner ("Tune", "Settings") and the menu counts as open while any is.
-- CaptureNext(callback) hands the next key / mouse-button press to the settings menu instead of the actions
-- (callback(nil) on Esc or when cancelled); while it waits no action presses are processed.
--
-- T-087 replay: SetMenuOpen(true, "Replay") also drops every press except Menu / FreeMouse / TuneMenu / Replay (and
-- releases what is held), because the replay player uses the gameplay keys for playback and the free camera.
--
-- T-067 Stillpoint freeze (GameClock.isFrozen): every press except Menu / FreeMouse / TuneMenu / ShiftLock is dropped;
-- a release of something held from before the freeze is kept back and delivered at the unfreeze (GameClock.Changed).
--
-- Debug bridge (Studio only, A-012): ReplicatedStorage.NetDebugClient.InputInject is a client-local BindableEvent
-- (action: string, isDown: boolean) that presses / releases an action as if from a real input, so MCP playtests
-- don't depend on OS window focus. Usage from execute_luau (Client):
--     game.ReplicatedStorage.NetDebugClient.InputInject:Fire("BumpStance", true)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Actions = require(ReplicatedStorage.Shared.Actions)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local SettingsSchema = require(ReplicatedStorage.Shared.SettingsSchema)
local Signal = require(ReplicatedStorage.Shared.Signal)
local ClientSettings = require(script.Parent.Parent.ClientSettings)

type Action = Actions.Action

-- Binding recorded for debug-injected presses (no real input uses it).
local DEBUG_BINDING: Actions.Binding = Enum.UserInputType.None
-- Binding recorded for FreeMouse while a menu is open (T-031; no real input uses it).
local MENU_BINDING: Actions.Binding = Enum.KeyCode.None
local MENU_BLOCKED: { Action } = { "PrimaryHit", "BumpStance", "SetForward", "SetBackward", "Jump", "Dive" }
local menuOpen = false
-- T-087: while the replay is open (SetMenuOpen(true, "Replay")) every gameplay action is ignored, not only MENU_BLOCKED:
-- the replay owns Space / , / . / [ / ] / arrows / WASD / E / Q / Shift / Ctrl itself. These still work:
local REPLAY_ALLOWED: { [string]: boolean } =
	{ Menu = true, FreeMouse = true, TuneMenu = true, Replay = true }
local menuOwners: { [string]: true } = {}
local capture: ((Actions.Binding?) -> ())? = nil

local InputController = {}

InputController.Changed = Signal.new() :: Signal.Signal<Action, boolean>

local byKeyCode: { [Enum.KeyCode]: { Action } } = {}
local byInputType: { [Enum.UserInputType]: { Action } } = {}
-- action -> set of inputs currently held for it
local held: { [Action]: { [Actions.Binding]: true } } = {}
-- T-067: actions that still work during a Stillpoint freeze (UI only); every other press is dropped while frozen.
local FREEZE_ALLOWED: { [string]: boolean } =
	{ Menu = true, FreeMouse = true, TuneMenu = true, ShiftLock = true, Replay = true, HeatMap = true }
local deferredRelease: { Action } = {}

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
	if down and menuOpen and table.find(MENU_BLOCKED, action) then
		return
	end
	if down and menuOwners.Replay and not REPLAY_ALLOWED[action] then
		return
	end
	local frozen = not FREEZE_ALLOWED[action] and GameClock.isFrozen()
	if down and frozen then
		return -- T-067: a press during a Stillpoint freeze is dropped by design
	end
	local set = held[action]
	local wasDown = next(set) ~= nil
	if down then
		set[binding] = true
	else
		set[binding] = nil
	end
	local isDown = next(set) ~= nil
	if isDown ~= wasDown then
		if frozen then
			if not table.find(deferredRelease, action) then
				-- T-067: delivered at the unfreeze (no lost release, no touch while frozen)
				table.insert(deferredRelease, action)
			end
		else
			InputController.Changed:Fire(action, isDown)
		end
	end
end

-- T-067: at the unfreeze, deliver the releases that happened during the freeze (presses were dropped, so the action
-- is still up).
local function flushDeferred()
	local actions = deferredRelease
	deferredRelease = {}
	for _, action: Action in actions :: { Action } do
		local set = held[action]
		if set and next(set) == nil then
			InputController.Changed:Fire(action, false)
		end
	end
end

local function releaseAll()
	for action, set in held do
		for binding in set do
			if binding ~= MENU_BINDING then
				setHeld(action :: Action, binding, false)
			end
		end
	end
end

function InputController:IsDown(action: Action): boolean
	local set = held[action]
	return set ~= nil and next(set) ~= nil
end

-- T-031 / T-041: open / close menu mode for one owner (see the header).
function InputController:SetMenuOpen(open: boolean, owner: string?)
	if open then
		menuOwners[owner or "Menu"] = true
	else
		menuOwners[owner or "Menu"] = nil
	end
	if menuOwners.Replay then
		-- T-087: release every held gameplay action (a sprint / charge held into the replay must not stay down)
		for action, set in held do
			if not REPLAY_ALLOWED[action] then
				for binding in set do
					if binding ~= MENU_BINDING then
						setHeld(action :: Action, binding, false)
					end
				end
			end
		end
	end
	open = next(menuOwners) ~= nil
	if open == menuOpen then
		return
	end
	menuOpen = open
	if open then
		for action, set in held do
			if table.find(MENU_BLOCKED, action) then
				for binding in set do
					setHeld(action :: Action, binding, false)
				end
			end
		end
	end
	setHeld("FreeMouse", MENU_BINDING, open)
end

function InputController:IsMenuOpen(): boolean
	return menuOpen
end

-- T-041: replace every binding (action -> input names; unknown names are skipped). Held inputs are released first.
function InputController:SetBindings(bindings: SettingsSchema.Bindings)
	for action, set in held do
		for binding in set do
			if binding ~= MENU_BINDING and (binding :: any) ~= DEBUG_BINDING then
				setHeld(action :: Action, binding, false)
			end
		end
	end
	table.clear(byKeyCode)
	table.clear(byInputType)
	for action, names in bindings do
		if held[action :: Action] == nil then
			continue
		end
		for _, name in names do
			local binding = SettingsSchema.toBinding(name)
			if binding then
				bind(action :: Action, binding)
			end
		end
	end
end

-- T-041: the next key / mouse-button press goes to callback (nil = Esc / cancelled) instead of the actions.
function InputController:CaptureNext(callback: (Actions.Binding?) -> ())
	local previous = capture
	capture = callback
	if previous then
		previous(nil)
	end
end

function InputController:CancelCapture()
	local previous = capture
	capture = nil
	if previous then
		previous(nil)
	end
end

function InputController:IsCapturing(): boolean
	return capture ~= nil
end

function InputController:Init()
	for _, action in Actions.List do
		held[action :: Action] = {}
	end
	InputController:SetBindings(ClientSettings.bindings())
	ClientSettings.Changed:Connect(function(key: string)
		if key == "Bindings" then
			InputController:SetBindings(ClientSettings.bindings())
		end
	end)
end

function InputController:Start()
	UserInputService.InputBegan:Connect(function(input: InputObject, _gameProcessed: boolean)
		if UserInputService:GetFocusedTextBox() then
			return
		end
		local callback = capture
		if callback then
			local t = input.UserInputType
			if t == Enum.UserInputType.Keyboard then
				capture = nil
				callback(if input.KeyCode == Enum.KeyCode.Escape then nil else input.KeyCode)
			elseif
				t == Enum.UserInputType.MouseButton1
				or t == Enum.UserInputType.MouseButton2
				or t == Enum.UserInputType.MouseButton3
			then
				capture = nil
				callback(t)
			end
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
	GameClock.Changed:Connect(function(frozen: boolean)
		if not frozen then
			flushDeferred()
		end
	end)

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
