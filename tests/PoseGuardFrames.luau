--!strict
-- T-214 helper (not a spec): every pose the game draws, as clamped frames for PoseGuard (tests/PoseGuard.spec and
-- tools/pose_report). Segments:
--   * "pose: <Name>" / "pose: <Name> (mirrored)": every Config.Anim.Poses entry, clamped as BodyAnimator clamps it (the
--     spike cocking exception on SpikeCocked), one frame each;
--   * "<OneShot>": every non-additive one-shot from the hold it starts from in play (tests/AngleTimelines.START), sampled
--     at `fps` as BodyAnimator samples it (FlightSim.sampleShot), clamped;
--   * "Dive (right reach)" / "Dive (left reach)": tests/DiveSample's timeline at `fps`, clamped with the kick hip;
--   * "flight: <scenario>": the five §9 flights (tests/FlightSim) at `fps`, as BodyAnimator writes them.
-- Each frame: { t, pose, kickHip? }. Needs the Roblox datatypes as globals.

local AngleTimelines = require("./AngleTimelines")
local Config = require("../src/shared/Config") :: any
local DiveSample = require("./DiveSample")
local FlightSim = require("./FlightSim")
local PoseMath = require("../src/shared/PoseMath")

local PoseGuardFrames = {}

export type Frame = { t: number, pose: PoseMath.Pose, kickHip: string? }
export type Segment = { name: string, frames: { Frame } }

local ANIM = Config.Anim

local function sortedKeys(t: { [string]: any }): { string }
	local out: { string } = {}
	for k in t do
		table.insert(out, k)
	end
	table.sort(out)
	return out
end

-- The static poses (one frame each), mirrored too.
function PoseGuardFrames.poses(): { Segment }
	local out: { Segment } = {}
	for _, name in sortedKeys(ANIM.Poses) do
		local pose = PoseMath.expand(ANIM.Poses[name])
		local cocking = name == "SpikeCocked"
		table.insert(
			out,
			{ name = `pose: {name}`, frames = { { t = 0, pose = (PoseMath.clampPose(pose, cocking)) } } }
		)
		table.insert(out, {
			name = `pose: {name} (mirrored)`,
			frames = { { t = 0, pose = (PoseMath.clampPose(PoseMath.mirror(pose), cocking)) } },
		})
	end
	return out
end

-- Every non-additive one-shot at `fps`.
function PoseGuardFrames.oneShots(fps: number): { Segment }
	local out: { Segment } = {}
	for _, name in AngleTimelines.oneShotNames() do
		local def = ANIM.OneShots[name]
		local start = AngleTimelines.START[name]
		if not def.Additive and start then
			local from, hold = FlightSim.POSES[start.from], FlightSim.POSES[start.hold]
			local shot: FlightSim.Shot = { name = name, def = def, start = 0, from = from }
			local frames: { Frame } = {}
			local k = 0
			while true do
				local t = k / fps
				local sampled = FlightSim.sampleShot(shot, hold, t)
				table.insert(frames, { t = t, pose = (PoseMath.clampPose(sampled or hold, def.Cocking)) })
				if sampled == nil then
					break
				end
				k += 1
			end
			table.insert(out, { name = name, frames = frames })
		end
	end
	return out
end

-- The dive, both reach sides, at `fps`.
function PoseGuardFrames.dives(fps: number): { Segment }
	local out: { Segment } = {}
	for _, mirror in { false, true } do
		local tl = DiveSample.timeline(mirror)
		local frames: { Frame } = {}
		for k = 0, math.floor(tl.finish * fps + 1e-9) do
			local t = k / fps
			local pose, kickHip = DiveSample.pose(tl, t)
			table.insert(frames, { t = t, pose = pose, kickHip = kickHip })
		end
		table.insert(
			out,
			{ name = if mirror then "Dive (left reach)" else "Dive (right reach)", frames = frames }
		)
	end
	return out
end

-- The §9 flights at `fps`.
function PoseGuardFrames.flights(fps: number): { Segment }
	local out: { Segment } = {}
	local saved = FlightSim.FPS
	FlightSim.FPS = fps
	local ok, err = pcall(function()
		for _, scn in FlightSim.scenarios() do
			local frames: { Frame } = {}
			for _, f in FlightSim.run(scn) do
				table.insert(frames, { t = f.t, pose = f.pose })
			end
			table.insert(out, { name = `flight: {scn.name}`, frames = frames })
		end
	end)
	FlightSim.FPS = saved
	assert(ok, err)
	return out
end

-- All of the above.
function PoseGuardFrames.all(fps: number): { Segment }
	local out: { Segment } = {}
	for _, group in { PoseGuardFrames.poses(), PoseGuardFrames.oneShots(fps), PoseGuardFrames.dives(fps) } do
		for _, s in group do
			table.insert(out, s)
		end
	end
	for _, s in PoseGuardFrames.flights(fps) do
		table.insert(out, s)
	end
	return out
end

return PoseGuardFrames
