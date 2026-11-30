--!strict
-- R-117: StuckDetect on a MatchSim (a test / tool helper). `attach` chains onto sim.onFrame and pushes one sample per
-- body per frame: the rally is live (not ended, no Stillpoint freeze) and the body is free to move (not in the air,
-- diving, charging a jump, holding the serve or passive), the goal = its task's goal, goalAt = its task's goalAt
-- (R-125's on-schedule exemption).

local MatchSim = require("./MatchSim")
local StuckDetect = require("../src/shared/StuckDetect")

local StuckSim = {}

-- Whether body `b` is free to move on its own this frame (the detector's `live`, with the rally's).
function StuckSim.free(b: MatchSim.Bot): boolean
	return b.air == nil
		and b.dive == nil
		and b.chargeFrom == nil
		and b.serveHoldFrom == nil
		and not b.passive
		and not (b :: any).idle
end

function StuckSim.attach(sim: MatchSim.Sim, d: StuckDetect.Detector)
	local prev = sim.onFrame
	local seen: { [number]: boolean } = {}
	sim.onFrame = function(s: MatchSim.Sim)
		if prev then
			prev(s)
		end
		local live = s.ended == nil and s.freeze == nil
		local now: { [number]: boolean } = {}
		for _, b in s.bots do
			now[b.id] = true
			local task = b.task
			StuckDetect.push(
				d,
				b.id,
				s.game,
				b.pos,
				if task then task.goal else nil,
				live and StuckSim.free(b),
				if task then { task = task.kind, rally = s.rallyNo, team = b.team, slot = b.slot } else nil,
				if task then task.goalAt else nil
			)
		end
		for id in seen do
			if not now[id] then
				StuckDetect.reset(d, id) -- the body left (a role hand-off)
			end
		end
		seen = now
	end
end

return StuckSim
