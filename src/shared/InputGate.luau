--!strict
-- InputGate (T-107): may one input event reach the actions? Pure, so tests/InputSim (and the InputWindows spec rows)
-- run the same rule InputController does.
--
-- Two sources:
--   "real"   UserInputService / ContextActionService events (keys, mouse buttons, wheel, gamepad, touch): the human.
--   "inject" the Studio harness (NetDebugClient.InputInject and the other debug bridges).
--
-- While the test input lock is on (NetDebugClient.InputLock, Studio only) every real event is dropped: presses and
-- releases, gameProcessed or not (a click on a GUI button or a key the core scripts saw first is still the human's
-- input). Real actions held when the lock goes on are released at that moment by InputController, so dropping their
-- later releases can't leave anything stuck down. Injected events always pass.
--
-- Unlocked, the pre-T-107 rule holds: a real press is ignored while the player is typing; releases always pass.
-- T-118: `typing` = ChatGate.typing (any TextBox or the TextChatService chat bar, which GetFocusedTextBox can't see);
-- the client reads it through client/ChatFocus.typing().
-- R-135: two more unlocked press rules (releases still always pass, so nothing gets stuck down):
--   * `coreMenuOpen` (GuiService.MenuIsOpen, the Roblox Esc menu): every real press is dropped, as CameraController's
--     inputFree already did. InputController also force-releases everything on GuiService.MenuOpened.
--   * `pointer` (MouseButton1 / 2 / 3 or Touch) with `gameProcessed`: a GUI took the click (the gear, the Owner button,
--     the chat bar, a menu), so the press is dropped. Keys keep ignoring gameProcessed: PlayerModule binds Space / WASD
--     through ContextActionService, which marks them gameProcessed too. No mouse button is bound through CAS in src/
--     (the T-107 lock sink binds keys only), so for a pointer press gameProcessed means "a GUI took this click".
-- `pointer` / `coreMenuOpen` default to false (the settings key capture passes only the lock / typing rule, so a
-- mouse button can still be bound by clicking).
--
-- R-159 drop reasons: InputGate.dropReason(state) names the first gate that drops an event, in this order:
--   "locked" (real, any event) -> releases pass -> "typing" -> "coreMenu" -> "gui" (pointer + gameProcessed) (these four
--   only for real input) -> "menu:<owners>" (the open menus that block this action, sorted, comma-joined) -> "frozen"
--   (Stillpoint). nil = it passes. `passes` is `dropReason(...) == nil` over the first four, so the two can't drift.
--   InputGate.newDropLog() remembers the last reason per action: note(action, reason) returns the line to print
--   ("[NET] press dropped: Jump by menu:Owner") only when the reason changed (a passing press, reason nil, resets it),
--   and forget(reason) clears one reason everywhere (InputController forgets "frozen" at each unfreeze, so a frozen drop
--   prints once per freeze).

local InputGate = {}

export type Source = "real" | "inject"

export type DropState = {
	locked: boolean,
	source: Source,
	isPress: boolean,
	gameProcessed: boolean,
	typing: boolean,
	pointer: boolean?,
	coreMenuOpen: boolean?,
	-- the open menu owners that block this action (InputController's MENU_BLOCKED / exclusive owners); nil / {} = none
	menuOwners: { string }?,
	-- a Stillpoint freeze drops this action (frozen and not one of the freeze-allowed UI actions)
	frozen: boolean?,
}

-- R-159: the per-action gates (menus, freeze) alone; they apply to injected presses too.
function InputGate.actionDropReason(isPress: boolean, menuOwners: { string }?, frozen: boolean?): string?
	if not isPress then
		return nil
	end
	if menuOwners and #menuOwners > 0 then
		local sorted = table.clone(menuOwners)
		table.sort(sorted)
		return "menu:" .. table.concat(sorted, ",")
	end
	if frozen then
		return "frozen"
	end
	return nil
end

-- R-159: the first gate that drops this event, nil if it passes (order in the header).
function InputGate.dropReason(state: DropState): string?
	local real = state.source ~= "inject"
	if real then
		if state.locked then
			return "locked"
		end
		if state.isPress then
			if state.typing then
				return "typing"
			end
			if state.coreMenuOpen then
				return "coreMenu"
			end
			if state.pointer and state.gameProcessed then
				return "gui"
			end
		end
	end
	return InputGate.actionDropReason(state.isPress, state.menuOwners, state.frozen)
end

function InputGate.passes(
	locked: boolean,
	source: Source,
	isPress: boolean,
	gameProcessed: boolean,
	typing: boolean,
	pointer: boolean?,
	coreMenuOpen: boolean?
): boolean
	return InputGate.dropReason({
		locked = locked,
		source = source,
		isPress = isPress,
		gameProcessed = gameProcessed,
		typing = typing,
		pointer = pointer,
		coreMenuOpen = coreMenuOpen,
	}) == nil
end

export type DropLog = {
	note: (action: string, reason: string?, coreMenuOpen: boolean?) -> string?,
	forget: (reason: string) -> (),
}

-- R-159: the once-per-change "press dropped" lines (see the header). `coreMenuOpen` is appended to a coreMenu line
-- (GuiService.MenuIsOpen is broader than the Esc menu, so the line says what was polled).
function InputGate.newDropLog(): DropLog
	local last: { [string]: string } = {}
	local function note(action: string, reason: string?, coreMenuOpen: boolean?): string?
		if reason == nil then
			last[action] = nil
			return nil
		end
		if last[action] == reason then
			return nil
		end
		last[action] = reason
		local line = `[NET] press dropped: {action} by {reason}`
		if reason == "coreMenu" then
			line ..= ` (coreMenu={coreMenuOpen == true})`
		end
		return line
	end
	local function forget(reason: string)
		for action, r in last do
			if r == reason then
				last[action] = nil
			end
		end
	end
	return { note = note, forget = forget }
end

-- R-135: is the human free to play (not typing, no Roblox Esc menu)? CameraController's inputFree uses the same rule as
-- the press gate above, so the two can't drift apart.
function InputGate.inputFree(typing: boolean, coreMenuOpen: boolean): boolean
	return not typing and not coreMenuOpen
end

-- The camera's real-input turns (mouse delta, RMB drag), the wheel zoom and the cursor aim: off while locked. The
-- harness sets the camera itself (NetDebugClient.CameraLook, FaceRequest / SetFlatLook).
function InputGate.cameraFollowsRealInput(locked: boolean): boolean
	return not locked
end

table.freeze(InputGate)

return InputGate
