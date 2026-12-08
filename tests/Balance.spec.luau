--!strict
-- T-110 part A: centre-of-mass balance. The weighted R15 CoM (de Leva 1996 masses, tests/RigBalance) must project inside
-- the foot support polygon on every 60 fps frame of the grounded poses (ready, bump stance, receive, ground sets, serve
-- hold, recharge, landing settle, the dive's planted stand-up), both mirror sides. Intentional momentum frames are exempt
-- only by RigBalance.exemptions(): pose + window + reason.

local Config = require("../src/shared/Config") :: any
local fs = require("@lune/fs")
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local RigBalance = require("./RigBalance")
local RigFK = require("./RigFK")
local expect = require("./expect")

-- Today's failures (T-110 part A STATUS; fixes proposed in Q-049, not silently retuned): timeline -> worst margin at
-- this tree. A listed timeline may not get worse (by more than TOLERANCE), and must still fail (a fix removes its line).
-- Every other checked timeline must pass on every frame.
local KNOWN: { [string]: { worst: number, why: string } } = {
	-- T-181 part 3: Receive (was -0.904) and BackSet (was -0.591) balance on every frame since the foot pin (PinFeet).
	Set = {
		worst = -0.315, -- T-181 part 3 (foot pin): was -0.430
		why = "FootPlant false: heels up on the sheet ankle pitch, the body stays behind the toes",
	},
	Dive = {
		worst = -0.094, -- T-212 part C: was -0.051; the stand-up rises into the lower Ready (Root Y -0.26, knees -50), one
		-- toe-off frame at 1.100 s with the soles 0.17 up
		why = "the stand-up's last toe-off frames before the planted Ready",
	},
}

local function fmt(r: RigBalance.Row): string
	return string.format(
		"%s t=%.3f %s margin %.3f",
		r.timeline,
		r.t,
		if r.mirror then "mirrored" else "plain",
		r.margin or 0 / 0
	)
end

local TLS = RigBalance.timelines()

local function runWindow(w: RigBalance.Window, exemptions: { RigBalance.Exemption }?): { RigBalance.Row }
	return RigBalance.run(w, exemptions, nil, nil, TLS)
end

local function windowOf(name: string): RigBalance.Window
	for _, w in RigBalance.checked() do
		if w.timeline == name then
			return w
		end
	end
	error("no checked window " .. name)
end

return function(test)
	test("Balance: de Leva segment masses sum to 1", function()
		expect.near(RigBalance.totalMass(RigBalance.MASSES), 1, 1e-4)
	end)

	test(
		"Balance: hull + signed margin on a unit square (inside +, edge 0, outside -, segment has no inside)",
		function()
			local sq = RigBalance.hull({
				Vector2.new(0, 0),
				Vector2.new(1, 0),
				Vector2.new(1, 1),
				Vector2.new(0, 1),
				Vector2.new(0.5, 0.5),
			})
			expect.equal(#sq, 4)
			expect.near(RigBalance.margin(sq, Vector2.new(0.5, 0.5)), 0.5, 1e-6)
			expect.near(RigBalance.margin(sq, Vector2.new(0.9, 0.5)), 0.1, 1e-6)
			expect.near(RigBalance.margin(sq, Vector2.new(1, 0.5)), 0, 1e-6)
			expect.near(RigBalance.margin(sq, Vector2.new(1.3, 0.5)), -0.3, 1e-6)
			expect.near(RigBalance.margin(sq, Vector2.new(-0.3, -0.4)), -0.5, 1e-6)
			local seg = RigBalance.hull({ Vector2.new(0, 0), Vector2.new(1, 0) })
			expect.near(RigBalance.margin(seg, Vector2.new(0.5, 0)), 0, 1e-6)
			expect.near(RigBalance.margin(seg, Vector2.new(0.5, 0.2)), -0.2, 1e-6)
		end
	)

	test(
		"Balance: the floor is FK Y 0 (sunk corners count), a floating rig rests on its lowest sole",
		function()
			expect.equal(RigBalance.floorY(-0.2), 0)
			expect.equal(RigBalance.floorY(0.07), 0.07)
			-- a lifted Ready (every sole 0.3 up) is airborne, skipped with that reason
			local rig = RigFK.fk(PoseMath.footPlant(RigBalance.POSES.Ready), nil, RigBalance.RIG)
			local up = {}
			for name, part in rig do
				up[name] = { cf = part.cf + Vector3.new(0, 0.3, 0), size = part.size }
			end
			local fr = RigBalance.check(up)
			expect.equal(fr.margin, nil)
			expect.truthy(fr.skip and string.find(fr.skip, "airborne", 1, true), fr.skip)
		end
	)

	test("Balance: every exemption has a reason and none overlaps a checked grounded window", function()
		local checked = RigBalance.checked()
		for _, e in RigBalance.exemptions() do
			expect.truthy(
				type(e.reason) == "string" and #e.reason >= 10,
				`exemption on {e.timeline} has no reason`
			)
			expect.truthy(TLS[e.timeline] ~= nil, `exemption on unknown timeline {e.timeline}`)
			for _, w in checked do
				for _, mirror in { false, true } do
					expect.truthy(
						not RigBalance.covers(e, w, TLS[w.timeline], mirror),
						`exemption {e.timeline} [{e.from}, {e.to}) covers its checked window`
					)
				end
			end
		end
	end)

	test("Balance: an exemption that covers a grounded static pose fails the overlap rule", function()
		-- the same rule as above, on a bad list: Ready exempt from 0 to 0 while Ready is checked from 0 to 0
		local bad: RigBalance.Exemption =
			{ timeline = "Ready", from = 0, to = 0, reason = "bad: blanket skip of Ready" }
		local w = windowOf("Ready")
		expect.truthy(
			RigBalance.covers(bad, w, TLS.Ready, false),
			"a point exemption on a checked static pose covers it"
		)
		-- a window that ends where the check starts doesn't (the landing impact)
		local landing = windowOf("Landing")
		for _, e in RigBalance.exemptions() do
			if e.timeline == "Landing" then
				expect.equal(RigBalance.covers(e, landing, TLS.Landing, false), false)
			end
		end
		-- and it really would hide the frame
		local rows = runWindow(w, { bad })
		for _, r in rows do
			expect.truthy(r.exempt ~= nil, "Ready's frame should be exempt under the bad list")
		end
	end)

	test(
		"Balance: the grounded poses balance on every 60 fps frame, both sides (known failures listed)",
		function()
			local problems = {}
			local seen = 0
			for _, w in RigBalance.checked() do
				local rows = runWindow(w, RigBalance.exemptions())
				local checkedRows = 0
				for _, r in rows do
					if r.margin and not r.exempt then
						checkedRows += 1
					end
				end
				seen += checkedRows
				if checkedRows == 0 then
					table.insert(problems, `{w.timeline}: no frame checked (all skipped / exempt)`)
				end
				local fails = RigBalance.failures(rows)
				local known = KNOWN[w.timeline]
				if known then
					local worst = RigBalance.worst(rows)
					if #fails == 0 then
						table.insert(
							problems,
							`{w.timeline} now passes (worst {worst}): remove it from KNOWN`
						)
					elseif worst < known.worst - RigBalance.TOLERANCE then
						table.insert(
							problems,
							`{w.timeline} got worse: {worst} < known {known.worst} ({known.why})`
						)
					end
				elseif #fails > 0 then
					table.insert(problems, `{fmt(fails[1])} ({#fails} frames fail)`)
				end
			end
			expect.truthy(seen > 300, `only {seen} frames checked`)
			expect.equal(#problems, 0, table.concat(problems, "; "))
		end
	)

	test(
		"Balance: ready / bump stance / serve hold / recharge / landing settle have a real margin",
		function()
			for _, name in
				{
					"Ready",
					"BlockReady",
					"SetReady",
					"ServeHold",
					"Stance",
					"Recharge",
					"Landing",
					"BlockLanding",
				}
			do
				local worst = RigBalance.worst(runWindow(windowOf(name), RigBalance.exemptions()))
				expect.truthy(worst > 0.1, `{name} worst margin {worst}`)
			end
		end
	)

	test(
		"Balance: the landing settle starts at the reverse chain's end; the impact before it is exempt",
		function()
			local land = RigBalance.chainEnd("Landing")
			expect.near(land, 0.19, 1e-9) -- Root / Hips / Waist Ends (T-212 part C: 0.13 -> 0.19, the low point at ~0.2 s)
			local w = windowOf("Landing")
			expect.equal(w.from, land)
			expect.near(w.to, Config.Anim.OneShots.Landing.Keys[#Config.Anim.OneShots.Landing.Keys].t, 1e-9)
		end
	)

	test("Balance: the dive's planted stand-up is found and checked, both sides", function()
		for _, mirror in { false, true } do
			local from = RigBalance.plantedFrom(TLS.Dive, mirror)
			expect.truthy(from ~= nil, "the dive must end with both feet planted")
			local total = Config.Dive.Duration + Config.Dive.Recovery
			local recover = PoseMath.diveRecoverAt(total, Config.Anim.DivePhases)
			expect.truthy((from :: number) > recover and (from :: number) < total, `planted from {from}`)
		end
	end)

	-- T-181 (MOTION_WEIGHT_BALANCE §3.1 / §3.7): the landing keys keep the soles on the floor, and the ready / dip holds put
	-- the weight toward the balls of the feet. Measured on the T062 rig as BodyAnimator writes the pose (footPlant).
	local function planted(def: PoseMath.Pose): any
		return RigFK.fk(PoseMath.footPlant(PoseMath.expand(def)), nil, RigBalance.RIG)
	end
	local function lowSoles(rig: any): (number, number)
		local l, r = rig.LeftFoot, rig.RightFoot
		return l.cf.Position.Y - l.size.Y / 2, r.cf.Position.Y - r.size.Y / 2
	end
	local function with(def: any, joints: any): any
		local out = table.clone(def)
		for k, v in joints do
			out[k] = v
		end
		return out
	end
	local P = Config.Anim.Poses
	-- as BodyAnimator builds the approach charge: the Dip scaled to `depth` (PoseMath.dipPose), then Approach added raw
	local function approachDip(dip: any, approach: any, depth: number): any
		return RigFK.fk(
			PoseMath.footPlant(
				PoseMath.addRaw(PoseMath.dipPose(PoseMath.expand(dip), depth), PoseMath.expand(approach))
			),
			nil,
			RigBalance.RIG
		)
	end
	-- the bar each pose must meet (old values in the mutation rows below fail it)
	local function landingSolesOk(def: any): (boolean, string)
		local l, r = lowSoles(planted(def))
		return l >= -0.05 and r >= -0.05 and l <= 0.05 and r <= 0.05, `soles {l} / {r}`
	end
	local DEPTHS = { Config.Anim.DipMinScale, (Config.Anim.DipMinScale + 1) / 2, 1 }
	local COM_BARS = {
		{ name = "Stance", min = 52 }, -- 45.7 % before T-181
		{ name = "BlockReady", min = 58 }, -- 50.4 %
		{ name = "Dip", min = 38 }, -- 20.0 % (heel-heavy)
	}

	test("T-181: Landing / BlockLanding keys put both soles within 0.05 of the floor (were -0.22)", function()
		for _, name in { "Landing", "BlockLanding" } do
			local ok, msg = landingSolesOk(P[name])
			expect.truthy(ok, `{name} {msg}`)
		end
	end)

	test("T-181: weight on the balls of the feet (COM % heel-to-toe), the dip's soles stay up", function()
		for _, bar in COM_BARS do
			local pct = RigBalance.comPercent(planted(P[bar.name]))
			expect.truthy(pct >= bar.min, `{bar.name} COM {pct} % < {bar.min} %`)
		end
		local dipL, dipR = lowSoles(planted(P.Dip))
		expect.truthy(math.min(dipL, dipR) >= -0.1, `Dip soles {dipL} / {dipR}`)
		for _, depth in DEPTHS do
			local app = RigBalance.comPercent(approachDip(P.Dip, P.Approach, depth))
			expect.truthy(
				app <= 35 and app >= 20,
				`approach dip depth {depth}: COM {app} % outside 20..35 (a braking plant)`
			)
		end
		-- the margins of these holds stay real (the landing settle is in the margin row above)
		for _, name in { "Stance", "BlockReady", "Dip" } do
			local fr = RigBalance.check(planted(P[name]))
			expect.truthy((fr.margin or -1) > 0.2, `{name} margin {fr.margin}`)
		end
	end)

	test("T-181 mutation: the pre-T-181 values fail the landing and balls-of-feet rows", function()
		for _, name in { "Landing", "BlockLanding" } do
			local old = with(P[name], { Hips = { pitch = 55, roll = 13 }, Knees = { pitch = -55 } })
			expect.equal((landingSolesOk(old)), false, `{name} at 55 / -55 should sink`)
		end
		local olds = {
			Stance = with(P.Stance, { Root = with(P.Stance.Root, { pitch = -10 }) }),
			BlockReady = with(P.BlockReady, { Root = with(P.BlockReady.Root, { pitch = -5 }) }),
			Dip = with(P.Dip, { Root = with(P.Dip.Root, { pitch = -10 }), Waist = { pitch = -15 } }),
		}
		for _, bar in COM_BARS do
			local pct = RigBalance.comPercent(planted(olds[bar.name]))
			expect.truthy(pct < bar.min, `old {bar.name} COM {pct} % should be under {bar.min} %`)
		end
		-- the dip's pitch without the offset lift sinks the soles
		local sunk = with(P.Dip, { Root = with(P.Dip.Root, { offset = Vector3.new(0, -0.93, 0) }) })
		local l = lowSoles(planted(sunk))
		expect.truthy(l < -0.1, `Dip at offset -0.93: sole {l}`)
		-- the old Approach (hips 15 / -5, no pitch) on the new Dip leans the plant forward past 35 % at full depth
		local oldApp =
			with(P.Approach, { Root = { yaw = -20 }, LeftHip = { pitch = 15 }, RightHip = { pitch = -5 } })
		local app = RigBalance.comPercent(approachDip(P.Dip, oldApp, 1))
		expect.truthy(app > 35, `old approach COM {app} %`)
	end)

	-- T-181 part 2 (§3.2): the landing key sized by the impact (PoseMath.landScale / landingKey, as BodyAnimator plays it).
	local LS = Config.Anim.LandScale
	local LEG = RigFK.leg(RigBalance.RIG)
	local function landingAt(name: string, s: number): any
		return PoseMath.landingKey(PoseMath.expand(P[name]), s, LEG.thigh, LEG.shin)
	end
	-- impact speeds of the strip's three landings: a low hop (a ~1.5 stud fall), a full standing block jump (13 studs,
	-- g 196.2: ~71), a full running spike (14.8 studs: ~76)
	local STRIP = {
		{ label = "hop", vy = -22, spike = false, dip = 0.2 },
		{ label = "block", vy = -73, spike = false, dip = 0.5 },
		{ label = "spike", vy = -76, spike = true, dip = 0.65 },
	}

	test("T-181 part 2: landScale = clamp(|vy| / RefVy x SpikeMul after a spike, Min, Max)", function()
		local cases = {
			{ vy = 0, spike = false, want = LS.Min },
			{ vy = -LS.RefVy * LS.Min, spike = false, want = LS.Min },
			{ vy = -LS.RefVy * 0.7, spike = false, want = 0.7 },
			{ vy = -LS.RefVy, spike = false, want = 1 },
			{ vy = LS.RefVy, spike = false, want = 1 }, -- sign ignored
			{ vy = -LS.RefVy, spike = true, want = LS.SpikeMul },
			{ vy = -LS.RefVy * 0.2, spike = true, want = LS.Min }, -- a tiny spike hop still clamps at Min
			{ vy = -500, spike = false, want = LS.Max },
			{ vy = -500, spike = true, want = LS.Max }, -- the spike factor never passes Max
		}
		for _, c in cases do
			expect.near(PoseMath.landScale(c.vy, c.spike, LS), c.want, 1e-9, `vy {c.vy} spike {c.spike}`)
		end
		-- Min above Max can't invert the clamp
		expect.near(
			PoseMath.landScale(-500, false, { RefVy = 73, Min = 1, Max = 0.5, SpikeMul = 1 }),
			1,
			1e-9
		)
	end)

	test(
		"T-181 part 2: the scaled landing keeps both soles on the floor and the feet apart (Min .. Max)",
		function()
			for _, name in { "Landing", "BlockLanding" } do
				for _, s in { LS.Min, 0.7, 1, LS.SpikeMul, LS.Max } do
					local key = landingAt(name, s)
					local ok, msg = landingSolesOk(key)
					expect.truthy(ok, `{name} at scale {s}: {msg}`)
					local fr = RigBalance.check(planted(key))
					expect.truthy((fr.margin or -1) > 0.2, `{name} at scale {s}: margin {fr.margin}`)
					local gap = PoseMath.footSpacing(key, LEG.hipHalf, LEG.thigh, LEG.shin)
					expect.truthy(gap >= 1.6, `{name} at scale {s}: feet {gap} apart`)
					expect.near(key.Root.offset.Y, P[name].Root.offset.Y * s, 1e-6, `{name} Root dip at {s}`)
					expect.near(key.Waist.pitch, P[name].Waist.pitch * s, 1e-6, `{name} Waist at {s}`)
					-- every leg angle stays inside §8 (legIK clamps; a row so a deeper Max can't hide a limit stop)
					for _, j in { "LeftHip", "RightHip", "LeftKnee", "RightKnee" } do
						local lim = PoseMath.Limits[j].pitch :: PoseMath.Range
						expect.truthy(
							key[j].pitch > lim.min + 1 and key[j].pitch < lim.max - 1,
							`{name} at {s}: {j} {key[j].pitch} at its limit`
						)
					end
				end
			end
		end
	)

	test("T-181 part 2: the strip's root dips are ~0.2 / 0.5 / 0.65 (hop / block / spike)", function()
		for _, c in STRIP do
			local s = PoseMath.landScale(c.vy, c.spike, LS)
			local dip = -landingAt("Landing", s).Root.offset.Y
			expect.truthy(math.abs(dip - c.dip) <= 0.03, `{c.label}: scale {s}, dip {dip} (want ~{c.dip})`)
		end
	end)

	test(
		"T-181 part 2: the landing's recovery eases QuadInOut (key Easing), the drop is Linear (BlockLanding R-226, Landing R-232)",
		function()
			-- R-226: BlockLanding's drop is Linear (QuadOut's first segment stepped the legs over 720 deg/s from the Block hold;
			-- tests/AttackPass row 6); R-232: Landing's too (the knees 763 deg/s out of a spike's touchdown; tests/SpikeFit)
			local drop = { Landing = "Linear" :: string?, BlockLanding = "Linear" :: string? }
			for _, name in { "Landing", "BlockLanding" } do
				local keys = Config.Anim.OneShots[name].Keys
				expect.equal(keys[#keys].Easing, "QuadInOut", `{name} recovery key`)
				expect.equal(keys[2].Easing, drop[name], `{name} drop key`)
			end
			-- the sampler honours a key's easing over its own
			local a, b = { Root = { pitch = 0 } }, { Root = { pitch = 10 } }
			local keys =
				{ { t = 0, pose = a }, { t = 1, pose = b }, { t = 2, pose = a, easing = "QuadInOut" } }
			expect.near(
				PoseMath.sampleKeys(keys, 0.5, nil, "QuadOut").Root.pitch :: number,
				7.5,
				1e-9,
				"QuadOut drop"
			)
			-- QuadInOut at u 0.25 = 0.125 of the way back (QuadOut would be 0.4375)
			expect.near(
				PoseMath.sampleKeys(keys, 1.25, nil, "QuadOut").Root.pitch :: number,
				8.75,
				1e-9,
				"QuadInOut rise"
			)
		end
	)

	test(
		"T-181 part 2 mutation: a plain PoseMath.scale (no leg re-solve) floats or sinks the soles",
		function()
			for _, s in { LS.Min, LS.Max } do
				local plain = PoseMath.scale(PoseMath.expand(P.Landing), s)
				local ok, msg = landingSolesOk(plain)
				expect.equal(ok, false, `plain scale {s} should miss the floor ({msg})`)
			end
			-- and without the spike factor the spike lands no deeper than a block
			local noMul = table.clone(LS)
			noMul.SpikeMul = 1
			local spike = PoseMath.landScale(STRIP[3].vy, true, noMul)
			expect.truthy(math.abs(0.5 * spike - STRIP[3].dip) > 0.03, `no SpikeMul: dip {0.5 * spike}`)
		end
	)

	-- Mutations: each one shows the check (or the exemption list) is what decides.
	test("Balance mutation: Ready with the body 1 stud forward over the toes fails", function()
		local rows =
			RigBalance.run(windowOf("Ready"), RigBalance.exemptions(), nil, Vector3.new(0, 0, -1), TLS)
		expect.truthy(#RigBalance.failures(rows) == #rows, "every Ready frame should fail")
		expect.truthy((rows[1].margin :: number) < -0.3, `margin {rows[1].margin}`)
	end)

	test("Balance mutation: a mass table with the head at 0.5 fails", function()
		local bad = table.clone(RigBalance.MASSES) :: RigBalance.Masses
		bad.Head = 0.5
		-- the sum row (the first row's check) fails ...
		expect.truthy(math.abs(RigBalance.totalMass(bad) - 1) > 1e-4, "the sum row must catch the table")
		-- ... and the CoM really follows the heavy head (Ready leans the head forward over the toes)
		local rig = RigFK.fk(PoseMath.footPlant(RigBalance.POSES.Ready), nil, RigBalance.RIG)
		local good, heavy = RigBalance.com(rig), RigBalance.com(rig, bad)
		local head = rig.Head.cf.Position
		expect.truthy(
			(head - heavy).Magnitude < (head - good).Magnitude - 0.2,
			"the CoM should move toward the head"
		)
	end)

	test("Balance mutation: dropping the exemption list makes the dive launch fail", function()
		local tl = TLS.Dive
		local rows = RigBalance.run({ timeline = "Dive", from = 0, to = tl.duration }, nil, nil, nil, TLS)
		local launch = 0
		local recover = PoseMath.diveRecoverAt(tl.duration, Config.Anim.DivePhases)
		for _, r in RigBalance.failures(rows) do
			if r.t < recover then
				launch += 1
			end
		end
		expect.truthy(launch > 0, "the dive launch should fail without its exemption")
		-- with the list, none of those frames fail
		local withList = RigBalance.run(
			{ timeline = "Dive", from = 0, to = tl.duration },
			RigBalance.exemptions(),
			nil,
			nil,
			TLS
		)
		for _, r in RigBalance.failures(withList) do
			expect.truthy(r.t >= recover, `{fmt(r)} fails with the exemption list`)
		end
	end)

	-- T-181 part 3 (§3.3): grounded one-shots with PinFeet (Receive, Set, BackSet, Serve) keep each ankle where the
	-- shot started (PoseMath.feetPin / pinFeet, as BodyAnimator and RigBalance.shotPose play them), so the keys' Root
	-- offsets move the body over still feet. The research's row: drift <= 0.03 stud while the trunk moves.
	local FP = Config.Anim.FootPin
	local LEG = RigFK.leg()
	local function stance(c: number): PoseMath.Pose
		return PoseMath.footPlant(PoseMath.add(RigBalance.POSES.Stance, RigBalance.POSES.StanceCharge, c))
	end
	local function planted(name: string): PoseMath.Pose
		return PoseMath.footPlant(RigBalance.POSES[name])
	end
	-- shot, from, hold (as RigBalance.timelines; Serve from the toss's top as ServeAnim.spec plays it)
	local PINNED: { { name: string, from: PoseMath.Pose, hold: PoseMath.Pose } } = {
		{ name = "Receive", from = stance(1), hold = stance(0) },
		{ name = "Set", from = planted("SetReady"), hold = planted("Ready") },
		{ name = "BackSet", from = planted("SetReady"), hold = planted("Ready") },
		{ name = "Serve", from = planted("ServeHold"), hold = planted("ServeHold") },
	}
	-- the shot at t without the pin (the pre-part-3 sampler), and with `reach` (nil = Config's) / weight override
	local function sampleRaw(name: string, from: PoseMath.Pose, hold: PoseMath.Pose, t: number): PoseMath.Pose
		local def = Config.Anim.OneShots[name]
		local keys: { PoseMath.Key } = {}
		for i, k in def.Keys do
			local pose = if k.pose == "@from"
				then from
				elseif k.pose == "@hold" then hold
				else RigBalance.POSES[k.pose]
			keys[i] = { t = k.t, pose = pose, easing = k.Easing }
		end
		return PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, def.Slerp)
	end
	local function ankles(pose: PoseMath.Pose): PoseMath.FeetPin
		return PoseMath.anklePoints(pose, LEG.hipHalf, LEG.thigh, LEG.shin)
	end
	local function drift(a: PoseMath.FeetPin, b: PoseMath.FeetPin): number
		return math.max((a.Left - b.Left).Magnitude, (a.Right - b.Right).Magnitude)
	end
	-- worst ankle drift (pin fully on) and the Root's widest move, over the shot's 60 fps frames
	local function pinRun(
		c: { name: string, from: PoseMath.Pose, hold: PoseMath.Pose },
		pinned: boolean
	): (number, number)
		local def = Config.Anim.OneShots[c.name]
		local feet = PoseMath.feetPin(c.from, FP.Reach, LEG.hipHalf, LEG.thigh, LEG.shin)
		local worst, rootMove = 0, 0
		local r0 = (c.from.Root and c.from.Root.offset) or Vector3.zero
		for f = 0, math.floor(RigBalance.shotDuration(c.name) * 60) do
			local t = f / 60
			local w = PoseMath.pinWeight(def.Keys, t, def.Easing)
			if w >= 1 then
				local pose = sampleRaw(c.name, c.from, c.hold, t)
				if pinned then
					pose = PoseMath.pinFeet(pose, feet, w)
				end
				worst = math.max(worst, drift(ankles(pose), feet.pin))
				local r = (pose.Root and pose.Root.offset) or Vector3.zero
				rootMove = math.max(rootMove, math.abs(r.Z - r0.Z))
			end
		end
		return worst, rootMove
	end

	test(
		"T-181 part 3: Receive / Set / BackSet / Serve have PinFeet; Anim.FootPin.Reach in 0.9 .. 1",
		function()
			for _, name in { "Receive", "Set", "BackSet", "Serve" } do
				expect.equal(Config.Anim.OneShots[name].PinFeet, true, name)
			end
			for _, name in { "Spike", "Landing", "Takeoff", "ServeToss" } do
				expect.truthy(Config.Anim.OneShots[name].PinFeet ~= true, `{name} is not pinned`)
			end
			expect.truthy(FP.Reach >= 0.9 and FP.Reach <= 1, `Reach {FP.Reach}`)
		end
	)

	test(
		"T-181 part 3: pinned ankles drift <= 0.03 while the Root moves; unpinned they slide (mutation)",
		function()
			for _, c in PINNED do
				local pinned, rootMove = pinRun(c, true)
				local free = pinRun(c, false)
				expect.truthy(pinned <= 0.03, `{c.name}: pinned drift {pinned}`)
				expect.truthy(
					rootMove >= 0.1,
					`{c.name}: the Root moves {rootMove} (>= 0.1, so the row means something)`
				)
				expect.truthy(free > 0.1, `{c.name}: without the pin the feet slide {free}`)
			end
		end
	)

	test(
		"T-181 part 3: the pin starts on the from pose and hands back to the hold (no pop at either end)",
		function()
			for _, c in PINNED do
				local def = Config.Anim.OneShots[c.name]
				local dur = RigBalance.shotDuration(c.name)
				local feet = PoseMath.feetPin(c.from, FP.Reach, LEG.hipHalf, LEG.thigh, LEG.shin)
				local first = PoseMath.pinFeet(sampleRaw(c.name, c.from, c.hold, 0), feet, 1)
				for _, j in { "LeftHip", "RightHip", "LeftKnee", "RightKnee" } do
					expect.near(first[j].pitch or 0, c.from[j].pitch or 0, 0.05, `{c.name} {j} pitch at t 0`)
					expect.near(first[j].roll or 0, c.from[j].roll or 0, 0.05, `{c.name} {j} roll at t 0`)
				end
				local r0 = (first.Root.offset or Vector3.zero)
					- ((c.from.Root and c.from.Root.offset) or Vector3.zero)
				expect.truthy(r0.Magnitude < 1e-4, `{c.name}: Root moved {r0.Magnitude} at t 0`)
				expect.equal(
					PoseMath.pinWeight(def.Keys, dur, def.Easing),
					0,
					`{c.name}: weight 0 at the end`
				)
				-- the last frame before the end is within one frame's ease of the hold
				local last = RigBalance.shotPose(c.name, c.from, c.hold, dur - 1 / 60)
				expect.truthy(
					drift(ankles(last), ankles(c.hold)) < 0.03,
					`{c.name}: last frame's ankles {drift(ankles(last), ankles(c.hold))} from the hold's`
				)
			end
		end
	)

	-- T-181 part 4 (A-189 item 2, Q-139 item 2): the whole shot, the pin's ease-out included, from every planted hold
	-- the shot plays from. Each 30 / 60 / 144 fps frame the ankles sit on the straight path from the pin to the "@hold"
	-- key's own ankles (lerp(pin, hold, 1 - w)) within 0.03, so beyond that path (the hold's own change of stance) a
	-- frame moves a foot <= 0.03 and never further from the pin than the hold's feet + 0.03. `release` false = the
	-- mutant (the pre-part-4 ease-out toward the mid-blend pose's own ankles, which ride the shot's Root shift).
	local WHOLE: { { name: string, from: PoseMath.Pose, hold: PoseMath.Pose, label: string } } = {
		{ name = "Receive", from = stance(1), hold = stance(0), label = "Stance (charged)" },
		{ name = "Receive", from = stance(0), hold = stance(0), label = "Stance" },
		{ name = "Receive", from = planted("Ready"), hold = planted("Ready"), label = "Ready" },
		{ name = "Receive", from = planted("SetReady"), hold = planted("Ready"), label = "SetReady" },
		{ name = "Set", from = planted("SetReady"), hold = planted("Ready"), label = "SetReady" },
		{ name = "Set", from = planted("Ready"), hold = planted("Ready"), label = "Ready" },
		{ name = "BackSet", from = planted("SetReady"), hold = planted("Ready"), label = "SetReady" },
		{ name = "BackSet", from = planted("Ready"), hold = planted("Ready"), label = "Ready" },
		{ name = "Serve", from = planted("ServeHold"), hold = planted("ServeHold"), label = "ServeHold" },
	}
	local LEG_JOINTS = { "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" }
	local function legsOf(pose: PoseMath.Pose): PoseMath.Pose
		local out = {} :: PoseMath.Pose
		for _, j in LEG_JOINTS do
			out[j] = pose[j]
		end
		return out
	end
	-- worst (off the pin -> hold path, a frame's move beyond the path's own step, distance from the pin beyond the hold's)
	local function wholeRun(
		c: { name: string, from: PoseMath.Pose, hold: PoseMath.Pose },
		fps: number,
		release: boolean
	): (number, number, number, number)
		local def = Config.Anim.OneShots[c.name]
		local dur = RigBalance.shotDuration(c.name)
		local feet = PoseMath.feetPin(c.from, FP.Reach, LEG.hipHalf, LEG.thigh, LEG.shin)
		local holdA = ankles(c.hold)
		local rate = 0
		local prevPose: PoseMath.Pose? = nil
		local holdFar = drift(holdA, feet.pin)
		local off, step, far = 0, 0, 0
		local prev: PoseMath.FeetPin? = nil
		local prevPath: PoseMath.FeetPin? = nil
		for f = 0, math.ceil(dur * fps) do
			local t = math.min(f / fps, dur)
			local w = PoseMath.pinWeight(def.Keys, t, def.Easing)
			local pose = sampleRaw(c.name, c.from, c.hold, t)
			pose = PoseMath.pinFeet(pose, feet, w, if release then c.hold else nil)
			local a = ankles(pose)
			local path = {
				Left = holdA.Left:Lerp(feet.pin.Left, w),
				Right = holdA.Right:Lerp(feet.pin.Right, w),
			}
			off = math.max(off, drift(a, path))
			far = math.max(far, drift(a, feet.pin) - holdFar)
			if prev and prevPath then
				step = math.max(step, drift(a, prev) - drift(path, prevPath))
			end
			if prevPose then
				rate = math.max(rate, (PoseGuard.maxStep(legsOf(prevPose), legsOf(pose))) * fps)
			end
			prev, prevPath, prevPose = a, path, pose
		end
		-- the hand-back to the hold's own pose on the shot's last frame (w 0: the hold itself)
		if prevPose then
			rate = math.max(rate, (PoseGuard.maxStep(legsOf(prevPose), legsOf(c.hold))) * fps)
		end
		return off, step, far, rate
	end

	test(
		"T-181 part 4: the whole pinned shot (ease-out included) keeps the feet on the pin -> hold path at 30 / 60 / 144",
		function()
			for _, c in WHOLE do
				for _, fps in { 30, 60, 144 } do
					local off, step, far, rate = wholeRun(c, fps, true)
					local _, _, _, mRate = wholeRun(c, fps, false)
					local tag = `{c.name} from {c.label} at {fps} fps`
					-- no leg joint faster than 720 deg/s, or than the pre-part-4 shot's legs already were
					expect.truthy(
						rate <= math.max(720, mRate + 1e-6),
						`{tag}: a leg joint turns {rate} deg/s (pre-part-4 {mRate})`
					)
					expect.truthy(off <= 0.03, `{tag}: ankles {off} off the pin -> hold path`)
					expect.truthy(step <= 0.03, `{tag}: a frame moves a foot {step} beyond the path`)
					expect.truthy(far <= 0.03, `{tag}: {far} further from the pin than the hold's feet`)
					if fps == 60 then
						local mOff, mStep, mFar = wholeRun(c, fps, false)
						print(
							string.format(
								"  [T-181 part 4] %-7s from %-16s off %.3f step %.3f far %.3f legs %.0f deg/s (pre-part-4 off %.3f step %.3f far %.3f legs %.0f deg/s)",
								c.name,
								c.label,
								off,
								step,
								far,
								rate,
								mOff,
								mStep,
								mFar,
								mRate
							)
						)
					end
				end
			end
			-- the mutant (ease-out toward the sampled pose's own ankles) fails: Q-139's live slide from Ready / SetReady
			local worst = 0
			for _, c in WHOLE do
				local off = wholeRun(c, 60, false)
				worst = math.max(worst, off)
			end
			expect.truthy(
				worst > 0.1,
				`the pre-part-4 ease-out slides the feet {worst} off the path (mutant)`
			)
		end
	)

	test(
		"T-181 part 4: pinFeet's release pose is ignored at w 1 and w 0 (the pin and the shot's own pose)",
		function()
			local c = WHOLE[3]
			local feet = PoseMath.feetPin(c.from, FP.Reach, LEG.hipHalf, LEG.thigh, LEG.shin)
			local raw = sampleRaw(c.name, c.from, c.hold, 0.2)
			local a = PoseMath.pinFeet(raw, feet, 1, planted("SetReady"))
			local b = PoseMath.pinFeet(raw, feet, 1)
			for _, j in { "Root", "LeftHip", "RightHip", "LeftKnee", "RightKnee" } do
				expect.equal(a[j].pitch, b[j].pitch, `{j} at w 1`)
			end
			expect.equal(
				PoseMath.pinFeet(raw, feet, 0, planted("SetReady")),
				raw,
				"w 0 returns the pose itself"
			)
			-- the wiring: BodyAnimator and RigBalance pass the "@hold" key's pose as the release
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			local want =
				'local release = if keys[#keys].pose == "@hold" then poseKeys[#poseKeys].pose else nil'
			expect.truthy(
				string.find(src, want, 1, true) ~= nil,
				"BodyAnimator: the release is the @hold key's pose"
			)
			local call = "PoseMath.pinFeet(p, pinned, PoseMath.pinWeight(keys, t, def.Easing), release)"
			expect.truthy(string.find(src, call, 1, true) ~= nil, "BodyAnimator: pinFeet gets it")
			local rb = fs.readFile("tests/RigBalance.luau")
			local mirror = "PoseMath.pinFeet(q, feet, pw, release)"
			expect.truthy(string.find(rb, mirror, 1, true) ~= nil, "RigBalance mirrors it")
		end
	)

	test(
		"T-181 part 3: planted feet cap the rise (legs at Reach, the Root drops; knees keep a bend)",
		function()
			local c = PINNED[1] -- Receive: ReceiveContact rises the Root 0.32 out of the full charge
			local feet = PoseMath.feetPin(c.from, FP.Reach, LEG.hipHalf, LEG.thigh, LEG.shin)
			local raw = sampleRaw(c.name, c.from, c.hold, 0.2)
			local pose = PoseMath.pinFeet(raw, feet, 1)
			local dropY = raw.Root.offset.Y - pose.Root.offset.Y
			expect.truthy(dropY > 0.1 and dropY < 0.25, `Receive contact Root drop {dropY}`)
			expect.near(pose.Root.offset.Z, raw.Root.offset.Z, 1e-9, "the Root's Z shift is kept")
			for _, k in { "LeftKnee", "RightKnee" } do
				expect.truthy((pose[k].pitch or 0) <= -10, `{k} {pose[k].pitch} keeps a bend`)
			end
			-- Reach 1 lets the legs straighten: a smaller drop
			local straight =
				PoseMath.pinFeet(raw, PoseMath.feetPin(c.from, 1, LEG.hipHalf, LEG.thigh, LEG.shin), 1)
			expect.truthy(raw.Root.offset.Y - straight.Root.offset.Y < dropY, "Reach 1 drops less")
			-- a start leg already longer than Reach (ServeHold's knees -6 / -12) keeps its length: no drop at frame 0
			local s = PINNED[4]
			local sFeet = PoseMath.feetPin(s.from, FP.Reach, LEG.hipHalf, LEG.thigh, LEG.shin)
			expect.truthy(
				sFeet.Right > (LEG.thigh + LEG.shin) * FP.Reach,
				"ServeHold's right leg is past Reach"
			)
			local s0 = PoseMath.pinFeet(s.from, sFeet, 1)
			expect.near(s0.Root.offset.Y, s.from.Root.offset.Y, 1e-4, "ServeHold: no Root drop at frame 0")
		end
	)

	test("T-181 part 3: pinWeight is 1 until the last key, eases to 0 over the @hold segment", function()
		local keys = Config.Anim.OneShots.Receive.Keys -- T-198: 0 @from, 0.05, 0.10, 0.28, 0.5 @hold
		expect.equal(PoseMath.pinWeight(keys, 0, "QuadOut"), 1)
		expect.equal(PoseMath.pinWeight(keys, 0.28, "QuadOut"), 1)
		expect.near(PoseMath.pinWeight(keys, 0.39, "QuadOut"), 1 - PoseMath.ease("QuadOut", 0.5), 1e-9)
		expect.equal(PoseMath.pinWeight(keys, 0.5, "QuadOut"), 0)
		expect.equal(PoseMath.pinWeight(keys, 0.7, "QuadOut"), 0)
		local prev = 1
		for f = 0, 30 do
			local w = PoseMath.pinWeight(keys, f / 60, "QuadOut")
			expect.truthy(w <= prev + 1e-12, `monotonic at frame {f}`)
			prev = w
		end
		-- a key Easing on the last key wins; a shot that doesn't end on @hold keeps the pin; one key = 1
		local eased = {
			{ t = 0, pose = "@from" },
			{ t = 0.1, pose = "X" },
			{ t = 0.3, pose = "@hold", Easing = "Linear" },
		}
		expect.near(PoseMath.pinWeight(eased, 0.2, "QuadOut"), 0.5, 1e-9)
		expect.equal(PoseMath.pinWeight({ { t = 0, pose = "@from" }, { t = 0.2, pose = "X" } }, 0.1, nil), 1)
		expect.equal(PoseMath.pinWeight({ { t = 0, pose = "@hold" } }, 0, nil), 1)
		-- w 0 is the pose itself
		local raw = sampleRaw("Receive", stance(1), stance(0), 0.2)
		local feet = PoseMath.feetPin(stance(1), FP.Reach, LEG.hipHalf, LEG.thigh, LEG.shin)
		expect.equal(PoseMath.pinFeet(raw, feet, 0), raw)
	end)

	test(
		"T-181 part 3: anklePoints follows the rig (RigFK ankle joints - the Root pivot), plain and turned",
		function()
			local rootPivot = RigFK.rootCFrame() * RigFK.rootC0()
			for _, pose in
				{
					stance(1),
					planted("SetReady"),
					sampleRaw("BackSet", planted("SetReady"), planted("Ready"), 0.2),
				}
			do
				local _, joints = RigFK.fk(pose)
				local a = ankles(pose)
				expect.vecNear(rootPivot:PointToObjectSpace(joints.LeftAnkle), a.Left, 2e-3, "left ankle")
				expect.vecNear(rootPivot:PointToObjectSpace(joints.RightAnkle), a.Right, 2e-3, "right ankle")
			end
		end
	)

	test(
		"T-181 part 3: the pinned legs move smoothly (the worst per-frame step shrinks with the frame time)",
		function()
			for _, c in PINNED do
				local function worstStep(fps: number): number
					local prev: PoseMath.Pose? = nil
					local worst = 0
					for f = 0, math.floor(RigBalance.shotDuration(c.name) * fps) do
						local p = RigBalance.shotPose(c.name, c.from, c.hold, f / fps)
						if prev then
							for _, j in { "LeftHip", "RightHip", "LeftKnee", "RightKnee" } do
								local a, b = p[j], (prev :: PoseMath.Pose)[j]
								worst = math.max(
									worst,
									math.abs((a.pitch or 0) - (b.pitch or 0)),
									math.abs((a.roll or 0) - (b.roll or 0))
								)
							end
						end
						prev = p
					end
					return worst
				end
				local s60, s144 = worstStep(60), worstStep(144)
				-- a smooth curve: 60 / 144 = 0.42 of the step (+ the QuadOut first frame); a solver jitter would not shrink
				expect.truthy(s144 <= 0.6 * s60, `{c.name}: 144 fps step {s144} vs 60 fps {s60}`)
				expect.truthy(s60 <= 20, `{c.name}: 60 fps leg step {s60} deg`)
			end
		end
	)
end
