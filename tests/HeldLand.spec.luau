--!strict
-- A-251 (Q-196): a tap spike whose hit is still held at touchdown. The SpikeCharge hold's folded legs (knees -107) were
-- drawn to the floor, and the A-239 flatten (PoseMath.toeClear) turned their ankles ~90 deg in the last 3-4 airborne
-- frames (1600-2250 deg/s live). Now an airborne hold whose knees fold past Anim.HeldLand.Knee hands its legs (Hips /
-- Knees / Ankles) to the plain flight pose before the flatten (PoseMath.heldLandStep / heldLandLegs, <= HeldLand.Rate on
-- the widest leg gap); Root and the upper body keep the charge.
--
-- The rows replay BodyAnimator.stepCharacter's frames from the apex to 0.1 s after the grounded flag's flip: the
-- SpikeCharge hold (PoseMath.spikeWindupPose from the flight pose on screen at the press; the legs by the hold switch's
-- QuadOut over Anim.SpikeCockBlend), the A-251 legs blend toward PoseMath.flightPose at this frame's vy, the flight
-- drift, then the flatten at toeClearWeight(JumpMath.flagLandIn(...)); from the flip on, the Landing shot (no spike in
-- this jump) from the last drawn pose ("@from"), its LandScale key, "@hold" = the charge still held, foot-planted.
-- Bar: knees + ankles <= 720 deg/s (PoseGuard.jointStep / dt) from 0.15 s before the flip to 0.1 s after it (A-251).
-- Mutant: no blend (HeldLand.Knee past any knee) -> the flatten's ankle snap is back (fails the bar).

local Config = require("../src/shared/Config") :: any
local JumpMath = require("../src/shared/JumpMath")
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local Tune = require("../src/shared/Tune")
local RigFK = require("./RigFK")
local expect = require("./expect")
local fs = require("@lune/fs")

type Pose = PoseMath.Pose

local POSES: { [string]: Pose } = {}
for name, def in Config.Anim.Poses do
	POSES[name] = PoseMath.expand(def)
end
local G = 196.2
local FLIGHT: PoseMath.FlightPoses =
	{ rise = POSES.FlightRise, hang = POSES.Airborne, fall = POSES.FlightFall }
local FLIGHT_TUNE = Config.Anim.Flight
local DRIFT: PoseMath.FlightDriftParams = {
	Amp = FLIGHT_TUNE.Amp,
	Rate = FLIGHT_TUNE.Rate,
	HingeRate = FLIGHT_TUNE.HingeRate,
	HingeMax = FLIGHT_TUNE.HingeMax,
}
local SPIKE = Config.Anim.OneShots.Spike
local BAR, BEFORE, AFTER = PoseGuard.STEP_MAX * 60, 0.15, 0.1
local LEG = RigFK.leg()
local MEASURED = { "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" }
-- mutant switch: the start reads the drawn knees only (not the hold's target), so a late press starts it too late
local drawnOnly = false

-- the tap's float (7 = a standing tap, 9 = a running tap: its own cut), read from Tune at use time
local function floatOf(h: number): (number, number)
	local c = if h == Config.Jump.RunMinHeight
		then Tune.get("Jump.RunFloatGravityCut")
		else Tune.get("Jump.FloatGravityCut")
	return JumpMath.windowFromTime(Tune.get("Jump.FloatTime"), G, c), c
end

local function params(): PoseMath.HeldLandParams
	return {
		Knee = Tune.get("Anim.HeldLand.Knee"),
		Rate = Tune.get("Anim.HeldLand.Rate"),
		Lead = Tune.get("Anim.HeldLand.Lead"),
	}
end

-- the SpikeCharge hold `age` s after the press, from `from` (the flight pose on screen at the press)
local function chargeHold(from: Pose, age: number): Pose
	local blend = Tune.get("Anim.SpikeCockBlend")
	local k = PoseMath.ease("QuadOut", age / math.max(blend, 1e-3))
	local wind = PoseMath.spikeWindupWeight(
		age,
		blend,
		Tune.get("Anim.SpikeWindupFirst"),
		Tune.get("Anim.SpikeWindupTime")
	)
	local arm = PoseMath.spikeWindupWeight(
		age,
		blend,
		Tune.get("Anim.SpikeWindupFirstArm"),
		Tune.get("Anim.SpikeWindupTime")
	)
	return PoseMath.spikeWindupPose(from, POSES.SpikeCocked, k, wind, SPIKE.Slerp, arm)
end

local function landingAt(from: Pose, hold: Pose, s: number, t: number): Pose
	local def = Config.Anim.OneShots[PoseMath.landingShotFor("Landing", false) :: string]
	local key = PoseMath.landingKey(POSES.Landing, s, LEG.thigh, LEG.shin)
	local keys: { PoseMath.Key } = {}
	for i, k in def.Keys do
		keys[i] = {
			t = k.t,
			pose = if k.pose == "@from" then from elseif k.pose == "@hold" then hold else key,
			easing = k.Easing,
		}
	end
	return PoseMath.footPlant(PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, def.Slerp))
