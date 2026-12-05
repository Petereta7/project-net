--!strict
-- T-165 part 1: the touch timing grade (early / good / perfect / late), feedback only, sent to the toucher alone.
-- TouchMath.timingGrade classifies from the hitbox-sweep fraction at contact (ball still outside the box at the press =
-- early) and the ball's distance from the hitbox centre (Feedback.Grade.PerfectCentre / GoodCentre bands; outside the
-- good band the ball's direction decides early / late). TouchMath.gradeTouch feeds it from the server's own sweep.
-- Rows:
--   1. the pure table (nil fraction, fraction > mid, each band, both directions, the band edges inclusive);
--   2. centreDistance: 0 at the centre, 1 on every box face and on the sphere's surface (inflate included);
--   3. a ball pressed at every 1/240 s across its pass through the Receive box / Set box / Spike sphere (straight
--      lines through the centre, from the front, from above, diagonal): graded iff the server's own hit test accepts
--      (same shape, inflate, Net.HitTolerance), the runs read early -> good -> perfect -> good -> late, and the press
--      at the closest approach is perfect; at 30 / 60 / 144 fps press grids the grade at a given time is the same;
--   4. the bands are live Tune values (PerfectCentre 0.05 shrinks the perfect run; GoodCentre 1.5 still grades a ball
--      outside the box at the press early, through the fraction);
--   5. sweepMid (0.5, clamped at t0) and withGrade (the toucher's copy has it, the shared payload never does);
--   6. the wiring: TouchService grades Receive (late grace = late) / Set / Spike + Feint on the accepted sweep, players
--      only, and passes it to SetTrajectory; BallService sends it on the toucher's copy only, the recorder gets the
--      shared payload; no ball builder reads a grade (hash unchanged);
--   mutations: direction flipped (row 3's order catches it), the fraction rule dropped (row 4 catches it), withGrade
--   writing the shared payload (row 5 catches it).

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local T0 = 500
local ROOT = CFrame.lookAt(Vector3.new(-20, 3, 0), Vector3.new(-10, 3, 0)) -- facing +X
local SPEED = 30 -- studs/s along the line
local LEAD = 20 -- studs from the start to the hitbox centre (closest approach at T0 + LEAD / SPEED)
local STEP = 1 / 240
local TOL = Config.Net.HitTolerance

type Grade = TouchMath.TimingGrade
type Kind = TouchMath.GradeKind

local LETTER: { [string]: string } = { early = "E", good = "G", perfect = "P", late = "L" }

-- A straight line through `centre` along `dir` (gravity ~0, no drag): the ball reaches the centre at T0 + LEAD / SPEED.
local function line(centre: Vector3, dir: Vector3): Trajectory.Trajectory
	return Trajectory.new(centre - dir.Unit * LEAD, dir.Unit * SPEED, T0, nil, 1e-9, 0)
end

local function serverAccepts(kind: Kind, a: Vector3, b: Vector3): boolean
	if kind == "Receive" then
		return TouchMath.receiveSweepHit(a, b, ROOT, 1, TOL)
	elseif kind == "Set" then
		return TouchMath.setSweepHit(a, b, ROOT, 1, TOL)
	end
	return TouchMath.spikeSweepHit(a, b, ROOT, 1, TOL)
end

local function gradeAt(kind: Kind, traj: Trajectory.Trajectory, t: number): (Grade?, boolean)
	local a, b = TouchMath.serverSweepSegment(traj, t)
	local mid = TouchMath.sweepMid(traj, t)
	return TouchMath.gradeTouch(kind, ROOT, 1, a, b, mid, TOL), serverAccepts(kind, a, b)
end

-- The run-length pattern of the grades over the pass ("EGPGL" = early, good, perfect, good, late runs) and the
-- number of perfect presses. Asserts graded iff accepted at every press.
local function scan(kind: Kind, traj: Trajectory.Trajectory, label: string): (string, number)
	local pattern, last, perfect = "", "", 0
	local t = T0
	while t <= T0 + 2 * LEAD / SPEED do
		local grade, accepted = gradeAt(kind, traj, t)
		expect.equal(grade ~= nil, accepted, `{label} t {t - T0}: graded iff the server accepts`)
		if grade then
			local l = LETTER[grade]
			if l ~= last then
				pattern ..= l
				last = l
			end
			if grade == "perfect" then
				perfect += 1
			end
		end
		t += STEP
	end
	return pattern, perfect
end

-- T-203: the grade's centre (re-pinned): the Receive platform sweet spot, the hitbox centre for Set / Spike. The
-- passes go through it.
local function centreOf(kind: Kind): Vector3
	return TouchMath.gradeCentre(kind, ROOT, TouchMath.hitShape(kind, ROOT, 1))
end

-- The passes: (kind, direction of travel). Front = toward the player (-X), above = falling (-Y), diagonal.
local PASSES: { { kind: Kind, dir: Vector3, name: string } } = {
	{ kind = "Receive", dir = Vector3.new(-1, 0, 0), name = "Receive front" },
	{ kind = "Receive", dir = Vector3.new(-1, -0.6, 0.3), name = "Receive diagonal" },
	{ kind = "Set", dir = Vector3.new(0, -1, 0), name = "Set from above" },
	{ kind = "Set", dir = Vector3.new(-1, -1, 0), name = "Set diagonal" },
	{ kind = "Spike", dir = Vector3.new(-0.3, -1, 0), name = "Spike falling" },
	{ kind = "Spike", dir = Vector3.new(0, 0, 1), name = "Spike sideways" },
}

-- Mutant classifier for the direction row: early / late swapped.
local function flippedGrade(fraction: number?, mid: number, centre: number, leaving: boolean): Grade?
	return TouchMath.timingGrade(fraction, mid, centre, not leaving)
end

-- Mutant classifier for the fraction row: the "outside at the press" rule dropped.
local function noFractionGrade(fraction: number?, mid: number, centre: number, leaving: boolean): Grade?
	return TouchMath.timingGrade(if fraction then 0 else nil, mid, centre, leaving)
end

local function read(path: string): string
	return fs.readFile(path)
end

return function(test)
	test(
		"T-165 row 1: timingGrade table (no touch, outside at the press, bands, direction, edges)",
		function()
			Tune.resetAll()
			local perfectBand = Tune.get("Feedback.Grade.PerfectCentre")
			local goodBand = Tune.get("Feedback.Grade.GoodCentre")
			expect.truthy(
				perfectBand < goodBand and goodBand <= 1,
				"default bands ordered, good inside the box"
			)
			expect.equal(TouchMath.timingGrade(nil, 0.5, 0, false), nil, "no touch -> no grade")
			expect.equal(
				TouchMath.timingGrade(0.6, 0.5, 0.1, false),
				"early",
				"outside at the press -> early"
			)
			expect.equal(TouchMath.timingGrade(0.5, 0.5, 0.1, true), "perfect", "fraction == mid is inside")
			expect.equal(
				TouchMath.timingGrade(0, 0.5, perfectBand, true),
				"perfect",
				"perfect edge inclusive"
			)
			expect.equal(TouchMath.timingGrade(0, 0.5, perfectBand + 1e-6, true), "good", "just past perfect")
			expect.equal(TouchMath.timingGrade(0, 0.5, goodBand, false), "good", "good edge inclusive")
			expect.equal(
				TouchMath.timingGrade(0, 0.5, goodBand + 1e-6, true),
				"late",
				"far and leaving -> late"
			)
			expect.equal(
				TouchMath.timingGrade(0, 0.5, goodBand + 1e-6, false),
				"early",
				"far and coming -> early"
			)
		end
	)

	test("T-165 row 2: centreDistance is 0 at the centre and 1 on every face / the sphere surface", function()
		Tune.resetAll()
		for _, kind in { "Receive", "Set" } :: { Kind } do
			local shape = TouchMath.hitShape(kind, ROOT, 1)
			expect.equal(shape.sphere, false, `{kind} is a box at the default`)
			local inflate = 0.7
			expect.near(TouchMath.centreDistance(shape, shape.centre, inflate), 0, 1e-9, `{kind} centre`)
			local cf, h = shape.cframe, shape.size / 2
			for _, axis in { cf.RightVector, cf.UpVector, cf.LookVector } do
				local half = if axis == cf.RightVector then h.X elseif axis == cf.UpVector then h.Y else h.Z
				for _, sign in { 1, -1 } do
					local p = shape.centre + axis * sign * (half + inflate)
					expect.near(TouchMath.centreDistance(shape, p, inflate), 1, 1e-6, `{kind} face`)
				end
			end
			-- a corner is still 1 (the largest axis wins), a point halfway to a face is 0.5
			local corner = cf:PointToWorldSpace(h + Vector3.one * inflate)
			expect.near(TouchMath.centreDistance(shape, corner, inflate), 1, 1e-6, `{kind} corner`)
			local half = shape.centre + cf.UpVector * (h.Y + inflate) / 2
			expect.near(TouchMath.centreDistance(shape, half, inflate), 0.5, 1e-6, `{kind} halfway`)
		end
		local sphere = TouchMath.hitShape("Spike", ROOT, 1)
		expect.equal(sphere.sphere, true, "Spike is a sphere at the default")
		local p = sphere.centre + Vector3.new(1, 1, 0).Unit * (sphere.radius + 0.5)
		expect.near(TouchMath.centreDistance(sphere, p, 0.5), 1, 1e-6, "sphere surface + inflate")
	end)

	test(
		"T-165 row 3: a pressed pass through each hitbox grades early -> good -> perfect -> good -> late",
		function()
			Tune.resetAll()
			for _, pass in PASSES do
				local traj = line(centreOf(pass.kind), pass.dir)
				local pattern, perfect = scan(pass.kind, traj, pass.name)
				expect.equal(pattern, "EGPGL", `{pass.name}: run order`)
				expect.truthy(perfect >= 2, `{pass.name}: a perfect run ({perfect} presses)`)
				local atCentre = gradeAt(pass.kind, traj, T0 + LEAD / SPEED)
				expect.equal(atCentre, "perfect", `{pass.name}: the press at the closest approach`)
			end
			-- mutation: early / late swapped -> the run order reads "LGPGE" and row 3 fails
			local pass = PASSES[1]
			local traj = line(centreOf(pass.kind), pass.dir)
			local pattern, last = "", ""
			local t = T0
			while t <= T0 + 2 * LEAD / SPEED do
				local a, b = TouchMath.serverSweepSegment(traj, t)
				local mid = TouchMath.sweepMid(traj, t)
				local shape = TouchMath.hitShape(pass.kind, ROOT, 1)
				local inflate = Config.Ball.Diameter / 2 + TOL
				local p = a:Lerp(b, mid)
				local grade = flippedGrade(
					TouchMath.segmentHitsShape(a, b, shape, inflate),
					mid,
					TouchMath.centreDistance(shape, p, inflate, centreOf(pass.kind)),
					(b - a):Dot(p - centreOf(pass.kind)) > 0
				)
				if grade and LETTER[grade] ~= last then
					last = LETTER[grade]
					pattern ..= last
				end
				t += STEP
			end
			expect.truthy(pattern ~= "EGPGL", `mutation (direction flipped) caught: {pattern}`)
		end
	)

	test("T-165 row 3b (class F): presses on 30 / 60 / 144 fps grids (3 phases) keep the order", function()
		Tune.resetAll()
		for _, pass in PASSES do
			local traj = line(centreOf(pass.kind), pass.dir)
			for _, fps in { 30, 60, 144 } do
				for _, phase in { 0, 1 / 3, 2 / 3 } do
					local seen, last = "", ""
					local t = T0 + phase / fps
					while t <= T0 + 2 * LEAD / SPEED do
						local grade, accepted = gradeAt(pass.kind, traj, t)
						expect.equal(grade ~= nil, accepted, `{pass.name} {fps} fps: graded iff accepted`)
						if grade and LETTER[grade] ~= last then
							last = LETTER[grade]
							seen ..= last
						end
						t += 1 / fps
					end
					-- the grid may skip a short run, never reorder: the runs are a subsequence of EGPGL, L last. T-203: the
					-- Receive sweet spot sits 1.4 forward, so a front pass enters the box already in the good band and its
					-- early run is only the outside-at-the-press stretch (< one 30 fps frame); row 3's 240 Hz scan still
					-- reads E first for every pass.
					local label = `{pass.name} {fps} fps phase {phase}: {seen}`
					expect.truthy(string.match(seen, "^E*G?P?G?L+$") ~= nil and #seen <= 5, label)
				end
			end
		end
	end)

	test(
		"T-165 row 4: the bands are live Tune values; the fraction rule holds when the good band covers the box",
		function()
			Tune.resetAll()
			local pass = PASSES[1]
			local traj = line(centreOf(pass.kind), pass.dir)
			local _, perfectDefault = scan(pass.kind, traj, "default")
			Tune.set("Feedback.Grade.PerfectCentre", 0.05)
			local pattern, perfectNarrow = scan(pass.kind, traj, "narrow")
			expect.equal(pattern, "EGPGL", "narrow band: same order")
			expect.truthy(
				perfectNarrow < perfectDefault,
				`perfect run shrinks ({perfectNarrow} < {perfectDefault})`
			)
			Tune.resetAll()

			-- GoodCentre 1.5 (TuneList max): a ball still outside the inflated box at the press is early, never good
			Tune.set("Feedback.Grade.GoodCentre", 1.5)
			local shape = TouchMath.hitShape(pass.kind, ROOT, 1)
			local inflate = Config.Ball.Diameter / 2 + TOL
			local outsideEarly, outsideSeen, mutantGood = 0, 0, 0
			local t = T0
			while t <= T0 + LEAD / SPEED do
				local a, b = TouchMath.serverSweepSegment(traj, t)
				local mid = TouchMath.sweepMid(traj, t)
				local p = a:Lerp(b, mid)
				local fraction = TouchMath.segmentHitsShape(a, b, shape, inflate)
				if fraction and fraction > mid then
					outsideSeen += 1
					local centre = TouchMath.centreDistance(shape, p, inflate)
					local leaving = (b - a):Dot(p - shape.centre) > 0
					if TouchMath.timingGrade(fraction, mid, centre, leaving) == "early" then
						outsideEarly += 1
					end
					-- mutation: the fraction rule dropped -> the same press reads good
					if noFractionGrade(fraction, mid, centre, leaving) == "good" then
						mutantGood += 1
					end
				end
				t += STEP
			end
			Tune.resetAll()
			expect.truthy(outsideSeen >= 1, "the scan has presses before the ball reached the box")
			expect.equal(outsideEarly, outsideSeen, "every press before the box is early")
			expect.truthy(mutantGood >= 1, `mutation (no fraction rule) caught: {mutantGood} read good`)
		end
	)

	test("T-165 row 5: sweepMid and the toucher-only copy", function()
		Tune.resetAll()
		local traj = line(centreOf("Receive"), Vector3.new(-1, 0, 0))
		local h = Config.Net.HitSweepTime
		expect.near(TouchMath.sweepMid(traj, T0 + 0.5), 0.5, 1e-9, "unclamped -> 0.5")
		expect.near(TouchMath.sweepMid(traj, T0 + h / 2), (h / 2) / (h / 2 + h), 1e-9, "clamped at t0")
		expect.equal(TouchMath.sweepMid(traj, T0), 0, "at t0")

		local shared = { kind = "Receive", toucher = 7, requestTime = 12.5, p0 = Vector3.one }
		local own = TouchMath.withGrade(shared, "perfect")
		expect.equal((own :: any).grade, "perfect", "the toucher's copy has the grade")
		expect.equal((shared :: any).grade, nil, "the shared payload never gets it")
		expect.equal(own.toucher, 7, "fields copied")
		expect.equal(own.requestTime, 12.5, "the echo stays")
		expect.truthy(own ~= shared, "a new table")
		-- mutation: a withGrade that writes the shared payload -> the shared check fails
		local mutantShared = table.clone(shared)
		local function mutantWithGrade(payload: any, grade: Grade): any
			payload.grade = grade
			return payload
		end
		mutantWithGrade(mutantShared, "late")
		expect.truthy((mutantShared :: any).grade ~= nil, "mutation (in-place) caught")
	end)

	test("T-165 row 6: wiring — graded presses, toucher-only send, no builder reads it", function()
		local touch = read("src/server/Services/TouchService.luau")
		local ball = read("src/server/Services/BallService.luau")
		-- graded on the accepted sweep, players only
		expect.truthy(
			string.find(touch, "if Actors.isBot(player) then\n\t\treturn nil", 1, true) ~= nil,
			"bots none"
		)
		expect.truthy(
			string.find(
				touch,
				'grade = gradeOf(player, "Receive", traj, t, rootCFrame, hitboxMult, ballBefore, ballAfter)',
				1,
				true
			) ~= nil,
			"Receive graded"
		)
		expect.truthy(
			string.find(touch, 'grade = if Actors.isBot(player) then nil else "late"', 1, true) ~= nil,
			"a late-grace receive is late"
		)
		expect.truthy(
			string.find(
				touch,
				'gradeOf(player, "Set", traj, t, rootCFrame, hitboxMult, ballBefore, ballAfter)',
				1,
				true
			) ~= nil,
			"Set graded"
		)
		expect.truthy(string.find(touch, '"Spike",\n\t\ttraj,', 1, true) ~= nil, "Spike / Feint graded")
		-- the last SetTrajectory argument: `grade` (Receive, jump serve, Spike / Feint) or the Set's gradeOf(...)
		local _, gradedSends = string.gsub(touch, "\n%s+grade\n%s*%)", "")
		local _, setSends = string.gsub(touch, '\n%s+gradeOf%(player, "Set"[^\n]*\n%s*%)', "")
		expect.equal(gradedSends + setSends, 4, "Receive, Set, jump serve, Spike / Feint send it")
		-- BallService: the toucher's copy only; the recorder gets the shared payload
		expect.truthy(string.find(ball, "TouchMath.withGrade(payload, grade)", 1, true) ~= nil, "copy")
		expect.truthy(
			string.find(ball, "remote:FireClient(player, if player == owner then own else payload)", 1, true)
				~= nil,
			"toucher only"
		)
		expect.truthy(
			string.find(ball, "BallService.Broadcast:Fire(payload)", 1, true) ~= nil,
			"recorder: shared"
		)
		expect.truthy(
			string.find(ball, "grade = ", 1, true) == nil,
			"BallState never stores a grade (no resend)"
		)
		-- feedback only: no builder or sim module reads a grade
		for _, path in
			{
				"src/shared/BallSim.luau",
				"src/shared/Trajectory.luau",
				"src/shared/BotBrain.luau",
				"tools/match_record.luau",
			}
		do
			if fs.isFile(path) then
				expect.truthy(string.find(read(path), "timingGrade", 1, true) == nil, `{path} doesn't grade`)
			end
		end
	end)
end
