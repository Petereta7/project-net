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
-- The combination is part C's pure shared/ChatGate.typing(focusedTextBox, chatBarFocused) (either one = typing).
-- tests/OwnerMenu.spec has the source lint: no file under src/client reads GetFocusedTextBox except this one.

local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local ChatGate = require(game:GetService("ReplicatedStorage").Shared.ChatGate)

local ChatFocus = {}

-- T-122 owner rows: when a TextBox or the chat bar last lost focus (os.clock; UI, not gameplay time). Esc / Enter
-- release the focus before InputBegan fires for that key, so ChatGate counts a key this soon after as typed.
local releasedAt: number? = nil

local function markReleased()
	releasedAt = os.clock()
end

UserInputService.TextBoxFocusReleased:Connect(markReleased)

local function watchChatBar(config: Instance)
	pcall(function()
		(config :: any):GetPropertyChangedSignal("IsFocused"):Connect(function()
			if (config :: any).IsFocused ~= true then
				markReleased()
			end
		end)
	end)
end

do
	local config = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
	if config then
		watchChatBar(config)
	else
		local conn: RBXScriptConnection? = nil
		conn = TextChatService.ChildAdded:Connect(function(child: Instance)
			if child:IsA("ChatInputBarConfiguration") then
				watchChatBar(child)
				if conn then
					conn:Disconnect()
				end
			end
		end)
	end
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
-- Seconds since the last focus release (nil = never).
function ChatFocus.releasedAgo(): number?
	local at = releasedAt
	return if at then os.clock() - at else nil
end

-- True while a TextBox or the chat bar has focus, or it lost focus within Config.UI.TypingReleaseGrace (the Esc /
-- Enter that ended the typing): no key press may reach the game.
function ChatFocus.typing(): boolean
	return ChatGate.typing(ChatFocus.textBoxFocused(), ChatFocus.chatBarFocused(), ChatFocus.releasedAgo())
end

return ChatFocus
