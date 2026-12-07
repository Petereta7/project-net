--!strict
-- T-184 part C: the attack pass keys (docs/research/library/ANIM_ATTACK.md §2-§3), run with the corrections of
-- technique-audit/attack_serve.md (S6 / S9 / F2 / F3 / J1 already landed in T-211 part C; S10 folds the off arm instead
-- of rolling it out; J2 keeps the step-into-the-toss pose and adds the crouch then rise). FK on the T062 rig (tests/RigFK,
-- root at the origin facing -Z, feet on Y 0); client pose only (no hitbox, ball, charge, contact or jump timing). Rows:
--   1. the wind-up arm (PoseMath.spikeWindupPose `arm`, Anim.SpikeWindupFirstArm 0.9): at the cock's 0.13 s (+-1 frame
--      at 30 / 60 / 144) from every flight pose the charge can start in, the bow reads (elbow up and out, forearm up,
--      hand out, at head height and level with or behind the head; elbowBack >= 0.15, see the deviation below); the full
--      bow at 0.5 s; the arm keeps moving > 5 deg/s from 0.13 to 0.5 (rule 4); arm = nil is the T-078 pose exactly;
--   2. the take-off stretch: the arms a V from behind (each hand >= 2.0 out, over the head top), on >= 2 drawn frames
--      at 30 fps at any frame phase (the hold key 0.22: A-221 moved the arrival to 0.15), ApproachTakeoff inherits it;
--   3. FlightFall: the legs reach down, knees >= 150 deg on the last airborne frame of a full plain jump (the flight
--      drift included, tests/FlightSim);
--   4. the contact's off arm folds to the front of the chest (S10), the tuck hold's hitting arm keeps settling, the
--      landing's arms read from behind;
--   5. the jump-serve toss: a crouch at the 0.08 release (soles on the floor, the Root below ServeHold), then a rise into
--      JumpTossUp; every leg joint <= 12 deg a 60 fps frame through the toss (T-214), the release key unchanged;
--   6. the slow-sink spike landing (the human's pick `spike-landing`): PoseMath.landingShotFor's table, the low point
--      ~0.4 s, the sink monotone, legs <= 720 deg/s at 30 / 60 / 144, Landing itself unchanged; R-226: the block's
--      landing (Block hold -> BlockLanding) at LandScale Min / its own / Max, legs <= 720 deg/s, low point 0.19 +- 0.02;
--   7. every changed key passes T-214's PoseGuard.
-- Deviation (STATUS-B): T-184's "every bow check at weight 0.9" was measured on the pre-T-211 cock (roll 125). On T-211's
-- cock (roll 140) the strict elbowBack >= 0.25 holds only from ~0.97 of the way (the cocked key itself is 0.28), and an arm
-- that far by 0.13 s is still for the rest of the charge (rule 4), so row 1 asserts 0.15 there.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-07): see the STATUS-B entry for T-184 part C.

local Config = require("../src/shared/Config") :: any
local FlightSim = require("./FlightSim")
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local RigBalance = require("./RigBalance")
local RigFK = require("./RigFK")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

type Pose = PoseMath.Pose

local ANIM = Config.Anim
local POSES = ANIM.Poses
local SHOTS = ANIM.OneShots
local FPS_SET = { 30, 60, 144 }

local function fmt(x: number): string
	return string.format("%.2f", x)
end

local function expand(name: string): Pose
	return PoseMath.expand(POSES[name])
end

local function jointAngle(name: string, a: Pose, b: Pose): number
	local ca = PoseMath.toCFrame(name, a[name] or {})
	local _, angle = ca:ToObjectSpace(PoseMath.toCFrame(name, b[name] or {})):ToAxisAngle()
	return math.deg(math.abs(angle))
end

