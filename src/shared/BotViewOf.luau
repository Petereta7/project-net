--!strict
-- R-165 (step 2): the one builder of a bot's planner view (BotBrain.BotView). BotService's view() and MatchSim's view()
-- both call it with what each reads for the body, so the game and the sim hand the planner (jumpSetCandidates, the
-- set choice, every reach test) the same fields from the same state. Pure.
--
--   BotViewOf.view(s)   the view of source `s`: `busy` = diving, charging a jump or in the air; `zoneUntil` nil when
--                       the replicated / simulated Zone end is nil or <= 0 (BotService reads NetZoneUntil, 0 when no
--                       Zone; MatchSim reads Zone.activeUntilAt, nil when none: both mean "no Zone").
--                       A-153(b): `vy` = the root's vertical speed now (visible: everyone sees a body rise), passed only
--                       while airborne (nil on the ground); BotBrain.predictContact reads the jump from it.

local BotViewOf = {}

export type Source = {
	id: number,
	team: string,
	side: number,
	pos: Vector3,
	facing: Vector3,
	air: boolean, -- on a jump arc
	dive: boolean, -- diving / recovering
	charging: boolean, -- charging a jump on the ground
	stamina: number,
	role: string,
	slot: number,
	position: number?,
	human: boolean?,
	zoneUntil: number?,
	vy: number?, -- A-153(b): vertical root speed (studs/s) while airborne; nil = not given
	run: boolean?, -- T-241: that jump is a running jump (its own float); nil = standing
}

export type View = {
	id: number,
	team: string,
	side: number,
	pos: Vector3,
	facing: Vector3,
	airborne: boolean,
	busy: boolean,
	stamina: number,
	role: string,
	slot: number,
	position: number?,
	human: boolean?,
	zoneUntil: number?,
	vy: number?,
	run: boolean?,
}

function BotViewOf.view(s: Source): View
	local z = s.zoneUntil
	return {
		id = s.id,
		team = s.team,
		side = s.side,
		pos = s.pos,
		facing = s.facing,
		airborne = s.air,
		busy = s.dive or s.charging or s.air,
		stamina = s.stamina,
		role = s.role,
		slot = s.slot,
		position = s.position,
		human = s.human,
		zoneUntil = if z ~= nil and z > 0 then z else nil,
		vy = if s.air then s.vy else nil,
		run = if s.air and s.run then true else nil, -- T-241
	}
end

return table.freeze(BotViewOf)
