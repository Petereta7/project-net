--!strict
-- T-072: the input-window matrix (tests/InputWindows) has no "fail" cell, and the pure InputLogic helpers.
local InputLogic = require("../src/shared/InputLogic")
local Windows = require("./InputWindows")
local expect = require("./expect")

return function(test)
	for _, row in Windows.evaluate() do
		test(string.format("T-072 window: %s x %s", row.case.input, row.case.transition), function()
			for _, cell in row.cells do
				if cell.status == "fail" then
					error(string.format("%s %+d frames: %s", row.case.id, cell.offset, cell.note or "?"))
				end
			end
		end)
	end

	test("T-072: insideOwnTakeoff", function()
		local f = 1 / 60
		expect.equal(InputLogic.insideOwnTakeoff(nil, false, false, 1, 0.15), false, "no release (walk-off)")
		expect.equal(InputLogic.insideOwnTakeoff(1, false, false, 1, 0.15), true, "release frame")
		expect.equal(InputLogic.insideOwnTakeoff(1, false, false, 1 + 3 * f, 0.15), true, "+3 frames")
		expect.equal(InputLogic.insideOwnTakeoff(1, false, true, 1 + 3 * f, 0.15), false, "airborne")
		expect.equal(InputLogic.insideOwnTakeoff(1, true, false, 1.5, 0.15), false, "landed")
		expect.equal(InputLogic.insideOwnTakeoff(1, false, false, 1.2, 0.15), false, "grace over")
	end)

	test("T-072: jumpMayCharge / jumpResumes / diveDecision", function()
		expect.equal(InputLogic.jumpMayCharge(true, false, false, false), true)
		expect.equal(InputLogic.jumpMayCharge(false, false, false, false), false, "air")
		expect.equal(InputLogic.jumpMayCharge(true, true, false, false), false, "take-off frames")
		expect.equal(InputLogic.jumpMayCharge(true, false, true, false), false, "recharging")
		expect.equal(InputLogic.jumpMayCharge(true, false, false, true), false, "diving")
		expect.equal(InputLogic.jumpResumes(true, true, false, true, false, false, false), true)
		expect.equal(InputLogic.jumpResumes(true, false, false, true, false, false, false), false, "released")
		expect.equal(
			InputLogic.jumpResumes(false, true, false, true, false, false, false),
			false,
			"not pending"
		)
		expect.equal(
			InputLogic.jumpResumes(true, true, true, true, false, false, false),
			false,
			"already charging"
		)
		expect.equal(InputLogic.diveDecision(true, false, false), "now")
		expect.equal(InputLogic.diveDecision(false, false, false), "queue")
		expect.equal(InputLogic.diveDecision(true, true, false), "queue", "take-off frames")
		expect.equal(InputLogic.diveDecision(true, false, true), "none")
	end)

	test("T-072: reset clears everything", function()
		local s = InputLogic.new()
		s.spikeCharging, s.blockHeld, s.jumpReleasedAt, s.spikeTakeoffAt = true, true, 3, 3
		InputLogic.reset(s)
		expect.equal(s.spikeCharging, false)
		expect.equal(s.blockHeld, false)
		expect.equal(s.jumpReleasedAt, nil)
		expect.equal(s.spikeTakeoffAt, nil)
	end)
end
