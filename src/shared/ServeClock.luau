--!strict
-- T-268 K2 (audit K2, P1): the serve clock for a human server in a Bots match (GDD 3.10 / ARCHITECTURE §4:
-- `Config.Serve.Clock`, 8 s). Before it, a human who held the serve ball and went AFK, left the server, or had no
-- character when the serve was handed out (PracticeService:GiveServe false) stalled the match: no ball was ever in
-- play, so no rally ended and no next serve started.
-- Pure: BotService starts a clock when it gives a human the serve, checks it every step, and on a pass hands the serve
-- to a mate (`mate`), or, with no mate on the team, scores the serving team's `ServeClock` fault (as MatchSim's
-- serveClock does; the bots always serve inside the clock, so the sim never reaches either path).

local ServeClock = {}

-- wait: keep holding; served: the hold ended in a toss (the clock is done); timeout: held past the limit; left: the
-- holder is gone (left the server, or lost its slot / became a spectator); no_character: the ball couldn't be given.
export type Verdict = "wait" | "served" | "timeout" | "left" | "no_character"

export type Clock = {
	holder: number, -- the human's UserId
	slot: number, -- the lineup slot it serves from
	from: number, -- game time the serve was handed out
	limit: number, -- Config.Serve.Clock
	given: boolean, -- PracticeService:GiveServe's answer
}

function ServeClock.start(holder: number, slot: number, from: number, limit: number, given: boolean): Clock
	return { holder = holder, slot = slot, from = from, limit = limit, given = given }
end

-- `present`: the holder still plays this slot; `holding`: it still holds the serve ball; `tossing`: a toss of its is
-- waiting for the server's ground re-check (R-214: still holding, but the serve is under way, so the clock never cuts it).
-- The limit is strict (`> limit`), as MatchSim's serveClock: a toss at exactly `limit` is in time.
function ServeClock.check(
	c: Clock,
	now: number,
	present: boolean,
	holding: boolean,
	tossing: boolean
): Verdict
	if not present then
		return "left"
	end
	if not c.given then
		return "no_character"
	end
	if tossing then
		return "wait"
	end
	if not holding then
		return "served"
	end
	if now - c.from > c.limit then
		return "timeout"
	end
	return "wait"
end

-- The slot that serves instead of `slot`: the first one in rotation order starting AT `slot` (then slot + 1, …,
-- wrapping over `teamSize`) that `can` serve. `slot` itself is a candidate only when the caller marks it (the holder
-- left: its free slot is refilled by a mate at the rally start). nil = nobody on the team can serve.
function ServeClock.mate(slot: number, teamSize: number, can: { [number]: boolean }): number?
	for k = 0, teamSize - 1 do
		local s = (slot - 1 + k) % teamSize + 1
		if can[s] then
			return s
		end
	end
	return nil
end

return ServeClock