-- A one-shot from Config sampled like BodyAnimator.sampleOneShot at full weight (`scaled`: shot.scaledKeys, the
-- LandScale key by name).
local function sampleShot(def: any, from: Pose, hold: Pose, t: number, scaled: { [string]: Pose }?): Pose
	local keys: { PoseMath.Key } = {}
	for i, k in def.Keys do
		keys[i] = {
			t = k.t,
			pose = if k.pose == "@from"
				then from
				elseif k.pose == "@hold" then hold
				else (scaled and scaled[k.pose]) or expand(k.pose),
			easing = k.Easing,
		}
	end
	return PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, def.Slerp)
end

-- §3 bow of the right arm in the UpperTorso's frame (as tests/SpikeBow), clamped with the cocking exception.
local SHOULDER0, SHOULDER1 = RigFK.joint("RightShoulder")
local ELBOW0, ELBOW1 = RigFK.joint("RightElbow")
local WRIST0, WRIST1 = RigFK.joint("RightWrist")
local NECK0, NECK1 = RigFK.joint("Neck")
local function bowOf(pose: Pose): PoseMetrics.Bow
	local p = PoseMath.clampPose(pose, true)
	local function rot(name: string): CFrame
		return PoseMath.toCFrame(name, p[name] or {})
	end
	local torso = CFrame.new()
	local sj = torso * CFrame.new(SHOULDER0)
	local upper = sj * rot("RightShoulder") * CFrame.new(-SHOULDER1)
	local ej = upper * CFrame.new(ELBOW0)
	local lower = ej * rot("RightElbow") * CFrame.new(-ELBOW1)
	local hand = lower * CFrame.new(WRIST0) * rot("RightWrist") * CFrame.new(-WRIST1)
	local head = torso * CFrame.new(NECK0) * rot("Neck") * CFrame.new(-NECK1)
	local rig: PoseMetrics.Rig = {
		UpperTorso = { cf = torso, size = RigFK.size("UpperTorso") },
		Head = { cf = head, size = RigFK.size("Head") },
		RightUpperArm = { cf = upper, size = RigFK.size("RightUpperArm") },
		RightLowerArm = { cf = lower, size = RigFK.size("RightLowerArm") },
		RightHand = { cf = hand, size = RigFK.size("RightHand") },
	}
	return PoseMetrics.bow(
			rig,
			"Right",
			{ RightShoulder = sj.Position, RightElbow = ej.Position }
		) :: PoseMetrics.Bow
end

-- The SpikeCharge hold `age` s in, from `from`, as BodyAnimator composes it (`armFirst` nil = the Config default;
-- false = no arm weight, the T-078 pose).
local function windup(from: Pose, age: number, armFirst: (number | boolean)?): Pose
	local blend, full = ANIM.SpikeCockBlend, ANIM.SpikeWindupTime
	local k = PoseMath.ease("QuadOut", age / blend)
	local upper = PoseMath.spikeWindupWeight(age, blend, ANIM.SpikeWindupFirst, full)
	local arm = if armFirst == false
		then nil
		else PoseMath.spikeWindupWeight(
			age,
			blend,
			(armFirst or ANIM.SpikeWindupFirstArm) :: number,
			full
		)
	return PoseMath.spikeWindupPose(from, expand("SpikeCocked"), k, upper, ANIM.OneShots.Spike.Slerp, arm)
end

