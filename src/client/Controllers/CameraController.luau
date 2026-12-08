--!strict
-- CameraController (T-028, T-039): over-the-shoulder aim camera + centre crosshair (GDD 2, 3.4-3.6).
--
-- Replaces Roblox's default camera (Camera.CameraType = Scriptable), so RMB (bump stance / block / feint) never swings
-- the view in shift lock. Touches aim with CameraController:GetAim() (ActionController). Maths in shared/CameraMath
-- (tested); numbers in Config.Camera.
--
--   * T-039 shift lock = ClientSettings "ShiftLock" (default on), toggled by the ShiftLock action (Left Ctrl; ignored
--     while a menu is open; InputController already ignores presses while a TextBox has focus). Each toggle shows a
--     toast "Shift lock on" / "Shift lock off".
--   * Shift lock ON (T-028 behaviour): the mouse lock is active unless FreeMouse is held, a TextBox is focused or the
--     Roblox menu is open. While active, MouseBehavior = LockCenter and the icon is hidden every frame (other scripts
--     may reset them), GetMouseDelta() turns the camera and the crosshair shows. Otherwise the cursor is free.
--   * Shift lock OFF: cursor visible, no crosshair; while RMB is held (raw MouseButton2, not the BumpStance binding;
--     not while a TextBox / menu is open) MouseBehavior = LockCurrentPosition and GetMouseDelta() turns the camera at
--     the same rates, like Roblox's default camera. RMB still reaches InputController as BumpStance (human accepted).
--     CharacterController hands the facing back to Humanoid.AutoRotate.
--   * GetAim(): camera look while locked; while unlocked the ray through the cursor
--     (Camera:ViewportPointToRay(UserInputService:GetMouseLocation())). GetMouseLocation is in viewport pixels from the
--     top-left of the 3D view, not shifted by the top-bar inset, which is what ViewportPointToRay takes
--     (ScreenPointToRay is the inset-corrected variant for GUI coordinates).
--   * T-042 settings: MouseSensitivity / InvertY scale the mouse rates (CameraMath.settingsRates); FieldOfView is set
--     on the camera (T-255 part C: as the walking FOV; sprinting tweens to it - Camera.SprintFovDrop, 0.5 s Back); StartZoom is the distance on start, and changing it in the menu moves the camera there at once.
--   * Mouse wheel zooms multiplicatively (CameraMath.zoom: ZoomFactor per notch, >= MinZoomStep, MinZoom..MaxZoom).
--   * Position = CameraMath.desiredPosition, pulled in front of obstacles by a ray from the focus (every character via
--     the ray's collision group, T-219; player characters and the hitbox visuals also excluded; the ball / landing
--     marker are CanQuery = false).
--   * Config.Camera.LockMouse = false leaves Roblox's default camera in charge (pre-T-028 behaviour, no crosshair);
--     GetLook / GetYaw / GetAim then report that camera's look.
--   * Character facing (Config.Camera.FaceCamera, shift lock on) is CharacterController's job; it reads GetLook.
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.CameraLook BindableEvent (yaw, pitch) in degrees sets
-- the angles, because MCP can't produce GetMouseDelta reliably. NetDebugClient.AimProbe BindableFunction returns GetAim().
--
-- T-219: the obstacle ray takes CollisionGroups.CAMERA_RAY (the "Characters" group), so it passes through bots, practice
-- dummies and other players like a body does (the human: bots acted as walls and made the camera jump); the player /
-- NetHitboxes exclusion list stays (a character not yet tagged in its first frame).
--
-- T-136: CameraController:HoldTurn(owner, true) stops the mouse turning the camera while the C call wheel is open.
-- T-245: it also captures the mouse (CameraMath.mouseRule): LockCurrentPosition + icon hidden with shift lock off (no
-- button held), LockCenter kept with shift lock on, so the wheel gets mouse deltas in the published client; released
-- the frame after the wheel closes (call or forced close).
--
-- T-255 part C: the walk bob (CameraMath.bobStep) moves the aim camera's focus while the character moves, x Screen
-- effects; translation only (the aim direction and GetAim never change).
--
-- T-162: CameraController:Kick(charge) on our spike contact: the aim camera adds CameraMath.kick (a small rotation that
-- eases out over Config.Camera.Kick.Decay s), x ClientSettings "ScreenEffects" (T-189 part C; it replaced the CameraKick
-- on/off). Position and aim unchanged. T-189 part C: CameraController:Impact (shake, FOV punch, push kicks) and
-- :AddTrauma, composed by CameraMath.compose on top of the aim frame GetAim reads.
--
-- T-107 test input lock (InputController:IsInputLocked): the mouse never turns the camera (shift lock or RMB drag),
-- the wheel doesn't zoom and GetAim ignores the cursor (camera look). The mouse lock / crosshair state itself is
-- unchanged, so facing (CharacterController) behaves exactly as in an unlocked run. CameraLook / FaceRequest still work.
--
-- T-117 free camera while locked: with the lock on (and no replay / hitbox-editor camera), the viewport is a ReplayCam
-- free camera for the watching human (CameraMath.cameraMode "testFree"): it starts where the view was, WASD / Q / E fly
-- it, holding RMB + mouse turns it, Shift = fast, the wheel = speed. The character's look (facing, every aim) is the
-- aim camera's yaw / pitch, which only the harness sets while locked (= the harness look vector; at the lock it starts
-- at the character's facing): CameraMath.gameplayLook / gameplayAim never read the viewport while locked. Unlock (any
-- exit: the harness, an error path that unlocks, a new Play) drops the free camera, eases back to the aim camera and the
-- normal cursor rule, and the aim source goes back to the camera / cursor.
--
-- T-118 spectator camera: while the local player's NetRole attribute is "Spectator" (server-set, OwnerMenuModel.role),
-- the viewport is the same free camera (CameraMath.cameraMode "spectate"; the spectator's controls are off and its
-- gameplay presses dropped, see SpectatorController). It starts where the view was; switching back to Player eases to
-- the aim camera (the T-117 unlock path). Every fly key / look / wheel stops while typing (ChatFocus).

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local CameraMath = require(ReplicatedStorage.Shared.CameraMath)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local Config = require(ReplicatedStorage.Shared.Config)
local InputGate = require(ReplicatedStorage.Shared.InputGate)
local CollisionGroups = require(ReplicatedStorage.Shared.CollisionGroups)
local OwnerMenuModel = require(ReplicatedStorage.Shared.OwnerMenuModel)
local InputController = require(script.Parent.InputController)
local ReplayCam = require(ReplicatedStorage.Shared.ReplayCam)
local Tune = require(ReplicatedStorage.Shared.Tune)
local ChatFocus = require(script.Parent.Parent.ChatFocus)
local ClientSettings = require(script.Parent.Parent.ClientSettings)
local Toast = require(script.Parent.Parent.Toast)

