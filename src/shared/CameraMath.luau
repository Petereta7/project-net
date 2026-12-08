--!strict
-- CameraMath (T-028): pure maths behind CameraController's mouse-locked over-the-shoulder camera.
-- Angles are degrees at the API, radians inside. Yaw turns about world Y (0 = looking along -Z, 90 = looking along
-- -X), pitch about the camera's X axis (positive = looking up). Rotation order YXZ, like CFrame.fromOrientation.

local Config = require("./Config")
local Tune = require("./Tune")

local CameraMath = {}

-- Mouse delta (pixels) -> new angles. Mouse right turns right (yaw decreases), mouse down looks down.
function CameraMath.applyDelta(
	yaw: number,
	pitch: number,
	dx: number,
	dy: number,
	yawRate: number,
	pitchRate: number,
	maxPitch: number
): (number, number)
	return yaw - dx * yawRate, math.clamp(pitch - dy * pitchRate, -maxPitch, maxPitch)
end

-- T-042: mouse rates after the player's settings: both multiplied by `sensitivity`, pitch negated with `invertY`.
-- Feed the result to applyDelta.
function CameraMath.settingsRates(
	yawRate: number,
	pitchRate: number,
	sensitivity: number,
	invertY: boolean
): (number, number)
	return yawRate * sensitivity, pitchRate * sensitivity * (if invertY then -1 else 1)
end

-- The camera's rotation (no translation).
function CameraMath.rotation(yaw: number, pitch: number): CFrame
	return CFrame.fromOrientation(math.rad(pitch), math.rad(yaw), 0)
end

-- T-162 camera kick (local player only): the rotation the aim camera adds `age` s after our spike contact of `charge`
-- (0..1): full at the contact, (1 - age / Decay)^2 after, none from Decay on, before it or when the player's
-- CameraKick setting is off. Rotation only (post-multiply it: the camera's position never moves); a function of the
-- age, so it is the same at any frame rate. Pitch tips the view down (the spike hits down), roll leans it a little.
function CameraMath.kick(age: number, charge: number, enabled: boolean): CFrame
	local kick = Config.Camera.Kick
	local decay = kick.Decay :: number
	if not enabled or age < 0 or age >= decay or decay <= 0 then
		return CFrame.identity
	end
	local u = 1 - age / decay
	local s = math.clamp(charge, 0, 1) * u * u
	return CFrame.fromOrientation(
		math.rad(-(kick.PitchDeg :: number) * s),
		0,
		math.rad((kick.RollDeg :: number) * s)
	)
end

-- T-189 part 0: trauma-based camera shake (GAMEFEEL_CAMERA_AUDIO_HAPTICS §1.3, §3, §4; Config.CameraFeel). Render
-- only: CameraController applies it to the drawn camera, never to the aim (CameraMath.shaken + aimFrame).

-- A fixed 256-entry permutation (an LCG, so every client and the specs get the same noise).
local PERM: { number } = table.create(512, 0)
do
	local order = table.create(256, 0)
	for i = 1, 256 do
		order[i] = i - 1
	end
	local seed = 1189
	for i = 256, 2, -1 do
		seed = (seed * 48271) % 2147483647 -- MINSTD: exact in doubles
		local j = seed % i + 1
		order[i], order[j] = order[j], order[i]
	end
	for i = 1, 512 do
		PERM[i] = order[(i - 1) % 256 + 1]
	end
end

-- 1D Perlin (gradient) noise in [-1, 1], smooth in x, 0 at every integer x. Same value for the same x on any frame
-- rate (a function of x only), unlike a per-frame random draw.
function CameraMath.noise(x: number): number
	local i0 = math.floor(x)
	local f = x - i0
	local h0 = PERM[(i0 % 256) + 1]
	local h1 = PERM[((i0 + 1) % 256) + 1]
	local g0 = h0 / 127.5 - 1 -- gradient in [-1, 1]
	local g1 = h1 / 127.5 - 1
	local w = f * f * f * (f * (f * 6 - 15) + 10) -- quintic fade
	local n = (g0 * f) * (1 - w) + (g1 * (f - 1)) * w -- |n| <= 0.5
	return math.clamp(2 * n, -1, 1)
end

-- Each axis reads the noise at its own offset, so pitch, yaw and roll move independently.
local AXIS_OFFSET = { 0, 71.37, 143.71 }

-- Shake angles (degrees: pitch, yaw, roll) at trauma `trauma` (0..1) and time `t` (s), x the player's `scale` (0..1,
-- the Screen shake setting; default 1): CameraFeel.Shake caps x trauma^2 x noise(t x Frequency). Never above the caps.
function CameraMath.shakeAngles(trauma: number, t: number, scale: number?): (number, number, number)
	local s = Config.CameraFeel.Shake
	local tr = math.clamp(trauma, 0, 1)
	local k = tr * tr * math.clamp(scale or 1, 0, 1)
	if k ~= k or k <= 0 then
		return 0, 0, 0
	end
	local x = t * s.Frequency
	return s.PitchDeg * k * CameraMath.noise(x + AXIS_OFFSET[1]),
		s.YawDeg * k * CameraMath.noise(x + AXIS_OFFSET[2]),
		s.RollDeg * k * CameraMath.noise(x + AXIS_OFFSET[3])
