--!strict
-- T-168.3: the run smear (shared/RunSmear + client/RunSmearView, wired in BodyAnimator behind Anim.RunSmear 0).
-- Rows: (1) the switch smear shows Show s after every step switch, within one frame at 30 / 60 / 144 fps, and at
-- least one frame per switch at 20 fps (a frame longer than Show); (2) the streak shows StreakLead s before each
-- switch on the step's trailing leg only (A: left, B: right) and hands over to the switch; (3) not running = none;
-- (4) an arc stroke is the circle it claims (ends on the radius, the Bezier's middle within 0.1 % of it, sweeping
-- backward); (5) the switch / streak strokes on the run cycle's own pose (RunCycle T062): the hip arcs span both legs
-- past Pad, ride the front leg's hip, nothing dips below the floor, the streak starts at the trailing foot and trails
-- behind it; (6) perf: at most RunSmear.maxStrokes Beams per character, every Instance made in RunSmearView.new only,
-- the draw creates none; (7) BodyAnimator wiring (flag + Run hold gate, freeze reset, unstepped states reset, PreRender
-- draw, views destroyed with their state); (8) Config / TuneList.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-03):
--   (m1) RunSmear.frame without the `crossed` check: row 1 fails (20 fps misses switches).
--   (m2) RunSmear.frame streak side = the front leg: rows 2 and 5 fail.
--   (m3) RunSmear.arc tangent sign flipped: rows 4 and 5 fail (the middle bulges off the circle).
--   (m4) RunSmear.arc handle 4/3 tan(span / 2) r: rows 4 and 5 fail.
--   (m5) BodyAnimator's freeze branch without the smear reset: row 7 fails.
--   (m6) RunSmearView.draw making an Attachment per frame: row 6 fails.
--   (m7) BodyAnimator's step without the unstepped-state reset: row 7 fails.

local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local RunCycle = require("../src/shared/RunCycle")
local RunSmear = require("../src/shared/RunSmear")
local expect = require("./expect")

local SPRINT = Config.Movement.SprintSpeed :: number
local BODY_ANIMATOR = "src/client/Controllers/BodyAnimator.luau"
local VIEW = "src/client/RunSmearView.luau"

local LOOK = Vector3.new(0, 0, -1)
local UP = Vector3.new(0, 1, 0)

-- Plays `seconds` of sprint at `fps` the way BodyAnimator does (phase from RunCycle, smear from RunSmear.frame).
-- Returns, per frame: dt, kind, side, phase.
type Frame = { kind: RunSmear.Kind, side: RunSmear.Side?, phase: number }
local function play(fps: number, seconds: number, speed: number): ({ Frame }, number)
	local rp, sp = RunCycle.defaults(), RunSmear.defaults()
	local dt = 1 / fps
	local secPerStep = RunCycle.cycleTime(speed, rp) / 2
	local out: { Frame } = {}
	local phase, was = 0, false
	for _ = 1, math.floor(seconds * fps + 0.5) do
		local prev = phase
		phase = RunCycle.stepPhase(phase, was, speed, dt, rp)
		local kind, side = RunSmear.frame(prev, phase, was, true, secPerStep, sp)
		was = true
		table.insert(out, { kind = kind, side = side, phase = phase })
	end
	return out, dt
end

