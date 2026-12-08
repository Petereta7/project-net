--!strict
-- R-034 (T-076 pass 2b): an airborne spike's post-contact keys are fitted to the air left (JumpMath.timeToLand +
-- PoseMath.fitKeysToAir), so the unfold (SpikeFollow) is reached before touchdown and Landing never cuts a tuck.
-- Sampled as BodyAnimator does (fitted keys, dial x the fit's dial scale), measured on the live T062 rig (tests/RigFK).

local Config = require("../src/shared/Config") :: any
local JumpMath = require("../src/shared/JumpMath")
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local RigBalance = require("./RigBalance")
local RigFK = require("./RigFK")
local expect = require("./expect")
local fs = require("@lune/fs")

local POSES: { [string]: PoseMath.Pose } = {}
for name, def in Config.Anim.Poses do
	POSES[name] = PoseMath.expand(def)
end
local SPIKE = Config.Anim.OneShots.Spike
local G, CUT = 196.2, Config.Jump.FloatGravityCut
local W = JumpMath.windowFromTime(Config.Jump.FloatTime, G, CUT)
-- T-241: a running jump's own float (the 9 / 14.8 apexes are running jumps)
local RCUT = Config.Jump.RunFloatGravityCut
local RW = JumpMath.windowFromTime(Config.Jump.FloatTime, G, RCUT)
-- T-241: the A-157 rows' float, read from Tune at use time (so tests/JumpPre241 can pin it): 7 = a standing tap,
-- 9 = a running tap (its own cut)
local function floatOf(h: number): (number, number)
	local c = if h == Config.Jump.RunMinHeight
		then Tune.get("Jump.RunFloatGravityCut")
		else Tune.get("Jump.FloatGravityCut")
	return JumpMath.windowFromTime(Tune.get("Jump.FloatTime"), G, c), c
end
local M, MIN = Config.Anim.SpikeLandMargin, Config.Anim.SpikeFitMinScale

local function keyTime(pose: string): number
	for _, k in SPIKE.Keys do
		if k.pose == pose then
			return k.t
		end
	end
	error(pose)
end
local CONTACT, UNFOLD = keyTime(SPIKE.FitToAir.Contact), keyTime(SPIKE.FitToAir.Unfold)

local function fit(tLand: number)
	return PoseMath.fitKeysToAir(SPIKE.Keys, CONTACT, UNFOLD, tLand, M, MIN)
end

-- R-228: fit, then pace the way out of the tuck (BodyAnimator.fitToAir; def seconds = real seconds here)
local TUCK_TURNS =
	PoseMath.tuckTurns(POSES.SpikeAction, POSES.SpikeScrunch, POSES.SpikeTuckHold, POSES.SpikeFollow)
local PACE_KEYS = { Tuck = SPIKE.FitToAir.Tuck, Hold = SPIKE.FitToAir.Hold, Unfold = SPIKE.FitToAir.Unfold }
-- R-228 mutant switch: the old way out (no pacing, the shot's QuadOut on every segment)
local unpaced = false
local function paced(tLand: number, dial: number): ({ PoseMath.NamedKey }, number)
	local keys, scale = fit(tLand)
	if unpaced then
		local plain: { PoseMath.NamedKey } = {}
		for i, k in keys do
			plain[i] = { t = k.t, pose = k.pose }
		end
		return plain, scale
	end
	local out, pace = PoseMath.paceUnfold(
		keys,
		PACE_KEYS,
		TUCK_TURNS,
		dial * scale,
		Tune.get("Anim.SpikeUnfoldRate"),
		1,
		SPIKE.Easing
	)
	return out, scale * pace
end

local function charged(c: number): PoseMath.Pose
	return PoseMath.spikeChargePose(POSES.Airborne, POSES.SpikeCocked, c, SPIKE.Slerp)
end

-- BodyAnimator.sampleOneShot for a spike pressed with `tLand` s of air left, the scrunch dial at `dial`. `hold` = the
-- "@hold" layer's pose at `t` (default the apex hang `Airborne`; A-157's row passes the live falling flight hold).
local function sample(tLand: number, dial: number, t: number, hold: PoseMath.Pose?): PoseMath.Pose
	local fitted, scale = paced(tLand, dial)
	local k = dial * scale
	local keys: { PoseMath.Key } = {}
	for i, key in
		PoseMath.activeKeys(fitted, SPIKE.Exaggerate, function()
			return k
		end)
	do
		local pose = if key.pose == "@from"
			then charged(1)
			elseif key.pose == "@hold" then hold or POSES.Airborne
			else POSES[key.pose]
		local scaled = SPIKE.Exaggerate[key.pose]
		if scaled then
			pose = PoseMath.exaggerate(POSES[scaled.from], pose, k)
		end
		keys[i] = { t = key.t, pose = pose, easing = key.Easing }
	end
	return PoseMath.sampleKeys(keys, t, SPIKE.Delays, SPIKE.Easing, SPIKE.Ends, SPIKE.Slerp)
end

-- A-243: `sample` as BodyAnimator.sampleOneShot draws it in full, the hitting arm's FastJoints (T-077 / T-078) included,
-- plus the active fitted keys (pose names, times) the joints' clocks run on (PoseMath.jointClock).
local function fastOf(): { [string]: number }
	local out: { [string]: number } = {}
	for name, key in SPIKE.FastJoints do
		out[name] = Tune.get(key)
	end
	return out
end
local function sampleFull(
	tLand: number,
	dial: number,
	t: number,
	hold: PoseMath.Pose?
): (PoseMath.Pose, { PoseMath.NamedKey })
	local fitted, scale = paced(tLand, dial)
	local k = dial * scale
	local named = PoseMath.activeKeys(fitted, SPIKE.Exaggerate, function()
		return k
	end)
	local keys: { PoseMath.Key } = {}
	for i, key in named do
		local pose = if key.pose == "@from"
			then charged(1)
			elseif key.pose == "@hold" then hold or POSES.Airborne
			else POSES[key.pose]
		local scaled = SPIKE.Exaggerate[key.pose]
		if scaled then
			pose = PoseMath.exaggerate(POSES[scaled.from], pose, k)
		end
		keys[i] = { t = key.t, pose = pose, easing = key.Easing }
	end
	return PoseMath.sampleKeys(
		keys,
		t,
		SPIKE.Delays,
		SPIKE.Easing,
		SPIKE.Ends,
		SPIKE.Slerp,
		fastOf(),
		SPIKE.FastJointsScaleDelays
	),
		named
end

local function pitch(pose: PoseMath.Pose, name: string): number
	return (pose[name] or {} :: PoseMath.JointPose).pitch or 0
end

return function(test)
	-- T-241 pinned the A-157 row to the T-235 jump (the standing tap's last 60 fps frame fell 0.2 ms before touchdown,
	-- where the unfolded landing pose's toes reached 0.254 below the floor). A-239 (Q-186): BodyAnimator levels the ankles
	-- over the last Anim.ToeClearTime before touchdown (PoseMath.toeClear), so the row runs live on the T-241 float again.
	test("timeToLand: the R-034 rows (g 196.2, w 24.0345, c 0.5, ±0.002)", function()
		for _, r in
			{
				{ 13, 0, 0.4653 },
				{ 7, 0, 0.3599 },
				{ 14.8, 0, 0.4911 },
				{ 9, 0, 0.3995 },
				{ 10, -10, 0.3241 },
				{ 8, 10, 0.4923 },
				{ 2, 30, 0.6071 },
				{ 5, -30, 0.1198 },
				{ 0, 5, 0.1019 },
				{ 0, 0, 0 },
				{ -0.1, -5, 0 },
			}
		do
			expect.near(JumpMath.timeToLand(r[1], r[2], 196.2, 24.0345, 0.5), r[3], 0.002, `({r[1]}, {r[2]})`)
		end
		-- equals half the flat-ground air time from the apex
		expect.near(JumpMath.timeToLand(13, 0, G, W, CUT), JumpMath.airTime(13, G, W, CUT) / 2, 1e-3)
	end)

	test(
		"Config: contact 0.10, unfold 0.50, margin 0.04 >= the largest leg delay, both in TuneList",
		function()
			expect.equal(CONTACT, 0.1)
			expect.equal(UNFOLD, 0.5)
			expect.truthy(M >= SPIKE.Delays.Ankles, "margin >= ankle delay")
			local found = {}
			for _, e in TuneList.Entries do
				found[e.path] = true
			end
			expect.truthy(found["Anim.SpikeLandMargin"] and found["Anim.SpikeFitMinScale"], "TuneList")
		end
	)

	test("fitKeysToAir: tap / run tap / standing full / running full / (5, -30)", function()
		local function unfoldOf(keys: { PoseMath.NamedKey }): number
			for _, k in keys do
				if k.pose == "SpikeFollow" then
					return k.t
				end
			end
			error("no unfold")
		end
		local function peakOf(keys: { PoseMath.NamedKey }): number
			for _, k in keys do
				if k.pose == "SpikeScrunch" then
					return k.t
				end
			end
			error("no peak")
		end
		for _, r in
			{
				-- h, vy, s, unfold, dial scale, running (T-241 each kind's own float: standing 7 / 13 land in 0.367 / 0.500 s,
				-- running 9 / 14.8 in 0.429 / 0.550 s; T-235 was 0.5824 / 0.3330, 0.7072 / 0.3829, 0.9206 / 0.4683, 1 / 0.5;
				-- before it 0.55 / 0.32, 0.6488 / 0.3595, 0.813 / 0.425, 0.878 / 0.451)
				{ 7, 0, 0.5672, 0.3269, 1, false },
				{ 9, 0, 0.7222, 0.3889, 1, true },
				{ 13, 0, 0.9000, 0.4600, 1, false },
				{ 14.8, 0, 1, 0.5, 1, true },
				{ 5, -30, 0.45, 0.28, 0, false },
			}
		do
			local w, c = if r[6] then RW else W, if r[6] then RCUT else CUT
			local tLand = JumpMath.timeToLand(r[1], r[2], G, w, c)
			local keys, dial = fit(tLand)
			local label = `({r[1]}, {r[2]})`
			expect.near(unfoldOf(keys), r[4], 0.002, label .. " unfold")
			expect.near(
				peakOf(keys),
				CONTACT + (keyTime("SpikeScrunch") - CONTACT) * r[3],
				0.002,
				label .. " peak"
			) -- T-078: 0.17
			expect.near(dial, r[5], 1e-6, label .. " dial scale")
			if r[3] > MIN and r[3] < 1 then
				expect.near(unfoldOf(keys), tLand - M, 1e-6, label .. " unfold = touchdown - margin")
			end
			-- keys up to contact are untouched (contact still at 0.10: the T-052 wind-up rule)
			for i, k in keys do
				if SPIKE.Keys[i].t <= CONTACT then
					expect.equal(k.t, SPIKE.Keys[i].t, label .. " pre-contact key")
				end
				if i > 1 then
					expect.truthy(k.t > keys[i - 1].t, label .. " strictly increasing")
				end
				expect.equal(k.pose, SPIKE.Keys[i].pose)
			end
		end
		-- the expected peak for the tap (R-034: 0.182 with the scrunch key at 0.25; T-078: 0.10 + 0.07 x 0.55 = 0.1385;
		-- T-235: 0.10 + 0.07 x 0.5824 = 0.1408; T-241: 0.10 + 0.07 x 0.5672 = 0.1397)
		local keys = fit(JumpMath.timeToLand(7, 0, G, W, CUT))
		expect.near(peakOf(keys), 0.1397, 0.001)
		-- plenty of air: the authored keys as they are
		local same, d = fit(2)
		expect.truthy(same == SPIKE.Keys and d == 1, "no fit with time to spare")
	end)

	test(
		"metric: at the Landed frame (0.36 / 0.465 / 0.491, dial 1.5 and 1.0) the legs are unfolded",
		function()
			for _, dial in { 1.5, 1.0 } do
				for _, tLand in { 0.36, 0.465, 0.491 } do
					local pose = sample(tLand, dial, tLand)
					local label = `dial {dial} touchdown {tLand}`
					for _, name in { "LeftHip", "RightHip" } do
						expect.truthy(pitch(pose, name) <= 30 + 1e-6, `{label} {name} {pitch(pose, name)}`)
					end
					for _, name in { "LeftKnee", "RightKnee" } do
						expect.truthy(pitch(pose, name) >= -40, `{label} {name} {pitch(pose, name)}`)
					end
					local rig, joints = RigFK.fk(pose, true, "T062")
					local sc = PoseMetrics.scrunch(rig, joints)
					for _, s in { "Left", "Right" } do
						local below = -(sc :: any)[s].footAboveHip
						expect.truthy(below >= 1.5, `{label} {s} foot {below} below the hip`)
					end
				end
			end
		end
	)

	test(
		"dial 1.5: no leg overlap on any frame to touchdown (tap / full / running full / unfitted)",
		function()
			for _, tLand in { 0.36, 0.465, 0.491, 2 } do
				for f = 0, math.floor(math.min(tLand, SPIKE.Duration) * 60) do
					local rig = RigFK.fk(sample(tLand, 1.5, f / 60), true, "T062")
					local depth, pair = PoseMetrics.legOverlap(rig)
					expect.truthy(depth <= 0, `touchdown {tLand} frame {f}: {pair} overlap {depth}`)
				end
			end
		end
	)

	-- A-157 (Q-112): the touchdown row read against what the game draws. BodyAnimator's "@hold" in the air is the
	-- velocity-driven flight hold (PoseMath.flightPose of FlightRise / Airborne / FlightFall at the root's vy, T-076 §7), and
	-- PoseMath.flightDrift runs on top of the whole output (the knees flex HingeRate deg/s from take-off). A tap spike is
	-- pressed at the apex (vy 0, `h` above the take-off height), so take-off was airTime(h) / 2 before the press.
	local FLIGHT: PoseMath.FlightPoses =
		{ rise = POSES.FlightRise, hang = POSES.Airborne, fall = POSES.FlightFall }
	local FLIGHT_TUNE = Config.Anim.Flight
	local DRIFT: PoseMath.FlightDriftParams = {
		Amp = FLIGHT_TUNE.Amp,
		Rate = FLIGHT_TUNE.Rate,
		HingeRate = FLIGHT_TUNE.HingeRate,
		HingeMax = FLIGHT_TUNE.HingeMax,
	}
	-- the flight hold `t` s after an apex press at `h` (A-239: on that jump kind's own float; it read the standing one)
	local function holdFor(h: number): (number) -> PoseMath.Pose
		local w, c = floatOf(h)
		return function(t: number): PoseMath.Pose
			return PoseMath.flightPose(FLIGHT, JumpMath.vyAfter(0, t, G, w, c), FLIGHT_TUNE.FullVy)
		end
	end
	-- One drawn frame `t` s after the press: (the spike over `holdAt(t)`) + drift, and the hold + drift alone; then, as
	-- BodyAnimator does on every flight frame, the A-239 touchdown ankle flatten (PoseMath.toeClear, `tLand - t` s left).
	local function liveFrame(h: number, tLand: number, t: number, holdAt: (number) -> PoseMath.Pose)
		local w, c = floatOf(h)
		local drift = PoseMath.flightDrift(JumpMath.airTime(h, G, w, c) / 2 + t, 0, 1, 1, DRIFT)
		local hold = holdAt(t)
		local toe = PoseMath.toeClearWeight(tLand - t, Tune.get("Anim.ToeClearTime"))
		return PoseMath.toeClear(
			PoseMath.addRaw(sample(tLand, Config.Anim.SpikeScrunch, t, hold), drift),
			toe
		),
			PoseMath.toeClear(PoseMath.addRaw(holdFor(h)(t), drift), toe)
	end
	local function knees(pose: PoseMath.Pose): ({ [string]: number }, PoseMetrics.Rig)
		local rig, joints = RigFK.fk(pose, true, "T062")
		local sc = PoseMetrics.scrunch(rig, joints) :: any
		return { Left = sc.Left.kneeIncluded, Right = sc.Right.kneeIncluded }, rig
	end
	local UNFOLD_BY, KNEE_OPEN, HOLD_TOL, FPS = 0.05, 150, 5, 60

	test(
		"A-157 tuck on (dial 1), live flight hold: a tap spike unfolds to knees >= 150 before touchdown - 0.05, lands within 5 deg of the hold, feet never below the floor",
		function()
			expect.equal(Config.Anim.SpikeScrunch, 1)
			for _, h in { 7, 9 } do
				local w, c = floatOf(h)
				local tLand = JumpMath.timeToLand(h, 0, G, w, c)
				local best = { Left = 0, Right = 0 }
				for f = 0, math.floor(tLand * FPS) do
					local t = f / FPS
					local pose = liveFrame(h, tLand, t, holdFor(h))
					local k, rig = knees(pose)
					if t <= tLand - UNFOLD_BY + 1e-9 then
						for s, v in k do
							best[s] = math.max(best[s], v)
						end
					end
					-- 3. the root is h + riseAfter(0, t) above its standing height; FK stands the rig with its feet on Y 0
					-- (A-239's bar: >= floor - 0.02; T-235 had found the unfolded toes 0.017 below on its last frame)
					local floor = -(h + JumpMath.riseAfter(0, t, G, w, c))
					local sole = RigBalance.soleY(rig)
					expect.truthy(
						sole >= floor - 0.02,
						`h {h} frame {f}: sole {sole} below the floor {floor}`
					)
				end
				for s, v in best do -- 1.
					expect.truthy(v >= KNEE_OPEN, `h {h} {s}: most open knee {v} by touchdown - {UNFOLD_BY}`)
				end
				-- 2. at touchdown the knees are the hold's own (both with the drift on)
				local pose, holdPose = liveFrame(h, tLand, tLand, holdFor(h))
				local k, kh = knees(pose), knees(holdPose)
				for _, s in { "Left", "Right" } do
					expect.truthy(
						math.abs(k[s] - kh[s]) <= HOLD_TOL,
						`h {h} {s}: knee {k[s]} at touchdown vs the hold's {kh[s]}`
					)
				end
			end
		end
	)

	test(
		"A-157 mutation: @hold = Airborne changes the touchdown reading (the row reads the live hold)",
		function()
			for _, h in { 7, 9 } do
				local w, c = floatOf(h)
				local tLand = JumpMath.timeToLand(h, 0, G, w, c)
				local live = knees((liveFrame(h, tLand, tLand, holdFor(h))))
				local apex = knees((liveFrame(h, tLand, tLand, function()
					return POSES.Airborne
				end)))
				for _, s in { "Left", "Right" } do
					expect.truthy(
						math.abs(live[s] - apex[s]) >= 1,
						`h {h} {s}: live {live[s]} vs Airborne hold {apex[s]}`
					)
				end
			end
		end
	)

	-- A-239 (Q-186): no toe through the floor at any touchdown phase. The tap (7 standing, 9 running) and the full jumps
	-- (13 / 14.8), the spike's frames and the plain flight hold's, at 30 / 60 / 144 fps with the last frame before
	-- touchdown 0 / 0.25 / 0.5 / 0.75 / 0.999 of a frame out: every sole >= floor - 0.02, and the ankles (pitch / roll,
	-- the flatten's own turn) <= 720 deg/s frame to frame over the last 0.15 s. Returns the worst sole margin and rate.
	local TOE_FLOOR, ANKLE_RATE = 0.02, 720
	local function touchdownSweep(): (number, number, string, string)
		local worstSole, worstRate, at, rateAt = math.huge, 0, "", ""
		for _, h in { 7, 9, 13, 14.8 } do
			local w, c = floatOf(h)
			local tLand = JumpMath.timeToLand(h, 0, G, w, c)
			for _, fps in { 30, 60, 144 } do
				for _, phase in { 0, 0.25, 0.5, 0.75, 0.999 } do
					local prev: { PoseMath.Pose }? = nil
					local k = math.ceil(0.15 * fps)
					while k >= 0 do
						local t = tLand - (phase + k) / fps
						k -= 1
						if t >= 0 then
							local spike, plain = liveFrame(h, tLand, t, holdFor(h))
							local floor = -(h + JumpMath.riseAfter(0, t, G, w, c))
							local now = { spike, plain }
							for i, pose in now do
								local tag = `h {h} {fps} fps phase {phase} t {string.format("%.4f", t)} {if i
										== 1
									then "spike"
									else "hold"}`
								local m = RigBalance.soleY((RigFK.fk(pose, true, "T062"))) - floor
								if m < worstSole then
									worstSole, at = m, tag
								end
								if prev then
									for _, a in { "LeftAnkle", "RightAnkle" } do
										local p0, p1 = (prev[i] :: any)[a] or {}, (pose :: any)[a] or {}
										for _, ax in { "pitch", "roll" } do
											local r = math.abs((p1[ax] or 0) - (p0[ax] or 0)) * fps
											if r > worstRate then
												worstRate, rateAt = r, `{tag} {a} {ax}`
											end
										end
									end
								end
							end
							prev = now
						end
					end
				end
			end
		end
		return worstSole, worstRate, at, rateAt
	end

	test(
		"A-239: touchdown phase sweep (7 / 9 / 13 / 14.8, 30 / 60 / 144 fps, phase 0..1 frame): soles >= floor - 0.02, ankles <= 720 deg/s",
		function()
			expect.equal(Tune.get("Anim.ToeClearTime"), 0.08)
			local sole, rate, at, rateAt = touchdownSweep()
			print(
				`[SpikeFit A-239] worst sole {string.format("%.3f", sole)} above the floor ({at}), ankles {string.format(
					"%.0f",
					rate
				)} deg/s ({rateAt})`
			)
			expect.truthy(sole >= -TOE_FLOOR, `sole {sole} below the floor at {at}`)
			expect.truthy(rate <= ANKLE_RATE, `ankles {rate} deg/s`)
		end
	)

	test("A-239 mutation: no flatten (ToeClearTime 0) puts the toes through the floor", function()
		local sole, rate, at, rateAt = Tune.withOverrides({ ["Anim.ToeClearTime"] = 0 } :: any, function()
			return touchdownSweep()
		end)
		print(
			`[SpikeFit A-239 mutant] no flatten: worst sole {string.format("%.3f", sole)} ({at}), ankles {string.format(
				"%.0f",
				rate
			)} deg/s ({rateAt})`
		)
		expect.truthy(sole < -0.1, `no flatten: worst sole {sole}`)
	end)

	-- R-228: on the way out of the tuck (the tuck peak key to touchdown) no leg joint axis turns faster than 720 deg/s
	-- (the human's 12 deg a 60 fps frame) on the drawn frame (spike + drift + the A-239 flatten), h 7 / 9 (taps) and
	-- 13 / 14.8, at 30 / 60 / 144 fps, frames at phase 0 / 0.5. Returns the worst rate, where, and the worst dial factor.
	local LEG_RATE = 720
	local LEGS = { "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" }
	local function unfoldSweep(): (number, string, number)
		local worst, at, minDial = 0, "", math.huge
		for _, h in { 7, 9, 13, 14.8 } do
			local w, c = floatOf(h)
			local tLand = JumpMath.timeToLand(h, 0, G, w, c)
			local keys, scale = paced(tLand, Config.Anim.SpikeScrunch)
			minDial = math.min(minDial, scale)
			local tuckT = 0
			for _, k in keys do
				if k.pose == SPIKE.FitToAir.Tuck then
					tuckT = k.t
				end
			end
			for _, fps in { 30, 60, 144 } do
				for _, phase in { 0, 0.5 } do
					local prev: PoseMath.Pose? = nil
					local f = 0
					while true do
						local t = tuckT + (f + phase) / fps
						if t > tLand then
							break
						end
						f += 1
						local pose = (liveFrame(h, tLand, t, holdFor(h)))
						if prev then
							for _, j in LEGS do
								local p0, p1 = (prev :: any)[j] or {}, (pose :: any)[j] or {}
								for _, ax in { "pitch", "roll", "yaw" } do
									local r = math.abs((p1[ax] or 0) - (p0[ax] or 0)) * fps
									if r > worst then
										worst, at =
											r,
											`h {h} {fps} fps phase {phase} t {string.format("%.4f", t)} {j} {ax}`
									end
								end
							end
						end
						prev = pose
					end
				end
			end
		end
		return worst, at, minDial
	end

	test(
		"R-228: the way out of the tuck, every leg joint <= 720 deg/s (7 / 9 / 13 / 14.8 at 30 / 60 / 144)",
		function()
			expect.equal(Tune.get("Anim.SpikeUnfoldRate"), 690)
			local worst, at, dial = unfoldSweep()
			print(
				`[SpikeFit R-228] unfold legs worst {string.format("%.0f", worst)} deg/s ({at}), dial factor >= {string.format(
					"%.3f",
					dial
				)}`
			)
			expect.truthy(worst <= LEG_RATE, `legs {worst} deg/s at {at}`)
			expect.truthy(dial >= 1 - 1e-9, "the tuck keeps its full dial at every apex press")
		end
	)

	-- A-243 (A-241, human 5:55 PM PST Dec 7, "Follow the spiked clip"): on the drawn spike (fitted, R-228-paced, the fast
	-- hitting arm, the live flight hold + drift + the A-239 flatten), every joint's whole turn frame to frame is <= 720 deg/s
	-- (12 deg a 60-fps frame) from the press to touchdown, EXCEPT inside PoseGuard.FAST_SEGMENTS (the wind-up and the tuck
	-- after contact) on that joint's own clock. h 7 / 9 / 13 / 14.8, sampled every 1/1200 s: the continuous rate, so the bar
	-- holds at every frame rate and phase (a frame's turn / dt is a mean of it), and a step that straddles an excused key
	-- is split exactly at the key.
	-- Returns the worst rate outside the exception, where, the excused count and the worst excused rate.
	local ALL_RATE = PoseGuard.STEP_MAX * 60
	local FINE = 1200
	local excuseOff = false -- mutant switch: no exception
	local function wholeSweep(skip: { [string]: boolean }?, hs: { number }?): (number, string, number, number)
		local worst, at, excused, worstEx = 0, "", 0, 0
		local fast = fastOf()
		for _, h in hs or { 7, 9, 13, 14.8 } do
			local w, c = floatOf(h)
			local tLand = JumpMath.timeToLand(h, 0, G, w, c)
			local holdAt = holdFor(h)
			local function frame(t: number): (PoseMath.Pose, { PoseMath.NamedKey })
				local drift = PoseMath.flightDrift(JumpMath.airTime(h, G, w, c) / 2 + t, 0, 1, 1, DRIFT)
				local toe = PoseMath.toeClearWeight(tLand - t, Tune.get("Anim.ToeClearTime"))
				local pose, named = sampleFull(tLand, Config.Anim.SpikeScrunch, t, holdAt(t))
				return PoseMath.toeClear(PoseMath.addRaw(pose, drift), toe), named
			end
			do
				do
					local fps = FINE
					local prev: PoseMath.Pose? = nil
					local prevT = 0
					local f = 0
					while true do
						local t = f / fps
						if t > tLand then
							break
						end
						f += 1
						local pose, named = frame(t)
						if prev then
							for _, j in PoseMath.Joints do
								if not (skip and skip[j]) then
									local r = PoseGuard.jointStep(j, (prev :: any)[j], (pose :: any)[j]) * fps
									if r > ALL_RATE + 1e-6 then
										local ja = PoseMath.jointClock(
											named :: any,
											prevT,
											j,
											SPIKE.Delays,
											SPIKE.Ends,
											fast,
											SPIKE.FastJointsScaleDelays
										)
										local jb = PoseMath.jointClock(
											named :: any,
											t,
											j,
											SPIKE.Delays,
											SPIKE.Ends,
											fast,
											SPIKE.FastJointsScaleDelays
										)
										if
											not excuseOff
											and PoseGuard.fastAllowed("Spike", named :: any, ja, jb)
										then
											excused += 1
											worstEx = math.max(worstEx, r)
										elseif r > worst then
											worst, at =
												r,
												string.format(
													"h %s t %.4f %s (clock %.3f -> %.3f)",
													tostring(h),
													t,
													j,
													ja,
													jb
												)
										end
									end
								end
							end
						end
						prev, prevT = pose, t
					end
				end
			end
		end
		return worst, at, excused, worstEx
	end

	-- The upper body: its unfold out of the tuck hold is not paced yet (R-228 paced the legs only); Q-191 asks how.
	local UPPER = {
		Waist = true,
		LeftShoulder = true,
		RightShoulder = true,
		LeftElbow = true,
		RightElbow = true,
		LeftWrist = true,
		RightWrist = true,
	}

	test(
		"A-243: the drawn spike, Root / Neck / legs <= 720 deg/s outside the wind-up + tuck exception (7 / 9 / 13 / 14.8, continuous)",
		function()
			local worst, at, ex, wex = wholeSweep(UPPER)
			print(
				string.format(
					"[SpikeFit A-243] Root / Neck / legs: worst %.0f deg/s outside the exception (%s); %d excused samples, worst %.0f",
					worst,
					at,
					ex,
					wex
				)
			)
			expect.truthy(worst <= ALL_RATE, `{worst} deg/s at {at}`)
			-- the exception is in use (a stale FAST_SEGMENTS entry would excuse nothing and should go)
			expect.truthy(ex > 0 and wex > ALL_RATE, "the wind-up / tuck still turns faster than 720 deg/s")
			-- info until Q-191: the upper body outside the exception, per joint
			for _, j in PoseMath.Joints do
				if UPPER[j] then
					local only: { [string]: boolean } = {}
					for _, k in PoseMath.Joints do
						only[k] = k ~= j
					end
					local w, where = wholeSweep(only)
					if w > ALL_RATE then
						print(string.format("[SpikeFit A-243] info (Q-191): %s %.0f deg/s (%s)", j, w, where))
					end
				end
			end
		end
	)

	test("A-243 mutation: no exception -> the wind-up / tuck legs fail the 720 deg/s bar", function()
		excuseOff = true
		local ok, worst = pcall(wholeSweep, UPPER)
		excuseOff = false
		assert(ok, worst)
		print(string.format("[SpikeFit A-243 mutant] no exception: %.0f deg/s", worst :: number))
		expect.truthy((worst :: number) > 1500, "the tuck fling is > 1500 deg/s")
	end)

	test("A-243: the drawn spike's upper body <= 720 deg/s outside the exception", function()
		local worst, at = wholeSweep()
		expect.truthy(worst <= ALL_RATE, `{worst} deg/s at {at}`)
	end, { pending = "R-228 upper body (Q-191)" })

	test("R-228 mutation: the old unfold (no pacing, QuadOut) turns the knees > 1500 deg/s", function()
		unpaced = true
		local ok, worst, at = pcall(unfoldSweep)
		unpaced = false
		assert(ok, worst)
		print(`[SpikeFit R-228 mutant] unpaced: {string.format("%.0f", worst)} deg/s ({at})`)
		expect.truthy(worst > 1500, `unpaced {worst}`)
	end)

	test("R-228: paceUnfold / easePeak / legTurn rows + the BodyAnimator wiring", function()
		expect.near(PoseMath.easePeak("Linear"), 1, 1e-6)
		expect.near(PoseMath.easePeak("QuadOut"), 2, 0.01)
		expect.near(PoseMath.easePeak("QuadIn"), 2, 0.01)
		expect.near(PoseMath.legTurn(POSES.SpikeTuckHold, POSES.SpikeFollow), 110, 1e-9) -- knees -120 -> -10
		local _, u0 = TUCK_TURNS(0)
		local _, u1 = TUCK_TURNS(1)
		expect.truthy(u0 < u1, "a smaller dial unfolds less")
		local function holdT(keys: { PoseMath.NamedKey }): number
			for _, k in keys do
				if k.pose == SPIKE.FitToAir.Hold then
					return k.t
				end
			end
			error("no hold")
		end
		-- the authored keys at 720 / 690: the hold ends early (Linear unfold 110 deg needs 0.153 / 0.159 s before 0.50)
		local keys, pace = PoseMath.paceUnfold(SPIKE.Keys, PACE_KEYS, TUCK_TURNS, 1, 690, 1, SPIKE.Easing)
		expect.near(holdT(keys), 0.5 - 110 / 690, 1e-6)
		expect.equal(pace, 1)
		for i, k in keys do
			expect.equal(k.pose, SPIKE.Keys[i].pose)
			if i > 1 then
				expect.truthy(k.t > keys[i - 1].t, "strictly increasing")
			end
		end
		-- a slow enough cap: nothing moves (the keys themselves)
		local same, p1 = PoseMath.paceUnfold(SPIKE.Keys, PACE_KEYS, TUCK_TURNS, 1, 1e9, 1, SPIKE.Easing)
		expect.truthy(same == SPIKE.Keys and p1 == 1, "nothing to pace")
		-- toDef 1.5 (a shot tuned to 2/3 of its def length): 1.5x the def seconds
		local slow = PoseMath.paceUnfold(SPIKE.Keys, PACE_KEYS, TUCK_TURNS, 1, 690, 1.5, SPIKE.Easing)
		expect.near(holdT(slow), 0.5 - 1.5 * 110 / 690, 1e-6)
		-- the shortest fit (minScale, (5, -30)): the span is too short, so the dial comes down until both segments fit
		local short = fit(JumpMath.timeToLand(5, -30, G, W, CUT))
		local sk, sp = PoseMath.paceUnfold(short, PACE_KEYS, TUCK_TURNS, 1, 690, 1, SPIKE.Easing)
		expect.truthy(sp < 1 and sp > 0, `dial factor {sp}`)
		local tT, tH, tU = 0, 0, 0
		for _, k in sk do
			if k.pose == PACE_KEYS.Tuck then
				tT = k.t
			elseif k.pose == PACE_KEYS.Hold then
				tH = k.t
			elseif k.pose == PACE_KEYS.Unfold then
				tU = k.t
			end
		end
		local h, u = TUCK_TURNS(sp)
		expect.truthy(tT < tH and tH < tU, "order kept")
		expect.truthy(h / 690 <= tH - tT + 1e-6 and u / 690 <= tU - tH + 1e-6, "both segments <= the rate")
		-- wiring: fitToAir paces with the Config names and scales the dial
		local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		expect.truthy(string.find(src, "keys, pace = PoseMath.paceUnfold(", 1, true) ~= nil, "fitToAir paces")
		expect.truthy(string.find(src, "dial *= pace", 1, true) ~= nil, "the dial follows")
		expect.equal(SPIKE.FitToAir.Tuck, "SpikeScrunch")
		expect.equal(SPIKE.FitToAir.Hold, "SpikeTuckHold")
	end)

	test("A-239: toeClearWeight / toeClear rows + the BodyAnimator wiring", function()
		for _, r in
			{
				{ 1, 0.05, 0 },
				{ 0.05, 0.05, 0 },
				{ 0.025, 0.05, 0.5 },
				{ 0, 0.05, 1 },
				{ -0.1, 0.05, 1 },
				{ 0.01, 0, 0 },
				{ 0, 0, 1 },
			}
		do
			expect.near(PoseMath.toeClearWeight(r[1], r[2]), r[3], 1e-9, `({r[1]}, {r[2]})`)
		end
		local fall = POSES.FlightFall
		expect.truthy(PoseMath.toeClear(fall, 0) == fall, "w 0 = the pose itself")
		local level, full = PoseMath.footPlant(fall), PoseMath.toeClear(fall, 1)
		local half = PoseMath.toeClear(fall, 0.5)
		for _, a in { "LeftAnkle", "RightAnkle" } do
			expect.near(full[a].pitch or 0, level[a].pitch or 0, 1e-9, a .. " w 1 = level")
			expect.near(
				half[a].pitch or 0,
				((fall[a].pitch or 0) + (level[a].pitch or 0)) / 2,
				1e-9,
				a .. " w 0.5"
			)
		end
		for name, jp in fall do
			if name ~= "LeftAnkle" and name ~= "RightAnkle" then
				expect.truthy(half[name] == jp, name .. " untouched")
			end
		end
		local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		local flat = string.find(
			src,
			'pose = PoseMath.toeClear(pose, PoseMath.toeClearWeight(airLeft(st), Tune.get("Anim.ToeClearTime")))',
			1,
			true
		)
		local gate = string.find(src, "\tif inFlight then\n\t\t-- A-239", 1, true)
		local clamp = string.find(src, "else PoseMath.clampPose(pose, cocking, kickHip)", 1, true)
		expect.truthy(
			flat and gate and clamp and gate < flat and flat < clamp,
			"flight frames flatten before the clamp"
		)
		expect.truthy(
			string.find(src, "local tLand = airLeft(st)", 1, true) ~= nil,
			"the spike fit shares airLeft"
		)
	end)
end
