--!strict
-- T-143 slice 2: the Ball Physics editor's handles in the 3D view, pure side (shared/BallPhysicsEditorModel handle
-- maths + BallPhysicsEdit.solveTime, A-135).
--   * ray maths: rayPlane / raySphere hit, parallel, behind; nearestTime finds the line's time under a ray, and keeps
--     the drag's branch where an edge-on arc crosses the ray twice.
--   * handles(): ball = contact, landing = landPos, peak = the first path's top (left out for a shot leaving down),
--     time = the TimeMark point (capped at TimeMarkMax of the flight).
--   * pick + dragTarget in all 3 views (the camera each view starts at): a ray through a handle picks it; a ray through
--     a floor point / a height / a sphere point / a line point gives that target back.
--   * mouse to landing, end to end: the camera ray through a floor point -> solveLanding -> the stored values land
--     within 0.1 stud of the point under the mouse (3 modes x 3 views).
--   * time handle (A-135): 3 modes x 3 flight times within 0.01 s with the stored values; Spike / Set keep speed^2 /
--     gravity (the line up to air drag: landing within 3 % of its distance, apex within 0.5 stud), Receive moves Drop only; out of reach -> reached = false
--     with a slider at its end; the time handle's own drag (ray through the line point at t') asks for
--     landTime x mark / t' (a stepped drag keeps its branch where the Baseline camera sees the line edge-on).
--   * undo: depth cap, a pair moving up sends its high side first and down its low side first, a default -> reset.
--   * panel sections: the simple panel hides the aim bars and the BALL sliders, Advanced shows them.

local BallPhysicsEdit = require("../src/shared/BallPhysicsEdit")
local BallPhysicsEditorModel = require("../src/shared/BallPhysicsEditorModel")
local Config = require("../src/shared/Config")
local ReplayCam = require("../src/shared/ReplayCam")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Mode = BallPhysicsEdit.Mode
type Shot = BallPhysicsEdit.Shot

local C = Config.BallPhysicsEditor
local M = BallPhysicsEditorModel

local function shotOf(mode: Mode): Shot
	return { yaw = 0, pitch = (C.DefaultPitch :: any)[mode], charge = 1 }
end

local function flightOf(mode: Mode, shot: Shot?): BallPhysicsEdit.Flight
	local s = shot or shotOf(mode)
	return BallPhysicsEdit.flight(BallPhysicsEdit.demoShot(mode, s.yaw, s.pitch, s.charge))
end

-- The real flight with a solve's changes stored through Tune.set, Tune reset after.
local function stored(mode: Mode, s: BallPhysicsEdit.Solve): BallPhysicsEdit.Flight
	for _, c in s.changes do
		assert(Tune.set(c.path, c.value), `Tune.set {c.path}`)
	end
	local f = flightOf(mode, s.shot)
	for _, c in s.changes do
		Tune.reset(c.path)
	end
	return f
end

local function camPos(mode: Mode, view: BallPhysicsEditorModel.View): Vector3
	return ReplayCam.cframe(M.cameraFor(mode, view, C.CameraSpeed)).Position
end

local function camLook(mode: Mode, view: BallPhysicsEditorModel.View): Vector3
	return ReplayCam.cframe(M.cameraFor(mode, view, C.CameraSpeed)).LookVector
end

local function handleAt(handles: { BallPhysicsEditorModel.Handle }, name: string): Vector3?
	for _, h in handles do
		if h.name == name then
			return h.pos
		end
	end
	return nil
end

local function flightTime(f: BallPhysicsEdit.Flight): number
	return f.landTime - f.segments[1].startTime
end

