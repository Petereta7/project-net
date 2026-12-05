--!strict
-- T-187 part 2 (Coder A): two presentation-only press fixes (GAMEFEEL_RESPONSIVENESS §3.2 / §3.6).
--   Item 5: our spike's swing jumps ahead when its touch is sent (HitStop.contactShift), so the hitting hand meets the
--           ball on the first step at least Anim.SpikeContactLead (half a frame) after the send: the next frame, with the
--           thump, the camera kick and the hit-stop.
--   Item 8: the holds the local player starts with a press (Anim.PlayerHolds) blend in over Anim.PlayerHoldBlendIn
--           (QuadOut ease-out); every other hold and every blend-out keeps its old time (PoseMath.holdBlend).
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m1) contactShift without the `math.max(elapsed, ...)` (can run backwards): row 2 fails.
--   (m2) contactShift with the lead not scaled by k (`contactAt - lead`): row 1 fails at k 0.5 / 2.
--   (m5) Config SpikeContactLead back to 1 / 60: row 1 fails (the lead row and every `gap >= LEAD` next-step row).
--   (m3) holdBlend ignoring isLocal: row 3 "remote Stance keeps BlendIn" fails.
--   (m4) BodyAnimator's SpikeContact handler without `shot.start = now - shown / k`: row 5 fails (source row).

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local HitStop = require("../src/shared/HitStop")
local PoseMath = require("../src/shared/PoseMath")
local expect = require("./expect")

local ANIM = Config.Anim :: any
local LEAD = ANIM.SpikeContactLead :: number
local FRAMES = ANIM.HitStopFrames :: number

local function tune(key: string): number
	local path = string.match(key, "^Anim%.(.+)$") :: string
	return ANIM[path] :: number
end

-- The spike's contact on the default fast arm (BodyAnimator's fastSpeeds).
local function spikeContact(): number
	local speeds: { [string]: number } = {}
	for name in ANIM.OneShots.Spike.FastJoints do
		speeds[name] = ANIM.SpikeArmSpeed
	end
	return HitStop.contactAt(ANIM.OneShots.Spike, speeds)
end

