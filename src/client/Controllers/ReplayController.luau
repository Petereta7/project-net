--!strict
-- ReplayController (T-087 step 1): the replay menu, download, playback, HUD and free camera (GDD 3.14).
--
-- Plays back RECORDED server state (T-086's ReplayTrack): rigs are posed from the recorded roots, the ball from the
-- recorded BallTrajectory payloads at the clock's gameT (ReplayView.ballAt; check-track fallback). Nothing is simulated.
-- Rig poses (T-087 step 2, spec 1): BodyAnimator animates each rig through the remote-character path from an
-- AnimSource.replay of its actor (recorded NetPose / airborne / root / touches), stepped once per recorded frame
-- (BodyAnimator:ReplayShow). Rigs keep only the root anchored so the joints move the limbs, as a live bot rig.
-- Limits: Roblox's walk / run tracks don't play on replay rigs (no Animator tracks, so a running "None" hold shows the
-- template legs).
-- Buffered start (T-087): chunks feed a ReplayTrack.stream (events come first in the layout); playback starts at frame 1
-- once Config.Replay.BufferSeconds of the round are in (or all of it) and the rest keeps arriving: the track's frames,
-- the clock, the ball cache, the animation checkpoints and the timeline markers grow in place. Playing into the last
-- downloaded frame holds there ("buffering") until more arrives; the timeline shows the downloaded part.
--
-- States: closed → list (the owner menu's Tools > Replay, ReplayController:Toggle; T-118) → loading (click a row; progress bar) → playing (the stage) → Esc /
-- Backspace back to the list → Esc / Backspace / H closes. H closes from anywhere.
--   * Open: ReplayState {open = true} (server: Player.NetInReplay → touches rejected `in_replay`, tosses ignored, the
--     Bots serve held while everyone is in a replay), ReplayList; InputController menu mode "Replay" (every gameplay
--     action ignored), the character's controls disabled (PlayerModule), mouse free for the list.
--   * Playing: the live world hidden locally (LocalTransparencyModifier on every live character / bot / dummy part and
--     decal, their name tags off, BallRenderer:SetHidden, ContactFeedback:SetMuted), rigs cloned from
--     ReplicatedStorage.ReplayRigs into the client-only Workspace.ReplayStage, CameraController:SetExternal(free camera).
--   * Every frame: ReplayClock.advance(real dt) → view (k0, k1, alpha, gameT) → each rig's root = ReplayTrack.blend, the
--     ball = ReplayView.ballAt (+ a shadow), the freeze gray (a local ColorCorrectionEffect between a recorded freeze
--     and its unfreeze) and the Stillpoint pick marker; moving forward plays the recorded touches' puff / thump.
--   * Keys (playing): Space play / pause, , / . one frame (held: Config.Replay.StepRepeatHz), [ / ] speed, ← / →
--     previous / next touch, Home restart; timeline click / drag scrubs. Free camera: WASD along look / right, E / Q up
--     / down, mouse look (cursor locked; LeftAlt frees it), Shift × 3, Ctrl × 0.25, wheel = base speed (ReplayCam).
--   * Close runs on every exit: H / Esc, our respawn (CharacterAdded), the server clearing NetInReplay (a practice / Bots
--     mode change, ReplayService:ClearAll), a download that stops arriving (Config.Replay.FetchTimeout → "replay
--     expired"; the server ignores a fetch for an evicted round). It restores the camera, controls, input mode, the live
--     view and sound, destroys ReplayStage and sends ReplayState {open = false}.
--   * Requests are paced by ReplayView.pacer (the server's own bucket), so none is dropped as over the rate.
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.ReplayDebug (BindableFunction):
--   ("open") / ("close") / ("state") → state string; ("rounds") → { roundId } of the last list;
--   ("play", roundId) → starts the download (state "loading" until it plays);
--   ("frame", k) → pauses on frame k, renders it and returns { k, n, gameT, roots = { [actorKey] = Vector3 }, ball,
--     joints = { [actorKey] = { [joint] = CFrame components } } } (T-087 pose determinism row);
--   ("touches") → the touch frame indexes.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local AnimSource = require(ReplicatedStorage.Shared.AnimSource)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local BallSim = require(ReplicatedStorage.Shared.BallSim)
local Config = require(ReplicatedStorage.Shared.Config)
local Court = require(ReplicatedStorage.Shared.Court)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Net = require(ReplicatedStorage.Shared.Net)
local ReplayCam = require(ReplicatedStorage.Shared.ReplayCam)
local ReplayClock = require(ReplicatedStorage.Shared.ReplayClock)
local ReplayStore = require(ReplicatedStorage.Shared.ReplayStore)
local ReplayTrack = require(ReplicatedStorage.Shared.ReplayTrack)
local ReplayView = require(ReplicatedStorage.Shared.ReplayView)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Types = require(ReplicatedStorage.Shared.Types)
local BallRenderer = require(script.Parent.BallRenderer)
local BodyAnimator = require(script.Parent.BodyAnimator)
local CameraController = require(script.Parent.CameraController)
local ContactFeedback = require(script.Parent.ContactFeedback)
local ChatFocus = require(script.Parent.Parent.ChatFocus)
local InputController = require(script.Parent.InputController)
local Toast = require(script.Parent.Parent.Toast)

local ReplayController = {}

local R = Config.Replay
local player = Players.LocalPlayer
local MENU_OWNER = "Replay"
local STAGE_NAME = "ReplayStage"
local RIGS_FOLDER = "ReplayRigs"
local LIVE_FOLDERS = { "NetBots", "NetDummies" }
local BALL_COLOR = Color3.fromRGB(255, 220, 60)
local MARKER_COLORS: { [string]: Color3 } = {
	touch = Color3.fromRGB(255, 255, 255),
	freeze = Color3.fromRGB(170, 90, 255),
	point = Color3.fromRGB(255, 200, 40),
}

type State = "closed" | "list" | "loading" | "playing"
type Rig = { model: Model, offset: CFrame, shown: boolean }
type Freeze = { k0: number, k1: number, pick: Vector3?, pickK: number? }

local state: State = "closed"
local pacer = ReplayView.pacer(R.RequestsPerSecond)
local outbox: { { remote: RemoteEvent, payload: any } } = {}
local rounds: { ReplayTrack.Header } = {}
local download: ReplayView.Download? = nil
local lastArrival = 0 -- real time of the last chunk (download timeout)
local clickedAt = 0 -- real time of the click that started the download (start delay log)

-- Playback
local track: ReplayTrack.Track? = nil
local clock: ReplayClock.Clock? = nil
local ballCache: ReplayView.BallCache? = nil
local freezes: { Freeze } = {}
local rigs: { [number]: Rig } = {}
local stage: Folder? = nil
local replayBall: Part? = nil
local replayShadow: Part? = nil
local pickMarker: Part? = nil
local gray: ColorCorrectionEffect? = nil
local cam: ReplayCam.Cam = ReplayCam.start("A")
local lastK = 0
type Held = { since: number, fired: number, dir: number }
local stepHeld: Held? = nil
local dragging = false

-- Live view hiding
local savedDisplay: { [Humanoid]: Enum.HumanoidDisplayDistanceType } = {}

-- UI
local gui: ScreenGui
local listFrame: Frame
local listScroll: ScrollingFrame
local listStatus: TextLabel
local hud: Frame
local hudLabel: TextLabel
local scoreLabel: TextLabel
local bar: Frame
local barFill: Frame
local barLoaded: Frame
local playhead: Frame
local markerHolder: Frame
local progressBar: Frame
local progressFill: Frame
-- T-139 suspect 11: the score line's per-track timeline and what the label shows now.
local scoreShown: { track: ReplayTrack.Track?, timeline: { number }, label: TextLabel?, a: number?, b: number? } =
	{ timeline = {} }

-- Requests ----------------------------------------------------------------------------------------------------------

local function send(remote: RemoteEvent, payload: any)
	table.insert(outbox, { remote = remote, payload = payload })
end

local function flushOutbox()
	while outbox[1] and ReplayView.take(pacer, GameClock.realNow()) do
		local item = table.remove(outbox, 1) :: { remote: RemoteEvent, payload: any }
		item.remote:FireServer(item.payload)
	end
end

-- Live view ---------------------------------------------------------------------------------------------------------

local function liveModels(): { Instance }
	local out: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(out, p.Character)
		end
	end
	for _, name in LIVE_FOLDERS do
		local f = Workspace:FindFirstChild(name)
		if f then
			table.insert(out, f)
		end
	end
	return out
end

-- T-139 suspect 11: per live root, the parts / decals and humanoids setLiveHidden(true) writes, rebuilt only after the
-- root's descendants change (DescendantAdded / DescendantRemoving), so playback runs no GetDescendants per frame.
type HideEntry = {
	parts: { Instance },
	humanoids: { Humanoid },
	dirty: boolean,
	conns: { RBXScriptConnection },
}
local hideCache: { [Instance]: HideEntry } = {}
local hideSeen: { [Instance]: boolean } = {}

local function newHideEntry(root: Instance): HideEntry
	local entry: HideEntry = { parts = {}, humanoids = {}, dirty = true, conns = {} }
	local function mark()
		entry.dirty = true
	end
	table.insert(entry.conns, root.DescendantAdded:Connect(mark))
	table.insert(entry.conns, root.DescendantRemoving:Connect(mark))
	hideCache[root] = entry
	return entry
end

local function hideEntry(root: Instance): HideEntry
	local e = hideCache[root] or newHideEntry(root)
	if e.dirty then
		e.dirty = false
		table.clear(e.parts)
		table.clear(e.humanoids)
		for _, d in root:GetDescendants() do
			if d:IsA("BasePart") or d:IsA("Decal") then
				table.insert(e.parts, d)
			elseif d:IsA("Humanoid") then
				table.insert(e.humanoids, d)
			end
		end
	end
	return e
end

local function dropHideCache(keep: { [Instance]: boolean }?)
	for root, e in hideCache do
		if not (keep and keep[root]) then
			for _, c in e.conns do
				c:Disconnect()
			end
			hideCache[root] = nil
		end
	end
end

-- hide = true: every live body part / decal invisible locally and name tags off; false: restored.
local function setLiveHidden(hide: boolean)
	local m = if hide then 1 else 0
	if hide then
		-- cached lists; a write only where the value differs (same end state as writing every part every frame)
		table.clear(hideSeen)
		for _, root in liveModels() do
			hideSeen[root] = true
			local e = hideEntry(root)
			for _, d in e.parts do
				if (d :: any).LocalTransparencyModifier ~= m then
					(d :: any).LocalTransparencyModifier = m
				end
			end
			for _, h in e.humanoids do
				if savedDisplay[h] == nil then
					savedDisplay[h] = h.DisplayDistanceType
				end
				if h.DisplayDistanceType ~= Enum.HumanoidDisplayDistanceType.None then
					h.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
				end
			end
		end
		dropHideCache(hideSeen) -- roots gone since last frame (a respawned character's old model)
		BallRenderer:SetHidden(hide)
		ContactFeedback:SetMuted(hide)
		return
	end
	dropHideCache(nil)
	for _, root in liveModels() do
		for _, d in root:GetDescendants() do
			if d:IsA("BasePart") or d:IsA("Decal") then
				(d :: any).LocalTransparencyModifier = m
			elseif d:IsA("Humanoid") then
				if hide then
					if savedDisplay[d] == nil then
						savedDisplay[d] = d.DisplayDistanceType
					end
					d.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
				end
			end
		end
	end
	if not hide then
		for h, v in savedDisplay do
			if h.Parent then
				h.DisplayDistanceType = v
			end
		end
		table.clear(savedDisplay)
	end
	BallRenderer:SetHidden(hide)
	ContactFeedback:SetMuted(hide)
end

-- T-107: through InputController's owner set, so closing the replay can't re-enable controls the test lock holds off.
local function setControls(enabled: boolean)
	InputController:BlockControls("Replay", not enabled)
end

-- Stage -------------------------------------------------------------------------------------------------------------

local function makePart(name: string, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Parent = parent
	return part
end

local function buildRig(actor: ReplayTrack.Actor): Rig?
	local folder = ReplicatedStorage:FindFirstChild(RIGS_FOLDER)
	local template = folder and folder:FindFirstChild(actor.rigTemplate)
	if not template or not template:IsA("Model") then
		warn(`[NET] Replay: no rig template {actor.rigTemplate} for {actor.name}`)
		return nil
	end
	local model = template:Clone()
	model.Name = actor.name
	local root = model:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		model:Destroy()
		return nil
	end
	-- Only the root is anchored (pivoted every frame): the limbs hang on their joints (Motor6D, or AnimationConstraint
	-- with the Avatar Joint Upgrade, T-159 item 1), so BodyAnimator's joint Transforms move them (an all-anchored model
	-- ignores its joints).
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = d == root
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.EvaluateStateMachine = false -- client-only rig: no state machine / physics of its own
	end
	model.PrimaryPart = root
	local offset = model:GetPivot():ToObjectSpace(root.CFrame)
	return { model = model, offset = offset, shown = false }
end

local function freezeSpans(t: ReplayTrack.Track): { Freeze }
	local out: { Freeze } = {}
	local open: Freeze? = nil
	for _, e in t.events do
		local k = e.k or 1
		if e.kind == "freeze" then
			local f: Freeze = { k0 = k, k1 = math.max(#t.frames, t.header.frameCount or 0) }
			open = f
			table.insert(out, f)
		elseif e.kind == "unfreeze" and open then
			open.k1 = k
			open = nil
		elseif e.kind == "pick" and open and typeof(e.value) == "Vector3" then
			open.pick = e.value
			open.pickK = k
		end
	end
	return out
end

local function destroyStage()
	if stage then
		stage:Destroy()
	end
	stage, replayBall, replayShadow, pickMarker = nil, nil, nil, nil
	table.clear(rigs)
	if gray then
		gray:Destroy()
		gray = nil
	end
	BodyAnimator:ReplayEnd()
	track, clock, ballCache = nil, nil, nil
	table.clear(freezes)
	stepHeld, dragging = nil, false
	for _, child in markerHolder:GetChildren() do
		child:Destroy()
	end
end

-- Rendering ---------------------------------------------------------------------------------------------------------

local function playEvents(t: ReplayTrack.Track, fromK: number, toK: number)
	if toK <= fromK then
		return
	end
	for _, e in t:eventsIn(fromK + 1, toK) do
		if e.kind == "touch" and typeof(e.value) == "Vector3" and type(e.name) == "string" then
			ContactFeedback:ReplayTouch(e.name :: Types.TouchKind, e.value)
		end
	end
end

local function renderFrame()
	local t, c = track, clock
	if not t or not c or not stage then
		return
	end
	local k0, k1, alpha, gameT = ReplayClock.view(c)
	for i, rig in rigs do
		local cf = ReplayTrack.blend(t, i, k0, k1, alpha)
		if cf then
			rig.model:PivotTo(cf * rig.offset:Inverse())
			if not rig.shown then
				rig.model.Parent = stage
				rig.shown = true
			end
		elseif rig.shown then
			rig.model.Parent = nil
			rig.shown = false
		end
	end
	BodyAnimator:ReplayShow(k0) -- T-087 spec 1: limbs posed for the shown recorded frame
	local pos = if ballCache then ReplayView.ballAt(ballCache, k0, k1, alpha, gameT) else nil
	local b, sh = replayBall, replayShadow
	if b and sh then
		if pos then
			b.CFrame = CFrame.new(pos)
			b.Transparency = 0
			local diameter, transparency = BallSim.shadow(pos.Y - BallSim.floorContactY())
			sh.Size = Vector3.new(0.02, diameter, diameter)
			sh.CFrame = CFrame.new(pos.X, Court.FLOOR_Y + 0.02, pos.Z) * CFrame.Angles(0, 0, math.pi / 2)
			sh.Transparency = transparency
		else
			b.Transparency = 1
			sh.Transparency = 1
		end
	end
	local frozen, pick = false, nil
	for _, f in freezes do
		if k0 >= f.k0 and k0 < f.k1 then
			frozen = true
			if f.pick and f.pickK and k0 >= f.pickK then
				pick = f.pick
			end
		end
	end
	if gray then
		gray.Enabled = frozen
	end
	if pickMarker then
		if pick then
			pickMarker.CFrame = CFrame.new(pick.X, Court.FLOOR_Y + 0.05, pick.Z)
				* CFrame.Angles(0, 0, math.pi / 2)
			pickMarker.Transparency = 0.2
		else
			pickMarker.Transparency = 1
		end
	end
	-- HUD
	local realT = ReplayClock.realNow(c)
	local speed = string.format("%gx", c.speed)
	local mode = if ReplayClock.buffering(c) then "buffering" elseif c.playing then "playing" else "paused"
	hudLabel.Text = `{ReplayView.frameLabel(t, k0, realT)}   {mode} {speed}`
	-- T-139 suspect 11: score events decoded once per track; the label is rewritten only when its text would change
	local sc = scoreShown
	if sc.track ~= t then
		sc.track, sc.timeline, sc.label = t, ReplayView.scoreTimeline(t), nil
	end
	local scoreA, scoreB = ReplayView.scoreFrom(sc.timeline, t.header.scoreBefore, k0)
	if sc.label ~= scoreLabel or sc.a ~= scoreA or sc.b ~= scoreB then
		sc.label, sc.a, sc.b = scoreLabel, scoreA, scoreB
		scoreLabel.Text = `Replay #{t.header.roundId}   A {scoreA} - {scoreB} B`
	end
	local x = ReplayView.fractionAtReal(t, realT)
	barFill.Size = UDim2.fromScale(x, 1)
	barLoaded.Size = UDim2.fromScale(ReplayView.loadedFraction(t), 1)
	playhead.Position = UDim2.fromScale(x, 0.5)
end

-- UI ----------------------------------------------------------------------------------------------------------------

local function label(parent: Instance, name: string, text: string, size: UDim2, pos: UDim2): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.Text = text
	l.Size = size
	l.Position = pos
	l.BackgroundTransparency = 1
	l.TextColor3 = Color3.new(1, 1, 1)
	l.Font = Enum.Font.GothamMedium
	l.TextSize = 16
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Parent = parent
	return l
end

local function updateCursor()
	if state == "playing" and not UserInputService:IsKeyDown(Enum.KeyCode.LeftAlt) and not dragging then
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		UserInputService.MouseIconEnabled = false
	else
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
	end
end

local function cameraStep(camera: Camera, dt: number)
	updateCursor()
	-- T-107: the free camera follows real keys / mouse only when the test input lock is off.
	if state == "playing" and not InputController:IsInputLocked() then
		if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
			local delta = UserInputService:GetMouseDelta()
			ReplayCam.look(cam, delta.X, delta.Y)
		end
		local function axis(pos: Enum.KeyCode, neg: Enum.KeyCode): number
			return (if UserInputService:IsKeyDown(pos) then 1 else 0)
				- (if UserInputService:IsKeyDown(neg) then 1 else 0)
		end
		local move = Vector3.new(
			axis(Enum.KeyCode.D, Enum.KeyCode.A),
			axis(Enum.KeyCode.E, Enum.KeyCode.Q),
			axis(Enum.KeyCode.W, Enum.KeyCode.S)
		)
		local mul = ReplayCam.multiplier(
			UserInputService:IsKeyDown(Enum.KeyCode.LeftShift),
			UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
		)
		ReplayCam.step(cam, move, dt, mul)
	end
	camera.CFrame = ReplayCam.cframe(cam)
	camera.Focus = CFrame.new(cam.pos + camera.CFrame.LookVector * 10)
end

local function showList()
	listFrame.Visible = state == "list" or state == "loading"
	hud.Visible = state == "playing"
	progressBar.Visible = state == "loading"
	for _, child in listScroll:GetChildren() do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end
	if state ~= "list" and state ~= "loading" then
		return
	end
	listStatus.Text = if #rounds == 0
		then "No rounds recorded yet (Bots / practice rounds are recorded)."
		else "Click a round to watch it. Esc / H closes."
	for i, h in rounds do
		local row = Instance.new("TextButton")
		row.Name = `Round{h.roundId}`
		row.Size = UDim2.new(1, -8, 0, 28)
		row.LayoutOrder = i
		row.BackgroundColor3 = Color3.fromRGB(40, 40, 48)
		row.BorderSizePixel = 0
		row.TextColor3 = Color3.new(1, 1, 1)
		row.Font = Enum.Font.Gotham
		row.TextSize = 16
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.Text = "  " .. ReplayView.rowText(h)
		row.Parent = listScroll
		local id = h.roundId
		row.Activated:Connect(function()
			ReplayController:Play(id)
		end)
	end
end

local function buildMarkers(t: ReplayTrack.Track)
	for _, m in ReplayView.markers(t) do
		local f = Instance.new("Frame")
		f.Name = m.kind
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.fromScale(m.x, 0.5)
		f.Size = UDim2.new(0, if m.kind == "touch" then 2 else 4, 1, 6)
		f.BackgroundColor3 = MARKER_COLORS[m.kind] or Color3.new(1, 1, 1)
		f.BorderSizePixel = 0
		f.ZIndex = 3
		f.Parent = markerHolder
	end
end

local function buildGui()
	gui = Instance.new("ScreenGui")
	gui.Name = "NetReplay"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 15
	gui.Enabled = false

	listFrame = Instance.new("Frame")
	listFrame.Name = "List"
	listFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	listFrame.Position = UDim2.fromScale(0.5, 0.5)
	listFrame.Size = UDim2.fromOffset(460, 420)
	listFrame.BackgroundColor3 = Color3.fromRGB(20, 20, 26)
	listFrame.BackgroundTransparency = 0.1
	listFrame.BorderSizePixel = 0
	listFrame.Parent = gui
	label(listFrame, "Title", "Replays (this session)", UDim2.new(1, -20, 0, 30), UDim2.fromOffset(10, 6)).TextSize =
		20
	listStatus = label(listFrame, "Status", "", UDim2.new(1, -20, 0, 20), UDim2.fromOffset(10, 36))
	listStatus.TextSize = 14
	listScroll = Instance.new("ScrollingFrame")
	listScroll.Name = "Rounds"
	listScroll.Position = UDim2.fromOffset(10, 62)
	listScroll.Size = UDim2.new(1, -20, 1, -100)
	listScroll.BackgroundTransparency = 1
	listScroll.BorderSizePixel = 0
	listScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	listScroll.CanvasSize = UDim2.new()
	listScroll.ScrollBarThickness = 6
	listScroll.Parent = listFrame
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = listScroll
	progressBar = Instance.new("Frame")
	progressBar.Name = "Progress"
	progressBar.Position = UDim2.new(0, 10, 1, -30)
	progressBar.Size = UDim2.new(1, -20, 0, 14)
	progressBar.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
	progressBar.BorderSizePixel = 0
	progressBar.Parent = listFrame
	progressFill = Instance.new("Frame")
	progressFill.Size = UDim2.fromScale(0, 1)
	progressFill.BackgroundColor3 = Color3.fromRGB(120, 200, 255)
	progressFill.BorderSizePixel = 0
	progressFill.Parent = progressBar

	hud = Instance.new("Frame")
	hud.Name = "Hud"
	hud.AnchorPoint = Vector2.new(0.5, 1)
	hud.Position = UDim2.new(0.5, 0, 1, -16)
	hud.Size = UDim2.new(0.7, 0, 0, 86)
	hud.BackgroundColor3 = Color3.fromRGB(20, 20, 26)
	hud.BackgroundTransparency = 0.3
	hud.BorderSizePixel = 0
	hud.Visible = false
	hud.Parent = gui
	scoreLabel = label(hud, "Score", "", UDim2.new(1, -20, 0, 22), UDim2.fromOffset(10, 4))
	hudLabel = label(hud, "Frame", "", UDim2.new(1, -20, 0, 20), UDim2.fromOffset(10, 26))
	hudLabel.TextSize = 14
	local keys = label(
		hud,
		"Keys",
		"Space play  , . frame  [ ] speed  ← → touch  Home restart  WASD/E/Q fly  Shift/Ctrl speed  Alt cursor  Esc list",
		UDim2.new(1, -20, 0, 16),
		UDim2.new(0, 10, 1, -18)
	)
	keys.TextSize = 12
	keys.TextColor3 = Color3.fromRGB(190, 190, 200)
	bar = Instance.new("Frame")
	bar.Name = "Timeline"
	bar.Position = UDim2.fromOffset(10, 50)
	bar.Size = UDim2.new(1, -20, 0, 10)
	bar.BackgroundColor3 = Color3.fromRGB(60, 60, 70)
	bar.BorderSizePixel = 0
	bar.Active = true
	bar.Parent = hud
	barLoaded = Instance.new("Frame") -- the downloaded part of the round (buffered start)
	barLoaded.Name = "Loaded"
	barLoaded.Size = UDim2.fromScale(1, 1)
	barLoaded.BackgroundColor3 = Color3.fromRGB(85, 85, 100)
	barLoaded.BorderSizePixel = 0
	barLoaded.Parent = bar
	barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(0, 1)
	barFill.BackgroundColor3 = Color3.fromRGB(110, 110, 130)
	barFill.BorderSizePixel = 0
	barFill.Parent = bar
	markerHolder = Instance.new("Frame")
	markerHolder.Name = "Markers"
	markerHolder.Size = UDim2.fromScale(1, 1)
	markerHolder.BackgroundTransparency = 1
	markerHolder.Parent = bar
	playhead = Instance.new("Frame")
	playhead.Name = "Playhead"
	playhead.AnchorPoint = Vector2.new(0.5, 0.5)
	playhead.Size = UDim2.new(0, 4, 1, 12)
	playhead.BackgroundColor3 = Color3.fromRGB(255, 90, 90)
	playhead.BorderSizePixel = 0
	playhead.ZIndex = 4
	playhead.Parent = bar
	gui.Parent = player:WaitForChild("PlayerGui")
end

local function scrubAt(screenX: number)
	local t, c = track, clock
	if not t or not c then
		return
	end
	local x = (screenX - bar.AbsolutePosition.X) / math.max(1, bar.AbsoluteSize.X)
	ReplayClock.scrubToReal(c, ReplayView.realAtFraction(t, x))
	lastK = c.k
end

-- Transitions -------------------------------------------------------------------------------------------------------

local function requestList()
	send(Net.ReplayList(), {})
end

local function leavePlayback()
	if state ~= "playing" then
		return
	end
	CameraController:SetExternal(nil)
	setLiveHidden(false)
	destroyStage()
end

function ReplayController:Open()
	if state ~= "closed" or not R.Enabled then
		return
	end
	state = "list"
	gui.Enabled = true
	InputController:SetMenuOpen(true, MENU_OWNER)
	setControls(false)
	send(Net.ReplayState(), { open = true })
	requestList()
	showList()
end

-- Back to the list (from playing / loading).
function ReplayController:Back()
	if state == "playing" then
		leavePlayback()
	end
	download = nil
	state = "list"
	requestList()
	showList()
end

-- `why`: a toast for exits the player didn't choose (nil = none).
function ReplayController:Close(why: string?)
	if state == "closed" then
		return
	end
	leavePlayback()
	download = nil
	state = "closed"
	gui.Enabled = false
	InputController:SetMenuOpen(false, MENU_OWNER)
	setControls(true)
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true
	send(Net.ReplayState(), { open = false })
	if why then
		Toast.show(why)
	end
end

function ReplayController:Play(roundId: number)
	if state ~= "list" then
		return
	end
	state = "loading"
	download = ReplayView.download(roundId)
	lastArrival = GameClock.realNow()
	clickedAt = lastArrival
	progressFill.Size = UDim2.fromScale(0, 1)
	listStatus.Text = `Downloading round #{roundId}...`
	send(Net.ReplayFetch(), { roundId = roundId })
	showList()
end

local function startPlayback(t: ReplayTrack.Track, complete: boolean)
	state = "playing"
	track = t
	clock = ReplayClock.new(t:realTimes(), t:gameTimes(), t:touchFrames())
	ReplayClock.grow(clock :: ReplayClock.Clock, t:realTimes(), t:gameTimes(), complete)
	ballCache = ReplayView.ballCache(t)
	freezes = freezeSpans(t)
	local f = Instance.new("Folder")
	f.Name = STAGE_NAME
	stage = f
	for i, actor in t.header.actors do
		local rig = buildRig(actor)
		if rig then
			rigs[i] = rig
		end
	end
	local models: { [number]: Model } = {}
	for i, rig in rigs do
		models[i] = rig.model
	end
	local cache = ballCache
	BodyAnimator:ReplayBegin(AnimSource.index(t), models, function(k: number): Vector3?
		local frame = t.frames[k]
		return if cache and frame then ReplayView.ballAt(cache, k, k, 0, frame.gameT) else nil
	end, function(k: number): Trajectory.Trajectory?
		-- T-202 part 2c: the rigs' forearms meet the replay ball on its recorded path, as live
		local frame = t.frames[k]
		return if cache and frame then ReplayView.drawnPath(cache, k, frame.gameT) else nil
	end)
	local b = makePart("ReplayBall", f)
	b.Shape = Enum.PartType.Ball
	b.Size = Vector3.one * Config.Ball.Diameter
	b.Color = BALL_COLOR
	replayBall = b
	local sh = makePart("ReplayBallShadow", f)
	sh.Shape = Enum.PartType.Cylinder
	sh.Color = Color3.new(0, 0, 0)
	sh.Transparency = 1
	replayShadow = sh
	local pm = makePart("ReplayPick", f)
	pm.Shape = Enum.PartType.Cylinder
	pm.Size = Vector3.new(0.1, 3, 3)
	pm.Color = MARKER_COLORS.freeze
	pm.Transparency = 1
	pickMarker = pm
	local g = Instance.new("ColorCorrectionEffect")
	g.Name = "NetReplayFreezeGray"
	g.Saturation = -1
	g.Brightness = -0.05
	g.Enabled = false
	g.Parent = Lighting
	gray = g
	f.Parent = Workspace
	-- the serving team: the side of the first touch's actor, else A
	cam = ReplayCam.start(ReplayView.servingSide(t))
	buildMarkers(t)
	setLiveHidden(true)
	CameraController:SetExternal(cameraStep)
	lastK = 1
	showList()
	ReplayClock.play(clock :: ReplayClock.Clock)
	renderFrame()
end

-- New frames of the playing track arrived (buffered start): everything built from the frames covers them too.
local function grow(t: ReplayTrack.Track, complete: boolean)
	local c = clock
	if track ~= t or not c then
		return
	end
	ReplayClock.grow(c, t:realTimes(), t:gameTimes(), complete)
	if ballCache then
		ReplayView.extendBallCache(ballCache)
	end
	BodyAnimator:ReplayExtend()
	freezes = freezeSpans(t)
	for _, child in markerHolder:GetChildren() do
		child:Destroy()
	end
	buildMarkers(t)
end

local function unreadable(dl: ReplayView.Download, err: string?)
	warn(`[NET] Replay {dl.roundId} unreadable: {err}`)
	if state == "playing" then
		leavePlayback()
	end
	download = nil
	state = "list"
	Toast.show("Replay unreadable")
	requestList()
	showList()
end

local function onChunk(payload: unknown)
	local dl = download
	if (state ~= "loading" and state ~= "playing") or not dl then
		return
	end
	local result = ReplayView.addChunk(dl, payload)
	if result == "ignored" then
		return
	end
	lastArrival = GameClock.realNow()
	progressFill.Size = UDim2.fromScale(ReplayView.progress(dl), 1)
	if dl.err then
		unreadable(dl, dl.err)
		return
	end
	local done = result == "done"
	if done then
		local _, err = ReplayView.finish(dl)
		if err then
			unreadable(dl, err)
			return
		end
		download = nil
		local t = dl.stream.track :: ReplayTrack.Track
		print(`[NET] Replay {dl.roundId} downloaded: {dl.bytes} bytes, {dl.count} chunks, {#t.frames} frames`)
	end
	if state == "loading" then
		local t = ReplayView.playable(dl, R.BufferSeconds)
		if t then
			print(
				string.format(
					"[NET] Replay %d starts: %.2f s buffered (%d / %d frames, %d bytes, %d / %d chunks) %.2f s after the click",
					dl.roundId,
					ReplayView.bufferedSeconds(dl),
					#t.frames,
					t.header.frameCount or #t.frames,
					dl.stream.bytes,
					dl.got,
					dl.count or 0,
					GameClock.realNow() - clickedAt
				)
			)
			startPlayback(t, done)
		end
	elseif dl.stream.track then
		grow(dl.stream.track :: ReplayTrack.Track, done)
	end
end

local function onList(payload: unknown)
	local p = payload :: any
	rounds = ReplayView.newestFirst(if type(p) == "table" then p.rounds else nil)
	if state == "list" then
		showList()
	end
end

-- Keys --------------------------------------------------------------------------------------------------------------

local function onKey(input: InputObject)
	if state == "closed" or input.UserInputType ~= Enum.UserInputType.Keyboard then
		return
	end
	if ChatFocus.typing() then
		return -- T-118: typing in chat (or a TextBox) never drives the replay
	end
	local key = input.KeyCode
	if key == Enum.KeyCode.Escape or key == Enum.KeyCode.Backspace then
		if state == "list" then
			ReplayController:Close(nil)
		else
			ReplayController:Back()
		end
		return
	end
	local c = clock
	if state ~= "playing" or not c then
		return
	end
	if key == Enum.KeyCode.Space then
		if c.playing then
			ReplayClock.pause(c)
		else
			ReplayClock.play(c)
		end
	elseif key == Enum.KeyCode.Comma or key == Enum.KeyCode.Period then
		local dir = if key == Enum.KeyCode.Comma then -1 else 1
		stepHeld = { since = GameClock.realNow(), fired = 0, dir = dir }
	elseif key == Enum.KeyCode.LeftBracket or key == Enum.KeyCode.RightBracket then
		local speeds = R.Speeds
		local i = table.find(speeds, c.speed) or 3
		i = math.clamp(i + (if key == Enum.KeyCode.LeftBracket then -1 else 1), 1, #speeds)
		ReplayClock.setSpeed(c, speeds[i])
	elseif key == Enum.KeyCode.Left then
		ReplayClock.toPrevTouch(c)
		lastK = c.k
	elseif key == Enum.KeyCode.Right then
		ReplayClock.toNextTouch(c)
		lastK = c.k
	elseif key == Enum.KeyCode.Home then
		ReplayClock.pause(c)
		c.k, c.frac = 1, 0
		lastK = 1
	end
end

local function onKeyUp(input: InputObject)
	local h = stepHeld
	if h and (input.KeyCode == Enum.KeyCode.Comma or input.KeyCode == Enum.KeyCode.Period) then
		local dir = if input.KeyCode == Enum.KeyCode.Comma then -1 else 1
		if h.dir == dir then
			stepHeld = nil
		end
	end
end

-- Frame -------------------------------------------------------------------------------------------------------------

local function onRender(dt: number)
	flushOutbox()
	if download and GameClock.realNow() - lastArrival > R.FetchTimeout then
		-- loading, or playing a partial round whose next chunk stopped arriving (evicted / the server let it go)
		if state == "playing" then
			leavePlayback()
		end
		download = nil
		state = "list"
		Toast.show("Replay expired")
		requestList()
		showList()
		return
	end
	local t, c = track, clock
	if state ~= "playing" or not t or not c then
		return
	end
	local h = stepHeld
	if h then
		local owed = ReplayView.repeatDue(GameClock.realNow() - h.since, h.fired, R.StepRepeatHz)
		for _ = 1, owed do
			ReplayClock.step(c, h.dir)
		end
		h.fired += owed
	end
	ReplayClock.advance(c, dt)
	local k = c.k
	if k > lastK and k - lastK <= 30 then
		playEvents(t, lastK, k) -- forward play / steps only (no sounds on a scrub or a jump back)
	end
	lastK = k
	setLiveHidden(true) -- new live parts (a respawned bot, a held ball) stay hidden
	renderFrame()
	BodyAnimator:ReplayWarm() -- T-087 step 3: fill animation checkpoints within the frame budget
end

-- Debug bridge ------------------------------------------------------------------------------------------------------

local function debugCall(cmd: unknown, arg: unknown): any
	if cmd == "open" then
		ReplayController:Open()
	elseif cmd == "close" then
		ReplayController:Close(nil)
	elseif cmd == "back" then
		ReplayController:Back()
	elseif cmd == "rounds" then
		local ids = {}
		for _, h in rounds do
			table.insert(ids, h.roundId)
		end
		return ids
	elseif cmd == "play" and type(arg) == "number" then
		ReplayController:Play(arg)
	elseif cmd == "animwarm" then
		return BodyAnimator:ReplayWarm(true) -- T-087 step 3 harness: every checkpoint now
	elseif cmd == "animstats" then
		return BodyAnimator:ReplayAnimStats()
	elseif cmd == "dl" then
		-- buffered start harness: the playing track's download state
		local t, c = track, clock
		return {
			downloading = download ~= nil,
			frames = if t then #t.frames else 0,
			total = if t then t.header.frameCount else nil,
			k = if c then c.k else nil,
			partial = if c then c.partial else nil,
			buffering = if c then ReplayClock.buffering(c) else nil,
			loaded = if t then ReplayView.loadedFraction(t) else 0,
		}
	elseif cmd == "touches" then
		return if track then track:touchFrames() else {}
	elseif cmd == "frame" and type(arg) == "number" then
		local t, c = track, clock
		if not t or not c then
			return nil
		end
		ReplayClock.pause(c)
		c.k, c.frac = math.clamp(math.floor(arg), 1, #t.frames), 0
		lastK = c.k
		renderFrame()
		local roots: { [string]: Vector3 } = {}
		for i, rig in rigs do
			local root = rig.model.PrimaryPart
			if rig.shown and root then
				roots[t.header.actors[i].key] = root.Position
			end
		end
		local b = replayBall
		local joints: { [string]: { [string]: { number } } } = {}
		for i in rigs do
			local key = t.header.actors[i].key
			local list = BodyAnimator:ReplayJoints(i)
			if list then
				local byKey: { [string]: { number } } = {}
				for name, cf in pairs(list) do
					byKey[name] = { cf:GetComponents() }
				end
				joints[key] = byKey
			end
		end
		return {
			joints = joints, -- T-087 pose determinism row: each rig's joint Transforms on this frame
			k = c.k,
			n = #t.frames,
			gameT = t.frames[c.k].gameT,
			roots = roots,
			ball = if b and b.Transparency < 1 then b.Position else nil,
		}
	end
	return state
end

-- Lifecycle ---------------------------------------------------------------------------------------------------------

function ReplayController:GetState(): string
	return state
end

-- T-118: the owner menu's Tools > Replay (the H key is gone): open the list, or close the replay.
function ReplayController:Toggle()
	if state == "closed" then
		ReplayController:Open()
	else
		ReplayController:Close(nil)
	end
end

function ReplayController:Init() end

function ReplayController:Start()
	buildGui()
	Net.ReplayList().OnClientEvent:Connect(onList)
	Net.ReplayFetch().OnClientEvent:Connect(onChunk)
	UserInputService.InputBegan:Connect(function(input: InputObject, _gameProcessed: boolean)
		if InputController:IsInputLocked() then
			return -- T-107: the harness drives the replay through ReplayDebug
		end
		if state == "playing" and input.UserInputType == Enum.UserInputType.MouseButton1 then
			local p = input.Position
			local a, s = bar.AbsolutePosition, bar.AbsoluteSize
			if p.X >= a.X and p.X <= a.X + s.X and p.Y >= a.Y - 6 and p.Y <= a.Y + s.Y + 6 then
				dragging = true
				scrubAt(p.X)
			end
			return
		end
		onKey(input)
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = false
		end
		onKeyUp(input)
	end)
	UserInputService.InputChanged:Connect(function(input: InputObject)
		if state ~= "playing" or InputController:IsInputLocked() then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement and dragging then
			scrubAt(input.Position.X)
		elseif input.UserInputType == Enum.UserInputType.MouseWheel then
			ReplayCam.wheel(cam, input.Position.Z)
		end
	end)
	-- Exits the player didn't choose.
	player.CharacterAdded:Connect(function()
		ReplayController:Close(nil)
	end)
	local wasSet = false
	player:GetAttributeChangedSignal(ReplayStore.ATTRIBUTE):Connect(function()
		local set = player:GetAttribute(ReplayStore.ATTRIBUTE) == true
		if wasSet and not set and state ~= "closed" then
			ReplayController:Close("Replay closed")
		end
		wasSet = set
	end)
	RunService:BindToRenderStep(
		"NetReplay",
		Enum.RenderPriority.Camera.Value - 1,
		PerfProbe.wrap("ReplayController.onRender", onRender)
	)

	if RunService:IsStudio() then
		local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
		folder.Name = "NetDebugClient"
		folder.Parent = ReplicatedStorage
		local fn = Instance.new("BindableFunction")
		fn.Name = "ReplayDebug"
		fn.OnInvoke = debugCall
		fn.Parent = folder
	end
end

return ReplayController