-- Runs of the same kind: { kind, frames, side, firstPhase }.
local function runsOf(frames: { Frame }): { { kind: string, n: number, side: string?, phase: number } }
	local runs = {}
	for _, f in frames do
		local last = runs[#runs]
		if last and last.kind == f.kind then
			last.n += 1
		else
			table.insert(runs, { kind = f.kind, n = 1, side = f.side, phase = f.phase })
		end
	end
	return runs
end

local function bezier(s: RunSmear.Stroke, t: number): Vector3
	local c1 = s.p0 + s.t0 * s.c0
	local c2 = s.p1 - s.t1 * s.c1
	local m = 1 - t
	return s.p0 * (m * m * m) + c1 * (3 * m * m * t) + c2 * (3 * m * t * t) + s.p1 * (t * t * t)
end

-- The run cycle's pose at `phase` as a rig: hips 0.5 either side at height h above the floor (y 0), straight legs
-- of RunCycle.T062 at world angle hip pitch + lean (RunCycle.drop's model), foot centres 0.15 above the ankle's sole
-- point (the T062 foot is 0.3 tall).
local function rigAt(phase: number): (RunSmear.Rig, number)
	local g = RunCycle.T062
	local pose = RunCycle.pose(phase, RunCycle.defaults(), g)
	local lean = (pose.Root and pose.Root.pitch) or 0
	local h = g.leg + g.sole + ((pose.Root and pose.Root.offset) or Vector3.zero).Y
	local function foot(side: string, x: number): (Vector3, Vector3)
		local hip = Vector3.new(x, h, 0)
		local a = math.rad(((pose[side .. "Hip"] and pose[side .. "Hip"].pitch) or 0) + lean)
		local ankle = hip + (LOOK * math.sin(a) - UP * math.cos(a)) * g.leg
		return hip, ankle - UP * (g.sole - 0.15)
	end
	local hipL, footL = foot("Left", -0.5)
	local hipR, footR = foot("Right", 0.5)
	return { hipLeft = hipL, hipRight = hipR, footLeft = footL, footRight = footR, look = LOOK, up = UP }, h
end

local function slice(src: string, from: string, to: string): string
	local a = string.find(src, from, 1, true)
	expect.truthy(a ~= nil, `has {from}`)
	local b = string.find(src, to, a :: number, true)
	expect.truthy(b ~= nil, `has {to} after {from}`)
	return string.sub(src, a :: number, b :: number)
end

return function(test)
	test(
		"row 1: the switch smear shows Show s after each step switch at 30 / 60 / 144 fps, once at 20 fps",
		function()
			local sp = RunSmear.defaults()
			local rp = RunCycle.defaults()
			local seconds = 3
			local steps = math.floor(seconds / (RunCycle.cycleTime(SPRINT, rp) / 2))
			for _, fps in { 30, 60, 144 } do
				local frames, dt = play(fps, seconds, SPRINT)
				local switches = 0
				for _, run in runsOf(frames) do
					if run.kind == "switch" then
						switches += 1
						-- the shown time is Show rounded to whole frames (a frame shows when it starts inside the window)
						expect.truthy(
							math.abs(run.n * dt - sp.show) <= dt + 1e-9,
							`{fps} fps: switch shown {run.n} frames for Show {sp.show}`
						)
					end
				end
				-- every step switch (the entry frame counts as step A's) draws one smear
				expect.truthy(
					switches >= steps and switches <= steps + 1,
					`{fps} fps: {switches} switches, {steps} steps`
				)
			end
			local frames = play(20, seconds, SPRINT)
			local switches = 0
			for _, run in runsOf(frames) do
				if run.kind == "switch" then
					switches += 1
					expect.equal(run.n, 1, "20 fps: one frame per switch")
				end
			end
			expect.truthy(switches >= steps, `20 fps: {switches} switches for {steps} steps`)
		end
	)

	test("row 2: the streak precedes each switch on the trailing leg only (A: left, B: right)", function()
		local sp = RunSmear.defaults()
		for _, fps in { 30, 60, 144 } do
			local frames, dt = play(fps, 3, SPRINT)
			local runs = runsOf(frames)
			local streaks = 0
			for i, run in runs do
				if run.kind == "streak" then
					streaks += 1
					local step = if run.phase % 2 >= 1 then 1 else 0
					expect.equal(
						run.side,
						if step == 0 then "Left" else "Right",
						`{fps} fps: streak on the trailing leg`
					)
					expect.truthy(
						math.abs(run.n * dt - sp.streakLead) <= dt + 1e-9,
						`{fps} fps: streak {run.n} frames`
					)
					local nextRun = runs[i + 1]
					if nextRun then
						expect.equal(nextRun.kind, "switch", `{fps} fps: the streak hands over to the switch`)
					end
				end
			end
			expect.truthy(streaks >= 5, `{fps} fps: {streaks} streaks`)
		end
		-- the switch names the new step's front leg
		local _, side = RunSmear.frame(0.95, 1.01, true, true, 0.267, sp)
		expect.equal(side, "Left")
		_, side = RunSmear.frame(1.95, 0.01, true, true, 0.267, sp)
		expect.equal(side, "Right")
	end)

	test("row 3: no smear while not running; mid-hold frames draw nothing", function()
		local sp = RunSmear.defaults()
		expect.equal((RunSmear.frame(0.9, 1.01, true, false, 0.267, sp)), "none")
		expect.equal((RunSmear.frame(0.4, 0.5, true, true, 0.267, sp)), "none")
		expect.equal(#RunSmear.strokes("none", (rigAt(0.5)), nil, sp), 0)
	end)

	test("row 4: an arc stroke is its circle, sweeping backward", function()
		local centre = Vector3.new(1, 3, -2)
		for _, case in { { 40, -40 }, { 30, -60 }, { 10, -80 }, { -80, -170 } } do
			local from, to = case[1], case[2]
			local s = RunSmear.arc(centre, 1.7, from, to, LOOK, UP, 0.3, 0.05)
			-- Vector3 is single precision: 1e-5 studs
			expect.near((s.p0 - centre).Magnitude, 1.7, 1e-5)
			expect.near((s.p1 - centre).Magnitude, 1.7, 1e-5)
			for _, t in { 0.25, 0.5, 0.75 } do
				local r = (bezier(s, t) - centre).Magnitude
				expect.truthy(math.abs(r - 1.7) <= 1.7 * 1e-3, `arc {from} -> {to} at t {t}: r {r}`)
			end
			-- the middle sits at the middle angle
			expect.vecNear(
				bezier(s, 0.5),
				RunSmear.arcPoint(centre, 1.7, (from + to) / 2, LOOK, UP),
				1.7 * 2e-3
			)
			expect.near(s.t0.Magnitude, 1, 1e-5)
			expect.near(s.t1.Magnitude, 1, 1e-5)
		end
		-- angle convention: forward positive, 0 straight down
		expect.near(RunSmear.legAngle(LOOK - UP, LOOK, UP), 45, 1e-5)
		expect.near(RunSmear.legAngle(-LOOK - UP, LOOK, UP), -45, 1e-5)
	end)

	test(
		"row 5: strokes on the run cycle's own pose span the legs, stay above the floor, trail the back leg",
		function()
			local sp = RunSmear.defaults()
			for _, phase in { 0, 0.05, 0.5, 0.95, 1.0, 1.5, 1.95 } do
				local rig = rigAt(phase)
				local aL = RunSmear.legAngle(rig.footLeft - rig.hipLeft, LOOK, UP)
				local aR = RunSmear.legAngle(rig.footRight - rig.hipRight, LOOK, UP)
				local sw = RunSmear.strokes("switch", rig, nil, sp)
				expect.equal(#sw, RunSmear.maxStrokes(sp), "switch draws every slot")
				-- past both legs by Pad, widened about the middle to MinSpan when the legs pass each other (the snap)
				local from, to = math.max(aL, aR) + sp.pad, math.min(aL, aR) - sp.pad
				if from - to < sp.minSpan then
					local mid = (from + to) / 2
					from, to = mid + sp.minSpan / 2, mid - sp.minSpan / 2
				end
				for i, arc in sp.hipArcs do
					local s = sw[i]
					local frontHip = if aL >= aR then rig.hipLeft else rig.hipRight
					local hip = if arc.Front
						then frontHip
						else (if aL >= aR then rig.hipRight else rig.hipLeft)
					local a0 = RunSmear.legAngle(s.p0 - hip, LOOK, UP)
					local a1 = RunSmear.legAngle(s.p1 - hip, LOOK, UP)
					expect.near(a0, from, 1e-3, `phase {phase}: hip arc {i} starts past the front leg`)
					expect.near(a1, to, 1e-3, `phase {phase}: hip arc {i} ends past the back leg`)
					expect.truthy(
						from >= math.max(aL, aR) + sp.pad - 1e-9 and to <= math.min(aL, aR) - sp.pad + 1e-9
					)
				end
				for i, s in sw do
					for k = 0, 16 do
						local y = bezier(s, k / 16).Y
						expect.truthy(y >= -1e-6, `phase {phase}: stroke {i} at {k}/16 below the floor ({y})`)
					end
				end
				-- the end of the step this phase is in: the streak frame
				local stepStart = math.floor(phase % 2)
				local kind, side = RunSmear.frame(stepStart + 0.985, stepStart + 0.99, true, true, 0.267, sp)
				expect.equal(kind, "streak")
				local back: RunSmear.Side = if stepStart == 1 then "Right" else "Left"
				expect.equal(side, back)
				local st = RunSmear.strokes("streak", rig, back, sp)
				expect.equal(#st, 1)
				local foot = if back == "Left" then rig.footLeft else rig.footRight
				expect.vecNear(st[1].p0, foot, 1e-4, "the streak starts at the trailing foot")
				expect.truthy((st[1].p1 - st[1].p0):Dot(LOOK) < 0, "and trails behind it")
			end
		end
	)

	test(
		"row 6 (perf): bounded Beams, every Instance built once in RunSmearView.new, none per frame",
		function()
			local sp = RunSmear.defaults()
			expect.truthy(RunSmear.maxStrokes(sp) <= 6, "at most 6 Beams per character")
			local src = fs.readFile(VIEW)
			local newBody = slice(src, "function RunSmearView.new(", "\nend\n")
			local _, inNew = string.gsub(newBody, "Instance%.new%(", "")
			local _, total = string.gsub(src, "Instance%.new%(", "")
			expect.equal(inNew, 4, "Folder, Attachment x2, Beam: the four Instance.new calls are in new")
			expect.equal(total, inNew, "no Instance.new outside RunSmearView.new")
			local draw = slice(src, "function RunSmearView.draw(", "\nend\n")
			for _, banned in { "Instance%.new", ":Clone%(", ":Destroy%(", "%.Parent =" } do
				expect.equal(select(2, string.gsub(draw, banned, "")), 0, `draw has no {banned}`)
			end
			local ba = fs.readFile(BODY_ANIMATOR)
			expect.equal(
				select(2, string.gsub(ba, "RunSmearView%.new%(", "")),
				1,
				"one view per character, built lazily"
			)
		end
	)

	test("row 7: BodyAnimator wiring", function()
		local src = fs.readFile(BODY_ANIMATOR)
		local decide = slice(src, "-- T-168.3: the run smear this frame", "local tossShot")
		expect.truthy(
			string.find(decide, 'runP and name == "Run" and Tune.get("Anim.RunSmear") >= 0.5', 1, true) ~= nil
		)
		expect.truthy(string.find(decide, 'st.smearKind, st.smearSide = "none", nil', 1, true) ~= nil)
		local freeze = slice(src, "if dt == nil then", "return")
		expect.truthy(
			string.find(freeze, 'st.smearKind = "none"', 1, true) ~= nil,
			"a freeze clears the smear"
		)
		expect.truthy(
			string.find(
				src,
				'RunService.PreRender:Connect(PerfProbe.wrap("BodyAnimator.smear", drawSmears))',
				1,
				true
			) ~= nil
		)
		local kept = slice(src, "AnimStateBook.sweep(states", "stepCharacter(states[character]")
		expect.truthy(
			string.find(kept, 'st.smearKind = "none"', 1, true) ~= nil,
			"unstepped states draw no smear"
		)
		local drop = slice(src, "local function dropState(", "\nend\n")
		expect.truthy(
			string.find(drop, "RunSmearView.destroy", 1, true) ~= nil,
			"a dropped state frees its Beams"
		)
		-- the phase the smear compares with is last frame's (read before stepPhase moves it)
		local order =
			slice(src, "local prevRunPhase, wasRun = st.runPhase", "RunCycle.stepPhase(st.runPhase, wasRun")
		expect.truthy(#order > 0)
	end)

	test("row 8: Config / TuneList", function()
		local smear = Config.Anim.Smear :: any
		expect.equal(Config.Anim.RunSmear, 0, "off until the Studio captures")
		expect.near(smear.Show, 1 / 30, 1e-4, "the clip's one frame at 30 fps")
		expect.near(smear.StreakLead, 1 / 30, 1e-4)
		local tl = fs.readFile("src/shared/TuneList.luau")
		for key, value in smear do
			if type(value) == "number" then
				expect.truthy(
					string.find(tl, `"Anim.Smear.{key}"`, 1, true) ~= nil,
					`TuneList has Anim.Smear.{key}`
				)
			end
		end
		expect.truthy(string.find(tl, '"Anim.RunSmear"', 1, true) ~= nil)
	end)
end
