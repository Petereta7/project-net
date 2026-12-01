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

	-- A-134 (Q-092): the plain-number legs against the CFrame legs (run({ legsReference = true })), same process, the
	-- whole chain at 30 / 60 / 144 fps: every footPlant call within 1e-4 deg; every legIK call whose CFrame solve converges
	-- (stops on its 1e-5-stud miss) lands within 2e-5 stud too and within 0.005 deg (the 1e-5 stop leaves ~3e-4 deg of
	-- slack per joint, more on a near-straight leg: 1e-4 is below the solver's own precision, Q-092); the leg joints move as smoothly (largest per-frame change no bigger + 1e-3,
	-- mean within 1 %); every written CFrame within 0.05 (an unconverged legIK end point moves by up to a few degrees,
	-- as the CFrame solve's own does under a 1e-7-stud nudge, Q-092).
	test(
		"A-134: the plain-number legs track the CFrame legs through the whole chain at 30 / 60 / 144 fps",
		function()
			local PoseRefLegs = require("./PoseRefLegs")
			local function legJumps(r: any): (number, number)
				local worst, sum, count = 0, 0, 0
				for f = 2, #r.written do
					for c, joints in r.written[f] do
						for name, cf in joints do
							local prev = r.written[f - 1][c][name]
							if
								prev
								and (
									string.find(name, "Hip")
									or string.find(name, "Knee")
									or string.find(name, "Ankle")
								)
							then
								local a, b = { cf:GetComponents() }, { prev:GetComponents() }
								local d = 0
								for k = 4, 12 do
									d = math.max(d, math.abs(a[k] - b[k]))
								end
								worst = math.max(worst, d)
								sum += d
								count += 1
							end
						end
					end
				end
				return worst, sum / count
			end
			for _, fps in { 30, 60, 144 } do
				local worstPlant, worstIK, worstMiss, nIK, nConv = 0, 0, 0, 0, 0
				local undo = PoseBench.wrapPoseMath(function(name, fn)
					if name == "legIK" then
						return function(side, rot, hip, knee, thigh, shin, target)
							local a1, a2, a3 = fn(side, rot, hip, knee, thigh, shin, target)
							local r1, r2, r3 = PoseRefLegs.legIK(side, rot, hip, knee, thigh, shin, target)
							local at = PoseRefLegs.legVector(
								side,
								rot,
								{ pitch = r1, roll = r2, yaw = hip.yaw },
								{ pitch = r3 },
								thigh,
								shin
							)
							nIK += 1
							if (target - at).Magnitude < 1e-5 then
								nConv += 1
								worstIK =
									math.max(worstIK, math.abs(a1 - r1), math.abs(a2 - r2), math.abs(a3 - r3))
								local got = PoseRefLegs.legVector(
									side,
									rot,
									{ pitch = a1, roll = a2, yaw = hip.yaw },
									{ pitch = a3 },
									thigh,
									shin
								)
								worstMiss = math.max(worstMiss, (target - got).Magnitude)
							end
							return a1, a2, a3
						end
					elseif name == "footPlant" then
						return function(pose, keep)
							local a = fn(pose, keep)
							local r = PoseRefLegs.footPlant(pose, keep)
							for _, k in { "LeftAnkle", "RightAnkle" } do
								worstPlant = math.max(
									worstPlant,
									math.abs((a[k].pitch or 0) - (r[k].pitch or 0)),
									math.abs((a[k].roll or 0) - (r[k].roll or 0))
								)
							end
							return a
						end
					end
					return fn
				end)
				local new = PoseBench.run({ chars = 4, frames = 150, fps = fps, keepWritten = true })
				undo()
				local ref = PoseBench.run({
					chars = 4,
					frames = 150,
					fps = fps,
					keepWritten = true,
					legsReference = true,
				})
				expect.truthy(nIK > 100 and nConv > 50, `{fps} fps: legIK calls {nIK}, converged {nConv}`)
				expect.truthy(worstPlant <= 1e-4, `{fps} fps: footPlant worst {worstPlant} deg`)
				expect.truthy(worstIK <= 0.005, `{fps} fps: converged legIK worst {worstIK} deg`)
				expect.truthy(worstMiss <= 2e-5, `{fps} fps: converged legIK worst miss {worstMiss} stud`)
				local nw, nm = legJumps(new)
				local rw, rm = legJumps(ref)
				expect.truthy(nw <= rw + 1e-3, `{fps} fps: largest leg step {nw} vs {rw}`)
				expect.truthy(math.abs(nm - rm) <= 0.01 * rm, `{fps} fps: mean leg step {nm} vs {rm}`)
				local d, where = PoseBench.maxDiff(new.written :: any, ref.written :: any)
				expect.truthy(d <= 0.05, `{fps} fps: written maxDiff {d} at {where}`)
			end
			-- the reference really swaps the four leg functions, and puts PoseMath back afterwards
			local saved = { PoseMath.footPlant, PoseMath.legVector, PoseMath.legIK, PoseMath.footSpacing }
			local seen = false
			PoseBench.run({
				chars = 1,
				frames = 1,
				fps = 60,
				legsReference = true,
				frameHook = function()
					seen = PoseMath.footPlant == PoseRefLegs.footPlant
						and PoseMath.legVector == PoseRefLegs.legVector
						and PoseMath.legIK == PoseRefLegs.legIK
						and PoseMath.footSpacing == PoseRefLegs.footSpacing
				end,
			})
			expect.truthy(seen, "legsReference swaps footPlant / legVector / legIK / footSpacing")
			expect.truthy(
				PoseMath.footPlant == saved[1]
					and PoseMath.legVector == saved[2]
					and PoseMath.legIK == saved[3]
					and PoseMath.footSpacing == saved[4],
				"PoseMath restored"
			)
		end
	)
end
