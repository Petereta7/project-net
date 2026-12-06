--!strict
-- T-168.2: the run cycle (shared/RunCycle) wired into BodyAnimator as the "Run" hold behind Anim.RunCycle (0 = Roblox's
-- Animate run, the default until the Studio fit T-168.S1). Rows: the gate (flag, grounded, LocomotionMath "Run" speed,
-- height scale), the speed crossing at -3 .. +3 frames (rule 3: the run starts on the first frame at a Run speed, step A
-- at phase 0, and stops on the first frame below), the phase clock, the sprint lean giving way with no pop, the rig's
-- leg for RunCycle.drop, and BodyAnimator's wiring (source rows; flag 0 = the old path, plus sim --same in STATUS).
-- Mutations (each seen failing, then reverted; hand-run 2026-12-03):
--   (m1) RunCycle.active without the airborne check: row 1 fails ("airborne at 24.4").
--   (m2) RunCycle.stepPhase without the entry reset (always advance): rows 2 and 3 fail (phase not 0 on entry).
--   (m3) RunCycle.sprintLeanWeight returning sprintW: row 4 fails (lean still full in the Run hold).
--   (m4) RunCycle.legOf with sole = ankleAbove + footHeight (no / 2): row 5 fails.
--   (m5) BodyAnimator's holdTarget without the Run branch: row 6 fails.
--   (m6) BodyAnimator's sprint lean without RunCycle.sprintLeanWeight: row 6 fails.
--   (m7, T-168.S1) BodyAnimator's final clamp back to PoseMath.clampPose only: row 7 fails.
--   (m8, T-168.S1) runHip = 1 in the Run hold, else 0 (no blend-out share): row 7 fails (the source row).
-- T-215 (human 11:45 PM PST Dec 5, "turn off our run animation"): the default is 0 again, Roblox's Animate run plays;
-- the code stays. Row 8 pins it; rows 1-7 keep the flag-1 path (they pass the flag in, as BodyAnimator does).
--   (m9, T-215) Config.Anim.RunCycle back to 1: row 8 fails ("default 0").
--   (m10, T-215) holdTarget's last return as the Run hold whatever runParams is: row 8 fails (the None source row).

local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local LocomotionMath = require("../src/shared/LocomotionMath")
local PoseMath = require("../src/shared/PoseMath")
local RigFK = require("./RigFK")
local RunCycle = require("../src/shared/RunCycle")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local SPRINT = Config.Movement.SprintSpeed :: number
local WALK = Config.Movement.WalkSpeed :: number
local FRAME = 1 / 60
local BODY_ANIMATOR = "src/client/Controllers/BodyAnimator.luau"
-- Animate's walk / run cross-fade midpoint: runSpeed = speed / 16 x 1.25 / heightScale reaches 0.75 at 9.6 studs/s.
local RUN_FROM = (LocomotionMath.WALK_NORM + LocomotionMath.RUN_NORM)
	/ 2
	* LocomotionMath.SPEED_SCALE
	/ LocomotionMath.ROOT_MOTION

-- Plays a speed ramp at 60 fps the way BodyAnimator's stepCharacter does (gate -> phase -> hold name), from 0 to `top`
-- studs/s over `seconds`, then back down. Returns per frame: speed, running, phase.
type Frame = { speed: number, running: boolean, phase: number }
local function playRamp(top: number, seconds: number, p: RunCycle.Params): { Frame }
	local out: { Frame } = {}
	local phase, holdRun = 0, false
	local n = math.floor(seconds / FRAME + 0.5)
	for i = 0, 2 * n do
		local up = if i <= n then i else 2 * n - i
		local speed = top * up / n
		local on = RunCycle.active(true, speed, false, 1)
		phase = if on then RunCycle.stepPhase(phase, holdRun, speed, FRAME, p) else 0
		holdRun = on -- holdTarget: Run when runParams is set and no other hold wins (none in this ramp)
		table.insert(out, { speed = speed, running = on, phase = phase })
	end
	return out
end

local function slice(src: string, from: string, to: string): string
	local a = string.find(src, from, 1, true)
	expect.truthy(a ~= nil, `BodyAnimator has {from}`)
	local b = string.find(src, to, a :: number, true)
	expect.truthy(b ~= nil, `BodyAnimator has {to} after {from}`)
	return string.sub(src, a :: number, b :: number)
end

