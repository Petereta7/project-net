--!strict
-- T-110 part A: centre-of-mass balance. The weighted R15 CoM (de Leva 1996 masses, tests/RigBalance) must project inside
-- the foot support polygon on every 60 fps frame of the grounded poses (ready, bump stance, receive, ground sets, serve
-- hold, recharge, landing settle, the dive's planted stand-up), both mirror sides. Intentional momentum frames are exempt
-- only by RigBalance.exemptions(): pose + window + reason.

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local RigBalance = require("./RigBalance")
local RigFK = require("./RigFK")
local expect = require("./expect")

-- Today's failures (T-110 part A STATUS; fixes proposed in Q-049, not silently retuned): timeline -> worst margin at
-- this tree. A listed timeline may not get worse (by more than TOLERANCE), and must still fail (a fix removes its line).
-- Every other checked timeline must pass on every frame.
local KNOWN: { [string]: { worst: number, why: string } } = {
	Receive = {
		worst = -0.904,
		why = "the left sole floats 0.06-0.11 through contact; one foot carries the CoM",
	},
	Set = {
		worst = -0.430,
		why = "FootPlant false: heels up on the sheet ankle pitch, the body stays behind the toes",
	},
	BackSet = { worst = -0.591, why = "as Set (BackSetExtend's ankles -15)" },
	Dive = { worst = -0.051, why = "the stand-up's last toe-off frames before the planted Ready" },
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
			expect.near(land, 0.13, 1e-9) -- Root / Hips / Waist Ends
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
		"T-181 part 2: the landing's recovery eases QuadInOut (key Easing), the drop keeps the shot's QuadOut",
		function()
			for _, name in { "Landing", "BlockLanding" } do
				local keys = Config.Anim.OneShots[name].Keys
				expect.equal(keys[#keys].Easing, "QuadInOut", `{name} recovery key`)
				expect.equal(keys[2].Easing, nil, `{name} drop key`)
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
end
