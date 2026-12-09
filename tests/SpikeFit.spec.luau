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
local serde = require("@lune/serde")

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
local SETTLE: { PoseMath.Pose } = {}
for _, name in SPIKE.FitToAir.Settle do
	table.insert(SETTLE, POSES[name])
end
local TUCK_TURNS =
	PoseMath.tuckTurns(POSES.SpikeAction, POSES.SpikeScrunch, POSES.SpikeTuckHold, POSES.SpikeFollow, SETTLE)
local PACE_KEYS = {
	Tuck = SPIKE.FitToAir.Tuck,
	Hold = SPIKE.FitToAir.Hold,
	Unfold = SPIKE.FitToAir.Unfold,
	After = SPIKE.FitToAir.After,
}
-- R-228 mutant switch: the old way out (no pacing, the shot's QuadOut on every segment)
local unpaced = false
-- A-246 mutant switch: R-228's legs-only pacing (legTurn, no settle into the hold)
local legsOnly = false
local function legTurns(k: number): (number, number, number)
	local peak = PoseMath.exaggerate(POSES.SpikeAction, POSES.SpikeScrunch, k)
	local hold = PoseMath.exaggerate(POSES.SpikeAction, POSES.SpikeTuckHold, k)
	return PoseMath.legTurn(peak, hold), PoseMath.legTurn(hold, POSES.SpikeFollow), 0
end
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
		if legsOnly then legTurns else TUCK_TURNS,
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
-- A-246 mutant switch: the arm's fast clock runs past the tuck key (the T-078 timeline, FastUntil ignored)
local fastPast = false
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
		SPIKE.FastJointsScaleDelays,
		if fastPast then nil else PoseMath.keyTimeOf(named, SPIKE.FastUntil)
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
	-- A-246: HOLD_TOL was 5 (the knees on the hold at touchdown). The settle into the flight hold is paced now (<= 720
	-- deg/s), so a tap lands part-way into it and the rest rides into the Landing one-shot (its "@from" is the drawn pose:
	-- no snap). The knees' leftover stays within one 60-fps frame's 12 deg; every joint's leftover is printed.
	local UNFOLD_BY, KNEE_OPEN, HOLD_TOL, FPS = 0.05, 150, PoseGuard.STEP_MAX, 60

	test(
		"A-157 tuck on (dial 1), live flight hold: a tap spike unfolds to knees >= 150 before touchdown - 0.05, lands within 12 deg of the hold (A-246 settle), feet never below the floor",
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
				-- 2. at touchdown the knees are within HOLD_TOL of the hold's own (both with the drift on)
				local pose, holdPose = liveFrame(h, tLand, tLand, holdFor(h))
				local k, kh = knees(pose), knees(holdPose)
				for _, s in { "Left", "Right" } do
					expect.truthy(
						math.abs(k[s] - kh[s]) <= HOLD_TOL,
						`h {h} {s}: knee {k[s]} at touchdown vs the hold's {kh[s]}`
					)
				end
				-- A-246: the leftover per joint at touchdown (the settle the Landing one-shot carries on from)
				local parts: { string } = {}
				for _, j in PoseMath.Joints do
					local d = PoseGuard.jointStep(j, (pose :: any)[j], (holdPose :: any)[j])
					if d >= 0.5 then
						table.insert(parts, string.format("%s %.1f", j, d))
					end
				end
				print(
					string.format(
						"[SpikeFit A-246] h %s leftover at touchdown (deg, drawn vs the hold): %s; knees %.1f / %.1f",
						tostring(h),
						table.concat(parts, ", "),
						k.Left - kh.Left,
						k.Right - kh.Right
					)
				)
			end
		end
	)

	test(
		"A-157 mutation: @hold = Airborne changes the touchdown reading (the row reads the live hold)",
		function()
			for _, h in { 7, 9 } do
				local w, c = floatOf(h)
				local tLand = JumpMath.timeToLand(h, 0, G, w, c)
				-- A-246: the drawn pose at touchdown is mostly the unfold now (the settle is paced), so the row's hold
				-- reading is its reference: the live falling hold's knees vs the apex hang's
				local live, apex = knees(holdFor(h)(tLand)), knees(POSES.Airborne)
				for _, s in { "Left", "Right" } do
					expect.truthy(
						math.abs(live[s] - apex[s]) >= 1,
						`h {h} {s}: live hold {live[s]} vs Airborne hold {apex[s]}`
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
											SPIKE.FastJointsScaleDelays,
											if fastPast
												then nil
												else PoseMath.keyTimeOf(named :: any, SPIKE.FastUntil)
										)
										local jb = PoseMath.jointClock(
											named :: any,
											t,
											j,
											SPIKE.Delays,
											SPIKE.Ends,
											fast,
											SPIKE.FastJointsScaleDelays,
											if fastPast
												then nil
												else PoseMath.keyTimeOf(named :: any, SPIKE.FastUntil)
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

	-- The upper body (A-246 paces it: Spike.FastUntil + tuckTurns over every joint + the settle into the hold).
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
			-- info: any upper-body joint outside the exception over the bar (the A-246 row below asserts it)
			for _, j in PoseMath.Joints do
				if UPPER[j] then
					local only: { [string]: boolean } = {}
					for _, k in PoseMath.Joints do
						only[k] = k ~= j
					end
					local w, where = wholeSweep(only)
					if w > ALL_RATE then
						print(string.format("[SpikeFit A-243] info: %s %.0f deg/s (%s)", j, w, where))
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

	-- A-246 (Q-191): every joint, the upper body included, <= 720 deg/s outside the exception, continuous (1/1200 s),
	-- h 7 / 9 / 13 / 14.8; the worst per upper joint printed.
	local function upperSweep(): (number, string, { string })
		local parts: { string } = {}
		for _, j in PoseMath.Joints do
			if UPPER[j] then
				local only: { [string]: boolean } = {}
				for _, k in PoseMath.Joints do
					only[k] = k ~= j
				end
				local w = wholeSweep(only)
				table.insert(parts, string.format("%s %.0f", j, w))
			end
		end
		local worst, at = wholeSweep()
		return worst, at, parts
	end

	test(
		"A-243 / A-246: the drawn spike's every joint (upper body too) <= 720 deg/s outside the exception",
		function()
			local worst, at, parts = upperSweep()
			print(
				string.format(
					"[SpikeFit A-246] every joint: worst %.0f deg/s outside the exception (%s); upper: %s",
					worst,
					at,
					table.concat(parts, ", ")
				)
			)
			expect.truthy(worst <= ALL_RATE, `{worst} deg/s at {at}`)
		end
	)

	test("A-246 mutation (a): the arm's fast clock past the tuck key fails the upper-body bar", function()
		fastPast = true
		local ok, worst, at = pcall(wholeSweep)
		fastPast = false
		assert(ok, worst)
		print(
			string.format(
				"[SpikeFit A-246 mutant a] fast past the tuck: %.0f deg/s (%s)",
				worst :: number,
				at
			)
		)
		expect.truthy((worst :: number) > ALL_RATE, `fast past the tuck {worst}`)
	end)

	test("A-246 mutation (b): legs-only tuckTurns (R-228's, no settle) fails the upper-body bar", function()
		legsOnly = true
		local ok, worst, at = pcall(wholeSweep)
		legsOnly = false
		assert(ok, worst)
		print(
			string.format("[SpikeFit A-246 mutant b] legs-only pacing: %.0f deg/s (%s)", worst :: number, at)
		)
		expect.truthy((worst :: number) > ALL_RATE, `legs-only {worst}`)
	end)

	-- A-246 fallback: what the paced settle leaves at touchdown rides into the Landing one-shot, whose "@from" is the drawn
	-- pose (BodyAnimator.startOneShot: from = st.output), so nothing snaps.
	-- R-232: Landing's first segment (touchdown -> the Landing key, 0.12 s, each joint over its Delays .. Ends window) is
	-- Linear: QuadOut starts at twice the mean rate, so the knees turned ~840 deg/s out of a spike's touchdown (over the
	-- human's 12 deg a 60-fps frame; the landing is not in A-243's exception). The row samples the shot as
	-- BodyAnimator.sampleOneShot draws it (the LandScale key by name, shot.scaledKeys) from the drawn touchdown pose (A-246's
	-- leftover included), continuously at 1/1200 s from touchdown through the low point to the Landing key's last joint
	-- end and on to the end of the shot, at the jump's own LandScale (spiked) and at Min / Max: every joint <= 720 deg/s.
	local LAND_RATE, LAND_DT = PoseGuard.STEP_MAX * 60, 1 / 1200
	local function landingDrawn(h: number): PoseMath.Pose
		local w, c = floatOf(h)
		local tLand = JumpMath.timeToLand(h, 0, G, w, c)
		local drift = PoseMath.flightDrift(JumpMath.airTime(h, G, w, c) / 2 + tLand, 0, 1, 1, DRIFT)
		local pose = sampleFull(tLand, Config.Anim.SpikeScrunch, tLand, holdFor(h)(tLand))
		return PoseMath.toeClear(PoseMath.addRaw(pose, drift), 1)
	end
	local function landingScales(h: number): { number }
		local w, c = floatOf(h)
		local vy = JumpMath.vyAfter(0, JumpMath.timeToLand(h, 0, G, w, c), G, w, c)
		local LS = Config.Anim.LandScale
		return { PoseMath.landScale(vy, true, LS), LS.Min, 1, LS.Max }
	end
	-- the worst joint rate (deg/s) of `def` drawn from `from` with the Landing key at scale `s`, 1/1200 s steps
	local function landingRate(def: any, from: PoseMath.Pose, s: number): (number, string)
		local leg = RigFK.leg()
		local key = PoseMath.landingKey(POSES.Landing, s, leg.thigh, leg.shin)
		local hold = POSES.Stance
		local keys: { PoseMath.Key } = {}
		for i, k in def.Keys do
			keys[i] = {
				t = k.t,
				pose = if k.pose == "@from" then from elseif k.pose == "@hold" then hold else key,
				easing = k.Easing,
			}
		end
		local function at(t: number): PoseMath.Pose
			return PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, def.Slerp)
		end
		local worst, where = 0, ""
		local prev = at(0)
		for i = 1, math.ceil(def.Duration / LAND_DT) do
			local t = i * LAND_DT
			local pose = at(t)
			for _, j in PoseMath.Joints do
				local r = PoseGuard.jointStep(j, (prev :: any)[j], (pose :: any)[j]) / LAND_DT
				if r > worst then
					worst, where = r, string.format("%s at %.4f s", j, t)
				end
			end
			prev = pose
		end
		return worst, where
	end
	local function quadOutLanding(): any
		local keys = table.clone(Config.Anim.OneShots.Landing.Keys)
		keys[2] = { t = keys[2].t, pose = keys[2].pose } -- the shot's QuadOut, as before R-232
		local def = table.clone(Config.Anim.OneShots.Landing)
		def.Keys = keys
		return def
	end

	test(
		"R-232: the Landing one-shot from the spike's touchdown pose (A-246 leftover in): every joint <= 720 deg/s at 1/1200 s, h 7 / 9 / 13 / 14.8, LandScale own / Min / 1 / Max",
		function()
			local LAND = Config.Anim.OneShots.Landing
			expect.equal(LAND.Keys[2].pose, "Landing")
			expect.equal(LAND.Keys[2].Easing, "Linear")
			expect.equal(LAND.Keys[2].t, 0.12) -- T-212 part C's timing kept
			expect.equal(LAND.Ends.Knees, 0.16)
			expect.equal(LAND.Ends.Root, 0.19) -- the low point
			for _, h in { 7, 9, 13, 14.8 } do
				local from = landingDrawn(h)
				fastPast, legsOnly = true, true
				local ok, old = pcall(landingDrawn, h)
				fastPast, legsOnly = false, false
				assert(ok, old)
				local parts: { string } = {}
				for _, s in landingScales(h) do
					local r, where = landingRate(LAND, from, s)
					local rOld = landingRate(LAND, old, s)
					table.insert(parts, string.format("s %.2f %.0f (%s; pre-A-246 %.0f)", s, r, where, rOld))
					expect.truthy(r <= LAND_RATE + 1e-6, `h {h} scale {s}: {r} deg/s ({where})`)
					expect.truthy(rOld <= LAND_RATE + 1e-6, `h {h} scale {s} pre-A-246 pose: {rOld} deg/s`)
				end
				print(
					string.format(
						"[SpikeFit R-232] h %s Landing worst deg/s: %s",
						tostring(h),
						table.concat(parts, "; ")
					)
				)
			end
		end
	)

	-- T-184 part A: BodyAnimator's landing edge now plays PoseMath.landingShotFor's SpikeLanding after a jump that spiked, so
	-- a spike's touchdown goes into SpikeLanding (not Landing): the same continuous-rate bar from the same drawn pose, and the
	-- edge's wiring (the shot name from landingShotFor, the LandScale key under the edge's own pose name).
	test(
		"T-184 part A: SpikeLanding from the spike's touchdown pose: every joint <= 720 deg/s at 1/1200 s, h 7 / 9 / 13 / 14.8, LandScale own / Min / 1 / Max; the landing edge wiring",
		function()
			local SL = Config.Anim.OneShots.SpikeLanding
			expect.equal(SL.Keys[2].pose, "Landing")
			expect.equal(SL.Keys[2].Easing, "Linear")
			local worstAll = 0
			for _, h in { 7, 9, 13, 14.8 } do
				local from = landingDrawn(h)
				local parts: { string } = {}
				for _, s in landingScales(h) do
					local r, where = landingRate(SL, from, s)
					worstAll = math.max(worstAll, r)
					table.insert(parts, string.format("s %.2f %.0f (%s)", s, r, where))
					expect.truthy(r <= LAND_RATE + 1e-6, `h {h} scale {s}: {r} deg/s ({where})`)
				end
				print(
					string.format(
						"[SpikeFit T-184 A] h %s SpikeLanding worst deg/s: %s",
						tostring(h),
						table.concat(parts, "; ")
					)
				)
			end
			expect.truthy(worstAll > 0, "SpikeLanding moves")
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			expect.truthy(
				string.find(
					src,
					"local shotName = PoseMath.landingShotFor(edgeShot, spiked) :: string",
					1,
					true
				)
						~= nil
					and string.find(src, "startOneShot(st, shotName)", 1, true) ~= nil
					and string.find(src, "shot.name == shotName and pose", 1, true) ~= nil,
				"the landing edge plays landingShotFor's shot"
			)
			expect.truthy(
				string.find(src, "shot.scaledKeys = { [edgeShot] = PoseMath.landingKey(pose, s", 1, true)
					~= nil,
				"the LandScale key goes in under the edge's pose name (SpikeLanding's keys name Landing)"
			)
			expect.truthy(
				string.find(src, "startOneShot(st, edgeShot)", 1, true) == nil,
				"no landing edge starts the raw edge shot"
			)
		end
	)

	test(
		"R-232 mutant: Landing's first key on the shot's QuadOut (before R-232) goes over 720 deg/s",
		function()
			local def = quadOutLanding()
			local worstAll = 0
			for _, h in { 7, 9, 13, 14.8 } do
				local from = landingDrawn(h)
				local s = landingScales(h)[1]
				local r, where = landingRate(def, from, s)
				worstAll = math.max(worstAll, r)
				print(
					string.format(
						"[SpikeFit R-232 mutant] h %s QuadOut first key: %.0f deg/s (%s)",
						tostring(h),
						r,
						where
					)
				)
			end
			expect.truthy(worstAll > LAND_RATE, `QuadOut worst {worstAll}`)
		end
	)

	test("A-246: jointTimeFast untilT / keyTimeOf / poseTurn / paceUnfold After rows + the wiring", function()
		-- jointTimeFast: fast to the until key, hold it until the shot's clock gets there, then the shot's clock
		local keys: { PoseMath.Key } = {
			{ t = 0, pose = {} },
			{ t = 0.1, pose = {} },
			{ t = 0.2, pose = {} },
			{ t = 0.5, pose = {} },
		}
		local function jt(t: number, untilT: number?): number
			return PoseMath.jointTimeFast(keys, t, 0, 0.1, 0.1, 2.5, false, nil, untilT)
		end
		-- the fast clock: first window [0, 0.04], then 0.1 + (t - 0.04) / 0.22 x 0.4 (last' = 0.1 + 0.4 / 2.5 = 0.26), so
		-- it reaches 0.2 at t = 0.095
		for _, t in { 0, 0.02, 0.04, 0.09 } do
			expect.near(jt(t, 0.2), jt(t, nil), 1e-12, `before the until key at {t}`)
		end
		expect.truthy(jt(0.09, nil) < 0.2 and jt(0.1, nil) > 0.2, "crosses between 0.09 and 0.1")
		expect.near(jt(0.1, 0.2), 0.2, 1e-12, "held at the until key")
		expect.near(jt(0.15, 0.2), 0.2, 1e-12, "held at the until key")
		expect.near(jt(0.19, 0.2), 0.2, 1e-12, "held at the until key")
		expect.near(jt(0.3, 0.2), 0.3, 1e-12, "the shot's clock after it")
		expect.near(jt(0.7, 0.2), 0.5, 1e-12, "clamped at the last key")
		expect.truthy(jt(0.3, nil) > 0.3, "without: still fast")
		-- continuous through the hand-over (1/1200 s steps never jump more than the fast clock's own step)
		local prev = jt(0, 0.2)
		for i = 1, 600 do
			local v = jt(i / 1200, 0.2)
			expect.truthy(v >= prev - 1e-12 and v - prev <= 2.5 / 1200 + 1e-9, `step at {i / 1200}`)
			prev = v
		end
		-- keyTimeOf
		local named = { { t = 0, pose = "@from" }, { t = 0.17, pose = "SpikeScrunch" } }
		expect.equal(PoseMath.keyTimeOf(named, "SpikeScrunch"), 0.17)
		expect.equal(PoseMath.keyTimeOf(named, "Nope"), nil)
		expect.equal(PoseMath.keyTimeOf(named, nil), nil)
		-- poseTurn: >= legTurn, the whole turn of a non-leg joint, symmetric, 0 on itself
		expect.near(PoseMath.poseTurn(POSES.SpikeFollow, POSES.SpikeFollow), 0, 1e-4) -- CFrame round trip
		expect.truthy(
			PoseMath.poseTurn(POSES.SpikeTuckHold, POSES.SpikeFollow)
				>= PoseMath.legTurn(POSES.SpikeTuckHold, POSES.SpikeFollow) - 1e-9,
			">= legTurn"
		)
		expect.near(
			PoseMath.poseTurn({ LeftElbow = { pitch = 10 } }, { LeftElbow = { pitch = 50 } }),
			40,
			1e-4
		)
		expect.near(
			PoseMath.poseTurn(POSES.SpikeFollow, POSES.FlightRise),
			PoseMath.poseTurn(POSES.FlightRise, POSES.SpikeFollow),
			1e-4
		)
		-- tuckTurns' settle: the farthest of the Settle poses, 0 without
		local _, _, a = TUCK_TURNS(1)
		local _, _, none =
			PoseMath.tuckTurns(POSES.SpikeAction, POSES.SpikeScrunch, POSES.SpikeTuckHold, POSES.SpikeFollow)(
				1
			)
		expect.equal(none, 0)
		expect.near(a, PoseMath.poseTurn(POSES.SpikeFollow, POSES.FlightRise), 1e-9)
		-- paceUnfold After: the authored keys at 690: the @hold key moves to unfold + settle / 690 (Linear), the unfold
		-- key itself stays
		local paced, pace = PoseMath.paceUnfold(SPIKE.Keys, PACE_KEYS, TUCK_TURNS, 1, 690, 1, SPIKE.Easing)
		expect.equal(pace, 1)
		local tU, tA = PoseMath.keyTimeOf(paced, "SpikeFollow"), PoseMath.keyTimeOf(paced, "@hold")
		expect.near(tU :: number, 0.5, 1e-12)
		expect.near(tA :: number, 0.5 + a / 690, 1e-9)
		expect.truthy(a / 690 > 0.1, "the settle needs more than the authored 0.1 s")
		-- without After: the @hold key stays
		local plain = PoseMath.paceUnfold(
			SPIKE.Keys,
			{ Tuck = PACE_KEYS.Tuck, Hold = PACE_KEYS.Hold, Unfold = PACE_KEYS.Unfold },
			TUCK_TURNS,
			1,
			690,
			1,
			SPIKE.Easing
		)
		expect.near(PoseMath.keyTimeOf(plain, "@hold") :: number, 0.6, 1e-12)
		-- a non-monotonic need (A-246's scan): the largest dial that fits (0.7), not one a plain bisection lands on (0.1)
		local bump = function(k: number): (number, number, number)
			return 0, if k > 0.7 then 100 elseif k > 0.6 then 10 elseif k > 0.1 then 100 else 10, 0
		end
		local _, kb = PoseMath.paceUnfold(SPIKE.Keys, PACE_KEYS, bump, 1, 100, 1, SPIKE.Easing) -- span 0.33: 10 fits, 100 not
		expect.truthy(kb > 0.69 and kb <= 0.7 + 1e-6, `bump dial {kb}`)
		-- Config + wiring
		expect.equal(SPIKE.FastUntil, "SpikeScrunch")
		expect.equal(SPIKE.FitToAir.After, "@hold")
		expect.equal(SPIKE.Keys[#SPIKE.Keys].pose, "@hold")
		expect.equal(SPIKE.Keys[#SPIKE.Keys].Easing, "Linear")
		local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		expect.truthy(
			string.find(src, "PoseMath.keyTimeOf(keys, def.FastUntil)", 1, true) ~= nil,
			"sampleOneShot passes the FastUntil key time"
		)
		expect.truthy(
			string.find(src, "After = fit.After", 1, true) ~= nil
				and string.find(src, "POSES[fit.Unfold], settle)", 1, true) ~= nil,
			"fitToAir paces the settle"
		)
		local bench = fs.readFile("tests/PoseBench.luau")
		local sim = fs.readFile("tests/FlightSim.luau")
		expect.truthy(
			string.find(bench, "PoseMath.keyTimeOf(keys, def.FastUntil)", 1, true) ~= nil,
			"PoseBench"
		)
		expect.truthy(
			string.find(sim, "PoseMath.keyTimeOf(named, def.FastUntil)", 1, true) ~= nil,
			"FlightSim"
		)
	end)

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
		-- A-246: tuckTurns is over every joint (poseTurn) now; the legs' own unfold still shrinks with the dial
		local function legsU(k: number): number
			return PoseMath.legTurn(
				PoseMath.exaggerate(POSES.SpikeAction, POSES.SpikeTuckHold, k),
				POSES.SpikeFollow
			)
		end
		expect.truthy(legsU(0) < legsU(1), "a smaller dial unfolds the legs less")
		for _, k in { 0, 0.5, 1 } do
			local h, u = TUCK_TURNS(k)
			expect.truthy(u >= legsU(k) - 1e-9, `every joint >= the legs at dial {k}`)
			expect.truthy(h >= 0, "")
		end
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

	-- R-233: the touchdown frame as the game draws it. Live, the Humanoid's grounded flag flips while the root is still
	-- ~1.1 studs above its take-off height (Anim.ToeClearLift), about a frame before the root is back there, and that
	-- grounded frame plants the feet (the landing shot's FootPlant), so whatever the A-239 flatten had not turned yet turned
	-- in that one frame (679-1666 deg/s live; offline it ran to the take-off height and never drew the grounded frame).
	-- The rows replay touchdowns frame by frame as BodyAnimator.stepCharacter draws them: an airborne frame = its pose +
	-- PoseMath.toeClear at toeClearWeight(JumpMath.flagLandIn(h, vy, g, w, c, ToeClearLift, dt)); from the first grounded
	-- frame on, the landing shot (Landing, or SpikeLanding after a spike: landingShotFor) from the last drawn pose ("@from",
	-- its LandScale key at the flip's vy), foot-planted. Bar: the ankles turn <= 720 deg/s (PoseGuard.jointStep / that
	-- frame's dt) from 0.15 s before the flip to 0.1 s after it.
	local TD_BAR, TD_BEFORE, TD_AFTER = PoseGuard.STEP_MAX * 60, 0.15, 0.1
	-- mutant switch: the flatten's clock as before R-233 (down to the take-off height, no frame early)
	local oldClock = false
	type TdFrame = { number } -- { airborne 1 / 0, h above take-off, vy, dt, t (synthetic: s after the apex) }
	local function toeW(h: number, vy: number, w: number, c: number, dt: number): number
		local left = if oldClock
			then JumpMath.timeToLand(h, vy, G, w, c)
			else JumpMath.flagLandIn(h, vy, G, w, c, Tune.get("Anim.ToeClearLift"), dt)
		return PoseMath.toeClearWeight(left, Tune.get("Anim.ToeClearTime"))
	end
	local LEG = RigFK.leg()
	local function landingAt(def: any, from: PoseMath.Pose, s: number, t: number): PoseMath.Pose
		local key = PoseMath.landingKey(POSES.Landing, s, LEG.thigh, LEG.shin)
		local keys: { PoseMath.Key } = {}
		for i, k in def.Keys do
			keys[i] = {
				t = k.t,
				pose = if k.pose == "@from" then from elseif k.pose == "@hold" then POSES.Stance else key,
				easing = k.Easing,
			}
		end
		return PoseMath.footPlant(PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, def.Slerp))
	end
	-- the worst ankle rate over the window (deg/s) and where, for one touchdown's frames
	local function replay(
		frames: { TdFrame },
		w: number,
		c: number,
		airPose: (TdFrame) -> PoseMath.Pose,
		spiked: boolean
	): (number, string)
		local flip = 0
		for i, f in frames do
			if f[1] == 0 then
				flip = i
				break
			end
		end
		assert(flip > 1, "the frames hold a flip")
		local at: { number } = { [flip] = 0 }
		for i = flip - 1, 1, -1 do
			at[i] = at[i + 1] - frames[i + 1][4]
		end
		for i = flip + 1, #frames do
			at[i] = at[i - 1] + frames[i][4]
		end
		local def = Config.Anim.OneShots[PoseMath.landingShotFor("Landing", spiked) :: string]
		local s = PoseMath.landScale(frames[flip][3], spiked, Config.Anim.LandScale)
		local worst, where = 0, ""
		local prev: PoseMath.Pose? = nil
		local from: PoseMath.Pose = POSES.Stance
		for i, f in frames do
			local pose: PoseMath.Pose
			if i < flip then
				pose = PoseMath.toeClear(airPose(f), toeW(f[2], f[3], w, c, f[4]))
				from = pose
			else
				pose = landingAt(def, from, s, at[i])
			end
			if prev and at[i] >= -TD_BEFORE - 1e-9 and at[i] <= TD_AFTER + 1e-9 then
				for _, a in { "LeftAnkle", "RightAnkle" } do
					local r = PoseGuard.jointStep(a, (prev :: any)[a], (pose :: any)[a]) / f[4]
					if r > worst then
						worst, where = r, string.format("%s %+.3f s", a, at[i])
					end
				end
			end
			prev = pose
		end
		return worst, where
	end
	local function flightAt(f: TdFrame): PoseMath.Pose
		return PoseMath.flightPose(FLIGHT, f[3], FLIGHT_TUNE.FullVy)
	end
	-- the captured touchdowns (tests/data/R233Touchdowns.json: BodyAnimator's own per-frame read in Studio, 9 plain jumps)
	local function capturedSweep(): (number, string, { string })
		local doc = serde.decode("json", fs.readFile("tests/data/R233Touchdowns.json"))
		local worst, where, lines = 0, "", {}
		for _, j in doc.jumps do
			local c = if j.run then Tune.get("Jump.RunFloatGravityCut") else Tune.get("Jump.FloatGravityCut")
			local w = JumpMath.windowFromTime(Tune.get("Jump.FloatTime"), G, c)
			local r, at = replay(j.frames, w, c, flightAt, false)
			local tag = string.format("hold %.2f %s", j.hold, if j.run then "run" else "stand")
			table.insert(lines, string.format("%s %.0f (%s)", tag, r, at))
			if r > worst then
				worst, where = r, `{tag} {at}`
			end
		end
		return worst, where, lines
	end
	-- synthetic touchdowns: apex `h`, frames at `fps` from the apex at `phase` of a frame, the flag flipping once the root
	-- is <= `flagAt` above the take-off height (the measured 1.07 / 1.10), the plain flight hold and the spike (+ drift)
	local function syntheticSweep(): (number, string)
		local worst, where = 0, ""
		for _, h in { 7, 9, 13, 14.8 } do
			local w, c = floatOf(h)
			local tLand = JumpMath.timeToLand(h, 0, G, w, c)
			for _, fps in { 30, 60, 144 } do
				for _, phase in { 0, 0.25, 0.5, 0.75 } do
					for _, flagAt in { 1.07, 1.1 } do
						local frames: { TdFrame } = {}
						local k, landedAt = 0, nil :: number?
						while true do
							local t = (k + phase) / fps
							k += 1
							local up = h + JumpMath.riseAfter(0, t, G, w, c)
							local air = up > flagAt and not landedAt
							if not air and not landedAt then
								landedAt = t
							end
							table.insert(
								frames,
								{ if air then 1 else 0, up, JumpMath.vyAfter(0, t, G, w, c), 1 / fps, t }
							)
							if landedAt and t > landedAt + TD_AFTER then
								break
							end
						end
						for _, spiked in { false, true } do
							local airPose = function(f: TdFrame): PoseMath.Pose
								local t = f[5]
								local drift =
									PoseMath.flightDrift(JumpMath.airTime(h, G, w, c) / 2 + t, 0, 1, 1, DRIFT)
								local hold = holdFor(h)(t)
								local pose = if spiked
									then sample(tLand, Config.Anim.SpikeScrunch, t, hold)
									else hold
								return PoseMath.addRaw(pose, drift)
							end
							local r, at = replay(frames, w, c, airPose, spiked)
							if r > worst then
								worst, where =
									r,
									string.format(
										"h %s %d fps phase %.2f flag %.2f %s %s",
										tostring(h),
										fps,
										phase,
										flagAt,
										if spiked then "spike" else "plain",
										at
									)
							end
						end
					end
				end
			end
		end
		return worst, where
	end

	test(
		"R-233: touchdown through the grounded flag, captured live frames (9 Studio jumps) + 7 / 9 / 13 / 14.8 at 30 / 60 / 144 fps, plain + spike: ankles <= 720 deg/s from -0.15 to +0.1 s",
		function()
			expect.equal(Tune.get("Anim.ToeClearLift"), 1.1)
			local cw, cwhere, lines = capturedSweep()
			print(
				`[SpikeFit R-233] captured: worst {string.format("%.0f", cw)} deg/s ({cwhere}); {table.concat(
					lines,
					"; "
				)}`
			)
			local sw, swhere = syntheticSweep()
			print(`[SpikeFit R-233] synthetic: worst {string.format("%.0f", sw)} deg/s ({swhere})`)
			expect.truthy(cw <= TD_BAR, `captured {cw} deg/s ({cwhere})`)
			expect.truthy(sw <= TD_BAR, `synthetic {sw} deg/s ({swhere})`)
			-- the wiring: the flight frames' flatten reads flagLeft (the flag's clock), with this frame's dt
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			expect.truthy(
				string.find(
					src,
					'PoseMath.toeClear(pose, PoseMath.toeClearWeight(flagLeft(st, dt), Tune.get("Anim.ToeClearTime")))',
					1,
					true
				) ~= nil,
				"the flatten counts down to the grounded flag"
			)
			expect.truthy(
				string.find(src, 'Tune.get("Anim.ToeClearLift"),\n\t\tdt\n', 1, true) ~= nil,
				"flagLeft passes the lift and dt"
			)
		end
	)

	test(
		"R-233 mutant: the flatten's clock down to the take-off height (before R-233) snaps the ankles on the grounded frame",
		function()
			oldClock = true
			local ok, cw, cwhere = pcall(capturedSweep)
			local ok2, sw, swhere = pcall(syntheticSweep)
			oldClock = false
			assert(ok, cw)
			assert(ok2, sw)
			print(
				`[SpikeFit R-233 mutant] old clock: captured {string.format("%.0f", cw :: number)} deg/s ({cwhere}), synthetic {string.format(
					"%.0f",
					sw :: number
				)} ({swhere})`
			)
			expect.truthy((cw :: number) > TD_BAR, `captured {cw}`)
			expect.truthy((sw :: number) > TD_BAR, `synthetic {sw}`)
		end
	)

	test("R-233: JumpMath.flagLandIn rows", function()
		local g, w, c = 196.2, 0, 0
		-- 0 when at / below the lift and falling; minus dt; never negative
		expect.equal(JumpMath.flagLandIn(1.1, -30, g, w, c, 1.1, 1 / 60), 0)
		expect.equal(JumpMath.flagLandIn(0.5, -30, g, w, c, 1.1, 1 / 60), 0)
		local full = JumpMath.timeToLand(2.1 - 1.1, -30, g, w, c)
		expect.near(
			JumpMath.flagLandIn(2.1, -30, g, w, c, 1.1, 0),
			full,
			1e-12,
			"dt 0 = timeToLand above the lift"
		)
		expect.near(JumpMath.flagLandIn(2.1, -30, g, w, c, 1.1, 0.01), full - 0.01, 1e-12, "one frame early")
		expect.equal(JumpMath.flagLandIn(2.1, -30, g, w, c, 1.1, 1), 0)
		expect.near(JumpMath.flagLandIn(2.1, -30, g, w, c, 1.1, -1), full, 1e-12, "a negative dt counts as 0")
		-- rising from the take-off height: the crossing of the lift on the way down
		local h0 = JumpMath.flagLandIn(0, 40, g, w, c, 1.1, 0)
		expect.near(JumpMath.timeToLand(-1.1, 40, g, w, c), h0, 1e-12)
		expect.truthy(h0 < JumpMath.timeToLand(0, 40, g, w, c), "earlier than the take-off height")
		expect.near(h0, (40 + math.sqrt(1600 - 2 * g * 1.1)) / g, 1e-9)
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
			'PoseMath.toeClear(pose, PoseMath.toeClearWeight(flagLeft(st, dt), Tune.get("Anim.ToeClearTime")))',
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
			string.find(src, "local tLand = PoseMath.airBudget(airLeft(st),", 1, true) ~= nil,
			"the spike fit shares airLeft"
		)
	end)
end
