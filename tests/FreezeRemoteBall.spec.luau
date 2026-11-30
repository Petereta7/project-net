--!strict
-- R-038 (A-110 §3, remote drawDelay): a client that draws the ball `drawDelay` behind real time (R-072 follow-up: the
-- last touch was another actor's) sees a Stillpoint freeze one way late. The hold draws the ball at the contact point
-- while frozen. On the unfreeze its drawn clock is drawDelay before the frozen instant, so drawing the shifted path
-- there puts the ball drawDelay x speed back from the contact point: it glides back and flies through the contact a
-- second time. FreezePredict.holdShown keeps the hold until the drawn clock reaches the instant.
-- The end-to-end rows model that client frame by frame (30 / 60 / 144 fps, lag 0.1, drawDelay 0 / 0.05 / 0.1 / 0.2) with
-- the server's channels: NetFreezeClock, the shifted BallTrajectory and Net.Freeze in every order, then the end
-- attribute, Net.Freeze inactive and the timeout's drop (BallSim.dropAt at the instant, no requestTime).

local fs = require("@lune/fs")

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local FreezeMirror = require("../src/shared/FreezeMirror")
local FreezePredict = require("../src/shared/FreezePredict")
local Reconcile = require("../src/shared/Reconcile")
local TechniqueMath = require("../src/shared/TechniqueMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local FREEZE = Config.Techniques.Stillpoint.FreezeTime
local MAX_REWIND = Config.Net.MaxRewind
local RECONCILE = Config.Ball.ReconcileTime
local EPS = FreezePredict.HoldEpsilon
local OS_OFFSET = -873.25
local ONE_WAY = 0.05 -- IncomingReplicationLag 0.1 round trip, both the hitter's and this client's

type Rule = (
	frozen: boolean,
	sawFrozen: boolean,
	ended: boolean,
	drawClock: number,
	holdAt: number?
) -> boolean

-- The pre-fix rule (the mutation): the hold ends with the freeze, whatever the drawn clock.
local function oldRule(frozen: boolean, sawFrozen: boolean, ended: boolean, _c: number, _h: number?): boolean
	if frozen then
		return true
	end
	if sawFrozen then
		return false
	end
	return not ended
end

local function setBall(t0: number): Trajectory.Trajectory
	local g, k = BallSim.feelFor("Set")
	return Trajectory.new(Vector3.new(-6, 9, 2), Vector3.new(4, 22, -1.5), t0, nil, g, k)
end

type Arrivals = { attr: number, path: number, event: number, endAttr: number, endEvent: number, drop: number }

type Run = {
	maxBack: number, -- after the unfreeze: the most the drawn ball moved backward along its drawn path in a frame (studs)
	releaseOffset: number, -- the offset the hold's release blends (0 = released on the path)
	maxExcessStep: number, -- after the unfreeze: max drawn step minus the fastest path step over that frame
	postHoldFrames: number, -- frames the hold drew the ball after the clock unfroze
	frozenMove: number, -- frozen frames after the retarget blend: max distance from the contact point
	lateDrop: number?, -- the drop switched in with the drawn clock already past its t0: the drawn jump (studs), else nil
	contactSpeed: number, -- the ball's speed at the contact (studs/s)
}

local function run(fps: number, delay: number, arr: Arrivals, rule: Rule): Run
	local dt = 1 / fps
	local P = 1000.0037 -- the hitter's press (game = real: no freeze before)
	local traj = setBall(P - 0.12) -- rising fast at the press (~15 studs/s): a glide back shows
	local R = P + ONE_WAY
	local d, untilReal = TechniqueMath.freezeShift(P, R, R, FREEZE, MAX_REWIND)
	local shifted = TechniqueMath.shiftTrajectory(traj, d)
	local contact = Trajectory.positionAt(traj, P)
	local drop = BallSim.dropAt(shifted, R)
	local speed = 0
	for k = 0, 160 do
		local tau = R - 0.3 + k * 0.01
		speed = math.max(
			speed,
			Trajectory.velocityAt(shifted, tau).Magnitude,
			Trajectory.velocityAt(drop, math.max(tau, R)).Magnitude
		)
	end
	local m = FreezeMirror.new()
	-- BallRenderer's state
	local track, before = traj, nil :: Trajectory.Trajectory?
	local hold: FreezePredict.Hold? = nil
	local sawFrozen, ended, holdAt = false, false, nil :: number?
	local heldLast: Vector3? = nil
	local blendOffset: Vector3?, blendStart = nil, 0
	local r: Run = {
		maxBack = 0,
		releaseOffset = 0,
		maxExcessStep = 0,
		postHoldFrames = 0,
		frozenMove = 0,
		lateDrop = nil,
		contactSpeed = Trajectory.velocityAt(traj, P).Magnitude,
	}
	local lateSwitch = false
	local function pathAt(clock: number): Vector3
		local b = before
		if b and clock < track.t0 then
			return Trajectory.positionAt(b, clock)
		end
		return Trajectory.positionAt(track, clock)
	end
	local function release(clock: number, real: number, natural: number)
		local at = holdAt
		hold, holdAt = nil, nil
		local from = heldLast
		heldLast = nil
		if from then
			local offset = Reconcile.offsetFrom(from, pathAt(FreezePredict.releaseRef(clock, at, natural)))
			r.releaseOffset = math.max(r.releaseOffset, offset.Magnitude)
			if offset.Magnitude > EPS then
				blendOffset, blendStart = offset, real
			else
				blendOffset = nil
			end
		end
	end
	local function update(clock: number, real: number, natural: number): boolean
		if not hold then
			return false
		end
		local frozen = FreezeMirror.isFrozen(m, real)
		sawFrozen = sawFrozen or frozen
		if frozen then
			holdAt = FreezeMirror.now(m, real)
		end
		local shown = rule(frozen, sawFrozen, ended, clock, holdAt)
		if not shown and (sawFrozen or ended) then
			release(clock, real, natural)
		end
		return shown
	end
	local done: { [string]: boolean } = {}
	local eventReal: number? = nil
	local lastDrawn: Vector3? = nil
	local lastClock: number? = nil
	local i = math.floor((P - 0.2) * fps)
	while true do
		local real = i / fps + 0.00011
		i += 1
		if real > untilReal + delay + 0.6 then
			break
		end
		local clock = real + OS_OFFSET
		local lastPos = lastDrawn or pathAt(real - delay)
		local function due(key: string, at: number): boolean
			if not done[key] and real >= at then
				done[key] = true
				return true
			end
			return false
		end
		if due("attr", R + ONE_WAY + arr.attr) then
			FreezeMirror.apply(m, 0, R, untilReal, real, clock)
			ended = false
			if not hold then -- onFreezeChanged(true) -> startHold
				hold, sawFrozen, ended, holdAt = FreezePredict.hold(lastPos), false, false, nil
			end
		end
		if due("path", R + ONE_WAY + arr.path) then
			track, before = shifted, nil
		end
		if due("event", R + ONE_WAY + arr.event) then
			local h = hold or FreezePredict.hold(lastPos)
			if not hold then
				sawFrozen, ended, holdAt = false, false, nil
			end
			hold = FreezePredict.retarget(h, contact, real, RECONCILE)
			eventReal = real
		end
		if due("endAttr", untilReal + ONE_WAY + arr.endAttr) then
			FreezeMirror.apply(m, untilReal - R, 0, 0, real, clock)
			update(FreezeMirror.now(m, real) - delay, real, dt * (1 + Config.Ball.RemoteDrawCatchUp)) -- onFreezeChanged(false)
		end
		if due("endEvent", untilReal + ONE_WAY + arr.endEvent) then
			ended = true
			update(FreezeMirror.now(m, real) - delay, real, dt * (1 + Config.Ball.RemoteDrawCatchUp))
		end
		if due("drop", untilReal + ONE_WAY + arr.drop) then
			-- no requestTime: switch at once; a path starting after the drawn clock waits behind the drawn one
			if FreezeMirror.now(m, real) - delay < drop.t0 then
				before = track
			else
				before = nil
				lateSwitch = true -- R-072's switch-at-once for a path with no requestTime (pre-existing; measured below)
			end
			track = drop
		end
		-- render
		local game = FreezeMirror.now(m, real)
		local drawClock = game - delay
		local shown = update(drawClock, real, dt * (1 + Config.Ball.RemoteDrawCatchUp))
		local pos = pathAt(drawClock)
		local bo = blendOffset
		if bo then
			local elapsed = real - blendStart
			if elapsed >= RECONCILE then
				blendOffset = nil
			else
				pos += Reconcile.offsetAt(bo, elapsed, RECONCILE)
			end
		end
		local h = hold
		local held = if h and shown then FreezePredict.holdSample(h, real, RECONCILE) else nil
		heldLast = held
		if held then
			pos = held
		end
		local frozen = FreezeMirror.isFrozen(m, real)
		if frozen and eventReal and real >= eventReal + RECONCILE then
			r.frozenMove = math.max(r.frozenMove, (pos - contact).Magnitude)
		end
		if lateSwitch and r.lateDrop == nil then
			r.lateDrop = (pos - (lastDrawn :: Vector3)).Magnitude
		end
		if sawFrozen and not frozen and real >= untilReal and not lateSwitch then
			if held then
				r.postHoldFrames += 1
			end
			local b = before
			local v = if b and drawClock < track.t0
				then Trajectory.velocityAt(b, drawClock)
				else Trajectory.velocityAt(track, drawClock)
			if lastDrawn and v.Magnitude > 1e-6 then
				r.maxBack = math.max(r.maxBack, -(pos - lastDrawn):Dot(v.Unit))
			end
			if lastDrawn and lastClock then
				-- the fastest the path moves over this frame's drawn-clock step (>= the real step while catching up)
				local allowed = speed * math.max(dt, drawClock - lastClock) + 1e-6
				local ex = (pos - lastDrawn).Magnitude - allowed
				r.maxExcessStep = math.max(r.maxExcessStep, ex)
			end
		end
		lastDrawn, lastClock = pos, drawClock
	end
	expect.truthy(
		done.attr and done.path and done.event and done.endAttr and done.endEvent and done.drop,
		"all arrived"
	)
	return r
end

local ORDERS: { { name: string, arr: Arrivals } } = {
	{
		name = "attr, path, event",
		arr = { attr = 0, path = 0.01, event = 0.02, endAttr = 0, endEvent = 0.01, drop = 0.02 },
	},
	{
		name = "path, event, attr",
		arr = { attr = 0.02, path = 0, event = 0.01, endAttr = 0.02, endEvent = 0, drop = 0.01 },
	},
	{
		name = "event, attr, path",
		arr = { attr = 0.01, path = 0.02, event = 0, endAttr = 0.01, endEvent = 0.02, drop = 0 },
	},
}

local DELAYS = { 0, 0.05, 0.1, 0.2 }
local FPS = { 30, 60, 144 }

return function(test)
	test("FreezePredict.holdShown table", function()
		local function row(
			frozen: boolean,
			saw: boolean,
			ended: boolean,
			c: number,
			at: number?,
			want: boolean,
			why: string
		)
			expect.equal(FreezePredict.holdShown(frozen, saw, ended, c, at), want, why)
		end
		row(true, true, false, 5, 10, true, "frozen -> held")
		row(true, true, true, 50, 10, true, "frozen, even after Net.Freeze inactive")
		row(false, false, false, 5, nil, true, "Net.Freeze before the clock shows it -> held")
		row(false, false, true, 5, nil, false, "Net.Freeze ended before the clock showed it")
		row(false, true, false, 9.99, 10, true, "after the unfreeze, drawn clock before the instant -> held")
		row(false, true, false, 10, 10, false, "drawn clock at the instant -> path")
		row(false, true, true, 10.01, 10, false, "past the instant -> path")
		row(false, true, true, 9.9, 10, true, "Net.Freeze inactive doesn't cut the post-freeze hold short")
		row(false, true, false, 5, nil, false, "no instant recorded -> path")
	end)

	test("FreezePredict.releaseRef table", function()
		expect.equal(
			FreezePredict.releaseRef(10.01, 10, 0.025),
			10,
			"one frame past the instant -> the instant (no blend)"
		)
		expect.equal(FreezePredict.releaseRef(10.5, 10, 0.025), 10.475, "a jump -> all but one frame of it")
		expect.equal(FreezePredict.releaseRef(9.9, 10, 0.025), 9.9, "before the instant -> the clock")
		expect.equal(FreezePredict.releaseRef(10.5, nil, 0.025), 10.5, "no instant -> the clock")
		expect.equal(FreezePredict.releaseRef(10.5, 10, 0 / 0), 10.5, "NaN step -> the clock")
		expect.equal(FreezePredict.releaseRef(10.5, 10, math.huge), 10.5, "inf step -> the clock")
		expect.equal(FreezePredict.releaseRef(10.5, 10, 0), 10.5, "no step -> the clock")
	end)

	test(
		"remote drawDelay: the ball leaves the contact point once, no glide back (30/60/144, lag 0.1)",
		function()
			for _, fps in FPS do
				for _, delay in DELAYS do
					for _, o in ORDERS do
						local r = run(fps, delay, o.arr, FreezePredict.holdShown)
						local tag = `{fps} fps, drawDelay {delay}, {o.name}`
						expect.truthy(r.maxBack <= 1e-3, `{tag}: moved back {r.maxBack} studs in a frame`)
						expect.truthy(r.releaseOffset <= EPS, `{tag}: release blends {r.releaseOffset} studs`)
						expect.truthy(
							r.maxExcessStep <= 1e-3,
							`{tag}: step {r.maxExcessStep} studs over the path's`
						)
						expect.truthy(
							r.frozenMove <= 1e-6,
							`{tag}: frozen ball off the contact by {r.frozenMove}`
						)
						-- held for about drawDelay after the unfreeze; never with drawDelay 0 (the hitter's case unchanged)
						local expected = delay * fps
						expect.truthy(
							math.abs(r.postHoldFrames - expected) <= 1.01,
							`{tag}: post-freeze hold {r.postHoldFrames} frames, want ~{expected}`
						)
					end
				end
			end
		end
	)

	test(
		"mutation: the hold ends with the freeze -> a release blend, and the ball glides back at drawDelay >= 0.1",
		function()
			for _, fps in FPS do
				for _, delay in { 0.05, 0.1, 0.2 } do
					local r = run(fps, delay, ORDERS[1].arr, oldRule)
					local tag = `{fps} fps, drawDelay {delay}`
					-- measured: release 0.31 .. 4.12 studs; a backward step 0.04 .. 0.09 (0.1), 0.26 .. 0.90 (0.2)
					expect.truthy(r.releaseOffset > 0.25, `{tag}: release blend only {r.releaseOffset}`)
					local back = if delay >= 0.2 then 0.2 elseif delay >= 0.1 then 0.03 else -1
					expect.truthy(r.maxBack > back, `{tag}: moved back only {r.maxBack}`)
				end
				local same = run(fps, 0, ORDERS[1].arr, oldRule)
				expect.truthy(
					same.maxBack <= 1e-3 and same.releaseOffset <= EPS,
					`{fps} fps, drawDelay 0: unchanged`
				)
			end
		end
	)

	test(
		"source: BallRenderer decides the hold with holdShown on the drawn clock, before the blend",
		function()
			local br = fs.readFile("src/client/Controllers/BallRenderer.luau")
			for _, line in
				{
					"holdShown = FreezePredict.holdShown(frozen, holdSawFrozen, holdEnded, clock, holdAt)",
					"holdAt = GameClock.now()",
					"updateHold(now, stepDt * (1 + Config.Ball.RemoteDrawCatchUp))",
					"updateHold(drawClock(GameClock.now()), sinceRender())",
					"if not h or not holdShown then",
				}
			do
				expect.truthy(string.find(br, line, 1, true) ~= nil, `BallRenderer: {line}`)
			end
			local u = string.find(br, "updateHold(now, stepDt", 1, true) :: number
			local b = string.find(br, "local b = blend", u, true)
			expect.truthy(b ~= nil and b > u, "updateHold runs before the blend is applied")
		end
	)
end
