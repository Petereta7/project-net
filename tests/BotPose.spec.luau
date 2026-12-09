--!strict
-- T-239: the pose a server bot sends (BotPose.of, BotService's poseOf). A receiving bot is never drawn "None" from its
-- receive task's stance window to BotPose.receiveHold() after its own Receive touch, whatever its movement state
-- (`b.stance`: the R-063 late stance entry, cleared by a replan / commit / reflex), so the client's
-- ArmReach.modeForHold gives the receive layer up to the *drawn* contact (a remote touch is drawn up to
-- Ball.RemoteDrawDelayMax behind real time). Studio (A 290c564) saw 4 of 12 bot receives at NetPose "None".
-- Mutation checks (each run in this spec against a copy of the old rule): the old `b.stance`-only rule fails the
-- receive-window table and the after-touch rows; the hold without the task rule fails "arriving at speed".

local BotBrain = require("../src/shared/BotBrain")
local BotPose = require("../src/shared/BotPose")
local Config = require("../src/shared/Config")
local Tune = require("../src/shared/Tune")
local fs = require("@lune/fs")
local expect = require("./expect")

local TC = 10 -- the planned contact (game time)

-- A receive task as BotBrain's receive plan makes it (goalAt tc - 0.1, press tc - 0.05, stance from tc - STANCE_LEAD).
local function receiveTask(tc: number): any
	return {
		kind = "receive",
		goal = Vector3.new(0, BotBrain.STANDING_Y, 0),
		goalAt = tc - 0.1,
		pressKind = "Receive",
		pressAt = tc - 0.05,
		stanceFrom = tc - BotBrain.STANCE_LEAD,
	}
end

local function body(fields: { [string]: any }): any
	local b: { [string]: any } = { stance = false }
	for k, v in fields do
		b[k] = v
	end
	return b
end

-- The pre-T-239 rule (BotService's old poseOf), the mutant every row below must catch.
local function oldPose(b: any, g: number): string
	if b.dive then
		return "Dive"
	end
	if b.air then
		return if b.air.block then "Block" elseif b.air.spike then "SpikeCharge" else "None"
	end
	if b.chargeFrom then
		return "JumpCharge"
	end
	if b.stance then
		return "Stance"
	end
	if b.task and b.task.pressKind == "Set" then
		return "SetReady"
	end
	return "None"
end

-- The receive-task states T-239 names, each at a time inside the stance window, with `b.stance` as BotDriver leaves it.
local function states(): { { name: string, b: any, g: number } }
	local task = receiveTask(TC)
	-- a retime: the plan moved the contact 0.3 s later; the new task's stance window starts later
	local retimed = receiveTask(TC + 0.3)
	return {
		{ name = "standing (in the stance)", b = body({ stance = true, task = task }), g = TC - 0.2 },
		{
			name = "arriving at speed (late stance entry: stance false until the trip fits)",
			b = body({ stance = false, task = task, vel = Vector3.new(22, 0, 0) }),
			g = TC - 0.3,
		},
		{
			name = "after a dive recovery (dive over, stance cleared, the receive task live)",
			b = body({ stance = false, task = task, dive = nil }),
			g = TC - 0.15,
		},
		{
			name = "after a retime (new task, stance cleared by the replan)",
			b = body({ stance = false, task = retimed }),
			g = TC + 0.3 - 0.2,
		},
		{
			name = "reflex press (stanceFrom = its decision time)",
			b = body({
				stance = false,
				task = {
					kind = "receive",
					goal = Vector3.zero,
					goalAt = TC,
					pressKind = "Receive",
					stanceFrom = TC - 0.05,
					reflex = true,
				},
			}),
			g = TC - 0.02,
		},
	}
end

return function(test)
	test("T-239: every receive-task state inside its stance window draws Stance (old rule: None)", function()
		local caught = 0
		for _, s in states() do
			local pose, charge = BotPose.of(s.b, s.g)
			expect.equal(pose, "Stance", s.name)
			expect.equal(charge, 0, s.name)
			if oldPose(s.b, s.g) == "None" then
				caught += 1
			end
		end
		-- mutant (old b.stance-only rule): every state but the standing one is None
		expect.equal(caught, 4, "old-rule mutant caught on the non-standing states")
	end)

	test("T-239: after its own Receive touch the pose holds Stance for receiveHold, then lets go", function()
		local hold = BotPose.receiveHold()
		-- the server replanned the frame after the touch: a base task, no stance
		local after = body({
			stance = false,
			task = { kind = "base", goal = Vector3.zero, goalAt = TC },
			receiveAt = TC,
		})
		for _, off in { 0, 0.05, 0.10, 0.15, 0.20, 0.25, hold - 1e-6 } do
			expect.equal((BotPose.of(after, TC + off)), "Stance", `+{off}`)
		end
		expect.equal((BotPose.of(after, TC + hold + 1 / 144)), "None", "let go after the hold")
		expect.equal(
			(BotPose.of(after, TC - 1 / 60)),
			"None",
			"no hold before its own touch (a stale receiveAt)"
		)
		-- mutant: the old rule draws None one frame after the touch
		expect.equal(oldPose(after, TC + 1 / 60), "None", "old-rule mutant caught")
		-- mutant: the task rule without the hold
		local noHold = table.clone(after)
		noHold.receiveAt = nil
		expect.equal((BotPose.of(noHold, TC + 0.05)), "None", "hold-off mutant caught")
	end)

	test("T-239: the hold covers the longest drawn delay of a remote touch + one 30 fps frame", function()
		expect.near(BotPose.receiveHold(), Config.Ball.RemoteDrawDelayMax + 1 / 30, 1e-9)
		expect.equal(
			Config.Ball.RemoteDrawDelayMax >= 0.25 - 1e-9,
			true,
			"RemoteDrawDelayMax read from Config"
		)
		-- BallRenderer caps the drawn delay with the same key (so the hold follows a retune)
		local renderer = fs.readFile("src/client/Controllers/BallRenderer.luau")
		expect.equal(
			string.find(renderer, "BallTimebase.cap(lateness, B.RemoteDrawDelayMax)", 1, true) ~= nil,
			true,
			"BallRenderer's drawn delay cap is Ball.RemoteDrawDelayMax"
		)
	end)

	test(
		"T-239: frames -3 .. +3 around the stance window's start and the hold's end at 30 / 60 / 144",
		function()
			local hold = BotPose.receiveHold()
			for _, fps in { 30, 60, 144 } do
				local dt = 1 / fps
				local task = receiveTask(TC)
				local stanceFrom = task.stanceFrom
				-- a bot sprinting in (stance false) up to the contact, then the replan's base task with the hold
				local function at(g: number): string
					if g < TC then
						return (BotPose.of(body({ stance = false, task = task }), g))
					end
					return (
						BotPose.of(
							body({
								stance = false,
								task = { kind = "base", goal = Vector3.zero, goalAt = TC },
								receiveAt = TC,
							}),
							g
						)
					)
				end
				for f = -3, 3 do
					local g = stanceFrom + f * dt
					expect.equal(
						at(g),
						if f >= 0 then "Stance" else "None",
						`{fps} fps stance start frame {f}`
					)
				end
				for f = -3, 3 do
					local g = TC + f * dt
					expect.equal(at(g), "Stance", `{fps} fps contact frame {f}`)
				end
				for f = -3, 3 do
					local g = TC + hold + (f + 0.5) * dt
					expect.equal(at(g), if f >= 0 then "None" else "Stance", `{fps} fps hold end frame {f}`)
				end
				-- never None from the stance start to the hold's end, every frame
				local g = stanceFrom
				while g <= TC + hold - 1e-9 do
					expect.equal(at(g), "Stance", string.format("%d fps g %.4f", fps, g))
					g += dt
				end
			end
		end
	)

	test(
		"T-239: a dive, the air, a jump charge and the stance keep their poses; SetReady unchanged",
		function()
			local task = receiveTask(TC)
			local g = TC - 0.1
			expect.equal((BotPose.of(body({ task = task, dive = {} }), g)), "Dive")
			expect.equal((BotPose.of(body({ task = task, air = { block = true } }), g)), "Block")
			expect.equal((BotPose.of(body({ task = task, air = {} }), g)), "None", "a plain jump in the air")
			local p, c = BotPose.of(
				body({ task = task, air = { spike = true }, spikeFrom = g - Tune.get("Spike.ChargeTime") / 2 }),
				g
			)
			expect.equal(p, "SpikeCharge")
			expect.near(c, 0.5, 1e-9)
			p, c = BotPose.of(body({ task = task, chargeFrom = g - Tune.get("Jump.ChargeTime") }), g)
			expect.equal(p, "JumpCharge")
			expect.near(c, 1, 1e-9)
			-- after the touch: a dive / jump inside the hold wins
			expect.equal((BotPose.of(body({ receiveAt = TC, dive = {} }), TC + 0.1)), "Dive")
			expect.equal(
				(BotPose.of(body({ receiveAt = TC, chargeFrom = TC + 0.05 }), TC + 0.1)),
				"JumpCharge"
			)
			-- a set task: SetReady (before its window or with no receive), as before
			local set = { kind = "set", goal = Vector3.zero, goalAt = TC, pressKind = "Set" }
			expect.equal((BotPose.of(body({ task = set }), TC - 0.5)), "SetReady")
			expect.equal((BotPose.of(body({ task = nil }), TC)), "None", "no task, no hold")
			-- a receive task before its stance window: None (the bot is still far from the ball)
			expect.equal((BotPose.of(body({ task = task }), task.stanceFrom - 0.01)), "None")
		end
	)

	test("T-239: BotService's poseOf is BotPose.of and its Receive touch stamps receiveAt", function()
		local src = fs.readFile("src/server/Services/BotService.luau")
		expect.equal(
			string.find(src, "return BotPose.of(b :: any, now())", 1, true) ~= nil,
			true,
			"poseOf calls BotPose.of"
		)
		expect.equal(
			string.find(src, 'if kind == "Receive" then\n\t\t\t\t\tb.receiveAt = te', 1, true) ~= nil
				or string.find(src, 'if kind == "Receive" then\r\n\t\t\t\t\tb.receiveAt = te', 1, true)
					~= nil,
			true,
			"detectAll stamps receiveAt at the Receive touch's contact time"
		)
		local _, resets = string.gsub(src, "b%.receiveAt = nil", "")
		expect.equal(resets >= 2, true, "receiveAt cleared on the spot reset and the rally start")
	end)
	-- T-268 B4: a spiking bot (take-off at TC - 0.5) whose own Spike touch lands at TC. Its charge started a quarter
	-- ChargeTime before the touch, so it reads 0.25 there and is still unclamped for a while after.
	local function spiker(spikeAt: number?, t0: number?): any
		local takeoff = t0 or (TC - 0.5)
		local from = TC - Tune.get("Spike.ChargeTime") / 4
		return body({ air = { spike = true, t0 = takeoff }, spikeFrom = from, spikeAt = spikeAt })
	end

	test(
		"T-268 B4: after its own Spike touch the pose holds SpikeCharge for receiveHold, then None (was: SpikeCharge to the landing)",
		function()
			local hold = BotPose.receiveHold()
			local chargeAtTouch = 0.25
			for _, fps in { 30, 60, 144 } do
				local dt = 1 / fps
				for f = -3, 3 do
					local g = TC + f * dt
					local p, c = BotPose.of(spiker(if g >= TC then TC else nil), g)
					expect.equal(p, "SpikeCharge", `{fps} fps contact frame {f}`)
					if f >= 0 then
						expect.near(c, chargeAtTouch, 1e-9, `{fps} fps charge held at the touch's, frame {f}`)
					end
				end
				for f = -3, 3 do
					local g = TC + hold + (f + 0.5) * dt
					expect.equal(
						(BotPose.of(spiker(TC), g)),
						if f >= 0 then "None" else "SpikeCharge",
						`{fps} fps hold end frame {f}`
					)
				end
				-- None every frame from the hold's end to a landing 0.4 s after the touch (the old rule: SpikeCharge)
				local g = TC + hold + dt
				local oldCaught = 0
				while g < TC + 0.4 do
					expect.equal((BotPose.of(spiker(TC), g)), "None", string.format("%d fps g %.4f", fps, g))
					if oldPose(spiker(TC), g) == "SpikeCharge" then
						oldCaught += 1
					end
					g += dt
				end
				expect.equal(oldCaught > 0, true, `{fps} fps old-rule mutant caught`)
			end
		end
	)

	test(
		"T-268 B4: a Spike stamp from an earlier jump, or one not reached yet, leaves the charge running",
		function()
			-- the bot spiked at TC - 2 on its last jump, then took off again at TC - 0.5: this jump is still charging
			local p, c = BotPose.of(spiker(TC - 2), TC)
			expect.equal(p, "SpikeCharge", "stale stamp ignored (mutant: no t0 guard -> None)")
			expect.near(c, 0.25, 1e-9)
			-- a stamp later than g (never in BotService; guards the >=) keeps the live charge, not the stamp's
			local p1, c1 = BotPose.of(spiker(TC + 0.05), TC)
			expect.equal(p1, "SpikeCharge")
			expect.near(c1, 0.25, 1e-9, "live charge at g")
			-- no stamp: the charge keeps growing in the air, as before
			local _, c2 = BotPose.of(spiker(nil), TC + Tune.get("Spike.ChargeTime") / 4)
			expect.near(c2, 0.5, 1e-9)
			-- a block jump / dive / plain jump are not touched by a spike stamp
			expect.equal(
				(BotPose.of(body({ air = { block = true, t0 = TC - 0.5 }, spikeAt = TC }), TC + 1)),
				"Block"
			)
			expect.equal((BotPose.of(body({ dive = {}, spikeAt = TC }), TC + 0.1)), "Dive")
			-- on the ground after the landing (air nil): the stamp does nothing
			expect.equal((BotPose.of(body({ spikeAt = TC }), TC + 0.05)), "None")
		end
	)

	test(
		"T-268 B4: detectAll stamps spikeAt at the Spike touch's contact time; cleared with receiveAt",
		function()
			local src = fs.readFile("src/server/Services/BotService.luau")
			local lf = 'elseif kind == "Spike" then\n\t\t\t\t\tb.spikeAt = te'
			local crlf = 'elseif kind == "Spike" then\r\n\t\t\t\t\tb.spikeAt = te'
			expect.equal(
				string.find(src, lf, 1, true) ~= nil or string.find(src, crlf, 1, true) ~= nil,
				true,
				"detectAll stamps spikeAt"
			)
			local _, resets = string.gsub(src, "b%.spikeAt = nil", "")
			expect.equal(resets >= 2, true, "spikeAt cleared on the spot reset and the rally start")
		end
	)
end
