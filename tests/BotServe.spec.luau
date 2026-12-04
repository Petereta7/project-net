--!strict
-- BotServe (T-102): the serve -> pass tracker the metrics replay reads (pass memory, recent zones, pass quality, zones),
-- and BotBrain.serveTask's seam serve pinned. T-171.6 (A-173): the serve-with-intent rows went with Bot.ServeIntent.

local BotBrain = require("../src/shared/BotBrain")
local BotLimits = require("../src/shared/BotLimits")
local BotServe = require("../src/shared/BotServe")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y
local SIDE = -1 -- the server is on side A; the receivers on +X
local SPOT = Vector3.new(-(Court.halfLength() + Config.Serve.BaselineGap), STAND, 3)

-- The pre-T-102 serveTask outputs (captured at 54f5938 with the code below the switch): seed, level, style, aim, tossAt.
local PINS = {
	{ 1, 1, "jump", 0.90630781650543213, 0, 0.42261826992034912, 3.1423202635183189 },
	{ 1, 0.5, "jump", 0.91247516870498657, 0, 0.4091322124004364, 3.1423202635183189 },
	{ 123456789, 0.5, "jump", 0.89945524930953979, 0, 0.43701291084289551, 3.0446208478367147 },
	{ 22932, 1, "floater", 0.90630781650543213, 0, 0.42261826992034912, 2.4153019404181295 },
	{ 22932, 0.5, "floater", 0.90231651067733765, 0, 0.43107417225837708, 2.4153019404181295 },
	{ 24926, 0.5, "floater", 0.89942747354507446, 0, 0.43707007169723511, 2.5086046950040428 },
}
local PIN_RECEIVERS = { { 30, 15 }, { 30, -15 }, { 50, 0 }, { 12, 8 }, { 45, -20 }, { 20, -2 } }

