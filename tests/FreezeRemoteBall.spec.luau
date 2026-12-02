--!strict
-- R-038 (A-110 §3, remote drawDelay): a client that draws the ball `drawDelay` behind real time (R-072 follow-up: the
-- last touch was another actor's) sees a Stillpoint freeze one way late. The hold draws the ball at the contact point
-- while frozen. On the unfreeze its drawn clock is drawDelay before the frozen instant, so drawing the shifted path
-- there puts the ball drawDelay x speed back from the contact point: it glides back and flies through the contact a
-- second time. FreezePredict.holdShown keeps the hold until the drawn clock reaches the instant.
-- The end-to-end rows model that client frame by frame (30 / 60 / 144 fps, lag 0.1, drawDelay 0 / 0.05 / 0.1 / 0.2) with
-- the server's channels: NetFreezeClock, the shifted BallTrajectory and Net.Freeze in every order, then the end
-- attribute, Net.Freeze inactive and the timeout's drop (BallSim.dropAt at the instant, no requestTime).
-- R-038 slice 5 (A-112): the hold also waits for the freeze's end path (a pick or the drop; at most
-- Ball.PredictionTimeout after the unfreeze), and the freeze's own drop (payload.freezeDrop) gets the R-072 catch-up,
-- so it is drawn from contactPos. Rows for timeout and "left", a pick, no end path, a malformed flag, and the mutations
-- (no wait / no catch-up / neither: the slice 4 client's 0.5-1.1 stud snap).

local fs = require("@lune/fs")

local BallSim = require("../src/shared/BallSim")
local BallTimebase = require("../src/shared/BallTimebase")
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

-- R-038 slice 5 (A-112): how the freeze ends and which client rules run.
--   endPath  "drop" = the timeout / "left" drop (BallSim.dropAt at the instant); "pick" = a Stillpoint pick (a spike from
--            contactPos at the instant, no requestTime, no flag); "none" = no end path ever comes
--   flag     the drop payload's freezeDrop field (true; "x" = malformed -> a plain drop)
--   wait     the hold waits for the end path (FreezePredict.awaitsEnd); false = the mutation
--   catchUp  a freeze drop gets the R-072 catch-up (FreezePredict.catchesUp); false = the mutation
--   left     the hitter left 0.3 s into the freeze ("left": the server ends it early); else the timeout at untilReal
type Opts = { endPath: string, flag: any, wait: boolean, catchUp: boolean, left: boolean? }
local NEW: Opts = { endPath = "drop", flag = true, wait = true, catchUp = true }

type Run = {
	maxBack: number, -- after the unfreeze: the most the drawn ball moved backward along its drawn path in a frame (studs)
	releaseOffset: number, -- the offset the hold's release blends (0 = released on the path)
	maxExcessStep: number, -- after the unfreeze: max drawn step minus the fastest path step over that frame
	postHoldFrames: number, -- frames the hold drew the ball after the clock unfroze
	frozenMove: number, -- frozen frames after the retarget blend: max distance from the contact point
	lateDrop: number?, -- the end path switched in at once with the drawn clock past its t0, not held: the jump, else nil
	endStart: number?, -- the end path's position at the drawn clock right after it arrived, distance from contactPos
	endLateness: number?, -- the drawn clock minus the end path's t0 at its arrival (s)
	releaseStep: number?, -- the first frame after the hold let go: distance from the last held point (studs)
	releaseNatural: number, -- the path's own motion over that frame's drawn-clock step (studs)
	contactSpeed: number, -- the ball's speed at the contact (studs/s)
	unfrozeAt: number?, -- real time of the first unfrozen frame after the freeze was seen
	endArrived: number?, -- real time the end path arrived
	preEndAway: number, -- after the server's unfreeze, before the end path arrived: max drawn distance from contactPos
}

local function pickFrom(contact: Vector3, t0: number): Trajectory.Trajectory
	local g, k = BallSim.feelFor("Spike")
	return Trajectory.new(contact, Vector3.new(38, -14, 3), t0, nil, g, k)
end

local function run(fps: number, delay0: number, arr: Arrivals, rule: Rule, opts: Opts?): Run
	local o = opts or NEW
	local dt = 1 / fps
	local P = 1000.0037 -- the hitter's press (game = real: no freeze before)
	local traj = setBall(P - 0.12) -- rising fast at the press (~15 studs/s): a glide back shows
	local R = P + ONE_WAY
	local d, untilReal = TechniqueMath.freezeShift(P, R, R, FREEZE, MAX_REWIND)
	local shifted = TechniqueMath.shiftTrajectory(traj, d)
	local contact = Trajectory.positionAt(traj, P)
	local endReal = if o.left then R + 0.3 else untilReal -- the server's unfreeze
	local endPath = if o.endPath == "pick" then pickFrom(contact, R) else BallSim.dropAt(shifted, R)
	local speed = 0
	for k = 0, 160 do
		local tau = R - 0.3 + k * 0.01
		speed = math.max(
			speed,
			Trajectory.velocityAt(shifted, tau).Magnitude,
			Trajectory.velocityAt(endPath, math.max(tau, R)).Magnitude
		)
	end
	local m = FreezeMirror.new()
	-- BallRenderer's state
	local delay = delay0
	local track, before = traj, nil :: Trajectory.Trajectory?
	local hold: FreezePredict.Hold? = nil
	local sawFrozen, ended, holdAt = false, false, nil :: number?
	local endSeen, unfrozeAt = false, nil :: number?
	local heldLast: Vector3? = nil
	local blendOffset: Vector3?, blendStart = nil, 0
	local r: Run = {
		maxBack = 0,
		releaseOffset = 0,
		maxExcessStep = 0,
		postHoldFrames = 0,
		frozenMove = 0,
		lateDrop = nil,
		endStart = nil,
		endLateness = nil,
		releaseStep = nil,
		releaseNatural = 0,
		contactSpeed = Trajectory.velocityAt(traj, P).Magnitude,
		unfrozeAt = nil,
		endArrived = nil,
		preEndAway = 0,
	}
	local lateSwitch = false
	local justReleased: Vector3? = nil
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
			justReleased = from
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
		local since = 0
		if sawFrozen and not frozen then
			unfrozeAt = unfrozeAt or real
			r.unfrozeAt = r.unfrozeAt or unfrozeAt
			since = real - (unfrozeAt :: number)
		end
		local shown = rule(frozen, sawFrozen, ended, clock, holdAt)
			or (
				o.wait
				and FreezePredict.awaitsEnd(frozen, sawFrozen, endSeen, since, Config.Ball.PredictionTimeout)
			)
		if not shown and (sawFrozen or ended) then
			release(clock, real, natural)
		end
		return shown
	end
	local done: { [string]: boolean } = {}
	local eventReal: number? = nil
	local lastDrawn: Vector3? = nil
	local lastClock: number? = nil
	local stopAt = endReal + delay0 + 0.6
	if o.endPath == "none" then
		stopAt = endReal + ONE_WAY + Config.Ball.PredictionTimeout + 0.4
	end
	local i = math.floor((P - 0.2) * fps)
	while true do
		local real = i / fps + 0.00011
		i += 1
		if real > stopAt then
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
		local natural = dt * (1 + Config.Ball.RemoteDrawCatchUp)
		if due("attr", R + ONE_WAY + arr.attr) then
			FreezeMirror.apply(m, 0, R, untilReal, real, clock)
			ended = false
			if not hold then -- onFreezeChanged(true) -> startHold
				hold, sawFrozen, ended, holdAt = FreezePredict.hold(lastPos), false, false, nil
				endSeen, unfrozeAt = false, nil
			end
		end
		if due("path", R + ONE_WAY + arr.path) then
			track, before = shifted, nil
			if hold and FreezePredict.isEndPath(shifted.t0, holdAt) then
				endSeen = true
			end
		end
		if due("event", R + ONE_WAY + arr.event) then
			local h = hold or FreezePredict.hold(lastPos)
			if not hold then
				sawFrozen, ended, holdAt = false, false, nil
				endSeen, unfrozeAt = false, nil
			end
			hold = FreezePredict.retarget(h, contact, real, RECONCILE)
			eventReal = real
		end
		if due("endAttr", endReal + ONE_WAY + arr.endAttr) then
			FreezeMirror.apply(m, endReal - R, 0, 0, real, clock)
			update(FreezeMirror.now(m, real) - delay, real, natural) -- onFreezeChanged(false)
		end
		if due("endEvent", endReal + ONE_WAY + arr.endEvent) then
			ended = true
			update(FreezeMirror.now(m, real) - delay, real, natural)
		end
		if o.endPath ~= "none" and due("drop", endReal + ONE_WAY + arr.drop) then
			r.endArrived = real
			-- onTrajectory: the end path of this freeze. The freeze drop gets the catch-up; anything else with no
			-- requestTime switches at once (a path starting after the drawn clock waits behind the drawn one).
			if hold and FreezePredict.isEndPath(endPath.t0, holdAt) then
				endSeen = true
			end
			local game = FreezeMirror.now(m, real)
			local flag = if o.endPath == "drop" then o.flag else nil
			r.endLateness = game - delay - endPath.t0
			if o.catchUp and FreezePredict.catchesUp(flag, game - delay, endPath.t0) then
				local lateness = game - endPath.t0
				delay = BallTimebase.adopt(lateness, math.huge, Config.Ball.RemoteDrawDelayMax) -- no local root
				before, track = nil, endPath
				local offset = Reconcile.offsetFrom(lastPos, pathAt(game - delay))
				blendOffset = if offset.Magnitude > EPS then offset else nil
				blendStart = real
			elseif game - delay < endPath.t0 then
				before, track = track, endPath
			else
				before, track = nil, endPath
				if not heldLast then
					lateSwitch = true -- the R-072 switch at once with the ball not held: the pre-fix snap
				end
			end
			-- its first drawn point (a drop waiting behind the drawn path starts when the drawn clock reaches its t0)
			r.endStart = (Trajectory.positionAt(endPath, math.max(game - delay, endPath.t0)) - contact).Magnitude
		end
		-- render
		local game = FreezeMirror.now(m, real)
		local drawClock = game - delay
		local shown = update(drawClock, real, natural)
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
		local jr = justReleased
		if jr and not held and r.releaseStep == nil then
			r.releaseStep = (pos - jr).Magnitude
			r.releaseNatural = speed * math.max(natural, drawClock - (lastClock or drawClock)) + 1e-6
		end
		local frozen = FreezeMirror.isFrozen(m, real)
		if real >= endReal and not done.drop and eventReal and real >= eventReal + RECONCILE then
			r.preEndAway = math.max(r.preEndAway, (pos - contact).Magnitude)
		end
		if frozen and eventReal and real >= eventReal + RECONCILE then
			r.frozenMove = math.max(r.frozenMove, (pos - contact).Magnitude)
		end
		if lateSwitch and r.lateDrop == nil then
			r.lateDrop = (pos - (lastDrawn :: Vector3)).Magnitude
		end
		if sawFrozen and not frozen and real >= endReal and not lateSwitch then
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
		done.attr
			and done.path
			and done.event
			and done.endAttr
			and done.endEvent
			and (done.drop or o.endPath == "none"),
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
	{
		-- A-112: the drop one (30 fps) frame before the end attribute
		name = "drop, end attr, end event",
		arr = { attr = 0, path = 0.01, event = 0.02, endAttr = 0.034, endEvent = 0.04, drop = 0 },
	},
}

