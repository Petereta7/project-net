--!strict
-- ChatFocus (T-118 part A, GDD 2b): is the local player typing? The one place the client asks, so every key listener
-- (InputController's actions, the Settings key M, the replay keys, the free cameras, the menus' Esc) uses the same rule:
-- "typing in chat never triggers a game key".
--
-- Two sources, because the chat bar is not a TextBox the game can see:
--   * UserInputService:GetFocusedTextBox() ~= nil: any TextBox of ours (the tuning panel's export box, the settings
--     menu) or of a legacy chat.
--   * TextChatService.ChatInputBarConfiguration.IsFocused: the TextChatService chat bar, a CoreGui box that
--     GetFocusedTextBox can't see. This is why keys fired while typing in the live game before T-118.
-- The combination is part C's pure ChatGate.typing(focusedTextBox, chatBarFocused) (lane C, T-118 part C); until it
-- lands, `combine` below is that rule (either one = typing), and the swap is this one line.
-- tests/OwnerMenu.spec has the source lint: no file under src/client reads GetFocusedTextBox except this one.

local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local ChatFocus = {}

local function combine(focusedTextBox: boolean, chatBarFocused: boolean): boolean
	return focusedTextBox or chatBarFocused
end

-- The chat bar's focus (false when TextChatService has no input bar, or the property is missing in this engine).
function ChatFocus.chatBarFocused(): boolean
	local ok, focused = pcall(function(): any
		local config = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
		return if config then (config :: any).IsFocused else false
	end)
	return ok and focused == true
end

function ChatFocus.textBoxFocused(): boolean
	return UserInputService:GetFocusedTextBox() ~= nil
end

-- True while a TextBox or the chat bar has focus: no key press may reach the game.
function ChatFocus.typing(): boolean
	return combine(ChatFocus.textBoxFocused(), ChatFocus.chatBarFocused())
end

return ChatFocus
