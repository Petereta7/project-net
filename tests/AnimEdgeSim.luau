--!strict
-- R-031 animation-transition harness (not a spec; used by tests/AnimEdges.spec.luau): drives the animator's take-off /
-- landing edge rules (PoseMath.jumpEdgeStep / jumpEdgeEvent, exactly what BodyAnimator calls) frame by frame at Sim.FPS
-- (60; T-079 also 30 and 144 via Sim.setFps).
--
-- Per frame k: [hook "before": the local Humanoid Jumping event, input phase] -> PreSimulation (jumpEdgeStep reads the
-- floor) -> [hook "after": a deferred StateChanged resumed after PreSimulation] -> physics. Which order Roblox uses is
-- what the Studio pass decides, so every row runs both.
--
-- World: the character is in the air from frame 1 (a previous jump with its take-off one-shot, or a walk-off fall);
-- the first frame whose input phase / PreSimulation reads the floor is `touchdown`. Space is held from the air (T-072 e
-- starts the charge on the touchdown frame) and released at `release`: a release before `touchdown` is in the air and
-- launches nothing; a release on the floor fires Jumping on that frame and the root leaves the floor FLOOR_LAG frames
-- later (R-029 measured 2–3).

local PoseMath = require("../src/shared/PoseMath")

local Sim = {}

Sim.FPS = 60
Sim.DT = 1 / 60
Sim.FLOOR_LAG = 2

-- T-079 class F: run at another frame rate. FLOOR_LAG stays ≈ 2 / 60 s (whole frames, at least 1).
function Sim.setFps(fps: number)
	Sim.FPS = fps
	Sim.DT = 1 / fps
	Sim.FLOOR_LAG = math.max(1, math.round(2 * fps / 60))
end

Sim.LAUNCH_VY = 1
Sim.LAND_MIN_AIR = 0.2

export type Scenario = {
	frames: number,
	touchdown: number,
	release: number?,
	previous: "jump" | "fall",
	hook: "before" | "after",
}
export type Shot = { frame: number, name: string }
export type Result = { shots: { Shot }, rendered: { [number]: string } } -- rendered: the last shot started in a frame

function Sim.run(scn: Scenario): Result
	local e = PoseMath.newJumpEdge()
	local shots: { Shot } = {}
	local rendered: { [number]: string } = {}
	local launchAt: number? = nil -- first frame the floor reads Air again after our release

	local function floorAir(k: number): boolean
		if launchAt and k >= launchAt then
			return true
		end
		return k >= 1 and k < scn.touchdown
	end
	local function vy(k: number): number
		if launchAt and k >= launchAt then
			return 50
		end
		return if floorAir(k) then -30 else 0
	end
	local function shot(k: number, name: string)
		table.insert(shots, { frame = k, name = name })
		rendered[k] = name
	end
	local function jumping(k: number, t: number)
		local takeoff = PoseMath.jumpEdgeEvent(e, floorAir(k), t)
		if takeoff then
			shot(k, "Takeoff")
		end
	end

	for k = 0, scn.frames do
		local t = k * Sim.DT
		-- the previous jump: its Jumping event on the floor at frame 0
		local event = (k == 0 and scn.previous == "jump")
			or (scn.release ~= nil and k == scn.release and not floorAir(k))
		if event and k == scn.release then
			launchAt = k + Sim.FLOOR_LAG
		end
		if event and scn.hook == "before" then
			jumping(k, t - Sim.DT / 2)
		end
		local s = PoseMath.jumpEdgeStep(e, floorAir(k), t, vy(k), Sim.LAUNCH_VY, Sim.LAND_MIN_AIR)
		if s then
			shot(k, s)
		end
		if event and scn.hook == "after" then
			jumping(k, t + Sim.DT / 4)
		end
	end
	return { shots = shots, rendered = rendered }
end

function Sim.frames(r: Result, name: string, from: number?): { number }
	local out = {}
	for _, s in r.shots do
		if s.name == name and s.frame >= (from or 0) then
			table.insert(out, s.frame)
		end
	end
	return out
end

-- frames whose rendered (last-started) one-shot is `name`
function Sim.renderedFrames(r: Result, name: string, from: number?): { number }
	local out = {}
	for k, n in r.rendered do
		if n == name and k >= (from or 0) then
			table.insert(out, k)
		end
	end
	table.sort(out)
	return out
end

return Sim
