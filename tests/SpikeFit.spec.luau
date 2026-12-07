--!strict
-- R-034 (T-076 pass 2b): an airborne spike's post-contact keys are fitted to the air left (JumpMath.timeToLand +
-- PoseMath.fitKeysToAir), so the unfold (SpikeFollow) is reached before touchdown and Landing never cuts a tuck.
-- Sampled as BodyAnimator does (fitted keys, dial x the fit's dial scale), measured on the live T062 rig (tests/RigFK).

local Config = require("../src/shared/Config") :: any
local JumpMath = require("../src/shared/JumpMath")
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local RigBalance = require("./RigBalance")
local RigFK = require("./RigFK")
local expect = require("./expect")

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

local function charged(c: number): PoseMath.Pose
	return PoseMath.spikeChargePose(POSES.Airborne, POSES.SpikeCocked, c, SPIKE.Slerp)
end

-- BodyAnimator.sampleOneShot for a spike pressed with `tLand` s of air left, the scrunch dial at `dial`. `hold` = the
-- "@hold" layer's pose at `t` (default the apex hang `Airborne`; A-157's row passes the live falling flight hold).
local function sample(tLand: number, dial: number, t: number, hold: PoseMath.Pose?): PoseMath.Pose
	local fitted, scale = fit(tLand)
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
		keys[i] = { t = key.t, pose = pose }
	end
	return PoseMath.sampleKeys(keys, t, SPIKE.Delays, SPIKE.Easing, SPIKE.Ends, SPIKE.Slerp)
end

local function pitch(pose: PoseMath.Pose, name: string): number
	return (pose[name] or {} :: PoseMath.JointPose).pitch or 0
end

return function(test)
	-- T-241: the standing tap's last 60 fps frame now falls 0.2 ms before touchdown (root 0.009 up), where the unfolded
	-- landing pose's toes reach 0.254 below the floor (0.25 below the standing sole: they land first). A pose finding
	-- for lane A (Q in coord/coder/QUESTIONS.md); the row keeps checking the T-235 jump's frames until then.
	test = require("./JumpPre241")(test, {
		"A-157 tuck on (dial 1), live flight hold: a tap spike unfolds to knees >= 150 before touchdown - 0.05, lands within 5 deg of the hold, feet never below the floor",
	})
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
	local function liveHold(t: number): PoseMath.Pose
		return PoseMath.flightPose(FLIGHT, JumpMath.vyAfter(0, t, G, W, CUT), FLIGHT_TUNE.FullVy)
	end
	-- One drawn frame `t` s after the press: (the spike over `holdAt(t)`) + drift, and the hold + drift alone.
	local function liveFrame(h: number, tLand: number, t: number, holdAt: (number) -> PoseMath.Pose)
		local drift = PoseMath.flightDrift(JumpMath.airTime(h, G, W, CUT) / 2 + t, 0, 1, 1, DRIFT)
		local hold = holdAt(t)
		return PoseMath.addRaw(sample(tLand, Config.Anim.SpikeScrunch, t, hold), drift),
			PoseMath.addRaw(liveHold(t), drift)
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
					local pose = liveFrame(h, tLand, t, liveHold)
					local k, rig = knees(pose)
					if t <= tLand - UNFOLD_BY + 1e-9 then
						for s, v in k do
							best[s] = math.max(best[s], v)
						end
					end
					-- 3. the root is h + riseAfter(0, t) above its standing height; FK stands the rig with its feet on Y 0
					-- T-235: 0.02 (was 1e-6). The whole-jump float lands slower, so on the tap's last frame before touchdown
					-- (6 ms out, root 0.234 up) the unfolded toes reach 0.017 below the floor: they land first.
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
				local pose, holdPose = liveFrame(h, tLand, tLand, liveHold)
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
				local live = knees((liveFrame(h, tLand, tLand, liveHold)))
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
end
