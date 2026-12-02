--!strict
-- BotServe (T-102): serve with intent. Pure: no services, no clock, no state of its own (the caller owns the Memory).
--
-- A bot serve scores the receiving team's visible positions and picks a target and a style:
--   * seams: the two nearest receivers both need over Bot.SeamTime and are within Bot.SeamTie of each other (who takes it?);
--   * the weakest passer: the target's owner (its fastest receiver) passed worse this match than the team's mean, as the
--     serving team saw it (Memory: pass quality per receiver, per receiving team);
--   * the hitter about to attack (serving at them disrupts the approach);
--   * deep corners vs short;
--   * honest risk: the line margin against the aim error (Bot.ServeAimErrorMin + Bot.ServeAimError x (1 - difficulty)
--     degrees, uniform +- on yaw and pitch), so a thin margin costs an expected Bot.ServeErrorCost;
--   * mixing: a softmax (Bot.ServeTemperature) over the Bot.ServeTop best targets, minus Bot.ServeRepeatPenalty for each
--     recent serve to the same zone (the anti-pattern term).
-- The style: a jump serve when the receivers' back line is shallow (gap to the baseline over Bot.ServeShallowGap), a float
-- when they are deep; never less than Bot.ServeJumpMin of either.
--
-- Every score is in seconds of the receivers' slack (the fastest one's reach time minus the ball's flight) so the gains read as "worth this much
-- extra running". The floater target follows the player's floater physics exactly (TouchMath.serveTarget, R-026's side
-- clamp keeps a floater in, so a floater carries no line risk); the jump serve is a spike (TouchMath.buildSpikeTo) and
-- can land out.
--
-- API:
--   BotServe.newMemory(); BotServe.notePass(mem, team, id, quality); BotServe.passOf(mem, team, id) -> mean?
--   BotServe.noteServe(mem, servingTeam, key); BotServe.recentOf(mem, servingTeam) -> { key }
--   BotServe.passQuality(contact, setterTarget) -> 0..1      the receive's quality: 1 - flat distance / Bot.ServePassScale
--   BotServe.receiversOf(defenders) -> { Receiver }               bare receivers (no ids / memory / hitter)
--   BotServe.receiversFrom(bots, team, defenders) -> { Receiver }  with ids + hitter flags (T-102 part 2 call sites)
--   BotServe.newTrack(); BotServe.onTouch(mem, tr, team, id, serve, contact, serveLanding?); BotServe.flush(mem, tr)
--                                                             the serve -> pass tracker that fills the Memory
--   BotServe.view(mem, servingTeam, receivingTeam, receivers) -> View    fills `pass` and `recent` from the memory
--   BotServe.zone(target, side) -> key                        3 x 3 zone of the receiving half ("d<depth><lateral>")
--   BotServe.parts(cell, view, side, level, margin?, flatDist?) -> Parts, score, owner
--   BotServe.pJump(view, side) -> 0..1
--   BotServe.choose(u, side, spot, facing, view, level) -> Choice       the serve task's style + floater aim
--   BotServe.jumpAim(u, level, contact, speedPower, side, view) -> (aim, cell?, key?)   at the jump serve's contact
--   BotServe.withError(u, aim, level) -> aim                  the aim error (yaw and pitch)
--   BotServe.yawError(u, aim, level) -> aim                   the floater's aim error (yaw only)
--   BotServe.uses(part) -> boolean                          T-102 part 3: Bot.ServeIntent on and that Bot.ServeIntentParts bit set
-- `u` is a uniform 0..1 sampler (the caller's seeded rng), so this module never needs BotBrain.

local BallSim = require("./BallSim")
local BotLimits = require("./BotLimits")
local BotTeam = require("./BotTeam")
local Config = require("./Config")
local Court = require("./Court")
local TouchMath = require("./TouchMath")
local Tune = require("./Tune")

local BotServe = {}

-- A receiver as the serving team sees it. `pos` / `speed` / `delay` as BotTeam.Defender.
export type Receiver = {
	pos: Vector3,
	speed: number,
	delay: number,
	id: number?, -- for the pass memory
	pass: number?, -- its mean pass quality this match (0..1), nil = not seen yet
	hitter: boolean?, -- about to attack after this reception
}

export type View = { receivers: { Receiver }, recent: { string }? }

export type Parts = {
	reach: number, -- s, the fastest receiver's time to the cell minus the ball's flight (its slack; > 0 = it can't get there)
	seam: number,
	weak: number,
	hitter: number,
	deep: number,
	risk: number, -- the expected error cost
	repeats: number, -- the anti-pattern penalty
}

export type Choice = {
	style: string, -- "floater" | "jump"
	aim: Vector3,
	target: Vector3, -- the floater's landing for `aim` before the aim error
	key: string,
	parts: Parts,
}

export type Memory = {
	passes: { [string]: { [number]: { sum: number, n: number } } },
	recent: { [string]: { string } },
}

type Sampler = () -> number

local function uniform(u: Sampler, a: number, b: number): number
	return a + (b - a) * u()
end

local function draw(u: Sampler, ps: { number }): number
	local x = u()
	local acc = 0
	for i, p in ps do
		acc += p
		if x < acc then
			return i
		end
	end
	return #ps
end

local function pitched(dir: Vector3, pitchDeg: number): Vector3
	local f = TouchMath.flatUnit(dir) or Vector3.xAxis
	local a = math.rad(pitchDeg)
	return f * math.cos(a) + Vector3.yAxis * math.sin(a)
end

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

-- Bare receivers (no ids, no pass memory, no hitter flags) from BotTeam.Defender entries.
function BotServe.receiversOf(defenders: { BotTeam.Defender }): { Receiver }
	local out: { Receiver } = {}
	for _, d in defenders do
		table.insert(out, { pos = d.pos, speed = d.speed, delay = d.delay })
	end
	return out
end

-- T-102 part 2: what a call site knows about a body (BotBrain.BotView has all of these).
export type Body = { id: number, team: string, role: string, slot: number, position: number? }

-- Receivers with ids and hitter flags: `defenders` is BotBrain.defenders(bots, team, ...) (the same bots, in order,
-- filtered to `team`). A hitter = a body with a set option after this reception (BotTeam.attackOption: front-row
-- outside / opposite / middle, back-row outside = pipe). Smaller teams' roles ("hitter") count too.
-- (Generic over the body type: a `{ BotView }` is not a `{ Body }` to the type checker, arrays are invariant.)
function BotServe.receiversFrom<B>(bots: { B }, team: string, defenders: { BotTeam.Defender }): { Receiver }
	local out: { Receiver } = {}
	local i = 0
	for _, raw in bots do
		local b = (raw :: any) :: Body
		if b.team ~= team then
			continue
		end
		i += 1
		local d = defenders[i]
		if not d then
			break
		end
		local option = BotTeam.attackOption(b.role, b.position or b.slot)
		table.insert(out, {
			pos = d.pos,
			speed = d.speed,
			delay = d.delay,
			id = b.id,
			hitter = option ~= nil or b.role == "hitter",
		})
	end
	return out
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

function BotServe.view(mem: Memory, servingTeam: string, receivingTeam: string, receivers: { Receiver }): View
	local out: { Receiver } = {}
	for _, r in receivers do
		local c = table.clone(r)
		if c.id ~= nil and c.pass == nil then
			c.pass = BotServe.passOf(mem, receivingTeam, c.id)
		end
		table.insert(out, c)
	end
	return { receivers = out, recent = table.clone(BotServe.recentOf(mem, servingTeam)) }
end

-- Scoring ---------------------------------------------------------------------------------------------------------

-- The 3 x 3 zone of `target` in the receiving half (`side` = the server's side: the receivers are on -side).
function BotServe.zone(target: Vector3, side: number): string
	local depth = math.clamp(math.floor(math.abs(target.X) / Court.halfLength() * 3), 0, 2)
	local lateral = math.clamp(math.floor((target.Z * side / Court.halfWidth() + 1) / 2 * 3), 0, 2)
	return `d{depth}{lateral}`
end

local function timeOf(r: Receiver, cell: Vector3): number
	local dx, dz = r.pos.X - cell.X, r.pos.Z - cell.Z
	return r.delay + math.sqrt(dx * dx + dz * dz) / r.speed
end

-- The aim error in degrees at `level`.
local function errorDeg(level: number): number
	return BotLimits.get("ServeAimErrorMin") + Tune.get("Bot.ServeAimError") * (1 - math.clamp(level, 0, 1))
end

-- The share of uniform +-e landings past a line `margin` away: max(0, e - margin) / (2e).
local function pOut(margin: number, e: number): number
	if e <= 1e-9 then
		return if margin < 0 then 1 else 0
	end
	return math.clamp((e - margin) / (2 * e), 0, 1)
end

-- The tunables one scoring pass reads (read once per choice: Tune.get per grid cell was most of the cost).
type Gains = {
	seamTime: number,
	seamTie: number,
	seam: number,
	weak: number,
	hitter: number,
	deep: number,
	errorCost: number,
	errorTan: number,
	repeat_: number,
}

local function gainsAt(level: number): Gains
	return {
		seamTime = Tune.get("Bot.SeamTime"),
		seamTie = Tune.get("Bot.SeamTie"),
		seam = Tune.get("Bot.ServeSeamGain"),
		weak = Tune.get("Bot.ServeWeakGain"),
		hitter = Tune.get("Bot.ServeHitterGain"),
		deep = Tune.get("Bot.ServeDeepGain"),
		errorCost = Tune.get("Bot.ServeErrorCost"),
		errorTan = math.tan(math.rad(errorDeg(level))),
		repeat_ = Tune.get("Bot.ServeRepeatPenalty"),
	}
end

local function score(
	cell: Vector3,
	view: View,
	side: number,
	k: Gains,
	margin: number?,
	flatDist: number?,
	flight: number?
): (Parts, number, Receiver?)
	local t1, t2 = math.huge, math.huge
	local owner: Receiver? = nil
	local passSum, passN = 0, 0
	for _, r in view.receivers do
		local t = timeOf(r, cell)
		if t < t1 then
			t1, t2, owner = t, t1, r
		elseif t < t2 then
			t2 = t
		end
		if r.pass ~= nil then
			passSum += r.pass
			passN += 1
		end
	end
	local reach = if t1 == math.huge then 0 else t1 - (flight or 0)
	local seam = if t1 > k.seamTime and t2 - t1 <= k.seamTie then k.seam else 0
	local weak = 0
	if owner and owner.pass ~= nil and passN > 1 then
		weak = k.weak * math.max(0, passSum / passN - owner.pass)
	end
	local hitter = if owner and owner.hitter then k.hitter else 0
	local deep = k.deep
		* math.clamp(math.abs(cell.X) / Court.halfLength(), 0, 1)
		* math.clamp(math.abs(cell.Z) / Court.halfWidth(), 0, 1)
	local risk = 0
	if margin ~= nil then
		risk = k.errorCost * pOut(margin, (flatDist or 0) * k.errorTan)
	end
	local repeats = 0
	local recent = view.recent
	if recent and #recent > 0 then
		local key = BotServe.zone(cell, side)
		for _, r in recent do
			if r == key then
				repeats += k.repeat_
			end
		end
	end
	local parts: Parts = {
		reach = reach,
		seam = seam,
		weak = weak,
		hitter = hitter,
		deep = deep,
		risk = risk,
		repeats = repeats,
	}
	return parts, reach + seam + weak + hitter + deep - risk - repeats, owner
end

-- The parts and the total score of serving to `cell`. `margin` (studs to the nearest line) and `flatDist` (studs from
-- the contact) give the line risk; nil margin = no risk (a floater). `flight` (s, default 0) is the ball's time to the
-- cell: the reach part is the receivers' time minus it (a high, slow serve to an empty spot is no ace). Returns the
-- parts, the score and the owner.
function BotServe.parts(
	cell: Vector3,
	view: View,
	side: number,
	level: number,
	margin: number?,
	flatDist: number?,
	flight: number?
): (Parts, number, Receiver?)
	return score(cell, view, side, gainsAt(level), margin, flatDist, flight)
end

-- T-102 part 3 (A-078, the split arms): which part of the serve intent is on. "style" = the float / jump mix by depth
-- (bit 1), "float" = the floater aim (bit 2), "jump" = the jump-serve aim at the contact (bit 4). Bot.ServeIntent 0 =
-- none; Bot.ServeIntentParts 7 (the default) = all, the part 2 behaviour.
-- Bit 8, "jitter" (T-102 part 3 step 2b, Q-046 item 2: a control arm): with the floater aim off, T-083's seam aim gets
-- the intent floater's own yaw error (BotServe.yawError) on top. With the floater aim on it changes nothing.
local PART_BIT = { style = 1, float = 2, jump = 4, jitter = 8 }
function BotServe.uses(part: "style" | "float" | "jump" | "jitter"): boolean
	if Tune.get("Bot.ServeIntent") == 0 then
		return false
	end
	local mask = math.floor(Tune.get("Bot.ServeIntentParts") + 0.5)
	return bit32.band(mask, PART_BIT[part]) ~= 0
end

-- The jump serve's share: a ramp on the back line's gap to the baseline, 0 at half Bot.ServeShallowGap, 1 at 1.5x;
-- clamped to [Bot.ServeJumpMin, 1 - Bot.ServeJumpMin].
function BotServe.pJump(view: View, _side: number): number
	local deepest = 0
	for _, r in view.receivers do
		deepest = math.max(deepest, math.abs(r.pos.X))
	end
	local gap = Court.halfLength() - deepest
	local s = Tune.get("Bot.ServeShallowGap")
	local m = Tune.get("Bot.ServeJumpMin")
	local p = if s <= 1e-9 then 1 else (gap - 0.5 * s) / s
	return math.clamp(p, m, 1 - m)
end

type Scored = { score: number, aim: Vector3, target: Vector3, parts: Parts, cell: Vector3? }

-- The softmax draw among the Bot.ServeTop best (scores shifted so the best is 0: BotTeam.softmax clamps to +-2).
local function pick(u: Sampler, list: { Scored }): Scored?
	if #list == 0 then
		return nil
	end
	table.sort(list, function(a, b)
		return a.score > b.score
	end)
	local top = list[1].score
	local pool: { number } = {}
	for i = 1, math.min(#list, Config.Bot.ServeTop) do
		pool[i] = list[i].score - top
	end
	return list[draw(u, BotTeam.softmax(pool, Tune.get("Bot.ServeTemperature")))]
end

-- The floater's aim grid and landings from `spot` (yaw -25..25 by 2.5, pitch 0..70 by 5; landings inside
-- Bot.TargetInset), cached by the spot, the facing and the serve tunables the landing reads.
type GridCell = { aim: Vector3, target: Vector3, flight: number }
local gridCache: { [string]: { GridCell } } = {}
local gridCount = 0

local function floaterGrid(spot: Vector3, facing: Vector3, side: number): { GridCell }
	local key = string.format(
		"%.17g|%.17g|%.17g|%.17g|%.17g|%d|%.17g|%.17g|%.17g|%.17g|%.17g|%.17g|%.17g|%.17g|%.17g",
		spot.X,
		spot.Y,
		spot.Z,
		facing.X,
		facing.Z,
		side,
		Tune.get("Serve.ShortDepth"),
		Tune.get("Serve.LongDepth"),
		Tune.get("Serve.SideMargin"),
		Tune.get("Serve.MaxYawDegrees"),
		Tune.get("Serve.FloaterFlightTime"),
		Tune.get("Serve.NetClearance"),
		Tune.get("BallFeel.Serve.GravityScale"),
		Tune.get("BallFeel.Serve.Drag"),
		Tune.get("Ball.TimeScale") -- T-140: the grid's flight times are ball time
	)
	local hit = gridCache[key]
	if hit then
		return hit
	end
	local contact = TouchMath.serveHand(CFrame.lookAt(spot, spot + facing), 1)
	local inset = Config.Bot.TargetInset
	local g, k = BallSim.feelFor("Serve")
	local out: { GridCell } = {}
	for pitch = 0, 70, 5 do
		for yaw = -25, 25, 2.5 do
			local a = TouchMath.rotateYaw(pitched(facing, pitch), yaw)
			local target = TouchMath.serveTarget(contact, a, facing, side, 1)
			if
				math.abs(target.X) <= Court.halfLength() - inset
				and math.abs(target.Z) <= Court.halfWidth() - inset
			then
				table.insert(
					out,
					{ aim = a, target = target, flight = (TouchMath.serveFlightTime(contact, target, g, k)) }
				)
			end
		end
	end
	if gridCount >= 256 then -- serve spots are random in Z: keep the cache bounded
		table.clear(gridCache)
		gridCount = 0
	end
	gridCache[key] = out
	gridCount += 1
	return out
end

-- The serve task's choice: the style (pJump), and the floater aim over a yaw / pitch grid (T-083's, with the pitch up to
-- 70 so short serves exist; landings inside Bot.TargetInset), with the floater's aim error on top. A jump serve keeps the floater aim as its task aim (the spike
-- aim is chosen at the contact: BotServe.jumpAim).
function BotServe.choose(
	u: Sampler,
	side: number,
	spot: Vector3,
	facing: Vector3,
	view: View,
	level: number
): Choice
	local jump = u() < BotServe.pJump(view, side)
	local list: { Scored } = {}
	local k = gainsAt(level)
	for _, g in floaterGrid(spot, facing, side) do
		local parts, total = score(g.target, view, side, k, nil, nil, g.flight)
		table.insert(list, { score = total, aim = g.aim, target = g.target, parts = parts })
	end
	local best = pick(u, list)
	local aim = if best then best.aim else facing
	local target = if best
		then best.target
		else TouchMath.serveTarget(
			TouchMath.serveHand(CFrame.lookAt(spot, spot + facing), 1),
			aim,
			facing,
			side,
			1
		)
	local parts = if best
		then best.parts
		else { reach = 0, seam = 0, weak = 0, hitter = 0, deep = 0, risk = 0, repeats = 0 }
	return {
		style = if jump then "jump" else "floater",
		aim = BotServe.yawError(u, aim, level),
		target = target,
		key = BotServe.zone(target, side),
		parts = parts,
	}
end

-- The floater's aim error: yaw only, uniform in +- errorDeg(level) (BotServe.choose; the bit 8 control arm).
function BotServe.yawError(u: Sampler, aim: Vector3, level: number): Vector3
	return TouchMath.rotateYaw(aim, uniform(u, -1, 1) * errorDeg(level))
end

-- The aim error: yaw and pitch each uniform in +- errorDeg(level).
function BotServe.withError(u: Sampler, aim: Vector3, level: number): Vector3
	local e = errorDeg(level)
	local yawed = TouchMath.rotateYaw(aim, uniform(u, -1, 1) * e)
	local out = pitched(yawed, TouchMath.pitchDegrees(yawed) + uniform(u, -1, 1) * e)
	return out * aim.Magnitude
end

-- At the jump serve's contact: every reachable target cell (BotTeam.targetCells, TouchMath.buildSpikeTo at
-- `speedPower`), scored with the line risk, drawn, and the aim error on top. nil cell = nothing reachable (the aim is
-- then straight across, pitched 0, with the error).
function BotServe.jumpAim(
	u: Sampler,
	level: number,
	contact: Vector3,
	speedPower: number,
	side: number,
	view: View
): (Vector3, Vector3?, string?)
	local list: { Scored } = {}
	local k = gainsAt(level)
	local hl, hw = Court.halfLength(), Court.halfWidth()
	for _, cell in BotTeam.targetCells(side) do
		local traj, _, flight = TouchMath.buildSpikeTo(contact, cell, speedPower, side)
		if traj then
			local margin = math.min(hl - math.abs(cell.X), hw - math.abs(cell.Z))
			local dx, dz = cell.X - contact.X, cell.Z - contact.Z
			local parts, total = score(cell, view, side, k, margin, math.sqrt(dx * dx + dz * dz), flight)
			table.insert(
				list,
				{ score = total, aim = traj.v0.Unit, target = cell, parts = parts, cell = cell }
			)
		end
	end
	local best = pick(u, list)
	if not best then
		return BotServe.withError(u, Vector3.new(-side, 0, 0), level), nil, nil
	end
	return BotServe.withError(u, best.aim, level), best.cell, BotServe.zone(best.target, side)
end

return BotServe
