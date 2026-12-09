--!strict
-- T-213 part A (Coder A): the hands layer BodyAnimator draws over a high receive (HighReceive.headCentre / handsPose /
-- stepFeet / frame; BodyAnimator.highReach is the thin caller). Client pose only: no ball, box, touch time or sim value
-- is read or written (default_hash measured in STATUS).
-- Rows:
--   A. headCentre = tests/RigFK's Head centre on the Stance, both overhead keys and a tilted / moved Root (<= 1e-3).
--   B. handsPose on part C's FK grid (pass h 1.0 / 1.4 / 1.8, dig 0.6 / 1.0 / 1.4 x f 0 / 0.5 / 1 / 1.5 x x -1 / 0 /
--      0.5 / 1, + R-215's side cells |x| 1.5 / 2.0 at f 1 and the behind cells f -0.5 / -1 h 1.8 / 2.29 / 2.58): each
--      hand <= 0.15 from its target, the ball >= HeadClear - 0.01 from the head centre, elbows 15-130, PoseGuard.check
--      clean (part C's bars; the body moved whole, as the step draws it).
--   B2. stepFeet: phase 0 / 1 = exactly the start / end ankles, the lead foot first, the trail after, lift <= StepLift and
--      0 for a foot that doesn't travel.
--   C. the live path (Rigid 0, RigidDrive perHand) on T-206's 140 real contacts at 30 / 60 / 144, each frame's output fed
--      to HighReceive.frame as BodyAnimator does (pc, the layer weight, tau / v on the drawn clock, since the touch):
--        C1 a contact whose pick never leaves "platform" is bit-identical (the frame returns the input pose itself);
--        C2 on the high contacts (hands at the touch, full weight): hands <= 0.15 from their targets (a contact above
--           EDGE_H 2.6, past part C's grid, prints its miss: no arm pose reaches it), the ball >= HeadClear - 0.05 from the head;
--        C3 every frame with the hands layer drawn: no joint turns faster than max(720 deg/s, the input's own step)
--           + 0.5 deg a frame, the Root no faster than max(HipStep, the input's own move) (the blend, the push, the let-go);
--        C4 the contacts picked for the hands at the touch are the same set at 30 / 60 / 144 (<= 2 may differ: a contact
--           within a frame of an edge), picked from the contact height (>= HandsY soft / HardHandsY hard, less the
--           hysteresis) within ReachSide sideways; the partial ones (k < 0.99 at the touch: the step not done) are listed;
--        C5 the step: a foot planted (phase 0 or 1) last frame and this one slides <= SKATE a frame beyond the input's
--           own ankle move; every drawn ankle is <= 0.02 from the step's planned point (stepFeet; its lift: row B2).
-- Mutants (row C, on the picked contacts at 30 fps): "noCap" (no cap from last frame's drawn pose) fails C3; "noLatch"
-- (a landed foot follows the hands pose's ankle as it re-solves) fails C5's planted slide; "noStep" (the feet slide with the blend)
-- fails C5. (The k-rate formula alone is not a mutant: the cap holds C3 without it; it shapes the blend.)
--   D. (Q-207 item 1) a dig run-in where the root turns 150 deg and the planned contact wanders 1 stud while the input
--      pose arms: the whole-pose cap's pose-lerp fallback fires, k still reaches >= 0.95 by the last frame before the
--      touch at 30 / 60 / 144, and the drawn pose stays inside the caps (as C3). Mutant "kHold" (the fallback holds k at
--      last frame's, as before Q-207) fails it (k 0.78 / 0.74 at 60 / 144).

local ArmReach = require("../src/shared/ArmReach")
local Config = require("../src/shared/Config") :: any
local HighReceive = require("../src/shared/HighReceive")
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local RigFK = require("./RigFK")
local RigidDrive = require("./RigidDrive")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")
local fs = require("@lune/fs")
local serde = require("@lune/serde")

type Pose = PoseMath.Pose

local POSES = Config.Anim.Poses
local RIG = ArmReach.T062
local LEGS = RigidDrive.LEGS
local SOFT = Config.Anim.Reach.Soft
local FPS = { 30, 60, 144 }
local NL = string.char(10)
local SKATE = 0.05 -- studs a frame a planted foot may slide beyond the input's own (R-223's bar)
local EDGE_H = 2.6 -- part C's grid tops out at h 2.58 (R-215 / A-210): a higher contact is an edge cell (miss printed)

local function ankles(q: Pose): { [string]: Vector3 }
	return PoseMath.anklePoints(q, LEGS.hipHalfWidth, LEGS.thigh, LEGS.shin) :: any
end

local function rootOffset(q: Pose): Vector3
	return ((q.Root or {}) :: any).offset or Vector3.zero
end

-- the hands' miss against handsPose's targets for the pose `q` drawn about `root`
local function handMiss(q: Pose, root: CFrame, targets: { [string]: Vector3 }): number
	local torso = ArmReach.torsoFrame(root, q, RIG)
	local m = 0
	for _, side in { "Left", "Right" } do
		m = math.max(m, (ArmReach.handPos(side, torso, q, RIG) - targets[side]).Magnitude)
	end
	return m
end

type Drive = {
	high: { [string]: string }, -- label -> the variant at the touch (hands at full weight)
	partial: { [string]: number }, -- label -> k at the touch when the hands were picked but not full
	identical: number, -- platform-only contacts, every frame the input itself
	platformOnly: number,
	worstMiss: number,
	worstHead: number,
	worstExcess: number, -- deg over max(720 dt, the input's step) + 0.5 (<= 0 passes)
	excessAt: string,
	worstRootExcess: number,
	worstSkate: number,
	skateAt: string,
	worstPin: number, -- the drawn ankle's distance from the step's planned point
	pinAt: string,
	edges: { string },
	fails: { string },
	heights: { [string]: number }, -- label -> the contact ball's height above the root at the touch
}

local function drive(contacts: { RigidDrive.Contact }, fps: number, p: HighReceive.Params): Drive
	local dt = 1 / fps
	local rcP = RigidDrive.params({ Rigid = 0 })
	local out: Drive = {
		high = {},
		partial = {},
		identical = 0,
		platformOnly = 0,
		worstMiss = 0,
		worstHead = math.huge,
		worstExcess = -math.huge,
		excessAt = "-",
		worstRootExcess = -math.huge,
		worstSkate = -math.huge,
		skateAt = "-",
		worstPin = 0,
		pinAt = "-",
		edges = {},
		fails = {},
		heights = {},
	}
	for _, c in contacts do
		if c.kind ~= "Receive" then
			continue
		end
		local frames = RigidDrive.run(c.traj, fps, { span = c.span, perHand = true, p = rcP })
		local live: HighReceive.Live? = nil
		local everHands = false
		local same = true
		local prevIn: Pose? = nil
		local prevOut: Pose? = nil
		local prevPhase: { [string]: number }? = nil
		local touchSeen = false
		for _, f in frames do
			local touch = f.touch
			local since = if touch and f.t >= touch - 1e-9 and f.pc then f.t - touch else nil
			local tc = f.tc
			local v = if since == nil and tc then Trajectory.velocityAt(c.traj, tc).Magnitude else nil
			local tau = if since == nil and tc then tc - f.t else nil
			local res, nxt, k = HighReceive.frame(live, {
				pose = f.pose,
				rootCF = f.root,
				dt = dt,
				w = f.w,
				ball = f.pc,
				v = v,
				tau = tau,
				since = since,
				legs = LEGS,
				grounded = true,
				rig = RIG,
				soft = SOFT,
			}, p)
			live = nxt
			if res ~= f.pose then
				same = false
			end
			if k > 0 then
				everHands = true
			end
			if nxt and since and not touchSeen then
				touchSeen = true
				local rel = f.root:PointToObjectSpace(nxt.ball)
				out.heights[c.label] = rel.Y
				local pick = nxt.state.pick
				if pick ~= "platform" then
					if k >= 0.99 then
						out.high[c.label] = pick
						local h = HighReceive.handsPose(pick, 0, f.root, nxt.ball, LEGS, RIG, SOFT, p)
						local miss = handMiss(res, f.root, h.targets)
						local head = (nxt.ball - HighReceive.headCentre(f.root, res, RIG)).Magnitude
						if rel.Y <= EDGE_H then
							out.worstMiss = math.max(out.worstMiss, miss)
						end
						out.worstHead = math.min(out.worstHead, head)
						if miss > 0.15 then
							table.insert(
								if rel.Y > EDGE_H then out.edges else out.fails,
								string.format(
									"%s %d fps: miss %.3f (ball x %.2f h %.2f f %.2f, step %.2f / %.2f / %.2f)",
									c.label,
									fps,
									miss,
									rel.X,
									rel.Y,
									-rel.Z,
									h.shift.X,
									h.shift.Y,
									h.shift.Z
								)
							)
						end
						if head < p.HeadClear - 0.05 then
							table.insert(out.fails, string.format("%s %d fps: head %.3f", c.label, fps, head))
						end
					else
						out.partial[c.label] = k
					end
				end
			end
			local phase = if nxt and res ~= f.pose then nxt.phase else nil
			if prevOut and prevIn and (res ~= f.pose or prevOut ~= prevIn) then
				local stepOut = PoseGuard.maxStep(prevOut, res)
				local stepIn = PoseGuard.maxStep(prevIn, f.pose)
				local excess = stepOut - (math.max(HighReceive.Rate * dt, stepIn) + 0.5)
				if excess > out.worstExcess then
					out.worstExcess = excess
					out.excessAt = string.format(
						"%s t %.3f (out %.2f in %.2f k %.2f)",
						c.label,
						f.t - RigidDrive.T0,
						stepOut,
						stepIn,
						k
					)
				end
				local moveOut = (rootOffset(res) - rootOffset(prevOut)).Magnitude
				local moveIn = (rootOffset(f.pose) - rootOffset(prevIn)).Magnitude
				out.worstRootExcess =
					math.max(out.worstRootExcess, moveOut - (math.max(p.HipStep * dt, moveIn) + 1e-3))
				-- C5
				local ao, ai = ankles(res), ankles(f.pose)
				local po, pi = ankles(prevOut), ankles(prevIn)
				for _, side in { "Left", "Right" } do
					local u0 = if prevPhase then prevPhase[side] else 0
					local u1 = if phase then phase[side] else 0
					if (u0 <= 0 or u0 >= 1) and (u1 <= 0 or u1 >= 1) then
						local slide = (ao[side] - po[side]).Magnitude - (ai[side] - pi[side]).Magnitude
						if slide > out.worstSkate then
							out.worstSkate = slide
							out.skateAt = string.format("%s %s t %.3f", c.label, side, f.t - RigidDrive.T0)
						end
					end
					local pins = if nxt and res ~= f.pose then nxt.pins else nil
					if pins then
						local e = (ao[side] - pins[side]).Magnitude
						if e > out.worstPin then
							out.worstPin = e
							out.pinAt = string.format("%s %s t %.3f", c.label, side, f.t - RigidDrive.T0)
						end
					end
				end
			end
			prevPhase = phase
			prevIn, prevOut = f.pose, res
		end
		if not everHands then
			out.platformOnly += 1
			if same then
				out.identical += 1
			end
		end
	end
	return out
end

return function(test)
	local p = HighReceive.params()

	test("T-213 part A row A: headCentre is RigFK's head centre", function()
		local root = RigFK.rootCFrame()
		local cases: { [string]: Pose } = {
			Stance = PoseMath.expand(POSES.Stance),
			OverheadPass = PoseMath.expand(POSES.OverheadPass),
			OverheadDig = PoseMath.expand(POSES.OverheadDig),
		}
		local tilted = table.clone(cases.OverheadDig)
		tilted.Waist = { pitch = 4, roll = -20 }
		tilted.Neck = { pitch = 30, yaw = 15 }
		tilted.Root = { pitch = 4, roll = 6, offset = Vector3.new(0.3, -0.4, 0.5) }
		cases.Tilted = tilted
		local worst = 0
		for name, q in cases do
			local want = RigFK.fk(q).Head.cf.Position
			local got = HighReceive.headCentre(root, q, RIG)
			local d = (want - got).Magnitude
			worst = math.max(worst, d)
			expect.truthy(d <= 1e-3, `{name}: {d}`)
		end
		print(string.format("  [T-213 A] headCentre vs RigFK <= %.2e", worst))
	end)

	test(
		"T-213 part A row B: handsPose on part C's grid (the body moved whole, as the step draws it)",
		function()
			local root = RigFK.rootCFrame()
			local stats = {}
			local fails = {}
			local function cell(variant: HighReceive.Variant, x: number, h: number, f: number)
				local ball = root:PointToWorldSpace(Vector3.new(x, h, -f))
				local r = HighReceive.handsPose(variant, 0, root, ball, LEGS, RIG, SOFT, p)
				local q = r.pose
				local miss = handMiss(q, root, r.targets)
				local head = (ball - HighReceive.headCentre(root, q, RIG)).Magnitude
				local st = stats[variant]
				if st == nil then
					st = { miss = 0, head = math.huge, n = 0, shift = 0 }
					stats[variant] = st
				end
				st.n += 1
				st.miss = math.max(st.miss, miss)
				st.head = math.min(st.head, head)
				st.shift = math.max(st.shift, r.shift.Magnitude)
				local bad = {}
				if miss > 0.15 then
					table.insert(bad, string.format("miss %.3f", miss))
				end
				if head < p.HeadClear - 0.01 then
					table.insert(bad, string.format("head %.3f", head))
				end
				for _, e in { (q.LeftElbow or {}).pitch or 0, (q.RightElbow or {}).pitch or 0 } do
					if e < 15 or e > 130 then
						table.insert(bad, string.format("elbow %.1f", e))
					end
				end
				local guards = PoseGuard.check(RigFK.fk(q))
				if #guards > 0 then
					table.insert(bad, "guards " .. table.concat(guards, "; "))
				end
				if #bad > 0 then
					table.insert(fails, `{variant} x {x} h {h} f {f}: {table.concat(bad, ", ")}`)
				end
			end
			for _, variant in { "pass", "dig" } do
				local heights = if variant == "pass" then { 1.0, 1.4, 1.8 } else { 0.6, 1.0, 1.4 }
				for _, h in heights do
					for _, f in { 0, 0.5, 1.0, 1.5 } do
						for _, x in { -1.0, 0, 0.5, 1.0 } do
							cell(variant :: any, x, h, f)
						end
					end
				end
				for _, x in { -2.0, -1.5, 1.5, 2.0 } do
					cell(variant :: any, x, if variant == "pass" then 1.43 else 1.0, 1.0)
				end
			end
			for _, f in { -0.5, -1.0 } do
				for _, h in { 1.8, 2.29, 2.58 } do
					cell("pass", 0, h, f)
				end
			end
			for _, variant in { "pass", "dig" } do
				local st = stats[variant]
				print(
					string.format(
						"  [T-213 B] %s (%d cells): miss <= %.3f, ball >= %.3f from the head, the body's step <= %.2f",
						variant,
						st.n,
						st.miss,
						st.head,
						st.shift
					)
				)
			end
			expect.equal(#fails, 0, NL .. "    " .. table.concat(fails, NL .. "    "))
		end
	)

	test("T-213 part A row B2: stepFeet (planted ends, lead then trail, lift)", function()
		local a = { Left = Vector3.new(-1, -2, -0.5), Right = Vector3.new(1, -2, -0.3) }
		local b = { Left = Vector3.new(-0.6, -2, 0.4), Right = Vector3.new(1, -2, -0.3) }
		local f0 = HighReceive.stepFeet(a, b, 0, "Left", p)
		local f1 = HighReceive.stepFeet(a, b, 1, "Left", p)
		for _, side in { "Left", "Right" } do
			expect.truthy((f0[side] - a[side]).Magnitude < 1e-5, `{side} at k 0`)
			expect.truthy((f1[side] - b[side]).Magnitude < 1e-5, `{side} at k 1`)
		end
		-- the lead foot is done (planted) before the trail one starts, when StepSplit <= 0.5 + overlap
		local _, ph = HighReceive.stepFeet(a, b, 1 - p.StepSplit, "Left", p)
		expect.truthy(ph.Left > 0 and ph.Right == 0, "the lead moves first")
		local _, ph2 = HighReceive.stepFeet(a, b, math.min(1, p.StepSplit + 0.05), "Left", p)
		expect.truthy(ph2.Left == 1 and ph2.Right > 0, "the trail moves last")
		local mid = HighReceive.stepFeet(a, b, p.StepSplit / 2, "Left", p)
		expect.truthy(mid.Left.Y > a.Left.Y + 0.5 * p.StepLift, "a travelling foot lifts")
		expect.truthy(mid.Left.Y <= a.Left.Y + p.StepLift + 1e-5, "<= StepLift")
		local still = HighReceive.stepFeet(a, b, 0.8, "Left", p)
		expect.truthy(math.abs(still.Right.Y - a.Right.Y) < 1e-5, "a foot that doesn't travel doesn't lift")
	end)

	test(
		"T-213 part A row C: the hands layer on T-206's real contacts at 30 / 60 / 144 (live Rigid 0 path)",
		function()
			local contacts = RigidDrive.contacts(fs.readFile, function(t: string): any
				return serde.decode("json", t)
			end)
			expect.truthy(#contacts >= 140, `contacts ({#contacts})`)
			local lines = {}
			local sets: { { [string]: string } } = {}
			local fails = {}
			local receives = 0
			local function check(ok: boolean, what: string)
				if not ok then
					table.insert(fails, what)
				end
			end
			for _, c in contacts do
				if c.kind == "Receive" then
					receives += 1
				end
			end
			for _, fps in FPS do
				local d = drive(contacts, fps, p)
				-- C4 compares the picks at the touch (full weight or not: the partial ones depend on the frame grid)
				local picked: { [string]: string } = table.clone(d.high)
				for label in d.partial do
					picked[label] = "hands"
				end
				for label in d.high do
					picked[label] = "hands"
				end
				table.insert(sets, picked)
				local n, np = 0, 0
				local byV = { pass = 0, dig = 0 }
				for _, v in d.high do
					n += 1
					byV[v] += 1
				end
				local partialLine = {}
				for label, k in d.partial do
					np += 1
					table.insert(partialLine, string.format("%s k %.2f", label, k))
				end
				table.sort(partialLine)
				table.insert(
					lines,
					string.format(
						"%3d fps: %d / %d receives drawn with hands at full weight (pass %d, dig %d), %d picked but not full%s; "
							.. "platform-only %d, bit-identical %d; miss <= %.3f, head >= %.3f; "
							.. "rate excess <= %.2f deg (%s), Root excess <= %.4f; planted-foot slide <= %.4f (%s), ankles off the step <= %.4f (%s); %d edge cells (h > %.1f)%s",
						fps,
						n,
						receives,
						byV.pass,
						byV.dig,
						np,
						if np > 0 then " [" .. table.concat(partialLine, ", ") .. "]" else "",
						d.platformOnly,
						d.identical,
						d.worstMiss,
						d.worstHead,
						d.worstExcess,
						d.excessAt,
						d.worstRootExcess,
						d.worstSkate,
						d.skateAt,
						d.worstPin,
						d.pinAt,
						#d.edges,
						EDGE_H,
						if #d.edges > 0 then ": " .. table.concat(d.edges, "; ") else ""
					)
				)
				for _, s in d.fails do
					table.insert(fails, s)
				end
				-- C1
				check(d.identical == d.platformOnly, `{fps} fps: a platform-only contact was changed`)
				-- C3
				check(d.worstExcess <= 0, `{fps} fps: rate {d.worstExcess} over ({d.excessAt})`)
				check(d.worstRootExcess <= 0, `{fps} fps: Root {d.worstRootExcess} over`)
				expect.truthy(n > 0, `{fps} fps: no high contact drawn with hands`)
				-- C5
				check(d.worstSkate <= SKATE, `{fps} fps: planted foot slides {d.worstSkate} ({d.skateAt})`)
				check(d.worstPin <= 0.02, `{fps} fps: ankle off the step {d.worstPin} ({d.pinAt})`)
				-- C4: the picks follow the contact height
				for label, v in d.high do
					local h = d.heights[label]
					local bar = if v == "dig" then p.HardHandsY else p.HandsY
					expect.truthy(h >= bar - p.Hysteresis - 1e-6, `{label}: {v} at h {h}`)
				end
			end
			-- C4: the same contacts across fps (a contact within one frame of the switch edge may differ: printed)
			local diff = {}
			for label, v in sets[2] do
				if sets[1][label] ~= v or sets[3][label] ~= v then
					table.insert(diff, `{label} (30 {sets[1][label]} / 60 {v} / 144 {sets[3][label]})`)
				end
			end
			for label, v in sets[1] do
				if sets[2][label] == nil then
					table.insert(diff, `{label} (30 {v} / 60 nil)`)
				end
			end
			for label, v in sets[3] do
				if sets[2][label] == nil then
					table.insert(diff, `{label} (144 {v} / 60 nil)`)
				end
			end
			table.insert(
				lines,
				`across fps: {#diff} contacts differ{if #diff > 0
					then " [" .. table.concat(diff, ", ") .. "]"
					else ""}`
			)
			print("  [T-213 C]" .. NL .. "    " .. table.concat(lines, NL .. "    "))
			expect.equal(#fails, 0, NL .. "    " .. table.concat(fails, NL .. "    "))
			expect.truthy(#diff <= 2, "the high contacts differ across fps")
			-- mutants: each alone, on the contacts the hands picked at 60 fps
			local high = {}
			for _, c in contacts do
				if sets[2][c.label] then
					table.insert(high, c)
				end
			end
			local mutLines = {}
			local missed = {}
			for _, m in { "noLatch", "noCap", "noStep" } do
				HighReceive._mutateForTests(m, true)
				local ok, res = pcall(drive, high, 30, p)
				HighReceive._mutateForTests(m, false)
				assert(ok, res)
				local d = res :: Drive
				local caught = d.worstExcess > 0
					or d.worstSkate > SKATE
					or d.worstRootExcess > 0
					or d.worstPin > 0.02
				table.insert(
					mutLines,
					string.format(
						"%s: rate excess %.2f, planted slide %.4f, ankles off the step %.4f, Root excess %.4f -> %s",
						m,
						d.worstExcess,
						d.worstSkate,
						d.worstPin,
						d.worstRootExcess,
						if caught then "caught" else "NOT caught"
					)
				)
				if not caught then
					table.insert(missed, m)
				end
			end
			print("  [T-213 C mutants] " .. table.concat(mutLines, " | "))
			expect.equal(#missed, 0, `mutants not caught: {table.concat(missed, ", ")}`)
		end,
		{ slow = true }
	)
	-- Q-207 item 1: a bot turning while it runs in under a dig, its planned contact moving as it re-plans: the hands' pose
	-- in the root frame moves faster than one capped step, so the whole-pose cap's pose-lerp fallback runs. k keeps its
	-- own rate there (the lerp alone holds the caps), so the blend is full by the touch.
	local function digRunIn(fps: number): (number, number, number, number)
		local dt = 1 / fps
		local plan = 0.46 -- s: the plan starts this long before the contact
		local stance = PoseMath.expand(POSES.Stance)
		local ballAt = Vector3.new(0, 7.1, -0.6) -- ~4.1 over the root at the contact (A-249 (c)'s above-head touches)
		local live: HighReceive.Live? = nil
		local k = 0
		local fallbacks = 0
		local worstExcess, worstRootExcess = -math.huge, -math.huge
		local prevIn: Pose?, prevOut: Pose? = nil, nil
		for i = 0, math.floor(plan / dt) - 1 do
			local t = i * dt
			local a = math.clamp(t / (plan - 0.1), 0, 1) -- arrives 0.1 s before the touch
			local rootCF = CFrame.new(0, 3, 3 * (1 - a)) * CFrame.Angles(0, math.rad(150 * (1 - a)), 0)
			local ball = ballAt + Vector3.new(math.sin(t * 7), 0, math.cos(t * 5))
			local q = table.clone(stance)
			local w = math.sin(t * 9) -- the receive layer's own arming moves the input under the hands
			q.Waist = { pitch = 25 * w, roll = 10 * w }
			q.Root = { offset = Vector3.new(0, -0.4 * a, 0), pitch = 0 }
			local out, nxt
			out, nxt, k = HighReceive.frame(live, {
				pose = q,
				rootCF = rootCF,
				dt = dt,
				w = 1,
				ball = ball,
				v = 100, -- >= DigSpeed: the overhead dig
				tau = plan - t,
				since = nil,
				legs = LEGS,
				grounded = true,
				rig = RIG,
				soft = SOFT,
			}, p)
			live = nxt
			if nxt and nxt.capU and nxt.capU < 0 then
				fallbacks += 1
			end
			if prevIn and prevOut then
				local cap = math.max(HighReceive.Rate * dt, (PoseGuard.maxStep(prevIn, q)))
				worstExcess = math.max(worstExcess, (PoseGuard.maxStep(prevOut, out)) - cap)
				local move = math.max(p.HipStep * dt, (rootOffset(q) - rootOffset(prevIn)).Magnitude)
				worstRootExcess =
					math.max(worstRootExcess, (rootOffset(out) - rootOffset(prevOut)).Magnitude - move)
			end
			prevIn, prevOut = q, out
		end
		return k, fallbacks, worstExcess, worstRootExcess
	end

	test(
		"Q-207 item 1 row D: the cap's fallback keeps k moving (a turning dig run-in, 30 / 60 / 144)",
		function()
			local lines, fails = {}, {}
			local fellBack = 0
			for _, fps in FPS do
				local k, n, ex, rx = digRunIn(fps)
				fellBack += n
				table.insert(
					lines,
					string.format(
						"%d fps: k %.3f at the last frame, %d fallback frames, rate excess %.3f deg, Root excess %.4f",
						fps,
						k,
						n,
						ex,
						rx
					)
				)
				if k < 0.95 then
					table.insert(fails, `{fps} fps: k {k} < 0.95 before the touch`)
				end
				if ex > 1e-3 or rx > 1e-4 then
					table.insert(fails, `{fps} fps: over the caps ({ex} deg, {rx} studs)`)
				end
			end
			HighReceive._mutateForTests("kHold", true)
			local ok, k60 = pcall(digRunIn, 60)
			local _, k144 = pcall(digRunIn, 144)
			HighReceive._mutateForTests("kHold", false)
			assert(ok, k60)
			table.insert(
				lines,
				string.format(
					"mutant kHold (k held at k0 in the fallback): k %.3f at 60, %.3f at 144",
					k60,
					k144
				)
			)
			print("  [Q-207 D]" .. NL .. "    " .. table.concat(lines, NL .. "    "))
			expect.truthy(fellBack > 0, "the row never reached the fallback")
			expect.equal(#fails, 0, NL .. "    " .. table.concat(fails, NL .. "    "))
			expect.truthy(math.min(k60, k144) < 0.95, "mutant kHold not caught")
		end
	)
end
