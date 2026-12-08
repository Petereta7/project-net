--!strict
-- PoseMath (T-044): pose maths, §8 joint clamps, §9 stagger, §11 layers, Config.Anim pose sanity.

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local Tune = require("../src/shared/Tune")
local RigFK = require("./RigFK")
local expect = require("./expect")

local function dirOf(cf: CFrame, v: Vector3): Vector3
	return cf:VectorToWorldSpace(v)
end

-- A-068: a dive key played inside the kick-hip window (KickRise .. recovery start) gets the kick-hip exception, as
-- BodyAnimator clamps it; every other pose gets nil.
local function diveKick(name: string, mirror: boolean): string?
	local total = Config.Dive.Duration + Config.Dive.Recovery
	for _, k in PoseMath.diveKeys(total, Config.Anim.DivePhases) do
		if k.pose == name then
			return PoseMath.diveKickHip(k.t, total, Config.Anim.DivePhases, mirror)
		end
	end
	return nil
end

return function(test)
	-- T-195 (R-036, owed): the dive lift follows the root's real height (how far it sits below standing), so the Dive ->
	-- Idle hand-off has no 0.27-stud pop. PoseMath.rootLift doesn't exist yet (BodyAnimator's diveLift is a constant).
	-- The review's table: floor 0, standingHip 2.0, halfRoot 1.0, maxLift 0.8. Drop `pending` with the fix.
	test("R-036 rootLift: clamp(floor + standingHip + halfRoot - rootY, 0, maxLift)", function()
		local rootLift = (PoseMath :: any).rootLift
		expect.equal(type(rootLift), "function")
		for _, row in { { 2.2, 0.8 }, { 2.474, 0.526 }, { 2.9, 0.1 }, { 3.0, 0 }, { 5.0, 0 }, { 1.9, 0.8 } } do
			expect.near(rootLift(row[1], 0, 2.0, 1.0, 0.8), row[2], 1e-9, `rootY {row[1]}`)
		end
	end, { pending = "R-036" })

	test("lerpPose endpoints and midpoint (missing joint = 0, offsets too)", function()
		local a = { Waist = { pitch = -20 }, Root = { offset = Vector3.new(0, -0.4, 0) } }
		local b = { Waist = { pitch = 10, yaw = 30 }, RightKnee = { pitch = -60 } }
		local p0 = PoseMath.lerpPose(a, b, 0)
		expect.near(p0.Waist.pitch :: number, -20, 1e-9)
		expect.near(p0.Waist.yaw :: number, 0, 1e-9)
		expect.near(p0.RightKnee.pitch :: number, 0, 1e-9)
		local p1 = PoseMath.lerpPose(a, b, 1)
		expect.near(p1.Waist.pitch :: number, 10, 1e-9)
		expect.near(p1.RightKnee.pitch :: number, -60, 1e-9)
		expect.vecNear(p1.Root.offset :: Vector3, Vector3.zero, 1e-9)
		local mid = PoseMath.lerpPose(a, b, 0.5)
		expect.near(mid.Waist.pitch :: number, -5, 1e-9)
		expect.near(mid.Waist.yaw :: number, 15, 1e-9)
		expect.near(mid.RightKnee.pitch :: number, -30, 1e-9)
		expect.vecNear(mid.Root.offset :: Vector3, Vector3.new(0, -0.2, 0), 1e-9)
	end)

	test("easing: f(0) = 0 and f(1) = 1 for every curve, input clamped", function()
		for name in PoseMath.Easing do
			expect.near(PoseMath.ease(name, 0), 0, 1e-9, name)
			expect.near(PoseMath.ease(name, 1), 1, 1e-9, name)
			expect.near(PoseMath.ease(name, 2), 1, 1e-9, name .. " clamped")
		end
		expect.near(PoseMath.ease("QuadOut", 0.5), 0.75, 1e-9)
		expect.truthy(PoseMath.ease("BackOut", 0.8) > 1, "BackOut overshoots")
	end)

	test("blend: weight 0 -> base, 1 -> pose, other joints keep base", function()
		local base = { Waist = { pitch = -10 }, Neck = { pitch = 20 } }
		local pose = { Waist = { pitch = 30 } }
		expect.near(PoseMath.blend(base, pose, 0).Waist.pitch :: number, -10, 1e-9)
		expect.near(PoseMath.blend(base, pose, 1).Waist.pitch :: number, 30, 1e-9)
		expect.near(PoseMath.blend(base, pose, 0.25).Waist.pitch :: number, 0, 1e-9)
		expect.near(PoseMath.blend(base, pose, 1).Neck.pitch :: number, 20, 1e-9)
	end)

	test("add / scale", function()
		local p = PoseMath.add({ LeftElbow = { pitch = 21 } }, { LeftElbow = { pitch = -10 } }, 0.5)
		expect.near(p.LeftElbow.pitch :: number, 16, 1e-9)
		local s = PoseMath.scale({ LeftKnee = { pitch = -90 } }, 0.25)
		expect.near(s.LeftKnee.pitch :: number, -22.5, 1e-9)
	end)

	-- T-214: the clamp is the style range (PoseMath.StyleLimits); the hinges stay one-way (knee +10 -> 0, elbow -5 -> 0)
	-- and never hyperextend past it (knee -170 -> -145, elbow 175 -> 160); shoulder pitch 200 passes, 250 -> 220.
	test(
		"§8 / T-214 clamps: knee +10 -> 0, elbow -5 -> 0, shoulder pitch 250 -> 220 (style range)",
		function()
			local knee, hitK = PoseMath.clampJoint("LeftKnee", { pitch = 10 })
			expect.equal(knee.pitch, 0)
			expect.truthy(hitK, "knee clamped")
			local elbow = PoseMath.clampJoint("RightElbow", { pitch = -5 })
			expect.equal(elbow.pitch, 0)
			expect.equal(PoseMath.clampJoint("LeftKnee", { pitch = -170 }).pitch, -145)
			expect.equal(PoseMath.clampJoint("RightElbow", { pitch = 175 }).pitch, 160)
			local past, hitPast = PoseMath.clampJoint("RightShoulder", { pitch = 200 })
			expect.equal(past.pitch, 200)
			expect.truthy(not hitPast, "past the clinical 180, inside the style 220: not clamped")
			local shoulder = PoseMath.clampJoint("RightShoulder", { pitch = 250 })
			expect.equal(shoulder.pitch, 220)
			local ok, hit = PoseMath.clampJoint("LeftKnee", { pitch = -60 })
			expect.equal(ok.pitch, -60)
			expect.truthy(not hit, "in range not clamped")
			-- hinge: no twist; Root: no clamp
			expect.equal(PoseMath.clampJoint("LeftKnee", { pitch = -30, yaw = 12 }).yaw, 0)
			expect.equal(PoseMath.clampJoint("Root", { pitch = -88 }).pitch, -88)
			-- cocking exception (T-214: folded into the style range): yaw 120 passes either way, 170 -> 160 either way
			expect.equal(PoseMath.clampJoint("RightShoulder", { yaw = 120 }).yaw, 120)
			expect.equal(PoseMath.clampJoint("RightShoulder", { yaw = 120 }, true).yaw, 120)
			expect.equal(PoseMath.clampJoint("RightShoulder", { yaw = 170 }).yaw, 160)
			expect.equal(PoseMath.clampJoint("RightShoulder", { yaw = 170 }, true).yaw, 160)
			-- the dive's kick hip (A-068, -55) is inside the style hip floor (-60) too
			expect.equal(PoseMath.clampJoint("RightHip", { pitch = -55 }).pitch, -55)
			expect.equal(PoseMath.clampJoint("RightHip", { pitch = -70 }, false, "RightHip").pitch, -60)
			local _, list = PoseMath.clampPose({
				LeftKnee = { pitch = 5 },
				Neck = { pitch = 100 },
				Waist = { pitch = -10 },
			})
			expect.equal(table.concat(list, ","), "LeftKnee,Neck")
		end
	)

	test("§9 stagger: a delayed elbow trails the trunk", function()
		local keys = {
			{ t = 0, pose = { Waist = { pitch = 0 }, RightElbow = { pitch = 0 } } },
			{ t = 0.1, pose = { Waist = { pitch = -30 }, RightElbow = { pitch = 100 } } },
		}
		local p = PoseMath.sampleKeys(keys, 0.05, { Elbows = 0.04 }, "Linear")
		local trunk = (p.Waist.pitch :: number) / -30
		local elbow = (p.RightElbow.pitch :: number) / 100
		expect.near(trunk, 0.5, 1e-9, "trunk halfway")
		expect.near(elbow, 0.1, 1e-9, "elbow 0.01 s into its move")
		expect.truthy(trunk > elbow, "trunk before elbow")
		local done = PoseMath.sampleKeys(keys, 0.2, { Elbows = 0.04 }, "Linear")
		expect.near(done.RightElbow.pitch :: number, 100, 1e-9)
		local before = PoseMath.sampleKeys(keys, -1, nil, "Linear")
		expect.near(before.Waist.pitch :: number, 0, 1e-9)
	end)

	test(
		"R-021: RootOffset runs the root's hip height on its own clock; the trunk pitch keeps Root's delay",
		function()
			local keys = {
				{ t = 0, pose = { Root = { pitch = 0, offset = Vector3.new(0, -0.15, 0) } } },
				{ t = 0.1, pose = { Root = { pitch = -40, offset = Vector3.new(0, 0.85, 0) } } },
			}
			local delays = { Root = 0.03, RootOffset = 0 }
			local ends = { Root = 0.1, RootOffset = 0.1 }
			local p = PoseMath.sampleKeys(keys, 0.05, delays, "Linear", ends)
			local root = p.Root :: any
			expect.near(root.offset.Y, 0.35, 1e-6, "offset halfway at t = 0.05 (no delay)")
			-- pitch: jointTime(0.05, delay 0.03, end 0.1) = 0.02 / 0.07 x 0.1 s
			expect.near(root.pitch, -40 * (0.02 / 0.07), 1e-9, "pitch 0.02 s into its 0.07 s move")
			local start = PoseMath.sampleKeys(keys, 0.02, delays, "Linear", ends).Root :: any
			expect.near(start.pitch, 0, 1e-9, "trunk still waiting at t = 0.02")
			expect.near(start.offset.Y, 0.05, 1e-6, "hips already rising at t = 0.02")
			-- without RootOffset the offset follows the Root delay (unchanged behaviour for every other one-shot)
			local old = PoseMath.sampleKeys(keys, 0.02, { Root = 0.03 }, "Linear", { Root = 0.1 }).Root :: any
			expect.near(old.offset.Y, -0.15, 1e-6)
		end
	)

	test(
		"T-046 ends: a delayed joint still reaches the first key at its end time, then finishes with the rest",
		function()
			local keys = {
				{ t = 0, pose = { Waist = { pitch = 0 }, RightElbow = { pitch = 0 } } },
				{ t = 0.1, pose = { Waist = { pitch = -30 }, RightElbow = { pitch = 100 } } },
				{ t = 0.5, pose = { Waist = { pitch = 0 }, RightElbow = { pitch = 0 } } },
			}
			local delays, ends = { Elbows = 0.06 }, { RightElbow = 0.12 }
			local function elbow(t: number): number
				return PoseMath.sampleKeys(keys, t, delays, "Linear", ends).RightElbow.pitch :: number
			end
			expect.near(elbow(0.06), 0, 1e-9, "still at the start until the delay")
			expect.near(elbow(0.09), 50, 1e-9, "halfway through its own 0.06-0.12 window")
			expect.near(
				elbow(0.12),
				100,
				1e-9,
				"on the key at its end time (a plain delay reaches it at 0.16)"
			)
			expect.near(elbow(0.31), 50, 1e-9, "second segment squeezed into 0.12-0.5")
			expect.near(elbow(0.5), 0, 1e-9, "finishes with the timeline")
			local trunk = PoseMath.sampleKeys(keys, 0.05, delays, "Linear", ends).Waist.pitch :: number
			expect.near(trunk, -15, 1e-9, "joints without an end keep the plain timeline")
			expect.near(PoseMath.jointTime(keys, 0.2, 0.06, nil), 0.14, 1e-9, "no end = plain shift")
			expect.near(
				PoseMath.jointTime(keys, 0.2, 0.06, 0.05),
				0.14,
				1e-9,
				"end before the delay is ignored"
			)
		end
	)

	test(
		"T-046 pass 2: every delayed one-shot joint has an end inside the shot (nothing is cut off at the last key)",
		function()
			for name, def in Config.Anim.OneShots :: any do
				local keys = def.Keys
				for joint, delay in def.Delays or {} do
					local finish = def.Ends and def.Ends[joint]
					expect.truthy(finish ~= nil, `{name}.{joint} has a delay but no end`)
					expect.truthy(finish > delay, `{name}.{joint} ends after it starts`)
					expect.truthy(finish < keys[#keys].t, `{name}.{joint} ends before the last key`)
				end
			end
		end
	)

	test("T-066 dive lags: every lagged joint still starts on the first key and ends on the last", function()
		local anim = Config.Anim :: any
		local keys: { PoseMath.Key } = {}
		for i, k in PoseMath.diveKeys(0.35 + 0.8, anim.DivePhases) do
			keys[i] = { t = k.t, pose = {} }
		end
		for joint, lag in anim.DiveLags do
			expect.truthy(lag >= 0 and lag < 0.05, `Dive.{joint} lag {lag}`)
			expect.near(PoseMath.splineTime(keys, keys[1].t, lag), keys[1].t, 1e-9, `{joint} starts on time`)
			expect.near(
				PoseMath.splineTime(keys, keys[#keys].t, lag),
				keys[#keys].t,
				1e-9,
				`{joint} ends on time`
			)
		end
		expect.equal(anim.DiveLags.Root, 0, "R-021: the hips stay on the legs' clock")
		-- chest leads, arms follow, hands last
		expect.truthy(anim.DiveLags.Waist <= anim.DiveLags.Shoulders, "Waist before Shoulders")
		expect.truthy(anim.DiveLags.Shoulders <= anim.DiveLags.Elbows, "Shoulders before Elbows")
		expect.truthy(anim.DiveLags.Elbows <= anim.DiveLags.Wrists, "Elbows before Wrists")
	end)

	test("expand: pair names fill both sides, a side's own entry wins, typos raise", function()
		local p =
			PoseMath.expand({ Hips = { pitch = 56 }, LeftHip = { pitch = 62 }, Waist = { pitch = -18 } })
		expect.equal(p.LeftHip.pitch, 62)
		expect.equal(p.RightHip.pitch, 56)
		expect.equal(p.Waist.pitch, -18)
		expect.equal(p.Hips, nil)
		expect.throws(function()
			PoseMath.expand({ LeftKnees = { pitch = 1 } })
		end)
	end)

	test("every Config.Anim pose names only valid R15 joints and stays inside §8", function()
		local count = 0
		local deltas = { -- added, not absolute
			StanceCharge = true,
			Approach = true,
			SplitUp = true,
			SplitDown = true,
			BlockPress = true,
			Sprint = true,
		}
		for name, def in Config.Anim.Poses do
			local expanded = PoseMath.expand(def)
			for joint in expanded do
				expect.truthy(PoseMath.isJoint(joint), `{name}.{joint}`)
			end
			if not deltas[name] then
				local _, clamped = PoseMath.clampPose(expanded, name == "SpikeCocked", diveKick(name, false))
				expect.equal(#clamped, 0, `{name} clamped: {table.concat(clamped, ",")}`)
			end
			count += 1
		end
		expect.truthy(count >= 20, "poses present")
	end)

	test(
		"every one-shot key names a pose or a marker, keys sorted, Duration = last key, delays name joints",
		function()
			for name, def in Config.Anim.OneShots do
				local last = -1
				for _, k in def.Keys do
					expect.truthy(k.t > last, `{name} keys sorted`)
					last = k.t
					expect.truthy(
						string.sub(k.pose, 1, 1) == "@" or Config.Anim.Poses[k.pose] ~= nil,
						`{name} key {k.pose}`
					)
				end
				expect.near(def.Duration, last, 1e-9, `{name} Duration`)
				-- RootOffset: the Root's offset on its own clock (R-021, PoseMath.sampleKeys; T-212 part C's take-offs)
				for joint in def.Delays or {} do
					expect.truthy(
						PoseMath.isJoint(joint) or PoseMath.Pairs[joint] ~= nil or joint == "RootOffset",
						`{name} delay {joint}`
					)
				end
			end
		end
	)

	test("footPlant: pitch-only legs give the old -(Root + hip + knee) (§11 rule 1)", function()
		local p = PoseMath.footPlant({
			Root = { pitch = -10 },
			LeftHip = { pitch = 62 },
			LeftKnee = { pitch = -48 },
			RightHip = { pitch = 50 },
			RightKnee = { pitch = -42 },
		})
		expect.near(p.LeftAnkle.pitch :: number, -(-10 + 62 - 48), 1e-4)
		expect.near(p.RightAnkle.pitch :: number, -(-10 + 50 - 42), 1e-4)
		expect.equal(p.LeftAnkle.roll, nil)
	end)

	test(
		"T-046 footPlant: the planted foot is level even with hip roll / yaw (every grounded sheet pose)",
		function()
			for _, name in
				{ "Ready", "Stance", "SetReady", "BlockReady", "ReceiveContact", "Landing", "Recharge" }
			do
				local p = PoseMath.footPlant(PoseMath.expand((Config.Anim.Poses :: any)[name]))
				for _, side in { "Left", "Right" } do
					local foot = PoseMath.toCFrame("Root", p.Root or {}).Rotation
						* PoseMath.toCFrame(side .. "Hip", p[side .. "Hip"] or {})
						* PoseMath.toCFrame(side .. "Knee", p[side .. "Knee"] or {})
						* PoseMath.toCFrame(side .. "Ankle", p[side .. "Ankle"])
					local up = foot.Rotation.UpVector
					expect.near(up.Y, 1, 1e-4, `{name} {side} foot level`)
				end
			end
			-- Ready: hips roll 14 outward, so the ankles roll back inward (mirrored per side, same sign in sheet terms).
			local r = PoseMath.footPlant(PoseMath.expand(Config.Anim.Poses.Ready))
			expect.truthy((r.LeftAnkle.roll :: number) < -1, "left ankle rolls in")
			expect.near(r.LeftAnkle.roll :: number, r.RightAnkle.roll :: number, 1e-4, "mirrored")
			-- keepPitch: the receive's toe rise (sheet ankle -15) stays, the foot is level sideways.
			local e = PoseMath.footPlant(PoseMath.expand(Config.Anim.Poses.ReceiveEnd), true)
			expect.near(e.LeftAnkle.pitch :: number, -15, 1e-9, "sheet pitch kept")
			for _, side in { "Left", "Right" } do
				local foot = PoseMath.toCFrame("Root", e.Root or {}).Rotation
					* PoseMath.toCFrame(side .. "Hip", e[side .. "Hip"] or {})
					* PoseMath.toCFrame(side .. "Knee", e[side .. "Knee"] or {})
					* PoseMath.toCFrame(side .. "Ankle", e[side .. "Ankle"])
				expect.near(foot.Rotation.RightVector.Y, 0, 1e-4, `ReceiveEnd {side} foot not rolled`)
			end
			local clamped = PoseMath.clampPose(r)
			expect.near(
				clamped.LeftAnkle.roll :: number,
				r.LeftAnkle.roll :: number,
				1e-9,
				"§8 clamp keeps the ankle roll"
			)
		end
	)

	test("toCFrame sign convention in the R15 joint frame (X right, Y up, -Z forward)", function()
		local down = Vector3.new(0, -1, 0)
		-- shoulder +90 pitch: the hanging arm points forward
		expect.vecNear(
			dirOf(PoseMath.toCFrame("RightShoulder", { pitch = 90 }), down),
			Vector3.new(0, 0, -1),
			1e-6
		)
		-- knee -90: the shin points back
		expect.vecNear(
			dirOf(PoseMath.toCFrame("LeftKnee", { pitch = -90 }), down),
			Vector3.new(0, 0, 1),
			1e-6
		)
		-- Waist -30: the torso leans forward
		local up = dirOf(PoseMath.toCFrame("Waist", { pitch = -30 }), Vector3.yAxis)
		expect.truthy(up.Z < -0.49, "lean forward")
		-- roll + = outward on both sides (mirrored)
		expect.truthy(
			dirOf(PoseMath.toCFrame("RightShoulder", { roll = 90 }), down).X > 0.99,
			"right arm out"
		)
		expect.truthy(dirOf(PoseMath.toCFrame("LeftShoulder", { roll = 90 }), down).X < -0.99, "left arm out")
		-- hip yaw + = toes out on both sides (foot points -Z)
		local fwd = Vector3.new(0, 0, -1)
		expect.truthy(dirOf(PoseMath.toCFrame("RightHip", { yaw = 30 }), fwd).X > 0.49, "right toes out")
		expect.truthy(dirOf(PoseMath.toCFrame("LeftHip", { yaw = 30 }), fwd).X < -0.49, "left toes out")
		-- Root yaw + = turn left; offset applied
		expect.truthy(dirOf(PoseMath.toCFrame("Root", { yaw = 30 }), fwd).X < -0.49, "turn left")
		expect.vecNear(
			PoseMath.toCFrame("Root", { offset = Vector3.new(0, -0.4, 0) }).Position,
			Vector3.new(0, -0.4, 0),
			1e-9
		)
	end)

	test(
		"lookAt: straight ahead at eye level -> base; ball above -> look up (minus trunk lean), clamped",
		function()
			local p, y = PoseMath.lookAt(Vector3.new(0, 0, -10), 0, 0, 15, 0, 1)
			expect.near(p, 0, 1e-6)
			expect.near(y, 0, 1e-6)
			p = PoseMath.lookAt(Vector3.new(0, 10, -10), -20, 0, 15, 0, 1)
			expect.near(
				p,
				65,
				1e-6,
				"45 + 20 trunk lean -> 65 (T-214: past the clinical 55, inside the style 90)"
			)
			p = PoseMath.lookAt(Vector3.new(0, 30, -10), -20, 0, 15, 0, 1)
			expect.near(p, 90, 1e-6, "71.6 + 20 trunk lean -> clamped to the style 90")
			p = PoseMath.lookAt(Vector3.new(0, 10, -10), 0, 0, 15, 0, 0.5)
			expect.near(p, 30, 1e-6, "half way from 15 to 45")
			local _, yaw = PoseMath.lookAt(Vector3.new(-10, 0, -10), 0, 0, 0, 0, 1)
			expect.near(yaw, 45, 1e-6, "ball to the left -> yaw +45")
		end
	)

	test("validNetPose: allowlist, charge clamped, NaN -> 0", function()
		expect.equal(PoseMath.validNetPose("Stance", 0.5), "Stance")
		expect.equal(PoseMath.validNetPose("Hack", 0.5), nil)
		expect.equal(PoseMath.validNetPose(5, 0.5), nil)
		local _, c = PoseMath.validNetPose("JumpCharge", 7)
		expect.equal(c, 1)
		local _, n = PoseMath.validNetPose("JumpCharge", 0 / 0)
		expect.equal(n, 0)
		local _, m = PoseMath.validNetPose("JumpCharge", "x")
		expect.equal(m, 0)
	end)

	test("T-045 mirror: sides swap, trunk yaw / roll and Root offset X flip, twice = identity", function()
		local pose = {
			Root = { pitch = -45, yaw = 10, offset = Vector3.new(0.2, -0.8, 0) },
			Neck = { pitch = 30, roll = 5 },
			RightShoulder = { pitch = 175, roll = 8 },
			LeftKnee = { pitch = -10 },
		}
		local m = PoseMath.mirror(pose)
		expect.near(m.LeftShoulder.pitch :: number, 175, 1e-9)
		expect.near(m.LeftShoulder.roll :: number, 8, 1e-9)
		expect.equal(m.RightShoulder, nil)
		expect.near(m.RightKnee.pitch :: number, -10, 1e-9)
		expect.near(m.Root.pitch :: number, -45, 1e-9)
		expect.near(m.Root.yaw :: number, -10, 1e-9)
		expect.vecNear(m.Root.offset :: Vector3, Vector3.new(-0.2, -0.8, 0), 1e-9)
		expect.near(m.Neck.roll :: number, -5, 1e-9)
		local mm = PoseMath.mirror(m)
		expect.near(mm.Root.yaw :: number, 10, 1e-9)
		expect.near(mm.RightShoulder.pitch :: number, 175, 1e-9)
		-- the mirrored left arm is drawn as the exact mirror image of the right one (X flipped)
		local r = PoseMath.toCFrame("RightShoulder", pose.RightShoulder)
		local l = PoseMath.toCFrame("LeftShoulder", m.LeftShoulder)
		local dr = dirOf(r, -Vector3.yAxis)
		local dl = dirOf(l, -Vector3.yAxis)
		expect.vecNear(dl, Vector3.new(-dr.X, dr.Y, dr.Z), 1e-6)
	end)

	-- R-209 item 2: a limb's offset is in torso axes (toCFrame adds it with no per-side sign), so mirroring a slid
	-- shoulder flips its X: RIG_SHOULDERS N2 (forward 0.35, in 0.13, up 0.08) on the left = the same slide on the right.
	-- Mutant (limbs swapped without the flip): the X row and the FK row fail.
	test(
		"R-209 item 2 mirror: a limb offset's X flips, FK draws the mirror image, joints without one are shared",
		function()
			local ArmReach = require("../src/shared/ArmReach")
			local rig = ArmReach.T062
			local pose = {
				LeftShoulder = { pitch = 60, roll = 20, yaw = 10, offset = Vector3.new(0.13, 0.08, -0.35) },
				LeftElbow = { pitch = 15 },
				RightShoulder = { pitch = 20, offset = Vector3.new(0, 0.05, 0) },
			}
			local m = PoseMath.mirror(pose)
			expect.vecNear(
				m.RightShoulder.offset :: Vector3,
				Vector3.new(-0.13, 0.08, -0.35),
				1e-12,
				"left -> right flips X"
			)
			expect.near(m.RightShoulder.pitch :: number, 60, 1e-12)
			expect.near(m.RightShoulder.roll :: number, 20, 1e-12)
			expect.near(m.RightShoulder.yaw :: number, 10, 1e-12)
			expect.equal(m.RightElbow, pose.LeftElbow, "no offset: the joint is shared as it is")
			expect.equal(m.LeftShoulder, pose.RightShoulder, "an offset with X 0: shared too")
			expect.equal(
				pose.LeftShoulder.offset,
				Vector3.new(0.13, 0.08, -0.35),
				"the source pose is untouched"
			)
			expect.vecNear(
				PoseMath.mirror(m).LeftShoulder.offset :: Vector3,
				Vector3.new(0.13, 0.08, -0.35),
				1e-12,
				"twice = identity"
			)
			-- FK on the T062 rig: the mirrored right shoulder joint and hand are the left ones reflected across the torso's
			-- centre plane (<= 0.01: the dump's elbows differ by 1e-4).
			local function flip(v: Vector3): Vector3
				return Vector3.new(-v.X, v.Y, v.Z)
			end
			local torso = CFrame.identity
			local sl = ArmReach.shoulderPos("Left", torso, rig, pose)
			local sr = ArmReach.shoulderPos("Right", torso, rig, m)
			expect.vecNear(sr, flip(sl), 0.01, "shoulder joint")
			expect.vecNear(
				ArmReach.handPos("Right", torso, m, rig),
				flip(ArmReach.handPos("Left", torso, pose, rig)),
				0.01,
				"hand"
			)
			-- and the slide really moved the joint (in = toward the centre line, forward = -Z)
			expect.near(sr.X, 1 - 0.13, 1e-6)
			expect.near(sr.Z, -0.35, 1e-6)
		end
	)

	-- R-209 item 3: a non-Root joint's slide is bounded: clampJoint clamps the offset's length at
	-- Anim.JointOffsetMax (Tune; direction kept) and reports it like an angle clamp; Root (hip height, the dive's drop)
	-- has none. Mutants: no clamp (the 0.8 row), per-axis clamp (the direction row), Root clamped (the Root row), a
	-- constant instead of the Tune read (the override row).
	test(
		"R-209 item 3 clampJoint: a joint offset's length stops at Config.Anim.JointOffsetMax, Root is free",
		function()
			local max = Config.Anim.JointOffsetMax
			expect.near(max, 0.5, 1e-12, "the bound")
			local long = { pitch = 30, offset = Vector3.new(0.6, 0.48, 0) } -- length 0.768
			local c, hit = PoseMath.clampJoint("LeftShoulder", long)
			expect.equal(hit, true)
			expect.near((c.offset :: Vector3).Magnitude, max, 1e-9, "length at the bound")
			expect.vecNear((c.offset :: Vector3).Unit, (long.offset :: Vector3).Unit, 1e-9, "direction kept")
			expect.near(c.pitch :: number, 30, 1e-12, "angles untouched")
			-- one axis past the bound alone is clamped along its own axis
			local w = PoseMath.clampJoint("Waist", { offset = Vector3.new(0, 0, -0.9) })
			expect.vecNear(w.offset :: Vector3, Vector3.new(0, 0, -max), 1e-9)
			-- N2's slide (0.38) is inside: the joint comes back as itself
			local n2 = { pitch = 10, offset = Vector3.new(-0.13, 0.08, -0.35) }
			local same, hit2 = PoseMath.clampJoint("RightShoulder", n2)
			expect.equal(hit2, false)
			expect.equal(same, n2)
			-- Root: the dive's hip drop and more stay as authored
			local root = { offset = Vector3.new(0.3, -2.5, 0.4) }
			local r, hit3 = PoseMath.clampJoint("Root", root)
			expect.equal(hit3, false)
			expect.equal(r, root)
			-- clampPose lists the joint
			local _, list = PoseMath.clampPose({ LeftShoulder = long, Root = root })
			expect.equal(#list, 1)
			expect.equal(list[1], "LeftShoulder")
			-- the bound is read at use time through Tune (the live tuning menu)
			Tune.withOverrides({ ["Anim.JointOffsetMax"] = 0.2 }, function()
				local c2 = PoseMath.clampJoint("LeftShoulder", n2)
				expect.near((c2.offset :: Vector3).Magnitude, 0.2, 1e-6, "Tune override")
			end)
		end
	)

	test(
		"T-045 / T-106 diveKeys: §10.7c phase times, sorted, recovery fills the last RecoverTime",
		function()
			local phases = Config.Anim.DivePhases
			local total = 0.35 + 0.8 -- Dive.Duration + Dive.Recovery
			local keys = PoseMath.diveKeys(total, phases)
			local last = -1
			for _, k in keys do
				expect.truthy(k.t > last, `dive key {k.pose} sorted`)
				last = k.t
				expect.truthy(k.pose == "@from" or Config.Anim.Poses[k.pose] ~= nil, `dive key {k.pose}`)
			end
			-- T-106 §10.7c: the reference's seven keys (read -> chest-land mapped onto 0 -> Land), T-186 part C slice 2's
			-- retime (§3) and its moving hold on the contact
			local want = {
				{ "DiveLunge", 0.1 },
				{ "DivePushOff", 0.16 },
				{ "DiveKickRise", 0.2 },
				{ "DiveContact", 0.25 }, -- the hit window
				{ "DiveContactHold", 0.3 },
				{ "DiveLand", 0.34 },
				{ "DiveSlide", 0.4 },
				{ "DiveKickPeak", 0.47 },
			}
			for i, w in want do
				expect.equal(keys[i + 1].pose, w[1])
				expect.near(keys[i + 1].t, w[2], 1e-9)
			end
			expect.equal(keys[10].pose, "DiveSlideEnd")
			expect.near(keys[10].t, total - 0.4, 1e-9)
			expect.near(PoseMath.diveRecoverAt(total, phases), total - 0.4, 1e-9)
			expect.near(keys[11].t - keys[10].t, 0.1, 1e-9) -- T-186: hands under at 0.10 of the recovery (3 frames at 30)
			expect.near(keys[12].t - keys[10].t, 0.24, 1e-9) -- T-186: Push at 0.24 (4 more frames), Ready 5 after
			-- T-066: no frozen segment, every consecutive pair of keys is a different pose
			for i = 2, #keys do
				expect.truthy(keys[i].pose ~= keys[i - 1].pose, `dive keys {i - 1} / {i} differ`)
			end
			expect.near(last, total, 1e-9)
			expect.equal(keys[#keys].pose, "Ready")
			-- a dive tuned too short for the drift still gives sorted keys (recovery right after the kick peak)
			local short = PoseMath.diveKeys(0.4, phases)
			last = -1
			for _, k in short do
				expect.truthy(k.t > last, `short dive key {k.pose} sorted`)
				last = k.t
			end
			expect.truthy(last > 0.4, "short dive runs past its total")
		end
	)

	test("T-045 dive reach arm, sprint weight", function()
		expect.equal(PoseMath.diveReachLeft(nil), false)
		expect.equal(PoseMath.diveReachLeft(Vector3.new(3, 0, -5)), false)
		expect.equal(PoseMath.diveReachLeft(Vector3.new(-3, 0, -5)), true)
		expect.near(PoseMath.sprintWeight(10, 16, 24), 0, 1e-9)
		expect.near(PoseMath.sprintWeight(20, 16, 24), 0.5, 1e-9)
		expect.near(PoseMath.sprintWeight(30, 16, 24), 1, 1e-9)
		expect.near(PoseMath.sprintWeight(20, 16, 16), 1, 1e-9)
	end)

	test("T-055 breath curve: 0.7 Hz, inhale 40 %, peak at 0.4, continuous at the wrap", function()
		local hz, f = 0.7, 0.4
		local period = 1 / hz
		expect.near(PoseMath.breathCurve(0, hz, f), 0, 1e-9)
		expect.near(PoseMath.breathCurve(f * period, hz, f), 1, 1e-9)
		expect.near(PoseMath.breathCurve(period, hz, f), 0, 1e-9)
		expect.near(PoseMath.breathCurve(period * 2.4, hz, f), 1, 1e-9) -- periodic
		-- peak at 0.4 of the cycle: the maximum over a fine sweep sits there
		local best, bestP = -1, 0
		for i = 0, 1000 do
			local v = PoseMath.breathCurve(period * i / 1000, hz, f)
			if v > best then
				best, bestP = v, i / 1000
			end
		end
		expect.near(bestP, 0.4, 1e-3)
		-- continuous at the wrap (just before / after a cycle) and at the inhale -> exhale switch
		expect.near(PoseMath.breathCurve(period - 1e-6, hz, f), 0, 1e-6)
		expect.near(PoseMath.breathCurve(period + 1e-6, hz, f), 0, 1e-6)
		expect.near(PoseMath.breathCurve(f * period - 1e-6, hz, f), 1, 1e-6)
		expect.near(PoseMath.breathCurve(f * period + 1e-6, hz, f), 1, 1e-5)
		-- the huff: the exhale drops faster at its start than the inhale rises at its start
		local dt = 0.02
		local rise = PoseMath.breathCurve(dt, hz, f)
		local drop = 1 - PoseMath.breathCurve(f * period + dt, hz, f)
		expect.truthy(drop > rise * 5, "exhale starts sharper than the inhale")
		-- the curve stays in 0..1
		for i = 0, 200 do
			local v = PoseMath.breathCurve(i * 0.013, hz, f)
			expect.truthy(v >= 0 and v <= 1, "breath in 0..1")
		end
	end)

	test("T-055 breath pose: lift, head, shrug, bob and arm compensation scale with the breath", function()
		local base = PoseMath.expand({
			Root = { pitch = -15, offset = Vector3.new(0, -0.2, 0) },
			Waist = { pitch = -30 },
			Neck = { pitch = -20 },
			Shoulders = { pitch = 80, roll = 5 },
			Elbows = { pitch = 15 },
		})
		local params = {
			WaistLift = 4.5,
			NeckLift = 2,
			Shrug = 0.08,
			RootBob = 0.03,
			ShoulderComp = -3,
			ElbowComp = 4,
		}
		local zero = PoseMath.breathPose(base, 0, params)
		expect.near(zero.Waist.pitch :: number, -30, 1e-9)
		expect.vecNear(zero.Root.offset :: Vector3, Vector3.new(0, -0.2, 0), 1e-9)
		expect.equal(zero.LeftShoulder.offset, nil)
		local full = PoseMath.breathPose(base, 1, params)
		expect.near(full.Waist.pitch :: number, -25.5, 1e-9)
		expect.near(full.Neck.pitch :: number, -18, 1e-9)
		expect.vecNear(full.Root.offset :: Vector3, Vector3.new(0, -0.17, 0), 1e-9)
		expect.near(full.Root.pitch :: number, -15, 1e-9)
		for _, side in { "Left", "Right" } do
			expect.vecNear(full[side .. "Shoulder"].offset :: Vector3, Vector3.new(0, 0.08, 0), 1e-9)
			expect.near(full[side .. "Shoulder"].pitch :: number, 77, 1e-9)
			expect.near(full[side .. "Shoulder"].roll :: number, 5, 1e-9)
			expect.near(full[side .. "Elbow"].pitch :: number, 19, 1e-9)
		end
		local half = PoseMath.breathPose(base, 0.5, params)
		expect.near(half.Waist.pitch :: number, -27.75, 1e-9)
		expect.near(base.Waist.pitch :: number, -30, 1e-9) -- input untouched
	end)

	test("T-045 every dive / block pose stays inside §8 (mirrored too)", function()
		for _, name in
			{
				"DiveLunge",
				"DivePushOff",
				"DiveKickRise",
				"DiveContact",
				"DiveContactHold",
				"DiveLand",
				"DiveSlide",
				"DiveKickPeak",
				"DiveSlideEnd",
				"DiveHandsUnder",
				"DivePush",
				"BlockReady",
				"BlockLanding",
			}
		do
			local pose = PoseMath.expand(Config.Anim.Poses[name])
			local _, a = PoseMath.clampPose(pose, false, diveKick(name, false))
			local _, b = PoseMath.clampPose(PoseMath.mirror(pose), false, diveKick(name, true))
			expect.equal(#a + #b, 0, `{name} clamped`)
		end
	end)

	test(
		"R-016 takeoffShot: standing jump at the net blocks, approach or away from the net does not",
		function()
			expect.equal(PoseMath.takeoffShot(true, false), "BlockTakeoff")
			expect.equal(PoseMath.takeoffShot(true, true), "ApproachTakeoff") -- T-058
			expect.equal(PoseMath.takeoffShot(false, false), "Takeoff")
			expect.equal(PoseMath.takeoffShot(false, true), "ApproachTakeoff") -- T-058
		end
	)
	test(
		"R-061 ownResolvedBlockPress: our server-resolved Block plays BlockPress once (-3..+3 frames at the dedupe)",
		function()
			local D = Config.Anim.OwnBlockDedupe
			local me = 42
			local f = PoseMath.ownResolvedBlockPress
			-- no earlier BlockPress -> play
			expect.equal(f("Block", true, me, me, nil, 10, D), true)
			-- wrong kind / not server-resolved / not us -> never
			expect.equal(f("Spike", true, me, me, nil, 10, D), false)
			expect.equal(f("Block", nil, me, me, nil, 10, D), false)
			expect.equal(f("Block", false, me, me, nil, 10, D), false)
			expect.equal(f("Block", true, -3, me, nil, 10, D), false)
			expect.equal(f(nil, true, me, me, nil, 10, D), false)
			-- a client block that raced it: frames around the dedupe edge at 60 fps (inside = no second play)
			local frame = 1 / 60
			for k = -3, 3 do
				local last = 10 - D - k * frame
				local age = 10 - last
				local want = if k > 0 then true elseif k < 0 then false else age >= D -- k = 0: the exact edge plays
				expect.equal(f("Block", true, me, me, last, 10, D), want, `k {k} age {age}`)
			end
			-- same frame as a client BlockPress -> once only
			expect.equal(f("Block", true, me, me, 10, 10, D), false)
			-- R-199: at RTT ~0.6 s the server echo arrives 0.3 s after our press -> no second BlockPress
			expect.equal(D, 0.5, "Anim.OwnBlockDedupe = 0.5 s")
			expect.equal(f("Block", true, me, me, 10 - 0.3, 10, D), false, "echo 0.3 s after the press")
			-- mutation: the old 0.15 s dedupe plays it twice
			expect.equal(
				f("Block", true, me, me, 10 - 0.3, 10, 0.15),
				true,
				"mutation 0.15: double BlockPress"
			)
		end
	)
	test(
		"R-062 resolvedSpikeShot: a server-resolved block plays the hitter's swing once (our own only if not played)",
		function()
			local D = Config.Anim.OwnSpikeDedupe
			local me = 42
			local f = PoseMath.resolvedSpikeShot
			-- a remote hitter (player or bot) -> their Spike / Feint, whatever our own stamps say
			expect.equal(f("Spike", 7, me, nil, 10, D), "Spike")
			expect.equal(f("Feint", -3, me, nil, 10, D), "Feint")
			expect.equal(f("Spike", -3, me, 9.99, 10, D), "Spike")
			-- not a spike / no hitter -> nothing
			expect.equal(f("Set", 7, me, nil, 10, D), nil)
			expect.equal(f(nil, 7, me, nil, 10, D), nil)
			expect.equal(f("Spike", nil, me, nil, 10, D), nil)
			-- our own spike: it played from our request's PoseEvent (one round trip ago) -> no second swing
			expect.equal(f("Spike", me, me, 10 - 0.15, 10, D), nil)
			expect.equal(f("Feint", me, me, 10, 10, D), nil)
			-- our own swing never played (e.g. a Stillpoint pick) or long ago -> play it
			expect.equal(f("Spike", me, me, nil, 10, D), "Spike")
			expect.equal(f("Spike", me, me, 10 - D, 10, D), "Spike")
		end
	)
	test("R-027 one take-off per jump: Jumping event first, airborne edge only as the fallback", function()
		-- local jump: Jumping fires on the ground (not started) -> start
		expect.truthy(PoseMath.stateTakeoff(false, false))
		-- the airborne edge 2-3 frames later must not start a second one
		expect.equal(PoseMath.edgeTakeoff(true, 70, 1), false)
		-- a stray Jumping while this jump's take-off runs in the air is ignored
		expect.equal(PoseMath.stateTakeoff(true, true), false)
		-- a Jumping that never left the ground left `started` set: the next Jumping (grounded) still starts
		expect.truthy(PoseMath.stateTakeoff(true, false))
		-- remote players: the edge alone, rising past LAUNCH_VY
		expect.truthy(PoseMath.edgeTakeoff(false, 70, 1))
		expect.equal(PoseMath.edgeTakeoff(false, 1, 1), false)
		expect.equal(PoseMath.edgeTakeoff(false, -5, 1), false)
	end)
	test(
		"R-019 Takeoff with a spike charge: upper body from the hold, Root and legs from the shot",
		function()
			local takeoff = Config.Anim.OneShots.Takeoff
			expect.truthy(PoseMath.yieldsUpperBody(takeoff.UpperBodyYieldsTo, "SpikeCharge"))
			expect.truthy(
				PoseMath.yieldsUpperBody(Config.Anim.OneShots.BlockTakeoff.UpperBodyYieldsTo, "SpikeCharge")
			)
			expect.truthy(PoseMath.yieldsUpperBody(takeoff.UpperBodyYieldsTo, "Block"))
			local shot = PoseMath.expand(Config.Anim.Poses.Takeoff)
			local hold = PoseMath.expand(Config.Anim.Poses.SpikeCocked)
			local out = PoseMath.maskUpperBody(shot, hold)
			for _, name in PoseMath.Joints do
				if PoseMath.UpperBody[name] then
					expect.equal(out[name], hold[name])
				else
					expect.equal(out[name], shot[name])
				end
			end
			-- the shot does move the arms, so the mask really changes them
			expect.truthy(shot.RightShoulder ~= nil and shot.RightShoulder ~= hold.RightShoulder)
		end
	)

	test("R-019 Takeoff without a charge: the whole shot as before", function()
		local takeoff = Config.Anim.OneShots.Takeoff
		for _, holdName in { "JumpCharge", "Airborne", "None", "Stance" } do
			expect.equal(PoseMath.yieldsUpperBody(takeoff.UpperBodyYieldsTo, holdName), false)
		end
		expect.equal(PoseMath.yieldsUpperBody(nil, "SpikeCharge"), false)
		-- shots without the field never yield
		expect.equal(
			PoseMath.yieldsUpperBody(Config.Anim.OneShots.Landing.UpperBodyYieldsTo, "SpikeCharge"),
			false
		)
		expect.equal(
			PoseMath.yieldsUpperBody(Config.Anim.OneShots.Spike.UpperBodyYieldsTo, "SpikeCharge"),
			false
		)
	end)

	local SHUFFLE = Config.Anim.Shuffle
	local LEG = RigFK.leg() -- T-075: the T062 leg (hip -> knee / knee -> ankle attachments)
	local THIGH, SHIN = LEG.thigh, LEG.shin

	-- R-020: run the shuffle at 60 fps and `speed` studs/s in ground direction (fwd, right) for `frames` frames, facing -Z.
	-- Returns per frame { body, phase, feet, pose }. A-139: with the reach check as BodyAnimator runs it; `opts.noReach` =
	-- without it (the pre-A-139 feet), `opts.leg` = another rig's leg (RigFK.leg("Classic")).
	local function runShuffle(
		holdName: string,
		fwd: number,
		right: number,
		speed: number,
		frames: number,
		opts: {
			noReach: boolean?,
			leg: { thigh: number, shin: number }?,
			hold: PoseMath.Pose?,
		}?
	)
		local o = opts or {}
		local thigh, shin = if o.leg then o.leg.thigh else THIGH, if o.leg then o.leg.shin else SHIN
		local hold = o.hold or PoseMath.expand(Config.Anim.Poses[holdName])
		local width = PoseMath.footSpacing(hold, 0.5, thigh, shin)
		local reach = if o.noReach then nil else { hold = hold, thigh = thigh, shin = shin, weight = 1 }
		local feet, phase, body = nil, 0, Vector3.zero
		local out = {}
		for _ = 1, frames do
			local step = speed / 60
			phase = PoseMath.shufflePhase(phase, speed, 1 / 60, SHUFFLE.CycleLength)
			body += Vector3.new(right * step, 0, -fwd * step)
			feet = PoseMath.shuffleFeetStep(
				feet,
				phase,
				fwd,
				right,
				fwd * step,
				right * step,
				0,
				width,
				SHUFFLE,
				reach
			)
			local pose =
				PoseMath.addRaw(hold, PoseMath.shuffle(hold, feet, phase, right, 1, thigh, shin, SHUFFLE))
			table.insert(out, {
				body = body,
				phase = phase,
				feet = feet,
				pose = pose,
				hold = hold,
				width = width,
				thigh = thigh,
				shin = shin,
			})
		end
		return out
	end

	local function ankleWorld(f: any, side: string): Vector3
		local root = f.pose.Root or {}
		local rot = PoseMath.toCFrame("Root", root).Rotation
		local hipPos = Vector3.new(if side == "Left" then -0.5 else 0.5, 0, 0)
		local leg = PoseMath.legVector(
			side,
			rot,
			f.pose[side .. "Hip"],
			f.pose[side .. "Knee"],
			f.thigh or THIGH,
			f.shin or SHIN
		)
		return f.body + (root.offset or Vector3.zero) + rot * hipPos + leg
	end

	local SHUFFLE_HOLDS = { "Stance", "Ready", "BlockReady", "SetReady" }
	local SHUFFLE_DIRS =
		{ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 0.7071, 0.7071 }, { -0.7071, -0.7071 } }

	-- A-139: per run (frames 61+, as tools/shuffle_fit): the worst horizontal planted-foot slide over a stance, the worst
	-- drawn-ankle move in one frame, and each side's strike frames (the first planted frame of every stance).
	local function shuffleStats(frames: { any }): (number, number, { [string]: { number } })
		local worst, jump = 0, 0
		local strikes = { Left = {}, Right = {} }
		for _, side in { "Left", "Right" } do
			local planted: Vector3? = nil
			local last: Vector3? = nil
			for i = 2, #frames do
				local f = frames[i]
				local a = ankleWorld(f, side)
				if f.feet[side].stance and not frames[i - 1].feet[side].stance then
					table.insert(strikes[side], i)
				end
				if i > 60 then
					if last then
						jump = math.max(jump, (a - last).Magnitude)
					end
					if f.feet[side].stance then
						if planted then
							worst =
								math.max(worst, Vector3.new(a.X - planted.X, 0, a.Z - planted.Z).Magnitude)
						else
							planted = a
						end
					else
						planted = nil
					end
				end
				last = a
			end
		end
		return worst, jump, strikes
	end

	test("R-020 lockHip: 0.5 ahead / out of a 2-stud leg -> 14.04 deg", function()
		local pitch, roll = PoseMath.lockHip(0.5, 0, 2)
		expect.near(pitch, 14.036, 1e-3)
		expect.near(roll, 0, 1e-9)
		local p2, r2 = PoseMath.lockHip(0, 0.5, 2)
		expect.near(p2, 0, 1e-9)
		expect.near(r2, 14.036, 1e-3)
	end)

	test("R-020 legIK: reaches a target in range; out of reach stays inside the §8 limits", function()
		local hold = PoseMath.expand(Config.Anim.Poses.Stance)
		local rot = PoseMath.toCFrame("Root", hold.Root).Rotation
		for _, side in { "Left", "Right" } do
			local base = PoseMath.legVector(side, rot, hold[side .. "Hip"], hold[side .. "Knee"], THIGH, SHIN)
			for _, d in { Vector3.new(0, 0, -0.2), Vector3.new(0.15, 0.05, 0.3), Vector3.new(-0.2, 0, 0) } do
				local target = base + d
				local hp, hr, kp =
					PoseMath.legIK(side, rot, hold[side .. "Hip"], hold[side .. "Knee"], THIGH, SHIN, target)
				local got = PoseMath.legVector(
					side,
					rot,
					{ pitch = hp, roll = hr, yaw = hold[side .. "Hip"].yaw },
					{ pitch = kp },
					THIGH,
					SHIN
				)
				expect.vecNear(got, target, 1e-3, `{side} {d}`)
			end
			local hp, hr, kp =
				PoseMath.legIK(side, rot, hold[side .. "Hip"], hold[side .. "Knee"], THIGH, SHIN, base * 3)
			local _, clamped = PoseMath.clampPose({
				[side .. "Hip"] = { pitch = hp, roll = hr },
				[side .. "Knee"] = { pitch = kp },
			})
			expect.equal(#clamped, 0, `{side} out of reach clamped`)
		end
	end)

	-- T-139 step 2 (a): the table-free legIK returns exactly (==, not near) what the old table version did, over both
	-- sides, tilted / turned roots, held hip yaw (and none), bent / straight knees, in-range, out-of-reach and
	-- limit-hitting targets. Mutation: the reference with a 1.1e-6 damping differs somewhere on the same grid.
	-- A-134: PoseMath.legIK is now the plain-number version (the A-134 rows below); step (a)'s CFrame legIK lives on
	-- verbatim in tests/PoseRefLegs, and this row keeps proving it against the table version.
	test(
		"T-139 legIK: bit-identical to the pre-step-2 table version (and the grid catches a 1.1e-6 damping)",
		function()
			local LegIKRef = require("./LegIKRef")
			local PoseRefLegs = require("./PoseRefLegs")
			local holds = {
				PoseMath.expand(Config.Anim.Poses.Stance),
				PoseMath.expand(Config.Anim.Poses.Ready),
				{
					LeftHip = { pitch = 0, roll = 0 },
					LeftKnee = { pitch = 0 },
					RightHip = { pitch = 0, roll = 0 },
					RightKnee = { pitch = 0 },
				},
			}
			local rots = {
				CFrame.identity,
				CFrame.Angles(math.rad(12), 0, 0),
				CFrame.Angles(math.rad(-8), math.rad(25), math.rad(5)),
			}
			local deltas = {
				Vector3.zero,
				Vector3.new(0, 0, -0.2),
				Vector3.new(0.15, 0.05, 0.3),
				Vector3.new(-0.4, 0.3, -0.6),
				Vector3.new(0, 0.9, 0),
				Vector3.new(1.5, -0.5, 1.5),
			}
			local n, mutated = 0, 0
			for hi, hold in holds do
				for ri, rot in rots do
					for _, side in { "Left", "Right" } do
						local hip, knee = hold[side .. "Hip"], hold[side .. "Knee"]
						local base = PoseRefLegs.legVector(side, rot, hip, knee, THIGH, SHIN)
						local targets = table.clone(deltas)
						table.insert(targets, base * 2) -- out of reach: ends straight / at a limit
						for di, d in targets do
							local target = if di == #targets then d else base + d
							local a1, a2, a3 = PoseRefLegs.legIK(side, rot, hip, knee, THIGH, SHIN, target)
							local r1, r2, r3 = LegIKRef.legIK(side, rot, hip, knee, THIGH, SHIN, target)
							local where = `hold {hi} rot {ri} {side} target {di}`
							expect.equal(a1, r1, where .. " hip pitch")
							expect.equal(a2, r2, where .. " hip roll")
							expect.equal(a3, r3, where .. " knee pitch")
							n += 1
							local m1, m2, m3 =
								LegIKRef.legIK(side, rot, hip, knee, THIGH, SHIN, target, 1.1e-6)
							if m1 ~= a1 or m2 ~= a2 or m3 ~= a3 then
								mutated += 1
							end
						end
					end
				end
			end
			expect.equal(n, 3 * 3 * 2 * 7, "cases")
			expect.truthy(mutated > 0, `a 1.1e-6 damping changes some case (changed {mutated} of {n})`)
		end
	)

	-- A-134: the plain-number leg maths (legIK / legVector / footSpacing / footPlant) against the CFrame chain they replace
	-- (tests/PoseRefLegs, the 2f6bef7 code), in the same process, on a seeded grid (an LCG, so the cases are the same on
	-- every OS): random hip / knee angles with knee roll and hip yaw, tilted / turned roots, in-reach, limit-hitting and
	-- out-of-reach targets. legVector / footSpacing <= 1e-5 stud. legIK, where the CFrame solve converges (stops on its
	-- 1e-5-stud miss): the new one lands within 2e-5 stud too and within 0.005 deg (that stop leaves ~3e-4 deg of slack per
	-- joint, more near a straight leg, so 1e-4 deg is below the solver's own precision: Linux lune shows 0.0025). Where it
	-- doesn't (8 Gauss-Newton steps end on a limit or short of an unreachable target) the end
	-- point is not stable even for the CFrame code: a 1e-7-stud nudge on the target moves it by up to degrees (Q-092). So
	-- there the row asks for the same quality instead: the mean miss is no worse (+ 1e-3 stud) and the largest change in
	-- miss is within 2x what the nudge alone does to the CFrame solve.
	local function lcg(seed: number): (number, number) -> number
		local state = seed
		return function(lo: number, hi: number): number
			state = (state * 1103515245 + 12345) % 2147483648
			return lo + (hi - lo) * state / 2147483648
		end
	end

	test(
		"A-134 legIK / legVector vs the CFrame copy: 0.005 deg on converged solves, same quality elsewhere",
		function()
			local PoseRefLegs = require("./PoseRefLegs")
			local rnd = lcg(134)
			local nudge = lcg(99)
			local worstConv, worstConvAt, worstLeg, worstConvMiss = 0, "", 0, 0
			local n, converged, outOfReach, atLimit = 0, 0, 0, 0
			local sumNew, sumRef, worstDMiss, worstNudgeDMiss = 0, 0, 0, 0
			local function miss(side, rot, yaw, p1, p2, p3, target): number
				local at = PoseRefLegs.legVector(
					side,
					rot,
					{ pitch = p1, roll = p2, yaw = yaw },
					{ pitch = p3 },
					THIGH,
					SHIN
				)
				return (target - at).Magnitude
			end
			for i = 1, 600 do
				local side = if i % 2 == 0 then "Left" else "Right"
				local rot =
					CFrame.Angles(math.rad(rnd(-40, 40)), math.rad(rnd(-40, 40)), math.rad(rnd(-20, 20)))
				local hip = {
					pitch = rnd(-30, 100),
					roll = rnd(-20, 40),
					yaw = if i % 3 == 0 then nil else rnd(-30, 30),
				}
				local knee = { pitch = rnd(-120, 0), roll = if i % 4 == 0 then rnd(-5, 5) else nil }
				local base = PoseMath.legVector(side, rot, hip, knee, THIGH, SHIN)
				local ref = PoseRefLegs.legVector(side, rot, hip, knee, THIGH, SHIN)
				worstLeg = math.max(worstLeg, (base - ref).Magnitude)
				local target
				if i % 10 == 0 then
					target = ref * 3 -- out of reach
					outOfReach += 1
				else
					target = ref + Vector3.new(rnd(-0.8, 0.8), rnd(-0.6, 0.9), rnd(-0.8, 0.8))
				end
				local a1, a2, a3 = PoseMath.legIK(side, rot, hip, knee, THIGH, SHIN, target)
				local r1, r2, r3 = PoseRefLegs.legIK(side, rot, hip, knee, THIGH, SHIN, target)
				local nudged = target
					+ Vector3.new(nudge(-1e-7, 1e-7), nudge(-1e-7, 1e-7), nudge(-1e-7, 1e-7))
				local n1, n2, n3 = PoseRefLegs.legIK(side, rot, hip, knee, THIGH, SHIN, nudged)
				local missNew = miss(side, rot, hip.yaw, a1, a2, a3, target)
				local missRef = miss(side, rot, hip.yaw, r1, r2, r3, target)
				local missNudge = miss(side, rot, hip.yaw, n1, n2, n3, target)
				if missRef < 1e-5 then
					worstConvMiss = math.max(worstConvMiss, missNew)
					converged += 1
					local d = math.max(math.abs(a1 - r1), math.abs(a2 - r2), math.abs(a3 - r3))
					if d > worstConv then
						worstConv, worstConvAt = d, `case {i} {side}`
					end
				end
				sumNew += missNew
				sumRef += missRef
				worstDMiss = math.max(worstDMiss, math.abs(missNew - missRef))
				worstNudgeDMiss = math.max(worstNudgeDMiss, math.abs(missNudge - missRef))
				local hl, kl = PoseMath.Limits[side .. "Hip"] :: any, PoseMath.Limits[side .. "Knee"] :: any
				if
					r1 == hl.pitch.min
					or r1 == hl.pitch.max
					or r2 == hl.roll.min
					or r2 == hl.roll.max
					or r3 == kl.pitch.min
					or r3 == kl.pitch.max
				then
					atLimit += 1
				end
				n += 1
			end
			expect.equal(n, 600, "cases")
			expect.truthy(
				converged >= 150 and outOfReach >= 50 and atLimit >= 20,
				`case mix ({converged} converged, {outOfReach} out of reach, {atLimit} at a limit)`
			)
			expect.truthy(worstLeg <= 1e-5, `legVector worst {worstLeg} stud`)
			expect.truthy(worstConv <= 0.005, `legIK converged worst {worstConv} deg at {worstConvAt}`)
			expect.truthy(worstConvMiss <= 2e-5, `legIK converged worst miss {worstConvMiss} stud`)
			expect.truthy(sumNew <= sumRef + 600 * 1e-3, `mean miss new {sumNew / n} vs CFrame {sumRef / n}`)
			expect.truthy(
				worstDMiss <= 2 * worstNudgeDMiss,
				`largest miss change {worstDMiss} vs the nudge's {worstNudgeDMiss}`
			)
		end
	)

	test(
		"A-134 footPlant / footSpacing vs the CFrame copy: 1e-4 deg on every sheet pose, 1e-5 stud spacing",
		function()
			local PoseRefLegs = require("./PoseRefLegs")
			local poses: { Pose } = {}
			for _, def in Config.Anim.Poses :: any do
				table.insert(poses, PoseMath.expand(def))
			end
			local sheetCount = #poses
			local rnd = lcg(2134)
			for _ = 1, 300 do
				table.insert(poses, {
					Root = { pitch = rnd(-40, 20), roll = rnd(-15, 15), yaw = rnd(-30, 30) },
					LeftHip = { pitch = rnd(-30, 100), roll = rnd(-20, 40), yaw = rnd(-30, 30) },
					LeftKnee = { pitch = rnd(-120, 0), roll = rnd(-5, 5) },
					RightHip = { pitch = rnd(-30, 100), roll = rnd(-20, 40), yaw = rnd(-30, 30) },
					RightKnee = { pitch = rnd(-120, 0) },
					LeftAnkle = { pitch = rnd(-30, 30), yaw = 5 },
				})
			end
			-- the grid's extreme legs + keepPitch ankles put CFrame's f32 rounding through atan2 with a small denominator
			-- (worst seen 1.05e-4 deg); the sheet poses (and the bench's real chain, PoseBench.spec) hold 1e-4
			local worstSheet, worstGrid, worstAt, worstSpacing = 0, 0, "", 0
			for i, pose in poses do
				for _, keep in { false, true } do
					local a = PoseMath.footPlant(pose, keep)
					local r = PoseRefLegs.footPlant(pose, keep)
					for _, ankle in { "LeftAnkle", "RightAnkle" } do
						local ja, jr = a[ankle], r[ankle]
						expect.equal(ja.yaw, nil, "ankle yaw dropped")
						expect.equal(ja.roll == nil, jr.roll == nil, `pose {i} {ankle} roll present`)
						local d = math.max(
							math.abs((ja.pitch or 0) - (jr.pitch or 0)),
							math.abs((ja.roll or 0) - (jr.roll or 0))
						)
						if i <= sheetCount then
							if d > worstSheet then
								worstSheet, worstAt = d, `sheet pose {i} {ankle} keepPitch {keep}`
							end
						else
							worstGrid = math.max(worstGrid, d)
						end
					end
					for name, jp in pose do
						if name ~= "LeftAnkle" and name ~= "RightAnkle" then
							expect.equal(a[name], jp, `pose {i} {name} shared`)
						end
					end
				end
				for _, hw in { 0.5, 0.35 } do
					local s = PoseMath.footSpacing(pose, hw, THIGH, SHIN)
					worstSpacing =
						math.max(worstSpacing, math.abs(s - PoseRefLegs.footSpacing(pose, hw, THIGH, SHIN)))
				end
			end
			expect.truthy(sheetCount >= 20, `sheet poses ({sheetCount})`)
			expect.truthy(worstSheet <= 1e-4, `footPlant sheet worst {worstSheet} deg at {worstAt}`)
			expect.truthy(worstGrid <= 2e-4, `footPlant grid worst {worstGrid} deg`)
			expect.truthy(worstSpacing <= 1e-5, `footSpacing worst {worstSpacing} stud`)
		end
	)

	test("R-020 shuffle: a planted foot keeps its world point over a stance phase at 9.6 studs/s", function()
		for _, dir in { { 1, 0, "Z" }, { 0, 1, "X" }, { -1, 0, "Z" }, { 0, -1, "X" } } do
			local frames = runShuffle("Ready", dir[1], dir[2], 9.6, 240)
			for _, side in { "Left", "Right" } do
				local planted: Vector3? = nil
				local checked = 0
				for i = 61, #frames do
					local f = frames[i]
					if f.feet[side].stance then
						local a = ankleWorld(f, side)
						if planted then
							expect.near(
								(a :: any)[dir[3]],
								(planted :: any)[dir[3]],
								0.01,
								`{side} {dir[3]} frame {i}`
							)
							checked += 1
						else
							planted = a
						end
					else
						planted = nil
					end
				end
				expect.truthy(checked > 5, `{side} stance frames checked`)
			end
		end
	end)

	test(
		"R-020 shuffleFeetStep: a planted foot turns against the body's yaw; strike / lift-off positions",
		function()
			local feet = PoseMath.shuffleFeetStep(nil, 0.3, 1, 0, 0, 0, 0, 1.8, SHUFFLE)
			expect.equal(feet.Left.stance, true) -- left strikes at 0.25
			expect.equal(feet.Right.stance, false)
			-- left planted 0.05 of a cycle after its strike: strike (0.6 ahead) minus 0.2 studs of travel
			expect.vecNear(Vector3.new(feet.Left.pos.X, feet.Left.pos.Y, 0), Vector3.new(0.4, 0, 0), 1e-6)
			-- turn left 90 deg without moving: the planted point ahead is now on the right
			local turned = PoseMath.shuffleFeetStep(feet, 0.3, 1, 0, 0, 0, math.pi / 2, 1.8, SHUFFLE)
			expect.vecNear(Vector3.new(turned.Left.pos.X, turned.Left.pos.Y, 0), Vector3.new(0, 0.4, 0), 1e-6)
			-- moving right: both feet step out by the spread, the closing foot never crosses
			local s = PoseMath.shuffleStrike("Right", 0, 1, 1.8, SHUFFLE)
			local travel = SHUFFLE.SideStanceFraction * SHUFFLE.CycleLength
			expect.near(s.Y, travel / 2 + (travel - 0.36) / 2 + 0.02, 1e-6)
		end
	)

	-- R-023 fix 1: a planted foot turns about the root, not about the hold's foot. (a) The review's pure value: the hold's
	-- left foot h = (0, -0.5), planted at its own point, the body turns left 0.39 rad without moving -> (0.1901, 0.0375).
	-- (b) The sweep: Ready hold, 9.6 studs/s forward while turning left at 180 deg/s, 60 fps, one second (every stance
	-- phase of both feet): each planted foot's world point (root + the body's yaw applied to h + pos) stays within 0.01.
	-- Mutation half: without holdFeet (the pre-R-023 turn about the hold's foot) the same sweep slides > 0.1.
	test("R-023 fix 1: shuffleFeetStep turns a planted foot about the root (holdFeet)", function()
		local h = { Left = Vector2.new(0, -0.5), Right = Vector2.new(0, 0.5) }
		local planted = { Left = { stance = true, pos = Vector2.zero, from = Vector2.zero, u = 0.05 } } :: any
		planted.Right = { stance = false, pos = Vector2.zero, from = Vector2.zero, u = 0.55 }
		local out = PoseMath.shuffleFeetStep(planted, 0.3, 1, 0, 0, 0, 0.39, 1.8, SHUFFLE, nil, h)
		expect.equal(out.Left.stance, true)
		expect.near(out.Left.pos.X, 0.1901, 1e-3, "pos' X")
		expect.near(out.Left.pos.Y, 0.0375, 1e-3, "pos' Y")
		-- holdFeet comes from the hold (anklePoints mapped to X fwd / Y right): Ready's feet sit either side of the root
		local hold = PoseMath.expand(Config.Anim.Poses.Ready)
		local hf = PoseMath.holdFeet(hold, LEG.hipHalf, THIGH, SHIN)
		local a = PoseMath.anklePoints(hold, LEG.hipHalf, THIGH, SHIN)
		expect.near(hf.Left.X, -a.Left.Z, 1e-9, "fwd = -Z")
		expect.near(hf.Right.Y, a.Right.X, 1e-9, "right = X")
		expect.truthy(hf.Left.Y < -0.5 and hf.Right.Y > 0.5, "feet outside the hips")
		-- the body-frame turn the shuffle uses (a world point turns right when the body turns left), inverted for world
		local function toWorld(yaw: number, v: Vector2): Vector2
			local c, s2 = math.cos(-yaw), math.sin(-yaw)
			return Vector2.new(v.X * c - v.Y * s2, v.Y * c + v.X * s2)
		end
		local function sweep(withHold: boolean): number
			local width = PoseMath.footSpacing(hold, LEG.hipHalf, THIGH, SHIN)
			local dt, speed, rate = 1 / 60, 9.6, math.pi
			local feet, phase, yaw, root = nil, 0, 0, Vector2.zero
			local anchor: { [string]: Vector2? } = {}
			local worst, plantedFrames = 0, 0
			for _ = 1, 60 do
				phase = PoseMath.shufflePhase(phase, speed, dt, SHUFFLE.CycleLength)
				yaw += rate * dt
				local step = speed * dt
				root += toWorld(yaw, Vector2.new(step, 0))
				feet = PoseMath.shuffleFeetStep(
					feet,
					phase,
					1,
					0,
					step,
					0,
					rate * dt,
					width,
					SHUFFLE,
					nil,
					if withHold then hf else nil
				)
				for _, side in { "Left", "Right" } do
					local f = (feet :: any)[side]
					local world = root + toWorld(yaw, hf[side] + f.pos)
					local at = anchor[side]
					if f.stance and at then
						worst = math.max(worst, (world - at).Magnitude)
						plantedFrames += 1
					end
					anchor[side] = if f.stance then (at or world) else nil
				end
			end
			expect.truthy(plantedFrames >= 20, `planted frames {plantedFrames}`)
			return worst
		end
		local fixed = sweep(true)
		expect.truthy(fixed <= 0.01, `planted foot world drift over a stance {fixed}`)
		local old = sweep(false)
		expect.truthy(old > 0.1, `mutation (no holdFeet): drift over a stance {old}`)
		print(`[R-023 fix 1] Ready, 9.6 fwd + 180 deg/s left: planted drift {fixed} (without holdFeet {old})`)
	end)

	test("T-053 shuffle: speed 0 -> zero offsets; weight ramps and settles without a pop", function()
		local w = PoseMath.shuffleWeight(0, SHUFFLE.FadeSpeed)
		expect.equal(w, 0)
		local hold = PoseMath.expand(Config.Anim.Poses.Stance)
		local feet = PoseMath.shuffleFeetStep(nil, 0.25, 1, 0, 0, 0, 0, 1.8, SHUFFLE)
		expect.equal(next(PoseMath.shuffle(hold, feet, 0.25, 0, w, THIGH, SHIN, SHUFFLE)), nil)
		expect.near(PoseMath.shuffleWeight(1.5, 3), 0.5, 1e-9)
		expect.equal(PoseMath.shuffleWeight(9.6, 3), 1)
		-- settle 1 -> 0 at 60 fps: done at SettleTime, never jumps more than dt / SettleTime
		local cur, t = 1, 0
		while cur > 0 do
			local nextW = PoseMath.settle(cur, 0, 1 / 60, SHUFFLE.SettleTime)
			expect.truthy(cur - nextW <= (1 / 60) / SHUFFLE.SettleTime + 1e-9, "step")
			cur, t = nextW, t + 1 / 60
		end
		expect.near(t, SHUFFLE.SettleTime, 1 / 60 + 1e-9)
		-- phase: 9.6 studs/s over 1 s on a 4-stud cycle = 2.4 cycles -> 0.4 (cadence 4.8 steps/s)
		local phase = 0
		for _ = 1, 60 do
			phase = PoseMath.shufflePhase(phase, 9.6, 1 / 60, SHUFFLE.CycleLength)
		end
		expect.near(phase, 0.4, 1e-6)
	end)

	test(
		"R-020 shuffle: feet never closer than 0.8 x the hold width, nothing clamped, every hold and direction",
		function()
			for _, holdName in { "Stance", "Ready", "BlockReady", "SetReady" } do
				for _, dir in
					{ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 0.7071, 0.7071 }, { -0.7071, -0.7071 } }
				do
					local frames = runShuffle(holdName, dir[1], dir[2], 9.6, 90)
					for i = 31, #frames do
						local f = frames[i]
						local spacing = PoseMath.footSpacing(f.pose, 0.5, THIGH, SHIN)
						expect.truthy(
							spacing >= 0.8 * f.width,
							`{holdName} dir {dir[1]},{dir[2]} frame {i}: {spacing} < 0.8 x {f.width}`
						)
						local _, clamped = PoseMath.clampPose(f.pose)
						expect.equal(#clamped, 0, `{holdName} dir {dir[1]},{dir[2]} frame {i} clamped`)
					end
				end
			end
		end
	)

	test(
		"A-139 shuffle reach: worst planted slide <= 0.15 and no foot pop, 6 directions x 4 holds, T062 and Classic",
		function()
			for _, rig in { "T062", "Classic" } do
				local leg = RigFK.leg(rig :: any)
				for _, holdName in SHUFFLE_HOLDS do
					for _, dir in SHUFFLE_DIRS do
						local frames = runShuffle(holdName, dir[1], dir[2], 9.6, 240, { leg = leg })
						local worst, jump = shuffleStats(frames)
						local where = `{rig} {holdName} dir {dir[1]},{dir[2]}`
						expect.truthy(worst <= 0.15, `{where}: slide {worst}`)
						-- a swinging foot moves <= ~0.3 a frame at 9.6 studs/s; the pre-A-139 diagonal snap was 0.43-0.49
						expect.truthy(jump <= 0.32, `{where}: one-frame foot move {jump}`)
					end
				end
			end
		end
	)

	test(
		"A-139 shuffle reach: mutations - no reach check, no early lift, no strike pull-in -> a diagonal slides again",
		function()
			local function worstDiag(cases: { { any } }): number
				local worst = 0
				for _, c in cases do
					local frames = runShuffle(c[1], c[2], c[3], 9.6, 240, { noReach = c[4] })
					worst = math.max(worst, (shuffleStats(frames)))
				end
				return worst
			end
			-- no reach argument at all (the pre-A-139 feet)
			local none = worstDiag({ { "Stance", 0.7071, 0.7071, true }, { "Ready", 0.7071, 0.7071, true } })
			expect.truthy(none > 0.15, `no reach: diagonal slide {none}`)
			-- each half alone: the early lift fixes Stance's back diagonal (and Ready's diagonal before T-212 part C: the
			-- lower Ready reaches it without the lift, 0.04), the strike pull-in Stance diag and forward (R-023 fix 2 / Q-137:
			-- with the soles refit, Stance reaches its diagonal strike and its forward run slides 0.19 instead)
			for _, m in
				{
					{ "SHUFFLE_REACH", "Stance", -0.7071, -0.7071 },
					{ "SHUFFLE_STRIKE_REACH", "Stance", 1, 0 },
				}
			do
				local saved = (PoseMath :: any)[m[1]];
				(PoseMath :: any)[m[1]] = 100
				local cases = { { m[2], m[3], m[4], false } }
				if m[1] == "SHUFFLE_STRIKE_REACH" then
					table.insert(cases, { m[2], 0.7071, 0.7071, false })
				end
				local ok, worst = pcall(worstDiag, cases);
				(PoseMath :: any)[m[1]] = saved
				expect.truthy(ok, tostring(worst))
				expect.truthy(worst > 0.15, `{m[1]} off: {m[2]} slide {worst}`)
			end
		end
	)

	test(
		"A-139 shuffle reach: cadence unchanged - every strike on the same frame (+- 1) with and without it",
		function()
			for _, holdName in SHUFFLE_HOLDS do
				for _, dir in SHUFFLE_DIRS do
					local _, _, a = shuffleStats(runShuffle(holdName, dir[1], dir[2], 9.6, 240))
					local _, _, b =
						shuffleStats(runShuffle(holdName, dir[1], dir[2], 9.6, 240, { noReach = true }))
					for _, side in { "Left", "Right" } do
						local where = `{holdName} dir {dir[1]},{dir[2]} {side}`
						expect.equal(#a[side], #b[side], `{where}: strike count`)
						for k, frame in a[side] do
							expect.truthy(
								math.abs(frame - b[side][k]) <= 1,
								`{where}: strike {k} {frame} vs {b[side][k]}`
							)
						end
					end
				end
			end
		end
	)

	test(
		"A-139 shuffle reach: a hold that stays in reach is unchanged; an early lift comes late in the stance",
		function()
			-- a hold that never goes past the reach: its feet are bit-for-bit the pre-A-139 ones in every direction. The
			-- in-reach hold is the pre-T-210 SetReady's legs (knees -55 / -60). T-210's straighter set legs (-42 / -45) reach the
			-- limit on sideways strides (a strike pulled in 0.016 stud, early lifts) like Stance / Ready: the late-lift row below.
			local inReach = PoseMath.expand({
				Root = { pitch = -5, offset = Vector3.new(0, -0.35, 0) },
				LeftHip = { pitch = 35, roll = 15, yaw = 4 },
				RightHip = { pitch = 45, roll = 15, yaw = 4 },
				LeftKnee = { pitch = -55 },
				RightKnee = { pitch = -60 },
				Ankles = { pitch = 15 },
			})
			for _, dir in SHUFFLE_DIRS do
				local a = runShuffle("SetReady", dir[1], dir[2], 9.6, 120, { hold = inReach })
				local b = runShuffle("SetReady", dir[1], dir[2], 9.6, 120, { noReach = true, hold = inReach })
				for i = 1, #a do
					for _, side in { "Left", "Right" } do
						expect.equal(
							a[i].feet[side].stance,
							b[i].feet[side].stance,
							`dir {dir[1]},{dir[2]} {i} {side}`
						)
						expect.equal(
							a[i].feet[side].pos,
							b[i].feet[side].pos,
							`dir {dir[1]},{dir[2]} {i} {side} pos`
						)
					end
				end
			end
			-- an early lift happens late in the stance only (>= 0.6 of it), never at the strike
			for _, holdName in SHUFFLE_HOLDS do
				for _, dir in SHUFFLE_DIRS do
					local share = PoseMath.shuffleStance(dir[2], SHUFFLE)
					for _, f in runShuffle(holdName, dir[1], dir[2], 9.6, 240) do
						for _, side in { "Left", "Right" } do
							local lift = f.feet[side].lift
							expect.truthy(
								lift == nil or lift >= 0.6 * share,
								`{holdName} dir {dir[1]},{dir[2]} {side}: lift at {lift} of share {share}`
							)
						end
					end
				end
			end
		end
	)

	-- A-154 (Q-109): a Ready / BlockReady walk as BodyAnimator writes it. From standing, at `speed` studs/s in ground
	-- direction (fwd, right), 60 fps: the shuffle weight settles as shuffleLegs settles it, the foot machine runs at
	-- PoseMath.shuffleDrive x the body's travel, and the written pose is each joint lerped from the identity base by
	-- PoseMath.jointWeight(name, hold w, legW) with the hold's w = 1 - speed / Anim.ReadyMaxSpeed. Mutations:
	-- `opts.noLegW` = the pre-A-154 write (every joint at the hold w), `opts.noDrive` = the foot machine at the body's speed.
	local function runReadyWalk(
		holdName: string,
		fwd: number,
		right: number,
		speed: number,
		frames: number,
		opts: {
			noLegW: boolean?,
			noDrive: boolean?,
			leg: { thigh: number, shin: number }?,
		}?
	)
		local o = opts or {}
		local thigh, shin = if o.leg then o.leg.thigh else THIGH, if o.leg then o.leg.shin else SHIN
		local hold = PoseMath.expand(Config.Anim.Poses[holdName])
		local holdW = 1 - speed / Config.Anim.ReadyMaxSpeed
		local legW = if o.noLegW then nil else 1
		local width = PoseMath.footSpacing(hold, 0.5, thigh, shin)
		local feet, phase, body, sw = nil, 0, Vector3.zero, 0
		local out = {}
		for _ = 1, frames do
			local dt = 1 / 60
			sw = PoseMath.settle(sw, PoseMath.shuffleWeight(speed, SHUFFLE.FadeSpeed), dt, SHUFFLE.SettleTime)
			local drive = if o.noDrive then 1 else PoseMath.shuffleDrive(speed, sw, SHUFFLE.FadeSpeed)
			local step = speed * dt
			phase = PoseMath.shufflePhase(phase, speed * drive, dt, SHUFFLE.CycleLength)
			body += Vector3.new(right * step, 0, -fwd * step)
			feet = PoseMath.shuffleFeetStep(
				feet,
				phase,
				fwd,
				right,
				fwd * step * drive,
				right * step * drive,
				0,
				width,
				SHUFFLE,
				{ hold = hold, thigh = thigh, shin = shin, weight = sw }
			)
			local pose =
				PoseMath.addRaw(hold, PoseMath.shuffle(hold, feet, phase, right, sw, thigh, shin, SHUFFLE))
			local written = {}
			for name, jp in pose do
				written[name] = PoseMath.lerpJoint(nil, jp, PoseMath.jointWeight(name, holdW, legW))
			end
			table.insert(out, { body = body, feet = feet, pose = written, thigh = thigh, shin = shin })
		end
		return out
	end
	local READY_DIRS = {}
	for a = 0, 7 do
		table.insert(READY_DIRS, { math.cos(a * math.pi / 4), math.sin(a * math.pi / 4) })
	end

	test(
		"A-154 Ready walk: planted slide <= 0.15 and no foot pop at 1.6 / 4.8 / 7.2 studs/s x 8 directions, hold weight applied",
		function()
			for _, rig in { "T062", "Classic" } do
				local leg = RigFK.leg(rig :: any)
				for _, holdName in { "Ready", "BlockReady" } do
					for _, speed in { 1.6, 4.8, 7.2 } do
						for _, dir in READY_DIRS do
							local frames = runReadyWalk(holdName, dir[1], dir[2], speed, 360, { leg = leg })
							local worst, jump = shuffleStats(frames)
							local where = string.format(
								"%s %s %.1f dir %.2f,%.2f",
								rig,
								holdName,
								speed,
								dir[1],
								dir[2]
							)
							expect.truthy(worst <= 0.15, `{where}: slide {worst}`)
							expect.truthy(jump <= 0.32, `{where}: one-frame foot move {jump}`)
						end
					end
				end
			end
		end
	)

	test(
		"A-154 Ready walk: mutations - legs at the hold w, or the foot machine at body speed -> slides again",
		function()
			local function worstOf(speed: number, opts: any): number
				local worst = 0
				for _, dir in READY_DIRS do
					worst = math.max(
						worst,
						(shuffleStats(runReadyWalk("Ready", dir[1], dir[2], speed, 360, opts)))
					)
				end
				return worst
			end
			-- the Studio row's 4.8 studs/s: Q-109 saw 0.26-1.63 live; the identity base gives ~0.58
			local legs = worstOf(4.8, { noLegW = true })
			expect.truthy(legs > 0.3, `legs at the hold w: slide {legs}`)
			-- 1.6 studs/s, shuffle weight 0.53: the lock alone slides (1 - 0.53) x the 1.2-stud stance
			local drive = worstOf(1.6, { noDrive = true })
			expect.truthy(drive > 0.3, `foot machine at body speed: slide {drive}`)
		end
	)

	test("A-154 shuffleDrive / jointWeight: values, cap, bit-identical at weight 1", function()
		local fade = SHUFFLE.FadeSpeed
		expect.equal(PoseMath.shuffleDrive(9.6, 1, fade), 1) -- the A-139 runs: unchanged
		expect.equal(PoseMath.shuffleDrive(4.8, 0.5, fade), 1) -- a start-up ramp at / above fadeSpeed: as before
		expect.equal(PoseMath.shuffleDrive(0, 0.4, fade), 1) -- stopped: no travel to scale
		expect.equal(PoseMath.shuffleDrive(1.6, 0, fade), 1) -- layer off
		-- steady below fadeSpeed (w = speed / fade): the machine runs at fadeSpeed
		expect.near(PoseMath.shuffleDrive(1.5, 0.5, 3) * 1.5, 3, 1e-12)
		expect.near(PoseMath.shuffleDrive(1.6, PoseMath.shuffleWeight(1.6, fade), fade) * 1.6, fade, 1e-12)
		-- switching on (w near 0): capped at fadeSpeed's cadence, not 1 / w
		expect.near(PoseMath.shuffleDrive(1.5, 0.05, 3), 2, 1e-12)
		-- a transient above 1 / w never gives < 1
		expect.equal(PoseMath.shuffleDrive(2.9, 0.99, 3), 1 / 0.99)
		expect.equal(PoseMath.jointWeight("LeftKnee", 0.4, nil), 0.4)
		expect.equal(PoseMath.jointWeight("Waist", 0.4, 1), 0.4)
		expect.equal(PoseMath.jointWeight("RightShoulder", 0.4, 1), 0.4)
		for _, name in { "Root", "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" } do
			expect.equal(PoseMath.jointWeight(name, 0.4, 1), 1, name)
		end
	end)

	-- T-139 step 2 (b) / (c): clampPose / clampJoint / add / lerpPoseMemo against verbatim copies of the pre-step-2 code
	-- (tests/PoseRefT139), compared with `==` on every value, plus the new sharing rules.
	local function samePose(a: any, b: any, where: string)
		for name in b do
			expect.truthy(a[name] ~= nil, `{where}: {name} missing`)
		end
		for name, ja in a do
			local jb = b[name]
			expect.truthy(jb ~= nil, `{where}: {name} extra`)
			for _, axis in { "pitch", "yaw", "roll", "offset" } do
				expect.equal(ja[axis], jb[axis], `{where}: {name}.{axis}`)
			end
		end
	end
	local function posesGrid(): { { name: string, pose: any } }
		local out = {}
		for name, def in Config.Anim.Poses do
			local pose = PoseMath.expand(def)
			table.insert(out, { name = name, pose = pose })
			table.insert(out, { name = name .. " x2.5", pose = PoseMath.scale(pose, 2.5) }) -- past the §8 limits
			table.insert(out, { name = name .. " x-1.3", pose = PoseMath.scale(pose, -1.3) })
		end
		table.sort(out, function(a, b)
			return a.name < b.name
		end)
		table.insert(out, {
			name = "synthetic",
			pose = {
				Root = { pitch = -88, offset = Vector3.new(0, -0.4, 0.2) },
				LeftKnee = { pitch = 10, yaw = 3 }, -- hinge: yaw clamps to 0
				RightKnee = { pitch = -60, yaw = 0 },
				LeftShoulder = { yaw = 120, roll = 0 },
				RightHip = { pitch = -45 },
				LeftHip = { pitch = -45 },
				Neck = {},
			},
		})
		return out
	end

	test(
		"T-139 clampPose: same values as the pre-step-2 copy; unchanged joints shared, the pose new, empty list frozen",
		function()
			local Ref = require("./PoseRefT139")
			local cases, shared, rebuilt, lists = 0, 0, 0, 0
			for _, entry in posesGrid() do
				for _, cocking in { false, true } do
					for _, kick in { "", "LeftHip", "RightHip" } do
						local kickHip = if kick == "" then nil else kick
						local where = `{entry.name} cocking {cocking} kick {kick}`
						local out, list = PoseMath.clampPose(entry.pose, cocking, kickHip)
						local ref, refList = Ref.clampPose(entry.pose, cocking, kickHip)
						samePose(out, ref, where)
						expect.equal(table.concat(list, ","), table.concat(refList, ","), where .. " list")
						expect.truthy(out ~= entry.pose, where .. ": a new pose table")
						if #refList == 0 then
							expect.truthy(
								table.isfrozen(list),
								where .. ": the empty list is the shared frozen one"
							)
						else
							lists += 1
						end
						local hit: { [string]: boolean } = {}
						for _, name in refList do
							hit[name] = true
						end
						for name, jp in entry.pose do
							if hit[name] then
								expect.truthy(out[name] ~= jp, `{where}: clamped {name} is a new table`)
								rebuilt += 1
							else
								expect.equal(out[name], jp, `{where}: unclamped {name} is shared`)
								shared += 1
							end
						end
						cases += 1
					end
				end
			end
			expect.truthy(cases > 100, `cases {cases}`)
			expect.truthy(
				lists > 0 and rebuilt > 0 and shared > 0,
				`clamped lists {lists}, rebuilt {rebuilt}, shared {shared}`
			)
			-- clampJoint itself: an in-range joint comes back as itself, a clamped one as a new table
			local inRange = { pitch = -30 }
			expect.equal(PoseMath.clampJoint("LeftKnee", inRange), inRange)
			local bent = { pitch = 10 }
			local c, hit = PoseMath.clampJoint("LeftKnee", bent)
			expect.truthy(c ~= bent and hit and c.pitch == 0, "clamped knee")
			-- the cached exception ranges follow the constants (T-214: the style yaw max is 160, so the row raises the
			-- constant past it to see the cache move, then back)
			local cocked = { yaw = 170 }
			expect.equal(PoseMath.clampJoint("RightShoulder", cocked, true).yaw, 160)
			local saved = PoseMath.COCKING_SHOULDER_YAW_MAX
			PoseMath.COCKING_SHOULDER_YAW_MAX = 180
			local ok, err = pcall(function()
				expect.equal(PoseMath.clampJoint("RightShoulder", cocked, true), cocked)
			end)
			PoseMath.COCKING_SHOULDER_YAW_MAX = saved
			assert(ok, err)
			expect.equal(PoseMath.clampJoint("RightShoulder", cocked, true).yaw, 160)
		end
	)

	test("T-139 add: one pass gives exactly addRaw(base, scale(delta, k)) (pre-step-2 copy)", function()
		local Ref = require("./PoseRefT139")
		local grid = posesGrid()
		local extra = {
			Root = { offset = Vector3.new(0.3, -0.2, 0.1), pitch = 4 },
			Waist = {}, -- a joint with no values still comes out as a joint
			LeftWrist = { roll = -0 },
		}
		local ks: { number? } = { 0, 1, -1, 0.37, 1.5, -0.001 }
		local n = 0
		for i, a in grid do
			local b = grid[(i * 7) % #grid + 1]
			for _, pair in { { a.pose, b.pose }, { a.pose, extra }, { extra, b.pose } } do
				for ki = 0, #ks do
					local k = ks[ki] -- ki 0 = nil (k defaults to 1)
					local where = `{a.name} + {b.name} k {k}`
					samePose(PoseMath.add(pair[1], pair[2], k), Ref.add(pair[1], pair[2], k), where)
					n += 1
				end
			end
		end
		expect.truthy(n > 300, `cases {n}`)
	end)

	test("T-139 lerpPoseMemo: hit only on the same two tables and t; the value is lerpPose's", function()
		local Ref = require("./PoseRefT139")
		local a = PoseMath.expand(Config.Anim.Poses.Ready)
		local b = PoseMath.expand(Config.Anim.Poses.Stance)
		local memo = PoseMath.newLerpMemo()
		local first = PoseMath.lerpPoseMemo(memo, a, b, 1)
		samePose(first, Ref.lerpPose(a, b, 1), "k 1")
		expect.equal(PoseMath.lerpPoseMemo(memo, a, b, 1), first, "same inputs: the cached table")
		local other = PoseMath.lerpPoseMemo(memo, a, b, 0.5)
		expect.truthy(other ~= first, "t changed: rebuilt")
		samePose(other, Ref.lerpPose(a, b, 0.5), "k 0.5")
		local copyA = table.clone(a)
		local fromCopy = PoseMath.lerpPoseMemo(memo, copyA, b, 0.5)
		expect.truthy(fromCopy ~= other, "a different `a` table: rebuilt")
		samePose(fromCopy, other, "equal values from the copy")
		local swapped = PoseMath.lerpPoseMemo(memo, copyA, a, 0.5)
		expect.truthy(swapped ~= fromCopy, "a different `b`: rebuilt")
		samePose(swapped, Ref.lerpPose(copyA, a, 0.5), "k 0.5 to a")
		local nanMemo = PoseMath.newLerpMemo()
		local n1 = PoseMath.lerpPoseMemo(nanMemo, a, b, 0 / 0)
		expect.truthy(PoseMath.lerpPoseMemo(nanMemo, a, b, 0 / 0) ~= n1, "NaN never hits")
	end)
	-- R-219: the trunk roll convention the header declares (line 10): + roll on Root / Waist / Neck tilts to the
	-- character's LEFT (the head moves to the root's -X; the character faces -Z, its right is +X). One fixed sign, no mutant.
	test(
		"R-219 trunk roll sign: + Waist / Root roll tilts the trunk to the character's left (T062)",
		function()
			local rootCF = RigFK.rootCFrame()
			local _, j0 = RigFK.fk({})
			local head0 = rootCF:PointToObjectSpace(j0.Neck)
			local _, jw = RigFK.fk({ Waist = { roll = 10 } })
			local headW = rootCF:PointToObjectSpace(jw.Neck)
			local lsW, rsW =
				rootCF:PointToObjectSpace(jw.LeftShoulder), rootCF:PointToObjectSpace(jw.RightShoulder)
			local _, jr = RigFK.fk({ Root = { roll = 10 } })
			local headR = rootCF:PointToObjectSpace(jr.Neck)
			print(
				string.format(
					"  [trunk roll sign] Waist +10: head dX %.3f, left - right shoulder Y %.3f | Root +10: head dX %.3f",
					headW.X - head0.X,
					lsW.Y - rsW.Y,
					headR.X - head0.X
				)
			)
			expect.truthy(headW.X - head0.X < -0.05, "Waist +10 moves the head to -X (the character's left)")
			expect.truthy(lsW.Y < rsW.Y, "Waist +10 drops the left shoulder below the right")
			expect.truthy(headR.X - head0.X < -0.05, "Root +10 moves the head to -X (the character's left)")
		end
	)
end
