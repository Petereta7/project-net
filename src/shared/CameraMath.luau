--!strict
-- CameraMath (T-028): pure maths behind CameraController's mouse-locked over-the-shoulder camera.
-- Angles are degrees at the API, radians inside. Yaw turns about world Y (0 = looking along -Z, 90 = looking along
-- -X), pitch about the camera's X axis (positive = looking up). Rotation order YXZ, like CFrame.fromOrientation.

local Config = require("./Config")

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
