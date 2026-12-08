--!strict
-- T-155 (GDD 3.1b one ball, BALL_PHYSICS.md 5 / 7): every touch flies with the one Ball.Gravity and Ball.Drag; Spin =
-- extra downward pull (a fraction of Ball.Gravity) for Spike / Serve / Block / Feint; per-touch Drag only as an
-- override (Spike, Serve; the Toss, not a touch). Calibration: Ball.TimeScale 0.85 and Set.MinSpeed so that the tap
-- (look straight up, charge 0, full stamina) rises 1.3 body heights and is back at the hands in ~0.95 s (the tap-set
-- clip). Each row has a mutation that must turn it red.

local fs = require("@lune/fs")
local BallPhysicsEdit = require("../src/shared/BallPhysicsEdit")
local BallPhysicsEditorModel = require("../src/shared/BallPhysicsEditorModel")
local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local T0 = 1000
local CONTACT = Vector3.new(-8, 9, 0)
local KINDS = { "Serve", "Receive", "Set", "Spike", "Feint", "Block", "Dive" }

-- the pre-T-155 per-touch feel (Config at be2d6d5b): { GravityScale, Drag }
local OLD: { [string]: { number } } = {
	Serve = { 1.05, 0.20 },
	Spike = { 1.45, 0.65 },
	Feint = { 1.15, 0.30 },
	Block = { 1.35, 0.35 },
}

-- a live ball at CONTACT at T0 + 0.5 (dropping in from above)
local function incoming(): Trajectory.Trajectory
	local g, k = BallSim.feelFor("Receive")
	local start = CONTACT + Vector3.new(-3, 6, 0)
	return Trajectory.new(start, BallSim.solveLaunch(start, CONTACT, 0.5, g, k), T0, nil, g, k)
end

-- (rise above the contact, time back at the contact height) of a tap straight up
local function tap(): (number, number)
	local traj = TouchMath.buildSet(incoming(), T0 + 0.5, Vector3.xAxis, Vector3.yAxis, false, 1, 0)
	local top = Trajectory.positionAt(traj, Trajectory.apexTime(traj))
	return top.Y - traj.p0.Y, TouchMath.setFlightTime(traj) :: number
end

local function tapOk(rise: number, back: number): boolean
	return math.abs(rise - 6.6) <= 0.1 and math.abs(back - 0.95) <= 0.1
end

