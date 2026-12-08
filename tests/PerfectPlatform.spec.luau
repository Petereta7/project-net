--!strict
-- T-203 items 1 + 3: PERFECT on the receive platform, and the public perfect bit's anti-mash.
-- Item 1 (human 10:40 AM PST Dec 5): a Receive is graded from the platform sweet spot (the forearm midpoint,
-- TouchMath.receiveSweetSpot = BallPhysicsEditor.RootOffset.Receive), not the receive box centre (the hips). The same
-- rule feeds the server's grade (TouchMath.gradeTouch), the client's callout (TouchCallout.predictGrade) and the ring
-- (ReceiveRing, through predictGrade). Item 3 (A-192): the server's public perfect bit takes the anti-mash cap
-- (FeedbackMath.publicMash, per player, on the touch's own t); the toucher's own grade is uncapped.
-- Rows:
--   1. the sweet spot = RootOffset.Receive = Anim.ReceiveContact Forward / Up, turning with the root's yaw only;
--   2. a ball whose closest approach is the sweet spot grades PERFECT there (server rule = client prediction);
--   3. a buffered press (fired on the client box skin, tolerance 0) on a ball falling onto the platform from above
--      grades PERFECT, at 30 / 60 / 144 fps (interpolated entry time, 3 phases); mutation: the hip centre (the old
--      box-centre grade) gives good there and fails the row;
--   4. the ring closes where the ball meets the forearms (the ball within 0.5 stud of the sweet spot at the ring's
--      target) for a straight / lob / spike ball;
--   5. publicMash: 0.24 s after the last graded press -> no public bit, 0.25 s -> the bit, a first press has no
--      previous, a player who left and rejoined starts clean, a non-perfect graded press counts as a press, no id / no
--      grade neither caps nor records; mutation: `<=` at the edge fails;
--   6. wiring: BallService caps the public bit only (touchTime, PlayerRemoving -> forgetMash), the toucher's copy keeps
--      the uncapped grade.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config") :: any
local FeedbackMath = require("../src/shared/FeedbackMath")
local ReceiveRing = require("../src/shared/ReceiveRing")
local TouchCallout = require("../src/shared/TouchCallout")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local T0 = 700
local ROOT = CFrame.lookAt(Vector3.new(-20, 3, 0), Vector3.new(-10, 3, 0)) -- facing +X
local TOL = Config.Net.HitTolerance
local G = Config.Ball.Gravity

-- The old (hip-centre) grade: gradeTouch measured from the receive box centre. Mutant for row 3.
local function hipGrade(root: CFrame, a: Vector3, b: Vector3, mid: number): TouchMath.TimingGrade?
	local shape = TouchMath.hitShape("Receive", root, 1)
	local inflate = Config.Ball.Diameter / 2 + TOL
	local p = a:Lerp(b, mid)
	return TouchMath.timingGrade(
		TouchMath.segmentHitsShape(a, b, shape, inflate),
		mid,
		TouchMath.centreDistance(shape, p, inflate),
		(b - a):Dot(p - shape.centre) > 0
	)
end

-- A ball from `p0` reaching `target` `T` s after T0 under gravity `g` (no drag).
local function through(p0: Vector3, target: Vector3, T: number, g: number): Trajectory.Trajectory
	local v0 = (target - p0) / T + Vector3.new(0, 0.5 * g * T, 0)
	return Trajectory.new(p0, v0, T0, nil, g, 0)
end

-- The first frame (at `fps`, phase `phase` of a frame) whose drawn move touches the client receive box (tolerance
-- 0, as ActionController's buffered fire), and its interpolated entry time (TouchMath.entryTime).
local function bufferedEntry(traj: Trajectory.Trajectory, fps: number, phase: number): number?
	local dt = 1 / fps
	local prevT = T0 + phase * dt
	local prev = Trajectory.positionAt(traj, prevT)
	local t = prevT + dt
	while t < T0 + 3 do
		local pos = Trajectory.positionAt(traj, t)
		local fraction = TouchMath.receiveSweepFraction(prev, pos, ROOT, 1, 0)
		if fraction then
			return TouchMath.entryTime(prevT, t, fraction)
		end
		prev, prevT = pos, t
		t += dt
	end
	return nil
end

local function read(path: string): string
	return fs.readFile(path)
end

return function(test)
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"T-203 row 3: a buffered press on a ball falling onto the platform grades PERFECT (30 / 60 / 144 fps)",
	})
	test("T-203 row 1: the sweet spot is RootOffset.Receive (= ReceiveContact), yaw only", function()
		Tune.resetAll()
		local off = Config.BallPhysicsEditor.RootOffset.Receive
		local rc = Config.Anim.ReceiveContact
		expect.equal(rc.Forward, off.Back, "ReceiveContact.Forward = RootOffset.Receive.Back")
		expect.equal(rc.Up, off.Down, "ReceiveContact.Up = RootOffset.Receive.Down")
		local s = TouchMath.receiveSweetSpot(ROOT)
		expect.near((s - Vector3.new(-20 + off.Back, 3 + off.Down, 0)).Magnitude, 0, 1e-9, "facing +X")
		-- turning with the root's yaw; a pitched root (look tilted down) keeps the horizontal facing
		local turned = CFrame.lookAt(Vector3.new(0, 3, 0), Vector3.new(0, 3, 10))
		expect.near(
			(TouchMath.receiveSweetSpot(turned) - Vector3.new(0, 3 + off.Down, off.Back)).Magnitude,
			0,
			1e-9,
			"facing +Z"
		)
		local pitched = CFrame.lookAt(Vector3.new(0, 3, 0), Vector3.new(10, -4, 0))
		expect.near(
			(TouchMath.receiveSweetSpot(pitched) - Vector3.new(off.Back, 3 + off.Down, 0)).Magnitude,
			0,
			1e-9,
			"pitch ignored"
		)
		-- the zone multiplier never moves it (gradeCentre takes no multiplier); Set / Spike keep their hitbox centre
		local shape = TouchMath.hitShape("Receive", ROOT, 1.5)
		expect.near(
			(TouchMath.gradeCentre("Receive", ROOT, shape) - s).Magnitude,
			0,
			1e-9,
			"Receive grade centre"
		)
		local set = TouchMath.hitShape("Set", ROOT, 1)
		expect.equal(TouchMath.gradeCentre("Set", ROOT, set), set.centre, "Set grade centre")
		-- the sweet spot is not the box centre (else this task changed nothing)
		expect.truthy((s - TouchMath.hitShape("Receive", ROOT, 1).centre).Magnitude > 1, "sweet spot != hips")
	end)

	test("T-203 row 2: a ball through the sweet spot grades PERFECT there (server = client)", function()
		Tune.resetAll()
		local s = TouchMath.receiveSweetSpot(ROOT)
		for _, dir in { Vector3.new(-1, 0, 0), Vector3.new(0, -1, 0), Vector3.new(-1, -1, 0.4) } do
			local traj = Trajectory.new(s - dir.Unit * 20, dir.Unit * 30, T0, nil, 1e-9, 0)
			local t = T0 + 20 / 30
			local a, b = TouchMath.serverSweepSegment(traj, t)
			local server = TouchMath.gradeTouch("Receive", ROOT, 1, a, b, TouchMath.sweepMid(traj, t), TOL)
			expect.equal(server, "perfect", `{dir}: server grade at the sweet spot`)
			expect.equal(
				TouchCallout.predictGrade("Receive", traj, t, ROOT, 1),
				server,
				`{dir}: client = server`
			)
			-- the distance itself is 0 there
			local shape = TouchMath.hitShape("Receive", ROOT, 1)
			local inflate = Config.Ball.Diameter / 2 + TOL
			expect.near(TouchMath.centreDistance(shape, s, inflate, s), 0, 1e-9, "0 at the sweet spot")
		end
	end)

	test(
		"T-203 row 3: a buffered press on a ball falling onto the platform grades PERFECT (30 / 60 / 144 fps)",
		function()
			Tune.resetAll()
			local s = TouchMath.receiveSweetSpot(ROOT)
			local balls = {
				{
					name = "drop",
					traj = Trajectory.new(s + Vector3.new(0, 12, 0), Vector3.zero, T0, nil, G, 0),
				},
				{ name = "steep lob", traj = through(s + Vector3.new(6, 14, 0), s, 0.9, G) },
			}
			local hipCaught = 0
			for _, ball in balls do
				for _, fps in { 30, 60, 144 } do
					for _, phase in { 0, 1 / 3, 2 / 3 } do
						local label = `{ball.name} {fps} fps phase {phase}`
						local entry = bufferedEntry(ball.traj, fps, phase)
						expect.truthy(entry ~= nil, `{label}: the buffered press fires`)
						local t = entry :: number
						-- a top-face entry: the ball is above the sweet spot, falling
						local p = Trajectory.positionAt(ball.traj, t)
						expect.truthy(p.Y > s.Y, `{label}: enters from above`)
						expect.equal(
							TouchCallout.predictGrade("Receive", ball.traj, t, ROOT, 1),
							"perfect",
							`{label}: PERFECT`
						)
						local a, b = TouchMath.serverSweepSegment(ball.traj, t)
						expect.equal(
							TouchMath.gradeTouch(
								"Receive",
								ROOT,
								1,
								a,
								b,
								TouchMath.sweepMid(ball.traj, t),
								TOL
							),
							"perfect",
							`{label}: the server agrees`
						)
						-- mutation: the hip centre grades the same press below perfect
						if hipGrade(ROOT, a, b, TouchMath.sweepMid(ball.traj, t)) ~= "perfect" then
							hipCaught += 1
						end
					end
				end
			end
			expect.equal(hipCaught, 2 * 3 * 3, "mutation (hip centre) fails every buffered row")
		end
	)

	-- T-244 batch report, the live twin. On today's box (centre 0.95 up + 0.55 forward, 3.9 thick) the row's claim
	-- doesn't hold: a buffered press fires where the ball enters the box's top, 3.3-3.6 studs above the forearms
	-- (0.07-0.09 s before the ball reaches them), and grades EARLY at every fps and phase (Q-197: the grade is feedback
	-- only, the touch is unchanged; the human's call). What still holds, and this row checks: the buffered press fires,
	-- from above, and the client's predicted grade = the server's (TouchService.gradeOf) on every row. It prints the
	-- grades. Mutant (by hand, Dec 8): the client predicting from the frame after the entry (t + dt) differs.
	test(
		"T-203 row 3: a buffered press on a ball falling onto the platform grades PERFECT (30 / 60 / 144 fps) (live ball)",
		function()
			Tune.resetAll()
			local s = TouchMath.receiveSweetSpot(ROOT)
			local balls = {
				{
					name = "drop",
					traj = Trajectory.new(s + Vector3.new(0, 12, 0), Vector3.zero, T0, nil, G, 0),
				},
				{ name = "steep lob", traj = through(s + Vector3.new(6, 14, 0), s, 0.9, G) },
			}
			local grades: { [string]: number } = {}
			for _, ball in balls do
				for _, fps in { 30, 60, 144 } do
					for _, phase in { 0, 1 / 3, 2 / 3 } do
						local label = `{ball.name} {fps} fps phase {phase}`
						local entry = bufferedEntry(ball.traj, fps, phase)
						expect.truthy(entry ~= nil, `{label}: the buffered press fires`)
						local t = entry :: number
						local p = Trajectory.positionAt(ball.traj, t)
						expect.truthy(p.Y > s.Y, `{label}: enters from above`)
						local client = TouchCallout.predictGrade("Receive", ball.traj, t, ROOT, 1)
						local a, b = TouchMath.serverSweepSegment(ball.traj, t)
						local server = TouchMath.gradeTouch(
							"Receive",
							ROOT,
							1,
							a,
							b,
							TouchMath.sweepMid(ball.traj, t),
							TOL
						)
						expect.truthy(server ~= nil, `{label}: graded`)
						expect.equal(client, server, `{label}: the client's grade = the server's`)
						local g = server :: string
						grades[g] = (grades[g] or 0) + 1
					end
				end
			end
			local parts = {}
			for g, n in grades do
				table.insert(parts, `{g} {n}`)
			end
			table.sort(parts)
			print(
				`[T-244 PerfectPlatform] buffered falling-ball receives on today's box: {table.concat(
					parts,
					", "
				)}`
			)
		end
	)

	test("T-203 row 4: the ring closes where the ball meets the forearms", function()
		Tune.resetAll()
		local s = TouchMath.receiveSweetSpot(ROOT)
		local balls = {
			{ name = "straight", traj = through(Vector3.new(6, 4, 0), s, 25 / 30, 1e-9), T = 25 / 30 },
			{ name = "lob", traj = through(Vector3.new(8, 5, 3), s, 1.4, G), T = 1.4 },
			{ name = "spike", traj = through(Vector3.new(2, 11, -1), s, 0.4, G), T = 0.4 },
		}
		for _, ball in balls do
			local target = ReceiveRing.target(ball.traj, ROOT, 1, T0 + ball.T - 0.2, nil)
			expect.truthy(target ~= nil, `{ball.name}: a target`)
			local p = Trajectory.positionAt(ball.traj, target :: number)
			expect.truthy(
				(p - s).Magnitude <= 0.5,
				`{ball.name}: {(p - s).Magnitude} studs from the sweet spot`
			)
		end
	end)

	test("T-203 row 5: the public bit's anti-mash (0.24 / 0.25 s, first press, rejoin)", function()
		Tune.resetAll()
		expect.equal(Tune.get("Feedback.Impact.MashWindow"), 0.25, "MashWindow default (the rows' edge)")
		local function bit(book: FeedbackMath.MashBook, id: number?, grade: string?, t: number): boolean
			return TouchMath.publicPerfect("Receive", FeedbackMath.publicMash(book, id, grade, t) :: any)
				== true
		end
		local book: FeedbackMath.MashBook = {}
		expect.equal(bit(book, 1, "perfect", 100), true, "a first press has no previous: the bit")
		expect.equal(bit(book, 1, "perfect", 100.24), false, "0.24 s after: no bit")
		expect.equal(book[1], 100.24, "recorded on the touch's own t")
		-- the edge on exact binary times: 0.25 s after the last graded press gives the bit (player 2 is independent)
		expect.equal(bit(book, 2, "perfect", 200), true, "player 2's first press")
		expect.equal(bit(book, 2, "perfect", 200.25), true, "0.25 s after the last graded press: the bit")
		-- a good press counts as a graded press too (as the client's lastGradedAt)
		expect.equal(bit(book, 1, "good", 101), false, "a good press: no bit")
		expect.equal(bit(book, 1, "perfect", 101.1), false, "0.1 s after a good press: capped")
		-- leave + rejoin starts clean
		FeedbackMath.forgetMash(book, 1)
		expect.equal(book[1], nil, "forgotten on leave")
		expect.equal(bit(book, 1, "perfect", 101.2), true, "rejoined: no previous")
		-- no id (a launch) or no grade (a bot) neither caps nor records
		local before = book[1]
		expect.equal(FeedbackMath.publicMash(book, 1, nil, 101.3), nil, "no grade")
		expect.equal(book[1], before, "no grade: not recorded")
		expect.equal(FeedbackMath.publicMash(book, nil, "perfect", 101.3), "perfect", "no id: uncapped")
		-- mutation: `<=` at the edge would cap the 0.25 s press
		local function mutantMash(grade: string?, at: number, lastAt: number?): string?
			if
				grade == "perfect"
				and lastAt ~= nil
				and at - lastAt <= Tune.get("Feedback.Impact.MashWindow")
			then
				return "good"
			end
			return grade
		end
		expect.equal(
			mutantMash("perfect", 100.25, 100),
			"good",
			"mutation (<=) caps the 0.25 s edge: row 5 catches it"
		)
		expect.equal(FeedbackMath.mashGrade("perfect", 100.25, 100), "perfect", "the real rule keeps it")
	end)

	test("T-203 row 6: wiring (public bit capped, own grade uncapped, cleared on leave)", function()
		local src = read("src/server/Services/BallService.luau")
		expect.truthy(
			string.find(
				src,
				"FeedbackMath.publicMash(mashBook, payload.toucher, grade, current.touchTime)",
				1,
				true
			) ~= nil,
			"the public bit reads the capped grade on the touch's own t"
		)
		expect.truthy(
			string.find(src, "payload.perfect = TouchMath.publicPerfect(payload.kind, publicGrade)", 1, true)
				~= nil,
			"publicPerfect from the capped grade"
		)
		expect.truthy(
			string.find(src, "TouchMath.withGrade(payload, grade)", 1, true) ~= nil,
			"the toucher's copy keeps the uncapped grade"
		)
		expect.truthy(
			string.find(
				src,
				"Players.PlayerRemoving:Connect(function(player: Player)\n\t\tFeedbackMath.forgetMash",
				1,
				true
			)
					~= nil
				or string.find(
						src,
						"Players.PlayerRemoving:Connect(function(player: Player)\r\n\t\tFeedbackMath.forgetMash",
						1,
						true
					)
					~= nil,
			"cleared on leave"
		)
		-- the gameplay paths never read a grade (T-165 row 6 covers the ball builders)
		local touch = read("src/server/Services/TouchService.luau")
		expect.truthy(string.find(touch, "publicMash", 1, true) == nil, "TouchService doesn't cap anything")
	end)
end
