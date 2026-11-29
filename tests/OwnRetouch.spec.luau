--!strict
-- R-086 (class L re-entrancy): a second set / receive / spike press 1–3 frames after our own touch was sent, accepted,
-- and faulted DoubleTouch: the human lost the point for one extra key press. Now TouchMath.ownRetouch (one rule for the
-- server and the client) refuses a Receive / Set / Spike / Feint / Dive by the live ball's own last toucher less than
-- Net.OwnRetouchGuard after that touch: the server answers own_touch (no AddTouch, no fault), the client drops the press
-- (logged, nothing sent / predicted / armed). Block is exempt (a touch after your own block is legal), and so are a Serve
-- on the own toss and any request on a live Toss / JumpToss / Block.
--
-- Rows:
--   * the pure table: same / other player x dt 0, 1, 3, 9 frames at 30 / 60 / 144 fps (class F) x kind, the exempt
--     kinds, the guard edge;
--   * a server row: TouchService.onTouchRequest's order (toss rule -> own_touch -> touch window -> set sweep -> Rules)
--     mirrored on the real helpers: two Set requests 1 / 2 / 3 frames apart at lag 0 -> the first is accepted, the
--     second is own_touch, the rally has no fault; with the guard 0 (the mutation) the same second request is
--     accepted by every other check and Rules faults it DoubleTouch;
--   * an InputSim-style client row: ActionController's release order (ownTouchDrop -> set box -> fire / arm) frame by
--     frame: F, then F again 1 / 2 / 3 frames later at 30 / 60 / 144 fps -> exactly one request, one prediction, the
--     second press dropped; with the guard 0 the second press fires (two requests) or arms.

local Config = require("../src/shared/Config")
local Rules = require("../src/shared/Rules")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local GUARD = Config.Net.OwnRetouchGuard
local ME = 101
local MATE = 102
local GUARDED = { "Receive", "Set", "Spike", "Feint", "Dive" }
local ROOT = CFrame.lookAt(Vector3.new(-6, 3, 0), Vector3.new(0, 3, 0))
local UP = Vector3.new(0, 1, 0) -- the human's "1": a tap set looking straight up stays near the hands longest

-- A teammate's pass that drops straight through the set box centre at `t1` (no drag).
local function passThroughBox(t1: number): Trajectory.Trajectory
	local cf = TouchMath.setBox(ROOT, 1)
	local fall = 0.5
	local p0 = cf.Position + Vector3.new(0, 0.5 * Config.Ball.Gravity * fall * fall, 0)
	return Trajectory.new(p0, Vector3.zero, t1 - fall)
end

type Live = { traj: Trajectory.Trajectory, kind: string?, toucher: number?, issuedAt: number }

-- TouchService.onTouchRequest -> set(), in its order, on the real helpers (the service itself needs Roblox).
local function serverSet(live: Live, rally: Rules.RallyState, t: number, guard: number?): string
	local toss = TouchMath.tossTouchReason(live.kind, live.toucher, ME, "Set")
	if toss then
		return toss
	end
	if TouchMath.ownRetouch(live.kind, live.toucher, ME, "Set", t, live.traj.t0, guard) then
		return "own_touch"
	end
	local window = TouchMath.touchWindowReason(t, live.traj.t0, live.traj.t0 + 5, live.issuedAt)
	if window then
		return window
	end
	local a, b = TouchMath.serverSweepSegment(live.traj, t)
	if not TouchMath.setSweepHit(a, b, ROOT, 1, Config.Net.HitTolerance) then
		return "out_of_range"
	end
	local ok, fault = Rules.applyTouch(rally, ME, "A", "Set", false)
	if not ok then
		return `fault {fault}`
	end
	live.traj = TouchMath.buildSet(live.traj, t, ROOT.LookVector, UP, false, 1, 0)
	live.kind = "Set"
	live.toucher = ME
	live.issuedAt = t -- lag 0: the worst case (any later issue time makes the second request stale anyway)
	return "ok"
end

type Drawn = { traj: Trajectory.Trajectory, kind: string?, toucher: number? }

-- ActionController.releaseSet's order: ownTouchDrop -> setBoxFraction (the drawn ball's move this frame, tol 0) ->
-- fireSet (send + BallRenderer:Predict) or arm.
local function clientSetPress(drawn: Drawn, prevT: number, t: number, guard: number?): string
	if TouchMath.ownRetouch(drawn.kind, drawn.toucher, ME, "Set", t, drawn.traj.t0, guard) then
		return "dropped"
	end
	local from = Trajectory.positionAt(drawn.traj, math.max(prevT, drawn.traj.t0))
	local to = Trajectory.positionAt(drawn.traj, t)
	if TouchMath.setSweepFraction(from, to, ROOT, 1, 0) == nil then
		return "armed"
	end
	drawn.traj = TouchMath.buildSet(drawn.traj, t, ROOT.LookVector, UP, false, 1, 0)
	drawn.kind = "Set"
	drawn.toucher = ME
	return "fired"
end

