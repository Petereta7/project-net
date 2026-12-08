--!strict
-- A-250 (Q-195): a landing shot under a run start. Live (T-184 part A slice 2), SpikeLanding kept its crouched legs under
-- a root that ran off the touchdown, so both planted feet skated ~0.45-0.5 s (plain Landing ~0.2 s). Now a LegsToRun
-- landing shot hands Root and the legs to the hold once the root's ground speed reaches Anim.LandRun.Speed
-- (PoseMath.landRunStep, over LandRun.Time, never faster than LandRun.Rate on the widest leg gap, PoseMath.legGap), and
-- the trunk / arms keep the shot's settle (PoseMath.handLegs).
--
-- The rows replay BodyAnimator.stepCharacter's grounded frames from the touchdown: the hold is Idle until the run start,
-- then blends (QuadOut over Anim.BlendIn, as the hold switch does) to the run's hold: "None" (Anim.RunCycle 0, the
-- default: Roblox's Animate run draws the legs, our layer's weight fades) or our RunCycle ("Run", Anim.RunCycle 1). The
-- shot is sampled as sampleOneShot does (@from = the drawn touchdown pose, the LandScale Landing key, @hold = the hold
-- as written; a weight-0 layer borrows its neighbour's pose), foot-planted, then handed over.
--   * Rate: every Root / leg joint as drawn (over the Animator's rest: what our weight puts on screen) turns <= 720 deg/s
--     (the human's 12 deg a 60 fps frame), touchdown -> +0.8 s, at 1/1200 s and 30 / 60 / 144 fps. Under our RunCycle
--     (off by default, T-215) the row reads what the handover adds on top of the hold's own turn that frame: the hold's
--     switch blend from Idle (T-168.2, QuadOut over BlendIn) alone turns a hip ~660 deg/s, and the run's one-frame snaps
--     (RunCycle.inTransition, its stepped look, ~25000 deg/s by design) are skipped, as the run's own rows do.
--   * Skate: under Animate's run every leg joint we still draw is a planted crouch the root drags along, so the skate is
--     the root's travel x our leg weight (studs), touchdown -> +0.8 s. Bar: SpikeLanding (and Landing) with the handover
--     <= plain Landing today (no handover), for run starts at +0 / +0.1 / +0.3 s; where Landing today only gets lower
--     by popping (its tail at +0.3: 911 deg/s), <= the least a <= 720 deg/s fade allows (skateVs).
-- Mutants (rows below): no handover (LandRun.Speed past any speed) -> SpikeLanding's skate > Landing's (fails the bar);
-- a hard cut (Time ~0, Rate ~inf) -> the rate row fails.

local Config = require("../src/shared/Config") :: any
local JumpMath = require("../src/shared/JumpMath")
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local RunCycle = require("../src/shared/RunCycle")
local Tune = require("../src/shared/Tune")
local RigFK = require("./RigFK")
local expect = require("./expect")
local fs = require("@lune/fs")

type Pose = PoseMath.Pose
type Layer = PoseMath.LegLayer

local POSES: { [string]: Pose } = {}
for name, def in Config.Anim.Poses do
	POSES[name] = PoseMath.expand(def)
end
local SHOTS = Config.Anim.OneShots
local LEG = RigFK.leg()
local G = 196.2
local RATE_BAR = PoseGuard.STEP_MAX * 60 -- 720 deg/s
local SPEED = 17 -- the live run-off speed (Q-195: 16.5-17.4 studs/s)
local WINDOW = 0.8 -- s after touchdown (SpikeLanding lasts 0.72)
local HEIGHTS = { 7, 9, 13, 14.8 }
local FPS = { 30, 60, 144 }
local STARTS = { 0, 0.1, 0.3 }

-- Root and the legs (what handLegs hands over; PoseMath.jointWeight's leg side)
local LEGS: { string } = {}
for _, name in PoseMath.Joints do
	if not PoseMath.UpperBody[name] then
		table.insert(LEGS, name)
	end
end

local function params(over: { [string]: number }?): PoseMath.LandRunParams
	local p = {
		Speed = Tune.get("Anim.LandRun.Speed"),
		Time = Tune.get("Anim.LandRun.Time"),
		Rate = Tune.get("Anim.LandRun.Rate"),
	}
	for k, v in over or {} do
		(p :: any)[k] = v
	end
	return p
end

-- the touchdown's vy for an apex h (the standing float)
local function vyFor(h: number): number
	local c = Tune.get("Jump.FloatGravityCut")
	local w = JumpMath.windowFromTime(Tune.get("Jump.FloatTime"), G, c)
	return JumpMath.vyAfter(0, JumpMath.timeToLand(h, 0, G, w, c), G, w, c)
end

-- BodyAnimator's lerpLayer (a weight-0 side borrows the other's pose)
local function lerpLayer(a: Layer, b: Layer, k: number): Layer
	local pa = if math.max(a.w, a.legW or 0) <= 0 then b.pose else a.pose
	local pb = if math.max(b.w, b.legW or 0) <= 0 then a.pose else b.pose
	return { pose = PoseMath.lerpPose(pa, pb, k), w = a.w + (b.w - a.w) * k }
end

-- sampleOneShot for a landing def: @from / the scaled Landing key / @hold
local function sampleShot(def: any, from: Pose, key: Pose, hold: Layer, t: number): Layer?
	local keys = def.Keys
	if t >= keys[#keys].t then
		return nil
	end
	local layers: { Layer } = {}
	for i, k in keys do
		layers[i] = if k.pose == "@from"
			then { pose = from, w = 1 }
			elseif k.pose == "@hold" then hold
			else { pose = key, w = 1 }
	end
	local poseKeys: { PoseMath.Key } = {}
	for i, layer in layers do
		local pose = layer.pose
		if layer.w <= 0 then
			for d = 1, #layers do
				local other = layers[i + d] or layers[i - d]
				if other and other.w > 0 then
					pose = other.pose
					break
				end
			end
		end
		poseKeys[i] = { t = keys[i].t, pose = pose, easing = keys[i].Easing }
	end
	local w = layers[#layers].w
	for i = 2, #keys do
		if t < keys[i].t then
			local u =
				PoseMath.ease(keys[i].Easing or def.Easing, (t - keys[i - 1].t) / (keys[i].t - keys[i - 1].t))
			w = layers[i - 1].w + (layers[i].w - layers[i - 1].w) * u
			break
		end
	end
	return { pose = PoseMath.sampleKeys(poseKeys, t, def.Delays, def.Easing, def.Ends, def.Slerp), w = w }
end

export type Run = {
	shot: string,
	h: number,
	dt: number,
	start: number,
	cycle: boolean, -- true: our RunCycle hold (Anim.RunCycle 1); false: "None" (Animate's run, the default)
	p: PoseMath.LandRunParams?, -- nil = no handover (today's game)
	noFreeze: boolean?, -- mutant: the shot's own legs under the fade (no `frozen`)
}

-- One landing: the worst Root / leg rate (deg/s) and where, and the skate (studs; under Animate's run only)
local function replay(r: Run): (number, string, number, number, number)
	local def = SHOTS[r.shot]
	local spiked = r.shot == "SpikeLanding"
	local s = PoseMath.landScale(vyFor(r.h), spiked, Config.Anim.LandScale)
	local key = PoseMath.landingKey(POSES.Landing, s, LEG.thigh, LEG.shin)
	local from = PoseMath.toeClear(POSES.FlightFall, 1) -- the last airborne frame: the flatten whole (R-233)
	local idle: Layer = { pose = POSES.Idle, w = 1 }
	local runP = RunCycle.defaults()
	local blendIn = Tune.get("Anim.BlendIn")
	local h, phase, wasRun = 0, 0, false
	local frozen: Pose? = nil
	local w0: number? = nil
	local gap0 = 0
	local prevLegs: Pose?, prevW: number? = nil, nil
	local prev: { [string]: PoseMath.JointPose } = {}
	for _, name in LEGS do
		prev[name] = from[name]
	end
	local worst, where, skate = 0, "", 0
	local prevSnap = false
	local prevHold: { [string]: PoseMath.JointPose }? = nil
	local n = math.floor(WINDOW / r.dt + 0.5)
	for i = 0, n do
		local t = i * r.dt
		local running = t >= r.start - 1e-9
		local speed = if running then SPEED else 0
		-- the hold as written (holdOut): Idle planted; from the run start the switch blend to the run's hold
		local hold: Layer
		local snap = false
		if running then
			phase = RunCycle.stepPhase(phase, wasRun, speed, r.dt, runP)
			wasRun = true
			local target: Layer = if r.cycle
				then { pose = RunCycle.pose(phase, runP, RunCycle.T062), w = 1 }
				else { pose = {}, w = 0 }
			hold = lerpLayer(idle, target, PoseMath.ease("QuadOut", (t - r.start) / blendIn))
			snap = r.cycle and RunCycle.inTransition(phase, runP)
		else
			hold = { pose = PoseMath.footPlant(idle.pose), w = 1 }
		end
		local sampled = sampleShot(def, from, key, hold, t)
		if not sampled and r.p and PoseMath.landRunOpen(h) then
			sampled = hold -- the shot over, its handover finishes on the hold (BodyAnimator)
		end
		local layer: Layer
		if sampled then
			local planted = PoseMath.footPlant(sampled.pose)
			layer = { pose = planted, w = sampled.w }
			if r.p then
				h = PoseMath.landRunStep(
					h,
					speed,
					PoseMath.legGap(frozen or prevLegs or planted, hold),
					r.dt,
					r.p
				)
				if h > 0 then
					if not frozen then
						frozen, w0 = prevLegs or planted, prevW or sampled.w
						gap0 = PoseMath.legGap(frozen :: Pose, hold)
					end
					layer = if r.noFreeze
						then PoseMath.handLegs(layer, hold, h)
						else PoseMath.handLegs(layer, hold, h, frozen, w0)
				end
				prevLegs, prevW = planted, sampled.w
			end
		else
			layer = hold
		end
		local legW = layer.legW or layer.w
		local holdDrawn: { [string]: PoseMath.JointPose } = {}
		for _, name in LEGS do
			holdDrawn[name] = PoseMath.lerpJoint(nil, hold.pose[name], math.clamp(hold.legW or hold.w, 0, 1))
		end
		-- drawn over the Animator's rest (what our weight puts on screen)
		local drawn: { [string]: PoseMath.JointPose } = {}
		for _, name in LEGS do
			drawn[name] = PoseMath.lerpJoint(nil, layer.pose[name], math.clamp(legW, 0, 1))
		end
		if i > 0 and not (snap or prevSnap) then
			for _, name in LEGS do
				local rate = PoseGuard.jointStep(name, prev[name], drawn[name]) / r.dt
				if r.cycle and running and prevHold then
					-- under our RunCycle: what the handover adds on top of the hold's own turn this frame (its switch
					-- blend from Idle, T-168.2: ~660 deg/s at a hip here, not the handover's)
					local own = PoseGuard.jointStep(name, prevHold[name], holdDrawn[name]) / r.dt
					rate = math.max(rate - own, 0)
				end
				if rate > worst then
					worst, where = rate, string.format("%s %+.3f s", name, t)
				end
			end
		end
		if i > 0 and not r.cycle then
			skate += speed * r.dt * math.clamp(legW, 0, 1)
		end
		prev, prevSnap = drawn, snap
		prevHold = if running then holdDrawn else nil
	end
	return worst, where, skate, gap0, w0 or 0
end

local function sweep(
	shot: string,
	cycle: boolean,
	p: PoseMath.LandRunParams?,
	noFreeze: boolean?
): (number, string)
	local worst, where = 0, ""
	for _, hgt in HEIGHTS do
		for _, dt in { 1 / 1200, 1 / 30, 1 / 60, 1 / 144 } do
			for _, start in STARTS do
				local r, at = replay({
					shot = shot,
					h = hgt,
					dt = dt,
					start = start,
					cycle = cycle,
					p = p,
					noFreeze = noFreeze,
				})
				if r > worst then
					worst, where =
						r, string.format("h %s %.0f Hz start %.1f %s", tostring(hgt), 1 / dt, start, at)
				end
			end
		end
	end
	return worst, where
end

-- skate (studs) per (h, fps, start): the shot with `p` vs plain Landing today. Where Landing today skates less only
-- by turning faster than the bar (a run start in its tail: 911 deg/s at +0.3, see the rate row's note), the bar is the
-- least any <= 720 deg/s fade can skate from the handover's first frame: the root's speed x w0 x (gap / 720) / 2 (a
-- linear fade of the widest joint's gap at 720 deg/s, the Time floor included, + one frame), x 720 / LandRun.Rate (the
-- pace keeps that margin for the poses' own motion). Returns the worst excess over the bar.
local function skateVs(shot: string, p: PoseMath.LandRunParams?): (number, string, number, number)
	local excess, where, mine, base = -math.huge, "", 0, 0
	for _, hgt in HEIGHTS do
		for _, fps in FPS do
			for _, start in STARTS do
				local _, _, a, gap, w0 =
					replay({ shot = shot, h = hgt, dt = 1 / fps, start = start, cycle = false, p = p })
				local _, _, b =
					replay({ shot = "Landing", h = hgt, dt = 1 / fps, start = start, cycle = false })
				local fadeTime = math.max(gap / RATE_BAR, Tune.get("Anim.LandRun.Time"))
				local bar = math.max(
					b,
					(SPEED * w0 * fadeTime / 2 + SPEED / fps) * RATE_BAR / Tune.get("Anim.LandRun.Rate")
				)
				if a - bar > excess then
					excess, where, mine, base =
						a - bar, string.format("h %s %d fps start %.1f", tostring(hgt), fps, start), a, bar
				end
			end
		end
	end
	return excess, where, mine, base
end

return function(test)
	test(
		"A-250: PoseMath.landRunStep rows (start at Speed, Time, the Rate pace on the gap, completes once started)",
		function()
			local p = { Speed = 4, Time = 0.12, Rate = 540 }
			expect.equal(PoseMath.landRunStep(0, 3.9, 10, 1 / 60, p), 0) -- below Speed: nothing
			expect.near(PoseMath.landRunStep(0, 4, 10, 1 / 60, p), (1 / 60) / 0.12, 1e-9) -- small gap: over Time
			expect.near(PoseMath.landRunStep(0, 17, 108, 1 / 60, p), (1 / 60) * 540 / 108, 1e-9) -- wide gap: Rate-paced
			expect.near(PoseMath.landRunStep(0.5, 0, 10, 1 / 60, p), 0.5 + (1 / 60) / 0.12, 1e-9) -- started: completes
			expect.equal(PoseMath.landRunStep(0.99, 17, 10, 1 / 60, p), 1) -- clamped
			expect.equal(PoseMath.landRunStep(1, 0, 10, 1 / 60, p), 1)
			expect.equal(PoseMath.landRunStep(0.3, 17, 10, -1, p), 0.3) -- a negative dt holds
		end
	)

	test(
		"A-250: PoseMath.handLegs / legGap rows (legs + Root to the hold, upper body kept; Animate's hold = weight only)",
		function()
			local shot: Layer = {
				pose = {
					Root = { pitch = -10, offset = Vector3.new(0, -0.5, 0) },
					Waist = { pitch = -5 },
					LeftKnee = { pitch = -80 },
					LeftShoulder = { pitch = 45 },
				},
				w = 1,
			}
			local ours: Layer =
				{ pose = { Root = { pitch = -40 }, LeftKnee = { pitch = 0 }, Waist = { pitch = 20 } }, w = 1 }
			local none: Layer = { pose = {}, w = 0 }
			expect.equal(PoseMath.handLegs(shot, ours, 0), shot)
			local half = PoseMath.handLegs(shot, ours, 0.5)
			expect.near((half.pose.LeftKnee :: any).pitch, -40, 1e-9)
			expect.near((half.pose.Root :: any).pitch, -25, 1e-9)
			expect.near(((half.pose.Root :: any).offset :: Vector3).Y, -0.25, 1e-9)
			expect.near((half.pose.Waist :: any).pitch, -5, 1e-9) -- the trunk keeps the settle
			expect.near((half.pose.LeftShoulder :: any).pitch, 45, 1e-9)
			expect.near(half.legW :: number, 1, 1e-9)
			expect.near(half.w, 1, 1e-9)
			local faded = PoseMath.handLegs(shot, none, 0.25)
			expect.near((faded.pose.LeftKnee :: any).pitch, -80, 1e-9) -- the pose stays; only the weight fades
			expect.near(faded.legW :: number, 0.75, 1e-9)
			expect.near(faded.w, 1, 1e-9)
			-- frozen legs at w0: the legs stay as frozen, the weight fades from w0 (the shot's own legs are not read)
			local frozen: Pose = { LeftKnee = { pitch = -60 }, Root = { pitch = -12 } }
			local f = PoseMath.handLegs(shot, none, 0.5, frozen, 0.8)
			expect.near((f.pose.LeftKnee :: any).pitch, -60, 1e-9)
			expect.near(f.legW :: number, 0.4, 1e-9)
			expect.near((f.pose.Waist :: any).pitch, -5, 1e-9)
			-- toward our hold: weighted by what each side writes ((1 - h) w0 vs h x the hold's)
			local g = PoseMath.handLegs(shot, { pose = ours.pose, w = 0.5 }, 0.5, frozen, 1)
			expect.near((g.pose.LeftKnee :: any).pitch, -60 + 60 * (0.25 / 0.75), 1e-9)
			expect.near(g.legW :: number, 0.75, 1e-9)
			expect.truthy(
				PoseMath.landRunOpen(0.5) and not PoseMath.landRunOpen(0) and not PoseMath.landRunOpen(1)
			)
			expect.truthy(not PoseMath.landRunOpen(nil))
			-- a fading hold (w 0.5) gaps against both its pose and rest
			expect.near(
				PoseMath.legGap(
					{ LeftKnee = { pitch = -10 } },
					{ pose = { LeftKnee = { pitch = -70 } }, w = 0.5 }
				),
				60,
				1e-9
			)
			expect.near(
				PoseMath.legGap(
					{ LeftKnee = { pitch = -70 } },
					{ pose = { LeftKnee = { pitch = -60 } }, w = 0.5 }
				),
				70,
				1e-9
			)
			expect.near(PoseMath.legGap(shot.pose, ours), 80, 1e-9) -- knee 80 (Root 30, Waist is upper body)
			expect.near(PoseMath.legGap(shot.pose, none), 80, 1e-9) -- against rest
		end
	)

	test(
		"A-250: under a run start every Root / leg joint <= 720 deg/s, touchdown -> +0.8 s (Landing / SpikeLanding / BlockLanding; Animate's run and our RunCycle; 1/1200 s and 30 / 60 / 144 fps; starts +0 / +0.1 / +0.3)",
		function()
			local lines = {}
			local worstAll = 0
			for _, shot in { "Landing", "SpikeLanding", "BlockLanding" } do
				for _, cycle in { false, true } do
					local w, at = sweep(shot, cycle, params())
					table.insert(
						lines,
						string.format("%s %s %.0f (%s)", shot, if cycle then "RunCycle" else "Animate", w, at)
					)
					worstAll = math.max(worstAll, w)
					expect.truthy(
						w <= RATE_BAR,
						`{shot} {if cycle then "RunCycle" else "Animate"}: {w} deg/s at {at}`
					)
				end
			end
			print(
				`[LandRun A-250] rate: worst {string.format("%.0f", worstAll)}; {table.concat(lines, "; ")}`
			)
		end
	)

	test(
		"A-250: the skate under a run start (Animate's run): SpikeLanding / Landing with the handover <= plain Landing today",
		function()
			for _, shot in { "SpikeLanding", "Landing" } do
				local excess, where, mine, base = skateVs(shot, params())
				print(
					string.format(
						"[LandRun A-250] skate %s handover vs Landing today: worst excess %+.3f studs (%s: %.3f vs %.3f)",
						shot,
						excess,
						where,
						mine,
						base
					)
				)
				expect.truthy(excess <= 1e-9, `{shot}: {excess} studs more than Landing today at {where}`)
			end
			-- the numbers per start (h 13, 60 fps)
			local parts = {}
			for _, start in STARTS do
				local _, _, a = replay({
					shot = "SpikeLanding",
					h = 13,
					dt = 1 / 60,
					start = start,
					cycle = false,
					p = params(),
				})
				local _, _, b =
					replay({ shot = "SpikeLanding", h = 13, dt = 1 / 60, start = start, cycle = false })
				local _, _, c =
					replay({ shot = "Landing", h = 13, dt = 1 / 60, start = start, cycle = false })
				table.insert(
					parts,
					string.format("+%.1f: %.2f (was %.2f; Landing today %.2f)", start, a, b, c)
				)
			end
			print(`[LandRun A-250] SpikeLanding skate at h 13 / 60 fps, studs: {table.concat(parts, ", ")}`)
		end
	)

	test(
		"A-250 mutants: no handover -> SpikeLanding skates more than Landing; a hard cut / the shot's own legs under the fade -> over 720 deg/s; plain Landing today pops",
		function()
			local excess = skateVs("SpikeLanding", nil)
			expect.truthy(excess > 0.5, `no handover: SpikeLanding only {excess} studs over Landing`)
			local hard = params({ Time = 1e-3, Rate = 1e6 })
			local w = sweep("SpikeLanding", false, hard)
			expect.truthy(w > RATE_BAR, `hard cut: only {w} deg/s`)
			-- no `frozen`: the shot keeps its own legs (and its @hold key's borrow) under the fade
			local nf = sweep("Landing", false, params(), true)
			expect.truthy(nf > RATE_BAR, `no freeze: only {nf} deg/s`)
			-- today (no handover): a run start in plain Landing's tail pops (the borrow, the hold's fade): reported
			local today, at = sweep("Landing", false, nil)
			print(
				string.format(
					"[LandRun A-250 mutants] no handover: +%.2f studs; hard cut: %.0f deg/s; no freeze: %.0f deg/s; plain Landing today: %.0f deg/s (%s)",
					excess,
					w,
					nf,
					today,
					at
				)
			)
		end
	)

	test(
		"A-250: wiring (BodyAnimator hands a LegsToRun landing shot's legs over after its foot plant; the defs)",
		function()
			for _, shot in { "Landing", "SpikeLanding", "BlockLanding" } do
				expect.truthy(SHOTS[shot].LegsToRun == true, `{shot}.LegsToRun`)
			end
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			for _, needle in
				{
					"if shot.def.LegsToRun and not airborne then",
					"PoseMath.legGap(shot.landLegs or shot.prevLegs or planted, holdOut),",
					"local handed = PoseMath.handLegs(",
					"(shot :: OneShot).landLegs,",
					"(shot :: OneShot).landW",
					"PoseMath.landRunOpen(shot.landRun)",
				}
			do
				expect.truthy(string.find(src, needle, 1, true) ~= nil, `BodyAnimator: {needle}`)
			end
			-- the handover comes after the shot's foot plant
			local plant = string.find(
				src,
				"\telseif footLevel then\n\t\tpose = PoseMath.footPlant(pose, true)",
				1,
				true
			)
			local hand = string.find(src, "local handed = PoseMath.handLegs(", 1, true)
			expect.truthy(plant ~= nil and hand ~= nil and hand > plant, "handLegs after the foot plant")
		end
	)
end
