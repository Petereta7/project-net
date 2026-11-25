--!strict
-- PoseMath (T-044): pose maths, §8 joint clamps, §9 stagger, §11 layers, Config.Anim pose sanity.

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local expect = require("./expect")

local function dirOf(cf: CFrame, v: Vector3): Vector3
	return cf:VectorToWorldSpace(v)
end

return function(test)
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

	test("§8 clamps: knee +10 -> 0, elbow -5 -> 0, shoulder pitch 200 -> 180", function()
		local knee, hitK = PoseMath.clampJoint("LeftKnee", { pitch = 10 })
		expect.equal(knee.pitch, 0)
		expect.truthy(hitK, "knee clamped")
		local elbow = PoseMath.clampJoint("RightElbow", { pitch = -5 })
		expect.equal(elbow.pitch, 0)
		local shoulder = PoseMath.clampJoint("RightShoulder", { pitch = 200 })
		expect.equal(shoulder.pitch, 180)
		local ok, hit = PoseMath.clampJoint("LeftKnee", { pitch = -60 })
		expect.equal(ok.pitch, -60)
		expect.truthy(not hit, "in range not clamped")
		-- hinge: no twist; Root: no clamp
		expect.equal(PoseMath.clampJoint("LeftKnee", { pitch = -30, yaw = 12 }).yaw, 0)
		expect.equal(PoseMath.clampJoint("Root", { pitch = -88 }).pitch, -88)
		-- cocking exception: shoulder external rotation up to 140 only when asked
		expect.equal(PoseMath.clampJoint("RightShoulder", { yaw = 120 }).yaw, 100)
		expect.equal(PoseMath.clampJoint("RightShoulder", { yaw = 120 }, true).yaw, 120)
		local _, list =
			PoseMath.clampPose({ LeftKnee = { pitch = 5 }, Neck = { pitch = 70 }, Waist = { pitch = -10 } })
		expect.equal(table.concat(list, ","), "LeftKnee,Neck")
	end)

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

	test(
		"T-046 pass 3: every delayed dive joint ends on the lunge key, so it joins the rest of the timeline on time",
		function()
			local anim = Config.Anim :: any
			local keys = PoseMath.diveKeys(0.35 + 0.8, anim.DivePhases)
			for joint, delay in anim.DiveDelays do
				local finish = anim.DiveEnds[joint]
				expect.truthy(finish ~= nil, `Dive.{joint} has a delay but no end`)
				expect.truthy(finish > delay, `Dive.{joint} ends after it starts`)
				expect.near(finish, anim.DivePhases.Lunge, 1e-9, `Dive.{joint} ends on the lunge key`)
				-- from the lunge key on the joint runs on the shot's own clock: hands land and Ready arrive on time
				for _, k in { keys[4], keys[#keys] } do
					expect.near(
						PoseMath.jointTime(keys, k.t, delay, finish),
						k.t,
						1e-9,
						`Dive.{joint} at {k.pose}`
					)
				end
			end
		end
	)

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
				local _, clamped = PoseMath.clampPose(expanded, name == "SpikeCocked")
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
				for joint in def.Delays or {} do
					expect.truthy(
						PoseMath.isJoint(joint) or PoseMath.Pairs[joint] ~= nil,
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
			expect.near(p, 55, 1e-6, "45 + 20 trunk lean -> clamped 55")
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

	test("T-045 diveKeys: §10.7 phase times, sorted, recovery fills the last RecoverTime", function()
		local phases = Config.Anim.DivePhases
		local total = 0.35 + 0.8 -- Dive.Duration + Dive.Recovery
		local keys = PoseMath.diveKeys(total, phases)
		local last = -1
		for _, k in keys do
			expect.truthy(k.t > last, `dive key {k.pose} sorted`)
			last = k.t
			expect.truthy(k.pose == "@from" or Config.Anim.Poses[k.pose] ~= nil, `dive key {k.pose}`)
		end
		expect.near(keys[2].t, 0.1, 1e-9)
		expect.near(keys[3].t, 0.25, 1e-9)
		expect.near(keys[4].t, 0.32, 1e-9)
		expect.near(keys[6].t, total - 0.3, 1e-9)
		expect.near(last, total, 1e-9)
		expect.equal(keys[#keys].pose, "Ready")
		-- a dive tuned too short for the slide still gives sorted keys (recovery right after the slide key)
		local short = PoseMath.diveKeys(0.4, phases)
		last = -1
		for _, k in short do
			expect.truthy(k.t > last, `short dive key {k.pose} sorted`)
			last = k.t
		end
		expect.truthy(last > 0.4, "short dive runs past its total")
	end)

	test("T-054 dive leg slap: drop + bounce keys sorted inside the dive, flat knees at the slide", function()
		local anim = Config.Anim
		local phases = anim.DivePhases
		local total = 0.35 + 0.8
		local land = PoseMath.expand(anim.Poses.DiveLand)
		local flat = PoseMath.expand(anim.Poses.DiveSlide)
		local legs =
			{ Drop = anim.DiveLegDrop, BounceTime = anim.DiveLegBounceTime, Bounce = anim.DiveLegBounce }
		local keys = PoseMath.diveLegKeys(total, phases, legs, land, flat)
		local recoverAt = PoseMath.diveKeys(total, phases)[6].t
		expect.equal(#keys, 4)
		local last = -1
		for _, k in keys do
			expect.truthy(k.t > last, "leg keys sorted")
			expect.truthy(k.t >= phases.Land and k.t <= recoverAt, `leg key {k.t} inside the dive slide`)
			last = k.t
		end
		expect.near(keys[1].t, 0.32, 1e-9)
		expect.near(keys[2].t, 0.39, 1e-9) -- legs on the floor 0.07 after the chest
		expect.near(keys[4].t, 0.51, 1e-9) -- bounce settled 0.12 later
		expect.equal(keys[2].easing, "QuadIn")
		-- knees: -45 at land, -5 on the floor, -15 at the rebound, -5 settled; hips 0, ankles -30
		expect.near(keys[1].pose.LeftKnee.pitch :: number, -45, 1e-9)
		expect.near(keys[2].pose.RightKnee.pitch :: number, -5, 1e-9)
		expect.near(keys[3].pose.LeftKnee.pitch :: number, -15, 1e-9)
		expect.near(keys[4].pose.RightKnee.pitch :: number, -5, 1e-9)
		expect.near(keys[2].pose.LeftHip.pitch :: number, 0, 1e-9)
		expect.near(keys[2].pose.LeftAnkle.pitch :: number, -30, 1e-9)
		expect.near(flat.LeftKnee.pitch :: number, -5, 1e-9)
		expect.near(PoseMath.expand(anim.Poses.DiveHandsUnder).RightKnee.pitch :: number, -5, 1e-9)
		-- sampling: nil outside, ease-in (less than halfway at half time), bounce peak, settled at the end
		expect.equal(PoseMath.sampleEased(keys, 0.3), nil)
		expect.equal(PoseMath.sampleEased(keys, 0.51), nil)
		local mid = PoseMath.sampleEased(keys, 0.355) :: any
		expect.near(mid.LeftKnee.pitch, -45 + 40 * 0.25, 1e-9)
		local peak = PoseMath.sampleEased(keys, 0.39 + 0.12 * PoseMath.DiveLegBouncePeak) :: any
		expect.near(peak.LeftKnee.pitch, -15, 1e-6)
		-- every sample stays inside §8
		for t = 0.32, 0.51, 0.005 do
			local p = PoseMath.sampleEased(keys, t)
			if p then
				local _, clamped = PoseMath.clampPose(p)
				expect.equal(#clamped, 0, `leg sample {t} clamped`)
			end
		end
		-- a dive too short for the bounce drops the keys past the recovery start
		local short = PoseMath.diveLegKeys(0.75, phases, legs, land, flat)
		for _, k in short do
			expect.truthy(
				k.t <= PoseMath.diveKeys(0.75, phases)[6].t,
				"short dive leg keys before the recovery"
			)
		end
		expect.truthy(#short < 4, "short dive cuts the bounce")
	end)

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
				"DiveFlight",
				"DiveLand",
				"DiveSlide",
				"DiveHandsUnder",
				"DivePush",
				"BlockReady",
				"BlockLanding",
			}
		do
			local pose = PoseMath.expand(Config.Anim.Poses[name])
			local _, a = PoseMath.clampPose(pose)
			local _, b = PoseMath.clampPose(PoseMath.mirror(pose))
			expect.equal(#a + #b, 0, `{name} clamped`)
		end
	end)

	test(
		"R-016 takeoffShot: standing jump at the net blocks, approach or away from the net does not",
		function()
			expect.equal(PoseMath.takeoffShot(true, false), "BlockTakeoff")
			expect.equal(PoseMath.takeoffShot(true, true), "Takeoff")
			expect.equal(PoseMath.takeoffShot(false, false), "Takeoff")
			expect.equal(PoseMath.takeoffShot(false, true), "Takeoff")
		end
	)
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

	test("T-053 shuffle: phase 0.25 moving forward puts the lead (left) hip HipSwing forward", function()
		local d = PoseMath.shuffle(0.25, 1, 0, 1, SHUFFLE)
		expect.near(d.LeftHip.pitch :: number, SHUFFLE.HipSwing, 1e-9)
		expect.near(d.RightHip.pitch :: number, -SHUFFLE.HipSwing, 1e-9)
		expect.near(d.LeftHip.roll :: number, 0, 1e-9)
		expect.near(d.RightHip.roll :: number, 0, 1e-9)
		-- strike: Root bob at its lowest
		expect.vecNear(d.Root.offset :: Vector3, Vector3.new(0, -SHUFFLE.RootBob, 0), 1e-9)
		-- mid-swing of the left leg (phase 0): knee lift on the left only, no bob
		local m = PoseMath.shuffle(0, 1, 0, 1, SHUFFLE)
		expect.near(m.LeftKnee.pitch :: number, -SHUFFLE.KneeLift, 1e-9)
		expect.near(m.RightKnee.pitch :: number, 0, 1e-9)
		expect.vecNear(m.Root.offset :: Vector3, Vector3.zero, 1e-9)
		-- moving back swings the other way
		local b = PoseMath.shuffle(0.25, -1, 0, 1, SHUFFLE)
		expect.near(b.LeftHip.pitch :: number, -SHUFFLE.HipSwing, 1e-9)
	end)

	test("T-053 shuffle: sideways rolls the lead leg only, no pitch swing", function()
		for i = 0, 15 do
			local phase = i / 16
			local r = PoseMath.shuffle(phase, 0, 1, 1, SHUFFLE)
			expect.near(r.LeftHip.roll :: number, 0, 1e-9, `right move, left roll @ {phase}`)
			expect.truthy((r.RightHip.roll :: number) >= 0, `right move, right roll @ {phase}`)
			expect.near(r.LeftHip.pitch :: number, 0, 1e-9)
			local l = PoseMath.shuffle(phase, 0, -1, 1, SHUFFLE)
			expect.near(l.RightHip.roll :: number, 0, 1e-9, `left move, right roll @ {phase}`)
			expect.truthy((l.LeftHip.roll :: number) >= 0, `left move, left roll @ {phase}`)
		end
		-- the lead leg is planted wide at its strike (right strikes at 0.75)
		expect.near(PoseMath.shuffle(0.75, 0, 1, 1, SHUFFLE).RightHip.roll :: number, SHUFFLE.HipRoll, 1e-9)
		expect.near(PoseMath.shuffle(0.25, 0, -1, 1, SHUFFLE).LeftHip.roll :: number, SHUFFLE.HipRoll, 1e-9)
	end)

	test("T-053 shuffle: speed 0 -> zero offsets; weight ramps and settles without a pop", function()
		local w = PoseMath.shuffleWeight(0, SHUFFLE.FadeSpeed)
		expect.equal(w, 0)
		expect.equal(next(PoseMath.shuffle(0.25, 1, 0, w, SHUFFLE)), nil)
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
		-- phase: 9.6 studs/s over 1 s on a 4-stud cycle = 2.4 cycles -> 0.4
		local phase = 0
		for _ = 1, 60 do
			phase = PoseMath.shufflePhase(phase, 9.6, 1 / 60, SHUFFLE.CycleLength)
		end
		expect.near(phase, 0.4, 1e-6)
	end)

	test("T-053 shuffle: foot spacing never below 0.8 x the hold width over a sampled cycle", function()
		for _, holdName in { "Stance", "Ready", "BlockReady", "SetReady" } do
			local hold = PoseMath.expand(Config.Anim.Poses[holdName])
			local width = PoseMath.footSpacing(hold, 0.5, 1.2, 1.2)
			expect.truthy(width > 0, `{holdName} width`)
			for _, dir in
				{ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 0.7071, 0.7071 }, { -0.7071, -0.7071 } }
			do
				for i = 0, 31 do
					local d = PoseMath.shuffle(i / 32, dir[1], dir[2], 1, SHUFFLE)
					local spacing = PoseMath.footSpacing(PoseMath.addRaw(hold, d), 0.5, 1.2, 1.2)
					expect.truthy(
						spacing >= 0.8 * width,
						`{holdName} dir {dir[1]},{dir[2]} phase {i / 32}: {spacing} < 0.8 x {width}`
					)
				end
			end
			local _, clamped =
				PoseMath.clampPose(PoseMath.addRaw(hold, PoseMath.shuffle(0.25, 1, 0, 1, SHUFFLE)))
			expect.equal(#clamped, 0, `{holdName} + shuffle clamped`)
		end
	end)
end
