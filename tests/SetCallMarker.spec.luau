--!strict
-- T-230 (A-215 item 4; Q-164; human 8:55 AM PST Dec 6: "i called a quick and the ball went over the net before it reached
-- the blue circle on the floor"): the blue call marker draws where the set will actually go.
--   * BotBrain.callSet's SetCall.Info carries `point` = the set plan's target (T-223's tight depth for a human caller,
--     the lateral, the hitbox-top height); the server sends it in { active } (SetCallService), the client parses it
--     (SetCallRules.parseActive) and draws the disc under it (SetCall.marker). The chain is run on a grid: called
--     Quick / Medium / High x pass quality (perfect, 3 off, out of system) x laterals x both sides: the disc = the
--     planned point (+- 0.05) and the pressed set (the server's own TouchMath.buildSet from the planned touch) comes
--     down through it within 0.5 studs at the tempo's time.
--   * a fall-back tempo moves it (the fall-back plan's point, with the note); "no set" -> no disc, the label only; no
--     call -> no info and no marker; before the setter plans -> SetCall.target as before.
--   * BotBrain.trackCall moves `point` with the re-aim; SetCallRules.pointDue throttles the server's re-sends and the
--     last re-aim always goes out.
--   * junk payloads parse to nil (a junk point drops only the point).
-- Mutation: the marker at SetCall.target (the old depth) -> the grid row fails (checked here with the hook).

local fs = require("@lune/fs")

local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local SetCall = require("../src/shared/SetCall")
local SetCallRules = require("../src/shared/SetCallRules")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local C = Config.SetCall
local MARK_EPS = 0.05 -- T-230 row: "the marker = the planned point (+- 0.05)"
local PASS_EPS = 0.5 -- T-136's spot row: the pressed set passes the called spot within 0.5 studs
local CALLER, SETTER = 2, 1

-- A synthetic pass meeting the setter's hands at `contact` at time 0 (HumanSet.spec's: buildSet reads its position).
local function passAt(contact: Vector3): Trajectory.Trajectory
	return Trajectory.new(contact, Vector3.new(0, -12, 0), 0)
end

-- HumanSet.spec's pass qualities (the tight pass onto the net is T-223's own row).
local function contacts(side: number): { { name: string, p: Vector3 } }
	local st = BotTeam.setterTarget(side)
	local y = 7.2
	return {
		{ name = "perfect", p = Vector3.new(st.X, y, st.Z) },
		{ name = "3 off", p = Vector3.new(st.X + side * 2.12, y, st.Z + 2.12) },
		{ name = "out of system", p = Vector3.new(side * 19.5, y, st.Z - side * 8) },
	}
end

local function views(side: number, callerPos: Vector3): (BotBrain.BotView, BotBrain.BotView)
	local setter = {
		id = SETTER,
		team = "A",
		side = side,
		pos = Vector3.new(side * 6, BotBrain.STANDING_Y, 0),
		facing = Vector3.new(-side, 0, 0),
		airborne = false,
		busy = false,
		stamina = 1,
		role = "setter",
		slot = 1,
	} :: BotBrain.BotView
	local caller = {
		id = CALLER,
		team = "A",
		side = side,
		pos = callerPos,
		facing = Vector3.new(-side, 0, 0),
		airborne = false,
		busy = false,
		stamina = 1,
		role = "outside",
		slot = 2,
		human = true,
	} :: BotBrain.BotView
	return setter, caller
end

type Cell = {
	what: string,
	side: number,
	tempo: string,
	callerPos: Vector3,
	w: BotBrain.World,
	plan: BotBrain.TempoPlan?,
	info: SetCall.Info?,
}

-- The bot setter's call plan for one cell (BotBrain.callSet on a world holding only what it reads).
local function plan(side: number, contact: Vector3, callerPos: Vector3, tempo: string): Cell
	local setter, caller = views(side, callerPos)
	local w = (
		{ now = 0, traj = passAt(contact), call = { caller = CALLER, tempo = tempo } } :: any
	) :: BotBrain.World
	local _, _, p, info = BotBrain.callSet(w, { setter, caller }, setter, 0, contact, nil)
	return { what = "", side = side, tempo = tempo, callerPos = callerPos, w = w, plan = p, info = info }
end

-- The server's message for an info and the client's parse of it (the chain under the marker).
local function sent(side: number, tempo: string, info: SetCall.Info?): SetCallRules.Active?
	local payload = {
		active = {
			caller = CALLER,
			name = "Hitter",
			tempo = tempo,
			side = side,
			note = if info then info.note else nil,
			point = if info then info.point else nil,
		},
	}
	return SetCallRules.parseActive(payload.active)
end

local function grid(): { Cell }
	local out: { Cell } = {}
	for _, side in { -1, 1 } do
		for _, c in contacts(side) do
			for _, tempo in SetCall.TEMPOS do
				for _, z in { -30, -14, 0, 6, 14 } do
					for _, depth in { 4, 20 } do
						local cell = plan(side, c.p, Vector3.new(side * depth, BotBrain.STANDING_Y, z), tempo)
						cell.what = `{c.name} {tempo} side {side} z {z} caller depth {depth}`
						table.insert(out, cell)
					end
				end
			end
		end
	end
	return out
end

-- The grid rows' violations (0 = they hold) and counts.
local function gridRows(cells: { Cell }): ({ [string]: number }, { [string]: number }, string?)
	local v = { point = 0, disc = 0, pass = 0, label = 0 }
	local n = { cells = 0, planned = 0, asCalled = 0, fellBack = 0, none = 0, tight = 0 }
	local first: string? = nil
	local function bad(k: string, msg: string)
		v[k] += 1
		if first == nil then
			first = msg
		end
	end
	for _, cell in cells do
		n.cells += 1
		local info, p = cell.info, cell.plan
		local a = sent(cell.side, cell.tempo, info)
		if a == nil then
			bad("label", `{cell.what}: the payload didn't parse`)
			continue
		end
		local disc, labelAt = SetCall.marker(a, cell.callerPos)
		if info == nil then
			bad("point", `{cell.what}: no info`)
			continue
		end
		if p == nil then
			n.none += 1
			if disc ~= nil or labelAt == nil or info.point ~= nil then
				bad("disc", `{cell.what}: no set -> the label only`)
			end
			continue
		end
		n.planned += 1
		if info.tempo == info.called then
			n.asCalled += 1
		else
			n.fellBack += 1
			if info.note ~= SetCall.note(info.called, info.tempo) then
				bad("label", `{cell.what}: a fall-back carries its note`)
			end
		end
		if info.point ~= p.target then
			bad("point", `{cell.what}: info.point is the plan's target`)
		end
		if disc == nil then
			bad("disc", `{cell.what}: no disc`)
			continue
		end
		local dx, dz = math.abs(disc.X - p.target.X), math.abs(disc.Z - p.target.Z)
		if dx > MARK_EPS or dz > MARK_EPS or math.abs(disc.Y - Court.FLOOR_Y) > 1e-9 then
			bad(
				"disc",
				string.format(
					"%s: disc (%.2f, %.2f) vs planned (%.2f, %.2f)",
					cell.what,
					disc.X,
					disc.Z,
					p.target.X,
					p.target.Z
				)
			)
		end
		if p.target.X * cell.side < SetCall.depth(info.called) - 0.5 then
			n.tight += 1 -- tighter than the old marker (SetCall.target's depth)
		end
		-- the ball the setter presses comes down through the disc at the tempo's time
		local path = TouchMath.buildSet(cell.w.traj, info.at, p.look, p.look, false, info.power, p.charge)
		local q = Trajectory.positionAt(path, info.at + p.flight) -- T-236 part B: the plan's own flight
		local off = Vector3.new(q.X - disc.X, 0, q.Z - disc.Z).Magnitude
		if off > PASS_EPS then
			bad("pass", string.format("%s: the set passes %.2f studs from the disc", cell.what, off))
		end
	end
	return v, n, first
end

local function zero(v: { [string]: number }): boolean
	for _, x in v do
		if x ~= 0 then
			return false
		end
	end
	return true
end

return function(test)
	test(
		"T-230: the disc = the setter's planned point (+- 0.05) for called Quick / Medium / High x pass quality; the set comes down through it",
		function()
			local cells = grid()
			local v, n, first = gridRows(cells)
			print(
				string.format(
					"    %d cells: %d planned (%d as called, %d fell back, %d tighter than the old marker's depth by > 0.5; D %.4f), %d no set",
					n.cells,
					n.planned,
					n.asCalled,
					n.fellBack,
					n.tight,
					BotBrain.humanNetDistance(),
					n.none
				)
			)
			expect.truthy(
				zero(v),
				`violations point {v.point} disc {v.disc} pass {v.pass} label {v.label}: {first}`
			)
			expect.truthy(n.planned >= 60, `planned cells ({n.planned})`)
			expect.truthy(
				n.tight >= 30,
				`tighter cells ({n.tight}): the disc sits at the set's depth, not the old one`
			)
			-- the table per pass quality x called tempo (both sides): planned (disc) / no set (label only); every pass
			-- quality and every called tempo has planned cells
			local byPass: { [string]: number } = {}
			local byTempo: { [string]: number } = {}
			for _, c in contacts(-1) do
				local line = string.format("    %-14s", c.name)
				for _, tempo in SetCall.TEMPOS do
					local got, none = 0, 0
					for _, cell in cells do
						if string.find(cell.what, `{c.name} {tempo} side`, 1, true) then
							if cell.plan then
								got += 1
							else
								none += 1
							end
						end
					end
					byPass[c.name] = (byPass[c.name] or 0) + got
					byTempo[tempo] = (byTempo[tempo] or 0) + got
					line ..= string.format("  %s: %2d disc / %2d no set", tempo, got, none)
				end
				print(line)
			end
			for _, c in contacts(-1) do
				expect.truthy((byPass[c.name] or 0) > 0, `{c.name}: planned cells`)
			end
			for _, tempo in SetCall.TEMPOS do
				expect.truthy((byTempo[tempo] or 0) > 0, `called {tempo}: planned cells`)
			end
			-- mutation: the disc at SetCall.target (the old depth) is caught
			SetCall._markerAtTargetForTests = true
			local ok, mv = pcall(function()
				return (gridRows(cells))
			end)
			SetCall._markerAtTargetForTests = false
			expect.truthy(ok, "the mutant ran")
			expect.truthy(mv.disc > 0, `mutation (marker at SetCall.target) caught ({mv.disc} cells)`)
			print(`    mutant (marker at SetCall.target): {mv.disc} disc violations over {n.cells} cells`)
		end
	)

	test("T-230: a fall-back tempo moves the disc to the fall-back's point, with the note", function()
		-- a called Quick from out of system: the Quick can't reach (SetCall.order falls back to Medium / High).
		-- T-236 part B: a full-power Quick reaches every one of these cells (the next row), so the fall-back path runs on
		-- the fixed-flight Quick (BotBrain._fixedQuickForTests, the Quick before T-236), where it still falls back.
		BotBrain._fixedQuickForTests = true
		local ok, err = pcall(function()
			local found = 0
			for _, side in { -1, 1 } do
				for _, c in contacts(side) do
					for _, z in { -30, -14, 0, 6, 14 } do
						local callerPos = Vector3.new(side * 4, BotBrain.STANDING_Y, z)
						local cell = plan(side, c.p, callerPos, "Quick")
						local info, p = cell.info, cell.plan
						if info and p and info.tempo ~= "Quick" then
							found += 1
							local a = sent(side, "Quick", info) :: SetCallRules.Active
							local disc = SetCall.marker(a, callerPos) :: Vector3
							expect.near(disc.X, p.target.X, MARK_EPS, "fall-back X")
							expect.near(disc.Z, p.target.Z, MARK_EPS, "fall-back Z")
							expect.equal(a.note, `Called Quick → {info.tempo}`, "the note")
							expect.equal(
								SetCallRules.label(a.name, a.tempo, a.note),
								`Hitter: Called Quick → {info.tempo}`,
								"label"
							)
							-- the fall-back's own point, not the called tempo's
							local called = BotBrain.humanSet(
								cell.w.traj,
								info.at,
								info.contact,
								p.target.Z,
								"Quick",
								info.power,
								side,
								SetCall.depth("Quick")
							)
							expect.equal(called, nil, "the called tempo had no plan")
						end
					end
				end
			end
			print(`    {found} fall-back cells (fixed-flight Quick)`)
			expect.truthy(found >= 1, `fall-back cells ({found})`)
		end)
		BotBrain._fixedQuickForTests = false
		if not ok then
			error(err, 0)
		end
	end)

	test(
		"T-236: a full-power Quick reaches every cell of the fall-back row (no Called Quick -> Medium)",
		function()
			local cells, fell = 0, 0
			for _, side in { -1, 1 } do
				for _, c in contacts(side) do
					for _, z in { -30, -14, 0, 6, 14 } do
						local cell = plan(side, c.p, Vector3.new(side * 4, BotBrain.STANDING_Y, z), "Quick")
						if cell.info and cell.plan then
							cells += 1
							if (cell.info :: SetCall.Info).tempo ~= "Quick" then
								fell += 1
							else
								expect.near((cell.plan :: BotBrain.TempoPlan).charge, 1, 1e-9, "charge 1")
							end
						end
					end
				end
			end
			print(`    {cells} planned cells, {fell} fall back`)
			expect.truthy(cells >= 10, `cells ({cells})`)
			expect.equal(fell, 0, "every called Quick set as a Quick")
		end
	)

	test(
		"T-230 / T-237: no set or a waiting call -> the label only, on our court; no call -> no info, no marker",
		function()
			local side = -1
			local callerPos = Vector3.new(side * 8, BotBrain.STANDING_Y, 6)
			-- no set (the setter makes its own choice): the label over the called spot, no disc
			local noSet: SetCall.Marker =
				{ side = side, tempo = "Quick", note = SetCall.note("Quick", nil), point = nil }
			local disc, labelAt = SetCall.marker(noSet, callerPos)
			expect.equal(disc, nil, "no disc on 'no set'")
			local t = SetCall.target(side, callerPos, "Quick")
			expect.vecNear(
				labelAt :: Vector3,
				Vector3.new(t.X, Court.FLOOR_Y, t.Z),
				1e-9,
				"the label at the called spot"
			)
			-- T-237: before the bot setter plans (the call waits, or a human sets): the label only, over SetCall.target,
			-- tracking the caller sideways
			local pre: SetCall.Marker = { side = side, tempo = "Medium", note = nil, point = nil }
			local d2, l2 = SetCall.marker(pre, callerPos)
			expect.equal(d2, nil, "waiting call: no disc")
			local t2 = SetCall.target(side, callerPos, "Medium")
			expect.vecNear(
				l2 :: Vector3,
				Vector3.new(t2.X, Court.FLOOR_Y, t2.Z),
				1e-9,
				"waiting label at SetCall.target"
			)
			local _, l3 = SetCall.marker(pre, callerPos + Vector3.new(0, 0, 3))
			expect.near((l3 :: Vector3).Z - (l2 :: Vector3).Z, 3, 1e-9, "tracks the caller sideways")
			-- the waiting label is on the caller's own court, never theirs, wherever the caller stands
			for _, sd in { -1, 1 } do
				for _, tempo in SetCall.TEMPOS do
					for _, x in { -20, -6, -0.5, 0.5, 6, 20 } do
						for _, z in { -30, 0, 14 } do
							local m: SetCall.Marker = { side = sd, tempo = tempo, note = nil, point = nil }
							local d, l = SetCall.marker(m, Vector3.new(x, BotBrain.STANDING_Y, z))
							expect.equal(d, nil, "no disc while waiting")
							expect.truthy((l :: Vector3).X * sd > 0, `label on side {sd} ({tempo}, x {x})`)
						end
					end
				end
			end
			-- mutation: the pre-T-237 disc at SetCall.target while waiting is caught
			SetCall._markerAtTargetForTests = true
			local dm = SetCall.marker(pre, callerPos)
			SetCall._markerAtTargetForTests = false
			expect.truthy(dm ~= nil, "mutation (pre-plan disc) caught")
			local d4, l4 = SetCall.marker(pre, nil)
			expect.equal(d4, nil, "caller not seen -> no disc")
			expect.equal(l4, nil, "caller not seen -> no label")
			-- a planned point is drawn even with the caller unseen
			local planned: SetCall.Marker =
				{ side = side, tempo = "High", note = nil, point = Vector3.new(-1.3, 12, 5) }
			expect.vecNear(
				SetCall.marker(planned, nil) :: Vector3,
				Vector3.new(-1.3, Court.FLOOR_Y, 5),
				1e-9,
				"planned"
			)
			-- no call: callSet makes nothing
			local setter, caller = views(side, callerPos)
			local contact = contacts(side)[1].p
			local w = ({ now = 0, traj = passAt(contact), call = nil } :: any) :: BotBrain.World
			local a, b, c, info = BotBrain.callSet(w, { setter, caller }, setter, 0, contact, nil)
			expect.truthy(a == nil and b == nil and c == nil and info == nil, "no call -> no info")
			-- the client: a cleared message drops the call; nothing parses from no active
			expect.equal(SetCallRules.parseActive(nil), nil, "no active -> no marker")
			local client = fs.readFile("src/client/Controllers/SetCallController.luau")
			expect.truthy(
				string.find(client, "elseif p.cleared ~= nil then", 1, true),
				"cleared hides the marker"
			)
			expect.truthy(
				string.find(client, "SetCall.marker(a,", 1, true),
				"the client draws SetCall.marker"
			)
			expect.equal(
				string.find(client, "SetCall.target(", 1, true),
				nil,
				"the client never draws SetCall.target itself"
			)
		end
	)

	test("T-230: trackCall moves the planned point with the re-aim; the disc follows", function()
		local rows = 0
		for _, side in { -1, 1 } do
			for _, c in contacts(side) do
				local start = Vector3.new(side * 8, BotBrain.STANDING_Y, 0)
				local cell = plan(side, c.p, start, "High")
				local info, p = cell.info, cell.plan
				if not (info and p) then
					continue
				end
				local task = (
					{
						kind = "set",
						aim = p.look,
						setCharge = p.charge,
						setTarget = p.target,
						call = info,
					} :: any
				) :: BotBrain.Task
				for _, dz in { 2, 5, -4, -9 } do
					local pos = start + Vector3.new(0, 0, dz)
					if BotBrain.trackCall(task, pos, side) then
						rows += 1
						expect.truthy(info.point == task.setTarget, "info.point = the re-aimed target")
						local a = sent(side, "High", info) :: SetCallRules.Active
						local disc = SetCall.marker(a, pos) :: Vector3
						local st = task.setTarget :: Vector3
						expect.near(disc.X, st.X, MARK_EPS, "disc X follows")
						expect.near(disc.Z, st.Z, MARK_EPS, "disc Z follows")
						expect.near(
							disc.Z,
							SetCall.target(side, pos, "High").Z,
							1e-4,
							"at the caller's lateral"
						)
					end
				end
			end
		end
		print(`    {rows} re-aims`)
		expect.truthy(rows >= 6, `re-aims ({rows})`)
		local svc = fs.readFile("src/server/Services/BotService.luau")
		local at = string.find(svc, "if v and BotBrain.trackCall(task, v.pos, b.side) then", 1, true)
		expect.truthy(at ~= nil, "BotService checks the re-aim")
		local fire = string.find(svc, "BotService.CallSet:Fire(b.team :: string, info)", at, true)
		expect.truthy(
			fire ~= nil and fire - (at :: number) < 120,
			"BotService re-sends the call after a re-aim"
		)
	end)

	test("T-230: pointDue throttles the re-sends; the last re-aim always goes out", function()
		local d, iv = C.MarkerResendDist, C.MarkerResendInterval
		local p0 = Vector3.new(-1.3, 12, 0)
		expect.equal(SetCallRules.pointDue(nil, nil, nil, 0), false, "nothing to send")
		expect.equal(SetCallRules.pointDue(p0, nil, nil, 0), true, "a first point goes at once")
		expect.equal(SetCallRules.pointDue(nil, p0, 0, 0), true, "a point gone goes at once")
		expect.equal(
			SetCallRules.pointDue(p0 + Vector3.new(0, 0, d * 0.9), p0, 0, 1),
			false,
			"within the distance"
		)
		local moved = p0 + Vector3.new(0, 0, d * 3)
		expect.equal(SetCallRules.pointDue(moved, p0, 0, iv * 0.5), false, "inside the interval")
		expect.equal(SetCallRules.pointDue(moved, p0, 0, iv), true, "at the interval")
		expect.equal(SetCallRules.pointDue(moved, p0, nil, 0), true, "never sent at a time")
		-- the service's loop at 30 / 60 / 144 fps: the caller drifts 6 studs/s for 0.5 s, then stops; a re-aim every frame
		-- (onCallSet), the Heartbeat flush every frame
		for _, fps in { 30, 60, 144 } do
			local dt = 1 / fps
			local point: Vector3? = nil
			local sentP: Vector3? = nil
			local sentT: number? = nil
			local sends = 0
			local function send(now: number)
				sentP, sentT = point, now
				sends += 1
			end
			local t = 0
			while t < 1.0 do
				if t < 0.5 then
					point = p0 + Vector3.new(0, 0, 6 * t)
					if SetCallRules.pointDue(point, sentP, sentT, t) then -- onCallSet
						send(t)
					end
				end
				if SetCallRules.pointDue(point, sentP, sentT, t) then -- flushPoints
					send(t)
				end
				t += dt
			end
			expect.truthy(sends <= math.ceil(0.5 / iv) + 2, `{fps} fps: {sends} sends in 0.5 s of re-aims`)
			expect.truthy(sentP == point, `{fps} fps: the last re-aim went out`)
		end
		local svc = fs.readFile("src/server/Services/SetCallService.luau")
		expect.truthy(string.find(svc, "point = points[team],", 1, true), "the active call carries the point")
		expect.truthy(
			string.find(
				svc,
				'RunService.Heartbeat:Connect(PerfProbe.wrap("SetCallService.flushPoints", flushPoints))',
				1,
				true
			),
			"the held re-aim flushes"
		)
	end)

	test("T-230: junk payloads parse to nil; a junk point drops only the point", function()
		local good = {
			caller = 7,
			name = "H",
			tempo = "Medium",
			side = 1,
			note = nil,
			point = Vector3.new(1.3, 12, 4),
		}
		local a = SetCallRules.parseActive(good) :: SetCallRules.Active
		expect.truthy(
			a ~= nil and a.point == good.point and a.tempo == "Medium" and a.side == 1,
			"a good one"
		)
		local function with(k: string, x: any): { [string]: any }
			local t = table.clone(good) :: { [string]: any }
			t[k] = x
			return t
		end
		for _, junk in
			{
				nil,
				1,
				"active",
				true,
				{},
				with("tempo", "Spike"),
				with("tempo", nil),
				with("caller", "7"),
				with("caller", 0 / 0),
				with("caller", math.huge),
				with("side", 0),
				with("side", "1"),
				with("side", 0.5),
			} :: { any }
		do
			expect.equal(SetCallRules.parseActive(junk), nil, `junk {tostring(junk)}`)
		end
		for _, junkPoint in
			{
				"1,2,3",
				{ X = 1, Y = 2, Z = 3 },
				Vector3.new(0 / 0, 0, 0),
				Vector3.new(0, math.huge, 0),
				Vector3.new(0, 0, C.MarkerPointLimit + 1),
				Vector3.new(-C.MarkerPointLimit - 1, 0, 0),
				true,
			} :: { any }
		do
			local p = SetCallRules.parseActive(with("point", junkPoint))
			expect.truthy(
				p ~= nil and p.point == nil,
				`junk point {tostring(junkPoint)} -> dropped, the call kept`
			)
		end
		local noName = SetCallRules.parseActive(with("name", 5)) :: SetCallRules.Active
		expect.equal(noName.name, "?", "a junk name")
		local noNote = SetCallRules.parseActive(with("note", {})) :: SetCallRules.Active
		expect.equal(noNote.note, nil, "a junk note")
		expect.equal(SetCallRules.parsePoint(nil), nil, "no point")
	end)

	test(
		"A-232: a human setter keeps the disc at SetCall.target while the call can change the live ball",
		function()
			local side = -1
			local callerPos = Vector3.new(side * 8, BotBrain.STANDING_Y, 6)
			local function ctx(over: { [string]: any }): SetCallRules.Context
				local c = {
					team = "A",
					side = side,
					front = true,
					live = true,
					possession = "A",
					touches = 1,
					servingTeam = "B",
					serveLive = false,
					ballSide = side,
				} :: { [string]: any }
				for k, v in over do
					c[k] = v
				end
				return (c :: any) :: SetCallRules.Context
			end
			-- the window as the server computes `open` (SetCallRules.replanNow on the caller's context)
			local inWindow = {
				{ name = "our pass, 0 touches", c = ctx({ touches = 0 }) },
				{ name = "our pass, 1 touch", c = ctx({ touches = 1 }) },
				{
					name = "their ball on our side",
					c = ctx({ possession = "B", touches = 3, ballSide = side }),
				},
			}
			local outWindow = {
				{ name = "after our set", c = ctx({ touches = 2 }) },
				{ name = "our serve", c = ctx({ touches = 0, servingTeam = "A", serveLive = true }) },
				{
					name = "their ball on their side",
					c = ctx({ possession = "B", touches = 1, ballSide = -side }),
				},
				{ name = "dead ball", c = ctx({ live = false, possession = nil, touches = 0 }) },
			}
			-- who sets: the set task's holder decides, else the designated setter role, else false
			local botSetter = {
				{ human = true, role = "outside", setting = false },
				{ human = false, role = "setter", setting = false },
			}
			local humanSetter = {
				{ human = true, role = "setter", setting = false },
				{ human = false, role = "outside", setting = false },
			}
			expect.equal(SetCallRules.setterHuman(botSetter), false, "bot in the setter role")
			expect.equal(SetCallRules.setterHuman(humanSetter), true, "human in the setter role")
			expect.equal(
				SetCallRules.setterHuman({
					{ human = true, role = "setter", setting = false },
					{ human = false, role = "outside", setting = true },
				}),
				false,
				"a bot holding the set task wins over the human's role"
			)
			expect.equal(
				SetCallRules.setterHuman({ { human = false, role = "outside", setting = false } }),
				false,
				"no setter role -> false"
			)
			expect.equal(SetCallRules.setterHuman({}), false, "nobody -> false")
			local function drawn(seats: { SetCallRules.SetterSeat }, c: SetCallRules.Context, point: Vector3?)
				local payload = {
					caller = CALLER,
					name = "H",
					tempo = "Medium",
					side = side,
					point = point,
					human = SetCallRules.setterHuman(seats),
					open = SetCallRules.replanNow(c),
				}
				local a = SetCallRules.parseActive(payload) :: SetCallRules.Active
				return SetCall.marker(a, callerPos)
			end
			local t = SetCall.target(side, callerPos, "Medium")
			local atTarget = Vector3.new(t.X, Court.FLOOR_Y, t.Z)
			local counts = { humanIn = 0, humanOut = 0, botIn = 0, botOut = 0 }
			local mutantMisses = 0
			for _, row in inWindow do
				local disc, labelAt = drawn(humanSetter, row.c, nil)
				expect.truthy(disc ~= nil, `human setter, {row.name}: disc`)
				expect.vecNear(
					disc :: Vector3,
					atTarget,
					1e-9,
					`human setter, {row.name}: disc at SetCall.target`
				)
				expect.vecNear(labelAt :: Vector3, atTarget, 1e-9, `human setter, {row.name}: label over it`)
				counts.humanIn += 1
				local bd, bl = drawn(botSetter, row.c, nil)
				expect.equal(bd, nil, `bot setter, {row.name}: no disc before it plans`)
				expect.vecNear(bl :: Vector3, atTarget, 1e-9, `bot setter, {row.name}: label`)
				counts.botIn += 1
				SetCall._markerHumanIgnoredForTests = true
				local md = drawn(humanSetter, row.c, nil)
				SetCall._markerHumanIgnoredForTests = false
				if md == nil then
					mutantMisses += 1
				end
			end
			for _, row in outWindow do
				expect.equal(SetCallRules.replanNow(row.c), false, `{row.name} is out of the window`)
				local disc, labelAt = drawn(humanSetter, row.c, nil)
				expect.equal(disc, nil, `human setter, {row.name}: label only`)
				expect.vecNear(
					labelAt :: Vector3,
					atTarget,
					1e-9,
					`human setter, {row.name}: label at the spot`
				)
				counts.humanOut += 1
				local bd = drawn(botSetter, row.c, nil)
				expect.equal(bd, nil, `bot setter, {row.name}: label only`)
				counts.botOut += 1
			end
			-- a planned point always wins (the bot setter's T-230 path), in or out of the window
			local planned = Vector3.new(side * 1.3, 12, 4)
			for _, row in { inWindow[1], outWindow[1] } do
				for _, seats in { botSetter, humanSetter } do
					local d = drawn(seats, row.c, planned)
					expect.vecNear(
						d :: Vector3,
						Vector3.new(planned.X, Court.FLOOR_Y, planned.Z),
						1e-9,
						"point wins"
					)
				end
			end
			print(
				`    human in {counts.humanIn} disc / out {counts.humanOut} label; bot in {counts.botIn} / out {counts.botOut} label`
			)
			print(
				`    mutant (human ignored): {mutantMisses} of {#inWindow} in-window human cells lose the disc`
			)
			expect.equal(mutantMisses, #inWindow, "mutation (human ignored) caught on every in-window cell")
			-- junk flags read false (label only); the flags' re-send rule
			local base = { caller = CALLER, name = "H", tempo = "Quick", side = side }
			for _, junk in { 1, "true", {}, false } :: { any } do
				local p = table.clone(base) :: { [string]: any }
				p.human, p.open = junk, junk
				local a = SetCallRules.parseActive(p) :: SetCallRules.Active
				expect.truthy(
					a ~= nil and a.human == false and a.open == false,
					`junk flag {tostring(junk)} -> false`
				)
				expect.equal((SetCall.marker(a, callerPos)), nil, `junk flag {tostring(junk)} -> no disc`)
			end
			local a0 = SetCallRules.parseActive(base) :: SetCallRules.Active
			expect.truthy(a0.human == false and a0.open == false, "missing flags -> false")
			expect.truthy(SetCallRules.flagsDue({ human = true, open = true }, nil), "first send due")
			expect.truthy(
				not SetCallRules.flagsDue({ human = true, open = true }, { human = true, open = true }),
				"same"
			)
			expect.truthy(
				SetCallRules.flagsDue({ human = true, open = false }, { human = true, open = true }),
				"open moved"
			)
			expect.truthy(
				SetCallRules.flagsDue({ human = false, open = true }, { human = true, open = true }),
				"human moved"
			)
			-- the server sends both flags and re-sends on a change; BotService answers who sets
			local svc = fs.readFile("src/server/Services/SetCallService.luau")
			expect.truthy(string.find(svc, "human = flags.human,", 1, true), "active carries human")
			expect.truthy(string.find(svc, "open = flags.open,", 1, true), "active carries open")
			expect.truthy(string.find(svc, "SetCallRules.replanNow(ctx)", 1, true), "open = replanNow")
			expect.truthy(
				string.find(
					svc,
					"SetCallRules.flagsDue(flagsOf(team, call.caller), sentFlags[team])",
					1,
					true
				),
				"a flag change re-sends"
			)
			local bots = fs.readFile("src/server/Services/BotService.luau")
			expect.truthy(
				string.find(bots, "function BotService:SetterIsHuman(team: string): boolean", 1, true),
				"query"
			)
			expect.truthy(
				string.find(bots, 'setting = task ~= nil and task.kind == "set"', 1, true),
				"set task holder"
			)
		end
	)
end
