--!strict
-- T-109 part 1 (GDD 3.7 "Block glide + lean"): holding A / D while blocking rolls the whole block box Block.LeanAngle
-- (25) degrees about the root's facing axis, instantly; the deflection is unchanged. T-255 part C item 3: the lean is
-- now a value in lean units (a player's air lean up to AirLeanAngle 30 = 1.2, AirLean255.spec); the +-1 rows here are the
-- bots' instant side. Pure TouchMath rows + a source row
-- on TouchService's Block path. Real Config (T-127): box 5.8 x 6.8 x 1.2 at root + up 0.2 + facing 0.6 (it spans
-- root -3.2 ... +3.6), ball radius 0.75.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local T0 = 1000
-- Blocker on side A (X < 0), 1 stud from the net, root at y 5, facing +X. Its right (facing x up) is +Z.
local ROOT = CFrame.lookAt(Vector3.new(-1, 5, 0), Vector3.new(0, 5, 0))
local RIGHT = Vector3.zAxis

local function angleFromVertical(box: CFrame): number
	return math.deg(math.acos(math.clamp(box.UpVector.Y, -1, 1)))
end

-- A ball crossing the net along -X (into side A) at height `up` above the root and `lat` studs to the blocker's right.
local function crosses(lat: number, up: number, lean: number?): boolean
	local y, z = ROOT.Position.Y + up, lat
	return TouchMath.blockSweepHit(Vector3.new(3, y, z), Vector3.new(-4, y, z), ROOT, 1, 0, lean)
end

local function components(cf: CFrame): { number }
	return { cf:GetComponents() }
end

