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
