--!strict
-- R-042 Stillpoint map accuracy: the map (StillpointMath.coverage, 8 coarse pieces refined near a box) against a
-- 240-chord reference that tests the boxes the way TouchService / DummyService do (blockSweepFraction /
-- receiveSweepFraction, tolerance 0); airborne defenders moving after the unfreeze; the server's pick snap.

local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local JumpMath = require("../src/shared/JumpMath")
local StillpointMath = require("../src/shared/StillpointMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local process = require("@lune/process")
local expect = require("./expect")

local SIDE_A = -1
local REF_CHORDS = 240
local G = 196.2
local CUT = Config.Jump.FloatGravityCut
local W = JumpMath.windowFromTime(Config.Jump.FloatTime, G, CUT)
local STANDING_Y = 3

local function facingMinusX(pos: Vector3): CFrame
	return CFrame.lookAt(pos, pos - Vector3.xAxis)
end

local BLOCKER = facingMinusX(
	Vector3.new(Config.Techniques.Stillpoint.DummyBlockerX, Config.Techniques.Stillpoint.DummyBlockerRootY, 0)
)

-- The R-042 table's contacts.
local CONTACTS = {
	Vector3.new(-2, 12.5, 0),
	Vector3.new(-3, 12.6, 8),
	Vector3.new(-4, 13.5, -10),
	Vector3.new(-6, 12, 15),
	Vector3.new(-1.5, 14, 3),
	-- Two from the Coder's 100-contact scan where the plain 8-chord map was wrong (false blue: the chord sags into the box top).
	Vector3.new(-3.5, 13.5, 0),
	Vector3.new(-1.5, 15, 0),
}

-- Reference: REF_CHORDS chords of the real path (Trajectory.positionAt), each tested like the live code
-- (block / receive sweep, tolerance 0). A moving defender: the ball's move relative to its root (rootAt at both ends).
-- A chord farther than every box's corner radius (+ ball radius) from the box centres can't touch them (exact skip).
local function bounds(d: StillpointMath.Defender): { { c: Vector3, r: number } }
	local out = {}
	local ball = Config.Ball.Diameter / 2
	if d.block then
		local cf, size = TouchMath.blockBox(d.root, d.hitboxMult)
		table.insert(out, { c = cf.Position, r = (size / 2).Magnitude + ball * math.sqrt(3) + 1e-3 })
	end
	if d.receive then
		local cf, size = TouchMath.receiveBox(d.root, d.hitboxMult)
		table.insert(out, { c = cf.Position, r = (size / 2).Magnitude + ball * math.sqrt(3) + 1e-3 })
	end
	return out
end

local function chordNear(a: Vector3, b: Vector3, spheres: { { c: Vector3, r: number } }): boolean
	local ab = b - a
	local len2 = ab:Dot(ab)
	for _, s in spheres do
		local t = if len2 > 1e-12 then math.clamp((s.c - a):Dot(ab) / len2, 0, 1) else 0
		if (a + ab * t - s.c).Magnitude <= s.r then
			return true
		end
	end
	return false
end

local function reference(
	traj: Trajectory.Trajectory,
	flight: number,
	defenders: { StillpointMath.Defender }
): string?
	local spheres = {}
	for n, d in defenders do
		spheres[n] = bounds(d)
	end
	local prev = Trajectory.positionAt(traj, traj.t0)
	for i = 1, REF_CHORDS do
		local ta, tb = flight * (i - 1) / REF_CHORDS, flight * i / REF_CHORDS
		local nextPos = Trajectory.positionAt(traj, traj.t0 + tb)
		for n, d in defenders do
			local from, to = prev, nextPos
			local m = d.motion
			if m then
				local p = d.root.Position
				from -= JumpMath.rootAt(p, m.vel, ta, m.g, m.w, m.c, m.floorY) - p
				to -= JumpMath.rootAt(p, m.vel, tb, m.g, m.w, m.c, m.floorY) - p
			end
			if not chordNear(from, to, spheres[n]) then
				continue
			end
			if d.block and TouchMath.blockSweepFraction(from, to, d.root, d.hitboxMult, 0) then
				return "block"
			end
			if d.receive and TouchMath.receiveSweepFraction(from, to, d.root, d.hitboxMult, 0) then
				return "receive"
			end
		end
		prev = nextPos
	end
	return nil
end

-- Map vs reference over every cell: (cells, differ, map blue, reference blue).
local function compare(
	contact: Vector3,
	defenders: { StillpointMath.Defender }
): (number, number, number, number)
	local map = StillpointMath.coverage(contact, SIDE_A, 1, defenders, Config.Techniques.Stillpoint.CellSize)
	local differ, blue, refBlue = 0, 0, 0
	for _, c in map do
		local traj, _, flight = TouchMath.buildSpikeTo(contact, c.pos, 1, SIDE_A)
		local ref = reference(traj :: Trajectory.Trajectory, flight :: number, defenders)
		if (ref ~= nil) ~= c.covered then
			differ += 1
		end
		blue += if c.covered then 1 else 0
		refBlue += if ref then 1 else 0
	end
	return #map, differ, blue, refBlue
end

-- R-050: the exact-geometry rows (R-042 / R-048) compare the map's refinement with the reference, so they run with
-- the map's block safety at 0 (restored after, even on failure). The one-sided default is tested below.
local SAFETY = "Techniques.Stillpoint.MapBlockSafety"
local function exactMap(fn: () -> ()): () -> ()
	return function()
		Tune.set(SAFETY, 0)
		local ok, err = pcall(fn)
		Tune.reset(SAFETY)
		if not ok then
			error(err, 0)
		end
	end
end

-- Map vs reference, one-sided (R-050): (cells, false red = map red but the reference blocks, false blue).
local function oneSided(
	contact: Vector3,
	defenders: { StillpointMath.Defender },
	cellSize: number
): (number, number, number)
	local map = StillpointMath.coverage(contact, SIDE_A, 1, defenders, cellSize)
	local falseRed, falseBlue = 0, 0
	for _, c in map do
		local ref = reference(c.traj :: Trajectory.Trajectory, c.flight :: number, defenders)
		if ref ~= nil and not c.covered then
			falseRed += 1
		elseif ref == nil and c.covered then
			falseBlue += 1
		end
	end
	return #map, falseRed, falseBlue
end

return function(test)
	-- R-155: the map's finest pieces decide by the plain chord. Their sag bound (the map's own, accel x dt^2 / 8 with the
	-- drag speed bound) stays under half the edge tolerance for every spike the map draws (full power, the far corners,
	-- the highest contacts), so the band MatchSim's pick check allows covers the map's chord error with room to spare.
	test("R-155: the map's finest chord sag < half of StillpointMath.EDGE_TOLERANCE", function()
		local edge = StillpointMath.EDGE_TOLERANCE
		expect.equal(edge, 0.001)
		local pieces = Config.Techniques.Stillpoint.PathSegments
		for _, n in StillpointMath.REFINE_LEVELS do
			pieces *= n
		end
		local worst = 0
		local targets = { Vector3.new(29.5, 0, 29.5), Vector3.new(29.5, 0, -29.5), Vector3.new(1.5, 0, 0.5) }
		for _, c in { Vector3.new(-1.5, 15, 0), Vector3.new(-6, 12, 15), Vector3.new(-1, 18, -20) } do
			for _, target in targets do
				for _, power in { 0.5, 1 } do
					local traj, _, flight = TouchMath.buildSpikeTo(c, target, power, SIDE_A, 0)
					if traj and flight then
						local g, k = math.abs(traj.gravity), traj.drag
						local accel = g
							+ (
								if k >= Trajectory.DRAG_EPSILON
									then k * (traj.v0.Magnitude + g * flight)
									else 0
							)
						local dt = flight / pieces
						worst = math.max(worst, accel * dt * dt / 8)
					end
				end
			end
		end
		expect.truthy(worst > 0, "spikes built")
		expect.truthy(worst < edge / 2, `finest sag bound {worst} < {edge / 2}`)
	end)

	test("R-050: MapBlockSafety is listed (0.05 stud) and grows only block boxes", function()
		expect.equal(Config.Techniques.Stillpoint.MapBlockSafety, 0.05)
		expect.equal(Tune.get(SAFETY), 0.05)
		local blocker: StillpointMath.Defender =
			{ root = BLOCKER, block = true, receive = false, hitboxMult = 1 }
		local recv: StillpointMath.Defender = {
			root = facingMinusX(Vector3.new(30, STANDING_Y, 10)),
			block = false,
			receive = true,
			hitboxMult = 1,
		}
		local plain = StillpointMath.prepare({ blocker, recv })
		local safe = StillpointMath.prepare({ blocker, recv }, 0.05)
		expect.near((safe[1].boxes[1].size - plain[1].boxes[1].size - Vector3.one * 0.1).Magnitude, 0, 1e-5) -- float32
		expect.equal(safe[2].boxes[1].size, plain[2].boxes[1].size)
		expect.equal(safe[2].boxes[1].kind, "receive")
	end)

	-- R-050 scan: seeded contacts at the net, 3-stud cells, the map at the default MapBlockSafety vs the 240-chord
	-- reference. CI runs 12 contacts; NET_FULL_SCAN=1 runs the 100-contact scan (~2 min).
	-- The false-blue bounds are per unit of block-box edge: the margin rounds blue a band along the box's edge, so they
	-- scale with Width + Height against the R-050 box (4.6 x 3). T-127's 5.8 x 6.8 box: x 1.66 (measured 0.44 -> 1.01 %
	-- fixed, 1.45 -> 1.69 % rising on the same 12 contacts).
	--   "fixed": the dummy blocker + two grounded receivers (the R-042 / R-050 scan): no false red, false blue <= 1 % x edge.
	--   "rising": plus a blocker frozen rising (vy +30, the moving-box case the sims found). Two block boxes double the
	--     box edge the margin rounds blue, so its bound is 2 % x edge; it must still never draw a false red.
	local EDGE = (Config.Block.Width + Config.Block.Height) / (4.6 + 3)
	local function scan(name: string, defenders: { StillpointMath.Defender }, blueBound: number)
		local full = process.env.NET_FULL_SCAN == "1"
		local count = if full then 100 else 12
		local r = BotBrain.rng(50050)
		local cells, falseRed, falseBlue = 0, 0, 0
		local start = os.clock()
		for _ = 1, count do
			local contact = Vector3.new(
				BotBrain.range(r, -6, -1.5),
				BotBrain.range(r, 12, 15.5),
				BotBrain.range(r, -16, 16)
			)
			local n, fr, fb = oneSided(contact, defenders, 3)
			cells += n
			falseRed += fr
			falseBlue += fb
		end
		print(
			string.format(
				"    %s, %d contacts: %d cells, false red %d, false blue %d (%.2f %%) [%.0f ms]",
				name,
				count,
				cells,
				falseRed,
				falseBlue,
				100 * falseBlue / math.max(cells, 1),
				(os.clock() - start) * 1000
			)
		)
		expect.truthy(cells > 100 * count, "the scan has cells")
		expect.equal(falseRed, 0, `{name}: no false red`)
		expect.truthy(falseBlue <= blueBound * cells, `{name}: false blue <= {blueBound * 100} %`)
	end

	local RECEIVERS: { StillpointMath.Defender } = {
		{
			root = facingMinusX(Vector3.new(30, STANDING_Y, 10)),
			block = false,
			receive = true,
			hitboxMult = 1,
		},
		{
			root = facingMinusX(Vector3.new(45, STANDING_Y, -15)),
			block = false,
			receive = true,
			hitboxMult = 1,
		},
	}

	test("R-050 scan, fixed blocker + receivers: no false red, false blue <= 1 % x box edge", function()
		local defenders =
			{ { root = BLOCKER, block = true, receive = false, hitboxMult = 1 } :: StillpointMath.Defender }
		for _, d in RECEIVERS do
			table.insert(defenders, d)
		end
		scan("fixed", defenders, 0.01 * EDGE)
	end, { slow = true })

	test("R-050 scan, plus a rising blocker: no false red, false blue <= 2 % x box edge", function()
		local defenders: { StillpointMath.Defender } = {
			{ root = BLOCKER, block = true, receive = false, hitboxMult = 1 },
			{
				root = facingMinusX(Vector3.new(1.6, 6.5, -8)),
				block = true,
				receive = false,
				hitboxMult = 1,
				motion = { vel = Vector3.new(0, 30, 0), g = G, w = W, c = CUT, floorY = STANDING_Y },
			},
		}
		for _, d in RECEIVERS do
			table.insert(defenders, d)
		end
		scan("rising", defenders, 0.02 * EDGE)
	end, { slow = true })

	test(
		"map = 240-chord reference in every cell (5 contacts, the dummy blocker, block safety 0)",
		exactMap(function()
			local defenders: { StillpointMath.Defender } =
				{ { root = BLOCKER, block = true, receive = false, hitboxMult = 1 } }
			local oldLevels = StillpointMath.REFINE_LEVELS
			local oldTotal = 0
			for _, contact in CONTACTS do
				StillpointMath.REFINE_LEVELS = {} -- the T-068 map (8 plain chords), for the report
				local _, oldDiffer = compare(contact, defenders)
				oldTotal += oldDiffer
				StillpointMath.REFINE_LEVELS = oldLevels
				local start = os.clock()
				local cells, differ, blue, refBlue = compare(contact, defenders)
				print(
					string.format(
						"    contact (%g, %g, %g): %d cells, %d blue (ref %d), differ %d (8 plain chords: %d) [%.0f ms]",
						contact.X,
						contact.Y,
						contact.Z,
						cells,
						blue,
						refBlue,
						differ,
						oldDiffer,
						(os.clock() - start) * 1000
					)
				)
				expect.equal(differ, 0, `contact {contact}: map vs reference`)
			end
			StillpointMath.REFINE_LEVELS = oldLevels
			expect.truthy(
				oldTotal > 0,
				"the plain 8-chord map missed cells on these contacts (the refinement matters)"
			)
		end),
		{ slow = true }
	)

	test(
		"map = reference with grounded receivers too (unchanged by the motion code, block safety 0)",
		exactMap(function()
			local defenders: { StillpointMath.Defender } = {
				{ root = BLOCKER, block = true, receive = false, hitboxMult = 1 },
				{
					root = facingMinusX(Vector3.new(30, STANDING_Y, 10)),
					block = false,
					receive = true,
					hitboxMult = 1,
				},
				{
					root = facingMinusX(Vector3.new(45, STANDING_Y, -15)),
					block = false,
					receive = true,
					hitboxMult = 1.15,
				},
			}
			local _, differ = compare(Vector3.new(-4, 13, 2), defenders)
			expect.equal(differ, 0, "map vs reference")
		end),
		{ slow = true }
	)

	-- One rising-blocker map: every cell the motion changes is checked against the moving reference, and the whole moving
	-- map against it. Returns (cells blue only behind the future box, cells blue only behind the frozen box).
	local function risingBlocker(label: string): (number, number)
		local pos = Vector3.new(
			Config.Techniques.Stillpoint.DummyBlockerX,
			Config.Techniques.Stillpoint.DummyBlockerRootY,
			0
		)
		local frozen: StillpointMath.Defender =
			{ root = facingMinusX(pos), block = true, receive = false, hitboxMult = 1 }
		local moving: StillpointMath.Defender = {
			root = facingMinusX(pos),
			block = true,
			receive = false,
			hitboxMult = 1,
			motion = { vel = Vector3.new(0, 40, 0), g = G, w = W, c = CUT, floorY = STANDING_Y },
		}
		local contact = Vector3.new(-8, 15, 0)
		local size = Config.Techniques.Stillpoint.CellSize
		local still = StillpointMath.coverage(contact, SIDE_A, 1, { frozen }, size)
		local moved = StillpointMath.coverage(contact, SIDE_A, 1, { moving }, size)
		expect.equal(#still, #moved, `{label}: same drawn cells`)
		local onlyFuture, onlyFrozen = 0, 0
		for n, c in moved do
			local s = still[n]
			expect.equal(s.pos, c.pos, `{label}: same cell order`)
			if c.covered ~= s.covered then
				local traj, _, flight = TouchMath.buildSpikeTo(contact, c.pos, 1, SIDE_A)
				local ref = reference(traj :: Trajectory.Trajectory, flight :: number, { moving })
				expect.equal(ref ~= nil, c.covered, `{label}: moving reference at {c.pos}`)
				if c.covered then
					onlyFuture += 1
				else
					onlyFrozen += 1
				end
			end
		end
		print(
			string.format(
				"    rising blocker (%s): %d cells blue only behind its future box, %d only behind its frozen box",
				label,
				onlyFuture,
				onlyFrozen
			)
		)
		-- The moving map agrees with the moving reference everywhere.
		local _, differ = compare(contact, { moving })
		expect.equal(differ, 0, `{label}: moving map vs reference`)
		return onlyFuture, onlyFrozen
	end

	test(
		"a blocker frozen rising (vy +40, at the dummy height) covers where it will be, not where it froze",
		exactMap(function()
			-- The real box: the rise adds cells (blue only behind where it will be).
			local future = risingBlocker("real box")
			expect.truthy(future > 0, "real box: cells behind the future box are blue")
			-- T-127: the real box is 6.8 tall, and the ~4-stud rise before this spike reaches it never leaves a net-clearing
			-- path, so no cell can be blue only behind the frozen box (0 here; a probe over contacts (-8 .. -1.5, 15 .. 18)
			-- and roots 9 .. 15 never gave both kinds at once). The "not where it froze" half runs on a box shorter than its
			-- rise (the R-050 box, 3 tall at up 3.2), where the frozen region is vacated.
			local shortFuture, shortFrozen = Tune.withOverrides(
				{ ["Block.Height"] = 3, ["Block.BoxUp"] = 3.2 },
				risingBlocker,
				"short box"
			)
			expect.truthy(shortFuture > 0, "short box: cells behind the future box are blue")
			expect.truthy(shortFrozen > 0, "short box: cells behind the frozen box only are red")
		end),
		{ slow = true }
	)

	-- R-048: a BotService bot blocker rising, frozen mid-rise. Its payload entry comes from the body model (BotBrain
	-- launch, vy = JumpMath.vyAfter); the map built by defendersFromPayload must match a reference that moves the box
	-- with the bot's own body (start + BotBrain.rise from take-off), not with the freeze velocity.
	test(
		"a bot blocker rising: payload -> map = the bot body's own path (0 differ, block safety 0)",
		exactMap(function()
			local start = Vector3.new(1.6, BotBrain.STANDING_Y, 0)
			local vy0 = BotBrain.launchVy(1, false)
			local anyBlue = 0
			for _, tau in { 0.05, 0.12, 0.2 } do
				local pos = start + Vector3.new(0, BotBrain.rise(vy0, tau), 0)
				local vy = JumpMath.vyAfter(vy0, tau, BotBrain.G, BotBrain.window(), BotBrain.cut())
				local payload = {
					["-1"] = {
						pos = pos,
						vel = Vector3.new(0, vy, 0),
						facing = -Vector3.xAxis,
						airborne = true,
						block = TouchMath.blockActive(true, true, pos),
						zoneUntil = 0,
						standY = BotBrain.STANDING_Y,
					},
				}
				local defs = StillpointMath.defendersFromPayload(payload, SIDE_A, 0, BotBrain.gravityParams())
				expect.equal(#defs, 1, "the bot is on the map")
				local d = defs[1]
				expect.truthy(
					d.block and not d.receive and d.motion ~= nil,
					"rising blocker: block box, moving"
				)
				local contact = Vector3.new(-3, 13, 0)
				local map =
					StillpointMath.coverage(contact, SIDE_A, 1, defs, Config.Techniques.Stillpoint.CellSize)
				local spheres = bounds(d)
				-- Bounds grown by the bot's whole rise (its box moves at most that far over the flight).
				for _, sp in spheres do
					sp.r += BotBrain.rise(vy0, BotBrain.apexTime(vy0)) + 1
				end
				local differ, blue = 0, 0
				for _, c in map do
					local traj, _, flight = TouchMath.buildSpikeTo(contact, c.pos, 1, SIDE_A)
					local tr = traj :: Trajectory.Trajectory
					local fl = flight :: number
					local hit = false
					local prev = Trajectory.positionAt(tr, tr.t0)
					for i = 1, REF_CHORDS do
						local ta, tb = fl * (i - 1) / REF_CHORDS, fl * i / REF_CHORDS
						local nextPos = Trajectory.positionAt(tr, tr.t0 + tb)
						local function body(dt: number): Vector3
							local y = BotBrain.rise(vy0, tau + dt)
							return start + Vector3.new(0, math.max(y, 0), 0) - pos
						end
						local from, to = prev - body(ta), nextPos - body(tb)
						if
							chordNear(from, to, spheres)
							and TouchMath.blockSweepFraction(from, to, d.root, d.hitboxMult, 0)
						then
							hit = true
							break
						end
						prev = nextPos
					end
					if hit ~= c.covered then
						differ += 1
					end
					blue += if c.covered then 1 else 0
				end
				print(
					string.format(
						"    bot blocker frozen at +%.2f s: %d cells, %d blue, %d differ",
						tau,
						#map,
						blue,
						differ
					)
				)
				anyBlue += blue
				expect.equal(differ, 0, `map vs the bot body at +{tau}`)
			end
			expect.truthy(anyBlue > 0, "the bot covers cells")
		end),
		{ slow = true }
	)

	test("a grounded receiver is unchanged (no motion)", function()
		local r: StillpointMath.Defender = {
			root = facingMinusX(Vector3.new(30, STANDING_Y, 6)),
			block = false,
			receive = true,
			hitboxMult = 1,
		}
		local prepared = StillpointMath.prepare({ r })
		expect.equal(StillpointMath.offsetAt(prepared[1], 0.3), Vector3.zero, "no offset")
	end)

	test("pick: the server spikes to the centre of the cell the point falls in", function()
		local rows: { { target: unknown, centre: Vector3?, reason: string? } } = {
			{ target = Vector3.new(10.3, 0, 0.7), centre = Vector3.new(10.5, 0, 1) },
			{ target = Vector3.new(10.5, 0, 1), centre = Vector3.new(10.5, 0, 1) },
			{ target = Vector3.new(20.99, 0, -3.4), centre = Vector3.new(20.5, 0, -3) },
			{ target = Vector3.new(-5, 0, 0), reason = "out_of_court" },
			{ target = "x", reason = "malformed" },
			{ target = Vector3.new(0 / 0, 0, 0), reason = "malformed" },
		}
		for _, row in rows do
			local centre, reason = StillpointMath.pickTarget(row.target, SIDE_A, 1)
			expect.equal(centre, row.centre, `centre for {row.target}`)
			expect.equal(reason, row.reason, `reason for {row.target}`)
		end
	end)
end