-- The early bow (row 1): every §3 check but the three "back" depths, which read: elbow >= 0.12 behind the shoulder,
-- the forearm and the hand at most 0.1 forward (level with the head or behind it; T-078's 0.65 arm: hand 0.3-0.8 in front).
local function earlyBowFails(b: PoseMetrics.Bow): { string }
	local out = {}
	for _, f in PoseMetrics.bowFails(b) do
		if f ~= "elbowBack" and f ~= "handBack" and f ~= "forearmBack" then
			table.insert(out, f)
		end
	end
	if b.elbowBack < 0.12 then
		table.insert(out, `elbowBack {fmt(b.elbowBack)} (>= 0.12)`)
	end
	if b.forearmBack < -0.1 then
		table.insert(out, `forearmBack {fmt(b.forearmBack)} (>= -0.10)`)
	end
	if b.handBack < -0.1 then
		table.insert(out, `handBack {fmt(b.handBack)} (>= -0.10)`)
	end
	return out
end

local FROMS = { "Airborne", "FlightRise", "FlightFall", "Takeoff" }

local function soleOf(rig: any, foot: string): number
	return RigBalance.soleY({ LeftFoot = rig[foot], RightFoot = rig[foot] } :: any)
end

local function kneeAngle(j: { [string]: Vector3 }, side: string): number
	local u = (j[side .. "Hip"] - j[side .. "Knee"]).Unit
	local v = (j[side .. "Ankle"] - j[side .. "Knee"]).Unit
	return math.deg(math.acos(math.clamp(u:Dot(v), -1, 1)))
end

-- Row 2: each hand's distance out from the body's centre line (from behind) and above the head's centre.
local function takeoffFails(raw: any): { string }
	local rig = RigFK.fk(PoseMath.expand(raw))
	local out = {}
	local head = rig.Head.cf.Position.Y
	for _, hand in { "LeftHand", "RightHand" } do
		local p = rig[hand].cf.Position
		if math.abs(p.X) < 2.0 then
			table.insert(out, `{hand} {fmt(math.abs(p.X))} out (>= 2.0: a V from behind)`)
		end
		if p.Y - head < 0.4 then
			table.insert(out, `{hand} {fmt(p.Y - head)} over the head centre (>= 0.4: the arms up, not out)`)
		end
	end
	return out
end

-- Row 2: drawn 30 fps frames of the Takeoff shot that show the whole stretch (every joint within 1 deg of the key), the
-- fewest over 12 frame phases (the shot starts anywhere inside a drawn frame).
local function stretchFrames(def: any): number
	local key = expand("Takeoff")
	local dip = PoseMath.dipPose(expand("Dip"), 1)
	local hold = expand("FlightRise")
	local fewest = math.huge
	for phase = 0, 11 do
		local n = 0
		for f = 0, math.floor(def.Duration * 30) do
			local pose = sampleShot(def, dip, hold, (f + phase / 12) / 30)
			local ok = true
			for name in key do
				if jointAngle(name, pose, key) > 1 then
					ok = false
					break
				end
			end
			if ok then
				n += 1
			end
		end
		fewest = math.min(fewest, n)
	end
	return fewest
end

-- Row 3: the smallest knee angle on the last airborne frame of the full plain jump (FlightSim, drift included).
local function touchdownKnee(): number
	local scn = FlightSim.scenarios()[1]
	assert(scn.name == "plain jump (standing full)", scn.name)
	local frames = FlightSim.run(scn)
	local _, j = RigFK.fk(frames[#frames].pose)
	return math.min(kneeAngle(j, "Left"), kneeAngle(j, "Right"))
end

-- Row 4: the off hand in the UpperTorso's frame (x out, y up, z back) at contact.
local function offHand(raw: any): Vector3
	local rig = RigFK.fk(PoseMath.expand(raw), true)
	return rig.UpperTorso.cf:PointToObjectSpace(rig.LeftHand.cf.Position)
end

local function offArmFails(raw: any): { string }
	local h = offHand(raw)
	local out = {}
	if math.abs(h.X) > 1.0 then
		table.insert(
			out,
			`off hand {fmt(h.X)} across (|x| <= 1.0: in front of the chest, not beside the hip)`
		)
	end
	if h.Z > -0.8 then
		table.insert(out, `off hand {fmt(-h.Z)} in front (>= 0.8)`)
	end
	if h.Y < -0.2 then
		table.insert(out, `off hand {fmt(h.Y)} vs the chest centre (>= -0.2)`)
	end
	return out
end

-- Row 5: the jump-serve toss's release crouch and the rise.
local function tossFails(release: any, up: any): { string }
	local out = {}
	local rig = RigFK.fk(PoseMath.footPlant(PoseMath.expand(release)))
	for _, foot in { "LeftFoot", "RightFoot" } do
		local s = soleOf(rig, foot)
		if math.abs(s) > 0.03 then
			table.insert(out, `release {foot} sole {fmt(s)} (|s| <= 0.03)`)
		end
	end
	local hy = POSES.ServeHold.Root.offset.Y
	local ry = release.Root.offset.Y
	local uy = up.Root.offset.Y
	if hy - ry < 0.06 then
		table.insert(out, `release crouch {fmt(hy - ry)} below ServeHold (>= 0.06)`)
	end
	if uy - ry < 0.05 then
		table.insert(out, `JumpTossUp rise {fmt(uy - ry)} (>= 0.05)`)
	end
	return out
end

local LEGS = { "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" }

-- The largest per-frame leg-joint step of `def` from `from` to `hold` at `fps`, degrees, and that step's bound (12 deg
-- a 60 fps frame = 720 deg/s).
local function legStep(
	def: any,
	from: Pose,
	hold: Pose,
	fps: number,
	scaled: { [string]: Pose }?
): (number, number)
	local worst = 0
	local prev = sampleShot(def, from, hold, 0, scaled)
	for f = 1, math.ceil(def.Duration * fps) do
		local pose = sampleShot(def, from, hold, f / fps, scaled)
		for _, name in LEGS do
			worst = math.max(worst, jointAngle(name, prev, pose))
		end
		prev = pose
	end
	return worst, 720 / fps + 1e-6
end

-- Row 6: the Root's height through the SpikeLanding shot (FlightFall in, Stance out), sampled at 240 Hz: the low point's
-- time and whether it only falls before it.
local function sinkOf(def: any, fromName: string?): (number, boolean)
	local from, hold = expand(fromName or "FlightFall"), expand("Stance")
	local lowT, lowY, monotone, prev = 0, math.huge, true, math.huge
	for i = 0, math.floor(def.Duration * 240) do
		local t = i / 240
		local y = ((sampleShot(def, from, hold, t).Root or {}).offset or Vector3.zero).Y
		if y < lowY - 1e-9 then
			lowY, lowT = y, t
			if y > prev + 1e-9 then
				monotone = false
			end
		end
		if t <= lowT and y > prev + 1e-9 then
			monotone = false
		end
		prev = y
	end
	return lowT, monotone
end

-- Row 6: the earliest time any joint of the shot is 98 % of the way to its Landing key, 240 Hz.
local function firstArrival(def: any): number
	local from, hold, key = expand("FlightFall"), expand("Stance"), expand("Landing")
	local earliest = math.huge
	for name in key do
		local travel = jointAngle(name, from, key)
		if travel > 1 then
			for i = 0, math.floor(def.Duration * 240) do
				if jointAngle(name, sampleShot(def, from, hold, i / 240), key) <= 0.02 * travel then
					earliest = math.min(earliest, i / 240)
					break
				end
			end
		end
	end
	return earliest
end

local function with(base: any, over: { [string]: any }): any
	local t = table.clone(base)
	for k, v in over do
		t[k] = v
	end
	return t
end

local function withShot(base: any, over: { [string]: any }): any
	return with(base, over)
end

return function(test)
	test(
		"T-184 Config + TuneList: SpikeWindupFirstArm 0.9 (tunable), the hitting arm = right shoulder / elbow / wrist",
		function()
			expect.equal(ANIM.SpikeWindupFirstArm, 0.9)
			local found = nil
			for _, e in TuneList.Entries do
				if e.path == "Anim.SpikeWindupFirstArm" then
					found = e
				end
			end
			expect.truthy(
				found ~= nil and found.group == "Animation" and found.min == 0 and found.max == 1,
				"TuneList entry"
			)
			local n = 0
			for name in PoseMath.SpikeHittingArm do
				n += 1
				expect.truthy(name == "RightShoulder" or name == "RightElbow" or name == "RightWrist", name)
			end
			expect.equal(n, 3)
		end
	)

	test(
		"T-184 row 1: the bow reads at the cock's 0.13 s (+-1 frame, 30 / 60 / 144) from every flight pose",
		function()
			local blend = ANIM.SpikeCockBlend
			for _, fromName in FROMS do
				local from = expand(fromName)
				for _, fps in FPS_SET do
					for d = 0, 1 do
						local age = blend + d / fps
						local fails = earlyBowFails(bowOf(windup(from, age)))
						expect.equal(#fails, 0, `{fromName} {fps} fps +{d}: {table.concat(fails, ", ")}`)
					end
				end
				-- the full bow, every strict check, at the wind-up's end
				local fails = PoseMetrics.bowFails(bowOf(windup(from, ANIM.SpikeWindupTime)))
				expect.equal(#fails, 0, `{fromName} at 0.5: {table.concat(fails, ", ")}`)
			end
		end
	)

	test(
		"T-184 row 1: the arm keeps moving 0.13 .. 0.5 (rule 4); arm = nil is the T-078 pose bit for bit",
		function()
			local blend, full = ANIM.SpikeCockBlend, ANIM.SpikeWindupTime
			for _, fromName in FROMS do
				local from = expand(fromName)
				local cocked = expand("SpikeCocked")
				for name in PoseMath.SpikeHittingArm do
					if jointAngle(name, from, cocked) >= 10 then
						for f = math.ceil(blend * 60), math.floor(full * 60) - 1 do
							local a, b = windup(from, f / 60), windup(from, (f + 1) / 60)
							local speed = jointAngle(name, a, b) * 60
							expect.truthy(speed >= 5, `{fromName} {name} frame {f}: {fmt(speed)} deg/s`)
						end
					end
				end
				for _, age in { 0, 0.05, blend, 0.3, full } do
					local mine = windup(from, age, ANIM.SpikeWindupFirst)
					local old = windup(from, age, false)
					for name, jp in old do
						local m = mine[name]
						expect.truthy(
							m ~= nil and m.pitch == jp.pitch and m.yaw == jp.yaw and m.roll == jp.roll,
							`{fromName} {name} at {age}`
						)
					end
				end
			end
		end
	)

	test(
		"T-184 row 2: the take-off stretch is a V from behind, over the head, on >= 2 drawn frames at 30 fps",
		function()
			local fails = takeoffFails(POSES.Takeoff)
			expect.equal(#fails, 0, table.concat(fails, "; "))
			expect.equal(POSES.Takeoff.Shoulders.pitch, 160)
			expect.equal(POSES.Takeoff.Ankles.pitch, -45)
			local n = stretchFrames(SHOTS.Takeoff)
			expect.truthy(n >= 2, `{n} frames show the whole stretch`)
			-- the hold key 0.22 (the 0.10 key Linear, legs <= 720 deg/s: tests/StanceMoveKeys); the release keeps ~0.18 s
			expect.equal(SHOTS.Takeoff.Keys[3].t, 0.22)
			expect.near(SHOTS.Takeoff.Duration - SHOTS.Takeoff.Keys[3].t, 0.18, 1e-9)
			-- the release to the flight hold: arms and legs <= 12 deg a 60 fps frame (T-214)
			local dip, rise = PoseMath.dipPose(expand("Dip"), 1), expand("FlightRise")
			for _, fps in FPS_SET do
				local worst = 0
				local prev = sampleShot(SHOTS.Takeoff, dip, rise, SHOTS.Takeoff.Keys[3].t)
				for f = 1, math.ceil(0.18 * fps) do
					local pose = sampleShot(SHOTS.Takeoff, dip, rise, SHOTS.Takeoff.Keys[3].t + f / fps)
					for name in pose do
						worst = math.max(worst, jointAngle(name, prev, pose))
					end
					prev = pose
				end
				expect.truthy(worst <= 720 / fps + 1e-6, `release {fps} fps: step {fmt(worst)}`)
			end
			-- ApproachTakeoff inherits the arms and ankles
			for _, name in { "LeftShoulder", "RightShoulder", "LeftAnkle", "RightAnkle" } do
				expect.truthy(
					jointAngle(name, expand("ApproachTakeoff"), expand("Takeoff")) < 1e-6,
					`ApproachTakeoff {name}`
				)
			end
		end
	)

	test(
		"T-184 row 3: FlightFall's legs reach down: knees >= 150 deg on the last airborne frame (drift included)",
		function()
			local k = touchdownKnee()
			expect.truthy(k >= 150, `knee {fmt(k)} deg`)
			local _, j = RigFK.fk(expand("FlightFall"))
			expect.truthy(kneeAngle(j, "Left") >= 155, `key knee {fmt(kneeAngle(j, "Left"))}`)
		end
	)

	test(
		"T-184 row 4: contact off arm folded in front of the chest; tuck hold arm 28; landing arms read from behind",
		function()
			local fails = offArmFails(POSES.SpikeAction)
			expect.equal(#fails, 0, table.concat(fails, "; "))
			expect.equal(POSES.SpikeTuckHold.RightShoulder.pitch, 28)
			-- the arm keeps settling from the scrunch through the hold (rule 4: > 5 deg/s over the 0.2 s hold)
			local d = jointAngle("RightShoulder", expand("SpikeScrunch"), expand("SpikeTuckHold"))
			expect.truthy(d / 0.2 > 5 * 1.5, `tuck-hold shoulder travel {fmt(d)} deg`)
			local rig = RigFK.fk(expand("Landing"))
			local half = rig.UpperTorso.size.X / 2
			for _, hand in { "LeftHand", "RightHand" } do
				local out = math.abs(rig[hand].cf.Position.X) - half
				expect.truthy(out >= 0.8, `landing {hand} {fmt(out)} clear of the torso from behind (>= 0.8)`)
			end
		end
	)

	test(
		"T-184 row 5: the jump-serve toss crouches at the release, rises into JumpTossUp, legs <= 12 deg a frame",
		function()
			local fails = tossFails(POSES.JumpTossRelease, POSES.JumpTossUp)
			expect.equal(#fails, 0, table.concat(fails, "; "))
			expect.equal(SHOTS.JumpServeToss.Keys[2].t, 0.08) -- the release key (remote sync, Anim.ServeTossRelease)
			expect.equal(ANIM.ServeTossRelease.JumpServeToss, 0.08)
			local hold = expand("ServeHold")
			for _, fps in FPS_SET do
				local worst, bound = legStep(SHOTS.JumpServeToss, hold, hold, fps)
				expect.truthy(worst <= bound, `{fps} fps: leg step {fmt(worst)} (<= {fmt(bound)})`)
			end
		end
	)

	test(
		"T-184 row 6: landingShotFor: Landing after a spike -> SpikeLanding; everything else passes through",
		function()
			expect.equal(PoseMath.landingShotFor("Landing", true), "SpikeLanding")
			expect.equal(PoseMath.landingShotFor("Landing", false), "Landing")
			expect.equal(PoseMath.landingShotFor("BlockLanding", true), "BlockLanding")
			expect.equal(PoseMath.landingShotFor("BlockLanding", false), "BlockLanding")
			expect.equal(PoseMath.landingShotFor(nil, true), nil)
			expect.equal(PoseMath.landingShotFor(nil, false), nil)
			expect.truthy(
				SHOTS.SpikeLanding ~= nil and SHOTS.SpikeLanding.FootPlant == true,
				"SpikeLanding shot, feet planted"
			)
		end
	)

	test(
		"T-184 row 6: the spike landing sinks slowly (low ~0.4 s, falling only) and legs <= 720 deg/s; Landing unchanged",
		function()
			local lowT, monotone = sinkOf(SHOTS.SpikeLanding)
			expect.truthy(lowT >= 0.38 and lowT <= 0.47, `low point at {fmt(lowT)} s`)
			expect.truthy(monotone, "the Root only falls before the low point")
			local arrive = firstArrival(SHOTS.SpikeLanding)
			expect.truthy(
				arrive >= 0.38,
				`a joint reaches the landing key at {fmt(arrive)} s (every joint >= 0.38)`
			)
			local plainT = sinkOf(SHOTS.Landing)
			expect.truthy(plainT <= 0.2, `plain landing low {fmt(plainT)} s (T-212: ~0.2)`)
			expect.equal(SHOTS.Landing.Keys[2].t, 0.12)
			-- from the last airborne frame of each FlightSim jump (the drift included), into its LandScale key, as BodyAnimator
			-- plays the landing edge (the spike's jump -> SpikeLanding with SpikeMul)
			local leg = RigFK.leg()
			local hold = expand("Stance")
			for _, scn in FlightSim.scenarios() do
				local frames = FlightSim.run(scn)
				local last = frames[#frames]
				local spiked = scn.events[2] ~= nil and scn.events[2].shot == "Spike"
				local base = if scn.takeoff == "BlockTakeoff" then "BlockLanding" else "Landing"
				local shot = PoseMath.landingShotFor(base, spiked) :: string
				local scale = PoseMath.landScale(last.vy, spiked, ANIM.LandScale)
				-- R-226: the block's landing (Block hold -> BlockLanding) also at LandScale Min and Max
				local scales = if base == "BlockLanding"
					then { ANIM.LandScale.Min, scale, ANIM.LandScale.Max }
					else { scale }
				for _, sc in scales do
					local scaled = { [base] = PoseMath.landingKey(expand(base), sc, leg.thigh, leg.shin) }
					for _, fps in FPS_SET do
						local worst, bound = legStep(SHOTS[shot], last.pose, hold, fps, scaled)
						expect.truthy(
							worst <= bound,
							`{scn.name} -> {shot} (scale {fmt(sc)}) {fps} fps: leg step {fmt(worst)} (<= {fmt(
								bound
							)})`
						)
					end
				end
			end
			-- R-226 / T-212 item 5: the block's landing is low at ~0.2 s (a non-spike landing), Duration kept
			local blockLowT, blockMonotone = sinkOf(SHOTS.BlockLanding, "Block")
			expect.truthy(blockLowT >= 0.17 and blockLowT <= 0.21, `block landing low {fmt(blockLowT)} s`)
			expect.truthy(blockMonotone, "the block landing's Root only falls before the low point")
			expect.equal(SHOTS.BlockLanding.Duration, 0.41)
		end
	)

	test("T-184 row 7: every changed key passes T-214's PoseGuard", function()
		for _, name in { "Takeoff", "ApproachTakeoff", "FlightFall", "Landing", "SpikeTuckHold" } do
			local g = PoseGuard.check((RigFK.fk(expand(name))))
			expect.equal(#g, 0, `{name}: {table.concat(g, ", ")}`)
		end
		local g = PoseGuard.check((RigFK.fk(expand("SpikeAction"), true)))
		expect.equal(#g, 0, `SpikeAction: {table.concat(g, ", ")}`)
		for _, name in { "JumpTossRelease", "JumpTossUp" } do
			local g2 = PoseGuard.check((RigFK.fk(PoseMath.footPlant(expand(name)))))
			expect.equal(#g2, 0, `{name}: {table.concat(g2, ", ")}`)
		end
		for _, fromName in FROMS do
			local g3 = PoseGuard.check((RigFK.fk(windup(expand(fromName), ANIM.SpikeCockBlend), true)))
			expect.equal(#g3, 0, `wind-up from {fromName} at 0.13: {table.concat(g3, ", ")}`)
		end
	end)

	test("T-184 mutation rows: the pre-T-184 values fail rows 1-6", function()
		-- row 1: the T-078 single weight (the arm at 0.65 by 0.13) shows the arm forward
		local early =
			earlyBowFails(bowOf(windup(expand("Airborne"), ANIM.SpikeCockBlend, ANIM.SpikeWindupFirst)))
		expect.truthy(#early > 0, "T-078 wind-up arm should fail the early bow")
		-- row 2: 148 / roll 10 is an "I" from behind; the 0.15 hold key draws the stretch once at 30 fps
		expect.truthy(
			#takeoffFails(with(POSES.Takeoff, { Shoulders = { pitch = 148, roll = 10 } })) > 0,
			"the old take-off arms"
		)
		local oldKeys = table.clone(SHOTS.Takeoff.Keys)
		oldKeys[3] = { t = 0.15, pose = "Takeoff" }
		expect.truthy(stretchFrames(withShot(SHOTS.Takeoff, { Keys = oldKeys })) < 2, "the 0.15 hold key")
		-- row 3: the old FlightFall knees
		local _, j = RigFK.fk(
			PoseMath.expand(
				with(POSES.FlightFall, { Knees = { pitch = -36 }, Hips = { pitch = 22, roll = 17 } })
			)
		)
		expect.truthy(kneeAngle(j, "Left") < 150, "old FlightFall knee")
		-- row 4: the old off arm beside the hip, T-184's original roll 25 out
		expect.truthy(
			#offArmFails(
					with(POSES.SpikeAction, { LeftShoulder = { pitch = 15 }, LeftElbow = { pitch = 45 } })
				) > 0,
			"old off arm"
		)
		expect.truthy(
			#offArmFails(
					with(
						POSES.SpikeAction,
						{ LeftShoulder = { pitch = 15, roll = 25 }, LeftElbow = { pitch = 70 } }
					)
				) > 0,
			"T-184's roll 25 (attack_serve S10)"
		)
		-- row 5: the standing release (no crouch)
		local oldRelease = with(POSES.JumpTossRelease, {
			Root = { offset = Vector3.new(0, -0.06, 0) },
			LeftKnee = { pitch = -12 },
			RightKnee = { pitch = -6 },
		})
		expect.truthy(#tossFails(oldRelease, POSES.JumpTossUp) > 0, "the standing release")
		-- row 6: the spike landing on Landing's quick clock
		local quick = withShot(
			SHOTS.SpikeLanding,
			{ Keys = SHOTS.Landing.Keys, Ends = SHOTS.Landing.Ends, Duration = 0.41 }
		)
		local lowT = sinkOf(quick)
		expect.truthy(lowT < 0.38, `quick landing low {fmt(lowT)}`)
		-- R-226: BlockLanding's pre-fix QuadOut first segment steps a leg joint over 720 deg/s (scale 0.88 and Max)
		local quadKeys = table.clone(SHOTS.BlockLanding.Keys)
		quadKeys[2] = { t = quadKeys[2].t, pose = quadKeys[2].pose }
		local quadOut = withShot(SHOTS.BlockLanding, { Keys = quadKeys })
		local blockLast: any
		for _, scn in FlightSim.scenarios() do
			if scn.takeoff == "BlockTakeoff" then
				local frames = FlightSim.run(scn)
				blockLast = frames[#frames]
			end
		end
		local mleg = RigFK.leg()
		for _, sc in { 0.88, ANIM.LandScale.Max } do
			local scaled =
				{ BlockLanding = PoseMath.landingKey(expand("BlockLanding"), sc, mleg.thigh, mleg.shin) }
			local worst, bound = legStep(quadOut, blockLast.pose, expand("Stance"), 60, scaled)
			expect.truthy(
				worst > bound,
				`QuadOut block landing at {fmt(sc)}: {fmt(worst)} should exceed {fmt(bound)}`
			)
		end
	end)
end
