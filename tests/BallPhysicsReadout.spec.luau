--!strict
-- T-156: the Ball Physics editor's heights-and-seconds readout (shared/BallPhysicsEditorModel touchFacts /
-- chargeLines / factsText / ballText) and its wiring in the controller.
--   * touchFacts = the closed form on a drag-free path (apex v^2 / 2g, top v / g, back down 2v / g, distance vx 2v / g);
--     a shot leaving down has no rise and reads its floor time / distance instead.
--   * the Set tap (charge 0, straight up) reads 6.61 studs / 1.30 bodies, back at the hands in 0.956 s (T-155's accepted
--     tap at the one-ball default, TimeScale 0.85; was 3.0 / 0.6 at 0.7).
--   * each touch panel shows its own Spin under Tap / Full, with the gravity that touch flies with (11:10 AM Dec 3);
--     mutation: a Spin line read from another touch fails it.
--   * Full reaches farther than Tap on every touch (and never lower); mutation: a readout fed the wrong charge fails it.
--   * the global ball speed changes the times (x 1 / s), never the heights or distances; the per-touch gravity line
--     follows BallSim.feelFor (x s^2) and differs per touch.
--   * the controller builds both lines inside its live layer; the Advanced header is "The ball (every touch)".

local fs = require("@lune/fs")

local BallPhysicsEdit = require("../src/shared/BallPhysicsEdit")
local BallPhysicsEditorModel = require("../src/shared/BallPhysicsEditorModel")
local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local M = BallPhysicsEditorModel
local C = Config.BallPhysicsEditor
local CONTROLLER = "src/client/Controllers/BallPhysicsController.luau"

type Mode = BallPhysicsEdit.Mode
type Lines = BallPhysicsEditorModel.ChargeLines
type Facts = BallPhysicsEditorModel.TouchFacts

local function reach(f: Facts): number
	return f.distance or f.floorDistance or 0
end

-- The row's check: Full never lower and reaches farther than Tap.
local function fullBeatsTap(lines: Lines): boolean
	return lines.full.apex >= lines.tap.apex - 1e-9 and reach(lines.full) > reach(lines.tap)
end

local function near(a: number, b: number, tol: number): boolean
	return math.abs(a - b) <= tol
end

