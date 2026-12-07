--!strict
-- T-186 part C slice 1: the block's drawn body (docs/research/library/ANIM_DEFENSE_ATHLETIC.md §2 with
-- technique-audit/set_block.md §6.2 rows 1 / 3 / 4 / 5 / 6 / 7 / 8 and T-210 item 3). FK on the T062 rig (tests/RigFK,
-- root at the origin facing -Z, feet on Y 0); client pose only (no hitbox, ball, touch time, lean or jump change). Rows:
--   1. BlockMotion.readyHold: off the net T-044 exactly; at the net the BlockReady arms keep Anim.BlockReadyArmFloor at
--      any speed, and at 16 studs/s the hands stay >= shoulder height over a still arm (the Pass of §2); floor 0 = T-044;
--   2. the height key: overWeight is a smoothstep (0 / 1 at Lo / Hi, flat ends, monotone), stepOver moves <= Rate x dt,
--      holdPose blends only the arms (the pike stays), 0 = the way-point's arms, 1 = the Block hold;
--   3. whole block jumps (tap / full / running full, tests/FlightSim's float jump) at 30 / 60 / 144: the arms reach the
--      full hold by the apex, every arm joint <= 720 deg/s (T-214; A-230: 12 deg a 60 fps frame, so 720 / fps a frame),
--      the arms stay over while the wrists are above the tape + Hi and are on the way back (hands lower than at the apex) by touchdown. §2's "lower at f+20" Pass is
--      replaced by set_block.md §6.2 row 8 (hold until they fall to the tape): a full jump is still above it at f+20;
--   4. the bent way-point (BlockTakeoff): hands ~2.4 apart (audit 2.26), elbows bent, and the hands never closer than 0.8 ahead of
--      the root through the take-off shot from BlockReady into the hold (set_block.md §6.2 row 3);
--   5. the press before the touch: pressWeight at -3 .. +3 frames around the lead start and the contact (30 / 60 / 144),
--      held once touched; the pressed hands >= 0.3 further ahead and the arm line >= 10 deg further over; <= 720 deg/s;
--   6. on the touch: BlockRecoil = -0.25 x BlockPress exactly, BlockSoft tips the slab back, both shots start and end at
--      zero and move <= 720 deg/s at 30 / 60 / 144 at any frame phase; contactShot picks them;
--   7. the lean's star: the leading hand moves further toward the lean, mirrored for the other side, {} upright;
--   8. every changed key passes T-214's PoseGuard.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-07): see the STATUS-C entry for T-186 part C slice 1.

local BlockMotion = require("../src/shared/BlockMotion")
local Config = require("../src/shared/Config") :: any
local Court = require("../src/shared/Court")
local FlightSim = require("./FlightSim")
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local RigFK = require("./RigFK")
local TouchMath = require("../src/shared/TouchMath")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

type Pose = PoseMath.Pose

local ANIM = Config.Anim
local POSES = ANIM.Poses
local SHOTS = ANIM.OneShots
local FPS_SET = { 30, 60, 144 }
local RATE_BAR = 720 -- T-214 / A-229 / A-230: the 12-deg guard as a rate, 12 deg a 60 fps frame = 720 deg/s at every fps
local function stepBar(fps: number): number
	return RATE_BAR / fps
end

local function fmt(x: number): string
	return string.format("%.3f", x)
end

local function expand(name: string): Pose
	return PoseMath.expand(POSES[name])
end

local UPPER = { Waist = true, Neck = true }
for _, n in BlockMotion.ArmJoints do
	UPPER[n] = true
end

-- BlockReady drawn at upper-body weight w (A-154: Root and the legs stay at 1) over a still arm (the run's own arms are
-- Roblox's; a still arm is the base the floor has to beat).
local function readyAt(w: number): Pose
	local br = expand("BlockReady")
	local out: Pose = {}
	for n, jp in br do
		out[n] = if UPPER[n] then PoseMath.lerpPose({}, { [n] = jp }, w)[n] else jp
	end
	return out
end

local function handsAboveShoulders(pose: Pose): number
	local rig, j = RigFK.fk(pose)
	return math.min(
		rig.RightHand.cf.Position.Y - j.RightShoulder.Y,
		rig.LeftHand.cf.Position.Y - j.LeftShoulder.Y
	)
end

local function handInfo(pose: Pose, rootPre: CFrame?): (number, number, number, Vector3, Vector3)
	local rig, j = RigFK.fk(pose, nil, nil, nil, rootPre)
	local l, r = rig.LeftHand.cf.Position, rig.RightHand.cf.Position
	local d = r - j.RightShoulder
	local line = math.deg(math.atan2(-d.Z, d.Y)) -- shoulder-to-hand line from vertical, + forward
	return (l - r).Magnitude, -(l.Z + r.Z) / 2, line, l, r
end

local function elbowAngle(pose: Pose, side: string): number
	local rig = RigFK.fk(pose)
	local upper = rig[side .. "UpperArm"].cf
	local lower = rig[side .. "LowerArm"].cf
	return 180 - math.deg(math.acos(math.clamp(upper.UpVector:Dot(lower.UpVector), -1, 1)))
end

local function over(): BlockMotion.OverParams
	return ANIM.BlockOver
end

local function sampleShot(def: any, from: Pose, hold: Pose, t: number): Pose
	local keys: { PoseMath.Key } = {}
	for i, k in def.Keys do
		keys[i] = {
			t = k.t,
			pose = if k.pose == "@from"
				then from
				elseif k.pose == "@hold" then hold
				elseif k.pose == "@zero" then {}
				else expand(k.pose),
			easing = k.Easing,
		}
	end
	return PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, def.Slerp)
end

-- The worst joint step of an additive shot at `fps` over phases 0 / 0.25 / 0.5 / 0.75 of a frame, and its first / last pose.
local function shotSteps(def: any, fps: number): number
	local worst = 0
	local dt = 1 / fps
	for _, phase in { 0, 0.25, 0.5, 0.75 } do
		local prev = sampleShot(def, {}, {}, 0)
		local t = phase * dt
		while t <= def.Duration + dt do
			local cur = sampleShot(def, {}, {}, math.min(t, def.Duration))
			worst = math.max(worst, (PoseGuard.maxStep(prev, cur)))
			prev = cur
			t += dt
		end
	end
	return worst
end

-- Root heights through a float jump to apex `height`, sampled at `fps` (FlightSim's 60 fps vy integrated, linearly
-- interpolated between its frames).
local function rootHeights(height: number, fps: number): ({ number }, number)
	local vys = FlightSim.vyFrames(height)
	local ys = { 0 }
	for i, vy in vys do
		ys[i + 1] = ys[i] + vy / 60
	end
	local total = #vys / 60
	local out = {}
	local n = math.floor(total * fps)
	for i = 0, n do
		local x = i / fps * 60
		local a = math.floor(x)
		local u = x - a
		local ya = ys[a + 1] or 0
		local yb = ys[a + 2] or ya
		out[i + 1] = math.max(ya + (yb - ya) * u, 0)
	end
	return out, total
end

local BLOCK = expand("Block")
local WAYPOINT = expand("BlockTakeoff")
local function wristStanding(): number
	local rig = RigFK.fk(BLOCK)
	return (rig.RightHand.cf.Position.Y + rig.LeftHand.cf.Position.Y) / 2
end

-- A block jump's drawn hold at `fps`: { over, pose, handY (above the root's standing height) } per frame.
local function blockFlight(
	height: number,
	fps: number,
	p: BlockMotion.OverParams?
): { { over: number, pose: Pose } }
	local params = p or over()
	local ys = rootHeights(height, fps)
	local lift = wristStanding()
	local netTop = Court.netTopY()
	local drawn = 0
	local out = {}
	for i, y in ys do
		local target = BlockMotion.overWeight(y + lift, netTop, params)
		drawn = BlockMotion.stepOver(drawn, target, 1 / fps, params.Rate or 0)
		out[i] = { over = drawn, pose = BlockMotion.holdPose(WAYPOINT, BLOCK, drawn) }
	end
	return out
