--!strict
-- R-117: humans going Player -> Spectator -> Player mid-match in a MatchSim (Bots6 with 1-2 humans on team A), on the
-- same pure rules BotService / RoleService use (tests/RoleWorld models the roster alone):
--   * start (BotService spawnBots + reconcileRoster): human k takes PracticeMath.nextHumanSlot (slot 2 first), the mate
--     standing there leaves. A human's body is played by the brain (a human who plays like a bot) but its view says
--     `human` (humanViewOf), so ball calling / backups treat it as the game does.
--   * a role set mid-rally (RoleService:SetRole): Spectator = its actions go off at once (`idle`: no task, no press,
--     passive) but it keeps its slot until the next rally start; Player again before then = its actions come back.
--   * rally start (BotService startRally -> handoffRoles -> reconcileRoster): RoleRules.handoff; a leaving Spectator's
--     body goes and a fresh mate (the slot's own id, as spawnOne's -(10 + slot)) spawns at the slot's base spot; a
--     joining Player takes nextHumanSlot and the mate there leaves.
-- Spec: "humans=<1|2>,every=<k>" (human h switches role in every rally r with (r + 2 (h - 1)) % k == 0, at
-- frac = (r x 0.37) % 1 of the rally's first 4 s) or a list "<rally>:<human>:<Spectator|Player>[@<frac>],...".

local MatchSim = require("./MatchSim")
local PracticeMath = require("../src/shared/PracticeMath")
local RoleRules = require("../src/shared/RoleRules")

local RoleSwitch = {}

RoleSwitch.HUMAN_ID0 = 200 -- human h's id = 200 + h (bots are 1..6 / 101..106)
RoleSwitch.SWITCH_SPAN = 4 -- s: a switch's frac is of the rally's first SWITCH_SPAN s

export type Switch = { rally: number, human: number, role: RoleRules.Role, frac: number }
export type Spec = { humans: number, every: number?, list: { Switch } }

local function role(word: string): RoleRules.Role?
	if word == "Spectator" or word == "Player" then
		return word :: RoleRules.Role
	end
	return nil
end

function RoleSwitch.parse(text: string): Spec?
	local h, k = string.match(text, "^humans=(%d+),every=(%d+)$")
	if h and k then
		local humans, every = tonumber(h) :: number, tonumber(k) :: number
		if humans < 1 or humans > 2 or every < 2 then
			return nil
		end
		return { humans = humans, every = every, list = {} }
	end
	local list: { Switch } = {}
	local humans = 0
	for item in string.gmatch(text, "[^,]+") do
		local r, who, word, frac = string.match(item, "^(%d+):(%d+):(%a+)@?([%d.]*)$")
		local ro = if word then role(word) else nil
		if not r or not ro then
			return nil
		end
		local hn = tonumber(who) :: number
		if hn < 1 or hn > 2 then
			return nil
		end
		humans = math.max(humans, hn)
		local f = if frac and frac ~= "" then tonumber(frac) else 0.5
		if f == nil or f < 0 or f > 1 then
			return nil
		end
		table.insert(list, { rally = tonumber(r) :: number, human = hn, role = ro, frac = f })
	end
	if #list == 0 then
		return nil
	end
	return { humans = humans, every = nil, list = list }
end

-- The switches of rally `r` (a cycle spec toggles each due human's current role).
local function switchesOf(spec: Spec, r: number, roleNow: (h: number) -> RoleRules.Role): { Switch }
	local out: { Switch } = {}
	local every = spec.every
	if every then
		for h = 1, spec.humans do
			if (r + 2 * (h - 1)) % every == 0 then
				local next: RoleRules.Role = if roleNow(h) == "Player" then "Spectator" else "Player"
				table.insert(out, { rally = r, human = h, role = next, frac = (r * 0.37) % 1 })
			end
		end
	else
		for _, s in spec.list do
			if s.rally == r then
				table.insert(out, s)
			end
		end
	end
	return out
end

export type State = {
	people: { RoleRules.Person },
	log: { string },
	pending: { Switch }, -- this rally's switches not applied yet
	counts: { [string]: number }, -- "spectate" / "play" sets, "leave" / "join" hand-offs
}

local function indexOfSlot(sim: MatchSim.Sim, slot: number): number?
	for i, b in sim.bots do
		if b.team == "A" and b.slot == slot then
			return i
		end
	end
	return nil
end

-- Puts `b` in place of the team-A body at b.slot (same index in sim.bots, byId updated).
local function replace(sim: MatchSim.Sim, b: MatchSim.Bot)
	local i = indexOfSlot(sim, b.slot) :: number
	sim.byId[sim.bots[i].id] = nil
	sim.bots[i] = b
	sim.byId[b.id] = b
end

local function goIdle(b: MatchSim.Bot)
	b.idle = true
	b.passive = true
	b.task, b.press, b.stance = nil, nil, false
	-- its input is off: a jump charge it held is let go without a jump (R-115's rule for a forced release; the first
	-- 1-human arm caught a Spectator left "charging" for good). A jump already in the air lands as normal.
	b.chargeFrom, b.spikeFrom = nil, if b.air then b.spikeFrom else nil
end

local function humanBody(sim: MatchSim.Sim, h: number): MatchSim.Bot?
	return sim.byId[RoleSwitch.HUMAN_ID0 + h]
end

-- Starts `spec`'s humans on team A and hooks the role sets (onFrame) and the hand-off (onRallyStart).
function RoleSwitch.attach(sim: MatchSim.Sim, spec: Spec): State
	assert(sim.opts.teamSize >= 2, "RoleSwitch: Bots needs a team")
	local st: State = { people = {}, log = {}, pending = {}, counts = {} }
	local function count(k: string)
		st.counts[k] = (st.counts[k] or 0) + 1
	end
	local taken: { [number]: boolean } = {}
	for h = 1, spec.humans do
		table.insert(st.people, { id = RoleSwitch.HUMAN_ID0 + h, role = "Player" })
		local slot = PracticeMath.nextHumanSlot(sim.opts.teamSize, taken)
		taken[slot] = true
		local b = MatchSim.newBot(sim, "A", slot, RoleSwitch.HUMAN_ID0 + h)
		b.human = true
		replace(sim, b)
	end
	local function roleNow(h: number): RoleRules.Role
		return st.people[h].role
	end
	local function apply(s: Switch)
		local p = st.people[s.human]
		if p.role == s.role then
			return
		end
		p.role = s.role
		count(if s.role == "Spectator" then "spectate" else "play")
		table.insert(
			st.log,
			`rally {sim.rallyNo} t {string.format("%.2f", sim.game)}: human {s.human} -> {s.role}`
		)
		local b = humanBody(sim, s.human)
		if b then -- still holds its slot: actions off / back on now, the slot changes at the next rally start
			if s.role == "Spectator" then
				goIdle(b)
			else
				b.idle, b.passive = nil, false
			end
		end
	end
	local prevFrame = sim.onFrame
	sim.onFrame = function(s: MatchSim.Sim)
		if prevFrame then
			prevFrame(s)
		end
		local keep: { Switch } = {}
		for _, sw in st.pending do
			if s.game >= s.rallyStart + sw.frac * RoleSwitch.SWITCH_SPAN then
				apply(sw)
			else
				table.insert(keep, sw)
			end
		end
		st.pending = keep
		for _, b in s.bots do
			if b.idle then
				goIdle(b) -- a Stillpoint pick's end clears `passive` for everyone
			end
		end
	end
	local prevStart = sim.onRallyStart
	sim.onRallyStart = function(s: MatchSim.Sim)
		if prevStart then
			prevStart(s)
		end
		for _, sw in st.pending do
			apply(sw) -- the last rally ended before its switch time: it happened in the dead ball
		end
		-- BotService startRally: handoffRoles + reconcileRoster
		local roster: { number } = {}
		local slotOf: { [number]: number } = {}
		for _, b in s.bots do
			if b.human then
				table.insert(roster, b.id)
				slotOf[b.id] = b.slot
			end
		end
		table.sort(roster)
		local leave, join = RoleRules.handoff(roster, st.people)
		for _, id in leave do
			local slot = slotOf[id]
			local mate = MatchSim.newBot(s, "A", slot, slot)
			replace(s, mate)
			slotOf[id] = nil
			count("leave")
			table.insert(
				st.log,
				`rally {s.rallyNo + 1} start: human {id - RoleSwitch.HUMAN_ID0} leaves slot {slot}, Mate{slot} fills it`
			)
		end
		local takenNow: { [number]: boolean } = {}
		for _, slot in slotOf do
			takenNow[slot] = true
		end
		for _, id in join do
			local slot = PracticeMath.nextHumanSlot(s.opts.teamSize, takenNow)
			takenNow[slot] = true
			local b = MatchSim.newBot(s, "A", slot, id)
			b.human = true
			replace(s, b)
			count("join")
			table.insert(
				st.log,
				`rally {s.rallyNo + 1} start: human {id - RoleSwitch.HUMAN_ID0} joins slot {slot} (Mate{slot} leaves)`
			)
		end
		st.pending = switchesOf(spec, s.rallyNo + 1, roleNow)
	end
	st.pending = {}
	(sim :: any).roleLog = st.log;
	(sim :: any).roleCounts = st.counts
	return st
end

return RoleSwitch
