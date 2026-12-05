--!strict
-- T-043: contact feedback rules (volume / pitch per kind, bounce volume curve, puff sizes, echo dedupe).

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local DeadBall = require("../src/shared/DeadBall")
local FeedbackMath = require("../src/shared/FeedbackMath")
local expect = require("./expect")

local ME = 111
local OTHER = 222

return function(test)
	test("volume and pitch per kind (spec table), x master", function()
		local cases = {
			{ "Receive", 0.6, 1.0 },
			{ "Set", 0.5, 1.15 },
			{ "Spike", 0.9, 0.85 },
			{ "Feint", 0.4, 1.2 },
			{ "Block", 0.8, 0.9 },
			{ "Dive", 0.6, 1.0 },
			{ "Serve", 0.7, 1.06 }, -- T-187 item 1: the float serve is no longer silent
		}
		for _, c in cases do
			local v, p = FeedbackMath.touchSound(c[1], 1)
			expect.near(v, c[2], 1e-9, `{c[1]} volume`)
			expect.near(p, c[3], 1e-9, `{c[1]} pitch`)
		end
		local v = FeedbackMath.touchSound("Spike", 0.8)
		expect.near(v, 0.72, 1e-9, "Spike at master 0.8")
		expect.equal((FeedbackMath.touchSound("Receive", 0)), 0, "master 0 = silent")
		expect.near((FeedbackMath.touchSound("Receive", 5)), 0.6, 1e-9, "master clamped to 1")
		expect.equal((FeedbackMath.touchSound("Toss", 1)), 0, "unknown kind = silent")
	end)

	test("bounce volume: silent at <= 4, linear to the 0.7 cap at 20", function()
		expect.equal(FeedbackMath.bounceVolume(0, 1), 0, "0")
		expect.equal(FeedbackMath.bounceVolume(4, 1), 0, "4 -> 0")
		expect.near(FeedbackMath.bounceVolume(12, 1), 0.35, 1e-9, "12 -> half")
		expect.near(FeedbackMath.bounceVolume(20, 1), 0.7, 1e-9, "20 -> 0.7")
		expect.near(FeedbackMath.bounceVolume(60, 1), 0.7, 1e-9, "capped")
		expect.near(FeedbackMath.bounceVolume(20, 0.5), 0.35, 1e-9, "x master")
	end)

	test("puff sizes: 0.8 -> 3.0, spike x1.3", function()
		local a, b = FeedbackMath.puffSizes("Receive")
		expect.near(a, 0.8, 1e-9, "receive start")
		expect.near(b, 3.0, 1e-9, "receive end")
		a, b = FeedbackMath.puffSizes("Spike")
		expect.near(a, 1.04, 1e-9, "spike start")
		expect.near(b, 3.9, 1e-9, "spike end")
	end)

	-- T-187 item 2. Mutation notes: centre at the contact (old behaviour) -> the overlap rows fail; +vOut instead of -vOut
	-- -> the "behind" row fails; the START radius in place of the end radius -> the fallback row's distance check fails.
	test(
		"T-187: the puff sits behind the ball (along -vOut) and never covers it, even fully grown",
		function()
			local ballR = Config.Ball.Diameter / 2
			local contact = Vector3.new(3, 9, -4)
			for _, kind in { "Receive", "Set", "Spike", "Serve", "Block", "Dive", "Feint" } do
				local _, to = FeedbackMath.puffSizes(kind)
				for _, v in { Vector3.new(0, 30, 10), Vector3.new(40, -25, 0), Vector3.new(-3, 12, -60) } do
					local c = FeedbackMath.puffCentre(contact, v, kind, nil)
					expect.truthy((c - contact):Dot(v) < 0, `{kind}: behind the ball`)
					expect.near((c - contact).Unit:Dot(-v.Unit), 1, 1e-5, `{kind}: on the -vOut line`)
					-- the grown puff (end radius) clears the ball at the contact and every later sample (the ball leaves)
					for i = 0, 18 do
						local t = i / 100
						local ball = contact + v * t + Vector3.new(0, -0.5 * Config.Ball.Gravity * t * t, 0)
						local gap = (ball - c).Magnitude - ballR - to / 2
						expect.truthy(gap > 0, `{kind} t {t}: puff overlaps the ball by {-gap}`)
					end
				end
			end
		end
	)

	test(
		"T-187: a ball leaving at no speed puts the puff away from the viewer (fallback), else below",
		function()
			local contact = Vector3.new(0, 8, 0)
			local look = Vector3.new(0, 0, -1)
			local c = FeedbackMath.puffCentre(contact, Vector3.zero, "Set", look)
			expect.truthy((c - contact):Dot(look) > 0, "away from the camera")
			c = FeedbackMath.puffCentre(contact, nil, "Set", nil)
			expect.truthy(c.Y < contact.Y, "no direction at all: below")
			local _, to = FeedbackMath.puffSizes("Set")
			expect.near(
				(c - contact).Magnitude,
				Config.Ball.Diameter / 2 + to / 2 + Config.Feedback.PuffBehindGap,
				1e-5,
				"distance"
			)
		end
	)

	test("dedupe: the hitter's predicted touch suppresses its echo once; others play", function()
		local played = FeedbackMath.newPlayed()
		FeedbackMath.remember(played, 10.5)
		local echo = { toucher = ME, requestTime = 10.5 }
		expect.equal(FeedbackMath.shouldPlayTouch(echo, ME, played), false, "own echo skipped")
		expect.equal(
			FeedbackMath.shouldPlayTouch(echo, ME, played),
			true,
			"a second copy is not suppressed again"
		)
		expect.equal(
			FeedbackMath.shouldPlayTouch({ toucher = OTHER, requestTime = 10.5 }, ME, played),
			true,
			"another player's touch plays"
		)
		FeedbackMath.remember(played, 11)
		expect.equal(
			FeedbackMath.shouldPlayTouch({ toucher = OTHER, requestTime = 11 }, ME, played),
			true,
			"same time, other toucher plays"
		)
		expect.equal(
			FeedbackMath.shouldPlayTouch({ toucher = ME, requestTime = 12 }, ME, played),
			true,
			"own touch never predicted plays"
		)
	end)

	test("non-touch broadcasts never play (bounces, tape, drops, launches)", function()
		local played = FeedbackMath.newPlayed()
		expect.equal(
			FeedbackMath.shouldPlayTouch({ toucher = OTHER }, ME, played),
			false,
			"net bounce: no requestTime"
		)
		expect.equal(FeedbackMath.shouldPlayTouch({ requestTime = 3 }, ME, played), false, "no toucher")
		expect.equal(FeedbackMath.shouldPlayTouch({}, ME, played), false, "launch")
	end)

	test("remembered request times are bounded", function()
		local played = FeedbackMath.newPlayed()
		for i = 1, Config.Feedback.DedupeMemory + 5 do
			FeedbackMath.remember(played, i)
		end
		expect.equal(#played.times, Config.Feedback.DedupeMemory, "bounded")
		expect.equal(played.times[1], 6, "oldest dropped first")
	end)

	test("DeadBall counts floor impacts with the impact speed", function()
		local d = DeadBall.new(Vector3.new(5, BallSim.floorContactY(), 0), Vector3.new(0, -20, 0), 0)
		DeadBall.advanceTo(d, 0.05)
		expect.equal(d.impacts, 1, "first landing is an impact")
		expect.truthy(d.lastImpactSpeed >= 20, `impact speed {d.lastImpactSpeed}`)
		DeadBall.advanceTo(d, 10)
		expect.truthy(d.impacts >= 2, `bounces counted: {d.impacts}`)
		expect.truthy(d.lastImpactSpeed < 20, "later impacts slower")
	end)
end
