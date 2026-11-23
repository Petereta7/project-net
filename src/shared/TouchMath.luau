--!strict
-- TouchMath (T-015): pure touch geometry + launch velocities. No Instance / `game` access (unit-tested in Lune).
--
-- Receive (GDD 3.4): the ball leaves the contact point along the player's facing (yaw), rotated by an angular error,
-- in a high soft arc whose apex is Config.Receive.ArcHeight above the contact. Horizontal distance to the floor
-- contact (ball centre at BallSim.floorContactY) = lerp(ShortDistance, LongDistance, 1 - |pitch| / 90) x power,
-- where pitch is the camera pitch in degrees (level camera -> long pass, up or down -> short pass).
--
-- Receive hitbox: a sphere of radius Config.Receive.HitboxRadius (x Zone hitbox multiplier) centred
-- Config.Receive.HitboxForward studs in front of the HumanoidRootPart along its horizontal facing.

local BallSim = require("./BallSim")
local Config = require("./Config")

local TouchMath = {}

-- Horizontal unit vector of `v`, or nil if `v` has (almost) no horizontal component.
function TouchMath.flatUnit(v: Vector3): Vector3?
	local flat = Vector3.new(v.X, 0, v.Z)
	if flat.Magnitude < 1e-6 then
		return nil
	end
	return flat.Unit
end

-- Pitch of a direction in degrees (-90..90, positive = up). Zero vector -> 0.
function TouchMath.pitchDegrees(dir: Vector3): number
	local m = dir.Magnitude
	if m < 1e-6 then
		return 0
	end
	return math.deg(math.asin(math.clamp(dir.Y / m, -1, 1)))
end

-- Rotate a vector about the world Y axis by `degrees` (positive = counter-clockwise seen from above, i.e. +X -> -Z).
function TouchMath.rotateYaw(v: Vector3, degrees: number): Vector3
	local a = math.rad(degrees)
	local c, s = math.cos(a), math.sin(a)
	return Vector3.new(v.X * c + v.Z * s, v.Y, -v.X * s + v.Z * c)
end

-- Largest angular error (degrees) for a receive at `charge` (0..1): MaxAngularErrorDegrees x (1 - charge).
function TouchMath.receiveMaxErrorDegrees(charge: number): number
	return Config.Receive.MaxAngularErrorDegrees * (1 - math.clamp(charge, 0, 1))
end

-- Horizontal pass distance for a camera pitch (degrees, clamped to +-90), before the power multiplier.
function TouchMath.receiveDistance(pitchDeg: number): number
	local p = math.abs(math.clamp(pitchDeg, -90, 90))
	local r = Config.Receive
	return r.ShortDistance + (r.LongDistance - r.ShortDistance) * (1 - p / 90)
end

-- Launch velocity of a receive from `contact`. `yawDir` is the facing (made horizontal + unit here), `errorDeg` the
-- yaw error already drawn by the caller (within +-receiveMaxErrorDegrees(charge)), `g` gravity, `power` the touch
-- power multiplier (stamina x Zone, default 1) which scales the distance. `_charge` is accepted for the T-015 API;
-- its only effect today is the error range the caller draws from.
function TouchMath.receiveVelocity(
	contact: Vector3,
	yawDir: Vector3,
	pitchDeg: number,
	_charge: number,
	errorDeg: number,
	g: number,
	power: number?
): Vector3
	local dir = TouchMath.rotateYaw(TouchMath.flatUnit(yawDir) or Vector3.xAxis, errorDeg)
	local distance = TouchMath.receiveDistance(pitchDeg) * (power or 1)
	local arc = Config.Receive.ArcHeight
	local vy = math.sqrt(2 * g * arc)
	local drop = contact.Y - BallSim.floorContactY()
	local flightTime = (vy + math.sqrt(math.max(0, vy * vy + 2 * g * drop))) / g
	local horizontal = dir * (distance / flightTime)
	return Vector3.new(horizontal.X, vy, horizontal.Z)
end

-- Centre of the receive hitbox for a root part at `rootPos` facing `look`.
function TouchMath.receiveHitboxCentre(rootPos: Vector3, look: Vector3): Vector3
	local facing = TouchMath.flatUnit(look) or Vector3.zero
	return rootPos + facing * Config.Receive.HitboxForward
end

-- Is the ball centre inside the receive hitbox? `hitboxMult` = Zone hitbox multiplier, `tolerance` extra studs
-- (the server adds Config.Net.HitTolerance for latency; the client passes 0).
function TouchMath.inReceiveHitbox(
	ballPos: Vector3,
	rootPos: Vector3,
	look: Vector3,
	hitboxMult: number,
	tolerance: number
): boolean
	local centre = TouchMath.receiveHitboxCentre(rootPos, look)
	return (ballPos - centre).Magnitude <= Config.Receive.HitboxRadius * hitboxMult + tolerance
end

return TouchMath
