--!strict
-- StillpointController (T-068, GDD 3.12b Stillpoint part 2): the frozen hitter's coverage map and click.
--
-- On Net.Freeze { active = true } for our own UserId:
--   * defenders = every other player's root on the other side (TouchMath.blockerSide ~= the payload's side), block box
--     active when the player attribute NetBlocking is set, the root is airborne (StillpointMath.rootAirborne: above
--     its standing height by > 0.5) and within Block.MaxNetDistance (TouchMath.blockActive), hitbox x their Zone (R-041); plus the practice dummies in
--     Workspace.NetDummies (block = attribute NetDummyBlock).
--   * StillpointMath.coverage(contactPos, side, power, defenders, Stillpoint.CellSize), spread over frames
--     (Stillpoint.MapCellsPerFrame cells each) and timed: `[NET] Stillpoint map: N cells (B blue / R red) in X.X ms over
--     F frames (worst frame W ms)`. A map still computing when the freeze ends is dropped.
--   * tiles (StillpointMath.mergeTiles) as flat parts on the floor in Workspace.NetStillpointMap (local only): blue
--     covered / red open, Stillpoint.TileTransparency; a white tile under the cursor; the gray ColorCorrection is
--     eased to saturation -Stillpoint.MapGray for us so the colours still read (everyone else stays at -1).
--   * CameraController:SetMapView (at once, before the map is computed): a top-down view over the opponent's half (net at the left of the screen) from
--     Stillpoint.MapHeight, tween Stillpoint.MapTween, cursor free; a countdown ring (shrinks to the untilT).
--   * LMB on a drawn cell -> Net.StillpointPick { target = cell centre }, `[NET] Stillpoint pick sent (x, z)`. Clicks
--     outside the drawn cells are ignored. The map stays until the unfreeze. R-041: the server answers every pick
--     (TechniqueResult kind = "pick"); a reject flashes the cell red with the reason under the ring and allows another
--     click, as does no answer within Ball.PredictionTimeout (StillpointMath pick state).
--   * A-043 / R-041: a defender's receive box counts only when grounded; its hitbox uses its Zone (NetZoneUntil at the
--     payload's gameT).
--   * R-042: players' roots come from the payload's `defenders` (server-held position); an airborne one is moved along
--     its stored velocity for the map (StillpointMath.Motion). The dummies are anchored (no motion).
-- On the unfreeze (GameClock.Changed false, or Net.Freeze { active = false }): everything above is removed and the
-- camera tweens back.
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.StillpointMapProbe (BindableFunction () -> table?)
-- returns the last map { cells, blue, red, ms, side, contact } and StillpointCellAt (BindableFunction (x, z) ->
-- "blue" | "red" | "none") the colour of the cell under a floor point.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Court = require(ReplicatedStorage.Shared.Court)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local JumpMath = require(ReplicatedStorage.Shared.JumpMath)
local Net = require(ReplicatedStorage.Shared.Net)
local StillpointMath = require(ReplicatedStorage.Shared.StillpointMath)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local CameraController = require(script.Parent.CameraController)

local MAP_FOLDER = "NetStillpointMap"
local DUMMY_FOLDER = "NetDummies"
local GRAY_EFFECT = "NetFreezeGray"
local BLUE = Color3.fromRGB(40, 110, 255)
local RED = Color3.fromRGB(235, 45, 45)
local CURSOR_COLOR = Color3.fromRGB(255, 255, 255)
local TILE_Y = 0.04 -- studs above the floor (no z-fighting with the court lines)
local TILE_THICKNESS = 0.05
local CURSOR_THICKNESS = 0.08
local CURSOR_TRANSPARENCY = 0.25
local AIRBORNE_MARGIN = 0.5 -- studs above the standing root height
local RING_SIZE = 84 -- px
local RING_THICKNESS = 6
local RING_COLOR = Color3.fromRGB(255, 255, 255)
local PICK_FLASH = 0.4 -- s: a rejected cell flashes red this long

