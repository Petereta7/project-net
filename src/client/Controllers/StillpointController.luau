--!strict
-- StillpointController (T-068, GDD 3.12b Stillpoint part 2): the frozen hitter's coverage map and click.
--
-- On Net.Freeze { active = true } for our own UserId:
--   * defenders = the payload's `defenders` only (R-048: every player, bot and practice dummy the server holds, on the
--     other side), StillpointMath.defendersFromPayload: root from pos + facing, block box from the server's flag, receive
--     box only when grounded, hitbox x their Zone at the payload's gameT, airborne ones moved along their velocity.
--   * StillpointMath.coverage(contactPos, side, power, defenders, Stillpoint.CellSize), spread over frames
--     (Stillpoint.MapCellsPerFrame cells each) and timed: `[NET] Stillpoint map: N cells (B blue / R red) in X.X ms over
--     F frames (worst frame W ms)`. A map still computing when the freeze ends is dropped.
--   * tiles (StillpointMath.mergeTiles) as flat parts on the floor in Workspace.NetStillpointMap (local only): blue
--     covered / red open, Stillpoint.TileTransparency; a white tile under the cursor; the gray ColorCorrection is
--     at saturation -Stillpoint.MapGray for us so the colours still read (everyone else -1): FreezeController owns
--     the grade and its tween since T-194 part 3.
--   * CameraController:SetMapView (at once, before the map is computed): a top-down view over the opponent's half (net at the left of the screen) from
--     Stillpoint.MapHeight, tween Stillpoint.MapTween, cursor free; a countdown ring (shrinks to the untilT).
--   * LMB on a drawn cell -> Net.StillpointPick { target = cell centre }, `[NET] Stillpoint pick sent (x, z)`. Clicks
--     outside the drawn cells are ignored. T-194 part 3: the send plays StillpointFx's ice ripple on the cell. The map stays until the unfreeze. R-041: the server answers every pick
--     (TechniqueResult kind = "pick"); a reject flashes the cell red with the reason under the ring and allows another
--     click, as does no answer within Ball.PredictionTimeout (StillpointMath pick state).
--   * A-043 / R-041 / R-042 rules live in StillpointMath.defendersFromPayload (one helper for the client and bots).
-- R-246: the pick is predicted at the click. The payload carries `clientTime` = GameClock.realNow() at the click; when the
-- server's freeze is shown (GameClock.canPredictUnfreeze) and the cell has a path (TouchMath.buildSpikeTo from the held
-- contact at the payload's gameT, the server's builder), BallRenderer:PredictPick draws that spike at once and
-- GameClock.predictUnfreeze(click) lets the world go; the map and ring hide and the camera tweens back, the state kept.
-- Accepted -> the spike's echo (requestTime = clientTime) answers it, Net.Freeze inactive removes the map. Rejected / no
-- answer within Ball.PredictionTimeout -> cancelUnfreezePrediction + CancelPickPrediction: the freeze is shown again,
-- the ball held at the contact, the map back with today's red cell, and another click allowed. The server's timeout /
-- left / practice unfreeze while predicted -> its drop path wins (`[NET] Pick prediction lost to the <reason>`). A click
-- at / after the countdown's end is not sent (StillpointMath.clickTooLate): red cell + `[NET] Pick too late (countdown
-- over)`; the freeze runs to the server's timeout.
-- On the unfreeze (GameClock.Changed false, or Net.Freeze { active = false }): everything above is removed and the
-- camera tweens back (not on the predicted release's Changed(false): the map waits for the answer).
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.StillpointMapProbe (BindableFunction () -> table?)
-- returns the last map { cells, blue, red, ms, side, contact } and StillpointCellAt (BindableFunction (x, z) ->
-- "blue" | "red" | "none") the colour of the cell under a floor point; StillpointPickDebug (BindableFunction (x, z) ->
-- string) runs the click's path at that floor point (R-246 rows under the T-107 lock).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local Court = require(ReplicatedStorage.Shared.Court)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local JumpMath = require(ReplicatedStorage.Shared.JumpMath)
local Net = require(ReplicatedStorage.Shared.Net)
local StillpointMath = require(ReplicatedStorage.Shared.StillpointMath)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local BallRenderer = require(script.Parent.BallRenderer)
local CameraController = require(script.Parent.CameraController)
local InputController = require(script.Parent.InputController)
local StillpointFx = require(script.Parent.StillpointFx)

local MAP_FOLDER = "NetStillpointMap"
local BLUE = Color3.fromRGB(40, 110, 255)
local RED = Color3.fromRGB(235, 45, 45)
local CURSOR_COLOR = Color3.fromRGB(255, 255, 255)
local TILE_Y = 0.04 -- studs above the floor (no z-fighting with the court lines)
local TILE_THICKNESS = 0.05
local CURSOR_THICKNESS = 0.08
local CURSOR_TRANSPARENCY = 0.25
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
	predicted: boolean, -- R-246: our pick's release is predicted (map hidden, waiting for the answer)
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

-- R-048: the map's defenders come only from the server's freeze payload (players, bots, dummies:
-- StillpointMath.defendersFromPayload), with the floated jump's gravity for the airborne ones' motion.
local function defendersFor(side: number, gameT: number, defs: unknown): { StillpointMath.Defender }
	-- T-241: both jump kinds' floats (an entry with `run` floats with the running cut)
	local gravity = JumpMath.gravityOf(
		Tune.get("Jump.FloatTime"),
		Workspace.Gravity,
		Tune.get("Jump.FloatGravityCut"),
		Tune.get("Jump.RunFloatGravityCut")
	)
	return StillpointMath.defendersFromPayload(defs, side, gameT, gravity)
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

-- The map's top-down camera over the opponent's half of a hitter on `side`.
local function mapView(side: number): CFrame
	local centre = Vector3.new(-side * Court.halfLength() / 2, Court.FLOOR_Y, 0)
	local eye = centre + Vector3.new(0, Config.Techniques.Stillpoint.MapHeight, 0)
	return CFrame.lookAt(eye, centre, Vector3.new(0, 0, -side))
end

-- R-246: hide / show the map while our pick's release is predicted (the state stays for a reject).
local function suspend(state: MapState, on: boolean)
	state.folder.Parent = if on then nil else Workspace
	state.gui.Enabled = not on
	CameraController:SetMapView(
		if on then nil else mapView(state.side),
		Tune.get("Techniques.Stillpoint.MapTween")
	)
end

-- R-246: the predicted pick failed (rejected / no answer): the freeze is shown again, the ball held at the contact,
-- the map back. Returns true when a prediction was dropped.
local function dropPrediction(state: MapState, reason: string): boolean
	if not state.predicted then
		return false
	end
	state.predicted = false
	if not GameClock.cancelUnfreezePrediction() then
		return false -- the server's attribute already ended the freeze: its own end path draws the ball
	end
	BallRenderer:CancelPickPrediction(state.payload.contactPos, reason)
	suspend(state, false)
	print(`[NET] Pick prediction dropped ({reason}): frozen again at the contact`)
	return true
end

local function render()
	local state = map
	if not state then
		return
	end
	if
		state.predicted
		and state.pick.phase == "waiting"
		and os.clock() - (state.pick.sentAt or 0) > Config.Ball.PredictionTimeout
	then
		dropPrediction(state, "timeout") -- the pick state allows another click (canSendPick)
	end
	if state.predicted then
		return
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
-- The click's whole path from a floor point (the mouse's, or the Studio debug bridge's under the T-107 lock); returns
-- what it did, for the bridge: "no_map" | "waiting" | "predicted_waiting" | "no_cell" | "too_late" | "sent" |
-- "sent_predicted".
local function pickAt(hit: Vector3?): string
	local state = map
	if not state then
		return "no_map"
	end
	local now = os.clock()
	local timeout, interval = Config.Ball.PredictionTimeout, Config.Techniques.Stillpoint.PickInterval
	if not StillpointMath.canSendPick(state.pick, now, timeout, interval) then
		return "waiting"
	end
	if state.predicted then
		return "predicted_waiting" -- R-246: the world already runs on our pick; a second click waits for its answer
	end
	local cell = hit and StillpointMath.snapToCell(hit, state.side, state.cellSize)
	if not cell or state.drawn[cellKey(cell)] == nil then
		return "no_cell"
	end
	local clickReal = GameClock.realNow()
	if StillpointMath.clickTooLate(clickReal, state.payload.untilT) then
		-- R-246 item 5: the countdown is over: nothing is sent, the freeze runs to the server's timeout
		state.pickCell = cell
		state.flashUntil = os.clock() + PICK_FLASH
		state.note.Text = "too late"
		print("[NET] Pick too late (countdown over)")
		return "too_late"
	end
	StillpointMath.pickSent(state.pick, now)
	state.pickCell = cell
	state.note.Text = ""
	local payload: Types.StillpointPickPayload = { target = cell, clientTime = clickReal }
	Net.StillpointPick():FireServer(payload)
	StillpointFx:Pick(cell) -- T-194 part 3
	print(string.format("[NET] Stillpoint pick sent (%.2f, %.2f)", cell.X, cell.Z))
	-- R-246: predict the release at the click on the map's own path for that cell (the server's builder)
	local gameT = state.payload.gameT
	local power = if type(state.payload.power) == "number" then state.payload.power else 1
	local path = if type(gameT) == "number" and GameClock.canPredictUnfreeze()
		then TouchMath.buildSpikeTo(state.payload.contactPos, cell, power, state.side, gameT)
		else nil
	if path and gameT then
		BallRenderer:PredictPick(path, clickReal, gameT)
		if GameClock.predictUnfreeze(clickReal) then
			state.predicted = true
			suspend(state, true)
			print(string.format("[NET] Pick predicted: released at the click (%.3f)", clickReal))
			return "sent_predicted"
		else
			BallRenderer:CancelPickPrediction(state.payload.contactPos, "refused")
		end
	end
	return "sent"
end

local function onClick(input: InputObject, _processed: boolean)
	if
		not map
		or input.UserInputType ~= Enum.UserInputType.MouseButton1
		or InputController:IsInputLocked()
	then
		return -- T-107: a real click never picks while the test lock is on
	end
	pickAt(floorPointUnderCursor())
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
		dropPrediction(state, `rejected {payload.result}`) -- R-246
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
	CameraController:SetMapView(mapView(side), Tune.get("Techniques.Stillpoint.MapTween"))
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
		predicted = false,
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
		local state = map
		if state and state.predicted and payload.reason ~= "pick" then
			-- R-246: the server ended the freeze another way while our pick was predicted: its drop path wins
			print(`[NET] Pick prediction lost to the {payload.reason}`)
		end
		finish()
	end
end

function StillpointController:Init() end

function StillpointController:Start()
	Net.Freeze().OnClientEvent:Connect(onFreezeEvent)
	Net.TechniqueResult().OnClientEvent:Connect(onResult)
	GameClock.Changed:Connect(function(frozen: boolean)
		if not frozen and not GameClock.isReleasePredicted() then
			finish() -- R-246: a predicted release keeps the map (hidden) until the answer
		end
	end)
	RunService:BindToRenderStep(
		"NetStillpointMap",
		Enum.RenderPriority.Camera.Value + 2,
		PerfProbe.wrap("StillpointController.render", render)
	)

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
		-- R-246 rows: the click's own path (prediction included) at a floor point, for the harness under the T-107 lock
		-- (a real click never picks while it is on).
		local pickDebug = Instance.new("BindableFunction")
		pickDebug.Name = "StillpointPickDebug"
		pickDebug.OnInvoke = function(x: number, z: number): string
			if type(x) ~= "number" or type(z) ~= "number" or x ~= x or z ~= z then
				return "bad_args"
			end
			return pickAt(Vector3.new(x, 0, z))
		end
		pickDebug.Parent = folder
	end
end

return StillpointController
