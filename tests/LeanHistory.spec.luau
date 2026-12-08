--!strict
-- R-087 (T-109): the block lean side in the rewound history. A human's side rides on its stamped RootReport
-- (HistoryStamp.parse / leanAt), a bot's on its body (TouchMath.historyLean); server-resolved blocks (BlockResolve,
-- Blocker.leanAt) and the feint clearance (TouchMath.blockTopY with the side) read it at the rewound time.
-- Geometry (real Config, as BlockResolve.spec): a blocker on side B mid-jump at root (1, 8, 0) facing -X; its right
-- (facing x up) is -Z. A spike flies straight +X at 60 studs/s, 2 above the root and 4.4 to the blocker's right
-- (z = -4.4): only the box leaned right (D, +1) reaches it (BlockLean.spec's reach row; T-127: was 3.4 above under
-- the old 3-tall box at root + up 3.2, which the 6.8-tall box at root + up 0.2 leaned no longer reaches that high out).

local fs = require("@lune/fs")

local BlockResolve = require("../src/shared/BlockResolve")
local Config = require("../src/shared/Config")
local HistoryStamp = require("../src/shared/HistoryStamp")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local NAN = 0 / 0
local G = 196.2 -- default.project.json Workspace.Gravity
local L = HistoryStamp.limits(G)
local FRAME = 1 / 60
local T0 = 500 -- the spike contact
local LAG = 0.1 -- the server's now = contact + 0.1 (the T-089 case)
local STEP = Config.Net.HitSweepTime
local ROOT = CFrame.lookAt(Vector3.new(1, 8, 0), Vector3.new(0, 8, 0))
local SPEED = 60
local START_X = -3.4 -- the ball reaches the leaned box ~0.04 s after contact
local UP = 2 -- the ball line above the root (BlockLean.spec's reach row)

local function spike(): Trajectory.Trajectory
	return Trajectory.new(Vector3.new(START_X, 8 + UP, -4.4), Vector3.new(SPEED, 0, 0), T0, nil, 1e-3, 0)
end

-- A human's stamped history: reports every frame over [T0 - 0.3, T0 + LAG] at the fixed root, each offered at its own
-- time; `sideAt(t)` = the lean field each report carries (nil = no field).
local function reported(sideAt: (t: number) -> number?): HistoryStamp.State
	local s = HistoryStamp.new()
	local t = T0 - 0.3
	while t <= T0 + LAG + 1e-9 do
		local payload = { clientTime = t, root = ROOT, airborne = true, blockHeld = true, lean = sideAt(t) }
		local clientTime, root, flags = HistoryStamp.parse(payload)
		expect.truthy(clientTime ~= nil, `report at {t} parses`)
		expect.equal(
			HistoryStamp.offer(s, clientTime :: number, root :: CFrame, t, { ROOT.Position }, L, flags),
			nil,
			"accepted"
		)
		t += FRAME
	end
	return s
end

-- The human as a BlockResolve blocker, the way TouchService.historyBlockers builds it (sampleAt's lean = the report's
-- side at t, upright without one).
local function human(state: HistoryStamp.State): BlockResolve.Blocker
	return {
		id = 4,
		rootAt = function(t: number): CFrame?
			return HistoryStamp.rootAt(state, t, L)
		end,
		heldAt = function(_t: number): boolean
			return true
		end,
		airborneAt = function(_t: number): boolean
			return true
		end,
		hitboxMult = function(_t: number): number
			return 1
		end,
		leanAt = function(t: number): number
			return HistoryStamp.leanAt(state, t, L) or 0
		end,
	}
end

local function resolve(state: HistoryStamp.State): BlockResolve.Hit?
	return BlockResolve.resolve(spike(), T0, T0 + LAG, { human(state) }, STEP)
end

return function(test)
	test("a server-resolved block with D held at the contact uses the rolled box, at 0.1 s lag", function()
		local held = resolve(reported(function(t: number): number?
			return if t >= T0 - 0.2 then 1 else 0
		end))
		expect.truthy(held, "D held since before the contact: the leaned box blocks")
		local h = held :: BlockResolve.Hit
		expect.truthy(h.t > T0 and h.t < T0 + LAG, `entry inside the rewound part (+{h.t - T0} s)`)
		expect.equal(h.id, 4, "the human blocker")
		-- The same history upright / leaned the other way / without the field: the ball passes.
		expect.equal(
			resolve(reported(function(_t: number): number?
				return 0
			end)),
			nil,
			"upright misses"
		)
		expect.equal(
			resolve(reported(function(_t: number): number?
				return -1
			end)),
			nil,
			"A (left) misses"
		)
		expect.equal(
			resolve(reported(function(_t: number): number?
				return nil
			end)),
			nil,
			"no lean field: upright"
		)
		-- D pressed after the ball went past the box (edge report at +0.09): it can't reach back.
		expect.equal(
			resolve(reported(function(t: number): number?
				return if t >= T0 + 0.09 then 1 else 0
			end)),
			nil,
			"late press"
		)
		-- D pressed while the ball is still inside the leaned box (it leaves at ~+0.086): blocked from the press on.
		local mid = resolve(reported(function(t: number): number?
			return if t >= T0 + 0.06 then 1 else 0
		end))
		expect.truthy(mid, "pressed with the ball in the box")
		expect.truthy((mid :: BlockResolve.Hit).t >= T0 + 0.06 - 1e-6, "entry not before the press")
		-- D released before the ball got there (edge report at +0.01): upright at the entry.
		expect.equal(
			resolve(reported(function(t: number): number?
				return if t < T0 + 0.01 then 1 else 0
			end)),
			nil,
			"released before the entry"
		)
		-- Without a leanAt at all (an old caller): upright, bit for bit the T-089 behaviour.
		local b = human(reported(function(_t: number): number?
			return 1
		end))
		b.leanAt = nil
		expect.equal(BlockResolve.resolve(spike(), T0, T0 + LAG, { b }, STEP), nil, "no leanAt = upright")
	end)

	test(
		"leanAt: the side switches at the report that carries it; nil past the fresh window or with no report",
		function()
			local s = reported(function(t: number): number?
				return if t >= T0 then 1 else -1
			end)
			expect.equal(HistoryStamp.leanAt(s, T0 - 0.1, L), -1, "before the change")
			expect.equal(HistoryStamp.leanAt(s, T0 - 1e-4, L), -1, "just before the edge report")
			-- the edge report is the first one at or after T0 (reports every frame): one frame later it holds
			expect.equal(HistoryStamp.leanAt(s, T0 + FRAME, L), 1, "after the edge report")
			expect.equal(HistoryStamp.leanAt(s, T0 + 0.05, L), 1, "after")
			expect.equal(
				HistoryStamp.leanAt(s, T0 + LAG + L.fresh * 0.5, L),
				1,
				"past the newest, still fresh"
			)
			expect.equal(HistoryStamp.leanAt(s, T0 + LAG + L.fresh + 0.05, L), nil, "past the newest, stale")
			expect.equal(HistoryStamp.leanAt(s, T0 - 5, L), nil, "before the oldest")
			expect.equal(HistoryStamp.leanAt(HistoryStamp.new(), T0, L), nil, "no reports")
		end
	)

	test("the feint over a leaned blocker clears the leaned top", function()
		local upright, leaned = TouchMath.blockTopY(ROOT, 1), TouchMath.blockTopY(ROOT, 1, 1)
		expect.truthy(leaned > upright + 0.4, `the leaned top is higher ({leaned} vs {upright})`)
		expect.near(TouchMath.blockTopY(ROOT, 1, -1), leaned, 1e-9, "either side, same top")
		local contact = Vector3.new(-2, 12, 0)
		local old = Trajectory.new(contact, Vector3.zero, T0, nil, 80, 0)
		local function crossY(top: number): number
			local traj = TouchMath.buildFeint(old, T0, Vector3.xAxis, Vector3.xAxis, { top })
			return Trajectory.positionAt(traj, Trajectory.planeCrossTime(traj, "X", 0) :: number).Y
		end
		local need = leaned + Config.Feint.BlockerClearance
		expect.truthy(
			crossY(leaned) >= need - 1e-3,
			`clears the leaned top + clearance ({crossY(leaned)} >= {need})`
		)
		expect.truthy(
			crossY(upright) < need,
			"built on the upright top it would not (the row means something)"
		)
	end)

	test("the history side is refused on a bad value", function()
		local base = { clientTime = 10, root = ROOT }
		for _, bad in { 2, -2, 1.21, -1.21, NAN, math.huge, "x", "1", true } do -- T-255 C 3: 0.5 is now valid
			local p = table.clone(base) :: { [string]: any }
			p.lean = bad
			local clientTime = HistoryStamp.parse(p)
			expect.equal(clientTime, nil, `RootReport lean {tostring(bad)} drops the report`)
			expect.equal(TouchMath.historyLean(bad), 0, `bot side {tostring(bad)} -> upright`)
		end
		for _, good in { -1.2, -1, -0.35, 0, 0.5, 1, 1.2 } do -- T-255 C 3: a part lean and the full air lean too
			local p = table.clone(base) :: { [string]: any }
			p.lean = good
			local clientTime, _, flags = HistoryStamp.parse(p)
			expect.equal(clientTime, 10, `lean {good} parses`)
			expect.equal((flags :: HistoryStamp.Flags).lean, good, "carried")
			expect.equal(TouchMath.historyLean(good), good, `bot side {good} kept`)
		end
		local _, _, none = HistoryStamp.parse(base)
		expect.equal((none :: HistoryStamp.Flags).lean, nil, "absent = no field")
		expect.equal(TouchMath.historyLean(nil), 0, "bot without a side: upright")
	end)

	test(
		"reach covers a leaned, yawed box at the largest hitbox (the watched window can't stop early)",
		function()
			local mult = math.max(1, Config.Zone.HitboxMultiplier)
				* math.max(1, Config.Techniques.WideGuardHitboxMultiplier)
			local radius = Config.Ball.Diameter / 2
			local x0 = Config.Block.MaxNetDistance
			local farthest = 0
			local farthestUpright = 0
			for yaw = -90, 90, 5 do
				local facing = Vector3.new(-math.cos(math.rad(yaw)), 0, math.sin(math.rad(yaw)))
				local p = Vector3.new(x0, 8, 0)
				local root = CFrame.lookAt(p, p + facing)
				for _, lean in { 0, -1, 1 } do
					local box, size = TouchMath.blockBox(root, mult, lean)
					for _, sx in { -1, 1 } do
						for _, sy in { -1, 1 } do
							for _, sz in { -1, 1 } do
								local x = box:PointToWorldSpace(
									Vector3.new(sx * size.X / 2, sy * size.Y / 2, sz * size.Z / 2)
								).X
								farthest = math.max(farthest, x + radius)
								if lean == 0 then
									farthestUpright = math.max(farthestUpright, x + radius)
								end
							end
						end
					end
				end
			end
			expect.truthy(
				farthest <= BlockResolve.reach() + 1e-6,
				`leaned corner {farthest} within reach {BlockResolve.reach()}`
			)
			expect.truthy(
				farthest > farthestUpright + 0.1,
				"the lean does reach farther (the row means something)"
			)
		end
	)

	test("source: TouchService keeps the side in its history and the resolve / feint read it", function()
		local ts = string.gsub(fs.readFile("src/server/Services/TouchService.luau"), string.char(13), "")
		expect.truthy(
			string.find(ts, "lean = TouchMath%.historyLean%(if bot then bot%.blockLean else nil%)") ~= nil,
			"record(): a bot's side"
		)
		expect.truthy(
			string.find(ts, "lean = RootReportService:LeanAt%(player, t%) or 0") ~= nil,
			"sampleAt: a human's reported side"
		)
		expect.truthy(
			string.find(
				ts,
				"leanAt = function%(t: number%): number[^\n]*\n%s*local s = sampleAt%(other, t%)\n%s*return if s then s%.lean else 0"
			) ~= nil,
			"historyBlockers: Blocker.leanAt from the rewound sample"
		)
		expect.truthy(
			string.find(ts, "lean = s%.lean,") ~= nil
				and string.find(ts, "return TouchMath%.feintBlockerTops%(candidates,") ~= nil,
			"blockerTops: the leaned top (R-141: the sample's lean through TouchMath.feintBlockerTops)"
		)
		local tm = string.gsub(fs.readFile("src/shared/TouchMath.luau"), string.char(13), "")
		expect.truthy(
			string.find(tm, "table%.insert%(tops, TouchMath%.blockTopY%(root, c%.hitbox, c%.lean%)%)") ~= nil,
			"feintBlockerTops: the leaned top"
		)
		local br = string.gsub(fs.readFile("src/shared/BlockResolve.luau"), string.char(13), "")
		expect.truthy(
			select(
				2,
				string.gsub(
					br,
					"blockSweepFraction%(relFrom, relTo, rootB, b%.hitboxMult%(tb%), 0, lean%)",
					""
				)
			) == 2,
			"BlockResolve sweeps the leaned box (and re-sweeps with the side at the entry)"
		)
	end)
end
