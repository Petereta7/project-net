--!strict
-- T-087 step 1: ReplayCam — the replay's free camera, pure (ReplayController feeds it input and real dt).
--
-- State {pos, yaw, pitch, baseSpeed}. yaw 0 looks along -Z (CameraMath's convention), pitch + looks up.
--   * start(servingSide): behind that team's baseline (Config.Replay.FreeCamStartBack studs), height FreeCamStartHeight,
--     looking at the net's centre top.
--   * step(cam, move, dt, mul): `move` in camera axes (X right, Y world up, Z forward; each −1..1), speed = baseSpeed ×
--     mul (Shift × FreeCamFastMul, Ctrl × FreeCamSlowMul), forward / right follow the full look (fly, not walk).
--   * look(cam, dx, dy): mouse pixels × FreeCamDegreesPerPixel; pitch clamped to ±89°.
--   * wheel(cam, notches): baseSpeed × FreeCamWheelStep^notches, clamped to FreeCamMinSpeed..FreeCamMaxSpeed.
--   * Every move is clamped to the bounds: the court + FreeCamMargin on X / Z, height FreeCamMinHeight..FreeCamMaxHeight
--     above the floor.

local Config = require("./Config")
local Court = require("./Court")

local ReplayCam = {}

export type Cam = { pos: Vector3, yaw: number, pitch: number, baseSpeed: number }

local R = Config.Replay

function ReplayCam.bounds(): (Vector3, Vector3)
	local hx = Court.halfLength() + R.FreeCamMargin
	local hz = Court.halfWidth() + R.FreeCamMargin
	return Vector3.new(-hx, Court.FLOOR_Y + R.FreeCamMinHeight, -hz),
		Vector3.new(hx, Court.FLOOR_Y + R.FreeCamMaxHeight, hz)
end

function ReplayCam.clamp(p: Vector3): Vector3
	local lo, hi = ReplayCam.bounds()
	local x = if p.X == p.X then p.X else 0
	local y = if p.Y == p.Y then p.Y else lo.Y
	local z = if p.Z == p.Z then p.Z else 0
	return Vector3.new(math.clamp(x, lo.X, hi.X), math.clamp(y, lo.Y, hi.Y), math.clamp(z, lo.Z, hi.Z))
end

-- Unit look direction for (yaw, pitch) in degrees.
function ReplayCam.lookVector(yaw: number, pitch: number): Vector3
	local y, p = math.rad(yaw), math.rad(pitch)
	return Vector3.new(-math.sin(y) * math.cos(p), math.sin(p), -math.cos(y) * math.cos(p))
end

local function anglesOf(dir: Vector3): (number, number)
	local flat = math.sqrt(dir.X * dir.X + dir.Z * dir.Z)
	return math.deg(math.atan2(-dir.X, -dir.Z)), math.deg(math.atan2(dir.Y, flat))
end

-- Behind `side`'s baseline (A = −X) at the start height, looking at the net's centre top.
function ReplayCam.start(side: string?): Cam
	local sign = if side == "B" then 1 else -1
	local pos = ReplayCam.clamp(
		Vector3.new(sign * (Court.halfLength() + R.FreeCamStartBack), Court.FLOOR_Y + R.FreeCamStartHeight, 0)
	)
	local target = Vector3.new(0, Court.FLOOR_Y + Court.netTopY(), 0)
	local yaw, pitch = anglesOf(target - pos)
	return { pos = pos, yaw = yaw, pitch = pitch, baseSpeed = R.FreeCamSpeed }
end

function ReplayCam.look(cam: Cam, dx: number, dy: number)
	if dx ~= dx or dy ~= dy then
		return
	end
	cam.yaw = (cam.yaw - dx * R.FreeCamDegreesPerPixel) % 360
	cam.pitch = math.clamp(cam.pitch - dy * R.FreeCamDegreesPerPixel, -89, 89)
end

function ReplayCam.wheel(cam: Cam, notches: number)
	if notches ~= notches then
		return
	end
	cam.baseSpeed =
		math.clamp(cam.baseSpeed * R.FreeCamWheelStep ^ notches, R.FreeCamMinSpeed, R.FreeCamMaxSpeed)
end

-- Speed multiplier for the held modifiers.
function ReplayCam.multiplier(fast: boolean, slow: boolean): number
	return (if fast then R.FreeCamFastMul else 1) * (if slow then R.FreeCamSlowMul else 1)
end

function ReplayCam.step(cam: Cam, move: Vector3, dt: number, mul: number)
	if dt ~= dt or dt <= 0 or mul ~= mul then
		return
	end
	local look = ReplayCam.lookVector(cam.yaw, cam.pitch)
	local right = ReplayCam.lookVector(cam.yaw - 90, 0)
	local dir = right * move.X + Vector3.yAxis * move.Y + look * move.Z
	if dir.Magnitude > 1 then
		dir = dir.Unit
	end
	cam.pos = ReplayCam.clamp(cam.pos + dir * (cam.baseSpeed * mul * dt))
end

-- T-117: the held fly keys -> `move` for step (X = D − A, Y = E − Q, Z = W − S).
function ReplayCam.keyMove(w: boolean, a: boolean, s: boolean, d: boolean, q: boolean, e: boolean): Vector3
	local function axis(pos: boolean, neg: boolean): number
		return (if pos then 1 else 0) - (if neg then 1 else 0)
	end
	return Vector3.new(axis(d, a), axis(e, q), axis(w, s))
end

-- T-117: a free camera that starts where `cf` is (clamped to the bounds) and looks the same way, so the test lock's
-- free camera takes over the view without a jump.
function ReplayCam.fromCFrame(cf: CFrame): Cam
	local look = cf.LookVector
	local yaw, pitch = anglesOf(look)
	if yaw ~= yaw or pitch ~= pitch then
		yaw, pitch = 0, 0
	end
	return {
		pos = ReplayCam.clamp(cf.Position),
		yaw = yaw % 360,
		pitch = math.clamp(pitch, -89, 89),
		baseSpeed = R.FreeCamSpeed,
	}
end

function ReplayCam.cframe(cam: Cam): CFrame
	return CFrame.lookAt(cam.pos, cam.pos + ReplayCam.lookVector(cam.yaw, cam.pitch))
end

return ReplayCam
