--!strict
-- R-198: a practice bot's take-off / landing one-shots meet its DRAWN root. The server flips NetBotAir with the first
-- airborne root sample; the client draws the root Anim.BotRenderDelay behind (BotInterp). This sim runs the client
-- chain frame by frame, exactly as BotLocomotion (PreRender: push root + flag, draw; PreAnimation: observed velocity)
-- and BodyAnimator (PreSimulation: PoseMath.jumpEdgeStep) call it:
--   server: 60 Hz heartbeat, a root sample replicated every 1/30 s while the root moves (a still bot sends nothing,
--           R-076); the jump is ballistic (vy0, g), NetBotAir true from the first airborne sample, false from the
--           first sample back on the floor;
--   client: at `fps`, each sample received on the first frame at or after its send time + latency.
-- A bot's NetBotAir only turns true in BotService's take-off hook, so a bot's drawn airborne edge is always a jump:
-- BodyAnimator passes PoseMath.BOT_LAUNCH_VY (no vy gate) for a tracked bot. The drawn root's first segment can rise
-- slowly (the jump started late in that replication interval), so the observed vy may sit under JumpMath.LAUNCH_VY
-- for several 144 fps frames.
-- Rows: Takeoff starts within one frame (either side) of the drawn root leaving the floor; Landing within one frame of it reaching the
-- floor (not 1/30 s early); one take-off per jump. Mutations: the raw attribute (the newest received flag, the old
-- read) loses the take-off and lands early; the player vy gate on the drawn flag starts late at 144 fps.

local BotInterp = require("../src/shared/BotInterp")
local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local expect = require("./expect")

local DELAY = Config.Anim.BotRenderDelay
local TAU = Config.Anim.BotVelocitySmooth
local MAX_STEP = Config.Net.MaxRootStep
local LAND_MIN_AIR = Config.Anim.LandMinAir
local PLAYER_LAUNCH_VY = 1 -- JumpMath.LAUNCH_VY
local FLOOR = 3

export type Opts = {
	fps: number,
	vy0: number,
	g: number,
	runX: number, -- studs/s along X (0 = a standing jump: nothing is sent before it)
	jumpAt: number, -- server time of the take-off
	phase: number, -- send phase of the 30 Hz stream
	latency: number,
	raw: boolean?, -- mutation: read the newest received flag (the old liveSource.airborne)
	playerGate: boolean?, -- mutation: JumpMath.LAUNCH_VY instead of PoseMath.BOT_LAUNCH_VY
}

export type Result = {
	leftFrame: number?, -- first frame the drawn root is above the floor
	takeoffFrames: { number },
	floorFrame: number?, -- first frame after that the drawn root is back on the floor
	landingFrame: number?,
}

local function serverY(o: Opts, t: number): (number, boolean)
	if t < o.jumpAt then
		return FLOOR, false
	end
	local dt = t - o.jumpAt
	local y = FLOOR + o.vy0 * dt - 0.5 * o.g * dt * dt
	if y <= FLOOR then
		return FLOOR, false
	end
	return y, true
end

local function run(o: Opts): Result
	local buf = BotInterp.new()
	local flags = BotInterp.newFlags()
	local edge = PoseMath.newJumpEdge()
	local dt = 1 / o.fps
	local interval = math.max(DELAY, 1 / 30)
	local airTime = 2 * o.vy0 / o.g
	-- the server stream: (sendTime, cf, air). A still bot sends one rest sample long before, then nothing until it moves.
	local sends = {}
	local lastCf: CFrame? = nil
	local k = 0
	while true do
		local t = o.phase + k / 30
		if t > o.jumpAt + airTime + 1 then
			break
		end
		local y, air = serverY(o, t)
		local cf = CFrame.new(o.runX * t, y, 0)
		if lastCf == nil or cf ~= lastCf then
			table.insert(sends, { t = t, cf = cf, air = air })
			lastCf = cf
		end
		k += 1
	end
	local nextSend = 1
	local rawAir = false
	local prevPos: Vector3? = nil
	local vel = Vector3.zero
	local res: Result = { takeoffFrames = {} }
	local frames = math.floor((o.jumpAt + airTime + 0.8) * o.fps)
	for f = 0, frames do
		local now = f * dt
		-- PreRender (BotLocomotion.render): replicated root + NetBotAir, read the same frame
		while nextSend <= #sends and sends[nextSend].t + o.latency <= now + 1e-9 do
			BotInterp.push(buf, now, sends[nextSend].cf, MAX_STEP, interval)
			rawAir = sends[nextSend].air
			nextSend += 1
		end
		BotInterp.pushFlag(flags, buf, now, rawAir)
		local cf = BotInterp.sample(buf, now - DELAY)
		local pos = if cf then cf.Position else Vector3.new(0, FLOOR, 0)
		-- PreAnimation (BotLocomotion.step)
		vel = PoseMath.observedVelocity(prevPos, pos, dt, vel, TAU, MAX_STEP)
		prevPos = pos
		-- PreSimulation (BodyAnimator: liveSource.airborne, jumpEdgeStep)
		local air = if o.raw then rawAir else (BotInterp.flagAt(flags, now - DELAY) == true)
		local shot = PoseMath.jumpEdgeStep(
			edge,
			air,
			now,
			vel.Y,
			if o.playerGate then PLAYER_LAUNCH_VY else PoseMath.BOT_LAUNCH_VY,
			LAND_MIN_AIR
		)
		local above = pos.Y > FLOOR + 1e-6
		if above and res.leftFrame == nil then
			res.leftFrame = f
		end
		if not above and res.leftFrame ~= nil and res.floorFrame == nil then
			res.floorFrame = f
		end
		if shot == "Takeoff" then
			table.insert(res.takeoffFrames, f)
		elseif shot == "Landing" or shot == "BlockLanding" then
			res.landingFrame = res.landingFrame or f
		end
	end
	return res