end

-- The shake as a rotation (no translation: post-multiply it onto the rendered camera frame).
function CameraMath.shake(trauma: number, t: number, scale: number?): CFrame
	local p, y, r = CameraMath.shakeAngles(trauma, t, scale)
	if p == 0 and y == 0 and r == 0 then
		return CFrame.identity
	end
	return CFrame.fromOrientation(math.rad(p), math.rad(y), math.rad(r))
end

-- The rendered camera frame and the frame the aim is read from: `frame` (the unshaken aim camera, kick included or
-- not) shaken for drawing, and `frame` itself for the aim. Write the first to the camera, keep the second as the
-- aimFrame `kickFree` frame: the cursor ray never moves with the shake.
function CameraMath.shaken(frame: CFrame, trauma: number, t: number, scale: number?): (CFrame, CFrame)
	return frame * CameraMath.shake(trauma, t, scale), frame
end

-- Trauma after an event adds `amount`: capped at 1, never below 0.
function CameraMath.addTrauma(trauma: number, amount: number): number
	return math.clamp(math.max(trauma, 0) + math.max(amount, 0), 0, 1)
end

-- Trauma after `dt` s: linear decay at CameraFeel.Shake.Decay per s, never below 0.
function CameraMath.decayTrauma(trauma: number, dt: number): number
	return math.max(0, math.min(trauma, 1) - Config.CameraFeel.Shake.Decay * math.max(dt, 0))
end

-- The trauma a touch adds on the toucher's screen (§3): `power` 0..1 (outgoing), `incoming` studs/s (receive / dive),
-- `stuffed` (a block that sends the ball back down), `jumpServe` (a Spike-kind touch of a jump serve: x JumpServeScale).
-- Set, Feint, the float Serve and unknown kinds add none.
function CameraMath.actionTrauma(
	kind: string,
	power: number?,
	incoming: number?,
	stuffed: boolean?,
	jumpServe: boolean?
): number
	local tr = Config.CameraFeel.Trauma
	if kind == "Receive" then
		local inc = Config.Feedback.Tiers.Incoming
		local u = math.clamp(((incoming or 0) - inc.SoftSpeed) / (inc.HardSpeed - inc.SoftSpeed), 0, 1)
		return tr.Receive + (tr.Dig - tr.Receive) * u
	elseif kind == "Dive" then
		return tr.Dive
	elseif kind == "Block" then
		return if stuffed then tr.BlockStuff else tr.BlockTouch
	elseif kind == "Spike" then
		local p = math.clamp(power or 0, 0, 1)
		local t = if p < Config.Feedback.Tiers.HeavyPower
			then tr.SpikeSoft
			else tr.SpikeBase + tr.SpikePerPower * p
		return math.min(1, t * (if jumpServe then tr.JumpServeScale else 1))
	end
	return 0
end