return function(test)
	-- T-226: the pre-T-155 feel row pins the spike before T-226 (Spin 0.45 / Drag 0.65)
	test = require("./SpikePre226")(test, {
		"Spike / Serve paths at TimeScale 1 bit-identical to the pre-T-155 feel; Block / Feint gravity too",
	})
	-- T-229: no live twin. This row pins the pre-T-155 feel values themselves (OLD: Spike Spin 0.45, Drag 0.65), not a scene
	-- found on that ball; on the T-226 spike the Spike gravity is 76.73, not 116, by design. tests/SpikeBallFit pins the T-226
	-- spike; the Serve / Block / Feint parts of this row read the same values on both balls.
	test(
		"T-155 calibration: Ball.TimeScale 0.85, Ball.Drag 0.2, Set.MinSpeed 33.4, Set.MaxSpeed 93.973245 (T-242 refit; was 92.846065, 94.936 T-225, 63.5)",
		function()
			expect.equal(Config.Ball.TimeScale, 0.85)
			expect.equal(Config.Ball.Drag, 0.2)
			expect.equal(Config.Set.MinSpeed, 33.4)
			expect.equal(Config.Set.MaxSpeed, 93.973245) -- T-242 refit: the TopLook (80°) knot (tests/SetLift.spec fits it; was 92.846065 straight up, 94.936, 63.5)
			expect.equal(Tune.get("Ball.TimeScale"), 0.85)
		end
	)

	test(
		"the tap: straight up at charge 0 rises 6.6 +- 0.1 studs (1.3 bodies) and is back in 0.95 +- 0.1 s",
		function()
			local rise, back = tap()
			print(
				string.format(
					"    [fit] tap: rise %.3f studs (%.2f bodies), back at the hands %.3f s",
					rise,
					rise / Config.Court.CharacterHeight,
					back
				)
			)
			expect.truthy(tapOk(rise, back), `rise {rise}, back {back}`)
			expect.near(1.3 * Config.Court.CharacterHeight, 6.6, 0.02, "6.6 = 1.3 x CharacterHeight")
			-- mutation: Spin applied to the Set (the spike's 0.45) -> the tap no longer rises 6.6
			Tune.withOverrides({ ["BallFeel.Set.Spin"] = 0.45 }, function()
				local r2, b2 = tap()
				expect.truthy(not tapOk(r2, b2), `Set with Spin 0.45: rise {r2}, back {b2} must miss`)
			end)
			-- mutation: the old ball speed (0.7) -> same rise (the path is TimeScale-free), the round trip misses
			Tune.withOverrides({ ["Ball.TimeScale"] = 0.7 }, function()
				local r3, b3 = tap()
				expect.near(r3, rise, 1e-3, "TimeScale doesn't move the rise")
				expect.truthy(not tapOk(r3, b3), `TimeScale 0.7: back {b3} must miss`)
			end)
		end
	)

	test(
		"Spike / Serve paths at TimeScale 1 bit-identical to the pre-T-155 feel; Block / Feint gravity too",
		function()
			Tune.withOverrides({ ["Ball.TimeScale"] = 1 }, function()
				local p0, v0 = Vector3.new(2, 14, -3), Vector3.new(-40, -12, 6)
				for kind, old in OLD do
					local g, k = BallSim.feelFor(kind :: any)
					expect.equal(g, Config.Ball.Gravity * old[1], `{kind} gravity bit-identical`)
					if kind == "Spike" or kind == "Serve" then
						expect.equal(k, old[2], `{kind} drag bit-identical (override)`)
						local a = Trajectory.new(p0, v0, 0, nil, g, k)
						local b = Trajectory.new(p0, v0, 0, nil, Config.Ball.Gravity * old[1], old[2])
						for _, t in { 0.05, 0.2, 0.4, 0.8 } do
							expect.equal(
								Trajectory.positionAt(a, t),
								Trajectory.positionAt(b, t),
								`{kind} path at {t}`
							)
						end
					else
						expect.equal(k, Config.Ball.Drag, `{kind} flies with Ball.Drag`)
					end
				end
				-- mutation: a Spin one ulp-ish off -> the spike path is not bit-identical any more
				Tune.withOverrides({ ["BallFeel.Spike.Spin"] = 0.45 + 1e-9 }, function()
					local g = BallSim.feelFor("Spike")
					expect.truthy(g ~= Config.Ball.Gravity * 1.45, "Spin 0.45 + 1e-9 must move the gravity")
				end)
			end)
		end
	)

	test(
		"Set, Receive and Dive (and Default) fly with the one gravity and drag, at any TimeScale; Ball.Drag is live",
		function()
			for _, s in { 0.85, 1, 0.6 } do
				Tune.withOverrides({ ["Ball.TimeScale"] = s }, function()
					local gS, kS = BallSim.feelFor("Set")
					expect.near(gS, Config.Ball.Gravity * s * s, 1e-12, "Set gravity = Ball.Gravity x s^2")
					expect.near(kS, Config.Ball.Drag * s, 1e-12, "Set drag = Ball.Drag x s")
					for _, kind in { "Receive", "Dive" } do
						local g, k = BallSim.feelFor(kind :: any)
						expect.equal(g, gS, `{kind} gravity = Set gravity`)
						expect.equal(k, kS, `{kind} drag = Set drag`)
					end
					local gD, kD = BallSim.feelFor(nil)
					expect.equal(gD, gS, "Default gravity")
					expect.equal(kD, kS, "Default drag")
				end)
			end
			Tune.withOverrides({ ["Ball.Drag"] = 0.31 }, function()
				local s = BallSim.timeScale()
				for _, kind in { "Set", "Receive", "Dive", "Block", "Feint" } do
					local _, k = BallSim.feelFor(kind :: any)
					expect.near(k, 0.31 * s, 1e-12, `{kind} follows Ball.Drag live`)
				end
				local _, kSpike = BallSim.feelFor("Spike")
				expect.near(kSpike, Config.BallFeel.Spike.Drag * s, 1e-12, "the Spike keeps its override")
			end)
			-- mutation: a Spin on the Receive -> Set and Receive gravity differ
			Tune.withOverrides({ ["BallFeel.Receive.Spin"] = 0.05 }, function()
				expect.truthy(
					BallSim.feelFor("Receive") ~= BallSim.feelFor("Set"),
					"Receive Spin 0.05 must split them"
				)
			end)
		end
	)

	test(
		"TuneList: every touch kind has Spin (dive) 0..2 (Spike -0.5..2, T-226); a Drag override only on Spike / Serve (+ Toss); no GravityScale",
		function()
			local listed: { [string]: TuneList.Entry } = {}
			for _, e in TuneList.Entries do
				listed[e.path] = e
				expect.truthy(
					string.find(e.path, "GravityScale", 1, true) == nil,
					`{e.path}: GravityScale is gone`
				)
			end
			for _, kind in KINDS do
				local e = listed[`BallFeel.{kind}.Spin`]
				expect.truthy(e ~= nil, `{kind}.Spin listed`)
				if e then
					expect.equal(e.min, if kind == "Spike" then -0.5 else 0) -- T-226: the fitted Spike Spin is -0.04
					expect.equal(e.max, 2)
					expect.truthy(string.find(e.label, "Spin (dive)", 1, true) ~= nil, e.label)
				end
				local hasDrag = listed[`BallFeel.{kind}.Drag`] ~= nil
				expect.equal(
					hasDrag,
					kind == "Spike" or kind == "Serve",
					`{kind}.Drag listed only as an override`
				)
			end
			expect.truthy(listed["Ball.Drag"] ~= nil, "Ball.Drag listed")
			expect.truthy(listed["BallFeel.Toss.Drag"] ~= nil and listed["BallFeel.Toss.Spin"] ~= nil, "Toss")
		end
	)

	test(
		"client predictor = server path for every touch kind: one feel source (BallSim.feelFor), same value both sides",
		function()
			-- every module that reads a BallFeel / Ball.Drag path or multiplies Ball.Gravity is on this list; the server
			-- services and the client controllers get gravity + drag only through BallSim.feelFor (or a trajectory's own)
			local allowed = {
				["src/shared/BallSim.luau"] = true,
				["src/shared/Config.luau"] = true,
				["src/shared/TuneList.luau"] = true,
				["src/shared/BallPhysicsEdit.luau"] = true, -- slider paths
				["src/shared/BallPhysicsEditorModel.luau"] = true, -- the Spin readout
				["src/shared/Trajectory.luau"] = true, -- the default gravity of a bare trajectory
			}
			local files = 0
			local function scan(dir: string)
				for _, name in fs.readDir(dir) do
					local path = `{dir}/{name}`
					if fs.isDir(path) then
						scan(path)
					elseif string.sub(name, -5) == ".luau" and not allowed[path] then
						files += 1
						local src = fs.readFile(path)
						for line in string.gmatch(src, "[^\n]+") do
							if not string.match(line, "^%s*%-%-") then
								local bad = string.find(line, "BallFeel%.%a+%.")
									or string.find(line, '"Ball.Drag"', 1, true)
									or string.find(line, "Ball.Gravity *", 1, true)
								expect.truthy(bad == nil, `{path}: {line}`)
							end
						end
					end
				end
			end
			scan("src/client")
			scan("src/server")
			expect.truthy(files > 20, `scanned {files} client / server modules`)
			-- and for every kind the value both sides read is one function of the live Tune values
			for _, kind in KINDS do
				local g1, k1 = BallSim.feelFor(kind :: any)
				local g2, k2 = BallSim.feelFor(kind :: any)
				expect.equal(g1, g2, kind)
				expect.equal(k1, k2, kind)
				expect.truthy(g1 > 0 and k1 >= 0, kind)
			end
		end
	)

	test(
		"the editor: the Ball section shows ONE gravity + drag + the signed Spike Spin; no mode has a Drop (T-226)",
		function()
			local text = BallPhysicsEditorModel.ballText("Spike", 1)
			local g, k = BallSim.feelFor("Set")
			local _, count = string.gsub(text, "Gravity", "")
			expect.equal(count, 1, text)
			expect.truthy(string.find(text, string.format("Gravity %.1f studs/s²", g), 1, true) ~= nil, text)
			expect.truthy(string.find(text, string.format("air drag %.3f /s", k), 1, true) ~= nil, text)
			local spikeSpin =
				string.format("Spike %+d %% spin <", math.round(Config.BallFeel.Spike.Spin * 100))
			expect.truthy(string.find(text, spikeSpin, 1, true) ~= nil, text)
			expect.truthy(string.find(text, "Set +", 1, true) == nil, text)
			-- T-226: the Spike's Drop (its Spin, fitted to -0.04) is gone: a slider scales its default
			expect.equal(BallPhysicsEdit.slider("Spike", "Drop"), nil, "Spike: no Drop")
			for _, mode in { "Set", "Receive" } do
				expect.equal(BallPhysicsEdit.slider(mode :: any, "Drop"), nil, `{mode}: no Drop`)
				local drag = BallPhysicsEdit.slider(mode :: any, "Curve")
				expect.truthy(
					drag ~= nil and drag.paths[1] == "Ball.Drag" and drag.global,
					`{mode}: Curve = global Ball.Drag`
				)
			end
			-- mutation: a Spin on the Set shows up as a second pull in the line (the readout is live, not a fixed string)
			Tune.withOverrides({ ["BallFeel.Set.Spin"] = 0.2 }, function()
				local t2 = BallPhysicsEditorModel.ballText("Spike", 1)
				expect.truthy(string.find(t2, "Set +20 % spin", 1, true) ~= nil, t2)
			end)
		end
	)
end
