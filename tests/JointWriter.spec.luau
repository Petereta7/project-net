--!strict
-- T-159 item 1 (Avatar Joint Upgrade audit): BodyAnimator's pose writer (JointWriter) runs on both joint classes.
-- Fake rigs (duck-typed IsA / Transform / Parent / C0 / Attachment0, no Instance) of Motor6D and of
-- AnimationConstraint joints get the same layers frame by frame, with an Animator writing its own pose in between;
-- every joint must end with the same Transform and the same transformBase trace on both rigs. Mutation: the pre-AJU
-- Motor6D-only check (_motorOnlyForTests) leaves the AnimationConstraint rig unposed, and the row sees it.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local JointWriter = require("../src/shared/JointWriter")
local PoseMath = require("../src/shared/PoseMath")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local POSES = Config.Anim.Poses
local EPS = 1e-6
local WRITE_EPSILON = 1e-3 -- BodyAnimator's

type FakeJoint = {
	ClassName: string,
	Name: string,
	Transform: CFrame,
	Parent: any,
	C0: CFrame?,
	Attachment0: { CFrame: CFrame }?,
	IsA: (self: FakeJoint, class: string) -> boolean,
}

local function isA(self: FakeJoint, class: string): boolean
	return self.ClassName == class
end

-- The parent-side frame both classes share for joint `name` (C0 / Attachment0.CFrame).
local function frameOf(i: number): CFrame
	return CFrame.new(0.1 * i, 0.5 - 0.05 * i, 0.02 * i) * CFrame.Angles(0, math.rad(3 * i), 0)
end

local function fakeJoint(class: string, name: string, i: number, withAttachment: boolean?): FakeJoint
	local j: FakeJoint = {
		ClassName = class,
		Name = name,
		Transform = CFrame.identity,
		Parent = true,
		C0 = nil,
		Attachment0 = nil,
		IsA = isA,
	}
	if class == "Motor6D" then
		j.C0 = frameOf(i)
	elseif class == "AnimationConstraint" and withAttachment ~= false then
		j.Attachment0 = { CFrame = frameOf(i) }
	end
	return j
end

