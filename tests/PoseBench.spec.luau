--!strict
-- T-139 suspect 1, step 1 (Coder A): tests/PoseBench, the offline mirror of BodyAnimator.stepCharacter's pure PoseMath
-- chain that tools/pose_bench measures. Step 2 (pooling) has to reproduce its written CFrames exactly.
-- Rows: deterministic (two runs write the same CFrames, maxDiff 0, same digest); the script reaches every segment,
-- every one-shot and every stage of the chain (shuffle IK, breath, flight drift, foot plant, clamp, look, sprint lean);
-- wrapping PoseMath is transparent (same digest) and undo restores the functions. Mutation: a 1e-6 degree change in
-- lerpJoint is caught by maxDiff with its frame / char / joint; a missing joint write counts as math.huge.
local PoseBench = require("./PoseBench")
local PoseMath = require("../src/shared/PoseMath")
local ServerBench = require("./ServerBench")
local expect = require("./expect")

local OPTS = { chars = 4, frames = 150, fps = 60, keepWritten = true }

return function(test)
	test("two runs write the same CFrames (maxDiff 0, same digest)", function()
		local a = PoseBench.run(OPTS)
		local b = PoseBench.run(OPTS)
		local d, where = PoseBench.maxDiff(a.written :: any, b.written :: any)
		expect.equal(d, 0, where or "")
		expect.equal(a.digest, b.digest, "digest")
		expect.truthy(a.digest ~= 0, "digest is not empty")
	end)

	test("the script reaches every segment, every one-shot and every stage of the chain", function()
		local b = ServerBench.new()
		local undo = PoseBench.wrapPoseMath(function(name, fn)
			return ServerBench.wrap(b, name, fn)
		end)
		local r = PoseBench.run({ chars = 4, frames = 150, fps = 60 })
		undo()
		for _, seg in PoseBench.SEGMENTS do
			expect.truthy((r.segments[seg.name] or 0) > 0, "segment " .. seg.name)
			local shot = seg.shot or seg.additive
			if shot then
				expect.truthy((r.shots[shot] or 0) > 0, "one-shot " .. shot)
			end
		end
		for _, name in
			{
				"lerpPose",
				"addRaw",
				"add",
				"scale",
				"sampleKeys",
				"footPlant",
				"clampPose",
				"lookAt",
				"flightPose",
				"flightDrift",
				"dipPose",
				"footSpacing",
				"shuffleFeetStep",
				"shuffle",
				"legIK",
				"idleBreathLayer",
				"toCFrame",
			}
		do
			local row = b.rows[name]
			expect.truthy(row ~= nil and row.n > 0, "stage " .. name)
		end
	end)

	test("wrapping PoseMath is transparent and undo restores every function", function()
		local before: { [string]: any } = {}
		for _, name in PoseBench.WRAPPED do
			before[name] = (PoseMath :: any)[name]
		end
		local plain = PoseBench.run({ chars = 4, frames = 120, fps = 60 })
		local b = ServerBench.new()
		local undo = PoseBench.wrapPoseMath(function(name, fn)
			return ServerBench.wrap(b, name, fn)
		end)
		expect.truthy((PoseMath :: any).legIK ~= before.legIK, "wrapped while on")
		local wrapped = PoseBench.run({ chars = 4, frames = 120, fps = 60 })
		undo()
		expect.equal(wrapped.digest, plain.digest, "digest")
		for _, name in PoseBench.WRAPPED do
			expect.equal((PoseMath :: any)[name], before[name], "restored " .. name)
		end
	end)

	test(
		"mutation: a 1e-6 degree lerpJoint change is caught with its place; a missing write is math.huge",
		function()
			local ref = PoseBench.run({ chars = 4, frames = 120, fps = 60, keepWritten = true })
			local undo = PoseBench.wrapPoseMath(function(name, fn)
				if name ~= "lerpJoint" then
					return fn
				end
				return function(...)
					local j = fn(...)
					if j.pitch then
						j.pitch += 1e-6
					end
					return j
				end
			end)
			local mutated = PoseBench.run({ chars = 4, frames = 120, fps = 60, keepWritten = true })
			undo()
			local d, where = PoseBench.maxDiff(ref.written :: any, mutated.written :: any)
			expect.truthy(d > 0 and d < 1e-3, `caught a small change (d = {d})`)
			expect.truthy(where ~= nil, "names the place")

			local copy = PoseBench.run({ chars = 4, frames = 120, fps = 60, keepWritten = true })
			local w = copy.written :: any
			w[60][2].LeftKnee = nil
			local d2, where2 = PoseBench.maxDiff(ref.written :: any, w)
			expect.equal(d2, math.huge, "missing write")
			expect.equal(where2, "frame 60 char 2 LeftKnee")
		end
	)

	-- T-139 step 2 (b) / (c), R-177: the pose path after the clamp sharing, the one-pass add, the hold-blend memo and the
	-- dropped Neck clone writes exactly what the pre-(b)/(c) chain writes (tests/PoseRefT139's clampPose / add /
	-- lerpJoint, plain lerpPose, the Neck clone), compared in the same process: maxDiff 0 on every written CFrame at 30 /
	-- 60 / 144 fps. No pinned numbers: Lune's Windows and Linux builds round the digest differently (~1e-9, R-177), so a
	-- pin only holds on the OS it was measured on.
	test(
		"T-139 step 2: the new chain writes the reference chain's CFrames (maxDiff 0) at 30 / 60 / 144 fps",
		function()
			for _, fps in { 30, 60, 144 } do
				local o = { chars = 4, frames = 150, fps = fps, keepWritten = true }
				local new = PoseBench.run(o)
				local ref = PoseBench.run({
					chars = 4,
					frames = 150,
					fps = fps,
					keepWritten = true,
					reference = true,
				})
				local d, where = PoseBench.maxDiff(new.written :: any, ref.written :: any)
				expect.equal(d, 0, `{fps} fps: first difference at {where}`)
				expect.equal(
					string.format("%.17g", new.digest),
					string.format("%.17g", ref.digest),
					`{fps} fps digest`
				)
			end
			-- the reference really runs the old functions, and puts PoseMath back afterwards
			local clampPose, add, lerpJoint = PoseMath.clampPose, PoseMath.add, PoseMath.lerpJoint
			local seen = false
			PoseBench.run({
				chars = 1,
				frames = 1,
				fps = 60,
				reference = true,
				frameHook = function()
					seen = PoseMath.clampPose ~= clampPose
						and PoseMath.add ~= add
						and PoseMath.lerpJoint ~= lerpJoint
				end,
			})
			expect.truthy(seen, "reference run swaps clampPose / add / lerpJoint")
			expect.truthy(
				PoseMath.clampPose == clampPose and PoseMath.add == add and PoseMath.lerpJoint == lerpJoint,
				"PoseMath restored"
			)
		end
	)
end
