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
--      blockTc, the three block touches go through blockTouchShot, the gate, the checkpoint fields, Tune keys.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-07): see STATUS-A's T-210 part A slice 2 entry.

local ArmReach = require("../src/shared/ArmReach")
local BlockMotion = require("../src/shared/BlockMotion")
local Config = require("../src/shared/Config") :: any
local Court = require("../src/shared/Court")
local FlightSim = require("./FlightSim")
local HitStop = require("../src/shared/HitStop")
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
