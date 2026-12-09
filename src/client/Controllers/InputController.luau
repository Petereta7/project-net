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
-- T-087 replay: SetMenuOpen(true, "Replay") also drops every press except Menu / FreeMouse (and releases what is held),
-- because the replay player uses the gameplay keys for playback and the free camera.
-- T-111 part 2a: SetMenuOpen(true, "HitboxEditor") does the same. T-118: so does SetMenuOpen(true, "Spectator") (a
-- spectator's WASD / Q / E fly the free camera; the server refuses a spectator's actions anyway).
-- T-118 chat-safe: a press is dropped while the player is typing (ChatFocus.typing: a TextBox or the chat bar).
--
-- T-067 Stillpoint freeze (GameClock.isFrozen): every press except Menu / FreeMouse / ShiftLock is dropped;
-- a release of something held from before the freeze is kept back and delivered at the unfreeze (GameClock.Changed).
--
-- R-115 forced releases: a release InputController makes itself (SetMenuOpen's exclusive-owner / MENU_BLOCKED release,
-- releaseAll on a window focus loss or the input lock, SetBindings) fires Changed with a third argument "forced"; a
-- real key-up fires none. ActionController then cancels the charges instead of swinging / receiving / setting
-- (InputLogic.onEvent). A release held back by a freeze keeps its kind: a real key-up during the freeze is delivered
-- as a real release at the unfreeze (T-067), a forced one as forced.
--
-- R-159: a real press of Jump / Dive / ShiftLock / PrimaryHit / SetForward / SetBackward / BumpStance dropped by a gate
-- prints `[NET] press dropped: <action> by <reason>` (InputGate.dropReason: locked / typing / coreMenu / gui /
-- menu:<owners> / frozen) once per (action, reason) change; frozen drops once per freeze. Injected presses never print.
--
-- Debug bridge (Studio only, A-012): ReplicatedStorage.NetDebugClient.InputInject is a client-local BindableEvent
-- (action: string, isDown: boolean) that presses / releases an action as if from a real input, so MCP playtests
-- don't depend on OS window focus. Usage from execute_luau (Client):
--     game.ReplicatedStorage.NetDebugClient.InputInject:Fire("BumpStance", true)
--
-- T-107 test input lock (Studio only): ReplicatedStorage.NetDebugClient.InputLock BindableFunction
--     InputLock:Invoke(true | false) -> boolean (the new state); InputLock:Invoke() -> the current state.
-- While locked, every real UserInputService event is dropped (shared/InputGate: presses and releases, gameProcessed
-- or not, keys / mouse / gamepad / touch, also the settings key capture), the actions real input held are released at
-- the lock, a window focus loss no longer releases injected holds, PlayerModule's controls are disabled (BlockControls
-- owner "InputLock"), and a banner (T-117: "TEST RUNNING — free camera: WASD / Q / E + mouse") covers the screen and
-- swallows clicks; the keys / mouse then fly only CameraController's free camera. Other
-- controllers that read UserInputService themselves (camera turns / zoom, Stillpoint click, replay keys, menus) check
-- InputController:IsInputLocked(). InputInject still works. Unlock restores everything; the lock is module state, so
-- a new Play always starts unlocked.
--
-- T-220 dive keys: the real presses of Actions.MoveBindings (W / A / S / D) are timed (os.clock) past the same press
-- gates; MoveKeysHeld() hands CharacterController the held ones for DiveMath.keyDirection. A key-up always clears its
-- time; releaseAll (focus loss, Esc menu, input lock) and CharacterAdded clear all four.
--
-- T-109 part 2 block lean: the A / D keys (and the Left / Right arrows, PlayerModule's other strafe keys) are also tracked
-- as "side" holds, no new binding: InputController:IsSideHeld("A" | "D"). ActionController leans the block toward the
-- held side (TouchMath.airLeanTrack; T-259: only while block is held, TouchMath.airLeanKeys). Movement itself stays with PlayerModule (the glide = the normal air control, aimed at walk speed sideways in the air: InputLogic.airSteerSpeed, T-259).
-- Same gates as the actions (InputGate: the lock, chat focus); released with everything else (focus loss, the lock).
-- Harness (Studio, with the lock on): InputInject:Fire("SideA" | "SideD", isDown) holds a side as if A / D were held
-- (the glide still comes from Humanoid:Move, as for every injected movement).

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterPlayer = game:GetService("StarterPlayer")
local UserInputService = game:GetService("UserInputService")

local Actions = require(ReplicatedStorage.Shared.Actions)
local ControlsPath = require(ReplicatedStorage.Shared.ControlsPath)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local InputGate = require(ReplicatedStorage.Shared.InputGate)
local SettingsSchema = require(ReplicatedStorage.Shared.SettingsSchema)
local Signal = require(ReplicatedStorage.Shared.Signal)
local ChatFocus = require(script.Parent.Parent.ChatFocus)
local ClientSettings = require(script.Parent.Parent.ClientSettings)

type Action = Actions.Action
-- R-115: the kind of a release InputController made itself (Changed's third argument).
export type ReleaseTag = "forced"

-- Binding recorded for debug-injected presses (no real input uses it).
local DEBUG_BINDING: Actions.Binding = Enum.UserInputType.None
-- Binding recorded for FreeMouse while a menu is open (T-031; no real input uses it).
local MENU_BINDING: Actions.Binding = Enum.KeyCode.None
local MENU_BLOCKED: { Action } = { "PrimaryHit", "BumpStance", "SetForward", "SetBackward", "Jump", "Dive" }
local menuOpen = false
-- T-087: while the replay is open (SetMenuOpen(true, "Replay")) every gameplay action is ignored, not only MENU_BLOCKED:
-- the replay owns Space / , / . / [ / ] / arrows / WASD / E / Q / Shift / Ctrl itself. These still work:
local REPLAY_ALLOWED: { [string]: boolean } = { Menu = true, FreeMouse = true }
-- T-111 part 2a: the hitbox editor (SetMenuOpen(true, "HitboxEditor")) owns WASD / E / Q / Shift / RMB for its free
-- camera the same way, so every gameplay press is dropped there too, except these. T-118: a spectator
-- (SetMenuOpen(true, "Spectator")) the same way.
local EDITOR_ALLOWED: { [string]: boolean } = { Menu = true, FreeMouse = true }
-- Menu owners that drop every gameplay press except their keep-set.
local EXCLUSIVE_OWNERS: { string } = { "Replay", "HitboxEditor", "Spectator" }
local KEEP_OF: { [string]: { [string]: boolean } } =
	{ Replay = REPLAY_ALLOWED, HitboxEditor = EDITOR_ALLOWED, Spectator = EDITOR_ALLOWED }
local menuOwners: { [string]: true } = {}
local capture: ((Actions.Binding?) -> ())? = nil
-- T-107: the test input lock and the owners that keep PlayerModule's controls disabled ("InputLock", "Replay").
local inputLocked = false
local controlsBlockedBy: { [string]: true } = {}
local lockBanner: ScreenGui? = nil
-- T-117: the lock's viewport is a free camera for the watching human (CameraController).
local LOCK_TEXT = "TEST RUNNING — free camera: WASD / Q / E + mouse"
local LOCK_HINT =
	"hold right mouse to look · Shift = fast · wheel = speed · your input never reaches the game"

local InputController = {}

-- R-115: the third argument is "forced" for a synthetic release (see the header), nil for real input.
InputController.Changed = Signal.new() :: Signal.Signal<Action, boolean, ReleaseTag?>
-- T-107: fires (locked) on every lock change.
InputController.LockChanged = Signal.new() :: Signal.Signal<boolean>

local byKeyCode: { [Enum.KeyCode]: { Action } } = {}
local byInputType: { [Enum.UserInputType]: { Action } } = {}
-- action -> set of inputs currently held for it
local held: { [Action]: { [Actions.Binding]: true } } = {}
-- T-067: actions that still work during a Stillpoint freeze (UI only); every other press is dropped while frozen.
local FREEZE_ALLOWED: { [string]: boolean } = { Menu = true, FreeMouse = true, ShiftLock = true }
local deferredRelease: { Action } = {}
-- R-115: the deferred releases that were forced (delivered forced at the unfreeze).
local deferredForced: { [Action]: true } = {}
-- T-109 part 2: the strafe keys as lean sides, and the inputs holding each side (a KeyCode, or DEBUG_BINDING = injected).
local SIDE_KEYS: { [Enum.KeyCode]: "A" | "D" } = {
	[Enum.KeyCode.A] = "A",
	[Enum.KeyCode.Left] = "A",
	[Enum.KeyCode.D] = "D",
	[Enum.KeyCode.Right] = "D",
}
local INJECT_SIDES: { [string]: "A" | "D" } = { SideA = "A", SideD = "D" }
-- R-159: a real press of one of these, dropped by a gate, prints `[NET] press dropped: <action> by <reason>` once per
-- (action, reason) change (InputGate.newDropLog; frozen drops once per freeze).
local LOGGED_DROPS: { [string]: boolean } = {
	Jump = true,
	Dive = true,
	ShiftLock = true,
	PrimaryHit = true,
	SetForward = true,
	SetBackward = true,
	BumpStance = true,
}
local dropLog = InputGate.newDropLog()

local function noteDrop(action: string, reason: string?, coreMenuOpen: boolean?)
	if not LOGGED_DROPS[action] then
		return
	end
	local line = dropLog.note(action, reason, coreMenuOpen)
	if line then
		print(line)
	end
end
local sideHeld: { [string]: { [Actions.Binding]: true } } = { A = {}, D = {} }
-- T-220: the move keys (Actions.MoveBindings, not literals) -> their direction name, and the os.clock time each held one
-- was pressed (real input only; the dive reads the order through MoveKeysHeld).
local MOVE_KEYS: { [Enum.KeyCode]: string } = {}
for name, key in Actions.MoveBindings :: { [string]: Enum.KeyCode } do
	MOVE_KEYS[key] = name
end
local movePressedAt: { [string]: number } = {}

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

-- T-067: at the unfreeze, deliver the releases that happened during the freeze (presses were dropped, so the action
-- is still up).
local function flushDeferred()
	local actions = deferredRelease
	local forced = deferredForced
	deferredRelease = {}
	deferredForced = {}
	for _, action: Action in actions :: { Action } do
		local set = held[action]
		if set and next(set) == nil then
			InputController.Changed:Fire(action, false, if forced[action] then "forced" else nil) -- R-115
		end
	end
end

-- R-154: the unfreeze flush runs deferred, after every synchronous GameClock.Changed(false) handler, so FreezeController
-- has unanchored the root and restored its velocity before a held-back Jump release reaches CharacterController
-- (ChangeState(Jumping) on an anchored root loses the take-off and spends the charge). This no longer depends on the
-- controllers' start order (init.client.luau sorts by name). A freeze that starts again before the deferred run keeps the
-- releases for its own unfreeze.
local function flushIfThawed()
	if deferredRelease[1] ~= nil and not GameClock.isFrozen() then
		flushDeferred()
	end
end

-- R-115: `forced` = a release InputController makes itself (not a real key-up); Changed carries "forced".
local function setHeld(action: Action, binding: Actions.Binding, down: boolean, forced: boolean?)
	-- R-154: an input between the unfreeze and its deferred flush comes after the held-back releases, never before.
	flushIfThawed()
	local frozen = not FREEZE_ALLOWED[action] and GameClock.isFrozen()
	if down then
		-- the open menus that drop this press: every owner for MENU_BLOCKED, else the exclusive owners without it
		local blockers: { string } = {}
		if menuOpen and table.find(MENU_BLOCKED, action) then
			for owner in menuOwners do
				table.insert(blockers, owner)
			end
		else
			for _, owner in EXCLUSIVE_OWNERS do
				if menuOwners[owner] and not KEEP_OF[owner][action] then
					table.insert(blockers, owner)
				end
			end
		end
		-- T-067: a press during a Stillpoint freeze is dropped by design (after the menus)
		local reason = InputGate.actionDropReason(true, blockers, frozen)
		local real = not forced and (binding :: any) ~= DEBUG_BINDING and (binding :: any) ~= MENU_BINDING
		if real then
			noteDrop(action, reason) -- R-159
		end
		if reason then
			return
		end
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
			if forced then
				deferredForced[action] = true -- R-115
			else
				deferredForced[action] = nil
			end
		else
			InputController.Changed:Fire(action, isDown, if forced and not isDown then "forced" else nil)
		end
	end
end

-- Release what is held (not the menu's FreeMouse). T-107: `realOnly` keeps the harness's injected holds.
local function releaseAll(realOnly: boolean?)
	for action, set in held do
		for binding in set do
			if binding ~= MENU_BINDING and not (realOnly and (binding :: any) == DEBUG_BINDING) then
				setHeld(action :: Action, binding, false, true) -- R-115: forced
			end
		end
	end
	for _, set in sideHeld do -- T-109 part 2: the lean sides too
		for binding in set do
			if not (realOnly and (binding :: any) == DEBUG_BINDING) then
				set[binding] = nil
			end
		end
	end
	table.clear(movePressedAt) -- T-220: focus loss, the Esc menu, the input lock
end

-- T-107: the character's movement controls are enabled only while no owner blocks them. Two layers:
--   1. a ContextActionService binding above every default priority that sinks the movement / jump keys and the
--      PlayerActions, so the control module never sees them. This is the layer that works in Studio: there the
--      PlayerModule isn't a child of PlayerScripts (found in the T-107 Studio row: W walked 24.8 studs with only (2)).
--   2. R-167: ControlsPath.pick: the classic PlayerScripts.PlayerModule:GetControls():Disable() when it exists, else the
--      new PlayerModule's StarterPlayer.PlayerModule.InputContexts.CharacterContext.Enabled = false (Input Action
--      System; probed in Studio: W + Space -> 0.00 studs), else none (warn once: the sink alone holds the character).
-- Injected harness movement (Humanoid:Move / MoveTo from the server or execute_luau) isn't input, so it still works.
local SINK_ACTION = "NetControlsBlocked"
local SINK_PRIORITY = Enum.ContextActionPriority.High.Value + 100
local SINK_INPUTS: { any } = {
	Enum.PlayerActions.CharacterForward,
	Enum.PlayerActions.CharacterBackward,
	Enum.PlayerActions.CharacterLeft,
	Enum.PlayerActions.CharacterRight,
	Enum.PlayerActions.CharacterJump,
	Enum.KeyCode.W,
	Enum.KeyCode.A,
	Enum.KeyCode.S,
	Enum.KeyCode.D,
	Enum.KeyCode.Up,
	Enum.KeyCode.Down,
	Enum.KeyCode.Left,
	Enum.KeyCode.Right,
	Enum.KeyCode.Space,
	Enum.KeyCode.Thumbstick1,
	Enum.KeyCode.ButtonA,
}
local function sink(): Enum.ContextActionResult
	return Enum.ContextActionResult.Sink
end
local contextOwnedOff = false -- R-167: CharacterContext was turned off by applyControls
local controlsPathWarned = false
local function applyControls()
	local enabled = next(controlsBlockedBy) == nil
	pcall(function()
		if enabled then
			ContextActionService:UnbindAction(SINK_ACTION)
		else
			ContextActionService:BindActionAtPriority(
				SINK_ACTION,
				sink,
				false,
				SINK_PRIORITY,
				table.unpack(SINK_INPUTS)
			)
		end
	end)
	local player = Players.LocalPlayer
	local scripts = player and player:FindFirstChildOfClass("PlayerScripts")
	local oldModule = scripts and scripts:FindFirstChild("PlayerModule")
	local newModule = StarterPlayer:FindFirstChild("PlayerModule")
	local contexts = newModule and newModule:FindFirstChild("InputContexts")
	local context = contexts and contexts:FindFirstChild("CharacterContext")
	local pick = ControlsPath.pick({
		old = oldModule ~= nil and oldModule:IsA("ModuleScript"),
		context = context ~= nil and context:IsA("InputContext"),
	})
	if pick.path == "old" then
		pcall(function()
			local controls = (require(oldModule :: ModuleScript) :: any):GetControls()
			if enabled then
				controls:Enable()
			else
				controls:Disable()
			end
		end)
	elseif pick.path == "context" then
		local ctx = context :: InputContext
		local value, owned = ControlsPath.contextEnabled(not enabled, ctx.Enabled, contextOwnedOff)
		contextOwnedOff = owned
		if ctx.Enabled ~= value then
			ctx.Enabled = value
		end
	elseif pick.warn and not enabled and not controlsPathWarned then
		controlsPathWarned = true
		warn(ControlsPath.WARNING)
	end
end

local function setBanner(on: boolean)
	local existing = lockBanner
	if not on then
		lockBanner = nil
		if existing then
			pcall(function()
				existing:Destroy()
			end)
		end
		return
	end
	if existing then
		return
	end
	local ok, gui = pcall(function(): ScreenGui
		local screen = Instance.new("ScreenGui")
		screen.Name = "NetInputLock"
		screen.IgnoreGuiInset = true
		screen.ResetOnSpawn = false
		screen.DisplayOrder = 1000
		-- A full-screen transparent button swallows clicks on the game's GUI (they'd be gameProcessed real input).
		local clickSink = Instance.new("TextButton")
		clickSink.Name = "Sink"
		clickSink.Size = UDim2.fromScale(1, 1)
		clickSink.BackgroundTransparency = 1
		clickSink.AutoButtonColor = false
		clickSink.Text = ""
		clickSink.Active = true
		clickSink.Parent = screen
		local label = Instance.new("TextLabel")
		label.Name = "Banner"
		label.AnchorPoint = Vector2.new(0.5, 0)
		label.Position = UDim2.new(0.5, 0, 0, 48)
		label.Size = UDim2.fromOffset(640, 44)
		label.BackgroundColor3 = Color3.fromRGB(150, 30, 30)
		label.BackgroundTransparency = 0.15
		label.BorderSizePixel = 0
		label.TextColor3 = Color3.new(1, 1, 1)
		label.Font = Enum.Font.GothamBold
		label.TextSize = 22
		label.Text = LOCK_TEXT
		label.Parent = screen
		local hint = Instance.new("TextLabel")
		hint.Name = "Hint"
		hint.AnchorPoint = Vector2.new(0.5, 0)
		hint.Position = UDim2.new(0.5, 0, 0, 94)
		hint.Size = UDim2.fromOffset(620, 22)
		hint.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
		hint.BackgroundTransparency = 0.35
		hint.BorderSizePixel = 0
		hint.TextColor3 = Color3.new(1, 1, 1)
		hint.Font = Enum.Font.Gotham
		hint.TextSize = 14
		hint.Text = LOCK_HINT
		hint.Parent = screen
		screen.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
		return screen
	end)
	if ok then
		lockBanner = gui
	end
end

-- T-107: keep PlayerModule's controls disabled while `blocked` for `owner` (shared by the input lock and the replay).
function InputController:BlockControls(owner: string, blocked: boolean)
	if blocked then
		controlsBlockedBy[owner] = true
	else
		controlsBlockedBy[owner] = nil
	end
	applyControls()
end

-- T-107: the test input lock (see the header). Returns the new state.
function InputController:SetInputLock(on: boolean): boolean
	if on == inputLocked then
		return inputLocked
	end
	inputLocked = on
	if on then
		releaseAll(true)
		local previous = capture
		capture = nil
		if previous then
			pcall(previous, nil)
		end
	end
	InputController:BlockControls("InputLock", on)
	setBanner(on)
	InputController.LockChanged:Fire(on)
	return inputLocked
end

function InputController:IsInputLocked(): boolean
	return inputLocked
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
	local keep: { [string]: boolean }? = nil
	for _, name in EXCLUSIVE_OWNERS do
		if menuOwners[name] then
			keep = KEEP_OF[name]
			break
		end
	end
	if keep then
		-- T-087: release every held gameplay action (a sprint / charge held into the replay must not stay down);
		-- T-111 part 2a: the same for the hitbox editor.
		for action, set in held do
			if not keep[action] then
				for binding in set do
					if binding ~= MENU_BINDING then
						setHeld(action :: Action, binding, false, true) -- R-115: forced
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
					setHeld(action :: Action, binding, false, true) -- R-115: forced
				end
			end
		end
	end
	setHeld("FreeMouse", MENU_BINDING, open)
end

-- T-109 part 2: is the lean side "A" (A / Left) or "D" (D / Right) held (real key or injected)?
function InputController:IsSideHeld(side: "A" | "D"): boolean
	return next(sideHeld[side]) ~= nil
end

-- T-220: the held move keys' press times (os.clock; nil = up), a copy. Real presses only (chat typing, gameProcessed and
-- the other press gates drop them); cleared by a release, a focus loss / the Esc menu / the input lock (releaseAll)
-- and a new character.
function InputController:MoveKeysHeld(): { Forward: number?, Backward: number?, Left: number?, Right: number? }
	return {
		Forward = movePressedAt.Forward,
		Backward = movePressedAt.Backward,
		Left = movePressedAt.Left,
		Right = movePressedAt.Right,
	}
