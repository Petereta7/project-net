--!strict
-- T-068 Stillpoint part 2: TouchMath.buildSpikeTo (targeted full-power spike), the coverage map (StillpointMath) and the
-- pick validation table.

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local StillpointMath = require("../src/shared/StillpointMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local SIDE_A = -1
-- A hitter on side A, mid-air near the net.
local CONTACT = Vector3.new(-3, 13, 0)

local function facingMinusX(pos: Vector3): CFrame
	return CFrame.lookAt(pos, pos - Vector3.xAxis)
end

-- Standing root height of a receiver (hip height 2 + half of a 2-stud root).
local STANDING_Y = 3

return function(test)
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	test = require("./SpikePre226")(test, {
		"coverage: behind the blocker blue, at a receiver's feet blue, empty corner red, out not drawn",
		"T-229 mutation: a map without block boxes fails the coverage row",
	})
	test = require("./BallTime1")(test, {
		"buildSpikeTo lands on 3 targets at full spike speed (1e-2)",
		"buildSpikeTo: power scales the speed; t0 is kept",
	})
	test("buildSpikeTo lands on 3 targets at full spike speed (1e-2)", function()
		for _, target in { Vector3.new(20, 0, 0), Vector3.new(45, 0, -20), Vector3.new(58, 0, 28) } do
			local traj, why = TouchMath.buildSpikeTo(CONTACT, target, 1, SIDE_A)
			expect.truthy(traj, `path to {target}: {why}`)
			local t = traj :: Trajectory.Trajectory
			local _, land = Trajectory.landing(t, BallSim.floorContactY())
			expect.truthy(math.abs(land.X - target.X) <= 1e-2, `X {land.X} vs {target.X}`)
			expect.truthy(math.abs(land.Z - target.Z) <= 1e-2, `Z {land.Z} vs {target.Z}`)
			expect.truthy(
				math.abs(t.v0.Magnitude - Config.Spike.MaxSpeed) <= 1e-3,
				`speed {t.v0.Magnitude} = MaxSpeed`
			)
			local g, k = BallSim.feelFor("Spike")
			expect.equal(t.gravity, g, "spike gravity")
			expect.equal(t.drag, k, "spike drag")
		end
	end)

	test("buildSpikeTo: power scales the speed; t0 is kept", function()
		local traj =
			TouchMath.buildSpikeTo(CONTACT, Vector3.new(30, 0, 5), 1.2, SIDE_A, 50) :: Trajectory.Trajectory
		expect.truthy(math.abs(traj.v0.Magnitude - Config.Spike.MaxSpeed * 1.2) <= 1e-3, "x1.2 speed")
		expect.equal(traj.t0, 50, "t0")
	end)

	test("buildSpikeTo: nil behind the net shadow, out, on the own side, past an antenna", function()
		local traj, why = TouchMath.buildSpikeTo(CONTACT, Vector3.new(1, 0, 0), 1, SIDE_A)
		expect.equal(traj, nil, "right behind the net")
		expect.equal(why, "net", "reason net")
		_, why = TouchMath.buildSpikeTo(CONTACT, Vector3.new(Court.halfLength() + 2, 0, 0), 1, SIDE_A)
		expect.equal(why, "out", "past the baseline")
		_, why = TouchMath.buildSpikeTo(CONTACT, Vector3.new(20, 0, Court.halfWidth() + 1), 1, SIDE_A)
		expect.equal(why, "out", "past the sideline")
		_, why = TouchMath.buildSpikeTo(CONTACT, Vector3.new(-20, 0, 0), 1, SIDE_A)
		expect.equal(why, "out", "own side")
		-- Contact outside the antenna, landing just inside the far sideline close to the net: crosses outside.
		_, why = TouchMath.buildSpikeTo(Vector3.new(-3, 13, -40), Vector3.new(2.5, 0, -29), 1, SIDE_A)
		expect.equal(why, "antenna", "outside the antenna")
	end)

	test(
		"buildSpikeTo: every accepted path clears the net / tape / antenna by BallSim.plan (2-stud grid, 2 contacts)",
		function()
			for _, contact in { CONTACT, Vector3.new(-6, 15, 20) } do
				local accepted, refused = 0, 0
				for _, cell in StillpointMath.cellCentres(SIDE_A, 2) do
					local traj, why = TouchMath.buildSpikeTo(contact, cell, 1, SIDE_A)
					if traj then
						accepted += 1
						local plan = BallSim.plan(traj)
						expect.truthy(
							plan.netTime == nil and plan.tapeTime == nil and plan.faultTime == nil,
							`accepted path to {cell} hits the net / tape / antenna`
						)
					elseif why == "net" or why == "antenna" then
						refused += 1
					end
				end
				expect.truthy(accepted > 0 and refused > 0, `both outcomes ({accepted} / {refused})`)
			end
		end
	)

	test("cellCentres: 1-stud cells fill the opponent half, all in bounds", function()
		local cells = StillpointMath.cellCentres(SIDE_A, 1)
		local hl, hw = Court.halfLength(), Court.halfWidth()
		expect.equal(#cells, math.floor(hl) * math.floor(2 * hw), "count")
		for _, c in cells do
			expect.truthy(c.X > 0 and Court.isIn(c), `in the opponent half {c}`)
		end
		local b = StillpointMath.cellCentres(1, 2)
		for _, c in b do
			expect.truthy(c.X < 0, "side B hitter -> side A cells")
		end
		expect.equal(
			StillpointMath.snapToCell(Vector3.new(10.3, 0, 0.7), SIDE_A, 1),
			Vector3.new(10.5, 0, 1),
			"snap (61 wide: Z centres on whole studs)"
		)
		expect.equal(
			StillpointMath.snapToCell(Vector3.new(-1, 0, 0), SIDE_A, 1),
			nil,
			"own side doesn't snap"
		)
	end)

	-- The coverage row as a function of the hitter's contact (T-229: the pinned row keeps CONTACT on the pre-T-226 spike;
	-- the corner path starts 10 studs to the side of the contact).
	local function coverageRow(contact: Vector3)
		do
			local blocker = Vector3.new(
				Config.Techniques.Stillpoint.DummyBlockerX,
				Config.Techniques.Stillpoint.DummyBlockerRootY,
				0
			)
			local receiver = Vector3.new(34, STANDING_Y, 12)
			local defenders: { StillpointMath.Defender } = {
				{ root = facingMinusX(blocker), block = true, receive = false, hitboxMult = 1 },
				{ root = facingMinusX(receiver), block = false, receive = true, hitboxMult = 1 },
			}
			local function cellAt(x: number, z: number): StillpointMath.Cell?
				local target = Vector3.new(x, 0, z)
				local traj = TouchMath.buildSpikeTo(contact, target, 1, SIDE_A)
				if not traj then
					return nil
				end
				local reason =
					StillpointMath.pathCoveredBy(traj, defenders, Config.Techniques.Stillpoint.PathSegments)
				return { pos = target, covered = reason ~= nil, reason = reason }
			end
			local behind = cellAt(20.5, 0) :: StillpointMath.Cell
			expect.truthy(behind, "behind the blocker has a path")
			expect.equal(behind.reason, "block", "behind the blocker -> block")
			local feet = cellAt(34.5, 12) :: StillpointMath.Cell
			expect.truthy(feet.covered, "at the receiver's feet -> covered")
			-- (that path also clips the blocker's hands near the net; the receiver alone covers it too)
			local feetTraj =
				TouchMath.buildSpikeTo(contact, Vector3.new(34.5, 0, 12), 1, SIDE_A) :: Trajectory.Trajectory
			expect.equal(
				StillpointMath.pathCoveredBy(
					feetTraj,
					{ defenders[2] },
					Config.Techniques.Stillpoint.PathSegments
				),
				"receive",
				"receiver alone: receive box"
			)
			-- Most paths from a contact straight in front of the blocker clip its hands; from a contact 10 studs to the side
			-- the far corner is open.
			local cornerTraj = TouchMath.buildSpikeTo(
				contact + Vector3.new(0, 0, 10),
				Vector3.new(58.5, 0, -28),
				1,
				SIDE_A
			) :: Trajectory.Trajectory
			expect.truthy(cornerTraj, "corner has a path")
			expect.equal(
				StillpointMath.pathCoveredBy(cornerTraj, defenders, Config.Techniques.Stillpoint.PathSegments),
				nil,
				"empty corner -> red"
			)
			-- The full map: no out-of-bounds cell drawn, and both colours present.
			local start = os.clock()
			local map = StillpointMath.coverage(contact, SIDE_A, 1, defenders, 1)
			local ms = (os.clock() - start) * 1000
			print(string.format("    coverage: %d cells drawn in %.1f ms (Lune)", #map, ms))
			local blue, red = 0, 0
			for _, c in map do
				expect.truthy(Court.isIn(c.pos) and c.pos.X > 0, "drawn cell in the opponent's court")
				if c.covered then
					blue += 1
				else
					red += 1
				end
			end
			expect.truthy(blue > 0 and red > 0, `both colours ({blue} blue / {red} red)`)
			expect.truthy(#map < #StillpointMath.cellCentres(SIDE_A, 1), "the net shadow isn't drawn")
		end
	end
	test(
		"coverage: behind the blocker blue, at a receiver's feet blue, empty corner red, out not drawn",
		function()
			coverageRow(CONTACT)
		end
	)
	-- T-229 live twin. Scan (contact x -6 .. -1.5 step 1.5 x y 12 .. 18 step 1, z 0, 4:5x PM Dec 6): on the T-226 spike
	-- the blocker in front of CONTACT (y 13) covers every drawn cell (2653 blue / 0 red); the whole row passes at y 15 for
	-- every x and at y 14 .. 16 around x -3 (red 28 .. 2034). The twin takes (-3, 15, 0), interior on all sides.
	local LIVE_CONTACT = Vector3.new(-3, 15, 0)
	test(
		"coverage: behind the blocker blue, at a receiver's feet blue, empty corner red, out not drawn (live ball)",
		function()
			coverageRow(LIVE_CONTACT)
		end
	)
	-- T-229 mutant: a map that drops every block box (StillpointMath.prepare without the "block" kind) -> the cell behind
	-- the blocker is no longer "block"; fails the pinned row and the twin.
	local function noBlockMutant(contact: Vector3)
		local real = StillpointMath.prepare
		StillpointMath.prepare = function(defenders, blockSafety)
			local out = real(defenders, blockSafety)
			for _, d in out do
				local kept = {}
				for _, b in d.boxes do
					if b.kind ~= "block" then
						table.insert(kept, b)
					end
				end
				d.boxes = kept
			end
			return out
		end
		local ok = pcall(coverageRow, contact)
		StillpointMath.prepare = real
		expect.equal(ok, false, "the coverage row fails without block boxes")
	end
	test("T-229 mutation: a map without block boxes fails the coverage row", function()
		noBlockMutant(CONTACT)
	end)
	test("T-229 mutation: a map without block boxes fails the coverage row (live ball)", function()
		noBlockMutant(LIVE_CONTACT)
	end)

	test("coverage: an inactive blocker's block box doesn't count", function()
		local blocker = Vector3.new(
			Config.Techniques.Stillpoint.DummyBlockerX,
			Config.Techniques.Stillpoint.DummyBlockerRootY,
			0
		)
		local traj =
			TouchMath.buildSpikeTo(CONTACT, Vector3.new(20.5, 0, 0), 1, SIDE_A) :: Trajectory.Trajectory
		local segments = Config.Techniques.Stillpoint.PathSegments
		expect.equal(
			StillpointMath.pathCoveredBy(
				traj,
				{ { root = facingMinusX(blocker), block = true, receive = false, hitboxMult = 1 } },
				segments
			),
			"block",
			"active"
		)
		expect.equal(
			StillpointMath.pathCoveredBy(
				traj,
				{ { root = facingMinusX(blocker), block = false, receive = false, hitboxMult = 1 } },
				segments
			),
			nil,
			"A-043: hanging at the net with its block box inactive it covers nothing (airborne: no receive box)"
		)
	end)

	test("mergeTiles: runs of one colour in a column become one tile", function()
		local cells: { StillpointMath.Cell } = {
			{ pos = Vector3.new(0.5, 0, 0.5), covered = true },
			{ pos = Vector3.new(0.5, 0, 1.5), covered = true },
			{ pos = Vector3.new(0.5, 0, 2.5), covered = false },
			{ pos = Vector3.new(0.5, 0, 4.5), covered = false },
			{ pos = Vector3.new(1.5, 0, 0.5), covered = false },
		}
		local tiles = StillpointMath.mergeTiles(cells, 1)
		expect.equal(#tiles, 4, "tiles")
		expect.equal(tiles[1].sizeZ, 2, "merged run")
		expect.equal(tiles[1].centre, Vector3.new(0.5, 0, 1), "merged centre")
	end)

	test("rootAirborne", function()
		expect.equal(StillpointMath.rootAirborne(3, 3, 0.5), false, "standing")
		expect.equal(StillpointMath.rootAirborne(9, 3, 0.5), true, "in the air")
	end)

	test("pick validation table", function()
		local function facts(over: { [string]: any }): StillpointMath.PickFacts
			local f: { [string]: any } = {
				frozen = true,
				isHitter = true,
				realNow = 10,
				untilT = 12,
				targetReason = nil,
				hasPath = true,
			}
			for k, v in over do
				f[k] = v
			end
			return f :: any
		end
		expect.equal(StillpointMath.pickReason(facts({})), nil, "ok")
		expect.equal(StillpointMath.pickReason(facts({ frozen = false })), "not_frozen", "no freeze")
		expect.equal(StillpointMath.pickReason(facts({ isHitter = false })), "wrong_player", "wrong player")
		expect.equal(StillpointMath.pickReason(facts({ realNow = 12 })), "late", "late")
		expect.equal(
			StillpointMath.pickReason(facts({ targetReason = "out_of_court" })),
			"out_of_court",
			"out"
		)
		expect.equal(StillpointMath.pickReason(facts({ hasPath = false })), "no_path", "no path")
		expect.equal(
			StillpointMath.pickReason(facts({ isHitter = false, realNow = 13 })),
			"wrong_player",
			"order: wrong player before late"
		)
		expect.equal(StillpointMath.pickTargetReason(Vector3.new(20, 0, 0), SIDE_A), nil, "in court")
		expect.equal(
			StillpointMath.pickTargetReason(Vector3.new(-20, 0, 0), SIDE_A),
			"out_of_court",
			"own side"
		)
		expect.equal(StillpointMath.pickTargetReason(Vector3.new(20, 0, 40), SIDE_A), "out_of_court", "wide")
		expect.equal(StillpointMath.pickTargetReason(Vector3.new(0 / 0, 0, 0), SIDE_A), "malformed", "NaN")
		expect.equal(
			StillpointMath.pickTargetReason(Vector3.new(math.huge, 0, 0), SIDE_A),
			"malformed",
			"inf"
		)
		expect.equal(StillpointMath.pickTargetReason("x", SIDE_A), "malformed", "not a Vector3")
	end)

	-- T-268 K3: the pick deadline counts the hitter's uplink. pickGrace = clamp(max(press shift, delay estimate), 0,
	-- MaxRewind); "late" is realNow >= untilT + grace, so a click made before the countdown's end arrives in time.
	test("T-268 K3: pickGrace and the late bound with the hitter's uplink", function()
		local R = Config.Net.MaxRewind
		expect.equal(StillpointMath.pickGrace(0, nil, R), 0, "no lag, no estimate: 0")
		expect.near(StillpointMath.pickGrace(0.12, nil, R), 0.12, 1e-9, "press shift alone")
		expect.near(StillpointMath.pickGrace(0.05, 0.12, R), 0.12, 1e-9, "the larger: the estimate")
		expect.near(StillpointMath.pickGrace(0.15, 0.1, R), 0.15, 1e-9, "the larger: the press shift")
		expect.near(StillpointMath.pickGrace(0.25, 0.3, R), R, 1e-9, "capped at MaxRewind (lag 0.3)")
		expect.near(StillpointMath.pickGrace(math.huge, nil, R), R, 1e-9, "+inf capped")
		expect.equal(StillpointMath.pickGrace(0 / 0, nil, R), 0, "NaN shift: 0")
		expect.near(StillpointMath.pickGrace(0 / 0, 0.1, R), 0.1, 1e-9, "NaN shift, estimate kept")
		expect.equal(StillpointMath.pickGrace(-1, -2, R), 0, "negative: 0")
		expect.equal(StillpointMath.pickGrace(0.1, 0.1, 0 / 0), 0, "NaN cap: 0")
		-- the audit's case: L 0.12, a click 0.1 s before the countdown's end arrives 0.02 s after it
		local untilT, L = 12, 0.12
		local grace = StillpointMath.pickGrace(L, L, R)
		local function reason(realNow: number, g: number?): string?
			return StillpointMath.pickReason({
				frozen = true,
				isHitter = true,
				realNow = realNow,
				untilT = untilT,
				grace = g,
				targetReason = nil,
				hasPath = true,
			})
		end
		expect.equal(reason(untilT - 0.1 + L, grace), nil, "click 0.1 s left at L 0.12: in time")
		expect.equal(reason(untilT - 1e-3 + L, grace), nil, "click on the last ms: in time")
		expect.equal(reason(untilT + grace, grace), "late", "at untilT + grace: late")
		expect.equal(reason(untilT + grace + 0.05, grace), "late", "past it: late")
		-- mutant (today's deadline, no grace): the same click is refused
		expect.equal(reason(untilT - 0.1 + L, nil), "late", "mutant (grace ignored): the audit's refusal")
		expect.equal(reason(untilT - 0.1 + L, 0), "late", "mutant (grace 0): refused")
		-- the grace never helps a click made after the countdown at the estimated uplink
		expect.equal(reason(untilT + 0.01 + L, grace), "late", "a click after the countdown: late")
	end)

	-- T-268 K3 wiring: the server holds the clock until holdUntil = untilT + pickGrace(d, the hitter's delay estimate),
	-- judges "late" with the same grace, times out at holdUntil, and keeps untilT (the countdown) in Net.Freeze.
	test("T-268 K3 wiring: TechniqueService grace / holdUntil, RootReportService:Delay", function()
		local fs = require("@lune/fs")
		local tech = fs.readFile("src/server/Services/TechniqueService.luau")
		local rrs = fs.readFile("src/server/Services/RootReportService.luau")
		local function body(src: string, fn: string): string
			local i = string.find(src, fn, 1, true) :: number
			expect.truthy(i ~= nil, fn)
			return string.sub(src, i, string.find(src, "\nend\n", i, true) :: number)
		end
		local function has(src: string, needle: string, label: string)
			expect.truthy(string.find(src, needle, 1, true) ~= nil, label)
		end
		local sf = body(tech, "local function startFreeze(")
		local g = string.find(sf, "StillpointMath.pickGrace(", 1, true)
		local f = string.find(sf, "GameClock.freeze(holdUntil, shift)", 1, true)
		expect.truthy(g and f and g < f, "startFreeze: the grace before the freeze, which holds to holdUntil")
		has(
			sf,
			"if Actors.isBot(player) then nil else RootReportService:Delay(player)",
			"humans: the delay estimate"
		)
		has(
			sf,
			"Config.Net.MaxRewind\n\t)\n\tlocal holdUntil = untilT + grace",
			"capped; holdUntil = untilT + grace"
		)
		has(sf, "grace = grace,\n\t\tholdUntil = holdUntil,", "the state keeps both")
		expect.equal(select(2, string.gsub(sf, "GameClock%.freeze%(", "")), 1, "one freeze call")
		-- Net.Freeze keeps the countdown's untilT (not the hold end)
		has(sf, "\t\tuntilT = untilT,\n\t\tside = state.side,", "Net.Freeze untilT = the pick deadline")
		local pick = body(tech, "local function onPick(")
		has(pick, "grace = if state then state.grace else 0", "onPick: late judged with the grace")
		local step = body(tech, "local function step(")
		has(step, "GameClock.realNow() >= state.holdUntil", "step: the timeout at holdUntil")
		expect.truthy(
			string.find(step, "state.untilT", 1, true) == nil,
			"step: not at untilT (the old bound)"
		)
		local d = body(rrs, "function RootReportService:Delay(")
		has(d, "state.delay", "Delay reads the HistoryStamp estimate")
	end)

	-- R-041: a straight path 0.10 stud outside a grounded receiver's x1 receive box (ball radius included), along the
	-- box's largest axis: red with hitbox x1, blue once the receiver's Zone is active at the freeze instant.
	test("coverage: a receiver in Zone covers a path 0.10 stud outside its x1 box", function()
		local root = facingMinusX(Vector3.new(34, STANDING_Y, 12))
		local cf, size = TouchMath.receiveBox(root, 1)
		local r = BallSim.radius()
		-- a = the largest local axis (offset), b = another axis (the path runs along it, through the box's middle).
		local axes = { Vector3.xAxis, Vector3.yAxis, Vector3.zAxis }
		local extents = { size.X, size.Y, size.Z }
		local a = 1
		for i = 2, 3 do
			if extents[i] > extents[a] then
				a = i
			end
		end
		local b = if a == 1 then 2 else 1
		local offset = axes[a] * (extents[a] / 2 + r + 0.10)
		local from = cf:PointToWorldSpace(offset - axes[b] * (extents[b] + 2))
		local to = cf:PointToWorldSpace(offset + axes[b] * (extents[b] + 2))
		local path = Trajectory.new(from, to - from, 0, nil, 1e-9, 0)
		local segments = Config.Techniques.Stillpoint.PathSegments
		local function covered(mult: number): string?
			local d: StillpointMath.Defender =
				{ root = root, block = false, receive = true, hitboxMult = mult }
			return StillpointMath.pathCoveredByPrepared(path, StillpointMath.prepare({ d }), segments, 1)
		end
		expect.truthy(0.075 * extents[a] > 0.10, "x1.15 grows that half-extent by more than 0.10")
		expect.equal(covered(1), nil, "x1: red")
		local gameT = 500
		local inZone = StillpointMath.zoneHitboxMult(gameT + 3, gameT)
		expect.equal(
			inZone,
			Config.Zone.HitboxMultiplier,
			"NetZoneUntil after the freeze instant -> Zone hitbox"
		)
		expect.equal(covered(inZone), "receive", "in Zone: blue")
		expect.equal(StillpointMath.zoneHitboxMult(0, gameT), 1, "0 = inactive")
		expect.equal(StillpointMath.zoneHitboxMult(gameT, gameT), 1, "ended exactly at the freeze instant")
		expect.equal(StillpointMath.zoneHitboxMult(nil, gameT), 1, "no attribute")
		expect.equal(StillpointMath.zoneHitboxMult("9e9", gameT), 1, "not a number")
		-- A-043: the same path with the receiver's box not counting (airborne) is red even in Zone.
		local airborne: StillpointMath.Defender =
			{ root = root, block = false, receive = false, hitboxMult = inZone }
		expect.equal(
			StillpointMath.pathCoveredByPrepared(path, StillpointMath.prepare({ airborne }), segments, 1),
			nil,
			"airborne, not blocking: covers nothing"
		)
	end)

	-- R-041: the client's pick state (send -> reject -> re-send; send -> accept -> no more; send -> timeout -> re-send).
	test("pick state table: reject, accept, timeout, interval", function()
		local timeout, interval = 1, 0.1
		local s = StillpointMath.newPickState()
		expect.equal(StillpointMath.canSendPick(s, 0, timeout, interval), true, "first click sends")
		StillpointMath.pickSent(s, 0)
		expect.equal(StillpointMath.canSendPick(s, 0.5, timeout, interval), false, "waiting: no second send")
		StillpointMath.pickAnswered(s, false)
		expect.equal(StillpointMath.canSendPick(s, 0.5, timeout, interval), true, "rejected: may send again")
		StillpointMath.pickSent(s, 0.5)
		StillpointMath.pickAnswered(s, false)
		expect.equal(
			StillpointMath.canSendPick(s, 0.55, timeout, interval),
			false,
			"within PickInterval of the last send"
		)
		expect.equal(StillpointMath.canSendPick(s, 0.65, timeout, interval), true, "after PickInterval")
		StillpointMath.pickSent(s, 0.65)
		StillpointMath.pickAnswered(s, true)
		expect.equal(StillpointMath.canSendPick(s, 5, timeout, interval), false, "accepted: no more sends")
		StillpointMath.pickAnswered(s, false)
		expect.equal(s.phase, "accepted", "a late reject doesn't undo an accept")

		local t = StillpointMath.newPickState()
		StillpointMath.pickSent(t, 10)
		expect.equal(StillpointMath.canSendPick(t, 10.99, timeout, interval), false, "no answer yet")
		expect.equal(
			StillpointMath.canSendPick(t, 11, timeout, interval),
			true,
			"no answer within the timeout"
		)
	end)

	-- R-048: the freeze payload -> map defenders (player / bot / dummy, side filter, motion, Zone, malformed rows).
	test("defendersFromPayload table", function()
		local grav = { g = 196.2, w = 24, c = 0.5 }
		local up = Vector3.new(0, 40, 0)
		local payload: { [string]: any } = {
			["101"] = { -- player, grounded receiver, Zone until 5
				pos = Vector3.new(30, STANDING_Y, 4),
				vel = Vector3.new(6, 0, 0),
				facing = Vector3.new(-1, 0, 0),
				airborne = false,
				block = false,
				zoneUntil = 5,
				standY = STANDING_Y,
			},
			["-1"] = { -- bot, rising blocker
				pos = Vector3.new(1.5, 6, 0),
				vel = up,
				facing = Vector3.new(-1, 0, 0),
				airborne = true,
				block = true,
				zoneUntil = 0,
				standY = STANDING_Y,
			},
			["-2"] = { -- bot, airborne without speed (apex): no motion
				pos = Vector3.new(2, 9, 5),
				vel = Vector3.zero,
				airborne = true,
				block = true,
			},
			["dummy:Receiver1"] = { pos = Vector3.new(40, STANDING_Y, -8), vel = Vector3.zero, block = false },
			["102"] = { pos = Vector3.new(-20, STANDING_Y, 0), vel = Vector3.zero }, -- hitter's side: skipped
			["bad1"] = { pos = "x", vel = Vector3.zero },
			["bad2"] = 7,
		}
		local defs = StillpointMath.defendersFromPayload(payload, SIDE_A, 2, grav)
		expect.equal(#defs, 4, "player + 2 bots + dummy (hitter's side and malformed skipped)")
		-- Sorted by key: "-1", "-2", "101", "dummy:Receiver1".
		local bot, apex, player, dummy = defs[1], defs[2], defs[3], defs[4]
		expect.truthy(bot.block and not bot.receive, "rising bot: block, no receive")
		local m = bot.motion :: StillpointMath.Motion
		expect.truthy(m ~= nil, "rising bot moves")
		expect.equal(m.vel, up)
		expect.equal(m.floorY, STANDING_Y)
		expect.equal(m.g, 196.2)
		expect.equal(apex.motion, nil, "no speed -> no motion")
		expect.equal(apex.root.Position, Vector3.new(2, 9, 5))
		expect.truthy(
			apex.root.LookVector:FuzzyEq(Vector3.new(-1, 0, 0), 1e-6),
			"default facing toward the hitter"
		)
		expect.truthy(player.receive and not player.block, "grounded player: receive only")
		expect.equal(player.motion, nil, "grounded -> no motion even with speed")
		expect.near(player.hitboxMult, Config.Zone.HitboxMultiplier, 1e-9, "Zone until 5 > gameT 2")
		expect.equal(dummy.hitboxMult, 1)
		expect.truthy(dummy.receive and not dummy.block, "standing dummy: receive")
		-- Zone already over at gameT 6.
		local late = StillpointMath.defendersFromPayload(payload, SIDE_A, 6, grav)
		expect.equal(late[3].hitboxMult, 1, "Zone over")
		expect.equal(#StillpointMath.defendersFromPayload(nil, SIDE_A, 0, grav), 0, "no payload")
		expect.equal(#StillpointMath.defendersFromPayload("x", SIDE_A, 0, grav), 0, "malformed payload")
	end)
end
