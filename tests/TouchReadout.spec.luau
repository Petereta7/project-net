--!strict
-- TouchReadout (T-029): required cases from the task.
-- Mutation notes (STANDBY, Coder C, 2026-12-05): 21 hand-written mutants of src/shared/TouchReadout.luau (timingText's nil test /
-- rounding / scale, formatAccepted's format and field order, formatWhiff's nil test / rounding, the REJECTED / no-answer texts,
-- lateBy's nil / future / window tests and the late sign) against every spec that requires it (TouchReadout; SettingsSchema reads
-- only Config). 13 killed before; the "mutation:" rows below kill 7 more (round -> floor / ceil in both texts, the same-frame
-- release `>` -> `>=`, the window edge `<=` -> `<` and a widened window). 1 equivalent: `late = math.abs(releasedAt - lastInside)`
-- (a lastInside after the release returns nil before `late` is computed, so the difference is never negative).

local TouchReadout = require("../src/shared/TouchReadout")
local expect = require("./expect")

return function(test)
	test("formatAccepted buffered receive", function()
		expect.equal(
			TouchReadout.formatAccepted({
				kind = "Receive",
				charge = 1,
				power = 1,
				timing = 0.08,
				speed = 41.234,
				distance = 24.56,
			}),
			"Receive  c1.00  p1.00  early 80 ms  v41.2  d24.6"
		)
	end)

	test("formatAccepted in box spike", function()
		expect.equal(
			TouchReadout.formatAccepted({
				kind = "Spike",
				charge = 0.5,
				power = 0.6,
				timing = nil,
				speed = 99.7,
				distance = 16.28,
			}),
			"Spike  c0.50  p0.60  in box  v99.7  d16.3"
		)
	end)

	test("formatWhiff", function()
		expect.equal(TouchReadout.formatWhiff("Receive", 0.04), "Receive  WHIFF  late 40 ms")
		expect.equal(TouchReadout.formatWhiff("Spike", nil), "Spike  WHIFF  no ball")
	end)

	test("formatRejected / formatNoAnswer / timingText(0)", function()
		expect.equal(TouchReadout.formatRejected("Set", "out_of_range"), "Set  REJECTED  out_of_range")
		expect.equal(TouchReadout.formatNoAnswer("Set"), "Set  (no server answer)")
		expect.equal(TouchReadout.timingText(0), "early 0 ms")
	end)

	test("lateBy window", function()
		expect.near(TouchReadout.lateBy(9.9, 10, 0.5) :: number, 0.1, 1e-9)
		expect.equal(TouchReadout.lateBy(9.4, 10, 0.5), nil)
		expect.equal(TouchReadout.lateBy(nil, 10, 0.5), nil)
		expect.equal(TouchReadout.lateBy(10.1, 10, 0.5), nil)
	end)

	test("mutation: both texts round to the nearest ms (not floor / ceil)", function()
		expect.equal(TouchReadout.timingText(0.0796), "early 80 ms")
		expect.equal(TouchReadout.timingText(0.0804), "early 80 ms")
		expect.equal(TouchReadout.formatWhiff("Dig", 0.0396), "Dig  WHIFF  late 40 ms")
		expect.equal(TouchReadout.formatWhiff("Dig", 0.0404), "Dig  WHIFF  late 40 ms")
	end)

	test("mutation: a ball that left on the release frame is 0 ms late, not 'no ball'", function()
		expect.equal(TouchReadout.lateBy(10, 10, 0.5), 0)
	end)

	test("mutation: the late window includes its edge and nothing past it", function()
		-- exact binary values: 10 - 9.5 = 0.5 and 10 - (9.5 - 1/1024) = 0.5 + 1/1024, no rounding
		expect.equal(TouchReadout.lateBy(9.5, 10, 0.5), 0.5)
		expect.equal(TouchReadout.lateBy(9.5 - 1 / 1024, 10, 0.5), nil)
	end)
end
