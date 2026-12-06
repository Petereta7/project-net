--!strict
-- T-213 part C: high receives use the hands (shared/HighReceive + Config.Anim.HighReceive + the Overhead* pose keys).
-- Client presentation only (the real ball, box and touch time are untouched; HighReceive reads no ball state).
-- Rows:
--   1. select at the edges: soft hands from HandsY, hard (>= DigSpeed) from HardHandsY, a hands pick left only below the
--      threshold - Hysteresis, soft / hard by the incoming speed; a wobble inside the band never flips it;
--   2. step / canSwitch at 30 / 60 / 144 fps, -3 ... +3 frames around tau = Blend + LastWindow (class F): a crossing at or
--      before that tau switches on the first frame the height qualifies and the blend is full by tc - LastWindow (within
--      one frame); a later crossing never switches (no half-way arms at contact); the switch frames differ by <= 1
--      frame across fps; no new blend starts while one is running;
--   3. the switch's pose rate: Stance <-> each Overhead key through weight(w) moves no joint more than 720 deg/s (12 deg a
--      60-fps frame, T-214's guard) at 30 / 60 / 144;
--   4. backShift / sideShift / bodyShift: the base (0 at f 1, 0.3 at f 0.5, 0.6 at f 0, 1.4 at f -1), head clearance (moves back until the ball
--      is HeadClear from the head, the head left in front of a ball far behind it, the ClearMax cap);
--   5. FK on the T062 rig (tests/RigFK) over a high grid (x -1.0 / 0 / 0.5 / 1.0, f 0 / 0.5 / 1.0 / 1.5, three heights per
--      variant): the key + bodyShift (hips toward the ball, back from the head) + ArmReach's hand solve on HighReceive's offsets -> each hand within 0.15 of its
--      target, the ball centre >= HeadClear - 0.01 from the head centre, hand centres 1.6-1.8 apart (pass) / <= 1.25
--      (dig), elbows 15-130 deg, PoseGuard.check clean, both feet down and the CoM inside the soles;
--   6. reads unlike the Set: the pass's hands sit lower than SetExtend's and closer than SetReady's, its trunk leans
--      back where the Set's leans forward, and its push is shorter.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-06):
--   (m1) no hysteresis: row 1.  (m2) hard balls take the soft pose: row 1.  (m3) the hard-ball switch ignored: row 1.
--   (m4) head clearance off: rows 4 + 5.  (m5) a switch at any tau: row 2.  (m6) the Set's offsets for the pass: rows 1 + 5.
--   (m7) no sideways hips: rows 4 + 5.  (m8) a new blend restarts mid-blend: row 2.  (m9) always "platform": rows 1-3.
--   (m10) Blend 0.15: rows 2 + 3 (an 83-98 deg step x 1.5 / 0.15 passes 720 deg/s).

local Config = require("../src/shared/Config") :: any
local ArmReach = require("../src/shared/ArmReach")
local HighReceive = require("../src/shared/HighReceive")
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local RigBalance = require("./RigBalance")
local RigFK = require("./RigFK")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Pose = PoseMath.Pose

local POSES = Config.Anim.Poses
local REACH = Config.Anim.Reach
local FPS = { 30, 60, 144 }

local function pose(name: string): Pose
	return PoseMath.expand(POSES[name])
end

-- The head centre, both hand centres and the rig for `p` on RigFK's root (origin, facing -Z).
local function fk(p: Pose)
	local rig = RigFK.fk(p)
	return rig, rig.Head.cf.Position, rig.LeftHand.cf.Position, rig.RightHand.cf.Position
end

-- `p` with the Root's offset moved by `s` (root frame: +X right, +Z back).
local function shifted(p: Pose, s: Vector3): Pose
	local out = table.clone(p)
	local r = p.Root or {}
	local o = r.offset or Vector3.zero
	out.Root = { pitch = r.pitch, roll = r.roll, yaw = r.yaw, offset = o + s }
	return out
