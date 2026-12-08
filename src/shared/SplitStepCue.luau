--!strict
-- T-212 part C item 4 (technique-audit/stance_movement.md §3, fault 3): when the split step plays. Pure (no services),
-- so the Lune specs cover every decision; BodyAnimator's wiring is T-212 part A.
--
-- Real technique: the defender "drops their weight into the floor by doing a split step" just before the hit [VC-D];
-- elite defenders time it "with the contact of the attacker's swing on the ball" [AVCA-M]. So the cue is the OTHER
-- side's attack contact, not our own receive press (the old cue: BodyAnimator fired SplitStep on entering Stance).
--
--   * isOpponentAttack(kind, contactSide, mySide): the broadcast touch is a Spike (a jump serve's hit is a Spike too) or
--     a Serve (the floater), made on the other half of the court from the character we draw (contact side = attackSide
--     below; the character's side = Court.sideOf of its root).
--   * shouldFire(contact, mySide, hold, airborne, lastT0): fire on the frame the broadcast arrives when the character is
--     on the floor in Ready or Stance, once per contact (`lastT0` = the t0 of the contact that last fired, so a second
--     copy of the same broadcast does nothing). A contact that arrives while the character is in the air, moving
--     (Run / Move), charging a jump or in any other hold plays nothing: the cue is the contact itself, and a split step
--     that starts late is not one (the pose must start within one frame of its event, TASKS rule 3).
--   * attackSide(p0, v0): the half an attack was hit from. An attack always leaves toward the other half, so the side is
--     read from v0's X (Court: side A is X < 0, so a ball going +X was hit from A); a spike contacted at the net can sit
--     a hair past the plane, where Court.sideOf(p0) would name the wrong team. v0.X == 0 (or no v0) falls back to p0.
--   * fromPayload(payload, rootPos, hold, airborne, lastT0): the same on a BallTrajectory payload (kind, p0, v0, t0), junk
--     fields read as "no".
-- The split step's keys (SplitUp / SplitDown, OneShots.SplitStep) are in Config.Anim; it stays cosmetic: no movement,
-- timing or root change.

local Court = require("./Court")

local SplitStepCue = {}

-- The touch kinds that are an attacker's contact (the jump serve's hit is broadcast as a Spike with serve = true).
SplitStepCue.KINDS = table.freeze({ Spike = true, Serve = true })

-- The grounded holds the split step plays over (BodyAnimator's hold names).
SplitStepCue.HOLDS = table.freeze({ Ready = true, Stance = true })

export type Contact = { kind: string?, contactSide: string?, t0: number? }

function SplitStepCue.isOpponentAttack(kind: string?, contactSide: string?, mySide: string?): boolean
	return type(kind) == "string"
		and SplitStepCue.KINDS[kind] == true
		and type(contactSide) == "string"
		and type(mySide) == "string"
		and contactSide ~= mySide
end

function SplitStepCue.shouldFire(
	contact: Contact,
	mySide: string?,
	hold: string?,
	airborne: boolean,
	lastT0: number?
): boolean
	if not SplitStepCue.isOpponentAttack(contact.kind, contact.contactSide, mySide) then
		return false
	end
	if airborne or type(hold) ~= "string" or SplitStepCue.HOLDS[hold] ~= true then
		return false
	end
	local t0 = contact.t0
	if type(t0) ~= "number" or t0 ~= t0 then
		return false
	end
	return lastT0 == nil or t0 ~= lastT0
end

-- T-212 part A (audit §3: "keep the press cue only as the drop (no hop)"): the split shots, and what our own press plays.
SplitStepCue.SHOTS = table.freeze({ SplitStep = true, SplitDrop = true })

-- The additive one-shot to start when the hold changes to `newHold` (`running` = the additive one-shot playing now, nil
-- = none): entering Stance (the bump press) plays the drop only, and nothing while a split shot already plays (its
-- drop is in it). Every other hold change plays nothing.
-- T-181 part 4 (A-189 item 1): `touchdown` = this hold change is a landing (a landing one-shot starts this frame, or the
-- character was airborne last frame): nothing either. A bump held through the touchdown enters Stance on the landing
-- frame, and a drop on top of Landing / BlockLanding read as a hop out of the landing (Q-139 item 1, Root +0.14). A
-- press on any later grounded frame drops as before.
function SplitStepCue.pressShot(newHold: string?, running: string?, touchdown: boolean?): string?
	if newHold ~= "Stance" or touchdown == true then
		return nil
	end
	if running ~= nil and SplitStepCue.SHOTS[running] == true then
		return nil
	end
	return "SplitDrop"
end

-- T-212 part A: a new additive one-shot that replaces a running one starts from @zero, so the replaced one's last
-- drawn delta fades out under it instead of vanishing in one frame: its weight `age` seconds into the new shot, 1 -> 0
-- linearly over `fade` (the new shot's first key). 0 when there is nothing to fade.
function SplitStepCue.carryWeight(age: number, fade: number): number
	if not (fade > 0) or age ~= age then
		return 0
	end
	return 1 - math.clamp(age / fade, 0, 1)
end

function SplitStepCue.attackSide(p0: Vector3, v0: Vector3?): string
	if v0 ~= nil and v0.X > 0 then
		return "A"
	elseif v0 ~= nil and v0.X < 0 then
		return "B"
	end
	return Court.sideOf(p0)
end

function SplitStepCue.fromPayload(
	payload: { [string]: any }?,
	rootPos: Vector3?,
	hold: string?,
	airborne: boolean,
	lastT0: number?
): boolean
	if type(payload) ~= "table" or typeof(payload.p0) ~= "Vector3" or typeof(rootPos) ~= "Vector3" then
		return false
	end
	local kind = if type(payload.kind) == "string" then payload.kind else nil
	local t0 = if type(payload.t0) == "number" then payload.t0 else nil
	local v0 = if typeof(payload.v0) == "Vector3" then payload.v0 :: Vector3 else nil
	return SplitStepCue.shouldFire(
		{ kind = kind, contactSide = SplitStepCue.attackSide(payload.p0, v0), t0 = t0 },
		Court.sideOf(rootPos :: Vector3),
		hold,
		airborne,
		lastT0
	)
end

return table.freeze(SplitStepCue)
