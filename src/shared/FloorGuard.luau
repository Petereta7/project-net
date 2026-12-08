--!strict
-- FloorGuard (R-191 live foot dip): keeps the drawn soles from going under the floor while the run cycle is on screen.
--
-- Why: RunCycle.pose drops the Root so its own stride's lowest sole skims the floor, but on the Run hold's first
-- ~0.1 s the joint writer blends that pose over whatever was drawn before (Roblox's Animate run, or the Ready
-- crouch), and the Root offset and the leg angles blend separately: the hips come down before the legs have spread,
-- so a foot goes up to 0.55 stud under the floor (Studio trace, STATUS-A R-191). Only the final joint transforms
-- know the drawn legs (they include the Animator's share), so the guard runs there: forward kinematics down each
-- leg from the rig's own joint frames, and when the lowest foot-box corner sits below the rest pose's sole, the Root
-- goes up by the difference (times a weight). It only ever raises; a pose already on or above the floor is untouched.
--
--     local chain = FloorGuard.chain(JointWriter.frames(joints), footHalf) -- once per rig (nil if a part is missing)
--     local e = FloorGuard.raise(chain, transforms)                         -- studs the Root must rise this frame
--     transforms.Root = FloorGuard.lift(chain, transforms.Root, e * w)

local FloorGuard = {}

export type Frames = { [string]: { c0: CFrame, c1: CFrame } }
export type Leg = { hip: string, knee: string, ankle: string, half: Vector3 }
export type Chain = { frames: Frames, legs: { Leg }, rest: number }

FloorGuard.SIDES = table.freeze({ "Left", "Right" })

-- Root -> foot part, in the root part's space (the Root joint's parent).
local function footFrame(chain: Chain, leg: Leg, t: { [string]: CFrame? }): CFrame
	local f = chain.frames
	local cf = f.Root.c0 * (t.Root or CFrame.identity) * f.Root.c1:Inverse()
	for _, name in { leg.hip, leg.knee, leg.ankle } do
		cf = cf * f[name].c0 * (t[name] or CFrame.identity) * f[name].c1:Inverse()
	end
	return cf
end

-- The lowest corner of the foot box (Y in the root part's space).
local function lowestCorner(cf: CFrame, half: Vector3): number
	local reach = math.abs(cf.RightVector.Y) * half.X
		+ math.abs(cf.UpVector.Y) * half.Y
		+ math.abs(cf.LookVector.Y) * half.Z
	return cf.Position.Y - reach
end

-- Lowest foot-box corner over both legs for joint transforms `t` (missing joints = identity).
function FloorGuard.lowest(chain: Chain, t: { [string]: CFrame? }): number
	local low = math.huge
	for _, leg in chain.legs do
		low = math.min(low, lowestCorner(footFrame(chain, leg, t), leg.half))
	end
	return low
end

-- The guard for a rig: `frames` = each joint's parent-side (c0) and child-side (c1) frames (Root, the hips, knees
-- and ankles), `footHalf` = each side's foot part half size. The floor is the rest pose's lowest sole (every
-- transform identity: the rig standing where the Humanoid / the bot driver puts its root). Nil when a piece is missing.
function FloorGuard.chain(frames: Frames, footHalf: { [string]: Vector3 }): Chain?
	if not frames.Root then
		return nil
	end
	local legs: { Leg } = {}
	for _, side in FloorGuard.SIDES do
		local leg =
			{ hip = side .. "Hip", knee = side .. "Knee", ankle = side .. "Ankle", half = footHalf[side] }
		if not (leg.half and frames[leg.hip] and frames[leg.knee] and frames[leg.ankle]) then
			return nil
		end
		table.insert(legs, leg)
	end
	local chain: Chain = { frames = frames, legs = legs, rest = 0 }
	chain.rest = FloorGuard.lowest(chain, {})
	return chain
end

-- Studs the Root must rise so no foot corner is below the rest sole (0 when none is). A-247: `clear` (studs, default
-- 0) lets the soles sit that far under the rest sole (the grounded JumpCharge hold: want = rest - SwingClear).
function FloorGuard.raise(chain: Chain, t: { [string]: CFrame? }, clear: number?): number
	return math.max(0, chain.rest - (clear or 0) - FloorGuard.lowest(chain, t))
end

-- The Root transform moved up `e` studs in the root part's space (through the joint's parent frame).
function FloorGuard.lift(chain: Chain, root: CFrame, e: number): CFrame
	if e <= 0 then
		return root
	end
	local c0 = chain.frames.Root.c0
	return c0:Inverse() * CFrame.new(0, e, 0) * c0 * root
end

-- T-211 part A (Q-189): the lowest foot-box corner of one leg (`side` "Left" / "Right"), nil if the chain lacks it.
function FloorGuard.legLowest(chain: Chain, side: string, t: { [string]: CFrame? }): number?
	for _, leg in chain.legs do
		if leg.hip == side .. "Hip" then
			return lowestCorner(footFrame(chain, leg, t), leg.half)
		end
	end
	return nil
end

-- T-211 part A (Q-189): studs the Root must rise so each leg's lowest corner is >= its `wants[side]` (root part
-- space, as FloorGuard.lowest); 0 when every leg already is. A leg missing from `wants` doesn't count.
function FloorGuard.raiseTo(chain: Chain, t: { [string]: CFrame? }, wants: { [string]: number }): number
	local e = 0
	for _, leg in chain.legs do
		local side = string.sub(leg.hip, 1, #leg.hip - 3)
		local want = wants[side]
		if want then
			e = math.max(e, want - lowestCorner(footFrame(chain, leg, t), leg.half))
		end
	end
	return e
end

-- How much of the guard applies this frame: full in the Run hold, the run's blend weight (`runAmp`, settling to 0)
-- while it blends out, never in the air (a jump's feet are meant to leave the floor). A-247: the same rule gives the
-- grounded JumpCharge hold's weight (inRun = in the charge hold or its blend-out, runAmp = 0).
function FloorGuard.weight(inRun: boolean, airborne: boolean, runAmp: number): number
	if airborne then
		return 0
	end
	return if inRun then 1 else math.clamp(runAmp, 0, 1)
end

return table.freeze(FloorGuard)