local CameraController = {}

local CAM = Config.Camera
local player = Players.LocalPlayer

local yaw = 0
local pitch = 0
local distance = ClientSettings.get("StartZoom")
local lockActive = false
-- T-136: owners holding the camera still (the C call wheel: the mouse drives the wheel, not the view)
local turnHeldBy: { [string]: boolean } = {}
-- Studio only (T-046 captures): camera position in the character's root space, looking at the root; nil = normal camera.
local overrideOffset: Vector3? = nil
local kickAt: number? = nil -- T-162: os.clock() of our last spike contact (CameraController:Kick)
local kickCharge = 0 -- T-162: that spike's charge
local writtenFrame: CFrame? = nil -- T-187 item 3: the CFrame the aim camera last wrote (kick included)
local trauma = 0 -- T-189 part C: the shake's trauma 0..1 (CameraMath.addTrauma / decayTrauma)
local fovAt: number? = nil -- T-189 part C: os.clock() of our last spike (the FOV punch)
local fovPower = 0 -- T-189 part C: that spike's power 0..1
local pushAt: number? = nil -- T-189 part C: os.clock() of our last stuff / hard dig (CameraMath.pushKick)
local pushDeg = 0 -- T-189 part C: that push's full angle (degrees)
local sprinting = false -- T-255 part C: CharacterController's sent sprint state (CameraController:SetSprinting)
local fovTrack: CameraMath.FovTrack? = nil -- T-255 part C: the walk / sprint FOV tween (CameraMath.fovTrack)
local baseFov: number? = nil -- T-255 part C: the base FOV drawn this frame (no punch); GetAim casts at it
local bob = Vector3.zero -- T-255 part C: the walk bob's focus offset (CameraMath.bobStep), camera yaw frame
-- T-255 part C: Config.Camera / Camera.Bob with the TuneList timings read at use time (reused tables, filled per frame)
local fovTune =
	{ SprintFovDrop = CAM.SprintFovDrop, FovTween = CAM.FovTween, BackOvershoot = CAM.BackOvershoot }
