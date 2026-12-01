--!strict
-- Action enum + default keyboard/mouse bindings (GDD 2). All input goes through InputController,
-- which maps raw input to these actions, so remapping only touches the bindings table.
-- Context decides meaning: e.g. BumpStance (RMB) on the ground is bump stance, mid-air it is block/feint;
-- PrimaryHit (LMB) is receive / spike / floater serve depending on state.

export type Action =
	"Move"
	| "Sprint"
	| "Jump"
	| "BumpStance"
	| "PrimaryHit"
	| "SetForward"
	| "SetBackward"
	| "Dive"
	| "Recharge"
	| "Zone"
	| "Technique1"
	| "Technique2"
	| "Menu"
	| "FreeMouse" -- T-028: hold to unlock the camera's mouse lock (Studio clicks, menus)
	| "ShiftLock" -- T-039: press toggles ClientSettings ShiftLock (mouse-locked aim camera <-> free cursor)
	| "PracticeBall" -- T-134: B puts a practice ball in the hand when no rally is live (SelfToss); again removes it
	| "CallSet" -- T-136: hold C -> the call wheel; release on a third calls Quick / Medium / High (SetCallRules)

-- T-118 (GDD 2b): the owner tools have no key any more (they fired while typing in chat). Tuning (was P), the hitbox
-- editor (J), the heat map (G), replays (H), the practice opponents (4) and the drills (5-9, 0) open only from the
-- owner menu (OwnerMenuController), and the server refuses those requests from anyone but the owner (owner_only).
-- A saved binding for one of the old actions is dropped by SettingsSchema (not bindable).

export type Binding = Enum.KeyCode | Enum.UserInputType

local Actions = {}

-- T-039 / T-041: display labels for the settings menu's Controls tab (dev bindings have none).
Actions.Labels = table.freeze({
	Sprint = "Sprint",
	Jump = "Jump",
	BumpStance = "Bump / Block",
	PrimaryHit = "Hit",
	SetForward = "Set forward",
	SetBackward = "Set back",
	Dive = "Dive",
	Recharge = "Recharge",
	Zone = "Zone",
	Technique1 = "Technique 1",
	Technique2 = "Technique 2",
	Menu = "Settings menu",
	FreeMouse = "Free mouse",
	ShiftLock = "Shift lock",
	PracticeBall = "Practice ball",
	CallSet = "Call set",
} :: { [Action]: string })

Actions.List = table.freeze({
	"Move",
	"Sprint",
	"Jump",
	"BumpStance",
	"PrimaryHit",
	"SetForward",
	"SetBackward",
	"Dive",
	"Recharge",
	"Zone",
	"Technique1",
	"Technique2",
	"Menu",
	"FreeMouse",
	"ShiftLock",
	"PracticeBall",
	"CallSet",
} :: { Action })

-- Move uses four directional keys; every other action is a single button (possibly several bindings).
Actions.MoveBindings = table.freeze({
	Forward = Enum.KeyCode.W,
	Backward = Enum.KeyCode.S,
	Left = Enum.KeyCode.A,
	Right = Enum.KeyCode.D,
})

Actions.DefaultBindings = table.freeze({
	Sprint = { Enum.KeyCode.LeftShift },
	Jump = { Enum.KeyCode.Space },
	BumpStance = { Enum.UserInputType.MouseButton2 },
	PrimaryHit = { Enum.UserInputType.MouseButton1 },
	SetForward = { Enum.KeyCode.F },
	SetBackward = { Enum.KeyCode.R },
	Dive = { Enum.KeyCode.Q },
	Recharge = { Enum.KeyCode.V },
	Zone = { Enum.KeyCode.T },
	Technique1 = { Enum.KeyCode.One },
	Technique2 = { Enum.KeyCode.Two },
	Menu = { Enum.KeyCode.M },
	FreeMouse = { Enum.KeyCode.LeftAlt },
	ShiftLock = { Enum.KeyCode.LeftControl },
	PracticeBall = { Enum.KeyCode.B }, -- T-134
	CallSet = { Enum.KeyCode.C }, -- T-136
} :: { [Action]: { Binding } })

return Actions
