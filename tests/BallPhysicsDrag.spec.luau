--!strict
-- T-143 slice 1: the Ball Physics editor's drag handles, pure core (shared/BallPhysicsEdit solvers).
--   * landing handle: 3 modes x 5 floor targets (along the aim and sideways): the stored values (applied through the
--     real Tune.set) make the demo land within 0.1 stud of the target; the yaw points at it; only the landing slider's
--     paths change.
--   * peak handle: Receive (Arc + Drop holding the flight time + Power, T-150) and Spike / Set (pitch + Power, Q-090) x 5 (landing, apex) targets: apex and
--     landing within 0.1 stud.
--   * out of reach: a landing past the fastest shot snaps to the slider's max, reached = false, the landing is the max
--     shot's; a target past the yaw range is reached = false; a pass just past the net (bisection onto the net's jump)
--     is reached = false.
--   * sideways drag: the same distance along the aim at another sideways offset stores the same values (yaw only).
--   * the ball handle: aimFromDrag(contact + aim(yaw, pitch) x r) round-trips, clamps to the bars' ranges, keeps the
--     fallback on a degenerate drag; no solve ever writes Tune.
--   * mutations: a solver whose flight ignores the live Drop (gravity scale) or Curve (drag) is caught by the landing row.

local BallPhysicsEdit = require("../src/shared/BallPhysicsEdit")
local Config = require("../src/shared/Config")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

type Mode = BallPhysicsEdit.Mode
type Shot = BallPhysicsEdit.Shot

local C = Config.BallPhysicsEditor

local function shotOf(mode: Mode): Shot
	return { yaw = 0, pitch = (C.DefaultPitch :: any)[mode], charge = 1 }
end

-- The real flight with a solve's changes stored through Tune.set (not the solver's own layer), Tune reset after.
local function stored(mode: Mode, s: BallPhysicsEdit.Solve): BallPhysicsEdit.Flight
	for _, c in s.changes do
		local ok = Tune.set(c.path, c.value)
		assert(ok, `Tune.set {c.path}`)
	end
	local f = BallPhysicsEdit.flight(BallPhysicsEdit.demoShot(mode, s.shot.yaw, s.shot.pitch, s.shot.charge))
	for _, c in s.changes do
		Tune.reset(c.path)
	end
	return f
end

