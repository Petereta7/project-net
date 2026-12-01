--!strict
--!native
-- T-083 team model for the bots (pure, shared): lineup roles, court positions / rotation, formation spots, ball
-- calling, set choice and the attack / serve target grid. BotBrain.assign uses it; it never reads another team's
-- hidden intent (only positions, the live trajectory and the rally state a player could see).
--
-- Lineup (6v6, a 5-1): slot 1 setter, 2 outside, 3 middle, 4 opposite, 5 outside, 6 middle — the opposite stands
-- across from the setter, the outsides and middles across from each other. A team's server is the slot in court
-- position 1; a side-out rotates the team one place (the next slot serves), so position = (slot - server) % n + 1.
-- Smaller teams keep T-081's roles (slot 1 setter, 2 / 5 hitter, the rest "def") and its base spots.
--
-- Side-relative spots: x = studs from the net, r = studs to the team's right when it faces the net. World:
-- X = side * x, Z = -side * r (side A faces +X, its right is +Z).

local BallSim = require("./BallSim")
local Config = require("./Config")
local Court = require("./Court")
local TouchMath = require("./TouchMath")
local Trajectory = require("./Trajectory")
local Tune = require("./Tune")

local BotTeam = {}

BotTeam.STANDING_Y = 3 -- T062 rig standing root height (BotBrain.STANDING_Y)
BotTeam.LINEUP = { "setter", "outside", "middle", "opposite", "outside", "middle" }

function BotTeam.roleFor(slot: number, teamSize: number): string
	if teamSize == 6 then
		return BotTeam.LINEUP[slot]
	end
	return if slot == 1 then "setter" elseif slot == 2 or slot == 5 then "hitter" else "def"
end

-- Court position (1..n) of lineup `slot` while lineup slot `serverSlot` is in position 1 (serving / last served).
function BotTeam.courtPosition(slot: number, serverSlot: number, teamSize: number): number
	return (slot - serverSlot) % teamSize + 1
end

function BotTeam.isFront(position: number): boolean
	return position >= 2 and position <= 4
end

function BotTeam.spot(side: number, x: number, r: number): Vector3
	return Vector3.new(side * x, BotTeam.STANDING_Y, -side * r)
end

-- The side-relative r of a world Z on `side`.
function BotTeam.rightOf(side: number, z: number): number
	return -side * z
end

local F = Config.Bot.Formations

function BotTeam.setterTarget(side: number): Vector3
	return BotTeam.spot(side, F.SetterTarget.x, F.SetterTarget.r)
end

-- Defence (perimeter) spot of court position `position`.
function BotTeam.defenceSpot(side: number, position: number): Vector3
	local f = F.Defence[position]
	return BotTeam.spot(side, f.x, f.r)
end

export type Member = { id: number, role: string, position: number }

-- Serve-receive spots by bot id: the setter at the setter target; the W's spots (in order) each take the nearest
-- unassigned non-setter (by its defence spot; ties by id); anyone left over keeps its defence spot.
function BotTeam.receiveSpots(side: number, members: { Member }): { [number]: Vector3 }
	local out: { [number]: Vector3 } = {}
	local free: { Member } = {}
	for _, m in members do
		if m.role == "setter" then
			out[m.id] = BotTeam.setterTarget(side)
		else
			table.insert(free, m)
		end
	end
	for _, f in F.Receive do
		local spot = BotTeam.spot(side, f.x, f.r)
		local best: number? = nil
		local bestD = math.huge
		for i, m in free do
			local d = (BotTeam.defenceSpot(side, m.position) - spot).Magnitude
			if d < bestD or (d == bestD and best ~= nil and m.id < free[best :: number].id) then
				best, bestD = i, d
			end
		end
		if best then
			out[free[best].id] = spot
			table.remove(free, best)
		end
	end
	for _, m in free do
		out[m.id] = BotTeam.defenceSpot(side, m.position)
	end
	return out
end

-- Set option of a 6v6 bot: front-row outside / opposite / middle, back-row outside = "pipe"; nil = no attack option.
function BotTeam.attackOption(role: string, position: number): string?
	local front = BotTeam.isFront(position)
	if role == "outside" then
		return if front then "outside" else "pipe"
	elseif (role == "opposite" or role == "middle") and front then
		return role
	end
	return nil
end

-- Where a hitter waits for the set (transition).
function BotTeam.approachSpot(side: number, option: string): Vector3
	local a = F.Approach[option]
	return BotTeam.spot(side, a.x, a.r)
end