return function(test)
	-- The frame (seconds after the send) on which the hand reaches the ball: the send is `gap` before the next animation
	-- step, steps then run every dt (BodyAnimator: shot.start = send - shown / k).
	local function handFrame(contact: number, k: number, lead: number, gap: number, dt: number): number?
		local shown, at = HitStop.contactShift(0, contact, k, lead)
		local stop = HitStop.new(at, FRAMES)
		for n = 0, 120 do
			local after = gap + n * dt
			if HitStop.frame(stop, shown / k + after, k, true) == "write" then
				return after
			end
		end
		return nil
	end

	test(
		"T-187 row 1: a touch sent at the release puts the hand on the ball by the next frame at any fps / clock rate",
		function()
			local contact = spikeContact()
			expect.near(
				LEAD,
				1 / 120,
				1e-5,
				"lead = half a 60 fps frame (Studio: a full frame landed a frame late)"
			)
			for _, k in { 1, 0.5, 2 } do
				local shown, at = HitStop.contactShift(0, contact, k, LEAD)
				expect.near(at, contact, 1e-12, `k {k}: the hold is at the hand's contact`)
				expect.near(shown, contact - LEAD * k, 1e-12, `k {k}: shown clock`)
				for _, fps in { 30, 60, 75, 144, 240 } do
					local dt = 1 / fps
					-- gap: a real press (the step runs ~1 ms after the input stage) up to a send right after a step
					for _, gap in { 0.001, 0.25 * dt, 0.5 * dt, 0.95 * dt, dt } do
						local after = handFrame(contact, k, LEAD, gap, dt)
						expect.truthy(after ~= nil, `k {k} fps {fps} gap {gap}: the hold is written`)
						local a = after :: number
						expect.truthy(
							a >= LEAD - 1e-9,
							`k {k} fps {fps} gap {gap}: not before the lead ({a})`
						)
						expect.truthy(
							a <= LEAD + dt + 1e-9,
							`k {k} fps {fps} gap {gap}: within a frame of the lead ({a})`
						)
						if gap >= LEAD then
							expect.near(a, gap, 1e-9, `k {k} fps {fps} gap {gap}: the very next step`)
						end
					end
				end
			end
			-- Studio case (send ~0.95 of a frame before the next step at 60 fps): a full-frame lead misses that step
			local dt = 1 / 60
			expect.near(
				handFrame(contact, 1, LEAD, 0.95 * dt, dt) :: number,
				0.95 * dt,
				1e-9,
				"half-frame lead: next step"
			)
			expect.near(
				handFrame(contact, 1, 1 / 60, 0.95 * dt, dt) :: number,
				1.95 * dt,
				1e-9,
				"1/60 lead: a frame late"
			)
			-- before T-187 the hand met the ball contactAt / k after the thump: ~5 frames at k 1
			expect.truthy(contact > 4 / 60, "the old gap was more than 4 frames")
		end
	)

	test(
		"T-187 row 2: never backwards; a swing already past the lead keeps its clock, past contact holds now",
		function()
			local contact = spikeContact()
			local shown, at = HitStop.contactShift(contact - 0.005, contact, 1, LEAD)
			expect.near(shown, contact - 0.005, 1e-12, "inside the lead: unchanged")
			expect.near(at, contact, 1e-12)
			shown, at = HitStop.contactShift(contact + 0.03, contact, 1, LEAD)
			expect.near(shown, contact + 0.03, 1e-12, "past contact: unchanged")
			expect.near(at, contact + 0.03, 1e-12, "past contact: the hold starts now (T-162)")
			shown = HitStop.contactShift(0.02, contact, 1, LEAD)
			expect.near(shown, contact - LEAD, 1e-12, "a buffered send early in the swing jumps forward")
			shown = HitStop.contactShift(0, contact, 1, 0)
			expect.near(shown, contact, 1e-12, "lead 0: at contact now")
			shown = HitStop.contactShift(0, 0.005, 1, LEAD)
			expect.near(shown, 0, 1e-12, "a contact inside the lead: the clock stays at 0")
			shown = HitStop.contactShift(0, contact, 1, -1)
			expect.near(shown, contact, 1e-12, "a negative lead is 0")
		end
	)

	test(
		"T-187 row 3: own pressed holds blend in over PlayerHoldBlendIn; everything else unchanged",
		function()
			local holds = ANIM.PlayerHolds :: { [string]: boolean }
			local short = ANIM.PlayerHoldBlendIn :: number
			expect.truthy(short >= 0.06 and short <= 0.08, "spec: 0.06-0.08 s")
			for _, name in { "Stance", "SetReady", "Block", "JumpCharge" } do
				expect.truthy(holds[name] == true, `{name} is a player hold`)
				expect.near(PoseMath.holdBlend(name, true, holds, tune), short, 1e-12, `own {name}: short`)
				expect.near(
					PoseMath.holdBlend(name, false, holds, tune),
					ANIM.BlendIn,
					1e-12,
					`remote {name} keeps BlendIn`
				)
			end
			for _, isLocal in { true, false } do
				expect.near(
					PoseMath.holdBlend("None", isLocal, holds, tune),
					ANIM.BlendOut,
					1e-12,
					"blend-out kept"
				)
				expect.near(
					PoseMath.holdBlend("SpikeCharge", isLocal, holds, tune),
					ANIM.SpikeCockBlend,
					1e-12,
					"cock kept"
				)
				expect.near(
					PoseMath.holdBlend("Dive", isLocal, holds, tune),
					1e-3,
					1e-12,
					"dive from the output"
				)
				for _, name in { "Ready", "Airborne", "Recharge", "Run", "Force:Stance" } do
					expect.near(
						PoseMath.holdBlend(name, isLocal, holds, tune),
						ANIM.BlendIn,
						1e-12,
						`{name} keeps BlendIn`
					)
				end
			end
			expect.truthy(ANIM.BlendOut > short, "blend-outs stay longer than the press blend-in")
		end
	)

	test("T-187 row 4: the press shows more on its first frames (QuadOut weight at 30 / 60 fps)", function()
		local short = ANIM.PlayerHoldBlendIn :: number
		local old = ANIM.BlendIn :: number
		for _, fps in { 30, 60 } do
			local dt = 1 / fps
			local new1 = PoseMath.ease("QuadOut", dt / short)
			local old1 = PoseMath.ease("QuadOut", dt / old)
			expect.truthy(new1 > old1 + 0.1, `{fps} fps: first frame {new1} vs {old1}`)
		end
		-- 60 fps: done on frame 5 (0.0833 s >= 0.07), was frame 8 (0.12)
		expect.near(PoseMath.ease("QuadOut", 5 / 60 / short), 1, 1e-12, "60 fps: full by frame 5")
		expect.truthy(PoseMath.ease("QuadOut", 4 / 60 / short) < 1, "and not before frame 5")
		expect.truthy(PoseMath.ease("QuadOut", 0.5) > 0.5, "an ease-out (fast start)")
	end)

	test("T-187 row 5: BodyAnimator wiring (source)", function()
		local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		expect.truthy(
			string.find(
				src,
				"st.holdBlend = PoseMath.holdBlend(name, isLocal, ANIM.PlayerHolds :: any, Tune.get)",
				1,
				true
			) ~= nil,
			"the hold switch uses holdBlend"
		)
		local conn = string.find(src, "ActionController.SpikeContact:Connect(", 1, true) :: number
		expect.truthy(conn ~= nil, "SpikeContact handler")
		local body = string.sub(src, conn, string.find(src, "\n\tend)\n", conn, true) :: number)
		local shift = string.find(body, "HitStop.contactShift(", 1, true)
		local start = string.find(body, "shot.start = now - shown / k", 1, true)
		local stop = string.find(body, "shot.stop = newStop(shot, at)", 1, true)
		expect.truthy(shift and start and stop, "shift, move the start, arm the stop")
		expect.truthy((shift :: number) < (start :: number) and (start :: number) < (stop :: number), "order")
		expect.truthy(
			string.find(body, 'Tune.get("Anim.SpikeContactLead")', 1, true) ~= nil,
			"lead through Tune"
		)
	end)
end