-- A character whose every PoseMath joint is a `class` (FindFirstChild(name, true) as Roblox's recursive find).
local function fakeRig(class: string)
	local byName: { [string]: FakeJoint } = {}
	for i, name in PoseMath.Joints do
		byName[name] = fakeJoint(class, name, i)
	end
	return {
		byName = byName,
		FindFirstChild = function(_self, name: string, recursive: boolean?): FakeJoint?
			assert(recursive == true, "BodyAnimator looks joints up recursively (they sit in the limb parts)")
			return byName[name]
		end,
	}
end

local function count(t: { [string]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

local function cfNear(a: CFrame, b: CFrame, eps: number): boolean
	if (a.Position - b.Position).Magnitude > eps then
		return false
	end
	return (a.XVector - b.XVector).Magnitude <= eps
		and (a.YVector - b.YVector).Magnitude <= eps
		and (a.ZVector - b.ZVector).Magnitude <= eps
end

-- The frames both rigs get: hold blends in, a sprint-lean add, the block lean's Root pre-multiply, the A-154 leg
-- weight, a blend-out to 0 (the identity write), and the Animator's own pose written before us on some frames.
type Frame = { layer: JointWriter.Layer, anim: CFrame? }
local function frames(): { Frame }
	local out: { Frame } = {}
	local lean = { Waist = { pitch = 6 }, Neck = { pitch = -4 } }
	local rootPre = TouchMath.blockLeanRootPre(frameOf(1), 1)
	for f = 0, 40 do
		local w = if f <= 10 then f / 10 elseif f <= 30 then 1 else math.max(0, 1 - (f - 30) / 6)
		local pose = if f < 20 then POSES.Ready else POSES.SetExtend
		local layer: JointWriter.Layer = {
			pose = pose,
			w = w,
			legW = if f >= 12 and f < 24 then 1 else nil,
			add = if f >= 5 and f < 25 then lean else nil,
			rootPre = if f >= 15 and f < 28 then rootPre else nil,
		}
		local anim = if f % 3 == 1 then CFrame.Angles(math.rad(f), 0, 0) else nil
		table.insert(out, { layer = layer, anim = anim })
	end
	return out
end

-- Runs the frames on `rig`; returns the per-frame Transforms and transformBase traces, and how many joints the
-- writer ever moved (Transform after the write differs from before it).
local function run(rig): ({ { [string]: CFrame } }, { { [string]: string } }, number)
	local st: JointWriter.WriteState = { joints = JointWriter.findJoints(rig), written = {}, animBase = {} }
	local transforms: { { [string]: CFrame } } = {}
	local traces: { { [string]: string } } = {}
	local posed: { [string]: boolean } = {}
	for _, fr in frames() do
		if fr.anim then
			for _, j in rig.byName do
				j.Transform = fr.anim :: CFrame -- the Animator writes before PreSimulation
			end
		end
		local before = {}
		for name, j in rig.byName do
			before[name] = j.Transform
		end
		local trace = {}
		JointWriter.writeJoints(st, fr.layer, WRITE_EPSILON, trace)
		local snap = {}
		for name, j in rig.byName do
			snap[name] = j.Transform
			if not cfNear(j.Transform, before[name], 1e-4) then
				posed[name] = true -- the writer moved this joint this frame
			end
		end
		table.insert(transforms, snap)
		table.insert(traces, trace)
	end
	return transforms, traces, count(posed)
end

return function(test)
	test(
		"findJoints takes all 15 joints of a Motor6D rig and of an AnimationConstraint (AJU) rig; a Weld rig none",
		function()
			local n = #PoseMath.Joints
			expect.equal(n, 15)
			expect.equal(count(JointWriter.findJoints(fakeRig("Motor6D"))), n)
			expect.equal(count(JointWriter.findJoints(fakeRig("AnimationConstraint"))), n)
			expect.equal(
				count(JointWriter.findJoints(fakeRig("Weld"))),
				0,
				"a non-joint class is never driven"
			)
			-- a mixed rig (half migrated): every joint of either class
			local rig = fakeRig("Motor6D")
			for i, name in PoseMath.Joints do
				if i % 2 == 0 then
					rig.byName[name] = fakeJoint("AnimationConstraint", name, i)
				end
			end
			expect.equal(count(JointWriter.findJoints(rig)), n)
			expect.truthy(not JointWriter.isJoint(nil))
		end
	)

	test(
		"parentFrame: Motor6D C0 = AnimationConstraint Attachment0.CFrame; the block lean's Root pre is the same",
		function()
			for i, name in PoseMath.Joints do
				local m = JointWriter.parentFrame(fakeJoint("Motor6D", name, i))
				local a = JointWriter.parentFrame(fakeJoint("AnimationConstraint", name, i))
				expect.truthy(m ~= nil and a ~= nil and cfNear(m, a, EPS), name)
			end
			expect.truthy(
				JointWriter.parentFrame(fakeJoint("AnimationConstraint", "Root", 1, false)) == nil,
				"no Attachment0"
			)
			expect.truthy(JointWriter.parentFrame(fakeJoint("Weld", "Root", 1)) == nil)
			expect.truthy(JointWriter.parentFrame(nil) == nil)
			for _, side in { -1, 1 } do
				local m = TouchMath.blockLeanRootPre(
					JointWriter.parentFrame(fakeJoint("Motor6D", "Root", 1)) :: CFrame,
					side
				)
				local a = TouchMath.blockLeanRootPre(
					JointWriter.parentFrame(fakeJoint("AnimationConstraint", "Root", 1)) :: CFrame,
					side
				)
				expect.truthy(m ~= nil and a ~= nil and cfNear(m :: CFrame, a :: CFrame, EPS), `side {side}`)
			end
		end
	)

	test(
		"the pose writer gives both joint classes the same Transform and trace every frame (41 frames, 15 joints)",
		function()
			local tm, trm, posedM = run(fakeRig("Motor6D"))
			local ta, tra, posedA = run(fakeRig("AnimationConstraint"))
			expect.equal(#tm, #ta)
			expect.equal(posedM, 15, "every Motor6D joint posed")
			expect.equal(posedA, 15, "every AnimationConstraint joint posed")
			local modes: { [string]: number } = {}
			for f = 1, #tm do
				for _, name in PoseMath.Joints do
					expect.truthy(cfNear(tm[f][name], ta[f][name], EPS), `frame {f} {name}: same Transform`)
					expect.equal(trm[f][name], tra[f][name], `frame {f} {name}: same transformBase mode`)
					local mode = trm[f][name]
					if mode then
						modes[mode] = (modes[mode] or 0) + 1
					end
				end
			end
			-- the frames reach more than one transformBase branch (blend over the Animator and over our own write)
			expect.truthy(count(modes) >= 2, "transformBase modes seen: " .. count(modes))
		end
	)

	test(
		"mutation: the pre-AJU Motor6D-only check leaves the AnimationConstraint rig unposed, and the rows see it",
		function()
			local was = JointWriter._motorOnlyForTests(true)
			local ok, err = pcall(function()
				expect.equal(count(JointWriter.findJoints(fakeRig("AnimationConstraint"))), 0)
				local _, _, posedA = run(fakeRig("AnimationConstraint"))
				local _, _, posedM = run(fakeRig("Motor6D"))
				expect.equal(posedA, 0, "mutated: no AnimationConstraint joint posed")
				expect.equal(posedM, 15, "mutated: Motor6D still posed")
			end)
			JointWriter._motorOnlyForTests(was)
			assert(ok, err)
			expect.equal(count(JointWriter.findJoints(fakeRig("AnimationConstraint"))), 15, "restored")
		end
	)

	test(
		"BodyAnimator finds, frames and writes joints only through JointWriter (no Motor6D-only path left)",
		function()
			local anim = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			expect.truthy(string.find(anim, "JointWriter.findJoints(character)", 1, true) ~= nil)
			expect.truthy(string.find(anim, "JointWriter.parentFrame(joint)", 1, true) ~= nil)
			expect.truthy(
				string.find(anim, "JointWriter.writeJoints(st, layer, WRITE_EPSILON, trace)", 1, true) ~= nil
			)
			local files = 0
			local function walk(dir: string)
				for _, entry in fs.readDir(dir) do
					local full = dir .. "/" .. entry
					if fs.isDir(full) then
						walk(full)
					elseif entry ~= "JointWriter.luau" and string.sub(entry, -5) == ".luau" then
						files += 1
						local src = fs.readFile(full)
						expect.truthy(
							string.find(src, 'IsA("Motor6D")', 1, true) == nil,
							full .. ": Motor6D-only IsA"
						)
						expect.truthy(
							string.find(src, 'OfClass("Motor6D")', 1, true) == nil,
							full .. ": Motor6D-only find"
						)
						expect.truthy(string.find(src, "%.C[01]%s*=[^=]") == nil, full .. ": C0 / C1 write")
					end
				end
			end
			walk("src")
			expect.truthy(files > 50, "scanned " .. files .. " src files")
		end
	)
end