local StillpointController = {}

local player = Players.LocalPlayer

type MapState = {
	payload: Types.FreezePayload,
	side: number,
	cellSize: number,
	drawn: { [string]: boolean },
	folder: Folder,
	cursor: Part,
	gui: ScreenGui,
	ring: Frame,
	countdown: TextLabel,
	note: TextLabel, -- R-041: the last pick rejection reason
	pick: StillpointMath.PickState, -- R-041: idle / waiting / accepted
	pickCell: Vector3?, -- the last cell sent
	flashUntil: number, -- os.clock() until the rejected cell flashes red
	connections: { RBXScriptConnection },
}

type Probe = { cells: number, blue: number, red: number, ms: number, side: number, contact: Vector3 }

local map: MapState? = nil
local mapToken = 0 -- bumped by every begin / finish: a map still computing when the freeze ends is dropped
local lastProbe: Probe? = nil
local lastCells: { [string]: boolean } = {} -- key -> covered, of the last map

local function cellKey(pos: Vector3): string
	return string.format("%d:%d", math.floor(pos.X * 1000 + 0.5), math.floor(pos.Z * 1000 + 0.5))
end

local function rootOf(model: Model?): BasePart?
	local root = model and model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function standingY(model: Model, root: BasePart): number
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local hip = if humanoid then humanoid.HipHeight else 2
	return Court.FLOOR_Y + hip + root.Size.Y / 2
end

-- R-042: the server's held root for a player (Net.Freeze defenders), or nil (an older / malformed payload).
local function heldOf(defs: unknown, userId: number): Types.FreezeDefender?
	if type(defs) ~= "table" then
		return nil
	end
	local d = (defs :: { [any]: unknown })[tostring(userId)]
	if type(d) ~= "table" then
		return nil
	end
	local t = d :: { [any]: unknown }
	if typeof(t.pos) ~= "Vector3" or typeof(t.vel) ~= "Vector3" then
		return nil
	end
	return { pos = t.pos :: Vector3, vel = t.vel :: Vector3 }
end

