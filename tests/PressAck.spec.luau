--!strict
-- T-187 part 3 (Coder A), item 4: the press acknowledgement (GAMEFEEL_RESPONSIVENESS §3.1, Responsiveness rows R1 / R2).
-- Every committed touch press (receive / set / spike / feint release, the floater hit press) gets a "heard you" on its
-- own frame: a 2-3 frame micro-pose, a charge-bar flash and, for an armed press, a soft tick quieter than the thump.
-- A spike released before the ball enters holds the cocked pose and swings when the ball enters (or whiffs at the
-- window's end); a landing drops the hold with no swing. Client presentation only: the hash doesn't move.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m1) PressAck.cues with `tick = true` for a fired press: row 2 fails.
--   (m2) PressAck.weight starting at 0 on the press frame (`r = elapsed / time`): row 4 fails.
--   (m3) armedSpikePose "landed" -> "swing": rows 3 and 5 fail.
--   (m4) releaseSpike firing PoseEvent before the fire decision (the old unconditional swing): row 8 fails.
--   (m5) Feedback.PressTickScale 1: row 6 fails.
--   (m6) CharacterController without the armed-spike SpikeCharge branch: row 9 fails.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local FeedbackMath = require("../src/shared/FeedbackMath")
local HUDMath = require("../src/shared/HUDMath")
local PoseMath = require("../src/shared/PoseMath")
local PressAck = require("../src/shared/PressAck")
local expect = require("./expect")

local ANIM = Config.Anim :: any
local ACK_TIME = ANIM.PressAck.Time :: number

local function contains(src: string, needle: string): number?
	return string.find(src, needle, 1, true)
end

-- The body of `local function <name>(` up to the next top-level `end`.
local function fnBody(src: string, name: string): string
	local at = contains(src, "local function " .. name .. "(")
	assert(at, name)
	local stop = contains(string.sub(src, at), "\nend\n")
	assert(stop, name .. " end")
	return string.sub(src, at, at + stop)
end

