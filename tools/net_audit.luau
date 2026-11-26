--!strict
-- T-060 offline check (lune run tools/net_audit): how every net-dependent ball path clears the current
-- Config.Court.NetHeight. Prints the lowest crossing height (ball centre) minus the net top per case.
-- Not part of the game build.

local roblox = require("@lune/roblox") :: any
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local Vector3 = roblox.Vector3

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local PracticeMath = require("../src/shared/PracticeMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")

local net = Court.netTopY()
print(
	string.format(
		"net top %.2f, mesh bottom %.2f, h %.3f, net / h %.3f",
		net,
		net - Config.Court.NetDepth,
		Config.Court.CharacterHeight,
		net / Config.Court.CharacterHeight
	)
)

-- Ball centre Y where the path crosses the net plane before it lands (nil if it lands first).
local function crossing(traj: Trajectory.Trajectory): number?
	local landTime = Trajectory.landing(traj, BallSim.floorContactY())
	local tc = Trajectory.planeCrossTime(traj, "X", 0, landTime)
	if not tc or tc >= landTime then
		return nil
	end
	return Trajectory.positionAt(traj, tc).Y
end

local function constant(v: number): () -> number
	return function()
		return v
	end
end

-- Practice machines: worst crossing over side A player positions and machine Z / spread draws.
print("\n-- practice machines (worst crossing - net top over side A)")
for _, mode in { "Receive", "Set", "Spike", "Block" } do
	local worst, worstAt = math.huge, ""
	for x = -45, -1, 1 do
		for z = -22.5, 22.5, 4.5 do
			for _, r in { 0, 0.25, 0.5, 0.75, 0.999 } do
				local launch = PracticeMath.launch(mode :: any, Vector3.new(x, 3, z), constant(r))
				local traj = Trajectory.new(launch.p0, launch.v0, 0, nil, launch.gravity, launch.drag)
				local y = crossing(traj)
				if y and y - net < worst then
					worst, worstAt = y - net, string.format("player (%d, %.1f) r %.2f", x, z, r)
				end
			end
		end
	end
	print(string.format("%-8s %+7.3f  at %s", mode, worst, worstAt))
end
print(
	string.format(
		"Spike apex %.2f (net + RunMaxHeight x 0.6 + 3); BlockSpikerHeight %.1f vs net + 2 = %.1f",
		PracticeMath.spikeApexY(),
		Config.Practice.BlockSpikerHeight,
		net + 2
	)
)

-- Receive: full charge, level camera (LongDistance 39), straight across, contact y 3. From the back line (x -45) it
-- lands 6 short of the net; from x > -39 it crosses. Crossing height vs contact X.
print("\n-- receive (full charge, level aim, straight across, contact y 3): crossing - net top by contact x")
local gR, kR = BallSim.feelFor("Receive")
for _, x in { -45, -39, -38, -37, -36, -34, -32, -30, -25, -20 } do
	local c = Vector3.new(x, 3, 0)
	local traj =
		Trajectory.new(c, TouchMath.receiveVelocity(c, Vector3.xAxis, 0, 1, 0, gR, 1, kR), 0, nil, gR, kR)
	local y = crossing(traj)
	local _, land = Trajectory.landing(traj, BallSim.floorContactY())
	print(
		string.format(
			"x %4d: lands x %6.1f, %s",
			x,
			land.X,
			if y then string.format("crossing %+7.3f", y - net) else "no cross"
		)
	)
end

-- Set: target height and a set from 3 back toward the net.
print(string.format("\n-- set target y %.2f (net + TargetAboveNet)", net + Config.Set.TargetAboveNet))

-- Feint: no blockers, from a few contact points.
print("\n-- feint (no blockers): crossing - net top")
for _, c in { Vector3.new(-2, 12, 0), Vector3.new(-1, 16, 0), Vector3.new(-4, 18, 5) } do
	local old = Trajectory.new(c, Vector3.zero, 0, nil, 80, 0)
	local traj = TouchMath.buildFeint(old, 0, Vector3.xAxis, Vector3.xAxis, nil)
	print(string.format("contact (%g, %g): %+7.3f", c.X, c.Y, (crossing(traj) :: number) - net))
end

-- Spike: level-ish aims from a running full jump contact, full and 100 speed.
print("\n-- spike from (-3, 20, 0) and (-6, 17, 0): crossing - net top, landing x")
for _, c in { Vector3.new(-3, 20, 0), Vector3.new(-6, 17, 0) } do
	for _, deg in { -30, -20, -10, 0 } do
		local r = math.rad(deg)
		local old = Trajectory.new(c, Vector3.zero, 0, nil, 80, 0)
		local traj = TouchMath.buildSpike(old, 0, Vector3.new(math.cos(r), math.sin(r), 0), 1, 1)
		local y = crossing(traj)
		local _, land = Trajectory.landing(traj, BallSim.floorContactY())
		print(
			string.format(
				"(%g, %g) %4d deg: %s, lands x %.1f",
				c.X,
				c.Y,
				deg,
				if y then string.format("%+7.3f", y - net) else "no cross",
				land.X
			)
		)
	end
end

-- Floater serve from behind the baseline, default contact height.
print("\n-- floater serve (contact (-48, 8.5)): flight, crossing - net top")
local gS, kS = BallSim.feelFor("Serve")
for _, case in { { 0, 1 }, { 0, 0.7 }, { 0, 0.5 }, { -90, 1 }, { 45, 1 } } do
	local d = Vector3.new(math.cos(math.rad(case[1])), math.sin(math.rad(case[1])), 0)
	local contact = Vector3.new(-48, 8.5, 0)
	local target = TouchMath.serveTarget(contact, d, Vector3.xAxis, -1, case[2])
	local T, Tclear = TouchMath.serveFlightTime(contact, target, gS, kS)
	local old = Trajectory.new(contact, Vector3.zero, 0, nil, 80, 0)
	local traj = TouchMath.buildServe(old, 0, Vector3.xAxis, d, -1, case[2])
	print(
		string.format(
			"pitch %4d power %.1f: target x %.1f, T %.4f (Tclear %.4f), crossing %+7.3f",
			case[1],
			case[2],
			target.X,
			T,
			Tclear,
			(crossing(traj) :: number) - net
		)
	)
end
