--!strict
-- ChatGate (T-118 part C, GDD §2b): is the player typing? Then no game key fires (M included).
--
--   ChatGate.typing(focusedTextBox, chatBarFocused, releasedAgo?) -> boolean
--     focusedTextBox   UserInputService:GetFocusedTextBox() ~= nil (any TextBox, incl. our own panels').
--     chatBarFocused   TextChatService.ChatInputBarConfiguration.IsFocused. The chat bar is a CoreGui box that
--                      GetFocusedTextBox can't see, which is why keys fired while typing in the live game before T-118.
--     releasedAgo      seconds since a TextBox / the chat bar last lost focus (nil = never). T-122 owner rows (Studio):
--                      Esc and Enter release the focus **before** UserInputService.InputBegan fires for that same key
--                      (TextBoxFocusReleased 1 ms earlier, then InputBegan with no focused box and gameProcessed true,
--                      the same flag a plain Esc has), so the key that ends typing looked like a game key: Esc in the
--                      owner window's search box closed the window. A key within Config.UI.TypingReleaseGrace of the
--                      release still counts as typed.
-- Pure; the client reads all three through client/ChatFocus.typing() and feeds InputGate.passes(…, typing).

local Config = require("./Config")

local ChatGate = {}

function ChatGate.typing(focusedTextBox: boolean, chatBarFocused: boolean, releasedAgo: number?): boolean
	if focusedTextBox == true or chatBarFocused == true then
		return true
	end
	return type(releasedAgo) == "number" and releasedAgo >= 0 and releasedAgo <= Config.UI.TypingReleaseGrace
end

table.freeze(ChatGate)

return ChatGate