end

-- One touchdown: apex `h`, the charge pressed `press` s after the apex (negative = before it: the hold switch's age at
-- the apex), frames at `fps` from the apex at `phase` of a frame, the flag flipping once the root is <= `flagAt` above
-- the take-off height. Returns the worst knee / ankle rate in the bar's window, where, the worst from the blend's first
-- frame to the flip (info), and the blend's start (s before the flip; nil = never).
local function replay(
	h: number,
	press: number,
	fps: number,
	phase: number,
	flagAt: number
): (number, string, number, number?)
	local w, c = floatOf(h)
	local dt = 1 / fps
	local apexAir = JumpMath.airTime(h, G, w, c) / 2
	local from = PoseMath.flightPose(FLIGHT, 0, FLIGHT_TUNE.FullVy)
	type Frame = { pose: Pose, at: number, dt: number }
	local frames: { Frame } = {}
	local blendT: number? = nil
	local heldW = 0
	local k = 0
	local flipT: number? = nil
	local lastAir: Pose = from
	local s = 1
	while true do
		local t = (k + phase) * dt
		k += 1
		local up = h + JumpMath.riseAfter(0, t, G, w, c)
		local vy = JumpMath.vyAfter(0, t, G, w, c)
		local hold = chargeHold(from, t - press)
		if up > flagAt and not flipT then
			local flight = PoseMath.flightPose(FLIGHT, vy, FLIGHT_TUNE.FullVy)
			heldW = PoseMath.heldLandStep(
				heldW,
				if drawnOnly
					then PoseMath.kneeMin(hold)
					else math.min(PoseMath.kneeMin(hold), PoseMath.kneeMin(POSES.SpikeCocked)),
				JumpMath.flagLandIn(up, vy, G, w, c, Tune.get("Anim.ToeClearLift"), dt),
				Tune.get("Anim.ToeClearTime"),
				PoseMath.heldLandGap(hold, flight),
				dt,
				params()
			)
			if heldW > 0 and not blendT then
				blendT = t
			end
			local drift = PoseMath.flightDrift(apexAir + t, 0, 1, 1, DRIFT)
			local pose = PoseMath.addRaw(PoseMath.heldLandLegs(hold, flight, heldW), drift)
			local toe = PoseMath.toeClearWeight(
				JumpMath.flagLandIn(up, vy, G, w, c, Tune.get("Anim.ToeClearLift"), dt),
				Tune.get("Anim.ToeClearTime")
			)
			pose = PoseMath.toeClear(pose, toe)
			lastAir = pose
			table.insert(frames, { pose = pose, at = t, dt = dt })
		else
			if not flipT then
				flipT = t
				s = PoseMath.landScale(vy, false, Config.Anim.LandScale)
			end
			local land = landingAt(lastAir, PoseMath.footPlant(hold), s, t - (flipT :: number))
			table.insert(frames, { pose = land, at = t, dt = dt })
			if t > (flipT :: number) + AFTER then
				break
			end
		end
	end
	local flip = flipT :: number
	local worst, where, air = 0, "", 0
	for i = 2, #frames do
		local f, p = frames[i], frames[i - 1]
		local rel = f.at - flip
		for _, name in MEASURED do
			local r = PoseGuard.jointStep(name, (p.pose :: any)[name], (f.pose :: any)[name]) / f.dt
			if rel >= -BEFORE - 1e-9 and rel <= AFTER + 1e-9 and r > worst then
				worst, where = r, string.format("%s %+.3f s", name, rel)
			end
			if blendT and f.at > (blendT :: number) and rel < 0 and r > air then
				air = r
			end
		end
	end
	return worst, where, air, if blendT then flip - (blendT :: number) else nil
