--!strict
-- T-117 part 2 (item 4) slice 1: the autopilot's key schedule (src/shared/Autopilot). A bot task for the human's
-- character becomes injected key presses at human timing, and those presses, played through the real input decisions
-- (tests/InputSim = InputController -> ActionController / CharacterController's InputLogic path, source "inject"),
-- give the touch the task planned: the right kind, released on the first frame at / after the plan's instant, held for
-- the plan's charge (± one frame), never a press before its instant. Rows at 30 / 60 / 144 fps.

local Autopilot = require("../src/shared/Autopilot")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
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
				task({ kind = "set", pressAt = T0 + 0.5, aim = Vector3.new(-10, 0, 0) }),
				task({ kind = "set", pressAt = T0 + 0.5, aim = Vector3.new(-30, 0, 0) }),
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
					expect.equal(
						Sim.frames(r, "ReceiveRelease")[1],
						frameOf(T0 + 0.6),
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
							aim = Vector3.new(if back then -30 else -10, 0, 0),
						})
						local sr, sins = run(Autopilot.presses(sk, t))
						expect.equal(count(sr, "SetStart"), 1, `set start {tag} back {back}`)
						expect.equal(Sim.frames(sr, "SetRelease")[1], frameOf(T0 + 0.6), `set release {tag}`)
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
						expect.equal(
							Sim.frames(ar, "SpikeRelease")[1],
							frameOf(T0 + 1.0),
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

	test(
		"T-117 autopilot: holdFor / setBack / move (dive direction, the bot's sprint rule, stop at the goal)",
		function()
			expect.near(Autopilot.holdFor(0, 0.4), Autopilot.TAP)
			expect.near(Autopilot.holdFor(1, 0.4), 0.4)
			expect.near(Autopilot.holdFor(2, 0.4), 0.4, 1e-9, "charge clamps to 1")
			expect.equal(Autopilot.setBack(task({ kind = "set", aim = Vector3.new(-30, 0, 0) })), true)
			expect.equal(Autopilot.setBack(task({ kind = "set", aim = Vector3.new(-5, 0, 0) })), false)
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
end