-- Before slice 5 (the slice 4 client): no wait for the end path, the drop switched in at once.
local SLICE4: Opts = { endPath = "drop", flag = true, wait = false, catchUp = false }

local DELAYS = { 0, 0.05, 0.1, 0.2 }
local FPS = { 30, 60, 144 }

return function(test)
	test = require("./BallTime1")(test, {
		"mutation: the hold ends with the freeze -> a release blend, and the ball glides back at drawDelay >= 0.1",
	})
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
		"remote drawDelay: the ball leaves the contact point once, no glide back, the drop starts at contactPos (30/60/144, lag 0.1, timeout + left)",
		function()
			for _, fps in FPS do
				for _, delay in DELAYS do
					for _, o in ORDERS do
						for _, left in { false, true } do
							local r = run(fps, delay, o.arr, FreezePredict.holdShown, {
								endPath = "drop",
								flag = true,
								wait = true,
								catchUp = true,
								left = left,
							})
							local tag =
								`{fps} fps, drawDelay {delay}, {o.name}, {if left then "left" else "timeout"}`
							expect.truthy(r.maxBack <= 1e-3, `{tag}: moved back {r.maxBack} studs in a frame`)
							if left and (r.endArrived :: number) < (r.unfrozeAt :: number) then
								-- "left" with the drop before the end attribute: the clock jumps forward by the end attribute's
								-- lateness when it lands (the client couldn't know the early end), so the release blends that
								-- jump (releaseRef, as slice 4's late pick end); its first frame moves no more than the path's
								expect.truthy(
									(r.releaseStep :: number) <= r.releaseNatural,
									`{tag}: release step {r.releaseStep} > the path's {r.releaseNatural}`
								)
							else
								expect.truthy(
									r.releaseOffset <= EPS,
									`{tag}: release blends {r.releaseOffset} studs`
								)
							end
							expect.truthy(
								r.maxExcessStep <= 1e-3,
								`{tag}: step {r.maxExcessStep} studs over the path's`
							)
							expect.truthy(
								r.frozenMove <= 1e-6,
								`{tag}: frozen ball off the contact by {r.frozenMove}`
							)
							-- A-112 §2: the drop's first drawn point is contactPos (lateness <= the cap here: one way + order)
							expect.truthy(
								r.endStart ~= nil and (r.endStart :: number) <= 1e-3,
								`{tag}: drop starts {r.endStart} studs from contactPos`
							)
							expect.truthy(r.lateDrop == nil, `{tag}: the drop switched in at once`)
							-- A-112 §1: held at contactPos until the drop arrives (the live path never drawn past it)
							expect.truthy(
								r.preEndAway <= 1e-3,
								`{tag}: ran {r.preEndAway} studs ahead before the drop`
							)
							-- held after the unfreeze until the drawn clock reaches the instant (slice 4: ~drawDelay) or the drop
							-- arrives (A-112 §1), whichever is later; the hitter's own client (drawDelay 0) waits for the drop
							-- ("left": the clock jumps forward by the end attribute's lateness at the unfreeze, so the drawn
							-- clock is that much nearer the instant)
							local jump = if left then ONE_WAY + o.arr.endAttr else 0
							local wait =
								math.max(delay - jump, (r.endArrived :: number) - (r.unfrozeAt :: number), 0)
							local expected = wait * fps
							expect.truthy(
								math.abs(r.postHoldFrames - expected) <= 1.01,
								`{tag}: post-freeze hold {r.postHoldFrames} frames, want ~{expected}`
							)
						end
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
					local r = run(fps, delay, ORDERS[1].arr, oldRule, SLICE4)
					local tag = `{fps} fps, drawDelay {delay}`
					-- measured: release 0.31 .. 4.12 studs; a backward step 0.04 .. 0.09 (0.1), 0.26 .. 0.90 (0.2)
					expect.truthy(r.releaseOffset > 0.25, `{tag}: release blend only {r.releaseOffset}`)
					local back = if delay >= 0.2 then 0.2 elseif delay >= 0.1 then 0.03 else -1
					expect.truthy(r.maxBack > back, `{tag}: moved back only {r.maxBack}`)
				end
				local same = run(fps, 0, ORDERS[1].arr, oldRule, SLICE4)
				expect.truthy(
					same.maxBack <= 1e-3 and same.releaseOffset <= EPS,
					`{fps} fps, drawDelay 0: unchanged`
				)
			end
		end
	)

	test("FreezePredict.awaitsEnd / isEndPath / isFreezeDrop / catchesUp tables (A-112)", function()
		local T = 1
		expect.equal(
			FreezePredict.awaitsEnd(true, true, false, 0, T),
			false,
			"frozen: the freeze rule holds it"
		)
		expect.equal(FreezePredict.awaitsEnd(false, false, false, 0, T), false, "freeze never shown: no wait")
		expect.equal(FreezePredict.awaitsEnd(false, true, false, 0, T), true, "unfrozen, no end path -> wait")
		expect.equal(FreezePredict.awaitsEnd(false, true, false, 0.999, T), true, "just inside the timeout")
		expect.equal(
			FreezePredict.awaitsEnd(false, true, false, 1, T),
			false,
			"PredictionTimeout -> released"
		)
		expect.equal(FreezePredict.awaitsEnd(false, true, true, 0, T), false, "end path seen -> no wait")
		expect.equal(FreezePredict.awaitsEnd(false, true, false, 0 / 0, T), false, "NaN since -> released")
		expect.equal(FreezePredict.isEndPath(10, 10), true, "starts at the instant")
		expect.equal(FreezePredict.isEndPath(10 - 0.0009, 10), true, "within EndEpsilon")
		expect.equal(FreezePredict.isEndPath(10.5, 10), true, "later")
		expect.equal(FreezePredict.isEndPath(9.99, 10), false, "the shifted live path starts before")
		expect.equal(FreezePredict.isEndPath(10, nil), false, "no instant")
		expect.equal(FreezePredict.isFreezeDrop(true), true, "true")
		for _, v in { "x", 1, false, {}, "true" } do
			expect.equal(FreezePredict.isFreezeDrop(v), false, `malformed {v} -> a plain drop`)
		end
		expect.equal(FreezePredict.isFreezeDrop(nil), false, "nil -> a plain drop")
		expect.equal(FreezePredict.catchesUp(true, 10.05, 10), true, "drawn clock past t0 -> catch-up")
		expect.equal(FreezePredict.catchesUp(true, 10, 10), true, "at t0 -> catch-up (delay = its lateness)")
		expect.equal(
			FreezePredict.catchesUp(true, 9.9, 10),
			false,
			"before t0 -> waits behind the drawn path"
		)
		expect.equal(FreezePredict.catchesUp("x", 10.05, 10), false, "malformed flag -> switch at once")
		expect.equal(
			FreezePredict.catchesUp(nil, 10.05, 10),
			false,
			"a plain drop (fault, net) -> switch at once"
		)
	end)

	test(
		"A-112: a pick ends the wait; it switches in under the hold and is blended from contactPos",
		function()
			for _, fps in FPS do
				for _, delay in DELAYS do
					for _, o in ORDERS do
						local tag = `{fps} fps, drawDelay {delay}, {o.name}, pick`
						local r = run(fps, delay, o.arr, FreezePredict.holdShown, {
							endPath = "pick",
							flag = nil,
							wait = true,
							catchUp = true,
						})
						expect.truthy(r.lateDrop == nil, `{tag}: the pick switched in with the ball not held`)
						expect.truthy(r.maxBack <= 1e-3, `{tag}: moved back {r.maxBack} studs in a frame`)
						expect.truthy(
							r.releaseStep ~= nil and (r.releaseStep :: number) <= r.releaseNatural,
							`{tag}: release step {r.releaseStep} > the path's {r.releaseNatural}`
						)
						local wait = math.max(delay, (r.endArrived :: number) - (r.unfrozeAt :: number), 0)
						expect.truthy(
							math.abs(r.postHoldFrames - wait * fps) <= 1.01,
							`{tag}: post-freeze hold {r.postHoldFrames} frames, want ~{wait * fps}`
						)
					end
				end
			end
		end
	)

	test(
		"A-112: no end path -> the hold ends at PredictionTimeout, the live path blended in (no snap)",
		function()
			for _, fps in FPS do
				for _, delay in DELAYS do
					local tag = `{fps} fps, drawDelay {delay}, no end path`
					local r = run(fps, delay, ORDERS[1].arr, FreezePredict.holdShown, {
						endPath = "none",
						flag = nil,
						wait = true,
						catchUp = true,
					})
					local want = Config.Ball.PredictionTimeout * fps
					expect.truthy(
						math.abs(r.postHoldFrames - want) <= 1.01,
						`{tag}: held {r.postHoldFrames} frames, want ~{want}`
					)
					expect.truthy(
						r.releaseOffset > 1,
						`{tag}: released with only {r.releaseOffset} studs to blend`
					)
					expect.truthy(
						r.releaseStep ~= nil and (r.releaseStep :: number) <= r.releaseNatural,
						`{tag}: release step {r.releaseStep} > the path's {r.releaseNatural} (a snap)`
					)
				end
			end
		end
	)

	test("A-112: a malformed freezeDrop behaves as a plain drop (no catch-up)", function()
		for _, fps in FPS do
			local x = run(fps, 0, ORDERS[1].arr, FreezePredict.holdShown, {
				endPath = "drop",
				flag = "x",
				wait = true,
				catchUp = true,
			})
			local plain = run(fps, 0, ORDERS[1].arr, FreezePredict.holdShown, {
				endPath = "drop",
				flag = nil,
				wait = true,
				catchUp = true,
			})
			expect.equal(x.endStart, plain.endStart, `{fps} fps: "x" = no flag`)
			expect.equal(x.releaseOffset, plain.releaseOffset, `{fps} fps: "x" = no flag (release)`)
			expect.truthy(
				(x.endStart :: number) > 1e-3,
				`{fps} fps: a plain drop is drawn {x.endStart} studs into its life`
			)
		end
	end)

	test(
		"mutations (A-112): neither part -> the 0.5-1.1 stud snap; one part alone -> a pull back or an offset",
		function()
			for _, fps in FPS do
				for _, o in ORDERS do
					local tag = `{fps} fps, drawDelay 0, {o.name}`
					-- the slice 4 client: the live path runs forward from the contact one way, then the drop switches in
					local old = run(fps, 0, o.arr, FreezePredict.holdShown, SLICE4)
					local snap = old.lateDrop or 0
					expect.truthy(
						snap >= 0.4 and snap <= 1.3,
						`{tag}: slice 4 snap {snap} studs (measured 0.5-1.1)`
					)
					-- the catch-up without the wait: the drawn ball has run ahead, the catch-up pulls it back to the drop
					local noWait = run(fps, 0, o.arr, FreezePredict.holdShown, {
						endPath = "drop",
						flag = true,
						wait = false,
						catchUp = true,
					})
					expect.truthy(
						noWait.preEndAway > 0.3 and (noWait.endStart :: number) <= 1e-3,
						`{tag}: no wait: ran {noWait.preEndAway} studs ahead before the drop`
					)
					-- the wait without the catch-up: the drop is drawn its lateness into its life (the release blends the rest)
					local noCatch = run(fps, 0, o.arr, FreezePredict.holdShown, {
						endPath = "drop",
						flag = true,
						wait = true,
						catchUp = false,
					})
					expect.truthy(
						(noCatch.endStart :: number) > 0.03,
						`{tag}: no catch-up: the drop is drawn from {noCatch.endStart} studs below contactPos`
					)
				end
			end
		end
	)

	test("source: the freeze drop flag, server to client (A-112)", function()
		local ts = fs.readFile("src/server/Services/TechniqueService.luau")
		local bs = fs.readFile("src/server/Services/BallService.luau")
		local br = fs.readFile("src/client/Controllers/BallRenderer.luau")
		local _, drops = string.gsub(ts, "BallSim%.dropAt%(state%.traj, state%.gameT%)", "")
		expect.equal(drops, 1, "TechniqueService has one freeze drop")
		local at = string.find(ts, "BallSim.dropAt(state.traj, state.gameT)", 1, true) :: number
		local close = string.find(ts, "\t\t\t)", at, true) :: number
		local call = string.sub(ts, at, close)
		expect.truthy(
			string.find(call, "\t\t\t\ttrue\n", 1, true) ~= nil,
			"the freeze drop passes freezeDrop = true"
		)
		for _, line in
			{
				"freezeDrop = state.freezeDrop,",
				"if freezeDrop then true else nil",
			}
		do
			expect.truthy(string.find(bs, line, 1, true) ~= nil, `BallService: {line}`)
		end
		for _, line in
			{
				"or FreezePredict.awaitsEnd(frozen, holdSawFrozen, holdEndSeen, since, Config.Ball.PredictionTimeout)",
				"if freezeHold and FreezePredict.isEndPath(payload.t0, holdAt) then",
				"if freezeHold and FreezePredict.isEndPath(traj.t0, holdAt) then",
				"local freezeDrop = FreezePredict.catchesUp(payload.freezeDrop, drawClock(GameClock.now()), payload.t0)",
				"(payload.requestTime ~= nil or freezeDrop)",
				"holdEndSeen, holdUnfrozeAt = false, nil",
			}
		do
			expect.truthy(string.find(br, line, 1, true) ~= nil, `BallRenderer: {line}`)
		end
	end)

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
	-- R-038 Pass (Studio, lag 0.1): a refused press. The hitter predicted the freeze (gray, hold at the press point), the
	-- server answered "spectator" one round trip later, FreezeController cancelled (Changed(false)). No end path comes for
	-- a freeze the server never started, so the hold must let go on the first unfrozen frame, not wait PredictionTimeout.
	test("FreezePredict.cancelledSince table (R-038 Pass)", function()
		expect.equal(FreezePredict.cancelledSince(0, 0), false, "no cancel since the hold started")
		expect.equal(FreezePredict.cancelledSince(0, 1), true, "one cancel since")
		expect.equal(FreezePredict.cancelledSince(3, 3), false, "earlier cancels only")
		expect.equal(FreezePredict.cancelledSince(3, 5), true, "two since")
		expect.equal(FreezePredict.cancelledSince(nil, 1), false, "nil at the hold -> false")
		expect.equal(FreezePredict.cancelledSince(0, "1"), false, "non-number -> false")
		expect.equal(FreezePredict.cancelledSince(0, 0 / 0), false, "NaN -> false")
	end)

	-- Frame model of BallRenderer.updateHold for the hitter's own refused press (drawDelay 0): hold at game time 10 (the
	-- press), predicted frozen for `rtt` real seconds, then the cancel; the game clock runs on from the press.
	-- Returns the frames the hold still drew the ball after the cancel.
	local function cancelledHoldFrames(
		fps: number,
		rtt: number,
		useCancel: boolean,
		cancelled: boolean
	): number
		local dt = 1 / fps
		local press = 10
		local holdAt = press
		local cancelsAtHold, cancelsNow = 4, 4
		local endSeen = false
		local frames = 0
		local unfrozeAt: number? = nil
		local real = 0
		while real < 2 do
			real += dt
			local frozen = real < rtt
			if not frozen and cancelled then
				cancelsNow = cancelsAtHold + 1
			end
			if useCancel then
				endSeen = endSeen or FreezePredict.cancelledSince(cancelsAtHold, cancelsNow)
			end
			local since = 0
			if not frozen then
				unfrozeAt = unfrozeAt or real
				since = real - (unfrozeAt :: number)
			end
			local clock = if frozen then holdAt else press + real -- the cancel resumes game time at the real press age
			local shown = FreezePredict.holdShown(frozen, true, false, clock, holdAt)
				or FreezePredict.awaitsEnd(frozen, true, endSeen, since, Config.Ball.PredictionTimeout)
			if not frozen then
				if not shown then
					break
				end
				frames += 1
			end
		end
		return frames
	end

	test(
		"a cancelled prediction releases the hold on the first unfrozen frame at 30 / 60 / 144 fps (R-038 Pass)",
		function()
			for _, fps in { 30, 60, 144 } do
				for _, rtt in { 0.1, 0.2, 0.25 } do
					expect.equal(
						cancelledHoldFrames(fps, rtt, true, true),
						0,
						`{fps} fps rtt {rtt}: released at once`
					)
					-- mutation: the hold ignores the cancel (slice 5 as built) -> it stands for ~PredictionTimeout
					local held = cancelledHoldFrames(fps, rtt, false, true)
					expect.truthy(
						held >= math.floor(Config.Ball.PredictionTimeout * fps) - 1,
						`{fps} fps rtt {rtt}: without the cancel check the hold stands {held} frames`
					)
					-- control: an accepted freeze (no cancel) still waits for its end path
					local waits = cancelledHoldFrames(fps, rtt, true, false)
					expect.truthy(
						waits >= math.floor(Config.Ball.PredictionTimeout * fps) - 1,
						`{fps} fps: accepted still waits`
					)
				end
			end
		end
	)

	test(
		"source: GameClock counts cancels before Changed(false); BallRenderer's hold reads it (R-038 Pass)",
		function()
			local gc = fs.readFile("src/shared/GameClock.luau")
			local c = string.find(gc, "cancels += 1", 1, true)
			local f = c and string.find(gc, "GameClock.Changed:Fire(false)", c, true)
			local fn = string.find(gc, "function GameClock.cancelPrediction()", 1, true)
			expect.truthy(fn ~= nil and c ~= nil and c > (fn :: number), "cancelPrediction counts the cancel")
			expect.truthy(f ~= nil and f - (c :: number) < 80, "... right before Changed(false)")
			local br = fs.readFile("src/client/Controllers/BallRenderer.luau")
			for _, line in
				{
					"holdCancels = GameClock.cancelCount()",
					"holdEndSeen = holdEndSeen or FreezePredict.cancelledSince(holdCancels, GameClock.cancelCount())",
				}
			do
				expect.truthy(string.find(br, line, 1, true) ~= nil, `BallRenderer: {line}`)
			end
			local u = string.find(br, "local function updateHold(", 1, true) :: number
			local e = string.find(br, "holdEndSeen = holdEndSeen or FreezePredict.cancelledSince", u, true)
			local a = string.find(br, "or FreezePredict.awaitsEnd(", u, true)
			expect.truthy(e ~= nil and a ~= nil and e < a, "updateHold checks the cancel before awaitsEnd")
		end
	)
end