end

-- every case: h 7 / 9 x pressed 0.3 s before the apex (fully cocked) / at it / 0.1 s after x 30 / 60 / 144 fps x
-- 4 phases x flag 1.07 / 1.10 (R-233's measured flips)
local function sweep(): (number, string, number, number, number)
	local worst, where, air, early, late = 0, "", 0, math.huge, 0
	for _, h in { 7, 9 } do
		for _, press in { -0.3, 0, 0.1 } do
			for _, fps in { 30, 60, 144 } do
				for _, phase in { 0, 0.25, 0.5, 0.75 } do
					for _, flagAt in { 1.07, 1.1 } do
						local r, at, a, start = replay(h, press, fps, phase, flagAt)
						if r > worst then
							worst, where =
								r,
								string.format(
									"h %d press %+.1f %d fps phase %.2f flag %.2f %s",
									h,
									press,
									fps,
									phase,
									flagAt,
									at
								)
						end
						air = math.max(air, a)
						if start then
							early, late = math.min(early, start), math.max(late, start)
						end
					end
				end
			end
		end
	end
	return worst, where, air, early, late
end

return function(test)
	test("A-251: heldLandStep / kneeMin / heldLandGap / heldLandLegs rows", function()
		local p: PoseMath.HeldLandParams = { Knee = -90, Rate = 600, Lead = 0.02 }
		-- not started: knees not folded past Knee, or the flag not due yet
		expect.equal(PoseMath.heldLandStep(0, -80, 0.05, 0.08, 60, 1 / 60, p), 0)
		expect.equal(
			PoseMath.heldLandStep(0, -107, 0.3, 0.08, 60, 1 / 60, p),
			0,
			"due at 0.08 + 0.1 + 0.02 = 0.2"
		)
		-- starts at the due time and steps Rate / gap per s
		expect.near(PoseMath.heldLandStep(0, -107, 0.19, 0.08, 60, 1 / 60, p), 10 / 60, 1e-12)
		expect.near(PoseMath.heldLandStep(0, -107, 0.1, 0.08, 60, 0.01, p), 0.1, 1e-12)
		-- once started it completes, whatever the knees or the clock say
		expect.near(PoseMath.heldLandStep(0.5, -10, 5, 0.08, 60, 0.01, p), 0.6, 1e-12)
		expect.equal(PoseMath.heldLandStep(0.95, -10, 5, 0.08, 60, 0.1, p), 1)
		expect.equal(PoseMath.heldLandStep(1, -107, 0, 0.08, 60, 0.1, p), 1)
		expect.near(
			PoseMath.heldLandStep(0.5, -107, 0, 0.08, 60, -1, p),
			0.5,
			1e-12,
			"a negative dt counts as 0"
		)
		-- kneeMin
		expect.equal(PoseMath.kneeMin(POSES.SpikeCocked), -107)
		expect.equal(PoseMath.kneeMin({}), 0)
		expect.equal(PoseMath.kneeMin(POSES.FlightFall), -22)
		-- heldLandGap: legs only (Root / arms ignored), the widest axis
		local gap = PoseMath.heldLandGap(POSES.SpikeCocked, POSES.FlightFall)
		expect.equal(gap, 107 - 22)
		expect.equal(PoseMath.heldLandGap({ Root = { yaw = 90 }, Waist = { pitch = 50 } }, {}), 0)
		-- heldLandLegs: legs lerped, Root and the upper body kept
		expect.truthy(PoseMath.heldLandLegs(POSES.SpikeCocked, POSES.FlightFall, 0) == POSES.SpikeCocked)
		local half = PoseMath.heldLandLegs(POSES.SpikeCocked, POSES.FlightFall, 0.5)
		expect.near((half.RightKnee :: any).pitch, (-107 - 22) / 2, 1e-9)
		expect.truthy(
			half.Root == POSES.SpikeCocked.Root and half.RightShoulder == POSES.SpikeCocked.RightShoulder
		)
		local full = PoseMath.heldLandLegs(POSES.SpikeCocked, POSES.FlightFall, 2)
		expect.near((full.LeftKnee :: any).pitch, -22, 1e-9)
		expect.near((full.LeftAnkle :: any).pitch, -20, 1e-9)
	end)

	test(
		"A-251: a charge held through touchdown, h 7 / 9 x 30 / 60 / 144 fps: knees + ankles <= 720 deg/s from -0.15 to +0.1 s",
		function()
			local worst, where, air, early, late = sweep()
			print(
				string.format(
					"[HeldLand A-251] worst %.0f deg/s (%s); from the blend's start to the flip %.0f; blend starts %.3f-%.3f s before the flip",
					worst,
					where,
					air,
					late,
					early
				)
			)
			expect.truthy(worst <= BAR, `{worst} deg/s ({where})`)
			expect.truthy(air <= BAR, `in the air {air} deg/s`)
			expect.truthy(early < math.huge, "the blend starts")
			-- wiring: BodyAnimator steps it on hold-only flight frames, before the drift and the flatten
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			local a = string.find(src, "st.heldLand = PoseMath.heldLandStep(", 1, true)
			local b =
				string.find(src, "pose = PoseMath.heldLandLegs(pose, flight, st.heldLand :: number)", 1, true)
			local d = string.find(src, "pose = PoseMath.addRaw(pose, drift :: Pose)", 1, true)
			local f =
				string.find(src, "PoseMath.toeClear(pose, PoseMath.toeClearWeight(flagLeft(st, dt)", 1, true)
			expect.truthy(
				a and b and d and f and a < b and b < d and d < f,
				"order: step, blend, drift, flatten"
			)
			expect.truthy(
				string.find(src, 'if airborne and name ~= "Dive" and st.oneShot == nil then', 1, true) ~= nil,
				"hold-only flight frames"
			)
			expect.truthy(
				string.find(src, "math.min(PoseMath.kneeMin(pose), PoseMath.kneeMin(target.pose)),", 1, true)
					~= nil,
				"the start reads the drawn knees and the hold's target"
			)
		end
	)

	test(
		"A-251 mutant: the start reads the drawn knees only -> a late press blends over the flatten",
		function()
			drawnOnly = true
			local ok, worst, where = pcall(sweep)
			drawnOnly = false
			assert(ok, worst)
			print(
				string.format(
					"[HeldLand A-251 mutant] drawn knees only: worst %.0f deg/s (%s)",
					worst :: number,
					where :: any
				)
			)
			expect.truthy((worst :: number) > BAR, `{worst}`)
		end
	)

	test(
		"A-251 mutant: no blend (HeldLand.Knee past any knee) -> the flatten snaps the folded ankles",
		function()
			Tune.set("Anim.HeldLand.Knee", -150)
			local ok, worst, where = pcall(sweep)
			Tune.reset("Anim.HeldLand.Knee")
			assert(ok, worst)
			print(
				string.format(
					"[HeldLand A-251 mutant] no blend: worst %.0f deg/s (%s)",
					worst :: number,
					where :: any
				)
			)
			expect.truthy((worst :: number) > BAR, `{worst}`)
		end
	)
end
