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

export type Binding = Enum.KeyCode | Enum.UserInputType

local Actions = {}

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
} :: { [Action]: { Binding } })

return Actions