end

local function opts(fps: number, over: { [string]: any }?): Opts
	local o: Opts = {
		fps = fps,
		vy0 = 40,
		g = 196.2,
		runX = 0,
		jumpAt = 1.013,
		phase = 0.004,
		latency = 0.05,
	}
	for key, v in over or {} do
		(o :: any)[key] = v
	end
	return o
end

-- the cases: standing block jump and a running approach, two jump heights, several send / take-off phases
local function cases(fps: number): { Opts }
	local list = {}
	for _, runX in { 0, 16 } do
		for _, vy0 in { 25, 40 } do
			for _, jumpAt in { 1.0, 1.009, 1.021, 1.031 } do
				table.insert(list, opts(fps, { runX = runX, vy0 = vy0, jumpAt = jumpAt }))
			end
		end
	end
	return list
end

local function label(o: Opts): string
	return `fps {o.fps} run {o.runX} vy0 {o.vy0} jumpAt {o.jumpAt}`
end

return function(test)
	test(
		"R-198: Takeoff once per jump, within one frame of the drawn root leaving the floor (30 / 60 / 144 fps)",
		function()
			for _, fps in { 30, 60, 144 } do
				for _, o in cases(fps) do
					local r = run(o)
					expect.truthy(r.leftFrame ~= nil, `{label(o)}: the drawn root never left the floor`)
					expect.equal(#r.takeoffFrames, 1, `{label(o)}: take-off one-shots`)
					local d = (r.takeoffFrames[1] or math.huge) - (r.leftFrame :: number)
					expect.truthy(
						d >= -1 and d <= 1,
						`{label(o)}: take-off {d} frames from the drawn root left the floor`
					)
				end
			end
		end
	)

	test(
		"R-198: Landing within one frame of the drawn root reaching the floor, never 1/30 s early",
		function()
			for _, fps in { 30, 60, 144 } do
				for _, o in cases(fps) do
					local r = run(o)
					expect.truthy(r.floorFrame ~= nil and r.landingFrame ~= nil, `{label(o)}: no landing`)
					local d = (r.landingFrame :: number) - (r.floorFrame :: number)
					expect.truthy(
						d >= -1 and d <= 1,
						`{label(o)}: landing {d} frames from the drawn root reaching the floor`
					)
				end
			end
		end
	)

	test("R-198 mutation: the raw NetBotAir attribute (the old read) loses the take-off", function()
		local lost = 0
		for _, fps in { 30, 60, 144 } do
			for _, o in cases(fps) do
				o.raw = true
				o.playerGate = true
				if #run(o).takeoffFrames == 0 then
					lost += 1
				end
			end
		end
		expect.truthy(lost >= 20, `raw attribute lost {lost} of 48 take-offs (the bug: most of them)`)
	end)

	test("R-198 mutation: the raw attribute lands a frame or more early", function()
		local early = 0
		for _, o in cases(60) do
			o.raw = true
			local r = run(o)
			if r.landingFrame and r.floorFrame and r.landingFrame < r.floorFrame - 1 then
				early += 1
			end
		end
		expect.truthy(early >= 8, `raw attribute: {early} of 16 landings early`)
	end)

	test(
		"R-198: pushFlag stamps a take-off at the previous root sample, a landing at its receive time",
		function()
			local buf = BotInterp.new()
			local flags = BotInterp.newFlags()
			expect.equal(BotInterp.flagAt(flags, 0), nil)
			BotInterp.push(buf, 1, CFrame.new(0, 3, 0), MAX_STEP, 1 / 30)
			BotInterp.pushFlag(flags, buf, 1, false)
			expect.equal(BotInterp.flagAt(flags, -100), false, "the first value covers every earlier time")
			BotInterp.push(buf, 1 + 1 / 30, CFrame.new(0, 4, 0), MAX_STEP, 1 / 30)
			BotInterp.pushFlag(flags, buf, 1 + 1 / 30, true)
			expect.equal(BotInterp.flagAt(flags, 1 - 1e-6), false)
			expect.equal(
				BotInterp.flagAt(flags, 1),
				true,
				"take-off at the previous sample (the drawn root starts rising)"
			)
			BotInterp.pushFlag(flags, buf, 1.2, true) -- same value: nothing stored
			expect.equal(#flags.entries, 2)
			BotInterp.push(buf, 1.5, CFrame.new(0, 3, 0), MAX_STEP, 1 / 30)
			BotInterp.pushFlag(flags, buf, 1.5, false)
			expect.equal(BotInterp.flagAt(flags, 1.5 - 1e-6), true)
			expect.equal(BotInterp.flagAt(flags, 1.5), false, "landing at its own receive time")
		end
	)

	test(
		"R-198: a take-off with no new root sample this frame is stamped at its receive time; stamps never go back",
		function()
			local buf = BotInterp.new()
			local flags = BotInterp.newFlags()
			BotInterp.push(buf, 0, CFrame.new(0, 3, 0), MAX_STEP, 1)
			BotInterp.push(buf, 0.5, CFrame.new(1, 3, 0), MAX_STEP, 1)
			BotInterp.pushFlag(flags, buf, 0.5, false)
			BotInterp.pushFlag(flags, buf, 0.7, true) -- newest sample is 0.5 < 0.7: stamped 0.7
			expect.equal(BotInterp.flagAt(flags, 0.69), false)
			expect.equal(BotInterp.flagAt(flags, 0.7), true)
			BotInterp.pushFlag(flags, buf, 0.6, false) -- an older receive time is clamped to the last change
			expect.equal(BotInterp.flagAt(flags, 0.7), false)
			expect.equal(flags.entries[#flags.entries].t, 0.7, "the stamp is clamped, not 0.6")
		end
	)

	test(
		"R-198 mutation: flag buffer keeps the newest 8 changes; before the oldest holds the oldest",
		function()
			local buf = BotInterp.new()
			local flags = BotInterp.newFlags()
			for i = 0, 11 do
				BotInterp.pushFlag(flags, buf, i, i % 2 == 1)
			end
			expect.equal(#flags.entries, 8)
			expect.equal(flags.entries[1].t, 4)
			expect.equal(BotInterp.flagAt(flags, 0), flags.entries[1].v)
			expect.equal(BotInterp.flagAt(flags, 11), true)
			expect.equal(BotInterp.flagAt(flags, 10.5), false)
		end
	)

	test(
		"R-198 mutation: the player vy gate on the drawn flag starts the take-off late at 144 fps",
		function()
			local late = 0
			for _, o in cases(144) do
				o.playerGate = true
				local r = run(o)
				local first = r.takeoffFrames[1]
				if first == nil or first - (r.leftFrame :: number) > 1 then
					late += 1
				end
			end
			expect.truthy(late >= 4, `player gate: {late} of 16 take-offs late or lost`)
		end
	)

	test("R-198: BOT_LAUNCH_VY: any vy on a bot's airborne edge is a take-off; NaN is not", function()
		expect.truthy(PoseMath.edgeTakeoff(false, 0, PoseMath.BOT_LAUNCH_VY))
		expect.truthy(PoseMath.edgeTakeoff(false, -50, PoseMath.BOT_LAUNCH_VY))
		expect.equal(
			PoseMath.edgeTakeoff(true, 0, PoseMath.BOT_LAUNCH_VY),
			false,
			"a running take-off isn't restarted"
		)
		expect.equal(PoseMath.edgeTakeoff(false, 0 / 0, PoseMath.BOT_LAUNCH_VY), false)
	end)
end
