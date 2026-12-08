--!strict
-- R-191 (live foot dip): shared/FloorGuard + JointWriter's guard step on the T062 rig (tests/RigFK's joint frames).
-- Live (Studio, STATUS-A R-191): the run's soles went up to 0.55 stud under the floor, only in the Run hold's first
-- ~0.1 s, where the run pose blends in over the previous drawn pose (Animate's run / the Ready crouch) and the Root
-- offset comes down before the legs spread. Rows: the guard's FK = RigFK's; the steady run is already on the floor
-- (guard raise ~0); the blend-in replay dips without the guard and never with it; raise-only (a pose above the floor is
-- untouched); the lift moves the LowerTorso straight up through any Root parent frame; the weight rule; floorW 0 writes
-- exactly what the writer wrote before.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-03):
--   (m1) FloorGuard.raise returns 0: rows 3 + 6 fail (the replay dips with the guard on; no half raise).
--   (m2) FloorGuard.lift without the parent frame (`CFrame.new(0, e, 0) * root`): row 5 fails (rotated c0).
--   (m3) FloorGuard.weight in the Run hold = runAmp (not 1): row 6 fails.
-- A-247 (Q-192) rows 8 + 9: the grounded JumpCharge hold (standing, the Dip's own Root drop sank both soles ~0.09 under
-- the floor top live) gets the guard at want = rest - SwingClear (a Root raise only, every other joint bit-identical),
-- over the charge (0 / 0.5 / 1.0 x 30 / 60 / 144) and its blend-out (chargeAmp settling over BlendOut: no Root drop on
-- the release frame). In-row mutants: chargeW 0 (the sink comes back), the amp cut to 0 on release (the Root pops).

local JointWriter = require("../src/shared/JointWriter")
local FloorGuard = require("../src/shared/FloorGuard")
local PoseMath = require("../src/shared/PoseMath")
local RigFK = require("./RigFK")
local RunCycle = require("../src/shared/RunCycle")
local Config = require("../src/shared/Config") :: any
local fs = require("@lune/fs")
local expect = require("./expect")

local G = RunCycle.T062
local LEG_JOINTS = { "Root", "LeftHip", "LeftKnee", "LeftAnkle", "RightHip", "RightKnee", "RightAnkle" }

-- The T062 rig's joint frames (every attachment identity-oriented: c0 = a0, c1 = a1) and its foot half sizes.
local function t062Chain(c0Turn: CFrame?): FloorGuard.Chain
	local frames: FloorGuard.Frames = {}
	for _, name in PoseMath.Joints do
		local a0, a1 = RigFK.joint(name, "T062")
		frames[name] = { c0 = CFrame.new(a0), c1 = CFrame.new(a1) }
	end
	if c0Turn then
		frames.Root = { c0 = frames.Root.c0 * c0Turn, c1 = frames.Root.c1 * c0Turn }
	end
	local half = { Left = RigFK.size("LeftFoot", "T062") / 2, Right = RigFK.size("RightFoot", "T062") / 2 }
	return FloorGuard.chain(frames, half) :: FloorGuard.Chain
end

local function transformsOf(pose: PoseMath.Pose): { [string]: CFrame }
	local t = {}
	for _, name in LEG_JOINTS do
		t[name] = PoseMath.toCFrame(name, pose[name] or {})
	end
	return t
end

-- RigFK's lowest foot-box corner (world Y; the floor is 0), as an independent FK.
local function rigLowest(pose: PoseMath.Pose): number
	local rig = RigFK.fk(pose, false, "T062")
	local low = math.huge
	for _, side in { "Left", "Right" } do
		local part = rig[side .. "Foot"]
		local s = part.size / 2
		for _, x in { -1, 1 } do
			for _, y in { -1, 1 } do
				for _, z in { -1, 1 } do
					low = math.min(low, (part.cf * Vector3.new(x * s.X, y * s.Y, z * s.Z)).Y)
				end
			end
		end
	end
	return low
