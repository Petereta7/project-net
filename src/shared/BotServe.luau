--!strict
-- BotServe (T-102): the serve -> pass tracker. Pure: no services, no clock, no state of its own (the caller owns the
-- Memory). T-171.6 (A-173): the serve-with-intent half (`Bot.ServeIntent`: style mix, floater / jump-serve aim scoring)
-- lost its phase standard twice (A-078, A-168 (b)) and is deleted; what stays is the tracker the metrics replay reads
-- (tests/MatchMetrics, tests/SimSweep's pass-quality table, tests/ServeSplit): pass quality per receiver per team and
-- the serving team's recent serve zones.
--
-- API:
--   BotServe.newMemory(); BotServe.notePass(mem, team, id, quality); BotServe.passOf(mem, team, id) -> mean?
--   BotServe.noteServe(mem, servingTeam, key); BotServe.recentOf(mem, servingTeam) -> { key }
--   BotServe.passQuality(contact, setterTarget) -> 0..1      the receive's quality: 1 - flat distance / Bot.ServePassScale
--   BotServe.newTrack(); BotServe.onTouch(mem, tr, team, id, serve, contact, serveLanding?); BotServe.flush(mem, tr)
--                                                             the serve -> pass tracker that fills the Memory
--   BotServe.zone(target, side) -> key                        3 x 3 zone of the receiving half ("d<depth><lateral>")

local BotTeam = require("./BotTeam")
local Config = require("./Config")
local Court = require("./Court")
local Tune = require("./Tune")

local BotServe = {}

export type Memory = {
	passes: { [string]: { [number]: { sum: number, n: number } } },
	recent: { [string]: { string } },
}

-- Memory ----------------------------------------------------------------------------------------------------------

function BotServe.newMemory(): Memory
	return { passes = {}, recent = {} }
end

function BotServe.notePass(mem: Memory, team: string, id: number, quality: number)
	local book = mem.passes[team]
	if not book then
		book = {}
		mem.passes[team] = book
	end
	local e = book[id]
	if not e then
		e = { sum = 0, n = 0 }
		book[id] = e
	end
	e.sum += math.clamp(quality, 0, 1)
	e.n += 1
end

function BotServe.passOf(mem: Memory, team: string, id: number): number?
	local book = mem.passes[team]
	local e = book and book[id]
	if not e or e.n == 0 then
		return nil
	end
	return e.sum / e.n
end

function BotServe.noteServe(mem: Memory, servingTeam: string, key: string)
	local list = mem.recent[servingTeam]
	if not list then
		list = {}
		mem.recent[servingTeam] = list
	end
	table.insert(list, key)
	while #list > Config.Bot.ServeMemory do
		table.remove(list, 1)
	end
end

function BotServe.recentOf(mem: Memory, servingTeam: string): { string }
	return mem.recent[servingTeam] or {}
end

function BotServe.passQuality(contact: Vector3, setterTarget: Vector3): number
	local dx, dz = contact.X - setterTarget.X, contact.Z - setterTarget.Z
	return math.clamp(1 - math.sqrt(dx * dx + dz * dz) / Tune.get("Bot.ServePassScale"), 0, 1)
end

-- The serve -> pass tracker (one per match, caller-owned next to the Memory). Fed every accepted touch in order:
--   * a serve notes its landing zone for the serving team (noteServe, the anti-pattern list) and starts tracking;
--   * the receiving team's first touch is the pass; its quality is read at that team's NEXT touch: passQuality of
--     where it was played (the set contact) vs the receiving side's setter target;
--   * anything else first (the ball back to the serving team, a new serve, the rally's end via flush) = quality 0.
-- An ace (no receiving touch) notes nothing: there is no passer to blame.
export type Track = { serving: string?, side: number?, receiver: number?, receivingTeam: string? }

function BotServe.newTrack(): Track
	return {}
end

function BotServe.flush(mem: Memory, tr: Track)
	if tr.receiver and tr.receivingTeam then
		BotServe.notePass(mem, tr.receivingTeam, tr.receiver, 0)
	end
	tr.serving, tr.side, tr.receiver, tr.receivingTeam = nil, nil, nil, nil
end

function BotServe.onTouch(
	mem: Memory,
	tr: Track,
	team: string,
	id: number,
	serve: boolean,
	contact: Vector3,
	serveLanding: Vector3?
)
	if serve then
		BotServe.flush(mem, tr)
		local side = if contact.X < 0 then -1 else 1
		tr.serving, tr.side = team, side
		if serveLanding then
			BotServe.noteServe(mem, team, BotServe.zone(serveLanding, side))
		end
		return
	end
	if not tr.serving then
		return
	end
	if team == tr.serving then
		BotServe.flush(mem, tr)
		return
	end
	if not tr.receiver then
		tr.receiver, tr.receivingTeam = id, team
		return
	end
	local q = BotServe.passQuality(contact, BotTeam.setterTarget(-(tr.side :: number)))
	BotServe.notePass(mem, team, tr.receiver :: number, q)
	tr.serving, tr.side, tr.receiver, tr.receivingTeam = nil, nil, nil, nil
end

-- Zones ---------------------------------------------------------------------------------------------------------

-- The 3 x 3 zone of `target` in the receiving half (`side` = the server's side: the receivers are on -side).
function BotServe.zone(target: Vector3, side: number): string
	local depth = math.clamp(math.floor(math.abs(target.X) / Court.halfLength() * 3), 0, 2)
	local lateral = math.clamp(math.floor((target.Z * side / Court.halfWidth() + 1) / 2 * 3), 0, 2)
	return `d{depth}{lateral}`
end

return BotServe
