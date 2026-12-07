--!strict
-- T-186 part C slice 1: pure helpers for the block's drawn body (docs/research/library/ANIM_DEFENSE_ATHLETIC.md §2, with
-- docs/research/library/technique-audit/set_block.md §6.2 rows 1 / 3 / 4 / 5 / 6 / 7 / 8 and T-210 item 3, which
-- replace T-186's "press 40 % harder after the touch" and vy-only BlockFall: the press comes before the touch and stays,
-- and the arms go over / come back by height above the tape). Client pose only: no hitbox, ball, touch time, lean or
-- jump changes. BodyAnimator wiring is T-186 part A.
--
--   readyHold(ballLive, speed, atNet, maxSpeed, floor) -> the grounded ready hold and its upper-body weight; at the net
--       the BlockReady arms keep `floor` (Anim.BlockReadyArmFloor) at any speed.
--   overWeight(wristY, netTop, p) -> 0..1, smoothstep of the Block hold's wrist height above the tape (Anim.BlockOver).
--   stepOver(drawn, target, dt, rate) -> the drawn over weight, moved toward overWeight's target by <= rate x dt (the
--       arms' 40 deg between the way-point and the hold stay <= 12 deg a frame at 30 / 60 / 144).
--   holdPose(waypoint, block, over) -> the Block hold with its arms between BlockTakeoff's bent way-point and the hold.
--   pressWeight(toContact, lead, touched) -> 0..1, the press layer: in over the last `lead` s before the predicted
--       contact, held once touched (the drawn press = pressWeight x overWeight, so it withdraws with the arms).
--   contactShot(soft) -> "BlockSoft" | "BlockRecoil", the additive one-shot played on the touch over the held press.
--   leanReach(reach, lean, k) -> the A / D lean's star for `lean` (-1 / 0 / 1, TouchMath's side), from the right-lean
--       Poses.BlockLeanReach (mirrored for the other side), x k.
--   T-210 part A (the wiring's pure parts):
--   wristAboveRoot(block, rig) -> the Block hold's mean hand height above the HumanoidRootPart (ArmReach's FK), so the
--       live wrist height overWeight reads is the root's Y + this (never the drawn wrists: they depend on the weight).
--   stepPress(drawn, want, dt, lead, maxRate, release) -> the drawn press: up toward pressWeight's `want` by at most
--       maxRate x dt / lead (the press's own ramp x ContactSnap's MaxRate, so a touch before the predicted contact
--       never pops it full in one frame), down over `release` s (a prediction that went away).

local ArmReach = require("./ArmReach")
local PoseMath = require("./PoseMath")

type Pose = PoseMath.Pose

local BlockMotion = {}

export type OverParams = { Lo: number, Hi: number, Rate: number? }

