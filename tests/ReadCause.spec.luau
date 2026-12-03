--!strict
-- A-161 (Q-116): the take-off read cause table's pieces.
--   * BotBrain._readShiftForTests (test only): 0 leaves predictContact as it was; -0.1 at Bot.TakeoffJumpRead 1 moves
--     the seen-jump read 0.1 s earlier (the contact is the ball there), never before now; flag 0 and a hitter with no
--     seen vy are untouched.
--   * Q-117: BotBrain._readShiftTimeOnlyForTests keeps the contact and the window anchors at the unshifted read (only the
--     times move; BotBrain.readWindow), and rides the header as readShiftTimeOnly.
--   * MatchRecord: readShift goes into the header only when set, comes back through optionsOf, and the shift is
--     restored after the recording.
--   * ReadCause.record's hooks only read: its log is the plain recording's (flag 0 and flag 1), with reads and spikes
--     found and the reads paired.
--   * ReadCause.crossing / closest on straight paths; ReadCause.stats counts a read whose hitter isn't the spiker as
--     a wrong hitter (and a mutation that pairs any spike by the hitter's id would miss it).
--   * A-164 step 1: ReadCause.stats' speed rows compare the read's speed power in ball units (BallSim.ballSpeed, what
--     TouchMath.buildSpikeTo launches at) with the spike's launch speed.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local MatchRecord = require("./MatchRecord")
local ReadCause = require("./ReadCause")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local function hitter(vy: number?): any
	return {
		pos = Vector3.new(0, BotBrain.STANDING_Y + 0.05, 0),
		facing = Vector3.xAxis,
		vy = vy,
	}
end

-- a ball falling down the hand column: the seen-jump read is the reach time, after the flat pass (0)
local function fallingBall(): Trajectory.Trajectory
	return Trajectory.new(
		Vector3.new(Tune.get("Spike.HandForward"), 24, Tune.get("Spike.HandSide")),
		Vector3.zero,
		0,
		nil,
		30
	)
end

local function withShift<T>(s: number, fn: () -> T): T
	local before = BotBrain._readShiftForTests
	BotBrain._readShiftForTests = s
	local ok, r = pcall(fn)
	BotBrain._readShiftForTests = before
	assert(ok, r)
	return r
end

return function(test)
	test("A-161: the read shift moves only the seen-jump read (flag 1), never before now", function()
		local traj = fallingBall()
		local h = hitter(BotBrain.launchVy(1, true))
		Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 1 }, function()
			local tc = BotBrain.predictContact(traj, h, 0, 1.5) :: number
			expect.truthy(tc > 0.2, `the seen-jump read is after the flat pass ({tc})`)
			local same = withShift(0, function()
				return BotBrain.predictContact(traj, h, 0, 1.5)
			end)
			expect.equal(same, tc, "shift 0: unchanged")
			BotBrain._readShiftForTests = -0.1
			local ok, tc2, p2 = pcall(BotBrain.predictContact, traj, h, 0, 1.5)
			BotBrain._readShiftForTests = 0
			assert(ok, tc2)
			expect.truthy(math.abs((tc2 :: number) - (tc - 0.1)) < 1e-9, `-0.1: {tc2} vs {tc - 0.1}`)
			expect.truthy(
				((p2 :: Vector3) - Trajectory.positionAt(traj, tc2 :: number)).Magnitude < 1e-9,
				"the contact is the ball at the shifted time"
			)
			local early = withShift(-1, function()
				return BotBrain.predictContact(traj, h, 0, 1.5)
			end)
			expect.equal(early, 0, "never before now")
			local noVy = withShift(-0.1, function()
				return BotBrain.predictContact(traj, hitter(nil), 0, 1.5)
			end)
			expect.equal(noVy, 0, "no seen vy: the flat pass, unshifted")
		end)
		Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 0 }, function()
			local f0 = withShift(-0.1, function()
				return BotBrain.predictContact(traj, h, 0, 1.5)
			end)
			expect.equal(f0, 0, "flag 0: the flat pass, unshifted")
		end)
	end)

	test(
		"Q-117: a time-only shift moves the read's time, not its place (contact and window anchors)",
		function()
			local traj = fallingBall()
			local h = hitter(BotBrain.launchVy(1, true))
			Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 1 }, function()
				local tc0, p0, _, at0 = BotBrain.predictContact(traj, h, 0, 1.5)
				expect.equal(at0, tc0, "no shift: placeAt = tc")
				BotBrain._readShiftForTests = -0.1
				BotBrain._readShiftTimeOnlyForTests = true
				local ok, tc, p, _, at = pcall(BotBrain.predictContact, traj, h, 0, 1.5)
				BotBrain._readShiftTimeOnlyForTests = false
				local ok2, _, pBoth = pcall(BotBrain.predictContact, traj, h, 0, 1.5)
				BotBrain._readShiftForTests = 0
				assert(ok, tc)
				assert(ok2, pBoth)
				expect.truthy(
					math.abs((tc :: number) - ((tc0 :: number) - 0.1)) < 1e-9,
					`time moves: {tc} vs {tc0}`
				)
				expect.equal(at, tc0, "placeAt stays at the unshifted read")
				expect.truthy(
					((p :: Vector3) - (p0 :: Vector3)).Magnitude < 1e-9,
					"the contact stays at the unshifted read"
				)
				-- contrast: the time-and-place shift moves the contact on this falling ball
				expect.truthy(
					((pBoth :: Vector3) - (p0 :: Vector3)).Magnitude > 0.5,
					"time + place moves the contact"
				)
				-- the window: anchored at placeAt, every path starts (tc - placeAt) later, same flat path in space
				local same = BotBrain.readWindow(traj, tc0 :: number, tc0, 0.8, 1, 0, 1.5, 0.05)
				local plain = BotBrain.blockWindow(traj, tc0 :: number, 0.8, 1, 0, 1.5, 0.05)
				expect.equal(#same, #plain, "placeAt = tc: blockWindow")
				local moved = BotBrain.readWindow(traj, tc :: number, at, 0.8, 1, 0, 1.5, 0.05)
				expect.truthy(#moved == #plain and #moved > 0, `window size {#moved} vs {#plain}`)
				for i, path in moved do
					local ref = plain[i]
					expect.truthy(math.abs(path.t0 - (ref.t0 - 0.1)) < 1e-9, `path {i} starts 0.1 s earlier`)
					local q = Trajectory.positionAt(path, path.t0 + 0.05)
					local r = Trajectory.positionAt(ref, ref.t0 + 0.05)
					expect.truthy((q - r).Magnitude < 1e-9, `path {i}: same place along it`)
				end
			end)
		end
	)

	test("A-161: match_record readShift rides the header and is restored after", function()
		local rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = 8500, readShift = -0.1 }, 1, "t")
		local header = MatchRecord.decodeAll({ rec.lines[1] })[1]
		expect.equal(header.readShift, -0.1, "header readShift")
		expect.equal(MatchRecord.optionsOf(header).readShift, -0.1, "optionsOf")
		expect.equal(BotBrain._readShiftForTests, 0, "restored")
		expect.equal(header.readShiftTimeOnly, nil, "not time-only: no field")
		local timed = MatchRecord.record(
			{ fps = 60, teamSize = 6, seed = 8500, readShift = -0.1, readShiftTimeOnly = true },
			1,
			"t"
		)
		local th = MatchRecord.decodeAll({ timed.lines[1] })[1]
		expect.equal(th.readShiftTimeOnly, true, "Q-117: header readShiftTimeOnly")
		expect.equal(MatchRecord.optionsOf(th).readShiftTimeOnly, true, "Q-117: optionsOf")
		expect.equal(BotBrain._readShiftTimeOnlyForTests, false, "Q-117: restored")
		local plain = MatchRecord.record({ fps = 60, teamSize = 6, seed = 8500 }, 1, "t")
		expect.equal(MatchRecord.decodeAll({ plain.lines[1] })[1].readShift, nil, "no shift: no field")
	end)

	test("A-161: the cause hooks only read (the log is the plain recording's, flag 0 and 1)", function()
		for _, flag in { 0, 1 } do
			local reads, spikes, lines = ReadCause.record(8500, flag, 0, 8)
			local plain = MatchRecord.record(
				{ fps = 60, teamSize = 6, seed = 8500, tune = { ["Bot.TakeoffJumpRead"] = flag } },
				8,
				"read_cause"
			)
			expect.equal(#lines, #plain.lines, `flag {flag}: line count`)
			local same = true
			for i, l in plain.lines do
				if lines[i] ~= l then
					same = false
					break
				end
			end
			expect.truthy(same, `flag {flag}: identical log`)
			expect.truthy(#reads > 0 and #spikes > 0, `flag {flag}: reads {#reads}, spikes {#spikes}`)
			local rows, unpaired = ReadCause.pair(reads, spikes, MatchRecord.decodeAll(lines))
			expect.truthy(unpaired < #rows, `flag {flag}: {#rows - unpaired} of {#rows} paired`)
		end
	end, { slow = true })

	test("A-161: crossing / closest on a straight path; a read of the wrong hitter counts as one", function()
		-- 60 studs/s toward -X from X 6, flat (tiny gravity): crosses X 0 at 0.1 s
		local traj = Trajectory.new(Vector3.new(6, 10, 2), Vector3.new(-60, 0, 0), 0, nil, 1e-6)
		local t, p = ReadCause.crossing(traj, 0)
		expect.truthy(t ~= nil and math.abs((t :: number) - 0.1) < 1e-3, `crossing at {t}`)
		expect.truthy(p ~= nil and math.abs((p :: Vector3).Z - 2) < 1e-6, "crossing Z")
		local ct, d = ReadCause.closest(traj, 0, Vector3.new(-12, 0, 5))
		expect.truthy(math.abs(ct - 0.3) <= 1 / 120 + 1e-9 and math.abs(d - 3) < 0.1, `closest {ct} {d}`)
		local read: ReadCause.Read = {
			t = 0,
			team = "A",
			hitter = 7,
			tc = 0,
			retime = 0,
			reassign = 0,
			base = 0,
			pulled = 0,
			digs = {},
		}
		local spike: ReadCause.Spike =
			{ t = 0.05, hitter = 9, team = "B", contact = Vector3.zero, speed = 60, traj = traj }
		local rows = ReadCause.pair({ read }, { spike }, {})
		expect.equal(rows[1].spike, spike, "paired by time and team")
		local arm: ReadCause.Arm =
			{ name = "x", rows = rows, summary = MatchRecord.summarise({}), reads = 1, unpaired = 0 }
		local st = ReadCause.stats(arm)
		expect.equal(st["wrong hitter (read != spiker)"], "1 (100.0 %)", "wrong hitter")
		spike.hitter = 7
		expect.equal(ReadCause.stats(arm)["wrong hitter (read != spiker)"], "0 (0.0 %)", "right hitter")
		-- A-164 step 1: the speed rows compare in ball units. A full-charge read (speed power 1) of a full-charge spike
		-- at full stamina (it launches at BallSim.ballSpeed(Spike.MaxSpeed), x Ball.TimeScale) is exact; the old
		-- Config-unit compare said +21.0 at TimeScale 0.85 (the mutation).
		local max = Tune.get("Spike.MaxSpeed")
		read.sp, read.csp = 1, 1
		spike.speed = BallSim.ballSpeed(max)
		expect.equal(
			ReadCause.stats(arm)["read speed - real, median"],
			"+0.0",
			"full-charge read in ball units"
		)
		expect.equal(
			ReadCause.stats(arm)["commit speed - real, median"],
			"+0.0",
			"commit speed in ball units"
		)
		read.sp = 0.5
		local half = string.format("%+.1f", BallSim.ballSpeed(max) * 0.5 - BallSim.ballSpeed(max))
		expect.equal(
			ReadCause.stats(arm)["read speed - real, median"],
			half,
			"a half-power read is slow by half"
		)
		expect.truthy(
			string.format("%+.1f", max - BallSim.ballSpeed(max)) ~= "+0.0",
			"the Config-unit compare would not read exact (TimeScale ~= 1)"
		)
	end)
end
