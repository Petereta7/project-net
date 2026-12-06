--!strict
-- R-038 slice 2 (A-110 §2 + §3): the Stillpoint hitter's predicted freeze on the client.
--   FreezeMirror  the client game clock: a prediction holds game time at the press; the server's attribute takes it over
--                 (game time moves to the server's instant, localNow doesn't); localNow stands still from the press to
--                 the until and resumes with no step; cancel releases it with no step.
--   FreezePredict the prediction's state table (accepted / rejected / "frozen" lost race / other's Net.Freeze /
--                 timeout / until / reset) and the frozen ball's hold (drawn at the contact point, blended to the
--                 server's contactPos).
-- The end-to-end rows model the hitter's client frame by frame at 30 / 60 / 144 fps with lag 0.1 (one-way 0.05) and the
-- three server channels (NetFreezeClock, the shifted BallTrajectory, Net.Freeze) arriving in every order.

local fs = require("@lune/fs")

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local FreezeMirror = require("../src/shared/FreezeMirror")
local FreezePredict = require("../src/shared/FreezePredict")
local PoseMath = require("../src/shared/PoseMath")
local TechniqueMath = require("../src/shared/TechniqueMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local FREEZE = Config.Techniques.Stillpoint.FreezeTime
local MAX_REWIND = Config.Net.MaxRewind
local TIMEOUT = Config.Ball.PredictionTimeout
local RECONCILE = Config.Ball.ReconcileTime
local OS_OFFSET = -873.25 -- os.clock = real server time + this
local ONE_WAY = 0.05 -- IncomingReplicationLag 0.1 round trip

local function setBall(t0: number): Trajectory.Trajectory
	local g, k = BallSim.feelFor("Set")
	return Trajectory.new(Vector3.new(-6, 9, 2), Vector3.new(4, 22, -1.5), t0, nil, g, k)
end

-- The pre-R-038 client localNow (GameClock before this slice): the stall is capped at the server's untilT - start and
-- the unfreeze adds the server's frozen duration. Used as the mutation.
local function oldRelease(m: FreezeMirror.Mirror, serverDuration: number)
	if m.localAt then
		m.localTotal += serverDuration
		m.localAt = nil
	end
end

type Arrivals = { attr: number, path: number, event: number } -- extra delay of each channel after ONE_WAY

type Run = {
	moveDuringFreeze: number, -- max distance of the drawn ball from the press-frame position, press .. untilT
	maxLocalStep: number, -- max |ΔlocalNow| - frameDt over all frames (0 = never more than the frame's dt)
	frozenLocalMoves: number, -- frames in [press, untilT) where localNow moved
	animatedFrozen: number, -- frames in [press, untilT) where animTick didn't hold
	heldDrops: number, -- frames in [press, untilT) where the mirror wasn't held (gray flicker)
	gameAfterHandoff: number?, -- game time during the freeze after the attribute landed
	gR: number,
	afterJump: number, -- drawn ball step on the first frame after the freeze minus the path's own step
}

-- One accepted Stillpoint. `noHold` draws positionAt(path, now) (mutation); `oldLocal` uses the old localNow release.
local function runAccepted(fps: number, arr: Arrivals, noHold: boolean?, oldLocal: boolean?): Run
	local dt = 1 / fps
	local P = 1000.0037 -- the press (real = game: no freeze before)
	local traj = setBall(P - 0.35)
	local t = P -- clientTime = the drawn ball's time (drawDelay 0 for the hitter)
	local R = P + ONE_WAY
	local d, untilReal = TechniqueMath.freezeShift(t, R, R, FREEZE, MAX_REWIND)
	local shifted = TechniqueMath.shiftTrajectory(traj, d)
	local contact = Trajectory.positionAt(traj, t)
	local attrAt = R + ONE_WAY + arr.attr
	local pathAt = R + ONE_WAY + arr.path
	local eventAt = R + ONE_WAY + arr.event
	local endAttrAt = untilReal + ONE_WAY
	local m = FreezeMirror.new()
	local hold: FreezePredict.Hold? = nil
	local sawFrozen = false
	local path = traj
	local r: Run = {
		moveDuringFreeze = 0,
		maxLocalStep = 0,
		frozenLocalMoves = 0,
		animatedFrozen = 0,
		heldDrops = 0,
		gameAfterHandoff = nil,
		gR = R,
		afterJump = 0,
	}
	local attrDone, pathDone, eventDone, endDone = false, false, false, false
	local lastLocal: number? = nil
	local lastAnim: number? = nil
	local pressPos: Vector3? = nil
	local lastDrawn: Vector3? = nil
	local lastReal: number? = nil
	local pressed = false
	local i0 = math.floor((P - 0.2) * fps)
	local i = i0
	while true do
		local real = i / fps + 0.00011
		i += 1
		if real > untilReal + 0.3 then
			break
		end
		local clock = real + OS_OFFSET
		if not pressed and real >= P then
			pressed = true
			-- the press lands on this frame's input (the clock reads P at the press, real time has moved < 1 frame)
			expect.truthy(FreezeMirror.predict(m, t, P + FREEZE, real, clock), "predict")
			hold = FreezePredict.hold(Trajectory.positionAt(path, t))
		end
		if not attrDone and real >= attrAt then
			attrDone = true
			local changed, held = FreezeMirror.apply(m, 0, R, untilReal, real, clock)
			expect.equal(changed, false, "the server's freeze takes the prediction over without Changed")
			expect.equal(held, true)
		end
		if not pathDone and real >= pathAt then
			pathDone = true
			path = shifted
		end
		if not eventDone and real >= eventAt then
			eventDone = true
			local h = hold
			if h then
				hold = FreezePredict.retarget(h, contact, real, RECONCILE)
			end
		end
		if not endDone and real >= endAttrAt then
			endDone = true
			if oldLocal then
				oldRelease(m, untilReal - R)
				m.total, m.start, m.untilT = untilReal - R, 0, 0
			else
				FreezeMirror.apply(m, untilReal - R, 0, 0, real, clock)
			end
			hold = nil
		end
		local frozen = FreezeMirror.isFrozen(m, real)
		local game = FreezeMirror.now(m, real)
		local localNow = FreezeMirror.localNow(m, clock)
		-- BallRenderer: held while frozen (or before the clock shows the freeze), else the path at game time
		local drawn: Vector3
		local h = hold
		sawFrozen = sawFrozen or (h ~= nil and frozen)
		if h and not noHold and (frozen or not sawFrozen) then
			drawn = FreezePredict.holdSample(h, real, RECONCILE)
		else
			drawn = Trajectory.positionAt(path, game)
		end
		local inFreeze = pressed and real < untilReal
		if inFreeze then
			pressPos = pressPos or drawn
			r.moveDuringFreeze = math.max(r.moveDuringFreeze, (drawn - (pressPos :: Vector3)).Magnitude)
			if not FreezeMirror.held(m) then
				r.heldDrops += 1
			end
			if attrDone then
				r.gameAfterHandoff = game
			end
		end
		if lastLocal then
			local step = math.abs(localNow - lastLocal)
			r.maxLocalStep = math.max(r.maxLocalStep, step - (real - (lastReal :: number)))
			if inFreeze and real > P + dt and step > 1e-12 then
				r.frozenLocalMoves += 1
			end
		end
		local tick = PoseMath.animTick(frozen, localNow, lastAnim, dt)
		if tick ~= nil then
			lastAnim = localNow
			if inFreeze then
				r.animatedFrozen += 1
			end
		end
		if pressed and not inFreeze and lastDrawn and real - dt < untilReal then
			-- first frame after the freeze: the drawn step vs the path's own step over the frame
			local own = (
				Trajectory.positionAt(shifted, game)
				- Trajectory.positionAt(shifted, game - (real - untilReal))
			)
			r.afterJump = (drawn - (lastDrawn :: Vector3)).Magnitude - own.Magnitude
		end
		lastLocal, lastDrawn, lastReal = localNow, drawn, real
	end
	return r
end

local ORDERS: { { name: string, arr: Arrivals } } = {
	{ name = "attr, path, event", arr = { attr = 0, path = 0.01, event = 0.02 } },
	{ name = "attr, event, path", arr = { attr = 0, path = 0.02, event = 0.01 } },
	{ name = "path, attr, event", arr = { attr = 0.01, path = 0, event = 0.02 } },
	{ name = "path, event, attr", arr = { attr = 0.02, path = 0, event = 0.01 } },
	{ name = "event, attr, path", arr = { attr = 0.01, path = 0.02, event = 0 } },
	{ name = "event, path, attr", arr = { attr = 0.02, path = 0.01, event = 0 } },
}

return function(test)
	test("FreezeMirror: predict holds game time at the press; refusals", function()
		local m = FreezeMirror.new()
		expect.equal(FreezeMirror.now(m, 500), 500, "no freeze: game = real")
		expect.truthy(FreezeMirror.predict(m, 499.99, 502, 500, 10), "predict")
		expect.equal(FreezeMirror.now(m, 500.5), 499.99, "game time stands at the press")
		expect.truthy(FreezeMirror.isFrozen(m, 501.99), "frozen until the until")
		expect.equal(FreezeMirror.isFrozen(m, 502), false, "over at the until")
		expect.equal(FreezeMirror.untilReal(m), 502)
		expect.equal(
			FreezeMirror.predict(m, 500.5, 503, 500.5, 10.5),
			false,
			"a second prediction is refused"
		)
		local s = FreezeMirror.new()
		expect.equal(FreezeMirror.predict(s, 500, 500, 500, 10), false, "until not ahead -> refused")
		FreezeMirror.apply(s, 0, 400, 402, 401, 10)
		expect.equal(
			FreezeMirror.predict(s, 403, 405, 403, 12),
			false,
			"attribute still shows a freeze (past untilT) -> refused"
		)
	end)

	test("FreezeMirror: cancel releases localNow with no step and game time runs again", function()
		local m = FreezeMirror.new()
		local clock0 = 50
		local before = FreezeMirror.localNow(m, clock0)
		FreezeMirror.predict(m, 500, 502, 500, clock0)
		expect.equal(FreezeMirror.localNow(m, clock0 + 0.1), before, "stands still from the press")
		expect.truthy(FreezeMirror.cancel(m, clock0 + 0.1), "cancel -> Changed(false)")
		expect.near(FreezeMirror.localNow(m, clock0 + 0.1), before, 1e-12, "no step at the cancel")
		expect.near(FreezeMirror.localNow(m, clock0 + 0.2), before + 0.1, 1e-12, "runs on")
		expect.equal(FreezeMirror.now(m, 500.1), 500.1, "game time = real again (the ball blends back)")
		expect.equal(FreezeMirror.cancel(m, clock0 + 0.3), false, "nothing to cancel")
	end)

	test(
		"FreezeMirror: another player's freeze wins the race -> held across the switch, no Changed",
		function()
			local m = FreezeMirror.new()
			FreezeMirror.predict(m, 500, 502, 500, 10)
			local changed, held = FreezeMirror.apply(m, 0, 499.98, 501.9, 500.03, 10.03)
			expect.equal(changed, false, "no Changed: the screen stays gray")
			expect.equal(held, true)
			expect.equal(m.predicted, nil, "the prediction is absorbed")
			expect.equal(FreezeMirror.cancel(m, 10.05), false, "a later 'frozen' answer cancels nothing")
			expect.near(FreezeMirror.now(m, 500.5), 499.98, 1e-9, "their instant")
			expect.equal(FreezeMirror.isFrozen(m, 501.9), false, "their until ends it")
			local c, h = FreezeMirror.apply(m, 501.9 - 499.98, 0, 0, 501.95, 11.95)
			expect.equal(c, true, "their end -> Changed(false)")
			expect.equal(h, false)
		end
	)

	test(
		"FreezeMirror: a mirror-only freeze stalls localNow exactly while isFrozen (no stall past untilT)",
		function()
			for _, fps in { 30, 60, 144 } do
				local m = FreezeMirror.new()
				local S, untilT, late = 1000.0123, 1001.0123, 0.08
				local last: number? = nil
				local stalledNotFrozen, frozenMoved, maxStep = 0, 0, 0
				local started, ended = false, false
				for i = 0, math.floor(2 * fps) do
					local real = S - 0.3 + i / fps
					local clock = real + OS_OFFSET
					if not started and real >= S + late then
						started = true
						FreezeMirror.apply(m, 0, S, untilT, real, clock)
					end
					if not ended and real >= untilT + late then
						ended = true
						FreezeMirror.apply(m, untilT - S, 0, 0, real, clock)
					end
					local ln = FreezeMirror.localNow(m, clock)
					local frozen = FreezeMirror.isFrozen(m, real)
					if last then
						local step = ln - last
						maxStep = math.max(maxStep, step)
						if not frozen and step < 1e-12 and real > untilT + 1 / fps then
							stalledNotFrozen += 1
						end
						if frozen and real > S + late + 1 / fps and step > 1e-12 then
							frozenMoved += 1
						end
					end
					last = ln
				end
				expect.equal(stalledNotFrozen, 0, `fps {fps}: localNow runs once isFrozen is false`)
				expect.equal(frozenMoved, 0, `fps {fps}: localNow stands still while frozen`)
				expect.truthy(maxStep <= 1 / fps + 1e-9, `fps {fps}: no step ({maxStep})`)
			end
		end
	)

	test(
		"hand-off at 30 / 60 / 144 fps, lag 0.1, every arrival order: ball held, localNow and animTick still, no step",
		function()
			for _, fps in { 30, 60, 144 } do
				for _, o in ORDERS do
					local r = runAccepted(fps, o.arr)
					local tag = `fps {fps}, {o.name}`
					expect.truthy(
						r.moveDuringFreeze <= 1e-6,
						`{tag}: drawn ball moved {r.moveDuringFreeze} studs in the freeze`
					)
					expect.equal(r.heldDrops, 0, `{tag}: held from the press to the until (no gray flicker)`)
					expect.equal(r.frozenLocalMoves, 0, `{tag}: localNow stands still from the press`)
					expect.equal(
						r.animatedFrozen,
						0,
						`{tag}: animTick holds every frozen frame, the hand-off included`
					)
					expect.truthy(
						r.maxLocalStep <= 1e-9,
						`{tag}: |ΔlocalNow| <= frame dt ({r.maxLocalStep})`
					)
					expect.near(
						r.gameAfterHandoff :: number,
						r.gR,
						1e-9,
						`{tag}: game time = the server's instant after the hand-off`
					)
					expect.truthy(
						r.afterJump <= 1e-3,
						`{tag}: no snap on the first frame after ({r.afterJump})`
					)
				end
			end
		end
	)

	test("mutation: no hold (path at the game clock) -> the hand-off snaps the ball", function()
		local worst = 0
		for _, fps in { 30, 60, 144 } do
			local r = runAccepted(fps, { attr = 0, path = 0.08, event = 0.09 }, true)
			worst = math.max(worst, r.moveDuringFreeze)
			expect.truthy(r.moveDuringFreeze > 0.05, `fps {fps}: snap {r.moveDuringFreeze} studs`)
		end
		print(
			`  R-038 no-hold mutation: the ball jumps up to {string.format("%.2f", worst)} studs at the hand-off`
		)
	end)

	test(
		"mutation: the old localNow release (adds the server's frozen span) -> steps at the unfreeze",
		function()
			for _, fps in { 30, 60, 144 } do
				local r = runAccepted(fps, ORDERS[1].arr, false, true)
				expect.truthy(r.maxLocalStep > 1e-3, `fps {fps}: localNow steps ({r.maxLocalStep})`)
			end
		end
	)

	test("FreezePredict.canPredict table", function()
		local base: FreezePredict.Facts =
			{ alive = true, airborne = true, frozen = false, ballInside = true, cooldownReady = true }
		expect.truthy(FreezePredict.canPredict(base), "all pass")
		for _, key in { "alive", "airborne", "ballInside", "cooldownReady" } do
			local f = table.clone(base) :: any
			f[key] = false
			expect.equal(FreezePredict.canPredict(f), false, `{key} false`)
		end
		local f = table.clone(base)
		f.frozen = true
		expect.equal(FreezePredict.canPredict(f), false, "frozen")
	end)

	test(
		"FreezePredict exits: accepted / rejected / frozen / other's freeze / reset / other press's answer",
		function()
			local function started(): FreezePredict.State
				local s = FreezePredict.new()
				FreezePredict.start(s, 77.5, 1000)
				return s
			end
			local s = started()
			expect.equal(FreezePredict.onResult(s, "accepted", 77.5), "keep")
			expect.equal(s.phase, "confirmed")
			expect.equal(FreezePredict.onFreeze(s, true), "keep", "our Net.Freeze after the answer")
			expect.equal(FreezePredict.onResult(s, "cooldown", 77.5), "none", "confirmed is not undone")
			expect.equal(
				FreezePredict.tick(s, false, 1000.2, TIMEOUT, false),
				"none",
				"attribute took over -> idle"
			)
			expect.equal(s.phase, "idle")
			for _, reason in { "out_of_range", "not_airborne", "cooldown", "own_touch", "stale", "spectator" } do
				local x = started()
				expect.equal(FreezePredict.onResult(x, reason, 77.5), "cancel", reason)
				expect.equal(x.phase, "idle")
			end
			local w = started()
			expect.equal(FreezePredict.onResult(w, "frozen", 77.5), "keep", "lost race: stay gray")
			expect.equal(w.phase, "waiting")
			expect.equal(
				FreezePredict.tick(w, false, 1000.1, TIMEOUT, false),
				"none",
				"their attribute absorbed it"
			)
			local o = started()
			expect.equal(FreezePredict.onFreeze(o, false), "keep", "their Net.Freeze first")
			expect.equal(o.phase, "waiting")
			expect.equal(
				FreezePredict.tick(o, true, 1000 + TIMEOUT + 0.01, TIMEOUT, false),
				"cancel",
				"their attribute never came"
			)
			local e = started()
			expect.equal(FreezePredict.onFreeze(e, true), "keep", "our Net.Freeze before the answer")
			expect.equal(e.phase, "confirmed")
			local q = started()
			expect.equal(FreezePredict.onResult(q, "out_of_range", 70), "none", "an older press's answer")
			expect.equal(q.phase, "predicted")
			expect.equal(FreezePredict.onResult(q, "out_of_range", nil), "cancel", "no echo -> taken as ours")
			local z = started()
			expect.equal(FreezePredict.onReset(z), "cancel", "reset")
			expect.equal(FreezePredict.onReset(z), "none", "idle reset")
			local idle = FreezePredict.new()
			expect.equal(FreezePredict.onResult(idle, "accepted", 77.5), "none")
			expect.equal(FreezePredict.onFreeze(idle, true), "none")
		end
	)

	test(
		"FreezePredict timeout at 30 / 60 / 144 fps: cancels on the first frame past PredictionTimeout",
		function()
			for _, fps in { 30, 60, 144 } do
				for _, phase in { "predicted", "waiting" } do
					local s = FreezePredict.new()
					FreezePredict.start(s, 5, 1000)
					if phase == "waiting" then
						FreezePredict.onFreeze(s, false)
					end
					local cancelAt: number? = nil
					for i = 1, math.ceil(2 * fps) do
						local real = 1000 + i / fps
						if FreezePredict.tick(s, true, real, TIMEOUT, false) == "cancel" then
							cancelAt = real
							break
						end
					end
					local at = cancelAt :: number
					expect.truthy(
						at > 1000 + TIMEOUT and at <= 1000 + TIMEOUT + 1 / fps + 1e-9,
						`fps {fps} {phase}: at {at}`
					)
				end
				local c = FreezePredict.new()
				FreezePredict.start(c, 5, 1000)
				FreezePredict.onResult(c, "accepted", 5)
				expect.equal(
					FreezePredict.tick(c, true, 1000 + TIMEOUT + 0.5, TIMEOUT, false),
					"none",
					"confirmed waits past the timeout"
				)
				expect.equal(
					FreezePredict.tick(c, true, 1000 + FREEZE, TIMEOUT, true),
					"cancel",
					"but not past its until"
				)
			end
		end
	)

	test(
		"hold: same point -> no blend; new contactPos -> smooth blend from the drawn point, ends on it",
		function()
			local a = Vector3.new(1, 10, 2)
			local h = FreezePredict.hold(a)
			expect.vecNear(FreezePredict.holdSample(h, 5, RECONCILE), a, 1e-12)
			local same = FreezePredict.retarget(h, a + Vector3.new(0, 5e-4, 0), 5, RECONCILE)
			expect.equal(same.from, nil, "within HoldEpsilon: no blend")
			local b = Vector3.new(1.4, 10.2, 2)
			local moved = FreezePredict.retarget(h, b, 5, RECONCILE)
			expect.vecNear(
				FreezePredict.holdSample(moved, 5, RECONCILE),
				a,
				1e-12,
				"starts where drawn (no snap)"
			)
			expect.vecNear(
				FreezePredict.holdSample(moved, 5 + RECONCILE, RECONCILE),
				b,
				1e-12,
				"ends on the server's point"
			)
			local prev = a
			local maxStep = 0
			for i = 1, 60 do
				local p = FreezePredict.holdSample(moved, 5 + i * RECONCILE / 60, RECONCILE)
				maxStep = math.max(maxStep, (p - prev).Magnitude)
				prev = p
			end
			expect.truthy(maxStep < (b - a).Magnitude / 60 * 1.6, `smooth ({maxStep})`)
			local mid = FreezePredict.holdSample(moved, 5 + RECONCILE / 2, RECONCILE)
			local again = FreezePredict.retarget(moved, b, 5 + RECONCILE / 2, RECONCILE)
			expect.vecNear(
				FreezePredict.holdSample(again, 5 + RECONCILE / 2, RECONCILE),
				mid,
				1e-12,
				"retarget mid-blend: no snap"
			)
		end
	)

	test(
		"source: GameClock delegates to FreezeMirror; the controllers use FreezePredict; answers echo clientTime",
		function()
			local gc = fs.readFile("src/shared/GameClock.luau")
			for _, line in
				{
					"return FreezeMirror.now(mirror, t)",
					"return FreezeMirror.localNow(mirror, t)",
					"return FreezeMirror.isFrozen(mirror, t)",
					"return FreezeMirror.untilReal(mirror)",
					"FreezeMirror.apply(mirror, newTotal, start, untilT, realNow(), osNow())",
					"FreezeMirror.predict(mirror, pressGame, untilReal, realNow(), osNow())",
					"FreezeMirror.cancel(mirror, osNow())",
				}
			do
				expect.truthy(string.find(gc, line, 1, true) ~= nil, `GameClock: {line}`)
			end
			local fc = fs.readFile("src/client/Controllers/FreezeController.luau")
			for _, line in
				{
					"FreezePredict.onResult(predict, payload.result, clientTime)",
					"FreezePredict.onFreeze(predict, payload.hitterId == player.UserId)",
					"FreezePredict.onReset(predict)",
					"FreezePredict.tick(",
					"GameClock.predictFreeze(clientTime, untilReal)",
					"GameClock.cancelPrediction()",
					'Tune.get("Techniques.Stillpoint.FreezeTime")',
				}
			do
				expect.truthy(string.find(fc, line, 1, true) ~= nil, `FreezeController: {line}`)
			end
			local ac = fs.readFile("src/client/Controllers/ActionController.luau")
			expect.truthy(
				string.find(ac, "FreezeController:Predict(clientTime, {", 1, true) ~= nil,
				"ActionController predicts"
			)
			expect.truthy(
				string.find(ac, "ballInside = spikeFraction(root, true) ~= nil", 1, true) ~= nil,
				"spike sphere now"
			)
			local br = fs.readFile("src/client/Controllers/BallRenderer.luau")
			for _, line in
				{
					"FreezePredict.retarget(h, target, GameClock.realNow(), Config.Ball.ReconcileTime)",
					"FreezePredict.holdSample(h, GameClock.realNow(), Config.Ball.ReconcileTime)",
					"holdShown = FreezePredict.holdShown(frozen, holdSawFrozen, holdEnded, clock, holdAt)",
					"GameClock.Changed:Connect(onFreezeChanged)",
				}
			do
				expect.truthy(string.find(br, line, 1, true) ~= nil, `BallRenderer: {line}`)
			end
			local ts = fs.readFile("src/server/Services/TechniqueService.luau")
			local responds, echoed = 0, 0
			for args in string.gmatch(ts, "return respond(%b())") do
				responds += 1
				if string.match(args, ",%s*echo%s*%)$") then
					echoed += 1
				end
			end
			expect.equal(echoed, responds, "every TechniqueResult answer echoes the clientTime")
			expect.truthy(responds >= 4, `respond calls ({responds})`)
		end
	)

	-- R-208 (2): a second freeze inside the first hold's tail (after unfreeze #1, while the hold still waits for #1's end
	-- path). BallRenderer's hold fields mirrored frame by frame: onFreezeChanged(true) resets them when isNewFreeze.
	test("R-208 isNewFreeze table", function()
		expect.equal(FreezePredict.isNewFreeze(false, nil), false)
		expect.equal(
			FreezePredict.isNewFreeze(true, nil),
			false,
			"the same freeze: Net.Freeze before the attribute"
		)
		expect.equal(FreezePredict.isNewFreeze(true, 12.3), true)
		expect.equal(FreezePredict.isNewFreeze(false, 12.3), false, "no hold: startHold starts a fresh one")
	end)

	-- Freeze #1 real 0..1 (game held at 10), freeze #2 real 1.5..2.5 (held at 10.5), drawDelay 0; #1's end path never
	-- comes, #2's arrives at real `endAt` (nil = never). Returns the real time the hold released (nil = never in 5 s).
	local function twoFreezes(fps: number, endAt: number?, reset: boolean): number?
		local function frozenAt(r: number): boolean
			return (r >= 0 and r < 1) or (r >= 1.5 and r < 2.5)
		end
		local function gameAt(r: number): number
			if r < 1 then
				return 10
			elseif r < 1.5 then
				return 10 + (r - 1)
			elseif r < 2.5 then
				return 10.5
			end
			return 10.5 + (r - 2.5)
		end
		local hold, sawFrozen, ended, endSeen = false, false, false, false
		local at: number? = nil
		local unfrozeAt: number? = nil
		local wasFrozen = false
		local n = math.ceil(5 * fps)
		for i = 0, n do
			local r = i / fps
			local frozen = frozenAt(r)
			if frozen and not wasFrozen then -- GameClock.Changed(true) -> onFreezeChanged(true)
				ended = false
				if reset and FreezePredict.isNewFreeze(hold, unfrozeAt) then
					sawFrozen, at, endSeen, unfrozeAt = false, nil, false, nil
				end
				if not hold then
					hold, sawFrozen, ended, at, endSeen, unfrozeAt = true, false, false, nil, false, nil
				end
			end
			wasFrozen = frozen
			if endAt and r >= endAt and hold and FreezePredict.isEndPath(10.5, at) then
				endSeen = true -- #2's end path starts at its frozen instant
			end
			if hold then -- updateHold
				sawFrozen = sawFrozen or frozen
				if frozen then
					at = gameAt(r)
				end
				local since = 0
				if sawFrozen and not frozen then
					local u = unfrozeAt or r
					unfrozeAt = u
					since = r - u
				end
				local shown = FreezePredict.holdShown(frozen, sawFrozen, ended, gameAt(r), at)
					or FreezePredict.awaitsEnd(frozen, sawFrozen, endSeen, since, TIMEOUT)
				if not shown and (sawFrozen or ended) then
					hold = false
					if r >= 1.5 then
						return r
					end
				end
			end
		end
		return nil
	end

	test(
		"R-208 sequence: unfreeze #2 waits for #2's end path (or its own timeout) at 30 / 60 / 144 fps",
		function()
			for _, fps in { 30, 60, 144 } do
				local released = twoFreezes(fps, 2.9, true) :: number
				expect.truthy(
					released >= 2.9 and released <= 2.9 + 1 / fps + 1e-9,
					`fps {fps}: released {released}`
				)
				local timedOut = twoFreezes(fps, nil, true) :: number
				expect.truthy(
					timedOut >= 2.5 + TIMEOUT and timedOut <= 2.5 + TIMEOUT + 2 / fps + 1e-9,
					`fps {fps}: own timeout {timedOut}`
				)
			end
			local br = fs.readFile("src/client/Controllers/BallRenderer.luau")
			expect.truthy(
				string.find(
					br,
					"if FreezePredict.isNewFreeze(freezeHold ~= nil, holdUnfrozeAt) then",
					1,
					true
				) ~= nil,
				"BallRenderer: onFreezeChanged(true) asks isNewFreeze"
			)
		end
	)

	test("mutation (R-208): no reset releases the hold at unfreeze #2 without #2's end path", function()
		local released = twoFreezes(60, 2.9, false) :: number
		expect.truthy(released < 2.6, `released {released}`)
	end)
end
