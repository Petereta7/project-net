--!strict
-- R-169 (A-125): a late receive (T-133) is predicted from the contact the server will find, not from the drawn box exit.
-- The client runs TouchMath.lateReceivePredictAt (lateReceiveContact on the drawn path: the server's 1/240 grid, receive
-- box and Net.HitTolerance, root at the release); the server runs the same lateReceiveContact with its history roots.
-- Rows: (1) A's Studio trial (ball (-4, 2.5, 0) -> v (-32.97, 18.42, 0), root (-20, 3, 0) facing +X, release 0.05 /
-- 0.065 s after the box): client tau = server tau exactly and the predicted pass = the server pass (correction << 0.5
-- stud), while the old point (last.t) is off by studs; (2) class F: drawn at 30 / 60 / 144 fps (3 frame phases) the same
-- tau (the grid decides, not the frame); (3) the moved server code (TouchService.bodySweepBack -> lateReceiveHits) is
-- bit-identical for a moving body and with no history; (4) the send decision is unchanged + the wiring.
-- R-171: (row 1) the dedupe is keyed on the request time (one thump); (row 2) Predict gets the request time + tau as
-- startAt, reject / answer match the request time; (row 3) step 2: the ordinary tolerant test at the release first.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local FeedbackMath = require("../src/shared/FeedbackMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local T0 = 500
local ROOT = CFrame.lookAt(Vector3.new(-20, 3, 0), Vector3.new(-10, 3, 0)) -- facing +X
local AIM = Vector3.new(1, 0.6, 0).Unit
local CHARGE, POWER = 1, 1
local SNAP = 0.5 -- studs: A-125's Studio bar for "no snap" (correction on an accepted late receive)

local function trial(): Trajectory.Trajectory
	return Trajectory.new(Vector3.new(-4, 2.5, 0), Vector3.new(-32.97, 18.42, 0), T0)
end

-- The client's point test at a drawn time (tolerance 0, as ActionController's receiveBoxFraction).
local function insideAt(traj: Trajectory.Trajectory, t: number): boolean
	local p = Trajectory.positionAt(traj, t)
	return TouchMath.receiveSweepFraction(p, p, ROOT, 1, 0) ~= nil
end

-- The exact time the drawn ball leaves the client box: scan for the first inside, then the first outside, bisect.
local function exactExit(traj: Trajectory.Trajectory): number
	local t, seen = T0, false
	while t < T0 + 2 do
		local inside = insideAt(traj, t)
		if inside then
			seen = true
		elseif seen then
			break
		end
		t += 1e-3
	end
	assert(seen and not insideAt(traj, t), "the trial ball crosses the box")
	local lo, hi = t - 1e-3, t
	for _ = 1, 60 do
		local mid = (lo + hi) / 2
		if insideAt(traj, mid) then
			lo = mid
		else
			hi = mid
		end
	end
	return lo
end

-- ActionController.trackInside's last.t at `fps` (frame grid shifted by `phase` 0..1) for a release at `releaseT`: the
-- last drawn frame up to the release whose sweep touched the box -> its time if inside at the frame, else the entry
-- time on that move.
local function lastInsideAt(
	traj: Trajectory.Trajectory,
	fps: number,
	phase: number,
	releaseT: number
): number?
	local dt = 1 / fps
	local last = nil
	local prevT = T0 + phase * dt
	local prev = Trajectory.positionAt(traj, prevT)
	local t = prevT + dt
	while t <= releaseT do
		local pos = Trajectory.positionAt(traj, t)
		local f = TouchMath.receiveSweepFraction(prev, pos, ROOT, 1, 0)
		if f then
			last = if insideAt(traj, t) then t else TouchMath.entryTime(prevT, t, f)
		end
		prev, prevT = pos, t
		t += dt
	end
	return last
end

local function standing(_tau: number): (Vector3?, Vector3?, Vector3?)
	local p = ROOT.Position
	return p, p, p
end

-- The server's late scan alone for a request at t with a standing body (history roots = the root everywhere).
local function serverScanTau(traj: Trajectory.Trajectory, t: number): number?
	return TouchMath.lateReceiveContact(
		traj,
		t,
		math.max(traj.t0, t - Config.Net.MaxRewind),
		TouchMath.receiveLateGrace(false),
		ROOT,
		1,
		standing
	)
end

-- R-171: TouchService.receive's contact for that request: its ordinary check at t first (the body sweep at t against
-- the box + Net.HitTolerance; a standing body = lateReceiveHits at t), then the late scan.
local function serverTau(traj: Trajectory.Trajectory, t: number): number?
	if TouchMath.lateReceiveHits(traj, t, ROOT, 1, standing) then
		return t
	end
	return serverScanTau(traj, t)
end