end

function InputController:IsMenuOpen(): boolean
	return menuOpen
end

-- T-041: replace every binding (action -> input names; unknown names are skipped). Held inputs are released first.
function InputController:SetBindings(bindings: SettingsSchema.Bindings)
	for action, set in held do
		for binding in set do
			if binding ~= MENU_BINDING and (binding :: any) ~= DEBUG_BINDING then
				setHeld(action :: Action, binding, false, true) -- R-115: forced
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

-- R-135: a pointer press (mouse button / touch); for these gameProcessed = a GUI took the click.
local POINTER: { [Enum.UserInputType]: boolean } = {
	[Enum.UserInputType.MouseButton1] = true,
	[Enum.UserInputType.MouseButton2] = true,
	[Enum.UserInputType.MouseButton3] = true,
	[Enum.UserInputType.Touch] = true,
}

-- R-159: log a real press dropped before it reached setHeld, for every action its input is bound to.
local function noteDropped(input: InputObject, reason: string?, coreMenuOpen: boolean?)
	if reason == nil then
		return
	end
	local _, actions = inputOf(input)
	if actions then
		for _, action: Action in actions :: { Action } do
			noteDrop(action, reason, coreMenuOpen)
		end
	end
end

function InputController:Start()
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		local typing = ChatFocus.typing() -- T-118: a TextBox or the TextChatService chat bar
		if not InputGate.passes(inputLocked, "real", true, gameProcessed, typing) then
			noteDropped(input, if inputLocked then "locked" else "typing") -- R-159
			return -- T-107: locked (or typing)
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
		-- R-135: after the key capture (a mouse button can still be bound by clicking in the settings menu): a pointer
		-- press a GUI took (the gear, the Owner button, the chat bar) or any press under the Roblox Esc menu.
		local pointer = POINTER[input.UserInputType] == true
		local coreMenu = GuiService.MenuIsOpen
		local reason = InputGate.dropReason({
			locked = inputLocked,
			source = "real",
			isPress = true,
			gameProcessed = gameProcessed,
			typing = typing,
			pointer = pointer,
			coreMenuOpen = coreMenu,
		})
		if reason then
			noteDropped(input, reason, coreMenu) -- R-159
			return -- R-135: a GUI took the click, or the Esc menu is open
		end
		local side = if input.UserInputType == Enum.UserInputType.Keyboard
			then SIDE_KEYS[input.KeyCode]
			else nil
		if side then
			sideHeld[side][input.KeyCode] = true -- T-109 part 2
		end
		local move = if input.UserInputType == Enum.UserInputType.Keyboard
			then MOVE_KEYS[input.KeyCode]
			else nil
		if move then
			movePressedAt[move] = os.clock() -- T-220
		end
		local binding, actions = inputOf(input)
		if binding and actions then
			for _, action: Action in actions :: { Action } do
				setHeld(action, binding, true)
			end
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject, gameProcessed: boolean)
		local move = if input.UserInputType == Enum.UserInputType.Keyboard
			then MOVE_KEYS[input.KeyCode]
			else nil
		if move then
			movePressedAt[move] = nil -- T-220: any key-up clears, whatever the gates say
		end
		if not InputGate.passes(inputLocked, "real", false, gameProcessed, false) then
			return -- T-107: real holds were released at the lock
		end
		local side = if input.UserInputType == Enum.UserInputType.Keyboard
			then SIDE_KEYS[input.KeyCode]
			else nil
		if side then
			sideHeld[side][input.KeyCode] = nil -- T-109 part 2
		end
		local binding, actions = inputOf(input)
		if binding and actions then
			for _, action: Action in actions :: { Action } do
				setHeld(action, binding, false)
			end
		end
	end)
	UserInputService.WindowFocusReleased:Connect(function()
		releaseAll(inputLocked) -- T-107: tabbing away during a test keeps the harness's holds
	end)
	GuiService.MenuOpened:Connect(function()
		releaseAll(inputLocked) -- R-135: a charge held into the Roblox Esc menu is cancelled (forced), not swung
	end)
	-- T-107: a new character gets the same controls state (the lock / replay may be on across a respawn).
	local player = Players.LocalPlayer
	if player then
		player.CharacterAdded:Connect(function()
			table.clear(movePressedAt) -- T-220: a respawn starts with no held move keys
			if next(controlsBlockedBy) ~= nil then
				task.defer(applyControls)
			end
		end)
	end
	GameClock.Changed:Connect(function(frozen: boolean)
		if not frozen then
			dropLog.forget("frozen") -- R-159: the next freeze prints its drops again
			task.defer(flushIfThawed) -- R-154: after FreezeController's unanchor (and any other sync handler)
		end
	end)

	if RunService:IsStudio() then
		local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
		folder.Name = "NetDebugClient"
		folder.Parent = ReplicatedStorage
		local inject = Instance.new("BindableEvent")
		inject.Name = "InputInject"
		inject.Event:Connect(function(action: unknown, isDown: unknown)
			local side = if type(action) == "string" then INJECT_SIDES[action] else nil
			if side and type(isDown) == "boolean" then
				if isDown then -- T-109 part 2: a held A / D
					sideHeld[side][DEBUG_BINDING] = true
				else
					sideHeld[side][DEBUG_BINDING] = nil
				end
				return
			end
			if type(action) ~= "string" or held[action :: Action] == nil or type(isDown) ~= "boolean" then
				warn("InputInject(action: Action, isDown: boolean)")
				return
			end
			setHeld(action :: Action, DEBUG_BINDING, isDown)
		end)
		inject.Parent = folder
		-- T-107: InputLock:Invoke(true | false) -> state; Invoke() -> state.
		local lock = Instance.new("BindableFunction")
		lock.Name = "InputLock"
		lock.OnInvoke = function(on: unknown): boolean
			if on == nil then
				return inputLocked
			end
			if type(on) ~= "boolean" then
				warn("InputLock(on: boolean?) -> boolean")
				return inputLocked
			end
			local state = InputController:SetInputLock(on)
			print(string.format("[NET] Input lock %s (T-107)", if state then "ON" else "OFF"))
			return state
		end
		lock.Parent = folder
	end
end

return InputController