local bobTune = { Amp = CAM.Bob.Amp, Rate = CAM.Bob.Rate, Ease = CAM.Bob.Ease, StopKeep = CAM.Bob.StopKeep }
local effects: { CFrame } = {} -- T-189 part C: this frame's cosmetic rotations (reused; CameraMath.compose)
local kickFreeFrame: CFrame? = nil -- T-187 item 3: that frame before the kick (GetAim casts from it)
-- T-068: Stillpoint map view: the camera tweens from `from` to `to` over `tween` s (os.clock), cursor free; nil = normal.
type MapView = { from: CFrame, to: CFrame, start: number, tween: number }
local mapView: MapView? = nil
local mapReturn: MapView? = nil -- tweening back from the map to the normal camera
-- T-087: the replay's free camera owns the camera (and the cursor) while set; nil = normal.
local external: ((camera: Camera, dt: number) -> ())? = nil
-- T-117: the test input lock's free camera (created at the lock, dropped at the unlock).
local testCam: ReplayCam.Cam? = nil
local crosshair: Frame
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true
rayParams.CollisionGroup = CollisionGroups.CAMERA_RAY -- T-219: bots / dummies / players are not walls

local function rgb(c: { R: number, G: number, B: number }): Color3
	return Color3.fromRGB(c.R, c.G, c.B)
end