-- The arm joints the height key blends (the legs and trunk keep the Block hold's pike throughout).
BlockMotion.ArmJoints = table.freeze({
	"LeftShoulder",
	"RightShoulder",
	"LeftElbow",
	"RightElbow",
	"LeftWrist",
	"RightWrist",
})

-- The grounded ready hold (BodyAnimator's `ballLive` branch): ("BlockReady" | "Ready", upper-body weight) or (nil, 0)
-- when no ready hold plays (no live ball, or off the net at / above `maxSpeed`: the run). Off the net the weight is
-- T-044's 1 - speed / maxSpeed; at the net (TouchMath.blockInNetRange) it never drops under `floor`, at any speed.
function BlockMotion.readyHold(
	ballLive: boolean,
	speed: number,
	atNet: boolean,
	maxSpeed: number,
	floor: number
): (string?, number)
	if not ballLive then
		return nil, 0
	end
	local w = 1 - math.max(speed, 0) / math.max(maxSpeed, 1e-3)
	if atNet then
		local f = math.clamp(floor, 0, 1)
		if w <= 0 and f <= 0 then
			return nil, 0 -- floor 0 = T-044 exactly: the run takes over at maxSpeed
		end
		return "BlockReady", math.clamp(math.max(w, f), 0, 1)
	end
	if w <= 0 then
		return nil, 0
	end
	return "Ready", math.min(w, 1)
end

-- The "over" weight: 0 while the Block hold's wrists are below the tape + Lo, 1 from the tape + Hi, smoothstep between
-- (zero slope at both ends, so the arms start and finish the reach without a pop). Hi <= Lo = a step at Lo.
function BlockMotion.overWeight(wristY: number, netTop: number, p: OverParams): number
	local d = wristY - netTop
	local span = p.Hi - p.Lo
	if span <= 0 then
		return if d >= p.Lo then 1 else 0
	end
	local x = math.clamp((d - p.Lo) / span, 0, 1)
	return x * x * (3 - 2 * x)
end

-- The drawn over weight this frame: from last frame's `drawn` toward `target` by at most `rate` x dt (rate <= 0 = jump
-- to the target). The hold starts from 0 (part A: drawn = 0 when the Block hold starts).
function BlockMotion.stepOver(drawn: number, target: number, dt: number, rate: number): number
	local t = math.clamp(target, 0, 1)
	if rate <= 0 then
		return t
	end
	local step = rate * math.max(dt, 0)
	return math.clamp(drawn + math.clamp(t - drawn, -step, step), 0, 1)
end

-- The Block hold with the arms `over` of the way from the way-point's arms to the hold's (everything else = `block`).
function BlockMotion.holdPose(waypoint: Pose, block: Pose, over: number): Pose
	local out = table.clone(block)
	local k = math.clamp(over, 0, 1)
	if k >= 1 then
		return out
	end
	local a: Pose, b: Pose = {}, {}
	for _, name in BlockMotion.ArmJoints do
		a[name] = waypoint[name] or {}
		b[name] = block[name] or {}
	end
	local arms = PoseMath.lerpPose(a, b, k)
	for _, name in BlockMotion.ArmJoints do
		out[name] = arms[name]
	end
	return out
end

-- The press layer's weight. `toContact` = s until ArmReach's predicted contact (nil = none predicted); the press eases
-- in linearly over the last `lead` s (a constant joint speed, no first-frame pop) and is full at the contact; once the
-- block touch happened (`touched`) it stays full (the hold withdraws it by height, overWeight).
function BlockMotion.pressWeight(toContact: number?, lead: number, touched: boolean): number
	if touched then
		return 1
	end
	if toContact == nil or toContact ~= toContact then
		return 0
	end
	if lead <= 0 then
		return if toContact <= 0 then 1 else 0
	end
	return math.clamp(1 - toContact / lead, 0, 1)
end

-- T-210 part A: the Block hold's mean hand height above the root (root at the origin, upright), by ArmReach's FK.
function BlockMotion.wristAboveRoot(block: Pose, rig: ArmReach.ArmRig): number
	local torso = ArmReach.torsoFrame(CFrame.identity, block, rig)
	local l = ArmReach.handPos("Left", torso, block, rig)
	local r = ArmReach.handPos("Right", torso, block, rig)
	return (l.Y + r.Y) / 2
end

-- T-210 part A: the drawn press this frame, from last frame's `drawn` toward `want` (pressWeight): up by at most
-- maxRate x dt / lead, down by at most dt / release (release <= 0 = at once).
function BlockMotion.stepPress(
	drawn: number,
	want: number,
	dt: number,
	lead: number,
	maxRate: number,
	release: number
): number
	local t = math.clamp(want, 0, 1)
	local d = math.max(dt, 0)
	if t >= drawn then
		local up = if lead > 0 then math.max(maxRate, 0) * d / lead else 1
		return math.clamp(math.min(t, drawn + up), 0, 1)
	end
	local down = if release > 0 then d / release else 1
	return math.clamp(math.max(t, drawn - down), 0, 1)
end

-- The additive one-shot on the block touch, over the held press: the ball's give (BlockRecoil), or the soft block's slab
-- tipping back (BlockSoft; T-188 gives a soft block no hit-stop).
function BlockMotion.contactShot(soft: boolean): string
	return if soft then "BlockSoft" else "BlockRecoil"
end

-- The lean's star. `reach` is the right-lean additive (Poses.BlockLeanReach, expanded); `lean` is TouchMath's side
-- (+1 rolls the body to its right, -1 to its left, 0 upright -> {}); `k` its weight (0..1).
function BlockMotion.leanReach(reach: Pose, lean: number, k: number?): Pose
	if lean == 0 or lean ~= lean then
		return {}
	end
	local pose = if lean > 0 then reach else PoseMath.mirror(reach)
	return PoseMath.scale(pose, math.clamp(k or 1, 0, 1))
end

return table.freeze(BlockMotion)