local function flatGap(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- (along the +X aim, sideways Z) offsets from the contact, all reachable at the default feel.
local LANDINGS: { [string]: { { number } } } = {
	Spike = { { 36, 0 }, { 42, -6 }, { 50, 5 }, { 58, 10 }, { 66, -12 } },
	Set = { { 20, 0 }, { 30, -4 }, { 44, 6 }, { 55, -10 }, { 70, 3 } },
	Receive = { { 20, 0 }, { 28, 5 }, { 34, -6 }, { 40, 8 }, { 38, -3 } }, -- the net is 45 out: a pass past it is caught (out-of-reach row)
}

-- (landing along the aim, apex height) per mode.
local PEAKS: { [string]: { { number } } } = {
	-- T-227: the Arc slider runs 0.25 x .. 70 / 40.598 of the fitted ArcHeight, so the apexes sit above contact 3 + 10.15
	-- (were 10 / 14 / 19 / 24 / 30 on ArcHeight 16)
	Receive = { { 30, 16 }, { 30, 22 }, { 34, 30 }, { 40, 42 }, { 26, 55 } },
	Set = { { 40, 15 }, { 40, 20 }, { 30, 25 }, { 45, 30 }, { 50, 35 } },
	Spike = { { 40, 21 }, { 40, 24 }, { 45, 28 }, { 50, 32 }, { 40, 36 } },
}

local function landingPaths(mode: Mode): { [string]: boolean }
	local key = "Power" -- T-150: every touch's launch slider
	local out: { [string]: boolean } = {}
	for _, p in (BallPhysicsEdit.slider(mode, key) :: BallPhysicsEdit.Slider).paths do
		out[p] = true
	end
	return out
end

-- Worst landing miss over every mode's LANDINGS, solved with `opts` (the mutations swap the flight).
local function worstLanding(opts: ((Mode) -> BallPhysicsEdit.SolveOpts?)?): (number, string)
	local worst, at = 0, ""
	for _, mode in BallPhysicsEdit.MODES do
		local c = BallPhysicsEdit.contact(mode)
		for _, t in LANDINGS[mode] do
			local target = Vector3.new(c.X + t[1], 0, c.Z + t[2])
			local s =
				BallPhysicsEdit.solveLanding(mode, shotOf(mode), target, if opts then opts(mode) else nil)
			local miss = flatGap(stored(mode, s).landPos, target)
			if miss > worst then
				worst, at = miss, `{mode} ({t[1]}, {t[2]})`
			end
		end
	end
	return worst, at
end

return function(test)
	test(
		"T-143: landing handle: 3 modes x 5 targets land within 0.1 stud, yaw at the target, landing paths only",
		function()
			Tune.resetAll()
			for _, mode in BallPhysicsEdit.MODES do
				local c = BallPhysicsEdit.contact(mode)
				local mine = landingPaths(mode)
				for _, t in LANDINGS[mode] do
					local target = Vector3.new(c.X + t[1], 0, c.Z + t[2])
					local s = BallPhysicsEdit.solveLanding(mode, shotOf(mode), target)
					local label = `{mode} ({t[1]}, {t[2]})`
					expect.truthy(s.reached, `{label} reached`)
					expect.near(s.shot.yaw, math.deg(math.atan2(-t[2], t[1])), 1e-9, `{label} yaw`)
					expect.equal(s.shot.pitch, shotOf(mode).pitch, `{label} pitch kept`)
					expect.truthy(#s.changes > 0, `{label} changes`)
					for _, ch in s.changes do
						expect.truthy(mine[ch.path], `{label}: {ch.path} is not a landing path`)
					end
					local f = stored(mode, s)
					expect.near(flatGap(f.landPos, target), 0, 0.1, `{label} lands on the target`)
					expect.near(
						flatGap(s.flight.landPos, f.landPos),
						0,
						1e-6,
						`{label} drawn flight = stored flight`
					)
				end
			end
			expect.near(select(1, worstLanding()), 0, 0.1, "worst")
		end
	)

	test(
		"T-143 / T-150 / T-155: peak handle: Receive Arc + Power (one ball: the time follows the arc), Spike / Set pitch + Power: apex and landing within 0.1 stud",
		function()
			Tune.resetAll()
			for _, mode in BallPhysicsEdit.MODES do
				for _, t in PEAKS[mode] do
					local along, apexY = t[1], t[2]
					local label = `{mode} (along {along}, apex {apexY})`
					local s = BallPhysicsEdit.solvePeakAndLanding(mode, shotOf(mode), along, apexY)
					expect.truthy(s.reached, `{label} reached`)
					local f = stored(mode, s)
					expect.near(BallPhysicsEdit.peakOf(f).Y, apexY, 0.1, `{label} apex`)
					expect.near(
						BallPhysicsEdit.alongDistance(mode, s.shot.yaw, f.landPos),
						along,
						0.1,
						`{label} landing`
					)
					if mode == "Receive" then
						expect.equal(s.shot.pitch, shotOf(mode).pitch, `{label}: receive pitch kept`)
						expect.truthy(
							s.values.Arc ~= nil and s.values.Power ~= nil and s.values.Drop == nil,
							`{label}: Arc + Power, no Drop (T-155 one ball)`
						)
						-- T-155: one gravity, so a higher arc flies longer (T-150 held the time with the Receive Drop)
						local f0 =
							BallPhysicsEdit.flight(BallPhysicsEdit.demoShot(mode, 0, shotOf(mode).pitch, 1))
						local span, span0 =
							f.landTime - f.segments[1].startTime, f0.landTime - f0.segments[1].startTime
						local peak0 = BallPhysicsEdit.peakOf(f0).Y
						if math.abs(apexY - peak0) > 0.5 then
							expect.truthy(
								(span > span0) == (apexY > peak0),
								`{label}: higher arc, longer flight ({span} vs {span0})`
							)
						end
					else
						expect.truthy(
							s.values.Power ~= nil and s.values.Drop == nil and s.values.BallSpeed == nil,
							`{label}: Power only (Q-090)`
						)
						expect.truthy(
							s.shot.pitch >= C.PeakPitchMin and s.shot.pitch <= C.PeakPitchMax,
							`{label}: pitch in range`
						)
					end
				end
			end
		end
	)

	test(
		"T-143: out of reach: snaps to the slider's end, reached = false; past the yaw range = false",
		function()
			Tune.resetAll()
			for _, mode in BallPhysicsEdit.MODES do
				local c = BallPhysicsEdit.contact(mode)
				local key = "Power" -- T-150: every touch's launch slider
				local slider = BallPhysicsEdit.slider(mode, key) :: BallPhysicsEdit.Slider
				local far = BallPhysicsEdit.solveLanding(mode, shotOf(mode), Vector3.new(c.X + 2000, 0, c.Z))
				expect.equal(far.reached, false, `{mode} far: reached`)
				expect.near(far.values[key], slider.max, 1e-12, `{mode} far: snapped to max`)
				local maxed = BallPhysicsEdit.flight(Tune.withOverrides(
					(function()
						local m = {}
						for _, ch in BallPhysicsEdit.changes(mode, key, slider.max) do
							m[ch.path] = ch.value
						end
						return m
					end)(),
					BallPhysicsEdit.demoShot,
					mode,
					0,
					shotOf(mode).pitch,
					1
				))
				expect.near(
					flatGap(stored(mode, far).landPos, maxed.landPos),
					0,
					1e-6,
					`{mode} far: the max shot's landing`
				)
				-- 80 degrees to the side: past YawRange
				local side =
					BallPhysicsEdit.solveLanding(mode, shotOf(mode), Vector3.new(c.X + 5, 0, c.Z - 30))
				expect.equal(side.reached, false, `{mode} past the yaw range`)
				expect.near(math.abs(side.shot.yaw), C.YawRange, 1e-9, `{mode} yaw clamped`)
			end
			-- a pass dropped just past the net: the sign change is the net's jump, not the target -> out of reach
			-- T-227: on a low arc (ArcHeight 16, the pre-T-227 pass): the fitted 40.6-stud arc clears the net at every Power,
			-- so there is no net jump to find there
			Tune.withOverrides({ ["Receive.ArcHeight"] = 16, ["Receive.ArcHeightSteep"] = 16 }, function()
				local rc = BallPhysicsEdit.contact("Receive")
				local net = BallPhysicsEdit.solveLanding(
					"Receive",
					shotOf("Receive"),
					Vector3.new(rc.X + 48, 0, rc.Z)
				)
				expect.equal(net.reached, false, "Receive just past the net: reached")
				expect.truthy(
					flatGap(net.flight.landPos, Vector3.new(rc.X + 48, 0, rc.Z)) > C.SolveTolerance,
					"really missed"
				)
			end)
		end
	)

	test("T-143: sideways drag = yaw only: same distance along the aim stores the same values", function()
		Tune.resetAll()
		for _, mode in BallPhysicsEdit.MODES do
			local c = BallPhysicsEdit.contact(mode)
			local along = LANDINGS[mode][3][1]
			local ref: BallPhysicsEdit.Solve? = nil
			for _, yaw in { 0, 15, -30, 45 } do
				local a = math.rad(yaw)
				local target = Vector3.new(c.X + along * math.cos(a), 0, c.Z - along * math.sin(a))
				local s = BallPhysicsEdit.solveLanding(mode, shotOf(mode), target)
				expect.near(s.shot.yaw, yaw, 1e-6, `{mode} yaw {yaw}`)
				if ref then
					expect.equal(#s.changes, #ref.changes, `{mode} yaw {yaw}: same paths`)
					for i, ch in s.changes do
						expect.equal(ch.path, ref.changes[i].path, `{mode} yaw {yaw}: path {i}`)
						-- T-244: 2e-3 (was 1e-3): the solver's own convergence; on the new receive contact the -30 yaw
						-- solve of LongDistance lands 0.0010 off (55.7559 vs 55.7569, 2e-5 of the value)
						expect.near(ch.value, ref.changes[i].value, 2e-3, `{mode} yaw {yaw}: {ch.path}`)
					end
				else
					ref = s
				end
			end
		end
	end)

	test(
		"T-143: ball handle: aimFromDrag round-trips aim(yaw, pitch), clamps, degenerate keeps the fallback; no solve writes Tune",
		function()
			Tune.resetAll()
			for _, mode in BallPhysicsEdit.MODES do
				local c = BallPhysicsEdit.contact(mode)
				for _, yaw in { -50, -10, 0, 25, 60 } do
					for _, pitch in { -70, -12, 0, 30, 75 } do
						local y, p =
							BallPhysicsEdit.aimFromDrag(mode, c + BallPhysicsEdit.aim(yaw, pitch) * 4, 99, 99)
						expect.near(y, yaw, 1e-3, `{mode} yaw {yaw} pitch {pitch}`)
						expect.near(p, pitch, 1e-3, `{mode} pitch {pitch} yaw {yaw}`)
					end
				end
				local y1 = BallPhysicsEdit.aimFromDrag(mode, c + Vector3.new(1, 0, -10), 0, 0)
				expect.equal(y1, C.YawRange, `{mode} yaw clamp`)
				local _, p1 = BallPhysicsEdit.aimFromDrag(mode, c + Vector3.new(0.01, -10, 0), 0, 0)
				expect.equal(p1, -C.PitchDown, `{mode} pitch-down clamp`)
				local y2, p2 = BallPhysicsEdit.aimFromDrag(mode, c, 7, 8)
				expect.truthy(y2 == 7 and p2 == 8, `{mode} degenerate drag keeps the fallback`)
			end
			local before = Tune.snapshot()
			for _, mode in BallPhysicsEdit.MODES do
				local c = BallPhysicsEdit.contact(mode)
				BallPhysicsEdit.solveLanding(mode, shotOf(mode), Vector3.new(c.X + 30, 0, c.Z + 3))
				BallPhysicsEdit.solvePeakAndLanding(mode, shotOf(mode), 35, c.Y + 12)
			end
			local after = Tune.snapshot()
			for path, v in after do
				expect.equal(v, before[path], `{path} unchanged by a solve`)
			end
			for path in before do
				expect.truthy(after[path] ~= nil, `{path} still set`)
			end
		end
	)

	test(
		"T-143 mutations: a solver whose flight ignores the live Drop or Curve misses the landing",
		function()
			-- T-155: the live feel paths are the Spin (Drop: Spike's; 0 elsewhere -> +0.3) and the drag (Spike's
			-- override, the one Ball.Drag for Set / Receive)
			local function pathOf(mode: Mode, part: string): string
				if part == "Drag" and mode ~= "Spike" then
					return "Ball.Drag"
				end
				return `BallFeel.{mode}.{part}`
			end
			for _, part in { "Spin", "Drag" } do
				Tune.resetAll()
				-- the live feel differs from Config: Spin x 1.5 (+0.3 where it is 0), or Curve to 0.5 above its default
				for _, mode in BallPhysicsEdit.MODES do
					local path = pathOf(mode, part)
					local d = TuneList.defaultOf(path) :: number
					local v = if part == "Drag" then d + 0.5 elseif d > 0 then d * 1.5 else 0.3
					assert(Tune.set(path, v), path)
				end
				local good = worstLanding()
				expect.near(good, 0, 0.1, `{part}: the real solver still lands with the live feel`)
				local bad, at = worstLanding(function(mode: Mode): BallPhysicsEdit.SolveOpts?
					local path = pathOf(mode, part)
					return {
						flightOf = function(m: Mode, shot: Shot): BallPhysicsEdit.Flight
							return Tune.withOverrides(
								{ [path] = TuneList.defaultOf(path) :: number },
								function()
									return BallPhysicsEdit.flight(
										BallPhysicsEdit.demoShot(m, shot.yaw, shot.pitch, shot.charge)
									)
								end
							)
						end,
					}
				end)
				expect.truthy(bad > 0.5, `{part} mutation caught (worst miss {bad} at {at})`)
			end
			Tune.resetAll()
		end
	)
end
