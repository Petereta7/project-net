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

local JointWriter = require("../src/shared/JointWriter")
local FloorGuard = require("../src/shared/FloorGuard")
local PoseMath = require("../src/shared/PoseMath")
local RigFK = require("./RigFK")
local RunCycle = require("../src/shared/RunCycle")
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
end
