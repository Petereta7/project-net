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
-- gameProcessed is deliberately not consulted either way (InputController never did).

local InputGate = {}

export type Source = "real" | "inject"

function InputGate.passes(
	locked: boolean,
	source: Source,
	isPress: boolean,
	_gameProcessed: boolean,
	typing: boolean
): boolean
	if source == "inject" then
		return true
	end
	if locked then
		return false
	end
	return not (isPress and typing)
end

-- The camera's real-input turns (mouse delta, RMB drag), the wheel zoom and the cursor aim: off while locked. The
-- harness sets the camera itself (NetDebugClient.CameraLook, FaceRequest / SetFlatLook).
function InputGate.cameraFollowsRealInput(locked: boolean): boolean
	return not locked
end

table.freeze(InputGate)

return InputGate
