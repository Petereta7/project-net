--!strict
-- Rules (T-011, GDD 3.13). Pure: no Instance / `game` access. Players are opaque ids (UserId) + team.
--
-- Rally: touch counting per side (block excluded), double touch (except after the player's own block and in 1v1),
-- who wins a point when the ball lands / goes out / hits the antenna. Score: points to win a set (win by 2) and
-- sets to win a match (best of N).
--
-- A serve's first trajectory carries `serve = true`; the caller maps that to `kind = "Serve"` (floater and jump
-- serve alike). The serve isn't a team touch: possession = servingTeam, touches = 0, but the server is the last
-- toucher, so the serving player touching it again is a double touch.
-- A-037 (T-048): the serve must go straight over. `serveLive` is set by the Serve and cleared by the first touch from
-- the other team; any serving-team touch while it is set (the server too, ahead of DoubleTouch) faults "ServeTouch".
--
-- Config is injectable for tests (`cfg` argument); default is Config.Rules.

local Config = require("./Config")
local Types = require("./Types")

type TeamId = Types.TeamId
type TouchKind = Types.TouchKind

export type RulesConfig = {
	MaxTouches: number,
	PointsToWinSet: number,
	WinBy: number,
}

export type RallyState = {
	possession: TeamId?, -- team that touched last (the side the ball "belongs" to)
	touches: number, -- team touches by `possession` this possession (blocks and the serve don't count)
	lastToucher: number?,
	lastWasBlock: boolean,
	servingTeam: TeamId,
	serveLive: boolean, -- A-037: the serve has not been played by the receiving team yet
}

export type Score = { A: number, B: number }

-- "In": landed inside the court; "Out": landed outside; "Antenna": hit the antenna / crossed outside it.
export type LandReason = "In" | "Out" | "Antenna"

export type Fault = "FourTouches" | "DoubleTouch" | "ServeTouch"

local Rules = {}

local function cfgOf(cfg: RulesConfig?): RulesConfig
	return cfg or (Config.Rules :: any)
end

function Rules.other(team: TeamId): TeamId
	return if team == "A" then "B" else "A"
end

function Rules.newRally(servingTeam: TeamId): RallyState
	return {
		possession = nil,
		touches = 0,
		lastToucher = nil,
		lastWasBlock = false,
		servingTeam = servingTeam,
		serveLive = false,
	}
end

-- Applies one touch. On a fault the state is left unchanged and `(false, fault)` is returned; the faulting team
-- is `team` (Rules.faultWinner(team) gives the point winner).
function Rules.applyTouch(
	state: RallyState,
	playerId: number,
	team: TeamId,
	kind: TouchKind,
	isOneVsOne: boolean,
	cfg: RulesConfig?
): (boolean, Fault?)
	local c = cfgOf(cfg)
	local isBlock = kind == "Block"

	if kind == "Serve" then
		state.possession = state.servingTeam
		state.touches = 0
		state.lastToucher = playerId
		state.lastWasBlock = false
		state.serveLive = true
		return true, nil
	end

	if state.serveLive then
		if team == state.servingTeam then
			return false, "ServeTouch" -- A-037: the serving team can't play its own serve
		end
		state.serveLive = false
	end

	if state.possession ~= team then
		-- Other team touched last (or the ball just came over): possession switches.
		state.possession = team
		state.touches = if isBlock then 0 else 1
		state.lastToucher = playerId
		state.lastWasBlock = isBlock
		return true, nil
	end

	-- Same team as the last touch.
	if not isOneVsOne and state.lastToucher == playerId and not state.lastWasBlock then
		return false, "DoubleTouch"
	end
	local touches = if isBlock then state.touches else state.touches + 1
	if touches > c.MaxTouches then
		return false, "FourTouches"
	end
	state.touches = touches
	state.lastToucher = playerId
	state.lastWasBlock = isBlock
	return true, nil
end

-- Point winner when the ball lands. In -> the team on the other side of where it landed wins.
-- Out / Antenna -> the team that touched last (possession) loses; before any touch that's the serving team.
function Rules.pointWinner(
	state: RallyState,
	landedSide: TeamId,
	landedIn: boolean,
	reason: LandReason?
): TeamId
	if landedIn and reason ~= "Out" and reason ~= "Antenna" then
		return Rules.other(landedSide)
	end
	return Rules.other(state.possession or state.servingTeam)
end

-- Point winner after a fault (applyTouch, net touch, foot fault): the faulting team loses.
function Rules.faultWinner(faultingTeam: TeamId): TeamId
	return Rules.other(faultingTeam)
end

function Rules.newScore(): Score
	return { A = 0, B = 0 }
end

-- Adds a point; returns the set winner once a team has PointsToWinSet and leads by WinBy, else nil.
function Rules.addPoint(score: Score, team: TeamId, cfg: RulesConfig?): TeamId?
	local c = cfgOf(cfg)
	score[team] += 1
	local own = score[team]
	local opp = score[Rules.other(team)]
	if own >= c.PointsToWinSet and own - opp >= c.WinBy then
		return team
	end
	return nil
end

-- Sets won per team -> match winner for a best-of-`bestOf` match, else nil.
function Rules.matchWinner(sets: Score, bestOf: number): TeamId?
	local need = bestOf // 2 + 1
	if sets.A >= need then
		return "A"
	elseif sets.B >= need then
		return "B"
	end
	return nil
end

return Rules
