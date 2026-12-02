--!strict
-- HitboxVisualizer (T-022, debug): while the HitboxVisuals setting is on (T-042 ClientSettings, default
-- Config.Debug.ShowHitboxes; off = the NetHitboxes folder is unparented and nothing is updated), draws every touch
-- hitbox that exists in code for every character in the game, plus the ball's collision sphere. Local-only parts
-- (created on this client, so never replicated): Anchored, CanCollide / CanTouch / CanQuery false, CastShadow false, Neon.
--
-- Geometry comes from the same shared functions the touch checks use (TouchMath.receiveBox / setBox), updated
-- every RenderStepped, so the drawing can't disagree with the real check (the server additionally adds
-- Config.Net.HitTolerance, which is not drawn: the client checks with tolerance 0, like ActionController).
--   * Colour per kind: receive blue, set yellow, spike red, block purple, dive orange, serve cyan.
--   * Lit (LIT_TRANSPARENCY) while the move is possible, dim (DIM_TRANSPARENCY) while it isn't, green while the
--     drawn ball (BallRenderer:GetBallPosition) is inside it.
--   * Receive is possible for the local player in bump stance on the ground (same rule as ActionController). Other
--     players' stance and Zone state are not replicated to this client, so their receive box is always dim and drawn
--     with Zone multiplier 1. Set is possible whenever the character is alive (ground or air).
--   * T-021: the receive hitbox is an oriented box (TouchMath.receiveBox; drawn as a Block part, without the ball radius
--     the hit test adds); "inside" uses the same swept test as ActionController (previous drawn ball position -> current).
--     While the local player's receive is armed (input buffer, ActionController:IsReceiveArmed) the box pulses.
--   * R-007: the set hitbox is a yaw-only box from the waist to just above the head (TouchMath.setBox, Block part);
--     "inside" is the same swept ball-centre test ActionController uses.
--   * T-019: the spike hitbox is a sphere around the raised hitting hand (TouchMath.spikeHand, Ball part); lit while the
--     character is airborne (spikes are mid-air only; R-009: other players by replicated Humanoid state), "inside"
--     is the same swept ball-centre test ActionController uses.
--   * T-023: the block box sits above the head (TouchMath.blockBox, Block part, drawn without the ball radius the hit
--     test adds); lit while active: the local player's ActionController:IsBlockActive(), other players' server flag
--     (Player attribute "NetBlocking") + airborne + within Block.MaxNetDistance of the net (TouchMath.blockActive).
--   * T-024: the dive box hugs the floor ahead of the root (TouchMath.diveBox, Block part, drawn without the ball radius);
--     lit while the dive's hit window is open: the local player's ActionController:IsDiveBoxActive(), other players'
--     server dive start (Player attribute "NetDiveAt") + DiveMath.inHitWindow at the current server time.
--   * T-080: the floater serve sphere on the punching hand (TouchMath.serveHand, Ball part); lit while that player's own
--     floater toss is the drawn ball (BallRenderer kind "Toss", toucher = the owner, as ActionController's ownTossLive);
--     "inside" is the same swept ball-centre test ActionController's serve press uses.
--   * Ball collision sphere: a SphereHandleAdornment of radius Ball.Diameter / 2 (AlwaysOnTop) at the drawn ball.
-- Parts are created once per player and reused (no per-frame Instance creation); destroyed when the player leaves.
-- T-139 suspect 4: Size / CFrame / ball sphere writes happen only when the value differs from the one last written.
-- T-111 part 2a editor focus: HitboxVisualizer:SetEditorFocus(kind | nil). While a kind is focused (the hitbox editor is
-- open) the boxes are drawn even with the HitboxVisuals setting off, only the local player's focused kind is shown (lit),
-- every other box and every other player's boxes are hidden. nil = the normal drawing above.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local DiveMath = require(ReplicatedStorage.Shared.DiveMath)
local Net = require(ReplicatedStorage.Shared.Net)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Types = require(ReplicatedStorage.Shared.Types)
local Zone = require(ReplicatedStorage.Shared.Zone)
local ActionController = require(script.Parent.ActionController)
local BallRenderer = require(script.Parent.BallRenderer)
local InputController = require(script.Parent.InputController)
local ClientSettings = require(script.Parent.Parent.ClientSettings)

-- Debug look (not gameplay values).
local LIT_TRANSPARENCY = 0.8
local DIM_TRANSPARENCY = 0.92
local INSIDE_TRANSPARENCY = 0.7
local INSIDE_COLOR = Color3.fromRGB(60, 255, 90)
local BALL_SPHERE_COLOR = Color3.fromRGB(255, 255, 255)
local BALL_SPHERE_TRANSPARENCY = 0.6
-- T-021: while a receive is armed its box pulses between these transparencies, PULSE_HZ times a second.
local PULSE_MIN_TRANSPARENCY = 0.45
local PULSE_MAX_TRANSPARENCY = 0.85
local PULSE_HZ = 6

type HitboxKind = "Receive" | "Set" | "Spike" | "Block" | "Dive" | "Serve"

type KindDef = {
	kind: HitboxKind,
	color: Color3,
}

-- Drawing order and colours.
local KINDS: { KindDef } = {
	{ kind = "Receive", color = Color3.fromRGB(60, 140, 255) },
	{ kind = "Set", color = Color3.fromRGB(255, 220, 40) },
	{ kind = "Spike", color = Color3.fromRGB(255, 60, 60) },
	{ kind = "Block", color = Color3.fromRGB(170, 80, 255) },
	{ kind = "Dive", color = Color3.fromRGB(255, 150, 40) },
	{ kind = "Serve", color = Color3.fromRGB(40, 230, 230) }, -- T-080
}

type Visual = {
	part: Part,
	color: Color3?,
	transparency: number?,
	-- T-139 suspect 4: the CFrame / Size last written to the part (the part stores float32, so a read-back can differ
	-- from the value written and would force a write every frame).
	cframe: CFrame?,
	size: Vector3?,
}

local HitboxVisualizer = {}

local player = Players.LocalPlayer
local folder: Folder
local ballSphere: SphereHandleAdornment
local visuals: { [Player]: { [HitboxKind]: Visual } } = {}
local localZoneUntil: number? = nil -- R-037: judged per frame against GameClock.now()
local editorFocus: HitboxKind? = nil -- T-111 part 2a
local ballSphereCf: CFrame? = nil -- T-139 suspect 4: the ball sphere CFrame last written

local function makePart(name: string, shape: Enum.PartType): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = shape
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Transparency = LIT_TRANSPARENCY
	return part
end

local function visualsFor(owner: Player): { [HitboxKind]: Visual }
	local existing = visuals[owner]
	if existing then
		return existing
	end
	local created: { [HitboxKind]: Visual } = {}
	for _, def in KINDS do
		local shape = if def.kind == "Spike" or def.kind == "Serve"
			then Enum.PartType.Ball
			else Enum.PartType.Block
		created[def.kind] = { part = makePart(`{owner.Name}_{def.kind}Hitbox`, shape) }
	end
	visuals[owner] = created
	return created
end

local function hideAll(set: { [HitboxKind]: Visual })
	for _, v in set do
		if v.part.Parent ~= nil then -- T-139 static read: no Parent write per frame per absent player
			v.part.Parent = nil
		end
	end
end

local function destroyFor(owner: Player)
	local set = visuals[owner]
	if set then
		for _, v in set do
			v.part:Destroy()
		end
		visuals[owner] = nil
	end
end

local function aliveRoot(character: Model?): (Humanoid?, BasePart?)
	if not character then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") or humanoid.Health <= 0 then
		return nil, nil
	end
	return humanoid, root
end

-- Placement (part CFrame, part size, drawn as a ball?) of `kind` for a root part, from the shared TouchMath functions.
-- T-109 part 2: `lean` = the block lean side (-1 / 0 / 1): the Block box is drawn rolled, as the hit test uses it.
-- T-111 part 1b: the five hitboxes come from TouchMath.hitShape, the shape the hit test uses (Box or Sphere).
local function geometry(
	kind: HitboxKind,
	root: BasePart,
	hitboxMult: number,
	lean: number
): (CFrame, Vector3, boolean)
	if kind == "Serve" then
		local centre, radius = TouchMath.serveHand(root.CFrame, hitboxMult)
		return CFrame.new(centre), Vector3.one * (2 * radius), true
	end
	local shape = TouchMath.hitShape(
		kind :: TouchMath.HitKind,
		root.CFrame,
		hitboxMult,
		if kind == "Block" then lean else nil
	)
	if kind == "Set" or kind == "Spike" then
		-- T-141 / A-140: the centre-tested Set box / Spike sphere as the hit test grows it (TouchMath.touchGrowth)
		return shape.cframe, shape.size + Vector3.one * (2 * TouchMath.touchGrowth()), shape.sphere
	end
	return shape.cframe, shape.size, shape.sphere
end

-- Is the drawn ball inside `kind`? The same check ActionController runs before sending a request (tolerance 0).
-- R-046: `isLocal` = the local character's boxes, swept on the ball's move relative to the body (BallRenderer only tracks
-- the local root's previous position; other players' boxes use the world move).
local function inside(
	kind: HitboxKind,
	ballPos: Vector3,
	root: BasePart,
	hitboxMult: number,
	isLocal: boolean,
	lean: number
): boolean
	local from = (if isLocal then BallRenderer:GetRelativeMoveStart(root.Position) else nil)
		or BallRenderer:GetPreviousBallPosition()
		or ballPos
	if kind == "Receive" then
		return TouchMath.receiveSweepHit(from, ballPos, root.CFrame, hitboxMult, 0)
	elseif kind == "Spike" then
		return TouchMath.spikeSweepHit(from, ballPos, root.CFrame, hitboxMult, 0)
	elseif kind == "Block" then
		return TouchMath.blockSweepHit(from, ballPos, root.CFrame, hitboxMult, 0, lean)
	elseif kind == "Dive" then
		return TouchMath.diveSweepHit(from, ballPos, root.CFrame, hitboxMult, 0)
	elseif kind == "Serve" then
		local fromTime, toTime = BallRenderer:GetBallTimes()
		-- A-045.1: green where the hit fires (in the sphere, falling, at the hand's height), as ActionController.
		return TouchMath.serveFireFraction(
			from,
			ballPos,
			fromTime,
			toTime,
			BallRenderer:GetTrajectory(),
			root.CFrame,
			hitboxMult
		) ~= nil
	end
	return TouchMath.setSweepHit(from, ballPos, root.CFrame, hitboxMult, 0)
end

-- R-009: is this character in the air? FloorMaterial is computed by the machine simulating the Humanoid, so it is
-- only trusted for the local player (same rule as ActionController). Other players' characters are simulated on their
-- own clients; their Humanoid state replicates, so Jumping / Freefall means airborne.
local function airborne(owner: Player, humanoid: Humanoid): boolean
	if owner == player then
		return humanoid.FloorMaterial == Enum.Material.Air
	end
	local state = humanoid:GetState()
	return state == Enum.HumanoidStateType.Jumping or state == Enum.HumanoidStateType.Freefall
end

-- Is `kind` currently possible for this character? Receive only for the local player in bump stance; spike while
-- airborne (see airborne).
local function possible(kind: HitboxKind, owner: Player, humanoid: Humanoid, root: BasePart): boolean
	if kind == "Receive" then
		return owner == player
			and InputController:IsDown("BumpStance")
			and humanoid.FloorMaterial ~= Enum.Material.Air
	elseif kind == "Spike" then
		return airborne(owner, humanoid)
	elseif kind == "Block" then
		if owner == player then
			return ActionController:IsBlockActive()
		end
		return TouchMath.blockActive(
			owner:GetAttribute("NetBlocking") == true,
			airborne(owner, humanoid),
			root.Position
		)
	elseif kind == "Dive" then
		if owner == player then
			return ActionController:IsDiveBoxActive()
		end
		local diveAt = owner:GetAttribute("NetDiveAt")
		return type(diveAt) == "number"
			and DiveMath.inHitWindow(GameClock.now(), diveAt, DiveMath.playerExtraWindow(false)) -- T-133: owners are Players
	elseif kind == "Serve" then
		return BallRenderer:GetTrajectoryKind() == "Toss"
			and BallRenderer:GetToucher() == owner.UserId
			and BallRenderer:GetBallPosition() ~= nil
	end
	return true
end

local function style(v: Visual, color: Color3, transparency: number)
	if v.color ~= color then
		v.part.Color = color
		v.color = color
	end
	if v.transparency ~= transparency then
		v.part.Transparency = transparency
		v.transparency = transparency
	end
end

local function render()
	local focus = editorFocus
	if not focus and not ClientSettings.get("HitboxVisuals") then
		if folder.Parent ~= nil then
			folder.Parent = nil
		end
		return
	end
	if folder.Parent ~= Workspace then
		folder.Parent = Workspace
	end
	local ballPos = BallRenderer:GetBallPosition()
	if ballPos then
		local cf = CFrame.new(ballPos)
		if cf ~= ballSphereCf then
			ballSphere.CFrame = cf
			ballSphereCf = cf
		end
		if not ballSphere.Visible then
			ballSphere.Visible = true
		end
	elseif ballSphere.Visible then
		ballSphere.Visible = false
	end

	for _, owner in Players:GetPlayers() do
		local humanoid, root = aliveRoot(owner.Character)
		local set = visualsFor(owner)
		if not humanoid or not root or (focus and owner ~= player) then
			hideAll(set)
			continue
		end
		local hitboxMult = if owner == player and Zone.activeAt(localZoneUntil, GameClock.now())
			then Config.Zone.HitboxMultiplier
			else 1
		-- T-109 part 2: the local player's held block lean. Part 3: others' from their replicated NetBlockLean
		-- (TouchMath.netBlockLean; untrusted -> upright), the side the server's history records for them.
		-- R-088: only while their NetPose is "Block" and they are airborne (TouchMath.remoteLean, BodyAnimator's gate).
		local character = owner.Character :: Model
		local lean = if owner == player
			then (ActionController:GetBlockLean())
			else TouchMath.remoteLean(
				character:GetAttribute(TouchMath.LEAN_ATTRIBUTE),
				character:GetAttribute("NetPose"),
				airborne(owner, humanoid)
			)
		for _, def in KINDS do
			local v = set[def.kind]
			if focus and def.kind ~= focus then
				if v.part.Parent ~= nil then
					v.part.Parent = nil
				end
				continue
			end
			local cframe, size, ball = geometry(def.kind, root, hitboxMult, lean)
			local partType = if ball then Enum.PartType.Ball else Enum.PartType.Block
			if v.part.Shape ~= partType then
				v.part.Shape = partType
				v.size = nil -- a shape change can reshape Size on the engine side: write it again
			end
			if size ~= v.size then
				v.part.Size = size
				v.size = size
			end
			if cframe ~= v.cframe then
				v.part.CFrame = cframe
				v.cframe = cframe
			end
			if ballPos and inside(def.kind, ballPos, root, hitboxMult, owner == player, lean) then
				style(v, INSIDE_COLOR, INSIDE_TRANSPARENCY)
			elseif
				not focus
				and def.kind == "Receive"
				and owner == player
				and ActionController:IsReceiveArmed()
			then
				local wave = 0.5 + 0.5 * math.sin(os.clock() * PULSE_HZ * 2 * math.pi)
				local pulse = PULSE_MIN_TRANSPARENCY
					+ (PULSE_MAX_TRANSPARENCY - PULSE_MIN_TRANSPARENCY) * wave
				style(v, def.color, pulse)
			elseif focus or possible(def.kind, owner, humanoid, root) then
				style(v, def.color, LIT_TRANSPARENCY)
			else
				style(v, def.color, DIM_TRANSPARENCY)
			end
			if v.part.Parent ~= folder then
				v.part.Parent = folder
			end
		end
	end
end

-- T-111 part 2a: focus one kind for the hitbox editor (see the header), or nil to draw normally.
function HitboxVisualizer:SetEditorFocus(kind: string?)
	editorFocus = if kind == nil then nil else kind :: HitboxKind
end

function HitboxVisualizer:Init()
	folder = Instance.new("Folder")
	folder.Name = "NetHitboxes"
	folder.Parent = Workspace

	ballSphere = Instance.new("SphereHandleAdornment")
	ballSphere.Name = "BallCollisionSphere"
	ballSphere.Radius = Config.Ball.Diameter / 2
	ballSphere.Color3 = BALL_SPHERE_COLOR
	ballSphere.Transparency = BALL_SPHERE_TRANSPARENCY
	ballSphere.AlwaysOnTop = true
	ballSphere.ZIndex = 1
	ballSphere.Visible = false
	ballSphere.Adornee = Workspace.Terrain -- identity CFrame, so the adornment's CFrame is in world space
	ballSphere.Parent = folder
end

function HitboxVisualizer:Start()
	Net.PlayerState().OnClientEvent:Connect(function(payload: Types.PlayerStatePayload)
		localZoneUntil = if type(payload.zoneUntil) == "number" then payload.zoneUntil else nil
	end)
	Players.PlayerRemoving:Connect(destroyFor)
	-- After the ball is drawn and the action buffers have run (see BallRenderer.RenderPriority).
	RunService:BindToRenderStep(
		"NetHitboxVisualizer",
		BallRenderer.RenderPriority + 2,
		PerfProbe.wrap("HitboxVisualizer.render", render)
	)
end

return HitboxVisualizer