end

local function apexIndex(ys: { number }): number
	local best, bi = -1, 1
	for i, y in ys do
		if y > best then
			best, bi = y, i
		end
	end
	return bi
end

return function(test)
	test(
		"T-186 row 1: readyHold keeps the BlockReady arms up along the net; off the net T-044 exactly",
		function()
			local maxS, floor = ANIM.ReadyMaxSpeed, ANIM.BlockReadyArmFloor
			expect.equal(floor, 0.7, "Anim.BlockReadyArmFloor")
			for _, s in { 0, 2, 4, 6, 7.99 } do
				local name, w = BlockMotion.readyHold(true, s, false, maxS, floor)
				expect.equal(name, "Ready", `off net {s}`)
				expect.near(w, 1 - s / maxS, 1e-12, `off net w {s}`)
			end
			for _, s in { 8, 12, 16, 24 } do
				expect.equal(
					(BlockMotion.readyHold(true, s, false, maxS, floor)),
					nil,
					`off net {s}: the run`
				)
			end
			for _, s in { 0, 2, 2.4, 4, 8, 16, 24.4 } do
				local name, w = BlockMotion.readyHold(true, s, true, maxS, floor)
				expect.equal(name, "BlockReady", `at net {s}`)
				expect.near(w, math.max(1 - s / maxS, floor), 1e-12, `at net w {s}`)
			end
			expect.equal((BlockMotion.readyHold(false, 0, true, maxS, floor)), nil, "no live ball")
			-- floor 0 = T-044 at the net too
			expect.equal((BlockMotion.readyHold(true, 8, true, maxS, 0)), nil, "floor 0 at 8")
			local _, w0 = BlockMotion.readyHold(true, 4, true, maxS, 0)
			expect.near(w0, 0.5, 1e-12, "floor 0 at 4")
			-- the Pass: at 16 studs/s the hands stay >= shoulder height
			local _, w16 = BlockMotion.readyHold(true, 16, true, maxS, floor)
			local up = handsAboveShoulders(readyAt(w16))
			expect.truthy(up >= 0, `hands {fmt(up)} above the shoulders at 16 studs/s (>= 0)`)
			expect.truthy(TuneList.defaultOf("Anim.BlockReadyArmFloor") == floor, "TuneList")
		end
	)

	test(
		"T-186 row 2: the height key is a smoothstep, stepOver is rate-limited, holdPose blends only the arms",
		function()
			local p = over()
			local top = 10.4
			expect.equal(BlockMotion.overWeight(top + p.Lo - 0.01, top, p), 0, "below Lo")
			expect.near(BlockMotion.overWeight(top + p.Lo, top, p), 0, 1e-12, "at Lo")
			expect.near(BlockMotion.overWeight(top + (p.Lo + p.Hi) / 2, top, p), 0.5, 1e-12, "mid")
			expect.near(BlockMotion.overWeight(top + p.Hi, top, p), 1, 1e-12, "at Hi")
			expect.equal(BlockMotion.overWeight(top + p.Hi + 5, top, p), 1, "above Hi")
			local e = 1e-4
			local slopeLo = (BlockMotion.overWeight(top + p.Lo + e, top, p) - 0) / e
			local slopeHi = (1 - BlockMotion.overWeight(top + p.Hi - e, top, p)) / e
			expect.truthy(slopeLo < 0.01 and slopeHi < 0.01, `flat ends {fmt(slopeLo)} / {fmt(slopeHi)}`)
			local prev = -1
			for i = 0, 100 do
				local v = BlockMotion.overWeight(top + p.Lo - 0.2 + i * 0.02, top, p)
				expect.truthy(v >= prev, "monotone")
				prev = v
			end
			expect.equal(
				BlockMotion.overWeight(top + 0.5, top, { Lo = 0.5, Hi = 0.5 }),
				1,
				"Hi <= Lo: a step at Lo"
			)
			-- stepOver
			expect.near(BlockMotion.stepOver(0, 1, 1 / 60, 6), 0.1, 1e-12, "up by rate x dt")
			expect.near(BlockMotion.stepOver(1, 0, 1 / 30, 6), 0.8, 1e-12, "down by rate x dt")
			expect.equal(BlockMotion.stepOver(0.95, 1, 1 / 30, 6), 1, "no overshoot")
			expect.equal(BlockMotion.stepOver(0, 0.7, 1 / 60, 0), 0.7, "rate 0 = the target")
			-- holdPose
			local h0 = BlockMotion.holdPose(WAYPOINT, BLOCK, 0)
			local h1 = BlockMotion.holdPose(WAYPOINT, BLOCK, 1)
			local hm = BlockMotion.holdPose(WAYPOINT, BLOCK, 0.5)
			for _, name in PoseMath.Joints do
				local isArm = table.find(BlockMotion.ArmJoints, name) ~= nil
				local function d(a: Pose, b: Pose): number
					-- float32 CFrames: an identical pair reads ~1e-5 deg
					return (PoseGuard.maxStep({ [name] = a[name] }, { [name] = b[name] }))
				end
				expect.truthy(d(h1, BLOCK) < 1e-3, `over 1 = Block ({name})`)
				if isArm then
					expect.truthy(d(h0, WAYPOINT) < 1e-3, `over 0 arm = the way-point ({name})`)
				else
					expect.truthy(
						d(h0, BLOCK) < 1e-3 and d(hm, BLOCK) < 1e-3,
						`the pike stays at every over ({name})`
					)
				end
			end
			local wristLift = wristStanding()
			expect.truthy(wristLift > 4 and wristLift < 6, `Block wrist standing {fmt(wristLift)}`)
		end
	)

	test(
		"T-186 row 3: block jumps: full hold by the apex, arms <= 720 deg/s (A-230), over above the tape, back by touchdown",
		function()
			local j = Config.Jump
			for _, h in { j.MinHeight, j.MaxHeight, j.RunMaxHeight } do
				for _, fps in FPS_SET do
					local frames = blockFlight(h, fps)
					local ys = rootHeights(h, fps)
					local ai = apexIndex(ys)
					expect.truthy(
						frames[ai].over >= 0.999,
						`h {h} {fps} fps: over {fmt(frames[ai].over)} at the apex`
					)
					local worst, at = 0, ""
					for i = 2, #frames do
						local s, name = PoseGuard.maxStep(frames[i - 1].pose, frames[i].pose)
						if s > worst then
							worst, at = s, name
						end
					end
					print(`    h {h} {fps} fps: arm {fmt(worst * fps)} deg/s ({at})`)
					expect.truthy(
						worst <= stepBar(fps),
						`h {h} {fps} fps: arm {fmt(worst * fps)} deg/s ({at}) <= 720`
					)
					-- set_block.md §6.2 row 8: over while the wrists are above the tape + Hi, withdrawn as they pass it
					local lift, top = wristStanding(), Court.netTopY()
					for i = ai, #frames do
						if ys[i] + lift >= top + ANIM.BlockOver.Hi then
							expect.equal(
								frames[i].over,
								1,
								`h {h} {fps} fps: over at frame {i} above the tape`
							)
						end
					end
					local function handY(pose: Pose): number
						local rig = RigFK.fk(pose)
						return (rig.RightHand.cf.Position.Y + rig.LeftHand.cf.Position.Y) / 2
					end
					local last = frames[#frames]
					local drop = handY(frames[ai].pose) - handY(last.pose)
					print(
						`[BlockPass] h {h} {fps} fps: touchdown over {fmt(last.over)}, hands {fmt(drop)} lower than at the apex`
					)
					expect.truthy(
						last.over <= 0.6 and drop > 0.05,
						`h {h} {fps} fps: touchdown over {fmt(last.over)}, hands {fmt(drop)} lower`
					)
				end
			end
		end
	)

	test(
		"T-186 row 4: the bent way-point keeps the hands ahead of the root from BlockReady into the hold",
		function()
			local gap, ahead = handInfo(WAYPOINT)
			expect.truthy(gap >= 2.1 and gap <= 2.45, `way-point gap {fmt(gap)} (2.1-2.45; audit 2.26)`)
			expect.truthy(ahead >= 0.8, `way-point hands {fmt(ahead)} ahead (>= 0.8)`)
			local el = elbowAngle(WAYPOINT, "Right")
			expect.truthy(el >= 125 and el <= 145, `way-point elbow {fmt(el)} (135)`)
			local def = SHOTS.BlockTakeoff
			local hold = BlockMotion.holdPose(WAYPOINT, BLOCK, 0)
			local from = expand("BlockReady")
			for _, fps in FPS_SET do
				local worst = math.huge
				for i = 0, math.ceil(def.Duration * fps) do
					local _, a = handInfo(sampleShot(def, from, hold, math.min(i / fps, def.Duration)))
					worst = math.min(worst, a)
				end
				for _, o in { 0, 0.25, 0.5, 0.75, 1 } do
					local _, a = handInfo(BlockMotion.holdPose(WAYPOINT, BLOCK, o))
					worst = math.min(worst, a)
				end
				expect.truthy(
					worst >= 0.8,
					`{fps} fps: the hands come to {fmt(worst)} ahead of the root (>= 0.8)`
				)
			end
		end
	)

	test(
		"T-186 row 5: the press comes in before the touch and stays; pressed hands further over the net",
		function()
			local lead = ANIM.Reach.Lead
			for _, fps in FPS_SET do
				local dt = 1 / fps
				for k = -3, 3 do
					-- around the contact
					local tc = -k * dt -- k frames after the contact: toContact < 0
					local w = BlockMotion.pressWeight(tc, lead, false)
					expect.near(w, math.clamp(1 - tc / lead, 0, 1), 1e-12, `{fps} fps contact {k}`)
					if k >= 0 then
						expect.equal(w, 1, `{fps} fps contact {k}: full`)
					end
					-- around the lead start
					local tl = lead - k * dt
					local wl = BlockMotion.pressWeight(tl, lead, false)
					expect.near(wl, math.clamp(k * dt / lead, 0, 1), 1e-9, `{fps} fps lead {k}`)
					if k <= 0 then
						expect.equal(wl, 0, `{fps} fps lead {k}: not yet`)
					end
					-- after the touch it stays, whatever the prediction says
					expect.equal(BlockMotion.pressWeight(tl, lead, true), 1, `{fps} fps touched {k}`)
					expect.equal(BlockMotion.pressWeight(nil, lead, true), 1, "touched, no prediction")
				end
				-- joint step of the press layer
				local press = expand("BlockPress")
				local worst = 0
				local prev = PoseMath.add(BLOCK, press, 0)
				for i = 0, math.ceil(lead * fps) + 1 do
					local cur =
						PoseMath.add(BLOCK, press, BlockMotion.pressWeight(lead - i * dt, lead, false))
					worst = math.max(worst, (PoseGuard.maxStep(prev, cur)))
					prev = cur
				end
				expect.truthy(worst <= stepBar(fps), `{fps} fps: press {fmt(worst * fps)} deg/s <= 720`)
			end
			expect.equal(BlockMotion.pressWeight(nil, lead, false), 0, "no prediction")
			expect.equal(BlockMotion.pressWeight(0 / 0, lead, false), 0, "NaN prediction")
			expect.equal(BlockMotion.pressWeight(0, 0, false), 1, "lead 0 at the contact")
			local _, a0, l0 = handInfo(BLOCK)
			local _, a1, l1 = handInfo(PoseMath.add(BLOCK, expand("BlockPress"), 1))
			expect.truthy(a1 - a0 >= 0.3, `pressed hands {fmt(a1 - a0)} further ahead (>= 0.3)`)
			expect.truthy(l1 - l0 >= 10, `arm line {fmt(l0)} -> {fmt(l1)} (>= +10)`)
		end
	)

	test(
		"T-186 row 6: the touch's recoil / soft shots: exact recoil, slab back, <= 720 deg/s (A-230)",
		function()
			local press, recoil = expand("BlockPress"), expand("BlockRecoil")
			for name, jp in press do
				local r = recoil[name] or {}
				for _, axis in { "pitch", "roll", "yaw" } do
					local pv = (jp :: any)[axis] or 0
					local rv = (r :: any)[axis] or 0
					expect.near(rv, -0.25 * pv, 1e-12, `BlockRecoil {name}.{axis}`)
				end
			end
			for name in recoil do
				expect.truthy(press[name] ~= nil, `BlockRecoil {name} only where the press is`)
			end
			for _, shot in { "BlockRecoil", "BlockSoft", "BlockPress" } do
				local def = SHOTS[shot]
				expect.truthy(def.Additive == true, `{shot} additive`)
				expect.truthy(
					def.Keys[1].pose == "@zero" and def.Keys[#def.Keys].pose == "@zero",
					`{shot} from / to zero`
				)
				for _, fps in FPS_SET do
					local s = shotSteps(def, fps)
					print(`    {shot} {fps} fps: {fmt(s * fps)} deg/s`)
					expect.truthy(s <= stepBar(fps), `{shot} {fps} fps: {fmt(s * fps)} deg/s <= 720`)
				end
			end
			expect.equal(BlockMotion.contactShot(false), "BlockRecoil")
			expect.equal(BlockMotion.contactShot(true), "BlockSoft")
			local _, _, l0 = handInfo(BLOCK)
			local _, _, ls = handInfo(PoseMath.add(BLOCK, expand("BlockSoft"), 1))
			expect.truthy(l0 - ls >= 5, `soft slab: arm line {fmt(l0)} -> {fmt(ls)} (back >= 5)`)
			local _, _, lr = handInfo(PoseMath.add(PoseMath.add(BLOCK, press, 1), recoil, 1))
			local _, _, lp = handInfo(PoseMath.add(BLOCK, press, 1))
			expect.truthy(lr < lp and lr > l0, `recoil line {fmt(lr)} between {fmt(l0)} and {fmt(lp)}`)
		end
	)

	test(
		"T-186 row 7: the lean's star opens the leading arm toward the lean, mirrored, nothing upright",
		function()
			local reach = expand("BlockLeanReach")
			expect.equal(next(BlockMotion.leanReach(reach, 0)), nil, "upright -> {}")
			for _, lean in { 1, -1 } do
				local pre = TouchMath.blockLeanRoll(lean)
				local headBase = (RigFK.fk(BLOCK, nil, nil, nil, pre)).Head.cf.Position.X
				expect.truthy(
					headBase * lean > 0,
					`lean {lean}: the head leans to {lean > 0 and "+X" or "-X"}`
				)
				local _, _, _, l0, r0 = handInfo(BLOCK, pre)
				local _, _, _, l1, r1 = handInfo(PoseMath.add(BLOCK, BlockMotion.leanReach(reach, lean)), pre)
				local lead0 = if lean > 0 then r0.X else -l0.X
				local lead1 = if lean > 0 then r1.X else -l1.X
				expect.truthy(
					lead1 - lead0 >= 0.2,
					`lean {lean}: leading hand {fmt(lead1 - lead0)} further out (>= 0.2)`
				)
				local trail0 = if lean > 0 then l0 else r0
				local trail1 = if lean > 0 then l1 else r1
				expect.truthy((trail1 - trail0).Magnitude < 1e-6, `lean {lean}: the trailing hand stays`)
				local g = PoseGuard.check(
					(RigFK.fk(PoseMath.add(BLOCK, BlockMotion.leanReach(reach, lean)), nil, nil, nil, pre))
				)
				expect.equal(#g, 0, `lean {lean}: {table.concat(g, ", ")}`)
			end
			local half = BlockMotion.leanReach(reach, 1, 0.5)
			expect.near((half.RightShoulder :: any).roll, 5, 1e-9, "k 0.5")
		end
	)

	test("T-186 row 8: every changed key passes T-214's PoseGuard", function()
		local cases: { [string]: Pose } = {
			BlockTakeoff = WAYPOINT,
			Block = BLOCK,
			["Block + press"] = PoseMath.add(BLOCK, expand("BlockPress"), 1),
			["Block + press + recoil"] = PoseMath.add(
				PoseMath.add(BLOCK, expand("BlockPress"), 1),
				expand("BlockRecoil"),
				1
			),
			["Block + press + soft"] = PoseMath.add(
				PoseMath.add(BLOCK, expand("BlockPress"), 1),
				expand("BlockSoft"),
				1
			),
			["hold over 0 + press"] = PoseMath.add(
				BlockMotion.holdPose(WAYPOINT, BLOCK, 0),
				expand("BlockPress"),
				1
			),
			["hold over 0.5"] = BlockMotion.holdPose(WAYPOINT, BLOCK, 0.5),
			["BlockReady at the floor"] = readyAt(ANIM.BlockReadyArmFloor),
		}
		for name, pose in cases do
			local g = PoseGuard.check((RigFK.fk(pose)))
			expect.equal(#g, 0, `{name}: {table.concat(g, ", ")}`)
		end
	end)

	test("T-186 mutation rows: the old values / unlimited key fail rows 1, 3, 4", function()
		-- row 1: T-186's 0.6 on T-210's BlockReady leaves the hands under the shoulders
		expect.truthy(handsAboveShoulders(readyAt(0.6)) < 0, "floor 0.6")
		-- row 3: the unlimited height key moves the arms faster than 720 deg/s (A-230: the guard as a rate)
		local p = table.clone(over()) :: any
		p.Rate = 0
		local fastest = 0
		for _, fps in FPS_SET do
			local frames = blockFlight(Config.Jump.MaxHeight, fps, p)
			for i = 2, #frames do
				fastest = math.max(fastest, (PoseGuard.maxStep(frames[i - 1].pose, frames[i].pose)) * fps)
			end
		end
		print(`    unlimited over: {fmt(fastest)} deg/s`)
		expect.truthy(fastest > RATE_BAR, `unlimited over: {fmt(fastest)} deg/s > 720`)
		-- A-230: one step past the rate (18 / s) breaks 720 deg/s; the soft in-key eased (QuadInOut) breaks it too
		p.Rate = 18
		local past = 0
		for _, fps in FPS_SET do
			local frames = blockFlight(Config.Jump.MaxHeight, fps, p)
			for i = 2, #frames do
				past = math.max(past, (PoseGuard.maxStep(frames[i - 1].pose, frames[i].pose)) * fps)
			end
		end
		print(`    over at 18 / s: {fmt(past)} deg/s`)
		expect.truthy(past > RATE_BAR, `rate 18: {fmt(past)} deg/s > 720`)
		local soft = table.clone(SHOTS.BlockSoft) :: any
		soft.Keys = table.clone(soft.Keys)
		soft.Keys[2] = { t = soft.Keys[2].t, pose = soft.Keys[2].pose }
		local eased = 0
		for _, fps in FPS_SET do
			eased = math.max(eased, shotSteps(soft, fps) * fps)
		end
		print(`    BlockSoft eased in-key: {fmt(eased)} deg/s`)
		expect.truthy(eased > RATE_BAR, `eased soft in-key: {fmt(eased)} deg/s > 720`)
		-- row 4: the old straight take-off arms go up and back
		local old = PoseMath.expand({
			Waist = { pitch = 5 },
			Neck = { pitch = 25 },
			Shoulders = { pitch = 150, roll = 5 },
			Elbows = { pitch = 10 },
			Hips = { pitch = 5, roll = 9 },
			Knees = { pitch = -5 },
			Ankles = { pitch = -35 },
		})
		local _, a = handInfo(old)
		expect.truthy(a < 0.8, `old way-point {fmt(a)} ahead`)
	end)
end
