--!strict
-- R-246: the hitter's own Stillpoint pick is predicted at the click.
--   FreezeClock.finishAt   the server ends the freeze at the pick's clamped click time (never in the future, never before
--                          the freeze's start; nil / NaN -> now, today's end at receipt)
--   FreezeMirror           the client shows the release at the click (predictRelease); the server's attribute finishing
--                          the freeze at the same instant takes over with no clock step; a reject shows the freeze again
--                          at the held instant (cancelRelease); a timeout unfreeze over it wins
--   StillpointMath         pickStamp (the untrusted clientTime clamp), pickReason's late on the stamp, clickTooLate
--   the path               the predicted spike = the coverage map's path for the cell = the server's builder
-- Each clock row runs at click -3 ... +3 frames around the countdown's end (untilT) at 30 / 60 / 144 fps (class F); a
-- click at / after untilT is not sent (item 5), so it never predicts.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local FreezeClock = require("../src/shared/FreezeClock")
local FreezeMirror = require("../src/shared/FreezeMirror")
local StillpointMath = require("../src/shared/StillpointMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local RATES = { 30, 60, 144 }
local OFFSETS = { -3, -2, -1, 0, 1, 2, 3 }
local R = Config.Net.MaxRewind
local START = 1000 -- real start of the freeze (server time)
local FREEZE = Config.Techniques.Stillpoint.FreezeTime
local UNTIL = START + FREEZE -- the countdown's end (Net.Freeze untilT)
local SIDE_A = -1
local CONTACT = Vector3.new(-3, 13, 0)
local TARGET = Vector3.new(20, 0, 4)

-- One accepted / rejected / timed-out pick, client mirror and server clock side by side. Returns a table of what the
-- rows check. `serverEndOffset` (default 0): the server ends the freeze this much after the click (an ε row).
type Run = {
	sent: boolean,
	predicted: boolean,
	gameAtClick: number?, -- client game time on the click frame, after the predicted release
	instant: number,
	clockStep: number?, -- client game time just after the attribute minus just before, at one real instant
	resumeStep: number?, -- game time one frame after the click minus at the click (the frame's dt when released)
	correction: number?, -- studs between the ball the client draws and the server's, at the attribute's arrival
	frozenAgain: boolean?, -- reject: the client clock is frozen again after cancelRelease
	cancelled: boolean?,
	holdUntil: number?,
	arrive: number?,
	gameAfterReject: number?,
	changedOnAttribute: boolean?,
	localStep: number?, -- |localNow| step across the predicted release frame minus dt
}

local function run(
	fps: number,
	o: number,
	uplink: number,
	downlink: number,
	outcome: "accept" | "reject" | "timeout",
	serverEndOffset: number?
): Run
	local dt = 1 / fps
	local grace = StillpointMath.pickGrace(uplink, uplink, R)
	local holdUntil = UNTIL + grace
	-- server
	local clock = FreezeClock.new()
	FreezeClock.begin(clock, START, holdUntil)
	local instant = FreezeClock.shift(clock, START) -- with no earlier freezes in this clock: START
	-- client: the attribute arrived one downlink after the start (the mirror holds the earlier total as given)
	local m = FreezeMirror.new()
	local osBase = 50 -- os.clock = real - (START - osBase)
	local function osOf(real: number): number
		return real - START + osBase
	end
	FreezeMirror.apply(m, 0, START, holdUntil, START + downlink, osOf(START + downlink))
	local click = UNTIL + o * dt
	local out: Run = { sent = false, predicted = false, instant = instant }
	if StillpointMath.clickTooLate(click, UNTIL) then
		return out -- item 5: nothing sent, the freeze runs to the server's timeout
	end
	out.sent = true
	local localBefore = FreezeMirror.localNow(m, osOf(click))
	out.predicted = FreezeMirror.predictRelease(m, click, click, osOf(click))
	out.gameAtClick = FreezeMirror.now(m, click)
	out.resumeStep = FreezeMirror.now(m, click + dt) - out.gameAtClick
	out.localStep = math.abs(FreezeMirror.localNow(m, osOf(click + dt)) - localBefore) - dt
	local receipt = click + uplink
	local arrive = receipt + downlink
	if outcome == "accept" then
		local stamp = StillpointMath.pickStamp(click + (serverEndOffset or 0), START, receipt, R)
		local reason = StillpointMath.pickReason({
			frozen = true,
			isHitter = true,
			realNow = receipt,
			untilT = UNTIL,
			grace = grace,
			stamp = stamp,
			targetReason = nil,
			hasPath = true,
		})
		expect.equal(reason, nil, "the in-time pick is accepted")
		FreezeClock.finishAt(clock, stamp, receipt)
		-- the spike: from the held contact at the instant (the server's builder)
		local traj = TouchMath.buildSpikeTo(CONTACT, TARGET, 1, SIDE_A, instant) :: Trajectory.Trajectory
		local before = FreezeMirror.now(m, arrive)
		local changed = FreezeMirror.apply(m, FreezeClock.totalFinished(clock), 0, 0, arrive, osOf(arrive))
		local after = FreezeMirror.now(m, arrive)
		out.changedOnAttribute = changed
		out.clockStep = after - before
		local serverGame = FreezeClock.shift(clock, arrive)
		out.correction = (Trajectory.positionAt(traj, before) - Trajectory.positionAt(traj, serverGame)).Magnitude
	elseif outcome == "reject" then
		-- the reject left the server at receipt (before holdUntil); it reaches us one downlink later
		out.cancelled = FreezeMirror.cancelRelease(m, arrive, osOf(arrive))
		out.frozenAgain = FreezeMirror.isFrozen(m, arrive)
		out.gameAfterReject = FreezeMirror.now(m, arrive)
		out.holdUntil = holdUntil
		out.arrive = arrive
	else
		-- the server's timeout at holdUntil while our pick is predicted (it never arrived in time)
		FreezeClock.finishAt(clock, nil, holdUntil)
		local at = holdUntil + downlink
		local changed = FreezeMirror.apply(m, FreezeClock.totalFinished(clock), 0, 0, at, osOf(at))
		out.changedOnAttribute = changed
		out.clockStep = FreezeMirror.now(m, at + 0.5) - FreezeClock.shift(clock, at + 0.5)
	end
	return out
end

return function(test)
	test(
		"R-246 FreezeClock.finishAt: the click, clamped (future -> now, before start -> start, NaN / nil -> now)",
		function()
			local function fresh(): FreezeClock.Clock
				local c = FreezeClock.new()
				FreezeClock.begin(c, 10, 15)
				return c
			end
			local cases: { { any } } = {
				-- atReal, now, duration, stop
				{ 11.5, 12, 1.5, 11.5 },
				{ 13, 12, 2, 12 }, -- in the future -> now
				{ 9, 12, 0, 10 }, -- before the start -> the start
				{ 0 / 0, 12, 2, 12 },
				{ math.huge, 12, 2, 12 },
				{ -math.huge, 12, 2, 12 },
				{ nil, 12, 2, 12 }, -- unstamped: today's end at receipt
				{ 16, 17, 5, 15 }, -- past untilT -> untilT (finish's clamp)
			}
			for i, row in cases do
				local c = fresh()
				local d, stop = FreezeClock.finishAt(c, row[1], row[2])
				expect.near(d :: number, row[3], 1e-12, `row {i} duration`)
				expect.near(stop :: number, row[4], 1e-12, `row {i} stop`)
				expect.equal(FreezeClock.startedAt(c), nil, `row {i}: finished`)
			end
			local idle = FreezeClock.new()
			local d, stop = FreezeClock.finishAt(idle, 1, 2)
			expect.equal(d, nil, "no freeze: nil")
			expect.equal(stop, nil, "no freeze: nil stop")
			local c = fresh()
			expect.equal(FreezeClock.startedAt(c), 10, "startedAt")
		end
	)

	test("R-246 pickStamp: finite, clamped to [max(freeze start, now - MaxRewind), now]", function()
		local now = START + 1.5
		for _, raw in { nil, "1000.5", 0 / 0, math.huge, -math.huge, true, Vector3.zero } do
			expect.equal(StillpointMath.pickStamp(raw, START, now, R), nil, `junk {tostring(raw)}`)
		end
		expect.near(
			StillpointMath.pickStamp(now - 0.1, START, now, R) :: number,
			now - 0.1,
			1e-12,
			"in range"
		)
		expect.near(StillpointMath.pickStamp(now + 3, START, now, R) :: number, now, 1e-12, "future -> now")
		expect.near(
			StillpointMath.pickStamp(0, START, now, R) :: number,
			now - R,
			1e-12,
			"forged early -> now - R"
		)
		expect.near(
			StillpointMath.pickStamp(0, START, START + 0.1, R) :: number,
			START,
			1e-12,
			"early in the freeze -> its start"
		)
	end)

	test(
		"R-246 accepted pick @30/60/144 x click -3..+3 frames around untilT x uplink: released at the click, no clock step, correction 0",
		function()
			for _, fps in RATES do
				local dt = 1 / fps
				for _, uplink in { 0.05, 0.1, 0.2 } do
					for _, o in OFFSETS do
						local label = string.format("%d fps uplink %.2f click %+d", fps, uplink, o)
						local r = run(fps, o, uplink, uplink, "accept")
						if o >= 0 then
							expect.equal(r.sent, false, label .. ": at / after untilT nothing is sent")
							continue
						end
						expect.equal(r.predicted, true, label .. ": predicted")
						expect.near(
							r.gameAtClick :: number,
							r.instant,
							1e-9,
							label .. ": game time resumes from the instant"
						)
						expect.near(r.resumeStep :: number, dt, 1e-9, label .. ": then runs at real speed")
						expect.truthy((r.localStep :: number) <= 1e-9, label .. ": localNow has no step")
						expect.equal(
							r.changedOnAttribute,
							false,
							label .. ": the attribute takes over silently"
						)
						expect.near(
							r.clockStep :: number,
							0,
							1e-9,
							label .. ": no clock step at the attribute"
						)
						expect.truthy((r.correction :: number) < 1e-6, label .. `: correction {r.correction}`)
					end
				end
			end
		end
	)

	test("R-246 the server's end differs by eps -> a clock step of eps", function()
		for _, eps in { 0.004, 0.02 } do
			local r = run(60, -2, 0.1, 0.1, "accept", eps)
			expect.near(r.clockStep :: number, -eps, 1e-9, `eps {eps}`)
		end
	end)

	test(
		"R-246 rejected pick @30/60/144 x click -3..-1 x uplink: frozen again at the held instant (the timeout clock past holdUntil)",
		function()
			for _, fps in RATES do
				for _, uplink in { 0, 0.1, 0.2 } do
					for o = -3, -1 do
						local label = string.format("%d fps uplink %.1f click %+d", fps, uplink, o)
						local r = run(fps, o, uplink, uplink, "reject")
						expect.equal(r.cancelled, true, label .. ": the release prediction is dropped")
						local arrive, holdUntil = r.arrive :: number, r.holdUntil :: number
						if arrive < holdUntil then
							expect.equal(r.frozenAgain, true, label .. ": frozen again")
							expect.near(
								r.gameAfterReject :: number,
								r.instant,
								1e-9,
								label .. ": at the held instant"
							)
						else
							-- the reject reaches us after the hold's end: the clock is the server's timeout clock (its
							-- unfreeze at holdUntil follows), not the click's
							expect.equal(r.frozenAgain, false, label .. ": past holdUntil")
							expect.near(
								r.gameAfterReject :: number,
								r.instant + (arrive - holdUntil),
								1e-9,
								label .. ": the timeout's clock"
							)
						end
					end
				end
			end
		end
	)

	test("R-246 a timeout unfreeze over a predicted release: the server's clock wins", function()
		for _, fps in RATES do
			for o = -3, -1 do
				local r = run(fps, o, 0.1, 0.1, "timeout")
				expect.equal(r.changedOnAttribute, false, "no Changed (both unfrozen)")
				expect.near(r.clockStep :: number, 0, 1e-9, `{fps} fps {o}: client = server after`)
			end
		end
	end)

	test(
		"R-246 FreezeMirror guards: no release while only our freeze is predicted, twice, or past untilT",
		function()
			local m = FreezeMirror.new()
			expect.equal(FreezeMirror.canPredictRelease(m, START), false, "nothing shown")
			FreezeMirror.predict(m, 3, START + 2, START, 1)
			expect.equal(
				FreezeMirror.predictRelease(m, START + 0.5, START + 0.5, 1.5),
				false,
				"only predicted"
			)
			local n = FreezeMirror.new()
			FreezeMirror.apply(n, 0, START, UNTIL, START, 1)
			expect.equal(FreezeMirror.predictRelease(n, UNTIL + 0.01, UNTIL + 0.01, 3), false, "past untilT")
			expect.equal(FreezeMirror.predictRelease(n, START + 1, START + 1, 2), true, "in time")
			expect.equal(FreezeMirror.held(n), false, "released")
			expect.equal(FreezeMirror.untilReal(n), nil, "nothing holds")
			expect.equal(FreezeMirror.predictRelease(n, START + 1.1, START + 1.1, 2.1), false, "twice")
			-- the same attribute again keeps the release; a new freeze start clears it
			local changed = FreezeMirror.apply(n, 0, START, UNTIL, START + 1.2, 2.2)
			expect.equal(changed, false, "same freeze re-sent: no Changed")
			expect.equal(n.releaseAt ~= nil, true, "kept")
			FreezeMirror.apply(n, 0, START + 5, START + 7, START + 5, 6)
			expect.equal(n.releaseAt, nil, "a new freeze clears it")
			expect.equal(FreezeMirror.held(n), true, "held by the new freeze")
			-- a non-finite click -> released at now
			local k = FreezeMirror.new()
			FreezeMirror.apply(k, 0, START, UNTIL, START, 1)
			expect.equal(FreezeMirror.predictRelease(k, 0 / 0, START + 1, 2), true, "NaN click")
			expect.near(k.releaseAt :: number, START + 1, 1e-12, "NaN -> now")
			-- cancel with nothing predicted
			expect.equal(FreezeMirror.cancelRelease(FreezeMirror.new(), START, 1), false, "nothing to cancel")
		end
	)

	test("R-246 item 5: pickReason late on the stamp (at / after untilT) or the arrival bound", function()
		local function reason(realNow: number, stamp: number?, grace: number): string?
			return StillpointMath.pickReason({
				frozen = true,
				isHitter = true,
				realNow = realNow,
				untilT = UNTIL,
				grace = grace,
				stamp = stamp,
				targetReason = nil,
				hasPath = true,
			})
		end
		expect.equal(reason(UNTIL - 0.01, UNTIL - 0.02, 0.1), nil, "before, stamped before")
		expect.equal(reason(UNTIL - 0.01, UNTIL - 0.01, 0.1), nil, "stamp = arrival before untilT")
		expect.equal(reason(UNTIL + 0.05, UNTIL - 0.05, 0.1), nil, "arrived in the grace, clicked before")
		expect.equal(reason(UNTIL + 0.05, UNTIL, 0.1), "late", "clicked at untilT")
		expect.equal(reason(UNTIL + 0.01, UNTIL + 0.005, 0.1), "late", "clicked after, low lag")
		expect.equal(reason(UNTIL + 0.1, UNTIL - 0.5, 0.1), "late", "arrival bound still applies")
		expect.equal(reason(UNTIL + 0.01, nil, 0.1), nil, "unstamped: arrival bound only (K3)")
		expect.equal(StillpointMath.clickTooLate(UNTIL - 1e-6, UNTIL), false, "client: before")
		expect.equal(StillpointMath.clickTooLate(UNTIL, UNTIL), true, "client: at")
	end)

	test(
		"R-246 the predicted path = the coverage map's path for that cell = the server's builder (p0 / v0 to 1e-9)",
		function()
			local gameT = 123.456
			for _, power in { 1, 1.15 } do
				local cells =
					StillpointMath.coverage(CONTACT, SIDE_A, power, {}, Config.Techniques.Stillpoint.CellSize)
				expect.truthy(#cells > 20, `cells {#cells}`)
				for _, cell in cells do
					local predicted = TouchMath.buildSpikeTo(CONTACT, cell.pos, power, SIDE_A, gameT)
					expect.truthy(predicted ~= nil, "a drawn cell has a path")
					local p = predicted :: Trajectory.Trajectory
					local mapTraj = cell.traj :: Trajectory.Trajectory
					expect.vecNear(p.p0, mapTraj.p0, 1e-9, "p0")
					expect.vecNear(p.v0, mapTraj.v0, 1e-9, "v0")
					expect.near(p.t0, gameT, 1e-12, "starts at the held instant")
					-- the server snaps the sent centre to the same cell
					local snapped =
						StillpointMath.pickTarget(cell.pos, SIDE_A, Config.Techniques.Stillpoint.CellSize)
					expect.vecNear(snapped :: Vector3, cell.pos, 1e-9, "server target = the cell")
				end
			end
		end
	)

	test(
		"R-246 source: stamp -> unfreeze at the click, requestTime echoed, client predicts and drops",
		function()
			local ts = fs.readFile("src/server/Services/TechniqueService.luau")
			for _, line in
				{
					"StillpointMath.pickStamp(rawTime, since, real, Config.Net.MaxRewind)",
					"stamp = stamp, -- R-246 item 5",
					'GameClock.unfreeze(if reason == "pick" then stamp else nil)',
					'endFreeze("pick", t, stamp, if stamp then rawTime :: number else nil)',
					"endReal = endReal,",
				}
			do
				expect.truthy(string.find(ts, line, 1, true) ~= nil, `TechniqueService: {line}`)
			end
			local touch = fs.readFile("src/server/Services/TouchService.luau")
			expect.truthy(
				string.find(
					touch,
					'BallService:SetTrajectory(newTraj, "Spike", Actors.userId(player), requestTime)',
					1,
					true
				) ~= nil,
				"StillpointSpike echoes requestTime"
			)
			expect.truthy(
				string.find(
					touch,
					'resolveBlock(player, "Spike", newTraj, t, CFrame.new(Vector3.new(side, 0, 0)), requestTime)',
					1,
					true
				) ~= nil,
				"a blocked pick spike echoes it too"
			)
			expect.truthy(
				string.find(
					touch,
					"local newTraj, why = TouchMath.buildSpikeTo(contact, target, power, side, t)",
					1,
					true
				) ~= nil,
				"the server's builder"
			)
			local gc = fs.readFile("src/shared/GameClock.luau")
			for _, line in
				{
					"FreezeClock.finishAt(clock, atReal, realNow())",
					"FreezeMirror.predictRelease(mirror, atReal, realNow(), osNow())",
					"FreezeMirror.cancelRelease(mirror, realNow(), osNow())",
				}
			do
				expect.truthy(string.find(gc, line, 1, true) ~= nil, `GameClock: {line}`)
			end
			local sc = fs.readFile("src/client/Controllers/StillpointController.luau")
			local predictAt = string.find(sc, "BallRenderer:PredictPick(path, clickReal, gameT)", 1, true)
			local unfreezeAt = string.find(sc, "GameClock.predictUnfreeze(clickReal)", 1, true)
			expect.truthy(
				predictAt ~= nil and unfreezeAt ~= nil,
				"controller predicts the ball and the clock"
			)
			expect.truthy(
				(predictAt :: number) < (unfreezeAt :: number),
				"the ball before the clock (the hold sees its end path)"
			)
			for _, line in
				{
					"TouchMath.buildSpikeTo(state.payload.contactPos, cell, power, state.side, gameT)",
					"{ target = cell, clientTime = clickReal }",
					"StillpointMath.clickTooLate(clickReal, state.payload.untilT)",
					"GameClock.cancelUnfreezePrediction()",
					"BallRenderer:CancelPickPrediction(state.payload.contactPos, reason)",
					"dropPrediction(state, `rejected {payload.result}`)",
					'dropPrediction(state, "timeout")',
					"if not frozen and not GameClock.isReleasePredicted() then",
					"print(`[NET] Pick prediction lost to the {payload.reason}`)",
				}
			do
				expect.truthy(string.find(sc, line, 1, true) ~= nil, `StillpointController: {line}`)
			end
		end
	)
end