-- The net point a set option is aimed at (the hitter's contact spot). Pins sit at Z = +-(halfWidth - PinInset),
-- Formations.PinNetDistance off the net (a pin set closer to the net drifted over it outside the antenna).
function BotTeam.attackPoint(side: number, option: string, setterZ: number): Vector3
	local pin = Court.halfWidth() - Config.Bot.PinInset
	if option == "outside" then
		return BotTeam.spot(side, F.PinNetDistance, -pin)
	elseif option == "opposite" then
		return BotTeam.spot(side, F.PinNetDistance, pin)
	elseif option == "middle" then
		return BotTeam.spot(side, F.MiddleNetDistance, BotTeam.rightOf(side, setterZ) - 4)
	end
	return BotTeam.spot(side, 14, F.Approach.pipe.r)
end

-- Cover spots: a cup around our attacker's net point, kept on our court.
function BotTeam.coverSpots(side: number, hitterPoint: Vector3): { Vector3 }
	local out = {}
	local hw = Court.halfWidth() - 2
	local r0 = BotTeam.rightOf(side, hitterPoint.Z)
	for _, c in F.Cover do
		table.insert(out, BotTeam.spot(side, c.x, math.clamp(r0 + c.dr, -hw, hw)))
	end
	return out
end

-- Ball calling --------------------------------------------------------------------------------------------------

export type Bid = {
	id: number,
	role: string,
	cost: number, -- s from now to a legal contact (run / dive, penalties included)
	deadline: number, -- s from now the contact must happen by
}

-- Lower goes first. Touch 1: outside / opposite / middle before the setter. Touch 2: the setter first.
function BotTeam.priority(role: string, touchNo: number): number
	if touchNo == 2 then
		return if role == "setter" then 0 else 5
	end
	if role == "outside" or role == "hitter" then
		return 1
	elseif role == "opposite" then
		return 2
	elseif role == "middle" or role == "def" then
		return 3
	elseif role == "setter" then
		return 9
	end
	return 4
end

-- The one owner of a ball. The fastest feasible bid wins; costs within Bot.CallTie are a tie, broken by role
-- priority (then cost, then id). A previous owner keeps the ball unless it is late by more than Bot.HandOff.
function BotTeam.call(bids: { Bid }, touchNo: number, prevOwner: number?): Bid?
	if prevOwner then
		for _, b in bids do
			if b.id == prevOwner and b.cost <= b.deadline + Config.Bot.HandOff then
				return b
			end
		end
	end
	local best: number? = nil
	for _, b in bids do
		if b.cost <= b.deadline and (best == nil or b.cost < best) then
			best = b.cost
		end
	end
	if best == nil then
		return nil
	end
	local pick: Bid? = nil
	for _, b in bids do
		if b.cost <= b.deadline and b.cost <= (best :: number) + Config.Bot.CallTie then
			local p = pick
			if p == nil then
				pick = b
			else
				local pb, pp = BotTeam.priority(b.role, touchNo), BotTeam.priority(p.role, touchNo)
				if pb < pp or (pb == pp and (b.cost < p.cost or (b.cost == p.cost and b.id < p.id))) then
					pick = b
				end
			end
		end
	end
	return pick
end

-- Set choice ----------------------------------------------------------------------------------------------------

export type SetOption = {
	option: string, -- "outside" | "opposite" | "middle" | "pipe"
	hitter: number,
	ready: boolean, -- at its approach spot with >= Bot.HitterReady before the set arrives
	blockers: number, -- opponents who can close on its net point in time
	tempo: string?, -- T-096 part 3 (Bot.SetByTempo): "Quick" | "Medium" | "High" (Set.Tempo*); nil = the legacy set
}

-- T-096 part 3 (GDD 3.5, tempo per play): the tempos a set option may use, first choice first; each later one is the
-- next slower fall-back when the faster one can't reach the hitter's contact point (TouchMath.setLaunchFor). The
-- middle runs a quick (a medium if the quick can't reach); the pins run a medium or a high, only a high after a pass
-- farther than Bot.PassQualityRadius from the setter target (the hitters need the time); the pipe runs a medium
-- (a high as the fall-back). Every (option, tempo) is scored on its own: setValue's blocker count is taken over the
-- time that tempo gives the block.
function BotTeam.tempoOrder(option: string, passError: number): { string }
	local bad = passError > Config.Bot.PassQualityRadius
	if option == "middle" then
		return { "Quick", "Medium" }
	elseif option == "outside" or option == "opposite" then
		return if bad then { "High" } else { "Medium", "High" }
	end
	return { "Medium", "High" }
end

-- Value of a set option (nil = not allowed). A pass landing farther than Bot.PassQualityRadius from the setter
-- target forbids the middle quick and favours the high outside set.
function BotTeam.setValue(o: SetOption, passError: number): number?
	if not o.ready then
		return nil
	end
	local bad = passError > Config.Bot.PassQualityRadius
	if bad and o.option == "middle" then
		return nil
	end
	local v = Config.Bot.SetValue[o.option] - Config.Bot.BlockerCost * o.blockers
	if bad and o.option == "outside" then
		v += Config.Bot.OutOfSystemBonus
	end
	return v
end

-- The best option (nil = none ready). Ties keep the earlier option.
function BotTeam.chooseSet(options: { SetOption }, passError: number): SetOption?
	local best: SetOption?, bestV = nil, -math.huge
	for _, o in options do
		local v = BotTeam.setValue(o, passError)
		if v and v > bestV then
			best, bestV = o, v
		end
	end
	return best
end

-- Targets --------------------------------------------------------------------------------------------------------

local cellCache: { [string]: { Vector3 } } = {}

-- Target grid over the opponent's court of a hitter on `side` (Bot.TargetCell cells, Bot.TargetInset off the lines);
-- `size` = another cell size (T-090: the defence's coarser read grid, Bot.ReadCell).
function BotTeam.targetCells(side: number, size: number?): { Vector3 }
	local key = `{side}:{size or 0}`
	local cached = cellCache[key]
	if cached then
		return cached
	end
	local out = {}
	local inset = Config.Bot.TargetInset
	local cell: number = size or Config.Bot.TargetCell
	local hl, hw = Court.halfLength() - inset, Court.halfWidth() - inset
	local nx = math.max(math.floor((hl - 2) / cell), 1)
	local nz = math.max(math.floor(2 * hw / cell), 1)
	for i = 0, nx do
		local x = -side * (2 + (hl - 2) * i / nx)
		for j = 0, nz do
			table.insert(out, Vector3.new(x, 0, -hw + 2 * hw * j / nz))
		end
	end
	cellCache[key] = out
	return out
end

export type Defender = { pos: Vector3, speed: number, delay: number }

-- Seconds the fastest defender needs to get to `cell` (flat), after its delay.
function BotTeam.reachTime(defenders: { Defender }, cell: Vector3): number
	local best = math.huge
	for _, d in defenders do
		local dx, dz = d.pos.X - cell.X, d.pos.Z - cell.Z
		local t = d.delay + math.sqrt(dx * dx + dz * dz) / d.speed
		if t < best then
			best = t
		end
	end
	return best
end

-- T-083: how open a spike path is. A defender can play the ball wherever it comes down below receive height
-- (INTERCEPT_Y) within reach() studs of its root, or — below diveY() — dive for it: diveReach() more studs, diveTime()
-- into the lunge (its box meets the ball at ~70 % of Dive.Duration, as BotBrain's dive plan). The margin is the
-- smallest (defender's time to get there - ball time there) over the path's low part (from the descent through
-- INTERCEPT_Y to the landing, `samples` points). Positive = no defender gets there in time.
BotTeam.INTERCEPT_Y = BotTeam.STANDING_Y + 2.5
function BotTeam.diveY(): number
	return Tune.get("Dive.BoxSize.Height") + 0.5
end
-- R-049: the receive box width and the dive distance / duration are live-tuned; read them at use time.
function BotTeam.reach(): number
	return Tune.get("Receive.BoxSize.Width") / 2 -- the receive slab's half width
end
function BotTeam.diveTime(): number
	return Tune.get("Dive.Duration") * 0.7
end
function BotTeam.diveReach(): number
	return Tune.get("Dive.Distance") * (1 - 0.3 * 0.3)
		+ Tune.get("Dive.BoxForward")
		+ Tune.get("Dive.BoxSize.Length") / 2
end

-- R-176: `stopBelow` (optional) ends the scan as soon as the margin is below it; the value returned is then some margin
-- below `stopBelow`, not the exact one (BotBrain.anyOpenCell only asks "at least stopBelow?"). Without it, exact. The
-- defenders' and samples' coordinates are read once (the same arithmetic in the same order, so the same margin).
function BotTeam.pathMargin(
	traj: Trajectory.Trajectory,
	flight: number,
	defenders: { Defender },
	samples: number?,
	stopBelow: number?
): number
	local n = samples or 6
	local t0 = traj.t0
	local tEnd = t0 + flight
	local tLow = Trajectory.timeAtHeight(traj, BotTeam.INTERCEPT_Y) or tEnd
	tLow = math.clamp(tLow, t0, tEnd)
	local margin = math.huge
	local reach, diveReach, diveTime = BotTeam.reach(), BotTeam.diveReach(), BotTeam.diveTime()
	local diveY = BotTeam.diveY()
	local nd = #defenders
	local xs, zs = table.create(nd), table.create(nd)
	for j = 1, nd do
		local pos = defenders[j].pos
		xs[j], zs[j] = pos.X, pos.Z
	end
	for i = 0, n do
		local t = tLow + (tEnd - tLow) * i / n
		local p = Trajectory.positionAt(traj, t)
		local px, pz = p.X, p.Z
		local low = p.Y <= diveY
		local since = t - t0
		for j = 1, nd do
			local d = defenders[j]
			local dx, dz = xs[j] - px, zs[j] - pz
			local dist = math.sqrt(dx * dx + dz * dz)
			local need = d.delay + math.max(dist - reach, 0) / d.speed
			if low then
				local dive = d.delay + math.max(dist - diveReach, 0) / d.speed + diveTime
				need = math.min(need, dive)
			end
			margin = math.min(margin, need - since)
		end
		if stopBelow and margin < stopBelow then
			return margin
		end
	end
	return margin
end

-- R-054 step 1 (diagnostics): who gets to a spike first, by pathMargin's reach model (stand reach, or dive below
-- diveY()). Each defender may carry `pre`: studs it already covered before t0 (a head start, e.g. moving from the set's
-- peak to the best spot for this attack). Per defender, slack = the largest (ball time - defender's need) over the
-- path's low part; `best` = the defender index with the largest slack. tti = flight - slack (the best defender's
-- time-to-intercept on the same scale as flight: tti <= flight = reachable). With every pre nil,
-- slack == -pathMargin (same samples).
export type DigReach = { best: number?, slack: number, tti: number, flight: number }

type Sample = { t: number, p: Vector3 }

-- R-097: a ball's centre counts as on our side once it is NET_PLAY_EPS past the net plane. Not a TUNE: BallSim.plan's
-- net is the plane x = 0 judged on the ball centre, so a centre on our side never touches the net.
BotTeam.NET_PLAY_EPS = 0.05

-- R-094 / R-097: a ball a bot may play has its centre on our side (`side` = our court's X sign), BallSim.plan's
-- centre-based net rule (R-094's "clear by the ball radius" refused legal feints 0.5-0.8 off the net). The root is
-- kept off the net separately (BotBrain.netClampRoot / NET_CLEAR). BotBrain.receiveIntercept and missAudit use this rule.
function BotTeam.netPlayable(p: Vector3, side: number): boolean
	return p.X * side > BotTeam.NET_PLAY_EPS
end

-- The low part of a path (from its descent through INTERCEPT_Y to the landing): n + 1 samples.
local function lowSamples(traj: Trajectory.Trajectory, flight: number, n: number): { Sample }
	local tEnd = traj.t0 + flight
	local tLow = Trajectory.timeAtHeight(traj, BotTeam.INTERCEPT_Y) or tEnd
	tLow = math.clamp(tLow, traj.t0, tEnd)
	local out = {}
	for i = 0, n do
		local t = tLow + (tEnd - tLow) * i / n
		table.insert(out, { t = t, p = Trajectory.positionAt(traj, t) })
	end
	return out
end

-- R-070 / T-094: a task standing at `goal` covers the ball: some low sample (lowSamples, n = 6) of `traj` over
-- `flight` comes within the task's reach of it (BotTeam.diveReach for a dive, else BotTeam.reach). The audit's
-- "covering task" test and the planner's sticky-intercept test are this one function.
function BotTeam.taskCovers(
	goal: Vector3,
	dive: boolean,
	traj: Trajectory.Trajectory,
	flight: number
): boolean
	local tol = if dive then BotTeam.diveReach() else BotTeam.reach()
	for _, s in lowSamples(traj, flight, 6) do
		local dx, dz = goal.X - s.p.X, goal.Z - s.p.Z
		if math.sqrt(dx * dx + dz * dz) <= tol + 1e-6 then
			return true
		end
	end
	return false
end

-- One defender's largest (ball time - its need) over the samples, the sample it is reached at, and whether its stand
-- reach alone (no dive) is in time there.
local function defenderSlack(
	samples: { Sample },
	t0: number,
	d: { pos: Vector3, speed: number, delay: number, pre: number? }
): (number, number, boolean)
	local reach, diveReach, diveTime = BotTeam.reach(), BotTeam.diveReach(), BotTeam.diveTime()
	local diveY = BotTeam.diveY()
	local pre = d.pre or 0
	local slack, at, stand = -math.huge, 1, false
	for i, s in samples do
		local p = s.p
		local dx, dz = d.pos.X - p.X, d.pos.Z - p.Z
		local dist = math.sqrt(dx * dx + dz * dz) - pre
		local standNeed = d.delay + math.max(dist - reach, 0) / d.speed
		local need = standNeed
		if p.Y <= diveY then
			need = math.min(need, d.delay + math.max(dist - diveReach, 0) / d.speed + diveTime)
		end
		local sl = (s.t - t0) - need
		if sl > slack then
			slack, at, stand = sl, i, (s.t - t0) >= standNeed
		end
	end
	return slack, at, stand
end

function BotTeam.digReach(
	traj: Trajectory.Trajectory,
	flight: number,
	defenders: { Defender & { pre: number? } },
	samples: number?
): DigReach
	local pts = lowSamples(traj, flight, samples or 6)
	local best: number?, bestSlack = nil, -math.huge
	for k, d in defenders do
		local slack = defenderSlack(pts, traj.t0, d)
		if slack > bestSlack then
			best, bestSlack = k, slack
		end
	end
	return { best = best, slack = bestSlack, tti = flight - bestSlack, flight = flight }
end

-- T-094 missed-ball audit --------------------------------------------------------------------------------------------
--
-- For a ball that came down on a team's side with no touch by that team: could a defender have played it (from where
-- it stood at the last opponent contact, after its delay, by digReach's reach model), and if so, why didn't it.
-- Pure: the caller (MatchSim, BotService) records each defender's tasks and presses over the flight.

export type AuditDefender = { id: number, pos: Vector3, speed: number, delay: number, pre: number? }
-- A task as handed out at game time `at` (copied then: the runner clears diveAt / pressAt as they fire).
export type AuditTask = {
	kind: string,
	at: number,
	goal: Vector3,
	pressKind: string?,
	diveAt: number?,
	defence: string?,
}
-- A press over the flight. result: "missed" = pressed (or dived) and the box never met the ball; "ok"; else the
-- server's reason ("out_of_range" counts as missing the box, not as a refusal).
export type AuditPress = { kind: string, t: number, result: string }
export type Miss = {
	reachable: boolean,
	bot: number?, -- the defender blamed (reachable) or the closest one (unreachable)
	reason: string, -- one of BotTeam.MISS_REASONS, or "unreachable"
	slack: number, -- s: the bot's reach slack (>= 0 reachable; < 0 = how late even a perfect run is)
	studs: number, -- unreachable: studs short (-slack x speed); 0 when reachable
	by: number?, -- late_start: s after the on-time start; wrong_press: press time - intercept time (s)
	-- wrong_press: "early" | "late" | "wrong_kind" | "none"; rejected: the server reason; not_assigned "dropped" /
	-- committed_elsewhere "moved": a later order (before the intercept) replaced the covering task
	detail: string?,
}

BotTeam.MISS_REASONS = {
	"not_assigned",
	"committed_elsewhere",
	"late_start",
	"wrong_press",
	"rejected",
	"blocked_path",
	"other",
}
BotTeam.BODY_RADIUS = 1.5 -- studs: a teammate this close to the straight run is in the way (rig half width + margin)

local STAGE: { [string]: number } = {}
for i, r in BotTeam.MISS_REASONS do
	STAGE[r] = i
end

local function flatDist(a: Vector3, b: Vector3): number
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

local function segmentDist(p: Vector3, a: Vector3, b: Vector3): number
	local abx, abz = b.X - a.X, b.Z - a.Z
	local len2 = abx * abx + abz * abz
	local u = if len2 > 0 then math.clamp(((p.X - a.X) * abx + (p.Z - a.Z) * abz) / len2, 0, 1) else 0
	return flatDist(p, Vector3.new(a.X + abx * u, 0, a.Z + abz * u))
end

local function isDiveTask(tk: AuditTask): boolean
	return tk.kind == "dive" or tk.kind == "predive" or tk.diveAt ~= nil
end

-- The straight run from `from` to `to` crosses the net or passes through a teammate standing clear of both ends.
local function runBlocked(from: Vector3, to: Vector3, mates: { AuditDefender }, self: number): boolean
	if from.X * to.X < 0 then
		return true
	end
	for _, m in mates do
		if
			m.id ~= self
			and flatDist(m.pos, from) > BotTeam.BODY_RADIUS
			and flatDist(m.pos, to) > BotTeam.BODY_RADIUS
			and segmentDist(m.pos, from, to) < BotTeam.BODY_RADIUS
		then
			return true
		end
	end
	return false
end

local function classify(
	d: AuditDefender,
	hit: Sample,
	stand: boolean,
	t0: number,
	tasks: { AuditTask },
	presses: { AuditPress },
	mates: { AuditDefender },
	frame: number,
	traj: Trajectory.Trajectory,
	flight: number
): (string, number?, string?)
	local function owns(tk: AuditTask): boolean
		return isDiveTask(tk) or tk.pressKind == "Receive" or tk.defence == "commit"
	end
	local function covers(tk: AuditTask): boolean
		return BotTeam.taskCovers(tk.goal, isDiveTask(tk), traj, flight)
	end
	local owning, covering = false, nil :: AuditTask?
	for _, tk in tasks do
		if owns(tk) then
			owning = true
			if covering == nil and covers(tk) then
				covering = tk
			end
		end
	end
	if not owning then
		return "not_assigned"
	end
	if not covering then
		return "committed_elsewhere"
	end
	-- A later order before the intercept replaced the covering task: with one that doesn't play the ball (a replan
	-- dropped it: nobody owned the ball in the end), or with a play elsewhere.
	local final: AuditTask? = nil
	for _, tk in tasks do
		if tk.at <= hit.t then
			final = tk
		end
	end
	if final and final ~= covering and final.at >= covering.at and not (owns(final) and covers(final)) then
		if owns(final) then
			return "committed_elsewhere", nil, "moved"
		end
		return "not_assigned", nil, "dropped"
	end
	local late = covering.at - (t0 + d.delay)
	if late > frame + 1e-9 then
		return "late_start", late
	end
	local last = presses[#presses]
	if last == nil then
		if runBlocked(d.pos, hit.p, mates, d.id) then
			return "blocked_path"
		end
		return "wrong_press", nil, "none"
	end
	if last.result == "missed" or last.result == "out_of_range" then
		if last.kind == "Receive" and not stand then
			return "wrong_press", last.t - hit.t, "wrong_kind"
		end
		return "wrong_press", last.t - hit.t, if last.t < hit.t then "early" else "late"
	end
	if last.result ~= "ok" then
		return "rejected", nil, last.result
	end
	return "other"
end

-- `landing.t` = when the ball came down (or died) on the team's side; `tasks` / `presses` by defender id (in time
-- order); `frame` = one frame's time (a task handed out within a frame of the delay is on time). Of the defenders that
-- could reach it, the one that got furthest down MISS_REASONS (then the most slack) is blamed.
function BotTeam.missAudit(
	traj: Trajectory.Trajectory,
	landing: { t: number, pos: Vector3 },
	defenders: { AuditDefender },
	tasks: { [number]: { AuditTask } },
	presses: { [number]: { AuditPress } },
	frame: number
): Miss
	-- R-094: only samples a bot may play (BotTeam.netPlayable on the landing's side, as the planner's intercept): a ball
	-- touching the net isn't reachable, one just clear of it is
	local side = if landing.pos.X >= 0 then 1 else -1
	local pts = {}
	for _, smp in lowSamples(traj, landing.t - traj.t0, 6) do
		if BotTeam.netPlayable(smp.p, side) then
			table.insert(pts, smp)
		end
	end
	local closest: AuditDefender? = nil
	local closestSlack = -math.huge
	local pick: Miss? = nil
	local pickStage = 0
	for _, d in defenders do
		local slack, at, stand = defenderSlack(pts, traj.t0, d)
		if slack > closestSlack then
			closest, closestSlack = d, slack
		end
		if slack >= 0 then
			local reason, by, detail = classify(
				d,
				pts[at],
				stand,
				traj.t0,
				tasks[d.id] or {},
				presses[d.id] or {},
				defenders,
				frame,
				traj,
				landing.t - traj.t0
			)
			local stage = STAGE[reason]
			if pick == nil or stage > pickStage or (stage == pickStage and slack > pick.slack) then
				pick = {
					reachable = true,
					bot = d.id,
					reason = reason,
					slack = slack,
					studs = 0,
					by = by,
					detail = detail,
				}
				pickStage = stage
			end
		end
	end
	if pick then
		return pick
	end
	return {
		reachable = false,
		bot = if closest then closest.id else nil,
		reason = "unreachable",
		slack = closestSlack,
		studs = if closest and closestSlack > -math.huge then -closestSlack * closest.speed else math.huge,
	}
end

-- T-090 team defence -------------------------------------------------------------------------------------------------
--
-- The defence reads only what a player could see: VisibleAttack. Never the hitter's aim or target (BotTeam.visible
-- copies the allowed fields and nothing else; a spec row feeds it a struct with an aim and checks it never arrives).

export type BlockView = { pos: Vector3, top: number } -- R-090: a blocker's box centre at contact (BotBrain.blockCentre, not its root; Z is what the span / path tests read) and its box top (Y)

export type VisibleAttack = {
	side: number, -- the hitter's court X sign
	hitter: Vector3, -- the hitter's root
	facing: Vector3, -- the hitter's facing
	contact: Vector3, -- the predicted contact point (on the set's visible path)
	contactAt: number, -- its time
	takeoffAt: number?, -- the hitter's take-off, once it is in the air
	speedPower: number, -- the spike's launch / Spike.MaxSpeed the hitter's visible jump timing gives
	blockers: { BlockView }, -- the defending team's own block, as it will be at contact
}

BotTeam.VISIBLE_FIELDS = {
	side = true,
	hitter = true,
	facing = true,
	contact = true,
	contactAt = true,
	takeoffAt = true,
	speedPower = true,
	blockers = true,
}

-- A VisibleAttack from any table: only VISIBLE_FIELDS are copied (an aim / target field never gets through).
function BotTeam.visible(fields: { [string]: any }): VisibleAttack
	local out: { [string]: any } = {}
	for k: string in BotTeam.VISIBLE_FIELDS :: { [string]: boolean } do
		out[k] = fields[k]
	end
	out.blockers = table.clone(fields.blockers or {})
	return out :: any
end

-- The block's net interval [lo, hi] (world Z: Block.Width per blocker + the ball's radius); nil = no block.
function BotTeam.blockSpan(blockers: { BlockView }): (number?, number?)
	local lo, hi = math.huge, -math.huge
	local half = Tune.get("Block.Width") / 2 + Config.Ball.Diameter / 2
	for _, b in blockers do
		lo = math.min(lo, b.pos.Z - half)
		hi = math.max(hi, b.pos.Z + half)
	end
	if lo > hi then
		return nil, nil
	end
	return lo, hi
end

-- World Z where the straight line from `contact` through the net point (0, netZ) is `x` studs into the defending court.
function BotTeam.rayZ(contact: Vector3, netZ: number, x: number): number
	local cx = math.max(math.abs(contact.X), 0.5)
	return contact.Z + (netZ - contact.Z) * (cx + x) / cx
end

export type ReadMember = { id: number, pos: Vector3, speed: number }

-- T-090 part 9b (A-057): the min-max-arrival assignment of rows (spots) to distinct columns (members): `cost[r][c]`,
-- `nRows <= nCols`. Minimises the latest cost over the rows; ties (1e-9): the lower total, then the first in
-- lexicographic order (row 1 takes the lowest column it can). Depth-first over the injective maps, pruned by the best
-- maximum so far (5 rows x 6 columns = 720 maps at most). Returns { [row]: column }.
function BotTeam.matchMinMax(cost: { { number } }, nRows: number, nCols: number): { number }
	local EPS = 1e-9
	local bestMax, bestSum = math.huge, math.huge
	local best: { number } = {}
	local cur: { number } = {}
	local used: { boolean } = table.create(nCols, false)
	local function dfs(r: number, curMax: number, curSum: number)
		if curMax > bestMax + EPS then
			return
		end
		if r > nRows then
			if curMax < bestMax - EPS or curSum < bestSum - EPS then
				bestMax, bestSum = curMax, curSum
				best = table.clone(cur)
			end
			return
		end
		local row = cost[r]
		for c = 1, nCols do
			if not used[c] then
				used[c] = true
				cur[r] = c
				local v = row[c]
				dfs(r + 1, math.max(curMax, v), curSum + v)
				used[c] = false
			end
		end
		cur[r] = nil
	end
	dfs(1, -math.huge, 0)
	return best
end

export type ReadOptions = {
	match: boolean?, -- part 9b: the min-max-arrival match (else: each spot in order takes the earliest free arrival)
	now: number?, -- the read's time: with it, a spot nobody reaches before contactAt is not filled
	arrive: ((ReadMember, Vector3) -> number)?, -- seconds from now to a spot (default: flat distance / speed)
}

-- T-090 spec 1: read-based base. Spots on the defending court (side -visible.side), in this order: line (the hitter's
-- line, just outside the block shadow's sideline edge), cross (the sharp diagonal past the block's inside edge: the
-- cut lane), deep (the most open deep lane), tip / block cover (Read.TipDepth behind the block), mid (the most open
-- spot left at mid depth). With no block the shadow is the contact's own line. The first min(#spots, #members) spots
-- are filled: each spot in order takes the free member with the earliest arrival (ties by id), like receiveSpots.
-- Part 9b (A-057, Q-022; off by default, Bot.ReadMatch, Q-031): with `opts.match` they go to the members by the
-- min-max-arrival match instead (BotTeam.matchMinMax; members in id order). With `opts.now`, a spot nobody can reach before contactAt is not filled:
-- one member left over per such spot goes to role "open", the reachable lane cell (BotTeam.laneOdds against the filled
-- spots and the block) with the most odds mass, reached before the ball lands there (ties: the earlier arrival, then
-- id). Returns ({ [id]: spot }, { [id]: role }).
function BotTeam.readDefence(
	visible: VisibleAttack,
	members: { ReadMember },
	opts: ReadOptions?
): ({ [number]: Vector3 }, { [number]: string })
	local R = Config.Bot.Read
	local dside = -visible.side
	local hw = Court.halfWidth() - 1.5
	local c = visible.contact
	local lo, hi = BotTeam.blockSpan(visible.blockers)
	local blocked = lo ~= nil
	local zlo: number, zhi: number = lo or c.Z, hi or c.Z
	local centre = (zlo + zhi) / 2
	-- The line side: the hitter's side of the block (its sideline); a hitter square on the block takes its Z sign.
	local lineSign = if c.Z > centre + 0.5
		then 1
		elseif c.Z < centre - 0.5 then -1
		elseif c.Z ~= 0 then math.sign(c.Z)
		else 1
	local lineEdge = if lineSign > 0 then zhi else zlo
	local crossEdge = if lineSign > 0 then zlo else zhi
	local function at(x: number, z: number): Vector3
		return Vector3.new(dside * x, BotTeam.STANDING_Y, math.clamp(z, -hw, hw))
	end
	local function inShadow(x: number, z: number): boolean
		if not blocked then
			return false
		end
		local a, b = BotTeam.rayZ(c, zlo, x), BotTeam.rayZ(c, zhi, x)
		return z >= math.min(a, b) and z <= math.max(a, b)
	end
	local spots: { { role: string, pos: Vector3 } } = {}
	local function add(role: string, p: Vector3)
		table.insert(spots, { role = role, pos = p })
	end
	-- Part 9d (A-070): a pin attack whose straight line our block seals (the contact's own Z inside the block span) has
	-- no line to defend: the line spot moves to the short cross (the sharp angle past the block's inside edge, short).
	local sealed = blocked
		and Tune.get("Bot.SealLine") == 1
		and math.abs(c.Z) >= Config.Bot.SealPinZ
		and c.Z >= zlo
		and c.Z <= zhi
	if sealed then
		add(
			"line",
			at(R.ShortCrossDepth, BotTeam.rayZ(c, crossEdge, R.ShortCrossDepth) - lineSign * R.ShadowGap)
		)
	else
		add("line", at(R.LineDepth, BotTeam.rayZ(c, lineEdge, R.LineDepth) + lineSign * R.ShadowGap))
	end
	add("cross", at(R.CrossDepth, BotTeam.rayZ(c, crossEdge, R.CrossDepth) - lineSign * R.ShadowGap))
	-- The most open lane at depth x: the in-court Z outside the shadow farthest from every spot so far (a contact close
	-- to the net can shadow the whole width: then any Z).
	local function open(x: number): Vector3
		local best, bestD = at(x, 0), -math.huge
		local room = false
		for z = -hw, hw, 1 do
			room = room or not inShadow(x, z)
		end
		for z = -hw, hw, 1 do
			if not room or not inShadow(x, z) then
				local p = at(x, z)
				local d = math.huge
				for _, s in spots do
					d = math.min(d, (s.pos - p).Magnitude)
				end
				if d > bestD then
					best, bestD = p, d
				end
			end
		end
		return best
	end
	add("deep", open(R.DeepDepth))
	add("tip", at(R.TipDepth, if blocked then centre else c.Z))
	add("mid", open(R.MidDepth))
	local out: { [number]: Vector3 } = {}
	local roles: { [number]: string } = {}
	local o: ReadOptions = opts or {}
	local function flat(m: ReadMember, p: Vector3): number
		local dx, dz = m.pos.X - p.X, m.pos.Z - p.Z
		return math.sqrt(dx * dx + dz * dz) / math.max(m.speed, 1e-3)
	end
	local arrive: (ReadMember, Vector3) -> number = o.arrive or flat
	local left = if o.now then visible.contactAt - o.now else math.huge
	local ms = table.clone(members)
	table.sort(ms, function(a, b)
		return a.id < b.id
	end)
	-- The spots to fill: the first min(#spots, #members); then drop those nobody reaches in time.
	local fill: { { role: string, pos: Vector3 } } = {}
	local cost: { { number } } = {}
	local unreached = 0
	for k = 1, math.min(#spots, #ms) do
		local row: { number } = {}
		local any = false
		for col, m in ms do
			row[col] = arrive(m, spots[k].pos)
			any = any or row[col] <= left
		end
		if any then
			table.insert(fill, spots[k])
			table.insert(cost, row)
		else
			unreached += 1
		end
	end
	local match: { number }
	if o.match then
		match = BotTeam.matchMinMax(cost, #fill, #ms)
	else
		match = {}
		local used: { [number]: boolean } = {}
		for r = 1, #fill do
			local bestCol, bestT = 0, math.huge
			for col = 1, #ms do
				if not used[col] and cost[r][col] < bestT then
					bestCol, bestT = col, cost[r][col]
				end
			end
			match[r] = bestCol
			used[bestCol] = true
		end
	end
	local taken: { [number]: boolean } = {}
	for r, col in match do
		local m = ms[col]
		out[m.id] = fill[r].pos
		roles[m.id] = fill[r].role
		taken[col] = true
	end
	-- One member per unreached spot: the most-mass lane cell it reaches before the ball lands there.
	for _ = 1, unreached do
		local defs: { Defender } = {}
		for _, m in ms do
			if out[m.id] then
				table.insert(defs, { pos = out[m.id], speed = math.max(m.speed, 1e-3), delay = 0 })
			end
		end
		local odds = BotTeam.laneOdds(visible, visible.blockers, defs)
		local bestC: number? = nil
		local bestP, bestT = -math.huge, math.huge
		local bestPos: Vector3? = nil
		for col, m in ms do
			if not taken[col] then
				for _, odd in odds do
					if odd.p < bestP - 1e-12 then
						break -- sorted by p: nothing later beats the best
					end
					local cell = Vector3.new(odd.cell.X, BotTeam.STANDING_Y, odd.cell.Z)
					local t = arrive(m, cell)
					local lands = odd.traj.t0 + odd.flight - (o.now or 0)
					if t <= lands then
						if odd.p > bestP + 1e-12 or t < bestT then
							bestC, bestP, bestT, bestPos = col, odd.p, t, cell
						end
						break -- the first reachable one is this member's best
					end
				end
			end
		end
		if not bestC then
			break
		end
		local m = ms[bestC :: number]
		out[m.id] = bestPos :: Vector3
		roles[m.id] = "open"
		taken[bestC :: number] = true
	end
	return out, roles
end

-- Does a spike path cross the net plane inside a blocker's box (its net Z span, below its top)?
function BotTeam.pathBlocked(traj: Trajectory.Trajectory, blockers: { BlockView }): boolean
	if #blockers == 0 then
		return false
	end
	local tX = Trajectory.planeCrossTime(traj, "X", 0)
	if not tX then
		return false
	end
	local p = Trajectory.positionAt(traj, tX)
	local half = Tune.get("Block.Width") / 2 + Config.Ball.Diameter / 2
	for _, b in blockers do
		if math.abs(p.Z - b.pos.Z) <= half and p.Y <= b.top + Config.Ball.Diameter / 2 then
			return true
		end
	end
	return false
end

-- A-104: the gravity depth `dg` of a block wall. The spike from `contact` at `speed` (studs/s) aimed so the ball
-- centre crosses the net plane X = 0 at (`netY`, `netZ`) on the flatter of the two solutions (the shortest flight whose
-- launch speed is at most `speed`: TouchMath.buildSpikeTo's rule), flown with gravity `g` and drag `k` (nil = the
-- Spike feel, BallSim.feelFor) to the height `floorY` (nil = BallSim.floorContactY()). Returns its landing depth |X|
-- behind the net, nil when no such spike exists (`speed` too low, or the contact on / past the net plane).
-- With netY = the wall top + Ball.Diameter / 2 every ball that clears the wall crosses higher and so lands at depth >=
-- dg: a shadow landing shorter than dg has to go through the block. The straight line d = hb * dc / (hc - hb) is only
-- an upper bound (dg <= d). BotTeam.pathBlocked already decides each read lane on its own spike path, which is this rule
-- lane by lane (the BotTeam spec's equivalence row): a lane through the wall's Z span is blocked exactly when its cell
-- is shorter than the dg of its own crossing Z.
local DG_SCAN_STEP = 0.005 -- s: flight-time scan to the net plane (contact 3-5 studs off the net: ~0.03-0.06 s)
local DG_BISECTIONS = 40
local DG_MAX_T = 2 -- s: no spike to the net plane takes longer
function BotTeam.gravityDepth(
	contact: Vector3,
	netY: number,
	netZ: number,
	speed: number,
	g: number?,
	k: number?,
	floorY: number?
): number?
	if math.abs(contact.X) < 1e-6 or speed <= 0 then
		return nil
	end
	local gs, ks = g, k
	if gs == nil or ks == nil then
		local fg, fk = BallSim.feelFor("Spike")
		gs = gs or fg
		ks = ks or fk
	end
	local gg, kk = gs :: number, ks :: number
	local target = Vector3.new(0, netY, netZ)
	-- R-166: TouchMath.flatterFlightTime (buildSpikeTo's rule: its lower bracket from the no-drag bound
	-- |delta| / T - g T / 2 <= speed, then the scan and bisection).
	local delta = target - contact
	local found = TouchMath.flatterFlightTime(
		delta.X,
		delta.Y,
		delta.Z,
		speed,
		gg,
		kk,
		DG_MAX_T,
		DG_SCAN_STEP,
		DG_BISECTIONS
	)
	if not found then
		return nil
	end
	local b = found :: number
	local traj = Trajectory.new(contact, BallSim.solveLaunch(contact, target, b, gg, kk), 0, nil, gg, kk)
	local tL = Trajectory.timeAtHeight(traj, floorY or BallSim.floorContactY())
	if not tL or tL <= b then
		return nil
	end
	return math.abs(Trajectory.positionAt(traj, tL).X)
end

-- Softmax weights of `scores` at `temperature` (<= 1e-6: the argmax, ties shared). Scores are clamped to +-2 s.
function BotTeam.softmax(scores: { number }, temperature: number): { number }
	local out = {}
	local top = -math.huge
	for _, s in scores do
		top = math.max(top, math.clamp(s, -2, 2))
	end
	local sum = 0
	for i, s in scores do
		local v = math.clamp(s, -2, 2)
		local w = if temperature <= 1e-6
			then (if v >= top then 1 else 0)
			else math.exp((v - top) / temperature)
		out[i] = w
		sum += w
	end
	for i = 1, #out do
		out[i] = if sum > 0 then out[i] / sum else 0
	end
	return out
end

export type LaneOdd = {
	cell: Vector3,
	p: number,
	score: number,
	traj: Trajectory.Trajectory,
	flight: number,
	shadowed: boolean?, -- A-124 (b): true = the block covers its path (kept only with a shadowKeep > 0)
}

-- T-090 spec 2: the open-lane read. Every target cell of a spike from the predicted contact at the visible speed is
-- scored by how open it is past the block: cells whose path the block covers are dropped, the rest score
-- pathMargin(traj, flight, defenders) (the hitter's own model; no defenders = 0 each) + `noise(cell)` if given. Then a
-- softmax at `temperature` (nil = Tune "Bot.ReadTemperature"). Sorted by p (best first). The cells are the Bot.ReadCell
-- grid (a lane read, not an aim: coarser than the attack's Bot.TargetCell grid, 4x fewer path solves).
-- A-124 (b) (board 1 only; nil / <= 0 = the read above, unchanged): with `shadowKeep` in (0, 1] a cell the block covers
-- stays in the read (`shadowed` = true) at `shadowKeep` of the mass it would have without the block, and the read is
-- renormalised to 1 (where the ball lands given it gets past our block). The softmax then runs over every cell; the
-- block's share (1 - shadowKeep = Bot.BlockStopShare) is the block's, not a digger's. shadowKeep 1 = no block.
function BotTeam.laneOdds(
	visible: VisibleAttack,
	blockers: { BlockView },
	defenders: { Defender }?,
	temperature: number?,
	noise: ((Vector3) -> number)?,
	shadowKeep: number?
): { LaneOdd }
	local keep = if shadowKeep and shadowKeep > 0 then math.min(shadowKeep, 1) else nil
	local list: { LaneOdd } = {}
	local scores: { number } = {}
	for _, cell in BotTeam.targetCells(visible.side, Config.Bot.ReadCell) do
		local traj, _, flight =
			TouchMath.buildSpikeTo(visible.contact, cell, visible.speedPower, visible.side, visible.contactAt)
		if traj and flight then
			local shadowed = BotTeam.pathBlocked(traj, blockers)
			if keep or not shadowed then
				local s = if defenders then BotTeam.pathMargin(traj, flight, defenders) else 0
				if noise then
					s += noise(cell)
				end
				local o: LaneOdd = { cell = cell, p = 0, score = s, traj = traj, flight = flight }
				if keep then
					o.shadowed = shadowed
				end
				table.insert(list, o)
				table.insert(scores, s)
			end
		end
	end
	local ps = BotTeam.softmax(scores, temperature or Tune.get("Bot.ReadTemperature"))
	if keep then
		local sum = 0
		for i, o in list do
			if o.shadowed then
				ps[i] *= keep
			end
			sum += ps[i]
		end
		for i = 1, #ps do
			ps[i] = if sum > 0 then ps[i] / sum else 0
		end
	end
	for i, o in list do
		o.p = ps[i]
	end
	table.sort(list, function(a, b)
		if a.p ~= b.p then
			return a.p > b.p
		end
		if a.cell.X ~= b.cell.X then
			return a.cell.X < b.cell.X
		end
		return a.cell.Z < b.cell.Z
	end)
	return list
end

return BotTeam