-- FOV (degrees) `age` s after a spike of `power`: the player's `baseFov` + PerPowerDeg x power (capped at MaxDeg) x
-- the player's `scale`, rising linearly over Rise s and easing back over Fall s (quadratic). Below MinPower, before
-- the contact and from Rise + Fall on: exactly `baseFov`. The aim always uses `baseFov` (viewportRay).
-- `tune` overrides Config.CameraFeel.Fov (specs only; Config is frozen).
function CameraMath.fovPunch(baseFov: number, age: number, power: number, scale: number?, tune: any?): number
	local f = tune or Config.CameraFeel.Fov
	local p = math.clamp(power, 0, 1)
	if p < f.MinPower or age < 0 or age >= f.Rise + f.Fall then
		return baseFov
	end
	local env: number
	if age < f.Rise then
		env = age / f.Rise
	else
		local u = 1 - (age - f.Rise) / f.Fall
		env = u * u
	end
	-- never zoom in (FIFA's lesson): a negative tune or a NaN scale adds nothing
	local amount = math.max(math.min(f.PerPowerDeg * p, f.MaxDeg) * math.clamp(scale or 1, 0, 1), 0)
	if amount ~= amount then
		return baseFov
	end
	return baseFov + amount * env
end

-- T-255 part C: Back out easing (Roblox EasingStyle.Back, Out) at a in 0..1 with overshoot `s`: 0 at 0, 1 at 1, past
-- 1 in between (the overshoot). Outside 0..1 clamped.
function CameraMath.backOut(a: number, s: number): number
	local u = math.clamp(a, 0, 1) - 1
	return 1 + (s + 1) * u * u * u + s * u * u
end

-- T-255 part C: the walk / sprint FOV the player's `setting` gives: the setting walking, setting - SprintFovDrop
-- sprinting (never below 1 degree). `tune` overrides Config.Camera (specs only).
function CameraMath.targetFov(setting: number, sprinting: boolean, tune: any?): number
	local c = tune or Config.Camera
	return if sprinting then math.max(setting - c.SprintFovDrop, 1) else setting
end

-- T-255 part C: the drawn base FOV's tween state. `from` -> `to` over FovTween s from `start` (os.clock); `setting` is
-- the FieldOfView setting the track last saw.
export type FovTrack = { from: number, to: number, start: number, setting: number }

function CameraMath.newFovTrack(setting: number, now: number): FovTrack
	return { from = setting, to = setting, start = now, setting = setting }
end

-- T-255 part C: the base FOV at `now`, stepping `track`. A walk <-> sprint change starts a Back-out tween from the
-- value drawn now (so a change mid-tween never jumps); a change of the setting itself snaps (the T-042 "applied live").
-- The aim ray takes this value (the T-189 punch goes on top for drawing only). `tune` overrides Config.Camera.
function CameraMath.fovTrack(
	track: FovTrack,
	setting: number,
	sprinting: boolean,
	now: number,
	tune: any?
): number
	local c = tune or Config.Camera
	local function at(t: number): number
		local d = c.FovTween
		local a = if d > 0 then (t - track.start) / d else 1
		if a >= 1 then
			return track.to
		end
		return track.from + (track.to - track.from) * CameraMath.backOut(a, c.BackOvershoot)
	end
	local target = CameraMath.targetFov(setting, sprinting, c)
	if setting ~= track.setting then
		track.from, track.to, track.start, track.setting = target, target, now, setting
	elseif target ~= track.to then
		track.from, track.to, track.start = at(now), target, now
	end
	return at(now)
end

-- T-255 part C: one frame of the walk bob: the offset (studs, camera yaw frame: x right, y up) `dt` s on from `offset`
-- at time `t`. Moving: eased toward (Amp cos(Rate t), Amp |sin(Rate t)|, 0) x `scale` by 1 - (1 - Ease)^(60 dt);
-- stopped: x StopKeep^(60 dt). `scale` <= 0 (Screen effects 0 %) or NaN: no bob at all. `tune` overrides
-- Config.Camera.Bob.
function CameraMath.bobStep(
	offset: Vector3,
	t: number,
	dt: number,
	moving: boolean,
	scale: number,
	tune: any?
): Vector3
	local b = tune or Config.Camera.Bob
	if not (scale > 0) then
		return Vector3.zero
	end
	local frames = math.max(dt, 0) * 60
	if moving then
		local target = Vector3.new(b.Amp * math.cos(b.Rate * t), b.Amp * math.abs(math.sin(b.Rate * t)), 0)
			* math.min(scale, 1)
		return offset + (target - offset) * (1 - (1 - b.Ease) ^ frames)
	end
	return offset * b.StopKeep ^ frames
end

-- T-189 part C: the Screen effects setting (0..100 %) as a 0..1 scale on every kick, shake and FOV punch. Not a
-- number (an old save, a missing key) -> 1 (the default 100 %); NaN -> 0.
function CameraMath.screenScale(setting: any): number
	if type(setting) ~= "number" then
		return 1
	elseif setting ~= setting then
		return 0
	end
	return math.clamp(setting / 100, 0, 1)
end

-- T-189 part C: a directional push kick `age` s after our own stuff block / hard dig: the view pitches up (pushed back
-- toward our own court) by `deg` x `scale` x (1 - age / CameraFeel.Push.Decay)^2; identity before the touch, from
-- Decay on, or at scale 0. Rotation only, like CameraMath.kick: post-multiply it onto the rendered frame.
function CameraMath.pushKick(age: number, deg: number, scale: number?): CFrame
	local decay = Tune.get("CameraFeel.Push.Decay")
	local k = math.clamp(scale or 1, 0, 1) * math.max(deg, 0)
	if age ~= age or age < 0 or age >= decay or decay <= 0 or not (k > 0) then
		return CFrame.identity
	end
	local u = 1 - age / decay
	return CFrame.fromOrientation(math.rad(k * u * u), 0, 0)
end

-- T-189 part C: the push kick's full angle for our own touch: Push.StuffDeg on a stuff block, Push.DigDeg x the
-- receive weight on a Receive / Dive (ReceiveRecoil's smoothstep of the incoming speed over Tiers.Incoming Soft ->
-- Hard: 0 for a soft ball, the full angle only at the hard end), 0 otherwise (and for an unknown incoming speed).
function CameraMath.pushDegrees(kind: string, incoming: number?, stuffed: boolean?): number
	local push = Config.CameraFeel.Push
	if kind == "Block" then
		return if stuffed then push.StuffDeg else 0
	elseif kind ~= "Receive" and kind ~= "Dive" then
		return 0
	end
	local v = incoming
	if v == nil or v ~= v then
		return 0
	end
	local inc = Config.Feedback.Tiers.Incoming
	local u = math.clamp((v - inc.SoftSpeed) / math.max(inc.HardSpeed - inc.SoftSpeed, 1e-6), 0, 1)
	return push.DigDeg * u * u * (3 - 2 * u)
end

-- T-189 part C: the trauma a ball landing at `distance` studs from us adds: Trauma.KillNear when the last touch was a
-- heavy spike (`kind` "Spike", `power` >= Feedback.Tiers.HeavyPower) and it lands within KillNearDistance (either
-- team's kill), else 0.
function CameraMath.landTrauma(kind: string?, power: number?, distance: number): number
	local tr = Config.CameraFeel.Trauma
	if kind ~= "Spike" or power == nil or not (power >= Config.Feedback.Tiers.HeavyPower) then
		return 0
	end
	return if distance <= tr.KillNearDistance then tr.KillNear else 0
end

-- T-189 part C: the frame CameraController writes and the frame it aims from. `unshaken` = the aim camera (position +
-- yaw / pitch); `effects` = every cosmetic rotation (spike kick, push kick, shake), applied in order on top. The aim
-- frame is always `unshaken` itself (with CameraMath.aimFrame and viewportRay at the base FOV: the aim never moves).
function CameraMath.compose(unshaken: CFrame, effects: { CFrame }): (CFrame, CFrame)
	local rendered = unshaken
	for _, rot in effects do
		rendered *= rot
	end
	return rendered, unshaken
end

-- Unit look direction for these angles (= rotation(yaw, pitch).LookVector).
function CameraMath.lookVector(yaw: number, pitch: number): Vector3
	local y, p = math.rad(yaw), math.rad(pitch)
	return Vector3.new(-math.sin(y) * math.cos(p), math.sin(p), -math.cos(y) * math.cos(p))
end

-- Unobstructed camera position: `distance` behind the focus and `shoulderRight` to its right, in camera space.
function CameraMath.desiredPosition(
	focus: Vector3,
	yaw: number,
	pitch: number,
	distance: number,
	shoulderRight: number
): Vector3
	return focus + CameraMath.rotation(yaw, pitch):VectorToWorldSpace(Vector3.new(shoulderRight, 0, distance))
end

-- Pull the camera in front of an obstacle. `hitDistance` = distance from the focus to the first hit along the ray
-- focus -> desired (nil = nothing hit). The result sits `padding` in front of the hit, never closer than `minDistance`.
function CameraMath.pullIn(
	focus: Vector3,
	desired: Vector3,
	hitDistance: number?,
	padding: number,
	minDistance: number
): Vector3
	if hitDistance == nil then
		return desired
	end
	local offset = desired - focus
	local length = offset.Magnitude
	if length < 1e-9 then
		return desired
	end
	return focus + offset.Unit * math.max(minDistance, hitDistance - padding)
end

-- Yaw (degrees) whose level look direction matches `look` (only X/Z are used).
function CameraMath.yawFromLook(look: Vector3): number
	return math.deg(math.atan2(-look.X, -look.Z))
end

-- T-039: multiplicative mouse-wheel zoom. `notches` > 0 zooms out (distance x factor^notches), < 0 zooms in (divides).
-- A step always moves at least minStep x |notches| studs; the result is clamped to [minZoom, maxZoom].
-- Defaults are Config.Camera's (ZoomFactor, MinZoom, MaxZoom, MinZoomStep); pass them to override.
function CameraMath.zoom(
	distance: number,
	notches: number,
	factor: number?,
	minZoom: number?,
	maxZoom: number?,
	minStep: number?
): number
	local f = factor or Config.Camera.ZoomFactor
	local lo = minZoom or Config.Camera.MinZoom
	local hi = maxZoom or Config.Camera.MaxZoom
	local step = minStep or Config.Camera.MinZoomStep
	if notches == 0 then
		return math.clamp(distance, lo, hi)
	end
	local scaled = distance * f ^ notches
	local least = step * math.abs(notches)
	if math.abs(scaled - distance) < least then
		scaled = distance + (if notches > 0 then least else -least)
	end
	return math.clamp(scaled, lo, hi)
end

-- T-117: who owns the viewport this frame. "external" = the replay / hitbox editor's free camera (CameraController:
-- SetExternal; it wins even under the test input lock, and its own controller gates real input); "testFree" = the test
-- input lock's free camera for the watching human; T-118: "spectate" = the same free camera for a spectator (NetRole
-- "Spectator"); "map" = the Stillpoint map view; "aim" = the normal aim camera. The lock wins over spectating (the harness
-- owns the session), and a spectator never has a Stillpoint map (the server refuses its actions).
export type CameraMode = "external" | "testFree" | "spectate" | "map" | "aim"