return function(test)
	test("upright (lean 0 / nil) is the T-023 box bit for bit", function()
		local b = Config.Block
		local centre = ROOT.Position + Vector3.yAxis * b.BoxUp + Vector3.xAxis * b.BoxForward
		local want = components(CFrame.new(centre, centre + Vector3.xAxis))
		for _, lean in { 0, nil :: number? } do
			local box, size = TouchMath.blockBox(ROOT, 1, lean)
			local got = components(box)
			for i = 1, 12 do
				expect.equal(got[i], want[i], `lean {lean}: component {i}`)
			end
			expect.equal(size, Vector3.new(b.Width, b.Height, b.Depth), "size")
		end
		local plain = components((TouchMath.blockBox(ROOT, 1.15)))
		local zero = components((TouchMath.blockBox(ROOT, 1.15, 0)))
		for i = 1, 12 do
			expect.equal(zero[i], plain[i], `Zone: component {i}`)
		end
		expect.equal(TouchMath.blockTopY(ROOT, 1, 0), TouchMath.blockTopY(ROOT, 1), "top y unchanged")
	end)

	test("+-25 deg: rolled about the facing axis through the root; corners match the rotation", function()
		local b = Config.Block
		local a = math.rad(Config.Block.LeanAngle)
		expect.equal(Config.Block.LeanAngle, 25, "TUNE default 25")
		for _, lean in { -1, 1 } do
			local box, size = TouchMath.blockBox(ROOT, 1, lean)
			expect.near(angleFromVertical(box), 25, 1e-4, `lean {lean}: 25 deg from vertical`)
			expect.vecNear(box.LookVector, Vector3.xAxis, 1e-6, `lean {lean}: facing unchanged (roll axis)`)
			expect.near(
				box.UpVector:Dot(RIGHT),
				lean * math.sin(a),
				1e-6,
				`lean {lean}: up tilts to the held side`
			)
			expect.equal(size, Vector3.new(b.Width, b.Height, b.Depth), "size unchanged")
			-- Each corner = the upright corner (relative to the root) rotated about the facing axis by lean x 25 deg.
			local roll = CFrame.fromAxisAngle(Vector3.xAxis, lean * a)
			local upright = TouchMath.blockBox(ROOT, 1)
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local offset = Vector3.new(sx * size.X / 2, sy * size.Y / 2, sz * size.Z / 2)
						local was = upright:PointToWorldSpace(offset) - ROOT.Position
						local want = ROOT.Position + roll:VectorToWorldSpace(was)
						expect.vecNear(
							box:PointToWorldSpace(offset),
							want,
							1e-5,
							`lean {lean} corner {sx},{sy},{sz}`
						)
					end
				end
			end
			-- Pinned numbers (lean +1, T-127 box): the right top corner (2.9, 3.6 above the root upright) reaches
			-- 2.9 cos 25 + 3.6 sin 25 = 4.15 studs right at 3.6 cos 25 - 2.9 sin 25 = 2.04 above the root.
			local top = box:PointToWorldSpace(Vector3.new(lean * size.X / 2, size.Y / 2, 0)) - ROOT.Position
			expect.near(top:Dot(RIGHT), lean * 4.1497, 1e-3, `lean {lean}: top-side corner reach`)
			expect.near(top.Y, 2.0371, 1e-3, `lean {lean}: top-side corner height`)
		end
		-- Mirror: the two leans are reflections of each other across the facing / up plane.
		local l, r = TouchMath.blockBox(ROOT, 1, -1), TouchMath.blockBox(ROOT, 1, 1)
		expect.vecNear(l.Position, r.Position * Vector3.new(1, 1, -1), 1e-6, "mirror centre")
		-- blockTopY of a leaned box = its highest corner, the far top one (5 + 3.6 cos 25 + 2.9 sin 25 = 5 + 4.49).
		expect.near(
			TouchMath.blockTopY(ROOT, 1, 1),
			5 + (b.BoxUp + b.Height / 2) * math.cos(a) + b.Width / 2 * math.sin(a),
			1e-5,
			"leaned top y"
		)
	end)

	test(
		"reach: the top-side ball only the leaned box touches; the far low edge only the upright box touches",
		function()
			-- Ball radius 0.75 inflates the box to 3.65 x 4.15 half-extents (box-shaped, Net tolerance 0 here), centre
			-- 0.2 above the root. T-127: the reach line is 2 above the root (was 3.4 under the old box at up 3.2): in
			-- the box leaned right it sits at local (3.14, 3.67), inside by 0.51 / 0.68; leaned left at local x 4.83.
			-- The far low edge (3 to the other side, 3.5 below the root): upright inside by 0.65 / 0.45, the leaned
			-- box lifts that corner, 0.49 below its inflated bottom.
			expect.equal(crosses(4.4, 2.0, nil), false, "upright misses 4.4 right")
			expect.truthy(crosses(4.4, 2.0, 1), "lean right reaches 4.4 right at 2 up")
			expect.equal(crosses(4.4, 2.0, -1), false, "lean left doesn't")
			expect.truthy(crosses(-4.4, 2.0, -1), "lean left reaches 4.4 left (mirror)")
			expect.equal(crosses(-4.4, 2.0, nil), false, "upright misses 4.4 left")
			expect.truthy(crosses(-3.0, -3.5, nil), "upright touches the low far edge")
			expect.truthy(crosses(3.0, -3.5, nil), "upright touches the low far edge (mirror)")
			expect.equal(crosses(-3.0, -3.5, 1), false, "lean right: the far low edge is gone")
			expect.equal(crosses(3.0, -3.5, -1), false, "lean left: mirror")
			-- Zone still scales the leaned box.
			expect.truthy(
				-- T-127: 5.2 right at 2 up = leaned local x 3.87: outside 3.65, inside the Zone's 2.9 x 1.15 + 0.75 = 4.09
				TouchMath.blockSweepFraction(
					Vector3.new(3, 5 + 2.0, 5.2),
					Vector3.new(-4, 5 + 2.0, 5.2),
					ROOT,
					1.15,
					0,
					1
				) ~= nil,
				"Zone x1.15 leaned reaches further"
			)
			expect.equal(crosses(5.2, 2.0, 1), false, "without Zone it doesn't")
		end
	)

	test("deflection: identical with and without the lean (buildBlock never reads it)", function()
		local vIn = Vector3.new(-100, -30, 6)
		for _, contact in
			{ Vector3.new(-0.4, 7.0, 4.4), Vector3.new(-0.4, 8.4, 0), Vector3.new(-0.4, 6.6, -1) }
		do
			for _, kind in { "Spike", "Receive" } do
				local old = Trajectory.new(contact, vIn, T0, nil, 80, 0)
				local upright, wipe = TouchMath.buildBlock(old, T0, ROOT, 1, 1, kind)
				expect.vecNear(
					upright.v0,
					if wipe then TouchMath.wipeVelocity(vIn) else TouchMath.blockVelocity(vIn, ROOT, 1),
					1e-6,
					"upright formula"
				)
				expect.vecNear(upright.p0, contact, 1e-9, "contact")
			end
		end
		expect.truthy(crosses(4.4, 2.0, 1) and not crosses(4.4, 2.0, nil), "first contact: lean-only touch")
		-- Source rows (the mutation guard): buildBlock's body and TouchService's buildBlock call never see the lean.
		local tm = string.gsub(fs.readFile("src/shared/TouchMath.luau"), string.char(13), "")
		local body = string.match(tm, "function TouchMath%.buildBlock%((.-)\nend\n")
		expect.truthy(body ~= nil, "buildBlock found")
		expect.equal(string.find(string.lower(body :: string), "%f[%a]lean"), nil, "buildBlock reads no lean")
		local vel = string.match(tm, "function TouchMath%.blockVelocity%((.-)\nend\n")
		expect.truthy(vel ~= nil, "blockVelocity found")
		expect.equal(
			string.find(string.lower(vel :: string), "%f[%a]lean"),
			nil,
			"blockVelocity reads no lean"
		)
		local ts = string.gsub(fs.readFile("src/server/Services/TouchService.luau"), string.char(13), "")
		local found = 0
		for line in string.gmatch(ts, "[^\n]*TouchMath%.buildBlock%([^\n]*") do
			found += 1
			expect.equal(string.find(line, "lean", 1, true), nil, "TouchService buildBlock call: " .. line)
		end
		expect.truthy(found >= 1, "TouchService builds blocks")
		local blockFn = string.match(ts, "\nlocal function block%((.-)\nend\n")
		expect.truthy(blockFn ~= nil, "TouchService block() found")
		expect.truthy(
			string.find(blockFn :: string, "blockSweepHit%(.-HitTolerance,%s*lean%s*%)") ~= nil,
			"the hit test uses the lean"
		)
	end)

	test(
		"instant: on at the press frame, off at the release frame, at 30 / 60 / 144 fps (no in-between)",
		function()
			for _, fps in { 30, 60, 144 } do
				for _, case in
					{
						{ key = "D" :: "D", side = 1, press = 0.1037, release = 0.2511 },
						{ key = "A" :: "A", side = -1, press = 4 / fps, release = 13 / fps }, -- exactly on frames
					}
				do
					local events: { TouchMath.LeanKeyEvent } = {
						{ t = case.release, key = case.key, down = false },
						{ t = case.press, key = case.key, down = true },
					}
					local firstOn, firstOff = nil :: number?, nil :: number?
					for k = 0, math.ceil(0.6 * fps) do
						local t = k / fps
						local side = TouchMath.blockLeanAt(events, t, true)
						local box = TouchMath.blockBox(ROOT, 1, side)
						local ang = angleFromVertical(box)
						local held = t >= case.press and t < case.release
						expect.equal(side, if held then case.side else 0, `{fps} fps frame {k}: side`)
						expect.truthy(
							math.abs(ang) < 1e-4 or math.abs(ang - 25) < 1e-4,
							`{fps} fps frame {k}: angle {ang} not 0 / 25`
						)
						if held and firstOn == nil then
							firstOn = t
						end
						if t >= case.release and firstOff == nil then
							firstOff = t
						end
					end
					expect.near(
						firstOn :: number,
						math.ceil(case.press * fps - 1e-9) / fps,
						1e-9,
						`{fps}: on at press frame`
					)
					expect.near(
						firstOff :: number,
						math.ceil(case.release * fps - 1e-9) / fps,
						1e-9,
						`{fps}: off at release frame`
					)
				end
			end
			-- Both held, neither, grounded -> upright; the newest event per key wins.
			local both: { TouchMath.LeanKeyEvent } = {
				{ t = 0.1, key = "A", down = true },
				{ t = 0.2, key = "D", down = true },
				{ t = 0.3, key = "A", down = false },
			}
			expect.equal(TouchMath.blockLeanAt(both, 0.15, true), -1, "A only")
			expect.equal(TouchMath.blockLeanAt(both, 0.25, true), 0, "both held")
			expect.equal(TouchMath.blockLeanAt(both, 0.35, true), 1, "D only after A released")
			expect.equal(TouchMath.blockLeanAt(both, 0.35, false), 0, "grounded (landed)")
			expect.equal(TouchMath.blockLeanAt({}, 1, true), 0, "nothing held")
			expect.equal(TouchMath.blockLeanSide(true, false, true), -1, "side: A")
			expect.equal(TouchMath.blockLeanSide(false, true, true), 1, "side: D")
			expect.equal(TouchMath.blockLeanSide(true, true, true), 0, "side: both")
			expect.equal(TouchMath.blockLeanSide(false, true, false), 0, "side: grounded")
		end
	)

	test("payload fuzz: |lean| <= 1.2 (T-255 C 3; + finite leanAt when non-zero), else dropped", function()
		local nan = 0 / 0
		local rows: { { name: string, lean: any, at: any, ok: boolean, side: number?, leanAt: number? } } = {
			{ name = "absent", lean = nil, at = nil, ok = true, side = 0 },
			{ name = "0", lean = 0, at = nil, ok = true, side = 0 },
			{ name = "0 + at", lean = 0, at = 5, ok = true, side = 0, leanAt = 5 },
			{ name = "1 + at", lean = 1, at = 999.5, ok = true, side = 1, leanAt = 999.5 },
			{ name = "-1 + at", lean = -1, at = 999.5, ok = true, side = -1, leanAt = 999.5 },
			{ name = "1 without at", lean = 1, at = nil, ok = false },
			{ name = "at without lean", lean = nil, at = 3, ok = false },
			{ name = "NaN", lean = nan, at = 1, ok = false },
			{ name = "2", lean = 2, at = 1, ok = false },
			{ name = "-2", lean = -2, at = 1, ok = false },
			{ name = "0.5 (T-255 C 3: kept)", lean = 0.5, at = 1, ok = true, side = 0.5, leanAt = 1 },
			{
				name = "-1.2 (T-255 C 3: the full air lean)",
				lean = -1.2,
				at = 2,
				ok = true,
				side = -1.2,
				leanAt = 2,
			},
			{ name = "0.5 without at", lean = 0.5, at = nil, ok = false },
			{ name = "1.21", lean = 1.21, at = 1, ok = false },
			{ name = "-1.21", lean = -1.21, at = 1, ok = false },
			{ name = "inf", lean = math.huge, at = 1, ok = false },
			{ name = '"x"', lean = "x", at = 1, ok = false },
			{ name = '"1"', lean = "1", at = 1, ok = false },
			{ name = "true", lean = true, at = 1, ok = false },
			{ name = "table", lean = { 1 }, at = 1, ok = false },
			{ name = "vector", lean = Vector3.one, at = 1, ok = false },
			{ name = "at NaN", lean = 1, at = nan, ok = false },
			{ name = "at inf", lean = 1, at = -math.huge, ok = false },
			{ name = 'at "x"', lean = 1, at = "x", ok = false },
		}
		for _, row in rows do
			local okCall, ok, side, at = pcall(TouchMath.parseBlockLean, row.lean, row.at)
			expect.truthy(okCall, row.name .. ": no error")
			expect.equal(ok, row.ok, row.name .. ": ok")
			if row.ok then
				expect.equal(side, row.side, row.name .. ": side")
				expect.equal(at, row.leanAt, row.name .. ": leanAt")
			end
		end
		-- At the rewound contact: a side pressed after t doesn't count.
		expect.equal(TouchMath.blockLeanAtContact(1, 999.9, 1000), 1, "held before t")
		expect.equal(TouchMath.blockLeanAtContact(-1, 1000, 1000), -1, "pressed on t")
		expect.equal(TouchMath.blockLeanAtContact(1, 1000.01, 1000), 0, "pressed after t -> upright")
		expect.equal(TouchMath.blockLeanAtContact(1, nil, 1000), 0, "no time -> upright")
		expect.equal(TouchMath.blockLeanAtContact(0, 990, 1000), 0, "upright")
	end)
end
