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
	| "TuneMenu" -- T-031: toggle the live tuning menu (Studio / AllowLiveTuning only)
	| "ShiftLock" -- T-039: press toggles ClientSettings ShiftLock (mouse-locked aim camera <-> free cursor)
	| "Replay" -- T-087: open / close the replay menu
	| "HeatMap" -- T-099: cycle the team heat-map panel: off -> this match -> session -> off
	| "HitboxEditor" -- T-111 part 2: toggle the hitbox editor (Studio / AllowLiveTuning creator only; dev binding)
	-- Dev bindings (T-013): practice ball machine modes. Only used while Config.Practice.Enabled.
	| "PracticeReceive"
	| "PracticeSet"
	| "PracticeSpike"
	| "PracticeBlock"
	| "PracticeServe" -- T-048
	| "PracticeOff"
	| "PracticeDummies" -- T-068: toggle the Stillpoint practice dummies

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
	Replay = "Replays",
	HeatMap = "Team heat map",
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
	"TuneMenu",
	"ShiftLock",
	"PracticeReceive",
	"PracticeSet",
	"PracticeSpike",
	"PracticeBlock",
	"PracticeServe",
	"PracticeOff",
	"PracticeDummies",
	"Replay",
	"HeatMap",
	"HitboxEditor",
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
	TuneMenu = { Enum.KeyCode.P },
	ShiftLock = { Enum.KeyCode.LeftControl },
	Replay = { Enum.KeyCode.H }, -- T-087
	HeatMap = { Enum.KeyCode.G }, -- T-099 part 2
	HitboxEditor = { Enum.KeyCode.J }, -- T-111 part 2 (the spec's H is Replay's key; Q-041)
	-- Dev bindings (T-013, practice mode only).
	PracticeReceive = { Enum.KeyCode.Six },
	PracticeSet = { Enum.KeyCode.Seven },
	PracticeSpike = { Enum.KeyCode.Eight },
	PracticeBlock = { Enum.KeyCode.Nine },
	PracticeServe = { Enum.KeyCode.Five }, -- T-048
	PracticeOff = { Enum.KeyCode.Zero },
	PracticeDummies = { Enum.KeyCode.Four }, -- T-068
} :: { [Action]: { Binding } })

return Actions