function CameraMath.cameraMode(
	hasExternal: boolean,
	locked: boolean,
	mapShown: boolean,
	spectating: boolean?
): CameraMode
	if hasExternal then
		return "external"
	elseif locked then
		return "testFree"
	elseif spectating then
		return "spectate"
	elseif mapShown then
		return "map"
	end
	return "aim"
end

-- T-245: the aim camera's mouse rule this frame -> (MouseBehavior name, mouse icon shown). `lock` = the shift-lock
-- mouse lock (wantsLock), `dragTurn` = shift lock off + RMB held (wantsDragTurn), `captured` = a C call wheel is open
-- (HoldTurn) and input is free. The wheel moves only on mouse deltas, and a free cursor (MouseBehavior Default) gives
-- the published Roblox client no usable delta (the human, 8:22 AM Dec 8: "in studio it worked when published it
-- didn't"), so while the wheel is open the cursor is locked where it is (LockCurrentPosition: it is back at the same
-- pixel on close) and hidden (the wheel's dot is the cursor), with no button held, shift lock on or off. Shift lock on
-- keeps LockCenter (already a delta source). Closing the wheel (a call or a forced close) drops `captured`, so the
-- next frame is the mode's own rule again.
export type MouseRule = "LockCenter" | "LockCurrentPosition" | "Default"

function CameraMath.mouseRule(lock: boolean, dragTurn: boolean, captured: boolean): (MouseRule, boolean)
	if lock then
		return "LockCenter", false
	elseif captured then
		return "LockCurrentPosition", false
	elseif dragTurn then
		return "LockCurrentPosition", true
	end
	return "Default", true
end

-- T-117: the look the game reads for the character (facing, set / spike / serve aim). `aimLook` = the aim camera's
-- angles (lookVector(yaw, pitch)): the mouse turns them while unlocked; while the test input lock is on only the harness
-- sets them (NetDebugClient.CameraLook, FaceRequest / SetFlatLook), so they are the harness look vector. `viewportLook`
-- = the viewport camera's look (Roblox's default camera when Config.Camera.LockMouse is false; the free camera while
-- locked). Locked, the viewport never feeds gameplay.
function CameraMath.gameplayLook(
	locked: boolean,
	lockMouse: boolean,
	aimLook: Vector3,
	viewportLook: Vector3?
): Vector3
	if locked or lockMouse or viewportLook == nil then
		return aimLook
	end
	return viewportLook