return function(test)
	test(
		"ownRetouch table: same / other player x dt 0, 1, 3, 9 frames at 30 / 60 / 144 fps x kind",
		function()
			expect.near(GUARD, 0.15, 1e-12, "Net.OwnRetouchGuard default")
			for _, fps in { 30, 60, 144 } do
				for _, n in { 0, 1, 3, 9 } do
					local dt = n / fps
					for _, kind in GUARDED do
						for _, who in { ME, MATE } do
							local got = TouchMath.ownRetouch("Set", ME, who, kind, dt, 0)
							local want = who == ME and dt < GUARD
							expect.equal(got, want, `{kind} by {who} {n} frames @ {fps} fps (dt {dt})`)
						end
					end
					-- exempt request kinds
					expect.equal(
						TouchMath.ownRetouch("Set", ME, ME, "Block", dt, 0),
						false,
						`Block exempt {n}@{fps}`
					)
					expect.equal(
						TouchMath.ownRetouch("Set", ME, ME, "Serve", dt, 0),
						false,
						`Serve exempt {n}@{fps}`
					)
					-- exempt live kinds: after our own block / toss, and no live ball
					for _, live in { "Block", "Toss", "JumpToss" } do
						expect.equal(
							TouchMath.ownRetouch(live, ME, ME, "Set", dt, 0),
							false,
							`live {live} {n}@{fps}`
						)
					end
					expect.equal(TouchMath.ownRetouch(nil, ME, ME, "Set", dt, 0), false, "no live ball")
					expect.equal(
						TouchMath.ownRetouch("Set", nil, ME, "Set", dt, 0),
						false,
						"no toucher (a launch)"
					)
				end
			end
			-- the edges, at a realistic t0: inside the guard -> refused; at / after it -> a real re-touch (DoubleTouch).
			local t0 = 123.456
			expect.equal(
				TouchMath.ownRetouch("Receive", ME, ME, "Set", t0 + GUARD - 1e-3, t0),
				true,
				"just inside"
			)
			expect.equal(
				TouchMath.ownRetouch("Receive", ME, ME, "Set", t0 + GUARD + 1e-3, t0),
				false,
				"just after"
			)
			expect.equal(
				TouchMath.ownRetouch("Receive", ME, ME, "Set", t0 - 1e-3, t0),
				false,
				"before t0 (stale's job)"
			)
			expect.equal(TouchMath.ownRetouch("Set", ME, ME, "Set", t0 + 0.01, t0, 0), false, "guard 0 = off")
		end
	)

	test(
		"server row: two Set requests 1 / 2 / 3 frames apart -> ok then own_touch, no fault; guard 0 -> DoubleTouch",
		function()
			for _, n in { 1, 2, 3 } do
				for _, g in { -1, 0 } do
					local guard: number? = if g < 0 then nil else g -- -1 = the default (a nil entry would end the list)
					local t1 = 50
					local live: Live =
						{ traj = passThroughBox(t1), kind = "Receive", toucher = MATE, issuedAt = t1 - 0.5 }
					local rally = Rules.newRally("B")
					local okPass = Rules.applyTouch(rally, MATE, "A", "Receive", false)
					expect.truthy(okPass, "the teammate's pass")
					expect.equal(serverSet(live, rally, t1, guard), "ok", `first set accepted ({n})`)
					local second = serverSet(live, rally, t1 + n / 60, guard)
					if guard == nil then
						expect.equal(second, "own_touch", `second set {n} frames later -> own_touch`)
						expect.equal(rally.touches, 2, "pass + one set")
						expect.equal(rally.lastToucher, ME, "we set last")
					else
						-- the mutation: every other check passes (the review's finding), and Rules faults it
						expect.equal(
							second,
							"fault DoubleTouch",
							`guard 0: second set {n} frames later faults`
						)
					end
				end
			end
		end
	)

	test(
		"client row: F, then F again 1 / 2 / 3 frames later at 30 / 60 / 144 fps -> one request, one prediction",
		function()
			local firedWithoutGuard = 0
			for _, fps in { 30, 60, 144 } do
				for _, n in { 1, 2, 3 } do
					for _, g in { -1, 0 } do
						local guard: number? = if g < 0 then nil else g -- -1 = the default (a nil entry would end the list)
						local t1 = 50
						local drawn: Drawn = { traj = passThroughBox(t1), kind = "Receive", toucher = MATE }
						local dt = 1 / fps
						local results = {}
						-- frame 0 = the frame the pass enters the box; the presses are on frames 0 and n
						local fires, drops = 0, 0
						for f = 0, n do
							if f == 0 or f == n then
								local r = clientSetPress(drawn, t1 + (f - 1) * dt, t1 + f * dt, guard)
								table.insert(results, r)
								if r == "fired" then
									fires += 1
								elseif r == "dropped" then
									drops += 1
								end
							end
						end
						local tag = `{n} frames @ {fps} fps`
						expect.equal(results[1], "fired", `first press fires ({tag})`)
						if guard == nil then
							expect.equal(fires, 1, `one request + prediction ({tag})`)
							expect.equal(drops, 1, `second press dropped ({tag})`)
						else
							expect.equal(drops, 0, `guard 0: nothing dropped ({tag})`)
							expect.truthy(
								results[2] == "fired" or results[2] == "armed",
								`guard 0: sent or armed ({tag})`
							)
							if results[2] == "fired" then
								firedWithoutGuard += 1
							end
						end
					end
				end
			end
			-- the review's case is real on this tree: without the guard the tap set is still in the box and fires again
			expect.truthy(
				firedWithoutGuard >= 6,
				`guard 0 re-fires in most rows (got {firedWithoutGuard} / 9)`
			)
		end
	)
end
