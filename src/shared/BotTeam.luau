--!strict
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

local Config = require("./Config")
local Court = require("./Court")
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
}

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

local cellCache: { [number]: { Vector3 } } = {}

-- Target grid over the opponent's court of a hitter on `side` (Bot.TargetCell cells, Bot.TargetInset off the lines).
function BotTeam.targetCells(side: number): { Vector3 }
	local cached = cellCache[side]
	if cached then
		return cached
	end
	local out = {}
	local size, inset = Config.Bot.TargetCell, Config.Bot.TargetInset
	local hl, hw = Court.halfLength() - inset, Court.halfWidth() - inset
	local nx = math.max(math.floor((hl - 2) / size), 1)
	local nz = math.max(math.floor(2 * hw / size), 1)
	for i = 0, nx do
		local x = -side * (2 + (hl - 2) * i / nx)
		for j = 0, nz do
			table.insert(out, Vector3.new(x, 0, -hw + 2 * hw * j / nz))
		end
	end
	cellCache[side] = out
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
-- (INTERCEPT_Y) within reach() studs of its root, or — below DIVE_Y — dive for it: diveReach() more studs, diveTime()
-- into the lunge (its box meets the ball at ~70 % of Dive.Duration, as BotBrain's dive plan). The margin is the
-- smallest (defender's time to get there - ball time there) over the path's low part (from the descent through
-- INTERCEPT_Y to the landing, `samples` points). Positive = no defender gets there in time.
BotTeam.INTERCEPT_Y = BotTeam.STANDING_Y + 2.5
BotTeam.DIVE_Y = Config.Dive.BoxSize.Height + 0.5
-- R-049: the receive box width and the dive distance / duration are live-tuned; read them at use time.
function BotTeam.reach(): number
	return Tune.get("Receive.BoxSize.Width") / 2 -- the receive slab's half width
end
function BotTeam.diveTime(): number
	return Tune.get("Dive.Duration") * 0.7
end
function BotTeam.diveReach(): number
	return Tune.get("Dive.Distance") * (1 - 0.3 * 0.3)
		+ Config.Dive.BoxForward
		+ Config.Dive.BoxSize.Length / 2
end

function BotTeam.pathMargin(
	traj: Trajectory.Trajectory,
	flight: number,
	defenders: { Defender },
	samples: number?
): number
	local n = samples or 6
	local tEnd = traj.t0 + flight
	local tLow = Trajectory.timeAtHeight(traj, BotTeam.INTERCEPT_Y) or tEnd
	tLow = math.clamp(tLow, traj.t0, tEnd)
	local margin = math.huge
	local reach, diveReach, diveTime = BotTeam.reach(), BotTeam.diveReach(), BotTeam.diveTime()
	for i = 0, n do
		local t = tLow + (tEnd - tLow) * i / n
		local p = Trajectory.positionAt(traj, t)
		local low = p.Y <= BotTeam.DIVE_Y
		for _, d in defenders do
			local dx, dz = d.pos.X - p.X, d.pos.Z - p.Z
			local dist = math.sqrt(dx * dx + dz * dz)
			local need = d.delay + math.max(dist - reach, 0) / d.speed
			if low then
				local dive = d.delay + math.max(dist - diveReach, 0) / d.speed + diveTime
				need = math.min(need, dive)
			end
			margin = math.min(margin, need - (t - traj.t0))
		end
	end
	return margin
end

-- R-054 step 1 (diagnostics): who gets to a spike first, by pathMargin's reach model (stand reach, or dive below
-- DIVE_Y). Each defender may carry `pre`: studs it already covered before t0 (a head start, e.g. moving from the set's
-- peak to the best spot for this attack). Per defender, slack = the largest (ball time - defender's need) over the
-- path's low part; `best` = the defender index with the largest slack. tti = flight - slack (the best defender's
-- time-to-intercept on the same scale as flight: tti <= flight = reachable). With every pre nil,
-- slack == -pathMargin (same samples).
export type DigReach = { best: number?, slack: number, tti: number, flight: number }

function BotTeam.digReach(
	traj: Trajectory.Trajectory,
	flight: number,
	defenders: { Defender & { pre: number? } },
	samples: number?
): DigReach
	local n = samples or 6
	local tEnd = traj.t0 + flight
	local tLow = Trajectory.timeAtHeight(traj, BotTeam.INTERCEPT_Y) or tEnd
	tLow = math.clamp(tLow, traj.t0, tEnd)
	local reach, diveReach, diveTime = BotTeam.reach(), BotTeam.diveReach(), BotTeam.diveTime()
	local best: number?, bestSlack = nil, -math.huge
	for k, d in defenders do
		local pre = d.pre or 0
		local slack = -math.huge
		for i = 0, n do
			local t = tLow + (tEnd - tLow) * i / n
			local p = Trajectory.positionAt(traj, t)
			local dx, dz = d.pos.X - p.X, d.pos.Z - p.Z
			local dist = math.sqrt(dx * dx + dz * dz) - pre
			local need = d.delay + math.max(dist - reach, 0) / d.speed
			if p.Y <= BotTeam.DIVE_Y then
				need = math.min(need, d.delay + math.max(dist - diveReach, 0) / d.speed + diveTime)
			end
			slack = math.max(slack, (t - traj.t0) - need)
		end
		if slack > bestSlack then
			best, bestSlack = k, slack
		end
	end
	return { best = best, slack = bestSlack, tti = flight - bestSlack, flight = flight }
end

return BotTeam
