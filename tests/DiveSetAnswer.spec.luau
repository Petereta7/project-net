--!strict
-- R-128: a rejected diving set gives the dive's automatic pop back. ActionController keeps the diving set's clientTime;
-- DiveMath.afterSetAnswer decides what the server's answer does to (fired, setClientTime). The client's dive pop runs
-- only while `not fired and inHitWindow(now, diveAt)` (stepDive), and a second set is a diving set only while
-- divingSet(now, diveAt, fired) - both are modelled here with the real DiveMath.

local DiveMath = require("../src/shared/DiveMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local T0 = 500

-- The client after it sent a diving set at `setT` for a dive that started at `diveAt` (fireSet).
local function afterDivingSet(setT: number, diveAt: number): DiveMath.DiveSetState
	expect.truthy(DiveMath.divingSet(setT, diveAt, false), `the set at {setT} is a diving set`)
	return { fired = true, setClientTime = setT }
end

-- stepDive's gate at `now`.
local function popAllowed(state: DiveMath.DiveSetState, now: number, diveAt: number): boolean
	return not state.fired and DiveMath.inHitWindow(now, diveAt)
end

return function(test)
	test(
		"rejected diving set -> the pop and a second diving set are allowed again inside the window",
		function()
			local diveAt = T0
			local setT = T0 + 0.1
			for _, reason in { "stale", "root_mismatch", "out_of_range" } do
				local s = afterDivingSet(setT, diveAt)
				expect.equal(
					popAllowed(s, setT + 0.05, diveAt),
					false,
					`{reason}: no pop while the set is pending`
				)
				s = DiveMath.afterSetAnswer(s, { accepted = false, kind = "Set", clientTime = setT })
				expect.equal(s.fired, false, `{reason}: fired cleared`)
				expect.equal(s.setClientTime, nil, `{reason}: pending cleared`)
				expect.equal(popAllowed(s, setT + 0.1, diveAt), true, `{reason}: pop allowed again`)
				expect.equal(
					DiveMath.divingSet(setT + 0.1, diveAt, s.fired),
					true,
					`{reason}: second diving set allowed`
				)
			end
		end
	)

	test(
		"accepted diving set -> stays fired (no pop), pending cleared; a later reject changes nothing",
		function()
			local diveAt = T0
			local setT = T0 + 0.1
			local s = afterDivingSet(setT, diveAt)
			s = DiveMath.afterSetAnswer(s, { accepted = true, kind = "Set", clientTime = setT })
			expect.equal(s.fired, true, "still fired")
			expect.equal(s.setClientTime, nil, "pending cleared")
			expect.equal(popAllowed(s, setT + 0.05, diveAt), false, "no pop after an accepted diving set")
			s = DiveMath.afterSetAnswer(s, { accepted = false, kind = "Set", clientTime = setT })
			expect.equal(s.fired, true, "a late reject with the same clientTime after the accept: no change")
		end
	)

	test("answers that are not about the pending diving set change nothing", function()
		local diveAt = T0
		local setT = T0 + 0.1
		local cases: { { name: string, answer: DiveMath.SetAnswer } } = {
			{
				name = "reject of an older set",
				answer = { accepted = false, kind = "Set", clientTime = setT - 0.2 },
			},
			{
				name = "accept of an older set",
				answer = { accepted = true, kind = "Set", clientTime = setT - 0.2 },
			},
			{
				name = "reject of another kind, same clientTime",
				answer = { accepted = false, kind = "Receive", clientTime = setT },
			},
			{ name = "malformed clientTime", answer = { accepted = false, kind = "Set", clientTime = "x" } },
			{ name = "nil clientTime", answer = { accepted = false, kind = "Set", clientTime = nil } },
		}
		for _, c in cases do
			local s = DiveMath.afterSetAnswer(afterDivingSet(setT, diveAt), c.answer)
			expect.equal(s.fired, true, `{c.name}: still fired`)
			expect.equal(s.setClientTime, setT, `{c.name}: still pending`)
		end
		-- no diving set pending: the dive popped on its own (stepDive) or was cancelled (CancelDive) -> fired stays
		for _, fired in { true, false } do
			local s = DiveMath.afterSetAnswer(
				{ fired = fired, setClientTime = nil },
				{ accepted = false, kind = "Set", clientTime = setT }
			)
			expect.equal(s.fired, fired, `nothing pending (fired {fired}): no change`)
			expect.equal(s.setClientTime, nil, `nothing pending (fired {fired}): still none`)
		end
	end)

	test(
		"reject arriving -3..+3 frames around the window end: pop allowed exactly while the window is open",
		function()
			local diveAt = T0
			local windowEnd = diveAt + Tune.get("Dive.Duration") + Tune.get("Dive.HitWindowAfter")
			local setT = diveAt + 0.1
			for _, hz in { 30, 60, 144 } do
				local dt = 1 / hz
				for k = -3, 3 do
					-- the reject lands at the frame k frames from the window end; stepDive runs on that frame and after
					local arriveAt = windowEnd + k * dt
					local s = afterDivingSet(setT, diveAt)
					s = DiveMath.afterSetAnswer(s, { accepted = false, kind = "Set", clientTime = setT })
					local anyPop = false
					for f = 0, 3 do
						if popAllowed(s, arriveAt + f * dt, diveAt) then
							anyPop = true
						end
					end
					expect.equal(
						anyPop,
						k <= 0,
						`{hz} Hz, reject at window end {k >= 0 and "+" or ""}{k} frames`
					)
				end
			end
		end
	)
end
