--!strict
-- T-225 (human 8:55 / 9:00 / 9:13 / 9:17 / 9:27 AM PST Dec 6, GDD 3.5): the set hitbox from his editor (Depth 4.4,
-- Height 4.9, BoxUp 2.3) and the set lift model fitted to his timed full sets (tests/SetFit, tools/set_fit):
--   launch pitch = look + lift, full speed piecewise linear in the look; T-242 (exact human timings, Dec 7): three
--   knots, level (Set.Lift, Set.MaxSpeedLevel), Set.LiftFade (Set.LiftMid, Set.MaxSpeedMid) and straight up (0,
--   Set.MaxSpeed); a charge lerps from Set.MinSpeed (the tap) to the full speed.
-- Rows: the fit = Config; (A) / (B) / (C) through the live buildSet, each exact (+-0.005 s, +-0.05 stud); the pitch map
-- (monotonic, continuous at 0, LiftFade and 90, 90 -> 90, the inverse, also at the clamp's extremes); the R mirror;
-- setLaunchFor's round trip (the bots' look = the inverse of the lift) and its bound; the box. Mutants: Lift 0 -> (A)
-- fails; no inverse in setLaunchFor -> the round trip fails; MaxSpeedMid 63.5 -> (B) fails; T-225's one least-
-- squared speed (no middle knot: LiftMid 0, MaxSpeedMid = MaxSpeed 94.936) -> (B) and (C) fail their times.
-- T-242 refit (human 9:35 PM Dec 7, one launch for every contact): (D) standing level across 61.0 in 1.167 s ->
-- Lift / MaxSpeedLevel, (C) standing at the max look up (Set.TopLook = Camera.MaxPitch 80) 26.0 forward in 2.610 s ->
-- LiftTop / MaxSpeed, (B) kept; (A) and the half-power / jump level checks printed (report only). Mutants: the
-- pre-refit level knot fails (D); the pre-refit top knot (TopLook 90, LiftTop 0, MaxSpeed 92.846065) fails (C).

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local SetFit = require("./SetFit")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local POS_EPS = 1e-3 -- Lune's Vector3 is float32 (~1e-5 at 60 studs)

