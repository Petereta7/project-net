--!strict
-- TouchReadout (T-029): required cases from the task.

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
end
