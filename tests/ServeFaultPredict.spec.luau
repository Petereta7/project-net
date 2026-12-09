--!strict
-- R-168: a foot-fault serve is predicted as the server's fault, not as a full serve. Before it predicts a serve hit the
-- client runs the server's rule (TouchMath.serveFootFault: the floater's root X behind the baseline, the jump serve's
-- last grounded X via carryGroundedX + jumpServeFootFault) and on a fault draws the toss dropping where it is
-- (TouchMath.servePrediction -> BallSim.faultDrop at clientTime), with a "Foot fault" toast; the touch is still sent.
-- The server drops at the hit's judged time and echoes requestTime (ServeService:Fault `at` / `requestTime`), so the
-- prediction reconciles as our own answer with no correction.
--
-- Rows: (1) decision table (behind / on / inside the line, both sides, never grounded, non-serve kinds); (2) the jump
-- serve's take-off at -3 ... +3 frames around the baseline crossing at 30 / 60 / 144 fps: client and server carry the
-- same grounded X, fault iff the last grounded frame is inside; (3) servePrediction: inside -> the drop (from rest at
-- clientTime, Toss feel), behind -> hit, past landing -> fault with no drop, a non-serve path -> hit; (4) the reconcile
-- row: a drop from the judged time = the client's (0 stud), the old drop from the server's receipt is > 0.5 stud
-- off at one frame / 0.05 s / 0.1 s; (5) source rows (ActionController, BallRenderer, ServeService, TouchService).

local fs = require("@lune/fs")

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local T0 = 1000
local FPS = { 30, 60, 144 }

-- A floater toss on side A from a root at x: TouchMath.buildToss-like (straight up, Toss feel), apex 4 above.
local function floaterToss(x: number): Trajectory.Trajectory
	local g, k = BallSim.feelFor("Toss")
	local p0 = Vector3.new(x, 4.5, 0)
	local vy = math.sqrt(2 * g * Config.Serve.FloaterTossHeight)
	return Trajectory.new(p0, Vector3.new(0, vy, 0), T0, nil, g, k)
end

-- The time the toss falls back through height y (after its apex).
local function downThrough(traj: Trajectory.Trajectory, y: number): number
	return Trajectory.timeAtHeight(traj, y) :: number
end

