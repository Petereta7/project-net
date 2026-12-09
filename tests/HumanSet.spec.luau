--!strict
-- T-223 (human 8:40 AM PST Dec 6: "have the bots make it on the net not so much that its over but so that when i jump
-- forward into the net to spike the ball isnt behind me"; 8:58: "the height of the ball should always be at the top of
-- my hitbox"; "i called a quick and the ball went over the net before it reached the blue circle"). A bot's set to a
-- HUMAN hitter (BotBrain.humanSet):
--   * D = SetCall.HumanNetDistance: the spike hand of a root flush against the NetWall facing the net, floored at
--     Ball.Diameter / 2 + 0.3; the set goes there for every tempo, called or chosen;
--   * it arrives at BotBrain.humanHitY (the top of the spike sphere at the full jump's hand, less radius + 0.3);
--   * it doesn't touch the net plane before his point (BotBrain.setOverBeforePoint, T-238, human 2:18 AM PST Dec 7:
--     "its fine if the set goes over like a quick set as long as it gets to my position"; was: never over for the whole
--     flight, replaced): a depth that would steps out by 0.5 to the old depth, then the next tempo; crossing after the
--     point is allowed (the hitter's miss); how often each happens is printed on the grid;
--   * bot hitters are unchanged (field-by-field plans on captured worlds; default_hash unchanged).
-- The grid: Quick / Medium / High x laterals (both pins, the middle, the caller clamp at the pin line) x pass quality
-- (perfect at the setter target, 3 studs off, out of system, and a tight pass onto the net), on both sides; then the
-- real planner on worlds captured from a 6v6 match (a human caller, a human hitter on an uncalled set, the caller
-- tracked sideways) and the called-Quick repro.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local SetCall = require("../src/shared/SetCall")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

local HEIGHT_EPS = 0.05 -- T-223 row: "every human-hitter cell arrives at that height +- 0.05"
local SAMPLE = 1 / 480 -- the dense cross-check of setOverBeforePoint's PLANE_STEP sample

local function clearance(): number
	return Config.Ball.Diameter / 2 + 0.3
end

-- T-238: dense sample of a set's untouched path from its contact to the point's time `tPoint`: the first sample whose
-- near surface touches the net plane (X * side <= radius, any height), as seconds after the contact, or nil.
local function denseBefore(path: Trajectory.Trajectory, side: number, tPoint: number): number?
	local r = BallSim.radius()
	local t = path.t0
	while true do
		local tt = math.min(t, tPoint)
		if Trajectory.positionAt(path, tt).X * side <= r then
			return tt - path.t0
		end
		if tt >= tPoint then
			return nil
		end
		t += SAMPLE
	end
end

-- The old T-223 whole-flight rule (replaced by T-238), kept as the reference the "crosses after the point" counts and
-- the old-rule mutant use: dense sample of the path from its contact until it falls back through the net top, the
-- first sample that is over (centre at / above the net top with the near surface at the plane), or nil.
local function denseOver(path: Trajectory.Trajectory, side: number): number?
	local top = Court.netTopY()
	local tDown = Trajectory.timeAtHeight(path, top)
	if tDown == nil then
		return nil
	end
	local r = BallSim.radius()
	local t = path.t0
	while t <= tDown + 1e-9 do
		local q = Trajectory.positionAt(path, t)
		if q.Y >= top and q.X * side <= r then
			return t - path.t0
		end
		t += SAMPLE
	end
	return nil
end

-- A synthetic pass meeting the setter's hands at `contact` at time 0 (falling; buildSet only reads its position there).
local function passAt(contact: Vector3): Trajectory.Trajectory
	return Trajectory.new(contact, Vector3.new(0, -12, 0), 0)
end

-- The pass-quality contacts on side `side`: at the setter target, 3 studs off it (deeper and along the net), and out
-- of system (deep, far along the net), at a standing set's hands.
local function contacts(side: number): { { name: string, p: Vector3 } }
	local st = BotTeam.setterTarget(side)
	local y = 7.2
	return {
		{ name = "perfect", p = Vector3.new(st.X, y, st.Z) },
		{ name = "3 off", p = Vector3.new(st.X + side * 2.12, y, st.Z + 2.12) },
		{ name = "out of system", p = Vector3.new(side * 19.5, y, st.Z - side * 8) },
		{ name = "tight", p = Vector3.new(side * 1.0, y, st.Z) }, -- a pass onto the net: the set moves off it
	}
end

local TEMPOS = { "Quick", "Medium", "High" }

-- The callers' laterals: both pins (past the clamp), the middle, either side of it, and the clamp's own line.
local function laterals(): { number }
	local m = SetCall.maxLateral()
	return { -30, -m, -14, -6, 0, 6, 14, m, 30 }
end

type Cell = {
	side: number,
	pass: string,
	tempo: string,
	z: number,
	plan: BotBrain.TempoPlan?,
	depth: number?,
	path: Trajectory.Trajectory?,
}

-- Every grid cell's humanSet at the called tempo's depth (SetCall.depth), plus the summary counts.
local function grid(): ({ Cell }, { [string]: number })
	local cells: { Cell } = {}
	local n = { cells = 0, atD = 0, stepped = 0, none = 0, capped = 0, crossesAfter = 0 }
	for _, side in { -1, 1 } do
		for _, c in contacts(side) do
			for _, tempo in TEMPOS do
				for _, lz in laterals() do
					local z = math.clamp(lz, -SetCall.maxLateral(), SetCall.maxLateral())
					local traj = passAt(c.p)
					local plan, depth =
						BotBrain.humanSet(traj, 0, c.p, z, tempo, 1, side, SetCall.depth(tempo))
					local path = if plan then BotBrain.calledSet(traj, plan) else nil
					n.cells += 1
					if plan == nil then
						n.none += 1
					elseif math.abs((depth :: number) - BotBrain.humanNetDistance()) < 1e-9 then
						n.atD += 1
					else
						n.stepped += 1
					end
					if plan and plan.target.Y < BotBrain.humanHitY() - 1e-6 then
						n.capped += 1
					end
					if path and denseOver(path, side) then
						n.crossesAfter += 1 -- untouched, it goes over after his point (accepted, T-238)
					end
					table.insert(cells, {
						side = side,
						pass = c.name,
						tempo = tempo,
						z = z,
						plan = plan,
						depth = depth,
						path = path,
					})
				end
			end
		end
	end
	return cells, n
end

-- Violations of the rows over the grid (0 = every row holds): the set's depth is humanSet's first depth that isn't
-- over before its point (D first), it arrives at humanHitY at the tempo's time, and its path doesn't touch the net plane
-- before that time (dense).
local function violations(cells: { Cell }): { [string]: number }
	local v = { depth = 0, height = 0, over = 0, point = 0 }
	local D = Tune.get("SetCall.HumanNetDistance")
	for _, c in cells do
		local plan = c.plan
		if plan == nil then
			continue
		end
		local path = c.path :: Trajectory.Trajectory
		if math.abs(plan.target.X - c.side * D) > 1e-4 then
			-- a stepped depth is allowed only when D itself (and every step before it) would go over
			local d = Tune.get("SetCall.HumanNetDistance")
			while d < math.abs(plan.target.X) - 1e-4 do
				local at = BotBrain.tempoTarget(
					Trajectory.positionAt(path, path.t0),
					Vector3.new(c.side * d, 3, c.z),
					c.tempo,
					1,
					BotBrain.humanHitY()
				)
				if at then
					at.at, at.power = path.t0, 1
					local p2 =
						BotBrain.calledSet(passAt(Trajectory.positionAt(path, path.t0)), at) :: Trajectory.Trajectory
					if denseBefore(p2, c.side, p2.t0 + at.flight) == nil then
						v.depth += 1
						break
					end
				end
				d += BotBrain.HUMAN_DEPTH_STEP
			end
		end
		local q = Trajectory.positionAt(path, path.t0 + plan.flight)
		if math.abs(q.Y - BotBrain.humanHitY()) > HEIGHT_EPS then
			v.height += 1
		end
		if math.abs(q.X - plan.target.X) > 0.05 or math.abs(q.Z - c.z) > 0.05 then
			v.point += 1
		end
		if denseBefore(path, c.side, path.t0 + plan.flight) then
			v.over += 1
		end
	end
	return v
end

-- Planner rows on worlds captured from one 6v6 match (seed 8402, difficulty 1): every assign whose tasks hold a bot's
-- set, the world deep-copied before the plan (tests/SetCall.spec's capture).
local function deepCopy(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in v do
		out[k] = deepCopy(x)
	end
	return setmetatable(out, getmetatable(v))
end

local function never(_: number): boolean
	return false
end

type Captured = { team: string, w: BotBrain.World, tasks: { [number]: BotBrain.Task }, setter: number }
local cache: { [number]: { Captured } } = {}
local function capture(flag: number): { Captured }
	local hit = cache[flag]
	if hit then
		return hit
	end
	local out: { Captured } = {}
	local assign = BotBrain.assign
	BotBrain.assign = function(w: any, team: any, ready: any): any
		local copy = deepCopy(w)
		local tasks = assign(w, team, ready)
		for id, t in tasks do
			if t.kind == "set" and t.pressKind == "Set" then
				table.insert(out, { team = team, w = copy, tasks = deepCopy(tasks), setter = id })
			end
		end
		return tasks
	end :: any
	local ok, err = pcall(function()
		Tune.withOverrides({ ["Bot.SetByTempo"] = flag }, function()
			MatchRecord.record({ fps = 60, teamSize = 6, seed = 8402, difficulty = 1 }, 4, "t")
		end)
	end)
	BotBrain.assign = assign
	if not ok then
		error(err, 0)
	end
	cache[flag] = out
	return out
end

local function viewOf(w: BotBrain.World, id: number): BotBrain.BotView
	for _, b in w.bots do
		if b.id == id then
			return b
		end
	end
	error(`no view {id}`)
end

-- A non-setter teammate who is neither busy nor airborne (the caller / the human hitter).
local function teammate(c: Captured): BotBrain.BotView?
	for _, b in c.w.bots do
		if b.team == c.team and b.id ~= c.setter and not b.airborne and not b.busy then
			return b
		end
	end
	return nil
end

local function called(c: Captured, callerId: number, pos: Vector3, tempo: string): BotBrain.World
	local w = deepCopy(c.w) :: BotBrain.World
	local v = viewOf(w, callerId)
	v.human = true
	v.pos = pos
	w.call = { caller = callerId, tempo = tempo }
	return w
end

-- The set the setter's called task presses (the server's own set from the planned contact at the planned power).
local function pressedSet(w: BotBrain.World, task: BotBrain.Task): Trajectory.Trajectory
	local info = task.call :: SetCall.Info
	local aim = task.aim :: Vector3
	return TouchMath.buildSet(w.traj, info.at, aim, aim, false, info.power, task.setCharge)
end

local LATERALS = { -30, -14, -6, 0, 6, 14, 30 }

-- The called rows over the captured worlds at Bot.SetByTempo `flag`: a human caller anywhere along the net, standing
-- near it or far back, each tempo. Returns the violations (0 = the rows hold) and the counts.
local function calledRows(flag: number): ({ [string]: number }, { [string]: number })
	local v = { traj = 0, depth = 0, height = 0, over = 0, point = 0 }
	local n = {
		calls = 0,
		asCalled = 0,
		fellBack = 0,
		none = 0,
		atD = 0,
		stepped = 0,
		owns = 0,
		quickFell = 0,
		crossesAfter = 0,
	}
	Tune.withOverrides({ ["Bot.SetByTempo"] = flag }, function()
		for _, c in capture(flag) do
			local caller = teammate(c)
			if caller == nil then
				continue
			end
			local side = BotBrain.sideSign(c.team)
			for _, tempo in TEMPOS do
				for _, z in LATERALS do
					for _, depth in { 6, 22 } do
						local pos = Vector3.new(side * depth, BotBrain.STANDING_Y, z)
						local w = called(c, caller.id, pos, tempo)
						local tasks = BotBrain.assign(w, c.team, never)
						local mine = tasks[caller.id]
						if mine and mine.kind == "set" then
							n.owns += 1 -- the human next to the ball owns touch 2 itself (SetCall.spec's row)
							continue
						end
						local task = tasks[c.setter]
						if task == nil or task.kind ~= "set" or task.call == nil then
							continue
						end
						local info = task.call :: SetCall.Info
						n.calls += 1
						if task.setCharge == nil or info.note == SetCall.note(tempo, nil) then
							n.none += 1
							continue
						end
						if info.traj == nil then
							v.traj += 1
						end
						if info.tempo == tempo then
							n.asCalled += 1
						else
							n.fellBack += 1
							if tempo == "Quick" then
								n.quickFell += 1
							end
						end
						local st = task.setTarget :: Vector3
						local d = st.X * side
						local D = BotBrain.humanNetDistance()
						if d < D - 1e-4 or d > SetCall.depth(tempo) + 1e-4 then
							v.depth += 1
						elseif math.abs(d - D) < 1e-4 then
							n.atD += 1
						else
							n.stepped += 1
						end
						local path = pressedSet(w, task)
						local tPoint = info.at + (task.setFlight :: number) -- T-236 part B: the plan's own flight
						local q = Trajectory.positionAt(path, tPoint)
						if math.abs(q.Y - BotBrain.humanHitY()) > HEIGHT_EPS then
							v.height += 1
						end
						local m = SetCall.maxLateral()
						if math.abs(q.X - st.X) > 0.05 or math.abs(q.Z - math.clamp(z, -m, m)) > 0.05 then
							v.point += 1
						end
						if denseBefore(path, side, tPoint) then
							v.over += 1
						end
						if denseOver(path, side) then
							n.crossesAfter += 1
						end
					end
				end
			end
		end
	end)
	return v, n
end

local function zero(v: { [string]: number }): boolean
	for _, x in v do
		if x ~= 0 then
			return false
		end
	end
	return true
end

local function show(v: { [string]: number }): string
	local keys = {}
	for k in v do
		table.insert(keys, k)
	end
	table.sort(keys)
	local parts = {}
	for _, k in keys do
		table.insert(parts, `{k} {v[k]}`)
	end
	return table.concat(parts, ", ")
end

-- The uncalled rows: each front-row non-setter teammate made human in turn (no call), the setter's own choice. Every set
-- the plan gives a human (the set audit's hitter) is one of humanSet's plans (spied), at the hitbox top, not over before
-- the point (T-238).
local function uncalledRows(flag: number): ({ [string]: number }, { [string]: number })
	local v = { plan = 0, height = 0, over = 0, depth = 0 }
	local n = { worlds = 0, toHuman = 0, atD = 0, stepped = 0 }
	local humanSet = BotBrain.humanSet
	local seen: { { traj: Trajectory.Trajectory, plan: BotBrain.TempoPlan } } = {}
	BotBrain.humanSet = function(traj: any, ...: any): any
		local plan, depth = humanSet(traj, ...)
		if plan then
			table.insert(seen, { traj = traj, plan = plan })
		end
		return plan, depth
	end :: any
	local ok, err = pcall(function()
		Tune.withOverrides({ ["Bot.SetByTempo"] = flag }, function()
			for _, c in capture(flag) do
				local side = BotBrain.sideSign(c.team)
				for _, b in c.w.bots do
					if b.team ~= c.team or b.id == c.setter or b.busy or b.airborne then
						continue
					end
					local opt = BotTeam.attackOption(b.role, b.position)
					if opt == nil or opt == "pipe" then
						continue
					end
					local w = deepCopy(c.w) :: BotBrain.World
					viewOf(w, b.id).human = true
					w.call = nil
					local audit: any = {}
					w.setAudit = audit -- A-085's choice audit: the hitter the set is for
					table.clear(seen)
					local tasks = BotBrain.assign(w, c.team, never)
					n.worlds += 1
					local task = tasks[c.setter]
					if task == nil or task.kind ~= "set" or audit.hitter ~= b.id then
						continue
					end
					n.toHuman += 1
					local st = task.setTarget
					local match: { traj: Trajectory.Trajectory, plan: BotBrain.TempoPlan }? = nil
					for _, e in seen do
						if
							st
							and (e.plan.target - st).Magnitude < 1e-6
							and e.plan.charge == task.setCharge
						then
							match = e
						end
					end
					if match == nil then
						v.plan += 1
						continue
					end
					local plan = match.plan
					local d = plan.target.X * side
					if math.abs(d - BotBrain.humanNetDistance()) < 1e-4 then
						n.atD += 1
					elseif d > BotBrain.humanNetDistance() then
						n.stepped += 1
					else
						v.depth += 1
					end
					local path = BotBrain.calledSet(match.traj, plan) :: Trajectory.Trajectory
					local tPoint = (plan.at :: number) + plan.flight
					local q = Trajectory.positionAt(path, tPoint)
					if math.abs(q.Y - BotBrain.humanHitY()) > HEIGHT_EPS then
						v.height += 1
					end
					if denseBefore(path, side, tPoint) then
						v.over += 1
					end
				end
			end
		end)
	end)
	BotBrain.humanSet = humanSet
	if not ok then
		error(err, 0)
	end
	return v, n
end

local function withHook(name: string, fn: () -> ())
	local b = BotBrain :: any
	b[name] = true
	local ok, err = pcall(fn)
	b[name] = false
	if not ok then
		error(err, 0)
	end
end

local function sameTasks(a: { [number]: any }, b: { [number]: any }, what: string)
	for id, t in a do
		local u = b[id]
		expect.truthy(u ~= nil, `{what}: bot {id} has a task in both`)
		for k, x in t do
			if type(x) ~= "table" then
				expect.truthy(x == u[k], `{what}: bot {id} {k} {x} vs {u[k]}`)
			end
		end
	end
	for id in b do
		expect.truthy(a[id] ~= nil, `{what}: bot {id} has a task in both`)
	end
end

return function(test)
	test(
		"T-223 D: the spike hand against the NetWall -> SetCall.HumanNetDistance (floored at radius + 0.3)",
		function()
			local wall = Config.Court.NetWall
			expect.near(
				Court.netClear(),
				wall.Thickness / 2 + 0.5,
				1e-9,
				"the root flush: wall half-thickness + root half-depth"
			)
			for _, side in { -1, 1 } do
				local y = BotBrain.fullHitY() - Tune.get("Spike.HandUp")
				local rootPos = Vector3.new(side * Court.netClear(), y, 3)
				local root = CFrame.lookAt(rootPos, rootPos + BotBrain.netFacing(side))
				local hand, radius = TouchMath.spikeHand(root, 1)
				expect.near(hand.Y, BotBrain.fullHitY(), 1e-4, "the hand at the full spike's height")
				expect.near(radius, Tune.get("Spike.HitboxRadius"), 1e-9, "Zone multiplier 1")
				local off = hand.X * side -- the hand's distance off the plane on its own side (< 0 = over it)
				local D = math.max(off, clearance())
				print(
					string.format(
						"    side %d: hand %.4f off the plane, floor %.4f -> D %.4f",
						side,
						off,
						clearance(),
						D
					)
				)
				expect.near(
					Config.SetCall.HumanNetDistance,
					D,
					1e-4,
					"Config.SetCall.HumanNetDistance = this row's D"
				)
				expect.near(BotBrain.humanNetDistance(), D, 1e-4, "the planner's depth")
			end
			-- the floor: TuneList's range starts at it, so no live tune goes under the ball's clearance
			Tune.withOverrides({ ["SetCall.HumanNetDistance"] = clearance() }, function()
				expect.near(BotBrain.humanNetDistance(), clearance(), 1e-9, "the floor itself")
			end)
			expect.truthy(not pcall(function()
				Tune.withOverrides({ ["SetCall.HumanNetDistance"] = clearance() - 0.05 }, function() end)
			end), "under the floor is refused")
			Tune.withOverrides({ ["SetCall.HumanNetDistance"] = 2.5 }, function()
				expect.near(BotBrain.humanNetDistance(), 2.5, 1e-9, "a tuned depth above the floor is used")
			end)
		end
	)

	-- T-234: the full spike's hand is where a full-charge standing jump's hand is once a full spike charge has been held
	-- since take-off: Spike.ChargeTime (T-263: 0.45 s, the human's; was 0.57 T-234), so the human hitter's set height follows it.
	test("T-234 / T-263: fullHitY / humanHitY follow Spike.ChargeTime 0.45 s", function()
		local function handAt(t: number): number
			return BotBrain.STANDING_Y
				+ Tune.get("Spike.HandUp")
				+ BotBrain.rise(BotBrain.launchVy(1, false), t)
		end
		expect.near(Tune.get("Spike.ChargeTime"), 0.45, 1e-12, "T-263: the human's 0.45 s")
		expect.near(BotBrain.fullHitY(), handAt(0.45), 1e-9, "the hand 0.45 s after a full standing take-off")
		expect.near(
			BotBrain.humanHitY(),
			handAt(0.45) + Tune.get("Spike.HitboxRadius") - clearance(),
			1e-9,
			"humanHitY"
		)
		print(
			string.format(
				"    fullHitY %.4f (at the old 0.4 s: %.4f), humanHitY %.4f",
				BotBrain.fullHitY(),
				handAt(0.4),
				BotBrain.humanHitY()
			)
		)
		Tune.withOverrides({ ["Spike.ChargeTime"] = 0.4 }, function()
			expect.near(BotBrain.fullHitY(), handAt(0.4), 1e-9, "reads Spike.ChargeTime live")
		end)
	end)

	test("T-223 height: the top of the spike sphere at the full jump's hand, the ball inside it", function()
		local top = BotBrain.humanHitY()
		local r = Tune.get("Spike.HitboxRadius")
		expect.near(
			top,
			BotBrain.fullHitY() + r - clearance(),
			1e-9,
			"fullHitY + HitboxRadius - (radius + 0.3)"
		)
		-- the ball centre at that height over the hand is inside the sphere by 0.3 + its own radius
		expect.truthy(
			top - BotBrain.fullHitY() + Config.Ball.Diameter / 2 < r,
			"the whole ball inside the sphere"
		)
		print(string.format("    humanHitY %.4f (full hand %.4f, radius %.2f)", top, BotBrain.fullHitY(), r))
	end)

	test(
		"T-223 / T-238 grid: tight to the net, at the hitbox top, not over before the point (3 tempos x 9 laterals x 4 passes x 2 sides)",
		function()
			local cells, n = grid()
			local v = violations(cells)
			local byTempo: { [string]: { [string]: number } } = {}
			for _, c in cells do
				local k = `{c.tempo} {c.pass}`
				local e = byTempo[k] or { atD = 0, stepped = 0, none = 0, maxDepth = 0 }
				byTempo[k] = e
				if c.plan == nil then
					e.none += 1
				elseif math.abs((c.depth :: number) - BotBrain.humanNetDistance()) < 1e-9 then
					e.atD += 1
				else
					e.stepped += 1
				end
				e.maxDepth = math.max(e.maxDepth, c.depth or 0)
			end
			for _, tempo in TEMPOS do
				for _, c in contacts(1) do
					local e = byTempo[`{tempo} {c.name}`]
					print(
						string.format(
							"    %-6s %-13s at D %2d, stepped %2d (deepest %.4f), none %2d",
							tempo,
							c.name,
							e.atD,
							e.stepped,
							e.maxDepth,
							e.none
						)
					)
				end
			end
			print(
				string.format(
					"    %d cells: %d at D, %d stepped out, %d no depth at this tempo (-> next tempo), %d capped below the hitbox top",
					n.cells,
					n.atD,
					n.stepped,
					n.none,
					n.capped
				)
			)
			expect.equal(v.depth, 0, "the first depth that isn't over (D first)")
			expect.equal(v.height, 0, `arrives at humanHitY +- {HEIGHT_EPS}`)
			expect.equal(v.point, 0, "passes the planned point at the tempo's time")
			expect.equal(v.over, 0, "not over before the point (dense sample)")
			expect.truthy(n.atD > 0, "D is used where the path allows it (the tight pass)")
		end
	)

	for _, flag in { 0, 1 } do
		test(
			`T-223 / T-238 called (Bot.SetByTempo {flag}): a human caller's set is tight, at the hitbox top, not over before the point`,
			function()
				local v, n = calledRows(flag)
				print(`    flag {flag}: {show(n)}`)
				expect.truthy(zero(v), `violations: {show(v)}`)
				expect.truthy(n.calls >= 100, `calls ({n.calls})`)
				expect.truthy(
					n.asCalled >= n.calls / 2,
					`most calls set as called ({n.asCalled} / {n.calls})`
				)
			end
		)
		test(
			`T-223 uncalled (Bot.SetByTempo {flag}): the setter's own set to a human hitter is humanSet's`,
			function()
				local v, n = uncalledRows(flag)
				print(`    flag {flag}: {show(n)}`)
				expect.truthy(zero(v), `violations: {show(v)}`)
				expect.truthy(n.toHuman >= 3, `sets to the human ({n.toHuman} of {n.worlds})`)
			end
		)
	end

	test("T-223 mutation: the human branch off -> the called and uncalled rows fail", function()
		withHook("_humanSetOffForTests", function()
			local v = calledRows(0)
			print(`    called, branch off: {show(v)}`)
			expect.truthy(v.height > 0 and v.traj > 0, "the bot set's depth / height fail the rows")
			local u = uncalledRows(0)
			print(`    uncalled, branch off: {show(u)}`)
			expect.truthy(u.plan > 0, "the set to the human isn't humanSet's")
		end)
	end, { slow = true })

	-- T-238: the old whole-flight rule as a mutant (setOverBeforePoint replaced by "the untouched path ever goes over").
	local function withOldRule(fn: () -> ())
		local b = BotBrain :: any
		local real = b.setOverBeforePoint
		b.setOverBeforePoint = function(path: Trajectory.Trajectory, side: number, _tPoint: number): boolean
			return denseOver(path, side) ~= nil
		end
		local ok, err = pcall(fn)
		b.setOverBeforePoint = real
		if not ok then
			error(err, 0)
		end
	end

	test(
		"T-238 accepted: a set that crosses the net after his point is used at D (the old whole-flight rule dies)",
		function()
			local cells, n = grid()
			local atDCrossing = 0
			for _, c in cells do
				if
					c.plan
					and math.abs((c.depth :: number) - BotBrain.humanNetDistance()) < 1e-9
					and denseOver(c.path :: any, c.side)
				then
					atDCrossing += 1
				end
			end
			print(
				string.format(
					"    T-238: %d of %d cells at D, %d stepped, %d none; %d cross after the point (%d of them at D)",
					n.atD,
					n.cells,
					n.stepped,
					n.none,
					n.crossesAfter,
					atDCrossing
				)
			)
			expect.truthy(atDCrossing > 0, "a set crossing after the point is accepted at D")
			-- every reachable cell at D: the 6 left without a plan are Quicks to the far pin (34-44 studs, no Quick plan
			-- reaches; STATUS-B T-238), not the guard
			expect.equal(n.stepped, 0, "no step-out: D whenever the tempo reaches it")
			local oldAtD, oldCrossing = 0, 0
			withOldRule(function()
				local old, on = grid()
				oldAtD = on.atD
				for _, c in old do
					if
						c.plan
						and math.abs((c.depth :: number) - BotBrain.humanNetDistance()) < 1e-9
						and denseOver(c.path :: any, c.side)
					then
						oldCrossing += 1
					end
				end
				print(
					string.format(
						"    old rule (mutant): %d at D, %d stepped, %d none",
						on.atD,
						on.stepped,
						on.none
					)
				)
			end)
			expect.equal(oldCrossing, 0, "the old rule never accepts a crossing set")
			expect.truthy(oldAtD < n.atD, `the old rule uses D less ({oldAtD} vs {n.atD})`)
		end
	)

	test(
		"T-238 guard: a path touching the plane before the point is refused, after it accepted (dense = sampled)",
		function()
			for _, side in { -1, 1 } do
				-- straight at the net from 6 studs out at 20 studs/s: the near surface reaches the plane at (6 - r) / 20 s
				local path = Trajectory.new(Vector3.new(side * 6, 12, 0), Vector3.new(-side * 20, 4, 0), 0)
				local touch = (6 - BallSim.radius()) / 20
				local checked = 0
				for i = 0, 100 do
					local tPoint = i / 100
					local got = BotBrain.setOverBeforePoint(path, side, tPoint)
					local dense = denseBefore(path, side, tPoint) ~= nil
					if math.abs(tPoint - touch) > 0.01 then
						expect.equal(got, dense, `side {side} tPoint {tPoint}: sampled = dense`)
						expect.equal(
							got,
							tPoint > touch,
							`side {side} tPoint {tPoint}: refused only past the touch`
						)
						checked += 1
					end
				end
				expect.truthy(checked >= 95, `rows ({checked})`)
				-- the touch at the contact itself (a pass onto the plane) is refused even for a point a frame later
				local onPlane = Trajectory.new(
					Vector3.new(side * BallSim.radius(), 12, 0),
					Vector3.new(side * 10, 4, 0),
					0
				)
				expect.truthy(BotBrain.setOverBeforePoint(onPlane, side, 1 / 60), "touching at the contact")
				withHook("_overBeforePointOffForTests", function()
					expect.truthy(
						not BotBrain.setOverBeforePoint(path, side, 0.5),
						"mutant: the guard off accepts it"
					)
				end)
			end
		end
	)

	test(
		"T-223 bot hitters: no human on the team -> the plan is identical with the branch on and off",
		function()
			for _, flag in { 0, 1 } do
				Tune.withOverrides({ ["Bot.SetByTempo"] = flag }, function()
					local rows = 0
					for _, c in capture(flag) do
						local w0 = deepCopy(c.w) :: BotBrain.World
						local on = BotBrain.assign(w0, c.team, never)
						local off
						withHook("_humanSetOffForTests", function()
							off = BotBrain.assign(deepCopy(c.w) :: BotBrain.World, c.team, never)
						end)
						sameTasks(on, off, `flag {flag}`)
						sameTasks(on, c.tasks, `flag {flag}: the captured plan`)
						rows += 1
					end
					expect.truthy(rows >= 3, `rows ({rows})`)
				end)
			end
		end
	)

	test("T-223 (a) repro: the called Quick that went over before T-223, and the same calls now", function()
		local rows, over = 0, 0
		local first: string? = nil
		withHook("_humanSetOffForTests", function()
			for _, c in capture(0) do
				local caller = teammate(c)
				if caller == nil then
					continue
				end
				local side = BotBrain.sideSign(c.team)
				for _, z in LATERALS do
					local w = called(c, caller.id, Vector3.new(side * 6, BotBrain.STANDING_Y, z), "Quick")
					local task = BotBrain.assign(w, c.team, never)[c.setter]
					if task == nil or task.kind ~= "set" or task.call == nil or task.setCharge == nil then
						continue
					end
					local info = task.call :: SetCall.Info
					if info.tempo ~= "Quick" then
						continue
					end
					rows += 1
					local path = pressedSet(w, task)
					local at = denseOver(path, side)
					if at then
						over += 1
						if first == nil then
							local v = Trajectory.velocityAt(path, info.at + (task.setFlight :: number))
							first = string.format(
								"contact (%.2f, %.2f, %.2f), %.2f studs from the setter target; the point (X %.1f, Y %.2f) at %.2f s, rising %.1f and %.1f studs/s toward the net; at the net plane %.2f s",
								info.contact.X,
								info.contact.Y,
								info.contact.Z,
								(Vector3.new(info.contact.X, 0, info.contact.Z) - Vector3.new(
									BotTeam.setterTarget(side).X,
									0,
									BotTeam.setterTarget(side).Z
								)).Magnitude,
								(task.setTarget :: Vector3).X,
								(task.setTarget :: Vector3).Y,
								task.setFlight :: number,
								v.Y,
								-v.X * side,
								at
							)
						end
					end
				end
			end
		end)
		print(`    before T-223: {over} of {rows} called Quicks go over untouched`)
		if first then
			print(`    first: {first}`)
		end
		expect.truthy(over > 0, "the repro: some called Quick goes over without T-223")
		local v = calledRows(0)
		expect.equal(v.over, 0, "with T-223 / T-238 no called set goes over before his point")
	end, { slow = true })

	test(
		"T-223 trackCall: a human caller's set follows him sideways, still tight, at the hitbox top, not over before the point",
		function()
			local rows, kept = 0, 0
			for _, c in capture(0) do
				local caller = teammate(c)
				if caller == nil then
					continue
				end
				local side = BotBrain.sideSign(c.team)
				local start = Vector3.new(side * 8, BotBrain.STANDING_Y, 0)
				local w = called(c, caller.id, start, "High")
				local task = BotBrain.assign(w, c.team, never)[c.setter]
				if task == nil or task.setCharge == nil or task.call == nil then
					continue
				end
				local info = task.call :: SetCall.Info
				expect.truthy(info.traj ~= nil, "a human caller's info carries the ball")
				local goal, facing, pressAt = task.goal, task.facing, task.pressAt
				for _, dz in { 2, 5, -4, -9 } do
					local pos = start + Vector3.new(0, 0, dz)
					local before = task.aim
					if BotBrain.trackCall(task, pos, side) then
						rows += 1
						local st = task.setTarget :: Vector3
						expect.near(st.Z, SetCall.target(side, pos, "High").Z, 1e-4, "tracks the lateral")
						local d = st.X * side
						expect.truthy(
							d >= BotBrain.humanNetDistance() - 1e-4 and d <= SetCall.depth("High") + 1e-4,
							`depth {d}`
						)
						local path = pressedSet(w, task)
						local q = Trajectory.positionAt(path, info.at + (task.setFlight :: number))
						expect.near(q.Y, BotBrain.humanHitY(), HEIGHT_EPS, "at the hitbox top")
						expect.equal(
							denseBefore(path, side, info.at + (task.setFlight :: number)),
							nil,
							"not over before his point"
						)
					else
						kept += 1
						expect.truthy(task.aim == before, "kept: the last aim stays")
					end
					expect.truthy(
						task.goal == goal and task.facing == facing and task.pressAt == pressAt,
						"stays"
					)
				end
			end
			print(string.format("    %d re-aims, %d kept", rows, kept))
			expect.truthy(rows >= 6, `tracked rows ({rows})`)
		end,
		{ slow = true }
	)
end