return function(test)
	test(
		"T-168.2 row 1: the gate - flag, grounded, Animate's Run speed (9.6 x height scale); flag 1 = the run-on-2 path",
		function()
			-- T-215: the default is 0 now (row 9); this row keeps the flag-1 path (passed in, as BodyAnimator does)
			expect.near(RUN_FROM, 9.6, 1e-9, "Animate's Run state starts at 9.6 studs/s")
			for _, speed in { 0, 0.4, 0.5, 5, 8, 9.5, 9.7, WALK, 20, SPRINT, 30 } do
				expect.equal(RunCycle.active(false, speed, false, 1), false, `flag 0 at {speed}`)
				local state = LocomotionMath.state(speed, false, 0, 1)
				expect.equal(
					RunCycle.active(true, speed, false, 1),
					state == "Run",
					`flag 1 at {speed} ({state})`
				)
			end
			expect.equal(RunCycle.active(true, 9.5, false, 1), false, "walk below 9.6 stays Roblox's")
			expect.equal(RunCycle.active(true, 9.7, false, 1), true, "run above 9.6")
			expect.equal(RunCycle.active(true, WALK, false, 1), true, "WalkSpeed 16 is Animate's Run state")
			expect.equal(RunCycle.active(true, SPRINT, true, 1), false, "airborne at 24.4")
			-- a taller avatar (HipHeight 2.4 -> scale 1.2) crosses later: 11.52
			expect.equal(RunCycle.active(true, 11.4, false, 1.2), false, "scale 1.2 below 11.52")
			expect.equal(RunCycle.active(true, 11.6, false, 1.2), true, "scale 1.2 above 11.52")
		end
	)

	test(
		"T-168.2 row 2: the speed crossing at -3 .. +3 frames (rule 3): starts at phase 0, stops at once",
		function()
			local p = RunCycle.defaults()
			-- 0 -> 24.4 over 1 s: 0.4067 studs/s per frame, so 9.6 is crossed between two frames
			local frames = playRamp(SPRINT, 1, p)
			local first: number? = nil
			for i, f in frames do
				if f.speed >= RUN_FROM then
					first = i
					break
				end
			end
			expect.truthy(first ~= nil, "the ramp reaches a Run speed")
			local at = first :: number
			for d = -3, 3 do
				local f = frames[at + d]
				expect.equal(f.running, d >= 0, `frame {d} from the crossing ({f.speed})`)
				if d == 0 then
					expect.equal(f.phase, 0, "step A starts on the first Run frame")
				elseif d > 0 then
					local want = RunCycle.advance(frames[at + d - 1].phase, f.speed, FRAME, p)
					expect.near(f.phase, want, 1e-12, `frame +{d} advances`)
				else
					expect.equal(f.phase, 0, `frame {d}: no phase before the run`)
				end
			end
			-- the way down: the first frame below 9.6 is not running, phase back to 0; the frames before it run
			local last: number? = nil
			for i = #frames, 1, -1 do
				if frames[i].speed >= RUN_FROM then
					last = i
					break
				end
			end
			local stop = (last :: number) + 1
			for d = -3, 3 do
				local f = frames[stop + d]
				expect.equal(f.running, d < 0, `stop frame {d} ({f.speed})`)
				if d >= 0 then
					expect.equal(f.phase, 0, `stop frame {d}: phase reset`)
				end
			end
		end
	)

	test("T-168.2 row 3: the phase clock - 0 on entry, then RunCycle.advance (any frame rate)", function()
		local p = RunCycle.defaults()
		expect.equal(RunCycle.stepPhase(1.37, false, SPRINT, FRAME, p), 0, "entry resets")
		for _, fps in { 30, 60, 144 } do
			local phase, t = RunCycle.stepPhase(0.5, false, SPRINT, 1 / fps, p), 0
			while t < 1 - 1e-9 do
				phase = RunCycle.stepPhase(phase, true, SPRINT, 1 / fps, p)
				t += 1 / fps
			end
			-- 1 s at the sprint rate = 1 / StepTime steps, from 0
			local want = (1 / p.stepTime) % 2
			expect.near(phase, want, 1e-9, `{fps} fps phase after 1 s`)
		end
	end)

	test("T-168.2 row 4: the sprint lean gives way to the run's own lean, with no pop", function()
		expect.near(RunCycle.sprintLeanWeight(1, 0), 1, 1e-12, "no run: full lean")
		expect.near(RunCycle.sprintLeanWeight(1, 1), 0, 1e-12, "Run hold: no lean")
		expect.near(RunCycle.sprintLeanWeight(0.6, 0.5), 0.3, 1e-12)
		expect.near(RunCycle.sprintLeanWeight(1, 2), 0, 1e-12, "clamped")
		-- BodyAnimator settles runAmp over Anim.BlendIn into the Run hold and Anim.BlendOut out of it: at 60 fps the lean
		-- weight never moves more than one frame's share of the blend, both ways.
		local amp, prevW = 0, RunCycle.sprintLeanWeight(1, 0)
		local blendIn, blendOut = Config.Anim.BlendIn :: number, Config.Anim.BlendOut :: number
		for i = 1, 60 do
			local inRun = i <= 30
			amp = PoseMath.settle(amp, if inRun then 1 else 0, FRAME, if inRun then blendIn else blendOut)
			local w = RunCycle.sprintLeanWeight(1, amp)
			local step = FRAME / (if inRun then blendIn else blendOut)
			expect.truthy(math.abs(w - prevW) <= step + 1e-9, `frame {i}: lean weight {prevW} -> {w}`)
			prevW = w
			if i == 30 then
				expect.near(w, 0, 1e-9, "no lean after BlendIn in the Run hold")
			end
		end
		expect.near(prevW, 1, 1e-9, "the lean is back after BlendOut")
	end)

	test("T-168.2 row 5: the rig's leg for RunCycle.drop (legOf) = RunCycle.T062 on the T062 rig", function()
		local leg = RigFK.leg("T062")
		local _, a1 = RigFK.joint("RightAnkle", "T062")
		local foot = RigFK.size("RightFoot", "T062")
		local g = RunCycle.legOf(leg.thigh, leg.shin, a1.Y, foot.Y, foot.Z, foot.X, leg.hipHalf)
		expect.near(g.halfWidth, RunCycle.T062.halfWidth, 1e-4, "T-180: half foot width")
		expect.near(g.hipHalf, RunCycle.T062.hipHalf, 1e-4, "T-180: hip off the midline")
		expect.near(g.leg, RunCycle.T062.leg, 1e-4, "hip -> ankle")
		expect.near(g.sole, RunCycle.T062.sole, 1e-4, "ankle -> sole")
		expect.near(g.halfFoot, RunCycle.T062.halfFoot, 1e-4, "half foot")
	end)

	test(
		"T-168.2 row 6: BodyAnimator wiring - gate, phase, Run hold, lean, holds untouched (source rows)",
		function()
			local src = fs.readFile(BODY_ANIMATOR)
			-- the gate and the phase run before holdTarget picks the hold
			local pre = slice(src, "local runP = if RunCycle.active(", "local name, target, cocking =")
			expect.truthy(string.find(pre, 'Tune.get("Anim.RunCycle") >= 0.5', 1, true) ~= nil, "flag read")
			expect.truthy(
				string.find(pre, "speed, airborne, st.runScale)", 1, true) ~= nil,
				"grounded + scale"
			)
			expect.truthy(string.find(
				pre,
				-- T-168.3: wasRun = st.holdName == "Run", read once before the phase moves (the smear needs it too)
				'local prevRunPhase, wasRun = st.runPhase, st.holdName == "Run"',
				1,
				true
			) ~= nil, "phase from the last frame's hold")
			expect.truthy(
				string.find(pre, "RunCycle.stepPhase(st.runPhase, wasRun, speed, dt, runP)", 1, true) ~= nil,
				"the phase steps from it"
			)
			-- holdTarget: Run after Idle (which is below 0.5 studs/s) and only right before None
			local tail = slice(src, 'return "Idle", IDLE, false', 'return "None", NONE, false')
			expect.truthy(
				string.find(
					tail,
					'return "Run", { pose = RunCycle.pose(st.runPhase, runP, st.runLeg), w = 1 }, false',
					1,
					true
				) ~= nil,
				"the Run hold at full weight"
			)
			expect.truthy(
				string.find(tail, "local runP = st.runParams", 1, true) ~= nil,
				"only while the gate is open"
			)
			-- the sprint lean gives way through runAmp
			local lean = slice(src, "st.runAmp = PoseMath.settle(", "local lean = if sprintW > 0")
			expect.truthy(
				string.find(lean, "sprintW = RunCycle.sprintLeanWeight(sprintW, st.runAmp)", 1, true) ~= nil,
				"sprint lean x (1 - runAmp)"
			)
			-- Run is not a planted / shuffling / breathing hold: the cycle owns its feet
			for _, list in { "local GROUNDED_HOLDS = {", "local SHUFFLE_HOLDS = {", "local IDLE_BREATH_AMP" } do
				local body = slice(src, list, "}")
				expect.equal(string.find(body, "Run", 1, true), nil, `{list} has no Run`)
			end
			-- flag 0: runParams nil -> holdTarget's old order (None), phase 0, runAmp 0 -> sprint lean x 1
			expect.equal(RunCycle.active(false, SPRINT, false, 1), false)
			expect.near(RunCycle.sprintLeanWeight(0.7, 0), 0.7, 1e-12)
		end
	)

	test(
		"T-168.S1 row 7: the final §8 clamp gives the run its hip floor (full in Run, runAmp while blending out; no pop)",
		function()
			local src = fs.readFile(BODY_ANIMATOR)
			local clamp = slice(src, "local runHip = ", "pose = armReach(")
			expect.truthy(
				string.find(clamp, 'if name == "Run" then 1 else st.runAmp', 1, true) ~= nil,
				"weight: 1 in Run, runAmp after"
			)
			expect.truthy(
				string.find(
					clamp,
					'RunCycle.clampRun(pose, Tune.get("Anim.Run.HipExtendMin"), runHip, cocking, kickHip)',
					1,
					true
				) ~= nil,
				"clampRun with the live floor + the cocking / kick exceptions"
			)
			expect.truthy(
				string.find(clamp, "else PoseMath.clampPose(pose, cocking, kickHip)", 1, true) ~= nil,
				"flag 0 / runAmp 0: the old clamp"
			)
			-- blending out of Run into a hold whose hip sits at 0: the drawn hip follows the hold blend (Run's weight
			-- settles 1 -> 0 over BlendOut, like runAmp) with no frame-to-frame jump bigger than the blend's own step.
			local blendOut = Config.Anim.BlendOut :: number
			local floor = Config.Anim.Run.HipExtendMin :: number
			local amp, hip = 1, -37
			local prev = (RunCycle.clampRun({ LeftHip = { pitch = hip } }, floor, amp).LeftHip :: any).pitch
			expect.equal(prev, -37, "the Run hold's back hip")
			for _ = 1, 60 do
				local hipStep = hip
				amp = PoseMath.settle(amp, 0, FRAME, blendOut)
				hip = -37 * amp -- the Run hold's back hip x its blend weight, the next hold's hip 0
				hipStep = math.abs(hip - hipStep)
				local drawn = (RunCycle.clampRun({ LeftHip = { pitch = hip } }, floor, amp).LeftHip :: any).pitch
				expect.truthy(
					math.abs(drawn - prev) <= hipStep + 0.5,
					`hip jumps {drawn - prev}° in one frame (the blend moves {hipStep}°)`
				)
				prev = drawn
			end
		end
	)

	test(
		"T-215 row 8: the default is Roblox's Animate run - flag 0, no Run hold, no smear, the hold writes no legs",
		function()
			expect.equal(Config.Anim.RunCycle, 0, "default 0 (T-215: our run off, code kept)")
			expect.equal(Tune.get("Anim.RunCycle"), 0, "Tune reads the default")
			local listed = false
			for _, e in TuneList.Entries do
				if e.path == "Anim.RunCycle" then
					listed = true
					expect.equal(e.min, 0, "TuneList min")
					expect.equal(e.max, 1, "TuneList max: the owner can still turn it on")
				end
			end
			expect.truthy(listed, "Anim.RunCycle is in TuneList")
			expect.equal(Config.Anim.RunSmear, 0, "the smear stays off")
			-- BodyAnimator's gate at the default: closed at every speed, so runParams is nil and runAmp settles to 0
			for _, speed in { 0, 5, 9.7, WALK, 20, SPRINT, 30 } do
				expect.equal(
					RunCycle.active(Tune.get("Anim.RunCycle") >= 0.5, speed, false, 1),
					false,
					`default gate closed at {speed}`
				)
			end
			-- with runParams nil, holdTarget ends on None: weight 0, an empty pose, so Animate's run drives the legs
			local src = fs.readFile(BODY_ANIMATOR)
			local tail = slice(src, "local runP = st.runParams", 'return "None", NONE, false')
			expect.truthy(
				string.find(tail, "if runP then", 1, true) ~= nil,
				"the Run hold only behind runParams"
			)
			expect.truthy(
				string.find(
					src,
					"local NONE: Layer = table.freeze({ pose = table.freeze({}) :: Pose, w = 0 })",
					1,
					true
				) ~= nil,
				"None writes nothing (w 0, no joints)"
			)
			-- the sprint lean comes back whole and the run's hip floor is off (runAmp 0)
			expect.near(RunCycle.sprintLeanWeight(0.8, 0), 0.8, 1e-12, "full sprint lean")
		end
	)
end
