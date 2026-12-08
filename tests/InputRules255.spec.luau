--!strict
-- T-255 part C slice 2 (item 1, the SPIKED client dump's input rules, docs/research/SPIKED_CLIENT_DUMP.md §7): each rule
-- verified through tests/InputSim (InputLogic driven frame by frame the way ActionController / CharacterController call
-- it) at 30 / 60 / 144 fps with the input −3 … +3 frames around its transition, plus the pure helpers.
--   (a) every charge press restarts its meter at 0; F <-> R mid-charge restarts the set charge (was: ignored)
--   (b) one RMB, in this order: holding the ball -> the jump-serve toss; a spike charge running -> tip (our feint);
--       airborne -> block; else the receive stance (verified, unchanged)
--   (c) no receive stance from the Space press until the landing; back on the landing if RMB is still held (was: the
--       stance showed through the jump charge)
--   (d) a set / receive released at 0 charge does nothing (was: a 0-charge touch)
--   (e) no jump while holding the ball / diving / holding V / with the root >= Jump.MaxRootHeight up; no sprint or V
--       start in the air or while charging a jump (was: V cancelled the charge; Shift started a sprint in the air)
--   (f) a set charge running when Space is pressed carries through the jump (verified, unchanged)
local Config = require("../src/shared/Config")
local InputLogic = require("../src/shared/InputLogic")
local Sim = require("./InputSim")
local expect = require("./expect")

local RATES = { 30, 60, 144 }
local OFFSETS = { -3, -2, -1, 0, 1, 2, 3 }
local T = 30 -- the transition frame (60 fps frames, through Sim.frames60)

local function press(f: number, a: string): Sim.Input
	return { frame = f, action = a, down = true }
end
local function release(f: number, a: string): Sim.Input
	return { frame = f, action = a, down = false }
end

local function count(r: Sim.Result, e: string): number
	return #Sim.frames(r, e)
end

local function env(fields: { [string]: any }?): InputLogic.Env
	local e: { [string]: any } = {
		now = 1,
		airborne = false,
		holdingServe = false,
		ownTossLive = false,
		diving = false,
		primaryDown = false,
		bumpDown = false,
		grace = Config.Spike.TakeoffGrace,
		tossLandBuffer = Config.Serve.TossLandBuffer,
	}
	for k, v in fields or {} do
		e[k] = v
	end
	return e :: any
end

return function(test)
	test("T-255 C1: Config Jump.MaxRootHeight 5 and the pure helpers", function()
		expect.equal(Config.Jump.MaxRootHeight, 5)
		-- (d)
		expect.equal(InputLogic.releaseActs(0), false, "0 charge does nothing")
		expect.equal(InputLogic.releaseActs(1e-6), true, "any charge above 0 acts")
		expect.equal(InputLogic.releaseActs(1), true)
		-- (e) jumpBlocked
		expect.equal(InputLogic.jumpBlocked(true, 3), true, "holding the ball")
		expect.equal(InputLogic.jumpBlocked(false, 3), false, "standing root ~3")
		expect.equal(InputLogic.jumpBlocked(false, 4.999), false, "just under 5")
		expect.equal(InputLogic.jumpBlocked(false, 5), true, "5 up")
		expect.equal(InputLogic.jumpBlocked(false, nil), false, "no root: unknown")
		expect.equal(InputLogic.jumpPress(true, false, true), "ignore", "blocked press: nothing, no pending")
		expect.equal(InputLogic.jumpPress(false, false, true), "ignore")
		expect.equal(InputLogic.jumpPress(true, false, false), "charge")
		expect.equal(InputLogic.jumpPress(false, false, nil), "pending")
		-- (e) sprintNow (want, was, grounded, charging)
		expect.equal(InputLogic.sprintNow(true, false, true, false), true, "start on the floor")
		expect.equal(InputLogic.sprintNow(true, false, false, false), false, "no start in the air")
		expect.equal(InputLogic.sprintNow(true, false, true, true), false, "no start while charging")
		expect.equal(
			InputLogic.sprintNow(true, true, false, false),
			true,
			"a running sprint carries into the air"
		)
		expect.equal(InputLogic.sprintNow(true, true, true, true), true, "and through the charge")
		expect.equal(InputLogic.sprintNow(false, true, true, false), false, "Shift up ends it")
		-- (e) rechargeNow (vDown, was, grounded, charging)
		expect.equal(InputLogic.rechargeNow(true, false, true, false), true, "V on the floor")
		expect.equal(InputLogic.rechargeNow(true, false, false, false), false, "never in the air")
		expect.equal(
			InputLogic.rechargeNow(true, true, false, false),
			false,
			"a recharge ends leaving the floor"
		)
		expect.equal(InputLogic.rechargeNow(true, false, true, true), false, "no start while charging")
		expect.equal(InputLogic.rechargeNow(false, true, true, false), false, "V up ends it")
		-- (c) stanceNow
		expect.equal(InputLogic.stanceNow(true, true, false, false, true), false, "jump held: no stance")
		expect.equal(InputLogic.stanceNow(true, true, false, false, false), true)
		expect.equal(InputLogic.stanceNow(true, true, false, false, nil), true)
		expect.equal(
			InputLogic.inStance(InputLogic.new(), env({ bumpDown = true, jumpCharging = true })),
			false
		)
		expect.equal(InputLogic.inStance(InputLogic.new(), env({ bumpDown = true })), true)
	end)

	test("T-255 C1b: the RMB order (toss > tip > block > stance) is ours already", function()
		-- holding the ball on the floor -> the jump-serve toss (even with a spike charge flag set)
		local s = InputLogic.new()
		expect.equal(
			InputLogic.onInput(s, "BumpStance", true, env({ holdingServe = true, bumpDown = true }))[1],
			"TossJump"
		)
		-- a spike charge running (air) -> the tip (our feint), not a block
		s = InputLogic.new()
		InputLogic.onInput(s, "PrimaryHit", true, env({ airborne = true }))
		expect.equal(s.spikeCharging, true)
		expect.equal(
			InputLogic.onInput(s, "BumpStance", true, env({ airborne = true, bumpDown = true }))[1],
			"Feint"
		)
		expect.equal(s.blockHeld, false, "the tip is no block")
		-- airborne, no charge -> block
		s = InputLogic.new()
		InputLogic.onInput(s, "BumpStance", true, env({ airborne = true, bumpDown = true }))
		expect.equal(s.blockHeld, true, "air: block")
		expect.equal(
			InputLogic.inStance(s, env({ airborne = true, bumpDown = true })),
			false,
			"air: no stance"
		)
		-- else the receive stance
		s = InputLogic.new()
		InputLogic.onInput(s, "BumpStance", true, env({ bumpDown = true }))
		expect.equal(InputLogic.inStance(s, env({ bumpDown = true })), true, "floor: stance")
	end)

	for _, fps in RATES do
		test(
			`T-255 C1a @{fps} fps: F <-> R mid-charge restarts the set charge at 0 (−3 … +3 frames)`,
			function()
				Sim.setFps(fps)
				local D = Sim.frames60
				for _, o in OFFSETS do
					local second = D(T) + o + 3 -- the other key, 3..9 frames after the first (o shifts it)
					local r = Sim.run({
						frames = D(80),
						inputs = {
							press(D(T), "SetForward"),
							press(second, "SetBackward"),
							release(second + 2, "SetForward"), -- not the running key: nothing
							release(second + 5, "SetBackward"),
						},
					})
					local where = `{fps} fps {o}`
					expect.equal(count(r, "SetStart"), 2, "both presses start a charge " .. where)
					expect.equal(
						Sim.frames(r, "SetStart")[2],
						second,
						"restart on the other key's frame " .. where
					)
					expect.equal(
						Sim.frames(r, "SetRelease")[1],
						second + 5,
						"only the running key sets " .. where
					)
					expect.equal(count(r, "SetRelease"), 1, where)
					expect.equal(r.state.setBack, true, "a back set " .. where)
					expect.near(
						r.state.setChargeStart,
						second * Sim.DT,
						1e-9,
						"charge counted from the restart " .. where
					)
				end
				-- a receive press restarts too (each press is a new charge from 0)
				local r = Sim.run({
					frames = D(60),
					inputs = {
						press(0, "BumpStance"),
						press(D(10), "PrimaryHit"),
						release(D(20), "PrimaryHit"),
						press(D(30), "PrimaryHit"),
					},
				})
				expect.equal(Sim.frames(r, "ReceiveStart")[2], D(30))
				expect.near(r.state.receiveChargeStart, D(30) * Sim.DT, 1e-9, "receive restarts at the press")
				Sim.setFps(60)
			end
		)

		test(
			`T-255 C1c @{fps} fps: no stance from the Space press to the landing, back on it (−3 … +3)`,
			function()
				Sim.setFps(fps)
				local D = Sim.frames60
				for _, o in OFFSETS do
					-- RMB held from the start; LMB pressed o frames from the Space press (T) and held; Space released at T + 10
					local jumpRelease = D(T) + D(10)
					local r = Sim.run({
						frames = D(T) + D(10) + Sim.FLOOR_LAG + Sim.AIR_FRAMES + D(20),
						inputs = {
							press(0, "BumpStance"),
							press(D(T), "Jump"),
							press(D(T) + o, "PrimaryHit"),
							release(jumpRelease, "Jump"),
						},
					})
					local where = `{fps} fps {o}`
					local starts = Sim.frames(r, "ReceiveStart")
					local landing = jumpRelease + Sim.FLOOR_LAG + Sim.AIR_FRAMES
					if o < 0 then
						-- pressed in the stance before the Space press: a receive charge, dropped on the Space press frame
						expect.equal(starts[1], D(T) + o, "receive in the stance " .. where)
						expect.equal(
							Sim.frames(r, "ReceiveCancel")[1],
							D(T),
							"dropped on the Space press " .. where
						)
					else
						expect.equal(count(r, "ReceiveCancel"), 0, where)
					end
					-- nothing receives between the Space press and the landing; the held LMB spikes from the take-off
					for _, f in starts do
						expect.truthy(
							f < D(T) or f >= landing,
							`receive start at {f} inside the jump {where}`
						)
					end
					expect.equal(
						Sim.frames(r, "SpikeFromTakeoff")[1],
						jumpRelease,
						"the held LMB spikes " .. where
					)
					-- back on the landing (RMB + LMB still held): the stance's receive charge starts on the landing frame
					expect.equal(starts[#starts], landing, "the stance is back on the landing " .. where)
					for f = D(T), landing - 1 do
						expect.equal(r.receiveChargingAt[f], false, `no receive charge at {f} {where}`)
					end
				end
				Sim.setFps(60)
			end
		)

		test(
			`T-255 C1d @{fps} fps: a set / receive released at 0 charge does nothing (0 … +3 frames)`,
			function()
				Sim.setFps(fps)
				local D = Sim.frames60
				for o = 0, 3 do
					local r = Sim.run({
						frames = D(40),
						inputs = { press(D(T), "SetForward"), release(D(T) + o, "SetForward") },
					})
					local where = `{fps} fps +{o}`
					if o == 0 then
						expect.equal(count(r, "SetRelease"), 0, "same-instant release: no set " .. where)
						expect.equal(count(r, "SetZero"), 1, where)
						expect.equal(r.state.armedSet, nil, "nothing armed " .. where)
					else
						expect.equal(
							Sim.frames(r, "SetRelease")[1],
							D(T) + o,
							"a one-frame tap sets " .. where
						)
					end
					local rr = Sim.run({
						frames = D(40),
						inputs = {
							press(0, "BumpStance"),
							press(D(T), "PrimaryHit"),
							release(D(T) + o, "PrimaryHit"),
						},
					})
					if o == 0 then
						expect.equal(
							count(rr, "ReceiveRelease"),
							0,
							"same-instant release: no receive " .. where
						)
						expect.equal(count(rr, "ReceiveZero"), 1, where)
					else
						expect.equal(
							Sim.frames(rr, "ReceiveRelease")[1],
							D(T) + o,
							"a one-frame tap receives " .. where
						)
					end
				end
				Sim.setFps(60)
			end
		)

		test(
			`T-255 C1e @{fps} fps: no jump while holding the ball (Space −3 … +3 around the toss)`,
			function()
				Sim.setFps(fps)
				local D = Sim.frames60
				for _, o in OFFSETS do
					-- the serve ball is held until world frame T (the toss echo), Space pressed at T + o, released 10 later
					local r = Sim.run({
						frames = D(T) + D(20) + Sim.FLOOR_LAG + Sim.AIR_FRAMES,
						holdingServe = { from = 0, to = D(T) },
						inputs = { press(D(T) + o, "Jump"), release(D(T) + o + D(10), "Jump") },
					})
					local where = `{fps} fps {o}`
					if o < 0 then
						expect.equal(
							#r.jumps,
							0,
							"pressed holding the ball: no jump, not even after " .. where
						)
						expect.equal(count(r, "JumpIgnored"), 1, where)
					else
						expect.equal(#r.jumps, 1, "pressed after the ball left: jumps " .. where)
						expect.equal(Sim.frames(r, "JumpCharge")[1], D(T) + o, where)
					end
				end
				Sim.setFps(60)
			end
		)

		test(
			`T-255 C1e @{fps} fps: V during a jump charge doesn't start Recharge; the jump goes (−3 … +3)`,
			function()
				Sim.setFps(fps)
				local D = Sim.frames60
				for _, o in OFFSETS do
					local jumpRelease = D(T) + D(10)
					local landing = jumpRelease + Sim.FLOOR_LAG + Sim.AIR_FRAMES
					local r = Sim.run({
						frames = landing + D(10),
						inputs = {
							press(D(T), "Jump"),
							press(D(T) + 3 + o, "Recharge"), -- inside the charge at every offset
							release(jumpRelease, "Jump"),
						},
					})
					local where = `{fps} fps {o}`
					expect.equal(#r.jumps, 1, "the charge carries on and jumps " .. where)
					expect.equal(r.jumps[1], jumpRelease, where)
					-- V still held: the recharge starts on the landing frame (the floor), never before
					expect.equal(
						Sim.frames(r, "SendRecharging")[1],
						landing,
						"recharge from the landing " .. where
					)
				end
				-- V held first: the Space press waits (pending, T-072 e) and charges when V goes up
				local r = Sim.run({
					frames = D(80),
					inputs = { press(0, "Recharge"), press(D(10), "Jump"), release(D(20), "Recharge") },
				})
				expect.equal(Sim.frames(r, "JumpCharge")[1], D(20), "no jump while holding V")
				Sim.setFps(60)
			end
		)

		test(
			`T-255 C1f @{fps} fps: a set charge carries through the jump (Space −3 … +3 from the set press)`,
			function()
				Sim.setFps(fps)
				local D = Sim.frames60
				for _, o in OFFSETS do
					local setPress = D(T)
					local jumpPress = setPress + 3 + o -- Space pressed 0..6 frames into the set charge
					local jumpRelease = jumpPress + D(10)
					local setRelease = jumpRelease + Sim.FLOOR_LAG + D(10) -- in the air
					local r = Sim.run({
						frames = setRelease + Sim.AIR_FRAMES,
						inputs = {
							press(setPress, "SetForward"),
							press(jumpPress, "Jump"),
							release(jumpRelease, "Jump"),
							release(setRelease, "SetForward"),
						},
					})
					local where = `{fps} fps {o}`
					expect.equal(#r.jumps, 1, where)
					expect.equal(r.airborneAt[setRelease], true, "released in the air " .. where)
					expect.equal(count(r, "SetStart"), 1, where)
					expect.equal(count(r, "SetCancel"), 0, "nothing cancels it " .. where)
					expect.equal(Sim.frames(r, "SetRelease")[1], setRelease, "the jump set " .. where)
					expect.near(
						r.state.setChargeStart,
						setPress * Sim.DT,
						1e-9,
						"charged from the ground press " .. where
					)
				end
				Sim.setFps(60)
			end
		)
	end
end