local function readout(name: string): SetFit.Readout
	for _, r in SetFit.readouts() do
		if string.sub(r.name, 1, #name) == name then
			return r
		end
	end
	error(`no readout {name}`)
end

local function aimAt(pitchDeg: number, yawDeg: number?): Vector3
	local p, y = math.rad(pitchDeg), math.rad(yawDeg or 0)
	return Vector3.new(math.cos(p) * math.cos(y), math.sin(p), math.cos(p) * math.sin(y))
end

-- the set from `contact` (a live ball there at SetFit.T0) with the bot's inputs: aim = facing = `look`, F
local function setWith(contact: Vector3, look: Vector3, charge: number, power: number?): Trajectory.Trajectory
	local old = Trajectory.new(contact, Vector3.new(0, -10, 0), SetFit.T0)
	return TouchMath.buildSet(old, SetFit.T0, look, look, false, power or 1, charge)
end

-- the round-trip grid: launches from two contacts, pitch -15..80, three yaws, three flight times; returns the worst
-- direction / velocity error of buildSet(setLaunchFor's look, charge) against the solved launch and the worst miss
local function roundTrip(useInverse: boolean): (number, number, number)
	local g, k = BallSim.feelFor("Set")
	local worstDir, worstMiss, rows = 0, 0, 0
	for _, contact in { Vector3.new(-6, 5.3, 2), Vector3.new(-61, 18.3, 0) } do
		for pitch = -15, 80, 5 do
			for _, yaw in { 0, 35, -70 } do
				for _, flight in { 0.5, 0.9, 1.3 } do
					-- a launch at 75 % of that pitch's reach band, so it is in range
					local launchDir = aimAt(pitch, yaw)
					local look0 = TouchMath.setLookFor(launchDir) :: Vector3
					local lo = BallSim.ballSpeed(Config.Set.MinSpeed)
					local hi = BallSim.ballSpeed(TouchMath.setFullSpeed(TouchMath.pitchDegrees(look0)))
					local v = launchDir * (lo + 0.75 * (hi - lo))
					local target = Trajectory.positionAt(Trajectory.new(contact, v, 0, nil, g, k), flight)
					local look, charge = TouchMath.setLaunchFor(contact, target, flight)
					if look and charge then
						rows += 1
						local used = if useInverse
							then look
							else (BallSim.solveLaunch(contact, target, flight, g, k)).Unit
						local set = setWith(contact, used, charge)
						worstDir = math.max(worstDir, (set.v0.Unit - v.Unit).Magnitude)
						local at = Trajectory.positionAt(set, SetFit.T0 + flight)
						worstMiss = math.max(worstMiss, (at - target).Magnitude)
					end
				end
			end
		end
	end
	return worstDir, worstMiss, rows
end

return function(test)
	test("T-225: the box is the human's editor values, read from Config by setBox", function()
		expect.equal(Config.Set.BoxSize.Depth, 4.4, "Depth (human 8:55 AM)")
		expect.equal(Config.Set.BoxSize.Height, 4.9, "Height (human 8:55 AM)")
		expect.equal(Config.Set.BoxUp, 2.3, "BoxUp (human 8:55 AM)")
		local root = CFrame.new(Vector3.new(3, 3, -2))
		local box, size = TouchMath.setBox(root, 1)
		expect.vecNear(
			size,
			Vector3.new(Config.Set.BoxSize.Width, Config.Set.BoxSize.Height, Config.Set.BoxSize.Depth),
			1e-6,
			"size"
		)
		expect.near(box.Position.Y - root.Position.Y, Config.Set.BoxUp, 1e-6, "centre up")
	end)

	test(
		"T-242: the fit (tools/set_fit) = Config: (D) -> Lift / MaxSpeedLevel, (B) -> LiftMid / MaxSpeedMid, (C) -> LiftTop / MaxSpeed",
		function()
			local s = SetFit.scenes()
			print(
				string.format(
					"    jump contact %.3f (apex rise %.3f + STANDING_Y + BoxUp), standing contact %.3f",
					s.jumpContact.Y,
					s.apexRise,
					s.standContact.Y
				)
			)
			local lift, level = SetFit.fitLevel()
			local liftMid, mid = SetFit.fitMid()
			local liftTop, up = SetFit.fitTop()
			print(
				string.format(
					"    fit: Lift %.6f, MaxSpeedLevel %.6f, LiftMid %.6f, MaxSpeedMid %.6f, LiftTop %.6f, MaxSpeed %.6f",
					lift,
					level,
					liftMid,
					mid,
					liftTop,
					up
				)
			)
			expect.near(Config.Set.Lift, lift, 1e-5, "Set.Lift = (D)'s launch pitch")
			expect.near(Config.Set.MaxSpeedLevel, level, 1e-5, "Set.MaxSpeedLevel = (D)'s speed")
			expect.near(Config.Set.LiftMid, liftMid, 1e-5, "Set.LiftMid = (B)'s launch pitch - 45")
			expect.near(Config.Set.MaxSpeedMid, mid, 1e-5, "Set.MaxSpeedMid = (B)'s speed")
			expect.near(Config.Set.LiftTop, liftTop, 1e-5, "Set.LiftTop = (C)'s launch pitch - TopLook")
			expect.near(Config.Set.MaxSpeed, up, 1e-5, "Set.MaxSpeed = (C)'s speed")
			expect.near(Config.Set.LiftFade, 45, 1e-12, "LiftFade 45: the middle knot is the 45° look")
			expect.equal(Config.Set.TopLook, Config.Camera.MaxPitch, "TopLook = the camera's max look up")
		end
	)

	test(
		"T-242 refit: (D) a full standing set at a level look lands 61.0 studs across in 1.167 s (+-0.005 s, +-0.05 stud)",
		function()
			local r = readout("(D)")
			print(
				string.format("    (D) z %.4f (want %.4f), %.4f s (his 1.167)", SetFit.along(r), r.wantX, r.t)
			)
			expect.near(SetFit.along(r), r.wantX, SetFit.TOL_X, "(D) across the court")
			expect.near(r.land.X, r.traj.p0.X, 1e-3, "(D) straight across")
			expect.near(r.t, SetFit.TIME_D, SetFit.TOL_T, "(D) time")
			-- mutant: the pre-refit level knot (T-225 (A): Lift 21.5459, MaxSpeedLevel 86.2445) -> 65.9 in 1.056 s
			Tune.withOverrides({ ["Set.Lift"] = 21.5459, ["Set.MaxSpeedLevel"] = 86.2445 }, function()
				local m = readout("(D)")
				print(string.format("    pre-refit level knot: z %.3f, %.4f s", SetFit.along(m), m.t))
				expect.truthy(
					math.abs(SetFit.along(m) - m.wantX) > 1,
					`old level knot caught: z {SetFit.along(m)}`
				)
				expect.truthy(math.abs(m.t - SetFit.TIME_D) > 0.05, `old level knot caught: {m.t} s`)
			end)
			-- mutant: no lift -> a level set flies flat and lands far short
			Tune.withOverrides({ ["Set.Lift"] = 0 }, function()
				local m = readout("(D)")
				expect.truthy(math.abs(SetFit.along(m) - m.wantX) > 0.5, `Lift 0 caught: z {SetFit.along(m)}`)
			end)
		end
	)

	test(
		"T-242 refit (report only): (A)'s old row, the half-power look-up set and his jump level set",
		function()
			for _, name in { "(A)", "(half)", "(jump level)" } do
				local r = readout(name)
				print(
					string.format(
						"    %s: lands %.3f (his %.3f, %+.3f), %.4f s (his %.3f, %+.4f)",
						r.name,
						SetFit.along(r),
						r.wantX,
						SetFit.along(r) - r.wantX,
						r.t,
						r.wantT,
						r.t - r.wantT
					)
				)
				expect.truthy(r.t > 0, `{name} lands`)
			end
		end
	)

	test(
		"T-242: (B) a 45° full jump set lands on their back middle in 2.070 s (+-0.005 s, +-0.05 stud)",
		function()
			local r = readout("(B)")
			print(string.format("    (B) x %.4f (want %.4f), %.4f s (his 2.07)", r.land.X, r.wantX, r.t))
			expect.near(r.land.X, r.wantX, SetFit.TOL_X, "(B) back middle")
			expect.near(r.land.Z, 0, 1e-4, "(B) straight")
			expect.near(r.t, SetFit.TIME_B, SetFit.TOL_T, "(B) time")
			expect.near(
				TouchMath.pitchDegrees(r.traj.v0),
				45 + Config.Set.LiftMid,
				1e-3,
				"(B) launches LiftMid off the 45° look"
			)
			-- mutant: the 45° look's full speed back to T-225's 63.5 era value -> lands far short (T-242: (B) reads
			-- MaxSpeedMid; MaxSpeed is the top knot and leaves (B) alone)
			Tune.withOverrides({ ["Set.MaxSpeedMid"] = 63.5 }, function()
				local m = readout("(B)")
				expect.truthy(math.abs(m.land.X - m.wantX) > 0.5, `MaxSpeedMid 63.5 caught: x {m.land.X}`)
			end)
			Tune.withOverrides({ ["Set.MaxSpeed"] = 63.5 }, function()
				local m = readout("(B)")
				expect.near(m.land.X, m.wantX, SetFit.TOL_X, "(B) doesn't read the top knot")
			end)
		end
	)

	test(
		"T-242 refit: (C) a full standing set at the max look up lands 26.0 forward in 2.610 s (+-0.005 s, +-0.05 stud)",
		function()
			local r = readout("(C)")
			print(string.format("    (C) x %.4f (want %.4f), %.4f s (his 2.61)", r.land.X, r.wantX, r.t))
			expect.near(r.t, SetFit.TIME_C, SetFit.TOL_T, "(C) time")
			expect.near(r.land.X, r.wantX, SetFit.TOL_X, "(C) 26.0 forward")
			expect.near(r.land.Z, 0, 1e-4, "(C) centred")
			expect.near(
				TouchMath.pitchDegrees(r.traj.v0),
				Config.Set.TopLook + Config.Set.LiftTop,
				1e-3,
				"(C) launches LiftTop off the max look"
			)
			-- mutant: the pre-refit top knot (straight up, MaxSpeed 92.846065, no lift at 80) -> 28.6 forward in 2.575 s
			Tune.withOverrides(
				{ ["Set.TopLook"] = 90, ["Set.LiftTop"] = 0, ["Set.MaxSpeed"] = 92.846065 },
				function()
					local m = readout("(C)")
					print(string.format("    pre-refit top knot: x %.3f, %.4f s", m.land.X, m.t))
					expect.truthy(
						math.abs(m.t - SetFit.TIME_C) > SetFit.TOL_T,
						`old top knot caught: {m.t} s`
					)
					expect.truthy(math.abs(m.land.X - m.wantX) > 1, `old top knot caught: x {m.land.X}`)
				end
			)
			-- straight up (no camera reaches it; the map's end) stays vertical, R and any yaw
			local s = SetFit.scenes()
			for _, yaw in { 0, 90, 217 } do
				for _, back in { false, true } do
					local traj = SetFit.build(s.standContact, 90, back, yaw)
					expect.near(traj.v0.X, 0, 1e-4, `vertical x (yaw {yaw}, back {back})`)
					expect.near(traj.v0.Z, 0, 1e-4, `vertical z (yaw {yaw}, back {back})`)
				end
			end
		end
	)

	test(
		"T-242 mutation: T-225's one least-squared speed (no middle knot) fails (B) and (C)'s times",
		function()
			Tune.withOverrides({
				["Set.MaxSpeed"] = 94.936,
				["Set.MaxSpeedMid"] = 94.936,
				["Set.LiftMid"] = 0,
				["Set.TopLook"] = 90,
				["Set.LiftTop"] = 0,
			}, function()
				local b, c = readout("(B)"), readout("(C)")
				print(string.format("    T-225 fit: (B) %.4f s x %.3f, (C) %.4f s", b.t, b.land.X, c.t))
				expect.truthy(math.abs(b.t - SetFit.TIME_B) > SetFit.TOL_T, `(B) caught: {b.t} s`)
				expect.truthy(math.abs(c.t - SetFit.TIME_C) > SetFit.TOL_T, `(C) caught: {c.t} s`)
			end)
			-- the middle knot's lift alone at 0 (speed kept): (B) misses its spot or its time
			Tune.withOverrides({ ["Set.LiftMid"] = 0 }, function()
				local b = readout("(B)")
				expect.truthy(
					math.abs(b.t - SetFit.TIME_B) > SetFit.TOL_T
						or math.abs(b.land.X - b.wantX) > SetFit.TOL_X,
					`LiftMid 0 caught: {b.t} s, x {b.land.X}`
				)
			end)
		end
	)

	test(
		"T-225 / T-242: the pitch map is increasing, continuous at 0, LiftFade, TopLook and 90, 90 -> 90, and setLookPitch inverts it",
		function()
			local lift, fade, liftMid = Config.Set.Lift, Config.Set.LiftFade, Config.Set.LiftMid
			local top, liftTop = Config.Set.TopLook, Config.Set.LiftTop
			expect.near(TouchMath.setLaunchPitch(0), lift, 1e-12, "level -> Lift")
			expect.near(TouchMath.setLaunchPitch(fade), fade + liftMid, 1e-12, "LiftFade -> itself + LiftMid")
			expect.near(TouchMath.setLaunchPitch(top), top + liftTop, 1e-12, "TopLook -> itself + LiftTop")
			expect.near(TouchMath.setLaunchPitch(90), 90, 1e-12, "straight up stays straight up")
			expect.near(TouchMath.setLaunchPitch(-90), -90 + lift, 1e-12, "straight down, lifted")
			for _, at in { 0, fade, top, 90 - 1e-6 } do
				local a, b = TouchMath.setLaunchPitch(at - 1e-7), TouchMath.setLaunchPitch(at + 1e-7)
				expect.near(a, b, 1e-5, `continuous at {at}`)
				local sa, sb = TouchMath.setFullSpeed(at - 1e-7), TouchMath.setFullSpeed(at + 1e-7)
				expect.near(sa, sb, 1e-5, `full speed continuous at {at}`)
			end
			local last = -math.huge
			for i = -180, 180 do
				local look = i / 2
				local launch = TouchMath.setLaunchPitch(look)
				expect.truthy(launch > last, `increasing at {look}`)
				last = launch
				expect.near(TouchMath.setLookPitch(launch) :: number, look, 1e-9, `inverse at {look}`)
			end
			expect.equal(TouchMath.setLookPitch(-90 + lift - 1), nil, "steeper down than any look")
			expect.equal(TouchMath.setLookPitch(91), nil, "past vertical")
			-- the full speed: MaxSpeedLevel at / below level, MaxSpeedMid at LiftFade, MaxSpeed straight up, the tap unchanged
			expect.near(TouchMath.setFullSpeed(-30), Config.Set.MaxSpeedLevel, 1e-12, "below level")
			expect.near(TouchMath.setFullSpeed(0), Config.Set.MaxSpeedLevel, 1e-12, "level")
			expect.near(TouchMath.setFullSpeed(fade), Config.Set.MaxSpeedMid, 1e-12, "LiftFade")
			expect.near(TouchMath.setFullSpeed(top), Config.Set.MaxSpeed, 1e-12, "TopLook")
			expect.near(TouchMath.setFullSpeed(85), Config.Set.MaxSpeed, 1e-12, "past TopLook: flat")
			expect.near(TouchMath.setFullSpeed(90), Config.Set.MaxSpeed, 1e-12, "straight up")
			expect.near(TouchMath.setFullSpeed(nil), Config.Set.MaxSpeed, 1e-12, "nil = straight up")
			local w = (60 - fade) / (top - fade)
			expect.near(
				TouchMath.setFullSpeed(60),
				Config.Set.MaxSpeedMid + (Config.Set.MaxSpeed - Config.Set.MaxSpeedMid) * w,
				1e-9,
				"between LiftFade and TopLook: the lerp"
			)
			expect.near(
				TouchMath.setLaunchPitch(85),
				85 + liftTop * (90 - 85) / (90 - top),
				1e-9,
				"past TopLook: LiftTop fades to 0 straight up"
			)
			-- the clamp keeps the map increasing and invertible at the editor's extremes
			for _, o in
				{
					{ ["Set.Lift"] = 40, ["Set.LiftMid"] = -20 },
					{ ["Set.Lift"] = 0, ["Set.LiftMid"] = 20 },
					{ ["Set.Lift"] = 40, ["Set.LiftMid"] = 20, ["Set.LiftFade"] = 41 },
					{ ["Set.Lift"] = 10, ["Set.LiftMid"] = -20, ["Set.LiftFade"] = 90 },
					{ ["Set.LiftMid"] = 20, ["Set.LiftTop"] = -20 },
					{ ["Set.LiftMid"] = -20, ["Set.LiftTop"] = 9, ["Set.TopLook"] = 85 },
					{ ["Set.LiftTop"] = 9, ["Set.TopLook"] = 45 },
					{ ["Set.LiftTop"] = 9, ["Set.TopLook"] = 90 },
					{ ["Set.LiftMid"] = 20, ["Set.LiftTop"] = 9, ["Set.TopLook"] = 46 },
				}
			do
				Tune.withOverrides(o, function()
					local prev = -math.huge
					for i = -180, 180 do
						local look = i / 2
						local launch = TouchMath.setLaunchPitch(look)
						expect.truthy(launch > prev, `extreme: increasing at {look}`)
						prev = launch
						expect.near(
							TouchMath.setLookPitch(launch) :: number,
							look,
							1e-7,
							`extreme: inverse at {look}`
						)
					end
					expect.near(
						TouchMath.setLaunchPitch(90),
						90,
						1e-9,
						"extreme: straight up stays straight up"
					)
				end)
			end
			expect.near(TouchMath.setSpeed(0, 0), Config.Set.MinSpeed, 1e-12, "tap, level")
			expect.near(TouchMath.setSpeed(0, 90), Config.Set.MinSpeed, 1e-12, "tap, straight up")
		end
	)

	test("T-225: R mirrors the horizontal part of the lifted launch (same pitch, same speed)", function()
		for _, pitch in { -40, 0, 20, 45, 70 } do
			for _, yaw in { 0, 60, -135 } do
				local aim = aimAt(pitch, yaw)
				local old = Trajectory.new(Vector3.new(0, 8, 0), Vector3.new(0, -10, 0), SetFit.T0)
				local f = TouchMath.buildSet(old, SetFit.T0, Vector3.xAxis, aim, false, 1, 0.8)
				local b = TouchMath.buildSet(old, SetFit.T0, Vector3.xAxis, aim, true, 1, 0.8)
				expect.vecNear(b.v0, Vector3.new(-f.v0.X, f.v0.Y, -f.v0.Z), 1e-4, `pitch {pitch} yaw {yaw}`)
				expect.near(
					TouchMath.pitchDegrees(f.v0),
					TouchMath.setLaunchPitch(pitch),
					1e-3,
					`launch pitch {pitch} yaw {yaw}`
				)
			end
		end
	end)

	test(
		"T-225: setLaunchFor returns the look whose lifted set flies the solved path (round trip) + mutation",
		function()
			local dirErr, miss, rows = roundTrip(true)
			print(
				string.format(
					"    round trip: %d launches, worst dir %.2e, worst miss %.2e",
					rows,
					dirErr,
					miss
				)
			)
			expect.truthy(rows >= 200, `enough launches ({rows})`)
			expect.truthy(dirErr < 1e-5, `built = planned direction ({dirErr})`)
			expect.truthy(miss < POS_EPS, `passes the target ({miss})`)
			-- mutant: the solved launch direction handed over as the look (no inverse) -> lifted again, off the path
			local mDir, mMiss = roundTrip(false)
			expect.truthy(mDir > 1e-2 and mMiss > 0.5, `no inverse caught (dir {mDir}, miss {mMiss})`)
		end
	)

	test(
		"T-225 / T-242: setLaunchFor's upper bound is the look's full speed (its knot lerp when steep, MaxSpeedLevel when low)",
		function()
			local g, k = BallSim.feelFor("Set")
			local contact = Vector3.new(0, 10, 0)
			for _, pitch in { 5, 60 } do
				local launchDir = aimAt(pitch)
				local look = TouchMath.setLookFor(launchDir) :: Vector3
				local hi = BallSim.ballSpeed(TouchMath.setFullSpeed(TouchMath.pitchDegrees(look)))
				for _, f in { 0.99, 1.01 } do
					local target =
						Trajectory.positionAt(Trajectory.new(contact, launchDir * hi * f, 0, nil, g, k), 0.8)
					local l, c = TouchMath.setLaunchFor(contact, target, 0.8)
					if f < 1 then
						expect.truthy(
							l ~= nil and c ~= nil and (c :: number) > 0.97,
							`pitch {pitch}: in reach`
						)
					else
						expect.equal(l, nil, `pitch {pitch}: past the full speed -> nil`)
					end
				end
			end
			expect.near(
				TouchMath.setFullSpeed(90),
				Config.Set.MaxSpeed,
				1e-12,
				"straight-up bound = MaxSpeed"
			)
			expect.near(
				TouchMath.setFullSpeed(TouchMath.setLookPitch(5) :: number),
				Config.Set.MaxSpeedLevel,
				1e-12,
				"a 5° launch is a below-level look: MaxSpeedLevel"
			)
		end
	)
end
