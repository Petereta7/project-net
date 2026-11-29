--!strict
-- T-110 part B helper (not a spec): the game's own animation timelines as joint-angle series for tests/AngleSpikes, at
-- any frame rate. Each frame's pose is the §8-clamped PoseMath pose (sheet degrees per joint axis); a row has
-- `t` and "<Joint>.<axis>" = degrees for every joint the pose names. Sources:
--   * every Config.Anim one-shot, sampled the way BodyAnimator / tests/FlightSim sample it (FlightSim.sampleShot:
--     "@from" / "@hold" / "@zero", the T-071 dial, Delays / Easing / Ends / Slerp / FastJoints), from the hold it
--     starts from in play (START below, as tools/oneshot_harness forces it) until its last key, then one frame of the
--     hold. Additive shots (BlockPress, SplitStep) are the delta on their own;
--   * the dive (DivePhases: tests/DiveSample's spline + clamp), both reach sides;
--   * the five §9 flights (tests/FlightSim.scenarios: take-off, holds, the spike / feint / set / block shots, drift).
-- Needs the Roblox datatypes as globals.

local Config = require("../src/shared/Config") :: any
local DiveSample = require("./DiveSample")
local FlightSim = require("./FlightSim")
local PoseMath = require("../src/shared/PoseMath")

local AngleTimelines = {}

local ANIM = Config.Anim
local POSES = FlightSim.POSES

-- one-shot -> { from = the pose it starts from, hold = the hold underneath } (pose names; nil = additive / no hold)
AngleTimelines.START = {
	Receive = { from = "Stance", hold = "Stance" },
	Set = { from = "SetReady", hold = "SetReady" },
	BackSet = { from = "SetReady", hold = "SetReady" },
	Takeoff = { from = "Dip", hold = "Airborne" },
	ApproachTakeoff = { from = "Dip", hold = "Airborne" },
	Landing = { from = "Airborne", hold = "Ready" },
	BlockTakeoff = { from = "BlockReady", hold = "Block" },
	BlockLanding = { from = "Block", hold = "Ready" },
	Spike = { from = "SpikeCocked", hold = "Airborne" },
	Feint = { from = "SpikeCocked", hold = "Airborne" },
	ServeToss = { from = "ServeHold", hold = "ServeHold" },
	Serve = { from = "ServeTossUp", hold = "Ready" },
	JumpServeToss = { from = "ServeHold", hold = "Ready" },
} :: { [string]: { from: string, hold: string } }

local AXES = { "pitch", "yaw", "roll" }

local function wrapNear(x: number, ref: number): number
	return ref + ((x - ref + 180) % 360 - 180)
end

-- One frame's row. A rotation has two Euler triples in toCFrame's yaw-roll-pitch order, (p, r, y) and
-- (p + 180, 180 - r, y + 180) (also in the sheet convention: the side signs only flip r / y mod 360), and fromCFrame /
-- slerpJoint may hand back either. BodyAnimator writes the CFrame, so a branch change isn't on screen; with `prev`
-- (the previous frame's row) each joint takes the triple nearest it, every axis unwrapped within 180, so the series
-- measures the rotation the player sees.
function AngleTimelines.row(t: number, pose: PoseMath.Pose, prev: { [string]: any }?): { [string]: any }
	local r: { [string]: any } = { t = t }
	for _, joint in PoseMath.Joints do
		local jp = pose[joint] :: any
		if not jp then
			continue
		end
		local p, ro, y = jp.pitch or 0, jp.roll or 0, jp.yaw or 0
		local pp = if prev then prev[`{joint}.pitch`] else nil
		if prev and pp ~= nil then
			local pr, py = prev[`{joint}.roll`] :: number, prev[`{joint}.yaw`] :: number
			local best, bestD = { p, ro, y }, math.huge
			for _, c in { { p, ro, y }, { p + 180, 180 - ro, y + 180 } } do
				local q = { wrapNear(c[1], pp), wrapNear(c[2], pr), wrapNear(c[3], py) }
				local d = (q[1] - pp) ^ 2 + (q[2] - pr) ^ 2 + (q[3] - py) ^ 2
				if d < bestD then
					best, bestD = q, d
				end
			end
			p, ro, y = best[1], best[2], best[3]
		end
		r[`{joint}.pitch`] = p
		r[`{joint}.roll`] = ro
		r[`{joint}.yaw`] = y
	end
	return r
end

-- Rows for consecutive frames (each continuous with the one before).
function AngleTimelines.rows(frames: { { t: number, pose: PoseMath.Pose } }): { { [string]: any } }
	local out = {}
	for i, f in frames do
		out[i] = AngleTimelines.row(f.t, f.pose, out[i - 1])
	end
	return out
end

-- Every one-shot name, sorted.
function AngleTimelines.oneShotNames(): { string }
	local out: { string } = {}
	for name in ANIM.OneShots do
		table.insert(out, name)
	end
	table.sort(out)
	return out
end

function AngleTimelines.oneShot(name: string, fps: number): { { [string]: any } }
	local def = ANIM.OneShots[name]
	assert(def, `AngleTimelines: no one-shot {name}`)
	local start = AngleTimelines.START[name]
	local empty: PoseMath.Pose = {}
	local from = if def.Additive or not start then empty else POSES[start.from]
	local hold = if def.Additive or not start then empty else POSES[start.hold]
	local shot: FlightSim.Shot = { name = name, def = def, start = 0, from = from }
	local frames = {}
	local k = 0
	while true do
		local t = k / fps
		local sampled = FlightSim.sampleShot(shot, hold, t)
		local pose = sampled or hold
		if not def.Additive then
			pose = (PoseMath.clampPose(pose, def.Cocking))
		end
		table.insert(frames, { t = t, pose = pose })
		if sampled == nil then
			break
		end
		k += 1
	end
	return AngleTimelines.rows(frames)
end

function AngleTimelines.dive(mirror: boolean, fps: number): { { [string]: any } }
	local tl = DiveSample.timeline(mirror)
	local frames = {}
	local n = math.floor(tl.finish * fps + 1e-9)
	for k = 0, n do
		local t = k / fps
		table.insert(frames, { t = t, pose = (DiveSample.pose(tl, t)) })
	end
	return AngleTimelines.rows(frames)
end

function AngleTimelines.flights(fps: number): { [string]: { { [string]: any } } }
	local saved = FlightSim.FPS
	FlightSim.FPS = fps
	local out: { [string]: { { [string]: any } } } = {}
	local ok, err = pcall(function()
		for _, scn in FlightSim.scenarios() do
			out[`flight: {scn.name}`] = AngleTimelines.rows(FlightSim.run(scn) :: any)
		end
	end)
	FlightSim.FPS = saved
	assert(ok, err)
	return out
end

-- Every timeline at `fps` in the AngleSpikes input format (segment names end in "@<fps>").
function AngleTimelines.all(fps: number): { fps: number, segments: { [string]: { { [string]: any } } } }
	local segs: { [string]: { { [string]: any } } } = {}
	for _, name in AngleTimelines.oneShotNames() do
		segs[`{name}@{fps}`] = AngleTimelines.oneShot(name, fps)
	end
	segs[`Dive (right reach)@{fps}`] = AngleTimelines.dive(false, fps)
	segs[`Dive (left reach)@{fps}`] = AngleTimelines.dive(true, fps)
	for name, rows in AngleTimelines.flights(fps) do
		segs[`{name}@{fps}`] = rows
	end
	return { fps = fps, segments = segs }
end

return AngleTimelines
