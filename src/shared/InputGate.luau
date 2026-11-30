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

local InputGate = {}

export type Source = "real" | "inject"

function InputGate.passes(
	locked: boolean,
	source: Source,
	isPress: boolean,
	gameProcessed: boolean,
	typing: boolean,
	pointer: boolean?,
	coreMenuOpen: boolean?
): boolean
	if source == "inject" then
		return true
	end
	if locked then
		return false
	end
	if not isPress then
		return true
	end
	return not typing and not coreMenuOpen and not (pointer and gameProcessed)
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
