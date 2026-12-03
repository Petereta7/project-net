--!strict
-- BallSim (T-006, T-010): acceptance launches, floor contact at radius, antenna faults, bounce.
-- Real Config (g = 80, net top 10.4 since T-060, ball radius 0.75, court half width 22.5).

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local G = 80
local T0 = 1000

return function(test)
	test = require("./BallTime1")(test, {
		"acceptance 1: clears the net, lands IN on side B",
		"T-030 / T-154: shadow size and transparency by height",
	})
	test("acceptance 1: clears the net, lands IN on side B", function()
		-- T-060: launched from y 13 (was 10) so it clears the 10.4 net
		local traj = Trajectory.new(Vector3.new(-20, 13, 0), Vector3.new(30, 25, 0), T0, nil, G)
		local cross = Trajectory.planeCrossTime(traj, "X", 0) :: number
		expect.near(Trajectory.positionAt(traj, cross).Y, 11.8889, 1e-3, "net crossing height")
		local plan = BallSim.plan(traj)
		expect.equal(plan.netTime, nil, "no net hit")
		expect.equal(plan.faultTime, nil, "no fault")
		-- Ball bottom touches the floor: centre y = 0.9375 (T-141; was 0.75) -> t = (25 + sqrt(625 + 4*40*12.0625)) / 80
		expect.near(plan.landTime - T0, (25 + math.sqrt(625 + 4 * 40 * 12.0625)) / 80, 1e-6, "land time")
		expect.near(plan.landTime - T0, 0.9443, 1e-3, "land time (number)")
		expect.near(plan.landPos.X, 8.330, 1e-2, "land x")
		expect.equal(plan.landPos.Y, 0.9375, "landing height is the ball radius")
		expect.truthy(Court.isIn(plan.landPos), "in")
		expect.equal(Court.sideOf(plan.landPos), "B", "side")
	end)

	test("acceptance 2: hits the net, bounces back, lands on side A", function()
		local traj = Trajectory.new(Vector3.new(-10, 6, 0), Vector3.new(30, 6, 0), T0, nil, G)
		local plan = BallSim.plan(traj)
		expect.truthy(plan.netTime, "net hit")
		expect.near((plan.netTime :: number) - T0, 1 / 3, 1e-6, "net time")
		expect.near((plan.netPos :: Vector3).Y, 3.5556, 1e-3, "net height")

		local bounced = BallSim.netBounce(traj, plan.netTime :: number)
		expect.equal(bounced.p0.X, 0, "snapped to net plane")
		expect.near(bounced.v0.X, -30 * Config.Ball.NetDamping, 1e-4, "reflected, damped vx")
		expect.near(bounced.v0.Y, 6 - G / 3, 1e-4, "vy kept")
		local after = BallSim.plan(bounced)
		expect.equal(after.netTime, nil, "bounce does not re-hit the net")
		expect.truthy(after.landTime > (plan.netTime :: number), "lands after the hit")
		expect.equal(Court.sideOf(after.landPos), "A", "lands on side A")
	end)

	test(
		"T-010: crossing at |z| = 30 > 30.5 - 0.75 is an antenna fault (T-063 court; was 22 on the T-040 court)",
		function()
			local traj = Trajectory.new(Vector3.new(-20, 10, 30), Vector3.new(30, 25, 0), T0, nil, G)
			local plan = BallSim.plan(traj)
			expect.equal(plan.faultReason, "Antenna", "reason")
			expect.near((plan.faultTime :: number) - T0, 2 / 3, 1e-6, "fault at the crossing")
			expect.near((plan.faultPos :: Vector3).X, 0, 1e-6, "fault on the net plane")
			expect.near((plan.faultPos :: Vector3).Z, 30, 1e-6, "fault z")
			expect.equal(plan.netTime, nil, "not a net hit")
		end
	)

	test("T-010: crossing at |z| = 13 is clean and lands IN", function()
		local traj = Trajectory.new(Vector3.new(-20, 13, 13), Vector3.new(30, 25, 0), T0, nil, G) -- T-060: y 13 (was 10)
		local plan = BallSim.plan(traj)
		expect.equal(plan.faultTime, nil, "no fault")
		expect.equal(plan.netTime, nil, "no net hit")
		expect.truthy(Court.isIn(plan.landPos), "in")
		expect.equal(Court.sideOf(plan.landPos), "B", "side")
	end)

	test("antenna fault applies below the net top and outside the net's width too", function()
		local low = Trajectory.new(Vector3.new(-10, 6, -30), Vector3.new(30, 6, 0), T0, nil, G) -- T-063: z -30 (was -22)
		expect.equal(BallSim.plan(low).faultReason, "Antenna", "below net top, at the antenna")
		expect.equal(BallSim.plan(low).netTime, nil, "antenna wins over net hit")
		local z = BallSim.netHalfWidth() + 0.5
		local outside = Trajectory.new(Vector3.new(-10, 6, z), Vector3.new(30, 6, 0), T0, nil, G)
		expect.equal(BallSim.plan(outside).faultReason, "Antenna", "outside the net")
	end)

	test("crossing exactly at the crossing-space edge is clean", function()
		local z = BallSim.crossingHalfWidth()
		local traj = Trajectory.new(Vector3.new(-20, 10, z), Vector3.new(30, 25, 0), T0, nil, G)
		expect.equal(BallSim.plan(traj).faultTime, nil)
	end)

	test("dropAt stops the ball and drops it straight down", function()
		local traj = Trajectory.new(Vector3.new(-20, 10, 30), Vector3.new(30, 25, 0), T0, nil, G)
		local plan = BallSim.plan(traj)
		local drop = BallSim.dropAt(traj, plan.faultTime :: number)
		expect.equal(drop.v0, Vector3.zero, "no velocity")
		local after = BallSim.plan(drop)
		expect.equal(after.faultTime, nil, "drop has no fault")
		expect.equal(after.netTime, nil, "drop has no net hit")
		expect.near(after.landPos.X, 0, 1e-6, "lands under the crossing point (x)")
		expect.near(after.landPos.Z, 30, 1e-6, "lands under the crossing point (z)")
		expect.equal(after.landPos.Y, BallSim.radius(), "rests on the floor")
	end)

	test("ball landing before the net never hits it", function()
		local traj = Trajectory.new(Vector3.new(-10, 2, 0), Vector3.new(5, 0, 0), T0, nil, G)
		local plan = BallSim.plan(traj)
		expect.equal(plan.netTime, nil)
		expect.equal(Court.sideOf(plan.landPos), "A")
	end)

	test("net hit with curves keeps the hit point continuous", function()
		local curves = { { amplitude = Vector3.new(0, 0, 0.5), frequency = 2, phase = 0 } }
		local traj = Trajectory.new(Vector3.new(-10, 6, 0), Vector3.new(30, 6, 0), T0, curves, G)
		local plan = BallSim.plan(traj)
		local t = plan.netTime :: number
		local bounced = BallSim.netBounce(traj, t)
		expect.equal(bounced.curves, nil, "curves dropped")
		local before = Trajectory.positionAt(traj, t)
		expect.near(bounced.p0.Y, before.Y, 1e-4, "y continuous")
		expect.near(bounced.p0.Z, before.Z, 1e-4, "z continuous")
		expect.near(bounced.v0.Z, Trajectory.velocityAt(traj, t).Z, 1e-4, "curve velocity folded in")
	end)
	-- T-014: launch from (-10, 6, 0) with vx = 30 crosses X = 0 at t = 1/3; pick vy so the centre is at `y` there.
	local function grazing(y: number)
		local vy = (y - 6 + (G / 2) / 9) * 3
		return Trajectory.new(Vector3.new(-10, 6, 0), Vector3.new(30, vy, 0), T0, nil, G)
	end

	test("T-014: centre at net top + 0.3 grazes the tape and continues to side B", function()
		local traj = grazing(Court.netTopY() + 0.3)
		local plan = BallSim.plan(traj)
		expect.equal(plan.netTime, nil, "not a net hit")
		expect.equal(plan.faultTime, nil, "no fault")
		expect.truthy(plan.tapeTime, "tape")
		expect.near((plan.tapeTime :: number) - T0, 1 / 3, 1e-6, "tape time")
		expect.near((plan.tapePos :: Vector3).Y, Court.netTopY() + 0.3, 1e-6, "tape height")

		local vBefore = Trajectory.velocityAt(traj, plan.tapeTime :: number)
		local deflected = BallSim.tapeDeflect(traj, plan.tapeTime :: number)
		expect.equal(deflected.p0.X, 0, "starts on the net plane")
		expect.near(deflected.v0.X, 0.55 * vBefore.X, 1e-4, "|vx| x 0.55, same direction")
		expect.truthy(deflected.v0.X > 0, "same direction")
		expect.near(deflected.v0.Y, math.max(vBefore.Y, 0) * 0.55, 1e-4, "vy = max(vy, 0) x 0.55")
		local after = BallSim.plan(deflected)
		expect.equal(after.tapeTime, nil, "does not re-report the tape")
		expect.equal(after.netTime, nil, "does not re-report the net")
		expect.equal(Court.sideOf(after.landPos), "B", "lands on side B")
	end)

	test("T-014: tape on a falling ball kills vertical speed", function()
		-- centre at t = 1/3: net top + 4.5 - 40/9 = net top + 0.056, within [net top, net top + radius)
		local traj =
			Trajectory.new(Vector3.new(-10, Court.netTopY() + 4.5, 0), Vector3.new(30, 0, 0), T0, nil, G)
		local plan = BallSim.plan(traj)
		expect.truthy(plan.tapeTime, "tape")
		local deflected = BallSim.tapeDeflect(traj, plan.tapeTime :: number)
		expect.equal(deflected.v0.Y, 0, "falling ball: vy clamped to 0")
		expect.equal(Court.sideOf(BallSim.plan(deflected).landPos), "B", "dies over the net on side B")
	end)

	test("T-014: centre at net top + radius + 0.01 is a clean crossing", function()
		local plan = BallSim.plan(grazing(Court.netTopY() + BallSim.radius() + 0.01))
		expect.equal(plan.tapeTime, nil, "no tape")
		expect.equal(plan.netTime, nil, "no net hit")
		expect.equal(plan.faultTime, nil, "no fault")
	end)

	test("T-014: centre just below net top is still a net hit", function()
		local plan = BallSim.plan(grazing(Court.netTopY() - 0.01))
		expect.truthy(plan.netTime, "net hit")
		expect.equal(plan.tapeTime, nil, "no tape")
	end)

	test("T-014: TapeDamping is 0.55", function()
		expect.equal(Config.Ball.TapeDamping, 0.55)
	end)

	test("T-030 / T-154: shadow size and transparency by height", function()
		-- T-141: diameter 1.875 (was 1.5); T-154: ShadowScale 1.2 on the floor .. 6 at ShadowFadeHeight 30 (was 0.6)
		local cases = {
			{ 0, 2.25, 0.35 },
			{ 15, 6.75, 0.575 },
			{ 30, 11.25, 0.8 },
			{ 60, 11.25, 0.8 },
			{ -1, 2.25, 0.35 },
		}
		for _, c in cases do
			local d, tr = BallSim.shadow(c[1])
			expect.near(d, c[2], 1e-6, `diameter at height {c[1]}`)
			expect.near(tr, c[3], 1e-6, `transparency at height {c[1]}`)
		end
	end)

	-- T-154: bigger AND fainter the higher the ball (strictly, up to ShadowFadeHeight; held above it). `shadowOf` is the
	-- function under test (the mutation row passes the pre-T-154 shrinking rule).
	local function monotone(shadowOf: (number) -> (number, number)): (boolean, string)
		local fade = Config.Ball.ShadowFadeHeight
		local lastD, lastT = shadowOf(0)
		for i = 1, 120 do
			local h = fade * 1.5 * i / 120
			local d, tr = shadowOf(h)
			if h <= fade then
				if not (d > lastD and tr > lastT) then
					return false, `not bigger + fainter at height {h}: {d} / {tr} after {lastD} / {lastT}`
				end
			elseif d ~= lastD or tr ~= lastT then
				return false, `changes above ShadowFadeHeight at {h}`
			end
			lastD, lastT = d, tr
		end
		return true, ""
	end

	test(
		"T-154: the shadow grows and fades monotonically with height (~11 studs, faint at the top)",
		function()
			local ok, why = monotone(BallSim.shadow)
			expect.truthy(ok, why)
			local high = BallSim.shadow(Config.Ball.ShadowFadeHeight)
			expect.truthy(high >= 10 and high <= 12, `high-ball shadow about 11 studs ({high})`)
			local low = BallSim.shadow(0)
			expect.truthy(high > 4 * low, "a high ball's circle is much larger than the contact spot")
		end
	)

	test("T-154 mutation: the pre-T-154 shrinking shadow (ScaleHigh 0.6) is caught", function()
		local function old(h: number): (number, number)
			local a = math.clamp(h / 30, 0, 1)
			return 1.875 * (1.2 + (0.6 - 1.2) * a), 0.35 + (0.8 - 0.35) * a
		end
		local ok = monotone(old)
		expect.equal(ok, false, "shrinking shadow caught")
	end)

	test(
		"T-154: the shadow values are live Tune paths (the editor's Advanced rows move the drawn shadow)",
		function()
			Tune.resetAll()
			for _, p in
				{
					"Ball.ShadowScaleLow",
					"Ball.ShadowScaleHigh",
					"Ball.ShadowTransparencyLow",
					"Ball.ShadowTransparencyHigh",
					"Ball.ShadowFadeHeight",
				}
			do
				expect.truthy(Tune.isListed(p), `{p} in TuneList`)
			end
			Tune.set("Ball.ShadowScaleHigh", 8)
			Tune.set("Ball.ShadowFadeHeight", 20)
			Tune.set("Ball.ShadowTransparencyHigh", 0.9)
			local d, tr = BallSim.shadow(20)
			Tune.resetAll()
			expect.near(d, Config.Ball.Diameter * 8, 1e-6, "tuned high scale")
			expect.near(tr, 0.9, 1e-6, "tuned high transparency")
			local d0 = BallSim.shadow(20)
			expect.truthy(d0 < d, "reset back to the Config shadow")
		end
	)

	-- R-122: a serve fault received after the toss reached the floor (judged at the rewound time, up to Net.MaxRewind
	-- earlier; the toss stays live through Net.LandingGrace) must not start a drop below the floor.
	local function lowToss()
		local g, k = BallSim.feelFor("Toss")
		local traj = Trajectory.new(Vector3.new(-30, 5.5, 4), Vector3.new(0.4, 18, 0), T0, nil, g, k)
		return traj, BallSim.plan(traj).landTime
	end

	test("R-122 faultDrop: at / past the toss's landTime the drop is skipped", function()
		local traj, landTime = lowToss()
		-- the bug this guards: dropAt past landTime starts under the floor contact height and never moves
		local buried = BallSim.dropAt(traj, landTime + 0.06)
		expect.truthy(buried.p0.Y < BallSim.floorContactY() - 0.1, "dropAt past landTime starts buried")
		for _, dt in { 0, 1 / 240, 1 / 60, 0.06, 0.14, 0.25, 0.3 } do
			expect.equal(BallSim.faultDrop(traj, landTime, landTime + dt), nil, `skipped at landTime + {dt}`)
		end
		expect.equal(BallSim.faultDrop(traj, nil, T0 + 0.1), nil, "no landTime: skipped")
	end)

	test("R-122 faultDrop: before landTime the drop starts at / above the floor and lands on it", function()
		local traj, landTime = lowToss()
		for _, dt in { 1 / 240, 1 / 60, 3 / 60, 0.14, 0.25, 0.5 } do
			local t = landTime - dt
			local drop = BallSim.faultDrop(traj, landTime, t)
			expect.truthy(drop ~= nil, `dropped at landTime - {dt}`)
			local d = drop :: Trajectory.Trajectory
			expect.truthy(
				d.p0.Y >= BallSim.floorContactY() - 1e-9,
				`starts at / above the floor at landTime - {dt}`
			)
			expect.equal(d.v0, Vector3.zero, "straight down")
			expect.equal(d.t0, t, "starts at the receipt time")
			local plan = BallSim.plan(d)
			expect.near(plan.landPos.Y, BallSim.floorContactY(), 0.05, `lands on the floor (landTime - {dt})`)
			expect.truthy(plan.landTime >= t, "lands after it starts")
		end
	end)
end
