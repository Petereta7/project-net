--!strict
-- BotPose (T-239): the pose a server bot sends with its action state (ActionState pose -> the character's NetPose, as
-- a player's CharacterController does). Pure: the body's fields and the game time in, (pose, charge) out. BotService's
-- sendAction calls it every frame; tests/BotPose.spec and tools/receive_pose read it the same way.
--
-- Order (the first that holds): a dive -> "Dive"; in the air: a block -> "Block", a spike -> "SpikeCharge" (charge
-- from spikeFrom), else "None"; a jump charge -> "JumpCharge"; the bump stance -> "Stance"; a live receive task inside
-- its stance window (BotBrain.inStance: a Receive press from its stanceFrom on) -> "Stance"; the bot's own Receive
-- touch less than BotPose.receiveHold() ago -> "Stance"; a set task -> "SetReady"; else "None".
--
-- T-239 (A 290c564, Studio Bots6: 4 of 12 bot receives drawn with NetPose "None" at the contact, so the client's
-- ArmReach.modeForHold gave no receive layer): `b.stance` is the bot's *movement* state (BotBrain.motion.stanceAt, the
-- R-063 late stance entry: a bot still sprinting in holds it only once the rest of its trip fits at stance speed; it
-- is cleared on a replan / commit / reflex and when the body is at rest). The pose is the *drawing*: a bot whose
-- receive task is inside its stance window is drawn in the receive hold whatever its legs are doing, as a human
-- holding the receive press is. The movement, the speed cap and the touch read `b.stance` as before; only the pose
-- reads the task.
-- The hold after the touch: with Bot.VirtualLatency 0 (T-116) the server takes the bot's touch the frame it is made and
-- replans the next frame (the receiver's task becomes a base / cover: no stance), so the old pose went "None" one frame
-- after the real contact. A client draws a remote touch up to Ball.RemoteDrawDelayMax behind real time (A-064 /
-- A-195, BallRenderer's drawDelay), so at the *drawn* contact it read "None" and drew no receive layer. The pose now
-- holds "Stance" from the touch (`receiveAt`, its contact time) for the longest drawn delay + one 30 fps frame (the
-- attribute's replication step), then lets go. A dive, a jump or a charge after the touch still wins (checked first).
-- T-268 B4 (docs/research/PUBLISHED_ONLY_AUDIT.md): a spiking bot's pose stayed "SpikeCharge" (charge still growing)
-- until it landed, so after the drawn swing a client put the arm back in the cocked hold (and SpikeFx kept the wind-up)
-- for the rest of the fall. A player's pose leaves SpikeCharge when the armed spike swings (CharacterController's
-- getNetPose). Now the bot's own Spike touch stamps `spikeAt` (BotService detectAll, its contact time, as receiveAt):
-- the pose holds "SpikeCharge" at the touch's charge for the same receiveHold (the drawn contact of a remote spike is up
-- to Ball.RemoteDrawDelayMax behind real time, so the swing still starts from the cocked arm), then "None" for the rest
-- of that jump. A stamp from before this take-off (spikeAt < air.t0) is ignored.
local BotBrain = require("./BotBrain")
local Config = require("./Config")
local Tune = require("./Tune")

local BotPose = {}

-- `air` / `task` are any: BotService's Body and MatchSim's Bot carry their own (wider, sealed) Air / Task types; the
-- rule reads air.block / air.spike and task.pressKind / task.stanceFrom only.
export type View = {
	dive: any?,
	air: any,
	chargeFrom: number?,
	spikeFrom: number?,
	stance: boolean,
	task: any,
	receiveAt: number?, -- the contact time of the bot's last own Receive touch (BotService detectAll), nil = none
	spikeAt: number?, -- T-268 B4: the contact time of the bot's last own Spike touch (BotService detectAll), nil = none
}

-- Seconds the pose holds "Stance" after the bot's own Receive touch: the longest drawn delay of a remote touch
-- (Ball.RemoteDrawDelayMax) + one 30 fps frame.
function BotPose.receiveHold(): number
	return Config.Ball.RemoteDrawDelayMax + 1 / 30
end

-- The pose and its charge (0..1) body `b` sends at game time `g`.
function BotPose.of(b: View, g: number): (string, number)
	if b.dive then
		return "Dive", 0
	end
	local air = b.air
	if air then
		if air.block then
			return "Block", 0
		end
		if air.spike then
			-- T-268 B4: this jump's own Spike touch (stamped at or after the take-off) ends the charge
			local upTo = g
			local spikeAt = b.spikeAt
			if spikeAt and g >= spikeAt and (air.t0 == nil or spikeAt >= air.t0) then
				if g - spikeAt > BotPose.receiveHold() then
					return "None", 0
				end
				upTo = spikeAt
			end
			return "SpikeCharge",
				math.clamp((upTo - (b.spikeFrom or upTo)) / Tune.get("Spike.ChargeTime"), 0, 1)
		end
		return "None", 0
	end
	local chargeFrom = b.chargeFrom
	if chargeFrom then
		return "JumpCharge", math.clamp((g - chargeFrom) / Tune.get("Jump.ChargeTime"), 0, 1)
	end
	if b.stance then
		return "Stance", 0
	end
	local task = b.task
	if task and BotBrain.inStance(task, g) then
		return "Stance", 0
	end
	local receiveAt = b.receiveAt
	if receiveAt and g >= receiveAt and g - receiveAt <= BotPose.receiveHold() then
		return "Stance", 0
	end
	if task and task.pressKind == "Set" then
		return "SetReady", 0
	end
	return "None", 0
end

return BotPose
