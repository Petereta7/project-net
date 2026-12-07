--!strict
-- T-136 (human 9:5x PM PST Nov 30, confirmed): a player calls his set (Quick / Medium / High) and the set goes to his
-- spot along the net. Pure maths shared by the server's call state (part 1, lane A) and the bot setter (part 2):
--   * SetCall.target: the net-line point in front of the caller: his lateral (world Z) clamped to the pins' line
--     (Court.halfWidth - Bot.PinInset, where the pin sets already sit), at the tempo's normal attack depth off the net
--     (Quick = the middle quick's Formations.MiddleNetDistance, Medium / High = the pins' Formations.PinNetDistance).
--     Never deep: the caller's own depth is ignored ("dont set really far back if the player is there").
--   * SetCall.order: the called tempo, then the nearest feasible fall-backs, slower first (the T-096 fall-back
--     direction: a slower set has more time to reach the spot). Quick -> Medium -> High, Medium -> High -> Quick,
--     High -> Medium -> Quick.
--   * SetCall.note: what the caller sees when the setter had to fall back ("Called Quick → Medium"); nil when the set
--     is the called tempo.
--   * SetCall.marker (T-230, A-215 item 4): where the teammates' blue disc goes: the floor under the point the bot setter
--     planned (Info.point: the depth and lateral it picked, T-223's tight set for a human), not SetCall.target's old depth.

local BotTeam = require("./BotTeam")
local Config = require("./Config")
local Court = require("./Court")
local Trajectory = require("./Trajectory")

local SetCall = {}

SetCall.TEMPOS = { "Quick", "Medium", "High" }

-- The team's active call (one per team, the server's; part 1). `caller` = the caller's UserId, `tempo` = the called
-- tempo (one of SetCall.TEMPOS).
export type Call = { caller: number, tempo: string }

-- What the bot setter made of a call (the set task's `call`, BotBrain): the called and the used tempo, the note, and
-- the planned set contact / touch power the tracking re-aims from (BotBrain.trackCall). T-223: `traj` = the ball the
-- setter meets (the before-the-point guard, T-238, re-builds the set on it) when the caller is a human hitter
-- (BotBrain.humanSet),
-- nil for a bot caller. T-230: `point` = the planned contact point (the set plan's target: X off the net, Y the arrival
-- height, Z the lateral) the marker is drawn under; nil when no tempo reached the spot. BotBrain.trackCall moves it.
export type Info = {
	caller: number,
	called: string,
	tempo: string,
	note: string?,
	contact: Vector3,
	at: number,
	power: number,
	traj: Trajectory.Trajectory?,
	point: Vector3?,
}

function SetCall.valid(tempo: any): boolean
	return tempo == "Quick" or tempo == "Medium" or tempo == "High"
end

-- The called tempo's distance off the net (studs).
function SetCall.depth(tempo: string): number
	local f = Config.Bot.Formations
	return if tempo == "Quick" then f.MiddleNetDistance else f.PinNetDistance
end

-- The furthest lateral (|world Z|) a called set goes to: the pins' line.
function SetCall.maxLateral(): number
	return Court.halfWidth() - Config.Bot.PinInset
end

-- The called set's point (the hitter's contact spot's XZ; Y = the standing root height like BotTeam.attackPoint, the
-- set planner picks the height) for a caller standing at `callerPos` on the court of X sign `side`.
function SetCall.target(side: number, callerPos: Vector3, tempo: string): Vector3
	local m = SetCall.maxLateral()
	return Vector3.new(side * SetCall.depth(tempo), BotTeam.STANDING_Y, math.clamp(callerPos.Z, -m, m))
end

local ORDER: { [string]: { string } } = {
	Quick = { "Quick", "Medium", "High" },
	Medium = { "Medium", "High", "Quick" },
	High = { "High", "Medium", "Quick" },
}

function SetCall.order(tempo: string): { string }
	return ORDER[tempo] or { tempo }
end

-- nil = the called tempo was set; "Called X → Y" = it fell back to Y; "Called X → no set" = no tempo reached the spot
-- (the setter made its own choice).
function SetCall.note(called: string, used: string?): string?
	if used == called then
		return nil
	end
	return `Called {called} → {used or "no set"}`
end

-- T-230: the marker for a call (the client's parsed `active`, SetCallRules.parseActive) with the caller's root at
-- `callerPos` (nil = not seen). Returns (disc, label): the floor point the blue disc is drawn at (nil = no disc) and the
-- point the label floats over.
--   * the setter planned a point -> the disc under it (the server re-sends it when the setter re-aims);
--   * T-237: no point (the call waits for our next set: the setter hasn't planned it yet, a human sets (A-232 below), or "Called
--     Quick → no set") -> no disc, the label only, over SetCall.target at the caller's lateral: on the caller's own
--     court (`side`), never theirs, wherever the ball is.
--   * A-232 (Q-180): no point, but the team's setter is a human (`human`) and the call can still change the live ball
--     (`open`, SetCallRules.replanNow on the server) -> the disc at SetCall.target, as before T-230: a human setter
--     never plans a point, and the disc is what tells him where to set. Out of that window the label only.
-- Mutation hooks (tests only): the disc at SetCall.target always (the pre-T-230 marker); `human` ignored.
SetCall._markerAtTargetForTests = false
SetCall._markerHumanIgnoredForTests = false
export type Marker = {
	side: number,
	tempo: string,
	note: string?,
	point: Vector3?,
	human: boolean?,
	open: boolean?,
}
function SetCall.marker(a: Marker, callerPos: Vector3?): (Vector3?, Vector3?)
	local p = a.point
	if p and not SetCall._markerAtTargetForTests then
		local at = Vector3.new(p.X, Court.FLOOR_Y, p.Z)
		return at, at
	end
	if callerPos == nil then
		return nil, nil
	end
	local t = SetCall.target(a.side, callerPos, a.tempo)
	local at = Vector3.new(t.X, Court.FLOOR_Y, t.Z)
	if SetCall._markerAtTargetForTests then
		return at, at
	end
	if a.human == true and a.open == true and not SetCall._markerHumanIgnoredForTests then
		return at, at
	end
	return nil, at
end

return SetCall
