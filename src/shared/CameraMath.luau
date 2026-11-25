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

return CameraMath
