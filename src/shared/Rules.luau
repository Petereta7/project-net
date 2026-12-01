--!strict
-- Rules (T-011, GDD 3.13). Pure: no Instance / `game` access. Players are opaque ids (UserId) + team.
--
-- Rally: touch counting per side (block excluded), double touch (except after the player's own block and in 1v1),
-- who wins a point when the ball lands / goes out / hits the antenna. Score: points to win a set (win by 2) and
-- sets to win a match (best of N). Match (T-131): best of 3, 25 / 25 / 15, side swap after every set.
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

-- T-131 (human 8:05 PM PST Nov 30): the match format. Best of 3 sets: sets 1-2 to Rules.PointsToWinSet (25), the
-- deciding set to Rules.DecidingSetPoints (15), every set win by Rules.WinBy (2), the match = the first team to
-- Rules.SetsToWin (2) sets. After every set the teams swap court sides.
--
-- Teams vs sides: everything in a rally (touch rules, landings, the bots' side sign) works in court sides "A" (-X) /
-- "B" (+X). The match keeps its score by TEAM, named by the side the team started set 1 on, so team "A" plays on side
-- "B" while `swapped` is true. Rules.teamOn / Rules.sideOf convert (the same involution both ways).
export type MatchConfig = {
	SetsToWin: number,
	PointsToWinSet: number,
	DecidingSetPoints: number,
	WinBy: number,
}

export type Match = {
	set: number, -- the set being played (1-based); stays on the last set once the match is over
	score: Score, -- this set's points, by team (0-0 again after a set ends)
	sets: Score, -- sets won, by team
	firstServe: TeamId, -- the team that served first in set 1
	swapped: boolean, -- the teams are on the other sides than in set 1 (team A on side B)
	winner: TeamId?, -- the match winner, once the match is over
}

-- One point's result (Rules.matchPoint). Teams, not sides.
export type MatchPoint = {
	team: TeamId, -- who scored
	setWinner: TeamId?, -- the team that won the set with this point
	matchWinner: TeamId?, -- the team that won the match with this point
	swap: boolean, -- the teams change sides now (a set ended and another one follows)
	set: number, -- the set this point was played in
}

local function matchCfgOf(cfg: MatchConfig?): MatchConfig
	return cfg or (Config.Rules :: any)
end

function Rules.newMatch(firstServe: TeamId): Match
	return {
		set = 1,
		score = Rules.newScore(),
		sets = Rules.newScore(),
		firstServe = firstServe,
		swapped = false,
	}
end

-- The deciding set's number (3 in a best of 3).
function Rules.decidingSet(cfg: MatchConfig?): number
	return 2 * matchCfgOf(cfg).SetsToWin - 1
end

-- The points set `set` is played to (before the win-by rule).
function Rules.setTarget(set: number, cfg: MatchConfig?): number
	local c = matchCfgOf(cfg)
	return if set >= Rules.decidingSet(c) then c.DecidingSetPoints else c.PointsToWinSet
end

-- Has a team with `own` points against `opp` won a set played to `target`?
function Rules.setWon(own: number, opp: number, target: number, winBy: number): boolean
	return own >= target and own - opp >= winBy
end

-- The court side team `team` plays on in the current set.
function Rules.sideOf(m: Match, team: TeamId): TeamId
	return if m.swapped then Rules.other(team) else team
end

-- The team on court side `side` in the current set.
function Rules.teamOn(m: Match, side: TeamId): TeamId
	return if m.swapped then Rules.other(side) else side
end

-- The team that serves first in the current set: set 1 the coin toss (firstServe); the deciding set the team that did
-- NOT serve first in set 1 (T-131); any other set alternates (set 2 = the other team, FIVB 7.1.2).
function Rules.firstServer(m: Match, cfg: MatchConfig?): TeamId
	if m.set >= Rules.decidingSet(cfg) and m.set > 1 then
		return Rules.other(m.firstServe)
	end
	return if m.set % 2 == 1 then m.firstServe else Rules.other(m.firstServe)
end

-- Scores one point for TEAM `team` (Rules.teamOn of the rally winner's side). A set won resets the points, counts the
-- set, and either ends the match (winner set; the score stays 0-0, `set` stays) or starts the next set with the
-- teams swapped. A point after the match is over is an error (the caller starts a new match).
function Rules.matchPoint(m: Match, team: TeamId, cfg: MatchConfig?): MatchPoint
	assert(m.winner == nil, "Rules.matchPoint: the match is over")
	local c = matchCfgOf(cfg)
	local set = m.set
	m.score[team] += 1
	local result: MatchPoint = { team = team, swap = false, set = set }
	if not Rules.setWon(m.score[team], m.score[Rules.other(team)], Rules.setTarget(set, c), c.WinBy) then
		return result
	end
	result.setWinner = team
	m.sets[team] += 1
	m.score = Rules.newScore()
	if m.sets[team] >= c.SetsToWin then
		m.winner = team
		result.matchWinner = team
		return result
	end
	m.set = set + 1
	m.swapped = not m.swapped
	result.swap = true
	return result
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
