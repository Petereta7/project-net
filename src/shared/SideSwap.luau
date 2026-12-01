--!strict
-- SideSwap (T-131 slice 2b): the live server's physical side swap after a set. Pure: no Instance access.
--
-- BotService labels every team by its COURT SIDE ("A" = -X, "B" = +X), as MatchSim does: the rally rules, the bots'
-- side signs, serverIdx, the serve memory and the log all read side labels. The humans' match team ("Team 1",
-- Rules match team "A") starts on side A; after every set the teams change sides (Rules.matchPoint flips
-- `swapped`), so a swap moves each team's state to the other label: every bot's team + side sign, the humans' side,
-- the rotation index, the per-side set count, the serve memory. A-119 (2): the swap happens during the SetBreak
-- (after the set's point pause), never mid-rally; a new match puts the humans back on side A (Rules.newMatch is
-- unswapped).

local BotBrain = require("./BotBrain")
local BotServe = require("./BotServe")
local Court = require("./Court")
local Rules = require("./Rules")
local Types = require("./Types")

type TeamId = Types.TeamId

local SideSwap = {}

-- The X sign of court side `team` (-1 = side A, +1 = side B).
function SideSwap.sign(team: string): number
	return BotBrain.sideSign(team)
end

-- The court side the humans' match team (Rules team "A") must stand on once the pause after a point of kind `pause`
-- is over: after a set the side Rules gives (the flipped `swapped`); after the match side A (the next match starts
-- unswapped); mid-set unchanged.
function SideSwap.target(m: Rules.Match, pause: string): TeamId
	if pause == "match" then
		return "A"
	end
	return Rules.sideOf(m, "A")
end

-- A { A, B } table with its two values exchanged (serverIdx, sets: the values follow their team to the other label).
function SideSwap.exchange<T>(t: { A: T, B: T }): { A: T, B: T }
	return { A = t.B, B = t.A }
end

-- The serve memory with each team's books moved to the other side label (BotServe.Memory is keyed by side label).
function SideSwap.memory(mem: BotServe.Memory): BotServe.Memory
	return {
		passes = { A = mem.passes.B, B = mem.passes.A },
		recent = { A = mem.recent.B, B = mem.recent.A },
	}
end

-- The fields of a bot body a swap rewrites (BotService's Body has these and more).
export type Body = {
	team: TeamId,
	side: number,
	slot: number,
	pos: Vector3,
	prevPos: Vector3,
	facing: Vector3,
	vel: Vector3,
	air: any,
	dive: any,
	chargeFrom: number?,
	spikeFrom: number?,
	press: any,
	stance: boolean,
	task: any,
	blockHeld: boolean,
	debugVel: any,
	debugJump: any,
}

-- Moves bot body `b` to the other side: team label + side sign flip, the body stands on its base spot of the new side
-- (BotBrain.baseSpot: the spot it spawns on there), facing the net, at rest (no flight, dive, charge, press or task:
-- the next rally start gives it its walk to the start spot). `teamSize` = players per side.
function SideSwap.swapBody(b: Body, teamSize: number)
	b.team = Rules.other(b.team :: any)
	b.side = SideSwap.sign(b.team)
	local spot = BotBrain.baseSpot(b.side, b.slot, teamSize)
	local p = Vector3.new(spot.X, BotBrain.STANDING_Y, spot.Z)
	b.pos, b.prevPos = p, p
	b.facing = BotBrain.netFacing(b.side)
	b.vel = Vector3.zero
	b.air, b.dive, b.chargeFrom, b.spikeFrom, b.press, b.task = nil, nil, nil, nil, nil, nil
	b.stance, b.blockHeld = false, false
	b.debugVel, b.debugJump = nil, nil
end

-- Where a human on the humans' team must be moved so it stands on side `sign` (+1 / -1), or nil = it stays. A human on
-- the other side (X * sign < 0) is turned 180° about the court centre, (x, z) -> (-x, -z), so its place relative to
-- its own court and the net is kept, then kept off the net wall (Court.clampOwnSide). `atSwap` = the set's swap: every
-- human on the other side moves (also one behind its old baseline, e.g. at the serve spot). Otherwise (a rally start: a
-- mid-match joiner or a respawn) only one inside the play area moves. A human on the net line (X 0: the off-court
-- spawn beside the antenna) never moves.
function SideSwap.humanSpot(pos: Vector3, sign: number, atSwap: boolean): Vector3?
	if pos.X * sign >= 0 then
		return nil
	end
	if not atSwap and not Court.inPlayArea(pos) then
		return nil
	end
	return Vector3.new(Court.clampOwnSide(-pos.X, sign), pos.Y, -pos.Z)
end

return SideSwap