return function(test)
	test("T-187 row 1: the committed press effects and their ack kinds", function()
		expect.equal(PressAck.kindOf("ReceiveRelease", false), "Receive")
		expect.equal(PressAck.kindOf("SetRelease", false), "Set")
		expect.equal(PressAck.kindOf("SpikeRelease", false), "Spike")
		expect.equal(PressAck.kindOf("SpikeRelease", true), "Feint")
		expect.equal(PressAck.kindOf("TryServe", false), "Serve")
		for _, effect in
			{
				"ReceiveStart",
				"SpikeStart",
				"SpikeStartTakeoffPress",
				"SpikeFromTakeoff",
				"SpikeCancel",
				"Feint",
				"SetStart",
				"SetCancel",
				"TossJump",
				"TossFloater",
				"DropArmed",
				"DiveResume",
				"PracticeToss",
			}
		do
			expect.equal(PressAck.kindOf(effect, false), nil, effect)
		end
		-- every ack kind has a thump to scale (the tick) in Feedback.Kinds
		for _, kind in { "Receive", "Set", "Spike", "Feint", "Serve" } do
			expect.truthy((Config.Feedback.Kinds :: any)[kind] ~= nil, kind)
		end
	end)

	test(
		"T-187 row 2: cues on the press frame (tick only for an armed press; pose always; no HUD flash, A-256)",
		function()
			local fired = PressAck.cues(true)
			expect.equal(fired.tick, false, "fired: its thump plays this frame")
			expect.equal(fired.pose, true)
			expect.equal((fired :: any).flash, nil, "A-256: no charge-bar flash cue")
			local armed = PressAck.cues(false)
			expect.equal(armed.tick, true, "armed: the tick is the only sound this frame")
			expect.equal(armed.pose, true)
			expect.equal((armed :: any).flash, nil, "A-256: no charge-bar flash cue")
		end
	)

	test("T-187 row 3: spike release / armed outcome -> swing, hold or drop", function()
		expect.equal(PressAck.spikeOnRelease(true), "swing")
		expect.equal(PressAck.spikeOnRelease(false), "hold")
		expect.equal(PressAck.armedSpikePose("fire"), "swing")
		expect.equal(PressAck.armedSpikePose("expired"), "swing")
		expect.equal(PressAck.armedSpikePose("landed"), "drop")
		expect.equal(PressAck.armedSpikePose("wait"), "hold")
	end)

	test("T-187 row 4: micro-pose weight is full on the press frame and lasts 2-3 frames", function()
		expect.near(PressAck.weight(0, ACK_TIME), 1, 1e-12, "press frame")
		expect.near(PressAck.weight(-0.004, ACK_TIME), 1, 1e-12, "a stale clock counts as the press frame")
		expect.equal(PressAck.weight(ACK_TIME, ACK_TIME), 0)
		expect.equal(PressAck.weight(1, ACK_TIME), 0)
		expect.equal(PressAck.weight(0, 0), 0, "Time 0 = off")
		local last = 2
		for i = 0, 20 do
			local w = PressAck.weight(i * ACK_TIME / 20, ACK_TIME)
			expect.truthy(w <= last and w >= 0, `monotone at {i}`)
			last = w
		end
		-- frames that show it (the press frame's step runs 0..1 frame after the press)
		for _, case in
			{
				{ fps = 30, min = 2, max = 2 },
				{ fps = 60, min = 3, max = 3 },
				{ fps = 144, min = 7, max = 8 },
			}
		do
			for _, phase in { 0, 0.25, 0.5, 0.75 } do
				local dt = 1 / case.fps
				local shown = 0
				for n = 0, 30 do
					if PressAck.weight((n + phase) * dt, ACK_TIME) > 0 then
						shown += 1
					end
				end
				expect.truthy(
					shown >= case.min - (if phase > 0 then 1 else 0) and shown <= case.max,
					`{case.fps} fps phase {phase}: {shown} frames`
				)
				expect.truthy(
					PressAck.weight(phase * dt, ACK_TIME) > 0.2,
					`{case.fps} fps: visible on the first step`
				)
			end
		end
	end)

	test("T-187 row 5: -3..+3 frames around the ball's entry: one swing, on the right frame", function()
		-- release on frame R, the ball enters the sphere on frame E (in it from then on), buffer B frames, landing on L
		-- (nil = none). Frame by frame: the release swings when the ball is in, else holds; the armed spike swings on the
		-- entry frame within the buffer, on the expiry frame past it, and drops on a landing first.
		local function run(R: number, E: number, B: number, L: number?): (number, number?, string)
			local swings, swingAt, ending = 0, nil, "none"
			local armedUntil: number? = nil
			for f = R, R + 60 do
				if f == R then
					local fires = f >= E
					if PressAck.spikeOnRelease(fires) == "swing" then
						swings += 1
						swingAt = f
						ending = "fired"
						break
					end
					armedUntil = R + B
				else
					local outcome: "fire" | "expired" | "landed" | "wait" = "wait"
					if L and f >= L then
						outcome = "landed"
					elseif f >= E and f <= (armedUntil :: number) then
						outcome = "fire"
					elseif f > (armedUntil :: number) then
						outcome = "expired"
					end
					local pose = PressAck.armedSpikePose(outcome)
					if pose == "swing" then
						swings += 1
						swingAt = f
						ending = outcome
						break
					elseif pose == "drop" then
						ending = "landed"
						break
					end
				end
			end
			return swings, swingAt, ending
		end
		local B = math.floor(Config.Spike.BufferTime * 60 + 0.5)
		for d = -3, 3 do
			local E = 100
			local R = E + d
			local swings, at, ending = run(R, E, B, nil)
			expect.equal(swings, 1, `release {d} frames from entry: one swing`)
			expect.equal(
				at,
				math.max(R, E),
				`release {d}: the swing is on the entry frame (or the release if later)`
			)
			expect.equal(
				ending,
				if d < 0 then "fire" else "fired",
				`release {d}: armed then fired, or fired at once`
			)
			-- the buffer's end: entry on the last buffered frame fires, one later expires (a whiff swing)
			local s1, at1, end1 = run(R, R + B + d, B, nil)
			expect.equal(s1, 1, `entry {d} frames around the buffer's end: one swing`)
			if d <= 0 then
				expect.equal(end1, if R + B + d <= R then "fired" else "fire", `entry {d}: inside the buffer`)
				expect.equal(at1, math.max(R, R + B + d))
			else
				expect.equal(end1, "expired", `entry {d}: past the buffer -> whiff swing`)
				expect.equal(at1, R + B + 1, `entry {d}: the whiff swing on the first frame past the buffer`)
			end
			-- a landing before the entry drops the hold, never swings
			if d < 0 then
				local s2, _, end2 = run(R, E, B, R + 1)
				expect.equal(s2, 0, `release {d}, landing next frame: no swing`)
				expect.equal(end2, "landed")
			end
		end
	end)

	test("T-187 row 6: the tick is quieter than the thump and higher, scaled by the master volume", function()
		expect.truthy(Config.Feedback.PressTickScale > 0 and Config.Feedback.PressTickScale < 0.5, "scale")
		for kind in Config.Feedback.Kinds :: any do
			local thumpV, thumpP = FeedbackMath.touchSound(kind, 1)
			local tickV, tickP = FeedbackMath.pressTick(kind, 1)
			expect.truthy(
				tickV > 0 and tickV < thumpV * 0.5,
				`{kind}: tick {tickV} < half the thump {thumpV}`
			)
			expect.truthy(tickP > thumpP, `{kind}: higher`)
			expect.equal(FeedbackMath.pressTick(kind, 0), 0, `{kind}: master 0 = silent`)
			expect.near(FeedbackMath.pressTick(kind, 0.5), tickV * 0.5, 1e-12, `{kind}: x master`)
		end
		expect.equal(FeedbackMath.pressTick("Toss", 1), 0, "unknown kind silent")
	end)

	test("T-187 row 7: the armed charge (A-256: the press flash and its keys are gone)", function()
		-- A-256 (Q-201): T-254's bars hide the frame the charge ends, so the flash / linger keys were removed
		local hudCfg = Config.HUD :: any
		for _, key in { "ChargeLinger", "PressFlashTime", "PressFlashColour" } do
			expect.equal(hudCfg[key], nil, `Config.HUD.{key} removed`)
		end
		expect.equal((PressAck :: any).flash, nil, "PressAck.flash removed")
		-- a running charge wins; an armed release keeps the bar up at its released charge; nothing -> no bar
		local l1, f1 = HUDMath.pickChargeOrArmed(nil, "Spike", 0.4, "Receive", 0.9)
		expect.equal(l1, "Spike")
		expect.equal(f1, 0.4)
		local l2, f2 = HUDMath.pickChargeOrArmed(nil, nil, 0, "Spike", 0.7)
		expect.equal(l2, "Spike")
		expect.equal(f2, 0.7)
		local l3, f3 = HUDMath.pickChargeOrArmed(0.3, nil, 0, "Set", 0.2)
		expect.equal(l3, "Jump", "a jump charge on the ground beats an armed set")
		expect.equal(f3, 0.3)
		local l4 = HUDMath.pickChargeOrArmed(nil, nil, 0, nil, 0)
		expect.equal(l4, nil)
	end)

	test(
		"T-187 row 8: ActionController wiring (source): ack on the release frame, swing only when the touch goes",
		function()
			local src = fs.readFile("src/client/Controllers/ActionController.luau")
			for _, effect in { "ReceiveRelease", "SpikeRelease", "SetRelease" } do
				local fnName = if effect == "ReceiveRelease"
					then "releaseReceive"
					elseif effect == "SpikeRelease" then "releaseSpike"
					else "releaseSet"
				local at = contains(src, `elseif e == "{effect}" then`)
				expect.truthy(at ~= nil, effect)
				local line = string.sub(src, at :: number, (at :: number) + 120)
				expect.truthy(
					contains(line, `ackPress(e, {fnName}())`) ~= nil,
					`{effect} acks on its own frame`
				)
				local body = fnBody(src, fnName)
				expect.truthy(contains(body, 'return "fired"') ~= nil, `{fnName} reports a fire`)
				expect.truthy(contains(body, 'return "armed"') ~= nil, `{fnName} reports an arm`)
			end
			expect.truthy(contains(src, "ackPress(e, tryServe())") ~= nil, "TryServe acks")
			-- no feedback waits on the server: the ack runs inline, no yield / defer / remote
			local ack = fnBody(src, "ackPress")
			for _, bad in { "task.", "wait(", ":Invoke", "FireServer", "OnClientEvent" } do
				expect.equal(contains(ack, bad), nil, `ackPress has no {bad}`)
			end
			expect.truthy(contains(ack, "PressAck.cues(fired).tick") ~= nil, "tick by cues")
			expect.truthy(
				contains(ack, "ActionController.PressAck:Fire(kind, fired, charge)") ~= nil,
				"signal"
			)
			-- releaseSpike: the swing is decided by the fire, before fireSpike (thump + contact jump after the swing starts)
			local rel = fnBody(src, "releaseSpike")
			local decide =
				contains(rel, 'if PressAck.spikeOnRelease(fireAt ~= nil) == "swing" then') :: number
			local fireAt = contains(rel, "local fireAt = immediateServerTime(") :: number
			local pose = contains(rel, "ActionController.PoseEvent:Fire(") :: number
			local fire = contains(rel, "fireSpike(root, charge, feint, fireAt)") :: number
			expect.truthy(decide and fireAt and pose and fire, "pieces")
			expect.truthy(fireAt < decide and decide < pose and pose < fire, "fire decision -> swing -> send")
			local _, poses = string.gsub(rel, "PoseEvent:Fire", "")
			expect.equal(poses, 1, "one swing call, inside the decision")
			-- stepSpike: the landing drops, the fire swings before the send, the expiry swings
			local step = fnBody(src, "stepSpike")
			local landed = contains(step, 'armedSpikeSwing(a, "landed")') :: number
			local onFire = contains(step, 'armedSpikeSwing(a, "fire")') :: number
			local send = contains(step, "fireSpike(") :: number
			local expired = contains(step, 'armedSpikeSwing(a, "expired")') :: number
			expect.truthy(landed and onFire and send and expired, "all three outcomes")
			expect.truthy(onFire < send, "the swing starts before the send (the contact jump needs the shot)")
			local swing = fnBody(src, "armedSpikeSwing")
			expect.truthy(
				contains(swing, 'PressAck.armedSpikePose(outcome) == "swing"') ~= nil,
				"decided by PressAck"
			)
		end
	)

	test(
		"T-187 row 9: the armed hold stays visible (CharacterController / BodyAnimator / HUD source)",
		function()
			local cc = fs.readFile("src/client/Controllers/CharacterController.luau")
			local armed =
				contains(cc, "local armedKind, armedCharge = ActionController:GetArmedSpike()") :: number
			local setArmed = contains(cc, "if ActionController:IsSetArmed() then") :: number
			expect.truthy(
				armed and setArmed and armed < setArmed,
				"armed spike -> SpikeCharge, before the set hold"
			)
			expect.truthy(contains(cc, 'return "SpikeCharge", armedCharge') ~= nil, "at its released charge")
			local ba = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			local breath =
				contains(ba, "hold = idleBreath(st, hold, holdBase, airborne, isLocal, dt)") :: number
			local layer = contains(ba, "hold = pressAckLayer(st, hold, now)") :: number
			expect.truthy(breath and layer and breath < layer, "the micro-pose goes on the hold every step")
			expect.truthy(contains(ba, "ActionController.PressAck:Connect(") ~= nil, "BodyAnimator listens")
			expect.truthy(
				contains(fnBody(ba, "pressAckLayer"), "PressAck.weight(") ~= nil,
				"weight by PressAck"
			)
			-- T-254: the charge bars hide the frame the charge ends, so the HUD no longer holds an armed bar or flashes it
			-- (the HUD half of this row is retired; tests/HUDMath "T-254" rows pin the new rule).
			local hud = fs.readFile("src/client/Controllers/HUDController.luau")
			expect.equal(contains(hud, "ActionController:GetArmed()"), nil, "no armed bar (T-254)")
			expect.equal(contains(hud, "PressAck.flash("), nil, "no press flash on a hidden bar (T-254)")
		end
	)

	test("T-187 row 10: the micro-poses are small, valid and point the right way", function()
		local poses = ANIM.PressAck.Poses
		for _, kind in { "Receive", "Set", "Spike", "Feint" } do
			local def = poses[kind]
			expect.truthy(def ~= nil, kind)
			local pose = PoseMath.expand(def)
			for joint, jp in pose do
				for _, axis in { "pitch", "yaw", "roll" } do
					local v = (jp :: any)[axis]
					expect.truthy(v == nil or math.abs(v) <= 12, `{kind}.{joint}.{axis} small`)
				end
				if jp.offset then
					expect.truthy(jp.offset.Magnitude <= 0.1, `{kind}.{joint} offset small`)
				end
			end
		end
		-- the spike's commit deepens the cock: same direction as SpikeCocked's own angles
		local cock = PoseMath.expand(ANIM.Poses.SpikeCocked)
		local spike = PoseMath.expand(poses.Spike)
		for _, pair in { { "Waist", "yaw" }, { "RightShoulder", "pitch" }, { "RightElbow", "pitch" } } do
			local d = (spike[pair[1]] :: any)[pair[2]] :: number
			local c = (cock[pair[1]] :: any)[pair[2]] :: number
			expect.truthy(d * c > 0, `Spike {pair[1]}.{pair[2]} deepens the cock ({d} vs {c})`)
		end
		-- the receive's knees sink (more flexion: knee pitch < 0 in the sheet, like Stance)
		local recv = PoseMath.expand(poses.Receive)
		expect.truthy((recv.LeftKnee :: any).pitch < 0 and (recv.LeftHip :: any).pitch > 0, "receive sinks")
		-- tunable
		local tl = fs.readFile("src/shared/TuneList.luau")
		expect.truthy(contains(tl, '"Anim.PressAck.Time"') ~= nil, "TuneList Anim.PressAck.Time")
		expect.equal(contains(tl, '"HUD.PressFlashTime"'), nil, "A-256: TuneList HUD.PressFlashTime gone")
		expect.equal(contains(tl, '"HUD.ChargeLinger"'), nil, "A-256: TuneList HUD.ChargeLinger gone")
	end)
end