-- T-042: ClientSettings FieldOfView -> the current camera (also when Roblox's default camera is in charge).
local function applyFieldOfView()
	local camera = Workspace.CurrentCamera
	local fov = ClientSettings.get("FieldOfView")
	if camera and camera.FieldOfView ~= fov then
		camera.FieldOfView = fov
	end
end

local function rootOf(character: Model?): BasePart?
	if not character then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function shiftLockOn(): boolean
	return ClientSettings.get("ShiftLock") == true
end

local function inputFree(): boolean
	return InputGate.inputFree(ChatFocus.typing(), GuiService.MenuIsOpen) -- R-135: InputController's press rule
end

-- T-118: the server's role for the local player.
local function spectating(): boolean
	return OwnerMenuModel.role(player:GetAttribute(OwnerMenuModel.ROLE_ATTRIBUTE)) == "Spectator"
end

local function wantsLock(): boolean
	return CAM.LockMouse and shiftLockOn() and not InputController:IsDown("FreeMouse") and inputFree()
end

-- T-039: shift lock off and RMB held (not over a menu / TextBox) -> the camera turns like Roblox's default.
local function followsRealInput(): boolean
	return InputGate.cameraFollowsRealInput(InputController:IsInputLocked())
end

local function wantsDragTurn(): boolean
	return followsRealInput()
		and not shiftLockOn()
		and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
		and not InputController:IsMenuOpen()
		and inputFree()
end

-- T-245: CameraMath.mouseRule's names -> the engine enum.
local MOUSE_BEHAVIOR: { [string]: Enum.MouseBehavior } = {
	LockCenter = Enum.MouseBehavior.LockCenter,
	LockCurrentPosition = Enum.MouseBehavior.LockCurrentPosition,
	Default = Enum.MouseBehavior.Default,
}

-- T-245: an open call wheel (HoldTurn) captures the mouse, unless a TextBox / the Roblox menu has the input.
local function wheelCaptures(): boolean
	return next(turnHeldBy) ~= nil and inputFree()
end

local function turnByMouse()
	if next(turnHeldBy) ~= nil then
		return -- T-136: a call wheel is open
	end
	local delta = UserInputService:GetMouseDelta()
	local yawRate, pitchRate = CameraMath.settingsRates(
		CAM.YawDegreesPerPixel,
		CAM.PitchDegreesPerPixel,
		ClientSettings.get("MouseSensitivity"),
		ClientSettings.get("InvertY") == true
	)
	yaw, pitch = CameraMath.applyDelta(yaw, pitch, delta.X, delta.Y, yawRate, pitchRate, CAM.MaxPitch)
end

local rayExcluded: { Instance } = {} -- T-139 static read: the list last written to the filter

-- The FilterDescendantsInstances write is an engine call; it happens only when the excluded list changes.
local function refreshRayFilter()
	local exclude: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	local hitboxes = Workspace:FindFirstChild("NetHitboxes")
	if hitboxes then
		table.insert(exclude, hitboxes)
	end
	if not CameraMath.sameList(exclude, rayExcluded) then
		rayParams.FilterDescendantsInstances = exclude
		rayExcluded = exclude
	end
end

-- T-117: the locked free camera: only the camera moves (InputGate already keeps every real event from the actions,
-- and PlayerModule's controls are off). Chat focus stops the flying keys like any other key use.
local function testFreeStep(camera: Camera, dt: number)
	local c = testCam
	if not c then
		c = ReplayCam.fromCFrame(camera.CFrame)
		testCam = c
	end
	local cam = c :: ReplayCam.Cam
	local keys = inputFree()
	local looking = keys and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
	UserInputService.MouseBehavior = if looking
		then Enum.MouseBehavior.LockCurrentPosition
		else Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = not looking
	if looking then
		local delta = UserInputService:GetMouseDelta()
		ReplayCam.look(cam, delta.X, delta.Y)
	end
	if keys then
		local function down(k: Enum.KeyCode): boolean
			return UserInputService:IsKeyDown(k)
		end
		local move = ReplayCam.keyMove(
			down(Enum.KeyCode.W),
			down(Enum.KeyCode.A),
			down(Enum.KeyCode.S),
			down(Enum.KeyCode.D),
			down(Enum.KeyCode.Q),
			down(Enum.KeyCode.E)
		)
		ReplayCam.step(cam, move, dt, ReplayCam.multiplier(down(Enum.KeyCode.LeftShift), false))
	end
	camera.CFrame = ReplayCam.cframe(cam)
	camera.Focus = CFrame.new(cam.pos + camera.CFrame.LookVector * 10)
end

local function step(dt: number)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end

	local mode =
		CameraMath.cameraMode(external ~= nil, InputController:IsInputLocked(), mapView ~= nil, spectating())
	trauma = CameraMath.decayTrauma(trauma, dt)
	local now = os.clock() -- one read per frame: the FOV tween, the punch, the bob and the kicks
	-- T-255 part C: the base FOV = the setting walking, setting - SprintFovDrop sprinting (aim camera only), tweened
	-- with Back out (CameraMath.fovTrack). GetAim casts at this base.
	local fov = ClientSettings.get("FieldOfView")
	local base = camera.FieldOfView
	if type(fov) == "number" then
		local track = fovTrack or CameraMath.newFovTrack(fov, now)
		fovTrack = track
		fovTune.FovTween = Tune.get("Camera.FovTween")
		base = CameraMath.fovTrack(track, fov, sprinting and mode == "aim", now, fovTune)
	end
	baseFov = base
	-- T-189 part C: the FOV punch widens the aim camera only (never zooms in; GetAim keeps the base FOV); any other
	-- camera mode ends it at once and restores the base FOV.
	local drawnFov = base
	local punchAt = fovAt
	if punchAt then
		local age = now - punchAt
		drawnFov = CameraMath.fovPunch(
			base,
			age,
			fovPower,
			CameraMath.screenScale(ClientSettings.get("ScreenEffects"))
		)
		if mode ~= "aim" or age >= Config.CameraFeel.Fov.Rise + Config.CameraFeel.Fov.Fall then
			fovAt = nil
			drawnFov = base
		end
	end
	if camera.FieldOfView ~= drawnFov then
		camera.FieldOfView = drawnFov
	end
	local ext = external
	if mode == "external" and ext then
		lockActive = false
		crosshair.Visible = false
		ext(camera, dt)
		return
	end
	if mode == "testFree" or mode == "spectate" then
		lockActive = false
		crosshair.Visible = false
		testFreeStep(camera, dt)
		return
	end

	local view = mapView
	if view then
		-- T-068: the map owns the camera and the cursor.
		lockActive = false
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
		crosshair.Visible = false
		local a = if view.tween > 0 then math.clamp((os.clock() - view.start) / view.tween, 0, 1) else 1
		local eased = a * a * (3 - 2 * a)
		camera.CFrame = view.from:Lerp(view.to, eased)
		camera.Focus = CFrame.new(view.to.Position + view.to.LookVector * 10)
		return
	end

	lockActive = wantsLock()
	local dragTurn = not lockActive and wantsDragTurn()
	-- T-245: an open call wheel locks the cursor where it is (no button held, shift lock on or off) so the mouse
	-- gives the wheel deltas in the published client too; CameraMath.mouseRule
	local rule, icon = CameraMath.mouseRule(lockActive, dragTurn, wheelCaptures())
	UserInputService.MouseBehavior = MOUSE_BEHAVIOR[rule]
	UserInputService.MouseIconEnabled = icon
	if (lockActive and followsRealInput()) or dragTurn then
		turnByMouse() -- a no-op while the wheel holds the turn (T-136)
	end
	crosshair.Visible = lockActive

	local root = rootOf(player.Character)
	if not root then
		return
	end
	if overrideOffset then
		camera.CFrame = CFrame.lookAt(root.CFrame:PointToWorldSpace(overrideOffset), root.Position)
		camera.Focus = CFrame.new(root.Position)
		return
	end
	local scale = CameraMath.screenScale(ClientSettings.get("ScreenEffects"))
	-- T-255 part C: the walk bob moves the focus (and so the camera) in the camera's yaw frame; translation only, the
	-- aim direction never changes. x Screen effects (0 % = off).
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid")
	local moving = humanoid ~= nil and humanoid.MoveDirection.Magnitude > 0
	bobTune.Rate = Tune.get("Camera.Bob.Rate")
	bob = CameraMath.bobStep(bob, now, dt, moving, scale, bobTune)
	local focus = root.Position
		+ Vector3.new(0, CAM.FocusHeight, 0)
		+ CameraMath.rotation(yaw, 0):VectorToWorldSpace(bob)
	local desired = CameraMath.desiredPosition(focus, yaw, pitch, distance, CAM.ShoulderRight)
	refreshRayFilter()
	local hit = Workspace:Raycast(focus, desired - focus, rayParams)
	local hitDistance = if hit then (hit.Position - focus).Magnitude else nil
	local pos = CameraMath.pullIn(focus, desired, hitDistance, CAM.CollisionPadding, CAM.MinDistance)
	local normal = CFrame.new(pos) * CameraMath.rotation(yaw, pitch)
	local back = mapReturn
	if back then
		-- T-068: ease from where the map left the camera back to the live aim camera.
		local a = if back.tween > 0 then math.clamp((os.clock() - back.start) / back.tween, 0, 1) else 1
		if a >= 1 then
			mapReturn = nil
		else
			normal = back.from:Lerp(normal, a * a * (3 - 2 * a))
		end
	end
	-- T-187 item 3 / T-189 part C: every cosmetic rotation goes on top of the unshaken frame, and GetAim reads the
	-- unshaken one (CameraMath.compose): the spike kick (T-162), the push kick, the shake; all x Screen effects.
	table.clear(effects)
	local kicked = kickAt
	if kicked then
		local age = now - kicked
		if age >= CAM.Kick.Decay then
			kickAt = nil
		else
			table.insert(effects, CameraMath.kick(age, kickCharge * scale, scale > 0))
		end
	end
	local pushed = pushAt
	if pushed then
		if now - pushed >= Tune.get("CameraFeel.Push.Decay") then
			pushAt = nil
		else
			table.insert(effects, CameraMath.pushKick(now - pushed, pushDeg, scale))
		end
	end
	if trauma > 0 then
		table.insert(effects, CameraMath.shake(trauma, now, scale))
	end
	local rendered, aim = CameraMath.compose(normal, effects)
	camera.CFrame = rendered
	writtenFrame, kickFreeFrame = camera.CFrame, aim
	camera.Focus = CFrame.new(focus)
end

local function onCharacter(character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if root and root:IsA("BasePart") then
		yaw = CameraMath.yawFromLook(root.CFrame.LookVector)
		pitch = 0
	end
	local camera = Workspace.CurrentCamera
	if camera then
		camera.CameraType = Enum.CameraType.Scriptable
	end
end

local function buildCrosshair()
	local gui = Instance.new("ScreenGui")
	gui.Name = "NetCrosshair"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	local dot = Instance.new("Frame")
	dot.Name = "Dot"
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.5)
	dot.Size = UDim2.fromOffset(CAM.CrosshairSize, CAM.CrosshairSize)
	dot.BackgroundColor3 = rgb(CAM.CrosshairColour)
	dot.BorderSizePixel = 0
	dot.Visible = false
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = CAM.CrosshairStroke
	stroke.Color = rgb(CAM.CrosshairStrokeColour)
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = dot
	dot.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")
	crosshair = dot
end

-- T-068: show the Stillpoint map from `to` (tween `tween` s from the current camera), or (nil) go back to the normal
-- camera (same tween). While the map is shown the cursor is free and the crosshair hidden.
function CameraController:SetMapView(to: CFrame?, tween: number)
	local camera = Workspace.CurrentCamera
	local current = if camera then camera.CFrame else (to or CFrame.identity)
	if to then
		mapView = { from = current, to = to, start = os.clock(), tween = tween }
		mapReturn = nil
	elseif mapView then
		mapView = nil
		mapReturn = { from = current, to = current, start = os.clock(), tween = tween }
	end
end

-- T-087: hand the camera to `fn(camera, dt)` every frame (it also owns MouseBehavior), or (nil) give it back. Giving it
-- back eases from the replay's last view to the live aim camera like the map does.
function CameraController:SetExternal(fn: ((camera: Camera, dt: number) -> ())?)
	if fn == nil and external ~= nil then
		local camera = Workspace.CurrentCamera
		local current = if camera then camera.CFrame else CFrame.identity
		mapReturn = { from = current, to = current, start = os.clock(), tween = 0.25 }
	end
	external = fn
end

-- R-043: turn the camera to the flat direction `look` (pitch kept), e.g. the practice serve spot facing the net, so
-- the shift-lock facing (CharacterController) follows it. No-op for a vertical `look`.
function CameraController:SetFlatLook(look: Vector3)
	if Vector3.new(look.X, 0, look.Z).Magnitude < 1e-6 then
		return
	end
	yaw = CameraMath.yawFromLook(look)
end

-- Current yaw in degrees (0 = looking along -Z).
-- T-136: while any owner holds it, the mouse doesn't turn the camera (shift lock or RMB drag). T-245: and the aim
-- camera captures the mouse (CameraMath.mouseRule) so the wheel gets deltas with no button held.
function CameraController:HoldTurn(owner: string, held: boolean)
	if held then
		turnHeldBy[owner] = true
	else
		turnHeldBy[owner] = nil
	end
end

-- T-162: our spike touch was sent with this charge (ActionController): start the camera kick (CameraMath.kick; x the
-- Screen effects setting, T-189 part C; 0 % = none). Cosmetic and local: the aim (yaw / pitch) never changes.
function CameraController:Kick(charge: number)
	kickAt = os.clock()
	kickCharge = charge
end

-- T-189 part C: our own touch (ContactFeedback, at the input frame or on the echo of an unpredicted touch): the
-- shake's trauma (CameraMath.actionTrauma), the FOV punch on a spike (fovPunch: only from MinPower, only wider), the
-- push kick on a stuff block (Push.StuffDeg) or a hard receive / dig (Push.DigDeg x the ReceiveRecoil weight).
-- Everything x the Screen effects setting at draw time; cosmetic and local, the aim never moves.
function CameraController:Impact(
	kind: string,
	power: number?,
	incoming: number?,
	stuffed: boolean?,
	jumpServe: boolean?
)
	trauma = CameraMath.addTrauma(trauma, CameraMath.actionTrauma(kind, power, incoming, stuffed, jumpServe))
	local now = os.clock()
	if kind == "Spike" and power ~= nil then
		fovAt, fovPower = now, power
	end
	local push = CameraMath.pushDegrees(kind, incoming, stuffed)
	if push > 0 then
		pushAt, pushDeg = now, push
	end
end

-- T-255 part C: CharacterController's sprint state (what it last sent the server): the aim camera's FOV tweens to the
-- setting - Camera.SprintFovDrop while true, back to the setting while false (CameraMath.fovTrack).
function CameraController:SetSprinting(on: boolean)
	sprinting = on
end

-- T-189 part C: shake from something near us (a big spike landing within CameraFeel.Trauma.KillNearDistance).
function CameraController:AddTrauma(amount: number)
	trauma = CameraMath.addTrauma(trauma, amount)
end

function CameraController:GetYaw(): number
	if not CAM.LockMouse then
		local camera = Workspace.CurrentCamera
		return if camera then CameraMath.yawFromLook(camera.CFrame.LookVector) else yaw
	end
	return yaw
end

-- The character's look (facing reads it): the aim camera's look; Roblox's camera's look when LockMouse is off. T-117:
-- while locked, the harness look (the viewport is the free camera and never feeds gameplay).
function CameraController:GetLook(): Vector3
	local camera = Workspace.CurrentCamera
	return CameraMath.gameplayLook(
		InputController:IsInputLocked(),
		CAM.LockMouse,
		CameraMath.lookVector(yaw, pitch),
		if camera then camera.CFrame.LookVector else nil
	)
end

-- T-039: unit direction touches aim along. Shift lock on: the camera look (crosshair at the centre). Shift lock off:
-- the ray through the mouse cursor (see the header on coordinates).
-- T-117: while locked, the harness look (CameraMath.gameplayAim).
-- T-187 item 3: the cursor ray is cast from the unshaken camera (CameraMath.aimFrame: the frame before the spike kick)
-- at the base FOV (the FieldOfView setting), so a kick, shake or FOV punch never bends the aim.
function CameraController:GetAim(): Vector3
	local camera = Workspace.CurrentCamera
	local locked = InputController:IsInputLocked()
	local shiftLock = shiftLockOn()
	local cursorRay: Vector3? = nil
	if camera and not locked and not shiftLock and CAM.LockMouse then
		local mouse = UserInputService:GetMouseLocation()
		cursorRay = CameraMath.viewportRay(
			CameraMath.aimFrame(camera.CFrame, writtenFrame, kickFreeFrame),
			baseFov or camera.FieldOfView, -- T-255 part C: the drawn walk / sprint FOV, never the punch
			camera.ViewportSize,
			mouse.X,
			mouse.Y
		)
	end
	return CameraMath.gameplayAim(
		locked,
		CAM.LockMouse,
		shiftLock,
		CameraMath.lookVector(yaw, pitch),
		if camera then camera.CFrame.LookVector else nil,
		cursorRay
	)
end

-- Is the mouse lock (and so the crosshair) active this frame?
function CameraController:IsMouseLocked(): boolean
	return lockActive
end

function CameraController:Init() end

function CameraController:Start()
	-- T-042: FOV and start zoom from ClientSettings, applied live.
	applyFieldOfView()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(applyFieldOfView)
	ClientSettings.Changed:Connect(function(key: string, value: any)
		if key == "FieldOfView" then
			applyFieldOfView()
		elseif key == "StartZoom" then
			distance = math.clamp(value, CAM.MinZoom, CAM.MaxZoom)
		end
	end)
	if not CAM.LockMouse then
		return -- Roblox's default camera stays in charge
	end
	buildCrosshair()

	UserInputService.InputChanged:Connect(function(input: InputObject, gameProcessed: boolean)
		-- T-117: under the lock the wheel sets the free camera's speed (the lock banner's click sink may mark it
		-- gameProcessed; it only ever touches the camera).
		local free = testCam
		if
			free
			and (InputController:IsInputLocked() or spectating())
			and input.UserInputType == Enum.UserInputType.MouseWheel
			and not ChatFocus.typing()
		then
			ReplayCam.wheel(free, input.Position.Z)
			return
		end
		if
			gameProcessed
			or input.UserInputType ~= Enum.UserInputType.MouseWheel
			or not followsRealInput()
		then
			return
		end
		-- Wheel up (Position.Z > 0) zooms in.
		distance = CameraMath.zoom(distance, -input.Position.Z)
	end)

	-- T-039: Left Ctrl toggles shift lock (presses with a TextBox focused never reach here).
	InputController.Changed:Connect(function(action, isDown)
		if action ~= "ShiftLock" or not isDown or InputController:IsMenuOpen() or GuiService.MenuIsOpen then
			return
		end
		local on = not shiftLockOn()
		ClientSettings.set("ShiftLock", on)
		Toast.show(if on then "Shift lock on" else "Shift lock off")
	end)

	-- T-117: the lock hands the viewport to the free camera (from the current view) and starts the harness look at the
	-- character's facing; the unlock drops it and eases back to the aim camera.
	InputController.LockChanged:Connect(function(locked: boolean)
		local camera = Workspace.CurrentCamera
		if locked then
			testCam = if camera then ReplayCam.fromCFrame(camera.CFrame) else nil
			local root = rootOf(player.Character)
			if root then
				yaw = CameraMath.yawFromLook(root.CFrame.LookVector)
			end
		else
			testCam = nil
			if camera and external == nil then
				mapReturn = { from = camera.CFrame, to = camera.CFrame, start = os.clock(), tween = 0.25 }
			end
		end
	end)

	-- T-118: becoming a spectator starts the free camera from the current view; back to Player (not locked) drops it
	-- and eases to the aim camera, like the unlock.
	local wasSpectating = spectating()
	player:GetAttributeChangedSignal(OwnerMenuModel.ROLE_ATTRIBUTE):Connect(function()
		local now = spectating()
		if now == wasSpectating then
			return
		end
		wasSpectating = now
		local camera = Workspace.CurrentCamera
		if now then
			if not InputController:IsInputLocked() then
				testCam = if camera then ReplayCam.fromCFrame(camera.CFrame) else nil
			end
		elseif not InputController:IsInputLocked() then
			testCam = nil
			if camera and external == nil then
				mapReturn = { from = camera.CFrame, to = camera.CFrame, start = os.clock(), tween = 0.25 }
			end
		end
	end)

	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
	RunService:BindToRenderStep(
		"NetCamera",
		Enum.RenderPriority.Camera.Value,
		PerfProbe.wrap("CameraController.step", step)
	)

	if RunService:IsStudio() then
		local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
		folder.Name = "NetDebugClient"
		folder.Parent = ReplicatedStorage
		local look = Instance.new("BindableEvent")
		look.Name = "CameraLook"
		look.Event:Connect(function(newYaw: unknown, newPitch: unknown)
			if type(newYaw) ~= "number" or type(newPitch) ~= "number" then
				warn("CameraLook(yaw: number, pitch: number)")
				return
			end
			yaw = newYaw
			pitch = math.clamp(newPitch, -CAM.MaxPitch, CAM.MaxPitch)
		end)
		look.Parent = folder
		-- T-046: CameraOverride:Fire(offset: Vector3?) puts the camera at root-space `offset` looking at the root (a side
		-- view that follows the character's facing); Fire(nil) gives the camera back.
		local override = Instance.new("BindableEvent")
		override.Name = "CameraOverride"
		override.Event:Connect(function(offset: unknown)
			if offset ~= nil and typeof(offset) ~= "Vector3" then
				warn("CameraOverride(offset: Vector3?)")
				return
			end
			overrideOffset = offset :: Vector3?
		end)
		override.Parent = folder
		-- T-039: AimProbe:Invoke() -> GetAim() of the live controller (MCP's require gets a fresh module copy).
		local probe = Instance.new("BindableFunction")
		probe.Name = "AimProbe"
		probe.OnInvoke = function(): Vector3
			return CameraController:GetAim()
		end
		probe.Parent = folder
		-- T-187 item 3: KickProbe:Fire(charge) starts the spike camera kick, so a Studio row can read AimProbe kicked.
		local kickProbe = Instance.new("BindableEvent")
		kickProbe.Name = "KickProbe"
		kickProbe.Event:Connect(function(charge: unknown)
			if type(charge) == "number" then
				CameraController:Kick(charge)
			end
		end)
		kickProbe.Parent = folder
	end
end

return CameraController