end

-- T-117 / T-039: the direction touches aim along. Locked: the harness look. Unlocked: the look with shift lock on (or
-- Roblox's camera in charge), else the ray through the cursor (`cursorRay`, nil = no camera yet -> the look).
function CameraMath.gameplayAim(
	locked: boolean,
	lockMouse: boolean,
	shiftLock: boolean,
	aimLook: Vector3,
	viewportLook: Vector3?,
	cursorRay: Vector3?
): Vector3
	local look = CameraMath.gameplayLook(locked, lockMouse, aimLook, viewportLook)
	if locked or shiftLock or not lockMouse or cursorRay == nil then
		return look
	end
	return cursorRay
end

-- T-187 item 3: the camera frame the aim is read from. `written` is the CFrame the aim camera last wrote and `kickFree`
-- the same frame before the T-162 kick (and any later shake) was applied. While the camera still shows that write
-- (`current == written`), aim from the kick-free frame; if anything else moved the camera since (Roblox's camera, the
-- map, the replay), there is no shake of ours on it: aim from `current`.
function CameraMath.aimFrame(current: CFrame, written: CFrame?, kickFree: CFrame?): CFrame
	if written ~= nil and kickFree ~= nil and current == written then
		return kickFree
	end
	return current
end

-- T-187 item 3: unit direction of the ray from camera frame `frame` through viewport pixel (x, y) of a `viewport`-sized
-- view (pixels from the top-left, as Camera:ViewportPointToRay takes them) at vertical field of view `fovDeg`. The
-- same ray as ViewportPointToRay on a camera at `frame` with that FieldOfView, so GetAim can cast it from the unshaken
-- frame and the base FOV (a kick, shake or FOV punch never bends the aim).
function CameraMath.viewportRay(
	frame: CFrame,
	fovDeg: number,
	viewport: Vector2,
	x: number,
	y: number
): Vector3
	if viewport.X <= 0 or viewport.Y <= 0 then
		return frame.LookVector
	end
	local tanHalf = math.tan(math.rad(fovDeg) / 2)
	local nx = (2 * x / viewport.X - 1) * tanHalf * viewport.X / viewport.Y
	local ny = (1 - 2 * y / viewport.Y) * tanHalf
	return frame:VectorToWorldSpace(Vector3.new(nx, ny, -1)).Unit
end

-- T-139 static read: true when both lists hold the same items in the same order (CameraController writes its
-- ray filter only when the excluded list changes).
function CameraMath.sameList(a: { any }, b: { any }): boolean
	if #a ~= #b then
		return false
	end
	for i, item in a do
		if b[i] ~= item then
			return false
		end
	end
	return true
end

return CameraMath
