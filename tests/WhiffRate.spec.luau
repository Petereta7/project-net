--!strict
-- T-173 part 1: tests/WhiffRate (tools/whiff_rate) on fixture events: a touched attack press, a whiff (no touch in the
-- window), a late touch (after the window), a touch by another bot, a press on a jump serve (not counted), a press
-- left open at the rally end and at the log end (whiffs), a double press (the first one whiffs).

local Tune = require("../src/shared/Tune")
local WhiffRate = require("./WhiffRate")
local expect = require("./expect")

local function task(bot: number, kind: string, t: number): any
	return { ev = "decision", action = kind, bot = bot, t = t, params = { kind = kind } }
end
local function press(bot: number, t: number): any
	return { ev = "decision", action = "press", bot = bot, t = t, params = { kind = "Spike" } }
end
local function touch(who: number, t: number, serve: boolean?): any
	return { ev = "touch", accepted = true, kind = "Spike", who = who, t = t, serve = serve == true }
end

return function(test)
	test("T-173: whiff rate fixture rows", function()
		local w = Tune.get("Spike.BufferTime")
		local events = {
			{ ev = "header", fps = 60 },
			{ ev = "rally", t = 0 },
			task(1, "attack", 0),
			press(1, 1),
			touch(1, 1 + w), -- inside the window: touched
			task(2, "attack", 1),
			press(2, 2), -- nothing: whiff
			task(3, "attack", 2),
			press(3, 3),
			touch(3, 3 + w + 0.1), -- after the window: whiff
			task(4, "attack", 3),
			press(4, 4),
			touch(5, 4.01), -- another bot's touch: 4 whiffs
			task(6, "jumpserve", 4),
			press(6, 5),
			touch(6, 5.01, true), -- a jump serve: not counted
			task(7, "attack", 5),
			press(7, 6), -- open at the rally end: whiff
			{ ev = "rally", t = 6.05 },
			task(8, "attack", 7),
			press(8, 7),
			press(8, 7.05), -- double press: the first whiffs, the second is touched
			touch(8, 7.06),
			task(9, "attack", 8),
			press(9, 8), -- open at the log end: whiff
		}
		local c = WhiffRate.new()
		WhiffRate.add(c, events)
		expect.equal(c.presses, 8)
		expect.equal(c.touched, 2)
		expect.equal(c.whiffs, 6)
		expect.near(WhiffRate.percent(c), 75, 1e-9)
		expect.equal(WhiffRate.percent(WhiffRate.new()), 0)
	end)
end
