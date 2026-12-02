--!strict
-- DeadBall (T-020): cosmetic bounce & roll of a ball after the rally is decided. Pure: no Instance / `game` access.
--
-- The server decides the rally at first floor contact; afterwards each client animates the dead ball locally with
-- this module (no network traffic, not deterministic across clients, purely visual). Integrated in fixed sub-steps
-- so the result does not depend on the frame rate.
--   * floor contact (centre at BallSim.floorContactY moving down): vy = -vy x Ball.BounceRestitution, horizontal
--     velocity x Ball.BounceFriction. A rebound slower than Ball.BounceStopSpeed switches to rolling.
--   * rolling: on the floor, horizontal speed drops by Ball.RollDeceleration per second until 0 (then stopped).
--     The ball spins around up x velocity at speed / radius (rolling without slipping).
--   * crossing the net plane (X = 0) below the net top within the net's Z span: vx = -vx x Ball.NetDamping
--     (same solid net as BallSim.plan).
--   * stays on the run-off floor (court + Court.OutMargin): stops at the edge (that velocity component -> 0).

local BallSim = require("./BallSim")
local Config = require("./Config")
local Court = require("./Court")

export type State = {
	pos: Vector3, -- ball centre
	vel: Vector3,
	time: number, -- server time `pos`/`vel` are for
	rolling: boolean,
	stopped: boolean,
	rotation: CFrame, -- accumulated spin (rotation only), applied as CFrame.new(pos) * rotation
	impacts: number, -- T-043: floor contacts so far (bounces + the one that starts rolling)
	lastImpactSpeed: number, -- T-043: vertical speed (studs/s, >= 0) of the latest floor contact
}

local DeadBall = {}

-- Fixed integration sub-step, seconds.
DeadBall.STEP = 1 / 120

function DeadBall.new(pos: Vector3, vel: Vector3, time: number): State
	return {
		pos = pos,
		vel = vel,
		time = time,
		rolling = false,
		stopped = false,
		rotation = CFrame.identity,
		impacts = 0,
		lastImpactSpeed = 0,
	}
end

-- Largest |x| / |z| of the ball centre on the run-off floor.
function DeadBall.edgeX(): number
	return Court.halfLength() + Config.Court.OutMargin - BallSim.radius()
end

function DeadBall.edgeZ(): number
	return Court.halfWidth() + Config.Court.OutMargin - BallSim.radius()
end

local function spin(state: State, horizontal: Vector3, dt: number)
	local speed = horizontal.Magnitude
	if speed <= 0 then
		return
	end
	local axis = Vector3.new(horizontal.Z, 0, -horizontal.X).Unit -- up x horizontal
	state.rotation = CFrame.fromAxisAngle(axis, speed / BallSim.radius() * dt) * state.rotation
end

-- Advance `state` by `dt` seconds (one integration step). Mutates and returns `state`.
function DeadBall.step(state: State, dt: number): State
	if state.stopped or dt <= 0 then
		state.time += math.max(dt, 0)
		return state
	end
	local ball = Config.Ball
	local s = BallSim.timeScale() -- T-140: the dead ball keeps the slower ball's time (g x s^2, speeds x s)
	local floorY = BallSim.floorContactY()
	local prev = state.pos
	local pos, vel

	if state.rolling then
		local horizontal = Vector3.new(state.vel.X, 0, state.vel.Z)
		local speed = horizontal.Magnitude
		local newSpeed = math.max(speed - ball.RollDeceleration * s * s * dt, 0)
		vel = if speed > 0 then horizontal * (newSpeed / speed) else Vector3.zero
		local avg = (horizontal + vel) / 2
		pos = Vector3.new(prev.X + avg.X * dt, floorY, prev.Z + avg.Z * dt)
		spin(state, avg, dt)
		if newSpeed <= 0 then
			state.stopped = true
		end
	else
		local g = ball.Gravity * s * s
		vel = state.vel - Vector3.new(0, g * dt, 0)
		pos = prev + state.vel * dt - Vector3.new(0, 0.5 * g * dt * dt, 0)
		if pos.Y <= floorY and vel.Y < 0 then
			state.impacts += 1
			state.lastImpactSpeed = -vel.Y
			local rebound = -vel.Y * ball.BounceRestitution
			local hx, hz = vel.X * ball.BounceFriction, vel.Z * ball.BounceFriction
			pos = Vector3.new(pos.X, floorY, pos.Z)
			if rebound < ball.BounceStopSpeed * s then
				state.rolling = true
				vel = Vector3.new(hx, 0, hz)
			else
				vel = Vector3.new(hx, rebound, hz)
			end
		end
	end

	-- Net: a solid wall below the net top across its Z span.
	if prev.X ~= 0 and (prev.X < 0) ~= (pos.X < 0) then
		local f = prev.X / (prev.X - pos.X)
		local cross = prev:Lerp(pos, f)
		if cross.Y < Court.netTopY() and math.abs(cross.Z) <= BallSim.netHalfWidth() then
			local reflectedX = -pos.X * ball.NetDamping
			if reflectedX == 0 then
				reflectedX = if prev.X < 0 then -1e-3 else 1e-3
			end
			pos = Vector3.new(reflectedX, pos.Y, pos.Z)
			vel = Vector3.new(-vel.X * ball.NetDamping, vel.Y, vel.Z)
		end
	end

	-- Run-off floor edge: stop there.
	local ex, ez = DeadBall.edgeX(), DeadBall.edgeZ()
	if math.abs(pos.X) > ex then
		pos = Vector3.new(math.sign(pos.X) * ex, pos.Y, pos.Z)
		vel = Vector3.new(0, vel.Y, vel.Z)
	end
	if math.abs(pos.Z) > ez then
		pos = Vector3.new(pos.X, pos.Y, math.sign(pos.Z) * ez)
		vel = Vector3.new(vel.X, vel.Y, 0)
	end
	if state.rolling and vel.Magnitude <= 0 then
		state.stopped = true
	end

	state.pos, state.vel = pos, if state.stopped then Vector3.zero else vel
	state.time += dt
	return state
end

-- Advance `state` to server time `now` in DeadBall.STEP sub-steps (the last one shorter). Mutates and returns it.
function DeadBall.advanceTo(state: State, now: number): State
	while state.time < now - 1e-9 do
		if state.stopped then
			state.time = now
			break
		end
		DeadBall.step(state, math.min(DeadBall.STEP, now - state.time))
	end
	return state
end

return DeadBall