return function(test)
	test("T-143 s2: rayPlane / raySphere: hit, parallel, behind, miss", function()
		local p = M.rayPlane(Vector3.new(0, 10, 0), Vector3.new(1, -1, 0), Vector3.zero, Vector3.yAxis)
		expect.vecNear(p :: Vector3, Vector3.new(10, 0, 0), 1e-9, "floor hit")
		expect.equal(
			M.rayPlane(Vector3.new(0, 10, 0), Vector3.xAxis, Vector3.zero, Vector3.yAxis),
			nil,
			"parallel"
		)
		expect.equal(
			M.rayPlane(Vector3.new(0, 10, 0), Vector3.yAxis, Vector3.zero, Vector3.yAxis),
			nil,
			"behind"
		)
		local t = M.raySphere(Vector3.new(-10, 0, 0), Vector3.new(2, 0, 0), Vector3.zero, 1)
		expect.near(t :: number, 4.5, 1e-9, "entry (dir not unit)")
		expect.near(
			M.raySphere(Vector3.zero, Vector3.xAxis, Vector3.zero, 1) :: number,
			1,
			1e-9,
			"from inside: exit"
		)
		expect.equal(M.raySphere(Vector3.new(-10, 5, 0), Vector3.xAxis, Vector3.zero, 1), nil, "miss")
		expect.equal(M.raySphere(Vector3.new(10, 0, 0), Vector3.xAxis, Vector3.zero, 1), nil, "behind")
	end)

	test(
		"T-143 s2: handles(): ball / landing / peak / time where the flight says; no peak on a shot leaving down",
		function()
			Tune.resetAll()
			for _, mode in BallPhysicsEdit.MODES do
				local f = flightOf(mode)
				local hs = M.handles(mode, f)
				expect.vecNear(
					handleAt(hs, "ball") :: Vector3,
					BallPhysicsEdit.contact(mode),
					1e-9,
					`{mode} ball`
				)
				expect.vecNear(handleAt(hs, "landing") :: Vector3, f.landPos, 1e-9, `{mode} landing`)
				local mark = M.timeMark(mode, f)
				expect.near(
					mark - f.segments[1].startTime,
					math.min((C.TimeMark :: any)[mode], C.TimeMarkMax * flightTime(f)),
					1e-9,
					`{mode} mark`
				)
				expect.vecNear(
					handleAt(hs, "time") :: Vector3,
					BallPhysicsEdit.positionAt(f, mark),
					1e-9,
					`{mode} time`
				)
				local peak = handleAt(hs, "peak")
				if mode == "Spike" then -- DefaultPitch -12: the spike leaves down, its top is the contact
					expect.equal(peak, nil, "Spike: no peak handle")
				else
					expect.vecNear(peak :: Vector3, BallPhysicsEdit.peakOf(f), 1e-9, `{mode} peak`)
				end
			end
			-- an up spike has one
			local up = flightOf("Spike", { yaw = 0, pitch = 30, charge = 1 })
			expect.truthy(handleAt(M.handles("Spike", up), "peak") ~= nil, "Spike pitched up: peak handle")
		end
	)

	test(
		"T-143 s2: pick + dragTarget in all 3 views: a ray through a handle picks it; targets round-trip",
		function()
			Tune.resetAll()
			local picked = 0
			for _, mode in BallPhysicsEdit.MODES do
				local f = flightOf(mode)
				local line = BallPhysicsEdit.path(f, C.TimeLineSamples)
				local hs = M.handles(mode, f)
				for _, view in M.VIEWS do
					local eye, look = camPos(mode, view), camLook(mode, view)
					local label = `{mode} {view}`
					for _, h in hs do
						-- picked unless another handle sits in front on the same ray (then that one is the nearer pick)
						local got = M.pick(hs, eye, h.pos - eye)
						local tSelf = M.raySphere(eye, h.pos - eye, h.pos, C.HandlePick) :: number
						local blocked = false
						for _, o in hs do
							local tO = M.raySphere(eye, h.pos - eye, o.pos, C.HandlePick)
							if o.name ~= h.name and tO and tO < tSelf then
								blocked = true
							end
						end
						if not blocked then
							expect.equal(got, h.name, `{label}: pick {h.name}`)
							picked += 1
						end
					end
					expect.equal(M.pick(hs, eye, -look), nil, `{label}: a ray away picks nothing`)
					-- landing: the floor point under the ray
					local floor = f.landPos + Vector3.new(4, 0, -3)
					local tl =
						M.dragTarget("landing", mode, f, line, eye, floor - eye, look) :: BallPhysicsEditorModel.Target
					expect.vecNear(
						tl.point :: Vector3,
						Vector3.new(floor.X, 0, floor.Z),
						1e-4,
						`{label}: landing point`
					) -- Vector3 is float32
					-- peak: a point straight above the peak -> its height
					local peak = BallPhysicsEdit.peakOf(f)
					-- (off to the camera's side too, so only the plane facing the camera gives the height back)
					local right = Vector3.new(-look.Z, 0, look.X).Unit
					local above = peak + Vector3.new(0, 6, 0) + right * 3
					local tp =
						M.dragTarget("peak", mode, f, line, eye, above - eye, look) :: BallPhysicsEditorModel.Target
					expect.near(tp.apexY :: number, above.Y, 1e-4, `{label}: apex height`)
					-- ball (T-143 Studio row: the old sphere target swung every press to the yaw clamp): pressed on the ball,
					-- a move back to the press point keeps the aim; the drag offset moves the lever tip in the camera plane
					local c = BallPhysicsEdit.contact(mode)
					local shot = shotOf(mode)
					local grab = M.ballGrab(mode, shot, eye, c - eye, look) :: BallPhysicsEditorModel.Target
					assert(grab, `{label}: ball grab`)
					expect.equal(
						M.dragTarget("ball", mode, f, line, eye, c - eye, look),
						nil,
						`{label}: ball needs the grab`
					)
					local still =
						M.dragTarget("ball", mode, f, line, eye, c - eye, look, grab) :: BallPhysicsEditorModel.Target
					local y0, p0 = BallPhysicsEdit.aimFromDrag(mode, still.point :: Vector3, 99, 99)
					expect.near(y0, shot.yaw, 1e-3, `{label}: press in place keeps yaw`)
					expect.near(p0, shot.pitch, 1e-3, `{label}: press in place keeps pitch`)
					-- one stud screen-up at the ball's depth raises the pitch, no yaw swing
					local camUp = look:Cross(Vector3.new(-look.Z, 0, look.X).Unit).Unit
					if camUp.Y < 0 then
						camUp = -camUp
					end
					local up =
						M.dragTarget("ball", mode, f, line, eye, c + camUp - eye, look, grab) :: BallPhysicsEditorModel.Target
					local yU, pU = BallPhysicsEdit.aimFromDrag(mode, up.point :: Vector3, 99, 99)
					expect.truthy(
						pU > shot.pitch + 2,
						`{label}: screen-up raises pitch ({shot.pitch} -> {pU})`
					)
					expect.near(yU, shot.yaw, 1, `{label}: screen-up keeps yaw ({yU})`)
					-- one stud screen-sideways turns the yaw where the camera looks along the aim (Baseline / Behind)
					if math.abs(look.X) > 0.8 then
						local right = Vector3.new(-look.Z, 0, look.X).Unit
						local side =
							M.dragTarget("ball", mode, f, line, eye, c + right - eye, look, grab) :: BallPhysicsEditorModel.Target
						local yS = BallPhysicsEdit.aimFromDrag(mode, side.point :: Vector3, 99, 99)
						expect.truthy(
							math.abs(yS - shot.yaw) > 2 and math.abs(yS) < C.YawRange,
							`{label}: screen-sideways turns yaw inside the range ({yS})`
						)
					end
					-- time: a ray through the line at t' asks for landTime x mark / t'
					local t0 = f.segments[1].startTime
					-- (a mouse drag from the mark to t' in 20 moves, each carrying the last target. Baseline / Behind at yaw 0
					-- sit in the path's own vertical plane, where "along the path" is depth and the line folds on screen:
					-- the owner moves the free camera off that plane (here 12 studs sideways) or uses the Side view.)
					local tEye = if view == "Side" then eye else eye + Vector3.new(0, 0, -12)
					local tPrime = t0 + 0.6 * flightTime(f)
					local mark = M.timeMark(mode, f)
					local tt: BallPhysicsEditorModel.Target? = nil
					for i = 1, 20 do
						local onLine = BallPhysicsEdit.lineAt(line, mark + (tPrime - mark) * i / 20)
						tt = M.dragTarget("time", mode, f, line, tEye, onLine - tEye, look, tt)
					end
					assert(tt, "time target")
					local want = flightTime(f) * (M.timeMark(mode, f) - t0) / (tPrime - t0)
					expect.near(tt.landTime :: number, want, 1e-3 * want, `{label}: time target`)
				end
			end
			expect.truthy(picked >= 25, `picked {picked} unblocked handles`)
		end
	)

	test("T-143 s2: nearestTime: the line's time under a ray (ray across the line, ray along it)", function()
		local pts = {
			{ t = 0, pos = Vector3.new(0, 0, 0) },
			{ t = 1, pos = Vector3.new(10, 0, 0) },
			{ t = 2, pos = Vector3.new(10, 10, 0) },
		}
		expect.near(
			M.nearestTime(pts, Vector3.new(3, 5, 20), Vector3.new(0, -0.5, -1)),
			0.3,
			1e-9,
			"across piece 1"
		)
		expect.near(
			M.nearestTime(pts, Vector3.new(30, 7, 0), Vector3.new(-1, 0, 0)),
			1.7,
			1e-9,
			"across piece 2"
		)
		expect.near(M.nearestTime(pts, Vector3.new(-5, 0, 0), Vector3.new(1, 0, 0)), 0, 1e-9, "along piece 1")
		-- an arc seen edge-on (the eye in its plane): one ray crosses it twice; `near` keeps the drag's branch
		local arc = {}
		for i = 0, 400 do
			local x = 20 * i / 400
			table.insert(arc, { t = i / 400, pos = Vector3.new(x, 10 - (x - 10) ^ 2 / 10, 0) })
		end
		local eye, dir = Vector3.new(-30, 5, 0), Vector3.xAxis
		local x1, x2 = 10 - math.sqrt(50), 10 + math.sqrt(50)
		expect.near(M.nearestTime(arc, eye, dir, 0.8), x2 / 20, 2e-3, "late branch kept")
		expect.near(M.nearestTime(arc, eye, dir, 0.2), x1 / 20, 2e-3, "early branch kept")
	end)

	test(
		"T-143 s2: mouse to landing end to end: 3 modes x 3 views land within 0.1 stud of the floor point",
		function()
			Tune.resetAll()
			local OFFS = { Spike = { 44, 6 }, Set = { 30, -4 }, Receive = { 28, 5 } }
			for _, mode in BallPhysicsEdit.MODES do
				local f = flightOf(mode)
				local line = BallPhysicsEdit.path(f, C.TimeLineSamples)
				local c = BallPhysicsEdit.contact(mode)
				local o = (OFFS :: any)[mode]
				local floor = Vector3.new(c.X + o[1], f.landPos.Y, c.Z + o[2])
				for _, view in M.VIEWS do
					local eye, look = camPos(mode, view), camLook(mode, view)
					local t =
						M.dragTarget("landing", mode, f, line, eye, floor - eye, look) :: BallPhysicsEditorModel.Target
					local s = BallPhysicsEdit.solveLanding(mode, shotOf(mode), t.point :: Vector3)
					expect.truthy(s.reached, `{mode} {view} reached`)
					local land = stored(mode, s).landPos
					expect.near(
						Vector3.new(land.X - floor.X, 0, land.Z - floor.Z).Magnitude,
						0,
						0.1,
						`{mode} {view}`
					)
				end
			end
		end
	)

	test(
		"T-143 s2 (A-135): time handle: flight time within 0.01 s; Spike / Set keep the line; Receive moves Drop only",
		function()
			Tune.resetAll()
			for _, mode in BallPhysicsEdit.MODES do
				local base = flightOf(mode)
				local T = flightTime(base)
				local peak0 = BallPhysicsEdit.peakOf(base)
				for _, ratio in { 0.8, 1, 1.25 } do
					local label = `{mode} x{ratio}`
					local s = BallPhysicsEdit.solveTime(mode, shotOf(mode), T * ratio)
					expect.truthy(s.reached, `{label} reached`)
					local f = stored(mode, s)
					expect.near(flightTime(f), T * ratio, 0.01, `{label} flight time`)
					expect.equal(s.shot.pitch, shotOf(mode).pitch, `{label} aim kept`)
					if mode == "Receive" then
						expect.truthy(
							s.values.Drop ~= nil and s.values.Distance == nil and s.values.Arc == nil,
							`{label}: Drop only`
						)
						expect.near(f.landPos.X, base.landPos.X, 0.1, `{label}: landing kept`)
					else
						local k = s.values.Speed / BallPhysicsEdit.read(mode).Speed
						expect.near(
							s.values.Drop,
							BallPhysicsEdit.read(mode).Drop * k * k,
							1e-9,
							`{label}: Drop = k^2`
						)
						-- same line up to air drag (Curve is not scaled, A-135): measured Set x0.8 0.95 / x1.25 1.16 of 44.7
						-- studs, Spike 0.48 / 0.59 of 50.7, apex <= 0.2
						local dist = (base.landPos - BallPhysicsEdit.contact(mode)).Magnitude
						local gap = (f.landPos - base.landPos).Magnitude
						local apexGap = math.abs(BallPhysicsEdit.peakOf(f).Y - peak0.Y)
						expect.truthy(gap <= 0.03 * dist, `{label}: landing moved {gap} of {dist}`)
						expect.truthy(apexGap < 0.5, `{label}: apex moved {apexGap}`)
					end
				end
				local far = BallPhysicsEdit.solveTime(mode, shotOf(mode), T * 20)
				expect.equal(far.reached, false, `{mode} x20: out of reach`)
				local atEnd = false
				for key, v in far.values do
					local sl = BallPhysicsEdit.slider(mode, key) :: BallPhysicsEdit.Slider
					if math.abs(v - sl.min) < 1e-6 or math.abs(v - sl.max) < 1e-6 then
						atEnd = true
					end
				end
				expect.truthy(atEnd, `{mode} x20: a slider at its end`)
			end
		end
	)

	test(
		"T-143 s2: the time handle's drag end to end: ray through the line at t' -> landTime x mark / t'",
		function()
			Tune.resetAll()
			for _, mode in BallPhysicsEdit.MODES do
				local f = flightOf(mode)
				local line = BallPhysicsEdit.path(f, C.TimeLineSamples)
				local t0 = f.segments[1].startTime
				local mark = M.timeMark(mode, f)
				local eye, look = camPos(mode, "Side"), camLook(mode, "Side")
				-- drag the handle further along the line: the ball must get there sooner, so the flight gets shorter
				local tPrime = mark + 0.15 * (f.landTime - mark)
				local onLine = BallPhysicsEdit.lineAt(line, tPrime)
				local t =
					M.dragTarget("time", mode, f, line, eye, onLine - eye, look) :: BallPhysicsEditorModel.Target
				local s = BallPhysicsEdit.solveTime(mode, shotOf(mode), t.landTime :: number)
				expect.truthy(s.reached, `{mode} reached`)
				local g = stored(mode, s)
				expect.truthy(flightTime(g) < flightTime(f), `{mode}: shorter flight`)
				-- the handle (the mark on the new flight) lands near where it was dropped
				local nowAt = BallPhysicsEdit.positionAt(g, M.timeMark(mode, g))
				expect.truthy(
					(nowAt - onLine).Magnitude < 1.5,
					`{mode}: handle within 1.5 of the drop ({(nowAt - onLine).Magnitude})`
				)
				expect.near(
					M.timeMark(mode, g) - g.segments[1].startTime,
					mark - t0,
					1e-9,
					`{mode}: mark time unchanged`
				)
			end
		end
	)

	test("T-143 s2: undo stack: depth cap, pair order by direction, default -> reset", function()
		local stack = {}
		for i = 1, 25 do
			stack = M.undoPush(
				stack,
				{ mode = "Spike", shot = { yaw = i, pitch = 0, charge = 1 }, before = {} },
				C.UndoDepth
			)
		end
		expect.equal(#stack, C.UndoDepth, "capped")
		expect.equal(stack[1].shot.yaw, 25 - C.UndoDepth + 1, "oldest dropped")
		local defaults: { [string]: number } = { ["Spike.MaxSpeed"] = 100, ["Spike.MinSpeed"] = 40 }
		local function def(p: string): number?
			return defaults[p]
		end
		-- moving up (before > current): MaxSpeed (high) first
		local up = M.undoRequests(
			{
				mode = "Spike",
				shot = shotOf("Spike"),
				before = { ["Spike.MaxSpeed"] = 120, ["Spike.MinSpeed"] = 48 },
			},
			def,
			function()
				return 10
			end
		)
		expect.equal(up[1].path, "Spike.MaxSpeed", "up: high first")
		expect.equal(up[2].path, "Spike.MinSpeed", "up: low second")
		local down = M.undoRequests(
			{
				mode = "Spike",
				shot = shotOf("Spike"),
				before = { ["Spike.MaxSpeed"] = 100, ["Spike.MinSpeed"] = 30 },
			},
			def,
			function()
				return 500
			end
		)
		expect.equal(down[1].path, "Spike.MinSpeed", "down: low first")
		expect.equal(down[2].reset, "Spike.MaxSpeed", "down: a default value goes back as a reset")
	end)

	test(
		"T-143 s2: panel sections: simple panel hides aim + BALL sliders, Advanced shows them; readout max",
		function()
			local simple = M.sections(false)
			expect.equal(simple.aim, false, "simple: no aim bars")
			expect.equal(simple.sliders, false, "simple: no BALL sliders")
			expect.equal(simple.handlesHint, true, "simple: the handles hint")
			local adv = M.sections(true)
			expect.truthy(adv.aim and adv.sliders and adv.rows, "Advanced: all")
			expect.equal(M.dragNote(nil, false), "", "no drag")
			expect.truthy(
				string.find(M.dragNote("landing", false), "max", 1, true) ~= nil,
				"out of reach: max"
			)
			expect.equal(string.find(M.dragNote("landing", true), "max", 1, true), nil, "reached: no max")
		end
	)
end