-- Largest distance between two passes over their first 0.6 s (drawn on the same clock).
local function passGap(a: Trajectory.Trajectory, b: Trajectory.Trajectory): number
	local worst = 0
	local from = math.max(a.t0, b.t0)
	for i = 0, 60 do
		local t = from + i * 0.01
		worst = math.max(worst, (Trajectory.positionAt(a, t) - Trajectory.positionAt(b, t)).Magnitude)
	end
	return worst
end

local function pass(traj: Trajectory.Trajectory, at: number): Trajectory.Trajectory
	return TouchMath.buildReceive(traj, at, ROOT.LookVector, AIM, CHARGE, 0, POWER)
end

return function(test)
	test = require("./BallTime1")(test, {
		"R-171 row 3 (step 2): the ordinary tolerant test at the release first; late scan only when it misses",
	})
	test(
		"R-169 row 1: A's trial at 0.05 / 0.065 s after the box: client tau = server tau, no snap",
		function()
			Tune.resetAll()
			local traj = trial()
			local exit = exactExit(traj)
			for _, after in { 0.05, 0.065 } do
				local releaseT = exit + after
				local last = lastInsideAt(traj, 60, 0, releaseT)
				expect.truthy(last ~= nil, `{after}: drawn ball was in the box`)
				local lastT = last :: number
				-- the send decision (unchanged): the client fires a late receive at releaseT
				local fire = TouchMath.lateReceiveFire(lastT, releaseT, TouchMath.receiveLateGrace(false))
				expect.equal(fire, releaseT, `{after}: late receive sent`)
				local client, found = TouchMath.lateReceivePredictAt(traj, lastT, releaseT, ROOT, 1)
				local server = serverTau(traj, releaseT)
				expect.truthy(found and server ~= nil, `{after}: both sides find a tolerant contact`)
				expect.equal(client, server, `{after}: client tau == server tau exactly`)
				expect.truthy(
					client > lastT,
					`{after}: the tolerant contact is later than the drawn box exit`
				)
				local serverPass = pass(traj, server :: number)
				local gap = passGap(pass(traj, client), serverPass)
				expect.truthy(gap < 1e-9, `{after}: predicted pass = server pass (gap {gap})`)
				-- the old point (last.t) is a different touch: the snap A measured (4.9 / 5.6 studs in Studio)
				local oldGap = passGap(pass(traj, lastT), serverPass)
				expect.truthy(oldGap > SNAP, `{after}: the box-exit prediction snaps ({oldGap} studs)`)
			end
		end
	)

	test("R-169 row 2 (class F): 30 / 60 / 144 fps x 3 frame phases give the same tau", function()
		Tune.resetAll()
		local traj = trial()
		local exit = exactExit(traj)
		for _, after in { 0.02, 0.05, 0.065 } do
			local releaseT = exit + after
			local want = serverTau(traj, releaseT)
			expect.truthy(want ~= nil, `{after}: server contact`)
			for _, fps in { 30, 60, 144 } do
				for _, phase in { 0, 0.37, 0.81 } do
					local last = lastInsideAt(traj, fps, phase, releaseT)
					local label = `{after} s, {fps} fps, phase {phase}`
					expect.truthy(last ~= nil, `{label}: was in the box`)
					local tau, found = TouchMath.lateReceivePredictAt(traj, last :: number, releaseT, ROOT, 1)
					expect.truthy(found, `{label}: found`)
					expect.equal(tau, want, `{label}: tau from the grid, not the frame`)
				end
			end
		end
	end)

	test("R-169 row 2b: no tolerant contact on the drawn path -> the box exit, found false", function()
		Tune.resetAll()
		local traj = trial()
		local exit = exactExit(traj)
		-- a root far from the path: the scan finds nothing, the old point stays
		local far = CFrame.lookAt(Vector3.new(-20, 3, 40), Vector3.new(-10, 3, 40))
		local t, found = TouchMath.lateReceivePredictAt(traj, exit - 0.01, exit + 0.05, far, 1)
		expect.equal(found, false, "no contact")
		expect.equal(t, exit - 0.01, "falls back to lastInsideT")
		-- grace 0 (tuned off): nothing to scan, fallback
		Tune.set("Receive.LateGrace", 0)
		local t2, found2 = TouchMath.lateReceivePredictAt(traj, exit - 0.01, exit + 0.05, ROOT, 1)
		expect.equal(found2, false, "grace 0")
		expect.equal(t2, exit - 0.01, "grace 0 fallback")
		Tune.resetAll()
	end)

	test(
		"R-169 row 3: the moved server sweep is bit-identical (moving body, no history, teleport)",
		function()
			Tune.resetAll()
			local traj = trial()
			local t = exactExit(traj) + 0.04
			-- TouchService.bodySweepBack before R-169, verbatim but for the history lookup
			local function oldBack(tau: number, rootAt: (number) -> Vector3?): (Vector3, Vector3)
				local from, to = TouchMath.serverSweepSegment(traj, tau)
				local tFrom, tTo = TouchMath.serverSweepTimes(traj, tau)
				local a, b, at = rootAt(tFrom), rootAt(tTo), rootAt(t)
				if not a or not b or not at then
					return from, to
				end
				return TouchMath.bodySegment(from, to, a, b, at)
			end
			local histories: { [string]: (number) -> Vector3? } = {
				walking = function(s: number): Vector3?
					return ROOT.Position + Vector3.new(-8 * (s - T0), 0, 5 * (s - T0))
				end,
				none = function(_s: number): Vector3?
					return nil
				end,
				teleport = function(s: number): Vector3?
					return ROOT.Position + Vector3.new(if s < t - 0.03 then 30 else 0, 0, 0)
				end,
			}
			for name, rootAt in histories do
				local roots = function(tau: number): (Vector3?, Vector3?, Vector3?)
					local tFrom, tTo = TouchMath.serverSweepTimes(traj, tau)
					local a, b, at = rootAt(tFrom), rootAt(tTo), rootAt(t)
					if not a or not b or not at then
						return nil, nil, nil
					end
					return a, b, at
				end
				local nHit = 0
				for k = -60, 40 do
					local tau = t - k * Config.Net.LateGraceStep
					local a, b = oldBack(tau, rootAt)
					local old = TouchMath.receiveSweepHit(a, b, ROOT, 1, Config.Net.HitTolerance)
					local new = TouchMath.lateReceiveHits(traj, tau, ROOT, 1, roots)
					expect.equal(new, old, `{name} tau -{k}: same hit`)
					nHit += if new then 1 else 0
				end
				expect.truthy(
					nHit > 0 and (name == "teleport" or nHit < 101),
					`{name}: the scan crosses the box edge ({nHit} hits)`
				)
				local wantLate = TouchMath.lateContactTime(t, traj.t0, 0.08, function(tau: number): boolean
					local a, b = oldBack(tau, rootAt)
					return TouchMath.receiveSweepHit(a, b, ROOT, 1, Config.Net.HitTolerance)
				end)
				local gotLate = TouchMath.lateReceiveContact(traj, t, traj.t0, 0.08, ROOT, 1, roots)
				expect.equal(gotLate, wantLate, `{name}: same contact`)
			end
		end
	)

	test(
		"R-169 row 4: wiring - send decision unchanged, prediction from lateReceivePredictAt, server shares it",
		function()
			local function strip(src: string): string
				return (string.gsub(src, "%-%-[^\n]*", ""))
			end
			local action = strip(fs.readFile("src/client/Controllers/ActionController.luau"))
			expect.truthy(
				string.find(
					action,
					"TouchMath.lateReceiveFire(last.t, releaseT, TouchMath.receiveLateGrace(false))",
					1,
					true
				) ~= nil,
				"send decision on last.t"
			)
			expect.truthy(
				string.find(
					action,
					"TouchMath.lateReceivePredictAt(drawnPath, last.t, releaseT, root.CFrame, hitboxMult())",
					1,
					true
				) ~= nil,
				"prediction point from the shared scan"
			)
			expect.truthy(
				string.find(action, "fireReceive(root, charge, lateAt, nil, predictAt)", 1, true) ~= nil,
				"fireReceive predicts at it"
			)
			expect.equal(
				string.find(action, "fireReceive(root, charge, lateAt, nil, last.t)", 1, true),
				nil,
				"mutation: predictAt = last.t"
			)
			expect.truthy(
				string.find(action, "no tolerant contact, predicting at the box exit", 1, true) ~= nil,
				"fallback line"
			)
			local touch = strip(fs.readFile("src/server/Services/TouchService.luau"))
			expect.truthy(
				string.find(touch, "TouchMath.lateReceiveContact(", 1, true) ~= nil,
				"server uses the shared scan"
			)
			expect.equal(string.find(touch, "bodySweepBack", 1, true), nil, "the old local segment is gone")
		end
	)
	test(
		"R-171 row 3 (step 2): the ordinary tolerant test at the release first; late scan only when it misses",
		function()
			Tune.resetAll()
			local traj = trial()
			local exit = exactExit(traj)
			local function row(after: number): (number, boolean, number, number?)
				local releaseT = exit + after
				local last = lastInsideAt(traj, 60, 0, releaseT) :: number
				local tau, found = TouchMath.lateReceivePredictAt(traj, last, releaseT, ROOT, 1)
				return releaseT, found, tau, serverTau(traj, releaseT)
			end
			-- the ordinary check hits up to ~0.042 s after the box on this path (not at 0.05: there the scan decides)
			for _, after in { 0.01, 0.034, 0.042 } do
				local releaseT, found, tau, server = row(after)
				expect.truthy(
					TouchMath.lateReceiveHits(traj, releaseT, ROOT, 1),
					`{after}: the server's ordinary check hits at the request time`
				)
				expect.truthy(found, `{after}: found`)
				expect.equal(
					tau,
					releaseT,
					`{after}: predicted at the release (the server's ordinary contact)`
				)
				expect.equal(server, releaseT, `{after}: server contact = the release`)
				-- mutation: skip the ordinary test (the late scan alone, R-169's point) -> one grid step earlier
				local scan = serverScanTau(traj, releaseT)
				expect.truthy(
					scan ~= nil and scan < releaseT,
					`{after}: the late scan alone finds an earlier tau`
				)
				local gap = passGap(pass(traj, scan :: number), pass(traj, releaseT))
				expect.truthy(gap > 0.4, `{after}: mutation (scan only) is off by {gap} studs`)
			end
			for _, after in { 0.05, 0.065 } do
				local releaseT, found, tau, server = row(after)
				expect.equal(
					TouchMath.lateReceiveHits(traj, releaseT, ROOT, 1),
					false,
					`{after}: the ordinary check misses`
				)
				expect.truthy(found, `{after}: found by the late scan`)
				expect.truthy(tau < releaseT, `{after}: tau before the release`)
				expect.equal(tau, server, `{after}: tau = the server's late-scan contact`)
				expect.equal(tau, serverScanTau(traj, releaseT), `{after}: = the scan`)
			end
		end
	)

	test("R-171 row 1: the request time keys the dedupe - one thump per accepted late receive", function()
		local played = FeedbackMath.newPlayed()
		local ME = 7
		local tau, lateAt = 100.95, 101.0
		FeedbackMath.remember(played, lateAt)
		expect.equal(
			FeedbackMath.shouldPlayTouch({ toucher = ME, requestTime = lateAt, kind = "Receive" }, ME, played),
			false,
			"the server's echo of our late receive does not play again"
		)
		-- mutation: remembered at tau (the pre-R-171 key) -> the echo plays a second thump
		local mutated = FeedbackMath.newPlayed()
		FeedbackMath.remember(mutated, tau)
		expect.equal(
			FeedbackMath.shouldPlayTouch(
				{ toucher = ME, requestTime = lateAt, kind = "Receive" },
				ME,
				mutated
			),
			true,
			"mutation: tau-keyed memory -> double thump"
		)
	end)

	test(
		"R-171 row 2: wiring - Predict keyed on the request time, drawn from tau; reject / answer match it",
		function()
			local function strip(src: string): string
				return (string.gsub(src, "%-%-[^\n]*", ""))
			end
			local action = strip(fs.readFile("src/client/Controllers/ActionController.luau"))
			expect.truthy(
				string.find(action, "predictTouch(predicted, payload.clientTime, payload.kind, at)", 1, true)
					~= nil,
				"fireReceive predicts with the request time + tau as startAt"
			)
			expect.equal(
				string.find(action, "predictTouch(predicted, at, payload.kind)", 1, true),
				nil,
				"mutation: keyed on tau"
			)
			expect.truthy(
				string.find(action, "BallRenderer:Predict(traj, clientTime, kind, startAt)", 1, true) ~= nil,
				"predictTouch passes both"
			)
			local renderer = strip(fs.readFile("src/client/Controllers/BallRenderer.luau"))
			expect.truthy(
				string.find(
					renderer,
					"pending = { clientTime = clientTime, startAt = startAt or clientTime, kind = kind",
					1,
					true
				) ~= nil,
				"pending keeps both times"
			)
			expect.truthy(
				string.find(
					renderer,
					"ContactFeedback:Predicted(kind, traj.p0, clientTime, traj.v0, incoming)",
					1,
					true
				) ~= nil,
				"feedback remembers the request time"
			)
			expect.truthy(
				string.find(renderer, "local isOurAnswer = payload.requestTime == p.clientTime", 1, true)
					~= nil,
				"answer matched on the request time"
			)
			expect.truthy(
				string.find(renderer, "payload.t0 < p.startAt - SAME_TIME_EPSILON", 1, true) ~= nil,
				"older-than-our-touch test on the drawn start"
			)
			expect.truthy(
				string.find(renderer, "if p and p.clientTime == payload.clientTime then", 1, true) ~= nil,
				"rejection matched on the request time"
			)
			-- the server echoes and rejects with the request's clientTime
			local touch = strip(fs.readFile("src/server/Services/TouchService.luau"))
			expect.truthy(string.find(touch, "requestTime", 1, true) ~= nil, "server echoes requestTime")
		end
	)
end
