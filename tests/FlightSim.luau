--!strict
-- T-076 §9 flight harness (not a spec; used by tests/Flight.spec.luau): a whole jump from take-off to touchdown at 60 fps,
-- composed the way BodyAnimator.stepCharacter does it with Config defaults:
--   * the root's vertical speed from the float jump (gravity g, cut c inside the window w = JumpMath.windowFromTime);
--   * the hold: Airborne = PoseMath.flightPose(rise / hang / fall, vy, Flight.FullVy), or a scenario hold (SpikeCharge built
--     by PoseMath.spikeWindupPose (T-078), Block, SetReady), switched with the same QuadOut blend from the previous hold (Anim.BlendIn, the spike
--     cocking Anim.SpikeCockBlend);
--   * one-shots sampled like sampleOneShot ("@from" = the output when the shot started, "@hold" = this frame's hold,
--     PoseMath.activeKeys for the T-071 dial, sampleKeys with the shot's Delays / Easing / Ends / Slerp) and the R-019
--     UpperBodyYieldsTo mask; additive shots (BlockPress) on top;
--   * PoseMath.flightDrift on the output, weight settling 0 -> 1 over Flight.Blend from take-off.
-- Not modelled: the head look-at (it replaces the pose's Neck with a smoothed look toward the ball) and the T-056
-- §11 layers on the floor. Speeds are measured like tests/DiveSample (rotation between frames of the §8-clamped joint).

local Config = require("../src/shared/Config") :: any
local JumpMath = require("../src/shared/JumpMath")
local PoseMath = require("../src/shared/PoseMath")

local FlightSim = {}

FlightSim.FPS = 60
FlightSim.STILL_SPEED = 5 -- deg/s (T-066 rule: one frame below it is a turnaround, two is a frozen joint)
FlightSim.MAX_JUMP = 600 -- deg/s change between frames
-- §9: every upper-body joint and the hips / knees.
FlightSim.JOINTS = {
	"Root",
	"Waist",
	"Neck",
	"LeftShoulder",
	"RightShoulder",
	"LeftElbow",
	"RightElbow",
	"LeftWrist",
	"RightWrist",
	"LeftHip",
	"RightHip",
	"LeftKnee",
	"RightKnee",
}

local ANIM = Config.Anim
local POSES: { [string]: PoseMath.Pose } = {}
for name, def in ANIM.Poses do
	POSES[name] = PoseMath.expand(def)
end
FlightSim.POSES = POSES
local FLIGHT: PoseMath.FlightPoses =
	{ rise = POSES.FlightRise, hang = POSES.Airborne, fall = POSES.FlightFall }

local function tune(path: string): number
	local node: any = Config
	for part in string.gmatch(path, "[^%.]+") do
		node = node[part]
	end
	return node :: number
end

local function driftParams(): PoseMath.FlightDriftParams
	local f = ANIM.Flight
	return { Amp = f.Amp, Rate = f.Rate, HingeRate = f.HingeRate, HingeMax = f.HingeMax }
end

-- Vertical speed through a floated jump to apex `height` (flat ground). Returns vy per frame until touchdown.
-- T-241: `running` = a running jump (its own float, Jump.RunFloatGravityCut).
function FlightSim.vyFrames(height: number, running: boolean?): { number }
	local g = 196.2
	local c = if running then Config.Jump.RunFloatGravityCut else Config.Jump.FloatGravityCut
	local w = JumpMath.windowFromTime(Config.Jump.FloatTime, g, c)
	local v = math.sqrt(2 * g * JumpMath.launchHeight(height, g, w, c))
	local dt = 1 / FlightSim.FPS
	local y = 0
	local out = {}
	repeat
		table.insert(out, v)
		local sub = 8
		for _ = 1, sub do
			local a = if math.abs(v) < w then -g * (1 - c) else -g
			v += a * dt / sub
			y += v * dt / sub
		end
	until y <= 0
	return out
end

export type Event = {
	at: number | "apex", -- s after take-off, or the first frame with vy <= 0
	hold: string?, -- "Airborne" | "SpikeCharge" | "Block" | "SetReady"
	shot: string?,
}
export type Scenario = {
	name: string,
	height: number,
	takeoff: string, -- the take-off one-shot
	from: PoseMath.Pose, -- the output on the take-off frame (the jump dip)
	events: { Event },
	cocking: boolean?,
	running: boolean?, -- T-241: a running jump (its own float)
}

export type Shot = { name: string, def: any, start: number, from: PoseMath.Pose }

local function sampleShot(shot: Shot, hold: PoseMath.Pose, t: number): PoseMath.Pose?
	local def = shot.def
	local named = PoseMath.activeKeys(def.Keys, def.Exaggerate, tune)
	local s = t - shot.start
	if s >= named[#named].t then
		return nil
	end
	local keys: { PoseMath.Key } = {}
	for i, k in named do
		local pose: PoseMath.Pose
		if k.pose == "@from" then
			pose = shot.from
		elseif k.pose == "@hold" then
			pose = hold
		elseif k.pose == "@zero" then
			pose = {}
		else
			pose = POSES[k.pose]
			local scaled = def.Exaggerate and def.Exaggerate[k.pose]
			if scaled then
				pose = PoseMath.exaggerate(POSES[scaled.from], pose, tune(scaled.tune))
			end
		end
		keys[i] = { t = k.t, pose = pose }
	end
	local fast: { [string]: number }? = nil
	if def.FastJoints then -- T-077, as BodyAnimator.fastSpeeds
		local speeds: { [string]: number } = {}
		for name, key in def.FastJoints do
			speeds[name] = tune(key)
		end
		fast = speeds
	end
	return PoseMath.sampleKeys(
		keys,
		s,
		def.Delays,
		def.Easing,
		def.Ends,
		def.Slerp,
		fast,
		def.FastJointsScaleDelays,
		PoseMath.keyTimeOf(named, def.FastUntil)
	)
end

-- T-110 part B: the same sampler for tests/AngleTimelines (one-shots on their own, outside a flight).
FlightSim.sampleShot = sampleShot

export type Frame = { t: number, vy: number, pose: PoseMath.Pose, hold: string, shot: string? }

-- Every frame of the scenario's flight, take-off frame first, the last airborne frame last.
function FlightSim.run(scn: Scenario): { Frame }
	local dt = 1 / FlightSim.FPS
	local vys = FlightSim.vyFrames(scn.height, scn.running)
	local holdName = "Airborne"
	local holdFrom: PoseMath.Pose = scn.from
	local holdSwitch, holdBlend = 0, ANIM.BlendIn
	local hold: PoseMath.Pose = scn.from
	local output: PoseMath.Pose = scn.from
	local shot: Shot? = { name = scn.takeoff, def = ANIM.OneShots[scn.takeoff], start = 0, from = scn.from }
	local additive: Shot? = nil
	local amp = 0
	local done: { [number]: boolean } = {}
	local frames: { Frame } = {}
	for i, vy in vys do
		local t = (i - 1) * dt
		for e, ev in scn.events do
			local due = if ev.at == "apex" then vy <= 0 else t >= (ev.at :: number) - 1e-9
			if not done[e] and due then
				done[e] = true
				if ev.hold and ev.hold ~= holdName then
					holdFrom = hold
					holdName = ev.hold
					holdSwitch = t
					holdBlend = if holdName == "SpikeCharge" then ANIM.SpikeCockBlend else ANIM.BlendIn
				end
				if ev.shot then
					local def = ANIM.OneShots[ev.shot]
					local s: Shot = { name = ev.shot, def = def, start = t, from = output }
					if def.Additive then
						additive = s
					else
						shot = s
					end
				end
			end
		end
		local target: PoseMath.Pose
		if holdName == "SpikeCharge" then
			target = POSES.SpikeCocked -- T-078: the whole cocked pose; the blend below builds the upper body with time
		elseif holdName == "Airborne" then
			target = PoseMath.flightPose(FLIGHT, vy, ANIM.Flight.FullVy)
		else
			target = POSES[holdName]
		end
		local k = PoseMath.ease("QuadOut", (t - holdSwitch) / math.max(holdBlend, 1e-3))
		hold = if holdName == "SpikeCharge"
			then PoseMath.spikeWindupPose(
				holdFrom,
				target,
				k,
				PoseMath.spikeWindupWeight(
					t - holdSwitch,
					holdBlend,
					ANIM.SpikeWindupFirst,
					ANIM.SpikeWindupTime
				),
				ANIM.OneShots.Spike.Slerp,
				PoseMath.spikeWindupWeight( -- T-184: the hitting arm's own wind-up (BodyAnimator's SpikeCharge hold)
					t - holdSwitch,
					holdBlend,
					ANIM.SpikeWindupFirstArm,
					ANIM.SpikeWindupTime
				)
			)
			else PoseMath.lerpPose(holdFrom, target, k)
		local out = hold
		local running = shot
		if running then
			local sampled = sampleShot(running, hold, t)
			if sampled then
				if PoseMath.yieldsUpperBody(running.def.UpperBodyYieldsTo, holdName) then
					sampled = PoseMath.maskUpperBody(sampled, hold)
				end
				out = sampled
			else
				shot = nil
			end
		end
		local add = additive
		if add then
			local delta = sampleShot(add, hold, t)
			if delta then
				out = PoseMath.addRaw(out, delta)
			else
				additive = nil
			end
		end
		output = out
		-- BodyAnimator settles the weight before adding the layer, so the take-off frame already has dt / Blend of it.
		amp = PoseMath.settle(amp, 1, dt, ANIM.Flight.Blend)
		local pose = PoseMath.addRaw(out, PoseMath.flightDrift(t, 0, amp, 1, driftParams()))
		table.insert(frames, {
			t = t,
			vy = vy,
			pose = (PoseMath.clampPose(pose, scn.cocking)),
			hold = holdName,
			shot = if shot then shot.name else nil,
		})
	end
	return frames
end

local function angleBetween(name: string, a: PoseMath.JointPose?, b: PoseMath.JointPose?): number
	local ca = PoseMath.toCFrame(name, a or {})
	local cb = PoseMath.toCFrame(name, b or {})
	local _, angle = (ca.Rotation:Inverse() * cb.Rotation):ToAxisAngle()
	return math.deg(math.abs(angle))
end

export type Report = {
	stillRun: { [string]: number }, -- longest run of consecutive frames slower than STILL_SPEED
	stillAt: { [string]: number },
	maxJump: { [string]: number },
	maxJumpAt: { [string]: number },
	-- the same over the frames where no one-shot runs (the flight hold + drift, incl. the frame a shot hands over to it)
	holdJump: { [string]: number },
	holdJumpAt: { [string]: number },
	airTime: number,
}

function FlightSim.report(frames: { Frame }): Report
	local rep: Report = {
		stillRun = {},
		stillAt = {},
		maxJump = {},
		maxJumpAt = {},
		holdJump = {},
		holdJumpAt = {},
		airTime = frames[#frames].t,
	}
	local run: { [string]: number } = {}
	local prevSpeed: { [string]: number } = {}
	local dt = 1 / FlightSim.FPS
	for i = 2, #frames do
		local a, b = frames[i - 1].pose, frames[i].pose
		for _, name in FlightSim.JOINTS do
			local speed = angleBetween(name, a[name], b[name]) / dt
			run[name] = if speed < FlightSim.STILL_SPEED then (run[name] or 0) + 1 else 0
			if run[name] > (rep.stillRun[name] or 0) then
				rep.stillRun[name], rep.stillAt[name] = run[name], frames[i].t
			end
			local before = prevSpeed[name]
			if before then
				local jump = math.abs(speed - before)
				if jump > (rep.maxJump[name] or 0) then
					rep.maxJump[name], rep.maxJumpAt[name] = jump, frames[i].t
				end
				if
					frames[i].shot == nil
					and frames[i - 1].shot == nil
					and jump > (rep.holdJump[name] or 0)
				then
					rep.holdJump[name], rep.holdJumpAt[name] = jump, frames[i].t
				end
			end
			prevSpeed[name] = speed
		end
	end
	return rep
end

-- The five §9 flights: a plain jump, a spike, a feint, a set in the air and a block.
function FlightSim.scenarios(): { Scenario }
	local dip = PoseMath.dipPose(POSES.Dip, 1)
	local approachDip = PoseMath.addRaw(dip, POSES.Approach)
	local j = Config.Jump
	return {
		{
			name = "plain jump (standing full)",
			height = j.MaxHeight,
			takeoff = "Takeoff",
			from = dip,
			events = {},
		},
		{ name = "plain jump (tap)", height = j.MinHeight, takeoff = "Takeoff", from = dip, events = {} },
		{
			name = "spike (running full)",
			height = j.RunMaxHeight,
			running = true, -- T-241
			takeoff = "ApproachTakeoff",
			from = approachDip,
			cocking = true,
			events = {
				{ at = 0.05, hold = "SpikeCharge" },
				{ at = "apex", hold = "Airborne", shot = "Spike" },
			},
		},
		{
			name = "feint (running full)",
			height = j.RunMaxHeight,
			running = true, -- T-241
			takeoff = "ApproachTakeoff",
			from = approachDip,
			cocking = true,
			events = {
				{ at = 0.05, hold = "SpikeCharge" },
				{ at = "apex", hold = "Airborne", shot = "Feint" },
			},
		},
		{
			name = "jump set (standing full)",
			height = j.MaxHeight,
			takeoff = "Takeoff",
			from = dip,
			events = {
				{ at = 0.1, hold = "SetReady" },
				{ at = "apex", hold = "Airborne", shot = "Set" },
			},
		},
		{
			name = "block (standing full, at the net)",
			height = j.MaxHeight,
			takeoff = "BlockTakeoff",
			from = dip,
			events = {
				{ at = 0.05, hold = "Block" },
				{ at = "apex", shot = "BlockPress" },
			},
		},
	}
end

return FlightSim