-- A-043: only grounded defenders' receive boxes count; R-041: each defender's Zone (NetZoneUntil at the freeze instant).
-- R-042: a player's root is where the server holds it, and an airborne one moves after the unfreeze with the
-- velocity the freeze stored (StillpointMath.Motion, the floated jump's gravity).
local function defendersFor(side: number, gameT: number, defs: unknown): { StillpointMath.Defender }
	local list: { StillpointMath.Defender } = {}
	local g = Workspace.Gravity
	local cut = Tune.get("Jump.FloatGravityCut")
	local w = JumpMath.windowFromTime(Tune.get("Jump.FloatTime"), g, cut)
	for _, p in Players:GetPlayers() do
		local character = p.Character
		local root = rootOf(character)
		local held = heldOf(defs, p.UserId)
		local cf = if root and held then root.CFrame.Rotation + held.pos elseif root then root.CFrame else nil
		if p ~= player and character and root and cf and TouchMath.blockerSide(cf) ~= side then
			local floorY = standingY(character, root)
			local airborne = StillpointMath.rootAirborne(cf.Position.Y, floorY, AIRBORNE_MARGIN)
			local block = TouchMath.blockActive(p:GetAttribute("NetBlocking") == true, airborne, cf.Position)
			table.insert(list, {
				root = cf,
				block = block,
				receive = not airborne,
				hitboxMult = StillpointMath.zoneHitboxMult(character:GetAttribute("NetZoneUntil"), gameT),
				motion = if airborne
						and held
						and held.vel.Magnitude > 1e-3
					then { vel = held.vel, g = g, w = w, c = cut, floorY = floorY }
					else nil,
			})
		end
	end
	local dummies = Workspace:FindFirstChild(DUMMY_FOLDER)
	if dummies then
		for _, model in dummies:GetChildren() do
			local root = if model:IsA("Model") then rootOf(model) else nil
			if root and TouchMath.blockerSide(root.CFrame) ~= side then
				local airborne = StillpointMath.rootAirborne(
					root.Position.Y,
					standingY(model :: Model, root),
					AIRBORNE_MARGIN
				)
				table.insert(list, {
					root = root.CFrame,
					block = model:GetAttribute("NetDummyBlock") == true,
					receive = not airborne,
					hitboxMult = 1,
				})
			end
		end
	end
	return list
end

local function newPart(
	name: string,
	color: Color3,
	transparency: number,
	size: Vector3,
	pos: Vector3,
	parent: Instance
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.Color = color
	part.Transparency = transparency
	part.Size = size
	part.Position = pos
	part.Parent = parent
	return part
end

local function buildGui(): (ScreenGui, Frame, TextLabel, TextLabel)
	local gui = Instance.new("ScreenGui")
	gui.Name = "NetStillpointHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 20
	local ring = Instance.new("Frame")
	ring.Name = "Ring"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.new(0.5, 0, 0, 70)
	ring.Size = UDim2.fromOffset(RING_SIZE, RING_SIZE)
	ring.BackgroundTransparency = 1
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = ring
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = RING_THICKNESS
	stroke.Color = RING_COLOR
	stroke.Parent = ring
	ring.Parent = gui
	local text = Instance.new("TextLabel")
	text.Name = "Countdown"
	text.AnchorPoint = Vector2.new(0.5, 0.5)
	text.Position = UDim2.new(0.5, 0, 0, 70)
	text.Size = UDim2.fromOffset(RING_SIZE, RING_SIZE)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.GothamBold
	text.TextSize = 22
	text.TextColor3 = RING_COLOR
	text.TextStrokeTransparency = 0.5
	text.Parent = gui
	local note = Instance.new("TextLabel")
	note.Name = "PickNote"
	note.AnchorPoint = Vector2.new(0.5, 0)
	note.Position = UDim2.new(0.5, 0, 0, 70 + RING_SIZE / 2 + 8)
	note.Size = UDim2.fromOffset(320, 28)
	note.BackgroundTransparency = 1
	note.Font = Enum.Font.GothamBold
	note.TextSize = 18
	note.TextColor3 = RED
	note.TextStrokeTransparency = 0.5
	note.Text = ""
	note.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")
	return gui, ring, text, note
end

local function floorPointUnderCursor(): Vector3?
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil
	end
	local m = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(m.X, m.Y)
	if math.abs(ray.Direction.Y) < 1e-6 then
		return nil
	end
	local s = (Court.FLOOR_Y - ray.Origin.Y) / ray.Direction.Y
	if s <= 0 then
		return nil
	end
	return ray.Origin + ray.Direction * s
end

local function finish()
	mapToken += 1
	-- Always (a no-op without a map view): the view is set before the map is computed.
	CameraController:SetMapView(nil, Tune.get("Techniques.Stillpoint.MapTween"))
	local state = map
	if not state then
		return
	end
	map = nil
	for _, c in state.connections do
		c:Disconnect()
	end
	state.folder:Destroy()
	state.gui:Destroy()
end

local function render()
	local state = map
	if not state then
		return
	end
	local effect = Lighting:FindFirstChild(GRAY_EFFECT)
	if effect and effect:IsA("ColorCorrectionEffect") then
		effect.Saturation = -Config.Techniques.Stillpoint.MapGray
	end
	local left = math.max(0, state.payload.untilT - GameClock.realNow())
	local total = math.max(1e-3, Tune.get("Techniques.Stillpoint.FreezeTime"))
	local size = RING_SIZE * math.clamp(left / total, 0, 1)
	state.ring.Size = UDim2.fromOffset(size, size)
	state.countdown.Text = string.format("%.1f", left)
	local flashing = state.pickCell and os.clock() < state.flashUntil
	local hit = floorPointUnderCursor()
	local cell = if flashing
		then state.pickCell
		else hit and StillpointMath.snapToCell(hit, state.side, state.cellSize)
	if cell and state.drawn[cellKey(cell)] ~= nil then
		state.cursor.Transparency = CURSOR_TRANSPARENCY
		state.cursor.Color = if flashing then RED else CURSOR_COLOR
		state.cursor.Position = Vector3.new(cell.X, TILE_Y + 0.02, cell.Z)
	else
		state.cursor.Transparency = 1
	end
end

-- gameProcessed is ignored like InputController does (nothing on screen during the map takes clicks; Studio-injected
-- clicks arrive flagged processed). R-041: a click sends only when the pick state allows it (idle, or no answer
-- within Ball.PredictionTimeout); a rejected pick allows another click.
local function onClick(input: InputObject, _processed: boolean)
	local state = map
	if not state or input.UserInputType ~= Enum.UserInputType.MouseButton1 then
		return
	end
	local now = os.clock()
	local timeout, interval = Config.Ball.PredictionTimeout, Config.Techniques.Stillpoint.PickInterval
	if not StillpointMath.canSendPick(state.pick, now, timeout, interval) then
		return
	end
	local hit = floorPointUnderCursor()
	local cell = hit and StillpointMath.snapToCell(hit, state.side, state.cellSize)
	if not cell or state.drawn[cellKey(cell)] == nil then
		return
	end
	StillpointMath.pickSent(state.pick, now)
	state.pickCell = cell
	state.note.Text = ""
	local payload: Types.StillpointPickPayload = { target = cell }
	Net.StillpointPick():FireServer(payload)
	print(string.format("[NET] Stillpoint pick sent (%.2f, %.2f)", cell.X, cell.Z))
end

-- R-041: the server's answer to our pick (Net.TechniqueResult kind = "pick").
local function onResult(payload: Types.TechniqueResultPayload)
	local state = map
	if
		not state
		or type(payload) ~= "table"
		or payload.kind ~= "pick"
		or type(payload.result) ~= "string"
	then
		return
	end
	local ok = payload.result == "picked"
	StillpointMath.pickAnswered(state.pick, ok)
	if ok then
		print("[NET] Stillpoint pick accepted")
	else
		state.flashUntil = os.clock() + PICK_FLASH
		state.note.Text = `pick rejected: {payload.result}`
		print(`[NET] Stillpoint pick rejected {payload.result} (click again)`)
	end
end

local function begin(payload: Types.FreezePayload)
	finish()
	local token = mapToken
	local side = if type(payload.side) == "number"
		then payload.side
		else (if payload.contactPos.X < 0 then -1 else 1)
	local power = if type(payload.power) == "number" then payload.power else 1
	local cellSize = Tune.get("Techniques.Stillpoint.CellSize")
	-- The camera starts moving at once; the map is computed over a few frames (MapCellsPerFrame cells each) and drawn
	-- when done. `ms` = compute time only (the frame waits excluded); `frames` = frames it took.
	local centre = Vector3.new(-side * Court.halfLength() / 2, Court.FLOOR_Y, 0)
	local eye = centre + Vector3.new(0, Config.Techniques.Stillpoint.MapHeight, 0)
	CameraController:SetMapView(
		CFrame.lookAt(eye, centre, Vector3.new(0, 0, -side)),
		Tune.get("Techniques.Stillpoint.MapTween")
	)
	local ms, frames, worst = 0, 1, 0
	local sliceStart = os.clock()
	local function slice()
		local spent = (os.clock() - sliceStart) * 1000
		ms += spent
		worst = math.max(worst, spent)
		frames += 1
		task.wait()
		sliceStart = os.clock()
	end
	local cells = StillpointMath.coverage(
		payload.contactPos,
		side,
		power,
		defendersFor(
			side,
			if type(payload.gameT) == "number" then payload.gameT else GameClock.now(),
			payload.defenders
		),
		cellSize,
		Config.Techniques.Stillpoint.MapCellsPerFrame,
		slice
	)
	local last = (os.clock() - sliceStart) * 1000
	ms += last
	worst = math.max(worst, last)
	if token ~= mapToken then
		return -- the freeze ended while computing (finish already sent the camera back)
	end

	local folder = Instance.new("Folder")
	folder.Name = MAP_FOLDER
	local transparency = Config.Techniques.Stillpoint.TileTransparency
	local drawn: { [string]: boolean } = {}
	local blue = 0
	for _, c in cells do
		drawn[cellKey(c.pos)] = c.covered
		if c.covered then
			blue += 1
		end
	end
	for _, tile in StillpointMath.mergeTiles(cells, cellSize) do
		newPart(
			if tile.covered then "Blue" else "Red",
			if tile.covered then BLUE else RED,
			transparency,
			Vector3.new(cellSize, TILE_THICKNESS, tile.sizeZ),
			Vector3.new(tile.centre.X, TILE_Y, tile.centre.Z),
			folder
		)
	end
	local cursor = newPart(
		"Cursor",
		CURSOR_COLOR,
		1,
		Vector3.new(cellSize, CURSOR_THICKNESS, cellSize),
		Vector3.new(0, TILE_Y, 0),
		folder
	)
	folder.Parent = Workspace
	lastCells = drawn
	lastProbe = {
		cells = #cells,
		blue = blue,
		red = #cells - blue,
		ms = ms,
		side = side,
		contact = payload.contactPos,
	}
	print(
		string.format(
			"[NET] Stillpoint map: %d cells (%d blue / %d red) in %.1f ms over %d frames (worst frame %.1f ms)",
			#cells,
			blue,
			#cells - blue,
			ms,
			frames,
			worst
		)
	)

	local gui, ring, countdown, note = buildGui()
	local state: MapState = {
		payload = payload,
		side = side,
		cellSize = cellSize,
		drawn = drawn,
		folder = folder,
		cursor = cursor,
		gui = gui,
		ring = ring,
		countdown = countdown,
		note = note,
		pick = StillpointMath.newPickState(),
		pickCell = nil,
		flashUntil = 0,
		connections = {},
	}
	table.insert(state.connections, UserInputService.InputBegan:Connect(onClick))
	map = state
end

local function onFreezeEvent(payload: Types.FreezePayload)
	if type(payload) ~= "table" or typeof(payload.contactPos) ~= "Vector3" then
		return
	end
	if payload.active then
		if payload.hitterId == player.UserId and type(payload.untilT) == "number" then
			task.spawn(begin, payload)
		end
	else
		finish()
	end
end

function StillpointController:Init() end

function StillpointController:Start()
	Net.Freeze().OnClientEvent:Connect(onFreezeEvent)
	Net.TechniqueResult().OnClientEvent:Connect(onResult)
	GameClock.Changed:Connect(function(frozen: boolean)
		if not frozen then
			finish()
		end
	end)
	RunService:BindToRenderStep("NetStillpointMap", Enum.RenderPriority.Camera.Value + 2, render)

	if RunService:IsStudio() then
		local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
		folder.Name = "NetDebugClient"
		folder.Parent = ReplicatedStorage
		local probe = Instance.new("BindableFunction")
		probe.Name = "StillpointMapProbe"
		probe.OnInvoke = function(): Probe?
			return lastProbe
		end
		probe.Parent = folder
		local cellAt = Instance.new("BindableFunction")
		cellAt.Name = "StillpointCellAt"
		cellAt.OnInvoke = function(x: number, z: number): string
			local p = lastProbe
			if not p then
				return "none"
			end
			local cell = StillpointMath.snapToCell(
				Vector3.new(x, 0, z),
				p.side,
				Tune.get("Techniques.Stillpoint.CellSize")
			)
			local covered = if cell then lastCells[cellKey(cell)] else nil
			return if covered == nil then "none" elseif covered then "blue" else "red"
		end
		cellAt.Parent = folder
	end
end

return StillpointController
