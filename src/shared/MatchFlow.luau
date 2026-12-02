--!strict
-- MatchFlow (T-131 slice 2a): the live server's match flow around Rules' match format. Pure: no Instance access.
--
-- BotService scores every rally through MatchFlow.point: the rally winner's court side -> the team (Rules.teamOn) ->
-- Rules.matchPoint. The outcome says which pause comes next ("point" = Practice.Interval, "set" = Rules.SetBreak,
-- "match" = Rules.MatchEndDuration), who serves after it (court side), and the banner text. The scoreboard is a set of
-- Workspace attributes (MatchFlow.attributes, by TEAM: team "A" = "Team 1", the humans' team in set 1; "B" = "Team 2")
-- that the HUD reads (MatchFlow.scoreLine).
--
-- liveSwap: when false the teams stay on their set-1 sides after a set (slice 2a: humans still play on side A; the
-- physical swap of humans and bots is slice 2b). Rules.matchPoint flips `swapped`; MatchFlow undoes the flip, so team =
-- side for the whole match and every rally rule keeps working.

local Config = require("./Config")
local Rules = require("./Rules")
local Types = require("./Types")

type TeamId = Types.TeamId

local MatchFlow = {}

-- Workspace attributes written by the server (BotService) and read by the HUD.
MatchFlow.ATTR = {
	Set = "NetMatchSet", -- the set being played (0 = no match running: the scoreboard hides)
	PointsA = "NetMatchPointsA", -- this set's points, team A ("Team 1")
	PointsB = "NetMatchPointsB",
	SetsA = "NetMatchSetsA", -- sets won
	SetsB = "NetMatchSetsB",
	Swapped = "NetMatchSwapped", -- team A plays on court side B
	Banner = "NetMatchBanner", -- "" = none
}

export type Pause = "point" | "set" | "match"

export type Outcome = {
	team: TeamId, -- the team that won the point
	point: Rules.MatchPoint,
	pause: Pause,
	swap: boolean, -- the teams change sides now (only with liveSwap)
	nextServing: TeamId, -- the court side that serves after the pause (the next match's first server after "match")
	banner: string?,
}

export type Delays = { point: number, set: number, match: number }

-- "Team 1" / "Team 2" (team A = the humans' team in set 1).
function MatchFlow.teamName(team: TeamId): string
	return if team == "A" then "Team 1" else "Team 2"
end

-- A new match; `firstServe` = the team that serves first in set 1 (the live game's fixed toss: the opponents, "B").
function MatchFlow.new(firstServe: TeamId): Rules.Match
	return Rules.newMatch(firstServe)
end

-- The court side serving first in the match's current set.
function MatchFlow.firstServingSide(m: Rules.Match, cfg: Rules.MatchConfig?): TeamId
	return Rules.sideOf(m, Rules.firstServer(m, cfg))
end

-- A point may be scored (A-119 (4): a point after the match is over never reaches Rules.matchPoint; the caller starts
-- the next match first).
function MatchFlow.canScore(m: Rules.Match): boolean
	return m.winner == nil
end

-- Scores the rally won by court side `winnerSide`. `nextToss` = the next match's set-1 server (A-119 (4): a fresh toss,
-- drawn by the caller); only read when this point ends the match (default: the same toss again).
function MatchFlow.point(
	m: Rules.Match,
	winnerSide: TeamId,
	liveSwap: boolean,
	cfg: Rules.MatchConfig?,
	nextToss: TeamId?
): Outcome
	local team: TeamId = Rules.teamOn(m, winnerSide) :: any
	local p = Rules.matchPoint(m, team, cfg)
	if p.matchWinner then
		local fresh = MatchFlow.new(nextToss or m.firstServe :: any)
		return {
			team = team,
			point = p,
			pause = "match",
			swap = false,
			nextServing = MatchFlow.firstServingSide(fresh, cfg),
			banner = `{MatchFlow.teamName(team)} wins the match {m.sets[team]}-{m.sets[Rules.other(team) :: any]}`,
		}
	elseif p.setWinner then
		if not liveSwap then
			m.swapped = false -- slice 2a: the sides stay (see the header)
		end
		return {
			team = team,
			point = p,
			pause = "set",
			swap = p.swap and liveSwap,
			nextServing = MatchFlow.firstServingSide(m, cfg),
			banner = `Set {p.set} — {MatchFlow.teamName(team)}`,
		}
	end
	return { team = team, point = p, pause = "point", swap = false, nextServing = winnerSide }
end

-- The pause before the next serve. A-119 (1): a set's last point plays its normal point pause, then the SetBreak.
function MatchFlow.delay(o: Outcome, d: Delays): number
	return if o.pause == "match" then d.match elseif o.pause == "set" then d.point + d.set else d.point
end

-- This set's points by COURT SIDE (the rally / replay / log score).
function MatchFlow.sideScore(m: Rules.Match): Rules.Score
	return { A = m.score[Rules.teamOn(m, "A")], B = m.score[Rules.teamOn(m, "B")] }
end

-- The scoreboard attributes (MatchFlow.ATTR -> value). `m` nil = no match (Set 0, the HUD hides).
function MatchFlow.attributes(m: Rules.Match?, banner: string?): { [string]: any }
	local A = MatchFlow.ATTR
	if not m then
		return {
			[A.Set] = 0,
			[A.PointsA] = 0,
			[A.PointsB] = 0,
			[A.SetsA] = 0,
			[A.SetsB] = 0,
			[A.Swapped] = false,
			[A.Banner] = "",
		}
	end
	return {
		[A.Set] = m.set,
		[A.PointsA] = m.score.A,
		[A.PointsB] = m.score.B,
		[A.SetsA] = m.sets.A,
		[A.SetsB] = m.sets.B,
		[A.Swapped] = m.swapped,
		[A.Banner] = banner or "",
	}
end

-- The HUD's scoreboard line from the attributes (nil = hidden). Unknown / malformed values read as hidden.
function MatchFlow.scoreLine(get: (string) -> any): string?
	local A = MatchFlow.ATTR
	local set = get(A.Set)
	if type(set) ~= "number" or set < 1 then
		return nil
	end
	local function n(key: string): number
		local v = get(key)
		return if type(v) == "number" then v else 0
	end
	return string.format(
		"Set %d   Team 1  %d  (%d)  —  (%d)  %d  Team 2",
		set,
		n(A.PointsA),
		n(A.SetsA),
		n(A.SetsB),
		n(A.PointsB)
	)
end

local function count(v: any, hi: number): boolean
	return type(v) == "number" and v == math.floor(v) and v >= 0 and v <= hi
end

-- R-181: the owner "setscore" debug only runs in the point pause (between rallies). While a match runs, the pause is
-- the time a next serve is armed (`nextServeAt` set); nil means a rally is live or its serve is pending, and a side
-- change there would replace the rally without re-arming the serve. No match running: allowed (nothing to break).
MatchFlow.SET_SCORE_REFUSAL = "setscore: only in the point pause (between rallies)"

function MatchFlow.setScoreAllowed(matchOn: boolean, nextServeAt: number?): (boolean, string?)
	if matchOn and nextServeAt == nil then
		return false, MatchFlow.SET_SCORE_REFUSAL
	end
	return true, nil
end

-- Owner debug (BotDebug "setscore", Studio): jump the match to points a-b (teams) with sets won setsA / setsB, e.g.
-- 24-23 to see a set end, or sets 1-1 to see the deciding set to 15. Refuses a score that is already a won set or a
-- finished match. Returns ok, reason.
function MatchFlow.setScore(
	m: Rules.Match,
	a: any,
	b: any,
	setsA: any,
	setsB: any,
	liveSwap: boolean,
	cfg: Rules.MatchConfig?
): (boolean, string?)
	local c: Rules.MatchConfig = cfg or Config.Rules :: any
	local need = c.SetsToWin
	if not count(a, 99) or not count(b, 99) then
		return false, "points must be whole numbers 0-99"
	end
	if not count(setsA, need - 1) or not count(setsB, need - 1) then
		return false, `sets must be whole numbers 0-{need - 1}`
	end
	local set = setsA + setsB + 1
	local target = Rules.setTarget(set, c)
	local winBy = c.WinBy
	if Rules.setWon(a, b, target, winBy) or Rules.setWon(b, a, target, winBy) then
		return false, `{a}-{b} is already a won set (to {target}, win by {winBy})`
	end
	m.set = set
	m.score = { A = a, B = b }
	m.sets = { A = setsA, B = setsB }
	m.winner = nil
	m.swapped = liveSwap and set % 2 == 0
	return true, nil
end

return MatchFlow