return function(test)
	test("touchFacts = the closed form on a drag-free path", function()
		local g = 40
		local vx, vy = 6, 12
		local traj = Trajectory.new(Vector3.new(-8, 7.5, 0), Vector3.new(vx, vy, 0), 2, nil, g, 0)
		local f = M.touchFacts(traj)
		expect.truthy(near(f.apex, vy * vy / (2 * g), 1e-6), `apex {f.apex}`)
		expect.truthy(near(f.apexTime, vy / g, 1e-6), `top {f.apexTime}`)
		expect.truthy(f.hang ~= nil and near(f.hang, 2 * vy / g, 1e-6), `hang {f.hang}`)
		expect.truthy(f.distance ~= nil and near(f.distance, vx * 2 * vy / g, 1e-6), `distance {f.distance}`)
		expect.truthy(near(f.bodies, f.apex / Config.Court.CharacterHeight, 1e-9), "bodies")
		expect.equal(f.floorTime, nil)
	end)

	test("a shot leaving down has no rise and reads its floor instead", function()
		local lines = M.chargeLines("Spike", 0, C.DefaultPitch.Spike)
		for _, f in { lines.tap, lines.full } do
			expect.equal(f.apex, 0)
			expect.equal(f.hang, nil)
			expect.truthy(f.floorTime ~= nil and (f.floorTime :: number) > 0, "floor time")
			expect.truthy(f.floorDistance ~= nil and (f.floorDistance :: number) > 0, "floor distance")
		end
		local text = M.factsText("Full", lines.full)
		expect.truthy(string.find(text, "no rise", 1, true) ~= nil, text)
		expect.truthy(string.find(text, "floor", 1, true) ~= nil, text)
	end)

	test(
		"the Set tap (straight up) reads 6.61 studs / 1.30 bodies, back at the hands in 0.956 s (T-155 one ball, TimeScale 0.85)",
		function()
			expect.equal(Tune.get("Ball.TimeScale"), 0.85)
			local tap = M.chargeLines("Set", 0, 89).tap
			expect.truthy(near(tap.apex, 6.61, 0.01), `apex {tap.apex}`)
			expect.truthy(near(tap.bodies, 1.30, 0.005), `bodies {tap.bodies}`)
			expect.truthy(tap.hang ~= nil and near(tap.hang, 0.956, 0.002), `back at the hands {tap.hang}`)
			local text = M.factsText("Tap", tap)
			expect.truthy(string.find(text, "up 6.6 studs (1.30 bodies)", 1, true) ~= nil, text)
			expect.truthy(string.find(text, "back down 0.96 s", 1, true) ~= nil, text)
		end
	)

	-- The spin line's check: the text names this touch's Spin and the gravity BallSim.feelFor gives it.
	local function spinLineOk(mode: Mode, text: string): boolean
		local spin = Tune.get(`BallFeel.{mode}.Spin`)
		local g = BallSim.feelFor(mode)
		local s = Tune.get("Ball.TimeScale")
		if not near(g, Config.Ball.Gravity * s * s * (1 + spin), 1e-6) then
			return false
		end
		local spinPart = if spin ~= 0
			then string.format("Spin %+d %%", math.round(spin * 100))
			else "Spin none"
		return string.find(text, spinPart, 1, true) ~= nil
			and string.find(text, string.format("falls at %.1f studs/s²", g), 1, true) ~= nil
	end

	test("each touch panel shows its own Spin and the gravity that touch flies with (one ball)", function()
		for _, mode in BallPhysicsEdit.MODES do
			local text = M.spinText(mode)
			expect.truthy(spinLineOk(mode, text), `{mode}: {text}`)
		end
		local spikeSpin = string.format("Spin %+d %%", math.round(Config.BallFeel.Spike.Spin * 100)) -- T-226: -4 %
		expect.truthy(string.find(M.spinText("Spike"), spikeSpin, 1, true) ~= nil, M.spinText("Spike"))
		expect.truthy(string.find(M.spinText("Set"), "Spin none", 1, true) ~= nil, M.spinText("Set"))
		-- a Spin Tune change shows on the line
		local bumped = Tune.withOverrides({ ["BallFeel.Set.Spin"] = 0.2 }, function()
			return M.spinText("Set")
		end)
		expect.truthy(string.find(bumped, "Spin +20 %", 1, true) ~= nil, bumped)
	end)

	test("mutation: a Spin line read from another touch fails the spin row", function()
		local misses = 0
		for _, mode in BallPhysicsEdit.MODES do
			local other: Mode = if mode == "Spike" then "Set" else "Spike"
			if not spinLineOk(mode, M.spinText(other)) then
				misses += 1
			end
		end
		expect.equal(misses, #BallPhysicsEdit.MODES)
	end)

	test("Full reaches farther than Tap on every touch, at each panel's look", function()
		for _, mode in BallPhysicsEdit.MODES do
			for _, pitch in { (C.DefaultPitch :: any)[mode], -30, 0, 30 } do
				local lines = M.chargeLines(mode, 0, pitch)
				expect.truthy(fullBeatsTap(lines), `{mode} @ {pitch}: {M.chargeText(lines)}`)
			end
		end
	end)

	test("mutation: a readout fed the wrong charge fails the Full > Tap row", function()
		local swapped = function(mode: Mode, yaw: number, pitch: number, charge: number)
			return BallPhysicsEdit.demoShot(mode, yaw, pitch, 1 - charge)
		end
		for _, mode in BallPhysicsEdit.MODES do
			local lines = M.chargeLines(mode, 0, (C.DefaultPitch :: any)[mode], swapped)
			expect.truthy(not fullBeatsTap(lines), `{mode}: the swapped readout passed`)
		end
	end)

	test("the global ball speed changes the times, not the heights", function()
		for _, mode in BallPhysicsEdit.MODES do
			for _, pitch in { (C.DefaultPitch :: any)[mode], 30 } do
				local base = M.chargeLines(mode, 0, pitch)
				local s0 = Tune.get("Ball.TimeScale")
				local s1 = s0 / 2
				local slow = Tune.withOverrides({ ["Ball.TimeScale"] = s1 }, function()
					return M.chargeLines(mode, 0, pitch)
				end)
				local k = s0 / s1
				for _, key in { "tap", "full" } do
					local a: Facts = (base :: any)[key]
					local b: Facts = (slow :: any)[key]
					local tag = `{mode} @ {pitch} {key}`
					expect.truthy(near(a.apex, b.apex, 1e-4), `{tag} apex {a.apex} vs {b.apex}`)
					expect.truthy(near(reach(a), reach(b), 1e-3), `{tag} reach {reach(a)} vs {reach(b)}`)
					expect.truthy(near(b.apexTime, a.apexTime * k, 1e-4), `{tag} top`)
					local ta = a.hang or a.floorTime or 0
					local tb = b.hang or b.floorTime or 0
					expect.truthy(near(tb, ta * k, 1e-3), `{tag} time {ta} -> {tb}`)
				end
			end
		end
	end)

	test(
		"the ball line (T-155 one ball): global speed + the ONE gravity and drag (x TimeScale^2 / x TimeScale) + Spin",
		function()
			local text = M.ballText("Set", 1)
			expect.truthy(string.find(text, "The ball (every touch)", 1, true) ~= nil, text)
			expect.truthy(string.find(text, M.speedText(1), 1, true) ~= nil, text)
			local s = Tune.get("Ball.TimeScale")
			local gSet, kSet = BallSim.feelFor("Set")
			expect.truthy(near(gSet, Config.Ball.Gravity * s * s, 1e-9), "Ball.Gravity x TimeScale^2")
			expect.truthy(near(kSet, Config.Ball.Drag * s, 1e-12), "Ball.Drag x TimeScale")
			expect.truthy(
				string.find(text, string.format("Gravity %.1f studs/s²", gSet), 1, true) ~= nil,
				text
			)
			expect.truthy(string.find(text, string.format("air drag %.3f /s", kSet), 1, true) ~= nil, text)
			for _, mode in BallPhysicsEdit.MODES do
				local g = BallSim.feelFor(mode)
				expect.truthy(
					string.find(text, string.format("%s %.1f", mode, g), 1, true) == nil,
					`no per-touch gravity for {mode}`
				)
			end
			expect.truthy(
				string.find(
					text,
					string.format("Spike %+d %% spin", math.round(Config.BallFeel.Spike.Spin * 100)),
					1,
					true
				) ~= nil,
				"the spike's dive shows as Spin"
			)
			expect.truthy(
				string.find(
					M.ballText("Spike", 1),
					string.format("Spike %+d %% spin <", math.round(Config.BallFeel.Spike.Spin * 100)),
					1,
					true
				) ~= nil,
				"mode marked"
			)
		end
	)

	test("wiring: the controller builds both lines in its live layer; the header names the ball", function()
		local src = fs.readFile(CONTROLLER)
		local a = string.find(src, "local touchText, ballText = withLive(function()", 1, true)
		expect.truthy(a ~= nil, "built inside withLive")
		expect.truthy(
			string.find(src, "BallPhysicsEditorModel.chargeLines(mode, yaw, pitchOf[mode])", 1, true) ~= nil,
			"chargeLines"
		)
		expect.truthy(string.find(src, "BallPhysicsEditorModel.spinText(mode)", 1, true) ~= nil, "spin line")
		expect.truthy(string.find(src, "The ball (every touch)", 1, true) ~= nil, "header")
		expect.equal(string.find(src, '" BALL (x the normal value)"', 1, true), nil)
	end)
end
