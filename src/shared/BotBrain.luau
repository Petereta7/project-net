--!strict
-- T-081 / T-082 bot brain (pure, shared): drives tests/MatchSim's headless bots and the server's BotService bots.
--
-- The brain only reads what a player could see: the live trajectory (and its BallSim.plan), the rally state, every
-- bot's root / facing / airborne state. It never reads another bot's pending task. It decides; MatchSim applies the
-- physics (run / jump / dive) and sends the touches through the same server checks a player's request goes through.
--
-- Per ball (each new trajectory) `assign` gives every bot of a team a Task:
--   * ball coming to our side, touch 1 -> receive toward the setter spot (dive if the receive can't be reached on foot);
--     touch 2 -> set toward the attacker (receive pass if no set height is reachable); touch 3 -> spike (an attack plan:
--     contact time, jump charge, take-off point and time from JumpMath), else a free ball over the net.
--   * opponents' set in the air near the net -> one blocker jumps at the net in front of the predicted attack point.
--   * everyone else walks back to a base spot.
-- Serve: random floater or jump serve (an attack plan on the JumpToss, take-off behind the baseline).
-- Noise: every timed decision gets a seeded error of -3..+3 frames and aims get a small yaw / pitch error.

local BallSim = require("./BallSim")
local Config = require("./Config")
local Court = require("./Court")
local DiveMath = require("./DiveMath")
local JumpMath = require("./JumpMath")
local TouchMath = require("./TouchMath")
local Trajectory = require("./Trajectory")
local Tune = require("./Tune")

local BotBrain = {}

BotBrain.G = 196.2 -- character gravity (Workspace.Gravity)
BotBrain.CUT = Config.Jump.FloatGravityCut
BotBrain.W = JumpMath.windowFromTime(Config.Jump.FloatTime, BotBrain.G, BotBrain.CUT)
BotBrain.STANDING_Y = 3 -- T062 rig standing root height (tests/StillpointAccuracy)
BotBrain.REACTION = 0.12 -- s before a bot starts moving for a new ball
BotBrain.RUNUP = 0.3 -- s of straight sprint before a running take-off
BotBrain.STANCE_LEAD = 0.45 -- s before the receive contact the bot drops into the bump stance

-- Seeded RNG (Park-Miller minimal standard; every product < 2^47, exact in doubles) ---------------------------------

export type Rng = { state: number }

function BotBrain.rng(seed: number): Rng
	local s = math.floor(math.abs(seed)) % 2147483646 + 1
	return { state = s }
end

function BotBrain.next(r: Rng): number
	r.state = (r.state * 48271) % 2147483647
	return (r.state - 1) / 2147483646
end

function BotBrain.range(r: Rng, a: number, b: number): number
	return a + (b - a) * BotBrain.next(r)
end

function BotBrain.chance(r: Rng, p: number): boolean
	return BotBrain.next(r) < p
end

-- -3..+3 whole frames.
function BotBrain.frameNoise(r: Rng): number
	return math.floor(BotBrain.next(r) * 7) - 3
end

-- Jumps (the floated jump, JumpMath) -------------------------------------------------------------------------------

function BotBrain.launchVy(charge: number, running: boolean): number
	local h = JumpMath.chargedLaunchHeight(
		charge,
		running,
		Config.Jump :: any,
		BotBrain.G,
		BotBrain.W,
		BotBrain.CUT
	)
	return math.sqrt(2 * BotBrain.G * math.max(h, 0))
end

function BotBrain.rise(vy0: number, tau: number): number
	return JumpMath.riseAfter(vy0, tau, BotBrain.G, BotBrain.W, BotBrain.CUT)
end

function BotBrain.airTime(vy0: number): number
	return JumpMath.timeToLand(0, vy0, BotBrain.G, BotBrain.W, BotBrain.CUT)
end

-- Seconds from take-off to the apex (vy = 0): full gravity down to the window, the cut gravity inside it.
function BotBrain.apexTime(vy0: number): number
	local g, w, c = BotBrain.G, BotBrain.W, BotBrain.CUT
	if vy0 <= w then
		return vy0 / (g * (1 - c))
	end
	return (vy0 - w) / g + w / (g * (1 - c))
end

-- Rising-branch time whose rise is `need` (bisection; rise is monotonic up to the apex). nil if above the apex.
local function risingTime(vy0: number, need: number): number?
	local ta = BotBrain.apexTime(vy0)
	if need > BotBrain.rise(vy0, ta) then
		return nil
	end
	local lo, hi = 0, ta
	for _ = 1, 30 do
		local m = (lo + hi) / 2
		if BotBrain.rise(vy0, m) < need then
			lo = m
		else
			hi = m
		end
	end
	return hi
end

-- Geometry ---------------------------------------------------------------------------------------------------------

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function flatDist(a: Vector3, b: Vector3): number
	return (flat(a) - flat(b)).Magnitude
end

-- Own court X sign for a team (-1 = A, +1 = B), and the facing toward the opponent.
function BotBrain.sideSign(team: string): number
	return if team == "A" then -1 else 1
end

function BotBrain.netFacing(side: number): Vector3
	return Vector3.new(-side, 0, 0)
end

-- Aim vector: horizontal `dir` pitched up by `pitchDeg`.
function BotBrain.pitched(dir: Vector3, pitchDeg: number): Vector3
	local f = TouchMath.flatUnit(dir) or Vector3.xAxis
	local a = math.rad(pitchDeg)
	return f * math.cos(a) + Vector3.yAxis * math.sin(a)
end

-- Pitch (0..90, from level) and charge giving a horizontal distance `d` on a lerp(short, long, 1 - pitch / 90) scale
-- whose shortest distance can be scaled down to `minFactor` by the charge (receives); sets pass minFactor 1.
local function pitchFor(d: number, short: number, long: number, minFactor: number): (number, number)
	if d >= short then
		local p = 90 * (1 - math.clamp((d - short) / (long - short), 0, 1))
		return p, 1
	end
	local f = math.clamp(d / short, minFactor, 1)
	local charge = if minFactor < 1 then (f - minFactor) / (1 - minFactor) else 1
	return 90, charge
end

-- The time the live path ends for planning: the first of its net / tape / antenna / landing events.
function BotBrain.planEnd(plan: BallSim.Plan): number
	local t = plan.landTime
	for _, e in { plan.netTime, plan.tapeTime, plan.faultTime } do
		if e and e < t then
			t = e
		end
	end
	return t
end

-- Bot view ---------------------------------------------------------------------------------------------------------

export type Task = {
	kind: string, -- "base" | "receive" | "set" | "attack" | "block" | "dive" | "serve" | "free"
	goal: Vector3, -- where to stand (X / Z)
	goalAt: number, -- when to be there
	facing: Vector3,
	pressKind: string?, -- "Receive" | "Set" | "Spike" | "Serve"
	pressAt: number?,
	aim: Vector3?,
	charge: number?,
	stanceFrom: number?,
	jumpAt: number?,
	jumpCharge: number?,
	running: boolean?,
	runFrom: number?,
	diveAt: number?,
	diveDir: Vector3?,
	style: string?, -- serve: "floater" | "jump"
	tossAt: number?,
	stillpoint: boolean?, -- attack: try Stillpoint at the contact
	targetSide: number?, -- attack / free ball: the X sign of the court to hit into
}

export type BotView = {
	id: number,
	team: string,
	side: number,
	pos: Vector3,
	facing: Vector3,
	airborne: boolean,
	busy: boolean, -- diving / recovering / charging a jump: can't take a new ground task
	stamina: number,
	role: string, -- "setter" | "hitter" | "def"
	slot: number,
}

export type Rally = {
	possession: string?,
	touches: number,
	lastToucher: number?,
	lastWasBlock: boolean,
	servingTeam: string,
	serveLive: boolean,
}

export type World = {
	now: number,
	dt: number,
	traj: Trajectory.Trajectory,
	plan: BallSim.Plan,
	kind: string,
	toucher: number?,
	rally: Rally,
	bots: { BotView },
	oneVsOne: boolean,
	rng: Rng,
}

local function speedOf(b: BotView): number
	return if b.stamina > 1 then Config.Movement.SprintSpeed else Config.Movement.WalkSpeed
end

local function reach(b: BotView, goal: Vector3, now: number, at: number): boolean
	return BotBrain.REACTION + flatDist(b.pos, goal) / speedOf(b) <= at - now
end

-- Base spots by slot (distance from the net, Z), side-relative.
local BASE = {
	{ x = 10, z = 0 }, -- setter
	{ x = 6, z = -18 },
	{ x = 40, z = 14 },
	{ x = 40, z = -14 },
	{ x = 6, z = 18 },
	{ x = 26, z = 0 },
}
local SOLO_BASE = { x = 30, z = 0 }

function BotBrain.baseSpot(side: number, slot: number, teamSize: number): Vector3
	local b = if teamSize == 1 then SOLO_BASE else BASE[slot]
	return Vector3.new(side * b.x, BotBrain.STANDING_Y, b.z)
end

function BotBrain.setterSpot(side: number): Vector3
	return Vector3.new(side * 8, BotBrain.STANDING_Y, 0)
end

-- Intercept: the descending time the ball centre is at height `y`, after `from` + reaction and before `untilT`, over
-- our own side. Returns (time, ball position) or nil.
local function descendingAt(
	traj: Trajectory.Trajectory,
	y: number,
	from: number,
	untilT: number,
	side: number
): (number?, Vector3?)
	local t = Trajectory.timeAtHeight(traj, y)
	if not t or t <= from + BotBrain.REACTION or t >= untilT then
		return nil, nil
	end
	local p = Trajectory.positionAt(traj, t)
	if p.X * side < 1 or math.abs(p.X) > Court.halfLength() + 8 or math.abs(p.Z) > Court.halfWidth() + 8 then
		return nil, nil
	end
	return t, p
end

-- Attack plan: contact time, jump charge, take-off time and point so the spike hand (TouchMath.spikeHand) is at the ball.
export type AttackPlan = {
	tc: number,
	jumpAt: number,
	charge: number,
	running: boolean,
	takeoff: Vector3,
	runFrom: number?,
	goal: Vector3,
	goalAt: number,
}

local CHARGES = { 0, 0.5, 1 }

function BotBrain.planAttack(
	b: BotView,
	traj: Trajectory.Trajectory,
	now: number,
	untilT: number,
	facing: Vector3,
	running: boolean,
	serve: boolean,
	margin: number? -- serve: studs the take-off stays behind the baseline (default 0.3)
): AttackPlan?
	local s = Config.Spike
	local step = 1 / 30
	local tc = now + BotBrain.REACTION + 0.2
	while tc < untilT - 0.02 do
		local ball = Trajectory.positionAt(traj, tc)
		local root = flat(ball) - facing * s.HandForward
		local rootOk = serve or (root.X * b.side >= 0.6 and math.abs(root.X) <= Court.halfLength())
		if rootOk and math.abs(root.Z) <= Court.halfWidth() + 4 then
			local need = ball.Y - s.HandUp - BotBrain.STANDING_Y
			for _, charge in CHARGES do
				local vy0 = BotBrain.launchVy(charge, running)
				local ta = BotBrain.apexTime(vy0)
				local apexRise = BotBrain.rise(vy0, ta)
				local tau: number? = nil
				if math.abs(apexRise - need) <= 1.2 then
					tau = ta
				else
					tau = risingTime(vy0, need)
				end
				if tau and tau >= 0.12 then
					local hvel = if running then facing * Config.Movement.SprintSpeed else Vector3.zero
					local takeoff = root - hvel * tau
					local jumpAt = tc - tau
					local okSpot = if serve
						then Court.behindBaseline(takeoff.X, if b.side < 0 then "A" else "B") and math.abs(
							takeoff.X
						) >= Court.halfLength() + (margin or 0.3)
						else takeoff.X * b.side >= 0.6
					local chargeFrom = jumpAt - charge * Config.Jump.ChargeTime
					if okSpot and serve and running then
						-- Jump serve: sprint straight from where the server stands to the take-off point.
						local ahead = flat(takeoff) - flat(b.pos)
						local d = ahead:Dot(facing)
						local runFrom = jumpAt - d / Config.Movement.SprintSpeed
						local lateral = (ahead - facing * d).Magnitude
						if
							d >= 1
							and lateral <= 0.5
							and runFrom >= now + BotBrain.REACTION
							and chargeFrom >= now
						then
							return {
								tc = tc,
								jumpAt = jumpAt,
								charge = charge,
								running = true,
								takeoff = takeoff,
								runFrom = runFrom,
								goal = b.pos,
								goalAt = runFrom,
							}
						end
					elseif okSpot and chargeFrom >= now + BotBrain.REACTION then
						local goal = if running
							then takeoff - facing * Config.Movement.SprintSpeed * BotBrain.RUNUP
							else takeoff
						local goalAt = if running then jumpAt - BotBrain.RUNUP else chargeFrom
						if serve and running then
							goalAt = math.min(goalAt, chargeFrom)
						end
						if reach(b, goal, now, goalAt) then
							return {
								tc = tc,
								jumpAt = jumpAt,
								charge = charge,
								running = running,
								takeoff = takeoff,
								runFrom = if running then jumpAt - BotBrain.RUNUP else nil,
								goal = goal,
								goalAt = goalAt,
							}
						end
					end
				end
			end
		end
		tc += step
	end
	return nil
end

-- A random spike target inside the opponent's court (X sign `targetSide`).
function BotBrain.spikeTarget(r: Rng, targetSide: number): Vector3
	local hl, hw = Court.halfLength(), Court.halfWidth()
	return Vector3.new(targetSide * BotBrain.range(r, 4, hl - 2), 0, BotBrain.range(r, -(hw - 2), hw - 2))
end

-- The aim of a spike from `contact` at `speedPower` (= power x spikeSpeed(charge) / MaxSpeed): buildSpikeTo toward a
-- random target (up to 6 tries), else along the facing pitched 12 degrees down. Plus the aim error.
function BotBrain.spikeAim(
	r: Rng,
	contact: Vector3,
	speedPower: number,
	side: number,
	facing: Vector3
): (Vector3, Vector3?)
	for _ = 1, 6 do
		local target = BotBrain.spikeTarget(r, -side)
		local traj = TouchMath.buildSpikeTo(contact, target, speedPower, side)
		if traj then
			local aim = TouchMath.rotateYaw(traj.v0.Unit, BotBrain.range(r, -1.5, 1.5))
			return aim, target
		end
	end
	return BotBrain.pitched(facing, -12), nil
end

-- Assign -----------------------------------------------------------------------------------------------------------

local function baseTask(b: BotView, teamSize: number, now: number): Task
	return {
		kind = "base",
		goal = BotBrain.baseSpot(b.side, b.slot, teamSize),
		goalAt = now + 3,
		facing = BotBrain.netFacing(b.side),
	}
end

local function noise(w: World): number
	return BotBrain.frameNoise(w.rng) * w.dt
end

local function receiveTask(w: World, b: BotView, t: number, p: Vector3, target: Vector3, kind: string): Task
	local dir = TouchMath.flatUnit(flat(target) - flat(p)) or BotBrain.netFacing(b.side)
	local d = flatDist(target, p)
	local r = Config.Receive
	local pitch, charge = pitchFor(d, r.ShortDistance, r.LongDistance, r.DistanceAtZeroCharge)
	pitch = math.clamp(pitch + BotBrain.range(w.rng, -3, 3), 0, 90)
	local aim = TouchMath.rotateYaw(BotBrain.pitched(dir, pitch), BotBrain.range(w.rng, -3, 3))
	return {
		kind = kind,
		goal = Vector3.new(p.X, BotBrain.STANDING_Y, p.Z),
		goalAt = t - 0.1,
		facing = dir,
		pressKind = "Receive",
		pressAt = t - 0.05 + noise(w),
		aim = aim,
		charge = charge,
		stanceFrom = t - BotBrain.STANCE_LEAD,
	}
end

-- T-082 (found in Studio): a set never travels less than Set.ShortDistance, so a setter close to the net aiming at a
-- spot ~4 studs off it sent the ball over the net. Keep the set's end on our side (>= 2 studs off the net): turn the
-- direction toward running along the net (keeping its Z sign) just enough. `side` = our court's X sign.
function BotBrain.setDirection(p: Vector3, target: Vector3, side: number): Vector3
	local dir = TouchMath.flatUnit(flat(target) - flat(p)) or BotBrain.netFacing(side)
	local d = math.max(flatDist(target, p), Tune.get("Set.ShortDistance"))
	if (p.X + dir.X * d) * side >= 2 then
		return dir
	end
	local maxIn = math.max(p.X * side - 2, 0)
	local ax = -side * math.min(maxIn / d, 1)
	local zs = if math.abs(dir.Z) > 1e-3 then math.sign(dir.Z) elseif p.Z > 0 then -1 else 1
	return Vector3.new(ax, 0, zs * math.sqrt(math.max(1 - ax * ax, 0)))
end

local function setTask(w: World, b: BotView, t: number, p: Vector3, target: Vector3): Task
	local dir = BotBrain.setDirection(p, target, b.side)
	local sc = Config.Set
	local pitch = pitchFor(flatDist(target, p), sc.ShortDistance, sc.LongDistance, 1)
	pitch = math.clamp(pitch + BotBrain.range(w.rng, -3, 3), 0, 90)
	return {
		kind = "set",
		goal = Vector3.new(p.X, BotBrain.STANDING_Y, p.Z),
		goalAt = t - 0.1,
		facing = dir,
		pressKind = "Set",
		pressAt = t - 0.03 + noise(w),
		aim = TouchMath.rotateYaw(BotBrain.pitched(dir, pitch), BotBrain.range(w.rng, -2, 2)),
	}
end

local function attackTask(w: World, b: BotView, a: AttackPlan, facing: Vector3, stillpoint: boolean): Task
	local n = noise(w)
	return {
		kind = "attack",
		goal = a.goal,
		goalAt = a.goalAt,
		facing = facing,
		pressKind = "Spike",
		pressAt = a.tc + noise(w),
		jumpAt = a.jumpAt + n,
		jumpCharge = a.charge,
		running = a.running,
		runFrom = if a.runFrom then a.runFrom + n else nil,
		stillpoint = stillpoint,
		targetSide = -b.side,
	}
end

-- A dive at the ball's low point: the lunge's box (TouchMath.diveBox) meets the ball at ~70 % of the lunge.
local function diveTask(w: World, b: BotView, traj: Trajectory.Trajectory, untilT: number): Task?
	local t, p = descendingAt(traj, 1.6, w.now, untilT, b.side)
	if not t or not p then
		return nil
	end
	local dir = TouchMath.flatUnit(flat(p) - flat(b.pos))
	if not dir then
		return nil
	end
	local into = Tune.get("Dive.Duration") * 0.7
	local start = flat(p) - dir * (DiveMath.lungeOffset(into) + Config.Dive.BoxForward)
	local diveAt = t - into
	if not reach(b, start, w.now, diveAt) then
		return nil
	end
	return {
		kind = "dive",
		goal = Vector3.new(start.X, BotBrain.STANDING_Y, start.Z),
		goalAt = diveAt,
		facing = dir,
		diveAt = diveAt + noise(w),
		diveDir = dir,
	}
end

local function nearestFirst(list: { BotView }, p: Vector3): { BotView }
	local out = table.clone(list)
	table.sort(out, function(x, y)
		local dx, dy = flatDist(x.pos, p), flatDist(y.pos, p)
		if dx ~= dy then
			return dx < dy
		end
		return x.id < y.id
	end)
	return out
end

-- New tasks for `team` (one call per new trajectory). `stillpointReady(id)` = the bot's Stillpoint is off cooldown.
function BotBrain.assign(w: World, team: string, stillpointReady: (number) -> boolean): { [number]: Task }
	local tasks: { [number]: Task } = {}
	local mine: { BotView } = {}
	for _, b in w.bots do
		if b.team == team then
			table.insert(mine, b)
		end
	end
	local n = #mine
	local side = BotBrain.sideSign(team)
	for _, b in mine do
		tasks[b.id] = baseTask(b, n, w.now)
	end
	local rally, plan, traj = w.rally, w.plan, w.traj
	if w.kind == "Toss" or w.kind == "JumpToss" or plan.faultTime then
		return tasks
	end
	local untilT = BotBrain.planEnd(plan)
	local landSide = if plan.landPos.X < 0 then -1 else 1
	if plan.netTime then
		landSide = if traj.p0.X < 0 then -1 else 1 -- it bounces back off the net
	end

	if landSide ~= side then
		-- Defending: block the opponents' set near the net (not in 1v1).
		if w.kind == "Set" and n >= 2 and rally.possession ~= team then
			local yA = math.min(Trajectory.positionAt(traj, Trajectory.apexTime(traj)).Y - 0.5, 14.5)
			local tA = Trajectory.timeAtHeight(traj, yA)
			if tA and tA < untilT then
				local p = Trajectory.positionAt(traj, tA)
				if math.abs(p.X) <= 10 and p.X * side < 0 then
					local spot = Vector3.new(side * 1.5, BotBrain.STANDING_Y, math.clamp(p.Z, -26, 26))
					local vy0 = BotBrain.launchVy(0, false)
					local jumpAt = tA + 0.05 - BotBrain.apexTime(vy0)
					for _, b in nearestFirst(mine, spot) do
						if not b.airborne and not b.busy and reach(b, spot, w.now, jumpAt) then
							tasks[b.id] = {
								kind = "block",
								goal = spot,
								goalAt = jumpAt,
								facing = BotBrain.netFacing(side),
								jumpAt = jumpAt + noise(w),
								jumpCharge = 0,
								running = false,
							}
							break
						end
					end
				end
			end
		end
		return tasks
	end

	-- The ball comes to us.
	if rally.serveLive and rally.servingTeam == team then
		return tasks -- our own serve came back off the net: never touch it (ServeTouch)
	end
	local touchNo = if rally.possession == team then rally.touches + 1 else 1
	if touchNo > Config.Rules.MaxTouches then
		return tasks
	end
	local candidates: { BotView } = {}
	for _, b in mine do
		local double = rally.possession == team and rally.lastToucher == b.id and not rally.lastWasBlock
		if not b.airborne and not b.busy and (w.oneVsOne or not double) then
			table.insert(candidates, b)
		end
	end
	if #candidates == 0 then
		return tasks
	end
	local yR = BotBrain.STANDING_Y + 0.2
	local tR, pR = descendingAt(traj, yR, w.now, untilT, side)

	-- Attacker for a set: the non-setter nearest the net (the setter itself in 1v1).
	local function attackSpot(exclude: number?): (Vector3, number?)
		local best: BotView? = nil
		for _, b in mine do
			if b.id ~= exclude and (best == nil or math.abs(b.pos.X) < math.abs((best :: BotView).pos.X)) then
				best = b
			end
		end
		local z = if best then math.clamp(best.pos.Z, -20, 20) else 0
		return Vector3.new(side * 4, BotBrain.STANDING_Y, z), if best then best.id else nil
	end

	if touchNo == 3 then
		local facing = BotBrain.netFacing(side)
		local bestAttack: AttackPlan? = nil
		local bestBot: BotView? = nil
		for _, b in candidates do
			local a = BotBrain.planAttack(b, traj, w.now, untilT, facing, false, false)
			if a and (bestAttack == nil or a.tc < (bestAttack :: AttackPlan).tc) then
				bestAttack, bestBot = a, b
			end
		end
		if bestAttack and bestBot then
			local sp = stillpointReady(bestBot.id) and BotBrain.chance(w.rng, 0.2)
			tasks[bestBot.id] = attackTask(w, bestBot, bestAttack, facing, sp)
			return tasks
		end
		-- Free ball: a receive deep into the opponent's court.
		if tR and pR then
			for _, b in nearestFirst(candidates, pR) do
				if reach(b, pR, w.now, tR - 0.1) then
					local deep = Vector3.new(-side * 40, 0, BotBrain.range(w.rng, -20, 20))
					tasks[b.id] = receiveTask(w, b, tR, pR, deep, "free")
					return tasks
				end
			end
		end
	end

	if touchNo == 2 then
		local tS, pS = descendingAt(traj, BotBrain.STANDING_Y + Config.Set.BoxUp, w.now, untilT, side)
		if tS and pS then
			local ordered = nearestFirst(candidates, pS)
			table.sort(ordered, function(x, y)
				if (x.role == "setter") ~= (y.role == "setter") then
					return x.role == "setter"
				end
				return flatDist(x.pos, pS) < flatDist(y.pos, pS)
			end)
			for _, b in ordered do
				if reach(b, pS, w.now, tS - 0.1) then
					local spot, hitter = attackSpot(if n > 1 then b.id else nil)
					tasks[b.id] = setTask(w, b, tS, pS, spot)
					if hitter and hitter ~= b.id then
						local hb: BotView? = nil
						for _, x in mine do
							if x.id == hitter then
								hb = x
							end
						end
						if hb and not hb.busy and not hb.airborne then
							local approach = spot + Vector3.new(side * 4, 0, 0)
							tasks[hitter] = {
								kind = "base",
								goal = approach,
								goalAt = tS + 0.3,
								facing = BotBrain.netFacing(side),
							}
						end
					end
					return tasks
				end
			end
		end
	end

	-- Touch 1 (or a 2nd touch with no set): receive toward the setter (the attack spot on touch 2).
	if tR and pR then
		local target = if touchNo == 1 and n > 1 then BotBrain.setterSpot(side) else (attackSpot(nil))
		if touchNo == 1 and n == 1 then
			target = BotBrain.setterSpot(side)
		end
		for _, b in nearestFirst(candidates, pR) do
			if reach(b, pR, w.now, tR - 0.1) then
				tasks[b.id] = receiveTask(w, b, tR, pR, target, "receive")
				if touchNo == 1 and n > 1 then
					for _, x in mine do
						if x.role == "setter" and x.id ~= b.id and not x.busy and not x.airborne then
							tasks[x.id] = {
								kind = "base",
								goal = BotBrain.setterSpot(side),
								goalAt = tR + 0.5,
								facing = BotBrain.netFacing(side),
							}
						end
					end
				end
				return tasks
			end
		end
	end
	-- Can't reach it on foot: dive.
	for _, b in nearestFirst(candidates, plan.landPos) do
		local d = diveTask(w, b, traj, untilT)
		if d then
			tasks[b.id] = d
			return tasks
		end
	end
	return tasks
end

-- The serve task: floater or jump serve, tossed 0.3..1.2 s after the rally starts.
function BotBrain.serveTask(r: Rng, side: number, now: number, spot: Vector3): Task
	local jump = BotBrain.chance(r, 0.5)
	return {
		kind = "serve",
		goal = spot,
		goalAt = now,
		facing = BotBrain.netFacing(side),
		style = if jump then "jump" else "floater",
		tossAt = now + BotBrain.range(r, 0.3, 1.2),
		aim = TouchMath.rotateYaw(
			BotBrain.pitched(BotBrain.netFacing(side), BotBrain.range(r, 0, 35)),
			BotBrain.range(r, -25, 25)
		),
		targetSide = -side,
	}
end

-- After a floater toss: press when the falling ball reaches the hand's fire height (A-045.1), with timing noise.
function BotBrain.floaterPress(w: World, toss: Trajectory.Trajectory, root: CFrame): number?
	local hand = TouchMath.serveHand(root, 1)
	local t = Trajectory.timeAtHeight(toss, hand.Y + Tune.get("Serve.FireAboveCentre"))
	if not t then
		return nil
	end
	return t - 0.02 + noise(w)
end

-- After a jump toss: the attack plan on the toss (running take-off behind the baseline).
function BotBrain.jumpServePlan(w: World, b: BotView, toss: Trajectory.Trajectory, facing: Vector3): Task?
	local untilT = BotBrain.planEnd(BallSim.plan(toss))
	-- The take-off noise (up to 3 frames late at sprint speed) must not carry the last grounded X over the baseline.
	local margin = 0.3 + 3 * w.dt * Config.Movement.SprintSpeed
	local a = BotBrain.planAttack(b, toss, w.now - BotBrain.REACTION, untilT, facing, true, true, margin)
	if not a then
		return nil
	end
	local t = attackTask(w, b, a, facing, false)
	t.kind = "jumpserve"
	return t
end

return BotBrain