end

export type Solved = {
	pose: Pose,
	miss: number,
	headDist: number,
	spacing: number,
	elbows: { number },
	guards: { string },
	margin: number?,
	shift: number,
}

-- The FK row's solve for one ball at (x, h, f) in the root's frame (x right, h up, f ahead): the variant's key, the back
-- shift for that ball, then ArmReach's per-arm hand solve onto HighReceive's offsets (BodyAnimator's Set path).
local function solveBall(
	variant: HighReceive.Variant,
	x: number,
	h: number,
	f: number,
	p: HighReceive.Params
): Solved
	local key = pose(if variant == "pass" then "OverheadPass" else "OverheadDig")
	local rootCF = RigFK.rootCFrame()
	local ballRel = Vector3.new(x, h, -f)
	local _, head0 = fk(key)
	local shiftV = HighReceive.bodyShift(ballRel, rootCF:PointToObjectSpace(head0), p)
	local shift = shiftV.Z
	local body = shifted(key, shiftV)
	local torso = ArmReach.torsoFrame(rootCF, body, ArmReach.T062)
	local ball = rootCF:PointToWorldSpace(ballRel)
	local targets = ArmReach.targets("Set", ball, torso, HighReceive.offsets(variant, p) :: any)
	local solved = body
	for _, side in { "Left", "Right" } do
		local a, b, y, e = ArmReach.solve(side :: any, torso, body, targets[side], ArmReach.T062, REACH.Soft)
		solved = ArmReach.apply(solved, side :: any, a, b, y, e, 1)
	end
	local rig, head, lh, rh = fk(solved)
	local miss = math.max((lh - targets.Left).Magnitude, (rh - targets.Right).Magnitude)
	local frame = RigBalance.check(rig)
	return {
		pose = solved,
		miss = miss,
		headDist = (ball - head).Magnitude,
		spacing = (lh - rh).Magnitude,
		elbows = { solved.LeftElbow.pitch or 0, solved.RightElbow.pitch or 0 },
		guards = PoseGuard.check(rig),
		margin = frame.margin,
		shift = shift,
	}
end

return function(test)
	local p = HighReceive.params()

	test("T-213 select: thresholds, hysteresis, soft / hard", function()
		local soft, hard = 30, p.DigSpeed
		expect.equal(p.HandsY, 1.0)
		expect.equal(p.HardHandsY, 0.6)
		expect.equal(p.Hysteresis, 0.1)
		expect.equal(HighReceive.select(1.0, soft, nil, p), "pass")
		expect.equal(HighReceive.select(0.99, soft, nil, p), "platform")
		expect.equal(HighReceive.select(0.99, soft, "platform", p), "platform")
		expect.equal(HighReceive.select(0.91, soft, "pass", p), "pass")
		expect.equal(HighReceive.select(0.89, soft, "pass", p), "platform")
		expect.equal(HighReceive.select(0.6, hard, nil, p), "dig")
		expect.equal(HighReceive.select(0.59, hard, nil, p), "platform")
		expect.equal(HighReceive.select(0.6, hard - 0.01, nil, p), "platform") -- just soft: needs HandsY
		expect.equal(HighReceive.select(0.51, hard, "dig", p), "dig")
		expect.equal(HighReceive.select(0.49, hard, "dig", p), "platform")
		expect.equal(HighReceive.select(1.5, hard, "pass", p), "dig") -- variant by speed
		expect.equal(HighReceive.select(-0.5, soft, nil, p), "platform")
		-- a wobble inside the band never flips it
		local pick: HighReceive.Variant = HighReceive.select(1.02, soft, nil, p)
		for i = 1, 40 do
			pick = HighReceive.select(0.95 + 0.04 * math.sin(i), soft, pick, p)
			expect.equal(pick, "pass", `wobble {i}`)
		end
		expect.equal(HighReceive.offsets("platform", p), nil)
		expect.equal(HighReceive.offsets("pass", p), Config.Anim.HighReceive.PassOffsets)
		expect.equal(HighReceive.offsets("dig", p), Config.Anim.HighReceive.DigOffsets)
		-- Tune reads at use time
		local q = Tune.withOverrides({ ["Anim.HighReceive.HandsY"] = 1.3 }, HighReceive.params)
		expect.equal(HighReceive.select(1.2, soft, nil, q), "platform")
	end)

	test(
		"T-213 step: the switch starts only while tc - now >= Blend + LastWindow, full by the last window (30 / 60 / 144)",
		function()
			local edge = p.Blend + p.LastWindow
			expect.near(edge, 0.32, 1e-9)
			local switchAt: { [number]: { [number]: number | false } } = {}
			for _, fps in FPS do
				local dt = 1 / fps
				switchAt[fps] = {}
				for k = -3, 3 do
					local cross = edge + k / 60 -- tau at which the ball's contact height crosses HandsY
					-- frames from tau 0.6 down to 0: h jumps through HandsY at tau = cross
					local state: HighReceive.State? = nil
					local started: number? = nil
					local full: number? = nil
					local qualifies: number? = nil -- the first frame whose height asks for the hands
					local n = math.ceil(0.6 * fps)
					for i = 0, n do
						local tau = (n - i) * dt
						local h = if tau > cross then 0.5 else 1.2
						if h > 1 and qualifies == nil then
							qualifies = tau
						end
						state = HighReceive.step(state, h, 30, tau, dt, p)
						local st = state :: HighReceive.State
						if st.pick == "pass" and started == nil then
							started = tau
							expect.truthy(st.w < 1, `{fps} fps k {k}: the switch blends`)
						end
						if started and full == nil and st.w >= 1 then
							full = tau
						end
					end
					local q = qualifies :: number
					switchAt[fps][k] = started or false
					if q >= edge - 1e-6 then
						expect.equal(started, q, `{fps} fps k {k}: switched on the first qualifying frame`)
						expect.truthy(
							full ~= nil and (full :: number) >= p.LastWindow - dt - 1e-6,
							`{fps} fps k {k}: full by tc - LastWindow ({full})`
						)
					else
						expect.equal(
							started,
							nil,
							`{fps} fps k {k}: no switch inside the last Blend + LastWindow`
						)
						-- a crossing at or before the edge is missed only by the frame grid (within one frame)
						expect.truthy(
							cross < edge + dt + 1e-6,
							`{fps} fps k {k}: missed by more than a frame`
						)
					end
				end
			end
			-- the switch frame (tau) differs by at most one 30-fps frame across fps; where one rate switches and another
			-- doesn't, the crossing was within one 30-fps frame of the edge
			for k = -3, 3 do
				local a, b = switchAt[30][k], switchAt[144][k]
				if a and b then
					expect.truthy(math.abs(a - b) <= 1 / 30 + 1e-6, `k {k}: 30 vs 144`)
				elseif a or b then
					expect.truthy(math.abs(k / 60) <= 1 / 30 + 1e-6, `k {k}: only one rate switched`)
				end
			end
			-- first frame takes the pick at full weight; no new blend while one runs; nil tau may switch
			local s0 = HighReceive.step(nil, 1.2, 30, 0.05, 1 / 60, p)
			expect.equal(s0.pick, "pass")
			expect.equal(s0.w, 1)
			local s1 = HighReceive.step(s0, 0.2, 30, nil, 1 / 60, p)
			expect.equal(s1.pick, "platform")
			expect.equal(s1.from, "pass")
			local s2 = HighReceive.step(s1, 1.2, 30, nil, 1 / 60, p)
			expect.equal(s2.pick, "platform") -- still blending: no flip back mid-blend
			expect.truthy(s2.w > s1.w)
			expect.equal(HighReceive.canSwitch(nil, p), true)
			expect.equal(HighReceive.canSwitch(edge, p), true)
			expect.equal(HighReceive.canSwitch(edge - 1e-4, p), false)
			expect.equal(HighReceive.weight(0), 0)
			expect.equal(HighReceive.weight(1), 1)
			expect.near(HighReceive.weight(0.5), 0.5, 1e-9)
		end
	)

	test("T-213 the switch's pose rate stays <= 12 deg a 60-fps frame (30 / 60 / 144)", function()
		local stance = pose("Stance")
		for _, name in { "OverheadPass", "OverheadDig" } do
			local key = pose(name)
			local full = PoseGuard.maxStep(stance, key)
			for _, fps in FPS do
				local dt = 1 / fps
				local state: HighReceive.State = { pick = "platform", from = "platform", w = 1 }
				state = HighReceive.step(state, 1.5, if name == "OverheadDig" then 90 else 30, nil, dt, p)
				local prevW = 0
				local worst = 0
				for _ = 1, fps do
					local w = HighReceive.weight(state.w)
					worst = math.max(worst, full * math.abs(w - prevW))
					prevW = w
					state = HighReceive.step(state, 1.5, if name == "OverheadDig" then 90 else 30, nil, dt, p)
				end
				expect.truthy(
					worst <= 720 * dt + 1e-6,
					`{name} {fps} fps: {worst} deg a frame (full step {full})`
				)
			end
		end
	end)

	test("T-213 backShift: base by depth, head clearance, cap", function()
		local far = Vector3.new(0, 10, 0) -- a head far from the ball: the base alone
		local ball = Vector3.zero
		expect.near(HighReceive.backShift(1, ball, far, p), 0, 1e-9)
		expect.near(HighReceive.backShift(1.5, ball, far, p), 0, 1e-9)
		expect.near(HighReceive.backShift(0.5, ball, far, p), 0.3, 1e-9)
		expect.near(HighReceive.backShift(0, ball, far, p), 0.6, 1e-9)
		expect.near(HighReceive.backShift(-0.5, ball, far, p), 1.0, 1e-9)
		expect.near(HighReceive.backShift(-1, ball, far, p), 1.4, 1e-9)
		expect.near(HighReceive.backShift(-2, ball, far, p), 1.4, 1e-9)
		-- the ball 1.0 above and 0.2 ahead of the head: need sqrt(HeadClear^2 - 1) ahead -> s = that - 0.2
		local head = Vector3.new(0, 3, 0)
		local b = Vector3.new(0, 4, -0.2)
		local s = HighReceive.backShift(1, b, head, p)
		expect.near(s, -0.2 + math.sqrt(p.HeadClear ^ 2 - 1), 1e-6)
		expect.near((b - (head + Vector3.new(0, 0, s))).Magnitude, p.HeadClear, 1e-6)
		-- already clear: no shift beyond the base
		expect.near(HighReceive.backShift(1, Vector3.new(0, 3, -p.HeadClear - 0.05), head, p), 0, 1e-9)
		-- the ball far behind the head: the head stays in front of it
		expect.near(HighReceive.backShift(1, Vector3.new(0, 3, p.HeadClear + 0.05), head, p), 0, 1e-9)
		-- sideways: the hips toward the ball up to SideMax, both sides; bodyShift = side then back against the moved head
		expect.equal(HighReceive.sideShift(0.4, p), 0.4)
		expect.equal(HighReceive.sideShift(2.0, p), p.SideMax)
		expect.equal(HighReceive.sideShift(-2.0, p), -p.SideMax)
		local bs = HighReceive.bodyShift(Vector3.new(2.0, 4, -0.2), head, p)
		expect.near(bs.X, p.SideMax, 1e-9)
		expect.near(
			bs.Z,
			HighReceive.backShift(0.2, Vector3.new(2.0, 4, -0.2), head + Vector3.new(p.SideMax, 0, 0), p),
			1e-6
		)
		expect.near(bs.Y, 0, 1e-9)
		-- inside the head: capped at ClearMax
		expect.near(HighReceive.backShift(1, Vector3.new(0, 3, 0.5), head, p), 1.5, 1e-9)
	end)

	test(
		"T-213 FK: hands on the ball, never inside the head, the shape per variant, guards + balance (T062)",
		function()
			local grids = {
				pass = { heights = { 1.0, 1.4, 1.8 } },
				dig = { heights = { 0.6, 1.0, 1.4 } },
			}
			local lines = {}
			local fails = {}
			for _, variant in { "pass", "dig" } do
				local worstMiss, worstHead, minSp, maxSp = 0, math.huge, math.huge, 0
				for _, h in grids[variant].heights do
					for _, f in { 0, 0.5, 1.0, 1.5 } do
						for _, x in { -1.0, 0, 0.5, 1.0 } do
							local r = solveBall(variant :: any, x, h, f, p)
							local where = `{variant} x {x} h {h} f {f}`
							worstMiss = math.max(worstMiss, r.miss)
							worstHead = math.min(worstHead, r.headDist)
							minSp, maxSp = math.min(minSp, r.spacing), math.max(maxSp, r.spacing)
							local bad = {}
							if r.miss > 0.15 then
								table.insert(bad, string.format("miss %.3f", r.miss))
							end
							if r.headDist < p.HeadClear - 0.01 then
								table.insert(bad, string.format("head %.3f", r.headDist))
							end
							if variant == "pass" and (r.spacing < 1.6 or r.spacing > 1.8) then
								table.insert(bad, string.format("spacing %.3f", r.spacing))
							elseif variant == "dig" and r.spacing > 1.25 then
								table.insert(bad, string.format("spacing %.3f", r.spacing))
							end
							for _, e in r.elbows do
								if e < 15 or e > 130 then
									table.insert(bad, string.format("elbow %.1f", e))
								end
							end
							if #r.guards > 0 then
								table.insert(bad, "guards " .. table.concat(r.guards, "; "))
							end
							if r.margin == nil or (r.margin :: number) < -0.05 then
								table.insert(bad, `balance {r.margin}`)
							end
							if #bad > 0 then
								table.insert(
									fails,
									`{where} (shift {string.format("%.2f", r.shift)}): {table.concat(
										bad,
										", "
									)}`
								)
							end
						end
					end
				end
				table.insert(
					lines,
					string.format(
						"%s: miss <= %.3f, ball >= %.3f from the head, hands %.2f-%.2f apart",
						variant,
						worstMiss,
						worstHead,
						minSp,
						maxSp
					)
				)
			end
			print("  [HighReceive FK] " .. table.concat(lines, " | "))
			expect.equal(#fails, 0, "\n    " .. table.concat(fails, "\n    "))
		end
	)

	test("T-213 reads unlike the Set: lower, narrower hands, trunk back, a short push", function()
		local _, head, plh, prh = fk(pose("OverheadPassPush"))
		local _, _, slh, srh = fk(pose("SetExtend"))
		local _, _, rlh, rrh = fk(pose("SetReady"))
		expect.truthy(
			(plh.Y + prh.Y) / 2 < (slh.Y + srh.Y) / 2 - 0.3,
			"the push stays below SetExtend's hands"
		)
		local r = solveBall("pass", 0, 1.4, 0.5, p)
		expect.truthy(r.spacing < (rlh - rrh).Magnitude, "the pass's hands are closer than SetReady's")
		local trunk = function(name: string): number
			local d = POSES[name]
			return ((d.Root or {}).pitch or 0) + ((d.Waist or {}).pitch or 0)
		end
		expect.truthy(trunk("OverheadPass") > 0 and trunk("SetReady") < 0, "trunk back vs the Set's forward")
		expect.truthy(Config.Anim.HighReceive.PassPush < 0.5, "a short push")
		expect.truthy(head.Y > 0)
	end)
end
