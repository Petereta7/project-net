--!strict
-- T-072: the input-window matrix (tests/InputWindows) has no "fail" cell, and the pure InputLogic helpers.
local InputLogic = require("../src/shared/InputLogic")
local StillpointMath = require("../src/shared/StillpointMath")
local TechniqueMath = require("../src/shared/TechniqueMath")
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

	-- T-067 / T-068 freeze edge: the hitter's pick arriving -3 … +3 frames around untilT. Server frame: the pick remote
	-- and the Heartbeat timeout check run in either order; exactly one outcome, spike to the pick before untilT, spike
	-- lost from untilT on (pickReason "late" at realNow >= untilT, so a pick in the timeout frame is late either way).
	test("T-067 window: Stillpoint pick x timeout (exactly one of: spike to the pick, spike lost)", function()
		local T, dt = Windows.T, 1 / 60
		local untilT = T * dt
		for _, o in Windows.OFFSETS do
			for _, pickFirst in { true, false } do
				local frozen = true
				local outcomes: { string } = {}
				for f = 0, T + 10 do
					local now = f * dt
					local function heartbeat()
						if frozen and now >= untilT then
							frozen = false
							local e = TechniqueMath.freezeExit("timeout", true)
							table.insert(outcomes, if e.drop and e.spikeLost then "lost" else "timeout?")
						end
					end
					local function pick()
						if f ~= T + o then
							return
						end
						local reason = StillpointMath.pickReason({
							frozen = frozen,
							isHitter = true,
							realNow = now,
							untilT = untilT,
							targetReason = nil,
							hasPath = true,
						})
						if reason == nil then
							frozen = false
							local e = TechniqueMath.freezeExit("pick", true)
							table.insert(outcomes, if e.drop or e.spikeLost then "pick?" else "spike")
						end
					end
					if pickFirst then
						pick()
						heartbeat()
					else
						heartbeat()
						pick()
					end
				end
				local label = string.format(
					"%+d frames, pick %s",
					o,
					if pickFirst then "first" else "after the timeout check"
				)
				expect.equal(#outcomes, 1, label .. ": one outcome")
				expect.equal(outcomes[1], if o < 0 then "spike" else "lost", label)
			end
		end
	end)
end
