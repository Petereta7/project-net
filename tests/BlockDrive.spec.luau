--!strict
-- T-210 part A item 3, the block (technique-audit/set_block.md §6.2 rows 3 / 5 / 8, T-186 part C's BlockMotion): the
-- block's drawn body as BodyAnimator.blockHold / blockTouchShot wire it. Client pose only: no hitbox, ball, touch time or
-- sim input. FK on the T062 rig (tests/RigFK). Rows:
--   1. the live wrist height overWeight reads (root Y + BlockMotion.wristAboveRoot, ArmReach's FK) is RigFK's standing
--      Block-hold wrist height (tests/BlockPass's lift) within 0.02.
--   2. stepPress: follows pressWeight's linear ramp exactly when the prediction comes >= Lead / MaxRate early; a touch
--      before the predicted contact (pressWeight jumps to 1) rises <= MaxRate x dt / Lead a frame (no pop); a lost
--      prediction falls <= dt / Release a frame; no overshoot; lead / release 0 = at once.
--   3. whole block jumps (tap / full / running full) at 30 / 60 / 144, the contact at the apex and 0.04 s early (the touch
--      fires at the hitbox edge): the press x over is full on the touch when the prediction is >= Lead / MaxRate old,
--      stays full after the touch to the over weight's own withdrawal, every joint (hold + press + the touch's
--      BlockRecoil / BlockSoft additive) <= 720 deg/s, PoseGuard clean on every frame.
--   4. the hit-stop on the touch frame: HitStop.stopAt is 0 for BlockRecoil / BlockSoft (Anim.HitStop.AtTouch) and the
--      key for everything else (BlockPress 0.06, Spike's); BlockRecoil holds; a 0-stop writes the touch frame itself,
--      where the additive is still zero (the held frame = the pressed block).
--   5. ArmReach's touch modes: BlockRecoil / BlockSoft hold the Block reach like BlockPress.
--   6. the wiring (source rows): blockHold on the hold's target before the switch blend, the Block-mode prediction feeds
--      blockTc, the three block touches go through blockTouchShot, the gate, the checkpoint fields, Tune keys; R-227's ease.
--   7. the block's arms hold the pressed point through the touch (ArmReach.hitPoint; no elbow fold).
--   8. R-227: the AtTouch hit-stop's release catches up at <= 720 deg/s (HitStop.limitJoint via JointWriter's cap).
-- Mutations (each seen failing, then reverted; hand-run 2026-12-07): see STATUS-A's T-210 part A slice 2 entry.

local ArmReach = require("../src/shared/ArmReach")
local BallSim = require("../src/shared/BallSim")
local BlockMotion = require("../src/shared/BlockMotion")
local Config = require("../src/shared/Config") :: any
local Court = require("../src/shared/Court")
local FlightSim = require("./FlightSim")
local HitStop = require("../src/shared/HitStop")
local JointWriter = require("../src/shared/JointWriter")
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local RigFK = require("./RigFK")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")
local fs = require("@lune/fs")

type Pose = PoseMath.Pose

local ANIM = Config.Anim
local POSES = ANIM.Poses
local SHOTS = ANIM.OneShots
local FPS_SET = { 30, 60, 144 }
local RATE_BAR = 720 -- T-214 / A-229 / A-230: 12 deg a 60 fps frame, as a rate at every fps
local LEAD = ANIM.Reach.Lead
local RELEASE = ANIM.Reach.Release
local MAX_RATE = ANIM.ContactSnap.MaxRate

local function fmt(x: number): string
	return string.format("%.3f", x)
end

local function expand(name: string): Pose
	return PoseMath.expand(POSES[name])
end

local BLOCK = expand("Block")
local WAYPOINT = expand("BlockTakeoff")
local PRESS = expand("BlockPress")

local function wristStanding(): number
	local rig = RigFK.fk(BLOCK)
	return (rig.RightHand.cf.Position.Y + rig.LeftHand.cf.Position.Y) / 2
end

-- Root heights (feet on Y 0) through a float jump to apex `height` at `fps` (tests/BlockPass's sampler).
local function rootHeights(height: number, fps: number): { number }
	local vys = FlightSim.vyFrames(height)
	local ys = { 0 }
	for i, vy in vys do
		ys[i + 1] = ys[i] + vy / 60
	end
	local out = {}
	local n = math.floor(#vys / 60 * fps)
	for i = 0, n do
		local x = i / fps * 60
		local a = math.floor(x)
		local u = x - a
		local ya = ys[a + 1] or 0
		local yb = ys[a + 2] or ya
		out[i + 1] = math.max(ya + (yb - ya) * u, 0)
	end
	return out
end

local function sampleShot(def: any, t: number): Pose
	local keys: { PoseMath.Key } = {}
	for i, k in def.Keys do
		keys[i] = { t = k.t, pose = if k.pose == "@zero" then {} else expand(k.pose), easing = k.Easing }
	end
	return PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, def.Slerp)
end

export type Frame = { t: number, over: number, press: number, pose: Pose, touched: boolean }

-- A block jump as blockHold / blockTouchShot draw it: the root's height -> the live wrist height (root Y +
-- wristAboveRoot) -> stepOver; ArmReach's prediction (the contact at `tc`) seen from `seen` s before it, one frame
-- late (armReach runs after the hold, blockHold reads it next frame); the touch at `touch` (s) sets touched and plays
-- `shot` (additive, from the touch frame). `noTouched` / `noCap` = mutants of the wiring for the mutation rows.
local function blockJump(
	height: number,
	fps: number,
	tc: number,
	touch: number,
	shot: string,
	seen: number?
): { Frame }
	local dt = 1 / fps
	local ys = rootHeights(height, fps)
	local rootStand = RigFK.rootCFrame().Position.Y
	local up = BlockMotion.wristAboveRoot(BLOCK, ArmReach.T062)
	local top = Court.netTopY()
	local p = ANIM.BlockOver
	local over, press, touched = 0, 0, false
	local tcSeen: number? = nil -- blockTc as blockHold reads it (last frame's prediction)
	local touchAt: number? = nil
	local out: { Frame } = {}
	for i, y in ys do
		local t = (i - 1) * dt
		if not touched and t >= touch then
			touched, touchAt = true, t
		end
		over = BlockMotion.stepOver(over, BlockMotion.overWeight(rootStand + y + up, top, p), dt, p.Rate)
		press = BlockMotion.stepPress(
			press,
			BlockMotion.pressWeight(if tcSeen then tcSeen - t else nil, LEAD, touched),
			dt,
			LEAD,
			MAX_RATE,
			RELEASE
		)
		local pose = PoseMath.add(BlockMotion.holdPose(WAYPOINT, BLOCK, over), PRESS, press * over)
		if touchAt then
			local def = SHOTS[shot]
			local e = t - touchAt
			if e <= def.Duration then
				pose = PoseMath.add(pose, sampleShot(def, e), 1)
			end
		end
		out[i] = { t = t, over = over, press = press, pose = pose, touched = touched }
		-- armReach after the hold: the Block mode's prediction this frame (within Lead of the contact, from `seen`)
		local toC = tc - t
		tcSeen = if toC <= math.min(seen or LEAD, LEAD) and toC > -0.5 and not touched then tc else nil
	end
	return out
end

-- T-210 part A row 7 / R-227 row 8: a block touch replayed through ArmReach as BodyAnimator.armReach drives it (Block
-- hold, a spike-speed ball, the prediction's reach before the touch, the touch's post-weight after); the drawn ball on the
-- touch's first frame on its path (touchD 0) or re-drawn touchD studs from the shoulders' midpoint. Returns the drawn
-- arm poses (no hit-stop) to `after` frames past k (13), the touch frame k and the reach weight on it.
local function reachReplay(fps: number, touchD: number, after: number?): ({ Pose }, number?, number)
	local dt = 1 / fps
	local rig = ArmReach.T062
	local reach = ANIM.Reach
	local radius = Config.Ball.Diameter / 2
	local g = (BallSim.feelFor(nil))
	local rootCF = RigFK.rootCFrame()
	local pose = BLOCK
	local t = ArmReach.torsoFrame(rootCF, pose, rig)
	local mid = (ArmReach.shoulderPos("Left", t, rig, pose) + ArmReach.shoulderPos("Right", t, rig, pose)) / 2
	local spheres = ArmReach.reachSpheres("Block", t, pose, rig, reach.Soft, radius, reach.Slack)
	-- a spike from 9 ahead and 4 up through 1.2 above the shoulders' midpoint at ~50 studs/s
	local aim = mid + Vector3.new(0, 1.2, 0)
	local p0 = mid + t.LookVector * 9 + Vector3.new(0, 4, 0)
	local T = (aim - p0).Magnitude / 50
	local v0 = (aim - p0) / T + Vector3.new(0, 0.5 * g * T, 0)
	local function ballAt(s: number): Vector3
		return p0 + v0 * s - Vector3.new(0, 0.5 * g * s * s, 0)
	end
	local w, lastMode, lastBall = 0, nil :: ArmReach.Mode?, nil :: Vector3?
	local solve: { [string]: { number } } = {}
	local frames: { Pose } = {}
	local k: number? = nil
	local hitPos: Vector3? = nil
	local w0 = 0
	local entered = false
	local i = 0
	while i < fps * 2 do
		local s = i * dt
		local ball = ballAt(s)
		local vel = v0 - Vector3.new(0, g * s, 0)
		local target: Vector3? = nil
		if k == nil then
			-- the touch fires on the frame after the ball enters a reach sphere (the hitbox edge); the drawn
			-- ball on the touch's first frame: on its path (touchD 0), or re-drawn touchD from the shoulders'
			-- midpoint on the same line (the echo's contact point: Studio 1.4)
			local inside = (ball - spheres[1].center).Magnitude <= spheres[1].radius
				or (ball - spheres[2].center).Magnitude <= spheres[2].radius
			if inside and lastBall and entered then
				k = #frames -- the touch frame: the last drawn before the touch's first frame
				w0 = w
				local drawn = if touchD == 0 then ball else mid + (ball - mid).Unit * touchD
				hitPos = ArmReach.hitPoint("Block", lastMode, lastBall, w, drawn)
			else
				entered = entered or inside
				local tau, at = ArmReach.preContact(
					ball,
					vel,
					g,
					spheres,
					mid,
					reach.PredictRadius,
					reach.Lead,
					reach.PredictSteps
				)
				local want = if tau and at then ArmReach.preWeight(tau, reach.Lead) else 0
				if tau and at then
					lastMode, lastBall = "Block", at
				end
				w = ArmReach.stepWeight(w, want, dt, reach.Release)
				target = lastBall
			end
		end
		if k then
			local since = (#frames - k) * dt
			w = ArmReach.postWeight(w0, since, reach.Release)
			target = hitPos
		end
		local out = pose
		if target and w > 1e-3 then
			local targets = ArmReach.targets("Block", target, t, (reach.Offsets :: any).Block)
			for _, side in ArmReach.Arms.Block do
				local a, b, y, e = ArmReach.solve(side, t, pose, targets[side], rig, reach.Soft, solve[side])
				solve[side] = { a, b, y, e }
				out = ArmReach.apply(out, side, a, b, y, e, w)
			end
		end
		table.insert(frames, out)
		if k and #frames >= k + (after or 13) then
			break
		end
		i += 1
	end
	return frames, k, w0
end

local function apexTime(height: number, fps: number): number
	local ys = rootHeights(height, fps)
	local best, bi = -1, 1
	for i, y in ys do
		if y > best then
			best, bi = y, i
		end
	end
	return (bi - 1) / fps
end

return function(test)
	test("T-210 part A row 1: the live wrist height is the Block hold's FK wrist height", function()
		local up = BlockMotion.wristAboveRoot(BLOCK, ArmReach.T062)
		local live = RigFK.rootCFrame().Position.Y + up
		local ref = wristStanding()
		print(`    [BlockDrive] wrist above root {fmt(up)}: standing {fmt(live)} vs RigFK {fmt(ref)}`)
		expect.truthy(
			math.abs(live - ref) <= 0.02,
			`standing wrist {fmt(live)} vs RigFK {fmt(ref)} (<= 0.02)`
		)
		-- the hold's own wrists, not the way-point's (the drawn wrists depend on the weight)
		local wp = BlockMotion.wristAboveRoot(WAYPOINT, ArmReach.T062)
		expect.truthy(up - wp > 0.05, `Block hands {fmt(up - wp)} above the way-point's (0.09)`)
	end)

	test("T-210 part A row 2: stepPress follows the ramp, caps a touch's jump, releases linearly", function()
		for _, fps in FPS_SET do
			local dt = 1 / fps
			local cap = MAX_RATE * dt / LEAD
			-- a prediction seen a full Lead early: the drawn press is pressWeight exactly
			local d = 0
			for k = -3, math.ceil(LEAD * fps) + 3 do
				local want = BlockMotion.pressWeight(LEAD - k * dt, LEAD, false)
				d = BlockMotion.stepPress(d, want, dt, LEAD, MAX_RATE, RELEASE)
				expect.near(d, want, 1e-12, `{fps} fps ramp frame {k}`)
			end
			expect.equal(d, 1, `{fps} fps: full at the contact`)
			-- a touch before the predicted contact: pressWeight 1 at once, the drawn press <= cap a frame
			for _, from in { 0, 0.3, 0.6 } do
				local x, n = from, 0
				while x < 1 do
					local nx = BlockMotion.stepPress(x, 1, dt, LEAD, MAX_RATE, RELEASE)
					expect.truthy(
						nx - x <= cap + 1e-12,
						`{fps} fps from {from}: step {fmt(nx - x)} <= {fmt(cap)}`
					)
					x, n = nx, n + 1
					expect.truthy(n < 1000, "terminates")
				end
				expect.equal(x, 1, `{fps} fps from {from}: no overshoot`)
				expect.truthy(n <= math.ceil((1 - from) / cap - 1e-9), `{fps} fps from {from}: {n} frames`)
			end
			-- a lost prediction: down linearly over Release
			local y, m = 1, 0
			while y > 0 do
				local ny = BlockMotion.stepPress(y, 0, dt, LEAD, MAX_RATE, RELEASE)
				expect.truthy(y - ny <= dt / RELEASE + 1e-12, `{fps} fps release step`)
				y, m = ny, m + 1
			end
			expect.truthy(m == math.ceil(RELEASE * fps - 1e-9), `{fps} fps: released in {m} frames`)
		end
		expect.equal(BlockMotion.stepPress(0, 1, 1 / 60, 0, MAX_RATE, RELEASE), 1, "lead 0 = at once")
		expect.equal(BlockMotion.stepPress(1, 0, 1 / 60, LEAD, MAX_RATE, 0), 0, "release 0 = at once")
		expect.equal(BlockMotion.stepPress(0.5, 0.5, 1 / 60, LEAD, MAX_RATE, RELEASE), 0.5, "steady")
		expect.equal(BlockMotion.stepPress(0.2, 7, 1, LEAD, MAX_RATE, RELEASE), 1, "want clamped")
	end)

	test(
		"T-210 part A row 3: block jumps: pressed on the touch, held after, <= 720 deg/s, PoseGuard clean",
		function()
			local j = Config.Jump
			local worstAll = 0
			for _, h in { j.MinHeight, j.MaxHeight, j.RunMaxHeight } do
				for _, fps in FPS_SET do
					local apex = apexTime(h, fps)
					for _, case in
						{
							{ name = "on time", touch = apex, shot = "BlockRecoil" },
							{ name = "early 0.04", touch = apex - 0.04, shot = "BlockRecoil" },
							{ name = "soft", touch = apex, shot = "BlockSoft" },
						}
					do
						local frames = blockJump(h, fps, apex, case.touch, case.shot)
						local tag = `h {h} {fps} fps {case.name}`
						local worst, at, ti = 0, "", nil
						for i, f in frames do
							if f.touched and ti == nil then
								ti = i
							end
							if i > 1 then
								local s, name = PoseGuard.maxStep(frames[i - 1].pose, f.pose)
								if s > worst then
									worst, at = s, name
								end
							end
						end
						assert(ti, "touched")
						local onTouch = frames[ti]
						worstAll = math.max(worstAll, worst * fps)
						-- on time: full press on the touch frame (seen a full Lead early); early: the ramp's share
						if case.name ~= "early 0.04" then
							expect.truthy(
								onTouch.press >= 0.999,
								`{tag}: press {fmt(onTouch.press)} on the touch`
							)
						else
							expect.truthy(
								onTouch.press >= 0.5,
								`{tag}: press {fmt(onTouch.press)} on an early touch (>= 0.5)`
							)
						end
						expect.truthy(onTouch.over >= 0.999, `{tag}: over {fmt(onTouch.over)} on the touch`)
						-- after the touch the press stays (only the over weight withdraws it)
						local full = false
						for i = ti, #frames do
							local f = frames[i]
							full = full or f.press >= 1
							if full then
								expect.equal(f.press, 1, `{tag}: press held at frame {i}`)
							end
						end
						expect.truthy(full, `{tag}: press reaches full after the touch`)
						expect.truthy(
							worst * fps <= RATE_BAR + 1e-6,
							`{tag}: {fmt(worst * fps)} deg/s ({at}) <= 720`
						)
						for i, f in frames do
							if i % 3 == 1 or i == ti then
								local fails = PoseGuard.check(RigFK.fk(f.pose) :: any)
								expect.equal(#fails, 0, `{tag}: PoseGuard frame {i} {fails[1] or ""}`)
							end
						end
					end
				end
			end
			print(`    [BlockDrive] worst joint rate over every jump {fmt(worstAll)} deg/s`)
			-- a prediction seen only 0.05 s out still starts the ramp (no pop: pressWeight 0.5 -> capped steps)
			for _, fps in FPS_SET do
				local apex = apexTime(Config.Jump.MaxHeight, fps)
				local frames = blockJump(Config.Jump.MaxHeight, fps, apex, apex, "BlockRecoil", 0.05)
				for i = 2, #frames do
					expect.truthy(
						frames[i].press - frames[i - 1].press <= MAX_RATE / (LEAD * fps) + 1e-9,
						`{fps} fps late sight: press step at {i}`
					)
				end
			end
		end
	)

	test("T-210 part A row 4: the block touch's hit-stop holds on the touch frame", function()
		expect.equal(HitStop.stopAt("BlockRecoil", SHOTS.BlockRecoil), 0, "BlockRecoil at 0")
		expect.equal(HitStop.stopAt("BlockSoft", SHOTS.BlockSoft), 0, "BlockSoft at 0")
		expect.equal(
			HitStop.stopAt("BlockPress", SHOTS.BlockPress),
			HitStop.contactAt(SHOTS.BlockPress),
			"BlockPress at its key"
		)
		expect.near(HitStop.stopAt("BlockPress", SHOTS.BlockPress), 0.06, 1e-12, "BlockPress 0.06")
		expect.equal(HitStop.stopAt("Spike", SHOTS.Spike), HitStop.contactAt(SHOTS.Spike), "Spike unchanged")
		expect.truthy(HitStop.holdsOn("BlockRecoil"), "BlockRecoil holds")
		expect.truthy(not HitStop.holdsOn("BlockSoft"), "BlockSoft: only by the touch's frames (T-188)")
		local stop = HitStop.new(0, 3) :: HitStop.Stop
		expect.equal(HitStop.frame(stop, 0, 1, true), "write", "the touch frame is written")
		expect.equal(HitStop.frame(stop, 1 / 60, 1, true), "hold", "then held")
		expect.equal(HitStop.warp(1 / 60, stop, 1), 0, "the shot clock stands at the touch")
		for _, name in { "BlockRecoil", "BlockSoft" } do
			local zero = sampleShot(SHOTS[name], 0)
			local d = PoseGuard.maxStep({}, zero)
			expect.truthy(d <= 1e-9, `{name} is zero on the touch frame ({fmt(d)})`)
		end
	end)

	test("T-210 part A row 5: the touch shots hold the Block reach", function()
		expect.equal(ArmReach.modeForShot("BlockRecoil"), "Block", "BlockRecoil")
		expect.equal(ArmReach.modeForShot("BlockSoft"), "Block", "BlockSoft")
		expect.equal(ArmReach.modeForShot("BlockPress"), "Block", "BlockPress (BlockDrive 0)")
		expect.equal(BlockMotion.contactShot(false), "BlockRecoil", "stuff")
		expect.equal(BlockMotion.contactShot(true), "BlockSoft", "soft")
	end)

	-- T-210 part A row 7 (Studio 784bba17: the elbows folded 35-60 deg in one or two frames after every block touch): a
	-- block touch replayed through ArmReach as BodyAnimator.armReach drives it (Block hold, a spike-speed ball, the
	-- prediction's reach before the touch, the touch's post-weight after), the drawn ball's centre on the first frame after
	-- the touch on its path / re-drawn 3.0 / 2.0 / 1.4 studs from the shoulders' midpoint (Studio: 1.4). Every arm joint
	-- <= 720 deg/s from the touch frame k to k + 12 at 30 / 60 / 144, and the frame after the touch (the AtTouch hit-stop's
	-- held frame) within 1 deg of the touch frame's pose.
	test(
		"T-210 part A row 7: the block's arms hold the pressed point through the touch (no elbow fold)",
		function()
			local pA, pB = Vector3.new(1, 2, 3), Vector3.new(4, 5, 6)
			expect.equal(
				ArmReach.hitPoint("Block", "Block", pA, 0.5, pB),
				pA,
				"a block keeps its reach point"
			)
			expect.equal(ArmReach.hitPoint("Block", "Block", pA, 0, pB), pB, "no live reach: the drawn ball")
			expect.equal(
				ArmReach.hitPoint("Block", "Set", pA, 1, pB),
				pB,
				"another mode's reach: the drawn ball"
			)
			expect.equal(ArmReach.hitPoint("Set", "Set", pA, 1, pB), pB, "a set: the drawn ball (T-161)")
			expect.equal(
				ArmReach.hitPoint("Spike", "Spike", pA, 1, nil),
				pA,
				"no drawn ball: the reach point"
			)
			local function armStep(a: Pose, b: Pose): number
				local worst = 0
				for _, j in { "RightShoulder", "LeftShoulder", "RightElbow", "LeftElbow" } do
					local d = PoseGuard.maxStep({ [j] = a[j] } :: any, { [j] = b[j] } :: any)
					worst = math.max(worst, d)
				end
				return worst
			end
			for _, fps in FPS_SET do
				for _, touchD in { 0, 3.0, 2.0, 1.4 } do
					local frames, k, w0 = reachReplay(fps, touchD)
					expect.truthy(k ~= nil, `{fps} fps d {touchD}: the ball reaches the touch`)
					local kk = k :: number
					local worst, at = 0, 0
					for f = kk + 1, kk + 12 do
						local r = armStep(frames[f], frames[f + 1]) * fps
						if r > worst then
							worst, at = r, f - kk
						end
					end
					local hold = armStep(frames[kk], frames[kk + 1])
					print(
						`[BlockDrive row 7] {fps} fps touch d {touchD}: w0 {fmt(w0)} arm peak {fmt(worst)} deg/s at k+{at}, k -> k+1 {fmt(
							hold
						)} deg`
					)
					expect.truthy(
						worst <= RATE_BAR + 1e-6,
						`{fps} fps d {touchD}: arms {fmt(worst)} deg/s <= 720`
					)
					expect.truthy(
						hold <= 1, -- the hit-stop holds the pressed pose (fixed: <= 0.08; the drawn-ball target: 18-28)
						`{fps} fps d {touchD}: the held frame {fmt(hold)} deg from the touch frame`
					)
				end
			end
		end
	)

	-- R-227 row 8 (Studio 4d6d5e2: the hit-stop's release frame stepped the right shoulder 23 deg = 1322 deg/s): row 7's
	-- block touch with the AtTouch hit-stop on top, drawn through JointWriter (fake joints) as BodyAnimator draws it: the
	-- touch frame k written, held for Anim.HitStopFrames, the additive BlockRecoil / BlockSoft on the warped shot clock, the
	-- reach's let-go on real time underneath; from the first held frame on, every write carries the ReleaseRate cap until
	-- no joint is held back. Every joint from k to the end <= 720 deg/s (the release frame and the next 6 printed) at 30 /
	-- 60 / 144, the drawn body back on the live pose before the end, and the instant catch-up (the mutant) over 720.
	test("R-227 row 8: the AtTouch hit-stop's release catches up at <= 720 deg/s", function()
		-- limitJoint: under the cap the live transform as is; over it, turned exactly the cap, the live position kept
		local from = CFrame.new(1, 2, 3)
		local near = CFrame.new(4, 5, 6) * CFrame.Angles(0, math.rad(5), 0)
		local cf, held = HitStop.limitJoint(from, near, math.rad(10))
		expect.equal(cf, near, "under the cap: live")
		expect.truthy(not held, "under the cap: not held")
		local far = CFrame.new(4, 5, 6) * CFrame.Angles(math.rad(40), 0, 0)
		cf, held = HitStop.limitJoint(from, far, math.rad(10))
		local _, turned = from:ToObjectSpace(cf):ToAxisAngle()
		expect.near(math.deg(turned), 10, 1e-4, "over the cap: turned the cap")
		expect.truthy((cf.Position - far.Position).Magnitude < 1e-9, "the live position")
		expect.truthy(held, "over the cap: held")
		expect.near(math.deg(HitStop.releaseStep(1 / 60)), 12, 1e-9, "12 deg a 60 fps frame")
		expect.near(math.deg(HitStop.releaseStep(1 / 30)), 24, 1e-9, "the same rate at 30")
		expect.truthy(
			HitStop.atTouch("BlockRecoil") and HitStop.atTouch("BlockSoft"),
			"the block touches ease"
		)
		expect.truthy(
			not HitStop.atTouch("Spike") and not HitStop.atTouch("BlockPress"),
			"the keyed holds don't"
		)

		local frames = Config.Anim.HitStopFrames
		local function run(fps: number, touchD: number, shot: string): (number, number, number, number)
			local dt = 1 / fps
			local live, k0 = reachReplay(fps, touchD, math.ceil(fps * 0.4))
			local k = k0 :: number
			local joints: { [string]: any } = {}
			for _, name in PoseMath.Joints do
				joints[name] = { Transform = CFrame.identity, Parent = true }
			end
			local st = { joints = joints, written = {}, animBase = {} }
			local stop = HitStop.new(0, frames) :: HitStop.Stop
			local ease = false
			local drawn: { { [string]: CFrame } } = {}
			local release: number? = nil
			local easeFrames = 0
			local lastLive: { [string]: CFrame } = {}
			for f, armPose in live do
				local pose = armPose
				local hold = false
				if f >= k then
					local e = (f - k) * dt
					local action = HitStop.frame(stop, e, 1, true)
					hold = action == "hold"
					local clock = HitStop.warp(e, stop, 1)
					if clock <= SHOTS[shot].Duration then
						pose = PoseMath.add(pose, sampleShot(SHOTS[shot], clock), 1)
					end
				end
				if hold then
					ease = true -- holdJoints: the joints keep last frame's write
				else
					if ease and release == nil then
						release = f
					end
					local capped = JointWriter.writeJoints(st :: any, {
						pose = pose,
						w = 1,
						legW = 1,
						cap = if ease then HitStop.releaseStep(dt) else nil,
					}, 1e-3)
					if ease then
						easeFrames += 1
					end
					if not capped then
						ease = false
					end
				end
				local snap: { [string]: CFrame } = {}
				for name, cfw in st.written do
					snap[name] = cfw
				end
				drawn[f] = snap
				for _, name in PoseMath.Joints do
					lastLive[name] = PoseMath.toCFrame(name, pose[name] or {})
				end
			end
			assert(release, "the hold releases")
			local r = release :: number
			local worst, atRelease = 0, 0
			for f = k + 1, #drawn do
				for name, cfw in drawn[f] do
					local prev = drawn[f - 1][name]
					if prev then
						local _, a = prev:ToObjectSpace(cfw):ToAxisAngle()
						local rate = math.deg(a) * fps
						worst = math.max(worst, rate)
						if f >= r and f <= r + 6 then
							atRelease = math.max(atRelease, rate)
						end
					end
				end
			end
			local off = 0
			for name, cfw in drawn[#drawn] do
				local _, a = lastLive[name]:ToObjectSpace(cfw):ToAxisAngle()
				off = math.max(off, math.deg(a))
			end
			return worst, atRelease, off, easeFrames
		end

		local instantWorst = 0
		for _, shot in { "BlockRecoil", "BlockSoft" } do
			for _, fps in FPS_SET do
				for _, touchD in { 0, 1.4 } do
					local tag = `{shot} {fps} fps d {touchD}`
					local worst, atRelease, off, easeFrames = run(fps, touchD, shot)
					local was = HitStop._instantReleaseForTests(true)
					local iw, iRel = run(fps, touchD, shot)
					HitStop._instantReleaseForTests(was)
					instantWorst = math.max(instantWorst, iRel)
					print(
						`[BlockDrive row 8] {tag}: release +0..+6 {fmt(atRelease)} deg/s (instant {fmt(iRel)}), k..end {fmt(
							worst
						)} (instant {fmt(iw)}), eased {easeFrames} frames, off the live pose {fmt(off)} deg at the end`
					)
					expect.truthy(worst <= RATE_BAR + 0.01, `{tag}: {fmt(worst)} deg/s <= 720`) -- float noise of the slerp: 720.002
					expect.truthy(off <= 0.01, `{tag}: back on the live pose ({fmt(off)} deg)`)
				end
			end
		end
		-- the mutant: the old one-frame catch-up breaks the bar
		expect.truthy(instantWorst > RATE_BAR, `instant catch-up {fmt(instantWorst)} deg/s > 720`)
	end)

	test(
		"T-210 part A row 6: the wiring (blockHold, the prediction, the touches, checkpoint, Tune)",
		function()
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			local function has(needle: string, what: string)
				expect.truthy(string.find(src, needle, 1, true) ~= nil, what)
			end
			local hold = string.find(src, "target = blockHold(st, name, target, now, dt)", 1, true)
			local blend =
				string.find(src, "local hold = lerpLayer(st.holdFrom, target, k, st.holdMemo)", 1, true)
			expect.truthy(hold and blend and hold < blend, "blockHold on the target before the switch blend")
			has('if name ~= "Block" or not (Tune.get("Anim.BlockDrive") >= 0.5) then', "the gate + reset")
			has(
				"local BLOCK_WRIST_UP = BlockMotion.wristAboveRoot(POSES.Block, ArmReach.T062)",
				"wrist height"
			)
			has("local wristY = st.source:rootCFrame().Position.Y + BLOCK_WRIST_UP", "live wrist = root + FK")
			has('elseif mode == "Block" then\n\t\t\t-- T-210 part A', "the Block mode's prediction")
			has("st.blockTc = if setTau then now + setTau else nil", "blockTc")
			has(
				"hit.pos = ArmReach.hitPoint(hit.mode, st.reachMode, st.reachBall, st.reachW, ballPos)",
				"row 7: the touch holds the pressed point"
			)
			has("pose = PoseMath.add(pose, POSES.BlockPress, st.blockPress * st.blockOver)", "press x over")
			has('blockTouchShot(ownState, outcome == "soft")', "own resolved block")
			has(
				'startOneShot(st, blockTouchShot(st, outcome == "soft"), nil, nil, blockerFrames)',
				"remote block"
			)
			has("name = blockTouchShot(st, false)", "own PoseEvent block")
			has(
				'if name == "BlockPress" or name == "BlockRecoil" or name == "BlockSoft" then',
				"R-061 dedupe"
			)
			has("HitStop.stopAt(shot.name, shot.def, fastSpeeds(shot.def))", "newStop uses stopAt")
			has("st.stopEase = heldAtTouch or st.stopEase", "R-227: an AtTouch hold arms the ease")
			has("cap = if st.stopEase then HitStop.releaseStep(dt) else nil,", "R-227: the capped write")
			has("if not easing then\n\t\tst.stopEase = nil", "R-227: the ease ends when caught up")
			has('\t"stopEase", -- R-227', "R-227: checkpoint stopEase")
			for _, f in { "blockOver", "blockPress", "blockTc", "blockTouched" } do
				has(`\t"{f}",`, `checkpoint {f}`)
			end
			expect.equal(ANIM.BlockDrive, 1, "Anim.BlockDrive on")
			local found = false
			for _, e in TuneList.Entries do
				if type(e) == "table" and e.path == "Anim.BlockDrive" then
					found = true
					expect.equal(e.min, 0, "min")
					expect.equal(e.max, 1, "max")
				end
			end
			expect.truthy(found, "Anim.BlockDrive is listed")
			for _, n in { "BlockRecoil", "BlockSoft" } do
				expect.truthy(TuneList.defaultOf(`Anim.OneShots.{n}.Duration`) ~= nil, `{n} Duration listed`)
			end
		end
	)
end