end

-- Per-joint CFrame lerp from `base` (identity = the Animator's straight stand) to `pose` at w, as writeJoints does.
local function blended(pose: PoseMath.Pose, w: number): { [string]: CFrame }
	local t = {}
	for _, name in LEG_JOINTS do
		t[name] = CFrame.identity:Lerp(PoseMath.toCFrame(name, pose[name] or {}), w)
	end
	return t
end

type FakeJoint = { Transform: CFrame, Parent: boolean, C0: CFrame, C1: CFrame, IsA: (any, string) -> boolean }

local function fakeRig(): { [string]: FakeJoint }
	local joints = {}
	for _, name in PoseMath.Joints do
		local a0, a1 = RigFK.joint(name, "T062")
		joints[name] = {
			Transform = CFrame.identity,
			Parent = true,
			C0 = CFrame.new(a0),
			C1 = CFrame.new(a1),
			IsA = function(_, class: string): boolean
				return class == "Motor6D"
			end,
		}
	end
	return joints
end

local function written(joints: { [string]: FakeJoint }): { [string]: CFrame }
	local t = {}
	for _, name in LEG_JOINTS do
		t[name] = joints[name].Transform
	end
	return t
end

local function runPhases(): { number }
	local out = {}
	for i = 0, 39 do
		table.insert(out, i * 0.05)
	end
	return out
end

return function(test)
	test(
		"R-191 row 1: the guard's FK = RigFK (rest sole = -3 in the root part's space, 8 poses within 1e-6)",
		function()
			local chain = t062Chain()
			expect.near(
				chain.rest,
				-(RigFK.HIP_HEIGHT + 1),
				1e-4,
				"rest sole: hip height + root half below the root"
			)
			local poses: { PoseMath.Pose } = {
				{},
				{
					Root = { pitch = 20, offset = Vector3.new(0, -0.4, 0) },
					LeftHip = { pitch = 40 },
					LeftKnee = { pitch = -60 },
				},
				{
					RightHip = { pitch = -25 },
					RightAnkle = { pitch = -30 },
					LeftHip = { pitch = 30, roll = 10 },
				},
				{
					Root = { pitch = -15, roll = 8 },
					LeftAnkle = { pitch = 25, roll = -10 },
					RightKnee = { pitch = -20 },
				},
			}
			for _, ph in { 0, 0.3, 0.9, 1.4 } do
				table.insert(poses, (PoseMath.clampPose(RunCycle.pose(ph, RunCycle.defaults(), G))))
			end
			for i, raw in poses do
				local pose = (PoseMath.clampPose(raw))
				local ours = FloorGuard.lowest(chain, transformsOf(pose)) - chain.rest
				expect.near(ours, rigLowest(pose), 1e-6, `pose {i}: guard FK vs RigFK`)
			end
		end
	)

	test(
		"R-191 row 2: the steady run is already on the floor (guard raise <= 0.001 at 40 phases, stepped)",
		function()
			local chain = t062Chain()
			local worst = 0
			for _, ph in runPhases() do
				worst = math.max(
					worst,
					FloorGuard.raise(chain, transformsOf(RunCycle.pose(ph, RunCycle.defaults(), G)))
				)
			end
			expect.truthy(worst <= 1e-3, `steady run raise {worst}`)
		end
	)

	test(
		"R-191 row 3: the blend-in replay dips without the guard, never with it (w 0.05..0.95 x 40 phases)",
		function()
			local chain = t062Chain()
			local p = RunCycle.defaults()
			local worstOff, worstOn, maxRaise = 0, 0, 0
			for _, ph in runPhases() do
				local pose = RunCycle.pose(ph, p, G)
				for i = 1, 19 do
					local w = i * 0.05
					worstOff = math.min(worstOff, FloorGuard.lowest(chain, blended(pose, w)) - chain.rest)
					local joints = fakeRig()
					local st = { joints = joints, written = {}, animBase = {} }
					JointWriter.writeJoints(st, { pose = pose, w = w, floor = chain, floorW = 1 }, 1e-3)
					local after = FloorGuard.lowest(chain, written(joints)) - chain.rest
					worstOn = math.min(worstOn, after)
					maxRaise = math.max(maxRaise, FloorGuard.raise(chain, blended(pose, w)))
					-- raise only: the lowest sole sits on the floor exactly when the guard acted
					if FloorGuard.raise(chain, blended(pose, w)) > 1e-9 then
						expect.near(after, 0, 1e-6, `phase {ph} w {w}: lifted onto the floor`)
					end
				end
			end
			expect.truthy(
				worstOff < -0.2,
				`the replay reproduces the live dip without the guard ({worstOff})`
			)
			expect.truthy(worstOn >= -1e-6, `no sole under the floor with the guard ({worstOn})`)
			expect.truthy(maxRaise > 0.2, `the guard did work ({maxRaise})`)
		end
	)

	test("R-191 row 4: raise only - a pose above the floor (tucked legs) is written unchanged", function()
		local chain = t062Chain()
		local tuck: PoseMath.Pose = {
			LeftHip = { pitch = 60 },
			LeftKnee = { pitch = -90 },
			RightHip = { pitch = 50 },
			RightKnee = { pitch = -80 },
		}
		expect.equal(FloorGuard.raise(chain, transformsOf(tuck)), 0, "nothing to raise")
		local a, b = fakeRig(), fakeRig()
		JointWriter.writeJoints({ joints = a, written = {}, animBase = {} }, { pose = tuck, w = 1 }, 1e-3)
		JointWriter.writeJoints(
			{ joints = b, written = {}, animBase = {} },
			{ pose = tuck, w = 1, floor = chain, floorW = 1 },
			1e-3
		)
		for _, name in PoseMath.Joints do
			expect.truthy(a[name].Transform == b[name].Transform, `{name} identical`)
		end
	end)

	test(
		"R-191 row 5: the lift moves the LowerTorso straight up by e, through a turned Root parent frame too",
		function()
			for _, turn in { CFrame.identity, CFrame.Angles(0.3, 0.5, -0.2) } do
				local chain = t062Chain(turn)
				local f = chain.frames.Root
				local root = PoseMath.toCFrame("Root", { pitch = -40, offset = Vector3.new(0, -0.5, 0) })
				local lt = f.c0 * root * f.c1:Inverse()
				local lifted = f.c0 * FloorGuard.lift(chain, root, 0.37) * f.c1:Inverse()
				expect.vecNear(
					lifted.Position - lt.Position,
					Vector3.new(0, 0.37, 0),
					1e-6,
					"straight up 0.37"
				)
				for _, axis in { "RightVector", "UpVector", "LookVector" } do
					expect.vecNear((lifted :: any)[axis], (lt :: any)[axis], 1e-5, `no turn ({axis})`)
				end
				expect.truthy(FloorGuard.lift(chain, root, 0) == root, "e 0 = the same transform")
			end
		end
	)

	test(
		"R-191 row 6: weight - 1 in the Run hold, runAmp while it blends out, 0 in the air; floorW 0 = no guard",
		function()
			expect.equal(FloorGuard.weight(true, false, 0), 1)
			expect.equal(FloorGuard.weight(true, false, 0.3), 1)
			expect.equal(FloorGuard.weight(false, false, 0.4), 0.4)
			expect.equal(FloorGuard.weight(false, false, 0), 0)
			expect.equal(FloorGuard.weight(true, true, 1), 0)
			expect.equal(FloorGuard.weight(false, true, 0.6), 0)
			-- floorW 0 (every non-run frame): bit-identical to the writer without a guard
			local chain = t062Chain()
			local pose = RunCycle.pose(0.4, RunCycle.defaults(), G)
			local a, b = fakeRig(), fakeRig()
			JointWriter.writeJoints(
				{ joints = a, written = {}, animBase = {} },
				{ pose = pose, w = 0.3 },
				1e-3
			)
			JointWriter.writeJoints(
				{ joints = b, written = {}, animBase = {} },
				{ pose = pose, w = 0.3, floor = chain, floorW = 0 },
				1e-3
			)
			for _, name in PoseMath.Joints do
				expect.truthy(a[name].Transform == b[name].Transform, `{name} identical at floorW 0`)
			end
			-- half weight: half the raise
			local c = fakeRig()
			JointWriter.writeJoints(
				{ joints = c, written = {}, animBase = {} },
				{ pose = pose, w = 0.3, floor = chain, floorW = 0.5 },
				1e-3
			)
			local e = FloorGuard.raise(chain, blended(pose, 0.3))
			expect.truthy(e > 0.05, `this frame needs a raise ({e})`)
			expect.near(
				c.Root.Transform.Position.Y - a.Root.Transform.Position.Y,
				e / 2,
				1e-6,
				"half weight, half raise"
			)
		end
	)

	test(
		"R-191 row 7: JointWriter.frames reads both joint classes (C0 / C1, Attachment0 / Attachment1)",
		function()
			local m = {
				C0 = CFrame.new(1, 2, 3),
				C1 = CFrame.new(4, 5, 6),
				IsA = function(_, c: string): boolean
					return c == "Motor6D"
				end,
			}
			local a = {
				Attachment0 = { CFrame = CFrame.new(7, 8, 9) },
				Attachment1 = { CFrame = CFrame.new(1, 1, 1) },
				IsA = function(_, c: string): boolean
					return c == "AnimationConstraint"
				end,
			}
			local bad = {
				Attachment0 = { CFrame = CFrame.new() },
				IsA = function(_, c: string): boolean
					return c == "AnimationConstraint"
				end,
			}
			local f = JointWriter.frames({ Root = m, LeftHip = a, LeftKnee = bad })
			expect.truthy(f.Root.c0 == m.C0 and f.Root.c1 == m.C1, "Motor6D C0 / C1")
			expect.truthy(
				f.LeftHip.c0 == a.Attachment0.CFrame and f.LeftHip.c1 == a.Attachment1.CFrame,
				"AC attachments"
			)
			expect.equal(f.LeftKnee, nil, "no Attachment1 -> left out")
			expect.equal(
				FloorGuard.chain(f, { Left = Vector3.one, Right = Vector3.one }),
				nil,
				"missing legs -> no chain"
			)
		end
	)
	-- A-247: the standing JumpCharge as BodyAnimator draws it (holdTarget's dip x depth, footPlant, clampPose)
	local ANIM = Config.Anim
	local CLEAR = ANIM.ApproachStep.SwingClear
	local DIP = PoseMath.expand(ANIM.Poses.Dip)
	local function standingCharge(charge: number): PoseMath.Pose
		local depth = ANIM.DipMinScale + (1 - ANIM.DipMinScale) * charge
		return (PoseMath.clampPose(PoseMath.footPlant(PoseMath.dipPose(DIP, depth))))
	end
	-- one frame of the hold on a fresh rig (the Animator's stand under it = identity)
	local function chargeFrame(
		chain: FloorGuard.Chain,
		pose: PoseMath.Pose,
		w: number,
		chargeW: number
	): { [string]: FakeJoint }
		local joints = fakeRig()
		JointWriter.writeJoints(
			{ joints = joints, written = {}, animBase = {} },
			{ pose = pose, w = w, floor = chain, floorW = 0, chargeW = chargeW, chargeClear = CLEAR },
			1e-3
		)
		return joints
	end

	test(
		"A-247 row 8: the standing charge's soles >= rest - SwingClear at charge 0 / 0.5 / 1.0 x 30 / 60 / 144 (Root raise only)",
		function()
			local chain = t062Chain()
			local want = chain.rest - CLEAR
			local fails = {}
			local mutLow = math.huge
			for _, fps in { 30, 60, 144 } do
				local dt = 1 / fps
				local chargeTime = Config.Jump.ChargeTime
				local n = math.ceil((chargeTime + 0.2) * fps)
				local lastRoot: number? = nil
				local worstRootStep = 0
				local marks: { [number]: number } = {}
				for i = 0, n do
					local t = i * dt
					local charge = math.clamp(t / chargeTime, 0, 1)
					local k = PoseMath.ease("QuadOut", t / ANIM.PlayerHoldBlendIn)
					local pose = standingCharge(charge)
					local cw = FloorGuard.weight(true, false, 0) -- in the charge hold, grounded: 1
					local g = chargeFrame(chain, pose, k, cw)
					local bare = chargeFrame(chain, pose, k, 0)
					local low = FloorGuard.lowest(chain, written(g))
					if low < want - 1e-6 then
						table.insert(
							fails,
							`{fps} fps t {string.format("%.3f", t)}: sole {low - chain.rest} vs rest`
						)
					end
					-- a Root raise only: every other joint bit-identical to the unguarded write, the Root moved straight up
					for _, name in PoseMath.Joints do
						if name ~= "Root" and g[name].Transform ~= bare[name].Transform then
							table.insert(fails, `{fps} fps: {name} changed by the guard`)
						end
					end
					local d = g.Root.Transform.Position - bare.Root.Transform.Position
					if math.abs(d.X) > 1e-6 or math.abs(d.Z) > 1e-6 or d.Y < -1e-9 then
						table.insert(fails, `{fps} fps: the Root moved {d} (raise only)`)
					end
					local rootY = g.Root.Transform.Position.Y
					if lastRoot then
						worstRootStep = math.max(worstRootStep, math.abs(rootY - lastRoot))
					end
					lastRoot = rootY
					for _, c in { 0, 0.5, 1 } do
						if marks[c] == nil and charge >= c and k >= 1 then
							marks[c] = low - chain.rest
						end
					end
					mutLow = math.min(mutLow, FloorGuard.lowest(chain, written(bare)) - chain.rest)
				end
				for _, c in { 0, 0.5, 1 } do
					if marks[c] == nil then
						table.insert(fails, `{fps} fps: charge {c} never reached`)
					end
				end
				print(
					`[A-247 row 8] {fps} fps: soles vs rest at charge 0 / 0.5 / 1.0 = {string.format(
						"%.3f / %.3f / %.3f",
						marks[0] or 0 / 0,
						marks[0.5] or 0 / 0,
						marks[1] or 0 / 0
					)} (want >= -{CLEAR}); worst Root step {string.format("%.4f", worstRootStep)} studs/frame`
				)
			end
			expect.equal(#fails, 0, table.concat(fails, "; "))
			-- mutant: guard off (chargeW 0) -> the Dip's own sink (live -0.09 vs the rest sole)
			expect.truthy(
				mutLow < -CLEAR - 0.05,
				`guard-off mutant: sole {mutLow} vs rest should sink past -0.07`
			)
			print(`[A-247 row 8] mutant (chargeW 0): lowest sole {string.format("%.3f", mutLow)} vs rest`)
			-- the full-charge raise, at full weight, straight from FloorGuard
			local full = FloorGuard.raise(chain, transformsOf(standingCharge(1)), CLEAR)
			local fullBare = FloorGuard.raise(chain, transformsOf(standingCharge(1)))
			expect.near(fullBare - full, CLEAR, 1e-9, "clear lowers the want by SwingClear")
			print(`[A-247 row 8] full-charge Root raise {string.format("%.3f", full)} studs`)
		end
	)

	test(
		"A-247 row 9: the blend out of the charge (chargeFade, chargeTo): soles up, no Root pop at the end",
		function()
			local chain = t062Chain()
			local want = chain.rest - CLEAR
			local dip = standingCharge(1)
			local POSES = ANIM.Poses
			-- the holds a grounded charge can end into (the Animator's stand = identity; Ready / Stance as the grounded holds
			-- write them)
			local ends: { [string]: PoseMath.Pose } = {
				stand = {},
				Ready = PoseMath.footPlant(PoseMath.expand(POSES.Ready)),
				Stance = PoseMath.footPlant(PoseMath.expand(POSES.Stance)),
			}
			-- one blend-out frame: BodyAnimator's lerpLayer = a per-joint CFrame lerp from the dip to the next hold at k, then
			-- the writer's guard step: FloorGuard.raise at want min(rest, the next hold's own sole) - CLEAR (chargeTo), times
			-- the weight, on the Root only (`own` false = want rest - CLEAR, the mutant)
			local function frame(
				to: PoseMath.Pose,
				k: number,
				cw: number,
				own: boolean?
			): { [string]: FakeJoint }
				local a, b = transformsOf(dip), transformsOf(to)
				local joints = fakeRig()
				for _, name in LEG_JOINTS do
					joints[name].Transform = a[name]:Lerp(b[name], k)
				end
				local drop = CLEAR
					+ (if own == false then 0 else math.max(0, chain.rest - FloorGuard.lowest(chain, b)))
				local e = FloorGuard.raise(chain, written(joints), drop) * cw
				joints.Root.Transform = FloorGuard.lift(chain, joints.Root.Transform, e)
				return joints
			end
			-- the blend out over BlendOut (QuadOut), the guard on while k < 1 (BodyAnimator clears chargeFade at k >= 1),
			-- then one frame past it with the guard off
			local function blendOut(to: PoseMath.Pose, fps: number, own: boolean?)
				local dt = 1 / fps
				local n = math.ceil(ANIM.BlendOut * fps)
				local low, mLow, worstStep, mStep, pop = math.huge, math.huge, 0, 0, 0
				local lastRoot = frame(to, 0, 1, own).Root.Transform.Position.Y
				local mLast = lastRoot
				for i = 1, n + 1 do
					local k = PoseMath.ease("QuadOut", math.min(1, i * dt / ANIM.BlendOut))
					local fading = k < 1
					local g = frame(to, k, FloorGuard.weight(fading, false, 0), own)
					local m = frame(to, k, 0)
					if fading then
						low = math.min(low, FloorGuard.lowest(chain, written(g)))
					end
					mLow = math.min(mLow, FloorGuard.lowest(chain, written(m)))
					local y, my = g.Root.Transform.Position.Y, m.Root.Transform.Position.Y
					worstStep = math.max(worstStep, math.abs(y - lastRoot))
					mStep = math.max(mStep, math.abs(my - mLast))
					if not fading then
						-- the drop on the guard's last frame beyond what the unguarded blend itself moved
						pop = math.max(pop, (lastRoot - y) - math.max(0, mLast - my))
					end
					lastRoot, mLast = y, my
				end
				return low, mLow, worstStep, mStep, pop
			end
			local stancePop = 0
			for endName, to in ends do
				local own = math.min(0, FloorGuard.lowest(chain, transformsOf(to)) - chain.rest)
				for _, fps in { 30, 60, 144 } do
					local low, mLow, worstStep, mStep, pop = blendOut(to, fps)
					if endName == "Stance" then
						stancePop = math.max(stancePop, pop)
					end
					if fps == 60 then
						print(
							`[A-247 row 9] -> {endName} 60 fps: its own sole {string.format("%.3f", own)}; lowest sole {string.format(
								"%.3f",
								low - chain.rest
							)} vs rest (guard off in the blend: {string.format(
								"%.3f",
								mLow - chain.rest
							)}); worst Root step {string.format("%.4f", worstStep)} (guard off {string.format(
								"%.4f",
								mStep
							)}); drop at the guard's end {string.format("%.4f", pop)}`
						)
					end
					-- the soles go no lower than min(rest, the next hold's own) - CLEAR (Stance sinks its own, pre-existing)
					expect.truthy(
						low >= chain.rest + own - CLEAR - 1e-6,
						`-> {endName} {fps} fps: blend-out sole {low - chain.rest} vs rest (own {own})`
					)
					expect.truthy(
						pop <= 1e-6,
						`-> {endName} {fps} fps: the guard's end drops the Root {pop} in a frame`
					)
					if endName == "stand" then
						expect.truthy(
							mLow < want - 0.05,
							`mutant (guard off in the blend-out): sole {mLow - chain.rest}`
						)
					end
				end
			end
			-- mutant: the blend-out's want = rest - CLEAR (no chargeTo) -> Stance drops ~its whole sink in one frame at the end
			local _, _, _, _, cutPop = blendOut(ends.Stance, 60, false)
			local need = FloorGuard.raise(chain, transformsOf(ends.Stance), CLEAR)
			expect.truthy(
				cutPop > 0.8 * need and need > 0.05,
				`no-chargeTo mutant: Stance pop {cutPop} (need {need})`
			)
			print(
				`[A-247 row 9] mutant (no chargeTo) -> Stance 60 fps: Root drop {string.format("%.4f", cutPop)} in one frame (with it {string.format(
					"%.4f",
					stancePop
				)})`
			)
			-- the writer itself: the dip at w 1 with chargeTo = Stance puts the lowest sole on min(rest, Stance's own) - CLEAR
			local joints = fakeRig()
			JointWriter.writeJoints({ joints = joints, written = {}, animBase = {} }, {
				pose = dip,
				w = 1,
				floor = chain,
				floorW = 0,
				chargeW = 1,
				chargeClear = CLEAR,
				chargeTo = ends.Stance,
			}, 1e-3)
			-- (raise only: the dip's own lowest sole if that is already above the line)
			local stanceOwn = FloorGuard.lowest(chain, transformsOf(ends.Stance))
			local line = math.min(chain.rest, stanceOwn) - CLEAR
			expect.near(
				FloorGuard.lowest(chain, written(joints)),
				math.max(line, FloorGuard.lowest(chain, transformsOf(dip))),
				1e-6,
				"writer: chargeTo's line"
			)
			-- and with chargeTo = the stand (own = rest), the line is rest - CLEAR
			local s2 = fakeRig()
			JointWriter.writeJoints({ joints = s2, written = {}, animBase = {} }, {
				pose = dip,
				w = 1,
				floor = chain,
				floorW = 0,
				chargeW = 1,
				chargeClear = CLEAR,
				chargeTo = {},
			}, 1e-3)
			expect.near(
				FloorGuard.lowest(chain, written(s2)),
				want,
				1e-6,
				"writer: chargeTo = stand -> rest - CLEAR"
			)
		end
	)

	test(
		"A-247 row 10: BodyAnimator wiring (source needles): the charge guard, its blend-out, chargeTo",
		function()
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			for _, needle in
				{
					-- on in the grounded charge hold and while the hold blends out of it
					'chargeW = FloorGuard.weight(name == "JumpCharge" or st.chargeFade == true, airborne, 0)',
					'chargeClear = Tune.get("Anim.ApproachStep.SwingClear")',
					'chargeTo = if name ~= "JumpCharge" then st.holdTarget else nil',
					-- set on the switch out of JumpCharge (before holdName moves on), cleared once the blend is done
					'st.chargeFade = if st.holdName == "JumpCharge" and name ~= "JumpCharge" then true else nil',
					"st.chargeFade = nil -- A-247: the blend out of the charge is done",
				}
			do
				expect.truthy(string.find(src, needle, 1, true) ~= nil, `BodyAnimator needle: {needle}`)
			end
			local setAt = string.find(src, "st.chargeFade = if st.holdName", 1, true) :: number
			local nameAt = string.find(src, "st.holdName = name", setAt, true)
			expect.truthy(nameAt ~= nil, "chargeFade is set before st.holdName = name")
		end
	)
end