return function(test: (string, () -> ()) -> ())
	test = require("./BallTime1")(test, {
		"reconcile: the drop from the judged time matches; the old drop from the receipt is > 0.5 stud off",
	})
	local half = Court.halfLength()

	test(
		"decision table: behind / on / inside the line, both sides, never grounded, non-serve kinds",
		function()
			local rows: { { any } } = {
				-- floater: the root X at the hit
				{ "Toss", -(half + 1), nil, "A", nil },
				{ "Toss", -half, nil, "A", nil }, -- on the line counts as behind (Court.behindBaseline)
				{ "Toss", -(half - 0.01), nil, "A", "foot_fault" },
				{ "Toss", -50, nil, "A", "foot_fault" }, -- the review's Studio row (x -50)
				{ "Toss", 1, nil, "A", "foot_fault" }, -- the other half
				{ "Toss", half + 1, nil, "B", nil },
				{ "Toss", half - 0.01, nil, "B", "foot_fault" },
				-- jump serve: the last grounded X decides, the root X at the hit does not
				{ "JumpToss", -50, -(half + 0.5), "A", nil },
				{ "JumpToss", -(half + 2), -(half - 0.5), "A", "foot_fault" },
				{ "JumpToss", -50, nil, "A", "foot_fault" }, -- never seen grounded
				{ "JumpToss", 50, half + 0.5, "B", nil },
				-- not a serve: never a foot fault
				{ "Set", -50, nil, "A", nil },
				{ "Spike", -50, nil, "A", nil },
				{ nil, -50, nil, "A", nil },
			}
			for i, r in rows do
				local got = TouchMath.serveFootFault(r[1], r[2], r[3], r[4] :: Court.Side)
				expect.equal(got, r[5], `row {i}: {r[1]} root {r[2]} grounded {r[3]} side {r[4]}`)
				if r[1] == "JumpToss" then
					expect.equal(
						got,
						TouchMath.jumpServeFootFault(r[3], r[4]),
						`row {i}: the server's jump rule`
					)
				elseif r[1] == "Toss" then
					expect.equal(
						got == nil,
						Court.behindBaseline(r[2], r[4]),
						`row {i}: the server's floater rule`
					)
				end
			end
		end
	)

	test("jump serve take-off at -3 ... +3 frames around the baseline crossing (30 / 60 / 144)", function()
		local speed = Config.Movement.SprintSpeed
		for _, fps in FPS do
			local step = speed / fps
			local c = 20 -- frame c is the first one inside the court; frame c - 1 is behind the line
			local function xAt(f: number): number
				return -half + (f - c + 0.5) * step
			end
			expect.truthy(
				Court.behindBaseline(xAt(c - 1), "A") and not Court.behindBaseline(xAt(c), "A"),
				"setup"
			)
			for d = -3, 3 do
				local takeoff = c + d -- the first airborne frame
				local client: number? = nil
				local server: number? = nil
				for f = 0, takeoff + 6 do -- the hit comes 6 frames after the take-off
					local air = f >= takeoff
					client = TouchMath.carryGroundedX(client, xAt(f), air)
					server = TouchMath.carryGroundedX(server, xAt(f), air)
				end
				expect.equal(
					client,
					xAt(takeoff - 1),
					`{fps} fps d {d}: last grounded = the frame before take-off`
				)
				local want = if takeoff - 1 >= c then "foot_fault" else nil
				local got = TouchMath.serveFootFault("JumpToss", xAt(takeoff + 6), client, "A")
				expect.equal(got, want, `{fps} fps take-off at d {d}`)
				expect.equal(
					got,
					TouchMath.jumpServeFootFault(server, "A"),
					`{fps} fps d {d}: same as the server`
				)
			end
		end
	end)

	test(
		"servePrediction: inside -> the drop at clientTime, behind -> hit, past landing -> no drop",
		function()
			local toss = floaterToss(-50)
			local plan = BallSim.plan(toss)
			local tc = downThrough(toss, 5.5)
			local inside = TouchMath.servePrediction(toss, plan.landTime, tc, "Toss", -50, nil)
			expect.equal(inside.kind, "fault", "inside: fault")
			local drop = (inside :: any).drop :: Trajectory.Trajectory
			expect.truthy(drop ~= nil, "inside: a drop")
			expect.vecNear(drop.p0, Trajectory.positionAt(toss, tc), 1e-9, "drop starts where the toss is")
			expect.vecNear(drop.v0, Vector3.zero, 0, "from rest")
			expect.near(drop.t0, tc, 0, "at clientTime")
			expect.near(drop.gravity, toss.gravity, 0, "Toss gravity")
			local want = BallSim.dropAt(toss, tc)
			expect.vecNear(
				Trajectory.positionAt(drop, tc + 0.3),
				Trajectory.positionAt(want, tc + 0.3),
				1e-9,
				"= dropAt"
			)

			local behind = floaterToss(-(half + 1))
			local tb = downThrough(behind, 5.5)
			expect.equal(
				TouchMath.servePrediction(behind, BallSim.plan(behind).landTime, tb, "Toss", -(half + 1), nil).kind,
				"hit",
				"behind: the serve is predicted as before"
			)

			local late = TouchMath.servePrediction(toss, plan.landTime, plan.landTime, "Toss", -50, nil)
			expect.equal(late.kind, "fault", "at landing: still a fault")
			expect.equal(
				(late :: any).drop,
				nil,
				"at landing: no drop (the server leaves the toss alone, R-122)"
			)

			local jump = TouchMath.servePrediction(toss, plan.landTime, tc, "JumpToss", -50, -55)
			expect.equal(jump.kind, "fault", "jump serve from inside: fault")
			expect.truthy((jump :: any).drop ~= nil, "jump serve from inside: a drop")
			expect.equal(
				TouchMath.servePrediction(toss, plan.landTime, tc, "JumpToss", -50, -(half + 1)).kind,
				"hit",
				"jump serve taken off behind: hit"
			)
			expect.equal(
				TouchMath.servePrediction(toss, plan.landTime, tc, "Set", -50, nil).kind,
				"hit",
				"not a serve"
			)
		end
	)

	test(
		"reconcile: the drop from the judged time matches; the old drop from the receipt is > 0.5 stud off",
		function()
			local toss = floaterToss(-50)
			local landTime = BallSim.plan(toss).landTime
			local tc = downThrough(toss, 5.5)
			local predicted = (TouchMath.servePrediction(toss, landTime, tc, "Toss", -50, nil) :: any).drop
			for _, delay in { 1 / 30, 0.05, 0.1 } do
				local receipt = tc + delay -- one way to the server
				local reply = receipt + delay -- and back: when the client compares
				local judged =
					BallSim.faultDrop(toss, landTime, math.min(tc, receipt)) :: Trajectory.Trajectory
				local old = BallSim.faultDrop(toss, landTime, receipt) :: Trajectory.Trajectory
				local now = Trajectory.positionAt(predicted, reply)
				expect.near(
					(Trajectory.positionAt(judged, reply) - now).Magnitude,
					0,
					1e-9,
					`judged drop at {delay}`
				)
				local oldError = (Trajectory.positionAt(old, reply) - now).Magnitude
				expect.truthy(oldError > 0.5, `old drop at {delay}: {oldError} > 0.5`)
			end
		end
	)

	test(
		"source rows: the client checks before predicting; the server drops at t and echoes requestTime",
		function()
			local ac = fs.readFile("src/client/Controllers/ActionController.luau")
			local function body(s: string, header: string): string
				local a = assert(string.find(s, header, 1, true), header)
				local b = assert(string.find(s, "\nend\n", a, true), header)
				return string.sub(s, a, b)
			end
			local serve = body(ac, "local function fireServe(")
			local a = assert(
				string.find(serve, "predictServeFault(root, old, clientTime)", 1, true),
				"fireServe checks"
			)
			local b = assert(string.find(serve, "TouchMath.buildServe", 1, true), "fireServe builds")
			expect.truthy(a < b, "fireServe: the fault check guards the serve prediction")
			local spike = body(ac, "local function fireSpike(")
			local c = assert(
				string.find(spike, "predictServeFault(root, old, payload.clientTime)", 1, true),
				"fireSpike"
			)
			local d = assert(string.find(spike, "TouchMath.buildSpike", 1, true), "fireSpike builds")
			expect.truthy(c < d, "fireSpike: the fault check guards the spike prediction")
			expect.truthy(
				string.find(spike, "and not fault then", 1, true) ~= nil,
				"fireSpike: no spike path on a fault"
			)
			local helper = body(ac, "local function predictServeFault(")
			expect.truthy(
				string.find(helper, "TouchMath.servePrediction(", 1, true) ~= nil,
				"helper: the pure plan"
			)
			expect.truthy(
				string.find(helper, "BallRenderer:PredictFaultDrop(", 1, true) ~= nil,
				"helper: draws the drop"
			)
			expect.truthy(
				string.find(helper, 'Toast.show("Foot fault")', 1, true) ~= nil,
				"helper: the toast"
			)
			expect.truthy(
				string.find(helper, "IsPractice()", 1, true) ~= nil,
				"helper: never on the practice ball"
			)
			local stepBuffers = body(ac, "local function stepBuffers(")
			expect.truthy(
				string.find(stepBuffers, "lastGroundedX = TouchMath.carryGroundedX(", 1, true) ~= nil
					and string.find(stepBuffers, "TouchMath.airborneState(", 1, true) ~= nil,
				"every frame carries the grounded X (R-245: on airborneState)"
			)

			local br = fs.readFile("src/client/Controllers/BallRenderer.luau")
			local fd = body(br, "function BallRenderer:PredictFaultDrop(")
			expect.truthy(
				string.find(fd, 'newTrack(traj, "Toss", nil)', 1, true) ~= nil,
				"drop: kind Toss, no toucher"
			)
			expect.truthy(string.find(fd, "ContactFeedback", 1, true) == nil, "drop: no contact feedback")

			local ss = fs.readFile("src/server/Services/ServeService.luau")
			local fault = body(ss, "function ServeService:Fault(")
			expect.truthy(
				string.find(fault, "math.min(at, now())", 1, true) ~= nil,
				"server: drops at the judged time"
			)
			expect.truthy(
				string.find(
					fault,
					'SetTrajectory(drop, "Toss", nil, if at then requestTime else nil)',
					1,
					true
				) ~= nil,
				"server: echoes requestTime"
			)
			local ts = fs.readFile("src/server/Services/TouchService.luau")
			local sites, passing = 0, 0
			for at in string.gmatch(ts, "()ServeService:Fault%(") do
				sites += 1
				if string.find(string.sub(ts, at, at + 220), "t,%s*request%.clientTime%s*%)") then
					passing += 1
				end
			end
			expect.equal(sites, 2, "two foot-fault sites")
			expect.equal(passing, 2, "both foot-fault sites pass t and request.clientTime")
		end
	)
end