return function(test)
	test("serveTask is the pre-T-102 seam serve exactly (pinned draws)", function()
		local defs = {}
		for _, p in PIN_RECEIVERS do
			table.insert(defs, {
				pos = Vector3.new(p[1], STAND, p[2]),
				speed = Config.Movement.SprintSpeed,
				delay = BotLimits.reaction(),
			})
		end
		for _, pin in PINS do
			local t =
				BotBrain.serveTask(BotBrain.rng(pin[1] :: number), SIDE, 2, SPOT, defs, pin[2] :: number)
			local a = t.aim :: Vector3
			local tag = `seed {pin[1]} level {pin[2]}`
			expect.equal(t.style, pin[3], tag)
			expect.equal(a.X, pin[4], tag)
			expect.equal(a.Y, pin[5], tag)
			expect.equal(a.Z, pin[6], tag)
			expect.equal(t.tossAt, pin[7], tag)
		end
	end)

	test("memory: pass means per team and receiver, recent zones capped at ServeMemory", function()
		local mem = BotServe.newMemory()
		expect.equal(BotServe.passOf(mem, "B", 3), nil)
		BotServe.notePass(mem, "B", 3, 0.5)
		BotServe.notePass(mem, "B", 3, 1.5) -- clamped to 1
		BotServe.notePass(mem, "A", 3, 0)
		expect.near(BotServe.passOf(mem, "B", 3) :: number, 0.75, 1e-12)
		expect.near(BotServe.passOf(mem, "A", 3) :: number, 0, 1e-12)
		for i = 1, Config.Bot.ServeMemory + 3 do
			BotServe.noteServe(mem, "A", `k{i}`)
		end
		local recent = BotServe.recentOf(mem, "A")
		expect.equal(#recent, Config.Bot.ServeMemory)
		expect.equal(recent[#recent], `k{Config.Bot.ServeMemory + 3}`)
		local target = Vector3.new(20, 0, 4)
		expect.near(BotServe.passQuality(target, target), 1, 1e-12)
		expect.near(BotServe.passQuality(target + Vector3.new(0, 5, 6), target), 0.5, 1e-12)
		expect.equal(BotServe.passQuality(target + Vector3.new(50, 0, 0), target), 0)
	end)

	test("zones: 3 x 3 in the receiving half, deep / lateral thirds", function()
		local hl, hw = Court.halfLength(), Court.halfWidth()
		expect.equal(BotServe.zone(Vector3.new(1, 0, 0), SIDE), "d01")
		expect.equal(BotServe.zone(Vector3.new(hl - 1, 0, hw - 1), SIDE), "d20")
		expect.equal(BotServe.zone(Vector3.new(hl - 1, 0, -(hw - 1)), SIDE), "d22")
		expect.equal(BotServe.zone(Vector3.new(-(hl - 1), 0, hw - 1), 1), "d22")
	end, { slow = true })

	test(
		"T-102 part 2: the serve -> pass tracker fills the memory (set contact vs setter target; errors 0; aces nothing)",
		function()
			local mem, tr = BotServe.newMemory(), BotServe.newTrack()
			local serveFrom = Vector3.new(-(Court.halfLength() + 2), 8, 0) -- A serves from -X; B receives on +X
			local landing = Vector3.new(Court.halfLength() - 3, 0, Court.halfWidth() - 3)
			local target = BotTeam.setterTarget(1)
			-- 1) serve, receive by 21, set by 22 right on the setter target: quality 1; the serve zone is noted.
			BotServe.onTouch(mem, tr, "A", 1, true, serveFrom, landing)
			expect.equal(BotServe.recentOf(mem, "A")[1], BotServe.zone(landing, -1))
			BotServe.onTouch(mem, tr, "B", 21, false, Vector3.new(40, 4, 10))
			expect.equal(BotServe.passOf(mem, "B", 21), nil) -- read at the next touch
			BotServe.onTouch(mem, tr, "B", 22, false, target)
			expect.near(BotServe.passOf(mem, "B", 21) :: number, 1, 1e-12)
			expect.equal(BotServe.passOf(mem, "B", 22), nil) -- the setter isn't the passer
			-- Later touches in the rally note nothing.
			BotServe.onTouch(mem, tr, "B", 23, false, Vector3.new(5, 10, 0))
			BotServe.onTouch(mem, tr, "A", 2, false, Vector3.new(-5, 10, 0))
			expect.near(BotServe.passOf(mem, "B", 21) :: number, 1, 1e-12)
			-- 2) the set played half a scale away: quality 0.5.
			BotServe.onTouch(mem, tr, "A", 1, true, serveFrom, landing)
			BotServe.onTouch(mem, tr, "B", 24, false, Vector3.new(40, 4, 10))
			BotServe.onTouch(
				mem,
				tr,
				"B",
				22,
				false,
				target + Vector3.new(0, 3, Tune.get("Bot.ServePassScale") / 2)
			)
			expect.near(BotServe.passOf(mem, "B", 24) :: number, 0.5, 1e-9)
			-- 3) the pass goes straight back over (the serving team touches next): 0.
			BotServe.onTouch(mem, tr, "A", 1, true, serveFrom, landing)
			BotServe.onTouch(mem, tr, "B", 25, false, Vector3.new(40, 4, 10))
			BotServe.onTouch(mem, tr, "A", 3, false, Vector3.new(-3, 9, 0))
			expect.near(BotServe.passOf(mem, "B", 25) :: number, 0, 1e-12)
			-- 4) the pass hits the floor (the next serve flushes it): 0. B serves from +X now; A receives.
			BotServe.onTouch(mem, tr, "A", 1, true, serveFrom, landing)
			BotServe.onTouch(mem, tr, "B", 26, false, Vector3.new(40, 4, 10))
			BotServe.onTouch(
				mem,
				tr,
				"B",
				7,
				true,
				Vector3.new(Court.halfLength() + 2, 8, 0),
				Vector3.new(-30, 0, 0)
			)
			expect.near(BotServe.passOf(mem, "B", 26) :: number, 0, 1e-12)
			-- ... and A's pass is read against A's setter target (side -1).
			BotServe.onTouch(mem, tr, "A", 31, false, Vector3.new(-40, 4, 0))
			BotServe.onTouch(mem, tr, "A", 32, false, BotTeam.setterTarget(-1))
			expect.near(BotServe.passOf(mem, "A", 31) :: number, 1, 1e-12)
			-- 5) an ace (the next serve with no receiving touch) blames nobody.
			BotServe.onTouch(mem, tr, "A", 1, true, serveFrom, landing)
			BotServe.onTouch(mem, tr, "A", 1, true, serveFrom, landing)
			local n = 0
			for _ in mem.passes.B do
				n += 1
			end
			expect.equal(n, 4) -- 21, 24, 25, 26
			expect.equal(#BotServe.recentOf(mem, "A"), math.min(6, Config.Bot.ServeMemory))
		end
	)
end
