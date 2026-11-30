--!strict
-- ChatGate (T-118 part C, GDD §2b): is the player typing? Then no game key fires (M included).
--
--   ChatGate.typing(focusedTextBox, chatBarFocused) -> boolean
--     focusedTextBox   UserInputService:GetFocusedTextBox() ~= nil (any TextBox, incl. our own panels').
--     chatBarFocused   TextChatService.ChatInputBarConfiguration.IsFocused. The chat bar is a CoreGui box that
--                      GetFocusedTextBox can't see, which is why keys fired while typing in the live game before T-118.
-- Pure; the client reads both through client/ChatFocus.typing() and feeds InputGate.passes(…, typing).

local ChatGate = {}

function ChatGate.typing(focusedTextBox: boolean, chatBarFocused: boolean): boolean
	return focusedTextBox == true or chatBarFocused == true
end

table.freeze(ChatGate)

return ChatGate
