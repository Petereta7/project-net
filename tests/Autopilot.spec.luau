--!strict
-- T-117 part 2 (item 4) slice 1: the autopilot's key schedule (src/shared/Autopilot). A bot task for the human's
-- character becomes injected key presses at human timing, and those presses, played through the real input decisions
-- (tests/InputSim = InputController -> ActionController / CharacterController's InputLogic path, source "inject"),
-- give the touch the task planned: the right kind, released on the first frame at / after the plan's instant, held for
-- the plan's charge (± one frame), never a press before its instant. Rows at 30 / 60 / 144 fps.

local Autopilot = require("../src/shared/Autopilot")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Sim = require("./InputSim")
local expect = require("./expect")

local RATES = { 30, 60, 144 }
local T0 = 1.0 -- the plans start a second in, so every charge's down is at a positive time
local SPAN = 3.4 -- s simulated

local function tm(): Autopilot.Timing
	return Autopilot.timing()
end

local function task(fields: { [string]: any }): BotBrain.Task
	local t: { [string]: any } = {
		kind = "base",
		goal = Vector3.new(-20, 0, 0),
		goalAt = T0,
		facing = Vector3.new(1, 0, 0),
	}
	for k, v in fields do
		t[k] = v
	end
	return t :: any
end

-- the first frame at / after game time t (frame f is at f × DT; no freeze, so world frames = real frames)
local function frameOf(t: number): number
	return math.ceil(t / Sim.DT - 1e-6)
end

type Due = (
	presses: { Autopilot.Press },
	c: Autopilot.Cursor,
	now: number,
	grounded: boolean,
	airSince: boolean
) -> { Autopilot.Press }

-- The client loop: each frame the due presses become InputInject events. `airAt` (per frame) = the body's airborne
-- state from a first run (a block's untilLanded release needs the landing frame).
local function inputs(
	presses: { Autopilot.Press },
	frames: number,
	airAt: { [number]: boolean }?,
	due: Due?
): { Sim.Input }
	local fire: Due = due or Autopilot.due
	local c = Autopilot.cursor()
	local out: { Sim.Input } = {}
	local airSince = false
	for f = 0, frames - 1 do
		local air = airAt ~= nil and airAt[f] == true
		airSince = airSince or air
		for _, p in fire(presses, c, f * Sim.DT, not air, airSince) do
			table.insert(out, { frame = f, action = p.action, down = p.isDown, source = "inject" })
		end
	end
	return out
end

local function run(
	presses: { Autopilot.Press },
	extra: { [string]: any }?,
	due: Due?
): (Sim.Result, { Sim.Input })
	local frames = math.ceil(SPAN * Sim.FPS)
	local scn: { [string]: any } = { frames = frames, inputs = inputs(presses, frames, nil, due) }
	for k, v in extra or {} do
		scn[k] = v
	end
	local first = Sim.run(scn :: any)
	-- second pass with the body's real airborne frames (only changes a schedule with an untilLanded release)
	scn.inputs = inputs(presses, frames, first.airborneAt, due)
	return Sim.run(scn :: any), scn.inputs
end

local function count(r: Sim.Result, e: string): number
	return #Sim.frames(r, e)
end

-- frames between the down and the up of `action` in the injected inputs (first pair)
local function heldFrames(ins: { Sim.Input }, action: string): number?
	local d: number? = nil
	for _, i in ins do
		if i.action == action then
			if i.down then
				d = i.frame
			elseif d then
				return i.frame - d
			end
		end
	end
	return nil
end

local function firstFrame(ins: { Sim.Input }, action: string, down: boolean): number?
	for _, i in ins do
		if i.action == action and i.down == down then
			return i.frame
		end
	end
	return nil
end

return function(test)
	test(
		"T-117 autopilot: every task kind's schedule is human (no double press, no hold under a tap, all released)",
		function()
			local t = tm()
			local kinds = {
				task({ kind = "receive", pressAt = T0 + 0.5, stanceFrom = T0 }),
				task({ kind = "set", pressAt = T0 + 0.5, aim = Vector3.new(0.8, 0.6, 0) }),
				task({ kind = "set", pressAt = T0 + 0.5, aim = Vector3.new(-0.8, 0.6, 0) }),
				task({ kind = "attack", jumpAt = T0 + 0.6, pressAt = T0 + 1.0 }),
				task({ kind = "attack", jumpAt = T0 + 0.6, pressAt = T0 + 1.0, running = true, runFrom = T0 }),
				task({ kind = "block", jumpAt = T0 + 0.6 }),
				task({ kind = "dive", diveAt = T0 + 0.3, diveDir = Vector3.new(0, 0, 1) }),
				task({ kind = "serve", style = "floater", tossAt = T0 + 0.2, pressAt = T0 + 0.8 }),
				task({
					kind = "serve",
					style = "jump",
					tossAt = T0 + 0.2,
					jumpAt = T0 + 0.9,
					pressAt = T0 + 1.2,
				}),
			}
			for _, k in kinds do
				for _, charge in { 0, 0.5, 1 } do
					k.charge, k.jumpCharge = charge, charge
					local ps = Autopilot.presses(k, t)
					expect.truthy(#ps > 0, `{k.kind}: no presses`)
					local bad = Autopilot.problems(ps)
					expect.equal(#bad, 0, `{k.kind} charge {charge}: {table.concat(bad, "; ")}`)
				end
			end
			expect.equal(#Autopilot.presses(task({ kind = "base" }), t), 0)
			expect.equal(#Autopilot.presses(task({ kind = "free" }), t), 0)
		end
	)

	test(
		"T-117 autopilot: problems() catches a double press, a sub-tap hold, a release with no press, a key left down",
		function()
			local bad = Autopilot.problems({
				{ at = 1, action = "Jump", isDown = true },
				{ at = 1.1, action = "Jump", isDown = true },
				{ at = 1.2, action = "Jump", isDown = false },
				{ at = 1.3, action = "Dive", isDown = true },
				{ at = 1.3, action = "Dive", isDown = false },
				{ at = 1.4, action = "SetForward", isDown = false },
				{ at = 1.5, action = "PrimaryHit", isDown = true },
			})
			expect.equal(#bad, 4, table.concat(bad, "; "))
		end
	)

	test(
		"T-117 autopilot due(): a press fires on the first frame at / after its instant, never before (−3 … +3 frames)",
		function()
			for _, fps in RATES do
				local dt = 1 / fps
				for k = -3, 3 do
					local ps = { { at = T0, action = "Jump", isDown = true } :: Autopilot.Press }
					local c = Autopilot.cursor()
					local fired = Autopilot.due(ps, c, T0 + k * dt, true, false)
					expect.equal(#fired, if k >= 0 then 1 else 0, `{fps} fps, {k} frames`)
				end
				-- a press already past when the task arrives fires on the arrival frame (late, never dropped)
				local late = Autopilot.due(
					{ { at = T0, action = "Dive", isDown = true } },
					Autopilot.cursor(),
					T0 + 0.4,
					true,
					false
				)
				expect.equal(#late, 1)
			end
			-- an untilLanded release waits for a grounded frame after being airborne, and holds back what follows it
			local ps: { Autopilot.Press } = {
				{ at = T0, action = "BumpStance", isDown = false, untilLanded = true },
				{ at = T0, action = "Dive", isDown = true },
			}
			local c = Autopilot.cursor()
			expect.equal(#Autopilot.due(ps, c, T0 + 0.1, true, false), 0, "grounded, never airborne yet")
			expect.equal(#Autopilot.due(ps, c, T0 + 0.2, false, true), 0, "in the air")
			expect.equal(#Autopilot.due(ps, c, T0 + 0.3, true, true), 2, "landed")
		end
	)

	for _, fps in RATES do
		test(
			`T-117 autopilot @{fps} fps: receive / set / spike / block / dive / serves through the real input path`,
			function()
				Sim.setFps(fps)
				local t = tm()
				for _, charge in { 0, 0.5, 1 } do
					local tag = `{fps} fps charge {charge}`
					-- receive: one charge in the stance, released on the plan's frame, held for the charge (± one frame)
					local rk =
						task({ kind = "receive", pressAt = T0 + 0.6, charge = charge, stanceFrom = T0 })
					local r, ins = run(Autopilot.presses(rk, t))
					expect.equal(count(r, "ReceiveStart"), 1, `receive start {tag}`)
					-- T-255 part C (1d): a tap shorter than a frame (TAP at 30 fps) releases one frame later, never on its
					-- own press frame (a release at charge 0 does nothing; Autopilot.due holds it back)
					local late = if Autopilot.holdFor(charge, t.receive) < Sim.DT - 1e-9 then 1 else 0
					expect.equal(
						Sim.frames(r, "ReceiveRelease")[1],
						frameOf(T0 + 0.6) + late,
						`receive release frame {tag}`
					)
					local held = (heldFrames(ins, "PrimaryHit") :: number) * Sim.DT
					expect.truthy(
						math.abs(held - Autopilot.holdFor(charge, t.receive)) <= Sim.DT + 1e-6,
						`receive hold {held} {tag}`
					)
					-- set (forward and back): one charge, released on the plan's frame
					for _, back in { false, true } do
						local sk = task({
							kind = "set",
							pressAt = T0 + 0.6,
							charge = charge,
							aim = Vector3.new(if back then -0.8 else 0.8, 0.6, 0),
						})
						local sr, sins = run(Autopilot.presses(sk, t))
						expect.equal(count(sr, "SetStart"), 1, `set start {tag} back {back}`)
						local setLate = if Autopilot.holdFor(charge, t.set) < Sim.DT - 1e-9 then 1 else 0 -- T-255 C1d
						expect.equal(
							Sim.frames(sr, "SetRelease")[1],
							frameOf(T0 + 0.6) + setLate,
							`set release {tag}`
						)
						expect.truthy(
							firstFrame(sins, if back then "SetBackward" else "SetForward", true) ~= nil,
							"set key"
						)
					end
					-- attack: the jump leaves on the plan's frame, the spike charges from the take-off and releases at pressAt
					for _, running in { false, true } do
						local ak = task({
							kind = "attack",
							jumpAt = T0 + 0.6,
							jumpCharge = charge,
							pressAt = T0 + 1.0,
							charge = charge,
							running = running,
							runFrom = if running then T0 else nil,
						})
						local ar = run(Autopilot.presses(ak, t))
						expect.equal(ar.jumps[1], frameOf(T0 + 0.6), `take-off frame {tag} running {running}`)
						expect.equal(
							count(ar, "SpikeStart")
								+ count(ar, "SpikeStartTakeoffPress")
								+ count(ar, "SpikeFromTakeoff"),
							1,
							`spike start {tag}`
						)
						-- T-255 C1d: the autopilot never releases a touch key on its own press frame (a sub-frame tap waits one)
						local spikeLate = if Autopilot.holdFor(charge, t.spike) < Sim.DT - 1e-9 then 1 else 0
						expect.equal(
							Sim.frames(ar, "SpikeRelease")[1],
							frameOf(T0 + 1.0) + spikeLate,
							`spike release {tag}`
						)
						expect.equal(count(ar, "SpikeCancel"), 0, `no floor cancel {tag}`)
						expect.equal(count(ar, "ReceiveStart"), 0, `not a receive {tag}`)
					end
					-- block: block held every airborne frame, dropped on the landing frame
					local bk = task({ kind = "block", jumpAt = T0 + 0.6, jumpCharge = charge })
					local br = run(Autopilot.presses(bk, t))
					expect.equal(br.jumps[1], frameOf(T0 + 0.6), `block take-off {tag}`)
					local airFrames, heldInAir, lastAir = 0, 0, -1
					for f = 0, math.ceil(SPAN * fps) - 1 do
						if br.airborneAt[f] then
							airFrames += 1
							lastAir = f
							if br.blockHeldAt[f] then
								heldInAir += 1
							end
						end
					end
					expect.truthy(airFrames > 0, "the block jump flew")
					expect.equal(heldInAir, airFrames, `block held all flight {tag}`)
					expect.equal(br.blockHeldAt[lastAir + 1], false, `block released on landing {tag}`)
					expect.equal(
						count(br, "SpikeRelease") + count(br, "ReceiveStart"),
						0,
						`block is no touch press {tag}`
					)
				end
				-- dive: starts on the plan's frame
				local dr = run(
					Autopilot.presses(
						task({ kind = "dive", diveAt = T0 + 0.5, diveDir = Vector3.new(0, 0, 1) }),
						t
					)
				)
				expect.equal(dr.dives[1], frameOf(T0 + 0.5), `dive frame {fps}`)
				-- floater serve: the toss while holding the ball, the hit on the live toss
				local tossF = frameOf(T0 + 0.2)
				local fr = run(
					Autopilot.presses(
						task({ kind = "serve", style = "floater", tossAt = T0 + 0.2, pressAt = T0 + 0.8 }),
						t
					),
					{
						holdingServe = { from = 0, to = tossF + 1 },
						ownToss = { from = tossF + 1, to = tossF + fps },
					}
				)
				expect.equal(Sim.frames(fr, "TossFloater")[1], tossF, `floater toss {fps}`)
				expect.equal(Sim.frames(fr, "TryServe")[1], frameOf(T0 + 0.8), `floater hit {fps}`)
				-- jump serve: the jump toss, then the jump and the air hit
				local jr = run(
					Autopilot.presses(
						task({
							kind = "serve",
							style = "jump",
							tossAt = T0 + 0.2,
							jumpAt = T0 + 0.9,
							jumpCharge = 1,
							pressAt = T0 + 1.2,
							charge = 1,
						}),
						t
					),
					-- a JumpToss is not "our toss" for the floater LMB path (ActionController T-049): it is hit with the spike
					{ holdingServe = { from = 0, to = tossF + 1 } }
				)
				expect.equal(Sim.frames(jr, "TossJump")[1], tossF, `jump toss {fps}`)
				expect.equal(jr.jumps[1], frameOf(T0 + 0.9), `jump serve take-off {fps}`)
				expect.equal(Sim.frames(jr, "SpikeRelease")[1], frameOf(T0 + 1.2), `jump serve hit {fps}`)
			end
		)
	end
	Sim.setFps(60)

	test(
		"T-117 autopilot mutation: a due() that fires one frame early is caught (presses before the plan's instant)",
		function()
			Sim.setFps(60)
			local early: Due = function(presses, c, now, grounded, airSince)
				return Autopilot.due(presses, c, now + Sim.DT, grounded, airSince)
			end
			local rk = task({ kind = "receive", pressAt = T0 + 0.6, charge = 0.5, stanceFrom = T0 })
			local r = run(Autopilot.presses(rk, tm()), nil, early)
			expect.truthy(
				Sim.frames(r, "ReceiveRelease")[1] ~= frameOf(T0 + 0.6),
				"the early mutation must move the release"
			)
		end
	)

	-- Autopilot spike-charge gap (T-117 part 2 follow-up): a bot attack / jump-serve task has no `charge` (BotBrain's
	-- attackTask; the bot's spike charge runs from its take-off, BotDriver spikeFrom), so the human's spike must charge
	-- from the take-off too: spikeCharge(pressAt - jumpAt), within one frame. Returns the problem, or nil.
	local function chargeFromTakeoffProblem(r: Sim.Result, k: BotBrain.Task): string?
		local rel = Sim.frames(r, "SpikeRelease")[1]
		if rel == nil then
			return "no spike release"
		end
		local charging = 0
		for f = 0, rel - 1 do
			if r.spikeChargingAt[f] then
				charging += 1
			end
		end
		local got = TouchMath.spikeCharge(charging * Sim.DT)
		local want = TouchMath.spikeCharge((k.pressAt :: number) - (k.jumpAt :: number))
		local slack = Sim.DT / Config.Spike.ChargeTime + 1e-6
		if math.abs(got - want) > slack then
			return `charge {got} vs the bot's {want}`
		end
		return nil
	end

	for _, fps in RATES do
		test(
			`autopilot spike-charge gap @{fps} fps: a bot attack task (no charge) spikes with the bot's charge`,
			function()
				Sim.setFps(fps)
				for _, gap in { 0.15, 0.3, 0.4, 0.55 } do
					for _, running in { false, true } do
						local tag = `{fps} fps gap {gap} running {running}`
						local ak = task({
							kind = "attack",
							jumpAt = T0 + 0.6,
							jumpCharge = 1,
							pressAt = T0 + 0.6 + gap,
							running = running,
							runFrom = if running then T0 else nil,
						})
						local ps = Autopilot.presses(ak, tm())
						expect.equal(#Autopilot.problems(ps), 0, `human schedule {tag}`)
						local ar = run(ps)
						expect.equal(ar.jumps[1], frameOf(T0 + 0.6), `take-off {tag}`)
						expect.equal(
							Sim.frames(ar, "SpikeRelease")[1],
							frameOf(T0 + 0.6 + gap),
							`release {tag}`
						)
						expect.equal(count(ar, "SpikeCancel"), 0, `no floor cancel {tag}`)
						local bad = chargeFromTakeoffProblem(ar, ak)
						expect.equal(bad, nil, `{tag}: {bad}`)
					end
				end
				-- the jump serve's air hit (no charge either): charged from its take-off
				local tossF = frameOf(T0 + 0.2)
				local jk = task({
					kind = "serve",
					style = "jump",
					tossAt = T0 + 0.2,
					jumpAt = T0 + 0.9,
					jumpCharge = 1,
					pressAt = T0 + 1.3,
				})
				local jr = run(Autopilot.presses(jk, tm()), { holdingServe = { from = 0, to = tossF + 1 } })
				local bad = chargeFromTakeoffProblem(jr, jk)
				expect.equal(bad, nil, `jump serve {fps} fps: {bad}`)
				-- an explicit charge is still honoured (0.5 of a 0.4 s gap's 1.0)
				local half = task({
					kind = "attack",
					jumpAt = T0 + 0.6,
					jumpCharge = 1,
					pressAt = T0 + 1.0,
					charge = 0.5,
				})
				local hr = run(Autopilot.presses(half, tm()))
				local charging = 0
				for f = 0, (Sim.frames(hr, "SpikeRelease")[1] :: number) - 1 do
					if hr.spikeChargingAt[f] then
						charging += 1
					end
				end
				expect.truthy(
					math.abs(charging * Sim.DT - 0.5 * Config.Spike.ChargeTime) <= Sim.DT + 1e-6,
					`explicit charge 0.5 held {charging * Sim.DT} s at {fps} fps`
				)
			end
		)
	end
	Sim.setFps(60)

	test(
		"autopilot spike-charge gap mutation: the old rule (a missing charge read as 0 = a one-tap press) is caught",
		function()
			Sim.setFps(60)
			local ak = task({ kind = "attack", jumpAt = T0 + 0.6, jumpCharge = 1, pressAt = T0 + 1.0 })
			local old = table.clone(ak :: any) :: BotBrain.Task
			old.charge = 0 -- what holdFor(nil) did: a tap before pressAt
			local r = run(Autopilot.presses(old, tm()))
			expect.truthy(
				chargeFromTakeoffProblem(r, ak) ~= nil,
				"the one-tap spike must fail the charge check"
			)
			expect.equal(
				chargeFromTakeoffProblem(run(Autopilot.presses(ak, tm())), ak),
				nil,
				"the fix passes"
			)
		end
	)

	test(
		"T-117 autopilot: holdFor / setBack / move (dive direction, the bot's sprint rule, stop at the goal)",
		function()
			expect.near(Autopilot.holdFor(0, 0.4), Autopilot.TAP)
			expect.near(Autopilot.holdFor(1, 0.4), 0.4)
			expect.near(Autopilot.holdFor(2, 0.4), 0.4, 1e-9, "charge clamps to 1")
			expect.equal(Autopilot.setBack(task({ kind = "set", aim = Vector3.new(-0.8, 0.6, 0) })), true)
			expect.equal(Autopilot.setBack(task({ kind = "set", aim = Vector3.new(0.8, 0.6, 0.1) })), false)
			expect.equal(Autopilot.setBack(task({ kind = "set" })), false)
			local d, sprint = Autopilot.move(
				task({ kind = "dive", diveAt = T0, diveDir = Vector3.new(0, 0, 2) }),
				Vector3.new(-20, 3, 0),
				T0,
				1 / 60,
				100
			)
			expect.vecNear(d, Vector3.new(0, 0, 1))
			expect.equal(sprint, false)
			local walk = Config.Movement.WalkSpeed
			-- 40 studs in 1 s: faster than walking -> sprint (with stamina)
			local m1, s1 = Autopilot.move(
				task({ goal = Vector3.new(20, 0, 0), goalAt = T0 + 1 }),
				Vector3.new(-20, 3, 0),
				T0,
				1 / 60,
				100
			)
			expect.vecNear(m1, Vector3.new(1, 0, 0))
			expect.equal(s1, true)
			-- 4 studs in 2 s: walk pace
			local _, s2 = Autopilot.move(
				task({ goal = Vector3.new(-16, 0, 0), goalAt = T0 + 2 }),
				Vector3.new(-20, 3, 0),
				T0,
				1 / 60,
				100
			)
			expect.equal(s2, false)
			local m3 = Autopilot.move(
				task({ goal = Vector3.new(-20, 0, 0) }),
				Vector3.new(-20, 3, 0),
				T0,
				1 / 60,
				100
			)
			expect.equal(m3, Vector3.zero)
			expect.truthy(walk > 0)
		end
	)

	test(
		"T-117 slice 2: the harness look (set aim, mirrored back set, facing) and its camera angles",
		function()
			local CameraMath = require("../src/shared/CameraMath")
			local fwd = task({ kind = "set", aim = Vector3.new(0.8, 0.6, 0) })
			expect.vecNear(Autopilot.look(fwd), Vector3.new(0.8, 0.6, 0))
			-- a back set presses R (the look's horizontal part mirrored), so the look is the mirrored aim
			local back = task({ kind = "set", aim = Vector3.new(-0.8, 0.6, 0) })
			local lb = Autopilot.look(back)
			expect.vecNear(lb, Vector3.new(0.8, 0.6, 0))
			expect.vecNear(
				Vector3.new(-lb.X, lb.Y, -lb.Z),
				Vector3.new(-0.8, 0.6, 0),
				1e-9,
				"R undoes the mirror"
			)
			expect.vecNear(
				Autopilot.look(task({ kind = "receive", aim = Vector3.new(0, 0, 3) })),
				Vector3.new(0, 0, 1)
			)
			expect.vecNear(Autopilot.look(task({ kind = "base" })), Vector3.new(1, 0, 0))
			-- angles = CameraMath.lookVector's inverse over a yaw x pitch sweep inside the clamp
			for yaw = -170, 180, 10 do
				for pitch = -80, 80, 20 do
					local y, p = Autopilot.angles(CameraMath.lookVector(yaw, pitch), 80)
					expect.vecNear(
						CameraMath.lookVector(y, p),
						CameraMath.lookVector(yaw, pitch),
						1e-5,
						`{yaw} {pitch}`
					)
				end
			end
			local _, steep = Autopilot.angles(Vector3.new(0, 1, 0.01), 80)
			expect.near(steep, 80, 1e-9, "pitch clamps to MaxPitch")
		end
	)

	test(
		"T-117 slice 2: the wire task (encode keeps only the schedule's fields; decode refuses every malformed field)",
		function()
			local full = task({
				kind = "attack",
				jumpAt = T0 + 0.6,
				pressAt = T0 + 1,
				charge = 0.7,
				jumpCharge = 1,
				running = true,
				runFrom = T0,
				aim = Vector3.new(1, -0.2, 0),
				aimCommit = { at = 1, version = 1, aim = Vector3.zero, yaw = 0 },
				defence = "line",
			})
			local wire = Autopilot.encode(full)
			expect.equal(wire.aimCommit, nil, "server-only field stripped")
			expect.equal(wire.defence, nil, "server-only field stripped")
			local back, why = Autopilot.decode(wire)
			expect.truthy(back ~= nil, `round trip: {why}`)
			local b = back :: any
			for _, k in
				{
					"kind",
					"goal",
					"goalAt",
					"facing",
					"jumpAt",
					"pressAt",
					"charge",
					"jumpCharge",
					"running",
					"runFrom",
					"aim",
				}
			do
				expect.equal(b[k], (full :: any)[k], k)
			end
			-- the schedule from the decoded task = the schedule from the plan
			local p1, p2 = Autopilot.presses(b, tm()), Autopilot.presses(full, tm())
			expect.equal(#p1, #p2)
			for i, p in p1 do
				expect.equal(p.action, p2[i].action)
				expect.equal(p.at, p2[i].at)
			end
			local function bad(change: { [string]: any }, reason: string)
				local w = table.clone(wire)
				for k, v in change do
					w[k] = v
				end
				local t, r = Autopilot.decode(w)
				expect.equal(t, nil, reason)
				expect.truthy(r ~= nil, reason)
			end
			expect.equal((Autopilot.decode(nil)), nil)
			expect.equal((Autopilot.decode("attack")), nil)
			bad({ kind = "teleport" }, "unknown kind")
			bad({ kind = 3 }, "kind type")
			bad({ pressAt = 0 / 0 }, "NaN time")
			bad({ goalAt = math.huge }, "inf time")
			bad({ jumpAt = "soon" }, "string time")
			bad({ goal = { X = 1, Y = 0, Z = 0 } }, "goal not a Vector3")
			bad({ aim = Vector3.new(0 / 0, 0, 0) }, "NaN vector")
			bad({ facing = false }, "facing type")
			bad({ running = "yes" }, "running type")
			bad({ style = "spin" }, "style")
			local w = table.clone(wire)
			w.facing = nil
			expect.equal((Autopilot.decode(w)), nil, "missing facing")
			local c = table.clone(wire)
			c.charge, c.jumpCharge = 3, -1
			local clamped = Autopilot.decode(c) :: any
			expect.equal(clamped.charge, 1)
			expect.equal(clamped.jumpCharge, 0)
		end
	)

	test(
		"T-117 slice 2: switch (a replan mid-schedule): held keys keep their release, past pairs skipped, late pairs start now",
		function()
			local t = tm()
			local kinds = {
				task({ kind = "receive", pressAt = T0 + 0.5, stanceFrom = T0 }),
				task({ kind = "set", pressAt = T0 + 0.5, aim = Vector3.new(0.8, 0.6, 0) }),
				task({ kind = "set", pressAt = T0 + 0.7, charge = 1, aim = Vector3.new(-0.8, 0.6, 0) }),
				task({ kind = "attack", jumpAt = T0 + 0.6, pressAt = T0 + 1.0, charge = 1 }),
				task({ kind = "attack", jumpAt = T0 + 0.6, pressAt = T0 + 1.0, running = true, runFrom = T0 }),
				task({ kind = "block", jumpAt = T0 + 0.6 }),
				task({ kind = "dive", diveAt = T0 + 0.3, diveDir = Vector3.new(0, 0, 1) }),
				task({ kind = "serve", style = "floater", tossAt = T0 + 0.2, pressAt = T0 + 0.8 }),
				task({ kind = "serve", pressAt = T0 + 0.9 }),
				task({ kind = "base" }),
			}
			-- property: for every old x new task and every switch instant, the fired prefix + the merged schedule is human
			local cases = 0
			for _, old in kinds do
				local op = Autopilot.presses(old, t)
				for _, new in kinds do
					local np = Autopilot.presses(new, t)
					for k = 0, 30 do
						local now = T0 - 0.2 + k * 0.05
						for _, landed in { false, true } do
							local c = Autopilot.cursor()
							Autopilot.due(op, c, now, landed, landed)
							local merged = Autopilot.switch(op, c, np, now)
							local seq: { Autopilot.Press } = {}
							for i = 1, c.next - 1 do
								table.insert(seq, op[i])
							end
							for _, p in merged do
								expect.truthy(
									p.at >= now - 1e-9,
									"nothing in the merged schedule is before the switch"
								)
								table.insert(seq, p)
							end
							local probs = Autopilot.problems(seq)
							expect.equal(
								#probs,
								0,
								`{old.kind} -> {new.kind} at {now}: {table.concat(probs, "; ")}`
							)
							cases += 1
						end
					end
				end
			end
			expect.equal(cases, 10 * 10 * 31 * 2)
			-- a block in the air: the RMB release stays untilLanded; a new block's RMB pair is skipped (still held)
			local blk = Autopilot.presses(task({ kind = "block", jumpAt = T0 + 0.6 }), t)
			local c = Autopilot.cursor()
			Autopilot.due(blk, c, T0 + 0.8, false, true)
			local merged, skipped = Autopilot.switch(blk, c, {}, T0 + 0.8)
			expect.equal(#merged, 1)
			expect.equal(merged[1].action, "BumpStance")
			expect.equal(merged[1].untilLanded, true)
			expect.equal(skipped, 0)
			local m2, s2 = Autopilot.switch(
				blk,
				c,
				Autopilot.presses(task({ kind = "block", jumpAt = T0 + 1.0 }), t),
				T0 + 0.8
			)
			expect.equal(s2, 1, "the new block's RMB pair is skipped while the old one is held")
			local rmbDowns = 0
			for _, p in m2 do
				if p.action == "BumpStance" and p.isDown then
					rmbDowns += 1
				end
			end
			expect.equal(rmbDowns, 0)
			-- a receive planned with its charge already started: the LMB goes down now, still released at pressAt
			local rc = Autopilot.presses(
				task({ kind = "receive", pressAt = T0 + 0.5, charge = 1, stanceFrom = T0 }),
				t
			)
			local late = Autopilot.switch({}, Autopilot.cursor(), rc, T0 + 0.3)
			local lmbDown, lmbUp = -1, -1
			for _, p in late do
				if p.action == "PrimaryHit" then
					if p.isDown then
						lmbDown = p.at
					else
						lmbUp = p.at
					end
				end
			end
			expect.near(lmbDown, T0 + 0.3)
			expect.near(lmbUp, T0 + 0.5)
			-- a pair whose release is already past is skipped, never made up late
			local dv = Autopilot.presses(task({ kind = "dive", diveAt = T0 }), t)
			local _, sk = Autopilot.switch({}, Autopilot.cursor(), dv, T0 + 0.5)
			expect.equal(sk, 1)
			-- the old schedule's downs not yet fired are dropped (no stray press after the switch)
			local c2 = Autopilot.cursor()
			Autopilot.due(rc, c2, T0 - 0.5, true, false)
			local m3 = Autopilot.switch(rc, c2, {}, T0 - 0.5)
			expect.equal(#m3, 0)
		end
	)

	test(
		"T-117 slice 2: the serve's hit stage (after the toss) is one LMB tap on pressAt through the real input path",
		function()
			local hit = Autopilot.presses(task({ kind = "serve", pressAt = T0 + 0.8 }), tm())
			expect.equal(#hit, 2)
			expect.equal(#Autopilot.problems(hit), 0)
			for _, fps in RATES do
				Sim.setFps(fps)
				local fr = run(hit, { ownToss = { from = 0, to = frameOf(T0 + 0.8) + fps } })
				expect.equal(count(fr, "TossFloater"), 0, `no second toss {fps}`)
				expect.equal(Sim.frames(fr, "TryServe")[1], frameOf(T0 + 0.8), `hit frame {fps}`)
			end
			Sim.setFps(60)
		end
	)

	test(
		"T-117 slice 2: lookAt (a receive faces the ball until one tap before its release) + airSince for untilLanded",
		function()
			local rk = task({ kind = "receive", pressAt = T0 + 0.5, aim = Vector3.new(0, 0.6, 0.8) })
			for k = -3, 3 do
				local now = T0 + 0.5 - Autopilot.TAP + k / 60
				local want = if k >= 0 then Vector3.new(0, 0.6, 0.8) else Vector3.new(1, 0, 0)
				expect.vecNear(Autopilot.lookAt(rk, now), want, 1e-6, `receive look at frame {k}`)
			end
			local sk = task({ kind = "set", pressAt = T0 + 0.5, aim = Vector3.new(0.8, 0.6, 0) })
			expect.vecNear(
				Autopilot.lookAt(sk, T0),
				Vector3.new(0.8, 0.6, 0),
				1e-6,
				"a set looks along its aim all along"
			)
			-- airSince: a block's RMB release (untilLanded at jumpAt)
			local rel: Autopilot.Press =
				{ at = T0 + 0.6, action = "BumpStance", isDown = false, untilLanded = true }
			expect.equal(
				Autopilot.airSince(true, false, rel, T0),
				false,
				"an older jump doesn't count before the take-off"
			)
			expect.equal(Autopilot.airSince(false, true, rel, T0 + 0.7), true, "airborne")
			expect.equal(Autopilot.airSince(true, false, rel, T0 + 1.2), true, "kept until the release fires")
			expect.equal(Autopilot.airSince(false, false, rel, T0 + 0.7), false, "no take-off yet: waits")
			expect.equal(
				Autopilot.airSince(false, false, rel, T0 + 0.6 + Autopilot.LAND_TIMEOUT + 0.01),
				true,
				"a take-off that never came releases after LAND_TIMEOUT"
			)
			expect.equal(Autopilot.airSince(true, false, nil, T0), true, "no untilLanded pending: unchanged")
			-- the client loop: a block whose jump is refused still lets go of RMB (no key stays down)
			local blk = Autopilot.presses(task({ kind = "block", jumpAt = T0 + 0.6 }), tm())
			local c = Autopilot.cursor()
			local air, released = false, false
			for f = 0, math.ceil((T0 + 0.6 + Autopilot.LAND_TIMEOUT + 0.5) * 60) do
				local now = f / 60
				air = Autopilot.airSince(air, false, blk[c.next], now)
				for _, p in Autopilot.due(blk, c, now, true, air) do
					if p.action == "BumpStance" and not p.isDown then
						released = true
					end
				end
			end
			expect.equal(released, true)
		end
	)
end
